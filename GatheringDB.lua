-- GatheringDB.lua: Mining & Herbalism node skill level thresholds and world tooltip enhancement.
local ADDON_NAME, NS = ...
local G = {}
NS.GatheringDB = G

-- Node database: [lowercase normalized node name] = { prof, req, yellow, green, gray }
local NODES = {
    -- Mining Veins & Deposits (Classic / Forever)
    ["copper vein"]                     = { prof = "Mining", req = 1,   yellow = 25,  green = 50,  gray = 100 },
    ["rich copper vein"]                = { prof = "Mining", req = 1,   yellow = 25,  green = 50,  gray = 100 },
    ["tin vein"]                        = { prof = "Mining", req = 65,  yellow = 90,  green = 115, gray = 165 },
    ["rich tin vein"]                   = { prof = "Mining", req = 65,  yellow = 90,  green = 115, gray = 165 },
    ["incendicite mineral vein"]        = { prof = "Mining", req = 65,  yellow = 90,  green = 115, gray = 165 },
    ["silver vein"]                     = { prof = "Mining", req = 75,  yellow = 100, green = 125, gray = 175 },
    ["ooze covered silver vein"]        = { prof = "Mining", req = 75,  yellow = 100, green = 125, gray = 175 },
    ["rich silver vein"]                = { prof = "Mining", req = 75,  yellow = 100, green = 125, gray = 175 },
    ["lesser bloodstone deposit"]       = { prof = "Mining", req = 75,  yellow = 100, green = 125, gray = 175 },
    ["bloodstone deposit"]              = { prof = "Mining", req = 75,  yellow = 100, green = 125, gray = 175 },
    ["iron deposit"]                    = { prof = "Mining", req = 125, yellow = 150, green = 175, gray = 225 },
    ["rich iron deposit"]               = { prof = "Mining", req = 125, yellow = 150, green = 175, gray = 225 },
    ["indurium mineral vein"]           = { prof = "Mining", req = 150, yellow = 175, green = 200, gray = 250 },
    ["gold vein"]                       = { prof = "Mining", req = 155, yellow = 180, green = 205, gray = 255 },
    ["ooze covered gold vein"]          = { prof = "Mining", req = 155, yellow = 180, green = 205, gray = 255 },
    ["rich gold vein"]                  = { prof = "Mining", req = 155, yellow = 180, green = 205, gray = 255 },
    ["mithril deposit"]                 = { prof = "Mining", req = 175, yellow = 200, green = 225, gray = 275 },
    ["ooze covered mithril deposit"]    = { prof = "Mining", req = 175, yellow = 200, green = 225, gray = 275 },
    ["rich mithril deposit"]            = { prof = "Mining", req = 175, yellow = 200, green = 225, gray = 275 },
    ["truesilver deposit"]              = { prof = "Mining", req = 230, yellow = 255, green = 280, gray = 330 },
    ["truesilver vein"]                 = { prof = "Mining", req = 230, yellow = 255, green = 280, gray = 330 },
    ["ooze covered truesilver deposit"] = { prof = "Mining", req = 230, yellow = 255, green = 280, gray = 330 },
    ["dark iron deposit"]               = { prof = "Mining", req = 230, yellow = 255, green = 280, gray = 330 },
    ["thorium vein"]                    = { prof = "Mining", req = 245, yellow = 270, green = 295, gray = 345 },
    ["small thorium vein"]              = { prof = "Mining", req = 245, yellow = 270, green = 295, gray = 345 },
    ["ooze covered thorium vein"]       = { prof = "Mining", req = 245, yellow = 270, green = 295, gray = 345 },
    ["rich thorium vein"]               = { prof = "Mining", req = 275, yellow = 300, green = 325, gray = 350 },
    ["ooze covered rich thorium vein"]  = { prof = "Mining", req = 275, yellow = 300, green = 325, gray = 350 },
    ["hakkari thorium vein"]            = { prof = "Mining", req = 275, yellow = 300, green = 325, gray = 350 },
    ["small obsidian chunk"]            = { prof = "Mining", req = 305, yellow = 305, green = 305, gray = 350 },
    ["large obsidian chunk"]            = { prof = "Mining", req = 305, yellow = 305, green = 305, gray = 350 },

    -- Mining Veins & Deposits (TBC)
    ["fel iron deposit"]                = { prof = "Mining", req = 275, yellow = 300, green = 325, gray = 375 },
    ["adamantite deposit"]              = { prof = "Mining", req = 325, yellow = 350, green = 375, gray = 425 },
    ["rich adamantite deposit"]         = { prof = "Mining", req = 350, yellow = 375, green = 400, gray = 450 },
    ["nethercite deposit"]              = { prof = "Mining", req = 350, yellow = 375, green = 400, gray = 450 },
    ["khorium vein"]                    = { prof = "Mining", req = 375, yellow = 400, green = 425, gray = 475 },

    -- Mining Veins & Deposits (WotLK)
    ["cobalt deposit"]                  = { prof = "Mining", req = 350, yellow = 375, green = 400, gray = 450 },
    ["rich cobalt deposit"]             = { prof = "Mining", req = 375, yellow = 400, green = 425, gray = 475 },
    ["saronite deposit"]                = { prof = "Mining", req = 400, yellow = 425, green = 450, gray = 500 },
    ["rich saronite deposit"]           = { prof = "Mining", req = 425, yellow = 450, green = 475, gray = 525 },
    ["pure saronite deposit"]           = { prof = "Mining", req = 450, yellow = 475, green = 500, gray = 550 },
    ["titanium vein"]                   = { prof = "Mining", req = 450, yellow = 475, green = 500, gray = 550 },

    -- Herbalism Nodes (Classic / Forever)
    ["peacebloom"]                      = { prof = "Herbalism", req = 1,   yellow = 25,  green = 50,  gray = 100 },
    ["silverleaf"]                      = { prof = "Herbalism", req = 1,   yellow = 25,  green = 50,  gray = 100 },
    ["bloodthistle"]                    = { prof = "Herbalism", req = 1,   yellow = 25,  green = 50,  gray = 100 },
    ["earthroot"]                       = { prof = "Herbalism", req = 15,  yellow = 40,  green = 65,  gray = 115 },
    ["mageroyal"]                       = { prof = "Herbalism", req = 50,  yellow = 75,  green = 100, gray = 150 },
    ["briarthorn"]                      = { prof = "Herbalism", req = 70,  yellow = 95,  green = 120, gray = 170 },
    ["stranglekelp"]                    = { prof = "Herbalism", req = 85,  yellow = 110, green = 135, gray = 185 },
    ["bruiseweed"]                      = { prof = "Herbalism", req = 100, yellow = 125, green = 150, gray = 200 },
    ["wild steelbloom"]                 = { prof = "Herbalism", req = 115, yellow = 140, green = 165, gray = 215 },
    ["grave moss"]                      = { prof = "Herbalism", req = 120, yellow = 145, green = 170, gray = 220 },
    ["kingsblood"]                      = { prof = "Herbalism", req = 125, yellow = 150, green = 175, gray = 225 },
    ["liferoot"]                        = { prof = "Herbalism", req = 150, yellow = 175, green = 200, gray = 250 },
    ["fadeleaf"]                        = { prof = "Herbalism", req = 160, yellow = 185, green = 210, gray = 260 },
    ["goldthorn"]                       = { prof = "Herbalism", req = 170, yellow = 195, green = 220, gray = 270 },
    ["khadgar's whisker"]               = { prof = "Herbalism", req = 185, yellow = 210, green = 235, gray = 285 },
    ["wintersbite"]                     = { prof = "Herbalism", req = 195, yellow = 220, green = 245, gray = 295 },
    ["dragon's teeth"]                  = { prof = "Herbalism", req = 195, yellow = 220, green = 245, gray = 295 },
    ["firebloom"]                       = { prof = "Herbalism", req = 205, yellow = 230, green = 255, gray = 305 },
    ["purple lotus"]                    = { prof = "Herbalism", req = 210, yellow = 235, green = 260, gray = 310 },
    ["arthas' tears"]                   = { prof = "Herbalism", req = 220, yellow = 245, green = 270, gray = 320 },
    ["arthas's tears"]                  = { prof = "Herbalism", req = 220, yellow = 245, green = 270, gray = 320 },
    ["sungrass"]                        = { prof = "Herbalism", req = 230, yellow = 255, green = 280, gray = 330 },
    ["blindweed"]                       = { prof = "Herbalism", req = 235, yellow = 260, green = 285, gray = 335 },
    ["ghost mushroom"]                  = { prof = "Herbalism", req = 245, yellow = 270, green = 295, gray = 345 },
    ["gromsblood"]                      = { prof = "Herbalism", req = 250, yellow = 275, green = 300, gray = 350 },
    ["golden sansam"]                   = { prof = "Herbalism", req = 260, yellow = 285, green = 310, gray = 360 },
    ["dreamfoil"]                       = { prof = "Herbalism", req = 270, yellow = 295, green = 320, gray = 370 },
    ["mountain silversage"]             = { prof = "Herbalism", req = 280, yellow = 305, green = 330, gray = 380 },
    ["plaguebloom"]                     = { prof = "Herbalism", req = 285, yellow = 310, green = 335, gray = 385 },
    ["sorrowmoss"]                      = { prof = "Herbalism", req = 285, yellow = 310, green = 335, gray = 385 },
    ["icecap"]                          = { prof = "Herbalism", req = 290, yellow = 315, green = 340, gray = 390 },
    ["black lotus"]                     = { prof = "Herbalism", req = 300, yellow = 325, green = 350, gray = 400 },
    ["bloodvine"]                       = { prof = "Herbalism", req = 300, yellow = 325, green = 350, gray = 400 },

    -- Herbalism Nodes (TBC)
    ["felweed"]                         = { prof = "Herbalism", req = 300, yellow = 325, green = 350, gray = 400 },
    ["dreaming glory"]                  = { prof = "Herbalism", req = 315, yellow = 340, green = 365, gray = 415 },
    ["ragveil"]                         = { prof = "Herbalism", req = 325, yellow = 350, green = 375, gray = 425 },
    ["terocone"]                        = { prof = "Herbalism", req = 325, yellow = 350, green = 375, gray = 425 },
    ["flame cap"]                       = { prof = "Herbalism", req = 335, yellow = 360, green = 385, gray = 435 },
    ["ancient lichen"]                  = { prof = "Herbalism", req = 340, yellow = 365, green = 390, gray = 440 },
    ["netherbloom"]                     = { prof = "Herbalism", req = 350, yellow = 375, green = 400, gray = 450 },
    ["nightmare vine"]                  = { prof = "Herbalism", req = 365, yellow = 390, green = 415, gray = 465 },
    ["mana thistle"]                    = { prof = "Herbalism", req = 375, yellow = 400, green = 425, gray = 475 },

    -- Herbalism Nodes (WotLK)
    ["goldclover"]                      = { prof = "Herbalism", req = 350, yellow = 375, green = 400, gray = 450 },
    ["firethorn"]                       = { prof = "Herbalism", req = 360, yellow = 385, green = 410, gray = 460 },
    ["tiger lily"]                      = { prof = "Herbalism", req = 375, yellow = 400, green = 425, gray = 475 },
    ["deadnettle"]                      = { prof = "Herbalism", req = 375, yellow = 400, green = 425, gray = 475 },
    ["talandra's rose"]                 = { prof = "Herbalism", req = 385, yellow = 410, green = 435, gray = 485 },
    ["adder's tongue"]                  = { prof = "Herbalism", req = 400, yellow = 425, green = 450, gray = 500 },
    ["lichbloom"]                       = { prof = "Herbalism", req = 425, yellow = 450, green = 475, gray = 525 },
    ["icethorn"]                        = { prof = "Herbalism", req = 435, yellow = 460, green = 485, gray = 535 },
    ["frost lotus"]                     = { prof = "Herbalism", req = 450, yellow = 475, green = 500, gray = 550 },
}

