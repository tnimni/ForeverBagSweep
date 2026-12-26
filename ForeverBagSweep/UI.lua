local ADDON_NAME, ns = ...

local Compat = ns.Compat
local Scanner = ns.Scanner
local UI = {}
ns.UI = UI

local FRAME_WIDTH = 840
local FRAME_HEIGHT = 560
local SIDEBAR_WIDTH = 176
local ROW_HEIGHT = 46

local activeTab = "sellEquipment" -- "sellEquipment" | "unneededItems" | "craftingReagents" | "boeItems" | "bankTransfer" | "suggestSet" | "setEquipment" | "settings"
local mainFrame = nil
local rowPool = {}
local sellingInProgress = false
local mailingInProgress = false
local bankingInProgress = false
local equippingInProgress = false
local bankMode = "toBank" -- "toBank" (Bags -> Bank) | "toBags" (Bank -> Bags)
local selectedBoE = {} -- [slotKey] = itemID
local selectedForSale = {
    sellEquipment = {},
    unneededItems = {},
    craftingReagents = {},
    miscItems = {},
    setEquipment = {},
    suggestSet = {},
}
local selectedBank = {
    toBank = {},
    toBags = {},
}
local pendingMailQueue = nil
local pendingMailRecipient = nil
local pendingMailLabel = "BoE"
local pendingMailSentTotal = 0
local syncingRecipientText = false
local armedMultiDeleteTab = nil

local NAV_GROUPS = {
    {
        header = "SELL & CLEANUP",
        items = {
            {
                key = "sellEquipment",
                label = "Sell Gear",
                color = { 1.0, 0.82, 0.0 },
                title = "Sell Equipment",
                subtitle = "Gear not in any Equipment Set. Green upgrades are automatically skipped by Sell All.",
            },
            {
                key = "unneededItems",
                label = "Unneeded",
                color = { 0.78, 0.78, 0.82 },
                title = "Unneeded Items",
                subtitle = "Grey junk, unsellable trash, unusable recipes/patterns, and custom junk items.",
            },
            {
                key = "craftingReagents",
                label = "Reagents",
                color = { 0.95, 0.65, 0.2 },
                title = "Crafting Reagents",
                subtitle = "Select herbs, ore, cloth, leather, or mats to sell at a vendor or mail to an alt.",
            },
            {
                key = "miscItems",
                label = "Misc",
                color = { 0.85, 0.55, 0.72 },
                title = "Misc & Consumables",
                subtitle = "Bandages, food, drink, potions, scrolls, ammo, and miscellaneous bag items to sell or keep.",
            },
        },
    },
    {
        header = "MAIL & BANK",
        items = {
            {
                key = "boeItems",
                label = "Mail BoE",
                color = { 0.68, 0.52, 1.0 },
                title = "Mail Unbound BoE Items",
                subtitle = "Unbound Bind-on-Equip gear and tradeable recipes ready to attach or mail in batches of 12.",
            },
            {
                key = "bankTransfer",
                label = "Bank Transfer",
                color = { 0.35, 0.78, 1.0 },
                title = "Bank Transfer",
                subtitle = "Move items between your Bags and Bank when talking to a banker.",
            },
        },
    },
    {
        header = "GEAR & SETS",
        items = {
            {
                key = "suggestSet",
                label = "Suggest Set",
                color = { 0.2, 0.88, 0.95 },
                title = "Suggested Set for Selected Spec",
                subtitle = "Best combination of your equipped gear and bag items (including Equip effects) for your spec.",
            },
            {
                key = "setEquipment",
                label = "Gear Sets",
                color = { 0.3, 0.9, 0.45 },
                title = "Protected Equipment Sets",
                subtitle = "Bag items saved in Blizzard's Equipment Manager — always protected from selling.",
            },
        },
    },
}

local NAV_META = {
    settings = {
        key = "settings",
        label = "Settings",
        color = { 0.65, 0.75, 0.85 },
        title = "ForeverBagSweep Settings",
        subtitle = "Customize automatic opening, item filters, Character View options, and gear quality caps.",
    },
}
for _, group in ipairs(NAV_GROUPS) do
    for _, item in ipairs(group.items) do
        NAV_META[item.key] = item
    end
end

local function createPanelBackdrop(frame, r, g, b, a, edgeSize)
    if BackdropTemplateMixin and not frame.SetBackdrop then
        Mixin(frame, BackdropTemplateMixin)
    end
    if frame.SetBackdrop then
        frame:SetBackdrop({
            bgFile = "Interface\\Buttons\\WHITE8X8",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true,
            tileSize = 16,
            edgeSize = edgeSize or 12,
            insets = { left = 3, right = 3, top = 3, bottom = 3 },
        })
        frame:SetBackdropColor(r or 0.06, g or 0.07, b or 0.10, a or 0.96)
        frame:SetBackdropBorderColor(0.28, 0.32, 0.40, 0.9)
    end
end

