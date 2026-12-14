-- AltCrafter: guild sharing. Guildmates who run AltCrafter share which gear their characters can
-- craft, and can ask each other to craft a piece and mail it.
--
-- Everything goes over the GUILD addon channel. Forever first names repeat, so nothing is ever
-- whispered to a name: messages name characters by GUID and accounts by a random account id.
--
-- Wire: <flag><sid:2><body>. flag S = whole message, F/M/L = first/middle/last chunk; sid tells
-- apart two senders with the same name. Body: <kind><protocol>;<account>;<fields...>
--   H  hello      list of "guid:hash" for the characters this account shares
--   R  request    <account>;<guid,guid>       please send these characters' data
--   C  character  <hash>;<guid>;<name>;<class>;<level>;<faction>;<Prof=rank=ids/...>
--   Q  craft request (acked)   <msgid>;<crafter>;<alt>;<altName>;<altClass>;<prof>;<itemID>;<mats>
--   U  request update (acked)  <msgid>;<to>;<alt>;<itemID>;<status>;<reagents>
--   K  ack        <msgid>
-- Q and U wait in an outbox until acked, and are sent again whenever the other account says hello.
local _, ns = ...
local AC = ns.AC

local PREFIX = "AltCrafter"
local PROTOCOL = "1"
local MAX_CHUNK = 240            -- 255 minus flag, stream id and headroom
local MAX_TOKENS, REGEN_PER_SEC, MAX_TRIES = 8, 1, 30
local MAX_PARTS = 200            -- a message longer than 200 chunks is dropped
local RETRY_AFTER = 20           -- seconds before an unacked message may be sent again
local OUTBOX_DAYS = 14
local HELLO_QUIET = 30           -- don't answer a hello if we said hello this recently

AC.GUILD_PROTOCOL = PROTOCOL

------------------------------------------------------------------------
-- Small helpers
------------------------------------------------------------------------
local B36 = "0123456789abcdefghijklmnopqrstuvwxyz"
local function ToB36(n)
    n = math.floor(n)
    if n <= 0 then return "0" end
    local s = ""
    while n > 0 do
        local d = n % 36
        s = B36:sub(d + 1, d + 1) .. s
        n = (n - d) / 36
    end
    return s
end

local function EncodeIDs(ids)
    local out, prev = {}, 0
    for i, id in ipairs(ids) do
        out[i] = ToB36(id - prev)
        prev = id
    end
    return table.concat(out, ".")
end

