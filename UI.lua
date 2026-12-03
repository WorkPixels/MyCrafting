-- UI.lua: Side panel dock, Skillet-style difficulty bar, and controls for ProfessionsFrame & TradeSkillFrame.
local ADDON_NAME, NS = ...
local UI = {}
NS.UI = UI

local C = NS.Compat
local V = NS.VendorDB
local Q = NS.Queue

local PANEL_WIDTH = 280
local NUM_ROWS = 14
local ROW_HEIGHT = 26

local sidePanel = nil
local activeTab = "queue" -- "queue" or "shopping"
local currentParent = nil
local skillBar = nil

-- ---------------------------------------------------------------------------
-- Safe Backdrop Helper
-- ---------------------------------------------------------------------------
local function SetDialogBackdrop(frame)
    if not frame.SetBackdrop then
        if _G.BackdropTemplateMixin and _G.Mixin then
            _G.Mixin(frame, _G.BackdropTemplateMixin)
        end
    end
    if frame.SetBackdrop then
        frame:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true, tileSize = 32, edgeSize = 20,
            insets = { left = 5, right = 5, top = 5, bottom = 5 },
        })
        if frame.SetBackdropColor then
            frame:SetBackdropColor(0.04, 0.04, 0.06, 0.96)
        end
    end
end

-- ---------------------------------------------------------------------------
-- Make Default Frames Movable (ProfessionsFrame / TradeSkillFrame)
-- ---------------------------------------------------------------------------
function UI.MakeFrameMovable(frame)
    if not frame or frame.MyCraftingMovable then return end
    frame.MyCraftingMovable = true

    frame:SetMovable(true)
    frame:SetClampedToScreen(true)

    local titleContainer = frame.TitleContainer or frame
    titleContainer:EnableMouse(true)
    titleContainer:RegisterForDrag("LeftButton")

    titleContainer:HookScript("OnDragStart", function()
        frame:StartMoving()
    end)
    titleContainer:HookScript("OnDragStop", function()
        frame:StopMovingOrSizing()
        -- Re-check side panel clamping after moving
        if sidePanel and sidePanel:IsShown() and not sidePanel.userDragged then
            UI.PositionSidePanel(frame)
        end
    end)
end

-- ---------------------------------------------------------------------------
-- Smart Side Panel Positioning
-- ---------------------------------------------------------------------------
function UI.PositionSidePanel(parent)
    if not sidePanel or not parent then return end

    -- If user moved the side panel, respect their saved coordinates
    if _G.MyCraftingDB and _G.MyCraftingDB.sidePanelPos and sidePanel.userDragged then
        local p = _G.MyCraftingDB.sidePanelPos
        sidePanel:ClearAllPoints()
        sidePanel:SetPoint(p.point or "CENTER", UIParent, p.relPoint or "CENTER", p.x or 0, p.y or 0)
        return
    end

    local screenWidth = (UIParent and UIParent:GetWidth()) or GetScreenWidth() or 1920
    local parentRight = parent:GetRight() or 0

    sidePanel:ClearAllPoints()

    -- If docking to the right would go off-screen, dock to the LEFT of the window
    if (parentRight + PANEL_WIDTH + 50) > screenWidth then
        sidePanel:SetPoint("TOPRIGHT", parent, "TOPLEFT", -8, -10)
    else
        local isProfFrame = (_G.ProfessionsFrame and parent == _G.ProfessionsFrame)
        local offsetX = isProfFrame and 44 or 4
        sidePanel:SetPoint("TOPLEFT", parent, "TOPRIGHT", offsetX, -10)
    end
end

-- ---------------------------------------------------------------------------
-- Craft Cost & Vendor Profit Display
-- ---------------------------------------------------------------------------
local profitBox = nil

local function FindSlotLabel(slot)
    if slot.Label then return slot.Label end
    if slot.Text then return slot.Text end
    if slot.Name then return slot.Name end
    if slot.GetRegions then
        for _, region in ipairs({ slot:GetRegions() }) do
            if region and region.GetObjectType and region:GetObjectType() == "FontString" then
                return region
            end
        end
    end
    return nil
end

function UI.UpdateReagentSlotPrices(parent, recipe)
    local A = NS.AuctionDB
    if not A or not parent then return end
    local show = not (_G.MyCraftingDB and _G.MyCraftingDB.options and _G.MyCraftingDB.options.showCraftProfit == false)

    local cp = parent.CraftingPage
    local sf = cp and (cp.SchematicForm or cp.Schematic)
    if not sf or not sf.reagentSlotPool or not sf.reagentSlotPool.EnumerateActive then return end

    for slot in sf.reagentSlotPool:EnumerateActive() do
        local label = FindSlotLabel(slot)
        if not slot.MyCraftingPriceText then
            local fs = slot:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            local font, size, flags = fs:GetFont()
            if font and size and size > 10 then
                fs:SetFont(font, 10, flags)
            end
            fs:SetJustifyH("LEFT")
            slot.MyCraftingPriceText = fs
        end

        slot.MyCraftingPriceText:ClearAllPoints()
        local numLines = (label and label.GetNumLines and label:GetNumLines()) or 1
        local yOff = (numLines > 1) and -5 or 2
        if slot.Button then
            slot.MyCraftingPriceText:SetPoint("BOTTOMLEFT", slot.Button, "BOTTOMRIGHT", 8, yOff)
        elseif label then
            slot.MyCraftingPriceText:SetPoint("BOTTOMLEFT", label, "BOTTOMLEFT", 0, yOff)
        else
            slot.MyCraftingPriceText:SetPoint("BOTTOMLEFT", slot, "BOTTOMLEFT", 42, yOff)
        end

        if not show then
            slot.MyCraftingPriceText:Hide()
        else
            local slotSchematic = (slot.GetReagentSlotSchematic and slot:GetReagentSlotSchematic()) or slot.reagentSlotSchematic
            local reagent = slotSchematic and slotSchematic.reagents and slotSchematic.reagents[1]
            local rID = reagent and reagent.itemID
            if rID then
                local rName = C.GetItemInfo(rID) or ""
                local unitCost, source = A.GetReagentCost(rID, rName)
                if unitCost and unitCost > 0 then
                    local tag = (source == "Vendor") and "|cffffd100Vendor:|r " or "|cff66ccffAH:|r "
                    slot.MyCraftingPriceText:SetText(tag .. C.FormatMoney(unitCost))
                else
                    slot.MyCraftingPriceText:SetText("|cff808080AH: ?|r")
                end
                slot.MyCraftingPriceText:Show()
            else
                slot.MyCraftingPriceText:Hide()
            end
        end
    end
end

