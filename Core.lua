-- Core.lua: Addon lifecycle, events, bank caching, merchant integration, and slash commands.
local ADDON_NAME, NS = ...

local C = NS.Compat
local V = NS.VendorDB
local A = NS.AuctionDB
local Q = NS.Queue
local UI = NS.UI

-- Default database settings
local DEFAULT_DB = {
    favorites = {},
    queue = {},
    bankInventory = {},
    ahPrices = {},
    knownReagents = {},
    knownRecipes = {},
    castTimes = {},
    options = {
        sidePanelOpen = true,
        autoBuyVendor = false,
        showSkillBar = true,
        showGatheringTooltips = true,
        showReagentTooltips = true,
        showBankCounts = true,
        playQueueSound = true,
        showCraftProfit = true,
        autoScanAH = true,
        autoConfirmEnchant = true,
        autoTrackGathering = true,
    },
}

-- Event listener frame
local eventFrame = CreateFrame("Frame", "MyCraftingEventFrame")

-- ---------------------------------------------------------------------------
-- Bank Scanning & Cache
-- ---------------------------------------------------------------------------
local function ScanBankInventory()
    if not _G.MyCraftingDB then return end
    local bankDB = _G.MyCraftingDB.bankInventory or {}
    wipe(bankDB)

    -- Bank container IDs:
    -- -1: Main bank container
    -- Bank bag slots in Classic / Forever: 5, 6, 7, 8, 9, 10, 11 (or BANK_CONTAINER)
    local bankBags = { -1, 5, 6, 7, 8, 9, 10, 11 }
    for _, bagID in ipairs(bankBags) do
        local numSlots = C.GetNumBagSlots(bagID)
        for slot = 1, numSlots do
            local itemInfo = C.GetContainerItemInfo(bagID, slot)
            if itemInfo and itemInfo.itemID then
                local id = itemInfo.itemID
                local count = itemInfo.count or 1
                bankDB[id] = (bankDB[id] or 0) + count
            end
        end
    end

    _G.MyCraftingDB.bankInventory = bankDB
end

-- ---------------------------------------------------------------------------
-- Merchant Auto-Buy Check
-- ---------------------------------------------------------------------------
local merchantAutoBought = false

local popupHooked = false

local function GetPopupAcceptButton(popup)
    if not popup then return nil end
    if popup.GetButton1 then
        local ok, btn = pcall(popup.GetButton1, popup)
        if ok and btn then return btn end
    end
    if popup.button1 then return popup.button1 end
    if popup.Button1 then return popup.Button1 end
    if popup.GetName then
        local name = popup:GetName()
        if name and _G[name .. "Button1"] then
            return _G[name .. "Button1"]
        end
    end
    return nil
end

local function IsReplaceEnchantPopup(popup, which)
    which = which or (popup and popup.which)
    if type(which) == "string" then
        local upper = which:upper()
        if upper == "TRADE_REPLACE_ENCHANT" or upper == "BIND_ENCHANT" then
            return false
        end
        if upper == "REPLACE_ENCHANT" or (upper:find("ENCHANT", 1, true) and (upper:find("REPLACE", 1, true) or upper:find("CONFIRM", 1, true))) then
            return true
        end
    end

    if popup then
        local fs = (popup.GetTextFontString and popup:GetTextFontString())
            or popup.text
            or (popup.GetName and popup:GetName() and _G[popup:GetName() .. "Text"])
        if fs and fs.GetText then
            local ok, text = pcall(fs.GetText, fs)
            if ok and type(text) == "string" and not (_G.issecretvalue and _G.issecretvalue(text)) then
                local lower = text:lower()
                if lower:find("do you want to replace", 1, true) and not lower:find("trade", 1, true) then
                    return true
                end
            end
        end
    end

    return false
end

local function IsCraftingEnchantContext()
    local profFrame = _G.ProfessionsFrame or _G.TradeSkillFrame or _G.CraftFrame
    if not (profFrame and profFrame:IsShown()) then
        return false
    end
    if _G.CharacterFrame and _G.CharacterFrame:IsShown() and _G.CharacterFrame.IsMouseOver and _G.CharacterFrame:IsMouseOver() then
        return false
    end
    return true
end

