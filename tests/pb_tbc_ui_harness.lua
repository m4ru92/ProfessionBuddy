----------------------------------------------------------------------
-- TBC Classic Anniversary window harness.
--
-- Loads the _TBC toc in tbc_env.lua and builds every window PB has, the
-- way a player opens them: the main window and its four tabs, a trade
-- skill (Leatherworking) and a craft (Enchanting) profession window with a
-- recipe selected, Settings, the Material Calculator, and the profession
-- window's own tabs. The look is TBC_LOOK ("modern" unless a wrapper sets
-- "classic"); the windows are built once per session, as in game.
-- A Lua error anywhere stops the run with its message.
----------------------------------------------------------------------

dofile("tests/tbc_env.lua")
local LOOK = rawget(_G, "TBC_LOOK") or "modern"
local TAG = LOOK == "classic" and "C" or "U"

local files, errs = LOAD_TOC("ProfessionBuddy_TBC.toc")
EXPECT(#errs == 0, "load errors: " .. table.concat(errs, " | "))
local hasClassic = false
for _, f in ipairs(files) do
    EXPECT(not f:match("^Data/Forever/") and f ~= "Source/Forever.lua" and f ~= "Knowledge.lua",
           "the TBC toc loads " .. f)
    if f == "Source/Classic.lua" then hasClassic = true end
end
EXPECT(hasClassic, "the TBC toc does not load Source/Classic.lua")

ProfBuddyDB = { settings = { windowStyle = LOOK } }
FIRE("ADDON_LOADED", "ProfessionBuddy")
-- 2.1.1: the login line waits for PLAYER_LOGIN (ElvUI drops earlier lines)
EXPECT(not PRINTED("loaded. Type /pb or /profbuddy."), "the loaded line printed at ADDON_LOADED")
-- U31 (at the end) checks the look picker this login shows
local loginPopups = {}
local keepLoginDialogs, keepLoginShow = rawget(_G, "StaticPopupDialogs"), StaticPopup_Show
StaticPopupDialogs = {}
StaticPopup_Show = function(which) loginPopups[#loginPopups + 1] = which end
FIRE("PLAYER_LOGIN")
FIRE("PLAYER_ENTERING_WORLD", true, false)
FLUSH()
local loginPicker = StaticPopupDialogs.PROFBUDDY_PICK_LOOK
StaticPopupDialogs, StaticPopup_Show = keepLoginDialogs, keepLoginShow
for _, l in ipairs(PRINTS) do EXPECT(not l:find("failed to load", 1, true), "module init error: " .. l) end
EXPECT(PRINTED("loaded. Type /pb or /profbuddy."), "no loaded line")
local PB = ProfBuddy
EXPECT(PB.Source.flavor == "classic", "flavor is " .. tostring(PB.Source.flavor))
EXPECT(PB.Theme:Name() == LOOK, "look is " .. tostring(PB.Theme:Name()))
EXPECT(PB.db.settings.openBesideBlizzard == false, "a player with Replace on got Open beside Blizzard's window")
-- 2.2.6: settings saved without the Profit box get Recipe list shows: Nothing
EXPECT(PB.db.settings.priceListShows == "none" and PB.db.settings.enchantLevelingMode == false,
       "old settings: priceListShows " .. tostring(PB.db.settings.priceListShows))
local DS = PB.DataStore
EXPECT(DS:GetProfession(nil, "Leatherworking") and DS:GetProfession(nil, "Enchanting"),
       "professions not recorded from the skill lines")
print("  PASS " .. TAG .. "1 TBC toc loads Classic source and no Forever data; every module starts; look " .. LOOK)

-- U2: the main window and its six tabs (Shuffle since 2.2.0, Cooldowns
-- since 2.2.6)
local ok, err = pcall(SlashCmdList.PROFBUDDY, "")
EXPECT(ok, "/pb: " .. tostring(err))
local UI = PB.UI
EXPECT(UI.frame and UI.frame:IsShown() and #UI.frame.tabs == 6 and UI.frame.tabs[5].name == "shuffle"
       and UI.frame.tabs[6].name == "cooldowns",
       "main window not shown with 6 tabs, Shuffle then Cooldowns last")
for i = 1, #UI.frame.tabs do
    ok, err = pcall(UI.SelectTab, UI, i)
    EXPECT(ok, "main tab " .. i .. ": " .. tostring(err))
end
local told
ChatFrameUtil.SendTell = function(name) told = name end
ok, err = pcall(function()
    local GP = PB.GuildPanel
    local row = GP:CreateRow(UIParent)
    row._member = { name = "Guildie-Realm", charKey = "Guildie-Realm" }
    row:GetScript("OnMouseUp")(row, "RightButton")
    GP._memberMenu.buttons[1]:GetScript("OnClick")(GP._memberMenu.buttons[1])
end)
EXPECT(ok and told == "Guildie-Realm", "guild right-click whisper: " .. tostring(err or told))
ok, err = pcall(UI.Hide, UI)
EXPECT(ok, "main window hide: " .. tostring(err))
print("  PASS " .. TAG .. "2 /pb opens; Characters, Friends, Guild, Orders, Shuffle and Cooldowns tabs all build and select; guild right-click whispers")

-- U3: a trade skill profession window, a recipe selected
local TSF = PB.TradeSkillFrame
ok, err = pcall(OPEN_TRADE)
EXPECT(ok, "trade skill open: " .. tostring(err))
EXPECT(TSF.frame and TSF.frame:IsShown(), "PB's profession window did not open")
EXPECT(TSF.state.profName == "Leatherworking", "profession is " .. tostring(TSF.state.profName))
EXPECT(TSF.state.allRecipes and TSF.state.allRecipes["Light Leather"], "Light Leather not listed")
ok, err = pcall(function()
    TSF.state.selected = "Light Leather"
    TSF:RefreshDetailPanel()
    TSF:UpdateCraftBar()
    TSF:UpdateListRows()
end)
EXPECT(ok, "selecting a recipe: " .. tostring(err))
EXPECT(TSF.navTabs and #TSF.navTabs == 6, "the profession window's own tabs were not built (6 with Shuffle and Cooldowns)")
-- no profession link on TBC Anniversary (a Wrath feature): no button, and
-- the skill bar keeps its full width
EXPECT(rawget(TSF, "linkButton") == nil, "a profession link button on TBC Anniversary")
local bw = rawget(TSF.skillBar, "_size")[1]
local fullW = LOOK == "classic" and (740 - 24 - 13 * 22 / 15) or (740 - 24)
EXPECT(math.abs(bw - fullW) < 0.01, "skill bar width " .. tostring(bw) .. ", expected " .. fullW)
-- shift-click a recipe row: Share's link, or Share's loading line
local insertedLink
local keepInsert, keepMod, keepRCL = ChatEdit_InsertLink, IsModifiedClick, TSF.RecipeChatLink
IsModifiedClick = function(k) return k == "CHATLINK" end
TSF.RecipeChatLink = function() return nil end
local firstReal
for idx, e in ipairs(TSF.state.recipes or {}) do if not e.isHeader then firstReal = idx; break end end
EXPECT(firstReal and TSF.listRows and TSF.listRows[1], "no recipe row to click")
TSF.state.scrollOffset = firstReal - 1
PRINTS = {}
TSF.listRows[1]:GetScript("OnClick")(TSF.listRows[1])
EXPECT(PRINTED("still loading; try again in a moment."), "no loading line on a TBC shift-click")
TSF.RecipeChatLink = keepRCL
-- 2.3.1: the recipe's link, and the item's; levels in a linked book
do
    EXPECT(TSF:RecipeChatLink({ spellID = 17187, itemID = 12360 }) == GetSpellLink(17187), "the recipe link is not the spell's when the game gives none")
    EXPECT(TSF:RecipeChatLink({ recipeLink = "|cffffd000|Henchant:9|h[x]|h|r", spellID = 8 }):find("enchant:9", 1, true), "the game's recipe link was not used")
    EXPECT(ProfBuddy.Source:LinkedName(false) == nil and ProfBuddy.Source:LinkedName(true) == nil, "a crafter's name on your own window")
end
IsModifiedClick, TSF.state.scrollOffset = keepMod, 0
print("  PASS " .. TAG .. "3 Leatherworking opens in PB's window; Light Leather selects; no link button, full skill bar; shift-click loading line")

-- U4: Settings and the Material Calculator
ok, err = pcall(TSF.OpenSettings, TSF, "main")
EXPECT(ok, "Settings: " .. tostring(err))
EXPECT(TSF.settingsPanel and TSF.settingsPanel:IsShown(), "Settings did not open")
ok, err = pcall(TSF.ToggleSettings, TSF)
EXPECT(ok, "Settings close: " .. tostring(err))
ok, err = pcall(TSF.ToggleCalcPanel, TSF)
EXPECT(ok, "Material Calculator: " .. tostring(err))
ok, err = pcall(TSF.ToggleCalcPanel, TSF)
EXPECT(ok, "Material Calculator close: " .. tostring(err))
EXPECT(PB.UI.scaleGrip and TSF.scaleGrip, "a window has no scale grip on TBC Anniversary")
ok, err = pcall(function() TSF.scaleGrip:GetScript("OnClick")(TSF.scaleGrip, "RightButton") end)
EXPECT(ok and PB.db.settings.professionWindowScale == 1, "scale reset on TBC: " .. tostring(err))
print("  PASS " .. TAG .. "4 Settings and the Material Calculator open and close; both windows have a scale grip")

-- U5: the craft window (Enchanting) after the trade skill closes
ok, err = pcall(CLOSE_TRADE)
EXPECT(ok, "trade skill close: " .. tostring(err))
ok, err = pcall(OPEN_CRAFT)
EXPECT(ok, "craft open: " .. tostring(err))
EXPECT(TSF.frame:IsShown() and TSF.state.profName == "Enchanting", "Enchanting did not open: "
       .. tostring(TSF.state.profName))
ok, err = pcall(function()
    TSF.state.selected = "Enchant Bracer - Minor Health"
    TSF:RefreshDetailPanel()
    TSF:UpdateCraftBar()
end)
EXPECT(ok, "selecting an enchant: " .. tostring(err))
ok, err = pcall(CLOSE_CRAFT)
EXPECT(ok, "craft close: " .. tostring(err))
print("  PASS " .. TAG .. "5 Enchanting opens through the craft window; an enchant selects; it closes cleanly")

-- U6: Replace off and "Open beside Blizzard's window" off: neither window
-- opens PB's, and both still record the recipes
local S = PB.db.settings
-- unticked this session (Reload / Later, Later): Blizzard's window is still
-- suppressed until the reload, so PB's window keeps opening
EXPECT(rawget(TSF, "_suppressed") == true, "Replace on did not suppress Blizzard's windows")
S.replaceTradeSkill, S.openBesideBlizzard = false, false
TSF.frame:Hide()
ok, err = pcall(OPEN_TRADE)
EXPECT(ok and TSF.frame:IsShown(), "unticked without a reload: no window opens: " .. tostring(err))
pcall(CLOSE_TRADE)
-- after the reload (a session that starts with Replace off): nothing is
-- suppressed, and PB stays closed
TSF._suppressed = nil
TSF.frame:Hide()
local char = DS:GetCharacter()
char.professions.Leatherworking.recipes, char.professions.Enchanting.recipes = {}, {}
ok, err = pcall(OPEN_TRADE)
EXPECT(ok, "trade skill open, setting off: " .. tostring(err))
EXPECT(not TSF.frame:IsShown(), "PB opened on the trade skill with both settings off")
EXPECT(next(char.professions.Leatherworking.recipes), "Leatherworking not recorded with PB closed")
pcall(CLOSE_TRADE)
ok, err = pcall(OPEN_CRAFT)
EXPECT(ok, "craft open, setting off: " .. tostring(err))
EXPECT(not TSF.frame:IsShown(), "PB opened on the craft window with both settings off")
EXPECT(next(char.professions.Enchanting.recipes), "Enchanting not recorded with PB closed")
pcall(CLOSE_CRAFT)
S.openBesideBlizzard = true
pcall(OPEN_TRADE)
EXPECT(TSF.frame:IsShown(), "PB did not open beside Blizzard's window with the setting on")
pcall(CLOSE_TRADE)
S.replaceTradeSkill, S.openBesideBlizzard = true, false
TSF._suppressed = true
print("  PASS " .. TAG .. "6 Replace off: PB opens until the reload, then stays closed and still records both windows; opens beside them when asked")

-- U7: "Disenchants into" on TBC Anniversary: the skill line, grey when one
-- of your characters has it (Enchanting 50 here), red when none does
local D = PB.Disenchant
for _, id in ipairs({ 15938, 6223 }) do   -- green off-hand and shield: armor results
    local og = TSF:DisenchantGroup(id)
    local top = og and og.loot[1]
    for _, r in ipairs(og and og.loot or {}) do if r[2] > top[2] then top = r end end
    local dust = { [10940] = true, [11083] = true, [11137] = true, [11176] = true, [16204] = true }
    EXPECT(top and dust[top[1]] and top[2] >= 70, "item " .. id .. " does not disenchant mostly into dust")
end
-- items cmangos lists in the wrong group (disenchant_db.py TBC_FIXES): each
-- gives its own level's essence or shard, and five give nothing
for id, mat in pairs({ [7948] = 11134, [7951] = 11134, [7949] = 11135, [7952] = 11135, [7950] = 11174,
                       [9888] = 11135, [11743] = 14343, [21278] = 14343 }) do
    local fg, has = TSF:DisenchantGroup(id), false
    for _, r in ipairs(fg and fg.loot or {}) do has = has or r[1] == mat end
    EXPECT(has, "item " .. id .. " does not give item " .. mat)
end
for _, id in ipairs({ 20487, 20488, 23459, 23461, 23462 }) do
    EXPECT(TSF:DisenchantGroup(id) == nil, "item " .. id .. " can't be disenchanted but shows a result")
end
EXPECT(D and D.source:find("^cmangos TBCDB ") and TSF:DisenchantGroup(821) and TSF:DisenchantGroup(21852),
       "TBC disenchant data not loaded")
local tipLines = {}
rawset(GameTooltip, "AddLine", function(_, t, r, g, b) tipLines[#tipLines + 1] = { t, r, g, b } end)
rawset(GameTooltip, "AddDoubleLine", function(_, l, rt, lr, lg, lb, rr, rg, rb) tipLines[#tipLines + 1] = { l, rt, rr, rg, rb } end)
rawset(GameTooltip, "Show", function() end)
local function hover(itemID)
    tipLines = {}
    rawset(GameTooltip, "GetItem", function() return "x", "|cffffffff|Hitem:" .. itemID .. "::::::::|h[x]|h|r" end)
    GameTooltip._h.OnTooltipSetItem(GameTooltip)
    for _, l in ipairs(tipLines) do if l[1] == "Disenchants into (ProfessionBuddy):" then return l end end
end
local h = hover(821)
EXPECT(h and h[2] == "Requires Enchanting 1" and h[3] == 0.7, "item 821 skill line: " .. tostring(h and h[2]))
-- a friend's Enchanting does not count: only your own characters
PB.db.characters["Friend-Realm"] = { isRemote = true, professions = { Enchanting = { skillLevel = 375 } } }
h = hover(21852)
EXPECT(h and h[2] == "Requires Enchanting 275" and h[3] == 1 and h[4] == 0.25, "item 21852 not red: " .. tostring(h and h[2]))
PB.db.characters["Friend-Realm"] = nil
print("  PASS " .. TAG .. "7 Disenchants into on TBC Anniversary: Requires Enchanting, grey with an Enchanter who has it, red without")

-- U8: nothing PB calls is missing on this client
local missing = {}
for _, name in ipairs({ "GetItemInfo", "GetSpellInfo", "GetTradeSkillInfo", "GetCraftInfo",
                        "GetSkillLineInfo", "C_TradeSkillUI" }) do
    if FALLBACK[name] then missing[#missing + 1] = name end
end
EXPECT(#missing == 0, "fell back to a stub for " .. table.concat(missing, ", "))
print("  PASS " .. TAG .. "8 no classic API call fell back to a stub")

-- U9: skill-up ranges at the trainer on TBC Anniversary. The selected
-- recipe's Requires line gets the numbers only when they fit on that line
-- (the Cost label sits right under it); the skill icon's tooltip always gets
-- the labeled line; a known recipe, a class trainer and the setting off add
-- nothing
do
    local S = PB.db.settings
    local services = {
        { "Embossed Leather Gloves", "unavailable", "Leatherworking", 55 },
        { "Handstitched Leather Boots", "used", "Leatherworking", 1 },
    }
    local tradeskill = true
    -- TBC order: name, subText, category
    GetTrainerServiceInfo = function(i) local v = services[i]; if v then return v[1], "", v[2], false end end
    GetTrainerServiceSkillReq = function(i) local v = services[i]; if v then return v[3], v[4], true end end
    IsTradeskillTrainer = function() return tradeskill end
    local req = CreateFrame("FontString", "ClassTrainerSkillRequirements", UIParent)
    local charW = 4
    rawset(req, "GetWidth", function() return 244 end)
    rawset(req, "GetUnboundedStringWidth", function(self)
        return #(self:GetText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) * charW
    end)
    ClassTrainer_SetSelection = function(i)
        local v = services[i]
        req:SetText("Requires: " .. v[3] .. " (" .. v[4] .. ")")
    end
    FIRE("ADDON_LOADED", "Blizzard_TrainerUI")
    FIRE("TRAINER_SHOW")
    -- U7 replaced the tooltip's AddLine; read lines into _lines again
    rawset(GameTooltip, "AddLine", function(self, t) local l = rawget(self, "_lines"); if l then l[#l + 1] = t end end)
    ClassTrainer_SetSelection(1)
    EXPECT(req:GetText() == "Requires: Leatherworking (55 |cffffff0085|r |cff00ff00100|r |cff808080115|r)",
           "Requires line: " .. tostring(req:GetText()))
    -- the TEST-f line ("(55)   55  85  100  115", 46 characters) did not fit
    -- the 244 pane in the default font; this one (38) does at 6 per character
    charW = 6
    ClassTrainer_SetSelection(1)
    EXPECT(req:GetText():find("(55 |cffffff0085|r", 1, true), "the shorter line does not fit at 6 per character")
    charW = 4
    rawset(GameTooltip, "_lines", {})
    GameTooltip:SetTrainerService(1)
    local tl = rawget(GameTooltip, "_lines")
    EXPECT(#tl == 1 and tl[1]:find("^Skill%-ups %(ProfessionBuddy%): |cffffffff>|r|cffff8000Orange: 55|r"),
           "tooltip: " .. tostring(tl[1]))
    -- too long for one line: the line stays Blizzard's, the tooltip still has it
    charW = 7
    ClassTrainer_SetSelection(1)
    EXPECT(req:GetText() == "Requires: Leatherworking (55)", "a line too long for the pane: " .. tostring(req:GetText()))
    charW = 4
    -- a recipe you know
    ClassTrainer_SetSelection(2)
    EXPECT(req:GetText() == "Requires: Leatherworking (1)", "a known recipe got numbers")
    -- the setting off, and a class trainer
    S.trainerShowRanges = false
    ClassTrainer_SetSelection(1)
    EXPECT(req:GetText() == "Requires: Leatherworking (55)", "numbers with the setting off")
    S.trainerShowRanges = true
    tradeskill = false
    rawset(GameTooltip, "_lines", {})
    GameTooltip:SetTrainerService(1)
    ClassTrainer_SetSelection(1)
    EXPECT(#rawget(GameTooltip, "_lines") == 0 and req:GetText() == "Requires: Leatherworking (55)",
           "a class trainer got skill-up ranges")
    rawset(GameTooltip, "_lines", nil)
end
print("  PASS " .. TAG .. "9 trainer ranges on TBC Anniversary: numbers on the Requires line when they fit, none when too long, tooltip line, nothing for a known recipe, the setting off or a class trainer")

-- U10: prices on TBC Anniversary (Prices.lua, 2.1.0): the TBC vendor
-- table, the classic vendor API, Auctionator, the detail line, the
-- calculator and Settings
do
    local P = PB.Prices
    EXPECT(P and PB.VendorPrices and PB.VendorPrices[2320] == 10 and PB.VendorPrices[14341] == 5000,
           "TBC vendor prices (Coarse Thread 10c, Rune Thread 50s)")
    local tocSrc = assert(io.open(PB_BASE .. "/ProfessionBuddy_TBC.toc")):read("*a")
    EXPECT(tocSrc:find("## OptionalDeps: Auctionator, TradeSkillMaster", 1, true)
           and tocSrc:find("\nData/VendorPrices.lua", 1, true) and tocSrc:find("\nPrices.lua", 1, true),
           "TBC toc: prices files or OptionalDeps")
    local function plain(t)
        return ((t or ""):gsub("|T[^|]*|t", function(icon)
            return icon:find("GoldIcon") and "g" or icon:find("SilverIcon") and "s" or "c"
        end):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    end
    -- the classic vendor window: GetMerchantItemInfo, no C_MerchantFrame.GetItemInfo
    local ITEMS = {
        { 2320, 40, 4, -1, false },   -- Coarse Thread, a stack of 4 for 40c
        { 2321, 100, 1, 3, false },   -- Fine Thread, limited stock
        { 2604, 50, 1, -1, true },    -- Red Dye for tokens
    }
    local keep = { C_MerchantFrame = rawget(_G, "C_MerchantFrame") }
    C_MerchantFrame = { GetBuybackItemID = function() end }
    GetMerchantNumItems = function() return #ITEMS end
    GetMerchantItemID = function(i) return ITEMS[i] and ITEMS[i][1] end
    GetMerchantItemInfo = function(i)
        local it = ITEMS[i]
        return "x", "icon", it[2], it[3], it[4], true, true, it[5]
    end
    FIRE("MERCHANT_SHOW")
    local V = PB.db.prices and PB.db.prices.vendor or {}
    EXPECT(V[2320] and V[2320].p == 10 and V[2321] == nil and V[2604] == nil,
           "TBC vendor scan: " .. tostring(V[2320] and V[2320].p))
    GetMerchantNumItems = function() return 0 end
    C_MerchantFrame = keep.C_MerchantFrame

    Auctionator = { API = { v1 = {
        GetAuctionPriceByItemID = function(_, id) return ({ [2934] = 10, [2318] = 50 })[id] end,
        GetAuctionAgeByItemID = function() return 0 end,
    } } }
    ok, err = pcall(OPEN_TRADE)
    EXPECT(ok, "trade skill reopen: " .. tostring(err))
    TSF.state.selected = "Light Leather"
    TSF:RefreshDetailPanel()
    local line = plain(TSF.detPrice:GetText())
    EXPECT(TSF.detPrice:IsShown() and line == "Cost: 30c   Auction: 50c, vendor 5c   Profit: +18c (58% ROI)", "TBC price line: " .. line)
    ok, err = pcall(TSF.ToggleCalcPanel, TSF)
    EXPECT(ok and TSF.calcCols.price:IsShown(), "calculator with prices: " .. tostring(err))
    ok, err = pcall(TSF.ToggleCalcPanel, TSF)
    EXPECT(ok, "calculator close: " .. tostring(err))
    EXPECT(TSF.showPricesCB and TSF.priceAucCB and TSF.priceTSMBox, "Settings > Prices on TBC Anniversary")
    Auctionator = nil
    pcall(CLOSE_TRADE)
end
print("  PASS " .. TAG .. "10 prices: TBC vendor table, the classic vendor window recorded per item (unlimited, money only), Auctionator line in the detail panel, calculator columns, Settings")

-- U11: auction prices on TBC Anniversary (AuctionPrices.lua, 2.1.0):
-- the classic auction house's pages, Scan my materials by exact name with
-- cheapest first, the game's search and full-scan limits, a full scan
-- read from index 1, another addon's full scan left alone
do
    local P, AP = PB.Prices, PB.AuctionPrices
    P:ClearRecorded()
    local LIST, canQuery, canAll, queries, sorts = {}, true, false, {}, {}
    GetNumAuctionItems = function() return #LIST, #LIST end
    GetAuctionItemInfo = function(_, i)
        local e = LIST[i]
        return "x", "icon", e[2], 1, true, 1, nil, 0, 0, e[3], 0, nil, nil, nil, nil, 0, e[1], true
    end
    CanSendAuctionQuery = function() return canQuery, canAll end
    SortAuctionSetSort = function(_, how) sorts[#sorts + 1] = how end
    QueryAuctionItems = function(name, _, _, page, _, _, getAll, exact)
        queries[#queries + 1] = tostring(name) .. "|" .. tostring(page) .. "|" .. tostring(getAll) .. "|" .. tostring(exact)
        if not getAll then
            LIST = { { 2934, 5, 40 }, { 2934, 2, 30 } }
            FIRE("AUCTION_ITEM_LIST_UPDATE")
        end
    end
    local said
    local keepDialogs = rawget(_G, "StaticPopupDialogs")
    StaticPopupDialogs = {}
    local keepPopup = StaticPopup_Show
    StaticPopup_Show = function(n) said = n end
    local AF = CreateFrame("Frame", "AuctionFrame", UIParent)
    -- the classic auction house's three tabs and its tab click (Blizzard_AuctionUI)
    rawset(AF, "numTabs", 3)
    for i = 1, 3 do CreateFrame("Button", "AuctionFrameTab" .. i, AF):SetID(i) end
    local numTabs
    PanelTemplates_SetNumTabs = function(f, n) numTabs = n; rawset(f, "numTabs", n) end
    PanelTemplates_TabResize = function() end
    PanelTemplates_EnableTab = function() end
    AuctionFrameTab_OnClick = function(tab) rawset(AF, "_tab", tab:GetID()) end
    local keepSub, keepMap = GetSubZoneText, rawget(_G, "C_Map")
    local SUB = ""
    GetSubZoneText = function() return SUB end
    C_Map = setmetatable({ GetAreaInfo = function(id) return ({ [35] = "Booty Bay", [976] = "Gadgetzan", [2255] = "Everlook" })[id] end },
                         { __index = keepMap })
    local house = P:HouseKey()
    local function rec(id) local h = PB.db.prices and PB.db.prices.auction[house]; return h and h[id] and h[id].p end
    FIRE("AUCTION_HOUSE_SHOW")
    FLUSH()
    -- the ProfessionBuddy tab: the fourth AuctionFrameTab, its page shown
    -- by Blizzard's tab click and hidden by another tab
    EXPECT(AP.tab and AP.tab == AuctionFrameTab4 and AP.tab:GetID() == 4 and numTabs == 4 and AP.tab:IsShown(),
           "no ProfessionBuddy tab on TBC Anniversary")
    AuctionFrameTab_OnClick(AP.tab)
    EXPECT(AP.panel:IsShown() and AF._tab == 4, "PB's page not shown by its tab")
    AuctionFrameTab_OnClick(AuctionFrameTab1)
    EXPECT(not AP.panel:IsShown(), "PB's page left over Browse")
    -- the tan bar over the corner art's empty button wells, on PB's page
    -- (the harness has no textures; where it sits is checked in game)
    local apSrc = assert(io.open(PB_BASE .. "/AuctionPrices.lua")):read("*a")
    EXPECT(rawget(AP.panel, "bottomBar") ~= nil and apSrc:find('bar:SetPoint("TOPLEFT", AuctionFrame, "TOPLEFT", 673, -411)', 1, true),
           "no bar over the bottom-right wells")
    -- TEST-b3: PB when the tabs run past the window's edge (Auctionator's)
    rawset(AF, "GetRight", function() return 840 end)
    rawset(AP.tab, "GetRight", function() return 900 end)
    rawset(AP.tab, "GetWidth", function() return 120 end)
    AP:FitTab()
    EXPECT(AP.tab:GetText() == "PB", "TBC Anniversary crowded tab: " .. tostring(AP.tab:GetText()))
    rawset(AP.tab, "GetRight", function() return 700 end)
    rawset(AP.tab, "GetWidth", function() return 60 end)
    AP:FitTab()
    EXPECT(AP.tab:GetText() == "ProfessionBuddy", "TBC Anniversary tab with room: " .. tostring(AP.tab:GetText()))
    rawset(AF, "GetRight", nil); rawset(AP.tab, "GetRight", nil); rawset(AP.tab, "GetWidth", nil)
    -- a page you browse: lowest per item (40c for 5 = 8c; 30c for 2 = 15c)
    LIST = { { 2934, 5, 40 }, { 2934, 2, 30 }, { 99999, 1, 1 } }
    FIRE("AUCTION_ITEM_LIST_UPDATE")
    EXPECT(rec(2934) == 8 and rec(99999) == nil, "page prices: " .. tostring(rec(2934)))
    -- another addon's full scan (more than a page) is left alone
    LIST = {}
    for i = 1, 60 do LIST[i] = { 2318, 1, 1 } end
    FIRE("AUCTION_ITEM_LIST_UPDATE")
    EXPECT(rec(2318) == nil, "another addon's full scan was read")
    -- Scan my materials: exact names, cheapest per item first, only when the game takes a search
    canQuery = false
    AP:StartTargeted()
    EXPECT(#queries == 0, "searched while the game refused searches")
    canQuery = true
    FLUSH()
    FLUSH()
    EXPECT(#queries > 0 and queries[1]:match("|0|false|true$") and sorts[1] == "unitprice",
           "scan queries: " .. table.concat(queries, ", ") .. " / " .. tostring(sorts[1]))
    EXPECT(AP._scan == nil, "scan did not finish")
    -- full scan: refused while the game says no, then read from index 1
    queries = {}
    StaticPopupDialogs.PROFBUDDY_FULL_SCAN = nil
    AP.panel.full:GetScript("OnClick")(AP.panel.full)
    EXPECT(said == "PROFBUDDY_FULL_SCAN", "no full scan warning")
    PRINTS = {}
    StaticPopupDialogs.PROFBUDDY_FULL_SCAN.OnAccept()
    EXPECT(#queries == 0 and PRINTED("does not allow a full scan yet"), "full scan sent while the game said no")
    canAll = true
    StaticPopupDialogs.PROFBUDDY_FULL_SCAN.OnAccept()
    EXPECT(queries[1] == "|0|true|false", "full scan query: " .. tostring(queries[1]))
    LIST = {}
    for i = 1, 120 do LIST[i] = { 2318, 2, 90 } end
    LIST[120] = { 2318, 1, 20 }
    FIRE("AUCTION_ITEM_LIST_UPDATE")
    FLUSH()
    EXPECT(rec(2318) == 20, "full scan prices: " .. tostring(rec(2318)))
    FIRE("AUCTION_HOUSE_CLOSED")
    -- Gadgetzan's neutral auction house is not recorded
    SUB = "Gadgetzan"
    FIRE("AUCTION_HOUSE_SHOW")
    FLUSH()
    LIST = { { 2934, 1, 1 } }
    FIRE("AUCTION_ITEM_LIST_UPDATE")
    EXPECT(not AP._record and rec(2934) == 8, "Gadgetzan's auction house was recorded")
    FIRE("AUCTION_HOUSE_CLOSED")
    -- BoP reads GetItemInfo's bindType on this client too
    local keepGII = GetItemInfo
    GetItemInfo = function(id) if id == 7276 then return "x", nil, 1, 5, 1, "Armor", "Cloth", 1, "", 1, 64, 4, 1, 1 end return keepGII(id) end
    EXPECT(P:IsBoP(7276) and not P:IsBoP(2934), "BoP on TBC Anniversary")
    -- TEST-c: the vendor table counts only vendors placed in the world;
    -- cmangos's test vendor 26304 had every primal at 1g 60s (TEST-b3 B10)
    EXPECT(P:VendorBuy(23572) == nil and P:VendorBuy(22450) == nil and P:VendorBuy(2320) == 10,
           "vendor table: Primal Nether, Void Crystal or Coarse Thread")
    GetItemInfo = function(id) if id == 23572 then return "Primal Nether", nil, 2, 1, 1, "Trade Goods", "Elemental", 20, "", 1, 0, 7, 0, 1 end return keepGII(id) end
    local nether = P:MaterialPrice(23572)
    EXPECT(nether.bop and nether.unit == nil, "Primal Nether is not ? (BoP)")
    GetItemInfo = keepGII
    GetSubZoneText, C_Map = keepSub, keepMap
    StaticPopup_Show, StaticPopupDialogs = keepPopup, keepDialogs
    P:ClearRecorded()
end
print("  PASS " .. TAG .. "11 auction prices on TBC Anniversary: browsed pages, Scan my materials by exact name cheapest first, the game's search and full-scan limits, full scan read from index 1, another addon's full scan left alone; PB's tab as the fourth AuctionFrameTab, PB when crowded; Gadgetzan not recorded; BoP; no vendor price from unplaced vendors")

-- U12 TEST-c (N1, N2): the main window's strip on TBC Anniversary is
-- secure buttons with the same /cast macros, so the window waits for
-- combat to end to open or close (decision D3), with one chat line; a
-- bottom tab parks the open profession and Back brings it back
do
    local UI, TSF = PB.UI, PB.TradeSkillFrame
    local strip = UI.profStrip
    EXPECT(strip and strip.secure, "no secure strip in the main window on TBC Anniversary")
    local lw = strip.byName.Leatherworking
    EXPECT(lw and lw:GetAttribute("type") == "macro" and lw:GetAttribute("macrotext") == "/cast Leatherworking",
           "the strip's Leatherworking macro: " .. tostring(lw and lw:GetAttribute("macrotext")))
    if UI.frame:IsShown() then UI:Hide() end
    local keepICL = InCombatLockdown
    InCombatLockdown = function() return true end
    PRINTS = {}
    UI:Show()
    EXPECT(not UI.frame:IsShown() and PRINTED("opens when combat ends"), "the main window opened in combat")
    UI:Show()
    local n = 0
    for _, l in ipairs(PRINTS) do if l:find("when combat ends", 1, true) then n = n + 1 end end
    EXPECT(n == 1, "the combat line said " .. n .. " times")
    InCombatLockdown = keepICL
    FIRE("PLAYER_REGEN_ENABLED")
    EXPECT(UI.frame:IsShown(), "the main window did not open when combat ended")
    InCombatLockdown = function() return true end
    UI:Hide()
    EXPECT(UI.frame:IsShown(), "the main window closed in combat")
    InCombatLockdown = keepICL
    FIRE("PLAYER_REGEN_ENABLED")
    EXPECT(not UI.frame:IsShown(), "the main window did not close when combat ended")
    EXPECT(UI.backBtn and not UI.backBtn:IsShown(), "Back shown with nothing parked")
end
-- G1 on TBC Anniversary too: the reply opens the guildmate's profession
do
    local GP, C, S = PB.GuildPanel, PB.Comm, PB.db
    local opened = 0
    local keepReq = C.RequestGuildSync
    C.RequestGuildSync = function() end
    local K = PB:NormKey("Sticker-Realm")
    S.characters[K] = nil
    GP:AskThenOpen(K, "Tailoring", function() opened = opened + 1 end)
    S.characters[K] = { isRemote = true, professions = { Tailoring = { recipes = { ["Bolt of Linen Cloth"] = true } } } }
    C:NotifyUIRefresh()
    EXPECT(opened == 1, "G1 did not open on TBC Anniversary")
    S.characters[K] = nil
    C.RequestGuildSync = keepReq
end
print("  PASS " .. TAG .. "12 the main window's strip on TBC Anniversary: secure /cast buttons; the window opens and closes when combat ends, one chat line; G1 opens a guildmate's profession when the reply arrives")

-- U13 TEST-c4: the parked profession's icon in the main window works as
-- Back. Its /cast would close a profession whose window is open, so a
-- plain button sits over it, also through combat
local function U13()
    local UI, TSF = PB.UI, PB.TradeSkillFrame
    local cover, lw = UI.parkedTab, UI.profStrip.byName.Leatherworking
    if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    if UI.frame:IsShown() then UI:Hide(); FLUSH() end
    OPEN_TRADE()
    EXPECT(TSF.frame:IsShown() and TSF.state.profName == "Leatherworking", "Leatherworking did not open")
    TSF.navTabs[1]:GetScript("OnClick")(TSF.navTabs[1])        -- Characters
    FLUSH()
    EXPECT(TSF._parked and UI.frame:IsShown() and lw:IsShown(), "not parked, or no Leatherworking icon")
    EXPECT(cover:IsShown() and rawget(cover, "_allPoints") == lw, "no button over the parked icon")
    cover:GetScript("OnClick")(cover)
    FLUSH()
    EXPECT(TSF.frame:IsShown() and not UI.frame:IsShown() and not TSF._parked and TBC.open == "trade",
           "the parked icon did not work as Back")
    -- in combat: the button stays over the icon and Back waits for combat
    TSF.navTabs[2]:GetScript("OnClick")(TSF.navTabs[2])        -- Friends
    FLUSH()
    local keepICL = InCombatLockdown
    InCombatLockdown = function() return true end
    UI:UpdateBack()
    EXPECT(cover:IsShown() and rawget(cover, "_allPoints") == lw, "the button left the icon in combat")
    PRINTS = {}
    cover:GetScript("OnClick")(cover)
    EXPECT(PRINTED("opens when combat ends") and TBC.open == "trade", "the parked icon in combat")
    InCombatLockdown = keepICL
    FIRE("PLAYER_REGEN_ENABLED"); FLUSH()
    EXPECT(TSF.frame:IsShown() and not TSF._parked and not UI.frame:IsShown(), "Back did not open when combat ended")
    -- the park ends: the button goes
    TSF.navTabs[1]:GetScript("OnClick")(TSF.navTabs[1])
    FLUSH()
    CLOSE_TRADE()
    EXPECT(not TSF._parked and not cover:IsShown(), "the button outlived the park")
    -- Smelting (Mining's window on TBC Anniversary) sits under the Mining icon
    local mining = UI.profStrip.byName.Mining
    local wasShown = mining:IsShown()
    rawset(mining, "_shown", true)
    TSF._parked = { prof = "Smelting", display = "Smelting", isCraft = false }
    UI:UpdateParkedTab()
    EXPECT(cover:IsShown() and rawget(cover, "_allPoints") == mining, "no button over Mining for parked Smelting")
    TSF._parked = nil
    UI:UpdateParkedTab()
    rawset(mining, "_shown", wasShown)
    EXPECT(not cover:IsShown(), "the button stayed with nothing parked")
    if UI.frame:IsShown() then UI:Hide(); FLUSH() end
end
U13()
print("  PASS " .. TAG .. "13 the parked profession's icon in the main window works as Back on TBC Anniversary, in combat too, Smelting under Mining; gone when the park ends")

-- U14 TEST-c6: m4ru's TEST-c5 run: Leatherworking open, in combat, he
-- clicked Characters, and the game blocked ProfBuddyTradeSkillFrame:Hide().
-- The harness blocks what the game blocks (BLOCKED). In combat: the
-- bottom tabs (also from Enchanting), /pb, and dragging either window.
local function U14()
    local UI, TSF = PB.UI, PB.TradeSkillFrame
    local keepICL = InCombatLockdown
    local function fight(on) InCombatLockdown = on and function() return true end or keepICL end
    local function ended() fight(false); FIRE("PLAYER_REGEN_ENABLED"); FLUSH() end
    local function ok(label) EXPECT(#BLOCKED == 0, label .. ": the game would block " .. table.concat(BLOCKED, ", ")) end
    local function clean()
        fight(false)
        if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide() end
        if UI.frame:IsShown() then UI:Hide() end
        FLUSH(); BLOCKED = {}
        if TBC.open == "trade" then CLOSE_TRADE() elseif TBC.open == "craft" then CLOSE_CRAFT() end
    end
    clean()
    EXPECT(TSF.frame:IsProtected() and UI.frame:IsProtected(), "harness: the windows are not protected")
    -- his case, and each other tab
    for i, name in ipairs({ "Characters", "Friends", "Guild", "Orders", "Shuffle", "Cooldowns" }) do
        clean(); OPEN_TRADE()
        fight(true); PRINTS = {}
        TSF.navTabs[i]:GetScript("OnClick")(TSF.navTabs[i]); FLUSH()
        ok(name .. " in combat")
        EXPECT(TSF.frame:IsShown() and not TSF._parked and not UI.frame:IsShown()
               and PRINTED(name .. " opens when combat ends."), name .. " in combat: no wait")
        ended()
        ok(name .. " after combat")
        EXPECT(not TSF.frame:IsShown() and TSF._parked and UI.frame:IsShown() and UI.backBtn:IsShown(),
               name .. " did not open, parked, when combat ended")
    end
    -- from Enchanting (the craft window)
    clean(); OPEN_CRAFT()
    EXPECT(TSF.frame:IsShown() and TSF.state.isCraftWindow, "Enchanting did not open")
    fight(true)
    TSF.navTabs[1]:GetScript("OnClick")(TSF.navTabs[1]); FLUSH()
    ok("Characters from Enchanting in combat")
    ended()
    EXPECT(TSF._parked and TSF._parked.isCraft and UI.frame:IsShown(), "Enchanting not parked after combat")
    -- /pb with the profession window open
    clean(); OPEN_TRADE()
    fight(true)
    SlashCmdList.PROFBUDDY(""); FLUSH()
    ok("/pb in combat")
    ended()
    EXPECT(not TSF.frame:IsShown() and UI.frame:IsShown(), "/pb did not open when combat ended")
    EXPECT(TSF._parked and UI.backBtn:IsShown(), "/pb closed the profession instead of keeping it behind (Back)")
    -- dragging either window in combat
    fight(true)
    UI.frame:GetScript("OnDragStart")(UI.frame); UI.frame:GetScript("OnDragStop")(UI.frame)
    ok("dragging the main window in combat")
    clean(); OPEN_TRADE()
    fight(true)
    TSF.frame:GetScript("OnDragStart")(TSF.frame); TSF.frame:GetScript("OnDragStop")(TSF.frame)
    ok("dragging the profession window in combat")
    -- each window's X or Escape in combat (the game's own close), parked too
    GAME_CLOSE(TSF.frame); FLUSH()
    ok("the profession window's X in combat")
    ended()
    clean(); OPEN_TRADE()
    TSF.navTabs[1]:GetScript("OnClick")(TSF.navTabs[1]); FLUSH()
    EXPECT(TSF._parked and UI.frame:IsShown(), "not parked before the X test")
    fight(true)
    GAME_CLOSE(UI.frame); FLUSH()
    ok("the main window's X in combat, parked")
    EXPECT(not TSF._parked, "the park outlived the main window's X in combat")
    ended()
    ok("after the main window's X in combat")
    clean()
end
U14()
print("  PASS " .. TAG .. "14 in combat on TBC Anniversary: the bottom tabs (from Enchanting too), /pb, dragging either window, and either window's X (parked too): nothing the game blocks; each runs when combat ends")

-- U15 TEST-c6: m4ru's TEST-c6 run: Leatherworking open, in combat, the
-- game's TRADE_SKILL_UPDATE redrew the craft bar and the game blocked
-- Frame:Show() 9 times (the secure Enchant button was anchored to the
-- craft bar, which protects it). His case first, then every visible
-- button of both windows in combat, with Enchanting's craft button set
-- as combat starts.
local function U15()
    local UI, TSF = PB.UI, PB.TradeSkillFrame
    local keepICL = InCombatLockdown
    local function clean()
        InCombatLockdown = keepICL
        if TSF.settingsPanel and TSF.settingsPanel:IsShown() then TSF:CloseSettings() end
        if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide() end
        if UI.frame:IsShown() then UI:Hide() end
        FLUSH(); FIRE("PLAYER_REGEN_ENABLED"); FLUSH(); BLOCKED = {}
        if TBC.open == "trade" then CLOSE_TRADE() elseif TBC.open == "craft" then CLOSE_CRAFT() end
    end
    local function none(tag, sites, errs)
        EXPECT(#sites == 0, tag .. ": the game would block:\n  " .. table.concat(sites, "\n  "))
        EXPECT(#errs == 0, tag .. ": a click errored:\n  " .. table.concat(errs, "\n  "))
    end
    -- his case
    clean(); OPEN_TRADE()
    TSF.state.selected = "Light Leather"; TSF:RefreshDetailPanel(); TSF:UpdateCraftBar()
    InCombatLockdown = function() return true end
    FIRE("TRADE_SKILL_UPDATE"); FLUSH()
    EXPECT(#BLOCKED == 0, "TRADE_SKILL_UPDATE in combat: " .. table.concat(BLOCKED, ", "))
    InCombatLockdown = keepICL
    -- the Enchant button goes off as combat starts, and back after
    clean(); OPEN_CRAFT()
    for _, e in ipairs(TSF.state.recipes or {}) do if not e.isHeader then TSF.state.selected = e.name; break end end
    TSF:RefreshDetailPanel(); TSF:UpdateCraftBar()
    TSF.enchantCraftBtn:EnableMouse(true)          -- as with materials in the bags
    FIRE("PLAYER_REGEN_DISABLED")
    EXPECT(not TSF.enchantCraftBtn:IsMouseEnabled(), "the Enchant button still takes clicks as combat starts")
    InCombatLockdown = function() return true end
    FIRE("CRAFT_UPDATE"); FLUSH()
    EXPECT(#BLOCKED == 0, "CRAFT_UPDATE in combat: " .. table.concat(BLOCKED, ", "))
    InCombatLockdown = keepICL
    -- every visible button, each window
    clean(); OPEN_TRADE(); TSF.state.selected = "Light Leather"; TSF:RefreshDetailPanel(); TSF:UpdateCraftBar()
    none("Leatherworking", COMBAT_SWEEP({ TSF.frame, TSF.calcPanel }, { "TRADE_SKILL_UPDATE", "BAG_UPDATE", "BAG_UPDATE_DELAYED" }))
    clean(); OPEN_CRAFT()
    for _, e in ipairs(TSF.state.recipes or {}) do if not e.isHeader then TSF.state.selected = e.name; break end end
    TSF:RefreshDetailPanel(); TSF:UpdateCraftBar(); FIRE("PLAYER_REGEN_DISABLED")
    none("Enchanting", COMBAT_SWEEP({ TSF.frame, TSF.calcPanel }, { "CRAFT_UPDATE", "BAG_UPDATE", "BAG_UPDATE_DELAYED" }))
    clean(); OPEN_TRADE(); TSF:OpenSettings("profession"); FLUSH()
    none("Settings", COMBAT_SWEEP({ TSF.frame }, {}))
    for i = 1, #UI.frame.tabs do
        clean(); UI:Show(); UI:SelectTab(i); FLUSH()
        none("the main window, tab " .. i, COMBAT_SWEEP({ UI.frame }, {}))
    end
    clean(); OPEN_TRADE(); TSF.navTabs[1]:GetScript("OnClick")(TSF.navTabs[1]); FLUSH()
    none("the main window, parked", COMBAT_SWEEP({ UI.frame }, {}))
    clean()
end
U15()
print("  PASS " .. TAG .. "15 in combat on TBC Anniversary: his TRADE_SKILL_UPDATE case, Enchanting's craft update, then every visible button of both windows (parked too) and Settings: nothing the game blocks, no errors")

-- U16 2.1.1: TBC Anniversary's recipe data had a count per craft only
-- for Smelt Bronze; 97 others read 1 (tools/yield_db.py). The data, the
-- bolts (1, not 2 and 3), a price per craft of 4, and the Material
-- Calculator planning one craft of Elemental Blasting Powder (makes 4)
-- for 3, not three
local function U16()
    local RDB, MC, TSF = PB.RecipeDB, PB.MaterialCalc, PB.TradeSkillFrame
    local E = RDB.data.Engineering
    EXPECT(E["Elemental Blasting Powder"].yield == 4 and E["Crafted Heavy Shot"].yield == 200
           and E["Coarse Dynamite"].yieldMin == 1 and E["Coarse Dynamite"].yieldMax == 3,
           "TBC counts in the data")
    EXPECT(E["Handful of Copper Bolts"].yield == nil and E["Handful of Fel Iron Bolts"].yield == nil, "the bolts make 1")
    EXPECT(RDB.data.Smelting["Smelt Bronze"].yield == 2, "Smelt Bronze still makes 2")
    -- an engineer alt who makes the powder
    local chars = PB.db.characters
    chars["Gnome-Realm"] = { professions = { Engineering = { recipes = { ["Elemental Blasting Powder"] = {} } } } }
    local list = MC:GetShoppingList("Gnomish Flame Turret", "Engineering", 1)
    local need = {}
    for _, e in ipairs(list) do need[e.itemID] = e.need end
    EXPECT(need[22574] == 1 and need[22573] == 2, "the calculator planned powder crafts: Mote of Fire "
           .. tostring(need[22574]) .. ", Mote of Earth " .. tostring(need[22573]))
    chars["Gnome-Realm"] = nil
    -- the detail panel on TBC Anniversary too
    OPEN_TRADE()
    local st = TSF.state
    local keepProf = st.profName
    st.profName = "Engineering"
    local fake = { name = "Elemental Blasting Powder", isKnown = true, numAvail = 5, itemID = 23781, spellID = 30303, category = "Parts" }
    table.insert(st.recipes, 1, fake)
    st.selected = fake.name
    TSF:RefreshDetailPanel()
    EXPECT(TSF.detCount:GetText() == "4" and (TSF.detCanMake:GetText() or ""):find("Can make: 5 (20)", 1, true),
           "TBC detail: " .. tostring(TSF.detCount:GetText()) .. " / " .. tostring(TSF.detCanMake:GetText()))
    -- TEST-a4: a long price line wraps whole pieces, his powder line
    -- (image 149) put "3c" of the profit alone on the second line
    local function plain(t)
        return ((t or ""):gsub("|T[^|]*|t", function(icon)
            return icon:find("GoldIcon") and "g" or icon:find("SilverIcon") and "s" or "c"
        end):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    end
    local keepAuc, S = Auctionator, PB.db.settings
    local keepShow, keepAucOn = S.showPrices, S.priceAuctionator
    S.showPrices, S.priceAuctionator = true, true
    Auctionator = { API = { v1 = {
        GetAuctionPriceByItemID = function(_, id) return ({ [23781] = 29993, [22574] = 15000, [22573] = 10335 })[id] end,
        GetAuctionAgeByItemID = function() return 0 end,
    } } }
    if PB.Prices.ResetListCache then PB.Prices:ResetListCache() end
    local line, charW, width = TSF.detPrice, 4, 0
    rawset(line, "GetWidth", function() return width end)
    rawset(line, "GetUnboundedStringWidth", function(self) return #plain(self:GetText()) * charW end)
    local r = PB.Prices:RecipeCost(fake, "Engineering")
    local pc = PB.Prices:DetailPieces(r)
    -- his figures; the harness has no vendor price for the powder (F94
    -- covers the vendor piece)
    EXPECT(#pc == 3 and plain(pc[1].text) == "Cost: 3g 56s 70c" and plain(pc[2].text) == "Auction: 11g 99s 72c"
           and plain(pc[3].text) == "Profit: +7g 83s 3c (220% ROI)",
           "the powder's pieces: " .. #pc .. " " .. plain(pc[1].text) .. " / " .. plain(pc[2].text) .. " / " .. plain(pc[#pc].text))
    local one = plain(pc[1].text .. "   " .. pc[2].text)
    -- room for everything but the profit: the profit moves down whole
    width = (#one + 4) * charW
    TSF:RefreshDetailPanel()
    EXPECT(plain(line:GetText()) == one .. "\n" .. plain(pc[3].text), "wrapped: " .. plain(line:GetText()))
    -- wide: one line, as before
    width = 1000
    TSF:RefreshDetailPanel()
    EXPECT(plain(line:GetText()) == one .. "   " .. plain(pc[3].text), "wide: " .. plain(line:GetText()))
    -- narrow: each piece on its own line
    width = 20 * charW
    TSF:RefreshDetailPanel()
    EXPECT(plain(line:GetText()) == table.concat({ plain(pc[1].text), plain(pc[2].text), plain(pc[3].text) }, "\n"),
           "narrow: " .. plain(line:GetText()))
    rawset(line, "GetWidth", nil); rawset(line, "GetUnboundedStringWidth", nil)
    Auctionator, S.showPrices, S.priceAuctionator = keepAuc, keepShow, keepAucOn
    if PB.Prices.ResetListCache then PB.Prices:ResetListCache() end
    table.remove(st.recipes, 1)
    st.profName, st.selected = keepProf, nil
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    if TBC.open == "trade" then CLOSE_TRADE() end
end
U16()
print("  PASS " .. TAG .. "16 2.1.1: TBC Anniversary counts per craft from the game's table (powder 4, shot 200, dynamite 1-3, bolts 1), the calculator plans one powder craft for 3, the detail panel shows 4 and Can make 5 (20); a long price line wraps whole pieces (his powder: the profit moves down whole)")

-- U17 2.1.1 (m4ru 2026-11-11): on TBC Anniversary the icon's /cast
-- closed the Leatherworking session left open behind a greyed-out
-- profession, so it took a second click. The list closes the session (the
-- window stays), so the /cast opens it.
local function U17()
    local TSF = PB.TradeSkillFrame
    if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    if TBC.open then CLOSE_TRADE() end
    OPEN_TRADE()
    EXPECT(TSF.frame:IsShown() and TBC.open == "trade", "Leatherworking did not open")
    TSF:OpenWithStatic("Alchemy"); FLUSH()
    EXPECT(TSF.frame:IsShown() and TSF.state._isStaticView and TSF.state.profName == "Alchemy",
           "the greyed-out profession: " .. tostring(TSF.state.profName))
    EXPECT(TBC.open == nil, "the Leatherworking session stayed open behind it (its /cast would close it)")
    -- the game's close event can come a moment later: the list stays
    FIRE("TRADE_SKILL_CLOSE"); FLUSH()
    EXPECT(TSF.frame:IsShown() and TSF.state._isStaticView, "a late close event closed the read-only list")
    OPEN_TRADE()                        -- the icon's /cast opens it
    EXPECT(TSF.frame:IsShown() and TSF.state.profName == "Leatherworking" and not TSF.state._isStaticView,
           "Leatherworking after the greyed-out profession")
    -- Enchanting's window (the craft session) the same
    TSF.frame:Hide(); FLUSH()
    if TBC.open then CLOSE_TRADE() end
    OPEN_CRAFT()
    TSF:OpenWithStatic("Alchemy"); FLUSH()
    EXPECT(TSF.frame:IsShown() and TBC.open == nil, "the Enchanting session stayed open, or the window closed")
    -- a character's stored recipes
    TSF.frame:Hide(); FLUSH()
    OPEN_TRADE()
    TSF:OpenWithCharacter(PB:PlayerKey(), "Leatherworking"); FLUSH()
    EXPECT(TSF.frame:IsShown() and TSF.state._viewCharKey and TBC.open == nil,
           "a character's recipes left the session open, or closed the window")
    TSF.frame:Hide(); FLUSH()
end
U17()
print("  PASS " .. TAG .. "17 2.1.1: a greyed-out profession or a character's recipes closes your open profession (trade and Enchanting) and keeps the window, so its icon's /cast opens it with one click")

-- U18 2.1.1 (Sushicats): crafting stations on TBC Anniversary, from
-- Data/Tools.lua, always white: the game's GetTradeSkillTools says a
-- station is met at any distance ("Forge 1" far away and at the forge,
-- m4ru TEST-a7), so PB doesn't ask it
local function U18()
    local TSF = PB.TradeSkillFrame
    EXPECT(TSF:StationFor(2661) == "Anvil", "no Anvil for Copper Chain Belt: " .. tostring(TSF:StationFor(2661)))
    EXPECT(TSF:StationFor(2657) == "Forge", "no Forge for Smelt Copper: " .. tostring(TSF:StationFor(2657)))
    EXPECT(PB.Source.Requirements == nil, "TBC Anniversary asks the game about stations")
    if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    if TBC.open then CLOSE_TRADE() end
    OPEN_TRADE()
    local keep, keepF = GetTradeSkillTools, GetCraftSpellFocus
    GetTradeSkillTools = function() return "Anvil", nil, "Blacksmith Hammer", 1 end
    GetCraftSpellFocus = function() return "Black Forge", nil end
    local belt = { name = "Copper Chain Belt", spellID = 2661, itemID = 2851, gameIndex = 7, isKnown = true }
    EXPECT(TSF:StationMet(belt, "Anvil") == nil, "a station checked on TBC Anniversary")
    local tip, out = CreateFrame("GameTooltip"), {}
    rawset(tip, "AddLine", function(_, t, r, g, b) if t ~= " " then out[#out + 1] = { t, r, g, b } end end)
    TSF:AppendRodLine(tip, belt)
    local anvil
    for _, l in ipairs(out) do if l[1]:find("Anvil", 1, true) then anvil = l end end
    EXPECT(anvil and anvil[1] == "Tool: Anvil" and anvil[2] == 1 and anvil[3] == 1 and anvil[4] == 1,
           "the Anvil line: " .. tostring(anvil and anvil[1]))
    GetTradeSkillTools, GetCraftSpellFocus = keep, keepF
    TSF.frame:Hide(); FLUSH()
end
U18()
print("  PASS " .. TAG .. "18 2.1.1: crafting stations on TBC Anniversary (Copper Chain Belt an Anvil, Smelt Copper a Forge), always white: the game's check ignores distance, so PB doesn't ask it")

-- U19 2.2.0 TEST-a: the vendor shuffle on TBC Anniversary: the cast time
-- from GetSpellInfo's 4th value, the Shuffle tab, the profession window's
-- Vendor shuffle View, and both in combat with rows in them
local function U19()
    local UI, TSF, P, SP, S = PB.UI, PB.TradeSkillFrame, PB.Prices, PB.ShufflePanel, PB.db.settings
    local st = TSF.state
    local keepAuc, keepSpell = Auctionator, GetSpellInfo
    local keepMin, keepShow, keepAucOn = S.shuffleMinProfit, S.showPrices, S.priceAuctionator
    S.showPrices, S.priceAuctionator, S.shuffleMinProfit = true, true, 0
    -- Ruined Leather Scraps 1c at auction; Light Leather sells for 5c
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return ({ [2934] = 1 })[id] end,
                                   GetAuctionAgeByItemID = function() return 0 end } } }
    GetSpellInfo = function(id)
        if id == 2881 then return "Light Leather", nil, "icon", 3000 end
        return keepSpell(id)
    end
    local v = P:VendorShuffle({ name = "Light Leather" }, "Leatherworking")
    EXPECT(v and v.cost == 3 and v.sell == 5 and v.profit == 2 and v.seconds == 3.5,
           "Light Leather: " .. tostring(v and v.cost) .. " " .. tostring(v and v.sell) .. " " .. tostring(v and v.seconds))
    -- 2.2.9 (Kluga): an alt makes Coarse Dynamite's 3 Coarse Blasting
    -- Powder cheaper than buying it, so per hour counts 4 casts
    do
        local chars = PB.db.characters
        local keepGII, keepAPI = GetItemInfo, Auctionator.API.v1.GetAuctionPriceByItemID
        chars["Altie-Realm"] = { professions = { Engineering = { recipes = {
            ["Coarse Dynamite"] = {}, ["Coarse Blasting Powder"] = {} } } } }
        Auctionator.API.v1.GetAuctionPriceByItemID = function(_, id) return ({ [2836] = 5, [4364] = 100, [2589] = 10 })[id] end
        GetItemInfo = function(id)
            if id == 4365 then return "Coarse Dynamite", nil, 1, 5, 1, "Trade Goods", "x", 20, "", 1, 75 end
            return keepGII(id)
        end
        GetSpellInfo = function(id)
            if id == 3931 then return "Coarse Dynamite", nil, "icon", 5000 end
            if id == 3929 then return "Coarse Blasting Powder", nil, "icon", 2000 end
            return keepSpell(id)
        end
        P:ResetListCache()
        local cd = P:VendorShuffle({ name = "Coarse Dynamite" }, "Engineering")
        EXPECT(cd and math.abs(cd.seconds - 13) < 1e-9 and math.abs(cd.casts - 4) < 1e-9,
               "Coarse Dynamite with crafted powder: " .. tostring(cd and cd.seconds) .. " " .. tostring(cd and cd.casts))
        chars["Altie-Realm"] = nil
        GetItemInfo, Auctionator.API.v1.GetAuctionPriceByItemID = keepGII, keepAPI
        GetSpellInfo = function(id)
            if id == 2881 then return "Light Leather", nil, "icon", 3000 end
            return keepSpell(id)
        end
        P:ResetListCache()
    end
    -- the tab
    if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    UI:Show()
    UI:SelectTab(5); FLUSH()
    SP.sortKey, SP.sortAsc, SP.whoFilter, SP.profFilter, SP.vendorOnly = "profit", false, "Everyone", nil, false
    SP:Refresh()
    local found = false
    for _, e in ipairs(SP.list) do if e.name == "Light Leather" then found = true end end
    EXPECT(found, "the Shuffle tab has no Light Leather")
    local sites, errs = COMBAT_SWEEP({ UI.frame }, {})
    EXPECT(#sites == 0, "the Shuffle tab in combat, the game would block:\n  " .. table.concat(sites, "\n  "))
    EXPECT(#errs == 0, "the Shuffle tab in combat, a click errored:\n  " .. table.concat(errs, "\n  "))
    FIRE("PLAYER_REGEN_ENABLED"); FLUSH()
    if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    if UI.frame:IsShown() then UI:Hide() end
    -- the profession window's Vendor shuffle View
    OPEN_TRADE()
    st.showTab = "vendor"
    TSF:RefreshRecipeList()
    local names = {}
    for _, r in ipairs(st.recipes) do if not r.isHeader then names[#names + 1] = r.name end end
    EXPECT(#names == 1 and names[1] == "Light Leather", "the Vendor shuffle View lists: " .. table.concat(names, ", "))
    local sig = rawget(TSF.viewDropdown, "_optionSig") or ""
    EXPECT(sig:find("Vendor shuffle", 1, true), "no Vendor shuffle in the View menu")
    sites, errs = COMBAT_SWEEP({ TSF.frame }, { "TRADE_SKILL_UPDATE" })
    EXPECT(#sites == 0, "the Vendor shuffle View in combat, the game would block:\n  " .. table.concat(sites, "\n  "))
    EXPECT(#errs == 0, "the Vendor shuffle View in combat, a click errored:\n  " .. table.concat(errs, "\n  "))
    FIRE("PLAYER_REGEN_ENABLED"); FLUSH()
    st.showTab = "known"
    if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    if UI.frame:IsShown() then UI:Hide() end
    if TBC.open == "trade" then CLOSE_TRADE() end
    Auctionator, GetSpellInfo = keepAuc, keepSpell
    S.shuffleMinProfit, S.showPrices, S.priceAuctionator = keepMin, keepShow, keepAucOn
    P:ResetListCache()
end
U19()
print("  PASS " .. TAG .. "19 2.2.0 TEST-a: vendor shuffle on TBC Anniversary: cast time from GetSpellInfo, a crafted material's casts counted (2.2.9, Kluga), the Shuffle tab, the Vendor shuffle View, both swept in combat with rows")

-- U20 2.2.0 TEST-a5 (m4ru): your own recipe from the Shuffle tab on TBC
-- Anniversary: the live window when the profession is open; with it
-- closed (PB can't open one from a click there), your saved list, saying
-- to open the profession, without Request Craft
local function U20()
    local TSF = PB.TradeSkillFrame
    local st = TSF.state
    local me = PB:PlayerKey()
    if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    if TBC.open then CLOSE_TRADE() end
    OPEN_TRADE()
    TSF:OpenRecipeFor(me, "Leatherworking", "Light Leather"); FLUSH()
    EXPECT(TSF.frame:IsShown() and not st._viewCharKey and st.selected == "Light Leather" and TSF.craftBar:IsShown()
           and not TSF.ownHintBar:IsShown(), "open: " .. tostring(st._viewCharKey) .. " / " .. tostring(st.selected))
    -- open, then /pb (TEST-a6: /pb closed the profession, so the row
    -- found it closed): /pb keeps it open behind, and the row shows it live
    TSF.frame:Hide(); FLUSH()
    if TBC.open then CLOSE_TRADE() end
    OPEN_TRADE()
    SlashCmdList.PROFBUDDY(""); FLUSH()
    EXPECT(TSF._parked and TBC.open == "trade" and PB.UI.frame:IsShown(), "/pb closed the open profession")
    TSF:OpenRecipeFor(me, "Leatherworking", "Light Leather"); FLUSH()
    EXPECT(TSF.frame:IsShown() and not st._viewCharKey and st.selected == "Light Leather" and TSF.craftBar:IsShown()
           and not PB.UI.frame:IsShown() and not TSF._parked, "after /pb: " .. tostring(st._viewCharKey) .. " / " .. tostring(st.selected))
    TSF.frame:Hide(); FLUSH()
    if TBC.open then CLOSE_TRADE() end
    TSF:OpenRecipeFor(me, "Leatherworking", "Light Leather"); FLUSH()
    EXPECT(TSF.frame:IsShown() and st._viewCharKey and st.selected == "Light Leather", "closed: shown " .. tostring(TSF.frame:IsShown()) .. " view " .. tostring(st._viewCharKey) .. " sel " .. tostring(st.selected) .. " tab " .. tostring(st.showTab) .. " n " .. #st.recipes)
    EXPECT(TSF.ownHintBar:IsShown() and not TSF.composerBar:IsShown() and not TSF.craftBar:IsShown(),
           "closed: hint " .. tostring(TSF.ownHintBar:IsShown()) .. ", request " .. tostring(TSF.composerBar:IsShown()))
    EXPECT((TSF.ownHintBar.text:GetText() or ""):find("Open Leatherworking from your spellbook to craft", 1, true), "hint text")
    TSF.frame:Hide(); FLUSH()
end
U20()
print("  PASS " .. TAG .. "20 2.2.0 TEST-a5: your own recipe from the Shuffle tab: the live window when open; closed, your saved list with how to craft, no Request Craft")

-- U21 2.2.0 TEST-b: TBC Anniversary has no Waylaid Supplies or Craftsman's
-- Writs: no Crates and writs view, no switch, the Shuffle tab as before
local function U21()
    local SP = PB.ShufflePanel
    EXPECT(PB.CratesView == nil and PB.Waylaid == nil and PB.Writs == nil, "crate data or the view loads on TBC Anniversary")
    if not SP.parent then
        PB.UI:Show()
        for i, tab in ipairs(PB.UI.frame.tabs) do if tab.name == "shuffle" then PB.UI:SelectTab(i) end end
        FLUSH()
    end
    EXPECT(SP.parent and SP.viewBtns == nil and rawget(SP.header, "_vis") ~= false and SP.view == "shuffle", "a view switch on TBC Anniversary")
    if PB.UI.frame:IsShown() then PB.UI:Hide(); FLUSH() end
end
U21()
print("  PASS " .. TAG .. "21 2.2.0 TEST-b: no Crates and writs view on TBC Anniversary: no switch, the heading as before")

-- U22 2.2.0 TEST-b, GitHub #12: the Item info fold and Show Item info on
-- TBC Anniversary, with an Anvil and a Blacksmith Hammer as the tool lines
local function U22()
    local TSF = PB.TradeSkillFrame
    local st, S = TSF.state, PB.db.settings
    local keepFold, keepShow = S.itemInfoFolded, S.showItemInfo
    S.itemInfoFolded, S.showItemInfo = false, true
    if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    if TBC.open then CLOSE_TRADE() end
    OPEN_TRADE()
    local belt = { name = "Copper Chain Belt", spellID = 2661, itemID = 2851, isKnown = true,
                   reagents = { { itemID = 2840, count = 6, name = "Copper Bar" } } }
    table.insert(st.recipes, 1, belt)
    st.selected = belt.name
    TSF:RefreshDetailPanel()
    EXPECT(TSF.itemTooltipHeader:GetText() == "- Item info" and TSF.itemInfoFold:IsShown(), "open")
    TSF.itemInfoFold:GetScript("OnClick")(TSF.itemInfoFold); FLUSH()
    local tools = TSF.detTools:GetText() or ""
    EXPECT(S.itemInfoFolded and not TSF.embeddedTip:IsShown() and TSF.itemTooltipHeader:GetText() == "+ Item info"
           and tools:find("Tool: Anvil", 1, true) and tools:find("Blacksmith Hammer", 1, true), "folded: " .. tools)
    TSF.itemInfoFold:GetScript("OnClick")(TSF.itemInfoFold); FLUSH()
    S.showItemInfo = false; TSF:RefreshDetailPanel()
    EXPECT(not TSF.itemTooltipHeader:IsShown() and TSF.detTools:IsShown(), "off")
    table.remove(st.recipes, 1)
    st.selected = nil
    S.itemInfoFolded, S.showItemInfo = keepFold, keepShow
    TSF.frame:Hide(); FLUSH()
end
U22()
print("  PASS " .. TAG .. "22 2.2.0 TEST-b #12: Item info fold and Show Item info on TBC Anniversary; the Anvil and Hammer lines move under the price line")

-- U23 2.2.0 TEST-c (Kluga; m4ru): on TBC Anniversary too, a batch keeps
-- counting down through every way back into its profession: Back after a
-- bottom tab and /pb, the parked icon, your own Shuffle row. The Shuffle
-- tab's columns all sort, a second click the other way, with ^ or v
local function U23()
    local UI, TSF, SP, S = PB.UI, PB.TradeSkillFrame, PB.ShufflePanel, PB.db.settings
    local st = TSF.state
    local me = PB:PlayerKey()
    -- FLUSH runs every pending timer at once, the 10-second watchdog too
    local keepArm, keepName = TSF.ArmCraftWatchdog, SPELL_NAMES[2881]
    TSF.ArmCraftWatchdog = function() end
    SPELL_NAMES[2881] = "Light Leather"   -- the cast's name: TBC Anniversary matches the craft by name
    local row = TBC.tradeRows[2]
    local keepAvail = row[3]
    row[3] = 10
    local function cast(ev) FIRE(ev or "UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", 2881) end
    local function clean()
        if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
        if UI.frame:IsShown() then UI:Hide(); FLUSH() end
        if TBC.open == "trade" then CLOSE_TRADE() elseif TBC.open == "craft" then CLOSE_CRAFT() end
        TSF:StopCraftTracking()
    end
    local function tab(i) return function() TSF.navTabs[i]:GetScript("OnClick")(TSF.navTabs[i]); FLUSH() end end
    local function backBtn() UI.backBtn:GetScript("OnClick")(UI.backBtn); FLUSH() end
    local function cover() UI.parkedTab:GetScript("OnClick")(UI.parkedTab); FLUSH() end
    local function run(label, leave, back)
        clean(); OPEN_TRADE()
        st.selected = "Light Leather"; TSF:UpdateCraftBar()
        TSF:DoCraftImmediate(5)
        cast()
        EXPECT(TSF._craftingActive and TSF.qtyBox:GetText() == "4", label .. ": the first craft")
        leave()
        EXPECT(TSF._parked and UI.frame:IsShown() and TBC.open == "trade", label .. ": not parked")
        cast()
        back()
        EXPECT(TSF.frame:IsShown() and not TSF._parked and TSF._craftingActive and TSF.qtyBox:GetText() == "3",
               label .. ": back stopped the count at " .. tostring(TSF.qtyBox:GetText()))
        cast()
        EXPECT(TSF.qtyBox:GetText() == "2", label .. ": the next craft after back did not count")
    end
    run("Characters tab, Back", tab(1), backBtn)
    run("Shuffle tab, Back", tab(5), backBtn)
    run("Cooldowns tab, Back", tab(6), backBtn)
    run("/pb cooldowns, Back", function() SlashCmdList.PROFBUDDY("cooldowns"); FLUSH() end, backBtn)
    run("/pb, Back", function() SlashCmdList.PROFBUDDY(""); FLUSH() end, backBtn)
    run("Friends tab, the parked icon", tab(2), cover)
    run("Characters tab, your own Shuffle row", tab(1),
        function() TSF:OpenRecipeFor(me, "Leatherworking", "Light Leather"); FLUSH() end)
    -- the game closes the profession while parked: the count stops
    clean(); OPEN_TRADE()
    st.selected = "Light Leather"; TSF:UpdateCraftBar()
    TSF:DoCraftImmediate(5)
    tab(1)()
    CLOSE_TRADE()
    EXPECT(not TSF._craftingActive and not TSF._parked, "the close while parked did not stop the count")
    clean()
    row[3] = keepAvail
    TSF.ArmCraftWatchdog, SPELL_NAMES[2881] = keepArm, keepName

    -- the Shuffle tab's columns
    local keepMin = S.shuffleMinProfit
    S.shuffleMinProfit = 0
    UI:Show(); UI:SelectTab(5); FLUSH()
    local keepAll, keepBuild = SP.all, SP.Build
    SP.Build = function() end
    local function sv(name, who, cost, sell, hour)
        return { name = name, prof = "Leatherworking", who = { { key = who, rel = "alt" } },
                 v = { cost = cost, sell = sell, profit = sell - cost, perHour = hour } }
    end
    SP.all = { sv("bolt", "Zed-Realm", 50, 300, 900), sv("Armor Kit", "amy-Realm", 10, 200, 5000),
               sv("Copper Rod", "Bo-Realm", 99, 100, 10) }
    SP.whoFilter, SP.profFilter, SP.vendorOnly = "Everyone", nil, false
    SP.sortKey, SP.sortAsc = "profit", false
    SP:Repaint()
    local function click(key) SP.headerBtns[key]:GetScript("OnClick")(SP.headerBtns[key]) end
    local function order() local t = {}; for _, e in ipairs(SP.list) do t[#t + 1] = e.name end; return table.concat(t, ",") end
    EXPECT(order() == "bolt,Armor Kit,Copper Rod" and SP.headerBtns.profit.label:GetText() == "Profit v", "Profit: " .. order())
    click("recipe")
    EXPECT(order() == "Armor Kit,bolt,Copper Rod" and SP.headerBtns.recipe.label:GetText() == "Recipe ^"
           and SP.headerBtns.profit.label:GetText() == "Profit", "Recipe A to Z: " .. order())
    click("recipe")
    EXPECT(order() == "Copper Rod,bolt,Armor Kit" and SP.headerBtns.recipe.label:GetText() == "Recipe v", "Recipe Z to A: " .. order())
    click("who")
    EXPECT(order() == "Armor Kit,Copper Rod,bolt", "Who: " .. order())
    click("cost")
    EXPECT(order() == "Armor Kit,bolt,Copper Rod" and SP.headerBtns.cost.label:GetText() == "Cost ^", "Cost: " .. order())
    click("hour"); click("hour")
    EXPECT(order() == "Copper Rod,bolt,Armor Kit" and SP.headerBtns.hour.label:GetText() == "Per hour ^", "Per hour lowest first: " .. order())
    SP.all, SP.Build = keepAll, keepBuild
    SP.sortKey, SP.sortAsc = "profit", false
    S.shuffleMinProfit = keepMin
    UI:Hide(); FLUSH()
end
U23()
print("  PASS " .. TAG .. "23 2.2.0 TEST-c: the craft count keeps going through Back (bottom tab, /pb, the parked icon, your own Shuffle row) on TBC Anniversary and stops when the game closes the profession; the Shuffle tab's columns sort both ways with ^ or v")

-- U24 2.2.0 TEST-c6: the same on TBC Anniversary: the main window is the
-- profession window's 740 x 540, the Shuffle and Guild lists fill it, and
-- the Shuffle tab's heading reads Vendor
local function U24()
    local UI, TSF, SP, GP = PB.UI, PB.TradeSkillFrame, PB.ShufflePanel, PB.GuildPanel
    TSF:EnsureFrame()
    local ws, ts = rawget(UI.frame, "_size"), rawget(TSF.frame, "_size")
    EXPECT(ws and ts and ws[1] == 740 and ws[2] == 540 and ws[1] == ts[1] and ws[2] == ts[2], "main window size")
    local contentH = ws[2] - UI.CONTENT_TOP - 10
    UI:Show()
    for i in ipairs(UI.frame.tabs) do UI:SelectTab(i) end
    FLUSH()
    EXPECT(#SP.rows * 20 <= contentH - 72 and (#SP.rows + 1) * 20 > contentH - 72, "Shuffle rows: " .. #SP.rows)
    EXPECT(#GP.rows * 20 <= contentH - 72 and (#GP.rows + 1) * 20 > contentH - 72, "Guild rows: " .. #GP.rows)
    EXPECT(SP.headerBtns.sell.colLabel == "Vendor" and SP.view ~= "crates", "Vendor heading, or a Crates view on TBC Anniversary")
    UI:Hide(); FLUSH()
end
U24()
print("  PASS " .. TAG .. "24 2.2.0 TEST-c6: the main window is 740 x 540 on TBC Anniversary, the Shuffle and Guild lists fill it, the heading reads Vendor")

-- U25 2.2.0 TEST-c7: on TBC Anniversary too, the main and profession
-- windows share one size and one place: Characters opens the main window
-- where Cooking was, Back opens Cooking where the main window was
local function U25()
    local UI, TSF, S = PB.UI, PB.TradeSkillFrame, PB.db.settings
    if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    if UI.frame:IsShown() then UI:Hide(); FLUSH() end
    if TBC.open == "trade" then CLOSE_TRADE() elseif TBC.open == "craft" then CLOSE_CRAFT() end
    EXPECT(S.mainWindowScale == nil, "the main window still has its own size setting")
    TSF:EnsureFrame()
    rawset(UIParent, "GetWidth", function() return 1920 end)
    rawset(UIParent, "GetHeight", function() return 1080 end)
    local frames = { TSF.frame, UI.frame }
    for _, f in ipairs(frames) do
        rawset(f, "GetWidth", function() return 740 end)
        rawset(f, "GetHeight", function() return 540 end)
        rawset(f, "SetScale", function(self, v) rawset(self, "_scale", v) end)
        rawset(f, "GetScale", function(self) return rawget(self, "_scale") or 1 end)
        rawset(f, "GetLeft", function(self) local p = rawget(self, "_lastPoint"); return p and p[1] == "TOPLEFT" and p[4] or 100 end)
        rawset(f, "GetTop", function(self) local p = rawget(self, "_lastPoint"); return p and p[1] == "TOPLEFT" and p[5] or 800 end)
    end
    local T, M = TSF.frame, UI.frame
    local function placed(f) local p = rawget(f, "_lastPoint"); return p and p[1] == "TOPLEFT" and p[4], p and p[5] end
    local keepScale = S.professionWindowScale
    UI._livePos = nil
    S.professionWindowScale = 1.1
    OPEN_TRADE()
    T:ClearAllPoints(); T:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 200, 700)
    T:GetScript("OnDragStop")(T)
    TSF.navTabs[1]:GetScript("OnClick")(TSF.navTabs[1]); FLUSH()
    local x, y = placed(M)
    EXPECT(M:IsShown() and math.abs(M:GetScale() - 1.1) < 0.001 and x == 200 and y == 700,
           "the main window is not where Cooking was: " .. tostring(x) .. "," .. tostring(y))
    M:ClearAllPoints(); M:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 150, 650)
    M:GetScript("OnDragStop")(M)
    UI.backBtn:GetScript("OnClick")(UI.backBtn); FLUSH()
    x, y = placed(T)
    EXPECT(T:IsShown() and x == 150 and y == 650, "Back did not open Cooking where the main window was: " .. tostring(x) .. "," .. tostring(y))
    T:Hide(); FLUSH()
    CLOSE_TRADE()
    for _, f in ipairs(frames) do
        for _, k in ipairs({ "GetWidth", "GetHeight", "SetScale", "GetScale", "GetLeft", "GetTop" }) do rawset(f, k, nil) end
    end
    rawset(UIParent, "GetWidth", nil); rawset(UIParent, "GetHeight", nil)
    S.professionWindowScale = keepScale
    UI._livePos = nil
end
U25()
print("  PASS " .. TAG .. "25 2.2.0 TEST-c7: the main and profession windows share one size and one place on TBC Anniversary: Characters and Back open each in the other's space")

-- U26 2.2.0 TEST-c9: on TBC Anniversary too, no two controls in a
-- Friends row overlap (Order sat over Sync and the Auto-sync box)
local function rowControls(FP)
    -- the stand-in's textures and font strings record no width: a fresh
    -- row is built with recorders, then each control's left and right edge
    local F = getmetatable(UIParent)
    rawset(F, "CreateTexture", function(self) return CreateFrame("Texture", nil, self) end)
    rawset(F, "SetWidth", function(self, w) local sz = rawget(self, "_size") or {}; sz[1] = w; rawset(self, "_size", sz) end)
    local row = FP:CreateRow(CreateFrame("Frame", nil, UIParent), 1)
    rawset(F, "CreateTexture", nil); rawset(F, "SetWidth", nil)
    local list = { { "favorite star", row.favBtn }, { "name", row.nameText }, { "last sync", row.syncText },
                   { "Auto-sync box", row.autoCB }, { "Sync", row.syncBtn }, { "Remove", row.removeBtn },
                   { "Order", row.orderBtn } }
    for i, icon in ipairs(row.profIcons) do list[#list + 1] = { "profession icon " .. i, icon } end
    local out = {}
    for _, c in ipairs(list) do
        local p, sz = rawget(c[2], "_lastPoint"), rawget(c[2], "_size")
        EXPECT(p and p[1] == "LEFT" and type(p[2]) == "number" and sz and type(sz[1]) == "number",
               "the Friends row's " .. c[1] .. " has no left point and width")
        out[#out + 1] = { name = c[1], l = p[2], r = p[2] + sz[1] }
    end
    return out
end
local function U26()
    -- every control, Order included (it shows for a friend with a
    -- profession to order from), ends before the next one starts, and all
    -- end before the scroll bar: 720 px of content less 16
    local c = rowControls(PB.FriendsPanel)
    for i = 1, #c do
        EXPECT(c[i].r <= 704, "the Friends row's " .. c[i].name .. " ends at " .. c[i].r .. ", under the scroll bar")
        for j = i + 1, #c do
            EXPECT(c[i].r <= c[j].l or c[j].r <= c[i].l, "the Friends row's " .. c[i].name .. " (" .. c[i].l .. " to "
                   .. c[i].r .. ") overlaps its " .. c[j].name .. " (" .. c[j].l .. " to " .. c[j].r .. ")")
        end
    end
end
U26()
print("  PASS " .. TAG .. "26 2.2.0 TEST-c9: no two controls in a Friends row overlap on TBC Anniversary, Order included")

-- U27 2.2.0 (Lucido): Can make counting your bank on TBC Anniversary too
local function U27()
    if TBC.open ~= "trade" then OPEN_TRADE() end
    local TSF, DS = PB.TradeSkillFrame, PB.DataStore
    local st = TSF.state
    local inv = DS:GetCharacter().inventory
    local keepBank, keepScanned, keepOff, keepView = inv.bank, inv.bankScanned, st.scrollOffset, st._viewCharKey
    local keepSel = st.selected
    ITEM_COUNT = {}
    inv.bank, inv.bankScanned = {}, true
    st._viewCharKey = nil
    -- a known craft that takes 1 of a material, the game's count = the bags'
    local kit = { name = "PB Test Kit", isKnown = true, numAvail = 4, itemID = 2304, spellID = 2152,
                  category = "Armor Kit", reagents = { { itemID = 2318, count = 1, name = "Light Leather" } } }
    table.insert(st.recipes, 1, kit)
    st.scrollOffset, st.selected = 0, kit.name
    local row = TSF.listRows[1]
    local function draw() TSF:UpdateListRows(); TSF:RefreshDetailPanel() end
    local function list() return row.rightText:GetText() or "" end
    local function can() return TSF.detCanMake:GetText() or "" end
    local function nameAtCounts()
        local p = rawget(row.nameText, "_lastPoint")
        return p and p[1] == "RIGHT" and p[2] == row.rightText
    end
    -- bags make 4, the bank holds 6 more: [4] [10], "4, 10 with bank"
    ITEM_COUNT[2318], inv.bank[2318] = 4, 6
    draw()
    EXPECT(list():find("|cff00ff00[4]|r |cff3fc7ff[10]|r", 1, true), "list: " .. list())
    EXPECT(can():find("|cff00ff00Can make: 4|r|cff3fc7ff, 10 with bank|r", 1, true), "Can make: " .. can())
    EXPECT(nameAtCounts(), "the name does not stop at the counts")
    -- Colorblind markers on: "[10 bank]" in the list; in the Reagents list
    -- azure reads "0/1 bank" (yellow's "x/need" reads the same without it),
    -- and the material's name stops short of it; off: as before
    local S = PB.db.settings
    local keepCBM, keepBag = S.colorblindMarkers, inv.bags[2318]
    S.colorblindMarkers = "on"
    inv.bags[2318] = 0
    draw()
    local rrow = TSF.reagentRows[1]
    local function rpoint() return rawget(rrow.nameText, "_lastPoint") or {} end
    EXPECT(list():find("|cff3fc7ff[10 bank]|r", 1, true), "markers, list: " .. list())
    EXPECT((rrow.countText:GetText() or "") == "|cff3fc7ff0/1 bank|r", "markers, Reagents: " .. tostring(rrow.countText:GetText()))
    EXPECT(rpoint()[1] == "RIGHT" and rpoint()[2] == rrow.countText, "markers: the material's name does not stop at its count")
    S.colorblindMarkers = "off"
    draw()
    EXPECT(list():find("|cff3fc7ff[10]|r", 1, true) and (rrow.countText:GetText() or "") == "|cff3fc7ff0/1|r",
           "markers off: " .. list() .. " / " .. tostring(rrow.countText:GetText()))
    EXPECT(rpoint()[1] == "RIGHT" and rpoint()[2] == rrow and rpoint()[4] == -36, "markers off: the material's name is not back at -36")
    -- the Classic look's banner behind the material's name: cropped to its
    -- drawn bar (texels 11-116 of 128) in the same place, and ending 4 px
    -- before a count wider than the art's gap ("0/1 bank" crossed it)
    if LOOK == "classic" then
        EXPECT(rawget(rrow, "banner"), "no banner behind a material in the Classic look")
        local pts = {}
        rawset(rrow.banner, "SetPoint", function(_, ...) pts[#pts + 1] = { ... } end)
        rawset(rrow.banner, "ClearAllPoints", function() pts = {} end)
        local W = TSF._reagentColW * 2          -- one material: one column, both widths
        local left = 18 - 10 * 18 / 39
        local span = W - left
        local function ends(countW)
            rawset(rrow.countText, "GetStringWidth", function() return countW end)
            draw()
            local L, R
            for _, p in ipairs(pts) do
                if p[1] == "LEFT" and p[2] == rrow then L = p[4] elseif p[1] == "RIGHT" and p[2] == rrow and p[3] == "LEFT" then R = p[4] end
            end
            return L, R
        end
        local L, R = ends(40)
        EXPECT(L and math.abs(L - (left + span * 11 / 128)) < 0.01 and R and math.abs(R - (W - 48)) < 0.01,
               "a wide count: the banner " .. tostring(L) .. " to " .. tostring(R) .. ", width " .. W)
        L, R = ends(10)
        EXPECT(L and math.abs(L - (left + span * 11 / 128)) < 0.01 and R and math.abs(R - (W - span * 11 / 128)) < 0.01,
               "a short count: the banner " .. tostring(L) .. " to " .. tostring(R) .. " (the art's own bar ends at "
               .. (W - span * 11 / 128) .. ")")
        rawset(rrow.countText, "GetStringWidth", nil)
        rawset(rrow.banner, "SetPoint", nil); rawset(rrow.banner, "ClearAllPoints", nil)
        local src = assert(io.open(PB_BASE .. "/UI/TradeSkillFrame.lua")):read("*a")
        EXPECT(src:find("banner:SetTexCoord%(BANNER_EDGE, 1 %- BANNER_EDGE, 0, 1%)") and src:find("local BANNER_EDGE   = 11 / 128", 1, true),
               "the banner is not cropped to its bar")
    end
    S.colorblindMarkers, inv.bags[2318] = keepCBM, keepBag
    -- the bags make none: the azure count alone, red 0, not "missing"
    ITEM_COUNT[2318], kit.numAvail = 0, 0
    draw()
    EXPECT(list():find("|cff3fc7ff[6]|r", 1, true) and not list():find("cff00ff00[", 1, true), "bank only list: " .. list())
    EXPECT(can():find("|cffff4444Can make: 0|r|cff3fc7ff, 6 with bank|r", 1, true) and not can():find("missing", 1, true),
           "bank only Can make: " .. can())
    -- the bank adds nothing: no azure; the name still stops at the
    -- count (2.2.9 TEST-E: at any right-hand text, Sushi)
    ITEM_COUNT[2318], kit.numAvail, inv.bank[2318] = 4, 4, nil
    draw()
    EXPECT(not list():find("3fc7ff", 1, true) and not can():find("with bank", 1, true), "no bank part: " .. list() .. " / " .. can())
    EXPECT(nameAtCounts(), "the name does not stop at the count with no bank count")
    -- two of a material: the bank's 3 make 1 more, a leftover 1 makes none
    kit.reagents = { { itemID = 2318, count = 2, name = "Light Leather" } }
    ITEM_COUNT[2318], kit.numAvail, inv.bank[2318] = 4, 2, 3
    draw()
    EXPECT(list():find("|cff3fc7ff[3]|r", 1, true) and can():find(", 3 with bank", 1, true), "two each: " .. list() .. " / " .. can())
    -- no bank part: never seen the bank, the game's count is not the bags'
    -- (something else limits it), on cooldown, another character's list
    inv.bankScanned = false
    EXPECT(TSF:BankCraftCount(kit, 2) == nil, "a bank PB never saw counted")
    inv.bankScanned = true
    EXPECT(TSF:BankCraftCount(kit, 1) == nil, "counted when the game's count is not the bags'")
    local keepCD = TSF.CooldownSuffix
    TSF.CooldownSuffix = function() return "\n|cffff8800On cooldown: ready in 3h|r" end
    EXPECT(TSF:BankCraftCount(kit, 2) == nil, "counted on cooldown")
    TSF.CooldownSuffix = keepCD
    st._viewCharKey = "Alt-Realm"
    EXPECT(TSF:BankCraftCount(kit, 2) == nil, "counted on another character's list")
    st._viewCharKey = nil
    kit.reagents[2] = { name = "No ID", count = 1 }
    EXPECT(TSF:BankCraftCount(kit, 2) == nil, "counted with a material that has no item ID")
    kit.reagents[2] = nil
    EXPECT(TSF:BankCraftCount(kit, 2) == 3, "the count back: " .. tostring(TSF:BankCraftCount(kit, 2)))
    -- a craft that makes 2: the items after each count
    -- (TBC Anniversary's data: Elemental Blasting Powder makes 4)
    local keepProf = st.profName
    st.profName = "Engineering"
    local hide = { name = "Elemental Blasting Powder", isKnown = true, numAvail = 3, itemID = 23781, spellID = 30303,
                   category = "Parts", reagents = { { itemID = 22574, count = 1, name = "Mote of Fire" } } }
    table.insert(st.recipes, 1, hide)
    st.selected = hide.name
    ITEM_COUNT[22574], inv.bank[22574] = 3, 2
    draw()
    EXPECT(can():find("Can make: 3 (12)|r|cff3fc7ff, 5 (20) with bank|r", 1, true), "makes 4: " .. can())
    table.remove(st.recipes, 1)
    st.profName = keepProf
    -- a recipe as the game lists it: Light Leather, 3 scraps each, the
    -- game's count 3
    local live
    for _, e in ipairs(st.recipes) do if e.name == "Light Leather" and e.isKnown then live = e end end
    EXPECT(live and live.reagents and live.reagents[1] and live.reagents[1].itemID == 2934, "the game's Light Leather has no material ID")
    ITEM_COUNT[2934], inv.bank[2934] = 9, 6
    EXPECT(TSF:BankCraftCount(live, live.numAvail) == 5, "the game's Light Leather with the bank: "
           .. tostring(TSF:BankCraftCount(live, live.numAvail)) .. " (game count " .. tostring(live.numAvail) .. ")")
    st.selected = kit.name
    table.remove(st.recipes, 1)
    inv.bank, inv.bankScanned, st.scrollOffset, st._viewCharKey, st.selected = keepBank, keepScanned, keepOff, keepView, keepSel
    ITEM_COUNT = nil
    TSF:UpdateListRows(); TSF:RefreshDetailPanel()
    CLOSE_TRADE()
end
U27()
print("  PASS " .. TAG .. "27 2.2.0: Can make counts your bank on TBC Anniversary: [4] [10], 'Can make: 4, 10 with bank', the bank alone, the items after each count; none where it would be wrong")

-- U28 2.2.0 (GitHub #13): on TBC Anniversary a click on a material made in
-- the open profession goes to its recipe and Back returns; one made by
-- another of your professions only says so (a click can't open it there)
local function U28()
    local TSF, DS, RDB = PB.TradeSkillFrame, PB.DataStore, PB.RecipeDB
    local st = TSF.state
    if TBC.open == "trade" then CLOSE_TRADE() end
    local pack = { "PB Jump Pack", "easy", 0, nil, nil,
        reagents = { { "Light Leather", 2, 2318 }, { "Copper Bar", 1, 2840 } } }
    table.insert(TBC.tradeRows, pack)
    OPEN_TRADE()
    local inv = DS:GetCharacter().inventory
    local keepBank, keepScanned = inv.bank, inv.bankScanned
    ITEM_COUNT = { [2318] = 4 }
    inv.bank, inv.bankScanned = { [2318] = 2 }, true
    local function lines(row)
        local out = {}
        rawset(GameTooltip, "AddLine", function(_, t) out[#out + 1] = tostring(t) end)
        rawset(GameTooltip, "Show", function() end)
        row:GetScript("OnEnter")(row)
        rawset(GameTooltip, "AddLine", nil); rawset(GameTooltip, "Show", nil)
        return table.concat(out, "\n")
    end
    local function click(row) row:GetScript("OnMouseUp")(row) end
    local function rowFor(itemID)
        for _, r in ipairs(TSF.reagentRows) do if r:IsShown() and r.itemID == itemID then return r end end
    end
    for _, r in ipairs(TSF.reagentRows) do
        rawset(r.hover, "Show", function(x) rawset(x, "_on", true) end)
        rawset(r.hover, "Hide", function(x) rawset(x, "_on", false) end)
    end
    local function back() TSF.detBack:GetScript("OnClick")(TSF.detBack) end
    local function pick(name)
        for idx, e in ipairs(st.recipes) do
            if not e.isHeader and e.name == name then
                st.scrollOffset = idx - 1
                TSF.listRows[1]:GetScript("OnClick")(TSF.listRows[1], "LeftButton")
                return st.selected == name
            end
        end
        return false
    end
    local function backTip()
        local out = {}
        rawset(GameTooltip, "SetText", function(_, t) out[#out + 1] = tostring(t) end)
        rawset(GameTooltip, "Show", function() end)
        TSF.detBack:GetScript("OnEnter")(TSF.detBack)
        rawset(GameTooltip, "SetText", nil); rawset(GameTooltip, "Show", nil)
        return table.concat(out, "\n")
    end
    EXPECT(TSF:SelectRecipeForView("PB Jump Pack", false), "no PB Jump Pack in the list")
    TSF.qtyBox:SetText("5")
    local t = lines(rowFor(2318))
    EXPECT(t:find("Click: go to Light Leather", 1, true) and t:find("Needs 6 crafted|cff3fc7ff, 4 with bank|r", 1, true), "hover:\n" .. t)
    click(rowFor(2318))
    EXPECT(st.selected == "Light Leather" and TSF.qtyBox:GetText() == "6", "jump: " .. tostring(st.selected))
    EXPECT(TSF.detBack:IsShown() and TSF.detBack:GetText() == "Back" and backTip() == "Back to PB Jump Pack", "no Back")
    local bp = rawget(TSF.detBack, "_lastPoint")
    EXPECT(bp and bp[1] == "TOPRIGHT" and bp[2] == TSF.shareBtn and bp[3] == "BOTTOMRIGHT" and bp[5] == -13
           and (rawget(TSF.detBack, "_size") or {})[1] == 56, "Back is not under Share")
    back()
    EXPECT(st.selected == "PB Jump Pack" and TSF.qtyBox:GetText() == "5", "Back: " .. tostring(st.selected))
    -- the bank covers it all
    inv.bank = { [2318] = 8 }
    t = lines(rowFor(2318))
    EXPECT(t:find("Needs 6 crafted|cff3fc7ff, none with bank|r", 1, true), "bank covers it:\n" .. t)
    inv.bank = { [2318] = 2 }
    -- a recipe you pick starts at 1; the window opened again too
    TSF.qtyBox:SetText("7")
    EXPECT(pick("Light Leather") and TSF.qtyBox:GetText() == "1", "a pick kept the quantity " .. tostring(TSF.qtyBox:GetText()))
    local keepRemember = PB.db.settings.rememberWindowState
    PB.db.settings.rememberWindowState = true
    TSF.qtyBox:SetText("8")
    CLOSE_TRADE()
    OPEN_TRADE()
    EXPECT(st.selected == "Light Leather" and TSF.qtyBox:GetText() == "1",
           "reopened on " .. tostring(st.selected) .. " with the quantity " .. tostring(TSF.qtyBox:GetText()))
    PB.db.settings.rememberWindowState = keepRemember
    for _, r in ipairs(TSF.reagentRows) do
        rawset(r.hover, "Show", function(x) rawset(x, "_on", true) end)
        rawset(r.hover, "Hide", function(x) rawset(x, "_on", false) end)
    end
    TSF:SelectRecipeForView("PB Jump Pack", false)
    -- Copper Bar from your Smelting: named, no click
    local me = DS:GetCharacter()
    local keepSmelt = me.professions.Smelting
    me.professions.Smelting = { skillLevel = 1, recipes = { ["Smelt Copper"] = {} } }
    local keepItr = RDB.itemToRecipe[2840]
    if not (keepItr and keepItr[1]) then RDB.itemToRecipe[2840] = { { recipeName = "Smelt Copper", profName = "Smelting" } } end
    t = lines(rowFor(2840))
    EXPECT(t:find("Made with Smelting: Smelt Copper", 1, true) and not t:find("Click", 1, true) and not rawget(rowFor(2840).hover, "_on"),
           "Copper Bar hover:\n" .. t)
    click(rowFor(2840))
    EXPECT(st.selected == "PB Jump Pack" and st.profName ~= "Smelting", "a click opened Smelting")
    RDB.itemToRecipe[2840] = keepItr
    me.professions.Smelting = keepSmelt
    inv.bank, inv.bankScanned = keepBank, keepScanned
    ITEM_COUNT = nil
    TSF._jumpStack = nil
    CLOSE_TRADE()
    for i, r in ipairs(TBC.tradeRows) do if r == pack then table.remove(TBC.tradeRows, i) break end end
end
U28()
print("  PASS " .. TAG .. "28 2.2.0 #13: on TBC Anniversary a material made in the open profession jumps with 'Needs N crafted' and Back under Share returns; a pick or a reopen starts at 1; one from another profession says 'Made with Smelting' and doesn't jump")

-- U29 2.2.0: the craft strip on TBC Anniversary, in both looks: shown from
-- the craft's first cast, the window rises above it (the Enchant button
-- too) and the list fits its rows; the main window shows it while parked;
-- gone at the end of the batch
local function U29()
    local UI, TSF, S = PB.UI, PB.TradeSkillFrame, PB.db.settings
    local st = TSF.state
    local keepArm, keepName = TSF.ArmCraftWatchdog, SPELL_NAMES[2881]
    TSF.ArmCraftWatchdog = function() end
    SPELL_NAMES[2881] = "Light Leather"   -- TBC Anniversary matches the craft by name
    local row = TBC.tradeRows[2]
    local keepAvail = row[3]
    row[3] = 10
    local function cast(ev) FIRE(ev or "UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", 2881) end
    local function y(frame) local p = rawget(frame, "_lastPoint"); return p and p[#p] end
    if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    if UI.frame:IsShown() then UI:Hide(); FLUSH() end
    if TBC.open == "trade" then CLOSE_TRADE() elseif TBC.open == "craft" then CLOSE_CRAFT() end
    TSF:StopCraftTracking()
    S.craftBarCast, S.craftBarBatch = true, true
    OPEN_TRADE()
    st.selected = "Light Leather"; TSF:UpdateCraftBar()
    TSF:DoCraftImmediate(5)
    EXPECT(TSF._craftingActive and not TSF.craftStrip:IsShown() and y(TSF.listPanel) == 30, "a strip before the first cast")
    CAST_INFO = { "Light Leather", "", 0, 999000, 1001000, true, nil, false, 2881 }
    cast("UNIT_SPELLCAST_START")
    EXPECT(TSF.craftStrip:IsShown() and TSF.craftStrip.cast:IsShown() and TSF.craftStrip.batch:IsShown()
           and y(TSF.listPanel) == 65 and y(TSF.craftBar) == 65 and y(TSF.detailFrame) == 125
           and y(TSF.enchantCraftBtn) == 117 and TSF:ListRows() == 18,
           "the window over the strip: list " .. tostring(y(TSF.listPanel)) .. ", rows " .. TSF:ListRows())
    -- TBC Anniversary's GetSpellInfo here gives no cast time: 1 s, plus 0.5
    TSF:PaintStrip(TSF.craftStrip)
    EXPECT(TSF.craftStrip.cast.text:GetText() == "Light Leather"
           and TSF.craftStrip.batch.text:GetText() == "Crafting 1 of 5, about 7s left",
           "the bars: " .. tostring(TSF.craftStrip.batch.text:GetText()))
    CAST_INFO = nil
    cast()
    TSF:PaintStrip(TSF.craftStrip)
    EXPECT(TSF.craftStrip.batch.text:GetText() == "Crafting 2 of 5, about 6s left", "after one: " .. tostring(TSF.craftStrip.batch.text:GetText()))
    -- parked on the Characters tab: the main window's strip
    TSF.navTabs[1]:GetScript("OnClick")(TSF.navTabs[1]); FLUSH()
    EXPECT(TSF._parked and TSF:MainStrip():IsShown() and y(UI.frame.tabs[1].content) == 45, "no strip in the main window")
    cast(); cast(); cast(); cast()
    EXPECT(not TSF._craftingActive and not TSF:MainStrip():IsShown() and not TSF.craftStrip:IsShown()
           and y(UI.frame.tabs[1].content) == 10, "the strip stayed after the batch")
    UI.backBtn:GetScript("OnClick")(UI.backBtn); FLUSH()
    EXPECT(TSF.frame:IsShown() and y(TSF.listPanel) == 30 and y(TSF.enchantCraftBtn) == 82 and TSF:ListRows() == 20, "the window after the batch")
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    if TBC.open == "trade" then CLOSE_TRADE() end
    row[3] = keepAvail
    SPELL_NAMES[2881] = keepName
    TSF.ArmCraftWatchdog = keepArm
end
U29()
print("  PASS " .. TAG .. "29 2.2.0: the craft strip on TBC Anniversary from the first cast: the window and the Enchant button rise, 18 rows, 'Crafting 2 of 5, about 6s left', the main window's strip while parked; gone after the batch")

-- U30 2.2.1 (Bran): on TBC Anniversary a 25 s cast (Runecloth Belt) kept
-- the strip only 10 s until 2.2.1. Each cast moves the watchdog to that
-- cast's end plus 10 s; a refused craft still stops at 10 s.
local function U30()
    local TSF, S = PB.TradeSkillFrame, PB.db.settings
    local st = TSF.state
    local keepName = SPELL_NAMES[2881]
    SPELL_NAMES[2881] = "Light Leather"   -- TBC Anniversary matches the craft by name
    local arms = {}
    local realArm = TSF.ArmCraftWatchdog
    TSF.ArmCraftWatchdog = function(self, sec)
        local keep = C_Timer.After
        C_Timer.After = function(d, fn) arms[#arms + 1] = { sec = d, fn = fn } end
        realArm(self, sec)
        C_Timer.After = keep
    end
    local row = TBC.tradeRows[2]
    local keepAvail = row[3]
    row[3] = 10
    local function cast(ev) FIRE(ev, "player", "Cast-guid", 2881) end
    local function last() return arms[#arms].sec end
    if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    if TBC.open == "trade" then CLOSE_TRADE() elseif TBC.open == "craft" then CLOSE_CRAFT() end
    TSF:StopCraftTracking()
    S.craftBarCast, S.craftBarBatch = true, true
    OPEN_TRADE()
    st.selected = "Light Leather"; TSF:UpdateCraftBar()
    TSF:DoCraftImmediate(2)
    EXPECT(last() == 10, "the watchdog at the click: " .. tostring(last()))
    local click = arms[#arms]
    CAST_INFO = { "Light Leather", "", 0, 1000000, 1025000, true, nil, false, 2881 }
    cast("UNIT_SPELLCAST_START")
    EXPECT(last() == 35, "the watchdog at the first cast: " .. tostring(last()))
    click.fn()   -- 10 s after the click, mid-cast
    EXPECT(TSF._craftingActive and TSF.craftStrip:IsShown(), "the strip went 10 s into the cast")
    cast("UNIT_SPELLCAST_SUCCEEDED")
    local between = arms[#arms]
    cast("UNIT_SPELLCAST_START")
    EXPECT(last() == 35, "the watchdog at the second cast: " .. tostring(last()))
    between.fn()
    EXPECT(TSF._craftingActive and TSF.craftStrip:IsShown(), "the strip went 10 s into the second cast")
    cast("UNIT_SPELLCAST_SUCCEEDED")
    EXPECT(not TSF._craftingActive and not TSF.craftStrip:IsShown(), "the strip after the batch")
    CAST_INFO = nil
    -- a craft the game refuses: stopped 10 s after the click
    TSF:DoCraftImmediate(2)
    EXPECT(last() == 10, "the watchdog for a refused craft: " .. tostring(last()))
    arms[#arms].fn()
    EXPECT(not TSF._craftingActive, "a refused craft still tracked")
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    if TBC.open == "trade" then CLOSE_TRADE() end
    row[3] = keepAvail
    SPELL_NAMES[2881] = keepName
    TSF.ArmCraftWatchdog = realArm
end
U30()
print("  PASS " .. TAG .. "30 2.2.1 (Bran): a 25 s cast keeps the strip past the 10-second watchdog on TBC Anniversary, every cast of the batch; a refused craft still stops at 10 s")

-- U31: 2.2.2 look picker on TBC Anniversary. Shown once at login, Match
-- the game pickable (Classic here); a pick that changes the look in use
-- reloads, the same look does not
do
    local Theme, S = PB.Theme, PB.db.settings
    EXPECT(#loginPopups == 1 and loginPopups[1] == "PROFBUDDY_PICK_LOOK",
           "login popups: " .. table.concat(loginPopups, ", "))
    local dlg = loginPicker
    EXPECT(dlg.button1 == "Classic" and dlg.button2 == "Modern" and dlg.button3 == "Match the game", "picker buttons")
    EXPECT(dlg.text:find("Match the game: the game's own look, Classic on TBC Anniversary.", 1, true), "picker text: " .. dlg.text)
    local disabled = false
    dlg.OnShow({ GetButton = function() return { Disable = function() disabled = true end } end })
    EXPECT(not disabled, "Match the game greyed on TBC Anniversary")
    local reloads = 0
    local keepReload = ReloadUI
    ReloadUI = function() reloads = reloads + 1 end
    dlg.OnButton3()
    EXPECT(S.lookAsked == 1 and S.windowStyle == "game", "Match the game not saved: " .. tostring(S.windowStyle))
    EXPECT(reloads == (LOOK == "classic" and 0 or 1), "Match the game over " .. LOOK .. ": " .. reloads .. " reloads")
    reloads = 0
    Theme._lookReloading = nil
    dlg[LOOK == "classic" and "OnButton1" or "OnButton2"]()
    EXPECT(reloads == 0 and S.windowStyle == LOOK, "the same look reloaded")
    dlg[LOOK == "classic" and "OnButton2" or "OnButton1"]()
    EXPECT(reloads == 1 and S.windowStyle ~= LOOK, "another look did not reload")
    ReloadUI = keepReload
    S.windowStyle, Theme._lookReloading = LOOK, nil
    EXPECT(Theme:Name() == LOOK, "the session look changed before the reload")
end
print("  PASS " .. TAG .. "31 2.2.2 look picker: once at login, Match the game pickable on TBC Anniversary (Classic), a new look reloads and the same look does not")

-- U32/C32 2.2.2: camp item tooltips are WoW: Forever only. TBC
-- Anniversary's data has no Camping recipes, so a "Camp Chair" tooltip gets
-- nothing even with a game that would answer.
do
    for prof, recipes in pairs(PB.RecipeDB.data) do
        for name, r in pairs(recipes) do
            EXPECT(r.category ~= "Camping", "a Camping recipe on TBC Anniversary: " .. prof .. " " .. name)
        end
    end
    local onUpdate = GameTooltip._h.OnUpdate
    EXPECT(type(onUpdate) == "function", "no GameTooltip OnUpdate hook")
    local lines, asked = {}, 0
    for i = 1, 5 do
        local fs = _G["GameTooltipTextLeft" .. i] or CreateFrame("Frame", "GameTooltipTextLeft" .. i)
        rawset(fs, "SetText", function(_, t) lines[i] = t end)
        rawset(fs, "GetText", function() return lines[i] end)
    end
    rawset(GameTooltip, "GetUnit", function() return nil end)
    rawset(GameTooltip, "GetItem", function() return nil end)
    rawset(GameTooltip, "NumLines", function() return #lines end)
    rawset(GameTooltip, "AddLine", function(_, t) lines[#lines + 1] = t end)
    C_Item = C_Item or {}
    C_Spell = C_Spell or {}
    local keepIS, keepIN, keepSD = C_Item.GetItemSpell, C_Item.GetItemNameByID, C_Spell.GetSpellDescription
    C_Item.GetItemSpell = function() asked = asked + 1; return "Use", 1307229 end
    C_Item.GetItemNameByID = function() asked = asked + 1; return "Camp Chair" end
    C_Spell.GetSpellDescription = function() asked = asked + 1; return "Assembles a camp chair." end
    lines = { "Camp Chair" }
    for _ = 1, 3 do onUpdate(GameTooltip, 1) end
    EXPECT(#lines == 1 and asked == 0, "Camp Chair on TBC Anniversary: " .. table.concat(lines, " / ") .. ", " .. asked .. " calls")
    C_Item.GetItemSpell, C_Item.GetItemNameByID, C_Spell.GetSpellDescription = keepIS, keepIN, keepSD
end
print("  PASS " .. TAG .. "32 2.2.2: no camp item tooltip line on TBC Anniversary (no Camping recipes)")

-- U33/C33 2.2.2 TEST-d: TBC Anniversary has no camping, so Settings does
-- not show "Camp item benefits on tooltips".
do
    EXPECT(PB.CampWorld == nil, "CampWorld loads on TBC Anniversary")
    TSF:OpenSettings("main")
    for _, cb in ipairs(TSF.settingsCheckboxes or {}) do
        EXPECT(cb.settingKey ~= "campBenefitTooltip", "the camp box shows on TBC Anniversary")
    end
end
print("  PASS " .. TAG .. "33 2.2.2: no Camp item benefits box in Settings on TBC Anniversary")

-- U34/C34 2.2.2 TEST-e: Sort: Rarity on TBC Anniversary, from the baked
-- table (Data/Rarity.lua) and the game's own for an item it lacks:
-- category headers kept, best first and then worst first, no rarity last
-- (Enchanting's enchants make no item), same rarity known first, then name.
do
    local st = TSF.state
    local R = PB.Rarity
    local n = 0
    for _ in pairs(R or {}) do n = n + 1 end
    EXPECT(R and R[1251] == 1 and R[4239] == 1 and R[29525] == 4 and n > 1900,
           "TBC Anniversary rarity table: " .. n .. " items")
    local function q(e)
        local id = e.itemID
        if not id then local d = PB.RecipeDB.data[st.profName] and PB.RecipeDB.data[st.profName][e.name]; id = d and d.itemID end
        if not id or id == 0 then return nil end
        local v = R[id]
        if v == nil then v = select(3, GetItemInfo(id)) end
        return type(v) == "number" and v or nil
    end
    local function check(asc, what)
        local heads, rows, kinds, seen, lastCat, prev, nilSeen, nilRows = 0, 0, 0, {}, nil, nil, false, 0
        for _, e in ipairs(st.recipes) do
            if e.isHeader then
                heads = heads + 1
                if e.headerType ~= "subcategory" then
                    EXPECT(not lastCat or lastCat < e.name, what .. ": category order " .. tostring(lastCat) .. " / " .. e.name)
                    lastCat = e.name
                end
                prev, nilSeen = nil, false
            else
                rows = rows + 1
                local qe = q(e)
                if qe and not seen[qe] then seen[qe] = true; kinds = kinds + 1 end
                if not qe then nilRows = nilRows + 1 end
                if prev then
                    local qp = q(prev)
                    EXPECT(not (nilSeen and qe), what .. ": " .. e.name .. " after a recipe with no rarity")
                    if qp and qe and qp ~= qe then
                        EXPECT((asc and qp > qe) or (not asc and qp < qe), what .. ": " .. prev.name .. " before " .. e.name)
                    elseif qp == qe then
                        if prev.isKnown ~= e.isKnown then
                            EXPECT(prev.isKnown, what .. ": missing " .. prev.name .. " before known " .. e.name)
                        else
                            EXPECT(prev.name < e.name, what .. ": name order " .. prev.name .. " / " .. e.name)
                        end
                    end
                end
                if not qe then nilSeen = true end
                prev = e
            end
        end
        EXPECT(heads > 1 and rows > 10 and kinds >= 2, what .. ": " .. heads .. " headers, " .. rows .. " rows, " .. kinds .. " rarities")
        return nilRows
    end
    local function pick()
        local dd, btn = TSF.sortDropdown, nil
        for _, b in ipairs(dd.optionBtns) do if b.value == "Rarity" then btn = b end end
        EXPECT(btn, "no Rarity in the Sort menu")
        btn:GetScript("OnClick")(btn)
        return dd, btn
    end

    if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    OPEN_TRADE()
    st.showTab, st.searchText, st.filterCat, st.filterDiff, st.collapsed = "all", "", "All", "All", {}
    st.sortBy, st.sortAsc = "Category", true
    TSF:RefreshRecipeList()
    local dd, btn = pick()
    EXPECT(st.sortBy == "Rarity" and st.sortAsc and dd.btnText:GetText() == "Sort: Rarity ^", "picking Rarity: " .. tostring(dd.btnText:GetText()))
    check(true, "Leatherworking best first")
    btn:GetScript("OnClick")(btn)
    EXPECT(not st.sortAsc and dd.btnText:GetText() == "Sort: Rarity v", "Rarity again: " .. tostring(dd.btnText:GetText()))
    check(false, "Leatherworking worst first")

    -- an item the table lacks: last until the game has it, then with its rarity
    st.sortAsc = true
    TSF:RefreshRecipeList()
    local epic
    for _, e in ipairs(st.recipes) do if not e.isHeader and q(e) == 4 then epic = e; break end end
    EXPECT(epic, "no Epic in the Leatherworking list")
    local eid = epic.itemID or PB.RecipeDB.data[st.profName][epic.name].itemID
    local keep = R[eid]
    R[eid] = nil
    TSF:RefreshRecipeList()
    local function after(name)
        for i, e in ipairs(st.recipes) do if not e.isHeader and e.name == name then return st.recipes[i + 1] end end
    end
    local nx = after(epic.name)
    EXPECT(not nx or nx.isHeader or not q(nx), epic.name .. " with no rarity is not last in its group")
    ITEM_NAMES[eid] = epic.name   -- the game now has it, as Common (the test client's)
    TSF:RefreshRecipeList()
    EXPECT(q(epic) == 1, "the game's rarity not read: " .. tostring(q(epic)))
    check(true, "the game's own rarity")
    ITEM_NAMES[eid], R[eid] = nil, keep

    -- Enchanting: enchants make no item, so they go last, both ways
    st.sortBy, st.sortAsc = "Category", true
    dd:SetValue("Sort: Category ^", "Category")
    TSF.frame:Hide(); FLUSH()
    CLOSE_TRADE()
    OPEN_CRAFT()
    st.showTab, st.searchText, st.filterCat, st.filterDiff, st.collapsed = "all", "", "All", "All", {}
    TSF:RefreshRecipeList()
    pick()
    local nils = check(true, "Enchanting best first")
    EXPECT(nils > 0, "no enchant in the Enchanting list")
    btn = nil
    for _, b in ipairs(dd.optionBtns) do if b.value == "Rarity" then btn = b end end
    btn:GetScript("OnClick")(btn)
    check(false, "Enchanting worst first")
    st.sortBy, st.sortAsc = "Category", true
    dd:SetValue("Sort: Category ^", "Category")
    TSF:RefreshRecipeList()
    TSF.frame:Hide(); FLUSH()
    CLOSE_CRAFT()
end
print("  PASS " .. TAG .. "34 2.2.2 TEST-e: Sort: Rarity on TBC Anniversary: category headers kept, best first then worst first, same rarity known first then by name, enchants last both ways; an item the table lacks is last until the game has it, then sorts by the game's rarity")

-- U35/C35 2.2.3 (Lucido): Skip vendor items on TBC Anniversary, from
-- Data/VendorPrices.lua: the checkbox left of the search box, the list's
-- count and the detail panel's line with the thread left out, the bank
-- count, nothing on a recipe without a vendor item, off as before
do
    if TBC.open ~= "trade" then OPEN_TRADE() end
    local TSF, DS = PB.TradeSkillFrame, PB.DataStore
    local st = TSF.state
    local S = PB.db.settings
    local inv = DS:GetCharacter().inventory
    local keepBank, keepScanned, keepOff, keepView, keepSel = inv.bank, inv.bankScanned, st.scrollOffset, st._viewCharKey, st.selected
    EXPECT(PB.VendorPrices and PB.VendorPrices[2320] and not PB.VendorPrices[2318], "TBC: Coarse Thread is not a vendor item, or Light Leather is")
    EXPECT(not S.skipVendorReagents, "TBC: on by default")
    ITEM_COUNT = {}
    inv.bank, inv.bankScanned = {}, true
    st._viewCharKey = nil
    local kit = { name = "PB Test Belt", isKnown = true, numAvail = 0, itemID = 4239, spellID = 3753,
                  category = "Belt", reagents = { { itemID = 2318, count = 2, name = "Light Leather" },
                                                  { itemID = 2320, count = 1, name = "Coarse Thread" } } }
    table.insert(st.recipes, 1, kit)
    st.scrollOffset, st.selected = 0, kit.name
    local row = TSF.listRows[1]
    local cb = TSF.skipVendorCB
    local function draw() TSF:UpdateListRows(); TSF:RefreshDetailPanel() end
    local function list() return row.rightText:GetText() or "" end
    local function can() return TSF.detCanMake:GetText() or "" end
    local function click(on) rawset(cb, "GetChecked", function() return on end); cb:GetScript("OnClick")(cb) end
    local p = rawget(cb, "_lastPoint")
    EXPECT(p and p[1] == "RIGHT" and p[2] == TSF.searchBox and p[3] == "LEFT" and cb:IsShown(),
           "TBC: the checkbox is not left of the search box")
    ITEM_COUNT[2318] = 10
    draw()
    EXPECT(not list():find("[", 1, true) and can() == "|cffff4444Can make: 0 (missing reagents)|r", "TBC off: " .. list() .. " / " .. can())
    click(true)
    EXPECT(S.skipVendorReagents == true and list():find("|cff00ff00[5]|r", 1, true)
           and can() == "|cff00ff00Can make: 5|r|cffa0a0a0 (vendor items skipped)|r", "TBC on: " .. list() .. " / " .. can())
    inv.bank[2318] = 4
    draw()
    EXPECT(list():find("|cff00ff00[5]|r |cff3fc7ff[7]|r", 1, true)
           and can() == "|cff00ff00Can make: 5|r|cff3fc7ff, 7 with bank|r|cffa0a0a0 (vendor items skipped)|r",
           "TBC bank: " .. list() .. " / " .. can())
    inv.bank[2318] = nil
    kit.reagents, kit.numAvail = { { itemID = 2318, count = 2, name = "Light Leather" } }, 5
    draw()
    EXPECT(can() == "|cff00ff00Can make: 5|r", "TBC no vendor item: " .. can())
    kit.reagents, kit.numAvail = { { itemID = 2318, count = 2, name = "Light Leather" }, { itemID = 2320, count = 1, name = "Coarse Thread" } }, 0
    click(false)
    EXPECT(S.skipVendorReagents == false and can() == "|cffff4444Can make: 0 (missing reagents)|r", "TBC off again: " .. can())
    table.remove(st.recipes, 1)
    inv.bank, inv.bankScanned, st.scrollOffset, st._viewCharKey, st.selected = keepBank, keepScanned, keepOff, keepView, keepSel
    ITEM_COUNT = nil
    TSF:UpdateListRows(); TSF:RefreshDetailPanel()
    TSF.frame:Hide(); FLUSH()
    CLOSE_TRADE()
end
print("  PASS " .. TAG .. "35 2.2.3: Skip vendor items on TBC Anniversary: left of the search box, off by default; on, Can make leaves Coarse Thread out in the list, the detail panel with (vendor items skipped) and the bank count; nothing on a recipe without a vendor item; off as before")

-- U36/C36 2.2.3 (m4ru 11-23): "Est." under the quantity box on TBC
-- Anniversary, at the batch bar's rate (no cast time here: 1 s plus 0.5),
-- hidden while the batch bar is on screen and back after the batch; and a
-- node's lines once per showing when PB cannot read its own lines back
do
    local TSF, S = PB.TradeSkillFrame, PB.db.settings
    local st = TSF.state
    local keepArm, keepName = TSF.ArmCraftWatchdog, SPELL_NAMES[2881]
    local keepCast, keepBatch = S.craftBarCast, S.craftBarBatch
    TSF.ArmCraftWatchdog = function() end
    SPELL_NAMES[2881] = "Light Leather"
    local row = TBC.tradeRows[2]
    local keepAvail = row[3]
    row[3] = 10
    if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    if TBC.open == "trade" then CLOSE_TRADE() elseif TBC.open == "craft" then CLOSE_CRAFT() end
    TSF:StopCraftTracking()
    S.craftBarCast, S.craftBarBatch = true, true
    OPEN_TRADE()
    st.selected = "Light Leather"; TSF:UpdateCraftBar()
    local est, box = TSF.craftEstimate, TSF.qtyBox
    local function qty(v) box:SetText(v); box:GetScript("OnTextChanged")(box, false) end
    local function txt() return est:IsShown() and est:GetText() or "<hidden>" end
    local pt = rawget(est, "_lastPoint")
    EXPECT(pt and pt[1] == "CENTER" and pt[2] == TSF.craftBar, "TBC: the estimate is not on the craft bar")
    EXPECT(txt() == "Est. 2s", "TBC first draw: " .. txt())
    qty("5");  EXPECT(txt() == "Est. 8s", "TBC 5 crafts: " .. txt())
    qty("60"); EXPECT(txt() == "Est. 1m 30s", "TBC 60 crafts: " .. txt())
    qty("");   EXPECT(txt() == "<hidden>", "TBC empty box: " .. txt())
    qty("5")
    TSF:DoCraftImmediate(5)
    EXPECT(TSF._craftingActive and not TSF.craftStrip:IsShown() and txt() == "Est. 8s", "TBC before the first cast: " .. txt())
    CAST_INFO = { "Light Leather", "", 0, 999000, 1001000, true, nil, false, 2881 }
    FIRE("UNIT_SPELLCAST_START", "player", "Cast-guid", 2881)
    EXPECT(TSF.craftStrip:IsShown() and TSF.craftStrip.batch:IsShown() and txt() == "<hidden>", "TBC batch bar on screen: " .. txt())
    CAST_INFO = nil
    for _ = 1, 5 do FIRE("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", 2881) end
    EXPECT(not TSF._craftingActive and not TSF.craftStrip:IsShown() and txt() == "Est. 2s", "TBC after the batch: " .. txt())
    TSF.frame:Hide(); FLUSH()
    CLOSE_TRADE()
    row[3] = keepAvail
    SPELL_NAMES[2881] = keepName
    TSF.ArmCraftWatchdog = keepArm
    S.craftBarCast, S.craftBarBatch = keepCast, keepBatch

    -- the node: every line after the name reads back as something else,
    -- so PB never finds the game's Requires line or its own lines
    local keepLoot, keepUnl, keepYield, keepSkill = S.gatherLootUnlearned, S.gatherShowUnlearned, S.gatherYieldTooltip, S.gatherSkillTooltip
    S.gatherLootUnlearned, S.gatherShowUnlearned, S.gatherYieldTooltip, S.gatherSkillTooltip = true, true, true, true
    local keepGather = PB.db.lastGather
    local lines = {}
    for i = 1, 40 do
        local fs = _G["GameTooltipTextLeft" .. i] or CreateFrame("Frame", "GameTooltipTextLeft" .. i)
        rawset(fs, "SetText", function(_, t) lines[i] = t end)
        rawset(fs, "GetText", function() return lines[i] and (i > 1 and "?" or lines[i]) end)
    end
    rawset(GameTooltip, "GetUnit", function() return nil end)
    rawset(GameTooltip, "GetItem", function() return nil end)
    rawset(GameTooltip, "NumLines", function() return #lines end)
    rawset(GameTooltip, "AddLine", function(_, t) lines[#lines + 1] = t end)
    rawset(GameTooltip, "AddDoubleLine", function(_, a) lines[#lines + 1] = a end)
    rawset(GameTooltip, "Show", function() end)
    local onUpdate = GameTooltip._h.OnUpdate
    lines = { "Copper Vein", "Requires Mining" }
    onUpdate(GameTooltip, 1)
    local n = #lines
    local found
    for i = 3, n do if lines[i]:find("Requires Mining (1)", 1, true) then found = true end end
    EXPECT(n >= 3 and found, "TBC Copper Vein: " .. table.concat(lines, " / "))
    for _ = 1, 200 do onUpdate(GameTooltip, 1) end
    EXPECT(#lines == n, "TBC node lines piled up: " .. #lines .. " vs " .. n)
    lines = { "Copper Vein", "Requires Mining" }
    for _ = 1, 50 do onUpdate(GameTooltip, 1) end
    EXPECT(#lines == n, "TBC node after a rebuild: " .. #lines .. " vs " .. n)
    for _, k in ipairs({ "GetUnit", "GetItem", "NumLines", "AddLine", "AddDoubleLine", "Show" }) do rawset(GameTooltip, k, nil) end
    for i = 1, 40 do
        local fs = _G["GameTooltipTextLeft" .. i]
        if fs then rawset(fs, "SetText", nil); rawset(fs, "GetText", nil) end
    end
    PB.db.lastGather = keepGather
    S.gatherLootUnlearned, S.gatherShowUnlearned, S.gatherYieldTooltip, S.gatherSkillTooltip = keepLoot, keepUnl, keepYield, keepSkill
end
print("  PASS " .. TAG .. "36 2.2.3: Est. under the quantity box on TBC Anniversary (2s, 8s, 1m 30s, none for an empty box); hidden while the batch bar is on screen, back after the batch; a node's lines once per showing when PB cannot read them back")

-- U37/C37 2.2.4 CD-A (m4ru 11-24): the baked cooldown table on TBC
-- Anniversary (Data/Cooldowns.lua, tools/cooldown_db.py): every entry a
-- recipe PB knows, seconds and a named shared timer or none. Anchors from
-- the game's spell tables.
do
    local C, G = PB.Cooldowns, PB.CooldownGroups
    EXPECT(type(C) == "table" and type(G) == "table", "no TBC cooldown table")
    local tocSrc = assert(io.open(PB_BASE .. "/ProfessionBuddy_TBC.toc")):read("*a")
    EXPECT(tocSrc:find("\nData/Cooldowns.lua", 1, true) and not tocSrc:find("\nData/Forever/Cooldowns.lua", 1, true),
           "TBC toc: cooldown table")
    local n = 0
    for sid, e in pairs(C) do
        n = n + 1
        EXPECT(PB.RecipeDB:GetRecipeBySpell(sid), "cooldown for spell " .. sid .. ", not a recipe")
        EXPECT(type(e[1]) == "number" and e[1] > 0 and (e[2] == nil or G[e[2]]),
               "cooldown entry for spell " .. sid)
    end
    EXPECT(n == 29, "TBC cooldown recipes: " .. n)
    -- every transmute 20h shared, the spheres 48h on their own shared
    -- timer, Primal Mooncloth 92h own
    EXPECT(C[11479][1] == 72000 and C[11479][2] == 310 and C[28566][2] == 310
           and C[28027][1] == 172800 and C[28027][2] == 1174 and C[28028][2] == 1174
           and C[26751][1] == 331200 and C[26751][2] == nil
           and G[310] == "Transmute - Alchemy" and G[1174] == "Enchanting", "TBC cooldown anchors")
end
print("  PASS " .. TAG .. "37 2.2.4 CD-A: TBC Anniversary's baked cooldown table loads from the TBC toc; 29 recipes, each a known recipe with seconds and a named shared timer or none (transmutes 20h shared, spheres 48h shared, Primal Mooncloth 92h)")

-- U38/C38 2.2.4 CD-D (m4ru 11-24/25): on TBC Anniversary a cooldown craft's
-- cast success starts the timer for every known recipe on its shared timer
-- at the cast's length: a transmute locks every transmute 20h (Iron to Gold
-- too), a sphere both spheres 48h; Primal Mooncloth only itself.
do
    local DS, SC, TSF = PB.DataStore, PB.Scanner, PB.TradeSkillFrame
    local me = DS:GetCharacter()
    local keepA, keepE, keepT = me.professions.Alchemy, me.professions.Enchanting, me.professions.Tailoring
    me.professions.Alchemy = { skillLevel = 375, maxSkill = 375, recipes = {
        ["Transmute: Primal Air to Fire"] = { spellID = 28566 },
        ["Transmute: Iron to Gold"]       = { spellID = 11479 },
        ["Transmute: Earthstorm Diamond"] = { spellID = 32765 },
    } }
    me.professions.Enchanting = { skillLevel = 375, maxSkill = 375, recipes = {
        ["Prismatic Sphere"] = { spellID = 28027 },
        ["Void Sphere"]      = { spellID = 28028 },
    } }
    me.professions.Tailoring = { skillLevel = 375, maxSkill = 375, recipes = {
        ["Primal Mooncloth"] = { spellID = 26751 },
        ["Spellcloth"]       = { spellID = 31373 },
    } }
    local function ready(p, n) return me.professions[p].recipes[n].cooldownReadyAt end
    local keepRefresh, keepFrame, keepList = TSF.RefreshDetailPanel, TSF.frame, TSF.UpdateListRows
    local refreshed, listed = 0, 0
    TSF.RefreshDetailPanel = function() refreshed = refreshed + 1 end
    TSF.UpdateListRows = function() listed = listed + 1 end
    TSF.frame = { IsShown = function() return true end }

    local t = time()
    FIRE("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", 11479)
    for _, n in ipairs({ "Transmute: Primal Air to Fire", "Transmute: Iron to Gold", "Transmute: Earthstorm Diamond" }) do
        local r = ready("Alchemy", n)
        EXPECT(r and r >= t + 72000 and r <= time() + 72000, "CD-D: " .. n .. " " .. tostring(r))
    end
    EXPECT(not ready("Enchanting", "Prismatic Sphere") and not ready("Tailoring", "Primal Mooncloth"),
           "CD-D: a transmute set another shared timer")
    FIRE("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", 28028)
    EXPECT(ready("Enchanting", "Prismatic Sphere") and ready("Enchanting", "Prismatic Sphere") >= t + 172800
           and ready("Enchanting", "Void Sphere") == ready("Enchanting", "Prismatic Sphere"),
           "CD-D: Void Sphere did not lock both spheres")
    FIRE("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", 26751)
    EXPECT(ready("Tailoring", "Primal Mooncloth") and ready("Tailoring", "Primal Mooncloth") >= t + 331200
           and not ready("Tailoring", "Spellcloth"), "CD-D: Primal Mooncloth is its own timer")
    EXPECT(refreshed == 3 and listed == 3, "CD-D: detail panel refreshed " .. refreshed .. ", list redrawn " .. listed)

    TSF.RefreshDetailPanel, TSF.frame, TSF.UpdateListRows = keepRefresh, keepFrame, keepList
    me.professions.Alchemy, me.professions.Enchanting, me.professions.Tailoring = keepA, keepE, keepT
end
print("  PASS " .. TAG .. "38 2.2.4 CD-D: TBC Anniversary cast success: Iron to Gold locks every known transmute 20h, Void Sphere both spheres 48h, Primal Mooncloth only itself 92h; the open list and detail panel refresh")

-- U39/C39 2.2.4 (m4ru 11-25): the Enchanting (Craft API) scan reads each
-- sphere's cooldown with GetCraftCooldown, as Blizzard's CraftFrame does,
-- so opening Enchanting keeps a sphere's ready time instead of dropping it.
do
    local DS = PB.DataStore
    local keepRows, keepCraft = TBC.craftRows, TBC.craft
    TBC.craft = { "Enchanting", 375, 375 }
    TBC.craftRows = {
        { "Prismatic Sphere", "optimal", 0, cooldown = 90000 },
        { "Void Sphere",      "optimal", 0, cooldown = 90000 },
        { "Enchant Bracer - Minor Health", "trivial", 1 },
    }
    local t = time()
    OPEN_CRAFT()
    local rec = DS:GetCharacter().professions.Enchanting.recipes
    for _, n in ipairs({ "Prismatic Sphere", "Void Sphere" }) do
        local r = rec[n] and rec[n].cooldownReadyAt
        EXPECT(r and r >= t + 90000 and r <= time() + 90000, "craft scan cooldown: " .. n .. " " .. tostring(r))
    end
    EXPECT(rec["Enchant Bracer - Minor Health"] and not rec["Enchant Bracer - Minor Health"].cooldownReadyAt,
           "craft scan: a recipe with no cooldown got one")
    -- ready again: the next scan clears it
    TBC.craftRows[1].cooldown, TBC.craftRows[2].cooldown = nil, nil
    FIRE("CRAFT_UPDATE"); FLUSH()
    rec = DS:GetCharacter().professions.Enchanting.recipes
    EXPECT(not rec["Prismatic Sphere"].cooldownReadyAt, "craft scan: a ready sphere kept its old time")
    CLOSE_CRAFT()
    TBC.craftRows, TBC.craft = keepRows, keepCraft
    OPEN_CRAFT(); CLOSE_CRAFT()
end
print("  PASS " .. TAG .. "39 2.2.4: TBC Anniversary Enchanting scan reads sphere cooldowns with GetCraftCooldown and clears them when ready")

-- U40/C40 2.2.4 CD-B (m4ru 11-25): on TBC Anniversary a sphere off
-- cooldown says "Cooldown ready" in green under Can make; on cooldown its
-- Can make is red and its list row ends with a pocket watch, the name
-- stopping short of it; the Can make lines start at the left edge.
do
    if TBC.open ~= "trade" then OPEN_TRADE() end
    local TSF, DS = PB.TradeSkillFrame, PB.DataStore
    local st = TSF.state
    local keepOff, keepView, keepSel = st.scrollOffset, st._viewCharKey, st.selected
    st._viewCharKey = nil
    EXPECT(PB.Cooldowns[28027], "Prismatic Sphere is not a cooldown recipe")
    local prof = DS:GetProfession(PB:PlayerKey(), st.profName)
    local sphere = { name = "Prismatic Sphere", isKnown = true, numAvail = 2, itemID = 22459, spellID = 28027, reagents = {} }
    prof.recipes[sphere.name] = { spellID = 28027 }
    table.insert(st.recipes, 1, sphere)
    st.scrollOffset, st.selected = 0, sphere.name
    local row = TSF.listRows[1]
    local WATCH = " |TInterface\\Icons\\INV_Misc_PocketWatch_01:14:14|t"
    local READY = "\n|cff00ff00Cooldown ready|r"
    local function draw() TSF:UpdateListRows(); TSF:RefreshDetailPanel() end
    local list = function() return row.rightText:GetText() or "" end
    local can = function() return TSF.detCanMake:GetText() or "" end
    draw()
    EXPECT(can():find("^|cff00ff00Can make: 2") and can():sub(-#READY) == READY and not list():find("PocketWatch", 1, true),
           "ready: " .. can() .. " / " .. list())
    prof.recipes[sphere.name].cooldownReadyAt = time() + 30 * 3600
    draw()
    EXPECT(can():find("^|cffff4444Can make: 2") and can():find("\n|cffff8800On cooldown: ready in 1d 6h|r", 1, true)
           and not can():find("Cooldown ready", 1, true), "on cooldown: " .. can())
    EXPECT(list():sub(-#WATCH) == WATCH, "on cooldown: no watch at the end of the list row " .. list())
    local p = rawget(row.nameText, "_lastPoint")
    EXPECT(p and p[1] == "RIGHT" and p[2] == row.rightText, "the name does not stop short of the watch")
    EXPECT(TSF.detCanMake:GetJustifyH() == "LEFT", "Can make is not left aligned")
    -- the counts and watch end 8 px in on Classic (4 px off its scroll bar)
    local rp, gap = rawget(row.rightText, "_lastPoint"), LOOK == "classic" and -8 or -4
    EXPECT(rp and rp[1] == "RIGHT" and rp[2] == gap and rp[3] == 0,
           "list counts not " .. gap .. " px in for the " .. LOOK .. " look: " .. tostring(rp and rp[2]))
    table.remove(st.recipes, 1)
    prof.recipes[sphere.name] = nil
    st.scrollOffset, st._viewCharKey, st.selected = keepOff, keepView, keepSel
    draw()
end
print("  PASS " .. TAG .. "40 2.2.4 CD-B: TBC Anniversary sphere: Cooldown ready in green off cooldown; on cooldown a red Can make, the orange line, and a pocket watch at the end of its list row with the name stopping short of it, 8 px in on Classic; Can make left aligned")

-- U41/C41 2.2.4 enchant target (rokartm's request): Forever only. TBC
-- Anniversary's DoCraft takes no target, so no slot is built, no target
-- event is registered, and an enchant still goes through the secure button.
do
    EXPECT(not PB.Source.ENCHANT_TARGET, "TBC Anniversary claims enchant targets")
    EXPECT(rawget(TSF, "enchantSlot") == nil and rawget(TSF, "enchantLabel") == nil, "TBC Anniversary built the enchant target slot")
    EXPECT(not REGISTERED["REPLACE_TRADESKILL_ENCHANT"], "TBC Anniversary registered the replace prompt event")
    EXPECT(TSF:CraftOnEnchantTarget({ name = "x", gameIndex = 1 }) == false, "TBC Anniversary took the enchant target path")
end
print("  PASS " .. TAG .. "41 2.2.4 enchant target: none on TBC Anniversary; no slot, no replace prompt event, and Craft never takes the target path")

-- U42/C42 2.2.5 window layering (Kluga) on TBC Anniversary: both windows
-- and the panels beside them sit on the normal layer and are toplevel;
-- Keep ProfessionBuddy on top moves them to HIGH and back. The main
-- window holds secure buttons here, so a change in combat waits.
do
    if TBC.open ~= "trade" then OPEN_TRADE() end
    local TSF, UI, OP, S = PB.TradeSkillFrame, PB.UI, PB.OrdersPanel, PB.db.settings
    local keepTop, keepICL = S.keepOnTop, InCombatLockdown
    S.keepOnTop = false
    OP:BuildFindPanel(); OP:BuildHistoryPanel()
    local wins = { main = UI.frame, profession = TSF.frame, calculator = TSF.calcPanel,
                   findCrafter = OP.findFrame, orderHistory = OP.histFrame,
                   itemInfo = _G.ProfBuddyDetailTooltip }
    local function all(strata)
        for name, f in pairs(wins) do
            EXPECT(f and f:GetFrameStrata() == strata, name .. " is on " .. tostring(f and f:GetFrameStrata()) .. ", not " .. strata)
            EXPECT(name == "itemInfo" or f:IsToplevel(), name .. " is not toplevel")
        end
    end
    all("MEDIUM")
    -- a click in the profession window raises the calculator beside it
    -- too, the profession window last (2.2.5 TEST-2); the older focus
    -- call works where GetMouseFoci is missing
    TSF.frame:Show(); TSF.calcPanel:Show()
    local order = {}
    for _, f in ipairs({ TSF.frame, TSF.calcPanel }) do
        rawset(f, "Raise", function(s) order[#order + 1] = s == TSF.frame and "profession" or "calculator" end)
    end
    local keepFoci, keepFocus = GetMouseFoci, GetMouseFocus
    GetMouseFoci = nil; REMOVED.GetMouseFoci = true
    GetMouseFocus = function() return CreateFrame("Button", nil, TSF.frame) end
    FIRE("GLOBAL_MOUSE_DOWN")
    EXPECT(table.concat(order, ",") == "calculator,profession", "a click in the profession window raised " .. table.concat(order, ","))
    -- a frame the game locks to addons: no error, nothing raised
    order = {}
    GetMouseFocus = FORBIDDEN_FRAME
    FIRE("GLOBAL_MOUSE_DOWN")
    EXPECT(#order == 0, "a click on a locked frame raised a PB window")
    REMOVED.GetMouseFoci = nil; GetMouseFoci, GetMouseFocus = keepFoci, keepFocus
    for _, f in ipairs({ TSF.frame, TSF.calcPanel }) do rawset(f, "Raise", nil) end
    TSF.calcPanel:Hide()
    local cb = TSF.onTopCB
    local function tick(v) rawset(cb, "GetChecked", function() return v end); cb:GetScript("OnClick")(cb) end
    tick(true); all("HIGH")
    tick(false); all("MEDIUM")
    InCombatLockdown = function() return true end
    tick(true); all("MEDIUM")
    InCombatLockdown = keepICL
    FIRE("PLAYER_REGEN_ENABLED"); FLUSH()
    all("HIGH")
    tick(false)
    rawset(cb, "GetChecked", nil)
    S.keepOnTop = keepTop
end
print("  PASS " .. TAG .. "42 2.2.5 window layering on TBC Anniversary: both windows, the Material Calculator, Find a Crafter, Order history and the Item info box on the normal layer, toplevel; a click in the profession window raises the calculator too; Keep ProfessionBuddy on top moves them to HIGH and back; in combat it waits for combat to end")

-- U43/C43 2.2.5 recipe indent (Avo's mockup) on TBC Anniversary, in both
-- looks: 14 px under a category, 28 under a subcategory, none without
-- headers (Name sort)
do
    if TBC.open ~= "trade" then OPEN_TRADE() end
    local TSF = PB.TradeSkillFrame
    local st = TSF.state
    local keepSort, keepOff, keepRecipes = st.sortBy, st.scrollOffset, st.recipes
    local head = { isHeader = true, headerType = "category", headerKey = "PB Test", name = "PB Test", count = 3 }
    local plain = { name = "PB Plain", isKnown = true, icon = 111, category = "PB Test", reagents = {} }
    local sub = { name = "PB Sub", isKnown = true, icon = 112, category = "PB Test", subcategory = "PB Sub", reagents = {} }
    local bare = { name = "PB Bare", isKnown = true, category = "PB Test", reagents = {} }
    local function leftOf(self, ...) if (...) == "LEFT" then rawset(self, "_left", { ... }) end end
    local keepNamePt = TSF.listRows[4].nameText.SetPoint
    for i = 2, 4 do
        rawset(TSF.listRows[i].icon, "SetPoint", leftOf)
        rawset(TSF.listRows[i].nameText, "SetPoint", function(self, ...) leftOf(self, ...); return keepNamePt(self, ...) end)
    end
    local function x(row, part) local p = rawget(row[part], "_left"); return p and p[2] end
    local function check(grouped, why)
        st.recipes, st.scrollOffset = { head, plain, sub, bare }, 0
        TSF:UpdateListRows()
        local r = TSF.listRows
        local a, b = grouped and 14 or 0, grouped and 28 or 0
        EXPECT(x(r[2], "icon") == 2 + a, why .. ": a recipe's icon at " .. tostring(x(r[2], "icon")) .. ", not " .. (2 + a))
        EXPECT(x(r[3], "icon") == 2 + b, why .. ": a subcategory recipe's icon at " .. tostring(x(r[3], "icon")) .. ", not " .. (2 + b))
        EXPECT(x(r[4], "nameText") == 4 + a, why .. ": a recipe with no icon at " .. tostring(x(r[4], "nameText")) .. ", not " .. (4 + a))
    end
    st.sortBy = "Category"; TSF:RefreshRecipeList()
    EXPECT(TSF._listGrouped == true, "Category sort is not grouped")
    check(true, "Category")
    st.sortBy = "Name"; TSF:RefreshRecipeList()
    EXPECT(TSF._listGrouped == false, "Name sort is grouped")
    check(false, "Name")
    for i = 2, 4 do rawset(TSF.listRows[i].icon, "SetPoint", nil); rawset(TSF.listRows[i].nameText, "SetPoint", nil) end
    st.sortBy = keepSort; TSF:RefreshRecipeList()
    st.scrollOffset = keepOff
end
print("  PASS " .. TAG .. "43 2.2.5 recipe indent on TBC Anniversary: a recipe's icon 14 px in under its category and 28 under a subcategory, a recipe with no icon the same; Name sort has no headers and no indent")

-- U44/C44 2.2.6 Cooldowns tab on TBC Anniversary, in both looks: the
-- 6th tab and its bottom tab, /pb cooldowns, a sphere timer and a
-- transmute timer each one row, the +/- on a heading (Blizzard's button
-- in Classic), and a row click opening the recipe
do
    local CDP, UI, TSF = PB.CooldownsPanel, PB.UI, PB.TradeSkillFrame
    local me = PB:PlayerKey()
    local mine = PB.db.characters[me].professions
    local keepEnch, keepAlch, keepTime = mine.Enchanting, mine.Alchemy, time
    local now = 100000
    time = function() return now end
    mine.Enchanting = { recipes = {
        ["Prismatic Sphere"] = { spellID = 28027, cooldownReadyAt = now + 86400 + 2 * 3600 },
        ["Void Sphere"] = { spellID = 28028, cooldownReadyAt = now + 86400 + 2 * 3600 } } }
    mine.Alchemy = { recipes = {
        ["Transmute: Air to Fire"] = { spellID = 17559 },
        ["Transmute: Iron to Gold"] = { spellID = 11479 } } }
    PB.db.cooldownsCollapsed = nil
    EXPECT(UI.frame.tabs[6] and UI.frame.tabs[6].name == "cooldowns", "Cooldowns is not the 6th tab")
    EXPECT(TSF.navTabs[6]:GetText() == "Cooldowns", "the profession window's 6th tab is " .. tostring(TSF.navTabs[6]:GetText()))
    SlashCmdList.PROFBUDDY("cooldowns"); FLUSH()
    EXPECT(UI.frame:IsShown() and UI.frame.tabs[UI.activeTab].name == "cooldowns", "/pb cooldowns did not open the tab")
    CDP.whoFilter, CDP.showFilter, CDP.sortKey, CDP.sortAsc = "Everyone", "All", "cooldown", true
    CDP:Refresh()
    local out = {}
    for _, l in ipairs(CDP.list) do
        if l.group and l.group.key == me then out[#out + 1] = "G"
        elseif l.entry and l.entry.key == me then out[#out + 1] = l.entry.label .. "=" .. l.entry.left end
    end
    EXPECT(table.concat(out, ", ") == "G, Transmutes (2)=0, Spheres (2)=" .. (86400 + 2 * 3600),
           "your rows: " .. table.concat(out, ", "))
    local head, row
    for i, r in ipairs(CDP.rows) do
        if r._line and r._line.group and r._line.group.key == me then head = r end
        if r._line and r._line.entry and r._line.entry.label == "Spheres (2)" then row = r end
    end
    local minus = LOOK == "classic" and "UI-MinusButton-Up" or "- "
    EXPECT(head and head.headText:GetText():find(minus, 1, true),
           "your heading: " .. tostring(head and head.headText:GetText()))
    EXPECT(row.cdText:GetText() == "1d 2h" and row.profText:GetText() == "Enchanting", "Spheres: " .. tostring(row.cdText:GetText()))
    local keepOpen, opened = TSF.OpenRecipeFor, nil
    TSF.OpenRecipeFor = function(_, ...) opened = { ... } end
    row:GetScript("OnClick")(row)
    EXPECT(opened and opened[2] == "Enchanting" and opened[3] == "Prismatic Sphere" and opened[4] == false,
           "the Spheres row opened " .. tostring(opened and opened[3]))
    TSF.OpenRecipeFor = keepOpen
    head:GetScript("OnClick")(head)
    local plus = LOOK == "classic" and "UI-PlusButton-Up" or "+ "
    EXPECT(head.headText:GetText():find(plus, 1, true) and PB.db.cooldownsCollapsed[PB:NormKey(me)] == true,
           "collapsed heading: " .. tostring(head.headText:GetText()))
    head:GetScript("OnClick")(head)
    UI:Hide(); FLUSH()
    time = keepTime
    mine.Enchanting, mine.Alchemy, PB.db.cooldownsCollapsed = keepEnch, keepAlch, nil
end
print("  PASS " .. TAG .. "44 2.2.6 Cooldowns tab on TBC Anniversary: the 6th tab and its bottom tab, /pb cooldowns, Spheres (2) and Transmutes (2) as one row each, the heading's +/- in this look, a row click opening the recipe, a collapse saved")

-- U45/C45 2.2.6 Cooldowns tab B on TBC Anniversary, in both looks: a
-- friend on another realm and an old guildmate, the Synced column and
-- the gray rows, the setting in Settings, and right-click Whisper to
-- Name-Realm (a same-realm name goes short)
do
    local CDP, UI, TSF, GP, Comm = PB.CooldownsPanel, PB.UI, PB.TradeSkillFrame, PB.GuildPanel, PB.Comm
    local me = PB:PlayerKey()
    local realm = me:match("%-(.*)$")
    local FRIEND, GUILD = "Palcd-Otherrealm", "Gildcd-" .. realm
    local chars = PB.db.characters
    local keepContacts, keepTime = PB.db.contacts, time
    local keepIsGuild, keepGuildOn = Comm.IsGuildMember, Comm.GuildOnline
    local keepTell, keepCFU = rawget(_G, "ChatFrame_SendTell"), rawget(_G, "ChatFrameUtil")
    local now = 1000000
    time = function() return now end
    chars[FRIEND] = { isRemote = true, class = "PALADIN", recipesSync = now - 3 * 3600,
        professions = { Enchanting = { recipes = {
            ["Prismatic Sphere"] = { isKnown = true, spellID = 28027, cooldownReadyAt = now + 5 * 3600 } } } } }
    chars[GUILD] = { isRemote = true, class = "MAGE", recipesSync = now - 8 * 86400,
        professions = { Tailoring = { recipes = { ["Primal Mooncloth"] = { isKnown = true, spellID = 26751 } } } } }
    PB.db.contacts = { [FRIEND] = { trusted = true, autoSync = false, lastSync = now } }
    Comm.IsGuildMember = function(_, k) return PB:SameKey(k, GUILD) end
    Comm.GuildOnline = function(_, k) return true end
    SlashCmdList.PROFBUDDY("cooldowns"); FLUSH()
    CDP.whoFilter, CDP.showFilter, CDP.sortKey, CDP.sortAsc = "Everyone", "All", "cooldown", true
    CDP:Refresh()
    -- 2.2.6 B2: friends and guildmates start collapsed; Expand all opens them
    EXPECT(CDP.allBtn and CDP.allBtn:GetText() == "Expand all", "the button: " .. tostring(CDP.allBtn and CDP.allBtn:GetText()))
    CDP.allBtn:GetScript("OnClick")(CDP.allBtn)
    EXPECT(CDP.allBtn:GetText() == "Collapse all", "after Expand all: " .. tostring(CDP.allBtn:GetText()))
    local fr, gr
    for _, r in ipairs(CDP.rows) do
        local e = r._line and r._line.entry
        if e and e.key == FRIEND then fr = r end
        if e and e.key == GUILD then gr = r end
    end
    EXPECT(fr and fr.nameText:GetText() == "Spheres (1)" and fr.cdText:GetText() == "5h 0m"
           and fr.syncText:GetText() == "|cffb3b3b33h ago|r", "the friend's row: " .. tostring(fr and fr.syncText:GetText()))
    EXPECT(gr and gr.cdText:GetText() == "|cff808080Ready|r" and gr.syncText:GetText() == "|cff8080808d ago|r",
           "the old guildmate's row: " .. tostring(gr and gr.cdText:GetText()))
    TSF:OpenSettings("main")
    EXPECT(TSF.cooldownStaleDD and TSF.cooldownStaleDD.selectedValue == "3 days", "Settings has no Cooldowns turn gray after")
    TSF:CloseSettings()
    SlashCmdList.PROFBUDDY("cooldowns"); FLUSH()
    -- Whisper: another realm keeps it, ours goes short
    EXPECT(Comm:WhisperName(FRIEND) == "Palcd-Otherrealm" and Comm:WhisperName(GUILD) == "Gildcd", "WhisperName")
    local told = {}
    ChatFrameUtil = { SendTell = function(n) told[#told + 1] = n end }
    fr:GetScript("OnClick")(fr, "RightButton")
    local m = GP._memberMenu
    EXPECT(m and m:IsShown() and m.buttons[1]:IsEnabled(), "the friend's menu")
    m.buttons[1]:GetScript("OnClick")(m.buttons[1])
    gr:GetScript("OnClick")(gr, "RightButton")
    m.buttons[1]:GetScript("OnClick")(m.buttons[1])
    EXPECT(told[1] == "Palcd-Otherrealm" and told[2] == "Gildcd", "Whisper: " .. tostring(told[1]) .. ", " .. tostring(told[2]))
    UI:Hide(); FLUSH()
    time = keepTime
    Comm.IsGuildMember, Comm.GuildOnline = keepIsGuild, keepGuildOn
    ChatFrameUtil, ChatFrame_SendTell = keepCFU, keepTell
    chars[FRIEND], chars[GUILD] = nil, nil
    PB.db.contacts = keepContacts
end
print("  PASS " .. TAG .. "45 2.2.6 Cooldowns tab B on TBC Anniversary: a friend's Spheres row and Synced, an old guildmate gray, the old-data setting in Settings, right-click Whisper to Name-Realm for another realm and the short name for ours; B2: friends and guildmates start collapsed and Expand all opens them")

-- U46/C46 2.2.7 C: the Salt Shaker on TBC Anniversary, in both looks: read
-- with C_Container.GetItemCooldown on BAG_UPDATE_COOLDOWN, a row under
-- Leatherworking with its time, its use starting 71 hours, no click
;(function()
    local CDP, UI, TSF, SC = PB.CooldownsPanel, PB.UI, PB.TradeSkillFrame, PB.Scanner
    local me = PB:PlayerKey()
    local char = PB.db.characters[me]
    local keepProfs, keepInv, keepTime, keepGetTime = char.professions, char.inventory, time, GetTime
    local now, clock = 3000000, 8000
    time = function() return now end
    GetTime = function() return clock end
    char.professions = { Leatherworking = { recipes = { ["Light Armor Kit"] = { spellID = 2152 } } } }
    char.inventory = { bags = { [15846] = 1 }, bank = {}, bankScanned = true }
    char.saltShakerReadyAt = nil
    PB.db.cooldownsCollapsed = nil
    -- used an hour ago: 70 hours left
    ITEM_COOLDOWN = { [15846] = { clock - 3600, 255600 } }
    FIRE("BAG_UPDATE_COOLDOWN")
    EXPECT(char.saltShakerReadyAt == now + 70 * 3600, "the read: " .. tostring(char.saltShakerReadyAt))
    SlashCmdList.PROFBUDDY("cooldowns"); FLUSH()
    CDP.whoFilter, CDP.showFilter, CDP.sortKey, CDP.sortAsc = "Everyone", "All", "cooldown", true
    CDP:Refresh()
    local row
    for _, r in ipairs(CDP.rows) do
        -- (a hidden row keeps the line it showed last)
        if r:IsShown() and r._line and r._line.entry and r._line.entry.shaker then row = r end
    end
    EXPECT(row and row:IsShown() and row.cdText:GetText() == "2d 22h" and row.profText:GetText() == "Leatherworking",
           "the Shaker row: " .. tostring(row and row.cdText:GetText()))
    local keepOpen, opened = TSF.OpenRecipeFor, nil
    TSF.OpenRecipeFor = function() opened = true end
    row:GetScript("OnClick")(row)
    EXPECT(not opened, "a Shaker row click opened a recipe")
    TSF.OpenRecipeFor = keepOpen
    -- its use: 71 hours from now, the row repainted
    ITEM_COOLDOWN = {}
    FIRE("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", 19566)
    EXPECT(char.saltShakerReadyAt == now + 255600 and row.cdText:GetText() == "2d 23h",
           "after its use: " .. tostring(row.cdText:GetText()))
    UI:Hide(); FLUSH()
    time, GetTime = keepTime, keepGetTime
    char.professions, char.inventory, char.saltShakerReadyAt = keepProfs, keepInv, nil
    PB.db.cooldownsCollapsed = nil
end)()
print("  PASS " .. TAG .. "46 2.2.7 Salt Shaker on TBC Anniversary: read with C_Container.GetItemCooldown on BAG_UPDATE_COOLDOWN, 70 hours left as 2d 22h under Leatherworking, its use starting 71 hours, no click")

-- U47/C47 2.2.7 D on TBC Anniversary, in both looks: the Show menu, Export
-- to calendar greyed with Ready and working with All, and F: 375, TBC's top
-- skill, where a profession's max is missing
;(function()
    local CDP, UI, TSF, CP, Comm = PB.CooldownsPanel, PB.UI, PB.TradeSkillFrame, PB.CharacterPanel, PB.Comm
    local me = PB:PlayerKey()
    local char = PB.db.characters[me]
    local keepProfs, keepInv, keepShaker, keepTime = char.professions, char.inventory, char.saltShakerReadyAt, time
    local now = 1700000000
    time = function() return now end
    char.professions = {
        Alchemy = { recipes = { ["Transmute: Iron to Gold"] = { spellID = 11479 } } },
        Enchanting = { recipes = { ["Prismatic Sphere"] = { spellID = 28027, cooldownReadyAt = now + 3600 } } },
        Leatherworking = { recipes = { ["Light Armor Kit"] = { spellID = 2152 } } } }
    char.inventory = { bags = { [15846] = 1 }, bank = {}, bankScanned = true }
    char.saltShakerReadyAt = nil
    PB.db.cooldownsCollapsed = nil
    SlashCmdList.PROFBUDDY("cooldowns"); FLUSH()
    CDP.whoFilter, CDP.sortKey, CDP.sortAsc = "Everyone", "cooldown", true
    CDP:Refresh()
    local opts = {}
    for _, b in ipairs(CDP.showDD.optionBtns) do if b:IsShown() then opts[#opts + 1] = b.value end end
    EXPECT(table.concat(opts, ",") == "All,Ready,On cooldown,Unknown" and CDP.showDD.btnText:GetText() == "Show: All",
           "the Show menu: " .. table.concat(opts, ","))
    local function pick(v)
        for _, b in ipairs(CDP.showDD.optionBtns) do if b.value == v then b:GetScript("OnClick")(b) end end
        CDP:Refresh()
    end
    local function labels()
        local t = {}
        for _, l in ipairs(CDP.list) do if l.entry then t[#t + 1] = l.entry.label end end
        return table.concat(t, ",")
    end
    pick("Ready")
    EXPECT(labels() == "Transmutes (1)" and not CDP.calBtn:IsEnabled(), "Ready: " .. labels())
    pick("On cooldown")
    EXPECT(labels() == "Spheres (1)" and CDP.calBtn:IsEnabled(), "On cooldown: " .. labels())
    pick("Unknown")
    EXPECT(labels() == "Salt Shaker" and not CDP.calBtn:IsEnabled(), "Unknown: " .. labels())
    pick("All")
    EXPECT(#CDP.list == 4 and labels():find("Transmutes (1)", 1, true) and labels():find("Spheres (1)", 1, true) and labels():find("Salt Shaker", 1, true) and CDP.calBtn:IsEnabled(), "All: " .. labels())
    local keepBox, box = PB.ShowCopyBox, nil
    PB.ShowCopyBox = function(_, title, _, text) box = { title = title, text = text } end
    CDP.calBtn:GetScript("OnClick")(CDP.calBtn)
    PB.ShowCopyBox = keepBox
    local _, n = (box and box.text or ""):gsub("BEGIN:VEVENT", "")
    EXPECT(box and n == 1 and box.text:find("DTSTART:" .. date("!%Y%m%dT%H%M%SZ", now + 3600), 1, true),
           "the calendar: " .. tostring(box and box.text))
    UI:Hide(); FLUSH()
    -- F: 375 where the max is missing
    EXPECT(PB:SkillCap() == 375, "TBC's skill cap: " .. tostring(PB:SkillCap()))
    local tip = {}
    rawset(GameTooltip, "_lines", tip)
    CP:ShowProfessionTooltip(UIParent, me, "Leatherworking", { skillLevel = 12, recipes = {} })
    rawset(GameTooltip, "_lines", nil)
    EXPECT(table.concat(tip, "\n"):find("Skill: 12 / 375", 1, true), "the Character tab tooltip: " .. table.concat(tip, "\n"))
    char.professions = { Leatherworking = { skillLevel = 12, recipes = {} } }
    TSF:OpenWithCharacter(me, "Leatherworking"); FLUSH()
    EXPECT(TSF.skillBarText:GetText():find("Leatherworking 12/375$"), "the skill bar: " .. tostring(TSF.skillBarText:GetText()))
    TSF:Hide(); FLUSH()
    local hello = Comm:BuildHelloPayload()
    EXPECT(hello.professions.Leatherworking and hello.professions.Leatherworking.maxSkill == 375, "our HELLO's max")
    time = keepTime
    char.professions, char.inventory, char.saltShakerReadyAt = keepProfs, keepInv, keepShaker
    PB.db.cooldownsCollapsed = nil
    CDP.showFilter = "All"
end)()
print("  PASS " .. TAG .. "47 2.2.7 D on TBC Anniversary: the Show menu (All, Ready, On cooldown, Unknown), Export to calendar greyed with Ready and Unknown and one event with All; F: 375 where a max is missing on the Character tab tooltip, the skill bar and our HELLO")

-- U48/C48 2.2.7 G on TBC Anniversary, in both looks: a cooldown-ready
-- alert as a chat line, the ready check sound, the message on screen
-- through RaidNotice_AddMessage on RaidWarningFrame, and the pop-up with
-- Open Cooldowns clicked as the game clicks; the Settings rows
;(function()
    local CDP, TSF = PB.CooldownsPanel, PB.TradeSkillFrame
    local me = PB:PlayerKey()
    local char, s = PB.db.characters[me], PB.db.settings
    local keep = { profs = char.professions, time = time, alerted = PB.db.cooldownAlerted, sound = PlaySound,
                   show = StaticPopup_Show, hide = StaticPopup_Hide, dialogs = StaticPopupDialogs,
                   rn = rawget(_G, "RaidNotice_AddMessage"), rwf = rawget(_G, "RaidWarningFrame"),
                   rwu = rawget(_G, "RaidWarningUtil") }
    local keepS = {}
    for _, k in ipairs({ "cooldownAlertFor", "cooldownAlertChat", "cooldownAlertSound", "cooldownAlertOnScreen",
                         "cooldownAlertSummary" }) do keepS[k] = s[k] end
    -- a click as Blizzard_StaticPopup's StaticPopup_OnClick makes it (TBC
    -- Anniversary the same as Forever): true when the pop-up closes
    local function CLICK(D, index)
        if D.selectCallbackByIndex then
            local f = index == 1 and (D.OnAccept or D.OnButton1) or (D.OnCancel or D.OnButton2)
            if not f then return false end
            return not f(nil, nil, "clicked")
        end
        local f = index == 1 and (D.OnAccept or D.OnButton1) or D.OnCancel
        if f then return not f(nil, nil, "clicked") end
        return true
    end
    local now = 1700000000
    time = function() return now end
    local sounds, popups, screen = {}, {}, {}
    PlaySound = function(id) sounds[#sounds + 1] = id end
    StaticPopupDialogs = {}
    StaticPopup_Show = function(which, text) popups[#popups + 1] = text end
    StaticPopup_Hide = function() end
    local RWF = {}
    rawset(_G, "RaidWarningFrame", RWF)
    rawset(_G, "RaidWarningUtil", {})   -- no AddMessage: TBC Anniversary's way
    rawset(_G, "RaidNotice_AddMessage", function(f, text, c)
        screen[#screen + 1] = (f == RWF and "RWF:" or "?:") .. text .. (c and c.r == 1 and "" or " (color)")
    end)
    s.cooldownAlertFor, s.cooldownAlertChat, s.cooldownAlertSound = "alts", true, true
    s.cooldownAlertOnScreen, s.cooldownAlertSummary = "message", true
    char.professions = { Enchanting = { recipes = { ["Prismatic Sphere"] = { spellID = 28027, cooldownReadyAt = now + 60 } } } }
    PB.db.cooldownAlerted, CDP.alertsChecked = nil, nil
    CDP:CheckAlerts()
    now = now + 61
    for i = #PRINTS, 1, -1 do PRINTS[i] = nil end
    CDP:CheckAlerts()
    EXPECT(PRINTED("Spheres (1) is ready (" .. PB:ShortName(me) .. ")."), "the chat line")
    EXPECT(#sounds == 1 and sounds[1] == SOUNDKIT.READY_CHECK, "the ready check sound")
    EXPECT(#screen == 1 and screen[1] == "RWF:Spheres (1) is ready (" .. PB:ShortName(me) .. ").", "the screen: " .. tostring(screen[1]))
    EXPECT(#popups == 0, "a pop-up with On screen: Message")
    -- On screen: Pop-up box: the pop-up and no screen line
    s.cooldownAlertOnScreen = "popup"
    char.professions.Enchanting.recipes["Prismatic Sphere"].cooldownReadyAt = now + 60
    now = now + 61
    screen = {}
    CDP:CheckAlerts()
    local D = StaticPopupDialogs.PROFBUDDY_COOLDOWNS_READY
    EXPECT(#screen == 0 and #popups == 1 and popups[1]:find("Spheres (1) (", 1, true) and D and D.button2 == "Open Cooldowns", "the pop-up")
    EXPECT(CLICK(D, 1) and not PB.UI.frame:IsShown(), "Okay did not just close the pop-up")
    D.OnHide()
    EXPECT(CLICK(D, 2), "Open Cooldowns did not close the pop-up"); FLUSH()
    EXPECT(PB.UI.frame:IsShown() and PB.UI.frame.tabs[PB.UI.activeTab].name == "cooldowns", "Open Cooldowns")
    D.OnHide()
    PB.UI:Hide(); FLUSH()
    SlashCmdList.PROFBUDDY("config"); FLUSH()
    EXPECT(TSF.cooldownAlertForDD and TSF.cooldownAlertForDD.btnText:GetText() == "You and alts"
        and TSF.cooldownAlertChatCB and TSF.cooldownAlertSoundCB and TSF.cooldownAlertSummaryCB
        and TSF.cooldownAlertOnScreenDD and TSF.cooldownAlertOnScreenDD.btnText:GetText():find("Pop-up box", 1, true)
        and not TSF.cooldownAlertScreenCB and not TSF.cooldownAlertPopupCB, "the Settings rows")
    TSF:Hide(); FLUSH()
    time, PlaySound, StaticPopup_Show, StaticPopup_Hide, StaticPopupDialogs = keep.time, keep.sound, keep.show, keep.hide, keep.dialogs
    rawset(_G, "RaidNotice_AddMessage", keep.rn); rawset(_G, "RaidWarningFrame", keep.rwf); rawset(_G, "RaidWarningUtil", keep.rwu)
    char.professions, PB.db.cooldownAlerted = keep.profs, keep.alerted
    for k, v in pairs(keepS) do s[k] = v end
    CDP.popupLines, CDP.popupWaiting = nil, nil
end)()
print("  PASS " .. TAG .. "48 2.2.7 G on TBC Anniversary: a cooldown-ready alert as a chat line, the ready check sound, On screen: Message through RaidNotice_AddMessage on RaidWarningFrame, or Pop-up box, its Okay closing it and Open Cooldowns opening the tab, clicked as the game clicks; the Settings rows")

-- 49 (2.2.8): on TBC Anniversary, the Cooldowns and Shuffle tabs keep
-- their filters and sort per character across a reload; Settings has
-- Reset window layout under the Keep box, with a Yes/No pop-up, and Yes
-- puts this character's windows in the middle and the tabs on their
-- start filters at once, another character's kept ones untouched.
;(function()
    local UI, S = PB.UI, PB.db.settings
    local CDP, SP, GP = PB.CooldownsPanel, PB.ShufflePanel, PB.GuildPanel
    local me = PB:PlayerKey()
    local keepKeep, keepRemember = S.keepWindowState, S.rememberWindowState
    S.keepWindowState, S.rememberWindowState = true, true
    -- the Guild tab built from what it kept, on a spare frame (the tab
    -- itself was built in 2): its box and checks show them. The panel's
    -- fields go back after.
    local snap = {}
    for k, v in pairs(GP) do snap[k] = v end
    PB.db.windows = PB.db.windows or {}
    PB.db.windows[me] = PB.db.windows[me] or {}
    PB.db.windows[me].tabs = { guild = { searchText = "mar", filterOnlineOnly = true, filterFavOnly = true, sortKey = "name", sortAsc = false } }
    for _, t in ipairs(UI._tabFilters) do if t.mod == GP then t.loaded = nil end end
    local checked = {}
    local keepCreate = CreateFrame
    CreateFrame = function(kind, ...)
        local f = keepCreate(kind, ...)
        if kind == "CheckButton" then rawset(f, "SetChecked", function(b, v) checked[b] = v and true or false end) end
        return f
    end
    local okBuild, errBuild = pcall(GP.CreateContent, GP, keepCreate("Frame", nil, UIParent))
    CreateFrame = keepCreate
    EXPECT(okBuild, "the Guild tab build: " .. tostring(errBuild))
    EXPECT(GP.searchText == "mar" and GP.searchBox:GetText() == "mar" and GP.sortKey == "name" and GP.sortAsc == false,
           "the Guild tab was not built with its kept search and sort")
    EXPECT(checked[GP.onlineCheck] == true and checked[GP.favCheck] == true, "the Guild checks do not show what was kept")
    for k in pairs(GP) do GP[k] = nil end
    for k, v in pairs(snap) do GP[k] = v end
    for _, t in ipairs(UI._tabFilters) do if t.mod == GP then for _, k in ipairs(t.keys) do GP[k] = t.defaults[k] end end end
    GP:SyncFilterWidgets()
    PB.db.windows[me].tabs = nil
    UI:Show(); FLUSH()
    for _, name in ipairs({ "cooldowns", "shuffle" }) do
        for i, t in ipairs(UI.frame.tabs) do if t.name == name then UI:SelectTab(i); FLUSH() end end
    end
    EXPECT(CDP.parent and SP.parent, "a tab was not built")
    CDP.whoFilter, CDP.showFilter = "Everyone", "On cooldown"
    CDP:SetSort("recipe")
    SP.whoFilter, SP.vendorOnly = "You and alts", true
    SP:SetSort("cost")
    FIRE("PLAYER_LOGOUT")
    local T = PB.db.windows[me] and PB.db.windows[me].tabs
    EXPECT(T and T.cooldowns.whoFilter == "Everyone" and T.cooldowns.showFilter == "On cooldown" and T.cooldowns.sortKey == "recipe"
           and T.shuffle.whoFilter == "You and alts" and T.shuffle.vendorOnly == true and T.shuffle.sortKey == "cost",
           "filters not kept at logout")
    -- a new session
    for _, t in ipairs(UI._tabFilters) do
        t.loaded = nil
        for _, k in ipairs(t.keys) do t.mod[k] = t.defaults[k] end
    end
    UI:LoadTabFilters(CDP); CDP:SyncFilterWidgets()
    UI:LoadTabFilters(SP); SP:SyncFilterWidgets()
    EXPECT(CDP.whoFilter == "Everyone" and CDP.showFilter == "On cooldown" and CDP.whoDD.selectedValue == "Everyone"
           and CDP.showDD.selectedValue == "On cooldown" and SP.whoFilter == "You and alts" and SP.vendorOnly == true,
           "filters not back after a reload")
    UI:Hide(); FLUSH()
    -- Reset window layout, in Settings
    local OTHER = "Otherchar-" .. (me:match("%-(.*)$") or "")
    PB.db.windows[OTHER] = { tabs = { cooldowns = { whoFilter = "Guild" } } }
    PB.db.windows[me].pos = { profession = { x = 300, y = 900 } }
    SlashCmdList.PROFBUDDY("config"); FLUSH()
    local btn = TSF.layoutResetBtn
    EXPECT(btn and btn:GetText() == "Reset window layout" and btn:GetParent() == TSF.keepCB:GetParent(), "no Reset window layout button")
    local bp, kp = rawget(btn, "_lastPoint"), rawget(TSF.keepCB, "_lastPoint")
    EXPECT(bp and kp and bp[#bp] < kp[#kp], "the button is not under the Keep box")
    local keepDialogs, keepShow, shown = StaticPopupDialogs, StaticPopup_Show, nil
    StaticPopupDialogs, StaticPopup_Show = {}, function(n) shown = n end
    btn:GetScript("OnEnter")(btn); btn:GetScript("OnLeave")(btn)
    btn:GetScript("OnClick")(btn)
    local D = StaticPopupDialogs.PROFBUDDY_CONFIRM_LAYOUT_RESET
    EXPECT(shown == "PROFBUDDY_CONFIRM_LAYOUT_RESET" and D and D.button1 == YES and D.button2 == NO, "no Yes/No pop-up")
    D.OnAccept()
    StaticPopupDialogs, StaticPopup_Show = keepDialogs, keepShow
    EXPECT(PB.db.windows[me] == nil and PB.db.windows[OTHER].tabs.cooldowns.whoFilter == "Guild", "the wrong kept data went")
    local lp = rawget(TSF.frame, "_lastPoint")
    EXPECT(lp and lp[1] == "CENTER" and TSF.frame:IsShown(), "the profession window is not in the middle")
    EXPECT(CDP.whoFilter == "You, alts and favorites" and CDP.whoDD.selectedValue == "You, alts and favorites"
           and CDP.showFilter == "All" and CDP.sortKey == "cooldown" and SP.whoFilter == "Everyone" and not SP.vendorOnly
           and SP.whoDD.selectedValue == "Everyone" and GP.searchText == "" and GP.searchBox:GetText() == "",
           "the tabs are not on their start filters")
    TSF:Hide(); FLUSH()
    PB.db.windows[OTHER] = nil
    S.keepWindowState, S.rememberWindowState = keepKeep, keepRemember
end)()
print("  PASS " .. TAG .. "49 2.2.8 on TBC Anniversary: the Guild tab built with its kept search, sort and checks; the Cooldowns and Shuffle filters and sort kept across a reload per character; Reset window layout under the Keep box, a Yes/No pop-up, the window in the middle and the tabs on their start filters, another character's untouched")

-- 50 (2.2.8 TEST-B): on TBC Anniversary, the Guild Board filter text is
-- kept per character across a reload, and Reset window layout clears it.
;(function()
    local UI, S, OP = PB.UI, PB.db.settings, PB.OrdersPanel
    local me = PB:PlayerKey()
    local keepKeep, keepRemember, keepG = S.keepWindowState, S.rememberWindowState, IsInGuild
    S.keepWindowState, S.rememberWindowState = true, true
    IsInGuild = function() return true end
    if not OP.boardFilterBox then OP:Toggle(); FLUSH() end
    local box = OP.boardFilterBox
    EXPECT(box and OP.boardCtx, "the Guild Board was not built")
    box:SetText("silk"); box:GetScript("OnTextChanged")(box)
    FIRE("PLAYER_LOGOUT")
    EXPECT(PB.db.windows[me].tabs.orders.boardFilter == "silk", "the board filter not kept at logout")
    -- a reload: start value, then the kept one in the box
    for _, t in ipairs(UI._tabFilters) do
        t.loaded = nil
        for _, k in ipairs(t.keys) do t.mod[k] = t.defaults[k] end
    end
    box:SetText("")
    UI:LoadTabFilters(OP); OP:SyncFilterWidgets()
    EXPECT(OP.boardFilter == "silk" and box:GetText() == "silk" and OP.boardCtx.filter == "silk", "the board filter not back after a reload")
    UI:ResetWindowLayout()
    EXPECT(OP.boardFilter == "" and box:GetText() == "" and OP.boardCtx.filter == "", "the reset left the board filter")
    S.keepWindowState, S.rememberWindowState, IsInGuild = keepKeep, keepRemember, keepG
    if UI.frame:IsShown() then UI:Hide(); FLUSH() end
end)()
print("  PASS " .. TAG .. "50 2.2.8 TEST-B on TBC Anniversary: the Guild Board filter text kept across a reload per character, cleared by Reset window layout")

-- 51 (2.2.9 TEST-B): the Materials filter on TBC Anniversary, a trade skill
-- (Leatherworking) and the Craft API (Enchanting): counts from saved bags,
-- bank and alts on this realm only, in Source's spot on Known only.
;(function()
    local st = TSF.state
    local chars = PB.db.characters
    local me = PB:PlayerKey()
    local function close()
        if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide() end
        FLUSH()
        if TBC.open == "trade" then CLOSE_TRADE() elseif TBC.open == "craft" then CLOSE_CRAFT() end
    end
    local function opt(dd, v)
        for _, o in ipairs(dd.optionBtns) do if o.value == v then o:GetScript("OnClick")(o); return end end
        error("no option " .. v)
    end
    local function view(v)
        for _, o in ipairs(TSF.viewDropdown.optionBtns) do
            if o.value:match("^" .. v) then o:GetScript("OnClick")(o); return end
        end
        error("no view " .. v)
    end
    local function names()
        local t = {}
        for _, r in ipairs(st.recipes) do if not r.isHeader then t[#t + 1] = r.name end end
        table.sort(t)
        return table.concat(t, ",")
    end
    local keepMine = chars[me].inventory
    -- Ruined Leather Scraps 2934 (Light Leather needs 3), Strange Dust 10940
    chars[me].inventory = { bags = { [2934] = 2 }, bank = { [2934] = 1 } }
    chars["Nearalt-Realm"] = { faction = "Alliance", inventory = { bags = {}, bank = { [10940] = 1 } } }
    chars["Faralt-OtherRealm"] = { faction = "Alliance", inventory = { bags = { [10940] = 5 }, bank = {} } }
    chars["Hordealt-Realm"] = { faction = "Horde", inventory = { bags = { [10940] = 5 }, bank = {} } }
    chars["Pal-Realm"] = { isRemote = true, faction = "Alliance", inventory = { bags = { [10940] = 5 }, bank = {} } }

    close(); OPEN_TRADE()
    st.searchText = ""
    view("Known")
    local MD = TSF.materialsDropdown
    EXPECT(MD and MD:IsShown() and not TSF.sourceDropdown:IsShown(), "Known: Materials not in place of Source")
    local lp, sp = rawget(MD, "_lastPoint"), rawget(TSF.sourceDropdown, "_lastPoint")
    EXPECT(lp and sp and lp[2] == sp[2] and lp[4] == sp[4] and lp[5] == sp[5], "Materials not in Source's spot")
    view("Missing")
    EXPECT(not MD:IsShown() and TSF.sourceDropdown:IsShown(), "Missing showed Materials")
    view("Known")
    EXPECT(names() == "Handstitched Leather Boots,Light Leather", "Leatherworking to start: " .. names())
    opt(MD, "Bags")
    EXPECT(names() == "", "Bags, 2 scraps of 3: " .. names())
    opt(MD, "Bags + bank")
    -- the Boots' row has no materials, so PB cannot confirm them
    EXPECT(names() == "Light Leather", "Bags + bank: " .. names())
    opt(MD, "All")
    close()

    OPEN_CRAFT()
    view("Known")
    EXPECT(st.isCraftWindow and names() == "Enchant Bracer - Minor Health", "Enchanting to start: " .. names())
    opt(MD, "Bags + bank")
    EXPECT(names() == "", "Bags + bank counted dust: " .. names())
    opt(MD, "Bags + bank + alts")
    EXPECT(names() == "Enchant Bracer - Minor Health", "the alt's banked dust not counted: " .. names())
    -- without the same-realm alt: another realm's alt, a Horde alt and a friend do not count
    chars["Nearalt-Realm"] = nil
    TSF:RefreshRecipeList()
    EXPECT(names() == "", "another realm, faction or a friend counted: " .. names())
    opt(MD, "All")
    close()

    chars[me].inventory = keepMine
    chars["Faralt-OtherRealm"], chars["Hordealt-Realm"], chars["Pal-Realm"] = nil, nil, nil
end)()
print("  PASS " .. TAG .. "51 2.2.9 TEST-B on TBC Anniversary: the Materials filter in Source's spot on Known only; Leatherworking from bags, then bags and bank, a row with no materials left out; Enchanting (the Craft API) from a same-realm alt's bank, never another realm's alt, a Horde alt or a friend")

-- 52 (2.2.9 TEST-C): on TBC Anniversary the game keeps real colors at a
-- cap, so only the hint is new: "train the next rank" after a known,
-- colored recipe's Difficulty at a cap below 375, never at 375. Materials
-- and View drop one font size only when the label does not fit.
;(function()
    local st = TSF.state
    if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide() end
    FLUSH()
    if TBC.open == "trade" then CLOSE_TRADE() elseif TBC.open == "craft" then CLOSE_CRAFT() end
    OPEN_TRADE()
    st.searchText, st.showTab = "", "known"
    TSF:RefreshRecipeList()
    local rec
    for _, r in ipairs(st.recipes) do if not rec and not r.isHeader and r.isKnown then rec = r end end
    EXPECT(rec, "no known recipe")
    local keepDiff, keepSkill, keepMax = rec.difficulty, st.skillLevel, st.maxSkill
    rec.difficulty = "optimal"
    local said
    rawset(TSF.detDiff, "SetText", function(_, t) said = t end)
    local hint = "(train the next rank to gain skill)"
    st.selected = rec.name
    st.skillLevel, st.maxSkill = 150, 150
    TSF:RefreshDetailPanel()
    EXPECT(said and said:find("Difficulty: Orange", 1, true) and said:find(hint, 1, true), "no hint at 150/150: " .. tostring(said))
    st.skillLevel, st.maxSkill = 375, 375
    TSF:RefreshDetailPanel()
    EXPECT(said and not said:find(hint, 1, true), "hint at 375/375: " .. tostring(said))
    st.skillLevel, st.maxSkill = 149, 150
    TSF:RefreshDetailPanel()
    EXPECT(said and not said:find(hint, 1, true), "hint below the cap: " .. tostring(said))
    rec.difficulty = "trivial"
    st.skillLevel, st.maxSkill = 150, 150
    TSF:RefreshDetailPanel()
    EXPECT(said and not said:find(hint, 1, true), "hint on a grey recipe: " .. tostring(said))
    rawset(TSF.detDiff, "SetText", nil)
    rec.difficulty, st.skillLevel, st.maxSkill = keepDiff, keepSkill, keepMax

    local MD, VD = TSF.materialsDropdown, TSF.viewDropdown
    local mw, vw = rawget(MD, "_size")[1], rawget(VD, "_size")[1]
    local sw = rawget(TSF.sortDropdown, "_size")[1]
    EXPECT(mw == 151 and vw == 160 and sw == 119, "widths " .. mw .. " " .. vw .. " " .. sw)
    rawset(GameFontNormalSmall, "GetFont", function() return "Fonts\\FRIZQT__.TTF", 10, "" end)
    local function fit(dd, label, w)
        local size
        rawset(dd.btnText, "SetFont", function(_, _, s) size = s end)
        rawset(dd.btnText, "GetUnboundedStringWidth", function() return w end)
        dd:SetValue(label)
        rawset(dd.btnText, "SetFont", nil); rawset(dd.btnText, "GetUnboundedStringWidth", nil)
        return size
    end
    EXPECT(fit(MD, "Bags + bank + alts", 140) == 9, "Materials did not shrink")
    EXPECT(fit(MD, "Bags", 75) == 10, "Materials shrank when it fit")
    EXPECT(fit(VD, "Learnable now (888)", 125) == nil, "View changed its font")
    rawset(GameFontNormalSmall, "GetFont", nil)
    MD:SetValue("All"); VD:SetValue("Known")
    st.selected = nil
    TSF.frame:Hide(); FLUSH(); CLOSE_TRADE()
end)()
print("  PASS " .. TAG .. "52 2.2.9 TEST-C on TBC Anniversary: the train-the-next-rank hint on a known colored recipe at 150/150, never at 375/375, below the cap or on a grey recipe; Materials drops one font size only when the label does not fit, View never; Sort 119, Materials 151, View 160 wide")

-- 53 (2.2.9 TEST-D): favorites and Show totals on TBC Anniversary. The
-- detail panel's star puts a recipe in a Favorites group at the top, once;
-- Show totals under the price line totals it for Can make, or for the
-- Craft box when that is above 1 and below Can make.
;(function()
    local st = TSF.state
    local P = PB.Prices
    local function plain(t)
        return ((t or ""):gsub("|T[^|]*|t", function(icon)
            return icon:find("GoldIcon") and "g" or icon:find("SilverIcon") and "s" or "c"
        end):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    end
    if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide() end
    FLUSH()
    if TBC.open == "trade" then CLOSE_TRADE() elseif TBC.open == "craft" then CLOSE_CRAFT() end
    local keepS = { S.showPrices, S.priceAuctionator, S.priceVendorSell, S.priceBetterSale, S.showPriceTotals }
    S.showPrices, S.priceAuctionator, S.priceVendorSell, S.priceBetterSale = true, true, true, false
    Auctionator = { API = { v1 = {
        GetAuctionPriceByItemID = function(_, id) return ({ [2934] = 10, [2318] = 50 })[id] end,
        GetAuctionAgeByItemID = function() return 0 end,
    } } }
    OPEN_TRADE()
    st.searchText, st.showTab, st.sortBy, st.collapsed = "", "all", "Category", {}
    TSF:RefreshRecipeList()

    -- favorites
    local favs = PB:FavoriteRecipes()
    st.selected = "Light Leather"
    local rec = TSF:GetSelectedRecipe()
    EXPECT(rec, "no Light Leather")
    TSF:RefreshDetailPanel()
    TSF.favBtn:GetScript("OnClick")(TSF.favBtn)
    EXPECT(PB:IsFavoriteRecipe(rec.spellID, st.profName, rec.name), "TBC: the star did not save")
    local n = 0
    for _, e in ipairs(st.recipes) do if e.name == "Light Leather" then n = n + 1 end end
    EXPECT(st.recipes[1].name == "Favorites" and st.recipes[2].name == "Light Leather" and n == 1,
           "TBC: no Favorites group: " .. tostring(st.recipes[1].name))
    TSF.favBtn:GetScript("OnClick")(TSF.favBtn)
    EXPECT(next(favs) == nil and st.recipes[1].name ~= "Favorites", "TBC: unstar")

    -- Show totals
    local keepKnown = rec.isKnown
    rec.isKnown = true
    local cb, line, box = TSF.detTotalsCB, TSF.detTotals, TSF.qtyBox
    -- a pick sets the Craft box to 1 (ResetQtyOnPick); st.selected does not
    box:SetText("1")
    TSF:RefreshDetailPanel()
    local r = TSF.detPriceHover.result
    EXPECT(r and cb:IsShown() and not line:IsShown(), "TBC: off")
    rawset(cb, "GetChecked", function() return true end); cb:GetScript("OnClick")(cb)
    local function want(k)
        return "Total for " .. k .. " crafts: Cost " .. plain(P:Money(r.cost * k)) .. ", Auction " .. plain(P:Money(r.sell * k))
            .. ", vendor " .. plain(P:Money(r.vendorSell * k)) .. ", Profit " .. plain(P:SignedMoney(r.profit * k))
    end
    -- the Can make the panel shows (the fixture's bags decide it)
    local k = TSF._detAvail
    EXPECT(k and k >= 3, "TBC Can make: " .. tostring(k))
    EXPECT(S.showPriceTotals == true and line:IsShown() and plain(line:GetText()) == want(k),
           "TBC x " .. k .. ": " .. plain(line:GetText()) .. " / " .. want(k))
    box:SetText("2"); box:GetScript("OnTextChanged")(box)
    EXPECT(plain(line:GetText()) == want(2), "TBC box 2: " .. plain(line:GetText()))
    box:SetText("1"); box:GetScript("OnTextChanged")(box)
    EXPECT(plain(line:GetText()) == want(k), "TBC box 1: " .. plain(line:GetText()))
    rawset(cb, "GetChecked", function() return false end); cb:GetScript("OnClick")(cb)
    rawset(cb, "GetChecked", nil)
    EXPECT(S.showPriceTotals == false, "TBC: off again")
    rec.isKnown = keepKnown
    S.showPrices, S.priceAuctionator, S.priceVendorSell, S.priceBetterSale, S.showPriceTotals =
        keepS[1], keepS[2], keepS[3], keepS[4], keepS[5]
    Auctionator = nil
    st.selected = nil
    TSF.frame:Hide(); FLUSH(); CLOSE_TRADE()
end)()
print("  PASS " .. TAG .. "53 2.2.9 TEST-D on TBC Anniversary: the favorite star puts a recipe in a Favorites group on top, once, and unstar takes it out; Show totals under the price line for Can make, the Craft box above 1 counts, 1 does not, saved")

-- 54 (2.2.9 TEST-E): grey recipes by learn level, highest first, a row
-- name stopping at any right-hand text, and Source 151 wide like
-- Materials, on TBC Anniversary.
;(function()
    local st = TSF.state
    local P = PB.Prices
    if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide() end
    FLUSH()
    if TBC.open == "trade" then CLOSE_TRADE() elseif TBC.open == "craft" then CLOSE_CRAFT() end
    OPEN_TRADE()
    local fakes = { { "PB Grey Low", 50 }, { "PB Grey Top B", 200 }, { "PB Grey Mid", 120 }, { "PB Grey Top A", 200 } }
    for i, f in ipairs(fakes) do
        st.allRecipes[f[1]] = { name = f[1], difficulty = "trivial", skillReq = f[2], category = "PB Test Greys",
                                spellID = 999100 + i, numAvail = 0 }
        table.insert(st.recipeOrder, f[1])
    end
    local function order(sortBy, asc)
        st.searchText, st.showTab, st.sortBy, st.sortAsc, st.collapsed = "", "known", sortBy, asc, {}
        TSF:RefreshRecipeList()
        local got = {}
        for _, e in ipairs(st.recipes) do
            if not e.isHeader and e.category == "PB Test Greys" then got[#got + 1] = e.name end
        end
        return table.concat(got, ", ")
    end
    local high = "PB Grey Top A, PB Grey Top B, PB Grey Mid, PB Grey Low"
    EXPECT(order("Category", true) == high, "TBC Category ^: " .. order("Category", true))
    EXPECT(order("Category", false) == high, "TBC Category v: " .. order("Category", false))
    EXPECT(order("Skill-ups", true) == high, "TBC Skill-ups ^: " .. order("Skill-ups", true))
    EXPECT(order("Skill-ups", false) == "PB Grey Low, PB Grey Mid, PB Grey Top A, PB Grey Top B",
           "TBC Skill-ups v: " .. order("Skill-ups", false))
    for _, f in ipairs(fakes) do
        st.allRecipes[f[1]] = nil
        for i = #st.recipeOrder, 1, -1 do
            if st.recipeOrder[i] == f[1] then table.remove(st.recipeOrder, i) end
        end
    end

    local keepShows = rawget(P, "ListShows")
    P.ListShows = function() return "none" end
    local checked = 0
    for _, tab in ipairs({ "known", "missing" }) do
        st.showTab, st.sortBy, st.sortAsc = tab, "Skill-ups", true
        TSF:RefreshRecipeList()
        for _, row in ipairs(TSF.listRows) do
            local rt = row:IsShown() and row.rightText:GetText()
            local lp = rawget(row.nameText, "_lastPoint")
            if rt and rt ~= "" and lp and lp[1] == "RIGHT" then
                checked = checked + 1
                EXPECT(lp[2] == row.rightText and lp[3] == "LEFT", "TBC " .. tab .. ": name runs under \"" .. rt .. "\"")
            end
        end
    end
    EXPECT(checked >= 2, "TBC: no rows with right-hand text checked: " .. checked)
    P.ListShows = keepShows

    EXPECT(rawget(TSF.sourceDropdown, "_size")[1] == 151, "TBC Source " .. rawget(TSF.sourceDropdown, "_size")[1])
    local used = 12 + rawget(TSF.sortDropdown, "_size")[1] + 4 + rawget(TSF.catDropdown, "_size")[1] + 4
        + rawget(TSF.diffDropdown, "_size")[1] + 4 + rawget(TSF.sourceDropdown, "_size")[1] + 4
        + rawget(TSF.viewDropdown, "_size")[1] + 12
    EXPECT(used == rawget(TSF.frame, "_size")[1], "TBC toolbar adds up to " .. used)
    st.showTab, st.sortBy, st.sortAsc = "all", "Category", true
    TSF.frame:Hide(); FLUSH(); CLOSE_TRADE()
end)()
print("  PASS " .. TAG .. "54 2.2.9 TEST-E on TBC Anniversary: grey recipes by learn level, highest first (lowest for Skill-ups v), same level A to Z; a row name stops at any right-hand text; Source 151 wide, ending 4 short of View")

-- U55/C55 2.2.10 CD-G: Find a Crafter shows each crafter's cooldown, ready
-- first, and the order view says when a friend or guildmate synced
;(function()
    local PB = ProfBuddy
    local OP, TSF, CDP, Comm = PB.OrdersPanel, PB.TradeSkillFrame, PB.CooldownsPanel, PB.Comm
    local st = TSF.state
    local me = PB:PlayerKey()
    local realm = me:match("%-(.*)$")
    local chars = PB.db.characters
    local keepChars, keepContacts, keepTime, keepDays = {}, PB.db.contacts, time, PB.db.settings.cooldownStaleDays
    for k, v in pairs(chars) do keepChars[k] = v end
    local now = 5000000
    time = function() return now end
    PB.db.settings.cooldownStaleDays = nil   -- 3 days
    local H, D = 3600, 86400
    local function key(n) return n .. "-" .. realm end
    local fac = chars[me] and chars[me].faction
    local PROF, SA, SB, SO, SP = "Alchemy", 28566, 28567, 26751, 3753
    -- two recipes on one shared timer, one on its own, one plain
    local function mk(remote, synced, readyA, readyB, readyOwn)
        return { isRemote = remote, class = "MAGE", faction = fac, recipesSync = synced, lastSync = synced,
            professions = { [PROF] = { skillLevel = 300, maxSkill = 300, recipes = {
                ["Zzcd Shared A"] = { isKnown = true, spellID = SA, cooldownReadyAt = readyA },
                ["Zzcd Shared B"] = { isKnown = true, spellID = SB, cooldownReadyAt = readyB },
                ["Zzcd Own"]      = { isKnown = true, spellID = SO, cooldownReadyAt = readyOwn },
                ["Zzcd Plain"]    = { isKnown = true, spellID = SP } } } } }
    end
    EXPECT(PB.Cooldowns[SA] and PB.Cooldowns[SB] and PB.Cooldowns[SA][2] and PB.Cooldowns[SA][2] == PB.Cooldowns[SB][2]
           and PB.Cooldowns[SO] and not PB.Cooldowns[SO][2] and not PB.Cooldowns[SP], "the test's spells")
    local ALT, F1, F2, F3, F4 = key("Zzalt"), key("Zzfa"), key("Zzfb"), key("Zzfc"), key("Zzfd")
    chars[ALT] = mk(nil, nil, now + 9 * H, nil, now - 5)
    chars[F1]  = mk(true, now - 2 * H, nil, nil, now + 2 * D)
    chars[F2]  = mk(true, now - 4 * D, nil, nil, nil)          -- old, said ready
    chars[F3]  = mk(true, now - 60 * 5, nil, now + 5 * H + 12 * 60, nil)   -- only B saved
    chars[F4]  = mk(true, nil, now + H, nil, nil)              -- never synced
    PB.db.contacts = { [F1] = {}, [F2] = {}, [F3] = {}, [F4] = {} }

    local function order(q)
        local out = {}
        for _, m in ipairs((OP:FindCrafters(q))) do out[#out + 1] = m.short end
        return table.concat(out, " ")
    end
    -- ready, then soonest, then old syncs by the usual order
    EXPECT(order("zzcd shared a") == "Zzfa Zzfc Zzalt Zzfb Zzfd", "shared: " .. order("zzcd shared a"))
    EXPECT(order("zzcd own") == "Zzalt Zzfc Zzfa Zzfb Zzfd", "own: " .. order("zzcd own"))
    EXPECT(order("zzcd plain") == "Zzalt Zzfa Zzfb Zzfc Zzfd", "plain: " .. order("zzcd plain"))

    if not OP.findFrame then OP:BuildFindPanel() end
    OP.findFrame:Show()
    OP.findBox:SetText("zzcd shared a"); OP:RefreshFind()
    local rows = OP.findCtx.rows
    local function who(i) return rows[i].whoText:GetText() or "" end
    local function ends(i, s) local w = who(i); return w:sub(-#s) == s end
    EXPECT(ends(1, "300|r  |cff00ff00Ready|r"), "ready: " .. who(1))
    EXPECT(ends(2, "300|r  |cffff8800Ready in 5h 12m|r"), "shared timer: " .. who(2))
    EXPECT(ends(3, "300|r  |cffff8800Ready in 9h 0m|r"), "alt: " .. who(3))
    EXPECT(ends(4, "300|r  |cff808080Ready, synced 4d ago|r"), "old: " .. who(4))
    EXPECT(ends(5, "300|r  |cff808080Ready in 1h 0m, never synced|r"), "never: " .. who(5))

    -- the hover adds a fresh sync's age; none for an alt
    local tip, keepAdd = {}, GameTooltip.AddLine
    GameTooltip.AddLine = function(_, s) tip[#tip + 1] = s end
    rows[2]:GetScript("OnEnter")(rows[2])
    EXPECT(tip[2] == "Cooldown: |cffff8800Ready in 5h 12m|r|cffb3b3b3, synced 5m ago|r", "hover: " .. tostring(tip[2]))
    tip = {}
    rows[3]:GetScript("OnEnter")(rows[3])
    EXPECT(tip[2] == "Cooldown: |cffff8800Ready in 9h 0m|r", "alt hover: " .. tostring(tip[2]))

    -- the times count down while it shows, and a cast shows with no search
    now = now + 12 * 60
    local tick = OP.findCtx.listFrame:GetScript("OnUpdate")
    tick(OP.findCtx.listFrame, 10)
    EXPECT(ends(2, "Ready in 5h 12m|r"), "repainted too soon: " .. who(2))
    tick(OP.findCtx.listFrame, 21)
    EXPECT(ends(2, "Ready in 5h 0m|r"), "no countdown: " .. who(2))
    chars[ALT].professions[PROF].recipes["Zzcd Shared B"].cooldownReadyAt = now + 20 * H
    OP:PaintFind()
    EXPECT(ends(3, "Ready in 20h 0m|r"), "a cast: " .. who(3))

    -- the setting: at 7 days the 4 day old sync counts, so it is ready
    PB.db.settings.cooldownStaleDays = 7
    OP:RefreshFind()
    EXPECT(rows[2]._match.short == "Zzfb" and ends(2, "|cff00ff00Ready|r"), "7 days: " .. who(2))
    PB.db.settings.cooldownStaleDays = nil

    -- a plain recipe: the line as before, no hover line
    OP.findBox:SetText("zzcd plain"); OP:RefreshFind()
    EXPECT(ends(1, PROF .. " 300|r"), "plain: " .. who(1))
    tip = {}
    rows[1]:GetScript("OnEnter")(rows[1])
    EXPECT(#tip == 2 and tip[2]:find("^Open "), "plain hover: " .. tostring(tip[2]))
    GameTooltip.AddLine = keepAdd

    -- the order view, opened from the row: the cooldown line says the sync
    OP.findBox:SetText("zzcd shared b"); OP:RefreshFind()
    local function open(short, name)
        TSF:OpenWithCharacter(key(short), PROF); FLUSH()
        st.selected = name; TSF:RefreshDetailPanel()
        return TSF.detCanMake:GetText() or ""
    end
    local t = open("Zzfc", "Zzcd Shared B")
    EXPECT(t:find("\n|cffff8800On cooldown: ready in 5h 0m|r |cffb3b3b3(synced 17m ago)|r", 1, true), "order, running: " .. t)
    t = open("Zzfa", "Zzcd Shared A")
    EXPECT(t:find("\n|cff00ff00Cooldown ready|r |cffb3b3b3(synced 2h ago)|r", 1, true), "order, ready: " .. t)
    t = open("Zzfb", "Zzcd Shared A")
    EXPECT(t:find("\n|cff808080Cooldown ready|r |cff808080(synced 4d ago)|r", 1, true), "order, old: " .. t)
    t = open("Zzfd", "Zzcd Shared A")
    EXPECT(t:find("\n|cff808080On cooldown: ready in 48m|r |cff808080(never synced)|r", 1, true), "order, never: " .. t)
    t = open("Zzalt", "Zzcd Own")
    EXPECT(t:find("\n|cff00ff00Cooldown ready|r", 1, true) and not t:find("synced", 1, true), "order, alt: " .. t)
    t = open("Zzfa", "Zzcd Plain")
    EXPECT(not t:find("synced", 1, true), "order, plain: " .. t)
    -- the composer is there for a cooldown craft too
    open("Zzfa", "Zzcd Shared A")
    EXPECT(st._viewCharKey == key("Zzfa"), "not viewing the friend")

    -- 2.2.10 TEST-F is WoW: Forever only: here the bag check still asks the
    -- game's IsBagOpen, and a recipe flat at the top skill is gray at it
    local keepOpen, asked = IsBagOpen, 0
    IsBagOpen = function(bag) asked = asked + 1; return bag == 2 end
    TSF._bagTrackerUpdate(TSF._bagTracker)
    EXPECT(asked == 5 and TSF._bagTracker._cur[2] and not TSF._bagTracker._cur[0], "the bag check changed on TBC Anniversary")
    IsBagOpen = keepOpen
    wipe(TSF._bagTracker._cur); wipe(TSF._bagTracker._prev)
    EXPECT(PB.Source.IsBagOpen == nil and PB.Source.MayReopenBags == nil, "Forever's bag reader on TBC Anniversary")
    EXPECT(PB.SkillRange.Diff({ 375, 375, 375, 375 }, 375) == "trivial", "the 375 color changed on TBC Anniversary")

    TSF.frame:Hide(); FLUSH()
    OP.findBox:SetText(""); OP.findFrame:Hide()
    time = keepTime
    PB.db.contacts, PB.db.settings.cooldownStaleDays = keepContacts, keepDays
    for k in pairs(chars) do if keepChars[k] == nil then chars[k] = nil end end
end)()
print("  PASS " .. TAG .. "55 2.2.10 CD-G on TBC Anniversary: Find a Crafter shows Ready or the time left after each crafter, ready first, then soonest, then old syncs in gray (never synced too); a shared timer counts for all its recipes; the hover, the 30 s countdown, the days setting; the order view says when a friend synced, not an alt; a recipe without a cooldown as before")

-- U56/C56 2.2.10 CD-H: the item tooltip's Cooldowns lines
;(function()
    local PB = ProfBuddy
    local function TIPLINES(id)
        local L, keepItem, keepAdd = {}, rawget(GameTooltip, "GetItem"), rawget(GameTooltip, "AddLine")
        rawset(GameTooltip, "GetItem", function() return "x", "|cffffffff|Hitem:" .. id .. "::::::::|h[x]|h|r" end)
        rawset(GameTooltip, "AddLine", function(_, l) L[#L + 1] = l end)
        GameTooltip._h.OnTooltipSetItem(GameTooltip)
        rawset(GameTooltip, "GetItem", keepItem); rawset(GameTooltip, "AddLine", keepAdd)
        return L
    end
    local TSF, CDP, RDB, DB = PB.TradeSkillFrame, PB.CooldownsPanel, PB.RecipeDB, PB.db
    -- the item rule, over every item a recipe makes
    local names, ids, n = {}, {}, 0
    for id in pairs(RDB.itemToRecipe) do
        local got = TSF:CooldownItemRecipes(id)
        if got then
            n = n + 1
            for _, ref in ipairs(got) do names[#names + 1] = ref.recipeName; ids[ref.recipeName] = id end
        end
    end
    table.sort(names)
    EXPECT(n == 9 and table.concat(names, ", ") == "Brilliant Glass, Primal Mooncloth, Prismatic Sphere, Shadowcloth, Spellcloth, Transmute: Earthstorm Diamond, Transmute: Primal Might, Transmute: Skyfire Diamond, Void Sphere", n .. " items: " .. table.concat(names, ", "))

    local RECIPE, PROF = "Primal Mooncloth", "Tailoring"
    local ITEM, SPELL = ids[RECIPE], RDB.data[PROF][RECIPE].spellID
    local me, chars, S = PB:PlayerKey(), DB.characters, DB.settings
    local realm = me:match("%-(.*)$")
    local keepChars, keepContacts, keepTime, keepGuild = {}, DB.contacts, time, PB.Comm.IsGuildMember
    for k, v in pairs(chars) do keepChars[k] = v end
    local keepS = { S.showAltInTooltips, S.showRemoteInTooltips, S.tooltipMaxHeldBy, S.cooldownStaleDays }
    S.showAltInTooltips, S.showRemoteInTooltips, S.tooltipMaxHeldBy, S.cooldownStaleDays = true, true, 8, nil
    local now, H, D = 5000000, 3600, 86400
    time = function() return now end
    local fac = chars[me].faction
    local function key(x) return x .. "-" .. realm end
    -- a material another cooldown recipe uses: its maker knows it too
    local PPROF, PLAIN = "Alchemy", "Transmute: Primal Air to Fire"
    local pinfo = RDB.data[PPROF][PLAIN]
    local function mk(remote, synced, readyAt)
        local profs = { [PPROF] = { skillLevel = 300, maxSkill = 300, recipes = { [PLAIN] = { isKnown = true, spellID = pinfo.spellID } } } }
        profs[PROF] = profs[PROF] or { skillLevel = 300, maxSkill = 300, recipes = {} }
        profs[PROF].recipes[RECIPE] = { isKnown = true, spellID = SPELL, cooldownReadyAt = readyAt }
        return { isRemote = remote, class = "MAGE", faction = fac, recipesSync = synced, lastSync = synced, professions = profs }
    end
    for k in pairs(chars) do if k ~= me then chars[k] = nil end end
    local myProfs = chars[me].professions
    chars[me].professions = mk().professions
    chars[key("Zzalt")]    = mk(nil, nil, now + 5 * H + 12 * 60)
    chars[key("Zzfriend")] = mk(true, now - 2 * H, nil)
    chars[key("Zzold")]    = mk(true, now - 4 * D, nil)
    chars[key("Zzguild")]  = mk(true, now - 2 * H, now + H)
    chars[key("Aastray")]  = mk(true, now - 2 * H, nil)     -- neither a friend nor in the guild
    DB.contacts = { [key("Zzfriend")] = {}, [key("Zzold")] = {} }
    PB.Comm.IsGuildMember = function(_, k) return k == key("Zzguild") end

    local meShort, keepColor = PB:ShortName(me), PB.ClassColor
    PB.ClassColor = function() return "|cffabcdef" end
    local function cds(id)
        local out, on = {}, false
        for _, l in ipairs(TIPLINES(id or ITEM)) do
            if l == "Cooldowns (ProfessionBuddy):" then on = true
            elseif on and l == " " then on = false
            elseif on then
                l = l:gsub("|cffabcdef([^|]+)|r", function(n2)
                    if n2 == meShort then return "Me" elseif n2:find("^Zz") then return n2 end
                end)
                out[#out + 1] = l
            end
        end
        return table.concat(out, "\n")
    end
    local FULL = "  Me |cff00ff00(you)|r - |cff00ff00Ready|r\n  Zzalt - |cffff8800Ready in 5h 12m|r\nFriends:\n"
        .. "  Zzfriend - |cff00ff00Ready|r\n  Zzold - |cff808080Ready, synced 4d ago|r\nGuildmates:\n  Zzguild - |cffff8800Ready in 1h 0m|r"
    EXPECT(cds() == FULL, "lines:\n" .. cds())
    S.tooltipMaxHeldBy = 3
    EXPECT(cds():find("Zzfriend - |cff00ff00Ready|r\n|cff666666... and 2 more|r", 1, true), "cap 3:\n" .. cds())
    S.tooltipMaxHeldBy = 21
    EXPECT(cds() == FULL, "All:\n" .. cds())
    -- the two boxes: you always count while either is on
    S.showRemoteInTooltips = false
    EXPECT(cds():find("Zzalt", 1, true) and not cds():find("Zzfriend", 1, true) and not cds():find("Guildmates", 1, true), "friends off:\n" .. cds())
    S.showAltInTooltips, S.showRemoteInTooltips = false, true
    EXPECT(cds():find("Me ", 1, true) and not cds():find("Zzalt", 1, true) and cds():find("Zzguild", 1, true), "alts off:\n" .. cds())
    S.showRemoteInTooltips = false
    EXPECT(cds() == "", "both off")
    S.showAltInTooltips, S.showRemoteInTooltips = true, true
    S.cooldownStaleDays = 7
    EXPECT(cds():find("Zzold - |cff00ff00Ready|r", 1, true), "7 days:\n" .. cds())
    -- a plain material gets no section, though it is made on a cooldown
    EXPECT(PB.Cooldowns[pinfo.spellID] and pinfo.itemID and cds(pinfo.itemID) == "", "a plain material:\n" .. cds(pinfo.itemID))
    -- nobody knows it: no section
    for k in pairs(chars) do if k ~= me then chars[k] = nil end end
    chars[me].professions = {}
    EXPECT(cds() == "", "nobody:\n" .. cds())

    PB.ClassColor = keepColor
    chars[me].professions = myProfs
    for k, v in pairs(keepChars) do chars[k] = v end
    DB.contacts, time, PB.Comm.IsGuildMember = keepContacts, keepTime, keepGuild
    S.showAltInTooltips, S.showRemoteInTooltips, S.tooltipMaxHeldBy, S.cooldownStaleDays = keepS[1], keepS[2], keepS[3], keepS[4]
end)()
print("  PASS " .. TAG .. "56 2.2.10 CD-H on TBC Anniversary: 9 items get a Cooldowns section: you, alts, friends and guildmates with Ready or the time left, old syncs gray, the line limit and both boxes; plain materials and items nobody makes get none")

-- U57/C57 2.2.10: ROI (Merder)
;(function()
    local PB = ProfBuddy
    local P, S, SP, TSF = PB.Prices, PB.db.settings, PB.ShufflePanel, PB.TradeSkillFrame
    local G, R, X = "|cff00ff00", "|cffff4444", "|cff808080"
    local keep = S.priceROIGray
    S.priceROIGray = nil
    EXPECT(P:ROIGray() == 1000, "the default is not 10s")
    -- profit, cost, text: whole percents, the cap, a loss, gray under 10s
    for _, c in ipairs({ { 3500, 10000, G .. "35%|r" }, { 3549, 10000, G .. "35%|r" }, { 3550, 10000, G .. "36%|r" },
            { 99900, 10000, G .. "999%|r" }, { 99950, 10000, G .. ">999%|r" }, { -1200, 10000, R .. "-12%|r" }, { -1, 10000, R .. "0%|r" },
            { 999, 1000, X .. "100%|r" }, { 1000, 1000, G .. "100%|r" }, { 0, 1000, X .. "0%|r" }, { -5, 10, R .. "-50%|r" } }) do
        EXPECT((P:ROIText(c[1], c[2])) == c[3], c[1] .. "/" .. c[2] .. ": " .. tostring((P:ROIText(c[1], c[2]))))
    end
    EXPECT(P:ROIText(500, 0) == nil and P:ROIText(nil, 5) == nil, "no cost or no profit")
    S.priceROIGray = 0
    EXPECT((P:ROIText(1, 10)) == G .. "10%|r" and (P:ROIText(0, 10)) == G .. "0%|r", "Never: " .. P:ROIText(1, 10))
    S.priceROIGray = nil

    -- the detail line: in brackets after the profit, which keeps its color;
    -- none on the totals line, or with a material that has no price
    local r = { missing = 0, total = 100, cost = 100, sell = 200, yield = 1, profit = 90, parts = {}, itemID = 5, missingNames = {}, profitFrom = "auction" }
    local t = P:DetailText(r)
    EXPECT(t:find(P:SignedMoney(90) .. " " .. X .. "(90% ROI)|r", 1, true) and P:SignedMoney(90):find(G, 1, true), "detail: " .. t)
    EXPECT(not P:TotalsText(r, 3):find("ROI", 1, true), "totals: " .. P:TotalsText(r, 3))
    r.missing = 1
    EXPECT(not P:DetailText(r):find("ROI", 1, true), "missing: " .. P:DetailText(r))
    r.missing = 0
    local function tipOf(fn)
        local L = {}
        local tt = setmetatable({ AddLine = function(_, a) L[#L + 1] = a end, AddDoubleLine = function(_, a, b) L[#L + 1] = a .. " = " .. b end },
            { __index = function() return function() end end })
        fn(tt)
        return table.concat(L, "\n")
    end
    local tip = tipOf(function(tt) P:FillTooltip(tt, r) end)
    EXPECT(tip:find("ROI (profit / cost) = " .. X .. "90%|r\nROI is gray: one craft's profit is under " .. P:Money(1000) .. ".", 1, true), "hover: " .. tip)
    r.cost, r.total, r.profit = 10000, 10000, 5000
    tip = tipOf(function(tt) P:FillTooltip(tt, r) end)
    EXPECT(tip:find("ROI (profit / cost) = " .. G .. "50%|r", 1, true) and not tip:find("ROI is gray", 1, true), "hover, not gray: " .. tip)

    -- the Shuffle column: the text, and its sort by the exact share
    PB.UI:Show()
    for i, tab in ipairs(PB.UI.frame.tabs) do if tab.name == "shuffle" then PB.UI:SelectTab(i) end end
    if SP.SetView then SP:SetView("shuffle") end
    local keepAll, keepKey, keepAsc, keepMin, keepWho = SP.all, SP.sortKey, SP.sortAsc, S.shuffleMinProfit, SP.whoFilter
    local keepProf, keepVendor, keepPrices = SP.profFilter, SP.vendorOnly, S.showPrices
    SP.whoFilter, SP.profFilter, SP.vendorOnly, S.shuffleMinProfit, S.showPrices = "Everyone", nil, false, 0, true
    local function e(name, cost, profit) return { name = name, prof = "Tailoring", who = { { key = PB:PlayerKey(), rel = "you" } },
        v = { cost = cost, sell = cost + profit, profit = profit, perHour = profit, seconds = 1, yield = 1, parts = {} } } end
    local LIST = { e("Low", 10000, 2000), e("High", 100, 400), e("Mid", 10000, 2040), e("Huge", 1000, 90000) }
    SP.all = LIST
    SP.sortKey = "recipe"; SP:SetSort("roi")
    local function col() local o = {}; for i = 1, #SP.list do o[i] = SP.rows[i].nameText:GetText() .. " " .. SP.rows[i].roiText:GetText() end; return table.concat(o, ", ") end
    EXPECT(col() == "Huge " .. G .. ">999%|r, High " .. X .. "400%|r, Mid " .. G .. "20%|r, Low " .. G .. "20%|r", "highest first: " .. col())
    SP:SetSort("roi")
    EXPECT(col():find("^Low .*Mid .*High .*Huge") and SP.headerBtns.roi.label:GetText() == "ROI ^", "lowest first: " .. col())
    local lines = {}
    local keepAdd = rawget(GameTooltip, "AddDoubleLine")
    rawset(GameTooltip, "AddDoubleLine", function(_, a, b) lines[#lines + 1] = a .. " = " .. b end)
    SP:ShowRowTip(SP.rows[1])
    rawset(GameTooltip, "AddDoubleLine", keepAdd)
    EXPECT(table.concat(lines, "\n"):find("ROI (profit / cost) = " .. G .. "20%|r", 1, true), "a row's tooltip: " .. table.concat(lines, "\n"))

    -- Settings > Prices: the menu saves, and the open Shuffle list repaints
    TSF:OpenSettings("main")
    local dd = TSF.roiGrayDD
    EXPECT(dd and #P.ROI_GRAYS == 5 and P:ROIGrayLabel(0) == "Never", "the ROI menu")
    local function pick(val)
        SP.all = LIST
        if #dd.optionBtns == 0 then dd.btn:GetScript("OnClick")(dd.btn) end
        local hit
        for _, b in ipairs(dd.optionBtns) do if b.value == val then hit = b end end
        EXPECT(hit, "no choice " .. val)
        hit:GetScript("OnClick")(hit)
    end
    pick("Never")
    EXPECT(S.priceROIGray == 0 and col():find("High " .. G .. "400%", 1, true), "Never picked: " .. tostring(S.priceROIGray) .. " " .. col())
    pick(P:Money(5000))
    EXPECT(S.priceROIGray == 5000 and col():find("Low " .. X .. "20%", 1, true), "50s picked: " .. tostring(S.priceROIGray) .. " " .. col())
    TSF:CloseSettings()
    S.priceROIGray, S.shuffleMinProfit, S.showPrices = keep, keepMin, keepPrices
    SP.all, SP.sortKey, SP.sortAsc, SP.whoFilter, SP.profFilter, SP.vendorOnly = keepAll, keepKey, keepAsc, keepWho, keepProf, keepVendor
    SP:Repaint()
    PB.UI.frame:Hide()
end)()
print("  PASS " .. TAG .. "57 2.2.10 on TBC Anniversary: ROI on the detail line, its tooltip and a sorted Shuffle column, gray under the Settings amount, red for a loss")

-- U58 2.2.11: Scan and Scan list (Avo), tests/scan_buttons.lua
dofile("tests/scan_buttons.lua")
SCAN_BUTTON_TESTS(function() OPEN_TRADE(); FLUSH() end)
print("  PASS " .. TAG .. "58 2.2.11 on TBC Anniversary: Scan and Scan list: the items searched, who searches, the question, Stop, the auction house closing, Auctionator's names, error and few redraws, room in the header; Scan my materials as before")

-- U59 2.2.11: the column chooser, tests/column_chooser.lua
dofile("tests/column_chooser.lua")
;(function()
    local UI = ProfBuddy.UI
    UI:Show()
    for i, tab in ipairs(UI.frame.tabs) do if tab.name == "shuffle" then UI:SelectTab(i) end end
    FLUSH()
    COLUMN_CHOOSER_TESTS()
    UI:Hide(); FLUSH()
end)()
print("  PASS " .. TAG .. "59 2.2.11 on TBC Anniversary: column chooser on Vendor shuffle")

-- U60 2.3.0: the mail PB button, tests/mail_button.lua
dofile("tests/mail_button.lua")
MAIL_BUTTON_TESTS(true)
print("  PASS " .. TAG .. "60 2.3.0 on TBC Anniversary: the mail PB button sits in the title bar above its art, at ElvUI's title height too, its menu opens down and right, and a pick fills the To field")

-- 61 2.3.0: recipe counts in HELLO, tests/guild_counts.lua
dofile("tests/guild_counts.lua")
print("  PASS " .. TAG .. "61 2.3.0 on TBC Anniversary: the recipe count in HELLO: the same count is not pulled again, a different one is at once, a cooldown recipe, an older version, 0 and junk keep the 12 h pull")

-- 62 2.3.0: "hasn't added you", tests/not_added.lua
dofile("tests/not_added.lua")
print("  PASS " .. TAG .. "62 says who has not added you: one short answer to a Sync click, silent for automatic syncs, older versions, sharing off and a loading roster; the Battle.net picker warns while trust is off and trusts a picked friend already listed from a group")

-- 63 2.3.1: friend requests, tests/friend_requests.lua
dofile("tests/friend_requests.lua")
print("  PASS " .. TAG .. "63 friend requests: one line per login, guildmates too, 20 and 30 days, per character, Accept syncs both ways, Decline is silent and for good, the section, and the count on both tabs")

-- 64 2.3.1: your professions while dead (Lucido), tests/dead_list.lua. TBC
-- Anniversary knows a profession by its spell's name, the same at each rank
do
    local function up(fn, name)
        for i = 1, 60 do
            local n, v = debug.getupvalue(fn, i)
            if not n then return nil end
            if n == name then return v, i end
        end
    end
    local prof = up(PB.TradeSkillFrame.OnCastRefused, "ProfForSpell")
    local was, i = up(prof, "GetSpellInfo")
    debug.setupvalue(prof, i, function(id)
        return ({ [2108] = "Leatherworking", [3104] = "Leatherworking", [32549] = "Leatherworking", [2881] = "Light Leather", [2575] = "Mining" })[id]
    end)
    DEAD_LIST = { spells = { 2108, 3104, 32549 }, other = 2881 }
    dofile("tests/dead_list.lua")
    debug.setupvalue(prof, i, was)
end
print("  PASS " .. TAG .. "64 your saved list while dead: every rank, a second press closes it, the bar follows you, one line per death when nothing is saved, Replace off, combat, a Shuffle row")

print("ALL TBC WINDOW TESTS PASS (" .. LOOK .. ", 64)")
