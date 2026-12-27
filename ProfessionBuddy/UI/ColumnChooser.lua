----------------------------------------------------------------------
-- ProfessionBuddy  --  UI/ColumnChooser.lua
-- Choose which columns a grid shows (2.2.11): the Shuffle tab's two
-- views. A small button at the right end of the header bar, or a
-- right-click on any header, opens a list of the columns with a box
-- each. What is HIDDEN is saved, for the whole account, in
-- settings.hiddenColumns[view], so a column added later shows by itself.
----------------------------------------------------------------------

local addon = ProfBuddy
local Theme = addon.Theme
local CC = addon:NewModule("ColumnChooser")

local GAP = 4       -- between two columns, as their fixed positions have it
local ROW_H = 20
local MENU_W = 170
local MENU_NAME = "ProfBuddyColumnMenu"

-- This view's hidden columns ({ [key] = true }). Read only: nothing is
-- written until a box is clicked.
local NONE = {}
function CC:Hidden(view)
    local all = addon.db and addon.db.settings and addon.db.settings.hiddenColumns
    return type(all) == "table" and type(all[view]) == "table" and all[view] or NONE
end

function CC:SetHidden(view, key, hidden)
    local st = addon.db.settings
    if type(st.hiddenColumns) ~= "table" then st.hiddenColumns = {} end
    if type(st.hiddenColumns[view]) ~= "table" then st.hiddenColumns[view] = {} end
    st.hiddenColumns[view][key] = hidden and true or nil
end

function CC:ShowAll(view)
    local all = addon.db.settings.hiddenColumns
    if type(all) == "table" then all[view] = nil end
end

