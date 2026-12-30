----------------------------------------------------------------------
-- ProfessionBuddy  --  Knowledge.lua
-- What this account has seen in game, on WoW: Forever.
--
-- ProfBuddyDB.knowledge, shared by every character on the account and
-- keyed by recipe ID (the recipe's spell ID; 67 Forever recipe names
-- belong to two IDs, so a name cannot key it):
--
--   [recipeID] = {
--       learnLevel = 35,   -- the skill a trainer asks for
--       teachers   = { [npcID] = { name, zone, subZone, faction, seen } },
--       vendors    = { [npcID] = { name, zone, subZone, faction, seen,
--                                  itemID, price, stock } },
--       items      = { [itemID] = true },  -- recipe items seen in your bags
--       drops      = { [npcID, "e:<encounterID>" or "z:<zone>"] = { name,
--                                  zone, subZone, seen, itemID, n,
--                                  times = { server time of each, the
--                                  last MAX_DROP_TIMES } } },
--                                  -- loot windows and loot rolls
--       seenBy     = { [charKey] = true },  -- who saw it; "*" = everyone
--       at         = time(),                -- last written, for sharing
--   }
--
-- ProfBuddyDB.knowledgeShared holds what friends and guildmates shared
-- (Phase 4e; Comm.lua carries it), one table per peer, never merged into
-- your own records:
--   [peerKey] = { at = last exchange, since = newest record they sent,
--                 records = { [recipeID] = { at, learnLevel, teachers,
--                                            vendors, items, drops } } }
-- Reads merge it in: your own learn level wins, else the most recent a
-- peer saw; trainers and vendors are yours plus theirs; a peer's sighting
-- counts as seen for Learn as you go.
--
-- ProfBuddyDB.skinLoot holds what this account's skinning yielded (Phase
-- 3b-3), keyed by the skinned mob's NPC ID:
--   [npcID] = { n = skins, at = time(), seenBy = { [charKey] = true },
--               items = { [itemID] = { c = skins it dropped in, min, max,
--                                      name, q = quality } } }
-- Peers share theirs (knowledgeShared[peer].loot, the same shape without
-- name, q and seenBy). Once a mob has LEARNED_MIN skins, yours and peers'
-- together, the gather tooltip lists those drops instead of the Classic
-- list (TradeSkillFrame.lua AddSkinLoot).
--
-- ProfBuddyDB.nodeLoot holds the same for ore veins and herbs (Phase
-- 3b-4), keyed by node name (the loot window names no node, and one name
-- covers several game objects), with prof = "Mining" | "Herbalism".
-- Peers share theirs as knowledgeShared[peer].nodeLoot. A record whose
-- item is another node's (SuspectLoot) is left out of tooltips and of what
-- is shared until the player decides on it (UI/GatherReview.lua):
-- items[itemID].kept = true on one of yours that was kept, and
-- knowledgeShared[peer].nodeShown[node][itemID] = true on a friend's
-- that is shown anyway.
--
-- ProfBuddyDB.trainerRanks holds the profession ranks trainers listed
-- (2.3.0), keyed by the rank's spell ID (Data/Forever/Ranks.lua):
--   [spellID] = { skill, level = what the row asks for, at = time(),
--                 teachers = { [npcID] = { name, zone, subZone, faction, seen } },
--                 gone = { [npcID] = time() } }  -- opened, not listed there
-- Peers share theirs as knowledgeShared[peer].ranks, without gone.
--
-- ProfBuddyDB.gatheredMobs[npcID] = "Mining" | "Herbalism" | "Engineering":
-- a mob this account gathered from with one of Forever's corpse gathering
-- spells other than Skinning. Local only.
--
-- A recorded learn level beats the one in Data/Forever wherever PB shows
-- a learn level, and the detail panel's Source line names the trainers
-- and vendors. Only the Mainline toc loads this file.
--
-- Recorded from:
--   * trainer windows: every service a profession trainer lists,
--     including the ones far above your skill (moved from ForeverProbe
--     1.9.3, which read these values at 11 Thunder Bluff trainers);
--   * vendor windows: every recipe item a vendor sells;
--   * your bags: every recipe item the bag scan finds;
--   * loot windows: every recipe item in one, with the mob it came from
--     (the game's loot source, named through its tooltip, else your
--     target or mouseover), or the zone when the game names no mob.
--   * loot rolls: a recipe item rolled on in a group, with the boss the
--     game's loot history names for it, else the zone (a roll names no
--     mob).
--     Friends share theirs (2.3.0). A drop several players saw counts once
--     (DropLines). In a dungeon the game gives the mob's NPC ID but not its
--     name; LookUpNames asks for the name once you are outside.
-- A vendor's or a bag's item is matched to its recipe through the
-- teachItems in Data/Forever.
--
-- What the Missing list shows is the player's choice (Phase 4d), asked the
-- first time a profession opens and changeable in Settings:
--   settings.foreverRecipes      "all"  Show everything: every recipe in
--                                        the data (nil, not asked yet,
--                                        behaves the same)
--                                "seen" Learn as you go: only recipes seen
--                                        at a trainer, a vendor or in bags
--   settings.foreverAltsSeparate with Learn as you go, a character counts
--                                only what it saw itself. Off by default:
--                                everything seen is shared by the account
----------------------------------------------------------------------

local addon = ProfBuddy
local KN = addon:NewModule("Knowledge")

-- Trainer list filters. All three go on for the capture so no service is
-- hidden, then each goes back to what the player had.
local FILTERS = { "available", "unavailable", "used" }
-- ForeverProbe captured one second after the trainer opened.
local CAPTURE_DELAY = 1.0
-- Trainers or vendors named on the Source line before "and N more". The
-- full list is in the Source line's tooltip.
local MAX_NAMES_SHOWN = 2
-- Mobs named on the Source line's Drop part before "and N more" (m4ru
-- 2026-11-27). The tooltip lists every one.
local MAX_DROPS_SHOWN = 3
-- Two players' sightings of one recipe this many seconds apart or less, in
-- one zone, are the same drop. A roll counts from its start, when the
-- corpse was opened (m4ru 2026-12-29).
local SAME_DROP = 10
-- Sighting times kept for one recipe and mob, newest last.
local MAX_DROP_TIMES = 20
-- Asking the game for the name of a mob known by its NPC ID only: the first
-- ask can come back empty (m4ru 2026-12-29), so ask again after NAME_WAIT
-- seconds, NAME_TRIES times a session. NAME_BATCH mobs at once. In combat,
-- wait NAME_COMBAT_WAIT seconds instead, at most MAX_NAME_WAITS times.
local NAME_WAIT, NAME_TRIES, NAME_BATCH = 5, 3, 20
local NAME_COMBAT_WAIT, MAX_NAME_WAITS = 30, 20
-- Loot slots read for recipe items in one loot window: a hard cap.
local MAX_LOOT_SLOTS = 40
-- Corpse and item pairs remembered this session so a corpse looted twice
-- counts once; past this many the memory starts over.
local MAX_LOOT_REMEMBERED = 200
-- Loot rolls on a recipe item waiting for their roll to end: a hard cap.
local MAX_ROLLS_PENDING = 20
-- How long PB waits after a roll starts before recording it: the roll's
-- own time, kept between these, so the loot history can name the boss.
local ROLL_WAIT_MIN, ROLL_WAIT_MAX = 5, 180
-- A roll on an item your own loot window had this many seconds before the
-- roll started (or any time after) is that window's, already recorded.
local ROLL_OWN_WINDOW = 10
-- Skins of one mob, yours and peers' together, before what they yielded
-- replaces the Classic list on its tooltip (m4ru's decision C, 2026-10-02).
local LEARNED_MIN = 10
-- Disenchants of one group of items, yours and friends' together, before
-- what they gave replaces the Classic list (m4ru 2026-12-29).
local DISENCHANT_MIN = 25
-- Disenchant, and the buff of an Arcane Salvager nearby (Hircus checked
-- both in game on Forever, 2026-12-29).
local DISENCHANT_SPELL, SALVAGER_BUFF = 13262, 1283701
-- WoW: Forever's gathering-from-a-corpse spells: every SPELL_EFFECT_SKINNING
-- (95) spell in Forever's own SpellEffect, with its skill line from
-- SkillLineAbility (wago.tools, build 1.60.1.70205). Skinning (393) has
-- four; Mining (186), Herb Gathering (182) and Engineering (202) one each,
-- new on Forever (effect misc value 2 rock, 1 herb, 3 bolts).
local GATHER_SPELLS = {
    [8613] = "Skinning", [8617] = "Skinning", [8618] = "Skinning", [10768] = "Skinning",
    [1235230] = "Mining", [1235236] = "Herbalism", [1235244] = "Engineering",
}
-- Opening an ore vein or an herb: every SPELL_EFFECT_OPEN_LOCK (33) spell
-- named Mining (lock type 3, skill line 186) or Herbalism (lock type 2,
-- skill line 182) in the same Forever tables.
local NODE_SPELLS = {
    [2575] = "Mining", [2576] = "Mining", [2577] = "Mining", [2578] = "Mining",
    [2579] = "Mining", [3564] = "Mining", [10248] = "Mining",
    [2366] = "Herbalism", [2368] = "Herbalism", [2369] = "Herbalism",
    [2371] = "Herbalism", [3570] = "Herbalism", [11993] = "Herbalism",
}
-- How long the game's word on what a node cast was sent at (OnNodeSent)
-- waits for that cast to start, and how many of them are kept.
local SENT_AGE = 5
local MAX_SENT = 20
-- A loot window this long after a Skinning cast succeeds is its loot; so
-- is one that opens while the cast is still under way (no later than
-- SKIN_CAST_MAX after it started), in case the loot event comes first.
local SKIN_LOOT_WINDOW = 3
local SKIN_CAST_MAX = 5

function KN:Init()
    self:PrunePeers()
    addon:RegisterEvent("TRADE_SKILL_SHOW", function()
        if addon.db.settings.foreverRecipes == nil then
            -- after PB's window is up, so the question sits over it
            C_Timer.After(0.5, function() self:AskRecipeMode() end)
        end
    end)
    addon:RegisterEvent("TRAINER_SHOW", function() self:OnTrainerShow() end)
    addon:RegisterEvent("TRAINER_CLOSED", function() self._trainerOpen = false end)
    addon:RegisterEvent("MERCHANT_SHOW", function() self:ScanMerchant() end)
    addon:RegisterEvent("UNIT_SPELLCAST_SENT", function(_, unit, target, castGUID, spellID)
        if unit == "player" then self:OnNodeSent(target, castGUID, spellID) end
    end)
    addon:RegisterEvent("UNIT_SPELLCAST_START", function(_, unit, castGUID, spellID)
        if unit == "player" then self:OnSkinCast("start", spellID, castGUID) end
    end)
    addon:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, castGUID, spellID)
        if unit == "player" then
            self:OnSkinCast("done", spellID, castGUID)
            self:OnDisenchantCast(spellID)
        end
    end)
    for _, ev in ipairs({ "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED" }) do
        addon:RegisterEvent(ev, function(_, unit, castGUID, spellID)
            if unit == "player" then self:OnSkinCast("stop", spellID, castGUID) end
        end)
    end
    local function noteDisenchant()
        local ok, err = pcall(self.NoteDisenchant, self)
        if not ok then
            self._deCast = nil
            print("|cff00ccffProfessionBuddy:|r Disenchant record failed: " .. tostring(err))
        end
    end
    addon:RegisterEvent("LOOT_OPENED", function()
        local okDrop, errDrop = pcall(self.NoteLootRecipes, self)
        if not okDrop then
            print("|cff00ccffProfessionBuddy:|r Recipe drop record failed: " .. tostring(errDrop))
        end
        local ok, err = pcall(self.OnLootOpened, self)
        if not ok then
            print("|cff00ccffProfessionBuddy:|r Skinning loot record failed: " .. tostring(err))
        end
        noteDisenchant()
    end)
    -- before LOOT_OPENED, so a fast auto loot addon has not emptied it yet
    pcall(addon.RegisterEvent, addon, "LOOT_READY", noteDisenchant)
    addon:RegisterEvent("MERCHANT_UPDATE", function() self:ScanMerchant() end)
    -- login, and leaving a dungeon
    addon:RegisterEvent("PLAYER_ENTERING_WORLD", function() self:LookUpNames() end)
    -- Loot rolls. Registering an event the client lacks is a Lua error, so
    -- each is guarded: without it PB still records loot windows.
    pcall(addon.RegisterEvent, addon, "START_LOOT_ROLL", function(_, rollID, rollTime)
        local ok, err = pcall(self.NoteRollStart, self, rollID, rollTime)
        if not ok then
            print("|cff00ccffProfessionBuddy:|r Recipe roll record failed: " .. tostring(err))
        end
    end)
    pcall(addon.RegisterEvent, addon, "LOOT_HISTORY_UPDATE_DROP", function(_, encounterID, lootListKey)
        local ok, err = pcall(self.NoteRollBoss, self, encounterID, lootListKey)
        if not ok then
            print("|cff00ccffProfessionBuddy:|r Recipe roll record failed: " .. tostring(err))
        end
    end)

    -- Note recipe items after every bag scan. Wrapped here, not added to
    -- Scanner.lua, because TBC Anniversary does not record them.
    local SC = addon.Scanner
    if SC and SC.ScanInventory then
        local scan = SC.ScanInventory
        SC.ScanInventory = function(sc, ...)
            scan(sc, ...)
            local ok, err = pcall(self.NoteBagItems, self)
            if not ok then
                print("|cff00ccffProfessionBuddy:|r Recipe item scan failed: " .. tostring(err))
            end
        end
    end
