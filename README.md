<p align="center">
  <img src="logo/pb-logo.png" width="160" alt="ProfessionBuddy logo">
</p>

<h1 align="center">ProfessionBuddy</h1>

<p align="center">
  An all-in-one profession window for World of Warcraft: Burning Crusade
  Classic Anniversary (2.5.6) and WoW: Forever (1.60.1). See every
  character's recipes and materials, plan what to gather, and request
  crafts from friends and guildmates.
</p>

<p align="center">
  <a href="https://www.curseforge.com/wow/addons/professionbuddy"><strong>Download on CurseForge</strong></a>
  &nbsp;&middot;&nbsp;
  <a href="https://github.com/m4ru92/ProfessionBuddy/issues">Report a bug</a>
</p>

## Screenshots

The screenshots are from WoW: Forever, except the Classic look, which is from TBC Classic Anniversary. TBC Classic Anniversary uses the same windows, without the Forever-only options.

### Window style

|  |  |
| :---: | :---: |
| ![Profession window, Modern look](media/MainWindow.png) | ![Profession window, Classic look](media/MainWindow_Classic.png) |
| Modern, the default: recipe browser with difficulty colors from client data | Classic, drawn with the game's own art |

ProfessionBuddy asks once which look to use, and Settings, Window style changes it later. The other screenshots show Modern.

![The question that asks which look to use](media/LookPicker.png)

### Profession window

|  |  |
| :---: | :---: |
| ![Material Calculator](media/MaterialCalc.png) | ![Search by material](media/MainWindow_SearchByMaterial.png) |
| Material calculator: full reagent tree and shopping list | Search by material finds every recipe that uses it |
| ![Learnable now](media/MainWindow_LearnableNow_Trainer.png) | ![Trainer window](media/TrainerSkillUps.png) |
| Learnable now, filtered to trainer recipes | Skill-up levels on every recipe at a trainer |

### WoW: Forever

![Show everything or Learn as you go](media/PlayStylePrompt.png)

The first time a profession opens, ProfessionBuddy asks how to show the recipes you haven't learned.

### Characters, friends, and guild

