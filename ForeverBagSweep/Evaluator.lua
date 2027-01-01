local ADDON_NAME, ns = ...

local Compat = ns.Compat
local Evaluator = {}
ns.Evaluator = Evaluator

-- Friendly short names for GetItemStats keys
local STAT_LABELS = {
    ITEM_MOD_STRENGTH_SHORT = "Str",
    ITEM_MOD_AGILITY_SHORT = "Agi",
    ITEM_MOD_INTELLECT_SHORT = "Int",
    ITEM_MOD_SPIRIT_SHORT = "Spi",
    ITEM_MOD_STAMINA_SHORT = "Stam",
    ITEM_MOD_ATTACK_POWER_SHORT = "AP",
    ITEM_MOD_RANGED_ATTACK_POWER_SHORT = "RAP",
    ITEM_MOD_FERAL_ATTACK_POWER_SHORT = "Feral AP",
    ITEM_MOD_DAMAGE_PER_SECOND_SHORT = "DPS",
    ITEM_MOD_SPELL_POWER_SHORT = "SP",
    ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = "Spell Dmg",
    ITEM_MOD_SPELL_HEALING_DONE_SHORT = "Healing",
    ITEM_MOD_MANA_REGENERATION_SHORT = "MP5",
    ITEM_MOD_CRIT_RATING_SHORT = "Crit",
    ITEM_MOD_CRIT_MELEE_RATING_SHORT = "Melee Crit",
    ITEM_MOD_CRIT_RANGED_RATING_SHORT = "Ranged Crit",
    ITEM_MOD_CRIT_SPELL_RATING_SHORT = "Spell Crit",
    ITEM_MOD_HIT_RATING_SHORT = "Hit",
    ITEM_MOD_HIT_MELEE_RATING_SHORT = "Melee Hit",
    ITEM_MOD_HIT_RANGED_RATING_SHORT = "Ranged Hit",
    ITEM_MOD_HIT_SPELL_RATING_SHORT = "Spell Hit",
    ITEM_MOD_HASTE_RATING_SHORT = "Haste",
    ITEM_MOD_HASTE_SPELL_RATING_SHORT = "Spell Haste",
    ITEM_MOD_EXPERTISE_RATING_SHORT = "Exp",
    ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT = "ArP",
    ITEM_MOD_SPELL_PENETRATION_SHORT = "Spell Pen",
    ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = "Def",
    ITEM_MOD_DODGE_RATING_SHORT = "Dodge",
    ITEM_MOD_PARRY_RATING_SHORT = "Parry",
    ITEM_MOD_BLOCK_RATING_SHORT = "Block",
    ITEM_MOD_BLOCK_VALUE_SHORT = "Block Val",
    ITEM_MOD_RESILIENCE_RATING_SHORT = "Resil",
    ITEM_MOD_MASTERY_RATING_SHORT = "Mastery",
    ITEM_MOD_VERSATILITY = "Vers",
    RESISTANCE0_NAME = "Armor",
    EQUIP_WEAPON_SKILL = "Weapon Skill",
    EQUIP_SPECIAL_EFFECT = "Equip Effect",
}

-- Reusable stat weight templates by archetype
local PROFILES = {
    MELEE_STR = {
        priority = "Str > Hit > Crit > AP > Agi",
        weights = {
            ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 6.5,
            ITEM_MOD_STRENGTH_SHORT = 2.4,
            ITEM_MOD_ATTACK_POWER_SHORT = 1.0,
            ITEM_MOD_HIT_RATING_SHORT = 2.2,
            ITEM_MOD_HIT_MELEE_RATING_SHORT = 2.2,
            ITEM_MOD_CRIT_RATING_SHORT = 2.0,
            ITEM_MOD_CRIT_MELEE_RATING_SHORT = 2.0,
            ITEM_MOD_HASTE_RATING_SHORT = 1.6,
            ITEM_MOD_EXPERTISE_RATING_SHORT = 1.9,
            ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT = 1.7,
            ITEM_MOD_AGILITY_SHORT = 1.3,
            ITEM_MOD_MASTERY_RATING_SHORT = 1.4,
            ITEM_MOD_VERSATILITY = 1.3,
            ITEM_MOD_STAMINA_SHORT = 0.45,
            RESISTANCE0_NAME = 0.04,
            EQUIP_WEAPON_SKILL = 6.5,
            EQUIP_SPECIAL_EFFECT = 1.0,
        },
    },
    MELEE_AGI = {
        priority = "Agi > Hit > Crit > AP > Str",
        weights = {
            ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 6.5,
            ITEM_MOD_AGILITY_SHORT = 2.5,
            ITEM_MOD_ATTACK_POWER_SHORT = 1.0,
            ITEM_MOD_FERAL_ATTACK_POWER_SHORT = 1.0,
            ITEM_MOD_HIT_RATING_SHORT = 2.2,
            ITEM_MOD_HIT_MELEE_RATING_SHORT = 2.2,
            ITEM_MOD_CRIT_RATING_SHORT = 2.0,
            ITEM_MOD_CRIT_MELEE_RATING_SHORT = 2.0,
            ITEM_MOD_HASTE_RATING_SHORT = 1.6,
            ITEM_MOD_EXPERTISE_RATING_SHORT = 1.8,
            ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT = 1.6,
            ITEM_MOD_STRENGTH_SHORT = 1.1,
            ITEM_MOD_MASTERY_RATING_SHORT = 1.4,
            ITEM_MOD_VERSATILITY = 1.3,
            ITEM_MOD_STAMINA_SHORT = 0.45,
            RESISTANCE0_NAME = 0.03,
            EQUIP_WEAPON_SKILL = 6.5,
            EQUIP_SPECIAL_EFFECT = 1.0,
        },
    },
    RANGED_AGI = {
        priority = "Agi > Ranged DPS > Hit > Crit > AP",
        weights = {
            ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 7.0,
            ITEM_MOD_AGILITY_SHORT = 2.6,
            ITEM_MOD_RANGED_ATTACK_POWER_SHORT = 1.1,
            ITEM_MOD_ATTACK_POWER_SHORT = 1.0,
            ITEM_MOD_HIT_RATING_SHORT = 2.2,
            ITEM_MOD_HIT_RANGED_RATING_SHORT = 2.2,
            ITEM_MOD_CRIT_RATING_SHORT = 2.0,
            ITEM_MOD_CRIT_RANGED_RATING_SHORT = 2.0,
            ITEM_MOD_HASTE_RATING_SHORT = 1.6,
            ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT = 1.5,
            ITEM_MOD_INTELLECT_SHORT = 0.55,
            ITEM_MOD_MASTERY_RATING_SHORT = 1.4,
            ITEM_MOD_VERSATILITY = 1.3,
            ITEM_MOD_STAMINA_SHORT = 0.4,
            RESISTANCE0_NAME = 0.02,
            EQUIP_WEAPON_SKILL = 5.5,
            EQUIP_SPECIAL_EFFECT = 1.0,
        },
    },
    TANK_STR = {
        priority = "Stam > Def/Dodge/Parry > Str > Armor",
        weights = {
            ITEM_MOD_STAMINA_SHORT = 2.5,
            ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = 2.3,
            ITEM_MOD_DODGE_RATING_SHORT = 2.0,
            ITEM_MOD_PARRY_RATING_SHORT = 2.0,
            ITEM_MOD_BLOCK_RATING_SHORT = 1.6,
            ITEM_MOD_BLOCK_VALUE_SHORT = 1.1,
            ITEM_MOD_STRENGTH_SHORT = 1.5,
            ITEM_MOD_AGILITY_SHORT = 1.1,
            ITEM_MOD_HIT_RATING_SHORT = 1.3,
            ITEM_MOD_HIT_MELEE_RATING_SHORT = 1.3,
            ITEM_MOD_EXPERTISE_RATING_SHORT = 1.3,
            ITEM_MOD_HASTE_RATING_SHORT = 1.0,
            ITEM_MOD_MASTERY_RATING_SHORT = 1.7,
            ITEM_MOD_VERSATILITY = 1.5,
            ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 3.0,
            RESISTANCE0_NAME = 0.22,
            EQUIP_WEAPON_SKILL = 4.0,
            EQUIP_SPECIAL_EFFECT = 1.0,
        },
    },
    TANK_PALADIN = {
        priority = "Stam > Def/Block > SP/Str > Int > Armor",
        weights = {
            ITEM_MOD_STAMINA_SHORT = 2.5,
            ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = 2.3,
            ITEM_MOD_BLOCK_RATING_SHORT = 2.0,
            ITEM_MOD_BLOCK_VALUE_SHORT = 1.3,
            ITEM_MOD_DODGE_RATING_SHORT = 1.9,
            ITEM_MOD_PARRY_RATING_SHORT = 1.9,
            ITEM_MOD_SPELL_POWER_SHORT = 1.6,
            ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 1.4,
            ITEM_MOD_STRENGTH_SHORT = 1.3,
            ITEM_MOD_INTELLECT_SHORT = 0.9,
            ITEM_MOD_MASTERY_RATING_SHORT = 1.7,
            ITEM_MOD_VERSATILITY = 1.5,
            ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 2.5,
            RESISTANCE0_NAME = 0.22,
            EQUIP_WEAPON_SKILL = 3.5,
            EQUIP_SPECIAL_EFFECT = 1.0,
        },
    },
    FERAL_DPS = {
        priority = "Agi > Str > Feral AP > Hit > Crit",
        weights = {
            ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 1.5,
            ITEM_MOD_AGILITY_SHORT = 2.5,
            ITEM_MOD_STRENGTH_SHORT = 2.3,
            ITEM_MOD_FERAL_ATTACK_POWER_SHORT = 1.05,
            ITEM_MOD_ATTACK_POWER_SHORT = 1.0,
            ITEM_MOD_HIT_RATING_SHORT = 2.7,
            ITEM_MOD_HIT_MELEE_RATING_SHORT = 2.7,
            ITEM_MOD_CRIT_RATING_SHORT = 2.1,
            ITEM_MOD_CRIT_MELEE_RATING_SHORT = 2.1,
            ITEM_MOD_HASTE_RATING_SHORT = 1.7,
            ITEM_MOD_EXPERTISE_RATING_SHORT = 1.8,
            ITEM_MOD_ARMOR_PENETRATION_RATING_SHORT = 1.6,
            ITEM_MOD_MASTERY_RATING_SHORT = 1.4,
            ITEM_MOD_VERSATILITY = 1.3,
            ITEM_MOD_STAMINA_SHORT = 0.5,
            RESISTANCE0_NAME = 0.03,
            EQUIP_SPECIAL_EFFECT = 1.0,
        },
    },
    TANK_AGI = {
        priority = "Stam > Agi > Armor > Dodge > AP",
        weights = {
            ITEM_MOD_STAMINA_SHORT = 2.6,
            ITEM_MOD_AGILITY_SHORT = 2.5,
            ITEM_MOD_DODGE_RATING_SHORT = 2.1,
            ITEM_MOD_DEFENSE_SKILL_RATING_SHORT = 2.2,
            ITEM_MOD_FERAL_ATTACK_POWER_SHORT = 1.0,
            ITEM_MOD_ATTACK_POWER_SHORT = 0.85,
            ITEM_MOD_STRENGTH_SHORT = 1.3,
            ITEM_MOD_HIT_RATING_SHORT = 1.6,
            ITEM_MOD_CRIT_RATING_SHORT = 1.3,
            ITEM_MOD_MASTERY_RATING_SHORT = 1.6,
            ITEM_MOD_VERSATILITY = 1.5,
            ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 1.0,
            RESISTANCE0_NAME = 0.30,
            EQUIP_SPECIAL_EFFECT = 1.0,
        },
    },
    CASTER_DPS = {
        priority = "SP > Int > Spell Hit > Spell Crit > Haste",
        weights = {
            ITEM_MOD_SPELL_POWER_SHORT = 2.4,
            ITEM_MOD_SPELL_DAMAGE_DONE_SHORT = 2.3,
            ITEM_MOD_INTELLECT_SHORT = 2.0,
            ITEM_MOD_HIT_SPELL_RATING_SHORT = 2.2,
            ITEM_MOD_HIT_RATING_SHORT = 2.2,
            ITEM_MOD_CRIT_SPELL_RATING_SHORT = 1.9,
            ITEM_MOD_CRIT_RATING_SHORT = 1.9,
            ITEM_MOD_HASTE_SPELL_RATING_SHORT = 1.8,
            ITEM_MOD_HASTE_RATING_SHORT = 1.8,
            ITEM_MOD_MASTERY_RATING_SHORT = 1.5,
            ITEM_MOD_VERSATILITY = 1.3,
            ITEM_MOD_SPIRIT_SHORT = 0.7,
            ITEM_MOD_MANA_REGENERATION_SHORT = 0.9,
            ITEM_MOD_STAMINA_SHORT = 0.45,
            RESISTANCE0_NAME = 0.02,
            EQUIP_SPECIAL_EFFECT = 1.0,
        },
    },
    HEALER = {
        priority = "Healing/SP > Int > Spi/MP5 > Crit > Haste",
        weights = {
            ITEM_MOD_SPELL_HEALING_DONE_SHORT = 2.4,
            ITEM_MOD_SPELL_POWER_SHORT = 2.3,
            ITEM_MOD_INTELLECT_SHORT = 2.2,
            ITEM_MOD_SPIRIT_SHORT = 1.8,
            ITEM_MOD_MANA_REGENERATION_SHORT = 2.1,
            ITEM_MOD_CRIT_SPELL_RATING_SHORT = 1.6,
            ITEM_MOD_CRIT_RATING_SHORT = 1.6,
            ITEM_MOD_HASTE_SPELL_RATING_SHORT = 1.6,
            ITEM_MOD_HASTE_RATING_SHORT = 1.6,
            ITEM_MOD_MASTERY_RATING_SHORT = 1.5,
            ITEM_MOD_VERSATILITY = 1.3,
            ITEM_MOD_STAMINA_SHORT = 0.45,
            RESISTANCE0_NAME = 0.02,
            EQUIP_SPECIAL_EFFECT = 1.0,
        },
    },
    ENHANCE_SHAMAN = {
        priority = "Agi/Str > Weapon DPS > Hit > Crit > SP",
        weights = {
            ITEM_MOD_DAMAGE_PER_SECOND_SHORT = 6.0,
            ITEM_MOD_AGILITY_SHORT = 2.2,
            ITEM_MOD_STRENGTH_SHORT = 2.0,
            ITEM_MOD_ATTACK_POWER_SHORT = 1.0,
            ITEM_MOD_HIT_RATING_SHORT = 2.1,
            ITEM_MOD_HIT_MELEE_RATING_SHORT = 2.1,
            ITEM_MOD_CRIT_RATING_SHORT = 1.9,
            ITEM_MOD_CRIT_MELEE_RATING_SHORT = 1.9,
            ITEM_MOD_HASTE_RATING_SHORT = 1.6,
            ITEM_MOD_SPELL_POWER_SHORT = 1.3,
            ITEM_MOD_INTELLECT_SHORT = 1.0,
            ITEM_MOD_MASTERY_RATING_SHORT = 1.5,
            ITEM_MOD_VERSATILITY = 1.3,
            ITEM_MOD_STAMINA_SHORT = 0.45,
            RESISTANCE0_NAME = 0.03,
            EQUIP_WEAPON_SKILL = 5.5,
            EQUIP_SPECIAL_EFFECT = 1.0,
        },
    },
}

