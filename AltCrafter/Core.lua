-- AltCrafter: core state, saved data, character tracking, events, slash commands.
local ADDON, ns = ...

local AC = {}
ns.AC = AC
AC.VERSION = "0.3.1"

------------------------------------------------------------------------
-- Utilities
------------------------------------------------------------------------
function AC.Print(...)
    print("|cff66ccffAltCrafter|r:", ...)
end

function AC.IsSecret(v)
    return issecretvalue ~= nil and issecretvalue(v) or false
end

local function StripRealm(realm)
    return (tostring(realm or ""):gsub("[%s%-]", ""))
end

function AC.MyRealm()
    local r = GetNormalizedRealmName and GetNormalizedRealmName()
    if r and r ~= "" and not AC.IsSecret(r) then return r end
    return StripRealm(GetRealmName())
end

-- Characters are saved under their GUID ("Player-1234-0ABCDEF0"): Forever has surnames, so
-- first names repeat, and the realm name can come back empty. The GUID never changes.
local function MyGUID()
    local ok, guid = pcall(UnitGUID, "player")
    if ok and type(guid) == "string" and guid ~= "" and not AC.IsSecret(guid) then return guid end
end

-- The key 0.2.1 and earlier used: first name and realm.
local function LegacyKey()
    local name = UnitName("player")
    if not name or AC.IsSecret(name) then return nil end
    return name .. "-" .. AC.MyRealm()
end

function AC.PlayerKey()
    return MyGUID() or LegacyKey()
end

-- The character's full name, surname included, as the guild roster or UnitName gives it.
function AC.PlayerFullName()
    local name, second = UnitName("player")
    if not name or AC.IsSecret(name) then return nil end
    local guid = MyGUID()
    if guid and IsInGuild and IsInGuild() and GetNumGuildMembers and GetGuildRosterInfo then
        for i = 1, GetNumGuildMembers() or 0 do
            local ok, rosterName, _, _, _, _, _, _, _, _, _, _, _, _, _, _, _, rosterGUID = pcall(GetGuildRosterInfo, i)
            if ok and rosterGUID == guid and type(rosterName) == "string" and not AC.IsSecret(rosterName) then
                return (rosterName:gsub("%-[^%-]*$", ""))
            end
        end
    end
    if type(second) == "string" and second ~= "" and not AC.IsSecret(second)
        and StripRealm(second) ~= AC.MyRealm() and second ~= GetRealmName() then
        return name .. " " .. second
    end
    return name
end

-- Display name of a saved character (full name with surname when known).
function AC.ShortName(key)
    local c = AC.GetChar(key)
    if c and (c.fullName or c.name) then return c.fullName or c.name end
    if key and key:match("^Player%-") then return "?" end
    return (key and key:match("^([^%-]+)")) or key or "?"
end

function AC.ClassColor(classFile)
    local c = classFile and RAID_CLASS_COLORS and RAID_CLASS_COLORS[classFile]
    if c then return c.r, c.g, c.b end
    return 1, 1, 1
end

function AC.ClassHex(classFile)
    local r, g, b = AC.ClassColor(classFile)
    return string.format("ff%02x%02x%02x", r * 255, g * 255, b * 255)
end

-- "|cffRRGGBBName|r" in the character's class colour.
function AC.ColoredName(key)
    local c = AC.GetChar(key)
    return "|c" .. AC.ClassHex(c and c.class) .. AC.ShortName(key) .. "|r"
end

function AC.TimeAgo(t)
    if not t then return "never" end
    local d = math.max(0, time() - t)
    if d < 3600 then return "today" end
    if d < 86400 then return string.format("%d hr ago", d / 3600) end
    return string.format("%d days ago", d / 86400)
end

-- Runs fn once, delay seconds after the last call with the same key.
local pending = {}
function AC.Debounce(key, delay, fn)
    local token = (pending[key] or 0) + 1
    pending[key] = token
    C_Timer.After(delay, function()
        if pending[key] == token then fn() end
    end)
end

