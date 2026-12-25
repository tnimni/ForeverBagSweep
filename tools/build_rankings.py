#!/usr/bin/env python3
"""
ForeverBagSweep — WoW Forever Item Ranking Builder

Reads all equippable items from the WoW Forever SQLite database
(data/wow-forever-db/wow_forever.db), merges any custom/future items from
tools/custom_items.json, scores every usable item per (Class, Spec, Slot)
including Equip:/Use:/Chance-on-hit effects and school-specific spell power,
and outputs:
  1. ForeverBagSweep/ItemRankingsDB.lua  (compact O(1) lookup table for in-game addon)
  2. data/wow-forever-db/rankings_summary.json  (top BiS per class/spec/slot for inspection)

Re-run anytime after updating wow_forever.db or adding entries to tools/custom_items.json:
  python3 tools/build_rankings.py
"""

import json
import math
import os
import re
import sqlite3
from collections import defaultdict
from datetime import datetime, timezone

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DB_PATH = os.path.join(REPO_ROOT, "data", "wow-forever-db", "wow_forever.db")
CUSTOM_ITEMS_PATH = os.path.join(REPO_ROOT, "tools", "custom_items.json")
LUA_OUT_PATH = os.path.join(REPO_ROOT, "ForeverBagSweep", "ItemRankingsDB.lua")
JSON_OUT_PATH = os.path.join(REPO_ROOT, "data", "wow-forever-db", "rankings_summary.json")

# Class bitmasks (standard WoW class IDs)
CLASS_BITS = {
    "WARRIOR": 1 << (1 - 1),
    "PALADIN": 1 << (2 - 1),
    "HUNTER":  1 << (3 - 1),
    "ROGUE":   1 << (4 - 1),
    "PRIEST":  1 << (5 - 1),
    "SHAMAN":  1 << (7 - 1),
    "MAGE":    1 << (8 - 1),
    "WARLOCK": 1 << (9 - 1),
    "DRUID":   1 << (11 - 1),
}

CLASS_DISPLAY = {
    "WARRIOR": "Warrior",
    "PALADIN": "Paladin",
    "HUNTER":  "Hunter",
    "ROGUE":   "Rogue",
    "PRIEST":  "Priest",
    "SHAMAN":  "Shaman",
    "MAGE":    "Mage",
    "WARLOCK": "Warlock",
    "DRUID":   "Druid",
}

EXCLUDED_SLOTS = {"", "Non-equippable", "Bag", "Shirt", "Tabard", "Ammo"}