|  |  |
| :---: | :---: |
| ![Characters](media/CharactersTab.png) | ![Friends](media/FriendsTab.png) |
| Every character's professions in one view | Friends' professions and materials, synced |
| ![Guild](media/GuildTab.png) | ![A friend's recipes](media/AltWindow.png) |
| Guildmates' professions | Browse a friend's recipes, see the tool a recipe needs, and request a craft |

### Orders

|  |  |
| :---: | :---: |
| ![Crafting orders and history](media/OrdersHistory.png) | ![Guild board and Find a Crafter](media/OrdersTab_GuildBoard_FindACrafter.png) |
| Friend-to-friend crafting orders and order history | Guild order board and Find a Crafter |

### Shuffle and cooldowns

|  |  |
| :---: | :---: |
| ![Vendor shuffle](media/ShuffleTab.png) | ![Crates and writs](media/Shuffle_CratesWrits.png) |
| Crafts a vendor pays more for than their materials cost | WoW: Forever crates and writs, and what each costs to fill |
| ![Cooldowns](media/CooldownsTab.png) |  |
| Crafts with a cooldown, and when each is ready |  |

### Tooltips

![Item tooltip](media/ItemTooltip.png)

An item's tooltip lists the recipes that use it, who can craft it, and who holds it.

|  |  |  |
| :---: | :---: | :---: |
| ![Mining tooltip](media/MiningTooltip.png) | ![Herbalism tooltip](media/HerbalismTooltip.png) | ![Skinning tooltip](media/SkinningTooltip.png) |
| Ore vein: skill needed and loot you gathered | Herb: skill needed and Classic loot data | Skinnable mob: skill needed and loot you gathered |

### Settings

![Settings](media/Settings.png)

## Features

- **Cross-character view.** See every character's professions, known recipes, and bag and bank inventory in one place, without logging in and out.
- **Material calculator.** Resolves the full reagent tree, including intermediate crafts, subtracts what you already own across your characters, and produces a shopping list.
- **Prices and profit.** What a craft costs, what it sells for, the profit, and the ROI (the profit as a share of the cost), from Auctionator, TSM, the auction prices ProfessionBuddy records while you browse, and vendor prices. Tick Show totals to see the cost, sale prices, and profit for every craft you can make. The recipe list can show the cost or the profit beside each recipe and sort by either, and the Material Calculator prices what you still need to buy. At the auction house, Scan looks up the prices for the selected recipe, and Scan list does it for every recipe the list shows.
- **Vendor shuffle.** The Shuffle tab lists the crafts a vendor pays more for than their materials cost, for you, your alts, your friends and your guildmates, with the profit, the ROI, and about how much an hour. You choose which columns it shows.
- **Crafting orders.** Request a craft from a friend or guildmate running ProfessionBuddy. The request, accept, crafted, and received steps run with chat notifications, a queue, and history. If a friend is offline, the order queues and sends the next time you are both online.
- **Guild board.** Post an order to your whole guild, claim what others post, and get a chat line when someone posts a recipe you know. Find a crafter searches your guild by recipe or item, and shows who has a cooldown ready.
- **Friends and guild data sharing.** See your contacts', group members' and guildmates' professions, recipes, and materials. Your Battle.net friends' characters can join your contacts as they log in. When someone adds you, accept or decline in the Friends tab.
- **Search by name or material.** The Search box finds recipes by name or by any material they use. Learnable now lists what you can learn at your current skill.
- **Recipe favorites.** Click the star next to Share to pin a recipe in a Favorites group at the top of the recipe list. All your characters share the same favorites.
- **Materials filter.** On the Known and Vendor shuffle views, show only the recipes you have the materials for, from your bags, your bank, or your alts.
- **Sort the recipe list.** Sort by category, skill-ups, name, profit, cost, or rarity. Rarity keeps the categories and puts the best items first in each.
- **Tooltips.** "Craftable by" shows who can make an item, "Cooldowns" shows who can make a cooldown item now and when the rest are ready, "Used in" shows which recipes use a reagent, and gathering nodes and skinnable mobs show the skill they need and what they drop.
- **Recipe tools.** Every tool a recipe needs shows in the detail panel, from Enchanting rods to a Blacksmith Hammer, green when a character has one and red when not, with the crafting station it needs, such as a Tanning Rack or an Anvil.
- **Batch crafting.** Craft 1, 5, 10, 20, or all, with a live countdown and skill-bar updates. While a batch runs, bars across the bottom of the window show the current cast and the whole batch: "Crafting 12 of 47, about 1m 05s left". Before you start, the craft bar estimates how long the crafts in the quantity box take.
- **Profession cooldowns.** A cooldown starts the moment you craft, on every recipe that shares its timer, and the detail panel says Cooldown ready in green when it is. While a recipe is on cooldown, its Can make count is red and a pocket watch shows in the recipe list.
- **Cooldowns tab.** Every cooldown craft you, your alts, your friends and your guildmates know, and when each is ready, plus your own and your alts' Salt Shakers. Pick All, Ready, On cooldown or Unknown under Show, and export the running ones to your calendar. ProfessionBuddy can tell you when one is ready, by chat, sound, a message on screen or a pop-up (see Settings). Type `/pb cooldowns` to open it.
- **Can make with your bank.** The recipe list counts what you can make from your bags, and a second count adds your bank when it holds more of the materials. Click a material one of your recipes makes to go to its recipe, with the crafts you need in the quantity box.
- **Skip vendor items.** Tick the checkbox left of the search box and Can make leaves out thread, vials and other materials a vendor sells, so the counts show what your rarer materials cover.
- **Share a recipe.** Shift-click a recipe to put its link in chat, or use Share to open the chat box on guild, party, raid, or say with the recipe's link, or its item's, typed.
- **State preservation.** Window position, filters, sort, search, and selection persist between sessions. Settings > Reset window layout puts this character's windows and filters back to the start.
- **Windows that layer like the game's own.** Click a ProfessionBuddy window and it comes to the front with the panels beside it, and another window you click comes in front of it. Tick Keep ProfessionBuddy on top in Settings to keep its windows above most others.

### On WoW: Forever

- **Show everything or Learn as you go.** List every recipe in the game, or only the ones you, your alts, or your friends have seen at a trainer, at a vendor, or as a recipe item in your bags. ProfessionBuddy asks the first time a profession opens, and Settings changes it later.
- **Trainers and vendors.** ProfessionBuddy records each trainer and vendor you visit, with learn levels, prices, and stock, and shares them with your friends.
- **Waylaid Supplies and Craftsman's Writs.** Their tooltips show what filling one costs, and the Shuffle tab's "Crates and writs" lists every crate and writ with what it asks for, what you and your alts hold, and what the rest costs. A writ this character turned in shows greyed out, and its tooltip names your alts that have not turned it in yet.
- **Camp item tooltips.** Hover a placed camp item, such as a Camp Chair or a First Aid Kit, to see what it gives at your level.
- **Pick the item an enchant goes on.** For an enchant, click the slot at the right of the craft bar and choose a worn item or one in your bags. Each Craft then enchants that item. Tick Leveling mode under Craft and ProfessionBuddy answers the game's replace prompt for you when the same enchant goes over itself on that item.
- **Where patterns drop.** ProfessionBuddy records the mob or zone each recipe pattern drops from, from your own loot and from group loot rolls, and shows it on the recipe's Source line. On WoW: Forever, friends and guildmates on 2.3.0 or later share theirs. Type `/pb drops` for a copy box of everything you recorded, to send in so drops can go into ProfessionBuddy's data.
- **Gathering loot from play.** Ore veins, herbs, and skinnable mobs start from Classic data and switch to what you and your friends gathered once you have gathered them 10 times together. If a record looks wrong, such as one herb listed under another, ProfessionBuddy hides it, and Review gathering loot in Settings lets you remove or keep it.

The profession window covers Blacksmithing, Leatherworking, Tailoring, Engineering, Alchemy, Enchanting, Cooking, First Aid, and Mining and Smelting. Rogues get Poisons on both games. TBC Classic Anniversary adds Jewelcrafting. WoW: Forever adds Herbalism, Skinning, and Fishing. Gathering tooltips cover Mining, Herbalism, and Skinning on both games.

## Installation

- **CurseForge or addon managers:** search "ProfessionBuddy" in your addon manager and install it for automatic updates, or download it from the [CurseForge page](https://www.curseforge.com/wow/addons/professionbuddy).
- **Manual:** download the release zip and extract the `ProfessionBuddy` folder into the game's `Interface/AddOns/` folder. One download serves both games: each loads its own toc.

## Usage

Open a profession, click the minimap button, or type `/pb` (or `/profbuddy`). The gear icon in the window opens Settings, and so does a right click of the minimap button. Your saved data lives in `WTF/.../SavedVariables/ProfessionBuddy.lua`.

## Recipe data

Skill ranges and difficulty colors come from Blizzard's client DB2 (`SkillLineAbility` and `SpellName`) for the 2.5.6 build, via [wago.tools](https://wago.tools). The generated shape is as follows:

```
skillRange = {learn, trivLow, floor((trivLow+trivHigh)/2), trivHigh}
```

Learn levels (the trainer "requires" value) are absent from DB2 (`MinSkillLineRank` is 1), so those come from the trainer. For a later client build, re-pull and regenerate.

WoW: Forever has its own data, baked from that client's DB2 tables by `tools/bake_forever_db2.py`. No TBC data loads there. Learn levels come from trainer captures and from the trainers players visit in game. Gathering data for both games comes from cmangos (TBC) and VMaNGOS (Classic) through `tools/gather_db.py`.

## Bug reports

Install [!BugGrabber](https://www.curseforge.com/wow/addons/bug-grabber) and [BugSack](https://www.curseforge.com/wow/addons/bugsack), reproduce the issue, and open an issue with the full Lua error. Run `/pb bug` for a pre-filled report template.

## Build and packaging

`tools/release.py` builds and checks the release zip: a single `ProfessionBuddy/` folder, the four tocs, and every file they load. It runs the Lua test harnesses, the recipe data linter, and a global-write check first, and the same checks run on GitHub on every push. There is no `.pkgmeta` packager config. Release notes for every version are in [CHANGELOG.md](CHANGELOG.md).

## License

[MIT](LICENSE). Bundled libraries under `Libs/` (LibStub, CallbackHandler-1.0, ChatThrottleLib, Ace3: AceComm-3.0 and AceSerializer-3.0, and LibAHTab-1-0, the auction house tab on WoW: Forever) retain their own permissive licenses. LibDataBroker-1.1 and LibDBIcon-1.0 (the minimap button) keep their authors' own terms; see [LICENSE](LICENSE).

## Credits

Created by m4ru. Built on the Ace3 library suite.

## Thanks

Major thanks to my friends Blargle and Shrekcheeks, who assisted greatly in testing every build of ProfessionBuddy with me in game on both clients.

Thanks also to Zorden, whose review of the profession window shaped the Classic look and the quantity buttons.