-- Confirmation dialog for permanently destroying a single non-grey item
if StaticPopupDialogs then
    StaticPopupDialogs["FOREVERBAGSWEEP_CONFIRM_DESTROY"] = {
        text = "Permanently destroy %s?\n\nThis item cannot be recovered.",
        button1 = "Destroy",
        button2 = "Cancel",
        OnAccept = function(_, data)
            if not data then
                return
            end
            local ok, err = Compat.DestroyBagItem(data.bag, data.slot, data.itemID)
            if ok then
                ns.Print("Destroyed " .. (data.link or data.name or "item") .. ".")
            elseif err == "combat" then
                ns.Print("Cannot destroy items while in combat.")
            end
            if C_Timer and C_Timer.After then
                C_Timer.After(0.2, UI.Refresh)
            else
                UI.Refresh()
            end
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }

    StaticPopupDialogs["FOREVERBAGSWEEP_CONFIRM_MULTI_DESTROY"] = {
        text = "Permanently destroy %d selected item(s)?\n\nIncludes non-grey items (e.g. %s).\nClick Destroy to delete the first item, then click 'Delete Next' for each remaining item.",
        button1 = "Destroy",
        button2 = "Cancel",
        OnAccept = function(_, data)
            if not data or not data.tabKey then
                return
            end
            armedMultiDeleteTab = data.tabKey
            UI.DeleteNextSelected(true)
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
end

local function requestDestroyEntry(entry)
    if InCombatLockdown and InCombatLockdown() then
        ns.Print("Cannot destroy items while in combat.")
        return
    end
    if entry.setNames and #entry.setNames > 0 then
        ns.Print("Equipment Manager set items are protected and cannot be destroyed here.")
        return
    end
    local label = entry.link or entry.name or "this item"
    if entry.stackCount and entry.stackCount > 1 then
        label = label .. " x" .. entry.stackCount
    end
    -- Grey (Poor quality) items destroy immediately on click; higher quality asks confirmation
    if (entry.quality or 1) == 0 then
        local ok = Compat.DestroyBagItem(entry.bag, entry.slot, entry.itemID)
        if ok then
            ns.Print("Destroyed " .. label .. ".")
        end
        if C_Timer and C_Timer.After then
            C_Timer.After(0.2, UI.Refresh)
        else
            UI.Refresh()
        end
    elseif StaticPopup_Show then
        local dialog = StaticPopup_Show("FOREVERBAGSWEEP_CONFIRM_DESTROY", label)
        if dialog then
            dialog.data = {
                bag = entry.bag,
                slot = entry.slot,
                itemID = entry.itemID,
                link = entry.link,
                name = entry.name,
            }
        end
    end
end

-- Selection helpers
local function isSelectableForTab(tabKey, entry)
    if tabKey == "sellEquipment" or tabKey == "unneededItems" or tabKey == "craftingReagents"
        or tabKey == "miscItems" or tabKey == "setEquipment" then
        return true
    end
    if tabKey == "suggestSet" then
        return entry and entry.bag ~= nil and entry.slot ~= nil
    end
    return entry.totalPrice > 0
end

local function pruneSelectedForSale(tabKey, list)
    local sel = selectedForSale[tabKey]
    if not sel then
        return
    end
    local valid = {}
    for _, entry in ipairs(list or {}) do
        if isSelectableForTab(tabKey, entry) and sel[entry.slotKey] == entry.itemID then
            valid[entry.slotKey] = entry.itemID
        end
    end
    selectedForSale[tabKey] = valid
end

local function getSelectedForSaleEntries(tabKey, list)
    local sel = selectedForSale[tabKey] or {}
    local selected = {}
    local totalCopper = 0
    for _, entry in ipairs(list or {}) do
        if isSelectableForTab(tabKey, entry) and sel[entry.slotKey] == entry.itemID then
            table.insert(selected, entry)
            totalCopper = totalCopper + (entry.totalPrice or 0)
        end
    end
    return selected, totalCopper
end

local function pruneSelectedBoE(boeList)
    local valid = {}
    for _, entry in ipairs(boeList or {}) do
        if selectedBoE[entry.slotKey] == entry.itemID then
            valid[entry.slotKey] = entry.itemID
        end
    end
    selectedBoE = valid
end

local function getSelectedBoEEntries(boeList)
    local selected = {}
    local totalCopper = 0
    for _, entry in ipairs(boeList or {}) do
        if selectedBoE[entry.slotKey] == entry.itemID then
            table.insert(selected, entry)
            totalCopper = totalCopper + (entry.totalPrice or 0)
        end
    end
    return selected, totalCopper
end

local function pruneSelectedBank(mode, list)
    local sel = selectedBank[mode]
    if not sel then
        return
    end
    local valid = {}
    for _, entry in ipairs(list or {}) do
        if sel[entry.slotKey] == entry.itemID then
            valid[entry.slotKey] = entry.itemID
        end
    end
    selectedBank[mode] = valid
end

local function getSelectedBankEntries(mode, list)
    local sel = selectedBank[mode] or {}
    local selected = {}
    for _, entry in ipairs(list or {}) do
        if sel[entry.slotKey] == entry.itemID then
            table.insert(selected, entry)
        end
    end
    return selected
end

-- Vendor selling queue
local function sellQueue(queue, index, soldCount, totalCopper)
    if not ns.isAtMerchant or index > #queue then
        sellingInProgress = false
        if soldCount > 0 then
            ns.Print(string.format("Sold %d item(s) for %s.", soldCount, Compat.FormatMoney(totalCopper)))
        end
        UI.Refresh()
        return
    end

    local entry = queue[index]
    local info = Compat.GetContainerItemInfo(entry.bag, entry.slot)
    if info and info.itemID == entry.itemID and not info.isLocked then
        Compat.UseContainerItem(entry.bag, entry.slot)
        soldCount = soldCount + 1
        totalCopper = totalCopper + (entry.totalPrice or 0)
    end

    if C_Timer and C_Timer.After then
        C_Timer.After(0.15, function()
            sellQueue(queue, index + 1, soldCount, totalCopper)
        end)
    else
        sellQueue(queue, index + 1, soldCount, totalCopper)
    end
end

function UI.SellActiveTab()
    if sellingInProgress then
        return
    end
    if not ns.isAtMerchant then
        ns.Print("Open a vendor window first to sell items.")
        return
    end
    if activeTab ~= "sellEquipment" and activeTab ~= "unneededItems" and activeTab ~= "craftingReagents" and activeTab ~= "miscItems" then
        return
    end

    local results = Scanner.ScanBags()
    local list = results[activeTab] or {}
    pruneSelectedForSale(activeTab, list)
    local selected = getSelectedForSaleEntries(activeTab, list)

    local queue = {}
    local skippedUpgrades = 0

    if #selected > 0 then
        for _, entry in ipairs(selected) do
            if entry.totalPrice > 0 and not entry.isLocked and not entry.setNames then
                table.insert(queue, entry)
                selectedForSale[activeTab][entry.slotKey] = nil
            end
        end
    else
        for _, entry in ipairs(list) do
            if entry.totalPrice > 0 and not entry.isLocked and not entry.setNames then
                if entry.eval and entry.eval.status == "upgrade" then
                    skippedUpgrades = skippedUpgrades + 1
                else
                    table.insert(queue, entry)
                end
            end
        end
    end

    if skippedUpgrades > 0 then
        ns.Print(string.format("Skipped %d upgrade item(s) for safety (check its box or click Sell on the row to override).", skippedUpgrades))
    end

    if #queue == 0 then
        ns.Print("No vendorable items to sell in this view.")
        return
    end

    sellingInProgress = true
    if mainFrame and mainFrame.primaryBtn then
        mainFrame.primaryBtn:Disable()
    end
    sellQueue(queue, 1, 0, 0)
end

-- Multi-delete: destroys 1 selected item per hardware click (Blizzard protects DeleteCursorItem to 1/click)
function UI.DeleteNextSelected(skipConfirm)
    if InCombatLockdown and InCombatLockdown() then
        ns.Print("Cannot destroy items while in combat.")
        return
    end
    if activeTab ~= "sellEquipment" and activeTab ~= "unneededItems" and activeTab ~= "craftingReagents" and activeTab ~= "miscItems" then
        return
    end

    local results = Scanner.ScanBags()
    local list = results[activeTab] or {}
    pruneSelectedForSale(activeTab, list)
    local selected = getSelectedForSaleEntries(activeTab, list)

    local targets = {}
    local firstNonGrey = nil
    for _, entry in ipairs(selected) do
        if not entry.isLocked and not (entry.setNames and #entry.setNames > 0) then
            table.insert(targets, entry)
            if not firstNonGrey and (entry.quality or 1) > 0 then
                firstNonGrey = entry
            end
        end
    end

    if #targets == 0 then
        armedMultiDeleteTab = nil
        ns.Print("No selected items available to delete.")
        UI.Refresh()
        return
    end

    -- Confirm once per batch if any selected item is Common+ (quality > 0)
    if (not skipConfirm) and firstNonGrey and armedMultiDeleteTab ~= activeTab then
        if StaticPopup_Show then
            local sampleName = firstNonGrey.link or firstNonGrey.name or "item"
            local dialog = StaticPopup_Show("FOREVERBAGSWEEP_CONFIRM_MULTI_DESTROY", #targets, sampleName)
            if dialog then
                dialog.data = { tabKey = activeTab }
            end
        end
        return
    end

    -- Destroy the first target directly inside this hardware click
    local target = targets[1]
    local ok, err = Compat.DestroyBagItem(target.bag, target.slot, target.itemID)
    if ok then
        selectedForSale[activeTab][target.slotKey] = nil
        local label = target.link or target.name or "item"
        if target.stackCount and target.stackCount > 1 then
            label = label .. " x" .. target.stackCount
        end
        local remaining = #targets - 1
        if remaining > 0 then
            armedMultiDeleteTab = activeTab
            ns.Print(string.format("Destroyed %s (%d selected remaining — click Delete Next).", label, remaining))
        else
            armedMultiDeleteTab = nil
            ns.Print("Destroyed " .. label .. " (all selected items deleted).")
        end
    elseif err == "combat" then
        ns.Print("Cannot destroy items while in combat.")
    end

    if C_Timer and C_Timer.After then
        C_Timer.After(0.2, UI.Refresh)
    else
        UI.Refresh()
    end
end

-- Mailing helpers (BoE & Reagents)
local function ensureSendMailTabOpen()
    if MailFrameTab_OnClick then
        MailFrameTab_OnClick(nil, 2)
    end
end

local function attachEntriesToMail(entries, maxToAttach)
    local maxSlots = Compat.GetMaxMailAttachments()
    local limit = math.min(maxToAttach or maxSlots, maxSlots)
    local attached = {}

    Compat.ClearCursor()

    local entryIndex = 1
    for mailSlot = 1, maxSlots do
        if #attached >= limit or entryIndex > #entries then
            break
        end
        if not Compat.GetSendMailItem(mailSlot) then
            while entryIndex <= #entries do
                local entry = entries[entryIndex]
                entryIndex = entryIndex + 1
                local info = Compat.GetContainerItemInfo(entry.bag, entry.slot)
                if info and info.itemID == entry.itemID and not info.isLocked then
                    Compat.PickupContainerItem(entry.bag, entry.slot)
                    if ClickSendMailItemButton then
                        ClickSendMailItemButton(mailSlot)
                    end
                    Compat.ClearCursor()
                    table.insert(attached, entry)
                    break
                end
            end
        end
    end

    return attached
end

local function sendNextMailBatch()
    if not ns.isAtMailbox or not pendingMailQueue or #pendingMailQueue == 0 then
        local total = pendingMailSentTotal
        local recipient = pendingMailRecipient
        local label = pendingMailLabel or "item"
        mailingInProgress = false
        pendingMailQueue = nil
        pendingMailRecipient = nil
        pendingMailSentTotal = 0
        if total > 0 and recipient then
            ns.Print(string.format("Mailed %d %s item(s) to %s.", total, label, recipient))
        end
        UI.Refresh()
        return
    end

    ensureSendMailTabOpen()

    local maxSlots = Compat.GetMaxMailAttachments()
    local batch = {}
    while #batch < maxSlots and #pendingMailQueue > 0 do
        table.insert(batch, table.remove(pendingMailQueue, 1))
    end

    local attached = attachEntriesToMail(batch, maxSlots)
    if #attached == 0 then
        mailingInProgress = false
        pendingMailQueue = nil
        pendingMailRecipient = nil
        pendingMailSentTotal = 0
        ns.Print("No free mail attachment slots or selected items could not be attached.")
        UI.Refresh()
        return
    end

    for _, entry in ipairs(attached) do
        if entry.slotKey then
            selectedBoE[entry.slotKey] = nil
            if selectedBank.toBank then
                selectedBank.toBank[entry.slotKey] = nil
            end
            for _, selMap in pairs(selectedForSale) do
                selMap[entry.slotKey] = nil
            end
        end
    end
    pendingMailSentTotal = pendingMailSentTotal + #attached

    if ns.RememberRecipient then
        ns.RememberRecipient(pendingMailRecipient)
    end

    local subjectPrefix = (pendingMailLabel == "reagent") and "Reagents" or "BoE Items"
    local subject = (#attached == 1) and (attached[1].name or subjectPrefix) or (subjectPrefix .. " (" .. #attached .. ")")
    if SendMail then
        SendMail(pendingMailRecipient, subject, "")
    else
        mailingInProgress = false
        pendingMailQueue = nil
        ns.Print("SendMail API unavailable.")
        UI.Refresh()
    end
end

function UI.OnMailSendResult(success)
    if not mailingInProgress then
        if UI.IsShown() then
            UI.Refresh()
        end
        return
    end

    if not success then
        mailingInProgress = false
        pendingMailQueue = nil
        pendingMailRecipient = nil
        pendingMailSentTotal = 0
        ns.Print("Mail sending stopped (mail failed or mailbox closed).")
        UI.Refresh()
        return
    end

    if pendingMailQueue and #pendingMailQueue > 0 and ns.isAtMailbox then
        if C_Timer and C_Timer.After then
            C_Timer.After(0.5, sendNextMailBatch)
        else
            sendNextMailBatch()
        end
    else
        sendNextMailBatch()
    end
end

function UI.CancelMailing()
    if mailingInProgress then
        mailingInProgress = false
        pendingMailQueue = nil
        pendingMailRecipient = nil
        pendingMailSentTotal = 0
    end
end

local function getSelectedMailEntries(results)
    local function filterMailable(raw)
        local mailable = {}
        local skippedBound = 0
        for _, entry in ipairs(raw or {}) do
            if entry.bag == nil or entry.slot == nil then
                -- Equipped items cannot be mailed directly
            elseif entry.isBound then
                skippedBound = skippedBound + 1
            else
                table.insert(mailable, entry)
            end
        end
        return mailable, skippedBound
    end

    if activeTab == "boeItems" then
        pruneSelectedBoE(results.boeItems)
        local raw = getSelectedBoEEntries(results.boeItems)
        return raw, "BoE", 0
    elseif activeTab == "bankTransfer" then
        if bankMode ~= "toBank" then
            return {}, "item", 0
        end
        local bagItems = Scanner.ScanContainers(Compat.GetPlayerBagIndices())
        pruneSelectedBank("toBank", bagItems)
        local raw = getSelectedBankEntries("toBank", bagItems)
        local mailable, skippedBound = filterMailable(raw)
        return mailable, "bag", skippedBound
    elseif activeTab == "suggestSet" then
        local suggested = ns.Evaluator and ns.Evaluator.BuildSuggestedSet(results.specProfile) or nil
        local rows = (suggested and suggested.rows) or {}
        pruneSelectedForSale("suggestSet", rows)
        local raw = getSelectedForSaleEntries("suggestSet", rows)
        local mailable, skippedBound = filterMailable(raw)
        return mailable, "gear", skippedBound
    else
        local tabList = results[activeTab] or {}
        pruneSelectedForSale(activeTab, tabList)
        local raw = getSelectedForSaleEntries(activeTab, tabList)
        local mailable, skippedBound = filterMailable(raw)
        local labels = {
            sellEquipment = "gear",
            unneededItems = "item",
            craftingReagents = "reagent",
            miscItems = "misc",
            setEquipment = "set",
        }
        return mailable, labels[activeTab] or "item", skippedBound
    end
end

function UI.AttachSelectedBoE()
    if mailingInProgress then
        return
    end
    if not ns.isAtMailbox then
        ns.Print("Open a mailbox first to attach items.")
        return
    end

    local results = Scanner.ScanBags()
    local selected, label, skippedBound = getSelectedMailEntries(results)

    if skippedBound > 0 then
        ns.Print(string.format("Skipped %d soulbound item(s) that cannot be mailed.", skippedBound))
    end
    if #selected == 0 then
        ns.Print("Select one or more unbound " .. label .. " items first.")
        return
    end

    ensureSendMailTabOpen()

    local recipient = (ns.GetDB().mailRecipient or ""):match("^%s*(.-)%s*$")
    if recipient ~= "" and SendMailNameEditBox and SendMailNameEditBox.SetText then
        SendMailNameEditBox:SetText(recipient)
    end

    local attached = attachEntriesToMail(selected, Compat.GetMaxMailAttachments())
    if #attached > 0 then
        ns.Print(string.format("Attached %d %s item(s) to outgoing mail.", #attached, label))
        if #selected > #attached then
            ns.Print(string.format("%d additional selected item(s) remain (max %d per mail).",
                #selected - #attached, Compat.GetMaxMailAttachments()))
        end
    else
        ns.Print("Could not attach items (mail attachment slots may be full).")
    end
    UI.Refresh()
end

function UI.SendSelectedBoE()
    if mailingInProgress then
        return
    end
    if not ns.isAtMailbox then
        ns.Print("Open a mailbox first to send items.")
        return
    end

    local db = ns.GetDB()
    local recipient = (db.mailRecipient or ""):match("^%s*(.-)%s*$")
    if recipient == "" then
        ns.Print("Enter a recipient character name in the 'To:' box first.")
        if mainFrame and mainFrame.recipientBox then
            mainFrame.recipientBox:SetFocus()
        end
        return
    end

    local results = Scanner.ScanBags()
    local selected, label, skippedBound = getSelectedMailEntries(results)

    if skippedBound > 0 then
        ns.Print(string.format("Skipped %d soulbound item(s) that cannot be mailed.", skippedBound))
    end
    if #selected == 0 then
        ns.Print("Select one or more unbound " .. label .. " items first.")
        return
    end

    mailingInProgress = true
    pendingMailQueue = {}
    for _, entry in ipairs(selected) do
        table.insert(pendingMailQueue, entry)
    end
    pendingMailRecipient = recipient
    pendingMailLabel = label
    pendingMailSentTotal = 0

    if mainFrame and mainFrame.sendMailBtn then
        mainFrame.sendMailBtn:Disable()
    end
    if mainFrame and mainFrame.attachMailBtn then
        mainFrame.attachMailBtn:Disable()
    end

    sendNextMailBatch()
end

-- Suggested Set equip & save helpers
local function equipSingleSuggestedRow(entry, onDone)
    if InCombatLockdown and InCombatLockdown() then
        ns.Print("Cannot swap equipment while in combat.")
        if onDone then onDone(false) end
        return
    end
    if not entry or entry.bag == nil or entry.slot == nil or not entry.invSlot then
        if onDone then onDone(false) end
        return
    end
    local info = Compat.GetContainerItemInfo(entry.bag, entry.slot)
    if not info or info.itemID ~= entry.itemID or info.isLocked then
        if onDone then onDone(false) end
        return
    end
    Compat.ClearCursor()
    Compat.PickupContainerItem(entry.bag, entry.slot)
    if PickupInventoryItem then
        PickupInventoryItem(entry.invSlot)
    elseif EquipCursorItem then
        EquipCursorItem(entry.invSlot)
    end
    Compat.ClearCursor()
    if onDone then onDone(true) end
end

local function saveCurrentEquippedToManager(specProfile)
    if not C_EquipmentSet then
        ns.Print("Equipment Manager API is not available.")
        return
    end
    local baseName = (specProfile and specProfile.specName) or "Suggested"
    local setName = "FBS: " .. baseName
    if #setName > 16 then
        setName = setName:sub(1, 16)
    end
    local existingID = C_EquipmentSet.GetEquipmentSetID and C_EquipmentSet.GetEquipmentSetID(setName)
    if existingID and C_EquipmentSet.SaveEquipmentSet then
        local ok, err = pcall(C_EquipmentSet.SaveEquipmentSet, existingID, 134400)
        if ok then
            ns.Print("Updated Equipment Manager set |cff4ce666" .. setName .. "|r.")
        else
            ns.Print("Could not update set: " .. tostring(err))
        end
    elseif C_EquipmentSet.CreateEquipmentSet then
        local ok, err = pcall(C_EquipmentSet.CreateEquipmentSet, setName, 134400)
        if ok then
            ns.Print("Created Equipment Manager set |cff4ce666" .. setName .. "|r.")
        else
            ns.Print("Could not create set: " .. tostring(err))
        end
    end
    UI.Refresh()
end

local function equipSuggestedQueue(queue, index, equippedCount, saveAfter, specProfile)
    if (InCombatLockdown and InCombatLockdown()) or index > #queue then
        equippingInProgress = false
        if equippedCount > 0 then
            ns.Print(string.format("Equipped %d suggested item(s) for %s.", equippedCount, specProfile and specProfile.label or "spec"))
        end
        if saveAfter and not (InCombatLockdown and InCombatLockdown()) then
            if C_Timer and C_Timer.After then
                C_Timer.After(0.35, function()
                    saveCurrentEquippedToManager(specProfile)
                end)
            else
                saveCurrentEquippedToManager(specProfile)
            end
        else
            UI.Refresh()
        end
        return
    end

    local entry = queue[index]
    equipSingleSuggestedRow(entry, function(ok)
        if ok then
            equippedCount = equippedCount + 1
        end
        if C_Timer and C_Timer.After then
            C_Timer.After(0.2, function()
                equipSuggestedQueue(queue, index + 1, equippedCount, saveAfter, specProfile)
            end)
        else
            equipSuggestedQueue(queue, index + 1, equippedCount, saveAfter, specProfile)
        end
    end)
end

function UI.EquipSuggestedSet(saveAfter)
    if equippingInProgress then
        return
    end
    if InCombatLockdown and InCombatLockdown() then
        ns.Print("Cannot swap equipment while in combat.")
        return
    end
    if not ns.Evaluator then
        return
    end
    local suggested = ns.Evaluator.BuildSuggestedSet()
    local queue = {}
    for _, row in ipairs(suggested.rows or {}) do
        if row.isSwap then
            table.insert(queue, row)
        end
    end
    if #queue == 0 then
        if saveAfter then
            saveCurrentEquippedToManager(suggested.specProfile)
        else
            ns.Print("All slots are already optimal for " .. (suggested.specProfile and suggested.specProfile.label or "this spec") .. ".")
        end
        return
    end
    equippingInProgress = true
    equipSuggestedQueue(queue, 1, 0, saveAfter, suggested.specProfile)
end

-- Bank transfer queue
local function moveBankQueue(queue, index, movedCount, modeLabel)
    if not ns.isAtBank or index > #queue then
        bankingInProgress = false
        if movedCount > 0 then
            ns.Print(string.format("Moved %d item(s) %s.", movedCount, modeLabel))
        end
        UI.Refresh()
        return
    end

    local entry = queue[index]
    local info = Compat.GetContainerItemInfo(entry.bag, entry.slot)
    if info and info.itemID == entry.itemID and not info.isLocked then
        Compat.UseContainerItem(entry.bag, entry.slot)
        movedCount = movedCount + 1
    end

    if C_Timer and C_Timer.After then
        C_Timer.After(0.15, function()
            moveBankQueue(queue, index + 1, movedCount, modeLabel)
        end)
    else
        moveBankQueue(queue, index + 1, movedCount, modeLabel)
    end
end

function UI.MoveSelectedBank()
    if bankingInProgress then
        return
    end
    if not ns.isAtBank then
        ns.Print("Open your Bank first to move items between bags and bank.")
        return
    end

    local bagIndices = (bankMode == "toBank") and Compat.GetPlayerBagIndices() or Compat.GetBankBagIndices()
    local items = Scanner.ScanContainers(bagIndices)
    pruneSelectedBank(bankMode, items)
    local selected = getSelectedBankEntries(bankMode, items)

    if #selected == 0 then
        ns.Print("Select one or more items to move first.")
        return
    end

    local queue = {}
    for _, entry in ipairs(selected) do
        if not entry.isLocked then
            table.insert(queue, entry)
            selectedBank[bankMode][entry.slotKey] = nil
        end
    end

    if #queue == 0 then
        ns.Print("Selected items are currently locked.")
        return
    end

    bankingInProgress = true
    if mainFrame and mainFrame.primaryBtn then
        mainFrame.primaryBtn:Disable()
    end
    local modeLabel = (bankMode == "toBank") and "to Bank" or "to Bags"
    moveBankQueue(queue, 1, 0, modeLabel)
end

-- Row pool factory
local function createRow(parent, index)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(ROW_HEIGHT)
    row:EnableMouse(true)

    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(row)
    row.bg = bg

    local accent = row:CreateTexture(nil, "ARTWORK")
    accent:SetWidth(3)
    accent:SetPoint("TOPLEFT", row, "TOPLEFT", 0, -2)
    accent:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 0, 2)
    accent:Hide()
    row.accent = accent

    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints(row)
    highlight:SetColorTexture(1, 1, 1, 0.07)

    local selectCheck = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    selectCheck:SetSize(22, 22)
    selectCheck:SetPoint("LEFT", row, "LEFT", 6, 0)
    selectCheck:Hide()
    row.selectCheck = selectCheck

    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(32, 32)
    icon:SetPoint("LEFT", row, "LEFT", 10, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.icon = icon

    local stackText = row:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    stackText:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -1, 1)
    row.stackText = stackText

    local nameText = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    nameText:SetPoint("TOPLEFT", icon, "TOPRIGHT", 10, -2)
    nameText:SetJustifyH("LEFT")
    nameText:SetWordWrap(false)
    row.nameText = nameText

    local reasonText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    reasonText:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 10, 2)
    reasonText:SetJustifyH("LEFT")
    reasonText:SetWordWrap(false)
    row.reasonText = reasonText

    local priceText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    priceText:SetPoint("RIGHT", row, "RIGHT", -186, 0)
    priceText:SetWidth(80)
    priceText:SetJustifyH("RIGHT")
    row.priceText = priceText

    local rankText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    rankText:SetPoint("RIGHT", priceText, "LEFT", -8, 0)
    rankText:SetWidth(96)
    rankText:SetJustifyH("RIGHT")
    rankText:SetWordWrap(false)
    row.rankText = rankText

    local equipBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    equipBtn:SetSize(52, 22)
    equipBtn:SetPoint("RIGHT", row, "RIGHT", -128, 0)
    equipBtn:SetText("Equip")
    equipBtn:Hide()
    row.equipBtn = equipBtn

    local actionBtn1 = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    actionBtn1:SetSize(56, 22)
    actionBtn1:SetPoint("RIGHT", row, "RIGHT", -68, 0)
    actionBtn1:SetText("Sell")
    row.actionBtn1 = actionBtn1

    local actionBtn2 = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    actionBtn2:SetSize(58, 22)
    actionBtn2:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    actionBtn2:SetText("Keep")
    row.actionBtn2 = actionBtn2

    local statusBadge = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    statusBadge:SetPoint("RIGHT", row, "RIGHT", -12, 0)
    statusBadge:Hide()
    row.statusBadge = statusBadge

    row:SetScript("OnEnter", function(self)
        if self.entry and GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            ns.suppressGlobalTooltipRank = true
            if self.entry.bag ~= nil and self.entry.slot ~= nil and GameTooltip.SetBagItem then
                GameTooltip:SetBagItem(self.entry.bag, self.entry.slot)
            elseif self.entry.invSlot and GameTooltip.SetInventoryItem then
                GameTooltip:SetInventoryItem("player", self.entry.invSlot)
            elseif self.entry.link then
                GameTooltip:SetHyperlink(self.entry.link)
            end
            ns.suppressGlobalTooltipRank = false
            if self.entry.eval and self.entry.eval.tooltipLines then
                GameTooltip:AddLine(" ")
                for _, line in ipairs(self.entry.eval.tooltipLines) do
                    GameTooltip:AddLine(line, 0.9, 0.9, 0.9, true)
                end
            end
            GameTooltip:Show()
        end
    end)

    row:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    return row
end

-- Update sidebar navigation states & count badges
local function updateSidebarVisuals(results, suggested)
    if not mainFrame or not mainFrame.navButtons then
        return
    end

    local counts = {
        sellEquipment    = #(results.sellEquipment or {}),
        unneededItems    = #(results.unneededItems or {}),
        craftingReagents = #(results.craftingReagents or {}),
        miscItems        = #(results.miscItems or {}),
        boeItems         = #(results.boeItems or {}),
        setEquipment     = #(results.setEquipment or {}),
        suggestSet       = (suggested and suggested.swapCount) or 0,
    }

    for key, btn in pairs(mainFrame.navButtons) do
        local isSelected = (activeTab == key)
        if isSelected then
            btn.activeBg:Show()
            btn.accent:SetAlpha(1.0)
            btn.labelFS:SetTextColor(1, 1, 1)
        else
            btn.activeBg:Hide()
            btn.accent:SetAlpha(0.28)
            btn.labelFS:SetTextColor(0.76, 0.80, 0.86)
        end

        if btn.countFS then
            local c = counts[key]
            if c ~= nil then
                if c > 0 then
                    btn.countFS:SetText(tostring(c))
                    btn.countFS:SetTextColor(isSelected and 1 or 0.72, isSelected and 0.9 or 0.76, isSelected and 0.4 or 0.82)
                else
                    btn.countFS:SetText("0")
                    btn.countFS:SetTextColor(0.42, 0.45, 0.50)
                end
            else
                btn.countFS:SetText("")
            end
        end
    end
end

local function refreshSettingsPanel(db)
    if not mainFrame or not mainFrame.settingsPanel then
        return
    end
    local sp = mainFrame.settingsPanel
    sp.boeCheck:SetChecked(db.includeBoE)
    sp.consumablesCheck:SetChecked(db.includeOldConsumables)
    sp.autoVendorCheck:SetChecked(db.autoOpenAtVendor)
    sp.autoMailCheck:SetChecked(db.autoOpenAtMailbox)
    sp.minimapCheck:SetChecked(db.showMinimapButton)
    sp.charSlotsCheck:SetChecked(db.showCharacterSlotOptions)

    local maxQ = db.maxSellQuality or 3
    for q, btn in pairs(sp.qualityButtons) do
        if q == maxQ then
            btn:LockHighlight()
        else
            btn:UnlockHighlight()
        end
    end
end

function UI.Refresh()
    if not mainFrame or not mainFrame:IsShown() then
        return
    end

    local db = ns.GetDB()
    local results = Scanner.ScanBags()
    local suggested = ns.Evaluator and ns.Evaluator.BuildSuggestedSet(results.specProfile) or nil
    pruneSelectedBoE(results.boeItems)
    pruneSelectedForSale("sellEquipment", results.sellEquipment)
    pruneSelectedForSale("unneededItems", results.unneededItems)
    pruneSelectedForSale("craftingReagents", results.craftingReagents)
    pruneSelectedForSale("miscItems", results.miscItems)
    pruneSelectedForSale("setEquipment", results.setEquipment)
    if suggested and suggested.rows then
        pruneSelectedForSale("suggestSet", suggested.rows)
    end
    updateSidebarVisuals(results, suggested)

    -- Header location badge
    if ns.isAtBank then
        mainFrame.statusText:SetText("|cff55bbffAt Bank — Transfers Ready|r")
    elseif ns.isAtMerchant and ns.isAtMailbox then
        mainFrame.statusText:SetText("|cff4ce666At Vendor & Mailbox|r")
    elseif ns.isAtMerchant then
        mainFrame.statusText:SetText("|cff4ce666At Vendor — Selling Ready|r")
    elseif ns.isAtMailbox then
        mainFrame.statusText:SetText("|cffb59effAt Mailbox — Mailing Ready|r")
    else
        mainFrame.statusText:SetText("|cff8e98a8Browsing Bags (visit vendor, mailbox, or bank to act)|r")
    end

    -- Header version & DB status badge
    if mainFrame.versionText then
        local ver = Compat.GetAddOnVersion(ADDON_NAME)
        if ns.ItemRankingsDB and ns.ItemRankingsDB.EnsureClassLoaded then
            ns.ItemRankingsDB.EnsureClassLoaded()
        end
        local specKey = results.specProfile and results.specProfile.specKey
        local dbActive = ns.ItemRankingsDB and ns.ItemRankingsDB.specs
            and ((specKey and ns.ItemRankingsDB.specs[specKey] ~= nil) or next(ns.ItemRankingsDB.specs) ~= nil)
        local dbTag = dbActive and " |cff4ce666[Rank DB]|r" or " |cffffaa33[Restart WoW for DB]|r"
        mainFrame.versionText:SetText("|cff8e98a8v" .. ver .. "|r" .. dbTag)
    end

    -- Header spec button & priority
    if results.specProfile then
        local modeSuffix = results.specProfile.isManual and " *" or ""
        mainFrame.specBtn:SetText(results.specProfile.label .. modeSuffix .. " v")
        mainFrame.specText:SetText("|cff8e98a8Priority:|r " .. results.specProfile.priority)
    else
        mainFrame.specBtn:SetText("Spec: Auto v")
        mainFrame.specText:SetText("")
    end

    -- View title & plain-English helper line
    local meta = NAV_META[activeTab] or NAV_META.sellEquipment
    mainFrame.viewTitle:SetText(meta.title)
    mainFrame.viewSubtitle:SetText(meta.subtitle)

    -- Sync Sort labels
    local sortMode = db.sortMode or "value"
    local sortLabels = { value = "Value", name = "Name", type = "Type" }
    local sortText = "Sort: " .. (sortLabels[sortMode] or "Value") .. " v"
    mainFrame.sortBtn:SetText(sortText)
    mainFrame.bankSortBtn:SetText(sortText)

    -- Hide all context bars first
    mainFrame.sellBar:Hide()
    mainFrame.mailBar:Hide()
    mainFrame.suggestBar:Hide()
    mainFrame.bankBar:Hide()
    mainFrame.settingsPanel:Hide()

    -- Dedicated Settings view
    if activeTab == "settings" then
        mainFrame.colHeader:Hide()
        mainFrame.listContainer:Hide()
        mainFrame.footerBar:Hide()
        mainFrame.settingsPanel:Show()
        refreshSettingsPanel(db)
        return
    end

    mainFrame.colHeader:Show()
    mainFrame.listContainer:Show()
    mainFrame.footerBar:Show()

    local isSellTab = (activeTab == "sellEquipment" or activeTab == "unneededItems" or activeTab == "craftingReagents" or activeTab == "miscItems")
    local bankItems, bankUncached = nil, 0
    local listTopOffset = -52

    local showMailBar = false
    if activeTab == "boeItems" or activeTab == "setEquipment" then
        mainFrame.mailBar:ClearAllPoints()
        mainFrame.mailBar:SetPoint("TOPLEFT", mainFrame.contentPanel, "TOPLEFT", 12, -52)
        mainFrame.mailBar:SetPoint("TOPRIGHT", mainFrame.contentPanel, "TOPRIGHT", -12, -52)
        mainFrame.mailBar:Show()
        mainFrame.mailSelectAllBtn:Show()
        mainFrame.mailClearBtn:Show()
        showMailBar = true
        listTopOffset = -94
    elseif isSellTab then
        mainFrame.sellBar:Show()
        mainFrame.mailBar:ClearAllPoints()
        mainFrame.mailBar:SetPoint("TOPLEFT", mainFrame.contentPanel, "TOPLEFT", 12, -88)
        mainFrame.mailBar:SetPoint("TOPRIGHT", mainFrame.contentPanel, "TOPRIGHT", -12, -88)
        mainFrame.mailBar:Show()
        mainFrame.mailSelectAllBtn:Hide()
        mainFrame.mailClearBtn:Hide()
        showMailBar = true
        listTopOffset = -130
    elseif activeTab == "suggestSet" then
        mainFrame.suggestBar:Show()
        mainFrame.mailBar:ClearAllPoints()
        mainFrame.mailBar:SetPoint("TOPLEFT", mainFrame.contentPanel, "TOPLEFT", 12, -88)
        mainFrame.mailBar:SetPoint("TOPRIGHT", mainFrame.contentPanel, "TOPRIGHT", -12, -88)
        mainFrame.mailBar:Show()
        mainFrame.mailSelectAllBtn:Show()
        mainFrame.mailClearBtn:Show()
        showMailBar = true
        listTopOffset = -130
    elseif activeTab == "bankTransfer" then
        mainFrame.bankBar:Show()
        if bankMode == "toBank" then
            mainFrame.bankToBankBtn:LockHighlight()
            mainFrame.bankToBagsBtn:UnlockHighlight()
            bankItems, _, bankUncached = Scanner.ScanContainers(Compat.GetPlayerBagIndices())
            mainFrame.mailBar:ClearAllPoints()
            mainFrame.mailBar:SetPoint("TOPLEFT", mainFrame.contentPanel, "TOPLEFT", 12, -88)
            mainFrame.mailBar:SetPoint("TOPRIGHT", mainFrame.contentPanel, "TOPRIGHT", -12, -88)
            mainFrame.mailBar:Show()
            mainFrame.mailSelectAllBtn:Hide()
            mainFrame.mailClearBtn:Hide()
            showMailBar = true
            listTopOffset = -130
        else
            mainFrame.bankToBankBtn:UnlockHighlight()
            mainFrame.bankToBagsBtn:LockHighlight()
            if ns.isAtBank then
                bankItems, _, bankUncached = Scanner.ScanContainers(Compat.GetBankBagIndices())
            else
                bankItems = {}
            end
            listTopOffset = -92
        end
        if mainFrame.bankSortNowBtn then
            if ns.isAtBank and not (InCombatLockdown and InCombatLockdown()) then
                mainFrame.bankSortNowBtn:Enable()
            else
                mainFrame.bankSortNowBtn:Disable()
            end
        end
        pruneSelectedBank(bankMode, bankItems)
    end

    if showMailBar and not mainFrame.recipientBox:HasFocus() then
        syncingRecipientText = true
        mainFrame.recipientBox:SetText(db.mailRecipient or "")
        syncingRecipientText = false
    end

    mainFrame.colHeader:ClearAllPoints()
    mainFrame.colHeader:SetPoint("TOPLEFT", mainFrame.contentPanel, "TOPLEFT", 14, listTopOffset)
    mainFrame.colHeader:SetPoint("TOPRIGHT", mainFrame.contentPanel, "TOPRIGHT", -14, listTopOffset)

    mainFrame.listContainer:ClearAllPoints()
    mainFrame.listContainer:SetPoint("TOPLEFT", mainFrame.contentPanel, "TOPLEFT", 12, listTopOffset - 20)
    mainFrame.listContainer:SetPoint("BOTTOMRIGHT", mainFrame.contentPanel, "BOTTOMRIGHT", -12, 46)

    local list
    if activeTab == "bankTransfer" then
        list = bankItems or {}
    elseif activeTab == "suggestSet" then
        list = (suggested and suggested.rows) or {}
    else
        list = results[activeTab] or {}
    end

    local scrollChild = mainFrame.scrollChild
    local listWidth = mainFrame.scrollFrame:GetWidth() - 4

    for i = 1, #rowPool do
        rowPool[i]:Hide()
    end

    if #list == 0 then
        if activeTab == "sellEquipment" then
            mainFrame.emptyText:SetText("All clear — no non-set equipment suggested to sell.")
        elseif activeTab == "unneededItems" then
            mainFrame.emptyText:SetText("All clear — no junk or unusable recipes found.")
        elseif activeTab == "craftingReagents" then
            mainFrame.emptyText:SetText("No crafting reagents or trade goods found in your bags.")
        elseif activeTab == "miscItems" then
            mainFrame.emptyText:SetText("No bandages, consumables, or miscellaneous items found in your bags.")
        elseif activeTab == "boeItems" then
            mainFrame.emptyText:SetText("No unbound BoE items or tradeable recipes found.")
        elseif activeTab == "suggestSet" then
            mainFrame.emptyText:SetText("No equippable gear found to suggest for this spec.")
        elseif activeTab == "bankTransfer" then
            if bankMode == "toBags" and not ns.isAtBank then
                mainFrame.emptyText:SetText("Talk to a Banker to browse and withdraw items from your Bank.")
            elseif bankMode == "toBags" then
                mainFrame.emptyText:SetText("Your Bank is currently empty.")
            else
                mainFrame.emptyText:SetText("Your bags are currently empty.")
            end
        else
            mainFrame.emptyText:SetText("No Equipment Manager set items are currently sitting in your bags.")
        end
        mainFrame.emptyText:Show()
        scrollChild:SetHeight(1)
    else
        mainFrame.emptyText:Hide()
        for i, entry in ipairs(list) do
            local row = rowPool[i]
            if not row then
                row = createRow(scrollChild, i)
                rowPool[i] = row
            end

            row.entry = entry
            row:SetWidth(listWidth)
            row:ClearAllPoints()
            row:SetPoint("TOPLEFT", scrollChild, "TOPLEFT", 0, -((i - 1) * ROW_HEIGHT))
            row:Show()

            local showCheckbox = false
            if activeTab == "bankTransfer" then
                showCheckbox = true
                row.selectCheck:SetChecked(selectedBank[bankMode][entry.slotKey] == entry.itemID)
                row.selectCheck:SetScript("OnClick", function(self)
                    if self:GetChecked() then
                        selectedBank[bankMode][entry.slotKey] = entry.itemID
                    else
                        selectedBank[bankMode][entry.slotKey] = nil
                    end
                    UI.Refresh()
                end)
            elseif activeTab == "boeItems" then
                showCheckbox = true
                row.selectCheck:SetChecked(selectedBoE[entry.slotKey] == entry.itemID)
                row.selectCheck:SetScript("OnClick", function(self)
                    if self:GetChecked() then
                        selectedBoE[entry.slotKey] = entry.itemID
                    else
                        selectedBoE[entry.slotKey] = nil
                    end
                    UI.Refresh()
                end)
            elseif (isSellTab or activeTab == "setEquipment" or activeTab == "suggestSet") and isSelectableForTab(activeTab, entry) then
                showCheckbox = true
                row.selectCheck:SetChecked(selectedForSale[activeTab][entry.slotKey] == entry.itemID)
                row.selectCheck:SetScript("OnClick", function(self)
                    if self:GetChecked() then
                        selectedForSale[activeTab][entry.slotKey] = entry.itemID
                    else
                        selectedForSale[activeTab][entry.slotKey] = nil
                    end
                    UI.Refresh()
                end)
            end

            if showCheckbox then
                row.selectCheck:Show()
                row.icon:ClearAllPoints()
                row.icon:SetPoint("LEFT", row, "LEFT", 32, 0)
            else
                row.selectCheck:Hide()
                row.icon:ClearAllPoints()
                row.icon:SetPoint("LEFT", row, "LEFT", 10, 0)
            end

            -- Anchor text right edge cleanly to Rank column so Rank/Value/Actions are NEVER clipped
            row.nameText:ClearAllPoints()
            row.nameText:SetPoint("TOPLEFT", row.icon, "TOPRIGHT", 10, -2)
            row.nameText:SetPoint("RIGHT", row.rankText, "LEFT", -8, 0)
            row.reasonText:ClearAllPoints()
            row.reasonText:SetPoint("BOTTOMLEFT", row.icon, "BOTTOMRIGHT", 10, 2)
            row.reasonText:SetPoint("RIGHT", row.rankText, "LEFT", -8, 0)

            local isUpgrade = (not entry.isUnusable) and entry.eval and entry.eval.status == "upgrade"
            local isSidegrade = (not entry.isUnusable) and entry.eval and entry.eval.status == "sidegrade"

            row.icon:SetTexture(entry.icon or 134400)
            if entry.isUnusable then
                row.icon:SetVertexColor(1.0, 0.35, 0.35)
                row.bg:SetColorTexture(0.55, 0.12, 0.12, 0.14)
                row.accent:SetColorTexture(0.95, 0.25, 0.25, 0.95)
                row.accent:Show()
            elseif isUpgrade or (activeTab == "suggestSet" and entry.isSwap) then
                row.icon:SetVertexColor(1.0, 1.0, 1.0)
                row.bg:SetColorTexture(0.10, 0.45, 0.20, 0.16)
                row.accent:SetColorTexture(0.20, 0.92, 0.42, 0.95)
                row.accent:Show()
            elseif activeTab == "setEquipment" then
                row.icon:SetVertexColor(1.0, 1.0, 1.0)
                row.bg:SetColorTexture(1, 1, 1, (i % 2 == 0) and 0.04 or 0.015)
                row.accent:SetColorTexture(0.30, 0.90, 0.45, 0.80)
                row.accent:Show()
            else
                row.icon:SetVertexColor(1.0, 1.0, 1.0)
                row.bg:SetColorTexture(1, 1, 1, (i % 2 == 0) and 0.04 or 0.015)
                row.accent:Hide()
            end

            if entry.stackCount and entry.stackCount > 1 then
                row.stackText:SetText(tostring(entry.stackCount))
                row.stackText:Show()
            else
                row.stackText:Hide()
            end

            local displayName = entry.link or entry.name
            if entry.isEquippable and entry.ilvl and entry.ilvl > 0 then
                displayName = displayName .. string.format(" |cff8e98a8(ilvl %d)|r", entry.ilvl)
            end
            if entry.isUnusable then
                displayName = displayName .. " |cffff4040[Can't Use]|r"
            elseif isUpgrade then
                local pct = entry.eval.pctDiff or 0
                if pct > 0 and pct < 100 then
                    displayName = displayName .. string.format(" |cff33ff66[+%d%%]|r", pct)
                else
                    displayName = displayName .. " |cff33ff66[Upgrade]|r"
                end
            elseif isSidegrade then
                displayName = displayName .. " |cffffd100[Sidegrade]|r"
            end
            row.nameText:SetText(displayName)

            -- Dedicated RANK column (never clipped by long item names)
            if entry.eval and entry.eval.itemRank then
                local r = entry.eval.itemRank
                local br = entry.eval.baseRank
                local tot = entry.eval.slotTotal
                if br and br ~= r then
                    local rankColor = (r < br) and "|cff33ff66" or "|cffffd100"
                    row.rankText:SetText(string.format("%s[#%d vs #%d]|r", rankColor, r, br))
                elseif tot then
                    row.rankText:SetText(string.format("|cffffd100[#%d / %d]|r", r, tot))
                else
                    row.rankText:SetText(string.format("|cffffd100[#%d]|r", r))
                end
            else
                row.rankText:SetText("")
            end

            local unusablePrefix = ""
            if entry.isUnusable then
                if entry.unusableReason and entry.unusableReason ~= "" then
                    unusablePrefix = string.format("|cffff5555Can't use (%s)|r  ", entry.unusableReason)
                else
                    unusablePrefix = "|cffff5555Can't use|r  "
                end
            end

            local reasonColor = isUpgrade and "|cff66ff88" or (isSidegrade and "|cffffdf70" or "|cff9ea8b8")

            row.equipBtn:Hide()

            local function setupRowEquipButton(targetBtn, itemEntry)
                targetBtn:SetText("Equip")
                targetBtn:Show()
                if (not itemEntry.isUnusable) and (not itemEntry.isLocked) and not (InCombatLockdown and InCombatLockdown()) then
                    targetBtn:Enable()
                else
                    targetBtn:Disable()
                end
                targetBtn:SetScript("OnClick", function()
                    local ok, err = Compat.EquipBagItem(itemEntry.bag, itemEntry.slot)
                    if not ok and err == "combat" then
                        ns.Print("Cannot equip items while in combat.")
                        return
                    end
                    if C_Timer and C_Timer.After then
                        C_Timer.After(0.25, UI.Refresh)
                    else
                        UI.Refresh()
                    end
                end)
            end

            if activeTab == "bankTransfer" then
                row.reasonText:SetText("|cff9ea8b8" .. (entry.reason or "") .. "|r")
                row.priceText:SetText(Compat.FormatMoney(entry.totalPrice))
                row.statusBadge:Hide()
                row.actionBtn1:Hide()
                row.actionBtn2:SetText(bankMode == "toBank" and "To Bank" or "To Bag")
                row.actionBtn2:Show()
                if ns.isAtBank and not entry.isLocked and not bankingInProgress then
                    row.actionBtn2:Enable()
                else
                    row.actionBtn2:Disable()
                end
                row.actionBtn2:SetScript("OnClick", function()
                    if ns.isAtBank and not entry.isLocked then
                        Compat.UseContainerItem(entry.bag, entry.slot)
                        if C_Timer and C_Timer.After then
                            C_Timer.After(0.2, UI.Refresh)
                        else
                            UI.Refresh()
                        end
                    end
                end)
            elseif activeTab == "suggestSet" then
                local slotTag = string.format("|cff00ccff[%s]|r ", entry.slotLabel or "Slot")
                local swapBadge = ""
                if entry.isSwap then
                    swapBadge = (entry.pctGain and entry.pctGain > 0 and entry.pctGain < 100)
                        and string.format(" |cff33ff66[Swap +%d%%]|r", entry.pctGain)
                        or " |cff33ff66[Swap]|r"
                    if entry.isBoE then
                        swapBadge = swapBadge .. " |cffff9900[BoE]|r"
                    end
                end
                row.nameText:SetText(slotTag .. displayName .. swapBadge)
                row.reasonText:SetText((entry.isSwap and "|cff66ff88" or "|cff8e98a8") .. (entry.reason or "") .. "|r")
                row.priceText:SetText("")
                row.actionBtn1:Hide()
                if entry.isSwap then
                    row.statusBadge:Hide()
                    row.actionBtn2:SetText("Equip")
                    row.actionBtn2:Show()
                    if equippingInProgress or (InCombatLockdown and InCombatLockdown()) then
                        row.actionBtn2:Disable()
                    else
                        row.actionBtn2:Enable()
                    end
                    row.actionBtn2:SetScript("OnClick", function()
                        equipSingleSuggestedRow(entry, function()
                            if C_Timer and C_Timer.After then
                                C_Timer.After(0.2, UI.Refresh)
                            else
                                UI.Refresh()
                            end
                        end)
                    end)
                else
                    row.actionBtn2:Hide()
                    row.statusBadge:SetText("|cff4ce666Equipped|r")
                    row.statusBadge:Show()
                end
            elseif activeTab == "setEquipment" then
                row.reasonText:SetText(unusablePrefix .. "|cff4ce666" .. (entry.reason or "In Equipment Set") .. "|r")
                row.priceText:SetText("")
                row.actionBtn2:Hide()
                row.statusBadge:SetText("|cff4ce666Protected|r")
                row.statusBadge:Show()
                setupRowEquipButton(row.actionBtn1, entry)
            elseif activeTab == "boeItems" then
                local boeColor = isUpgrade and "|cff66ff88" or (isSidegrade and "|cffffdf70" or "|cffb59eff")
                row.reasonText:SetText(unusablePrefix .. boeColor .. (entry.reason or "BoE") .. "|r")
                row.priceText:SetText(Compat.FormatMoney(entry.totalPrice))
                row.statusBadge:Hide()
                if entry.isEquippable then
                    setupRowEquipButton(row.actionBtn1, entry)
                else
                    row.actionBtn1:Hide()
                end
                row.actionBtn2:SetText("Keep")
                row.actionBtn2:Enable()
                row.actionBtn2:Show()
                row.actionBtn2:SetScript("OnClick", function()
                    db.keepItems[entry.itemID] = true
                    db.junkItems[entry.itemID] = nil
                    selectedBoE[entry.slotKey] = nil
                    ns.Print("Added " .. (entry.link or entry.name) .. " to your Keep list (protected).")
                    UI.Refresh()
                end)
            else
                row.reasonText:SetText(unusablePrefix .. reasonColor .. (entry.reason or "") .. "|r")
                row.priceText:SetText(Compat.FormatMoney(entry.totalPrice))
                row.statusBadge:Hide()
                if entry.isEquippable then
                    setupRowEquipButton(row.equipBtn, entry)
                end

                local canSellNow = ns.isAtMerchant and entry.totalPrice > 0
                if canSellNow then
                    row.actionBtn1:SetText("Sell")
                    row.actionBtn1:Show()
                    if not entry.isLocked and not sellingInProgress then
                        row.actionBtn1:Enable()
                    else
                        row.actionBtn1:Disable()
                    end
                    row.actionBtn1:SetScript("OnClick", function()
                        if ns.isAtMerchant and not entry.isLocked then
                            Compat.UseContainerItem(entry.bag, entry.slot)
                            if C_Timer and C_Timer.After then
                                C_Timer.After(0.2, UI.Refresh)
                            else
                                UI.Refresh()
                            end
                        end
                    end)
                else
                    row.actionBtn1:SetText("|cffff6060Delete|r")
                    row.actionBtn1:Show()
                    if not entry.isLocked and not (InCombatLockdown and InCombatLockdown()) then
                        row.actionBtn1:Enable()
                    else
                        row.actionBtn1:Disable()
                    end
                    row.actionBtn1:SetScript("OnClick", function()
                        requestDestroyEntry(entry)
                    end)
                end

                row.actionBtn2:SetText("Keep")
                row.actionBtn2:Enable()
                row.actionBtn2:Show()

                row.actionBtn2:SetScript("OnClick", function()
                    db.keepItems[entry.itemID] = true
                    db.junkItems[entry.itemID] = nil
                    ns.Print("Added " .. (entry.link or entry.name) .. " to your Keep list (protected).")
                    UI.Refresh()
                end)
            end
        end
        scrollChild:SetHeight(#list * ROW_HEIGHT)
    end

    -- Footer bar & primary action button
    mainFrame.primaryBtn:Hide()
    mainFrame.rescanBtn:ClearAllPoints()
    mainFrame.rescanBtn:SetPoint("RIGHT", mainFrame.footerBar, "RIGHT", -10, 0)

    local isSortBankMode = (activeTab == "bankTransfer" and bankMode == "toBags")
    if isSortBankMode then
        mainFrame.sortBagsBtn:SetText("Sort Bank")
        if ns.isAtBank and not (InCombatLockdown and InCombatLockdown()) then
            mainFrame.sortBagsBtn:Enable()
        else
            mainFrame.sortBagsBtn:Disable()
        end
    else
        mainFrame.sortBagsBtn:SetText("Sort Bags")
        if not (InCombatLockdown and InCombatLockdown()) then
            mainFrame.sortBagsBtn:Enable()
        else
            mainFrame.sortBagsBtn:Disable()
        end
    end

    if activeTab == "bankTransfer" then
        local selected = getSelectedBankEntries(bankMode, list)
        local modeTitle = (bankMode == "toBank") and "Bags -> Bank" or "Bank -> Bags"
        mainFrame.totalText:SetText(string.format("%s   |   Selected: %d / %d item(s)", modeTitle, #selected, #list))
        mainFrame.primaryBtn:SetText(
            (bankMode == "toBank")
            and string.format("Move to Bank (%d)", #selected)
            or string.format("Move to Bags (%d)", #selected)
        )
        mainFrame.primaryBtn:SetScript("OnClick", UI.MoveSelectedBank)
        mainFrame.primaryBtn:Show()
        if ns.isAtBank and #selected > 0 and not bankingInProgress then
            mainFrame.primaryBtn:Enable()
        else
            mainFrame.primaryBtn:Disable()
        end
        mainFrame.rescanBtn:ClearAllPoints()
        mainFrame.rescanBtn:SetPoint("RIGHT", mainFrame.primaryBtn, "LEFT", -8, 0)
    elseif activeTab == "suggestSet" then
        local swaps = (suggested and suggested.swapCount) or 0
        local specLabel = (suggested and suggested.specProfile and suggested.specProfile.label) or "Spec"
        if swaps > 0 then
            local gainStr = (suggested.totalPctGain and suggested.totalPctGain > 0)
                and string.format(" (+%d%% overall)", suggested.totalPctGain) or ""
            mainFrame.suggestSummary:SetText(string.format(
                "|cff33ff66%d bag swap(s)|r recommended for |cff00ccff%s|r%s",
                swaps, specLabel, gainStr
            ))
            if equippingInProgress or (InCombatLockdown and InCombatLockdown()) then
                mainFrame.equipSetBtn:Disable()
            else
                mainFrame.equipSetBtn:Enable()
            end
        else
            mainFrame.suggestSummary:SetText("|cff4ce666All equipped slots are already optimal for " .. specLabel .. "!|r")
            mainFrame.equipSetBtn:Disable()
        end
        if C_EquipmentSet and not equippingInProgress and not (InCombatLockdown and InCombatLockdown()) then
            mainFrame.saveSetBtn:Enable()
        else
            mainFrame.saveSetBtn:Disable()
        end
        mainFrame.totalText:SetText(string.format("Evaluated %d slots   |   Bag swaps: %d", #(suggested and suggested.rows or {}), swaps))
    elseif activeTab == "boeItems" then
        local selected, selectedCopper = getSelectedBoEEntries(results.boeItems)
        mainFrame.totalText:SetText(string.format(
            "Selected: %d / %d BoE   |   Vendor Value: %s",
            #selected, #(results.boeItems or {}), Compat.FormatMoney(selectedCopper)
        ))
        local hasRecipient = ((db.mailRecipient or ""):match("^%s*(.-)%s*$")) ~= ""
        if ns.isAtMailbox and #selected > 0 and not mailingInProgress then
            mainFrame.attachMailBtn:Enable()
        else
            mainFrame.attachMailBtn:Disable()
        end
        if ns.isAtMailbox and #selected > 0 and hasRecipient and not mailingInProgress then
            mainFrame.sendMailBtn:Enable()
        else
            mainFrame.sendMailBtn:Disable()
        end
    elseif activeTab == "setEquipment" then
        mainFrame.totalText:SetText(string.format("%d protected Equipment Manager item(s) in your bags", #list))
    else
        local tabCopper = 0
        if activeTab == "sellEquipment" then
            tabCopper = results.totalSellEquipmentCopper
        elseif activeTab == "unneededItems" then
            tabCopper = results.totalUnneededCopper
        elseif activeTab == "craftingReagents" then
            tabCopper = results.totalReagentsCopper
        elseif activeTab == "miscItems" then
            tabCopper = results.totalMiscCopper
        end

        local selected, selectedCopper = getSelectedForSaleEntries(activeTab, list)
        if #selected == 0 and armedMultiDeleteTab == activeTab then
            armedMultiDeleteTab = nil
        end

        mainFrame.totalText:SetText(string.format(
            "View Value: %s   |   Sell Gear + Unneeded: %s",
            Compat.FormatMoney(tabCopper),
            Compat.FormatMoney(results.grandTotalCopper)
        ))

        local vendorableSelected = 0
        for _, entry in ipairs(selected) do
            if entry.totalPrice > 0 then
                vendorableSelected = vendorableSelected + 1
            end
        end

        if #selected > 0 then
            mainFrame.sellSelText:SetText(string.format("|cff00ccffSelected:|r %d item(s)  (%s)", #selected, Compat.FormatMoney(selectedCopper)))
            if ns.isAtMerchant and vendorableSelected > 0 then
                mainFrame.primaryBtn:SetText(string.format("Sell Selected (%d)", vendorableSelected))
                mainFrame.primaryBtn:SetScript("OnClick", UI.SellActiveTab)
                if not sellingInProgress then
                    mainFrame.primaryBtn:Enable()
                else
                    mainFrame.primaryBtn:Disable()
                end
            else
                local delLabel = (armedMultiDeleteTab == activeTab)
                    and string.format("|cffff6060Delete Next (%d)|r", #selected)
                    or string.format("|cffff6060Delete Selected (%d)|r", #selected)
                mainFrame.primaryBtn:SetText(delLabel)
                mainFrame.primaryBtn:SetScript("OnClick", function()
                    UI.DeleteNextSelected(false)
                end)
                if not (InCombatLockdown and InCombatLockdown()) then
                    mainFrame.primaryBtn:Enable()
                else
                    mainFrame.primaryBtn:Disable()
                end
            end
        else
            mainFrame.sellSelText:SetText("|cff8e98a8Check items to sell, mail, or delete|r")
            mainFrame.primaryBtn:SetText("Sell All")
            mainFrame.primaryBtn:SetScript("OnClick", UI.SellActiveTab)
            if ns.isAtMerchant and tabCopper > 0 and not sellingInProgress then
                mainFrame.primaryBtn:Enable()
            else
                mainFrame.primaryBtn:Disable()
            end
        end

        mainFrame.primaryBtn:Show()
        mainFrame.rescanBtn:ClearAllPoints()
        mainFrame.rescanBtn:SetPoint("RIGHT", mainFrame.primaryBtn, "LEFT", -8, 0)
    end

    -- Unified mail bar button enable/disable across every tab
    if showMailBar then
        local selectedForMail = {}
        if activeTab == "boeItems" then
            selectedForMail = getSelectedBoEEntries(results.boeItems)
        elseif activeTab == "bankTransfer" and bankMode == "toBank" then
            selectedForMail = getSelectedBankEntries("toBank", list)
        else
            selectedForMail = getSelectedForSaleEntries(activeTab, list)
        end
        local mailableCount = 0
        for _, entry in ipairs(selectedForMail) do
            if entry.bag ~= nil and entry.slot ~= nil and not entry.isBound then
                mailableCount = mailableCount + 1
            end
        end
        local hasRecipient = ((db.mailRecipient or ""):match("^%s*(.-)%s*$")) ~= ""
        if ns.isAtMailbox and mailableCount > 0 and not mailingInProgress then
            mainFrame.attachMailBtn:Enable()
        else
            mainFrame.attachMailBtn:Disable()
        end
        if ns.isAtMailbox and mailableCount > 0 and hasRecipient and not mailingInProgress then
            mainFrame.sendMailBtn:Enable()
        else
            mainFrame.sendMailBtn:Disable()
        end
    end

    if ((results.uncachedCount or 0) + (bankUncached or 0)) > 0 and C_Timer and C_Timer.After then
        C_Timer.After(0.4, function()
            if mainFrame and mainFrame:IsShown() then
                UI.Refresh()
            end
        end)
    end
end

-- Build a clean settings row with title + full description
local function createSettingRow(parent, yOffset, titleText, descText, onToggle)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", parent, "TOPLEFT", 12, yOffset)

    local title = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    title:SetPoint("LEFT", cb, "RIGHT", 6, 4)
    title:SetText(titleText)

    local desc = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    desc:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
    desc:SetPoint("RIGHT", parent, "RIGHT", -16, 0)
    desc:SetJustifyH("LEFT")
    desc:SetTextColor(0.66, 0.70, 0.78)
    desc:SetText(descText)

    cb:SetScript("OnClick", function(self)
        onToggle(self:GetChecked() and true or false)
        UI.Refresh()
    end)

    return cb
end

function UI.Init()
    if mainFrame then
        return mainFrame
    end

    local f = CreateFrame("Frame", "ForeverBagSweepFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetSize(FRAME_WIDTH, FRAME_HEIGHT)
    f:SetPoint("CENTER")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)
    createPanelBackdrop(f, 0.05, 0.06, 0.09, 0.96, 14)
    f:Hide()

    if UISpecialFrames then
        table.insert(UISpecialFrames, "ForeverBagSweepFrame")
    end

    -- Top Header Bar
    local header = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    header:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -10)
    header:SetPoint("TOPRIGHT", f, "TOPRIGHT", -10, -10)
    header:SetHeight(48)
    createPanelBackdrop(header, 0.09, 0.11, 0.15, 0.96, 10)

    local logo = header:CreateTexture(nil, "ARTWORK")
    logo:SetSize(28, 28)
    logo:SetPoint("LEFT", header, "LEFT", 10, 0)
    logo:SetTexture("Interface\\Icons\\INV_Misc_Bag_08")
    logo:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local title = header:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", logo, "TOPRIGHT", 10, 2)
    title:SetText("ForeverBagSweep")

    local versionText = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    versionText:SetPoint("LEFT", title, "RIGHT", 8, -1)
    versionText:SetText("|cff8e98a8v" .. Compat.GetAddOnVersion(ADDON_NAME) .. "|r")
    f.versionText = versionText

    local statusText = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    statusText:SetPoint("BOTTOMLEFT", logo, "BOTTOMRIGHT", 10, -2)
    f.statusText = statusText

    local closeBtn = CreateFrame("Button", nil, header, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", header, "TOPRIGHT", -2, -2)
    closeBtn:SetScript("OnClick", function()
        f:Hide()
    end)

    local specBtn = CreateFrame("Button", nil, header, "UIPanelButtonTemplate")
    specBtn:SetSize(180, 20)
    specBtn:SetPoint("TOPRIGHT", closeBtn, "TOPLEFT", -6, -2)
    specBtn:SetText("Spec: Auto v")
    specBtn:SetScript("OnClick", function(self)
        UI.ToggleSpecMenu(self)
    end)
    f.specBtn = specBtn

    local specText = header:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    specText:SetPoint("TOPRIGHT", specBtn, "BOTTOMRIGHT", 0, -3)
    specText:SetWidth(330)
    specText:SetJustifyH("RIGHT")
    specText:SetWordWrap(false)
    f.specText = specText

    -- Left Navigation Sidebar
    local sidebar = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    sidebar:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -64)
    sidebar:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 10, 10)
    sidebar:SetWidth(SIDEBAR_WIDTH)
    createPanelBackdrop(sidebar, 0.07, 0.08, 0.12, 0.95, 10)

    f.navButtons = {}
    local function createNavButton(parent, yPos, meta)
        local btn = CreateFrame("Button", nil, parent)
        btn:SetHeight(28)
        btn:SetPoint("TOPLEFT", parent, "TOPLEFT", 6, yPos)
        btn:SetPoint("TOPRIGHT", parent, "TOPRIGHT", -6, yPos)

        local activeBg = btn:CreateTexture(nil, "BACKGROUND")
        activeBg:SetAllPoints(btn)
        activeBg:SetColorTexture(0.16, 0.28, 0.42, 0.55)
        activeBg:Hide()
        btn.activeBg = activeBg

        local hl = btn:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(btn)
        hl:SetColorTexture(1, 1, 1, 0.08)

        local accent = btn:CreateTexture(nil, "ARTWORK")
        accent:SetWidth(3)
        accent:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, -2)
        accent:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 0, 2)
        accent:SetColorTexture(meta.color[1], meta.color[2], meta.color[3], 1)
        btn.accent = accent

        local labelFS = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        labelFS:SetPoint("LEFT", btn, "LEFT", 10, 0)
        labelFS:SetText(meta.label)
        btn.labelFS = labelFS

        local countFS = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        countFS:SetPoint("RIGHT", btn, "RIGHT", -8, 0)
        btn.countFS = countFS

        btn:SetScript("OnClick", function()
            activeTab = meta.key
            armedMultiDeleteTab = nil
            UI.Refresh()
        end)

        f.navButtons[meta.key] = btn
        return btn
    end

    local cursorY = -10
    for _, group in ipairs(NAV_GROUPS) do
        local grpLabel = sidebar:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        grpLabel:SetPoint("TOPLEFT", sidebar, "TOPLEFT", 12, cursorY)
        grpLabel:SetText(group.header)
        cursorY = cursorY - 16

        for _, item in ipairs(group.items) do
            createNavButton(sidebar, cursorY, item)
            cursorY = cursorY - 30
        end
        cursorY = cursorY - 10
    end

    -- Settings button pinned to bottom of sidebar
    local settingsBtn = createNavButton(sidebar, 0, NAV_META.settings)
    settingsBtn:ClearAllPoints()
    settingsBtn:SetPoint("BOTTOMLEFT", sidebar, "BOTTOMLEFT", 6, 10)
    settingsBtn:SetPoint("BOTTOMRIGHT", sidebar, "BOTTOMRIGHT", -6, 10)

    -- Right Content Panel
    local contentPanel = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    contentPanel:SetPoint("TOPLEFT", sidebar, "TOPRIGHT", 8, 0)
    contentPanel:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -10, 10)
    createPanelBackdrop(contentPanel, 0.07, 0.08, 0.11, 0.94, 10)
    f.contentPanel = contentPanel

    local viewTitle = contentPanel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    viewTitle:SetPoint("TOPLEFT", contentPanel, "TOPLEFT", 14, -10)
    f.viewTitle = viewTitle

    local viewSubtitle = contentPanel:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    viewSubtitle:SetPoint("TOPLEFT", viewTitle, "BOTTOMLEFT", 0, -3)
    viewSubtitle:SetPoint("RIGHT", contentPanel, "RIGHT", -14, 0)
    viewSubtitle:SetJustifyH("LEFT")
    viewSubtitle:SetWordWrap(false)
    viewSubtitle:SetTextColor(0.66, 0.72, 0.80)
    f.viewSubtitle = viewSubtitle

    -- Context Bar 1: Sell / Reagents Selection & Sort Bar
    local sellBar = CreateFrame("Frame", nil, contentPanel, BackdropTemplateMixin and "BackdropTemplate" or nil)
    sellBar:SetPoint("TOPLEFT", contentPanel, "TOPLEFT", 12, -52)
    sellBar:SetPoint("TOPRIGHT", contentPanel, "TOPRIGHT", -12, -52)
    sellBar:SetHeight(34)
    createPanelBackdrop(sellBar, 0.10, 0.12, 0.16, 0.9, 8)
    sellBar:Hide()
    f.sellBar = sellBar

    local sellSelectAllBtn = CreateFrame("Button", nil, sellBar, "UIPanelButtonTemplate")
    sellSelectAllBtn:SetSize(74, 22)
    sellSelectAllBtn:SetPoint("LEFT", sellBar, "LEFT", 8, 0)
    sellSelectAllBtn:SetText("Select All")
    sellSelectAllBtn:SetScript("OnClick", function()
        if activeTab ~= "sellEquipment" and activeTab ~= "unneededItems" and activeTab ~= "craftingReagents" and activeTab ~= "miscItems" then
            return
        end
        local results = Scanner.ScanBags()
        local list = results[activeTab] or {}
        for _, entry in ipairs(list) do
            if isSelectableForTab(activeTab, entry) and not (entry.eval and entry.eval.status == "upgrade") then
                selectedForSale[activeTab][entry.slotKey] = entry.itemID
            end
        end
        UI.Refresh()
    end)

    local sellClearBtn = CreateFrame("Button", nil, sellBar, "UIPanelButtonTemplate")
    sellClearBtn:SetSize(54, 22)
    sellClearBtn:SetPoint("LEFT", sellSelectAllBtn, "RIGHT", 6, 0)
    sellClearBtn:SetText("Clear")
    sellClearBtn:SetScript("OnClick", function()
        if selectedForSale[activeTab] then
            selectedForSale[activeTab] = {}
        end
        armedMultiDeleteTab = nil
        UI.Refresh()
    end)

    local sortBtn = CreateFrame("Button", nil, sellBar, "UIPanelButtonTemplate")
    sortBtn:SetSize(114, 22)
    sortBtn:SetPoint("RIGHT", sellBar, "RIGHT", -8, 0)
    sortBtn:SetText("Sort: Value v")
    sortBtn:SetScript("OnClick", function(self)
        UI.ToggleSortMenu(self)
    end)
    sellBar:HookScript("OnHide", function()
        if UI.HideSortMenu then
            UI.HideSortMenu()
        end
    end)
    f.sortBtn = sortBtn

    local sellSelText = sellBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    sellSelText:SetPoint("LEFT", sellClearBtn, "RIGHT", 12, 0)
    sellSelText:SetPoint("RIGHT", sortBtn, "LEFT", -8, 0)
    sellSelText:SetJustifyH("LEFT")
    sellSelText:SetWordWrap(false)
    f.sellSelText = sellSelText

    -- Context Bar 2: Mail Bar (BoE & Reagents)
    local mailBar = CreateFrame("Frame", nil, contentPanel, BackdropTemplateMixin and "BackdropTemplate" or nil)
    mailBar:SetPoint("TOPLEFT", contentPanel, "TOPLEFT", 12, -52)
    mailBar:SetPoint("TOPRIGHT", contentPanel, "TOPRIGHT", -12, -52)
    mailBar:SetHeight(36)
    createPanelBackdrop(mailBar, 0.11, 0.10, 0.18, 0.9, 8)
    mailBar:Hide()
    f.mailBar = mailBar

    local toLabel = mailBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    toLabel:SetPoint("LEFT", mailBar, "LEFT", 10, 0)
    toLabel:SetText("To:")

    local recipientBox = CreateFrame("EditBox", "ForeverBagSweepRecipientBox", mailBar, "InputBoxTemplate")
    recipientBox:SetSize(145, 22)
    recipientBox:SetPoint("LEFT", toLabel, "RIGHT", 8, 0)
    recipientBox:SetAutoFocus(false)
    recipientBox:SetMaxLetters(64)

    local function updateSendMailButtonState()
        if not mainFrame or not mainFrame.sendMailBtn then
            return
        end
        local hasRecipient = ((ns.GetDB().mailRecipient or ""):match("^%s*(.-)%s*$")) ~= ""
        local hasSelection = false
        if activeTab == "boeItems" then
            hasSelection = next(selectedBoE) ~= nil
        elseif activeTab == "bankTransfer" then
            hasSelection = (bankMode == "toBank") and (next(selectedBank.toBank or {}) ~= nil)
        else
            hasSelection = next(selectedForSale[activeTab] or {}) ~= nil
        end
        if ns.isAtMailbox and hasSelection and hasRecipient and not mailingInProgress then
            mainFrame.sendMailBtn:Enable()
        else
            mainFrame.sendMailBtn:Disable()
        end
    end

    -- High-strata Recipient Autocomplete Dropdown
    local MAX_SUGGESTIONS = 8
    local acDropdown = CreateFrame("Frame", "ForeverBagSweepAutoComplete", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    acDropdown:SetFrameStrata("TOOLTIP")
    acDropdown:SetWidth(205)
    acDropdown:SetPoint("TOPLEFT", recipientBox, "BOTTOMLEFT", -6, -2)
    createPanelBackdrop(acDropdown, 0.06, 0.07, 0.10, 0.98, 10)
    acDropdown:Hide()

    local acButtons = {}
    local acSuggestions = {}
    local acSelectedIndex = 1
    local lastTypedLength = 0

    local function applySuggestion(name)
        syncingRecipientText = true
        recipientBox:SetText(name)
        recipientBox:SetCursorPosition(#name)
        recipientBox:HighlightText(0, 0)
        syncingRecipientText = false
        lastTypedLength = #name
        ns.GetDB().mailRecipient = name
        acDropdown:Hide()
        updateSendMailButtonState()
    end

    for i = 1, MAX_SUGGESTIONS do
        local btn = CreateFrame("Button", nil, acDropdown)
        btn:SetHeight(20)
        btn:SetPoint("TOPLEFT", acDropdown, "TOPLEFT", 6, -6 - (i - 1) * 20)
        btn:SetPoint("TOPRIGHT", acDropdown, "TOPRIGHT", -6, -6 - (i - 1) * 20)

        local selTex = btn:CreateTexture(nil, "BACKGROUND")
        selTex:SetAllPoints(btn)
        selTex:SetColorTexture(0.35, 0.28, 0.65, 0.65)
        selTex:Hide()
        btn.selTex = selTex

        local hlTex = btn:CreateTexture(nil, "HIGHLIGHT")
        hlTex:SetAllPoints(btn)
        hlTex:SetColorTexture(1, 1, 1, 0.12)

        local nameFS = btn:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        nameFS:SetPoint("LEFT", btn, "LEFT", 4, 0)
        nameFS:SetJustifyH("LEFT")
        btn.nameFS = nameFS

        local tagFS = btn:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        tagFS:SetPoint("RIGHT", btn, "RIGHT", -4, 0)
        tagFS:SetJustifyH("RIGHT")
        btn.tagFS = tagFS

        btn:SetScript("OnMouseDown", function(self)
            if self.suggestionName then
                applySuggestion(self.suggestionName)
            end
        end)

        acButtons[i] = btn
    end

    local function stripSameRealm(fullName, currentRealmNoSpace)
        if not fullName then return nil end
        local name, realm = fullName:match("^([^%-]+)%-(.+)$")
        if name and realm and currentRealmNoSpace then
            if string.lower(realm:gsub("%s+", "")) == string.lower(currentRealmNoSpace) then
                return name
            end
        end
        return fullName
    end

    local function collectMailSuggestions(prefix)
        local results = {}
        local seen = {}
        local lowerPrefix = string.lower((prefix or ""):match("^%s*(.-)%s*$"))
        local playerName = UnitName and UnitName("player") or ""
        local lowerPlayer = string.lower(playerName)
        local currentRealm = (GetRealmName and GetRealmName()) or ""
        local currentRealmNoSpace = currentRealm:gsub("%s+", "")

        local function tryAdd(rawName, tag)
            if #results >= MAX_SUGGESTIONS or not rawName or rawName == "" then
                return
            end
            local name = stripSameRealm(rawName, currentRealmNoSpace)
            local lower = string.lower(name)
            if lower == lowerPlayer or seen[lower] then
                return
            end
            if lowerPrefix == "" or lower:sub(1, #lowerPrefix) == lowerPrefix then
                seen[lower] = true
                table.insert(results, { name = name, tag = tag })
            end
        end

        local db = ns.GetDB()
        for _, recent in ipairs(db.recentRecipients or {}) do
            tryAdd(recent, "Recent")
        end

        if currentRealm ~= "" and db.knownCharacters and db.knownCharacters[currentRealm] then
            local alts = {}
            for altName in pairs(db.knownCharacters[currentRealm]) do
                table.insert(alts, altName)
            end
            table.sort(alts)
            for _, altName in ipairs(alts) do
                tryAdd(altName, "Alt")
            end
        end

        local acFunc = (C_AutoComplete and C_AutoComplete.GetAutoCompleteResults) or GetAutoCompleteResults
        if lowerPrefix ~= "" and acFunc then
            local mailParams = (AUTOCOMPLETE_LIST and AUTOCOMPLETE_LIST.MAIL)
                or (SendMailNameEditBox and SendMailNameEditBox.autoCompleteParams)
            local includeMask = (mailParams and mailParams.include) or AUTOCOMPLETE_FLAG_ALL or 0xFFFFFFFF
            local excludeMask = (mailParams and mailParams.exclude) or AUTOCOMPLETE_FLAG_NONE or 0

            local function parseACResults(ok, r1, r2, r3, r4, r5, r6, r7, r8)
                if not ok or r1 == nil then return 0 end
                local added = 0
                if type(r1) == "table" then
                    for _, entry in ipairs(r1) do
                        if type(entry) == "table" and entry.name then
                            tryAdd(entry.name, "")
                            added = added + 1
                        elseif type(entry) == "string" then
                            tryAdd(entry, "")
                            added = added + 1
                        end
                    end
                else
                    for _, candidate in ipairs({ r1, r2, r3, r4, r5, r6, r7, r8 }) do
                        if type(candidate) == "string" then
                            tryAdd(candidate, "")
                            added = added + 1
                        end
                    end
                end
                return added
            end

            local added = parseACResults(pcall(acFunc, prefix, MAX_SUGGESTIONS, #prefix, true, includeMask, excludeMask))
            if added == 0 then
                parseACResults(pcall(acFunc, prefix, includeMask, excludeMask, MAX_SUGGESTIONS, #prefix))
            end
        end

        if #results < MAX_SUGGESTIONS and C_FriendList and C_FriendList.GetNumFriends then
            local ok, numFriends = pcall(C_FriendList.GetNumFriends)
            if ok and numFriends then
                for i = 1, numFriends do
                    local okInfo, info = pcall(C_FriendList.GetFriendInfoByIndex, i)
                    if okInfo and info and info.name then
                        tryAdd(info.name, "Friend")
                    end
                end
            end
        end

        if #results < MAX_SUGGESTIONS and GetNumGuildMembers and GetGuildRosterInfo then
            local ok, totalGuild = pcall(GetNumGuildMembers)
            if ok and totalGuild and totalGuild > 0 then
                for i = 1, totalGuild do
                    local okInfo, memberName = pcall(GetGuildRosterInfo, i)
                    if okInfo and memberName then
                        tryAdd(memberName, "Guild")
                    end
                    if #results >= MAX_SUGGESTIONS then break end
                end
            end
        end

        return results
    end

    local function renderAutoComplete()
        if #acSuggestions == 0 then
            acDropdown:Hide()
            return
        end
        if acSelectedIndex < 1 then
            acSelectedIndex = #acSuggestions
        elseif acSelectedIndex > #acSuggestions then
            acSelectedIndex = 1
        end

        for i = 1, MAX_SUGGESTIONS do
            local btn = acButtons[i]
            local item = acSuggestions[i]
            if item then
                btn.suggestionName = item.name
                btn.nameFS:SetText(item.name)
                btn.tagFS:SetText(item.tag or "")
                if i == acSelectedIndex then btn.selTex:Show() else btn.selTex:Hide() end
                btn:Show()
            else
                btn.suggestionName = nil
                btn:Hide()
            end
        end

        acDropdown:SetHeight(12 + #acSuggestions * 20)
        acDropdown:Show()
    end

    local function refreshAutoComplete(prefix, allowInline)
        acSuggestions = collectMailSuggestions(prefix)
        acSelectedIndex = 1
        local trimmed = (prefix or ""):match("^%s*(.-)%s*$")
        if #acSuggestions == 1 and string.lower(acSuggestions[1].name) == string.lower(trimmed) then
            acDropdown:Hide()
            return
        end
        if allowInline and #trimmed > 0 and acSuggestions[1] then
            local match = acSuggestions[1].name
            if #match > #trimmed and string.lower(match:sub(1, #trimmed)) == string.lower(trimmed) then
                syncingRecipientText = true
                recipientBox:SetText(match)
                recipientBox:SetCursorPosition(#trimmed)
                recipientBox:HighlightText(#trimmed, #match)
                syncingRecipientText = false
                ns.GetDB().mailRecipient = match
                updateSendMailButtonState()
            end
        end
        renderAutoComplete()
    end

    recipientBox:SetScript("OnTextChanged", function(self, userInput)
        if syncingRecipientText then return end
        local text = self:GetText() or ""
        local typingForward = userInput and (#text > lastTypedLength)
        lastTypedLength = #text
        ns.GetDB().mailRecipient = text
        updateSendMailButtonState()
        if self:HasFocus() then
            refreshAutoComplete(text, typingForward)
        end
    end)
    recipientBox:SetScript("OnEditFocusGained", function(self)
        local text = self:GetText() or ""
        lastTypedLength = #text
        refreshAutoComplete(text, false)
    end)
    recipientBox:SetScript("OnTabPressed", function()
        if acDropdown:IsShown() and #acSuggestions > 0 then
            acSelectedIndex = (acSelectedIndex % #acSuggestions) + 1
            renderAutoComplete()
        end
    end)
    recipientBox:SetScript("OnKeyDown", function(self, key)
        if not acDropdown:IsShown() or #acSuggestions == 0 then
            if key == "DOWN" then
                refreshAutoComplete(self:GetText() or "", false)
            end
            return
        end
        if key == "DOWN" then
            acSelectedIndex = (acSelectedIndex % #acSuggestions) + 1
            renderAutoComplete()
        elseif key == "UP" then
            acSelectedIndex = acSelectedIndex - 1
            if acSelectedIndex < 1 then acSelectedIndex = #acSuggestions end
            renderAutoComplete()
        end
    end)
    recipientBox:SetScript("OnEnterPressed", function(self)
        if acDropdown:IsShown() and acSuggestions[acSelectedIndex] then
            applySuggestion(acSuggestions[acSelectedIndex].name)
            return
        end
        ns.GetDB().mailRecipient = self:GetText() or ""
        acDropdown:Hide()
        self:ClearFocus()
        UI.Refresh()
    end)
    recipientBox:SetScript("OnEscapePressed", function(self)
        if acDropdown:IsShown() then
            acDropdown:Hide()
            return
        end
        self:ClearFocus()
    end)
    recipientBox:SetScript("OnEditFocusLost", function(self)
        ns.GetDB().mailRecipient = self:GetText() or ""
        updateSendMailButtonState()
        if C_Timer and C_Timer.After then
            C_Timer.After(0.12, function()
                if not recipientBox:HasFocus() then
                    acDropdown:Hide()
                end
            end)
        else
            acDropdown:Hide()
        end
    end)
    mailBar:HookScript("OnHide", function()
        acDropdown:Hide()
    end)
    f.recipientBox = recipientBox

    local mailSelectAllBtn = CreateFrame("Button", nil, mailBar, "UIPanelButtonTemplate")
    mailSelectAllBtn:SetSize(70, 22)
    mailSelectAllBtn:SetPoint("LEFT", recipientBox, "RIGHT", 8, 0)
    mailSelectAllBtn:SetText("Select All")
    mailSelectAllBtn:SetScript("OnClick", function()
        local results = Scanner.ScanBags()
        if activeTab == "boeItems" then
            for _, entry in ipairs(results.boeItems or {}) do
                selectedBoE[entry.slotKey] = entry.itemID
            end
        elseif activeTab == "suggestSet" then
            local suggested = ns.Evaluator and ns.Evaluator.BuildSuggestedSet(results.specProfile) or nil
            for _, entry in ipairs((suggested and suggested.rows) or {}) do
                if entry.slotKey and entry.itemID then
                    selectedForSale.suggestSet[entry.slotKey] = entry.itemID
                end
            end
        elseif selectedForSale[activeTab] then
            for _, entry in ipairs(results[activeTab] or {}) do
                if isSelectableForTab(activeTab, entry) then
                    selectedForSale[activeTab][entry.slotKey] = entry.itemID
                end
            end
        end
        UI.Refresh()
    end)
    f.mailSelectAllBtn = mailSelectAllBtn

    local mailClearBtn = CreateFrame("Button", nil, mailBar, "UIPanelButtonTemplate")
    mailClearBtn:SetSize(54, 22)
    mailClearBtn:SetPoint("LEFT", mailSelectAllBtn, "RIGHT", 4, 0)
    mailClearBtn:SetText("Clear")
    mailClearBtn:SetScript("OnClick", function()
        if activeTab == "boeItems" then
            selectedBoE = {}
        elseif selectedForSale[activeTab] then
            selectedForSale[activeTab] = {}
        end
        UI.Refresh()
    end)
    f.mailClearBtn = mailClearBtn

    local sendMailBtn = CreateFrame("Button", nil, mailBar, "UIPanelButtonTemplate")
    sendMailBtn:SetSize(96, 22)
    sendMailBtn:SetPoint("RIGHT", mailBar, "RIGHT", -8, 0)
    sendMailBtn:SetText("Send Mail")
    sendMailBtn:SetScript("OnClick", UI.SendSelectedBoE)
    f.sendMailBtn = sendMailBtn

    local attachMailBtn = CreateFrame("Button", nil, mailBar, "UIPanelButtonTemplate")
    attachMailBtn:SetSize(96, 22)
    attachMailBtn:SetPoint("RIGHT", sendMailBtn, "LEFT", -6, 0)
    attachMailBtn:SetText("Attach Only")
    attachMailBtn:SetScript("OnClick", UI.AttachSelectedBoE)
    f.attachMailBtn = attachMailBtn

    -- Context Bar 3: Suggest Set Bar
    local suggestBar = CreateFrame("Frame", nil, contentPanel, BackdropTemplateMixin and "BackdropTemplate" or nil)
    suggestBar:SetPoint("TOPLEFT", contentPanel, "TOPLEFT", 12, -52)
    suggestBar:SetPoint("TOPRIGHT", contentPanel, "TOPRIGHT", -12, -52)
    suggestBar:SetHeight(34)
    createPanelBackdrop(suggestBar, 0.08, 0.14, 0.16, 0.9, 8)
    suggestBar:Hide()
    f.suggestBar = suggestBar

    local saveSetBtn = CreateFrame("Button", nil, suggestBar, "UIPanelButtonTemplate")
    saveSetBtn:SetSize(106, 22)
    saveSetBtn:SetPoint("RIGHT", suggestBar, "RIGHT", -8, 0)
    saveSetBtn:SetText("Equip & Save")
    saveSetBtn:SetScript("OnClick", function()
        UI.EquipSuggestedSet(true)
    end)
    f.saveSetBtn = saveSetBtn

    local equipSetBtn = CreateFrame("Button", nil, suggestBar, "UIPanelButtonTemplate")
    equipSetBtn:SetSize(96, 22)
    equipSetBtn:SetPoint("RIGHT", saveSetBtn, "LEFT", -6, 0)
    equipSetBtn:SetText("Equip Swaps")
    equipSetBtn:SetScript("OnClick", function()
        UI.EquipSuggestedSet(false)
    end)
    f.equipSetBtn = equipSetBtn

    local suggestSummary = suggestBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    suggestSummary:SetPoint("LEFT", suggestBar, "LEFT", 10, 0)
    suggestSummary:SetPoint("RIGHT", equipSetBtn, "LEFT", -8, 0)
    suggestSummary:SetJustifyH("LEFT")
    suggestSummary:SetWordWrap(false)
    f.suggestSummary = suggestSummary

    -- Context Bar 4: Bank Transfer Bar
    local bankBar = CreateFrame("Frame", nil, contentPanel, BackdropTemplateMixin and "BackdropTemplate" or nil)
    bankBar:SetPoint("TOPLEFT", contentPanel, "TOPLEFT", 12, -52)
    bankBar:SetPoint("TOPRIGHT", contentPanel, "TOPRIGHT", -12, -52)
    bankBar:SetHeight(34)
    createPanelBackdrop(bankBar, 0.09, 0.13, 0.18, 0.9, 8)
    bankBar:Hide()
    f.bankBar = bankBar

    local bankToBankBtn = CreateFrame("Button", nil, bankBar, "UIPanelButtonTemplate")
    bankToBankBtn:SetSize(104, 22)
    bankToBankBtn:SetPoint("LEFT", bankBar, "LEFT", 8, 0)
    bankToBankBtn:SetText("Bags -> Bank")
    bankToBankBtn:SetScript("OnClick", function()
        bankMode = "toBank"
        UI.Refresh()
    end)
    f.bankToBankBtn = bankToBankBtn

    local bankToBagsBtn = CreateFrame("Button", nil, bankBar, "UIPanelButtonTemplate")
    bankToBagsBtn:SetSize(104, 22)
    bankToBagsBtn:SetPoint("LEFT", bankToBankBtn, "RIGHT", 6, 0)
    bankToBagsBtn:SetText("Bank -> Bags")
    bankToBagsBtn:SetScript("OnClick", function()
        bankMode = "toBags"
        UI.Refresh()
    end)
    f.bankToBagsBtn = bankToBagsBtn

    local bankSelectAllBtn = CreateFrame("Button", nil, bankBar, "UIPanelButtonTemplate")
    bankSelectAllBtn:SetSize(74, 22)
    bankSelectAllBtn:SetPoint("LEFT", bankToBagsBtn, "RIGHT", 12, 0)
    bankSelectAllBtn:SetText("Select All")
    bankSelectAllBtn:SetScript("OnClick", function()
        local bagIndices = (bankMode == "toBank") and Compat.GetPlayerBagIndices()
            or (ns.isAtBank and Compat.GetBankBagIndices() or {})
        local items = Scanner.ScanContainers(bagIndices)
        for _, entry in ipairs(items) do
            selectedBank[bankMode][entry.slotKey] = entry.itemID
        end
        UI.Refresh()
    end)

    local bankClearBtn = CreateFrame("Button", nil, bankBar, "UIPanelButtonTemplate")
    bankClearBtn:SetSize(54, 22)
    bankClearBtn:SetPoint("LEFT", bankSelectAllBtn, "RIGHT", 6, 0)
    bankClearBtn:SetText("Clear")
    bankClearBtn:SetScript("OnClick", function()
        selectedBank[bankMode] = {}
        UI.Refresh()
    end)

    local bankSortBtn = CreateFrame("Button", nil, bankBar, "UIPanelButtonTemplate")
    bankSortBtn:SetSize(102, 22)
    bankSortBtn:SetPoint("RIGHT", bankBar, "RIGHT", -8, 0)
    bankSortBtn:SetText("Sort: Value v")
    bankSortBtn:SetScript("OnClick", function(self)
        UI.ToggleSortMenu(self)
    end)
    bankBar:HookScript("OnHide", function()
        if UI.HideSortMenu then
            UI.HideSortMenu()
        end
    end)
    f.bankSortBtn = bankSortBtn

    local bankSortNowBtn = CreateFrame("Button", nil, bankBar, "UIPanelButtonTemplate")
    bankSortNowBtn:SetSize(80, 22)
    bankSortNowBtn:SetPoint("RIGHT", bankSortBtn, "LEFT", -6, 0)
    bankSortNowBtn:SetText("Sort Bank")
    bankSortNowBtn:SetScript("OnClick", function()
        if not ns.isAtBank then
            ns.Print("Open your Bank first to sort bank bags.")
            return
        end
        local ok, err = Compat.SortBankBags(UI.Refresh)
        if ok then
            ns.Print("Sorting Bank bags...")
        elseif err == "combat" then
            ns.Print("Cannot sort bank bags while in combat.")
        end
    end)
    bankSortNowBtn:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("Sort Bank", 1, 1, 1)
            GameTooltip:AddLine("Restack and organize all items in your Bank bags.", 0.85, 0.85, 0.85, true)
            GameTooltip:Show()
        end
    end)
    bankSortNowBtn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    f.bankSortNowBtn = bankSortNowBtn

    -- Column Header Strip
    local colHeader = CreateFrame("Frame", nil, contentPanel)
    colHeader:SetHeight(18)
    local colItem = colHeader:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    colItem:SetPoint("LEFT", colHeader, "LEFT", 12, 0)
    colItem:SetText("ITEM & DETAILS")

    local colRank = colHeader:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    colRank:SetPoint("RIGHT", colHeader, "RIGHT", -302, 0)
    colRank:SetText("RANK")

    local colVal = colHeader:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    colVal:SetPoint("RIGHT", colHeader, "RIGHT", -208, 0)
    colVal:SetText("VALUE")

    local colAct = colHeader:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    colAct:SetPoint("RIGHT", colHeader, "RIGHT", -60, 0)
    colAct:SetText("ACTION")
    f.colHeader = colHeader

    -- Scrollable Item List Container
    local listContainer = CreateFrame("Frame", nil, contentPanel, BackdropTemplateMixin and "BackdropTemplate" or nil)
    listContainer:SetPoint("TOPLEFT", contentPanel, "TOPLEFT", 12, -112)
    listContainer:SetPoint("BOTTOMRIGHT", contentPanel, "BOTTOMRIGHT", -12, 46)
    createPanelBackdrop(listContainer, 0.04, 0.05, 0.07, 0.92, 8)
    f.listContainer = listContainer

    local scrollFrame = CreateFrame("ScrollFrame", "ForeverBagSweepScrollFrame", listContainer, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", listContainer, "TOPLEFT", 5, -5)
    scrollFrame:SetPoint("BOTTOMRIGHT", listContainer, "BOTTOMRIGHT", -25, 5)
    f.scrollFrame = scrollFrame

    local scrollChild = CreateFrame("Frame", nil, scrollFrame)
    scrollChild:SetSize(FRAME_WIDTH - SIDEBAR_WIDTH - 92, 1)
    scrollFrame:SetScrollChild(scrollChild)
    f.scrollChild = scrollChild

    local emptyText = listContainer:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyText:SetPoint("CENTER", listContainer, "CENTER", 0, 0)
    emptyText:Hide()
    f.emptyText = emptyText

    -- Footer Action Bar
    local footerBar = CreateFrame("Frame", nil, contentPanel, BackdropTemplateMixin and "BackdropTemplate" or nil)
    footerBar:SetPoint("BOTTOMLEFT", contentPanel, "BOTTOMLEFT", 12, 8)
    footerBar:SetPoint("BOTTOMRIGHT", contentPanel, "BOTTOMRIGHT", -12, 8)
    footerBar:SetHeight(34)
    createPanelBackdrop(footerBar, 0.09, 0.11, 0.15, 0.95, 8)
    f.footerBar = footerBar

    local totalText = footerBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    totalText:SetPoint("LEFT", footerBar, "LEFT", 12, 0)
    f.totalText = totalText

    local primaryBtn = CreateFrame("Button", nil, footerBar, "UIPanelButtonTemplate")
    primaryBtn:SetSize(150, 22)
    primaryBtn:SetPoint("RIGHT", footerBar, "RIGHT", -10, 0)
    primaryBtn:SetText("Sell All")
    primaryBtn:Hide()
    f.primaryBtn = primaryBtn

    local rescanBtn = CreateFrame("Button", nil, footerBar, "UIPanelButtonTemplate")
    rescanBtn:SetSize(72, 22)
    rescanBtn:SetPoint("RIGHT", footerBar, "RIGHT", -10, 0)
    rescanBtn:SetText("Rescan")
    rescanBtn:SetScript("OnClick", UI.Refresh)
    f.rescanBtn = rescanBtn

    local sortBagsBtn = CreateFrame("Button", nil, footerBar, "UIPanelButtonTemplate")
    sortBagsBtn:SetSize(82, 22)
    sortBagsBtn:SetPoint("RIGHT", rescanBtn, "LEFT", -6, 0)
    sortBagsBtn:SetText("Sort Bags")
    sortBagsBtn:SetScript("OnClick", function()
        local ok, err
        if activeTab == "bankTransfer" and bankMode == "toBags" then
            if not ns.isAtBank then
                ns.Print("Open your Bank first to sort bank bags.")
                return
            end
            ok, err = Compat.SortBankBags()
            if ok then
                ns.Print("Sorted Bank bags.")
            end
        else
            ok, err = Compat.SortBags()
            if ok then
                ns.Print("Sorted player bags.")
            end
        end
        if not ok then
            if err == "combat" then
                ns.Print("Cannot sort bags while in combat.")
            else
                ns.Print("Bag sorting API is unavailable.")
            end
            return
        end
        if C_Timer and C_Timer.After then
            C_Timer.After(0.4, UI.Refresh)
        else
            UI.Refresh()
        end
    end)
    sortBagsBtn:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            if activeTab == "bankTransfer" and bankMode == "toBags" then
                GameTooltip:SetText("Sort Bank", 1, 1, 1)
                GameTooltip:AddLine("Restack and sort all items in your Bank bags.", 0.85, 0.85, 0.85, true)
            else
                GameTooltip:SetText("Sort Bags", 1, 1, 1)
                GameTooltip:AddLine("Restack and organize all items in your player bags.", 0.85, 0.85, 0.85, true)
            end
            GameTooltip:Show()
        end
    end)
    sortBagsBtn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)
    f.sortBagsBtn = sortBagsBtn

    totalText:SetPoint("RIGHT", sortBagsBtn, "LEFT", -8, 0)
    totalText:SetJustifyH("LEFT")
    totalText:SetWordWrap(false)

    -- Dedicated Settings Panel (replaces cramped bottom checkboxes)
    local settingsPanel = CreateFrame("Frame", nil, contentPanel, BackdropTemplateMixin and "BackdropTemplate" or nil)
    settingsPanel:SetPoint("TOPLEFT", contentPanel, "TOPLEFT", 12, -52)
    settingsPanel:SetPoint("BOTTOMRIGHT", contentPanel, "BOTTOMRIGHT", -12, 12)
    createPanelBackdrop(settingsPanel, 0.05, 0.06, 0.09, 0.92, 8)
    settingsPanel:Hide()

    settingsPanel.boeCheck = createSettingRow(
        settingsPanel, -14,
        "Include BoE Gear in Sell Gear",
        "When enabled, unbound Bind-on-Equip gear (not in any set) also appears in Sell Gear.",
        function(val) ns.GetDB().includeBoE = val end
    )
    settingsPanel.consumablesCheck = createSettingRow(
        settingsPanel, -62,
        "Flag Outdated Consumables",
        "List low-level food, drink, and potions (15+ levels below your level) in Unneeded.",
        function(val) ns.GetDB().includeOldConsumables = val end
    )
    settingsPanel.autoVendorCheck = createSettingRow(
        settingsPanel, -110,
        "Auto-Open at Vendor",
        "Automatically open ForeverBagSweep when talking to a merchant if sellable items exist.",
        function(val) ns.GetDB().autoOpenAtVendor = val end
    )
    settingsPanel.autoMailCheck = createSettingRow(
        settingsPanel, -158,
        "Auto-Open at Mailbox",
        "Automatically open to Mail BoE (or Reagents) when visiting a mailbox.",
        function(val) ns.GetDB().autoOpenAtMailbox = val end
    )
    settingsPanel.minimapCheck = createSettingRow(
        settingsPanel, -206,
        "Show Minimap Icon",
        "Display a draggable bag icon on the minimap to open ForeverBagSweep anytime.",
        function(val)
            ns.GetDB().showMinimapButton = val
            UI.UpdateMinimapButton()
        end
    )
    settingsPanel.charSlotsCheck = createSettingRow(
        settingsPanel, -254,
        "Character View Slot Equip Options",
        "Show equippable bag count badges, hover flyouts, and the Spec & Stat Priority bar on your Character sheet.",
        function(val)
            ns.GetDB().showCharacterSlotOptions = val
            if ns.CharacterSlots then
                ns.CharacterSlots.Refresh()
            end
        end
    )

    -- Max Sellable Gear Quality selector inside Settings
    local qualLabel = settingsPanel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    qualLabel:SetPoint("TOPLEFT", settingsPanel, "TOPLEFT", 16, -310)
    qualLabel:SetText("Maximum Gear Quality Suggested for Sale:")

    settingsPanel.qualityButtons = {}
    local qualDefs = {
        { q = 0, label = "|cff9d9d9dPoor|r" },
        { q = 1, label = "|cffffffffCommon|r" },
        { q = 2, label = "|cff1eff00Uncommon|r" },
        { q = 3, label = "|cff0070ddRare|r" },
        { q = 4, label = "|cffa335eeEpic|r" },
    }
    for i, qd in ipairs(qualDefs) do
        local qb = CreateFrame("Button", nil, settingsPanel, "UIPanelButtonTemplate")
        qb:SetSize(88, 22)
        qb:SetPoint("TOPLEFT", settingsPanel, "TOPLEFT", 16 + (i - 1) * 94, -332)
        qb:SetText(qd.label)
        qb:SetScript("OnClick", function()
            ns.GetDB().maxSellQuality = qd.q
            UI.Refresh()
        end)
        settingsPanel.qualityButtons[qd.q] = qb
    end

    local resetBtn = CreateFrame("Button", nil, settingsPanel, "UIPanelButtonTemplate")
    resetBtn:SetSize(185, 24)
    resetBtn:SetPoint("BOTTOMLEFT", settingsPanel, "BOTTOMLEFT", 16, 14)
    resetBtn:SetText("Reset Settings & Lists")
    resetBtn:SetScript("OnClick", function()
        ForeverBagSweepDB = nil
        ns.GetDB()
        UI.UpdateMinimapButton()
        if ns.CharacterSlots then
            ns.CharacterSlots.Refresh()
        end
        ns.Print("Settings and custom lists reset to defaults.")
        UI.Refresh()
    end)

    f.settingsPanel = settingsPanel

    f:HookScript("OnHide", function()
        acDropdown:Hide()
        armedMultiDeleteTab = nil
        if UI.HideSpecMenu then UI.HideSpecMenu() end
        if UI.HideSortMenu then UI.HideSortMenu() end
    end)

    mainFrame = f
    return f
end

function UI.Show(tabKey)
    local f = UI.Init()
    if tabKey then
        activeTab = tabKey
    end
    f:Show()
    UI.Refresh()
end

function UI.Toggle()
    local f = UI.Init()
    if f:IsShown() then
        f:Hide()
    else
        f:Show()
        UI.Refresh()
    end
end

function UI.IsShown()
    return mainFrame and mainFrame:IsShown() or false
end

-- Reusable Spec Selector dropdown (used in main header and Character View)
local specMenuFrame = nil
local specMenuButtons = {}
local specMenuAnchor = nil

local function hideSpecMenu()
    if specMenuFrame then
        specMenuFrame:Hide()
    end
    specMenuAnchor = nil
end

UI.HideSpecMenu = hideSpecMenu

function UI.ToggleSpecMenu(anchorFrame)
    if not ns.Evaluator then
        return
    end
    if specMenuFrame and specMenuFrame:IsShown() and specMenuAnchor == anchorFrame then
        hideSpecMenu()
        return
    end
    if not specMenuFrame then
        local m = CreateFrame("Frame", "ForeverBagSweepSpecMenu", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
        m:SetFrameStrata("TOOLTIP")
        m:SetWidth(280)
        m:SetClampedToScreen(true)
        m:EnableMouse(true)
        createPanelBackdrop(m, 0.06, 0.07, 0.10, 0.98, 10)
        m:Hide()
        specMenuFrame = m
    end

    local choices = ns.Evaluator.GetClassSpecChoices()
    local currentManual = ns.Evaluator.GetManualSpecOverride()
    local items = {
        { name = nil, label = "Auto-Detect (from Talents)", priority = "Uses your active talent tree" },
    }
    for _, c in ipairs(choices) do
        table.insert(items, { name = c.name, label = c.name, priority = c.priority })
    end

    for i = 1, #specMenuButtons do
        specMenuButtons[i]:Hide()
    end

    local rowH = 30
    for i, item in ipairs(items) do
        local btn = specMenuButtons[i]
        if not btn then
            btn = CreateFrame("Button", nil, specMenuFrame)
            btn:SetHeight(rowH)

            local sel = btn:CreateTexture(nil, "BACKGROUND")
            sel:SetAllPoints(btn)
            sel:SetColorTexture(0.15, 0.45, 0.65, 0.45)
            sel:Hide()
            btn.sel = sel

            local hl = btn:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints(btn)
            hl:SetColorTexture(1, 1, 1, 0.12)

            local titleFS = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            titleFS:SetPoint("TOPLEFT", btn, "TOPLEFT", 8, -3)
            titleFS:SetPoint("RIGHT", btn, "RIGHT", -8, 0)
            titleFS:SetJustifyH("LEFT")
            btn.titleFS = titleFS

            local subFS = btn:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            subFS:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 8, 3)
            subFS:SetPoint("RIGHT", btn, "RIGHT", -8, 0)
            subFS:SetJustifyH("LEFT")
            subFS:SetWordWrap(false)
            btn.subFS = subFS

            specMenuButtons[i] = btn
        end

        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", specMenuFrame, "TOPLEFT", 6, -6 - (i - 1) * rowH)
        btn:SetPoint("TOPRIGHT", specMenuFrame, "TOPRIGHT", -6, -6 - (i - 1) * rowH)

        local isSelected = (item.name == nil and not currentManual)
            or (item.name and currentManual and string.lower(item.name) == string.lower(currentManual))

        btn.titleFS:SetText((isSelected and "|cff33ff66* " or "") .. item.label .. (isSelected and "|r" or ""))
        btn.subFS:SetText(item.priority or "")
        if isSelected then btn.sel:Show() else btn.sel:Hide() end

        btn:SetScript("OnClick", function()
            ns.Evaluator.SetManualSpecOverride(item.name)
            hideSpecMenu()
            local profile = ns.Evaluator.GetPlayerSpecProfile()
            ns.Print(string.format("Spec set to |cff00ccff%s|r (%s).", profile.label, profile.priority))
            UI.Refresh()
            if ns.CharacterSlots then
                ns.CharacterSlots.Refresh()
            end
        end)

        btn:Show()
    end

    specMenuFrame:SetHeight(12 + #items * rowH)
    specMenuFrame:ClearAllPoints()
    specMenuFrame:SetPoint("TOPRIGHT", anchorFrame, "BOTTOMRIGHT", 0, -2)
    specMenuAnchor = anchorFrame
    specMenuFrame:Show()
end

-- Sort Mode dropdown menu (Value / Name / Type)
local sortMenuFrame = nil
local sortMenuButtons = {}

local SORT_OPTIONS = {
    { key = "value", label = "Value", desc = "Highest vendor gold first" },
    { key = "name",  label = "Name",  desc = "Alphabetical (A to Z)" },
    { key = "type",  label = "Type",  desc = "Grouped by category (Herb, Metal & Stone, Cloth, etc.)" },
}

local function hideSortMenu()
    if sortMenuFrame then
        sortMenuFrame:Hide()
    end
end

UI.HideSortMenu = hideSortMenu

function UI.ToggleSortMenu(anchorFrame)
    if sortMenuFrame and sortMenuFrame:IsShown() then
        hideSortMenu()
        return
    end
    if not sortMenuFrame then
        local m = CreateFrame("Frame", "ForeverBagSweepSortMenu", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
        m:SetFrameStrata("TOOLTIP")
        m:SetWidth(250)
        m:SetClampedToScreen(true)
        m:EnableMouse(true)
        createPanelBackdrop(m, 0.06, 0.07, 0.10, 0.98, 10)
        m:Hide()
        sortMenuFrame = m
    end

    local currentMode = (ns.GetDB().sortMode or "value")
    local rowH = 30

    for i, opt in ipairs(SORT_OPTIONS) do
        local btn = sortMenuButtons[i]
        if not btn then
            btn = CreateFrame("Button", nil, sortMenuFrame)
            btn:SetHeight(rowH)

            local sel = btn:CreateTexture(nil, "BACKGROUND")
            sel:SetAllPoints(btn)
            sel:SetColorTexture(0.15, 0.45, 0.65, 0.45)
            sel:Hide()
            btn.sel = sel

            local hl = btn:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints(btn)
            hl:SetColorTexture(1, 1, 1, 0.12)

            local titleFS = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            titleFS:SetPoint("TOPLEFT", btn, "TOPLEFT", 8, -3)
            titleFS:SetPoint("RIGHT", btn, "RIGHT", -8, 0)
            titleFS:SetJustifyH("LEFT")
            btn.titleFS = titleFS

            local subFS = btn:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
            subFS:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 8, 3)
            subFS:SetPoint("RIGHT", btn, "RIGHT", -8, 0)
            subFS:SetJustifyH("LEFT")
            subFS:SetWordWrap(false)
            btn.subFS = subFS

            sortMenuButtons[i] = btn
        end

        btn:ClearAllPoints()
        btn:SetPoint("TOPLEFT", sortMenuFrame, "TOPLEFT", 6, -6 - (i - 1) * rowH)
        btn:SetPoint("TOPRIGHT", sortMenuFrame, "TOPRIGHT", -6, -6 - (i - 1) * rowH)

        local isSelected = (currentMode == opt.key)
        btn.titleFS:SetText((isSelected and "|cff33ff66* " or "") .. opt.label .. (isSelected and "|r" or ""))
        btn.subFS:SetText(opt.desc)
        if isSelected then btn.sel:Show() else btn.sel:Hide() end

        btn:SetScript("OnClick", function()
            ns.GetDB().sortMode = opt.key
            hideSortMenu()
            UI.Refresh()
        end)

        btn:Show()
    end

    sortMenuFrame:SetHeight(12 + #SORT_OPTIONS * rowH)
    sortMenuFrame:ClearAllPoints()
    sortMenuFrame:SetPoint("TOPRIGHT", anchorFrame, "BOTTOMRIGHT", 0, -2)
    sortMenuFrame:Show()
end

-- Minimap button
local minimapBtn = nil

local function positionMinimapButton(btn, angleDeg)
    local rad = math.rad(angleDeg or 225)
    local radius = 80
    if Minimap and Minimap.GetWidth then
        radius = (Minimap:GetWidth() / 2) + 8
    end
    local x = math.cos(rad) * radius
    local y = math.sin(rad) * radius
    btn:ClearAllPoints()
    btn:SetPoint("CENTER", Minimap, "CENTER", x, y)
end

function UI.UpdateMinimapButton()
    if not minimapBtn then
        return
    end
    local db = ns.GetDB()
    if db.showMinimapButton then
        positionMinimapButton(minimapBtn, db.minimapAngle or 225)
        minimapBtn:Show()
    else
        minimapBtn:Hide()
    end
end

function UI.InitMinimapButton()
    if minimapBtn or not Minimap then
        UI.UpdateMinimapButton()
        return minimapBtn
    end

    local btn = CreateFrame("Button", "ForeverBagSweepMinimapButton", Minimap)
    btn:SetSize(31, 31)
    btn:SetFrameStrata("MEDIUM")
    btn:SetFrameLevel(8)
    btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    btn:RegisterForDrag("LeftButton")
    btn:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
    bg:SetSize(20, 20)
    bg:SetPoint("CENTER", btn, "CENTER", 0, 0)

    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_08")
    icon:SetSize(18, 18)
    icon:SetPoint("CENTER", btn, "CENTER", 0, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)

    local border = btn:CreateTexture(nil, "OVERLAY")
    border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
    border:SetSize(53, 53)
    border:SetPoint("TOPLEFT", btn, "TOPLEFT", 0, 0)

    btn:SetScript("OnClick", function(_, mouseButton)
        if mouseButton == "RightButton" then
            if ns.PrintChatReport then
                ns.PrintChatReport()
            end
        else
            UI.Toggle()
        end
    end)

    btn:SetScript("OnDragStart", function(self)
        self:SetScript("OnUpdate", function()
            local mx, my = Minimap:GetCenter()
            local cx, cy = GetCursorPosition()
            local scale = Minimap:GetEffectiveScale()
            if mx and my and cx and cy and scale and scale > 0 then
                local angle = math.deg(math.atan2((cy / scale) - my, (cx / scale) - mx))
                ns.GetDB().minimapAngle = angle
                positionMinimapButton(self, angle)
            end
        end)
    end)

    btn:SetScript("OnDragStop", function(self)
        self:SetScript("OnUpdate", nil)
    end)

    btn:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_LEFT")
            GameTooltip:SetText("ForeverBagSweep", 0, 0.8, 1)
            GameTooltip:AddLine("Left-Click: Open / Close window", 1, 1, 1)
            GameTooltip:AddLine("Right-Click: Print bag scan to chat", 0.85, 0.85, 0.85)
            GameTooltip:AddLine("Drag: Move around minimap", 0.7, 0.7, 0.7)
            GameTooltip:Show()
        end
    end)

    btn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    minimapBtn = btn
    UI.UpdateMinimapButton()
    return btn
end

-- Direct "Sort Bank" button attached to Blizzard's BankFrame
local bankFrameSortBtn = nil

function UI.InitBankFrameButton()
    if bankFrameSortBtn or not BankFrame then
        return bankFrameSortBtn
    end

    local btn = CreateFrame("Button", "ForeverBagSweepBankSortButton", BankFrame, "UIPanelButtonTemplate")
    btn:SetSize(84, 22)
    btn:SetPoint("TOPRIGHT", BankFrame, "TOPRIGHT", -34, -4)
    btn:SetFrameLevel(BankFrame:GetFrameLevel() + 10)
    btn:SetText("Sort Bank")
    btn:SetScript("OnClick", function()
        local ok, err = Compat.SortBankBags(UI.Refresh)
        if ok then
            ns.Print("Sorting Bank bags...")
        elseif err == "combat" then
            ns.Print("Cannot sort bank bags while in combat.")
        elseif err == "not_at_bank" then
            ns.Print("Open your Bank first to sort bank bags.")
        end
    end)
    btn:SetScript("OnEnter", function(self)
        if GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText("ForeverBagSweep: Sort Bank", 0, 0.8, 1)
            GameTooltip:AddLine("Restack and organize all items in your Bank bags.", 0.9, 0.9, 0.9, true)
            GameTooltip:Show()
        end
    end)
    btn:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
    end)

    bankFrameSortBtn = btn
    return btn
end
