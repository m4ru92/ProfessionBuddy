# Screenshot list

This file lists every screenshot in README.md and the CurseForge gallery,
how to set it up, and which code draws it. The addon zip leaves this
file out.

At each release, compare the changed files with the Code column. Retake
any shot whose code changed in a way you can see.

## How to take a shot

1. Stand where the background behind PB's windows is plain and dark.
2. Type `/pbt shots` and the shot numbers, such as `/pbt shots 1 3 14`.
   The Tester fills in made-up names and data, opens each screen, and
   takes the shot. When chat asks you to open or click something, do it,
   then type `/pbt shots next`. For a tooltip, type it first, then hover
   before the count ends.
3. Type `/reload` so WoW writes the records to the saved variables file.
4. Crop each PNG to its `crop` record in `ProfBuddyTesterDB.shots`. The
   record is x, y, width, and height in pixels of the PNG, and its
   `asked` or `saved` time matches the PNG's file name.
5. Scale the copy in media/curseforge/ to at most 834 pixels wide.

Take every shot on WoW: Forever in the Modern look unless a row says
otherwise. Shot 14 is from TBC Anniversary. No shot may show a real
player's name, so check every name in the rows with a Yes in the Names
column.

## Shots

Paths in the Code column are under `ProfessionBuddy/`. README is the
README.md line that shows the shot. CF copy says whether
media/curseforge/ has a copy sized for the CurseForge gallery. Take shot
14 in its own run, with Window style set to Classic; `/pbt shots`
refuses to mix looks.

| # | Screen | File in media/ | Look | Names | /pbt setup | Code | README | CF copy |
|---|---|---|---|---|---|---|---|---|
| 1 | Characters tab | CharactersTab.png | Modern | Yes | `/pbt shots 1` | UI/CharacterPanel.lua | 54 | Yes |
| 3 | Friends tab | FriendsTab.png | Modern | Yes | `/pbt shots 3` | UI/FriendsPanel.lua | 54 | Yes |
| 4 | A friend's recipes | AltWindow.png | Modern | Yes | `/pbt shots 4` | UI/GuildPanel.lua, UI/TradeSkillFrame.lua | 56 | Yes |
| 5 | Guild tab | GuildTab.png | Modern | Yes | `/pbt shots 5` | UI/GuildPanel.lua | 56 | Yes |
| 7 | Orders, Direct and History | OrdersHistory.png | Modern | Yes | `/pbt shots 7` | UI/OrdersPanel.lua | 63 | Yes |
| 8 | Orders, Guild Board and Find a crafter | OrdersTab_GuildBoard_FindACrafter.png | Modern | Yes | `/pbt shots 8`, then type `bag` in Find a Crafter | UI/OrdersPanel.lua | 63 | Yes |
| 10 | Shuffle tab | ShuffleTab.png | Modern | No | `/pbt shots 10` | UI/ShufflePanel.lua | 70 | Yes |
| 11 | Shuffle, Crates and writs | Shuffle_CratesWrits.png | Modern | No | `/pbt shots 11` | UI/ShufflePanel.lua, UI/CratesView.lua | 70 | Yes |
| 12 | Cooldowns tab | CooldownsTab.png | Modern | Yes | `/pbt shots 12` | UI/CooldownsPanel.lua | 72 | Yes |
| 13 | Profession window | MainWindow.png | Modern | No | `/pbt shots 13`, then open a profession and click a recipe | UI/TradeSkillFrame.lua, UI/Theme.lua | 28 | Yes |
| 14 | Profession window | MainWindow_Classic.png | Classic | No | `/pbt shots 14`, then open a profession and click a recipe | UI/TradeSkillFrame.lua, UI/Theme.lua | 28 | Yes |
| 15 | Material calculator | MaterialCalc.png | Modern | No | `/pbt shots 15`, then click a recipe and Material Calculator | UI/TradeSkillFrame.lua, MaterialCalc.lua | 39 | Yes |
| 17 | Learnable now, with trainer info | MainWindow_LearnableNow_Trainer.png | Modern | No | `/pbt shots 17`, then set View to Learnable now and click a trainer recipe | UI/TradeSkillFrame.lua | 41 | No |
| 18 | Search by material | MainWindow_SearchByMaterial.png | Modern | No | `/pbt shots 18`, then type a material in the search box | UI/TradeSkillFrame.lua | 39 | Yes |
| 20 | Enchant target slot | EnchantTarget.png (to add) | Modern | No | `/pbt shots 20`, after `/pbt enchant on`, then click an enchant | UI/TradeSkillFrame.lua | None | None |
| 21 | Settings panel | Settings.png | Modern | No | `/pbt shots 21` | UI/TradeSkillFrame.lua | 88 | Yes |
| 22 | Look picker | LookPicker.png | Modern | No | `/pbt shots 22` | UI/Theme.lua | 33 | Yes |
| 23 | Show everything or Learn as you go | PlayStylePrompt.png | Modern | No | `/pbt shots 23` | Knowledge.lua | 46 | Yes |
| 29 | Mining node tooltip | MiningTooltip.png | Modern | No | `/pbt shots 29`, then hover over a mining node | UI/TradeSkillFrame.lua | 83 | Yes |
| 30 | Herb node tooltip | HerbalismTooltip.png | Modern | No | `/pbt shots 30`, then hover over an herb | UI/TradeSkillFrame.lua | 83 | No |
| 31 | Skinnable mob tooltip | SkinningTooltip.png | Modern | No | `/pbt shots 31`, then hover over a dead beast you can skin | UI/TradeSkillFrame.lua | 83 | No |
| 32 | Item tooltip, Craftable by and Held by | ItemTooltip.png | Modern | Yes | `/pbt shots 32`, then hover over an item in your bags | UI/TradeSkillFrame.lua | 77 | Yes |
| 36 | Trainer skill-up numbers | TrainerSkillUps.png | Modern | No | `/pbt shots 36`, at a profession trainer, then click a recipe | UI/Trainer.lua | 41 | Yes |

## Not retaken for 2.2.9

- 17, 29, 30, and 31 keep their earlier shots.
- 20 has no shot yet. It needs a WoW: Forever character with Enchanting.

## Later

- Auction House tab: after 2.2.11, because its search buttons change that
  screen.
