----------------------------------------------------------------------
-- 2.3.1 (Lucido): while you're dead the game refuses your professions, and
-- PB opens your saved list (TradeSkillFrame.lua, OnCastRefused). Run by the
-- Forever and both TBC window harnesses with EXPECT, FIRE and FLUSH.
-- Set DEAD_LIST = { spells = {..}, other = id, book = frame or nil } first.
----------------------------------------------------------------------
local PB = ProfBuddy
local TSF, S, me = PB.TradeSkillFrame, PB.db, PB:PlayerKey()
local st, D = TSF.state, DEAD_LIST
local keep = { dead = UnitIsDeadOrGhost, print = print, time = GetTime, combat = InCombatLockdown,
    replace = S.settings.replaceTradeSkill, beside = S.settings.openBesideBlizzard, sup = TSF._suppressed }
local lines, dead, clock, combat = {}, true, keep.time() + 100, false
UnitIsDeadOrGhost = function() return dead end
GetTime = function() return clock end
InCombatLockdown = function() return combat end
print = function(...) lines[#lines + 1] = tostring((...)) end
local char = S.characters[me]
local LW = char.professions.Leatherworking
EXPECT(LW and next(LW.recipes), "no saved Leatherworking to test with")
local function press(id) clock = clock + 2; FIRE("UNIT_SPELLCAST_FAILED", "player", "Cast-guid", id); FLUSH() end
local function shown() return TSF.frame:IsShown() and true or false end
local function saved() return shown() and st._viewCharKey and PB:SameKey(st._viewCharKey, me) and st.profName == "Leatherworking" end
local function close() if shown() then TSF.frame:Hide(); FLUSH() end end
local function bar() return TSF.ownHintBar.text:GetText() or "" end
local DEAD = "You're dead, so this is your saved Leatherworking list. Open Leatherworking again once you're alive to craft."
local ALIVE = "This is your saved Leatherworking list. Open Leatherworking from your spellbook to craft."
close()

-- alive: a refused cast opens nothing
dead = false; press(D.spells[1]); EXPECT(not shown() and #lines == 0, "opened while alive")
dead = true
-- every rank opens it, and the same press again closes it
for _, id in ipairs(D.spells) do
    press(id); EXPECT(saved() and TSF.ownHintBar:IsShown() and not TSF.craftBar:IsShown(), "dead, spell " .. id .. ": not your saved list")
    EXPECT(bar() == DEAD, "the bar: " .. bar())
    press(id); EXPECT(not shown(), "the second press did not close it")
end
EXPECT(#lines == 0, "a line was printed: " .. tostring(lines[1]))
-- two signals from one press are one press
press(D.spells[1]); clock = clock + 0.1; FIRE("UNIT_SPELLCAST_FAILED", "player", "Cast-guid", D.spells[1])
EXPECT(saved(), "one press with two signals closed it")
-- the bar follows you: alive, and dead again
dead = false; FIRE("PLAYER_UNGHOST"); EXPECT(saved() and bar() == ALIVE, "alive again: " .. bar())
dead = true; FIRE("PLAYER_DEAD"); EXPECT(saved() and bar() == DEAD, "dead again: " .. bar())
dead = false; FIRE("PLAYER_ALIVE"); EXPECT(bar() == ALIVE, "resurrected: " .. bar())
dead = true; close()
-- other spells, other units, no spell
press(D.other); press(nil); FIRE("UNIT_SPELLCAST_FAILED", "target", "Cast-guid", D.spells[1]); FLUSH()
EXPECT(not shown() and #lines == 0, "another spell or unit opened it")
if PB.ProfRankSpells then
    issecretvalue = function(v) return v == D.spells[1] end
    press(D.spells[1]); EXPECT(not shown(), "read a secret spell"); issecretvalue = nil
end
-- a friend's or an alt's list of the same profession: yours opens over it
local ALT = PB:NormKey("Alt Ofmine")
S.characters[ALT] = { class = "MAGE", level = 20, professions = { Leatherworking = LW } }
TSF:OpenWithCharacter(ALT, "Leatherworking"); press(D.spells[1])
EXPECT(saved(), "an alt's list was closed instead"); S.characters[ALT] = nil; close()
-- Replace off: Blizzard's window, so nothing
S.settings.replaceTradeSkill, S.settings.openBesideBlizzard, TSF._suppressed = false, false, nil
press(D.spells[1]); EXPECT(not shown() and #lines == 0, "opened with Replace off")
S.settings.replaceTradeSkill, S.settings.openBesideBlizzard, TSF._suppressed = keep.replace, keep.beside, keep.sup
-- nothing saved: one line per death
local NOLIST = "You're dead, and there's no saved Leatherworking list yet. Open Leatherworking once while you're alive to save it."
for _, empty in ipairs({ { recipes = {} }, { skillLevel = 5 } }) do
    lines = {}; char.professions.Leatherworking = empty; FIRE("PLAYER_DEAD")
    press(D.spells[1]); press(D.spells[1]); FIRE("PLAYER_ALIVE"); press(D.spells[1])
    EXPECT(not shown() and #lines == 1 and lines[1]:find(NOLIST, 1, true), #lines .. " lines: " .. tostring(lines[1]))
end
lines = {}; FIRE("PLAYER_DEAD"); press(D.spells[1]); EXPECT(#lines == 1, "no line on the next death")
char.professions.Leatherworking = LW; lines = {}
-- in combat it waits, and opens when combat ends, alive or not
for _, alive in ipairs({ false, true }) do
    combat, dead = true, true; press(D.spells[1])
    EXPECT(not shown() and lines[#lines]:find("Leatherworking opens when combat ends.", 1, true), "in combat")
    combat, dead = false, not alive; FIRE("PLAYER_REGEN_ENABLED"); FLUSH()
    EXPECT(saved() and bar() == (alive and ALIVE or DEAD), "after combat: " .. bar()); close()
end
-- something else opened in the meantime: it stays
combat, dead = true, true; press(D.spells[1]); combat = false
TSF:OpenWithStatic("Tailoring"); FIRE("PLAYER_REGEN_ENABLED"); FLUSH()
EXPECT(shown() and st.profName == "Tailoring", "the waiting list replaced an open window"); close()
-- a Shuffle row
dead = true; TS_CALLS = {}
local recipe = next(LW.recipes)
TSF:OpenRecipeFor(me, "Leatherworking", recipe, false); FLUSH()
EXPECT(saved() and st.selected == recipe and not TSF._pendingSelect, "a Shuffle row while dead: " .. tostring(st.selected))
for _, c in ipairs(TS_CALLS) do EXPECT(not c:find("OpenTradeSkill", 1, true), "asked the game to open it while dead") end
close()
-- WoW: Forever: a profession clicked in the K window takes that window away
if D.book then
    local b = D.book; b:Show(); press(D.spells[1])
    EXPECT(saved() and not b:IsShown(), "the K window stayed over the list"); close()
end

UnitIsDeadOrGhost, print, GetTime, InCombatLockdown = keep.dead, keep.print, keep.time, keep.combat
TSF._saidNoList, TSF._refused = nil, nil
DEAD_LIST = nil
