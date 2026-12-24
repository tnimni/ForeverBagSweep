local ADDON_NAME, ns = ...

local Compat = {}
ns.Compat = Compat

-- Container API wrappers (WoW Forever 1.60.1 uses modern C_Container namespace)
function Compat.GetContainerNumSlots(bagID)
    if C_Container and C_Container.GetContainerNumSlots then
        return C_Container.GetContainerNumSlots(bagID) or 0
    elseif GetContainerNumSlots then
        return GetContainerNumSlots(bagID) or 0
    end
    return 0
end

function Compat.GetContainerItemInfo(bagID, slot)
    if C_Container and C_Container.GetContainerItemInfo then
        return C_Container.GetContainerItemInfo(bagID, slot)
    elseif GetContainerItemInfo then
        local icon, itemCount, locked, quality, readable, lootable, itemLink, isFiltered, noValue, itemID, isBound =
            GetContainerItemInfo(bagID, slot)
        if not itemID then
            return nil
        end
        return {
            iconFileID = icon,
            stackCount = itemCount or 1,
            isLocked = locked,
            quality = quality,
            isReadable = readable,
            hasLoot = lootable,
            hyperlink = itemLink,
            isFiltered = isFiltered,
            hasNoValue = noValue,
            itemID = itemID,
            isBound = isBound,
        }
    end
    return nil
end

function Compat.GetContainerItemQuestInfo(bagID, slot)
    if C_Container and C_Container.GetContainerItemQuestInfo then
        local info = C_Container.GetContainerItemQuestInfo(bagID, slot)
        if type(info) == "table" then
            return info.isQuestItem or false, info.questID, info.isActive or false
        end
    elseif GetContainerItemQuestInfo then
        local isQuestItem, questID, isActive = GetContainerItemQuestInfo(bagID, slot)
        return isQuestItem or false, questID, isActive or false
    end
    return false, nil, false
end

function Compat.UseContainerItem(bagID, slot)
    if C_Container and C_Container.UseContainerItem then
        C_Container.UseContainerItem(bagID, slot)
    elseif UseContainerItem then
        UseContainerItem(bagID, slot)
    end
end

function Compat.PickupContainerItem(bagID, slot)
    if C_Container and C_Container.PickupContainerItem then
        C_Container.PickupContainerItem(bagID, slot)
    elseif PickupContainerItem then
        PickupContainerItem(bagID, slot)
    end
end

function Compat.ClearCursor()
    if ClearCursor then
        ClearCursor()
    end
end

-- Safely equip an item from a bag slot even while a vendor/bank/mailbox frame is open
-- (never uses UseContainerItem, which would sell/deposit instead of equipping).
function Compat.EquipBagItem(bagID, slot)
    if InCombatLockdown and InCombatLockdown() then
        return false, "combat"
    end
    Compat.ClearCursor()
    Compat.PickupContainerItem(bagID, slot)
    if AutoEquipCursorItem then
        AutoEquipCursorItem()
        Compat.ClearCursor()
        return true
    end
    Compat.ClearCursor()
    return false, "unavailable"
end

-- Permanently destroy an item from a bag slot (must be called from a hardware click event)
function Compat.DestroyBagItem(bagID, slot, expectedItemID)
    if InCombatLockdown and InCombatLockdown() then
        return false, "combat"
    end
    local info = Compat.GetContainerItemInfo(bagID, slot)
    if not info or (expectedItemID and info.itemID ~= expectedItemID) then
        return false, "missing"
    end
    if info.isLocked then
        return false, "locked"
    end
    if not DeleteCursorItem then
        return false, "unavailable"
    end
    Compat.ClearCursor()
    Compat.PickupContainerItem(bagID, slot)
    DeleteCursorItem()
    Compat.ClearCursor()
    return true
end

-- Sort player bags using Blizzard's built-in bag sorter
function Compat.SortBags()
    if InCombatLockdown and InCombatLockdown() then
        return false, "combat"
    end
    if C_Container and C_Container.SortBags then
        C_Container.SortBags()
        return true
    elseif SortBags then
        SortBags()
        return true
    end
    return false, "unavailable"
end

