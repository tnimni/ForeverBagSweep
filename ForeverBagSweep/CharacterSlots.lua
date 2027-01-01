local ADDON_NAME, ns = ...

local Compat = ns.Compat
local Evaluator = ns.Evaluator
local Scanner = ns.Scanner

local CharacterSlots = {}
ns.CharacterSlots = CharacterSlots

local CHARACTER_SLOTS = {
    { id = 1,  name = "CharacterHeadSlot",          label = "Head",      side = "right" },
    { id = 2,  name = "CharacterNeckSlot",          label = "Neck",      side = "right" },
    { id = 3,  name = "CharacterShoulderSlot",      label = "Shoulder",  side = "right" },
    { id = 5,  name = "CharacterChestSlot",         label = "Chest",     side = "right" },
    { id = 6,  name = "CharacterWaistSlot",         label = "Waist",     side = "right" },
    { id = 7,  name = "CharacterLegsSlot",          label = "Legs",      side = "right" },
    { id = 8,  name = "CharacterFeetSlot",          label = "Feet",      side = "right" },
    { id = 9,  name = "CharacterWristSlot",         label = "Wrist",     side = "right" },
    { id = 10, name = "CharacterHandsSlot",         label = "Hands",     side = "right" },
    { id = 11, name = "CharacterFinger0Slot",       label = "Finger 1",  side = "right" },
    { id = 12, name = "CharacterFinger1Slot",       label = "Finger 2",  side = "right" },
    { id = 13, name = "CharacterTrinket0Slot",      label = "Trinket 1", side = "right" },
    { id = 14, name = "CharacterTrinket1Slot",      label = "Trinket 2", side = "right" },
    { id = 15, name = "CharacterBackSlot",          label = "Back",      side = "right" },
    { id = 16, name = "CharacterMainHandSlot",      label = "Main Hand", side = "bottom" },
    { id = 17, name = "CharacterSecondaryHandSlot", label = "Off Hand",  side = "bottom" },
    { id = 18, name = "CharacterRangedSlot",        label = "Ranged",    side = "bottom" },
}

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

local initialized = false
local slotBadges = {}
local slotOptionsCache = {} -- [invSlot] = { entry, ... }
local flyoutFrame = nil
local flyoutRows = {}
local charSpecBar = nil
local activeHoverSlot = nil
local hideTimerToken = 0

local FLYOUT_WIDTH = 430
local FLYOUT_ROW_HEIGHT = 36
local MAX_VISIBLE_ROWS = 10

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
            edgeSize = 14,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        frame:SetBackdropColor(0.05, 0.05, 0.08, bgAlpha or 0.96)
    end
end

local function isEnabled()
    local db = ns.GetDB and ns.GetDB()
    return db and db.showCharacterSlotOptions and true or false
end