# Spec definitions: (specKey, classFile, specName, schoolPrefs, weights)
# Note: hit, crit, haste, dodge, parry, block in wow_forever.db are RATING values
# (1% hit ≈ 10 rating, 1% crit ≈ 14 rating), so weights are per-rating point!
SPEC_DEFS = [
    # WARRIOR
    ("WARRIOR_ARMS", "WARRIOR", "Arms", set(), {
        "dps": 7.5, "strength": 2.4, "attack_power": 1.0, "agility": 1.4,
        "hit": 2.6, "crit": 2.1, "haste": 1.6, "expertise": 2.0,
        "stamina": 0.5, "armor": 0.04, "weapon_skill": 7.0,
        "proc_dps": 1.3, "extra_attack": 32.0, "armor_debuff": 0.08, "use_burst": 1.0,
    }),
    ("WARRIOR_FURY", "WARRIOR", "Fury", set(), {
        "dps": 7.2, "strength": 2.4, "attack_power": 1.0, "agility": 1.5,
        "hit": 2.8, "crit": 2.2, "haste": 1.8, "expertise": 2.2,
        "stamina": 0.45, "armor": 0.03, "weapon_skill": 8.0,
        "proc_dps": 1.4, "extra_attack": 36.0, "armor_debuff": 0.08, "use_burst": 1.0,
    }),
    ("WARRIOR_PROTECTION", "WARRIOR", "Protection", set(), {
        "stamina": 2.6, "defense": 2.5, "dodge": 2.0, "parry": 2.0,
        "block": 1.6, "block_value": 1.2, "armor": 0.22, "bonus_armor": 0.25,
        "strength": 1.5, "agility": 1.2, "hit": 1.6, "expertise": 1.5,
        "dps": 3.2, "weapon_skill": 4.5, "hp5": 1.4, "self_heal": 0.035,
        "proc_dps": 0.8, "ap_debuff": 0.25, "use_burst": 1.0,
    }),

    # PALADIN
    ("PALADIN_HOLY", "PALADIN", "Holy", {"holy"}, {
        "healing": 2.4, "spell_power": 2.3, "intellect": 2.3, "mp5": 2.3,
        "spirit": 1.5, "crit": 2.0, "haste": 1.6, "stamina": 0.5, "armor": 0.03,
        "mana_restore": 0.06, "use_burst": 1.0,
    }),
    ("PALADIN_PROTECTION", "PALADIN", "Protection", {"holy"}, {
        "stamina": 2.6, "defense": 2.4, "block": 2.0, "block_value": 1.4,
        "dodge": 1.9, "parry": 1.9, "armor": 0.22, "bonus_armor": 0.25,
        "spell_power": 1.8, "spell_damage": 1.5, "strength": 1.3, "intellect": 1.0,
        "mp5": 1.2, "dps": 2.6, "hp5": 1.3, "self_heal": 0.035, "use_burst": 1.0,
    }),
    ("PALADIN_RETRIBUTION", "PALADIN", "Retribution", {"holy"}, {
        "dps": 7.0, "strength": 2.4, "attack_power": 1.0, "agility": 1.3,
        "hit": 2.5, "crit": 2.1, "haste": 1.6, "spell_power": 1.1,
        "intellect": 0.6, "stamina": 0.45, "armor": 0.03, "weapon_skill": 6.5,
        "proc_dps": 1.3, "extra_attack": 32.0, "use_burst": 1.0,
    }),

    # HUNTER
    ("HUNTER_BEAST_MASTERY", "HUNTER", "Beast Mastery", set(), {
        "dps": 7.5, "agility": 2.6, "ranged_attack_power": 1.15, "attack_power": 1.0,
        "hit": 2.6, "crit": 2.1, "haste": 1.7, "intellect": 0.6,
        "stamina": 0.45, "armor": 0.02, "weapon_skill": 5.5,
        "proc_dps": 1.2, "extra_attack": 22.0, "use_burst": 1.0,
    }),
    ("HUNTER_MARKSMANSHIP", "HUNTER", "Marksmanship", set(), {
        "dps": 7.8, "agility": 2.7, "ranged_attack_power": 1.2, "attack_power": 1.0,
        "hit": 2.6, "crit": 2.2, "haste": 1.7, "intellect": 0.55,
        "stamina": 0.4, "armor": 0.02, "weapon_skill": 6.0,
        "proc_dps": 1.2, "use_burst": 1.0,
    }),
    ("HUNTER_SURVIVAL", "HUNTER", "Survival", set(), {
        "dps": 7.4, "agility": 2.8, "ranged_attack_power": 1.1, "attack_power": 1.0,
        "hit": 2.6, "crit": 2.1, "haste": 1.5, "stamina": 0.6, "intellect": 0.5,
        "armor": 0.02, "weapon_skill": 5.5, "proc_dps": 1.2, "use_burst": 1.0,
    }),

    # ROGUE
    ("ROGUE_ASSASSINATION", "ROGUE", "Assassination", set(), {
        "dps": 7.0, "agility": 2.5, "attack_power": 1.0, "strength": 1.1,
        "hit": 2.8, "crit": 2.1, "haste": 1.8, "expertise": 2.0,
        "stamina": 0.45, "armor": 0.02, "weapon_skill": 7.5,
        "proc_dps": 1.4, "extra_attack": 34.0, "armor_debuff": 0.08, "use_burst": 1.0,
    }),
    ("ROGUE_COMBAT", "ROGUE", "Combat", set(), {
        "dps": 7.2, "agility": 2.5, "attack_power": 1.0, "strength": 1.1,
        "hit": 2.8, "crit": 2.1, "haste": 1.9, "expertise": 2.1,
        "stamina": 0.45, "armor": 0.02, "weapon_skill": 8.0,
        "proc_dps": 1.4, "extra_attack": 36.0, "armor_debuff": 0.08, "use_burst": 1.0,
    }),
    ("ROGUE_SUBTLETY", "ROGUE", "Subtlety", set(), {
        "dps": 7.0, "agility": 2.6, "attack_power": 1.0, "strength": 1.1,
        "hit": 2.6, "crit": 2.1, "haste": 1.7, "expertise": 1.9,
        "stamina": 0.5, "armor": 0.02, "weapon_skill": 7.0,
        "proc_dps": 1.3, "extra_attack": 32.0, "use_burst": 1.0,
    }),

    # PRIEST
    ("PRIEST_DISCIPLINE", "PRIEST", "Discipline", {"holy"}, {
        "healing": 2.4, "spell_power": 2.3, "intellect": 2.2, "spirit": 2.0,
        "mp5": 2.2, "crit": 1.7, "haste": 1.6, "stamina": 0.5, "armor": 0.02,
        "mana_restore": 0.06, "use_burst": 1.0,
    }),
    ("PRIEST_HOLY", "PRIEST", "Holy", {"holy"}, {
        "healing": 2.5, "spell_power": 2.3, "intellect": 2.1, "spirit": 2.1,
        "mp5": 2.2, "crit": 1.7, "haste": 1.6, "stamina": 0.45, "armor": 0.02,
        "mana_restore": 0.06, "use_burst": 1.0,
    }),
    ("PRIEST_SHADOW", "PRIEST", "Shadow", {"shadow"}, {
        "spell_power": 2.5, "spell_damage": 2.4, "school_sp": 2.4,
        "hit": 2.6, "crit": 1.9, "haste": 1.8, "intellect": 1.8,
        "spirit": 0.8, "mp5": 1.1, "stamina": 0.5, "armor": 0.02,
        "mana_restore": 0.04, "use_burst": 1.0,
    }),

    # SHAMAN
    ("SHAMAN_ELEMENTAL", "SHAMAN", "Elemental", {"nature", "fire"}, {
        "spell_power": 2.5, "spell_damage": 2.4, "school_sp": 2.3,
        "hit": 2.6, "crit": 2.1, "haste": 1.8, "intellect": 1.9,
        "mp5": 1.2, "spirit": 0.6, "stamina": 0.5, "armor": 0.03,
        "mana_restore": 0.04, "use_burst": 1.0,
    }),
    ("SHAMAN_ENHANCEMENT", "SHAMAN", "Enhancement", {"nature", "fire"}, {
        "dps": 6.8, "strength": 2.2, "agility": 2.2, "attack_power": 1.0,
        "hit": 2.6, "crit": 2.1, "haste": 1.7, "spell_power": 1.3,
        "intellect": 1.0, "stamina": 0.5, "armor": 0.03, "weapon_skill": 6.5,
        "proc_dps": 1.3, "extra_attack": 32.0, "use_burst": 1.0,
    }),
    ("SHAMAN_RESTORATION", "SHAMAN", "Restoration", {"nature"}, {
        "healing": 2.5, "spell_power": 2.3, "mp5": 2.4, "intellect": 2.1,
        "spirit": 1.5, "crit": 1.7, "haste": 1.7, "stamina": 0.45, "armor": 0.03,
        "mana_restore": 0.06, "use_burst": 1.0,
    }),

    # MAGE
    ("MAGE_ARCANE", "MAGE", "Arcane", {"arcane"}, {
        "spell_power": 2.4, "spell_damage": 2.3, "school_sp": 2.3,
        "intellect": 2.2, "hit": 2.6, "crit": 2.0, "haste": 1.8,
        "spirit": 0.9, "mp5": 1.2, "stamina": 0.45, "armor": 0.02,
        "mana_restore": 0.05, "use_burst": 1.0,
    }),
    ("MAGE_FIRE", "MAGE", "Fire", {"fire"}, {
        "spell_power": 2.5, "spell_damage": 2.4, "school_sp": 2.45,
        "hit": 2.6, "crit": 2.2, "haste": 1.8, "intellect": 1.9,
        "spirit": 0.6, "mp5": 0.9, "stamina": 0.45, "armor": 0.02,
        "mana_restore": 0.04, "use_burst": 1.0,
    }),
    ("MAGE_FROST", "MAGE", "Frost", {"frost"}, {
        "spell_power": 2.5, "spell_damage": 2.4, "school_sp": 2.45,
        "hit": 2.6, "crit": 2.0, "haste": 1.8, "intellect": 1.9,
        "spirit": 0.6, "mp5": 0.9, "stamina": 0.45, "armor": 0.02,
        "mana_restore": 0.04, "use_burst": 1.0,
    }),

    # WARLOCK
    ("WARLOCK_AFFLICTION", "WARLOCK", "Affliction", {"shadow"}, {
        "spell_power": 2.5, "spell_damage": 2.4, "school_sp": 2.45,
        "hit": 2.6, "crit": 1.9, "haste": 1.8, "intellect": 1.8,
        "stamina": 0.7, "spirit": 0.6, "mp5": 0.8, "armor": 0.02, "use_burst": 1.0,
    }),
    ("WARLOCK_DEMONOLOGY", "WARLOCK", "Demonology", {"shadow", "fire"}, {
        "spell_power": 2.5, "spell_damage": 2.4, "school_sp": 2.2,
        "hit": 2.6, "crit": 2.0, "haste": 1.8, "intellect": 1.9,
        "stamina": 0.8, "spirit": 0.6, "mp5": 0.8, "armor": 0.02, "use_burst": 1.0,
    }),
    ("WARLOCK_DESTRUCTION", "WARLOCK", "Destruction", {"fire", "shadow"}, {
        "spell_power": 2.5, "spell_damage": 2.4, "school_sp": 2.35,
        "hit": 2.6, "crit": 2.1, "haste": 1.8, "intellect": 1.8,
        "stamina": 0.65, "spirit": 0.5, "mp5": 0.8, "armor": 0.02, "use_burst": 1.0,
    }),

    # DRUID
    ("DRUID_BALANCE", "DRUID", "Balance", {"arcane", "nature"}, {
        "spell_power": 2.5, "spell_damage": 2.4, "school_sp": 2.3,
        "hit": 2.6, "crit": 2.0, "haste": 1.8, "intellect": 2.0,
        "spirit": 0.9, "mp5": 1.3, "stamina": 0.45, "armor": 0.03,
        "mana_restore": 0.04, "use_burst": 1.0,
    }),
    ("DRUID_FERAL_DPS", "DRUID", "Feral DPS", set(), {
        "strength": 2.3, "agility": 2.5, "attack_power": 1.0, "feral_ap": 1.05,
        "hit": 2.7, "crit": 2.1, "haste": 1.7, "stamina": 0.5,
        "armor": 0.03, "dps": 1.5,  # Feral forms use Feral AP rather than raw weapon DPS
        "proc_dps": 1.0, "extra_attack": 28.0, "use_burst": 1.0,
    }),
    ("DRUID_FERAL_TANK", "DRUID", "Feral Tank", set(), {
        "stamina": 2.6, "agility": 2.5, "armor": 0.30, "bonus_armor": 0.35,
        "dodge": 2.1, "defense": 2.2, "strength": 1.3, "feral_ap": 1.0,
        "attack_power": 0.85, "hit": 1.6, "crit": 1.3, "hp5": 1.3,
        "self_heal": 0.035, "dps": 1.0, "ap_debuff": 0.25, "use_burst": 1.0,
    }),
    ("DRUID_RESTORATION", "DRUID", "Restoration", {"nature"}, {
        "healing": 2.5, "spell_power": 2.3, "intellect": 2.1, "spirit": 2.1,
        "mp5": 2.2, "crit": 1.6, "haste": 1.6, "stamina": 0.45, "armor": 0.03,
        "mana_restore": 0.06, "use_burst": 1.0,
    }),
]


