local ADDON_NAME, ns = ...

local Compat = ns.Compat
local Scanner = ns.Scanner
local UI = ns.UI

ns.isAtMerchant = false
ns.isAtMailbox = false
ns.isAtBank = false

-- Keybinding labels and global handler (used by Bindings.xml)
BINDING_HEADER_FOREVERBAGSWEEP = "ForeverBagSweep"
BINDING_NAME_FOREVERBAGSWEEP_TOGGLE = "Toggle ForeverBagSweep Window"

function ForeverBagSweep_Toggle()
    UI.Toggle()
end

local DEFAULTS = {
    includeBoE = false,
    includeOldConsumables = false,
    autoOpenAtVendor = true,
    autoOpenAtMailbox = true,
    showMinimapButton = true,
    minimapAngle = 225,
    showCharacterSlotOptions = true,
    sortMode = "value", -- "value" | "name" | "type"
    mailRecipient = "",
    maxSellQuality = 3, -- 0=Poor, 1=Common, 2=Uncommon, 3=Rare, 4=Epic
    keepItems = {},
    junkItems = {},
    recentRecipients = {},
    knownCharacters = {},
    specOverrides = {},
}

function ns.RememberRecipient(name)
    name = (name or ""):match("^%s*(.-)%s*$")
    if name == "" then
        return
    end
    local db = ns.GetDB()
    local list = db.recentRecipients
    local lower = string.lower(name)
    for i = #list, 1, -1 do
        if string.lower(list[i]) == lower then
            table.remove(list, i)
        end
    end
    table.insert(list, 1, name)
    while #list > 15 do
        table.remove(list)
    end
end

local function recordCurrentCharacter()
    if not UnitName then
        return
    end
    local playerName = UnitName("player")
    if not playerName or playerName == "" or playerName == "Unknown" then
        return
    end
    local realm = (GetRealmName and GetRealmName()) or "Default"
    local db = ns.GetDB()
    db.knownCharacters[realm] = db.knownCharacters[realm] or {}
    db.knownCharacters[realm][playerName] = true
end

function ns.Print(msg)
    if DEFAULT_CHAT_FRAME and DEFAULT_CHAT_FRAME.AddMessage then
        DEFAULT_CHAT_FRAME:AddMessage("|cff00ccff[ForeverBagSweep]|r " .. tostring(msg))
    end
end

function ns.GetDB()
    if not ForeverBagSweepDB then
        ForeverBagSweepDB = {}
    end
    for k, v in pairs(DEFAULTS) do
        if ForeverBagSweepDB[k] == nil then
            if type(v) == "table" then
                ForeverBagSweepDB[k] = {}
            else
                ForeverBagSweepDB[k] = v
            end
        end
    end
    return ForeverBagSweepDB
end

local function parseItemID(input)
    if not input or input == "" then
        return nil
    end
    local fromLink = string.match(input, "item:(%d+)")
    if fromLink then
        return tonumber(fromLink)
    end
    return tonumber(input)
end

local function formatUnusableTag(entry)
    if not entry.isUnusable then
        return ""
    end
    if entry.unusableReason and entry.unusableReason ~= "" then
        return string.format(" |cffff4040[Can't Use: %s]|r", entry.unusableReason)
    end
    return " |cffff4040[Can't Use]|r"
end

local function printChatReport()
    local results = Scanner.ScanBags()

    if results.specProfile then
        ns.Print(string.format("Spec: %s (%s)", results.specProfile.label, results.specProfile.priority))
    end

    ns.Print(string.format(
        "Scan complete — Sell Gear: %d (%s) | Unneeded: %d (%s) | Reagents: %d | Misc: %d | BoE: %d | Gear Sets: %d",
        #results.sellEquipment,
        Compat.FormatMoney(results.totalSellEquipmentCopper),
        #results.unneededItems,
        Compat.FormatMoney(results.totalUnneededCopper),
        #results.craftingReagents,
        #results.miscItems,
        #results.boeItems,
        #results.setEquipment
    ))

    if #results.sellEquipment > 0 then
        ns.Print("|cffffd100Equipment suggested to sell:|r")
        for _, entry in ipairs(results.sellEquipment) do
            ns.Print(string.format("  - %s (ilvl %d)%s — %s — %s",
                entry.link or entry.name,
                entry.ilvl or 0,
                formatUnusableTag(entry),
                entry.reason,
                Compat.FormatMoney(entry.totalPrice)
            ))
        end
    end

    if #results.unneededItems > 0 then
        ns.Print("|cffccccccUnneeded bag items:|r")
        for _, entry in ipairs(results.unneededItems) do
            local qty = entry.stackCount > 1 and ("x" .. entry.stackCount .. " ") or ""
            ns.Print(string.format("  - %s%s%s — %s — %s",
                qty,
                entry.link or entry.name,
                formatUnusableTag(entry),
                entry.reason,
                Compat.FormatMoney(entry.totalPrice)
            ))
        end
    end

    if #results.boeItems > 0 then
        ns.Print("|cffb59effUnbound BoE items (available to mail in /fbs boe):|r")
        for _, entry in ipairs(results.boeItems) do
            ns.Print(string.format("  - %s (ilvl %d)%s — %s",
                entry.link or entry.name,
                entry.ilvl or 0,
                formatUnusableTag(entry),
                Compat.FormatMoney(entry.totalPrice)
            ))
        end
    end

    if #results.setEquipment > 0 then
        ns.Print("|cff4ce666Equipment Manager Set items (protected, NOT suggested to sell):|r")
        for _, entry in ipairs(results.setEquipment) do
            ns.Print(string.format("  - %s — |cff4ce666%s|r",
                entry.link or entry.name,
                entry.reason
            ))
        end
    end