function UI.CreateOrUpdateProfitDisplay(parent, recipe)
    if _G.MyCraftingDB and _G.MyCraftingDB.options and _G.MyCraftingDB.options.showCraftProfit == false then
        if profitBox then profitBox:Hide() end
        return
    end
    local A = NS.AuctionDB
    if not A or not recipe then
        if profitBox then profitBox:Hide() end
        return
    end

    local cp = parent.CraftingPage
    local schematicFrame = cp and (cp.SchematicForm or cp.Schematic)
    if not profitBox then
        profitBox = CreateFrame("Frame", "MyCraftingProfitBox", schematicFrame or parent)
        profitBox:SetSize(280, 54)
        profitBox:EnableMouse(true)

        local costLine = profitBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        costLine:SetPoint("TOPLEFT", profitBox, "TOPLEFT", 0, 0)
        costLine:SetJustifyH("LEFT")
        profitBox.costLine = costLine

        local profitLine = profitBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        profitLine:SetPoint("TOPLEFT", costLine, "BOTTOMLEFT", 0, -2)
        profitLine:SetJustifyH("LEFT")
        profitBox.profitLine = profitLine

        local ahLine = profitBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        ahLine:SetPoint("TOPLEFT", profitLine, "BOTTOMLEFT", 0, -2)
        ahLine:SetJustifyH("LEFT")
        profitBox.ahLine = ahLine

        local timeLine = profitBox:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        timeLine:SetPoint("TOPLEFT", ahLine, "BOTTOMLEFT", 0, -2)
        timeLine:SetJustifyH("LEFT")
        profitBox.timeLine = timeLine

        profitBox:SetScript("OnEnter", function(self)
            local data = self.profitData
            local rec = self.recipeData
            if not data or not rec then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
            GameTooltip:SetText((rec.name or "Recipe") .. " — Cost & Profit", 1, 1, 1)
            for _, item in ipairs(data.breakdown or {}) do
                if item.lineCost then
                    GameTooltip:AddDoubleLine(
                        string.format("%dx %s", item.need, item.name),
                        string.format("%s |cff888888(%s)|r", C.FormatMoney(item.lineCost), item.source or "?"),
                        0.9, 0.9, 0.9, 1, 1, 1
                    )
                else
                    GameTooltip:AddDoubleLine(
                        string.format("%dx %s", item.need, item.name),
                        "|cff808080Not scanned (visit AH)|r",
                        0.9, 0.9, 0.9, 0.6, 0.6, 0.6
                    )
                end
            end
            GameTooltip:AddLine(" ")
            GameTooltip:AddDoubleLine("Total Craft Cost:", C.FormatMoney(data.totalCost), 1, 0.82, 0, 1, 1, 1)
            if data.vendorValue then
                GameTooltip:AddDoubleLine(string.format("Vendor Sell (%dx):", data.numMade), C.FormatMoney(data.vendorValue), 0.8, 0.8, 0.8, 1, 1, 1)
                local pColor = data.vendorProfit >= 0 and "|cff00ff00+" or "|cffff5050-"
                GameTooltip:AddDoubleLine("Vendor Profit:", pColor .. C.FormatMoney(math.abs(data.vendorProfit)) .. "|r", 1, 0.82, 0, 1, 1, 1)
            end
            if data.ahValue then
                GameTooltip:AddDoubleLine(string.format("AH Value (%s):", data.ahSource or "AH"), C.FormatMoney(data.ahValue), 0.4, 0.8, 1, 1, 1, 1)
                local aColor = data.ahProfit >= 0 and "|cff00ff00+" or "|cffff5050-"
                GameTooltip:AddDoubleLine("AH Profit (pre-cut):", aColor .. C.FormatMoney(math.abs(data.ahProfit)) .. "|r", 0.4, 0.8, 1, 1, 1, 1)
            end
            GameTooltip:Show()
        end)
        profitBox:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end

    profitBox:ClearAllPoints()
    if schematicFrame then
        profitBox:SetPoint("BOTTOMLEFT", schematicFrame, "BOTTOMLEFT", 16, 66)
    else
        profitBox:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 360, 66)
    end

    local data = A.CalculateRecipeProfit(recipe)
    if not data then
        profitBox:Hide()
        return
    end

    profitBox.profitData = data
    profitBox.recipeData = recipe

    local missingNote = data.missingCount > 0 and string.format(" |cff808080(%d mat ?)|r", data.missingCount) or ""
    if data.totalCost > 0 or data.missingCount == 0 then
        profitBox.costLine:SetText(string.format("|cffffd100Craft Cost:|r %s%s", C.FormatMoney(data.totalCost), missingNote))
    else
        profitBox.costLine:SetText("|cffffd100Craft Cost:|r |cff808080Visit AH to scan mats|r")
    end

    if data.vendorValue and data.vendorProfit then
        local sign = data.vendorProfit >= 0 and "|cff00ff00+" or "|cffff5050-"
        profitBox.profitLine:SetText(string.format(
            "|cffffd100Vendor:|r %s  (%s%s|r)",
            C.FormatMoney(data.vendorValue),
            sign,
            C.FormatMoney(math.abs(data.vendorProfit))
        ))
    else
        profitBox.profitLine:SetText("|cffffd100Vendor:|r |cff808080No sell value|r")
    end

    if data.ahValue and data.ahProfit then
        local ahSign = data.ahProfit >= 0 and "|cff00ff00+" or "|cffff5050-"
        profitBox.ahLine:SetText(string.format(
            "|cff66ccffAH:|r %s  (%s%s|r)",
            C.FormatMoney(data.ahValue),
            ahSign,
            C.FormatMoney(math.abs(data.ahProfit))
        ))
    else
        profitBox.ahLine:SetText("|cff66ccffAH:|r |cff808080Not scanned|r")
    end

    local perSec = C.GetRecipeCastTime and C.GetRecipeCastTime(recipe.id)
    if perSec and perSec > 0 then
        local lagSec = C.GetServerLagSeconds and C.GetServerLagSeconds() or 0
        local craftable = recipe.craftable or 0
        if craftable > 1 then
            profitBox.timeLine:SetText(string.format(
                "|cffaaaaaaTime:|r %s each  |  All [%d]: |cffffffff%s|r",
                C.FormatDuration(perSec),
                craftable,
                C.FormatDuration((perSec + lagSec) * craftable)
            ))
        else
            profitBox.timeLine:SetText(string.format("|cffaaaaaaTime:|r %s per craft", C.FormatDuration(perSec)))
        end
    else
        profitBox.timeLine:SetText("|cffaaaaaaTime:|r |cff808080Craft 1x to measure|r")
    end

    profitBox:Show()
    UI.UpdateReagentSlotPrices(parent, recipe)
    if _G.C_Timer and _G.C_Timer.After then
        _G.C_Timer.After(0, function()
            UI.UpdateReagentSlotPrices(parent, recipe)
        end)
    end
end

