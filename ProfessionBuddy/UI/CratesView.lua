-- ProfessionBuddy  --  UI/CratesView.lua
-- The Shuffle tab's second view on WoW: Forever (2.2.0, Skeleton): every
-- Waylaid Supplies crate and Craftsman's Writ, what it asks for, how many
-- of that you and your alts hold, what the rest costs to buy ("To buy";
-- the crate's own tooltip keeps 2.1.0's whole "Fill cost"), who can
-- craft it, and the auction price of a writ or a Waylaid Crate (Sells),
-- to plan which to fill and which to sell.
-- A Waylaid Crate takes any one bundle from a list (2.2.0 TEST-c2,
-- Hircus): its row shows the bundle cheapest to fill from what you hold.
-- Unopened ones (a plain Waylaid Crate, the Sealed writs; TEST-c5) ask
-- for nothing until used: their row shows only what they sell for.
-- Rewards (money, experience, reputation) have no Forever source yet, so
-- they come in a later update (WAYLAID-WRITS-PLANNING-scope.md).
-- A writ this character turned in shows greyed out, with Already turned
-- in in its tooltip (2.2.3). Writs were daily (Hircus, 11-21/23); since
-- Forever's 2026-12-08 hotfix each is a one-time quest, per character
-- (C_QuestLog.IsAccountQuest is false for all 150, m4ru 12-10). So the
-- tooltip also names your alts that have not turned it in (2.2.7): each
-- character saves its own at login and on a turn-in (writsDone). Data:
-- Data/Forever/Waylaid.lua and Writs.lua, Forever tocs only.

local addon = ProfBuddy
local CV = addon:NewModule("CratesView")
addon.CratesView = CV

local Theme = addon.Theme

local ROW_HEIGHT   = 20
-- the list: the Shuffle tab's 478 px less this view's 26 px offset, the
-- 26 px filter bar, the 18 px heading bar, a 2 px gap and the 18 px
-- rewards line: 388 px
local VISIBLE_ROWS = 19

-- The rows that fit: fewer while the craft strip shows (UI:FitRows)
local function Rows()
    local UI = addon.UI
    return UI and UI.FitRows and UI:FitRows(VISIBLE_ROWS, ROW_HEIGHT) or VISIBLE_ROWS
end
CV.VisibleRows = Rows   -- for the harness

local COLS = {
    -- rows are 704 px; the last column ends 8 px short of the scroll bar
    -- (TEST-c6)
    { key = "name",  label = "Crate or writ", x = 6,   w = 218 },
    { key = "needs", label = "Needs",         x = 228, w = 176 },
    { key = "hold",  label = "You hold",      x = 408, w = 58  },
    { key = "cost",  label = "To buy",        x = 470, w = 68  },
    { key = "by",    label = "Crafted by",    x = 542, w = 96  },
    { key = "sells", label = "Auction",       x = 642, w = 54  },
}
local COL = {}
for _, c in ipairs(COLS) do COL[c.key] = c end
-- each column's cell in a row, for the column chooser
local CELLS = { name = "nameText", needs = "needsText", hold = "holdText", cost = "costText",
    by = "byText", sells = "sellsText" }

-- Which way a column sorts on its first click (as the Shuffle tab):
-- names A to Z, To buy cheapest first, You hold and Auction highest
-- first. A second click reverses it.
local SORT_DEFAULT_ASC = {
    name = true, needs = true, hold = false, cost = true, by = true, sells = false,
}

local TYPES = { "All", "Crates", "Writs" }
local NOT_CRAFTED = "Not crafted"
-- who can craft the requested item, nearest first (as the Shuffle tab)
local ORDER = { you = 1, alt = 2, friend = 3, guild = 4 }

local GetItemInfo = GetItemInfo or (C_Item and C_Item.GetItemInfo)
local function ItemIcon(id)
    local f = GetItemIcon or (C_Item and C_Item.GetItemIconByID)
    return f and f(id) or nil
end