def parse_non_regular_effects(item):
    """
    Parse `effects` and `other_stats` into:
      - bonus_stats: dict of extracted proc/use/special additive stats
      - equip_stats: dict of standard Equip: stats (merged with DB columns via max() so never double-counted or missed)
      - school_sp: dict of { school: value } (fire, frost, shadow, nature, arcane, holy)
      - tags: concise human-readable effect summary strings (for tooltips & reasons)
    """
    bonus = defaultdict(float)
    equip_stats = defaultdict(float)
    school_sp = defaultdict(float)
    tags = []

    other_stats = (item.get("other_stats") or "").strip()
    effects = (item.get("effects") or "").strip()
    ilvl = item.get("item_level") or 30

    # 1. Parse `other_stats` (e.g., "+23 Fire spell damage", "+15 Attack Power against Beasts")
    if other_stats:
        for part in re.split(r"[|;,]", other_stats):
            p = part.strip()
            pl = p.lower()
            m = re.search(r"\+(\d+)\s+(fire|frost|shadow|nature|arcane|holy)\s+spell\s+damage", pl)
            if m:
                val, school = float(m.group(1)), m.group(2)
                school_sp[school] += val
                tags.append(f"+{int(val)} {school.title()} SP")
                continue
            m = re.search(r"\+(\d+)\s+attack power against\s+(\w+)", pl)
            if m:
                val, mob = float(m.group(1)), m.group(2)
                bonus["attack_power"] += val * 0.25  # Situational AP (25% uptime weight)
                tags.append(f"+{int(val)} AP vs {mob.title()}")
                continue
            m = re.search(r"\+(\d+)\s+spell damage against\s+(\w+)", pl)
            if m:
                val, mob = float(m.group(1)), m.group(2)
                bonus["spell_damage"] += val * 0.25
                tags.append(f"+{int(val)} SP vs {mob.title()}")
                continue

    # 2. Parse `effects` clauses separated by " | "
    if effects:
        clauses = [c.strip() for c in effects.split("|") if c.strip()]
        for clause in clauses:
            cl = clause.lower()

            # Skip pure flavor/cheat lines
            if "cheater" in cl:
                continue

            # --- EQUIP EFFECTS ---
            if cl.startswith("equip:"):
                matched = False

                # Feral AP (in Cat, Bear, Dire Bear, Moonkin forms)
                m = re.search(r"attack power by (\d+) in cat", cl) or re.search(r"attack power by (\d+) in feral", cl)
                if m:
                    val = float(m.group(1))
                    bonus["feral_ap"] += val
                    tags.append(f"+{int(val)} Feral AP")
                    matched = True

                # Situational AP vs creature type
                m = re.search(r"\+(\d+) attack power against (\w+)", cl)
                if m:
                    val, mob = float(m.group(1)), m.group(2)
                    bonus["attack_power"] += val * 0.25
                    tags.append(f"+{int(val)} AP vs {mob.title()}")
                    matched = True

                # Weapon skill (+5 Swords, +7 Daggers, etc.)
                m = re.search(r"increased ([a-z\- ]+) \+(\d+)", cl)
                if m and "defense" not in m.group(1):
                    skill_name = m.group(1).strip().title()
                    val = float(m.group(2))
                    bonus["weapon_skill"] += val
                    tags.append(f"+{int(val)} {skill_name}")
                    matched = True

                # Health per 5 sec
                m = re.search(r"restores (\d+) health (?:every|per) 5 sec", cl)
                if m:
                    val = float(m.group(1))
                    bonus["hp5"] += val
                    tags.append(f"+{int(val)} HP5")
                    matched = True

                # School-specific spell damage in Equip:
                m = re.search(r"damage done by (fire|frost|shadow|nature|arcane|holy) spells and effects by up to (\d+)", cl)
                if m:
                    school, val = m.group(1), float(m.group(2))
                    school_sp[school] += val
                    tags.append(f"+{int(val)} {school.title()} SP")
                    matched = True

                # Standard Classic Equip: stats (many Classic items store these ONLY in `effects` with NULL DB columns!)
                # Captured into equip_stats and merged via max(db_col, equip_stats) so we never miss or double-count them.
                m = re.search(r"damage and healing done by magical spells and effects by up to (\d+)", cl)
                if m:
                    equip_stats["spell_power"] = max(equip_stats["spell_power"], float(m.group(1)))
                    matched = True

                m = re.search(r"healing done by spells and effects by up to (\d+)", cl)
                if m:
                    equip_stats["healing"] = max(equip_stats["healing"], float(m.group(1)))
                    matched = True

                m = re.search(r"\+(\d+)\s+ranged attack power", cl) or re.search(r"ranged attack power by (\d+)", cl)
                if m:
                    equip_stats["ranged_attack_power"] = max(equip_stats["ranged_attack_power"], float(m.group(1)))
                    matched = True

                if not re.search(r"ranged attack power|attack power against|in cat|in feral", cl):
                    m = re.search(r"\+(\d+)\s+attack power", cl) or re.search(r"increases attack power by (\d+)", cl)
                    if m:
                        equip_stats["attack_power"] = max(equip_stats["attack_power"], float(m.group(1)))
                        matched = True

                m = re.search(r"chance to hit with spells by (\d+)%", cl)
                if m:
                    equip_stats["spell_hit"] = max(equip_stats["spell_hit"], float(m.group(1)) * 10.0)
                    matched = True
                else:
                    m = re.search(r"chance to hit by (\d+)%", cl)
                    if m:
                        equip_stats["hit"] = max(equip_stats["hit"], float(m.group(1)) * 10.0)
                        matched = True

                m = re.search(r"critical strike with spells by (\d+)%", cl)
                if m:
                    equip_stats["spell_crit"] = max(equip_stats["spell_crit"], float(m.group(1)) * 14.0)
                    matched = True
                else:
                    m = re.search(r"critical strike by (\d+)%", cl)
                    if m:
                        equip_stats["crit"] = max(equip_stats["crit"], float(m.group(1)) * 14.0)
                        matched = True

                m = re.search(r"restores (\d+) mana (?:per|every) 5 sec", cl)
                if m:
                    equip_stats["mp5"] = max(equip_stats["mp5"], float(m.group(1)))
                    matched = True

                m = re.search(r"increased defense \+(\d+)", cl)
                if m:
                    equip_stats["defense"] = max(equip_stats["defense"], float(m.group(1)))
                    matched = True

                m = re.search(r"chance to dodge an attack by (\d+)%", cl)
                if m:
                    equip_stats["dodge"] = max(equip_stats["dodge"], float(m.group(1)) * 14.0)
                    matched = True

                m = re.search(r"chance to parry an attack by (\d+)%", cl)
                if m:
                    equip_stats["parry"] = max(equip_stats["parry"], float(m.group(1)) * 14.0)
                    matched = True

                m = re.search(r"chance to block attacks with a shield by (\d+)%", cl)
                if m:
                    equip_stats["block"] = max(equip_stats["block"], float(m.group(1)) * 14.0)
                    matched = True

                m = re.search(r"block value of your shield by (\d+)", cl)
                if m:
                    equip_stats["block_value"] = max(equip_stats["block_value"], float(m.group(1)))
                    matched = True

                # Utility-only Equip effects (run speed, stealth, professions, etc.) — small tiebreaker only, not huge DPS
                if not matched and re.search(
                    r"(run speed|movement speed|stealth|lockpicking|fishing|swim|mount speed|fall damage|herbalism|mining|skinning|engineering|detection|underwater|breathing|minimap|tracking)",
                    cl,
                ):
                    bonus["use_burst"] += 3.0
                    short = clause[6:].strip()
                    if len(short) > 48:
                        short = short[:45].rstrip() + "..."
                    tags.append(f"Equip: {short}")
                    matched = True

                # Non-regular / unique combat Equip effect (e.g. "Equip: Your attacks have a chance to...", thorns)
                if not matched:
                    # Estimate value scaled by ilvl
                    bonus["use_burst"] += max(8.0, ilvl * 0.35)
                    short = clause[6:].strip()
                    if len(short) > 48:
                        short = short[:45].rstrip() + "..."
                    tags.append(f"Equip: {short}")

            # --- CHANCE ON HIT PROCS ---
            elif cl.startswith("chance on hit:"):
                matched = False

                # Extra attack proc (Flurry Axe, Ironfoe, Hand of Justice, etc.)
                if "extra attack" in cl:
                    m = re.search(r"(\d+) extra attack", cl)
                    cnt = float(m.group(1)) if m else 1.0
                    bonus["extra_attack"] += cnt
                    tags.append(f"Proc: +{int(cnt)} extra attack")
                    matched = True

                # Temporary stat proc (e.g. "Increases Strength by 200 for 12 sec")
                m = re.search(r"increases (strength|agility|stamina|intellect|spirit|attack power|spell power) by (\d+) for (\d+) sec", cl)
                if m:
                    stat_name, val, dur = m.group(1), float(m.group(2)), float(m.group(3))
                    stat_key = stat_name.replace(" ", "_")
                    # ~1.5 PPM -> uptime ≈ min(0.35, dur / 45.0)
                    uptime = min(0.35, dur / 45.0)
                    bonus[stat_key] += val * uptime
                    tags.append(f"Proc: +{int(val)} {stat_name.title()} ({int(dur)}s)")
                    matched = True

                # Direct damage or DoT proc (e.g., "126 Nature damage", "bleed for 155 damage over 15 sec")
                if not matched:
                    dmg_vals = [float(x) for x in re.findall(r"(\d+)\s+(?:fire|frost|shadow|nature|arcane|holy|physical)?\s*damage", cl)]
                    if dmg_vals:
                        total_dmg = sum(dmg_vals)
                        # ~1.8 PPM -> effective DPS ≈ total_dmg / 33 sec
                        eff_dps = total_dmg / 33.0
                        bonus["proc_dps"] += eff_dps
                        tags.append(f"Proc: ~{int(total_dmg)} dmg")
                        matched = True

                # Armor reduction debuff
                m = re.search(r"decrease the armor of the target by (\d+)", cl)
                if m:
                    val = float(m.group(1))
                    bonus["armor_debuff"] += val
                    tags.append(f"Proc: -{int(val)} target armor")
                    matched = True

                # AP reduction debuff
                m = re.search(r"lowers the attack power of the target by (\d+)", cl)
                if m:
                    val = float(m.group(1))
                    bonus["ap_debuff"] += val
                    tags.append(f"Proc: -{int(val)} target AP")
                    matched = True

                # Health / Mana restore proc
                m = re.search(r"restores (\d+) (health|mana)", cl)
                if m:
                    val, res = float(m.group(1)), m.group(2)
                    if res == "health":
                        bonus["self_heal"] += val
                    else:
                        bonus["mana_restore"] += val
                    tags.append(f"Proc: +{int(val)} {res}")
                    matched = True

                if not matched:
                    bonus["use_burst"] += max(10.0, ilvl * 0.45)
                    short = clause[14:].strip()
                    if len(short) > 46:
                        short = short[:43].rstrip() + "..."
                    tags.append(f"Proc: {short}")

            # --- ON-USE EFFECTS ---
            elif cl.startswith("use:"):
                matched = False

                # On-use stat buff (trinkets!)
                m = re.search(r"increases (strength|agility|stamina|intellect|spirit|attack power|spell power|healing)[^0-9]*(\d+)[^0-9]*for (\d+) sec", cl)
                if m:
                    stat_name, val, dur = m.group(1), float(m.group(2)), float(m.group(3))
                    stat_key = stat_name.replace(" ", "_")
                    # Assume ~2m CD -> ~15-20% average uptime, plus burst value
                    uptime = min(0.30, max(0.12, dur / 100.0))
                    bonus[stat_key] += val * uptime
                    tags.append(f"Use: +{int(val)} {stat_name.title()} ({int(dur)}s)")
                    matched = True

                # On-use heal / mana restore
                m = re.search(r"restores (\d+) (health|mana)", cl)
                if m:
                    val, res = float(m.group(1)), m.group(2)
                    if res == "health":
                        bonus["self_heal"] += val
                    else:
                        bonus["mana_restore"] += val
                    tags.append(f"Use: +{int(val)} {res}")
                    matched = True

                # On-use damage
                if not matched:
                    m = re.search(r"deals (\d+)\s+\w*\s*damage", cl)
                    if m:
                        val = float(m.group(1))
                        bonus["use_burst"] += min(45.0, val * 0.08)
                        tags.append(f"Use: {int(val)} dmg")
                        matched = True

                if not matched:
                    bonus["use_burst"] += max(10.0, ilvl * 0.4)
                    short = clause[4:].strip()
                    if len(short) > 46:
                        short = short[:43].rstrip() + "..."
                    tags.append(f"Use: {short}")

    return bonus, equip_stats, school_sp, tags