end

ns.PrintChatReport = printChatReport

local function printHelp()
    ns.Print("Commands:")
    ns.Print("  /fbs — Toggle the ForeverBagSweep window")
    ns.Print("  /fbs scan — Print full bag scan report to chat")
    ns.Print("  /fbs boe — Open the Mail BoE tab to select and mail BoE items")
    ns.Print("  /fbs reagents — Open the Reagents tab to sell crafting reagents")
    ns.Print("  /fbs misc — Open the Misc view (bandages, food, potions, misc items)")
    ns.Print("  /fbs sort <value|name|type> — Sort Sell Gear / Unneeded / Reagents lists")
    ns.Print("  /fbs sortbags — Restack and sort your player bags")
    ns.Print("  /fbs sortbank — Restack and sort your bank bags (when at a banker)")
    ns.Print("  /fbs mailto <name> — Set default recipient for mailing BoE items")
    ns.Print("  /fbs sets — Show Equipment Manager set items in bags")
    ns.Print("  /fbs suggest — Open the Suggest Set tab for your selected spec")
    ns.Print("  /fbs bank — Open the Bank tab to move items between Bags and Bank")
    ns.Print("  /fbs minimap — Show or hide the minimap button")
    ns.Print("  /fbs charslots — Toggle Character View slot equip options")
    ns.Print("  /fbs spec <name|auto> — Manually set your spec (or 'auto' for talents)")
    ns.Print("  /fbs db [itemLink or ID] — Check ItemRankingsDB status or look up an item's rank")
    ns.Print("  /fbs keep <itemLink or ID> — Protect an item from being suggested to sell")
    ns.Print("  /fbs unkeep <itemLink or ID> — Remove an item from Keep list")
    ns.Print("  /fbs junk <itemLink or ID> — Mark an item as unneeded/junk")
    ns.Print("  /fbs unjunk <itemLink or ID> — Remove an item from custom Junk list")
    ns.Print("  /fbs maxquality <0-4> — Max gear quality to suggest (default 3 = Rare)")
    ns.Print("  /fbs reset — Reset all settings and custom lists")
end

