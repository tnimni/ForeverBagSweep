local ADDON_NAME, ns = ...

local Compat = ns.Compat
local Scanner = ns.Scanner
local UI = {}
ns.UI = UI

local FRAME_WIDTH = 740
local FRAME_HEIGHT = 520
local ROW_HEIGHT = 42

local activeTab = "sellEquipment" -- "sellEquipment" | "unneededItems" | "craftingReagents" | "boeItems" | "setEquipment" | "suggestSet" | "bankTransfer"
local mainFrame = nil
local rowPool = {}
local sellingInProgress = false
local mailingInProgress = false
local bankingInProgress = false
local bankMode = "toBank" -- "toBank" (Bags -> Bank) | "toBags" (Bank -> Bags)
local selectedBoE = {} -- [slotKey] = itemID
local selectedForSale = {
    sellEquipment = {},
    unneededItems = {},
    craftingReagents = {},
}
local selectedBank = {
    toBank = {},
    toBags = {},
}
local pendingMailQueue = nil
local pendingMailRecipient = nil
local pendingMailSentTotal = 0
local syncingRecipientText = false

local TAB_DEFS = {
    { key = "sellEquipment",    label = "Sell Gear",   color = { 1.0, 0.82, 0.0 } },
    { key = "unneededItems",    label = "Unneeded",    color = { 0.8, 0.8, 0.8 } },
    { key = "craftingReagents", label = "Reagents",    color = { 0.95, 0.65, 0.2 } },
    { key = "boeItems",         label = "Mail BoE",    color = { 0.65, 0.5, 1.0 } },
    { key = "setEquipment",     label = "Gear Sets",   color = { 0.3, 0.9, 0.4 } },
    { key = "suggestSet",       label = "Suggest Set", color = { 0.2, 0.85, 1.0 } },
    { key = "bankTransfer",     label = "Bank",        color = { 0.35, 0.75, 1.0 } },
}