def can_class_equip(item, class_file, weapon_profs, armor_profs):
    """Check class_mask and weapon/armor proficiency tables."""
    # Exclude cheater/GM test items
    if (item.get("quality") or 0) >= 6:
        return False
    if "cheater" in (item.get("effects") or "").lower():
        return False
    name = (item.get("name") or "").strip()
    if re.match(r"^\d+\s+(Epic|Rare|Uncommon|Green|Blue|Purple|Test)\b", name, re.IGNORECASE):
        return False

    class_bit = CLASS_BITS[class_file]
    class_mask = item.get("class_mask")
    if class_mask is not None and class_mask not in (-1, 0):
        if not (class_mask & class_bit):
            return False

    item_class = item.get("item_class") or ""
    subclass = item.get("subclass") or ""
    slot = item.get("slot") or ""
    class_disp = CLASS_DISPLAY[class_file]

    if item_class == "Weapon":
        if subclass and subclass not in ("Miscellaneous", "Fishing Pole"):
            if subclass not in weapon_profs[class_disp]:
                return False
    elif item_class == "Armor":
        if slot in ("Neck", "Finger", "Trinket", "Back", "Held In Off-hand"):
            return True
        if subclass == "Shield":
            return class_file in ("WARRIOR", "PALADIN", "SHAMAN")
        if subclass in ("Idol", "Libram", "Totem", "Sigil"):
            relic_map = {"Idol": "DRUID", "Libram": "PALADIN", "Totem": "SHAMAN"}
            return relic_map.get(subclass) == class_file
        if subclass and subclass not in ("Miscellaneous",):
            if subclass not in armor_profs[class_disp]:
                return False

    return True


