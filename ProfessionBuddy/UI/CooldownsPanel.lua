-- ProfessionBuddy  --  UI/CooldownsPanel.lua
-- The Cooldowns tab (2.2.6): every recipe with a cooldown that you, your
-- alts, your friends and your guildmates know, grouped by character, with
-- when each is ready. Which recipes have a cooldown and which share one
-- timer come from the baked addon.Cooldowns (Data/Cooldowns.lua,
-- Data/Forever/Cooldowns.lua); the ready times are the ones the scan and a
-- cast save (Scanner.lua), and a friend's or guildmate's come with their
-- recipes in a sync (Comm.lua). Built like the Shuffle tab
-- (UI/ShufflePanel.lua). You and your alts also get a row for a Salt Shaker
-- in the bags or bank (2.2.7), its time read by Scanner:ReadSaltShaker.
-- The Show filter picks which rows list, and Export to calendar copies the
-- running ones as an .ics file (2.2.7).

local addon = ProfBuddy
local CDP = addon:NewModule("CooldownsPanel")
addon.CooldownsPanel = CDP

local Theme = addon.Theme

local ROW_HEIGHT   = 20
-- the list: the 540-tall main window's 478 px of content, less the 52 px
-- above the headings, the 18 px heading bar and a 2 px gap: 406 px
local VISIBLE_ROWS = 20
-- while the tab shows, its times count down: a repaint this often
local TICK_SECONDS = 30

-- The rows that fit: fewer while the craft strip shows (UI:FitRows)
local function Rows()
    local UI = addon.UI
    return UI and UI.FitRows and UI:FitRows(VISIBLE_ROWS, ROW_HEIGHT) or VISIBLE_ROWS
end
CDP.VisibleRows = Rows   -- for the harness

local COLS = {
    -- rows are 704 px (the 720 px content less the scroll bar)
    { key = "recipe",   label = "Recipe",     x = 6,   w = 232 },
    { key = "who",      label = "Who",        x = 242, w = 146 },
    { key = "cooldown", label = "Cooldown",   x = 392, w = 100 },
    { key = "prof",     label = "Profession", x = 496, w = 120 },
    { key = "synced",   label = "Synced",     x = 620, w = 84 },
}
local COL = {}
for _, c in ipairs(COLS) do COL[c.key] = c end

-- fav: the friends and guildmates starred on the Friends or Guild tab
-- (addon:IsFavorite), whichever they are
local WHO_FILTERS = { "Everyone", "You, alts and favorites", "You and alts", "Favorites", "Friends", "Guild" }
local WHO_DEFAULT = "You, alts and favorites"
local WHO_ALLOWS = {
    ["Everyone"]                = { you = true, alt = true, friend = true, guild = true },
    ["You, alts and favorites"] = { you = true, alt = true, fav = true },
    ["You and alts"]            = { you = true, alt = true },
    ["Favorites"]               = { fav = true },
    ["Friends"]                 = { friend = true },
    ["Guild"]                   = { guild = true },
}
-- Show: every row, or only the ready ones, the running ones, or a Salt
-- Shaker PB never read. Kept with the window state since 2.2.8.
local SHOW_FILTERS = { "All", "Ready", "On cooldown", "Unknown" }
local SHOW_DEFAULT = "All"
local SHOW_OK = {}
for _, v in ipairs(SHOW_FILTERS) do SHOW_OK[v] = true end
-- Friends and guildmates: their times are as of their last sync
local REMOTE = { friend = true, guild = true }

-- PB's own names for the shared timers (the game's are in
-- addon.CooldownGroups): one row stands for every recipe on it
local GROUP_LABELS = { [310] = "Transmutes", [1174] = "Spheres" }

local GREEN, GREY = "|cff00ff00", "|cff808080"

local function Fmt(secs)
    local TSF = addon.TradeSkillFrame
    return TSF and TSF.FormatCooldown and TSF.FormatCooldown(secs) or tostring(math.floor(secs))
end

-- "Ready" in green, or the time left; gray when the sync is old. A Salt
-- Shaker PB never read: "Unknown".
local function LeftText(e, old)
    if e.unknown then return GREY .. "Unknown|r" end
    if e.left <= 0 then return (old and GREY or GREEN) .. "Ready|r" end
    return old and (GREY .. Fmt(e.left) .. "|r") or Fmt(e.left)
end

-- "4h ago": how long since a friend's or guildmate's recipes came
local function AgoText(age)
    local FP = addon.FriendsPanel
    if FP and FP.FormatElapsed then return FP:FormatElapsed(age) end
    return Fmt(age) .. " ago"
end

-- "synced 4h ago" / "synced just now" / "never synced", after a time in Find
-- a Crafter and in a friend's or guildmate's recipe details (2.2.10)
function CDP:SyncedText(age)
    if not age then return "never synced" end
    return "synced " .. (AgoText(age):gsub("^Just now", "just now"))
end

-- How long since a friend's or guildmate's recipes came (recipesSync;
-- before 2.2.6 only lastSync was kept), or nil when they never did
function CDP:SyncAge(charData, now)
    local at = tonumber(charData.recipesSync) or tonumber(charData.lastSync) or 0
    return at > 0 and math.max(0, (now or time()) - at) or nil
end

-- "Ready" in green or "Ready in 5h 12m" in orange; gray with "synced 4d
-- ago" when a friend's or guildmate's sync is old. withAge: the sync age on
-- a fresh one too. Find a Crafter and the item tooltip share it (2.2.10).
function CDP:ReadyText(charData, readyAt, withAge)
    local left = readyAt - time()
    local text = left > 0 and ("Ready in " .. Fmt(left)) or "Ready"
    local age = charData.isRemote and self:SyncAge(charData) or nil
    if charData.isRemote and self:IsOldAge(age) then
        return GREY .. text .. ", " .. self:SyncedText(age) .. "|r"
    end
    text = (left > 0 and "|cffff8800" or GREEN) .. text .. "|r"
    if withAge and age then
        text = text .. "|cffb3b3b3, " .. self:SyncedText(age) .. "|r"
    end
    return text
end

-- When a character's saved recipe is ready: 0 for a cooldown craft with no
-- cooldown running, nil for a recipe without one. The game locks every
-- recipe on a shared timer for the same time, so the latest one saved
-- stands for it, as in BuildGroups. timers: a table kept for one character
-- over many calls, so each shared timer is looked up once.
function CDP:ReadyAt(charData, rec, timers)
    if type(rec) ~= "table" then return nil end
    local C = addon.Cooldowns
    local at = tonumber(rec.cooldownReadyAt) or 0
    local cd = C and rec.spellID and C[rec.spellID]
    if not cd then return at > time() and at or nil end
    local group = cd[2]
    if not group then return at end
    if timers and timers[group] then return timers[group] end
    for _, prof in pairs(charData.professions or {}) do
        for _, r in pairs(type(prof) == "table" and prof.recipes or {}) do
            local other = type(r) == "table" and r.spellID and C[r.spellID]
            if other and other[2] == group then
                at = math.max(at, tonumber(r.cooldownReadyAt) or 0)
            end
        end
    end
    if timers then timers[group] = at end
    return at