local function handleSlashCommand(msg)
    msg = (msg or ""):match("^%s*(.-)%s*$")
    if msg == "" then
        UI.Toggle()
        return
    end

    local cmd, rest = msg:match("^(%S+)%s*(.-)$")
    cmd = string.lower(cmd or "")

    if cmd == "scan" then
        printChatReport()
    elseif cmd == "boe" or cmd == "mail" then
        UI.Show("boeItems")
    elseif cmd == "reagents" or cmd == "mats" then
        UI.Show("craftingReagents")
    elseif cmd == "misc" or cmd == "bandages" then
        UI.Show("miscItems")
    elseif cmd == "sort" then
        local mode = string.lower((rest or ""):match("^%s*(.-)%s*$"))
        if mode ~= "value" and mode ~= "name" and mode ~= "type" then
            ns.Print("Usage: /fbs sort <value | name | type>")
            return
        end
        ns.GetDB().sortMode = mode
        ns.Print("Sort order set to |cff00ccff" .. mode .. "|r.")
        UI.Refresh()
    elseif cmd == "sortbags" then
        local ok, err = Compat.SortBags()
        if ok then
            ns.Print("Sorted player bags.")
            if C_Timer and C_Timer.After then
                C_Timer.After(0.4, UI.Refresh)
            else
                UI.Refresh()
            end
        elseif err == "combat" then
            ns.Print("Cannot sort bags while in combat.")
        else
            ns.Print("Bag sorting API is unavailable.")
        end
    elseif cmd == "sortbank" then
        if not ns.isAtBank then
            ns.Print("Open your Bank first to sort bank bags.")
            return
        end
        local ok, err = Compat.SortBankBags(UI.Refresh)
        if ok then
            ns.Print("Sorting Bank bags...")
        elseif err == "combat" then
            ns.Print("Cannot sort bank bags while in combat.")
        else
            ns.Print("Bank sorting API is unavailable.")
        end
    elseif cmd == "mailto" then
        local name = (rest or ""):match("^%s*(.-)%s*$")
        if name == "" then
            ns.Print("Usage: /fbs mailto <CharacterName>")
            return
        end
        ns.GetDB().mailRecipient = name
        ns.RememberRecipient(name)
        ns.Print("Default BoE mail recipient set to " .. name .. ".")
        UI.Refresh()
    elseif cmd == "sets" then
        UI.Show("setEquipment")
    elseif cmd == "suggest" then
        UI.Show("suggestSet")
    elseif cmd == "bank" then
        UI.Show("bankTransfer")
    elseif cmd == "minimap" then
        local db = ns.GetDB()
        db.showMinimapButton = not db.showMinimapButton
        UI.UpdateMinimapButton()
        ns.Print("Minimap button " .. (db.showMinimapButton and "shown." or "hidden."))
        UI.Refresh()
    elseif cmd == "charslots" then
        local db = ns.GetDB()
        db.showCharacterSlotOptions = not db.showCharacterSlotOptions
        if ns.CharacterSlots then
            ns.CharacterSlots.Refresh()
        end
        ns.Print("Character View slot equip options " .. (db.showCharacterSlotOptions and "enabled." or "disabled."))
        UI.Refresh()
    elseif cmd == "spec" then
        local arg = (rest or ""):match("^%s*(.-)%s*$")
        local choices = ns.Evaluator and ns.Evaluator.GetClassSpecChoices() or {}
        if arg == "" then
            local names = { "auto" }
            for _, c in ipairs(choices) do
                table.insert(names, c.name)
            end
            local cur = ns.Evaluator.GetPlayerSpecProfile()
            ns.Print("Current spec: |cff00ccff" .. cur.label .. "|r (" .. cur.priority .. ")")
            ns.Print("Usage: /fbs spec <" .. table.concat(names, " | ") .. ">")
            return
        end
        if string.lower(arg) == "auto" then
            ns.Evaluator.SetManualSpecOverride(nil)
        else
            local matched = nil
            local lowerArg = string.lower(arg)
            for _, c in ipairs(choices) do
                if string.lower(c.name) == lowerArg or string.lower(c.name):find(lowerArg, 1, true) then
                    matched = c.name
                    break
                end
            end
            if not matched then
                local names = { "auto" }
                for _, c in ipairs(choices) do
                    table.insert(names, c.name)
                end
                ns.Print("Unknown spec '" .. arg .. "'. Options: " .. table.concat(names, ", "))
                return
            end
            ns.Evaluator.SetManualSpecOverride(matched)
        end
        local profile = ns.Evaluator.GetPlayerSpecProfile()
        ns.Print(string.format("Spec set to |cff00ccff%s|r (%s).", profile.label, profile.priority))
        UI.Refresh()
        if ns.CharacterSlots then
            ns.CharacterSlots.Refresh()
        end
    elseif cmd == "db" then
        if not ns.ItemRankingsDB then
            ns.Print("|cffff5555ItemRankingsDB is NOT loaded!|r Fully restart WoW Forever (not just /reload) so new TOC files load.")
            return
        end
        if ns.ItemRankingsDB and ns.ItemRankingsDB.EnsureClassLoaded then
            ns.ItemRankingsDB.EnsureClassLoaded()
        end
        local profile = ns.Evaluator and ns.Evaluator.GetPlayerSpecProfile()
        local specKey = profile and profile.specKey or "NONE"
        local specTable = ns.ItemRankingsDB.specs and ns.ItemRankingsDB.specs[specKey]
        local count = 0
        if specTable then
            for _ in pairs(specTable) do count = count + 1 end
        end
        ns.Print(string.format(
            "ItemRankingsDB build %s — %d total items | Active spec: |cff00ccff%s|r (%d ranked items loaded)",
            tostring(ns.ItemRankingsDB.build),
            ns.ItemRankingsDB.totalItems or 0,
            specKey,
            count
        ))
        local lookupID = parseItemID(rest)
        if lookupID then
            local _, _, _, _, _, _, _, _, eqLoc = Compat.GetItemInfo(lookupID)
            local info = ns.ItemRankingsDB.GetItemRank(specKey, lookupID, eqLoc)
            if info then
                local tot = info.slotTotal and (" / " .. info.slotTotal) or ""
                local slotStr = info.slotName and (" " .. info.slotName) or ""
                ns.Print(string.format("  Item %d -> Rank [#%d%s]%s (Score %.1f)%s",
                    lookupID, info.rank, tot, slotStr, info.score, info.effectNote and (" | " .. info.effectNote) or ""))
            else
                ns.Print("  Item " .. lookupID .. " is not ranked for " .. specKey .. ".")
            end
        end
    elseif cmd == "keep" then
        local itemID = parseItemID(rest)
        if not itemID then
            ns.Print("Usage: /fbs keep <itemLink or itemID>")
            return
        end
        local db = ns.GetDB()
        db.keepItems[itemID] = true
        db.junkItems[itemID] = nil
        ns.Print("Protected item ID " .. itemID .. " (added to Keep list).")
        UI.Refresh()
    elseif cmd == "unkeep" then
        local itemID = parseItemID(rest)
        if not itemID then
            ns.Print("Usage: /fbs unkeep <itemLink or itemID>")
            return
        end
        ns.GetDB().keepItems[itemID] = nil
        ns.Print("Removed item ID " .. itemID .. " from Keep list.")
        UI.Refresh()
    elseif cmd == "junk" then
        local itemID = parseItemID(rest)
        if not itemID then
            ns.Print("Usage: /fbs junk <itemLink or itemID>")
            return
        end
        local db = ns.GetDB()
        db.junkItems[itemID] = true
        db.keepItems[itemID] = nil
        ns.Print("Marked item ID " .. itemID .. " as unneeded/junk.")
        UI.Refresh()
    elseif cmd == "unjunk" then
        local itemID = parseItemID(rest)
        if not itemID then
            ns.Print("Usage: /fbs unjunk <itemLink or itemID>")
            return
        end
        ns.GetDB().junkItems[itemID] = nil
        ns.Print("Removed item ID " .. itemID .. " from custom Junk list.")
        UI.Refresh()
    elseif cmd == "maxquality" then
        local q = tonumber(rest)
        if not q or q < 0 or q > 4 then
            ns.Print("Usage: /fbs maxquality <0-4> (0=Poor, 1=Common, 2=Uncommon, 3=Rare, 4=Epic)")
            return
        end
        ns.GetDB().maxSellQuality = math.floor(q)
        ns.Print("Max sellable gear quality set to " .. math.floor(q) .. ".")
        UI.Refresh()
    elseif cmd == "reset" then
        ForeverBagSweepDB = nil
        ns.GetDB()
        UI.UpdateMinimapButton()
        if ns.CharacterSlots then
            ns.CharacterSlots.Refresh()
        end
        ns.Print("Settings and custom lists reset to defaults.")
        UI.Refresh()
    else
        printHelp()
    end
