----------------------------------------------------------------------
-- ProfessionBuddy  --  UI/TradeSkillFrame.lua
-- Enhanced tradeskill window replacement (v6)
--
-- v6 changes:
--   1. Search bar moved to title row (right of profession name)
--   2. DDL labels: "Type: All", "Difficulty: All", "Sort: Category", "View: Known (7)"
--   3. Wider DDLs with more breathing room
--   4. Secondary sort (difficulty within category, etc.)
--   5. Known recipes use static DB category when available (fixes Cooking "Consumable" issue)
--   6. Tooltips for ALL recipes (known + missing) via SetItemByID fallback
--   7. Embedded item tooltip in detail panel
--   8. Shift-click to link items into chat
--   9. Window suppression via ShowUIPanel hook
----------------------------------------------------------------------

local addon = ProfBuddy
local Theme = addon.Theme
local TSF = addon:NewModule("TradeSkillFrame")

-- WoW: Forever (modern API) moved these off the global table; TBC
-- Anniversary still has the globals, so on TBCCA each line is a no-op.
local GetItemInfo     = GetItemInfo     or (C_Item and C_Item.GetItemInfo)
local GetItemCount    = GetItemCount    or (C_Item and C_Item.GetItemCount)
local GetItemIcon     = GetItemIcon     or (C_Item and C_Item.GetItemIconByID)
local GetSpellLink    = GetSpellLink    or (C_Spell and C_Spell.GetSpellLink)
local GetSpellTexture = GetSpellTexture or (C_Spell and C_Spell.GetSpellTexture)
local GetSpellInfo    = GetSpellInfo or function(id)
    local info = C_Spell and C_Spell.GetSpellInfo and C_Spell.GetSpellInfo(id)
    if info then
        return info.name, nil, info.iconID, info.castTime, info.minRange, info.maxRange, info.spellID
    end
end
local ChatEdit_InsertLink = ChatEdit_InsertLink or (ChatFrameUtil and ChatFrameUtil.InsertLink)

-- Hook a tooltip script only where this client's tooltip has it. Modern
-- clients (WoW: Forever) have no OnTooltipSetItem / OnTooltipSetUnit, and
-- hooking a missing script is a Lua error.
local function HookTooltipScript(tip, script, fn)
    if tip.HasScript and tip:HasScript(script) then tip:HookScript(script, fn) end
end

-- Run fn(tip) each time GameTooltip shows an item. Classic: OnTooltipSetItem.
-- WoW: Forever tooltips are built from tooltip data (Source.TOOLTIP_DATA), so
-- a TooltipDataProcessor post-call on item tooltips, kept to GameTooltip as
-- the Classic hook is (Blizzard_SharedXMLGame/Tooltip/TooltipDataHandler.lua).
local function HookItemTooltip(fn)
    if addon.Source.TOOLTIP_DATA then
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tip)
            if tip == GameTooltip then fn(tip) end
        end)
    else
        HookTooltipScript(GameTooltip, "OnTooltipSetItem", fn)
    end
end

-- The item link an item tooltip shows, or nil. WoW: Forever reads it from
-- the tooltip data (TooltipUtil.GetDisplayedItem); Classic from tip:GetItem().
local function TooltipItemLink(tip)
    if addon.Source.TOOLTIP_DATA then
        local _, link = TooltipUtil.GetDisplayedItem(tip)
        return link
    end
    local _, link = tip:GetItem()
    return link
end

local DS   -- DataStore, set in Init
local RDB  -- RecipeDB, set in Init

----------------------------------------------------------------------
-- Dimensions
----------------------------------------------------------------------
local FRAME_W       = 740
local FRAME_H       = 540
local LIST_W        = 320
local DETAIL_W      = FRAME_W - LIST_W - 30
local ROW_H         = 20
local SKILL_BAR_H   = 22
local LINK_BTN      = 23   -- WoW: Forever's profession link button (Blizzard's size)
local LINK_GAP      = 4
local VISIBLE_ROWS  = 20
local CRAFT_BAR_H   = 58   -- two 22 px button rows with 6 px above and below: clear of either look's border
local LIST_TOP      = -106 -- the recipe list's and the detail panel's top edge
-- The craft strip (TSF:UpdateCraftStrip): each bar's height, the gap
-- between the two, and the gap between the strip and what sits above it
local STRIP_BAR_H   = 14
local STRIP_GAP     = 3
local STRIP_PAD     = 4
-- the see-through share at each end of the Classic reagent banner's texture
local BANNER_EDGE   = 11 / 128

-- Seconds the search box waits after the last keystroke before rebuilding.
local SEARCH_DEBOUNCE = 0.3
-- Seconds before an unanswered craft is assumed dead and tracking is dropped.
-- The client fires no UNIT_SPELLCAST_* event for a refused craft (a transmute
-- on cooldown, an enchant cancelled with Escape), so without this the
-- crafting flag would wedge every later refresh for the session. Each cast
-- of the craft moves it to that cast's end plus this, as a cast can take
-- longer (Runecloth Belt: 60 s on WoW: Forever, 25 s on TBC Anniversary).
local CRAFT_WATCHDOG = 10
-- Reagent names still loading from the item cache: how often, and how many
-- times, the window is read again before it settles for the placeholders.
local ITEM_RETRY_DELAY = 0.5
local ITEM_RETRY_MAX   = 6

----------------------------------------------------------------------
-- Colors
----------------------------------------------------------------------
local DIFF_COLORS = {
    optimal = { r = 1.0,  g = 0.5,  b = 0.25, hex = "|cffff8040" },
    medium  = { r = 1.0,  g = 1.0,  b = 0.0,  hex = "|cffffff00" },
    easy    = { r = 0.25, g = 0.75, b = 0.25, hex = "|cff40bf40" },
    trivial = { r = 0.5,  g = 0.5,  b = 0.5,  hex = "|cff808080" },
    header  = { r = 1.0,  g = 0.82, b = 0.0  },
}

local SOURCE_COLORS = {
    trainer      = "|cff00ff00",
    vendor       = "|cffffff00",
    drop         = "|cffff8800",
    quest        = "|cff4488ff",
    reputation   = "|cff8844ff",
    discovery    = "|cffff44ff",
    automatic    = "|cff88ccff",
    undetermined = "|cff888888",
}

----------------------------------------------------------------------
-- Source-overhaul (Increment 3): per-faction source visibility.
-- Recipes carry a sources[] array of { method, faction, detail }; a recipe
-- may have several sources, each tagged Alliance / Horde / Both. We show
-- only the sources usable by the current character's faction (so an
-- Alliance char never sees a Horde-only quartermaster, and vice-versa).
----------------------------------------------------------------------
local function PlayerFaction()
    return UnitFactionGroup("player")  -- "Alliance" or "Horde"
end

-- Thin wrappers over the data-layer rule in Core.lua, bound to the current
-- character's faction. The logic lives there so the browser, the "Used in"
-- tooltip and the harness cannot drift apart.
local function RecipeSources(recipe)
    return addon:RecipeSources(recipe)
end

local function VisibleSources(recipe)
    return addon:VisibleSources(recipe, PlayerFaction())
end

-- Is the "hide opposite-faction recipes" filter on? Default ON, so an absent
-- key behaves exactly as the hard-coded always-on filter did before this setting.
local function FactionHideOn()
    local st = addon.db and addon.db.settings
    return not (st and st.hideOppositeFactionRecipes == false)
end

-- Sources to FILTER and DISPLAY by. With the hide on, only the ones this
-- faction can actually use (the old behaviour). With it off the user has asked
-- to see the other side's recipes, so show every source they have, otherwise a
-- shown recipe would render with a blank Source line and match no source filter.
-- Capability counts (what you can train right now) deliberately keep using
-- VisibleSources: you cannot learn the other faction's recipe either way.
local function EffectiveSources(recipe)
    if FactionHideOn() then return VisibleSources(recipe) end
    return RecipeSources(recipe)
end

-- EffectiveSources plus the trainers and vendors seen on WoW: Forever
-- (Knowledge.lua), so the list row, the Source filter and the detail
-- panel all say the same thing.
local function ShownSources(recipe)
    local vis = EffectiveSources(recipe)
    if addon.Knowledge and recipe.spellID then
        vis = addon.Knowledge:MergeSources(vis, recipe.spellID, FactionHideOn() and PlayerFaction() or nil)
    end
    return vis
end

-- True when a recipe is obtainable ONLY by the opposite faction and the hide is
-- on. VisibleSources returns nil when a recipe carries no source data at all,
-- which must never hide it (unknown source is not an opposite-faction source).
local function FactionHiddenRecipe(recipe)
    if not FactionHideOn() then return false end
    return addon:IsOppositeFactionOnly(recipe, PlayerFaction())
end

local DIFF_ORDER = { optimal = 1, medium = 2, easy = 3, trivial = 4 }

----------------------------------------------------------------------
-- Profession tier for tooltip sorting
-- Primary crafting = 1, Secondary (Smelting) = 2, Tertiary = 3
----------------------------------------------------------------------
local PROF_TIER = {
    ["Alchemy"]         = 1,
    ["Blacksmithing"]   = 1,
    ["Enchanting"]      = 1,
    ["Engineering"]     = 1,
    ["Jewelcrafting"]   = 1,
    ["Leatherworking"]  = 1,
    ["Tailoring"]       = 1,
    ["Smelting"]        = 2,
    ["Cooking"]         = 3,
    ["First Aid"]       = 3,
}

local function DiffColor(diff)
    return DIFF_COLORS[diff] or DIFF_COLORS.trivial
end

-- After a known recipe's Difficulty line when the skill sits at a cap
-- below the client's highest one: the color says what the recipe gives
-- once the next rank is trained (Hircus 2026-12-15, m4ru 12-16).
local CAP_RANK_HINT = " |cff888888(train the next rank to gain skill)|r"

-- A favorite recipe's star before its name when the row has no icon.
local FAV_STAR_INLINE = "|TInterface\\Common\\FavoritesIcon:12:12|t "
-- The Favorites group's header key; no category is named this.
local FAV_GROUP_KEY = "__favorites__"
local REST_GROUP_KEY = "__recipes__"

-- Compute difficulty tier from a skillRange array + character skill level
-- sr[1] <= sr[2] holds for every skillRange in Data/*.lua, so a separate
-- "below sr[1]" test could never be the one that fires; sr[2] covers it.
local function DiffFromSkillRange(sr, skill)
    if not sr or not skill then return "trivial" end
    -- Orange until the top skill: there is no higher skill for it to turn
    -- gray at (Source.TOP_RANGE_ORANGE).
    if addon.Source.TOP_RANGE_ORANGE and (sr[2] or 0) >= addon:SkillCap() then return "optimal" end
    if skill < (sr[2] or 0) then return "optimal" end
    if skill < (sr[3] or 0) then return "medium" end
    if skill < (sr[4] or 0) then return "easy" end
    return "trivial"
end

----------------------------------------------------------------------
-- Skill-range utilities
----------------------------------------------------------------------
-- The learn level a trainer showed on WoW: Forever (Knowledge.lua, which
-- only the Mainline toc loads), or nil.
local function RecordedLearnLevel(spellID)
    local KN = addon.Knowledge
    return KN and spellID and KN:LearnLevel(spellID) or nil
end

local function StaticSkillRange(recipe)
    if recipe.skillRange then
        return recipe.skillRange
    end
    if RDB and RDB.data and recipe.name then
        for _, profRecipes in pairs(RDB.data) do
            if profRecipes[recipe.name] and profRecipes[recipe.name].skillRange then
                return profRecipes[recipe.name].skillRange
            end
        end
    end
    return nil
end

-- On WoW: Forever the orange value is the learn level, so a recorded one
-- replaces it. The static table is shared, so this returns a copy.
local function GetSkillRange(recipe)
    local sr = StaticSkillRange(recipe)
    local learn = RecordedLearnLevel(recipe.spellID)
    if sr and learn and sr[1] ~= learn then
        return { learn, sr[2], sr[3], sr[4] }
    end
    return sr
end

-- Authoritative learn level from a trainer scan (self-healing via
-- Scanner:ReconcileSkillReq -> ProfBuddyDB.skillReqOverrides, or
-- Knowledge.lua on WoW: Forever), else the given static value.
local function LearnLevelFor(name, staticVal, spellID)
    local ov = addon.db and addon.db.skillReqOverrides
    if ov and name and ov[name] ~= nil then return ov[name] end
    return RecordedLearnLevel(spellID) or staticVal
end

local function GetSkillReq(recipe)
    if recipe.name then
        local ov = addon.db and addon.db.skillReqOverrides
        if ov and ov[recipe.name] ~= nil then return ov[recipe.name] end
    end
    if recipe.skillReq then return recipe.skillReq end
    if RDB and RDB.data and recipe.name then
        for _, profRecipes in pairs(RDB.data) do
            if profRecipes[recipe.name] and profRecipes[recipe.name].skillReq then
                return profRecipes[recipe.name].skillReq
            end
        end
    end
    return nil
end

-- A learn level PB does not know yet (WoW: Forever data) is false and reads "?".
local function RangeNum(v)
    return type(v) == "number" and v or "?"
end

local function SkillRangeCompact(range)
    if not range then return "" end
    return "(" .. RangeNum(range[1]) .. "-" .. range[4] .. ")"
end

-- Maps the game's difficulty tier to the skillRange index (1=orange .. 4=grey)
local DIFF_TIER_INDEX = { optimal = 1, medium = 2, easy = 3, trivial = 4 }

-- Combined Skill Up filter value: "everything that can still give a skill up"
-- = orange + yellow + green (i.e. NOT grey/trivial). It's one extra entry in
-- the existing single-select Skill Up dropdown -- see BuildToolbar (option
-- lists) and RefreshRecipeList (the filter branch). Value string doubles as
-- the dropdown label, shown after the "Skill Up: " prefix.
local SKILLUP_NOGREY = "No Gray"
-- Skill Up filters by skill-up color, which only a known recipe has;
-- Source filters by where a recipe comes from, which only a missing recipe
-- carries. Skill Up shows in the Known and All views, Source in Missing and
-- All. Until this split one dropdown, labelled Skill Up, held both lists.
local SKILLUP_OPTIONS = { "All", SKILLUP_NOGREY, "Orange", "Yellow", "Green", "Gray" }
local SOURCE_OPTIONS  = { "All", "Trainer", "Vendor", "Drop", "Quest", "Reputation",
                          "Discovery", "Automatic", "Undetermined" }
-- Materials (2.2.9) keeps the recipes you have the materials for, counted
-- from PB's saved bags and bank. It shows in the Known and Vendor shuffle
-- views, in Source's spot.
local MATERIALS_OPTIONS = { "All", "Bags", "Bags + bank", "Bags + bank + alts" }
local MATERIALS_TIP = "Show only recipes you have the materials for. Bank counts are from your last bank visit. Alts' counts are from their last login. Friends and opposite-faction alts are not counted."

-- Professions whose static skillRange NUMBERS are known-unreliable, so we
-- suppress the threshold-number DISPLAY for them (difficulty COLOR/tier
-- still comes from the live game). Empty now -- Smelting's ranges were
-- corrected from authoritative Blizzard DB2 (wago.tools, build 2.5.5.x),
-- so its numbers are trustworthy again. Re-add a profession here only if
-- its static ranges are ever found unreliable.
local RANGE_NUMBERS_HIDDEN = {}

-- The color an unlearned recipe will have once you learn it: its range
-- against your skill. A skill below the learn level is below the orange
-- cutoff too, so it reads orange. nil when PB has no range for it.
-- Missing recipes used to show a placeholder yellow (m4ru 2026-09-29).
local function LearnedDiff(recipe, skill)
    local sr = GetSkillRange(recipe)
    if not sr then return nil end
    return DiffFromSkillRange(sr, skill or 0)
end
-- A name with no known color
local NO_DIFF_COLOR = { r = 1, g = 1, b = 1 }
-- The recipe list's mark for a recipe on cooldown (CD-B, m4ru 11-25): a
-- pocket watch after the counts. None when it is ready. 14 px, not the
-- text's height, which drew it too small to read (TEST-d, m4ru 11-26).
local COOLDOWN_MARK = " |TInterface\\Icons\\INV_Misc_PocketWatch_01:14:14|t"

-- knownDiff (optional): the recipe's ACTUAL difficulty tier -- from the live
-- game for your own profession, or the best-known value for a friend/alt.
-- When given, the bracketed tier follows it so the detail panel always
-- agrees with the recipe list (and the "Difficulty:" label), even if the
-- static range numbers are imperfect. Falls back to computing the tier from
-- currentSkill vs the range when not provided.
-- The four range colors, orange to grey: the detail panel's range line and
-- the trainer window's (UI/Trainer.lua).
local RANGE_COLORS = {
    "|cffff8000",  -- orange
    "|cffffff00",  -- yellow
    "|cff00ff00",  -- green
    "|cff808080",  -- grey
}

local function SkillRangeDetailed(range, currentSkill, knownDiff)
    if not range then return "" end

    local labels = { "Orange", "Yellow", "Green", "Gray" }
    local colors = RANGE_COLORS

    local knownIdx = knownDiff and DIFF_TIER_INDEX[knownDiff] or nil

    local parts = {}
    for i = 1, 4 do
        local isCurrent = false
        if knownIdx then
            isCurrent = (i == knownIdx)
        elseif currentSkill then
            if i == 4 and currentSkill >= range[4] then
                isCurrent = true
            elseif i < 4 and type(range[i]) == "number" and currentSkill >= range[i]
                   and currentSkill < range[i + 1] then
                isCurrent = true
            end
        end
        local text = labels[i] .. ": " .. RangeNum(range[i])
        if isCurrent then
            table.insert(parts, "|cffffffff>|r" .. colors[i] .. text .. "|r" .. "|cffffffff<|r")
        else
            table.insert(parts, colors[i] .. text .. "|r")
        end
    end

    return table.concat(parts, "  ")
end

-- For the trainer window (UI/Trainer.lua): the same range, colors and line
-- PB's own window shows.
addon.SkillRange = {
    Get      = GetSkillRange,
    Detailed = SkillRangeDetailed,
    Diff     = DiffFromSkillRange,
    Num      = RangeNum,
    COLORS   = RANGE_COLORS,
}

----------------------------------------------------------------------
-- State
----------------------------------------------------------------------
local state = {
    profName     = nil,   -- canonical English key; everything looks up by this
    profDisplayName = nil, -- localized skill-line name, title only
    _isLinkedView = false, -- chat-linked view of someone else's profession
    skillLevel   = 0,
    maxSkill     = addon:SkillCap(),
    recipes      = {},
    allRecipes   = {},
    recipeOrder  = {},
    selected     = nil,
    scrollOffset = 0,
    searchText   = "",
    filterDiff   = "All",   -- Skill Up: color of a known recipe
    filterSource = "All",   -- Source: where a missing recipe comes from
    filterMaterials = "All", -- Materials: recipes you have the materials for
    filterCat    = "All",
    sortBy       = "Category",
    sortAsc      = true,
    showTab      = "known",
    categories   = {},
    isCraftWindow = false,
}

-- A known recipe that comes with the profession itself (the data says
-- learnFrom "automatic", or lists an "automatic" source). No trainer lists
-- most of these, so with nothing seen the Source line would be blank.
local function LearnedWithProfession(recipe)
    if not recipe.isKnown then return false end
    local RDB = addon.RecipeDB
    if not RDB then return false end
    local info = (recipe.spellID and RDB:GetRecipeBySpell(recipe.spellID))
        or (recipe.name and RDB.data[state.profName] and RDB.data[state.profName][recipe.name])
    if not info then return false end
    if info.learnFrom == "automatic" then return true end
    for _, src in ipairs(addon:RecipeSources(info) or {}) do
        if src.method == "automatic" then return true end
    end
    return false
end

-- PB's stored record of a linked book's crafter, or nil
local function LinkedChar()
    local name = state._isLinkedView and state._linkedName
    return name and DS and DS:GetCharacter(addon:NormKey(name)) or nil
end

-- Character level of whoever the window shows: the viewed character, else
-- you. In a linked book, the crafter's stored level, or nil when PB has
-- none. Only a recipe with reqLevel (rogue poisons) asks.
local function ViewLevel()
    if state._isLinkedView then
        local c = LinkedChar()
        return c and c.level
    end
    local key = state._viewCharKey
    local c = key and DS and DS:GetCharacter(key)
    return (c and c.level) or UnitLevel("player") or 0
end

-- The Search box matches a recipe's name or any of its materials' names,
-- so "Copper Bar" also lists every recipe that uses one. A material whose
-- name is not stored yet is read from the item cache.
local function MatchesSearch(recipe, text)
    if recipe.name:lower():find(text, 1, true) then return true end
    for _, rg in ipairs(recipe.reagents or {}) do
        local name = rg.name
        if not name and rg.itemID and GetItemInfo then name = GetItemInfo(rg.itemID) end
        if type(name) == "string" and name:lower():find(text, 1, true) then return true end
    end
    return false
end

-- An unlearned recipe the viewed character can learn now: its learn level
-- is at or below the profession skill, and its character level (poisons) at
-- or below theirs. A recipe with no known learn level never counts. The
-- summary's "Learnable now" count and the "Learnable now" view both ask this.
local function LearnableNow(name, info)
    local req = LearnLevelFor(name, info.skillReq, info.spellID)
    if req == nil or req > (state.skillLevel or 0) then return false end
    local level = info.reqLevel and ViewLevel()
    return not level or info.reqLevel <= level
end

----------------------------------------------------------------------
-- Init + default window suppression (v6: ShowUIPanel hook)
----------------------------------------------------------------------
function TSF:Init()
    DS  = addon.DataStore
    RDB = addon.RecipeDB

    -- Window events are named by role through the Source. A flavor with no
    -- such event (no Craft API on WoW: Forever) leaves it nil, and On()
    -- skips it: registering an unknown event is a hard error.
    local E = addon.Source.EVENT
    local function On(event, fn)
        if event then addon:RegisterEvent(event, fn) end
    end

    -- Lightweight per-frame bag-state tracker.  The game closes bags at
    -- the C level before any Lua event fires, so by the time we see
    -- TRADE_SKILL_SHOW the bags are already gone.  By keeping the
    -- PREVIOUS frame's snapshot we always have the last-known-open state.
    -- A client where IsBagOpen is not safe to call answers for itself
    -- (Source:IsBagOpen, WoW: Forever).
    local function BagOpen(bag)
        local S = addon.Source
        if S.IsBagOpen then return S:IsBagOpen(bag) end
        return IsBagOpen(bag)
    end
    local function BagTrackerOnUpdate(tracker)
        wipe(tracker._prev)
        for k, v in pairs(tracker._cur) do tracker._prev[k] = v end
        wipe(tracker._cur)
        for bag = 0, 4 do
            if BagOpen(bag) then tracker._cur[bag] = true end
        end
    end
    local bagTracker = CreateFrame("Frame")
    bagTracker._cur  = {}
    bagTracker._prev = {}
    bagTracker:SetScript("OnUpdate", BagTrackerOnUpdate)
    self._bagTracker       = bagTracker
    self._bagTrackerUpdate = BagTrackerOnUpdate

    -- PB opens on profession events when it replaces Blizzard's window, or
    -- beside it when the player asked for both (Settings), or when PB's own
    -- window is already open. Otherwise Blizzard's window opens alone; the
    -- Scanner still records the recipes on its own events.
    On(E.TRADE_SHOW, function()
        if not self:OpensOnProfessionEvents() then return end
        -- Grab the previous frame's bag state (before C-level close)
        self._savedBagState = {}
        local src = self._bagTracker._prev
        if not next(src) then src = self._bagTracker._cur end
        for k, v in pairs(src) do self._savedBagState[k] = v end
        -- Pause tracker so the snapshot isn't overwritten
        self._bagTracker:SetScript("OnUpdate", nil)
        -- The list may not be readable yet; the next TRADE_UPDATE opens PB.
        if addon.Source.LIST_ARRIVES_LATE then self._awaitingTradeList = true end
        self:HideSharedFrames()
        if InCombatLockdown() then
            -- If PB is already open, update content in place (no Show needed)
            if self.frame and self.frame:IsShown() then
                C_Timer.After(0.01, function() self:OnTradeSkillShow() end)
            else
                self._pendingOpen = "trade"
                self._pendingClose = false
            end
        else
            C_Timer.After(0.01, function() self:OnTradeSkillShow() end)
        end
    end)
    On(E.TRADE_CLOSE, function()
        self._awaitingTradeList = nil
        -- the game closed the parked session (cast again, walked away)
        if self._parked and not self._parked.isCraft then self:EndPark(false) end
        -- PB shows a list the session doesn't feed (TSF:CloseSessionsForView):
        -- the session closing leaves the window as it is
        if state._isStaticView or state._viewCharKey then
            if self._bagTracker and self._bagTrackerUpdate then
                self._bagTracker:SetScript("OnUpdate", self._bagTrackerUpdate)
            end
            return
        end
        if self._isMouseOverTab then return end
        -- A background trade-skill session closing (PB is showing Enchanting,
        -- or PB closed it itself on a switch) must not hide PB.
        if state.isCraftWindow then return end
        -- The backend session is gone, so any tracked craft is over.
        self:StopCraftTracking()
        -- Resume bag tracker if it was paused
        if self._bagTracker and self._bagTrackerUpdate then
            self._bagTracker:SetScript("OnUpdate", self._bagTrackerUpdate)
        end
        -- Nothing to close when PB's window is not open (Blizzard's window
        -- alone, with Replace off): no close sound, no stale window state.
        local open = self.frame and self.frame:IsShown() and true or false
        if InCombatLockdown() then
            -- Entering combat closes the trade skill server-side. Replay the
            -- close when combat ends instead of leaving PB up on a dead
            -- backend, where Craft would silently do nothing.
            self._pendingClose = open
            self._pendingOpen = nil
        elseif open then
            self:Hide(true)  -- from the game's close event; backend already closed
        end
    end)
    On(E.TRADE_UPDATE, function()
        -- `not state.isCraftWindow` mirrors the CRAFT_UPDATE guard below.
        -- Without it, a trade-skill session left open behind an Enchanting
        -- view re-opened itself on any bag change (TRADE_SKILL_UPDATE fires
        -- on those) and silently replaced the Enchanting window.
        if self.frame and self.frame:IsShown()
           and not state.isCraftWindow
           and not (self.settingsPanel and self.settingsPanel:IsShown())
           and not state._viewCharKey
           and not state._isStaticView then
            if self._craftingActive then
                -- During active crafting, update craftable counts and skill bar
                -- (the game has refreshed its data, safe to re-query now)
                C_Timer.After(0.05, function()
                    self:UpdateCraftableCounts()
                    -- Refresh skill bar in case we leveled up
                    local _, rank, maxRank = addon.Source:GetOpenSkillLine(state.isCraftWindow)
                    if rank and rank ~= state.skillLevel then
                        state.skillLevel = rank
                        state.maxSkill = maxRank or state.maxSkill
                        self:UpdateSkillBar()
                    end
                end)
            else
                C_Timer.After(0.05, function() self:OnTradeSkillShow() end)
            end
        elseif self._awaitingTradeList then
            if InCombatLockdown() then
                -- PB's window waits and opens when combat ends, also when
                -- combat started after the show event. TEST-b's combat
                -- error had stopped it here.
                self._pendingOpen = self._pendingOpen or "trade"
                self._pendingClose = false
            else
                C_Timer.After(0.05, function() self:OnTradeSkillShow() end)
            end
        end
    end)
    On(E.CRAFT_SHOW, function()
        -- The hunter's Beast Training runs through the Craft API too. PB has
        -- no pet-training UI (training points, pet level requirements), so
        -- it leaves that window to Blizzard entirely.
        if addon.Source:IsPetTraining() then return end
        if not self:OpensOnProfessionEvents() then return end
        -- Same previous-frame snapshot as TRADE_SKILL_SHOW
        self._savedBagState = {}
        local src = self._bagTracker._prev
        if not next(src) then src = self._bagTracker._cur end
        for k, v in pairs(src) do self._savedBagState[k] = v end
        self._bagTracker:SetScript("OnUpdate", nil)
        if InCombatLockdown() then
            if self.frame and self.frame:IsShown() then
                C_Timer.After(0.01, function() self:OnCraftShow() end)
            else
                self._pendingOpen = "craft"
                self._pendingClose = false
            end
        else
            C_Timer.After(0.01, function() self:OnCraftShow() end)
        end
    end)
    On(E.CRAFT_CLOSE, function()
        if self._parked and self._parked.isCraft then self:EndPark(false) end
        if self._isMouseOverTab then return end
        -- Same, the other way round: a background Craft session closing while
        -- PB shows a trade skill must not hide PB.
        if not state.isCraftWindow then return end
        -- Stops a DoCraft batch chain dead: the window it ran against is gone.
        self:StopCraftTracking()
        if self._bagTracker and self._bagTrackerUpdate then
            self._bagTracker:SetScript("OnUpdate", self._bagTrackerUpdate)
        end
        local open = self.frame and self.frame:IsShown() and true or false
        if InCombatLockdown() then
            self._pendingClose = open
            self._pendingOpen = nil
        elseif open then
            self:Hide(true)  -- from the game's close event; backend already closed
        end
    end)
    -- Enchanting runs through the Craft API, which fires CRAFT_UPDATE
    -- (not TRADE_SKILL_UPDATE) when its data changes -- including after a
    -- skillup. Mirror the TRADE_SKILL_UPDATE handler so the skill bar and
    -- counts stay live for enchants, whether crafting a DoCraft batch
    -- (_craftingActive) or casting a single enchant via the secure button
    -- (the else branch refreshes through OnCraftShow -> UpdateSkillBar).
    On(E.CRAFT_UPDATE, function()
        if addon.Source:IsPetTraining() then return end
        if self.frame and self.frame:IsShown()
           and state.isCraftWindow
           and not (self.settingsPanel and self.settingsPanel:IsShown())
           and not state._viewCharKey
           and not state._isStaticView then
            if self._craftingActive then
                C_Timer.After(0.05, function()
                    self:UpdateCraftableCounts()
                    -- Refresh skill bar in case we leveled up mid-batch
                    local _, rank, maxRank = addon.Source:GetOpenSkillLine(true)
                    if rank and rank ~= state.skillLevel then
                        state.skillLevel = rank
                        state.maxSkill = maxRank or state.maxSkill
                        self:UpdateSkillBar()
                    end
                end)
            else
                C_Timer.After(0.05, function() self:OnCraftShow() end)
            end
        end
    end)

    -- When combat ends, replay whatever the lockdown blocked: an open, a
    -- close, or just the craft bar (the enchant button's secure attribute
    -- can only be written out of combat, so it sits disabled until now).
    -- TEST-c: window state and positions kept across a reload or logout;
    -- PLAYER_LOGOUT fires before the game writes the saved settings
    addon:RegisterEvent("PLAYER_LOGOUT", function()
        if self.frame and self.frame:IsShown() then self:SaveWindowState() end
        self:KeepStates()
        if addon.UI and addon.UI.SaveAllPositions then addon.UI:SaveAllPositions() end
        -- 2.2.8: the tabs' filters too
        if addon.UI and addon.UI.SaveTabFilters then addon.UI:SaveTabFilters() end
    end)
    -- combat starts: the last moment the Enchant button's mouse can change
    addon:RegisterEvent("PLAYER_REGEN_DISABLED", function()
        local eb = self.enchantCraftBtn
        if eb then
            eb:EnableMouse(false)
            if eb:GetAlpha() > 0 then eb.look("disabled") end
        end
    end)
    addon:RegisterEvent("PLAYER_REGEN_ENABLED", function()
        if self._pendingOpen then
            local kind = self._pendingOpen
            self._pendingOpen = nil
            self._pendingClose = false
            if kind == "craft" then
                self:OnCraftShow()
            else
                self:OnTradeSkillShow()
            end
        elseif self._pendingClose then
            self._pendingClose = false
            self:Hide(true)
        elseif self.craftBar and self.frame and self.frame:IsShown() then
            self:UpdateCraftBar()
        end
        -- what waited for combat to end (TSF:WaitForCombat)
        local fn = self._afterCombat
        self._afterCombat, self._saidWait = nil, nil
        if fn then fn() end
    end)

    -- Kill default profession frames by unregistering their events.
    -- When they never receive TRADE_SKILL_SHOW / CRAFT_SHOW, they
    -- never call ShowUIPanel, so no panel slot is claimed, no sounds
    -- play, and no taint is introduced.
    self:SuppressDefaultFrames()

    -- Hook GameTooltip to show "used in" recipe lines on item hover
    self:HookItemTooltip()
    self:HookUnitTooltip()
    self:HookNodeTooltip()

    -- Shift-compare: detect shift press/release while hovering a recipe row
    addon:RegisterEvent("MODIFIER_STATE_CHANGED", function(_, key, down)
        if key ~= "LSHIFT" and key ~= "RSHIFT" then return end
        if not self.listRows then return end
        for _, row in ipairs(self.listRows) do
            if row._hoveredEntry and row:IsMouseOver() then
                if down == 1 then
                    if GameTooltip_ShowCompareItem then
                        GameTooltip_ShowCompareItem()
                    end
                else
                    if ShoppingTooltip1 then ShoppingTooltip1:Hide() end
                    if ShoppingTooltip2 then ShoppingTooltip2:Hide() end
                end
                break
            end
        end
    end)
end

----------------------------------------------------------------------
-- Gatherable-mob tooltip: skinning/mining/herbalism skill on hover for a
-- gatherable mob, live or corpse. Data: Data/GatherMobs.lua (npcID sets).
----------------------------------------------------------------------
-- Required gather skill for a corpse of the given level (see DESIGN-NOTES.md).
local function RequiredGatherSkill(level)
    if not level or level <= 0 then return nil end
    if level <= 10 then return 1 end
    if level < 20  then return (level - 10) * 10 end
    return level * 5
end

-- npcID from a "Creature-0-...-<npcID>-<spawnUID>" GUID (nil for players/objects).
local function NpcIDFromGUID(guid)
    if not guid then return nil end
    local kind, _, _, _, _, npcID = strsplit("-", guid)
    if kind ~= "Creature" and kind ~= "Vehicle" then return nil end
    return tonumber(npcID)
end

-- The mob lists first; on WoW: Forever then what play has shown
-- (Knowledge.lua GatheredProf: a mob you or a friend skinned, or one you
-- mined, gathered herbs from or salvaged).
-- Second return: where it came from, for /pb bug.
local function GatherProfForNpc(npcID)
    if not npcID then return nil end
    if addon.SkinnableMobs and addon.SkinnableMobs[npcID] then return "Skinning", "mob list" end
    if addon.MineableMobs  and addon.MineableMobs[npcID]  then return "Mining", "mob list" end
    if addon.HerbableMobs  and addon.HerbableMobs[npcID]  then return "Herbalism", "mob list" end
    local KN = addon.Knowledge
    local prof = KN and KN.GatheredProf and KN:GatheredProf(npcID)
    if prof then return prof, "gathered by you or a friend" end
    return nil
end

-- The last gathering tooltip PB added lines to, kept in SavedVariables
-- (ProfBuddyDB.lastGather) for the /pb bug report: what was hovered, what
-- PB showed and why, so a wrong value can be reported and fixed. Written
-- only when it changes (the node hook runs 20 times a second).
local function PlainText(s)
    return s and (s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) or nil
end
local function NoteGather(t)
    if not addon.db then return end
    t.shown, t.yours = PlainText(t.shown), PlainText(t.yours)
    local last = addon.db.lastGather
    if last and last.kind == t.kind and last.name == t.name and last.shown == t.shown
       and last.yours == t.yours and last.loot == t.loot and last.npcID == t.npcID then
        return
    end
    -- the node hook overwrites the game's line on its first pass only
    if last and last.kind == t.kind and last.name == t.name and not t.gameLine then
        t.gameLine = last.gameLine
    end
    t.zone = GetRealZoneText and GetRealZoneText() or nil
    t.at = time()
    addon.db.lastGather = t
end

-- Render a mob's full skinning loot as a "Skins into:" block: one line per item,
-- highest drop chance first, quality-colored name (+ stack range) on the left and
-- the drop percent on the right, quest-only rows greyed. Data (Data/GatherMobs.lua):
-- SkinLoot npcID -> table index, SkinLootTables index -> {itemID,pct,min,max[,quest]},
-- SkinItems itemID -> {name, quality}. GetItemInfo gives live name/quality once the
-- client has cached the item; the baked English name/quality is the first-hover
-- fallback so a line never shows blank.
-- A data file that names its source (SkinLootSource: WoW: Forever's
-- Classic-era list) gets it in the heading, so nobody takes the numbers
-- for Forever's own. On WoW: Forever, once you and your friends have
-- skinned a mob enough times (Knowledge.lua LearnedLoot), what it really
-- yielded replaces the list, headed with how many skins it comes from.
local YIELD_HEAD = { 0.78, 0.69, 0.53 }

-- One loot list under `head`: rows { itemID, pct, min, max[, quest] } plus
-- name/q, item names from `meta` (itemID -> { name, quality }) until the
-- client has the item cached.
local function RenderLoot(tip, head, loot, meta)
    tip:AddLine(head, YIELD_HEAD[1], YIELD_HEAD[2], YIELD_HEAD[3])
    for _, e in ipairs(loot) do
        local itemID, pct, minc, maxc, quest = e[1], e[2], e[3], e[4], e[5]
        local m = meta and meta[itemID]
        local liveName, _, liveQ = GetItemInfo(itemID)
        local name = liveName or (m and m[1]) or e.name or ("item:" .. itemID)
        local q    = liveQ or (m and m[2]) or e.q
        local stack = ""
        if maxc and maxc > 1 then
            stack = (minc == maxc) and ("  x" .. maxc) or ("  x" .. minc .. "-" .. maxc)
        end
        if quest then
            -- No percent on a quest row. cmangos stores the chance you get the
            -- item WHILE ON the quest, which is not the observed drop rate
            -- (Nether Residue is -25 in the DB against roughly 1% in practice),
            -- so printing that number would state something false. The row still
            -- earns its place: it tells you the drop exists and is quest-gated.
            tip:AddLine("  |cff808080" .. name .. stack .. " (quest)|r")
        else
            local qc = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
            local hex = (qc and qc.hex) or "|cffffffff"
            tip:AddDoubleLine("  " .. hex .. name .. "|r" .. stack, "|cffc8b088" .. pct .. "%|r")
        end
    end
end

local function AddSkinLoot(tip, npcID)
    local KN = addon.Knowledge
    local skins, loot, head
    if KN and KN.LearnedLoot then skins, loot = KN:LearnedLoot(npcID) end
    local shown
    if loot then
        head = "Skins into (seen " .. skins .. " times):"
        shown = "learned from " .. skins .. " skins"
    else
        local idx = npcID and addon.SkinLoot and addon.SkinLoot[npcID]
        loot = idx and addon.SkinLootTables and addon.SkinLootTables[idx]
        if not loot then return nil end
        head = addon.SkinLootSource and ("Skins into (" .. addon.SkinLootSource .. " data):")
            or "Skins into:"
        shown = (addon.SkinLootSource or "PB's") .. " data"
    end
    RenderLoot(tip, head, loot, addon.SkinItems)
    return shown
end

-- An ore vein's or herb's loot, by node name (Phase 3b-4), the same way:
-- what you and your friends gathered once there are 10 gathers
-- (Knowledge.lua LearnedLoot), else the Classic list (Data/Forever
-- Gather.lua NodeLoot). Returns what it showed, or nil.
local NODE_HEAD = { Mining = "Mines into", Herbalism = "Gathers into" }
local function AddNodeLoot(tip, nodeName, prof)
    local KN = addon.Knowledge
    local n, loot, head, shown
    if KN and KN.LearnedLoot then n, loot = KN:LearnedLoot(nodeName, "node") end
    local word = NODE_HEAD[prof] or "Gathers into"
    if loot then
        head, shown = word .. " (seen " .. n .. " times):", "learned from " .. n .. " gathers"
    else
        local idx = addon.NodeLoot and addon.NodeLoot[nodeName]
        loot = idx and addon.NodeLootTables and addon.NodeLootTables[idx]
        if not loot then return nil end
        head = word .. " (" .. (addon.SkinLootSource or "PB's") .. " data):"
        shown = (addon.SkinLootSource or "PB's") .. " data"
    end
    RenderLoot(tip, head, loot, addon.NodeItems)
    return shown
end

-- Current char's skill in a gathering prof (nil if untrained). Reads the live
-- rank from the skill lines; DataStore's cache lags while you're gaining skill,
-- so it's only the fallback when the live line isn't visible (see DESIGN-NOTES).
local function PlayerGatherSkill(prof)
    for _, line in ipairs(addon.Source:ReadVisibleSkillLines()) do
        local name, isHeader, rank = line.name, line.isHeader, line.rank
        if name and not isHeader and name == prof and rank and rank > 0 then
            return rank
        end
    end
    local c = DS and DS:GetCharacter(addon:PlayerKey())
    local profs = c and c.professions
    if not profs then return nil end
    local pd = profs[prof]
    if not pd and prof == "Mining" then pd = profs["Smelting"] end
    return pd and pd.skillLevel or nil
end

-- Loot lists (skinning, ore veins, herbs) show for professions you have
-- learned; "Unlearned too" in Settings shows them for the others as well.
-- "Gathering loot" off hides them all.
local function ShowLootFor(prof)
    local st = addon.db.settings
    if st.gatherYieldTooltip == false then return false end
    return PlayerGatherSkill(prof) ~= nil or st.gatherLootUnlearned == true
end

-- Color the "Requires" line by gather difficulty vs your skill: red below the
-- required skill R, then orange/yellow/green/grey at R / R+25 / R+50 / R+100.
-- Same bands for herb/mine/skin. Derivation and sources in DESIGN-NOTES.md.
local function GatherBandColor(have, req)
    if not have or not req or have < req then return "ffff2020" end  -- red: can't gather
    local d = have - req
    if d < 25  then return "ffff8040" end   -- orange
    if d < 50  then return "ffffff00" end   -- yellow
    if d < 100 then return "ff40c040" end   -- green
    return "ff808080"                        -- grey
end

-- The same bands as text, for Colorblind markers: Blizzard's [+++]/[++]/[+]
-- for orange/yellow/green, nothing for grey, "(too low)" for red.
local function GatherBandMarker(have, req)
    if not addon:ColorblindMarkers() then return "" end
    if not have or not req or have < req then return " (too low)" end
    local d = have - req
    if d < 25  then return " [+++]" end
    if d < 50  then return " [++]" end
    if d < 100 then return " [+]" end
    return ""
end

-- Band-colored "Requires <Prof> (N)" + (if learned) a grey "Your <Prof>: X".
-- nil = show nothing (unlearned prof and "show for unlearned" off). reqStr
-- overrides the number, e.g. "??" for a boss-level mob.
local function GatherLines(prof, req, reqStr)
    local have = PlayerGatherSkill(prof)
    if not have and addon.db.settings.gatherShowUnlearned == false then return nil end
    reqStr = reqStr or tostring(req)
    local requires = "|c" .. GatherBandColor(have, req)
        .. "Requires " .. prof .. " (" .. reqStr .. ")" .. GatherBandMarker(have, req) .. "|r"
    local yours = have and ("|cff808080Your " .. prof .. ": " .. have .. "|r") or nil
    return requires, yours
end

-- WoW: Forever hands addons some tooltip text as a secret value (a buff's
-- tooltip, 2026-09-29), and comparing one is a Lua error. issecretvalue
-- is Forever's (FrameScriptDocumentation); TBC Anniversary has none.
local function IsSecret(v)
    return type(issecretvalue) == "function" and issecretvalue(v)
end

-- WoW: Forever: the game's own corpse line ("Skinnable", Blizzard's
-- UNIT_SKINNABLE_LEATHER where the client defines it) appears on a corpse
-- only when the mob can be skinned, and is readable in and out of combat
-- (m4ru's /pbt tip check, 2026-10-02). It never says whether YOUR skill is
-- enough: a level-19 corpse he could not skin at 87 still read green.
-- Forever's GlobalStrings carry the same kind of line for a corpse you
-- mine, gather herbs from or salvage (UNIT_SKINNABLE_ROCK, _HERB, _BOLTS:
-- "Requires Mining", "Requires Herbalism", "Requires Engineering"), the
-- gather spells for which are new on Forever (Knowledge.lua).
local GAME_GATHER_LINES = {
    { "UNIT_SKINNABLE_LEATHER", "Skinnable", "Skinning" },
    { "UNIT_SKINNABLE_ROCK", "Requires Mining", "Mining" },
    { "UNIT_SKINNABLE_HERB", "Requires Herbalism", "Herbalism" },
    { "UNIT_SKINNABLE_BOLTS", "Requires Engineering", "Engineering" },
}
local function GameGatherProf(data)
    if type(data) ~= "table" or type(data.lines) ~= "table" then return nil end
    local want = {}
    for _, g in ipairs(GAME_GATHER_LINES) do
        local text = _G[g[1]]
        want[type(text) == "string" and text or g[2]] = g[3]
    end
    for _, line in ipairs(data.lines) do
        local t = type(line) == "table" and line.leftText
        if type(t) == "string" and not IsSecret(t) and want[t] then return want[t], t end
    end
    return nil
end

-- The skill lines (and, for Skinning, the loot) for a gatherable mob on a
-- unit tooltip. data is the tooltip data on WoW: Forever, nil on TBC
-- Anniversary.
local function AddUnitGatherLines(tip, data)
    if not (addon.db and addon.db.settings) then return end
    if addon.db.settings.gatherSkillTooltip == false then return end

    -- WoW: Forever hands the tooltip's unit back as a secret value in a
    -- dungeon (a friend's error, 2026-10-02), and a secret unit passed to
    -- UnitExists from addon code is a Lua error. "mouseover" is the unit a
    -- world hover shows; the unit calls below take it, and only the GUID
    -- they return can be secret (Blizzard's API docs; checked below).
    local unit = select(2, tip:GetUnit())
    if not unit or IsSecret(unit) then unit = "mouseover" end
    if not UnitExists(unit) then return end
    -- gatherable only: attackable OR a dead corpse (skips friendly/non-combat pets)
    if not (UnitCanAttack("player", unit) or UnitIsDead(unit)) then return end

    local guid = UnitGUID(unit)
    local npcID = not IsSecret(guid) and NpcIDFromGUID(guid) or nil
    local prof, why = GatherProfForNpc(npcID)
    -- WoW: Forever: a live mob goes by PB's Classic-era list and what play
    -- has shown, but on a corpse the game's own line has the final say: it
    -- names the profession, also for a mob nothing else knows, and with no
    -- line the corpse cannot be gathered (done already, or Forever
    -- differs from the list)
    local gameLine
    if data and UnitIsDead(unit) then
        prof, gameLine = GameGatherProf(data)
        why = "the game's corpse line"
    end
    if not prof then return end

    local level = UnitLevel(unit)
    if IsSecret(level) then return end
    local req, reqStr
    if level and level < 0 then
        reqStr = "??"
    else
        req = RequiredGatherSkill(level)
        if not req then return end
        reqStr = tostring(req)
    end

    local requires, yours = GatherLines(prof, req, reqStr)
    if not requires then return end
    tip:AddLine(requires)
    if yours then tip:AddLine(yours) end
    -- Skinning only: mining yields ore and herbalism yields herb, which the
    -- "Requires" line already implies, so a yield line there is just noise.
    -- Gated to actual skinners unless "Unlearned too" is on: "show for
    -- unlearned" governs the Requires line, not this.
    local loot
    if prof == "Skinning" and ShowLootFor("Skinning") then
        loot = AddSkinLoot(tip, npcID)
    end
    tip:Show()
    local name = UnitName(unit)
    NoteGather({ kind = UnitIsDead(unit) and "corpse" or "mob",
                 name = (type(name) == "string" and not IsSecret(name)) and name or "?",
                 npcID = npcID, level = level, shown = requires, yours = yours,
                 why = why, gameLine = gameLine, loot = loot })
end

function TSF:HookUnitTooltip()
    if self._hookedUnitTooltip then return end
    self._hookedUnitTooltip = true
    if addon.Source and addon.Source.TOOLTIP_DATA then
        -- WoW: Forever builds unit tooltips from tooltip data and has no
        -- OnTooltipSetUnit (as for items, 3a)
        TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Unit, function(tip, data)
            if tip == GameTooltip then AddUnitGatherLines(tip, data) end
        end)
    else
        HookTooltipScript(GameTooltip, "OnTooltipSetUnit", function(tip) AddUnitGatherLines(tip) end)
    end
end

-- World nodes (ore veins / herbs) are GameObjects, not units, so
-- OnTooltipSetUnit never fires. Match the node name against a static name->skill
-- table (ProfBuddy.MiningNodes / HerbNodes). See DESIGN-NOTES.md for why this
-- runs on a throttled OnUpdate and re-appends idempotently.
function TSF:HookNodeTooltip()
    if self._hookedNodeTooltip then return end
    self._hookedNodeTooltip = true

    -- Re-append our line if it's not currently in the tooltip (the client
    -- rebuilds node tooltips across frames and wipes appended lines).
    -- per tooltip: the node and its line count after PB's lines
    local nodeAdded = {}
    local function tryAppend(tip)
        if not (addon.db and addon.db.settings) then return end
        if addon.db.settings.gatherSkillTooltip == false then return end
        if tip:GetUnit() then return end                 -- units handled elsewhere
        if tip.GetItem and tip:GetItem() then return end -- item tooltips
        local tname = tip:GetName()
        if not tname then return end
        local fs = _G[tname .. "TextLeft1"]
        local nodeName = fs and fs:GetText()
        if not nodeName or IsSecret(nodeName) or nodeName == "" then return end
        local prof, req
        if addon.MiningNodes and addon.MiningNodes[nodeName] then prof, req = "Mining", addon.MiningNodes[nodeName]
        elseif addon.HerbNodes and addon.HerbNodes[nodeName] then prof, req = "Herbalism", addon.HerbNodes[nodeName] end
        if not prof then return end
        local requires, yours = GatherLines(prof, req)
        if not requires then return end
        -- Overwrite the game's "Requires <prof>" line in place; ensure "Your" exists.
        local reqDone, yourDone, gameLine = false, false, nil
        for i = 2, tip:NumLines() do
            local fs = _G[tname .. "TextLeft" .. i]
            local txt = fs and fs:GetText()
            if txt and not IsSecret(txt) then
                if txt == requires then
                    reqDone = true
                elseif (not reqDone) and txt:find(prof, 1, true) and not txt:find("Your ", 1, true) then
                    gameLine = PlainText(txt)
                    fs:SetText(requires); reqDone = true
                end
                if yours then
                    if txt == yours then
                        yourDone = true
                    elseif txt:find("Your " .. prof, 1, true) then
                        -- stale value from a live skill-up: update in place, no dupe
                        fs:SetText(yours); yourDone = true
                    end
                end
            end
        end
        -- Once per showing, even when PB cannot read its lines back (a
        -- secret line, say): the same cap as the camp line (m4ru 11-23,
        -- after the Fishing Rack). Added again only after the tooltip lost
        -- lines (the game rebuilt it, or it was shown anew) or names
        -- another node.
        local n = tip:NumLines()
        local mark = nodeAdded[tip]
        local capped = mark and mark.name == nodeName and n >= mark.lines
        if not reqDone and not capped then tip:AddLine(requires) end
        if yours and not yourDone and not capped then tip:AddLine(yours) end
        -- the loot list, once: the client's rebuild wipes it with our
        -- other lines, so its heading marks whether it is still there
        local loot
        if ShowLootFor(prof) then
            local word = NODE_HEAD[prof] or "Gathers into"
            local present = false
            for i = 2, tip:NumLines() do
                local fs = _G[tname .. "TextLeft" .. i]
                local txt = fs and fs:GetText()
                if txt and not IsSecret(txt) and txt:sub(1, #word) == word then present = true; break end
            end
            if present or capped then
                loot = addon.db.lastGather and addon.db.lastGather.name == nodeName and addon.db.lastGather.loot
            else
                loot = AddNodeLoot(tip, nodeName, prof)
            end
        end
        if not capped and tip:NumLines() > n then
            nodeAdded[tip] = { name = nodeName, lines = tip:NumLines() }
        end
        tip:Show()
        NoteGather({ kind = "node", name = nodeName, shown = requires, yours = yours,
                     why = "node table", gameLine = gameLine, loot = loot })
    end

    -- Placed camp items (WoW: Forever, 2.2.2): the object's tooltip shows
    -- the item's name (First Aid Kit, Camp Tent; m4ru 2026-11-20). Its
    -- benefit is the item's use spell text, read from the game, which fills
    -- in the numbers for your level. Only the benefit (m4ru): the text stops
    -- at its first blank line, without "Requires a Campfire nearby.". The
    -- names come from PB's Camping recipes, so TBC Anniversary has none.
    local campByName, campNameless, campText, campAsked
    local campAdded = {}  -- per tooltip: the name and its line count after PB's line
    local function campItem(name)
        if not campByName then
            campByName, campNameless, campText, campAsked = {}, {}, {}, {}
            local RDB = addon.RecipeDB
            for _, recipes in pairs(RDB and RDB.data or {}) do
                for rname, r in pairs(recipes) do
                    if r.category == "Camping" and (r.itemID or 0) > 0 then
                        campByName[rname] = r.itemID
                        campNameless[r.itemID] = true
                    end
                end
            end
        end
        if campByName[name] then return campByName[name] end
        -- the item's own name, in the game's language ("Basic Campfire Kit"
        -- is made by "Basic Campfire")
        if next(campNameless) and C_Item and C_Item.GetItemNameByID then
            for itemID in pairs(campNameless) do
                local iname = C_Item.GetItemNameByID(itemID)
                if type(iname) == "string" and not IsSecret(iname) and iname ~= "" then
                    campByName[iname] = itemID
                    campNameless[itemID] = nil
                elseif C_Item.RequestLoadItemDataByID and not campAsked[itemID] then
                    campAsked[itemID] = true
                    C_Item.RequestLoadItemDataByID(itemID)
                end
            end
        end
        return campByName[name]
    end

    -- nil until the game has the text: the next pass asks again
    local function campBenefit(itemID)
        if campText[itemID] then return campText[itemID] end
        if not (C_Item and C_Item.GetItemSpell and C_Spell and C_Spell.GetSpellDescription) then return end
        local _, spellID = C_Item.GetItemSpell(itemID)
        if not spellID then
            if C_Item.RequestLoadItemDataByID and not campAsked[itemID] then
                campAsked[itemID] = true
                C_Item.RequestLoadItemDataByID(itemID)
            end
            return
        end
        local text = C_Spell.GetSpellDescription(spellID)
        if type(text) ~= "string" or IsSecret(text) or text == "" then
            -- empty until the spell's data loads (Camp Chair, m4ru 11-21)
            if C_Spell.RequestLoadSpellData and not campAsked[-spellID] then
                campAsked[-spellID] = true
                C_Spell.RequestLoadSpellData(spellID)
            end
            return
        end
        text = text:gsub("\r", ""):match("^(.-)\n%s*\n") or text
        text = text:gsub("%s*Requires a Campfire nearby%.", "")
        text = text:match("^%s*(.-)%s*$")
        if text == "" then return end
        -- A duration comes with the game's word code: the Fishing Rack's
        -- "for 1 |4hour:hrs;" (m4ru's /run, 2026-11-23). The tooltip line
        -- reads back without it, so PB never found its own line and added
        -- it again 20 times a second (Hircus, 2.2.2). The number before
        -- the code picks the word, the first for 1.
        text = text:gsub("(%d*)(%s*)|4([^:;]*):([^:;]*)[^;]*;", function(n, sp, one, many)
            return n .. sp .. (tonumber(n) == 1 and one or many)
        end)
        campText[itemID] = text
        return text
    end

    -- A camp name can also be a world object's: every town smithy has an
    -- Anvil (m4ru 2026-11-22), and the game shows both as the name alone.
    -- Data/Forever/CampWorld.lua has where those world objects stand
    -- (VMaNGOS), so the line is skipped within CAMP_NEAR yards of one; a
    -- tooltip can come up from across a smithy. Where the game gives no
    -- position, such a name gets no line.
    local CAMP_NEAR = 60
    local function nearWorldTwin(name)
        local spots = addon.CampWorld and addon.CampWorld[name]
        if not spots then return false end
        local x, y, _, map
        if UnitPosition then x, y, _, map = UnitPosition("player") end
        if type(x) ~= "number" or type(y) ~= "number" or IsSecret(x) or IsSecret(y) then return true end
        local pts = spots[map]
        if not pts then return false end
        local r2 = CAMP_NEAR * CAMP_NEAR
        for i = 1, #pts - 1, 2 do
            local dx, dy = pts[i] - x, pts[i + 1] - y
            if dx * dx + dy * dy <= r2 then return true end
        end
        return false
    end

    local function tryCamp(tip)
        local S = addon.db and addon.db.settings
        if not S or S.campBenefitTooltip == false then return end
        if tip:GetUnit() then return end
        if tip.GetItem and tip:GetItem() then return end
        local tname = tip:GetName()
        if not tname then return end
        local fs = _G[tname .. "TextLeft1"]
        local name = fs and fs:GetText()
        if not name or IsSecret(name) or name == "" then return end
        local itemID = campItem(name)
        if not itemID or nearWorldTwin(name) then return end
        local text = campBenefit(itemID)
        if not text then return end
        local n = tip:NumLines()
        for i = 2, n do
            local line = _G[tname .. "TextLeft" .. i]
            local txt = line and line:GetText()
            if txt and not IsSecret(txt) and txt == text then return end
        end
        -- Once per showing, even when the line does not read back: added
        -- again only after the tooltip lost lines (the game rebuilt it, or
        -- it was shown anew) or names something else.
        local mark = campAdded[tip]
        if mark and mark.name == name and n >= mark.lines then return end
        tip:AddLine(text, 0.1, 1, 0.1, true)
        campAdded[tip] = { name = name, lines = tip:NumLines() }
        tip:Show()
    end

    local acc = 0
    GameTooltip:HookScript("OnUpdate", function(tip, elapsed)
        acc = acc + (elapsed or 0)
        if acc < 0.05 then return end        -- ~20x/sec; re-adds fast if the client wipes it
        acc = 0
        tryAppend(tip)
        tryCamp(tip)
    end)
end

function TSF:HookItemTooltip()
    if self._hookedTooltip then return end

    -- Compact "Bob, Carol, +2" string of class-colored knower names.
    local function knowerStr(list)
        local parts = {}
        for i, k in ipairs(list) do
            if i > 3 then
                table.insert(parts, "|cff888888+" .. (#list - 3) .. "|r")
                break
            end
            table.insert(parts, k.cc .. k.name .. "|r")
        end
        return table.concat(parts, ", ")
    end

    -- Compact colored skill-up range appended after the recipe name in each
    -- "Used in" line, e.g. "225/245/255/265" with the four thresholds in the
    -- SAME orange/yellow/green/grey tier colors the detail panel uses (see
    -- SkillRangeDetailed). Reusing that palette means the color reads as the
    -- familiar skill-up curve, not a new meaning. A flat range (never greys
    -- out) collapses to one orange number; empty when a recipe has no range.
    -- Note: RANGE_NUMBERS_HIDDEN is empty, so every static range is trusted; if
    -- a profession is ever re-added there, gate this on profName too.
    local RANGE_COLORS = { "|cffff8000", "|cffffff00", "|cff00ff00", "|cff808080" }
    local function skillTag(range)
        if addon.db.settings.tooltipShowSkillRange == false then return "" end
        if type(range) ~= "table" or not range[1] then return "" end
        if range[4] and range[1] == range[4] then
            return " " .. RANGE_COLORS[1] .. range[1] .. "|r"
        end
        local parts = {}
        for i = 1, 4 do
            if range[i] then parts[#parts + 1] = RANGE_COLORS[i] .. range[i] .. "|r" end
        end
        if #parts == 0 then return "" end
        return " " .. table.concat(parts, "|cff5a5a5a/|r")
    end

    HookItemTooltip(function(tip)
        -- Random-enchant line for ANY item tooltip (chat link, bags, AH, etc.):
        -- 2.5.x omits "<Random enchantment>" from a bare item link/ID, so append
        -- it for known random-property crafted items ("<Random additional
        -- stats>" on WoW: Forever). Idempotent: never doubles the game's own
        -- line. Independent of the Used-in setting below.
        local reLink = TooltipItemLink(tip)
        local reID = reLink and addon:ItemIDFromLink(reLink)
        if reID then self:AppendRandomEnchantLine(tip, reID) end

        if not addon.db.settings.tooltipShowUsedIn then return end
        if not RDB then return end

        local itemLink = TooltipItemLink(tip)
        if not itemLink then return end
        local itemID = addon:ItemIDFromLink(itemLink)
        if not itemID then return end

        local usedIn = RDB:GetRecipesUsingReagent(itemID)
        if not usedIn or #usedIn == 0 then return end

        -- Build alt-aware sorted list
        local currentKey = addon:PlayerKey()
        local currentChar = DS and DS:GetCharacter(currentKey)
        local allChars = DS and DS:GetAllCharacters() or {}

        local currentProfs = {}
        if currentChar and currentChar.professions then
            for profName, _ in pairs(currentChar.professions) do
                currentProfs[profName] = true
            end
        end

        local showAltInTooltips = addon.db.settings.showAltInTooltips

        -- Deduplicate by recipeName+profName and determine who knows each
        local seen = {}
        local entries = {}
        for _, info in ipairs(usedIn) do
            local key = info.profName .. ":" .. info.recipeName
            -- Skip recipes only the other faction can obtain. The reverse index
            -- stores no source data, so resolve the full recipe to check it --
            -- the same VisibleSources rule the recipe browser already applies,
            -- which is why the browser hid these and this tooltip did not.
            local rdbInfo = RDB.data and RDB.data[info.profName]
                            and RDB.data[info.profName][info.recipeName]
            if rdbInfo and FactionHiddenRecipe(rdbInfo) then
                seen[key] = true
            elseif not addon:ProfessionForClass(info.profName) then
                seen[key] = true     -- another class's profession (rogue Poisons)
            elseif not seen[key] then
                seen[key] = true
                local tier = PROF_TIER[info.profName] or 99

                -- Check: does the current character know this recipe?
                -- No Smelting -> Mining alias: Scanner remaps "Mining" to
                -- "Smelting" before storing, so smelting recipes only ever
                -- live under "Smelting".
                local currentKnows = false
                if currentChar and currentChar.professions then
                    local pd = currentChar.professions[info.profName]
                    if pd and pd.recipes and pd.recipes[info.recipeName] then
                        currentKnows = true
                    end
                end

                -- Who else knows this recipe? Split alts (local) from
                -- friends (remote) so friends are never hidden behind an
                -- alt, and the two can be shown as distinct groups.
                local altKnowers = {}
                local friendKnowers = {}
                local showRemoteInTips = addon.db.settings.showRemoteInTooltips
                -- A class-only profession is shown for you alone, never for an
                -- alt or a friend who has it.
                if not currentKnows and (showAltInTooltips or showRemoteInTips)
                   and not addon.CLASS_PROFS[info.profName] then
                    for charKey, charData in pairs(allChars) do
                        if not addon:SameKey(charKey, currentKey)
                           and addon:ShowsFaction(charData, charKey)
                           and charData.professions then
                            local pd = charData.professions[info.profName]
                            local knows = (pd and pd.recipes and pd.recipes[info.recipeName]) and true or false
                            if knows then
                                local short = addon:ShortName(charKey)
                                local cc = addon:ClassColor(charData.class or "WARRIOR")
                                if charData.isRemote then
                                    if showRemoteInTips then
                                        table.insert(friendKnowers, { name = short, cc = cc })
                                    end
                                elseif showAltInTooltips then
                                    table.insert(altKnowers, { name = short, cc = cc })
                                end
                            end
                        end
                    end
                end

                table.insert(entries, {
                    recipeName    = info.recipeName,
                    profName      = info.profName,
                    count         = info.count,
                    skillRange    = info.skillRange,
                    isCurrent     = currentProfs[info.profName] or false,
                    tier          = tier,
                    currentKnows  = currentKnows,
                    altKnowers    = altKnowers,
                    friendKnowers = friendKnowers,
                })
            end
        end

        -- Partition into tiers: you know / an alt knows / a friend knows /
        -- nobody. A recipe known by both an alt and a friend lands in both,
        -- so a friend is never hidden behind an alt (option B).
        local ownEntries = {}
        local altEntries = {}
        local friendEntries = {}
        local nobodyEntries = {}
        for _, e in ipairs(entries) do
            if e.currentKnows then
                table.insert(ownEntries, e)
            else
                local placed = false
                if #e.altKnowers > 0 then
                    table.insert(altEntries, e)
                    placed = true
                end
                if #e.friendKnowers > 0 then
                    table.insert(friendEntries, e)
                    placed = true
                end
                if not placed then
                    table.insert(nobodyEntries, e)
                end
            end
        end

        local function sortEntries(t)
            table.sort(t, function(a, b)
                if a.tier ~= b.tier then return a.tier < b.tier end
                if a.profName ~= b.profName then return a.profName < b.profName end
                return a.recipeName < b.recipeName
            end)
        end
        sortEntries(ownEntries)
        sortEntries(altEntries)
        sortEntries(friendEntries)
        sortEntries(nobodyEntries)

        local maxOwn = addon.db.settings.tooltipMaxOwn or 16
        local maxAlt = addon.db.settings.tooltipMaxAlt or 16
        local maxOther = addon.db.settings.tooltipMaxOther or 5
        -- 16+ means uncapped; friends reuse the alt cap
        local shownOwn = maxOwn >= 16 and #ownEntries or math.min(#ownEntries, maxOwn)
        local shownAlt = maxAlt >= 16 and #altEntries or math.min(#altEntries, maxAlt)
        local shownFriend = maxAlt >= 16 and #friendEntries or math.min(#friendEntries, maxAlt)
        local shownOther = math.min(#nobodyEntries, maxOther)

        if shownOwn == 0 and shownAlt == 0 and shownFriend == 0 and shownOther == 0 then return end

        tip:AddLine(" ")
        tip:AddLine("----------------", 0.3, 0.3, 0.35)
        tip:AddLine("Used in (ProfessionBuddy):", 1, 0.82, 0)

        -- Section 1: You know (green)
        if shownOwn > 0 then
            for i = 1, shownOwn do
                local e = ownEntries[i]
                local line = "|cff00ff00" .. e.profName .. "|r - " .. e.recipeName .. skillTag(e.skillRange)
                if e.count > 1 then
                    line = line .. " (x" .. e.count .. ")"
                end
                tip:AddLine(line, 1, 1, 1)
            end
            if #ownEntries > shownOwn then
                tip:AddLine("|cff666666... and " .. (#ownEntries - shownOwn) .. " more|r")
            end
        end

        -- Section 2: An alt knows (yellow), listing all alt knowers
        if shownAlt > 0 then
            if shownOwn > 0 then tip:AddLine(" ") end
            tip:AddLine("Alts:", 0.9, 0.82, 0.2)
            for i = 1, shownAlt do
                local e = altEntries[i]
                local line = "|cffffff00" .. e.profName .. "|r - " .. e.recipeName .. skillTag(e.skillRange)
                    .. "  " .. knowerStr(e.altKnowers)
                if e.count > 1 then
                    line = line .. " (x" .. e.count .. ")"
                end
                tip:AddLine(line, 1, 1, 1)
            end
            if #altEntries > shownAlt then
                tip:AddLine("|cff666666... and " .. (#altEntries - shownAlt) .. " more|r")
            end
        end

        -- Section 3: A friend knows (light blue), listing all friend knowers
        if shownFriend > 0 then
            if shownOwn > 0 or shownAlt > 0 then tip:AddLine(" ") end
            tip:AddLine("Friends:", 0.5, 0.75, 1)
            for i = 1, shownFriend do
                local e = friendEntries[i]
                local line = "|cff80c8ff" .. e.profName .. "|r - " .. e.recipeName .. skillTag(e.skillRange)
                    .. "  " .. knowerStr(e.friendKnowers)
                if e.count > 1 then
                    line = line .. " (x" .. e.count .. ")"
                end
                tip:AddLine(line, 1, 1, 1)
            end
            if #friendEntries > shownFriend then
                tip:AddLine("|cff666666... and " .. (#friendEntries - shownFriend) .. " more|r")
            end
        end

        -- Section 4: Nobody knows (grey)
        if shownOther > 0 then
            if shownOwn > 0 or shownAlt > 0 or shownFriend > 0 then tip:AddLine(" ") end
            for i = 1, shownOther do
                local e = nobodyEntries[i]
                local line = "|cff888888" .. e.profName .. "|r - " .. e.recipeName .. skillTag(e.skillRange)
                if e.count > 1 then
                    line = line .. " (x" .. e.count .. ")"
                end
                tip:AddLine(line, 1, 1, 1)
            end
            if #nobodyEntries > shownOther then
                tip:AddLine("|cff666666... and " .. (#nobodyEntries - shownOther) .. " more|r")
            end
        end

        tip:AddLine("----------------", 0.3, 0.3, 0.35)

        tip:Show()
    end)

    -- "Craftable by" tooltip: shows which alts can craft the hovered item
    HookItemTooltip(function(tip)
        if not (addon.db.settings.showAltInTooltips
                or addon.db.settings.showRemoteInTooltips) then return end
        if not DS then return end
        if not RDB then return end

        local itemLink = TooltipItemLink(tip)
        if not itemLink then return end
        local itemID = addon:ItemIDFromLink(itemLink)
        if not itemID then return end

        local recipeInfo = RDB:GetRecipeForItem(itemID)
        if not recipeInfo then return end

        local recipeName = recipeInfo.recipeName
        local profName = recipeInfo.profName
        local currentKey = addon:PlayerKey()
        local allChars = DS:GetAllCharacters()

        local showRemote = addon.db.settings.showRemoteInTooltips
        local showAlts = addon.db.settings.showAltInTooltips

        -- Smelting recipes are stored under "Smelting" (Scanner remaps the
        -- game's "Mining" before storing), so one profession key is enough.
        local crafters = {}
        for charKey, charData in pairs(allChars) do
            local isCurrent = addon:SameKey(charKey, currentKey)
            -- Alt and friend visibility are independent; you always count.
            local typeOK = isCurrent
                or (charData.isRemote and showRemote)
                or (not charData.isRemote and showAlts)
            if typeOK
               and (isCurrent or addon:ShowsFaction(charData, charKey))
               and (isCurrent or not addon.CLASS_PROFS[profName])
               and charData.professions then
                local profData = charData.professions[profName]
                if profData and profData.recipes and profData.recipes[recipeName] then
                    local classColor = addon:ClassColor(charData.class or "WARRIOR")
                    table.insert(crafters, {
                        key = charKey,
                        classColor = classColor,
                        skill = profData.skillLevel or 0,
                        profDisplay = profName,
                        isCurrent = isCurrent,
                    })
                end
            end
        end

        if #crafters == 0 then return end

        -- Split into locals (you + alts) and friends, shown as groups.
        local localCrafters, friendCrafters = {}, {}
        for _, c in ipairs(crafters) do
            if DS and DS:IsRemote(c.key) then
                table.insert(friendCrafters, c)
            else
                table.insert(localCrafters, c)
            end
        end
        table.sort(localCrafters, function(a, b)
            if a.isCurrent ~= b.isCurrent then return a.isCurrent end
            return a.key < b.key
        end)
        table.sort(friendCrafters, function(a, b) return a.key < b.key end)

        tip:AddLine(" ")
        tip:AddLine("Craftable by (ProfessionBuddy):", 1, 0.82, 0)
        for _, c in ipairs(localCrafters) do
            local short = addon:ShortName(c.key)
            local suffix = c.isCurrent and " |cff00ff00(you)|r" or ""
            tip:AddLine("  " .. c.classColor .. short .. "|r - " .. profName .. " " .. c.skill .. suffix, 1, 1, 1)
        end
        if #friendCrafters > 0 then
            tip:AddLine("Friends:", 0.5, 0.75, 1)
            for _, c in ipairs(friendCrafters) do
                local short = addon:ShortName(c.key)
                tip:AddLine("  " .. c.classColor .. short .. "|r - " .. profName .. " " .. c.skill, 1, 1, 1)
            end
        end

        tip:Show()
    end)

    -- "Disenchants into": what the hovered item disenchants into, with each
    -- material's chance and count, on every character's tooltips (a bank alt
    -- holds the gear an Enchanter breaks down). TBC Anniversary adds the
    -- Enchanting skill it needs, red when none of your characters has it;
    -- WoW: Forever needs none. On Forever, an item the 1.12 database does not
    -- list, or lists with a quality or level Forever changed, but Forever's
    -- own tables place (Data/Forever/Disenchant.lua estimates) says
    -- "estimate" on the right; and what you and friends got replaces the
    -- list once there is enough of it (Knowledge.lua DisenchantView). Only
    -- items the data lists or places, or someone disenchanted, get the
    -- section. Registered after Held by so it sits below it.
    local function disenchantSection(tip)
        if addon.db.settings.tooltipShowDisenchant == false then return end
        local itemLink = TooltipItemLink(tip)
        local itemID = itemLink and addon:ItemIDFromLink(itemLink)
        local group, estimate = nil, false
        if itemID then group, estimate = self:DisenchantGroup(itemID) end
        local KN = addon.Knowledge   -- WoW: Forever only
        local view = itemID and KN and KN:DisenchantView(itemID, group, estimate)
        if not (group or view) then return end
        local mats = addon.Disenchant and addon.Disenchant.materials or {}
        tip:AddLine(" ")
        local head = "Disenchants into (ProfessionBuddy):"
        if view then
            if view.note then
                tip:AddDoubleLine(view.head, view.note, 1, 0.82, 0, 0.6, 0.6, 0.6)
            else
                tip:AddLine(view.head, 1, 0.82, 0)
            end
        elseif group.skill then
            local can = self:BestEnchantingSkill() >= group.skill
            if can then
                tip:AddDoubleLine(head, "Requires Enchanting " .. group.skill, 1, 0.82, 0, 0.7, 0.7, 0.7)
            else
                tip:AddDoubleLine(head, "Requires Enchanting " .. group.skill, 1, 0.82, 0, 1, 0.25, 0.25)
            end
        else
            tip:AddLine(head, 1, 0.82, 0)
        end
        for _, row in ipairs(view and view.rows or group.loot or {}) do
            local id, pct, lo, hi = row[1], row[2], row[3], row[4]
            local mat = mats[id]
            local name = GetItemInfo(id) or (mat and mat[1]) or row.name or ("item:" .. id)
            local qc = ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[mat and mat[2] or row.q or 1]
            local r, g, b = 1, 1, 1
            if qc then r, g, b = qc.r, qc.g, qc.b end
            local count = (lo == hi) and tostring(lo) or (lo .. "-" .. hi)
            if pct then
                tip:AddDoubleLine("  " .. name .. " " .. count, pct .. "%", r, g, b, 1, 1, 1)
            elseif pct == false then
                tip:AddDoubleLine("  " .. name .. " " .. count, "not seen yet", r, g, b, 0.6, 0.6, 0.6)
            else
                tip:AddLine("  " .. name .. " " .. count, r, g, b)
            end
        end
        tip:Show()
    end

    -- Waylaid Supplies crates and Craftsman's Writs (WoW: Forever, TEST-c
    -- items 4 and 5; Data/Forever/Waylaid.lua and Writs.lua): what filling
    -- one costs, priced by Prices.lua (auction, vendor, or the cheaper of
    -- buying and crafting), "?" when the item has no price. A writ also
    -- shows its own auction price. Rewards come in a later update (option A,
    -- 2026-11-08: no Forever reward data yet). Off with Show prices.
    -- A Waylaid Crate takes any one bundle from a list (2.2.0 TEST-c2,
    -- Hircus): each bundle with its cost, and the cheapest is the fill cost.
    HookItemTooltip(function(tip)
        local P = addon.Prices
        if not (P and P:Enabled()) then return end
        if not (addon.Waylaid or addon.Writs or addon.WaylaidBundles) then return end
        local itemLink = TooltipItemLink(tip)
        local itemID = itemLink and addon:ItemIDFromLink(itemLink)
        if not itemID then return end
        -- unopened (a plain Waylaid Crate, a Sealed writ; TEST-c5): it asks
        -- for nothing yet, so only what it sells for, when PB has a price
        if addon.WaylaidUnopened and addon.WaylaidUnopened[itemID] then
            local sell = P:AuctionPrice(itemID)
            if sell then
                tip:AddLine(" ")
                tip:AddDoubleLine("Auction price (ProfessionBuddy):", P:Money(sell), 1, 0.82, 0, 1, 1, 1)
                tip:Show()
            end
            return
        end
        local bundles = addon.WaylaidBundles and addon.WaylaidBundles[itemID]
        if bundles then
            local rows, best = {}, nil
            for _, b in ipairs(bundles) do
                local mp = P:MaterialPrice(b[1])
                local row = { b = b, cost = mp.unit and mp.unit * b[2], partial = mp.partial }
                rows[#rows + 1] = row
                if row.cost and (not best or row.cost < best.cost) then best = row end
            end
            local function money(row)
                if not row.cost then return "|cffff4444?|r" end
                return P:Money(row.cost) .. (row.partial and "+" or "")
            end
            tip:AddLine(" ")
            tip:AddDoubleLine("Fill cost (ProfessionBuddy):", best and money(best) or "|cffff4444?|r", 1, 0.82, 0, 1, 1, 1)
            for _, row in ipairs(rows) do
                local name = GetItemInfo(row.b[1]) or row.b[3]
                tip:AddDoubleLine("  " .. row.b[2] .. " x " .. name, money(row), 0.9, 0.9, 0.9, 1, 1, 1)
            end
            tip:AddLine("  Any one of these fills it; the cheapest is the fill cost.", 0.5, 0.5, 0.5, true)
            -- it sells at auction too (TEST-c4): fill it or sell it
            local sell = P:AuctionPrice(itemID)
            if sell then tip:AddDoubleLine("  Crate at auction", P:Money(sell), 0.9, 0.9, 0.9, 1, 1, 1) end
            tip:AddLine("  Reward details: coming in a later update.", 0.5, 0.5, 0.5)
            tip:Show()
            return
        end
        local writ = addon.Writs and addon.Writs[itemID]
        local need = (addon.Waylaid and addon.Waylaid[itemID]) or writ
        if not need then return end
        local item, count = need[1], need[2]
        local mp = P:MaterialPrice(item)
        -- the baked name until the game has loaded the item (m4ru, TEST-c4:
        -- "200 x item:8069")
        local name = GetItemInfo(item) or need[4] or ("item:" .. item)
        local cost = mp.unit and (P:Money(mp.unit * count) .. (mp.partial and "+" or "")) or "|cffff4444?|r"
        tip:AddLine(" ")
        tip:AddDoubleLine("Fill cost (ProfessionBuddy):", cost, 1, 0.82, 0, 1, 1, 1)
        tip:AddLine("  " .. count .. " x " .. name, 0.9, 0.9, 0.9)
        if writ then
            local sell = P:AuctionPrice(itemID)
            if sell then tip:AddDoubleLine("  Writ at auction", P:Money(sell), 0.9, 0.9, 0.9, 1, 1, 1) end
        end
        tip:AddLine("  Reward details: coming in a later update.", 0.5, 0.5, 0.5)
        tip:Show()
    end)

    -- "Held by" tooltip: who holds the hovered item, in bags and bank. You,
    -- your alts, and friends who share their bags, following the same Show in
    -- tooltips boxes as Craftable by (guildmates never share bags or bank).
    -- Every item tooltip PB shows (its reagent and Material Calculator rows
    -- too) gets this one section.
    HookItemTooltip(function(tip)
        local S = addon.db.settings
        local showAlts, showRemote = S.showAltInTooltips, S.showRemoteInTooltips
        if not (showAlts or showRemote) then return end
        if not DS then return end
        local itemLink = TooltipItemLink(tip)
        local itemID = itemLink and addon:ItemIDFromLink(itemLink)
        if not itemID then return end
        local lines = self:HeldByLines(itemID, showAlts, showRemote)
        if #lines == 0 then return end

        local max = S.tooltipMaxHeldBy or 8
        local shown = max >= 21 and #lines or math.min(#lines, max)
        tip:AddLine(" ")
        tip:AddLine("Held by (ProfessionBuddy):", 1, 0.82, 0)
        local friendsHeader = false
        for i = 1, shown do
            local l = lines[i]
            if l.isRemote and not friendsHeader then
                tip:AddLine("Friends:", 0.5, 0.75, 1)
                friendsHeader = true
            end
            tip:AddLine("  " .. l.text, 1, 1, 1)
        end
        if #lines > shown then
            tip:AddLine("|cff666666... and " .. (#lines - shown) .. " more|r")
        end
        tip:Show()
    end)
    -- "Cooldowns": on an item made on a cooldown, who can make it and when
    -- they are ready (2.2.10). Same boxes and line limit as Held by; the
    -- friends' box covers guildmates here.
    HookItemTooltip(function(tip)
        local S = addon.db.settings
        local showAlts, showRemote = S.showAltInTooltips, S.showRemoteInTooltips
        if not (showAlts or showRemote) then return end
        local itemLink = TooltipItemLink(tip)
        local itemID = itemLink and addon:ItemIDFromLink(itemLink)
        if not itemID then return end
        local lines = self:CooldownLines(itemID, showAlts, showRemote)
        if #lines == 0 then return end

        local max = S.tooltipMaxHeldBy or 8
        local shown = max >= 21 and #lines or math.min(#lines, max)
        tip:AddLine(" ")
        tip:AddLine("Cooldowns (ProfessionBuddy):", 1, 0.82, 0)
        local header
        for i = 1, shown do
            local l = lines[i]
            local h = l.rel == "friend" and "Friends:" or l.rel == "guild" and "Guildmates:" or nil
            if h ~= header then
                tip:AddLine(h, 0.5, 0.75, 1)
                header = h
            end
            tip:AddLine("  " .. l.text, 1, 1, 1)
        end
        if #lines > shown then
            tip:AddLine("|cff666666... and " .. (#lines - shown) .. " more|r")
        end
        tip:Show()
    end)
    HookItemTooltip(disenchantSection)

    self._hookedTooltip = true
end

-- The recipes that make an item, when its tooltip gets the cooldown lines,
-- or nil. Every recipe for it has a cooldown (Gold Bar is also smelted) and
-- no cooldown recipe uses it as a material (each primal and essence makes
-- the next), so plain materials stay clean. Built on first use.
function TSF:CooldownItemRecipes(itemID)
    local C = addon.Cooldowns
    if not (C and RDB) then return nil end
    if not self._cdItems then
        local items, material = {}, {}
        for profName, recipes in pairs(RDB.data) do
            for _, info in pairs(recipes) do
                if info.spellID and C[info.spellID] then
                    if info.itemID and info.itemID > 0 then items[info.itemID] = true end
                    for _, r in ipairs(info.reagents or {}) do material[r.itemID] = true end
                end
            end
        end
        for id in pairs(items) do
            local refs = RDB:GetRecipesForItem(id)
            for _, ref in ipairs(refs) do
                local info = RDB.data[ref.profName][ref.recipeName]
                if not (info.spellID and C[info.spellID]) then refs = nil; break end
            end
            items[id] = not material[id] and refs or nil
        end
        self._cdItems = items
    end
    return self._cdItems[itemID]
end

-- The "Cooldowns" lines for one item: { rel, text }, you first, then your
-- alts, friends, and guildmates, by name within each. "Name - Ready" or
-- "Name - Ready in 5h 12m", worded as in Find a Crafter.
local COOLDOWN_REL = { you = 1, alt = 2, friend = 3, guild = 4 }
function TSF:CooldownLines(itemID, showAlts, showRemote)
    local out = {}
    local refs = self:CooldownItemRecipes(itemID)
    local CDP, SP = addon.CooldownsPanel, addon.ShufflePanel
    if not (refs and DS and CDP and SP) then return out end
    for charKey, charData in pairs(DS:GetAllCharacters() or {}) do
        local isCurrent = addon:SameKey(charKey, addon:PlayerKey())
        local typeOK = isCurrent
            or (charData.isRemote and showRemote)
            or (not charData.isRemote and showAlts)
        if typeOK and charData.professions
           and (isCurrent or addon:ShowsFaction(charData, charKey)) then
            local readyAt
            for _, ref in ipairs(refs) do
                local prof = charData.professions[ref.profName]
                local at = prof and prof.recipes and CDP:ReadyAt(charData, prof.recipes[ref.recipeName])
                if at and (not readyAt or at < readyAt) then readyAt = at end
            end
            local rel = readyAt and SP:Relation(charKey, charData)
            if rel then
                out[#out + 1] = { rel = rel, key = charKey,
                    text = addon:ClassColor(charData.class or "WARRIOR") .. addon:ShortName(charKey) .. "|r"
                        .. (isCurrent and " |cff00ff00(you)|r" or "") .. " - "
                        .. CDP:ReadyText(charData, readyAt) }
            end
        end
    end
    table.sort(out, function(a, b)
        if a.rel ~= b.rel then return COOLDOWN_REL[a.rel] < COOLDOWN_REL[b.rel] end
        return a.key < b.key
    end)
    return out
end

-- The disenchant group of an item (Data/Disenchant.lua) and whether it is
-- an estimate, or nil: an index from item ID to group, built on first use.
function TSF:DisenchantGroup(itemID)
    local D = addon.Disenchant
    if not D or not D.groups then return nil end
    if not self._deIndex then
        local index, est = {}, {}
        for _, g in pairs(D.groups) do
            for _, id in ipairs(g.items or {}) do index[id] = g end
            for _, id in ipairs(g.estimates or {}) do
                if not index[id] then index[id] = g; est[id] = true end
            end
        end
        self._deIndex, self._deEstimate = index, est
    end
    local g = self._deIndex[itemID]
    if not g then return nil end
    return g, self._deEstimate[itemID] == true
end

-- The highest Enchanting skill among your own characters (not friends'),
-- for the disenchant section's skill line.
function TSF:BestEnchantingSkill()
    local best = 0
    for _, char in pairs(DS and DS:GetAllCharacters() or {}) do
        if type(char) == "table" and not char.isRemote and type(char.professions) == "table" then
            local e = char.professions.Enchanting
            if e and (e.skillLevel or 0) > best then best = e.skillLevel end
        end
    end
    return best
end

-- A held count as Held by writes it: "68 (Bags 5, Bank 63)", dropping a
-- side that holds none ("63 (Bank)").
function TSF:HeldCount(bags, bank)
    local where
    if bags > 0 and bank > 0 then
        where = "Bags " .. bags .. ", Bank " .. bank
    elseif bags > 0 then
        where = "Bags"
    else
        where = "Bank"
    end
    return (bags + bank) .. " (" .. where .. ")"
end

-- The "Held by" lines for one item, in order: you, then your alts, then
-- friends, most held first within each. A line reads "Name 68 (Bags 5,
-- Bank 63)", dropping a side that holds none ("Name 63 (Bank)").
function TSF:HeldByLines(itemID, showAlts, showRemote)
    local currentKey = addon:PlayerKey()
    local you, alts, friends = {}, {}, {}
    for charKey, charData in pairs(DS:GetAllCharacters() or {}) do
        local inv = charData.inventory
        local bags = inv and inv.bags and inv.bags[itemID] or 0
        local bank = inv and inv.bank and inv.bank[itemID] or 0
        local isCurrent = addon:SameKey(charKey, currentKey)
        local typeOK = isCurrent
            or (charData.isRemote and showRemote)
            or (not charData.isRemote and showAlts)
        if bags + bank > 0 and typeOK
           and (isCurrent or addon:ShowsFaction(charData, charKey)) then
            local cc = addon:ClassColor(charData.class or "WARRIOR")
            local entry = {
                total = bags + bank, key = charKey, isRemote = charData.isRemote and true or false,
                text = cc .. addon:ShortName(charKey) .. "|r " .. self:HeldCount(bags, bank)
                    .. (isCurrent and " |cff00ff00(you)|r" or ""),
            }
            if isCurrent then
                you[1] = entry
            elseif entry.isRemote then
                friends[#friends + 1] = entry
            else
                alts[#alts + 1] = entry
            end
        end
    end
    local function byCount(a, b)
        if a.total ~= b.total then return a.total > b.total end
        return a.key < b.key
    end
    table.sort(alts, byCount)
    table.sort(friends, byCount)
    local out = {}
    for _, group in ipairs({ you, alts, friends }) do
        for _, e in ipairs(group) do out[#out + 1] = e end
    end
    return out
end

-- Hide a live Blizzard frame WITHOUT running its OnHide. CraftFrame's
-- OnHide calls CloseCraft(), and ProfessionsFrame's calls CloseTradeSkill(),
-- which would close the very session PB is about to show.
local function QuietHideFrame(frame)
    local onHide = frame:GetScript("OnHide")
    frame:SetScript("OnHide", nil)
    HideUIPanel(frame)
    if frame:IsShown() then frame:Hide() end
    frame:SetScript("OnHide", onHide)
end

-- May a gated (shared) default frame show right now? The Source decides
-- where it says so; Classic's only shared frame is the Craft window, which
-- shows for the hunter's Beast Training alone.
local function SharedFrameAllowed(frameName)
    local S = addon.Source
    if S.SharedFrameOpen then return S:SharedFrameOpen(frameName) end
    return S:IsPetTraining()
end

-- A shared frame that was open when PB took a profession (WoW: Forever's
-- profession book, when a profession is opened from it) goes away quietly.
-- Never in combat: the game blocks hiding Blizzard's window then (TEST-b:
-- K in combat shows the book, and Blizzard's book reopens the last
-- profession). It goes when combat ends (SuppressDefaultFrames,
-- PLAYER_REGEN_ENABLED).
-- force: also the profession book, which may show while no profession is
-- open (your saved list while you're dead)
function TSF:HideSharedFrames(force)
    if not (addon.Source.SharedFrameOpen and self._killedFrames) then return end
    if InCombatLockdown() then return end
    for frameName in pairs(addon.Source.SHARED_FRAMES or {}) do
        local frame = _G[frameName]
        if frame and self._killedFrames[frameName] and frame:IsShown()
           and (force or not SharedFrameAllowed(frameName)) then
            QuietHideFrame(frame)
        end
    end
end

-- Does a profession event open PB's window? Yes when PB replaces
-- Blizzard's window, when the player asked for both, or when PB's window is
-- already open (switching professions from PB's own tabs). Also while this
-- session still suppresses Blizzard's window: unticking Replace brings it
-- back only after a reload, and until then PB's window is the only one.
function TSF:OpensOnProfessionEvents()
    local s = addon.db and addon.db.settings or {}
    if s.replaceTradeSkill ~= false or s.openBesideBlizzard then return true end
    if self._suppressed then return true end
    return self.frame and self.frame:IsShown() and true or false
end

-- Unticking Replace brings Blizzard's window back only after a reload: the
-- suppression strips scripts and events that cannot be put back. Ask, so a
-- player can change other settings first and reload once.
function TSF:OfferReplaceReload()
    if not StaticPopupDialogs["PROFBUDDY_RELOAD_REPLACE"] then
        StaticPopupDialogs["PROFBUDDY_RELOAD_REPLACE"] = {
            text = "Blizzard's profession window comes back after a reload. Reload now?",
            button1 = "Reload",
            button2 = "Later",
            OnAccept = function() ReloadUI() end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
            preferredIndex = 3,
        }
    end
    StaticPopup_Show("PROFBUDDY_RELOAD_REPLACE")
end

function TSF:SuppressDefaultFrames()
    if not addon.db.settings.replaceTradeSkill then return end

    -- Called from Init AND from the settings checkbox, so the kill sweep has
    -- to be repeatable while the permanent installs (one ShowUIPanel hook,
    -- one ADDON_LOADED handler per target) happen exactly once: neither can
    -- ever be removed, so a second copy would live for the session.
    self._killedFrames = self._killedFrames or {}
    self._gateWaits = self._gateWaits or {}   -- frames that loaded in combat
    local killed = self._killedFrames

    local function DoKill(frame, frameName)
        if not frame or killed[frameName] then return end
        killed[frameName] = true
        -- 1. Strip all scripts so Hide()/Show() won't cascade into
        --    CloseTradeSkill(), play sounds, fire OnEvent, etc.
        frame:SetScript("OnShow", nil)
        frame:SetScript("OnHide", nil)
        frame:SetScript("OnEvent", nil)
        -- 2. Remove from UIPanelWindows so ShowUIPanel won't claim
        --    a panel slot for this frame.
        if UIPanelWindows then
            UIPanelWindows[frameName] = nil
        end
        -- 3. Unregister all events so Lua-side handlers never fire.
        frame:UnregisterAllEvents()
        -- 4. Override Show() so the frame can NEVER be made visible.
        frame.Show = function() end
        -- 5. Now safe to Hide() -- scripts are stripped, so no cascade.
        frame:Hide()
    end

    local QuietHide = QuietHideFrame

    -- A default frame SHARED with something PB does not replace is GATED,
    -- not killed. Blizzard's Craft window also runs the hunter's Beast
    -- Training, and killing it left hunters with no pet-training window at
    -- all. Its scripts and events stay intact because they run the
    -- pet-training UI; only Show() is intercepted, and it goes through for
    -- pet training alone. It leaves UIPanelWindows so ShowUIPanel shows it as
    -- a plain frame (at its own XML anchor, the top-left panel spot) instead
    -- of routing through Blizzard's secure panel manager, which would
    -- otherwise run this Lua override from secure code. UISpecialFrames keeps
    -- Escape closing it.
    local function DoGate(frame, frameName)
        if not frame or killed[frameName] then return end
        local S = addon.Source
        -- Blizzard's window first loaded in combat (WoW: Forever's K, 2.2.10):
        -- the game blocks moving, hiding, or showing it from addon code, so
        -- it stays Blizzard's until combat ends (gateWaits, below).
        if S.AdoptSharedFrame and InCombatLockdown() then
            self._gateWaits[frameName] = true
            return
        end
        killed[frameName] = true
        local reopen
        if frame:IsShown() and not SharedFrameAllowed(frameName) then
            QuietHide(frame)
        end
        -- Blizzard's panel manager keeps a frame it has shown as its own: it
        -- copies the layout to the frame's attributes and holds its slot, so
        -- clearing UIPanelWindows alone does not let go. Close it through the
        -- manager, clear the mark, and put an open book back. Never with
        -- SetScript on its OnShow: the game then runs Blizzard's OnShow as
        -- addon code, and K in the next fight is blocked (2.2.10 TEST-C).
        -- No profession is open here, so its OnHide has none to close.
        if S.AdoptSharedFrame and frame:GetAttribute("UIPanelLayout-defined") then
            reopen = frame:IsShown()
            if reopen then HideUIPanel(frame) end
            frame:SetAttribute("UIPanelLayout-defined", nil)
            frame:ClearAllPoints()   -- AdoptSharedFrame places it
        end
        if S.AdoptSharedFrame then
            S:AdoptSharedFrame(frame, UIPanelWindows and UIPanelWindows[frameName], function()
                -- The book's key while PB shows a profession: close PB.
                if self.frame and self.frame:IsShown() and not SharedFrameAllowed(frameName) then
                    self:Hide()   -- in combat, when combat ends (TSF:Hide)
                end
            end)
        end
        if UIPanelWindows then
            UIPanelWindows[frameName] = nil
        end
        local realShow = frame.Show
        local function GatedShow(f, ...)
            if SharedFrameAllowed(frameName) then
                if S.BeforeSharedShow then S:BeforeSharedShow(f) end
                return realShow(f, ...)
            end
        end
        frame.Show = GatedShow
        -- WoW: Forever's K in combat (2.1.0, option C): any call from PB's
        -- gate is addon code, and the game blocks showing the profession
        -- book from it in combat (ADDON_ACTION_BLOCKED, nothing opened). So
        -- during combat the frame keeps its own Show, what PB emptied is
        -- cleaned first (CleanSharedFrame), and K runs Blizzard's code alone;
        -- the gate comes back when combat ends, and a book left on its
        -- recipe page switches to the book page then.
        addon:RegisterEvent("PLAYER_REGEN_DISABLED", function()
            if rawget(frame, "Show") == GatedShow then frame.Show = nil end
            if S.CleanSharedFrame then S:CleanSharedFrame(frame, frameName) end
        end)
        addon:RegisterEvent("PLAYER_REGEN_ENABLED", function()
            if rawget(frame, "Show") == nil then frame.Show = GatedShow end
            if frame:IsShown() then
                if SharedFrameAllowed(frameName) then
                    if S.BeforeSharedShow then S:BeforeSharedShow(frame) end
                else
                    -- a profession opened during combat: PB's window has it
                    QuietHide(frame)
                end
            end
        end)
        table.insert(UISpecialFrames, frameName)
        if reopen then
            frame:Show()
        end
    end

    local shared = addon.Source.SHARED_FRAMES or {}
    local function Suppress(frame, frameName)
        if shared[frameName] then
            DoGate(frame, frameName)
        else
            DoKill(frame, frameName)
        end
    end

    -- Primary kill path: ADDON_LOADED fires when on-demand addon loads.
    local killTargets = addon.Source.DEFAULT_FRAMES
    for addonName, frameName in pairs(killTargets) do
        local frame = _G[frameName]
        if frame then
            Suppress(frame, frameName)
        elseif not self._suppressed then
            addon:RegisterEvent("ADDON_LOADED", function(_, name)
                if name ~= addonName then return end
                Suppress(_G[frameName], frameName)
            end)
        end
    end

    if self._suppressed then return end
    self._suppressed = true

    addon:RegisterEvent("PLAYER_REGEN_ENABLED", function()
        for frameName in pairs(self._gateWaits) do
            self._gateWaits[frameName] = nil
            DoGate(_G[frameName], frameName)
        end
    end)

    -- Safety net: if WoW dispatches TRADE_SKILL_SHOW to the default
    -- frame BEFORE our ADDON_LOADED handler fires, ShowUIPanel will
    -- have already shown it.  hooksecurefunc runs immediately after
    -- ShowUIPanel completes, so we catch and kill it with zero delay.
    -- (hooksecurefunc does NOT taint -- it appends a post-hook, unlike
    -- replacing the global function which was the previous approach.)
    hooksecurefunc("ShowUIPanel", function(frame)
        if not frame then return end
        local name = frame:GetName()
        if addon.Source:IsDefaultFrame(name) then
            Suppress(frame, name)
        end
    end)
end

----------------------------------------------------------------------
-- Custom dropdown widget (v6: supports prefix labels)
----------------------------------------------------------------------
local allDropdowns = {}

-- Most option buttons a dropdown list will show at once.
local MAX_DROPDOWN_OPTIONS = 16

local function CloseAllDropdowns()
    for _, dd in ipairs(allDropdowns) do
        dd.listFrame:Hide()
    end
end

-- Exposed so the main window (which hosts the Guild tab dropdown) can close any
-- open list on hide; the lists are UIParent children, not window children.
addon.CloseAllDropdowns = CloseAllDropdowns

-- Blizzard's red panel button drawn by hand, for a button that cannot take
-- UIPanelButtonTemplate. The enchant Craft button is secure, and the template
-- on a secure button kills its cast (see the enchant button below), so it gets
-- the template's own artwork instead: three slices of UI-Panel-Button-Up with
-- the template's TexCoords (Blizzard_SharedXML SecureUIPanelTemplates.xml,
-- the same on both clients), the -Down slices while pressed, -Disabled when it
-- cannot be used, and UIPanelButtonHighlightTexture on hover. The returned
-- function sets "up", "down" or "disabled".
local PANEL_BTN = "Interface\\Buttons\\UI-Panel-Button-"
local function DrawPanelButtonArt(btn, label)
    local L = btn:CreateTexture(nil, "BACKGROUND")
    L:SetSize(12, 22)
    L:SetPoint("TOPLEFT"); L:SetPoint("BOTTOMLEFT")
    local R = btn:CreateTexture(nil, "BACKGROUND")
    R:SetSize(12, 22)
    R:SetPoint("TOPRIGHT"); R:SetPoint("BOTTOMRIGHT")
    local M = btn:CreateTexture(nil, "BACKGROUND")
    M:SetPoint("TOPLEFT", L, "TOPRIGHT"); M:SetPoint("BOTTOMRIGHT", R, "BOTTOMLEFT")
    local hi = btn:CreateTexture(nil, "HIGHLIGHT")
    hi:SetTexture(PANEL_BTN .. "Highlight")
    hi:SetTexCoord(0, 0.625, 0, 0.6875)
    hi:SetBlendMode("ADD")
    hi:SetAllPoints()
    local text = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    text:SetPoint("CENTER")
    text:SetText(label)
    local current
    local function look(state)
        if state == current then return end
        current = state
        btn.lookState = state
        local file = PANEL_BTN .. (state == "down" and "Down" or state == "disabled" and "Disabled" or "Up")
        L:SetTexture(file); L:SetTexCoord(0, 0.09375, 0, 0.6875)
        R:SetTexture(file); R:SetTexCoord(0.53125, 0.625, 0, 0.6875)
        M:SetTexture(file); M:SetTexCoord(0.09375, 0.53125, 0, 0.6875)
        if state == "disabled" then
            text:SetTextColor(0.5, 0.5, 0.5)
            hi:SetAlpha(0)
        else
            text:SetTextColor(1, 0.82, 0)
            hi:SetAlpha(1)
        end
    end
    -- Hooks only: the secure click handler stays untouched.
    btn:HookScript("OnMouseDown", function() if current ~= "disabled" then look("down") end end)
    btn:HookScript("OnMouseUp", function() if current ~= "disabled" then look("up") end end)
    look("up")
    return look
end

-- A quantity box with a minus button on its left and a plus button on its
-- right, as Blizzard's TBC trade skill window has (TradeSkillDecrementButton
-- / TradeSkillIncrementButton). Classic uses Blizzard's own arrow buttons;
-- Modern uses PB's button style with - and +. Steps by one, 1 to 999 (the
-- order quantity cap). Returns the x offset and width left for the box.
local QTY_MIN, QTY_MAX = 1, 999
local function AddQtyStepButtons(parent, box, x, y, width, height)
    local function step(delta)
        local n = (tonumber(box:GetText()) or QTY_MIN) + delta
        if n < QTY_MIN then n = QTY_MIN elseif n > QTY_MAX then n = QTY_MAX end
        box:SetText(tostring(n))
        box:ClearFocus()
    end
    local function make(isPlus)
        local b
        if Theme:IsClassic() then
            b = CreateFrame("Button", nil, parent)
            local name = isPlus and "NextPage" or "PrevPage"
            b:SetNormalTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. name .. "-Up")
            b:SetPushedTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. name .. "-Down")
            b:SetDisabledTexture("Interface\\Buttons\\UI-SpellbookIcon-" .. name .. "-Disabled")
            b:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
        else
            b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
            b:SetText(isPlus and "+" or "-")
            b:SetNormalFontObject(GameFontNormalSmall)
        end
        b:SetSize(height, height)
        b:SetScript("OnClick", function() step(isPlus and 1 or -1) end)
        return b
    end
    local minus, plus = make(false), make(true)
    minus:SetPoint("TOPLEFT", parent, "TOPLEFT", x, y)
    plus:SetPoint("TOPLEFT", parent, "TOPLEFT", x + width - height, y)
    return x + height + 2, width - 2 * height - 4, minus, plus
end

local function CreateDropdown(parent, width, options, defaultVal, onChange, prefix, tooltip)
    local container = CreateFrame("Frame", nil, parent)
    container:SetSize(width, 20)
    container.prefix = prefix or ""

    local btn = CreateFrame("Button", nil, container)
    btn:SetSize(width, 20)
    btn:SetPoint("TOPLEFT", 0, 0)

    local btnBg = btn:CreateTexture(nil, "BACKGROUND")
    btnBg:SetAllPoints()
    Theme:Fill(btnBg, "dropdownButton")

    local btnBorder = CreateFrame("Frame", nil, btn, "BackdropTemplate")
    btnBorder:SetAllPoints()
    Theme:SetBackdrop(btnBorder, "dropdownButtonBorder")
    Theme:BorderColor(btnBorder, "dropdownButton")

    local btnText = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    btnText:SetPoint("LEFT", 6, 0)
    btnText:SetPoint("RIGHT", -14, 0)
    btnText:SetJustifyH("LEFT")

    if Theme:IsClassic() then
        -- Classic: the down arrow Blizzard's chat frame scroll button uses.
        local arrow = btn:CreateTexture(nil, "OVERLAY")
        arrow:SetTexture("Interface\\ChatFrame\\UI-ChatIcon-ScrollDown-Up")
        arrow:SetSize(16, 16)
        arrow:SetPoint("RIGHT", -1, 0)
    else
        local arrow = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        arrow:SetPoint("RIGHT", -4, 0)
        arrow:SetText("v")
        arrow:SetTextColor(0.6, 0.6, 0.6)
    end

    local listFrame = CreateFrame("Frame", nil, UIParent, "BackdropTemplate")
    listFrame:SetWidth(width)
    listFrame:SetFrameStrata("TOOLTIP")
    listFrame:SetFrameLevel(200)
    Theme:SetBackdrop(listFrame, "dropdownList")
    Theme:BackdropColor(listFrame, "dropdownList")
    Theme:BorderColor(listFrame, "dropdownList")
    listFrame:Hide()

    container.btn = btn
    container.btnText = btnText
    container.listFrame = listFrame
    container.optionBtns = {}
    container.selectedValue = defaultVal

    local function DisplayText(val)
        if container.prefix ~= "" then
            return container.prefix .. val
        end
        return val
    end

    -- A button with shrinkToFit set drops its label one font size when the
    -- label is wider than the button's text area (20 px of the width goes
    -- to the padding and the arrow); still too wide, it wraps as before.
    -- Materials sets it (m4ru 2026-12-20).
    local textW = width - 20
    function container:SetLabel(text)
        self.btnText:SetText(text)
        if self.shrinkToFit ~= true then return end
        local font, size, flags = GameFontNormalSmall:GetFont()
        if type(size) ~= "number" then return end
        local fs = self.btnText
        fs:SetFont(font, size, flags)
        local w = fs.GetUnboundedStringWidth and fs:GetUnboundedStringWidth() or fs:GetStringWidth()
        if type(w) == "number" and w > textW then fs:SetFont(font, size - 1, flags) end
    end

    btnText:SetText(DisplayText(defaultVal))

    -- An optional tooltip on the button, titled with the label (Materials)
    if tooltip then
        btn:SetScript("OnEnter", function(b)
            GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
            GameTooltip:SetText((container.prefix:gsub(":%s*$", "")))
            GameTooltip:AddLine(tooltip, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end

    -- Option buttons are POOLED. WoW frames are never garbage collected, so
    -- creating a fresh set per call (this runs three times per recipe-list
    -- refresh, and a refresh used to run per keystroke) leaked buttons,
    -- textures and font strings for the whole session. Reuse by index, hide
    -- the surplus, and skip the whole rebuild when the list has not changed.
    function container:SetOptions(opts)
        local shown = math.min(#opts, MAX_DROPDOWN_OPTIONS)
        local sig = table.concat(opts, "\1", 1, shown)
        if sig == self._optionSig then return end
        self._optionSig = sig

        self.listFrame:SetHeight(shown * 18 + 8)

        for i = 1, shown do
            local optBtn = self.optionBtns[i]
            if not optBtn then
                optBtn = CreateFrame("Button", nil, self.listFrame)
                optBtn:SetSize(width - 8, 18)
                optBtn:SetPoint("TOPLEFT", 4, -((i - 1) * 18) - 4)

                local optHighlight = optBtn:CreateTexture(nil, "HIGHLIGHT")
                optHighlight:SetAllPoints()
                Theme:Fill(optHighlight, "menuHover")

                local optText = optBtn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                optText:SetPoint("LEFT", 4, 0)
                optBtn.text = optText

                -- Reads the CURRENT value off the button, not an upvalue, so a
                -- recycled button never fires the option it used to hold.
                optBtn:SetScript("OnClick", function(b)
                    local val = b.value
                    if self.disabledOpts[val] then return end
                    self.selectedValue = val
                    self:SetLabel(DisplayText(val))
                    self.listFrame:Hide()
                    if onChange then onChange(val) end
                end)

                optBtn:SetScript("OnEnter", function(b)
                    local note = self.disabledOpts[b.value]
                    if note then
                        GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
                        GameTooltip:SetText(b.value, 0.5, 0.5, 0.5)
                        GameTooltip:AddLine(note, 1, 1, 1, true)
                        GameTooltip:Show()
                    end
                end)
                optBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)

                self.optionBtns[i] = optBtn
            end

            local opt = opts[i]
            optBtn.value = opt
            optBtn.text:SetText(opt)
            self:ColorOption(optBtn)
            optBtn:Show()
        end

        for i = shown + 1, #self.optionBtns do
            self.optionBtns[i]:Hide()
        end
    end

    -- An option that shows but cannot be picked: grey, and hovering it
    -- explains why. note nil makes it pickable again.
    container.disabledOpts = {}
    function container:SetOptionDisabled(label, note)
        self.disabledOpts[label] = note
        for _, ob in ipairs(self.optionBtns) do self:ColorOption(ob) end
    end

    function container:ColorOption(ob)
        if not ob.text then return end
        if self.disabledOpts[ob.value] then
            ob.text:SetTextColor(0.5, 0.5, 0.5)
        elseif ob.value == self.selectedValue then
            ob.text:SetTextColor(0.3, 0.8, 1)
        else
            ob.text:SetTextColor(0.9, 0.9, 0.9)
        end
    end

    function container:SetValue(displayVal, rawVal)
        self.selectedValue = rawVal or displayVal
        self:SetLabel(DisplayText(displayVal))
    end

    local function PositionList()
        -- The list is UIParent's child; give it the button's scale (a window
        -- scaled by its grip), so the button's own coordinates place it and
        -- it is the same size as the window
        listFrame:SetScale(btn:GetEffectiveScale() / UIParent:GetEffectiveScale())
        local x = btn:GetCenter()
        local bw = btn:GetWidth()
        local left = x - bw / 2
        local bottom = select(2, btn:GetRect())
        listFrame:ClearAllPoints()
        listFrame:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", left, bottom)
    end

    btn:SetScript("OnClick", function()
        if listFrame:IsShown() then
            listFrame:Hide()
        else
            CloseAllDropdowns()
            -- Refresh option text colors to highlight current selection
            for _, ob in ipairs(container.optionBtns) do container:ColorOption(ob) end
            PositionList()
            listFrame:Show()
        end
    end)

    table.insert(allDropdowns, container)
    container:SetOptions(options)
    return container
end

-- Expose the dropdown factory so other panels (the Guild tab filter) reuse the
-- same control instead of reinventing one.
addon.CreateDropdown = CreateDropdown

----------------------------------------------------------------------
-- Build the frame
----------------------------------------------------------------------
function TSF:EnsureFrame()
    if self.frame then return end

    local f = CreateFrame("Frame", "ProfBuddyTradeSkillFrame", UIParent, "BasicFrameTemplateWithInset")
    f:SetSize(FRAME_W, FRAME_H)
    f:SetPoint("CENTER")
    f:SetMovable(true)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    -- not in combat, where the game blocks moving it (TSF:Locked)
    f:SetScript("OnDragStart", function(fr) if not TSF:Locked() then fr:StartMoving() end end)
    -- the Material Calculator, when open, stops at the screen edge with it
    f:SetScript("OnDragStop", function(fr)
        if addon.UI and addon.UI.AfterDrag then addon.UI:AfterDrag(fr, { self.calcPanel })
        else fr:StopMovingOrSizing() end
    end)
    f:SetClampedToScreen(true)
    -- the normal layer, or HIGH with "Keep ProfessionBuddy on top"
    -- (UI:LayerWindow in Main.lua)
    addon.UI:LayerWindow(f)
    f:Hide()
    f.TitleText:SetText("ProfessionBuddy")

    f:SetScript("OnMouseDown", function()
        CloseAllDropdowns()
        if self.qtyBox then self.qtyBox:ClearFocus() end
        if self.composerQty then self.composerQty:ClearFocus() end
        if self.composerNote then self.composerNote:ClearFocus() end
    end)
    f:SetScript("OnLeave", function()
        if self._qtyBox and self._qtyBox:HasFocus() then
            self._qtyBox:ClearFocus()
        end
    end)
    f:SetScript("OnHide", function()
        -- Every way the window closes saves its state: the X button and
        -- Escape hide the frame directly and never ran TSF:Hide, so View,
        -- Skill-up, Source and the rest went back on the next open (Sticker,
        -- TEST-c item 9). Before the calculator closes: its state is saved.
        self:SaveWindowState()
        CloseAllDropdowns()
        if self.calcPanel then self.calcPanel:Hide() end
        -- the next open starts the quantity at 1 (ResetQtyOnPick); a park
        -- comes back as it was
        if not self._parked then self._qtyKey = nil end
        -- Defer RestoreContentPanels to break the taint chain -- when
        -- Blizzard's HideUIPanel triggers this OnHide, we're inside a
        -- secure execution path and any Show() call would be blocked.
        C_Timer.After(0, function() self:RestoreContentPanels() end)
        -- Close the backend trade skill so the profession icon doesn't
        -- need a double-click to reopen after closing via the X button.
        -- parking (TEST-c, N1) keeps the game's session open for Back
        if self._parked then
            -- Settings, opened from the main window while a profession is
            -- parked (TEST-c2): back to the main window keeps the park;
            -- closed with the X or Escape, nothing of PB's is left open, so
            -- the profession closes too (decision D2)
            if not self._keepSession and not self._returningToMain then self:EndPark(true) end
        elseif not self._closingFromEvent and not self._keepSession then
            addon.Source:CloseWindow(state.isCraftWindow)
        end
        -- And never leave the OTHER channel's session open behind a closed PB:
        -- nothing shows it, but its action-bar icon stays lit and its next
        -- cast toggles it shut instead of opening it.
        if addon.Source:IsSessionOpen(not state.isCraftWindow) then
            addon.Source:CloseWindow(not state.isCraftWindow)
        end
    end)

    table.insert(UISpecialFrames, "ProfBuddyTradeSkillFrame")
    self.frame = f

    self:BuildHeader(f)
    self:BuildProfessionTabs(f)

    self:BuildToolbar(f)
    self:BuildRecipeList(f)
    self:BuildDetailPanel(f)
    self:BuildCalcPanel()
    self:BuildCraftBar(f)
    self:BuildComposer(f)
    self:BuildBottomBar(f)
    self.craftStrip = self:BuildCraftStrip(f, 30)
    self:BuildSettingsPanel(f)
    self:BuildNavStrip(f)
    -- Drag to scale; the Material Calculator, fastened to this window's
    -- right edge, scales with it
    if addon.UI and addon.UI.AddScaleGrip then
        self.scaleGrip = addon.UI:AddScaleGrip(f, "professionWindowScale", { self.calcPanel })
    end
    -- TEST-c: its position kept across a reload (UI/Main.lua)
    if addon.UI and addon.UI.TrackPosition then addon.UI:TrackPosition(f, "profession") end

    -- Expose state so MaterialCalc can access live recipe data
    self.state = state
end

----------------------------------------------------------------------
-- Header (v6: title left, search right, then skill bar below)
----------------------------------------------------------------------
function TSF:BuildHeader(parent)
    -- Title text is now rendered centered on the skill bar (see UpdateSkillBar)
    -- We keep a hidden reference for compatibility
    local title = parent:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 12, -28)
    title:Hide()
    self.titleText = title

    -- Settings gear button (title bar, left of the X close button)
    local gearBtn = CreateFrame("Button", nil, parent)
    gearBtn:SetSize(18, 18)
    gearBtn:SetPoint("TOPRIGHT", -26, -4)
    gearBtn:SetFrameLevel(parent:GetFrameLevel() + 5)

    local gearIcon = gearBtn:CreateTexture(nil, "ARTWORK")
    gearIcon:SetAllPoints()
    gearIcon:SetTexture("Interface\\Icons\\Trade_Engineering")
    gearIcon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    gearBtn.icon = gearIcon

    gearBtn:SetScript("OnEnter", function(self)
        self.icon:SetVertexColor(1, 1, 0.6)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Settings")
        GameTooltip:Show()
    end)
    gearBtn:SetScript("OnLeave", function(self)
        self.icon:SetVertexColor(1, 1, 1)
        GameTooltip:Hide()
    end)
    gearBtn:SetScript("OnClick", function()
        TSF:ToggleSettings()
    end)
    self.gearBtn = gearBtn

    -- (Friends moved to the persistent bottom nav strip; see BuildNavStrip)

    -- Search box right-aligned on the same row as title
    local search = CreateFrame("EditBox", nil, parent, "InputBoxTemplate")
    search:SetHeight(20)
    search:SetWidth(220)
    search:SetPoint("TOPRIGHT", -12, -28)
    search:SetAutoFocus(false)
    search:SetMaxLetters(40)

    local searchPlaceholder = search:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    searchPlaceholder:SetPoint("LEFT", 4, 0)
    searchPlaceholder:SetText("Search recipes or materials...")
    searchPlaceholder:SetTextColor(0.4, 0.4, 0.4)
    self.searchPlaceholder = searchPlaceholder

    -- Debounced: a full list rebuild is the most expensive thing this window
    -- does, and refreshing inline ran one per keystroke. The generation
    -- counter (bumped by every RefreshRecipeList, wherever it comes from)
    -- means only the last keystroke in a burst does the work.
    search:SetScript("OnTextChanged", function(box)
        local text = box:GetText()
        state.searchText = text:lower()
        searchPlaceholder:SetShown(text == "")
        TSF._searchGen = (TSF._searchGen or 0) + 1
        local gen = TSF._searchGen
        C_Timer.After(SEARCH_DEBOUNCE, function()
            if TSF._searchGen ~= gen then return end
            if TSF.frame and TSF.frame:IsShown() then
                TSF:RefreshRecipeList()
            end
        end)
    end)
    search:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    search:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    search:SetScript("OnMouseDown", function() CloseAllDropdowns() end)
    self.searchBox = search

    -- Skip vendor items (2.2.3, Lucido): left of the search box, the only
    -- room on the title line (the toolbar below is full). One switch for
    -- every profession, kept between opens in the settings.
    local skipCB = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    skipCB:SetSize(22, 22)
    skipCB:SetPoint("RIGHT", search, "LEFT", -8, 0)
    local skipText = skipCB:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    skipText:SetPoint("RIGHT", skipCB, "LEFT", -2, 0)
    skipText:SetText("Skip vendor items")
    skipText:SetTextColor(0.9, 0.9, 0.9)
    skipCB.text = skipText
    skipCB:SetChecked(TSF:SkipVendorOn())
    skipCB:SetScript("OnClick", function(cb)
        addon.db.settings.skipVendorReagents = cb:GetChecked() and true or false
        TSF:UpdateListRows()
        if state.selected then TSF:RefreshDetailPanel(true) end
    end)
    skipCB:SetScript("OnEnter", function(cb)
        GameTooltip:SetOwner(cb, "ANCHOR_BOTTOM")
        GameTooltip:SetText("Skip vendor items")
        GameTooltip:AddLine("Can make counts only the materials a vendor does not sell, "
            .. "such as leather, cloth or bars. Thread, vials, salt and other vendor "
            .. "items are left out of the count.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    skipCB:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.skipVendorCB = skipCB

    -- Row 2: skill bar. On WoW: Forever it leaves room on the right for the
    -- profession link button while that shows, and takes the full width when
    -- it doesn't (UpdateLinkButton).
    local linkRoom = addon.Source.flavor == "forever" and (LINK_BTN + LINK_GAP) or 0
    local linkX = LINK_GAP
    local bar = CreateFrame("StatusBar", nil, parent)
    local barW = FRAME_W - 24
    bar:SetSize(barW - linkRoom, SKILL_BAR_H)
    bar:SetPoint("TOPLEFT", 12, -52)
    local textHost = bar
    if Theme:IsClassic() then
        -- Classic: Blizzard's TBC trade skill bar (TradeSkillRankFrame), the
        -- character sheet's skill bar and border, filled blue at half alpha.
        -- The border sits on a child frame, as Blizzard's does, and the text
        -- sits on that frame so the border never covers it.
        bar:SetStatusBarTexture("Interface\\PaperDollInfoFrame\\UI-Character-Skills-Bar")
        bar:SetStatusBarColor(0, 0, 1, 0.5)
        -- Blizzard: a 268 x 15 bar in a 281 x 32 border that reaches 5 past
        -- the bar on the left and 8 on the right. Scaled to this bar's
        -- height, the bar is pulled in so the border stays inside the space
        -- the bar would take, and the border is drawn as two ends and a
        -- stretched middle so the ends keep their shape on a wide bar.
        local k = SKILL_BAR_H / 15
        local padL, padR = 5 * k, 8 * k
        barW = barW - padL - padR
        bar:SetSize(barW - linkRoom, SKILL_BAR_H)
        bar:SetPoint("TOPLEFT", 12 + padL, -52)
        linkX = padR + LINK_GAP
        local borderFrame = CreateFrame("Frame", nil, bar)
        borderFrame:SetAllPoints()
        local FILE = "Interface\\PaperDollInfoFrame\\UI-Character-Skills-BarBorder"
        local CAP = 16 / 281                  -- each end, as a share of the texture
        local capW, borderH = 16 * k, 32 * k
        local left = borderFrame:CreateTexture(nil, "ARTWORK")
        left:SetTexture(FILE)
        left:SetTexCoord(0, CAP, 0, 1)
        left:SetSize(capW, borderH)
        left:SetPoint("LEFT", bar, "LEFT", -padL, 0)
        local right = borderFrame:CreateTexture(nil, "ARTWORK")
        right:SetTexture(FILE)
        right:SetTexCoord(1 - CAP, 1, 0, 1)
        right:SetSize(capW, borderH)
        right:SetPoint("RIGHT", bar, "RIGHT", padR, 0)
        local mid = borderFrame:CreateTexture(nil, "ARTWORK")
        mid:SetTexture(FILE)
        mid:SetTexCoord(CAP, 1 - CAP, 0, 1)
        mid:SetHeight(borderH)
        mid:SetPoint("LEFT", left, "RIGHT")
        mid:SetPoint("RIGHT", right, "LEFT")
        textHost = borderFrame
    else
        bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
        bar:SetStatusBarColor(0.2, 0.45, 0.85)
    end
    bar:SetMinMaxValues(0, addon:SkillCap())

    local barBg = bar:CreateTexture(nil, "BACKGROUND")
    barBg:SetAllPoints()
    Theme:Fill(barBg, "skillBarBackground")

    local barText = textHost:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    barText:SetPoint("CENTER")

    self.skillBar = bar
    self.skillBarText = barText
    self.skillBarW, self.skillBarLinkRoom = barW, linkRoom
    -- WoW: Forever: hover for the next rank and who teaches it. Clicks pass
    -- through, so the window still drags by the bar.
    if addon.Knowledge and addon.Knowledge.ShowRankTooltip then
        bar:SetScript("OnEnter", function(b)
            if state._isLinkedView then return end
            addon.Knowledge:ShowRankTooltip(b, state.profName, state._viewCharKey, FactionHideOn())
        end)
        bar:SetScript("OnLeave", function() GameTooltip:Hide() end)
        bar:SetMouseMotionEnabled(true)
        bar:SetMouseClickEnabled(false)
    end
    if linkRoom > 0 then self:BuildLinkButton(bar, linkX) end
end

-- WoW: Forever: the profession link button from Blizzard's own profession
-- window (Blizzard_ProfessionsCrafting: ProfessionsLinkButtonMixin, its
-- LinkButton and its menu): a 23 x 23 DropdownButton with the chat bubble
-- icon. Its menu posts the profession's link to Guild, Party, Raid or a
-- joined channel by opening the chat box with the link typed; a click with
-- the chat box already open types the link there. The client's own strings,
-- English as the fallback.
function TSF:BuildLinkButton(bar, x)
    local btn = CreateFrame("DropdownButton", nil, bar)
    btn:SetSize(LINK_BTN, LINK_BTN)
    btn:SetPoint("LEFT", bar, "RIGHT", x, 0)
    btn:SetFrameLevel(bar:GetFrameLevel() + 3)   -- above Classic's border frame
    -- Blizzard's Background has no anchors, so it fills the button; the
    -- Icon is centred at its atlas size (25 x 25)
    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    local icon = btn:CreateTexture(nil, "ARTWORK")
    icon:SetPoint("CENTER")
    btn.Background, btn.Icon = bg, icon

    -- The art for each state, as ProfessionsLinkButtonMixin:OnButtonStateChanged
    local function paint()
        if btn:IsEnabled() then
            local over = btn:IsMouseOver()
            icon:SetAtlas("common-icon-chatlink", true)
            bg:SetAtlas((over and btn._down) and "common-button-tertiary-square-pressed"
                or over and "common-button-tertiary-square-hover"
                or "common-button-tertiary-square-normal")
        else
            icon:SetAtlas("common-icon-chatlink-disable", true)
            bg:SetAtlas("common-button-tertiary-square-disabled")
        end
    end
    btn.Paint = paint
    btn:SetScript("OnEnter", function(self)
        paint()
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:SetText(LINK_TRADESKILL_TOOLTIP or "Click here to create a link to your profession.",
            nil, nil, nil, nil, true)
        -- The game opens some profession links on WoW: Forever and not
        -- others; PB covers these players (UI/ProfessionLink.lua)
        GameTooltip:AddLine("If the game can't open it, guildmates, group members, and ProfessionBuddy friends who run ProfessionBuddy still can.",
            1, 1, 1, true)
        GameTooltip:Show()
    end)
    btn:SetScript("OnLeave", function() btn._down = false; paint(); GameTooltip:Hide() end)
    -- HookScript: the DropdownButton opens its menu on its own mouse down
    btn:HookScript("OnMouseDown", function() btn._down = true; paint() end)
    btn:HookScript("OnMouseUp", function() btn._down = false; paint() end)

    btn:SetScript("OnClick", function()
        local T = C_TradeSkillUI
        local link = T and T.GetTradeSkillListLink and T.GetTradeSkillListLink()
        if link then
            if MacroFrameText and MacroFrameText:IsShown() and MacroFrameText:HasFocus() then
                if strlenutf8(MacroFrameText:GetText()) + strlenutf8(link) <= MacroFrameText:GetMaxLetters() then
                    MacroFrameText:Insert(link)
                end
            elseif ChatFrameUtil and ChatFrameUtil.GetActiveWindow and ChatFrameUtil.GetActiveWindow() then
                ChatFrameUtil.InsertLink(link)
            end
        end
        PlaySound(SOUNDKIT.IG_MAINMENU_OPTION_CHECKBOX_ON)
    end)

    if btn.SetupMenu then
        btn:SetupMenu(function(_, root) TSF:FillLinkMenu(root) end)
    end
    paint()
    btn:Hide()
    self.linkButton = btn
end

-- The link button's menu, as Blizzard's: "Post in chat", then each channel;
-- a pick opens the chat box on that channel with the link typed.
function TSF:FillLinkMenu(root)
    root:CreateTitle(TRADESKILL_POST or "Post in chat")
    for _, ch in ipairs(self:LinkChannels()) do
        local item = root:CreateButton(ch.text, function()
            local T = C_TradeSkillUI
            local link = T and T.GetTradeSkillListLink and T.GetTradeSkillListLink()
            if link then
                ChatFrameUtil.OpenChat(string.format("%s %s", ch.slash, link), DEFAULT_CHAT_FRAME)
            end
        end)
        item:SetEnabled(ch.enabled)
    end
end

-- Where the profession link can be posted, as Blizzard's menu lists them:
-- Guild, Party and Raid, then every joined chat channel; each greyed when
-- it cannot be used.
function TSF:LinkChannels()
    local out = {
        { slash = SLASH_GUILD1 or "/g", text = GUILD or "Guild", enabled = IsInGuild() and true or false },
        { slash = SLASH_PARTY1 or "/p", text = PARTY or "Party", enabled = (GetNumSubgroupMembers() or 0) > 0 },
        { slash = SLASH_RAID1 or "/raid", text = RAID or "Raid", enabled = IsInRaid() and true or false },
    }
    local list = { GetChannelList() }
    for i = 1, #list, 3 do
        local name = list[i + 1]
        if ChatFrameUtil and ChatFrameUtil.ResolveChannelName then name = ChatFrameUtil.ResolveChannelName(name) end
        out[#out + 1] = { slash = "/" .. tostring(list[i]), text = name, enabled = not list[i + 2] }
    end
    return out
end

-- The link button shows for your own profession, live, the way Blizzard's
-- does (CanTradeSkillListLink, local crafting mode: not an NPC crafting
-- order, not a linked or guild list; mouse and keyboard UI), and never for
-- PB's views of an alt, a friend or a profession you have not learned.
function TSF:UpdateLinkButton()
    local btn = self.linkButton
    if not btn then return end
    local T = C_TradeSkillUI
    local show = T and T.CanTradeSkillListLink and T.CanTradeSkillListLink()
        and not state._viewCharKey and not state._isStaticView and not state._isLinkedView
        and not state.isCraftWindow
        and not (T.IsNPCCrafting and T.IsNPCCrafting())
        and not (T.IsTradeSkillLinked and T.IsTradeSkillLinked())
        and not (T.IsTradeSkillGuild and T.IsTradeSkillGuild())
        and not (InputUtil and InputUtil.IsMKBUIEnabled and not InputUtil.IsMKBUIEnabled())
    if show then btn:Show() else btn:Hide() end
    self.skillBar:SetWidth(self.skillBarW - (show and self.skillBarLinkRoom or 0))
end

----------------------------------------------------------------------
-- Persistent bottom nav strip (Characters / Friends / Guild / Orders /
-- Shuffle / Cooldowns)
-- Mirrors the main /pb window's bottom tabs so navigation is the same
-- everywhere. From the profession window these navigate by swapping to
-- the main window on that tab (same behavior the old top Friends icon
-- had). None is ever "active" here since the profession view is not one
-- of the three sections.
----------------------------------------------------------------------
function TSF:BuildNavStrip(parent)
    local TAB_W, TAB_H, TAB_PAD = 90, 24, 4
    local defs = {
        { text = "Characters", toggle = function()
            if addon.CharacterPanel then addon.CharacterPanel:Toggle() end
        end },
        { text = "Friends", toggle = function()
            if addon.FriendsPanel then addon.FriendsPanel:Toggle() end
        end },
        { text = "Guild", toggle = function()
            if addon.GuildPanel then addon.GuildPanel:Toggle() end
        end },
        { text = "Orders", toggle = function()
            if addon.OrdersPanel then addon.OrdersPanel:Toggle() end
        end },
        -- the vendor shuffle (2.2.0), as on the main window
        { text = "Shuffle", toggle = function()
            if addon.ShufflePanel then addon.ShufflePanel:Toggle() end
        end },
        -- profession cooldowns (2.2.6), as on the main window
        { text = "Cooldowns", toggle = function()
            if addon.CooldownsPanel then addon.CooldownsPanel:Toggle() end
        end },
    }

    self.navTabs = {}
    local prev
    for i, def in ipairs(defs) do
        local btn = CreateFrame("Button", nil, parent)
        btn:SetSize(TAB_W, TAB_H)
        btn:SetNormalFontObject(GameFontNormalSmall)
        btn:SetHighlightFontObject(GameFontHighlightSmall)
        btn:SetText(def.text)

        if Theme:IsClassic() then
            -- Classic: the game's bottom tabs, as on the main window. None
            -- is ever selected here.
            btn:SetHeight(32)
            local normal, selected = Theme:DrawClassicTab(btn)
            selected:Hide()
            normal:Show()
            local layout = Theme:TabLayout()
            if i == 1 then
                btn:SetPoint("TOPLEFT", parent, "BOTTOMLEFT", layout.firstX, 2)
            else
                btn:SetPoint("TOPLEFT", prev, "TOPRIGHT", layout.gap, 0)
            end
        else
            local bg = btn:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            Theme:Fill(bg, "navTab")

            local border = btn:CreateTexture(nil, "BORDER")
            border:SetHeight(1)
            border:SetPoint("BOTTOMLEFT")
            border:SetPoint("BOTTOMRIGHT")
            Theme:Fill(border, "navTabBorder")

            if i == 1 then
                btn:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 8, -TAB_H - 2)
            else
                btn:SetPoint("LEFT", prev, "RIGHT", TAB_PAD, 0)
            end
        end

        btn:SetScript("OnClick", def.toggle)

        -- Count badge on the Orders nav button (so it's visible from the
        -- profession window too)
        if def.text == "Orders" and addon.OrdersPanel and addon.OrdersPanel.CreateBadge then
            addon.OrdersPanel:CreateBadge(btn)
        elseif def.text == "Friends" and addon.OrdersPanel and addon.OrdersPanel.CreateBadge then
            addon.OrdersPanel:CreateBadge(btn, addon.FriendsPanel.RequestCount)
        end

        prev = btn
        self.navTabs[i] = btn
    end
end

function TSF:UpdateSkillBar()
    local skill = state.skillLevel or 0
    local maxSkill = state.maxSkill or addon:SkillCap()
    -- state.profName is the canonical English key everything is looked up
    -- by; the title shows the skill-line name the client gave us, so a
    -- non-enUS window still reads in the player's own language.
    local profName = state.profDisplayName or state.profName or "Unknown"
    self.titleText:SetText(profName)
    self.skillBar:SetMinMaxValues(0, maxSkill)
    self.skillBar:SetValue(skill)
    -- A linked book: whose it is, as in a stored character's view
    local who = state._isLinkedView and state._linkedName
    if who then
        local c = LinkedChar()
        who = (c and c.class and addon:ClassColor(c.class) or "|cffffffff") .. who .. "|r: "
    end
    self.skillBarText:SetText((who or "") .. profName .. " " .. skill .. "/" .. maxSkill)
    self:UpdateProfessionTabs()
    self:UpdateWatermark()
    self:UpdateLinkButton()
end

----------------------------------------------------------------------
-- Profession tabs (icon buttons to switch between learned professions)
----------------------------------------------------------------------
local PROF_ICONS = {
    ["Alchemy"]         = "Interface\\Icons\\Trade_Alchemy",
    ["Blacksmithing"]   = "Interface\\Icons\\Trade_BlackSmithing",
    ["Cooking"]         = "Interface\\Icons\\INV_Misc_Food_15",
    ["Enchanting"]      = "Interface\\Icons\\Trade_Engraving",
    ["Engineering"]     = "Interface\\Icons\\Trade_Engineering",
    ["First Aid"]       = "Interface\\Icons\\Spell_Holy_SealOfSacrifice",
    ["Jewelcrafting"]   = "Interface\\Icons\\INV_Misc_Gem_01",
    ["Leatherworking"]  = "Interface\\Icons\\Trade_LeatherWorking",
    ["Tailoring"]       = "Interface\\Icons\\Trade_Tailoring",
    ["Mining"]          = "Interface\\Icons\\Trade_Mining",
    ["Find Minerals"]   = "Interface\\Icons\\Spell_Nature_Earthquake",
    ["Herbalism"]       = "Interface\\Icons\\Trade_Herbalism",
    ["Skinning"]        = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01",
    ["Fishing"]         = "Interface\\Icons\\Trade_Fishing",
    ["Poisons"]         = "Interface\\Icons\\Trade_BrewPoison",
}

-- Classic on TBC Classic Anniversary: the profession's icon, large and faint,
-- behind the detail pane (Zorden 8). WoW: Forever gets Blizzard's own
-- profession art instead, with its own look (ui-themes phase 3).
function TSF:UpdateWatermark()
    local wm = self.watermark
    if not wm then return end
    local name = state.profName
    if name == "Smelting" then name = "Mining" end
    local icon = name and PROF_ICONS[name]
    if icon then
        wm:SetTexture(icon)
        wm:Show()
    else
        wm:Hide()
    end
end

-- Profession sort order: crafting primary first (alpha), gathering primary
-- (alpha), then secondary (alpha). Smelting counts as gathering.
local PROF_ORDER = {
    ["Alchemy"] = 10, ["Blacksmithing"] = 11, ["Enchanting"] = 12,
    ["Engineering"] = 13, ["Jewelcrafting"] = 14, ["Leatherworking"] = 15,
    ["Tailoring"] = 16,
    ["Herbalism"] = 20,
    ["Mining"] = 21, ["Find Minerals"] = 21.5, ["Skinning"] = 22,
    ["Cooking"] = 30, ["First Aid"] = 31, ["Fishing"] = 32,
}

-- All possible profession tabs, pre-built to avoid taint.
-- Mining gets two tabs: Smelting (opens the tradeskill window) and
-- Find Minerals (toggles tracking). "Find Minerals" is keyed
-- separately so it gets its own button.
local ALL_TAB_PROFS = {
    "Alchemy", "Blacksmithing", "Cooking", "Enchanting", "Engineering",
    "Find Minerals", "First Aid", "Fishing",
    "Jewelcrafting", "Leatherworking", "Mining", "Skinning", "Tailoring",
    "Poisons",   -- appended last so every other tab keeps its ProfBuddyProfTab<n> name
}

-- Professions that have a browsable recipe window in the static DB.
-- Only these appear as unknown tabs (gathering/utility profs have no
-- recipe list to browse). Core.lua owns the one table; the guard below only
-- covers a load order that reaches here without it.
local function CraftableProfs()
    return addon.CRAFTABLE_PROFS or {}
end

-- One strip of profession icons. The profession window has one (top
-- left), and from TEST-c the main window has one too (UI/Main.lua, N2).
-- namePrefix names the buttons. opts.plain: plain buttons where the client
-- opens a profession by skill line (WoW: Forever), so the main window
-- holds no secure button there and can show and hide in combat.
-- opts.isMain: the main window's strip leaves the profession window's
-- close-event guard (_isMouseOverTab) alone. Returns the strip:
-- { container, byName, sep, secure, isMain }.
function TSF:NewProfStrip(parent, namePrefix, opts)
    opts = opts or {}
    local strip = { byName = {}, isMain = opts.isMain and true or false, secure = false }
    strip.container = CreateFrame("Frame", nil, parent)
    strip.container:SetSize(300, 22)
    strip.container:SetFrameLevel(parent:GetFrameLevel() + 5)

    local TAB_SIZE = 22

    -- Herbalism has a recipe window only where gathering has recipes. It
    -- goes last so every other tab keeps its ProfBuddyProfTab<n> name.
    local tabProfs = ALL_TAB_PROFS
    if addon.Source.GATHERING_HAS_RECIPES then
        tabProfs = {}
        for _, p in ipairs(ALL_TAB_PROFS) do tabProfs[#tabProfs + 1] = p end
        tabProfs[#tabProfs + 1] = "Herbalism"
    end

    -- Pre-create a secure button for every profession with attributes
    -- set NOW (at frame build time, before any taint)
    for idx, profName in ipairs(tabProfs) do
        local skillLine = addon.Source.TabSkillLine and addon.Source:TabSkillLine(profName)
        local secure = not (opts.plain and skillLine)
        -- A plain strip on a client that opens professions by skill line
        -- (WoW: Forever) leaves out what opens only by casting (Find
        -- Minerals, Poisons): one secure button would lock the whole window
        -- in combat.
        if opts.plain and addon.Source.TabSkillLine and not skillLine then secure = nil end
        if secure ~= nil then
            local tab = CreateFrame("Button", namePrefix .. idx, strip.container, secure and "SecureActionButtonTemplate" or nil)
            tab:SetSize(TAB_SIZE, TAB_SIZE)
            if secure then strip.secure = true end

            -- Register for clicks (modern client requires explicit registration).
            -- DOWN only, matching the enchant craft button: registering both
            -- edges runs the secure /cast twice per click, and casting a
            -- profession spell while its window is open toggles it shut, so the
            -- up edge could close what the down edge opened. PostClick (which
            -- opens the static view for an unknown profession) also ran twice.
            if secure then tab:RegisterForClicks("AnyDown") else tab:RegisterForClicks("LeftButtonUp") end

            -- Set secure attributes at creation time -- never touched again
            -- Use macro type for reliable profession opening
            -- Gathering profs: Mining opens Smelting, Herbalism/Skinning
            -- toggle their respective spells
            local MACRO_OVERRIDES = {
                ["Mining"]        = "/cast Smelting",
                ["Find Minerals"] = "/cast Find Minerals",
                ["Herbalism"]     = "/cast Find Herbs",
                -- /cast takes the client's own spell name; 2842 is Poisons.
                ["Poisons"]       = "/cast " .. (GetSpellInfo(2842) or "Poisons"),
            }
            -- A flavor that opens professions by skill line gets no macro at
            -- all: PostClick opens it (WoW: Forever, where several spells
            -- share a profession's name).
            -- false, not unset: the click handler reads it (TBC Anniversary
            -- tabs have none)
            tab.skillLine = skillLine or false
            if not skillLine then
                tab:SetAttribute("type", "macro")
                tab:SetAttribute("macrotext", MACRO_OVERRIDES[profName] or ("/cast " .. profName))
            end

            local bg = tab:CreateTexture(nil, "BACKGROUND")
            bg:SetAllPoints()
            Theme:Fill(bg, "professionTab")
            tab.bg = bg

            local border = CreateFrame("Frame", nil, tab, "BackdropTemplate")
            border:SetAllPoints()
            border:EnableMouse(false)  -- don't eat clicks meant for the button
            Theme:SetBackdrop(border, "professionTabBorder")
            tab.border = border

            local icon = tab:CreateTexture(nil, "ARTWORK")
            icon:SetSize(TAB_SIZE - 4, TAB_SIZE - 4)
            icon:SetPoint("CENTER")
            icon:SetTexture(PROF_ICONS[profName] or "Interface\\Icons\\INV_Misc_QuestionMark")
            tab.icon = icon

            tab.profName = profName

            tab:SetScript("OnEnter", function(self)
                if not strip.isMain then TSF._isMouseOverTab = true end
                GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
                GameTooltip:SetText(self.profName)
                GameTooltip:Show()
            end)
            tab:SetScript("OnLeave", function()
                if not strip.isMain then TSF._isMouseOverTab = false end
                GameTooltip:Hide()
            end)

            -- PostClick: if this is an unknown profession, the secure macro
            -- silently fails. Open the static-only view instead.
            local function afterClick(self)
                if self._isUnknown then
                    TSF:OpenWithStatic(self.profName)
                elseif self.skillLine then
                    addon.Source:OpenProfession(self.skillLine)
                end
            end
            -- a plain button has no secure click to follow: its own click opens
            tab:SetScript(secure and "PostClick" or "OnClick", afterClick)

            tab:Hide()
            strip.byName[profName] = tab
        end
    end

    -- Separator line between known and unknown profession tabs
    local sep = strip.container:CreateTexture(nil, "ARTWORK")
    sep:SetSize(2, 20)
    Theme:Fill(sep, "professionTabSeparator")
    sep:Hide()
    strip.sep = sep
    return strip
end

function TSF:BuildProfessionTabs(parent)
    local strip = self:NewProfStrip(parent, "ProfBuddyProfTab")
    strip.container:SetPoint("TOPLEFT", parent, "TOPLEFT", 12, -28)
    self.profStrip = strip
    self.profTabsByName, self.profTabContainer, self.profTabSeparator = strip.byName, strip.container, strip.sep
end

function TSF:UpdateProfessionTabs()
    -- Hide/Show/SetPoint on SecureActionButtonTemplate buttons is blocked
    -- during combat. Only update the active highlight (non-protected calls).
    if InCombatLockdown() then
        self:UpdateProfessionTabHighlight()
    elseif self.profStrip then
        self:LayoutProfStrip(self.profStrip, state.profName)
    end
    -- the main window's strip follows the same professions (TEST-c, N2)
    if addon.UI and addon.UI.UpdateStrip then addon.UI:UpdateStrip() end
end

-- Lay out a strip (TSF:NewProfStrip): this character's professions, then,
-- with "Show all professions in tabs", the rest dimmed after a separator.
-- activeName is highlighted. Not in combat for a strip of secure buttons.
function TSF:LayoutProfStrip(strip, activeName)

    local TAB_SIZE = 22
    local TAB_GAP = 2
    local SEP_W = 10  -- gap reserved for the separator line

    -- Hide all tabs and separator
    for _, tab in pairs(strip.byName) do
        tab:Hide()
        tab._isUnknown = false
    end
    if strip.sep then strip.sep:Hide() end

    -- Get current character's professions from DataStore
    local char = DS:GetCharacter()
    if not char or not char.professions then return end

    -- Build known profession list (same order as before)
    local knownSet = {}
    local knownList = {}
    for profName, _ in pairs(char.professions) do
        if strip.byName[profName] then
            knownSet[profName] = true
            table.insert(knownList, profName)
            if profName == "Mining" then
                knownSet["Find Minerals"] = true
                if strip.byName["Find Minerals"] then
                    table.insert(knownList, "Find Minerals")
                end
                -- Mining implies Smelting is known
                knownSet["Smelting"] = true
            end
        end
    end

    table.sort(knownList, function(a, b)
        return (PROF_ORDER[a] or 99) < (PROF_ORDER[b] or 99)
    end)

    -- Build unknown craftable profession list (only if setting is on)
    local unknownList = {}
    if addon.db.settings.showAllProfessions then
        for profName in pairs(CraftableProfs()) do
            -- Only a profession the static DB can show; a tab for one it
            -- cannot (no recipe data on WoW: Forever yet) would do nothing.
            if not knownSet[profName] and strip.byName[profName]
               and RDB and RDB.data and RDB.data[profName] then
                table.insert(unknownList, profName)
            end
        end
        table.sort(unknownList, function(a, b)
            return (PROF_ORDER[a] or 99) < (PROF_ORDER[b] or 99)
        end)
    end

    -- Smelting is displayed under the Mining tab
    if activeName == "Smelting" then activeName = "Mining" end

    local xOffset = 0

    -- Place known tabs
    for _, profName in ipairs(knownList) do
        local tab = strip.byName[profName]
        tab._isUnknown = false
        tab:ClearAllPoints()
        tab:SetPoint("LEFT", strip.container, "LEFT", xOffset, 0)

        local isActive = (profName == activeName)
            and profName ~= "Find Minerals"

        if isActive then
            Theme:Fill(tab.bg, "professionTabActive")
            Theme:BorderColor(tab.border, "professionTabActive")
        else
            Theme:Fill(tab.bg, "professionTab")
            Theme:BorderColor(tab.border, "professionTab")
        end
        tab.icon:SetDesaturated(false)
        tab.icon:SetAlpha(1)
        tab:Show()
        xOffset = xOffset + TAB_SIZE + TAB_GAP
    end

    -- Place separator and unknown tabs
    if #unknownList > 0 then
        local sep = strip.sep
        sep:ClearAllPoints()
        sep:SetPoint("LEFT", strip.container, "LEFT", xOffset + 4, 0)
        sep:Show()
        xOffset = xOffset + SEP_W

        for _, profName in ipairs(unknownList) do
            local tab = strip.byName[profName]
            tab._isUnknown = true
            tab:ClearAllPoints()
            tab:SetPoint("LEFT", strip.container, "LEFT", xOffset, 0)

            local isActive = (profName == activeName)

            if isActive then
                Theme:Fill(tab.bg, "professionTabActive")
                Theme:BorderColor(tab.border, "professionTabActive")
                tab.icon:SetDesaturated(false)
                tab.icon:SetAlpha(1)
            else
                Theme:Fill(tab.bg, "professionTabDim")
                Theme:BorderColor(tab.border, "professionTabDim")
                tab.icon:SetDesaturated(true)
                tab.icon:SetAlpha(0.5)
            end
            tab:Show()
            xOffset = xOffset + TAB_SIZE + TAB_GAP
        end
    end
end

-- Lightweight highlight update for use during combat.
-- Only calls non-protected methods (SetColorTexture and
-- SetBackdropBorderColor through Theme, SetDesaturated, SetAlpha on
-- sub-textures). No Hide/Show/SetPoint.
function TSF:UpdateProfessionTabHighlight()
    local activeName = state.profName
    if activeName == "Smelting" then activeName = "Mining" end

    for _, tab in pairs(self.profTabsByName) do
        if tab:IsShown() then
            local isActive = (tab.profName == activeName)
                and tab.profName ~= "Find Minerals"

            if tab._isUnknown then
                if isActive then
                    Theme:Fill(tab.bg, "professionTabActive")
                    Theme:BorderColor(tab.border, "professionTabActive")
                    tab.icon:SetDesaturated(false)
                    tab.icon:SetAlpha(1)
                else
                    Theme:Fill(tab.bg, "professionTabDim")
                    Theme:BorderColor(tab.border, "professionTabDim")
                    tab.icon:SetDesaturated(true)
                    tab.icon:SetAlpha(0.5)
                end
            else
                if isActive then
                    Theme:Fill(tab.bg, "professionTabActive")
                    Theme:BorderColor(tab.border, "professionTabActive")
                else
                    Theme:Fill(tab.bg, "professionTab")
                    Theme:BorderColor(tab.border, "professionTab")
                end
            end
        end
    end
end

----------------------------------------------------------------------
-- Toolbar (v6: DDLs only, search moved to header)
-- [Type: All v]  [Difficulty: All v]  [Sort: Category v]  [View: Known (7) v]
----------------------------------------------------------------------
function TSF:BuildToolbar(parent)
    local toolbarY = -80

    -- Sort dropdown (re-clicking the active sort toggles direction)
    local function SortLabel()
        local arrow = state.sortAsc and " ^" or " v"
        return "Sort: " .. state.sortBy .. arrow
    end
    -- 119 wide (2.2.9; was 140): its 21 px went to Materials, and the
    -- longest label, "Sort: Skill-ups ^", still fits at full size
    self.sortDropdown = CreateDropdown(parent, 119,
        {"Category", "Skill-ups", "Name", "Profit", "Cost", "Rarity"}, "Category",
        function(val)
            if state.sortBy == val then
                state.sortAsc = not state.sortAsc
            else
                state.sortBy = val
                state.sortAsc = true
            end
            self.sortDropdown:SetValue(SortLabel(), state.sortBy)
            self:RefreshRecipeList()
        end,
        ""
    )
    self.sortDropdown:SetValue("Sort: " .. (state.sortBy or "Category") .. (state.sortAsc and " ^" or " v"), state.sortBy or "Category")
    self.sortDropdown:SetPoint("TOPLEFT", 12, toolbarY)

    -- Type dropdown
    self.catDropdown = CreateDropdown(parent, 140,
        {"All"}, "All",
        function(val)
            state.filterCat = val
            self:RefreshRecipeList()
        end,
        "Type: "
    )
    self.catDropdown:SetPoint("LEFT", self.sortDropdown, "RIGHT", 4, 0)

    -- Skill Up dropdown
    self.diffDropdown = CreateDropdown(parent, 130,
        SKILLUP_OPTIONS, "All",
        function(val)
            state.filterDiff = val
            self:RefreshRecipeList()
        end,
        "Skill-up: "
    )
    self.diffDropdown:SetPoint("LEFT", self.catDropdown, "RIGHT", 4, 0)

    -- Source dropdown. Anchored to Skill Up even while that one is hidden,
    -- so neither moves when the View changes.
    -- 151 wide like Materials, which shares its spot: both end 4 short of
    -- View, as Source did in 2.2.8 before Sort gave up 21 (m4ru 2026-12-20).
    self.sourceDropdown = CreateDropdown(parent, 151,
        SOURCE_OPTIONS, "All",
        function(val)
            state.filterSource = val
            self:RefreshRecipeList()
        end,
        "Source: "
    )
    self.sourceDropdown:SetPoint("LEFT", self.diffDropdown, "RIGHT", 4, 0)

    -- Materials dropdown (2.2.9), in Source's spot: Source hides in the
    -- Known and Vendor shuffle views, the only two that show this one.
    -- 151 wide with shrinkToFit: "Bags + bank + alts" fits on one line one
    -- font size down (m4ru 2026-12-20). The 21 px came from Sort.
    self.materialsDropdown = CreateDropdown(parent, 151,
        MATERIALS_OPTIONS, "All",
        function(val)
            state.filterMaterials = val
            self:RefreshRecipeList()
        end,
        "Materials: ", MATERIALS_TIP
    )
    self.materialsDropdown:SetPoint("LEFT", self.diffDropdown, "RIGHT", 4, 0)
    self.materialsDropdown.shrinkToFit = true

    -- View dropdown (right-aligned)
    self.viewDropdown = CreateDropdown(parent, 160,
        {"Known", "Missing", "Learnable now", "All"}, "Known",
        function(val)
            local base = val:match("^(%a+)") or val
            state.showTab = base:lower()
            state.scrollOffset = 0
            self:RefreshRecipeList()
            -- Keep the selected recipe if the new view has it (All has
            -- every recipe), filtered out or not; otherwise clear it.
            if state.selected and not (state.entries and state.entries[state.selected]) then
                state.selected = nil
            end
            self:UpdateListHighlights()
            self:RefreshDetailPanel()
            self:UpdateCraftBar()
        end,
        "View: "
    )
    self.viewDropdown:SetPoint("TOPRIGHT", -12, toolbarY)
end

-- The unknown-recipe table for whoever is being viewed, or nil when the
-- profession has no static data. GetUnknownRecipes allocates a fresh table
-- holding every unknown recipe for the profession (hundreds of entries for
-- Leatherworking), so a refresh builds it ONCE here and hands it down.
function TSF:GetUnknownForView()
    if not (RDB and RDB.data and RDB.data[state.profName]) then return nil end
    -- A linked book: what its crafter doesn't know, from the book itself
    if state._isLinkedView then
        local unknown = RDB:GetUnknownFrom(state.allRecipes, state.profName)
        local KN = addon.Knowledge
        return KN and KN:FilterUnknown(unknown) or unknown
    end
    local viewChar = state._viewCharKey or addon:PlayerKey()
    return RDB:GetUnknownRecipes(viewChar, state.profName)
end

-- unknown (optional): the GetUnknownRecipes table RefreshRecipeList already
-- built for this pass. Passing it avoids a third full allocation per refresh;
-- the lookup stays here as a fallback for any other caller.
function TSF:UpdateViewDropdown(unknown)
    local knownCount = 0
    for _ in pairs(state.allRecipes) do
        knownCount = knownCount + 1
    end

    local missingCount, learnableCount = 0, 0
    unknown = unknown or self:GetUnknownForView()
    if unknown then
        for name, info in pairs(unknown) do
            missingCount = missingCount + 1
            if LearnableNow(name, info) then learnableCount = learnableCount + 1 end
        end
    end

    -- Static view (unknown profession): only show Missing
    if state._isStaticView then
        local opts = { "Missing (" .. missingCount .. ")" }
        self.viewDropdown:SetOptions(opts)
        self.viewDropdown:SetValue(opts[1])
        return
    end

    local totalCount = knownCount + missingCount

    local opts = {
        "Known (" .. knownCount .. ")",
        "Missing (" .. missingCount .. ")",
        "Learnable now (" .. learnableCount .. ")",
        "All (" .. totalCount .. ")",
    }
    -- Vendor shuffle (2.2.0, Skeleton): known crafts a vendor pays a
    -- profit for. Only while prices show.
    local P = addon.Prices
    if P and P:Enabled() then opts[5] = "Vendor shuffle" end
    self.viewDropdown:SetOptions(opts)

    if state.showTab == "known" then
        self.viewDropdown:SetValue(opts[1])
    elseif state.showTab == "missing" then
        self.viewDropdown:SetValue(opts[2])
    elseif state.showTab == "learnable" then
        self.viewDropdown:SetValue(opts[3])
    elseif state.showTab == "vendor" and opts[5] then
        self.viewDropdown:SetValue(opts[5])
    else
        self.viewDropdown:SetValue(opts[4])
    end
end

----------------------------------------------------------------------
-- Recipe list (left panel)
----------------------------------------------------------------------
function TSF:BuildRecipeList(parent)
    local topOffset = -106

    local listPanel = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    listPanel:SetPoint("TOPLEFT", 10, topOffset)
    listPanel:SetPoint("BOTTOMLEFT", 10, 30)
    listPanel:SetWidth(LIST_W)
    Theme:SetBackdrop(listPanel, "pane")
    Theme:BackdropColor(listPanel, "recipeListPane")
    Theme:BorderColor(listPanel, "recipeListPane")

    self.listRows = {}
    for i = 1, VISIBLE_ROWS do
        local row = CreateFrame("Button", nil, listPanel)
        row:SetSize(LIST_W - 22, ROW_H)
        row:SetPoint("TOPLEFT", 4, -((i - 1) * ROW_H) - 2)

        local highlight = row:CreateTexture(nil, "HIGHLIGHT")
        highlight:SetAllPoints()
        Theme:Fill(highlight, "recipeRowHover")

        local selectedBg = row:CreateTexture(nil, "BACKGROUND")
        selectedBg:SetAllPoints()
        Theme:Fill(selectedBg, "recipeRowSelected")
        selectedBg:Hide()
        row.selectedBg = selectedBg

        local headerBg = row:CreateTexture(nil, "BACKGROUND")
        headerBg:SetAllPoints()
        Theme:Fill(headerBg, "recipeCategoryHeader")
        headerBg:Hide()
        row.headerBg = headerBg

        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(ROW_H - 4, ROW_H - 4)
        icon:SetPoint("LEFT", 2, 0)
        row.icon = icon

        -- a favorite's small gold star on the icon's top-left corner
        local favStar = row:CreateTexture(nil, "OVERLAY")
        favStar:SetSize(11, 11)
        favStar:SetPoint("TOPLEFT", icon, "TOPLEFT", -3, 3)
        favStar:SetTexture("Interface\\Common\\FavoritesIcon")
        favStar:Hide()
        row.favStar = favStar

        local nameText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        nameText:SetPoint("LEFT", icon, "RIGHT", 4, 0)
        nameText:SetPoint("RIGHT", -40, 0)
        nameText:SetJustifyH("LEFT")
        -- Two lines at most: a longer name (Profit column on, TBC
        -- Anniversary's "Enchanted Adamantite Leggings") ends in "..."
        -- instead of a third line over the next row (TEST-b3, m4ru)
        nameText:SetMaxLines(2)
        row.nameText = nameText

        local rightText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        -- Classic: 8 px in, so the pocket watch keeps 4 px off the classic
        -- scroll bar, which starts where the row's text used to end (TEST-e,
        -- m4ru 11-26). A style change needs a reload, so this holds.
        rightText:SetPoint("RIGHT", Theme:IsClassic() and -8 or -4, 0)
        rightText:SetJustifyH("RIGHT")
        row.rightText = rightText

        row:SetScript("OnClick", function(_, button)
            CloseAllDropdowns()
            local dataIdx = i + state.scrollOffset
            local entry = state.recipes[dataIdx]
            if not entry then return end

            -- Header click: toggle collapse
            if entry.isHeader and entry.headerKey then
                state.collapsed = state.collapsed or {}
                state.collapsed[entry.headerKey] = not state.collapsed[entry.headerKey]
                self:RefreshRecipeList()
                return
            end
            if entry.isHeader then return end

            -- Shift (chat link): the recipe's link, as in the game's own
            -- window (RecipeChatLink). Where a recipe link is not taken (the
            -- auction house search box), the crafted item's is.
            -- If it is still loading, say so, as Share does, instead of
            -- selecting the recipe.
            if IsModifiedClick("CHATLINK") then
                local chatLink = self:RecipeChatLink(entry)
                if not chatLink then
                    print("|cff00ccffProfessionBuddy:|r This recipe's link is still loading; try again in a moment.")
                    return
                end
                if ChatEdit_InsertLink(chatLink) then return end
                local itemLink = self:ItemChatLink(entry)
                if itemLink and itemLink ~= chatLink and ChatEdit_InsertLink(itemLink) then return end
            end
            -- Other modified clicks (alt: AH search, ctrl: dressing room)
            -- through the client's own handler, the same way reagent and
            -- calculator rows do. Only with a modifier key held: another
            -- addon hooked into that handler (TradeSkillMaster's Crafting
            -- window) took plain clicks for itself, so PB never selected.
            local link = entry.itemLink
            if not link and entry.itemID and entry.itemID ~= 0 then
                link = select(2, GetItemInfo(entry.itemID))
            end
            if link and IsModifierKeyDown() and not IsModifiedClick("CHATLINK")
               and HandleModifiedItemClick(link) then return end

            state.selected = entry.name
            self:UpdateListHighlights()
            self:RefreshDetailPanel()
            self:UpdateCraftBar()
        end)

        row:SetScript("OnEnter", function()
            local dataIdx = i + state.scrollOffset
            local entry = state.recipes[dataIdx]
            if entry and not entry.isHeader then
                GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
                -- v6: tooltip for ALL recipes, not just known
                if entry.itemLink then
                    GameTooltip:SetHyperlink(entry.itemLink)
                    -- Own KNOWN enchants carry an itemLink (the enchant link), so
                    -- they hit this branch, not the item-less one -- append the rod
                    -- here too or it never shows on the player's own recipes.
                    self:AppendRodLine(GameTooltip, entry)
                    self:AppendRandomEnchantLine(GameTooltip, entry.itemID)
                elseif entry.itemID and entry.itemID ~= 0 then
                    GameTooltip:SetItemByID(entry.itemID)
                    -- A friend's recipes and the Missing list carry no item
                    -- link: the tools go here too (a wand's rod, a hammer).
                    self:AppendRodLine(GameTooltip, entry)
                    self:AppendRandomEnchantLine(GameTooltip, entry.itemID)
                else
                    -- Item-less recipe (e.g. an enchant): itemID is 0 and there's
                    -- no link, so SetItemByID(0) would render a broken tooltip.
                    -- Show the REAL spell tooltip (icon + effect) via the
                    -- locale-stable spellID. TBC 2.5.5 has no
                    -- GameTooltip:SetSpellByID, so use a "spell:" hyperlink
                    -- (supported in Classic); keep SetSpellByID as a
                    -- forward-compat first try. NumLines() confirms something
                    -- actually rendered; if not, fall back to our recipe-info
                    -- tooltip (which ClearLines first), so we never leave an
                    -- empty tooltip.
                    local shown = false
                    if entry.spellID then
                        if GameTooltip.SetSpellByID then
                            GameTooltip:SetSpellByID(entry.spellID)
                            shown = GameTooltip:NumLines() > 0
                        end
                        if not shown and GameTooltip.SetHyperlink then
                            pcall(GameTooltip.SetHyperlink, GameTooltip, "spell:" .. entry.spellID)
                            shown = GameTooltip:NumLines() > 0
                        end
                    end
                    if shown then
                        self:AppendRodLine(GameTooltip, entry)
                    else
                        self:BuildRecipeTooltip(GameTooltip, entry)
                    end
                end
                GameTooltip:Show()
                if IsShiftKeyDown() and GameTooltip_ShowCompareItem then
                    GameTooltip_ShowCompareItem()
                end
                row._hoveredEntry = entry
            end
        end)
        row:SetScript("OnLeave", function()
            GameTooltip:Hide()
            if ShoppingTooltip1 then ShoppingTooltip1:Hide() end
            if ShoppingTooltip2 then ShoppingTooltip2:Hide() end
            row._hoveredEntry = nil
        end)

        self.listRows[i] = row
    end

    -- Custom scroll slider
    local scrollBar = CreateFrame("Slider", nil, listPanel)
    scrollBar:SetPoint("TOPRIGHT", listPanel, "TOPRIGHT", -3, -4)
    scrollBar:SetPoint("BOTTOMRIGHT", listPanel, "BOTTOMRIGHT", -3, 4)
    scrollBar:SetWidth(12)
    scrollBar:SetMinMaxValues(0, 1)
    scrollBar:SetValueStep(1)
    scrollBar:SetObeyStepOnDrag(true)

    local thumb = scrollBar:CreateTexture(nil, "OVERLAY")
    thumb:SetSize(12, 24)
    Theme:Fill(thumb, "scrollThumb")
    scrollBar:SetThumbTexture(thumb)

    local trackBg = scrollBar:CreateTexture(nil, "BACKGROUND")
    trackBg:SetAllPoints()
    Theme:Fill(trackBg, "scrollTrack")

    if Theme:IsClassic() then
        -- Classic: Blizzard's classic scroll bar (UIPanelScrollBarTemplate,
        -- SecureScrollTemplates.xml): the 18 x 24 knob (scrollThumb) and
        -- 18 x 16 up and down buttons. It stays PB's own slider, since the
        -- list draws its own rows; the buttons move it one row.
        scrollBar:ClearAllPoints()
        scrollBar:SetPoint("TOPRIGHT", listPanel, "TOPRIGHT", -6, -4 - 16)
        scrollBar:SetPoint("BOTTOMRIGHT", listPanel, "BOTTOMRIGHT", -6, 4 + 16)
        scrollBar:SetWidth(16)
        thumb:SetSize(18, 24)
        local function arrow(dir, delta)
            local b = CreateFrame("Button", nil, listPanel)
            b:SetSize(18, 16)
            local base = "Interface\\Buttons\\UI-ScrollBar-Scroll" .. dir .. "Button-"
            b:SetNormalTexture(base .. "Up")
            b:SetPushedTexture(base .. "Down")
            b:SetDisabledTexture(base .. "Disabled")
            b:SetHighlightTexture(base .. "Highlight", "ADD")
            for _, t in ipairs({ b:GetNormalTexture(), b:GetPushedTexture(),
                                 b:GetDisabledTexture(), b:GetHighlightTexture() }) do
                t:SetTexCoord(0.20, 0.80, 0.25, 0.75)
            end
            b:SetScript("OnClick", function() scrollBar:SetValue(scrollBar:GetValue() + delta) end)
            return b
        end
        local up, down = arrow("Up", -1), arrow("Down", 1)
        up:SetPoint("BOTTOM", scrollBar, "TOP")
        down:SetPoint("TOP", scrollBar, "BOTTOM")
        self.scrollUp, self.scrollDown = up, down
    end

    scrollBar:SetValue(0)
    scrollBar:SetScript("OnValueChanged", function(_, value)
        state.scrollOffset = math.floor(value)
        TSF:UpdateListRows()
    end)

    listPanel:SetScript("OnMouseWheel", function(_, delta)
        local cur = scrollBar:GetValue()
        scrollBar:SetValue(cur - delta * 3)
    end)

    self.listPanel = listPanel
    self.scrollBar = scrollBar
end

-- Prices.lua: a recipe row's profit or cost before its right-hand text
-- (Settings > Prices > Recipe list shows); a dash when it has none, a gray
-- BoP when its item binds when picked up (only a vendor buys it)
local function ProfitPrefix(entry)
    local P = addon.Prices
    -- the Vendor shuffle view (2.2.0): profit from a vendor and per hour
    if state.showTab == "vendor" and P and P:Enabled() then
        local v = P:ShuffleCached(entry, state.profName)
        if not (v and v.profit) then return "|cff666666-|r  " end
        return P:SignedMoney(v.profit, true) .. " |cff888888" .. P:Money(v.perHour, true) .. "/h|r  "
    end
    if P and P:ListCostOn() then
        -- the cost alone, an enchant's too (rokartm); a BoP item costs the same
        local c = P:ListCost(entry, state.profName)
        if not c then return "|cff666666-|r  " end
        return P:Money(c, true) .. "  "
    end
    if not (P and P:ListProfitOn()) then return "" end
    local v, bop = P:ListProfit(entry, state.profName)
    if bop then return "|cff808080BoP|r  " end
    if not v then return "|cff666666-|r  " end
    return P:SignedMoney(v, true) .. "  "
end

function TSF:UpdateListRows()
    local recipes = state.recipes
    local offset = state.scrollOffset
    local shown = self:ListRows()   -- fewer while the craft strip shows

    for i = 1, VISIBLE_ROWS do
        local row = self.listRows[i]
        local dataIdx = i + offset
        local entry = i <= shown and recipes[dataIdx] or nil

        row.selectedBg:Hide()
        row.headerBg:Hide()
        row.favStar:Hide()

        if entry then
            row:Show()

            if entry.isHeader then
                row._dc = nil
                row.icon:Hide()
                local arrow = entry.isCollapsed and "|cffcccccc+ |r" or "|cffcccccc- |r"
                local indent = 4
                if entry.headerType == "subcategory" then
                    indent = 18
                    row.nameText:SetTextColor(0.8, 0.7, 0.4)
                else
                    row.nameText:SetTextColor(DIFF_COLORS.header.r, DIFF_COLORS.header.g, DIFF_COLORS.header.b)
                end
                if Theme:IsClassic() then
                    -- Classic: Blizzard's +/- expand buttons instead of text.
                    row.icon:SetTexture(entry.isCollapsed and "Interface\\Buttons\\UI-PlusButton-Up"
                        or "Interface\\Buttons\\UI-MinusButton-Up")
                    row.icon:SetPoint("LEFT", indent, 0)
                    row.icon:Show()
                    row.nameText:SetText(entry.name)
                    row.nameText:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
                else
                    row.nameText:SetText(arrow .. entry.name)
                    row.nameText:SetPoint("LEFT", indent, 0)
                end
                row.rightText:SetText("|cff888888(" .. entry.count .. ")|r")
                row.headerBg:Show()
            else
                -- 2.2.5 (Avo): recipes indent under their header, one step
                -- more under a subcategory. Only a list with headers
                -- (Category and Rarity sort, not the Vendor view) indents.
                local recipeIndent = 0
                if self._listGrouped then
                    -- a subcategory's extra step only under its own header
                    recipeIndent = (entry.subcategory and self._listByCategory
                        and not entry.inFavorites) and 28 or 14
                end
                local fav = self:IsFavoriteEntry(entry)

                -- Icons resolve lazily, HERE, for the ~20 rows actually on
                -- screen: the item icon for a missing recipe (LoadRecipes used
                -- to prefetch one GetItemInfo per missing recipe on every
                -- rebuild), then the synced spellID for enchants, which have
                -- no itemID at all. A scanned icon always wins.
                local rowIcon = entry.icon
                    or (entry.itemID and entry.itemID ~= 0 and GetItemIcon and GetItemIcon(entry.itemID))
                    or (entry.spellID and GetSpellTexture and GetSpellTexture(entry.spellID))
                if rowIcon then
                    row.icon:SetTexture(rowIcon)
                    row.icon:SetPoint("LEFT", 2 + recipeIndent, 0)
                    row.icon:Show()
                    row.nameText:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)
                    if fav then row.favStar:Show() end
                else
                    row.icon:Hide()
                    row.nameText:SetPoint("LEFT", 4 + recipeIndent, 0)
                end

                local dc, rowDiff
                if entry.isKnown then
                    rowDiff = entry.difficulty
                    dc = DiffColor(rowDiff)
                else
                    rowDiff = LearnedDiff(entry, state.skillLevel)
                    dc = rowDiff and DiffColor(rowDiff) or NO_DIFF_COLOR
                end
                -- no icon to put the star on: it goes before the name
                local favMark = (fav and not rowIcon) and FAV_STAR_INLINE or ""
                row.nameText:SetText(favMark .. addon:DiffMarker(rowDiff) .. entry.name)
                row.nameText:SetTextColor(dc.r, dc.g, dc.b)

                if entry.isKnown then
                    local avail = entry.numAvail or 0
                    -- Enchants (itemID 0) report no numAvail, so the list
                    -- count falls back to reagents in bags -- same as the
                    -- detail panel + craft bar. Own character only
                    -- (ReagentCraftCount reads your own bags).
                    if avail == 0 and not state._viewCharKey
                       and (not entry.itemID or entry.itemID == 0) then
                        avail = self:ReagentCraftCount(entry)
                    end
                    local skipped
                    avail, skipped = self:ShownCount(entry, avail)
                    local rangeStr = ""
                    local sr = GetSkillRange(entry)

                    if RANGE_NUMBERS_HIDDEN[state.profName] or state.showTab == "vendor" then
                        -- Range numbers known-unreliable for this profession
                        -- (smelting); suppress until the 1.0.1 game-sourced
                        -- rework. Name color (from the game) still shows.
                        rangeStr = ""
                    elseif state.sortBy == "Skill-ups" and sr then
                        -- Show tier threshold: "310 to yellow" with colors
                        local threshold, targetName, targetHex
                        if entry.difficulty == "optimal" then
                            threshold = sr[2]
                            targetName = "yellow"
                            targetHex = DIFF_COLORS.medium.hex
                        elseif entry.difficulty == "medium" then
                            threshold = sr[3]
                            targetName = "green"
                            targetHex = DIFF_COLORS.easy.hex
                        elseif entry.difficulty == "easy" then
                            threshold = sr[4]
                            targetName = "gray"
                            targetHex = DIFF_COLORS.trivial.hex
                        end
                        if threshold then
                            rangeStr = dc.hex .. threshold .. "|r " .. targetHex .. "to " .. targetName .. "|r "
                        end
                    elseif sr then
                        rangeStr = "|cff888888" .. SkillRangeCompact(sr) .. "|r "
                    end

                    -- with your bank (2.2.0, Lucido): "[6] [10]", the second
                    -- in the Reagents list's azure; "[4]" alone when only the
                    -- bank makes any. Colorblind markers: "[10 bank]", as
                    -- "[300 low]" below (Blizzard's rule: text where a color
                    -- alone carries meaning)
                    local bankAvail = self:BankCraftCount(entry, avail, skipped)
                    local bankStr = bankAvail and ("|cff3fc7ff[" .. bankAvail
                        .. (addon:ColorblindMarkers() and " bank" or "") .. "]|r") or ""
                    -- on cooldown: the pocket watch after the counts
                    local cdMark = ""
                    if self:CooldownSuffix(entry) ~= "" then
                        cdMark = COOLDOWN_MARK
                    end
                    if avail > 0 then
                        row.rightText:SetText(ProfitPrefix(entry) .. rangeStr .. "|cff00ff00[" .. avail .. "]|r"
                            .. (bankAvail and " " or "") .. bankStr .. cdMark)
                    else
                        row.rightText:SetText(ProfitPrefix(entry) .. rangeStr .. bankStr .. cdMark)
                    end
                else
                    local vis = ShownSources(entry)
                    local src = (vis and vis[1] and vis[1].method) or entry.source or ""
                    local c = SOURCE_COLORS[src] or "|cff888888"
                    local displaySrc = src:sub(1,1):upper() .. src:sub(2)
                    -- the detail panel's label when the source has one
                    -- ("Recipe item" for a pattern seen in your bags)
                    if vis and vis[1] and vis[1].label then displaySrc = vis[1].label end
                    -- flag recipes obtainable more than one way (this faction)
                    if vis and #vis > 1 then displaySrc = displaySrc .. "+" end
                    local skillText = ""
                    local entryReq = GetSkillReq(entry)
                    if entryReq then
                        if (state.skillLevel or 0) >= entryReq then
                            skillText = " |cff00ff00[" .. entryReq .. "]|r"
                        else
                            skillText = " |cffff4444[" .. entryReq
                                .. (addon:ColorblindMarkers() and " low" or "") .. "]|r"
                        end
                    end
                    row.rightText:SetText(ProfitPrefix(entry) .. c .. displaySrc .. "|r" .. skillText)
                end
                -- the name stops short of the right-hand text whenever there
                -- is any: "320 to yellow" or "Vendor+ [70]" is wider than the
                -- old 40 inset, and long enchant names ran under it (Sushi
                -- 2026-12-20)
                local rt = row.rightText:GetText()
                if rt and rt ~= "" then
                    row.nameText:SetPoint("RIGHT", row.rightText, "LEFT", -4, 0)
                else
                    row.nameText:SetPoint("RIGHT", -40, 0)
                end

                row._dc = dc
                if entry.name == state.selected then
                    self:PaintSelected(row, true)
                end
            end
        else
            row:Hide()
        end
    end
end

-- Classic, as Blizzard's TBC trade skill window: the selected recipe's
-- highlight bar takes the recipe's difficulty color and its name turns
-- white (Blizzard_TradeSkillUI TBC: TradeSkillHighlight:SetVertexColor,
-- name:SetTextColor(HIGHLIGHT_FONT_COLOR)). Modern only shows the bar.
function TSF:PaintSelected(row, selected)
    if selected then
        row.selectedBg:Show()
    else
        row.selectedBg:Hide()
    end
    if not Theme:IsClassic() or not row._dc then return end
    local dc = row._dc
    if selected then
        row.selectedBg:SetVertexColor(dc.r, dc.g, dc.b, 1)
        row.nameText:SetTextColor(1, 1, 1)
    else
        row.nameText:SetTextColor(dc.r, dc.g, dc.b)
    end
end

-- The craft bar's quantity box and its - / + buttons show and hide together.
function TSF:SetQtyShown(shown)
    for _, w in ipairs({ self.qtyBox, self.qtyMinus, self.qtyPlus }) do
        if shown then w:Show() else w:Hide() end
    end
end

function TSF:UpdateListHighlights()
    for i = 1, VISIBLE_ROWS do
        local row = self.listRows[i]
        local dataIdx = i + state.scrollOffset
        local entry = state.recipes[dataIdx]
        self:PaintSelected(row, entry and not entry.isHeader and entry.name == state.selected)
    end
end

----------------------------------------------------------------------
-- Update craftable counts mid-batch (lightweight, no full rebuild)
----------------------------------------------------------------------
function TSF:UpdateCraftableCounts()
    if not state.recipes then return end

    -- Both APIs report a count and a tier: GetTradeSkillInfo returns them
    -- 2nd and 3rd, GetCraftInfo 3rd and 4th (the old comment here claimed
    -- the Craft API had no count, which is why enchanting counts never
    -- refreshed mid-batch).
    local isCraft = state.isCraftWindow
    for _, entry in ipairs(state.recipes) do
        if entry.isKnown and entry.gameIndex then
            local skillType, numAvail = addon.Source:GetRowState(entry.gameIndex, isCraft)
            entry.numAvail = numAvail or 0
            if skillType and skillType ~= "header" and skillType ~= "subheader" then
                entry.difficulty = skillType
            end

            -- Also update allRecipes so detail panel stays consistent
            if state.allRecipes[entry.name] then
                state.allRecipes[entry.name].numAvail = numAvail or 0
                if skillType and skillType ~= "header" and skillType ~= "subheader" then
                    state.allRecipes[entry.name].difficulty = skillType
                end
            end
        end
    end

    self:UpdateListRows()

    if state.selected then
        self:UpdateCraftBar()
        -- Refresh the detail panel reagent counts + "Can make" text.
        -- BAG_UPDATE fires during crafting so DataStore inventory is
        -- already current by the time TRADE_SKILL_UPDATE reaches us.
        self:RefreshDetailPanel(true)
    end

    -- Refresh material calculator if it's open
    if self.calcPanel and self.calcPanel:IsShown() then
        self:RefreshCalcPanel()
    end
end

----------------------------------------------------------------------
-- Detail panel (right side)
----------------------------------------------------------------------
-- Format a cooldown remaining-time as "Xd Yh" / "Xh Ym" / "Ym" / "<1m".
local function fmtCooldown(secs)
    secs = math.max(0, math.floor(secs))
    local d = math.floor(secs / 86400); secs = secs % 86400
    local h = math.floor(secs / 3600);  secs = secs % 3600
    local m = math.floor(secs / 60)
    if d > 0 then return d .. "d " .. h .. "h" end
    if h > 0 then return h .. "h " .. m .. "m" end
    if m > 0 then return m .. "m" end
    return "<1m"
end
-- the Cooldowns tab's times read the same (UI/CooldownsPanel.lua)
TSF.FormatCooldown = fmtCooldown

-- Orange "\nOn cooldown: ready in ..." suffix for the viewed character's recipe
-- (self or a scanned alt), or "" if none active. Uses the absolute readyAt from
-- scan time so it stays correct across relog. Appended to the detail "Can make"
-- line: the \n grows that FontString and its BOTTOMLEFT-anchored dependents shift
-- down on their own, so no layout re-anchoring is needed. For a friend or
-- guildmate it ends with when they synced, and turns gray when that is old.
-- "" in a linked book: the time would be yours, not its owner's (2.3.1).
function TSF:CooldownSuffix(recipe)
    if state._isLinkedView then return "" end
    local viewChar = state._viewCharKey or addon:PlayerKey()
    local prof = DS and DS:GetProfession(viewChar, state.profName)
    local rr = prof and prof.recipes and prof.recipes[recipe.name]
    local readyAt = rr and rr.cooldownReadyAt
    if readyAt and readyAt > time() then
        local note, old = self:CooldownSynced()
        return "\n" .. (old and "|cff808080" or "|cffff8800") .. "On cooldown: ready in "
            .. fmtCooldown(readyAt - time()) .. "|r" .. note
    end
    return ""
end

-- " (synced 4h ago)" when the window shows a friend's or guildmate's
-- recipes, and whether that is past Settings > Friend data > "Cooldowns
-- turn gray after" (2.2.10). "" and false for you and your alts.
function TSF:CooldownSynced()
    local CDP = addon.CooldownsPanel
    local char = CDP and state._viewCharKey and DS and DS:GetCharacter(state._viewCharKey)
    if not (char and char.isRemote) then return "", false end
    local age = CDP:SyncAge(char)
    local old = CDP:IsOldAge(age)
    return " " .. (old and "|cff808080" or "|cffb3b3b3") .. "(" .. CDP:SyncedText(age) .. ")|r", old
end

-- Green "\nCooldown ready" for a known cooldown craft (the baked
-- addon.Cooldowns, Data/Cooldowns.lua) with no cooldown running, or "".
-- It only speaks of the timer, never the reagents (m4ru 11-25). For an alt
-- or a friend it holds as of their last scan, as the orange line does.
-- Not in a linked list: PB has no cooldown times for it.
function TSF:CooldownReadySuffix(recipe)
    local C = addon.Cooldowns
    if not (C and recipe and recipe.isKnown and recipe.spellID and C[recipe.spellID])
       or state._isLinkedView or self:CooldownSuffix(recipe) ~= "" then
        return ""
    end
    local note, old = self:CooldownSynced()
    return "\n" .. (old and "|cff808080" or "|cff00ff00") .. "Cooldown ready|r" .. note
end

-- The Scan button's width, and while it reads "Stop 3/12"
TSF.SCAN_W, TSF.SCAN_STOP_W = 50, 80

-- The two Scan buttons' tooltip: what is searched, then who runs it
function TSF:ScanTooltip(btn, title, what)
    GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
    GameTooltip:SetText(title, 1, 1, 1)
    GameTooltip:AddLine(what, nil, nil, nil, true)
    if addon.AuctionPrices:ScanRoute() == "auctionator" then
        GameTooltip:AddLine("Auctionator runs the search and opens its Shopping tab.", 0.7, 0.7, 0.7, true)
    else
        GameTooltip:AddLine("ProfessionBuddy searches one item at a time. Click again to stop.", 0.7, 0.7, 0.7, true)
    end
    GameTooltip:Show()
end

-- The Scan buttons show while the auction house is open and something can
-- run the search (AuctionPrices.lua ScanRoute). The one that started PB's
-- own scan reads "Stop 3/12"; the other waits.
function TSF:UpdateScanButtons()
    local one, list, AP = self.scanBtn, self.scanListBtn, addon.AuctionPrices
    if not (one and list and AP) then return end
    local sc = AP._scan
    local from = sc and sc.from
    local shown = from ~= nil or AP:ScanRoute() ~= nil
    local busy = sc ~= nil or AP._full ~= nil
    local stop = from and ("Stop " .. math.max(sc.i, 1) .. "/" .. #sc.list)
    one:SetText(from == "recipe" and stop or "Scan")
    one:SetWidth(from == "recipe" and self.SCAN_STOP_W or self.SCAN_W)
    local text = from == "list" and stop or "Scan list"
    local flat = not Theme:IsClassic()
    if flat then list.label:SetText(text) else list:SetText(text) end
    one:SetEnabled(not busy or from == "recipe")
    list:SetEnabled(not busy or from == "list")
    if flat then
        -- Modern's own button has no disabled look
        if list:IsEnabled() then list.label:SetTextColor(1, 0.82, 0) else list.label:SetTextColor(0.5, 0.5, 0.5) end
    end
    one:SetShown(shown)
    list:SetShown(shown)
    self:FitDetailName()
end

-- The recipe name ends before the Scan button while that shows. A name
-- too long for two lines there uses the smaller font.
function TSF:FitDetailName()
    local name, scan = self.detName, self.scanBtn
    local shown = scan:IsShown()
    name:SetPoint("RIGHT", shown and scan or self.favBtn, "LEFT", -6, 0)
    local r, g, b = name:GetTextColor()
    name:SetFontObject(GameFontNormalLarge)
    if shown then
        -- the scroll child, less the icon, Share, the star and their gaps
        local room = DETAIL_W - 40 - 44 - 90 - 6 - 4 - scan:GetWidth()
        local used = tonumber(name.GetUnboundedStringWidth and name:GetUnboundedStringWidth() or name:GetStringWidth())
        if used and used > room * 1.7 then name:SetFontObject(GameFontNormal) end
    end
    if type(r) == "number" then name:SetTextColor(r, g, b) end
end

function TSF:BuildDetailPanel(parent)
    local topOffset = -106

    local detail = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    detail:SetPoint("TOPLEFT", parent, "TOPLEFT", LIST_W + 18, topOffset)
    detail:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -10, 30 + CRAFT_BAR_H + 2)   -- 2 px gap above the craft bar
    Theme:SetBackdrop(detail, "pane")
    Theme:BackdropColor(detail, "detailPane")
    Theme:BorderColor(detail, "detailPane")

    local placeholder = detail:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    placeholder:SetPoint("CENTER")
    placeholder:SetText("Select a recipe")
    placeholder:SetTextColor(0.4, 0.4, 0.4)
    self.detPlaceholder = placeholder

    if Theme:IsClassic() and addon.Source.flavor == "classic" then
        -- Classic on TBC Classic Anniversary: a watermark (UpdateWatermark).
        local wm = detail:CreateTexture(nil, "ARTWORK")
        wm:SetSize(160, 160)
        wm:SetPoint("BOTTOMRIGHT", detail, "BOTTOMRIGHT", -30, 12)
        wm:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        wm:SetAlpha(0.07)
        wm:Hide()
        self.watermark = wm
    end

    -- ScrollFrame: wraps all detail content so it scrolls when
    -- the embedded tooltip + reagents exceed available height
    local scrollFrame = CreateFrame("ScrollFrame", nil, detail, "UIPanelScrollFrameTemplate")
    -- Classic's pane border (edge 16) is about 5.5 px wide, so its scroll
    -- area sits 2 px further in: scrolled content and the scroll bar stop
    -- short of the border. Modern's thinner border keeps 4 px.
    local inset = Theme:IsClassic() and 6 or 4
    scrollFrame:SetPoint("TOPLEFT", inset, -inset)
    scrollFrame:SetPoint("BOTTOMRIGHT", -20 - inset, inset)

    local scrollChild = CreateFrame("Frame", nil, scrollFrame)
    scrollChild:SetWidth(DETAIL_W - 40)
    scrollFrame:SetScrollChild(scrollChild)
    self.detScrollFrame = scrollFrame
    self.detScrollChild = scrollChild

    -- Enable mouse-wheel scrolling on the detail panel itself
    detail:EnableMouseWheel(true)
    detail:SetScript("OnMouseWheel", function(_, delta)
        local current = scrollFrame:GetVerticalScroll()
        local maxScroll = scrollFrame:GetVerticalScrollRange()
        local step = 30
        local newVal = math.max(0, math.min(maxScroll, current - (delta * step)))
        scrollFrame:SetVerticalScroll(newVal)
    end)

    -- All content below is parented to scrollChild
    local sc = scrollChild

    local detIcon = sc:CreateTexture(nil, "ARTWORK")
    detIcon:SetSize(32, 32)
    detIcon:SetPoint("TOPLEFT", 6, -6)
    detIcon:Hide()
    self.detIcon = detIcon
    -- how many one craft makes, on the icon as Blizzard's window shows it
    -- ("2", "1-3"; 2.1.1, Hircus)
    local detCount = sc:CreateFontString(nil, "OVERLAY", "NumberFontNormal")
    detCount:SetPoint("BOTTOMRIGHT", detIcon, "BOTTOMRIGHT", -1, 2)
    detCount:SetJustifyH("RIGHT")
    self.detCount = detCount

    -- Share: opens the chat box on a channel with the recipe's link typed.
    local shareBtn = CreateFrame("Button", nil, sc, "UIPanelButtonTemplate")
    shareBtn:SetSize(56, 20)
    shareBtn:SetPoint("TOPRIGHT", sc, "TOPRIGHT", -10, -12)
    shareBtn:SetText("Share")
    shareBtn:SetScript("OnClick", function(btn) TSF:ShowShareMenu(btn) end)
    shareBtn:SetScript("OnEnter", function(btn)
        GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
        GameTooltip:SetText("Share", 1, 1, 1)
        GameTooltip:AddLine("Open the chat box on a channel with this recipe's link typed.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    shareBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.shareBtn = shareBtn

    -- Favorite (2.2.9, Hircus): the Cooldowns tab's star, gold when the
    -- recipe is a favorite. Favorites list first, in their own group.
    local favBtn = CreateFrame("Button", nil, sc)
    favBtn:SetSize(20, 20)
    favBtn:SetPoint("RIGHT", shareBtn, "LEFT", -4, 0)
    local favTex = favBtn:CreateTexture(nil, "ARTWORK")
    favTex:SetAllPoints()
    favTex:SetTexture("Interface\\Common\\FavoritesIcon")
    favBtn.icon = favTex
    favBtn:SetScript("OnClick", function() TSF:ToggleSelectedFavorite() end)
    favBtn:SetScript("OnEnter", function(btn)
        GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
        GameTooltip:SetText("Favorite", 1, 1, 1)
        GameTooltip:AddLine("Pin this recipe in a Favorites group at the top of the recipe list, on all your characters.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    favBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.favBtn = favBtn

    -- Scan (2.2.11, Avo): this recipe's auction prices, while the auction
    -- house is open (UpdateScanButtons)
    local scanBtn = CreateFrame("Button", nil, sc, "UIPanelButtonTemplate")
    scanBtn:SetSize(TSF.SCAN_W, 20)
    scanBtn:SetPoint("RIGHT", favBtn, "LEFT", -4, 0)
    scanBtn:SetText("Scan")
    scanBtn:SetScript("OnClick", function()
        addon.AuctionPrices:ScanRecipe(self:GetSelectedRecipe(), state.profName)
    end)
    scanBtn:SetScript("OnEnter", function(btn)
        self:ScanTooltip(btn, "Scan", "Search the auction house for this recipe's item and materials, and the materials of any part your characters can craft.")
    end)
    scanBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    scanBtn:Hide()
    self.scanBtn = scanBtn

    local detName = sc:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    detName:SetPoint("LEFT", detIcon, "RIGHT", 6, 0)
    detName:SetPoint("RIGHT", favBtn, "LEFT", -6, 0)
    detName:SetJustifyH("LEFT")
    self.detName = detName

    local nameDivider = sc:CreateTexture(nil, "ARTWORK")
    nameDivider:SetSize(DETAIL_W - 40, 1)
    nameDivider:SetPoint("TOPLEFT", detIcon, "BOTTOMLEFT", 0, -4)
    Theme:Fill(nameDivider, "divider")
    self.nameDivider = nameDivider

    local detDiff = sc:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    detDiff:SetPoint("TOPLEFT", nameDivider, "BOTTOMLEFT", 0, -6)
    detDiff:SetWidth(DETAIL_W - 40)
    detDiff:SetJustifyH("LEFT")
    self.detDiff = detDiff

    local detRange = sc:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    detRange:SetPoint("TOPLEFT", detDiff, "BOTTOMLEFT", 0, -2)
    detRange:SetWidth(DETAIL_W - 40)
    detRange:SetJustifyH("LEFT")
    self.detRange = detRange

    local detSkill = sc:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    detSkill:SetPoint("TOPLEFT", detRange, "BOTTOMLEFT", 0, -2)
    self.detSkill = detSkill

    local detCat = sc:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    detCat:SetPoint("TOPLEFT", detSkill, "BOTTOMLEFT", 0, -2)
    self.detCat = detCat

    local detSource = sc:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    detSource:SetPoint("TOPLEFT", detCat, "BOTTOMLEFT", 0, -2)
    self.detSource = detSource

    -- WoW: Forever (Knowledge.lua): the Source line names the trainers and
    -- vendors seen, so it wraps inside the panel, and hovering it lists
    -- every one of them.
    if addon.Knowledge then
        detSource:SetWidth(DETAIL_W - 40)
        detSource:SetJustifyH("LEFT")
        local hover = CreateFrame("Frame", nil, sc)
        hover:SetAllPoints(detSource)
        hover:EnableMouse(true)
        hover:SetScript("OnEnter", function(f)
            local lines = f.spellID and addon.Knowledge:TooltipLines(f.spellID,
                FactionHideOn() and PlayerFaction() or nil)
            if not lines then return end
            GameTooltip:SetOwner(f, "ANCHOR_RIGHT")
            for _, l in ipairs(lines) do GameTooltip:AddLine(l, 1, 1, 1) end
            GameTooltip:Show()
        end)
        hover:SetScript("OnLeave", function() GameTooltip:Hide() end)
        self.detSourceHover = hover
    end

    local detCanMake = sc:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    detCanMake:SetPoint("TOPLEFT", detSource, "BOTTOMLEFT", 0, -8)
    -- the lines of a font string centre on its widest one by default: every
    -- line under Can make (the cooldown line, a wrapped Skip vendor items
    -- note) starts at the left edge instead (m4ru 11-25)
    detCanMake:SetJustifyH("LEFT")
    self.detCanMake = detCanMake

    -- Prices.lua: what one craft costs, sells for and makes, under Can make.
    -- Hovering it lists each material's price and where it came from.
    local detPrice = sc:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    detPrice:SetPoint("TOPLEFT", detCanMake, "BOTTOMLEFT", 0, -4)
    detPrice:SetWidth(DETAIL_W - 40)
    detPrice:SetJustifyH("LEFT")
    detPrice:Hide()
    self.detPrice = detPrice
    local priceHover = CreateFrame("Frame", nil, sc)
    priceHover:SetAllPoints(detPrice)
    priceHover:EnableMouse(true)
    priceHover:SetScript("OnEnter", function(f)
        if not (f.result and addon.Prices) then return end
        GameTooltip:SetOwner(f, "ANCHOR_RIGHT")
        addon.Prices:FillTooltip(GameTooltip, f.result)
        GameTooltip:Show()
    end)
    priceHover:SetScript("OnLeave", function() GameTooltip:Hide() end)
    priceHover:Hide()
    self.detPriceHover = priceHover

    -- "Show totals" (Kluga 2026-12-16) under the price line, and when it is
    -- on, the price line for every craft under it (TSF:ShowPriceTotals).
    -- One switch for every profession, kept between opens.
    local totalsCB = CreateFrame("CheckButton", nil, sc, "UICheckButtonTemplate")
    totalsCB:SetSize(18, 18)
    totalsCB:SetPoint("TOPLEFT", detPrice, "BOTTOMLEFT", -3, -1)
    local totalsText = totalsCB:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    totalsText:SetPoint("LEFT", totalsCB, "RIGHT", 1, 0)
    totalsText:SetText("Show totals")
    totalsText:SetTextColor(0.9, 0.9, 0.9)
    totalsCB.text = totalsText
    totalsCB:SetScript("OnClick", function(cb)
        addon.db.settings.showPriceTotals = cb:GetChecked() and true or false
        if state.selected then self:RefreshDetailPanel(true) end
    end)
    totalsCB:Hide()
    self.detTotalsCB = totalsCB
    local detTotals = sc:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    detTotals:SetPoint("TOPLEFT", totalsCB, "BOTTOMLEFT", 3, -1)
    detTotals:SetWidth(DETAIL_W - 40)
    detTotals:SetJustifyH("LEFT")
    detTotals:Hide()
    self.detTotals = detTotals

    -- v6: Embedded item tooltip (shows item stats/effects)
    local itemTooltipHeader = sc:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    itemTooltipHeader:SetText("- Item info")
    itemTooltipHeader:SetTextColor(1, 0.82, 0)
    self.itemTooltipHeader = itemTooltipHeader

    -- 2.2.0, GitHub #12 (philippeop): a click on the heading folds the box
    -- away and back, "- Item info" / "+ Item info" like the recipe list's
    -- category headers; kept across sessions. Settings has "Show Item info"
    -- to turn it off altogether.
    local fold = CreateFrame("Button", nil, sc)
    fold:SetPoint("TOPLEFT", itemTooltipHeader, "TOPLEFT", -2, 3)
    fold:SetSize(150, 18)
    fold:SetScript("OnEnter", function(b)
        itemTooltipHeader:SetTextColor(1, 1, 1)
        GameTooltip:SetOwner(b, "ANCHOR_TOP")
        GameTooltip:SetText(addon.db.settings.itemInfoFolded and "Click to show" or "Click to hide")
        GameTooltip:Show()
    end)
    fold:SetScript("OnLeave", function()
        itemTooltipHeader:SetTextColor(1, 0.82, 0)
        GameTooltip:Hide()
    end)
    fold:SetScript("OnClick", function()
        local S = addon.db.settings
        S.itemInfoFolded = not S.itemInfoFolded
        GameTooltip:Hide()
        self:RefreshDetailPanel(true)
    end)
    fold:Hide()
    self.itemInfoFold = fold

    -- The tool and station lines when the Item info box is folded or off
    -- (they live inside the box otherwise): under the price line
    local detTools = sc:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    detTools:SetWidth(DETAIL_W - 40)
    detTools:SetJustifyH("LEFT")
    detTools:Hide()
    self.detTools = detTools

    -- "Back" after a click on a material took you to its recipe (2.2.0,
    -- GitHub #13): under Share, right of the Difficulty line, the same
    -- size for every recipe; its tooltip names the recipe (ShowBackLine).
    -- Share's bottom is 13 above the divider's: just under the divider.
    local detBack = CreateFrame("Button", nil, sc, "UIPanelButtonTemplate")
    detBack:SetSize(56, 18)
    detBack:SetPoint("TOPRIGHT", self.shareBtn, "BOTTOMRIGHT", 0, -13)
    detBack:SetNormalFontObject(GameFontNormalSmall)
    detBack:SetHighlightFontObject(GameFontHighlightSmall)
    detBack:SetText("Back")
    detBack:SetScript("OnClick", function() self:JumpBack() end)
    detBack:SetScript("OnEnter", function(btn)
        GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
        GameTooltip:SetText("Back to " .. tostring(btn.backTo), 1, 1, 1)
        GameTooltip:Show()
    end)
    detBack:SetScript("OnLeave", function() GameTooltip:Hide() end)
    detBack:Hide()
    self.detBack = detBack

    local itemTooltipDivider = sc:CreateTexture(nil, "ARTWORK")
    itemTooltipDivider:SetSize(DETAIL_W - 40, 1)
    Theme:Fill(itemTooltipDivider, "dividerFaint")
    self.itemTooltipDivider = itemTooltipDivider

    -- We use a real GameTooltip-style frame embedded in the panel
    -- GameTooltipTemplate sets strata to TOOLTIP; kept on the window's layer
    -- so the transient hover GameTooltip (TOOLTIP strata) always renders on
    -- top, and a window in front of this one covers it.
    local embeddedTip = CreateFrame("GameTooltip", "ProfBuddyDetailTooltip", sc, "GameTooltipTemplate")
    addon.UI:LayerInside(self.frame, embeddedTip)
    embeddedTip:SetOwner(sc, "ANCHOR_NONE")
    embeddedTip:SetPoint("TOPLEFT", 0, 0)
    embeddedTip:SetScale(0.9)
    -- Tooltip skins (ElvUI's among them) restyle every tooltip through
    -- Blizzard's SharedTooltip_SetBackdropStyle and leave out the ones marked
    -- IsEmbedded. Marked, Blizzard hides this box's own border too, so PB
    -- draws the game's tooltip border and background behind it instead:
    -- TooltipDefaultLayout through NineSliceUtil, as Blizzard does for
    -- GameTooltip (SharedXML NineSlice.lua and NineSliceLayouts.lua, on both
    -- clients). The box then looks the same with or without a skin.
    embeddedTip.IsEmbedded = true
    if embeddedTip.NineSlice then embeddedTip.NineSlice:Hide() end
    local box = CreateFrame("Frame", nil, sc)
    addon.UI:LayerInside(self.frame, box)
    box:SetScale(0.9)
    box:SetAllPoints(embeddedTip)
    if NineSliceUtil and NineSliceUtil.GetLayout and NineSlicePanelMixin and Mixin then
        Mixin(box, NineSlicePanelMixin)
        local layout = NineSliceUtil.GetLayout("TooltipDefaultLayout")
        if layout then
            NineSliceUtil.ApplyLayout(box, layout)
            local bg = TOOLTIP_DEFAULT_BACKGROUND_COLOR
            if bg and bg.GetRGB then box:SetCenterColor(bg:GetRGB()) end
        end
    end
    embeddedTip:SetFrameLevel(box:GetFrameLevel() + 1)
    box:Hide()
    embeddedTip:HookScript("OnShow", function() box:Show() end)
    embeddedTip:HookScript("OnHide", function() box:Hide() end)
    self.itemInfoBox = box
    embeddedTip:Hide()
    self.embeddedTip = embeddedTip

    -- Reagents
    local reagentDivider = sc:CreateTexture(nil, "ARTWORK")
    reagentDivider:SetSize(DETAIL_W - 40, 1)
    Theme:Fill(reagentDivider, "dividerFaint")
    self.reagentDivider = reagentDivider

    local reagentHeader = sc:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    reagentHeader:SetText("Reagents")
    reagentHeader:SetTextColor(1, 0.82, 0)
    self.reagentHeader = reagentHeader

    local REAGENT_COL_W = math.floor((DETAIL_W - 44) / 2)

    self.reagentRows = {}
    for i = 1, 14 do
        local rFrame = CreateFrame("Frame", nil, sc)
        rFrame:SetSize(REAGENT_COL_W, 22)

        local rIcon = rFrame:CreateTexture(nil, "ARTWORK")
        rIcon:SetSize(18, 18)
        rIcon:SetPoint("LEFT", 0, 0)
        rFrame.icon = rIcon

        if Theme:IsClassic() then
            -- Classic: Blizzard's quest item slot (QuestItemTemplate), scaled
            -- from its 39 px icon to this 18 px one: the item button frame
            -- around the icon and the NameFrame banner behind the name.
            local slot = rFrame:CreateTexture(nil, "BORDER")
            slot:SetTexture("Interface\\Buttons\\UI-Quickslot2")
            slot:SetSize(18 * 64 / 37, 18 * 64 / 37)
            slot:SetPoint("CENTER", rIcon, "CENTER")
            local banner = rFrame:CreateTexture(nil, "BACKGROUND")
            banner:SetTexture("Interface\\QuestFrame\\UI-QuestItemNameFrame")
            -- cropped to its drawn bar; PlaceReagentBanner sets its ends
            banner:SetTexCoord(BANNER_EDGE, 1 - BANNER_EDGE, 0, 1)
            banner:SetHeight(64 * 18 / 39)
            rFrame.banner = banner
        end

        local rName = rFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        rName:SetPoint("LEFT", rIcon, "RIGHT", 4, 0)
        rName:SetPoint("RIGHT", rFrame, "RIGHT", -36, 0)
        rName:SetWordWrap(false)
        rFrame.nameText = rName

        local rCount = rFrame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        rCount:SetPoint("RIGHT", -4, 0)
        rFrame.countText = rCount

        -- lit while the mouse is over a material a click goes to (#13)
        local rHover = rFrame:CreateTexture(nil, "ARTWORK", nil, -8)   -- under the icon
        rHover:SetAllPoints()
        Theme:Fill(rHover, "menuHover")
        rHover:Hide()
        rFrame.hover = rHover

        rFrame:EnableMouse(true)
        rFrame:SetScript("OnEnter", function(row)
            if row.itemID then
                GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
                GameTooltip:SetItemByID(row.itemID)
                if TSF:AddMaterialHint(GameTooltip, row.itemID, TSF:MaterialNeed(row)) then row.hover:Show() end
                GameTooltip:Show()
            end
        end)
        rFrame:SetScript("OnLeave", function(row) row.hover:Hide(); GameTooltip:Hide() end)
        -- Shift-click a material -> chat link / AH search / socket, via the
        -- client's own router, only with a modifier key held (as recipe
        -- rows). Rows carry itemID, not a link; GetItemInfo's link is nil until
        -- the item is cached, so the first click on an uncached item no-ops.
        -- A plain click goes to the recipe that makes it (#13).
        rFrame:SetScript("OnMouseUp", function(row)
            if not row.itemID then return end
            if IsModifierKeyDown() then
                local link = select(2, GetItemInfo(row.itemID))
                if link then HandleModifiedItemClick(link) end
                return
            end
            if TSF:JumpToMaterial(row.itemID, TSF:MaterialNeed(row)) then
                row.hover:Hide()
                GameTooltip:Hide()
            end
        end)
        rFrame:Hide()
        self.reagentRows[i] = rFrame
    end
    self._reagentColW = REAGENT_COL_W

    -- Alt materials
    local altDivider = sc:CreateTexture(nil, "ARTWORK")
    altDivider:SetSize(DETAIL_W - 40, 1)
    Theme:Fill(altDivider, "dividerFaint")
    self.altDivider = altDivider

    local altHeader = sc:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    altHeader:SetText("Held by:")
    altHeader:SetTextColor(1, 0.82, 0)
    self.altHeader = altHeader

    self.altLines = {}
    for i = 1, 14 do
        local line = sc:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        line:Hide()
        self.altLines[i] = line
    end

    self.detailFrame = detail
end

function TSF:UpdateScrollChildHeight()
    -- Calculate total content height and set the scroll child
    local sc = self.detScrollChild
    if not sc then return end

    -- Find the bottommost visible element
    local bottom = 0
    local function checkRegion(region)
        if region and region.IsShown and region:IsShown() and region.GetBottom and region:GetBottom() then
            local scTop = sc:GetTop()
            if scTop then
                local used = scTop - region:GetBottom()
                if used > bottom then bottom = used end
            end
        end
    end

    -- Check all known content elements
    checkRegion(self.detIcon)
    checkRegion(self.nameDivider)
    checkRegion(self.detCanMake)
    checkRegion(self.detPrice)
    checkRegion(self.detTotalsCB)
    checkRegion(self.detTotals)
    checkRegion(self.detTools)
    checkRegion(self.itemTooltipHeader)
    checkRegion(self.embeddedTip)
    checkRegion(self.reagentDivider)
    checkRegion(self.reagentHeader)
    for _, row in ipairs(self.reagentRows) do checkRegion(row) end
    checkRegion(self.altDivider)
    checkRegion(self.altHeader)
    for _, line in ipairs(self.altLines) do checkRegion(line) end

    -- Add padding at the bottom
    sc:SetHeight(math.max(bottom + 16, 1))
end

function TSF:ClearDetailPanel(preserveScroll)
    -- Don't hide the calc panel here -- RefreshDetailPanel will
    -- re-populate it if it's open. Track the intent instead.
    self._calcWasOpen = self.calcPanel and self.calcPanel:IsShown()
    if self.detScrollFrame then
        if preserveScroll then
            self._savedDetailScroll = self.detScrollFrame:GetVerticalScroll()
        else
            self._savedDetailScroll = nil
            self.detScrollFrame:SetVerticalScroll(0)
        end
    end
    self.detPlaceholder:Show()
    if self.detScrollFrame then self.detScrollFrame:Hide() end
    self.detIcon:Hide()
    if self.detCount then self.detCount:SetText("") end
    self.detName:SetText("")
    self.detDiff:SetText("")
    self.detRange:SetText("")
    self.detSkill:SetText("")
    self.detCat:SetText("")
    self.detSource:SetText("")
    if self.detSourceHover then self.detSourceHover.spellID = nil end
    self.detCanMake:SetText("")
    self.detPrice:SetText("")
    self.detPrice:Hide()
    self.detPriceHover.result = nil
    self.detPriceHover:Hide()
    self.detTotalsCB:Hide()
    self.detTotals:Hide()
    self._detAvail = nil
    self.nameDivider:Hide()
    self.itemTooltipHeader:Hide()
    self.itemTooltipDivider:Hide()
    self.embeddedTip:Hide()
    if self.itemInfoFold then self.itemInfoFold:Hide() end
    if self.detTools then self.detTools:Hide() end
    if self.detBack then self.detBack:Hide() end
    self.reagentDivider:Hide()
    self.reagentHeader:Hide()
    self.altDivider:Hide()
    self.altHeader:Hide()
    for _, row in ipairs(self.reagentRows) do row:Hide() end
    for _, line in ipairs(self.altLines) do line:Hide() end
end

-- How many items one craft of `recipe` makes, from the recipe data
-- (tools/yield_db.py, 2.1.1): { lo, hi, mid, text = "2" or "1-3" }, or nil
-- for one item
function TSF:Made(recipe)
    if not recipe then return nil end
    local data = RDB and RDB.data and state.profName and RDB.data[state.profName]
        and RDB.data[state.profName][recipe.name]
    if not data and recipe.spellID and RDB and RDB.GetRecipeBySpell then
        data = RDB:GetRecipeBySpell(recipe.spellID)
    end
    local mid = tonumber(data and data.yield) or tonumber(recipe.yield) or 1
    local lo = tonumber(data and data.yieldMin) or mid
    local hi = tonumber(data and data.yieldMax) or mid
    if hi <= 1 then return nil end
    return { lo = lo, hi = hi, mid = mid, text = (lo == hi) and tostring(lo) or (lo .. "-" .. hi) }
end

function TSF:RefreshDetailPanel(preserveScroll)
    self:ClearDetailPanel(preserveScroll)
    if not state.selected then return end

    local recipe = self:GetSelectedRecipe()
    if not recipe then return end
    self:ResetQtyOnPick()

    self.detPlaceholder:Hide()
    if self.detScrollFrame then self.detScrollFrame:Show() end
    self.nameDivider:Show()
    self:UpdateFavButton(recipe)

    -- Item icon in detail header
    local iconTex = recipe.icon
    if not iconTex and recipe.itemID then
        iconTex = select(10, GetItemInfo(recipe.itemID))
    end
    if not iconTex and recipe.spellID and GetSpellTexture then
        iconTex = GetSpellTexture(recipe.spellID)  -- real enchant icon for friends
    end
    if iconTex then
        self.detIcon:SetTexture(iconTex)
        self.detIcon:Show()
    else
        self.detIcon:Hide()
    end

    local diffLabels = {
        optimal = "Orange: will level up",
        medium  = "Yellow: may level up",
        easy    = "Green: unlikely to level",
        trivial = "Gray: no skill gain",
    }
    -- orange at the top skill (Source.TOP_RANGE_ORANGE) can't level anyone
    if addon.Source.TOP_RANGE_ORANGE and (state.skillLevel or 0) >= addon:SkillCap() then
        diffLabels.optimal = "Orange: no skill gain at " .. addon:SkillCap()
    end
    local dc
    if recipe.isKnown then
        dc = DiffColor(recipe.difficulty)
        self.detDiff:SetText("Difficulty: " .. (diffLabels[recipe.difficulty] or recipe.difficulty or "unknown")
            .. (self:CapRankHint(recipe) and CAP_RANK_HINT or ""))
    else
        local ld = LearnedDiff(recipe, state.skillLevel)
        dc = ld and DiffColor(ld) or NO_DIFF_COLOR
        self.detDiff:SetText("Difficulty when learned: " .. (ld and diffLabels[ld] or "not known"))
    end
    self.detName:SetText(recipe.name)
    self.detName:SetTextColor(dc.r, dc.g, dc.b)
    self:UpdateScanButtons()
    self.detDiff:SetTextColor(dc.r, dc.g, dc.b)

    local sr = GetSkillRange(recipe)
    if sr and RANGE_NUMBERS_HIDDEN[state.profName] then
        -- Static range numbers known-unreliable for this profession
        -- (smelting) -- hide them rather than show wrong info. The
        -- game-sourced "Difficulty:" label above still shows the real tier.
        self.detRange:SetText("")
    elseif sr then
        if recipe.isKnown then
            -- Known: bracket the tier the game reports (recipe.difficulty)
            -- so the detail panel can't disagree with the recipe list,
            -- even when the static range numbers are off (e.g. smelting).
            self.detRange:SetText(SkillRangeDetailed(sr, state.skillLevel, recipe.difficulty))
        else
            -- Unlearned: difficulty is meaningless (can't craft it yet) and
            -- there's no unlearned tier in this display, so show the range
            -- with NO highlight (nil skill + nil tier brackets nothing).
            self.detRange:SetText(SkillRangeDetailed(sr, nil, nil))
        end
    else
        self.detRange:SetText("")
    end

    local sReq = GetSkillReq(recipe)
    local lvlReq = recipe.reqLevel
    if lvlReq then
        -- Taught by character level (rogue poisons), not by skill.
        local lvl = ViewLevel()
        if not lvl then
            self.detSkill:SetText("Requires level " .. lvlReq)
        elseif lvl >= lvlReq then
            self.detSkill:SetText("|cff00ff00Requires level " .. lvlReq .. " (learnable)|r")
        else
            self.detSkill:SetText("|cffff4444Requires level " .. lvlReq .. " (need " .. (lvlReq - lvl) .. " more)|r")
        end
    elseif sReq and recipe.isKnown then
        -- Already learned: the learn level is history, not a requirement.
        self.detSkill:SetText("|cff888888Learned at: " .. sReq .. "|r")
    elseif sReq then
        local canLearn = (state.skillLevel or 0) >= sReq
        if canLearn then
            self.detSkill:SetText("|cff00ff00Requires: " .. sReq .. " (learnable)|r")
        else
            self.detSkill:SetText("|cffff4444Requires: " .. sReq .. " (need " .. (sReq - state.skillLevel) .. " more)|r")
        end
    else
        self.detSkill:SetText("")
    end

    -- how many one craft makes (2.1.1): on the icon, after the category,
    -- and in Can make below
    local made = self:Made(recipe)
    self.detCount:SetText(made and made.text or "")
    if self.detIcon:IsShown() then self.detCount:Show() else self.detCount:Hide() end
    local makesText = made and ("|cffffd100Makes " .. made.text .. "|r") or nil
    -- a random amount: the prices below are for the middle of the range,
    -- said here so the price line needs no mark (TEST-a2's "~" sat at the
    -- top of the line, "about" made it wrap)
    local Pr = addon.Prices
    if made and made.lo ~= made.hi and Pr and Pr:Enabled() then
        makesText = "|cffffd100Makes " .. made.text .. " (priced as " .. made.mid .. ")|r"
    end
    if recipe.category then
        self.detCat:SetText("|cff888888Category: " .. recipe.category .. "|r"
            .. (makesText and ("    " .. makesText) or ""))
    else
        self.detCat:SetText(makesText or "")
    end

    local vis = ShownSources(recipe)
    if self.detSourceHover then self.detSourceHover.spellID = recipe.spellID end
    if vis and #vis > 0 then
        local lines = {}
        for _, s in ipairs(vis) do
            local m = s.method or "?"
            local disp = s.label or (m:sub(1,1):upper() .. m:sub(2))
            local detail = s.detail
            if detail and m == "quest" then
                detail = detail:gsub("^[Qq]uest:%s*", "")
            end
            local line = disp
            if detail then line = line .. " - " .. detail end
            lines[#lines + 1] = (SOURCE_COLORS[m] or "") .. line .. "|r"
        end
        local label = (#lines > 1) and "Sources: " or "Source: "
        self.detSource:SetText(label .. table.concat(lines, "  |cff888888/|r  "))
    elseif LearnedWithProfession(recipe) then
        self.detSource:SetText("Source: " .. SOURCE_COLORS.automatic .. "Learned with "
            .. (state.profDisplayName or state.profName or "the profession") .. "|r")
    elseif recipe.sources or recipe.source then
        -- Has source data, but all of it is for the opposite faction.
        self.detSource:SetText("|cff888888Source: not available to your faction|r")
    else
        self.detSource:SetText("")
    end

    self._detAvail = nil
    if recipe.isKnown and recipe.numAvail ~= nil then
        local avail = recipe.numAvail
        -- Enchants produce no item, so the game reports 0 available even
        -- when you have the mats. For your own known item-less recipe,
        -- count reagents directly (same fallback the craft bar uses).
        -- Skipped when viewing another character: ReagentCraftCount reads
        -- GetItemCount from YOUR bags, not theirs.
        if avail == 0 and not state._viewCharKey
           and (not recipe.itemID or recipe.itemID == 0) then
            avail = self:ReagentCraftCount(recipe)
        end
        local skipped
        avail, skipped = self:ShownCount(recipe, avail)
        -- the bags number shown, for Show totals (m4ru 12-20)
        self._detAvail = avail
        -- Skip vendor items on: said at the end of the line, only on a
        -- recipe that uses a vendor item (m4ru 11-23)
        local skipNote = skipped and " (vendor items skipped)" or ""
        local cdSuffix = self:CooldownSuffix(recipe)
        -- a cooldown craft off cooldown: "Cooldown ready" under Can make
        local readySuffix = self:CooldownReadySuffix(recipe)
        -- crafts, then the items they make: "Can make: 54 (108)"
        local function items(n)
            if not made then return "" end
            return made.lo == made.hi and (" (" .. n * made.lo .. ")")
                or (" (" .. n * made.lo .. "-" .. n * made.hi .. ")")
        end
        -- with your bank (2.2.0, Lucido), in the Reagents list's azure:
        -- "Can make: 6 (12), 10 (20) with bank"
        local bankAvail = self:BankCraftCount(recipe, avail, skipped)
        local bankPart = bankAvail and ("|cff3fc7ff, " .. bankAvail .. items(bankAvail) .. " with bank|r") or ""
        if avail > 0 then
            -- red on cooldown: the reagents are there, the time is not
            -- (m4ru 11-25)
            local c = cdSuffix ~= "" and "|cffff4444" or "|cff00ff00"
            self:SetCanMake(c .. "Can make: " .. avail .. items(avail) .. "|r" .. bankPart, skipNote,
                cdSuffix .. readySuffix)
        elseif bankAvail then
            -- the bags make none, the bank has the rest: not "missing"
            self:SetCanMake("|cffff4444Can make: 0|r" .. bankPart, skipNote, readySuffix)
        elseif cdSuffix ~= "" then
            -- A recipe on cooldown reports 0 whatever is in the bags, so
            -- naming reagents as the reason would contradict the very next
            -- line ("On cooldown: ready in ...").
            self.detCanMake:SetText("|cffff4444Can make: 0|r" .. cdSuffix)
        elseif skipped then
            self:SetCanMake("|cffff4444Can make: 0 (missing reagents)|r", skipNote, readySuffix)
        else
            self.detCanMake:SetText("|cffff4444Can make: 0 (missing reagents)|r" .. readySuffix)
        end
    end

    self:ShowPriceLine(recipe)
    self:ShowBackLine()

    -- v6: Show embedded item tooltip
    self:ShowEmbeddedTooltip(recipe)
    self:WatchStation(recipe)

    local reagents = recipe.reagents
    if reagents and #reagents > 0 then
        -- Position reagents below the embedded tooltip or below Can make
        -- (and the price line under it)
        local reagentAnchor = self:CanMakeBottom()
        if self.embeddedTip:IsShown() then
            reagentAnchor = self.embeddedTip
        elseif self.itemTooltipHeader:IsShown() then
            reagentAnchor = self.itemTooltipHeader   -- folded (#12)
        end

        self._reagentAnchor = reagentAnchor
        self.reagentDivider:SetPoint("TOPLEFT", reagentAnchor, "BOTTOMLEFT", 0, -8)
        self.reagentDivider:Show()
        self.reagentHeader:SetPoint("TOPLEFT", self.reagentDivider, "BOTTOMLEFT", 0, -4)
        self.reagentHeader:Show()

        local viewChar = state._viewCharKey or addon:PlayerKey()
        local charData = DS:GetCharacter(viewChar)
        local bags = charData and charData.inventory and charData.inventory.bags or {}
        local bank = charData and charData.inventory and charData.inventory.bank or {}

        local numReagents = #reagents
        local useTwoCol = numReagents >= 4
        local colW = self._reagentColW
        local perCol = useTwoCol and math.ceil(numReagents / 2) or numReagents

        for i, reagent in ipairs(reagents) do
            if i > 14 then break end
            local row = self.reagentRows[i]
            row:Show()

            -- Size: full width for single column, half for two columns
            if useTwoCol then
                row:SetWidth(colW)
            else
                row:SetWidth(colW * 2)
            end

            -- Position: two-column grid layout
            row:ClearAllPoints()
            if useTwoCol then
                local col = (i <= perCol) and 0 or 1
                local rowInCol = (i <= perCol) and (i - 1) or (i - perCol - 1)
                if rowInCol == 0 and col == 0 then
                    row:SetPoint("TOPLEFT", self.reagentHeader, "BOTTOMLEFT", 4, -4)
                elseif col == 0 then
                    row:SetPoint("TOPLEFT", self.reagentRows[i-1], "BOTTOMLEFT", 0, -2)
                elseif rowInCol == 0 then
                    row:SetPoint("TOPLEFT", self.reagentHeader, "BOTTOMLEFT", 4 + colW, -4)
                else
                    row:SetPoint("TOPLEFT", self.reagentRows[i-1], "BOTTOMLEFT", 0, -2)
                end
            else
                if i == 1 then
                    row:SetPoint("TOPLEFT", self.reagentHeader, "BOTTOMLEFT", 4, -4)
                else
                    row:SetPoint("TOPLEFT", self.reagentRows[i-1], "BOTTOMLEFT", 0, -2)
                end
            end

            if reagent.icon then
                row.icon:SetTexture(reagent.icon)
                row.icon:Show()
            elseif reagent.itemID then
                local _, _, _, _, _, _, _, _, _, tex = GetItemInfo(reagent.itemID)
                if tex then row.icon:SetTexture(tex); row.icon:Show()
                else row.icon:Hide() end
            else
                row.icon:Hide()
            end

            row.itemID = reagent.itemID
            local need = reagent.count or 1
            row.perCraft = need
            local inBags, inBank = 0, 0
            if reagent.itemID then
                inBags = bags[reagent.itemID] or 0
                inBank = bank[reagent.itemID] or 0
            end
            local total = inBags + inBank

            row.nameText:SetText((reagent.name or "???") .. " x" .. need)

            -- Color by BAG availability -- you craft from bags, not the
            -- bank. Azure means you own enough total but some/all sits in
            -- the bank, so a green reagent list never contradicts a
            -- bags-only "Can make". Compact text (bags/need) keeps it
            -- inside the 2-column reagent layout. Exact split is on hover.
            -- Colorblind markers (2.2.0): azure reads "3/5 bank", since
            -- "3/5" alone is also how yellow (not enough) reads; the name
            -- then stops short of the longer count
            local bankMark = false
            if inBags >= need then
                row.countText:SetText("|cff00ff00" .. inBags .. "|r")
            elseif total >= need then
                bankMark = addon:ColorblindMarkers()
                row.countText:SetText("|cff3fc7ff" .. inBags .. "/" .. need .. (bankMark and " bank" or "") .. "|r")
            elseif total > 0 then
                row.countText:SetText("|cffffff00" .. total .. "/" .. need .. "|r")
            else
                row.countText:SetText("|cffff4444" .. total .. "/" .. need .. "|r")
            end
            if bankMark then
                row.nameText:SetPoint("RIGHT", row.countText, "LEFT", -4, 0)
            else
                row.nameText:SetPoint("RIGHT", row, "RIGHT", -36, 0)
            end
            if row.banner then self:PlaceReagentBanner(row, useTwoCol and colW or colW * 2) end
        end

        -- Record the bottom of the reagent block; the reagent grid owns the
        -- column split, so ShowAltMaterials anchors the full-width Held-by
        -- divider below this with no column math of its own. In two columns the
        -- LEFT column is the taller one (ceil), so its last row is the lowest.
        local bottomIdx = useTwoCol and math.min(perCol, 14) or math.min(numReagents, 14)
        self._reagentBottomRow = self.reagentRows[math.max(1, bottomIdx)]

        self:ShowAltMaterials(recipe)
    end

    -- If the calc window was open before ClearDetailPanel, refresh and reshow
    if self._calcWasOpen then
        self:RefreshCalcPanel()
        self.calcPanel:Show()
        self._calcWasOpen = false
    end

    -- Update scroll child height after a brief delay to let
    -- all elements (especially the embedded tooltip) settle
    C_Timer.After(0.05, function()
        self:UpdateScrollChildHeight()
        -- Restore scroll position if we were preserving it
        if self._savedDetailScroll and self.detScrollFrame then
            local maxScroll = self.detScrollFrame:GetVerticalScrollRange()
            local restore = math.min(self._savedDetailScroll, maxScroll)
            self.detScrollFrame:SetVerticalScroll(restore)
            self._savedDetailScroll = nil
        end
    end)
end

-- Random-property crafted results (e.g. Aquamarine Signet) only show their
-- "<Random enchantment>" line via the trade-skill result path, not from an item
-- ID or link -- so append it for known random items. Idempotent: skips if a
-- random line is already present. Data: ProfBuddy.RandomEnchantItems.
-- The game's own wording (GlobalStrings ITEM_RANDOM_ENCHANT): "<Random
-- enchantment>" on TBC Anniversary, "<Random additional stats>" on WoW:
-- Forever, whose list is Data/Forever/RandomStats.lua.
local RANDOM_LINE = (type(ITEM_RANDOM_ENCHANT) == "string" and ITEM_RANDOM_ENCHANT ~= "")
    and ITEM_RANDOM_ENCHANT or "<Random enchantment>"
function TSF:AppendRandomEnchantLine(tip, itemID)
    if not (itemID and addon.RandomEnchantItems and addon.RandomEnchantItems[itemID]) then return end
    local name = tip:GetName()
    if name then
        for i = 1, tip:NumLines() do
            local fs = _G[name .. "TextLeft" .. i]
            local t = fs and fs:GetText()
            if t and not IsSecret(t)
               and (t == RANDOM_LINE or t:lower():find("random enchant", 1, true)) then
                return
            end
        end
    end
    tip:AddLine(RANDOM_LINE, 0, 1, 0)
end

-- The Can make line with Skip vendor items' note at its end, grey; on a
-- line of its own when the end of the panel would cut it off (a long
-- bank count)
function TSF:SetCanMake(text, note, suffix)
    local line = self.detCanMake
    suffix = suffix or ""
    if not note or note == "" then line:SetText(text .. suffix); return end
    line:SetText(text .. "|cffa0a0a0" .. note .. "|r" .. suffix)
    local parent = line:GetParent()
    local used = line.GetUnboundedStringWidth and line:GetUnboundedStringWidth() or line.GetStringWidth and line:GetStringWidth()
    local l, pl, pw = line:GetLeft(), parent and parent:GetLeft(), parent and parent:GetWidth()
    if used and l and pl and pw and (l - pl) + used > pw - 8 then
        line:SetText(text .. "\n|cffa0a0a0" .. (note:gsub("^ ", "")) .. "|r" .. suffix)
    end
end

-- The lowest line of the Can make block: the price line when it shows
function TSF:CanMakeBottom()
    if self.detTools and self.detTools:IsShown() then return self.detTools end
    if self.detTotals and self.detTotals:IsShown() then return self.detTotals end
    if self.detTotalsCB and self.detTotalsCB:IsShown() then return self.detTotalsCB end
    if self.detPrice and self.detPrice:IsShown() then return self.detPrice end
    return self.detCanMake
end

-- Prices.lua: "Cost: 1g 20s   Auction: 2g 5s   Profit: +85s" under Can make
-- (Settings > Prices > Show prices). retry: the count of looks again for
-- an item the game hadn't loaded (below); nil when the recipe is selected.
function TSF:ShowPriceLine(recipe, retry)
    local line, hover = self.detPrice, self.detPriceHover
    line:SetText("")
    line:Hide()
    hover.result = nil
    hover:Hide()
    self.detTotalsCB:Hide()
    self.detTotals:Hide()
    local P = addon.Prices
    if not (P and P:Enabled()) then return end
    P._unloaded = nil
    local result = P:RecipeCost(recipe, state.profName)
    -- An item the game hadn't loaded yet (Prices.lua IsBoP asked for it):
    -- look again shortly, up to three times each time the recipe is
    -- selected, so a BoP material or product shows as BoP by itself
    local tries = retry or 0
    if P._unloaded and recipe.name and tries < 3 then
        C_Timer.After(0.5, function()
            if self.frame and self.frame:IsShown() and state.selected == recipe.name then
                self:ShowPriceLine(recipe, tries + 1)
                -- the line can wrap differently: refit the scroll area
                self:UpdateScrollChildHeight()
            end
        end)
    end
    if not result then return end
    -- whole pieces wrap ("Profit: +7g 83s 3c" moves down as one), measured
    -- as Trainer.lua's SetIfFits does; a client that can't measure keeps
    -- one line and the game's own wrap
    local function fits(text)
        line:SetText(text)
        local width = tonumber(line:GetWidth())
        local used = tonumber(line.GetUnboundedStringWidth and line:GetUnboundedStringWidth() or line:GetStringWidth())
        return not (width and used) or used <= width
    end
    line:SetText(P:DetailText(result, fits))
    line:Show()
    hover.result = result
    hover:Show()
    self:ShowPriceTotals()
end

-- Show totals (Kluga 2026-12-16): the checkbox shows with the price line;
-- when it is on, the totals line under it is the price line for the Craft
-- box number when that is above 1 and below Can make, otherwise for Can
-- make (m4ru 12-17, 12-20). No line when Can make is 0 or the recipe
-- isn't known. Enchants and another character's window have no Craft box
-- (UpdateCraftBar): Can make. The box's own shown state can still be the
-- last recipe's here, so it is not asked.
function TSF:ShowPriceTotals()
    local cb, line = self.detTotalsCB, self.detTotals
    local r, avail = self.detPriceHover.result, self._detAvail
    line:SetText("")
    line:Hide()
    if not r then
        cb:Hide()
        return
    end
    local on = addon.db.settings.showPriceTotals == true
    cb:SetChecked(on)
    cb:Show()
    if not (on and avail and avail > 0) then return end
    local n = avail
    local recipe = self:GetSelectedRecipe()
    local hasBox = recipe and recipe.itemID and recipe.itemID ~= 0 and not state._viewCharKey
    local q = hasBox and self.qtyBox and tonumber(self.qtyBox:GetText())
    if q and q > 1 and q < avail then n = q end
    local function fits(text)
        line:SetText(text)
        local width = tonumber(line:GetWidth())
        local used = tonumber(line.GetUnboundedStringWidth and line:GetUnboundedStringWidth() or line:GetStringWidth())
        return not (width and used) or used <= width
    end
    line:SetText(addon.Prices:TotalsText(r, n, fits))
    line:Show()
end

function TSF:ShowEmbeddedTooltip(recipe)
    local tip = self.embeddedTip
    tip:Hide()
    self.itemTooltipHeader:Hide()
    self.itemTooltipDivider:Hide()
    if self.itemInfoFold then self.itemInfoFold:Hide() end
    if self.detTools then self.detTools:Hide() end
    -- Settings: Item info off (#12): no box, the tool lines under the price
    local S = addon.db.settings
    if S.showItemInfo == false then
        self:ShowDetailTools(recipe)
        return
    end

    local itemID = recipe.itemID
    -- Decide what we can embed: a scanned link, a real crafted item, or (for
    -- item-less recipes like enchants) the recipe's own spell tooltip via the
    -- locale-stable spellID. If none of those exist, there's nothing to show.
    local hasItem = recipe.itemLink or (itemID and itemID ~= 0)
    if not hasItem and not recipe.spellID then return end

    -- Position below Can make (and the price line under it)
    -- folded (#12): the heading only, and the tool lines above it
    local folded = S.itemInfoFolded and true or false
    if folded then self:ShowDetailTools(recipe) end
    self.itemTooltipDivider:SetPoint("TOPLEFT", self:CanMakeBottom(), "BOTTOMLEFT", 0, -6)
    self.itemTooltipDivider:Show()
    self.itemTooltipHeader:SetPoint("TOPLEFT", self.itemTooltipDivider, "BOTTOMLEFT", 0, -4)
    self.itemTooltipHeader:SetText(folded and "+ Item info" or "- Item info")
    self.itemTooltipHeader:Show()
    if self.itemInfoFold then self.itemInfoFold:Show() end
    if folded then return end

    tip:SetOwner(self.detailFrame, "ANCHOR_NONE")
    tip:ClearAllPoints()
    tip:SetPoint("TOPLEFT", self.itemTooltipHeader, "BOTTOMLEFT", 0, -4)

    -- Real item recipes: unchanged (item tooltips can populate async, so show
    -- unconditionally as before).
    if recipe.itemLink then
        tip:SetHyperlink(recipe.itemLink)
        self:AppendRodLine(tip, recipe)  -- own known enchants land here (itemLink set)
        self:AppendRandomEnchantLine(tip, itemID)
        tip:Show()
        return
    elseif itemID and itemID ~= 0 then
        tip:SetItemByID(itemID)
        -- no link: a friend's recipe or a Missing one; its tools still count
        self:AppendRodLine(tip, recipe)
        self:AppendRandomEnchantLine(tip, itemID)
        tip:Show()
        return
    end

    -- Item-less recipe (enchant): show the REAL spell tooltip via the locale-
    -- stable spellID. Prefer a "spell:" hyperlink (the reliable Classic path);
    -- keep SetSpellByID as a forward-compat first try. NumLines() confirms it
    -- rendered; if not, hide the embed + header/divider (no empty box).
    local shown = false
    if recipe.spellID then
        if tip.SetSpellByID then
            tip:SetSpellByID(recipe.spellID)
            shown = tip:NumLines() > 0
        end
        if not shown and tip.SetHyperlink then
            pcall(tip.SetHyperlink, tip, "spell:" .. recipe.spellID)
            shown = tip:NumLines() > 0
        end
    end
    if not shown then
        tip:Hide()
        self.itemTooltipHeader:Hide()
        self.itemTooltipDivider:Hide()
        if self.itemInfoFold then self.itemInfoFold:Hide() end
        return
    end
    self:AppendRodLine(tip, recipe)
    tip:Show()
end

-- Build a hover tooltip for recipes that produce no item (enchants).
-- The in-game item tooltip would be empty/broken (itemID 0), so show the
-- recipe's own info: name, skill-up thresholds, and reagents.
function TSF:BuildRecipeTooltip(tip, entry)
    tip:ClearLines()
    tip:AddLine(entry.name or "Recipe", 1, 1, 1)

    local sr = entry.skillRange
    if type(sr) == "table" and sr[1] then
        tip:AddDoubleLine("Skill-ups:",
            string.format("|cffff8040%d|r |cffffff00%d|r |cff40c040%d|r |cff909090%d|r",
                sr[1] or 0, sr[2] or 0, sr[3] or 0, sr[4] or 0),
            0.8, 0.8, 0.8)
    end

    if entry.reagents and #entry.reagents > 0 then
        tip:AddLine(" ")
        tip:AddLine("Reagents:", 0.82, 0.82, 0.6)
        for _, r in ipairs(entry.reagents) do
            local nm = r.name or (r.itemID and ("Item " .. r.itemID)) or "?"
            tip:AddLine("  " .. (r.count or 1) .. "x " .. nm, 0.9, 0.9, 0.9)
        end
    end
    self:AppendRodLine(tip, entry)
end

-- Does `charKey` own an enchanting rod good enough for `reqMask`? Rod masks are
-- cumulative (Copper 1 < Silver 3 < ... < Eternium 255), so a rod satisfies the
-- requirement iff rod.mask >= reqMask -- i.e. a higher rod replaces a lower one
-- (TBC 2.5.5 behavior). Checks the character's bags + bank.
function TSF:HasRod(reqMask, charKey)
    local reg = addon.EnchantingRods
    if not reg or not DS then return false end
    local charData = DS:GetCharacter(charKey)
    local bags = charData and charData.inventory and charData.inventory.bags or {}
    local bank = charData and charData.inventory and charData.inventory.bank or {}
    for _, rod in ipairs(reg.list) do
        if rod.mask >= reqMask and ((bags[rod.itemID] or 0) + (bank[rod.itemID] or 0)) > 0 then
            return true
        end
    end
    return false
end

-- Does `charKey` have any of `items` in its bags or bank?
function TSF:HasAnyItem(items, charKey)
    local charData = DS and DS:GetCharacter(charKey)
    local inv = charData and charData.inventory
    local bags = inv and inv.bags or {}
    local bank = inv and inv.bank or {}
    for _, itemID in ipairs(items) do
        if ((bags[itemID] or 0) + (bank[itemID] or 0)) > 0 then return true end
    end
    return false
end

-- Append the recipe's tool lines to `tip`: "Tool: Runed X Rod" for an
-- enchant's rod, then one "Tool: <name>" line per other tool it needs
-- (Blacksmith Hammer, Arclight Spanner, Philosopher's Stone, a specific item
-- such as a Jeweler's Kit; data: ProfBuddy.RecipeTools and ToolCategories,
-- Data/Tools.lua and Data/Forever/Tools.lua). Green if the viewed character
-- has one in its bags or bank, red + "(missing)" if not. Then the crafting
-- station it needs (a Tanning Rack, an Anvil; ProfBuddy.RecipeStations,
-- Sushicats 2.1.1): green at one, red "(not nearby)" when not, from the
-- game's own check on your open profession's known recipes (WoW: Forever);
-- white where the game can't tell (a recipe you don't know, another
-- character's, and on TBC Anniversary, whose check ignores distance).
-- No-op for a recipe that needs neither. The static entry is resolved by
-- spellID (locale-stable) with a name fallback.
function TSF:ToolLines(recipe)
    if not (recipe and RDB) then return nil end
    -- Resolve the static entry: by spellID first (locale-stable), then by name
    -- (profession-agnostic -- own-view live entries may lack a resolvable
    -- spellID and state.profName isn't always the canonical "Enchanting").
    local info = recipe.spellID and RDB:GetRecipeBySpell(recipe.spellID)
    if not (info and info.rod) then
        local byName = RDB:GetRecipeByName(recipe.name)
        if byName then info = byName end
    end
    local charKey = state._viewCharKey or addon:PlayerKey()
    local lines = {}
    local rodName = info and info.rod
    local reg = addon.EnchantingRods
    local rod = rodName and reg and reg.byName and reg.byName[rodName]
    if rod then
        lines[#lines + 1] = { rodName, self:HasRod(rod.mask, charKey) }
    end
    local spellID = (info and info.spellID) or recipe.spellID
    local need = spellID and addon.RecipeTools and addon.RecipeTools[spellID]
    for _, t in ipairs(need or {}) do
        if t > 0 then
            local cat = addon.ToolCategories and addon.ToolCategories[t]
            if cat then lines[#lines + 1] = { cat.name, self:HasAnyItem(cat.items, charKey) } end
        else
            local itemID = -t
            local name = (addon.ToolItemNames and addon.ToolItemNames[itemID]) or GetItemInfo(itemID)
                or ("item:" .. itemID)
            lines[#lines + 1] = { name, self:HasAnyItem({ itemID }, charKey) }
        end
    end
    local station = self:StationFor(spellID)
    if station then
        lines[#lines + 1] = { station, self:StationMet(recipe, station), station = true }
    end
    local out = {}
    for _, l in ipairs(lines) do
        if l.station and l[2] == nil then
            out[#out + 1] = { "Tool: " .. l[1], 1, 1, 1 }
        elseif l[2] then
            out[#out + 1] = { "Tool: " .. l[1], 0.4, 1, 0.4 }
        else
            out[#out + 1] = { "Tool: " .. l[1] .. (l.station and " (not nearby)" or " (missing)"), 1, 0.4, 0.4 }
        end
    end
    return out
end

-- The tool lines in a tooltip, after a blank line
function TSF:AppendRodLine(tip, recipe)
    local out = self:ToolLines(recipe)
    if not out or #out == 0 then return end
    tip:AddLine(" ")
    for _, l in ipairs(out) do tip:AddLine(l[1], l[2], l[3], l[4]) end
end

-- The tool lines under the price line, while the Item info box is folded
-- or off (#12); hidden when the recipe needs no tool
function TSF:ShowDetailTools(recipe)
    local fs = self.detTools
    if not fs then return end
    fs:Hide()
    local out = self:ToolLines(recipe)
    if not out or #out == 0 then return end
    local parts = {}
    for _, l in ipairs(out) do
        parts[#parts + 1] = string.format("|cff%02x%02x%02x%s|r", l[2] * 255, l[3] * 255, l[4] * 255, l[1])
    end
    fs:ClearAllPoints()
    fs:SetPoint("TOPLEFT", self:CanMakeBottom(), "BOTTOMLEFT", 0, -4)
    fs:SetText(table.concat(parts, "\n"))
    fs:Show()
end

-- The selected recipe's station line follows you, as Blizzard's window
-- does: checked once a second while the window shows it, and the panel
-- refreshes when you walk to a station or away from one
function TSF:WatchStation(recipe)
    self._stationWatch = nil
    local info = recipe and recipe.spellID and RDB and RDB:GetRecipeBySpell(recipe.spellID)
    local station = self:StationFor((info and info.spellID) or (recipe and recipe.spellID))
    local met = station and self:StationMet(recipe, station)
    if met == nil then return end
    self._stationWatch = { sel = state.selected, station = station, met = met }
    if self._stationTicker then return end
    local ticker, elapsed = CreateFrame("Frame"), 0
    ticker:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + (dt or 0)
        if elapsed < 1 then return end
        elapsed = 0
        local w = self._stationWatch
        if not (w and self.frame and self.frame:IsShown() and state.selected == w.sel) then return end
        local now = self:StationMet(self:GetSelectedRecipe(), w.station)
        if now ~= nil and now ~= w.met then self:RefreshDetailPanel(true) end
    end)
    self._stationTicker = ticker
end

-- The crafting station a recipe needs, by spellID, or nil
function TSF:StationFor(spellID)
    local id = spellID and addon.RecipeStations and addon.RecipeStations[spellID]
    return id and addon.Stations and addon.Stations[id] or nil
end

-- Whether you stand at `station` for `recipe`: the game's own check
-- (Source:Requirements) on a known recipe of your open profession, nil
-- where the game can't tell (a recipe you don't know, another character's
-- or a read-only list, a station name the game spells differently)
function TSF:StationMet(recipe, station)
    if state._isStaticView or state._viewCharKey or state._isLinkedView then return nil end
    local index = recipe and (recipe.gameIndex or recipe.index)
    local S = addon.Source
    if not (index and S.Requirements and S:IsSessionOpen(state.isCraftWindow)) then return nil end
    for _, r in ipairs(S:Requirements(index, state.isCraftWindow) or {}) do
        if r.name == station then return r.met end
    end
    return nil
end

function TSF:ShowAltMaterials(recipe)
    -- Who holds this recipe's reagents, laid out like the Held by tooltip:
    -- you first, marked (you), then alts, then friends under "Friends:",
    -- most held first, with the other faction last in each group. A count
    -- reads like the tooltip's ("68 (Bags 5, Bank 63)"). The character being
    -- viewed is left out, as the reagent rows show its counts. Alts and
    -- friends follow their own Show in detail boxes; with neither on the
    -- section stays hidden.
    if not recipe.reagents or not DS then return end
    local showRemote = addon.db.settings.showRemoteInDetail
    local showAlts = addon.db.settings.showAltInDetail
    if not (showAlts or showRemote) then return end

    local viewedKey = state._viewCharKey or addon:PlayerKey()
    local playerKey = addon:PlayerKey()
    local viewedChar = DS:GetCharacter(viewedKey)
    local viewedFaction = viewedChar and viewedChar.faction

    local you, alts, friends = {}, {}, {}
    for charKey, charData in pairs(DS:GetAllCharacters() or {}) do
        local isYou = addon:SameKey(charKey, playerKey)
        local typeOK = isYou
            or (charData.isRemote and showRemote)
            or (not charData.isRemote and showAlts)
        if not addon:SameKey(charKey, viewedKey) and typeOK
           and (isYou or addon:ShowsFaction(charData, charKey)) then
            local inv = charData.inventory
            local bags = inv and inv.bags or {}
            local bank = inv and inv.bank or {}
            local parts, total = {}, 0
            for _, reagent in ipairs(recipe.reagents) do
                local id = reagent.itemID
                if id and (bags[id] or 0) + (bank[id] or 0) > 0 then
                    parts[#parts + 1] = (reagent.name or "?") .. " " .. self:HeldCount(bags[id] or 0, bank[id] or 0)
                    total = total + (bags[id] or 0) + (bank[id] or 0)
                end
            end
            if #parts > 0 then
                local opposing = viewedFaction and charData.faction and charData.faction ~= viewedFaction
                local tag = ""
                if opposing then
                    tag = (charData.faction == "Alliance") and "|cff4080ff[A]|r " or "|cffff4040[H]|r "
                end
                local entry = {
                    key = charKey, total = total, opposing = opposing and true or false,
                    text = tag .. addon:ClassColor(charData.class or "WARRIOR") .. addon:ShortName(charKey) .. "|r"
                        .. (isYou and " |cff00ff00(you)|r" or "") .. "  " .. table.concat(parts, ", "),
                }
                if isYou then
                    you[1] = entry
                elseif charData.isRemote then
                    friends[#friends + 1] = entry
                else
                    alts[#alts + 1] = entry
                end
            end
        end
    end
    if #you + #alts + #friends == 0 then return end

    local function order(a, b)
        if a.opposing ~= b.opposing then return not a.opposing end
        if a.total ~= b.total then return a.total > b.total end
        return a.key < b.key
    end
    table.sort(alts, order)
    table.sort(friends, order)

    -- The lines in order; a heading has no entry. When they outrun the
    -- panel's lines, the last one says how many characters are left.
    local rows = {}
    for _, e in ipairs(you) do rows[#rows + 1] = { text = e.text, entry = true } end
    for _, e in ipairs(alts) do rows[#rows + 1] = { text = e.text, entry = true } end
    if #friends > 0 then
        rows[#rows + 1] = { text = "|cff80c0ffFriends:|r" }
        for _, e in ipairs(friends) do rows[#rows + 1] = { text = e.text, entry = true } end
    end
    local max = #self.altLines
    if #rows > max then
        local left = 0
        for i = max, #rows do if rows[i].entry then left = left + 1 end end
        for i = #rows, max, -1 do rows[i] = nil end
        rows[max] = { text = "|cff666666... and " .. left .. " more|r", entry = true }
    end

    -- Anchor the divider/header below the last visible reagent row
    -- The reagent grid records its own bottom row (it owns the column split),
    -- so the full-width divider just sits below it. No reagent-column math here.
    local lastReagent = self._reagentBottomRow or self.reagentRows[1]

    self.altDivider:ClearAllPoints()
    self.altDivider:SetPoint("TOPLEFT", lastReagent, "BOTTOMLEFT", -4, -8)
    self.altDivider:Show()
    self.altHeader:SetPoint("TOPLEFT", self.altDivider, "BOTTOMLEFT", 0, -4)
    self.altHeader:Show()

    -- Each line anchored to the header at its row; characters indented
    -- under the headings, as in the tooltip
    local LH = 14
    for i, row in ipairs(rows) do
        local line = self.altLines[i]
        line:ClearAllPoints()
        line:SetPoint("TOPLEFT", self.altHeader, "BOTTOMLEFT", 4 + (row.entry and 10 or 0), -4 - (i - 1) * LH)
        line:SetText(row.text)
        line:Show()
    end
end

----------------------------------------------------------------------
-- Material Calculator window (standalone draggable frame)
----------------------------------------------------------------------
local CALC_W = 280
local CALC_H = FRAME_H
-- Prices.lua: the Price and Cost columns widen the window by this much
local CALC_PRICE_W = 124

function TSF:BuildCalcPanel()
    local calc = CreateFrame("Frame", "ProfBuddyCalcWindow", UIParent, "BasicFrameTemplateWithInset")
    calc:SetSize(CALC_W, CALC_H)
    -- Fastened to the right edge of the profession window. Not
    -- independently movable, so it can't be dragged loose; re-anchored
    -- on every show as insurance against a stale point.
    calc:SetPoint("TOPLEFT", self.frame, "TOPRIGHT", 4, 0)
    calc:EnableMouse(true)
    calc:SetClampedToScreen(true)
    calc:Hide()
    calc:SetScript("OnShow", function(s)
        s:ClearAllPoints()
        s:SetPoint("TOPLEFT", self.frame, "TOPRIGHT", 4, 0)
        -- no room on the right at this size: the window moves left
        if addon.UI and addon.UI.MakeRoomBeside then addon.UI:MakeRoomBeside(self.frame, s) end
        if addon.UI and addon.UI.UpdateSideClamp then addon.UI:UpdateSideClamp(self.frame, { s }) end
    end)
    calc:SetScript("OnHide", function(s)
        self:UpdateCalcBtnState()
        if addon.UI and addon.UI.UpdateSideClamp then addon.UI:UpdateSideClamp(self.frame, { s }, s) end
    end)
    -- after its OnShow script, which would drop the raise hooked on it
    addon.UI:LayerWindow(calc, self.frame)

    calc.TitleText:SetText("Material Calculator")

    -- Header (recipe name + qty)
    local header = calc:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    header:SetPoint("TOPLEFT", calc.InsetBorderTop or calc, "TOPLEFT", 10, -30)
    header:SetPoint("RIGHT", calc, "RIGHT", -10, 0)
    header:SetJustifyH("LEFT")
    header:SetTextColor(1, 0.82, 0)
    self.calcHeader = header

    -- Divider below header
    local divider = calc:CreateTexture(nil, "ARTWORK")
    divider:SetSize(CALC_W - 30, 1)
    divider:SetPoint("TOPLEFT", header, "BOTTOMLEFT", 0, -4)
    Theme:Fill(divider, "divider")
    -- Everything as wide as the window, for LayoutCalcColumns
    self._calcWide = { divider }

    -- Summary line
    local summary = calc:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    summary:SetPoint("TOPLEFT", divider, "BOTTOMLEFT", 0, -6)
    summary:SetWidth(CALC_W - 30)
    summary:SetJustifyH("LEFT")
    self.calcSummary = summary
    table.insert(self._calcWide, summary)

    -- Column headers
    local colHeaders = CreateFrame("Frame", nil, calc)
    colHeaders:SetSize(CALC_W - 30, 14)
    colHeaders:SetPoint("TOPLEFT", summary, "BOTTOMLEFT", 0, -8)

    local colName = colHeaders:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    colName:SetPoint("LEFT", 20, 0)
    colName:SetText("|cff888888Material|r")
    colName:SetJustifyH("LEFT")

    local colNeed = colHeaders:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    colNeed:SetPoint("RIGHT", colHeaders, "RIGHT", -64, 0)
    colNeed:SetText("|cff888888Need|r")
    colNeed:SetJustifyH("RIGHT")

    local colHave = colHeaders:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    colHave:SetPoint("RIGHT", colHeaders, "RIGHT", -30, 0)
    colHave:SetText("|cff888888Have|r")
    colHave:SetJustifyH("RIGHT")

    local colShort = colHeaders:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    colShort:SetPoint("RIGHT", colHeaders, "RIGHT", -2, 0)
    colShort:SetText("|cff888888Left|r")
    colShort:SetJustifyH("RIGHT")

    -- Prices.lua: one item's price, and the price of all you need
    local colPrice = colHeaders:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    colPrice:SetPoint("RIGHT", colHeaders, "RIGHT", -66, 0)
    colPrice:SetText("|cff888888Price|r")
    colPrice:SetJustifyH("RIGHT")
    local colCost = colHeaders:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    colCost:SetPoint("RIGHT", colHeaders, "RIGHT", -2, 0)
    colCost:SetText("|cff888888Cost|r")
    colCost:SetJustifyH("RIGHT")
    self.calcCols = { frame = colHeaders, need = colNeed, have = colHave, short = colShort,
                      price = colPrice, cost = colCost }

    -- Column header divider
    local colDiv = calc:CreateTexture(nil, "ARTWORK")
    colDiv:SetSize(CALC_W - 30, 1)
    colDiv:SetPoint("TOPLEFT", colHeaders, "BOTTOMLEFT", 0, -2)
    Theme:Fill(colDiv, "calcColumnDivider")
    table.insert(self._calcWide, colHeaders)
    table.insert(self._calcWide, colDiv)

    -- Scroll frame for material rows
    local scrollParent = CreateFrame("Frame", nil, calc)
    scrollParent:SetPoint("TOPLEFT", colDiv, "BOTTOMLEFT", 0, -2)
    scrollParent:SetPoint("BOTTOMRIGHT", calc, "BOTTOMRIGHT", -12, 8)
    scrollParent:SetClipsChildren(true)

    -- Material rows
    local CALC_ROW_H = 20
    local MAX_CALC_ROWS = 23
    self.calcRows = {}
    self.calcScrollOffset = 0
    local rowW = CALC_W - 36

    for i = 1, MAX_CALC_ROWS do
        local row = CreateFrame("Frame", nil, scrollParent)
        row:SetSize(rowW, CALC_ROW_H)
        row:SetPoint("TOPLEFT", 0, -((i - 1) * CALC_ROW_H))

        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(16, 16)
        icon:SetPoint("LEFT", 2, 0)
        row.icon = icon

        local nameText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        nameText:SetPoint("LEFT", icon, "RIGHT", 4, 0)
        nameText:SetPoint("RIGHT", row, "RIGHT", -100, 0)
        nameText:SetJustifyH("LEFT")
        row.nameText = nameText

        local needText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        needText:SetPoint("RIGHT", row, "RIGHT", -64, 0)
        needText:SetJustifyH("RIGHT")
        needText:SetWidth(32)
        row.needText = needText

        local haveText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        haveText:SetPoint("RIGHT", row, "RIGHT", -30, 0)
        haveText:SetJustifyH("RIGHT")
        haveText:SetWidth(30)
        row.haveText = haveText

        local shortText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        shortText:SetPoint("RIGHT", row, "RIGHT", -2, 0)
        shortText:SetJustifyH("RIGHT")
        shortText:SetWidth(26)
        row.shortText = shortText

        local priceText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        priceText:SetPoint("RIGHT", row, "RIGHT", -66, 0)
        priceText:SetJustifyH("RIGHT")
        priceText:SetWidth(58)
        row.priceText = priceText
        local costText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        costText:SetPoint("RIGHT", row, "RIGHT", -2, 0)
        costText:SetJustifyH("RIGHT")
        costText:SetWidth(62)
        row.costText = costText

        -- Section divider line (shown only for section headers)
        local divLine = row:CreateTexture(nil, "ARTWORK")
        divLine:SetSize(CALC_W - 36, 1)
        divLine:SetPoint("BOTTOMLEFT", row, "BOTTOMLEFT", 2, 0)
        Theme:Fill(divLine, "calcRowDivider")
        divLine:Hide()
        row.sectionDivider = divLine

        local cHover = row:CreateTexture(nil, "ARTWORK", nil, -8)   -- under the icon
        cHover:SetAllPoints()
        Theme:Fill(cHover, "menuHover")
        cHover:Hide()
        row.hover = cHover

        row:EnableMouse(true)
        row:SetScript("OnEnter", function(r)
            if r.itemID then
                GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
                GameTooltip:SetItemByID(r.itemID)
                if r.price and addon.Prices then
                    GameTooltip:AddDoubleLine("ProfessionBuddy price", addon.Prices:MaterialText(r.price),
                        1, 0.82, 0, 1, 1, 1)
                end
                -- the calculator's own count for the quantity (#13)
                if r.calcNeed and self:AddMaterialHint(GameTooltip, r.itemID, r.calcNeed) then r.hover:Show() end
                GameTooltip:Show()
            end
        end)
        row:SetScript("OnLeave", function(r) r.hover:Hide(); GameTooltip:Hide() end)
        -- Shift-click a material -> chat link / AH search / socket (same as the
        -- detail-panel reagent rows); a plain click goes to its recipe (#13)
        row:SetScript("OnMouseUp", function(r)
            if not r.itemID then return end
            if IsModifierKeyDown() then
                local link = select(2, GetItemInfo(r.itemID))
                if link then HandleModifiedItemClick(link) end
                return
            end
            if r.calcNeed and self:JumpToMaterial(r.itemID, r.calcNeed) then
                r.hover:Hide()
                GameTooltip:Hide()
            end
        end)

        row:Hide()
        self.calcRows[i] = row
    end

    -- Scroll with mouse wheel
    scrollParent:EnableMouseWheel(true)
    scrollParent:SetScript("OnMouseWheel", function(_, delta)
        self.calcScrollOffset = math.max(0, self.calcScrollOffset - delta * 3)
        self:UpdateCalcRows()
    end)

    self.calcPanel = calc
    self.calcData = {}
    self._calcExtra = nil   -- the first LayoutCalcColumns sets the columns either way
end

-- Prices.lua: the Price and Cost columns, shown with Settings > Prices >
-- Show prices. They widen the window; Need, Have and Left move left.
function TSF:LayoutCalcColumns(prices)
    local calc = self.calcPanel
    local extra = prices and CALC_PRICE_W or 0
    if self._calcExtra == extra then return end
    self._calcExtra = extra
    local w = CALC_W + extra
    calc:SetWidth(w)
    for _, region in ipairs(self._calcWide) do region:SetWidth(w - 30) end
    local h = self.calcCols
    h.need:SetPoint("RIGHT", h.frame, "RIGHT", -64 - extra, 0)
    h.have:SetPoint("RIGHT", h.frame, "RIGHT", -30 - extra, 0)
    h.short:SetPoint("RIGHT", h.frame, "RIGHT", -2 - extra, 0)
    h.price:SetShown(prices)
    h.cost:SetShown(prices)
    for _, row in ipairs(self.calcRows) do
        row:SetWidth(w - 36)
        row.sectionDivider:SetWidth(w - 36)
        row.nameText:SetPoint("RIGHT", row, "RIGHT", -100 - extra, 0)
        row.needText:SetPoint("RIGHT", row, "RIGHT", -64 - extra, 0)
        row.haveText:SetPoint("RIGHT", row, "RIGHT", -30 - extra, 0)
        row.shortText:SetPoint("RIGHT", row, "RIGHT", -2 - extra, 0)
        row.priceText:SetShown(prices)
        row.costText:SetShown(prices)
    end
    -- the window changed width while open: keep it beside the profession window
    if calc:IsShown() and addon.UI then
        if addon.UI.MakeRoomBeside then addon.UI:MakeRoomBeside(self.frame, calc) end
        if addon.UI.UpdateSideClamp then addon.UI:UpdateSideClamp(self.frame, { calc }) end
    end
end

-- Populate (or refresh) the calc window for the currently selected recipe.
-- Does NOT toggle visibility -- call this when the window is already open
-- and the recipe changes.
function TSF:RefreshCalcPanel()
    if not self.calcPanel then return end

    local recipe = self:GetSelectedRecipe()
    if not recipe then
        -- Nothing selected -- clear and hide
        self.calcPanel:Hide()
        return
    end

    local MC = addon.MaterialCalc
    if not MC then return end

    local qty = tonumber(self.qtyBox:GetText()) or 1
    if qty < 1 then qty = 1 end

    local shoppingList, tree = MC:GetShoppingList(recipe.name, state.profName, qty)

    -- Build display data: tree view + shopping list
    local displayData = {}

    -- Section: Reagent Tree
    if #tree > 0 then
        table.insert(displayData, {
            isSection = true,
            text = "Reagent breakdown",
        })

        local globalItems = DS:GetCalcItemCounts()
        for _, entry in ipairs(tree) do
            local have = entry.itemID and (globalItems[entry.itemID] or 0) or 0
            local shortfall = math.max(0, entry.need - have)
            table.insert(displayData, {
                itemID = entry.itemID,
                name = entry.name,
                need = entry.need,
                have = have,
                shortfall = shortfall,
                depth = entry.depth,
                isCraftable = entry.isCraftable,
            })
        end
    end

    -- Section: Shopping List (raw materials only)
    if #shoppingList > 0 then
        -- Spacer row before shopping list for visual separation
        if #tree > 0 then
            table.insert(displayData, { isSpacer = true })
        end
        table.insert(displayData, {
            isSection = true,
            text = "Shopping list (raw materials)",
        })

        for _, item in ipairs(shoppingList) do
            table.insert(displayData, {
                itemID = item.itemID,
                name = item.name,
                need = item.need,
                have = item.have,
                shortfall = item.shortfall,
                depth = 0,
                isCraftable = false,
                isShoppingItem = true,
            })
        end
    end

    -- Prices.lua: each material's price, and what the shopping list costs
    local P = addon.Prices
    local prices = P and P:Enabled() or false
    self:LayoutCalcColumns(prices)
    local toBuy, allCost, buyMissing, allMissing, allBoP = 0, 0, 0, 0, 0
    if prices then
        for _, entry in ipairs(displayData) do
            if entry.itemID then
                local mp = P:MaterialPrice(entry.itemID, {}, 0)
                entry.price = mp
                if entry.isShoppingItem then
                    if mp.unit then
                        toBuy = toBuy + mp.unit * entry.shortfall
                        allCost = allCost + mp.unit * entry.need
                    end
                    if not mp.unit or mp.partial then
                        allMissing = allMissing + 1
                        if mp.bop and not mp.unit then allBoP = allBoP + 1 end
                        if entry.shortfall > 0 then buyMissing = buyMissing + 1 end
                    end
                end
            end
        end
    end

    self.calcData = displayData
    self.calcScrollOffset = 0

    -- Header
    self.calcHeader:SetText("Materials: " .. recipe.name .. " x" .. qty)

    -- Summary
    local totalShort = 0
    local totalRaw = 0
    for _, item in ipairs(shoppingList) do
        totalRaw = totalRaw + 1
        if item.shortfall > 0 then
            totalShort = totalShort + 1
        end
    end
    if totalShort == 0 then
        local scope = (addon.db.settings.includeAltsInCalc or addon.db.settings.includeRemoteInCalc)
            and "across your characters" or "on this character"
        self.calcSummary:SetText("|cff00ff00All materials available " .. scope .. "!|r")
    else
        self.calcSummary:SetText("|cffff4444Missing " .. totalShort .. " of " .. totalRaw .. " raw materials.|r")
    end
    if prices and totalRaw > 0 then
        local buy = (buyMissing > 0 and toBuy == 0) and "?" or (P:Money(toBuy) .. (buyMissing > 0 and "+" or ""))
        local all = (allMissing > 0 and allCost == 0) and "?" or (P:Money(allCost) .. (allMissing > 0 and "+" or ""))
        local text = "To buy: " .. buy .. "   All materials: " .. all
        if allMissing > 0 then text = text .. "\n|cff888888(" .. P:MissingText(allMissing, allBoP) .. ")|r" end
        self.calcSummary:SetText(self.calcSummary:GetText() .. "\n" .. text)
    end

    self:UpdateCalcRows()
end

-- Toggle the calc window open/closed. If opening, populate for current recipe.
-- If already open and called from the button, close it.
function TSF:ToggleCalcPanel()
    if not self.calcPanel then
        self:BuildCalcPanel()
    end

    if self.calcPanel:IsShown() then
        self.calcPanel:Hide()
        self:UpdateCalcBtnState()
        return
    end

    self:RefreshCalcPanel()
    self.calcPanel:Show()
    self:UpdateCalcBtnState()
end

function TSF:UpdateCalcRows()
    local data = self.calcData
    local offset = self.calcScrollOffset
    local MAX_CALC_ROWS = #self.calcRows

    -- Clamp offset
    local maxOffset = math.max(0, #data - MAX_CALC_ROWS)
    if offset > maxOffset then
        offset = maxOffset
        self.calcScrollOffset = offset
    end

    for i = 1, MAX_CALC_ROWS do
        local row = self.calcRows[i]
        local idx = i + offset
        local entry = data[idx]

        if entry then
            row:Show()

            if entry.isSpacer then
                -- Empty spacer row for visual separation
                row.icon:Hide()
                row.nameText:SetText("")
                row.needText:SetText("")
                row.haveText:SetText("")
                row.shortText:SetText("")
                row.priceText:SetText("")
                row.costText:SetText("")
                row.itemID = nil
                row.price = nil
                row.sectionDivider:Hide()
            elseif entry.isSection then
                -- Section header with divider
                row.icon:Hide()
                row.nameText:SetText("|cffffd100" .. entry.text .. "|r")
                row.nameText:SetPoint("LEFT", 2, 0)
                row.needText:SetText("")
                row.haveText:SetText("")
                row.shortText:SetText("")
                row.priceText:SetText("")
                row.costText:SetText("")
                row.itemID = nil
                row.price = nil
                row.sectionDivider:Show()
            else
                -- Material row
                row.sectionDivider:Hide()
                local indentPx = entry.depth * 12
                row.icon:SetPoint("LEFT", 2 + indentPx, 0)

                if entry.itemID then
                    local _, _, _, _, _, _, _, _, _, tex = GetItemInfo(entry.itemID)
                    if tex then
                        row.icon:SetTexture(tex)
                        row.icon:Show()
                    else
                        row.icon:Hide()
                    end
                    row.itemID = entry.itemID
                    row.calcNeed = entry.need
                else
                    row.icon:Hide()
                    row.itemID = nil
                    row.calcNeed = nil
                end

                local namePrefix = ""
                if entry.isCraftable then
                    namePrefix = "|cff44aaff*|r "
                end
                row.nameText:SetText(namePrefix .. (entry.name or "???"))
                row.nameText:SetPoint("LEFT", row.icon, "RIGHT", 4, 0)

                row.needText:SetText(tostring(entry.need))

                -- Color code have/shortfall
                if entry.have >= entry.need then
                    row.haveText:SetText("|cff00ff00" .. entry.have .. "|r")
                    row.shortText:SetText("")
                elseif entry.have > 0 then
                    row.haveText:SetText("|cffffff00" .. entry.have .. "|r")
                    row.shortText:SetText("|cffff4444" .. entry.shortfall .. "|r")
                else
                    row.haveText:SetText("|cff888888" .. entry.have .. "|r")
                    row.shortText:SetText("|cffff4444" .. entry.shortfall .. "|r")
                end

                -- Prices.lua: one item's price and the price of all you need,
                -- gray when old; "+" when a crafted material's own materials
                -- are not all priced
                local mp = entry.price
                row.price = mp
                if mp and mp.unit then
                    local P = addon.Prices
                    local grey = mp.used == "buy" and mp.stale
                    local plus = mp.partial and "+" or ""
                    local function Fmt(v) return grey and ("|cff808080" .. v .. "|r") or v end
                    row.priceText:SetText(Fmt(P:Money(mp.unit, true) .. plus))
                    row.costText:SetText(Fmt(P:Money(mp.unit * entry.need, true) .. plus))
                elseif mp and mp.bop then
                    -- binds when picked up: no price to buy it at (TEST-b2)
                    row.priceText:SetText("|cff808080BoP|r")
                    row.costText:SetText("|cff808080BoP|r")
                elseif mp then
                    row.priceText:SetText("|cffff4444?|r")
                    row.costText:SetText("|cffff4444?|r")
                else
                    row.priceText:SetText("")
                    row.costText:SetText("")
                end
            end
        else
            row:Hide()
        end
    end
end

----------------------------------------------------------------------
-- Craft bar (bottom of detail panel)
----------------------------------------------------------------------
function TSF:BuildCraftBar(parent)
    local craftBar = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    craftBar:SetHeight(CRAFT_BAR_H)
    craftBar:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", LIST_W + 18, 30)
    craftBar:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -10, 30)
    Theme:SetBackdrop(craftBar, "barPane")
    Theme:BackdropColor(craftBar, "craftBarPane")
    Theme:BorderColor(craftBar, "craftBarPane")

    -- Layout: craft bar is DETAIL_W wide (~390px after borders)
    -- Row 1: [Craft]     [qty box] [Craft 1]  [Craft 5]
    -- Row 2: [Craft All] [empty]   [Craft 10] [Craft 20]
    local BTN_H  = 22
    local BTN_W  = 88
    local GAP    = 4
    local PAD    = 8
    local ROW1_Y = -6
    local ROW2_Y = ROW1_Y - BTN_H - 2

    local x1 = PAD
    local x2 = x1 + BTN_W + GAP
    local x3 = x2 + BTN_W + GAP
    local x4 = x3 + BTN_W + GAP

    -- ---- ROW 1: [Craft] [qty box] [Craft 1] [Craft 5] ----

    local craftBtn = CreateFrame("Button", nil, craftBar, "UIPanelButtonTemplate")
    craftBtn:SetSize(BTN_W, BTN_H)
    craftBtn:SetPoint("TOPLEFT", craftBar, "TOPLEFT", x1, ROW1_Y)
    craftBtn:SetText("Craft")
    craftBtn:SetNormalFontObject(GameFontNormalSmall)
    craftBtn:SetScript("OnClick", function()
        self:DoCraft()
    end)
    self.craftBtn = craftBtn

    local qtyBox = CreateFrame("EditBox", nil, craftBar, "BackdropTemplate")
    local qtyX, qtyW
    qtyX, qtyW, self.qtyMinus, self.qtyPlus = AddQtyStepButtons(craftBar, qtyBox, x2, ROW1_Y, BTN_W, BTN_H)
    qtyBox:SetSize(qtyW, BTN_H)
    qtyBox:SetPoint("TOPLEFT", craftBar, "TOPLEFT", qtyX, ROW1_Y)
    Theme:SetBackdrop(qtyBox, "input")
    Theme:BackdropColor(qtyBox, "input")
    Theme:BorderColor(qtyBox, "input")
    qtyBox:SetTextInsets(6, 6, 2, 2)
    qtyBox:SetFontObject(GameFontNormalSmall)
    qtyBox:SetAutoFocus(false)
    qtyBox:SetMaxLetters(4)
    qtyBox:SetNumeric(true)
    qtyBox:SetText("1")
    qtyBox:SetScript("OnEscapePressed", function(eb) eb:ClearFocus() end)
    qtyBox:SetScript("OnEnterPressed", function(eb)
        eb:ClearFocus()
        self:DoCraft()
    end)
    qtyBox:SetScript("OnTextChanged", function()
        if self.calcPanel and self.calcPanel:IsShown() then
            self:RefreshCalcPanel()
        end
        self:UpdateCraftEstimate()
        -- the totals line follows the Craft box (m4ru 12-20)
        if self.detTotals and self.detTotals:IsShown() then
            self:ShowPriceTotals()
            self:UpdateScrollChildHeight()
        end
    end)
    qtyBox:SetScript("OnEditFocusGained", function(eb)
        eb:HighlightText()
    end)
    qtyBox:SetScript("OnEditFocusLost", function(eb)
        eb:HighlightText(0, 0)
    end)
    self.qtyBox = qtyBox

    local function MakeCraftBtn(label, qty, xPos, yPos)
        local b = CreateFrame("Button", nil, craftBar, "UIPanelButtonTemplate")
        b:SetSize(BTN_W, BTN_H)
        b:SetPoint("TOPLEFT", craftBar, "TOPLEFT", xPos, yPos)
        b:SetText(label)
        b:SetNormalFontObject(GameFontNormalSmall)
        b:SetScript("OnClick", function()
            self:DoCraftImmediate(qty)
        end)
        return b
    end

    local craft1  = MakeCraftBtn("Craft 1",  1,  x3, ROW1_Y)
    local craft5  = MakeCraftBtn("Craft 5",  5,  x4, ROW1_Y)

    -- ---- ROW 2: [Craft All] [empty] [Craft 10] [Craft 20] ----

    local craftAll = MakeCraftBtn("Craft all", "all", x1, ROW2_Y)
    local craft10  = MakeCraftBtn("Craft 10",  10,    x3, ROW2_Y)
    local craft20  = MakeCraftBtn("Craft 20",  20,    x4, ROW2_Y)

    -- Store button references for enable/disable in UpdateCraftBar
    self.craftBtns = { craftBtn, craft1, craft5, craft10, craft20, craftAll }

    -- Enchant target (2.2.4, rokartm's CurseForge request; WoW: Forever):
    -- a slot where Craft 1 to Craft 20 sit, which those hide for an enchant.
    -- Pick an item once and each Craft enchants it, as the game's own
    -- enchant slot does (TSF:UpdateEnchantSlot, TSF:StartCraft).
    if addon.Source.ENCHANT_TARGET then
        local SLOT = 2 * BTN_H + 2
        local slot = CreateFrame("Button", nil, craftBar, "BackdropTemplate")
        slot:SetSize(SLOT, SLOT)
        slot:SetPoint("TOPRIGHT", craftBar, "TOPLEFT", x4 + BTN_W, ROW1_Y)
        Theme:SetBackdrop(slot, "input")
        Theme:BackdropColor(slot, "input")
        Theme:BorderColor(slot, "input")
        slot:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        local icon = slot:CreateTexture(nil, "ARTWORK")
        icon:SetPoint("TOPLEFT", 3, -3)
        icon:SetPoint("BOTTOMRIGHT", -3, 3)
        slot.icon = icon
        local hl = slot:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints(icon)
        Theme:Fill(hl, "menuHover")
        slot:SetScript("OnClick", function(btn, mouse)
            if mouse == "RightButton" then
                self:SetEnchantTarget(nil)
            else
                self:ShowEnchantTargetMenu(btn)
            end
        end)
        slot:SetScript("OnEnter", function(btn)
            GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
            local t = self.enchantTarget
            if t and t.link then
                GameTooltip:SetHyperlink(t.link)
                GameTooltip:AddLine(" ")
            else
                GameTooltip:AddLine("Enchant target")
            end
            GameTooltip:AddLine("Left-click: pick the item Craft enchants", 1, 1, 1)
            GameTooltip:AddLine("Right-click: clear it", 1, 1, 1)
            GameTooltip:Show()
        end)
        slot:SetScript("OnLeave", function() GameTooltip:Hide() end)
        slot:Hide()
        self.enchantSlot = slot

        local label = craftBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        label:SetPoint("LEFT", craftBar, "TOPLEFT", x2, ROW1_Y - SLOT / 2)
        label:SetPoint("RIGHT", slot, "LEFT", -6, 0)
        label:SetJustifyH("RIGHT")
        label:SetWordWrap(true)
        label:Hide()
        self.enchantLabel = label

        -- Leveling mode (2.2.6, m4ru and NotDave): under Craft, where Craft
        -- all sits for other recipes. Off, every replace prompt is the
        -- player's; on, PB answers the same enchant over itself
        -- (TSF:OnReplaceEnchantPrompt). Kept between sessions.
        local lvl = CreateFrame("CheckButton", nil, craftBar, "UICheckButtonTemplate")
        lvl:SetSize(22, 22)
        lvl:SetPoint("TOPLEFT", craftBar, "TOPLEFT", x1 - 2, ROW2_Y)
        local lvlText = lvl:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        lvlText:SetPoint("LEFT", lvl, "RIGHT", 0, 0)
        lvlText:SetText("Leveling mode")
        lvlText:SetTextColor(0.9, 0.9, 0.9)
        lvl.text = lvlText
        lvl:SetScript("OnClick", function(cb)
            addon.db.settings.enchantLevelingMode = cb:GetChecked() and true or false
        end)
        lvl:SetScript("OnEnter", function(cb)
            GameTooltip:SetOwner(cb, "ANCHOR_RIGHT")
            GameTooltip:SetText("Leveling mode")
            GameTooltip:AddLine("After you answer Yes once to the game's replace prompt for this item, "
                .. "ProfessionBuddy answers it for you when the same enchant goes over itself, "
                .. "as when you level on one item. A different enchant always asks you.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        lvl:SetScript("OnLeave", function() GameTooltip:Hide() end)
        lvl:Hide()
        self.levelingCB = lvl
    end

    -- "Recipe unknown" label shown below qty box for unlearned recipes
    local notLearned = craftBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    notLearned:SetPoint("TOP", qtyBox, "BOTTOM", 0, 0)
    notLearned:SetPoint("BOTTOM", craftBar, "BOTTOM", 0, 2)
    notLearned:SetText("|cffff2020Recipe unknown|r")
    notLearned:Hide()
    self.craftNotLearned = notLearned

    -- the batch's time under the quantity box, in row 2's empty slot
    -- (TSF:UpdateCraftEstimate)
    local estimate = craftBar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    estimate:SetPoint("CENTER", craftBar, "TOPLEFT", x2 + BTN_W / 2, ROW2_Y - BTN_H / 2)
    estimate:Hide()
    self.craftEstimate = estimate

    self.craftBar = craftBar
    craftBar:Hide()

    -- Click-outside focus clearing: when user clicks the craft bar
    -- background (not on a button or the edit box), clear qty focus
    craftBar:SetScript("OnMouseDown", function()
        qtyBox:ClearFocus()
    end)

    -- Store ref so the main frame OnLeave can clear qty focus
    self._qtyBox = qtyBox

    -- Secure craft button for enchanting. DoTradeSkill is a protected
    -- action for item-less recipes (enchants), so we cast the enchant via
    -- a secure macro (like /cast), which puts it on the cursor to apply to
    -- a target item. Parented to the main frame (NOT craftBar) so the craft
    -- bar stays free of secure descendants and can still be shown/hidden in
    -- combat. Anchored to the main frame too, at the craft bar's first slot:
    -- a frame a secure button is anchored to is protected as well, and the
    -- game blocked the craft bar's Show in combat (TEST-c6, m4ru). Shown by
    -- alpha; its mouse and macrotext change out of combat only
    -- (UpdateCraftBar).
    -- SecureActionButtonTemplate ONLY -- combining with UIPanelButtonTemplate
    -- lets its OnClick override the secure click handler, which silently
    -- kills the cast. So it draws the template's own artwork by hand
    -- (DrawPanelButtonArt) and matches the other Craft buttons.
    local enchantBtn = CreateFrame("Button", "ProfBuddyEnchantCraftBtn", parent,
        "SecureActionButtonTemplate")
    enchantBtn:SetSize(BTN_W, BTN_H)
    -- the craft bar's top-left corner is fixed: LIST_W + 18 in, and
    -- CRAFT_BAR_H above its bottom edge 30 px up
    enchantBtn:SetPoint("TOPLEFT", parent, "BOTTOMLEFT", LIST_W + 18 + x1, 30 + CRAFT_BAR_H + ROW1_Y)
    self._enchantX, self._enchantY = LIST_W + 18 + x1, ROW1_Y   -- for ApplyStripLayout
    enchantBtn:SetFrameLevel(craftBar:GetFrameLevel() + 5)

    enchantBtn.look = DrawPanelButtonArt(enchantBtn, "Craft")

    enchantBtn:SetAttribute("type", "macro")
    -- Secure casts fire on key-DOWN on the modern engine, so the down
    -- event must be registered or the protected action never runs.
    enchantBtn:RegisterForClicks("AnyDown")
    enchantBtn:SetAlpha(0)
    enchantBtn:EnableMouse(false)
    enchantBtn:SetScript("PostClick", function()
        -- The secure macro performed the cast; set up craft tracking so the
        -- skill bar / craftable counts update like a normal craft. No craft
        -- index: an enchant is cast at a target item, never batched. This
        -- also fires for a click that only puts the enchant on the cursor,
        -- so the watchdog is what clears the flag if the player then
        -- cancels with Escape (no UNIT_SPELLCAST_* event ever arrives).
        local recipe = self:GetSelectedRecipe()
        if recipe then
            self:BeginCraftTracking(recipe.name, 1, nil)
        end
    end)
    self.enchantCraftBtn = enchantBtn

    -- Hide the secure button whenever the craft bar is hidden
    craftBar:SetScript("OnHide", function()
        enchantBtn:SetAlpha(0)
        TSF:SetEnchantMouse(false)
    end)

    -- Register craft-completion tracking for qty countdown
    self:RegisterCraftEvents()
end

----------------------------------------------------------------------
-- Craft tracking
-- One flag (_craftingActive) suppresses full list rebuilds mid-batch, so
-- anything that can leave it set is a wedge: every later refresh, including
-- the one after learning a recipe at a trainer, would be skipped for the
-- rest of the session. Everything that starts tracking goes through
-- BeginCraftTracking, everything that ends it through StopCraftTracking,
-- and the watchdog catches the cases the client reports no event for.
----------------------------------------------------------------------
function TSF:ArmCraftWatchdog(seconds)
    self._craftToken = (self._craftToken or 0) + 1
    local token = self._craftToken
    C_Timer.After(seconds or CRAFT_WATCHDOG, function()
        -- A newer craft (or any stop) has bumped the token: nothing to do.
        if self._craftToken ~= token then return end
        self:StopCraftTracking()
    end)
end

-- craftIndex: the Craft-API index to chain the next unit of a batch from,
-- or nil for anything that is not a batchable craft-window recipe.
-- spellID: the recipe's spell, for a Source that matches casts by ID.
function TSF:BeginCraftTracking(spellName, qty, craftIndex, spellID)
    self._craftingActive = true
    self._craftRemaining = qty or 1
    self._craftTotal     = qty or 1
    -- the strip waits for the first cast (TSF:UpdateCraftStrip)
    self._craftCastSeen  = nil
    self._craftSpellName = spellName
    self._craftSpellID   = spellID
    self._craftIndex     = craftIndex
    -- the profession it runs in: going Back to it keeps counting (OpenWith)
    self._craftProf      = state.profName
    self._craftIsCraft   = state.isCraftWindow and true or false
    self:ArmCraftWatchdog()
end

function TSF:StopCraftTracking()
    self._craftingActive = false
    self._craftRemaining = 0
    self._craftTotal     = nil
    self._craftCastSeen  = nil
    self._craftSpellName = nil
    self._craftSpellID   = nil
    self._craftIndex     = nil
    self._craftProf      = nil
    self._craftIsCraft   = nil
    -- Invalidates any watchdog still pending for the craft we just ended.
    self._craftToken     = (self._craftToken or 0) + 1
    self:UpdateCraftStrip()
end

-- Is a batch running in this profession's window (the same channel)?
function TSF:IsCraftingIn(profName, isCraft)
    return self._craftingActive and self._craftProf ~= nil and self._craftProf == profName
        and self._craftIsCraft == (isCraft and true or false) or false
end

-- Is this cast the recipe being crafted? By name, or by spell ID where the
-- Source says names are not unique (WoW: Forever).
function TSF:IsTrackedCast(spellID)
    if addon.Source.TRACK_BY_SPELL_ID and self._craftSpellID then
        return spellID == self._craftSpellID
    end
    return GetSpellInfo(spellID) == self._craftSpellName
end

----------------------------------------------------------------------
-- Craft strip (2.2.0, Lucido and Kluga): while a craft runs, a strip
-- across the bottom of the profession window and of the main window (a
-- parked profession keeps crafting) shows the current cast and the whole
-- batch with its time left. Settings has a switch for each bar. It shows
-- from the first cast of the craft to its end, and every list above it
-- gives up the rows it covers (ApplyStripLayout, UI:FitRows).
----------------------------------------------------------------------

-- Blizzard's classic cast bar colours (CastingBarFrame.lua, ApplyingCrafting:
-- CASTBAR_CLASSIC_YELLOW while it fills, CASTBAR_CLASSIC_GREEN when full)
local function StripRGB(c, r, g, b)
    if type(c) == "table" and c.GetRGB then return c:GetRGB() end
    return r, g, b
end

-- The bars switched on, top to bottom
function TSF:StripBars()
    local s = addon.db and addon.db.settings or {}
    local out = {}
    if s.craftBarCast ~= false then out[#out + 1] = "cast" end
    if s.craftBarBatch ~= false then out[#out + 1] = "batch" end
    return out
end

-- How far everything above the strip rises while it shows; 0 when it doesn't
function TSF:StripLift()
    local n = self._stripBars or 0
    if n == 0 then return 0 end
    return n * STRIP_BAR_H + (n - 1) * STRIP_GAP + STRIP_PAD
end

local function NewStripBar(strip, r, g, b)
    local bar = CreateFrame("StatusBar", nil, strip)
    bar:SetHeight(STRIP_BAR_H)
    bar:SetStatusBarTexture("Interface\\TargetingFrame\\UI-StatusBar")
    bar:SetStatusBarColor(r, g, b)
    bar:SetMinMaxValues(0, 1)
    bar:SetValue(0)
    local bg = bar:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    Theme:Fill(bg, "craftStripBg")
    local text = bar:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    text:SetPoint("CENTER")
    bar.text = text
    bar:Hide()
    return bar
end

-- One strip, `y` up from the bottom of `parent`, 10 px in from each side
function TSF:BuildCraftStrip(parent, y)
    local strip = CreateFrame("Frame", nil, parent)
    strip:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", 10, y)
    strip:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -10, y)
    strip:SetHeight(STRIP_BAR_H)
    strip.cast = NewStripBar(strip, StripRGB(CASTBAR_CLASSIC_YELLOW, 1.0, 0.7, 0.0))
    strip.batch = NewStripBar(strip, StripRGB(CASTBAR_CLASSIC_GREEN, 0.0, 1.0, 0.0))
    strip:SetScript("OnUpdate", function(st) self:PaintStrip(st) end)
    strip:Hide()
    return strip
end

-- The main window's strip, built the first time it is needed
function TSF:MainStrip()
    if not self.mainStrip and addon.UI and addon.UI.frame then
        self.mainStrip = self:BuildCraftStrip(addon.UI.frame, 10)
    end
    return self.mainStrip
end

-- "1m 05s", "45s"
local function StripTime(sec)
    sec = math.max(0, math.floor(sec + 0.5))
    if sec >= 60 then return string.format("%dm %02ds", math.floor(sec / 60), sec % 60) end
    return sec .. "s"
end

-- The cast under way, from the game's cast bar data (UnitCastingInfo, the
-- same on both clients): its name, the share done and the seconds left.
-- nil when nothing, or something other than the craft, is casting.
function TSF:StripCast()
    if not UnitCastingInfo then return nil end
    local name, _, _, startMs, endMs, _, _, _, spellID = UnitCastingInfo("player")
    startMs, endMs = tonumber(startMs), tonumber(endMs)
    if not (name and startMs and endMs and endMs > startMs) then return nil end
    if not ((spellID and self:IsTrackedCast(spellID)) or name == self._craftSpellName) then return nil end
    local now = GetTime() * 1000
    local frac = math.max(0, math.min(1, (now - startMs) / (endMs - startMs)))
    return name, frac, math.max(0, (endMs - now) / 1000)
end

-- The bars' fill and text, each frame while the strip shows. A bar shown
-- alone also carries what the other bar would: the batch bar the recipe's
-- name, the cast bar the count (not the time, which goes with the batch bar).
function TSF:PaintStrip(strip)
    local name, frac, left = self:StripCast()
    name = name or self._craftSpellName or ""
    local total = self._craftTotal or 1
    local remaining = math.max(0, self._craftRemaining or 0)
    local done = math.max(0, total - remaining)
    local count = math.min(total, done + 1)
    local both = strip.cast:IsShown() and strip.batch:IsShown()
    if strip.cast:IsShown() then
        strip.cast:SetValue(frac or 0)
        strip.cast.text:SetText(both and name
            or string.format("%s, %d of %d", name, count, total))
    end
    if strip.batch:IsShown() then
        strip.batch:SetValue(total > 0 and math.min(1, (done + (frac or 0)) / total) or 0)
        -- the rest of this cast, then each craft still to start
        local P = addon.Prices
        local per = P and P.CraftSeconds and P:CraftSeconds(self._craftSpellID) or 0
        local secs = (left or per) + math.max(0, remaining - 1) * per
        if both then
            strip.batch.text:SetText(string.format("Crafting %d of %d, about %s left",
                count, total, StripTime(secs)))
        else
            strip.batch.text:SetText(string.format("%s: %d of %d, about %s left",
                name, count, total, StripTime(secs)))
        end
    end
end

-- The craft bar's "Est. 1m 30s" under the quantity box (m4ru 11-23): the
-- box's crafts at the batch bar's rate, so it drops one craft's time as
-- the box counts a batch down. It shows before you craft whatever the
-- settings, and hides only while the batch bar is on screen, which
-- counts down itself. No box (an enchant), no line.
function TSF:UpdateCraftEstimate()
    local est = self.craftEstimate
    if not est then return end
    local recipe = self:GetSelectedRecipe()
    local box = self.qtyBox
    local qty = box and tonumber(box:GetText() or "")
    local P = addon.Prices
    local strip = self.craftStrip
    if not (recipe and recipe.isKnown and recipe.gameIndex and qty and qty > 0
            and box:IsShown() and P and P.CraftSeconds)
       or (strip and strip:IsShown() and strip.batch and strip.batch:IsShown()) then
        est:Hide()
        return
    end
    est:SetText("Est. " .. StripTime(qty * P:CraftSeconds(recipe.spellID)))
    est:Show()
end

-- Stack the bars switched on, top to bottom
function TSF:LayoutStrip(strip)
    strip.cast:Hide()
    strip.batch:Hide()
    local prev
    for _, k in ipairs(self._stripBarList or {}) do
        local b = strip[k]
        b:ClearAllPoints()
        if prev then
            b:SetPoint("TOPLEFT", prev, "BOTTOMLEFT", 0, -STRIP_GAP)
            b:SetPoint("TOPRIGHT", prev, "BOTTOMRIGHT", 0, -STRIP_GAP)
        else
            b:SetPoint("TOPLEFT", strip, "TOPLEFT", 0, 0)
            b:SetPoint("TOPRIGHT", strip, "TOPRIGHT", 0, 0)
        end
        b:Show()
        prev = b
    end
    strip:SetHeight(math.max(1, self:StripLift() - STRIP_PAD))
end

-- Show, change or hide the strip in both windows, and fit what sits above
-- it. In combat it waits: the Enchant button is a secure frame, which can't
-- move then (PLAYER_REGEN_ENABLED runs this again).
function TSF:UpdateCraftStrip()
    if InCombatLockdown and InCombatLockdown() then
        self._stripPending = true
        return
    end
    self._stripPending = nil
    local list = (self._craftingActive and self._craftCastSeen) and self:StripBars() or {}
    local key = table.concat(list, ",")
    if key == (self._stripKey or "") then return end
    self._stripKey = key
    self._stripBarList = list
    self._stripBars = #list
    local L = self:StripLift()
    for _, strip in ipairs({ self.craftStrip or false, self:MainStrip() or false }) do
        if strip then
            if #list > 0 then
                self:LayoutStrip(strip)
                self:PaintStrip(strip)
                strip:Show()
            else
                strip:Hide()
            end
        end
    end
    self:ApplyStripLayout(L)
    if addon.UI and addon.UI.ApplyStripLayout then addon.UI:ApplyStripLayout(L) end
    self:UpdateCraftEstimate()
end

-- The recipe list's rows that fit above the strip
function TSF:ListRows()
    return self._listRowsN or VISIBLE_ROWS
end

-- The profession window above a strip `L` tall: the recipe list, the craft
-- bar and the bars that take its place, the detail panel, the Enchant
-- button and Settings rise by L; the list shows the rows that still fit
function TSF:ApplyStripLayout(L)
    if not self.frame then return end
    local parent = self.frame
    local y = 30 + L
    if self.listPanel then
        self.listPanel:ClearAllPoints()
        self.listPanel:SetPoint("TOPLEFT", 10, LIST_TOP)
        self.listPanel:SetPoint("BOTTOMLEFT", 10, y)
    end
    for _, bar in ipairs({ self.craftBar or false, self.composerBar or false, self.ownHintBar or false }) do
        if bar then
            bar:ClearAllPoints()
            bar:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", LIST_W + 18, y)
            bar:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -10, y)
        end
    end
    if self.detailFrame then
        self.detailFrame:ClearAllPoints()
        self.detailFrame:SetPoint("TOPLEFT", parent, "TOPLEFT", LIST_W + 18, LIST_TOP)
        self.detailFrame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -10, y + CRAFT_BAR_H + 2)
    end
    if self.enchantCraftBtn and self._enchantX then
        self.enchantCraftBtn:ClearAllPoints()
        self.enchantCraftBtn:SetPoint("TOPLEFT", parent, "BOTTOMLEFT", self._enchantX, y + CRAFT_BAR_H + self._enchantY)
    end
    if self.settingsScroll then
        self.settingsScroll:SetPoint("BOTTOMRIGHT", -self._settingsBarW, y)
    end
    -- the list's own height, 4 px of it border
    local listH = FRAME_H + LIST_TOP - y
    self._listRowsN = math.max(1, math.min(VISIBLE_ROWS, math.floor((listH - 4) / ROW_H)))
    if self.scrollBar and state.recipes then
        local maxScroll = math.max(0, #state.recipes - self:ListRows())
        self.scrollBar:SetMinMaxValues(0, maxScroll)
        if (state.scrollOffset or 0) > maxScroll then state.scrollOffset = maxScroll end
        self.scrollBar:SetValue(state.scrollOffset or 0)
        self:UpdateListRows()
    end
end

function TSF:RegisterCraftEvents()
    if self._craftEventsRegistered then return end
    self._craftEventsRegistered = true
    self:RegisterEnchantTargetEvents()

    -- Track craft completion to decrement qty counter.
    -- Filter by spell name so non-craft casts don't decrement.
    -- combat held a strip change back (UpdateCraftStrip)
    addon:RegisterEvent("PLAYER_REGEN_ENABLED", function()
        if self._stripPending then self:UpdateCraftStrip() end
    end)

    -- The craft's first cast shows the strip (one the game refuses never
    -- casts, so nothing shows for it)
    addon:RegisterEvent("UNIT_SPELLCAST_START", function(_, unit, _, spellID)
        if unit ~= "player" or not self._craftingActive then return end
        if not self:IsTrackedCast(spellID) then return end
        if not self._craftCastSeen then
            self._craftCastSeen = true
            self:UpdateCraftStrip()
        end
        -- the watchdog waits out this cast (until 2.2.1 it fired 10 s into
        -- any longer one and the strip went, Bran)
        local _, _, left = self:StripCast()
        if not left then
            local P = addon.Prices
            left = P and P.CraftSeconds and P:CraftSeconds(spellID) or 0
        end
        self:ArmCraftWatchdog(left + CRAFT_WATCHDOG)
    end)

    addon:RegisterEvent("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
        if unit ~= "player" then return end
        if not self._craftingActive then return end

        -- Match the cast against the recipe we're crafting
        if not self:IsTrackedCast(spellID) then return end

        -- an instant craft has no START
        if not self._craftCastSeen then
            self._craftCastSeen = true
            self:UpdateCraftStrip()
        end
        self._craftRemaining = (self._craftRemaining or 0) - 1
        if self._craftRemaining >= 1 then
            self.qtyBox:SetText(tostring(self._craftRemaining))
            -- The Craft API takes no quantity, so a batch is a chain: one
            -- DoCraft per completed cast. DoCraft is not protected on
            -- 2.5.6, so driving it from this event is legal.
            if self._craftIndex and state.isCraftWindow
               and self.frame and self.frame:IsShown()
               and (addon.Source:CraftCount() or 0) > 0 then
                addon.Source:Craft(self._craftIndex, 1, true)
            end
            -- Fresh deadline for the next unit of the batch.
            self:ArmCraftWatchdog()
        else
            self:StopCraftTracking()
            self.qtyBox:SetText("1")
        end

        -- Craftable count updates are handled by TRADE_SKILL_UPDATE
        -- which fires after the game refreshes its internal data
    end)

    -- If the craft is interrupted (movement, esc, etc.), stop tracking.
    -- This also breaks a DoCraft chain: the remaining units are abandoned.
    addon:RegisterEvent("UNIT_SPELLCAST_INTERRUPTED", function(_, unit, _, spellID)
        if unit ~= "player" then return end
        if not self._craftingActive then return end
        if not self:IsTrackedCast(spellID) then return end
        self:StopCraftTracking()
        -- Leave the qty box at its current text so the user can see how
        -- many were left.
    end)

    addon:RegisterEvent("UNIT_SPELLCAST_FAILED", function(_, unit, _, spellID)
        if unit ~= "player" then return end
        self:OnCastRefused(spellID)
        if not self._craftingActive then return end
        if not self:IsTrackedCast(spellID) then return end
        self:StopCraftTracking()
    end)

    -- Your saved list's bar says so while you're dead
    for _, event in ipairs({ "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST" }) do
        addon:RegisterEvent(event, function()
            if event == "PLAYER_DEAD" then self._saidNoList = nil end
            if self.ownHintBar and self.ownHintBar:IsShown() then self:ShowOwnHint(true) end
        end)
    end
end

----------------------------------------------------------------------
-- Your professions while you're dead (2.3.1, Lucido). The game refuses to
-- open one for a corpse or a ghost, and its only signal is the refused
-- cast. PB then opens your saved list of it, to browse; once alive, the
-- next click opens the live one. Nothing here opens a profession itself.
----------------------------------------------------------------------
local function IsDead()
    return UnitIsDeadOrGhost and UnitIsDeadOrGhost("player") and true or false
end

-- The profession a spell opens, or nil. WoW: Forever by spell ID, since
-- other spells there share a profession's name; TBC Anniversary by name,
-- which every rank has.
local function ProfForSpell(spellID)
    if type(issecretvalue) == "function" and issecretvalue(spellID) then return nil end
    if type(spellID) ~= "number" then return nil end
    if addon.ProfRankSpells then
        for prof, ids in pairs(addon.ProfRankSpells) do
            for _, id in ipairs(ids) do
                if id == spellID then return prof end
            end
        end
        return nil
    end
    local name = GetSpellInfo(spellID)
    return name and addon.Scanner:Canonicalize(name) or nil
end

local REFUSED_GAP = 0.3     -- seconds: one press is one signal

function TSF:OnCastRefused(spellID)
    if not IsDead() or not self:OpensOnProfessionEvents() then return end
    local prof = ProfForSpell(spellID)
    if not (prof and RDB and RDB.data[prof]) then return end
    local now = GetTime and GetTime() or 0
    local last = self._refused
    self._refused = { prof = prof, at = now }
    if last and last.prof == prof and now - last.at < REFUSED_GAP then return end

    -- The one on show: a second press closes it, as a live one does
    local me = addon:PlayerKey()
    if self.frame and self.frame:IsShown() and state.profName == prof
       and not state._isLinkedView and not state._isStaticView
       and (not state._viewCharKey or addon:SameKey(state._viewCharKey, me)) then
        self:Hide()
        return
    end

    local char = DS and DS:GetCharacter(me)
    local saved = char and char.professions and char.professions[prof]
    if not (saved and saved.recipes and next(saved.recipes)) then
        self._saidNoList = self._saidNoList or {}
        if not self._saidNoList[prof] then
            self._saidNoList[prof] = true
            print("|cff00ccffProfessionBuddy:|r You're dead, and there's no saved " .. prof
                .. " list yet. Open " .. prof .. " once while you're alive to save it.")
        end
        return
    end
    self:OpenSavedWhileDead(me, prof)
end

-- In combat it waits, and opens when combat ends even if you're alive by
-- then, unless a profession opened in the meantime
function TSF:OpenSavedWhileDead(charKey, prof)
    if self:WaitToShow(prof .. " opens", function()
        if not (self.frame and self.frame:IsShown()) then self:OpenSavedWhileDead(charKey, prof) end
    end) then return end
    self:HideSharedFrames(true)
    self:OpenWithCharacter(charKey, prof)
end

-- The selected recipe's entry: from the shown list, else from the whole
-- view when a filter or search hides it (state.entries).
-- Only a real link counts; a bare "item:123" string is not one.
local function realLink(l) return type(l) == "string" and l:find("|H", 1, true) and l or nil end

-- The crafted item's chat link. nil when the recipe makes no item, or while
-- the item cache has not loaded it yet.
function TSF:ItemChatLink(recipe)
    if not recipe then return nil end
    local link = realLink(recipe.itemLink)
    if not link and recipe.itemID and recipe.itemID ~= 0 then
        link = realLink(select(2, GetItemInfo(recipe.itemID)))
        if not link and C_Item and C_Item.RequestLoadItemDataByID then
            C_Item.RequestLoadItemDataByID(recipe.itemID)
        end
    end
    return link
end

-- The recipe's chat link, the one shift-click inserts (2.3.1, Hircus): its
-- tooltip lists the reagents. The game's own recipe link when it gives one
-- (an open book), else the recipe's spell link, which shows the same and
-- works for a recipe you don't know (in game on both clients, 2026-12-31).
-- The crafted item's link only when PB has no spell for the recipe.
function TSF:RecipeChatLink(recipe)
    if not recipe then return nil end
    return realLink(recipe.recipeLink)
        or (recipe.spellID and GetSpellLink and realLink((GetSpellLink(recipe.spellID))))
        or self:ItemChatLink(recipe)
end

-- Each channel: label, the slash command the chat box parses, and when it
-- is usable. The chat box switches channel itself when its text starts
-- with the command; the player presses Enter, PB never sends.
local SHARE_CHANNELS = {
    { label = "Guild", cmd = "/g ",    ok = function() return IsInGuild() end },
    { label = "Party", cmd = "/p ",    ok = function() return IsInGroup() end },
    { label = "Raid",  cmd = "/raid ", ok = function() return IsInRaid() end },
    { label = "Say",   cmd = "/s ",    ok = function() return true end },
}
TSF.SHARE_CHANNELS = SHARE_CHANNELS

-- asItem: the crafted item's link instead of the recipe's
function TSF:ShareTo(channel, asItem)
    local recipe = self:GetSelectedRecipe()
    local link
    if asItem then link = self:ItemChatLink(recipe) else link = self:RecipeChatLink(recipe) end
    if not link then
        print("|cff00ccffProfessionBuddy:|r This " .. (asItem and "item" or "recipe")
            .. "'s link is still loading; try again in a moment.")
        return
    end
    local open = (ChatFrameUtil and ChatFrameUtil.OpenChat) or ChatFrame_OpenChat
    if open then open(channel.cmd .. link) end
end

function TSF:ShowShareMenu(anchorBtn)
    local m = self._shareMenu
    if not m then
        m = CreateFrame("Frame", "ProfBuddyShareMenu", UIParent, "BackdropTemplate")
        m:SetFrameStrata("FULLSCREEN_DIALOG")
        Theme:SetBackdrop(m, "menu")
        Theme:BackdropColor(m, "menu")
        Theme:BorderColor(m, "menu")
        m:EnableMouse(true)
        m:SetClampedToScreen(true)
        m:Hide()
        m.title = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        m.title:SetPoint("TOPLEFT", 8, -7)
        m.title:SetTextColor(1, 0.82, 0)
        m.title:SetText("Post recipe")
        m.itemTitle = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        m.itemTitle:SetTextColor(1, 0.82, 0)
        m.itemTitle:SetText("Post item")
        m.buttons = {}
        local catcher = CreateFrame("Button", nil, UIParent)
        catcher:SetAllPoints(UIParent)
        catcher:SetFrameStrata("DIALOG")
        catcher:RegisterForClicks("AnyUp")
        catcher:Hide()
        catcher:SetScript("OnClick", function() m:Hide() end)
        m:SetScript("OnShow", function() catcher:Show() end)
        m:SetScript("OnHide", function() catcher:Hide() end)
        table.insert(UISpecialFrames, "ProfBuddyShareMenu")
        self._shareMenu = m
    end
    local ROW_H, HEAD_H = 18, 24
    -- The channels once for the recipe, and again for the item it makes
    local n = #SHARE_CHANNELS
    local recipe = self:GetSelectedRecipe()
    local hasItem = recipe and (realLink(recipe.itemLink) or (recipe.itemID or 0) ~= 0) and true or false
    local itemTop = HEAD_H + n * ROW_H
    m.itemTitle:SetPoint("TOPLEFT", 8, -itemTop - 7)
    m.itemTitle:SetShown(hasItem)
    for i = 1, 2 * n do
        local asItem = i > n
        local ch = SHARE_CHANNELS[asItem and i - n or i]
        local b = m.buttons[i]
        if not b then
            b = CreateFrame("Button", nil, m)
            b:SetHeight(ROW_H)
            local hl = b:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            Theme:Fill(hl, "menuHover")
            b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            b.text:SetPoint("LEFT", 8, 0)
            b.text:SetJustifyH("LEFT")
            b:SetPoint("TOPLEFT", m, "TOPLEFT", 4,
                -HEAD_H - (i - 1) * ROW_H - (asItem and HEAD_H or 0))
            b:SetPoint("RIGHT", m, "RIGHT", -4, 0)
            m.buttons[i] = b
        end
        local usable = ch.ok() and true or false
        b.text:SetText(ch.label)
        if usable then
            b.text:SetTextColor(1, 1, 1)
            b:Enable()
        else
            b.text:SetTextColor(0.5, 0.5, 0.5)
            b:Disable()
        end
        b:SetScript("OnClick", function()
            m:Hide()
            TSF:ShareTo(ch, asItem)
        end)
        b:SetShown(hasItem or not asItem)
    end
    m:SetWidth(110)
    m:SetHeight((hasItem and 2 or 1) * itemTop + 8)
    m:ClearAllPoints()
    if addon.UI and addon.UI.MatchScale then addon.UI:MatchScale(m, anchorBtn) end
    m:SetPoint("TOPRIGHT", anchorBtn, "BOTTOMRIGHT", 0, -2)
    m:Show()
end

function TSF:GetSelectedRecipe()
    if not state.selected then return nil end
    for _, r in ipairs(state.recipes) do
        if not r.isHeader and r.name == state.selected then
            return r
        end
    end
    return state.entries and state.entries[state.selected] or nil
end

-- How many times the current player could make this recipe based purely
-- on reagent counts in bags. Used as a fallback for enchants, whose
-- GetTradeSkillInfo numAvailable is always 0 (they produce no item).
function TSF:ReagentCraftCount(recipe)
    if not recipe.reagents or #recipe.reagents == 0 then return 0 end
    local minMake
    for _, r in ipairs(recipe.reagents) do
        if r.itemID and r.count and r.count > 0 then
            local have = GetItemCount(r.itemID) or 0
            local canMake = math.floor(have / r.count)
            if minMake == nil or canMake < minMake then minMake = canMake end
        end
    end
    return minMake or 0
end

-- Skip vendor items (2.2.3, Lucido; the checkbox left of the search box):
-- Can make leaves out the materials a vendor sells without limit
-- (Data/VendorPrices.lua, Data/Forever/VendorPrices.lua), so the count
-- says what the rest cover. It changes only what Can make shows: the
-- quantity box and Craft keep the game's count.
function TSF:SkipVendorOn()
    local s = addon.db and addon.db.settings
    return s and s.skipVendorReagents == true or false
end

-- The crafts the materials cover with the vendor items left out, each
-- counted by have(itemID). nil when there is nothing to leave out, when
-- every material is a vendor item (the game's count stands, m4ru 11-23),
-- or when a material has no item ID.
function TSF:VendorSkipCount(reagents, have)
    local vp = addon.VendorPrices
    if not (vp and reagents and #reagents > 0) then return nil end
    local minMake, skipped
    for _, r in ipairs(reagents) do
        if not (r.itemID and r.count and r.count > 0) then return nil end
        if vp[r.itemID] then
            skipped = true
        else
            local n = math.floor((have(r.itemID) or 0) / r.count)
            if minMake == nil or n < minMake then minMake = n end
        end
    end
    if skipped and minMake then return minMake end
    return nil
end

-- Recipe favorites (2.2.9, Hircus), saved by Core.lua's FavoriteRecipes.
function TSF:IsFavoriteEntry(entry)
    if not entry or entry.isHeader then return false end
    return addon:IsFavoriteRecipe(entry.spellID, state.profName, entry.name)
end

-- The detail panel's star: gold on a favorite, dim otherwise.
function TSF:UpdateFavButton(recipe)
    local btn = self.favBtn
    if not btn then return end
    local fav = self:IsFavoriteEntry(recipe)
    btn.icon:SetDesaturated(not fav)
    btn.icon:SetAlpha(fav and 1 or 0.28)
end

function TSF:ToggleSelectedFavorite()
    local recipe = self:GetSelectedRecipe()
    if not recipe then return end
    addon:ToggleFavoriteRecipe(recipe.spellID, state.profName, recipe.name)
    self:RefreshRecipeList()
    self:UpdateFavButton(recipe)
end

-- True when a known recipe that is not grey sits at a skill cap below the
-- client's highest (Forever 300, TBCCA 375): it gives no point until the
-- next rank is trained. A window with no cap read (0) never shows it.
function TSF:CapRankHint(recipe)
    if not (recipe and recipe.isKnown) or recipe.difficulty == "trivial" then return false end
    local skill, maxSkill = state.skillLevel or 0, state.maxSkill or 0
    return maxSkill > 0 and skill >= maxSkill and maxSkill < addon:SkillCap()
end

-- How many of a recipe `have(itemID)` makes: the fewest of have / needed
-- across its materials. 0 when it lists none, or one whose item PB cannot
-- read, since PB cannot confirm those. A live row's material may carry
-- only its link.
function TSF:MaterialsCanMake(reagents, have)
    if not (reagents and #reagents > 0) then return 0 end
    local made
    for _, r in ipairs(reagents) do
        local id = r.itemID or addon:ItemIDFromLink(r.link)
        if not (id and r.count and r.count > 0) then return 0 end
        local n = math.floor((have(id) or 0) / r.count)
        if made == nil or n < made then made = n end
    end
    return made
end

-- The Materials filter's counts: the logged-in character's (on any
-- character's or a linked window too), from PB's saved bags and bank
function TSF:MaterialCounts(option)
    local bank = option == "Bags + bank" or option == "Bags + bank + alts"
    return addon.DataStore:GetFilterItemCounts(bank, option == "Bags + bank + alts")
end

-- Scanner, after it saves the bags or the bank: a Materials filter
-- recounts, once at most per half second, while the window shows it.
-- The refresh moves no item, so it cannot call itself again.
function TSF:OnInventoryChanged()
    if self._matsRefreshQueued then return end
    local function wanted()
        return self.frame and self.frame:IsShown()
            and (state.filterMaterials or "All") ~= "All"
            and (state.showTab == "known" or state.showTab == "vendor")
    end
    if not wanted() then return end
    self._matsRefreshQueued = true
    C_Timer.After(0.5, function()
        self._matsRefreshQueued = nil
        if wanted() then self:RefreshRecipeList() end
    end)
end

local function BagCount(itemID) return GetItemCount(itemID) end

-- The count Can make shows, and true when vendor items were left out of
-- it. Another character's list carries its own count (OpenWithCharacter);
-- a recipe on cooldown keeps the game's 0.
function TSF:ShownCount(recipe, avail)
    if not (self:SkipVendorOn() and recipe and recipe.isKnown) or state._isLinkedView then
        return avail, false
    end
    if state._viewCharKey then
        if recipe.numAvailSkip then return recipe.numAvailSkip, true end
        return avail, false
    end
    if self:CooldownSuffix(recipe) ~= "" then return avail, false end
    local n = self:VendorSkipCount(recipe.reagents, BagCount)
    if n then return n, true end
    return avail, false
end

-- The Classic look's banner behind a material's name: Blizzard's quest
-- item name frame (Interface\QuestFrame\UI-QuestItemNameFrame, file
-- 136796), whose bar is texels 11 to 116 of 128. Cropped to the bar, it
-- spans where the whole texture's bar did (the row's width less the
-- see-through ends), and ends 4 px before the count when the count is
-- wider than the gap the art left for it ("0/1 bank", m4ru TEST-d2).
function TSF:PlaceReagentBanner(row, w)
    local left = 18 - 10 * 18 / 39        -- where the uncropped texture began
    local span = w - left
    local barL, barR = left + span * BANNER_EDGE, w - span * BANNER_EDGE
    local countLeft = w - 4 - (row.countText:GetStringWidth() or 0)
    barR = math.min(barR, countLeft - 4)
    row.banner:ClearAllPoints()
    row.banner:SetPoint("LEFT", row, "LEFT", barL, 0)
    row.banner:SetPoint("RIGHT", row, "LEFT", barR, 0)
end

-- How many your bags and your bank make together (2.2.0, Lucido): the
-- azure part of Can make. nil when there is none to show: another
-- character's saved list (its count already holds their bank), a bank PB
-- has never seen, a recipe on cooldown, a material with no item ID, or a
-- game count that isn't the bags' reagent count (something else limits
-- the craft, or the game already counts the bank). Bank = PB's copy from
-- your last bank visit, as the Reagents list's azure counts.
function TSF:BankCraftCount(recipe, avail, skip)
    if state._viewCharKey or not recipe or not recipe.isKnown then return nil end
    local reagents = recipe.reagents
    if not reagents or #reagents == 0 then return nil end
    local char = DS and DS:GetCharacter(addon:PlayerKey())
    local inv = char and char.inventory
    if not (inv and inv.bankScanned and inv.bank) then return nil end
    avail = avail or 0
    -- skip: Skip vendor items left the vendor items out of avail
    local bags = skip and self:VendorSkipCount(reagents, BagCount) or self:ReagentCraftCount(recipe)
    if avail ~= bags or self:CooldownSuffix(recipe) ~= "" then return nil end
    local vp = skip and addon.VendorPrices or {}
    local total
    for _, r in ipairs(reagents) do
        if not (r.itemID and r.count and r.count > 0) then return nil end
        if not vp[r.itemID] then
            local n = math.floor(((GetItemCount(r.itemID) or 0) + (inv.bank[r.itemID] or 0)) / r.count)
            if total == nil or n < total then total = n end
        end
    end
    if total and total > avail then return total end
    return nil
end

-- The bank changed while a profession of yours is open (Scanner:ScanBank):
-- its counts draw again, as a bag change redraws them.
function TSF:OnBankScanned()
    if not (self.frame and self.frame:IsShown()) or state._viewCharKey or not state.recipes then return end
    self:UpdateListRows()
    if state.selected then self:RefreshDetailPanel(true) end
end

-- The Enchant button's mouse: a secure button, so the game blocks the
-- change in combat (Blizzard's API documentation: EnableMouse is
-- protected; TEST-c6). It goes off as combat starts (PLAYER_REGEN_DISABLED,
-- the last moment it is allowed), so an enchant chosen before combat can't
-- be cast onto the next item clicked, and UpdateCraftBar sets it again
-- when combat ends.
function TSF:SetEnchantMouse(on)
    local eb = self.enchantCraftBtn
    if not eb or InCombatLockdown() then return end
    eb:EnableMouse(on and true or false)
end

function TSF:UpdateCraftBar()
    -- Don't show craft bar while settings view is active
    if self.settingsPanel and self.settingsPanel:IsShown() then
        self.craftBar:Hide()
        if self.composerBar then self.composerBar:Hide() end
        return
    end

    -- When viewing another character's profession, the normal craft
    -- buttons are useless (can't craft their recipes), so the order
    -- composer takes over that footprint instead.
    if state._viewCharKey then
        self.craftBar:Hide()
        -- your own character's saved list: nobody to request from; say how
        -- to craft instead (TEST-a5, m4ru)
        if addon:SameKey(state._viewCharKey, addon:PlayerKey()) then
            if self.composerBar then self.composerBar:Hide() end
            self:ShowOwnHint(true)
            return
        end
        self:ShowOwnHint(false)
        self:UpdateComposer()
        return
    end
    self:ShowOwnHint(false)

    -- A linked window is somebody else's profession, opened read-only from
    -- a chat link. Nothing here is craftable, so show no craft controls.
    if state._isLinkedView then
        self.craftBar:Hide()
        if self.composerBar then self.composerBar:Hide() end
        if self.enchantCraftBtn then
            self.enchantCraftBtn:SetAlpha(0)
            self:SetEnchantMouse(false)
        end
        return
    end

    -- Own active profession: ensure the composer is hidden
    if self.composerBar then self.composerBar:Hide() end

    local recipe = self:GetSelectedRecipe()

    if not recipe then
        self.craftBar:Hide()
        return
    end

    self.craftBar:Show()

    local isKnown = recipe.isKnown and recipe.gameIndex
    local avail = isKnown and (recipe.numAvail or 0) or 0
    -- Enchants produce no item, so the game reports 0 available even when
    -- you have the mats. For a known item-less recipe, count reagents.
    if isKnown and avail == 0 and (not recipe.itemID or recipe.itemID == 0) then
        avail = self:ReagentCraftCount(recipe)
    end
    local canCraft = avail > 0
    local itemLess = isKnown and (not recipe.itemID or recipe.itemID == 0)
    local eb = self.enchantCraftBtn

    if itemLess and addon.Source.ENCHANT_BY_CRAFT then
        -- Enchant cast through the Source (WoW: Forever): the plain Craft
        -- button, one cast per target item, so no quantity controls.
        if eb then
            eb:SetAlpha(0)
            self:SetEnchantMouse(false)
        end
        for i, btn in ipairs(self.craftBtns) do
            if i == 1 then
                btn:Show()
                if canCraft then btn:Enable() else btn:Disable() end
            else
                btn:Hide()
            end
        end
        self:SetQtyShown(false)
    elseif itemLess and eb then
        -- Enchant: use the secure cast button; the normal craft buttons
        -- and qty box don't apply (enchants are one cast per target item).
        for _, btn in ipairs(self.craftBtns) do btn:Hide() end
        self:SetQtyShown(false)
        if InCombatLockdown() then
            -- The macrotext is a secure attribute and cannot be rewritten in
            -- combat, so leaving the button live would cast whatever enchant
            -- was selected BEFORE combat onto the next item clicked. Disable
            -- it instead; PLAYER_REGEN_ENABLED re-runs this function.
            eb.look("disabled")
            eb:SetAlpha(1)
            self:SetEnchantMouse(false)
        else
            eb:SetAttribute("macrotext", "/cast " .. recipe.name)
            eb:SetAlpha(1)
            if canCraft then
                eb.look("up")
                self:SetEnchantMouse(true)
            else
                eb.look("disabled")
                self:SetEnchantMouse(false)
            end
        end
    else
        if eb then
            eb:SetAlpha(0)
            self:SetEnchantMouse(false)
        end
        for _, btn in ipairs(self.craftBtns) do
            btn:Show()
            if canCraft then
                btn:Enable()
            else
                btn:Disable()
            end
        end
        self:SetQtyShown(true)
    end
    self:ShowEnchantSlot(itemLess and addon.Source.ENCHANT_BY_CRAFT and recipe or nil)

    if self.craftNotLearned then
        if isKnown then
            self.craftNotLearned:Hide()
        else
            self.craftNotLearned:SetText("|cffff2020Recipe unknown|r")
            self.craftNotLearned:Show()
        end
    end
    self:UpdateCraftEstimate()
end

----------------------------------------------------------------------
-- Crafting order composer
-- Repurposes the craft bar's footprint in the friend/alt view (where
-- the normal craft buttons are hidden, since you can't craft someone
-- else's recipes). Lets you compose and submit a craft order.
--
-- Grid (same 2x4 footprint as the craft bar):
--   Row 1: [Request Craft] [qty box]   [ Note box -------- ]
--   Row 2: [ Mat-resp dropdown (2 wide) ] [ ---- (2x2) ---- ]
----------------------------------------------------------------------
local MATRESP_OPTIONS = {
    "Requester provides mats",
    "Crafter provides mats",
    "Split or discuss",
}
local MATRESP_VALUE = {
    ["Requester provides mats"] = "requester",
    ["Crafter provides mats"] = "crafter",
    ["Split or discuss"]      = "split",
}

function TSF:BuildComposer(parent)
    local bar = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    bar:SetHeight(CRAFT_BAR_H)
    bar:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", LIST_W + 18, 30)
    bar:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -10, 30)
    Theme:SetBackdrop(bar, "barPane")
    Theme:BackdropColor(bar, "craftBarPane")
    Theme:BorderColor(bar, "craftBarPane")

    local BTN_H  = 22
    local BTN_W  = 88
    local GAP    = 4
    local PAD    = 8
    local ROW1_Y = -6
    local ROW2_Y = ROW1_Y - BTN_H - 2

    local x1 = PAD
    local x2 = x1 + BTN_W + GAP
    local x3 = x2 + BTN_W + GAP

    -- ---- Row 1 col 1: Request Craft ----
    local requestBtn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
    requestBtn:SetSize(BTN_W, BTN_H)
    requestBtn:SetPoint("TOPLEFT", bar, "TOPLEFT", x1, ROW1_Y)
    requestBtn:SetText("Request Craft")
    requestBtn:SetNormalFontObject(GameFontNormalSmall)
    requestBtn:SetScript("OnClick", function() self:SubmitOrder() end)
    self.composerRequestBtn = requestBtn

    -- ---- Row 1 col 2: quantity ----
    local qty = CreateFrame("EditBox", nil, bar, "BackdropTemplate")
    local qtyX, qtyW
    qtyX, qtyW, self.composerQtyMinus, self.composerQtyPlus = AddQtyStepButtons(bar, qty, x2, ROW1_Y, BTN_W, BTN_H)
    qty:SetSize(qtyW, BTN_H)
    qty:SetPoint("TOPLEFT", bar, "TOPLEFT", qtyX, ROW1_Y)
    Theme:SetBackdrop(qty, "input")
    Theme:BackdropColor(qty, "input")
    Theme:BorderColor(qty, "input")
    qty:SetTextInsets(6, 6, 2, 2)
    qty:SetFontObject(GameFontNormalSmall)
    qty:SetAutoFocus(false)
    qty:SetMaxLetters(4)
    qty:SetNumeric(true)
    qty:SetText("1")
    qty:SetScript("OnEscapePressed", function(eb) eb:ClearFocus() end)
    qty:SetScript("OnEnterPressed", function(eb)
        eb:ClearFocus()
        self:SubmitOrder()
    end)
    qty:SetScript("OnEditFocusGained", function(eb) eb:HighlightText() end)
    qty:SetScript("OnEditFocusLost", function(eb) eb:HighlightText(0, 0) end)
    self.composerQty = qty

    -- ---- Row 2 cols 1-2: mat-responsibility dropdown (spans 2 cells) ----
    local matDrop = CreateDropdown(bar, BTN_W * 2 + GAP, MATRESP_OPTIONS,
        MATRESP_OPTIONS[1], nil, "")
    matDrop:SetPoint("TOPLEFT", bar, "TOPLEFT", x1, ROW2_Y)
    self.composerMatDrop = matDrop

    -- ---- Cols 3-4, both rows: note box (2x2) ----
    -- A multiline EditBox auto-sizes its height to its (empty) content
    -- and collapses, so the visible bordered box is a fixed-size
    -- container frame and the EditBox fills it via two anchors.
    -- Fill from col 3 to the bar's right edge, mirroring the left
    -- side's PAD so the box width matches the controls on the left.
    local noteFrame = CreateFrame("Frame", nil, bar, "BackdropTemplate")
    noteFrame:SetPoint("TOPLEFT", bar, "TOPLEFT", x3, ROW1_Y)
    noteFrame:SetPoint("BOTTOMRIGHT", bar, "BOTTOMRIGHT", -PAD, 4)
    Theme:SetBackdrop(noteFrame, "input")
    Theme:BackdropColor(noteFrame, "input")
    Theme:BorderColor(noteFrame, "input")

    local note = CreateFrame("EditBox", nil, noteFrame)
    note:SetMultiLine(true)
    note:SetPoint("TOPLEFT", noteFrame, "TOPLEFT", 6, -5)
    note:SetPoint("BOTTOMRIGHT", noteFrame, "BOTTOMRIGHT", -6, 5)
    note:SetFontObject(GameFontHighlightSmall)
    note:SetAutoFocus(false)
    note:SetMaxLetters(200)
    note:SetScript("OnEscapePressed", function(eb) eb:ClearFocus() end)

    -- Clicking anywhere in the bordered area focuses the edit box,
    -- including the padding around the (short) text.
    noteFrame:EnableMouse(true)
    noteFrame:SetScript("OnMouseDown", function() note:SetFocus() end)

    -- Placeholder (EditBoxes have no native placeholder)
    local ph = noteFrame:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    ph:SetPoint("TOPLEFT", 8, -6)
    ph:SetText("Add a note (optional)")
    local function updatePlaceholder()
        if note:GetText() ~= "" then ph:Hide() else ph:Show() end
    end
    note:SetScript("OnTextChanged", updatePlaceholder)
    note:SetScript("OnEditFocusGained", function() ph:Hide() end)
    note:SetScript("OnEditFocusLost", updatePlaceholder)
    updatePlaceholder()
    self.composerNote = note

    -- Clicking the bar background clears focus from the edit boxes
    bar:SetScript("OnMouseDown", function()
        qty:ClearFocus()
        note:ClearFocus()
    end)

    self.composerBar = bar
    bar:Hide()

    -- Your own saved list in its place: how to craft from it
    local own = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    own:SetHeight(CRAFT_BAR_H)
    own:SetPoint("BOTTOMLEFT", parent, "BOTTOMLEFT", LIST_W + 18, 30)
    own:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", -10, 30)
    Theme:SetBackdrop(own, "barPane")
    Theme:BackdropColor(own, "craftBarPane")
    Theme:BorderColor(own, "craftBarPane")
    local ownText = own:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    ownText:SetPoint("LEFT", 12, 0)
    ownText:SetPoint("RIGHT", -12, 0)
    ownText:SetJustifyH("CENTER")
    own.text = ownText
    own:Hide()
    self.ownHintBar = own
end

-- The bar under your own character's saved list: "This is your saved
-- Cooking list. Open Cooking from your spellbook to craft." While you're
-- dead it says that instead (2.3.1).
function TSF:ShowOwnHint(show)
    local bar = self.ownHintBar
    if not bar then return end
    if not show then bar:Hide(); return end
    local prof = state.profName == "Smelting" and "Mining" or (state.profName or "the profession")
    if IsDead() then
        bar.text:SetText("You're dead, so this is your saved " .. prof .. " list. Open " .. prof
            .. " again once you're alive to craft.")
    else
        bar.text:SetText("This is your saved " .. prof .. " list. Open " .. prof .. " from your spellbook to craft.")
    end
    bar:Show()
end

-- Show/hide the composer for the current view. Visible only when
-- viewing a real character (a crafter exists) with a recipe selected.
function TSF:UpdateComposer()
    if not self.composerBar then return end
    if not state._viewCharKey then
        self.composerBar:Hide()
        return
    end
    if not self:GetSelectedRecipe() then
        self.composerBar:Hide()
        return
    end
    self.composerBar:Show()
end

-- Build an order record from the composer fields and hand it to the
-- Orders model. The cross-party notification lands in a later
-- increment; for now the requester gets a local confirmation.
function TSF:SubmitOrder()
    if not state._viewCharKey then return end
    if not addon.Orders then return end

    local recipe = self:GetSelectedRecipe()
    if not recipe or not state.selected then return end

    local qty = tonumber(self.composerQty:GetText()) or 1
    if qty < 1 then qty = 1 end

    local matVal = MATRESP_VALUE[self.composerMatDrop.selectedValue] or "requester"

    local note = strtrim(self.composerNote:GetText() or "")
    if note == "" then note = nil end

    local entry = state.allRecipes[state.selected]
    local itemID = (entry and entry.itemID) or recipe.itemID

    local order, err = addon.Orders:Create({
        crafter = state._viewCharKey,
        item = {
            id         = itemID,
            name       = state.selected,
            profession = state.profName,
        },
        quantity          = qty,
        matResponsibility = matVal,
        note              = note,
    })

    if not order then
        print("|cff00ccffProfessionBuddy:|r Could not create order: " .. tostring(err))
        return
    end

    -- Phase 1: tell the crafter about the new order.
    if addon.Comm then addon.Comm:SendOrderNew(order) end

    local crafterShort = addon:ShortName(state._viewCharKey)
    print(string.format("|cff00ccffProfessionBuddy:|r Order requested: %dx %s from %s.",
        qty, state.selected, crafterShort))

    -- Refresh the Orders queue if it's built/open
    if addon.OrdersPanel and addon.OrdersPanel.Refresh then
        addon.OrdersPanel:Refresh()
    end

    -- Reset for the next order
    self.composerQty:SetText("1")
    self.composerNote:SetText("")
    self.composerNote:ClearFocus()
    self.composerQty:ClearFocus()
end

----------------------------------------------------------------------
-- Craft: uses qty from the text field
----------------------------------------------------------------------
function TSF:DoCraft()
    local recipe = self:GetSelectedRecipe()
    if not recipe or not recipe.gameIndex then return end

    local qty = tonumber(self.qtyBox:GetText()) or 1
    if qty < 1 then qty = 1 end

    -- Cap to available
    local avail = recipe.numAvail or 0
    if avail > 0 and qty > avail then qty = avail end

    self.qtyBox:ClearFocus()
    self:StartCraft(recipe, qty)
end

----------------------------------------------------------------------
-- Craft Immediate: sets qty and starts crafting in one click
----------------------------------------------------------------------
function TSF:DoCraftImmediate(qty)
    local recipe = self:GetSelectedRecipe()
    if not recipe or not recipe.gameIndex then return end

    local avail = recipe.numAvail or 0
    if avail <= 0 then return end

    if qty == "all" then
        qty = avail
    else
        -- Cap to what we can actually make
        if qty > avail then qty = avail end
    end

    self.qtyBox:SetText(tostring(qty))
    self.qtyBox:ClearFocus()
    self:StartCraft(recipe, qty)
end

----------------------------------------------------------------------
-- Start the actual craft operation
----------------------------------------------------------------------
function TSF:StartCraft(recipe, qty)
    -- The Craft API (Enchanting, and pet training) has no batch: DoCraft casts
    -- once and cannot be chained on this client, whether the craft produces an
    -- item (rod, prismatic shard) or applies an enchant. So every craft-window
    -- recipe is a single craft; only DoTradeSkill professions batch a quantity.
    if state.isCraftWindow or not recipe.itemID or recipe.itemID == 0 then qty = 1 end

    if state.isCraftWindow then
        self:BeginCraftTracking(recipe.name, 1, recipe.gameIndex)
        addon.Source:Craft(recipe.gameIndex, 1, true)
    elseif (not recipe.itemID or recipe.itemID == 0) and self:CraftOnEnchantTarget(recipe) then
        return
    else
        self:BeginCraftTracking(recipe.name, qty, nil, recipe.spellID)
        addon.Source:Craft(recipe.gameIndex, qty, false)
    end
end

----------------------------------------------------------------------
-- Enchant target (2.2.4, rokartm's CurseForge request; WoW: Forever)
-- self.enchantTarget = { guid, link }: stays picked across recipes and
-- shows on every enchant that can take it. The game's own window clears
-- its slot on each recipe change; keeping it is m4ru's call (11-26).
-- The "replace this enchant?" prompt is the player's to answer once per
-- target (self._askGuid -> self._replaceOK, set only by a click on the
-- prompt's Yes button; a No stands); after that PB answers Yes
-- itself, but only to the one prompt that follows its own Craft onto
-- that target (self._enchantPending, cleared by the first prompt), and
-- only when the enchant goes over itself: a different enchant on the
-- item is always the player's to replace (Kluga and NotDave, 12-05).
-- All of that only while Leveling mode is ticked; off, PB answers none.
----------------------------------------------------------------------
local ENCHANT_PENDING_S = 5     -- how long after Craft a prompt counts as ours
local ENCHANT_MENU_MAX  = 25    -- rows in the target menu

local function PBPrint(msg)
    print("|cff00ccffProfessionBuddy:|r " .. msg)
end

-- Leveling mode, the box under Craft: off, PB answers no replace prompt
function TSF:LevelingModeOn()
    return addon.db and addon.db.settings and addon.db.settings.enchantLevelingMode == true or false
end

-- The target, when this recipe can take it; nil otherwise
function TSF:FittingEnchantTarget(recipe)
    local t = self.enchantTarget
    if not (t and recipe and recipe.gameIndex) then return nil end
    for _, guid in ipairs(addon.Source:EnchantTargets(recipe.gameIndex)) do
        if guid == t.guid then return t end
    end
    return nil
end

function TSF:SetEnchantTarget(guid)
    if guid then
        local link = addon.Source:TargetInfo(guid)
        self.enchantTarget = { guid = guid, link = link }
    else
        self.enchantTarget = nil
    end
    -- a new target gets its own "replace this enchant?" answer
    self._replaceOK, self._askGuid, self._enchantPending = nil, nil, nil
    self:UpdateCraftBar()
end

-- Clears a target that left your bags and gear, and says why. True if it did.
function TSF:DropGoneEnchantTarget()
    local t = self.enchantTarget
    if not t or addon.Source:TargetInInventory(t.guid) then return false end
    PBPrint((t.link or "Your enchant target") .. " is no longer in your bags or gear, so the enchant target is cleared.")
    self:SetEnchantTarget(nil)
    return true
end

-- Shows or hides the slot and its label for the selected recipe
function TSF:ShowEnchantSlot(recipe)
    local slot, label, lvl = self.enchantSlot, self.enchantLabel, self.levelingCB
    if not slot then return end
    if not recipe then
        slot:Hide()
        label:Hide()
        lvl:Hide()
        return
    end
    lvl:SetChecked(self:LevelingModeOn())
    lvl:Show()
    local t = self.enchantTarget
    local fit = self:FittingEnchantTarget(recipe)
    local icon
    if t then
        local _, ic, worn = addon.Source:TargetInfo(t.guid)
        icon = ic
        if fit then
            label:SetText((t.link or "?") .. "\n" .. (worn and "(equipped)" or "(bags)"))
        else
            label:SetText((t.link or "?") .. "\n|cffff2020can't take this enchant|r")
        end
    else
        label:SetText("|cff9d9d9dNo target picked|r")
    end
    if icon then
        slot.icon:SetTexture(icon)
        slot.icon:SetDesaturated(not fit)
        slot.icon:Show()
    else
        slot.icon:Hide()
    end
    -- A red border when the item can't take it: grey alone did not show on
    -- icons that are grey already (TEST-g, m4ru 11-26).
    if t and not fit then
        Theme:BorderColor(slot, "enchantTargetBad")
    else
        Theme:BorderColor(slot, "input")
    end
    slot:Show()
    label:Show()
end

-- Left-click on the slot: the items this enchant can go on, worn first
function TSF:ShowEnchantTargetMenu(anchorBtn)
    local recipe = self:GetSelectedRecipe()
    if not (recipe and recipe.gameIndex) then return end
    local m = self._targetMenu
    if not m then
        m = CreateFrame("Frame", "ProfBuddyEnchantTargetMenu", UIParent, "BackdropTemplate")
        m:SetFrameStrata("FULLSCREEN_DIALOG")
        Theme:SetBackdrop(m, "menu")
        Theme:BackdropColor(m, "menu")
        Theme:BorderColor(m, "menu")
        m:EnableMouse(true)
        m:SetClampedToScreen(true)
        m:Hide()
        m.title = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        m.title:SetPoint("TOPLEFT", 8, -7)
        m.title:SetTextColor(1, 0.82, 0)
        m.title:SetText("Enchant target")
        m.buttons = {}
        local catcher = CreateFrame("Button", nil, UIParent)
        catcher:SetAllPoints(UIParent)
        catcher:SetFrameStrata("DIALOG")
        catcher:RegisterForClicks("AnyUp")
        catcher:Hide()
        catcher:SetScript("OnClick", function() m:Hide() end)
        m:SetScript("OnShow", function() catcher:Show() end)
        m:SetScript("OnHide", function() catcher:Hide() end)
        table.insert(UISpecialFrames, "ProfBuddyEnchantTargetMenu")
        self._targetMenu = m
    end

    local items = {}
    for _, guid in ipairs(addon.Source:EnchantTargets(recipe.gameIndex)) do
        local link, icon, worn = addon.Source:TargetInfo(guid)
        if link then
            local name = link:match("%[(.-)%]") or link
            items[#items + 1] = { guid = guid, link = link, icon = icon, worn = worn, name = name }
        end
    end
    table.sort(items, function(a, b)
        if a.worn ~= b.worn then return a.worn and true or false end
        return a.name < b.name
    end)
    local shown = math.min(#items, ENCHANT_MENU_MAX)

    local ROW_H = 18
    local rows = math.max(shown, 1)
    for i = 1, rows do
        local b = m.buttons[i]
        if not b then
            b = CreateFrame("Button", nil, m)
            b:SetHeight(ROW_H)
            local hl = b:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            Theme:Fill(hl, "menuHover")
            b.icon = b:CreateTexture(nil, "ARTWORK")
            b.icon:SetSize(14, 14)
            b.icon:SetPoint("LEFT", 6, 0)
            b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            b.text:SetPoint("LEFT", 24, 0)
            b.text:SetPoint("RIGHT", -6, 0)
            b.text:SetJustifyH("LEFT")
            b:SetPoint("TOPLEFT", m, "TOPLEFT", 4, -24 - (i - 1) * ROW_H)
            b:SetPoint("RIGHT", m, "RIGHT", -4, 0)
            m.buttons[i] = b
        end
        local it = items[i]
        if it then
            b.icon:SetTexture(it.icon)
            b.icon:Show()
            b.text:SetText(it.link .. (it.worn and " |cff9d9d9d(equipped)|r" or ""))
            b:Enable()
            b:SetScript("OnClick", function()
                m:Hide()
                TSF:SetEnchantTarget(it.guid)
            end)
        else
            b.icon:Hide()
            b.text:SetText("|cff9d9d9dNothing in your bags or gear can take this enchant|r")
            b:Disable()
            b:SetScript("OnClick", nil)
        end
        b:Show()
    end
    for i = rows + 1, #m.buttons do m.buttons[i]:Hide() end
    m:SetWidth(280)
    m:SetHeight(24 + rows * ROW_H + 8)
    m:ClearAllPoints()
    if addon.UI and addon.UI.MatchScale then addon.UI:MatchScale(m, anchorBtn) end
    m:SetPoint("BOTTOMRIGHT", anchorBtn, "TOPRIGHT", 0, 2)
    m:Show()
end

-- Craft onto the picked target. False when there is none to use, so the
-- enchant goes on the cursor as before.
function TSF:CraftOnEnchantTarget(recipe)
    if not (addon.Source.ENCHANT_TARGET and self.enchantTarget) then return false end
    -- gone since the last bag or gear event: say so and cast nothing
    if self:DropGoneEnchantTarget() then return true end
    local t = self:FittingEnchantTarget(recipe)
    if not t then return false end
    self:BeginCraftTracking(recipe.name, 1, nil, recipe.spellID)
    self._enchantPending = { guid = t.guid, untilT = GetTime() + ENCHANT_PENDING_S }
    if not addon.Source:CraftEnchantOn(recipe.gameIndex, t.guid) then
        self._enchantPending = nil
    end
    return true
end

-- The game asks before an enchant replaces another one
function TSF:OnReplaceEnchantPrompt(existing, replacement)
    self:HookReplaceYes()
    -- each prompt gets its own answer: a No leaves _askGuid set, so a later
    -- prompt PB did not cause must not let its Yes approve the target. The
    -- game can send the event twice in one frame (m4ru's trace, 11-29); the
    -- copy is the same prompt, so it keeps the ask.
    if self._askGuid and self._askAt ~= GetTime() then self._askGuid = nil end
    local p, t = self._enchantPending, self.enchantTarget
    -- one prompt per Craft press: the cap does not depend on reading
    -- anything back from the game
    self._enchantPending = nil
    if not (p and t and p.guid == t.guid and GetTime() <= p.untilT) then return end
    -- the same enchant over itself, as when leveling on one item; the game
    -- names both, so any other enchant there stays the player's call
    local same = type(existing) == "string" and existing ~= "" and existing == replacement
    if self._replaceOK == t.guid and same and self:LevelingModeOn() then
        addon.Source:ConfirmReplaceEnchant()
        StaticPopup_Hide(addon.Source.REPLACE_POPUP)
        C_Timer.After(0, function() StaticPopup_Hide(addon.Source.REPLACE_POPUP) end)
        PBPrint("Replaced " .. tostring(existing) .. " with " .. tostring(replacement)
            .. " on " .. (t.link or "your enchant target") .. ".")
    else
        -- the player answers this one; a Yes covers this target's
        -- same-enchant prompts from now on
        self._askGuid, self._askAt = t.guid, GetTime()
    end
end

-- Hooks the Yes button of the game's prompt once; the dialog may not be
-- defined yet when the events register, so each prompt tries again.
function TSF:HookReplaceYes()
    if self._yesHooked then return end
    self._yesHooked = addon.Source:OnReplaceConfirmed(function() self:OnReplaceYes() end)
end

-- The player clicked Yes in the game's prompt
function TSF:OnReplaceYes()
    local t = self.enchantTarget
    if self._askGuid and t and self._askGuid == t.guid then
        self._replaceOK = t.guid
    end
    self._askGuid = nil
end

function TSF:RegisterEnchantTargetEvents()
    if self._enchantEventsRegistered or not addon.Source.ENCHANT_TARGET then return end
    self._enchantEventsRegistered = true
    addon:RegisterEvent(addon.Source.REPLACE_EVENT, function(_, existing, replacement)
        self:OnReplaceEnchantPrompt(existing, replacement)
    end)
    self:HookReplaceYes()
    -- gone: cleared; still here: redraw, since equipping it from the bags
    -- turns (bags) into (equipped)
    local function gone()
        if self:DropGoneEnchantTarget() then return end
        if self.enchantTarget and self.enchantSlot:IsShown() then
            self:ShowEnchantSlot(self:GetSelectedRecipe())
        end
    end
    addon:RegisterEvent("BAG_UPDATE_DELAYED", gone)
    addon:RegisterEvent("PLAYER_EQUIPMENT_CHANGED", gone)
end

----------------------------------------------------------------------
-- Bottom bar
----------------------------------------------------------------------
function TSF:BuildBottomBar(parent)
    -- The bar spans the window's inner area: Blizzard's InsetBg
    -- (BasicFrameTemplateWithInset, Blizzard_UIPanelTemplates), which sits 4
    -- px from the window's left edge and 6 from its right, less 3 px for the
    -- inner border (its corners are 6 x 6). Its text and button keep the
    -- places they had on the old 10-px-inset bar.
    local inner = parent.InsetBg or parent
    local bar = CreateFrame("Frame", nil, parent)
    bar:SetHeight(22)
    bar:SetPoint("BOTTOMLEFT", inner, "BOTTOMLEFT", 3, 2)
    bar:SetPoint("BOTTOMRIGHT", inner, "BOTTOMRIGHT", -3, 2)

    local barBg = bar:CreateTexture(nil, "BACKGROUND")
    barBg:SetAllPoints()
    Theme:Fill(barBg, "bottomBar")

    local summary = bar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    summary:SetPoint("LEFT", 11, 0)
    self.summaryText = summary

    -- Material Calculator toggle button (right side of bottom bar); its
    -- highlight stays on while the calculator is open (UpdateCalcBtnState)
    local calcBtn = self:NewBarButton(bar, 120, "Material Calculator")
    calcBtn:SetPoint("RIGHT", Theme:IsClassic() and -3 or -5, 0)
    calcBtn:SetScript("OnClick", function()
        self:ToggleCalcPanel()
        self:UpdateCalcBtnState()
    end)
    self.calcBtn = calcBtn

    -- Scan list (2.2.11, Avo): auction prices for every recipe the list
    -- shows, while the auction house is open (UpdateScanButtons)
    local scanBtn = self:NewBarButton(bar, 84, "Scan list")
    scanBtn:SetPoint("RIGHT", calcBtn, "LEFT", -4, 0)
    scanBtn:SetScript("OnClick", function()
        local shown = {}
        for _, r in ipairs(state.recipes or {}) do
            if not r.isHeader then shown[#shown + 1] = r end
        end
        addon.AuctionPrices:ScanRecipes(shown, state.profName)
    end)
    scanBtn:HookScript("OnEnter", function(btn)
        self:ScanTooltip(btn, "Scan list", "Search the auction house for the items and materials of every recipe the list shows, and the materials of any part your characters can craft. Filters and closed groups leave recipes out. It asks before it starts.")
    end)
    scanBtn:HookScript("OnLeave", function() GameTooltip:Hide() end)
    scanBtn:Hide()
    self.scanListBtn = scanBtn
    self.bottomBar = bar
end

-- A bottom bar button. Classic: Blizzard's red button. Modern: PB's flat
-- one, with its own hover color (kept off while _depressed).
function TSF:NewBarButton(bar, width, text)
    if Theme:IsClassic() then
        local btn = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
        btn:SetSize(width, 20)
        btn:SetText(text)
        btn:SetNormalFontObject(GameFontNormalSmall)
        btn:SetHighlightFontObject(GameFontHighlightSmall)
        btn:SetDisabledFontObject(GameFontDisableSmall)
        return btn
    end
    local btn = CreateFrame("Button", nil, bar)
    btn:SetSize(width, 18)

    local bg = btn:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    Theme:Fill(bg, "calcButton")
    btn.bg = bg

    local border = CreateFrame("Frame", nil, btn, "BackdropTemplate")
    border:SetAllPoints()
    border:EnableMouse(false)
    Theme:SetBackdrop(border, "calcButtonBorder")
    Theme:BorderColor(border, "calcButton")
    btn.border = border

    local label = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    label:SetPoint("CENTER")
    label:SetText(text)
    btn.label = label

    btn:SetScript("OnEnter", function(b)
        if not b._depressed then Theme:Fill(b.bg, "calcButtonHover") end
    end)
    btn:SetScript("OnLeave", function(b)
        if not b._depressed then Theme:Fill(b.bg, "calcButton") end
    end)
    return btn
end

function TSF:UpdateCalcBtnState()
    local btn = self.calcBtn
    if not btn then return end

    local isOpen = self.calcPanel and self.calcPanel:IsShown()
    btn._depressed = isOpen

    if Theme:IsClassic() then
        if isOpen then btn:LockHighlight() else btn:UnlockHighlight() end
        return
    end

    if isOpen then
        -- Depressed / active state
        Theme:Fill(btn.bg, "calcButtonActive")
        Theme:BorderColor(btn.border, "calcButtonActive")
        btn.label:SetTextColor(0.7, 0.85, 1)
    else
        -- Normal state
        Theme:Fill(btn.bg, "calcButton")
        Theme:BorderColor(btn.border, "calcButton")
        btn.label:SetTextColor(1, 0.82, 0)
    end
end

----------------------------------------------------------------------
-- Settings panel (full-window overlay, replaces main content)
----------------------------------------------------------------------
function TSF:BuildSettingsPanel(parent)
    -- Sit just below the title bar. The settings view hides the toolbar
    -- dropdowns behind its solid bg, so it doesn't need to clear them --
    -- the old -106 left a big empty gap up top AND squeezed the panel so
    -- tall left-column content overflowed past the bottom.
    local topOffset = -32

    local panel = CreateFrame("Frame", "ProfBuddySettingsPanel", parent)
    panel:SetPoint("TOPLEFT", 10, topOffset)
    panel:SetPoint("BOTTOMRIGHT", -10, 6)
    panel:EnableMouse(true)
    panel:Hide()

    -- Solid background so nothing bleeds through
    local bg = panel:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    Theme:Fill(bg, "settingsBackground")

    -- Title
    local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText("Settings")
    title:SetTextColor(1, 0.82, 0)

    -- Divider
    local divider = panel:CreateTexture(nil, "ARTWORK")
    divider:SetPoint("TOPLEFT", title, "BOTTOMLEFT", 0, -6)
    divider:SetPoint("RIGHT", panel, "RIGHT", -16, 0)
    divider:SetHeight(1)
    Theme:Fill(divider, "divider")

    local settings = addon.db.settings

    -- WoW: Forever (Knowledge.lua): which unlearned recipes the Missing list
    -- shows, and whether alts share what they saw. On the title line,
    -- because both columns below are full.
    if addon.Knowledge then
        local modeDD = CreateDropdown(panel, 200, { "Show everything", "Learn as you go" },
            "Show everything",
            function(val)
                addon.Knowledge:SetRecipeMode(val == "Learn as you go" and "seen" or "all")
            end,
            "Unlearned: ")
        modeDD:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -16, -12)
        local altsText = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        altsText:SetPoint("RIGHT", modeDD, "LEFT", -12, 0)
        altsText:SetText("Keep alts separate")
        altsText:SetTextColor(0.9, 0.9, 0.9)
        local altsCB = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
        altsCB:SetSize(24, 24)
        altsCB:SetPoint("RIGHT", altsText, "LEFT", -2, 0)
        altsCB:SetScript("OnClick", function(cb)
            settings.foreverAltsSeparate = cb:GetChecked() and true or false
            if TSF.scrollBar then TSF:RefreshRecipeList() end
        end)
        self.foreverModeDD, self.foreverAltsCB, self.foreverAltsText = modeDD, altsCB, altsText
        self:UpdateForeverSettings()
    end

    -- Checkbox factory (supports x offset for columns)
    local checkboxes = {}
    local COL_LEFT = 14
    local COL_RIGHT = 358

    -- Both columns scroll together inside one scroll frame; the title line
    -- above and the hint below stay put. The bar shows only when the
    -- columns are taller than the view, and Settings opens at the top.
    local SCROLL_TOP, SCROLL_BAR = -40, 28
    self._settingsBarW = SCROLL_BAR   -- for ApplyStripLayout
    local sf = CreateFrame("ScrollFrame", nil, panel, "UIPanelScrollFrameTemplate")
    sf.scrollBarHideable = true
    sf:SetPoint("TOPLEFT", 0, SCROLL_TOP)
    sf:SetPoint("BOTTOMRIGHT", -SCROLL_BAR, 30)
    local content = CreateFrame("Frame", nil, sf)
    content:SetSize(FRAME_W - 20 - SCROLL_BAR, 1)
    sf:SetScrollChild(content)
    -- an open dropdown list would stay behind while its button scrolls away
    sf:HookScript("OnVerticalScroll", function() CloseAllDropdowns() end)
    self.settingsScroll = sf

    local function MakeCheckbox(label, settingKey, y, xOff)
        local cb = CreateFrame("CheckButton", nil, content, "UICheckButtonTemplate")
        cb:SetSize(24, 24)
        cb:SetPoint("TOPLEFT", xOff or COL_LEFT, y)
        cb:SetChecked(settings[settingKey])
        cb.settingKey = settingKey

        local text = cb:CreateFontString(nil, "OVERLAY", "GameFontNormal")
        text:SetPoint("LEFT", cb, "RIGHT", 4, 0)
        text:SetText(label)
        text:SetTextColor(0.9, 0.9, 0.9)

        cb:SetScript("OnClick", function(self)
            settings[self.settingKey] = self:GetChecked()
        end)

        table.insert(checkboxes, cb)
        return cb
    end

    -- ════════════════════════════════════════════════════════════
    -- LEFT COLUMN
    -- ════════════════════════════════════════════════════════════
    local yLeft = -46 - SCROLL_TOP      -- the old panel offset, now inside the scroll frame

    local replCB = MakeCheckbox("Replace default profession window", "replaceTradeSkill", yLeft)
    yLeft = yLeft - 24
    -- Only matters while Replace is off, so greyed while it is on.
    local besideCB = MakeCheckbox("Open ProfessionBuddy beside Blizzard's window", "openBesideBlizzard",
        yLeft, COL_LEFT + 20)
    local function UpdateBesideCB()
        if settings.replaceTradeSkill ~= false then
            besideCB:Disable(); besideCB:SetAlpha(0.4)
        else
            besideCB:Enable(); besideCB:SetAlpha(1)
        end
    end
    replCB:SetScript("OnClick", function(self)
        local on = self:GetChecked() and true or false
        settings.replaceTradeSkill = on
        UpdateBesideCB()
        if on then
            TSF:SuppressDefaultFrames()
        else
            TSF:OfferReplaceReload()
        end
    end)
    besideCB:SetScript("OnClick", function(self)
        settings.openBesideBlizzard = self:GetChecked() and true or false
    end)
    UpdateBesideCB()
    self.replaceCB, self.besideCB = replCB, besideCB
    yLeft = yLeft - 30
    local rememberCB = MakeCheckbox("Remember window state between opens", "rememberWindowState", yLeft)
    yLeft = yLeft - 30
    -- TEST-c: kept across a /reload or logout too, with window positions;
    -- gray while Remember is off (decision D4)
    local keepCB = MakeCheckbox("Keep after a reload or logout", "keepWindowState", yLeft, COL_LEFT + 20)
    local function UpdateKeepCB()
        local on = settings.rememberWindowState ~= false
        keepCB:SetChecked(settings.keepWindowState ~= false)
        if on then keepCB:Enable(); keepCB:SetAlpha(1) else keepCB:Disable(); keepCB:SetAlpha(0.4) end
    end
    rememberCB:SetScript("OnClick", function(cb)
        settings.rememberWindowState = cb:GetChecked() and true or false
        UpdateKeepCB()
    end)
    keepCB:SetScript("OnClick", function(cb)
        settings.keepWindowState = cb:GetChecked() and true or false
    end)
    UpdateKeepCB()
    self.rememberCB, self.keepCB = rememberCB, keepCB
    yLeft = yLeft - 30
    -- 2.2.8 (m4ru 12-08): this character's window positions and saved
    -- filters back to the start, after a Yes/No (UI:ResetWindowLayout)
    local layoutBtn = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
    layoutBtn:SetSize(150, 22)
    layoutBtn:SetPoint("TOPLEFT", COL_LEFT + 24, yLeft)
    layoutBtn:SetText("Reset window layout")
    layoutBtn:SetScript("OnClick", function() addon.UI:ConfirmLayoutReset() end)
    layoutBtn:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
        GameTooltip:SetText("Reset window layout")
        GameTooltip:AddLine("Moves this character's ProfessionBuddy windows back to the middle of the screen and clears the filters, sorts and searches it saved on every tab. Your other characters and settings stay as they are.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    layoutBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.layoutResetBtn = layoutBtn
    yLeft = yLeft - 30
    -- 2.2.5 (Kluga): off, PB's windows sit on the normal layer and the one
    -- you click comes to the front; on, they stay above most other windows
    -- (UI:ApplyWindowLayers in Main.lua)
    local onTopCB = MakeCheckbox("Keep ProfessionBuddy on top", "keepOnTop", yLeft)
    onTopCB:SetScript("OnClick", function(cb)
        settings.keepOnTop = cb:GetChecked() and true or false
        addon.UI:ApplyWindowLayers()
    end)
    self.onTopCB = onTopCB
    yLeft = yLeft - 30
    local allProfCB = MakeCheckbox("Show all professions in tabs", "showAllProfessions", yLeft)
    allProfCB:SetScript("OnClick", function(self)
        settings.showAllProfessions = self:GetChecked()
        TSF:UpdateProfessionTabs()
    end)
    yLeft = yLeft - 30
    -- 2.2.0, GitHub #12: the recipe panel's Item info box (the heading folds
    -- it too); off, its tool lines sit under the price line
    local itemInfoCB = MakeCheckbox("Show Item info", "showItemInfo", yLeft)
    itemInfoCB:SetScript("OnClick", function(cb)
        settings.showItemInfo = cb:GetChecked() and true or false
    end)
    self.itemInfoCB = itemInfoCB
    yLeft = yLeft - 30
    -- 2.2.0 (Lucido, Kluga): the craft strip's two bars, each on its own;
    -- with both off no strip shows (TSF:UpdateCraftStrip)
    local castCB = MakeCheckbox("Current cast bar while crafting", "craftBarCast", yLeft)
    castCB:SetScript("OnClick", function(cb)
        settings.craftBarCast = cb:GetChecked() and true or false
        TSF:UpdateCraftStrip()
    end)
    yLeft = yLeft - 30
    local batchCB = MakeCheckbox("Whole batch bar, with time left", "craftBarBatch", yLeft)
    batchCB:SetScript("OnClick", function(cb)
        settings.craftBarBatch = cb:GetChecked() and true or false
        TSF:UpdateCraftStrip()
    end)
    self.craftCastCB, self.craftBatchCB = castCB, batchCB
    yLeft = yLeft - 30

    -- Recipe-level faction filter. Sits in the general group, not under the
    -- tooltip or alt headings, because it governs BOTH the recipe browser and
    -- the "Used in" tooltip. Distinct from "Show opposite faction alts", which
    -- is about characters, not about which recipes exist for your side.
    -- On WoW: Forever every recipe serves both factions, so the setting hides
    -- the other faction's trainers and vendors on the Source line instead
    -- (Knowledge.lua); the label says so there
    local factionCB = MakeCheckbox(addon.Knowledge and "Hide opposite-faction trainers and vendors"
        or "Hide opposite-faction recipes", "hideOppositeFactionRecipes", yLeft)
    factionCB:SetScript("OnClick", function(self)
        settings.hideOppositeFactionRecipes = self:GetChecked()
        -- Re-filter an open browser immediately. Guarded: RefreshRecipeList
        -- touches self.scrollBar, and the settings panel can be shown before
        -- the recipe list has ever been built. The tooltip needs no refresh,
        -- it reads the setting on the next hover.
        if TSF.scrollBar then TSF:RefreshRecipeList() end
    end)
    yLeft = yLeft - 30

    -- UI/Launcher.lua: the minimap button lives in LibDBIcon's own table
    -- (settings.minimapIcon.hide), so this box reads and writes through the
    -- Launcher instead of a plain setting key.
    local minimapCB = MakeCheckbox("Show minimap button", "minimapShownBox", yLeft)
    minimapCB:SetScript("OnClick", function(cb)
        if addon.Launcher then addon.Launcher:SetMinimapShown(cb:GetChecked() and true or false) end
    end)
    local function SyncMinimapCB()
        minimapCB:SetChecked(not addon.Launcher or addon.Launcher:IsMinimapShown())
    end
    SyncMinimapCB()
    self.minimapCB = minimapCB
    yLeft = yLeft - 30

    -- Colorblind markers: [+++]/[++]/[+] before recipe names, " low" in a
    -- missing recipe's learn tag, and the same on gather tooltips
    -- (addon:ColorblindMarkers in Core.lua). Auto follows the game's own
    -- Colorblind Mode check box.
    local CB_LABELS = { auto = "Auto (game setting)", on = "On", off = "Off" }
    local CB_ORDER = { "auto", "on", "off" }
    local cbOpts = {}
    for i, k in ipairs(CB_ORDER) do cbOpts[i] = CB_LABELS[k] end
    local colorblindDD = CreateDropdown(content, 322, cbOpts,
        CB_LABELS[settings.colorblindMarkers] or CB_LABELS.auto,
        function(val)
            for k, label in pairs(CB_LABELS) do
                if label == val then settings.colorblindMarkers = k end
            end
            -- Guarded like the faction box: the list may not exist yet.
            if TSF.scrollBar then TSF:RefreshRecipeList() end
        end,
        "Colorblind markers: ")
    colorblindDD:SetPoint("TOPLEFT", content, "TOPLEFT", COL_LEFT + 4, yLeft)
    self.colorblindDD = colorblindDD
    local function SyncColorblindDD()
        colorblindDD:SetValue(CB_LABELS[settings.colorblindMarkers] or CB_LABELS.auto)
    end
    SyncColorblindDD()
    yLeft = yLeft - 34

    -- Window style (UI/Theme.lua). The windows are built once per session,
    -- so a new style applies after a reload; changing it offers one.
    local WS_LABELS, WS_ORDER = Theme.LOOK_LABELS, Theme.LOOK_ORDER
    local wsOpts = {}
    for i, k in ipairs(WS_ORDER) do wsOpts[i] = WS_LABELS[k] end
    local styleDD = CreateDropdown(content, 322, wsOpts,
        WS_LABELS[settings.windowStyle] or WS_LABELS.modern,
        function(val)
            for k, label in pairs(WS_LABELS) do
                if label == val and settings.windowStyle ~= k then
                    settings.windowStyle = k
                    Theme:OfferReload()
                end
            end
        end,
        "Window style: ")
    styleDD:SetPoint("TOPLEFT", content, "TOPLEFT", COL_LEFT + 4, yLeft)
    -- WoW: Forever has no look of its own yet (ui-themes phase 3), so Match
    -- the game shows there but cannot be picked.
    if addon.Source.flavor == "forever" then
        styleDD:SetOptionDisabled(WS_LABELS.game, Theme.GAME_LOOK_NOTE)
    end
    self.windowStyleDD = styleDD
    yLeft = yLeft - 34

    -- ── Alt Information section ────────────────────────────────
    local altHeader = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    altHeader:SetPoint("TOPLEFT", COL_LEFT, yLeft)
    altHeader:SetText("Alt information")
    altHeader:SetTextColor(1, 0.82, 0)
    yLeft = yLeft - 20

    yLeft = yLeft - 6

    MakeCheckbox("Show in detail panel", "showAltInDetail", yLeft)
    yLeft = yLeft - 26
    MakeCheckbox("Show in tooltips", "showAltInTooltips", yLeft)
    yLeft = yLeft - 26
    MakeCheckbox("Include in material calculator", "includeAltsInCalc", yLeft)
    yLeft = yLeft - 26
    MakeCheckbox("Show opposite-faction alts", "showCrossFactionAlts", yLeft)
    yLeft = yLeft - 28   -- the 24 px check box and 4 px, matching the top


    -- ── Friend Data section ──────────────────────────────────
    yLeft = yLeft - 20

    local friendHeader = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    friendHeader:SetPoint("TOPLEFT", COL_LEFT, yLeft)
    friendHeader:SetText("Friend data")
    friendHeader:SetTextColor(1, 0.82, 0)
    yLeft = yLeft - 20

    yLeft = yLeft - 6

    MakeCheckbox("Show in detail panel", "showRemoteInDetail", yLeft)
    yLeft = yLeft - 26
    MakeCheckbox("Show in tooltips", "showRemoteInTooltips", yLeft)
    yLeft = yLeft - 26
    MakeCheckbox("Include in material calculator", "includeRemoteInCalc", yLeft)
    yLeft = yLeft - 26
    -- No raid / battleground auto-add: nothing ever read that setting, and
    -- auto-trusting strangers from a battleground contradicts the contact
    -- model the sync trust tiers are built on.
    MakeCheckbox("Auto-add party members", "autoAddParty", yLeft)
    yLeft = yLeft - 26
    -- Friends and guildmates of the other faction (addon:ShowsFaction): off
    -- hides them everywhere, Friends tab included. Their data stays.
    local crossFriendsCB = MakeCheckbox("Show opposite-faction friends", "showCrossFactionFriends", yLeft)
    crossFriendsCB:SetScript("OnClick", function(self)
        settings.showCrossFactionFriends = self:GetChecked() and true or false
        if addon.FriendsPanel and addon.FriendsPanel.Refresh then addon.FriendsPanel:Refresh() end
    end)
    TSF.crossFriendsCB = crossFriendsCB
    yLeft = yLeft - 26
    -- TEST-c G2: ask online guildmates for their recipes in the background
    local guildFillCB = MakeCheckbox("Keep guildmates' recipes up to date", "guildKeepRecipes", yLeft)
    guildFillCB:SetScript("OnClick", function(self)
        settings.guildKeepRecipes = self:GetChecked() and true or false
        if settings.guildKeepRecipes and addon.GuildPanel and addon.GuildPanel.ScheduleFill then
            addon.GuildPanel:ScheduleFill()
        end
    end)
    TSF.guildFillCB = guildFillCB
    yLeft = yLeft - 30
    -- 2.2.6: friends' and guildmates' cooldowns synced longer ago than this
    -- show gray in the Cooldowns tab (UI/CooldownsPanel.lua)
    local CD_STALE_ORDER = { 1, 3, 7 }
    local cdStaleOpts = {}
    for i, d in ipairs(CD_STALE_ORDER) do cdStaleOpts[i] = d .. (d == 1 and " day" or " days") end
    local cdStale = tonumber(settings.cooldownStaleDays) or 3
    local cdStaleDD = CreateDropdown(content, 322, cdStaleOpts, cdStale .. (cdStale == 1 and " day" or " days"),
        function(val)
            settings.cooldownStaleDays = tonumber(val:match("^(%d+)")) or 3
            local CDP = addon.CooldownsPanel
            if CDP and CDP.parent then CDP:Repaint() end
        end,
        "Cooldowns turn gray after: ")
    cdStaleDD:SetPoint("TOPLEFT", content, "TOPLEFT", COL_LEFT + 4, yLeft)
    self.cooldownStaleDD = cdStaleDD
    yLeft = yLeft - 30
    -- 2.2.7: cooldown-ready alerts (UI/CooldownsPanel.lua CheckAlerts):
    -- for whom, how, and the summary at login
    local CDPa = addon.CooldownsPanel
    local alertForLabel = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    alertForLabel:SetPoint("TOPLEFT", COL_LEFT + 4, yLeft)
    alertForLabel:SetText("Alert when a cooldown is ready for:")
    alertForLabel:SetTextColor(0.9, 0.9, 0.9)
    yLeft = yLeft - 18
    local alertForOpts = {}
    for i, k in ipairs(CDPa.ALERT_FOR_ORDER) do alertForOpts[i] = CDPa.ALERT_FOR_LABELS[k] end
    local alertForDD = CreateDropdown(content, 322, alertForOpts,
        CDPa.ALERT_FOR_LABELS[settings.cooldownAlertFor] or CDPa.ALERT_FOR_LABELS.alts,
        function(val)
            for k, label in pairs(CDPa.ALERT_FOR_LABELS) do
                if label == val then settings.cooldownAlertFor = k end
            end
        end)
    alertForDD:SetPoint("TOPLEFT", content, "TOPLEFT", COL_LEFT + 4, yLeft)
    self.cooldownAlertForDD = alertForDD
    yLeft = yLeft - 28
    local alertWithLabel = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    alertWithLabel:SetPoint("TOPLEFT", COL_LEFT + 4, yLeft)
    alertWithLabel:SetText("Alert with:")
    alertWithLabel:SetTextColor(0.9, 0.9, 0.9)
    yLeft = yLeft - 18
    -- two on a row, like the order notifications
    self.cooldownAlertChatCB = MakeCheckbox("Chat line", "cooldownAlertChat", yLeft)
    self.cooldownAlertSoundCB = MakeCheckbox("Sound", "cooldownAlertSound", yLeft, COL_LEFT + 170)
    yLeft = yLeft - 26
    -- One or the other: the game puts both at the top center, overlapping
    local onScreenOpts = {}
    for i, k in ipairs(CDPa.ON_SCREEN_ORDER) do onScreenOpts[i] = CDPa.ON_SCREEN_LABELS[k] end
    local onScreenDD = CreateDropdown(content, 322, onScreenOpts,
        CDPa.ON_SCREEN_LABELS[settings.cooldownAlertOnScreen] or CDPa.ON_SCREEN_LABELS.none,
        function(val)
            for k, label in pairs(CDPa.ON_SCREEN_LABELS) do
                if label == val then settings.cooldownAlertOnScreen = k end
            end
        end,
        "On screen: ")
    onScreenDD:SetPoint("TOPLEFT", content, "TOPLEFT", COL_LEFT + 4, yLeft)
    self.cooldownAlertOnScreenDD = onScreenDD
    yLeft = yLeft - 30
    self.cooldownAlertSummaryCB = MakeCheckbox("Summary of ready cooldowns at login", "cooldownAlertSummary", yLeft)
    yLeft = yLeft - 28   -- the 24 px check box and 4 px, matching the top



    -- ════════════════════════════════════════════════════════════
    -- RIGHT COLUMN
    -- ════════════════════════════════════════════════════════════
    local yRight = -46 - SCROLL_TOP

    -- ── Item Tooltips section ──────────────────────────────────
    local sectionHeader = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    sectionHeader:SetPoint("TOPLEFT", COL_RIGHT, yRight)
    sectionHeader:SetText("Item tooltips")
    sectionHeader:SetTextColor(1, 0.82, 0)
    yRight = yRight - 20

    yRight = yRight - 6

    local usedInCB = MakeCheckbox("Show recipes used in", "tooltipShowUsedIn", yRight, COL_RIGHT)
    yRight = yRight - 26

    -- Sub-option: colored skill-up range on each "Used in" line. Great info but
    -- busy for some, so it's toggleable (default on). Indented; greys out when
    -- the parent "Show recipes used in" is off (handled in UpdateTooltipGroup).
    local skillRangeCB = MakeCheckbox("Show skill-up range", "tooltipShowSkillRange", yRight, COL_RIGHT + 20)
    yRight = yRight - 30

    -- Slider width for right column
    local SLIDER_W = 290

    -- Slider 1: your professions (1-15 numeric, 16 = "All")
    local ownLabel = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    ownLabel:SetPoint("TOPLEFT", COL_RIGHT + 24, yRight)
    ownLabel:SetTextColor(0.9, 0.9, 0.9)

    local ownSlider = CreateFrame("Slider", nil, content, "OptionsSliderTemplate")
    ownSlider:SetSize(SLIDER_W, 16)
    ownSlider:SetPoint("TOPLEFT", COL_RIGHT + 24, yRight - 18)
    ownSlider:SetMinMaxValues(0, 16)
    ownSlider:SetValueStep(1)
    ownSlider:SetObeyStepOnDrag(true)
    ownSlider:SetValue(settings.tooltipMaxOwn or 16)
    ownSlider.Low:SetText("0")
    ownSlider.High:SetText("All")
    ownSlider.Text:SetText("")
    yRight = yRight - 44

    -- Slider 2: alt professions (1-15 numeric, 16 = "All")
    local altLabel = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    altLabel:SetPoint("TOPLEFT", COL_RIGHT + 24, yRight)
    altLabel:SetTextColor(0.9, 0.9, 0.9)

    local altSlider = CreateFrame("Slider", nil, content, "OptionsSliderTemplate")
    altSlider:SetSize(SLIDER_W, 16)
    altSlider:SetPoint("TOPLEFT", COL_RIGHT + 24, yRight - 18)
    altSlider:SetMinMaxValues(0, 16)
    altSlider:SetValueStep(1)
    altSlider:SetObeyStepOnDrag(true)
    altSlider:SetValue(settings.tooltipMaxAlt or 16)
    altSlider.Low:SetText("0")
    altSlider.High:SetText("All")
    altSlider.Text:SetText("")
    yRight = yRight - 44

    -- Slider 3: other professions (1-20)
    local otherLabel = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    otherLabel:SetPoint("TOPLEFT", COL_RIGHT + 24, yRight)
    otherLabel:SetTextColor(0.9, 0.9, 0.9)

    local otherSlider = CreateFrame("Slider", nil, content, "OptionsSliderTemplate")
    otherSlider:SetSize(SLIDER_W, 16)
    otherSlider:SetPoint("TOPLEFT", COL_RIGHT + 24, yRight - 18)
    otherSlider:SetMinMaxValues(0, 20)
    otherSlider:SetValueStep(1)
    otherSlider:SetObeyStepOnDrag(true)
    otherSlider:SetValue(settings.tooltipMaxOther or 5)
    otherSlider.Low:SetText("0")
    otherSlider.High:SetText("20")
    otherSlider.Text:SetText("")
    yRight = yRight - 44

    -- Slider 4: "Held by" lines (1-20, 21 = "All"). Not part of Used in, so
    -- it stays live when Used in is off; the Show in tooltips boxes turn
    -- the section itself off.
    local heldLabel = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    heldLabel:SetPoint("TOPLEFT", COL_RIGHT + 24, yRight)
    heldLabel:SetTextColor(0.9, 0.9, 0.9)

    local heldSlider = CreateFrame("Slider", nil, content, "OptionsSliderTemplate")
    heldSlider:SetSize(SLIDER_W, 16)
    heldSlider:SetPoint("TOPLEFT", COL_RIGHT + 24, yRight - 18)
    heldSlider:SetMinMaxValues(1, 21)
    heldSlider:SetValueStep(1)
    heldSlider:SetObeyStepOnDrag(true)
    heldSlider:SetValue(settings.tooltipMaxHeldBy or 8)
    heldSlider.Low:SetText("1")
    heldSlider.High:SetText("All")
    heldSlider.Text:SetText("")
    self.heldBySlider = heldSlider
    local function UpdateHeldLabel(v)
        v = math.floor(v or settings.tooltipMaxHeldBy or 8)
        heldLabel:SetText("Held by: " .. (v >= 21 and "All" or tostring(v)))
    end
    UpdateHeldLabel()
    self.heldByLabel = heldLabel
    heldSlider:SetScript("OnValueChanged", function(_, val)
        settings.tooltipMaxHeldBy = math.floor(val)
        UpdateHeldLabel(val)
    end)
    yRight = yRight - 14

    -- "Disenchants into" on item tooltips. The -52 clears the Held by
    -- slider's track and its min/max labels below it; a smaller gap made the
    -- checkboxes overlap the slider. Verified via layout sim.
    yRight = yRight - 52
    MakeCheckbox("Show disenchant results", "tooltipShowDisenchant", yRight, COL_RIGHT)
    -- Skill-up ranges on a profession trainer's recipes (UI/Trainer.lua)
    yRight = yRight - 26
    MakeCheckbox("Show skill-up ranges at trainers", "trainerShowRanges", yRight, COL_RIGHT)

    -- Gather skill on ore/herb NODES + skinnable/mineable/herbable MOBS.
    yRight = yRight - 26
    local gatherCB = MakeCheckbox("Gather skill on tooltips", "gatherSkillTooltip", yRight, COL_RIGHT)
    yRight = yRight - 26
    local unlearnedCB = MakeCheckbox("Show for unlearned professions", "gatherShowUnlearned", yRight, COL_RIGHT + 20)
    yRight = yRight - 26
    -- WoW: Forever has ore vein and herb loot too (Data/Forever/Gather.lua)
    local yieldCB = MakeCheckbox(addon.NodeLoot and "Gathering loot" or "Skinning loot",
        "gatherYieldTooltip", yRight, COL_RIGHT + 20)
    -- on the same row: the column has no room left for another
    local lootUnlearnedCB = MakeCheckbox("Unlearned too", "gatherLootUnlearned", yRight, COL_RIGHT + 170)
    lootUnlearnedCB:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Unlearned too", 1, 1, 1)
        GameTooltip:AddLine("Also show the loot list for gathering professions you have not learned.", nil, nil, nil, true)
        GameTooltip:Show()
    end)
    lootUnlearnedCB:SetScript("OnLeave", function() GameTooltip:Hide() end)
    yRight = yRight - 24

    -- Ore vein and herb records that look wrong (UI/GatherReview.lua)
    if addon.GatherReview then
        yRight = yRight - 4
        local reviewBtn = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
        reviewBtn:SetSize(170, 22)
        reviewBtn:SetPoint("TOPLEFT", COL_RIGHT + 24, yRight)
        reviewBtn:SetText("Review gathering loot")
        reviewBtn:SetScript("OnClick", function() addon.GatherReview:Toggle() end)
        reviewBtn:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText("Review gathering loot", 1, 1, 1)
            GameTooltip:AddLine("See the herb and ore records that look wrong, and pick which to remove or keep.",
                nil, nil, nil, true)
            GameTooltip:Show()
        end)
        reviewBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
        self.gatherReviewBtn = reviewBtn
        yRight = yRight - 26
    end

    -- A placed camp item's benefit on its tooltip (2.2.2, m4ru). Only WoW:
    -- Forever has camping, so TBC Anniversary does not show the box.
    if addon.CampWorld then
        yRight = yRight - 2
        MakeCheckbox("Camp item benefits on tooltips", "campBenefitTooltip", yRight, COL_RIGHT)
        yRight = yRight - 24
    end

    -- "Show for unlearned professions" and "Skinning yield" are SUB-options of
    -- "Gather skill on tooltips" -- disable/grey them when the parent is off
    -- (mirrors the skill-up range checkbox under "Show recipes used in").
    local function UpdateGatherSub()
        if settings.gatherSkillTooltip then
            unlearnedCB:Enable(); unlearnedCB:SetAlpha(1)
            yieldCB:Enable(); yieldCB:SetAlpha(1)
        else
            unlearnedCB:Disable(); unlearnedCB:SetAlpha(0.4)
            yieldCB:Disable(); yieldCB:SetAlpha(0.4)
        end
        if settings.gatherSkillTooltip and settings.gatherYieldTooltip ~= false then
            lootUnlearnedCB:Enable(); lootUnlearnedCB:SetAlpha(1)
        else
            lootUnlearnedCB:Disable(); lootUnlearnedCB:SetAlpha(0.4)
        end
    end
    yieldCB:SetScript("OnClick", function(self)
        settings.gatherYieldTooltip = self:GetChecked()
        UpdateGatherSub()
    end)
    gatherCB:SetScript("OnClick", function(self)
        settings.gatherSkillTooltip = self:GetChecked()
        UpdateGatherSub()
    end)
    UpdateGatherSub()

    -- Shared update function for sliders + checkbox
    local function UpdateTooltipGroup()
        local enabled = settings.tooltipShowUsedIn

        local ownVal = math.floor(ownSlider:GetValue())
        local ownText = ownVal == 0 and "Off" or (ownVal >= 16 and "All" or tostring(ownVal))
        ownLabel:SetText("Your professions: " .. ownText)

        local altVal = math.floor(altSlider:GetValue())
        local altText = altVal == 0 and "Off" or (altVal >= 16 and "All" or tostring(altVal))
        altLabel:SetText("Alt professions: " .. altText)

        local otherVal = math.floor(otherSlider:GetValue())
        local otherText = otherVal == 0 and "Off" or tostring(otherVal)
        otherLabel:SetText("Other professions: " .. otherText)

        if enabled then
            skillRangeCB:Enable()
            skillRangeCB:SetAlpha(1)
            ownSlider:Enable()
            altSlider:Enable()
            otherSlider:Enable()
            ownLabel:SetTextColor(0.9, 0.9, 0.9)
            altLabel:SetTextColor(0.9, 0.9, 0.9)
            otherLabel:SetTextColor(0.9, 0.9, 0.9)
            ownSlider:SetAlpha(1)
            altSlider:SetAlpha(1)
            otherSlider:SetAlpha(1)
        else
            skillRangeCB:Disable()
            skillRangeCB:SetAlpha(0.4)
            ownSlider:Disable()
            altSlider:Disable()
            otherSlider:Disable()
            ownLabel:SetTextColor(0.4, 0.4, 0.4)
            altLabel:SetTextColor(0.4, 0.4, 0.4)
            otherLabel:SetTextColor(0.4, 0.4, 0.4)
            ownSlider:SetAlpha(0.4)
            altSlider:SetAlpha(0.4)
            otherSlider:SetAlpha(0.4)
        end
    end
    UpdateTooltipGroup()

    -- Wire checkbox to enable/disable sliders
    usedInCB:SetScript("OnClick", function(self)
        settings.tooltipShowUsedIn = self:GetChecked()
        UpdateTooltipGroup()
    end)

    ownSlider:SetScript("OnValueChanged", function(_, val)
        settings.tooltipMaxOwn = math.floor(val)
        UpdateTooltipGroup()
    end)

    altSlider:SetScript("OnValueChanged", function(_, val)
        settings.tooltipMaxAlt = math.floor(val)
        UpdateTooltipGroup()
    end)

    otherSlider:SetScript("OnValueChanged", function(_, val)
        settings.tooltipMaxOther = math.floor(val)
        UpdateTooltipGroup()
    end)

    -- ── Crafting Order Notifications section ──────────────────
    -- Normal section gap (the slider is already cleared by the gather
    -- checkboxes above), so the column doesn't run off the panel bottom.
    yRight = yRight - 22

    local notifHeader = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    notifHeader:SetPoint("TOPLEFT", COL_RIGHT, yRight)
    notifHeader:SetText("Crafting order notifications")
    notifHeader:SetTextColor(1, 0.82, 0)
    yRight = yRight - 20

    yRight = yRight - 6

    -- Two checkboxes on one row: the column has room for one more row only,
    -- and the board alert dropdown takes it.
    MakeCheckbox("Order chat messages", "orderChatMessages", yRight, COL_RIGHT)
    MakeCheckbox("Sound on new request", "orderSoundOnRequest", yRight, COL_RIGHT + 170)
    yRight = yRight - 28

    -- A guildmate's new guild board post (Comm.lua HandleOrderOpen).
    local BOARD_ALERT_LABELS = {
        known = "Only recipes I know",
        alts  = "Recipes I or my alts know",
        any   = "Any post",
        off   = "Off",
    }
    local BOARD_ALERT_ORDER = { "known", "alts", "any", "off" }
    local boardAlertOpts = {}
    for i, k in ipairs(BOARD_ALERT_ORDER) do boardAlertOpts[i] = BOARD_ALERT_LABELS[k] end
    local boardAlertDD = CreateDropdown(content, 326, boardAlertOpts,
        BOARD_ALERT_LABELS[settings.boardAlert] or BOARD_ALERT_LABELS.known,
        function(val)
            for k, label in pairs(BOARD_ALERT_LABELS) do
                if label == val then settings.boardAlert = k end
            end
        end,
        "Board-post alerts: ")
    boardAlertDD:SetPoint("TOPLEFT", content, "TOPLEFT", COL_RIGHT + 2, yRight)
    self.boardAlertDD = boardAlertDD
    local function SyncBoardAlertDD()
        boardAlertDD:SetValue(BOARD_ALERT_LABELS[settings.boardAlert] or BOARD_ALERT_LABELS.known)
    end
    SyncBoardAlertDD()
    yRight = yRight - 24        -- 28 + 24 = the two 26px rows this replaced

    local notifNote = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    notifNote:SetPoint("TOPLEFT", COL_RIGHT + 4, yRight)
    notifNote:SetText("|cff888888The Orders tab count badge is always shown.|r")
    yRight = yRight - 16

    -- ── Prices section (Prices.lua) ───────────────────────────
    -- In the right column since 2.2.7: the left one ran far longer
    yRight = yRight - 22

    local priceHeader = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    priceHeader:SetPoint("TOPLEFT", COL_RIGHT, yRight)
    priceHeader:SetText("Prices")
    priceHeader:SetTextColor(1, 0.82, 0)
    yRight = yRight - 20

    yRight = yRight - 6

    local P = addon.Prices
    local function PricesChanged() if P then P:Changed() end end
    local showPricesCB = MakeCheckbox("Show prices", "showPrices", yRight, COL_RIGHT)
    yRight = yRight - 26
    -- Auctionator and TSM are read only when installed; otherwise the box
    -- is gray and says so
    local aucCB = MakeCheckbox(P and P:HasAuctionator() and "Auctionator prices"
        or "Auctionator prices (not installed)", "priceAuctionator", yRight, COL_RIGHT + 20)
    yRight = yRight - 26
    local tsmCB = MakeCheckbox(P and P:HasTSM() and "TSM prices" or "TSM prices (not installed)",
        "priceTSM", yRight, COL_RIGHT + 20)
    yRight = yRight - 26
    -- The price source on its own line: "TSM prices (not installed)" ran
    -- under a box placed beside it (TEST-a)
    local tsmLabel = content:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    tsmLabel:SetPoint("TOPLEFT", COL_RIGHT + 48, yRight - 4)
    tsmLabel:SetText("TSM price source:")
    tsmLabel:SetTextColor(0.9, 0.9, 0.9)
    local tsmBox = CreateFrame("EditBox", nil, content, "InputBoxTemplate")
    tsmBox:SetSize(120, 20)
    tsmBox:SetPoint("LEFT", tsmLabel, "RIGHT", 10, 0)
    tsmBox:SetAutoFocus(false)
    tsmBox:SetText(settings.priceTSMSource or "DBMarket")
    tsmBox:SetCursorPosition(0)
    local function SaveTSMSource(box)
        local typed = strtrim(box:GetText() or "")
        if typed == "" then typed = "DBMarket" end
        box:SetText(typed)
        box:SetCursorPosition(0)
        -- red when TSM does not accept the source
        if P and P:TSMSourceValid(typed) == false then
            box:SetTextColor(1, 0.27, 0.27)
        else
            box:SetTextColor(1, 1, 1)
        end
        if settings.priceTSMSource ~= typed then
            settings.priceTSMSource = typed
            PricesChanged()
        end
    end
    tsmBox:SetScript("OnEnterPressed", function(box) SaveTSMSource(box); box:ClearFocus() end)
    tsmBox:SetScript("OnEscapePressed", function(box)
        box:SetText(settings.priceTSMSource or "DBMarket")
        box:ClearFocus()
    end)
    tsmBox:SetScript("OnEditFocusLost", SaveTSMSource)
    tsmBox:SetScript("OnEnter", function(box)
        GameTooltip:SetOwner(box, "ANCHOR_RIGHT")
        GameTooltip:SetText("TSM price source", 1, 1, 1)
        GameTooltip:AddLine("Any TSM price source, such as DBMarket or DBMinBuyout. Red when TSM does not accept it.",
            nil, nil, nil, true)
        GameTooltip:Show()
    end)
    tsmBox:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.priceTSMBox = tsmBox
    yRight = yRight - 30

    local STALE_ORDER = { 3, 7, 14, 30 }
    local staleOpts = {}
    for i, d in ipairs(STALE_ORDER) do staleOpts[i] = d .. " days" end
    local staleDD = CreateDropdown(content, 322, staleOpts, (settings.priceStaleDays or 7) .. " days",
        function(val)
            settings.priceStaleDays = tonumber(val:match("^(%d+)")) or 7
            PricesChanged()
        end,
        "Prices turn gray after: ")
    staleDD:SetPoint("TOPLEFT", content, "TOPLEFT", COL_RIGHT + 4, yRight)
    self.priceStaleDD = staleDD
    yRight = yRight - 30

    local INTER_LABELS = { both = "Buy and craft prices", cheaper = "Cheaper price only" }
    local interDD = CreateDropdown(content, 322, { INTER_LABELS.both, INTER_LABELS.cheaper },
        INTER_LABELS[settings.priceIntermediates] or INTER_LABELS.both,
        function(val)
            settings.priceIntermediates = (val == INTER_LABELS.cheaper) and "cheaper" or "both"
            PricesChanged()
        end,
        "Crafted materials: ")
    interDD:SetPoint("TOPLEFT", content, "TOPLEFT", COL_RIGHT + 4, yRight)
    self.priceInterDD = interDD
    yRight = yRight - 30

    -- What the crafted item sells for: the vendor's price beside the
    -- auction price, or only the better of the two (auction less 5%)
    local vendorSellCB = MakeCheckbox("Show vendor sale price", "priceVendorSell", yRight, COL_RIGHT)
    yRight = yRight - 26
    local betterCB = MakeCheckbox("Only show the better sale price", "priceBetterSale", yRight, COL_RIGHT + 20)
    yRight = yRight - 26
    -- The recipe list: a Profit or Cost column (both Sort choices too) and
    -- a filter. One column at a time: both leave the name a third of the
    -- row (2.2.6, rokartm; the old Profit box carries over, Core.lua).
    local LIST_SHOWS = { none = "Nothing", profit = "Profit", cost = "Cost" }
    local listDD = CreateDropdown(content, 322, { LIST_SHOWS.none, LIST_SHOWS.profit, LIST_SHOWS.cost },
        LIST_SHOWS[settings.priceListShows] or LIST_SHOWS.none,
        function(val)
            for k, label in pairs(LIST_SHOWS) do
                if label == val then settings.priceListShows = k end
            end
            PricesChanged()
            if TSF.scrollBar then TSF:RefreshRecipeList() end
        end,
        "Recipe list shows: ")
    listDD:SetPoint("TOPLEFT", content, "TOPLEFT", COL_RIGHT + 4, yRight)
    local function SyncListDD()
        local label = LIST_SHOWS[settings.priceListShows] or LIST_SHOWS.none
        listDD:SetValue(label)
    end
    self.priceListDD = listDD
    yRight = yRight - 30
    local hideLossCB = MakeCheckbox("Hide crafts at a loss", "priceHideLoss", yRight, COL_RIGHT)
    yRight = yRight - 30
    local function ListChanged()
        PricesChanged()
        if TSF.scrollBar then TSF:RefreshRecipeList() end
    end
    -- Vendor shuffle (2.2.0): the minimum profit a craft needs to be listed
    -- in the Shuffle tab and the Vendor shuffle view (also set in the tab)
    local shuffleOpts = {}
    for i, c in ipairs(P and P.SHUFFLE_MINS or {}) do shuffleOpts[i] = P:ShuffleMinLabel(c) end
    local shuffleDD = CreateDropdown(content, 322, shuffleOpts,
        P and P:ShuffleMinLabel(P:ShuffleMin()) or "",
        function(val)
            for _, c in ipairs(P.SHUFFLE_MINS) do
                if P:ShuffleMinLabel(c) == val then settings.shuffleMinProfit = c end
            end
            ListChanged()
            if addon.ShufflePanel and addon.ShufflePanel.parent then addon.ShufflePanel:Repaint() end
        end,
        "Vendor shuffle minimum: ")
    shuffleDD:SetPoint("TOPLEFT", content, "TOPLEFT", COL_RIGHT + 4, yRight)
    self.shuffleMinDD = shuffleDD
    yRight = yRight - 30

    -- ROI (2.2.10): gray for a craft that earns next to nothing
    local roiOpts = {}
    for i, c in ipairs(P and P.ROI_GRAYS or {}) do roiOpts[i] = P:ROIGrayLabel(c) end
    local roiDD = CreateDropdown(content, 322, roiOpts,
        P and P:ROIGrayLabel(P:ROIGray()) or "",
        function(val)
            for _, c in ipairs(P.ROI_GRAYS) do
                if P:ROIGrayLabel(c) == val then settings.priceROIGray = c end
            end
            PricesChanged()
            if addon.ShufflePanel and addon.ShufflePanel.parent then addon.ShufflePanel:Repaint() end
        end,
        "Gray ROI when profit is under: ",
        "ROI is a craft's profit as a share of its cost. A big share of a few silver is easy to misread, "
            .. "so ROI turns gray when one craft earns less than this.")
    roiDD:SetPoint("TOPLEFT", content, "TOPLEFT", COL_RIGHT + 4, yRight)
    self.roiGrayDD = roiDD
    yRight = yRight - 30

    local clearBtn = CreateFrame("Button", nil, content, "UIPanelButtonTemplate")
    clearBtn:SetSize(160, 22)
    clearBtn:SetPoint("TOPLEFT", COL_RIGHT + 4, yRight)
    clearBtn:SetText("Clear recorded prices")
    clearBtn:SetScript("OnClick", function()
        if not StaticPopupDialogs["PROFBUDDY_CLEAR_PRICES"] then
            StaticPopupDialogs["PROFBUDDY_CLEAR_PRICES"] = {
                text = "Clear every auction and vendor price ProfessionBuddy recorded? Auctionator, TSM and the built-in vendor prices stay.",
                button1 = "Clear",
                button2 = "Cancel",
                OnAccept = function() if P then P:ClearRecorded() end end,
                timeout = 0,
                whileDead = true,
                hideOnEscape = true,
                preferredIndex = 3,
            }
        end
        StaticPopup_Show("PROFBUDDY_CLEAR_PRICES")
    end)
    self.priceClearBtn = clearBtn
    yRight = yRight - 26

    local priceNote = content:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    priceNote:SetPoint("TOPLEFT", COL_RIGHT + 4, yRight)
    priceNote:SetWidth(322)
    priceNote:SetJustifyH("LEFT")
    priceNote:SetText("|cff888888Order: Auctionator, TSM, prices ProfessionBuddy recorded, then the vendor. A material a vendor sells is never priced above the vendor's price.|r")
    yRight = yRight - 30

    -- The sources and the boxes below Show prices are gray while it is off;
    -- Auctionator and TSM stay gray while not installed
    local function UpdatePriceSub()
        local on = settings.showPrices ~= false
        local function Set(widget, enabled)
            if enabled then widget:Enable(); widget:SetAlpha(1) else widget:Disable(); widget:SetAlpha(0.4) end
        end
        Set(aucCB, on and P and P:HasAuctionator())
        Set(tsmCB, on and P and P:HasTSM())
        Set(tsmBox, on and P and P:HasTSM() and settings.priceTSM ~= false)
        tsmLabel:SetAlpha((on and P and P:HasTSM() and settings.priceTSM ~= false) and 1 or 0.4)
        Set(clearBtn, on)
        Set(vendorSellCB, on)
        Set(betterCB, on and settings.priceVendorSell ~= false)
        Set(hideLossCB, on)
        listDD:SetAlpha(on and 1 or 0.4)
        staleDD:SetAlpha(on and 1 or 0.4)
        interDD:SetAlpha(on and 1 or 0.4)
        shuffleDD:SetAlpha(on and 1 or 0.4)
        roiDD:SetAlpha(on and 1 or 0.4)
    end
    showPricesCB:SetScript("OnClick", function(cb)
        settings.showPrices = cb:GetChecked() and true or false
        UpdatePriceSub()
        ListChanged()
    end)
    aucCB:SetScript("OnClick", function(cb)
        settings.priceAuctionator = cb:GetChecked() and true or false
        PricesChanged()
    end)
    tsmCB:SetScript("OnClick", function(cb)
        settings.priceTSM = cb:GetChecked() and true or false
        UpdatePriceSub()
        PricesChanged()
    end)
    vendorSellCB:SetScript("OnClick", function(cb)
        settings.priceVendorSell = cb:GetChecked() and true or false
        UpdatePriceSub()
        ListChanged()
    end)
    betterCB:SetScript("OnClick", function(cb)
        settings.priceBetterSale = cb:GetChecked() and true or false
        ListChanged()
    end)
    hideLossCB:SetScript("OnClick", function(cb)
        settings.priceHideLoss = cb:GetChecked() and true or false
        ListChanged()
    end)
    UpdatePriceSub()
    self.showPricesCB, self.priceAucCB, self.priceTSMCB = showPricesCB, aucCB, tsmCB
    self.priceVendorSellCB, self.priceBetterCB = vendorSellCB, betterCB
    self.priceHideLossCB, self.priceTSMLabel = hideLossCB, tsmLabel


    content:SetHeight(math.max(-yLeft, -yRight) + 20)

    -- Hint at the bottom
    local hint = panel:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hint:SetPoint("BOTTOMLEFT", 16, 16)
    -- Escape is handled by UISpecialFrames against the whole profession
    -- window, so it closes rather than returns. Say what it actually does.
    hint:SetText("|cff888888Click the gear icon to return, or press Escape to close.|r")

    -- Refresh checkbox states on show + hide any panels that
    -- might have bled through from background events
    panel:SetScript("OnShow", function()
        for _, cb in ipairs(checkboxes) do
            cb:SetChecked(settings[cb.settingKey])
        end
        ownSlider:SetValue(settings.tooltipMaxOwn or 16)
        altSlider:SetValue(settings.tooltipMaxAlt or 16)
        otherSlider:SetValue(settings.tooltipMaxOther or 5)
        heldSlider:SetValue(settings.tooltipMaxHeldBy or 8)
        UpdateTooltipGroup()
        UpdateGatherSub()
        UpdateBesideCB()
        SyncBoardAlertDD()
        alertForDD:SetValue(CDPa.ALERT_FOR_LABELS[settings.cooldownAlertFor] or CDPa.ALERT_FOR_LABELS.alts)
        onScreenDD:SetValue(CDPa.ON_SCREEN_LABELS[settings.cooldownAlertOnScreen] or CDPa.ON_SCREEN_LABELS.none)
        SyncMinimapCB()
        SyncColorblindDD()
        SyncListDD()
        sf:SetVerticalScroll(0)
        -- Belt-and-suspenders: hide content that shouldn't be visible
        if TSF.craftBar then TSF.craftBar:Hide() end
        if TSF.listPanel then TSF.listPanel:Hide() end
        if TSF.detailFrame then TSF.detailFrame:Hide() end
        if TSF.bottomBar then TSF.bottomBar:Hide() end
    end)

    self.settingsPanel = panel
    self.settingsCheckboxes = checkboxes
end

-- Open settings from a specific origin.
-- origin: "profession" (from the TSF gear icon or /pb config while
--         profession window is open), "main" (from /pb main window
--         gear icon), or "command" (from /pb config with nothing open).
function TSF:RestoreContentPanels()
    if self.settingsPanel then self.settingsPanel:Hide() end
    if self.profTabContainer and not InCombatLockdown() then self.profTabContainer:Show() end
    if self.listPanel then self.listPanel:Show() end
    if self.detailFrame then self.detailFrame:Show() end
    if self.craftBar then self.craftBar:Show() end
    if self.bottomBar then self.bottomBar:Show() end
    if self.skillBar then self.skillBar:Show() end
    if self.searchBox then self.searchBox:Show() end
    if self.skipVendorCB then self.skipVendorCB:Show() end
    if self.catDropdown then self.catDropdown:Show() end
    self:UpdateFilterVisibility()
    if self.sortDropdown then self.sortDropdown:Show() end
    if self.viewDropdown then self.viewDropdown:Show() end
end

-- Skill Up shows in the Known and All views, Source in Missing, Learnable
-- now and All, Materials in Known and Vendor shuffle.
function TSF:UpdateFilterVisibility()
    if self.diffDropdown then
        if state.showTab == "missing" or state.showTab == "learnable" then
            self.diffDropdown:Hide()
        else
            self.diffDropdown:Show()
        end
    end
    if self.sourceDropdown then
        if state.showTab == "known" or state.showTab == "vendor" then self.sourceDropdown:Hide() else self.sourceDropdown:Show() end
    end
    if self.materialsDropdown then
        if state.showTab == "known" or state.showTab == "vendor" then self.materialsDropdown:Show() else self.materialsDropdown:Hide() end
    end
end

function TSF:HideContentPanels()
    CloseAllDropdowns()
    if self.profTabContainer and not InCombatLockdown() then self.profTabContainer:Hide() end
    if self.listPanel then self.listPanel:Hide() end
    if self.detailFrame then self.detailFrame:Hide() end
    if self.craftBar then self.craftBar:Hide() end
    if self.composerBar then self.composerBar:Hide() end
    if self.bottomBar then self.bottomBar:Hide() end
    if self.skillBar then self.skillBar:Hide() end
    if self.searchBox then self.searchBox:Hide() end
    if self.skipVendorCB then self.skipVendorCB:Hide() end
    if self.catDropdown then self.catDropdown:Hide() end
    if self.diffDropdown then self.diffDropdown:Hide() end
    if self.sourceDropdown then self.sourceDropdown:Hide() end
    if self.materialsDropdown then self.materialsDropdown:Hide() end
    if self.sortDropdown then self.sortDropdown:Hide() end
    if self.viewDropdown then self.viewDropdown:Hide() end
    if self.calcPanel then self.calcPanel:Hide() end
end

-- Match the Forever controls to the settings; the alts box only applies to
-- Learn as you go.
function TSF:UpdateForeverSettings()
    if not self.foreverModeDD then return end
    local st = addon.db.settings
    local seen = st.foreverRecipes == "seen"
    self.foreverModeDD:SetValue(seen and "Learn as you go" or "Show everything")
    self.foreverAltsCB:SetChecked(st.foreverAltsSeparate and true or false)
    if seen then
        self.foreverAltsCB:Show(); self.foreverAltsText:Show()
    else
        self.foreverAltsCB:Hide(); self.foreverAltsText:Hide()
    end
end

function TSF:OpenSettings(origin)
    if self:WaitToShow("Settings open", function() self:OpenSettings(origin) end) then return end
    self:EnsureFrame()

    -- Track where we came from so we can return there
    if origin then
        self._settingsOrigin = origin
    elseif not self._settingsOrigin then
        self._settingsOrigin = "profession"
    end

    -- Make sure the profession frame is visible (settings lives inside it)
    if not self.frame:IsShown() then
        self.frame:Show()
    end

    -- If settings is already showing, this is a toggle-off
    if self.settingsPanel and self.settingsPanel:IsShown() then
        self:CloseSettings()
        return
    end

    -- Remember calc panel state before hiding content
    self._calcOpenBeforeSettings = self.calcPanel and self.calcPanel:IsShown() or false

    -- Switch to settings view
    self:HideContentPanels()
    self.settingsPanel:Show()
end

function TSF:CloseSettings()
    if not self.settingsPanel then return end

    local origin = self._settingsOrigin or "profession"
    local calcWasOpen = self._calcOpenBeforeSettings
    self._calcOpenBeforeSettings = false

    if origin == "main" or origin == "command" then
        -- the window hides: in combat, when combat ends
        if self:WaitForCombat("Settings close", function() self:CloseSettings() end) then return end
        -- Return to the /pb main window
        self:RestoreContentPanels()
        self._returningToMain = true
        self.frame:Hide()
        self._returningToMain = nil
        if addon.UI then addon.UI:Show() end
        -- Reopen the Order History panel if it was open before settings
        if addon.OrdersPanel then addon.OrdersPanel:RestoreHistoryState() end
    else
        -- Return to the profession view
        self:RestoreContentPanels()
        self:RefreshDetailPanel()
        self:UpdateCraftBar()

        -- Restore material calc if it was open before settings
        if calcWasOpen then
            if not self.calcPanel then
                self:BuildCalcPanel()
            end
            self:RefreshCalcPanel()
            self.calcPanel:Show()
            self:UpdateCalcBtnState()
        end
    end
end

-- Legacy toggle (used by the TSF gear icon)
function TSF:ToggleSettings()
    if self.settingsPanel and self.settingsPanel:IsShown() then
        self:CloseSettings()
    else
        self:OpenSettings("profession")
    end
end

----------------------------------------------------------------------
-- Bottom bar stats
----------------------------------------------------------------------
-- unknown (optional): see UpdateViewDropdown.
function TSF:UpdateBottomBar(unknown)
    local knownCount = 0
    for _ in pairs(state.allRecipes) do
        knownCount = knownCount + 1
    end

    local missingCount = 0
    local trainableCount = 0
    local learnableNow = 0
    unknown = unknown or self:GetUnknownForView()
    if unknown then
        for name, info in pairs(unknown) do
            missingCount = missingCount + 1
            -- Count every recipe this faction can buy from a trainer, not
            -- just the ones whose FIRST listed source happens to be the
            -- trainer. Same VisibleSources the Source line displays, so the
            -- count and the recipe rows can never disagree.
            -- VisibleSources already folds the legacy single-source field in,
            -- so it is the only thing to consult.
            local vis = VisibleSources(info)
            if vis then
                for _, s in ipairs(vis) do
                    if s.method == "trainer" then
                        trainableCount = trainableCount + 1
                        break
                    end
                end
            end
            if LearnableNow(name, info) then
                learnableNow = learnableNow + 1
            end
        end
    end

    self.summaryText:SetText(
        "|cff00ff00Known: " .. knownCount .. "|r    " ..
        "|cffff8800Missing: " .. missingCount .. "|r    " ..
        "|cffffff00From Trainer: " .. trainableCount .. "|r    " ..
        "|cff44ddffLearnable now: " .. learnableNow .. "|r"
    )
end

----------------------------------------------------------------------
-- Item category detection
----------------------------------------------------------------------
local function GetItemCategory(itemID)
    if not itemID then return "Other" end
    local _, _, _, _, _, itemType, itemSubType, _, equipLoc = GetItemInfo(itemID)
    if not itemType then return "Other" end

    if itemType == "Armor" then
        if itemSubType == "Plate" then return "Plate Armor"
        elseif itemSubType == "Mail" then return "Mail Armor"
        elseif itemSubType == "Leather" then return "Leather Armor"
        elseif itemSubType == "Cloth" then return "Cloth Armor"
        elseif itemSubType == "Shield" or itemSubType == "Shields" then return "Shield"
        else return "Armor"
        end
    elseif itemType == "Weapon" then return "Weapon"
    elseif itemType == "Consumable" then return "Consumable"
    elseif itemType == "Trade Goods" or itemType == "Tradeskill" then return "Trade Good"
    elseif itemType == "Recipe" then return "Recipe"
    elseif itemType == "Item Enhancement" then return "Enhancement"
    end
    return "Other"
end

-- v6: Get category preferring static DB over GetItemInfo.
-- Second return is true only when the static DB answered: a category derived
-- from GetItemInfo is a cache MISS, because GetItemInfo returns nothing for
-- an item the client has not cached yet and would bake "Other" in forever.
local function GetRecipeCategory(name, itemID, profName)
    -- Check static DB first for a more descriptive category
    if RDB and RDB.data then
        -- Check the specific profession first
        if profName and RDB.data[profName] and RDB.data[profName][name] then
            local cat = RDB.data[profName][name].category
            if cat then return cat, true end
        end
        -- Fall back to any profession
        for _, profRecipes in pairs(RDB.data) do
            if profRecipes[name] and profRecipes[name].category then
                return profRecipes[name].category, true
            end
        end
    end
    -- Fall back to game API category
    return GetItemCategory(itemID), false
end

-- Get subcategory from static DB (may be nil)
local function GetRecipeSubcategory(name, profName)
    if RDB and RDB.data then
        if profName and RDB.data[profName] and RDB.data[profName][name] then
            return RDB.data[profName][name].subcategory
        end
        for _, profRecipes in pairs(RDB.data) do
            if profRecipes[name] and profRecipes[name].subcategory then
                return profRecipes[name].subcategory
            end
        end
    end
    return nil
end

----------------------------------------------------------------------
-- Data pipeline
----------------------------------------------------------------------
-- Category and subcategory never change for a given recipe, so resolve them
-- once per window session and cache on the live entry. Only a static-DB hit
-- is cached: a GetItemInfo-derived category may resolve differently once the
-- client caches the item, so that one is re-asked every time.
local function CachedCategory(data, name, itemID, profName)
    if data._cat ~= nil then return data._cat end
    local cat, fromDB = GetRecipeCategory(name, itemID, profName)
    if fromDB then data._cat = cat end
    return cat
end

local function CachedSubcategory(data, name, profName)
    -- Subcategory only ever comes from the static DB, so a nil answer is
    -- final and gets cached behind the sentinel.
    if not data._subcatDone then
        data._subcat = GetRecipeSubcategory(name, profName)
        data._subcatDone = true
    end
    return data._subcat
end

-- unknown (optional): see UpdateViewDropdown.
function TSF:LoadRecipes(unknown)
    local rawList = {}
    local showKnown  = (state.showTab == "known" or state.showTab == "all" or state.showTab == "vendor")
    -- "Learnable now" is the Missing list cut to LearnableNow.
    local learnableOnly = (state.showTab == "learnable")
    local showMissing = (state.showTab == "missing" or state.showTab == "all" or learnableOnly)

    -- Known recipes (from scanner)
    if showKnown then
        for idx, name in ipairs(state.recipeOrder) do
            local data = state.allRecipes[name]
            if data then
                local sr = nil
                local sReq = nil
                local rLvl = nil
                if RDB and RDB.data[state.profName] then
                    local dbEntry = RDB.data[state.profName][name]
                    if dbEntry then
                        if dbEntry.skillRange then sr = dbEntry.skillRange end
                        if dbEntry.skillReq then sReq = dbEntry.skillReq end
                        rLvl = dbEntry.reqLevel
                    end
                end

                table.insert(rawList, {
                    name        = name,
                    difficulty  = data.difficulty,
                    icon        = data.icon,
                    itemID      = data.itemID,
                    itemLink    = data.itemLink,
                    recipeLink  = data.recipeLink,
                    numAvail    = data.numAvail or 0,
                    numAvailSkip = data.numAvailSkip,
                    reagents    = data.reagents,
                    skillReq    = LearnLevelFor(name, sReq or data.skillReq, data.spellID),
                    reqLevel    = rLvl,
                    skillRange  = sr,
                    spellID     = data.spellID,
                    category    = data.category or CachedCategory(data, name, data.itemID, state.profName),
                    subcategory = CachedSubcategory(data, name, state.profName),
                    gameOrder   = idx,
                    gameIndex   = data.index,
                    isKnown     = true,
                })
            end
        end
    end

    -- Missing recipes (from static DB). No icon prefetch here: UpdateListRows
    -- resolves an icon for the rows actually on screen, so this no longer
    -- calls GetItemInfo once per unknown recipe on every rebuild.
    if showMissing then
        unknown = unknown or self:GetUnknownForView()
    end
    if showMissing and unknown then
        local idx = 1000
        for name, info in pairs(unknown) do
            idx = idx + 1
            if not learnableOnly or LearnableNow(name, info) then
                table.insert(rawList, {
                    name         = name,
                    difficulty   = "medium",
                    itemID       = info.itemID,
                    skillReq     = LearnLevelFor(name, info.skillReq, info.spellID),
                    reqLevel     = info.reqLevel,
                    skillRange   = info.skillRange,
                    spellID      = info.spellID,
                    source       = info.source,
                    sourceDetail = info.sourceDetail,
                    sources      = info.sources,
                    reagents     = info.reagents,
                    category     = info.category or GetItemCategory(info.itemID),
                    subcategory  = info.subcategory,
                    gameOrder    = idx,
                    isKnown      = false,
                })
            end
        end
    end

    -- Every entry of this view by name, filtered out or not, so the detail
    -- panel and the craft bar keep showing a selected recipe a filter hides.
    state.entries = {}
    for _, r in ipairs(rawList) do state.entries[r.name] = r end

    -- Discover categories
    local catSet = {}
    for _, r in ipairs(rawList) do catSet[r.category or "Other"] = true end
    local cats = { "All" }
    local catsSorted = {}
    for c in pairs(catSet) do table.insert(catsSorted, c) end
    table.sort(catsSorted)
    for _, c in ipairs(catsSorted) do table.insert(cats, c) end

    if self.catDropdown then
        self.catDropdown:SetOptions(cats)
        if state.filterCat ~= "All" then
            local found = false
            for _, c in ipairs(cats) do if c == state.filterCat then found = true; break end end
            if not found then
                state.filterCat = "All"
                self.catDropdown:SetValue("All")
            end
        end
    end

    -- Reset a value neither list offers (mirrors the catDropdown guard
    -- above), so a filter can never silently hide every row.
    local function known(opts, v)
        for _, o in ipairs(opts) do if o == v then return true end end
        return false
    end
    if not known(SKILLUP_OPTIONS, state.filterDiff) then
        state.filterDiff = "All"
        if self.diffDropdown then self.diffDropdown:SetValue("All") end
    end
    if not known(SOURCE_OPTIONS, state.filterSource or "All") then
        state.filterSource = "All"
        if self.sourceDropdown then self.sourceDropdown:SetValue("All") end
    end
    if not known(MATERIALS_OPTIONS, state.filterMaterials or "All") then
        state.filterMaterials = "All"
        if self.materialsDropdown then self.materialsDropdown:SetValue("All") end
    end
    if self.listPanel and self.listPanel:IsShown() then self:UpdateFilterVisibility() end
    -- A filter counts only in the views that show its dropdown.
    local useDiff = state.showTab ~= "missing" and state.showTab ~= "learnable"
        and state.filterDiff ~= "All"
    local useSrc  = state.showTab ~= "known" and state.showTab ~= "vendor" and (state.filterSource or "All") ~= "All"
    local useMats = (state.showTab == "known" or state.showTab == "vendor")
        and (state.filterMaterials or "All") ~= "All"
    -- counted once per refresh, not per recipe
    local matCounts = useMats and self:MaterialCounts(state.filterMaterials)

    -- Filter
    local filtered = {}
    local diffMap = { Orange = "optimal", Yellow = "medium", Green = "easy", Gray = "trivial" }
    -- Every method in SOURCE_COLORS gets an entry, "undetermined" included:
    -- without one the Source filter could not isolate those recipes, and the
    -- option list above would silently match nothing.
    local srcMap  = { Trainer = "trainer", Vendor = "vendor", Drop = "drop", Quest = "quest", Reputation = "reputation", Discovery = "discovery", Automatic = "automatic", Undetermined = "undetermined" }

    local PR = addon.Prices
    local hideLoss = PR and PR:HideLossOn()
    -- the Vendor shuffle view (2.2.0): crafts a vendor pays at least the
    -- minimum profit for, most profit first
    local vendorView = state.showTab == "vendor" and PR and PR:Enabled() and true or false
    local shuffleMin = vendorView and PR:ShuffleMin() or 0
    for _, r in ipairs(rawList) do
        local passSearch = true
        local passDiff   = true
        local passCat    = true

        if state.searchText ~= "" then
            passSearch = MatchesSearch(r, state.searchText)
        end
        if state.filterCat ~= "All" then
            passCat = (r.category == state.filterCat)
        end
        -- Faction visibility (Inc 3): hide unknown recipes whose only
        -- source is the opposite faction; filter by visible sources.
        local passFaction = true
        if r.isKnown then
            if not useDiff then
                -- no Skill Up filter
            elseif state.filterDiff == SKILLUP_NOGREY then
                -- "still gives a skill up" = anything but grey/trivial
                passDiff = (r.difficulty ~= "trivial")
            else
                passDiff = (r.difficulty == diffMap[state.filterDiff])
            end
            -- a known recipe carries no sources, so a Source filter hides it
            if useSrc then passDiff = false end
        else
            local vis = ShownSources(r)
            if vis ~= nil and #vis == 0 then
                passFaction = false
            elseif useDiff then
                -- a missing recipe has no skill-up color yet
                passDiff = false
            elseif useSrc then
                local want = srcMap[state.filterSource]
                if vis ~= nil then
                    passDiff = false
                    for _, s in ipairs(vis) do
                        if s.method == want then passDiff = true; break end
                    end
                else
                    passDiff = (r.source == want)
                end
            end
        end

        -- Settings > Prices > Hide crafts at a loss
        local passLoss = true
        if hideLoss then
            -- a BoP craft at a loss is hidden too (m4ru: this filter is
            -- for what sells at auction)
            local profit = PR:ListProfit(r, state.profName)
            passLoss = not (profit and profit < 0)
        end

        -- Materials: at least one craft from the counted materials
        local passMats = true
        if useMats then
            passMats = r.isKnown and self:MaterialsCanMake(r.reagents, function(id)
                return matCounts[id]
            end) >= 1 or false
        end

        local passVendor = true
        if vendorView then
            local v = PR:ShuffleCached(r, state.profName)
            passVendor = (v and v.profit and v.profit >= shuffleMin) and true or false
        end

        if passSearch and passDiff and passCat and passFaction and passLoss and passVendor and passMats then
            table.insert(filtered, r)
        end
    end

    -- Sort (v6: secondary sort for all modes; v9: ascending/descending toggle)
    local sortBy = state.sortBy
    local asc = state.sortAsc
    -- Rarity keeps the category headers and sorts inside each one
    local byRarity = (sortBy == "Rarity") and not vendorView
    local useCategories = (sortBy == "Category" or byRarity) and not vendorView

    -- Skill Ups duration helper (shared by Category and Skill Ups sorts)
    local sk = state.skillLevel or 0
    local function getSkillUpDuration(r)
        local sr = r.skillRange
        if not sr then return 0 end
        local diff = r.difficulty
        if diff == "optimal" then return (sr[2] or 0) - sk
        elseif diff == "medium" then return (sr[3] or 0) - sk
        elseif diff == "easy" then return (sr[4] or 0) - sk
        else return 0 end
    end

    -- Sort: Rarity. The baked table (Data/Rarity.lua, Data/Forever/Rarity.lua)
    -- first, then the game's own once it has the item. A recipe that makes
    -- no item (an enchant) has none and sorts last either way.
    local rarity
    if byRarity then
        rarity = {}
        local R = addon.Rarity
        local dbProf = RDB and RDB.data[state.profName]
        for _, r in ipairs(filtered) do
            -- A known recipe whose link was not read has no itemID: the data's
            local id = r.itemID
            if not id and dbProf and dbProf[r.name] then id = dbProf[r.name].itemID end
            if id and id ~= 0 then
                local q = R and R[id]
                if q == nil and GetItemInfo then q = select(3, GetItemInfo(id)) end
                if type(q) == "number" then rarity[r] = q end
            end
        end
    end

    if useCategories then
        -- Category > subcategory > (known: difficulty > duration | missing: skillReq) > name
        -- Rarity: category > subcategory (both A to Z) > rarity > known > name
        local catAsc = asc or byRarity
        table.sort(filtered, function(a, b)
            if a.category ~= b.category then
                if catAsc then return (a.category or "") < (b.category or "")
                else return (a.category or "") > (b.category or "") end
            end
            if a.subcategory ~= b.subcategory then
                if not a.subcategory then return catAsc end
                if not b.subcategory then return not catAsc end
                if catAsc then return a.subcategory < b.subcategory
                else return a.subcategory > b.subcategory end
            end
            if byRarity then
                -- Best first (^), worst first (v); no rarity last either way
                local qa, qb = rarity[a], rarity[b]
                if qa ~= qb then
                    if qa == nil then return false end
                    if qb == nil then return true end
                    if asc then return qa > qb else return qa < qb end
                end
                if a.isKnown ~= b.isKnown then return a.isKnown end
                return a.name < b.name
            end
            -- Known recipes sort above missing within same category
            if a.isKnown ~= b.isKnown then return a.isKnown end
            -- Missing recipes: sort by learn level (lowest first)
            if not a.isKnown then
                local reqA = a.skillReq or 0
                local reqB = b.skillReq or 0
                if reqA ~= reqB then
                    if asc then return reqA < reqB else return reqA > reqB end
                end
                return a.name < b.name
            end
            -- Known recipes: difficulty color > duration > name
            local da = DIFF_ORDER[a.difficulty] or 5
            local db = DIFF_ORDER[b.difficulty] or 5
            if da ~= db then return da < db end
            local durA = getSkillUpDuration(a)
            local durB = getSkillUpDuration(b)
            if durA ~= durB then return durA > durB end
            -- Grey recipes all tie above: highest learn level first, so a
            -- stronger enchant sits above a weaker one (Hircus 2026-12-20)
            if da == 4 and (a.skillReq or 0) ~= (b.skillReq or 0) then
                return (a.skillReq or 0) > (b.skillReq or 0)
            end
            return a.name < b.name
        end)
    else
        table.sort(filtered, function(a, b)
            if vendorView then
                local va, vb = PR:ShuffleCached(a, state.profName), PR:ShuffleCached(b, state.profName)
                local pa, pb = va and va.profit or 0, vb and vb.profit or 0
                if pa ~= pb then return pa > pb end
                return a.name < b.name
            end
            if sortBy == "Skill-ups" then
                -- Known sorts above missing
                if a.isKnown ~= b.isKnown then return a.isKnown end
                -- Missing recipes: sort by learn level
                if not a.isKnown then
                    local reqA = a.skillReq or 0
                    local reqB = b.skillReq or 0
                    if reqA ~= reqB then
                        if asc then return reqA < reqB else return reqA > reqB end
                    end
                    return a.name < b.name
                end
                -- Known: difficulty color (orange > yellow > green > grey)
                local da = DIFF_ORDER[a.difficulty] or 5
                local db2 = DIFF_ORDER[b.difficulty] or 5
                if da ~= db2 then
                    if asc then return da < db2 else return da > db2 end
                end
                -- Secondary: duration remaining in current color (longest first)
                local durA = getSkillUpDuration(a)
                local durB = getSkillUpDuration(b)
                if durA ~= durB then
                    if asc then return durA > durB else return durA < durB end
                end
                -- Tertiary for grey: category sort, then highest learn
                -- level first (lowest first for v) (Hircus 2026-12-20)
                if (DIFF_ORDER[a.difficulty] or 5) == 4 then
                    if (a.category or "") ~= (b.category or "") then
                        return (a.category or "") < (b.category or "")
                    end
                    local reqA, reqB = a.skillReq or 0, b.skillReq or 0
                    if reqA ~= reqB then
                        if asc then return reqA > reqB else return reqA < reqB end
                    end
                end
                return a.name < b.name
            elseif sortBy == "Name" then
                if asc then return a.name < b.name
                else return a.name > b.name end
            elseif sortBy == "Profit" then
                -- Prices.lua: most profit first (^), least first (v);
                -- recipes with no profit, and BoP ones, last either way
                local pa, ba, pb, bb
                if PR then
                    pa, ba = PR:ListProfit(a, state.profName)
                    pb, bb = PR:ListProfit(b, state.profName)
                end
                if ba then pa = nil end
                if bb then pb = nil end
                if pa and pb and pa ~= pb then
                    if asc then return pa > pb else return pa < pb end
                end
                if (pa ~= nil) ~= (pb ~= nil) then return pa ~= nil end
            elseif sortBy == "Cost" then
                -- Prices.lua (2.2.6, rokartm): cheapest first (^), dearest
                -- first (v); recipes with no cost last either way
                local ca, cb
                if PR then
                    ca, cb = PR:ListCost(a, state.profName), PR:ListCost(b, state.profName)
                end
                if ca and cb and ca ~= cb then
                    if asc then return ca < cb else return ca > cb end
                end
                if (ca ~= nil) ~= (cb ~= nil) then return ca ~= nil end
            end
            return a.name < b.name
        end)
    end

    -- Category/subcategory headers with collapse support
    state.collapsed = state.collapsed or {}

    -- Favorites (2.2.9, Hircus): their own group at the top in every sort,
    -- in the sort's order. A favorite leaves its category, so it never
    -- shows twice. The Vendor shuffle view stays one most-profit-first list.
    local favs = {}
    if vendorView then
        for _, r in ipairs(filtered) do r.inFavorites = nil end
    else
        local rest = {}
        for _, r in ipairs(filtered) do
            r.inFavorites = nil
            if self:IsFavoriteEntry(r) then
                r.inFavorites = true
                favs[#favs + 1] = r
            else
                rest[#rest + 1] = r
            end
        end
        filtered = rest
    end
    -- the list has headers: UpdateListRows indents the recipes under them
    self._listGrouped = useCategories or #favs > 0
    self._listByCategory = useCategories

    local displayList = {}
    if #favs > 0 then
        table.insert(displayList, {
            isHeader = true,
            headerType = "category",
            headerKey = FAV_GROUP_KEY,
            name = "Favorites",
            count = #favs,
            isCollapsed = state.collapsed[FAV_GROUP_KEY] or false,
        })
        if not state.collapsed[FAV_GROUP_KEY] then
            for _, r in ipairs(favs) do table.insert(displayList, r) end
        end
        -- a sort without categories puts the rest under one header
        if not useCategories and #filtered > 0 then
            table.insert(displayList, {
                isHeader = true,
                headerType = "category",
                headerKey = REST_GROUP_KEY,
                name = "Recipes",
                count = #filtered,
                isCollapsed = state.collapsed[REST_GROUP_KEY] or false,
            })
        end
    end
    if useCategories then
        local lastCat = nil
        local lastSubCat = "__NONE__"

        -- Header counts in ONE pass. Counting inside the header-building
        -- loop meant a full re-scan of the filtered list per header, which
        -- is quadratic on a profession with many categories.
        local catCounts, subCounts = {}, {}
        for _, r in ipairs(filtered) do
            local c = r.category or "Other"
            catCounts[c] = (catCounts[c] or 0) + 1
            if r.subcategory then
                local k = c .. "|" .. r.subcategory
                subCounts[k] = (subCounts[k] or 0) + 1
            end
        end

        for _, r in ipairs(filtered) do
            local cat = r.category or "Other"
            local subcat = r.subcategory

            -- Category header
            if cat ~= lastCat then
                local catCount = catCounts[cat] or 0
                local catKey = cat
                local isCollapsed = state.collapsed[catKey] or false
                table.insert(displayList, {
                    isHeader = true,
                    headerType = "category",
                    headerKey = catKey,
                    name = cat,
                    count = catCount,
                    isCollapsed = isCollapsed,
                })
                lastCat = cat
                lastSubCat = "__NONE__"
            end

            -- Skip recipes (and subcategory headers) if category is collapsed
            if state.collapsed[cat] then
                -- skip
            else
                -- Subcategory header
                if subcat and subcat ~= lastSubCat then
                    local subKey = cat .. "|" .. subcat
                    local subCount = subCounts[subKey] or 0
                    local isSubCollapsed = state.collapsed[subKey] or false
                    table.insert(displayList, {
                        isHeader = true,
                        headerType = "subcategory",
                        headerKey = subKey,
                        name = subcat,
                        count = subCount,
                        isCollapsed = isSubCollapsed,
                    })
                    lastSubCat = subcat
                end

                -- Skip recipes if subcategory is collapsed
                local subKey = subcat and (cat .. "|" .. subcat) or nil
                if subKey and state.collapsed[subKey] then
                    -- skip
                else
                    table.insert(displayList, r)
                end

                -- Update lastSubCat for nil subcategory recipes
                if not subcat then
                    lastSubCat = "__NONE__"
                end
            end
        end
    elseif not (#favs > 0 and state.collapsed[REST_GROUP_KEY]) then
        for _, r in ipairs(filtered) do table.insert(displayList, r) end
    end

    state.recipes = displayList
end

function TSF:RefreshRecipeList()
    -- Any refresh, from wherever, retires a pending debounced search refresh.
    self._searchGen = (self._searchGen or 0) + 1

    -- Built once and handed to all three consumers; each used to build its
    -- own copy, so a refresh allocated the whole unknown-recipe table three
    -- times over.
    local unknown = self:GetUnknownForView()

    -- Prices.lua: one cost per recipe per refresh (Profit column, sort, loss filter)
    local PR = addon.Prices
    if PR then PR:ResetListCache() end
    -- the Vendor shuffle view needs prices on
    if state.showTab == "vendor" and not (PR and PR:Enabled()) then state.showTab = "known" end
    if PR then PR._unloaded = nil end
    self:LoadRecipes(unknown)
    -- a product the game hadn't loaded leaves its craft out of the Vendor
    -- shuffle view: look again, up to 3 times a second apart
    if state.showTab == "vendor" and PR and PR._unloaded then
        self._vendorRetry = (self._vendorRetry or 0) + 1
        if self._vendorRetry <= 3 then
            C_Timer.After(1, function()
                if self.frame and self.frame:IsShown() and state.showTab == "vendor" then self:RefreshRecipeList() end
            end)
        end
    else
        self._vendorRetry = 0
    end

    local maxScroll = math.max(0, #state.recipes - self:ListRows())
    self.scrollBar:SetMinMaxValues(0, maxScroll)
    if state.scrollOffset > maxScroll then
        state.scrollOffset = maxScroll
    end
    self.scrollBar:SetValue(state.scrollOffset)

    self:UpdateListRows()
    self:UpdateBottomBar(unknown)
    self:UpdateViewDropdown(unknown)

    if state.selected then
        local found = false
        for _, r in ipairs(state.recipes) do
            if not r.isHeader and r.name == state.selected then found = true; break end
        end
        if not found then
            -- Only clear selection if recipe is truly gone from the profession,
            -- not merely filtered out. Prevents random detail panel resets when
            -- TRADE_SKILL_UPDATE fires and difficulty/filter state diverges.
            -- A Missing recipe is never in allRecipes (you do not know it), so
            -- it counts as present while the profession's data has it.
            local data = RDB and RDB.data and RDB.data[state.profName]
            if not state.allRecipes[state.selected]
               and not (data and data[state.selected]) then
                state.selected = nil
                self:ClearDetailPanel()
                self:UpdateCraftBar()
            end
        end
    end
end

function TSF:RebuildAndRefresh()
    state.filterCat = "All"
    state.filterDiff = "All"
    state.filterSource = "All"
    state.filterMaterials = "All"
    state.sortBy = "Category"
    state.sortAsc = true
    if self.catDropdown then self.catDropdown:SetValue("All") end
    if self.diffDropdown then self.diffDropdown:SetValue("All") end
    if self.sourceDropdown then self.sourceDropdown:SetValue("All") end
    if self.materialsDropdown then self.materialsDropdown:SetValue("All") end
    if self.sortDropdown then self.sortDropdown:SetValue("Sort: Category ^", "Category") end
    self:RefreshRecipeList()
end

----------------------------------------------------------------------
-- Event handlers
----------------------------------------------------------------------
function TSF:AutoSelectFirst()
    for _, r in ipairs(state.recipes) do
        if not r.isHeader then
            state.selected = r.name
            self:UpdateListHighlights()
            self:RefreshDetailPanel()
            self:UpdateCraftBar()
            return
        end
    end
end

----------------------------------------------------------------------
-- Window state preservation (per-profession)
----------------------------------------------------------------------
TSF._savedStates = {}

-- Saved state is per profession AND per view. Keyed on the profession alone,
-- closing a guildmate's Tailoring wrote their selection and scroll offset
-- over your own, and the next time you opened your Tailoring you got theirs.
local function WindowStateKey(profName)
    -- A chat-linked window leaves _viewCharKey nil and _isStaticView false, so
    -- without its own slot it read and wrote YOUR "self" state: closing a
    -- guildmate's linked Tailoring overwrote your selection, filters and
    -- collapsed set, and opening theirs restored yours into their read-only list.
    local view = state._viewCharKey
        or (state._isStaticView and "static")
        or (state._isLinkedView and "linked")
        or "self"
    return profName .. "|" .. view
end

-- TEST-c: the states kept from the last session (UI/Main.lua KeepOn),
-- loaded the first time a window state is read or written, after login
function TSF:LoadKeptStates()
    if self._keptLoaded then return end
    self._keptLoaded = true
    local UI = addon.UI
    if not (UI and UI:KeepOn()) then return end
    local w = addon.db.windows and addon.db.windows[addon:PlayerKey()]
    if type(w) ~= "table" or type(w.states) ~= "table" then return end
    for k, v in pairs(w.states) do
        if self._savedStates[k] == nil and type(v) == "table" then self._savedStates[k] = v end
    end
end

-- At logout and /reload: this character's states into the saved settings,
-- or removed while keeping is off
function TSF:KeepStates()
    local UI = addon.UI
    if not UI then return end
    self:LoadKeptStates()
    if UI:KeepOn() then
        local w = UI:CharWindows()
        if w then w.states = self._savedStates end
    else
        local w = addon.db.windows and addon.db.windows[addon:PlayerKey()]
        if type(w) == "table" then w.states = nil end
    end
end

function TSF:SaveWindowState()
    if not addon.db.settings.rememberWindowState then return end
    self:LoadKeptStates()
    local prof = state.profName
    if not prof then return end

    self._savedStates[WindowStateKey(prof)] = {
        selected     = state.selected,
        scrollOffset = state.scrollOffset,
        showTab      = state.showTab,
        filterCat    = state.filterCat,
        filterDiff   = state.filterDiff,
        filterSource = state.filterSource,
        filterMaterials = state.filterMaterials,
        sortBy       = state.sortBy,
        sortAsc      = state.sortAsc,
        searchText   = state.searchText,
        collapsed    = state.collapsed,
        calcOpen     = self.calcPanel and self.calcPanel:IsShown() or false,
    }
end

-- The recipe list's start filters, sort and search
function TSF:DefaultFilters()
    state.filterCat    = "All"
    state.filterDiff   = "All"
    state.filterSource = "All"
    state.filterMaterials = "All"
    state.sortBy       = "Category"
    state.sortAsc      = true
    state.searchText   = ""
end

-- The search box and the menus show the filters
function TSF:SyncFilterWidgets()
    if self.searchBox then self.searchBox:SetText(state.searchText or "") end
    if self.catDropdown then self.catDropdown:SetValue(state.filterCat or "All") end
    if self.diffDropdown then self.diffDropdown:SetValue(state.filterDiff or "All") end
    if self.sourceDropdown then self.sourceDropdown:SetValue(state.filterSource or "All") end
    if self.materialsDropdown then self.materialsDropdown:SetValue(state.filterMaterials or "All") end
    if self.sortDropdown then
        local arrow = state.sortAsc and " ^" or " v"
        self.sortDropdown:SetValue("Sort: " .. (state.sortBy or "Category") .. arrow, state.sortBy or "Category")
    end
end

-- 2.2.8, Reset window layout (UI:ResetWindowLayout): every kept state of
-- this session goes, and an open profession goes back to its start
-- filters at once; else closing it would save them again. Its selected
-- recipe, open headings and view stay.
function TSF:ResetKeptStates()
    self._savedStates = {}
    self._keptLoaded = true
    if not (self.frame and state.profName) then return end
    self:DefaultFilters()
    state.scrollOffset = 0
    self:SyncFilterWidgets()
    self:RefreshRecipeList()
end

-- Call AFTER state._viewCharKey / state._isStaticView are set for the view
-- being opened, so the key matches the one SaveWindowState wrote.
function TSF:RestoreWindowState(profName)
    if not addon.db.settings.rememberWindowState then return false end
    self:LoadKeptStates()
    local saved = self._savedStates[WindowStateKey(profName)]
    if not saved then return false end

    state.selected     = saved.selected
    state.scrollOffset = saved.scrollOffset
    state.showTab      = saved.showTab
    state.filterCat    = saved.filterCat
    state.filterDiff   = saved.filterDiff
    state.filterSource = saved.filterSource or "All"
    state.filterMaterials = saved.filterMaterials or "All"
    state.sortBy       = saved.sortBy
    -- Migrate removed sort options from older versions
    if state.sortBy == "Skill Req" or state.sortBy == "Craftable" or state.sortBy == "Difficulty" then
        state.sortBy = "Skill-ups"
    end
    state.sortAsc      = saved.sortAsc
    state.searchText   = saved.searchText
    state.collapsed    = saved.collapsed or {}
    state._restoreCalc = saved.calcOpen or false
    return true
end

----------------------------------------------------------------------
-- Live recipe scrape: rebuilds state.allRecipes / state.recipeOrder from
-- the game's own trade-skill or craft list.
--
-- ONE function for both the first open and every later refresh, because two
-- copies drifted: the refresh copy dropped spellID (killing enchant
-- tooltips and rod lines from the first CRAFT_UPDATE onward) and both
-- dropped the craft window's numAvail, which left every item-producing
-- enchant reading "0 (missing reagents)" with a full bag of shards and its
-- Craft buttons disabled.
--
-- Counts: GetTradeSkillInfo returns numAvailable 3rd, GetCraftInfo 4th.
-- Item-less recipes (enchants) legitimately report 0 from both, and the
-- ReagentCraftCount fallback in UpdateCraftBar / RefreshDetailPanel /
-- UpdateListRows still covers those.
----------------------------------------------------------------------
local function scrapeRecipes(isCraft)
    state.allRecipes  = {}
    state.recipeOrder = {}

    -- One enumeration for both windows, shared with the Scanner (see
    -- Source/Classic.lua). Header rows are already excluded.
    local win = addon.Source:ReadOpenWindow(isCraft)
    for _, row in ipairs(win.rows) do
        -- Locale-stable spellID from the recipe link (enchant:/spell:),
        -- same as the Scanner. Needed so item-less recipes (enchants)
        -- resolve their static entry -> real tooltip + rod requirement.
        local recipeLink = row.recipeLink
        local spellID = recipeLink and tonumber(recipeLink:match("enchant:(%d+)") or recipeLink:match("spell:(%d+)") or "")

        local reagents = {}
        for _, rg in ipairs(row.reagents) do
            table.insert(reagents, {
                itemID = addon:ItemIDFromLink(rg.link),
                name   = rg.name,
                count  = rg.count,
                icon   = rg.icon,
            })
        end

        state.allRecipes[row.name] = {
            index    = row.index,
            itemID   = addon:ItemIDFromLink(row.itemLink),
            spellID  = spellID,
            itemLink = row.itemLink,
            recipeLink = recipeLink,
            icon     = row.icon,
            difficulty = row.difficulty,
            numAvail = row.numAvail or 0,
            reagents = reagents,
            category = row.category,
        }
        table.insert(state.recipeOrder, row.name)
    end
    return win.itemsPending
end

-- Some reagent names were still loading: read the window again shortly, a
-- few times at most. (The Scanner retries its own store the same way.)
function TSF:RetryPendingItems()
    if self._itemRetryArmed then return end
    self._itemRetries = (self._itemRetries or 0) + 1
    if self._itemRetries > ITEM_RETRY_MAX then return end
    self._itemRetryArmed = true
    C_Timer.After(ITEM_RETRY_DELAY, function()
        self._itemRetryArmed = false
        if not (self.frame and self.frame:IsShown()) or state.isCraftWindow
           or state._viewCharKey or state._isStaticView then
            return
        end
        self:OnTradeSkillShow()
    end)
end

----------------------------------------------------------------------
-- Open profession window
----------------------------------------------------------------------
function TSF:OpenWith(profName, rank, maxRank, isCraft)
    if self:WaitToShow(profName .. " opens", function()
        if isCraft then self:OnCraftShow() else self:OnTradeSkillShow() end
    end) then return end
    -- a profession opening (Back, or another one) ends a park; the parked
    -- one coming back keeps its quantity (ResetQtyOnPick)
    local resumed = self._unparking or (self._parked and self._parked.prof == profName)
    self._unparking = nil
    if self._parked then self:EndPark(false) end
    -- Close the /pb main window if open (mutual exclusion)
    if addon.UI and addon.UI.frame and addon.UI.frame:IsShown() then
        addon.UI:Hide()
    end

    -- Ensure all content panels are visible (may have been hidden
    -- by settings view in a previous session)
    self:EnsureFrame()
    self:RestoreContentPanels()

    -- A fresh window means any craft we were tracking is over, except the
    -- profession being crafted coming back (Back, its icon in the main
    -- window): the game kept crafting behind the main window, so the box
    -- keeps counting down (Kluga; 2.2.0 TEST-c, m4ru found the way in game)
    if not self:IsCraftingIn(profName, isCraft) then self:StopCraftTracking() end
    if not resumed then self._qtyKey = nil end

    state.profName      = profName
    state.skillLevel    = rank or 0
    state.maxSkill      = maxRank or addon:SkillCap()
    state.isCraftWindow = isCraft or false
    -- One backend session at a time. Opening Enchanting leaves a Tailoring
    -- session live (and vice versa); PB only ever shows one, so close the
    -- other. Done AFTER isCraftWindow is set, so the close event it raises
    -- is recognised as a background session and does not hide PB.
    if addon.Source:IsSessionOpen(not state.isCraftWindow) then
        addon.Source:CloseWindow(not state.isCraftWindow)
    end
    state.allRecipes    = {}
    state.recipeOrder   = {}
    state._isStaticView = false
    state._viewCharKey  = nil

    -- Try to restore saved UI state for this profession
    local restored = self:RestoreWindowState(profName)
    if not restored then
        state.selected     = nil
        state.scrollOffset = 0
        state.showTab      = "known"
        self:DefaultFilters()
        state.collapsed    = {}
    end

    self._itemRetries = 0
    local itemsPending = scrapeRecipes(isCraft)

    self:UpdateSkillBar()

    self:SyncFilterWidgets()
    self:RefreshRecipeList()

    if restored and state.selected then
        -- Verify the saved selection still exists in the recipe list
        local found = false
        for _, r in ipairs(state.recipes) do
            if not r.isHeader and r.name == state.selected then
                found = true
                break
            end
        end
        if found then
            self:UpdateListHighlights()
            self:RefreshDetailPanel()
            self:UpdateCraftBar()
            -- Restore scroll position
            if self.scrollBar then
                self.scrollBar:SetValue(state.scrollOffset or 0)
            end
        else
            state.selected = nil
            self:AutoSelectFirst()
        end
    else
        self:AutoSelectFirst()
    end

    PlaySound(SOUNDKIT.IG_SPELLBOOK_OPEN)
    if not (InCombatLockdown() and self.frame:IsShown()) then
        self.frame:Show()
    end
    if itemsPending then self:RetryPendingItems() end

    -- Restore material calc if it was open when we last closed
    if state._restoreCalc then
        state._restoreCalc = false
        if not self.calcPanel then
            self:BuildCalcPanel()
        end
        self:RefreshCalcPanel()
        self.calcPanel:Show()
        self:UpdateCalcBtnState()
    end

    -- Restore bags that were open before the profession window opened.
    -- Use OpenAllBags() rather than individual OpenBag() calls because
    -- all-in-one bag addons (ElvUI, Bagnon, etc.) hook OpenAllBags but
    -- may ignore individual OpenBag calls.
    if self._savedBagState and next(self._savedBagState) then
        self._savedBagState = nil
        C_Timer.After(0.25, function()
            local S = addon.Source
            if not S.MayReopenBags or S:MayReopenBags() then OpenAllBags() end
            -- Resume the bag-state tracker
            if self._bagTracker and self._bagTrackerUpdate then
                self._bagTracker:SetScript("OnUpdate", self._bagTrackerUpdate)
            end
        end)
    else
        self._savedBagState = nil
        -- Resume the bag-state tracker
        if self._bagTracker and self._bagTrackerUpdate then
            self._bagTracker:SetScript("OnUpdate", self._bagTrackerUpdate)
        end
    end
end

----------------------------------------------------------------------
-- A list the game's session doesn't feed (a greyed-out profession, a
-- character's stored recipes) closes your open profession, after the
-- state says what PB shows (TRADE_CLOSE then leaves the window as it is).
-- Left open behind it, its icon did nothing on WoW: Forever, where the
-- game doesn't reopen what is open, and closed it on TBC Anniversary,
-- where the icon's /cast toggles, so it took a second click (m4ru
-- 2026-11-11).
----------------------------------------------------------------------
function TSF:CloseSessionsForView()
    for _, isCraft in ipairs({ false, true }) do
        if addon.Source:IsSessionOpen(isCraft) then addon.Source:CloseWindow(isCraft) end
    end
end

----------------------------------------------------------------------
-- Open a profession the player doesn't know (static DB only)
-- Shows only missing recipes, no live game data, no skill bar.
----------------------------------------------------------------------
function TSF:OpenWithStatic(profName)
    if self:WaitToShow(profName .. " opens", function() self:OpenWithStatic(profName) end) then return end
    -- leaving the parked profession for a read-only list: its session closes
    if self._parked then self:EndPark(true) end
    if not RDB or not RDB.data[profName] then return end

    -- Close the /pb main window if open (mutual exclusion)
    if addon.UI and addon.UI.frame and addon.UI.frame:IsShown() then
        addon.UI:Hide()
    end

    self:EnsureFrame()
    self:RestoreContentPanels()
    self:StopCraftTracking()
    self._qtyKey = nil

    state.profName      = profName
    -- A static browse has no client skill line, so the canonical name IS
    -- the display name.
    state.profDisplayName = nil
    state._isLinkedView = false
    state.skillLevel    = 0
    state.maxSkill      = 0
    state.isCraftWindow = false
    state.allRecipes    = {}
    state.recipeOrder   = {}
    state.selected      = nil
    state.scrollOffset  = 0
    state.showTab       = "missing"
    state.filterCat     = "All"
    state.filterDiff    = "All"
    state.filterSource  = "All"
    state.filterMaterials = "All"
    state.sortBy        = "Category"
    state.sortAsc       = true
    state.searchText    = ""
    state.collapsed     = {}
    state._isStaticView = true
    state._viewCharKey  = nil
    self:CloseSessionsForView()

    -- Skill bar: show profession name but hide the progress bar
    if self.titleText then self.titleText:SetText(profName) end
    if self.skillBar then
        self.skillBar:SetMinMaxValues(0, 1)
        self.skillBar:SetValue(0)
        self.skillBarText:SetText(profName .. ": Not learned")
    end
    self:UpdateProfessionTabs()
    self:UpdateLinkButton()

    -- Restore UI widgets to defaults
    if self.searchBox then self.searchBox:SetText("") end
    if self.catDropdown then self.catDropdown:SetValue("All") end
    if self.diffDropdown then self.diffDropdown:SetValue("All") end
    if self.sourceDropdown then self.sourceDropdown:SetValue("All") end
    if self.materialsDropdown then self.materialsDropdown:SetValue("All") end
    if self.sortDropdown then
        self.sortDropdown:SetValue("Sort: Category ^", "Category")
    end
    self:RefreshRecipeList()
    self:AutoSelectFirst()

    PlaySound(SOUNDKIT.IG_SPELLBOOK_OPEN)
    if not (InCombatLockdown() and self.frame:IsShown()) then
        self.frame:Show()
    end
end

----------------------------------------------------------------------
-- Open a profession as viewed by a specific alt or friend.
-- Loads their stored data from DataStore and renders it with
-- difficulty colors relative to their skill level.
----------------------------------------------------------------------
-- The Shuffle tab changed the minimum: Settings' dropdown and the Vendor
-- shuffle view follow
function TSF:SyncShuffleMin()
    local P = addon.Prices
    if self.shuffleMinDD and P then self.shuffleMinDD:SetValue(P:ShuffleMinLabel(P:ShuffleMin())) end
    if self.frame and self.frame:IsShown() and state.showTab == "vendor" then self:RefreshRecipeList() end
end

-- Open a character's profession on one recipe, in the Vendor shuffle
-- view (the Shuffle tab, 2.2.0): their read-only view, or your own
-- character's. A filter that would hide the recipe is cleared.
-- vendorView: false to keep the View (Crates and writs: the requested
-- item's recipe need not be a vendor shuffle); the Shuffle tab's rows open
-- in View: Vendor shuffle
function TSF:OpenRecipeFor(charKey, profName, recipeName, vendorView)
    if self:WaitToShow(recipeName .. " opens", function() self:OpenRecipeFor(charKey, profName, recipeName, vendorView) end) then return end
    -- your own character: the live profession when the game has it open, or
    -- can open it (WoW: Forever); otherwise your saved list, which says to
    -- open the profession to craft (TEST-a5, m4ru)
    if addon:SameKey(charKey, addon:PlayerKey()) and self:OpenOwnLive(profName, recipeName, vendorView) then return end
    self:OpenWithCharacter(charKey, profName)
    if not (self.frame and self.frame:IsShown()) then return end
    self:SelectRecipeForView(recipeName, vendorView)
end

-- Select `recipeName` in the shown list, in the Vendor shuffle View while
-- prices show (vendorView false: the View as it is): a search or filter
-- that hides it is cleared, a View without it goes to Known, then All, and
-- the list scrolls to it. True when it was found.
function TSF:SelectRecipeForView(recipeName, vendorView)
    local P = addon.Prices
    if vendorView ~= false and P and P:Enabled() then state.showTab = "vendor" end
    local function find()
        for i, r in ipairs(state.recipes) do
            if not r.isHeader and r.name == recipeName then return i end
        end
    end
    self:RefreshRecipeList()
    local idx = find()
    if not idx then
        state.searchText = ""
        if self.searchBox then self.searchBox:SetText("") end
        state.filterCat, state.filterDiff = "All", "All"
        if self.catDropdown then self.catDropdown:SetValue("All") end
        if self.diffDropdown then self.diffDropdown:SetValue("All") end
        self:RefreshRecipeList()
        idx = find()
    end
    -- not in this View (a crate's item in Vendor shuffle, a known recipe in
    -- Missing): Known, then All (TEST-b)
    for _, tab in ipairs({ "known", "all" }) do
        if idx or state._isStaticView then break end
        if state.showTab ~= tab then
            state.showTab = tab
            self:RefreshRecipeList()
            idx = find()
        end
    end
    if not idx then return false end
    state.scrollOffset = math.max(0, math.min(idx - 1, #state.recipes - self:ListRows()))
    self.scrollBar:SetValue(state.scrollOffset)
    state.selected = recipeName
    self:UpdateListRows()
    self:UpdateListHighlights()
    self:RefreshDetailPanel()
    self:UpdateCraftBar()
    return true
end

function TSF:OpenWithCharacter(charKey, profName)
    if self:WaitToShow(profName .. " opens", function() self:OpenWithCharacter(charKey, profName) end) then return end
    if self._parked then self:EndPark(true) end
    if not RDB or not RDB.data[profName] then return end
    if not DS then return end

    local charData = DS:GetCharacter(charKey)
    if not charData then return end
    local profData = charData.professions and charData.professions[profName]
    if not profData then return end

    -- Close the /pb main window if open (mutual exclusion)
    if addon.UI and addon.UI.frame and addon.UI.frame:IsShown() then
        addon.UI:Hide()
    end

    self:EnsureFrame()
    self:RestoreContentPanels()
    self:StopCraftTracking()
    self._qtyKey = nil

    local skill = profData.level or profData.skillLevel or 0
    local maxSkill = profData.maxLevel or profData.maxSkill or addon:SkillCap()

    state.profName      = profName
    -- Stored professions are keyed by the canonical English name.
    state.profDisplayName = nil
    state._isLinkedView = false
    state.skillLevel    = skill
    state.maxSkill      = maxSkill
    state.isCraftWindow = false
    state.allRecipes    = {}
    state.recipeOrder   = {}
    state.selected      = nil
    state.scrollOffset  = 0
    state.showTab       = "known"
    state.filterCat     = "All"
    state.filterDiff    = "All"
    state.filterSource  = "All"
    state.filterMaterials = "All"
    state.sortBy        = "Category"
    state.sortAsc       = true
    state.searchText    = ""
    state.collapsed     = {}
    state._isStaticView = false
    state._viewCharKey  = charKey
    self:CloseSessionsForView()

    -- Populate known recipes from stored character data
    local staticProf = RDB.data[profName] or {}
    local charBags = charData.inventory and charData.inventory.bags or {}
    local charBank = charData.inventory and charData.inventory.bank or {}

    if profData.recipes then
        for recipeName, recipeInfo in pairs(profData.recipes) do
            -- Resolve the static recipe entry by locale-stable spellID first,
            -- then by name. A friend's synced recipe names (and any non-enUS
            -- client) won't match the English static keys; enchants are the
            -- worst-hit since itemID 0 gives no item tooltip to fall back on.
            -- Mirrors the spellID-first matching in RDB:GetUnknownRecipes.
            local recipeSpellID = recipeInfo and recipeInfo.spellID
            local staticEntry = staticProf[recipeName]
            if not staticEntry and recipeSpellID then
                staticEntry = RDB:GetRecipeBySpell(recipeSpellID)
            end
            local sr = staticEntry and staticEntry.skillRange or nil
            local diff = DiffFromSkillRange(sr, skill)

            local itemID = staticEntry and staticEntry.itemID or nil
            -- Prefer the character's own scanned icon + link (alts scan
            -- these; a friend's sync carries only recipe names). Fall back
            -- to the static item icon, then a generic icon so item-less
            -- recipes (enchants) never render as broken question marks.
            local itemLink = recipeInfo and recipeInfo.itemLink or nil
            local icon = recipeInfo and recipeInfo.icon or nil
            if not icon and itemID and itemID ~= 0 then
                icon = GetItemIcon(itemID)
            end
            -- Item-less recipes (enchants) have no itemID, so resolve the real
            -- icon from the locale-stable spellID a remote sync carries. Without
            -- this, the generic scroll below is baked into entry.icon and defeats
            -- the row render's own GetSpellTexture(spellID) fallback.
            if not icon and recipeSpellID and GetSpellTexture then
                icon = GetSpellTexture(recipeSpellID)
            end
            if not icon then
                icon = "Interface\\Icons\\INV_Scroll_03"
            end

            -- Compute craftable count from their inventory
            local reagents = staticEntry and staticEntry.reagents or {}
            local numAvail = TSF:MaterialsCanMake(reagents, function(id)
                return (charBags[id] or 0) + (charBank[id] or 0)
            end)
            -- Skip vendor items: the same count with the vendor items left out
            local numAvailSkip = TSF:VendorSkipCount(reagents, function(id)
                return (charBags[id] or 0) + (charBank[id] or 0)
            end)

            state.allRecipes[recipeName] = {
                difficulty  = diff,
                icon        = icon,
                itemID      = itemID,
                itemLink    = itemLink,
                numAvail    = numAvail,
                numAvailSkip = numAvailSkip,
                reagents    = reagents,
                skillReq    = LearnLevelFor(recipeName, staticEntry and staticEntry.skillReq or nil,
                                            recipeSpellID or (staticEntry and staticEntry.spellID)),
                skillRange  = sr,
                spellID     = recipeSpellID or (staticEntry and staticEntry.spellID),
                index       = nil, -- no live game index
                isKnown     = true,
            }
            table.insert(state.recipeOrder, recipeName)
        end
        -- Sort recipe order alphabetically for consistent display
        table.sort(state.recipeOrder)
    end

    -- Skill bar: show character name + profession + skill
    local shortName = addon:ShortName(charKey)
    local classColor = addon:ClassColor(charData.class or "WARRIOR")
    if self.skillBar then
        self.skillBar:SetMinMaxValues(0, maxSkill)
        self.skillBar:SetValue(skill)
        self.skillBarText:SetText(classColor .. shortName .. "|r: " .. profName .. " " .. skill .. "/" .. maxSkill)
    end
    self:UpdateProfessionTabs()
    self:UpdateLinkButton()

    -- Restore UI widgets to defaults
    if self.searchBox then self.searchBox:SetText("") end
    if self.catDropdown then self.catDropdown:SetValue("All") end
    if self.diffDropdown then self.diffDropdown:SetValue("All") end
    if self.sourceDropdown then self.sourceDropdown:SetValue("All") end
    if self.materialsDropdown then self.materialsDropdown:SetValue("All") end
    if self.sortDropdown then
        self.sortDropdown:SetValue("Sort: Category ^", "Category")
    end
    self:RefreshRecipeList()
    self:AutoSelectFirst()

    PlaySound(SOUNDKIT.IG_SPELLBOOK_OPEN)
    if not (InCombatLockdown() and self.frame:IsShown()) then
        self.frame:Show()
    end
end

-- Translate a skill-line name to the English key PB stores everything under.
-- GetTradeSkillLine / GetCraftDisplaySkillLine return the LOCALIZED name, so
-- without this the whole static-DB half of the window (missing list, static
-- categories, skill ranges, cooldowns, the active tab highlight) is dead on
-- a non-enUS client, and the "Mining" -> "Smelting" remap below never fires.
local function CanonicalProf(name)
    local Sc = addon.Scanner
    if Sc and Sc.Canonicalize then
        return Sc:Canonicalize(name) or name
    end
    return name
end

-- Is this window a chat-linked view of somebody else's profession? Nothing
-- in it is craftable, and Scanner must not write it to the local character.
local function LinkedView(isCraft)
    return addon.Source:IsLinked(isCraft)
end

function TSF:OnTradeSkillShow()
    local rawName, rank, maxRank = addon.Source:GetOpenSkillLine(false)
    if not rawName or rawName == "UNKNOWN" then return end
    self._awaitingTradeList = nil
    self:HideSharedFrames()
    local profName = CanonicalProf(rawName)
    -- TBCCA returns "Mining" from GetTradeSkillLine() when the Smelting
    -- window is open. PB's static DB is registered under "Smelting".
    if profName == "Mining" and addon.Source.MINING_IS_SMELTING ~= false then
        profName = "Smelting"
    end

    state.profDisplayName = rawName
    state._isLinkedView = LinkedView(false)
    state._linkedName = addon.Source:LinkedName(false)

    -- If already showing this profession, just refresh data in place
    -- without resetting filters/sort/scroll (TRADE_SKILL_UPDATE fires often).
    -- A character's stored list of the same profession is not it: the live
    -- one opens (2.1.1)
    if self.frame and self.frame:IsShown() and state.profName == profName
       and not state.isCraftWindow and not state._viewCharKey and not state._isStaticView then
        self:RefreshTradeData(profName, rank, maxRank, false)
        self:ApplyPendingSelect()
        return
    end

    self:OpenWith(profName, rank, maxRank, false)
    self:ApplyPendingSelect()
end

function TSF:OnCraftShow()
    -- No crafts means no session: a _pendingOpen replayed after combat can
    -- land here once the craft window has already closed, and without this
    -- it would open an empty window with a 0/375 skill bar.
    if addon.Source:CraftCount() == 0 then return end
    -- Beast Training is Blizzard's window, not PB's. Without this, its empty
    -- skill-line name fell through to the "Enchanting" default below and PB
    -- opened a fake Enchanting window full of pet abilities.
    if addon.Source:IsPetTraining() then return end

    local rawName, rank, maxRank = addon.Source:GetOpenSkillLine(true)
    if not rawName or rawName == "" then rawName = "Enchanting" end
    local profName = CanonicalProf(rawName)

    state.profDisplayName = rawName
    state._isLinkedView = LinkedView(true)
    state._linkedName = addon.Source:LinkedName(true)

    -- If already showing this profession, just refresh data in place
    if self.frame and self.frame:IsShown() and state.profName == profName
       and state.isCraftWindow then
        self:RefreshTradeData(profName, rank or 0, maxRank or addon:SkillCap(), true)
        return
    end

    self:OpenWith(profName, rank or 0, maxRank or addon:SkillCap(), true)
end

-- Mining's window is Smelting on TBC Anniversary: one name for comparing
local function SameProf(a, b)
    local function n(x) return x == "Mining" and "Smelting" or x end
    return a ~= nil and n(a) == n(b)
end

-- The profession the game has open on one channel, by PB's name, or nil
local function OpenProfName(isCraft)
    if not addon.Source:IsSessionOpen(isCraft) then return nil end
    local raw = addon.Source:GetOpenSkillLine(isCraft)
    if not raw or raw == "" or raw == "UNKNOWN" then return nil end
    return CanonicalProf(raw)
end

-- A Shuffle row of your own character's recipe (TEST-a5): show the live
-- profession with the recipe selected. Open in the game: shown at once.
-- WoW: Forever opens it by skill line, and the recipe is selected when its
-- list arrives (ApplyPendingSelect). False when neither works (TBC
-- Anniversary with the profession closed): the caller shows your saved list.
function TSF:OpenOwnLive(profName, recipeName, vendorView)
    for _, isCraft in ipairs({ false, true }) do
        if SameProf(OpenProfName(isCraft), profName) then
            if isCraft then self:OnCraftShow() else self:OnTradeSkillShow() end
            if self.frame and self.frame:IsShown() and not state._viewCharKey
               and SameProf(state.profName, profName) then
                self:SelectRecipeForView(recipeName, vendorView)
                return true
            end
        end
    end
    -- The game refuses to open one while you're dead: your saved list
    if IsDead() then return false end
    local S = addon.Source
    local skillLine = S.TabSkillLine and S:TabSkillLine(profName == "Smelting" and "Mining" or profName)
    if skillLine and S.OpenProfession then
        self._pendingSelect = { prof = profName, recipe = recipeName, vendorView = vendorView,
                                at = GetTime and GetTime() or 0 }
        S:OpenProfession(skillLine)
        return true
    end
    return false
end

-- The recipe a Shuffle row asked for, selected once its profession shows
-- (10 seconds at most)
function TSF:ApplyPendingSelect()
    local p = self._pendingSelect
    if not p then return end
    if (GetTime and GetTime() or 0) - p.at > 10 then self._pendingSelect = nil; return end
    if not (self.frame and self.frame:IsShown()) or state._viewCharKey or state._isStaticView
       or not SameProf(state.profName, p.prof) then return end
    if self:SelectRecipeForView(p.recipe, p.vendorView) then
        self._pendingSelect = nil
        if p.qty then self:SetJumpQty(p.qty) end
    end
end

----------------------------------------------------------------------
-- Click a material to go to its recipe (2.2.0, GitHub #13, philippeop;
-- REAGENT-JUMP-scope.md). A material a recipe makes: in the list on show
-- (your open profession, or the saved list you're viewing), else, from
-- your own open profession, one of your other professions. WoW: Forever
-- opens that profession; TBC Anniversary can't open one from a click, so
-- there the tooltip names it.
----------------------------------------------------------------------

-- The recipe you know (in your saved data) by its name, or by its spell
-- when the saved name is another language's: the name the list shows
local function KnownName(charData, profName, recipeName)
    local p = charData and charData.professions and charData.professions[profName]
    local known = p and p.recipes
    if not known then return nil end
    if known[recipeName] then return recipeName end
    local info = RDB and RDB.data[profName] and RDB.data[profName][recipeName]
    local sid = info and info.spellID
    if sid then
        for name, r in pairs(known) do
            if type(r) == "table" and r.spellID == sid then return name end
        end
    end
    return nil
end

-- Where a click on this material goes: { prof, name } in the list on
-- show, or { prof, name, other = true, canOpen } for another of your
-- professions. nil when nothing you know makes it.
function TSF:MaterialTarget(itemID)
    if not itemID or itemID == 0 then return nil end
    local names = {}
    for name, r in pairs(state.allRecipes or {}) do
        if r.itemID == itemID and r.isKnown ~= false and name ~= state.selected then names[#names + 1] = name end
    end
    table.sort(names)
    if names[1] then return { prof = state.profName, name = names[1] } end
    -- another profession: from your own open profession only, never from
    -- an alt's or a friend's list
    if state._viewCharKey or state._isStaticView then return nil end
    local me = DS and DS:GetCharacter(addon:PlayerKey())
    for _, e in ipairs(RDB and RDB:GetRecipesForItem(itemID) or {}) do
        if not SameProf(e.profName, state.profName) then
            local name = KnownName(me, e.profName, e.recipeName)
            if name then
                local S = addon.Source
                local line = S.TabSkillLine and S.OpenProfession
                    and S:TabSkillLine(e.profName == "Smelting" and "Mining" or e.profName)
                return { prof = e.profName, name = name, other = true, canOpen = line ~= nil }
            end
        end
    end
    return nil
end

-- The crafts it takes to have `need` of the material: what your bags
-- lack, over what one craft makes, rounded up; and the same counting your
-- bank (PB's copy of it), as Can make counts it
function TSF:CraftsForMaterial(target, itemID, need)
    local data = RDB and RDB.data[target.prof] and RDB.data[target.prof][target.name]
    local yield = tonumber(data and data.yield) or 1
    if yield < 1 then yield = 1 end
    local bags = GetItemCount(itemID) or 0
    local me = DS and DS:GetCharacter(addon:PlayerKey())
    local inv = me and me.inventory
    local bank = inv and inv.bankScanned and inv.bank and inv.bank[itemID] or 0
    return math.ceil(math.max(0, need - bags) / yield), math.ceil(math.max(0, need - bags - bank) / yield)
end

-- The quantity on show: the Craft box on your own profession, the order
-- box on someone's list
function TSF:JumpQtyBox()
    if state._viewCharKey then return self.composerQty end
    return self.qtyBox
end

-- What the recipe on show takes of a Reagents row's material, for the
-- quantity in its box
function TSF:MaterialNeed(row)
    local box = self:JumpQtyBox()
    local qty = box and tonumber(box:GetText()) or 1
    if qty < 1 then qty = 1 end
    return (row.perCraft or 1) * qty
end

-- A recipe picked, or the window opened: the quantity starts at 1, as
-- Blizzard's TradeSkillFrame_SetSelection and OnShow set it. A batch that
-- is running keeps its count; a jump and Back fill theirs after this.
function TSF:ResetQtyOnPick()
    local key = tostring(state.profName) .. "|" .. tostring(state._viewCharKey) .. "|" .. tostring(state.selected)
    if key == self._qtyKey then return end
    self._qtyKey = key
    local box = self:JumpQtyBox()
    if not box or (box == self.qtyBox and self._craftingActive) then return end
    box:SetText("1")
end

-- Fill the quantity after a jump; a batch that is running keeps its count
function TSF:SetJumpQty(n)
    local box = self:JumpQtyBox()
    if not box or (box == self.qtyBox and self._craftingActive) then return end
    box:SetText(tostring(math.max(1, tonumber(n) or 1)))
end

-- The material's tooltip lines: where a click goes and how many to craft
-- (need: what the recipe on show takes of it, for its quantity). The
-- target when a click goes there, else nil.
function TSF:AddMaterialHint(tip, itemID, need)
    local t = self:MaterialTarget(itemID)
    if not t then return nil end
    if t.other and not t.canOpen then
        tip:AddLine("Made with " .. t.prof .. ": " .. t.name, 0.5, 0.5, 0.5)
        return nil
    end
    tip:AddLine("Click: go to " .. t.name .. (t.other and (" (" .. t.prof .. ")") or ""), 0.5, 0.5, 0.5)
    local crafts, withBank = self:CraftsForMaterial(t, itemID, need)
    local line = crafts > 0 and ("Needs " .. crafts .. " crafted") or "You have enough"
    if withBank < crafts then
        line = line .. "|cff3fc7ff, " .. (withBank > 0 and withBank or "none") .. " with bank|r"
    end
    tip:AddLine(line, 0.5, 0.5, 0.5)
    return t
end

-- Go to the recipe that makes the material, with the crafts you still
-- need in the quantity box; "Back" returns. True when it went.
function TSF:JumpToMaterial(itemID, need)
    local t = self:MaterialTarget(itemID)
    if not t or (t.other and not t.canOpen) then return false end
    local crafts = self:CraftsForMaterial(t, itemID, need)
    local box = self:JumpQtyBox()
    self._jumpStack = self._jumpStack or {}
    local stack = self._jumpStack
    stack[#stack + 1] = { prof = state.profName, name = state.selected, view = state._viewCharKey,
                          qty = box and box:GetText() or nil,
                          child = { prof = t.prof, name = t.name, view = not t.other and state._viewCharKey or nil } }
    while #stack > 10 do table.remove(stack, 1) end
    if t.other then
        self:OpenRecipeFor(addon:PlayerKey(), t.prof, t.name, false)
        local p = self._pendingSelect
        if p and SameProf(p.prof, t.prof) and p.recipe == t.name then
            p.qty = math.max(1, crafts)
            return true
        end
    else
        self:SelectRecipeForView(t.name, false)
    end
    self:SetJumpQty(crafts)
    return true
end

-- "Back": the recipe the last jump came from, and its quantity
function TSF:JumpBack()
    local stack = self._jumpStack
    local b = stack and stack[#stack]
    if not b then return end
    stack[#stack] = nil
    if SameProf(b.prof, state.profName) and b.view == state._viewCharKey then
        self:SelectRecipeForView(b.name, false)
        self:SetJumpQty(b.qty)
        return
    end
    self:OpenRecipeFor(addon:PlayerKey(), b.prof, b.name, false)
    local p = self._pendingSelect
    if p and SameProf(p.prof, b.prof) and p.recipe == b.name then
        p.qty = b.qty
    else
        self:SetJumpQty(b.qty)
    end
end

-- The Back button under Share, while the recipe on show is the one
-- the last jump went to; anything else clears the trail (a jump to
-- another profession waits for it to open)
function TSF:ShowBackLine()
    local btn = self.detBack
    if not btn then return end
    btn:Hide()
    local stack = self._jumpStack
    local top = stack and stack[#stack]
    if not top then return end
    local c = top.child
    if not (SameProf(c.prof, state.profName) and c.name == state.selected and c.view == state._viewCharKey) then
        if not self._pendingSelect then self._jumpStack = nil end
        return
    end
    btn.backTo = top.name
    btn:Show()
end

----------------------------------------------------------------------
-- Lightweight data refresh (preserves all UI state)
----------------------------------------------------------------------
function TSF:RefreshTradeData(profName, rank, maxRank, isCraft)
    -- Skip full rebuild while actively crafting to avoid interrupting
    -- the craft queue and resetting the UI mid-sequence
    if self._craftingActive then return end

    state.skillLevel = rank or 0
    state.maxSkill   = maxRank or addon:SkillCap()

    local itemsPending = scrapeRecipes(isCraft)

    self:UpdateSkillBar()
    self:RefreshRecipeList()
    self:UpdateListHighlights()
    self:RefreshDetailPanel(true)
    self:UpdateCraftBar()
    if itemsPending then self:RetryPendingItems() end
end

-- fromEvent = true when called from the game's TRADE_SKILL_CLOSE /
-- CRAFT_CLOSE handler (the backend is already closed, so OnHide must NOT
-- call CloseTradeSkill again). When called from navigation (nav strip,
-- /pb, manual close), fromEvent is nil/false, so OnHide DOES close the
-- backend -- otherwise it stays open and the action-bar profession
-- button's next cast just toggles it shut instead of reopening PB.
function TSF:Hide(fromEvent)
    -- the game blocks it in combat: it closes when combat ends
    if self.frame and self.frame:IsShown()
       and self:WaitForCombat("The profession window closes", function() self:Hide(fromEvent) end) then
        return
    end
    -- Save window state for this profession before closing
    self:SaveWindowState()

    self._closingFromEvent = fromEvent and true or false
    PlaySound(SOUNDKIT.IG_SPELLBOOK_CLOSE)
    if self.frame then self.frame:Hide() end
    CloseAllDropdowns()
    self._closingFromEvent = false
end

function TSF:Show()
    if self.frame then self.frame:Show() end
end

----------------------------------------------------------------------
-- Combat (TEST-c6, m4ru's TEST-c5 run on TBC Anniversary). This window's
-- profession icons are secure buttons, on both clients, so in combat the
-- game won't let PB show, hide or move it, or build it (ADDON_ACTION_
-- BLOCKED on ProfBuddyTradeSkillFrame:Hide()). Anything that would waits
-- and runs when combat ends, the latest one; chat says so once per wait.
----------------------------------------------------------------------
function TSF:Locked()
    return InCombatLockdown() and true or false
end

-- In combat: keep fn for when combat ends and say `what` ("Characters
-- opens"), then true; out of combat false, and the caller goes on.
function TSF:WaitForCombat(what, fn)
    if not self:Locked() then return false end
    self._afterCombat = fn
    if what and self._saidWait ~= what then
        self._saidWait = what
        print("|cff00ccffProfessionBuddy:|r " .. what .. " when combat ends.")
    end
    return true
end

-- The same, only when the window would have to show (built and shown
-- already: what it shows changes in place, as in combat before)
function TSF:WaitToShow(what, fn)
    if self.frame and self.frame:IsShown() then return false end
    return self:WaitForCombat(what, fn)
end

----------------------------------------------------------------------
-- Park and Back (TEST-c, N1, Bran). A bottom tab click parks your open
-- profession: the window saves its state and hides, the game's session
-- stays open, and the main window shows "Back to <profession>". Back
-- reopens it as it was. The park ends when the game closes the session,
-- another profession or view opens, or the main window closes (that
-- closes the session too, decision D2).
----------------------------------------------------------------------

-- Your own open profession, not a friend's, guildmate's, linked or
-- read-only view
function TSF:CanPark()
    return self.frame and self.frame:IsShown() and state.profName ~= nil
        and not state._viewCharKey and not state._isStaticView and not state._isLinkedView
        and addon.Source:IsSessionOpen(state.isCraftWindow) and true or false
end

-- The bottom tabs: park when it can, otherwise close as before
function TSF:HideForMain()
    if self:Locked() then return end   -- the callers wait for combat to end
    if not self:CanPark() then return self:Hide() end
    self._parked = { prof = state.profName, display = state.profDisplayName or state.profName,
                     isCraft = state.isCraftWindow and true or false }
    self._keepSession = true
    self:Hide()
    self._keepSession = nil
    if addon.UI and addon.UI.UpdateBack then addon.UI:UpdateBack() end
end

-- closeSession: the main window closed while parked
function TSF:EndPark(closeSession)
    local p = self._parked
    if not p then return end
    self._parked = nil
    if closeSession and addon.Source:IsSessionOpen(p.isCraft) then addon.Source:CloseWindow(p.isCraft) end
    if addon.UI and addon.UI.UpdateBack then addon.UI:UpdateBack() end
end

-- Back: the main window goes, the profession comes back as it was (its
-- state was saved when it parked). In combat it waits, as a profession
-- opening in combat already does.
function TSF:Unpark()
    local p = self._parked
    if not p then return end
    if not addon.Source:IsSessionOpen(p.isCraft) then return self:EndPark(false) end
    if InCombatLockdown() then
        self._pendingOpen = p.isCraft and "craft" or "trade"
        self._pendingClose = false
        print("|cff00ccffProfessionBuddy:|r " .. p.display .. " opens when combat ends.")
        return
    end
    self._parked = nil
    self._unparking = true
    if addon.UI then addon.UI:Hide() end
    if p.isCraft then self:OnCraftShow() else self:OnTradeSkillShow() end
    self._unparking = nil
end
