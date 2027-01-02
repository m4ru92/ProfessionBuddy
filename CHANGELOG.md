# Changelog

Every ProfessionBuddy release, newest first. Each entry lists what is new, what changed and what was fixed, and whether it works with older versions.

## 2.3.1 - 2027-01-01

Shift-clicking a recipe now links the recipe in chat, like the game's own profession window. On WoW: Forever, ProfessionBuddy lets the game open a profession link first and only steps in when the game doesn't, and another player's book shows whose it is and counts their recipes, not yours. When someone adds you, the Friends tab now lets you accept or decline. On WoW: Forever, clicking one of your professions while you're dead opens your saved list of it.

<!-- more -->

**New**

- Friend requests: when someone adds you in ProfessionBuddy, a chat line tells you, and the Friends tab lists them with Accept and Decline. Accept adds them and syncs both ways. Decline hides that player's requests for good, and they aren't told. The Friends tab shows how many are waiting. A request stays for 30 days, on the character they added.
- WoW: Forever: while you're dead or a ghost, opening one of your professions shows your saved list of it, so you can still browse your recipes. Once you're alive, open it again to craft. Lucido asked for this.

**Changed**

- Shift-click a recipe in the list to link the recipe in chat, as the game's own profession window does. Before, it linked the crafted item. Where only an item fits, such as the auction house search box, it still puts in the item. Hircus asked for this.
- The Share menu now has "Post recipe" and "Post item". Recipes that don't make an item, such as enchants, show only "Post recipe".
- WoW: Forever: a book opened from another player's profession link shows their name on the skill bar.
- WoW: Forever: the skill bar takes the full width of the window when the link button is hidden.
- WoW: Forever: when you click a profession link and the game doesn't open it, the chat line now says so, and says whether ProfessionBuddy can show a saved copy, is asking that player's ProfessionBuddy, or can't help.
- WoW: Forever: the link button's tooltip now says that guildmates, group members, and ProfessionBuddy friends who run ProfessionBuddy can still open your link when the game can't.

**Fixed**

- WoW: Forever: clicking a profession link printed a ProfessionBuddy message and asked the player for their recipes even when the game opened the book. ProfessionBuddy now waits for the game and says nothing if the book opens. Jaxyl reported it on CurseForge.
- WoW: Forever: in another player's book, Missing, From Trainer, and Learnable now used your recipes and level. They now use the recipes in that book and, when ProfessionBuddy knows it, that player's level.
- WoW: Forever: in another player's book, a recipe you had on cooldown showed your own cooldown time. Another player's book now shows no cooldowns.

**Note**

- 2.3.1 still syncs with friends and guildmates on 2.3.0. You see a friend request only when you have 2.3.1 and the player who added you has 2.3.0 or later.

## 2.3.0 - 2026-12-31

Green shields and held off-hand items now show armor disenchant results, and on WoW: Forever, items whose quality or level Forever changed show results to match. The mail window's PB button no longer sits under the postage. On WoW: Forever, the skill bar shows your next profession rank and who teaches it. Friends share where they saw recipes drop, and disenchant results are learned from what you and your friends disenchant. Guildmates' new recipes arrive sooner.

<!-- more -->

**New**

- WoW: Forever: hover the skill bar in the profession window to see your next rank, the skill and level it needs, and the trainers who teach it. ProfessionBuddy saves the ranks a trainer lists when you open one, and friends and guildmates on 2.3.0 share theirs. Eleven Thunder Bluff trainers and four Undercity trainers are built in.
- WoW: Forever: friends and guildmates on 2.3.0 share where they saw recipes drop, and a recipe's Source line and tooltip include their drops. A drop your whole group saw counts once. The same drop in separate groups counts for each. For drops recorded before this update, each friend counts once per mob or zone.
- WoW: Forever: a recipe that dropped in a dungeon showed only the zone. ProfessionBuddy now looks up the mob's name once you are outside, for drops already recorded too.
- WoW: Forever: ProfessionBuddy learns what items disenchant into. Once you, your friends, and guildmates on 2.3.0 have disenchanted 25 items that share the same results, "Disenchants into" shows what you all got instead of the Classic data. A material nobody has seen yet stays listed as "not seen yet". Items with no Classic data show what was seen, with chances after 25.
- WoW: Forever: while you have an Arcane Salvager's Boosted Disenchanting buff, "Disenchants into" shows boosted results. They are kept apart from normal ones. Until 25 have been seen, it shows an estimate, based on player reports, with one more at the top of each dust and essence range.

**Changed**

- Guildmates' new recipes arrive sooner, with less syncing in the background. ProfessionBuddy now shares how many recipes you know in each profession when you log in. Guildmates download your list right away if that number changed, and skip it if it didn't. Guildmates who know a recipe with a cooldown still refresh every 12 hours, so the Cooldowns tab stays current. This works between players on 2.3.0; anyone on an older version refreshes every 12 hours as before.
- Guild tab: "Recipes from 2h ago" on a profession's tooltip now counts from the last time ProfessionBuddy confirmed the list was right, not only from the last download.
- When you click Sync on someone who hasn't added you, ProfessionBuddy now says so and tells you what to ask them to type. Before, it said they were offline or not running ProfessionBuddy. This needs both of you on 2.3.0. If they have an older version, the message lists it as a possible reason. If you have sharing turned off, nobody is told.
- Battle.net friends window: a yellow line now warns you while "Also trust them" is off, because friends added that way can't sync with you. The chat line for each friend added says so too, and how to fix it.
- Battle.net friends window: ticking a friend now adds the character they're playing, even with "Auto-add picked friends" off. "Auto-add picked friends" now only decides whether their other characters are added as they log in. "Also trust them" works with it off too.
- Battle.net friends window: if ProfessionBuddy can't add a ticked friend who's in WoW, the window says why next to their name, such as "on the other faction".
- WoW: Forever: the "Disenchants into" heading now says where its numbers come from: "(Classic data)" or "(seen 40 times)".

**Fixed**

- WoW: Forever: the Battle.net button stopped adding friends. The game no longer sends a realm for them, and ProfessionBuddy skipped anyone without one. Friends you've already ticked are added the next time they're online if "Auto-add picked friends" is on.
- The Battle.net button did nothing on the first click after you logged in or reloaded. It now opens the window.
- Battle.net friends window: "Also trust them" skipped a friend's character that was already on your contacts list from being in a group with you, so they still couldn't sync with you. They are now trusted and synced once, like a new one.
- "Disenchants into" on green shields and held off-hand items showed mostly essence, like a weapon. It now shows mostly dust, like armor. On TBC Anniversary this also covers three green relics. Sushicats reported it on Mystical Orb of the Prophet.
- WoW: Forever: items whose quality or item level Forever changed showed results for their old values. A green item that is now blue, such as Orb of Soran'ruk, showed mostly dust or essence instead of a shard. Some blue items new in Forever, such as Veteran's Chain Shirt, had the same problem. The results now follow Forever's values and are marked as an estimate.
- WoW: Forever: nine items that can't be disenchanted there, such as Lucky Fishing Hat, no longer show disenchant results.
- WoW: Forever: nine level 15 blue items, such as Glowing Copper Boots, showed no disenchant results. They now show Small Glimmering Shard, marked as an estimate.
- TBC Anniversary: the Thero-shan set, Rockfist, and Stormshroud Gloves showed the wrong disenchant materials, and three High Warlord's items that can't be disenchanted showed results.
- The PB contacts button on the Send Mail window was covered by the postage text once postage reached 1 silver. It is now at the left end of the title bar.
- WoW: Forever: a recipe drop named its zone twice when the area had the same name, such as "Shadowfang Keep, Shadowfang Keep".

**Note**

- 2.3.0 still syncs with friends and guildmates on 2.2.11. Shared recipe drops, disenchant results, trainer ranks, and recipe counts need 2.3.0 on both sides.

## 2.2.11 - 2026-12-27

Look up auction prices for a recipe, or for your whole recipe list, from the profession window. Choose which columns the Shuffle tab shows. On WoW: Forever, loot you gather is no longer recorded under the wrong herb or ore vein.

<!-- more -->

**New**

- Scan: at the auction house, a Scan button next to the selected recipe's name looks up prices for the item it makes and its materials, including the materials of any part one of your characters can craft. Materials a vendor sells, and items that can't be auctioned, are left out. Asked for by Avo.
- Scan list: a button at the bottom of the profession window does the same for every recipe the list shows, so filters, the search box, and closed groups decide what is searched. It says how many items there are and about how long that takes, and asks before it starts.
- With Auctionator, both buttons use Auctionator's own search and open its Shopping tab. Without it, ProfessionBuddy searches one item at a time, and you can click the button again to stop. With TSM and no Auctionator, the buttons don't show.
- WoW: Forever: a Review gathering loot button in Settings lists the herb and ore records that look wrong, yours and your friends'. Pick which of yours to remove or keep, and which of your friends' to show or hide. Nothing you saved changes until you click the button in that window. A chat line at login tells you when you have some to look at.
- Choose your columns: on the Shuffle tab, a button at the end of the column headers, or a right-click on any header, lists the columns of Vendor shuffle, or of Crates and writs, to show or hide. Each view remembers its own, for the whole account.

**Fixed**

- WoW: Forever: what you gathered could be recorded under another herb or ore vein, if your mouse had moved to a different one by the time you started gathering. Mageroyal could then list Bruiseweed on its tooltip. ProfessionBuddy now uses the name the game gives for what you clicked. Reported by Jaxyl.
- WoW: Forever: records that already look wrong, such as Bruiseweed from Mageroyal, are left out of tooltips and are no longer shared with friends. A bonus Black Lotus from a high-level herb is not counted as wrong.