end

SLASH_FOREVERBAGSWEEP1 = "/fbs"
SLASH_FOREVERBAGSWEEP2 = "/bagsweep"
SlashCmdList["FOREVERBAGSWEEP"] = handleSlashCommand

-- Event handling
local eventFrame = CreateFrame("Frame")
eventFrame:RegisterEvent("ADDON_LOADED")
eventFrame:RegisterEvent("PLAYER_ENTERING_WORLD")
eventFrame:RegisterEvent("MERCHANT_SHOW")
eventFrame:RegisterEvent("MERCHANT_CLOSED")
eventFrame:RegisterEvent("MAIL_SHOW")
eventFrame:RegisterEvent("MAIL_CLOSED")
eventFrame:RegisterEvent("MAIL_SEND_SUCCESS")
eventFrame:RegisterEvent("MAIL_FAILED")
eventFrame:RegisterEvent("BANKFRAME_OPENED")
eventFrame:RegisterEvent("BANKFRAME_CLOSED")
eventFrame:RegisterEvent("PLAYERBANKSLOTS_CHANGED")
eventFrame:RegisterEvent("BAG_UPDATE_DELAYED")
eventFrame:RegisterEvent("EQUIPMENT_SETS_CHANGED")
eventFrame:RegisterEvent("PLAYER_EQUIPMENT_CHANGED")
pcall(eventFrame.RegisterEvent, eventFrame, "PLAYER_TALENT_UPDATE")
pcall(eventFrame.RegisterEvent, eventFrame, "ACTIVE_TALENT_GROUP_CHANGED")
pcall(eventFrame.RegisterEvent, eventFrame, "PLAYER_SPECIALIZATION_CHANGED")
pcall(eventFrame.RegisterEvent, eventFrame, "TRAIT_CONFIG_UPDATED")

