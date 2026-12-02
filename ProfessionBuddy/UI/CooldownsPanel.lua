-- ProfessionBuddy  --  UI/CooldownsPanel.lua
-- The Cooldowns tab (2.2.6): every recipe with a cooldown that you and your
-- alts know, grouped by character, with when each is ready. Which recipes
-- have a cooldown and which share one timer come from the baked
-- addon.Cooldowns (Data/Cooldowns.lua, Data/Forever/Cooldowns.lua); the
-- ready times are the ones the scan and a cast save (Scanner.lua). Built
-- like the Shuffle tab (UI/ShufflePanel.lua).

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
}
local COL = {}
for _, c in ipairs(COLS) do COL[c.key] = c end

local WHO_FILTERS = { "Everyone", "You and alts", "Friends", "Guild" }
local WHO_ALLOWS = {
    ["Everyone"]     = { you = true, alt = true, friend = true, guild = true },
    ["You and alts"] = { you = true, alt = true },
    ["Friends"]      = { friend = true },
    ["Guild"]        = { guild = true },
}
-- Rows for these only: friends' and guildmates' synced times are not
-- listed yet
local LISTED = { you = true, alt = true }

-- PB's own names for the shared timers (the game's are in
-- addon.CooldownGroups): one row stands for every recipe on it
local GROUP_LABELS = { [310] = "Transmutes", [1174] = "Spheres" }

local GREEN, GREY = "|cff00ff00", "|cff808080"

local function Fmt(secs)
    local TSF = addon.TradeSkillFrame
    return TSF and TSF.FormatCooldown and TSF.FormatCooldown(secs) or tostring(math.floor(secs))
end

-- "Ready" in green, or the time left
local function LeftText(e)
    if e.left <= 0 then return GREEN .. "Ready|r" end
    return Fmt(e.left)
end

-- The collapsed characters, saved across /reload and relog by their
-- canonical key; nil = expanded. Created when first needed.
function CDP:CollapsedSet()
    addon.db.cooldownsCollapsed = addon.db.cooldownsCollapsed or {}
    return addon.db.cooldownsCollapsed
end

function CDP:IsCollapsed(key)
    return self:CollapsedSet()[addon:NormKey(key) or key] and true or false
end

function CDP:SetCollapsed(key, collapsed)
    self:CollapsedSet()[addon:NormKey(key) or key] = collapsed and true or nil
end