local function IsSecret(val)
    return (_G.issecretvalue and _G.issecretvalue(val)) and true or false
end

local function StripEscapes(raw)
    local s = raw:gsub("|T.-|t", "")
    s = s:gsub("|A.-|a", "")
    s = s:gsub("|c%x%x%x%x%x%x%x%x", "")
    s = s:gsub("|cn[^:]+:", "")
    s = s:gsub("|r", "")
    return s
end

local function NormalizeNodeName(raw)
    if not raw or IsSecret(raw) or type(raw) ~= "string" then
        return nil
    end
    local s = StripEscapes(raw)
    s = s:gsub("%-", " ")
    s = s:gsub("%s+", " ")
    s = s:match("^%s*(.-)%s*$")
    if not s or s == "" then
        return nil
    end
    return s:lower()
end

-- Get player's current skill rank for "Mining" or "Herbalism"
function G.GetGatheringSkill(profName)
    if not profName then return nil end
    local target = profName:lower()

    -- 1. Modern GetProfessions() API (iterate fixed slots 1..6 to avoid stopping on nil holes)
    if _G.GetProfessions and _G.GetProfessionInfo then
        local profs = { _G.GetProfessions() }
        for i = 1, 6 do
            local idx = profs[i]
            if idx then
                local name, _, skillLevel, maxSkillLevel = _G.GetProfessionInfo(idx)
                if name then
                    local lower = name:lower()
                    if lower == target or lower:find(target, 1, true) then
                        return skillLevel, maxSkillLevel
                    end
                end
            end
        end
    end

    -- 2. Classic GetSkillLineInfo() API
    if _G.GetNumSkillLines and _G.GetSkillLineInfo then
        for i = 1, _G.GetNumSkillLines() do
            local skillName, isHeader, _, skillRank, _, _, skillMaxRank = _G.GetSkillLineInfo(i)
            if not isHeader and skillName then
                local lower = skillName:lower()
                if lower == target or lower:find(target, 1, true) then
                    return skillRank, skillMaxRank
                end
            end
        end
    end

    return nil