end

-- Settings > Friend data > "Cooldowns turn gray after" (1, 3 or 7 days)
function CDP:StaleDays()
    local d = tonumber(addon.db and addon.db.settings and addon.db.settings.cooldownStaleDays)
    return (d and d > 0) and d or 3
end

-- A friend's or guildmate's group or row synced longer ago than that, or
-- never: they may have used a cooldown since
function CDP:IsOld(x)
    if not REMOTE[x.rel] then return false end
    return self:IsOldAge(x.age)
end

function CDP:IsOldAge(age)
    return not age or age > self:StaleDays() * 86400
end

-- The characters opened or closed, saved across /reload and relog by
-- their canonical key: true = collapsed, false = expanded, nil = never
-- clicked, which starts friends and guildmates collapsed (a whole guild
-- would bury your own rows) and you and your alts expanded. Created when
-- first needed.
function CDP:CollapsedSet()
    addon.db.cooldownsCollapsed = addon.db.cooldownsCollapsed or {}
    return addon.db.cooldownsCollapsed
end

function CDP:IsCollapsed(key, rel)
    local v = self:CollapsedSet()[addon:NormKey(key) or key]
    if v == nil then return REMOTE[rel] or false end
    return v and true or false
end

function CDP:SetCollapsed(key, collapsed)
    self:CollapsedSet()[addon:NormKey(key) or key] = collapsed and true or false
end

-- Does the Who filter let this character's group through?
function CDP:Allows(g)
    local allow = WHO_ALLOWS[self.whoFilter] or WHO_ALLOWS[WHO_DEFAULT]
    return allow[g.rel] or (allow.fav and REMOTE[g.rel] and addon:IsFavorite(g.key)) or false
end

-- Does the Show filter list this row? Each choice but All is its own
-- rows: an unknown Salt Shaker is neither ready nor on cooldown.
function CDP:Shows(e)
    local f = self.showFilter
    if f == "Ready" then return not e.unknown and e.left <= 0 end
    if f == "On cooldown" then return not e.unknown and e.left > 0 end
    if f == "Unknown" then return e.unknown and true or false end
    return true
end

-- The filter bar's Collapse all / Expand all: every character the list
-- shows now (the Who and Show filters), the rest left as they are.
-- Collapse while any of them is open.
function CDP:AnyExpanded()
    for _, g in ipairs(self.visibleGroups or {}) do
        if not self:IsCollapsed(g.key, g.rel) then return true end
    end
    return false
end

function CDP:SetAllCollapsed(collapsed)
    for _, g in ipairs(self.visibleGroups or {}) do self:SetCollapsed(g.key, collapsed) end
    self.scrollOffset = 0
    self:Repaint()
end

-- Who, Show and the sort, kept with the window state (UI:KeepTabFilters)
local KEPT = { "whoFilter", "showFilter", "sortKey", "sortAsc" }
local KEPT_DEFAULTS = { whoFilter = WHO_DEFAULT, showFilter = SHOW_DEFAULT, sortKey = "cooldown", sortAsc = true }
local function KeptValid(_, key, v)
    if key == "whoFilter" then return WHO_ALLOWS[v] ~= nil end
    if key == "showFilter" then return SHOW_OK[v] == true end
    if key == "sortKey" then return COL[v] ~= nil end
    return type(v) == "boolean"
end

function CDP:Init()
    for _, k in ipairs(KEPT) do self[k] = KEPT_DEFAULTS[k] end
    if addon.UI and addon.UI.KeepTabFilters then
        addon.UI:KeepTabFilters("cooldowns", self, KEPT, KEPT_DEFAULTS, KeptValid)
    end
    if addon.UI and addon.UI.AddTab then
        addon.UI:AddTab("cooldowns", "Cooldowns", function(parent)
            self:CreateContent(parent)
        end)
    end
end

-- The profession window's Cooldowns bottom tab and /pb cooldowns: the main
-- window on this tab, with the profession kept open behind it, as Shuffle
-- does (ShufflePanel.lua)
function CDP:Toggle()
    if not addon.UI then return end
    local tsf = addon.TradeSkillFrame
    if tsf and tsf.frame and tsf.frame:IsShown() then
        -- in combat the game blocks hiding it: when combat ends
        if tsf:WaitForCombat("Cooldowns opens", function() CDP:Toggle() end) then return end
        tsf:HideForMain()
    end
    if not addon.UI.frame:IsShown() then
        addon.UI:Show()
    end
    for i, tab in ipairs(addon.UI.frame.tabs) do
        if tab.name == "cooldowns" then
            addon.UI:SelectTab(i)
            break
        end
    end
end

----------------------------------------------------------------------
-- The list: one group per character, one row per recipe with a cooldown,
-- or one row per shared timer naming how many recipes it covers
----------------------------------------------------------------------
function CDP:Build()
    self.groups = self:BuildGroups()
end