-- Map (classFile, lowerSpecName) -> profile key
local SPEC_PROFILE_MAP = {
    WARRIOR = {
        arms = "MELEE_STR",
        fury = "MELEE_STR",
        protection = "TANK_STR",
        default = "MELEE_STR",
    },
    PALADIN = {
        holy = "HEALER",
        protection = "TANK_PALADIN",
        retribution = "MELEE_STR",
        default = "MELEE_STR",
    },
    HUNTER = {
        ["beast mastery"] = "RANGED_AGI",
        marksmanship = "RANGED_AGI",
        survival = "RANGED_AGI",
        default = "RANGED_AGI",
    },
    ROGUE = {
        assassination = "MELEE_AGI",
        combat = "MELEE_AGI",
        outlaw = "MELEE_AGI",
        subtlety = "MELEE_AGI",
        default = "MELEE_AGI",
    },
    PRIEST = {
        discipline = "HEALER",
        holy = "HEALER",
        shadow = "CASTER_DPS",
        default = "CASTER_DPS",
    },
    SHAMAN = {
        elemental = "CASTER_DPS",
        enhancement = "ENHANCE_SHAMAN",
        restoration = "HEALER",
        default = "ENHANCE_SHAMAN",
    },
    MAGE = {
        arcane = "CASTER_DPS",
        fire = "CASTER_DPS",
        frost = "CASTER_DPS",
        default = "CASTER_DPS",
    },
    WARLOCK = {
        affliction = "CASTER_DPS",
        demonology = "CASTER_DPS",
        destruction = "CASTER_DPS",
        default = "CASTER_DPS",
    },
    DRUID = {
        balance = "CASTER_DPS",
        feral = "FERAL_DPS",
        ["feral combat"] = "FERAL_DPS",
        ["feral dps"] = "FERAL_DPS",
        guardian = "TANK_AGI",
        ["feral tank"] = "TANK_AGI",
        restoration = "HEALER",
        default = "FERAL_DPS",
    },
    DEATHKNIGHT = {
        blood = "TANK_STR",
        frost = "MELEE_STR",
        unholy = "MELEE_STR",
        default = "MELEE_STR",
    },
    MONK = {
        brewmaster = "TANK_AGI",
        mistweaver = "HEALER",
        windwalker = "MELEE_AGI",
        default = "MELEE_AGI",
    },
    DEMONHUNTER = {
        havoc = "MELEE_AGI",
        vengeance = "TANK_AGI",
        default = "MELEE_AGI",
    },
    EVOKER = {
        devastation = "CASTER_DPS",
        preservation = "HEALER",
        augmentation = "CASTER_DPS",
        default = "CASTER_DPS",
    },
}

-- Ordered manual spec choices per class (shown in the Spec dropdown)
local CLASS_SPEC_CHOICES = {
    WARRIOR = {
        { name = "Arms",       profile = "MELEE_STR" },
        { name = "Fury",       profile = "MELEE_STR" },
        { name = "Protection", profile = "TANK_STR" },
    },
    PALADIN = {
        { name = "Holy",        profile = "HEALER" },
        { name = "Protection",  profile = "TANK_PALADIN" },
        { name = "Retribution", profile = "MELEE_STR" },
    },
    HUNTER = {
        { name = "Beast Mastery", profile = "RANGED_AGI" },
        { name = "Marksmanship",  profile = "RANGED_AGI" },
        { name = "Survival",      profile = "RANGED_AGI" },
    },
    ROGUE = {
        { name = "Assassination", profile = "MELEE_AGI" },
        { name = "Combat",        profile = "MELEE_AGI" },
        { name = "Subtlety",      profile = "MELEE_AGI" },
    },
    PRIEST = {
        { name = "Discipline", profile = "HEALER" },
        { name = "Holy",       profile = "HEALER" },
        { name = "Shadow",     profile = "CASTER_DPS" },
    },
    SHAMAN = {
        { name = "Elemental",   profile = "CASTER_DPS" },
        { name = "Enhancement", profile = "ENHANCE_SHAMAN" },
        { name = "Restoration", profile = "HEALER" },
    },
    MAGE = {
        { name = "Arcane", profile = "CASTER_DPS" },
        { name = "Fire",   profile = "CASTER_DPS" },
        { name = "Frost",  profile = "CASTER_DPS" },
    },
    WARLOCK = {
        { name = "Affliction",  profile = "CASTER_DPS" },
        { name = "Demonology",  profile = "CASTER_DPS" },
        { name = "Destruction", profile = "CASTER_DPS" },
    },
    DRUID = {
        { name = "Balance",     profile = "CASTER_DPS" },
        { name = "Feral DPS",   profile = "FERAL_DPS" },
        { name = "Feral Tank",  profile = "TANK_AGI" },
        { name = "Restoration", profile = "HEALER" },
    },
    DEATHKNIGHT = {
        { name = "Blood (Tank)", profile = "TANK_STR" },
        { name = "Frost",        profile = "MELEE_STR" },
        { name = "Unholy",       profile = "MELEE_STR" },
    },
    MONK = {
        { name = "Brewmaster", profile = "TANK_AGI" },
        { name = "Mistweaver", profile = "HEALER" },
        { name = "Windwalker", profile = "MELEE_AGI" },
    },
    DEMONHUNTER = {
        { name = "Havoc",     profile = "MELEE_AGI" },
        { name = "Vengeance", profile = "TANK_AGI" },
    },
    EVOKER = {
        { name = "Devastation",  profile = "CASTER_DPS" },
        { name = "Preservation", profile = "HEALER" },
        { name = "Augmentation", profile = "CASTER_DPS" },
    },
}