-- Sort bank bags (and reagent bank if unlocked) when at a banker
function Compat.SortBankBags()
    if InCombatLockdown and InCombatLockdown() then
        return false, "combat"
    end
    local sorted = false
    if C_Container and C_Container.SortBankBags then
        C_Container.SortBankBags()
        sorted = true
    elseif SortBankBags then
        SortBankBags()
        sorted = true
    end
    if C_Container and C_Container.SortReagentBankBags and IsReagentBankUnlocked and IsReagentBankUnlocked() then
        C_Container.SortReagentBankBags()
        sorted = true
    end
    if sorted then
        return true
    end
    return false, "unavailable"
end

function Compat.GetMaxMailAttachments()
    return ATTACHMENTS_MAX_SEND or 12
end

function Compat.GetSendMailItem(index)
    if GetSendMailItem then
        return GetSendMailItem(index)
    end
    return nil
end

-- Item API wrappers
function Compat.GetItemInfo(itemIdentifier)
    if C_Item and C_Item.GetItemInfo then
        return C_Item.GetItemInfo(itemIdentifier)
    elseif GetItemInfo then
        return GetItemInfo(itemIdentifier)
    end
    return nil
end

function Compat.GetDetailedItemLevelInfo(itemIdentifier)
    if C_Item and C_Item.GetDetailedItemLevelInfo then
        return C_Item.GetDetailedItemLevelInfo(itemIdentifier)
    elseif GetDetailedItemLevelInfo then
        return GetDetailedItemLevelInfo(itemIdentifier)
    end
    return nil
end

function Compat.IsBound(bagID, slot, containerInfo)
    if containerInfo and containerInfo.isBound ~= nil then
        return containerInfo.isBound
    end
    if ItemLocation and C_Item and C_Item.IsBound then
        local loc = ItemLocation:CreateFromBagAndSlot(bagID, slot)
        if loc and loc:IsValid() then
            return C_Item.IsBound(loc)
        end
    end
    return false
end

-- Equipment Manager unpacking wrapper (supports both modern and legacy clients)
function Compat.UnpackEquipmentLocation(location)
    if not location or location <= 1 then
        return nil
    end

    if EquipmentManager_GetLocationData then
        local data = EquipmentManager_GetLocationData(location)
        if data then
            return {
                isPlayer = data.isPlayer or false,
                isBank = data.isBank or false,
                isBags = data.isBags or false,
                bag = data.bag,
                slot = data.slot,
            }
        end
    elseif EquipmentManager_UnpackLocation then
        local player, bank, bags, voidStorageOrSlot, slotOrBag, bagMaybe = EquipmentManager_UnpackLocation(location)
        -- Handle both 5-return (player, bank, bags, slot, bag) and 6-return (player, bank, bags, voidStorage, slot, bag)
        local slot, bag
        if type(voidStorageOrSlot) == "boolean" then
            slot = slotOrBag
            bag = bagMaybe
        else
            slot = voidStorageOrSlot
            bag = slotOrBag
        end
        return {
            isPlayer = player or false,
            isBank = bank or false,
            isBags = bags or false,
            bag = bag,
            slot = slot,
        }
    end

    return nil
end

-- Bag indices to scan (Backpack 0..4 plus Reagent Bag if present)
function Compat.GetPlayerBagIndices()
    local bags = {}
    local maxBag = NUM_BAG_SLOTS or 4
    for bagID = 0, maxBag do
        table.insert(bags, bagID)
    end
    if Enum and Enum.BagIndex and Enum.BagIndex.ReagentBag then
        local reagentBag = Enum.BagIndex.ReagentBag
        if reagentBag > maxBag then
            table.insert(bags, reagentBag)
        end
    end
    return bags
end