eventFrame:SetScript("OnEvent", function(_, event, arg1)
    if event == "ADDON_LOADED" and arg1 == ADDON_NAME then
        ns.GetDB()
        recordCurrentCharacter()
        UI.InitMinimapButton()
        if ns.CharacterSlots then
            ns.CharacterSlots.Init()
        end
        if ns.Evaluator and ns.Evaluator.InitTooltipHooks then
            ns.Evaluator.InitTooltipHooks()
        end
        local dbStatus = ""
        if ns.ItemRankingsDB then
            if ns.ItemRankingsDB and ns.ItemRankingsDB.EnsureClassLoaded then
            ns.ItemRankingsDB.EnsureClassLoaded()
        end
        local profile = ns.Evaluator and ns.Evaluator.GetPlayerSpecProfile()
            local specKey = profile and profile.specKey or ""
            local specLoaded = (ns.ItemRankingsDB.specs and ns.ItemRankingsDB.specs[specKey]) and "active" or "fallback"
            dbStatus = string.format(" |cff4ce666(Rankings DB: %d items, %s)|r", ns.ItemRankingsDB.totalItems or 0, specLoaded)
        end
        ns.Print("Loaded for WoW Forever" .. dbStatus .. ". Click the minimap icon or type |cffffd100/fbs|r to open.")
    elseif event == "PLAYER_ENTERING_WORLD" then
        recordCurrentCharacter()
        UI.InitMinimapButton()
        if ns.CharacterSlots then
            ns.CharacterSlots.Init()
        end
        if ns.Evaluator and ns.Evaluator.InitTooltipHooks then
            ns.Evaluator.InitTooltipHooks()
        end
    elseif event == "MERCHANT_SHOW" then
        ns.isAtMerchant = true
        local db = ns.GetDB()
        if db.autoOpenAtVendor then
            local results = Scanner.ScanBags()
            if #results.sellEquipment > 0 or #results.unneededItems > 0 then
                UI.Show(#results.sellEquipment > 0 and "sellEquipment" or "unneededItems")
            elseif UI.IsShown() then
                UI.Refresh()
            end
        elseif UI.IsShown() then
            UI.Refresh()
        end
    elseif event == "MERCHANT_CLOSED" then
        ns.isAtMerchant = false
        if UI.IsShown() then
            UI.Refresh()
        end
    elseif event == "MAIL_SHOW" then
        ns.isAtMailbox = true
        local db = ns.GetDB()
        if db.autoOpenAtMailbox then
            local results = Scanner.ScanBags()
            if #results.boeItems > 0 then
                UI.Show("boeItems")
            elseif #results.craftingReagents > 0 then
                UI.Show("craftingReagents")
            elseif UI.IsShown() then
                UI.Refresh()
            end
        elseif UI.IsShown() then
            UI.Refresh()
        end
    elseif event == "MAIL_CLOSED" then
        ns.isAtMailbox = false
        UI.CancelMailing()
        if UI.IsShown() then
            UI.Refresh()
        end
    elseif event == "MAIL_SEND_SUCCESS" then
        UI.OnMailSendResult(true)
    elseif event == "MAIL_FAILED" then
        UI.OnMailSendResult(false)
    elseif event == "BANKFRAME_OPENED" then
        ns.isAtBank = true
        if UI.InitBankFrameButton then
            UI.InitBankFrameButton()
        end
        if UI.IsShown() then
            UI.Refresh()
        end
    elseif event == "BANKFRAME_CLOSED" then
        ns.isAtBank = false
        if UI.IsShown() then
            UI.Refresh()
        end
    elseif event == "PLAYERBANKSLOTS_CHANGED" then
        if UI.IsShown() then
            UI.Refresh()
        end
    elseif event == "BAG_UPDATE_DELAYED"
        or event == "EQUIPMENT_SETS_CHANGED"
        or event == "PLAYER_EQUIPMENT_CHANGED"
        or event == "PLAYER_TALENT_UPDATE"
        or event == "ACTIVE_TALENT_GROUP_CHANGED"
        or event == "PLAYER_SPECIALIZATION_CHANGED"
        or event == "TRAIT_CONFIG_UPDATED" then
        if UI.IsShown() then
            UI.Refresh()
        end
        if ns.CharacterSlots then
            ns.CharacterSlots.Refresh()
        end
    end
end)