-- Every character's group, built fresh: the tab's list and the ready
-- alerts (2.2.7) both read it. Touches none of the tab's state.
function CDP:BuildGroups()
    local C, DS, SP = addon.Cooldowns, addon.DataStore, addon.ShufflePanel
    local groups = {}
    if not (C and DS and SP) then return groups end
    local now = time()
    for key, charData in pairs(DS:GetAllCharacters() or {}) do
        local rel = type(charData) == "table" and SP:Relation(key, charData)
        if rel and charData.professions
           and (rel == "you" or addon:ShowsFaction(charData, key)) then
            -- a friend's or guildmate's recipes came when they last synced
            local age
            if REMOTE[rel] then age = self:SyncAge(charData, now) end
            local byTimer, rows = {}, {}
            for profName, prof in pairs(charData.professions) do
                for name, rec in pairs(type(prof) == "table" and prof.recipes or {}) do
                    local sid = type(rec) == "table" and rec.spellID
                    local cd = sid and C[sid]
                    if cd then
                        -- a shared timer is one row; a recipe on its own timer is its own
                        local id = cd[2] and ("timer|" .. cd[2]) or (profName .. "|" .. name)
                        local e = byTimer[id]
                        if not e then
                            e = { key = key, rel = rel, prof = profName, timer = cd[2],
                                  recipes = {}, readyAt = 0, age = age }
                            byTimer[id] = e
                            rows[#rows + 1] = e
                        end
                        e.recipes[#e.recipes + 1] = name
                        e.icon = e.icon or rec.icon
                        e.itemID = e.itemID or rec.itemID
                        if not (e.icon or e.itemID) then
                            -- a synced recipe has no icon: the item it makes
                            local st = addon.RecipeDB and addon.RecipeDB:GetRecipeBySpell(sid)
                            e.itemID = st and st.itemID
                        end
                        -- the game locks every recipe on a shared timer for
                        -- the same time: the latest one saved stands for it
                        if (rec.cooldownReadyAt or 0) > e.readyAt then e.readyAt = rec.cooldownReadyAt end
                    end
                end
            end
            local shaker = self:ShakerRow(key, rel, charData, age)
            if shaker then rows[#rows + 1] = shaker end
            if #rows > 0 then
                local g = { key = key, rel = rel, class = charData.class, rows = rows,
                            ready = 0, soonest = nil, nextLeft = nil, age = age }
                for _, e in ipairs(rows) do
                    table.sort(e.recipes)
                    e.open = e.recipes[1]
                    if e.timer then
                        e.label = (GROUP_LABELS[e.timer] or (addon.CooldownGroups and addon.CooldownGroups[e.timer])
                            or e.open) .. " (" .. #e.recipes .. ")"
                    else
                        e.label = e.open
                    end
                    -- a Shaker never read sorts last and counts as neither
                    e.left = e.unknown and math.huge or math.max(0, e.readyAt - now)
                    if e.unknown then
                        -- no time to show
                    elseif e.left <= 0 then
                        g.ready = g.ready + 1
                    elseif not g.nextLeft or e.left < g.nextLeft then
                        g.nextLeft = e.left
                    end
                    if not e.unknown and (not g.soonest or e.left < g.soonest) then g.soonest = e.left end
                end
                groups[#groups + 1] = g
            end
        end
    end
    return groups
end

-- The Salt Shaker's row (2.2.7): you or an alt with one in the bags or the
-- bank, as PB last saw them. Its time is the one Scanner:ReadSaltShaker or
-- a use saved; never read, it is unknown. Not a recipe, so no click.
function CDP:ShakerRow(key, rel, charData, age)
    if rel ~= "you" and rel ~= "alt" then return nil end
    local S = addon.Scanner
    local id = S and S.SHAKER_ITEM
    local inv = id and charData.inventory
    if not (inv and (((inv.bags and inv.bags[id]) or 0) + ((inv.bank and inv.bank[id]) or 0)) > 0) then return nil end
    local at = tonumber(charData.saltShakerReadyAt)
    return { key = key, rel = rel, prof = "Leatherworking", recipes = { "Salt Shaker" },
             readyAt = at or 0, unknown = at == nil, itemID = id, shaker = true, age = age }
end

----------------------------------------------------------------------
-- Sorting: you first, then your alts, then your favorites, then everyone
-- else; inside
-- each, the groups go by each character's soonest cooldown (Ready first),
-- or by name when the Who heading sorts; the rows inside a group by the
-- sorted column, a second click the other way
----------------------------------------------------------------------
function CDP:SetSort(key)
    if self.sortKey == key then
        self.sortAsc = not self.sortAsc
    else
        self.sortKey = key
        self.sortAsc = true
    end
    self:Repaint()
end

function CDP:SortValue(e, key)
    if key == "recipe" then return e.label end
    if key == "who" then return addon:ShortName(e.key) end
    if key == "prof" then return e.prof end
    if key == "synced" then return e.age end
    return e.left
end

-- "2 ready, next in 4h 12m": a character's summary, and when an old
-- sync's times came
function CDP:Summary(g)
    local parts = {}
    if g.ready > 0 then parts[#parts + 1] = g.ready .. " ready" end
    if g.nextLeft then parts[#parts + 1] = "next in " .. Fmt(g.nextLeft) end
    if self:IsOld(g) then parts[#parts + 1] = self:SyncedText(g.age) end
    return table.concat(parts, ", ")
end

-- The groups the Who filter allows, sorted, each with the rows the Show
-- filter lets through, flattened into the lines the list shows
function CDP:Filter()
    local cmp = addon.ShufflePanel.CompareCells
    local key, asc = self.sortKey, self.sortAsc
    local groups = {}
    for _, g in ipairs(self.groups or {}) do
        if self:Allows(g) then
            local shown = {}
            for _, e in ipairs(g.rows) do
                if self:Shows(e) then shown[#shown + 1] = e end
            end
            if #shown > 0 then
                for _, e in ipairs(shown) do e._sortVal = self:SortValue(e, key) end
                table.sort(shown, function(a, b)
                    local first = cmp(a._sortVal, b._sortVal, asc)
                    if first ~= nil then return first end
                    if a.left ~= b.left then return a.left < b.left end
                    return a.label < b.label
                end)
                g.shown = shown
                -- the soonest of the rows shown, so a character's hidden
                -- ready rows don't put them first
                g.order = shown[1].left
                for _, e in ipairs(shown) do if e.left < g.order then g.order = e.left end end
                g.name = addon:ShortName(g.key)
                -- 1 you, 2 your alts, 3 a favorite, 4 everyone else
                g.tier = g.rel == "you" and 1 or g.rel == "alt" and 2
                    or (REMOTE[g.rel] and addon:IsFavorite(g.key)) and 3 or 4
                groups[#groups + 1] = g
            end
        end
    end
    table.sort(groups, function(a, b)
        if a.tier ~= b.tier then return a.tier < b.tier end
        if key == "who" then
            local first = cmp(a.name, b.name, asc)
            if first ~= nil then return first end
        elseif a.order ~= b.order then
            return a.order < b.order
        end
        return a.key < b.key
    end)
    local lines = {}
    for _, g in ipairs(groups) do
        lines[#lines + 1] = { group = g }
        if not self:IsCollapsed(g.key, g.rel) then
            for _, e in ipairs(g.shown) do lines[#lines + 1] = { entry = e } end
        end
    end
    self.visibleGroups = groups
    self.list = lines
end

----------------------------------------------------------------------
-- Layout
----------------------------------------------------------------------
function CDP:CreateRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:RegisterForClicks("LeftButtonUp", "RightButtonUp")

    -- a character's heading: the background and one line across the row
    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    Theme:Fill(bg, "characterRow")
    row.bg = bg
    local head = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    head:SetPoint("LEFT", 5, 0)
    head:SetPoint("RIGHT", -5, 0)
    head:SetJustifyH("LEFT")
    head:SetWordWrap(false)
    row.headText = head

    -- a friend's or guildmate's heading: the Friends and Guild tabs' star,
    -- its own hit-area, so a click pins them without collapsing the rows
    local favBtn = CreateFrame("Button", nil, row)
    favBtn:SetSize(16, 16)
    favBtn:SetPoint("LEFT", 4, 0)
    local favTex = favBtn:CreateTexture(nil, "ARTWORK")
    favTex:SetAllPoints()
    favTex:SetTexture("Interface\\Common\\FavoritesIcon")
    favBtn.icon = favTex
    favBtn:SetScript("OnClick", function()
        if not favBtn._key then return end
        addon:ToggleFavorite(favBtn._key)
        CDP:Repaint()
    end)
    favBtn:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_RIGHT")
        GameTooltip:SetText("Favorite")
        GameTooltip:AddLine("Pin this character right after you and your alts, here and at the top of the Friends and Guild tabs.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    favBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    favBtn:Hide()
    row.favBtn = favBtn

    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(16, 16)
    icon:SetPoint("LEFT", COL.recipe.x, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.icon = icon

    local function cell(col, x)
        local fs = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("LEFT", x or col.x, 0)
        fs:SetWidth(col.w - ((x or col.x) - col.x))
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        return fs
    end
    row.nameText = cell(COL.recipe, COL.recipe.x + 20)
    row.whoText  = cell(COL.who)
    row.cdText   = cell(COL.cooldown)
    row.profText = cell(COL.prof)
    row.syncText = cell(COL.synced)

    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    Theme:Fill(hl, "guildRowHover")

    row:SetScript("OnClick", function(r, button)
        local line = r._line
        if not line then return end
        if button == "RightButton" then
            -- a friend or guildmate: the Guild tab's Whisper and Invite menu
            CDP:ShowMenu(r, (line.group or line.entry).key, (line.group or line.entry).rel)
            return
        end
        if line.group then
            -- a heading opens or closes its character's rows
            local g = line.group
            CDP:SetCollapsed(g.key, not CDP:IsCollapsed(g.key, g.rel))
            CDP:Repaint()
            CDP:ShowRowTip(r)
            return
        end
        local e = line.entry
        -- the Salt Shaker is an item, not a recipe to open
        if e.shaker then return end
        local TSF = addon.TradeSkillFrame
        if TSF and TSF.OpenRecipeFor then
            -- the View as it is: a cooldown need not be a vendor shuffle
            TSF:OpenRecipeFor(e.key, e.prof, e.open, false)
        end
    end)
    row:SetScript("OnEnter", function(r) CDP:ShowRowTip(r) end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

-- The exact time a cooldown ends, as the tooltips give it
local function ReadyAtText(e)
    return date("%a %b %d, %H:%M", e.readyAt)
end

-- A heading's tooltip: every cooldown that character has, shown or not;
-- a row's: its recipes, when it is ready, and the click
function CDP:ShowRowTip(row)
    local line = row._line
    if not line then return end
    GameTooltip:SetOwner(row, "ANCHOR_RIGHT")
    if line.group then
        local g = line.group
        GameTooltip:SetText(addon:ShortName(g.key), 1, 1, 1)
        local all = {}
        for _, e in ipairs(g.rows) do all[#all + 1] = e end
        table.sort(all, function(a, b)
            if a.left ~= b.left then return a.left < b.left end
            return a.label < b.label
        end)
        local old = self:IsOld(g)
        for _, e in ipairs(all) do
            GameTooltip:AddDoubleLine(e.label, LeftText(e, old), 0.9, 0.9, 0.9, 1, 1, 1)
        end
        self:AddSyncLines(g)
        GameTooltip:AddLine(self:IsCollapsed(g.key, g.rel) and "Click to show the rows." or "Click to hide the rows.",
            0.5, 0.5, 0.5)
        if REMOTE[g.rel] then GameTooltip:AddLine("Right-click to whisper or invite.", 0.5, 0.5, 0.5) end
    else
        local e = line.entry
        GameTooltip:SetText(e.label, 1, 1, 1)
        GameTooltip:AddLine(e.prof, 0.7, 0.7, 0.7)
        if e.timer then
            GameTooltip:AddLine("One shared timer for:", 1, 0.82, 0)
            for _, name in ipairs(e.recipes) do GameTooltip:AddLine("  " .. name, 0.9, 0.9, 0.9) end
        end
        if e.unknown then
            GameTooltip:AddLine(e.rel == "you" and "Put the Salt Shaker in your bags so ProfessionBuddy can read its cooldown."
                or "Log in on this character with the Salt Shaker in its bags so ProfessionBuddy can read its cooldown.",
                1, 1, 1, true)
        elseif e.left <= 0 then
            GameTooltip:AddLine("Ready", 0, 1, 0)
        else
            GameTooltip:AddDoubleLine("Ready in " .. Fmt(e.left), ReadyAtText(e), 1, 0.82, 0, 1, 1, 1)
        end
        self:AddSyncLines(e)
        if not e.shaker then GameTooltip:AddLine("Click to open " .. e.open .. ".", 0.5, 0.5, 0.5) end
        if REMOTE[e.rel] then GameTooltip:AddLine("Right-click to whisper or invite.", 0.5, 0.5, 0.5) end
    end
    GameTooltip:Show()
end

-- A friend's or guildmate's tooltip: when their times came, and whether
-- that is old
function CDP:AddSyncLines(x)
    if not REMOTE[x.rel] then return end
    if not x.age then
        GameTooltip:AddLine("Never synced, so these times may be out of date.", 0.5, 0.5, 0.5, true)
    elseif self:IsOld(x) then
        GameTooltip:AddLine("Synced " .. AgoText(x.age) .. ", so these times may be out of date.", 0.5, 0.5, 0.5, true)
    else
        -- "Just now" heads the Synced column; mid-sentence it is lower case
        GameTooltip:AddLine("Synced " .. AgoText(x.age):gsub("^Just now", "just now") .. ".", 0.7, 0.7, 0.7)
    end
end

----------------------------------------------------------------------
-- Right-click on a friend's or guildmate's row: the Guild tab's menu
-- (GuildPanel.lua, GP:ShowMemberMenu), Whisper and Invite. Your own and
-- your alts' rows have none.
----------------------------------------------------------------------
-- Online: true or false when the guild roster or your friends list
-- knows, nil when neither does
function CDP:OnlineState(key, name)
    local C = addon.Comm
    if C and C.IsGuildMember and C:IsGuildMember(key) and C.GuildOnline then
        local online = C:GuildOnline(key)
        if online ~= nil then return online end
    end
    local get = C_FriendList and C_FriendList.GetFriendInfo
    local info = get and name and get(name)
    if type(info) == "table" then return info.connected and true or false end
    return nil
end

function CDP:ShowMenu(row, key, rel)
    local GP = addon.GuildPanel
    if not (REMOTE[rel] and GP and GP.ShowMemberMenu) then return end
    local C = addon.Comm
    local name = C and C.WhisperName and C:WhisperName(key) or addon:ShortName(key)
    -- greyed only when PB knows they are offline: a whisper to someone
    -- offline just gets the game's "No player named" line
    GP:ShowMemberMenu(row, { name = name, charKey = key, online = self:OnlineState(key, name) ~= false })
end

function CDP:CreateContent(parent)
    self.parent = parent
    if addon.UI and addon.UI.LoadTabFilters then addon.UI:LoadTabFilters(self) end
    local CreateDropdown = addon.CreateDropdown

    self.header = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    self.header:SetPoint("TOPLEFT", 6, -6)
    self.header:SetText("Cooldowns")

    local sub = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    sub:SetPoint("LEFT", self.header, "RIGHT", 10, 0)
    sub:SetText("Crafts with a cooldown, and when each is ready.")
    self.sub = sub

    local filterBar = CreateFrame("Frame", nil, parent)
    filterBar:SetPoint("TOPLEFT", 0, -26)
    filterBar:SetPoint("TOPRIGHT", 0, -26)
    filterBar:SetHeight(22)
    self.filterBar = filterBar

    if CreateDropdown then
        -- 180 px, wider than build A's 140, for "Who: You, alts and favorites"
        local whoDD = CreateDropdown(filterBar, 180, WHO_FILTERS, self.whoFilter, function(val)
            self.whoFilter = val
            self:Repaint()
        end, "Who: ")
        whoDD:SetPoint("LEFT", 4, 0)
        self.whoDD = whoDD
    end

    if CreateDropdown then
        -- 130 px: room for "Show: On cooldown"
        local showDD = CreateDropdown(filterBar, 130, SHOW_FILTERS, self.showFilter, function(val)
            self.showFilter = val
            self:Repaint()
        end, "Show: ")
        showDD:SetPoint("LEFT", self.whoDD or filterBar, self.whoDD and "RIGHT" or "LEFT", 8, 0)
        self.showDD = showDD
    end

    local allBtn = CreateFrame("Button", nil, filterBar, "UIPanelButtonTemplate")
    allBtn:SetSize(96, 20)
    allBtn:SetPoint("RIGHT", -16, 0)
    allBtn:SetText("Collapse all")
    allBtn:SetScript("OnClick", function() self:SetAllCollapsed(self:AnyExpanded()) end)
    allBtn:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_TOP")
        GameTooltip:SetText(b:GetText())
        GameTooltip:AddLine("Every character listed now. Click a character's heading to open or close just that one.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    allBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.allBtn = allBtn

    -- Export to calendar: greyed with nothing running listed, and its
    -- tooltip still says why (motion scripts while disabled)
    local calBtn = CreateFrame("Button", nil, filterBar, "UIPanelButtonTemplate")
    calBtn:SetSize(130, 20)
    calBtn:SetPoint("RIGHT", allBtn, "LEFT", -8, 0)
    calBtn:SetText("Export to calendar")
    if calBtn.SetMotionScriptsWhileDisabled then calBtn:SetMotionScriptsWhileDisabled(true) end
    calBtn:SetScript("OnClick", function() self:ExportCalendar() end)
    calBtn:SetScript("OnEnter", function(b)
        GameTooltip:SetOwner(b, "ANCHOR_TOP")
        GameTooltip:SetText("Export to calendar")
        GameTooltip:AddLine(self:CalendarBlock() or "Copy the cooldowns listed now as a calendar file (.ics): a 15 minute event when each one is ready. Ready and unknown ones are left out.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    calBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.calBtn = calBtn

    -- Column headers: each one sorts (CDP:SetSort)
    local headerBar = CreateFrame("Frame", nil, parent)
    headerBar:SetPoint("TOPLEFT", 0, -52)
    headerBar:SetPoint("TOPRIGHT", 0, -52)
    headerBar:SetHeight(18)
    local headerBg = headerBar:CreateTexture(nil, "BACKGROUND")
    headerBg:SetAllPoints()
    Theme:Fill(headerBg, "columnHeader")
    self.headerBar = headerBar
    self.headerBtns = {}
    for _, c in ipairs(COLS) do
        local btn = CreateFrame("Button", nil, headerBar)
        btn:SetPoint("LEFT", c.x, 0)
        btn:SetSize(c.w, 18)
        local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("LEFT", 0, 0)
        fs:SetJustifyH("LEFT")
        fs:SetWordWrap(false)
        btn.label = fs
        btn.colLabel = c.label
        local hl = btn:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        Theme:Fill(hl, "columnHeaderHover")
        btn:SetScript("OnClick", function() self:SetSort(c.key) end)
        if c.key == "who" then
            btn:SetScript("OnEnter", function(b)
                GameTooltip:SetOwner(b, "ANCHOR_TOP")
                GameTooltip:SetText("Who")
                GameTooltip:AddLine("Sorts the characters by name. The other headings sort the rows under each character, and the characters go by their soonest cooldown. You and your alts stay first, then your favorites.", 1, 1, 1, true)
                GameTooltip:Show()
            end)
            btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
        end
        self.headerBtns[c.key] = btn
    end

    local listFrame = CreateFrame("Frame", nil, parent)
    listFrame:SetPoint("TOPLEFT", headerBar, "BOTTOMLEFT", 0, -2)
    listFrame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)
    self.listFrame = listFrame

    self.rows = {}
    for i = 1, VISIBLE_ROWS do
        local row = self:CreateRow(listFrame)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
        row:SetPoint("RIGHT", -16, 0)
        row:SetHeight(ROW_HEIGHT)
        self.rows[i] = row
    end

    local scrollBar = CreateFrame("Slider", "ProfBuddyCooldownsScroll", listFrame)
    scrollBar:SetPoint("TOPRIGHT", 0, 0)
    scrollBar:SetPoint("BOTTOMRIGHT", 0, 0)
    scrollBar:SetWidth(16)
    scrollBar:SetMinMaxValues(0, 0)
    scrollBar:SetValueStep(1)
    scrollBar:SetValue(0)
    scrollBar:SetObeyStepOnDrag(true)
    local thumbTex = scrollBar:CreateTexture(nil, "ARTWORK")
    thumbTex:SetSize(16, 24)
    thumbTex:SetTexture("Interface\\Buttons\\UI-ScrollBar-Knob")
    scrollBar:SetThumbTexture(thumbTex)
    local bgTex = scrollBar:CreateTexture(nil, "BACKGROUND")
    bgTex:SetAllPoints()
    Theme:Fill(bgTex, "listBackground")
    scrollBar:SetScript("OnValueChanged", function(_, value)
        self.scrollOffset = math.floor(value)
        self:UpdateRows()
    end)
    self.scrollBar = scrollBar
    listFrame:EnableMouseWheel(true)
    listFrame:SetScript("OnMouseWheel", function(_, delta)
        scrollBar:SetValue(scrollBar:GetValue() - delta)
    end)

    -- the times count down while the tab shows (OnUpdate runs only then)
    self._sinceTick = 0
    listFrame:SetScript("OnUpdate", function(_, elapsed)
        self._sinceTick = self._sinceTick + (elapsed or 0)
        if self._sinceTick >= TICK_SECONDS then
            self._sinceTick = 0
            self:Refresh()
        end
    end)

    self.empty = listFrame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    self.empty:SetPoint("TOPLEFT", 6, -8)
    self.empty:SetPoint("RIGHT", -22, 0)
    self.empty:SetJustifyH("LEFT")
    self.empty:Hide()

    self.scrollOffset = 0
    parent.Refresh = function() self:Refresh() end
    self:Refresh()
end

-- Work the list out again (on show, after a cooldown cast, and as the
-- times count down)
function CDP:Refresh()
    if not self.parent then return end
    self._sinceTick = 0
    self:Build()
    self:Repaint()
end

-- The menus show the filters (a kept or reset value)
function CDP:SyncFilterWidgets()
    if self.whoDD and self.whoDD.selectedValue ~= self.whoFilter then self.whoDD:SetValue(self.whoFilter) end
    if self.showDD and self.showDD.selectedValue ~= self.showFilter then self.showDD:SetValue(self.showFilter) end
end

-- Filters, sort, headers and rows from the list worked out last
function CDP:Repaint()
    if not self.parent then return end
    self:Filter()
    for key, btn in pairs(self.headerBtns or {}) do
        btn.label:SetText(btn.colLabel .. addon.ShufflePanel.SortMark(key == self.sortKey, self.sortAsc))
    end
    self:SyncFilterWidgets()
    if self.calBtn then
        if self:CalendarBlock() then self.calBtn:Disable() else self.calBtn:Enable() end
        if GameTooltip:IsOwned(self.calBtn) then
            self.calBtn:GetScript("OnEnter")(self.calBtn)
        end
    end
    if self.allBtn then
        self.allBtn:SetText(self:AnyExpanded() and "Collapse all" or "Expand all")
        self.allBtn:SetEnabled(#(self.visibleGroups or {}) > 0)
        -- a tooltip up on the button follows the new label
        if GameTooltip:IsOwned(self.allBtn) then
            self.allBtn:GetScript("OnEnter")(self.allBtn)
        end
    end
    local maxScroll = math.max(0, #self.list - Rows())
    self.scrollBar:SetMinMaxValues(0, maxScroll)
    if (self.scrollOffset or 0) > maxScroll then self.scrollOffset = maxScroll end
    self.scrollBar:SetValue(self.scrollOffset or 0)
    if #self.list == 0 then
        self.empty:SetText(self:EmptyText())
        self.empty:Show()
    else
        self.empty:Hide()
    end
    self:UpdateRows()
end

-- The empty list's line: no one with a cooldown, or what the Show filter
-- hides and how to list it
function CDP:EmptyText()
    local any, ready, running, unknown = false, 0, 0, 0
    for _, g in ipairs(self.groups or {}) do
        if self:Allows(g) then
            any = true
            for _, e in ipairs(g.rows) do
                if e.unknown then unknown = unknown + 1
                elseif e.left <= 0 then ready = ready + 1
                else running = running + 1 end
            end
        end
    end
    if not any then return "No one here knows a recipe with a cooldown." end
    local f = self.showFilter
    if f == "Ready" then return "Nothing here is ready yet. Pick On cooldown or All under Show to list them." end
    if f == "Unknown" then return "Nothing here is unknown. Pick All under Show to list the rest." end
    if ready > 0 then return "Every cooldown here is ready. Pick Ready or All under Show to list them." end
    return "Nothing here is on cooldown. Pick Unknown or All under Show to list them."
end

----------------------------------------------------------------------
-- Export to calendar (2.2.7): the rows listed now, collapsed characters
-- included, that have a time left, as .ics text in the copy box
-- (addon:ShowCopyBox). Each is a 15 minute event when it is ready, its UID
-- fixed by the character, the cooldown and the ready time, so the same
-- export imported twice is the same events.
----------------------------------------------------------------------
local EVENT_SECONDS = 15 * 60

-- Why the button is greyed, or nil when it works
function CDP:CalendarBlock()
    if self.showFilter == "Ready" then
        return "Ready cooldowns have no time left to put in a calendar. Pick All or On cooldown under Show."
    end
    if self.showFilter == "Unknown" then
        return "An unknown cooldown has no time to put in a calendar. Pick All or On cooldown under Show."
    end
    if #self:CalendarRows() == 0 then
        return "Nothing listed now is on cooldown, so there is nothing to put in a calendar."
    end
    return nil
end

function CDP:CalendarRows()
    local out = {}
    for _, g in ipairs(self.visibleGroups or {}) do
        for _, e in ipairs(g.shown or {}) do
            if not e.unknown and e.left > 0 then out[#out + 1] = e end
        end
    end
    return out
end

-- iCalendar text: \ ; , and line breaks escaped
local function IcsText(s)
    return (tostring(s):gsub("\\", "\\\\"):gsub(";", "\\;"):gsub(",", "\\,"):gsub("\n", "\\n"))
end

-- A line past 75 bytes folds onto lines that start with a space, never
-- inside a multi-byte letter
local function IcsFold(line)
    if #line <= 75 then return line end
    local parts, start, limit = {}, 1, 75
    while #line - start + 1 > limit do
        local cut = start + limit
        -- back off a UTF-8 continuation byte (128-191)
        while cut > start + 1 do
            local b = line:byte(cut)
            if b < 128 or b > 191 then break end
            cut = cut - 1
        end
        parts[#parts + 1] = line:sub(start, cut - 1)
        start, limit = cut, 74
    end
    parts[#parts + 1] = line:sub(start)
    return table.concat(parts, "\n ")
end

CDP.IcsFold = IcsFold   -- for the harness

local function IcsTime(t)
    return date("!%Y%m%dT%H%M%SZ", t)
end

-- The UID's own part: letters, digits and dashes
local function UidPart(s)
    return (tostring(s):gsub("[^%w%-]", ""))
end

function CDP:CalendarText()
    local now = time()
    local lines = {
        "BEGIN:VCALENDAR",
        "VERSION:2.0",
        "PRODID:-//ProfessionBuddy//Cooldowns " .. (addon.version or "") .. "//EN",
        "CALSCALE:GREGORIAN",
    }
    for _, e in ipairs(self:CalendarRows()) do
        local who = addon:ShortName(e.key)
        local what = e.timer and ("t" .. e.timer) or (e.prof .. e.open)
        local desc = e.prof
        if e.timer then desc = desc .. ". One shared timer for: " .. table.concat(e.recipes, ", ") end
        lines[#lines + 1] = "BEGIN:VEVENT"
        lines[#lines + 1] = "UID:" .. UidPart(addon:NormKey(e.key) or e.key) .. "-" .. UidPart(what) .. "-"
            .. math.floor(e.readyAt) .. "@professionbuddy"
        lines[#lines + 1] = "DTSTAMP:" .. IcsTime(now)
        lines[#lines + 1] = "DTSTART:" .. IcsTime(e.readyAt)
        lines[#lines + 1] = "DTEND:" .. IcsTime(e.readyAt + EVENT_SECONDS)
        lines[#lines + 1] = IcsFold("SUMMARY:" .. IcsText(e.label .. " ready (" .. who .. ")"))
        lines[#lines + 1] = IcsFold("DESCRIPTION:" .. IcsText(desc))
        lines[#lines + 1] = "END:VEVENT"
    end
    lines[#lines + 1] = "END:VCALENDAR"
    return table.concat(lines, "\n") .. "\n"
end

function CDP:ExportCalendar()
    if self:CalendarBlock() then return end
    addon:ShowCopyBox("ProfessionBuddy Cooldowns Calendar",
        "Press |cffffd100Ctrl+C|r to copy, paste it into a new text file saved as |cffffd100cooldowns.ics|r, then open that file with your calendar. Each cooldown is a 15 minute event when it is ready.",
        self:CalendarText())
end

function CDP:UpdateRows()
    local shown = Rows()
    for i, row in ipairs(self.rows or {}) do
        local line = i <= shown and self.list and self.list[i + (self.scrollOffset or 0)] or nil
        row._line = line
        if line and line.group then
            local g = line.group
            local collapsed = self:IsCollapsed(g.key, g.rel)
            local arrow = collapsed and "+ " or "- "
            if Theme:IsClassic() then arrow = Theme:ExpandIcon(collapsed) end
            local name = addon:ShortName(g.key)
            if g.class and addon.ClassColor then name = addon:ClassColor(g.class) .. name .. "|r" end
            local you = g.rel == "you" and (" " .. GREEN .. "(you)|r") or ""
            row.headText:SetText(arrow .. name .. you .. "  " .. GREY .. self:Summary(g) .. "|r")
            -- the star for a friend or guildmate, gold when a favorite;
            -- the heading's text moves right of it
            local star = REMOTE[g.rel] and true or false
            row.headText:ClearAllPoints()
            row.headText:SetPoint("LEFT", star and 24 or 5, 0)
            row.headText:SetPoint("RIGHT", -5, 0)
            if star then
                local fav = addon:IsFavorite(g.key)
                row.favBtn._key = g.key
                row.favBtn.icon:SetDesaturated(not fav)
                row.favBtn.icon:SetAlpha(fav and 1 or 0.28)
                row.favBtn:Show()
            else
                row.favBtn._key = nil
                row.favBtn:Hide()
            end
            row.bg:Show(); row.headText:Show()
            row.icon:Hide()
            for _, fs in ipairs({ row.nameText, row.whoText, row.cdText, row.profText, row.syncText }) do fs:Hide() end
            row:Show()
        elseif line then
            local e = line.entry
            row.bg:Hide(); row.headText:Hide()
            row.favBtn._key = nil
            row.favBtn:Hide()
            local icon = e.icon
            if not icon and e.itemID then
                local get = GetItemIcon or (C_Item and C_Item.GetItemIconByID)
                icon = get and get(e.itemID)
            end
            row.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            row.icon:Show()
            -- an old sync: the whole row gray
            local old = self:IsOld(e)
            local g1, g2 = old and GREY or "", old and "|r" or ""
            row.nameText:SetText(g1 .. e.label .. g2)
            row.whoText:SetText(g1 .. addon:ShortName(e.key) .. g2)
            row.cdText:SetText(LeftText(e, old))
            row.profText:SetText(g1 .. e.prof .. g2)
            local synced = ""
            if REMOTE[e.rel] then synced = e.age and AgoText(e.age) or "Never" end
            row.syncText:SetText(synced ~= "" and ((old and GREY or "|cffb3b3b3") .. synced .. "|r") or "")
            row.icon:SetDesaturated(old)
            for _, fs in ipairs({ row.nameText, row.whoText, row.cdText, row.profText, row.syncText }) do fs:Show() end
            row:Show()
        else
            row:Hide()
        end
    end
end

----------------------------------------------------------------------
-- Ready alerts (2.2.7): when a cooldown the "Alert when a cooldown is
-- ready for" setting covers comes ready, PB says so the ways "Alert with"
-- ticks (chat line, sound) and "On screen" picks (message or pop-up box). Each row alerts
-- once for each ready time: ProfBuddyDB.cooldownAlerted keeps the last
-- one seen per row, account-wide, so another character does not repeat
-- it. The first check after login sends what came ready while you were
-- away as one summary instead. A ticker that only reads, every
-- ALERT_SECONDS; the pop-up waits for combat to end.
----------------------------------------------------------------------
local ALERT_SECONDS = 15
-- after login: the login scan (Core.lua, 2 s) has saved your times
local ALERT_FIRST_DELAY = 10
local ALERT_FOR = {
    alts = { you = true, alt = true },
    favs = { you = true, alt = true, fav = true },
    all  = { you = true, alt = true, friend = true, guild = true },
}
CDP.ALERT_FOR_ORDER = { "off", "alts", "favs", "all" }
CDP.ALERT_FOR_LABELS = {
    off  = "Off",
    alts = "You and alts",
    favs = "You, alts and favorites",
    all  = "Everyone",
}
-- One of the two only: the game shows both at the top center, overlapping
CDP.ON_SCREEN_ORDER = { "none", "message", "popup" }
CDP.ON_SCREEN_LABELS = {
    none    = "Nothing",
    message = "Message",
    popup   = "Pop-up box",
}
local ALERT_POPUP = "PROFBUDDY_COOLDOWNS_READY"
local ALERT_COLOR = { r = 1, g = 0.82, b = 0 }
local PREFIX = "|cff00ccffProfessionBuddy:|r "

-- One row's own id: the character and its timer, recipe or Shaker
local function AlertId(e)
    local what = e.shaker and "shaker" or (e.timer and ("t" .. e.timer)) or (e.prof .. "|" .. e.open)
    return (addon:NormKey(e.key) or e.key) .. "|" .. what
end

local function AlertText(e)
    return e.label .. " (" .. addon:ShortName(e.key) .. ")"
end

function CDP:AlertAllows(g, mode)
    local allow = ALERT_FOR[mode]
    if not allow then return false end
    return allow[g.rel] or (allow.fav and REMOTE[g.rel] and addon:IsFavorite(g.key)) or false
end

-- The rows that came ready since the last check and that the setting
-- covers. Every ready row is marked seen, covered or not, so turning the
-- setting on later does not alert for old times. A row with no time
-- (readyAt 0: PB never saw it used) or a Shaker never read never alerts.
-- The first check ever only marks (seed): nothing alerts for what was
-- already ready when you updated.
function CDP:NewlyReady(now)
    local db = addon.db
    if not db then return {} end
    local seed = db.cooldownAlerted == nil
    db.cooldownAlerted = db.cooldownAlerted or {}
    local seen = db.cooldownAlerted
    local s = db.settings or {}
    local mode = s.cooldownAlertFor or "alts"
    local out = {}
    for _, g in ipairs(self:BuildGroups()) do
        local covered = self:AlertAllows(g, mode)
        for _, e in ipairs(g.rows) do
            local at = math.floor(e.readyAt or 0)
            if not e.unknown and at > 0 and at <= now then
                local id = AlertId(e)
                if seen[id] ~= at then
                    seen[id] = at
                    if covered and not seed then out[#out + 1] = e end
                end
            end
        end
    end
    table.sort(out, function(a, b)
        if a.readyAt ~= b.readyAt then return a.readyAt < b.readyAt end
        return AlertText(a) < AlertText(b)
    end)
    return out
end

-- Say it: chat lines (one per row, or the one summary line), one sound,
-- one message on screen, one pop-up listing them all
function CDP:SendAlerts(rows, summary)
    if #rows == 0 then return end
    local s = addon.db and addon.db.settings or {}
    local names = {}
    for i, e in ipairs(rows) do names[i] = AlertText(e) end
    local head = summary and "Ready while you were away: " or (#rows == 1 and "" or "Ready: ")
    local one = summary and (head .. table.concat(names, ", ") .. ".")
        or (#rows == 1 and (rows[1].label .. " is ready (" .. addon:ShortName(rows[1].key) .. ")."))
        or (head .. table.concat(names, ", ") .. ".")
    if s.cooldownAlertChat then
        if summary or #rows == 1 then
            print(PREFIX .. one)
        else
            for _, e in ipairs(rows) do
                print(PREFIX .. e.label .. " is ready (" .. addon:ShortName(e.key) .. ").")
            end
        end
    end
    if s.cooldownAlertSound and PlaySound and SOUNDKIT and SOUNDKIT.READY_CHECK then
        PlaySound(SOUNDKIT.READY_CHECK)
    end
    local onScreen = s.cooldownAlertOnScreen
    if onScreen == "message" then self:ScreenMessage(one) end
    if onScreen == "popup" then
        local lines = self.popupLines or {}
        self.popupLines = lines
        if summary then lines[#lines + 1] = "Ready while you were away:" end
        for _, n in ipairs(names) do lines[#lines + 1] = n end
        self:ShowAlertPopup()
    end
end

-- The big text mid-screen, where raid warnings show. TBC Anniversary:
-- RaidNotice_AddMessage on RaidWarningFrame; WoW: Forever:
-- RaidWarningUtil.AddMessage (its RaidNotice_AddMessage only comes with
-- the deprecation fallbacks)
function CDP:ScreenMessage(text)
    if RaidWarningUtil and RaidWarningUtil.AddMessage then
        RaidWarningUtil.AddMessage(text, ALERT_COLOR)
    elseif RaidNotice_AddMessage and RaidWarningFrame then
        RaidNotice_AddMessage(RaidWarningFrame, text, ALERT_COLOR)
    end
end

-- The pop-up: OK, or Open Cooldowns. In combat it waits for combat to
-- end (PLAYER_REGEN_ENABLED); what comes meanwhile joins its list. Both
-- clients' StaticPopup_OnClick call OnButton2 only with
-- selectCallbackByIndex (else button 2 calls OnCancel alone), and then a
-- button without its own OnButton does not close the pop-up.
function CDP:ShowAlertPopup()
    if not (self.popupLines and #self.popupLines > 0) then return end
    if InCombatLockdown and InCombatLockdown() then
        self.popupWaiting = true
        return
    end
    self.popupWaiting = false
    if not StaticPopupDialogs[ALERT_POPUP] then
        StaticPopupDialogs[ALERT_POPUP] = {
            text = "%s",
            button1 = OKAY or "OK",
            button2 = "Open Cooldowns",
            selectCallbackByIndex = true,
            OnButton1 = function() end,
            OnButton2 = function() CDP:Toggle() end,
            OnHide = function() CDP.popupLines = nil end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
        }
    end
    local text = "ProfessionBuddy: cooldowns ready\n\n" .. table.concat(self.popupLines, "\n")
    -- already open: the new list replaces it (OnHide would clear the lines)
    local lines = self.popupLines
    if StaticPopup_Hide then StaticPopup_Hide(ALERT_POPUP) end
    self.popupLines = lines
    StaticPopup_Show(ALERT_POPUP, text)
end

-- One check: the first after login is the summary
function CDP:CheckAlerts()
    local s = addon.db and addon.db.settings or {}
    local rows = self:NewlyReady(time())
    local summary = not self.alertsChecked
    self.alertsChecked = true
    if (s.cooldownAlertFor or "alts") == "off" then return end
    if summary and not s.cooldownAlertSummary then return end
    self:SendAlerts(rows, summary)
end

function CDP:StartAlerts()
    if self.alertTicker then return end
    self:CheckAlerts()
    if C_Timer and C_Timer.NewTicker then
        self.alertTicker = C_Timer.NewTicker(ALERT_SECONDS, function() CDP:CheckAlerts() end)
    end
end

addon:RegisterEvent("PLAYER_ENTERING_WORLD", function()
    if CDP.alertsStarting or CDP.alertTicker then return end
    CDP.alertsStarting = true
    if C_Timer and C_Timer.After then
        C_Timer.After(ALERT_FIRST_DELAY, function() CDP:StartAlerts() end)
    end
end)

addon:RegisterEvent("PLAYER_REGEN_ENABLED", function()
    if CDP.popupWaiting then CDP:ShowAlertPopup() end
end)