-- Bank container indices (Main Bank + equipped Bank Bags + Reagent Bank if unlocked)
function Compat.GetBankBagIndices()
    local bags = {}
    local seen = {}
    local function addBag(id)
        if id ~= nil and not seen[id] then
            if Compat.GetContainerNumSlots(id) > 0 then
                seen[id] = true
                table.insert(bags, id)
            end
        end
    end

    addBag((Enum and Enum.BagIndex and Enum.BagIndex.Bank) or BANK_CONTAINER or -1)

    if Enum and Enum.BagIndex and Enum.BagIndex.BankBag_1 then
        for i = 1, 7 do
            addBag(Enum.BagIndex["BankBag_" .. i])
        end
    else
        local firstBank = (NUM_BAG_SLOTS or 4) + 1
        local numBankBags = NUM_BANKBAGSLOTS or 7
        for bagID = firstBank, firstBank + numBankBags - 1 do
            if not (Enum and Enum.BagIndex and bagID == Enum.BagIndex.ReagentBag) then
                addBag(bagID)
            end
        end
    end

    if IsReagentBankUnlocked and IsReagentBankUnlocked() then
        addBag((Enum and Enum.BagIndex and Enum.BagIndex.Reagentbank) or REAGENTBANK_CONTAINER or -3)
    end

    return bags
end

-- Detect whether a bag item cannot be used/equipped by the player by scanning
-- Blizzard tooltip red requirement lines (armor/weapon proficiency, class, race,
-- level, profession, reputation, already known, etc.).
local scanTooltip = nil

local function isRedColor(r, g, b)
    return r and g and b and r >= 0.9 and g <= 0.25 and b <= 0.25
end

local function isIgnoredRedLine(text)
    if not text or text == "" then
        return true
    end
    local lower = string.lower(text)
    -- Broken gear durability ("Durability 0 / 50") is repairable, not unusable
    if lower:find("durability", 1, true) then
        return true
    end
    return false
end

-- Read all plain tooltip left-text lines for an item (by hyperlink, bag/slot, or inventory slot)
function Compat.GetItemTooltipLines(itemLink, bagID, slot, invSlot)
    local lines = {}

    if C_TooltipInfo then
        local ok, data
        if bagID ~= nil and slot ~= nil and C_TooltipInfo.GetBagItem then
            ok, data = pcall(C_TooltipInfo.GetBagItem, bagID, slot)
        elseif invSlot ~= nil and C_TooltipInfo.GetInventoryItem then
            ok, data = pcall(C_TooltipInfo.GetInventoryItem, "player", invSlot)
        elseif itemLink and C_TooltipInfo.GetHyperlink then
            ok, data = pcall(C_TooltipInfo.GetHyperlink, itemLink)
        end
        if ok and data and data.lines then
            for i = 2, #data.lines do
                local line = data.lines[i]
                if line and line.leftText and line.leftText ~= "" then
                    table.insert(lines, line.leftText)
                end
            end
            if #lines > 0 then
                return lines
            end
        end
    end

    -- Legacy fallback via hidden GameTooltip
    if CreateFrame and WorldFrame then
        if not scanTooltip then
            scanTooltip = CreateFrame("GameTooltip", "ForeverBagSweepScanTooltip", nil, "GameTooltipTemplate")
            scanTooltip:SetOwner(WorldFrame, "ANCHOR_NONE")
        end
        scanTooltip:ClearLines()
        if bagID ~= nil and slot ~= nil then
            scanTooltip:SetBagItem(bagID, slot)
        elseif invSlot ~= nil then
            scanTooltip:SetInventoryItem("player", invSlot)
        elseif itemLink then
            scanTooltip:SetHyperlink(itemLink)
        end
        local numLines = scanTooltip:NumLines() or 0
        for i = 2, numLines do
            local leftFS = _G["ForeverBagSweepScanTooltipTextLeft" .. i]
            if leftFS then
                local text = leftFS:GetText()
                if text and text ~= "" then
                    table.insert(lines, text)
                end
            end
        end
    end

    return lines
end