------------------------------------------------------------------------
-- Saved data
-- AltCrafterDB = {
--   chars = { [GUID] = {        -- "Player-..." GUID; 0.2.1 and earlier used "Name-Realm"
--       guid, fullName,
--       name, realm, class, className, race, faction, level, seen,
--       profs = { [profName] = { rank, max, scanned, recipes = { [itemID] = learned(bool) } } },
--       gear  = { [invSlot] = itemLink },
--   } },
--   items = { [itemID] = { set = "Set Name", setMax = 5, bop = true } },  -- tooltip scan cache
--   ui    = { tab, alt, showSingles, showUnlearned, upgradesOnly, showGuild, collapsed = {} },
--   requests, guilds, people, outbox, acct: see Requests.lua and Guild.lua
-- }
------------------------------------------------------------------------
local function InitDB()
    AltCrafterDB = AltCrafterDB or {}
    local db = AltCrafterDB
    db.chars = db.chars or {}
    db.items = db.items or {}
    db.ui = db.ui or {}
    db.ui.collapsed = db.ui.collapsed or {}
    db.requests = db.requests or {}
    db.guilds = db.guilds or {}     -- guildmates' shared crafters, per guild (Guild.lua)
    db.people = db.people or {}     -- guildmates' alts that asked you for something
    db.outbox = db.outbox or {}     -- guild messages waiting for the other side to ack
    -- Random id for this account, so guildmates can tell your characters apart from theirs.
    db.acct = db.acct or (("%x"):format(time()) .. ("%04x"):format(math.random(0, 65535)))
    if db.ui.showGuild == nil then db.ui.showGuild = true end
    if db.ui.showSingles == nil then db.ui.showSingles = false end
    if db.ui.showUnlearned == nil then db.ui.showUnlearned = false end
    if db.ui.upgradesOnly == nil then db.ui.upgradesOnly = false end
    AC.db = db
end

-- One of your characters, or a guildmate's (see Guild.lua).
function AC.GetChar(key)
    if not key or not AC.db then return nil end
    return AC.db.chars[key] or (AC.GuildChar and AC.GuildChar(key))
end

-- Moves data saved under an old key to a new one, in characters, requests and the window.
local function RenameKey(old, new)
    local db = AC.db
    db.chars[new] = db.chars[old]
    db.chars[old] = nil
    local moved = {}
    for id, r in pairs(db.requests) do
        if r.alt == old or r.crafter == old then
            if r.alt == old then r.alt = new end
            if r.crafter == old then r.crafter = new end
            moved[id] = r
        end
    end
    for id, r in pairs(moved) do
        db.requests[id] = nil
        db.requests[r.alt .. "|" .. r.itemID] = r
    end
    if db.ui.alt == old then db.ui.alt = new end
end

-- First login after 0.2.1: the data saved under "Name-Realm" moves to this character's GUID,
-- but only if it was saved for the same class. Another character with the same first name
-- may have written it, and that data isn't moved to the wrong character.
local function MigrateLegacy(key)
    local old = LegacyKey()
    if not old or old == key then return end
    local legacy = AC.db.chars[old]
    if not legacy or legacy.guid then return end
    local _, classFile = UnitClass("player")
    if legacy.class and legacy.class ~= classFile then return end
    RenameKey(old, key)
end

function AC.Me()
    local key = AC.PlayerKey()
    if not key then return nil end
    local c = AC.db.chars[key]
    if not c then
        MigrateLegacy(key)
        c = AC.db.chars[key]
    end
    if not c then
        c = { profs = {}, gear = {} }
        AC.db.chars[key] = c
    end
    c.profs = c.profs or {}
    c.gear = c.gear or {}
    return c, key
end