**Note**

- WoW: Forever: the herb counts ProfessionBuddy ships, such as x1-3, were collected before the hotfix of December 17 that raised how many herbs a node gives. Counts from your own gathers, and your friends', show what you really get.

## 2.2.10 - 2026-12-26

See whose cooldowns are ready in Find a Crafter and on item tooltips, and what a craft earns as a share of its cost.

<!-- more -->

**New**

- Find a Crafter: a recipe with a cooldown shows Ready in green, or the time left in orange, after each crafter's name. Crafters who are ready list first, then the ones ready soonest. A friend's or guildmate's times turn gray and say when they synced once the sync is older than "Cooldowns turn gray after" in Settings, as on the Cooldowns tab.
- Recipe details: on a friend's or guildmate's recipe, the cooldown line says how long ago they synced, so you know how recent it is before you order. It turns gray when the sync is old.
- Item tooltips: an item made on a cooldown, such as Primal Mooncloth or Arcanite Bar, lists who can make it and whether they are ready, for you, your alts, your friends, and your guildmates. It follows the Show in tooltips boxes and the Held by limit in Settings. Items you can also make without a cooldown, and materials that other cooldown crafts use, such as primals and essences, don't get the list.
- ROI: the price line shows a craft's profit as a share of its cost, such as "Profit: +1g 20s (35% ROI)", and the Shuffle tab has an ROI column you can sort by. ROI is gray when one craft earns under 10s, so a big percent on a few copper doesn't stand out. Change the amount in Settings, under Prices. Asked for by Merder.

**Changes**

- WoW: Forever data includes Blizzard's hotfixes up to 2026-12-26, which add a disenchant estimate for Scarlet Judge's Mace. No recipes changed. Gathering, vendor, and disenchant data come from VMaNGOS a69907e, with nothing else changed.

**Fixes**

- WoW: Forever: pressing K in combat gave an error if the profession window hadn't been open yet since you logged in or reloaded, and K then did nothing until the next reload. K now opens Blizzard's profession book there, and ProfessionBuddy takes over when combat ends. The same goes for opening a profession that way.
- WoW: Forever: K could also give an error in any later fight, after the profession window had been open. K opens and closes the book in those fights too.
- Clicking a button on the game's trade or mail confirmation gave an error. ProfessionBuddy now leaves those windows alone.
- WoW: Forever: using an item from your bags in combat could give an error that named ProfessionBuddy, and the item wasn't used. It happened when you first opened your bags during a fight.
- WoW: Forever: the camping recipes you learn at 300, such as Master Forge and Arcane Forge, are orange at 300. They were gray.

## 2.2.9 - 2026-12-22

The recipe list has favorites and a Materials filter, and the detail panel can total its prices. The Shuffle tab's per hour counts the casts for crafted materials. On WoW: Forever, recipes keep their colors at a skill cap, and there are six more recipes.

<!-- more -->

**New**

- Recipe list: a Materials filter on the Known and Vendor shuffle views shows only the recipes you have the materials for. Pick Bags, Bags + bank, or Bags + bank + alts. It counts from what ProfessionBuddy saved: your bank as of your last bank visit, and your alts as of their last login. Alts count only on your realm and faction, and friends never count.
- Recipe favorites: the star next to Share in the detail panel pins a recipe in a Favorites group at the top of the recipe list, in every sort, and puts a small gold star on its icon. Favorites are shared by all your characters, and you can star a recipe you don't know yet. Asked for by Hircus.
- Detail panel: a Show totals checkbox under the price line adds a line with the cost, sale prices, and profit for every craft you can make, or for the number in the Craft box when it is above 1. Asked for by Kluga.

**Changes**

- WoW: Forever recipe data is from game build 1.60.1.71619 with Blizzard's hotfixes up to 2026-12-22. It adds six recipes at skill 300, each taught by a recipe item: Blessed Moonwell Water (Alchemy), Dark Iron Brazier (Blacksmithing), Wisplight Lantern (Enchanting), Moongazer's Lens (Engineering), Drums of Glory (Leatherworking), and Shroud of Stars (Tailoring). The game files don't say where those recipe items come from. Might of the Timbermaw moves from Leather Chestguards to Leather Belts in Leatherworking.
- WoW: Forever gathering, vendor, and disenchant data come from VMaNGOS 89a0aef. The disenchant estimates cover 61 more items.

**Fixes**

- Recipe list (WoW: Forever): at a skill cap, such as 150/150 or 300/300, your known recipes keep their orange, yellow, and green colors instead of all turning gray, so the Skill-ups sort and the Skill-up filter work at a cap again. Reported by Hircus. On both games, the detail panel adds "(train the next rank to gain skill)" to a colored recipe's difficulty when you are at a cap below the highest one.
- Recipe list: gray recipes now sort by recipe level, highest first, so a stronger enchant sits above a weaker one in the Category and Skill-ups sorts. Reported by Hircus.
- Recipe list: a long recipe name stops before the text on the right, such as "320 to yellow", instead of running under it. Reported by Sushicats.
- Shuffle tab: per hour now counts the casts for materials PB prices as crafted, such as the Heavy Blasting Powder in Heavy Dynamite, asked for by Kluga. It counted only the last craft's cast.

## 2.2.8 - 2026-12-13

ProfessionBuddy keeps every tab's filters after a reload, Settings has a Reset window layout button, and WoW: Forever recipes have the materials from Blizzard's latest hotfixes.

<!-- more -->

**Changes**

- The Cooldowns, Shuffle and Guild tabs keep their filters, sort and search after a /reload or logout, as the profession window already did. On the Cooldowns tab that is the Who and Show menus. The Orders tab keeps the Guild Board filter text; posting an order still clears it. On WoW: Forever, Crates and writs keeps them too. Each character keeps its own. They are kept while Remember window state between opens and Keep after a reload or logout are both ticked in Settings.
- Settings: a Reset window layout button under Keep after a reload or logout. Click it and pick Yes, and this character's ProfessionBuddy windows move back to the middle of the screen, and every tab goes back to the filters, sort and search it starts with. The profession window forgets what it kept for each profession, such as the recipe you picked; the profession open now keeps its recipe and goes back to its start filters. There is no reload, and your other characters and settings stay as they are.
- WoW: Forever recipe data is from game build 1.60.1.71346 with Blizzard's hotfixes up to 2026-12-13. Gathering, vendor and disenchant data come from VMaNGOS 4cde981, with nothing else changed.

**Fixes**

- WoW: Forever recipe data includes Blizzard's hotfixes, which change the game's data with no new game build. 2.2.7 missed the 2026-12-08 hotfix that cut the materials of reputation recipes: Bottomless Reagent Bag takes 4 Mooncloth, not 12, and Netherlight Cuffs takes 10 Bolts of Mageweave, not 18. 221 recipes change, and Engineering gains Ez-Thro Radiation Bomb and High-Yield Radiation Bomb. Disenchant estimates cover about 1,600 more items, which only the hotfixes list.

## 2.2.7 - 2026-12-10

ProfessionBuddy tells you when a cooldown is ready, and the Cooldowns tab shows your Salt Shaker, has a Show menu, and exports your cooldowns to a calendar.

<!-- more -->

**Changes**

- The Cooldowns tab has a Salt Shaker row for you and each of your alts with one in their bags or bank, under Leatherworking. ProfessionBuddy reads its cooldown while it is in your bags and starts its 71 hours when you use it. On an alt, the time is from that alt's last login. Until ProfessionBuddy has read it, the row shows Unknown in gray and goes last; hover it to see how to read it. Clicking the row does nothing, as the Salt Shaker is not a recipe. Friends' and guildmates' Salt Shakers come in a later version.
- The Cooldowns tab's Show ready box is now a Show menu: All, Ready, On cooldown or Unknown. All lists everything, as the ticked box did. Ready, On cooldown and Unknown each list only those rows; Unknown is a Salt Shaker ProfessionBuddy has not read yet. Show starts on All each time you log in or reload.
- Export to calendar, on the Cooldowns tab, gives you the cooldowns listed now as calendar text. Copy it into a new text file named cooldowns.ics and open that file with your calendar. Each cooldown still running is a 15 minute event at the time it is ready, characters you collapsed included; ready and unknown ones are left out. The button is gray while Show is on Ready or Unknown, or when nothing listed is on cooldown, and hovering it says why.
- ProfessionBuddy tells you when a cooldown comes ready. In Settings, under Cooldowns turn gray after, pick whose cooldowns: Off, You and alts, You, alts and favorites, or Everyone. Under Alert with, tick Chat line or Sound, and pick On screen: Nothing, Message or Pop-up box. The message shows in large letters mid-screen, where raid warnings show. The pop-up waits until combat ends, and its Open Cooldowns button opens the Cooldowns tab. Each cooldown alerts once for each time it comes ready. Summary of ready cooldowns at login sends what came ready while you were away as one alert. You start with You and alts, a chat line and the login summary. Cooldowns already ready when you update do not alert.
- WoW: Forever: in Crates and writs, a writ's tooltip names your other characters that have not turned it in yet, now that each writ can be turned in once per character. A character ProfessionBuddy has not seen since this update shows as Not known yet until you log in on it once. When all of them have, it says Turned in on all your alts. Friends and guildmates are not listed, and this is not sent to them. The row still turns gray only for the character you are on.
- Settings: the Prices section is in the right column, so the two columns are closer in length.
- WoW: Forever recipe data is from game build 1.60.1.71346, with no recipe changes. Gathering, vendor and disenchant data come from VMaNGOS a01f5fd, with nothing else changed.