-- Scan player bags and group all usable equippable items by character slot ID
local function scanOptionsBySlot()
    local bySlot = {}
    local byBagSlot, byItemID = Scanner and Scanner.BuildEquipmentSetIndex() or {}, {}
    local specProfile = Evaluator and Evaluator.GetPlayerSpecProfile() or nil
    local setSlotIndex = Evaluator and Evaluator.BuildEquipmentSetSlotIndex() or nil
    local playerLevel = UnitLevel and UnitLevel("player") or 60

    local bags = Compat.GetPlayerBagIndices()
    for _, bagID in ipairs(bags) do
        local numSlots = Compat.GetContainerNumSlots(bagID)
        for slot = 1, numSlots do
            local info = Compat.GetContainerItemInfo(bagID, slot)
            if info and info.itemID then
                local itemID = info.itemID
                local itemLink = info.hyperlink
                local itemName, _, itemQuality, itemLevel, itemMinLevel, _, _, _, equipLoc, iconTexture =
                    Compat.GetItemInfo(itemLink or itemID)

                if itemName and equipLoc and EQUIP_LOC_TO_SLOTS[equipLoc] then
                    local isUnusable, unusableReason =
                        Compat.GetBagItemUnusableReason(bagID, slot, itemMinLevel, playerLevel)

                    if not isUnusable then
                        local detailedIlvl = Compat.GetDetailedItemLevelInfo(itemLink or itemID) or itemLevel or 0
                        local key = bagID .. ":" .. slot
                        local setNames = byBagSlot[key] or byItemID[itemID]

                        for _, invSlot in ipairs(EQUIP_LOC_TO_SLOTS[equipLoc]) do
                            local entry = {
                                bag = bagID,
                                slot = slot,
                                invSlot = invSlot,
                                itemID = itemID,
                                name = itemName,
                                link = itemLink or itemName,
                                icon = info.iconFileID or iconTexture,
                                quality = info.quality ~= nil and info.quality or (itemQuality or 1),
                                ilvl = detailedIlvl,
                                equipLoc = equipLoc,
                                isLocked = info.isLocked or false,
                                isUnusable = false,
                                unusableReason = unusableReason,
                                setNames = setNames,
                            }

                            if Evaluator and specProfile then
                                entry.eval = Evaluator.EvaluateEquipment(entry, { invSlot }, specProfile, setSlotIndex)
                            end

                            bySlot[invSlot] = bySlot[invSlot] or {}
                            table.insert(bySlot[invSlot], entry)
                        end
                    end
                end
            end
        end
    end

    -- Sort each slot's options: Upgrades first, then highest pctDiff / score, then ilvl
    for _, list in pairs(bySlot) do
        table.sort(list, function(a, b)
            local aRank = (a.eval and a.eval.status == "upgrade") and 3
                or ((a.eval and a.eval.status == "sidegrade") and 2 or 1)
            local bRank = (b.eval and b.eval.status == "upgrade") and 3
                or ((b.eval and b.eval.status == "sidegrade") and 2 or 1)
            if aRank ~= bRank then
                return aRank > bRank
            end
            local aPct = (a.eval and a.eval.pctDiff) or 0
            local bPct = (b.eval and b.eval.pctDiff) or 0
            if aPct ~= bPct then
                return aPct > bPct
            end
            if a.ilvl ~= b.ilvl then
                return a.ilvl > b.ilvl
            end
            return a.name < b.name
        end)
    end

    slotOptionsCache = bySlot
    return bySlot
end

local function equipBagItemToSlot(entry)
    if InCombatLockdown and InCombatLockdown() then
        ns.Print("Cannot swap equipment while in combat.")
        return
    end
    local info = Compat.GetContainerItemInfo(entry.bag, entry.slot)
    if not info or info.itemID ~= entry.itemID or info.isLocked then
        CharacterSlots.Refresh()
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

    if C_Timer and C_Timer.After then
        C_Timer.After(0.25, function()
            CharacterSlots.Refresh()
        end)
    else
        CharacterSlots.Refresh()
    end
end

local function cancelPendingHide()
    hideTimerToken = hideTimerToken + 1
end

local function scheduleHideFlyout()
    hideTimerToken = hideTimerToken + 1
    local myToken = hideTimerToken
    local function doHide()
        if myToken ~= hideTimerToken then
            return
        end
        if flyoutFrame and not flyoutFrame:IsMouseOver() then
            local overSlot = false
            if activeHoverSlot then
                local slotBtn = _G[activeHoverSlot.name]
                if slotBtn and slotBtn:IsMouseOver() then
                    overSlot = true
                end
            end
            if not overSlot then
                flyoutFrame:Hide()
                activeHoverSlot = nil
            end
        end
    end

    if C_Timer and C_Timer.After then
        C_Timer.After(0.22, doHide)
    else
        doHide()
    end
end

