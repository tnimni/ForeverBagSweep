local ADDON_NAME, ns = ...

local Compat = ns.Compat
local Evaluator = ns.Evaluator
local Scanner = {}
ns.Scanner = Scanner

-- Items that should never be flagged as unneeded (e.g., Hearthstone)
local ALWAYS_PROTECTED_ITEM_IDS = {
    [6948] = true, -- Hearthstone
}

-- Map equipLoc string to character inventory slot IDs for ilvl comparison
local EQUIP_LOC_TO_SLOTS = {
    INVTYPE_HEAD = { 1 },
    INVTYPE_NECK = { 2 },
    INVTYPE_SHOULDER = { 3 },
    INVTYPE_CHEST = { 5 },
    INVTYPE_ROBE = { 5 },
    INVTYPE_WAIST = { 6 },
    INVTYPE_LEGS = { 7 },
    INVTYPE_FEET = { 8 },
    INVTYPE_WRIST = { 9 },
    INVTYPE_HAND = { 10 },
    INVTYPE_FINGER = { 11, 12 },
    INVTYPE_TRINKET = { 13, 14 },
    INVTYPE_CLOAK = { 15 },
    INVTYPE_WEAPON = { 16, 17 },
    INVTYPE_2HWEAPON = { 16 },
    INVTYPE_WEAPONMAINHAND = { 16 },
    INVTYPE_WEAPONOFFHAND = { 17 },
    INVTYPE_HOLDABLE = { 17 },
    INVTYPE_SHIELD = { 17 },
    INVTYPE_RANGED = { 18 },
    INVTYPE_RANGEDRIGHT = { 18 },
    INVTYPE_THROWN = { 18 },
    INVTYPE_RELIC = { 18 },
}

local IGNORED_EQUIP_LOCS = {
    INVTYPE_BAG = true,
    INVTYPE_QUIVER = true,
    INVTYPE_AMMO = true,
    INVTYPE_TABARD = true,
    INVTYPE_BODY = true, -- Shirt
}

local function addUnique(list, value)
    for _, existing in ipairs(list) do
        if existing == value then
            return
        end
    end
    table.insert(list, value)
end

