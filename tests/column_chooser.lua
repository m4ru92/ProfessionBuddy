-- 2.2.11: the column chooser (UI/ColumnChooser.lua) on the Shuffle tab.
-- Run by the WoW: Forever harness (Vendor shuffle and Crates and writs)
-- and by the TBC Classic Anniversary window harness in both looks, with
-- the Shuffle tab built and showing: COLUMN_CHOOSER_TESTS().
function COLUMN_CHOOSER_TESTS()
    local PB = ProfBuddy
    local SP, CC, S = PB.ShufflePanel, PB.ColumnChooser, PB.db.settings
    local CV = PB.CratesView
    local function check(ok, msg) if not ok then error("column chooser: " .. msg, 2) end end
    local function click(f, mouse) f:GetScript("OnClick")(f, mouse) end
    local function x(btn) return rawget(btn, "_lastPoint")[2] end
    local function w(btn) return rawget(btn, "_size")[1] end

    -- as 2.2.10 places them: nothing moves until a box is clicked
    local TODAY = {
        shuffle = { { "recipe", 6, 200 }, { "who", 210, 130 }, { "cost", 344, 70 }, { "sell", 418, 66 },
            { "profit", 488, 70 }, { "roi", 562, 44 }, { "hour", 610, 78 } },
        crates = { { "name", 6, 218 }, { "needs", 228, 176 }, { "hold", 408, 58 }, { "cost", 470, 68 },
            { "by", 542, 96 }, { "sells", 642, 54 } },
    }
    local CELL = {
        shuffle = { recipe = "nameText", who = "whoText", cost = "costText", sell = "sellText",
            profit = "profitText", roi = "roiText", hour = "hourText" },
        crates = { name = "nameText", needs = "needsText", hold = "holdText", cost = "costText",
            by = "byText", sells = "sellsText" },
    }
    local INSET = { shuffle = { recipe = 20 }, crates = { name = 20, by = 6 } }
    local views = { { "shuffle", SP, "profit" } }
    if CV and CV.frame then views[2] = { "crates", CV, "cost" } end

    S.hiddenColumns = nil
    for _, v in ipairs(views) do
        local view, mod, default = v[1], v[2], v[3]
        SP:SetView(view)
        local cols = mod.columns.cols
        local today = TODAY[view]
        local last = today[#today][2] + today[#today][3]

        local function placed()
            local hidden = CC:Hidden(view)
            local at, finish = 6, nil
            for i, t in ipairs(today) do
                local key = t[1]
                local btn = mod.headerBtns[key]
                if i > 1 and hidden[key] then
                    check(not btn:IsShown(), view .. " " .. key .. " header still shows")
                    for _, row in ipairs(mod.rows) do
                        check(not row[CELL[view][key]]:IsShown(), view .. " " .. key .. " cell still shows")
                    end
                else
                    check(btn:IsShown() and x(btn) == at, view .. " " .. key .. " at " .. x(btn) .. ", not " .. at)
                    local inset = INSET[view][key] or 0
                    for _, row in ipairs(mod.rows) do
                        local fs = row[CELL[view][key]]
                        check(fs:IsShown() and rawget(fs, "_lastPoint")[2] == at + inset, view .. " " .. key .. " cell out of place")
                    end
                    at = at + w(btn) + 4
                    finish = at - 4
                end
            end
            return finish
        end

        mod:Repaint()
        for _, t in ipairs(today) do
            local btn = mod.headerBtns[t[1]]
            check(x(btn) == t[2] and w(btn) == t[3], view .. " " .. t[1] .. " moved: " .. x(btn) .. " " .. w(btn))
        end
        check((S.hiddenColumns or {})[view] == nil, "settings written before a box was clicked")

        -- every mix of hidden columns ends where it does today
        for mask = 0, 2 ^ (#cols - 1) - 1 do
            for i = 2, #cols do CC:SetHidden(view, cols[i].key, math.floor(mask / 2 ^ (i - 2)) % 2 == 1) end
            mod:Repaint()
            local finish = placed()
            check(finish == last, view .. " mix " .. mask .. " ends at " .. finish .. ", not " .. last)
        end
        CC:ShowAll(view)
        mod:Repaint()

        -- the button opens the list, the same button closes it
        click(mod.columnsBtn)
        local m = CC.menu
        check(m:IsShown(), "the button did not open the menu")
        check(m.boxes[1].label:GetText() == cols[2].label, "first box: " .. tostring(m.boxes[1].label:GetText()))
        -- the mock checkbox keeps no tick: give each box one, and fill again
        for _, cb in ipairs(m.boxes) do
            rawset(cb, "SetChecked", function(b, on) rawset(b, "_checked", on and true or false) end)
            rawset(cb, "GetChecked", function(b) return rawget(b, "_checked") end)
        end
        CC:Fill()
        local shown = 0
        for _, cb in ipairs(m.boxes) do if cb:IsShown() then shown = shown + 1; check(cb:GetChecked(), "a box unticked") end end
        check(shown == #cols - 1, view .. " menu has " .. shown .. " boxes")
        click(mod.columnsBtn)
        check(not m:IsShown(), "the button did not close the menu")

        -- right-click a header: the menu, and no sort
        local key, asc = mod.sortKey, mod.sortAsc
        click(mod.headerBtns[default], "RightButton")
        check(m:IsShown() and mod.sortKey == key and mod.sortAsc == asc, "right-click sorted or opened nothing")
        -- untick the sorted column: it goes, the menu stays, the sort moves to the name
        click(mod.headerBtns[cols[2].key], "LeftButton")
        check(mod.sortKey == cols[2].key, "left-click no longer sorts")
        local box = m.boxes[1]
        box:SetChecked(false); click(box)
        check(m:IsShown() and not mod.headerBtns[cols[2].key]:IsShown(), "unticking did not hide at once")
        check(mod.sortKey == default, view .. " sort stayed on a hidden column: " .. mod.sortKey)
        -- a sort kept on a hidden column (hidden on another character)
        CC:SetHidden(view, default, true)
        mod.sortKey = cols[2].key
        mod:Repaint()
        check(mod.sortKey == cols[1].key and mod.sortAsc == true, view .. " with the default hidden too: " .. mod.sortKey)
        check(S.hiddenColumns[view][cols[2].key] == true, "not saved")
        -- a name the list doesn't know does no harm
        S.hiddenColumns[view].someday = true
        mod:Repaint()
        click(m.all)
        check(S.hiddenColumns[view] == nil and mod.headerBtns[cols[2].key]:IsShown() and m.boxes[1]:GetChecked(), "Show all columns")
        check(placed() == last, "not back to today's places")
        CC.menu:Hide()
    end

    -- each view keeps its own, and the menu closes with the view and the window
    if views[2] then
        CC:SetHidden("crates", "sells", true)
        SP:SetView("shuffle"); SP:Repaint()
        check(SP.headerBtns.hour:IsShown() and CC:Hidden("shuffle").sells == nil, "Crates' choice reached Shuffle")
        CC:ShowAll("crates")
        click(SP.columnsBtn)
        SP:SetView("crates")
        check(not CC.menu:IsShown(), "the menu stayed open on the other view")
        SP:SetView("shuffle")
    end
    click(SP.columnsBtn)
    PB.UI:SelectTab(1)
    check(not CC.menu:IsShown(), "the menu stayed open on another tab")
    for i, tab in ipairs(PB.UI.frame.tabs) do if tab.name == "shuffle" then PB.UI:SelectTab(i) end end
    click(SP.columnsBtn)
    PB.UI:Hide()
    check(not CC.menu:IsShown(), "the menu stayed open with the window closed")
    PB.UI:Show()
    S.hiddenColumns = nil
    SP:Repaint()
end
