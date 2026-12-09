-- AltCrafter: minimap button. Left-click opens the window, right-click opens Sets by level,
-- drag moves it around the minimap.
local _, ns = ...
local AC = ns.AC

local ICON = "Interface\\Icons\\Trade_BlackSmithing"

local mini = CreateFrame("Button", "AltCrafterMinimapButton", Minimap)
mini:SetSize(31, 31)
mini:SetFrameStrata("MEDIUM")
mini:SetFrameLevel(8)
mini:RegisterForClicks("LeftButtonUp", "RightButtonUp")
mini:RegisterForDrag("LeftButton")
mini:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
mini:Hide()

local bg = mini:CreateTexture(nil, "BACKGROUND")
bg:SetSize(20, 20)
bg:SetPoint("TOPLEFT", 7, -5)
bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")

local icon = mini:CreateTexture(nil, "ARTWORK")
icon:SetSize(18, 18)
icon:SetPoint("TOPLEFT", 7, -6)
icon:SetTexture(ICON)
icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)

local border = mini:CreateTexture(nil, "OVERLAY")
border:SetSize(53, 53)
border:SetPoint("TOPLEFT")
border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")

-- Red badge with the number of requests this character has to craft or send.
local badge = CreateFrame("Frame", nil, mini)
badge:SetSize(16, 16)
badge:SetPoint("TOPRIGHT", 2, 2)
badge:SetFrameLevel(mini:GetFrameLevel() + 2)
local badgeBg = badge:CreateTexture(nil, "ARTWORK")
badgeBg:SetAllPoints()
badgeBg:SetTexture("Interface\\COMMON\\Indicator-Red")
local badgeText = badge:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
badgeText:SetPoint("CENTER", 0, 0)
badge:Hide()

function AC.UpdateBadge()
    if not AC.db or not AC.MyQueue then return end
    local n = #AC.MyQueue()
    badgeText:SetText(n > 9 and "9+" or tostring(n))
    badge:SetShown(n > 0)
end

local function Place()
    local angle = math.rad(AC.db.ui.minimapAngle or 200)
    local r = (Minimap:GetWidth() / 2) + 10
    mini:ClearAllPoints()
    mini:SetPoint("CENTER", Minimap, "CENTER", math.cos(angle) * r, math.sin(angle) * r)
end

function AC.ApplyMinimap()
    if not AC.db then return end
    Place()
    mini:SetShown(not AC.db.ui.minimapHidden)
    AC.UpdateBadge()
end

function AC.SetMinimapShown(shown)
    AC.db.ui.minimapHidden = not shown
    AC.ApplyMinimap()
end

local function FollowCursor()
    local mx, my = Minimap:GetCenter()
    local px, py = GetCursorPosition()
    local scale = Minimap:GetEffectiveScale()
    AC.db.ui.minimapAngle = math.deg(math.atan2(py / scale - my, px / scale - mx)) % 360
    Place()
end

local dragged = false
mini:SetScript("OnMouseDown", function() dragged = false end)
mini:SetScript("OnDragStart", function(self)
    dragged = true
    GameTooltip:Hide()
    self:SetScript("OnUpdate", FollowCursor)
end)
mini:SetScript("OnDragStop", function(self)
    self:SetScript("OnUpdate", nil)
end)
mini:SetScript("OnClick", function(_, button)
    if dragged then
        dragged = false
    elseif button == "RightButton" then
        AC.Show("sets")
    else
        AC.Toggle()
    end
end)
mini:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("AltCrafter", 0.4, 0.8, 1)
    local n = 0
    for _ in pairs(AC.db and AC.db.chars or {}) do n = n + 1 end
    GameTooltip:AddLine(("%d characters recorded"):format(n), 1, 1, 1)
    local queue = AC.MyQueue and AC.MyQueue() or {}
    if #queue > 0 then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine(("Your alts asked you to make %d item%s:"):format(#queue, #queue == 1 and "" or "s"), 1, 0.82, 0)
        for i, r in ipairs(queue) do
            if i > 6 then GameTooltip:AddLine(("...and %d more"):format(#queue - 6), 0.7, 0.7, 0.7) break end
            GameTooltip:AddDoubleLine(AC.ItemFull(r.itemID) or "...", "for " .. AC.ColoredName(r.alt), 1, 1, 1, 1, 1, 1)
        end
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Left-click: open AltCrafter", 0.5, 0.8, 1)
    GameTooltip:AddLine("Right-click: sets by level", 0.5, 0.8, 1)
    GameTooltip:AddLine("Drag: move this button", 0.5, 0.8, 1)
    GameTooltip:Show()
end)
mini:SetScript("OnLeave", GameTooltip_Hide)