end

function KN:Get(recipeID)
    local store = recipeID and addon.db and addon.db.knowledge
    return store and store[recipeID] or nil
end

-- The record a recorder writes to, marked as seen by this character. A
-- record from before seenBy existed was the account's, so it keeps
-- counting for every character ("*").
local function Entry(recipeID)
    addon.db.knowledge = addon.db.knowledge or {}
    local store = addon.db.knowledge
    local e = store[recipeID]
    if not e then
        e = { seenBy = {} }
        store[recipeID] = e
    elseif not e.seenBy then
        e.seenBy = { ["*"] = true }
    end
    e.seenBy[addon:PlayerKey()] = true
    e.at = time()
    return e
end

-- The learn level a trainer showed for this recipe, or nil. A recipe that
-- comes with the profession keeps the data's level, whatever a trainer
-- lists: the Cooking trainer lists Basic Campfire at 20, but it comes with
-- Cooking at 1.
-- With no sighting of your own, the most recent one a peer shared.
function KN:LearnLevel(recipeID)
    if not recipeID then return nil end
    local r = addon.RecipeDB and addon.RecipeDB:GetRecipeBySpell(recipeID)
    if r and r.learnFrom == "automatic" then return nil end
    local e = self:Get(recipeID)
    if e and e.learnLevel then return e.learnLevel end
    local best, bestAt
    for _, shared in pairs(addon.db and addon.db.knowledgeShared or {}) do
        local p = shared.records and shared.records[recipeID]
        if p and p.learnLevel and (not bestAt or (p.at or 0) > bestAt) then
            best, bestAt = p.learnLevel, p.at or 0
        end
    end
    return best
end

-- recipe item ID -> { recipeID, ... }, from the teachItems in
-- Data/Forever. Built on first use, after every data file has loaded.
function KN:TeachIndex()
    if self._teach then return self._teach end
    local index = {}
    local RDB = addon.RecipeDB
    for profName, recipes in pairs(RDB and RDB.data or {}) do
        if not addon.CLASS_PROFS[profName] then
            for _, r in pairs(recipes) do
                for _, itemID in ipairs(r.teachItems or {}) do
                    index[itemID] = index[itemID] or {}
                    table.insert(index[itemID], r.spellID)
                end
            end
        end
    end
    self._teach = index
    return index
end

local RankOf   -- set under "Profession ranks"

-- The NPC the player is talking to, or nil.
local function CurrentNpc()
    local name = UnitName("npc")
    local guid = UnitGUID("npc")
    local npcID = guid and tonumber((select(6, strsplit("-", guid))))
    local key = npcID or name
    if not key then return nil end
    return key, { name = name, zone = GetRealZoneText(), subZone = GetSubZoneText(),
                  faction = UnitFactionGroup("npc"), seen = time() }
end

local function Copy(t)
    local out = {}
    for k, v in pairs(t) do out[k] = v end
    return out
end

----------------------------------------------------------------------
-- Display
----------------------------------------------------------------------

-- Does `npc` (keyed by its NPC ID, `key`) serve `faction`? The side from
-- the game data first (Data/Forever/NpcFactions.lua: its faction's
-- reaction to each side), else the faction PB saw when it was met. With
-- no faction (the checkbox off) every NPC shows.
local SIDE_OF = { Alliance = "A", Horde = "H" }
local function ForFaction(npc, faction, key)
    if not faction then return true end
    local side = addon.NpcSides and type(key) == "number" and addon.NpcSides[key]
    if side then return side == "N" or side == SIDE_OF[faction] end
    return not npc.faction or npc.faction == faction or npc.faction == "Neutral"
end