-- ---------------------------------------------------------------------------
-- Skillet-Style Recipe Difficulty Progression Bar
-- ---------------------------------------------------------------------------
function UI.CreateOrUpdateSkillBar(parent)
    local recipe = C.GetSelectedRecipe()
    UI.CreateOrUpdateProfitDisplay(parent, recipe)

    if _G.MyCraftingDB and _G.MyCraftingDB.options and _G.MyCraftingDB.options.showSkillBar == false then
        if skillBar then skillBar:Hide() end
        return
    end
    if not recipe then
        if skillBar then skillBar:Hide() end
        return
    end

    local cp = parent.CraftingPage
    local schematicFrame = cp and (cp.SchematicForm or cp.Schematic)
    local anchorTo = (schematicFrame and (schematicFrame.Name or schematicFrame.RecipeName or schematicFrame.OutputIcon)) or _G.TradeSkillSkillName

    if not skillBar then
        skillBar = CreateFrame("Frame", "MyCraftingSkillBar", schematicFrame or parent, "BackdropTemplate")
        skillBar:SetSize(240, 28)

        -- Subtle border around the bar
        local barBorder = CreateFrame("Frame", nil, skillBar, "BackdropTemplate")
        barBorder:SetSize(242, 14)
        barBorder:SetPoint("TOPLEFT", skillBar, "TOPLEFT", -1, 1)
        if not barBorder.SetBackdrop and _G.BackdropTemplateMixin and _G.Mixin then
            _G.Mixin(barBorder, _G.BackdropTemplateMixin)
        end
        if barBorder.SetBackdrop then
            barBorder:SetBackdrop({
                edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
                edgeSize = 8,
            })
            barBorder:SetBackdropBorderColor(0.4, 0.4, 0.4, 0.9)
        end

        -- Background bar
        local bg = skillBar:CreateTexture(nil, "BACKGROUND")
        bg:SetSize(240, 12)
        bg:SetPoint("TOPLEFT", skillBar, "TOPLEFT", 0, 0)
        bg:SetColorTexture(0.08, 0.08, 0.08, 0.95)
        skillBar.bg = bg

        -- 4 Colored Difficulty Segments: Orange, Yellow, Green, Gray
        local segOrange = skillBar:CreateTexture(nil, "ARTWORK")
        segOrange:SetHeight(12)
        segOrange:SetPoint("LEFT", bg, "LEFT", 0, 0)
        segOrange:SetColorTexture(0.95, 0.45, 0.10, 0.9)
        skillBar.segOrange = segOrange

        local segYellow = skillBar:CreateTexture(nil, "ARTWORK")
        segYellow:SetHeight(12)
        segYellow:SetPoint("LEFT", segOrange, "RIGHT", 0, 0)
        segYellow:SetColorTexture(0.95, 0.85, 0.10, 0.9)
        skillBar.segYellow = segYellow

        local segGreen = skillBar:CreateTexture(nil, "ARTWORK")
        segGreen:SetHeight(12)
        segGreen:SetPoint("LEFT", segYellow, "RIGHT", 0, 0)
        segGreen:SetColorTexture(0.20, 0.80, 0.20, 0.9)
        skillBar.segGreen = segGreen

        local segGray = skillBar:CreateTexture(nil, "ARTWORK")
        segGray:SetHeight(12)
        segGray:SetPoint("LEFT", segGreen, "RIGHT", 0, 0)
        segGray:SetColorTexture(0.45, 0.45, 0.45, 0.9)
        skillBar.segGray = segGray

        -- Individual threshold labels centered on each color segment
        local function CreateSegLabel(seg)
            local lbl = skillBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            lbl:SetPoint("CENTER", seg, "CENTER", 0, 0)
            lbl:SetShadowOffset(1, -1)
            lbl:SetShadowColor(0, 0, 0, 1)
            return lbl
        end
        skillBar.labelOrange = CreateSegLabel(segOrange)
        skillBar.labelYellow = CreateSegLabel(segYellow)
        skillBar.labelGreen  = CreateSegLabel(segGreen)
        skillBar.labelGray   = CreateSegLabel(segGray)

        -- Status Line below the bar (e.g. "Orange (100%) - Turns Gray at 185")
        local statusText = skillBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        statusText:SetPoint("TOPLEFT", bg, "BOTTOMLEFT", 0, -2)
        skillBar.statusText = statusText

        -- Current Skill Needle / Pip (crisp texture instead of Unicode glyph)
        local cursor = skillBar:CreateTexture(nil, "OVERLAY")
        cursor:SetSize(2, 16)
        cursor:SetColorTexture(1, 1, 1, 1)
        skillBar.cursor = cursor

        -- Tooltip on hover
        skillBar:EnableMouse(true)
        skillBar:SetScript("OnEnter", function(self)
            if self.data then
                GameTooltip:SetOwner(self, "ANCHOR_TOP")
                GameTooltip:SetText(self.data.name .. " — Skill Difficulty", 1, 1, 1)
                GameTooltip:AddLine(string.format("|cffff8040Orange:|r  %d - %d  (100%% Skill-Up)", self.data.orange, math.max(self.data.orange, self.data.yellow - 1)))
                GameTooltip:AddLine(string.format("|cffffff00Yellow:|r  %d - %d  (High Chance)", self.data.yellow, math.max(self.data.yellow, self.data.green - 1)))
                GameTooltip:AddLine(string.format("|cff40c040Green:|r   %d - %d  (Low Chance)", self.data.green, math.max(self.data.green, self.data.gray - 1)))
                GameTooltip:AddLine(string.format("|cff808080Gray:|r    %d+  (0%% Chance — Obsolete)", self.data.gray))
                GameTooltip:AddLine(" ")
                local profName, curSkill, maxSkill = C.GetProfessionInfo()
                GameTooltip:AddLine(string.format("Your %s: |cffffffff%d / %d|r", profName, curSkill, maxSkill), 0.8, 0.8, 0.8)
                GameTooltip:Show()
            end
        end)
        skillBar:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end

    -- Position cleanly above MyCraftingProfitBox (or bottom-left of SchematicForm) with zero overlap
    skillBar:ClearAllPoints()
    if profitBox and profitBox:IsShown() then
        skillBar:SetPoint("BOTTOMLEFT", profitBox, "TOPLEFT", 0, 8)
    elseif schematicFrame then
        skillBar:SetPoint("BOTTOMLEFT", schematicFrame, "BOTTOMLEFT", 16, 66)
    elseif anchorTo then
        skillBar:SetPoint("TOPLEFT", anchorTo, "BOTTOMLEFT", 0, -18)
    else
        skillBar:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 360, 66)
    end

    local profName, curSkill = C.GetProfessionInfo()
    curSkill = curSkill or 0

    -- Calculate threshold numbers
    local orange, yellow, green, gray = C.GetRecipeDifficultyThresholds(recipe.id, curSkill, recipe.diffLevel)
    if not orange or not gray or gray <= orange then
        skillBar:Hide()
        return
    end

    local TOTAL_WIDTH = 240
    local GRAY_CAP = 28
    local activeWidth = TOTAL_WIDTH - GRAY_CAP
    local totalSpan = math.max(1, gray - orange)

    local orangeWidth = math.max(18, math.floor(((yellow - orange) / totalSpan) * activeWidth))
    local yellowWidth = math.max(18, math.floor(((green - yellow) / totalSpan) * activeWidth))
    local greenWidth = math.max(18, activeWidth - orangeWidth - yellowWidth)
    local grayWidth = TOTAL_WIDTH - (orangeWidth + yellowWidth + greenWidth)

    skillBar.segOrange:SetWidth(orangeWidth)
    skillBar.segYellow:SetWidth(yellowWidth)
    skillBar.segGreen:SetWidth(greenWidth)
    skillBar.segGray:SetWidth(grayWidth)

    -- Overlaid numbers centered on each color segment
    skillBar.labelOrange:SetText(tostring(orange))
    skillBar.labelYellow:SetText(tostring(yellow))
    skillBar.labelGreen:SetText(tostring(green))
    skillBar.labelGray:SetText(tostring(gray))

    -- Status label using actual recipe difficulty so it always matches the list
    local diff = recipe.diffLevel
    local stateMsg = ""
    if diff == 4 or (not diff and curSkill < yellow) then
        stateMsg = string.format("|cffff8040Orange (100%% Skill-Up)|r — Turns Gray at |cffffffff%d|r", gray)
    elseif diff == 3 or (not diff and curSkill < green) then
        stateMsg = string.format("|cffffff00Yellow (High Chance)|r — Turns Gray at |cffffffff%d|r", gray)
    elseif diff == 2 or (not diff and curSkill < gray) then
        stateMsg = string.format("|cff40c040Green (Low Chance)|r — Turns Gray at |cffffffff%d|r", gray)
    else
        stateMsg = string.format("|cff808080Gray (0%% Skill-Up — Obsolete at %d)|r", gray)
    end
    skillBar.statusText:SetText(stateMsg)

    -- Piecewise cursor position mapped to the actual rendered segment widths
    local cursorX = 0
    if curSkill >= gray then
        cursorX = activeWidth + 4
    elseif curSkill >= green then
        local span = math.max(1, gray - green)
        local frac = math.min(1, math.max(0, (curSkill - green) / span))
        cursorX = orangeWidth + yellowWidth + math.floor(frac * greenWidth)
    elseif curSkill >= yellow then
        local span = math.max(1, green - yellow)
        local frac = math.min(1, math.max(0, (curSkill - yellow) / span))
        cursorX = orangeWidth + math.floor(frac * yellowWidth)
    else
        local span = math.max(1, yellow - orange)
        local frac = math.min(1, math.max(0, (curSkill - orange) / span))
        cursorX = math.floor(frac * orangeWidth)
    end
    skillBar.cursor:ClearAllPoints()
    skillBar.cursor:SetPoint("CENTER", skillBar.bg, "LEFT", cursorX, 0)

    skillBar.data = {
        name = recipe.name,
        orange = orange,
        yellow = yellow,
        green = green,
        gray = gray,
    }

    skillBar:Show()
end