def score_item_for_spec(item, bonus, equip_stats, school_sp, spec_schools, weights):
    is_caster = (weights.get("spell_power", 0) >= 1.8) or (weights.get("healing", 0) >= 1.8)

    # Detect pure caster items so physical specs don't score spell crit/hit DB columns as melee crit/hit
    item_sp = max(float(item.get("spell_power") or 0.0), float(equip_stats.get("spell_power") or 0.0))
    item_heal = max(float(item.get("healing") or 0.0), float(equip_stats.get("healing") or 0.0))
    item_phys = (
        float(item.get("strength") or 0.0)
        + float(item.get("agility") or 0.0)
        + max(float(item.get("attack_power") or 0.0), float(equip_stats.get("attack_power") or 0.0))
        + float(bonus.get("feral_ap") or 0.0)
    )
    is_pure_caster_item = (item_sp > 0.0 or item_heal > 0.0) and item_phys == 0.0
    is_pure_phys_item = item_phys > 0.0 and item_sp == 0.0 and item_heal == 0.0

    score = 0.0
    for stat_key, w in weights.items():
        if stat_key == "school_sp":
            # Full weight for matching spec schools, 35% weight for off-school
            for sch, val in school_sp.items():
                mult = 1.0 if sch in spec_schools else 0.35
                score += val * w * mult
        elif stat_key == "hit":
            if is_caster:
                db_v = 0.0 if is_pure_phys_item else float(item.get("hit") or 0.0)
                val = max(db_v, float(equip_stats.get("spell_hit") or 0.0)) + float(bonus.get("hit") or 0.0)
            else:
                db_v = 0.0 if is_pure_caster_item else float(item.get("hit") or 0.0)
                val = max(db_v, float(equip_stats.get("hit") or 0.0)) + float(bonus.get("hit") or 0.0)
            if val != 0.0:
                score += val * w
        elif stat_key == "crit":
            if is_caster:
                db_v = 0.0 if is_pure_phys_item else float(item.get("crit") or 0.0)
                val = max(db_v, float(equip_stats.get("spell_crit") or 0.0)) + float(bonus.get("crit") or 0.0)
            else:
                db_v = 0.0 if is_pure_caster_item else float(item.get("crit") or 0.0)
                val = max(db_v, float(equip_stats.get("crit") or 0.0)) + float(bonus.get("crit") or 0.0)
            if val != 0.0:
                score += val * w
        else:
            db_v = float(item.get(stat_key) or 0.0)
            eq_v = float(equip_stats.get(stat_key) or 0.0)
            val = max(db_v, eq_v) + float(bonus.get(stat_key) or 0.0)
            if val != 0.0:
                score += val * w

    # Tiny ilvl tiebreaker when raw score is 0
    if score <= 0.0 and (item.get("item_level") or 0) > 0:
        score = float(item["item_level"]) * 0.25

    return round(score, 1)