-- The NPCs of `faction` (plus neutral ones) in a teachers or vendors
-- table, the current zone first, then the most recently seen.
local function Sorted(list, faction)
    local out = {}
    for key, npc in pairs(list or {}) do
        if ForFaction(npc, faction, key) then out[#out + 1] = npc end
    end
    local here = GetRealZoneText()
    table.sort(out, function(a, b)
        local ah, bh = a.zone == here, b.zone == here
        if ah ~= bh then return ah end
        if (a.seen or 0) ~= (b.seen or 0) then return (a.seen or 0) > (b.seen or 0) end
        return (a.name or "") < (b.name or "")
    end)
    return out
end

local function Label(npc)
    if not npc.name and npc.zone and npc.zone ~= "" then return npc.zone end
    local label = npc.name or "?"
    if npc.zone and npc.zone ~= "" then label = label .. " (" .. npc.zone .. ")" end
    return label
end

-- "Mak (Thunder Bluff), Vhan (Thunder Bluff), and 3 more", or nil.
-- With `plus`, at most MAX_DROPS_SHOWN names.
local function Names(list, faction, plus)
    local npcs = Sorted(list, faction)
    if #npcs == 0 then return nil end
    local max = plus and MAX_DROPS_SHOWN or MAX_NAMES_SHOWN
    local labels = {}
    if plus then
        -- unnamed drops in one zone all read as that zone: list it once
        local had = {}
        for _, npc in ipairs(npcs) do
            local label = Label(npc)
            if not had[label] then had[label] = true; labels[#labels + 1] = label end
        end
    else
        for i, npc in ipairs(npcs) do labels[i] = Label(npc) end
    end
    local names = {}
    for i = 1, math.min(#labels, max) do names[i] = labels[i] end
    local more = #labels - max
    if more > 0 then names[#names + 1] = "and " .. more .. " more" end
    return table.concat(names, ", ")
end

-- Your own trainers or vendors (`field` "teachers" or "vendors") for this
-- recipe plus every peer's, one per NPC, yours kept where both have one. A
-- peer's copy carries `from`, the peer's name; when several peers saw the
-- same NPC, the one with the most recent record is credited. nil when
-- there are none.
local function Combined(recipeID, field)
    local own = KN:Get(recipeID)
    local out, any = {}, false
    for k, v in pairs(own and own[field] or {}) do out[k] = v; any = true end
    for peer, shared in pairs(addon.db.knowledgeShared or {}) do
        local p = shared.records and shared.records[recipeID]
        for k, v in pairs(p and p[field] or {}) do
            local have = out[k]
            local at = p.at or 0
            if have == nil or (have.from and (at > have._at
                    or (at == have._at and addon:ShortName(peer) < have.from))) then
                local c = Copy(v)
                c.from, c._at = addon:ShortName(peer), at
                out[k] = c
                any = true
            end
        end
    end
    return any and out or nil
end

-- How well a drop's key names its mob: an NPC ID, a boss encounter, a zone.
local function KeyRank(key)
    if type(key) == "number" then return 1 end
    return key:sub(1, 2) == "e:" and 2 or 3
end

-- May sightings under these two keys be one drop? Two different mobs or two
-- different bosses never are.
local function SameSource(a, b)
    return a == b or KeyRank(a) ~= KeyRank(b)
end

-- When a drop record's sightings were. One from before 2.3.0 has only its
-- last.
local function DropTimes(d)
    return d.times or (d.seen and { d.seen }) or {}
end

-- Where this recipe dropped, for you and every peer: { [key] = { name,
-- zone, subZone, seen, n = drops, from } }, or nil. The players of a group
-- each record the drop they all saw, the one who opened the corpse by its
-- mob and the others by the boss or the zone, so sightings by different
-- players within SAME_DROP seconds in one zone count as one drop, under
-- the key that names it best. `from` as in Combined.
function KN:DropLines(recipeID)
    local lines, sightings = {}, {}
    local function add(who, at, drops)
        for key, d in pairs(drops or {}) do
            local line = lines[key]
            if not line or (line.from and (at > line._at or (at == line._at and who < line.from))) then
                local had = line
                line = { name = d.name or (had and had.name), zone = d.zone, subZone = d.subZone,
                         seen = d.seen, n = had and had.n or 0, from = who or nil, _at = at, key = key }
                lines[key] = line
            elseif not line.name then
                line.name = d.name
            end
            local times = DropTimes(d)
            for _, t in ipairs(times) do
                sightings[#sightings + 1] = { who = who, key = key, zone = d.zone, name = d.name, t = t,
                                              rank = KeyRank(key) }
            end
            -- yours from before times were kept still count
            if not who then line.n = line.n + math.max((d.n or 1) - #times, 0)
            elseif #times == 0 then line.n = line.n + 1 end
        end
    end
    local own = self:Get(recipeID)
    add(false, 0, own and own.drops)
    for peer, shared in pairs(addon.db.knowledgeShared or {}) do
        local p = shared.records and shared.records[recipeID]
        if p and p.drops then add(addon:ShortName(peer), p.at or 0, p.drops) end
    end
    if not next(lines) then return nil end

    -- best named first, so the others join it
    table.sort(sightings, function(a, b)
        if a.rank ~= b.rank then return a.rank < b.rank end
        if a.t ~= b.t then return a.t < b.t end
        if a.key ~= b.key then return a.key < b.key end
        return (a.who or "") < (b.who or "")
    end)
    local slots = {}   -- the drops so far, by time in SAME_DROP steps
    for _, s in ipairs(sightings) do
        local slot, best, bestGap = math.floor(s.t / SAME_DROP), nil, nil
        for i = slot - 1, slot + 1 do
            for _, d in ipairs(slots[i] or {}) do
                local gap = math.abs(d.t - s.t)
                if gap <= SAME_DROP and (d.zone or "") == (s.zone or "") and not d.who[s.who] and SameSource(d.key, s.key) then
                    if d.key ~= s.key then gap = gap + SAME_DROP end   -- its own key first
                    if not best or gap < bestGap then best, bestGap = d, gap end
                end
            end
        end
        if best then
            best.who[s.who] = true
            local line = lines[best.key]
            if not line.name then line.name = s.name end
        else
            slots[slot] = slots[slot] or {}
            table.insert(slots[slot], { t = s.t, key = s.key, zone = s.zone, who = { [s.who] = true } })
            lines[s.key].n = lines[s.key].n + 1
        end
    end

    -- a mob known by its NPC ID and as a boss is one line
    local order, byPlace, out = {}, {}, {}
    for _, line in pairs(lines) do
        if line.n > 0 then order[#order + 1] = line end
    end
    table.sort(order, function(a, b)
        local ar, br = KeyRank(a.key), KeyRank(b.key)
        if ar ~= br then return ar < br end
        return a.key < b.key
    end)
    for _, line in ipairs(order) do
        local place = line.name and (line.name .. "|" .. (line.zone or ""))
        local first = place and byPlace[place]
        if first then
            first.n = first.n + line.n
            if not line.from then first.from = nil end
        else
            if place then byPlace[place] = line end
            out[line.key] = line
        end
    end
    return out
end

-- The peers who shared seeing this recipe's item in their bags.
local function PeerItems(recipeID)
    local names
    for peer, shared in pairs(addon.db.knowledgeShared or {}) do
        local p = shared.records and shared.records[recipeID]
        if p and p.items then
            names = names or {}
            names[#names + 1] = addon:ShortName(peer)
        end
    end
    if names then table.sort(names) end
    return names
end

-- The recipe's sources as the Source line shows them: what this account
-- and its peers have seen first, then the data's own. Seen trainers fill in the data's
-- trainer source; a seen vendor stands in for the data's recipe item
-- ("Undetermined - Pattern: X"), and an item seen in your bags relabels
-- it "Recipe item". With faction, the other faction's NPCs are left out.
-- Returns the data's sources untouched when nothing was seen.
function KN:MergeSources(sources, recipeID, faction)
    local e = self:Get(recipeID)
    local trainers = Names(Combined(recipeID, "teachers"), faction)
    local vendors = Names(Combined(recipeID, "vendors"), faction)
    -- a mob serves no side: drops are never hidden by faction
    local drops = Names(self:DropLines(recipeID), nil, true)
    local inBags = (e and e.items and next(e.items) ~= nil) or PeerItems(recipeID) ~= nil
    if not (trainers or vendors or drops or inBags) then return sources end
    local out = {}
    if trainers then out[#out + 1] = { method = "trainer", detail = trainers } end
    if vendors then out[#out + 1] = { method = "vendor", detail = vendors } end
    if drops then out[#out + 1] = { method = "drop", detail = drops } end
    for _, s in ipairs(sources or {}) do
        if s.method == "trainer" then
            if not trainers then out[#out + 1] = s end
        elseif s.method == "undetermined" and (vendors or drops or inBags) then
            if not (vendors or drops) then
                out[#out + 1] = { method = "undetermined", label = "Recipe item", detail = s.detail }
            end
        else
            out[#out + 1] = s
        end
    end
    return out
end

-- "Shadowfang Keep, The Courtyard"; a subzone named like its zone is left
-- out. nil without a zone.
local function Where(npc)
    if not npc.zone or npc.zone == "" then return nil end
    if npc.subZone and npc.subZone ~= "" and npc.subZone ~= npc.zone then
        return npc.zone .. ", " .. npc.subZone
    end
    return npc.zone
end

-- "Mak - Thunder Bluff, Spirit Rise  (from Friend)": one tooltip line.
-- `unnamed`: a drop's mob may have no name, and its zone stands alone.
local function Place(npc, unnamed)
    local where = Where(npc) or ""
    local from = npc.from and ("  |cff888888(from " .. npc.from .. ")|r") or ""
    if unnamed and not npc.name and where ~= "" then return where .. from end
    return (npc.name or "?") .. (where ~= "" and (" - " .. where) or "") .. from
end

local function Money(copper)
    if not copper or copper <= 0 then return nil end
    if GetMoneyString then return GetMoneyString(copper) end
    return copper .. "c"
end

-- Every trainer and vendor seen for this recipe, one per line, for the
-- Source line's tooltip. nil when nothing was seen.
function KN:TooltipLines(recipeID, faction)
    local e = self:Get(recipeID)
    local lines = {}
    local place = Place
    local trainers = Sorted(Combined(recipeID, "teachers"), faction)
    if #trainers > 0 then
        lines[#lines + 1] = "|cff00ff00Trainers|r"
        for _, npc in ipairs(trainers) do lines[#lines + 1] = "  " .. place(npc) end
    end
    local vendors = Sorted(Combined(recipeID, "vendors"), faction)
    if #vendors > 0 then
        lines[#lines + 1] = "|cffffff00Vendors|r"
        for _, npc in ipairs(vendors) do
            local price = Money(npc.price)
            lines[#lines + 1] = "  " .. place(npc) .. (price and ("  " .. price) or "")
        end
    end
    local drops = Sorted(self:DropLines(recipeID), nil)
    if #drops > 0 then
        lines[#lines + 1] = "|cffff8800Drops|r"
        for _, npc in ipairs(drops) do
            local times = (npc.n or 1) > 1 and ("  |cff888888x" .. npc.n .. "|r") or ""
            lines[#lines + 1] = "  " .. place(npc, true) .. times
        end
    end
    if e and e.items and next(e.items) then
        lines[#lines + 1] = "|cff888888Recipe item seen in your bags|r"
    end
    local peers = PeerItems(recipeID)
    if peers then
        lines[#lines + 1] = "|cff888888Recipe item seen by " .. table.concat(peers, ", ") .. "|r"
    end
    if #lines == 0 then return nil end
    return lines
end

----------------------------------------------------------------------
-- Show everything or Learn as you go
----------------------------------------------------------------------

function KN:LearnAsYouGo()
    local st = addon.db and addon.db.settings
    return (st and st.foreverRecipes == "seen") or false
end

-- Has this recipe been seen at a trainer, a vendor or in the bags: by any
-- character, or with alts kept separate by `charKey` itself?
-- A peer's sighting counts for every one of your characters.
function KN:Seen(recipeID, charKey)
    local e = self:Get(recipeID)
    if e then
        if not addon.db.settings.foreverAltsSeparate then return true end
        local by = e.seenBy
        if not by or by["*"] or (charKey and by[charKey]) then return true end
    end
    for _, shared in pairs(addon.db.knowledgeShared or {}) do
        if shared.records and shared.records[recipeID] then return true end
    end
    return false
end

-- The unknown recipes the Missing list shows: all of them, or with Learn
-- as you go the ones seen. `unknown` is keyed by recipe name.
function KN:FilterUnknown(unknown, charKey)
    if not self:LearnAsYouGo() then return unknown end
    charKey = charKey or addon:PlayerKey()
    local out = {}
    for name, info in pairs(unknown) do
        if info.spellID and self:Seen(info.spellID, charKey) then out[name] = info end
    end
    return out
end

function KN:SetRecipeMode(mode)
    addon.db.settings.foreverRecipes = mode
    local tsf = addon.TradeSkillFrame
    if tsf and tsf.UpdateForeverSettings then tsf:UpdateForeverSettings() end
    if tsf and tsf.scrollBar then tsf:RefreshRecipeList() end
end

local PROMPT = "PROFBUDDY_FOREVER_RECIPES"

-- Asked once a session until the player picks. Escape leaves it unpicked
-- (Show everything meanwhile) and it asks again next session. The look
-- picker goes first: this waits until it closes (UI/Theme.lua).
function KN:AskRecipeMode()
    if self._asked or addon.db.settings.foreverRecipes ~= nil then return end
    if addon.Theme:LookPending() then
        self._recipeAfterLook = true
        return
    end
    self._asked = true
    if not StaticPopupDialogs[PROMPT] then
        StaticPopupDialogs[PROMPT] = {
            text = "How should ProfessionBuddy show recipes you haven't learned?\n\n"
                .. "Show everything: every recipe in the game. PB adds trainers, "
                .. "vendors, and learn levels as you play.\n\n"
                .. "Learn as you go: only recipes you've found at a trainer, a vendor, "
                .. "or as a recipe item in your bags. The list grows as you explore.\n\n"
                .. "You can change this later in Settings.",
            button1 = "Show everything",
            button2 = "Learn as you go",
            OnAccept = function() KN:SetRecipeMode("all") end,
            OnCancel = function() KN:SetRecipeMode("seen") end,
            OnEscape = function() end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
            preferredIndex = 3,
        }
    end
    StaticPopup_Show(PROMPT)
end

----------------------------------------------------------------------
-- Skinning loot learned as you skin (Phase 3b-3)
----------------------------------------------------------------------

-- WoW: Forever hands addons some values as secrets (in a dungeon, the
-- mob's GUID); comparing or parsing one is a Lua error.
local function IsSecret(v)
    return type(issecretvalue) == "function" and issecretvalue(v)
end

local function NpcIDOf(guid)
    if type(guid) ~= "string" or IsSecret(guid) then return nil end
    local kind, _, _, _, _, id = strsplit("-", guid)
    if kind ~= "Creature" then return nil end
    return tonumber(id)
end

-- Which node a Mining or Herbalism cast opens is what the game says the
-- cast was sent at (UNIT_SPELLCAST_SENT; m4ru checked an herb on Forever,
-- 2026-12-26). Never the cursor or the last tooltip: those named another
-- node once the cursor had moved on (Jaxyl, 2026-12-26). The event can
-- come more than once for a cast. No name, a secret or a node PB does not
-- know counts as unnamed.
function KN:OnNodeSent(target, castGUID, spellID)
    if IsSecret(spellID) then return end
    local prof = NODE_SPELLS[spellID]
    if not prof then return end
    local known = (prof == "Mining") and addon.MiningNodes or addon.HerbNodes
    local name = not IsSecret(target) and type(target) == "string" and known and known[target] and target
    local sent = self._sent
    if not sent or #sent >= MAX_SENT then sent = {}; self._sent = sent end
    sent[#sent + 1] = { name = name or false, prof = prof, at = GetTime(),
                        guid = not IsSecret(castGUID) and castGUID or nil }
end

-- The node those name for a `prof` cast starting now, or nil. Two that
-- disagree name none: no record is better than a wrong one.
function KN:SentNode(prof)
    local name
    for _, s in ipairs(self._sent or {}) do
        if s.prof == prof and GetTime() - s.at <= SENT_AGE then
            if not s.name or (name and s.name ~= name) then return nil end
            name = s.name
        end
    end
    return name
end

-- A failed cast names nothing: its own entries go, or all of them when the
-- game does not say which cast it was.
function KN:DropSent(castGUID)
    local left = {}
    for _, s in ipairs(castGUID and self._sent or {}) do
        if s.guid and s.guid ~= castGUID then left[#left + 1] = s end
    end
    self._sent = left
end

-- A Skinning cast: at its start the corpse is still under the cursor
-- (the fallback when the game cannot name a loot slot's source); when it
-- succeeds, the next loot window is the skin's.
function KN:OnSkinCast(phase, spellID, castGUID)
    if IsSecret(spellID) then return end
    local nodeProf = NODE_SPELLS[spellID]
    if not (GATHER_SPELLS[spellID] or nodeProf) then return end
    if IsSecret(castGUID) then castGUID = nil end
    if phase == "start" then
        local guid = UnitGUID("mouseover")
        self._skinGUID = (UnitIsDead("mouseover") and not IsSecret(guid)) and guid or nil
        self._skinStart = GetTime()
        self._skinProf = GATHER_SPELLS[spellID] or nodeProf
        self._skinNode = nodeProf and self:SentNode(nodeProf) or nil
        self._skinIsNode = nodeProf and true or nil
        self._skinCast, self._sent = castGUID, nil
    elseif phase == "done" then
        self._sent = nil
        -- its loot window already came, while the cast was under way
        local used = self._skinUsed
        self._skinUsed, self._skinStart = nil, nil
        if used and (GetTime() - used) <= SKIN_CAST_MAX then return end
        self._skinDone = GetTime()
    else
        self:DropSent(castGUID)
        -- a second click during the cast fails as a cast of its own: the
        -- one under way goes on
        if castGUID and self._skinCast and castGUID ~= self._skinCast then return end
        self._skinStart, self._skinGUID, self._skinNode, self._skinIsNode = nil, nil, nil, nil
    end
end

-- The NPC ID the loot window's items came from: the game's own answer for
-- the first item slot, else the corpse the cast started on.
local function LootSource(slots)
    if GetLootSourceInfo then
        for _, slot in ipairs(slots) do
            local id = NpcIDOf((GetLootSourceInfo(slot)))
            if id then return id end
        end
    end
    return NpcIDOf(KN._skinGUID)
end

----------------------------------------------------------------------
-- Recipe items in loot windows
----------------------------------------------------------------------

-- The first line of the game's tooltip for a unit GUID, or nil.
local function GuidName(guid)
    if not (C_TooltipInfo and C_TooltipInfo.GetHyperlink) then return nil end
    local ok, data = pcall(C_TooltipInfo.GetHyperlink, "unit:" .. guid)
    local line = ok and type(data) == "table" and type(data.lines) == "table" and data.lines[1]
    local text = type(line) == "table" and line.leftText
    if type(text) == "string" and not IsSecret(text) and text ~= "" and text ~= UNKNOWN
       and text ~= UNKNOWNOBJECT then return text end
    return nil
end

-- The name of the mob with this GUID: the game's own tooltip for it (no
-- target needed; m4ru checked on Forever 2026-11-27), else your target or
-- mouseover when it is that mob. nil when neither names it.
local function MobName(guid)
    local text = GuidName(guid)
    if text then return text end
    for _, unit in ipairs({ "target", "mouseover" }) do
        local g = UnitGUID(unit)
        if g and not IsSecret(g) and g == guid then
            local name = UnitName(unit)
            if type(name) == "string" and not IsSecret(name) and name ~= "" then return name end
        end
    end
    return nil
end

-- Every drop record, yours and peers', of a mob without a name, by NPC ID:
-- { [npcID] = { { drop record, your knowledge record or nil }, ... } }.
local function UnnamedDrops()
    local out = {}
    local function add(records, own)
        for _, e in pairs(records or {}) do
            for key, d in pairs(e.drops or {}) do
                if type(key) == "number" and not d.name then
                    out[key] = out[key] or {}
                    table.insert(out[key], { d, own and e or nil })
                end
            end
        end
    end
    add(addon.db.knowledge, true)
    for _, shared in pairs(addon.db.knowledgeShared or {}) do add(shared.records) end
    return out
end

-- Name the mobs recorded by NPC ID only. The game names one from its ID
-- alone, even a mob never met, but not always on the first ask and not in
-- a dungeon (m4ru 2026-12-29). One timer at a time; every pass uses up a
-- try of each mob it asks for, so it ends.
function KN:LookUpNames(wait)
    if self._nameTimer or not addon.db then return end
    self._nameTimer = true
    C_Timer.After(wait or NAME_WAIT, function()
        self._nameTimer = nil
        local ok, err = pcall(self.NamePass, self)
        if not ok then
            print("|cff00ccffProfessionBuddy:|r Mob name lookup failed: " .. tostring(err))
        end
    end)
end

function KN:NamePass()
    if IsInInstance and IsInInstance() then return end   -- again on leaving
    local unnamed = UnnamedDrops()
    if not next(unnamed) then return end
    if InCombatLockdown() then
        self._nameWaits = (self._nameWaits or 0) + 1
        if self._nameWaits <= MAX_NAME_WAITS then self:LookUpNames(NAME_COMBAT_WAIT) end
        return
    end
    self._nameTries, self._npcNames = self._nameTries or {}, self._npcNames or {}
    local asked, named, again = 0, false, false
    for id, list in pairs(unnamed) do
        local name, tries = self._npcNames[id], self._nameTries[id] or 0
        if not name and tries < NAME_TRIES then
            if asked < NAME_BATCH then
                asked = asked + 1
                self._nameTries[id] = tries + 1
                name = GuidName("Creature-0-1-1-1-" .. id .. "-0000000001")
                if not name and tries + 1 < NAME_TRIES then again = true end
            else
                again = true
            end
        end
        if name then
            self._npcNames[id], named = name, true
            for _, r in ipairs(list) do
                r[1].name = name
                if r[2] then r[2].at = time() end   -- so friends get the name
            end
        end
    end
    if again then self:LookUpNames() end
    local tsf = addon.TradeSkillFrame
    if named and tsf and tsf.frame and tsf.frame:IsShown() and tsf.RefreshDetailPanel then
        tsf:RefreshDetailPanel(true)
    end
end

-- Where slot `slot`'s item came from: the key to record it under and
-- what to record. A mob is keyed by its NPC ID; anything else (a chest,
-- a secret GUID in a dungeon, no answer) by the zone.
local function DropSource(slot, guid)
    local zone, subZone = GetRealZoneText(), GetSubZoneText()
    local npcID = NpcIDOf(guid)
    if npcID then
        return npcID, { name = MobName(guid), zone = zone, subZone = subZone }
    end
    return "z:" .. (zone or "?"), { zone = zone, subZone = subZone }
end

-- The recipe drops this account recorded, as text to copy and send in:
-- one block per recipe, one line per mob or zone. Peers' are left out.
function KN:DropsReport()
    local RDB = addon.RecipeDB
    local rows = {}
    for id, e in pairs(addon.db and addon.db.knowledge or {}) do
        if e.drops and next(e.drops) then
            local r = RDB and RDB.spellToRecipe and RDB.spellToRecipe[id]
            local lines = {}
            for key, d in pairs(e.drops) do
                local enc = type(key) == "string" and key:match("^e:(%d+)$")
                local who = type(key) == "number" and ((d.name or "?") .. " (NPC " .. key .. ")")
                    or enc and ((d.name or "?") .. " (boss encounter " .. enc .. ")")
                    or "no mob named"
                local where = Where(d) or "?"
                lines[#lines + 1] = "  " .. who .. ", " .. where .. ", x" .. (d.n or 1)
                    .. ", " .. date("%Y-%m-%d", d.seen or 0)
            end
            table.sort(lines)
            local item
            for _, d in pairs(e.drops) do item = item or d.itemID end
            rows[#rows + 1] = { (r and r.recipeName or "?") .. " (" .. (r and r.profName or "?")
                .. ", recipe " .. id .. ", item " .. tostring(item) .. ")", lines }
        end
    end
    table.sort(rows, function(a, b) return a[1] < b[1] end)
    local out = { "ProfessionBuddy " .. tostring(addon.version) .. " recipe drops (WoW: Forever)" }
    for _, row in ipairs(rows) do
        out[#out + 1] = row[1]
        for _, l in ipairs(row[2]) do out[#out + 1] = l end
    end
    if #rows == 0 then out[#out + 1] = "(none yet: PB records a recipe item when it is in a loot window)" end
    return table.concat(out, "\n")
end

-- The server's clock, the same for every player.
local function ServerTime()
    return GetServerTime and GetServerTime() or time()
end

-- Record recipe item `itemID` (`link`, teaching `recipes`) under drop
-- source `key`, and say so in chat the first time for that item and
-- source. `at` is the server time it dropped. Returns how many recipes
-- were recorded.
local function RecordDrop(recipes, itemID, link, key, src, at)
    local new = false
    for _, id in ipairs(recipes) do
        local e = Entry(id)
        e.drops = e.drops or {}
        local d = e.drops[key]
        if not d then
            d = { n = 0 }
            e.drops[key] = d
            new = true
        end
        d.name = src.name or d.name
        d.zone, d.subZone = src.zone, src.subZone
        d.times = DropTimes(d)
        d.times[#d.times + 1] = at
        while #d.times > MAX_DROP_TIMES do table.remove(d.times, 1) end
        d.itemID, d.seen, d.n = itemID, time(), d.n + 1
    end
    if new then
        local where = src.name and (src.name .. " (" .. (src.zone or "?") .. ")")
            or (src.zone or "an unknown place")
        print("|cff00ccffProfessionBuddy:|r Recorded: " .. link .. " drops from " .. where .. ".")
    end
    return #recipes
end

-- The item ID in an item link, or nil.
local function LinkItemID(link)
    return type(link) == "string" and not IsSecret(link)
        and tonumber(link:match("item:(%d+)")) or nil
end

-- Record every recipe item in the open loot window against the mob (or
-- zone) it came from. Returns how many recipes were recorded.
function KN:NoteLootRecipes()
    if not addon.db then return 0 end
    local index = self:TeachIndex()
    self._lootSeen = self._lootSeen or {}
    self._lootSeenN = self._lootSeenN or 0
    local recorded = 0
    for slot = 1, math.min(GetNumLootItems() or 0, MAX_LOOT_SLOTS) do
        local link = GetLootSlotLink(slot)
        local itemID = LinkItemID(link)
        local recipes = itemID and index[itemID]
        if recipes then
            -- a loot roll on this item is this window's: already recorded
            self._lootItemAt = self._lootItemAt or {}
            self._lootItemAt[itemID] = GetTime()
        end
        local guid = recipes and GetLootSourceInfo and GetLootSourceInfo(slot)
        if type(guid) ~= "string" or IsSecret(guid) then guid = nil end
        local once = guid and (guid .. "|" .. itemID)
        if recipes and not (once and self._lootSeen[once]) then
            if once then
                -- the same corpse looted again counts once
                self._lootSeenN = self._lootSeenN + 1
                if self._lootSeenN > MAX_LOOT_REMEMBERED then
                    self._lootSeen, self._lootSeenN = {}, 1
                end
                self._lootSeen[once] = true
            end
            local key, src = DropSource(slot, guid)
            recorded = recorded + RecordDrop(recipes, itemID, link, key, src, ServerTime())
        end
    end
    if recorded > 0 then self:LookUpNames() end
    return recorded
end

----------------------------------------------------------------------
-- Recipe items in loot rolls
----------------------------------------------------------------------

-- A roll starts on an item in a group (Group Loot, Need Before Greed):
-- every player who can roll gets it, whoever opened the corpse. The roll
-- names no mob, so a recipe item's roll waits for the roll to end; the
-- loot history (LOOT_HISTORY_UPDATE_DROP, NoteRollBoss) may name its boss
-- meanwhile. Returns true when the roll is a recipe item's.
function KN:NoteRollStart(rollID, rollTime)
    if not addon.db or type(rollID) ~= "number" or IsSecret(rollID) then return false end
    if not GetLootRollItemLink then return false end
    local link = GetLootRollItemLink(rollID)
    local itemID = LinkItemID(link)
    local recipes = itemID and self:TeachIndex()[itemID]
    if not recipes then return false end
    self._rolls = self._rolls or {}
    self._rollsN = self._rollsN or 0
    if self._rolls[rollID] or self._rollsN >= MAX_ROLLS_PENDING then return false end
    self._rolls[rollID] = { itemID = itemID, link = link, recipes = recipes, at = GetTime(),
                            t = ServerTime(), zone = GetRealZoneText(), subZone = GetSubZoneText() }
    self._rollsN = self._rollsN + 1
    -- the roll's time is in milliseconds; a number this small is seconds
    local wait = (type(rollTime) == "number" and not IsSecret(rollTime)) and rollTime or 0
    if wait > 1000 then wait = wait / 1000 end
    wait = math.min(math.max(wait, ROLL_WAIT_MIN), ROLL_WAIT_MAX)
    C_Timer.After(wait, function()
        local ok, err = pcall(self.FinishRoll, self, rollID)
        if not ok then
            print("|cff00ccffProfessionBuddy:|r Recipe roll record failed: " .. tostring(err))
        end
    end)
    return true
end

-- The loot history names the boss a rolled item dropped from. Give its
-- name to the oldest waiting roll on that item that has none yet.
function KN:NoteRollBoss(encounterID, lootListKey)
    if not (self._rolls and next(self._rolls)) then return false end
    if type(encounterID) ~= "number" or IsSecret(encounterID) then return false end
    local H = C_LootHistory
    if not (H and H.GetSortedInfoForDrop and H.GetInfoForEncounter) then return false end
    local drop = H.GetSortedInfoForDrop(encounterID, lootListKey)
    local itemID = type(drop) == "table" and LinkItemID(drop.itemHyperlink)
    if not itemID then return false end
    local enc = H.GetInfoForEncounter(encounterID)
    local name = type(enc) == "table" and enc.encounterName
    if type(name) ~= "string" or IsSecret(name) or name == "" then return false end
    local pick
    for _, r in pairs(self._rolls) do
        if r.itemID == itemID and not r.encounterID and (not pick or r.at < pick.at) then pick = r end
    end
    if not pick then return false end
    pick.encounterID, pick.boss = encounterID, name
    return true
end

-- The roll is over: record it under its boss, else its zone, unless your
-- own loot window had the item (that window recorded it, by its mob).
-- Returns how many recipes were recorded.
function KN:FinishRoll(rollID)
    local r = self._rolls and self._rolls[rollID]
    if not r then return 0 end
    self._rolls[rollID] = nil
    self._rollsN = math.max((self._rollsN or 1) - 1, 0)
    local own = self._lootItemAt and self._lootItemAt[r.itemID]
    if own and own >= r.at - ROLL_OWN_WINDOW then return 0 end
    local key, src
    if r.encounterID then
        key, src = "e:" .. r.encounterID, { name = r.boss, zone = r.zone, subZone = r.subZone }
    else
        key, src = "z:" .. (r.zone or "?"), { zone = r.zone, subZone = r.subZone }
    end
    return RecordDrop(r.recipes, r.itemID, r.link, key, src, r.t)
end

function KN:OnLootOpened()
    local now, done, start = GetTime(), self._skinDone, self._skinStart
    local afterCast = done and (now - done) <= SKIN_LOOT_WINDOW
    local duringCast = start and (now - start) <= SKIN_CAST_MAX
    if not (afterCast or duringCast) then return end
    if not afterCast then self._skinUsed = now end
    self._skinDone, self._skinStart = nil, nil
    local items, slots = {}, {}
    for slot = 1, (GetNumLootItems() or 0) do
        local link = GetLootSlotLink(slot)
        if type(link) == "string" and not IsSecret(link) then
            local itemID = tonumber(link:match("item:(%d+)"))
            local _, name, qty, _, quality = GetLootSlotInfo(slot)
            if IsSecret(name) then name = nil end
            if IsSecret(qty) then qty = nil end
            if IsSecret(quality) then quality = nil end
            if itemID then
                items[#items + 1] = { itemID, tonumber(qty) or 1, name, quality }
                slots[#slots + 1] = slot
            end
        end
    end
    local prof, node = self._skinProf or "Skinning", self._skinNode
    self._skinProf, self._skinNode = nil, nil
    if node then
        self._skinGUID, self._skinIsNode = nil, nil
        if #items > 0 then self:RecordNode(node, prof, items) end
        return
    end
    if self._skinIsNode then
        -- a node PB could not name (in combat, or one it does not know)
        self._skinIsNode, self._skinGUID = nil, nil
        return
    end
    local npcID = LootSource(slots)
    self._skinGUID = nil
    if not npcID then return end
    if prof == "Skinning" then
        if #items > 0 then self:RecordSkin(npcID, items) end
    else
        -- a mob you mined, gathered herbs from or salvaged: remembered so
        -- its live tooltip names that profession (no list has these mobs)
        addon.db.gatheredMobs = addon.db.gatheredMobs or {}
        addon.db.gatheredMobs[npcID] = prof
    end
end

-- One gather from `key` in the table `within`[storeName] that yielded
-- `items`: { { itemID, quantity, name, quality }, ... }. An item in two
-- slots counts once, with both stacks.
local function RecordLoot(within, storeName, key, items)
    within[storeName] = within[storeName] or {}
    local rec = within[storeName][key]
    if not rec then
        rec = { n = 0, items = {}, seenBy = {} }
        within[storeName][key] = rec
    end
    local got = {}
    for _, it in ipairs(items) do
        local id, qty = it[1], it[2]
        got[id] = got[id] or { qty = 0 }
        got[id].qty = got[id].qty + qty
        got[id].name, got[id].q = it[3] or got[id].name, it[4] or got[id].q
    end
    rec.n = rec.n + 1
    for id, g in pairs(got) do
        local e = rec.items[id]
        if not e then
            e = { c = 0, min = g.qty, max = g.qty }
            rec.items[id] = e
        end
        e.c = e.c + 1
        if g.qty < e.min then e.min = g.qty end
        if g.qty > e.max then e.max = g.qty end
        e.name, e.q = g.name or e.name, g.q or e.q
    end
    rec.seenBy[addon:PlayerKey()] = true
    rec.at = time()
    return rec
end

-- One skin of `npcID`.
function KN:RecordSkin(npcID, items)
    RecordLoot(addon.db, "skinLoot", npcID, items)
end

-- One gather from the ore vein or herb named `name` (Phase 3b-4).
function KN:RecordNode(name, prof, items)
    RecordLoot(addon.db, "nodeLoot", name, items).prof = prof
end

----------------------------------------------------------------------
-- Disenchant results learned as you disenchant (2.3.0). Kept per item, in
-- db.disenchants.normal, or .boosted when an Arcane Salvager's buff was up;
-- the tooltip adds up every item of one disenchant group.
----------------------------------------------------------------------

-- Is the Arcane Salvager buff on you? nil when the game will not say: it
-- hides auras in combat and some fights, and then answers as if you had
-- none.
function KN:SalvagerBuff()
    local get = C_UnitAuras and C_UnitAuras.GetPlayerAuraBySpellID
    if not get then return nil end
    local hidden = C_Secrets and C_Secrets.ShouldSpellAuraBeSecret
    if hidden then
        local ok, secret = pcall(hidden, SALVAGER_BUFF)
        if not ok or IsSecret(secret) or secret then return nil end
    elseif InCombatLockdown() then
        return nil
    end
    local ok, aura = pcall(get, SALVAGER_BUFF)
    if not ok or IsSecret(aura) then return nil end
    return aura ~= nil
end

-- A Disenchant succeeded: the next loot window is its result.
function KN:OnDisenchantCast(spellID)
    if IsSecret(spellID) or spellID ~= DISENCHANT_SPELL then return end
    self._deCast = { at = GetTime(), boosted = self:SalvagerBuff() }
end

-- The loot window after a Disenchant. LOOT_READY and LOOT_OPENED both come
-- here, more than once for one window: the first that can be read counts
-- and ends the wait. Nothing is saved when the buff could not be read: a
-- result under the wrong kind is worse than none.
function KN:NoteDisenchant()
    local cast = self._deCast
    if not cast then return end
    if cast.boosted == nil or GetTime() - cast.at > SKIN_LOOT_WINDOW then
        self._deCast = nil
        return
    end
    local slots = GetNumLootItems() or 0
    if slots < 1 or slots > MAX_LOOT_SLOTS then return end
    local from, items = nil, {}
    for slot = 1, slots do
        local guid = GetLootSourceInfo(slot)
        local link = GetLootSlotLink(slot)
        local _, name, qty, _, quality = GetLootSlotInfo(slot)
        -- a disenchanted item is the source of its own materials
        if type(guid) ~= "string" or IsSecret(guid) or not guid:find("^Item%-")
           or (from and guid ~= from) then return end
        if type(link) ~= "string" or IsSecret(link) or IsSecret(qty) or not tonumber(qty) then return end
        local matID = tonumber(link:match("item:(%d+)"))
        if not matID then return end
        if IsSecret(name) then name = nil end
        if IsSecret(quality) then quality = nil end
        from = guid
        items[#items + 1] = { matID, tonumber(qty), name, quality }
    end
    local itemID = C_Item.GetItemIDByGUID(from)
    if IsSecret(itemID) or not itemID then return end
    self._deCast = nil
    if from == self._deLast then return end
    self._deLast = from
    addon.db.disenchants = addon.db.disenchants or {}
    RecordLoot(addon.db.disenchants, cast.boosted and "boosted" or "normal", itemID, items)
    self._deSums = nil
end

----------------------------------------------------------------------
-- Ore vein and herb records that look wrong (2.2.11)
----------------------------------------------------------------------

-- An item that is another node's main item (the first row of its list in
-- Data/Forever/Gather.lua) and is not in this node's own list. Until
-- 2.2.11 PB could take one node for another, so such a record is suspect.
-- Since the 2026-12-17 Forever hotfix these herbs can also hold a bonus
-- Black Lotus, so it is a real find there
local LOTUS = 13468
local LOTUS_HERBS = {
    ["Gromsblood"] = true, ["Golden Sansam"] = true, ["Dreamfoil"] = true,
    ["Mountain Silversage"] = true, ["Plaguebloom"] = true, ["Icecap"] = true,
}

function KN:IsSuspect(node, itemID)
    if itemID == LOTUS and LOTUS_HERBS[node] then return false end
    if not self._mainItems then
        self._mainItems = {}
        for _, idx in pairs(addon.NodeLoot or {}) do
            local list = addon.NodeLootTables[idx]
            if list and list[1] then self._mainItems[list[1][1]] = true end
        end
    end
    local idx = addon.NodeLoot and addon.NodeLoot[node]
    local list = idx and addon.NodeLootTables[idx]
    if not (list and self._mainItems[itemID]) then return false end
    for _, row in ipairs(list) do
        if row[1] == itemID then return false end
    end
    return true
end

-- A gather count without `wrong` gathers, never under what is left
local function CountLess(n, wrong, items)
    local most = 0
    for _, e in pairs(items) do most = math.max(most, e.c or 0) end
    return math.max((n or 0) - wrong, most)
end

-- The record `rec` of `node` as PB uses it: without its suspect items and
-- the gathers they came from, except the ones the player kept (yours) or
-- chose to see (`shown`, a friend's). `rec` itself is never changed. nil
-- when nothing is left.
local function Trusted(node, rec, shown)
    local items, wrong, any = {}, 0, false
    for id, e in pairs(rec.items or {}) do
        if KN:IsSuspect(node, id) and not (e.kept or (shown and shown[id])) then
            wrong, any = wrong + (e.c or 0), true
        else
            items[id] = e
        end
    end
    if not any then return rec end
    local n = CountLess(rec.n, wrong, items)
    if n <= 0 then return nil end
    return { n = n, items = items, at = rec.at, prof = rec.prof }
end

-- Every suspect record: yours not decided on, and all of your friends'
-- with hidden = whether PB leaves it out. Rows { node, itemID, name, c,
-- min, max, peer, hidden }, by friend, node and item.
function KN:SuspectLoot()
    local getInfo = GetItemInfo or (C_Item and C_Item.GetItemInfo)
    local own, friends = {}, {}
    local function collect(out, store, peer, shown)
        for node, rec in pairs(store or {}) do
            for id, e in pairs(rec.items or {}) do
                if self:IsSuspect(node, id) and not e.kept then
                    local meta = addon.NodeItems and addon.NodeItems[id]
                    out[#out + 1] = { node = node, itemID = id, c = e.c or 0, min = e.min, max = e.max, peer = peer,
                                      name = (getInfo and getInfo(id)) or (meta and meta[1]) or e.name or ("item:" .. id),
                                      hidden = not (shown and shown[node] and shown[node][id]) }
                end
            end
        end
    end
    collect(own, addon.db.nodeLoot)
    for peer, shared in pairs(addon.db.knowledgeShared or {}) do
        collect(friends, shared.nodeLoot, peer, shared.nodeShown)
    end
    local function order(a, b)
        if a.peer ~= b.peer then return a.peer < b.peer end
        if a.node ~= b.node then return a.node < b.node end
        return a.itemID < b.itemID
    end
    table.sort(own, order)
    table.sort(friends, order)
    return own, friends
end

-- The player's choices for SuspectLoot's rows. Yours: ticked = removed
-- with its gathers, unticked = kept for good; either way the record counts
-- as new, so friends get it again. A friend's: ticked = hidden, unticked =
-- shown. Returns how many were removed, kept and changed (friends').
function KN:DecideSuspects(own, friends)
    local removed, kept, changed = 0, 0, 0
    for _, r in ipairs(own) do
        local rec = addon.db.nodeLoot and addon.db.nodeLoot[r.node]
        local e = rec and rec.items[r.itemID]
        if e then
            if r.ticked then
                rec.items[r.itemID] = nil
                rec.n = CountLess(rec.n, e.c or 0, rec.items)
                removed = removed + 1
            else
                e.kept = true
                kept = kept + 1
            end
            rec.at = time()
            if rec.n <= 0 then addon.db.nodeLoot[r.node] = nil end
        end
    end
    for _, r in ipairs(friends) do
        local shared = addon.db.knowledgeShared and addon.db.knowledgeShared[r.peer]
        if shared and r.ticked ~= r.hidden then
            shared.nodeShown = shared.nodeShown or {}
            local shown = shared.nodeShown[r.node] or {}
            shared.nodeShown[r.node] = shown
            shown[r.itemID] = not r.ticked or nil
            changed = changed + 1
        end
    end
    return removed, kept, changed
end

-- Loot records added up: how many gathers, and one row per item, most
-- frequent first (the shape LearnedLoot describes).
local function SumLoot(recs)
    local n, byItem = 0, {}
    for _, r in ipairs(recs) do
        n = n + (r.n or 0)
        for id, e in pairs(r.items or {}) do
            local b = byItem[id]
            if not b then
                b = { c = 0, min = e.min, max = e.max }
                byItem[id] = b
            end
            b.c = b.c + (e.c or 0)
            if e.min and (not b.min or e.min < b.min) then b.min = e.min end
            if e.max and (not b.max or e.max > b.max) then b.max = e.max end
            b.name, b.q = b.name or e.name, b.q or e.q
        end
    end
    local rows = {}
    for id, b in pairs(byItem) do
        local pct = math.floor(math.min(b.c, n) * 100 / n + 0.5)
        rows[#rows + 1] = { id, math.max(pct, 1), b.min or 1, b.max or 1, name = b.name, q = b.q, c = b.c }
    end
    table.sort(rows, function(a, b)
        if a.c ~= b.c then return a.c > b.c end
        return a[1] < b[1]
    end)
    return n, rows
end

-- What skinning `npcID` yields, from your skins and peers' together, once
-- there are LEARNED_MIN of them: n, then one row per item, most frequent
-- first, in the Classic list's shape ({ itemID, pct, min, max }) plus
-- name and q (quality) from the loot window when known. nil below that.
-- With kind "node", the same for the ore vein or herb named `npcID`
-- (nodeLoot, and peers' nodeLoot).
function KN:LearnedLoot(npcID, kind)
    if not npcID then return nil end
    local ownStore, sharedField = "skinLoot", "loot"
    if kind == "node" then ownStore, sharedField = "nodeLoot", "nodeLoot" end
    local recs = {}
    local own = addon.db and addon.db[ownStore] and addon.db[ownStore][npcID]
    if own and kind == "node" then own = Trusted(npcID, own) end
    if own then recs[#recs + 1] = own end
    for _, shared in pairs(addon.db and addon.db.knowledgeShared or {}) do
        local p = shared[sharedField] and shared[sharedField][npcID]
        if p and kind == "node" then p = Trusted(npcID, p, shared.nodeShown and shared.nodeShown[npcID]) end
        if p then recs[#recs + 1] = p end
    end
    local n, rows = SumLoot(recs)
    if n < LEARNED_MIN then return nil end
    return n, rows
end

-- What disenchanting `itemID` gave, yours and friends' together, for one
-- `kind` ("normal" or "boosted"): how many, and rows as LearnedLoot. Every
-- item of its disenchant `group` counts; an item in no group is on its own.
-- Added up once, then kept until a record changes (_deSums = nil).
function KN:LearnedDisenchant(itemID, group, kind)
    self._deSums = self._deSums or {}
    local sums = self._deSums[kind]
    if not sums then
        sums = {}
        self._deSums[kind] = sums
        local function add(all)
            for id, rec in pairs(all and all[kind] or {}) do
                local key = addon.TradeSkillFrame:DisenchantGroup(id) or id
                sums[key] = sums[key] or { recs = {} }
                table.insert(sums[key].recs, rec)
            end
        end
        add(addon.db.disenchants)
        for _, shared in pairs(addon.db.knowledgeShared or {}) do add(shared.disenchants) end
    end
    local sum = sums[group or itemID]
    if not sum then return 0, {} end
    if not sum.n then sum.n, sum.rows = SumLoot(sum.recs) end
    return sum.n, sum.rows
end

-- What the tooltip's "Disenchants into" shows for an item: { head, note,
-- rows }, or nil for nothing. A row is { itemID, pct, min, max, name, q };
-- pct false = not seen yet, nil = no chance shown. `group` is the item's
-- disenchant group or nil, `estimate` whether Forever's tables placed it.
--   Under DISENCHANT_MIN: the Classic list. From there on: what was seen,
-- and the list's other materials as not seen yet, because a rare shard is
-- often missing from 25 disenchants.
--   With the Arcane Salvager buff up: the boosted results, once there are
-- enough. Until then the normal ones with 1 more at the top of dust and
-- essence, an estimate from player reports: the game data has no number.
--   An item in no group: what was seen, without chances until there are
-- enough.
function KN:DisenchantView(itemID, group, estimate)
    local on = self:SalvagerBuff() == true
    local n, seen = self:LearnedDisenchant(itemID, group, on and "boosted" or "normal")
    local note = on and "Arcane Salvager" or nil
    local raise = false
    if on and n < DISENCHANT_MIN then
        local nN, seenN = self:LearnedDisenchant(itemID, group, "normal")
        if group or nN >= DISENCHANT_MIN then
            n, seen, raise, note = nN, seenN, true, "Arcane Salvager, estimate"
        elseif n == 0 then
            n, seen, note = nN, seenN, nil
        end
    end
    local enough = n >= DISENCHANT_MIN
    local rows, have = {}, {}
    if enough or not group then
        if n == 0 then return nil end
        for _, r in ipairs(seen) do
            have[r[1]] = true
            rows[#rows + 1] = { r[1], enough and r[2] or nil, r[3], r[4], name = r.name, q = r.q }
        end
    end
    for _, r in ipairs(group and group.loot or {}) do
        if not have[r[1]] then rows[#rows + 1] = { r[1], not enough and r[2], r[3], r[4] } end
    end
    local mats = addon.Disenchant and addon.Disenchant.materials or {}
    for _, r in ipairs(rows) do
        local q = mats[r[1]] and mats[r[1]][2] or r.q
        r.q = q
        -- dust is common and essence uncommon; shards and crystals are not
        if raise and q and q <= 2 then r[4] = r[4] + 1 end
    end
    local head
    if group and not enough then
        head = "Disenchants into (" .. (addon.SkinLootSource or "Classic") .. " data):"
        note = note or (estimate and "estimate") or nil
    else
        head = "Disenchants into (seen " .. n .. (n == 1 and " time):" or " times):")
    end
    return { head = head, note = note, rows = rows }
end

-- The gathering profession a mob is known for from play, or nil: one you
-- or a friend skinned (skinLoot), or one you mined, gathered herbs from
-- or salvaged (gatheredMobs). Fills in the live tooltip where the Classic
-- list has no entry for the mob.
function KN:GatheredProf(npcID)
    if not (npcID and addon.db) then return nil end
    local own = addon.db.skinLoot and addon.db.skinLoot[npcID]
    if own and (own.n or 0) > 0 then return "Skinning" end
    for _, shared in pairs(addon.db.knowledgeShared or {}) do
        local p = shared.loot and shared.loot[npcID]
        if p and (p.n or 0) > 0 then return "Skinning" end
    end
    return addon.db.gatheredMobs and addon.db.gatheredMobs[npcID] or nil
end

----------------------------------------------------------------------
-- Sharing (Phase 4e). Comm.lua carries it: KNOW_REQ asks, KNOW_DATA
-- answers. What we send is our own records only, never what peers shared.
----------------------------------------------------------------------

-- A peer who has not exchanged with us for this long is dropped, unless
-- they are a contact (a contact goes when removed; Comm:ForgetPeer).
local SHARED_TTL = 30 * 86400
local MAX_SHARED_PEERS = 100

-- The newest record a peer already sent us, so they send only newer ones.
function KN:SharedSince(peer)
    local shared = addon.db.knowledgeShared and addon.db.knowledgeShared[peer]
    return shared and shared.since or 0
end

-- Every profession any of our own characters has.
function KN:OurProfessions()
    local out, seen = {}, {}
    for _, char in pairs(addon.db.characters or {}) do
        if not char.isRemote then
            for prof in pairs(char.professions or {}) do
                if not seen[prof] then seen[prof] = true; out[#out + 1] = prof end
            end
        end
    end
    table.sort(out)
    return out
end

-- What to ask `peer` for (Phase 3b-3): the professions that peer has
-- (from their synced record) and then ours, so viewing a friend's
-- profession shows the trainers they saw; whether we want their skinning
-- loot; and `since`, the newest record they sent us. A profession or the
-- loot (skinning, nodes since 3b-4, or trainer ranks, recipe drops and
-- disenchants since 2.3.0) we have not asked them for before resets `since`
-- to 0, or their older records for it would never come.
function KN:RequestFor(peer)
    local profs, seen = {}, {}
    local function add(prof)
        if not seen[prof] then seen[prof] = true; profs[#profs + 1] = prof end
    end
    local theirs = {}
    local char = addon.db.characters and addon.db.characters[peer]
    for prof in pairs(char and char.isRemote and char.professions or {}) do
        theirs[#theirs + 1] = prof
    end
    table.sort(theirs)
    for _, prof in ipairs(theirs) do add(prof) end
    for _, prof in ipairs(self:OurProfessions()) do add(prof) end
    local shared = addon.db.knowledgeShared and addon.db.knowledgeShared[peer]
    local since = shared and shared.since or 0
    if not (shared and shared.asked and shared.askedLoot and shared.askedNodes
            and shared.askedRanks and shared.askedDrops and shared.askedDisenchants) then
        since = 0
    else
        for _, prof in ipairs(profs) do
            if not shared.asked[prof] then since = 0; break end
        end
    end
    return since, profs
end

-- Our records for `profs` (a set of profession names) written after
-- `since`, in the compact wire shape: NPCs once in `npcs`, referenced by
-- index from each recipe. `at` is the newest record sent. With maxMobs,
-- also our skinning loot (Phase 3b-3), at most maxItems items a mob, the
-- most frequent first; with maxNodes, our ore vein and herb loot (3b-4).
--   { at, npcs = { { npcID, name, zone, subZone, faction } },
--     r = { [recipeID] = { a = at, l = learnLevel, t = { npc index },
--                          v = { { npc index, itemID, price } }, i = true,
--                          d = { { NPC ID, "e:<encounterID>" or "z", name,
--                                  zone, subZone, itemID, { times } } } } },
--     s = { [npcID] = { a = at, n = skins, i = { { itemID, c, min, max } } } },
--     g = { [node name] = { a = at, n = gathers, p = prof, i = { ... } } },
--     k = { [rank spell ID] = { a = at, l = skill, v = level, t = { npc index } } },
--     d = { { itemID, at, disenchants, 1 if boosted else 0,
--             material, c, min, max, ... } } }
-- k only with maxRankNpcs, at most that many trainers a rank. d only with
-- `drops` = { max rows, perRecipe rows, times a row }, newest first; a
-- record with nothing but drops is left out without it. The top d only with
-- `disenchants` = { max rows, mats a row }, the most disenchanted first.
function KN:BuildShare(since, profs, maxRecipes, maxPerRecipe, maxMobs, maxItems, maxNodes, maxRankNpcs, drops, disenchants)
    local RDB = addon.RecipeDB
    local npcs, index, r, newest, n = {}, {}, {}, since, 0
    local function ref(key, npc)
        local k = tostring(key)
        if not index[k] then
            npcs[#npcs + 1] = { type(key) == "number" and key or nil, npc.name, npc.zone,
                                npc.subZone, npc.faction }
            index[k] = #npcs
        end
        return index[k]
    end
    local dropRows = 0
    local function dropsOf(e)
        local list, rows = {}, {}
        for key, d in pairs(e.drops) do list[#list + 1] = { key, d } end
        table.sort(list, function(a, b)
            local as, bs = a[2].seen or 0, b[2].seen or 0
            if as ~= bs then return as > bs end
            return tostring(a[1]) < tostring(b[1])
        end)
        for i = 1, math.min(#list, drops.perRecipe) do
            if dropRows >= drops.max then break end
            dropRows = dropRows + 1
            local key, d = list[i][1], list[i][2]
            local all, times = DropTimes(d), {}
            for t = math.max(#all - drops.times + 1, 1), #all do times[#times + 1] = all[t] end
            rows[#rows + 1] = { KeyRank(key) == 3 and "z" or key, d.name or "", d.zone or "", d.subZone or "",
                                d.itemID or 0, times }
        end
        return rows[1] and rows or nil
    end
    for id, e in pairs(addon.db.knowledge or {}) do
        local recipe = RDB and RDB.spellToRecipe[id]
        local at = e.at or 1
        local any = e.learnLevel or e.teachers or e.vendors or e.items
                    or (drops and e.drops and next(e.drops))
        if recipe and profs[recipe.profName] and at > since and any then
            n = n + 1
            if n > maxRecipes then break end
            local out = { a = at, l = e.learnLevel }
            for key, t in pairs(e.teachers or {}) do
                out.t = out.t or {}
                if #out.t < maxPerRecipe then out.t[#out.t + 1] = ref(key, t) end
            end
            for key, v in pairs(e.vendors or {}) do
                out.v = out.v or {}
                if #out.v < maxPerRecipe then out.v[#out.v + 1] = { ref(key, v), v.itemID, v.price } end
            end
            if e.items and next(e.items) then out.i = true end
            if drops and e.drops then out.d = dropsOf(e) end
            r[id] = out
            if at > newest then newest = at end
        end
    end
    local share = { at = newest, npcs = npcs, r = r }
    -- one store's records written after `since`, in the wire shape
    local function lootOf(store, max, withProf)
        local loot, m = {}, 0
        for key, rec in pairs(store or {}) do
            local at = rec.at or 1
            if withProf then rec = Trusted(key, rec) end
            if rec and at > since and (rec.n or 0) > 0 then
                m = m + 1
                if m > max then break end
                local items = {}
                for itemID, e in pairs(rec.items or {}) do
                    items[#items + 1] = { itemID, e.c, e.min, e.max }
                end
                table.sort(items, function(a, b)
                    if a[2] ~= b[2] then return a[2] > b[2] end
                    return a[1] < b[1]
                end)
                for i = #items, maxItems + 1, -1 do items[i] = nil end
                loot[key] = { a = at, n = rec.n, i = items, p = withProf and rec.prof or nil }
                if at > share.at then share.at = at end
            end
        end
        return loot
    end
    if maxMobs then share.s = lootOf(addon.db.skinLoot, maxMobs) end
    if maxNodes then share.g = lootOf(addon.db.nodeLoot, maxNodes, true) end
    if maxRankNpcs then
        share.k = {}
        for id, e in pairs(addon.db.trainerRanks or {}) do
            local prof, at = RankOf(id), e.at or 1
            if prof and profs[prof] and at > since and e.skill and next(e.teachers or {}) then
                local out = { a = at, l = e.skill, v = e.level, t = {} }
                for key, npc in pairs(e.teachers) do
                    if #out.t < maxRankNpcs then out.t[#out.t + 1] = ref(key, npc) end
                end
                share.k[id] = out
                if at > share.at then share.at = at end
            end
        end
    end
    if disenchants then
        local list = {}
        for i, kind in ipairs({ "normal", "boosted" }) do
            for itemID, rec in pairs(addon.db.disenchants and addon.db.disenchants[kind] or {}) do
                if (rec.at or 1) > since and (rec.n or 0) > 0 then
                    list[#list + 1] = { itemID, rec.at or 1, rec.n, i - 1, rec = rec }
                end
            end
        end
        table.sort(list, function(a, b)
            if a[3] ~= b[3] then return a[3] > b[3] end
            if a[1] ~= b[1] then return a[1] < b[1] end
            return a[4] < b[4]
        end)
        share.d = {}
        for i = 1, math.min(#list, disenchants.max) do
            local row = list[i]
            local _, mats = SumLoot({ row.rec })
            row.rec = nil
            for m = 1, math.min(#mats, disenchants.mats) do
                local r = mats[m]
                for _, v in ipairs({ r[1], r.c, r[3], r[4] }) do row[#row + 1] = v end
            end
            share.d[i] = row
            if row[2] > share.at then share.at = row[2] end
        end
    end
    return share
end

-- A sanitized KNOW_DATA (Comm:SanitizeKnowledge) from `peer`. `asked`,
-- what our request named: { profs = { name, ... }, loot = true when the
-- peer can send skinning loot, nodes = true when it can send node loot,
-- ranks = true when it can send trainer ranks, drops = true when it can
-- send recipe drops, disenchants = true when it can send those }.
function KN:StoreShared(peer, clean, asked)
    addon.db.knowledgeShared = addon.db.knowledgeShared or {}
    local all = addon.db.knowledgeShared
    local shared = all[peer] or { records = {}, since = 0 }
    all[peer] = shared
    for id, rec in pairs(clean.records) do shared.records[id] = rec end
    if clean.loot then
        shared.loot = shared.loot or {}
        for npcID, rec in pairs(clean.loot) do shared.loot[npcID] = rec end
    end
    if clean.nodeLoot then
        shared.nodeLoot = shared.nodeLoot or {}
        for name, rec in pairs(clean.nodeLoot) do shared.nodeLoot[name] = rec end
    end
    if clean.ranks then
        shared.ranks = shared.ranks or {}
        for id, rec in pairs(clean.ranks) do shared.ranks[id] = rec end
    end
    for kind, recs in pairs(clean.disenchants or {}) do
        shared.disenchants = shared.disenchants or {}
        shared.disenchants[kind] = shared.disenchants[kind] or {}
        for itemID, rec in pairs(recs) do shared.disenchants[kind][itemID] = rec end
    end
    self._deSums = nil
    if asked then
        shared.asked = {}
        for _, prof in ipairs(asked.profs or {}) do shared.asked[prof] = true end
        shared.askedLoot = asked.loot or nil
        shared.askedNodes = asked.nodes or nil
        shared.askedRanks = asked.ranks or nil
        shared.askedDrops = asked.drops or nil
        shared.askedDisenchants = asked.disenchants or nil
    end
    shared.at = time()
    if (clean.at or 0) > (shared.since or 0) then shared.since = clean.at end
    self:PrunePeers()
    self:LookUpNames()
end

function KN:ForgetPeer(peer)
    if addon.db and addon.db.knowledgeShared then addon.db.knowledgeShared[peer] = nil end
    self._deSums = nil
end

-- Drop peers past SHARED_TTL (contacts excepted), then the oldest beyond
-- MAX_SHARED_PEERS.
function KN:PrunePeers()
    local all = addon.db and addon.db.knowledgeShared
    if not all then return end
    self._deSums = nil
    local now, contacts, kept = time(), addon.db.contacts or {}, {}
    for peer, shared in pairs(all) do
        if not contacts[peer] and (now - (shared.at or 0)) > SHARED_TTL then
            all[peer] = nil
        else
            kept[#kept + 1] = peer
        end
    end
    if #kept > MAX_SHARED_PEERS then
        table.sort(kept, function(a, b) return (all[a].at or 0) > (all[b].at or 0) end)
        for i = MAX_SHARED_PEERS + 1, #kept do all[kept[i]] = nil end
    end
end

----------------------------------------------------------------------
-- Profession ranks (2.3.0): which trainer teaches Journeyman, Expert and
-- Artisan, and the skill bar's "Next rank" tooltip.
----------------------------------------------------------------------
local RANK_NAMES = { "Apprentice", "Journeyman", "Expert", "Artisan" }
local RANK_POINTS = 75
-- Trainers listed in the tooltip before "and N more".
local MAX_RANK_TRAINERS = 8
-- Professions whose Expert and Artisan came from a book or a quest in
-- Classic. Not known for Forever, so the tooltip says only "may".
local MAYBE_NO_TRAINER = { Cooking = true, ["First Aid"] = true, Fishing = true }

local rankIndex
-- spell ID -> profession name, rank 1 to 4. nil when it is no rank.
function RankOf(spellID)
    if not rankIndex then
        rankIndex = {}
        for prof, ids in pairs(addon.ProfRankSpells or {}) do
            for rank, id in ipairs(ids) do rankIndex[id] = { prof, rank } end
        end
    end
    local r = rankIndex[spellID]
    if r then return r[1], r[2] end
end
KN.RankOf = RankOf

-- The rank a skill maximum stands for: 75 is 1, 300 is 4, none is 0.
local function RankAtMax(maxSkill)
    return math.min(#RANK_NAMES, math.floor((maxSkill or 0) / RANK_POINTS + 0.5))
end

-- Save the rank rows of the open trainer: { [spellID] = { skill, level } }.
-- A rank above the player's own that a trainer of that profession does not
-- list is not taught there. One at or below it proves nothing: the game may
-- leave a rank you have off the list. Nor does a list with a row the game
-- gave no spell ID for (complete = false): that row may be the rank.
function KN:RecordRanks(ranks, key, npc, complete)
    if not next(ranks) then return end
    addon.db.trainerRanks = addon.db.trainerRanks or {}
    local store, now, profs = addon.db.trainerRanks, time(), {}
    for id, need in pairs(ranks) do
        local e = store[id] or {}
        store[id] = e
        e.skill, e.level, e.at = need.skill or 0, need.level or 0, now
        e.teachers = e.teachers or {}
        e.teachers[key] = Copy(npc)
        if e.gone then e.gone[key] = nil end
        profs[(RankOf(id))] = true
    end
    if not complete then return end
    local char = addon.db.characters and addon.db.characters[addon:PlayerKey()]
    for prof in pairs(profs) do
        local have = char and char.professions and char.professions[prof]
        for rank = RankAtMax(have and have.maxSkill) + 1, #RANK_NAMES do
            local id = addon.ProfRankSpells[prof][rank]
            if not ranks[id] then
                local e = store[id] or {}
                store[id] = e
                if e.teachers and e.teachers[key] then
                    e.teachers[key] = nil
                    e.at = now   -- so friends get the shorter list
                end
                e.gone = e.gone or {}
                e.gone[key] = now
            end
        end
    end
end

-- What a rank asks for: skill, level (0 = nothing), as you saw it, else
-- as the peer who saw it last did, else as the built-in trainers list it.
-- nil for a part nobody has seen.
function KN:RankNeed(id)
    local own = addon.db.trainerRanks and addon.db.trainerRanks[id]
    if own and own.skill then return own.skill, own.level end
    local best
    for _, shared in pairs(addon.db.knowledgeShared or {}) do
        local p = shared.ranks and shared.ranks[id]
        if p and p.skill and (not best or (p.at or 0) > (best.at or 0)) then best = p end
    end
    if best then return best.skill, best.level end
    for _, npc in pairs(addon.RankTrainers or {}) do
        if npc.ranks[id] then return npc.ranks[id], nil end
    end
end

-- Every trainer known to teach a rank, one per NPC: yours, then peers'
-- (`from`, the most recent sighting), then the built-in ones (`builtIn`).
-- Where you saw that a trainer does not list it, older word is left out.
function KN:RankTeachers(id)
    local own = addon.db.trainerRanks and addon.db.trainerRanks[id]
    local gone, out = own and own.gone or {}, {}
    for key, npc in pairs(own and own.teachers or {}) do out[key] = npc end
    for peer, shared in pairs(addon.db.knowledgeShared or {}) do
        local p = shared.ranks and shared.ranks[id]
        local at = p and p.at or 0
        for key, npc in pairs(p and p.teachers or {}) do
            local have = out[key]
            if not (gone[key] and gone[key] >= at)
               and (not have or (have.from and at > have._at)) then
                local c = Copy(npc)
                c.from, c._at = addon:ShortName(peer), at
                out[key] = c
            end
        end
    end
    for key, npc in pairs(addon.RankTrainers or {}) do
        if npc.ranks[id] and not out[key] and not gone[key] then
            out[key] = { name = npc.name, zone = npc.zone, subZone = npc.subZone,
                         faction = npc.faction, builtIn = true }
        end
    end
    return out
end

-- The skill bar's tooltip: a title and { text, r, g, b } lines, or nil for
-- a profession without ranks. skill, maxSkill: 0 when not learned.
-- faction: the character's side when the other side's trainers are hidden.
function KN:RankLines(prof, skill, maxSkill, level, faction)
    local ids = addon.ProfRankSpells and addon.ProfRankSpells[prof]
    if not ids then return nil end
    local rank = RankAtMax(maxSkill) + 1
    if rank > #RANK_NAMES then
        return prof, { { RANK_NAMES[#RANK_NAMES] .. " is the highest rank.", 0.6, 0.6, 0.6 } }
    end
    local id, lines = ids[rank], {}
    local function add(text, r, g, b) lines[#lines + 1] = { text, r, g, b } end
    local function need(label, have, want)
        if not want or want <= 0 then return end
        if have >= want then add(label .. ": " .. have .. " / " .. want, 0.3, 1, 0.3)
        else add(label .. ": " .. have .. " / " .. want, 1, 0.3, 0.3) end
    end
    local wantSkill, wantLevel = self:RankNeed(id)
    need("Skill", skill or 0, wantSkill)
    need("Level", level or 0, wantLevel)
    if wantSkill == nil then add("The skill it needs has not been seen yet.", 0.6, 0.6, 0.6) end
    local all = self:RankTeachers(id)
    local list = Sorted(all, faction)
    if #list > 0 then
        add("Trainers", 0, 1, 0)
        for i = 1, math.min(#list, MAX_RANK_TRAINERS) do
            add("  " .. Place(list[i]) .. (list[i].builtIn and "  |cff888888(built in)|r" or ""), 1, 1, 1)
        end
        if #list > MAX_RANK_TRAINERS then
            add("  and " .. (#list - MAX_RANK_TRAINERS) .. " more", 0.6, 0.6, 0.6)
        end
    else
        add(next(all) and "Only seen at the other faction's trainers." or "No trainer seen yet.", 0.6, 0.6, 0.6)
        if rank >= 3 and MAYBE_NO_TRAINER[prof] then
            add("It may come from a book or quest.", 0.6, 0.6, 0.6)
        end
    end
    return "Next rank: " .. RANK_NAMES[rank] .. " " .. prof, lines
end

-- Whose rank the skill bar shows: skill, maxSkill, level, faction. charKey
-- nil is you. nil for a friend's or guildmate's profession.
function KN:RankStatus(prof, charKey)
    local key = charKey or addon:PlayerKey()
    local char = addon.db.characters and addon.db.characters[key]
    if char and char.isRemote then return nil end
    local p = char and char.professions and char.professions[prof] or {}
    local mine = key == addon:PlayerKey()
    return p.skillLevel or 0, p.maxSkill or 0, (mine and UnitLevel("player")) or (char and char.level) or 0,
           (char and char.faction) or UnitFactionGroup("player")
end

function KN:ShowRankTooltip(owner, prof, charKey, hideOther)
    local skill, maxSkill, level, faction = self:RankStatus(prof, charKey)
    if not skill then return end
    local title, lines = self:RankLines(prof, skill, maxSkill, level, hideOther and faction or nil)
    if not title then return end
    GameTooltip:SetOwner(owner, "ANCHOR_BOTTOM")
    GameTooltip:SetText(title, 1, 0.82, 0)
    for _, l in ipairs(lines) do GameTooltip:AddLine(l[1], l[2], l[3], l[4]) end
    GameTooltip:Show()
end

----------------------------------------------------------------------
-- Trainer scan
----------------------------------------------------------------------

-- One trainer service, in Forever's return orders (Blizzard_TrainerUI,
-- `forever` branch):
--   GetTrainerServiceInfo     name, type, texture, reqLevel, subText, category
--   GetTrainerServiceSkillReq skill, rank, hasReq
-- The recipe ID comes from the service's tooltip data.
local function ReadService(i)
    local _, rank = GetTrainerServiceSkillReq(i)
    local id
    if C_TooltipInfo and C_TooltipInfo.GetTrainerService then
        local ok, data = pcall(C_TooltipInfo.GetTrainerService, i)
        if ok and type(data) == "table" and type(data.id) == "number" then id = data.id end
    end
    return id, tonumber(rank)
end
-- The trainer window's skill-up ranges (UI/Trainer.lua) find the recipe the
-- same way.
KN.ReadService = ReadService

-- Record every recipe the open trainer lists. Returns how many.
function KN:CaptureTrainer()
    local n = GetNumTrainerServices() or 0
    local RDB = addon.RecipeDB
    if n == 0 or not (RDB and addon.db) then return 0 end
    local key, npc = CurrentNpc()
    if not key then return 0 end
    local recorded = 0
    local ranks, complete = {}, true
    for i = 1, n do
        local id, rank = ReadService(i)
        if not id then complete = false end
        if id and RankOf(id) then
            ranks[id] = { skill = rank, level = tonumber((select(4, GetTrainerServiceInfo(i)))) }
        end
        -- Only a recipe PB has data for: a trainer also lists profession
        -- ranks ("Journeyman Tailoring") and, on a class trainer, spells.
        local ref = id and RDB.spellToRecipe[id]
        if ref and not addon.CLASS_PROFS[ref.profName] then
            local e = Entry(id)
            if rank and rank > 0 then e.learnLevel = rank end
            e.teachers = e.teachers or {}
            e.teachers[key] = Copy(npc)
            recorded = recorded + 1
        end
    end
    self:RecordRanks(ranks, key, npc, complete)
    return recorded
end

-- Capture a second after a profession trainer opens. Class, weapon and
-- pet trainers are skipped. A window the player already closed is left
-- alone: switching its filters can make it open again.
function KN:OnTrainerShow()
    if IsTradeskillTrainer and not IsTradeskillTrainer() then return end
    self._trainerOpen = true
    C_Timer.After(CAPTURE_DELAY, function()
        if not self._trainerOpen then return end
        if ClassTrainerFrame and not ClassTrainerFrame:IsShown() then return end
        self:ScanTrainer()
    end)
end

-- Show every service (all three filters on), capture, then put each filter
-- back. The game refilters the list the moment a filter changes (m4ru
-- checked 2026-09-27: 15 services, then 17 with "used" on), so all of this
-- runs in one frame and the trainer window never shows the change.
function KN:ScanTrainer()
    local prev = {}
    if GetTrainerServiceTypeFilter and SetTrainerServiceTypeFilter then
        for _, f in ipairs(FILTERS) do
            prev[f] = GetTrainerServiceTypeFilter(f) and true or false
            if not prev[f] then SetTrainerServiceTypeFilter(f, true) end
        end
    end
    local ok, err = pcall(self.CaptureTrainer, self)
    if SetTrainerServiceTypeFilter then
        for f, was in pairs(prev) do
            if not was then SetTrainerServiceTypeFilter(f, false) end
        end
    end
    if not ok then
        print("|cff00ccffProfessionBuddy:|r Trainer scan failed: " .. tostring(err))
    end
end

----------------------------------------------------------------------
-- Vendor scan
----------------------------------------------------------------------

-- Record every recipe item the open vendor sells: the vendor, where, the
-- price and the stock. Returns how many recipes. Reads the list as the
-- vendor window shows it.
function KN:ScanMerchant()
    local n = GetMerchantNumItems and GetMerchantNumItems() or 0
    if n == 0 or not addon.db then return 0 end
    local key, npc = CurrentNpc()
    if not key then return 0 end
    local index = self:TeachIndex()
    local recorded = 0
    for i = 1, n do
        local itemID = GetMerchantItemID(i)
        local recipes = itemID and index[itemID]
        if recipes then
            local info = C_MerchantFrame and C_MerchantFrame.GetItemInfo
                and C_MerchantFrame.GetItemInfo(i)
            for _, id in ipairs(recipes) do
                local e = Entry(id)
                e.vendors = e.vendors or {}
                local v = Copy(npc)
                v.itemID = itemID
                v.price = info and info.price
                v.stock = info and info.numAvailable
                e.vendors[key] = v
                recorded = recorded + 1
            end
        end
    end
    return recorded
end

----------------------------------------------------------------------
-- Recipe items in your bags
----------------------------------------------------------------------

-- Note every recipe item in the bags the Scanner just stored. Returns how
-- many recipes.
function KN:NoteBagItems()
    local char = addon.DataStore and addon.DataStore:GetCharacter(addon:PlayerKey())
    local bags = char and char.inventory and char.inventory.bags
    if not bags then return 0 end
    local index = self:TeachIndex()
    local noted = 0
    for itemID in pairs(bags) do
        for _, id in ipairs(index[itemID] or {}) do
            local e = Entry(id)
            e.items = e.items or {}
            e.items[itemID] = true
            noted = noted + 1
        end
    end
    return noted
end