-- ---------------------------------------------------------------------------
-- Create or Retrieve the Side Panel Dock
-- ---------------------------------------------------------------------------
function UI.GetSidePanel(parent)
    if sidePanel then
        if parent and sidePanel:GetParent() ~= parent then
            sidePanel:SetParent(parent)
            currentParent = parent
            UI.PositionSidePanel(parent)
            local h = (parent.GetHeight and parent:GetHeight()) or 490
            if h > 200 then
                sidePanel:SetHeight(h - 10)
            end
        end
        return sidePanel
    end

    parent = parent or _G.ProfessionsFrame or _G.TradeSkillFrame or _G.CraftFrame or UIParent
    currentParent = parent

    sidePanel = CreateFrame("Frame", "MyCraftingSidePanel", parent, "BackdropTemplate")
    sidePanel:SetWidth(PANEL_WIDTH)
    local initialHeight = (parent.GetHeight and parent:GetHeight()) or 490
    if initialHeight < 200 then initialHeight = 490 end
    sidePanel:SetHeight(initialHeight - 10)

    UI.PositionSidePanel(parent)
    SetDialogBackdrop(sidePanel)
    sidePanel:SetFrameStrata("DIALOG")
    sidePanel:EnableMouse(true)
    sidePanel:SetMovable(true)
    sidePanel:SetClampedToScreen(true)

    -- Drag Header Bar
    local dragBar = CreateFrame("Frame", nil, sidePanel)
    dragBar:SetSize(PANEL_WIDTH - 30, 24)
    dragBar:SetPoint("TOPLEFT", sidePanel, "TOPLEFT", 4, -4)
    dragBar:EnableMouse(true)
    dragBar:RegisterForDrag("LeftButton")
    dragBar:SetScript("OnDragStart", function()
        sidePanel:StartMoving()
    end)
    dragBar:SetScript("OnDragStop", function()
        sidePanel:StopMovingOrSizing()
        sidePanel.userDragged = true
        local point, _, relPoint, x, y = sidePanel:GetPoint()
        _G.MyCraftingDB = _G.MyCraftingDB or {}
        _G.MyCraftingDB.sidePanelPos = { point = point, relPoint = relPoint, x = x, y = y }
    end)

    -- Header / Title
    local title = dragBar:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("LEFT", dragBar, "LEFT", 8, 0)
    title:SetText("|cff33ff99MyCrafting|r")
    sidePanel.title = title

    local dragHint = dragBar:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    dragHint:SetPoint("LEFT", title, "RIGHT", 6, 0)
    dragHint:SetText("(drag)")

    -- Close (collapse) side panel button
    local closeBtn = CreateFrame("Button", nil, sidePanel, "UIPanelCloseButton")
    closeBtn:SetSize(22, 22)
    closeBtn:SetPoint("TOPRIGHT", sidePanel, "TOPRIGHT", -4, -6)
    closeBtn:SetScript("OnClick", function()
        sidePanel:Hide()
        if _G.MyCraftingDB and _G.MyCraftingDB.options then
            _G.MyCraftingDB.options.sidePanelOpen = false
        end
        if currentParent and currentParent.MyCraftingSideTab then
            currentParent.MyCraftingSideTab:SetText("Queue >>")
        end
    end)
    sidePanel.closeBtn = closeBtn

    -- Config button
    local configBtn = CreateFrame("Button", nil, sidePanel, "UIPanelButtonTemplate")
    configBtn:SetSize(48, 18)
    configBtn:SetPoint("RIGHT", closeBtn, "LEFT", -2, 0)
    configBtn:SetText("Config")
    configBtn:SetScript("OnClick", function()
        if NS.Options and NS.Options.Toggle then
            NS.Options.Toggle()
        end
    end)
    sidePanel.configBtn = configBtn

    -- Tabs: [Queue (N)] / [Shopping] / [Profit]
    local tabQueue = CreateFrame("Button", nil, sidePanel, "UIPanelButtonTemplate")
    tabQueue:SetSize(86, 22)
    tabQueue:SetPoint("TOPLEFT", dragBar, "BOTTOMLEFT", 4, -6)
    tabQueue:SetText("Queue (0)")
    tabQueue:SetScript("OnClick", function()
        activeTab = "queue"
        UI.Refresh()
    end)
    sidePanel.tabQueue = tabQueue

    local tabShopping = CreateFrame("Button", nil, sidePanel, "UIPanelButtonTemplate")
    tabShopping:SetSize(86, 22)
    tabShopping:SetPoint("LEFT", tabQueue, "RIGHT", 3, 0)
    tabShopping:SetText("Shopping")
    tabShopping:SetScript("OnClick", function()
        activeTab = "shopping"
        UI.Refresh()
    end)
    sidePanel.tabShopping = tabShopping

    local function AnnounceProfitScan()
        local profParent = _G.ProfessionsFrame or _G.TradeSkillFrame or _G.CraftFrame
        local filterProf = (profParent and profParent:IsShown()) and C.GetProfessionInfo() or nil
        local scopeLabel = filterProf or "your cached"
        DEFAULT_CHAT_FRAME:AddMessage(string.format("|cff33ff99MyCrafting:|r Scanning %s recipes for profitable vendor crafts...", scopeLabel))
        if NS.AuctionDB and NS.AuctionDB.GetProfitableVendorCrafts then
            local results = NS.AuctionDB.GetProfitableVendorCrafts(filterProf)
            if #results > 0 then
                DEFAULT_CHAT_FRAME:AddMessage(string.format("|cff33ff99MyCrafting:|r Found %d profitable vendor craft(s).", #results))
            elseif NS.AuctionDB.GetPriceCount and NS.AuctionDB.GetPriceCount() == 0 then
                DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99MyCrafting:|r Found 0 profitable crafts (no AH prices cached yet — visit the AH or click Scan AH Mats).")
            else
                DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99MyCrafting:|r Found 0 profitable vendor crafts right now.")
            end
        end
    end
    UI.AnnounceProfitScan = AnnounceProfitScan

    local tabProfit = CreateFrame("Button", nil, sidePanel, "UIPanelButtonTemplate")
    tabProfit:SetSize(80, 22)
    tabProfit:SetPoint("LEFT", tabShopping, "RIGHT", 3, 0)
    tabProfit:SetText("Profit")
    tabProfit:SetScript("OnClick", function()
        activeTab = "profit"
        UI.Refresh()
        AnnounceProfitScan()
    end)
    sidePanel.tabProfit = tabProfit

    -- Scroll Area
    local scrollFrame = CreateFrame("ScrollFrame", "MyCraftingSideScroll", sidePanel, "FauxScrollFrameTemplate")
    scrollFrame:SetSize(236, 370)
    scrollFrame:SetPoint("TOPLEFT", tabQueue, "BOTTOMLEFT", 0, -8)
    scrollFrame:SetScript("OnVerticalScroll", function(self, offset)
        FauxScrollFrame_OnVerticalScroll(self, offset, ROW_HEIGHT, UI.Refresh)
    end)
    sidePanel.scrollFrame = scrollFrame

    -- Rows
    sidePanel.rows = {}
    for i = 1, NUM_ROWS do
        local row = CreateFrame("Frame", nil, sidePanel)
        row:SetSize(248, ROW_HEIGHT)
        row:SetPoint("TOPLEFT", tabQueue, "BOTTOMLEFT", 0, -6 - (i - 1) * ROW_HEIGHT)

        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(20, 20)
        icon:SetPoint("LEFT", row, "LEFT", 2, 0)
        row.icon = icon

        local iconBtn = CreateFrame("Button", nil, row)
        iconBtn:SetAllPoints(icon)
        row.iconBtn = iconBtn

        local text = row:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
        text:SetPoint("LEFT", icon, "RIGHT", 6, 0)
        text:SetPoint("RIGHT", row, "RIGHT", -54, 0)
        text:SetJustifyH("LEFT")
        text:SetWordWrap(false)
        row.text = text

        -- Plus button (for queue or profit tab)
        local btnPlus = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        btnPlus:SetSize(16, 16)
        btnPlus:SetPoint("RIGHT", row, "RIGHT", -34, 0)
        btnPlus:SetText("+")
        btnPlus:SetScript("OnClick", function()
            if row.profitRecipe then
                local delta = _G.IsShiftKeyDown() and 5 or 1
                Q.Add(row.profitRecipe, delta)
                UI.Refresh()
            elseif row.queueIndex then
                local list = Q.GetList()
                local item = list[row.queueIndex]
                if item then
                    local delta = _G.IsShiftKeyDown() and 5 or 1
                    Q.SetCount(row.queueIndex, item.count + delta)
                end
            end
        end)
        row.btnPlus = btnPlus

        -- Minus button (for queue)
        local btnMinus = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
        btnMinus:SetSize(16, 16)
        btnMinus:SetPoint("RIGHT", row, "RIGHT", -18, 0)
        btnMinus:SetText("-")
        btnMinus:SetScript("OnClick", function()
            if row.queueIndex then
                local list = Q.GetList()
                local item = list[row.queueIndex]
                if item then
                    local delta = _G.IsShiftKeyDown() and 5 or 1
                    Q.SetCount(row.queueIndex, item.count - delta)
                end
            end
        end)
        row.btnMinus = btnMinus

        -- Remove button (for queue)
        local btnRemove = CreateFrame("Button", nil, row, "UIPanelCloseButton")
        btnRemove:SetSize(18, 18)
        btnRemove:SetPoint("RIGHT", row, "RIGHT", 0, 0)
        btnRemove:SetScript("OnClick", function()
            if row.queueIndex then
                Q.Remove(row.queueIndex)
            end
        end)
        row.btnRemove = btnRemove

        row:Hide()
        table.insert(sidePanel.rows, row)
    end

    -- Bottom Queue Controls
    local queueControls = CreateFrame("Frame", nil, sidePanel)
    queueControls:SetSize(256, 36)
    queueControls:SetPoint("BOTTOMLEFT", sidePanel, "BOTTOMLEFT", 12, 10)
    sidePanel.queueControls = queueControls

    local btnRunQueue = CreateFrame("Button", "MyCraftingCraftQueueBtn", queueControls, "UIPanelButtonTemplate")
    btnRunQueue:SetSize(116, 26)
    btnRunQueue:SetPoint("LEFT", queueControls, "LEFT", 0, 0)
    btnRunQueue:SetText("|cff00ff00Craft Queue|r")
    btnRunQueue:SetScript("OnClick", function()
        if Q.ToggleRun then
            Q.ToggleRun()
        end
        UI.UpdateQueueButtons()
    end)
    sidePanel.btnRunQueue = btnRunQueue

    local btnClearQueue = CreateFrame("Button", nil, queueControls, "UIPanelButtonTemplate")
    btnClearQueue:SetSize(60, 26)
    btnClearQueue:SetPoint("LEFT", btnRunQueue, "RIGHT", 6, 0)
    btnClearQueue:SetText("Clear")
    btnClearQueue:SetScript("OnClick", function()
        Q.Clear()
    end)
    sidePanel.btnClearQueue = btnClearQueue

    -- Bottom Shopping Controls
    local shopControls = CreateFrame("Frame", nil, sidePanel)
    shopControls:SetSize(256, 36)
    shopControls:SetPoint("BOTTOMLEFT", sidePanel, "BOTTOMLEFT", 12, 10)
    shopControls:Hide()
    sidePanel.shopControls = shopControls

    local btnShareChat = CreateFrame("Button", nil, shopControls, "UIPanelButtonTemplate")
    btnShareChat:SetSize(110, 26)
    btnShareChat:SetPoint("LEFT", shopControls, "LEFT", 0, 0)
    btnShareChat:SetText("Share Chat")
    btnShareChat:SetScript("OnClick", function()
        local channel = "SELF"
        if _G.IsInRaid and _G.IsInRaid() then channel = "RAID"
        elseif _G.IsInGroup and _G.IsInGroup() then channel = "PARTY"
        end
        Q.ShareToChat(channel)
    end)

    local btnBuyVendor = CreateFrame("Button", nil, shopControls, "UIPanelButtonTemplate")
    btnBuyVendor:SetSize(110, 26)
    btnBuyVendor:SetPoint("LEFT", btnShareChat, "RIGHT", 6, 0)
    btnBuyVendor:SetText("Buy Vendor")
    btnBuyVendor:SetScript("OnClick", function()
        local sList = Q.GetShoppingList()
        local matches, totalCost = V.ScanMerchantForShoppingList(sList)
        if #matches == 0 then
            DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99MyCrafting:|r Merchant does not sell any needed shopping list reagents (or merchant window not open).")
        else
            local buyFn = V.BuyItemsWithVerification or V.BuyItems
            local count = buyFn(matches, function()
                UI.Refresh()
            end)
            DEFAULT_CHAT_FRAME:AddMessage(string.format("|cff33ff99MyCrafting:|r Purchased %d reagent(s) for %s.", count, C.FormatMoney(totalCost)))
            UI.Refresh()
        end
    end)

    Q.RegisterListener(function(event)
        UI.Refresh()
        UI.UpdateQueueButtons()
    end)

    return sidePanel
end

-- Calculates max crafts possible using non-vendor reagents in bags (ignoring missing vendor mats)
local function GetQueueAllCount(recipe)
    if not recipe or not recipe.reagents or #recipe.reagents == 0 then
        return 0, nil, {}
    end

    local maxCrafts = nil
    local missingNonVendor = nil
    local vendorMats = {}

    for _, r in ipairs(recipe.reagents) do
        local rID = r.itemID or r.id or C.GetItemIDFromLink(r.link)
        local req = math.max(1, r.count or r.need or 1)
        local have = C.GetItemCount(rID or r.name, false)
        local isVendor = V.IsVendorReagent(rID, r.name)

        if isVendor then
            table.insert(vendorMats, {
                name = r.name or "Vendor Reagent",
                req = req,
                have = have,
            })
        else
            local possible = math.floor(have / req)
            if not maxCrafts or possible < maxCrafts then
                maxCrafts = possible
            end
            if possible <= 0 and not missingNonVendor then
                missingNonVendor = r.name or "materials"
            end
        end
    end

    if maxCrafts == nil then
        maxCrafts = math.max(1, recipe.craftable or 1)
    end

    return maxCrafts, missingNonVendor, vendorMats
end

-- ---------------------------------------------------------------------------
-- Injected [+ Queue] Button on ProfessionsFrame & TradeSkillFrame
-- ---------------------------------------------------------------------------
function UI.InjectQueueButton(parent)
    if not parent or parent.MyCraftingQueueBtn then return end

    local cp = parent.CraftingPage
    local btnQueue = CreateFrame("Button", "MyCraftingQueueButton", cp or parent, "UIPanelButtonTemplate")
    btnQueue:SetSize(74, 22)

    -- Anchor above CreateAllButton cleanly without overlapping recipe list
    if cp and cp.CreateAllButton then
        btnQueue:SetPoint("BOTTOMLEFT", cp.CreateAllButton, "TOPLEFT", 64, 6)
    elseif _G.TradeSkillCreateAllButton then
        btnQueue:SetPoint("BOTTOMLEFT", _G.TradeSkillCreateAllButton, "TOPLEFT", 64, 6)
    else
        btnQueue:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -175, 14)
    end

    -- Dedicated Queue Quantity EditBox (works even when you have 0 mats!)
    local qtyBox = CreateFrame("EditBox", "MyCraftingQueueQtyBox", cp or parent, "InputBoxTemplate")
    qtyBox:SetSize(32, 20)
    qtyBox:SetPoint("RIGHT", btnQueue, "LEFT", -6, 0)
    qtyBox:SetAutoFocus(false)
    qtyBox:SetNumeric(true)
    qtyBox:SetNumber(1)
    qtyBox:SetJustifyH("CENTER")
    qtyBox:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
        btnQueue:Click()
    end)
    qtyBox:SetScript("OnEscapePressed", function(self)
        self:ClearFocus()
    end)
    parent.MyCraftingQueueQtyBox = qtyBox

    btnQueue:SetText("+ Queue")
    btnQueue:SetScript("OnClick", function()
        local recipe = C.GetSelectedRecipe()
        if not recipe then
            DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99MyCrafting:|r No craftable recipe selected.")
            return
        end
        local qBoxCount = qtyBox:GetNumber() or 1
        local blizzCount = C.GetSelectedCount() or 1
        local count = (qBoxCount > 1) and qBoxCount or blizzCount
        if count < 1 then count = 1 end

        Q.Add(recipe, count)

        local panel = UI.GetSidePanel(parent)
        panel:Show()
        activeTab = "queue"
        UI.Refresh()
        if parent.MyCraftingSideTab then
            parent.MyCraftingSideTab:SetText("<<")
        end
        DEFAULT_CHAT_FRAME:AddMessage(string.format("|cff33ff99MyCrafting:|r Queued %dx %s.", count, recipe.name))
        C.PlaySound(SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856)
    end)
    btnQueue:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Add to Crafting Queue", 1, 1, 1)
        GameTooltip:AddLine("Queues the currently selected recipe and count into the MyCrafting side panel.", 0.8, 0.8, 0.8, true)
        GameTooltip:Show()
    end)
    btnQueue:SetScript("OnLeave", function() GameTooltip:Hide() end)

    parent.MyCraftingQueueBtn = btnQueue

    -- [Queue All] Button next to [+ Queue] (queues max crafts ignoring missing vendor mats)
    local btnQueueAll = CreateFrame("Button", "MyCraftingQueueAllButton", cp or parent, "UIPanelButtonTemplate")
    btnQueueAll:SetSize(76, 22)
    btnQueueAll:SetPoint("LEFT", btnQueue, "RIGHT", 4, 0)
    btnQueueAll:SetText("Queue All")
    btnQueueAll:SetScript("OnClick", function()
        local recipe = C.GetSelectedRecipe()
        if not recipe then
            DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99MyCrafting:|r No craftable recipe selected.")
            return
        end

        local count, missingNonVendor, vendorMats = GetQueueAllCount(recipe)
        if not count or count <= 0 then
            DEFAULT_CHAT_FRAME:AddMessage(string.format(
                "|cff33ff99MyCrafting:|r Missing non-vendor reagent (%s) to Queue All for %s.",
                missingNonVendor or "materials",
                recipe.name or "recipe"
            ))
            return
        end

        Q.Add(recipe, count)

        local panel = UI.GetSidePanel(parent)
        panel:Show()
        activeTab = "queue"
        UI.Refresh()
        if parent.MyCraftingSideTab then
            parent.MyCraftingSideTab:SetText("<<")
        end

        local needParts = {}
        for _, vm in ipairs(vendorMats) do
            local need = math.max(0, (vm.req * count) - vm.have)
            if need > 0 then
                table.insert(needParts, string.format("%dx %s", need, vm.name))
            end
        end

        if #needParts > 0 then
            DEFAULT_CHAT_FRAME:AddMessage(string.format(
                "|cff33ff99MyCrafting:|r Queued %dx %s (vendor mats to buy: %s).",
                count, recipe.name, table.concat(needParts, ", ")
            ))
        else
            DEFAULT_CHAT_FRAME:AddMessage(string.format("|cff33ff99MyCrafting:|r Queued %dx %s.", count, recipe.name))
        end
        C.PlaySound(SOUNDKIT and SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON or 856)
    end)
    btnQueueAll:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Queue All (Include Buyable Vendor Mats)", 1, 1, 1)
        local recipe = C.GetSelectedRecipe()
        if recipe then
            local count, missingNonVendor, vendorMats = GetQueueAllCount(recipe)
            if count and count > 0 then
                GameTooltip:AddLine(string.format("Queues |cffffffff%dx %s|r using your non-vendor mats.", count, recipe.name), 0.2, 1, 0.5, true)
                for _, vm in ipairs(vendorMats) do
                    local need = math.max(0, (vm.req * count) - vm.have)
                    if need > 0 then
                        GameTooltip:AddLine(string.format("Vendor to buy: |cffffd100%dx %s|r", need, vm.name), 1, 0.85, 0.2)
                    end
                end
            else
                GameTooltip:AddLine(string.format("Missing non-vendor mat: |cffff5050%s|r", missingNonVendor or "materials"), 1, 0.4, 0.4, true)
            end
        else
            GameTooltip:AddLine("Select a recipe to queue as many as your non-vendor reagents allow.", 0.8, 0.8, 0.8, true)
        end
        GameTooltip:Show()
    end)
    btnQueueAll:SetScript("OnLeave", function() GameTooltip:Hide() end)
    parent.MyCraftingQueueAllBtn = btnQueueAll

    local closeBtn = parent.CloseButton or _G.TradeSkillFrameCloseButton or _G.CraftFrameCloseButton
    local titleLevel = (parent.TitleContainer and parent.TitleContainer:GetFrameLevel() or parent:GetFrameLevel()) + 5

    -- Config Cog Button to the left of the [X] close button
    if not parent.MyCraftingCogBtn then
        local cogBtn = CreateFrame("Button", nil, parent)
        cogBtn:SetSize(20, 20)
        cogBtn:SetFrameLevel(titleLevel)
        if closeBtn then
            cogBtn:SetPoint("RIGHT", closeBtn, "LEFT", -2, 0)
        else
            cogBtn:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -30, -5)
        end
        cogBtn:SetNormalTexture("Interface\\Buttons\\UI-OptionsButton")
        cogBtn:SetPushedTexture("Interface\\Buttons\\UI-OptionsButton")
        cogBtn:GetPushedTexture():SetTexCoord(0.06, 0.94, 0.06, 0.94)
        cogBtn:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        cogBtn:SetScript("OnClick", function()
            if NS.Options and NS.Options.Toggle then
                NS.Options.Toggle()
            end
        end)
        cogBtn:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("MyCrafting Options")
            GameTooltip:Show()
        end)
        cogBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
        parent.MyCraftingCogBtn = cogBtn
    end

    -- Side Tab Button to Toggle Side Panel (to the left of the cog wheel)
    if not parent.MyCraftingSideTab then
        local sideTab = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
        sideTab:SetSize(62, 20)
        sideTab:SetFrameLevel(titleLevel)
        sideTab:SetPoint("RIGHT", parent.MyCraftingCogBtn, "LEFT", -4, 0)
        sideTab:SetText("Queue >>")
        sideTab:SetScript("OnClick", function(self)
            local panel = UI.GetSidePanel(parent)
            if panel:IsShown() then
                panel:Hide()
                self:SetText("Queue >>")
                if _G.MyCraftingDB and _G.MyCraftingDB.options then
                    _G.MyCraftingDB.options.sidePanelOpen = false
                end
            else
                UI.PositionSidePanel(parent)
                panel:Show()
                self:SetText("<<")
                if _G.MyCraftingDB and _G.MyCraftingDB.options then
                    _G.MyCraftingDB.options.sidePanelOpen = true
                end
                UI.Refresh()
            end
        end)
        sideTab:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Toggle MyCrafting Queue & Shopping Panel")
            GameTooltip:Show()
        end)
        sideTab:SetScript("OnLeave", function() GameTooltip:Hide() end)
        parent.MyCraftingSideTab = sideTab
    end