**Fixes**

- WoW: Forever: a writ you turned in said Done today in its tooltip, but since the game's 12-08 hotfix each writ can be turned in only once per character. It now says Already turned in on this character.
- WoW: Forever: where ProfessionBuddy had no top skill for a profession, it used 375, TBC's top. It uses 300, Forever's top.

## 2.2.6 - 2026-12-07

A Cooldowns tab shows every cooldown craft you, your alts, your friends and your guildmates know and when each is ready.

<!-- more -->

**Changes**

- A Cooldowns tab, in the main window and at the bottom of the profession window, lists every recipe with a cooldown that you and your alts know, grouped by character. Each row shows the recipe, who knows it, the time left or Ready in green, and the profession. Hover a row for the exact day and hour it is ready. Recipes on one shared timer, like transmutes, are one row, such as Transmutes (2), and hovering it lists them. You come first, then your alts, then characters with something ready, then the soonest. Click a character's heading to collapse their rows into one line, like 2 ready, next in 4h 12m; ProfessionBuddy remembers it after a /reload. Untick Show ready to list only what is still on cooldown. Click the Who heading to sort characters by name. Click a row to open that recipe in the profession window.
- Type /pb cooldowns to open the Cooldowns tab, and /pb shuffle to open the Shuffle tab.
- The Cooldowns tab also lists your friends' and guildmates' cooldown crafts, from their last sync. The Synced column shows how long ago that was, like 4h ago. A friend's or guildmate's rows turn gray when their last sync is older than the setting Cooldowns turn gray after, under Friend data in Settings: 1 day, 3 days or 7 days, 3 days to start. Right-click a friend's or guildmate's row to whisper them or invite them to your group, the same menu as on the Guild tab.
- Friends and guildmates you starred as favorites on the Friends or Guild tab come right after you and your alts in the Cooldowns tab. You can also click the star on a friend's or guildmate's heading in the Cooldowns tab. The Who filter starts on You, alts and favorites, and also has Favorites on its own. Friends and guildmates start collapsed, so a big guild does not bury your own rows; click a heading to open one. Collapse all and Expand all open or close every character listed.
- Settings > Prices: the Profit in the recipe list box is now Recipe list shows, with Nothing, Profit or Cost. Cost puts what one craft costs in materials beside each recipe, so enchants, which have no sale price, show their cost too. If you had the box ticked, it starts on Profit. The Sort menu has Cost too: pick it once for cheapest first, again for dearest first; recipes with a material that has no price go last either way. rokartm asked for it.
- WoW: Forever: a Leveling mode box under Craft, beside the enchant target. While it is ticked, ProfessionBuddy answers the game's replace prompt for you when the same enchant goes over itself on that item, as when you level on one item. It starts unticked and ProfessionBuddy remembers it.
- WoW: Forever recipe data is from game build 1.60.1.71309. Pincer Bites takes Mild Spices in place of Simple Flour, and Skywall Souffle takes 1 Small Egg and Mild Spices in place of 2 Small Eggs and Simple Flour. SAF-T Copper Bomb and SAF-T Tabs take Linen Cloth in place of a Linen Cloak. Gathering, vendor and disenchant data come from VMaNGOS f57cf82, with nothing else changed.

**Fixes**

- WoW: Forever: ProfessionBuddy answers the game's replace prompt for you only while Leveling mode is ticked, and only when the same enchant goes over itself on your picked item after you answered Yes there once, as when you level on one item. Putting a different enchant on that item always asks you first, so ProfessionBuddy can no longer replace another enchant without your click. Kluga and NotDave pointed it out.

## 2.2.5 - 2026-12-01

Other windows can come in front of ProfessionBuddy, and recipes indent under their category.

<!-- more -->

**Changes**

- ProfessionBuddy's windows now sit on the same layer as most other windows, so whichever window you click comes to the front, and a ProfessionBuddy window comes to the front when it opens. A window and the panels beside it, like the Material Calculator, come to the front together. Until now they always stayed on top. To keep them on top as before, tick Keep ProfessionBuddy on top in Settings. Kluga asked for it.
- In the profession window's recipe list, recipes indent under their category heading, and recipes under a subcategory indent one step further, so the list is easier to read. This is in Category and Rarity sort, the sorts with headings. Avo asked for it.

## 2.2.4 - 2026-11-29

Profession cooldowns start the moment you craft, the profession window shows which ones are ready, and on WoW: Forever you can pick the item an enchant goes on and ProfessionBuddy records where recipe patterns drop.

<!-- more -->

**Changes**

- ProfessionBuddy knows which recipes have a cooldown, how long it lasts, and which recipes share one timer, from each game's own spell data: 29 recipes on TBC Classic Anniversary and 15 on WoW: Forever. On TBC Classic Anniversary every transmute shares one 20 hour timer, and Prismatic Sphere and Void Sphere share a 48 hour one. On WoW: Forever, Transmute: Arcanite and Transmute: Legionite take 47 hours on the shared transmute timer, while Iron to Gold and Mithril to Truesilver have 1 hour timers of their own.
- When you craft a recipe with a cooldown, ProfessionBuddy starts its timer straight away, along with every other recipe you know on the same shared timer. On TBC Classic Anniversary, for example, one transmute starts the timer on all your transmutes. This works whether you craft from ProfessionBuddy's window or the game's own.
- The profession window shows which cooldown crafts are ready. In the detail panel, a recipe with a cooldown that is not running says Cooldown ready in green under Can make. While a recipe is on cooldown, its Can make count is red, because you have the materials but not the time, and a pocket watch shows after its counts in the recipe list. For an alt or a friend, these show the cooldown as of their last update.
- WoW: Forever: you can pick the item an enchant goes on before you craft, as in the game's own enchanting window. For an enchant, a slot shows at the right of the craft bar. Click it and choose one of your worn items or an item in your bags, and each press of Craft puts the enchant on that item. Right-click the slot to clear it. The item stays picked when you switch recipes, and shows on every enchant that can go on it. On an enchant that can't go on it, the slot greys the item, gives it a red border, and says it can't take this enchant. If the item leaves your bags and gear, ProfessionBuddy clears the slot and says so in chat. When the enchant would replace one already on the item, the game asks first. After you answer Yes once, ProfessionBuddy answers Yes for you on later crafts onto the same item and says in chat what it replaced. With no item picked, Craft puts the enchant on your cursor as before. rokartm asked for it on CurseForge.
- WoW: Forever: ProfessionBuddy records where recipe patterns drop. When a loot window holds a recipe item, it notes the mob it came from, by name where the game gives one, and the zone. Loot from a chest, or from a mob the game does not name, is noted by zone. Chat says so the first time for each pattern and source, and looting the same corpse again counts once. The recipe's Source line then shows Drop with up to 3 mobs and then how many more, in place of Undetermined, on known recipes too. Hovering it lists every mob and zone with how many times it dropped. In a group that rolls on loot, a pattern rolled on is recorded when the roll ends, for each player with ProfessionBuddy who could roll on it, under the boss the game's loot history names for it, else the zone. Type /pb drops for a copy box of everything you recorded, to paste into a comment on CurseForge or a GitHub issue so drops can go into ProfessionBuddy's data for everyone. Drops are not shared with friends yet.
- WoW: Forever recipe data is from game build 1.60.1.71139. It adds the Leatherworking recipe Centaur Hoofwarmers, taught by Pattern: Centaur Hoofwarmers, and six clam recipes, such as Clam Chowder, move from Everyday Meals to Stamina Food in Cooking. Gathering, vendor and trainer data come from VMaNGOS 917b123, with nothing else changed.

**Fixes**

- TBC Classic Anniversary: opening Enchanting cleared the cooldown on Prismatic Sphere and Void Sphere, so ProfessionBuddy never showed when they would be ready. It now reads each sphere's cooldown from the Enchanting window, as the game's own window does.
- With a cooldown line under it, Can make moved right to the middle of that line. Every line under Can make now starts at the left edge.

## 2.2.3 - 2026-11-24

A Craftsman's Writ you already turned in today shows as done, Can make can leave out what a vendor sells, the craft bar estimates how long a batch takes, and a Fishing Rack's tooltip no longer runs away.

**Highlights**

- **Writs done today:** on WoW: Forever, a Craftsman's Writ this character turned in today shows greyed out in the Shuffle tab's Crates and writs, and its tooltip says Done today on this character. Writs reset daily, and the row shows as usual again after the reset. Hircus checked in game when the game marks a writ done and when it clears.
- **Skip vendor items:** a new checkbox left of the search box in the profession window leaves materials a vendor sells, such as thread, vials and salt, out of Can make. The counts then show what your leather, cloth, bars and other materials cover. On a recipe that uses a vendor item, the detail panel's Can make line ends in (vendor items skipped). A recipe made only of vendor items keeps the game's count, and crafting still needs every material. PB remembers the checkbox for all your professions. Lucido asked for it.
- **Batch time estimate:** under the quantity box, the craft bar shows how long the crafts in the box take, such as Est. 1m 30s, at the same rate as the batch bar. It shows before you craft whatever your settings, and hides while the batch bar is on screen. With the batch bar turned off in Settings, it counts down a craft at a time as the quantity box does.

<!-- more -->

**Changes**

- WoW: Forever recipe data stays on game build 1.60.1.71037. Gathering, vendor and trainer data come from VMaNGOS 34aeaa8, with nothing else changed.

**Fixes**