local function createFlyoutRow(parent, index)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(FLYOUT_ROW_HEIGHT)

    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints(row)
    row.bg = bg

    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints(row)
    hl:SetColorTexture(1, 1, 1, 0.12)

    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(28, 28)
    icon:SetPoint("LEFT", row, "LEFT", 6, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.icon = icon

    local rankText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    rankText:SetPoint("TOPRIGHT", row, "TOPRIGHT", -6, -3)
    rankText:SetWidth(136)
    rankText:SetJustifyH("RIGHT")
    rankText:SetWordWrap(false)
    row.rankText = rankText

    local nameText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    nameText:SetPoint("TOPLEFT", icon, "TOPRIGHT", 8, -1)
    nameText:SetPoint("RIGHT", rankText, "LEFT", -6, 0)
    nameText:SetJustifyH("LEFT")
    nameText:SetWordWrap(false)
    row.nameText = nameText

    local subText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    subText:SetPoint("BOTTOMLEFT", icon, "BOTTOMRIGHT", 8, 1)
    subText:SetPoint("RIGHT", row, "RIGHT", -6, 0)
    subText:SetJustifyH("LEFT")
    subText:SetWordWrap(false)
    row.subText = subText

    row:SetScript("OnEnter", function(self)
        cancelPendingHide()
        if self.entry and GameTooltip then
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            ns.suppressGlobalTooltipRank = true
            if GameTooltip.SetBagItem then
                GameTooltip:SetBagItem(self.entry.bag, self.entry.slot)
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
            GameTooltip:AddLine(" ")
            GameTooltip:AddLine("|cff00ccffClick to equip in " .. (activeHoverSlot and activeHoverSlot.label or "slot") .. "|r")
            GameTooltip:Show()
        end
    end)

    row:SetScript("OnLeave", function()
        if GameTooltip then
            GameTooltip:Hide()
        end
        scheduleHideFlyout()
    end)

    row:SetScript("OnClick", function(self)
        if self.entry then
            equipBagItemToSlot(self.entry)
        end
    end)

    return row
end

local function ensureFlyoutFrame()
    if flyoutFrame then
        return flyoutFrame
    end

    local f = CreateFrame("Frame", "ForeverBagSweepSlotFlyout", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    f:SetFrameStrata("DIALOG")
    f:SetWidth(FLYOUT_WIDTH)
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    createBackdrop(f, 0.96)
    f:Hide()

    local header = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    header:SetPoint("TOPLEFT", f, "TOPLEFT", 10, -8)
    header:SetPoint("RIGHT", f, "RIGHT", -10, 0)
    header:SetJustifyH("LEFT")
    f.header = header

    f:SetScript("OnEnter", cancelPendingHide)
    f:SetScript("OnLeave", scheduleHideFlyout)

    flyoutFrame = f
    return f
end

local function showFlyoutForSlot(slotDef, slotBtn)
    if not isEnabled() then
        return
    end
    local options = slotOptionsCache[slotDef.id]
    if not options or #options == 0 then
        if flyoutFrame then
            flyoutFrame:Hide()
        end
        activeHoverSlot = nil
        return
    end

    cancelPendingHide()
    activeHoverSlot = slotDef

    local f = ensureFlyoutFrame()
    local specProfile = Evaluator and Evaluator.GetPlayerSpecProfile() or nil
    local eqRankTag = ""
    if specProfile and specProfile.specKey and Evaluator and Evaluator.ScoreItem and GetInventoryItemLink then
        local eqLink = GetInventoryItemLink("player", slotDef.id)
        if eqLink then
            local _, _, _, eqBaseIlvl, _, _, _, _, eqLoc = Compat.GetItemInfo(eqLink)
            local eqIlvl = Compat.GetDetailedItemLevelInfo(eqLink) or eqBaseIlvl or 0
            local eqScore, _, _, _, eqRank = Evaluator.ScoreItem(
                eqLink, specProfile.weights, eqIlvl, nil, nil, slotDef.id, specProfile.specKey, eqLoc
            )
            if eqRank and eqRank.rank then
                eqRankTag = string.format(" — Equipped |cffffd100[#%d]|r", eqRank.rank)
            elseif eqScore and eqScore > 0 then
                eqRankTag = string.format(" — Equipped |cffffd100[Score %.1f]|r", eqScore)
            end
        end
    end
    if specProfile then
        f.header:SetText(string.format(
            "|cff00ccff%s|r%s — %d in bags |cffaaaaaa(%s)|r",
            slotDef.label,
            eqRankTag,
            #options,
            specProfile.label
        ))
    else
        f.header:SetText(string.format("|cff00ccff%s|r — %d option(s) in bags (click to equip)", slotDef.label, #options))
    end

    local shownCount = math.min(#options, MAX_VISIBLE_ROWS)
    for i = 1, #flyoutRows do
        flyoutRows[i]:Hide()
    end

    for i = 1, shownCount do
        local entry = options[i]
        local row = flyoutRows[i]
        if not row then
            row = createFlyoutRow(f, i)
            flyoutRows[i] = row
        end

        row.entry = entry
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", f, "TOPLEFT", 6, -26 - (i - 1) * FLYOUT_ROW_HEIGHT)
        row:SetPoint("TOPRIGHT", f, "TOPRIGHT", -6, -26 - (i - 1) * FLYOUT_ROW_HEIGHT)

        local isUpgrade = entry.eval and entry.eval.status == "upgrade"
        local isSidegrade = entry.eval and entry.eval.status == "sidegrade"

        if isUpgrade then
            row.bg:SetColorTexture(0.12, 0.55, 0.22, 0.22)
        elseif i % 2 == 0 then
            row.bg:SetColorTexture(1, 1, 1, 0.04)
        else
            row.bg:SetColorTexture(1, 1, 1, 0.01)
        end

        row.icon:SetTexture(entry.icon or 134400)

        local rankParts = {}
        if entry.eval and entry.eval.itemRank then
            local r = entry.eval.itemRank
            local br = entry.eval.baseRank
            local rc = (br and r < br) and "|cff33ff66" or "|cffffd100"
            if br and br ~= r then
                table.insert(rankParts, string.format("%s[#%d vs #%d]|r", rc, r, br))
            else
                table.insert(rankParts, string.format("%s[#%d]|r", rc, r))
            end
        end
        if isUpgrade then
            local pct = entry.eval.pctDiff or 0
            table.insert(rankParts, (pct > 0 and pct < 100) and string.format("|cff33ff66+%d%%|r", pct) or "|cff33ff66Up|r")
        elseif isSidegrade then
            table.insert(rankParts, "|cffffd100~0%|r")
        elseif entry.eval and entry.eval.pctDiff and entry.eval.pctDiff < 0 then
            table.insert(rankParts, string.format("|cff999999%d%%|r", entry.eval.pctDiff))
        end
        row.rankText:SetText(table.concat(rankParts, " "))

        local setTag = (entry.setNames and #entry.setNames > 0) and " |cff4ce666[Set]|r" or ""
        local ilvlStr = (entry.ilvl and entry.ilvl > 0) and string.format(" |cffaaaaaa(ilvl %d)|r", entry.ilvl) or ""
        row.nameText:SetText((entry.link or entry.name) .. ilvlStr .. setTag)

        local reason = (entry.eval and entry.eval.shortReason) or "Available to equip"
        local reasonColor = isUpgrade and "|cff66ff88" or (isSidegrade and "|cffffdf70" or "|cffbbbbbb")
        row.subText:SetText(reasonColor .. reason .. "|r")

        row:Show()
    end

    f:SetHeight(32 + shownCount * FLYOUT_ROW_HEIGHT)
    f:ClearAllPoints()
    if slotDef.side == "bottom" then
        f:SetPoint("TOPLEFT", slotBtn, "BOTTOMLEFT", -6, -6)
    else
        f:SetPoint("TOPLEFT", slotBtn, "TOPRIGHT", 6, 6)
    end
    f:Show()
end

local function ensureCharSpecBar()
    if charSpecBar or not CharacterFrame then
        return charSpecBar
    end

    local bar = CreateFrame("Frame", "ForeverBagSweepCharSpecBar", CharacterFrame, BackdropTemplateMixin and "BackdropTemplate" or nil)
    bar:SetPoint("TOPLEFT", CharacterFrame, "BOTTOMLEFT", 0, -2)
    bar:SetPoint("TOPRIGHT", CharacterFrame, "BOTTOMRIGHT", 0, -2)
    bar:SetHeight(42)
    createBackdrop(bar, 0.94)

    local specBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    specBtn:SetSize(150, 20)
    specBtn:SetPoint("TOPLEFT", bar, "TOPLEFT", 8, -6)
    specBtn:SetText("Spec: Auto v")
    specBtn:SetScript("OnClick", function(self)
        if ns.UI and ns.UI.ToggleSpecMenu then
            ns.UI.ToggleSpecMenu(self)
        end
    end)
    bar.specBtn = specBtn

    local titleLabel = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    titleLabel:SetPoint("LEFT", specBtn, "RIGHT", 8, 0)
    titleLabel:SetText("|cff00ccffForeverBagSweep|r")

    local prioText = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    prioText:SetPoint("BOTTOMLEFT", bar, "BOTTOMLEFT", 10, 6)
    prioText:SetPoint("RIGHT", bar, "RIGHT", -10, 0)
    prioText:SetJustifyH("LEFT")
    prioText:SetWordWrap(false)
    bar.prioText = prioText

    charSpecBar = bar
    return bar
end

function CharacterSlots.Refresh()
    if not initialized then
        return
    end

    if not isEnabled() or not CharacterFrame or not CharacterFrame:IsShown() then
        for _, badge in pairs(slotBadges) do
            badge:Hide()
        end
        if flyoutFrame then
            flyoutFrame:Hide()
        end
        if charSpecBar then
            charSpecBar:Hide()
        end
        activeHoverSlot = nil
        return
    end

    -- Show & update the Spec + Stat Priority bar underneath CharacterFrame
    local bar = ensureCharSpecBar()
    if bar then
        local specProfile = Evaluator and Evaluator.GetPlayerSpecProfile() or nil
        if specProfile then
            local modeSuffix = specProfile.isManual and " *" or ""
            bar.specBtn:SetText(specProfile.label .. modeSuffix .. " v")
            bar.prioText:SetText("|cffaaaaaaStat Priority:|r " .. specProfile.priority)
        else
            bar.specBtn:SetText("Spec: Auto v")
            bar.prioText:SetText("")
        end
        bar:Show()
    end

    local bySlot = scanOptionsBySlot()

    for _, slotDef in ipairs(CHARACTER_SLOTS) do
        local badge = slotBadges[slotDef.id]
        if badge then
            local options = bySlot[slotDef.id]
            if options and #options > 0 then
                local hasUpgrade = false
                for _, entry in ipairs(options) do
                    if entry.eval and entry.eval.status == "upgrade" then
                        hasUpgrade = true
                        break
                    end
                end
                if hasUpgrade then
                    badge.text:SetText("|cff33ff66" .. #options .. "+|r")
                    badge.bg:SetColorTexture(0.06, 0.25, 0.10, 0.92)
                else
                    badge.text:SetText("|cffffd100" .. #options .. "|r")
                    badge.bg:SetColorTexture(0.08, 0.08, 0.12, 0.90)
                end
                badge:Show()
            else
                badge:Hide()
            end
        end
    end

    -- If flyout is currently open for a slot, update it live
    if flyoutFrame and flyoutFrame:IsShown() and activeHoverSlot then
        local slotBtn = _G[activeHoverSlot.name]
        if slotBtn then
            showFlyoutForSlot(activeHoverSlot, slotBtn)
        end
    end
end

function CharacterSlots.Init()
    if initialized or not CharacterFrame then
        return
    end

    for _, slotDef in ipairs(CHARACTER_SLOTS) do
        local slotBtn = _G[slotDef.name]
        if slotBtn then
            -- Corner badge showing number of equippable bag options for this slot
            local badge = CreateFrame("Frame", nil, slotBtn)
            badge:SetSize(20, 14)
            badge:SetPoint("TOPRIGHT", slotBtn, "TOPRIGHT", 2, 2)
            badge:SetFrameLevel(slotBtn:GetFrameLevel() + 5)

            local bg = badge:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints(badge)
            bg:SetColorTexture(0.08, 0.08, 0.12, 0.90)
            badge.bg = bg

            local text = badge:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
            text:SetPoint("CENTER", badge, "CENTER", 0, 0)
            badge.text = text
            badge:Hide()

            slotBadges[slotDef.id] = badge

            slotBtn:HookScript("OnEnter", function(self)
                if isEnabled() then
                    showFlyoutForSlot(slotDef, self)
                end
            end)

            slotBtn:HookScript("OnLeave", function()
                scheduleHideFlyout()
            end)
        end
    end

    CharacterFrame:HookScript("OnShow", function()
        CharacterSlots.Refresh()
    end)

    CharacterFrame:HookScript("OnHide", function()
        if flyoutFrame then
            flyoutFrame:Hide()
        end
        if ns.UI and ns.UI.HideSpecMenu then
            ns.UI.HideSpecMenu()
        end
        activeHoverSlot = nil
    end)

    initialized = true
    CharacterSlots.Refresh()
end
