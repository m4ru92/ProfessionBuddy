----------------------------------------------------------------------
-- F158 2.3.0: WoW: Forever recipe drops shared with friends
-- (Knowledge.lua, DropLines and LookUpNames; Comm.lua, `w` and `d`), run by
-- pb_forever_harness.lua. Uses its EXPECT and FLUSH.
----------------------------------------------------------------------
local PB, KN, Comm = ProfBuddy, ProfBuddy.Knowledge, ProfBuddy.Comm
local AS = LibStub("AceSerializer-3.0")
local db = ProfBuddyDB
local ITEM = 252772
local RID = KN:TeachIndex()[ITEM][1]
local keep = { shared = db.knowledgeShared, know = db.knowledge, tip = C_TooltipInfo, inst = IsInInstance,
               combat = InCombatLockdown, after = C_Timer.After, whisper = Comm.SendWhisper }
db.knowledge, db.knowledgeShared = {}, {}
C_TooltipInfo = { GetHyperlink = function() return nil end }

local WC = "Wailing Caverns"
local function own(drops, at) db.knowledge = { [RID] = { at = at or 100, drops = drops } } end
local function friends(list)
    db.knowledgeShared = {}
    for i, drops in ipairs(list) do
        db.knowledgeShared["Friend" .. i .. "-Forever"] = { at = 1, records = { [RID] = { at = i, drops = drops } } }
    end