local function ConfirmPopupNow(popup, which)
    if not (_G.MyCraftingDB and _G.MyCraftingDB.options and _G.MyCraftingDB.options.autoConfirmEnchant ~= false) then
        return
    end
    if not IsCraftingEnchantContext() then return end
    if not IsReplaceEnchantPopup(popup, which) then return end

    local resolvedWhich = which or (popup and popup.which) or "REPLACE_ENCHANT"
    if popup then
        local btn = GetPopupAcceptButton(popup)
        if btn and btn.Click and (not btn.IsEnabled or btn:IsEnabled()) then
            pcall(btn.Click, btn)
            return
        end
    end

    if _G.ReplaceEnchant then
        pcall(_G.ReplaceEnchant)
    end
    if _G.StaticPopup_Hide then
        pcall(_G.StaticPopup_Hide, resolvedWhich)
    end
end

local function TryAutoConfirmEnchant(which)
    local targetPopup = nil
    for i = 1, 4 do
        local popup = _G["StaticPopup" .. i]
        if popup and popup:IsShown() and IsReplaceEnchantPopup(popup, which or popup.which) then
            targetPopup = popup
            break
        end
    end
    ConfirmPopupNow(targetPopup, which)
end

local function RestoreGatheringTracking()
    if not (_G.MyCraftingDB and _G.MyCraftingDB.options and _G.MyCraftingDB.options.autoTrackGathering ~= false) then
        return
    end
    if _G.UnitIsDeadOrGhost and _G.UnitIsDeadOrGhost("player") then
        return
    end

    local getNum = (_G.C_Minimap and _G.C_Minimap.GetNumTrackingTypes) or _G.GetNumTrackingTypes
    local getInfo = (_G.C_Minimap and _G.C_Minimap.GetTrackingInfo) or _G.GetTrackingInfo
    local setTracking = (_G.C_Minimap and _G.C_Minimap.SetTracking) or _G.SetTracking
    if not (getNum and getInfo and setTracking) then
        return
    end

    local okNum, numTypes = pcall(getNum)
    if not okNum or type(numTypes) ~= "number" or numTypes <= 0 then
        return
    end

    local enabled = {}
    for i = 1, numTypes do
        local okInfo, r1, _, r3, _, _, r6 = pcall(getInfo, i)
        if okInfo and r1 ~= nil then
            local name, active, spellID
            if type(r1) == "table" then
                name = r1.name
                active = r1.active
                spellID = r1.spellID
            else
                name = r1
                active = r3
                spellID = r6
            end

            local lower = type(name) == "string" and name:lower() or ""
            local isGathering = (spellID == 2580) or (spellID == 2383)
                or (lower == "find minerals") or (lower == "find herbs")

            if isGathering and not active then
                local okSet = pcall(setTracking, i, true)
                if okSet then
                    table.insert(enabled, name or (spellID == 2580 and "Find Minerals" or "Find Herbs"))
                end
            end
        end
    end

    if #enabled > 0 then
        DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99MyCrafting:|r Re-enabled tracking: " .. table.concat(enabled, ", "))
    end
end

local function CheckMerchantAutoBuy()
    if merchantAutoBought then return end
    if not _G.MyCraftingDB or not _G.MyCraftingDB.options or not _G.MyCraftingDB.options.autoBuyVendor then
        return
    end
    if not V.IsMerchantOpen() then
        return
    end

    local shoppingList = Q.GetShoppingList()
    local matches, totalCost = V.ScanMerchantForShoppingList(shoppingList)
    if #matches > 0 then
        merchantAutoBought = true
        local buyFn = V.BuyItemsWithVerification or V.BuyItems
        local count = buyFn(matches, function()
            if UI and UI.Refresh then
                UI.Refresh()
            end
        end)
        if count > 0 then
            DEFAULT_CHAT_FRAME:AddMessage(string.format("|cff33ff99MyCrafting:|r Auto-purchased %d shopping list reagent(s) for %s.", count, C.FormatMoney(totalCost)))
            if UI and UI.Refresh then
                UI.Refresh()
            end
        end
    end
end

-- ---------------------------------------------------------------------------
-- Safe Event Registration (wraps in pcall for cross-version compatibility)
-- ---------------------------------------------------------------------------
local function SafeRegisterEvent(frame, eventName)
    pcall(frame.RegisterEvent, frame, eventName)
end

