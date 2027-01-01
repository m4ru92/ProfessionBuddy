----------------------------------------------------------------------
-- F157 2.3.0: WoW: Forever trainer ranks (Knowledge.lua, "Profession
-- ranks"), run by pb_forever_harness.lua. Uses its EXPECT and FIRE, and
-- the fake trainers of forever_trainer.lua (Mooranta lists four Skinning
-- ranks, Mak only Apprentice Leatherworking).
----------------------------------------------------------------------
local PB, KN, Comm = ProfBuddy, ProfBuddy.Knowledge, ProfBuddy.Comm
local AS = LibStub("AceSerializer-3.0")
local db, me = ProfBuddyDB, ProfBuddy:PlayerKey()
local keepShared, keepRanks, keepProfs = db.knowledgeShared, db.trainerRanks, db.characters[me].professions
db.knowledgeShared, db.trainerRanks = {}, nil

-- data: 12 professions, 4 ranks, no ID twice, every built-in rank known
local seen, nProf = {}, 0
for prof, ids in pairs(PB.ProfRankSpells) do
    nProf = nProf + 1
    EXPECT(#ids == 4, prof .. " has " .. #ids .. " ranks")
    for rank, id in ipairs(ids) do
        EXPECT(not seen[id], "rank ID twice: " .. id)
        seen[id] = true
        local p, r = KN.RankOf(id)
        EXPECT(p == prof and r == rank, "RankOf " .. id)
    end
end
EXPECT(nProf == 12, nProf .. " professions")
local nT = 0
for _, npc in pairs(PB.RankTrainers) do
    nT = nT + 1
    for id in pairs(npc.ranks) do EXPECT(seen[id], "built-in rank " .. id) end
end
EXPECT(nT == 15, nT .. " built-in trainers")

local function has(lines, text)
    for _, l in ipairs(lines) do if l[1]:find(text, 1, true) then return l end end
end

-- built in only: Skinning 43/75 wants Journeyman, 50
local title, lines = KN:RankLines("Skinning", 43, 75, 6, "Horde")
EXPECT(title == "Next rank: Journeyman Skinning", tostring(title))
EXPECT(has(lines, "Skill: 43 / 50") and has(lines, "Skill: 43 / 50")[2] == 1, "missing skill is not red")
EXPECT(has(lines, "Mooranta - Thunder Bluff") and has(lines, "(built in)"), "built-in trainer")
_, lines = KN:RankLines("Skinning", 50, 75, 6, "Horde")
EXPECT(has(lines, "Skill: 50 / 50")[3] == 1, "met skill is not green")
_, lines = KN:RankLines("Skinning", 43, 75, 6, "Alliance")
EXPECT(has(lines, "other faction") and not has(lines, "Mooranta"), "the other side's trainer")
-- every rank, and past the last
for i, want in ipairs({ "Apprentice", "Journeyman", "Expert", "Artisan" }) do
    title = KN:RankLines("Mining", 0, (i - 1) * 75, 1, nil)
    EXPECT(title == "Next rank: " .. want .. " Mining", tostring(title))
end
title, lines = KN:RankLines("Mining", 300, 300, 60, nil)
EXPECT(title == "Mining" and has(lines, "highest rank"), "top rank")
EXPECT(KN:RankLines("Poisons", 1, 75, 20, nil) == nil, "a profession without ranks")
-- nobody saw it
_, lines = KN:RankLines("Cooking", 130, 150, 20, "Horde")
EXPECT(has(lines, "No trainer seen yet") and has(lines, "book or quest") and has(lines, "not been seen"), "unseen Expert Cooking")
_, lines = KN:RankLines("Tailoring", 130, 150, 20, "Horde")
EXPECT(has(lines, "No trainer seen yet") and not has(lines, "book or quest"), "unseen Expert Tailoring")

-- a trainer visit: every rank saved with its skill
db.characters[me].professions = {}
TRAINER_OPEN(7089); FLUSH(); TRAINER_CLOSE()
local ranks = db.trainerRanks
EXPECT(ranks and ranks[8613] and ranks[8617].skill == 50 and ranks[8618].skill == 125 and ranks[10768].skill == 200,
       "Mooranta's ranks were not saved")
EXPECT(ranks[10768].teachers[7089].name == "Mooranta", "no trainer on the rank")
_, lines = KN:RankLines("Skinning", 43, 75, 6, "Horde")
EXPECT(has(lines, "Mooranta") and not has(lines, "Mooranta")[1]:find("(built in)", 1, true)
       and has(lines, "Killian Hagey")[1]:find("(built in)", 1, true), "seen trainer still marked built in")
-- the level the row asks for
local realInfo = GetTrainerServiceInfo
GetTrainerServiceInfo = function(i) local a, b, c, _, e, f = realInfo(i); return a, b, c, 10, e, f end
TRAINER_OPEN(7089); FLUSH(); TRAINER_CLOSE()
GetTrainerServiceInfo = realInfo
_, lines = KN:RankLines("Skinning", 60, 75, 6, "Horde")
EXPECT(has(lines, "Level: 6 / 10")[2] == 1, "level not shown")
-- Mak lists Apprentice only, so Journeyman is not taught there
-- a row without a spell ID may be the missing rank: nothing is marked
local realService = C_TooltipInfo.GetTrainerService
C_TooltipInfo.GetTrainerService = function(i)
    local d = realService(i)
    if d and not KN.RankOf(d.id) then return { lines = {} } end
    return d
end
TRAINER_OPEN(3008); FLUSH(); TRAINER_CLOSE()
EXPECT(ranks[2108].teachers[3008] and not (ranks[3104] and ranks[3104].gone), "a list with an unread row marked ranks as not taught")
C_TooltipInfo.GetTrainerService = realService
TRAINER_OPEN(3008); FLUSH(); TRAINER_CLOSE()
EXPECT(ranks[2108].teachers[3008] and ranks[3104].gone[3008] and not ranks[3104].skill, "Mak's missing ranks")
-- a rank at or below your own missing from the list proves nothing
db.characters[me].professions = { Skinning = { skillLevel = 160, maxSkill = 225 } }
local before = ranks[8617].teachers[7089]
KN:RecordRanks({ [10768] = { skill = 200, level = 0 } }, 7089, { name = "Mooranta", zone = "Thunder Bluff" }, true)
EXPECT(ranks[8617].teachers[7089] == before and not (ranks[8617].gone or {})[7089], "a rank you have was dropped")
db.characters[me].professions = {}
KN:RecordRanks({ [8613] = { skill = 0, level = 0 } }, 7089, { name = "Mooranta", zone = "Thunder Bluff" }, true)
EXPECT(ranks[10768].gone[7089] and not KN:RankTeachers(10768)[7089], "a trainer who stopped teaching it is still listed")
KN:RecordRanks({ [10768] = { skill = 200, level = 0 } }, 7089, { name = "Mooranta", zone = "Thunder Bluff", faction = "Horde" })
EXPECT(KN:RankTeachers(10768)[7089], "a trainer who teaches it again is still left out")

-- the wire
local SENT, realWhisper = {}, Comm.SendWhisper
Comm.SendWhisper = function(_, t, d) SENT[#SENT + 1] = { t = t, d = d } end
local function deliver(from, msg) Comm:OnMessageReceived("PBuddy", AS:Serialize(msg), "WHISPER", from) end
local function last(t) for i = #SENT, 1, -1 do if SENT[i].t == t then return SENT[i].d end end end
local PAL = "Pal-Forever"
db.contacts[PAL] = { trusted = true, autoSync = false, lastSync = 0 }
Comm._knowAsked, Comm._knowServed = {}, {}
deliver(PAL, { _type = "SYNC_DATA", _commrev = 13, class = "MAGE", level = 20, faction = "Horde", partial = true, professions = {} })
EXPECT(last("KNOW_REQ").k == true, "KNOW_REQ without k")
Comm._knowServed = {}
deliver(PAL, { _type = "KNOW_REQ", since = 0, profs = { "Skinning" }, s = true, g = true })
EXPECT(last("KNOW_DATA").k == nil, "ranks sent to a peer who did not ask")
Comm._knowServed = {}
deliver(PAL, { _type = "KNOW_REQ", since = 0, profs = { "Skinning" }, k = true })
local share = last("KNOW_DATA")
EXPECT(share.k[10768] and share.k[10768].l == 200 and share.k[2108] == nil, "ranks on the wire, asked professions only")
EXPECT(share.k[10768].gone == nil and share.k[3104] == nil, "a not-taught note was sent")
Comm._knowServed = {}
deliver(PAL, { _type = "KNOW_REQ", since = share.at, profs = { "Skinning" }, k = true })
EXPECT(next(last("KNOW_DATA").k) == nil, "ranks sent again")

local function try(k, rev, npcs)
    db.knowledgeShared[PAL] = nil
    Comm._knowPending = Comm._knowPending or {}
    Comm._knowPending[PAL] = time()
    deliver(PAL, { _type = "KNOW_DATA", _commrev = rev or 13, at = 4300, npcs = npcs or share.npcs, r = {}, k = k })
    return db.knowledgeShared[PAL]
end
db.trainerRanks = nil
local got = try(share.k)
EXPECT(got and got.askedRanks and got.ranks[10768].skill == 200, "round trip")
local one = { { 999001, "Far Trainer", "Undercity", "", "Horde" } }
got = try({ [3104] = { a = 5000, l = 50, v = 10, t = { 1 } } }, 13, one)
title, lines = KN:RankLines("Leatherworking", 60, 75, 12, "Horde")
EXPECT(has(lines, "Far Trainer - Undercity") and has(lines, "(from Pal)") and has(lines, "Level: 12 / 10")[3] == 1,
       "a friend's trainer in the tooltip")
got = try({ [3104] = { a = 5000, l = 50, t = { 9 } }, [2153] = { a = 1, l = 5, t = { 1 } }, x = { t = { 1 } },
            [2108] = "junk" }, 13, one)
EXPECT(got and next(got.ranks) == nil, "junk ranks were stored")
EXPECT(try("junk") == nil, "a non-table k was stored")
local many = {}
for i = 1, 101 do many[i] = { a = 1, l = 1, t = { 1 } } end
EXPECT(try(many, 13, one) == nil, "101 ranks were stored")
local idx = {}
for i = 1, 41 do idx[i] = 1 end
EXPECT(try({ [3104] = { a = 1, l = 1, t = idx } }, 13, one) == nil, "41 trainers on a rank")
-- a rev-12 peer has none; once updated they are asked for everything again
got = try(nil, 12, one)
EXPECT(got and got.ranks == nil and not got.askedRanks and got.since == 4300 and KN:RequestFor(PAL) == 0,
       "older records would never come after a friend updates")

-- the bar: hover shows it, your alt too, a friend's and a linked one not
local TSF = PB.TradeSkillFrame
db.characters[me].professions = { Skinning = { skillLevel = 43, maxSkill = 75 } }
db.characters["Alt-Forever"] = { level = 30, faction = "Horde", professions = { Skinning = { skillLevel = 130, maxSkill = 150 } } }
db.characters[PAL] = { level = 30, faction = "Horde", isRemote = true, professions = { Skinning = { skillLevel = 1, maxSkill = 75 } } }
EXPECT(TSF.skillBar and TSF.skillBar:GetScript("OnEnter") and TSF.skillBar:GetScript("OnLeave"), "the skill bar has no hover")
local text
local realSet = GameTooltip.SetText
GameTooltip.SetText = function(self, t, ...) text = t; return realSet(self, t, ...) end
KN:ShowRankTooltip(TSF.skillBar, "Skinning", nil, true)
EXPECT(text == "Next rank: Journeyman Skinning", tostring(text))
KN:ShowRankTooltip(TSF.skillBar, "Skinning", "Alt-Forever", true)
EXPECT(text == "Next rank: Expert Skinning", "alt: " .. tostring(text))
text = nil
KN:ShowRankTooltip(TSF.skillBar, "Skinning", PAL, true)
EXPECT(text == nil, "a friend's bar shows a rank")
KN:ShowRankTooltip(TSF.skillBar, "Leatherworking", nil, true)
EXPECT(text == "Next rank: Apprentice Leatherworking", "not learned: " .. tostring(text))
TSF:OpenWithStatic("Skinning")
text = nil
TSF.skillBar:GetScript("OnEnter")(TSF.skillBar)
EXPECT(text == "Next rank: Journeyman Skinning", "the bar's own hover: " .. tostring(text))

GameTooltip.SetText = realSet
Comm.SendWhisper = realWhisper
db.characters["Alt-Forever"], db.characters[PAL], db.contacts[PAL] = nil, nil, nil
db.characters[me].professions = keepProfs
db.knowledgeShared, db.trainerRanks = keepShared, keepRanks
