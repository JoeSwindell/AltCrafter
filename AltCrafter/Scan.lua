-- AltCrafter: records which items this character can craft, from the open profession window.
-- Supports the modern C_TradeSkillUI API and the classic GetTradeSkillInfo / GetCraftInfo API.
local _, ns = ...
local AC = ns.AC

local function ItemIDFromLink(link)
    if type(link) ~= "string" or AC.IsSecret(link) then return nil end
    return tonumber(link:match("item:(%d+)"))
end
AC.ItemIDFromLink = ItemIDFromLink

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e = pcall(fn, ...)
    if ok then return a, b, c, d, e end
    return nil
end

-- True when the open window is someone else's (a linked or guild profession, or an NPC crafter).
local function IsForeignWindow()
    local T = C_TradeSkillUI
    if not T then
        return (IsTradeSkillLinked and Call(IsTradeSkillLinked)) and true or false
    end
    if Call(T.IsTradeSkillLinked) or Call(T.IsTradeSkillGuild) or Call(T.IsNPCCrafting)
        or Call(T.IsTradeSkillGuildMember) then
        return true
    end
    return false
end

-- Modern API: every recipe of the open profession, learned or not. Returns name, rank, max, found.
local function ScanModern()
    local T = C_TradeSkillUI
    if not (T and T.GetAllRecipeIDs and T.GetRecipeInfo) then return nil end
    if T.IsTradeSkillReady and not Call(T.IsTradeSkillReady) then return nil end

    local base = Call(T.GetBaseProfessionInfo)
    local child = Call(T.GetChildProfessionInfo)
    local name = (type(base) == "table" and base.professionName) or (type(child) == "table" and child.parentProfessionName)
    if not name or name == "" then return nil end
    local rank = type(child) == "table" and child.skillLevel or (type(base) == "table" and base.skillLevel)
    local max = type(child) == "table" and child.maxSkillLevel or (type(base) == "table" and base.maxSkillLevel)

    local ids = Call(T.GetAllRecipeIDs)
    if type(ids) ~= "table" or #ids == 0 then return nil end
    local found, meta = {}, {}
    for _, recipeID in ipairs(ids) do
        local info = Call(T.GetRecipeInfo, recipeID)
        if type(info) == "table" and not info.isRecraft then
            local itemID
            local schematic = Call(T.GetRecipeSchematic, recipeID, false)
            if type(schematic) == "table" then itemID = schematic.outputItemID end
            if not itemID then
                local out = Call(T.GetRecipeOutputItemData, recipeID)
                if type(out) == "table" then itemID = out.itemID or ItemIDFromLink(out.hyperlink) end
            end
            if not itemID then itemID = ItemIDFromLink(Call(T.GetRecipeItemLink, recipeID)) end
            if itemID then
                local learned = info.learned ~= false
                found[itemID] = found[itemID] or learned
                local reagents = {}
                if type(schematic) == "table" then
                    for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
                        local basic = not slot.reagentType or (Enum and Enum.CraftingReagentType
                            and slot.reagentType == Enum.CraftingReagentType.Basic)
                        local r = slot.reagents and slot.reagents[1]
                        if basic and r and r.itemID then
                            reagents[#reagents + 1] = { r.itemID, slot.quantityRequired or 1 }
                        end
                    end
                end
                meta[itemID] = { recipeID = recipeID, reagents = reagents }
            end
        end
    end
    return name, rank, max, found, meta
end

-- Classic reagent list of trade skill / craft row i: { {itemID, count}, ... }
local function ClassicReagents(numFn, linkFn, infoFn, i)
    local out = {}
    local n = Call(numFn, i) or 0
    for j = 1, n do
        local id = ItemIDFromLink(Call(linkFn, i, j))
        local _, _, count = Call(infoFn, i, j)
        if id then out[#out + 1] = { id, count or 1 } end
    end
    return out
end

-- Classic trade skill window (everything except enchanting on classic clients).
local function ScanClassicTrade()
    if not (GetNumTradeSkills and GetTradeSkillInfo and GetTradeSkillItemLink) then return nil end
    local name, rank, max = Call(GetTradeSkillLine)
    if not name or name == "" or name == "UNKNOWN" then return nil end
    local n = Call(GetNumTradeSkills) or 0
    if n == 0 then return nil end
    local found, meta = {}, {}
    for i = 1, n do
        local _, kind = Call(GetTradeSkillInfo, i)
        if kind and kind ~= "header" and kind ~= "subheader" then
            local itemID = ItemIDFromLink(Call(GetTradeSkillItemLink, i))
            if itemID then
                found[itemID] = true
                meta[itemID] = { reagents = ClassicReagents(GetTradeSkillNumReagents,
                    GetTradeSkillReagentItemLink, GetTradeSkillReagentInfo, i) }
            end
        end
    end
    return name, rank, max, found, meta
end

-- Classic craft window (enchanting). Few results are items, but wands and rods are.
local function ScanClassicCraft()
    if not (GetNumCrafts and GetCraftInfo and GetCraftItemLink) then return nil end
    local name, rank, max = Call(GetCraftDisplaySkillLine)
    if not name or name == "" then return nil end
    local n = Call(GetNumCrafts) or 0
    if n == 0 then return nil end
    local found, meta = {}, {}
    for i = 1, n do
        local _, _, kind = Call(GetCraftInfo, i)
        if kind and kind ~= "header" then
            local itemID = ItemIDFromLink(Call(GetCraftItemLink, i))
            if itemID then
                found[itemID] = true
                meta[itemID] = { reagents = ClassicReagents(GetCraftNumReagents,
                    GetCraftReagentItemLink, GetCraftReagentInfo, i) }
            end
        end
    end
    return name, rank, max, found, meta
end

function AC.ScanTradeSkill(quiet)
    if not AC.db then return end
    if IsForeignWindow() then return end
    local c = AC.Me()
    if not c then return end

    local name, rank, max, found, meta = ScanModern()
    if not name and TradeSkillFrame and TradeSkillFrame:IsShown() then
        name, rank, max, found, meta = ScanClassicTrade()
    end
    if not name and CraftFrame and CraftFrame:IsShown() then
        name, rank, max, found, meta = ScanClassicCraft()
    end
    if not name and not (C_TradeSkillUI and C_TradeSkillUI.GetAllRecipeIDs) then
        name, rank, max, found, meta = ScanClassicTrade()
    end
    if not name or not found then return end
    AC.currentProf = name

    local p = c.profs[name]
    if not p then
        p = { recipes = {} }
        c.profs[name] = p
    end
    p.recipes = p.recipes or {}
    p.rank, p.max = rank or p.rank, max or p.max

    -- Merge: recipes are never unlearned, and a filtered or collapsed window shows fewer.
    local before, after = 0, 0
    for _, learned in pairs(p.recipes) do if learned then before = before + 1 end end
    for itemID, learned in pairs(found) do
        if learned then
            p.recipes[itemID] = true
        elseif p.recipes[itemID] == nil then
            p.recipes[itemID] = false
        end
    end
    for _, learned in pairs(p.recipes) do if learned then after = after + 1 end end
    p.scanned = time()
    p.reagents = p.reagents or {}
    p.recipeIDs = p.recipeIDs or {}
    for itemID, m in pairs(meta or {}) do
        if m.reagents and #m.reagents > 0 then p.reagents[itemID] = m.reagents end
        if m.recipeID then p.recipeIDs[itemID] = m.recipeID end
    end

    if after ~= before and not quiet then
        AC.Print(("%s: %d recipes recorded for %s."):format(name, after, AC.ShortName(AC.PlayerKey())))
    end
    AC.MarkDirty()
end
