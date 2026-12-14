-- AltCrafter: item facts, who can wear what, how good it is for an alt, and set grouping.
local _, ns = ...
local AC = ns.AC

local GetItemInfo = (C_Item and C_Item.GetItemInfo) or GetItemInfo
local GetItemInfoInstant = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
local GetItemStats = (C_Item and C_Item.GetItemStats) or GetItemStats

------------------------------------------------------------------------
-- Item info
------------------------------------------------------------------------
-- Instant facts (no server round trip): equipLoc, classID, subClassID, icon.
function AC.ItemInstant(itemID)
    if not GetItemInfoInstant then return nil end
    local ok, _, _, _, equipLoc, icon, classID, subClassID = pcall(GetItemInfoInstant, itemID)
    if not ok then return nil end
    return equipLoc, classID, subClassID, icon
end

-- Full facts once the client has the item cached; asks the server otherwise.
-- Returns name, link, quality, itemLevel, reqLevel, or nil while loading.
function AC.ItemFull(itemID)
    local ok, name, link, quality, ilvl, reqLevel = pcall(GetItemInfo, itemID)
    if ok and name then return name, link, quality, ilvl, reqLevel or 0 end
    if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, itemID) end
    return nil
end

-- Slots worth crafting for. Shirts, tabards, bags, ammo and quivers are left out.
AC.SLOT_NAME = {
    INVTYPE_HEAD = "Head", INVTYPE_NECK = "Neck", INVTYPE_SHOULDER = "Shoulder",
    INVTYPE_CHEST = "Chest", INVTYPE_ROBE = "Chest", INVTYPE_WAIST = "Waist",
    INVTYPE_LEGS = "Legs", INVTYPE_FEET = "Feet", INVTYPE_WRIST = "Wrist",
    INVTYPE_HAND = "Hands", INVTYPE_FINGER = "Finger", INVTYPE_TRINKET = "Trinket",
    INVTYPE_CLOAK = "Back", INVTYPE_WEAPON = "One-Hand", INVTYPE_SHIELD = "Shield",
    INVTYPE_2HWEAPON = "Two-Hand", INVTYPE_WEAPONMAINHAND = "Main Hand",
    INVTYPE_WEAPONOFFHAND = "Off Hand", INVTYPE_HOLDABLE = "Held In Off-hand",
    INVTYPE_RANGED = "Ranged", INVTYPE_RANGEDRIGHT = "Ranged", INVTYPE_THROWN = "Thrown",
    INVTYPE_RELIC = "Relic",
}

-- Display order of slots in the alt view.
AC.SLOT_ORDER = { "Head", "Neck", "Shoulder", "Back", "Chest", "Wrist", "Hands", "Waist", "Legs", "Feet",
                  "Finger", "Trinket", "Two-Hand", "One-Hand", "Main Hand", "Off Hand", "Shield",
                  "Held In Off-hand", "Ranged", "Thrown", "Relic" }

-- Inventory slots an equip location goes in.
local INV_SLOTS = {
    INVTYPE_HEAD = { 1 }, INVTYPE_NECK = { 2 }, INVTYPE_SHOULDER = { 3 }, INVTYPE_CHEST = { 5 },
    INVTYPE_ROBE = { 5 }, INVTYPE_WAIST = { 6 }, INVTYPE_LEGS = { 7 }, INVTYPE_FEET = { 8 },
    INVTYPE_WRIST = { 9 }, INVTYPE_HAND = { 10 }, INVTYPE_FINGER = { 11, 12 }, INVTYPE_TRINKET = { 13, 14 },
    INVTYPE_CLOAK = { 15 }, INVTYPE_WEAPON = { 16, 17 }, INVTYPE_SHIELD = { 17 }, INVTYPE_2HWEAPON = { 16 },
    INVTYPE_WEAPONMAINHAND = { 16 }, INVTYPE_WEAPONOFFHAND = { 17 }, INVTYPE_HOLDABLE = { 17 },
    INVTYPE_RANGED = { 18 }, INVTYPE_RANGEDRIGHT = { 18 }, INVTYPE_THROWN = { 18 }, INVTYPE_RELIC = { 18 },
}
AC.INV_SLOTS = INV_SLOTS