end

-- ---------------------------------------------------------------------------
-- Enhance Tooltips with Bag/Bank counts and Sub-Recipe Navigation
-- ---------------------------------------------------------------------------
local tooltipHooked = false
function UI.HookTooltips()
    if tooltipHooked then return end
    tooltipHooked = true

    if _G.GameTooltip and _G.GameTooltip.SetRecipeReagentItem then
        hooksecurefunc(_G.GameTooltip, "SetRecipeReagentItem", function(self, recipeID, reagentIndex)
            if _G.MyCraftingDB and _G.MyCraftingDB.options and _G.MyCraftingDB.options.showReagentTooltips == false then
                return
            end
            local allRecipes, known = C.GetAllRecipes()
            local schematic = CTS and CTS.GetRecipeSchematic and CTS.GetRecipeSchematic(recipeID, false)
            if schematic and schematic.reagentSlotSchematics and schematic.reagentSlotSchematics[reagentIndex] then
                local slot = schematic.reagentSlotSchematics[reagentIndex]
                if slot.reagents and slot.reagents[1] then
                    local rID = slot.reagents[1].itemID
                    local rName = C.GetItemInfo(rID) or ""
                    local bankDB = _G.MyCraftingDB and _G.MyCraftingDB.bankInventory or {}
                    local bankCount = rID and bankDB[rID] or 0
                    local bagCount = C.GetItemCount(rID, false)

                    self:AddLine(" ")
                    self:AddLine(string.format("In Bags: |cffffffff%d|r  |  In Bank: |cffffffff%d|r", bagCount, bankCount), 0.7, 0.7, 0.7)

                    local isVendor, vCost = V.IsVendorReagent(rID, rName)
                    if isVendor then
                        self:AddLine(string.format("|cffffd100Sold by vendors (%s each)|r", C.FormatMoney(vCost)), 1, 0.8, 0)
                    end

                    if NS.AuctionDB and NS.AuctionDB.GetPrice then
                        local ahPrice, ahSource = NS.AuctionDB.GetPrice(rID)
                        if ahPrice and ahPrice > 0 then
                            self:AddLine(string.format("|cff66ccff%s:|r %s each", ahSource or "AH", C.FormatMoney(ahPrice)), 0.4, 0.8, 1)
                        end
                    end

                    local sub = known[rName:lower()]
                    if sub then
                        self:AddLine("|cff33ff99Sub-recipe available in profession|r", 0.2, 1.0, 0.5)
                    end
                    self:Show()
                end
            end
        end)
    end

    -- Add cached AH / Vendor prices to bag & item tooltips
    local function AppendItemPriceLines(tooltip, explicitItemID)
        if not tooltip or tooltip.MyCraftingItemTooltipAdded then return end
        if _G.MyCraftingDB and _G.MyCraftingDB.options and _G.MyCraftingDB.options.showReagentTooltips == false then
            return
        end

        local itemID = explicitItemID
        local itemName = nil
        if not itemID and tooltip.GetItem then
            local ok, name, link = pcall(tooltip.GetItem, tooltip)
            if ok and link and not (_G.issecretvalue and _G.issecretvalue(link)) then
                itemID = C.GetItemIDFromLink(link)
                itemName = name
            end
        end
        if not itemID or (_G.issecretvalue and _G.issecretvalue(itemID)) then return end
        if not itemName then
            itemName = C.GetItemInfo(itemID)
        end

        local ahPrice, ahSource = NS.AuctionDB and NS.AuctionDB.GetPrice and NS.AuctionDB.GetPrice(itemID)
        local isVendor, vCost = V.IsVendorReagent(itemID, itemName)

        if (ahPrice and ahPrice > 0) or (isVendor and vCost and vCost > 0) then
            tooltip.MyCraftingItemTooltipAdded = true
            if ahPrice and ahPrice > 0 then
                tooltip:AddLine(string.format("|cff66ccffMyCrafting %s:|r %s each", ahSource or "AH", C.FormatMoney(ahPrice)), 0.4, 0.8, 1)
            end
            if isVendor and vCost and vCost > 0 then
                tooltip:AddLine(string.format("|cffffd100MyCrafting Vendor:|r %s each", C.FormatMoney(vCost)), 1, 0.8, 0)
            end
        end
    end

    if _G.GameTooltip and _G.GameTooltip.HookScript then
        _G.GameTooltip:HookScript("OnTooltipCleared", function(tooltip)
            tooltip.MyCraftingItemTooltipAdded = nil
        end)
        _G.GameTooltip:HookScript("OnHide", function(tooltip)
            tooltip.MyCraftingItemTooltipAdded = nil
        end)
    end

    if _G.TooltipDataProcessor and _G.TooltipDataProcessor.AddTooltipPostCall and _G.Enum and _G.Enum.TooltipDataType and _G.Enum.TooltipDataType.Item then
        _G.TooltipDataProcessor.AddTooltipPostCall(_G.Enum.TooltipDataType.Item, function(tooltip, data)
            if tooltip == _G.GameTooltip or tooltip == _G.ItemRefTooltip then
                AppendItemPriceLines(tooltip, data and data.id)
            end
        end)
    elseif _G.GameTooltip and _G.GameTooltip.HookScript then
        pcall(_G.GameTooltip.HookScript, _G.GameTooltip, "OnTooltipSetItem", function(tooltip)
            AppendItemPriceLines(tooltip)
        end)
    end
