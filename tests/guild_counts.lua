----------------------------------------------------------------------
-- 2.3.0 (G3): recipe counts in HELLO, and what the Guild tab's background
-- fill does with them (Comm.lua, `n`; UI/GuildPanel.lua, CountState). Run by
-- the Forever and TBC window harnesses with their EXPECT and FLUSH.
----------------------------------------------------------------------
local PB = ProfBuddy
local GP, C, S = PB.GuildPanel, PB.Comm, PB.db
local H = 3600
local realGlobals = { IsInGuild = IsInGuild, GetNumGuildMembers = GetNumGuildMembers, GetGuildRosterInfo = GetGuildRosterInfo }
local keepReq, keepWhisper, keepTime = C.RequestGuildSync, C.SendWhisper, time
local clock = keepTime()
time = function() return clock end
local roster = { "Gina Count" }
IsInGuild = function() return true end
GetNumGuildMembers = function() return #roster end
GetGuildRosterInfo = function(i) return roster[i], "Member", 1, 20, nil, nil, nil, nil, true end
C._guildSet = nil
local KEY = PB:NormKey(roster[1])
local asked = {}
C.RequestGuildSync = function(_, key) asked[#asked + 1] = key end
local NAMES = { "Bolt of Linen Cloth", "Bolt of Woolen Cloth", "Linen Cloak" }
local SPELLS = { 2963, 2964, 2387 }
-- Mooncloth on WoW: Forever, Primal Mooncloth on TBC Anniversary
local MOON = PB.Cooldowns[18560] and 18560 or 26751
EXPECT(PB.Cooldowns[MOON] and not PB.Cooldowns[2963], "the cooldown table")
local keepOn = S.settings.guildKeepRecipes
S.settings.guildKeepRecipes = true

-- a stored pull of the first `have` recipes, `age` seconds ago
local function stored(have, age, old, moon)
    local rec = {}
    for i = 1, have do rec[NAMES[i]] = { isKnown = true, spellID = SPELLS[i] } end
    if moon then rec.Mooncloth = { isKnown = true, spellID = MOON }; have = have + 1 end
    S.characters[KEY] = { isRemote = true, class = "MAGE", level = 20, lastSync = clock - age, recipesSync = clock - age,
        inventory = { bags = {}, bank = {} },
        professions = { Tailoring = { skillLevel = 80, maxSkill = 150, recipes = rec, sent = not old and have or nil } } }
    GP._fillAsked, GP._fill, GP._lastFill, GP._fillTimer = {}, nil, nil, nil
    asked = {}
end
local function hello(n, more)
    local profs = { Tailoring = { skillLevel = 80, maxSkill = 150, n = n } }
    for k, v in pairs(more or {}) do profs[k] = v end
    C:StoreLightweight(KEY, { class = "MAGE", level = 20, professions = profs })
end
local function char() return S.characters[KEY] end
local function fill() GP:ScheduleFill(); FLUSH(); return #asked end

-- same count: not asked though the pull is 13 h old, and the age shown is
-- the check's; the Cooldowns tab's stays the pull's
stored(3, 13 * H); hello(3)
EXPECT(not GP._fillTimer, "the same count started a fill")
EXPECT(fill() == 0, "a guildmate with the same count was asked")
EXPECT(GP:RecipesAsOf(char()) == clock and char().recipesSync == clock - 13 * H and char().lastSync == clock - 13 * H,
       "the check time is wrong, or moved the pull time")
local _, _, _, _, why = GP:FillState(char())
EXPECT(why == "same count", "why: " .. tostring(why))
-- no HELLO for 12 h after that: asked again
clock = clock + 12 * H
EXPECT(fill() == 1, "not asked 12 h after the last check")

-- one more recipe: asked at once, though pulled an hour ago
stored(2, H); hello(3)
EXPECT(GP._fillTimer, "a changed count did not start a fill")
FLUSH()
EXPECT(#asked == 1, "a changed count was not asked for: " .. #asked)
EXPECT(GP:RecipesAsOf(char()) == clock - H, "a changed count reads as checked")
-- one fewer: also a change
stored(3, H); hello(2); FLUSH()
EXPECT(#asked == 1, "a lower count was not asked for")

-- a cooldown recipe: the 12 h pull stays, the age shown still moves
stored(2, 13 * H, nil, true); hello(3)
EXPECT(fill() == 1, "a guildmate with a cooldown recipe was skipped")
EXPECT(GP:RecipesAsOf(char()) == clock, "the check does not count for a cooldown guildmate's list")
stored(2, H, nil, true); hello(3)
EXPECT(fill() == 0, "a fresh cooldown guildmate was asked")

-- an older version sends no count: as before, and a count from before a
-- downgrade is forgotten
stored(3, 13 * H); hello(3); hello(nil)
EXPECT(char().professions.Tailoring.announced == nil and fill() == 1, "an older version was not asked after 12 h")
stored(3, H); hello(nil)
EXPECT(fill() == 0, "an older version was asked before 12 h")

-- a copy pulled before the update has no `sent`: the stored recipes count
stored(3, 13 * H, true); hello(3)
EXPECT(fill() == 0, "an old copy with the same count was asked")

-- 0: nothing scanned on their side. No recipes here: nothing to ask for.
-- Recipes here: never replaced early
stored(0, 13 * H); hello(0)
EXPECT(fill() == 0, "asked for recipes they said they don't have")
stored(3, H); hello(0)
EXPECT(not GP._fillTimer and fill() == 0, "a count of 0 started a pull")
-- known only from a HELLO: asked
S.characters[KEY] = nil; asked = {}; GP._fillAsked = {}; hello(4); FLUSH()
EXPECT(#asked == 1, "a new guildmate was not asked")
-- a second profession that changed
stored(3, H); hello(3, { Cooking = { skillLevel = 1, maxSkill = 75, n = 2 } }); FLUSH()
EXPECT(#asked == 1, "a new second profession was not asked for")

-- junk counts
for _, bad in ipairs({ "x", {}, true, 0 / 0 }) do
    stored(3, H); hello(bad)
    EXPECT(char().professions.Tailoring.announced == nil and not GP._fillTimer, "junk count kept: " .. tostring(bad))
end
stored(3, H); hello(-5); EXPECT(char().professions.Tailoring.announced == 0, "negative count")
stored(3, H); hello(10 ^ 9); EXPECT(char().professions.Tailoring.announced == 600, "huge count")
FLUSH()

-- a guildmate whose count keeps changing: one ask per 10 minutes while
-- they don't answer, one per 2 minutes when they do
stored(3, H)
for i = 1, 5 do clock = clock + 20; hello(i % 2 == 0 and 4 or 5); FLUSH() end
EXPECT(#asked == 1, "changing counts: " .. #asked .. " asks")
char().lastSync = clock
hello(4); FLUSH(); EXPECT(#asked == 1, "asked again inside 2 minutes")
clock = clock + 120; hello(5); FLUSH()
EXPECT(#asked == 2, "learned after answering, not asked again: " .. #asked)

-- the setting off
stored(2, H); S.settings.guildKeepRecipes = false; hello(3); FLUSH()
EXPECT(#asked == 0, "asked with the setting off")
S.settings.guildKeepRecipes = true

-- a real SYNC_DATA stores how many were sent, refused ones included, so the
-- next HELLO with that count matches
S.characters[KEY] = nil
C._pendingReq = C._pendingReq or {}; C._pendingReq[KEY] = clock
C.SendWhisper = function() end
C:HandleSyncData(KEY, { class = "MAGE", level = 20, partial = true, professions = { Tailoring = {
    skillLevel = 80, maxSkill = 150, recipeNames = { NAMES[1], NAMES[2], {} }, recipeSpells = { 2963, 2964, 0 } } } }, "WHISPER")
EXPECT(char() and char().professions.Tailoring.sent == 3, "sent: " .. tostring(char() and char().professions.Tailoring.sent))
hello(3); EXPECT(not GP._fillTimer, "a refused recipe looks like a missing one")

-- our own HELLO counts what a sync sends
local me = PB:PlayerKey()
local mine, hadMine = S.characters[me], S.characters[me] and S.characters[me].professions
S.characters[me] = mine or { class = "MAGE", level = 20 }
S.characters[me].professions = { Tailoring = { skillLevel = 80, maxSkill = 150, recipes = { a = {}, b = {}, c = {} } }, Herbalism = { skillLevel = 5, maxSkill = 75 } }
local p, full = C:BuildHelloPayload(), C:BuildFullPayload({ inventory = false })
EXPECT(p.professions.Tailoring.n == 3 and #full.professions.Tailoring.recipeNames == 3 and p.professions.Herbalism.n == 0, "our own counts")
S.characters[me].professions = hadMine
if not mine then S.characters[me] = nil end

FLUSH()
C.RequestGuildSync, C.SendWhisper, time = keepReq, keepWhisper, keepTime
for _, k in ipairs({ "IsInGuild", "GetNumGuildMembers", "GetGuildRosterInfo" }) do _G[k] = realGlobals[k] end
S.settings.guildKeepRecipes = keepOn
C._guildSet, C._pendingReq[KEY] = nil, nil
S.characters[KEY] = nil
GP._fillAsked, GP._fill, GP._lastFill, GP._fillTimer = {}, nil, nil, nil