------------------------------------------------------------------------
-- Who can wear what (Classic rules)
------------------------------------------------------------------------
local ARMOR, WEAPON = 4, 2
local CLOTH, LEATHER, MAIL, PLATE, SHIELD = 1, 2, 3, 4, 6
AC.ARMOR_NAME = { [0] = "Misc", [1] = "Cloth", [2] = "Leather", [3] = "Mail", [4] = "Plate", [6] = "Shield",
                  [7] = "Libram", [8] = "Idol", [9] = "Totem" }

-- Armor subclass -> class -> level it becomes wearable.
local ARMOR_ALLOWED = {
    [LEATHER] = { WARRIOR = 1, PALADIN = 1, HUNTER = 1, ROGUE = 1, SHAMAN = 1, DRUID = 1 },
    [MAIL]    = { WARRIOR = 1, PALADIN = 1, HUNTER = 40, SHAMAN = 40 },
    [PLATE]   = { WARRIOR = 40, PALADIN = 40 },
    [SHIELD]  = { WARRIOR = 1, PALADIN = 1, SHAMAN = 1 },
    [7] = { PALADIN = 1 }, [8] = { DRUID = 1 }, [9] = { SHAMAN = 1 },
}

-- Weapon subclasses each class can learn.
-- 0 1H axe, 1 2H axe, 2 bow, 3 gun, 4 1H mace, 5 2H mace, 6 polearm, 7 1H sword, 8 2H sword,
-- 10 staff, 13 fist, 15 dagger, 16 thrown, 18 crossbow, 19 wand
local function set(...) local t = {} for _, v in ipairs({ ... }) do t[v] = true end return t end
local WEAPONS = {
    WARRIOR = set(0, 1, 2, 3, 4, 5, 6, 7, 8, 10, 13, 15, 16, 18),
    PALADIN = set(0, 1, 4, 5, 6, 7, 8),
    HUNTER  = set(0, 1, 2, 3, 6, 7, 8, 10, 13, 15, 16, 18),
    ROGUE   = set(2, 3, 4, 7, 13, 15, 16, 18),
    PRIEST  = set(4, 10, 15, 19),
    MAGE    = set(7, 10, 15, 19),
    WARLOCK = set(7, 10, 15, 19),
    SHAMAN  = set(0, 1, 4, 5, 10, 13, 15),
    DRUID   = set(4, 5, 10, 13, 15),
}

-- The armor type a class should be wearing at a level.
function AC.BestArmor(class, level)
    level = level or 1
    if class == "WARRIOR" or class == "PALADIN" then return level >= 40 and PLATE or MAIL end
    if class == "HUNTER" or class == "SHAMAN" then return level >= 40 and MAIL or LEATHER end
    if class == "ROGUE" or class == "DRUID" then return LEATHER end
    return CLOTH
end

-- Can a class wear this item at all (at some level)? Returns true, levelItBecomesWearable.
function AC.CanUse(class, equipLoc, classID, subClassID)
    if not AC.SLOT_NAME[equipLoc] then return false end
    if classID == ARMOR then
        if equipLoc == "INVTYPE_CLOAK" or subClassID == 0 or subClassID == CLOTH then return true, 1 end
        local allowed = ARMOR_ALLOWED[subClassID]
        local lvl = allowed and allowed[class]
        if lvl then return true, lvl end
        return false
    elseif classID == WEAPON then
        local w = WEAPONS[class]
        if not w then return true, 1 end -- classes we have no table for: don't hide anything
        if w[subClassID] then return true, 1 end
        return false
    end
    return true, 1
end