end

-- ---------------------------------------------------------------------------
-- Update Side Panel Display
-- ---------------------------------------------------------------------------
function UI.Refresh()
    if not sidePanel or not sidePanel:IsShown() then return end

    UI.UpdateQueueButtons()
    local qCount = Q.GetCount()
    sidePanel.tabQueue:SetText(string.format("Queue (%d)", qCount))

    if activeTab == "queue" then
        sidePanel.tabQueue:LockHighlight()
        sidePanel.tabShopping:UnlockHighlight()
        if sidePanel.tabProfit then sidePanel.tabProfit:UnlockHighlight() end
        sidePanel.queueControls:Show()
        sidePanel.shopControls:Hide()

        local qList = Q.GetList()
        local numItems = #qList
        FauxScrollFrame_Update(sidePanel.scrollFrame, numItems, NUM_ROWS, ROW_HEIGHT)
        local offset = FauxScrollFrame_GetOffset(sidePanel.scrollFrame)

        for i = 1, NUM_ROWS do
            local rowIndex = offset + i
            local row = sidePanel.rows[i]
            if rowIndex <= numItems then
                local item = qList[rowIndex]
                row.queueIndex = rowIndex
                row.profitRecipe = nil
                row.icon:SetTexture(item.icon)
                row.text:SetText(string.format("%dx %s", item.count, item.name))
                row.btnPlus:Show()
                row.btnMinus:Show()
                row.btnRemove:Show()

                row.iconBtn:SetScript("OnClick", nil)
                row.iconBtn:SetScript("OnEnter", function(self)
                    if item.itemLink then
                        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                        GameTooltip:SetHyperlink(item.itemLink)
                        GameTooltip:Show()
                    end
                end)
                row.iconBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

                row:Show()
            else
                row.queueIndex = nil
                row.profitRecipe = nil
                row:Hide()
            end
        end
    elseif activeTab == "profit" then
        sidePanel.tabQueue:UnlockHighlight()
        sidePanel.tabShopping:UnlockHighlight()
        if sidePanel.tabProfit then sidePanel.tabProfit:LockHighlight() end
        sidePanel.queueControls:Hide()
        sidePanel.shopControls:Hide()

        local profParent = _G.ProfessionsFrame or _G.TradeSkillFrame or _G.CraftFrame
        local filterProf = (profParent and profParent:IsShown()) and C.GetProfessionInfo() or nil
        local pList = (NS.AuctionDB and NS.AuctionDB.GetProfitableVendorCrafts and NS.AuctionDB.GetProfitableVendorCrafts(filterProf)) or {}
        local numItems = #pList
        FauxScrollFrame_Update(sidePanel.scrollFrame, numItems, NUM_ROWS, ROW_HEIGHT)
        local offset = FauxScrollFrame_GetOffset(sidePanel.scrollFrame)

        for i = 1, NUM_ROWS do
            local rowIndex = offset + i
            local row = sidePanel.rows[i]
            if rowIndex <= numItems then
                local entry = pList[rowIndex]
                local rec = entry.recipe
                local prof = entry.profit
                row.queueIndex = nil
                row.profitRecipe = rec
                row.icon:SetTexture(rec.icon or 134400)
                row.text:SetText(string.format("|cff00ff00+%s|r %s", C.FormatMoney(prof.vendorProfit), rec.name or "?"))
                row.btnPlus:Show()
                row.btnMinus:Hide()
                row.btnRemove:Hide()

                row.iconBtn:SetScript("OnClick", nil)
                row.iconBtn:SetScript("OnEnter", function(self)
                    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                    GameTooltip:SetText((rec.name or "Recipe") .. " — Vendor Shuffle", 1, 1, 1)
                    for _, mat in ipairs(prof.breakdown or {}) do
                        GameTooltip:AddDoubleLine(
                            string.format("%dx %s", mat.need, mat.name),
                            string.format("%s |cff888888(%s)|r", C.FormatMoney(mat.lineCost or 0), mat.source or "?"),
                            0.9, 0.9, 0.9, 1, 1, 1
                        )
                    end
                    GameTooltip:AddLine(" ")
                    GameTooltip:AddDoubleLine("Craft Cost:", C.FormatMoney(prof.totalCost), 1, 0.82, 0, 1, 1, 1)
                    GameTooltip:AddDoubleLine("Vendor Sell:", C.FormatMoney(prof.vendorValue or 0), 0.8, 0.8, 0.8, 1, 1, 1)
                    GameTooltip:AddDoubleLine("Net Profit:", "|cff00ff00+" .. C.FormatMoney(prof.vendorProfit) .. "|r", 1, 0.82, 0, 1, 1, 1)
                    GameTooltip:AddLine("Click [+] to queue (Shift for 5x)", 0.3, 1, 0.6)
                    GameTooltip:Show()
                end)
                row.iconBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

                row:Show()
            else
                row.queueIndex = nil
                row.profitRecipe = nil
                row:Hide()
            end
        end
    else
        sidePanel.tabQueue:UnlockHighlight()
        sidePanel.tabShopping:LockHighlight()
        if sidePanel.tabProfit then sidePanel.tabProfit:UnlockHighlight() end
        sidePanel.queueControls:Hide()
        sidePanel.shopControls:Show()

        local sList = Q.GetShoppingList()
        local numItems = #sList
        FauxScrollFrame_Update(sidePanel.scrollFrame, numItems, NUM_ROWS, ROW_HEIGHT)
        local offset = FauxScrollFrame_GetOffset(sidePanel.scrollFrame)
        local ahOpen = (_G.AuctionHouseFrame and _G.AuctionHouseFrame:IsShown()) or (_G.AuctionFrame and _G.AuctionFrame:IsShown())

        for i = 1, NUM_ROWS do
            local rowIndex = offset + i
            local row = sidePanel.rows[i]
            if rowIndex <= numItems then
                local sItem = sList[rowIndex]
                row.queueIndex = nil
                row.profitRecipe = nil
                row.icon:SetTexture(sItem.icon)
                local note = sItem.isVendor and " |cffffd100(V)|r" or ""

                if sItem.need > 0 then
                    row.text:SetText(string.format("|cffff5050%dx|r %s%s", sItem.need, sItem.name, note))
                else
                    row.text:SetText(string.format("|cff00ff00OK:|r %s", sItem.name))
                end

                row.btnPlus:Hide()
                row.btnMinus:Hide()
                row.btnRemove:Hide()

                row.iconBtn:SetScript("OnClick", function()
                    if ahOpen and not sItem.isVendor and NS.AuctionDB and NS.AuctionDB.SearchAHForItem then
                        NS.AuctionDB.SearchAHForItem(sItem.id, sItem.name)
                    end
                end)
                row.iconBtn:SetScript("OnEnter", function(self)
                    if sItem.link then
                        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
                        GameTooltip:SetHyperlink(sItem.link)
                        GameTooltip:AddLine(" ")
                        GameTooltip:AddLine(string.format("In Bags: %d  |  In Bank: %d", sItem.have, sItem.bank), 0.7, 0.7, 0.7)
                        if sItem.isVendor then
                            GameTooltip:AddLine(string.format("|cffffd100Sold by vendors (%s total)|r", C.FormatMoney(sItem.vendorCost)), 1, 0.8, 0)
                        end
                        if NS.AuctionDB and NS.AuctionDB.GetPrice and sItem.id then
                            local ahPrice, ahSource = NS.AuctionDB.GetPrice(sItem.id)
                            if ahPrice and ahPrice > 0 then
                                GameTooltip:AddLine(string.format("|cff66ccff%s:|r %s each", ahSource or "AH", C.FormatMoney(ahPrice)), 0.4, 0.8, 1)
                            end
                        end
                        if ahOpen and not sItem.isVendor and sItem.need > 0 then
                            GameTooltip:AddLine(string.format("|cff33ff99Click icon to search AH (need %d)|r", sItem.need), 0.2, 1, 0.5)
                        end
                        GameTooltip:Show()
                    end
                end)
                row.iconBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

                row:Show()
            else
                row.queueIndex = nil
                row.profitRecipe = nil
                row:Hide()
            end
        end
    end