local function SafeRegisterUnitEvent(frame, eventName, unit)
    if frame.RegisterUnitEvent then
        local ok = pcall(frame.RegisterUnitEvent, frame, eventName, unit)
        if ok then return end
    end
    SafeRegisterEvent(frame, eventName)
end

local EVENTS_TO_REGISTER = {
    "ADDON_LOADED",
    "TRADE_SKILL_SHOW",
    "TRADE_SKILL_DATA_SOURCE_CHANGED",
    "TRADE_SKILL_CLOSE",
    "CRAFT_SHOW",
    "CRAFT_CLOSE",
    "BANKFRAME_OPENED",
    "MERCHANT_SHOW",
    "MERCHANT_UPDATE",
    "MERCHANT_CLOSED",
    "BAG_UPDATE_DELAYED",
    "BAG_UPDATE",
    "REPLACE_ENCHANT",
    "PLAYER_UNGHOST",
    "PLAYER_ALIVE",
    "TRADE_SKILL_DETAILS_UPDATE",
    "AUCTION_HOUSE_SHOW",
    "AUCTION_HOUSE_CLOSED",
    "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",
    "AUCTION_HOUSE_BROWSE_RESULTS_ADDED",
    "REPLICATE_ITEM_LIST_UPDATE",
    "AUCTION_HOUSE_THROTTLED_SYSTEM_READY",
    "COMMODITY_SEARCH_RESULTS_UPDATED",
    "ITEM_SEARCH_RESULTS_UPDATED",
    "AUCTION_ITEM_LIST_UPDATE",
}

for _, evt in ipairs(EVENTS_TO_REGISTER) do
    SafeRegisterEvent(eventFrame, evt)
end

SafeRegisterUnitEvent(eventFrame, "UNIT_SPELLCAST_START", "player")
SafeRegisterUnitEvent(eventFrame, "UNIT_SPELLCAST_STOP", "player")
SafeRegisterUnitEvent(eventFrame, "UNIT_SPELLCAST_SUCCEEDED", "player")
SafeRegisterUnitEvent(eventFrame, "UNIT_SPELLCAST_FAILED", "player")
SafeRegisterUnitEvent(eventFrame, "UNIT_SPELLCAST_INTERRUPTED", "player")

local function HookFrameOnShow(frame)
    if not frame or frame.MyCraftingShowHooked then return end
    frame.MyCraftingShowHooked = true

    UI.MakeFrameMovable(frame)

    frame:HookScript("OnShow", function(self)
        UI.AttachToDefaultFrame(self)
    end)
    frame:HookScript("OnHide", function()
        if not Q.IsRunning() then
            UI.HideSidePanel()
        end
    end)

    if frame:IsShown() then
        UI.AttachToDefaultFrame(frame)
    end
end

local function CheckAndHookAllFrames()
    if _G.ProfessionsFrame then HookFrameOnShow(_G.ProfessionsFrame) end
    if _G.TradeSkillFrame then HookFrameOnShow(_G.TradeSkillFrame) end
    if _G.CraftFrame then HookFrameOnShow(_G.CraftFrame) end
end