-- Sorted list of character keys: own realm first, then by level (high first), then name.
function AC.CharKeys()
    local keys = {}
    for k in pairs(AC.db.chars) do keys[#keys + 1] = k end
    local realm = AC.MyRealm()
    table.sort(keys, function(a, b)
        local ca, cb = AC.db.chars[a], AC.db.chars[b]
        local ra, rb = (ca.realm == realm), (cb.realm == realm)
        if ra ~= rb then return ra end
        if (ca.level or 0) ~= (cb.level or 0) then return (ca.level or 0) > (cb.level or 0) end
        local na, nb = AC.ShortName(a), AC.ShortName(b)
        if na ~= nb then return na < nb end
        return a < b
    end)
    return keys
end

-- Data changed: drop cached indexes and redraw the window if it's open.
function AC.MarkDirty()
    AC.craftIndex, AC.craftIndexGuild = nil, nil
    AC.Debounce("refresh", 0.2, function()
        if AC.RefreshUI then AC.RefreshUI() end
        if AC.UpdateBadge then AC.UpdateBadge() end
    end)
end

------------------------------------------------------------------------
-- Character tracking
------------------------------------------------------------------------
function AC.UpdatePlayer(newLevel)
    local c, key = AC.Me()
    if not c then return end
    c.name = UnitName("player")
    c.fullName = AC.PlayerFullName() or c.fullName or c.name
    c.guid = key:match("^Player%-") and key or nil
    c.realm = AC.MyRealm()
    local className, classFile = UnitClass("player")
    c.class, c.className = classFile, className
    c.race = UnitRace("player")
    c.faction = UnitFactionGroup("player")
    c.level = newLevel or UnitLevel("player")
    c.seen = time()
    AC.MarkDirty()
    return c, key
end

-- Professions this character has right now: { [name] = { rank, max } }, or nil if the client
-- didn't answer (so we never wipe saved professions on a bad read).
local function CurrentProfessions()
    local list = {}
    if GetProfessions and GetProfessionInfo then
        local ok, p1, p2, arch, fish, cook = pcall(GetProfessions)
        if ok then
            for _, idx in ipairs({ p1 or false, p2 or false, cook or false }) do
                if idx then
                    local ok2, name, _, rank, max = pcall(GetProfessionInfo, idx)
                    if ok2 and name and not AC.IsSecret(name) then
                        list[name] = { rank = rank, max = max }
                    end
                end
            end
            return list
        end
    end
    if GetNumSkillLines and GetSkillLineInfo then
        local ok, n = pcall(GetNumSkillLines)
        if not ok or not n or n == 0 then return nil end
        local header
        for i = 1, n do
            local name, isHeader, _, rank, _, _, max = GetSkillLineInfo(i)
            if isHeader then
                header = name
            elseif header == TRADE_SKILLS or header == "Professions"
                or header == "Secondary Skills" or (SECONDARY_SKILLS and header == SECONDARY_SKILLS:gsub(":", "")) then
                list[name] = { rank = rank, max = max }
            end
        end
        return list
    end
    return nil
end

-- Updates profession ranks. With prune, a saved profession the character no longer has
-- (unlearned) is removed. Fishing / first aid stay if a window was scanned for them.
function AC.UpdateProfessions(prune)
    local c = AC.Me()
    if not c then return end
    local now = CurrentProfessions()
    if not now then return end
    for name, info in pairs(now) do
        local p = c.profs[name]
        if not p then
            p = { recipes = {} }
            c.profs[name] = p
        end
        p.rank, p.max = info.rank or p.rank, info.max or p.max
        p.primary = true
    end
    if prune and next(now) then
        for name, p in pairs(c.profs) do
            if not now[name] and p.primary then
                c.profs[name] = nil
                AC.Print(("Forgot %s for this character (no longer known)."):format(name))
            end
        end
    end
    AC.MarkDirty()
end

function AC.SnapshotGear()
    local c = AC.Me()
    if not c then return end
    local gear = {}
    for slot = 1, 19 do
        local link = GetInventoryItemLink("player", slot)
        if link and not AC.IsSecret(link) then gear[slot] = link end
    end
    c.gear = gear
    c.gearTime = time()
    AC.MarkDirty()
end

function AC.ForgetChar(key)
    if AC.db.chars[key] then
        AC.Print("Forgot " .. AC.ShortName(key) .. ".")
        AC.db.chars[key] = nil
        if AC.db.ui.alt == key then AC.db.ui.alt = nil end
        for id, r in pairs(AC.db.requests) do
            if r.alt == key or r.crafter == key then AC.db.requests[id] = nil end
        end
        AC.MarkDirty()
    end
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------
local events = CreateFrame("Frame")
local handlers = {}

-- Several files can listen to the same event; each gets its own handler.
local function On(event, fn)
    if not handlers[event] then
        local ok = pcall(events.RegisterEvent, events, event)
        if not ok then return false end
        handlers[event] = {}
    end
    table.insert(handlers[event], fn)
    return true
end
AC.On = On

On("ADDON_LOADED", function(name)
    if name ~= ADDON then return end
    InitDB()
end)

On("PLAYER_LOGIN", function()
    if not AC.db then InitDB() end
    AC.UpdatePlayer()
    if AC.ApplyMinimap then AC.ApplyMinimap() end
    C_Timer.After(3, function()
        AC.UpdateProfessions(false)
        AC.SnapshotGear()
    end)
end)

On("PLAYER_LEVEL_UP", function(level) AC.UpdatePlayer(level) end)

-- The guild roster has the full name (with surname); it loads a little after login.
On("GUILD_ROSTER_UPDATE", function()
    AC.Debounce("fullname", 2, function()
        local c = AC.Me()
        local full = AC.PlayerFullName()
        if c and full and full ~= c.fullName then
            c.fullName = full
            AC.MarkDirty()
        end
    end)
end)

On("PLAYER_EQUIPMENT_CHANGED", function()
    AC.Debounce("gear", 1, AC.SnapshotGear)
end)

On("SKILL_LINES_CHANGED", function()
    AC.Debounce("skills", 1, function() AC.UpdateProfessions(true) end)
end)

On("PLAYER_LOGOUT", function()
    if AC.db then AC.SnapshotGear() end
end)

On("GET_ITEM_INFO_RECEIVED", function()
    if AC.frame and AC.frame:IsShown() then
        AC.Debounce("iteminfo", 0.5, AC.MarkDirty)
    end
end)

-- Profession windows (Scan.lua fills AC.ScanTradeSkill)
local function TradeEvent()
    AC.Debounce("scan", 0.3, function()
        if AC.ScanTradeSkill then AC.ScanTradeSkill() end
    end)
end
for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE",
                     "TRADE_SKILL_DATA_SOURCE_CHANGED", "NEW_RECIPE_LEARNED", "CRAFT_SHOW", "CRAFT_UPDATE" }) do
    On(e, TradeEvent)