local function DecodeIDs(s)
    local out, prev = {}, 0
    for part in (s or ""):gmatch("[^.]+") do
        local d = tonumber(part, 36)
        if not d then return nil end
        prev = prev + d
        out[#out + 1] = prev
    end
    return out
end

-- djb2, as 8 hex digits
local function Hash(s)
    local h = 5381
    for i = 1, #s do h = (h * 33 + s:byte(i)) % 4294967296 end
    return ("%08x"):format(h)
end

-- Text that goes inside a field: no separators, no escape character.
local function Clean(s)
    return (tostring(s or ""):gsub("[;:,=/|]", ""))
end

local function Split(s, sep)
    local out, pos = {}, 1
    while true do
        local i = s:find(sep, pos, true)
        if not i then
            out[#out + 1] = s:sub(pos)
            return out
        end
        out[#out + 1] = s:sub(pos, i - 1)
        pos = i + 1
    end
end

local ID_CHARS = "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
local function RandomID(len)
    local t = {}
    for i = 1, len do
        local k = math.random(1, #ID_CHARS)
        t[i] = ID_CHARS:sub(k, k)
    end
    return table.concat(t)
end

local function MyAcct()
    return AC.db and AC.db.acct
end

------------------------------------------------------------------------
-- Guild roster and saved guild data
-- AltCrafterDB.guilds[guildName].members[guid] = { acct, hash, fullName, class, level, faction,
--     realm = "", time, guild = true, gear = {}, profs = { [prof] = { rank, recipes = { [itemID] = true } } } }
-- AltCrafterDB.people[guid] = { fullName, class, guild = true, profs = {}, gear = {} }  -- guild alts who asked you
-- AltCrafterDB.outbox[msgid] = { acct, body, time }
------------------------------------------------------------------------
local roster = { name = nil, guid = {}, count = 0 }
AC.roster = roster

local function GuildName()
    if not (IsInGuild and IsInGuild()) then return nil end
    local ok, name = pcall(GetGuildInfo, "player")
    if ok and type(name) == "string" and name ~= "" and not AC.IsSecret(name) then return name end
end

function AC.GuildDB()
    if not AC.db then return nil end
    local name = roster.name or GuildName()
    if not name then return nil end
    local g = AC.db.guilds[name]
    if not g then
        g = { members = {} }
        AC.db.guilds[name] = g
    end
    return g, name
end

-- A guildmate's character (or a guild alt that asked you for something), for names and colours.
function AC.GuildChar(key)
    if type(key) ~= "string" or not AC.db then return nil end
    local g = AC.GuildDB()
    local m = g and g.members[key]
    if m then return m end
    for _, other in pairs(AC.db.guilds) do
        if other.members[key] then return other.members[key] end
    end
    return AC.db.people[key]
end

function AC.IsGuildKey(key)
    return key ~= nil and AC.db.chars[key] == nil and AC.GuildChar(key) ~= nil
end

local function RefreshRoster()
    local name = GuildName()
    if not name then
        roster.name, roster.guid, roster.count = nil, {}, 0
        return
    end
    local n = (GetNumGuildMembers and GetNumGuildMembers()) or 0
    local guids, count = {}, 0
    for i = 1, n do
        local ok, _, _, _, level, _, _, _, _, online, _, classFile, _, _, _, _, _, guid = pcall(GetGuildRosterInfo, i)
        if ok and type(guid) == "string" and guid ~= "" and not AC.IsSecret(guid) then
            guids[guid] = { online = online and true or false, level = level, class = classFile }
            count = count + 1
        end
    end
    if count == 0 then return end
    roster.name, roster.guid, roster.count = name, guids, count
end

-- Guildmates who left the guild are dropped.
local function PruneMembers()
    local g = AC.GuildDB()
    if not g or roster.count == 0 then return end
    local changed = false
    for guid in pairs(g.members) do
        if not roster.guid[guid] then
            g.members[guid] = nil
            changed = true
        end
    end
    if changed then AC.MarkDirty() end
end

local function InRoster(guid)
    return roster.count == 0 or roster.guid[guid] ~= nil
end

------------------------------------------------------------------------
-- Outgoing: queue with a token bucket (the server throttles addon messages)
------------------------------------------------------------------------
local queue = {}
local tokens, lastRefill = MAX_TOKENS, 0
local ticker

local function RawSend(msg)
    if AC.testSend then return AC.testSend(PREFIX, msg, "GUILD") end
    local ok, result = pcall(C_ChatInfo.SendAddonMessage, PREFIX, msg, "GUILD")
    if not ok then return false end
    if result == nil or result == true then return true end
    if result == false then return false end
    if Enum and Enum.SendAddonMessageResult and Enum.SendAddonMessageResult.Success then
        return result == Enum.SendAddonMessageResult.Success
    end
    return result == 0
end

local function DropGroup(group)
    for i = #queue, 1, -1 do
        if queue[i].group == group then table.remove(queue, i) end
    end
end

local function Process()
    local now = GetTime()
    tokens = math.min(MAX_TOKENS, tokens + (now - lastRefill) * REGEN_PER_SEC)
    lastRefill = now
    while queue[1] and tokens >= 1 do
        local item = queue[1]
        if RawSend(item.msg) then
            table.remove(queue, 1)
            tokens = tokens - 1
        else
            item.group.tries = item.group.tries + 1
            if item.group.tries > MAX_TRIES then DropGroup(item.group) end
            tokens = 0
            break
        end
    end
    if not queue[1] and ticker then
        ticker:Cancel()
        ticker = nil
    end
end

local function SendBody(body)
    if not (IsInGuild and IsInGuild()) then return end
    local sid = RandomID(2)
    local group = { tries = 0 }
    if #body <= MAX_CHUNK then
        queue[#queue + 1] = { msg = "S" .. sid .. body, group = group }
    else
        local pos, n = 1, #body
        while pos <= n do
            local flag = (pos == 1) and "F" or ((pos + MAX_CHUNK > n) and "L" or "M")
            queue[#queue + 1] = { msg = flag .. sid .. body:sub(pos, pos + MAX_CHUNK - 1), group = group }
            pos = pos + MAX_CHUNK
        end
    end
    if not ticker then ticker = C_Timer.NewTicker(0.25, Process) end
    Process()
end

local function Send(kind, rest)
    if not MyAcct() then return end
    SendBody(kind .. PROTOCOL .. ";" .. MyAcct() .. ";" .. (rest or ""))
end

------------------------------------------------------------------------
-- Outbox: craft requests and their updates, kept until the other side acks them
------------------------------------------------------------------------
local lastTry = {} -- msgid -> GetTime() of the last send (this session only)

local function Post(kind, targetAcct, fields)
    if not MyAcct() or not targetAcct then return nil end
    local msgid = RandomID(8)
    local body = kind .. PROTOCOL .. ";" .. MyAcct() .. ";" .. msgid .. ";" .. fields
    AC.db.outbox[msgid] = { acct = targetAcct, body = body, time = time() }
    lastTry[msgid] = GetTime()
    SendBody(body)
    return msgid
end

local function FlushOutbox(acct)
    local now = GetTime()
    for id, e in pairs(AC.db.outbox) do
        if time() - (e.time or 0) > OUTBOX_DAYS * 86400 then
            AC.db.outbox[id] = nil
        elseif (not acct or e.acct == acct) and (not lastTry[id] or now - lastTry[id] >= RETRY_AFTER) then
            lastTry[id] = now
            SendBody(e.body)
        end
    end
end

-- Messages still waiting for the other side (for the Guild tab).
function AC.OutboxCount()
    local n = 0
    for _ in pairs(AC.db.outbox) do n = n + 1 end
    return n
end

------------------------------------------------------------------------
-- What this account shares: characters in this guild, not hidden, that can craft gear
------------------------------------------------------------------------
local function GearRecipes(p)
    local ids = {}
    for itemID, learned in pairs(p.recipes or {}) do
        if learned then
            local equipLoc = AC.ItemInstant(itemID)
            if equipLoc and AC.SLOT_NAME[equipLoc] then ids[#ids + 1] = itemID end
        end
    end
    table.sort(ids)
    return ids
end

-- "<guid>;<name>;<class>;<level>;<faction>;<Prof=rank=ids/...>", or nil if nothing to share.
local function CharData(key, c)
    local names = {}
    for name in pairs(c.profs or {}) do names[#names + 1] = name end
    table.sort(names)
    local profs = {}
    for _, name in ipairs(names) do
        local ids = GearRecipes(c.profs[name])
        if #ids > 0 then
            profs[#profs + 1] = Clean(name) .. "=" .. (tonumber(c.profs[name].rank) or 0) .. "=" .. EncodeIDs(ids)
        end
    end
    if #profs == 0 then return nil end
    return table.concat({ key, Clean(c.fullName or c.name or "?"), Clean(c.class), tonumber(c.level) or 0,
                          Clean(c.faction), table.concat(profs, "/") }, ";")
end

-- Is this character of mine in the guild I'm logged into?
function AC.InMyGuild(key)
    return roster.name ~= nil and roster.guid[key] ~= nil
end

function AC.MyShared()
    local list = {}
    if not roster.name then return list end
    for key, c in pairs(AC.db.chars) do
        if roster.guid[key] and c.shareGuild ~= false then
            local body = CharData(key, c)
            if body then list[key] = { body = body, hash = Hash(body) } end
        end
    end
    return list
end

local function SharedSignature(shared)
    local parts = {}
    for key, s in pairs(shared) do parts[#parts + 1] = key .. ":" .. s.hash end
    table.sort(parts)
    return table.concat(parts, ",")
end

local lastHello, lastSignature = -1000, nil

function AC.SendHello()
    if not roster.name or not MyAcct() then return false end
    local sig = SharedSignature(AC.MyShared())
    Send("H", sig)
    lastHello, lastSignature = GetTime(), sig
    FlushOutbox(nil)
    return true
end

-- My shared data may have changed (new recipe, level, share setting): say hello if it did.
function AC.GuildDataChanged()
    AC.Debounce("guildchanged", 15, function()
        if not roster.name or lastSignature == nil then return end
        if SharedSignature(AC.MyShared()) ~= lastSignature then AC.SendHello() end
    end)
end

------------------------------------------------------------------------
-- Craft requests to and from guildmates (Requests.lua keeps them in AltCrafterDB.requests)
------------------------------------------------------------------------
local function ReagentString(r)
    local c = AC.db.chars[r.crafter]
    local p = c and c.profs and c.profs[r.prof]
    local list = p and p.reagents and p.reagents[r.itemID]
    if not list then return "" end
    local parts = {}
    for _, g in ipairs(list) do parts[#parts + 1] = (tonumber(g[1]) or 0) .. ":" .. (tonumber(g[2]) or 1) end
    return table.concat(parts, ".")
end

local function DecodeReagents(s)
    local out = {}
    for id, n in (s or ""):gmatch("(%d+):(%d+)") do out[#out + 1] = { tonumber(id), tonumber(n) } end
    return #out > 0 and out or nil
end

function AC.AskGuild(altKey, itemID, e, mats)
    local m = AC.GuildChar(e.key)
    local alt = AC.db.chars[altKey]
    if not m or not m.acct or not alt then return end
    local r = {
        alt = altKey, crafter = e.key, prof = e.prof, itemID = itemID, time = time(), status = "pending",
        guild = true, crafterAcct = m.acct, mats = mats and true or nil,
    }
    r.qmsg = Post("Q", m.acct, table.concat({ e.key, altKey, Clean(alt.fullName or alt.name or "?"), Clean(alt.class),
                                               Clean(e.prof), itemID, mats and "1" or "0" }, ";"))
    AC.db.requests[altKey .. "|" .. itemID] = r
    AC.Print(("Asked %s (guild) to make %s for %s. They'll get it now if they're online, or when they next log in."):format(
        AC.ColoredName(e.key), AC.ItemFull(itemID) or ("item " .. itemID), AC.ColoredName(altKey)))
    AC.MarkDirty()
end

-- Tell the other side about a request: accepted / sent / declined (crafter), cancelled / done (asker).
function AC.GuildUpdate(r, status)
    local to, acct
    if AC.db.chars[r.crafter] then
        to, acct = r.alt, r.acct
    else
        to, acct = r.crafter, r.crafterAcct
    end
    if not acct then return end
    -- A request the crafter never received is simply taken back.
    if status == "cancelled" and r.qmsg and AC.db.outbox[r.qmsg] then
        AC.db.outbox[r.qmsg] = nil
        return
    end
    local extra = status == "accepted" and ReagentString(r) or ""
    Post("U", acct, table.concat({ to, r.alt, r.itemID, status, extra }, ";"))
end

------------------------------------------------------------------------
-- Incoming
------------------------------------------------------------------------
local wantR, rTimer = {}, {}       -- acct -> { guid = true }: data we'll ask that account for
local sendSet, sendTimer = {}, false
local helloTimer = false
local warnedNewer = false

local function ScheduleR(acct)
    if rTimer[acct] then return end
    rTimer[acct] = true
    -- Jitter: if another guildmate asks first, its answer reaches us too.
    C_Timer.After(1 + math.random() * 3, function()
        rTimer[acct] = nil
        local set = wantR[acct]
        wantR[acct] = nil
        local list = {}
        for guid in pairs(set or {}) do list[#list + 1] = guid end
        if #list > 0 then
            table.sort(list)
            Send("R", acct .. ";" .. table.concat(list, ","))
        end
    end)
end

local function ScheduleHelloReply()
    if helloTimer or GetTime() - lastHello < HELLO_QUIET then return end
    helloTimer = true
    C_Timer.After(3 + math.random() * 9, function()
        helloTimer = false
        if GetTime() - lastHello >= HELLO_QUIET then AC.SendHello() end
    end)
end

local function OnHello(acct, f)
    local g = AC.GuildDB()
    if not g then return end
    local listed, changed = {}, false
    for guid, hash in (f[3] or ""):gmatch("([^:,]+):([^,]+)") do
        if InRoster(guid) and not AC.db.chars[guid] then
            listed[guid] = true
            local m = g.members[guid]
            if not m or m.hash ~= hash then
                wantR[acct] = wantR[acct] or {}
                wantR[acct][guid] = true
            end
        end
    end
    -- Characters that account no longer shares.
    for guid, m in pairs(g.members) do
        if m.acct == acct and not listed[guid] then
            g.members[guid] = nil
            changed = true
        end
    end
    if wantR[acct] then ScheduleR(acct) end
    if changed then AC.MarkDirty() end
    FlushOutbox(acct)
    if lastSignature ~= nil then ScheduleHelloReply() end
end

local function OnRequestData(acct, f)
    local target, list = f[3], f[4] or ""
    if target == MyAcct() then
        for guid in list:gmatch("[^,]+") do sendSet[guid] = true end
        if not sendTimer then
            sendTimer = true
            C_Timer.After(2, function()
                sendTimer = false
                local shared = AC.MyShared()
                for guid in pairs(sendSet) do
                    local s = shared[guid]
                    if s then Send("C", s.hash .. ";" .. s.body) end
                end
                wipe(sendSet)
            end)
        end
    elseif wantR[target] then
        -- Someone else asked for the same data: the answer goes to the whole guild.
        for guid in list:gmatch("[^,]+") do wantR[target][guid] = nil end
    end
end

local function OnCharData(acct, body)
    -- body: C<ver>;<acct>;<hash>;<guid>;<name>;<class>;<level>;<faction>;<profs>
    local hash, data = body:match("^C[^;]*;[^;]*;([^;]*);(.*)$")
    if not hash or Hash(data) ~= hash then return end
    local f = Split(data, ";")
    local guid = f[1]
    if not guid or AC.db.chars[guid] or not InRoster(guid) then return end
    local g = AC.GuildDB()
    if not g then return end
    local m = {
        acct = acct, hash = hash, fullName = f[2], class = f[3] ~= "" and f[3] or nil, level = tonumber(f[4]),
        faction = f[5] ~= "" and f[5] or nil, realm = AC.MyRealm(), time = time(), guild = true, gear = {}, profs = {},
    }
    for prof in (f[6] or ""):gmatch("[^/]+") do
        local name, rank, ids = prof:match("^([^=]+)=([^=]*)=(.*)$")
        local list = name and DecodeIDs(ids)
        if list then
            local recipes = {}
            for _, id in ipairs(list) do recipes[id] = true end
            m.profs[name] = { rank = tonumber(rank), recipes = recipes }
        end
    end
    g.members[guid] = m
    if wantR[acct] then wantR[acct][guid] = nil end
    AC.MarkDirty()
end

local function Ack(msgid)
    Send("K", msgid)
end

local function OnCraftRequest(acct, f)
    -- f: ver, acct, msgid, crafter, alt, altName, altClass, prof, itemID, mats
    local msgid, crafter, alt, itemID = f[3], f[4], f[5], tonumber(f[9])
    if not crafter or not AC.db.chars[crafter] or not alt or not itemID then return end
    Ack(msgid)
    AC.db.people[alt] = { fullName = f[6], class = f[7] ~= "" and f[7] or nil, guild = true, profs = {}, gear = {}, acct = acct }
    local id = alt .. "|" .. itemID
    if AC.db.requests[id] then return end -- sent again before our ack arrived
    local r = {
        alt = alt, crafter = crafter, prof = f[8], itemID = itemID, time = time(), status = "open",
        guild = true, acct = acct, mats = f[10] == "1" or nil,
    }
    AC.db.requests[id] = r
    AC.Print(("|cff40ff40Guild request:|r %s asks %s to make %s%s."):format(AC.ColoredName(alt), AC.ColoredName(crafter),
        AC.ItemFull(itemID) or ("item " .. itemID), r.mats and " (they'll send the reagents)" or ""))
    PlaySound(SOUNDKIT and SOUNDKIT.TELL_MESSAGE or 3081)
    AC.GuildUpdate(r, "accepted")
    AC.MarkDirty()
end

local function OnRequestUpdate(acct, f)
    -- f: ver, acct, msgid, to, alt, itemID, status, extra
    local msgid, to, alt, itemID, status = f[3], f[4], f[5], tonumber(f[6]), f[7]
    if not to or not AC.db.chars[to] or not itemID then return end
    Ack(msgid)
    local id = alt .. "|" .. itemID
    local r = AC.db.requests[id]
    if not r or not r.guild then return end
    local item = AC.ItemFull(itemID) or ("item " .. itemID)
    if to == r.alt and acct == r.crafterAcct then
        if status == "accepted" then
            if r.status == "pending" then r.status = "open" end
            r.reagents = DecodeReagents(f[8])
            AC.Print(("%s got your request for %s."):format(AC.ColoredName(r.crafter), item))
        elseif status == "sent" then
            r.status, r.sentTime = "sent", time()
            AC.Print(("%s mailed %s to %s. Check your mailbox."):format(AC.ColoredName(r.crafter), item, AC.ColoredName(r.alt)))
        elseif status == "declined" then
            r.status = "declined"
            AC.Print(("%s can't make %s for you right now (request declined)."):format(AC.ColoredName(r.crafter), item))
        end
    elseif to == r.crafter and acct == r.acct then
        if status == "cancelled" then
            AC.db.requests[id] = nil
            AC.Print(("%s cancelled the request for %s."):format(AC.ColoredName(r.alt), item))
        elseif status == "done" then
            AC.db.requests[id] = nil
        end
    end
    AC.MarkDirty()
end

local function CheckVersion(ver)
    if ver == PROTOCOL then return true end
    if not warnedNewer and tonumber(ver) and tonumber(ver) > tonumber(PROTOCOL) then
        warnedNewer = true
        AC.Print("A guildmate has a newer AltCrafter. Update yours to share crafting with them.")
    end
    return false
end

local function Handle(body)
    local kind = body:sub(1, 1)
    local f = Split(body:sub(2), ";")
    local ver, acct = f[1], f[2]
    if not acct or acct == "" or acct == MyAcct() then return end
    if not CheckVersion(ver) then return end
    if kind == "H" then OnHello(acct, f)
    elseif kind == "R" then OnRequestData(acct, f)
    elseif kind == "C" then OnCharData(acct, body)
    elseif kind == "Q" then OnCraftRequest(acct, f)
    elseif kind == "U" then OnRequestUpdate(acct, f)
    elseif kind == "K" then AC.db.outbox[f[3] or ""] = nil
    end
end

local buffers = {}
function AC.OnGuildMessage(prefix, msg, channel, sender)
    if prefix ~= PREFIX or channel ~= "GUILD" or not AC.db then return end
    if AC.IsSecret(msg) or AC.IsSecret(sender) or type(msg) ~= "string" or #msg < 4 then return end
    local flag, sid, rest = msg:sub(1, 1), msg:sub(2, 3), msg:sub(4)
    local bkey = tostring(sender) .. "\1" .. sid
    local body
    if flag == "S" then
        body = rest
    elseif flag == "F" then
        buffers[bkey] = { rest }
    elseif flag == "M" or flag == "L" then
        local buf = buffers[bkey]
        if not buf then return end
        buf[#buf + 1] = rest
        if #buf > MAX_PARTS then buffers[bkey] = nil return end
        if flag == "L" then
            body = table.concat(buf)
            buffers[bkey] = nil
        end
    end
    if body and #body > 1 then
        local ok, err = pcall(Handle, body)
        if not ok and AC.debug then AC.Print("guild message: " .. tostring(err)) end
    end
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------
local function RequestRoster()
    if not (IsInGuild and IsInGuild()) then return end
    if C_GuildInfo and C_GuildInfo.GuildRoster then pcall(C_GuildInfo.GuildRoster)
    elseif GuildRoster then pcall(GuildRoster) end
end

local helloSent = false
AC.On("PLAYER_LOGIN", function()
    if C_ChatInfo and C_ChatInfo.RegisterAddonMessagePrefix then
        pcall(C_ChatInfo.RegisterAddonMessagePrefix, PREFIX)
    end
    C_Timer.After(4, RequestRoster)
end)

AC.On("GUILD_ROSTER_UPDATE", function()
    AC.Debounce("guildroster", 2, function()
        RefreshRoster()
        if not roster.name then return end
        PruneMembers()
        AC.MarkDirty()
        if not helloSent then
            helloSent = true
            C_Timer.After(3, AC.SendHello)
        end
    end)
end)

AC.On("PLAYER_GUILD_UPDATE", function()
    AC.Debounce("guildchange", 3, function()
        RefreshRoster()
        if not roster.name then helloSent = false end
        RequestRoster()
        AC.MarkDirty()
    end)
end)

AC.On("CHAT_MSG_ADDON", AC.OnGuildMessage)

for _, e in ipairs({ "PLAYER_LEVEL_UP", "TRADE_SKILL_LIST_UPDATE", "NEW_RECIPE_LEARNED", "SKILL_LINES_CHANGED", "CRAFT_UPDATE" }) do
    AC.On(e, AC.GuildDataChanged)
end

-- Share or hide one of my characters.
function AC.SetShared(key, shared)
    local c = AC.db.chars[key]
    if not c then return end
    if shared then c.shareGuild = nil else c.shareGuild = false end
    AC.Print(("%s is %s."):format(AC.ColoredName(key), shared and "shared with your guild" or "hidden from your guild"))
    AC.MarkDirty()
    AC.Debounce("guildchanged", 2, function()
        if roster.name then AC.SendHello() end
    end)
end

function AC.GuildSync()
    if not roster.name then
        RequestRoster()
        AC.Print("Not in a guild, or the guild roster hasn't loaded yet. Try again in a few seconds.")
        return
    end
    lastHello = -1000
    AC.SendHello()
    AC.Print("Sent your crafters to " .. roster.name .. ". Guildmates with AltCrafter send theirs back.")
end

-- Test hooks (offline harness)
AC._guildTest = { RefreshRoster = RefreshRoster, Hash = Hash, EncodeIDs = EncodeIDs, DecodeIDs = DecodeIDs }