local function createBackdrop(frame, bgAlpha)
    if BackdropTemplateMixin and not frame.SetBackdrop then
        Mixin(frame, BackdropTemplateMixin)
    end
    if frame.SetBackdrop then
        frame:SetBackdrop({
            bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
            edgeFile = "Interface\\DialogFrame\\UI-DialogBox-Border",
            tile = true,
            tileSize = 32,
            edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        frame:SetBackdropColor(0.06, 0.06, 0.08, bgAlpha or 0.94)
    end
end

local function createRow(parent, index)
    local row = CreateFrame("Frame", nil, parent)
    row:SetHeight(ROW_HEIGHT)
    row:EnableMouse(true)

    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(row)
    if index % 2 == 0 then
        bg:SetColorTexture(1, 1, 1, 0.04)
    else
        bg:SetColorTexture(1, 1, 1, 0.01)
    end
    row.bg = bg

    local highlight = row:CreateTexture(nil, "HIGHLIGHT")
    highlight:SetAllPoints(row)
    highlight:SetColorTexture(1, 1, 1, 0.08)

    local selectCheck = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    selectCheck:SetSize(22, 22)
    selectCheck:SetPoint("LEFT", row, "LEFT", 4, 0)
    selectCheck:Hide()
    row.selectCheck = selectCheck

    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(30, 30)
    icon:SetPoint("LEFT", row, "LEFT", 6, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.icon = icon

    local stackText = row:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    stackText:SetPoint("BOTTOMRIGHT", icon, "BOTTOMRIGHT", -1, 1)
    row.stackText = stackText

    local nameText = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    nameText:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, -1)
    nameText:SetWidth(290)
    nameText:SetJustifyH("LEFT")
    nameText:SetWordWrap(false)
    row.nameText = nameText

    local reasonText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    reasonText:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 8, 1)
    reasonText:SetWidth(290)
    reasonText:SetJustifyH("LEFT")
    reasonText:SetWordWrap(false)
    row.reasonText = reasonText

    local priceText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    priceText:SetPoint("RIGHT", row, "RIGHT", -122, 0)
    priceText:SetWidth(95)
    priceText:SetJustifyH("RIGHT")
    row.priceText = priceText

    local sellBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    sellBtn:SetSize(52, 22)
    sellBtn:SetPoint("RIGHT", row, "RIGHT", -62, 0)
    sellBtn:SetText("Sell")
    row.sellBtn = sellBtn

    local keepBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    keepBtn:SetSize(52, 22)
    keepBtn:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    keepBtn:SetText("Keep")
    row.keepBtn = keepBtn

    local protectedLabel = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    protectedLabel:SetPoint("RIGHT", row, "RIGHT", -10, 0)
    protectedLabel:SetText("|cff4ce666Protected|r")
    protectedLabel:Hide()
    row.protectedLabel = protectedLabel

    row:SetScript("OnEnter", function(self)
        if self.entry and GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            if self.entry.bag ~= nil and self.entry.slot ~= nil and GameTooltip.SetBagItem then
                GameTooltip:SetBagItem(self.entry.bag, self.entry.slot)
            elseif self.entry.invSlot and GameTooltip.SetInventoryItem then
                GameTooltip:SetInventoryItem("player", self.entry.invSlot)
            elseif self.entry.link then
                GameTooltip:SetHyperlink(self.entry.link)
            end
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

-- Safely sells a queue of entries one by one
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

    -- Re-verify item is still in the exact slot and not locked before selling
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

local function isSelectableForTab(tabKey, entry)
    if tabKey == "craftingReagents" then
        return (entry.totalPrice > 0) or (not entry.isBound)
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

function UI.SellActiveTab()
    if sellingInProgress then
        return
    end
    if not ns.isAtMerchant then
        ns.Print("Open a vendor window first to sell items.")
        return
    end
    if activeTab ~= "sellEquipment" and activeTab ~= "unneededItems" and activeTab ~= "craftingReagents" then
        return
    end

    local results = Scanner.ScanBags()
    local list = results[activeTab] or {}
    pruneSelectedForSale(activeTab, list)
    local selected = getSelectedForSaleEntries(activeTab, list)

    local queue = {}
    local skippedUpgrades = 0

    if #selected > 0 then
        -- Sell explicitly selected items
        for _, entry in ipairs(selected) do
            if entry.totalPrice > 0 and not entry.isLocked and not entry.setNames then
                table.insert(queue, entry)
                selectedForSale[activeTab][entry.slotKey] = nil
            end
        end
    else
        -- No items checked: sell all vendorable non-upgrade items in tab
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
        ns.Print(string.format("Skipped %d upgrade item(s) for safety (check its box or use the row Sell button to override).", skippedUpgrades))
    end

    if #queue == 0 then
        ns.Print("No vendorable items to sell in this tab.")
        return
    end

    sellingInProgress = true
    if mainFrame and mainFrame.sellAllBtn then
        mainFrame.sellAllBtn:Disable()
    end
    sellQueue(queue, 1, 0, 0)
end

-- Mail helpers for BoE items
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

local pendingMailLabel = "BoE"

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
        selectedBoE[entry.slotKey] = nil
        if selectedForSale.craftingReagents then
            selectedForSale.craftingReagents[entry.slotKey] = nil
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
    if activeTab == "craftingReagents" then
        pruneSelectedForSale("craftingReagents", results.craftingReagents)
        local raw = getSelectedForSaleEntries("craftingReagents", results.craftingReagents)
        local mailable = {}
        local skippedBound = 0
        for _, entry in ipairs(raw) do
            if entry.isBound then
                skippedBound = skippedBound + 1
            else
                table.insert(mailable, entry)
            end
        end
        return mailable, "reagent", skippedBound
    else
        pruneSelectedBoE(results.boeItems)
        local raw = getSelectedBoEEntries(results.boeItems)
        return raw, "BoE", 0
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
        ns.Print(string.format("Skipped %d soulbound reagent(s) that cannot be mailed.", skippedBound))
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
        ns.Print(string.format("Skipped %d soulbound reagent(s) that cannot be mailed.", skippedBound))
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

-- Equip & Save helpers for Suggested Set tab
local equippingInProgress = false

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

-- Bank transfer helpers (Bags -> Bank and Bank -> Bags)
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
    if mainFrame and mainFrame.bankMoveBtn then
        mainFrame.bankMoveBtn:Disable()
    end
    local modeLabel = (bankMode == "toBank") and "to Bank" or "to Bags"
    moveBankQueue(queue, 1, 0, modeLabel)
end

local function updateTabVisuals(results, suggested)
    if not mainFrame or not mainFrame.tabs then
        return
    end

    local counts = {
        sellEquipment    = #(results.sellEquipment or {}),
        unneededItems    = #(results.unneededItems or {}),
        craftingReagents = #(results.craftingReagents or {}),
        boeItems         = #(results.boeItems or {}),
        setEquipment     = #(results.setEquipment or {}),
        suggestSet       = (suggested and suggested.swapCount) or 0,
    }

    for _, def in ipairs(TAB_DEFS) do
        local btn = mainFrame.tabs[def.key]
        if btn then
            if def.key == "bankTransfer" then
                btn:SetText(def.label)
            elseif def.key == "suggestSet" then
                if counts.suggestSet > 0 then
                    btn:SetText(string.format("%s (%d)", def.label, counts.suggestSet))
                else
                    btn:SetText(def.label)
                end
            else
                btn:SetText(string.format("%s (%d)", def.label, counts[def.key] or 0))
            end
            if activeTab == def.key then
                btn:LockHighlight()
                btn.activeBar:Show()
            else
                btn:UnlockHighlight()
                btn.activeBar:Hide()
            end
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
    updateTabVisuals(results, suggested)

    -- Update vendor / mailbox / bank status banner
    if ns.isAtBank then
        mainFrame.statusText:SetText("|cff55bbffAt Bank - Bank transfer enabled|r")
    elseif ns.isAtMerchant and ns.isAtMailbox then
        mainFrame.statusText:SetText("|cff4ce666At Vendor & Mailbox|r")
    elseif ns.isAtMerchant then
        mainFrame.statusText:SetText("|cff4ce666At Vendor - Selling enabled|r")
    elseif ns.isAtMailbox then
        mainFrame.statusText:SetText("|cff9f80ffAt Mailbox - Mailing enabled|r")
    else
        mainFrame.statusText:SetText("|cff999999Visit a vendor, mailbox, or bank for transfers|r")
    end

    -- Update detected class/talent spec & stat priority line
    if mainFrame.specBtn and mainFrame.specText then
        if results.specProfile then
            local modeSuffix = results.specProfile.isManual and " *" or ""
            mainFrame.specBtn:SetText(results.specProfile.label .. modeSuffix .. " v")
            mainFrame.specText:SetText("|cffaaaaaaPriority:|r " .. results.specProfile.priority)
        else
            mainFrame.specBtn:SetText("Spec: Auto v")
            mainFrame.specText:SetText("")
        end
    end

    -- Show/hide Mail Bar, Sell Selection Bar, Suggest Set Bar, or Bank Bar
    local isSellTab = (activeTab == "sellEquipment" or activeTab == "unneededItems" or activeTab == "craftingReagents")
    local bankItems, bankUncached = nil, 0
    if activeTab == "bankTransfer" then
        mainFrame.mailBar:Hide()
        mainFrame.sellBar:Hide()
        mainFrame.suggestBar:Hide()
        mainFrame.bankBar:Show()
        mainFrame.listContainer:ClearAllPoints()
        mainFrame.listContainer:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 14, -120)
        mainFrame.listContainer:SetPoint("BOTTOMRIGHT", mainFrame, "BOTTOMRIGHT", -14, 78)

        if bankMode == "toBank" then
            mainFrame.bankToBankBtn:LockHighlight()
            mainFrame.bankToBagsBtn:UnlockHighlight()
            bankItems, _, bankUncached = Scanner.ScanContainers(Compat.GetPlayerBagIndices())
        else
            mainFrame.bankToBankBtn:UnlockHighlight()
            mainFrame.bankToBagsBtn:LockHighlight()
            if ns.isAtBank then
                bankItems, _, bankUncached = Scanner.ScanContainers(Compat.GetBankBagIndices())
            else
                bankItems = {}
            end
        end
        pruneSelectedBank(bankMode, bankItems)
    elseif activeTab == "boeItems" then
        mainFrame.mailBar:ClearAllPoints()
        mainFrame.mailBar:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 14, -84)
        mainFrame.mailBar:SetPoint("TOPRIGHT", mainFrame, "TOPRIGHT", -14, -84)
        mainFrame.mailBar:Show()
        mainFrame.mailSelectAllBtn:Show()
        mainFrame.mailClearBtn:Show()
        mainFrame.sellBar:Hide()
        mainFrame.suggestBar:Hide()
        mainFrame.bankBar:Hide()
        mainFrame.listContainer:ClearAllPoints()
        mainFrame.listContainer:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 14, -124)
        mainFrame.listContainer:SetPoint("BOTTOMRIGHT", mainFrame, "BOTTOMRIGHT", -14, 78)

        if not mainFrame.recipientBox:HasFocus() then
            syncingRecipientText = true
            mainFrame.recipientBox:SetText(db.mailRecipient or "")
            syncingRecipientText = false
        end
    elseif activeTab == "craftingReagents" then
        mainFrame.sellBar:Show()
        mainFrame.mailBar:ClearAllPoints()
        mainFrame.mailBar:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 14, -118)
        mainFrame.mailBar:SetPoint("TOPRIGHT", mainFrame, "TOPRIGHT", -14, -118)
        mainFrame.mailBar:Show()
        mainFrame.mailSelectAllBtn:Hide()
        mainFrame.mailClearBtn:Hide()
        mainFrame.suggestBar:Hide()
        mainFrame.bankBar:Hide()
        mainFrame.listContainer:ClearAllPoints()
        mainFrame.listContainer:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 14, -158)
        mainFrame.listContainer:SetPoint("BOTTOMRIGHT", mainFrame, "BOTTOMRIGHT", -14, 78)

        if not mainFrame.recipientBox:HasFocus() then
            syncingRecipientText = true
            mainFrame.recipientBox:SetText(db.mailRecipient or "")
            syncingRecipientText = false
        end
    elseif isSellTab then
        mainFrame.mailBar:Hide()
        mainFrame.sellBar:Show()
        mainFrame.suggestBar:Hide()
        mainFrame.bankBar:Hide()
        mainFrame.listContainer:ClearAllPoints()
        mainFrame.listContainer:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 14, -120)
        mainFrame.listContainer:SetPoint("BOTTOMRIGHT", mainFrame, "BOTTOMRIGHT", -14, 78)
    elseif activeTab == "suggestSet" then
        mainFrame.mailBar:Hide()
        mainFrame.sellBar:Hide()
        mainFrame.suggestBar:Show()
        mainFrame.bankBar:Hide()
        mainFrame.listContainer:ClearAllPoints()
        mainFrame.listContainer:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 14, -120)
        mainFrame.listContainer:SetPoint("BOTTOMRIGHT", mainFrame, "BOTTOMRIGHT", -14, 78)
    else
        mainFrame.mailBar:Hide()
        mainFrame.sellBar:Hide()
        mainFrame.suggestBar:Hide()
        mainFrame.bankBar:Hide()
        mainFrame.listContainer:ClearAllPoints()
        mainFrame.listContainer:SetPoint("TOPLEFT", mainFrame, "TOPLEFT", 14, -86)
        mainFrame.listContainer:SetPoint("BOTTOMRIGHT", mainFrame, "BOTTOMRIGHT", -14, 78)
    end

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
            mainFrame.emptyText:SetText("No non-set equipment suggested to sell.")
        elseif activeTab == "unneededItems" then
            mainFrame.emptyText:SetText("No unneeded bag items found.")
        elseif activeTab == "craftingReagents" then
            mainFrame.emptyText:SetText("No crafting reagents or trade goods found in your bags.")
        elseif activeTab == "boeItems" then
            mainFrame.emptyText:SetText("No unbound BoE items found in your bags.")
        elseif activeTab == "suggestSet" then
            mainFrame.emptyText:SetText("No equippable gear found to suggest for this spec.")
        elseif activeTab == "bankTransfer" then
            if bankMode == "toBags" and not ns.isAtBank then
                mainFrame.emptyText:SetText("Open your Bank to view and withdraw items from your Bank.")
            elseif bankMode == "toBags" then
                mainFrame.emptyText:SetText("Your Bank is currently empty.")
            else
                mainFrame.emptyText:SetText("Your bags are currently empty.")
            end
        else
            mainFrame.emptyText:SetText("No Equipment Manager set items currently in your bags.")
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

            if activeTab == "bankTransfer" then
                row.selectCheck:Show()
                row.selectCheck:Enable()
                row.selectCheck:SetChecked(selectedBank[bankMode][entry.slotKey] == entry.itemID)
                row.selectCheck:SetScript("OnClick", function(self)
                    if self:GetChecked() then
                        selectedBank[bankMode][entry.slotKey] = entry.itemID
                    else
                        selectedBank[bankMode][entry.slotKey] = nil
                    end
                    UI.Refresh()
                end)
                row.icon:ClearAllPoints()
                row.icon:SetPoint("LEFT", row, "LEFT", 30, 0)
                row.nameText:SetWidth(315)
                row.reasonText:SetWidth(315)
            elseif activeTab == "boeItems" then
                row.selectCheck:Show()
                row.selectCheck:Enable()
                row.selectCheck:SetChecked(selectedBoE[entry.slotKey] == entry.itemID)
                row.selectCheck:SetScript("OnClick", function(self)
                    if self:GetChecked() then
                        selectedBoE[entry.slotKey] = entry.itemID
                    else
                        selectedBoE[entry.slotKey] = nil
                    end
                    UI.Refresh()
                end)
                row.icon:ClearAllPoints()
                row.icon:SetPoint("LEFT", row, "LEFT", 30, 0)
                row.nameText:SetWidth(275)
                row.reasonText:SetWidth(275)
            elseif isSellTab then
                if isSelectableForTab(activeTab, entry) then
                    row.selectCheck:Show()
                    row.selectCheck:Enable()
                    row.selectCheck:SetChecked(selectedForSale[activeTab][entry.slotKey] == entry.itemID)
                    row.selectCheck:SetScript("OnClick", function(self)
                        if self:GetChecked() then
                            selectedForSale[activeTab][entry.slotKey] = entry.itemID
                        else
                            selectedForSale[activeTab][entry.slotKey] = nil
                        end
                        UI.Refresh()
                    end)
                else
                    row.selectCheck:Hide()
                end
                row.icon:ClearAllPoints()
                row.icon:SetPoint("LEFT", row, "LEFT", 30, 0)
                row.nameText:SetWidth(275)
                row.reasonText:SetWidth(275)
            else
                row.selectCheck:Hide()
                row.icon:ClearAllPoints()
                row.icon:SetPoint("LEFT", row, "LEFT", 6, 0)
                row.nameText:SetWidth(295)
                row.reasonText:SetWidth(295)
            end

            local isUpgrade = (not entry.isUnusable) and entry.eval and entry.eval.status == "upgrade"
            local isSidegrade = (not entry.isUnusable) and entry.eval and entry.eval.status == "sidegrade"

            row.icon:SetTexture(entry.icon or 134400)
            if entry.isUnusable then
                row.icon:SetVertexColor(1.0, 0.35, 0.35)
                row.bg:SetColorTexture(0.65, 0.12, 0.12, 0.16)
            elseif isUpgrade then
                row.icon:SetVertexColor(1.0, 1.0, 1.0)
                row.bg:SetColorTexture(0.12, 0.55, 0.22, 0.18)
            else
                row.icon:SetVertexColor(1.0, 1.0, 1.0)
                if i % 2 == 0 then
                    row.bg:SetColorTexture(1, 1, 1, 0.04)
                else
                    row.bg:SetColorTexture(1, 1, 1, 0.01)
                end
            end

            if entry.stackCount and entry.stackCount > 1 then
                row.stackText:SetText(tostring(entry.stackCount))
                row.stackText:Show()
            else
                row.stackText:Hide()
            end

            local displayName = entry.link or entry.name
            if entry.isEquippable and entry.ilvl and entry.ilvl > 0 then
                displayName = displayName .. string.format(" |cffaaaaaa(ilvl %d)|r", entry.ilvl)
            end
            if entry.isUnusable then
                displayName = displayName .. " |cffff4040[Can't Use]|r"
            elseif isUpgrade then
                local pct = entry.eval.pctDiff or 0
                if pct > 0 and pct < 100 then
                    displayName = displayName .. string.format(" |cff33ff66[Upgrade +%d%%]|r", pct)
                else
                    displayName = displayName .. " |cff33ff66[Upgrade]|r"
                end
            elseif isSidegrade then
                displayName = displayName .. " |cffffd100[Sidegrade]|r"
            end
            row.nameText:SetText(displayName)

            local unusablePrefix = ""
            if entry.isUnusable then
                if entry.unusableReason and entry.unusableReason ~= "" then
                    unusablePrefix = string.format("|cffff5555Can't use (%s)|r  ", entry.unusableReason)
                else
                    unusablePrefix = "|cffff5555Can't use|r  "
                end
            end

            local reasonColor = "|cffbbbbbb"
            if isUpgrade then
                reasonColor = "|cff66ff88"
            elseif isSidegrade then
                reasonColor = "|cffffdf70"
            end

            if activeTab == "bankTransfer" then
                row.reasonText:SetText("|cffbbbbbb" .. (entry.reason or "") .. "|r")
                row.priceText:SetText(Compat.FormatMoney(entry.totalPrice))
                row.protectedLabel:Hide()
                row.sellBtn:Hide()
                row.keepBtn:SetText(bankMode == "toBank" and "To Bank" or "To Bag")
                row.keepBtn:Show()
                if ns.isAtBank and not entry.isLocked and not bankingInProgress then
                    row.keepBtn:Enable()
                else
                    row.keepBtn:Disable()
                end
                row.keepBtn:SetScript("OnClick", function()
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
                    row.bg:SetColorTexture(0.12, 0.55, 0.22, 0.18)
                end
                row.nameText:SetText(slotTag .. displayName .. swapBadge)
                row.reasonText:SetText((entry.isSwap and "|cff66ff88" or "|cffaaaaaa") .. (entry.reason or "") .. "|r")
                row.priceText:SetText("")
                row.sellBtn:Hide()
                if entry.isSwap then
                    row.protectedLabel:Hide()
                    row.keepBtn:SetText("Equip")
                    row.keepBtn:Show()
                    if equippingInProgress or (InCombatLockdown and InCombatLockdown()) then
                        row.keepBtn:Disable()
                    else
                        row.keepBtn:Enable()
                    end
                    row.keepBtn:SetScript("OnClick", function()
                        equipSingleSuggestedRow(entry, function()
                            if C_Timer and C_Timer.After then
                                C_Timer.After(0.2, UI.Refresh)
                            else
                                UI.Refresh()
                            end
                        end)
                    end)
                else
                    row.keepBtn:Hide()
                    row.protectedLabel:SetText("|cff4ce666Equipped|r")
                    row.protectedLabel:Show()
                end
            elseif activeTab == "setEquipment" then
                row.reasonText:SetText(unusablePrefix .. "|cff4ce666" .. (entry.reason or "In Equipment Set") .. "|r")
                row.priceText:SetText("")
                row.sellBtn:Hide()
                row.keepBtn:Hide()
                row.protectedLabel:SetText("|cff4ce666Protected|r")
                row.protectedLabel:Show()
            elseif activeTab == "boeItems" then
                local boeColor = isUpgrade and "|cff66ff88" or (isSidegrade and "|cffffdf70" or "|cffb59eff")
                row.reasonText:SetText(unusablePrefix .. boeColor .. (entry.reason or "BoE") .. "|r")
                row.priceText:SetText(Compat.FormatMoney(entry.totalPrice))
                row.protectedLabel:Hide()
                row.sellBtn:Hide()
                row.keepBtn:SetText("Keep")
                row.keepBtn:Enable()
                row.keepBtn:Show()

                row.keepBtn:SetScript("OnClick", function()
                    db.keepItems[entry.itemID] = true
                    db.junkItems[entry.itemID] = nil
                    selectedBoE[entry.slotKey] = nil
                    ns.Print("Added " .. (entry.link or entry.name) .. " to your Keep list (protected).")
                    UI.Refresh()
                end)
            else
                row.reasonText:SetText(unusablePrefix .. reasonColor .. (entry.reason or "") .. "|r")
                row.priceText:SetText(Compat.FormatMoney(entry.totalPrice))
                row.protectedLabel:Hide()
                row.sellBtn:Show()
                row.keepBtn:SetText("Keep")
                row.keepBtn:Enable()
                row.keepBtn:Show()

                if ns.isAtMerchant and entry.totalPrice > 0 and not entry.isLocked and not sellingInProgress then
                    row.sellBtn:Enable()
                else
                    row.sellBtn:Disable()
                end

                row.sellBtn:SetScript("OnClick", function()
                    if ns.isAtMerchant and not entry.isLocked then
                        Compat.UseContainerItem(entry.bag, entry.slot)
                        if C_Timer and C_Timer.After then
                            C_Timer.After(0.2, UI.Refresh)
                        else
                            UI.Refresh()
                        end
                    end
                end)

                row.keepBtn:SetScript("OnClick", function()
                    db.keepItems[entry.itemID] = true
                    db.junkItems[entry.itemID] = nil
                    ns.Print("Added " .. (entry.link or entry.name) .. " to your Keep list (protected).")
                    UI.Refresh()
                end)
            end
        end
        scrollChild:SetHeight(#list * ROW_HEIGHT)
    end

    -- Footer totals & action button states
    mainFrame.bankMoveBtn:Hide()
    if activeTab == "bankTransfer" then
        local selected = getSelectedBankEntries(bankMode, list)
        local modeTitle = (bankMode == "toBank") and "Bags -> Bank" or "Bank -> Bags"
        mainFrame.totalText:SetText(string.format(
            "%s   |   Selected: %d / %d item(s)",
            modeTitle,
            #selected,
            #list
        ))
        mainFrame.sellAllBtn:Hide()
        mainFrame.bankMoveBtn:Show()
        mainFrame.bankMoveBtn:SetText(
            (bankMode == "toBank")
            and string.format("Move to Bank (%d)", #selected)
            or string.format("Move to Bags (%d)", #selected)
        )
        if ns.isAtBank and #selected > 0 and not bankingInProgress then
            mainFrame.bankMoveBtn:Enable()
        else
            mainFrame.bankMoveBtn:Disable()
        end
        mainFrame.rescanBtn:ClearAllPoints()
        mainFrame.rescanBtn:SetPoint("RIGHT", mainFrame.bankMoveBtn, "LEFT", -8, 0)
    elseif activeTab == "suggestSet" then
        local swaps = (suggested and suggested.swapCount) or 0
        local specLabel = (suggested and suggested.specProfile and suggested.specProfile.label) or "Spec"
        if swaps > 0 then
            local gainStr = (suggested.totalPctGain and suggested.totalPctGain > 0)
                and string.format(" (+%d%% overall)", suggested.totalPctGain) or ""
            mainFrame.suggestSummary:SetText(string.format(
                "|cff33ff66%d bag swap(s)|r suggested for |cff00ccff%s|r%s",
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

        mainFrame.totalText:SetText(string.format(
            "Suggested Set: %d slot(s)   |   Swaps from bags: %d",
            #(suggested and suggested.rows or {}),
            swaps
        ))
        mainFrame.sellAllBtn:Hide()
        mainFrame.rescanBtn:ClearAllPoints()
        mainFrame.rescanBtn:SetPoint("BOTTOMRIGHT", mainFrame, "BOTTOMRIGHT", -14, 14)
    elseif activeTab == "boeItems" then
        local selected, selectedCopper = getSelectedBoEEntries(results.boeItems)
        mainFrame.totalText:SetText(string.format(
            "Selected: %d / %d BoE   |   Vendor Value: %s",
            #selected,
            #(results.boeItems or {}),
            Compat.FormatMoney(selectedCopper)
        ))

        local hasSelection = #selected > 0
        local hasRecipient = ((db.mailRecipient or ""):match("^%s*(.-)%s*$")) ~= ""

        if ns.isAtMailbox and hasSelection and not mailingInProgress then
            mainFrame.attachMailBtn:Enable()
        else
            mainFrame.attachMailBtn:Disable()
        end

        if ns.isAtMailbox and hasSelection and hasRecipient and not mailingInProgress then
            mainFrame.sendMailBtn:Enable()
        else
            mainFrame.sendMailBtn:Disable()
        end

        mainFrame.sellAllBtn:Hide()
        mainFrame.rescanBtn:ClearAllPoints()
        mainFrame.rescanBtn:SetPoint("BOTTOMRIGHT", mainFrame, "BOTTOMRIGHT", -14, 14)
    else
        local tabCopper = 0
        if activeTab == "sellEquipment" then
            tabCopper = results.totalSellEquipmentCopper
        elseif activeTab == "unneededItems" then
            tabCopper = results.totalUnneededCopper
        elseif activeTab == "craftingReagents" then
            tabCopper = results.totalReagentsCopper
        end

        mainFrame.totalText:SetText(string.format(
            "Tab Value: %s   |   All Suggested: %s",
            Compat.FormatMoney(tabCopper),
            Compat.FormatMoney(results.grandTotalCopper)
        ))

        mainFrame.sellAllBtn:Show()
        mainFrame.rescanBtn:ClearAllPoints()
        mainFrame.rescanBtn:SetPoint("RIGHT", mainFrame.sellAllBtn, "LEFT", -8, 0)

        if activeTab == "setEquipment" then
            mainFrame.sellAllBtn:SetText("Protected")
            mainFrame.sellAllBtn:Disable()
        else
            local selected, selectedCopper = getSelectedForSaleEntries(activeTab, list)
            if #selected > 0 then
                mainFrame.sellSelText:SetText(string.format(
                    "|cff00ccffSelected:|r %d item(s)  (%s)",
                    #selected,
                    Compat.FormatMoney(selectedCopper)
                ))
                mainFrame.sellAllBtn:SetText(string.format("Sell Selected (%d)", #selected))
                if ns.isAtMerchant and not sellingInProgress then
                    mainFrame.sellAllBtn:Enable()
                else
                    mainFrame.sellAllBtn:Disable()
                end
            else
                if activeTab == "craftingReagents" then
                    mainFrame.sellSelText:SetText("|cff999999Check reagents to sell at vendor or mail below|r")
                else
                    mainFrame.sellSelText:SetText("|cff999999Check items to multi-sell, or click Sell All Tab|r")
                end
                mainFrame.sellAllBtn:SetText("Sell All Tab")
                if ns.isAtMerchant and tabCopper > 0 and not sellingInProgress then
                    mainFrame.sellAllBtn:Enable()
                else
                    mainFrame.sellAllBtn:Disable()
                end
            end

            -- Sync Mail Bar buttons on Reagents tab
            if activeTab == "craftingReagents" then
                local mailableCount = 0
                for _, entry in ipairs(selected) do
                    if not entry.isBound then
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
        end
    end

    -- Sync sort button labels
    local mode = db.sortMode or "value"
    local sortLabels = { value = "Value", name = "Name", type = "Type" }
    local sortLabelText = "Sort: " .. (sortLabels[mode] or "Value") .. " v"
    if mainFrame.sortBtn then
        mainFrame.sortBtn:SetText(sortLabelText)
    end
    if mainFrame.bankSortBtn then
        mainFrame.bankSortBtn:SetText(sortLabelText)
    end

    -- Sync option checkboxes
    mainFrame.boeCheck:SetChecked(db.includeBoE)
    mainFrame.consumablesCheck:SetChecked(db.includeOldConsumables)
    mainFrame.autoOpenCheck:SetChecked(db.autoOpenAtVendor)
    mainFrame.autoOpenMailCheck:SetChecked(db.autoOpenAtMailbox)
    if mainFrame.minimapCheck then
        mainFrame.minimapCheck:SetChecked(db.showMinimapButton)
    end
    if mainFrame.charSlotsCheck then
        mainFrame.charSlotsCheck:SetChecked(db.showCharacterSlotOptions)
    end

    -- Retry once shortly if some items were not yet cached by the game client
    if ((results.uncachedCount or 0) + (bankUncached or 0)) > 0 and C_Timer and C_Timer.After then
        C_Timer.After(0.4, function()
            if mainFrame and mainFrame:IsShown() then
                UI.Refresh()
            end
        end)
    end
end

local function createCheckbox(parent, label, tooltip, onClick)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    cb.text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cb.text:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    cb.text:SetText(label)
    cb:SetScript("OnClick", function(self)
        onClick(self:GetChecked() and true or false)
        UI.Refresh()
    end)
    if tooltip then
        cb:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:SetText(label, 1, 1, 1)
            GameTooltip:AddLine(tooltip, 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
        end)
        cb:SetScript("OnLeave", function()
            GameTooltip:Hide()
        end)
    end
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
    createBackdrop(f, 0.95)
    f:Hide()

    if UISpecialFrames then
        table.insert(UISpecialFrames, "ForeverBagSweepFrame")
    end

    -- Title bar
    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -12)
    title:SetText("ForeverBagSweep")

    local statusText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    statusText:SetPoint("LEFT", title, "RIGHT", 12, 0)
    f.statusText = statusText

    local specBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    specBtn:SetSize(165, 20)
    specBtn:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -2)
    specBtn:SetText("Spec: Auto v")
    specBtn:SetScript("OnClick", function(self)
        UI.ToggleSpecMenu(self)
    end)
    f.specBtn = specBtn

    local specText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    specText:SetPoint("LEFT", specBtn, "RIGHT", 10, 0)
    specText:SetPoint("RIGHT", f, "RIGHT", -32, 0)
    specText:SetJustifyH("LEFT")
    specText:SetWordWrap(false)
    f.specText = specText

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    closeBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -4, -4)

    -- Tab buttons
    f.tabs = {}
    local tabWidth = math.floor((FRAME_WIDTH - 28) / #TAB_DEFS)
    for i, def in ipairs(TAB_DEFS) do
        local btn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        btn:SetSize(tabWidth - 4, 26)
        btn:SetPoint("TOPLEFT", f, "TOPLEFT", 14 + (i - 1) * tabWidth, -54)
        btn:SetText(def.label)

        local activeBar = btn:CreateTexture(nil, "OVERLAY")
        activeBar:SetHeight(3)
        activeBar:SetPoint("BOTTOMLEFT", btn, "BOTTOMLEFT", 2, 1)
        activeBar:SetPoint("BOTTOMRIGHT", btn, "BOTTOMRIGHT", -2, 1)
        activeBar:SetColorTexture(def.color[1], def.color[2], def.color[3], 1)
        activeBar:Hide()
        btn.activeBar = activeBar

        btn:SetScript("OnClick", function()
            activeTab = def.key
            UI.Refresh()
        end)

        f.tabs[def.key] = btn
    end

    -- Mail Controls Bar (visible only on Mail BoE tab)
    local mailBar = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    mailBar:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -84)
    mailBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -84)
    mailBar:SetHeight(36)
    createBackdrop(mailBar, 0.75)
    mailBar:Hide()
    f.mailBar = mailBar

    local toLabel = mailBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    toLabel:SetPoint("LEFT", mailBar, "LEFT", 10, 0)
    toLabel:SetText("To:")

    local recipientBox = CreateFrame("EditBox", "ForeverBagSweepRecipientBox", mailBar, "InputBoxTemplate")
    recipientBox:SetSize(135, 22)
    recipientBox:SetPoint("LEFT", toLabel, "RIGHT", 8, 0)
    recipientBox:SetAutoFocus(false)
    recipientBox:SetMaxLetters(64)

    local function updateSendMailButtonState()
        if not mainFrame or not mainFrame.sendMailBtn then
            return
        end
        local hasRecipient = ((ns.GetDB().mailRecipient or ""):match("^%s*(.-)%s*$")) ~= ""
        local hasSelection = false
        if activeTab == "craftingReagents" then
            hasSelection = next(selectedForSale.craftingReagents or {}) ~= nil
        else
            hasSelection = next(selectedBoE) ~= nil
        end
        if ns.isAtMailbox and hasSelection and hasRecipient and not mailingInProgress then
            mainFrame.sendMailBtn:Enable()
        else
            mainFrame.sendMailBtn:Disable()
        end
    end

    -- Custom high-strata autocomplete dropdown (works reliably in WoW Forever 1.60.1)
    local MAX_SUGGESTIONS = 8
    local acDropdown = CreateFrame("Frame", "ForeverBagSweepAutoComplete", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    acDropdown:SetFrameStrata("TOOLTIP")
    acDropdown:SetWidth(195)
    acDropdown:SetPoint("TOPLEFT", recipientBox, "BOTTOMLEFT", -6, -2)
    createBackdrop(acDropdown, 0.96)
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
        if not fullName then
            return nil
        end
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

        -- 1. Recent mail recipients
        for _, recent in ipairs(db.recentRecipients or {}) do
            tryAdd(recent, "Recent")
        end

        -- 2. Known alts on this realm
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

        -- 3. Blizzard native GetAutoCompleteResults
        -- Modern WoW (10.x / 1.60.1): GetAutoCompleteResults(text, numResults, cursorPosition, allowFullMatch, includeBitfield, excludeBitfield) -> table
        -- Legacy WoW:                 GetAutoCompleteResults(text, includeBitfield, excludeBitfield, maxResults, cursorPosition) -> varargs or table
        local acFunc = (C_AutoComplete and C_AutoComplete.GetAutoCompleteResults) or GetAutoCompleteResults
        if lowerPrefix ~= "" and acFunc then
            local mailParams = (AUTOCOMPLETE_LIST and AUTOCOMPLETE_LIST.MAIL)
                or (SendMailNameEditBox and SendMailNameEditBox.autoCompleteParams)
            local includeMask = (mailParams and mailParams.include) or AUTOCOMPLETE_FLAG_ALL or 0xFFFFFFFF
            local excludeMask = (mailParams and mailParams.exclude) or AUTOCOMPLETE_FLAG_NONE or 0

            local function parseACResults(ok, r1, r2, r3, r4, r5, r6, r7, r8)
                if not ok or r1 == nil then
                    return 0
                end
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

            -- Try modern 6-arg signature first
            local added = parseACResults(pcall(acFunc, prefix, MAX_SUGGESTIONS, #prefix, true, includeMask, excludeMask))
            -- Fallback to legacy 5-arg signature if modern returned nothing
            if added == 0 then
                parseACResults(pcall(acFunc, prefix, includeMask, excludeMask, MAX_SUGGESTIONS, #prefix))
            end
        end

        -- 4. Friends list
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

        -- 5. Guild roster
        if #results < MAX_SUGGESTIONS and GetNumGuildMembers and GetGuildRosterInfo then
            local ok, totalGuild = pcall(GetNumGuildMembers)
            if ok and totalGuild and totalGuild > 0 then
                for i = 1, totalGuild do
                    local okInfo, memberName = pcall(GetGuildRosterInfo, i)
                    if okInfo and memberName then
                        tryAdd(memberName, "Guild")
                    end
                    if #results >= MAX_SUGGESTIONS then
                        break
                    end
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
                if i == acSelectedIndex then
                    btn.selTex:Show()
                else
                    btn.selTex:Hide()
                end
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
        -- Hide dropdown if the only match is already typed verbatim
        if #acSuggestions == 1 and string.lower(acSuggestions[1].name) == string.lower(trimmed) then
            acDropdown:Hide()
            return
        end
        -- Inline highlighted completion when typing forward (like Blizzard's SendMailNameEditBox)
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
        if syncingRecipientText then
            return
        end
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
                refreshAutoComplete(self:GetText() or "")
            end
            return
        end
        if key == "DOWN" then
            acSelectedIndex = (acSelectedIndex % #acSuggestions) + 1
            renderAutoComplete()
        elseif key == "UP" then
            acSelectedIndex = acSelectedIndex - 1
            if acSelectedIndex < 1 then
                acSelectedIndex = #acSuggestions
            end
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
    f:HookScript("OnHide", function()
        acDropdown:Hide()
        if UI.HideSpecMenu then
            UI.HideSpecMenu()
        end
        if UI.HideSortMenu then
            UI.HideSortMenu()
        end
    end)
    mailBar:HookScript("OnHide", function()
        acDropdown:Hide()
    end)
    f.recipientBox = recipientBox

    local selectAllBtn = CreateFrame("Button", nil, mailBar, "UIPanelButtonTemplate")
    selectAllBtn:SetSize(70, 22)
    selectAllBtn:SetPoint("LEFT", recipientBox, "RIGHT", 8, 0)
    selectAllBtn:SetText("Select All")
    selectAllBtn:SetScript("OnClick", function()
        local results = Scanner.ScanBags()
        for _, entry in ipairs(results.boeItems or {}) do
            selectedBoE[entry.slotKey] = entry.itemID
        end
        UI.Refresh()
    end)
    f.mailSelectAllBtn = selectAllBtn

    local clearSelBtn = CreateFrame("Button", nil, mailBar, "UIPanelButtonTemplate")
    clearSelBtn:SetSize(54, 22)
    clearSelBtn:SetPoint("LEFT", selectAllBtn, "RIGHT", 4, 0)
    clearSelBtn:SetText("Clear")
    clearSelBtn:SetScript("OnClick", function()
        selectedBoE = {}
        UI.Refresh()
    end)
    f.mailClearBtn = clearSelBtn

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

    -- Sell Selection Bar (visible on Sell Gear and Unneeded tabs)
    local sellBar = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    sellBar:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -84)
    sellBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -84)
    sellBar:SetHeight(32)
    createBackdrop(sellBar, 0.75)
    sellBar:Hide()
    f.sellBar = sellBar

    local sellSelectAllBtn = CreateFrame("Button", nil, sellBar, "UIPanelButtonTemplate")
    sellSelectAllBtn:SetSize(74, 22)
    sellSelectAllBtn:SetPoint("LEFT", sellBar, "LEFT", 8, 0)
    sellSelectAllBtn:SetText("Select All")
    sellSelectAllBtn:SetScript("OnClick", function()
        if activeTab ~= "sellEquipment" and activeTab ~= "unneededItems" and activeTab ~= "craftingReagents" then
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

    -- Suggest Set Bar (visible only on Suggest Set tab)
    local suggestBar = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    suggestBar:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -84)
    suggestBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -84)
    suggestBar:SetHeight(32)
    createBackdrop(suggestBar, 0.75)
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
    equipSetBtn:SetSize(92, 22)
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

    -- Bank Transfer Bar (visible only on Bank tab)
    local bankBar = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    bankBar:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -84)
    bankBar:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -84)
    bankBar:SetHeight(32)
    createBackdrop(bankBar, 0.75)
    bankBar:Hide()
    f.bankBar = bankBar

    local bankToBankBtn = CreateFrame("Button", nil, bankBar, "UIPanelButtonTemplate")
    bankToBankBtn:SetSize(102, 22)
    bankToBankBtn:SetPoint("LEFT", bankBar, "LEFT", 8, 0)
    bankToBankBtn:SetText("Bags -> Bank")
    bankToBankBtn:SetScript("OnClick", function()
        bankMode = "toBank"
        UI.Refresh()
    end)
    f.bankToBankBtn = bankToBankBtn

    local bankToBagsBtn = CreateFrame("Button", nil, bankBar, "UIPanelButtonTemplate")
    bankToBagsBtn:SetSize(102, 22)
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
    bankSortBtn:SetSize(114, 22)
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

    -- Scroll container box
    local listContainer = CreateFrame("Frame", nil, f, BackdropTemplateMixin and "BackdropTemplate" or nil)
    listContainer:SetPoint("TOPLEFT", f, "TOPLEFT", 14, -70)
    listContainer:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 78)
    createBackdrop(listContainer, 0.75)
    f.listContainer = listContainer

    local scrollFrame = CreateFrame("ScrollFrame", "ForeverBagSweepScrollFrame", listContainer, "UIPanelScrollFrameTemplate")
    scrollFrame:SetPoint("TOPLEFT", listContainer, "TOPLEFT", 6, -6)
    scrollFrame:SetPoint("BOTTOMRIGHT", listContainer, "BOTTOMRIGHT", -26, 6)
    f.scrollFrame = scrollFrame

    local scrollChild = CreateFrame("Frame", nil, scrollFrame)
    scrollChild:SetSize(FRAME_WIDTH - 64, 1)
    scrollFrame:SetScrollChild(scrollChild)
    f.scrollChild = scrollChild

    local emptyText = listContainer:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    emptyText:SetPoint("CENTER", listContainer, "CENTER", 0, 0)
    emptyText:Hide()
    f.emptyText = emptyText

    -- Options row
    local boeCheck = createCheckbox(
        f,
        "Sell BoE",
        "When checked, unbound Bind-on-Equip gear (not in any set) is also listed in the Sell Gear tab.",
        function(val)
            ns.GetDB().includeBoE = val
        end
    )
    boeCheck:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 14, 48)
    f.boeCheck = boeCheck

    local consumablesCheck = createCheckbox(
        f,
        "Old Food/Pots",
        "Flag low-level food, drink, and potions (15+ levels below your level) as unneeded.",
        function(val)
            ns.GetDB().includeOldConsumables = val
        end
    )
    consumablesCheck:SetPoint("LEFT", boeCheck, "RIGHT", 70, 0)
    f.consumablesCheck = consumablesCheck

    local autoOpenCheck = createCheckbox(
        f,
        "Auto Vendor",
        "Automatically open ForeverBagSweep when you talk to a merchant.",
        function(val)
            ns.GetDB().autoOpenAtVendor = val
        end
    )
    autoOpenCheck:SetPoint("LEFT", consumablesCheck, "RIGHT", 104, 0)
    f.autoOpenCheck = autoOpenCheck

    local autoOpenMailCheck = createCheckbox(
        f,
        "Auto Mail",
        "Automatically open the Mail BoE tab when you open a mailbox and have unbound BoE items.",
        function(val)
            ns.GetDB().autoOpenAtMailbox = val
        end
    )
    autoOpenMailCheck:SetPoint("LEFT", autoOpenCheck, "RIGHT", 94, 0)
    f.autoOpenMailCheck = autoOpenMailCheck

    local minimapCheck = createCheckbox(
        f,
        "Minimap",
        "Show a clickable button on the minimap so you can open ForeverBagSweep anytime.",
        function(val)
            ns.GetDB().showMinimapButton = val
            UI.UpdateMinimapButton()
        end
    )
    minimapCheck:SetPoint("LEFT", autoOpenMailCheck, "RIGHT", 82, 0)
    f.minimapCheck = minimapCheck

    local charSlotsCheck = createCheckbox(
        f,
        "Char Slots",
        "When viewing your Character sheet, show badges and a hover flyout of all equippable bag options for each slot.",
        function(val)
            ns.GetDB().showCharacterSlotOptions = val
            if ns.CharacterSlots then
                ns.CharacterSlots.Refresh()
            end
        end
    )
    charSlotsCheck:SetPoint("LEFT", minimapCheck, "RIGHT", 74, 0)
    f.charSlotsCheck = charSlotsCheck

    -- Footer bar
    local totalText = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    totalText:SetPoint("BOTTOMLEFT", f, "BOTTOMLEFT", 16, 18)
    f.totalText = totalText

    local sellAllBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    sellAllBtn:SetSize(128, 24)
    sellAllBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 14)
    sellAllBtn:SetText("Sell All Tab")
    sellAllBtn:SetScript("OnClick", UI.SellActiveTab)
    f.sellAllBtn = sellAllBtn

    local bankMoveBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    bankMoveBtn:SetSize(138, 24)
    bankMoveBtn:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", -14, 14)
    bankMoveBtn:SetText("Move to Bank (0)")
    bankMoveBtn:SetScript("OnClick", UI.MoveSelectedBank)
    bankMoveBtn:Hide()
    f.bankMoveBtn = bankMoveBtn

    local rescanBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    rescanBtn:SetSize(76, 24)
    rescanBtn:SetPoint("RIGHT", sellAllBtn, "LEFT", -8, 0)
    rescanBtn:SetText("Rescan")
    rescanBtn:SetScript("OnClick", UI.Refresh)
    f.rescanBtn = rescanBtn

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

-- Reusable Spec Selector dropdown (used in both ForeverBagSweep main window and Character View)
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
        createBackdrop(m, 0.97)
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
        if isSelected then
            btn.sel:Show()
        else
            btn.sel:Hide()
        end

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
        m:SetWidth(275)
        m:SetClampedToScreen(true)
        m:EnableMouse(true)
        createBackdrop(m, 0.97)
        m:Hide()
        specMenuFrame = m
    end

    local choices = ns.Evaluator.GetClassSpecChoices()
    local currentManual = ns.Evaluator.GetManualSpecOverride()
    local items = {
        { name = nil, label = "Auto-Detect (from Talents)", priority = "Uses your active talent tree" },
    }
    for _, c in ipairs(choices) do
        table.insert(items, {
            name = c.name,
            label = c.name,
            priority = c.priority,
        })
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
        if isSelected then
            btn.sel:Show()
        else
            btn.sel:Hide()
        end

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
    specMenuFrame:SetPoint("TOPLEFT", anchorFrame, "BOTTOMLEFT", 0, -2)
    specMenuAnchor = anchorFrame
    specMenuFrame:Show()
end

-- Minimap button so players can open ForeverBagSweep anytime (even away from vendor/mailbox)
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
