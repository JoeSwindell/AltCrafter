-- AltCrafter: the window. Left: your characters. Right: "Gear for <alt>", "Sets by level",
-- "Requests" and "Guild".
local _, ns = ...
local AC = ns.AC

local ROW_H = 18
local CHAR_ROW_H = 32
local MAX_ROWS = 800

local frame
local charRows, rows = {}, {}
local expanded = {} -- group key -> true (not saved)
local guildSearch = ""
local GUILD_TAG = " |cff66ccff(guild)|r"

------------------------------------------------------------------------
-- Helpers
------------------------------------------------------------------------
local function QualityHex(q)
    if q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q] and ITEM_QUALITY_COLORS[q].hex then
        return ITEM_QUALITY_COLORS[q].hex
    end
    if q and GetItemQualityColor then
        local _, _, _, hex = GetItemQualityColor(q)
        if hex then return "|c" .. hex end
    end
    return "|cffffffff"
end

local function ItemText(name, quality, itemID)
    if not name then return "|cff808080Loading item " .. tostring(itemID) .. "...|r" end
    return QualityHex(quality) .. name .. "|r"
end

local function CrafterText(crafters, max)
    local parts = {}
    for i, e in ipairs(crafters) do
        if i > (max or 2) then
            parts[#parts + 1] = "+" .. (#crafters - (max or 2))
            break
        end
        local s = AC.ColoredName(e.key)
        if e.guild then s = s .. "|cff66ccff*|r" end
        if not e.learned then s = s .. "|cff808080 (not learned)|r" end
        parts[#parts + 1] = s
    end
    return table.concat(parts, ", ")
end

local function AddCraftersToTooltip(tip, crafters)
    for _, e in ipairs(crafters) do
        local c = AC.GetChar(e.key)
        local prof = e.prof or ""
        local p = c and c.profs and c.profs[e.prof]
        if p and p.rank then prof = ("%s %d"):format(prof, p.rank) end
        local r, g, b = AC.ClassColor(c and c.class)
        local note = (e.guild and " (guild)" or "") .. (e.learned and "" or " (not learned yet)")
        tip:AddDoubleLine(AC.ShortName(e.key) .. note, prof, r, g, b, 0.8, 0.8, 0.8)
    end
end

local function SelectedAlt()
    local key = AC.db.ui.alt
    if key and AC.GetChar(key) then return key end
    key = AC.PlayerKey()
    if key and AC.GetChar(key) then return key end
    return AC.CharKeys()[1]
end

------------------------------------------------------------------------
-- Character list (left)
------------------------------------------------------------------------
StaticPopupDialogs["ALTCRAFTER_FORGET"] = {
    text = "Forget %s? Their saved level, gear and recipes are removed. Log in on them to record them again.",
    button1 = YES or "Yes",
    button2 = NO or "No",
    OnAccept = function(_, key) AC.ForgetChar(key) end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
}

local function CharRowOnClick(self, button)
    if button == "RightButton" then
        if self.key ~= AC.PlayerKey() then
            local dialog = StaticPopup_Show("ALTCRAFTER_FORGET", AC.ShortName(self.key))
            if dialog then dialog.data = self.key end
        end
        return
    end
    AC.db.ui.alt = self.key
    AC.db.ui.tab = "gear"
    AC.RefreshUI()
end

local function CharRowOnEnter(self)
    local c = AC.GetChar(self.key)
    if not c then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(AC.ShortName(self.key), AC.ClassColor(c.class))
    GameTooltip:AddLine(("Level %s %s %s"):format(c.level or "?", c.race or "", c.className or ""), 1, 1, 1)
    if c.faction then GameTooltip:AddLine(c.faction, 0.8, 0.8, 0.8) end
    GameTooltip:AddLine("Last seen " .. AC.TimeAgo(c.seen), 0.6, 0.6, 0.6)
    for name, p in pairs(c.profs or {}) do
        local n, u = 0, 0
        for _, learned in pairs(p.recipes or {}) do
            if learned then n = n + 1 else u = u + 1 end
        end
        local detail = p.scanned and (("%d recipes"):format(n)) or "open its window to record"
        GameTooltip:AddDoubleLine(("%s %s/%s"):format(name, p.rank or "?", p.max or "?"), detail, 1, 0.82, 0, 0.8, 0.8, 0.8)
    end
    if not c.gearTime then GameTooltip:AddLine("Gear not recorded yet", 1, 0.5, 0.5) end
    if AC.InMyGuild and AC.InMyGuild(self.key) then
        GameTooltip:AddLine(c.shareGuild == false and "Hidden from your guild" or "Crafting shared with your guild", 0.4, 0.8, 1)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Click: crafted gear for this character", 0.5, 0.8, 1)
    if self.key ~= AC.PlayerKey() then GameTooltip:AddLine("Right-click: forget this character", 0.5, 0.8, 1) end
    GameTooltip:Show()
end

local function GetCharRow(i)
    if charRows[i] then return charRows[i] end
    local row = CreateFrame("Button", nil, frame.charContent)
    row:SetHeight(CHAR_ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * CHAR_ROW_H)
    row:SetPoint("RIGHT", frame.charContent, "RIGHT")
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.sel:SetColorTexture(0.3, 0.6, 1, 0.18)
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.name:SetPoint("TOPLEFT", 4, -3)
    row.name:SetPoint("RIGHT", -4, 0)
    row.name:SetJustifyH("LEFT")
    row.info = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.info:SetPoint("TOPLEFT", 4, -17)
    row.info:SetPoint("RIGHT", -4, 0)
    row.info:SetJustifyH("LEFT")
    row.info:SetWordWrap(false)
    row:SetScript("OnClick", CharRowOnClick)
    row:SetScript("OnEnter", CharRowOnEnter)
    row:SetScript("OnLeave", GameTooltip_Hide)
    charRows[i] = row
    return row
end

local function RefreshChars(selected)
    local keys = AC.CharKeys()
    for i, key in ipairs(keys) do
        local c = AC.db.chars[key]
        local row = GetCharRow(i)
        row.key = key
        local realmNote = (c.realm ~= AC.MyRealm()) and "|cff808080*|r" or ""
        row.name:SetText(("%s%s  |cffffffff%s|r"):format(AC.ColoredName(key), realmNote, c.level or "?"))
        local profs = {}
        for name, p in pairs(c.profs or {}) do
            if p.primary or p.scanned then
                profs[#profs + 1] = (p.scanned and "" or "|cffff8080") .. name .. (p.rank and (" " .. p.rank) or "") .. "|r"
            end
        end
        table.sort(profs)
        row.info:SetText(#profs > 0 and table.concat(profs, ", ") or "no professions")
        row.sel:SetShown(key == selected)
        row:Show()
    end
    for i = #keys + 1, #charRows do charRows[i]:Hide() end
    frame.charContent:SetHeight(math.max(1, #keys * CHAR_ROW_H))
end

------------------------------------------------------------------------
-- Main list (right)
------------------------------------------------------------------------
-- The game's "compare with what you're wearing" tooltips only make sense for the character
-- you're logged in on. For anyone else they're switched off while a row is hovered.
local function HideCompare()
    for _, tip in ipairs(GameTooltip.shoppingTooltips or { ShoppingTooltip1, ShoppingTooltip2 }) do
        if tip and tip:IsShown() then tip:Hide() end
    end
end

local savedCompare
local function BlockCompare(row)
    if savedCompare == nil then savedCompare = GameTooltip.supportsItemComparison or false end
    GameTooltip.supportsItemComparison = false
    HideCompare()
    row:SetScript("OnUpdate", HideCompare)
end

local function RowOnLeave(self)
    self:SetScript("OnUpdate", nil)
    if savedCompare ~= nil then
        GameTooltip.supportsItemComparison = savedCompare or nil
        savedCompare = nil
    end
    GameTooltip_Hide()
end

-- "Lock is wearing: [Item]" lines for the slot(s) a piece goes in.
local function AddWornLines(tip, itemID, altKey)
    local alt = AC.GetChar(altKey)
    if not alt or not alt.gearTime then return end
    local slots = AC.INV_SLOTS[(AC.ItemInstant(itemID))]
    if not slots then return end
    for _, slot in ipairs(slots) do
        local link = alt.gear[slot]
        local name = link and link:match("%[(.-)%]")
        local q = link and select(3, AC.ItemFull(AC.ItemIDFromLink(link)))
        tip:AddDoubleLine(AC.ShortName(altKey) .. " is wearing:",
            name and (QualityHex(q) .. name .. "|r") or "|cff808080nothing|r", 0.8, 0.8, 0.8)
    end
end

-- Learned gear recipes in one profession (used by Guild tab rows and their tooltips).
local function GearCount(p)
    local n = 0
    for itemID, learned in pairs(p.recipes or {}) do
        if learned and AC.SLOT_NAME[(AC.ItemInstant(itemID))] then n = n + 1 end
    end
    return n
end

local function RowOnEnter(self)
    local d = self.data
    if not d then return end
    if d.kind == "item" then
        local forMe = d.alt and d.alt == AC.PlayerKey()
        if not forMe then BlockCompare(self) end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if d.link then GameTooltip:SetHyperlink(d.link) else GameTooltip:SetHyperlink("item:" .. d.itemID) end
        if not forMe then HideCompare() end
        if d.alt and not forMe then
            GameTooltip:AddLine(" ")
            AddWornLines(GameTooltip, d.itemID, d.alt)
        end
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Made by:", 0.4, 0.8, 1)
        AddCraftersToTooltip(GameTooltip, d.crafters or {})
        if d.bop then GameTooltip:AddLine("Binds when picked up: only the crafter can wear it.", 1, 0.5, 0.5, true) end
        if d.upgrade then
            GameTooltip:AddLine(("%+.1f over what %s wore when last logged in"):format(d.upgrade, AC.ShortName(d.alt or "")),
                d.upgrade > 0 and 0.3 or 0.8, d.upgrade > 0 and 1 or 0.8, d.upgrade > 0 and 0.3 or 0.8)
        end
        local req = d.req or (d.alt and AC.GetRequest(d.alt, d.itemID))
        if req then
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine(("Requested from %s: %s"):format(AC.ShortName(req.crafter), (AC.RequestState(req))), 1, 1, 1)
            AC.AddReagentLines(GameTooltip, req)
        end
        GameTooltip:Show()
    elseif d.kind == "guildmate" or d.kind == "guildchar" then
        local c = AC.GetChar(d.key)
        if not c then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(AC.ShortName(d.key), AC.ClassColor(c.class))
        GameTooltip:AddLine(("Level %s"):format(c.level or "?"), 1, 1, 1)
        for name, p in pairs(c.profs or {}) do
            GameTooltip:AddDoubleLine(("%s %s"):format(name, p.rank or "?"), ("%d gear recipes"):format(GearCount(p)), 1, 0.82, 0, 0.8, 0.8, 0.8)
        end
        if d.kind == "guildmate" then
            GameTooltip:AddLine("Updated " .. AC.TimeAgo(c.time), 0.6, 0.6, 0.6)
            GameTooltip:AddLine("Ask them from the Gear tab: their pieces show with a blue * there.", 0.5, 0.8, 1, true)
        end
        GameTooltip:Show()
    elseif d.kind == "group" then
        local g = d.group
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(g.name, 1, 0.82, 0)
        if g.kind == "set" then
            GameTooltip:AddLine(("Item set: you can make %d of %d pieces"):format(#g.pieces, g.setMax or #g.pieces), 1, 1, 1)
        elseif g.kind == "family" then
            GameTooltip:AddLine(("Matching pieces (no set bonus): %d"):format(#g.pieces), 1, 1, 1)
        end
        GameTooltip:AddLine(("%s, level %d - %d"):format(g.armor, g.minReq, g.maxReq), 0.8, 0.8, 0.8)
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Made by:", 0.4, 0.8, 1)
        local names = {}
        for key in pairs(g.crafters) do names[#names + 1] = AC.ColoredName(key) .. (AC.db.chars[key] and "" or "|cff66ccff*|r") end
        table.sort(names)
        GameTooltip:AddLine(table.concat(names, ", "), 1, 1, 1, true)
        if #g.goodFor > 0 then
            GameTooltip:AddLine("Good for:", 0.4, 0.8, 1)
            for _, f in ipairs(g.goodFor) do
                local c = AC.GetChar(f.key)
                local note = f.now and "can wear it now" or ("level " .. (c.level or "?") .. ", needs " .. g.minReq)
                local r, gg, b = AC.ClassColor(c.class)
                GameTooltip:AddDoubleLine(AC.ShortName(f.key), note, r, gg, b, 0.8, 0.8, 0.8)
            end
        end
        if g.bop then GameTooltip:AddLine("Some pieces bind when picked up: only the crafter can wear them.", 1, 0.5, 0.5, true) end
        GameTooltip:AddLine("Click to show the pieces", 0.5, 0.8, 1)
        GameTooltip:Show()
    end
end

local function RowOnClick(self)
    local d = self.data
    if not d then return end
    if d.kind == "item" then
        local link = d.link or select(2, AC.ItemFull(d.itemID))
        if link and IsModifiedClick and IsModifiedClick() and HandleModifiedItemClick then
            HandleModifiedItemClick(link)
        end
    elseif d.kind == "group" then
        expanded[d.group.key] = not expanded[d.group.key] or nil
        AC.RefreshUI()
    elseif d.kind == "bucket" then
        AC.db.ui.collapsed[d.label] = not AC.db.ui.collapsed[d.label] or nil
        AC.RefreshUI()
    end
end

local function GetRow(i)
    if rows[i] then return rows[i] end
    local row = CreateFrame("Button", nil, frame.content)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT", frame.content, "RIGHT")
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.bg = row:CreateTexture(nil, "BACKGROUND")
    row.bg:SetAllPoints()
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ROW_H - 2, ROW_H - 2)
    row.cols = {}
    for c = 1, 5 do
        local fs = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        row.cols[c] = fs
    end
    row.btn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.btn:SetSize(58, ROW_H - 2)
    row.btn:SetPoint("RIGHT", -2, 0)
    row.btn:SetScript("OnClick", function(self)
        local d = self:GetParent().data
        if d and d.action then d.action() end
        AC.RefreshUI()
    end)
    row.btn:SetScript("OnEnter", function(self)
        local d = self:GetParent().data
        if not d or not d.actionTip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(d.actionTip, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    row.btn:SetScript("OnLeave", GameTooltip_Hide)
    row:SetScript("OnEnter", RowOnEnter)
    row:SetScript("OnLeave", RowOnLeave)
    row:SetScript("OnClick", RowOnClick)
    rows[i] = row
    return row
end

-- Column layouts: { x, width, justify } per column; the icon sits at iconX when given.
local LAYOUT = {
    header = { { 4, 600 } },
    gear   = { { 24, 250 }, { 278, 34, "CENTER" }, { 316, 46, "RIGHT" }, { 368, 52, "RIGHT" }, { 430, 140 } },
    req    = { { 24, 210 }, { 238, 90 }, { 330, 110 }, { 442, 130 } },
    guild  = { { 8, 190 }, { 200, 90 }, { 292, 280 } },
    group  = { { 16, 260 }, { 280, 56 }, { 338, 60 }, { 400, 230 } },
    piece  = { { 40, 236 }, { 280, 56 }, { 338, 60 }, { 400, 230 } },
}

local function DrawRow(i, d)
    local row = GetRow(i)
    row.data = d
    local layout = LAYOUT[d.layout]
    for c, fs in ipairs(row.cols) do
        local spec = layout[c]
        if spec and d.text[c] then
            fs:ClearAllPoints()
            fs:SetPoint("LEFT", row, "LEFT", spec[1], 0)
            fs:SetWidth(spec[2])
            fs:SetJustifyH(spec[3] or "LEFT")
            fs:SetFontObject(d.font or "GameFontHighlightSmall")
            fs:SetText(d.text[c])
            fs:Show()
        else
            fs:Hide()
        end
    end
    if d.icon then
        row.icon:ClearAllPoints()
        row.icon:SetPoint("LEFT", row, "LEFT", (layout[1][1] or 24) - ROW_H, 0)
        row.icon:SetTexture(d.icon)
        row.icon:Show()
    else
        row.icon:Hide()
    end
    if d.actionText then
        row.btn:SetText(d.actionText)
        row.btn:Show()
    else
        row.btn:Hide()
    end
    if d.bg then
        row.bg:SetColorTexture(d.bg[1], d.bg[2], d.bg[3], d.bg[4])
        row.bg:Show()
    else
        row.bg:Hide()
    end
    row:Show()
end

------------------------------------------------------------------------
-- "Gear for <alt>" tab
------------------------------------------------------------------------
local RANGES = {
    { label = "Wearable now", lo = -15, hi = 0 },
    { label = "Now + next 5 levels", lo = -15, hi = 5 },
    { label = "Next 10 levels", lo = 1, hi = 10 },
    { label = "All levels", lo = -100, hi = 100 },
}

local function BuildGearRows(out)
    local altKey = SelectedAlt()
    local alt = AC.GetChar(altKey)
    if not alt then
        out[#out + 1] = { layout = "header", text = { "No characters recorded yet." } }
        return
    end
    local ui = AC.db.ui
    local range = RANGES[ui.range or 2] or RANGES[2]
    local level = alt.level or 1
    local list = AC.GearForAlt(altKey, {
        minLevel = level + range.lo, maxLevel = level + range.hi,
        includeUnlearned = ui.showUnlearned, upgradesOnly = ui.upgradesOnly,
    })

    local bySlot = {}
    for _, r in ipairs(list) do
        local s = r.slot or "Other"
        bySlot[s] = bySlot[s] or {}
        table.insert(bySlot[s], r)
    end

    local shown, loading = 0, 0
    for _, slot in ipairs(AC.SLOT_ORDER) do
        local items = bySlot[slot]
        if items then
            table.sort(items, function(a, b)
                if (a.score or -1) ~= (b.score or -1) then return (a.score or -1) > (b.score or -1) end
                return (a.name or "") < (b.name or "")
            end)
            out[#out + 1] = { layout = "header", font = "GameFontNormal", bg = { 0.2, 0.2, 0.2, 0.6 },
                              text = { slot } }
            for _, r in ipairs(items) do
                if r.loading then loading = loading + 1 end
                local req = r.reqLevel and tostring(r.reqLevel) or "?"
                if r.reqLevel and r.reqLevel > level then req = "|cffff6060" .. req .. "|r" end
                local upg = "|cff808080-|r"
                if r.upgrade then
                    if r.upgrade > 0 then upg = ("|cff40ff40+%.1f|r"):format(r.upgrade)
                    else upg = ("|cff808080%.1f|r"):format(r.upgrade) end
                end
                local name = ItemText(r.name, r.quality, r.itemID)
                if r.best then name = "|cffffd100*|r " .. name end
                local d = {
                    kind = "item", layout = "gear", icon = r.icon, itemID = r.itemID, link = r.link,
                    crafters = r.crafters, upgrade = r.upgrade, alt = altKey,
                    bop = AC.db.items[r.itemID] and AC.db.items[r.itemID].bop,
                    text = { name, req, r.score and ("%.1f"):format(r.score) or "", upg, CrafterText(r.crafters) },
                }
                -- Ask / Asked button: only when someone has actually learned the recipe.
                local itemID = r.itemID
                local existing = AC.GetRequest(altKey, itemID)
                if existing then
                    d.actionText = "|cff40ff40Asked|r"
                    d.actionTip = ("Asked %s%s to make this for %s: %s\nClick to cancel the request."):format(
                        AC.ShortName(existing.crafter), existing.guild and " (guild)" or "", AC.ShortName(altKey),
                        (AC.RequestState(existing)))
                    d.action = function() AC.CancelRequest(altKey, itemID) end
                else
                    local crafter = not r.loading and AC.RequestCrafter(altKey, itemID)
                    if crafter then
                        d.actionText = "Ask"
                        d.actionTip = crafter.key == altKey
                            and ("Remind %s to craft this for themself."):format(AC.ShortName(altKey))
                            or ("Ask %s%s to craft this and mail it to %s."):format(AC.ShortName(crafter.key),
                                crafter.guild and " (your guildmate)" or "", AC.ShortName(altKey))
                        d.action = function() AC.AddRequest(altKey, itemID) end
                    end
                end
                out[#out + 1] = d
                shown = shown + 1
            end
        end
    end
    if shown == 0 then
        out[#out + 1] = { layout = "header", text = { "|cff808080Nothing your characters can craft fits " ..
            AC.ShortName(altKey) .. " in this level range.|r" } }
        out[#out + 1] = { layout = "header", text = { "|cff808080Log in on your crafters and open each profession window to record recipes.|r" } }
    end

    local note = alt.gearTime and ("gear recorded " .. AC.TimeAgo(alt.gearTime)) or "|cffff8080gear not recorded, log in on them once|r"
    frame.footer:SetText(("%d items for %s (level %d %s), %s%s"):format(shown, AC.ColoredName(altKey), level,
        alt.className or "", note, loading > 0 and (", " .. loading .. " loading") or ""))
end

------------------------------------------------------------------------
-- "Sets by level" tab
------------------------------------------------------------------------
local KIND_TAG = { set = "|cffffd100[Set]|r ", family = "|cff80c0ff[Matching]|r ", single = "" }

local function GoodForText(g)
    local parts = {}
    for i, f in ipairs(g.goodFor) do
        if i > 4 then
            parts[#parts + 1] = "+" .. (#g.goodFor - 4)
            break
        end
        local s = AC.ColoredName(f.key)
        if not f.now then s = "|cff808080(|r" .. s .. "|cff808080)|r" end
        parts[#parts + 1] = s
    end
    return #parts > 0 and ("For: " .. table.concat(parts, " ")) or "|cff808080no alt fits|r"
end

local function BuildSetRows(out)
    local ui = AC.db.ui
    local buckets, loading = AC.SetsByLevel({ includeUnlearned = ui.showUnlearned, showSingles = ui.showSingles })
    local groups = 0
    for _, b in ipairs(buckets) do
        local collapsed = ui.collapsed[b.label]
        out[#out + 1] = { kind = "bucket", label = b.label, layout = "header", font = "GameFontNormal",
                          bg = { 0.25, 0.2, 0.05, 0.7 },
                          text = { (collapsed and "+ " or "- ") .. b.label .. ("  |cffaaaaaa(%d)|r"):format(#b.groups) } }
        if not collapsed then
            for _, g in ipairs(b.groups) do
                groups = groups + 1
                local open = expanded[g.key]
                local count = g.kind == "set" and ("(%d/%d)"):format(#g.pieces, g.setMax or #g.pieces)
                    or g.kind == "family" and ("(%d)"):format(#g.pieces) or ""
                local lv = g.minReq == g.maxReq and ("Lv %d"):format(g.minReq) or ("Lv %d-%d"):format(g.minReq, g.maxReq)
                out[#out + 1] = {
                    kind = "group", group = g, layout = "group",
                    text = { (open and "|cffaaaaaa-|r " or "|cffaaaaaa+|r ") .. KIND_TAG[g.kind] .. QualityHex(g.quality) .. g.name .. "|r |cffaaaaaa" .. count .. "|r",
                             g.armor, lv, GoodForText(g) },
                }
                if open then
                    for _, p in ipairs(g.pieces) do
                        out[#out + 1] = {
                            kind = "item", layout = "piece", icon = p.icon, itemID = p.itemID, link = p.link,
                            crafters = p.crafters, bop = p.bop, bg = { 1, 1, 1, 0.03 },
                            text = { ItemText(p.name, p.quality, p.itemID), p.slot or "", "Lv " .. p.reqLevel,
                                     "Made by " .. CrafterText(p.crafters, 3) },
                        }
                    end
                end
            end
        end
    end
    if #buckets == 0 then
        out[#out + 1] = { layout = "header", text = { "|cff808080No craftable gear recorded yet.|r" } }
        out[#out + 1] = { layout = "header", text = { "|cff808080Log in on each crafter and open their profession windows (Tailoring, Leatherworking, Blacksmithing...).|r" } }
    end
    frame.footer:SetText(("%d sets and matching groups%s. [Set] = has a set bonus, [Matching] = same-named pieces."):format(
        groups, loading > 0 and (", " .. loading .. " items loading") or ""))
end

------------------------------------------------------------------------
-- "Requests" tab
------------------------------------------------------------------------
local function BuildRequestRows(out)
    local me = AC.PlayerKey()
    local list = AC.AllRequests()
    local lastCrafter
    for _, r in ipairs(list) do
        if r.crafter ~= lastCrafter then
            lastCrafter = r.crafter
            local c = AC.GetChar(r.crafter)
            local p = c and c.profs and c.profs[r.prof]
            local you = r.crafter == me and " |cff40ff40(you)|r" or (AC.RequestRole(r) == "outgoing" and GUILD_TAG or "")
            out[#out + 1] = { layout = "header", font = "GameFontNormal", bg = { 0.2, 0.2, 0.2, 0.6 },
                              text = { ("%s%s  |cffaaaaaa%s%s|r"):format(AC.ColoredName(r.crafter), you, r.prof or "",
                                  p and p.rank and (" " .. p.rank) or "") } }
        end
        local name, link, quality = AC.ItemFull(r.itemID)
        local _, _, _, icon = AC.ItemInstant(r.itemID)
        local altKey, itemID = r.alt, r.itemID
        local role = AC.RequestRole(r)
        local actionText, actionTip = "Cancel", "Remove this request."
        if role == "incoming" then
            actionText = r.status == "sent" and "Remove" or "Decline"
            actionTip = r.status == "sent" and "Remove this request from your list."
                or ("Decline: %s is told you can't make it."):format(AC.ShortName(altKey))
        elseif role == "outgoing" then
            if r.status == "declined" or r.status == "sent" then
                actionText, actionTip = "Remove", "Remove this request from your list."
            else
                actionTip = ("Cancel: %s is told you don't need it any more."):format(AC.ShortName(r.crafter))
            end
        end
        out[#out + 1] = {
            kind = "item", layout = "req", icon = icon, itemID = itemID, link = link,
            alt = AC.db.chars[altKey] and altKey or nil, req = r,
            crafters = { { key = r.crafter, prof = r.prof, learned = true, guild = role == "outgoing" } },
            text = { ItemText(name, quality, itemID),
                     "for " .. AC.ColoredName(altKey) .. (role == "incoming" and "|cff66ccff*|r" or ""),
                     (AC.RequestState(r)), r.status == "sent" and "" or AC.ReagentSummary(r) },
            actionText = actionText,
            actionTip = actionTip,
            action = function() AC.CancelRequest(altKey, itemID) end,
        }
    end
    if #list == 0 then
        out[#out + 1] = { layout = "header", text = { "|cff808080No crafting requests.|r" } }
        out[#out + 1] = { layout = "header", text = { "|cff808080Pick a character on the left and click Ask next to a piece to request it from your crafter.|r" } }
    end
    local mine = #AC.MyQueue()
    frame.footer:SetText(("%d requests, %d for %s to make. |cff66ccff*|r = guildmate. Requests clear when the alt receives or wears the item."):format(
        #list, mine, AC.ColoredName(me)))
end

------------------------------------------------------------------------
-- "Guild" tab: your characters you share, guildmates' crafters, and "who can make..."
------------------------------------------------------------------------

local function ProfSummary(c)
    local parts = {}
    for name, p in pairs(c.profs or {}) do
        local n = GearCount(p)
        if n > 0 then parts[#parts + 1] = ("%s %s |cffaaaaaa(%d)|r"):format(name, p.rank or "?", n) end
    end
    table.sort(parts)
    return #parts > 0 and table.concat(parts, ", ") or "|cff808080no gear recipes recorded|r"
end

local function BuildGuildRows(out)
    local g, guildName = AC.GuildDB()
    if not guildName then
        out[#out + 1] = { layout = "header", text = { "|cff808080You're not in a guild, or the guild roster hasn't loaded yet.|r" } }
        frame.footer:SetText("Guild sharing: guildmates who run AltCrafter see what your characters can craft, and can ask them.")
        return
    end
    local search = strtrim(guildSearch or ""):lower()

    -- Your characters in this guild
    out[#out + 1] = { layout = "header", font = "GameFontNormal", bg = { 0.2, 0.2, 0.2, 0.6 },
                      text = { "Your characters in " .. guildName },
                      actionText = "Sync", actionTip = "Send your crafters to the guild now and ask for theirs.",
                      action = AC.GuildSync }
    local mine = 0
    for _, key in ipairs(AC.CharKeys()) do
        if AC.InMyGuild(key) then
            mine = mine + 1
            local c = AC.db.chars[key]
            local shared = c.shareGuild ~= false
            out[#out + 1] = {
                layout = "guild", kind = "guildchar", key = key,
                text = { AC.ColoredName(key), "Lv " .. (c.level or "?"), shared and ProfSummary(c) or "|cff808080hidden from the guild|r" },
                actionText = shared and "Shared" or "Hidden",
                actionTip = shared and "Click to hide this character's crafting from your guild."
                    or "Click to share this character's crafting with your guild.",
                action = function() AC.SetShared(key, not shared) end,
            }
        end
    end
    if mine == 0 then
        out[#out + 1] = { layout = "header", text = { "|cff808080None of your saved characters is in this guild yet.|r" } }
    end

    -- Guildmates' crafters, by profession
    local byProf, count = {}, 0
    for key, m in pairs(g.members) do
        count = count + 1
        for prof, p in pairs(m.profs or {}) do
            local hit = search == "" or (m.fullName or ""):lower():find(search, 1, true) or prof:lower():find(search, 1, true)
            if hit then
                byProf[prof] = byProf[prof] or {}
                table.insert(byProf[prof], { key = key, m = m, p = p })
            end
        end
    end
    local profs = {}
    for prof in pairs(byProf) do profs[#profs + 1] = prof end
    table.sort(profs)
    out[#out + 1] = { layout = "header", font = "GameFontNormal", bg = { 0.2, 0.2, 0.2, 0.6 },
                      text = { ("Guildmates' crafters  |cffaaaaaa(%d characters)|r"):format(count) } }
    for _, prof in ipairs(profs) do
        local list = byProf[prof]
        table.sort(list, function(a, b)
            if (a.p.rank or 0) ~= (b.p.rank or 0) then return (a.p.rank or 0) > (b.p.rank or 0) end
            return (a.m.fullName or "") < (b.m.fullName or "")
        end)
        out[#out + 1] = { layout = "header", font = "GameFontNormalSmall", bg = { 0.25, 0.2, 0.05, 0.5 },
                          text = { ("%s  |cffaaaaaa(%d)|r"):format(prof, #list) } }
        for _, e in ipairs(list) do
            local n = 0
            for _ in pairs(e.p.recipes or {}) do n = n + 1 end
            local online = AC.roster.guid[e.key] and AC.roster.guid[e.key].online
            out[#out + 1] = {
                layout = "guild", kind = "guildmate", key = e.key, prof = prof,
                text = { AC.ColoredName(e.key) .. (online and " |cff40ff40online|r" or ""),
                         ("%s %s"):format(prof, e.p.rank or "?"),
                         ("%d gear recipes, Lv %s %s, updated %s"):format(n, e.m.level or "?", e.m.class and
                             (LOCALIZED_CLASS_NAMES_MALE and LOCALIZED_CLASS_NAMES_MALE[e.m.class] or e.m.class) or "", AC.TimeAgo(e.m.time)) },
            }
        end
    end
    if count == 0 then
        out[#out + 1] = { layout = "header", text = { "|cff808080No guildmates' crafters yet. They show up here once guildmates with AltCrafter log in.|r" } }
    end

    -- Who can make an item (name search)
    if #search >= 3 then
        local items = {}
        for itemID, crafters in pairs(AC.CraftIndex(true)) do
            local name, link, quality = AC.ItemFull(itemID)
            if name and name:lower():find(search, 1, true) then
                items[#items + 1] = { itemID = itemID, name = name, link = link, quality = quality, crafters = crafters }
            end
        end
        table.sort(items, function(a, b) return a.name < b.name end)
        out[#out + 1] = { layout = "header", font = "GameFontNormal", bg = { 0.2, 0.2, 0.2, 0.6 },
                          text = { ("Items matching \"%s\"  |cffaaaaaa(%d)|r"):format(search, #items) } }
        for i, it in ipairs(items) do
            if i > 150 then break end
            local equipLoc, _, _, icon = AC.ItemInstant(it.itemID)
            out[#out + 1] = {
                kind = "item", layout = "piece", icon = icon, itemID = it.itemID, link = it.link, crafters = it.crafters,
                text = { ItemText(it.name, it.quality, it.itemID), AC.SLOT_NAME[equipLoc] or "", "",
                         "Made by " .. CrafterText(it.crafters, 3) },
            }
        end
    end

    local waiting = AC.OutboxCount()
    frame.footer:SetText(("%d guildmates' characters shared with you.%s Type in the box to find a crafter or an item."):format(
        count, waiting > 0 and (" " .. waiting .. " messages waiting for a guildmate to log in.") or ""))
end

------------------------------------------------------------------------
-- Refresh
------------------------------------------------------------------------
function AC.RefreshUI()
    if not frame or not frame:IsShown() then return end
    local ui = AC.db.ui
    local tab = (ui.tab == "sets" or ui.tab == "requests" or ui.tab == "guild") and ui.tab or "gear"
    local altKey = SelectedAlt()
    RefreshChars(tab == "gear" and altKey or nil)

    frame.tabGear:SetText(altKey and ("Gear for " .. AC.ShortName(altKey)) or "Gear for alt")
    local count = 0
    for _ in pairs(AC.db.requests) do count = count + 1 end
    frame.tabReq:SetText(count > 0 and ("Requests (" .. count .. ")") or "Requests")
    for name, btn in pairs({ gear = frame.tabGear, sets = frame.tabSets, requests = frame.tabReq, guild = frame.tabGuild }) do
        if name == tab then btn:LockHighlight() else btn:UnlockHighlight() end
    end
    frame.unlearnedCB:SetShown(tab == "gear" or tab == "sets")
    frame.guildCB:SetShown(tab == "gear" or tab == "sets")
    frame.guildCB:SetChecked(ui.showGuild)
    frame.search:SetShown(tab == "guild")
    frame.rangeBtn:SetShown(tab == "gear")
    frame.upgradesCB:SetShown(tab == "gear")
    frame.singlesCB:SetShown(tab == "sets")
    frame.rangeBtn:SetText((RANGES[ui.range or 2] or RANGES[2]).label)
    frame.upgradesCB:SetChecked(ui.upgradesOnly)
    frame.singlesCB:SetChecked(ui.showSingles)
    frame.unlearnedCB:SetChecked(ui.showUnlearned)
    frame.minimapCB:SetChecked(not ui.minimapHidden)

    local out = {}
    frame.headers:SetShown(tab == "gear")
    if tab == "gear" then
        BuildGearRows(out)
    elseif tab == "requests" then
        BuildRequestRows(out)
    elseif tab == "guild" then
        BuildGuildRows(out)
    else
        BuildSetRows(out)
    end
    local n = math.min(#out, MAX_ROWS)
    for i = 1, n do DrawRow(i, out[i]) end
    for i = n + 1, #rows do rows[i]:Hide() end
    frame.content:SetHeight(math.max(1, n * ROW_H))
end

------------------------------------------------------------------------
-- Window
------------------------------------------------------------------------
local function MakeCheck(parent, label, onClick)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    local text = cb.Text or cb.text
    if not text then
        text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        text:SetPoint("LEFT", cb, "RIGHT", 0, 1)
    end
    text:SetFontObject("GameFontHighlightSmall")
    text:SetText(label)
    cb:SetScript("OnClick", function(self)
        onClick(self:GetChecked() and true or false)
        AC.RefreshUI()
    end)
    return cb
end

local function MakeScroll(parent, width)
    local scroll = CreateFrame("ScrollFrame", nil, parent, "UIPanelScrollFrameTemplate")
    local content = CreateFrame("Frame", nil, scroll)
    content:SetSize(width, 1)
    scroll:SetScrollChild(content)
    return scroll, content
end

local function CreateMainFrame()
    local ok, f = pcall(CreateFrame, "Frame", "AltCrafterFrame", UIParent, "ButtonFrameTemplate")
    if not ok then
        f = CreateFrame("Frame", "AltCrafterFrame", UIParent, "BasicFrameTemplateWithInset")
    end
    f:SetSize(900, 540)
    f:SetPoint("CENTER")
    f:SetFrameStrata("HIGH")
    f:SetToplevel(true)
    f:EnableMouse(true)
    f:SetMovable(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    if ButtonFrameTemplate_HideButtonBar and f.Inset then ButtonFrameTemplate_HideButtonBar(f) end
    tinsert(UISpecialFrames, "AltCrafterFrame")
    if f.SetTitle then f:SetTitle("AltCrafter") elseif f.TitleText then f.TitleText:SetText("AltCrafter") end
    if f.SetPortraitToAsset then pcall(f.SetPortraitToAsset, f, "Interface\\Icons\\Trade_BlackSmithing") end

    -- Left: characters
    local charTitle = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    charTitle:SetPoint("TOPLEFT", 70, -34)
    charTitle:SetText("Your characters")
    local charScroll, charContent = MakeScroll(f, 170)
    charScroll:SetPoint("TOPLEFT", 12, -64)
    charScroll:SetSize(170, 440)
    f.charContent = charContent

    local divider = f:CreateTexture(nil, "ARTWORK")
    divider:SetColorTexture(1, 1, 1, 0.1)
    divider:SetPoint("TOPLEFT", 210, -60)
    divider:SetSize(1, 450)

    -- Tabs
    local x0 = 220
    f.tabGear = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.tabGear:SetSize(170, 22)
    f.tabGear:SetPoint("TOPLEFT", x0, -30)
    f.tabGear:SetScript("OnClick", function() AC.db.ui.tab = "gear"; AC.RefreshUI() end)
    f.tabSets = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.tabSets:SetSize(150, 22)
    f.tabSets:SetPoint("LEFT", f.tabGear, "RIGHT", 6, 0)
    f.tabSets:SetText("Sets by level")
    f.tabSets:SetScript("OnClick", function() AC.db.ui.tab = "sets"; AC.RefreshUI() end)
    f.tabReq = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.tabReq:SetSize(130, 22)
    f.tabReq:SetPoint("LEFT", f.tabSets, "RIGHT", 6, 0)
    f.tabReq:SetText("Requests")
    f.tabReq:SetScript("OnClick", function() AC.db.ui.tab = "requests"; AC.RefreshUI() end)
    f.tabGuild = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.tabGuild:SetSize(100, 22)
    f.tabGuild:SetPoint("LEFT", f.tabReq, "RIGHT", 6, 0)
    f.tabGuild:SetText("Guild")
    f.tabGuild:SetScript("OnClick", function() AC.db.ui.tab = "guild"; AC.RefreshUI() end)

    -- Options row
    f.rangeBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.rangeBtn:SetSize(150, 20)
    f.rangeBtn:SetPoint("TOPLEFT", x0, -58)
    f.rangeBtn:SetScript("OnClick", function()
        AC.db.ui.range = ((AC.db.ui.range or 2) % #RANGES) + 1
        AC.RefreshUI()
    end)
    f.rangeBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Level range")
        GameTooltip:AddLine("Click to cycle: wearable now, now + next 5, next 10 levels, all.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.rangeBtn:SetScript("OnLeave", GameTooltip_Hide)

    f.upgradesCB = MakeCheck(f, "Upgrades only", function(v) AC.db.ui.upgradesOnly = v end)
    f.upgradesCB:SetPoint("LEFT", f.rangeBtn, "RIGHT", 10, 0)
    f.singlesCB = MakeCheck(f, "Single pieces too", function(v) AC.db.ui.showSingles = v end)
    f.singlesCB:SetPoint("TOPLEFT", x0, -57)
    f.unlearnedCB = MakeCheck(f, "Recipes not learned yet", function(v) AC.db.ui.showUnlearned = v end)
    f.unlearnedCB:SetPoint("TOPLEFT", x0 + 300, -57)
    f.guildCB = MakeCheck(f, "Guild crafters", function(v) AC.db.ui.showGuild = v; AC.MarkDirty() end)
    f.guildCB:SetPoint("TOPLEFT", x0 + 480, -57)
    f.guildCB:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Guild crafters")
        GameTooltip:AddLine("Also show what guildmates who run AltCrafter can make (marked with a blue *).", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f.guildCB:SetScript("OnLeave", GameTooltip_Hide)

    local okSearch, search = pcall(CreateFrame, "EditBox", nil, f, "SearchBoxTemplate")
    if not okSearch then search = CreateFrame("EditBox", nil, f, "InputBoxTemplate") end
    search:SetSize(220, 20)
    search:SetPoint("TOPLEFT", x0 + 6, -58)
    search:SetAutoFocus(false)
    search:HookScript("OnTextChanged", function(self)
        guildSearch = self:GetText() or ""
        AC.Debounce("guildsearch", 0.3, AC.RefreshUI)
    end)
    search:SetScript("OnEscapePressed", search.ClearFocus)
    f.search = search

    -- Column headers (gear tab)
    f.headers = CreateFrame("Frame", nil, f)
    f.headers:SetPoint("TOPLEFT", x0, -84)
    f.headers:SetSize(640, 14)
    for _, h in ipairs({ { "Item", 24 }, { "Req", 286 }, { "Score", 326 }, { "Upgrade", 374 }, { "Made by", 430 } }) do
        local fs = f.headers:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("LEFT", h[2], 0)
        fs:SetText(h[1])
    end

    -- Main list
    local scroll, content = MakeScroll(f, 640)
    scroll:SetPoint("TOPLEFT", x0, -100)
    scroll:SetPoint("BOTTOMRIGHT", -32, 30)
    f.content = content

    f.footer = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    f.footer:SetPoint("BOTTOMLEFT", 16, 10)
    f.footer:SetPoint("RIGHT", -150, 0)

    f.minimapCB = MakeCheck(f, "Minimap button", function(v) AC.SetMinimapShown(v) end)
    f.minimapCB:SetPoint("BOTTOMRIGHT", -120, 4)
    f.footer:SetJustifyH("LEFT")

    f:SetScript("OnShow", function() AC.RefreshUI() end)
    f:Hide()
    return f
end

function AC.Show(tab)
    if not AC.db then return end
    frame = frame or CreateMainFrame()
    AC.frame = frame
    if tab then AC.db.ui.tab = tab end
    if frame:IsShown() then AC.RefreshUI() else frame:Show() end
end

function AC.Toggle()
    if not AC.db then return end
    frame = frame or CreateMainFrame()
    AC.frame = frame
    frame:SetShown(not frame:IsShown())
end

------------------------------------------------------------------------
-- Item tooltips: "AltCrafter: made by Alice (Tailoring)"
------------------------------------------------------------------------
local function AddCraftLine(tip, itemID)
    if not itemID or not AC.db then return end
    local owner = tip.GetOwner and tip:GetOwner()
    if owner and frame and owner.GetParent and owner:GetParent() == frame.content then return end -- our rows say it already
    local list = AC.CraftIndex()[itemID]
    if not list then return end
    local learned = {}
    for _, e in ipairs(list) do
        if e.learned then
            learned[#learned + 1] = AC.ColoredName(e.key) .. " |cffaaaaaa(" .. e.prof .. (e.guild and ", guild" or "") .. ")|r"
        end
    end
    if #learned > 0 then
        tip:AddLine("|cff66ccffAltCrafter:|r made by " .. table.concat(learned, ", "), 1, 1, 1, true)
        tip:Show()
    end
end

if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tip, data)
        if tip ~= GameTooltip and tip ~= ItemRefTooltip then return end
        local id = data and data.id
        if id and not AC.IsSecret(id) then pcall(AddCraftLine, tip, id) end
    end)
else
    local function Hook(tip)
        if not tip or not tip.HookScript then return end
        pcall(tip.HookScript, tip, "OnTooltipSetItem", function(self)
            local _, link = self:GetItem()
            pcall(AddCraftLine, self, AC.ItemIDFromLink(link))
        end)
    end
    Hook(GameTooltip)
    Hook(ItemRefTooltip)
end