eventFrame:SetScript("OnEvent", function(self, event, ...)
    if event == "ADDON_LOADED" then
        local name = ...
        if name == ADDON_NAME then
            -- Init DB
            if not _G.MyCraftingDB then
                _G.MyCraftingDB = CopyTable(DEFAULT_DB)
            else
                for k, v in pairs(DEFAULT_DB) do
                    if _G.MyCraftingDB[k] == nil then
                        _G.MyCraftingDB[k] = type(v) == "table" and CopyTable(v) or v
                    end
                end
                for optKey, optVal in pairs(DEFAULT_DB.options) do
                    if _G.MyCraftingDB.options[optKey] == nil then
                        _G.MyCraftingDB.options[optKey] = optVal
                    end
                end
            end

            Q.Init(_G.MyCraftingDB.queue)
            CheckAndHookAllFrames()
            if UI and UI.HookTooltips then
                UI.HookTooltips()
            end
            if NS.GatheringDB and NS.GatheringDB.HookTooltip then
                NS.GatheringDB.HookTooltip()
            end
            if NS.Options and NS.Options.RegisterBlizzardPanel then
                NS.Options.RegisterBlizzardPanel()
            end
            if not popupHooked then
                popupHooked = true
                for i = 1, 4 do
                    local popup = _G["StaticPopup" .. i]
                    if popup and popup.HookScript then
                        popup:HookScript("OnShow", function(self)
                            ConfirmPopupNow(self, self.which)
                        end)
                    end
                end
                if _G.StaticPopup_Show and _G.hooksecurefunc then
                    _G.hooksecurefunc("StaticPopup_Show", function(which)
                        TryAutoConfirmEnchant(which)
                    end)
                end
            end

            DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99MyCrafting v1.0.0|r loaded. Enhancing default crafting interface.")
        elseif name == "Blizzard_Professions" or name == "Blizzard_TradeSkillUI" or name == "Blizzard_CraftUI" then
            CheckAndHookAllFrames()
        end

    elseif event == "TRADE_SKILL_SHOW" or event == "TRADE_SKILL_DATA_SOURCE_CHANGED" or event == "CRAFT_SHOW" then
        CheckAndHookAllFrames()
        if A and A.CacheProfessionReagents then
            A.CacheProfessionReagents()
        end
        local parent = _G.ProfessionsFrame or _G.TradeSkillFrame or _G.CraftFrame
        if parent and parent:IsShown() then
            UI.AttachToDefaultFrame(parent)
        end

    elseif event == "TRADE_SKILL_DETAILS_UPDATE" then
        local parent = _G.ProfessionsFrame or _G.TradeSkillFrame or _G.CraftFrame
        if parent and parent:IsShown() then
            UI.CreateOrUpdateSkillBar(parent)
        end

    elseif event == "TRADE_SKILL_CLOSE" or event == "CRAFT_CLOSE" then
        if not Q.IsRunning() then
            UI.HideSidePanel()
        end

    elseif event == "UNIT_SPELLCAST_START" then
        local unit, castGUID, spellID = ...
        if unit == "player" and UI and UI.OnCraftCastStart then
            UI.OnCraftCastStart(spellID)
        end

    elseif event == "UNIT_SPELLCAST_STOP" then
        local unit = ...
        if unit == "player" and UI and UI.OnCraftCastStop then
            UI.OnCraftCastStop(false)
        end

    elseif event == "UNIT_SPELLCAST_SUCCEEDED" then
        local unit, castGUID, spellID = ...
        if unit == "player" then
            local spellName = C.GetSpellName(spellID)
            Q.OnCraftSucceeded(spellName, spellID)
            if UI and UI.OnCraftCastSucceeded then
                UI.OnCraftCastSucceeded(spellID)
            end
            UI.Refresh()
        end

    elseif event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_INTERRUPTED" then
        local unit, _, spellID = ...
        if unit == "player" then
            Q.OnCraftFailed(spellID)
            if UI and UI.OnCraftCastStop then
                UI.OnCraftCastStop(true)
            end
        end

    elseif event == "BANKFRAME_OPENED" then
        ScanBankInventory()

    elseif event == "MERCHANT_SHOW" then
        merchantAutoBought = false
        local function HandleMerchantReady()
            if V and V.ScanMerchantPrices then
                V.ScanMerchantPrices()
            end
            CheckMerchantAutoBuy()
            local parent = _G.ProfessionsFrame or _G.TradeSkillFrame or _G.CraftFrame
            if parent and parent:IsShown() then
                UI.CreateOrUpdateSkillBar(parent)
            end
        end
        HandleMerchantReady()
        if _G.C_Timer and _G.C_Timer.After then
            _G.C_Timer.After(0.2, HandleMerchantReady)
        end

    elseif event == "MERCHANT_UPDATE" then
        if V and V.ScanMerchantPrices then
            V.ScanMerchantPrices()
        end
        CheckMerchantAutoBuy()

    elseif event == "MERCHANT_CLOSED" then
        merchantAutoBought = false

    elseif event == "BAG_UPDATE_DELAYED" then
        UI.Refresh()

    elseif event == "REPLACE_ENCHANT" then
        TryAutoConfirmEnchant("REPLACE_ENCHANT")

    elseif event == "PLAYER_UNGHOST" or event == "PLAYER_ALIVE" then
        if _G.C_Timer and _G.C_Timer.After then
            _G.C_Timer.After(0.5, RestoreGatheringTracking)
        else
            RestoreGatheringTracking()
        end

    elseif event == "AUCTION_HOUSE_SHOW" then
        if A then
            A.InjectScanButton()
            if _G.C_Timer and _G.C_Timer.After then
                _G.C_Timer.After(0.1, function()
                    A.InjectScanButton()
                end)
                if _G.MyCraftingDB and _G.MyCraftingDB.options and _G.MyCraftingDB.options.autoScanAH ~= false then
                    _G.C_Timer.After(0.5, function()
                        if A.RunBackgroundScan then
                            A.RunBackgroundScan(false)
                        else
                            A.ScanReagents(false)
                        end
                    end)
                end
            end
        end

    elseif event == "AUCTION_HOUSE_CLOSED" then
        if A then A.StopScan() end
        if UI and UI.HideSidePanel and not Q.IsRunning() then
            local p = _G.ProfessionsFrame or _G.TradeSkillFrame or _G.CraftFrame
            if not (p and p:IsShown()) then
                UI.HideSidePanel()
            end
        end

    elseif event == "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED" or event == "AUCTION_HOUSE_BROWSE_RESULTS_ADDED" then
        if A then A.OnBrowseUpdated() end

    elseif event == "REPLICATE_ITEM_LIST_UPDATE" then
        if A and A.OnReplicateUpdate then A.OnReplicateUpdate() end

    elseif event == "AUCTION_HOUSE_THROTTLED_SYSTEM_READY" then
        if A and A.OnThrottledReady then A.OnThrottledReady() end

    elseif event == "COMMODITY_SEARCH_RESULTS_UPDATED" then
        local itemID = ...
        if A and A.OnCommodityUpdated then
            A.OnCommodityUpdated(itemID)
        elseif A then
            A.CaptureCommodityResults(itemID)
        end

    elseif event == "ITEM_SEARCH_RESULTS_UPDATED" then
        local itemKey = ...
        if A and A.OnItemSearchUpdated then
            A.OnItemSearchUpdated(itemKey)
        elseif A then
            A.CaptureItemResults(itemKey)
        end

    elseif event == "AUCTION_ITEM_LIST_UPDATE" then
        if A then A.CaptureLegacyList() end
    end
end)