-- Build lookup tables for all Equipment Manager sets:
--   byBagSlot["bag:slot"] = { "SetA", "SetB" }
--   byItemID[itemID]      = { "SetA", "SetB" }
function Scanner.BuildEquipmentSetIndex()
    local byBagSlot = {}
    local byItemID = {}

    if not C_EquipmentSet or not C_EquipmentSet.GetEquipmentSetIDs then
        return byBagSlot, byItemID
    end

    local setIDs = C_EquipmentSet.GetEquipmentSetIDs()
    if not setIDs then
        return byBagSlot, byItemID
    end

    for _, setID in ipairs(setIDs) do
        local name = C_EquipmentSet.GetEquipmentSetInfo(setID)
        local setName = name or ("Set #" .. tostring(setID))

        -- Exact bag+slot locations
        if C_EquipmentSet.GetItemLocations then
            local locations = C_EquipmentSet.GetItemLocations(setID)
            if locations then
                for _, loc in pairs(locations) do
                    local unpacked = Compat.UnpackEquipmentLocation(loc)
                    if unpacked and unpacked.isBags and unpacked.bag ~= nil and unpacked.slot ~= nil then
                        local key = unpacked.bag .. ":" .. unpacked.slot
                        byBagSlot[key] = byBagSlot[key] or {}
                        addUnique(byBagSlot[key], setName)
                    end
                end
            end
        end

        -- Fallback by itemID (protects set items even if bag slot cache hasn't refreshed yet)
        if C_EquipmentSet.GetItemIDs then
            local itemIDs = C_EquipmentSet.GetItemIDs(setID)
            if itemIDs then
                for _, itemID in pairs(itemIDs) do
                    if itemID and itemID > 0 then
                        byItemID[itemID] = byItemID[itemID] or {}
                        addUnique(byItemID[itemID], setName)
                    end
                end
            end
        end
    end

    return byBagSlot, byItemID
end

-- Returns the lowest currently equipped item level for a given equipLoc (or nil if slot empty)
local function getEquippedSlotItemLevel(equipLoc)
    local slots = EQUIP_LOC_TO_SLOTS[equipLoc]
    if not slots then
        return nil
    end
    local minIlvl = nil
    for _, invSlot in ipairs(slots) do
        local equippedLink = GetInventoryItemLink and GetInventoryItemLink("player", invSlot)
        if equippedLink then
            local ilvl = Compat.GetDetailedItemLevelInfo(equippedLink)
            if not ilvl then
                local _, _, _, baseIlvl = Compat.GetItemInfo(equippedLink)
                ilvl = baseIlvl
            end
            if ilvl and (not minIlvl or ilvl < minIlvl) then
                minIlvl = ilvl
            end
        end
    end
    return minIlvl
end

local function isEquippableGear(equipLoc, classID)
    if not equipLoc or equipLoc == "" or IGNORED_EQUIP_LOCS[equipLoc] then
        return false
    end
    local armorClass = (Enum and Enum.ItemClass and Enum.ItemClass.Armor) or 4
    local weaponClass = (Enum and Enum.ItemClass and Enum.ItemClass.Weapon) or 2
    if classID == armorClass or classID == weaponClass then
        return true
    end
    return EQUIP_LOC_TO_SLOTS[equipLoc] ~= nil
end

local function isConsumable(classID)
    local consumableClass = (Enum and Enum.ItemClass and Enum.ItemClass.Consumable) or 0
    return classID == consumableClass
end

local function isCraftingReagentItem(classID, isCraftingReagentFlag)
    local tradegoodsClass = (Enum and Enum.ItemClass and Enum.ItemClass.Tradegoods) or 7
    local reagentClass = (Enum and Enum.ItemClass and Enum.ItemClass.Reagent) or 5
    return isCraftingReagentFlag == true or classID == tradegoodsClass or classID == reagentClass
end

local TRADEGOODS_SUBCLASS_LABELS = {
    [1]  = "Parts",
    [2]  = "Explosives",
    [3]  = "Devices",
    [4]  = "Jewelcrafting",
    [5]  = "Cloth",
    [6]  = "Leather",
    [7]  = "Metal & Stone",
    [8]  = "Cooking",
    [9]  = "Herb",
    [10] = "Elemental",
    [12] = "Enchanting",
    [16] = "Inscription",
}

local function getReagentCategory(classID, subClassID, itemSubType, itemName)
    local tradegoodsClass = (Enum and Enum.ItemClass and Enum.ItemClass.Tradegoods) or 7
    if classID == tradegoodsClass and subClassID and TRADEGOODS_SUBCLASS_LABELS[subClassID] then
        return TRADEGOODS_SUBCLASS_LABELS[subClassID]
    end
    if itemSubType and itemSubType ~= "" then
        local lower = string.lower(itemSubType)
        if lower ~= "trade goods" and lower ~= "other" and lower ~= "miscellaneous" then
            return itemSubType
        end
    end
    -- Keyword fallback for items whose WoW subtype is generic ("Trade Goods" / "Other")
    if itemName and itemName ~= "" then
        local ln = string.lower(itemName)
        if ln:find("ore") or ln:find("bar") or ln:find("stone") or ln:find("gem") or ln:find("diamond") or ln:find("ruby") or ln:find("sapphire") or ln:find("emerald") then
            return "Metal & Stone"
        elseif ln:find("herb") or ln:find("leaf") or ln:find("lotus") or ln:find("bloom") or ln:find("root") or ln:find("weed") or ln:find("moss") or ln:find("thorn") or ln:find("sage") or ln:find("kelp") or ln:find("blossom") or ln:find("thistle") then
            return "Herb"
        elseif ln:find("leather") or ln:find("hide") or ln:find("scale") or ln:find("pelt") then
            return "Leather"
        elseif ln:find("cloth") or ln:find("silk") or ln:find("wool") or ln:find("linen") or ln:find("weave") or ln:find("bolt") then
            return "Cloth"
        elseif ln:find("dust") or ln:find("essence") or ln:find("shard") or ln:find("crystal") then
            return "Enchanting"
        elseif ln:find("meat") or ln:find("flesh") or ln:find("egg") or ln:find("clam") or ln:find("spice") or ln:find("haunch") or ln:find("flank") then
            return "Cooking"
        elseif ln:find("elemental") or ln:find("mote") or ln:find("primal") or ln:find("heart of") or ln:find("core of") or ln:find("globe of water") then
            return "Elemental"
        end
    end
    local reagentClass = (Enum and Enum.ItemClass and Enum.ItemClass.Reagent) or 5
    if classID == reagentClass then
        return "Reagent"
    end
    return (itemSubType and itemSubType ~= "") and itemSubType or "Other"
end

local function sortEntryList(list, sortMode)
    sortMode = sortMode or "value"
    table.sort(list, function(a, b)
        if sortMode == "name" then
            if a.name ~= b.name then
                return a.name < b.name
            end
            return (a.totalPrice or 0) > (b.totalPrice or 0)
        elseif sortMode == "type" then
            local catA = string.lower(a.category or a.itemSubType or a.itemType or "zzz")
            local catB = string.lower(b.category or b.itemSubType or b.itemType or "zzz")
            if catA ~= catB then
                return catA < catB
            end
            if a.name ~= b.name then
                return a.name < b.name
            end
            return (a.totalPrice or 0) > (b.totalPrice or 0)
        else
            -- Default: "value" (highest vendor value first)
            if (a.totalPrice or 0) ~= (b.totalPrice or 0) then
                return (a.totalPrice or 0) > (b.totalPrice or 0)
            end
            return a.name < b.name
        end
    end)
end

local RECIPE_NAME_PREFIXES = {
    "^recipe:",
    "^pattern:",
    "^plans:",
    "^schematic:",
    "^formula:",
    "^design:",
    "^technique:",
    "^manual:",
}

local function isRecipe(classID, itemType, itemName)
    local recipeClass = (Enum and Enum.ItemClass and Enum.ItemClass.Recipe) or 9
    if classID == recipeClass then
        return true
    end
    if itemType and string.lower(itemType) == "recipe" then
        return true
    end
    if itemName then
        local lowerName = string.lower(itemName)
        for _, prefix in ipairs(RECIPE_NAME_PREFIXES) do
            if lowerName:find(prefix) then
                return true
            end
        end
    end
    return false
end

local function analyzeRecipeRedLines(redLines, itemSubType, subClassID)
    local alreadyKnown = false
    local wrongClass = false
    local reqProf = nil
    local reqProfHasNoSkillNum = false

    for _, line in ipairs(redLines or {}) do
        local lower = string.lower(line)
        if lower:find("already known", 1, true) then
            alreadyKnown = true
        elseif lower:find("^classes:") or lower:find("^races:") then
            wrongClass = true
        else
            -- Match "Requires <Profession> (225)" or "Requires <Profession>"
            local profWithNum = line:match("^Requires%s+([%a%s%-']+)%s*%(")
            local profOnly = (not profWithNum) and line:match("^Requires%s+([%a%s%-']+)$")
            local prof = profWithNum or profOnly
            if prof then
                prof = prof:match("^%s*(.-)%s*$")
                local pLower = string.lower(prof)
                -- Ignore level and reputation requirements ("Requires Level 45", "Requires Honored...")
                if prof ~= ""
                    and pLower ~= "level"
                    and not pLower:find("^level%s")
                    and not pLower:find("reputation")
                    and not pLower:find("honored")
                    and not pLower:find("revered")
                    and not pLower:find("exalted")
                    and not pLower:find("friendly") then
                    reqProf = prof
                    if profOnly then
                        reqProfHasNoSkillNum = true
                    end
                end
            end
        end
    end

    -- Fallback to itemSubType when subClassID ~= 0 (0 = generic Book)
    if not reqProf and subClassID and subClassID ~= 0 and itemSubType and itemSubType ~= "" then
        reqProf = itemSubType
    end

    return alreadyKnown, wrongClass, reqProf, reqProfHasNoSkillNum
end

function Scanner.ScanBags()
    local db = ns.GetDB()
    local byBagSlot, byItemID = Scanner.BuildEquipmentSetIndex()
    local specProfile = Evaluator and Evaluator.GetPlayerSpecProfile() or nil
    local setSlotIndex = Evaluator and Evaluator.BuildEquipmentSetSlotIndex() or nil
    local playerProfs, playerProfCount = Compat.GetPlayerProfessions()
    local playerLevel = UnitLevel and UnitLevel("player") or 60

    local results = {
        sellEquipment = {},
        unneededItems = {},
        craftingReagents = {},
        miscItems = {},
        setEquipment = {},
        boeItems = {},
        specProfile = specProfile,
        keptCount = 0,
        totalSellEquipmentCopper = 0,
        totalUnneededCopper = 0,
        totalReagentsCopper = 0,
        totalMiscCopper = 0,
        totalBoECopper = 0,
        grandTotalCopper = 0,
        uncachedCount = 0,
    }

    local bags = Compat.GetPlayerBagIndices()

    for _, bagID in ipairs(bags) do
        local numSlots = Compat.GetContainerNumSlots(bagID)
        for slot = 1, numSlots do
            local info = Compat.GetContainerItemInfo(bagID, slot)
            if info and info.itemID then
                local itemID = info.itemID
                local itemLink = info.hyperlink
                local stackCount = info.stackCount or 1
                local key = bagID .. ":" .. slot

                local itemName, _, itemQuality, itemLevel, itemMinLevel, itemType, itemSubType,
                    _, equipLoc, iconTexture, sellPrice, classID, subClassID, bindType, _, _, isCraftingReagentFlag =
                    Compat.GetItemInfo(itemLink or itemID)

                if not itemName then
                    -- Item info not yet cached by client; request load and note uncached
                    results.uncachedCount = results.uncachedCount + 1
                    if C_Item and C_Item.RequestLoadItemDataByID then
                        C_Item.RequestLoadItemDataByID(itemID)
                    end
                else
                    local quality = info.quality ~= nil and info.quality or (itemQuality or 1)
                    local detailedIlvl = Compat.GetDetailedItemLevelInfo(itemLink or itemID) or itemLevel or 0
                    local unitPrice = (info.hasNoValue and 0) or (sellPrice or 0)
                    local totalPrice = unitPrice * stackCount
                    local isBound = Compat.IsBound(bagID, slot, info)
                    local isQuestItem, questID, isActiveQuest = Compat.GetContainerItemQuestInfo(bagID, slot)
                    local equippable = isEquippableGear(equipLoc, classID)
                    local setNames = byBagSlot[key] or (equippable and byItemID[itemID] or nil)

                    local isBoE = (bindType == 2) and (not isBound) -- LE_ITEM_BIND_ON_EQUIP == 2
                    local isUnusable, unusableReason, redLines = Compat.GetBagItemUnusableReason(bagID, slot, itemMinLevel, playerLevel)

                    local entry = {
                        bag = bagID,
                        slot = slot,
                        slotKey = key,
                        itemID = itemID,
                        name = itemName,
                        link = itemLink or itemName,
                        icon = info.iconFileID or iconTexture,
                        quality = quality,
                        ilvl = detailedIlvl,
                        minLevel = itemMinLevel or 0,
                        stackCount = stackCount,
                        unitPrice = unitPrice,
                        totalPrice = totalPrice,
                        equipLoc = equipLoc,
                        itemType = itemType,
                        itemSubType = itemSubType,
                        category = (itemSubType and itemSubType ~= "") and itemSubType or (itemType or "Other"),
                        isBound = isBound,
                        isBoE = isBoE,
                        isUnusable = isUnusable or false,
                        unusableReason = unusableReason,
                        isLocked = info.isLocked or false,
                        isEquippable = equippable,
                        setNames = setNames,
                        reason = "",
                    }

                    -- 1. Equipment Manager Set items are ALWAYS protected and listed separately
                    if equippable and setNames and #setNames > 0 then
                        entry.reason = "Set: " .. table.concat(setNames, ", ")
                        if Evaluator and Evaluator.ScoreItem and specProfile and specProfile.specKey then
                            local sc, _, _, _, r = Evaluator.ScoreItem(
                                entry.link, specProfile.weights, detailedIlvl, bagID, slot, nil, specProfile.specKey, equipLoc
                            )
                            if r and r.rank then
                                entry.eval = {
                                    itemRank = r.rank,
                                    slotTotal = r.slotTotal,
                                    tooltipLines = {
                                        string.format("|cff00ccffForeverBagSweep (%s)|r", specProfile.label),
                                        string.format("|cffffd100Forever DB Rank: [#%d%s] (Score %.1f)|r",
                                            r.rank, r.slotTotal and (" / " .. r.slotTotal) or "", r.score or sc or 0),
                                    },
                                }
                            elseif sc and sc > 0 then
                                entry.eval = {
                                    itemScore = sc,
                                    tooltipLines = {
                                        string.format("|cff00ccffForeverBagSweep (%s)|r", specProfile.label),
                                        string.format("|cffffd100Forever DB Rank: [Random Suffix] (Live Score %.1f)|r", sc),
                                    },
                                }
                            end
                        end
                        table.insert(results.setEquipment, entry)

                    -- 2. Always-protected or user Keep-listed items
                    elseif ALWAYS_PROTECTED_ITEM_IDS[itemID] or db.keepItems[itemID] then
                        results.keptCount = results.keptCount + 1

                    -- 3. Active or flagged quest items are protected
                    elseif isQuestItem or questID or isActiveQuest then
                        -- Skip quest items so players never lose quest progress

                    -- 4. User custom Junk list (non-set items manually marked as unneeded)
                    elseif db.junkItems[itemID] then
                        entry.reason = unitPrice > 0 and "Marked as Junk" or "Marked as Junk (No vendor value)"
                        table.insert(results.unneededItems, entry)
                        results.totalUnneededCopper = results.totalUnneededCopper + totalPrice

                    -- 5. Non-set Equippable Gear & Unbound BoE items
                    elseif equippable or isBoE then
                        local eval = nil
                        if equippable and Evaluator and specProfile then
                            eval = Evaluator.EvaluateEquipment(entry, EQUIP_LOC_TO_SLOTS[equipLoc], specProfile, setSlotIndex)
                            entry.eval = eval
                        end

                        -- Track all unbound BoE items for the Mail BoE tab
                        if isBoE then
                            local boeEntry = {}
                            for k, v in pairs(entry) do
                                boeEntry[k] = v
                            end
                            local subtypeLabel = itemSubType or itemType or "Item"
                            if eval and eval.shortReason then
                                boeEntry.reason = eval.shortReason
                            else
                                boeEntry.reason = "BoE " .. subtypeLabel .. " (Unbound — ready to mail)"
                            end
                            table.insert(results.boeItems, boeEntry)
                            results.totalBoECopper = results.totalBoECopper + totalPrice
                        end

                        if equippable then
                            local qualityAllowed = (quality <= (db.maxSellQuality or 3))
                            local boeAllowed = (not isBoE) or db.includeBoE or (quality == 0)

                            if qualityAllowed and boeAllowed then
                                local equippedIlvl = getEquippedSlotItemLevel(equipLoc)
                                if eval and eval.shortReason then
                                    entry.reason = eval.shortReason
                                elseif quality == 0 then
                                    entry.reason = "Poor quality equipment"
                                elseif equippedIlvl and detailedIlvl > 0 and detailedIlvl < equippedIlvl then
                                    entry.reason = string.format("Not in set (ilvl %d < %d equipped)", detailedIlvl, equippedIlvl)
                                elseif isBoE then
                                    entry.reason = "BoE gear (not in any set)"
                                else
                                    entry.reason = "Not in any Equipment Set"
                                end

                                if unitPrice > 0 then
                                    table.insert(results.sellEquipment, entry)
                                    results.totalSellEquipmentCopper = results.totalSellEquipmentCopper + totalPrice
                                else
                                    entry.reason = entry.reason .. " - No vendor value"
                                    table.insert(results.unneededItems, entry)
                                end
                            end
                        end

                    -- 6. Recipes, Patterns, Plans, Schematics, Formulas, Manuals
                    elseif isRecipe(classID, itemType, itemName) then
                        local isBoP = (bindType == 1) or isBound
                        local alreadyKnown, wrongClass, reqProf, reqProfHasNoSkillNum =
                            analyzeRecipeRedLines(redLines, itemSubType, subClassID)
                        local missingProf = false
                        if reqProf then
                            if playerProfCount > 0 then
                                missingProf = not playerProfs[string.lower(reqProf)]
                            elseif reqProfHasNoSkillNum then
                                -- e.g. red "Requires Goblin Engineering" with no skill number means spec/prof is missing
                                missingProf = true
                            end
                        end

                        if alreadyKnown or wrongClass or missingProf then
                            local bindTag = isBoP and "BoP" or "Tradeable"
                            if alreadyKnown then
                                entry.isUnusable = true
                                entry.unusableReason = "Already known"
                                entry.reason = bindTag .. " recipe — already known"
                            elseif wrongClass then
                                entry.isUnusable = true
                                entry.reason = bindTag .. " manual — wrong class/race"
                            else
                                entry.isUnusable = true
                                entry.unusableReason = entry.unusableReason or ("Requires " .. reqProf)
                                entry.reason = string.format("%s recipe — missing %s", bindTag, reqProf)
                            end

                            -- Unbound/tradeable recipes are also listed in Mail BoE so you can mail them to an alt
                            if not isBoP then
                                local mailCopy = {}
                                for k, v in pairs(entry) do
                                    mailCopy[k] = v
                                end
                                mailCopy.reason = entry.reason .. " (can mail)"
                                table.insert(results.boeItems, mailCopy)
                                results.totalBoECopper = results.totalBoECopper + totalPrice
                            end

                            if unitPrice <= 0 then
                                entry.reason = entry.reason .. " (No vendor value)"
                            end
                            table.insert(results.unneededItems, entry)
                            results.totalUnneededCopper = results.totalUnneededCopper + totalPrice
                        end

                    -- 7. Poor-quality (Grey) non-equipment junk items
                    elseif quality == 0 then
                        if unitPrice > 0 then
                            entry.reason = "Grey junk"
                        else
                            entry.reason = "Grey trash (No vendor value - safe to delete)"
                        end
                        table.insert(results.unneededItems, entry)
                        results.totalUnneededCopper = results.totalUnneededCopper + totalPrice

                    -- 8. Crafting Reagents & Trade Goods (separate tab so you can selectively sell mats)
                    elseif isCraftingReagentItem(classID, isCraftingReagentFlag) then
                        local subLabel = getReagentCategory(classID, subClassID, itemSubType, itemName)
                        entry.category = subLabel
                        if unitPrice > 0 then
                            entry.reason = "[" .. subLabel .. "] Crafting Reagent"
                        else
                            entry.reason = "[" .. subLabel .. "] Crafting Reagent (No vendor value)"
                        end
                        table.insert(results.craftingReagents, entry)
                        results.totalReagentsCopper = results.totalReagentsCopper + totalPrice

                    -- 9. Optional: Outdated low-level consumables
                    elseif db.includeOldConsumables and isConsumable(classID) and itemMinLevel and itemMinLevel > 0 and (playerLevel - itemMinLevel) >= 15 then
                        entry.reason = string.format("Outdated consumable (req lvl %d)", itemMinLevel)
                        table.insert(results.unneededItems, entry)
                        results.totalUnneededCopper = results.totalUnneededCopper + totalPrice

                    -- 10. Misc & Consumables (bandages, food, drink, potions, scrolls, ammo, bags, misc)
                    else
                        local catLabel = (itemSubType and itemSubType ~= "" and itemSubType ~= itemType)
                            and itemSubType
                            or (itemType or "Misc")
                        entry.category = catLabel
                        if unitPrice > 0 then
                            entry.reason = "[" .. catLabel .. "]"
                        else
                            entry.reason = "[" .. catLabel .. "] (No vendor value)"
                        end
                        table.insert(results.miscItems, entry)
                        results.totalMiscCopper = results.totalMiscCopper + totalPrice
                    end
                end
            end
        end
    end

    results.grandTotalCopper = results.totalSellEquipmentCopper + results.totalUnneededCopper

    -- Sort lists using user's selected sort mode ("value" | "name" | "type")
    local sortMode = db.sortMode or "value"
    sortEntryList(results.sellEquipment, sortMode)
    sortEntryList(results.unneededItems, sortMode)
    sortEntryList(results.craftingReagents, sortMode)
    sortEntryList(results.miscItems, sortMode)

    table.sort(results.setEquipment, function(a, b)
        if a.reason ~= b.reason then
            return a.reason < b.reason
        end
        return a.name < b.name
    end)

    table.sort(results.boeItems, function(a, b)
        if a.quality ~= b.quality then
            return a.quality > b.quality
        end
        if a.ilvl ~= b.ilvl then
            return a.ilvl > b.ilvl
        end
        return a.name < b.name
    end)

    ns.lastScan = results
    return results
end

-- Scan an arbitrary list of container indices (player bags or bank containers)
-- for the Bank Transfer tab (Bags -> Bank and Bank -> Bags).
function Scanner.ScanContainers(bagIndices)
    local db = ns.GetDB()
    local byBagSlot, byItemID = Scanner.BuildEquipmentSetIndex()
    local items = {}
    local totalCopper = 0
    local uncachedCount = 0

    for _, bagID in ipairs(bagIndices or {}) do
        local numSlots = Compat.GetContainerNumSlots(bagID)
        for slot = 1, numSlots do
            local info = Compat.GetContainerItemInfo(bagID, slot)
            if info and info.itemID then
                local itemID = info.itemID
                local itemLink = info.hyperlink
                local stackCount = info.stackCount or 1
                local key = bagID .. ":" .. slot

                local itemName, _, itemQuality, itemLevel, itemMinLevel, itemType, itemSubType,
                    _, equipLoc, iconTexture, sellPrice, classID, subClassID, _, _, _, isCraftingReagentFlag =
                    Compat.GetItemInfo(itemLink or itemID)

                if not itemName then
                    uncachedCount = uncachedCount + 1
                    if C_Item and C_Item.RequestLoadItemDataByID then
                        C_Item.RequestLoadItemDataByID(itemID)
                    end
                else
                    local quality = info.quality ~= nil and info.quality or (itemQuality or 1)
                    local detailedIlvl = Compat.GetDetailedItemLevelInfo(itemLink or itemID) or itemLevel or 0
                    local unitPrice = (info.hasNoValue and 0) or (sellPrice or 0)
                    local totalPrice = unitPrice * stackCount
                    local isBound = Compat.IsBound(bagID, slot, info)
                    local equippable = isEquippableGear(equipLoc, classID)
                    local setNames = byBagSlot[key] or (equippable and byItemID[itemID] or nil)

                    local category
                    if isCraftingReagentItem(classID, isCraftingReagentFlag) then
                        category = getReagentCategory(classID, subClassID, itemSubType, itemName)
                    else
                        category = (itemSubType and itemSubType ~= "") and itemSubType or (itemType or "Other")
                    end

                    local reason = "[" .. category .. "]"
                    if setNames and #setNames > 0 then
                        reason = reason .. "  |cff4ce666Set: " .. table.concat(setNames, ", ") .. "|r"
                    end

                    table.insert(items, {
                        bag = bagID,
                        slot = slot,
                        slotKey = key,
                        itemID = itemID,
                        name = itemName,
                        link = itemLink or itemName,
                        icon = info.iconFileID or iconTexture,
                        quality = quality,
                        ilvl = detailedIlvl,
                        minLevel = itemMinLevel or 0,
                        stackCount = stackCount,
                        unitPrice = unitPrice,
                        totalPrice = totalPrice,
                        equipLoc = equipLoc,
                        itemType = itemType,
                        itemSubType = itemSubType,
                        category = category,
                        isBound = isBound,
                        isLocked = info.isLocked or false,
                        isEquippable = equippable,
                        setNames = setNames,
                        reason = reason,
                    })
                    totalCopper = totalCopper + totalPrice
                end
            end
        end
    end

    sortEntryList(items, db.sortMode or "value")
    return items, totalCopper, uncachedCount
end
