# Screenshot list

This file lists every screenshot in README.md and the CurseForge gallery,
how to set it up, and which code draws it. The addon zip leaves this
file out.

At each release, compare the changed files with the Code column. Retake
any shot whose code changed in a way you can see.

## How to take a shot

1. Set up the screen with the steps in the /pbt setup column.
2. Type `/pbt shot`, or `/pbt shot <frame name>` for a frame other than
   the PB windows. The Tester saves two PNGs and records the frame's
   rectangle in `ProfBuddyTesterDB.shots`.
3. Type `/reload` so WoW writes the record to the saved variables file.
4. Crop each PNG from its record:
   `k = scale * physH / 768`, `x = left * k`,
   `y = physH - (bottom + height) * k`, `w = width * k`, `h = height * k`.
   The PB tab row (Characters to Cooldowns) sits below
   `ProfBuddyTradeSkillFrame`, so add the tab buttons to the crop.

Take every shot on WoW: Forever in the Modern look unless a row says
otherwise. No shot may show a real player's name, so any row with a Yes
in the Names column needs fake data from /pbt.

## Shots

Paths in the Code column are under `ProfessionBuddy/`. A Planned entry
in the /pbt setup column is a fake that /pbt does not have yet. README
is the README.md line that shows the shot. CF copy says whether
media/curseforge/ has a copy sized for the CurseForge gallery.

| # | Screen | File in media/ | Look | Names | /pbt setup | Code | README | CF copy |
|---|---|---|---|---|---|---|---|---|
| 1 | Characters tab | CharactersTab.png | Modern | Yes | Planned: fake alt names | UI/CharacterPanel.lua | 54 | Yes |
| 3 | Friends tab | FriendsTab.png | Modern | Yes | `/pbt fixture` | UI/FriendsPanel.lua | 54 | No |
| 4 | A friend's recipes | AltWindow.png | Modern | Yes | `/pbt fixture`, then open its recipes | UI/GuildPanel.lua, UI/TradeSkillFrame.lua | 56 | Yes |
| 5 | Guild tab | GuildTab.png | Modern | Yes | `/pbt guild` | UI/GuildPanel.lua | 56 | Yes |
| 7 | Orders, Direct and History | OrdersHistory.png | Modern | Yes | Planned: direct orders and history | UI/OrdersPanel.lua | 63 | Yes |
| 8 | Orders, Guild Board and Find a crafter | OrdersTab_GuildBoard_FindACrafter.png | Modern | Yes | `/pbt board` | UI/OrdersPanel.lua | 63 | Yes |
| 10 | Shuffle tab | ShuffleTab.png (to add) | Modern | No | Planned: Shuffle data | UI/ShufflePanel.lua | None | None |
| 11 | Shuffle, Crates and writs | Shuffle_CratesWrits.png (to add) | Modern | No | Planned: crates and writs | UI/ShufflePanel.lua, UI/CratesView.lua | None | None |
| 12 | Cooldowns tab | CooldownsTab.png (to add) | Modern | Yes | `/pbt cooldown alt`, `/pbt cooldown friend`, `/pbt cooldown guild` | UI/CooldownsPanel.lua | None | None |
| 13 | Profession window | MainWindow.png | Modern | No | None | UI/TradeSkillFrame.lua, UI/Theme.lua | 28 | Yes |
| 14 | Profession window | MainWindow_Classic.png | Classic | No | None | UI/TradeSkillFrame.lua, UI/Theme.lua | 28 | Yes |
| 15 | Material calculator | MaterialCalc.png | Modern | No | None | UI/TradeSkillFrame.lua, MaterialCalc.lua | 37 | Yes |
| 17 | Learnable now, with trainer info | MainWindow_LearnableNow_Trainer.png | Modern | No | None | UI/TradeSkillFrame.lua | 39 | No |
| 18 | Search by material | MainWindow_SearchByMaterial.png | Modern | No | None | UI/TradeSkillFrame.lua | 39 | No |
| 20 | Enchant target slot | EnchantTarget.png (to add) | Modern | No | `/pbt enchant on` | UI/TradeSkillFrame.lua | None | None |
| 21 | Settings panel | Settings.png | Modern | No | None | UI/TradeSkillFrame.lua | 75 | Yes |
| 22 | Look picker | LookPicker.png (to add) | Modern | No | Planned: show the look picker again | UI/Theme.lua | None | None |
| 23 | Show everything or Learn as you go | PlayStylePrompt.png | Modern | No | Planned: show the prompt again | Knowledge.lua | 46 | Yes |
| 29 | Mining node tooltip | MiningTooltip.png | Modern | No | `/pbt shot GameTooltip` | UI/TradeSkillFrame.lua | 70 | Yes |
| 30 | Herb node tooltip | HerbalismTooltip.png | Modern | No | `/pbt shot GameTooltip` | UI/TradeSkillFrame.lua | 70 | No |
| 31 | Skinnable mob tooltip | SkinningTooltip.png | Modern | No | `/pbt shot GameTooltip` | UI/TradeSkillFrame.lua | 70 | No |
| 32 | Item tooltip, Craftable by and Held by | ItemTooltip.png (to add) | Modern | Yes | `/pbt fixture`, then `/pbt shot GameTooltip` | UI/TradeSkillFrame.lua | None | None |
| 36 | Trainer skill-up numbers | TrainerSkillUps.png (to add) | Modern | No | `/pbt shot ClassTrainerFrame` | UI/Trainer.lua | None | None |

## Not checked in the game yet

- Whether a tooltip stays shown while you type `/pbt shot GameTooltip`.
- Whether the Forever trainer window's name is `ClassTrainerFrame`.
- Whether real friends or guild members show next to the /pbt fakes on
  shots 3, 4, 5, 8, 12, and 32.

## Shots that leave

- MissingRecipe_TrainerLearnable.png (README line 37, CF): shot 17 covers it.
- MainWindow_ShareSelection.png (README line 41): dropped from the list.

## Later

- Auction House tab: after 2.2.11, because its search buttons change that
  screen.
