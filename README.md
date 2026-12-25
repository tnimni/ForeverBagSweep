# ForeverBagSweep

A World of Warcraft: Forever (`1.60.1` / Interface `16001`) addon that scans your bags to suggest equipment to sell, protects all Equipment Manager set gear, lists unneeded bag items, and lets you select and mail unbound BoE items.

## Screenshots

![ForeverBagSweep - Sell Equipment](screenshots/sell-gear.png)

## Features

- **Sell Gear Tab**: Finds equippable gear in your bags that is **not** part of any Equipment Manager set, displaying item level, comparison against your currently equipped slot, and vendor value. Unbound BoE items and Epic+ gear are excluded from vendor suggestions by default for safety.
- **Unneeded Tab**: Lists grey/poor-quality junk, unsellable trash, recipes/patterns/plans/schematics/formulas/manuals you cannot learn (missing the required profession or specialization, wrong class/race, or already known — both BoP and tradeable, while keeping recipes for professions you *do* have), optional outdated low-level consumables (15+ levels below your level), and any custom items you mark as junk. Tradeable unusable recipes also appear in **Mail BoE** so you can mail them to an alt instead of vendoring.
- **Reagents Tab**: Dedicated tab listing all crafting reagents and trade goods (Herbs, Metal & Stone/Ore, Leather, Cloth, Enchanting mats, Cooking ingredients, Elemental, Parts, Reagents) with stack counts, category tags, a **Sort** dropdown (**Value** / **Name** / **Type**), per-row **Sell** / **Keep** buttons, multi-select checkboxes to **sell at vendors** (`Sell Selected (N)` / `Sell All Tab`) **or mail unbound reagents at a mailbox** (using the **To:** autocomplete box, **Attach Only**, and **Send Mail** with automatic 12-item batching).
- **Misc & Consumables View**: Lists bandages, food, drink, potions, scrolls, ammo, and miscellaneous bag items with category tags, **Sort** (**Value** / **Name** / **Type**), multi-select checkboxes, and per-row **Sell** / **Keep** buttons.
- **Mail BoE Tab**: Lists all unbound Bind-on-Equip (BoE) items in your bags with checkboxes to select which ones to mail. Includes recipient name autocomplete (recent recipients, your alts, friends, guildies, and Blizzard autocomplete), **Attach Only** to review before sending, and **Send Mail** with automatic 12-item batching.
- **Bank Tab (Bags ↔ Bank Transfers)**: Move items cleanly between your Bags and Bank (**`Bags -> Bank`** and **`Bank -> Bags`** modes) with multi-select checkboxes, **Select All**, **Clear**, **Sort** (**Value** / **Name** / **Type**), per-row **`To Bank`** / **`To Bag`** buttons, and batch **`Move to Bank (N)`** / **`Move to Bags (N)`** when at a Bank.
- **Suggest Set Tab (Automatic Set Builder)**: For whichever spec is selected (auto-detected or manually picked from the Spec dropdown — e.g., *Feral Tank*, *Feral DPS*, *Restoration*, *Balance*), automatically evaluates all your equipped gear and usable bag gear across all 17 slots (including optimal 2H vs Main-Hand + Off-Hand/Shield and distinct ring/trinket pairs). Shows every recommended bag swap with `+X%` gain and stat reasons, with one-click **Equip Swaps** and **Equip & Save** (creates/updates an Equipment Manager set `FBS: <Spec>`).
- **Gear Sets Tab (Protected)**: Automatically detects every piece of equipment belonging to any saved Equipment Manager set, shows which set(s) it belongs to, and **never** suggests or sells it.
- **Character View Slot Equip Options & Stat Priority**: When viewing your Character sheet (`C`), every slot with equippable gear in your bags displays a corner count badge (green with `+` if an upgrade for your class/talent spec is available). Hovering a slot opens a flyout listing all usable bag options sorted by upgrade score — click any item to equip it directly into that slot. A **Spec & Stat Priority bar** underneath the Character sheet shows your current spec and stat weights and lets you switch specs (e.g., *Auto*, *Feral DPS*, *Feral Tank*, *Balance*, *Restoration*) with one click (toggleable via **Char Slots** checkbox or `/fbs charslots`).
- **Full WoW Forever Gear Ranking Database (11,588 Items × 28 Specs)**: Pre-ranks every equippable item in World of Warcraft: Forever (`1.60.1`) per class, spec, and slot — factoring in base stats, school-specific spell power, weapon skill, `Equip:` bonuses, `Chance on hit:` procs (extra attacks, stat procs, damage/bleeds, debuffs), and `Use:` trinket effects. Shows each item's exact **WoW Forever Slot Rank** (e.g., `#18 / 434 Chest`), score delta, and effect explanation against both equipped gear and Equipment Manager sets, with seamless live-tooltip fallback for brand-new items.
- **Class & Talent Spec Upgrade Evaluation (with Equip Effects)**: Automatically detects your class and active talent spec (with a manual per-character **Spec** dropdown in both the main window and Character sheet, plus `/fbs spec <name|auto>`), weights both base stats **and green `Equip:` / `Use:` / `Chance on hit:` tooltip effects** (Spell Power, Healing Power, Feral/Ranged/Melee AP, Hit %, Crit %, Haste %, MP5, Defense, Dodge/Parry/Block, Weapon Skill, and special procs/on-use effects), compares each bag item against both your **currently equipped gear** and **Equipment Manager sets**, and displays **`[Upgrade +X%]`** / **`[Sidegrade]`** badges, top stat gain/loss reasons in the list, and a full stat-priority breakdown on hover. **Sell All Tab** automatically skips detected upgrades for safety.
- **Unusable Item Highlighting**: Items your character cannot equip or use (wrong armor/weapon proficiency, class/race restriction, level, profession, reputation, or already known) are highlighted with a red-tinted icon, subtle red row shading, a **`[Can't Use]`** badge, and the exact unmet requirement.
- **Open Anytime**: Click the draggable **Minimap button** (Left-Click to open/close, Right-Click for a chat scan), bind a key under **Options → Keybindings → AddOns → ForeverBagSweep**, or type `/fbs`.
- **Destroy & Multi-Delete Items**: On **Sell Gear**, **Unneeded**, **Reagents**, and **Misc**, unsellable items (or any item when away from a vendor) show a red **`Delete`** button, and checking multiple items enables **`Delete Selected (N)`** → **`Delete Next (N-1)`** in the footer (confirming once per batch if any non-grey item is included, then deleting 1 item per click in compliance with WoW's hardware-click rule). Equipment Manager set gear is always protected.
- **One-Click Sort Bags & Sort Bank**: Click **`Sort Bags`** in the footer, **`Sort Bank`** directly on Blizzard's Bank window or inside **Bank Transfer**, or run `/fbs sortbags` / `/fbs sortbank` (includes a built-in restack & slot-by-slot fallback sorter for Classic Bank frames).
- **Keep List**: Click **Keep** on any row to permanently protect an item from sell suggestions.

## Installation

### Option 1: Download ZIP (Easiest)

1. Click **Code** → **Download ZIP** on this repository (or download from [github.com/tnimni/ForeverBagSweep](https://github.com/tnimni/ForeverBagSweep)).
2. Extract the downloaded ZIP archive.
3. Copy the **`ForeverBagSweep`** folder (the folder containing `ForeverBagSweep.toc`) into your WoW Forever `AddOns` directory:
   - **macOS**:
     ```
     /Applications/World of Warcraft/_forever_/Interface/AddOns/ForeverBagSweep
     ```
   - **Windows**:
     ```
     C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\ForeverBagSweep
     ```
4. Fully restart World of Warcraft: Forever (new addon folders require a client restart, not just `/reload`).
5. On the character select screen, click **AddOns** and verify **ForeverBagSweep** is enabled.

### Option 2: Install via Git & Script (macOS — Recommended)

```bash
git clone https://github.com/tnimni/ForeverBagSweep.git
cd ForeverBagSweep
./install.sh              # Install latest version from 'main' (auto-backs up existing install)
./install.sh previous     # Replace with previous version (backup or v1.7.0 tag)
./install.sh status       # Check which version is currently installed
```

### Option 2 (Windows PowerShell)

```powershell
git clone https://github.com/tnimni/ForeverBagSweep.git
Copy-Item -Recurse -Force .\ForeverBagSweep\ForeverBagSweep "C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\ForeverBagSweep"
```

### Updating Rankings & Aggregating Future Items

To rebuild `ForeverBagSweep/ItemRankingsDB.lua` after a new WoW Forever patch or to add custom items:

1. Refresh `data/wow-forever-db/wow_forever.db` (optional) and/or add custom items or overrides to `tools/custom_items.json`.
2. Run:
   ```bash
   python3 tools/build_rankings.py
   ./install.sh
   ```
3. You can also register additional items dynamically at runtime via `ns.ItemRankingsDB.RegisterItem(specKey, itemID, score, rank, effectNote)`.

### Updating

Pull the latest changes and copy the `ForeverBagSweep` folder over your existing installation, then run `/reload` in-game.

## Usage

- **Open Anytime (Away from Vendor / Mailbox)**:
  - **Minimap Button**: Left-Click the bag icon on your minimap to open or close the window (drag to reposition; toggle visibility via **Minimap Icon** checkbox or `/fbs minimap`). Right-Click to print a quick bag scan to chat.
  - **Keybinding**: Bind any key under **Options → Keybindings → AddOns → ForeverBagSweep**.
  - **Slash Command**: Type `/fbs` or `/bagsweep`.
- **At a Vendor**: Opens automatically if sellable gear or junk is found (toggleable via **Auto Vendor**). Check individual items (or click **Select All**) and press **Sell Selected (N)** to sell only the chosen items, click **Sell** on a single row, or leave nothing checked and click **Sell All Tab** (which automatically skips detected upgrades).
- **At a Mailbox**: Opens automatically to the **Mail BoE** tab when you have unbound BoE items (toggleable via **Auto Mailbox**). Check the items you want to send, type a recipient name (with autocomplete), and click **Attach Only** or **Send Mail**.
- **Hover Tooltips**: Hover over any row in the list to view the full WoW item tooltip.

## Slash Commands

| Command | Description |
| --- | --- |
| `/fbs` or `/bagsweep` | Toggle the ForeverBagSweep window |
| `/fbs scan` | Print a categorized bag scan report to chat |
| `/fbs boe` or `/fbs mail` | Open the **Mail BoE** tab |
| `/fbs reagents` or `/fbs mats` | Open the **Reagents** tab to sell crafting reagents |
| `/fbs misc` | Open **Misc & Consumables** (bandages, food, potions, misc items) |
| `/fbs sort <value\|name\|type>` | Sort items by vendor value, name (A–Z), or category/type (Herbs, Metal & Stone, Cloth, etc.) |
| `/fbs sortbags` | Restack and sort your player bags |
| `/fbs sortbank` | Restack and sort your bank bags (when at a banker) |
| `/fbs mailto <name>` | Set the default recipient character for BoE mail |
| `/fbs sets` | Open the protected **Gear Sets** tab |
| `/fbs suggest` | Open the **Suggest Set** tab to build/equip an optimal set for your selected spec |
| `/fbs bank` | Open the **Bank** tab to move items between Bags and Bank |
| `/fbs minimap` | Show or hide the minimap button |
| `/fbs charslots` | Toggle Character View slot equip options |
| `/fbs spec <name\|auto>` | Manually select your spec (e.g., `Feral DPS`, `Feral Tank`) or `auto` |
| `/fbs keep <itemLink or ID>` | Protect an item from sell suggestions |
| `/fbs unkeep <itemLink or ID>` | Remove an item from the Keep list |
| `/fbs junk <itemLink or ID>` | Mark an item as unneeded/junk |
| `/fbs unjunk <itemLink or ID>` | Remove an item from the custom Junk list |
| `/fbs maxquality <0-4>` | Max gear quality to suggest (`0`=Poor .. `4`=Epic, default `3`=Rare) |
| `/fbs reset` | Reset settings and custom Keep/Junk lists |