-- Where each shown column goes: { [key] = { x, w } }. The first column
-- (the name) always shows. Hidden columns' room is shared by the keys in
-- `grow` that show, so the last column ends where it always did.
function CC:Layout(cols, hidden, grow)
    local freed, takers = 0, {}
    for i, c in ipairs(cols) do
        if i > 1 and hidden[c.key] then freed = freed + c.w + GAP end
    end
    for _, key in ipairs(grow) do
        if not hidden[key] or key == cols[1].key then takers[#takers + 1] = key end
    end
    local extra, left = {}, freed
    for i, key in ipairs(takers) do
        local share = math.floor(left / (#takers - i + 1))
        extra[key], left = share, left - share
    end
    local out, x = {}, cols[1].x
    for i, c in ipairs(cols) do
        if i == 1 or not hidden[c.key] then
            local w = c.w + (extra[c.key] or 0)
            out[c.key] = { x = x, w = w }
            x = x + w + GAP
        end
    end
    return out
end

-- Move a grid's headers and row cells to the layout. `spec`: view, cols,
-- grow, headers (key -> button), rows, cells (key -> the row's field),
-- inset (key -> how far a cell starts inside its column).
function CC:Place(spec)
    local at = self:Layout(spec.cols, self:Hidden(spec.view), spec.grow)
    for _, c in ipairs(spec.cols) do
        local p, btn = at[c.key], spec.headers and spec.headers[c.key]
        if btn then
            if p then
                btn:ClearAllPoints()
                btn:SetPoint("LEFT", p.x, 0)
                btn:SetSize(p.w, 18)
                btn:Show()
            else
                btn:Hide()
            end
        end
        local field, inset = spec.cells[c.key], spec.inset[c.key] or 0
        for _, row in ipairs(spec.rows or {}) do
            local fs = row[field]
            if fs and p then
                fs:ClearAllPoints()
                fs:SetPoint("LEFT", p.x + inset, 0)
                fs:SetWidth(p.w - inset)
                fs:Show()
            elseif fs then
                fs:Hide()
            end
        end
    end
end

-- The column to sort on when `key` is hidden: the view's default, or the
-- name when that is hidden too. Nil when `key` shows.
function CC:SortInstead(view, key, default, name)
    local hidden = self:Hidden(view)
    if not hidden[key] or key == name then return nil end
    return hidden[default] and name or default
end

----------------------------------------------------------------------
-- The menu
----------------------------------------------------------------------
function CC:EnsureMenu()
    if self.menu then return self.menu end
    local m = CreateFrame("Frame", MENU_NAME, UIParent, "BackdropTemplate")
    m:SetFrameStrata("FULLSCREEN_DIALOG")
    Theme:SetBackdrop(m, "menu")
    Theme:BackdropColor(m, "menu")
    Theme:BorderColor(m, "menu")
    m:EnableMouse(true)
    m:SetClampedToScreen(true)
    m:SetWidth(MENU_W)
    m:Hide()

    m.title = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    m.title:SetPoint("TOPLEFT", 8, -7)
    m.title:SetTextColor(1, 0.82, 0)
    m.title:SetText("Columns")
    m.boxes = {}

    local all = CreateFrame("Button", nil, m)
    all:SetSize(MENU_W - 8, ROW_H)
    local ahl = all:CreateTexture(nil, "HIGHLIGHT")
    ahl:SetAllPoints()
    Theme:Fill(ahl, "menuHover")
    all.text = all:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    all.text:SetPoint("LEFT", 8, 0)
    all.text:SetText("Show all columns")
    all:SetScript("OnClick", function()
        CC:ShowAll(m.spec.view)
        CC:Fill()
        m.spec.changed()
    end)
    m.all = all

    -- a click anywhere else closes it, as the Guild tab's menu does
    local catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("DIALOG")
    catcher:RegisterForClicks("AnyUp")
    catcher:Hide()
    catcher:SetScript("OnClick", function() m:Hide() end)
    m:SetScript("OnShow", function() catcher:Show() end)
    m:SetScript("OnHide", function() catcher:Hide() end)
    table.insert(UISpecialFrames, MENU_NAME)   -- Escape closes it

    self.menu = m
    return m
end

-- One box per column after the name, ticked when it shows
function CC:Fill()
    local m = self.menu
    local spec, hidden = m.spec, self:Hidden(m.spec.view)
    local n = 0
    for i, c in ipairs(spec.cols) do
        if i > 1 then
            n = n + 1
            local cb = m.boxes[n]
            if not cb then
                cb = CreateFrame("CheckButton", nil, m, "UICheckButtonTemplate")
                cb:SetSize(20, 20)
                cb:SetPoint("TOPLEFT", 6, -22 - (n - 1) * ROW_H)
                cb.label = cb:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                cb.label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
                cb:SetScript("OnClick", function(box)
                    CC:SetHidden(m.spec.view, box.key, not box:GetChecked())
                    m.spec.changed()
                end)
                m.boxes[n] = cb
            end
            cb.key = c.key
            cb.label:SetText(c.label)
            cb:SetChecked(not hidden[c.key])
            cb:Show()
        end
    end
    for i = n + 1, #m.boxes do m.boxes[i]:Hide() end
    m.all:ClearAllPoints()
    m.all:SetPoint("TOPLEFT", 4, -26 - n * ROW_H)
    m:SetHeight(32 + (n + 1) * ROW_H)
end

-- Open under `anchor`; the same anchor again closes it
function CC:Open(spec, anchor)
    local m = self:EnsureMenu()
    local again = m:IsShown() and m.anchor == anchor
    if addon.CloseAllPopups then addon.CloseAllPopups() end
    if again then return end
    m.spec, m.anchor = spec, anchor
    -- the window's size, so the menu reads as part of it
    local win = addon.UI and addon.UI.frame
    if win and win.GetEffectiveScale then
        m:SetScale(win:GetEffectiveScale() / UIParent:GetEffectiveScale())
    end
    self:Fill()
    m:ClearAllPoints()
    m:SetPoint("TOPRIGHT", anchor, "BOTTOMRIGHT", 0, -2)
    m:Show()
end

-- The header bar's button (three upright bars, drawn: no icon file), and
-- right-click on each header. `spec` is read when the menu opens.
function CC:Attach(headerBar, spec, onSort)
    for key, btn in pairs(spec.headers) do
        btn:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        btn:SetScript("OnClick", function(b, mouse)
            if mouse == "RightButton" then CC:Open(spec, b) else onSort(key) end
        end)
    end
    local b = CreateFrame("Button", nil, headerBar)
    b:SetSize(16, 16)
    b:SetPoint("RIGHT", headerBar, "RIGHT", -1, 0)
    for i = 0, 2 do
        local bar = b:CreateTexture(nil, "ARTWORK")
        bar:SetSize(3, 10)
        bar:SetPoint("LEFT", 2 + i * 5, 0)
        bar:SetColorTexture(1, 0.82, 0, 1)
    end
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    Theme:Fill(hl, "columnHeaderHover")
    b:SetScript("OnClick", function(btn) CC:Open(spec, btn) end)
    b:SetScript("OnEnter", function(btn)
        GameTooltip:SetOwner(btn, "ANCHOR_TOP")
        GameTooltip:SetText("Columns")
        GameTooltip:AddLine("Choose which columns to show. Right-click a header for the same list.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return b
end