-- Type, profession, the two boxes and the sort, kept with the window
-- state (UI:KeepTabFilters). profFilter nil = every profession.
local KEPT = { "typeFilter", "profFilter", "bagsOnly", "readyOnly", "sortKey", "sortAsc" }
local KEPT_DEFAULTS = { typeFilter = "All", bagsOnly = false, readyOnly = false, sortKey = "cost", sortAsc = true }
local TYPE_OK = {}
for _, v in ipairs(TYPES) do TYPE_OK[v] = true end
local function KeptValid(_, key, v)
    if key == "typeFilter" then return TYPE_OK[v] == true end
    if key == "sortKey" then return COL[v] ~= nil end
    if key == "profFilter" then return type(v) == "string" end
    return type(v) == "boolean"
end

function CV:Init()
    for _, k in ipairs(KEPT) do self[k] = KEPT_DEFAULTS[k] end
    if addon.UI and addon.UI.KeepTabFilters then
        addon.UI:KeepTabFilters("crates", self, KEPT, KEPT_DEFAULTS, KeptValid)
    end
end

-- Only where the crate and writ data loads (WoW: Forever)
function CV:Available()
    return (addon.Waylaid ~= nil) or (addon.Writs ~= nil) or (addon.WaylaidBundles ~= nil)
        or (addon.WaylaidUnopened ~= nil)
end

----------------------------------------------------------------------
-- The numbers
----------------------------------------------------------------------

-- How many of `itemID` you and your alts hold, bags and bank (the Held by
-- data; friends' bags don't count: you can only mail to yourself)
function CV:HeldByYou(itemID)
    local DS = addon.DataStore
    local total = 0
    for key, c in pairs(DS and DS:GetAllCharacters() or {}) do
        local mine = addon:SameKey(key, addon:PlayerKey())
        if mine or (not c.isRemote and addon:ShowsFaction(c, key)) then
            local inv = c.inventory
            local bags = inv and inv.bags or {}
            local bank = inv and inv.bank or {}
            total = total + (tonumber(bags[itemID]) or 0) + (tonumber(bank[itemID]) or 0)
        end
    end
    return total
end

-- The nearest person who can craft `itemID` ({ key, rel, prof, recipe }),
-- or nil, and the profession that makes it (nil when nothing does)
function CV:CraftedBy(itemID)
    local RDB, DS, SP = addon.RecipeDB, addon.DataStore, addon.ShufflePanel
    local refs = RDB and RDB:GetRecipesForItem(itemID) or {}
    local best
    for _, ref in ipairs(refs) do
        for key, c in pairs(DS and DS:GetAllCharacters() or {}) do
            local rel = SP and SP:Relation(key, c)
            local p = c.professions and c.professions[ref.profName]
            if rel and p and p.recipes and p.recipes[ref.recipeName]
               and (rel == "you" or addon:ShowsFaction(c, key))
               and (rel == "you" or not addon.CLASS_PROFS[ref.profName]) then
                if not best or ORDER[rel] < ORDER[best.rel]
                   or (ORDER[rel] == ORDER[best.rel] and key < best.key) then
                    best = { key = key, rel = rel, prof = ref.profName, recipe = ref.recipeName }
                end
            end
        end
    end
    return best, refs[1] and refs[1].profName or nil
end

-- This character turned this writ in: the game flags its quest done (a
-- one-time quest since the 12-08 hotfix). Asked on every draw, not kept
-- in the list (/pbt writs done fakes it here)
function CV:WritDone(id)
    local w = addon.Writs and addon.Writs[id]
    local q = w and w[3]
    if not q or not (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) then return false end
    return C_QuestLog.IsQuestFlaggedCompleted(q) and true or false
end

-- The writs this character turned in, saved in its own record so the
-- tooltip can name the alts that still can: at login, and on a turn-in
-- (its quest ID, in case the flag is not set yet). Never sent to friends:
-- Comm copies named fields only.
function CV:SaveWritsDone(turnedIn)
    local c = addon.db and addon.db.characters and addon.db.characters[addon:PlayerKey()]
    if not (c and addon.Writs) then return end
    local done = {}
    for id, w in pairs(addon.Writs) do
        if self:WritDone(id) or (turnedIn and w[3] == turnedIn) then done[id] = true end
    end
    c.writsDone = done
end