end

function UI.UpdateQueueButtons()
    if not sidePanel then return end
    if Q.IsRunning() then
        if Q.IsPaused() then
            sidePanel.btnRunQueue:SetText("|cffffff00Resume|r")
        else
            sidePanel.btnRunQueue:SetText("|cffff5050Pause|r")
        end
    else
        sidePanel.btnRunQueue:SetText("|cff00ff00Craft Queue|r")
    end
end

-- ---------------------------------------------------------------------------
-- Attach to Default Frame
-- ---------------------------------------------------------------------------
function UI.AttachToDefaultFrame(parent)
    if not parent then return end
    currentParent = parent

    -- 1. Make the crafting window movable!
    UI.MakeFrameMovable(parent)

    -- 2. Inject Queue Button & Side Tab
    UI.InjectQueueButton(parent)

    -- 3. Hook Tooltips
    UI.HookTooltips()

    -- 4. Create & Update Skillet-style Difficulty Bar
    UI.CreateOrUpdateSkillBar(parent)

    -- Hook schematic selection update for modern ProfessionsFrame
    local cp = parent.CraftingPage
    if cp and not cp.MyCraftingDetailsHooked then
        cp.MyCraftingDetailsHooked = true
        local sf = cp.SchematicForm or cp.Schematic
        if sf then
            if sf.HookScript then
                sf:HookScript("OnShow", function()
                    UI.CreateOrUpdateSkillBar(parent)
                end)
            end
            if sf.Init then
                hooksecurefunc(sf, "Init", function(_, recipeInfo)
                    if type(recipeInfo) == "table" and recipeInfo.recipeID then
                        NS.lastSelectedRecipeID = recipeInfo.recipeID
                    elseif type(recipeInfo) == "number" then
                        NS.lastSelectedRecipeID = recipeInfo
                    end
                    UI.CreateOrUpdateSkillBar(parent)
                end)
            end
        end
        if cp.SelectRecipe then
            hooksecurefunc(cp, "SelectRecipe", function(_, recipeInfo)
                if type(recipeInfo) == "table" and recipeInfo.recipeID then
                    NS.lastSelectedRecipeID = recipeInfo.recipeID
                elseif type(recipeInfo) == "number" then
                    NS.lastSelectedRecipeID = recipeInfo
                end
                UI.CreateOrUpdateSkillBar(parent)
            end)
        end
    end

    -- 5. Open side panel
    local panel = UI.GetSidePanel(parent)
    local shouldOpen = true
    if _G.MyCraftingDB and _G.MyCraftingDB.options and _G.MyCraftingDB.options.sidePanelOpen == false then
        shouldOpen = false
    end

    if shouldOpen then
        UI.PositionSidePanel(parent)
        panel:Show()
        UI.Refresh()
        if parent.MyCraftingSideTab then
            parent.MyCraftingSideTab:SetText("<<")
        end
    else
        panel:Hide()
        if parent.MyCraftingSideTab then
            parent.MyCraftingSideTab:SetText("Queue >>")
        end
    end
