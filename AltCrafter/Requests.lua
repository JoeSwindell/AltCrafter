-- AltCrafter: crafting requests between your own characters, and to and from guildmates
-- (Guild.lua carries those over the guild addon channel).
-- An alt asks for a piece; the crafter is reminded at login, sees the list beside the profession
-- window with the reagents they have, and gets a "Send to <alt>" button at the mailbox that fills
-- in the mail and attaches the item (you still click Send). The request clears once the alt has it.
local _, ns = ...
local AC = ns.AC

local GetItemCount = (C_Item and C_Item.GetItemCount) or GetItemCount
local Container = C_Container or {}
local GetNumSlots = Container.GetContainerNumSlots or GetContainerNumSlots
local GetSlotItemID = Container.GetContainerItemID or GetContainerItemID
local PickupSlot = Container.PickupContainerItem or PickupContainerItem

------------------------------------------------------------------------
-- Data: AltCrafterDB.requests[id] = { alt, crafter, prof, itemID, time, status, sentTime }
-- status: "open" (to craft / ready) or "sent" (in the mail); for a request to a guildmate also
-- "pending" (not received yet) and "declined".
-- Guild requests also have guild = true, mats (asker sends the reagents), reagents (as the
-- crafter reported them), crafterAcct (asker's side) or acct (crafter's side), qmsg.
------------------------------------------------------------------------
local function ID(altKey, itemID) return altKey .. "|" .. itemID end

function AC.GetRequest(altKey, itemID)
    return AC.db.requests[ID(altKey, itemID)]
end

-- The crafter a request goes to: the first who has learned it and can hand it over.
function AC.RequestCrafter(altKey, itemID)
    for _, e in ipairs(AC.CraftersFor(itemID, altKey, false)) do
        if e.learned then return e end
    end
end

