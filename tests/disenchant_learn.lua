----------------------------------------------------------------------
-- F160 2.3.0: WoW: Forever disenchant results learned as you disenchant,
-- shared with friends, and the Arcane Salvager tooltip (Knowledge.lua,
-- NoteDisenchant and DisenchantView; Comm.lua, top `d`), run by
-- pb_forever_harness.lua. Uses its EXPECT, FIRE and SHOW_ITEM_TOOLTIP.
-- The events, and the loot window coming twice, are as Hircus's log had
-- them (2026-12-29).
----------------------------------------------------------------------
local PB, KN, Comm, TSF = ProfBuddy, ProfBuddy.Knowledge, ProfBuddy.Comm, ProfBuddy.TradeSkillFrame
local AS = LibStub("AceSerializer-3.0")
local db = ProfBuddyDB
local G = { "GetNumLootItems", "GetLootSlotLink", "GetLootSlotInfo", "GetLootSourceInfo", "C_Item", "C_UnitAuras",
            "C_Secrets", "InCombatLockdown", "GetTime", "issecretvalue" }
local keepG = {}
for _, k in ipairs(G) do keepG[k] = rawget(_G, k) end
local keep = { de = db.disenchants, shared = db.knowledgeShared, whisper = Comm.SendWhisper }

local keepShow = db.settings.tooltipShowDisenchant
db.settings.tooltipShowDisenchant = true
for _, k in ipairs({ "AddLine", "AddDoubleLine", "Show" }) do rawset(GameTooltip, k, nil) end