------------------------------------------------------------------------
-- How good an item is for a class: stat weights in "stat point" units
------------------------------------------------------------------------
local STAT_KEYS = {
    ITEM_MOD_STRENGTH_SHORT = "STR", ITEM_MOD_AGILITY_SHORT = "AGI", ITEM_MOD_STAMINA_SHORT = "STA",
    ITEM_MOD_INTELLECT_SHORT = "INT", ITEM_MOD_SPIRIT_SHORT = "SPI",
    ITEM_MOD_ATTACK_POWER_SHORT = "AP", ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "RAP",
    ITEM_MOD_SPELL_POWER_SHORT = "SP", ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "SP",
    ITEM_MOD_SPELL_HEALING_DONE_SHORT = "HEAL",
    ITEM_MOD_CRIT_RATING_SHORT = "CRIT", ITEM_MOD_CRIT_MELEE_RATING_SHORT = "CRIT",
    ITEM_MOD_CRIT_RANGED_RATING_SHORT = "CRIT", ITEM_MOD_HIT_RATING_SHORT = "HIT",
    ITEM_MOD_HIT_MELEE_RATING_SHORT = "HIT", ITEM_MOD_HIT_RANGED_RATING_SHORT = "HIT",
    ITEM_MOD_CRIT_SPELL_RATING_SHORT = "SCRIT", ITEM_MOD_HIT_SPELL_RATING_SHORT = "SHIT",
    ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "DEF", ITEM_MOD_DODGE_RATING_SHORT = "DODGE",
    ITEM_MOD_PARRY_RATING_SHORT = "PARRY", ITEM_MOD_BLOCK_RATING_SHORT = "BLOCK",
    ITEM_MOD_BLOCK_VALUE_SHORT = "BLOCKV",
    ITEM_MOD_MANA_REGENERATION_SHORT = "MP5", ITEM_MOD_POWER_REGEN0_SHORT = "MP5",
    ITEM_MOD_HEALTH_REGENERATION_SHORT = "HP5", ITEM_MOD_HEALTH_REGEN_SHORT = "HP5",
    ITEM_MOD_DAMAGE_PER_SECOND_SHORT = "DPS", RESISTANCE0_NAME = "ARMOR",
}
-- Stats that Classic items give as whole percents ("+1% crit"): a small value is a percent.
local PERCENT_STATS = { CRIT = true, HIT = true, SCRIT = true, SHIT = true, DODGE = true, PARRY = true, BLOCK = true }

local WEIGHTS = {
    WARRIOR = { STR = 2, AGI = 1.2, STA = 1.2, AP = 0.5, CRIT = 1.4, HIT = 1.4, DEF = 0.8, DODGE = 0.8,
                PARRY = 0.8, BLOCK = 0.5, BLOCKV = 0.2, HP5 = 0.5, DPS = 4, ARMOR = 0.02 },
    PALADIN = { STR = 2, AGI = 0.8, STA = 1.1, INT = 0.9, SPI = 0.3, AP = 0.5, SP = 0.6, HEAL = 0.5,
                CRIT = 1.2, HIT = 1, SCRIT = 0.6, MP5 = 1.5, DEF = 0.5, DPS = 3.5, ARMOR = 0.02 },
    HUNTER  = { AGI = 2, STR = 0.3, STA = 1, INT = 0.7, SPI = 0.2, AP = 0.4, RAP = 0.6, CRIT = 1.4,
                HIT = 1.4, MP5 = 1, DPS = 2.5, ARMOR = 0.015 },
    ROGUE   = { AGI = 2, STR = 1, STA = 1, AP = 0.5, CRIT = 1.4, HIT = 1.5, DODGE = 0.5, DPS = 4,
                ARMOR = 0.015 },
    PRIEST  = { INT = 1.4, SPI = 1.4, STA = 1, SP = 1, HEAL = 0.8, SCRIT = 1.2, SHIT = 0.8, MP5 = 2,
                DPS = 0.2, ARMOR = 0.005 },
    MAGE    = { INT = 1.5, SPI = 0.9, STA = 1, SP = 1.2, SCRIT = 1.4, SHIT = 1.4, MP5 = 1.5, DPS = 0.2,
                ARMOR = 0.005 },
    WARLOCK = { STA = 1.4, INT = 1.1, SPI = 1, SP = 1.2, SCRIT = 1, SHIT = 1.4, MP5 = 1.2, DPS = 0.2,
                ARMOR = 0.005 },
    SHAMAN  = { STR = 1.3, AGI = 0.9, INT = 1.1, STA = 1, SPI = 0.4, AP = 0.5, SP = 0.8, HEAL = 0.6,
                CRIT = 1.2, HIT = 1, SCRIT = 1, MP5 = 1.8, DPS = 3, ARMOR = 0.015 },
    DRUID   = { STR = 1, AGI = 1.1, INT = 1.1, STA = 1, SPI = 0.8, AP = 0.5, SP = 0.8, HEAL = 0.6,
                CRIT = 1.1, SCRIT = 1, MP5 = 1.5, DPS = 0.6, ARMOR = 0.015 },
}
local DEFAULT_WEIGHTS = { STR = 1, AGI = 1, STA = 1, INT = 1, SPI = 0.5, AP = 0.4, SP = 0.8, HEAL = 0.5,
                          CRIT = 1, HIT = 1, SCRIT = 1, SHIT = 1, MP5 = 1, DPS = 2, ARMOR = 0.01 }