-- ---------------------------------------------------------------------------
-- Slash Commands
-- ---------------------------------------------------------------------------
_G.SLASH_MYCRAFTING1 = "/mycrafting"
_G.SLASH_MYCRAFTING2 = "/mc"

local function PrintHelp()
    DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99MyCrafting Commands:|r")
    DEFAULT_CHAT_FRAME:AddMessage("  |cffffd100/mc|r - Toggle MyCrafting side panel on the profession window")
    DEFAULT_CHAT_FRAME:AddMessage("  |cffffd100/mc config|r - Open the graphical Options window")
    DEFAULT_CHAT_FRAME:AddMessage("  |cffffd100/mc queue|r - Show current queue status")
    DEFAULT_CHAT_FRAME:AddMessage("  |cffffd100/mc craft|r - Start, pause, or resume crafting the queue")
    DEFAULT_CHAT_FRAME:AddMessage("  |cffffd100/mc pause|r - Pause the crafting queue")
    DEFAULT_CHAT_FRAME:AddMessage("  |cffffd100/mc resume|r - Resume crafting the queue")
    DEFAULT_CHAT_FRAME:AddMessage("  |cffffd100/mc shop|r - Print shopping list to chat")
    DEFAULT_CHAT_FRAME:AddMessage("  |cffffd100/mc clear|r - Clear crafting queue")
    DEFAULT_CHAT_FRAME:AddMessage("  |cffffd100/mc autobuy [on|off]|r - Toggle auto-buy vendor reagents at merchants")
    DEFAULT_CHAT_FRAME:AddMessage("  |cffffd100/mc ahscan|r - Scan AH prices for known crafting reagents")
    DEFAULT_CHAT_FRAME:AddMessage("  |cffffd100/mc profit|r - Show profitable vendor-shuffle crafts")
    DEFAULT_CHAT_FRAME:AddMessage("  |cffffd100/mc reset|r - Reset window and side panel positions")
end