- WoW: Forever: hovering a placed Fishing Rack made its tooltip grow a line 20 times a second until it filled the screen and vanished, reported by Hircus. The Rack's benefit has a duration, which the game hands over with a hidden code that picks the word (hour or hrs). The tooltip showed the word, so PB never recognised its own line and kept adding it. PB now writes the word itself, as "for 1 hour", and adds the benefit at most once each time a tooltip is shown. The Fishing Hut's text has a duration too and is fixed the same way. Until you update, unticking Settings > Camp item benefits on tooltips stops it.
- Ore vein and herb tooltips get the same limit: the skill line, Your skill line and the loot list are added at most once each time a tooltip is shown, even if the game ever stops PB from reading them back.

## 2.2.2 - 2026-11-22

A popup that asks which look PB's windows use, an idea of mine that Zorden asked for too. Placed camp items show what they give on WoW: Forever, and the recipe list sorts by rarity.

**Highlights**

- **Look picker:** at login, PB asks once which look its windows use: Classic, Modern or Match the game. Everyone sees it once, including players who already use PB. On WoW: Forever, Match the game shows greyed out until a later update brings that look. A look other than the one in use reloads your interface, and Escape asks again at the next login.
- **Camp item tooltips:** on WoW: Forever, hovering a placed camp item such as a Camp Chair or a First Aid Kit shows what it gives, with the numbers for your level. The text comes from the game, without the campfire and cooldown lines. A town Anvil, or another world object that shares a camp item's name, does not get the line. To turn it off, untick Settings > Camp item benefits on tooltips.
- **Sort by rarity:** the recipe list's Sort menu has Rarity. It keeps the category headers and puts the best items first inside each one, and choosing it again puts the worst first. Recipes that make no item, such as enchants, go last.

<!-- more -->

**Changes**

- WoW: Forever recipe data stays on game build 1.60.1.71037. Gathering, vendor and trainer data come from VMaNGOS 34aeaa8, with nothing else changed.

## 2.2.1 - 2026-11-20

A fix for the craft bars, reported by Bran: they went away partway through a long craft.

**Highlights**

- **Craft bars for long crafts:** a craft that takes longer than 10 seconds to cast kept its bars for only its first 10 seconds.

<!-- more -->

**Changes**

- WoW: Forever recipe data is from game build 1.60.1.71037. Orcish War Leggings names its teaching item, Plans: Orcish War Leggings, and you still learn it at 205. The disenchant estimates add 72 dungeon set pieces from nine sets, such as Beastmaster's, Feralheart and Heroism. Gathering, vendor and trainer data come from VMaNGOS a28c514, with nothing else changed.

**Fixes**

- The craft bars went away 10 seconds into any craft that takes longer to cast, and the Craft quantity box stopped counting down for the rest of the batch, reported by Bran. Runecloth Belt takes 60 seconds on WoW: Forever, and Silk Headband takes longer than 10 seconds on TBC Anniversary. PB gave up on a batch when no craft finished within 10 seconds of the last one. From 2.2.1, each cast gives it until that cast ends, plus 10 seconds. A craft the game refuses still ends after 10 seconds.

## 2.2.0 - 2026-11-19

The vendor shuffle, asked for by Skeleton: which crafts a vendor pays more for than their materials cost, for your characters, your friends and your guildmates.

**Highlights**

- **Shuffle tab:** a new tab in the main window, and among the profession window's bottom tabs, lists the crafts a vendor pays at least a minimum profit for, best first: the materials' cost, what the vendor pays, the profit, and about how much an hour.
- **Vendor shuffle view:** the profession window's View menu shows the same for one profession.
- **Crates and writs (WoW: Forever):** the Shuffle tab's second view plans which Waylaid Supplies and Craftsman's Writs to fill: what each needs, what you and your alts hold, and what the rest costs.

<!-- more -->

**Added on both clients**