end

function G.GetNodeInfo(nodeName)
    local key = NormalizeNodeName(nodeName)
    if not key then return nil end
    if NODES[key] then
        return NODES[key]
    end

    -- Fallback: strip trailing parenthetical or bracketed annotations from addons
    local stripped = key
    for _ = 1, 3 do
        local nextStr = stripped:gsub("%s*%([^)]*%)$", ""):gsub("%s*%[[^%]]*%]$", ""):match("^%s*(.-)%s*$")
        if nextStr == stripped then break end
        stripped = nextStr
        if stripped ~= "" and NODES[stripped] then
            return NODES[stripped]
        end
    end

    return nil
end

-- Safe tooltip line reader
local function GetSafeLineText(tooltip, index)
    if not tooltip or not index then return nil end
    local prefix = (tooltip.GetName and tooltip:GetName()) or "GameTooltip"
    local fs = _G[prefix .. "TextLeft" .. index]
    if not fs or not fs.GetText then return nil end
    local ok, text = pcall(fs.GetText, fs)
    if not ok or not text or IsSecret(text) or type(text) ~= "string" then
        return nil
    end
    return text
end

local function IsBlockedTooltipType(tooltipData)
    if not tooltipData or not tooltipData.type then return false end
    local enum = _G.Enum and _G.Enum.TooltipDataType
    if not enum then return false end
    local dt = tooltipData.type
    return dt == enum.Item
        or dt == enum.Unit
        or dt == enum.Spell
        or dt == enum.Macro
        or dt == enum.Aura