end
local function drop(name, times, n, zone)
    return { name = name, zone = zone or WC, times = times, seen = times and times[#times], n = n or (times and #times) }
end
local function count()
    local total, rows = 0, 0
    for _, l in pairs(KN:DropLines(RID) or {}) do total = total + l.n; rows = rows + 1 end
    return total, rows
end
local function is(n, rows, what)
    local t, r = count()
    EXPECT(t == n and r == rows, what .. ": " .. t .. " drops in " .. r .. " lines")
end

-- a group of 5 sees one drop: the looter by the mob, the rest by the boss
-- or the zone
own({ [3653] = drop("Kresh", { 1000 }) })
friends({ { ["e:585"] = drop("Kresh", { 1002 }) }, { ["z:" .. WC] = drop(nil, { 995 }) },
          { ["z:" .. WC] = drop(nil, { 1010 }) }, { [3653] = drop("Kresh", { 1001 }) } })
is(1, 1, "one drop, a group of 5")
EXPECT(KN:DropLines(RID)[3653].from == nil, "your own drop is credited to a friend")
-- 5 groups, minutes apart; then two groups 11 s apart
friends({ { [3653] = drop("Kresh", { 2000 }) }, { [3653] = drop("Kresh", { 3000 }) },
          { [3653] = drop("Kresh", { 4000 }) }, { [3653] = drop("Kresh", { 5000 }) } })
is(5, 1, "five separate groups")
friends({ { [3653] = drop("Kresh", { 1011 }) } })
is(2, 1, "11 seconds apart")
-- one player's own two drops never merge, nor do two mobs, two bosses, or
-- two zones
friends({})
own({ [3653] = drop("Kresh", { 1000, 1003 }) })
is(2, 1, "two of your own 3 seconds apart")
own({ [3653] = drop("Kresh", { 1000 }) })
friends({ { [3654] = drop("Skum", { 1000 }) } })
is(2, 2, "two mobs at once")
own({ ["e:1"] = drop("A", { 1000 }) })
friends({ { ["e:2"] = drop("B", { 1000 }) } })
is(2, 2, "two bosses at once")
own({ ["z:" .. WC] = drop(nil, { 1000 }) })
friends({ { [1] = drop("Far", { 1000 }, 1, "Durotar") } })
is(2, 2, "two zones at once")
-- a pair of groups on the same mob: two each, still two drops
own({ [3653] = drop("Kresh", { 1000, 1008 }) })
friends({ { [3653] = drop("Kresh", { 1000, 1008 }) } })
is(2, 1, "two drops 8 seconds apart, both seen by both")
-- before 2.3.0: your total stays, a friend's counts once and joins yours
own({ [3653] = { name = "Kresh", zone = WC, seen = 1000, n = 5 } })
friends({})
is(5, 1, "your old total")
friends({ { [3653] = drop("Kresh", { 1000 }) }, { [3653] = drop("Kresh", { 9000 }) } })
is(6, 1, "old totals with friends")
own({ [3653] = drop("Kresh", { 1000, 2000 }, 30) })
friends({})
is(30, 1, "a total past the kept times")
-- an unnamed mob takes the name a groupmate has
own({ [3653] = drop(nil, { 1000 }) })
friends({ { ["e:585"] = drop("Kresh", { 1000 }) } })
EXPECT(KN:DropLines(RID)[3653].name == "Kresh", "a groupmate's name is not used")
-- the hover: count, credit, and a zone named like its subzone once
own(nil)
friends({ { [3653] = { name = "Kresh", zone = WC, subZone = WC, times = { 1, 100 }, seen = 100 } } })
local tip = table.concat(KN:TooltipLines(RID, "Horde"), "\n")
EXPECT(tip:find("Kresh - " .. WC .. "  |cff888888(from Friend1)|r", 1, true) and tip:find("x2", 1, true), "hover: " .. tip)
friends({ { ["z:" .. WC] = { zone = WC, subZone = "Pit", times = { 1 }, seen = 1 } } })
tip = table.concat(KN:TooltipLines(RID, "Horde"), "\n")
EXPECT(tip:find("  " .. WC .. ", Pit  |cff888888(from Friend1)", 1, true) and not tip:find("?", 1, true), "unnamed hover: " .. tip)
EXPECT(KN:Seen(RID), "a friend's drop does not count as seen")
local m = KN:MergeSources({ { method = "undetermined" } }, RID, "Horde")
EXPECT(m[1].method == "drop" and m[1].detail:find(WC, 1, true), "Source line")

-- recording: server time kept, the last 20
GetServerTime = function() return 7777 end
friends({})
own({ [3653] = { name = "Kresh", zone = WC, seen = 1000, n = 5 } })
C_TooltipInfo.GetHyperlink = nil
local link = "|cffffffff|Hitem:" .. ITEM .. "::::::::|h[Pattern: Trapper's Leather Armor]|h|r"
local info = { GetNumLootItems, GetLootSlotLink, GetLootSlotInfo, GetLootSourceInfo }
local corpse = 0
GetNumLootItems = function() return 1 end
GetLootSlotLink = function() return link end
GetLootSlotInfo = function() return 134939, "x", 1, nil, 2 end
GetLootSourceInfo = function() return "Creature-0-1-2-3-3653-0000F" .. corpse, 1 end
for i = 1, 25 do corpse = i; KN._lootSeen = nil; FIRE("LOOT_OPENED", false, false) end
GetNumLootItems, GetLootSlotLink, GetLootSlotInfo, GetLootSourceInfo = info[1], info[2], info[3], info[4]
GetServerTime = nil
local d = db.knowledge[RID].drops[3653]
EXPECT(d.n == 30 and #d.times == 20 and d.times[20] == 7777, "recorded: n " .. tostring(d.n) .. ", times " .. #(d.times or {}))
FLUSH()

-- the wire
local SENT = {}
Comm.SendWhisper = function(_, t, data) SENT[#SENT + 1] = { t = t, d = data } end
local function deliver(from, msg) Comm:OnMessageReceived("PBuddy", AS:Serialize(msg), "WHISPER", from) end
local function last(t) for i = #SENT, 1, -1 do if SENT[i].t == t then return SENT[i].d end end end
local PAL = "Pal-Forever"
local keepPal, keepChar = db.contacts[PAL], db.characters[PAL]
db.contacts[PAL] = { trusted = true, autoSync = false, lastSync = 0 }
local NOW = time()
own({ [3653] = { zone = WC, subZone = "", itemID = ITEM, seen = NOW - 50, n = 5 },
      ["e:585"] = drop("Kresh", { NOW - 40 }), ["z:" .. WC] = drop(nil, { NOW - 30, NOW - 20 }) }, NOW - 50)
Comm._knowAsked, Comm._knowServed = {}, {}
deliver(PAL, { _type = "SYNC_DATA", _commrev = 13, class = "MAGE", level = 20, faction = "Horde", partial = true, professions = {} })
EXPECT(last("KNOW_REQ").w == true, "KNOW_REQ without w")
local function ask(w, since)
    Comm._knowServed = {}
    deliver(PAL, { _type = "KNOW_REQ", since = since or 0, profs = { "Leatherworking" }, w = w })
    return last("KNOW_DATA")
end
EXPECT(ask(nil).r[RID] == nil, "a drops-only record sent to a peer who did not ask")
local share = ask(true)
EXPECT(share.r[RID] and #share.r[RID].d == 3, "drops not sent")
local function try(rec, rev)
    db.knowledgeShared[PAL] = nil
    Comm._knowPending = Comm._knowPending or {}
    Comm._knowPending[PAL] = time()
    deliver(PAL, { _type = "KNOW_DATA", _commrev = rev or 13, at = 4300, npcs = {}, r = rec })
    return db.knowledgeShared[PAL]
end
local got = try(share.r)
local gd = got and got.records[RID] and got.records[RID].drops
EXPECT(gd and got.askedDrops and gd[3653].name == nil and gd[3653].zone == WC and gd[3653].itemID == ITEM
       and gd[3653].times[1] == NOW - 50 and gd["e:585"].name == "Kresh" and #gd["z:" .. WC].times == 2
       and gd["z:" .. WC].seen == NOW - 20, "round trip")
-- the sender keeps to the caps the receiver checks
local lots, times = {}, {}
for i = 1, 20 do times[i] = NOW - 1000 + i end
for i = 1, 30 do lots[i] = { name = "M" .. i, zone = WC, seen = NOW - 1000 + i, n = 20, times = times } end
own(lots)
share = ask(true)
EXPECT(#share.r[RID].d == 12 and #share.r[RID].d[1][6] == 10 and share.r[RID].d[1][1] == 30
       and share.r[RID].d[1][6][10] == NOW - 980, "sender's caps")
EXPECT(try(share.r), "a full record was refused")
-- many recipes: 400 rows a message at most, and it is still accepted
db.knowledge = {}
local nLW = 0
for id, r in pairs(PB.RecipeDB.spellToRecipe) do
    if r.profName == "Leatherworking" and nLW < 60 then
        nLW = nLW + 1
        db.knowledge[id] = { at = NOW, drops = lots }
    end
end
share = ask(true)
local rows = 0
for _, r in pairs(share.r) do rows = rows + #(r.d or {}) end
EXPECT(nLW == 60 and rows == 400 and try(share.r), nLW .. " recipes, " .. rows .. " rows")
-- junk
local function row(key, name, zone, t) return { key, name or "", zone or "", "", ITEM, t or { 5 } } end
got = try({ [RID] = { a = 5, d = { row("e:5"), row("z"), row("x:1", "A", "B"), row({}, "A", "B"), row(-4, "A", "B"),
                                   "junk", { 5 }, row("e:99999999", "A", "B") } } })
EXPECT(got and got.records[RID] == nil, "junk drops were stored")
got = try({ [RID] = { a = 5, d = { row(77, "|cffff0000Evil|r", WC, { "x", -1, NOW + 10^7, {}, 9 }) } } })
gd = got and got.records[RID] and got.records[RID].drops
EXPECT(gd and gd[77] and gd[77].name == "||cffff0000Evil||r", "a color code in a name was not escaped")
for _, t in ipairs(gd[77].times) do EXPECT(type(t) == "number" and t > 0 and t <= NOW + 86400, "a junk time") end
EXPECT(try({ [RID] = { a = 5, d = "junk" } }) == nil, "a non-table d was stored")
local over = {}
for i = 1, 13 do over[i] = row(i, "A", WC) end
EXPECT(try({ [RID] = { a = 5, d = over } }) == nil, "13 drops on a recipe")
times = {}
for i = 1, 11 do times[i] = i end
EXPECT(try({ [RID] = { a = 5, d = { row(1, "A", WC, times) } } }) == nil, "11 times on a drop")
-- after a rev-12 answer, everything is asked for again
got = try({}, 12)
EXPECT(got and not got.askedDrops and KN:RequestFor(PAL) == 0, "older drops would never come after a friend updates")
Comm.SendWhisper = keep.whisper
FLUSH()

-- names: asked again every 5 s, 3 times at most, never in a dungeon or in
-- combat
local WAITS, queue = {}, nil
C_Timer.After = function(s, fn) WAITS[#WAITS + 1] = s; queue = fn end
local function run(max)
    local n = 0
    while queue and n < max do local fn = queue; queue = nil; n = n + 1; fn() end
    return n
end
local asks, answer, inDungeon, combat = 0, nil, true, false
C_TooltipInfo.GetHyperlink = function(h)
    asks = asks + 1
    EXPECT(h == "unit:Creature-0-1-1-1-4829-0000000001", "asked for " .. h)
    return answer and answer(asks)
end
IsInInstance = function() return inDungeon end
InCombatLockdown = function() return combat end
local function fresh()
    KN._nameTimer, KN._nameTries, KN._npcNames, KN._nameWaits = nil, nil, nil, nil
    asks, WAITS, queue = 0, {}, nil
    own({ [4829] = drop(nil, { 1000 }) }, 100)
    friends({ { [4829] = drop(nil, { 5000 }) } })
end
fresh()
KN:LookUpNames(); KN:LookUpNames()
EXPECT(#WAITS == 1 and run(50) == 1 and asks == 0, "asked in a dungeon")
inDungeon, answer = false, function(n) return n == 2 and { lines = { { leftText = "Aku'mai" } } } or nil end
FIRE("PLAYER_ENTERING_WORLD")
run(50)
EXPECT(asks == 2 and db.knowledge[RID].drops[4829].name == "Aku'mai" and db.knowledge[RID].at > 100
       and db.knowledgeShared["Friend1-Forever"].records[RID].drops[4829].name == "Aku'mai", "the name was not saved, asks " .. asks)
is(2, 1, "named drops")
-- a name known this session needs no new ask
friends({ { [4829] = drop(nil, { 5000 }) } })
KN:LookUpNames(); run(50)
EXPECT(asks == 2 and db.knowledgeShared["Friend1-Forever"].records[RID].drops[4829].name, "asked again for a known name")
fresh()
answer = nil
KN:LookUpNames()
EXPECT(run(50) == 3 and asks == 3, "no answer: " .. asks .. " asks")
KN:LookUpNames(); run(50)
EXPECT(asks == 3, "asked past the cap")
fresh()
UNKNOWN = "Unknown"
answer = function() return { lines = { { leftText = "Unknown" } } } end
KN:LookUpNames(); run(50)
EXPECT(asks == 3 and db.knowledge[RID].drops[4829].name == nil, "\"Unknown\" saved as a name")
fresh()
combat = true
KN:LookUpNames()
local ran = run(100)
EXPECT(asks == 0 and ran == 21 and WAITS[2] == 30, "combat: " .. ran .. " passes, " .. asks .. " asks")

C_Timer.After, C_TooltipInfo, IsInInstance, InCombatLockdown = keep.after, keep.tip, keep.inst, keep.combat
KN._nameTimer, KN._nameTries, KN._npcNames, KN._nameWaits = nil, nil, nil, nil
db.knowledge, db.knowledgeShared = keep.know, keep.shared
db.contacts[PAL], db.characters[PAL] = keepPal, keepChar