local scoreCache = {}

-- Score of an item (link or itemID) for a class, or nil while the item is loading.
function AC.Score(item, class)
    local cacheKey = tostring(item) .. "|" .. tostring(class)
    if scoreCache[cacheKey] then return scoreCache[cacheKey] end
    local stats = AC.StatsOf(item)
    if not stats then return nil end
    local w = WEIGHTS[class] or DEFAULT_WEIGHTS
    local score = 0
    for stat, value in pairs(stats) do
        if w[stat] then
            if PERCENT_STATS[stat] and value <= 5 then value = value * 10 end
            score = score + value * w[stat]
        end
    end
    score = math.floor(score * 10 + 0.5) / 10
    scoreCache[cacheKey] = score
    return score
end

-- Does the item carry stats this class actually uses? Stamina, armor and weapon damage suit
-- everyone; every other stat counts as useful when the class weighs it at 0.5 or more, and as
-- wasted otherwise (Strength for a warlock, Intellect for a rogue). An item fits when its
-- useful stats are at least its wasted ones. Returns fits, useful, wasted (nil while loading).
local NEUTRAL = { STA = true, ARMOR = true, DPS = true, HP5 = true }
local fitCache = {}
function AC.StatFit(item, class)
    local cacheKey = tostring(item) .. "|" .. tostring(class)
    local hit = fitCache[cacheKey]
    if hit then return hit[1], hit[2], hit[3] end
    local stats = AC.StatsOf(item)
    if not stats then return nil end
    local w = WEIGHTS[class] or DEFAULT_WEIGHTS
    local useful, wasted = 0, 0
    for stat, value in pairs(stats) do
        if not NEUTRAL[stat] then
            if PERCENT_STATS[stat] and value <= 5 then value = value * 10 end
            if (w[stat] or 0) >= 0.5 then useful = useful + value else wasted = wasted + value end
        end
    end
    local fits = useful >= wasted
    fitCache[cacheKey] = { fits, useful, wasted }
    return fits, useful, wasted
end
-- Score of a crafted item for one alt, with an off-armor-type penalty.
function AC.ScoreFor(itemID, char)
    local score = AC.Score(itemID, char.class)
    if not score then return nil end
    local equipLoc, classID, subClassID = AC.ItemInstant(itemID)
    if classID == ARMOR and subClassID and equipLoc ~= "INVTYPE_CLOAK" and subClassID >= CLOTH and subClassID <= PLATE
        and subClassID < AC.BestArmor(char.class, char.level) then
        score = math.floor(score * 0.75 * 10 + 0.5) / 10
    end
    return score
end

-- How much better a crafted item is than what the alt wore when last logged in.
-- nil when the alt's gear was never recorded or an equipped item is still loading.
function AC.UpgradeOver(itemID, char)
    if not char.gear or not char.gearTime then return nil end
    local equipLoc = AC.ItemInstant(itemID)
    local slots = INV_SLOTS[equipLoc]
    local score = AC.ScoreFor(itemID, char)
    if not slots or not score then return nil end
    local function worn(slot)
        local link = char.gear[slot]
        if not link then return 0 end
        return AC.Score(link, char.class)
    end
    local current
    if equipLoc == "INVTYPE_2HWEAPON" then
        local a, b = worn(16), worn(17)
        if not a or not b then return nil end
        current = a + b
    else
        for _, slot in ipairs(slots) do
            local s = worn(slot)
            if not s then return nil end
            if not current or s < current then current = s end
        end
    end
    return score - (current or 0)
end

------------------------------------------------------------------------
-- Tooltip facts: set name and bind type (cached in AltCrafterDB.items)
------------------------------------------------------------------------
local scanTip
local function TooltipLines(itemID)
    local lines = {}
    if C_TooltipInfo and C_TooltipInfo.GetItemByID then
        local ok, data
        if type(itemID) == "string" and C_TooltipInfo.GetHyperlink then
            ok, data = pcall(C_TooltipInfo.GetHyperlink, itemID)
        else
            ok, data = pcall(C_TooltipInfo.GetItemByID, tonumber(itemID) or AC.ItemIDFromLink(itemID))
        end
        if ok and type(data) == "table" and type(data.lines) == "table" then
            for i, line in ipairs(data.lines) do lines[i] = line.leftText end
            return lines
        end
    end
    if not scanTip then
        scanTip = CreateFrame("GameTooltip", "AltCrafterScanTip", nil, "GameTooltipTemplate")
    end
    scanTip:SetOwner(WorldFrame, "ANCHOR_NONE")
    scanTip:ClearLines()
    local ok = pcall(scanTip.SetHyperlink, scanTip, type(itemID) == "string" and itemID or ("item:" .. itemID))
    if not ok then return lines end
    for i = 1, scanTip:NumLines() do
        local fs = _G["AltCrafterScanTipTextLeft" .. i]
        lines[i] = fs and fs:GetText()
    end
    scanTip:Hide()
    return lines
