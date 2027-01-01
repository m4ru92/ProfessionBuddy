----------------------------------------------------------------------
-- ProfessionBuddy  --  Data/Forever/Ranks.lua
-- WoW: Forever's profession ranks, for the skill bar's "Next rank"
-- tooltip (Knowledge.lua).
--
-- ProfRankSpells[profession] = the spell ID of each rank, Apprentice to
-- Artisan: the ID a trainer's rank row carries. From Forever's own
-- SpellEffect (build 1.60.1.71619): effect 118 names the skill line and
-- the rank, 1 to 4.
--
-- RankTrainers[npcID] = a trainer m4ru opened in Thunder Bluff on
-- 2026-09-24/25 or in Undercity on 2026-12-29, with each rank it listed and
-- the skill the row asked for (0 = none). Trainers seen in game are saved
-- in ProfBuddyDB.trainerRanks and come first.
----------------------------------------------------------------------
ProfBuddy = ProfBuddy or {}
ProfBuddy.ProfRankSpells = {
    ["Alchemy"] = { 2259, 3101, 3464, 11611 },
    ["Blacksmithing"] = { 2018, 3100, 3538, 9785 },
    ["Cooking"] = { 2550, 3102, 3413, 18260 },
    ["Enchanting"] = { 7411, 7412, 7413, 13920 },
    ["Engineering"] = { 4036, 4037, 4038, 12656 },
    ["First Aid"] = { 3273, 3274, 7924, 10846 },
    ["Fishing"] = { 7620, 7731, 7732, 18248 },
    ["Herbalism"] = { 2366, 2368, 3570, 11993 },
    ["Leatherworking"] = { 2108, 3104, 3811, 10662 },
    ["Mining"] = { 2575, 2576, 3564, 10248 },
    ["Skinning"] = { 8613, 8617, 8618, 10768 },
    ["Tailoring"] = { 3908, 3909, 3910, 12180 },
}
ProfBuddy.RankTrainers = {
    [2798] = { name = "Pand Stonebinder", zone = "Thunder Bluff", subZone = "Spirit Rise", faction = "Horde",
        ranks = { [3273] = 0, [3274] = 50 } },
    [3001] = { name = "Brek Stonehoof", zone = "Thunder Bluff", faction = "Horde",
        ranks = { [2575] = 0, [2576] = 50, [3564] = 125, [10248] = 200 } },
    [3008] = { name = "Mak", zone = "Thunder Bluff", faction = "Horde",
        ranks = { [2108] = 0 } },
    [3013] = { name = "Komin Winterhoof", zone = "Thunder Bluff", faction = "Horde",
        ranks = { [2366] = 0, [2368] = 50, [3570] = 125, [11993] = 200 } },
    [3026] = { name = "Aska Mistrunner", zone = "Thunder Bluff", faction = "Horde",
        ranks = { [2550] = 0, [3102] = 50 } },
    [3028] = { name = "Kah Mistrunner", zone = "Thunder Bluff", faction = "Horde",
        ranks = { [7620] = 0, [7731] = 50 } },
    [4588] = { name = "Arthur Moore", zone = "Undercity", subZone = "Rogues' Quarter", faction = "Horde",
        ranks = { [2108] = 0, [3104] = 50 } },
    [4609] = { name = "Doctor Marsh", zone = "Undercity", subZone = "The Apothecarium", faction = "Horde",
        ranks = { [2259] = 0, [3101] = 50 } },
    [4614] = { name = "Martha Alliestar", zone = "Undercity", subZone = "The Apothecarium", faction = "Horde",
        ranks = { [2366] = 0, [2368] = 50, [3570] = 125, [11993] = 200 } },
    [7087] = { name = "Killian Hagey", zone = "Undercity", subZone = "Rogues' Quarter", faction = "Horde",
        ranks = { [8613] = 0, [8617] = 50, [8618] = 125, [10768] = 200 } },
    [7089] = { name = "Mooranta", zone = "Thunder Bluff", faction = "Horde",
        ranks = { [8613] = 0, [8617] = 50, [8618] = 125, [10768] = 200 } },
    [10278] = { name = "Thrag Stonehoof", zone = "Thunder Bluff", faction = "Horde",
        ranks = { [2018] = 0 } },
    [11047] = { name = "Kray", zone = "Thunder Bluff", faction = "Horde",
        ranks = { [2259] = 0 } },
    [11051] = { name = "Vhan", zone = "Thunder Bluff", faction = "Horde",
        ranks = { [3908] = 0 } },
    [11071] = { name = "Mot Dawnstrider", zone = "Thunder Bluff", faction = "Horde",
        ranks = { [7411] = 0 } },
}