def lua_escape(s):
    return s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", " ").replace("\r", "")


def main():
    if not os.path.exists(DB_PATH):
        raise SystemExit(f"Database not found at {DB_PATH}")

    conn = sqlite3.connect(f"file:{DB_PATH}?mode=ro", uri=True)
    conn.row_factory = sqlite3.Row
    cur = conn.cursor()

    meta_rows = dict(cur.execute("SELECT key, value FROM meta;").fetchall())
    client_build = meta_rows.get("client_build", "1.60.1")

    # Load proficiencies
    weapon_profs = defaultdict(set)
    for cls, sub in cur.execute("SELECT class, subclass FROM proficiency;"):
        weapon_profs[cls].add(sub)

    armor_profs = defaultdict(set)
    for cls, sub, _lvl in cur.execute("SELECT class, armor, from_level FROM armor_proficiency;"):
        armor_profs[cls].add(sub)

    # Load all visible equippable items
    items = [
        dict(r)
        for r in cur.execute(
            "SELECT * FROM visible_items WHERE slot IS NOT NULL AND slot != ''"
        ).fetchall()
        if r["slot"] not in EXCLUDED_SLOTS
    ]
    conn.close()

    # Merge any future/custom items from tools/custom_items.json (extensible aggregation!)
    custom_count = 0
    if os.path.exists(CUSTOM_ITEMS_PATH):
        with open(CUSTOM_ITEMS_PATH, "r", encoding="utf-8") as f:
            custom_data = json.load(f)
        by_id = {it["id"]: idx for idx, it in enumerate(items)}
        for ci in custom_data.get("items", []):
            if not ci.get("id") or ci.get("slot") in EXCLUDED_SLOTS:
                continue
            if ci["id"] in by_id:
                items[by_id[ci["id"]]].update(ci)
            else:
                items.append(ci)
            custom_count += 1

    print(f"Loaded {len(items)} equippable items (including {custom_count} custom overrides) from build {client_build}.")

    # Pre-parse non-regular effects once per item
    parsed_cache = {}
    item_meta_lua = {}  # itemID -> (effect_summary, item_set)
    for it in items:
        iid = int(it["id"])
        bonus, equip_stats, school_sp, tags = parse_non_regular_effects(it)
        parsed_cache[iid] = (bonus, equip_stats, school_sp, tags)
        eff_str = "; ".join(tags[:2]) if tags else ""
        set_str = (it.get("item_set") or "").strip()
        if eff_str or set_str:
            item_meta_lua[iid] = (eff_str, set_str)

    # Score & rank per (specKey, slot)
    spec_rankings = {}       # specKey -> { itemID: packed(score10 * 10000 + rank) }
    spec_slot_counts = {}    # specKey -> { slot: count }
    summary_json = {
        "client_build": client_build,
        "generated_utc": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "total_equippable_items": len(items),
        "custom_items_merged": custom_count,
        "specs": {},
    }

    for spec_key, class_file, spec_name, spec_schools, weights in SPEC_DEFS:
        by_slot = defaultdict(list)
        for it in items:
            if not can_class_equip(it, class_file, weapon_profs, armor_profs):
                continue
            iid = int(it["id"])
            bonus, equip_stats, school_sp, tags = parsed_cache[iid]
            sc = score_item_for_spec(it, bonus, equip_stats, school_sp, spec_schools, weights)
            by_slot[it["slot"]].append((sc, int(it.get("item_level") or 0), iid, it["name"], tags))

        packed_map = {}
        slot_counts = {}
        spec_top = {}

        for slot_name, entries in sorted(by_slot.items()):
            entries.sort(key=lambda x: (-x[0], -x[1], x[3]))
            total = len(entries)
            slot_counts[slot_name] = total
            top_list = []
            for rank_idx, (sc, ilvl, iid, name, tags) in enumerate(entries, start=1):
                score10 = max(0, int(round(sc * 10)))
                # Pack into one exact Lua number: score10 * 10000 + rank (supports up to 9,999 items/slot)
                packed_map[iid] = score10 * 10000 + min(rank_idx, 9999)
                if rank_idx <= 10:
                    top_list.append({
                        "rank": rank_idx,
                        "id": iid,
                        "name": name,
                        "ilvl": ilvl,
                        "score": sc,
                        "effects": tags[:2],
                    })
            spec_top[slot_name] = {"total": total, "top10": top_list}

        spec_rankings[spec_key] = packed_map
        spec_slot_counts[spec_key] = slot_counts
        summary_json["specs"][spec_key] = {
            "class": class_file,
            "spec": spec_name,
            "slots": spec_top,
        }

    # Write compact ForeverBagSweep/ItemRankingsDB.lua (API + effects + slotTotals)
    # and per-class data files ForeverBagSweep/Rankings/<CLASS>.lua so each chunk stays
    # tiny (<4,000 constants per function) and only the player's own class loads into RAM.
    rankings_dir = os.path.join(REPO_ROOT, "ForeverBagSweep", "Rankings")
    os.makedirs(rankings_dir, exist_ok=True)

    with open(LUA_OUT_PATH, "w", encoding="utf-8") as f:
        f.write("-- Auto-generated by tools/build_rankings.py — DO NOT EDIT BY HAND\n")
        f.write(f"-- Source: WoW Forever build {client_build} ({len(items)} equippable items, {len(SPEC_DEFS)} specs)\n")
        f.write("local ADDON_NAME, ns = ...\n\n")
        f.write("local DB = {}\n")
        f.write("ns.ItemRankingsDB = DB\n\n")
        f.write(f'DB.build = "{lua_escape(client_build)}"\n')
        f.write(f'DB.generated = "{summary_json["generated_utc"]}"\n')
        f.write(f"DB.totalItems = {len(items)}\n")
        f.write("DB.specs = {}\n")
        f.write("DB.loaders = {}\n\n")

        # Non-regular effect summaries (chunked into named local functions — avoids Lua 5.1 ambiguous '(' syntax)
        f.write("DB.effects = {}\n")
        eff_items = [(iid, eff_str) for iid, (eff_str, _) in sorted(item_meta_lua.items()) if eff_str]
        for chunk_idx, start in enumerate(range(0, len(eff_items), 400), start=1):
            chunk = eff_items[start:start + 400]
            f.write(f"local function loadEffects{chunk_idx}(t)\n")
            for iid, eff_str in chunk:
                f.write(f't[{iid}]="{lua_escape(eff_str)}"\n')
            f.write("end\n")
            f.write(f"loadEffects{chunk_idx}(DB.effects)\n")
        f.write("\n")

        # Slot totals per spec
        f.write("DB.slotTotals = {\n")
        for spec_key in sorted(spec_slot_counts.keys()):
            parts = [f'["{lua_escape(s)}"]={c}' for s, c in sorted(spec_slot_counts[spec_key].items())]
            f.write(f'["{spec_key}"]={{' + ",".join(parts) + "},\n")
        f.write("}\n\n")

        # Extensible runtime lookup & aggregation API
        f.write("""-- Map WoW equipLoc to DB slot name
local EQUIP_LOC_TO_DB_SLOT = {
    INVTYPE_HEAD = "Head",
    INVTYPE_NECK = "Neck",
    INVTYPE_SHOULDER = "Shoulder",
    INVTYPE_CHEST = "Chest",
    INVTYPE_ROBE = "Chest",
    INVTYPE_WAIST = "Waist",
    INVTYPE_LEGS = "Legs",
    INVTYPE_FEET = "Feet",
    INVTYPE_WRIST = "Wrist",
    INVTYPE_HAND = "Hands",
    INVTYPE_FINGER = "Finger",
    INVTYPE_TRINKET = "Trinket",
    INVTYPE_CLOAK = "Back",
    INVTYPE_WEAPON = "One-Hand",
    INVTYPE_2HWEAPON = "Two-Hand",
    INVTYPE_WEAPONMAINHAND = "Main Hand",
    INVTYPE_WEAPONOFFHAND = "Off Hand",
    INVTYPE_HOLDABLE = "Held In Off-hand",
    INVTYPE_SHIELD = "Shield",
    INVTYPE_RANGED = "Ranged",
    INVTYPE_RANGEDRIGHT = "Ranged",
    INVTYPE_THROWN = "Thrown",
    INVTYPE_RELIC = "Relic",
}

function DB.EnsureClassLoaded(classFile)
    if not classFile and UnitClass then
        local _, cf = UnitClass("player")
        classFile = cf
    end
    if not classFile then
        return false
    end
    local loader = DB.loaders[classFile]
    if loader then
        DB.loaders[classFile] = nil
        loader(DB.specs)
        return true
    end
    return false
end

function DB.GetItemRank(specKey, itemID, equipLoc)
    if not specKey or not itemID then
        return nil
    end
    local specTable = DB.specs[specKey]
    if not specTable then
        local classFile = specKey:match("^([^_]+)_")
        if classFile then
            DB.EnsureClassLoaded(classFile)
            specTable = DB.specs[specKey]
        end
    end
    if not specTable then
        return nil
    end
    local packed = specTable[itemID]
    if not packed then
        return nil
    end
    local rank = packed % 10000
    local score = math.floor(packed / 10000) / 10.0
    local slotName = equipLoc and EQUIP_LOC_TO_DB_SLOT[equipLoc] or nil
    local slotTotal = (slotName and DB.slotTotals[specKey] and DB.slotTotals[specKey][slotName]) or nil
    return {
        score = score,
        rank = rank,
        slotName = slotName,
        slotTotal = slotTotal,
        effectNote = DB.effects[itemID],
    }
end

-- Runtime hook so future addons/plugins can register additional items dynamically
function DB.RegisterItem(specKey, itemID, score, rank, effectNote)
    if not specKey or not itemID then return end
    DB.specs[specKey] = DB.specs[specKey] or {}
    local score10 = math.max(0, math.floor((score or 0) * 10 + 0.5))
    DB.specs[specKey][itemID] = score10 * 10000 + math.min(rank or 9999, 9999)
    if effectNote and effectNote ~= "" then
        DB.effects[itemID] = effectNote
    end
end
""")

    # Write per-class Lua files so only the active character's class loads into RAM
    specs_by_class = defaultdict(list)
    for spec_key, class_file, _, _, _ in SPEC_DEFS:
        specs_by_class[class_file].append(spec_key)

    total_class_kb = 0.0
    for class_file in sorted(specs_by_class.keys()):
        class_path = os.path.join(rankings_dir, f"{class_file}.lua")
        with open(class_path, "w", encoding="utf-8") as cf:
            cf.write(f"-- Auto-generated WoW Forever rankings for {class_file}\n")
            cf.write("local _, ns = ...\n")
            cf.write("if not ns.ItemRankingsDB then return end\n")
            cf.write(f'ns.ItemRankingsDB.loaders["{class_file}"] = function(specs)\n')
            for idx_s, spec_key in enumerate(sorted(specs_by_class[class_file]), start=1):
                cf.write(f"local function loadSpec{idx_s}()\nreturn {{\n")
                row_chunks = []
                for iid, packed in sorted(spec_rankings[spec_key].items()):
                    row_chunks.append(f"[{iid}]={packed}")
                    if len(row_chunks) >= 12:
                        cf.write(",".join(row_chunks) + ",\n")
                        row_chunks = []
                if row_chunks:
                    cf.write(",".join(row_chunks) + ",\n")
                cf.write("}\nend\n")
                cf.write(f'specs["{spec_key}"] = loadSpec{idx_s}()\n')
            cf.write("end\n")
        total_class_kb += os.path.getsize(class_path) / 1024.0

    # Write JSON summary
    with open(JSON_OUT_PATH, "w", encoding="utf-8") as jf:
        json.dump(summary_json, jf, indent=1)

    lua_kb = os.path.getsize(LUA_OUT_PATH) / 1024.0
    print(f"Wrote {LUA_OUT_PATH} ({lua_kb:.1f} KB) + 9 class files ({total_class_kb:.1f} KB total)")
    print(f"Wrote {JSON_OUT_PATH}")


if __name__ == "__main__":
    main()