- **Shuffle tab:** one row per craft, with who knows it (you first, then your alts, friends and guildmates) and four figures: Cost, Vendor (what a vendor pays for what one craft makes), Profit and Per hour. Profit is what the vendor pays for everything the craft makes, minus the materials' cost, priced as the detail panel prices them; materials you already have count at their price. Per hour is about: the profit over each craft's cast time (at least 1 second) plus 0.5 seconds between casts. A craft with a material that has no price is left out. Filters: Who (everyone, you and your alts, friends, guild), profession, the minimum profit, and "Vendor materials" for crafts whose every material comes from a vendor. Click any column heading to sort by it and again to reverse it (^ or v marks the sorted column; a craft with nobody or no figure stays last), hover a row for each material's price, and click it to open the recipe: your own in your profession, ready to craft (on TBC Anniversary when that profession is open), anyone else's in their saved list. From a profession window, its Shuffle bottom tab keeps your profession open behind the main window, as the other bottom tabs do.
- **Vendor shuffle view:** in the profession window's View menu while prices show: the known recipes that earn at least the minimum from a vendor, most profit first, each with its profit and per hour.
- **Your own saved list:** opening your current character's saved recipes (the Characters tab's View) shows "Open Cooking from your spellbook to craft" where Request Craft used to be, since there's nobody to request from.
- **Item info, folded or off (GitHub #12):** click the recipe panel's "- Item info" heading to fold the box away, "+ Item info" to bring it back; it stays folded until you click it again. Settings has "Show Item info" to turn it off. Folded or off, the Tool lines (rods, hammers, crafting stations) sit under the price line, and the Reagents move up.
- **Vendor shuffle minimum:** in Settings, under Prices, and in the Shuffle tab: any profit, or from 50c up to 1g. 1s by default.
- **Click a material to go to its recipe (GitHub #13, philippeop):** in the Reagents list or the Material Calculator, click a material one of your recipes makes: its recipe is selected, with the crafts you still need in the quantity box (what your bags lack for the recipe you came from, over what one craft makes). The material's tooltip says where the click goes and how many to craft ("Needs 5 crafted"), and in light blue how many counting your bank ("1 with bank", or "none with bank"). "Back" under the Share button returns, with your quantity; its tooltip names the recipe. A material another of your professions makes opens that profession on WoW: Forever; on TBC Anniversary a click can't open a profession, so the tooltip names it ("Made with Smelting: Smelt Copper"). On a friend's or an alt's list the click stays in that list and fills the order quantity. A shift-click still links the item, and a batch you're crafting keeps its count.
- **Can make with your bank (Lucido):** when your bank holds more of a recipe's materials, the recipe list shows a second count in azure, the Reagents list's bank color: "[6] [10]", where 10 counts the bank, or "[4]" alone when only the bank makes any. The detail panel reads "Can make: 6, 10 with bank", with the items each makes as before ("6 (12), 10 (20) with bank"). For your own character, from what PB saw at your last bank visit; a recipe on cooldown shows no bank count. With Colorblind markers on, the bank count reads "[10 bank]", and the Reagents list's light blue "3/5" (enough counting your bank) reads "3/5 bank".
- **Craft bars (Lucido, Kluga):** from a craft's first cast to the end of its batch, a strip across the bottom of the profession window and the main window shows the current cast filling up, named for the recipe, and the whole batch with how many are left and about how long: "Crafting 12 of 47, about 1m 05s left". The time left is the cast time of each craft (at least 1 second) plus 0.5 seconds between casts. Two switches in Settings, under "Show Item info", turn each bar off on its own; both are on. A bar on its own carries the other's text: the batch bar alone reads "Light Leather: 12 of 47, about 1m 05s left", the cast bar alone "Light Leather, 12 of 47". While the strip shows, the recipe list, the craft bar, the detail panel and every main-window tab sit above it and show the rows that still fit, one or two fewer. In combat the strip waits and appears, or goes, when combat ends.

**Added on WoW: Forever**

- **Crates and writs:** in the Shuffle tab, "Crates and writs" lists every Waylaid Supplies crate and Craftsman's Writ: what it asks for, how many of that you and your alts hold (green when you have enough), To buy (what the rest costs, "?" without a price; the crate's own tooltip still shows the whole fill cost), who can craft it (you first, then your alts, friends and guildmates), and Auction: the auction price of a writ or a Waylaid Crate, to weigh filling it against selling it. Filters: Type (crates or writs), profession, "You hold one" and "Ready to fill". Every column heading sorts, as in the Shuffle tab: click again to reverse, and a "?" stays last. A click opens the item's recipe. Reward details (money, experience, reputation) come in a later update.
- **Waylaid Crates (Hircus):** a "Waylaid Crate" (Apprentice Herbs, Expert Ingots and the other 28) takes any one bundle from a list. Its tooltip prices each bundle, and the cheapest is the fill cost; "Crate at auction" shows what the crate itself sells for at auction. In Crates and writs its row shows the bundle you hold enough for, else the one cheapest to fill from what you hold, with how many other bundles it takes ("10 x Fadeleaf (or 3 more)").
- **Unopened crates and writs:** a plain "Waylaid Crate" (before you read its label) and the Sealed writs (Craftsman's, Apprentice's, Journeyman's, Expert's and Artisan's) ask for nothing until used. Crates and writs lists them as "Unopened" with their auction price (under Prof: All), and their tooltip shows that price ("Auction price (ProfessionBuddy):"), to weigh selling one against opening it.
- **Writ and crate prices without Auctionator or TSM (Hircus):** the prices ProfessionBuddy records at the auction house include Craftsman's Writs, Waylaid Crates (opened or not), and the items crates and writs ask for, so the Auction column fills in from PB's own prices. Scan my materials also searches the writs and Waylaid Crates your characters hold and what their crates and writs ask for (every bundle of a Waylaid Crate).

**Changes**

- **Auction and vendor prices named as such:** the detail panel's price line reads "Auction: 2g 5s" or "Vendor: 40s" where it read "Sells:", so a price from the auction house never reads like a vendor's. With both, "Auction: 2g 5s, vendor 40s". A craft that binds when picked up reads "Vendor: 25c (BoP)".
- **The quantity box starts at 1:** picking a recipe, or opening the profession window, sets the Craft quantity (and on a friend's or an alt's list, the order quantity) to 1, as Blizzard's window does. It used to keep the last number you typed. A batch that is running keeps its count, and Back to a profession you left keeps yours.
- **/pb keeps your profession open:** typing /pb or /pb friends with a profession open keeps it open behind the main window, with "Back to Cooking", as the bottom tabs have since 2.1.0. They used to close it.
- **One window size and place:** the main window is 740 x 540, the profession window's size, and the two share one size grip setting and one position: drag or resize either and the other follows, so they swap in the same space when you go Back or click a bottom tab. Both start from the profession window's size and position. The largest size leaves room on screen for the widest side panel either window opens (Order history, Find a Crafter, the Material Calculator), so both windows always get the same size. Its lists show more rows, and names have more room: the Shuffle tab, Crates and writs, Guild and Friends spread their columns over the wider window. Order history and Find a Crafter are as tall as the main window.
- WoW: Forever recipe data is from game build 1.60.1.70959. Twenty-one recipes (Camp Tent, Camp Chair, Anvil, Tanning Rack, Spinning Wheel and 16 more) go grey at the skill you learn them at, where they used to stay yellow and green for 5 more points. Journeyman Campfire, Expert Campfire and Cookie's Feast go grey 5 to 15 points sooner, Coarse Grinding Stone at 90, not 75, and you learn the Tanning Rack at 125, not 140. Five Tailoring bags take one more bolt: Black Silk Pack 6 Bolts of Silk Cloth, Green Silk Pack 5, Green Woolen Bag and Red Woolen Bag 5 Bolts of Woolen Cloth, and Red Mageweave Bag 5 Bolts of Mageweave. Arcane Salvager needs a Runed Golden Rod, not a Runed Truesilver Rod, and Elixir of Holy Power's source reads "Recipe: Elixir of Holy Power". Gathering, disenchant and vendor data are from VMaNGOS db 70e38cd and unchanged.

**Fixes**

- Characters tab: the profession rows ran 15 pixels past the character and faction bars, with their View buttons up against the scroll bar. Every row ends at the same edge, and the scroll bar lines up with the other tabs'.
- The Craft quantity box stopped counting down when you went back to a profession during a batch, reported by Kluga: Craft 5, one done, a bottom tab or /pb, then "Back to Leatherworking", and the box stayed at 4 while the crafts went on. Going back to the profession that's crafting, any way (Back, its icon in the main window, a Shuffle row of your own recipe), keeps the count.
- TBC Anniversary: PB's data had the wrong item for Brilliant Glass (Jewelcrafting) since 1.0.0, so hovering Brilliant Glass didn't show "Craftable by", and PB priced the recipe's sale and profit from a different item. It's item 35945, from the game's own data; the other 1,927 TBC Anniversary recipes match it.

## 2.1.1 - 2026-11-10

Crafts that make more than one item, reported by Hircus: Smelt Bronze makes two bars, and ProfessionBuddy didn't say so anywhere. Also the crafting station a recipe needs, asked for by Sushicats.

**Highlights**

- **How many a craft makes:** the detail panel shows it on the item's icon, as Blizzard's window does, and after the category ("Makes 2"). "Can make" counts the items too: "Can make: 54 (108)".
- **TBC Anniversary prices and the Material Calculator:** 97 recipes that make more than one were counted as making one, so their sale and profit were too low and the Material Calculator planned too many crafts of them.
- **Crafting stations:** a recipe that needs a Tanning Rack, an Anvil, a Loom or another station says so with its tools.

<!-- more -->

**Changes**

- **Items per craft from the game's own data, on both clients:** 103 recipes on WoW: Forever and 98 on TBC Anniversary make more than one, from 2 Bronze Bars to 200 Crafted Solid Shot.
- **A random amount:** seven explosives make a random number (Coarse Dynamite 1-3, Heavy Dynamite 1-5). The detail panel shows the range, and prices use the middle of it: "Makes 1-3 (priced as 2)".
- **The price line wraps in whole pieces:** when cost, sale and profit don't fit on one line, the profit (or the sale) moves down whole, so an amount never splits across two lines.
- **Crafting stations, asked for by Sushicats:** a recipe that needs a station (a Tanning Rack, an Anvil, a Loom) shows it with its tools: "Tool: Tanning Rack". On WoW: Forever, on the known recipes of your open profession, it's green at one and red "(not nearby)" when you're not, from the game's own check, and the detail panel follows you as you walk. Elsewhere it's white, and always on TBC Anniversary, whose game says you're at a station from any distance. From the game's data, on both clients: 1,039 recipes on WoW: Forever and 639 on TBC Anniversary.
- **The price of one item:** the price line's tooltip says what one item sells for when a craft makes more than one: "One item: 2g 99s 93c at auction, 5c from a vendor".
- **The login line shows with ElvUI:** "ProfessionBuddy v2.1.1 loaded" prints at login. It used to print while the addon loaded, and ElvUI's chat setup dropped it.
- WoW: Forever recipe data is from game build 1.60.1.70888. The recipes are unchanged; Berdun's Trusty Rifle gains disenchant estimates.

**Fixes**

- TBC Anniversary: PB's recipe data had the count per craft for Smelt Bronze alone. Elemental Blasting Powder (4), Fel Iron Shells (200), Goldthorn Tea (4) and 94 more read 1, so their sale and profit were for one item, and the Material Calculator asked for several times the crafts and materials when one of them (Elemental Blasting Powder, Silver Contact, Gold Power Core) was a step in a bigger craft.
- TBC Anniversary: Handful of Copper Bolts and Handful of Fel Iron Bolts make 1, not 2 and 3.
- Your open profession's icon did nothing after you looked at a greyed-out profession or a character's stored recipes (WoW: Forever), or took a second click (TBC Anniversary). Those lists close your open profession now, so its icon opens it with one click.

## 2.1.0 - 2026-11-09

Prices, built from players' requests: what a craft costs, what it sells for, and the profit, from Auctionator, TSM, the auction prices ProfessionBuddy records, and vendor prices. Also: your professions in the main window, a Back button to the profession you were in, window positions and filters that stay after a reload, and guildmates' recipes that are there when you click them.

Thanks to Riddles in the Dark, whose requests shaped this update.

**Highlights**

- **Craft cost and profit:** under "Can make", the detail panel shows what one craft costs, what it sells for, and the profit. Hover the line to see each material's price and where it came from.
- **Material Calculator prices:** Price and Cost columns, and what the materials you still need cost to buy.
- **Profit in the recipe list:** an optional Profit column, a Profit sort, and "Hide crafts at a loss".
- **Your professions in the main window:** the profession icons along its top, and "Back to Leatherworking" after a bottom tab took you away from a profession.

<!-- more -->

**Added on both clients**

- **Prices:** ProfessionBuddy reads Auctionator's and TSM's prices when they're installed, then the auction prices it records itself, then vendor prices. You can switch Auctionator and TSM off in Settings, under Prices. A material a vendor sells is never priced above the vendor's price. A material one of your characters crafts costs whichever is cheaper, buying it or crafting it, and the tooltip shows both prices, the cheaper one bright and the other tan. A price older than 7 days shows gray. A material with no price shows "?", and the cost reads like "Cost: 1g 20s+ (1 material has no price)".
- **Profit:** the auction price minus the 5% auction house cut, minus the cost. Without an auction price, PB uses the vendor's price. The detail panel shows both sale prices ("Sells: 2g 5s, vendor 40s"). With "Only show the better sale price" selected in Settings, it shows the higher of the auction price after the cut and the vendor's price, and profit uses that one. Clear "Show vendor sale price" to leave the vendor's price out everywhere. Enchants show only the cost.
- **Auction prices ProfessionBuddy records:** while you browse the auction house, PB keeps the lowest price it sees for every material and crafted item of its recipes, for your realm and faction. Prices seen at a neutral auction house (Booty Bay, Gadgetzan, Everlook) aren't recorded, and recorded prices older than 30 days are dropped.
- **Scan my materials and Full scan:** on a ProfessionBuddy tab after the auction house's own tabs (it reads "PB" when the tabs don't all fit). "Scan my materials" searches every material and crafted item of the recipes your characters know, one at a time, and you can stop it. "Full scan" reads the whole auction house at once, after a warning: the game can freeze for a few seconds, and it allows one about every 15 minutes. The tab shows only while neither Auctionator nor TSM is installed and switched on in Settings, under Prices; recording while you browse works either way.
- **Recipe list:** "Profit in the recipe list" adds each recipe's profit to its row and a Profit choice to the Sort menu. "Hide crafts at a loss" hides recipes that lose money.
- **Crafts that bind when picked up:** they can't be sold at auction, so their profit uses the vendor's price alone ("Sells: 25c (vendor, BoP)"). In the recipe list they show a gray "BoP" instead of a profit and sort last by Profit. "Hide crafts at a loss" hides the ones that lose money.
- **Materials that bind when picked up:** they never take an auction price. One you craft keeps its craft cost, and one a vendor sells keeps the vendor's price. Otherwise it shows "? (BoP)", the cost line reads "(1 material binds when picked up)" instead of "has no price", and the Material Calculator shows BoP in its price columns.
- **Vendor prices:** built in for every material a vendor sells, from the cmangos (TBC Anniversary) and VMaNGOS (WoW: Forever) vendor lists, counting only vendors placed in the world, and the game's own item prices. When you open a vendor, PB records what it charges you for materials, and that price replaces the built-in one.
- **Material Calculator:** with prices on, the window is wider, with a Price and a Cost column, and "To buy" and "All materials" totals under the summary.
- **Settings, Prices section:** Show prices, Auctionator prices, TSM prices with the TSM price source (DBMarket by default), when prices turn gray, how crafted materials show, the two sale price boxes, the two recipe list boxes, and Clear recorded prices.
- **Profession icons in the main window:** the icons the profession window has, along the top of the main window on every tab. A click opens that profession; one you don't know opens its read-only list. On TBC Anniversary the icons cast the profession, so the main window can't open or close during combat there: it waits until combat ends, with a chat line.
- **Back to your profession:** the profession window's bottom tabs (Characters, Friends, Guild, Orders) keep your profession open behind the main window, and "Back to Leatherworking" brings it back as you left it: selection, filters, scroll, and the Material Calculator. The profession's own icon in the main window does the same. Closing the main window closes that profession too.
- **Keep after a reload or logout:** a box under "Remember window state between opens", on by default. The profession window's filters, sort, search, and selection, and where the profession window and the main window sit, stay for each character after a /reload or logout. A window that would land off a smaller screen moves back onto it. With the box cleared, both windows open in the middle of the screen after a /reload.
- **Guildmates' recipes open by themselves:** clicking a guildmate's profession you have no recipes for asks for them and opens the profession when they arrive. Its tooltip says "Requesting... opens when it arrives" while you wait, and "Recipes from 2h ago" once you have them. If nobody answers in 35 seconds, chat says so.
- **Keep guildmates' recipes up to date:** a box under Friend data, on by default. After you log in, and when guildmates come online, PB asks online guildmates who run it for their recipes, one every 3 seconds, starting with the guildmates PB has no recipes for, so clicking their profession opens it at once. PB skips anyone whose recipes it got in the last 12 hours.

**Added on WoW: Forever**

- **Waylaid Supplies and Craftsman's Writs:** their tooltips show the fill cost: what the requested items cost ("Fill cost: 6s", "20 x Copper Bar"), priced the same way as a craft's materials. A writ also shows what the writ itself sells for at auction. Reward details (money, experience, reputation) come in a later update.

**Changes**

- WoW: Forever recipe data is from game build 1.60.1.70862.

**Fixes**

- With TradeSkillMaster's Crafting window open, clicking a recipe, a material, or a Material Calculator row went to TSM and PB didn't select the recipe. A plain click stays with PB; Shift, Ctrl, and Alt clicks still go to the game and to other addons (chat links, the dressing room).
- "Remember window state between opens" lost the View, Skill-up, and Source choices when you closed the profession window with its X button or Escape: only closing it with the profession's own button saved them.
- WoW: Forever: pressing K in combat after opening a profession gave an error and opened nothing. K works in combat. Blizzard's profession book reopens the profession you last had open, in Blizzard's window, and ProfessionBuddy's window takes over when combat ends. The same goes for any profession you open in combat.
- In combat, the game doesn't let an addon open, close, or move the profession window. The bottom tabs (Characters, Friends, Guild, Orders), /pb and its commands, Settings, and opening a friend's or guildmate's recipes gave an error there, or left both windows on screen. They wait for combat to end, with one chat line such as "Characters opens when combat ends.", and dragging the window waits too.
- With a profession window open in combat, a bag change or the game's recipe update redrew the craft bar and gave an error each time. The Enchant button sat on the craft bar, which made the game protect the bar too. The button is placed on the window instead, and it stops taking clicks as combat starts, until combat ends.

## 2.0.2 - 2026-11-07

A follow-up to the WoW: Forever launch, built from players' requests. It adds disenchant results, skill-up ranges at the trainer, a resize grip, a guild right-click menu, and Battle.net friends and a profession link on Forever. It also fixes the surprise reload.

Thanks to the guild members whose requests and reports shaped this update.

**Highlights**

- **Disenchants into:** item tooltips list what an item disenchants into, with each material's count and chance, on every character.
- **Skill-up ranges at the trainer:** each recipe you haven't learned shows the skill levels where it turns yellow, green, and gray.
- **Window size:** drag the grip in a window's bottom-right corner to scale it from 75% to 150%.
- **Battle.net friends on WoW: Forever:** the Battle.net button adds picked friends' Forever characters as contacts, as on TBC Anniversary.
- **Profession link (WoW: Forever):** the chat bubble button beside the skill bar posts your profession's link, as in Blizzard's own window. Guildmates, group members, and ProfessionBuddy friends who run ProfessionBuddy can open it.
- **Guild right-click:** right-click a guildmate on the Guild tab to whisper them or invite them to your group.

<!-- more -->

**Added on both clients**

- **Disenchants into:** a tooltip section on every item you can disenchant, below Held by: each material, its count, and its chance, from the cmangos (TBC Anniversary) and VMaNGOS (WoW: Forever) databases, the same sources as the gathering data. On TBC Anniversary it also reads "Requires Enchanting N", red when none of your characters has that skill. WoW: Forever needs no Enchanting skill to disenchant, so there is no skill line. On WoW: Forever, gear that the 1.12 database has no disenchant results for, such as items added in Forever, gets an estimate. Forever's own disenchant groups place it by quality, item level, and type, and the section says "estimate". To turn the section off, clear the "Show disenchant results" checkbox in Settings, under the Held by slider.
- **Skill-up ranges at the trainer:** at a profession trainer, each recipe you haven't learned shows the skill levels where it turns orange, yellow, green, and gray. The numbers sit inside the "Requires" line's parentheses, after the learn level the trainer already shows: "Requires: Leatherworking (50 80 95 110)". On WoW: Forever every row shows them; TBC Anniversary's trainer shows "Requires" only for the selected recipe, so they go there. A line too long for one line keeps the trainer's own text. On both clients, the recipe's tooltip lists each color with its skill level. PB marks the color the recipe would have at your current skill. To turn it off, clear the "Show skill-up ranges at trainers" checkbox in Settings, under "Show disenchant results".
- **Window size:** a grip in the bottom-right corner of the main window and the profession window. Drag it to scale the window from 75% to 150%; the window's top-left corner stays put, and the Material Calculator scales with the profession window. Order History, Find a Crafter, dropdown lists, and menus take the size of the window they open from. A window never grows bigger than the screen, and it leaves room beside it for the Material Calculator, Order History, and Find a Crafter. When one of them opens with no room on its right, the window moves left. Dragging the window stops at the screen edge with the open panel beside it. Starting a drag closes an open dropdown list. Right-click the grip to go back to 100%. Each window keeps its size, and the grip does nothing in combat.
- **Guild right-click menu:** right-click a guildmate's row on the Guild tab for Whisper and Invite to group. Both are unavailable for an offline guildmate and for yourself, and Invite is unavailable for someone already in your group.
- **Open ProfessionBuddy beside Blizzard's window:** a checkbox under "Replace default profession window", for when Replace is off. When it's selected, a profession opens both windows, as before. When it's clear, only Blizzard's window opens, and PB still records your recipes. Players who had Replace off keep both windows.

**WoW: Forever**

- The Battle.net button works on WoW: Forever. A picked Battle.net friend's Forever character becomes a contact when they log in, as on TBC Anniversary.
- A profession link button sits right of the skill bar on your own professions: Blizzard's chat bubble, with its tooltip and its "Post in chat" menu for Guild, Party, Raid, and your channels. Clicking it with the chat box open types the link. The skill bar is always shorter by the button's width, so it never changes size.
- WoW: Forever doesn't open other players' profession links, so ProfessionBuddy opens them. Click a profession link from a guildmate, a group member, or a ProfessionBuddy friend, and their recipes open in ProfessionBuddy's window. If ProfessionBuddy doesn't have their recipes yet, it asks them first and opens the window when the recipes arrive. Both players need ProfessionBuddy.

**Changes**

- Shift-clicking a recipe row types the same link Share gives. When the link is still loading, PB says so, as Share does, instead of selecting the recipe.
- In-game text: Gray and Canceled replace Grey and Cancelled. Headings and buttons use sentence case ("Order history", "Item info", "Craft all"), and feature names keep theirs (Material Calculator, Find a Crafter, Guild Board, Request Craft). The difficulty lines read "Orange: will level up". Request Craft says "Requester provides mats", like the Orders tab, and "Split or discuss" replaces "Split / discuss". The skill-up filter and sort read "Skill-up" and "Skill-ups". The Share menu's title reads "Post in chat". The login line reads "ProfessionBuddy v2.0.2 loaded. Type /pb or /profbuddy."

**Fixes**

- Clearing the "Replace default profession window" checkbox reloaded the game at once, without asking. It asks Reload or Later instead, so you can change other settings first.
- The Guild tab's header had a double space ("Guild  (64 members").

**Compatibility**

The addon message version stays 12. 2.0.2 syncs, exchanges orders, and shares the guild board with 2.0.0 and 2.0.1 on both clients.

## 2.0.1 - 2026-11-04

The WoW: Forever launch update adds a Classic look for PB's windows, item counts on tooltips, colorblind markers, and launch build recipe data.

Thanks to Zorden, whose review of PB's windows shaped the Classic look and the quantity buttons, and who reported the Item Info box under ElvUI.

**Highlights**

- **Window style:** a Settings list picks Classic (Blizzard's TBC look) or Modern (PB's look so far, and still the default). A change of style applies after a reload, and PB offers one.
- **Held by:** item tooltips show how many of the item you, your alts, and your friends hold, with bags and bank apart.
- **Colorblind markers:** recipe difficulty, learn levels, and gathering tooltips gain text markers beside their colors. Auto follows the game's own Colorblind Mode.
- **Quantity buttons:** the craft bar and Request Craft gain minus and plus buttons beside the quantity box.
- **WoW: Forever launch data:** recipe data comes from build 1.60.1.70790.

<!-- more -->

**Added on both clients**

- **Window style:** under Colorblind markers in Settings, pick Classic, Modern, or Match the game.
  - Classic draws Blizzard's TBC art: dialog borders and backgrounds, the character sheet skill bar, Blizzard's bottom tabs, plus and minus buttons on headers, a down arrow on lists, and Blizzard's scroll bar knob and arrows on the recipe list. The selected recipe's bar takes its difficulty color, and reagents sit in item slot frames.
  - On TBC Anniversary, Classic also shows the profession's icon, large and faint, in the detail pane.
  - Match the game picks Classic on TBC Anniversary. On WoW: Forever, PB shows the option grey, and its tooltip reads "Coming to WoW: Forever in a later update."
- **Held by:** bag and auction house tooltips list who holds the item. You come first, marked (you), then your alts, then friends under "Friends:", most held first within each. A line reads "Maruwarr 68 (Bags 5, Bank 63)", and a side that holds none drops out. Friends appear only if they share their bags, and guildmates never share bags. A Held by slider caps the list at 1 to 20 or All, 8 by default. The section follows the Show in tooltips checkboxes under Alt Information and Friend Data.
- **Colorblind markers:** a Settings list. Set to On, it adds Blizzard's colorblind prefix to recipe names in the profession window and the Characters tab: [+++] for orange, [++] for yellow, [+] for green, and none for grey. A learn level above your skill reads [35 low]. A gathering line ends with its marker, or with (too low) when your skill is below the requirement. Auto, the default, follows the game's Colorblind Mode under Settings, Accessibility.
- **Quantity buttons:** minus and plus buttons beside the quantity box on the craft bar and on Request Craft step between 1 and 999.
- The AddOns list shows a campfire icon for ProfessionBuddy: Basic Campfire on TBC Anniversary, and Welcoming Campfire on WoW: Forever.

**WoW: Forever**

- Recipe data comes from launch build 1.60.1.70790. Enchanting gains Enchant Boots - Speed, and Leatherworking lists Gray Leather Boots as its own recipe. 38 Alchemy, Blacksmithing, Enchanting, and Leatherworking recipes take their learn level from their recipe, plans, formula, or pattern, and Prefect's Waistguard comes from its Plans, not a trainer. 14 First Aid, Fishing, Herbalism, Mining, and Skinning camp crafts gain skill ranges. The Leatherworking "Shoulder" recipes read "Shoulders", Draught of Predatory Senses reads Potion of Predatory Senses, and four recipes move to the right category. Three Engineering recipes list both of their tools.
- WowUp lists ProfessionBuddy on WoW: Forever, instead of "this game client is not supported yet".
- The grey Battle.net auto-add button's tooltip reads "Coming soon to WoW: Forever."
- Comprehension is gone. On WoW: Forever it is a spellbook skill with no profession window, so PB no longer shows a Comprehension tab, and it drops what 2.0.0 saved for mages.

**Changes**

- The Material Calculator's rows and the detail panel's reagents use the one Held by section. Their own holder list and the In bags and In bank lines are gone.
- The detail panel's Held by list reads like the Held by tooltip: you first, marked (you), then your alts, then friends under "Friends:", most held first, with counts such as "68 (Bags 5, Bank 63)". Viewing someone else's profession no longer lists you as an alt.
- Find a Crafter's "Recipe or item name" hint sits inside the search box.
- In-game text: the main window title reads ProfessionBuddy, and labels that disagreed match. The profession bar reads "Leatherworking 75/150", "Name: Enchanting 113/150" for someone else's, and "Alchemy: Not learned".

**Fixes**

- With ElvUI or another tooltip skin, the detail panel's Item Info box lost its border and background. It keeps the game's tooltip look in both styles, with or without a skin.
- Find a Crafter's hint ran under the Sync guild recipes button, from 1.1.0 on.
- The AddOns list showed a red question mark for ProfessionBuddy.
- The Characters tab said "1 recipes".

**Compatibility**

The addon message version stays 12. 2.0.1 syncs, exchanges orders, and shares the guild board with 2.0.0 on both clients. Friends on 2.0.0 who share their bags show in Held by.

## 2.0.0 - 2026-10-16

ProfessionBuddy runs on WoW: Forever as well as TBC Classic Anniversary, from one download. Major thanks to my friends Blargle and Shrekcheeks, who assisted greatly in testing every build of ProfessionBuddy with me in game on both clients.

**Highlights**

- **WoW: Forever support:** the profession window, crafting, the Material Calculator, alts, friends, crafting orders and the guild board all work on Forever.
- **Show everything or Learn as you go (Forever):** list every recipe in the game, or only the recipes you, your alts or your friends have seen at a trainer, at a vendor or as a recipe item. PB asks the first time a profession opens, and Settings changes it later.
- **Trainers and vendors, shared (Forever):** PB records the trainers and vendors you visit, with learn levels and prices, and shares them with your friends.
- **Gathering tooltips (Forever):** ore veins, herbs and skinnable mobs show the skill they need and what they drop, learned as you and your friends gather.
- **On both clients:** search by material, a Learnable now view, a Share button for recipe links, a minimap button, guild board alerts, every recipe tool in the detail panel, and Battle.net friends as contacts (TBC Anniversary).

<!-- more -->

**WoW: Forever**

- PB's own profession window replaces Blizzard's: your learned recipes with reagents, counts, and the game's difficulty colors and categories. K still opens the profession book.
- Crafting from PB's window: Craft, Craft All and the quantity box, which counts down as each craft finishes.
- Recipe data for every profession comes from the game's own files (build 1.60.1.70338), with learn levels from trainers. A recipe you know shows "Learned at".
- Trainers and vendors: opening a trainer records every recipe it teaches and its learn level. Opening a vendor records the recipe items it sells, with price and stock, and a recipe item in your bags counts too. The Source line names them, those in your current zone first. Friends, group members and guildmates share what they recorded, and the tooltip marks theirs "(from <name>)".
- Show everything or Learn as you go, with "Keep alts separate" for Learn as you go.
- Item tooltips show "Used in" and "Craftable by".
- Ore veins, herbs, skinnable mobs and their corpses show "Requires <profession> (N)" and your skill. Their loot list starts from Classic data and switches to what you and your friends gathered once you have gathered a node or mob 10 times together. "Unlearned too" shows loot for professions you do not have.
- Enchanting rods, recipe tools and the <Random additional stats> line.
- Comprehension for mages: a tab with Study and the Comprehend Scroll abilities. PB never shares it.
- Forever's "First Surname" names and connected realms work for contacts, orders and the guild board. PB moves saved names once at load, and `/pb realmkeys restore` puts them back.
- The reagent bag and the bank tabs count in PB's bag and bank copies.
- The minimap's addon compartment lists PB.
- PB greys out the Battle.net button ("Coming soon"): the Forever beta gives addons no Battle.net friend list.

**Added on both clients**

- **Search by material:** the Search box also matches material names, so "Copper Bar" lists every recipe that uses one.
- **Learnable now:** a View that lists the recipes you can learn at your current skill and level. The Source filter still applies, so Trainer plus Learnable now shows what to buy at the trainer.
- **Share:** a button beside the recipe name opens Guild, Party, Raid or Say with the recipe's link typed, and you press Enter.
- **Minimap button and launcher:** a minimap button and a data broker launcher. Left click opens PB, right click opens Settings. "Show minimap button" in Settings turns the button off.
- **Guild board alerts:** a chat line when a guildmate posts something you can make. Settings, Crafting Order Notifications, picks which posts alert.
- **Every recipe tool:** hammers, spanners, the Philosopher's Stone, a Jeweler's Kit and the rest show in the detail panel and recipe tooltips, green when a character has one and red "(missing)" when not.
- **Battle.net friends (TBC Anniversary):** pick Battle.net friends, and their characters in this game become contacts as they log in. "Also trust them" covers every contact added this way.
- **Show opposite faction friends:** its own setting under Friend Data, off by default. "Show opposite faction alts" covers alts only.
- Skill Up and Source are two filters. A selected recipe stays selected across views and filters.
- PB colors a recipe you do not know by its difficulty on learning ("Difficulty when learned").
- The Friends tab shows up to seven professions per contact, and Settings scrolls.
- `/pb bug` includes the last gathering tooltip PB drew, and the report scrolls.

**Changes**

- A guild board post reaches a guildmate who logs in or joins the guild after the post went up.
- A profession you learn reaches your guildmates' Guild tab without a reload. PB removes a profession you unlearn from your record and from your friends' and guildmates' copies, and chat says "Removed <profession>: no longer learned."
- Auto-sync sends updates only to contacts heard from this session, and PB hides the server's "No player named" lines for its own whispers. A whisper you typed still shows its line.
- PB's copy of the bank refreshes when you move an item into or out of a bank bag.
- The Battle.net window notes that an added contact's data can take a minute or two to arrive.

**Fixes**

- Every receiver dropped a guild board post from a character with an accented name.
- A second quick cancel reported an online friend as offline.
- The TBC Anniversary trainer scan read the wrong value as the learn level, so trainer corrections never stuck.
- A friend typed as Name-Realm with the realm in another case became a contact that never synced. PB also ignores spaces around the hyphen.
- `/pb sync` within 30 seconds of a sync said the friend did not respond. It says when to try again.
- The Guild Board drew one row below the window.
- A friend's recipe or a recipe you do not know showed no tool line.

**Compatibility**

The addon message version goes from 7 to 12. On TBC Anniversary, 2.0.0 syncs, exchanges orders and shares the guild board with 1.1.x. A 1.1.x client still drops board posts from accented names and keeps professions a friend unlearned; updating fixes both. On WoW: Forever, every player needs 2.0.0.

## 1.1.5 - 2026-09-24

Rogues get full Poisons support.

**New**

- **Poisons tab for rogues:** all 25 poisons, grouped by family (Instant, Deadly, Wound, Crippling, Mind-numbing, and Anesthetic). Missing and From Trainer now count the poisons you have not learned yet, and each one shows the character level a rogue trainer needs to teach it.
- Poisons stays with the rogue who has it. ProfessionBuddy does not show it for your other characters, your friends, or your guild, and does not send it to them.

**Fixes**

- On non-English clients, ProfessionBuddy saved Poisons under its translated name. It now saves it as Poisons and removes the translated entry the next time the rogue opens Poisons.

No protocol change: 1.1.5 is fully compatible with 1.1.0 through 1.1.4 clients (COMM_REV unchanged).

## 1.1.4 - 2026-09-24

Hunters get their Beast Training window back.

**Fixes**

- On a hunter, opening Beast Training showed ProfessionBuddy's window, labelled as Enchanting and listing pet abilities, instead of Blizzard's Beast Training window. ProfessionBuddy now leaves Beast Training to Blizzard's window and only takes over Enchanting.

No protocol change: 1.1.4 is fully compatible with 1.1.0, 1.1.1, 1.1.2, and 1.1.3 clients (COMM_REV unchanged).

## 1.1.3 - 2026-09-23

Switching between Enchanting and your other profession now works properly.

**Fixes**

- With Enchanting and a second crafting profession (Tailoring, for example), switching between the two misbehaved. The other profession could replace the Enchanting window whenever your bags changed, switching back could close ProfessionBuddy instead of opening the profession, and closing ProfessionBuddy could leave a profession's action bar icon lit. Opening one now closes the other, so only one is ever open at a time.

**Under the hood**

- The code that reads profession windows was reorganised. Nothing you see changes.

No protocol change: 1.1.3 is fully compatible with 1.1.0, 1.1.1, and 1.1.2 clients (COMM_REV unchanged).

## 1.1.2 - 2026-09-21

Skinning loot on mob tooltips, a mail recipient picker, and two filters that stop showing you things you cannot use.

**New**

- **Skinning loot on the hover tooltip:** hovering a skinnable mob now shows a "Skins into:" list of every item it yields, with the drop chance for each, quality-colored and with stack ranges. A Nagrand clefthoof reads Knothide Leather Scraps 65%, Knothide Leather 25%, Thick Clefthoof Leather 10%. Quest-only drops are listed but greyed and deliberately carry no percentage, because the underlying value is the chance while you are on the quest rather than the rate you would actually see. Built from the same cmangos data the gather feature already uses, and shown only if you have Skinning. Toggle it with "Skinning loot" in the options.
- **Mail recipient picker:** a "PB" button beside the mail To field opens your saved contacts, favorites first, and fills the recipient in one click.
- **Order source: board vs direct.** Orders claimed from the guild board now carry a "board" tag next to the existing Friend and Guild badge, so you can tell a board claim from an order somebody sent you directly.

**Fixes**

- The reagent tooltip listed recipes only the opposite faction can obtain. On a Horde character, Tender Crocolisk Meat offered Crocolisk Gumbo, which is Alliance-only. The recipe browser had always hidden these; the tooltip never did. Both now follow one rule, and a new "Hide opposite-faction recipes" option turns it off if you want to see the other side's recipes.
- The mail button sat at the wrong height under ElvUI.
- The login profession scan no longer errors on clients that have no skill-line API.

No protocol change: 1.1.2 is fully compatible with 1.1.0 and 1.1.1 clients (COMM_REV unchanged).

## 1.1.1 - 2026-09-19

Favorites, a friend-vs-guild badge on orders, and a sync-reliability fix.

**New**

- **Favorite contacts:** pin your go-to friends and guildmates with the star on each row. Favorites sort to the top of the Friends and Guild lists, and the Guild tab gets a favorites-only filter. Account-wide and local to you.
- **Favorite order items:** a star on the Guild Board post box pins the item you typed and lets you quick-fill the field from your pinned items, so re-posting your usual orders is one click. Account-wide and local to you.
- **Order source badge:** every order on the Orders tab is labeled by its counterparty, Friend (a saved contact) or Guild (a guildmate), so a mixed list reads at a glance.

**Fixes**

- A sync or order that arrived before trust was established (for example, before your guild roster finished loading) was dropped with no retry, so a guildmate's data could quietly fail to appear. It is now held briefly and replayed the moment trust resolves.

No protocol change: 1.1.1 is fully compatible with 1.1.0 clients (COMM_REV unchanged).

## 1.1.0 - 2026-09-16

The guild update: crafting orders now reach your whole guild, plus a lighter inventory sync and a broad reliability pass.

**New**

- **Guild order board:** post a crafting request to your guild, browse and claim what others post, and finish a claimed request through a request-and-grant handoff. Works directed (whisper) or across the shared board.
- **Find a Crafter:** search by recipe or item and send a directed order to a guildmate who can make it.
- **Board filters:** narrow the guild board by item or profession, case-insensitive.
- **Guild tab:** see guildmates' shared professions with search and a profession filter, real enchant icons for remote characters, and a `/pb guild` command. Guild discovery runs on login and reload.
- **Incremental inventory sync:** inventory changes now send only what changed instead of your whole character, with an automatic full resync after a reload or a dropped update so counts never drift.

**Wire (comm)**

- COMM_REV 7: adds incremental (delta) inventory messages alongside the existing full SYNC_DATA, so older clients keep full syncs and stay compatible. Adds the guild order board messages (open, claim, closed) and Find a Crafter directed orders. Deltas carry an epoch and sequence, so a reload or a gap forces a clean full resync instead of applying onto a stale baseline.

**Fixes**

- Fixed a Lua error at specialization and profession trainers (Armorsmith, Weaponsmith, Mining rank-ups) and at large multi-category trainers.
- Fixed Enchanting single-craft behavior (Enchanting has no batch chaining in TBC).
- Fixed the "Held by" section drawing half width on four-reagent recipes.
- Find a Crafter now respects the cross-faction alts setting and fits the panel.
- Reliability pass on data sharing: message ordering and per-sender rate limits, payload size caps, order ids bound to the requester, timestamp and token validation, and a floor on repeated refusal replies.

## 1.0.3 - 2026-08-26

**New**

- **Crafting order history and expiry:** the Order History window keeps your last 50 finished orders and adds a sort toggle for newest or oldest first. A pending order left untouched for 14 days moves to an "Expired" state so the list stays current.
- **Decline with a reason:** turn down a crafting order with an optional note, and the requester sees why.
- **Order delivery status:** each update you send shows whether it reached the other player or is waiting to send because they are offline.
- **Friend cooldowns:** a friend's on-cooldown recipes show the time remaining, the same as your own characters.
- **Enchanting icons for friends:** a friend's enchanting recipes show their spell icon instead of a blank square.
- The *<Random enchantment>* line also appears on chat links, bag items, and Auction House tooltips, not only in the recipe window.

**Fixed**

- Viewing a friend's professions no longer throws an error when their synced data has no recipe list.

**Security**

- Only trusted contacts and current group members can request your profession and inventory data, and ProfessionBuddy validates incoming data before storing it.

## 1.0.2 - 2026-08-20

**New**

- **Gathering skill on tooltips:** hovering an ore vein, herb, or a skinnable, mineable, or herbable creature shows the required gathering skill, colored on the skill-up scale (orange, yellow, green, and grey) against your skill level. Toggle it under Settings, Item Tooltips, Gather skill on tooltips (on by default), with an option to show it for gathering professions you haven't learned.
- **Shift-click materials:** shift-click a material in a recipe's details panel or the Material Calculator to link it in chat, or drop it into the Auction House search box, the same way the recipe list on the left works.

**Fixed**

- Crafted items that roll a random enchantment, such as Aquamarine Signet, show the <Random enchantment> line in the recipe window. Before, only their fixed stats appeared.

## 1.0.1 - 2026-08-05

**New**

- **Skill-up filter, No Grey:** the Skill Up dropdown gains a No Grey option that shows only recipes with a skill-up left (orange, yellow, or green) and hides grey ones.
- **Skill-up range in "Used in" tooltips:** hovering a reagent shows each recipe's full skill-up range, colored by difficulty (orange, yellow, green, and grey), so you can tell how far a material's recipes carry your skill. Toggle it under Settings, Item Tooltips, Show skill-up range (on by default).
- **`/pb bug` report helper:** opens a pre-filled, copyable report (addon version, client build, your professions, and fill-in sections for what happened, steps to reproduce, and Lua errors) to paste into a GitHub issue.

**Fixed**

- The main window (Characters, Friends, and Orders) layers above other addons' frames, so stray bars such as a durability Main-Hand bar don't overlap its bottom edge.
- The Skill Up filter doesn't hide every row after you switch tabs while a filter from the other tab is active.

## 1.0.0 - 2026-07-30

First release on CurseForge.