end

function UI.OpenAtAH(frame, tabName)
    if not frame then return end
    local panel = UI.GetSidePanel(frame)
    if tabName then
        activeTab = tabName
    end
    UI.PositionSidePanel(frame)
    panel:Show()
    UI.Refresh()
    if tabName == "profit" and UI.AnnounceProfitScan then
        UI.AnnounceProfitScan()
    end
end

-- ---------------------------------------------------------------------------
-- Live Crafting Timer Bar (per craft + Create All / batch countdown)
-- ---------------------------------------------------------------------------
local timerBar = nil
local timerState = {
    active = false,
    spellID = nil,
    name = "",
    startMS = 0,
    endMS = 0,
    repeatLeft = 1,
    batchTotal = 1,
    batchDone = 0,
    lastFinishMS = nil,
    avgGapMS = nil,
    hideTimer = nil,
}

local function GetOrCreateTimerBar(parent)
    if timerBar then return timerBar end

    local bar = CreateFrame("Frame", "MyCraftingTimerBar", parent or UIParent, "BackdropTemplate")
    bar:SetSize(340, 24)
    bar:SetFrameStrata("HIGH")
    if not bar.SetBackdrop and _G.BackdropTemplateMixin and _G.Mixin then
        _G.Mixin(bar, _G.BackdropTemplateMixin)
    end
    if bar.SetBackdrop then
        bar:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        bar:SetBackdropColor(0.05, 0.05, 0.08, 0.92)
        bar:SetBackdropBorderColor(0.65, 0.55, 0.25, 0.95)
    end

    local fill = bar:CreateTexture(nil, "ARTWORK")
    fill:SetPoint("TOPLEFT", bar, "TOPLEFT", 3, -3)
    fill:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 3, 3)
    fill:SetWidth(1)
    fill:SetColorTexture(0.20, 0.68, 0.95, 0.75)
    bar.fill = fill

    local lagBar = bar:CreateTexture(nil, "ARTWORK")
    lagBar:SetPoint("TOPRIGHT", bar, "TOPRIGHT", -3, -3)
    lagBar:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -3, 3)
    lagBar:SetWidth(1)
    lagBar:SetColorTexture(0.95, 0.25, 0.20, 0.45)
    lagBar:Hide()
    bar.lagBar = lagBar

    local text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("CENTER", bar, "CENTER", 0, 0)
    text:SetShadowOffset(1, -1)
    text:SetShadowColor(0, 0, 0, 1)
    bar.text = text

    bar:SetScript("OnUpdate", function(self)
        if not timerState.active then return end
        local nowMS = (_G.GetTime and _G.GetTime() or 0) * 1000
        local durMS = math.max(1, timerState.endMS - timerState.startMS)
        local elapsedMS = math.max(0, nowMS - timerState.startMS)
        local pct = math.min(1, elapsedMS / durMS)
        local lagSec = C.GetServerLagSeconds and C.GetServerLagSeconds() or 0
        local lagMS = lagSec * 1000
        local craftLeft = math.max(0, (timerState.endMS - nowMS) / 1000)

        local innerWidth = math.max(1, self:GetWidth() - 6)
        self.fill:SetWidth(math.max(1, innerWidth * pct))

        if lagMS > 0 then
            local lagW = math.min(innerWidth * 0.4, math.max(2, innerWidth * (lagMS / durMS)))
            self.lagBar:SetWidth(lagW)
            self.lagBar:Show()
        else
            self.lagBar:Hide()
        end

        local repeatLeft = math.max(1, timerState.repeatLeft or 1)
        local effectiveGapSec = (timerState.avgGapMS or lagMS) / 1000
        local totalLeft = craftLeft + lagSec + math.max(0, repeatLeft - 1) * ((durMS / 1000) + effectiveGapSec)
        local totalCount = math.max(repeatLeft, timerState.batchTotal or 1)
        local currentNum = math.min(totalCount, (timerState.batchDone or 0) + 1)

        if totalCount > 1 then
            self.text:SetText(string.format(
                "%s (%d/%d) — %s  |  All: %s",
                timerState.name,
                currentNum,
                totalCount,
                C.FormatDuration(craftLeft),
                C.FormatDuration(totalLeft)
            ))
        else
            self.text:SetText(string.format("%s — %s", timerState.name, C.FormatDuration(craftLeft)))
        end
    end)

    bar:Hide()
    timerBar = bar
    return bar
end

function UI.OnCraftCastStart(spellID)
    local profParent = _G.ProfessionsFrame or _G.TradeSkillFrame or _G.CraftFrame
    local isProfOpen = profParent and profParent:IsShown()
    if not isProfOpen and not Q.IsRunning() then return end

    if not _G.UnitCastingInfo then return end
    local name, _, _, startTimeMS, endTimeMS = _G.UnitCastingInfo("player")
    if not name or not startTimeMS or not endTimeMS or endTimeMS <= startTimeMS then return end

    if timerState.hideTimer then
        timerState.hideTimer:Cancel()
        timerState.hideTimer = nil
    end

    if spellID and _G.MyCraftingDB then
        _G.MyCraftingDB.castTimes = _G.MyCraftingDB.castTimes or {}
        _G.MyCraftingDB.castTimes[spellID] = math.floor(endTimeMS - startTimeMS)
    end

    local repeatLeft = C.GetRecipeRepeatCount and C.GetRecipeRepeatCount() or 1
    if Q.IsRunning() then
        local qList = Q.GetList()
        if qList[1] and qList[1].count and qList[1].count > repeatLeft then
            repeatLeft = qList[1].count
        end
    end

    local lagMS = (C.GetServerLagSeconds and C.GetServerLagSeconds() or 0) * 1000
    if not timerState.active or timerState.spellID ~= spellID or repeatLeft > timerState.batchTotal then
        timerState.batchTotal = repeatLeft
        timerState.batchDone = 0
        timerState.lastFinishMS = nil
        timerState.avgGapMS = lagMS
    elseif timerState.lastFinishMS then
        local nowMS = (_G.GetTime and _G.GetTime() or 0) * 1000
        local measuredGap = nowMS - timerState.lastFinishMS
        if measuredGap >= 0 and measuredGap < 2500 then
            timerState.avgGapMS = math.floor(((timerState.avgGapMS or lagMS) + measuredGap) / 2)
        end
    end

    timerState.active = true
    timerState.spellID = spellID
    timerState.name = name
    timerState.startMS = startTimeMS
    timerState.endMS = endTimeMS
    timerState.repeatLeft = repeatLeft

    local anchor = isProfOpen and profParent or UIParent
    local bar = GetOrCreateTimerBar(anchor)
    bar:SetParent(anchor)
    bar:ClearAllPoints()
    if isProfOpen then
        bar:SetPoint("TOP", anchor, "BOTTOM", 0, -4)
    else
        bar:SetPoint("CENTER", UIParent, "CENTER", 0, -140)
    end
    bar:Show()
end

function UI.OnCraftCastSucceeded(spellID)
    if not timerState.active then return end
    timerState.batchDone = (timerState.batchDone or 0) + 1
    timerState.lastFinishMS = (_G.GetTime and _G.GetTime() or 0) * 1000
    if spellID and _G.MyCraftingDB and _G.MyCraftingDB.castTimes and _G.MyCraftingDB.castTimes[spellID] then
        local profParent = _G.ProfessionsFrame or _G.TradeSkillFrame or _G.CraftFrame
        if profParent and profParent:IsShown() then
            UI.CreateOrUpdateSkillBar(profParent)
        end
    end
end

function UI.OnCraftCastStop(cancelled)
    if not timerState.active then return end
    if cancelled then
        timerState.active = false
        timerState.batchTotal = 1
        timerState.batchDone = 0
        if timerBar then timerBar:Hide() end
        return
    end
    if _G.C_Timer and _G.C_Timer.NewTimer then
        if timerState.hideTimer then timerState.hideTimer:Cancel() end
        timerState.hideTimer = _G.C_Timer.NewTimer(0.35, function()
            timerState.active = false
            timerState.batchTotal = 1
            timerState.batchDone = 0
            if timerBar then timerBar:Hide() end
        end)
    else
        timerState.active = false
        if timerBar then timerBar:Hide() end
    end
end

function UI.HideSidePanel()
    if sidePanel then
        sidePanel:Hide()
    end
end

function UI.Toggle()
    local parent = _G.ProfessionsFrame or _G.TradeSkillFrame or _G.CraftFrame
    if parent and parent:IsShown() then
        local panel = UI.GetSidePanel(parent)
        if panel:IsShown() then
            panel:Hide()
            if parent.MyCraftingSideTab then
                parent.MyCraftingSideTab:SetText("Queue >>")
            end
        else
            UI.PositionSidePanel(parent)
            panel:Show()
            UI.Refresh()
            if parent.MyCraftingSideTab then
                parent.MyCraftingSideTab:SetText("<<")
            end
        end
    else
        DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99MyCrafting:|r Open your profession window first.")
    end
end