function Evaluator.GetPlayerCharKey()
    local name = (UnitName and UnitName("player")) or "Unknown"
    local realm = (GetRealmName and GetRealmName()) or "Default"
    return name .. "-" .. realm
end

function Evaluator.GetClassSpecChoices(classFile)
    if not classFile and UnitClass then
        local _, cf = UnitClass("player")
        classFile = cf
    end
    local choices = CLASS_SPEC_CHOICES[classFile or "WARRIOR"] or CLASS_SPEC_CHOICES.WARRIOR
    local list = {}
    for _, c in ipairs(choices) do
        local p = PROFILES[c.profile] or PROFILES.MELEE_STR
        table.insert(list, {
            name = c.name,
            profile = c.profile,
            priority = p.priority,
        })
    end
    return list
end

function Evaluator.GetManualSpecOverride()
    local db = ns.GetDB and ns.GetDB()
    if not db or not db.specOverrides then
        return nil
    end
    return db.specOverrides[Evaluator.GetPlayerCharKey()]
end

function Evaluator.SetManualSpecOverride(specName)
    local db = ns.GetDB and ns.GetDB()
    if not db then
        return
    end
    db.specOverrides = db.specOverrides or {}
    local key = Evaluator.GetPlayerCharKey()
    if not specName or specName == "" or string.lower(specName) == "auto" then
        db.specOverrides[key] = nil
    else
        db.specOverrides[key] = specName
    end
end

-- Standard left-to-right 3-tree talent order per class (used by C_Traits & Classic trees)
local CLASS_TREE_NAMES = {
    WARRIOR     = { "Arms", "Fury", "Protection" },
    PALADIN     = { "Holy", "Protection", "Retribution" },
    HUNTER      = { "Beast Mastery", "Marksmanship", "Survival" },
    ROGUE       = { "Assassination", "Combat", "Subtlety" },
    PRIEST      = { "Discipline", "Holy", "Shadow" },
    SHAMAN      = { "Elemental", "Enhancement", "Restoration" },
    MAGE        = { "Arcane", "Fire", "Frost" },
    WARLOCK     = { "Affliction", "Demonology", "Destruction" },
    DRUID       = { "Balance", "Feral DPS", "Restoration" },
    DEATHKNIGHT = { "Blood", "Frost", "Unholy" },
    MONK        = { "Brewmaster", "Mistweaver", "Windwalker" },
    DEMONHUNTER = { "Havoc", "Vengeance" },
    EVOKER      = { "Devastation", "Preservation", "Augmentation" },
}

local DEFAULT_SPEC_NAME = {
    WARRIOR     = "Arms",
    PALADIN     = "Retribution",
    HUNTER      = "Beast Mastery",
    ROGUE       = "Combat",
    PRIEST      = "Shadow",
    SHAMAN      = "Enhancement",
    MAGE        = "Frost",
    WARLOCK     = "Affliction",
    DRUID       = "Feral DPS",
    DEATHKNIGHT = "Frost",
    MONK        = "Windwalker",
    DEMONHUNTER = "Havoc",
    EVOKER      = "Devastation",
}

-- Detect active spec from WoW Forever / Retail C_Traits + C_ClassTalents
local function detectSpecFromCTraits(classFile, lowerClass)
    if not C_ClassTalents or not C_ClassTalents.GetActiveConfigID
        or not C_Traits or not C_Traits.GetConfigInfo or not C_Traits.GetTreeNodes or not C_Traits.GetNodeInfo then
        return nil
    end

    local okCfgID, configID = pcall(C_ClassTalents.GetActiveConfigID)
    if not okCfgID or not configID then
        return nil
    end

    local okCfg, configInfo = pcall(C_Traits.GetConfigInfo, configID)
    if not okCfg or not configInfo or not configInfo.treeIDs or #configInfo.treeIDs == 0 then
        return nil
    end

    local treeNames = CLASS_TREE_NAMES[classFile] or {}
    local subTreePoints = {}
    local treeIndexPoints = {}
    local colPoints = { 0, 0, 0 }

    for treeIdx, treeID in ipairs(configInfo.treeIDs) do
        local okNodes, nodeIDs = pcall(C_Traits.GetTreeNodes, treeID)
        if okNodes and type(nodeIDs) == "table" and #nodeIDs > 0 then
            -- First pass: collect nodeInfos and horizontal bounds (posX) for 3-column layout fallback
            local minX, maxX = nil, nil
            local purchasedNodes = {}

            for _, nodeID in ipairs(nodeIDs) do
                local okNode, nodeInfo = pcall(C_Traits.GetNodeInfo, configID, nodeID)
                if okNode and nodeInfo then
                    if nodeInfo.posX then
                        if not minX or nodeInfo.posX < minX then minX = nodeInfo.posX end
                        if not maxX or nodeInfo.posX > maxX then maxX = nodeInfo.posX end
                    end
                    local ranks = nodeInfo.ranksPurchased or nodeInfo.currentRank or nodeInfo.activeRank or 0
                    if ranks > 0 then
                        table.insert(purchasedNodes, { info = nodeInfo, ranks = ranks })
                    end
                end
            end

            local spanX = (minX and maxX and (maxX > minX)) and (maxX - minX) or nil

            for _, item in ipairs(purchasedNodes) do
                local nodeInfo = item.info
                local ranks = item.ranks

                -- Track per-treeID points
                treeIndexPoints[treeIdx] = (treeIndexPoints[treeIdx] or 0) + ranks

                -- Track per-subTreeID points (if subTreeID is populated)
                if nodeInfo.subTreeID and nodeInfo.subTreeID > 0 then
                    subTreePoints[nodeInfo.subTreeID] = (subTreePoints[nodeInfo.subTreeID] or 0) + ranks
                end

                -- Track per-column (Left/Mid/Right third by posX) for single-tree 3-column Classic layouts
                if spanX and nodeInfo.posX then
                    local rel = (nodeInfo.posX - minX) / spanX
                    local col = (rel < 0.34) and 1 or ((rel < 0.67) and 2 or 3)
                    colPoints[col] = colPoints[col] + ranks
                end
            end
        end
    end

    -- 1. Prefer subTreeID with the most points if C_Traits.GetSubTreeInfo yields a valid spec name
    if C_Traits.GetSubTreeInfo then
        local bestSubName, bestSubPts = nil, 0
        for subTreeID, pts in pairs(subTreePoints) do
            if pts > bestSubPts then
                local okSub, subInfo = pcall(C_Traits.GetSubTreeInfo, configID, subTreeID)
                if okSub and subInfo and subInfo.name and subInfo.name ~= "" then
                    local ln = string.lower(subInfo.name)
                    if ln ~= lowerClass and ln ~= "initial" then
                        bestSubPts = pts
                        bestSubName = subInfo.name
                    end
                end
            end
        end
        if bestSubName and bestSubPts > 0 then
            return bestSubName, bestSubPts
        end
    end

    -- 2. If config has 3+ separate treeIDs (one per Classic tree), pick the treeIndex with the most points
    if #configInfo.treeIDs >= 3 then
        local bestIdx, bestPts = nil, 0
        for idx, pts in pairs(treeIndexPoints) do
            if pts > bestPts and treeNames[idx] then
                bestPts = pts
                bestIdx = idx
            end
        end
        if bestIdx and bestPts > 0 then
            return treeNames[bestIdx], bestPts
        end
    end

    -- 3. Single-tree 3-column layout (posX thirds -> Tree 1 / Tree 2 / Tree 3)
    local bestCol, bestColPts = nil, 0
    for col = 1, 3 do
        if colPoints[col] > bestColPts and treeNames[col] then
            bestColPts = colPoints[col]
            bestCol = col
        end
    end
    if bestCol and bestColPts > 0 then
        return treeNames[bestCol], bestColPts
    end

    return nil, 0
end

local function buildSpecKey(classFile, specName)
    if not classFile or not specName then
        return nil
    end
    local norm = string.upper(specName):gsub("[^%w]+", "_"):gsub("^_+", ""):gsub("_+$", "")
    if classFile == "DRUID" and (norm == "FERAL" or norm == "FERAL_COMBAT") then
        norm = "FERAL_DPS"
    elseif classFile == "DRUID" and norm == "GUARDIAN" then
        norm = "FERAL_TANK"
    elseif classFile == "DEATHKNIGHT" and norm == "BLOOD_TANK" then
        norm = "BLOOD"
    end
    return classFile .. "_" .. norm
end

local function extractItemID(itemLink)
    if type(itemLink) == "number" then
        return itemLink
    end
    if type(itemLink) == "string" then
        local id = itemLink:match("item:(%d+)")
        if id then
            return tonumber(id)
        end
        return tonumber(itemLink)
    end
    return nil
end