end

------------------------------------------------------------------------
-- Item stats as { STR = 10, SP = 12, ... }: GetItemStats, plus what only the tooltip says
-- (Classic items give spell power, crit, hit and mana regen as "Equip:" lines).
------------------------------------------------------------------------
local TOOLTIP_STATS = {
    { "^%+(%d+) Strength$", "STR" }, { "^%+(%d+) Agility$", "AGI" }, { "^%+(%d+) Stamina$", "STA" },
    { "^%+(%d+) Intellect$", "INT" }, { "^%+(%d+) Spirit$", "SPI" }, { "^(%d+) Armor$", "ARMOR" },
    { "damage and healing done by magical spells and effects by up to (%d+)", "SP" },
    { "damage done by %a+ spells and effects by up to (%d+)", "SP" },
    { "healing done by spells and effects by up to (%d+)", "HEAL" },
    { "^Equip: %+(%d+) Attack Power", "AP" }, { "Increases attack power by (%d+)", "AP" },
    { "ranged attack power by (%d+)", "RAP" },
    { "critical strike with spells by (%d+)%%", "SCRIT" },
    { "hit with spells by (%d+)%%", "SHIT" },
    { "chance to get a critical strike by (%d+)%%", "CRIT" },
    { "chance to hit by (%d+)%%", "HIT" },
    { "Restores (%d+) mana per 5 sec", "MP5" }, { "(%d+) health every 5 sec", "HP5" },
    { "Increased Defense %+(%d+)", "DEF" }, { "Defense Rating by (%d+)", "DEF" },
    { "chance to dodge an attack by (%d+)%%", "DODGE" }, { "chance to parry an attack by (%d+)%%", "PARRY" },
    { "chance to block attacks with a shield by (%d+)%%", "BLOCK" },
    { "^%(([%d%.]+) damage per second%)$", "DPS" },
}

local statsCache = {}
function AC.StatsOf(item)
    if statsCache[item] then return statsCache[item] end
    local itemID = type(item) == "number" and item or AC.ItemIDFromLink(item)
    if not itemID or not AC.ItemFull(itemID) then return nil end
    local link = item
    if type(item) == "number" then link = select(2, AC.ItemFull(item)) end
    local out = {}
    if GetItemStats and link then
        local ok, raw = pcall(GetItemStats, link)
        if ok and type(raw) == "table" then
            for key, value in pairs(raw) do
                local stat = STAT_KEYS[key]
                if stat and type(value) == "number" then out[stat] = (out[stat] or 0) + value end
            end
        end
    end
    local fromApi = {}
    for k in pairs(out) do fromApi[k] = true end
    local lines = TooltipLines(link or itemID)
    for i, text in ipairs(lines) do
        if i > 1 and type(text) == "string" and not AC.IsSecret(text) then
            text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            for _, rule in ipairs(TOOLTIP_STATS) do
                local v = text:match(rule[1])
                if v and not fromApi[rule[2]] then
                    out[rule[2]] = (out[rule[2]] or 0) + tonumber(v)
                    break
                end
            end
        end
    end
    if #lines > 0 then statsCache[item] = out end
    return out
end

-- Returns the cached { set, setMax, bop } facts for an item, or nil while it's loading.
function AC.ItemFacts(itemID)
    local cache = AC.db.items
    if cache[itemID] then return cache[itemID] end
    if not AC.ItemFull(itemID) then return nil end
    local facts = {}
    local bop = ITEM_BIND_ON_PICKUP or "Binds when picked up"
    local lines = TooltipLines(itemID)
    if #lines == 0 then return nil end
    for i, text in ipairs(lines) do
        if i > 1 and type(text) == "string" and not AC.IsSecret(text) then
            text = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")
            if text == bop then facts.bop = true end
            local setName, max = text:match("^(.-)%s*%(%d+/(%d+)%)$")
            if setName and setName ~= "" and not facts.set then
                facts.set, facts.setMax = setName, tonumber(max)
            end
        end
    end
    cache[itemID] = facts
    return facts
