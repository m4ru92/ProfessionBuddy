-- 2.2.11: Scan and Scan list in the profession window (AuctionPrices.lua,
-- UI/TradeSkillFrame.lua). Run by the WoW: Forever harness and by the TBC
-- Classic Anniversary window harness in both looks, with a profession
-- open: SCAN_BUTTON_TESTS(openProfession).
function SCAN_BUTTON_TESTS(openProfession)
    local PB = ProfBuddy
    local P, AP, TSF, S = PB.Prices, PB.AuctionPrices, PB.TradeSkillFrame, PB.db.settings
    local st = TSF.state
    local modern = AP:Modern()
    P:ClearRecorded()

    -- everything a test replaces, put back at the end
    local kept, keepG = {}, {}
    local function swap(t, k, v) kept[#kept + 1] = { t, k, rawget(t, k) }; rawset(t, k, v) end
    local function global(k, v)
        if keepG[k] == nil then keepG[k] = { rawget(_G, k) } end
        rawset(_G, k, v)
    end

    -- items: name, bindType; none = the game hasn't loaded it
    local INFO, asked = {}, {}
    local function info(id)
        id = tonumber(id)
        local e = INFO[id]
        if not e then asked[id] = (asked[id] or 0) + 1; return nil end
        return e[1], "link", 1, 5, 1, "Trade Goods", "Leather", 20, "", "icon", 5, 7, 0, e[2] or 0
    end
    if rawget(_G, "GetItemInfo") then global("GetItemInfo", info) end
    swap(C_Item, "GetItemInfo", info)
    swap(C_Item, "RequestLoadItemDataByID", function() end)
    local A, VEND, BOP, PART, SUB, LOOP, PARTV, SUB2, OUT1, OUT2 = 990001, 990002, 990003, 990004, 990005, 990006, 990007, 990008, 990009, 990010
    INFO[A], INFO[VEND], INFO[BOP], INFO[PART], INFO[SUB] = { "Aleather" }, { "Vthread" }, { "Bprimal", 1 }, { "Part" }, { "Subpart" }
    INFO[LOOP], INFO[PARTV], INFO[SUB2], INFO[OUT1], INFO[OUT2] = { "Loop" }, { "Vpart" }, { "Subtwo" }, { "Product" }, { "Bproduct", 1 }
    local keepVendor = PB.VendorPrices
    PB.VendorPrices = setmetatable({ [VEND] = 10, [PARTV] = 50, [OUT1] = 5 }, { __index = keepVendor })
    local function rg(...) local t = {}; for _, id in ipairs({ ... }) do t[#t + 1] = { itemID = id, name = "data " .. id, count = 1 } end return t end
    local MADE = { [PART] = rg(SUB, LOOP, VEND), [LOOP] = rg(PART), [PARTV] = rg(SUB2) }
    local realProducer = P.Producer
    swap(P, "Producer", function(self, id)
        if MADE[id] then return { recipeName = "made " .. id }, { reagents = MADE[id] } end
        if id > 990000 then return nil end
        return realProducer(self, id)
    end)
    local function names(list) local t = {}; for _, e in ipairs(list) do t[#t + 1] = e.name or ("?" .. e.id) end return table.concat(t, ",") end

    -- 1. the list
    local r1 = { name = "Scan test one", itemID = OUT1, reagents = rg(A, VEND, BOP, PART, PARTV) }
    local ench = { name = "Scan test enchant", reagents = rg(A, SUB2) }
    local bopOut = { name = "Scan test two", itemID = OUT2, reagents = rg(A) }
    local list, unloaded = AP:RecipeItems({ r1 }, "Leatherworking")
    EXPECT(names(list) == "Product,Aleather,Part,Subpart,Loop,Subtwo" and unloaded == 0,
           "one recipe (product, no vendor or BoP materials, parts' materials, a loop): " .. names(list))
    EXPECT(names((AP:RecipeItems({ ench }, "Enchanting"))) == "Aleather,Subtwo", "an enchant: " .. names((AP:RecipeItems({ ench }, "Enchanting"))))
    EXPECT(names((AP:RecipeItems({ r1, ench, bopOut, r1 }, "Leatherworking"))) == "Product,Aleather,Part,Subpart,Loop,Subtwo",
           "several recipes: an item twice, or a BoP product")
    EXPECT(#AP:RecipeItems({}, "Leatherworking") == 0, "no recipes")
    -- crafting levels: no deeper than the cost line goes
    local base = 991000
    for i = 1, 12 do INFO[base + i] = { "Level" .. i }; MADE[base + i] = rg(base + i + 1) end
    INFO[base + 13] = { "Level13" }
    list = AP:RecipeItems({ { name = "deep", reagents = rg(base + 1) } }, "Leatherworking")
    EXPECT(#list == P.MAX_DEPTH + 1, "levels: " .. names(list))
    -- a recipe the window has no materials for uses PB's data; not known is the same
    local rd = PB.RecipeDB.data.Leatherworking["Kodo Hide Bag"]
    EXPECT(rd and rd.reagents, "test recipe gone")
    list = AP:RecipeItems({ { name = "Kodo Hide Bag" } }, "Leatherworking")
    EXPECT(#list > 1 and list[1].id == rd.itemID, "a recipe without its own materials: " .. names(list))

    -- 2. an auction house to search
    local sent, answer, READY = {}, true, true
    local byName = function(n) for id, e in pairs(INFO) do if e[1] == n then return id end end end
    INFO[2934], INFO[2318] = { "Ruined Leather Scraps" }, { "Light Leather" }
    local LIST = {}
    global("GetSubZoneText", function() return "" end)
    global("GetRealZoneText", function() return "Orgrimmar" end)
    global("UnitFactionGroup", function() return "Horde" end)
    if modern then
        global("C_AuctionHouse", {
            GetBrowseResults = function() return {} end,
            GetNumCommoditySearchResults = function() return 1 end,
            GetCommoditySearchResultInfo = function(id) return { itemID = id, quantity = 1, unitPrice = 7 } end,
            GetNumItemSearchResults = function() return 0 end,
            IsThrottledMessageSystemReady = function() return READY end,
            MakeItemKey = function(id) return { itemID = id } end,
            SendSearchQuery = function(key)
                sent[#sent + 1] = INFO[key.itemID] and INFO[key.itemID][1] or ("?" .. key.itemID)
                if answer then FIRE("COMMODITY_SEARCH_RESULTS_UPDATED", key.itemID) end
            end,
        })
    else
        global("GetNumAuctionItems", function() return #LIST, #LIST end)
        global("GetAuctionItemInfo", function(_, i) local e = LIST[i]; return "x", "icon", 1, 1, true, 1, nil, 0, 0, 7, 0, nil, nil, nil, nil, 0, e, true end)
        global("CanSendAuctionQuery", function() return READY, false end)
        global("SortAuctionSetSort", function() end)
        global("QueryAuctionItems", function(name)
            sent[#sent + 1] = tostring(name)
            LIST = { byName(name) }
            if answer then FIRE("AUCTION_ITEM_LIST_UPDATE") end
        end)
    end
    local asks, hidden = {}, 0
    global("StaticPopup_Show", function(name, text) asks[#asks + 1] = { name, text } end)
    global("StaticPopup_Hide", function(name) if name == "PROFBUDDY_SCAN_LIST" then hidden = hidden + 1 end end)
    local dialogs = rawget(_G, "StaticPopupDialogs")
    global("StaticPopupDialogs", {})
    for k, v in pairs(type(dialogs) == "table" and dialogs or {}) do StaticPopupDialogs[k] = v end
    StaticPopupDialogs.PROFBUDDY_SCAN_LIST = nil
    global("Auctionator", nil)
    global("TSM_API", nil)
    local keepS = { S.showPrices, S.priceAuctionator, S.priceTSM }
    S.showPrices, S.priceAuctionator, S.priceTSM = true, true, true
    local one, all = TSF.scanBtn, TSF.scanListBtn
    local function allText() if PB.Theme:IsClassic() then return all:GetText() end return all.label:GetText() end
    local function shown() return (one:IsShown() and "1" or "0") .. (all:IsShown() and "1" or "0") end
    local function click(b) b:GetScript("OnClick")(b) end
    local function clean() PENDING = {}; AP._scan, AP._prep, AP._ask, AP._full = nil, nil, nil, nil; sent, asks = {}, {}; AP:UpdateButtons() end

    openProfession()
    AP:OnClose()
    clean()
    EXPECT(one and all and shown() == "00", "a Scan button shown with the auction house closed")
    AP:ScanRecipe(r1, "Leatherworking")
    FLUSH()
    EXPECT(#sent == 0, "searched with the auction house closed")

    -- 3. who runs it, and when the buttons show
    FIRE("AUCTION_HOUSE_SHOW")
    FLUSH()
    EXPECT(shown() == "11" and AP:ScanRoute() == "pb", "no buttons at the auction house: " .. shown())
    S.showPrices = false; P:Changed()
    EXPECT(shown() == "00", "buttons for PB's own scan with Show prices off")
    S.showPrices = true; P:Changed()
    EXPECT(shown() == "11", "buttons not back with Show prices")
    TSM_API = { GetCustomPriceValue = function() return nil end, ToItemString = function() return nil end }
    P:Changed()
    EXPECT(P:UsesTSM() and shown() == "00" and AP:ScanRoute() == nil, "buttons with only TSM on")
    -- Auctionator: its calls, and errors, as its API gives them
    local searches, aucErr, reports = {}, nil, nil
    Auctionator = { API = { v1 = {
        GetAuctionPriceByItemID = function() return nil end,
        RegisterForDBUpdate = function(caller, fn) EXPECT(type(caller) == "string", "caller"); reports = fn end,
        MultiSearchExact = function(caller, terms)
            EXPECT(AP._open, "Auctionator called with the auction house closed")
            for _, t in ipairs(terms) do EXPECT(type(t) == "string" and not t:find("[;^]") and not t:find('^".*"$'), "a name Auctionator refuses: " .. tostring(t)) end
            if aucErr then error(aucErr) end
            searches[#searches + 1] = table.concat(terms, ",")
        end } } }
    P:Changed()
    EXPECT(shown() == "11" and AP:ScanRoute() == "auctionator", "Auctionator and TSM: not Auctionator")
    S.showPrices = false; P:Changed()
    EXPECT(shown() == "11", "Auctionator's buttons need Show prices")
    S.showPrices = true
    S.priceAuctionator = false; P:Changed()
    EXPECT(AP:ScanRoute() == nil, "Auctionator unticked with TSM on")
    TSM_API = nil; P:Changed()
    EXPECT(AP:ScanRoute() == "pb", "Auctionator unticked, no TSM")
    S.priceAuctionator = true
    local realAPI = Auctionator.API.v1.MultiSearchExact
    Auctionator.API.v1.MultiSearchExact = nil; P:Changed()
    EXPECT(shown() == "00", "buttons with an Auctionator too old to search")
    Auctionator.API.v1.MultiSearchExact = realAPI
    -- a neutral auction house: Auctionator only
    AP._record = false; AP:UpdateButtons()
    EXPECT(shown() == "11", "no Auctionator search at a neutral auction house")
    Auctionator = nil; P:Changed()
    EXPECT(shown() == "00", "PB's own scan offered at a neutral auction house")
    AP._record = true; P:Changed()
    EXPECT(shown() == "11", "buttons not back")

    -- 4. Scan with PB's own search: in order, one per item; the button stops it
    clean()
    AP:ScanRecipe(r1, "Leatherworking")
    EXPECT(#sent == 1 and one:GetText() == "Stop 1/6" and not all:IsEnabled(), "Scan started: " .. #sent .. " " .. tostring(one:GetText()))
    AP:ScanRecipe(r1, "Leatherworking")
    EXPECT(AP._scan == nil and one:GetText() == "Scan" and all:IsEnabled(), "a second click did not stop it")
    FLUSH()
    EXPECT(#sent == 1, "a stopped scan kept searching")
    clean()
    READY = false
    AP:ScanRecipe(r1, "Leatherworking")
    FLUSH()
    EXPECT(#sent == 0 and AP._scan, "searched before the game allowed it")
    READY = true
    FLUSH()
    EXPECT(table.concat(sent, ",") == "Product,Aleather,Part,Subpart,Loop,Subtwo" and AP._scan == nil, "PB's searches: " .. table.concat(sent, ","))
    EXPECT(one:GetText() == "Scan" and one:IsEnabled() and all:IsEnabled(), "buttons after a scan")
    -- the auction house closed mid-scan
    clean()
    AP:ScanRecipe(r1, "Leatherworking")
    FIRE("AUCTION_HOUSE_CLOSED")
    FLUSH()
    EXPECT(#sent == 1 and AP._scan == nil and shown() == "00", "a scan went on after the auction house closed")
    FIRE("AUCTION_HOUSE_SHOW")
    FLUSH()
    -- prices found before a stop are shown at once
    clean()
    local changed, realChanged = 0, P.Changed
    swap(P, "Changed", function(...) changed = changed + 1; return realChanged(...) end)
    local leather = { name = "Scan test leather", reagents = rg(2934, 2318) }
    AP:ScanRecipe(leather, "Leatherworking")
    AP:ScanRecipe(leather, "Leatherworking")
    EXPECT(changed == 1 and P:AuctionPrice(2934) == 7, "a stop did not show the price found: " .. changed .. " " .. tostring(P:AuctionPrice(2934)))

    -- 5. names the game hasn't loaded: asked for, then a limit
    clean()
    INFO[SUB] = nil
    AP:ScanRecipe(r1, "Leatherworking")
    EXPECT(#sent == 0 and AP._prep, "did not wait for a name")
    AP:ScanRecipe(r1, "Leatherworking")
    EXPECT(#PENDING == 1, "a second click started a second wait")
    INFO[SUB] = { "Subpart" }
    FLUSH()
    EXPECT(#sent == 6 and sent[4] == "Subpart", "after the name loaded: " .. table.concat(sent, ","))
    clean()
    INFO[SUB] = nil
    asked = {}
    AP:ScanRecipe(r1, "Leatherworking")
    FLUSH()
    EXPECT(#sent == 6 and asked[SUB] <= (AP.LOAD_TRIES + 1) * 3 and (modern and sent[4] == "?" .. SUB or sent[4] == "data " .. SUB),
           "a name that never loads: " .. table.concat(sent, ",") .. " asked " .. tostring(asked[SUB]))
    INFO[SUB] = { "Subpart" }
    -- nothing to search for
    clean()
    PRINTS = {}
    AP:ScanRecipe({ name = "none", itemID = OUT2, reagents = rg(VEND, BOP) }, "Leatherworking")
    EXPECT(#sent == 0 and not AP._prep and PRINTED("Nothing to search for"), "nothing to search for said nothing")

    -- 6. Scan list: asks first, with the count; Cancel, Scan and Stop
    clean()
    AP:ScanRecipes({ r1, ench }, "Leatherworking")
    FLUSH()
    EXPECT(#sent == 0 and #asks == 1 and asks[1][1] == "PROFBUDDY_SCAN_LIST" and asks[1][2]:find("for 6 items?", 1, true)
           and asks[1][2]:find("about 6 seconds", 1, true), "the question: " .. tostring(asks[1] and asks[1][2]))
    EXPECT(AP:ListQuestion(1, "pb"):find("1 item?", 1, true) and AP:ListQuestion(1, "pb"):find("about 1 second.", 1, true)
           and AP:ListQuestion(400, "pb"):find("about 6 minutes", 1, true), "question wording: " .. AP:ListQuestion(400, "pb"))
    EXPECT(AP:ListQuestion(359, "auctionator"):find(modern and "about 5 minutes." or "about 3 minutes.", 1, true),
           "Auctionator's time: " .. AP:ListQuestion(359, "auctionator"))
    local D = StaticPopupDialogs.PROFBUDDY_SCAN_LIST
    D.OnCancel()
    D.OnAccept()
    EXPECT(#sent == 0 and not AP._scan, "searched after Cancel")
    AP:ScanRecipes({ r1, ench }, "Leatherworking")
    D.OnAccept()
    EXPECT(#sent == 1 and allText() == "Stop 1/6" and one:GetText() == "Scan" and not one:IsEnabled(), "Scan list started: " .. tostring(allText()))
    click(all)
    EXPECT(AP._scan == nil and allText() == "Scan list" and one:IsEnabled(), "Scan list's button did not stop it")
    clean()
    AP:ScanRecipes({ r1 }, "Leatherworking")
    hidden = 0
    FIRE("AUCTION_HOUSE_CLOSED")
    D.OnAccept()
    EXPECT(hidden == 1 and #sent == 0, "the question outlived the auction house")
    FIRE("AUCTION_HOUSE_SHOW")
    FLUSH()

    -- 7. the list the window shows: headers, a filter, a closed group
    local keepSt = { st.recipes, st.searchText, st.showTab, st.filterDiff, st.filterSource, st.collapsed, st.selected }
    st.searchText, st.showTab, st.filterDiff, st.filterSource, st.collapsed = "", "all", "All", "All", {}
    TSF:RefreshRecipeList()
    local passed
    swap(AP, "ScanRecipes", function(_, rs) passed = rs end)
    local function scanned() passed = nil; click(all); for _, r in ipairs(passed) do EXPECT(not r.isHeader and r.name, "a header was passed") end return #passed end
    local full, header = scanned(), nil
    for _, r in ipairs(st.recipes) do if r.isHeader and r.headerType == "category" and (r.count or 0) > 0 then header = r; break end end
    EXPECT(full > 5 and header, "no list to test with: " .. full)
    st.collapsed[header.headerKey] = true
    TSF:RefreshRecipeList()
    local closed = scanned()
    EXPECT(closed == full - header.count, "a closed group: " .. closed .. " of " .. full .. ", group " .. tostring(header.count))
    st.collapsed = {}
    TSF:RefreshRecipeList()
    local first
    for _, r in ipairs(st.recipes) do if not r.isHeader then first = r; break end end
    st.searchText = first.name:lower()
    TSF:RefreshRecipeList()
    local found = scanned()
    EXPECT(found >= 1 and found < full, "a search: " .. found .. " of " .. full)
    -- the header button hands over the selected recipe
    local got
    swap(AP, "ScanRecipe", function(_, r) got = r end)
    st.selected = first.name
    TSF:RefreshDetailPanel()
    click(one)
    EXPECT(got and got.name == first.name, "Scan did not pass the selected recipe")
    st.recipes, st.searchText, st.showTab, st.filterDiff, st.filterSource, st.collapsed, st.selected = unpack(keepSt, 1, 7)
    rawset(AP, "ScanRecipe", nil); rawset(AP, "ScanRecipes", nil)
    for i = #kept, 1, -1 do
        local k = kept[i]
        if k[1] == AP then rawset(k[1], k[2], k[3]); table.remove(kept, i) end
    end
    TSF:RefreshRecipeList()

    -- 8. Auctionator's search: names it takes, its errors, few redraws
    clean()
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return nil end,
        RegisterForDBUpdate = function(_, fn) reports = fn end, MultiSearchExact = realAPI } } }
    AP._aucHooked = nil
    P:Changed()
    INFO[PART], INFO[SUB], INFO[LOOP] = { "Bad;name" }, { '"Quoted"' }, { "Hat^" }
    AP:ScanRecipe(r1, "Leatherworking")
    EXPECT(#sent == 0 and searches[#searches] == "Product,Aleather,Subtwo", "Auctionator's names: " .. tostring(searches[#searches]))
    EXPECT(one:GetText() == "Scan" and one:IsEnabled() and AP._scan == nil, "a Stop on Auctionator's own search")
    INFO[PART], INFO[SUB], INFO[LOOP] = { "Part" }, { "Subpart" }, { "Loop" }
    local many = {}
    for i = 1, 400 do INFO[992000 + i] = { "Many" .. i }; many[i] = { name = "many" .. i, itemID = 992000 + i, reagents = {} } end
    local n = #searches
    AP:ScanRecipes(many, "Leatherworking")
    EXPECT(#searches == n and asks[#asks][2]:find("for 400 items with Auctionator", 1, true), "Auctionator's question: " .. tostring(asks[#asks][2]))
    StaticPopupDialogs.PROFBUDDY_SCAN_LIST.OnAccept()
    local _, commas = searches[#searches]:gsub(",", "")
    EXPECT(#searches == n + 1 and commas == 399, "400 names were not one search")
    -- a price report per item: no redraw per report, and never over the cap,
    -- even when every pause runs out between two reports
    EXPECT(type(reports) == "function", "not told about Auctionator's new prices")
    local waits, realAfter = {}, C_Timer.After
    C_Timer.After = function(d, fn) waits[#waits + 1] = { d, fn } end
    changed = 0
    for _ = 1, 400 do reports() end
    EXPECT(changed == 0, "redrew while prices were coming in")
    for _, w in ipairs(waits) do w[2]() end
    EXPECT(changed == 1, "400 reports made " .. changed .. " redraws")
    for _ = 1, 100 do
        waits = {}
        reports()
        if waits[1] then waits[1][2]() end
    end
    EXPECT(changed == AP.AUC_REDRAWS, "redraws in one search: " .. changed .. ", cap " .. AP.AUC_REDRAWS)
    C_Timer.After = realAfter
    changed = 0
    FIRE("AUCTION_HOUSE_CLOSED")
    EXPECT(changed == 1, "prices left over at the close: " .. changed .. " redraws")
    reports()
    FLUSH()
    EXPECT(changed == 1, "a report after the close redrew")
    AP:SearchAuctionator({}) -- nothing: no call
    FIRE("AUCTION_HOUSE_SHOW")
    FLUSH()
    aucErr = "Not at the auction house"
    PRINTS = {}
    local fine, why = pcall(function() AP:ScanRecipe(r1, "Leatherworking") end)
    EXPECT(fine and PRINTED("Auctionator couldn't start the search") and shown() == "11", "Auctionator's error broke PB: " .. tostring(why))
    aucErr = nil

    -- 9. room for the buttons: the name ends at Scan while it shows
    local anchor
    swap(TSF.detName, "SetPoint", function(_, p, rel) if p == "RIGHT" then anchor = rel end end)
    AP:UpdateButtons()
    EXPECT(anchor == one, "the recipe name runs under Scan")
    FIRE("AUCTION_HOUSE_CLOSED")
    EXPECT(anchor == TSF.favBtn and shown() == "00", "the name's room not given back")

    -- 10. Scan my materials: the same list and button as before
    Auctionator = nil
    clean()
    FIRE("AUCTION_HOUSE_SHOW")
    FLUSH()
    clean()
    local want = {}
    for _, e in ipairs(AP:MaterialList()) do if modern or e.name then want[#want + 1] = e.id end end
    EXPECT(#want > 0, "no materials to scan")
    AP:StartTargeted()
    local same = AP._scan and #AP._scan.list == #want and AP._scan.from == nil
    for i, e in ipairs(same and AP._scan.list or {}) do same = same and e.id == want[i] end
    EXPECT(same and one:GetText() == "Scan" and allText() == "Scan list" and not one:IsEnabled() and not all:IsEnabled(),
           "Scan my materials changed, or a window button took it over")
    AP:StopScan()
    EXPECT(one:IsEnabled() and all:IsEnabled(), "buttons still off after Scan my materials stopped")
    FIRE("AUCTION_HOUSE_CLOSED")

    clean()
    AP._aucSearch, AP._aucHooked = nil, nil
    for i = #kept, 1, -1 do rawset(kept[i][1], kept[i][2], kept[i][3]) end
    PB.VendorPrices = keepVendor
    S.showPrices, S.priceAuctionator, S.priceTSM = keepS[1], keepS[2], keepS[3]
    for k, v in pairs(keepG) do rawset(_G, k, v[1]) end
    P:ClearRecorded()
end