end

local function IsItemOrUnitTooltip(tooltip, tooltipData)
    -- Gathering world objects typically have "Mining" / "Herbalism" on line 2
    local line2 = NormalizeNodeName(GetSafeLineText(tooltip, 2))
    if line2 and (line2:find("mining", 1, true) or line2:find("herbalism", 1, true)) then
        return false
    end

    if IsBlockedTooltipType(tooltipData) then
        return true
    end

    if tooltip.GetItem then
        local ok, _, itemLink = pcall(tooltip.GetItem, tooltip)
        if ok and itemLink and not IsSecret(itemLink) then
            return true
        end
    end

    if tooltip.GetUnit then
        local ok, _, unit = pcall(tooltip.GetUnit, tooltip)
        if ok and unit and not IsSecret(unit) then
            return true
        end
    end

    return false
end

local function ExtractNodesFromTooltip(tooltip)
    local numLines = (tooltip.NumLines and tooltip:NumLines()) or 0
    if IsSecret(numLines) or type(numLines) ~= "number" or numLines <= 0 then
        return nil
    end

    local matches = {}
    local seen = {}
    local maxScan = math.min(numLines, 8)

    for i = 1, maxScan do
        local lineText = GetSafeLineText(tooltip, i)
        if lineText and lineText ~= "" then
            for seg in lineText:gmatch("[^\n]+") do
                local node = G.GetNodeInfo(seg)
                if node then
                    local norm = NormalizeNodeName(seg)
                    local dedupKey = (norm or seg) .. "|" .. node.prof
                    if not seen[dedupKey] then
                        seen[dedupKey] = true
                        local display = StripEscapes(seg):match("^%s*(.-)%s*$") or seg
                        table.insert(matches, {
                            displayName = display,
                            node = node,
                        })
                    end
                end
            end
        end
    end

    -- Dynamic fallback for custom nodes displaying "Requires Mining (X)" / "Requires Herbalism (X)"
    if #matches == 0 then
        local line1Raw = GetSafeLineText(tooltip, 1)
        local line1Display = line1Raw and (StripEscapes(line1Raw):match("^%s*(.-)%s*$") or line1Raw) or "Gathering Node"
        local maxReqScan = math.min(numLines, 4)
        for i = 2, maxReqScan do
            local lineText = NormalizeNodeName(GetSafeLineText(tooltip, i))
            if lineText then
                local prof, reqStr = lineText:match("requires%s+(mining)%s*%((%d+)%)")
                if not prof then
                    prof, reqStr = lineText:match("requires%s+(herbalism)%s*%((%d+)%)")
                end
                if prof and reqStr then
                    local req = tonumber(reqStr)
                    if req and req > 0 then
                        table.insert(matches, {
                            displayName = line1Display,
                            node = {
                                prof = (prof == "mining") and "Mining" or "Herbalism",
                                req = req,
                                yellow = req + 25,
                                green = req + 50,
                                gray = req + 100,
                            },
                        })
                        break
                    end
                end
            end
        end
    end

    if #matches == 0 then
        return nil
    end
    return matches