StaticPopupDialogs["ALTCRAFTER_ASK_GUILD"] = {
    text = "%s",
    button1 = "Ask",
    button3 = "Ask, I'll send mats",
    button2 = CANCEL or "Cancel",
    OnAccept = function(_, d) AC.AskGuild(d.alt, d.itemID, d.e, false) end,
    OnAlt = function(_, d) AC.AskGuild(d.alt, d.itemID, d.e, true) end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

function AC.AddRequest(altKey, itemID)
    local e = AC.RequestCrafter(altKey, itemID)
    if not e then return end
    if e.guild then
        local text = ("Ask your guildmate %s to make %s for %s?\n\nThey get the request now if they're online, otherwise when they next log in. They mail it to %s when it's made."):format(
            AC.ColoredName(e.key), AC.ItemFull(itemID) or ("item " .. itemID), AC.ColoredName(altKey), AC.ShortName(altKey))
        local dialog = StaticPopup_Show("ALTCRAFTER_ASK_GUILD", (text:gsub("%%", "%%%%")))
        if dialog then dialog.data = { alt = altKey, itemID = itemID, e = e } end
        return
    end
    AC.db.requests[ID(altKey, itemID)] = {
        alt = altKey, crafter = e.key, prof = e.prof, itemID = itemID, time = time(), status = "open",
    }
    local name = AC.ItemFull(itemID) or ("item " .. itemID)
    AC.Print(("Asked %s to make %s for %s."):format(AC.ColoredName(e.key), name, AC.ColoredName(altKey)))
    AC.MarkDirty()
end

-- Removes a request. For a guild request the other side is told: the crafter declines it, the
-- asker cancels it.
function AC.CancelRequest(altKey, itemID)
    local r = AC.db.requests[ID(altKey, itemID)]
    if r and r.guild and r.status ~= "declined" then
        if AC.db.chars[r.crafter] then
            AC.GuildUpdate(r, "declined")
        elseif r.status ~= "sent" then
            AC.GuildUpdate(r, "cancelled")
        else
            AC.GuildUpdate(r, "done")
        end
    end
    AC.db.requests[ID(altKey, itemID)] = nil
    AC.MarkDirty()
end

-- Who's who in a request, from the point of view of this account.
function AC.RequestRole(r)
    if not r.guild then return "own" end
    return AC.db.chars[r.crafter] and "incoming" or "outgoing"
end

-- All requests, sorted by crafter, then alt, then time.
function AC.AllRequests()
    local list = {}
    for _, r in pairs(AC.db.requests) do list[#list + 1] = r end
    table.sort(list, function(a, b)
        if a.crafter ~= b.crafter then return a.crafter < b.crafter end
        if a.alt ~= b.alt then return a.alt < b.alt end
        return (a.time or 0) < (b.time or 0)
    end)
    return list
end

-- Requests this character still has to craft or send.
function AC.MyQueue()
    local me, out = AC.PlayerKey(), {}
    for _, r in ipairs(AC.AllRequests()) do
        if r.crafter == me and r.status == "open" then out[#out + 1] = r end
    end
    return out
end

local function BagCount(itemID)
    local ok, n = pcall(GetItemCount, itemID)
    return ok and n or 0
end

-- Short state text for a request, from the point of view of the character logged in.
function AC.RequestState(r)
    local me = AC.PlayerKey()
    if r.status == "sent" then return "|cff80c0ffIn the mail|r", "sent" end
    if r.status == "pending" then return "|cffaaaaaaWaiting for them|r", "pending" end
    if r.status == "declined" then return "|cffff6060Declined|r", "declined" end
    if r.crafter == me and BagCount(r.itemID) > 0 then
        if r.alt == me then return "|cff40ff40Made: equip it|r", "ready" end
        return "|cff40ff40Made: mail it|r", "ready"
    end
    return "|cffffd100To craft|r", "open"
end

-- Reagents of a request: { {itemID, need, have}, ... }; have only for the crafter logged in.
function AC.RequestReagents(r)
    local c = AC.GetChar(r.crafter)
    local p = c and c.profs and c.profs[r.prof]
    local list = (p and p.reagents and p.reagents[r.itemID]) or r.reagents
    if not list then return nil end
    local mine = r.crafter == AC.PlayerKey()
    local out = {}
    for _, g in ipairs(list) do
        out[#out + 1] = { g[1], g[2] or 1, mine and BagCount(g[1]) or nil }
    end
    return out
end

-- "have mats" / "missing 2 of 3" / "reagents not recorded"
function AC.ReagentSummary(r)
    if r.mats then
        return AC.db.chars[r.alt] and "|cff80c0ffyou send mats|r" or ("|cff80c0ff%s sends mats|r"):format(AC.ShortName(r.alt))
    end
    local list = AC.RequestReagents(r)
    if not list then
        if r.guild and not AC.db.chars[r.crafter] then return "" end
        return "|cff808080open its window to record|r"
    end
    if r.crafter ~= AC.PlayerKey() then return ("|cffaaaaaa%d reagents|r"):format(#list) end
    local missing = 0
    for _, g in ipairs(list) do if (g[3] or 0) < g[2] then missing = missing + 1 end end
    if missing == 0 then return "|cff40ff40have reagents|r" end
    return ("|cffff6060missing %d of %d|r"):format(missing, #list)
end

function AC.AddReagentLines(tip, r)
    local list = AC.RequestReagents(r)
    if not list then return end
    tip:AddLine("Reagents:", 0.4, 0.8, 1)
    for _, g in ipairs(list) do
        local name = AC.ItemFull(g[1]) or ("item " .. g[1])
        if g[3] then
            local ok = g[3] >= g[2]
            tip:AddDoubleLine(name, ("%d / %d"):format(g[3], g[2]), 1, 1, 1, ok and 0.3 or 1, ok and 1 or 0.4, ok and 0.3 or 0.4)
        else
            tip:AddDoubleLine(name, "x" .. g[2], 1, 1, 1, 0.8, 0.8, 0.8)
        end
    end
end

------------------------------------------------------------------------
-- Finished: the alt has the item (bags or worn). For a piece the alt crafts for itself,
-- only wearing it counts.
------------------------------------------------------------------------
local function CheckReceived()
    local me = AC.PlayerKey()
    if not me then return end
    local c = AC.GetChar(me)
    for id, r in pairs(AC.db.requests) do
        if r.alt == me then
            local worn = false
            for _, link in pairs(c and c.gear or {}) do
                if AC.ItemIDFromLink(link) == r.itemID then worn = true break end
            end
            local has = worn or (r.crafter ~= me and BagCount(r.itemID) > 0)
            if has then
                if r.guild then AC.GuildUpdate(r, "done") end
                AC.db.requests[id] = nil
                AC.Print(("Got %s from %s. Request done."):format(AC.ItemFull(r.itemID) or "your item", AC.ColoredName(r.crafter)))
                AC.MarkDirty()
            end
        end
    end
end

------------------------------------------------------------------------
-- Small framed panel with a title and rows of [icon] text [button]
------------------------------------------------------------------------
local function MakePanel(name, title, width)
    local f = CreateFrame("Frame", name, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(width, 60)
    f:SetFrameStrata("HIGH")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    if f.SetBackdrop then
        f:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        f:SetBackdropBorderColor(0.4, 0.8, 1, 1)
    end
    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("TOPLEFT", 12, -10)
    f.title:SetPoint("RIGHT", -28, 0)
    f.title:SetJustifyH("LEFT")
    f.title:SetText(title)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetSize(24, 24)
    close:SetPoint("TOPRIGHT", -2, -2)
    f.rows = {}
    f:Hide()
    return f
end

local function PanelRow(f, i, withButton)
    local row = f.rows[i]
    if not row then
        row = CreateFrame("Button", nil, f)
        row:SetHeight(20)
        row:SetPoint("TOPLEFT", 10, -30 - (i - 1) * 22)
        row:SetPoint("RIGHT", -10, 0)
        row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        row.icon = row:CreateTexture(nil, "ARTWORK")
        row.icon:SetSize(18, 18)
        row.icon:SetPoint("LEFT")
        row.text = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.text:SetPoint("LEFT", 22, 0)
        row.text:SetJustifyH("LEFT")
        row.text:SetWordWrap(false)
        row.btn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        row.btn:SetSize(96, 18)
        row.btn:SetPoint("RIGHT")
        row:SetScript("OnEnter", function(self)
            if not self.req then return end
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetHyperlink("item:" .. self.req.itemID)
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("Requested for " .. AC.ColoredName(self.req.alt), 1, 1, 1)
            AC.AddReagentLines(GameTooltip, self.req)
            GameTooltip:Show()
        end)
        row:SetScript("OnLeave", GameTooltip_Hide)
        f.rows[i] = row
    end
    row.text:SetPoint("RIGHT", withButton and row.btn or row, withButton and "LEFT" or "RIGHT", -4, 0)
    row.btn:SetShown(withButton and true or false)
    row:Show()
    return row
end

local function FinishPanel(f, n)
    for i = n + 1, #f.rows do f.rows[i]:Hide() end
    f:SetHeight(40 + math.max(n, 1) * 22)
end

local function ItemIcon(itemID)
    local _, _, _, icon = AC.ItemInstant(itemID)
    return icon or "Interface\\Icons\\INV_Misc_QuestionMark"
end

------------------------------------------------------------------------
-- Login reminder
------------------------------------------------------------------------
local reminder
local function ShowReminder()
    local me = AC.PlayerKey()
    local lines = {}
    for _, r in ipairs(AC.MyQueue()) do
        lines[#lines + 1] = { r = r, text = ("%s for %s  %s"):format(AC.ItemFull(r.itemID) or "...", AC.ColoredName(r.alt), AC.ReagentSummary(r)) }
    end
    for _, r in ipairs(AC.AllRequests()) do
        if r.alt == me and r.status == "sent" then
            lines[#lines + 1] = { r = r, text = ("|cff80c0ff%s mailed you %s. Check your mailbox.|r"):format(AC.ShortName(r.crafter), AC.ItemFull(r.itemID) or "an item") }
        elseif r.guild and r.status == "declined" and AC.db.chars[r.alt] then
            lines[#lines + 1] = { r = r, text = ("|cffff6060%s declined %s.|r"):format(AC.ShortName(r.crafter), AC.ItemFull(r.itemID) or "your request") }
        end
    end
    if #lines == 0 then return end
    reminder = reminder or MakePanel("AltCrafterReminder", "AltCrafter: crafting requests", 380)
    reminder:ClearAllPoints()
    reminder:SetPoint("TOP", UIParent, "TOP", 0, -140)
    local n = math.min(#lines, 8)
    for i = 1, n do
        local row = PanelRow(reminder, i, false)
        row.req = lines[i].r
        row.icon:SetTexture(ItemIcon(lines[i].r.itemID))
        row.text:SetText(lines[i].text)
    end
    local open = PanelRow(reminder, n + 1, true)
    open.req = nil
    open.icon:SetTexture(nil)
    open.text:SetText(#lines > n and ("|cffaaaaaa+%d more|r"):format(#lines - n) or "")
    open.btn:SetText("Open list")
    open.btn:SetScript("OnClick", function() reminder:Hide(); AC.Show("requests") end)
    FinishPanel(reminder, n + 1)
    reminder:Show()
    PlaySound(SOUNDKIT and SOUNDKIT.TELL_MESSAGE or 3081)
end

------------------------------------------------------------------------
-- Beside the profession window: my requests for this profession
------------------------------------------------------------------------
local profPanel
local hookedHosts = {}

local function ProfessionHost()
    if ProfessionsFrame and ProfessionsFrame:IsShown() then return ProfessionsFrame end
    if TradeSkillFrame and TradeSkillFrame:IsShown() then return TradeSkillFrame end
    if CraftFrame and CraftFrame:IsShown() then return CraftFrame end
end

local function SelectRecipe(r)
    local c = AC.GetChar(r.crafter)
    local p = c and c.profs[r.prof]
    local recipeID = p and p.recipeIDs and p.recipeIDs[r.itemID]
    if recipeID and C_TradeSkillUI and C_TradeSkillUI.OpenRecipe then
        if pcall(C_TradeSkillUI.OpenRecipe, recipeID) then return end
    end
    if GetNumTradeSkills and GetTradeSkillItemLink and TradeSkillFrame_SetSelection then
        for i = 1, GetNumTradeSkills() do
            if AC.ItemIDFromLink(GetTradeSkillItemLink(i)) == r.itemID then
                pcall(TradeSkillFrame_SetSelection, i)
                if TradeSkillFrame_Update then pcall(TradeSkillFrame_Update) end
                return
            end
        end
    end
end

function AC.UpdateProfessionPanel()
    local host = ProfessionHost()
    local list = {}
    if host then
        for _, r in ipairs(AC.MyQueue()) do
            if not AC.currentProf or r.prof == AC.currentProf then list[#list + 1] = r end
        end
    end
    if #list == 0 then
        if profPanel then profPanel:Hide() end
        return
    end
    profPanel = profPanel or MakePanel("AltCrafterProfessionPanel", "Requested by your alts", 330)
    if not hookedHosts[host] then
        hookedHosts[host] = true
        host:HookScript("OnHide", function() if profPanel then profPanel:Hide() end end)
    end
    profPanel:ClearAllPoints()
    profPanel:SetPoint("TOPLEFT", host, "TOPRIGHT", 4, 0)
    for i, r in ipairs(list) do
        local row = PanelRow(profPanel, i, true)
        row.req = r
        row.icon:SetTexture(ItemIcon(r.itemID))
        row.text:SetText(("%s |cffaaaaaafor|r %s"):format(AC.ItemFull(r.itemID) or "...", AC.ColoredName(r.alt)))
        local _, state = AC.RequestState(r)
        row.btn:SetText(state == "ready" and "Made" or "Show recipe")
        row.btn:SetEnabled(state ~= "ready")
        row.btn:SetScript("OnClick", function() SelectRecipe(r) end)
    end
    FinishPanel(profPanel, #list)
    profPanel:Show()
end

------------------------------------------------------------------------
-- Mailbox: "Send to <alt>" fills in the mail and attaches the item
------------------------------------------------------------------------
local mailPanel
local preparing -- request being mailed

local function FindInBags(itemID)
    if not GetNumSlots or not GetSlotItemID then return nil end
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, (GetNumSlots(bag) or 0) do
            if GetSlotItemID(bag, slot) == itemID then return bag, slot end
        end
    end
end

local function MailName(altKey)
    local c = AC.GetChar(altKey)
    -- The full name with surname, so the mail can't go to another character with the same first name.
    local name = c and (c.fullName or c.name) or AC.ShortName(altKey)
    if c and c.realm and c.realm ~= "" and c.realm ~= AC.MyRealm() then return name .. "-" .. c.realm end
    return name
end

local function PrepareMail(r)
    if InCombatLockdown and InCombatLockdown() then return end
    if MailFrameTab2 then
        if MailFrameTab_OnClick then pcall(MailFrameTab_OnClick, MailFrameTab2, 2) else MailFrameTab2:Click() end
    end
    if SendMailNameEditBox then SendMailNameEditBox:SetText(MailName(r.alt)) end
    if SendMailSubjectEditBox then
        SendMailSubjectEditBox:SetText("AltCrafter: " .. (AC.ItemFull(r.itemID) or "your item"))
    end
    local bag, slot = FindInBags(r.itemID)
    if bag and PickupSlot then
        ClearCursor()
        PickupSlot(bag, slot)
        if not pcall(ClickSendMailItemButton) or (CursorHasItem and CursorHasItem()) then
            pcall(ClickSendMailItemButton, 1)
        end
        ClearCursor()
    end
    preparing = r
    AC.Print(("Mail to %s is filled in. Click Send to send it."):format(AC.ColoredName(r.alt)))
end

function AC.UpdateMailPanel()
    if not (MailFrame and MailFrame:IsShown()) then
        if mailPanel then mailPanel:Hide() end
        return
    end
    local me = AC.PlayerKey()
    local list = {}
    for _, r in ipairs(AC.MyQueue()) do
        if r.alt ~= me then list[#list + 1] = r end
    end
    if #list == 0 then
        if mailPanel then mailPanel:Hide() end
        return
    end
    mailPanel = mailPanel or MakePanel("AltCrafterMailPanel", "AltCrafter: mail to your alts", 330)
    mailPanel:ClearAllPoints()
    mailPanel:SetPoint("TOPLEFT", MailFrame, "TOPRIGHT", 4, 0)
    for i, r in ipairs(list) do
        local row = PanelRow(mailPanel, i, true)
        row.req = r
        row.icon:SetTexture(ItemIcon(r.itemID))
        row.text:SetText(AC.ItemFull(r.itemID) or "...")
        local ready = BagCount(r.itemID) > 0
        row.btn:SetText(ready and ("Send to " .. AC.ShortName(r.alt)) or "Not made yet")
        row.btn:SetEnabled(ready)
        row.btn:SetScript("OnClick", function() PrepareMail(r) end)
    end
    FinishPanel(mailPanel, #list)
    mailPanel:Show()
end

------------------------------------------------------------------------
-- Events
------------------------------------------------------------------------
-- A guild piece you mailed is forgotten after two weeks if the asker never confirmed it.
local function ExpireSent()
    for id, r in pairs(AC.db.requests) do
        if r.guild and r.status == "sent" and AC.db.chars[r.crafter] and time() - (r.sentTime or 0) > 14 * 86400 then
            AC.db.requests[id] = nil
        end
    end
end

AC.On("PLAYER_LOGIN", function()
    ExpireSent()
    C_Timer.After(5, function()
        CheckReceived()
        ShowReminder()
    end)
end)

AC.On("BAG_UPDATE_DELAYED", function()
    AC.Debounce("reqbags", 0.5, function()
        CheckReceived()
        AC.UpdateMailPanel()
        AC.UpdateProfessionPanel()
        AC.MarkDirty()
    end)
end)

AC.On("PLAYER_EQUIPMENT_CHANGED", function()
    AC.Debounce("reqgear", 1.5, CheckReceived)
end)

for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED",
                     "TRADE_SKILL_UPDATE", "CRAFT_SHOW" }) do
    AC.On(e, function() AC.Debounce("profpanel", 0.6, AC.UpdateProfessionPanel) end)
end
for _, e in ipairs({ "TRADE_SKILL_CLOSE", "CRAFT_CLOSE" }) do
    AC.On(e, function() if profPanel then profPanel:Hide() end end)
end

AC.On("MAIL_SHOW", function() C_Timer.After(0.2, AC.UpdateMailPanel) end)
AC.On("MAIL_CLOSED", function()
    preparing = nil
    if mailPanel then mailPanel:Hide() end
end)
AC.On("MAIL_SEND_SUCCESS", function()
    local r = preparing
    preparing = nil
    if r and AC.db.requests[ID(r.alt, r.itemID)] then
        r.status, r.sentTime = "sent", time()
        if r.guild then AC.GuildUpdate(r, "sent") end
        AC.Print(("Sent %s to %s."):format(AC.ItemFull(r.itemID) or "the item", AC.ColoredName(r.alt)))
        AC.MarkDirty()
        C_Timer.After(0.5, AC.UpdateMailPanel)
    end
end)
AC.On("MAIL_FAILED", function() preparing = nil end)