-- Your other characters that have not turned this writ in, and those PB
-- has not seen since 2.2.7 (no writsDone yet); the same faction rule as
-- the Held by counts. any = you have another character at all.
function CV:WritAlts(id)
    local notYet, unknown, any = {}, {}, false
    for key, c in pairs(addon.db and addon.db.characters or {}) do
        if not c.isRemote and not addon:SameKey(key, addon:PlayerKey()) and addon:ShowsFaction(c, key) then
            any = true
            if type(c.writsDone) ~= "table" then
                unknown[#unknown + 1] = addon:ShortName(key)
            elseif not c.writsDone[id] then
                notYet[#notYet + 1] = addon:ShortName(key)
            end
        end
    end
    table.sort(notYet); table.sort(unknown)
    return notYet, unknown, any
end

addon:RegisterEvent("PLAYER_ENTERING_WORLD", function() CV:SaveWritsDone() end)
addon:RegisterEvent("QUEST_TURNED_IN", function(_, questID) CV:SaveWritsDone(questID) end)

-- One row per crate and writ
function CV:Build()
    local P = addon.Prices
    self.all = {}
    self.loading = false
    if not (P and P:Enabled()) then return end
    local function add(id, need, kind)
        local item, count = need[1], need[2]
        local name = GetItemInfo(id)
        if not name then
            self.loading = true
            if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
            name = (kind == "writ" and "Craftsman's Writ: " or "Waylaid Supplies: ") .. (need[4] or ("item:" .. item))
        end
        local held = self:HeldByYou(item)
        local mp = P:MaterialPrice(item)
        local rest = math.max(0, count - held)
        local cost
        if rest == 0 then cost = 0
        elseif mp and mp.unit then cost = mp.unit * rest end
        local by, prof = self:CraftedBy(item)
        self.all[#self.all + 1] = {
            id = id, kind = kind, item = item, count = count, name = name,
            itemName = GetItemInfo(item) or need[4] or ("item:" .. item),
            held = held, ready = held >= count, cost = cost, partial = mp and mp.partial,
            by = by, prof = prof or NOT_CRAFTED,
            sells = kind == "writ" and P:AuctionPrice(id) or nil,
            inBags = self:HeldByYou(id) > 0,
        }
    end
    for id, need in pairs(addon.Waylaid or {}) do add(id, need, "crate") end
    for id, need in pairs(addon.Writs or {}) do add(id, need, "writ") end
    -- a Waylaid Crate: the row is its best bundle, the one you hold enough
    -- for (the first in the game's order), else the cheapest to fill from
    -- what you hold, else with no prices the one you hold the most of
    for id, list in pairs(addon.WaylaidBundles or {}) do
        local best, bestKey
        for _, b in ipairs(list) do
            local held = self:HeldByYou(b[1])
            local rest = math.max(0, b[2] - held)
            local mp = P:MaterialPrice(b[1])
            local cost
            if rest == 0 then cost = 0
            elseif mp and mp.unit then cost = mp.unit * rest end
            -- lower is better: priced by cost (a bundle you hold enough for
            -- costs 0), then unpriced by the share you hold
            local key = cost and 1 or 2
            local tie = cost or -(held / b[2])
            if not best or key < bestKey[1] or (key == bestKey[1] and tie < bestKey[2]) then
                best = { b = b, held = held, cost = cost, partial = mp and mp.partial }
                bestKey = { key, tie }
            end
        end
        local b = best.b
        local name = GetItemInfo(id)
        if not name then
            self.loading = true
            if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
            name = "Waylaid Crate: " .. (list.name or ("item:" .. id))
        end
        local by, prof = self:CraftedBy(b[1])
        self.all[#self.all + 1] = {
            id = id, kind = "crate", item = b[1], count = b[2], name = name,
            itemName = GetItemInfo(b[1]) or b[3], more = #list - 1,
            held = best.held, ready = best.held >= b[2], cost = best.cost, partial = best.partial,
            by = by, prof = prof or NOT_CRAFTED, inBags = self:HeldByYou(id) > 0,
            -- a Waylaid Crate sells at auction (it doesn't bind): fill it
            -- for the reward, or sell it (m4ru, TEST-c4)
            sells = P:AuctionPrice(id),
        }
    end
    -- unopened: sell it as it is, or open it (m4ru, TEST-c5). Nothing to
    -- fill, hold or buy, so those columns stay blank and sort last
    for id, u in pairs(addon.WaylaidUnopened or {}) do
        local name = GetItemInfo(id)
        if not name then
            self.loading = true
            if C_Item and C_Item.RequestLoadItemDataByID then C_Item.RequestLoadItemDataByID(id) end
            name = u[2] or ("item:" .. id)
        end
        self.all[#self.all + 1] = {
            -- no profession: listed under Prof: All only (TEST-c8, m4ru)
            id = id, kind = u[1], name = name, unopened = true, held = 0, ready = false,
            prof = nil, inBags = self:HeldByYou(id) > 0, sells = P:AuctionPrice(id),
        }
    end
end

-- Click a header: that column, or the other way when it is the sorted one
function CV:SetSort(key)
    if self.sortKey == key then
        self.sortAsc = not self.sortAsc
    else
        self.sortKey = key
        self.sortAsc = SORT_DEFAULT_ASC[key] and true or false
    end
    self:Repaint()
end

-- A row's value in one column, as the row shows it (nil = blank), and a
-- second one for rows the first ties: Needs by item, then how many; You
-- hold by how much of the fill you hold, then how many
function CV:SortValue(e, key)
    if key == "name" then return e.name end
    -- an unopened one holds nothing: blank (its Needs, To buy and Crafted
    -- by are nil already)
    if e.unopened and key == "hold" then return nil end
    if key == "needs" then return e.itemName, e.count end
    if key == "hold" then return math.min(e.held, e.count) / math.max(e.count, 1), e.held end
    if key == "by" then return e.by and addon:ShortName(e.by.key) or nil end
    if key == "sells" then return e.sells end
    return e.cost
end

-- The rows that pass the filters, sorted by the clicked column (blank
-- last either way), then by name
function CV:Filter()
    local list = {}
    for _, e in ipairs(self.all or {}) do
        if (self.typeFilter == "All" or (self.typeFilter == "Crates") == (e.kind == "crate"))
           and (not self.profFilter or e.prof == self.profFilter)
           and (not self.bagsOnly or e.inBags)
           and (not self.readyOnly or e.ready) then
            list[#list + 1] = e
        end
    end
    local key, asc = self.sortKey, self.sortAsc
    local cmp = addon.ShufflePanel.CompareCells
    for _, e in ipairs(list) do e._sortA, e._sortB = self:SortValue(e, key) end
    table.sort(list, function(a, b)
        local first = cmp(a._sortA, b._sortA, asc)
        if first == nil then first = cmp(a._sortB, b._sortB, asc) end
        if first ~= nil then return first end
        if a.name ~= b.name then return a.name < b.name end
        return a.id < b.id
    end)
    self.list = list
end

----------------------------------------------------------------------
-- Layout: built on the Shuffle tab's content frame, shown in place of the
-- shuffle list (SP:SetView)
----------------------------------------------------------------------
function CV:CreateRow(parent)
    local row = CreateFrame("Button", nil, parent)
    row:RegisterForClicks("LeftButtonUp")

    local icon = row:CreateTexture(nil, "ARTWORK")
    icon:SetSize(16, 16)
    icon:SetPoint("LEFT", COL.name.x, 0)
    icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
    row.icon = icon

    local function cell(col, justify, x)
        local fs = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("LEFT", x or col.x, 0)
        fs:SetWidth(col.w - ((x or col.x) - col.x))
        fs:SetJustifyH(justify or "LEFT")
        fs:SetWordWrap(false)
        return fs
    end
    row.nameText  = cell(COL.name, "LEFT", COL.name.x + 20)
    row.needsText = cell(COL.needs)
    row.holdText  = cell(COL.hold, "RIGHT")
    row.costText  = cell(COL.cost, "RIGHT")
    row.byText    = cell(COL.by, "LEFT", COL.by.x + 6)
    row.sellsText = cell(COL.sells, "RIGHT")

    local hl = row:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    Theme:Fill(hl, "guildRowHover")

    -- a click opens the requested item's recipe, when someone can craft it
    row:SetScript("OnClick", function(r)
        local e = r._entry
        local tsf = addon.TradeSkillFrame
        if e and e.by and tsf and tsf.OpenRecipeFor then
            tsf:OpenRecipeFor(e.by.key, e.by.prof, e.by.recipe, false)
        end
    end)
    row:SetScript("OnEnter", function(r)
        local e = r._entry
        if not e then return end
        GameTooltip:SetOwner(r, "ANCHOR_RIGHT")
        GameTooltip:SetItemByID(e.id)   -- the crate's or writ's own tooltip, with its fill cost
        GameTooltip:AddLine(" ")
        if e.kind == "writ" and not e.unopened then
            if self:WritDone(e.id) then
                GameTooltip:AddLine("Already turned in on this character.", 1, 0.5, 0.25)
            end
            local notYet, unknown, any = self:WritAlts(e.id)
            if #notYet > 0 then
                GameTooltip:AddLine("Not turned in yet: " .. table.concat(notYet, ", "), 0.8, 0.8, 0.8, true)
            end
            if #unknown > 0 then
                GameTooltip:AddLine("Not known yet: " .. table.concat(unknown, ", ") .. " (log in once)", 0.5, 0.5, 0.5, true)
            end
            if any and #notYet == 0 and #unknown == 0 then
                GameTooltip:AddLine("Turned in on all your alts.", 0.8, 0.8, 0.8)
            end
        end
        if e.unopened then
            GameTooltip:AddLine("You and your alts hold " .. self:HeldByYou(e.id) .. ".", 0.8, 0.8, 0.8, true)
            GameTooltip:Show()
            return
        end
        -- what's left to buy after what you hold: the column; the crate's
        -- own Fill cost above is the whole fill (TEST-b review)
        local P = addon.Prices
        local toBuy = e.cost and (P:Money(e.cost) .. (e.partial and e.cost > 0 and "+" or "")) or "|cffff4444?|r"
        GameTooltip:AddDoubleLine("To buy:", toBuy, 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddLine("You and your alts hold " .. e.held .. " of " .. e.count .. " " .. e.itemName .. ".",
            0.8, 0.8, 0.8, true)
        if (e.more or 0) > 0 then
            GameTooltip:AddLine("This row shows the bundle cheapest to fill from what you hold.", 0.8, 0.8, 0.8, true)
        end
        if e.by then
            GameTooltip:AddLine("Click to open " .. e.by.recipe .. " (" .. addon:ShortName(e.by.key) .. ").", 0.5, 0.5, 0.5)
        end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return row
end

function CV:Create(parent)
    if self.frame then return end
    if addon.UI and addon.UI.LoadTabFilters then addon.UI:LoadTabFilters(self) end
    local CreateDropdown = addon.CreateDropdown
    local f = CreateFrame("Frame", nil, parent)
    f:SetPoint("TOPLEFT", 0, -26)
    f:SetPoint("BOTTOMRIGHT", 0, 0)
    f:Hide()
    self.frame = f

    local filterBar = CreateFrame("Frame", nil, f)
    filterBar:SetPoint("TOPLEFT", 0, 0)
    filterBar:SetPoint("TOPRIGHT", 0, 0)
    filterBar:SetHeight(22)
    self.filterBar = filterBar

    if CreateDropdown then
        local typeDD = CreateDropdown(filterBar, 120, TYPES, self.typeFilter, function(val)
            self.typeFilter = val
            self:Repaint()
        end, "Type: ")
        typeDD:SetPoint("LEFT", 4, 0)
        self.typeDD = typeDD

        local profDD = CreateDropdown(filterBar, 150, { "All" }, "All", function(val)
            if val == "All" then self.profFilter = nil else self.profFilter = val end
            self:Repaint()
        end, "Prof: ")
        profDD:SetPoint("LEFT", typeDD, "RIGHT", 6, 0)
        self.profDD = profDD
    end

    local function check(label, tip, anchor, onClick)
        local cb = CreateFrame("CheckButton", nil, filterBar, "UICheckButtonTemplate")
        cb:SetSize(20, 20)
        cb:SetPoint("LEFT", anchor or filterBar, anchor and "RIGHT" or "LEFT", anchor and 8 or 4, 0)
        cb:SetScript("OnClick", function(b) onClick(b:GetChecked() and true or false); self:Repaint() end)
        cb:SetScript("OnEnter", function(b)
            GameTooltip:SetOwner(b, "ANCHOR_TOP")
            GameTooltip:SetText(label)
            GameTooltip:AddLine(tip, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        cb:SetScript("OnLeave", function() GameTooltip:Hide() end)
        local fs = filterBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("LEFT", cb, "RIGHT", 2, 0)
        fs:SetText(label)
        cb.label = fs
        return cb
    end
    self.bagsCheck = check("You hold one", "Only the crates and writs you or your alts hold, in bags or bank.",
        self.profDD, function(v) self.bagsOnly = v end)
    self.readyCheck = check("Ready to fill", "Only the ones you and your alts hold enough for.",
        self.bagsCheck.label, function(v) self.readyOnly = v end)
    self.bagsCheck:SetChecked(self.bagsOnly)
    self.readyCheck:SetChecked(self.readyOnly)

    -- Column headers: each one sorts (CV:SetSort)
    local headerBar = CreateFrame("Frame", nil, f)
    headerBar:SetPoint("TOPLEFT", 0, -26)
    headerBar:SetPoint("TOPRIGHT", 0, -26)
    headerBar:SetHeight(18)
    local headerBg = headerBar:CreateTexture(nil, "BACKGROUND")
    headerBg:SetAllPoints()
    Theme:Fill(headerBg, "columnHeader")
    self.headerBtns = {}
    for _, c in ipairs(COLS) do
        local btn = CreateFrame("Button", nil, headerBar)
        btn:SetPoint("LEFT", c.x, 0)
        btn:SetSize(c.w, 18)
        local fs = btn:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        local right = c.key == "hold" or c.key == "cost" or c.key == "sells"
        -- one side only, no width: the ^ or v never cuts a label short in
        -- a narrow column
        fs:SetPoint(right and "RIGHT" or "LEFT", 0, 0)
        fs:SetJustifyH(right and "RIGHT" or "LEFT")
        fs:SetWordWrap(false)
        btn.label = fs
        btn.colLabel = c.label
        local hl = btn:CreateTexture(nil, "HIGHLIGHT")
        hl:SetAllPoints()
        Theme:Fill(hl, "columnHeaderHover")
        btn:SetScript("OnClick", function() self:SetSort(c.key) end)
        btn.sortKey = c.key
        self.headerBtns[c.key] = btn
    end
    local CC = addon.ColumnChooser
    self.columns = { view = "crates", cols = COLS, grow = { "name", "needs" }, headers = self.headerBtns,
        cells = CELLS, inset = { name = 20, by = 6 }, changed = function() self:Repaint() end }
    self.columnsBtn = CC:Attach(headerBar, self.columns, function(key) self:SetSort(key) end)

    local listFrame = CreateFrame("Frame", nil, f)
    listFrame:SetPoint("TOPLEFT", headerBar, "BOTTOMLEFT", 0, -2)
    listFrame:SetPoint("BOTTOMRIGHT", f, "BOTTOMRIGHT", 0, 18)
    self.listFrame = listFrame

    self.rows = {}
    for i = 1, VISIBLE_ROWS do
        local row = self:CreateRow(listFrame)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
        row:SetPoint("RIGHT", -16, 0)
        row:SetHeight(ROW_HEIGHT)
        self.rows[i] = row
    end

    local scrollBar = CreateFrame("Slider", "ProfBuddyCratesScroll", listFrame)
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

    self.empty = listFrame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    self.empty:SetPoint("TOPLEFT", 6, -8)
    self.empty:SetPoint("RIGHT", -22, 0)
    self.empty:SetJustifyH("LEFT")
    self.empty:Hide()

    local rewards = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    rewards:SetPoint("BOTTOMLEFT", 6, 2)
    rewards:SetText("Reward details (money, experience, reputation) come in a later update.")
    self.rewardsLine = rewards

    -- a writ turned in with the list open greys out at once (the alt lists
    -- are read on hover, so the order against SaveWritsDone does not matter)
    f:RegisterEvent("QUEST_TURNED_IN")
    f:SetScript("OnEvent", function()
        if f:IsVisible() then CV:UpdateRows() end
    end)

    self.scrollOffset = 0
end

function CV:Show() if self.frame then self.frame:Show(); self:Refresh() end end
function CV:Hide() if self.frame then self.frame:Hide() end end

-- Work the list out again (on show, and after an item loads)
function CV:Refresh()
    if not (self.frame and self.frame:IsShown()) then return end
    self:Build()
    self:SyncProfDropdown()
    self:Repaint()
    if self.loading then
        self._tries = (self._tries or 0) + 1
        if self._tries <= 3 then
            C_Timer.After(1, function()
                if CV.frame and CV.frame:IsVisible() then CV:Refresh() end
            end)
        end
    else
        self._tries = 0
    end
end

function CV:SyncProfDropdown()
    if not self.profDD then return end
    local seen, opts = {}, { "All" }
    for _, e in ipairs(self.all or {}) do
        if e.prof and not seen[e.prof] then seen[e.prof] = true; opts[#opts + 1] = e.prof end
    end
    table.sort(opts, function(a, b)
        if a == "All" then return true elseif b == "All" then return false end
        if a == NOT_CRAFTED then return false elseif b == NOT_CRAFTED then return true end
        return a < b
    end)
    -- a kept profession waits for a list to check it against
    if self.profFilter and next(seen) and not seen[self.profFilter] then self.profFilter = nil end
    self.profDD:SetOptions(opts)
    self.profDD:SetValue(self.profFilter or "All")
end

-- The menus and the boxes show the filters (a kept or reset value)
function CV:SyncFilterWidgets()
    if self.typeDD then self.typeDD:SetValue(self.typeFilter) end
    if self.profDD then self.profDD:SetValue(self.profFilter or "All") end
    if self.bagsCheck then self.bagsCheck:SetChecked(self.bagsOnly) end
    if self.readyCheck then self.readyCheck:SetChecked(self.readyOnly) end
end

function CV:Repaint()
    if not self.frame then return end
    -- a sort kept on a hidden column (perhaps hidden on another character)
    local CC = addon.ColumnChooser
    local instead = CC:SortInstead("crates", self.sortKey, "cost", "name")
    if instead then self.sortKey, self.sortAsc = instead, SORT_DEFAULT_ASC[instead] and true or false end
    self.columns.rows = self.rows
    CC:Place(self.columns)
    self:Filter()
    for _, btn in pairs(self.headerBtns or {}) do
        btn.label:SetText(btn.colLabel .. addon.ShufflePanel.SortMark(btn.sortKey == self.sortKey, self.sortAsc))
    end
    local P = addon.Prices
    local maxScroll = math.max(0, #self.list - Rows())
    self.scrollBar:SetMinMaxValues(0, maxScroll)
    if (self.scrollOffset or 0) > maxScroll then self.scrollOffset = maxScroll end
    self.scrollBar:SetValue(self.scrollOffset or 0)
    if not (P and P:Enabled()) then
        self.empty:SetText("Prices are off. Select Show prices in Settings, under Prices, to see what filling each costs.")
        self.empty:Show()
    elseif #self.list == 0 then
        self.empty:SetText("No crate or writ matches these filters.")
        self.empty:Show()
    else
        self.empty:Hide()
    end
    self:UpdateRows()
end

function CV:UpdateRows()
    local P = addon.Prices
    local shown = Rows()
    for i, row in ipairs(self.rows or {}) do
        local e = i <= shown and self.list and self.list[i + (self.scrollOffset or 0)] or nil
        row._entry = e
        if e and P then
            local done = e.kind == "writ" and not e.unopened and self:WritDone(e.id)
            row:SetAlpha(done and 0.45 or 1)
            row.icon:SetDesaturated(done and true or false)
            row.icon:SetTexture(ItemIcon(e.id) or "Interface\\Icons\\INV_Misc_QuestionMark")
            row.nameText:SetText(e.name)
            if e.unopened then
                row.needsText:SetText("|cff808080Unopened|r")
                row.holdText:SetText("")
                row.costText:SetText("")
                row.byText:SetText("")
            else
                local more = (e.more or 0) > 0 and (" (or " .. e.more .. " more)") or ""
                row.needsText:SetText(e.count .. " x " .. e.itemName .. more)
                local hold = e.held .. "/" .. e.count
                row.holdText:SetText(e.ready and ("|cff00ff00" .. hold .. "|r") or hold)
                if e.cost then
                    row.costText:SetText(P:Money(e.cost, true) .. (e.partial and e.cost > 0 and "+" or ""))
                else
                    row.costText:SetText("|cffff4444?|r")
                end
                row.byText:SetText(e.by and addon:ShortName(e.by.key) or "|cff808080-|r")
            end
            row.sellsText:SetText(e.sells and P:Money(e.sells, true) or "")
            row:Show()
        else
            row:Hide()
        end
    end
end