end

-- Hook GameTooltip to display gathering skill thresholds for world and minimap nodes
local hooked = false
function G.HookTooltip()
    if hooked or not _G.GameTooltip then return end
    hooked = true

    local function ClearNodeState(tooltip)
        tooltip.MyCraftingNodeAdded = nil
        tooltip.MyCraftingCheckedSig = nil
        tooltip.MyCraftingLastLine1 = nil
        tooltip.MyCraftingExpectedLines = nil
    end

    local function AppendNodeBlock(tooltip, entry, isMulti, skillCache)
        local node = entry.node
        if skillCache[node.prof] == nil then
            local skill = G.GetGatheringSkill(node.prof)
            skillCache[node.prof] = skill or false
        end
        local curSkill = skillCache[node.prof] or nil

        if isMulti then
            tooltip:AddLine(string.format("|cff33ff99MyCrafting — %s (%s)|r", entry.displayName, node.prof))
        else
            tooltip:AddLine(string.format("|cff33ff99MyCrafting — %s|r", node.prof))
        end

        tooltip:AddLine(string.format(
            "|cffff8040%d|r / |cffffff00%d|r / |cff40c040%d|r / |cff808080%d|r  (Turns Gray at |cffffffff%d|r)",
            node.req, node.yellow, node.green, node.gray, node.gray
        ))

        if curSkill then
            if curSkill < node.req then
                tooltip:AddLine(string.format("|cffff2020Too Low (Requires %d, You: %d)|r", node.req, curSkill))
            elseif curSkill < node.yellow then
                tooltip:AddLine(string.format("|cffff8040Orange (100%% Skill-Up) — You: %d|r", curSkill))
            elseif curSkill < node.green then
                tooltip:AddLine(string.format("|cffffff00Yellow (High Chance) — You: %d|r", curSkill))
            elseif curSkill < node.gray then
                tooltip:AddLine(string.format("|cff40c040Green (Low Chance) — You: %d|r", curSkill))
            else
                tooltip:AddLine(string.format("|cff808080Gray (0%% Skill-Up) — You: %d|r", curSkill))
            end
        end
    end

    local function TryAddNodeLines(tooltip, tooltipData, fromPostCall)
        if not tooltip or tooltip ~= _G.GameTooltip then return end
        if _G.MyCraftingDB and _G.MyCraftingDB.options and _G.MyCraftingDB.options.showGatheringTooltips == false then
            return
        end
        if tooltip.MyCraftingNodeAdded then return end
        if IsItemOrUnitTooltip(tooltip, tooltipData) then return end

        local line1 = GetSafeLineText(tooltip, 1)
        if not line1 or line1 == "" then return end

        local numLines = (tooltip.NumLines and tooltip:NumLines()) or 0
        if IsSecret(numLines) or type(numLines) ~= "number" then return end

        local sig = line1 .. "|" .. tostring(numLines)
        if tooltip.MyCraftingCheckedSig == sig then return end
        tooltip.MyCraftingCheckedSig = sig

        local matches = ExtractNodesFromTooltip(tooltip)
        if not matches then return end

        tooltip.MyCraftingNodeAdded = true
        tooltip.MyCraftingLastLine1 = line1

        tooltip:AddLine(" ")
        local skillCache = {}
        local isMulti = #matches > 1
        for _, entry in ipairs(matches) do
            AppendNodeBlock(tooltip, entry, isMulti, skillCache)
        end

        if not fromPostCall then
            tooltip:Show()
        end
        local postLines = tooltip.NumLines and tooltip:NumLines()
        tooltip.MyCraftingExpectedLines = (not IsSecret(postLines) and type(postLines) == "number") and postLines or nil
    end

    if _G.TooltipDataProcessor and _G.TooltipDataProcessor.AddTooltipPostCall and _G.TooltipDataProcessor.AllTypes then
        _G.TooltipDataProcessor.AddTooltipPostCall(_G.TooltipDataProcessor.AllTypes, function(tooltip, tooltipData)
            if tooltip ~= _G.GameTooltip then return end
            if IsBlockedTooltipType(tooltipData) then
                local line2 = NormalizeNodeName(GetSafeLineText(tooltip, 2))
                if not (line2 and (line2:find("mining", 1, true) or line2:find("herbalism", 1, true))) then
                    return
                end
            end
            TryAddNodeLines(tooltip, tooltipData, true)
        end)
    end

    _G.GameTooltip:HookScript("OnShow", function(tooltip)
        TryAddNodeLines(tooltip, nil, false)
    end)

    _G.GameTooltip:HookScript("OnUpdate", function(tooltip)
        if tooltip.MyCraftingNodeAdded then
            local line1 = GetSafeLineText(tooltip, 1)
            local curLines = tooltip.NumLines and tooltip:NumLines()
            if IsSecret(curLines) or type(curLines) ~= "number" then return end
            if curLines < (tooltip.MyCraftingExpectedLines or 0) or (line1 and line1 ~= tooltip.MyCraftingLastLine1) then
                ClearNodeState(tooltip)
                TryAddNodeLines(tooltip, nil, false)
            end
        else
            TryAddNodeLines(tooltip, nil, false)
        end
    end)

    _G.GameTooltip:HookScript("OnTooltipCleared", ClearNodeState)
    _G.GameTooltip:HookScript("OnHide", ClearNodeState)
end