_G.SlashCmdList["MYCRAFTING"] = function(msg)
    local cmd, arg = (msg or ""):match("^(%S*)%s*(.-)$")
    cmd = (cmd or ""):lower()
    arg = (arg or ""):lower()

    if cmd == "" then
        UI.Toggle()
    elseif cmd == "config" or cmd == "options" or cmd == "opt" then
        if NS.Options and NS.Options.Toggle then
            NS.Options.Toggle()
        end
    elseif cmd == "queue" then
        local qList = Q.GetList()
        DEFAULT_CHAT_FRAME:AddMessage(string.format("|cff33ff99MyCrafting Queue:|r %d item(s) queued.", #qList))
        for i, item in ipairs(qList) do
            DEFAULT_CHAT_FRAME:AddMessage(string.format("  [%d] %dx %s", i, item.count, item.name))
        end
    elseif cmd == "craft" or cmd == "run" or cmd == "go" then
        if Q.ToggleRun then Q.ToggleRun() end
        if UI and UI.UpdateQueueButtons then UI.UpdateQueueButtons() end
    elseif cmd == "pause" then
        Q.Pause()
        if UI and UI.UpdateQueueButtons then UI.UpdateQueueButtons() end
    elseif cmd == "resume" then
        if Q.IsRunning() and Q.IsPaused() then
            Q.Resume()
        elseif not Q.IsRunning() then
            Q.Start()
        end
        if UI and UI.UpdateQueueButtons then UI.UpdateQueueButtons() end
    elseif cmd == "shop" then
        Q.ShareToChat("SELF")
    elseif cmd == "ahscan" or cmd == "scan" then
        if A and A.RunBackgroundScan then
            A.RunBackgroundScan(true)
        elseif A and A.ScanReagents then
            A.ScanReagents(true)
        end
    elseif cmd == "profit" or cmd == "profits" then
        local ah = _G.AuctionHouseFrame or _G.AuctionFrame
        if ah and ah:IsShown() and UI.OpenAtAH then
            UI.OpenAtAH(ah, "profit")
        else
            local p = _G.ProfessionsFrame or _G.TradeSkillFrame or _G.CraftFrame
            if p and p:IsShown() and UI.OpenAtAH then
                UI.OpenAtAH(p, "profit")
            else
                DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99MyCrafting:|r Open a profession window or the Auction House first.")
            end
        end
    elseif cmd == "clear" then
        Q.Clear()
        DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99MyCrafting:|r Crafting queue cleared.")
    elseif cmd == "autobuy" then
        if arg == "on" then
            _G.MyCraftingDB.options.autoBuyVendor = true
            DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99MyCrafting:|r Vendor auto-buy enabled.")
        elseif arg == "off" then
            _G.MyCraftingDB.options.autoBuyVendor = false
            DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99MyCrafting:|r Vendor auto-buy disabled.")
        else
            local curr = _G.MyCraftingDB.options.autoBuyVendor
            _G.MyCraftingDB.options.autoBuyVendor = not curr
            DEFAULT_CHAT_FRAME:AddMessage(string.format("|cff33ff99MyCrafting:|r Vendor auto-buy is now %s.", _G.MyCraftingDB.options.autoBuyVendor and "|cff00ff00ON|r" or "|cffff2020OFF|r"))
        end
    elseif cmd == "autoopen" then
        if arg == "on" then
            _G.MyCraftingDB.options.autoOpen = true
            DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99MyCrafting:|r Auto-open enabled.")
        elseif arg == "off" then
            _G.MyCraftingDB.options.autoOpen = false
            DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99MyCrafting:|r Auto-open disabled.")
        else
            local curr = _G.MyCraftingDB.options.autoOpen
            _G.MyCraftingDB.options.autoOpen = not curr
            DEFAULT_CHAT_FRAME:AddMessage(string.format("|cff33ff99MyCrafting:|r Auto-open is now %s.", _G.MyCraftingDB.options.autoOpen and "|cff00ff00ON|r" or "|cffff2020OFF|r"))
        end
    elseif cmd == "reset" then
        if _G.MyCraftingDB then
            _G.MyCraftingDB.sidePanelPos = nil
            _G.MyCraftingDB.options.sidePanelOpen = true
        end
        local parent = _G.ProfessionsFrame or _G.TradeSkillFrame or _G.CraftFrame
        if parent then
            parent:ClearAllPoints()
            parent:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
            UI.PositionSidePanel(parent)
            local panel = UI.GetSidePanel(parent)
            panel:Show()
            UI.Refresh()
        end
        DEFAULT_CHAT_FRAME:AddMessage("|cff33ff99MyCrafting:|r Window and side panel position reset.")
    else
        PrintHelp()
    end
end