local BELT, SPHERE = 13856, 15981          -- group 9 (Dream Dust, 5% shard) and its neighbor
local DUST, ESS, SHARD = 11176, 16202, 14343
local GROUP = TSF:DisenchantGroup(BELT)
EXPECT(GROUP and #GROUP.loot == 3 and GROUP.loot[3][1] == SHARD, "Runecloth Belt's group changed")

local clock, seq, buff = 1000, 0, false
local loot, guid, item
GetTime = function() return clock end
C_UnitAuras = setmetatable({ GetPlayerAuraBySpellID = function(id)
    EXPECT(id == 1283701, "asked for aura " .. tostring(id))
    return buff and { name = "Boosted Disenchanting" } or nil
end }, { __index = keepG.C_UnitAuras })
C_Secrets = false
InCombatLockdown = function() return false end
C_Item = setmetatable({ GetItemIDByGUID = function(g) return g == guid and item or nil end }, { __index = keepG.C_Item })
GetNumLootItems = function() return #loot end
GetLootSlotLink = function(i) return "|cffffffff|Hitem:" .. loot[i][1] .. "::::::::|h[x]|h|r" end
GetLootSlotInfo = function(i) return 1, "x", loot[i][2], nil, 1 end
GetLootSourceInfo = function() return guid, 1 end

local function cast(spell) FIRE("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3-1", spell or 13262) end
local function window()
    FIRE("LOOT_READY"); clock = clock + 0.25
    FIRE("LOOT_OPENED"); FIRE("LOOT_READY"); FIRE("LOOT_CLOSED"); FIRE("LOOT_CLOSED")
end
local function de(id, mats)
    seq = seq + 1; clock = clock + 3
    item, loot, guid = id, mats, "Item-6924-0-4000000106" .. seq
    cast(); window()
end
local function rec(kind, id) return db.disenchants and db.disenchants[kind] and db.disenchants[kind][id] end
local function fresh() db.disenchants, db.knowledgeShared, KN._deSums, KN._deCast = nil, {}, nil, nil end
local function tip(id)
    local out, on = {}, false
    for _, l in ipairs(SHOW_ITEM_TOOLTIP(GameTooltip, id)) do
        l = tostring(l)
        if l:find("Disenchants into", 1, true) then on = true elseif on and not l:find("^  ") then on = false end
        if on then out[#out + 1] = l end
    end
    return table.concat(out, "\n")
end
local function has(text, want, what) EXPECT(text:find(want, 1, true), what .. ": wanted '" .. want .. "' in\n" .. text) end

-- recording: once a disenchant, under the item, in the right kind
fresh()
de(BELT, { { DUST, 3 } })
de(BELT, { { ESS, 1 } })
buff = true
de(SPHERE, { { ESS, 3 } })
local r = rec("normal", BELT)
EXPECT(r and r.n == 2 and r.items[DUST].c == 1 and r.items[DUST].max == 3 and r.items[ESS].c == 1, "normal record")
r = rec("boosted", SPHERE)
EXPECT(r and r.n == 1 and r.items[ESS].min == 3 and not rec("normal", SPHERE) and not rec("boosted", BELT), "boosted record")
buff = false
-- not a disenchant: a clam, another spell's cast, a corpse, a late window
local function same(what) EXPECT(rec("normal", BELT).n == 2 and rec("boosted", SPHERE).n == 1
    and next(db.disenchants.normal, next(db.disenchants.normal)) == nil, what) end
seq = seq + 1; guid, item, loot = "Item-1-0-A" .. seq, 5523, { { 7974, 1 } }
window(); same("an opened clam was recorded")
cast(2366); window(); same("another spell's loot was recorded")
guid = "Creature-0-1-2-3-3653-0000F1"
clock = clock + 3; cast(); window(); same("a corpse was recorded")
guid = "Item-1-0-B"; clock = clock + 3.5; window(); same("a window over 3 seconds later was recorded")
-- the first window not readable yet: the next one counts, once
guid, item, loot = "Item-1-0-C", BELT, {}
clock = clock + 3; cast(); FIRE("LOOT_READY"); loot = { { DUST, 2 } }; window()
EXPECT(rec("normal", BELT).n == 3, "a late loot list: " .. rec("normal", BELT).n)
-- the buff cannot be read: nothing is saved
local function skipped(what)
    de(BELT, { { DUST, 2 } })
    EXPECT(rec("normal", BELT).n == 3 and not rec("boosted", BELT), what)
end
InCombatLockdown = function() return true end
skipped("saved in combat with the buff unknown")
InCombatLockdown = function() return false end
C_Secrets = { ShouldSpellAuraBeSecret = function() return true end }
skipped("saved while the game hides the buff")
C_Secrets = { ShouldSpellAuraBeSecret = function() error("refused") end }
skipped("saved after an error from the game")
C_Secrets = false
local get = C_UnitAuras.GetPlayerAuraBySpellID
C_UnitAuras.GetPlayerAuraBySpellID = function() error("refused") end
skipped("saved after an error reading the buff")
C_UnitAuras.GetPlayerAuraBySpellID = get
C_Secrets = { ShouldSpellAuraBeSecret = function() return false end }
InCombatLockdown = function() return true end
de(BELT, { { DUST, 2 } })
EXPECT(rec("normal", BELT).n == 4, "not saved although the game does not hide the buff")
C_Secrets = false
InCombatLockdown = function() return false end
local secret = {}
issecretvalue = function(v) return v == secret end
GetLootSourceInfo = function() return secret, 1 end
de(BELT, { { DUST, 2 } })
EXPECT(rec("normal", BELT).n == 4, "a hidden source was recorded")
GetLootSourceInfo = function() return guid, 1 end
issecretvalue = keepG.issecretvalue

-- the tooltip under 25: the Classic list, then what was seen, by group
fresh()
local t = tip(BELT)
has(t, "Disenchants into (Classic data):\n", "nothing learned")
has(t, "Dream Dust 2-5 | 75%", "nothing learned")
for i = 1, 24 do de(i % 2 == 0 and BELT or 13857, { i <= 18 and { DUST, 2 + i % 3 } or { ESS, 1 } }) end
EXPECT(TSF:DisenchantGroup(13857) == GROUP, "13857 is not in the belt's group")
has(tip(BELT), "(Classic data):", "24 disenchants")
de(BELT, { { DUST, 4 } })
t = tip(BELT)
has(t, "Disenchants into (seen 25 times):", "25 disenchants")
has(t, "Dream Dust 2-4 | 76%", "25 disenchants")
has(t, "Lesser Eternal Essence 1 | 24%", "25 disenchants")
has(t, "Small Brilliant Shard 1 | not seen yet", "25 disenchants")
has(tip(13857), "(seen 25 times):", "another item of the group")
has(tip(821), "(Classic data):", "another group")

-- the Arcane Salvager: 1 more dust and essence, an estimate, until 25 of
-- its own; the normal results stay as they were
buff = true
t = tip(BELT)
has(t, "Disenchants into (seen 25 times): | Arcane Salvager, estimate", "boosted estimate on seen results")
has(t, "Dream Dust 2-5 | 76%", "boosted estimate"); has(t, "Lesser Eternal Essence 1-2 | 24%", "boosted estimate")
has(t, "Small Brilliant Shard 1 | not seen yet", "boosted estimate")
t = tip(821)
has(t, "Disenchants into (Classic data): | Arcane Salvager, estimate", "boosted estimate on the Classic list")
has(t, "Strange Dust 1-3 | 80%", "boosted Classic list")
for i = 1, 25 do de(BELT, { i <= 5 and { SHARD, 1 } or { ESS, 3 } }) end
t = tip(BELT)
has(t, "Disenchants into (seen 25 times): | Arcane Salvager\n", "25 boosted")
has(t, "Lesser Eternal Essence 3 | 80%", "25 boosted"); has(t, "Small Brilliant Shard 1 | 20%", "25 boosted")
has(t, "Dream Dust 2-5 | not seen yet", "25 boosted")
buff = false
has(tip(BELT), "Dream Dust 2-4 | 76%", "after the buff ends")
EXPECT(GROUP.loot[1][4] == 5 and GROUP.loot[2][4] == 2, "the baked list was changed")

-- an item PB has no list for: what was seen, chances only from 25
local ODD = 2589
EXPECT(TSF:DisenchantGroup(ODD) == nil and tip(ODD) == "", "an item with no list and nothing seen")
de(ODD, { { DUST, 2 } })
t = tip(ODD)
has(t, "Disenchants into (seen 1 time):", "one disenchant")
EXPECT(t:find("  Dream Dust 2", 1, true) and not t:find("%%"), "a chance after one: " .. t)
buff = true
has(tip(ODD), "Disenchants into (seen 1 time):", "normal results stand in while boosted")
EXPECT(not tip(ODD):find("Salvager", 1, true), "normal results called boosted")
buff = false
for _ = 1, 24 do de(ODD, { { DUST, 1 } }) end
has(tip(ODD), "Dream Dust 1-2 | 100%", "25 of an item with no list")

-- the wire
local SENT = {}
Comm.SendWhisper = function(_, ty, data) SENT[#SENT + 1] = { t = ty, d = data } end
local function deliver(from, msg) Comm:OnMessageReceived("PBuddy", AS:Serialize(msg), "WHISPER", from) end
local function last(ty) for i = #SENT, 1, -1 do if SENT[i].t == ty then return SENT[i].d end end end
local PAL = "Pal-Forever"
local keepPal, keepChar = db.contacts[PAL], db.characters[PAL]
db.contacts[PAL] = { trusted = true, autoSync = false, lastSync = 0 }
Comm._knowAsked, Comm._knowServed = {}, {}
deliver(PAL, { _type = "SYNC_DATA", _commrev = 13, class = "MAGE", level = 20, faction = "Horde", partial = true, professions = {} })
EXPECT(last("KNOW_REQ").d == true, "KNOW_REQ without d")
local function ask(d, since)
    Comm._knowServed = {}
    deliver(PAL, { _type = "KNOW_REQ", since = since or 0, profs = {}, d = d })
    return last("KNOW_DATA")
end
EXPECT(ask(nil).d == nil, "disenchants sent to a peer who did not ask")
local share = ask(true)
EXPECT(#share.d == 4 and share.at >= db.disenchants.normal[BELT].at, "rows sent: " .. #share.d)
EXPECT(#ask(true, share.at).d == 0, "sent again although nothing changed")
local function try(d, rev)
    db.knowledgeShared[PAL] = nil
    Comm._knowPending = Comm._knowPending or {}
    Comm._knowPending[PAL] = time()
    deliver(PAL, { _type = "KNOW_DATA", _commrev = rev or 13, at = 4300, npcs = {}, r = {}, d = d })
    return db.knowledgeShared[PAL]
end
local mine = db.disenchants
local got = try(share.d)
EXPECT(got and got.askedDisenchants and got.disenchants.boosted[BELT].items[ESS].min == 3
       and got.disenchants.normal[BELT].n == mine.normal[BELT].n, "round trip")
has(tip(BELT), "(seen 50 times):", "yours and a friend's together")
db.disenchants, KN._deSums = nil, nil
has(tip(BELT), "(seen 25 times):", "a friend's alone")
KN:ForgetPeer(PAL)
has(tip(BELT), "(Classic data):", "after the friend is gone")
-- the sender keeps to the caps the receiver checks
local many = {}
for i = 1, 600 do
    local items = {}
    for m = 1, 12 do items[m] = { c = m, min = 1, max = 2 } end
    many[i] = { n = i, at = 100, items = items }
end
db.disenchants = { normal = many, boosted = {} }
share = ask(true)
EXPECT(#share.d == 400 and share.d[1][3] == 600 and #share.d[1] == 4 + 8 * 4 and try(share.d), "sender's caps")
db.disenchants = nil
EXPECT(#ask(true).d == 0 and try({}), "an empty answer")
-- junk
local over = {}
for i = 1, 401 do over[i] = { i, 1, 1, 0, DUST, 1, 1, 1 } end
EXPECT(try(over) == nil, "401 rows")
EXPECT(try("junk") == nil, "a non-table d")
local long = { BELT, 1, 1, 0 }
for i = 5, 40 do long[i] = 1 end
EXPECT(try({ long }) == nil, "9 materials on an item")
got = try({ "x", {}, { "a", 1, 5, 0, DUST, 1, 1, 1 }, { BELT, 1, 5, 7, DUST, 1, 1, 1 }, { BELT, 1, 0, 0, DUST, 1, 1, 1 },
            { BELT, 1, 5, 0 }, { SPHERE, {}, 5, 0, DUST, 99, 9, 2, "x", 1, 1, 1 } })
EXPECT(got and not next(got.disenchants.boosted) and not got.disenchants.normal[BELT], "junk rows were stored")
r = got.disenchants.normal[SPHERE]
EXPECT(r and r.n == 5 and r.items[DUST].c == 5 and r.items[DUST].max >= r.items[DUST].min, "a junk row was not cleaned")
KN._deSums = nil; tip(SPHERE)
got = try(nil, 12)
EXPECT(got and not got.askedDisenchants and KN:RequestFor(PAL) == 0, "older results would never come after a friend updates")

db.contacts[PAL], db.characters[PAL] = keepPal, keepChar
Comm.SendWhisper = keep.whisper
db.disenchants, db.knowledgeShared, KN._deSums = keep.de, keep.shared, nil
for _, k in ipairs(G) do _G[k] = keepG[k] end
db.settings.tooltipShowDisenchant = keepShow