function Compat.GetBagItemRedLines(bagID, slot)
    local redLines = {}

    -- 1. Modern WoW (10.x / Forever 1.60.1): C_TooltipInfo.GetBagItem
    if C_TooltipInfo and C_TooltipInfo.GetBagItem then
        local ok, data = pcall(C_TooltipInfo.GetBagItem, bagID, slot)
        if ok and data and data.lines then
            for i = 2, #data.lines do
                local line = data.lines[i]
                if line then
                    if line.leftText and line.leftColor and isRedColor(line.leftColor.r, line.leftColor.g, line.leftColor.b) then
                        if not isIgnoredRedLine(line.leftText) then
                            table.insert(redLines, line.leftText)
                        end
                    end
                    if line.rightText and line.rightColor and isRedColor(line.rightColor.r, line.rightColor.g, line.rightColor.b) then
                        if not isIgnoredRedLine(line.rightText) then
                            table.insert(redLines, line.rightText)
                        end
                    end
                end
            end
        end
    -- 2. Legacy fallback: hidden GameTooltip scan
    elseif CreateFrame and WorldFrame then
        if not scanTooltip then
            scanTooltip = CreateFrame("GameTooltip", "ForeverBagSweepScanTooltip", nil, "GameTooltipTemplate")
            scanTooltip:SetOwner(WorldFrame, "ANCHOR_NONE")
        end
        scanTooltip:ClearLines()
        scanTooltip:SetBagItem(bagID, slot)
        local numLines = scanTooltip:NumLines() or 0
        for i = 2, numLines do
            local leftFS = _G["ForeverBagSweepScanTooltipTextLeft" .. i]
            if leftFS then
                local text = leftFS:GetText()
                local r, g, b = leftFS:GetTextColor()
                if text and isRedColor(r, g, b) and not isIgnoredRedLine(text) then
                    table.insert(redLines, text)
                end
            end
            local rightFS = _G["ForeverBagSweepScanTooltipTextRight" .. i]
            if rightFS then
                local text = rightFS:GetText()
                local r, g, b = rightFS:GetTextColor()
                if text and isRedColor(r, g, b) and not isIgnoredRedLine(text) then
                    table.insert(redLines, text)
                end
            end
        end
    end

    return redLines
end

function Compat.GetBagItemUnusableReason(bagID, slot, itemMinLevel, playerLevel)
    local redLines = Compat.GetBagItemRedLines(bagID, slot)
    if #redLines > 0 then
        return true, redLines[1], redLines
    end

    -- Direct level fallback if tooltip wasn't populated yet
    if itemMinLevel and playerLevel and itemMinLevel > playerLevel then
        local lvlMsg = string.format("Requires Level %d", itemMinLevel)
        return true, lvlMsg, { lvlMsg }
    end

    return false, nil, redLines
end

-- Returns a lowercase set of professions/skills known by the player, plus a count.
-- Supports both modern GetProfessions() and Classic/Forever GetNumSkillLines().
function Compat.GetPlayerProfessions()
    local profs = {}
    local count = 0

    local function addProf(name)
        if name and name ~= "" then
            local key = string.lower(name:match("^%s*(.-)%s*$"))
            if key ~= "" and not profs[key] then
                profs[key] = true
                count = count + 1
            end
        end
    end

    if GetProfessions and GetProfessionInfo then
        local ok, p1, p2, p3, p4, p5, p6 = pcall(GetProfessions)
        if ok then
            for _, idx in ipairs({ p1, p2, p3, p4, p5, p6 }) do
                if idx then
                    local okInfo, name = pcall(GetProfessionInfo, idx)
                    if okInfo and name then
                        addProf(name)
                    end
                end
            end
        end
    end

    if GetNumSkillLines and GetSkillLineInfo then
        local okNum, numSkills = pcall(GetNumSkillLines)
        if okNum and numSkills and numSkills > 0 then
            for i = 1, numSkills do
                local okLine, skillName, isHeader = pcall(GetSkillLineInfo, i)
                if okLine and skillName and not isHeader then
                    addProf(skillName)
                end
            end
        end
    end

    return profs, count
end

-- Money formatting helper
function Compat.FormatMoney(copper)
    copper = tonumber(copper) or 0
    if copper <= 0 then
        return "|cff888888No value|r"
    end
    if GetCoinTextureString then
        return GetCoinTextureString(copper)
    end
    local gold = math.floor(copper / 10000)
    local silver = math.floor((copper % 10000) / 100)
    local remCopper = copper % 100
    local parts = {}
    if gold > 0 then
        table.insert(parts, string.format("|cffffd700%dg|r", gold))
    end
    if silver > 0 or gold > 0 then
        table.insert(parts, string.format("|cffc7c7cf%ds|r", silver))
    end
    table.insert(parts, string.format("|cffeda55f%dc|r", remCopper))
    return table.concat(parts, " ")
end