end

events:SetScript("OnEvent", function(_, event, ...)
    for _, fn in ipairs(handlers[event] or {}) do
        local ok, err = pcall(fn, ...)
        if not ok and AC.debug then AC.Print(event .. ": " .. tostring(err)) end
    end
end)

------------------------------------------------------------------------
-- Slash commands
------------------------------------------------------------------------
SLASH_ALTCRAFTER1 = "/altcrafter"
SLASH_ALTCRAFTER2 = "/altc"
SlashCmdList.ALTCRAFTER = function(msg)
    msg = strtrim(msg or ""):lower()
    if msg == "" or msg == "show" then
        AC.Toggle()
    elseif msg == "sets" then
        AC.Show("sets")
    elseif msg == "scan" then
        AC.UpdatePlayer()
        AC.UpdateProfessions(false)
        AC.SnapshotGear()
        if AC.ScanTradeSkill then AC.ScanTradeSkill(true) end
        AC.Print("Updated this character. Open each profession window to record its recipes.")
    elseif msg == "list" then
        for _, key in ipairs(AC.CharKeys()) do
            local c = AC.db.chars[key]
            local profs = {}
            for name, p in pairs(c.profs) do
                local n = 0
                for _, learned in pairs(p.recipes or {}) do if learned then n = n + 1 end end
                profs[#profs + 1] = ("%s %s/%s (%d)"):format(name, p.rank or "?", p.max or "?", n)
            end
            AC.Print(("%s %s %s: %s"):format(AC.ColoredName(key), c.level or "?", c.className or "",
                #profs > 0 and table.concat(profs, ", ") or "no professions recorded"))
        end
    elseif msg:match("^forget ") then
        local target = msg:match("^forget%s+(.+)$")
        for key in pairs(AC.db.chars) do
            if key:lower() == target or AC.ShortName(key):lower() == target then
                AC.ForgetChar(key)
                return
            end
        end
        AC.Print("No saved character named " .. target .. ".")
    elseif msg == "sync" then
        AC.GuildSync()
    elseif msg == "guild" then
        AC.Show("guild")
    elseif msg == "minimap" then
        AC.SetMinimapShown(AC.db.ui.minimapHidden and true or false)
        AC.Print("Minimap button " .. (AC.db.ui.minimapHidden and "hidden." or "shown."))
    elseif msg == "debug" then
        AC.debug = not AC.debug
        AC.Print("Debug " .. (AC.debug and "on" or "off") .. ".")
    else
        AC.Print("/altc - open the window   /altc sets - sets by level")
        AC.Print("/altc scan - refresh this character   /altc list - list saved characters")
        AC.Print("/altc forget <name> - remove a deleted character   /altc minimap - show/hide the minimap button")
        AC.Print("/altc guild - guild crafters   /altc sync - send your crafters to the guild now")
    end
end