-- Detect player's class and active talent spec (supports manual override, C_Traits, Classic GetTalentTabInfo, and Modern GetSpecialization)
function Evaluator.GetPlayerSpecProfile()
    local classDisplay, classFile = "Adventurer", "WARRIOR"
    if UnitClass then
        classDisplay, classFile = UnitClass("player")
    end
    classDisplay = classDisplay or "Unknown"
    classFile = classFile or "WARRIOR"

    local classMap = SPEC_PROFILE_MAP[classFile] or { default = "MELEE_STR" }
    local choices = CLASS_SPEC_CHOICES[classFile] or {}

    -- 0. Check per-character manual spec override first
    local manualSpec = Evaluator.GetManualSpecOverride()
    if manualSpec and manualSpec ~= "" then
        local lowerManual = string.lower(manualSpec)
        for _, c in ipairs(choices) do
            if string.lower(c.name) == lowerManual then
                local p = PROFILES[c.profile] or PROFILES.MELEE_STR
                return {
                    classDisplay = classDisplay,
                    classFile = classFile,
                    specName = c.name,
                    specKey = buildSpecKey(classFile, c.name),
                    isManual = true,
                    label = c.name .. " " .. classDisplay,
                    priority = p.priority,
                    weights = p.weights,
                }
            end
        end
    end

    local specName = nil
    local role = nil
    local lowerClass = string.lower(classDisplay)

    -- 1. WoW Forever / Retail C_Traits + C_ClassTalents detection
    specName = detectSpecFromCTraits(classFile, lowerClass)

    -- 2. Classic Talent Tree API (GetTalentTabInfo) fallback
    if not specName and GetNumTalentTabs and GetTalentTabInfo then
        local okNum, numTabs = pcall(GetNumTalentTabs)
        if okNum and numTabs and numTabs > 0 then
            local bestName = nil
            local bestPoints = 0
            for tabIndex = 1, numTabs do
                local okTab, r1, r2, r3, r4, r5 = pcall(GetTalentTabInfo, tabIndex)
                if okTab then
                    local tabName, pointsSpent
                    if type(r1) == "string" then
                        tabName = r1
                        pointsSpent = tonumber(r3) or 0
                    elseif type(r2) == "string" then
                        tabName = r2
                        pointsSpent = tonumber(r5) or 0
                    end
                    if tabName and tabName ~= "" and string.lower(tabName) ~= lowerClass and pointsSpent and pointsSpent > bestPoints then
                        bestPoints = pointsSpent
                        bestName = tabName
                    end
                end
            end
            if bestName and bestPoints > 0 then
                specName = bestName
            end
        end
    end

    -- 3. Modern Specialization API (ignoring "Initial" / class-name placeholder specs like "Druid")
    if not specName then
        local getSpec = (C_SpecializationInfo and C_SpecializationInfo.GetSpecialization) or GetSpecialization
        local getSpecInfo = (C_SpecializationInfo and C_SpecializationInfo.GetSpecializationInfo) or GetSpecializationInfo
        if getSpec and getSpecInfo then
            local ok, specIndex = pcall(getSpec)
            if ok and specIndex and specIndex > 0 then
                local okInfo, _, name, _, _, specRole = pcall(getSpecInfo, specIndex)
                if okInfo and name and name ~= "" then
                    local lowerName = string.lower(name)
                    if lowerName ~= lowerClass and lowerName ~= "initial" then
                        specName = name
                        role = specRole
                    end
                end
            end
        end
    end

    local profileKey = nil
    if specName then
        profileKey = classMap[string.lower(specName)]
        -- Match "Feral DPS" / "Feral Tank" / "Blood (Tank)" cleanly against choices too
        if not profileKey then
            local lowerSpec = string.lower(specName)
            for _, c in ipairs(choices) do
                if string.lower(c.name) == lowerSpec then
                    profileKey = c.profile
                    break
                end
            end
        end
    end
    if not profileKey and role then
        if role == "TANK" then
            profileKey = (classFile == "DRUID" or classFile == "MONK" or classFile == "DEMONHUNTER") and "TANK_AGI"
                or (classFile == "PALADIN" and "TANK_PALADIN" or "TANK_STR")
        elseif role == "HEALER" then
            profileKey = "HEALER"
        end
    end
    profileKey = profileKey or classMap.default or "MELEE_STR"

    local profile = PROFILES[profileKey] or PROFILES.MELEE_STR
    local detectedSpec = specName
    if not detectedSpec or string.lower(detectedSpec) == lowerClass then
        detectedSpec = DEFAULT_SPEC_NAME[classFile] or "DPS"
    end
    local label = detectedSpec .. " " .. classDisplay

    return {
        classDisplay = classDisplay,
        classFile = classFile,
        specName = detectedSpec,
        specKey = buildSpecKey(classFile, detectedSpec),
        isManual = false,
        label = label,
        priority = profile.priority,
        weights = profile.weights,
    }
end

local function getItemStats(itemLink)
    if not itemLink then
        return {}
    end
    if C_Item and C_Item.GetItemStats then
        local ok, stats = pcall(C_Item.GetItemStats, itemLink)
        if ok and type(stats) == "table" then
            return stats
        end
    elseif GetItemStats then
        local ok, stats = pcall(GetItemStats, itemLink)
        if ok and type(stats) == "table" then
            return stats
        end
    end
    return {}
end

local tooltipEffectCache = {}

-- Parse Classic/Forever green "Equip:", "Chance on hit:", and "Use:" tooltip lines
-- into structured stat bonuses + special effect summaries.
local function parseEquipTooltipEffects(itemLink, fallbackIlvl, bagID, slot, invSlot)
    if itemLink and tooltipEffectCache[itemLink] then
        return tooltipEffectCache[itemLink]
    end

    local parsed = {
        stats = {},
        specialEffects = {},
    }

    local lines = Compat.GetItemTooltipLines and Compat.GetItemTooltipLines(itemLink, bagID, slot, invSlot) or {}
    local function addMax(statKey, val)
        val = tonumber(val)
        if val and val > 0 then
            parsed.stats[statKey] = (parsed.stats[statKey] or 0) + val
        end
    end

    for _, rawLine in ipairs(lines) do
        local lower = string.lower(rawLine)
        local isEquip = lower:find("^equip:") ~= nil
        local isChance = lower:find("^chance on hit:") ~= nil
        local isUse = lower:find("^use:") ~= nil

        if isEquip then
            local matchedNumeric = false
            local v

            -- Spell Power / Damage & Healing
            v = lower:match("increases damage and healing done by magical spells and effects by up to (%d+)")
                or lower:match("increases spell power by (%d+)")
                or lower:match("%+(%d+) spell power")
            if v then
                addMax("ITEM_MOD_SPELL_POWER_SHORT", v)
                matchedNumeric = true
            end

            -- Healing Power
            v = lower:match("increases healing done by spells and effects by up to (%d+)")
                or lower:match("%+(%d+) healing")
            if v then
                addMax("ITEM_MOD_SPELL_HEALING_DONE_SHORT", v)
                matchedNumeric = true
            end

            -- School-specific Spell Damage (Shadow, Fire, Frost, Nature, Arcane, Holy)
            if not matchedNumeric then
                v = lower:match("increases damage done by %a+ spells and effects by up to (%d+)")
                if v then
                    addMax("ITEM_MOD_SPELL_DAMAGE_DONE_SHORT", math.floor((tonumber(v) or 0) * 0.85 + 0.5))
                    matchedNumeric = true
                end
            end

            -- Feral Attack Power
            v = lower:match("increases attack power by (%d+) in cat")
                or lower:match("increases attack power by (%d+) in feral")
            if v then
                addMax("ITEM_MOD_FERAL_ATTACK_POWER_SHORT", v)
                matchedNumeric = true
            end

            -- Ranged Attack Power
            if not matchedNumeric then
                v = lower:match("increases ranged attack power by (%d+)")
                    or lower:match("%+(%d+) ranged attack power")
                if v then
                    addMax("ITEM_MOD_RANGED_ATTACK_POWER_SHORT", v)
                    matchedNumeric = true
                end
            end

            -- General Attack Power
            if not matchedNumeric then
                v = lower:match("increases attack power by (%d+)")
                    or lower:match("%+(%d+) attack power")
                if v then
                    addMax("ITEM_MOD_ATTACK_POWER_SHORT", v)
                    matchedNumeric = true
                end
            end

            -- Spell Hit % / Hit % / Hit Rating (1% ≈ 10 rating equivalent, matching ItemRankingsDB)
            v = lower:match("improves your chance to hit with spells by (%d+)%%")
            if v then
                addMax("ITEM_MOD_HIT_SPELL_RATING_SHORT", (tonumber(v) or 0) * 10)
                matchedNumeric = true
            else
                v = lower:match("improves your chance to hit by (%d+)%%")
                if v then
                    addMax("ITEM_MOD_HIT_RATING_SHORT", (tonumber(v) or 0) * 10)
                    matchedNumeric = true
                else
                    v = lower:match("increases your hit rating by (%d+)")
                    if v then
                        addMax("ITEM_MOD_HIT_RATING_SHORT", v)
                        matchedNumeric = true
                    end
                end
            end

            -- Spell Crit % / Crit % / Crit Rating
            v = lower:match("improves your chance to get a critical strike with spells by (%d+)%%")
            if v then
                addMax("ITEM_MOD_CRIT_SPELL_RATING_SHORT", (tonumber(v) or 0) * 14)
                matchedNumeric = true
            else
                v = lower:match("improves your chance to get a critical strike by (%d+)%%")
                if v then
                    addMax("ITEM_MOD_CRIT_RATING_SHORT", (tonumber(v) or 0) * 14)
                    matchedNumeric = true
                else
                    v = lower:match("increases your critical strike rating by (%d+)")
                    if v then
                        addMax("ITEM_MOD_CRIT_RATING_SHORT", v)
                        matchedNumeric = true
                    end
                end
            end

            -- Haste % / Haste Rating
            v = lower:match("increases your attack and casting speed by (%d+)%%")
                or lower:match("increases your attack speed by (%d+)%%")
            if v then
                addMax("ITEM_MOD_HASTE_RATING_SHORT", (tonumber(v) or 0) * 14)
                matchedNumeric = true
            else
                v = lower:match("increases your haste rating by (%d+)")
                if v then
                    addMax("ITEM_MOD_HASTE_RATING_SHORT", v)
                    matchedNumeric = true
                end
            end

            -- Mana per 5 sec (MP5)
            v = lower:match("restores (%d+) mana per 5 sec")
            if v then
                addMax("ITEM_MOD_MANA_REGENERATION_SHORT", v)
                matchedNumeric = true
            end

            -- Defense
            v = lower:match("increased defense %+(%d+)")
                or lower:match("increases defense rating by (%d+)")
            if v then
                addMax("ITEM_MOD_DEFENSE_SKILL_RATING_SHORT", v)
                matchedNumeric = true
            end

            -- Dodge % / Parry % / Block % / Block Value
            v = lower:match("increases your chance to dodge an attack by (%d+)%%")
            if v then
                addMax("ITEM_MOD_DODGE_RATING_SHORT", (tonumber(v) or 0) * 14)
                matchedNumeric = true
            end
            v = lower:match("increases your chance to parry an attack by (%d+)%%")
            if v then
                addMax("ITEM_MOD_PARRY_RATING_SHORT", (tonumber(v) or 0) * 14)
                matchedNumeric = true
            end
            v = lower:match("increases your chance to block attacks with a shield by (%d+)%%")
            if v then
                addMax("ITEM_MOD_BLOCK_RATING_SHORT", (tonumber(v) or 0) * 14)
                matchedNumeric = true
            end
            v = lower:match("increases the block value of your shield by (%d+)")
            if v then
                addMax("ITEM_MOD_BLOCK_VALUE_SHORT", v)
                matchedNumeric = true
            end

            -- Weapon Skill (+5 Swords, +7 Daggers, etc.)
            v = lower:match("increased [%a%- ]+ %+(%d+)")
            if v and not lower:find("increased defense") then
                addMax("EQUIP_WEAPON_SKILL", v)
                matchedNumeric = true
            end

            -- Utility-only Equip effects (run speed, stealth, professions, etc.) — tiny tiebreaker only
            if not matchedNumeric and (
                lower:find("run speed", 1, true)
                or lower:find("movement speed", 1, true)
                or lower:find("stealth", 1, true)
                or lower:find("lockpicking", 1, true)
                or lower:find("fishing", 1, true)
                or lower:find("swim", 1, true)
                or lower:find("mount speed", 1, true)
                or lower:find("fall damage", 1, true)
                or lower:find("herbalism", 1, true)
                or lower:find("mining", 1, true)
                or lower:find("skinning", 1, true)
                or lower:find("engineering", 1, true)
                or lower:find("underwater", 1, true)
                or lower:find("minimap", 1, true)
            ) then
                addMax("EQUIP_SPECIAL_EFFECT", 3)
                table.insert(parsed.specialEffects, rawLine)
                matchedNumeric = true
            end

            -- Non-numeric / proc Equip effect (e.g. "Equip: Your attacks have a chance to...")
            if not matchedNumeric then
                local effectBonus = math.max(8, math.floor((fallbackIlvl or 40) * 0.35))
                addMax("EQUIP_SPECIAL_EFFECT", effectBonus)
                table.insert(parsed.specialEffects, rawLine)
            end
        elseif isChance or isUse then
            -- Proc / On-Use item effect (trinkets, weapons, special gear)
            local effectBonus = math.max(10, math.floor((fallbackIlvl or 40) * 0.5))
            addMax("EQUIP_SPECIAL_EFFECT", effectBonus)
            table.insert(parsed.specialEffects, rawLine)
        end
    end

    if itemLink and #lines > 0 then
        tooltipEffectCache[itemLink] = parsed
    end

    return parsed