function CDP:Init()
    self.whoFilter = "Everyone"
    self.showReady = true
    self.sortKey = "cooldown"
    self.sortAsc = true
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
    local C, DS, SP = addon.Cooldowns, addon.DataStore, addon.ShufflePanel
    self.groups = {}
    if not (C and DS and SP) then return end
    local now = time()
    for key, charData in pairs(DS:GetAllCharacters() or {}) do
        local rel = type(charData) == "table" and SP:Relation(key, charData)
        if rel and LISTED[rel] and charData.professions
           and (rel == "you" or addon:ShowsFaction(charData, key)) then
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
                                  recipes = {}, readyAt = 0 }
                            byTimer[id] = e
                            rows[#rows + 1] = e
                        end
                        e.recipes[#e.recipes + 1] = name
                        e.icon = e.icon or rec.icon
                        e.itemID = e.itemID or rec.itemID
                        -- the game locks every recipe on a shared timer for
                        -- the same time: the latest one saved stands for it
                        if (rec.cooldownReadyAt or 0) > e.readyAt then e.readyAt = rec.cooldownReadyAt end
                    end
                end
            end
            if #rows > 0 then
                local g = { key = key, rel = rel, class = charData.class, rows = rows,
                            ready = 0, soonest = nil, nextLeft = nil }
                for _, e in ipairs(rows) do
                    table.sort(e.recipes)
                    e.open = e.recipes[1]
                    if e.timer then
                        e.label = (GROUP_LABELS[e.timer] or (addon.CooldownGroups and addon.CooldownGroups[e.timer])
                            or e.open) .. " (" .. #e.recipes .. ")"
                    else
                        e.label = e.open
                    end
                    e.left = math.max(0, e.readyAt - now)
                    if e.left <= 0 then
                        g.ready = g.ready + 1
                    elseif not g.nextLeft or e.left < g.nextLeft then
                        g.nextLeft = e.left
                    end
                    if not g.soonest or e.left < g.soonest then g.soonest = e.left end
                end
                self.groups[#self.groups + 1] = g
            end
        end
    end
end

----------------------------------------------------------------------
-- Sorting: the groups go by each character's soonest cooldown (Ready
-- first), or by name when the Who heading sorts; the rows inside a group
-- by the sorted column, a second click the other way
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
    return e.left
end

-- "2 ready, next in 4h 12m": a character's summary
function CDP:Summary(g)
    local parts = {}
    if g.ready > 0 then parts[#parts + 1] = g.ready .. " ready" end
    if g.nextLeft then parts[#parts + 1] = "next in " .. Fmt(g.nextLeft) end
    return table.concat(parts, ", ")
end

-- The groups the Who filter allows, sorted, each with the rows Show ready
-- lets through, flattened into the lines the list shows
function CDP:Filter()
    local allow = WHO_ALLOWS[self.whoFilter] or WHO_ALLOWS["Everyone"]
    local cmp = addon.ShufflePanel.CompareCells
    local key, asc = self.sortKey, self.sortAsc
    local groups = {}
    for _, g in ipairs(self.groups or {}) do
        if allow[g.rel] then
            local shown = {}
            for _, e in ipairs(g.rows) do
                if self.showReady or e.left > 0 then shown[#shown + 1] = e end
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
                -- the soonest of the rows shown, so with Show ready unticked
                -- a character's hidden ready rows don't put them first
                g.order = shown[1].left
                for _, e in ipairs(shown) do if e.left < g.order then g.order = e.left end end
                g.name = addon:ShortName(g.key)
                groups[#groups + 1] = g
            end
        end
    end
    table.sort(groups, function(a, b)
        if key == "who" then
            local first = cmp(a.name, b.name, asc)
            if first ~= nil then return first end
        elseif a.order ~= b.order then
            return a.order < b.order
        end
        if (a.rel == "you") ~= (b.rel == "you") then return a.rel == "you" end
        return a.key < b.key
    end)
    local lines = {}
    for _, g in ipairs(groups) do
        lines[#lines + 1] = { group = g }
        if not self:IsCollapsed(g.key) then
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
    row:RegisterForClicks("LeftButtonUp")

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

    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    Theme:Fill(hl, "guildRowHover")

    row:SetScript("OnClick", function(r)
        local line = r._line
        if not line then return end
        if line.group then
            -- a heading opens or closes its character's rows
            local g = line.group
            CDP:SetCollapsed(g.key, not CDP:IsCollapsed(g.key))
            CDP:Repaint()
            CDP:ShowRowTip(r)
            return
        end
        local e = line.entry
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
        for _, e in ipairs(all) do
            GameTooltip:AddDoubleLine(e.label, LeftText(e), 0.9, 0.9, 0.9, 1, 1, 1)
        end
        GameTooltip:AddLine(self:IsCollapsed(g.key) and "Click to show the rows." or "Click to hide the rows.",
            0.5, 0.5, 0.5)
    else
        local e = line.entry
        GameTooltip:SetText(e.label, 1, 1, 1)
        GameTooltip:AddLine(e.prof, 0.7, 0.7, 0.7)
        if e.timer then
            GameTooltip:AddLine("One shared timer for:", 1, 0.82, 0)
            for _, name in ipairs(e.recipes) do GameTooltip:AddLine("  " .. name, 0.9, 0.9, 0.9) end
        end
        if e.left <= 0 then
            GameTooltip:AddLine("Ready", 0, 1, 0)
        else
            GameTooltip:AddDoubleLine("Ready in " .. Fmt(e.left), ReadyAtText(e), 1, 0.82, 0, 1, 1, 1)
        end
        GameTooltip:AddLine("Click to open " .. e.open .. ".", 0.5, 0.5, 0.5)
    end
    GameTooltip:Show()
end

function CDP:CreateContent(parent)
    self.parent = parent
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
        local whoDD = CreateDropdown(filterBar, 140, WHO_FILTERS, self.whoFilter, function(val)
            self.whoFilter = val
            self:Repaint()
        end, "Who: ")
        whoDD:SetPoint("LEFT", 4, 0)
        self.whoDD = whoDD
    end

    local readyCheck = CreateFrame("CheckButton", nil, filterBar, "UICheckButtonTemplate")
    readyCheck:SetSize(20, 20)
    readyCheck:SetPoint("LEFT", self.whoDD or filterBar, self.whoDD and "RIGHT" or "LEFT", 8, 0)
    readyCheck:SetChecked(self.showReady)
    readyCheck:SetScript("OnClick", function(cb)
        self.showReady = cb:GetChecked() and true or false
        self:Repaint()
    end)
    readyCheck:SetScript("OnEnter", function(cb)
        GameTooltip:SetOwner(cb, "ANCHOR_TOP")
        GameTooltip:SetText("Show ready")
        GameTooltip:AddLine("List the cooldowns that are ready as well as the ones still running.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    readyCheck:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local readyLabel = filterBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    readyLabel:SetPoint("LEFT", readyCheck, "RIGHT", 2, 0)
    readyLabel:SetText("Show ready")
    self.readyCheck = readyCheck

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
                GameTooltip:AddLine("Sorts the characters by name. The other headings sort the rows under each character, and the characters go by their soonest cooldown.", 1, 1, 1, true)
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

-- Filters, sort, headers and rows from the list worked out last
function CDP:Repaint()
    if not self.parent then return end
    self:Filter()
    for key, btn in pairs(self.headerBtns or {}) do
        btn.label:SetText(btn.colLabel .. addon.ShufflePanel.SortMark(key == self.sortKey, self.sortAsc))
    end
    if self.readyCheck then self.readyCheck:SetChecked(self.showReady) end
    local maxScroll = math.max(0, #self.list - Rows())
    self.scrollBar:SetMinMaxValues(0, maxScroll)
    if (self.scrollOffset or 0) > maxScroll then self.scrollOffset = maxScroll end
    self.scrollBar:SetValue(self.scrollOffset or 0)
    if #self.list == 0 then
        local any = false
        local allow = WHO_ALLOWS[self.whoFilter] or WHO_ALLOWS["Everyone"]
        for _, g in ipairs(self.groups or {}) do
            if allow[g.rel] then any = true; break end
        end
        self.empty:SetText(any and "Every cooldown here is ready. Tick Show ready to list them."
            or "No one here knows a recipe with a cooldown.")
        self.empty:Show()
    else
        self.empty:Hide()
    end
    self:UpdateRows()
end

function CDP:UpdateRows()
    local shown = Rows()
    for i, row in ipairs(self.rows or {}) do
        local line = i <= shown and self.list and self.list[i + (self.scrollOffset or 0)] or nil
        row._line = line
        if line and line.group then
            local g = line.group
            local collapsed = self:IsCollapsed(g.key)
            local arrow = collapsed and "+ " or "- "
            if Theme:IsClassic() then arrow = Theme:ExpandIcon(collapsed) end
            local name = addon:ShortName(g.key)
            if g.class and addon.ClassColor then name = addon:ClassColor(g.class) .. name .. "|r" end
            local you = g.rel == "you" and (" " .. GREEN .. "(you)|r") or ""
            row.headText:SetText(arrow .. name .. you .. "  " .. GREY .. self:Summary(g) .. "|r")
            row.bg:Show(); row.headText:Show()
            row.icon:Hide()
            for _, fs in ipairs({ row.nameText, row.whoText, row.cdText, row.profText }) do fs:Hide() end
            row:Show()
        elseif line then
            local e = line.entry
            row.bg:Hide(); row.headText:Hide()
            local icon = e.icon
            if not icon and e.itemID then
                local get = GetItemIcon or (C_Item and C_Item.GetItemIconByID)
                icon = get and get(e.itemID)
            end
            row.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            row.icon:Show()
            row.nameText:SetText(e.label)
            row.whoText:SetText(addon:ShortName(e.key))
            row.cdText:SetText(LeftText(e))
            row.profText:SetText(e.prof)
            for _, fs in ipairs({ row.nameText, row.whoText, row.cdText, row.profText }) do fs:Show() end
            row:Show()
        else
            row:Hide()
        end
    end
end