end

------------------------------------------------------------------------
-- Name families: crafted gear without a set bonus that is still made to match
-- ("Runecloth Robe", "Runecloth Gloves" ... -> "Runecloth").
------------------------------------------------------------------------
local SLOT_WORDS = set(
    "robe", "robes", "gloves", "boots", "belt", "bracers", "bracer", "shoulders", "shoulderpads", "pants",
    "leggings", "cloak", "cape", "vest", "tunic", "hood", "cap", "helm", "helmet", "gauntlets", "handguards",
    "breastplate", "chestpiece", "armor", "sabatons", "girdle", "mantle", "spaulders", "pauldrons",
    "wristguards", "wristbands", "bindings", "cuffs", "sash", "cord", "jerkin", "harness", "kilt", "skirt",
    "trousers", "greaves", "sandals", "slippers", "shoes", "footpads", "treads", "coif", "headband",
    "circlet", "mitts", "handwraps", "wraps", "epaulets", "amice", "coat", "jacket", "hauberk", "waistband",
    "legguards", "chestguard", "helmet", "facemask", "goggles", "stompers", "walkers", "britches", "shirt")

function AC.Family(name)
    if type(name) ~= "string" then return nil end
    local base = name:gsub("%s+of%s+.*$", "")
    local words = {}
    for w in base:gmatch("%S+") do words[#words + 1] = w end
    if #words < 2 or not SLOT_WORDS[words[#words]:lower()] then return nil end
    words[#words] = nil
    return table.concat(words, " ")
end

------------------------------------------------------------------------
-- Index: itemID -> list of { key = charKey, prof = name, learned = bool, guild = bool }
-- Guildmates' crafters are included when "Guild crafters" is ticked (or includeGuild is true).
------------------------------------------------------------------------
function AC.CraftIndex(includeGuild)
    if includeGuild == nil then includeGuild = AC.db.ui.showGuild end
    if includeGuild and AC.craftIndexGuild then return AC.craftIndexGuild end
    if not includeGuild and AC.craftIndex then return AC.craftIndex end
    local index = {}
    for key, c in pairs(AC.db.chars) do
        for profName, p in pairs(c.profs or {}) do
            for itemID, learned in pairs(p.recipes or {}) do
                local list = index[itemID]
                if not list then
                    list = {}
                    index[itemID] = list
                end
                list[#list + 1] = { key = key, prof = profName, learned = learned }
            end
        end
    end
    local g = includeGuild and AC.GuildDB and AC.GuildDB()
    for key, m in pairs(g and g.members or {}) do
        if not AC.db.chars[key] then
            for profName, p in pairs(m.profs or {}) do
                for itemID in pairs(p.recipes or {}) do
                    local list = index[itemID]
                    if not list then
                        list = {}
                        index[itemID] = list
                    end
                    list[#list + 1] = { key = key, prof = profName, learned = true, guild = true, seen = m.time or 0 }
                end
            end
        end
    end
    -- Your own characters first, then guildmates (most recently heard from first).
    for _, list in pairs(index) do
        table.sort(list, function(a, b)
            if a.learned ~= b.learned then return a.learned end
            if (a.guild or false) ~= (b.guild or false) then return not a.guild end
            if a.guild and a.seen ~= b.seen then return a.seen > b.seen end
            return a.key < b.key
        end)
    end
    if includeGuild then AC.craftIndexGuild = index else AC.craftIndex = index end
    return index
end

-- Crafters of an item that matter for an alt: learned (or unlearned if asked), and able to hand it
-- over (same realm and faction, or the alt itself for bind-on-pickup items). Guildmates included
-- when "Guild crafters" is ticked.
function AC.CraftersFor(itemID, altKey, includeUnlearned)
    local list = AC.CraftIndex()[itemID]
    if not list then return {} end
    local alt = AC.GetChar(altKey)
    local facts = AC.db.items[itemID]
    local out = {}
    for _, e in ipairs(list) do
        if e.learned or includeUnlearned then
            local c = AC.GetChar(e.key)
            local ok = true
            if alt and c then
                if facts and facts.bop then
                    ok = (e.key == altKey)
                else
                    ok = (c.realm == alt.realm and c.faction == alt.faction)
                end
            end
            if ok then out[#out + 1] = e end
        end
    end
    return out
end

------------------------------------------------------------------------
-- Queries for the window
------------------------------------------------------------------------

-- Crafted items one alt can use, for the "Gear for alt" tab.
-- opts: { minLevel, maxLevel, includeUnlearned, upgradesOnly }
-- Returns rows { itemID, slot, name, link, quality, reqLevel, score, upgrade, crafters, loading }.
function AC.GearForAlt(altKey, opts)
    local alt = AC.GetChar(altKey)
    if not alt or not alt.class then return {} end
    local rows = {}
    for itemID in pairs(AC.CraftIndex()) do
        local equipLoc, classID, subClassID, icon = AC.ItemInstant(itemID)
        local usable, fromLevel = AC.CanUse(alt.class, equipLoc, classID, subClassID)
        if usable then
            local name, link, quality, _, reqLevel = AC.ItemFull(itemID)
            if name then AC.ItemFacts(itemID) end
            local crafters = AC.CraftersFor(itemID, altKey, opts.includeUnlearned)
            if #crafters > 0 then
                local req = math.max(reqLevel or 0, fromLevel or 1)
                local inRange = not name or (req >= (opts.minLevel or 0) and req <= (opts.maxLevel or 999))
                -- Body armor only in the type the class should wear by then (no cloth for warriors).
                if inRange and name and classID == ARMOR and subClassID and subClassID >= CLOTH
                    and subClassID <= PLATE and equipLoc ~= "INVTYPE_CLOAK" then
                    inRange = subClassID == AC.BestArmor(alt.class, math.max(alt.level or 1, req))
                end
                -- Stats the class uses (no Strength gear for a warlock, no Intellect for a rogue).
                if inRange and name and AC.StatFit(itemID, alt.class) == false then
                    inRange = false
                end
                if inRange then
                    local row = {
                        itemID = itemID, icon = icon, slot = AC.SLOT_NAME[equipLoc], name = name, link = link,
                        quality = quality, reqLevel = name and req or nil, crafters = crafters,
                        loading = not name, armor = classID == ARMOR and AC.ARMOR_NAME[subClassID] or nil,
                    }
                    if name then
                        row.score = AC.ScoreFor(itemID, alt)
                        row.upgrade = AC.UpgradeOver(itemID, alt)
                    end
                    if not opts.upgradesOnly or row.loading or (row.upgrade and row.upgrade > 0) then
                        rows[#rows + 1] = row
                    end
                end
            end
        end
    end
    -- Mark the best piece per slot the alt can wear now.
    local best = {}
    for _, r in ipairs(rows) do
        if r.score and r.reqLevel and r.reqLevel <= (alt.level or 1) then
            local b = best[r.slot]
            if not b or r.score > b.score then best[r.slot] = r end
        end
    end
    for _, r in pairs(best) do r.best = true end
    return rows
end

-- Groups crafted gear into sets / matching families, bucketed by level range, for the "Sets" tab.
-- opts: { includeUnlearned, showSingles }
-- Returns list of buckets { label, low, high, groups = { { name, kind, pieces, minReq, maxReq,
--   armor, setMax, crafters = {key=true}, goodFor = { {key, now} } } } }.
function AC.SetsByLevel(opts)
    local groups, loading = {}, 0
    for itemID, list in pairs(AC.CraftIndex()) do
        local equipLoc, classID, subClassID, icon = AC.ItemInstant(itemID)
        if AC.SLOT_NAME[equipLoc] then
            local anyCrafter = false
            for _, e in ipairs(list) do
                if e.learned or opts.includeUnlearned then anyCrafter = true break end
            end
            if anyCrafter then
                local name, link, quality, _, reqLevel = AC.ItemFull(itemID)
                local facts = name and AC.ItemFacts(itemID)
                if not name or not facts then
                    loading = loading + 1
                else
                    local key, label, kind
                    if facts.set then
                        key, label, kind = "set:" .. facts.set, facts.set, "set"
                    else
                        local fam = AC.Family(name)
                        if fam and classID == ARMOR then
                            key = "fam:" .. fam .. ":" .. tostring(subClassID)
                            label, kind = fam, "family"
                        elseif opts.showSingles then
                            key, label, kind = "one:" .. itemID, name, "single"
                        end
                    end
                    if key then
                        local g = groups[key]
                        if not g then
                            g = { key = key, name = label, kind = kind, pieces = {}, crafters = {},
                                  setMax = facts.setMax, minReq = 999, maxReq = 0 }
                            groups[key] = g
                        end
                        local crafters = {}
                        for _, e in ipairs(list) do
                            if e.learned or opts.includeUnlearned then
                                crafters[#crafters + 1] = e
                                g.crafters[e.key] = true
                            end
                        end
                        g.pieces[#g.pieces + 1] = {
                            itemID = itemID, icon = icon, name = name, link = link, quality = quality,
                            reqLevel = reqLevel or 0, slot = AC.SLOT_NAME[equipLoc], crafters = crafters,
                            bop = facts.bop,
                        }
                        g.minReq = math.min(g.minReq, reqLevel or 0)
                        g.maxReq = math.max(g.maxReq, reqLevel or 0)
                        g.quality = math.max(g.quality or 0, quality or 0)
                        if classID == ARMOR and subClassID and subClassID >= CLOTH and subClassID <= PLATE and equipLoc ~= "INVTYPE_CLOAK" then
                            g.armorID = g.armorID or subClassID
                        elseif classID == WEAPON then
                            g.weapon = true
                        end
                        g.bop = g.bop or facts.bop
                    end
                end
            end
        end
    end

    -- A family needs two pieces to be worth showing as a group.
    local list = {}
    for _, g in pairs(groups) do
        if g.kind ~= "family" or #g.pieces >= 2 or opts.showSingles then
            if g.kind == "family" and #g.pieces < 2 then
                g.kind, g.name = "single", g.pieces[1].name
            end
            list[#list + 1] = g
        end
    end

    -- Which alts the group is good for: right armor type, and not outgrown.
    local keys = AC.CharKeys()
    for _, g in ipairs(list) do
        g.armor = g.armorID and AC.ARMOR_NAME[g.armorID] or (g.weapon and "Weapon") or "Any"
        g.goodFor = {}
        for _, key in ipairs(keys) do
            local c = AC.db.chars[key]
            -- Bind-on-pickup pieces can only go to the crafter.
            if c.class and (c.level or 1) <= g.maxReq + 10 and (not g.bop or g.crafters[key]) then
                local fits
                if g.armorID then
                    local lvlAtSet = math.max(c.level or 1, g.minReq)
                    fits = AC.BestArmor(c.class, lvlAtSet) == g.armorID
                else
                    fits = true
                    for _, piece in ipairs(g.pieces) do
                        local e, cl, sc = AC.ItemInstant(piece.itemID)
                        if not AC.CanUse(c.class, e, cl, sc) then fits = false break end
                    end
                end
                -- Most pieces must carry stats this class uses.
                if fits then
                    local misfit = 0
                    for _, piece in ipairs(g.pieces) do
                        if AC.StatFit(piece.itemID, c.class) == false then misfit = misfit + 1 end
                    end
                    fits = misfit * 2 <= #g.pieces
                end
                if fits then
                    g.goodFor[#g.goodFor + 1] = { key = key, now = (c.level or 1) >= g.minReq }
                end
            end
        end
        table.sort(g.pieces, function(a, b)
            if a.reqLevel ~= b.reqLevel then return a.reqLevel < b.reqLevel end
            return a.name < b.name
        end)
    end

    -- Buckets of ten levels by the group's lowest required level.
    local buckets, byLow = {}, {}
    for _, g in ipairs(list) do
        local low = math.floor(math.max(g.minReq, 0) / 10) * 10
        local b = byLow[low]
        if not b then
            b = { low = low, high = low + 9, groups = {} }
            b.label = ("Level %d - %d"):format(math.max(low, 1), low + 9)
            byLow[low] = b
            buckets[#buckets + 1] = b
        end
        b.groups[#b.groups + 1] = g
    end
    table.sort(buckets, function(a, b) return a.low < b.low end)
    local kindOrder = { set = 1, family = 2, single = 3 }
    for _, b in ipairs(buckets) do
        table.sort(b.groups, function(x, y)
            if kindOrder[x.kind] ~= kindOrder[y.kind] then return kindOrder[x.kind] < kindOrder[y.kind] end
            if x.minReq ~= y.minReq then return x.minReq < y.minReq end
            return x.name < y.name
        end)
    end
    return buckets, loading
end