end

local function getCombinedItemStats(itemLink, fallbackIlvl, bagID, slot, invSlot)
    local baseStats = getItemStats(itemLink)
    local merged = {}
    for k, v in pairs(baseStats) do
        merged[k] = v
    end

    local equipData = parseEquipTooltipEffects(itemLink, fallbackIlvl, bagID, slot, invSlot)
    for k, v in pairs(equipData.stats) do
        -- Use math.max so we never double-count stats already returned by GetItemStats,
        -- while capturing all Classic/Forever Equip: lines that GetItemStats missed.
        if v > (merged[k] or 0) then
            merged[k] = v
        end
    end

    return merged, equipData.specialEffects
end

local function hasRandomSuffix(itemLink)
    if type(itemLink) ~= "string" then
        return false
    end
    local payload = itemLink:match("item:([^|]+)")
    if payload then
        -- 1. Classic format: item:itemID:enchantID:gem1:gem2:gem3:gem4:suffixID:...
        local idx = 0
        for field in (payload .. ":"):gmatch("([^:]*):") do
            idx = idx + 1
            if idx == 7 then
                local suffixID = tonumber(field)
                if suffixID ~= nil and suffixID ~= 0 then
                    return true
                end
                break
            end
        end
    end

    -- 2. Modern/Forever format (random suffix via bonusIDs): compare link's display name
    -- against the base itemID's name (e.g. "Spiritchaser Staff of the Monkey" vs "Spiritchaser Staff").
    local linkName = itemLink:match("%[([^%]]+)%]")
    local itemID = extractItemID(itemLink)
    if linkName and itemID then
        local baseName = Compat.GetItemInfo(itemID)
        if baseName and baseName ~= "" and #linkName > #baseName
            and linkName:sub(1, #baseName) == baseName
            and linkName:sub(#baseName + 1, #baseName + 4) == " of " then
            return true
        end
    end

    return false
end

function Evaluator.ScoreItem(itemLink, weights, fallbackIlvl, bagID, slot, invSlot, specKey, equipLoc)
    local stats, specialEffects = getCombinedItemStats(itemLink, fallbackIlvl, bagID, slot, invSlot)

    -- Always compute live stat score (handles random-suffix items like "of the Bandit" / "of the Monkey"
    -- whose base DB entry has no stats, plus any custom/modified items).
    local isCasterSpec = ((weights.ITEM_MOD_SPELL_POWER_SHORT or 0) >= 1.8)
        or ((weights.ITEM_MOD_SPELL_HEALING_DONE_SHORT or 0) >= 1.8)
    local itemSP = (stats.ITEM_MOD_SPELL_POWER_SHORT or 0)
        + (stats.ITEM_MOD_SPELL_DAMAGE_DONE_SHORT or 0)
        + (stats.ITEM_MOD_SPELL_HEALING_DONE_SHORT or 0)
    local itemPhys = (stats.ITEM_MOD_STRENGTH_SHORT or 0)
        + (stats.ITEM_MOD_AGILITY_SHORT or 0)
        + (stats.ITEM_MOD_ATTACK_POWER_SHORT or 0)
        + (stats.ITEM_MOD_FERAL_ATTACK_POWER_SHORT or 0)
    local isPureCasterItem = (itemSP > 0 and itemPhys == 0)
    local isPurePhysItem = (itemPhys > 0 and itemSP == 0)

    local liveScore = 0
    local hasWeightedStat = false

    for statKey, value in pairs(stats) do
        local w = weights[statKey]
        if w and value and value ~= 0 then
            local skipCrossRole = false
            if statKey == "ITEM_MOD_CRIT_RATING_SHORT" or statKey == "ITEM_MOD_HIT_RATING_SHORT" then
                if (not isCasterSpec and isPureCasterItem) or (isCasterSpec and isPurePhysItem) then
                    skipCrossRole = true
                end
            end
            if not skipCrossRole then
                liveScore = liveScore + (value * w)
                hasWeightedStat = true
            end
        end
    end

    -- Fallback tiny ilvl tiebreaker when item has no weighted raw stats or equip effects
    if not hasWeightedStat and fallbackIlvl and fallbackIlvl > 0 then
        liveScore = fallbackIlvl * 0.25
    end

    local isRandomSuffix = hasRandomSuffix(itemLink)

    -- Prefer pre-computed WoW Forever ItemRankingsDB score for fixed-stat items
    -- (includes full Equip/Use/Proc & school SP analysis), unless the item has a random suffix
    -- or live stats clearly exceed an unpopulated base DB record.
    local dbRank = nil
    local itemID = extractItemID(itemLink)
    if (not isRandomSuffix) and ns.ItemRankingsDB and ns.ItemRankingsDB.GetItemRank and specKey and itemID then
        dbRank = ns.ItemRankingsDB.GetItemRank(specKey, itemID, equipLoc)
    end

    if dbRank and dbRank.score then
        if hasWeightedStat and dbRank.score <= 5.0 and liveScore > (dbRank.score + 4.0) then
            return liveScore, stats, true, specialEffects, nil
        end
        return dbRank.score, stats, true, specialEffects, dbRank
    end

    return liveScore, stats, hasWeightedStat, specialEffects, nil
end

local function formatStatDiffSummary(itemStats, baseStats, weights, wantPositive)
    local diffs = {}
    local seen = {}

    for statKey, w in pairs(weights) do
        if w and w > 0 then
            seen[statKey] = true
            local itemVal = itemStats[statKey] or 0
            local baseVal = baseStats[statKey] or 0
            local delta = itemVal - baseVal
            if delta ~= 0 then
                local weighted = delta * w
                if (wantPositive and weighted > 0) or ((not wantPositive) and weighted < 0) then
                    table.insert(diffs, {
                        key = statKey,
                        label = STAT_LABELS[statKey] or statKey,
                        delta = delta,
                        impact = math.abs(weighted),
                    })
                end
            end
        end
    end

    table.sort(diffs, function(a, b)
        return a.impact > b.impact
    end)

    local parts = {}
    for i = 1, math.min(3, #diffs) do
        local d = diffs[i]
        local sign = d.delta > 0 and "+" or ""
        local valStr
        if d.key == "ITEM_MOD_DAMAGE_PER_SECOND_SHORT" then
            valStr = string.format("%s%.1f %s", sign, d.delta, d.label)
        else
            valStr = string.format("%s%d %s", sign, math.floor(d.delta + 0.5), d.label)
        end
        table.insert(parts, valStr)
    end

    return parts
end

-- Build a map of Equipment Manager set items per character inventory slot (1..19):
--   setSlotItems[invSlot] = { { link = ..., setName = ..., ilvl = ... }, ... }
function Evaluator.BuildEquipmentSetSlotIndex()
    local slotMap = {}
    if not C_EquipmentSet or not C_EquipmentSet.GetEquipmentSetIDs then
        return slotMap
    end

    local setIDs = C_EquipmentSet.GetEquipmentSetIDs()
    if not setIDs then
        return slotMap
    end

    for _, setID in ipairs(setIDs) do
        local setName = C_EquipmentSet.GetEquipmentSetInfo(setID) or ("Set #" .. tostring(setID))
        local locations = C_EquipmentSet.GetItemLocations and C_EquipmentSet.GetItemLocations(setID)
        local itemIDs = C_EquipmentSet.GetItemIDs and C_EquipmentSet.GetItemIDs(setID)

        if locations then
            for invSlot, loc in pairs(locations) do
                local link = nil
                local unpacked = Compat.UnpackEquipmentLocation(loc)
                if unpacked then
                    if unpacked.isPlayer and unpacked.slot and GetInventoryItemLink then
                        link = GetInventoryItemLink("player", unpacked.slot)
                    elseif unpacked.isBags and unpacked.bag ~= nil and unpacked.slot ~= nil then
                        local bagInfo = Compat.GetContainerItemInfo(unpacked.bag, unpacked.slot)
                        link = bagInfo and bagInfo.hyperlink or nil
                    end
                end
                if not link and itemIDs and itemIDs[invSlot] and itemIDs[invSlot] > 0 then
                    local _, itemLink = Compat.GetItemInfo(itemIDs[invSlot])
                    link = itemLink
                end
                if link then
                    local ilvl = Compat.GetDetailedItemLevelInfo(link) or 0
                    slotMap[invSlot] = slotMap[invSlot] or {}
                    table.insert(slotMap[invSlot], {
                        link = link,
                        setName = setName,
                        ilvl = ilvl,
                    })
                end
            end
        end
    end

    return slotMap
end

-- Evaluate a bag equipment item against currently equipped gear AND Equipment Manager sets.
-- Returns an evaluation table:
--   { status = "upgrade"|"sidegrade"|"downgrade"|"unusable", pctDiff = number,
--     shortReason = string, tooltipLines = { string, ... }, specLabel = string }
function Evaluator.EvaluateEquipment(entry, slots, specProfile, setSlotIndex)
    if entry.isUnusable then
        return {
            status = "unusable",
            pctDiff = 0,
            shortReason = nil,
            specLabel = specProfile.label,
            tooltipLines = {
                string.format("Spec: %s (%s)", specProfile.label, specProfile.priority),
                "|cffff5555Cannot be used by this character.|r",
            },
        }
    end

    if not slots or #slots == 0 then
        return nil
    end

    local weights = specProfile.weights
    local specKey = specProfile.specKey
    local itemScore, itemStats, itemHasStats, itemSpecialEffects, itemDBRank =
        Evaluator.ScoreItem(entry.link, weights, entry.ilvl, entry.bag, entry.slot, nil, specKey, entry.equipLoc)

    -- 1. Find equipped comparison baseline (for 2-slot items like rings/trinkets, compare against the weaker equipped slot)
    local equippedBaseline = nil
    local hasEmptySlot = false
    for _, invSlot in ipairs(slots) do
        local eqLink = GetInventoryItemLink and GetInventoryItemLink("player", invSlot)
        if not eqLink then
            hasEmptySlot = true
        else
            local eqIlvl = Compat.GetDetailedItemLevelInfo(eqLink) or 0
            local _, _, _, _, _, _, _, _, eqLoc = Compat.GetItemInfo(eqLink)
            local eqScore, eqStats, eqHasStats, _, eqDBRank =
                Evaluator.ScoreItem(eqLink, weights, eqIlvl, nil, nil, invSlot, specKey, eqLoc or entry.equipLoc)
            if (not equippedBaseline) or eqScore < equippedBaseline.score then
                equippedBaseline = {
                    link = eqLink,
                    score = eqScore,
                    stats = eqStats,
                    hasStats = eqHasStats,
                    ilvl = eqIlvl,
                    dbRank = eqDBRank,
                    source = "equipped",
                }
            end
        end
    end

    -- 2. Find best Equipment Manager set item across those slots
    local bestSetBaseline = nil
    if setSlotIndex then
        for _, invSlot in ipairs(slots) do
            local setEntries = setSlotIndex[invSlot]
            if setEntries then
                for _, se in ipairs(setEntries) do
                    local _, _, _, _, _, _, _, _, seLoc = Compat.GetItemInfo(se.link)
                    local sScore, sStats, sHasStats, _, sDBRank =
                        Evaluator.ScoreItem(se.link, weights, se.ilvl, nil, nil, nil, specKey, seLoc or entry.equipLoc)
                    if (not bestSetBaseline) or sScore > bestSetBaseline.score then
                        bestSetBaseline = {
                            link = se.link,
                            score = sScore,
                            stats = sStats,
                            hasStats = sHasStats,
                            ilvl = se.ilvl,
                            dbRank = sDBRank,
                            setName = se.setName,
                            source = "set '" .. se.setName .. "'",
                        }
                    end
                end
            end
        end
    end

    -- Choose primary comparison baseline:
    -- If player has an empty slot and no better set piece, it's an immediate upgrade.
    if hasEmptySlot and (not bestSetBaseline or itemScore > bestSetBaseline.score) then
        local topGains = formatStatDiffSummary(itemStats, {}, weights, true)
        local statText = #topGains > 0 and (": " .. table.concat(topGains, ", ")) or ""
        local emptyLines = {
            string.format("Spec: %s (%s)", specProfile.label, specProfile.priority),
        }
        if itemDBRank and itemDBRank.rank then
            local totalStr = itemDBRank.slotTotal and (" / " .. itemDBRank.slotTotal) or ""
            local slotStr = itemDBRank.slotName and (" " .. itemDBRank.slotName) or ""
            table.insert(emptyLines, string.format(
                "|cffffd100Forever DB Rank: [#%d%s]%s (Score %.1f)|r",
                itemDBRank.rank, totalStr, slotStr, itemDBRank.score or itemScore
            ))
        end
        table.insert(emptyLines, "|cff33ff66Upgrade: Fills an empty equipment slot|r" .. statText)
        return {
            status = "upgrade",
            pctDiff = 100,
            itemScore = itemScore,
            itemRank = itemDBRank and itemDBRank.rank or nil,
            slotTotal = itemDBRank and itemDBRank.slotTotal or nil,
            shortReason = "Empty slot upgrade" .. statText,
            specLabel = specProfile.label,
            tooltipLines = emptyLines,
        }
    end

    -- Pick the stronger of equipped vs best set item as the bar to beat
    local baseline = equippedBaseline
    local comparedBoth = false
    if bestSetBaseline then
        if not baseline or bestSetBaseline.score > baseline.score then
            baseline = bestSetBaseline
        else
            comparedBoth = true
        end
    end

    if not baseline then
        return nil
    end

    local diff = itemScore - baseline.score
    local pctDiff = 0
    if baseline.score > 0 then
        pctDiff = math.floor(((diff / baseline.score) * 100) + 0.5)
    elseif itemScore > 0 then
        pctDiff = 100
    end

    local status
    if pctDiff >= 3 or (diff > 1.5 and baseline.score <= 0) then
        status = "upgrade"
    elseif pctDiff <= -3 or (diff < -1.5 and itemScore <= 0) then
        status = "downgrade"
    else
        status = "sidegrade"
    end

    local targetLabel = comparedBoth and "equipped & sets" or baseline.source
    local topStats
    if status == "upgrade" then
        topStats = formatStatDiffSummary(itemStats, baseline.stats, weights, true)
    elseif status == "downgrade" then
        topStats = formatStatDiffSummary(itemStats, baseline.stats, weights, false)
    else
        local gains = formatStatDiffSummary(itemStats, baseline.stats, weights, true)
        local losses = formatStatDiffSummary(itemStats, baseline.stats, weights, false)
        topStats = {}
        if gains[1] then table.insert(topStats, gains[1]) end
        if losses[1] then table.insert(topStats, losses[1]) end
    end

    local statSummary = #topStats > 0 and table.concat(topStats, ", ") or
        ((not itemHasStats) and "no priority stats for spec" or string.format("ilvl %d vs %d", entry.ilvl or 0, baseline.ilvl or 0))

    -- Append non-regular DB effect explanation when relevant (e.g. "+Proc: +200 Str (12s)" or "vs +6 Swords")
    local itemEff = itemDBRank and itemDBRank.effectNote
    local baseEff = baseline.dbRank and baseline.dbRank.effectNote
    if status == "upgrade" and itemEff and itemEff ~= baseEff then
        statSummary = statSummary .. " | +" .. itemEff
    elseif status == "downgrade" and baseEff and baseEff ~= itemEff then
        statSummary = statSummary .. " | loses " .. baseEff
    end

    local shortReason
    if status == "upgrade" then
        shortReason = string.format("Better than %s (+%d%%): %s", targetLabel, pctDiff, statSummary)
    elseif status == "downgrade" then
        shortReason = string.format("Worse than %s (%d%%): %s", targetLabel, pctDiff, statSummary)
    else
        shortReason = string.format("Similar to %s (%+d%%): %s", targetLabel, pctDiff, statSummary)
    end

    -- Build rich tooltip breakdown lines
    local tooltipLines = {
        string.format("|cff00ccffForeverBagSweep (%s)|r", specProfile.label),
        string.format("|cffaaaaaaPriority: %s|r", specProfile.priority),
    }

    if itemDBRank and itemDBRank.rank then
        local totalStr = itemDBRank.slotTotal and (" / " .. itemDBRank.slotTotal) or ""
        local slotStr = itemDBRank.slotName and (" " .. itemDBRank.slotName) or ""
        table.insert(tooltipLines, string.format(
            "|cffffd100Forever DB Rank: [#%d%s]%s (Score %.1f)|r",
            itemDBRank.rank, totalStr, slotStr, itemDBRank.score or itemScore
        ))
    end

    if status == "upgrade" then
        table.insert(tooltipLines, string.format("|cff33ff66Upgrade (+%d%% vs %s)|r — %s", pctDiff, targetLabel, statSummary))
    elseif status == "downgrade" then
        table.insert(tooltipLines, string.format("|cffff7777Downgrade (%d%% vs %s)|r — %s", pctDiff, targetLabel, statSummary))
    else
        table.insert(tooltipLines, string.format("|cffffd100Sidegrade (%+d%% vs %s)|r — %s", pctDiff, targetLabel, statSummary))
    end

    if equippedBaseline and equippedBaseline.link then
        local eqDiffPct = equippedBaseline.score > 0
            and math.floor((((itemScore - equippedBaseline.score) / equippedBaseline.score) * 100) + 0.5) or 0
        local eqRankStr = (equippedBaseline.dbRank and equippedBaseline.dbRank.rank)
            and string.format(" [#%d]", equippedBaseline.dbRank.rank) or ""
        table.insert(tooltipLines, string.format("vs Equipped %s%s: %+d%%", equippedBaseline.link, eqRankStr, eqDiffPct))
    end
    if bestSetBaseline and bestSetBaseline.link and (not equippedBaseline or bestSetBaseline.link ~= equippedBaseline.link) then
        local setDiffPct = bestSetBaseline.score > 0
            and math.floor((((itemScore - bestSetBaseline.score) / bestSetBaseline.score) * 100) + 0.5) or 0
        local setRankStr = (bestSetBaseline.dbRank and bestSetBaseline.dbRank.rank)
            and string.format(" [#%d]", bestSetBaseline.dbRank.rank) or ""
        table.insert(tooltipLines, string.format("vs Set '%s' %s%s: %+d%%", bestSetBaseline.setName, bestSetBaseline.link, setRankStr, setDiffPct))
    end
    if itemEff then
        table.insert(tooltipLines, "|cff33ff66Item Effect: " .. itemEff .. "|r")
    elseif itemSpecialEffects and #itemSpecialEffects > 0 then
        table.insert(tooltipLines, "|cff33ff66Includes Equip/Use effect in score|r")
    end
    if baseEff and baseEff ~= itemEff then
        table.insert(tooltipLines, "|cffaaaaaaCurrent Effect: " .. baseEff .. "|r")
    end

    return {
        status = status,
        pctDiff = pctDiff,
        itemScore = itemScore,
        baseScore = baseline.score,
        itemRank = itemDBRank and itemDBRank.rank or nil,
        slotTotal = itemDBRank and itemDBRank.slotTotal or nil,
        baseRank = baseline.dbRank and baseline.dbRank.rank or nil,
        itemEffect = itemEff,
        comparedTo = targetLabel,
        shortReason = shortReason,
        specLabel = specProfile.label,
        tooltipLines = tooltipLines,
    }
end

-- Slot definitions for optimal suggested set builder
local SUGGEST_SLOT_ORDER = {
    { id = 1,  label = "Head" },
    { id = 2,  label = "Neck" },
    { id = 3,  label = "Shoulder" },
    { id = 15, label = "Back" },
    { id = 5,  label = "Chest" },
    { id = 9,  label = "Wrist" },
    { id = 10, label = "Hands" },
    { id = 6,  label = "Waist" },
    { id = 7,  label = "Legs" },
    { id = 8,  label = "Feet" },
    { id = 11, label = "Finger 1" },
    { id = 12, label = "Finger 2" },
    { id = 13, label = "Trinket 1" },
    { id = 14, label = "Trinket 2" },
    { id = 16, label = "Main Hand" },
    { id = 17, label = "Off Hand" },
    { id = 18, label = "Ranged" },
}

local EQUIP_LOC_SLOTS = {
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

-- Build an optimal gear set for the given (or active) specProfile using
-- all currently equipped gear + all usable equippable items in player bags.
function Evaluator.BuildSuggestedSet(specProfile)
    specProfile = specProfile or Evaluator.GetPlayerSpecProfile()
    local weights = specProfile.weights
    local playerLevel = UnitLevel and UnitLevel("player") or 60

    local equippedBySlot = {}
    local candidatesBySlot = {}
    local twoHandCandidates = {}
    local mainHandCandidates = {}
    local offHandCandidates = {}

    local function addCandidate(cand)
        local loc = cand.equipLoc
        local slots = loc and EQUIP_LOC_SLOTS[loc]
        if not slots then
            return
        end
        if loc == "INVTYPE_2HWEAPON" then
            table.insert(twoHandCandidates, cand)
        elseif loc == "INVTYPE_WEAPONMAINHAND" then
            table.insert(mainHandCandidates, cand)
        elseif loc == "INVTYPE_WEAPONOFFHAND" or loc == "INVTYPE_SHIELD" or loc == "INVTYPE_HOLDABLE" then
            table.insert(offHandCandidates, cand)
        elseif loc == "INVTYPE_WEAPON" then
            table.insert(mainHandCandidates, cand)
            table.insert(offHandCandidates, cand)
        else
            for _, sID in ipairs(slots) do
                candidatesBySlot[sID] = candidatesBySlot[sID] or {}
                table.insert(candidatesBySlot[sID], cand)
            end
        end
    end

    -- 1. Collect currently equipped items (slots 1..18)
    for _, slotDef in ipairs(SUGGEST_SLOT_ORDER) do
        local invSlot = slotDef.id
        local eqLink = GetInventoryItemLink and GetInventoryItemLink("player", invSlot)
        if eqLink then
            local name, _, quality, baseIlvl, _, _, _, _, equipLoc, iconTex = Compat.GetItemInfo(eqLink)
            if name and equipLoc then
                local ilvl = Compat.GetDetailedItemLevelInfo(eqLink) or baseIlvl or 0
                local score, stats, _, _, dbRank = Evaluator.ScoreItem(eqLink, weights, ilvl, nil, nil, invSlot, specProfile.specKey, equipLoc)
                local cand = {
                    uid = "eq:" .. invSlot,
                    source = "equipped",
                    invSlot = invSlot,
                    link = eqLink,
                    name = name,
                    icon = iconTex,
                    quality = quality or 1,
                    ilvl = ilvl,
                    equipLoc = equipLoc,
                    score = score,
                    stats = stats,
                    dbRank = dbRank,
                    isBoE = false,
                }
                equippedBySlot[invSlot] = cand
                addCandidate(cand)
            end
        end
    end

    -- 2. Collect all usable equippable items in player bags
    local bags = Compat.GetPlayerBagIndices()
    for _, bagID in ipairs(bags) do
        local numSlots = Compat.GetContainerNumSlots(bagID)
        for slot = 1, numSlots do
            local info = Compat.GetContainerItemInfo(bagID, slot)
            if info and info.itemID and not info.isLocked then
                local itemLink = info.hyperlink
                local name, _, quality, baseIlvl, itemMinLevel, _, _, _, equipLoc, iconTex, _, _, _, bindType =
                    Compat.GetItemInfo(itemLink or info.itemID)
                if name and equipLoc and EQUIP_LOC_SLOTS[equipLoc] then
                    local isUnusable = Compat.GetBagItemUnusableReason(bagID, slot, itemMinLevel, playerLevel)
                    if not isUnusable then
                        local ilvl = Compat.GetDetailedItemLevelInfo(itemLink or info.itemID) or baseIlvl or 0
                        local isBound = Compat.IsBound(bagID, slot, info)
                        local isBoE = (bindType == 2) and (not isBound)
                        local score, stats, _, _, dbRank = Evaluator.ScoreItem(itemLink or info.itemID, weights, ilvl, bagID, slot, nil, specProfile.specKey, equipLoc)
                        local cand = {
                            uid = "bag:" .. bagID .. ":" .. slot,
                            source = "bag",
                            bag = bagID,
                            slot = slot,
                            itemID = info.itemID,
                            link = itemLink or name,
                            name = name,
                            icon = info.iconFileID or iconTex,
                            quality = info.quality ~= nil and info.quality or (quality or 1),
                            ilvl = ilvl,
                            equipLoc = equipLoc,
                            score = score,
                            stats = stats,
                            dbRank = dbRank,
                            isBound = isBound,
                            isBoE = isBoE,
                        }
                        addCandidate(cand)
                    end
                end
            end
        end
    end

    local function sortByScore(list)
        table.sort(list, function(a, b)
            if math.abs(a.score - b.score) > 0.01 then
                return a.score > b.score
            end
            -- Prefer already-equipped item on exact ties to avoid pointless swaps
            if a.source ~= b.source then
                return a.source == "equipped"
            end
            if a.ilvl ~= b.ilvl then
                return a.ilvl > b.ilvl
            end
            return a.name < b.name
        end)
    end

    local chosenBySlot = {}

    -- Solve single slots (1, 2, 3, 5, 6, 7, 8, 9, 10, 15, 18)
    for _, sID in ipairs({ 1, 2, 3, 5, 6, 7, 8, 9, 10, 15, 18 }) do
        local list = candidatesBySlot[sID]
        if list and #list > 0 then
            sortByScore(list)
            chosenBySlot[sID] = list[1]
        end
    end

    -- Solve paired slots (Rings 11/12, Trinkets 13/14) picking top 2 distinct instances
    local function solvePair(slotA, slotB)
        local pool = {}
        local seenUID = {}
        for _, sID in ipairs({ slotA, slotB }) do
            for _, cand in ipairs(candidatesBySlot[sID] or {}) do
                if not seenUID[cand.uid] then
                    seenUID[cand.uid] = true
                    table.insert(pool, cand)
                end
            end
        end
        sortByScore(pool)
        local top1, top2 = pool[1], pool[2]
        if top1 and top2 then
            -- Keep items in their existing equipped slot if already worn in slotA or slotB
            if top1.source == "equipped" and top1.invSlot == slotB then
                chosenBySlot[slotB] = top1
                chosenBySlot[slotA] = top2
            elseif top2.source == "equipped" and top2.invSlot == slotA then
                chosenBySlot[slotA] = top2
                chosenBySlot[slotB] = top1
            else
                chosenBySlot[slotA] = top1
                chosenBySlot[slotB] = top2
            end
        elseif top1 then
            chosenBySlot[slotA] = top1
        end
    end
    solvePair(11, 12)
    solvePair(13, 14)

    -- Solve Weapons (16 & 17): best 2H vs best MH + OH/Shield combo
    sortByScore(twoHandCandidates)
    sortByScore(mainHandCandidates)
    sortByScore(offHandCandidates)

    local best2H = twoHandCandidates[1]
    local best2HScore = best2H and best2H.score or -1

    local bestMH, bestOH = nil, nil
    local bestComboScore = -1
    for _, mh in ipairs(mainHandCandidates) do
        if mh.score > bestComboScore then
            bestComboScore = mh.score
            bestMH = mh
            bestOH = nil
        end
        for _, oh in ipairs(offHandCandidates) do
            if oh.uid ~= mh.uid then
                local total = mh.score + oh.score
                if total > bestComboScore then
                    bestComboScore = total
                    bestMH = mh
                    bestOH = oh
                end
            end
        end
    end

    if best2H and best2HScore >= bestComboScore then
        chosenBySlot[16] = best2H
        chosenBySlot[17] = nil
    else
        chosenBySlot[16] = bestMH
        chosenBySlot[17] = bestOH
    end

    -- Assemble ordered display list with comparison stats vs currently equipped
    local rows = {}
    local swapCount = 0
    local totalCurrentScore = 0
    local totalSuggestedScore = 0

    for _, slotDef in ipairs(SUGGEST_SLOT_ORDER) do
        local sID = slotDef.id
        local chosen = chosenBySlot[sID]
        local current = equippedBySlot[sID]

        if current then
            totalCurrentScore = totalCurrentScore + current.score
        end

        if chosen then
            totalSuggestedScore = totalSuggestedScore + chosen.score
            local isAlreadyInSlot = (chosen.source == "equipped" and chosen.invSlot == sID)
            local isSwap = (not isAlreadyInSlot) and (chosen.source == "bag")
            -- Avoid recommending a swap if the bag item has essentially identical score to current equipped
            if isSwap and current and (chosen.score - current.score) <= 0.5 then
                chosen = current
                isSwap = false
                isAlreadyInSlot = true
            end

            if isSwap then
                swapCount = swapCount + 1
            end

            local pctGain = 0
            local statDiffStr = ""
            if isSwap then
                if current and current.score > 0 then
                    pctGain = math.floor((((chosen.score - current.score) / current.score) * 100) + 0.5)
                else
                    pctGain = 100
                end
                local gains = formatStatDiffSummary(chosen.stats, current and current.stats or {}, weights, true)
                statDiffStr = #gains > 0 and table.concat(gains, ", ") or string.format("ilvl %d", chosen.ilvl or 0)
            end

            local reason
            if isSwap then
                if current then
                    reason = string.format("From Bag (+%d%% vs equipped): %s", pctGain, statDiffStr)
                else
                    reason = string.format("From Bag (fills empty slot): %s", statDiffStr)
                end
            else
                reason = "Currently equipped — best for " .. specProfile.label
            end

            local tooltipLines = {
                string.format("|cff00ccffSuggested for %s|r", specProfile.label),
                string.format("|cffaaaaaaPriority: %s|r", specProfile.priority),
            }
            if chosen.dbRank and chosen.dbRank.rank then
                local tot = chosen.dbRank.slotTotal and (" / " .. chosen.dbRank.slotTotal) or ""
                table.insert(tooltipLines, string.format("|cffffd100Forever DB Rank: [#%d%s] (Score %.1f)|r",
                    chosen.dbRank.rank, tot, chosen.dbRank.score or chosen.score))
            end
            if isSwap then
                table.insert(tooltipLines, string.format("|cff33ff66Swap from Bag (+%d%%)|r — %s", pctGain, statDiffStr))
                if current and current.link then
                    table.insert(tooltipLines, "Replaces: " .. current.link)
                end
            else
                table.insert(tooltipLines, "|cff4ce666Already equipped in " .. slotDef.label .. "|r")
            end

            table.insert(rows, {
                invSlot = sID,
                slotLabel = slotDef.label,
                chosen = chosen,
                current = current,
                isSwap = isSwap,
                pctGain = pctGain,
                reason = reason,
                -- Standard UI row fields for seamless hover/rendering
                bag = chosen.bag,
                slot = chosen.slot,
                slotKey = (chosen.bag ~= nil and chosen.slot ~= nil) and (chosen.bag .. ":" .. chosen.slot) or nil,
                itemID = chosen.itemID,
                name = chosen.name,
                link = chosen.link,
                icon = chosen.icon,
                ilvl = chosen.ilvl,
                isBound = chosen.isBound,
                isBoE = chosen.isBoE,
                isEquippable = true,
                eval = {
                    tooltipLines = tooltipLines,
                    itemRank = chosen.dbRank and chosen.dbRank.rank or nil,
                    slotTotal = chosen.dbRank and chosen.dbRank.slotTotal or nil,
                    baseRank = current and current.dbRank and current.dbRank.rank or nil,
                },
            })
        end
    end

    -- Put bag swaps at the top so recommended changes are immediately visible
    table.sort(rows, function(a, b)
        if a.isSwap ~= b.isSwap then
            return a.isSwap
        end
        return a.invSlot < b.invSlot
    end)

    local totalPctGain = 0
    if totalCurrentScore > 0 and totalSuggestedScore > totalCurrentScore then
        totalPctGain = math.floor((((totalSuggestedScore - totalCurrentScore) / totalCurrentScore) * 100) + 0.5)
    end

    return {
        specProfile = specProfile,
        rows = rows,
        swapCount = swapCount,
        totalPctGain = totalPctGain,
    }
end

-- Global GameTooltip rank injection so equipped gear, bag items, loot, vendor,
-- and Shift-comparison tooltips all display [Forever DB Rank] for easy comparison.
local tooltipHooksInitialized = false

local function tooltipAlreadyHasRank(tooltip)
    local name = tooltip and tooltip.GetName and tooltip:GetName()
    if not name or not tooltip.NumLines then
        return false
    end
    local num = tooltip:NumLines() or 0
    local startLine = math.max(1, num - 8)
    for i = startLine, num do
        local fs = _G[name .. "TextLeft" .. i]
        local txt = fs and fs:GetText()
        if txt and txt:find("Forever DB Rank:", 1, true) then
            return true
        end
    end
    return false
end

function Evaluator.AppendTooltipRank(tooltip, itemLinkOrID)
    if ns.suppressGlobalTooltipRank or not tooltip or not itemLinkOrID then
        return
    end
    if not ns.ItemRankingsDB or not ns.ItemRankingsDB.GetItemRank then
        return
    end
    if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip
        and tooltip ~= ShoppingTooltip1 and tooltip ~= ShoppingTooltip2 then
        return
    end
    if tooltipAlreadyHasRank(tooltip) then
        return
    end

    local itemID = extractItemID(itemLinkOrID)
    if not itemID then
        return
    end

    local _, _, _, baseIlvl, _, _, _, _, equipLoc = Compat.GetItemInfo(itemLinkOrID)
    if not equipLoc or not EQUIP_LOC_SLOTS[equipLoc] then
        return
    end

    local specProfile = Evaluator.GetPlayerSpecProfile()
    if not specProfile or not specProfile.specKey then
        return
    end

    local ilvl = Compat.GetDetailedItemLevelInfo(itemLinkOrID) or baseIlvl or 0
    local itemScore, _, _, _, dbRank = Evaluator.ScoreItem(
        itemLinkOrID, specProfile.weights, ilvl, nil, nil, nil, specProfile.specKey, equipLoc
    )
    if (not dbRank or not dbRank.rank) and (not itemScore or itemScore <= 0) then
        return
    end

    tooltip:AddLine(" ")
    tooltip:AddLine(string.format("|cff00ccffForeverBagSweep|r |cffaaaaaa(%s)|r", specProfile.label))
    if dbRank and dbRank.rank then
        local totalStr = dbRank.slotTotal and (" / " .. dbRank.slotTotal) or ""
        local slotStr = dbRank.slotName and (" " .. dbRank.slotName) or ""
        tooltip:AddLine(string.format(
            "|cffffd100Forever DB Rank: [#%d%s]%s (Score %.1f)|r",
            dbRank.rank, totalStr, slotStr, dbRank.score or itemScore
        ))
    else
        tooltip:AddLine(string.format(
            "|cffffd100Forever DB Rank: [Random Suffix] (Live Score %.1f)|r",
            itemScore
        ))
    end

    -- Compare against currently equipped item in the matching slot(s) unless this tooltip IS already an equipped item
    local isShoppingTip = (tooltip == ShoppingTooltip1 or tooltip == ShoppingTooltip2)
    local owner = tooltip.GetOwner and tooltip:GetOwner()
    local ownerName = owner and owner.GetName and owner:GetName() or ""
    local isCharSlotOwner = ownerName:find("^Character.+Slot$") ~= nil

    if not isShoppingTip and not isCharSlotOwner then
        local slots = EQUIP_LOC_SLOTS[equipLoc]
        local weakEqLink, weakEqScore, weakEqRank = nil, nil, nil
        for _, invSlot in ipairs(slots) do
            local eqLink = GetInventoryItemLink and GetInventoryItemLink("player", invSlot)
            if eqLink then
                local eqID = extractItemID(eqLink)
                if eqID and eqID ~= itemID then
                    local _, _, _, eqBaseIlvl, _, _, _, _, eqLoc = Compat.GetItemInfo(eqLink)
                    local eqIlvl = Compat.GetDetailedItemLevelInfo(eqLink) or eqBaseIlvl or 0
                    local eqScore, _, _, _, eqRank = Evaluator.ScoreItem(
                        eqLink, specProfile.weights, eqIlvl, nil, nil, invSlot, specProfile.specKey, eqLoc or equipLoc
                    )
                    if eqScore and ((not weakEqScore) or eqScore < weakEqScore) then
                        weakEqLink = eqLink
                        weakEqScore = eqScore
                        weakEqRank = eqRank
                    end
                end
            end
        end
        if weakEqLink and weakEqScore then
            local diffPct = (weakEqScore > 0)
                and math.floor((((itemScore - weakEqScore) / weakEqScore) * 100) + 0.5) or 0
            local pctColor = diffPct >= 3 and "|cff33ff66" or (diffPct <= -3 and "|cffff7777" or "|cffffd100")
            local eqTag = (weakEqRank and weakEqRank.rank)
                and string.format(" [#%d]", weakEqRank.rank)
                or string.format(" [Score %.1f]", weakEqScore)
            tooltip:AddLine(string.format(
                "vs Equipped %s%s: %s%+d%%|r",
                weakEqLink, eqTag, pctColor, diffPct
            ))
        end
    end

    if dbRank and dbRank.effectNote and dbRank.effectNote ~= "" then
        tooltip:AddLine("|cff33ff66Effect: " .. dbRank.effectNote .. "|r", 0.2, 1, 0.4, true)
    end
end

function Evaluator.InitTooltipHooks()
    if tooltipHooksInitialized then
        return
    end
    tooltipHooksInitialized = true

    if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall
        and Enum and Enum.TooltipDataType and Enum.TooltipDataType.Item then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
            local itemLink = data and (data.hyperlink or data.id)
            if not itemLink and tooltip and tooltip.GetItem then
                local _, link = tooltip:GetItem()
                itemLink = link
            end
            if itemLink then
                Evaluator.AppendTooltipRank(tooltip, itemLink)
            end
        end)
    else
        local tips = { GameTooltip, ItemRefTooltip, ShoppingTooltip1, ShoppingTooltip2 }
        for _, tip in ipairs(tips) do
            if tip and tip.HookScript then
                tip:HookScript("OnTooltipSetItem", function(self)
                    local _, link = self:GetItem()
                    if link then
                        Evaluator.AppendTooltipRank(self, link)
                    end
                end)
            end
        end
    end
end
