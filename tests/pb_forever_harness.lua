----------------------------------------------------------------------
-- WoW: Forever harness (Forever 2.0.0, Phases 0, 2a, 2b and 4a).
--
-- Loads ProfessionBuddy_Forever.toc into a modern-client stub
-- (tests/forever_env.lua) with a fake profession backend built from
-- m4ru's 2026-09-22 harvest (tests/forever_tradeskill.lua), then checks
-- that PB starts cleanly and that its own window reads Forever's
-- professions: Blizzard's window suppressed, the known recipes with
-- reagents, counts, colors and the game's categories, tabs that open by
-- skill line, Mining never filed under Smelting, crafting (Phase 2b),
-- late item names retried, a clean close and reopen, the K profession
-- book, and the edge rows the harvest has no example of.
----------------------------------------------------------------------

dofile("tests/forever_env.lua")
dofile("tests/forever_tradeskill.lua")

local function count(t) local n = 0 for _ in pairs(t) do n = n + 1 end return n end
local function called(prefix)
    for _, c in ipairs(TS_CALLS) do if c:sub(1, #prefix) == prefix then return true end end
    return false
end

-- F1: every Mainline file loads
local files, errs = LOAD_TOC("ProfessionBuddy_Forever.toc")
EXPECT(#errs == 0, "load errors: " .. table.concat(errs, " | "))
for _, f in ipairs(files) do
    EXPECT((not f:match("^Data/") or f:match("^Data/Forever/")) and f ~= "Source/Classic.lua",
           "Mainline toc loads " .. f)
end
print("  PASS F1 Mainline toc loads " .. #files .. " entries with no error, no TBC data, no Classic source")

-- F2: startup runs every module Init without error and records the professions
ProfBuddyDB = nil
FIRE("ADDON_LOADED", "ProfessionBuddy")
-- 2.1.1: the login line waits for PLAYER_LOGIN (ElvUI drops earlier lines)
EXPECT(not PRINTED("loaded. Type /pb or /profbuddy."), "the loaded line printed at ADDON_LOADED")
-- F114 (below) checks the look picker this login shows
local loginPopups = {}
StaticPopupDialogs = {}
StaticPopup_Show = function(which) loginPopups[#loginPopups + 1] = which end
FIRE("PLAYER_LOGIN")
FIRE("PLAYER_ENTERING_WORLD", true, false)
FLUSH()
for _, l in ipairs(PRINTS) do EXPECT(not l:find("failed to load", 1, true), "module init error: " .. l) end
EXPECT(PRINTED("loaded. Type /pb or /profbuddy."), "no loaded line")
-- 2.2.5 (F131): a fresh install starts with Keep ProfessionBuddy on top
-- unticked, so PB's windows sit on the normal layer
EXPECT(ProfBuddyDB.settings.keepOnTop == false, "a fresh install has Keep ProfessionBuddy on top " .. tostring(ProfBuddyDB.settings.keepOnTop))
-- 2.2.7 (F137): the cooldown-ready alerts' defaults: You and alts, a chat
-- line, the login summary; sound off, nothing on screen
do
    local st = ProfBuddyDB.settings
    EXPECT(st.cooldownAlertFor == "alts" and st.cooldownAlertChat == true and st.cooldownAlertSound == false
        and st.cooldownAlertOnScreen == "none" and st.cooldownAlertScreen == nil and st.cooldownAlertPopup == nil
        and st.cooldownAlertSummary == true, "a fresh install's alert settings")
end
do
    local function count()
        local n = 0
        for _, l in ipairs(PRINTS) do if l:find("loaded. Type /pb", 1, true) then n = n + 1 end end
        return n
    end
    EXPECT(count() == 1, "the loaded line " .. count() .. " times")
    FIRE("PLAYER_LOGIN")
    EXPECT(count() == 1, "the loaded line again on a second PLAYER_LOGIN")
end
EXPECT(not PRINTED("not supported"), "a not-supported line is still printed")
local DS = ProfBuddy.DataStore
local lw, sk = DS:GetProfession(nil, "Leatherworking"), DS:GetProfession(nil, "Skinning")
EXPECT(lw and lw.skillLevel == 1 and lw.maxSkill == 75, "Leatherworking 1/75 not recorded")
EXPECT(sk and sk.skillLevel == 43, "Skinning 43 not recorded")
EXPECT(DS:GetProfession(nil, "Cooking"), "Cooking not recorded")
print("  PASS F2 startup: every module starts, no not-supported line, professions and skill levels recorded")

-- F114: 2.2.2 look picker. At login PB asks once which look its windows
-- use (Classic, Modern, Match the game; Match the game greyed on
-- Forever). The Forever recipe question waits until it closes; Escape
-- leaves it unpicked for the next login; a pick that changes the look in
-- use reloads, the same look does not; it waits out combat; Settings'
-- Window style follows the pick
do
    local Theme, KN, S = ProfBuddy.Theme, ProfBuddy.Knowledge, ProfBuddy.db.settings
    local TSF = ProfBuddy.TradeSkillFrame
    EXPECT(#loginPopups == 1 and loginPopups[1] == "PROFBUDDY_PICK_LOOK",
           "login popups: " .. table.concat(loginPopups, ", "))
    local dlg = StaticPopupDialogs.PROFBUDDY_PICK_LOOK
    EXPECT(dlg.button1 == "Classic" and dlg.button2 == "Modern" and dlg.button3 == "Match the game", "picker buttons")
    EXPECT(dlg.text:find("Match the game: coming to WoW: Forever in a later update.", 1, true)
           and dlg.text:find("reloads your interface", 1, true)
           and dlg.text:find("You can change it later in Settings, Window style.", 1, true), "picker text: " .. dlg.text)
    EXPECT(dlg.selectCallbackByIndex and dlg.noCancelOnEscape and not dlg.OnCancel and not dlg.OnAccept,
           "a button or Escape could reach the wrong pick")
    local disabled = false
    local b3 = { Disable = function() disabled = true end }
    dlg.OnShow({ GetButton = function(_, i) return i == 3 and b3 or nil end })
    EXPECT(disabled, "Match the game is pickable on Forever")
    -- the recipe question waits for the picker, then follows it
    local shown = {}
    StaticPopup_Show = function(which) shown[#shown + 1] = which end
    S.foreverRecipes, KN._asked = nil, nil
    KN:AskRecipeMode()
    EXPECT(#shown == 0 and KN._recipeAfterLook, "the recipe question stacked on the picker")
    dlg.OnEscape()
    dlg.OnHide()
    EXPECT(shown[1] == "PROFBUDDY_FOREVER_RECIPES" and #shown == 1, "no recipe question after the picker: " .. table.concat(shown, ", "))
    EXPECT(S.lookAsked == nil and S.windowStyle == "modern", "Escape picked a look")
    EXPECT(not Theme:LookPending(), "the picker still pending this session after Escape")
    -- the next login asks again; in combat it waits for combat to end
    Theme._lookShown, Theme._lookClosed, KN._asked = nil, nil, nil
    shown = {}
    local keepICL = InCombatLockdown
    InCombatLockdown = function() return true end
    Theme:AskLook()
    EXPECT(#shown == 0, "the picker showed in combat")
    InCombatLockdown = keepICL
    FIRE("PLAYER_REGEN_ENABLED")
    EXPECT(shown[1] == "PROFBUDDY_PICK_LOOK", "the picker did not show after combat")
    -- the same look: saved, no reload; Settings follows
    local reloads = 0
    local keepReload = ReloadUI
    ReloadUI = function() reloads = reloads + 1 end
    TSF:OpenSettings("main")
    local dd = TSF.windowStyleDD
    dlg.OnButton2()
    EXPECT(S.lookAsked == 1 and S.windowStyle == "modern" and reloads == 0, "Modern over Modern: " .. reloads .. " reloads")
    -- Match the game can't be picked on Forever, even by a call
    dlg.OnButton3()
    EXPECT(S.windowStyle == "modern" and reloads == 0, "Match the game picked on Forever")
    -- another look: saved, Settings shows it, reload; no recipe question before it
    shown = {}
    KN._asked, KN._recipeAfterLook = nil, true
    dlg.OnButton1()
    EXPECT(S.windowStyle == "classic" and reloads == 1, "Classic: " .. tostring(S.windowStyle) .. ", " .. reloads .. " reloads")
    EXPECT(dd.selectedValue == "Classic", "Settings reads " .. tostring(dd.selectedValue))
    dlg.OnHide()
    EXPECT(#shown == 0, "a popup before the reload: " .. table.concat(shown, ", "))
    EXPECT(Theme:Name() == "modern", "the session look changed before the reload")
    TSF:CloseSettings()
    -- after the reload: asked, so no picker
    Theme._lookShown, Theme._lookClosed, Theme._lookReloading = nil, nil, nil
    Theme:AskLook()
    EXPECT(#shown == 0 and not Theme:LookPending(), "asked again after a pick")
    ReloadUI = keepReload
    S.windowStyle, S.foreverRecipes, KN._asked, KN._recipeAfterLook = "modern", nil, nil, nil
    dd:SetValue("Modern")   -- the reload would have rebuilt it
end
print("  PASS F114 2.2.2 look picker: once at login, Match the game greyed on Forever, the recipe question after it, Escape asks next login, a new look reloads and the same look does not, waits out combat, Settings follows")

-- F3: Source/Forever.lua meets the contract with the modern events and frame
local S = ProfBuddy.Source
EXPECT(S.flavor == "forever", "flavor is " .. tostring(S.flavor))
EXPECT(#S:Missing() == 0, "Source contract gaps: " .. table.concat(S:Missing(), ", "))
EXPECT(S.EVENT.TRADE_UPDATE == "TRADE_SKILL_LIST_UPDATE" and not S.EVENT.CRAFT_SHOW, "wrong events")
EXPECT(S.DEFAULT_FRAMES.Blizzard_Professions == "ProfessionsFrame", "ProfessionsFrame not a default frame")
EXPECT(ProfBuddy.CRAFTABLE_PROFS.Mining and ProfBuddy.CRAFTABLE_PROFS.Skinning
       and not ProfBuddy.CRAFTABLE_PROFS.Smelting, "craftable set not Forever's")
print("  PASS F3 Source/Forever.lua meets the contract: modern events, ProfessionsFrame, no Craft API, no Smelting")

-- F4: profession events on; TRAINER_SHOW for the Forever trainer scan
-- (Knowledge.lua) but not TRAINER_UPDATE, which only the Classic scan
-- uses; no tooltip script hooked
for _, e in ipairs({ "TRADE_SKILL_SHOW", "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_CLOSE" }) do
    EXPECT(REGISTERED[e], e .. " not registered")
end
EXPECT(REGISTERED.TRAINER_SHOW, "TRAINER_SHOW not registered")
EXPECT(not REGISTERED.TRAINER_UPDATE, "TRAINER_UPDATE registered (the Classic trainer scan is on)")
for _, h in ipairs(HOOKED) do EXPECT(not h:find("OnTooltipSet", 1, true), "hooked " .. h) end
print("  PASS F4 profession events and TRAINER_SHOW registered, TRAINER_UPDATE not, no OnTooltipSet* hooks")

-- F5: the C_ replacements are the ones in use
ProfBuddy.Scanner:ScanInventory()
local used = {}
for _, c in ipairs(CALLS) do used[c] = true end
EXPECT(used["C_Container.GetContainerNumSlots"], "bag scan did not use C_Container")
print("  PASS F5 bag scan uses C_Container; no removed global is called")

-- F6: /pb opens without error
local ok, err = pcall(SlashCmdList.PROFBUDDY, "")
EXPECT(ok, "/pb error: " .. tostring(err))
print("  PASS F6 /pb runs")

-- F7: opening Leatherworking loads Blizzard's window, PB suppresses it before
-- it shows, and PB opens once the list is ready (not before)
local TSF = ProfBuddy.TradeSkillFrame
EXPECT(TSF, "TradeSkillFrame module missing")
C_TradeSkillUI.OpenTradeSkill(165)
FLUSH()
EXPECT(ProfessionsFrame and not ProfessionsFrame:IsShown(), "Blizzard's ProfessionsFrame is showing")
EXPECT(PANEL_MANAGED[#PANEL_MANAGED] == false, "ShowUIPanel still routed ProfessionsFrame through the panel manager")
EXPECT(UIPanelWindows.ProfessionsFrame == nil, "ProfessionsFrame still registered as a UI panel")
EXPECT(not (TSF.frame and TSF.frame:IsShown()), "PB opened before the list was ready")
TS_LIST_READY()
FLUSH()
EXPECT(TSF.frame and TSF.frame:IsShown(), "PB did not open on TRADE_SKILL_LIST_UPDATE")
print("  PASS F7 Leatherworking: Blizzard's window suppressed before it shows, PB opens when the list is ready")

-- F8: the known recipes, with reagents, counts, colors and the game's categories
local st = TSF.state
EXPECT(st.profName == "Leatherworking" and st.skillLevel == 1 and st.maxSkill == 75, "skill bar state wrong")
EXPECT(count(st.allRecipes) == 6, "expected the 6 learned recipes, got " .. count(st.allRecipes))
EXPECT(not st.allRecipes["Sewing Machine"], "an unlearned recipe is listed")
local ll = st.allRecipes["Light Leather"]
EXPECT(ll and ll.index == 2881 and ll.spellID == 2881 and ll.itemID == 2318, "Light Leather ids wrong")
EXPECT(ll.difficulty == "optimal" and ll.numAvail == 14 and ll.category == "Reagents", "Light Leather row wrong")
EXPECT(#ll.reagents == 1 and ll.reagents[1].name == "Ruined Leather Scraps"
       and ll.reagents[1].count == 3 and ll.reagents[1].itemID == 2934, "Light Leather reagents wrong")
local headers = {}
for _, r in ipairs(st.recipes) do if r.isHeader then headers[r.name] = true end end
for _, h in ipairs({ "Reagents", "Cloaks", "Leather Boots", "Armor Kits" }) do
    EXPECT(headers[h], "no category header " .. h)
end
print("  PASS F8 6 learned recipes (unlearned ones left out), reagents with counts, orange, game category headers")

-- F9: the Scanner stored the list under Leatherworking, keyed for sync
local stored = DS:GetProfession(nil, "Leatherworking")
EXPECT(stored and stored.recipes["Light Leather"] and stored.recipes["Light Leather"].index == 2881,
       "Leatherworking recipes not stored")
EXPECT(count(stored.recipes) == 6, "stored " .. count(stored.recipes) .. " recipes")
print("  PASS F9 the Scanner stored the 6 recipes under Leatherworking with recipe IDs")

-- F10: crafting (Phase 2b). CraftRecipe(recipeID, n); each finished cast of
-- THAT spell ID counts the quantity box down, even when another spell has
-- the same name; an interrupt stops tracking; Craft All and the qty box are
-- capped at what you can make; a cooldown shows; an enchant that goes on
-- gear is one plain Craft, an Enchanting recipe that makes an item crafts
-- like any other
local function pick(name) st.selected = name; TSF:UpdateCraftBar() end
-- No FLUSH here: the fake C_Timer runs every pending timer at once, and
-- that would fire PB's 10-second craft watchdog mid-batch.
local function cast(event, spellID) FIRE(event, "player", "Cast-guid", spellID) end
local realSpellInfo = C_Spell.GetSpellInfo
C_Spell.GetSpellInfo = function(id)
    if id == 2881 or id == 99999 then return { name = "Light Leather", spellID = id } end
    return realSpellInfo(id)
end
pick("Light Leather")
TS_CALLS = {}
TSF:DoCraftImmediate(5)
EXPECT(called("CraftRecipe:2881x5") and TSF._craftingActive and TSF._craftSpellID == 2881, "Craft 5 did not start")
cast("UNIT_SPELLCAST_SUCCEEDED", 99999)
EXPECT(TSF._craftRemaining == 5, "a same-name spell counted as the craft")
cast("UNIT_SPELLCAST_SUCCEEDED", 2881)
EXPECT(TSF._craftRemaining == 4 and TSF.qtyBox:GetText() == "4", "the quantity did not count down")
for _ = 1, 4 do cast("UNIT_SPELLCAST_SUCCEEDED", 2881) end
EXPECT(not TSF._craftingActive and TSF.qtyBox:GetText() == "1", "tracking did not stop at zero")
TS_CALLS = {}
TSF:DoCraftImmediate("all")
EXPECT(called("CraftRecipe:2881x14"), "Craft All did not craft what you can make: " .. table.concat(TS_CALLS, ", "))
cast("UNIT_SPELLCAST_INTERRUPTED", 12345)
EXPECT(TSF._craftingActive, "another spell's interrupt stopped the craft")
cast("UNIT_SPELLCAST_INTERRUPTED", 2881)
EXPECT(not TSF._craftingActive, "an interrupt did not stop tracking")
TS_CALLS = {}
TSF.qtyBox:SetText("99")
TSF:DoCraft()
EXPECT(called("CraftRecipe:2881x14"), "the qty box was not capped at what you can make")
TSF:StopCraftTracking()
C_Spell.GetSpellInfo = realSpellInfo
TS_COOLDOWN[2881] = 3600
FIRE("TRADE_SKILL_LIST_UPDATE")
FLUSH()
EXPECT(TSF:CooldownSuffix({ name = "Light Leather" }):find("On cooldown", 1, true), "no cooldown line")
TS_COOLDOWN[2881] = nil
C_TradeSkillUI.OpenTradeSkill(333)
TS_LIST_READY()
FLUSH()
EXPECT(st.profName == "Enchanting", "Enchanting did not open")
pick("Enchant Bracer - Minor Stamina")
EXPECT(TSF.craftBtns[1]:IsShown() and not TSF.craftBtns[2]:IsShown() and not TSF.qtyBox:IsShown(),
       "the enchant does not show one plain Craft button")
TS_CALLS = {}
TSF.qtyBox:SetText("5")
TSF:DoCraft()
EXPECT(called("CraftRecipe:7457x1") and #TS_CALLS == 1, "the enchant was not one CraftRecipe: " .. table.concat(TS_CALLS, ", "))
TSF:StopCraftTracking()
pick("Lesser Magic Wand")
EXPECT(TSF.craftBtns[2]:IsShown() and TSF.qtyBox:IsShown(), "the wand lost its quantity controls")
TS_CALLS = {}
TSF:DoCraftImmediate(2)
EXPECT(called("CraftRecipe:14293x2"), "the wand did not craft 2")
TSF:StopCraftTracking()
C_TradeSkillUI.OpenTradeSkill(165)
TS_LIST_READY()
FLUSH()
print("  PASS F10 crafting: CraftRecipe with the count, countdown by spell ID, interrupt, Craft All and qty capped, cooldown line, enchant as one Craft, wand batches")

-- F11: tabs open by skill line; Skinning shows its camp recipe in grey
local tabs = TSF.profTabsByName
EXPECT(tabs.Skinning.skillLine == 393 and tabs.Mining.skillLine == 186 and tabs.Herbalism
       and tabs.Herbalism.skillLine == 182, "tab skill lines wrong")
EXPECT(tabs.Skinning:GetAttribute("type") == nil, "Skinning tab still has a macro")
EXPECT(tabs["Find Minerals"]:GetAttribute("macrotext") == "/cast Find Minerals", "Find Minerals macro gone")
EXPECT(tabs.Skinning:IsShown() and tabs.Leatherworking:IsShown() and tabs.Cooking:IsShown(), "known tabs hidden")
TS_CALLS = {}
tabs.Skinning:GetScript("PostClick")(tabs.Skinning)
EXPECT(called("OpenTradeSkill:393"), "Skinning tab did not open skill line 393")
TSF._isMouseOverTab = false
TS_LIST_READY()
FLUSH()
EXPECT(st.profName == "Skinning" and TSF.frame:IsShown(), "Skinning did not open in PB")
local chair = st.allRecipes["Camp Chair"]
EXPECT(chair and chair.difficulty == "trivial" and chair.category == "Camping", "Camp Chair row wrong")
print("  PASS F11 tabs open by skill line (Skinning 393, Mining 186, Herbalism 182); Skinning shows Camp Chair, grey, Camping")

-- F12: Mining stays Mining
C_TradeSkillUI.OpenTradeSkill(186)
TS_LIST_READY()
FLUSH()
EXPECT(st.profName == "Mining", "Mining opened as " .. tostring(st.profName))
EXPECT(st.allRecipes["Smelt Copper"] and st.allRecipes["Smelt Copper"].category == "Smelted Bars", "Smelt Copper row wrong")
EXPECT(DS:GetProfession(nil, "Mining").recipes["Smelt Copper"], "Mining recipes not stored under Mining")
EXPECT(not DS:GetProfession(nil, "Smelting"), "something was stored under Smelting")
print("  PASS F12 Mining opens and is stored as Mining, never Smelting")

-- F13: reagent names that arrive late are requested and filled in
local char = DS:GetCharacter()
char.professions["Leatherworking"] = nil
UNCACHED[2934] = true
TS_CALLS = {}
C_TradeSkillUI.OpenTradeSkill(165)
TS_LIST_READY()
FLUSH()
EXPECT(called("RequestLoadItemDataByID:2934"), "the missing item was not requested")
EXPECT(st.allRecipes["Light Leather"].reagents[1].name == "Ruined Leather Scraps", "reagent name never filled in")
local re = DS:GetProfession(nil, "Leatherworking")
EXPECT(re and re.recipes["Light Leather"] and re.recipes["Light Leather"].reagents[1].name == "Ruined Leather Scraps",
       "stored list missing or has the placeholder name")
print("  PASS F13 a reagent name missing from the item cache is requested, then shown and stored")

-- F14: close with PB's X, then reopen
TS_CALLS = {}
TSF.frame:Hide()
FLUSH()
EXPECT(called("CloseTradeSkill") and TS.open == nil, "closing PB did not close the profession")
EXPECT(not TSF.frame:IsShown(), "PB still shown")
C_TradeSkillUI.OpenTradeSkill(165)
TS_LIST_READY()
FLUSH()
EXPECT(TSF.frame:IsShown() and st.profName == "Leatherworking", "reopen failed")
EXPECT(not ProfessionsFrame:IsShown(), "Blizzard's window showed on reopen")
print("  PASS F14 PB's close closes the profession; reopening works and Blizzard's window stays hidden")

-- F15: rows the harvest has no example of (synthetic): a recipe that can
-- give no skill-up is grey whatever its tier; optional reagent slots are
-- left out; a second learned recipe with the same name is listed once
local T = C_TradeSkillUI
local realInfo, realSchem, realIDs = T.GetRecipeInfo, T.GetRecipeSchematic, T.GetAllRecipeIDs
T.GetRecipeInfo = function(id)
    local info = realInfo(id == 999001 and 2881 or id)
    if info and id == 2881 then info.canSkillUp = false end
    if info and id == 999001 then info.recipeID = 999001 end
    return info
end
T.GetRecipeSchematic = function(id, ...)
    local sch = realSchem(id, ...)
    if id == 2881 then
        sch.reagentSlotSchematics[#sch.reagentSlotSchematics + 1] =
            { required = false, reagentType = 0, quantityRequired = 1, reagents = { { itemID = 2320 } } }
    end
    return sch
end
T.GetAllRecipeIDs = function()
    local ids = realIDs()
    ids[#ids + 1] = 999001
    return ids
end
local win = S:ReadOpenWindow(false)
local n, lightRow = 0, nil
for _, row in ipairs(win.rows) do
    if row.name == "Light Leather" then n = n + 1; lightRow = row end
end
EXPECT(n == 1 and lightRow.recipeID == 2881, "Light Leather listed " .. n .. " times")
EXPECT(lightRow.difficulty == "trivial" and S:GetRowState(2881) == "trivial", "no-skill-up recipe not grey")
EXPECT(#lightRow.reagents == 1, "optional reagent slot listed")
T.GetRecipeInfo, T.GetRecipeSchematic, T.GetAllRecipeIDs = realInfo, realSchem, realIDs
print("  PASS F15 no-skill-up recipe is grey, optional reagents left out, a duplicate name is listed once")

-- F16: ProfessionsFrame is also the profession book (the K key): PB lets it
-- through, on its book page and in Blizzard's spot, only while no profession
-- is open, and takes it down quietly when a profession opens from it
ToggleProfessionsBook()
EXPECT(not ProfessionsFrame:IsShown(), "the book opened over PB's open profession")
TSF.frame:Hide()
FLUSH()
EXPECT(TS.open == nil, "profession still open")
ToggleProfessionsBook()
EXPECT(ProfessionsFrame:IsShown(), "K did not open the profession book")
EXPECT(ProfessionsFrame.BookPage:IsShown() and not ProfessionsFrame.CraftingPage:IsShown(),
       "the book opened on the empty recipe page")
EXPECT(ProfessionsFrame:GetNumPoints() > 0, "the book has no position")
TS_CALLS = {}
C_TradeSkillUI.OpenTradeSkill(165)
EXPECT(not ProfessionsFrame:IsShown(), "the book stayed up when a profession opened from it")
EXPECT(TS.open == "Leatherworking" and not called("CloseTradeSkill"), "hiding the book closed the profession")
TS_LIST_READY()
FLUSH()
EXPECT(TSF.frame:IsShown() and st.profName == "Leatherworking", "PB did not take the profession")
TSF.frame:Hide()
FLUSH()
ToggleProfessionsBook()
ToggleProfessionsBook()
EXPECT(not ProfessionsFrame:IsShown(), "K did not close the book")
print("  PASS F16 K opens the profession book (book page, Blizzard's spot) when no profession is open; a profession opened from it goes to PB without closing")

-- F17: m4ru's 2026-09-26 run. Once any profession has been open, every
-- later show of Blizzard's frame made its right-hand profession tabs cast
-- their spells, so K reopened the last tab's profession (Cooking) in PB
-- instead of showing the book; and K did not close PB's window
ToggleProfessionsBook()
C_TradeSkillUI.OpenTradeSkill(185)
TS_LIST_READY()
FLUSH()
EXPECT(st.profName == "Cooking" and TSF.frame:IsShown(), "Cooking from the book did not open in PB")
TSF.frame:Hide()
FLUSH()
TS_CALLS = {}
ToggleProfessionsBook()
FLUSH()
EXPECT(not called("OpenTradeSkill"), "showing the book opened a profession: " .. table.concat(TS_CALLS, ", "))
EXPECT(ProfessionsFrame:IsShown() and ProfessionsFrame.BookPage:IsShown(), "K did not show the book")
EXPECT(not TSF.frame:IsShown(), "PB opened on K")
ToggleProfessionsBook()
C_TradeSkillUI.OpenTradeSkill(165)
TS_LIST_READY()
FLUSH()
TS_CALLS = {}
ToggleProfessionsBook()
FLUSH()
EXPECT(not TSF.frame:IsShown() and called("CloseTradeSkill"), "K did not close PB's profession window")
EXPECT(not ProfessionsFrame:IsShown(), "K opened the book over the closing profession")
print("  PASS F17 after a profession was open, K shows the book and opens no profession; K closes PB's profession window")

-- F18: the bag scan reads the reagent bag. m4ru's 2026-09-27 run: Light
-- Leather in the Skinning Satchel (reagent bag slot) read 0 on the reagent
-- lines while the game said Can make 14
ProfBuddy.Scanner:ScanInventory()
local bags = DS:GetCharacter().inventory.bags
EXPECT(bags[2934] == 3, "backpack reagent not counted")
EXPECT(bags[2318] == 14, "reagent bag not counted: " .. tostring(bags[2318]))
print("  PASS F18 the bag scan counts the backpack and the reagent bag (bag 5)")

-- F19: Phase 4a, the Forever recipe data (Data/Forever, baked from build
-- 1.60.1.70009). Every profession loads through RecipeDB with well-formed
-- rows and no TBC data; the Missing list shows the recipes you do not know
-- with m4ru's captured learn levels; a recipe whose learn level is not
-- known yet shows "?" without an error
local RDB = ProfBuddy.RecipeDB
local nProf, nRec, unknownLearn = 0, 0, nil
local METHODS = { trainer = true, automatic = true, undetermined = true }
for prof, recipes in pairs(RDB.data) do
    nProf = nProf + 1
    for name, r in pairs(recipes) do
        nRec = nRec + 1
        EXPECT(type(r.spellID) == "number" and type(r.itemID) == "number", prof .. "/" .. name .. " ids")
        local sr = r.skillRange
        if sr then
            EXPECT(sr[2] <= sr[3] and sr[3] <= sr[4], prof .. "/" .. name .. " range order")
            EXPECT((sr[1] == false) == (r.skillReq == nil), prof .. "/" .. name .. " orange vs skillReq")
            -- orange above yellow is real on Forever (28 recipes, e.g. Basic
            -- Campfire: taught at 20, yellow at 1), so it is not checked
            if sr[1] == false and prof == "Leatherworking" and not unknownLearn then unknownLearn = name end
        end
        for _, g in ipairs(r.reagents or {}) do
            EXPECT(type(g.name) == "string" and g.name ~= "", prof .. "/" .. name .. " reagent name")
        end
        EXPECT(r.sources and METHODS[r.sources[1].method], prof .. "/" .. name .. " source")
    end
end
-- 2354 at the launch build 1.60.1.70790 (Enchant Boots - Speed, and Gray
-- Leather Boots as its own recipe); 13 and 2348 without Comprehension (the
-- mage's spellbook skill, 7 entries), which has no profession window;
-- 2348 from build 1.60.1.71139 (Centaur Hoofwarmers); 2350 with the
-- hotfixes to 2026-12-14 (Ez-Thro and High-Yield Radiation Bomb);
-- 2356 from build 1.60.1.71619 (Blessed Moonwell Water, Dark Iron Brazier,
-- Wisplight Lantern, Moongazer's Lens, Drums of Glory, Shroud of Stars)
EXPECT(nProf == 13 and nRec == 2356, "expected 13 professions / 2356 recipes, got " .. nProf .. " / " .. nRec)
-- Tanning and Gardening open the Skinning and Herbalism windows; they are
-- not recipes (the game does not list them)
EXPECT(RDB.data.Skinning.Tanning == nil and RDB.data.Herbalism.Gardening == nil, "a profession window spell baked as a recipe")
EXPECT(not RDB.data.Smelting and not RDB.data.Jewelcrafting, "TBC data loaded on Forever")
EXPECT(RDB.spellToRecipe[2881] and RDB.spellToRecipe[2881].recipeName == "Light Leather", "spell index")
C_TradeSkillUI.OpenTradeSkill(165)
TS_LIST_READY()
FLUSH()
local unknown = TSF:GetUnknownForView()
EXPECT(count(unknown) == count(RDB.data.Leatherworking) - 6, "Missing list count " .. count(unknown))
EXPECT(not unknown["Light Leather"], "a known recipe is in the Missing list")
EXPECT(unknown["Handstitched Leather Pants"].skillReq == 15 and unknown["Embossed Leather Boots"].skillReq == 50,
       "captured learn levels not used")
EXPECT(unknownLearn and unknown[unknownLearn], "no Leatherworking recipe with an unknown learn level to check")
st.showTab = "missing"
st.searchText = unknownLearn:lower()   -- so its list row is one of the rows drawn
local ok2, err2 = pcall(function()
    TSF:RefreshRecipeList()
    st.selected = unknownLearn
    TSF:RefreshDetailPanel()
    TSF:UpdateListRows()
end)
EXPECT(ok2, "Missing view with an unknown learn level errored: " .. tostring(err2))
local drawn = false
for _, r in ipairs(st.recipes) do if r.name == unknownLearn then drawn = true end end
EXPECT(drawn, "the unknown-learn recipe was not in the drawn list")
st.showTab, st.searchText = "known", ""
-- a KNOWN recipe whose learn level is unknown draws its "(?-grey)" range
local ll = RDB.data.Leatherworking["Light Leather"]
local keepOrange, keepReq = ll.skillRange[1], ll.skillReq
ll.skillRange[1], ll.skillReq = false, nil
st.searchText = "light leather"
local ok3, err3 = pcall(function()
    TSF:RefreshRecipeList()
    TSF:UpdateListRows()
end)
ll.skillRange[1], ll.skillReq, st.searchText = keepOrange, keepReq, ""
TSF:RefreshRecipeList()
EXPECT(ok3, "a known recipe with an unknown learn level errored: " .. tostring(err3))
print("  PASS F19 Forever data: 14 professions, 2352 recipes, well-formed, no TBC data; Missing list uses captured learn levels; unknown learn level (" .. unknownLearn .. ") shows without error")

-- F20: Phase 4b, the trainer scan (Knowledge.lua), fed m4ru's real Thunder
-- Bluff captures (tests/forever_trainer.lua). A profession trainer's every
-- recipe is recorded with its learn level and the trainer, including known
-- ones that only show with the "used" filter on; the filters go back after;
-- profession ranks and a weapon master are left alone; a recorded learn
-- level replaces the data's on the Missing list, in Learnable Now and in the
-- detail panel, whose Source line names the trainer
dofile("tests/forever_trainer.lua")
local KN = ProfBuddy.Knowledge
EXPECT(KN, "Knowledge module missing")
ProfBuddyDB.knowledge = nil
TRAINER_FILTER_CALLS = {}
TRAINER_OPEN(11869)                 -- Ansekhwa, weapon master
FLUSH()
EXPECT(#TRAINER_FILTER_CALLS == 0, "a weapon master's filters were changed")
EXPECT(ProfBuddyDB.knowledge == nil, "a weapon master was recorded")
TRAINER_CLOSE()

-- a trainer closed before the capture is left alone
TRAINER_OPEN(3008)
TRAINER_CLOSE()
FLUSH()
EXPECT(#TRAINER_FILTER_CALLS == 0 and ProfBuddyDB.knowledge == nil, "a closed trainer was scanned")

-- the filters switch on and back inside the capture, so the window never
-- shows the change
TRAINER_OPEN(3008)                  -- Mak, Leatherworking
EXPECT(#TRAINER_FILTER_CALLS == 0, "filters changed before the capture")
FLUSH()
EXPECT(table.concat(TRAINER_FILTER_CALLS, ",") == "used=true,used=false",
       "filter calls: " .. table.concat(TRAINER_FILTER_CALLS, ","))
EXPECT(TRAINER_FILTER.used == false and TRAINER_FILTER.available and TRAINER_FILTER.unavailable,
       "trainer filters not put back")
local K = ProfBuddyDB.knowledge
local nMak = 0
for _, sv in ipairs(TRAINERS[3008].services) do
    if RDB.spellToRecipe[sv.id] then
        nMak = nMak + 1
        local e = K[sv.id]
        EXPECT(e and e.learnLevel == sv.rank, sv.name .. " learn level " .. tostring(e and e.learnLevel))
        local t = e.teachers[3008]
        EXPECT(t and t.name == "Mak" and t.zone == "Thunder Bluff" and t.faction == "Horde", sv.name .. " teacher")
    else
        EXPECT(K[sv.id] == nil, sv.name .. " (not a recipe) was recorded")
    end
end
EXPECT(nMak == 16, "expected Mak's 16 recipes in the data, got " .. nMak)
TRAINER_CLOSE()
TRAINER_OPEN(7089)                  -- Mooranta, Skinning
FLUSH()
EXPECT(K[1229517] and K[1229517].learnLevel == 20, "Camp Chair (known, used filter) not recorded")
EXPECT(K[8617] == nil and K[8613] == nil, "a Skinning rank was recorded")
TRAINER_CLOSE()
-- Vhan, Tailoring: this character has no Tailoring, and every Tailoring
-- recipe he lists is still recorded (the capture came from such a character)
EXPECT(not DS:GetProfession(nil, "Tailoring"), "the test character knows Tailoring")
TRAINER_OPEN(11051)
FLUSH()
local nVhan = 0
for _, sv in ipairs(TRAINERS[11051].services) do
    if RDB.spellToRecipe[sv.id] then
        nVhan = nVhan + 1
        local e = K[sv.id]
        EXPECT(e and e.learnLevel == sv.rank and e.teachers[11051] and e.teachers[11051].name == "Vhan",
               sv.name .. " (Tailoring) not recorded")
    else
        EXPECT(K[sv.id] == nil, sv.name .. " (not a recipe) was recorded")
    end
end
EXPECT(nVhan == 24, "expected Vhan's 24 recipes in the data, got " .. nVhan)
EXPECT(K[3908] == nil, "Apprentice Tailoring was recorded")
TRAINER_CLOSE()

-- a recorded learn level replaces the data's: a Leatherworking recipe whose
-- learn level the data does not know, taught at 1 by a test trainer
local unk = RDB.data.Leatherworking[unknownLearn]
TRAINERS[90001] = { name = "Tester", tradeskill = true, services = {
    { id = unk.spellID, name = unknownLearn, type = "unavailable", skill = "Leatherworking", rank = 1 } } }
-- the summary line is a stub font string here, so read what is set on it
local keepSummary = TSF.summaryText
TSF.summaryText = { SetText = function(self, t) self.t = t end, GetText = function(self) return self.t end }
TSF:UpdateBottomBar()
local learnBefore = tonumber(TSF.summaryText:GetText():match("Learnable now: (%d+)"))
TRAINER_OPEN(90001)
FLUSH()
TRAINER_CLOSE()
EXPECT(K[unk.spellID].learnLevel == 1, "test trainer not recorded")
TSF:UpdateBottomBar()
local learnAfter = tonumber(TSF.summaryText:GetText():match("Learnable now: (%d+)"))
EXPECT(learnAfter == learnBefore + 1, "Learnable Now " .. tostring(learnBefore) .. " -> " .. tostring(learnAfter))
TSF.summaryText = keepSummary
st.showTab, st.searchText = "missing", unknownLearn:lower()
TSF:RefreshRecipeList()
local row
for _, r in ipairs(st.recipes) do if r.name == unknownLearn then row = r end end
EXPECT(row and row.skillReq == 1, "Missing row learn level " .. tostring(row and row.skillReq))
-- the detail panel's font strings are stubs here, so record what is set
local SHOWN = {}
for _, key in ipairs({ "detSkill", "detRange", "detSource" }) do
    rawset(TSF[key], "SetText", function(_, t) SHOWN[key] = t end)
end
local function shown(key) return type(SHOWN[key]) == "string" and SHOWN[key] or "" end
st.selected = unknownLearn
TSF:RefreshDetailPanel()
EXPECT(shown("detSkill"):find("Requires: 1 (learnable)", 1, true), "detail: " .. shown("detSkill"))
EXPECT(shown("detRange"):find("Orange: 1|r", 1, true), "detail range: " .. shown("detRange"))
EXPECT(shown("detSource"):find("Trainer - Tester (Thunder Bluff)", 1, true), "Source: " .. shown("detSource"))
EXPECT(unk.skillRange[1] == false and unk.skillReq == nil, "the static data was written to")
-- Mak's recipe names Mak
st.searchText = "handstitched leather pants"
TSF:RefreshRecipeList()
st.selected = "Handstitched Leather Pants"
TSF:RefreshDetailPanel()
EXPECT(shown("detSource"):find("Trainer - Mak (Thunder Bluff)", 1, true), "Source: " .. shown("detSource"))
-- the other faction's trainers are left out while their recipes are hidden
local pants = K[2153]
pants.teachers[1] = { name = "Aaron", zone = "Stormwind City", faction = "Alliance" }
local function trainerText(faction)
    local out = KN:MergeSources({ { method = "trainer" } }, 2153, faction)
    return out[1].detail
end
EXPECT(trainerText("Horde") == "Mak (Thunder Bluff)", "Alliance trainer shown to Horde")
EXPECT(trainerText() == "Mak (Thunder Bluff), Aaron (Stormwind City)", "all trainers: " .. tostring(trainerText()))
pants.teachers[1] = nil
-- a known recipe: the trainer on its Source line, and "Learned at" in
-- grey instead of a requirement
C_TradeSkillUI.OpenTradeSkill(393)
TS_LIST_READY()
FLUSH()
st.showTab, st.searchText = "known", ""
TSF:RefreshRecipeList()
st.selected = "Camp Chair"
TSF:RefreshDetailPanel()
EXPECT(shown("detSource"):find("Trainer - Mooranta (Thunder Bluff)", 1, true), "Camp Chair Source: " .. shown("detSource"))
EXPECT(shown("detSkill") == "|cff888888Learned at: 20|r", "Camp Chair: " .. shown("detSkill"))
C_TradeSkillUI.OpenTradeSkill(165)
TS_LIST_READY()
FLUSH()
st.showTab, st.searchText, st.selected = "known", "", nil
TSF:RefreshRecipeList()
print("  PASS F20 trainer scan: Mak's 16 recipes with his learn levels, known ones via the used filter switched on and back inside the capture, a trainer closed first left alone, Vhan's 24 Tailoring recipes on a character with no Tailoring, filters put back, ranks and a weapon master skipped; a recorded learn level drives the Missing row, Learnable Now and the detail panel; Source names the trainer; a known recipe says Learned at in grey")

-- F21: Phase 4c, vendors and recipe items (Knowledge.lua). A vendor's
-- recipe items are recorded against the recipes they teach, with where
-- and the price; a recipe item in your bags is noted; the Source line
-- shows two names at most, the current zone first then the most recent,
-- with the full list in its tooltip; a trainer window the player closed
-- before the capture is left alone
dofile("tests/forever_merchant.lua")
MERCHANT_OPEN(90101)
MERCHANT_CLOSE()
local bag = K[5244] and K[5244].vendors and K[5244].vendors[90101]
EXPECT(bag and bag.name == "Test Vendor" and bag.zone == "Thunder Bluff" and bag.itemID == 5083
       and bag.price == 1350 and bag.stock == 1, "Kodo Hide Bag vendor not recorded")
for _, id in ipairs({ 1226212, 1226211, 1226210 }) do
    EXPECT(K[id] and K[id].vendors and K[id].vendors[90101], "tinker " .. id .. " (shared recipe item) not recorded")
end
local leather = RDB.spellToRecipe[2881]
EXPECT(not (K[2881] and K[2881].vendors), "Light Leather (not a recipe item) recorded as a vendor recipe")
MERCHANT_OPEN(90102)
MERCHANT_CLOSE()
EXPECT(K[5244].vendors[90102] and K[5244].vendors[90102].zone == "Orgrimmar", "second vendor not recorded")

-- Source line: the vendors replace "Undetermined - Pattern: Kodo Hide Bag",
-- Thunder Bluff's first because the player is there
C_TradeSkillUI.OpenTradeSkill(165)
TS_LIST_READY()
FLUSH()
st.showTab, st.searchText = "missing", "kodo hide bag"
TSF:RefreshRecipeList()
st.selected = "Kodo Hide Bag"
TSF:RefreshDetailPanel()
EXPECT(shown("detSource") == "Source: |cffffff00Vendor - Test Vendor (Thunder Bluff), Other Vendor (Orgrimmar)|r",
       "Kodo Hide Bag Source: " .. shown("detSource"))
-- the most recently seen comes next; a third makes "and 1 more"
K[5244].vendors[90103] = { name = "Zeta Vendor", zone = "Durotar", faction = "Horde", seen = 9999 }
K[5244].vendors[90104] = { name = "Alliance Vendor", zone = "Stormwind City", faction = "Alliance", seen = 9999 }
TSF:RefreshDetailPanel()
EXPECT(shown("detSource") == "Source: |cffffff00Vendor - Test Vendor (Thunder Bluff), Zeta Vendor (Durotar), and 1 more|r",
       "three vendors: " .. shown("detSource"))
-- the tooltip lists every one of this faction's vendors, with the price
local tip = {}
rawset(GameTooltip, "AddLine", function(_, l) tip[#tip + 1] = l end)
rawset(GameTooltip, "SetOwner", function() end)
rawset(GameTooltip, "Show", function() end)
TSF.detSourceHover:GetScript("OnEnter")(TSF.detSourceHover)
local tipText = table.concat(tip, "\n")
EXPECT(tip[1] == "|cffffff00Vendors|r" and #tip == 4, "tooltip: " .. tipText)
EXPECT(tipText:find("Test Vendor - Thunder Bluff  MONEY:1350", 1, true) and tipText:find("Other Vendor - Orgrimmar", 1, true)
       and tipText:find("Zeta Vendor - Durotar", 1, true) and not tipText:find("Alliance", 1, true), "tooltip: " .. tipText)
K[5244].vendors[90103], K[5244].vendors[90104] = nil, nil

-- a recipe item in your bags: "Recipe item - Pattern: Guardian Belt"
BAGS[0][2] = { id = 4298, count = 1 }       -- Pattern: Guardian Belt
ProfBuddy.Scanner:ScanInventory()
BAGS[0][2] = nil
EXPECT(K[3775] and K[3775].items and K[3775].items[4298], "Pattern: Guardian Belt in the bags not noted")
EXPECT(DS:GetCharacter().inventory.bags[4298] == 1, "the bag scan itself changed")
st.searchText = "guardian belt"
TSF:RefreshRecipeList()
st.selected = "Guardian Belt"
TSF:RefreshDetailPanel()
EXPECT(shown("detSource") == "Source: |cff888888Recipe item - Pattern: Guardian Belt|r", "Guardian Belt Source: " .. shown("detSource"))
-- the list row says the same (m4ru 2026-09-29: Kodo Hide Bag's row read
-- "Undetermined" while its detail panel read "Recipe item")
local beltRow
for i, row in ipairs(TSF.listRows) do
    rawset(row.rightText, "SetText", function(_, t) if type(t) == "string" and t:find("Recipe item", 1, true) then beltRow = t end end)
end
TSF:UpdateListRows()
EXPECT(beltRow and beltRow:find("Recipe item", 1, true) and not beltRow:find("Undetermined", 1, true),
       "Guardian Belt row: " .. tostring(beltRow))
tip = {}
TSF.detSourceHover:GetScript("OnEnter")(TSF.detSourceHover)
EXPECT(tip[1] == "|cff888888Recipe item seen in your bags|r", "bag tooltip: " .. table.concat(tip, "\n"))
-- a recipe nothing was seen for keeps the data's Source line and no tooltip
st.searchText = "azure gustwoven belt"
TSF:RefreshRecipeList()
st.selected = "Azure Gustwoven Belt"
TSF:RefreshDetailPanel()
EXPECT(shown("detSource") == "Source: |cff888888Undetermined - Pattern: Azure Gustwoven Belt|r", "untouched Source: " .. shown("detSource"))
tip = {}
TSF.detSourceHover:GetScript("OnEnter")(TSF.detSourceHover)
EXPECT(#tip == 0, "a tooltip for a recipe nothing was seen for")
-- with no recipe selected, hovering shows nothing
st.searchText = "kodo hide bag"
TSF:RefreshRecipeList()
st.selected = "Kodo Hide Bag"
TSF:RefreshDetailPanel()
tip = {}
TSF.detSourceHover:GetScript("OnEnter")(TSF.detSourceHover)
EXPECT(#tip > 0, "no tooltip for Kodo Hide Bag")
st.selected = nil
TSF:RefreshDetailPanel()
tip = {}
TSF.detSourceHover:GetScript("OnEnter")(TSF.detSourceHover)
EXPECT(#tip == 0, "the tooltip outlived its recipe")

-- a trainer window the player closed before the capture is left alone,
-- even if the game has not said the trainer closed yet
TRAINER_FILTER_CALLS = {}
TRAINER_OPEN(3008)
ClassTrainerFrame:Hide()
FLUSH()
EXPECT(#TRAINER_FILTER_CALLS == 0, "a closed trainer window had its filters switched")
TRAINER_CLOSE()
-- without Blizzard's trainer window (another addon's instead), the game's
-- closed event alone stops the capture
local blizzardWindow = ClassTrainerFrame
ClassTrainerFrame = nil
TRAINER.open = 3008
FIRE("TRAINER_SHOW")
TRAINER.open = nil
FIRE("TRAINER_CLOSED")
FLUSH()
ClassTrainerFrame = blizzardWindow
EXPECT(#TRAINER_FILTER_CALLS == 0, "a closed trainer had its filters switched")
st.showTab, st.searchText, st.selected = "known", "", nil
TSF:RefreshRecipeList()
print("  PASS F21 vendors: recipe items recorded with where, price and stock (one item teaching three recipes too), others skipped; bag recipe items noted; Source line two names, here first then newest, other faction left out, full list in its tooltip; a closed trainer window left alone")

-- F22: the round after 4c. The list row and the Source filter use the
-- same sources as the detail panel, trainers and vendors seen included;
-- a recipe that comes with the profession keeps its own learn level
-- whatever a trainer lists (Basic Campfire); the bank is Forever's tab
-- bank, never the keyring or the reagent bag
st.showTab, st.searchText, st.selected = "missing", "", nil
st.filterSource = "Vendor"
TSF:RefreshRecipeList()
local inVendor = {}
for _, r in ipairs(st.recipes) do if not r.isHeader then inVendor[r.name] = true end end
EXPECT(inVendor["Kodo Hide Bag"], "the Vendor filter misses a recipe with a seen vendor")
EXPECT(not inVendor["Azure Gustwoven Belt"], "the Vendor filter shows a recipe no vendor was seen for")
st.filterSource = "All"
st.searchText = "kodo hide bag"
TSF:RefreshRecipeList()
local rowText = {}
for i, row in ipairs(TSF.listRows) do
    rawset(row.rightText, "SetText", function(_, t) rowText[i] = t end)
end
TSF:UpdateListRows()
local kodoRow
for _, t in pairs(rowText) do
    if type(t) == "string" and t:find("Vendor", 1, true) then kodoRow = t end
end
EXPECT(kodoRow == "|cffffff00Vendor|r |cffff4444[35]|r", "Kodo Hide Bag row: " .. tostring(kodoRow))

-- Basic Campfire comes with Cooking at 1; the Cooking trainer's 20 is
-- ignored for it, and still counts for a trainer recipe
local camp = RDB.data.Cooking["Basic Campfire"]
EXPECT(camp.skillReq == 1 and camp.learnFrom == "automatic" and camp.skillRange[1] == 1
       and camp.sources[1].method == "automatic", "Basic Campfire data")
EXPECT(RDB.data.Tailoring["Linen Bag"].skillReq == 1, "Linen Bag data")
ProfBuddyDB.knowledge[1229737] = { learnLevel = 20 }
EXPECT(KN:LearnLevel(1229737) == nil, "a trainer's 20 overrides Basic Campfire")
EXPECT(KN:LearnLevel(2153) == 15, "a trainer recipe lost its recorded learn level")

-- the bank: purchased character tabs only
Enum.BankType = { Character = 0, Account = 2 }
C_Bank = { FetchPurchasedBankTabIDs = function(t) return t == 0 and { 6, 7, 12 } or {} end }
BAGS[-1] = { [1] = { id = 5396, count = 1 } }     -- keyring
BAGS[6]  = { [1] = { id = 2589, count = 5 } }     -- Linen Cloth, tab 1
BAGS[12] = { [1] = { id = 2589, count = 3 }, [2] = { id = 2592, count = 2 } }  -- tab 7
FIRE("BANKFRAME_OPENED")
local bank = DS:GetCharacter().inventory.bank
EXPECT(bank[2589] == 8 and bank[2592] == 2, "bank tabs not counted: " .. tostring(bank[2589]))
EXPECT(bank[2318] == nil, "the reagent bag counted as bank")
EXPECT(bank[5396] == nil, "the keyring counted as bank")
-- a deposit shows up through BAG_UPDATE while the bank is open
BAGS[7] = { [1] = { id = 2592, count = 4 } }
FIRE("BAG_UPDATE", 7)
FLUSH()
bank = DS:GetCharacter().inventory.bank
EXPECT(bank[2592] == 6, "a deposit was not rescanned: " .. tostring(bank[2592]))
-- the bank shut: a bag change does not wipe it
FIRE("BANKFRAME_CLOSED")
FIRE("BAG_UPDATE", 0)
FLUSH()
EXPECT(DS:GetCharacter().inventory.bank[2592] == 6, "the stored bank was wiped with the bank shut")
BAGS[-1], BAGS[6], BAGS[7], BAGS[12] = nil, nil, nil, nil
st.showTab, st.searchText = "known", ""
TSF:RefreshRecipeList()
print("  PASS F22 list row and Source filter use seen vendors; Basic Campfire and Linen Bag learned at 1 and a trainer's 20 ignored; bank = purchased character tabs, not the keyring or reagent bag, rescanned on BAG_UPDATE while open, kept while shut")

-- F23: a selected Missing recipe stays selected when a filter hides it
-- (m4ru 2026-09-27: Longjaw Mud Snapper went blank while he switched the
-- Skill Up filter). Missing recipes are never in allRecipes, so only the
-- profession's data can tell PB the recipe still exists
C_TradeSkillUI.OpenTradeSkill(165)
TS_LIST_READY()
FLUSH()
local detailCleared = 0
local clear = TSF.ClearDetailPanel
st.showTab, st.searchText, st.filterDiff = "missing", "azure gustwoven belt", "All"
TSF:RefreshRecipeList()
st.selected = "Azure Gustwoven Belt"
TSF:RefreshDetailPanel()
TSF.ClearDetailPanel = function(...) detailCleared = detailCleared + 1; return clear(...) end
for _, o in ipairs(TSF.sourceDropdown.optionBtns) do
    if o.value == "Vendor" then o:GetScript("OnClick")(o) end
end
TSF.ClearDetailPanel = clear
local listed = false
for _, r in ipairs(st.recipes) do if r.name == "Azure Gustwoven Belt" then listed = true end end
EXPECT(st.filterSource == "Vendor" and not listed, "the Vendor filter did not hide the belt; the test proves nothing")
EXPECT(st.selected == "Azure Gustwoven Belt", "a filtered-out Missing recipe lost its selection")
EXPECT(detailCleared == 0, "the detail panel was cleared")
-- the game's own list updates keep coming while it is hidden (m4ru
-- 2026-09-27: it went blank "on its own"); each redraws the detail panel,
-- which must keep the hidden recipe, and so must the craft bar
local shownName
rawset(TSF.detName, "SetText", function(_, t) shownName = t end)
TS_LIST_READY()
FLUSH()
EXPECT(st.selected == "Azure Gustwoven Belt" and shownName == "Azure Gustwoven Belt",
       "a list update blanked the hidden recipe's detail panel: " .. tostring(shownName))
EXPECT(TSF:GetSelectedRecipe() and TSF:GetSelectedRecipe().name == "Azure Gustwoven Belt", "the craft bar lost the recipe")
-- back to All: listed again, still selected
for _, o in ipairs(TSF.sourceDropdown.optionBtns) do
    if o.value == "All" then o:GetScript("OnClick")(o) end
end
listed = false
for _, r in ipairs(st.recipes) do if r.name == "Azure Gustwoven Belt" then listed = true end end
EXPECT(listed and st.selected == "Azure Gustwoven Belt", "not listed and selected after All")
-- a recipe that is really gone still clears
st.selected = "No Such Recipe"
TSF:RefreshRecipeList()
EXPECT(st.selected == nil, "a recipe the profession does not have kept the selection")
st.showTab, st.searchText, st.filterDiff = "known", "", "All"
TSF:RefreshRecipeList()
print("  PASS F23 a Missing recipe hidden by a filter stays selected and its detail panel stays, through the game's list updates too; a recipe the profession lacks still clears")

-- F24: the filters split (m4ru 2026-09-27: the Skill Up dropdown held only
-- sources in the Missing view). Skill Up lists skill-up colors and shows
-- in Known and All; Source lists sources and shows in Missing and All.
-- Changing the View keeps the selected recipe when the new view has it
C_TradeSkillUI.OpenTradeSkill(165)
TS_LIST_READY()
FLUSH()
local function values(dd)
    local out = {}
    for _, o in ipairs(dd.optionBtns) do if o:IsShown() ~= false then out[#out + 1] = o.value end end
    return table.concat(out, ",")
end
local function pick(dd, v)
    for _, o in ipairs(dd.optionBtns) do if o.value == v then o:GetScript("OnClick")(o); return end end
    for i, o in ipairs(TSF.viewDropdown.optionBtns) do
        if dd == TSF.viewDropdown and o.value:match("^" .. v) then o:GetScript("OnClick")(o); return end
    end
    error("no option " .. v)
end
EXPECT(values(TSF.diffDropdown) == "All,No Gray,Orange,Yellow,Green,Gray", "Skill Up options: " .. values(TSF.diffDropdown))
EXPECT(values(TSF.sourceDropdown) == "All,Trainer,Vendor,Drop,Quest,Reputation,Discovery,Automatic,Undetermined",
       "Source options: " .. values(TSF.sourceDropdown))
st.searchText = ""
pick(TSF.viewDropdown, "Known")
EXPECT(TSF.diffDropdown:IsShown() and not TSF.sourceDropdown:IsShown(), "Known view: Skill Up only")
pick(TSF.viewDropdown, "Missing")
EXPECT(not TSF.diffDropdown:IsShown() and TSF.sourceDropdown:IsShown(), "Missing view: Source only")
pick(TSF.viewDropdown, "All")
EXPECT(TSF.diffDropdown:IsShown() and TSF.sourceDropdown:IsShown(), "All view: both")
-- All view: a Skill Up color lists only known recipes, a Source only missing ones
local function listed()
    local known, missing = 0, 0
    for _, r in ipairs(st.recipes) do
        if not r.isHeader then if r.isKnown then known = known + 1 else missing = missing + 1 end end
    end
    return known, missing
end
pick(TSF.diffDropdown, "Orange")
local k, m = listed()
EXPECT(k > 0 and m == 0, "Skill Up Orange in All: " .. k .. " known, " .. m .. " missing")
pick(TSF.diffDropdown, "All")
pick(TSF.sourceDropdown, "Vendor")
k, m = listed()
EXPECT(k == 0 and m > 0, "Source Vendor in All: " .. k .. " known, " .. m .. " missing")
-- a Source pick waits while Known hides its dropdown, and applies again in Missing
pick(TSF.viewDropdown, "Known")
k, m = listed()
EXPECT(k == 6 and st.filterSource == "Vendor", "Known view filtered by Source: " .. k)
pick(TSF.viewDropdown, "Missing")
local kodo = false
for _, r in ipairs(st.recipes) do if r.name == "Kodo Hide Bag" then kodo = true end end
EXPECT(kodo and #st.recipes < 40, "Source Vendor not applied back in Missing")
-- and a Skill Up pick waits while Missing hides its dropdown
pick(TSF.sourceDropdown, "All")
pick(TSF.viewDropdown, "Known")
pick(TSF.diffDropdown, "Orange")
pick(TSF.viewDropdown, "Missing")
k, m = listed()
EXPECT(m > 100 and st.filterDiff == "Orange", "Missing view filtered by Skill Up: " .. m)
pick(TSF.viewDropdown, "Known")
pick(TSF.diffDropdown, "All")
pick(TSF.viewDropdown, "Missing")
pick(TSF.sourceDropdown, "Vendor")
-- the View change keeps a selection the new view has, and clears one it lacks
st.selected = "Kodo Hide Bag"
TSF:RefreshDetailPanel()
local name
rawset(TSF.detName, "SetText", function(_, t) name = t end)
pick(TSF.viewDropdown, "All")
EXPECT(st.selected == "Kodo Hide Bag" and name == "Kodo Hide Bag", "Missing -> All lost the recipe: " .. tostring(name))
pick(TSF.viewDropdown, "Known")
EXPECT(st.selected == nil, "Known kept a recipe it does not have")
pick(TSF.sourceDropdown, "All")
st.selected = "Light Leather"
pick(TSF.viewDropdown, "All")
EXPECT(st.selected == "Light Leather" and name == "Light Leather", "Known -> All lost the recipe")
pick(TSF.viewDropdown, "Known")
EXPECT(st.selected == "Light Leather", "All -> Known lost a known recipe")
print("  PASS F24 Skill Up (colors; Known and All) and Source (sources; Missing and All) are separate; each filters its own recipes; a View change keeps a selection the new view has and clears one it lacks")

-- F25: Phase 4d. The first profession open asks Show everything or Learn
-- as you go (Escape asks again next session); Learn as you go lists only
-- recipes seen at a trainer, a vendor or in the bags, and the counts
-- follow; keep alts separate counts only what a character saw itself,
-- while a record from before 4d still counts for everyone; Settings
-- carries both controls on its title line
local S = ProfBuddyDB.settings
S.foreverRecipes, S.foreverAltsSeparate = nil, nil
KN._asked = nil
local shownPopup
StaticPopupDialogs = {}
StaticPopup_Show = function(which) shownPopup = which end
TS_REOPEN(165)
TS_LIST_READY()
FLUSH()
EXPECT(shownPopup == "PROFBUDDY_FOREVER_RECIPES", "no first-open prompt")
local dlg = StaticPopupDialogs.PROFBUDDY_FOREVER_RECIPES
EXPECT(dlg.button1 == "Show everything" and dlg.button2 == "Learn as you go", "prompt buttons")
EXPECT(dlg.text:find("You can change this later in Settings.", 1, true), "prompt text")
dlg.OnEscape()
EXPECT(S.foreverRecipes == nil, "Escape picked a mode")
shownPopup = nil
C_TradeSkillUI.CloseTradeSkill()
C_TradeSkillUI.OpenTradeSkill(165)
TS_LIST_READY()
FLUSH()
EXPECT(shownPopup == nil, "asked twice in one session")
-- not asked yet = Show everything
local all = count(RDB:GetAllUnknownRecipes(nil, "Leatherworking"))
EXPECT(count(RDB:GetUnknownRecipes(nil, "Leatherworking")) == all, "unpicked is not Show everything")
dlg.OnAccept()
EXPECT(S.foreverRecipes == "all", "Show everything not saved")
dlg.OnCancel()
EXPECT(S.foreverRecipes == "seen", "Learn as you go not saved")
local seen = RDB:GetUnknownRecipes(nil, "Leatherworking")
EXPECT(seen["Handstitched Leather Pants"] and seen["Kodo Hide Bag"] and seen["Guardian Belt"],
       "a trainer, vendor or bag recipe is missing from Learn as you go")
EXPECT(not seen["Azure Gustwoven Belt"] and count(seen) < all, "an unseen recipe is listed")
local keep = TSF.summaryText
local sumText
TSF.summaryText = { SetText = function(_, t) sumText = t end }
TSF:UpdateBottomBar()
TSF.summaryText = keep
EXPECT(sumText:find("Missing: " .. count(seen), 1, true), "Missing count: " .. sumText)
-- keep alts separate
local me, other = ProfBuddy:PlayerKey(), "Other-Forever"
local pants = RDB.data.Leatherworking["Handstitched Leather Pants"].spellID
EXPECT(K[pants].seenBy and K[pants].seenBy[me], "a record did not note who saw it")
local legacy = RDB.data.Leatherworking["Embossed Leather Boots"].spellID
K[legacy] = { learnLevel = 50 }                     -- recorded before 4d
S.foreverAltsSeparate = true
EXPECT(KN:Seen(pants, me) and not KN:Seen(pants, other), "separate alts: another character saw Mak's recipe")
EXPECT(KN:Seen(legacy, other), "a record from before 4d stopped counting for another character")
EXPECT(not RDB:GetUnknownRecipes(other, "Leatherworking")["Handstitched Leather Pants"],
       "separate alts: another character's Missing list has it")
-- recording again keeps an old record everyone's
TRAINERS[90002] = { name = "Again", tradeskill = true, services = {
    { id = legacy, name = "Embossed Leather Boots", type = "unavailable", skill = "Leatherworking", rank = 50 } } }
TRAINER_OPEN(90002); FLUSH(); TRAINER_CLOSE()
EXPECT(K[legacy].seenBy["*"] and K[legacy].seenBy[me] and KN:Seen(legacy, other), "re-recording took an old record away from others")
S.foreverAltsSeparate = false
EXPECT(KN:Seen(pants, other), "shared alts: another character does not see Mak's recipe")
-- Settings: the title-line controls follow the mode
TSF:OpenSettings("main")
EXPECT(TSF.foreverModeDD and TSF.foreverAltsCB, "no Forever controls in Settings")
TSF:UpdateForeverSettings()
EXPECT(TSF.foreverAltsCB:IsShown(), "alts box hidden under Learn as you go")
for _, o in ipairs(TSF.foreverModeDD.optionBtns) do
    if o.value == "Show everything" then o:GetScript("OnClick")(o) end
end
EXPECT(S.foreverRecipes == "all" and not TSF.foreverAltsCB:IsShown(), "Show everything from Settings")
EXPECT(count(RDB:GetUnknownRecipes(nil, "Leatherworking")) == all, "Show everything does not list everything")
for _, o in ipairs(TSF.foreverModeDD.optionBtns) do
    if o.value == "Learn as you go" then o:GetScript("OnClick")(o) end
end
EXPECT(S.foreverRecipes == "seen" and TSF.foreverAltsCB:IsShown(), "Learn as you go from Settings")
-- the stub check box always reads unchecked; tick it for real
rawset(TSF.foreverAltsCB, "GetChecked", function() return true end)
TSF.foreverAltsCB:GetScript("OnClick")(TSF.foreverAltsCB)
EXPECT(S.foreverAltsSeparate == true, "alts box does not save")
S.foreverRecipes, S.foreverAltsSeparate = "all", false
-- the board-post alert dropdown shows the setting and saves a choice
EXPECT(S.boardAlert == "known" and TSF.boardAlertDD
       and TSF.boardAlertDD.selectedValue == "Only recipes I know", "board alert dropdown does not show the default")
for _, o in ipairs(TSF.boardAlertDD.optionBtns) do
    if o.value == "Recipes I or my alts know" then o:GetScript("OnClick")(o) end
end
EXPECT(S.boardAlert == "alts", "board alert dropdown does not save: " .. tostring(S.boardAlert))
for _, o in ipairs(TSF.boardAlertDD.optionBtns) do
    if o.value == "Off" then o:GetScript("OnClick")(o) end
end
EXPECT(S.boardAlert == "off", "board alert Off does not save")
S.boardAlert = "known"
print("  PASS F25 first-open prompt (Escape asks again next session); Learn as you go lists only seen recipes and the counts follow; separate alts count their own sightings, pre-4d records stay everyone's; Settings title-line controls; the board-post alert dropdown")

-- F26: Phase 4e, sharing sightings (COMM_REV 8). After a rev-8 peer's
-- SYNC_DATA, PB asks once a session (KNOW_REQ, whisper, BULK) with our
-- professions; a KNOW_REQ is answered with our own records for the asked
-- professions only, rate-limited, never with sharing off; a KNOW_DATA is
-- taken only in answer to our request, sanitized, capped, stored per peer;
-- reads merge it (own learn level first, else the most recent peer's;
-- trainers and vendors from both, "(from <name>)" in the tooltip; a peer's
-- sighting counts as seen); removing the contact or 30 days drops it
local Comm = ProfBuddy.Comm
local AS = LibStub("AceSerializer-3.0")
EXPECT(ProfBuddy.COMM_REV == 13, "COMM_REV is " .. tostring(ProfBuddy.COMM_REV))
local SENT = {}
local realWhisper = Comm.SendWhisper
Comm.SendWhisper = function(_, t, d, target, prio) SENT[#SENT + 1] = { t = t, d = d, to = target, prio = prio } end
local function deliver(from, msg) Comm:OnMessageReceived("PBuddy", AS:Serialize(msg), "WHISPER", from) end
local function sentOf(t) local out = {} for _, m in ipairs(SENT) do if m.t == t then out[#out + 1] = m end end return out end
local FRIEND, OTHER = "Friend-Forever", "Other-Forever"
ProfBuddyDB.contacts[FRIEND] = { trusted = true, autoSync = false, lastSync = 0 }
ProfBuddyDB.contacts[OTHER] = { trusted = true, autoSync = false, lastSync = 0 }
local syncData = { _type = "SYNC_DATA", _commrev = 8, class = "HUNTER", level = 6,
                   faction = "Horde", professions = {}, partial = true }

-- asks after a rev-8 SYNC_DATA, once; a rev-7 peer is never asked
deliver(OTHER, { _type = "SYNC_DATA", _commrev = 7, class = "MAGE", level = 6, faction = "Horde",
                 professions = {}, partial = true })
EXPECT(#sentOf("KNOW_REQ") == 0, "a rev-7 peer was asked for knowledge")
deliver(FRIEND, syncData)
local req = sentOf("KNOW_REQ")
EXPECT(#req == 1 and req[1].to == FRIEND and req[1].prio == "BULK", "no KNOW_REQ after a rev-8 SYNC_DATA")
EXPECT(req[1].d.since == 0 and table.concat(req[1].d.profs, ",") == "Cooking,Enchanting,Leatherworking,Mining,Skinning",
       "KNOW_REQ profs: " .. table.concat(req[1].d.profs, ","))
deliver(FRIEND, syncData)
EXPECT(#sentOf("KNOW_REQ") == 1, "asked twice in one session")

-- serving: our own records for the asked professions, then a cooldown
deliver(FRIEND, { _type = "KNOW_REQ", since = 0, profs = { "Leatherworking" } })
local out = sentOf("KNOW_DATA")
EXPECT(#out == 1 and out[1].to == FRIEND and out[1].prio == "BULK", "KNOW_REQ not answered")
local share = out[1].d
EXPECT(share.r[2153] and share.r[2153].l == 15 and #share.npcs > 0, "Mak's Handstitched Leather Pants not shared")
EXPECT(K[1229517] and share.r[1229517] == nil, "a Skinning record (Camp Chair) went to a Leatherworking request")
local makIdx
for i, n in ipairs(share.npcs) do if n[2] == "Mak" then makIdx = i end end
EXPECT(makIdx and share.npcs[makIdx][1] == 3008 and share.npcs[makIdx][3] == "Thunder Bluff", "Mak's NPC row")
deliver(FRIEND, { _type = "KNOW_REQ", since = 0, profs = { "Leatherworking" } })
EXPECT(#sentOf("KNOW_DATA") == 1, "a second KNOW_REQ inside the cooldown was answered")
Comm._knowServed[FRIEND] = nil
deliver(FRIEND, { _type = "KNOW_REQ", since = share.at, profs = { "Leatherworking" } })
out = sentOf("KNOW_DATA")
EXPECT(#out == 2 and next(out[2].d.r) == nil, "since did not cut the answer to newer records")
-- a new sighting after that passes the since cut
local realTime = time
time = function() return realTime() + 1000 end
TRAINER_OPEN(90002); FLUSH(); TRAINER_CLOSE()
Comm._knowServed[FRIEND] = nil
deliver(FRIEND, { _type = "KNOW_REQ", since = share.at, profs = { "Leatherworking" } })
out = sentOf("KNOW_DATA")
local newer = RDB.data.Leatherworking["Embossed Leather Boots"].spellID
EXPECT(#out == 3 and out[3].d.r[newer] and not out[3].d.r[2153], "a newer sighting did not pass the since cut")
time = realTime
-- directed messages only: a KNOW_REQ on the guild channel is ignored
Comm._knowServed[FRIEND] = nil
Comm:OnMessageReceived("PBuddy", AS:Serialize({ _type = "KNOW_REQ", since = 0, profs = { "Leatherworking" } }), "GUILD", FRIEND)
EXPECT(#sentOf("KNOW_DATA") == 3, "a KNOW_REQ on the guild channel was answered")
-- a guild-tier peer pays from the guild serve budget
local realTier = Comm.TrustLevel
Comm.TrustLevel = function(_, who) if who == "Guildie-Forever" then return "guild" end return realTier(Comm, who) end
Comm._guildServes = {}
for i = 1, 10 do Comm._guildServes[i] = time() end
deliver("Guildie-Forever", { _type = "KNOW_REQ", since = 0, profs = { "Leatherworking" } })
EXPECT(#sentOf("KNOW_DATA") == 3, "a guild peer was served past the guild budget")
Comm._guildServes = {}
deliver("Guildie-Forever", { _type = "KNOW_REQ", since = 0, profs = { "Leatherworking" } })
EXPECT(#sentOf("KNOW_DATA") == 4 and #Comm._guildServes == 1, "a guild peer inside the budget was not served, or not counted")
Comm.TrustLevel = realTier
Comm._knowServed[FRIEND] = nil
ProfBuddyDB.settings.shareData = false
deliver(FRIEND, { _type = "KNOW_REQ", since = 0, profs = { "Leatherworking" } })
ProfBuddyDB.settings.shareData = true
EXPECT(#sentOf("KNOW_DATA") == 4, "answered with sharing off")

-- the wire round trip: our own answer, taken in as if a friend sent it
Comm._knowPending[FRIEND] = time()
share._type, share._commrev = "KNOW_DATA", 8      -- what Comm:Send adds on the way out
deliver(FRIEND, share)
local fs = ProfBuddyDB.knowledgeShared and ProfBuddyDB.knowledgeShared[FRIEND]
EXPECT(fs and fs.records[2153] and fs.records[2153].learnLevel == 15
       and fs.records[2153].teachers[3008] and fs.records[2153].teachers[3008].name == "Mak",
       "round trip lost Mak's record")
EXPECT(KN:SharedSince(FRIEND) == share.at, "since not kept")
ProfBuddyDB.knowledgeShared[FRIEND] = nil

-- receiving a friend's sightings
local peerOnly
for name, r in pairs(RDB.data.Leatherworking) do
    if not K[r.spellID] and r.learnFrom ~= "automatic" and name ~= "Kodo Hide Bag" then peerOnly = r; break end
end
local kodo = RDB.data.Leatherworking["Kodo Hide Bag"].spellID
local function know(at, l, extra)
    local m = { _type = "KNOW_DATA", at = at, npcs = { { 3999, "Friend Trainer", "Orgrimmar", "", "Horde" },
                                                     { 3998, "Friend Vendor", "Orgrimmar", "Drag", "Horde" } },
                r = { [peerOnly.spellID] = { a = at, l = l, t = { 1 }, i = true },
                      [2153] = { a = at, l = 99, t = { 1 } },
                      [kodo] = { a = at, v = { { 2, 5083, 999 } } } } }
    for k, v in pairs(extra or {}) do m[k] = v end
    return m
end
deliver(FRIEND, know(100, 77))
EXPECT(ProfBuddyDB.knowledgeShared == nil or ProfBuddyDB.knowledgeShared[FRIEND] == nil,
       "an unrequested KNOW_DATA was stored")
Comm._knowPending[FRIEND] = time()
deliver(FRIEND, know(100, 77))
EXPECT(ProfBuddyDB.knowledgeShared[FRIEND], "a requested KNOW_DATA was not stored")
EXPECT(KN:LearnLevel(peerOnly.spellID) == 77, "a peer's learn level not used")
EXPECT(KN:LearnLevel(2153) == 15, "a peer's learn level beat our own")
Comm._knowPending[OTHER] = time()
deliver(OTHER, know(200, 88))
EXPECT(KN:LearnLevel(peerOnly.spellID) == 88, "the most recent peer did not win")
local merged = KN:MergeSources({ { method = "trainer" } }, peerOnly.spellID, "Horde")
EXPECT(merged[1].detail == "Friend Trainer (Orgrimmar)", "peer trainer on the Source line: " .. tostring(merged[1].detail))
local tip = table.concat(KN:TooltipLines(peerOnly.spellID, "Horde"), "\n")
-- both peers saw Friend Trainer; the newer record (Other's) is credited
EXPECT(tip:find("Friend Trainer - Orgrimmar", 1, true) and tip:find("(from Other)", 1, true)
       and tip:find("Recipe item seen by Friend, Other", 1, true), "tooltip: " .. tip)
local kv = table.concat(KN:TooltipLines(kodo, "Horde"), "\n")
EXPECT(kv:find("Friend Vendor - Orgrimmar, Drag", 1, true) and kv:find("Test Vendor", 1, true), "vendors merged: " .. kv)
ProfBuddyDB.settings.foreverAltsSeparate = true
EXPECT(KN:Seen(peerOnly.spellID, "Anyone-Forever"), "a peer's sighting does not count as seen")
ProfBuddyDB.settings.foreverAltsSeparate = false

-- sanitizing and caps
local function tryFrom(msg)
    ProfBuddyDB.knowledgeShared[FRIEND] = nil
    Comm._knowPending[FRIEND] = time()
    deliver(FRIEND, msg)
    return ProfBuddyDB.knowledgeShared[FRIEND]
end
local big = know(300, 5)
for i = 1, 3001 do big.r[5000000 + i] = { a = 1 } end
EXPECT(tryFrom(big) == nil, "an oversized KNOW_DATA was stored")
local manyN = know(300, 5)
for i = 3, 601 do manyN.npcs[i] = { 4000 + i, "N" .. i, "Z", "", "Horde" } end
EXPECT(tryFrom(manyN) == nil, "601 NPCs were stored")
local manyV = know(300, 5)
manyV.r[kodo].v = {}
for i = 1, 13 do manyV.r[kodo].v[i] = { 2, 5083, 1 } end
EXPECT(tryFrom(manyV) == nil, "13 vendors on one recipe was stored")
local manyT = know(300, 5)
manyT.r[2153].t = { 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1 }
EXPECT(tryFrom(manyT) == nil, "13 trainers on one recipe was stored")
EXPECT(tryFrom({ _type = "KNOW_DATA", at = 1, npcs = "x", r = {} }) == nil, "a malformed KNOW_DATA was stored")
local junk = know(300, 9999)
junk.npcs[1][2] = "Bad|cffff0000Name"
junk.npcs[1][5] = "Martian"
junk.r[9999999] = { a = 1, l = 5 }                 -- in range, but no such recipe
local got = tryFrom(junk)
EXPECT(got and got.records[9999999] == nil, "an unknown recipe was stored")
EXPECT(got.records[peerOnly.spellID].learnLevel == nil, "a learn level of 9999 was stored")
local t1 = got.records[peerOnly.spellID].teachers[3999]
EXPECT(t1.name == "Bad||cffff0000Name" and t1.faction == nil, "name or faction not sanitized")

-- your own NPC beats a peer's copy of it (no "(from)")
local mine = { _type = "KNOW_DATA", at = 400, npcs = { { 3008, "Mak", "Thunder Bluff", "", "Horde" } },
               r = { [2153] = { a = 400, t = { 1 } } } }
tryFrom(mine)
local pantsTip = table.concat(KN:TooltipLines(2153, "Horde"), "\n")
EXPECT(pantsTip:find("Mak - Thunder Bluff", 1, true) and not pantsTip:find("Mak - Thunder Bluff  |cff888888(from", 1, true),
       "a peer's copy of our own trainer shows (from): " .. pantsTip)
-- a manual sync asks for their knowledge again
deliver(FRIEND, syncData)
local before = #sentOf("KNOW_REQ")
Comm:RequestSync(FRIEND, true)
deliver(FRIEND, syncData)
EXPECT(#sentOf("KNOW_REQ") == before + 1, "a manual sync did not ask again")

-- removing the contact drops their data; a non-contact goes after 30 days
Comm:ForgetPeer(FRIEND)
EXPECT(ProfBuddyDB.knowledgeShared[FRIEND] == nil, "a removed contact's data kept")
ProfBuddyDB.knowledgeShared["Guildie-Forever"] = { at = time() - 31 * 86400, since = 1, records = {} }
ProfBuddyDB.knowledgeShared[OTHER].at = time() - 31 * 86400
KN:PrunePeers()
EXPECT(ProfBuddyDB.knowledgeShared["Guildie-Forever"] == nil, "a 31-day-old non-contact kept")
EXPECT(ProfBuddyDB.knowledgeShared[OTHER], "a contact's data dropped by age")
for i = 1, 105 do ProfBuddyDB.knowledgeShared["P" .. i .. "-Forever"] = { at = time() - i, since = 1, records = {} } end
KN:PrunePeers()
local peersLeft = 0
for _ in pairs(ProfBuddyDB.knowledgeShared) do peersLeft = peersLeft + 1 end
EXPECT(peersLeft == 100 and ProfBuddyDB.knowledgeShared["P1-Forever"] and not ProfBuddyDB.knowledgeShared["P105-Forever"],
       "peer cap: " .. peersLeft .. " left")

Comm.SendWhisper = realWhisper
ProfBuddyDB.knowledgeShared = nil
ProfBuddyDB.contacts[FRIEND], ProfBuddyDB.contacts[OTHER] = nil, nil
print("  PASS F26 knowledge sharing: asked once after a rev-8 sync; served own records for the asked professions, since-cut, rate-limited, not with sharing off; round trip; only requested KNOW_DATA stored, sanitized and capped; own learn level first then the newest peer; peer trainers and vendors merged with (from); peer sightings count as seen; forget and 30-day prune")

-- F27: WoW: Forever surnames. Everyone else knows a character as "First
-- Surname" (roster, addon senders, GetUnitName(unit, true)); UnitName gives
-- the first name and UnitFullName puts the surname in the realm slot. Our
-- own name joins the two; this character's records move from its first-name
-- key to its full key (and nobody else's); contacts take "First Surname";
-- whispers go to "First Surname"; our own echo is still ours; group trust
-- matches a surname sender
local Comm = ProfBuddy.Comm
local oldKey, newKey = "Me-Forever", "Me Surname-Forever"
EXPECT(ProfBuddy:PlayerKey() == oldKey, "no surname readable: key is " .. ProfBuddy:PlayerKey())
function UnitFullName(u) if u == "player" then return "Me", "Surname" end end
EXPECT(ProfBuddy:PlayerName() == "Me Surname" and ProfBuddy:PlayerKey() == newKey, "full name: " .. ProfBuddy:PlayerKey())
issecretvalue = function(v) return v == "Surname" end
EXPECT(ProfBuddy:PlayerName() == "Me", "a secret surname was used")
issecretvalue = nil
EXPECT(ProfBuddy:NameHint() == "First Surname", "usage hint")

-- the move: our record, orders, board, outbox and knowledge
local DB = ProfBuddyDB
local mine = DB.characters[oldKey]
EXPECT(mine and not mine.isRemote and next(mine.professions or {}), "no first-name record to move")
DB.characters[newKey] = { professions = {}, class = "HUNTER" }       -- made this load, empty
DB.orders.test1 = { id = "test1", requester = oldKey, crafter = "Other-Forever", lastSentBy = oldKey }
DB.orders.test2 = { id = "test2", requester = "Other-Forever", crafter = oldKey }
DB.orderBoard.post1 = { id = "post1", requester = oldKey }
DB.orderOutbox = DB.orderOutbox or {}
DB.orderOutbox.o1 = { target = "Other-Forever", data = { order = { requester = oldKey } } }
local kid = RDB.data.Leatherworking["Handstitched Leather Pants"].spellID
DB.knowledge[kid].seenBy[oldKey] = true
FIRE("PLAYER_LOGIN")                        -- the move runs at login
FLUSH()
EXPECT(DB.characters[oldKey] == nil and DB.characters[newKey] == mine, "record not moved, or the empty new one kept")
EXPECT(DB.orders.test1.requester == newKey and DB.orders.test1.lastSentBy == newKey
       and DB.orders.test1.crafter == "Other-Forever" and DB.orders.test2.crafter == newKey, "order fields")
EXPECT(DB.orderBoard.post1.requester == newKey and DB.orderOutbox.o1.data.order.requester == newKey, "board or outbox")
EXPECT(DB.knowledge[kid].seenBy[newKey] and not DB.knowledge[kid].seenBy[oldKey], "knowledge seenBy")
-- idempotent, and another player called "Me" is never touched
DB.characters[oldKey] = { isRemote = true, professions = {} }
ProfBuddy:MigrateToFullName()
EXPECT(DB.characters[oldKey] and DB.characters[oldKey].isRemote and DB.characters[newKey] == mine,
       "a remote first-name record was moved")
DB.characters[oldKey] = nil
DB.orders.test1, DB.orders.test2, DB.orderBoard.post1, DB.orderOutbox.o1 = nil, nil, nil, nil
-- a new-key record that already has data is kept over a stale old one
local stale = { professions = { Cooking = { skillLevel = 1 } } }
DB.characters[oldKey] = stale
ProfBuddy:MigrateToFullName()
EXPECT(DB.characters[newKey] == mine and DB.characters[oldKey] == nil, "a stale old record replaced the live one")

-- contacts: typed and normalized as "First Surname"
local FPm = ProfBuddy.FriendsPanel
EXPECT(FPm.ContactKeyFromInput("turok bokenhorn") == "Turok Bokenhorn-Forever", "Friends panel: first surname")
EXPECT(FPm.ContactKeyFromInput("Turok O'Hara") == "Turok O'Hara-Forever", "Friends panel: apostrophe in surname")
EXPECT(FPm.ContactKeyFromInput("Turok") == "Turok-Forever", "Friends panel: first name alone")
EXPECT(FPm.ContactKeyFromInput("Turok Big Horn") == nil and FPm.ContactKeyFromInput("Tu|rok Horn") == nil
       and FPm.ContactKeyFromInput("T Horn") == nil, "Friends panel: junk accepted")
EXPECT(Comm:NormalizeContactKey("turok bokenhorn") == "Turok Bokenhorn-Forever", "sync target normalized")

-- whispers go to "First Surname"
local sentTo
local realSend = Comm.Send
Comm.Send = function(_, t, d, dist, target) sentTo = target end
Comm:SendWhisper("SYNC_REQ", {}, "Turok Bokenhorn-Realm")
EXPECT(sentTo == "Turok Bokenhorn", "whisper target: " .. tostring(sentTo))
-- our own message, arriving from "Me Surname", is ours
-- (trusted, so only the self check can stop it)
sentTo = nil
ProfBuddyDB.contacts["Me Surname-Forever"] = { trusted = true, autoSync = false, lastSync = 0 }
Comm:OnMessageReceived("PBuddy", LibStub("AceSerializer-3.0"):Serialize({ _type = "SYNC_REQ" }), "WHISPER", "Me Surname")
ProfBuddyDB.contacts["Me Surname-Forever"] = nil
EXPECT(sentTo == nil, "PB answered its own message")
Comm.Send = realSend
-- group trust from GetUnitName(unit, true) matches a surname sender
local keepG, keepN, keepU = IsInGroup, GetNumSubgroupMembers, GetUnitName
IsInGroup = function() return true end
GetNumSubgroupMembers = function() return 1 end
GetUnitName = function(u, full) if u == "party1" then return "Turok Bokenhorn" end return keepU(u, full) end
EXPECT(Comm:IsGroupMember("Turok Bokenhorn") and not Comm:IsGroupMember("Turok"), "group trust with a surname")
IsInGroup, GetNumSubgroupMembers, GetUnitName = keepG, keepN, keepU
UnitFullName = nil
-- back to the no-surname character the later tests use
DB.characters[oldKey], DB.characters[newKey] = DB.characters[newKey], nil
for _, e in pairs(DB.knowledge) do
    if e.seenBy and e.seenBy[newKey] then e.seenBy[newKey] = nil; e.seenBy[oldKey] = true end
end
print("  PASS F27 surnames: own name First Surname (a secret surname falls back), own records move to the full key and nobody else's, contacts and sync take First Surname, whispers go to First Surname, own echo ignored, group trust matches")

-- F28: Phase 3, item tooltips on WoW: Forever. There is no
-- OnTooltipSetItem; PB extends GameTooltip through TooltipDataProcessor
-- post-calls on item tooltips and reads the item with
-- TooltipUtil.GetDisplayedItem. Hovering a reagent shows "Used in", a
-- crafted item "Craftable by"; another tooltip (a chat link's) is left
-- alone, and the Used-in setting still switches it off
rawset(GameTooltip, "AddLine", nil)                            -- F21 captured it
rawset(GameTooltip, "Show", nil)
local posts = 0
for _, c in ipairs(TOOLTIP_POSTCALLS) do if c.type == Enum.TooltipDataType.Item then posts = posts + 1 end end
EXPECT(posts == 6, "item tooltip post-calls: " .. posts)   -- Used in, Craftable by, Held by, Cooldowns, Disenchants into, Fill cost (TEST-c)
local function has(lines, text)
    for _, l in ipairs(lines) do if type(l) == "string" and l:find(text, 1, true) then return l end end
end
local lines = SHOW_ITEM_TOOLTIP(GameTooltip, 2318)             -- Light Leather
EXPECT(has(lines, "Used in (ProfessionBuddy):"), "no Used in on Light Leather: " .. table.concat(lines, " / "))
EXPECT(has(lines, "Leatherworking|r - Handstitched Leather Boots"), "Used in lacks a known recipe that takes Light Leather")
EXPECT(has(lines, "Craftable by (ProfessionBuddy):"), "no Craftable by on Light Leather")
local other = CreateFrame("GameTooltip", "ItemRefTooltip", UIParent)
EXPECT(#SHOW_ITEM_TOOLTIP(other, 2318) == 0, "PB added lines to a tooltip other than GameTooltip")
ProfBuddyDB.settings.tooltipShowUsedIn = false
lines = SHOW_ITEM_TOOLTIP(GameTooltip, 2318)
EXPECT(not has(lines, "Used in (ProfessionBuddy):"), "Used in shown with its setting off")
ProfBuddyDB.settings.tooltipShowUsedIn = true
EXPECT(#SHOW_ITEM_TOOLTIP(GameTooltip, 999999) == 0, "lines on an item PB knows nothing about")
print("  PASS F28 item tooltips through TooltipDataProcessor: Used in and Craftable by on GameTooltip, not on other tooltips, Used in follows its setting")

-- F29: the gathering-node hook reads GameTooltip's lines 20 times a
-- second. Forever gives some tooltip text as a secret value (m4ru
-- 2026-09-29: a buff tooltip, "attempt to compare local 'nodeName' (a
-- secret string value)"). The hook must test each line with
-- issecretvalue before it compares, finds in, or looks up that text.
-- Plain Lua cannot make == on a secret fail, so the stand-in secret
-- errors on any other use and the node table records a lookup by it.
do
    local SECRET = newproxy(true)
    local mt = getmetatable(SECRET)
    local used = {}
    local function touch(what) return function() used[#used + 1] = what; error("secret " .. what, 2) end end
    mt.__index = touch("indexed"); mt.__concat = touch("concatenated"); mt.__len = touch("measured")
    mt.__eq = touch("compared"); mt.__lt = touch("compared"); mt.__le = touch("compared")
    mt.__tostring = function() return "<secret>" end
    local onUpdate = GameTooltip._h.OnUpdate
    EXPECT(type(onUpdate) == "function", "no GameTooltip OnUpdate hook")
    local lines = {}
    for i = 1, 2 do
        local fs = CreateFrame("Frame", "GameTooltipTextLeft" .. i)
        rawset(fs, "SetText", function(self, t) self._text = t end)
        lines[i] = fs
    end
    local nLines = 1
    rawset(GameTooltip, "GetUnit", function() return nil end)
    rawset(GameTooltip, "GetItem", function() return nil end)
    rawset(GameTooltip, "NumLines", function() return nLines end)
    local added = {}
    rawset(GameTooltip, "AddLine", function(_, t) added[#added + 1] = t end)
    rawset(GameTooltip, "Show", function() end)
    local oldMining, oldHerb = ProfBuddy.MiningNodes, ProfBuddy.HerbNodes
    local lookedUpBySecret = false
    ProfBuddy.MiningNodes = setmetatable({}, { __index = function(_, k)
        if rawequal(k, SECRET) then lookedUpBySecret = true end
        if k == "Copper Vein" then return 1 end
    end })
    ProfBuddy.HerbNodes = nil
    issecretvalue = function(v) return rawequal(v, SECRET) end
    -- 1. the tooltip's title is secret: nothing is read from it
    lines[1]._text = SECRET
    local ok, err = pcall(onUpdate, GameTooltip, 1)
    EXPECT(ok, "secret title: " .. tostring(err))
    EXPECT(not lookedUpBySecret, "secret title looked up in the node table")
    EXPECT(#added == 0, "lines added for a secret title")
    -- 2. a node tooltip with a secret second line: that line is skipped,
    -- and the Requires line still goes on
    lines[1]._text = "Copper Vein"; lines[2]._text = SECRET; nLines = 2
    ok, err = pcall(onUpdate, GameTooltip, 1)
    EXPECT(ok, "secret line on a node tooltip: " .. tostring(err))
    EXPECT(#used == 0, "the secret was used: " .. table.concat(used, ", "))
    EXPECT(added[1] and added[1]:find("Requires Mining (1)", 1, true), "no Requires line: " .. tostring(added[1]))
    issecretvalue = nil
    ProfBuddy.MiningNodes, ProfBuddy.HerbNodes = oldMining, oldHerb
    rawset(GameTooltip, "AddLine", nil); rawset(GameTooltip, "Show", nil)
    rawset(GameTooltip, "GetUnit", nil); rawset(GameTooltip, "GetItem", nil); rawset(GameTooltip, "NumLines", nil)
end
print("  PASS F29 gathering-node tooltip skips secret tooltip text")

-- F30: a Missing recipe shows the color it will have once learned, not a
-- placeholder yellow (m4ru 2026-09-29: Kodo Hide Bag read "Yellow - may
-- level up" before he knew it, and will be orange when learned). Kodo
-- Hide Bag is learned at 35 with range 35/65/80/95; below 35 it reads
-- orange, the color it will have when learned at 35.
do
    C_TradeSkillUI.OpenTradeSkill(165)
    TS_LIST_READY()
    FLUSH()
    local diffText, nameColor, rowColor
    rawset(TSF.detDiff, "SetText", function(_, t) diffText = t end)
    rawset(TSF.detName, "SetTextColor", function(_, r, g, b) nameColor = string.format("%.2f,%.2f,%.2f", r, g, b) end)
    local rowRef
    for _, row in ipairs(TSF.listRows) do
        rawset(row.nameText, "SetText", function(self, t) self._t = t end)
        rawset(row.nameText, "SetTextColor", function(self, r, g, b)
            if self._t == "Kodo Hide Bag" then rowColor = string.format("%.2f,%.2f,%.2f", r, g, b) end
        end)
    end
    st.showTab, st.searchText, st.filterDiff, st.filterSource = "missing", "kodo hide bag", "All", "All"
    TSF:RefreshRecipeList()
    st.selected = "Kodo Hide Bag"
    local ORANGE, YELLOW, GREEN, GREY, WHITE = "1.00,0.50,0.25", "1.00,1.00,0.00", "0.25,0.75,0.25", "0.50,0.50,0.50", "1.00,1.00,1.00"
    local function at(skill)
        st.skillLevel = skill
        diffText, nameColor, rowColor = nil, nil, nil
        TSF:RefreshDetailPanel()
        TSF:UpdateListRows()
        return diffText, nameColor, rowColor
    end
    local cases = {
        { 1,   "Difficulty when learned: Orange: will level up", ORANGE },   -- below 35: learned at 35
        { 64,  "Difficulty when learned: Orange: will level up", ORANGE },
        { 65,  "Difficulty when learned: Yellow: may level up", YELLOW },
        { 80,  "Difficulty when learned: Green: unlikely to level", GREEN },
        { 95,  "Difficulty when learned: Gray: no skill gain", GREY },
    }
    for _, c in ipairs(cases) do
        local d, n, r = at(c[1])
        EXPECT(d == c[2], "skill " .. c[1] .. ": " .. tostring(d))
        EXPECT(n == c[3] and r == c[3], "skill " .. c[1] .. " colors: name " .. tostring(n) .. ", row " .. tostring(r))
    end
    -- no range in PB's data: "not known", in white
    local data = RDB.data.Leatherworking["Kodo Hide Bag"]
    local sr = data.skillRange
    data.skillRange = nil
    TSF:RefreshRecipeList()
    local d, n, r = at(70)
    data.skillRange = sr
    EXPECT(d == "Difficulty when learned: not known", "no range: " .. tostring(d))
    EXPECT(n == WHITE and r == WHITE, "no range colors: name " .. tostring(n) .. ", row " .. tostring(r))
    -- a known recipe keeps the game's tier
    st.showTab, st.searchText = "known", "handstitched leather boots"
    TSF:RefreshRecipeList()
    st.selected = "Handstitched Leather Boots"
    local known
    for _, e in ipairs(st.recipes) do if e.name == st.selected then known = e end end
    EXPECT(known and known.isKnown, "Handstitched Leather Boots not known here")
    local d2 = at(70)
    EXPECT(d2 and d2:find("^Difficulty: ") and not d2:find("when learned", 1, true), "known recipe: " .. tostring(d2))
    st.showTab, st.searchText, st.selected, st.skillLevel = "known", "", nil, 1
    TSF:RefreshRecipeList()
end
print("  PASS F30 a Missing recipe shows the color it will have once learned, in the detail panel and on its row")

-- F31: numbered chunks (COMM_REV 9). Forever delivers the chunks of a long
-- message out of order when they go out in a burst (m4ru's traces,
-- 2026-09-30), and AceComm joins them in arrival order. A message over
-- 255 bytes goes out as "\005<id>:<n>:<total>:<data>" through
-- ChatThrottleLib; the receiver joins by number, in any order, ignores a
-- duplicate and a malformed header, drops a partial message after a
-- minute idle, and caps what one sender, and all senders, can hold.
do
    local Comm = ProfBuddy.Comm
    local AS = LibStub("AceSerializer-3.0")
    local AC = LibStub("AceComm-3.0")
    local CTL = ChatThrottleLib
    local wire, acSent = {}, {}
    local realCTL, realAC = CTL.SendAddonMessage, AC.SendCommMessage
    CTL.SendAddonMessage = function(_, prio, prefix, text, chattype, target, queue)
        wire[#wire + 1] = { prio = prio, prefix = prefix, text = text, chattype = chattype, target = target, queue = queue }
    end
    AC.SendCommMessage = function(_, prefix, text) acSent[#acSent + 1] = text end
    local big = { names = {} }
    for i = 1, 200 do big.names[i] = "Recipe number " .. i end
    Comm:Send("SYNC_DATA", big, "WHISPER", "Pal Friend", "BULK")
    EXPECT(#acSent == 0 and #wire > 10, "long send: " .. #acSent .. " via AceComm, " .. #wire .. " numbered")
    local parts = {}
    for i, w in ipairs(wire) do
        EXPECT(#w.text <= 255 and w.prio == "BULK" and w.prefix == "PBuddy" and w.queue == "PBuddy"
               and w.chattype == "WHISPER" and w.target == "Pal Friend", "chunk " .. i .. " sent wrong")
        local _, n, total, part = w.text:match("^\005(%d+):(%d+):(%d+):(.*)$")
        EXPECT(tonumber(n) == i and tonumber(total) == #wire, "chunk " .. i .. " header: " .. w.text:sub(1, 20))
        parts[i] = part
    end
    local text = table.concat(parts)
    local ok, d = AS:Deserialize(text)
    EXPECT(ok and d._type == "SYNC_DATA" and d._commrev == ProfBuddy.COMM_REV and #d.names == 200, "joined chunks do not read back")
    local longWire = wire
    wire = {}
    Comm:Send("SYNC_REQ", {}, "WHISPER", "Pal Friend")
    EXPECT(#acSent == 1 and #wire == 0, "a short message left AceComm")
    CTL.SendAddonMessage, AC.SendCommMessage = realCTL, realAC

    -- receiving, through the real CHAT_MSG_ADDON event
    local got = {}
    local realRecv = Comm.OnMessageReceived
    Comm.OnMessageReceived = function(_, prefix, msg, dist, sender) got[#got + 1] = { msg = msg, dist = dist, sender = sender } end
    local function deliver(list, sender) for _, t in ipairs(list) do FIRE("CHAT_MSG_ADDON", "PBuddy", t, "WHISPER", sender or "Pal Friend") end end
    local texts = {}
    for i, w in ipairs(longWire) do texts[i] = w.text end
    -- reversed, with a duplicate in the middle
    local rev = {}
    for i = #texts, 1, -1 do rev[#rev + 1] = texts[i] end
    table.insert(rev, 3, texts[#texts - 2])
    deliver(rev)
    EXPECT(#got == 1 and got[1].msg == text and got[1].sender == "Pal Friend" and got[1].dist == "WHISPER",
           "reversed chunks: " .. #got .. " delivered")
    EXPECT(Comm._chunkIn == nil or next(Comm._chunkIn) == nil, "chunks left held after delivery")
    -- the sender as AceComm names it: a same-realm "-Realm" is dropped
    got = {}
    deliver(texts, "Pal Friend-Realm")
    EXPECT(#got == 1 and got[1].sender == "Pal Friend", "sender: " .. tostring(got[1] and got[1].sender))
    -- two messages from one sender, chunks interleaved
    local function chunked(id, str)
        local out, total = {}, math.ceil(#str / 238)
        for n = 1, total do out[n] = "\005" .. id .. ":" .. n .. ":" .. total .. ":" .. str:sub((n - 1) * 238 + 1, n * 238) end
        return out
    end
    local s1, s2 = AS:Serialize({ _type = "SYNC_DATA", a = string.rep("a", 600) }), AS:Serialize({ _type = "ORDER_NEW", b = string.rep("b", 500) })
    local c1, c2 = chunked(41, s1), chunked(42, s2)
    got = {}
    deliver({ c2[3], c1[1], c2[1], c1[3], c1[2], c2[2] })
    EXPECT(#got == 2 and got[1].msg == s1 and got[2].msg == s2, "interleaved: " .. #got)
    -- malformed and out-of-range headers are ignored; AceComm's own chunks are not ours
    got = {}
    deliver({ "\005x:1:2:abc", "\0057:3:2:abc", "\0057:0:2:abc", "\0057:1:1001:abc",
              "\0057:1:1:" .. string.rep("z", 239), "\001plain AceComm first chunk" })
    EXPECT(#got == 0 and (Comm._chunkIn == nil or next(Comm._chunkIn) == nil), "a bad chunk was held or delivered")
    -- a missing chunk: nothing is delivered, and the partial goes after a minute idle
    local realGetTime = GetTime
    local clock = 5000
    GetTime = function() return clock end
    got = {}
    deliver({ c1[1], c1[2] })
    EXPECT(#got == 0 and Comm._chunkIn["Pal Friend\tWHISPER"].held == 2, "partial message not held")
    clock = clock + 61
    deliver({ c2[1] })
    local box = Comm._chunkIn["Pal Friend\tWHISPER"]
    EXPECT(box.msgs[41] == nil and box.msgs[42] and box.held == 1, "idle partial not dropped")
    deliver({ c1[3] })                        -- the dropped message's last chunk alone
    EXPECT(#got == 0, "a dropped partial was delivered")
    -- caps: 4 unfinished messages per sender (the oldest goes), 16 senders
    Comm._chunkIn = nil
    for id = 1, 5 do clock = clock + 1; deliver({ "\005" .. id .. ":1:2:x" }) end
    box = Comm._chunkIn["Pal Friend\tWHISPER"]
    local held = 0
    for _ in pairs(box.msgs) do held = held + 1 end
    EXPECT(held == 4 and box.msgs[1] == nil and box.msgs[5] and box.held == 4, "per-sender cap: " .. held)
    Comm._chunkIn = nil
    for i = 1, 17 do deliver({ "\0051:1:2:x" }, "Stranger" .. i) end
    local senders = 0
    for _ in pairs(Comm._chunkIn) do senders = senders + 1 end
    EXPECT(senders == 16 and Comm._chunkIn["Stranger17\tWHISPER"] == nil, "sender cap: " .. senders)
    -- held chunks for one sender are capped: at 1200 the message still
    -- growing is dropped, the other stays
    Comm._chunkIn = nil
    got = {}
    for n = 1, 999 do deliver({ "\0051:" .. n .. ":1000:x" }, "Flood") end
    for n = 1, 201 do deliver({ "\0052:" .. n .. ":1000:x" }, "Flood") end
    box = Comm._chunkIn and Comm._chunkIn["Flood\tWHISPER"]
    EXPECT(box and box.held == 1200 and box.msgs[2], "held before the cap: " .. tostring(box and box.held))
    deliver({ "\0052:202:1000:x" }, "Flood")
    EXPECT(#got == 0 and box.msgs[2] == nil and box.msgs[1] and box.held == 999, "held cap: " .. tostring(box.held))
    Comm._chunkIn = nil
    GetTime = realGetTime
    Comm.OnMessageReceived = realRecv
end
print("  PASS F31 numbered chunks: a long message is numbered through ChatThrottleLib and joined by number in any order, duplicates and bad headers ignored, idle partials dropped, per-sender and sender caps")

-- F32: WoW: Forever names carry no realm (COMM_REV 10). The beta has
-- connected realms and every sender arrives as "First Surname", so PB's
-- keys take one fixed realm half ("Forever"): the same player is the same
-- key on every client. Whispers never carry a realm. Saved keys move once,
-- with a backup the player restores or clears (/pb realmkeys).
do
    local NK = function(k) return ProfBuddy:NormKey(k) end
    for _, k in ipairs({ "Snorlax Trainer", "Snorlax Trainer-ClassicBetaPvP", "Snorlax Trainer-ClassicBetaPvP2",
                         "Snorlax Trainer-Classic Beta PvP 2" }) do
        EXPECT(NK(k) == "Snorlax Trainer-Forever", "NormKey(" .. k .. ") = " .. tostring(NK(k)))
    end
    EXPECT(ProfBuddy:SameKey("Snorlax Trainer-ClassicBetaPvP", "Snorlax Trainer-ClassicBetaPvP2"), "the same player on two realms")
    EXPECT(not ProfBuddy:SameKey("Snorlax Trainer", "Snorlax Other"), "two players matched")
    EXPECT(ProfBuddy:PlayerKey():match("%-Forever$"), "PlayerKey " .. ProfBuddy:PlayerKey())
    -- whispers: never a realm
    local Comm = ProfBuddy.Comm
    local sentTo = {}
    local realSend = Comm.Send
    Comm.Send = function(_, t, d, chan, target) sentTo[#sentTo + 1] = target end
    Comm:SendWhisper("SYNC_REQ", {}, "Snorlax Trainer-ClassicBetaPvP2")
    Comm:SendWhisper("SYNC_REQ", {}, "Snorlax Trainer-Forever")
    Comm:SendWhisper("SYNC_REQ", {}, "Snorlax Trainer")
    Comm.Send = realSend
    EXPECT(sentTo[1] == "Snorlax Trainer" and sentTo[2] == "Snorlax Trainer" and sentTo[3] == "Snorlax Trainer",
           "whisper targets: " .. table.concat(sentTo, " / "))

    -- the one-time move, on a saved-data table as the old build left it
    local realDB = ProfBuddyDB
    local function oldData()
        return {
            settings = realDB.settings,
            characters = {
                ["Me Surname-ClassicBetaPvP"] = { professions = { Tailoring = {} }, lastScan = 50 },
                ["Snorlax Trainer-ClassicBetaPvP"] = { isRemote = true, lastSync = 5, professions = {} },
                ["Snorlax Trainer-ClassicBetaPvP2"] = { isRemote = true, lastSync = 9, professions = { Enchanting = {} } },
            },
            contacts = {
                -- the older copy holds the trust and auto-sync; the newer one says no to both
                ["Snorlax Trainer-ClassicBetaPvP"] = { trusted = true, autoSync = true, lastSync = 5 },
                ["Snorlax Trainer-ClassicBetaPvP2"] = { trusted = false, autoSync = false, lastSync = 9 },
                ["Shreks Swamp-ClassicBetaPvP"] = { trusted = true, autoSync = false, lastSync = 1 },
            },
            favorites = { contacts = { ["Snorlax Trainer-ClassicBetaPvP"] = true }, items = { [2318] = true } },
            orders = { ["Me Surname-ClassicBetaPvP-3"] = { id = "Me Surname-ClassicBetaPvP-3",
                requester = "Me Surname-ClassicBetaPvP", crafter = "Snorlax Trainer-ClassicBetaPvP", status = "pending" } },
            orderBoard = { ["Shreks Swamp-ClassicBetaPvP-1"] = { id = "Shreks Swamp-ClassicBetaPvP-1", requester = "Shreks Swamp-ClassicBetaPvP" } },
            orderOutbox = { tok = { target = "Snorlax Trainer-ClassicBetaPvP",
                data = { order = { requester = "Me Surname-ClassicBetaPvP", crafter = "Snorlax Trainer-ClassicBetaPvP" } } } },
            knowledge = { [2153] = { seenBy = { ["*"] = true, ["Me Surname-ClassicBetaPvP"] = true } } },
            knowledgeShared = { ["Alpha Stone-ClassicBetaPvP"] = { at = 5 }, ["Alpha Stone-ClassicBetaPvP2"] = { at = 9 } },
        }
    end
    local said = {}
    local realPrint = print
    local function run(fn, ...) said = {}; print = function(...) said[#said + 1] = table.concat({ ... }, " ") end
        fn(...); print = realPrint end
    local db = oldData()
    ProfBuddyDB = db
    run(function() ProfBuddy:MigrateForeverRealms() end)
    local c, ct = db.characters, db.contacts
    EXPECT(c["Me Surname-Forever"] and c["Me Surname-Forever"].lastScan == 50, "own character not moved")
    EXPECT(c["Snorlax Trainer-Forever"] and c["Snorlax Trainer-Forever"].lastSync == 9
           and c["Snorlax Trainer-Forever"].professions.Enchanting, "the newer copy of Snorlax did not win")
    EXPECT(not c["Snorlax Trainer-ClassicBetaPvP"] and not c["Snorlax Trainer-ClassicBetaPvP2"], "old character keys left")
    EXPECT(ct["Snorlax Trainer-Forever"].trusted and ct["Snorlax Trainer-Forever"].autoSync == true
           and ct["Snorlax Trainer-Forever"].lastSync == 9, "contacts not merged (trust and auto-sync kept)")
    EXPECT(ct["Shreks Swamp-Forever"] and ct["Shreks Swamp-Forever"].trusted, "contact not moved")
    EXPECT(db.favorites.contacts["Snorlax Trainer-Forever"] and db.favorites.items[2318], "favorites")
    local o = db.orders["Me Surname-ClassicBetaPvP-3"]
    EXPECT(o and o.requester == "Me Surname-Forever" and o.crafter == "Snorlax Trainer-Forever", "order fields")
    EXPECT(db.orderBoard["Shreks Swamp-ClassicBetaPvP-1"].requester == "Shreks Swamp-Forever", "board post requester")
    EXPECT(db.orderOutbox.tok.target == "Snorlax Trainer-Forever"
           and db.orderOutbox.tok.data.order.crafter == "Snorlax Trainer-Forever", "outbox")
    EXPECT(db.knowledge[2153].seenBy["*"] and db.knowledge[2153].seenBy["Me Surname-Forever"]
           and not db.knowledge[2153].seenBy["*-Forever"], "seenBy (everyone mark kept)")
    EXPECT(db.knowledgeShared["Alpha Stone-Forever"].at == 9 and not db.knowledgeShared["Alpha Stone-ClassicBetaPvP"], "shared knowledge")
    EXPECT(#said == 1 and said[1]:find("saved names updated, 2 duplicates merged", 1, true)
           and said[1]:find("/pb realmkeys", 1, true), "move message: " .. tostring(said[1]))
    local b = db.realmKeyBackup
    EXPECT(b and b.characters["Snorlax Trainer-ClassicBetaPvP2"] and b.contacts["Shreks Swamp-ClassicBetaPvP"]
           and b.orders["Me Surname-ClassicBetaPvP-3"].crafter == "Snorlax Trainer-ClassicBetaPvP", "backup is not the old data")
    -- again: nothing to move, no message, the backup is the same one
    run(function() ProfBuddy:MigrateForeverRealms() end)
    EXPECT(#said == 0 and db.realmKeyBackup == b, "second run was not a no-op")
    -- /pb realmkeys shows it, restore puts the old data back and stops the move
    run(SlashCmdList.PROFBUDDY, "realmkeys")
    EXPECT(said[1] and said[1]:find("backup of your saved data", 1, true), "status: " .. tostring(said[1]))
    run(SlashCmdList.PROFBUDDY, "realmkeys restore")
    EXPECT(db.characters["Snorlax Trainer-ClassicBetaPvP2"] and not db.characters["Snorlax Trainer-Forever"]
           and db.realmKeysRestored and db.realmKeyBackup == nil and said[1]:find("go back to the previous build", 1, true),
           "restore: " .. tostring(said[1]))
    run(function() ProfBuddy:MigrateForeverRealms() end)
    EXPECT(#said == 0 and db.characters["Snorlax Trainer-ClassicBetaPvP2"], "moved again after a restore")
    -- clear
    db = oldData()
    ProfBuddyDB = db
    run(function() ProfBuddy:MigrateForeverRealms() end)
    run(SlashCmdList.PROFBUDDY, "realmkeys clear")
    EXPECT(db.realmKeyBackup == nil and said[1]:find("backup deleted", 1, true)
           and db.characters["Snorlax Trainer-Forever"], "clear: " .. tostring(said[1]))
    -- saved data with nothing to move: no backup, no message
    db = { settings = realDB.settings, characters = { ["Me Surname-Forever"] = {} }, contacts = {} }
    ProfBuddyDB = db
    run(function() ProfBuddy:MigrateForeverRealms() end)
    EXPECT(#said == 0 and db.realmKeyBackup == nil, "a backup with nothing to move")
    ProfBuddyDB = realDB
end
print("  PASS F32 Forever names carry no realm: one key per player across connected realms, whispers without a realm, saved names moved once with duplicates merged and a backup to restore or clear")

-- F33: Phase 3b-1, gathering tooltips on WoW: Forever (m4ru's /pbt tip
-- check, 2026-10-02). Ore veins and herbs: the game names the profession
-- but not the skill, so PB reads the node name and looks it up in
-- Data/Forever/Gather.lua (Classic-era nodes only). Corpses: the game's own
-- "Skinnable" line marks a skinnable corpse but never says whether your
-- skill is enough, so PB adds "Requires Skinning (N)" from the mob's level
-- (level 18 -> 80, level 19 -> 90: the edge he checked in game).
do
    local MN, HN = ProfBuddy.MiningNodes, ProfBuddy.HerbNodes
    EXPECT(MN and MN["Copper Vein"] == 1 and MN["Tin Vein"] == 65 and MN["Small Thorium Vein"] == 245, "mining nodes")
    EXPECT(HN and HN["Earthroot"] == 15 and HN["Peacebloom"] == 1 and HN["Black Lotus"] == 300, "herb nodes")
    EXPECT(not MN["Fel Iron Deposit"] and not MN["Khorium Vein"] and not HN["Felweed"] and not HN["Bloodthistle"],
           "Outland or Eversong nodes in the Forever table")
    -- the mob list is Forever's Classic-era one (3b-2), never TBC's
    EXPECT(ProfBuddy.SkinnableMobs and ProfBuddy.SkinnableMobs[18205] == nil and ProfBuddy.MineableMobs == nil
           and ProfBuddy.HerbableMobs == nil, "TBC mob data loaded on Forever")

    -- an ore vein out of combat: the game's red "Requires Mining" becomes PB's line
    local onUpdate = GameTooltip._h.OnUpdate
    local left = {}
    for i = 1, 3 do
        left[i] = CreateFrame("Frame", "GameTooltipTextLeft" .. i)
        rawset(left[i], "SetText", function(self, t) self._text = t end)
    end
    local n = 2
    rawset(GameTooltip, "GetUnit", function() return nil end)
    rawset(GameTooltip, "GetItem", function() return nil end)
    rawset(GameTooltip, "NumLines", function() return n end)
    local added = {}
    rawset(GameTooltip, "AddLine", function(_, t) added[#added + 1] = t end)
    rawset(GameTooltip, "Show", function() end)
    left[1]._text, left[2]._text = "Copper Vein", "Requires Mining"
    onUpdate(GameTooltip, 1)
    EXPECT(left[2]._text:find("Requires Mining (1)", 1, true), "vein line: " .. tostring(left[2]._text))
    EXPECT(added[1] and added[1]:find("Your Mining: ", 1, true), "vein extra line: " .. tostring(added[1]))
    left[1]._text, left[2]._text = "Earthroot", "Requires Herbalism"
    added = {}
    onUpdate(GameTooltip, 1)
    EXPECT(left[2]._text:find("Requires Herbalism (15)", 1, true), "herb line: " .. tostring(left[2]._text))
    -- a node PB does not know stays the game's
    left[1]._text, left[2]._text = "Mystery Vein", "Requires Mining"
    onUpdate(GameTooltip, 1)
    EXPECT(left[2]._text == "Requires Mining", "an unknown node changed: " .. tostring(left[2]._text))
    rawset(GameTooltip, "NumLines", nil); rawset(GameTooltip, "GetItem", nil)

    -- corpses, through the unit tooltip post-call
    local post
    for _, c in ipairs(TOOLTIP_POSTCALLS) do if c.type == Enum.TooltipDataType.Unit then post = c.fn end end
    EXPECT(post, "no unit tooltip post-call on Forever")
    local real = { UnitExists = UnitExists, UnitCanAttack = UnitCanAttack, UnitIsDead = UnitIsDead,
                   UnitGUID = UnitGUID, UnitLevel = UnitLevel }
    local mob = { dead = true, level = 19, npc = 4129 }
    UnitExists = function() return true end
    UnitCanAttack = function() return not mob.dead end
    UnitIsDead = function() return mob.dead end
    UnitGUID = function() return "Creature-0-1-2-3-" .. mob.npc .. "-0000" end
    UnitLevel = function() return mob.level end
    rawset(GameTooltip, "GetUnit", function() return "Mob", "mouseover" end)
    local function hover(lines, tip)
        added = {}
        local data = { type = Enum.TooltipDataType.Unit, lines = {} }
        for i, t in ipairs(lines) do data.lines[i] = { leftText = t } end
        post(tip or GameTooltip, data)
        return table.concat(added, " / ")
    end
    local skinnable = { "Hecklefang Snarler", "Level 19", "Corpse", "Skinnable" }
    local got = hover(skinnable)
    EXPECT(got:find("Requires Skinning (90)", 1, true) and got:find("Your Skinning: ", 1, true), "level 19 corpse: " .. got)
    mob.level = 18
    EXPECT(hover(skinnable):find("Requires Skinning (80)", 1, true), "level 18 corpse")
    mob.level = 8
    EXPECT(hover(skinnable):find("Requires Skinning (1)", 1, true), "level 8 corpse")
    EXPECT(hover({ "Razormane Dustrunner", "Level 8", "Corpse" }) == "", "a corpse the game does not mark skinnable")
    mob.dead, mob.npc = false, 3114
    EXPECT(hover({ "Razormane Battleguard", "Level 8", "Humanoid" }) == "", "a live mob off the list got lines")
    mob.dead, mob.npc = true, 4129
    local other = CreateFrame("GameTooltip", "ShoppingTooltip9", UIParent)
    rawset(other, "GetUnit", function() return "Mob", "mouseover" end)
    rawset(other, "AddLine", function(_, t) added[#added + 1] = t end)
    rawset(other, "Show", function() end)
    EXPECT(hover(skinnable, other) == "", "lines on a tooltip other than GameTooltip")
    ProfBuddyDB.settings.gatherSkillTooltip = false
    EXPECT(hover(skinnable) == "", "lines with the gather tooltip setting off")
    ProfBuddyDB.settings.gatherSkillTooltip = true
    -- a secret line is skipped without an error
    local SECRET = newproxy(true)
    getmetatable(SECRET).__index = function() error("secret indexed") end
    issecretvalue = function(v) return rawequal(v, SECRET) end
    local realType = type
    type = function(v) if rawequal(v, SECRET) then return "string" end return realType(v) end
    local okS, errS = pcall(post, GameTooltip, { type = Enum.TooltipDataType.Unit, lines = { { leftText = SECRET } } })
    -- a hidden mob GUID: no NPC ID, the game's line still gives the corpse
    UnitGUID = function() return SECRET end
    local okG, gotG = pcall(hover, skinnable)
    type = realType
    issecretvalue = nil
    EXPECT(okS, "secret line: " .. tostring(errS))
    EXPECT(okG and gotG:find("Requires Skinning (1)", 1, true), "secret GUID: " .. tostring(gotG))
    for k, v in pairs(real) do _G[k] = v end
    rawset(GameTooltip, "GetUnit", nil); rawset(GameTooltip, "AddLine", nil); rawset(GameTooltip, "Show", nil)
end
print("  PASS F33 gathering tooltips: Forever node table (Classic nodes only), vein and herb lines from it, corpse Requires Skinning from the level only when the game says Skinnable")

local fb = {}
for k in pairs(FALLBACK) do fb[#fb + 1] = k end
table.sort(fb)
print("  INFO globals PB touched that this stub does not model: " .. table.concat(fb, ", "))
-- F34: in a dungeon WoW: Forever hands the tooltip's unit back as a secret
-- value, and the unit API refuses a secret argument from addon code
-- (UnitExists, a friend's error, 2026-10-02). PB falls back to "mouseover"; a secret
-- GUID or level ends the lines instead of an error.
do
    local post
    for _, c in ipairs(TOOLTIP_POSTCALLS) do if c.type == Enum.TooltipDataType.Unit then post = c.fn end end
    local SECRET = newproxy(true)
    getmetatable(SECRET).__index = function() error("secret indexed") end
    local real = { UnitExists = UnitExists, UnitCanAttack = UnitCanAttack, UnitIsDead = UnitIsDead,
                   UnitGUID = UnitGUID, UnitLevel = UnitLevel }
    local mob = { dead = true, level = 8 }
    local seen = {}
    local function plain(fn)
        return function(...)
            for i = 1, select("#", ...) do
                if rawequal(select(i, ...), SECRET) then
                    error("bad argument #" .. i .. ": Secret values are only allowed during untainted execution")
                end
            end
            seen[#seen + 1] = (select(1, ...))
            return fn(...)
        end
    end
    UnitExists = plain(function() return true end)
    UnitCanAttack = plain(function() return not mob.dead end)
    UnitIsDead = plain(function() return mob.dead end)
    UnitGUID = plain(function() return SECRET end)          -- identity restricted
    UnitLevel = plain(function() return mob.level end)
    issecretvalue = function(v) return rawequal(v, SECRET) end
    local realType = type
    type = function(v) if rawequal(v, SECRET) then return "string" end return realType(v) end
    local added = {}
    rawset(GameTooltip, "GetUnit", function() return SECRET, SECRET, SECRET end)
    rawset(GameTooltip, "AddLine", function(_, t) added[#added + 1] = t end)
    rawset(GameTooltip, "Show", function() end)
    local function hover(lines)
        added = {}
        local data = { type = Enum.TooltipDataType.Unit, guid = SECRET, lines = {} }
        for i, t in ipairs(lines) do data.lines[i] = { leftText = t } end
        local ok, err = pcall(post, GameTooltip, data)
        return ok, ok and table.concat(added, " / ") or tostring(err)
    end
    local ok1, got1 = hover({ "Blackfathom Snapper", "Level 8", "Corpse", "Skinnable" })
    local ok2, got2 = hover({ "Blackfathom Tide Priestess", "Level 8", "Humanoid" })
    mob.dead = false
    local ok3, got3 = hover({ "Blackfathom Snapper", "Level 8", "Beast" })
    mob.dead, mob.level = true, SECRET
    local ok4, got4 = hover({ "Blackfathom Snapper", "Level ??", "Corpse", "Skinnable" })
    type = realType
    issecretvalue = nil
    for k, v in pairs(real) do _G[k] = v end
    for _, k in ipairs({ "GetUnit", "AddLine", "Show" }) do rawset(GameTooltip, k, nil) end
    EXPECT(ok1 and got1:find("Requires Skinning (1)", 1, true), "dungeon corpse: " .. got1)
    EXPECT(ok2 and got2 == "", "dungeon corpse the game does not mark: " .. got2)
    EXPECT(ok3 and got3 == "", "dungeon live mob: " .. got3)
    EXPECT(ok4 and got4 == "", "secret level: " .. got4)
    for _, u in ipairs(seen) do EXPECT(u == "mouseover" or u == "player", "unit passed: " .. tostring(u)) end
end
print("  PASS F34 dungeon tooltips: a secret tooltip unit falls back to mouseover, a secret GUID or level adds nothing, no Lua error")

-- F35: Phase 3b-2, the Classic-era mob list and skinning loot on WoW:
-- Forever (VMaNGOS at 1.12, tools/gather_db.py --source classic). A live
-- mob on the list gets the Requires line and the loot, headed as Classic
-- data; on a corpse the game's "Skinnable" line decides: without it no
-- line (already skinned, or Forever differs), with it the lines even for
-- a mob the list misses.
do
    local SM, SL, ST, SI = ProfBuddy.SkinnableMobs, ProfBuddy.SkinLoot, ProfBuddy.SkinLootTables, ProfBuddy.SkinItems
    -- the mobs m4ru checked in game (2026-10-02), and two Wowhead Classic calls
    EXPECT(SM[3130] and SM[3247] and SM[4129] and SM[4342], "skinnable mobs missing from the Classic list")
    EXPECT(not SM[3113] and not SM[3114] and not SM[2565], "a mob that cannot be skinned is on the list")
    EXPECT(ProfBuddy.SkinLootSource == "Classic", "loot source: " .. tostring(ProfBuddy.SkinLootSource))
    local n = 0
    for npc, idx in pairs(SL) do
        n = n + 1
        EXPECT(SM[npc] and type(ST[idx]) == "table" and #ST[idx] > 0, "loot for npc " .. npc)
        for _, e in ipairs(ST[idx]) do
            EXPECT(SI[e[1]] and e[2] >= 1 and e[2] <= 100 and e[3] >= 1 and e[4] >= e[3], "loot row for npc " .. npc)
        end
    end
    for npc in pairs(SM) do EXPECT(SL[npc], "skinnable npc " .. npc .. " has no loot") end
    EXPECT(n > 800, "only " .. n .. " mobs with loot")
    EXPECT(SI[2318] and SI[2318][1] == "Light Leather", "Light Leather")

    local post
    for _, c in ipairs(TOOLTIP_POSTCALLS) do if c.type == Enum.TooltipDataType.Unit then post = c.fn end end
    local real = { UnitExists = UnitExists, UnitCanAttack = UnitCanAttack, UnitIsDead = UnitIsDead,
                   UnitGUID = UnitGUID, UnitLevel = UnitLevel }
    local mob = { dead = false, level = 10, npc = 3130 }
    UnitExists = function() return true end
    UnitCanAttack = function() return not mob.dead end
    UnitIsDead = function() return mob.dead end
    UnitGUID = function() return "Creature-0-1-2-3-" .. mob.npc .. "-0000" end
    UnitLevel = function() return mob.level end
    local added = {}
    rawset(GameTooltip, "GetUnit", function() return "Mob", "mouseover" end)
    rawset(GameTooltip, "AddLine", function(_, t) added[#added + 1] = t end)
    rawset(GameTooltip, "AddDoubleLine", function(_, l, r) added[#added + 1] = l .. " = " .. r end)
    rawset(GameTooltip, "Show", function() end)
    local function hover(lines)
        added = {}
        local data = { type = Enum.TooltipDataType.Unit, lines = {} }
        for i, t in ipairs(lines) do data.lines[i] = { leftText = t } end
        post(GameTooltip, data)
        return table.concat(added, " / ")
    end
    local lizard = ST[SL[3130]]
    local first = SI[lizard[1][1]][1]

    -- a live Thunder Lizard: the Requires line, then its loot, marked Classic
    local got = hover({ "Thunder Lizard", "Level 10", "Beast" })
    EXPECT(got:find("Requires Skinning (1)", 1, true) and got:find("Your Skinning: 43", 1, true), "live lizard: " .. got)
    EXPECT(got:find("Skins into (Classic data):", 1, true) and got:find(first, 1, true)
           and got:find(lizard[1][2] .. "%", 1, true), "live lizard loot: " .. got)
    -- a live level-19 Hecklefang Snarler: the edge he checked in game
    mob.npc, mob.level = 4129, 19
    EXPECT(hover({ "Hecklefang Snarler", "Level 19", "Beast" }):find("Requires Skinning (90)", 1, true), "live snarler")
    -- its corpse: lines while the game says Skinnable, none once it stops
    mob.dead = true
    EXPECT(hover({ "Hecklefang Snarler", "Level 19", "Corpse", "Skinnable" }):find("Skins into (Classic data):", 1, true),
           "skinnable corpse")
    EXPECT(hover({ "Hecklefang Snarler", "Level 19", "Corpse" }) == "", "a corpse the game no longer marks skinnable")
    -- a corpse the list misses but the game marks: the Requires line, no loot
    mob.npc, mob.level = 999999, 12
    got = hover({ "Mystery Beast", "Level 12", "Corpse", "Skinnable" })
    EXPECT(got:find("Requires Skinning (20)", 1, true) and not got:find("Skins into", 1, true), "unlisted corpse: " .. got)
    -- the loot setting off keeps the Requires line
    mob.npc, mob.level, mob.dead = 3130, 10, false
    ProfBuddyDB.settings.gatherYieldTooltip = false
    got = hover({ "Thunder Lizard", "Level 10", "Beast" })
    ProfBuddyDB.settings.gatherYieldTooltip = nil
    EXPECT(got:find("Requires Skinning (1)", 1, true) and not got:find("Skins into", 1, true), "loot setting off: " .. got)
    for k, v in pairs(real) do _G[k] = v end
    for _, k in ipairs({ "GetUnit", "AddLine", "AddDoubleLine", "Show" }) do rawset(GameTooltip, k, nil) end
end
print("  PASS F35 Classic-era mob list: live mobs on it get Requires Skinning and their loot headed as Classic data, the game's Skinnable line decides on a corpse")

-- F36: Phase 3b-3, skinning loot learned as you skin. A loot window that
-- opens within 3 s of a Skinning cast succeeding (Forever's Skinning
-- spells 8613, 8617, 8618, 10768), or while that cast is under way, is the
-- skin's: each item is counted under the NPC ID the game names as the
-- loot's source, else the corpse the cast started on. Anything else is
-- left alone, and a secret value records nothing.
do
    local KN = ProfBuddy.Knowledge
    local real = { GetTime = GetTime, UnitGUID = UnitGUID, UnitIsDead = UnitIsDead,
                   GetNumLootItems = GetNumLootItems, GetLootSlotLink = GetLootSlotLink,
                   GetLootSlotInfo = GetLootSlotInfo, GetLootSourceInfo = GetLootSourceInfo }
    local now = 2000
    GetTime = function() return now end
    local corpse = "Creature-0-1-2-3-3130-0000AAAA"
    UnitGUID = function(u) if u == "mouseover" then return corpse end return "Player-1-00000001" end
    UnitIsDead = function(u) return u == "mouseover" end
    local slots, source = {}, "Creature-0-1-2-3-3130-0000BBBB"
    GetNumLootItems = function() return #slots end
    GetLootSlotLink = function(i) local e = slots[i]; return e and e.link end
    GetLootSlotInfo = function(i) local e = slots[i]; return 134251, e.name, e.qty, nil, e.q end
    GetLootSourceInfo = function() return source, 1 end
    local function item(id, name, qty) return { link = "|cffffffff|Hitem:" .. id .. "::::::::|h[" .. name .. "]|h|r", name = name, qty = qty, q = 1 } end
    local function cast(event, spell) FIRE(event, "player", "Cast-1", spell) end
    local function skin(loot, spell)
        cast("UNIT_SPELLCAST_START", spell or 8613)
        now = now + 2
        cast("UNIT_SPELLCAST_SUCCEEDED", spell or 8613)
        now = now + 0.5
        slots = loot
        FIRE("LOOT_OPENED", false, false)
        now = now + 10
    end
    ProfBuddyDB.skinLoot = nil
    skin({ item(2934, "Ruined Leather Scraps", 1), { name = "4 Copper", qty = 0 } })
    local rec = ProfBuddyDB.skinLoot and ProfBuddyDB.skinLoot[3130]
    EXPECT(rec and rec.n == 1 and rec.items[2934] and rec.items[2934].c == 1 and rec.items[2934].name == "Ruined Leather Scraps",
           "first skin not recorded")
    EXPECT(rec.seenBy[ProfBuddy:PlayerKey()] and rec.at, "seen by / at")
    -- one item in two slots counts once, both stacks together
    skin({ item(2318, "Light Leather", 1), item(2318, "Light Leather", 2) })
    EXPECT(rec.n == 2 and rec.items[2318].c == 1 and rec.items[2318].min == 3 and rec.items[2318].max == 3, "two stacks")
    -- normal corpse loot, another spell, a late window, a failed cast: nothing
    slots = { item(2318, "Light Leather", 1) }
    FIRE("LOOT_OPENED", false, false)
    skin({ item(2318, "Light Leather", 1) }, 2575)
    cast("UNIT_SPELLCAST_START", 8613); now = now + 2; cast("UNIT_SPELLCAST_SUCCEEDED", 8613)
    now = now + 4; slots = { item(2318, "Light Leather", 1) }; FIRE("LOOT_OPENED", false, false); now = now + 10
    cast("UNIT_SPELLCAST_START", 8617); now = now + 1; cast("UNIT_SPELLCAST_INTERRUPTED", 8617)
    slots = { item(2318, "Light Leather", 1) }; FIRE("LOOT_OPENED", false, false); now = now + 10
    EXPECT(rec.n == 2, "a window that was not a skin's was recorded: n = " .. rec.n)
    -- the loot window before the success: recorded once, the success after
    -- it does not claim the next window
    cast("UNIT_SPELLCAST_START", 8618); now = now + 1.5
    slots = { item(2318, "Light Leather", 1) }; FIRE("LOOT_OPENED", false, false)
    now = now + 0.2; cast("UNIT_SPELLCAST_SUCCEEDED", 8618); now = now + 1
    FIRE("LOOT_OPENED", false, false); now = now + 10
    EXPECT(rec.n == 3 and rec.items[2318].c == 2, "loot before success: n = " .. rec.n)
    -- no GetLootSourceInfo: the corpse under the cursor at the cast's start
    GetLootSourceInfo = nil
    corpse = "Creature-0-1-2-3-3247-0000CCCC"
    skin({ item(4232, "Medium Hide", 1) })
    EXPECT(ProfBuddyDB.skinLoot[3247] and ProfBuddyDB.skinLoot[3247].n == 1, "mouseover fallback")
    -- a dungeon: the source is secret, nothing is recorded, no error
    local SECRET = newproxy(true)
    getmetatable(SECRET).__index = function() error("secret indexed") end
    issecretvalue = function(v) return rawequal(v, SECRET) end
    local realType = type
    type = function(v) if rawequal(v, SECRET) then return "string" end return realType(v) end
    GetLootSourceInfo = function() return SECRET, 1 end
    corpse = SECRET
    local before = 0
    for _ in pairs(ProfBuddyDB.skinLoot) do before = before + 1 end
    local okD, errD = pcall(skin, { item(2318, "Light Leather", 1) })
    type = realType
    issecretvalue = nil
    local after = 0
    for _ in pairs(ProfBuddyDB.skinLoot) do after = after + 1 end
    EXPECT(okD and not PRINTED("Skinning loot record failed") and after == before, "secret source: " .. tostring(errD))
    for k, v in pairs(real) do _G[k] = v end
end
print("  PASS F36 skinning loot learned as you skin: a Skinning cast's loot window (after it or during it) is counted per mob, nothing else is, the corpse at the cast's start stands in for the loot source, a secret source records nothing")

-- F37: the gather tooltip lists the learned loot once a mob has 10 skins,
-- yours and your friends' together ("Skins into (seen N times):"), else
-- the Classic list.
do
    local KN = ProfBuddy.Knowledge
    ProfBuddyDB.skinLoot = { [3130] = { n = 6, at = 1, seenBy = {}, items = {
        [2934] = { c = 4, min = 1, max = 1, name = "Ruined Leather Scraps", q = 0 },
        [2318] = { c = 2, min = 1, max = 2, name = "Light Leather", q = 1 } } } }
    EXPECT(KN:LearnedLoot(3130) == nil, "learned loot under 10 skins")
    ProfBuddyDB.knowledgeShared = ProfBuddyDB.knowledgeShared or {}
    ProfBuddyDB.knowledgeShared["Pal-Forever"] = { at = time(), since = 0, records = {},
        loot = { [3130] = { at = 1, n = 4, items = { [2318] = { c = 3, min = 1, max = 3 },
                                                     [999001] = { c = 1, min = 1, max = 1 } } } } }
    local n, rows = KN:LearnedLoot(3130)
    EXPECT(n == 10 and rows[1][1] == 2318 and rows[1][2] == 50 and rows[1][3] == 1 and rows[1][4] == 3
           and rows[2][1] == 2934 and rows[2][2] == 40 and rows[3][1] == 999001 and rows[3][2] == 10,
           "learned rows")
    ProfBuddyDB.knowledgeShared["Pal-Forever"].loot[3130].n = 3
    EXPECT(KN:LearnedLoot(3130) == nil, "learned loot at 9 skins")
    ProfBuddyDB.knowledgeShared["Pal-Forever"].loot[3130].n = 4

    local post
    for _, c in ipairs(TOOLTIP_POSTCALLS) do if c.type == Enum.TooltipDataType.Unit then post = c.fn end end
    local real = { UnitExists = UnitExists, UnitCanAttack = UnitCanAttack, UnitIsDead = UnitIsDead,
                   UnitGUID = UnitGUID, UnitLevel = UnitLevel }
    UnitExists = function() return true end
    UnitCanAttack = function() return true end
    UnitIsDead = function() return false end
    UnitGUID = function() return "Creature-0-1-2-3-3130-0000" end
    UnitLevel = function() return 10 end
    local added = {}
    rawset(GameTooltip, "GetUnit", function() return "Mob", "mouseover" end)
    rawset(GameTooltip, "AddLine", function(_, t) added[#added + 1] = t end)
    rawset(GameTooltip, "AddDoubleLine", function(_, l, r) added[#added + 1] = l .. " = " .. r end)
    rawset(GameTooltip, "Show", function() end)
    local function hover()
        added = {}
        post(GameTooltip, { type = Enum.TooltipDataType.Unit, lines = { { leftText = "Thunder Lizard" } } })
        return table.concat(added, " / ")
    end
    local got = hover()
    EXPECT(got:find("Skins into (seen 10 times):", 1, true) and got:find("Light Leather|r  x1-3 = |cffc8b08850%", 1, true)
           and got:find("item:999001", 1, true) and not got:find("Classic data", 1, true), "learned tooltip: " .. got)
    ProfBuddyDB.knowledgeShared["Pal-Forever"] = nil
    got = hover()
    EXPECT(got:find("Skins into (Classic data):", 1, true), "under 10 skins: " .. got)
    for k, v in pairs(real) do _G[k] = v end
    for _, k in ipairs({ "GetUnit", "AddLine", "AddDoubleLine", "Show" }) do rawset(GameTooltip, k, nil) end
    ProfBuddyDB.skinLoot = nil
end
print("  PASS F37 learned loot replaces the Classic list at 10 skins (yours and friends' together), percents from skins, stacks from both")

-- F38: sharing skinning loot, and friends' professions (COMM_REV 11). A
-- KNOW_REQ asks for loot (s) and names the friend's professions before
-- ours; a profession or the loot not asked for before resets `since`. A
-- KNOW_DATA carries our loot only when asked, is sanitized and capped,
-- and a rev-10 reply leaves the loot to be asked for again.
do
    local KN, Comm = ProfBuddy.Knowledge, ProfBuddy.Comm
    local AS = LibStub("AceSerializer-3.0")
    local SENT = {}
    local realWhisper = Comm.SendWhisper
    Comm.SendWhisper = function(_, t, d, target, prio) SENT[#SENT + 1] = { t = t, d = d, to = target } end
    local function deliver(from, msg) Comm:OnMessageReceived("PBuddy", AS:Serialize(msg), "WHISPER", from) end
    local function last(t) for i = #SENT, 1, -1 do if SENT[i].t == t then return SENT[i] end end end
    local PAL = "Pal-Forever"
    ProfBuddyDB.contacts[PAL] = { trusted = true, autoSync = false, lastSync = 0 }
    ProfBuddyDB.knowledgeShared[PAL] = nil
    local sync = { _type = "SYNC_DATA", _commrev = 11, class = "MAGE", level = 20, faction = "Horde", partial = true,
                   professions = { Tailoring = { skillLevel = 50, maxSkill = 75, recipeNames = {} },
                                   Enchanting = { skillLevel = 40, maxSkill = 75, recipeNames = {} } } }
    deliver(PAL, sync)
    local req = last("KNOW_REQ")
    EXPECT(req and req.to == PAL and req.d.s == true and req.d.since == 0, "KNOW_REQ without s")
    local list = table.concat(req.d.profs, ",")
    EXPECT(list:find("^Enchanting,Tailoring,Cooking,") and select(2, list:gsub("Enchanting", "")) == 1,
           "KNOW_REQ profs: " .. list)

    -- our answer carries loot only when asked
    ProfBuddyDB.skinLoot = { [3130] = { n = 3, at = 4000, seenBy = {}, items = {
        [2934] = { c = 2, min = 1, max = 1, name = "Ruined Leather Scraps" },
        [2318] = { c = 1, min = 1, max = 2, name = "Light Leather" } } } }
    Comm._knowServed = {}
    deliver(PAL, { _type = "KNOW_REQ", since = 0, profs = { "Leatherworking" } })
    EXPECT(last("KNOW_DATA").d.s == nil, "loot sent unasked")
    Comm._knowServed = {}
    deliver(PAL, { _type = "KNOW_REQ", since = 0, profs = { "Leatherworking" }, s = true })
    local share = last("KNOW_DATA").d
    local l = share.s and share.s[3130]
    EXPECT(l and l.n == 3 and l.i[1][1] == 2934 and l.i[1][2] == 2 and l.i[2][1] == 2318 and l.i[2][4] == 2
           and l.i[1].name == nil, "loot on the wire")
    EXPECT(share.at >= 4000, "share at: " .. tostring(share.at))

    -- the round trip, as if Pal sent it
    Comm._knowPending[PAL] = time()
    Comm._knowAskedProfs = { [PAL] = req.d.profs }
    share._type, share._commrev = "KNOW_DATA", 13
    deliver(PAL, share)
    local fs = ProfBuddyDB.knowledgeShared[PAL]
    EXPECT(fs and fs.loot and fs.loot[3130] and fs.loot[3130].n == 3 and fs.loot[3130].items[2318].max == 2,
           "loot round trip")
    EXPECT(fs.asked.Enchanting and fs.asked.Tailoring and fs.askedLoot == true and fs.askedNodes == true, "asked state")
    local since = KN:RequestFor(PAL)
    EXPECT(since == fs.since and since > 0, "since kept for the same ask: " .. tostring(since))
    -- Pal learns a new profession: asked from 0 again
    ProfBuddyDB.characters[PAL].professions.Alchemy = { skillLevel = 1, maxSkill = 75, recipes = {} }
    EXPECT(KN:RequestFor(PAL) == 0, "a new profession kept since")
    ProfBuddyDB.characters[PAL].professions.Alchemy = nil
    -- a rev-11 reply (skinning loot, no node loot): asked again from 0
    Comm._knowPending[PAL] = time()
    Comm._knowAskedProfs = { [PAL] = req.d.profs }
    deliver(PAL, { _type = "KNOW_DATA", _commrev = 11, at = 4050, npcs = {}, r = {} })
    EXPECT(fs.askedLoot == true and fs.askedNodes == nil and KN:RequestFor(PAL) == 0, "a rev-11 reply counted as node loot asked")
    -- a rev-10 reply: the loot is asked for again from 0
    Comm._knowPending[PAL] = time()
    Comm._knowAskedProfs = { [PAL] = req.d.profs }
    deliver(PAL, { _type = "KNOW_DATA", _commrev = 10, at = 4100, npcs = {}, r = {} })
    EXPECT(fs.askedLoot == nil and KN:RequestFor(PAL) == 0, "a rev-10 reply counted as loot asked")

    -- sanitizing and caps
    local function tryLoot(s)
        ProfBuddyDB.knowledgeShared[PAL] = nil
        Comm._knowPending[PAL] = time()
        deliver(PAL, { _type = "KNOW_DATA", _commrev = 11, at = 4200, npcs = {}, r = {}, s = s })
        return ProfBuddyDB.knowledgeShared[PAL]
    end
    local many = {}
    for i = 1, 1501 do many[i] = { a = 1, n = 1, i = {} } end
    EXPECT(tryLoot(many) == nil, "1501 mobs were stored")
    local items = {}
    for i = 1, 13 do items[i] = { 2318, 1, 1, 1 } end
    EXPECT(tryLoot({ [3130] = { a = 1, n = 20, i = items } }) == nil, "13 items on one mob were stored")
    EXPECT(tryLoot("junk") == nil, "a non-table s was stored")
    local got = tryLoot({ [3130] = { a = 1, n = 5, i = { { 2318, 9, 0, 999 }, { "x" } } }, [0] = { n = 1, i = {} },
                         [3247] = { a = 1, n = 0, i = { { 2318, 1, 1, 1 } } } })
    local e = got and got.loot[3130] and got.loot[3130].items[2318]
    EXPECT(e and e.c == 5 and e.min == 1 and e.max == 200 and got.loot[0] == nil and got.loot[3247] == nil,
           "loot clamps")
    ProfBuddyDB.knowledgeShared[PAL] = nil
    ProfBuddyDB.contacts[PAL] = nil
    ProfBuddyDB.characters[PAL] = nil
    ProfBuddyDB.skinLoot = nil
    Comm.SendWhisper = realWhisper
end
print("  PASS F38 sharing: KNOW_REQ asks for loot and names the friend's professions first, since resets for a new profession or loot; loot sent only when asked, round trip stored, rev-10 reply asks again, caps and clamps")

-- F39: a known recipe that comes with the profession (learnFrom
-- "automatic") reads "Source: Learned with <profession>" when nothing was
-- seen for it; a recipe a trainer was seen teaching keeps the trainer.
do
    local TSF, st = ProfBuddy.TradeSkillFrame, ProfBuddy.TradeSkillFrame.state
    local SHOWN = {}
    rawset(TSF.detSource, "SetText", function(_, t) SHOWN.src = t end)
    C_TradeSkillUI.OpenTradeSkill(185)
    TS_LIST_READY()
    FLUSH()
    st.showTab, st.searchText = "known", ""
    TSF:RefreshRecipeList()
    st.selected = "Charred Wolf Meat"
    TSF:RefreshDetailPanel()
    EXPECT(SHOWN.src == "Source: |cff88ccffLearned with Cooking|r", "Charred Wolf Meat: " .. tostring(SHOWN.src))
    C_TradeSkillUI.OpenTradeSkill(393)
    TS_LIST_READY()
    FLUSH()
    st.showTab, st.searchText = "known", ""
    TSF:RefreshRecipeList()
    st.selected = "Camp Chair"
    TSF:RefreshDetailPanel()
    EXPECT(SHOWN.src and SHOWN.src:find("Trainer - Mooranta", 1, true), "Camp Chair: " .. tostring(SHOWN.src))
    rawset(TSF.detSource, "SetText", nil)
end
print("  PASS F39 a known starting recipe reads Source: Learned with <profession>; a seen trainer still wins")

-- F40: mobs known from play, and the game's other corpse lines (WoW:
-- Forever). A mob off the Classic list that you or a friend skinned gets
-- the Skinning lines while alive. A corpse reading "Requires Mining",
-- "Requires Herbalism" or "Requires Engineering" (Forever's GlobalStrings
-- UNIT_SKINNABLE_ROCK, _HERB, _BOLTS) gets that profession's lines from
-- its level, and a mob mined, gathered from or salvaged with Forever's
-- corpse spells (1235230, 1235236, 1235244) is remembered for its live
-- tooltip.
do
    local KN = ProfBuddy.Knowledge
    local post
    for _, c in ipairs(TOOLTIP_POSTCALLS) do if c.type == Enum.TooltipDataType.Unit then post = c.fn end end
    local real = { UnitExists = UnitExists, UnitCanAttack = UnitCanAttack, UnitIsDead = UnitIsDead,
                   UnitGUID = UnitGUID, UnitLevel = UnitLevel, GetTime = GetTime,
                   GetNumLootItems = GetNumLootItems, GetLootSlotLink = GetLootSlotLink,
                   GetLootSlotInfo = GetLootSlotInfo, GetLootSourceInfo = GetLootSourceInfo }
    local mob = { dead = false, level = 30, npc = 777001 }
    UnitExists = function() return true end
    UnitCanAttack = function() return not mob.dead end
    UnitIsDead = function(u) return mob.dead end
    UnitGUID = function() return "Creature-0-1-2-3-" .. mob.npc .. "-0000" end
    UnitLevel = function() return mob.level end
    local added = {}
    rawset(GameTooltip, "GetUnit", function() return "Mob", "mouseover" end)
    rawset(GameTooltip, "AddLine", function(_, t) added[#added + 1] = t end)
    rawset(GameTooltip, "AddDoubleLine", function(_, l, r) added[#added + 1] = l .. " = " .. r end)
    rawset(GameTooltip, "Show", function() end)
    local function hover(lines)
        added = {}
        local data = { type = Enum.TooltipDataType.Unit, lines = {} }
        for i, t in ipairs(lines or { "Mob" }) do data.lines[i] = { leftText = t } end
        post(GameTooltip, data)
        return table.concat(added, " / ")
    end
    EXPECT(not ProfBuddy.SkinnableMobs[777001], "777001 is on the list")
    EXPECT(hover() == "", "an unknown live mob got lines")
    -- you skinned it once: live, it now reads Skinning (no loot list yet)
    ProfBuddyDB.skinLoot = { [777001] = { n = 1, at = 1, seenBy = {}, items = { [2318] = { c = 1, min = 1, max = 1 } } } }
    local got = hover()
    EXPECT(got:find("Requires Skinning (150)", 1, true) and not got:find("Skins into", 1, true), "skinned once: " .. got)
    -- a friend's skin counts the same
    ProfBuddyDB.skinLoot = nil
    ProfBuddyDB.knowledgeShared["Pal-Forever"] = { at = time(), since = 0, records = {},
        loot = { [777001] = { at = 1, n = 2, items = {} } } }
    EXPECT(hover():find("Requires Skinning (150)", 1, true), "a friend's skin")
    ProfBuddyDB.knowledgeShared["Pal-Forever"] = nil

    -- the game's other corpse lines
    mob.dead, mob.level = true, 12
    got = hover({ "Rock Thing", "Corpse", "Requires Mining" })
    EXPECT(got:find("Requires Mining (20)", 1, true) and got:find("Your Mining: ", 1, true), "mining corpse: " .. got)
    EXPECT(hover({ "Bog Thing", "Corpse", "Requires Herbalism" }):find("Requires Herbalism (20)", 1, true), "herb corpse")
    got = hover({ "Clank Thing", "Corpse", "Requires Engineering" })
    EXPECT(got:find("Requires Engineering (20)", 1, true), "engineering corpse: " .. got)
    ProfBuddyDB.settings.gatherShowUnlearned = false
    EXPECT(hover({ "Clank Thing", "Corpse", "Requires Engineering" }) == "", "unlearned Engineering shown with the setting off")
    ProfBuddyDB.settings.gatherShowUnlearned = nil
    EXPECT(hover({ "Rock Thing", "Corpse" }) == "", "a corpse with no game line")

    -- mining a mob with Forever's spell remembers it for the live tooltip
    local now = 3000
    GetTime = function() return now end
    UnitGUID = function() return "Creature-0-1-2-3-777002-0000" end
    GetNumLootItems = function() return 1 end
    GetLootSlotLink = function() return "|cffffffff|Hitem:2770::::::::|h[Copper Ore]|h|r" end
    GetLootSlotInfo = function() return 0, "Copper Ore", 2, nil, 1 end
    GetLootSourceInfo = function() return "Creature-0-1-2-3-777002-0000", 2 end
    FIRE("UNIT_SPELLCAST_START", "player", "Cast-9", 1235230); now = now + 2
    FIRE("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-9", 1235230); now = now + 0.5
    FIRE("LOOT_OPENED", false, false); now = now + 10
    EXPECT(ProfBuddyDB.gatheredMobs and ProfBuddyDB.gatheredMobs[777002] == "Mining"
           and (ProfBuddyDB.skinLoot == nil or ProfBuddyDB.skinLoot[777002] == nil), "mined mob not remembered as Mining")
    FIRE("UNIT_SPELLCAST_START", "player", "Cast-10", 1235236); now = now + 2
    FIRE("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-10", 1235236); now = now + 0.5
    GetLootSourceInfo = function() return "Creature-0-1-2-3-777003-0000", 1 end
    FIRE("LOOT_OPENED", false, false); now = now + 10
    EXPECT(ProfBuddyDB.gatheredMobs[777003] == "Herbalism", "herb mob not remembered")
    mob.dead, mob.level, mob.npc = false, 30, 777002
    UnitGUID = function() return "Creature-0-1-2-3-" .. mob.npc .. "-0000" end
    got = hover()
    EXPECT(got:find("Requires Mining (150)", 1, true) and not got:find("Skins into", 1, true), "live mined mob: " .. got)
    -- its corpse with no game line: the game wins
    mob.dead = true
    EXPECT(hover({ "Rock Thing", "Corpse" }) == "", "a remembered mob's corpse with no game line")
    ProfBuddyDB.gatheredMobs = nil
    for k, v in pairs(real) do _G[k] = v end
    for _, k in ipairs({ "GetUnit", "AddLine", "AddDoubleLine", "Show" }) do rawset(GameTooltip, k, nil) end
end
print("  PASS F40 mobs known from play: a mob you or a friend skinned reads Skinning alive; Requires Mining / Herbalism / Engineering corpses get their lines; mobs mined or gathered with Forever's corpse spells are remembered for the live tooltip")

-- F41: /pb bug carries the last gathering tooltip PB added lines to
-- (ProfBuddyDB.lastGather): a node from the node hook with the game's own
-- line it replaced, a mob or corpse from the unit hook with why PB showed
-- it and where the loot came from. Written only when it changes.
do
    local real = { UnitExists = UnitExists, UnitCanAttack = UnitCanAttack, UnitIsDead = UnitIsDead,
                   UnitGUID = UnitGUID, UnitLevel = UnitLevel, UnitName = UnitName, time = time }
    ProfBuddyDB.lastGather = nil
    -- a node, through the node hook
    local onUpdate = GameTooltip._h.OnUpdate
    local left = {}
    for i = 1, 3 do
        left[i] = CreateFrame("Frame", "GameTooltipTextLeft" .. i)
        rawset(left[i], "SetText", function(self, t) self._text = t end)
        rawset(left[i], "GetText", function(self) return self._text end)
    end
    rawset(GameTooltip, "GetUnit", function() return nil end)
    rawset(GameTooltip, "GetItem", function() return nil end)
    rawset(GameTooltip, "NumLines", function() return 2 end)
    rawset(GameTooltip, "AddLine", function() end)
    rawset(GameTooltip, "AddDoubleLine", function() end)
    rawset(GameTooltip, "Show", function() end)
    left[1]._text, left[2]._text = "Tin Vein", "Requires Mining"
    onUpdate(GameTooltip, 1)
    local g = ProfBuddyDB.lastGather
    EXPECT(g and g.kind == "node" and g.name == "Tin Vein" and g.shown == "Requires Mining (65)"
           and g.gameLine == "Requires Mining" and g.why == "node table" and g.at == 5000, "node record")
    -- the next passes (the line is PB's now) keep the record and its game line
    time = function() return 6000 end
    onUpdate(GameTooltip, 1)
    EXPECT(ProfBuddyDB.lastGather == g and g.at == 5000 and g.gameLine == "Requires Mining", "rewritten on every pass")
    -- a skill-up mid-hover rewrites it; the game's line (gone from the
    -- tooltip by then) carries over
    g.yours = "Your Mining: 0"
    onUpdate(GameTooltip, 1)
    EXPECT(ProfBuddyDB.lastGather ~= g and ProfBuddyDB.lastGather.at == 6000
           and ProfBuddyDB.lastGather.gameLine == "Requires Mining", "game line after a rewrite")
    local text = ProfBuddy.BuildBugReport()
    EXPECT(text:find("  Node: Tin Vein", 1, true) and text:find("Why: node table; the game's line: Requires Mining", 1, true),
           "report: " .. text)
    rawset(GameTooltip, "NumLines", nil); rawset(GameTooltip, "GetItem", nil)

    -- a live mob on the list, then its corpse, through the unit hook
    local post
    for _, c in ipairs(TOOLTIP_POSTCALLS) do if c.type == Enum.TooltipDataType.Unit then post = c.fn end end
    local mob = { dead = false }
    UnitExists = function() return true end
    UnitCanAttack = function() return not mob.dead end
    UnitIsDead = function() return mob.dead end
    UnitGUID = function() return "Creature-0-1-2-3-3130-0000" end
    UnitLevel = function() return 10 end
    UnitName = function(u) if u == "mouseover" then return "Thunder Lizard" end return real.UnitName(u) end
    rawset(GameTooltip, "GetUnit", function() return "Thunder Lizard", "mouseover" end)
    post(GameTooltip, { type = Enum.TooltipDataType.Unit, lines = { { leftText = "Thunder Lizard" } } })
    g = ProfBuddyDB.lastGather
    EXPECT(g.kind == "mob" and g.name == "Thunder Lizard" and g.npcID == 3130 and g.level == 10
           and g.shown == "Requires Skinning (1)" and g.yours == "Your Skinning: 43" and g.why == "mob list"
           and g.loot == "Classic data" and g.at == 6000, "mob record")
    mob.dead = true
    post(GameTooltip, { type = Enum.TooltipDataType.Unit, lines = { { leftText = "Thunder Lizard" }, { leftText = "Skinnable" } } })
    g = ProfBuddyDB.lastGather
    EXPECT(g.kind == "corpse" and g.why == "the game's corpse line" and g.gameLine == "Skinnable", "corpse record")
    text = ProfBuddy.BuildBugReport()
    EXPECT(text:find("  Mob: Thunder Lizard (NPC 3130, level 10, corpse)", 1, true)
           and text:find("PB showed: Requires Skinning (1), Your Skinning: 43, loot from Classic data", 1, true)
           and text:find("Why: the game's corpse line; the game's line: Skinnable", 1, true), "report: " .. text)
    EXPECT(text:find("corpse)\n  Where: ", 1, true), "Where line: " .. text)
    -- the window builds with it: the editbox inside a scroll frame that
    -- clips it, opened at the top with the cursor at the start
    local made, realCreate = {}, CreateFrame
    CreateFrame = function(kind, name, parent, template)
        local fr = realCreate(kind, name, parent, template)
        made[#made + 1] = { kind = kind, template = template, f = fr }
        rawset(fr, "SetScrollChild", function(self, c) self._child = c end)
        rawset(fr, "SetVerticalScroll", function(self, v) self._scroll = v end)
        rawset(fr, "SetCursorPosition", function(self, v) self._cursor = v end)
        rawset(fr, "SetText", function(self, t) self._text = t end)
        return fr
    end
    ProfBuddy.bugFrame = nil
    local ok, err = pcall(ProfBuddy.ShowBugReport, ProfBuddy)
    CreateFrame = realCreate
    EXPECT(ok, "bug window: " .. tostring(err))
    local bf = ProfBuddy.bugFrame
    local sf, eb = bf and bf.sf, bf and bf.eb
    local sfKind
    for _, m in ipairs(made) do if m.f == sf then sfKind = m.kind .. "/" .. tostring(m.template) end end
    EXPECT(sfKind == "ScrollFrame/UIPanelScrollFrameTemplate" and sf._child == eb and eb._parent == sf,
           "editbox not in a scroll frame: " .. tostring(sfKind))
    EXPECT(sf._scroll == 0 and eb._cursor == 0 and eb._text:find("Last gathering tooltip", 1, true),
           "window not opened at the top")
    if ProfBuddy.bugFrame then ProfBuddy.bugFrame:Hide() end
    for k, v in pairs(real) do _G[k] = v end
    for _, k in ipairs({ "GetUnit", "AddLine", "AddDoubleLine", "Show" }) do rawset(GameTooltip, k, nil) end
    ProfBuddyDB.lastGather = nil
end
print("  PASS F41 /pb bug: the last node, mob or corpse PB added gathering lines to, with what it showed, why, and the game's line; kept until it changes")

-- F42: Phase 3b-4, ore vein and herb loot learned as you gather. A Mining
-- or Herbalism cast (Forever's OPEN_LOCK spells) names its node from what
-- the game says the cast was sent at (2.2.11), never from the cursor or the
-- last node tooltip; its loot window counts under that name. No name, a
-- secret one, a node PB does not know or two that disagree: nothing is
-- recorded, and a node is never taken for a mob.
do
    local real = { GetTime = GetTime, time = time, GetNumLootItems = GetNumLootItems,
                   GetLootSlotLink = GetLootSlotLink, GetLootSlotInfo = GetLootSlotInfo,
                   GetLootSourceInfo = GetLootSourceInfo, UnitIsDead = UnitIsDead }
    local now, clock = 7000, 9000
    GetTime = function() return now end
    time = function() return clock end
    UnitIsDead = function() return false end
    local slots = {}
    GetNumLootItems = function() return #slots end
    GetLootSlotLink = function(i) return slots[i].link end
    GetLootSlotInfo = function(i) return 0, slots[i].name, slots[i].qty, nil, 1 end
    GetLootSourceInfo = function() return "GameObject-0-1-2-3-1731-0000ABCD", 1 end
    local function item(id, name, qty) return { link = "|cffffffff|Hitem:" .. id .. "::::::::|h[" .. name .. "]|h|r", name = name, qty = qty } end
    local tl1 = _G.GameTooltipTextLeft1 or CreateFrame("Frame", "GameTooltipTextLeft1")
    rawset(tl1, "GetText", function(self) return self._text end)
    rawset(GameTooltip, "IsShown", function() return true end)
    local casts = 0
    local function sent(target, spell, guid) FIRE("UNIT_SPELLCAST_SENT", "player", target, guid, spell) end
    local function start(spell, guid) now = now + 0.2; FIRE("UNIT_SPELLCAST_START", "player", guid, spell) end
    local function finish(spell, guid, loot)
        now = now + 2; FIRE("UNIT_SPELLCAST_SUCCEEDED", "player", guid, spell); now = now + 0.5
        slots = loot
        FIRE("LOOT_OPENED", false, false); now = now + 10
    end
    -- one gather, the event sent twice as on Forever
    local function gather(spell, target, loot)
        casts = casts + 1
        local guid = "Cast-" .. casts
        sent(target, spell, guid); sent(target, spell, guid)
        start(spell, guid)
        finish(spell, guid, loot)
    end
    ProfBuddyDB.nodeLoot, ProfBuddyDB.gatheredMobs, ProfBuddyDB.lastGather = nil, nil, nil
    local mobsBefore = ProfBuddyDB.skinLoot

    -- the cursor is on another vein, whose tooltip PB also drew last
    tl1._text = "Tin Vein"
    ProfBuddyDB.lastGather = { kind = "node", name = "Tin Vein", at = clock }
    gather(2575, "Copper Vein", { item(2770, "Copper Ore", 1), item(2835, "Rough Stone", 2) })
    local r = ProfBuddyDB.nodeLoot and ProfBuddyDB.nodeLoot["Copper Vein"]
    EXPECT(r and r.n == 1 and r.prof == "Mining" and r.items[2770].c == 1 and r.items[2835].max == 2
           and r.seenBy[ProfBuddy:PlayerKey()] and not ProfBuddyDB.nodeLoot["Tin Vein"], "Copper Vein gather")
    gather(10248, "Copper Vein", { item(2770, "Copper Ore", 1) })
    EXPECT(r.n == 2 and r.items[2770].c == 2 and r.items[2835].c == 1, "a second gather (another Mining rank)")
    EXPECT(ProfBuddyDB.gatheredMobs == nil and ProfBuddyDB.skinLoot == mobsBefore, "a node taken for a mob")
    -- herbs, with the cursor on another herb
    tl1._text = "Mageroyal"
    gather(2366, "Bruiseweed", { item(2453, "Bruiseweed", 2) })
    local h = ProfBuddyDB.nodeLoot["Bruiseweed"]
    EXPECT(h and h.n == 1 and h.prof == "Herbalism" and not ProfBuddyDB.nodeLoot["Mageroyal"], "Bruiseweed with the cursor on Mageroyal")

    -- no name, though the cursor and the last tooltip name a node: nothing
    local function total() local n = 0; for _, x in pairs(ProfBuddyDB.nodeLoot) do n = n + x.n end return n end
    local ore = { item(2770, "Copper Ore", 1) }
    tl1._text = "Copper Vein"
    ProfBuddyDB.lastGather = { kind = "node", name = "Copper Vein", at = clock }
    gather(2575, nil, ore)
    gather(2575, "", ore)
    gather(2575, "Mystery Vein", ore)
    gather(2575, "Bruiseweed", ore)   -- an herb is no Mining node
    casts = casts + 1
    start(2575, "Cast-" .. casts); finish(2575, "Cast-" .. casts, ore)   -- the event never came
    EXPECT(total() == 3, "an unnamed node counted: " .. total())
    -- a secret name, or a secret cast GUID: no error
    local SECRET = newproxy(true)
    getmetatable(SECRET).__index = function() error("secret indexed") end
    getmetatable(SECRET).__eq = function() error("secret compared") end
    issecretvalue = function(v) return rawequal(v, SECRET) end
    local realType = type
    type = function(v) if rawequal(v, SECRET) then return "string" end return realType(v) end
    -- looking a secret up in a table is an error in the game too
    setmetatable(ProfBuddy.MiningNodes, { __index = function(_, k) if rawequal(k, SECRET) then error("secret key") end end })
    local okS, errS = pcall(gather, 2575, SECRET, ore)
    setmetatable(ProfBuddy.MiningNodes, nil)
    EXPECT(okS and total() == 3 and ProfBuddyDB.gatheredMobs == nil, "a secret node: " .. tostring(errS))
    okS, errS = pcall(function()
        sent("Copper Vein", 2575, SECRET); start(2575, SECRET); finish(2575, SECRET, ore)
        sent("Copper Vein", 2575, SECRET); FIRE("UNIT_SPELLCAST_FAILED", "player", SECRET, 2575)
        start(2575, SECRET); finish(2575, SECRET, ore)
    end)
    type = realType
    issecretvalue = nil
    EXPECT(okS and total() == 4 and r.n == 3, "a secret cast GUID: " .. tostring(errS) .. " " .. total())

    -- a click that failed leaves no name behind for the next cast
    sent("Copper Vein", 2575, "F1"); FIRE("UNIT_SPELLCAST_FAILED", "player", "F1", 2575)
    start(2575, "F2"); finish(2575, "F2", ore)
    EXPECT(total() == 4, "a failed click named the next cast")
    sent("Copper Vein", 2575, "F3"); FIRE("UNIT_SPELLCAST_FAILED", "player", "F3", 2575)
    sent("Tin Vein", 2575, "F4"); start(2575, "F4"); finish(2575, "F4", { item(2771, "Tin Ore", 1) })
    EXPECT(total() == 5 and ProfBuddyDB.nodeLoot["Tin Vein"].n == 1, "the click after a failed one")
    -- two nodes named with no word on which failed: nothing
    sent("Copper Vein", 2575, "G1"); sent("Tin Vein", 2575, "G2"); start(2575, "G2"); finish(2575, "G2", ore)
    EXPECT(total() == 5, "guessed between two nodes")
    -- an old name is not used
    sent("Copper Vein", 2575, "H1"); now = now + 6; start(2575, "H1"); finish(2575, "H1", ore)
    EXPECT(total() == 5, "a name from 6 s ago")
    -- clicking again during the cast, on the same vein or another: that
    -- click fails and the cast under way still counts, under its own name
    for i, other in ipairs({ "Copper Vein", "Tin Vein" }) do
        local a, b = "J" .. i, "K" .. i
        sent("Copper Vein", 2575, a); start(2575, a); now = now + 0.5
        sent(other, 2575, b); FIRE("UNIT_SPELLCAST_FAILED", "player", b, 2575)
        finish(2575, a, ore)
        EXPECT(total() == 5 + i and r.n == 3 + i, "a second click on " .. other .. " during the cast")
    end
    -- the cast itself interrupted: its loot never comes, and a loot window
    -- right after (a corpse) is not its
    sent("Copper Vein", 2575, "L1"); start(2575, "L1"); FIRE("UNIT_SPELLCAST_INTERRUPTED", "player", "L1", 2575)
    slots = ore; FIRE("LOOT_OPENED", false, false); now = now + 10
    EXPECT(total() == 7, "an interrupted cast counted")
    -- the first of two clicks fails, by its own cast GUID: the second names
    sent("Copper Vein", 2575, "N1"); sent("Tin Vein", 2575, "N2"); FIRE("UNIT_SPELLCAST_FAILED", "player", "N1", 2575)
    start(2575, "N2"); finish(2575, "N2", ore)
    EXPECT(total() == 8 and ProfBuddyDB.nodeLoot["Tin Vein"].n == 2, "the second of two clicks")
    -- a Mining click just before says nothing about a Herbalism cast
    sent("Copper Vein", 2575, "P1"); sent("Bruiseweed", 2366, "P2"); start(2366, "P2")
    finish(2366, "P2", { item(2453, "Bruiseweed", 1) })
    EXPECT(total() == 9 and h.n == 2, "a Mining click named an herb")
    -- never failed, never started: capped
    for i = 1, 100 do sent("Copper Vein", 2575, "M" .. i) end
    EXPECT(#ProfBuddy.Knowledge._sent <= 20, "clicks pile up")
    now = now + 10
    -- an unnamed node with a corpse under the cursor and no loot source
    -- from the game: still not taken for that mob
    GetLootSourceInfo = nil
    local realGUID = UnitGUID
    UnitIsDead = function() return true end
    UnitGUID = function() return "Creature-0-1-2-3-3130-0000" end
    gather(2575, "Mystery Vein", ore)
    UnitGUID = realGUID
    UnitIsDead = function() return false end
    EXPECT(ProfBuddyDB.gatheredMobs == nil and total() == 9, "an unnamed node recorded as a mob")
    rawset(GameTooltip, "IsShown", nil)
    ProfBuddyDB.lastGather = nil
    for k, v in pairs(real) do _G[k] = v end
end
print("  PASS F42 ore vein and herb loot learned as you gather: named by the game's cast target, never the cursor or the last tooltip; nothing for a missing, secret, unknown, stale, failed or doubtful name; a second click keeps the cast; never taken for a mob")

-- F43: the node tooltip gets its loot list (Classic data, or "seen N
-- times" at 10 gathers, yours and friends'), once per tooltip, under the
-- Requires line. Loot shows for professions you have; "Unlearned too"
-- (gatherLootUnlearned, off by default) shows it for the others, on beasts
-- as well; "Gathering loot" off hides all of it.
do
    EXPECT(ProfBuddy.NodeLoot and ProfBuddy.NodeLoot["Copper Vein"] and ProfBuddy.NodeItems[2770]
           and ProfBuddyDB.settings.gatherLootUnlearned == false, "node data or setting default")
    local cv = ProfBuddy.NodeLootTables[ProfBuddy.NodeLoot["Copper Vein"]]
    EXPECT(cv[1][1] == 2770 and cv[1][2] == 100, "Copper Vein's first row")
    local n = 0
    for name in pairs(ProfBuddy.MiningNodes) do n = n + 1; EXPECT(ProfBuddy.NodeLoot[name], "no loot for " .. name) end
    for name in pairs(ProfBuddy.HerbNodes) do n = n + 1; EXPECT(ProfBuddy.NodeLoot[name], "no loot for " .. name) end

    -- a tooltip whose lines the hook can read back, as the game's are
    local lines = {}
    for i = 1, 30 do
        local fs = _G["GameTooltipTextLeft" .. i] or CreateFrame("Frame", "GameTooltipTextLeft" .. i)
        rawset(fs, "SetText", function(_, t) lines[i] = t end)
        rawset(fs, "GetText", function() return lines[i] end)
    end
    rawset(GameTooltip, "GetUnit", function() return nil end)
    rawset(GameTooltip, "GetItem", function() return nil end)
    rawset(GameTooltip, "NumLines", function() return #lines end)
    rawset(GameTooltip, "AddLine", function(_, t) lines[#lines + 1] = t end)
    rawset(GameTooltip, "AddDoubleLine", function(_, l, r) lines[#lines + 1] = l .. " = " .. r end)
    rawset(GameTooltip, "Show", function() end)
    local onUpdate = GameTooltip._h.OnUpdate
    local function hover(name, game, passes)
        lines = { name, game }
        for _ = 1, passes or 1 do onUpdate(GameTooltip, 1) end
        return table.concat(lines, " / ")
    end
    -- Mining is learned in the fixture: the Classic list, once over many passes
    local got = hover("Tin Vein", "Requires Mining", 5)
    local _, heads = got:gsub("Mines into %(Classic data%):", "")
    EXPECT(got:find("Requires Mining (65)", 1, true) and heads == 1 and got:find("Tin Ore", 1, true), "Tin Vein: " .. got)
    EXPECT(ProfBuddyDB.lastGather.loot == "Classic data", "the report's loot source: " .. tostring(ProfBuddyDB.lastGather.loot))
    -- Herbalism is not: no loot until "Unlearned too"
    got = hover("Peacebloom", "Requires Herbalism")
    EXPECT(got:find("Requires Herbalism (1)", 1, true) and not got:find("Gathers into", 1, true), "unlearned herb: " .. got)
    ProfBuddyDB.settings.gatherLootUnlearned = true
    got = hover("Peacebloom", "Requires Herbalism")
    EXPECT(got:find("Gathers into (Classic data):", 1, true) and got:find("Peacebloom|r  x1-3 = ", 1, true), "Unlearned too: " .. got)
    -- "Gathering loot" off: none
    ProfBuddyDB.settings.gatherYieldTooltip = false
    EXPECT(not hover("Tin Vein", "Requires Mining"):find("Mines into", 1, true), "loot with Gathering loot off")
    ProfBuddyDB.settings.gatherYieldTooltip = true
    ProfBuddyDB.settings.gatherLootUnlearned = false
    -- 10 gathers, yours and a friend's: what they gave
    ProfBuddyDB.nodeLoot = { ["Tin Vein"] = { n = 7, at = 1, seenBy = {}, prof = "Mining",
        items = { [2771] = { c = 7, min = 1, max = 2, name = "Tin Ore" }, [1206] = { c = 1, min = 1, max = 1 } } } }
    ProfBuddyDB.knowledgeShared["Pal-Forever"] = { at = time(), since = 0, records = {},
        nodeLoot = { ["Tin Vein"] = { at = 1, n = 3, prof = "Mining", items = { [2771] = { c = 3, min = 1, max = 1 } } } } }
    got = hover("Tin Vein", "Requires Mining", 3)
    EXPECT(got:find("Mines into (seen 10 times):", 1, true) and got:find("x1-2 = |cffc8b088100%", 1, true)
           and got:find("10%", 1, true) and not got:find("Classic data", 1, true), "learned Tin Vein: " .. got)
    ProfBuddyDB.knowledgeShared["Pal-Forever"] = nil
    ProfBuddyDB.nodeLoot = nil

    -- a beast's loot follows the same rule: no Skinning, no loot unless
    -- "Unlearned too"
    local SRC = ProfBuddy.Source
    local realRead = SRC.ReadVisibleSkillLines
    SRC.ReadVisibleSkillLines = function() return {} end
    local char = ProfBuddy.DataStore:GetCharacter(ProfBuddy:PlayerKey())
    local skin = char.professions.Skinning
    char.professions.Skinning = nil
    local post
    for _, c in ipairs(TOOLTIP_POSTCALLS) do if c.type == Enum.TooltipDataType.Unit then post = c.fn end end
    local realU = { UnitExists = UnitExists, UnitCanAttack = UnitCanAttack, UnitIsDead = UnitIsDead,
                    UnitGUID = UnitGUID, UnitLevel = UnitLevel }
    UnitExists = function() return true end
    UnitCanAttack = function() return true end
    UnitIsDead = function() return false end
    UnitGUID = function() return "Creature-0-1-2-3-3130-0000" end
    UnitLevel = function() return 10 end
    rawset(GameTooltip, "GetUnit", function() return "Thunder Lizard", "mouseover" end)
    local function beast()
        lines = {}
        post(GameTooltip, { type = Enum.TooltipDataType.Unit, lines = { { leftText = "Thunder Lizard" } } })
        return table.concat(lines, " / ")
    end
    got = beast()
    EXPECT(got:find("Requires Skinning (1)", 1, true) and not got:find("Skins into", 1, true), "non-skinner beast: " .. got)
    ProfBuddyDB.settings.gatherLootUnlearned = true
    EXPECT(beast():find("Skins into (Classic data):", 1, true), "non-skinner beast with Unlearned too")
    ProfBuddyDB.settings.gatherLootUnlearned = false
    char.professions.Skinning = skin
    SRC.ReadVisibleSkillLines = realRead
    for k, v in pairs(realU) do _G[k] = v end
    for _, k in ipairs({ "GetUnit", "GetItem", "NumLines", "AddLine", "AddDoubleLine", "Show" }) do rawset(GameTooltip, k, nil) end
    ProfBuddyDB.lastGather = nil
end
print("  PASS F43 node loot on the tooltip: Classic list for all 51 nodes, once per tooltip, learned at 10 gathers (yours and friends'); loot only for learned professions unless Unlearned too, on beasts as well; Gathering loot off hides it")

-- F44: node loot on the wire (COMM_REV 12). KNOW_REQ asks for it (g); a
-- KNOW_DATA carries it only when asked; a known node name under its own
-- profession only; over a cap drops the message.
do
    local Comm = ProfBuddy.Comm
    local AS = LibStub("AceSerializer-3.0")
    local SENT = {}
    local realWhisper = Comm.SendWhisper
    Comm.SendWhisper = function(_, t, d, target) SENT[#SENT + 1] = { t = t, d = d, to = target } end
    local function deliver(from, msg) Comm:OnMessageReceived("PBuddy", AS:Serialize(msg), "WHISPER", from) end
    local function last(t) for i = #SENT, 1, -1 do if SENT[i].t == t then return SENT[i] end end end
    local PAL = "Pal-Forever"
    ProfBuddyDB.contacts[PAL] = { trusted = true, autoSync = false, lastSync = 0 }
    Comm._knowAsked = {}
    deliver(PAL, { _type = "SYNC_DATA", _commrev = 12, class = "MAGE", level = 20, faction = "Horde",
                   partial = true, professions = {} })
    EXPECT(last("KNOW_REQ") and last("KNOW_REQ").d.g == true, "KNOW_REQ without g")
    ProfBuddyDB.nodeLoot = { ["Copper Vein"] = { n = 4, at = 4000, seenBy = {}, prof = "Mining",
        items = { [2770] = { c = 4, min = 1, max = 1, name = "Copper Ore" } } } }
    Comm._knowServed = {}
    deliver(PAL, { _type = "KNOW_REQ", since = 0, profs = { "Mining" }, s = true })
    EXPECT(last("KNOW_DATA").d.g == nil, "node loot sent unasked")
    Comm._knowServed = {}
    deliver(PAL, { _type = "KNOW_REQ", since = 0, profs = { "Mining" }, g = true })
    local share = last("KNOW_DATA").d
    local g = share.g and share.g["Copper Vein"]
    EXPECT(g and g.n == 4 and g.p == "Mining" and g.i[1][1] == 2770 and g.i[1].name == nil, "node loot on the wire")

    local function tryNodes(gfield)
        ProfBuddyDB.knowledgeShared[PAL] = nil
        Comm._knowPending[PAL] = time()
        deliver(PAL, { _type = "KNOW_DATA", _commrev = 12, at = 4300, npcs = {}, r = {}, g = gfield })
        return ProfBuddyDB.knowledgeShared[PAL]
    end
    local got = tryNodes(share.g)
    EXPECT(got and got.nodeLoot["Copper Vein"].n == 4 and got.nodeLoot["Copper Vein"].prof == "Mining", "round trip")
    got = tryNodes({ ["Copper Vein"] = { a = 1, n = 2, p = "Herbalism", i = {} },
                     ["Mystery Vein"] = { a = 1, n = 2, p = "Mining", i = {} },
                     ["Peacebloom"] = { a = 1, n = 2, p = "Herbalism", i = { { 2447, 2, 1, 3 } } } })
    EXPECT(got and got.nodeLoot["Copper Vein"] == nil and got.nodeLoot["Mystery Vein"] == nil
           and got.nodeLoot["Peacebloom"].items[2447].max == 3, "node names and professions not checked")
    local many = {}
    for i = 1, 201 do many["Node " .. i] = { a = 1, n = 1, p = "Mining", i = {} } end
    EXPECT(tryNodes(many) == nil, "201 nodes were stored")
    EXPECT(tryNodes("junk") == nil, "a non-table g was stored")
    local items = {}
    for i = 1, 13 do items[i] = { 2770, 1, 1, 1 } end
    EXPECT(tryNodes({ ["Copper Vein"] = { a = 1, n = 20, p = "Mining", i = items } }) == nil, "13 items on one node")
    ProfBuddyDB.knowledgeShared[PAL] = nil
    ProfBuddyDB.contacts[PAL] = nil
    ProfBuddyDB.characters[PAL] = nil
    ProfBuddyDB.nodeLoot = nil
    Comm.SendWhisper = realWhisper
end
print("  PASS F44 node loot on the wire: asked with g, sent only when asked, known node names under their own profession, caps")

-- F45: Enchanting rods on WoW: Forever, as on TBC Anniversary. The bake
-- reads each recipe's required rod (SpellTotems, totem category type 3) and
-- the rods themselves (ItemSparse TotemCategoryID): Copper to Arcanite,
-- cumulative masks. The tooltip says "Tool: Runed Copper Rod", green with a
-- good enough rod in the bags or bank, red "(missing)" without.
do
    local RDB, TSF = ProfBuddy.RecipeDB, ProfBuddy.TradeSkillFrame
    local rods = ProfBuddy.EnchantingRods
    EXPECT(rods and #rods.list == 5 and rods.byName["Runed Copper Rod"].itemID == 6218
           and rods.byName["Runed Copper Rod"].mask == 1 and rods.byName["Runed Arcanite Rod"].mask == 31,
           "Forever rod list")
    local n = 0
    for _, r in pairs(RDB.data.Enchanting) do
        if r.rod then n = n + 1; EXPECT(rods.byName[r.rod], "unknown rod " .. tostring(r.rod)) end
    end
    EXPECT(n > 200, "only " .. n .. " recipes name a rod")
    EXPECT(RDB:GetRecipeBySpell(7457).rod == "Runed Copper Rod", "Minor Stamina's rod")
    local lines = {}
    local tip = { AddLine = function(_, t, r, g, b) lines[#lines + 1] = { t = t, r = r, g = g } end }
    local char = ProfBuddy.DataStore:GetCharacter(ProfBuddy:PlayerKey())
    char.inventory = char.inventory or { bags = {}, bank = {} }
    local bags = char.inventory.bags
    local keep = { bags[6218], bags[6339], bags[16207] }
    bags[6218], bags[6339], bags[16207] = nil, nil, nil
    TSF:AppendRodLine(tip, { spellID = 7457, name = "Enchant Bracer - Minor Stamina" })
    EXPECT(lines[2] and lines[2].t == "Tool: Runed Copper Rod (missing)" and lines[2].r == 1, "missing rod: " .. tostring(lines[2] and lines[2].t))
    lines = {}
    bags[16207] = 1      -- a higher rod satisfies a lower one
    TSF:AppendRodLine(tip, { spellID = 7457, name = "Enchant Bracer - Minor Stamina" })
    EXPECT(lines[2] and lines[2].t == "Tool: Runed Copper Rod" and lines[2].g == 1, "owned rod: " .. tostring(lines[2] and lines[2].t))
    lines = {}
    TSF:AppendRodLine(tip, { spellID = 2881, name = "Light Leather" })
    EXPECT(#lines == 0, "a tool line on a recipe that needs none")
    bags[6218], bags[6339], bags[16207] = keep[1], keep[2], keep[3]
end
print("  PASS F45 Enchanting rods on Forever: Copper to Arcanite with cumulative masks, the recipe's rod on its tooltip, green when owned (a higher rod counts), red (missing) without")

-- F46: the random-stats line on WoW: Forever, as on TBC Anniversary. The
-- bake lists the crafted items with an item bonus tree (17: 9 carried over
-- from Classic, 8 new Engineering belts and goggles); the line uses the
-- game's own ITEM_RANDOM_ENCHANT, "<Random additional stats>", and never
-- doubles a line the game already shows.
do
    local TSF = ProfBuddy.TradeSkillFrame
    local R = ProfBuddy.RandomEnchantItems
    local n = 0
    for _ in pairs(R or {}) do n = n + 1 end
    EXPECT(n == 17 and R[8211] and R[20039] and R[280311] and not R[2318], "random-stats list: " .. n)
    local tl = {}
    for i = 1, 5 do
        local fs = _G["PBRandTipTextLeft" .. i] or CreateFrame("Frame", "PBRandTipTextLeft" .. i)
        rawset(fs, "GetText", function() return tl[i] end)
    end
    local tip = { GetName = function() return "PBRandTip" end, NumLines = function() return #tl end,
                  AddLine = function(_, t) tl[#tl + 1] = t end }
    tl = { "Wild Leather Vest" }
    TSF:AppendRandomEnchantLine(tip, 8211)
    EXPECT(tl[2] == "<Random additional stats>", "line: " .. tostring(tl[2]))
    TSF:AppendRandomEnchantLine(tip, 8211)
    EXPECT(#tl == 2, "the line was doubled")
    tl = { "Light Leather" }
    TSF:AppendRandomEnchantLine(tip, 2318)
    EXPECT(#tl == 1, "a line on an item without random stats")
end
print("  PASS F46 random stats on Forever: 17 items from the bake, the game's own <Random additional stats> wording, never doubled")

-- F47: every other tool, on Forever as on TBC Anniversary (Data/Forever/
-- Tools.lua from SpellTotems): Blacksmith Hammer, Arclight Spanner,
-- Gyromatic Micro-Adjustor, Philosopher's Stone, and specific items (Flint
-- and Tinder for a campfire). Any item whose tool category covers the
-- required one counts (the Gnomish Army Knife is a hammer and a spanner).
do
    local TSF, RDB = ProfBuddy.TradeSkillFrame, ProfBuddy.RecipeDB
    local RT, TC = ProfBuddy.RecipeTools, ProfBuddy.ToolCategories
    local n = 0
    for _ in pairs(RT or {}) do n = n + 1 end
    EXPECT(n > 600, "only " .. n .. " recipes need a tool")
    EXPECT(TC[162] and TC[162].name == "Blacksmith Hammer" and TC[14].name == "Arclight Spanner", "tool categories")
    local function has(list, x) for _, v in ipairs(list) do if v == x then return true end end end
    EXPECT(has(TC[162].items, 5956) and has(TC[162].items, 260811) and has(TC[14].items, 260811)
           and not has(TC[15].items, 6219), "which items satisfy a tool")
    EXPECT(RT[1229737] and RT[1229737][1] == -4471 and ProfBuddy.ToolItemNames[4471] == "Flint and Tinder", "campfire tool")
    local cop = RDB.data.Blacksmithing["Copper Chain Belt"] or RDB.data.Blacksmithing["Rough Copper Vest"]
    EXPECT(cop and RT[cop.spellID] and RT[cop.spellID][1] == 162, "a Blacksmithing recipe without its hammer")
    local lines = {}
    local tip = { AddLine = function(_, t, r, g) lines[#lines + 1] = { t = t, r = r, g = g } end }
    local char = ProfBuddy.DataStore:GetCharacter(ProfBuddy:PlayerKey())
    local bags = char.inventory.bags
    local keep = { bags[5956], bags[260811], bags[4471] }
    bags[5956], bags[260811], bags[4471] = nil, nil, nil
    TSF:AppendRodLine(tip, { spellID = cop.spellID, name = "x" })
    EXPECT(lines[1].t == " " and lines[2].t == "Tool: Blacksmith Hammer (missing)" and lines[2].r == 1, "missing hammer: " .. tostring(lines[2] and lines[2].t))
    lines = {}
    char.inventory.bank = char.inventory.bank or {}
    local bankKeep = char.inventory.bank[5956]
    char.inventory.bank[5956] = 1          -- a hammer in the bank counts
    TSF:AppendRodLine(tip, { spellID = cop.spellID, name = "x" })
    EXPECT(lines[2].t == "Tool: Blacksmith Hammer" and lines[2].g == 1, "hammer in the bank")
    char.inventory.bank[5956] = bankKeep
    lines = {}
    bags[260811] = 1     -- a Gnomish Army Knife covers the hammer
    TSF:AppendRodLine(tip, { spellID = cop.spellID, name = "x" })
    EXPECT(lines[2].t == "Tool: Blacksmith Hammer" and lines[2].g == 1, "army knife as hammer")
    lines = {}
    TSF:AppendRodLine(tip, { spellID = 1229737, name = "Basic Campfire" })
    EXPECT(lines[2] and lines[2].t == "Tool: Flint and Tinder (missing)", "campfire: " .. tostring(lines[2] and lines[2].t))
    lines = {}
    bags[4471] = 1
    TSF:AppendRodLine(tip, { spellID = 1229737, name = "Basic Campfire" })
    EXPECT(lines[2].t == "Tool: Flint and Tinder", "campfire with flint")
    bags[5956], bags[260811], bags[4471] = keep[1], keep[2], keep[3]
end
print("  PASS F47 every tool on Forever: hammer, spanner, micro-adjustor, Philosopher's Stone and specific items, red (missing) or green, an item covering the category counts")

-- F48: "Hide opposite-faction trainers and vendors" (WoW: Forever's label
-- for hideOppositeFactionRecipes). The side an NPC serves comes from the
-- game data (Data/Forever/NpcFactions.lua: its VMaNGOS faction read in
-- Forever's FactionTemplate), else the faction PB saw when it was met.
do
    local KN = ProfBuddy.Knowledge
    local SIDES = ProfBuddy.NpcSides
    local n = 0
    for _ in pairs(SIDES or {}) do n = n + 1 end
    EXPECT(n > 1400 and SIDES[3008] == "H" and SIDES[3955] == "A" and SIDES[2843] == "N", "NPC side data: " .. n)
    local spell = ProfBuddy.RecipeDB.data.Leatherworking["Handstitched Leather Pants"].spellID
    local realK = ProfBuddyDB.knowledge
    ProfBuddyDB.knowledge = { [spell] = { seenBy = { ["*"] = true }, teachers = {
        [3008] = { name = "Mak", zone = "Thunder Bluff" },                       -- no recorded faction
        [3955] = { name = "Shandrina", zone = "Ashenvale", faction = "Horde" },  -- recorded wrongly
        [2843] = { name = "Jutak", zone = "Stranglethorn Vale", faction = "Horde" },
        [999901] = { name = "Newcomer", zone = "Somewhere", faction = "Horde" }, -- not in the data
    } } }
    local function shown(faction)   -- every trainer, as the Source tooltip lists them
        return table.concat(KN:TooltipLines(spell, faction) or {}, " / ")
    end
    local a, h, all = shown("Alliance"), shown("Horde"), shown(nil)
    EXPECT(not a:find("Mak", 1, true) and a:find("Shandrina", 1, true) and a:find("Jutak", 1, true)
           and not a:find("Newcomer", 1, true), "Alliance sees: " .. a)
    EXPECT(h:find("Mak", 1, true) and not h:find("Shandrina", 1, true) and h:find("Jutak", 1, true)
           and h:find("Newcomer", 1, true), "Horde sees: " .. h)
    EXPECT(all:find("Mak", 1, true) and all:find("Shandrina", 1, true), "checkbox off hides someone: " .. all)
    ProfBuddyDB.knowledge = realK
    -- the Settings label says what it does on Forever
    local label
    for _, f in ipairs(FRAMES) do
        if rawget(f, "_text") == "Hide opposite-faction trainers and vendors" then label = true end
        if rawget(f, "_text") == "Hide opposite-faction recipes" then label = "old" end
    end
    EXPECT(label == true, "Settings label: " .. tostring(label))
end
print("  PASS F48 opposite-faction trainers and vendors: the side from the game data (Mak Horde, Shandrina Alliance, Jutak both), else what PB saw; Forever's Settings label")

-- F49: the 2026-10-09 review fixes. Numbered message ids start from the
-- clock, not 1, so a /reload cannot merge with a partial a peer holds;
-- _lastHeard is swept; a shared record with nothing in it is not stored
-- (it would only mark a recipe seen); a secret sender is dropped before
-- anything parses it; while addon chat is restricted an unacked order
-- message queues quietly and goes out when the restriction lifts; the
-- recipe list waits while the profession data is changing and keeps only
-- the open profession's recipes; the client reports WOW_PROJECT_CAMELOT.
do
    local Comm, KN = ProfBuddy.Comm, ProfBuddy.Knowledge
    local AS = LibStub("AceSerializer-3.0")
    EXPECT(WOW_PROJECT_ID == 18 and WOW_PROJECT_CAMELOT == 18 and ProfBuddyDB, "Forever's project id")

    -- message ids from the clock
    local CTL = ChatThrottleLib
    local realCTL = CTL.SendAddonMessage
    local wire = {}
    CTL.SendAddonMessage = function(_, prio, prefix, text) wire[#wire + 1] = text end
    Comm._chunkSeq = nil
    local big = { names = {} }
    for i = 1, 60 do big.names[i] = "Recipe number " .. i end
    Comm:Send("SYNC_DATA", big, "WHISPER", "Pal Friend", "BULK")
    CTL.SendAddonMessage = realCTL
    local id = wire[1] and tonumber(wire[1]:match("^\005(%d+):"))
    EXPECT(id == time() % 9999 + 1 and id ~= 1, "first id after a reload: " .. tostring(id))

    -- _lastHeard swept
    Comm._lastHeard = { ["Old Friend-Forever"] = time() - 700, ["New Friend-Forever"] = time() }
    Comm:SweepSessionTables()
    EXPECT(Comm._lastHeard["Old Friend-Forever"] == nil and Comm._lastHeard["New Friend-Forever"], "_lastHeard not swept")

    -- empty shared records
    local leather = ProfBuddy.RecipeDB.data.Leatherworking["Handstitched Leather Pants"].spellID
    local boots = ProfBuddy.RecipeDB.data.Leatherworking["Handstitched Leather Boots"].spellID
    local clean = Comm:SanitizeKnowledge({ at = 10, npcs = {}, r = { [leather] = { a = 10 }, [boots] = { a = 10, l = 15 } } })
    EXPECT(clean and clean.records[leather] == nil and clean.records[boots] and clean.records[boots].learnLevel == 15,
           "empty shared record kept")

    -- a secret sender
    local SECRET = newproxy(true)
    getmetatable(SECRET).__index = function() error("secret indexed") end
    issecretvalue = function(v) return rawequal(v, SECRET) end
    local realType = type
    type = function(v) if rawequal(v, SECRET) then return "string" end return realType(v) end
    local okS, errS = pcall(Comm.OnMessageReceived, Comm, "PBuddy", AS:Serialize({ _type = "SYNC_REQ" }), "WHISPER", SECRET)
    type = realType
    issecretvalue = nil
    EXPECT(okS, "secret sender: " .. tostring(errS))

    -- addon chat restricted: no "offline", and the queue goes out when it lifts
    local realR = rawget(_G, "C_RestrictedActions")
    local restricted = true
    C_RestrictedActions = { IsAddOnRestrictionActive = function(t) return t == 5 and restricted end }
    local realWhisper = Comm.SendWhisper
    local sent = {}
    Comm.SendWhisper = function(_, t, d, target) sent[#sent + 1] = { t = t, to = target } end
    PRINTS = {}
    Comm._lastHeard = {}
    ProfBuddyDB.orderOutbox = {}
    local PAL = "Pal Friend-Forever"
    Comm:SendOrderMessage("ORDER_UPDATE", { token = "tok-1", id = "Me-Forever-1" }, PAL, "update")
    FLUSH()
    EXPECT(not PRINTED("is offline") and ProfBuddyDB.orderOutbox["tok-1"], "restricted: offline printed or nothing queued")
    restricted = false
    sent = {}
    Comm:OnRestrictionChanged(5, 0)
    local resent = false
    for _, m in ipairs(sent) do if m.t == "ORDER_UPDATE" and m.to == PAL then resent = true end end
    EXPECT(resent, "queued order message not sent when the restriction lifted")
    Comm.SendWhisper = realWhisper
    ProfBuddyDB.orderOutbox = {}
    FLUSH()
    C_RestrictedActions = realR

    -- the recipe list: waits while the data changes, keeps the open profession's recipes
    local SRC = ProfBuddy.Source
    C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH()
    TS.changing = true
    EXPECT(SRC:OpenInfo() == nil and #SRC:ReadOpenWindow(false).rows == 0, "read while the data source was changing")
    TS.changing = false
    local n = #SRC:ReadOpenWindow(false).rows
    local realIDs = C_TradeSkillUI.GetAllRecipeIDs
    C_TradeSkillUI.GetAllRecipeIDs = function()
        local ids = realIDs()
        ids[#ids + 1] = 1229737        -- Cooking's Basic Campfire, mixed in
        return ids
    end
    local rows = SRC:ReadOpenWindow(false).rows
    local foreign = false
    for _, r in ipairs(rows) do if r.recipeID == 1229737 then foreign = true end end
    EXPECT(#rows == n and not foreign, "a Cooking recipe in the Leatherworking list")
    -- an API that answers no for everything: no filtering at all
    local realIn = C_TradeSkillUI.IsRecipeInSkillLine
    C_TradeSkillUI.IsRecipeInSkillLine = function() return false end
    EXPECT(#SRC:ReadOpenWindow(false).rows == n + 1, "a no-for-everything API emptied the list")
    C_TradeSkillUI.IsRecipeInSkillLine = realIn
    C_TradeSkillUI.GetAllRecipeIDs = realIDs
end
print("  PASS F49 review fixes: numbered ids from the clock, _lastHeard swept, empty shared records dropped, secret senders dropped, restricted chat queues quietly and resends, list read waits for the data and keeps its own profession's recipes, project id 18")

-- F50: on WoW: Forever a long whisper goes out as numbered chunks through
-- ChatThrottleLib. Each chunk carries the whisper's callback, so a chunk that
-- leaves late re-stamps it and the "no player named" line it draws is hidden.
do
    local Comm = ProfBuddy.Comm
    local CTL = ChatThrottleLib
    local wire = {}
    local realCTL = CTL.SendAddonMessage
    CTL.SendAddonMessage = function(_, prio, prefix, text, chattype, target, queue, callbackFn, callbackArg)
        wire[#wire + 1] = { target = target, cb = callbackFn, arg = callbackArg }
    end
    -- the test client stubs unknown globals with a table; the game has the string
    ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%s' is currently playing."
    Comm._recentWhispers = nil
    local big = { names = {} }
    for i = 1, 200 do big.names[i] = "Recipe number " .. i end
    local t0 = os.time()
    local realTime = time
    time = function() return t0 end
    Comm:SendWhisper("SYNC_DATA", big, "Owl Milk-Forever", "BULK")
    EXPECT(#wire > 10, "long whisper: " .. #wire .. " chunks")
    for i, w in ipairs(wire) do
        EXPECT(w.target == "Owl Milk" and type(w.cb) == "function", "chunk " .. i .. " has no callback")
    end
    local line = "No player named 'Owl Milk' is currently playing."
    time = function() return t0 + 310 end
    EXPECT(Comm:OnSystemMessage(line) == false, "a line 310 s after queueing was hidden with no chunk sent")
    wire[#wire].cb(wire[#wire].arg, true, 0)          -- the last chunk leaves now
    EXPECT(Comm:OnSystemMessage(line) == true, "the line for the last chunk was shown")
    time = realTime
    Comm._recentWhispers = nil
    CTL.SendAddonMessage = realCTL
end
print("  PASS F50 a long whisper's numbered chunks each re-stamp it as they leave, so a late chunk's offline line is hidden")

-- F51: launchers. A LibDataBroker launcher and a LibDBIcon minimap button,
-- shown by default; left click runs /pb, right click /pb config; the
-- Settings box hides and shows the button and saves it; WoW: Forever's addon
-- compartment lists PB and its click does the same.
do
    local S = ProfBuddy.db.settings
    local LDB = LibStub("LibDataBroker-1.1")
    local icon = LibStub("LibDBIcon-1.0")
    local obj = LDB:GetDataObjectByName("ProfessionBuddy")
    EXPECT(obj and obj.type == "launcher" and obj.icon == "Interface\\Icons\\INV_Camelot_Camping_WelcomingCampfire", "no launcher object")
    EXPECT(icon:IsRegistered("ProfessionBuddy"), "no minimap button")
    local btn = icon:GetMinimapButton("ProfessionBuddy")
    EXPECT(type(S.minimapIcon) == "table" and not S.minimapIcon.hide, "minimap button not on by default")
    EXPECT(btn and btn:IsShown(), "minimap button hidden by default")
    local ran = {}
    local realSlash = SlashCmdList.PROFBUDDY
    SlashCmdList.PROFBUDDY = function(msg) ran[#ran + 1] = msg end
    obj.OnClick(btn, "LeftButton")
    obj.OnClick(btn, "RightButton")
    EXPECT(ran[1] == "" and ran[2] == "config", "clicks ran: " .. table.concat(ran, ","))
    local lines = {}
    obj.OnTooltipShow({ AddLine = function(_, t) lines[#lines + 1] = t end })
    EXPECT(lines[1] == "ProfessionBuddy" and lines[2]:find("Left-click", 1, true)
           and lines[3]:find("Right-click: open Settings", 1, true), "tooltip lines")
    -- compartment: one entry, its click does what the button does
    local entry
    for _, d in ipairs(AddonCompartmentFrame.registeredAddons) do
        if d.text == "ProfessionBuddy" then entry = d end
    end
    EXPECT(entry and entry.icon == obj.icon, "no addon compartment entry")
    ran = {}
    entry.func(nil, { buttonName = "RightButton" }, nil)
    EXPECT(ran[1] == "config", "compartment right click ran: " .. tostring(ran[1]))
    SlashCmdList.PROFBUDDY = realSlash
    -- the Settings box
    local TSF = ProfBuddy.TradeSkillFrame
    TSF:OpenSettings("main")
    local cb = TSF.minimapCB
    EXPECT(cb, "no Show minimap button box")
    rawset(cb, "GetChecked", function() return false end)
    cb:GetScript("OnClick")(cb)
    EXPECT(S.minimapIcon.hide == true and not btn:IsShown(), "unticking did not hide the button")
    rawset(cb, "GetChecked", function() return true end)
    cb:GetScript("OnClick")(cb)
    EXPECT(S.minimapIcon.hide == false and btn:IsShown(), "ticking did not show the button")
    TSF:CloseSettings()
    -- saved settings from before this build: no table, button shown
    S.minimapIcon = nil
    EXPECT(ProfBuddy.Launcher:IsMinimapShown(), "an upgraded install reads as hidden")
    ProfBuddy.Launcher:SetMinimapShown(true)
    EXPECT(type(S.minimapIcon) == "table" and S.minimapIcon.hide == false, "an upgraded install did not save shown")
end
print("  PASS F51 launchers: data broker launcher, minimap button shown by default, left /pb, right Settings, Settings box hides and shows it, addon compartment entry")

-- F52: the chat box's whispers (C_ChatInfo.SendChatMessage, post-hooked
-- at load) are the player's own, so the offline line for that name shows
-- even while PB whispered it too; PB's own still hides for five minutes.
do
    local Comm = ProfBuddy.Comm
    ERR_CHAT_PLAYER_NOT_FOUND_S = "No player named '%s' is currently playing."
    Comm._recentWhispers, Comm._playerWhispers = nil, nil
    local realCTL = ChatThrottleLib.SendAddonMessage
    ChatThrottleLib.SendAddonMessage = function() end
    Comm:SendWhisper("SYNC_REQ", {}, "Owl Milk-Forever")
    local line = "No player named 'Owl Milk' is currently playing."
    EXPECT(Comm:OnSystemMessage(line) == true, "PB's own whisper: the line was shown")
    C_ChatInfo.SendChatMessage("test", "WHISPER", nil, "Owl Milk")
    EXPECT(Comm._playerWhispers and Comm._playerWhispers["Owl Milk"], "the chat box whisper was not noted")
    EXPECT(Comm:OnSystemMessage(line) == false, "the line answering the player's own whisper was hidden")
    C_ChatInfo.SendChatMessage("hello", "SAY")
    EXPECT(not Comm._playerWhispers["Hello"], "a /say was noted as a whisper")
    Comm._recentWhispers, Comm._playerWhispers = nil, nil
    ChatThrottleLib.SendAddonMessage = realCTL
end
print("  PASS F52 the player's own whispers keep their offline line, PB's hide for five minutes")

-- F53: Battle.net auto-add on WoW: Forever (2.0.2): the Friends tab button
-- works and its tooltip explains it; a picked friend on a Forever character
-- becomes a contact under the Forever key, whatever internal realm the game
-- reports, surname whole; a friend in another game is not added. Then the
-- picker window's own logic.
do
    local BN, S = ProfBuddy.BattleNet, ProfBuddy.db.settings
    local FP = ProfBuddy.FriendsPanel
    EXPECT(BN:Available(), "Battle.net auto-add is off on Forever")
    if not FP.bnetBtn then FP:Toggle() end           -- the tab builds on first show
    local btn = FP.bnetBtn
    EXPECT(btn and btn:IsEnabled(), "the Battle.net button is greyed out on Forever")
    local tipLines = {}
    local realAdd, realSet = GameTooltip.AddLine, GameTooltip.SetText
    rawset(GameTooltip, "SetText", function(_, t) tipLines[#tipLines + 1] = t end)
    rawset(GameTooltip, "AddLine", function(_, t) tipLines[#tipLines + 1] = t end)
    btn:GetScript("OnEnter")(btn)
    rawset(GameTooltip, "SetText", realSet); rawset(GameTooltip, "AddLine", realAdd)
    EXPECT(tipLines[1] == "Battle.net friends" and tipLines[2] and tipLines[2]:find("ProfessionBuddy", 1, true),
           "tooltip: " .. tostring(tipLines[1]) .. " / " .. tostring(tipLines[2]))
    local src = assert(io.open(PB_BASE .. "/UI/FriendsPanel.lua")):read("*a"):gsub("\r\n", "\n")
    EXPECT(not src:find("Coming soon", 1, true), "the coming-soon text is still there")
    BNConnected = function() return true end
    local list = {
        { tag = "Zed#1", games = {} },
        -- as m4ru's live read: realmName is an internal per-character name
        { tag = "Ann#2", games = { { clientProgram = "WoW", isOnline = true, wowProjectID = WOW_PROJECT_ID,
            isInCurrentRegion = true, characterName = "Ann Wren", realmName = "CAMWOWUS1Realm4PvP", factionName = "Horde" } } },
        -- since December 2026 (m4ru's /pbt bnet, 7 of 7): no realm at all
        { tag = "Nor#4", games = { { clientProgram = "WoW", isOnline = true, wowProjectID = WOW_PROJECT_ID,
            isInCurrentRegion = true, characterName = "Nora Vale", factionName = "Horde" } } },
        { tag = "Far#5", games = { { clientProgram = "WoW", isOnline = true, wowProjectID = WOW_PROJECT_ID,
            isInCurrentRegion = false, characterName = "Farley Moss", factionName = "Horde" } } },
        { tag = "Tbc#3", games = { { clientProgram = "WoW", isOnline = true, wowProjectID = 5,
            isInCurrentRegion = true, characterName = "Oldie", realmName = "Dreamscythe", factionName = "Horde" } } },
    }
    BNGetNumFriends = function() return #list end
    C_BattleNet = {
        GetFriendAccountInfo = function(i) return { battleTag = list[i].tag } end,
        GetFriendNumGameAccounts = function(i) return #list[i].games end,
        GetFriendGameAccountInfo = function(i, j) return list[i].games[j] end,
    }
    S.bnetAutoAdd, S.bnetPicks = true, { ["Ann#2"] = true, ["Tbc#3"] = true, ["Nor#4"] = true, ["Far#5"] = true }
    BN:Scan()
    local ct = ProfBuddy.db.contacts
    EXPECT(ct["Ann Wren-Forever"] and ct["Ann Wren-Forever"].bnet == "Ann#2", "a picked Forever friend was not added")
    EXPECT(ct["Nora Vale-Forever"] and ct["Nora Vale-Forever"].bnet == "Nor#4", "a friend without a realm was not added on Forever")
    EXPECT(not ct["Farley Moss-Forever"], "a friend in another region was added")
    ct["Nora Vale-Forever"] = nil
    BN.window = nil
    BN:ToggleWindow()
    EXPECT(BN.window:IsShown(), "the first click did not open the picker")
    local why = {}
    for _, r in ipairs(BN.window.rows) do why[r.tag] = r.status:GetText() end
    EXPECT(why["Far#5"]:find("not added: in another region", 1, true), "region: " .. why["Far#5"])
    EXPECT(why["Tbc#3"]:find("not added: in another version of WoW", 1, true), "version: " .. why["Tbc#3"])
    EXPECT(why["Zed#1"] == "", "an offline friend got a reason: " .. why["Zed#1"])
    BN.window:Hide()
    table.remove(list, 4); table.remove(list, 3)
    EXPECT(not ct["Ann Wren-CAMWOWUS1Realm4PvP"], "the internal realm went into the key")
    EXPECT(not ct["Oldie-Forever"] and not ct["Oldie-Dreamscythe"], "a friend in TBC Anniversary was added on Forever")
    ct["Ann Wren-Forever"] = nil
    -- the window
    S.bnetAutoAdd, S.bnetPicks = false, {}
    BN:ToggleWindow()
    local w = BN.window
    EXPECT(w and w:IsShown(), "the picker did not open")
    local note = rawget(w, "waitNote")       -- an unset frame field reads as a stub
    EXPECT(note and tostring(note:GetText()):find("minute or two", 1, true),
           "no note that a new contact's data takes a while")
    EXPECT(w.rows[1].label:GetText() == "Ann" and w.rows[2].label:GetText() == "Tbc"
           and w.rows[3].label:GetText() == "Zed",
           "friends in this game first, then by name; BattleTag cut at #")
    EXPECT(w.rows[1].status:GetText():find("Ann Wren", 1, true), "no 'playing' line for a friend in game")
    EXPECT(w.trust:IsEnabled(), "Also trust them greyed out with auto-add off, though a tick adds")
    rawset(w.auto, "GetChecked", function() return true end)
    w.auto:GetScript("OnClick")(w.auto)
    EXPECT(S.bnetAutoAdd == true and w.trust:IsEnabled(), "auto-add box did not save")
    rawset(w.rows[3], "GetChecked", function() return true end)
    w.rows[3]:GetScript("OnClick")(w.rows[3])
    EXPECT(S.bnetPicks["Zed#1"] == true, "ticking a friend did not save the pick")
    rawset(w.rows[1], "GetChecked", function() return true end)
    w.rows[1]:GetScript("OnClick")(w.rows[1])
    EXPECT(ProfBuddy.db.contacts["Ann Wren-Forever"], "ticking a friend in game did not add them")
    ProfBuddy.db.contacts["Ann Wren-Forever"] = nil
    w:Hide()
    S.bnetAutoAdd, S.bnetTrust, S.bnetPicks = false, false, {}
    BNConnected, BNGetNumFriends, C_BattleNet = nil, nil, nil
end
print("  PASS F53 Battle.net on Forever: button works, picked friend added under the Forever key (internal realm ignored), other games skipped; picker lists, ticks and adds")

-- F54: Settings scroll. Both columns sit in one scroll frame (bar hidden
-- when nothing to scroll), Settings opens at the top, nothing runs past the
-- scroll area's right edge, and "Show minimap button" sits in the top
-- section, right under the faction box.
do
    local TSF = ProfBuddy.TradeSkillFrame
    TSF:OpenSettings("main")
    local sf = TSF.settingsScroll
    EXPECT(sf and rawget(sf, "scrollBarHideable") == true, "no hideable settings scroll frame")
    local content = rawget(sf, "_child")
    EXPECT(content and content:GetParent() == sf, "no scroll child")
    local byKey = {}
    for _, cb in ipairs(TSF.settingsCheckboxes) do
        EXPECT(cb:GetParent() == content, "a setting box is outside the scroll area: " .. tostring(cb.settingKey))
        byKey[cb.settingKey] = cb
    end
    local function y(f) local p = rawget(f, "_lastPoint"); return p and p[3] end
    local fy, my, ay = y(byKey.hideOppositeFactionRecipes), y(byKey.minimapShownBox), y(byKey.showAltInDetail)
    EXPECT(my == fy - 30 and my > ay, "minimap box not right under the faction box: " .. tostring(fy) .. " " .. tostring(my) .. " " .. tostring(ay))
    -- right edge and bottom
    local cw, ch = rawget(content, "_size")[1], rawget(content, "_size")[2]
    for _, f in ipairs(FRAMES) do
        if f:GetParent() == content then
            local p, sz = rawget(f, "_lastPoint"), rawget(f, "_size")
            if p and sz and sz[1] then
                local x = (type(p[2]) == "table") and p[4] or p[2]
                local py = (type(p[2]) == "table") and p[5] or p[3]
                EXPECT(x + sz[1] <= cw, "a frame runs past the right edge: x " .. x .. " + " .. sz[1] .. " > " .. cw)
                EXPECT(-py <= ch, "a frame starts below the content height")
            end
        end
    end
    -- opens at the top
    sf:SetVerticalScroll(120)
    TSF.settingsPanel:Hide()
    TSF.settingsPanel:Show()
    EXPECT(rawget(sf, "_scroll") == 0, "Settings did not reopen at the top")
    TSF:CloseSettings()
end
print("  PASS F54 Settings scroll: columns in one scroll frame, opens at the top, fits the width; minimap box in the top section")

-- F55: the 2026-10-13 fix wave, Forever side. A crafted item seen without
-- an item link (a friend's recipe, the Missing list) shows its tool line;
-- the Guild Board list fits the window (7 rows at 450 px, 8 drew one
-- below it; 9 at 540 px since TEST-c6); a friend
-- asked for sightings is asked again once 15 minutes have passed.
do
    local TSF = ProfBuddy.TradeSkillFrame
    TSF:EnsureFrame()
    local tip = TSF.embeddedTip
    rawset(tip, "_lines", {})
    TSF:ShowEmbeddedTooltip({ name = "Greater Magic Wand", itemID = 11288, spellID = 14807 })
    local rod = false
    for _, l in ipairs(rawget(tip, "_lines")) do
        if tostring(l):find("Tool: Runed Copper Rod", 1, true) then rod = true end
    end
    EXPECT(rod, "no rod line on a wand with no item link")

    local OP = ProfBuddy.OrdersPanel
    if not OP.boardCtx then OP:Toggle() end
    -- 9 since TEST-c6 (the 540-tall window): as many 36 px rows as fit in
    -- 540 - 52 - 10 - 26 - 104 = 348 px, none drawn below the window
    EXPECT(OP.boardCtx and #OP.boardCtx.rows == 9 and 9 * 36 <= 540 - 52 - 10 - 26 - 104,
           "board rows: " .. tostring(OP.boardCtx and #OP.boardCtx.rows))

    local Comm = ProfBuddy.Comm
    local AS = LibStub("AceSerializer-3.0")
    local peer = "Reask Pal-Forever"
    ProfBuddy.db.contacts[peer] = { trusted = true, autoSync = false, lastSync = 0, lastCommRev = 12 }
    local kinds = {}
    local realW = Comm.SendWhisper
    Comm.SendWhisper = function(_, t) kinds[#kinds + 1] = t end
    local function knowReqs() local n = 0; for _, t in ipairs(kinds) do if t == "KNOW_REQ" then n = n + 1 end end; return n end
    local function hear() Comm:OnMessageReceived("PBuddy", AS:Serialize({ _type = "ORDER_ACK", _commrev = 12 }), "WHISPER", "Reask Pal") end
    Comm._knowAsked = Comm._knowAsked or {}
    Comm._knowAsked[peer] = time() - 100
    hear()
    EXPECT(knowReqs() == 0, "asked again after 100 s")
    Comm._knowAsked[peer] = time() - 901
    hear()
    EXPECT(knowReqs() == 1, "not asked again after 15 minutes")
    hear()
    EXPECT(knowReqs() == 1, "asked twice in a row")
    Comm.SendWhisper = realW
    Comm._knowAsked[peer], Comm._knowPending[peer] = nil, nil
    ProfBuddy.db.contacts[peer] = nil
end
print("  PASS F55 fix wave: tool line without an item link, 7 board rows, sightings asked again after 15 minutes")

-- F56: no Comprehension (the WoW: Forever mage's spellbook skill, which
-- has no profession window), the seventh profession slot, and the Guild
-- Board's right-hand controls.
do
    local RDB, SC = ProfBuddy.RecipeDB, ProfBuddy.Scanner
    EXPECT(RDB.data.Comprehension == nil, "Comprehension data loaded")
    for prof, recipes in pairs(RDB.data) do
        for name, e in pairs(recipes) do EXPECT(e.ability == nil, prof .. "/" .. name .. " is an ability") end
    end
    EXPECT(ProfBuddy.CLASS_PROFS.Comprehension == nil and not ProfBuddy.CRAFTABLE_PROFS.Comprehension,
           "Comprehension is still a profession")
    EXPECT(RDB.KnownAbilities == nil and RDB.AddKnownAbilities == nil, "the abilities path is still there")

    -- the seventh slot (Forever: two primaries and up to five secondaries)
    -- is read; Comprehension's skill line (3012) is skipped in any language
    local realGP, realGPI, realSI = GetProfessions, GetProfessionInfo, C_Spell.GetSpellInfo
    local slots = {}
    GetProfessions = function() return 1, 2, 3, 4, 5, nil, 7 end
    GetProfessionInfo = function(i)
        local n = slots[i]
        if not n then return nil end
        return n[1], 0, 10, 300, 1, 0, n[2]
    end
    local base = { { "Leatherworking", 165 }, { "Skinning", 393 }, { "Cooking", 185 }, { "First Aid", 129 },
                   { "Fishing", 356 }, false }
    for i = 1, 6 do slots[i] = base[i] end
    slots[7] = { "Herbalism", 182 }
    local lines = ProfBuddy.Source:ReadProfessionSkills()
    EXPECT(#lines == 6 and lines[6].name == "Herbalism", "the seventh profession slot was not read")
    slots[7] = { "Verständnis", 3012 }
    lines = ProfBuddy.Source:ReadProfessionSkills()
    EXPECT(#lines == 5, "Comprehension's slot was read: " .. #lines)

    -- with it in a slot, an unlearned profession still leaves the record,
    -- and Comprehension is not stored
    local names = { [2108] = "Leatherworking", [8613] = "Skinning", [2550] = "Cooking", [3273] = "First Aid",
                    [7620] = "Fishing", [3908] = "Tailoring" }
    C_Spell.GetSpellInfo = function(id) return names[id] and { name = names[id] } or nil end
    local char = ProfBuddy.DataStore:GetCharacter()
    local saved = char.professions
    char.professions = { Leatherworking = { skillLevel = 10, maxSkill = 300, recipes = {} },
                         Tailoring = { skillLevel = 10, maxSkill = 300, recipes = {} } }
    SC:ScanProfessions()
    EXPECT(char.professions.Tailoring == nil, "a mage's unlearned profession was kept")
    EXPECT(char.professions.Comprehension == nil and char.professions["Verständnis"] == nil, "Comprehension stored")
    char.professions = saved
    GetProfessions, GetProfessionInfo, C_Spell.GetSpellInfo = realGP, realGPI, realSI

    -- 2.0.0 saved it for mages: loading drops it from every character
    local db = { characters = { A = { professions = { Comprehension = { skillLevel = 5 }, Tailoring = {} } },
                                B = { professions = { Comprehension = {} } }, C = {}, D = "x" } }
    ProfBuddy:DropComprehension(db)
    EXPECT(db.characters.A.professions.Comprehension == nil and db.characters.A.professions.Tailoring
           and db.characters.B.professions.Comprehension == nil, "saved Comprehension not dropped")
    local core = assert(io.open(PB_BASE .. "/Core.lua")):read("*a"):gsub("\r\n", "\n")
    EXPECT(core:find("addon:MigrateToFullName%(%)%s+addon:DropComprehension%(ProfBuddyDB%)"),
           "loading does not drop saved Comprehension")
    SC:ScanProfessions()

    -- the Guild Board's right-hand controls sit flush with the list's scroll bar
    local OP = ProfBuddy.OrdersPanel
    if not OP.postComposer then OP:Toggle() end
    local comp = OP.postComposer
    local function x(f) local p = rawget(f, "_lastPoint"); return p and ((type(p[2]) == "table") and p[4] or p[2]) end
    EXPECT(x(OP.findBtn) == 0 and x(comp.postBtn) == 0, "Find a crafter / Post not flush right")
    EXPECT(x(comp.qty) == -2 and x(comp.note) == -2 and x(OP.boardFilterBox) == -2, "count, note or filter not flush right")

    -- the Friends tab draws up to 7 profession icons a row (it drew 4)
    local FP = ProfBuddy.FriendsPanel
    if not FP.rows then FP:Toggle() end
    EXPECT(FP.rows and FP.rows[1] and #FP.rows[1].profIcons == 7, "Friends rows do not hold 7 profession icons")
end
print("  PASS F56 no Comprehension (no data, slot skipped by skill line, saved copies dropped), seventh profession slot, board controls flush right, 7 Friends icons")

-- F57: an unlearned profession leaves the player's record on Forever too.
-- GetProfessions lists professions only, so an unnamed slot stops the
-- removal (the name map failed), and an empty read removes nothing.
do
    local SC = ProfBuddy.Scanner
    local char = ProfBuddy.DataStore:GetCharacter()
    local saved = char.professions
    local function prof(n) return { skillLevel = n, maxSkill = 300, recipes = { ["R" .. n] = { spellID = n } } } end
    char.professions = { Leatherworking = prof(100), Skinning = prof(90), Tailoring = prof(80),
        Poisons = prof(10) }
    local realGP, realGPI, realSI = GetProfessions, GetProfessionInfo, C_Spell.GetSpellInfo
    local names = { [2108] = "Leatherworking", [8613] = "Skinning", [3908] = "Tailoring", [2550] = "Cooking",
                    [2842] = "Poisons" }
    C_Spell.GetSpellInfo = function(id) return names[id] and { name = names[id] } or nil end
    local slots = {}
    GetProfessions = function() local r = {} for i = 1, #slots do r[i] = i end return unpack(r) end
    GetProfessionInfo = function(i) return slots[i], 0, 100, 300, 1, 0, 0 end

    slots = { "Leatherworking", "Skinning" }
    SC:ScanProfessions()
    local p = char.professions
    EXPECT(p.Tailoring == nil, "an unlearned profession is still stored on Forever")
    EXPECT(p.Leatherworking and p.Leatherworking.recipes.R100 and p.Skinning, "a learned profession was touched")
    EXPECT(p.Poisons, "Poisons (a class skill) was removed")

    p.Cooking = prof(50)
    slots = { "Leatherworking", "Kochkunst" }
    SC:ScanProfessions()
    EXPECT(p.Cooking and p.Skinning, "a slot PB could not name still removed professions")

    slots = {}
    SC:ScanProfessions()
    EXPECT(p.Leatherworking and p.Cooking, "an empty profession read removed professions")

    GetProfessions, GetProfessionInfo, C_Spell.GetSpellInfo = realGP, realGPI, realSI
    char.professions = saved
end
print("  PASS F57 unlearned professions removed on Forever; class skills, unnamed slots and empty reads keep them")

-- F58: the Friends tab lists an opposite-faction contact only with
-- "Show opposite faction friends" on (Settings, Friend Data); off by default.
do
    local S = ProfBuddy.db.settings
    local FP = ProfBuddy.FriendsPanel
    local chars, contacts = ProfBuddy.db.characters, ProfBuddy.db.contacts
    local savedContacts = {}
    for k, v in pairs(contacts) do savedContacts[k] = v end
    for k in pairs(contacts) do contacts[k] = nil end
    chars["Ally Pal-Forever"] = { faction = "Alliance", isRemote = true, professions = {} }
    chars["Horde Pal-Forever"] = { faction = "Horde", isRemote = true, professions = {} }
    contacts["Ally Pal-Forever"] = { trusted = true, autoSync = false, lastSync = 0 }
    contacts["Horde Pal-Forever"] = { trusted = true, autoSync = false, lastSync = 0 }
    contacts["Never Synced-Forever"] = { trusted = true, autoSync = false, lastSync = 0 }
    EXPECT(S.showCrossFactionFriends == false, "the friends setting is not off by default")
    if not FP.rows then FP:Toggle() end
    -- a hidden tab defers its rebuild to OnShow, so show it for the test
    local realVis = rawget(FP.parent, "IsVisible")
    rawset(FP.parent, "IsVisible", function() return true end)
    FP:Refresh()
    local function listed(k) for _, key in ipairs(FP.contactKeys) do if key == k then return true end end return false end
    EXPECT(not listed("Ally Pal-Forever") and listed("Horde Pal-Forever") and listed("Never Synced-Forever"),
           "the Friends tab lists an opposite-faction contact with the setting off")

    TSF:OpenSettings("main")
    local cb = TSF.crossFriendsCB
    EXPECT(cb, "no Show opposite faction friends box in Settings")
    rawset(cb, "GetChecked", function() return true end)
    cb:GetScript("OnClick")(cb)
    EXPECT(S.showCrossFactionFriends == true, "the box did not save the setting")
    FP:Refresh()
    EXPECT(listed("Ally Pal-Forever"), "the Friends tab still hides the contact with the setting on")

    -- every contact hidden: the empty line says why, not "No contacts yet"
    S.showCrossFactionFriends = false
    contacts["Horde Pal-Forever"], contacts["Never Synced-Forever"] = nil, nil
    FP:Refresh()
    EXPECT(#FP.contactKeys == 0 and tostring(FP.empty:GetText()):find("other faction", 1, true),
           "the empty line does not say the contacts are hidden")

    for k in pairs(contacts) do contacts[k] = nil end
    for k, v in pairs(savedContacts) do contacts[k] = v end
    chars["Ally Pal-Forever"], chars["Horde Pal-Forever"] = nil, nil
    FP:Refresh()
    rawset(FP.parent, "IsVisible", realVis)
end
print("  PASS F58 opposite-faction friends: hidden from the Friends tab by default, shown with the Settings box, empty line explains")

-- F59: search by material, the Learnable now view, and Share.
do
    local st = TSF.state
    TSF:CloseSettings()                    -- F58 left Settings open over the list
    C_TradeSkillUI.OpenTradeSkill(165)
    TS_LIST_READY()
    FLUSH()
    EXPECT(st.profName == "Leatherworking", "setup: Leatherworking did not open")
    local function rows()
        local out = {}
        for _, r in ipairs(st.recipes) do if not r.isHeader then out[r.name] = r end end
        return out
    end
    local function pickView(prefix)
        for _, b in ipairs(TSF.viewDropdown.optionBtns) do
            if b:IsShown() ~= false and type(b.value) == "string" and b.value:find("^" .. prefix) then
                b:GetScript("OnClick")(b)
                return b.value
            end
        end
    end

    -- b: the Search box matches a material's name. Light Leather is made
    -- from Ruined Leather Scraps; its own name does not hold that text.
    pickView("Known")
    TSF.searchBox:SetText("ruined leather")
    st.searchText = "ruined leather"
    TSF:RefreshRecipeList()
    local found = rows()
    EXPECT(found["Light Leather"], "a recipe was not found by its material's name")
    for name in pairs(found) do
        local r = found[name]
        local hit = name:lower():find("ruined leather", 1, true)
        for _, rg in ipairs(r.reagents or {}) do
            if (rg.name or ""):lower():find("ruined leather", 1, true) then hit = true end
        end
        EXPECT(hit, name .. " matched neither by name nor by material")
    end
    st.searchText = ""
    TSF.searchBox:SetText("")

    -- c: Learnable now is the Missing list cut to what the skill allows.
    local realSkill = st.skillLevel
    st.skillLevel = 75
    pickView("Missing")
    local want, n = {}, 0
    for name, r in pairs(rows()) do
        if r.skillReq and r.skillReq <= 75 and (not r.reqLevel or r.reqLevel <= UnitLevel("player")) then
            want[name] = true
            n = n + 1
        end
    end
    EXPECT(n > 0, "setup: nothing in Missing is learnable at 75")
    local label = pickView("Learnable now")
    EXPECT(st.showTab == "learnable", "the Learnable now view did not select")
    EXPECT(label == "Learnable now (" .. n .. ")", "label " .. tostring(label) .. ", want " .. n)
    local got, m = rows(), 0
    for name, r in pairs(got) do
        m = m + 1
        EXPECT(want[name] and not r.isKnown, name .. " is not a learnable missing recipe")
    end
    EXPECT(m == n, "Learnable now lists " .. m .. ", want " .. n)
    EXPECT(not TSF.diffDropdown:IsShown() and TSF.sourceDropdown:IsShown(),
           "Learnable now shows Skill Up or hides Source")
    st.skillLevel = realSkill
    pickView("Known")

    -- f: Share opens the chat box on the channel with the recipe's link.
    local opened = {}
    local realOpen = ChatFrameUtil.OpenChat
    ChatFrameUtil.OpenChat = function(text) opened[#opened + 1] = text end
    local realLink = C_Spell.GetSpellLink
    C_Spell.GetSpellLink = function(id) return "|cff71d5ff|Hspell:" .. id .. "|h[Spell " .. id .. "]|h|r" end
    st.selected = "Light Leather"
    TSF:RefreshDetailPanel()
    EXPECT(TSF.shareBtn, "no Share button in the detail panel")
    TSF:ShowShareMenu(TSF.shareBtn)
    local menu = TSF._shareMenu
    EXPECT(menu and menu:IsShown(), "the Share menu did not open")
    local byLabel = {}
    for _, b in ipairs(menu.buttons) do byLabel[b.text:GetText()] = b end
    EXPECT(byLabel.Guild and not byLabel.Guild:IsEnabled(), "Guild is usable outside a guild")
    EXPECT(byLabel.Say and byLabel.Say:IsEnabled(), "Say is not usable")
    byLabel.Say:GetScript("OnClick")(byLabel.Say)
    EXPECT(#opened == 1 and opened[1]:find("^/s |c") and opened[1]:find("|H", 1, true),
           "Share did not open the chat box with /s and a link: " .. tostring(opened[1]))
    -- a bare "item:123" is not a link: nothing opens until a real one exists
    opened = {}
    C_Spell.GetSpellLink = function() return nil end
    local ok = TSF:RecipeChatLink({ itemLink = "item:2318", spellID = 1 })
    EXPECT(ok == nil, "a bare item string counted as a link")
    ChatFrameUtil.OpenChat, C_Spell.GetSpellLink = realOpen, realLink
    menu:Hide()
    -- 2.3.1 (Hircus): the recipe's link, and the item's as a choice
    -- (TradeSkillFrame.lua keeps the function it found at load)
    local function setLink(fn)
        for n = 1, 20 do
            local name, v = debug.getupvalue(TSF.RecipeChatLink, n)
            if name == "GetSpellLink" then debug.setupvalue(TSF.RecipeChatLink, n, fn); return v end
        end
        error("RecipeChatLink has no GetSpellLink")
    end
    local GL = setLink(function(id) return "|cff71d5ff|Hspell:" .. id .. "|h[Spell " .. id .. "]|h|r" end)
    local e = TSF.state.entries["Light Leather"]
    EXPECT(TSF:RecipeChatLink(e):find("|Henchant:2881|h[Leatherworking: Light Leather]", 1, true), "an open book's recipe does not use the game's link: " .. tostring(TSF:RecipeChatLink(e)))
    EXPECT(TSF:ItemChatLink(e):find("|Hitem:2318:", 1, true), "no item link")
    EXPECT(TSF:RecipeChatLink({ spellID = 17187, itemID = 12360 }):find("|Hspell:17187|h", 1, true), "a recipe you lack does not use its spell link")
    EXPECT(TSF:RecipeChatLink({ recipeLink = "enchant:5", spellID = 5 }):find("|Hspell:5|h", 1, true), "a bare enchant string counted as a link")
    EXPECT(TSF:ItemChatLink({ spellID = 5, itemID = 0 }) == nil, "an enchant has an item link")
    opened = {}
    ChatFrameUtil.OpenChat = function(text) opened[#opened + 1] = text end
    TSF:ShowShareMenu(TSF.shareBtn)
    local tall = rawget(menu, "_size")[2]
    local nCh = #TSF.SHARE_CHANNELS
    EXPECT(menu.itemTitle:IsShown() and #menu.buttons == 2 * nCh and menu.buttons[2 * nCh]:IsShown(), "no item group in the Share menu")
    menu.buttons[nCh]:GetScript("OnClick")(menu.buttons[nCh])
    menu.buttons[2 * nCh]:GetScript("OnClick")(menu.buttons[2 * nCh])
    EXPECT(#opened == 2 and opened[1]:find("^/s .*|Henchant:2881|h") and opened[2]:find("^/s .*|Hitem:2318:"),
           "Share sent " .. tostring(opened[1]) .. " and " .. tostring(opened[2]))
    -- a recipe with no item: one group, a shorter menu
    local keepSel = TSF.GetSelectedRecipe
    TSF.GetSelectedRecipe = function() return { name = "x", spellID = 5, itemID = 0 } end
    TSF:ShowShareMenu(TSF.shareBtn)
    EXPECT(not menu.itemTitle:IsShown() and not menu.buttons[nCh + 1]:IsShown() and menu.buttons[nCh]:IsShown()
           and rawget(menu, "_size")[2] < tall, "an enchant's Share menu offers an item")
    TSF.GetSelectedRecipe = keepSel
    menu:Hide()
    ChatFrameUtil.OpenChat = realOpen
    setLink(GL)
end
print("  PASS F59 search matches materials, Learnable now lists exactly the learnable missing recipes, Share opens the chat box with the link")

-- F60: Find a Crafter's "Recipe or item name" sits inside the search box as
-- placeholder text, not as a label beside the box that ran under the Sync
-- guild recipes button. It shows while the box is empty (the panel focuses
-- the box on open) and hides while there is text.
do
    local OP = ProfBuddy.OrdersPanel
    OP:ToggleFind()
    local box = OP.findBox
    EXPECT(OP.findFrame:IsShown(), "Find a Crafter did not open")
    local found = {}
    for _, fr in ipairs(FRAMES) do
        if rawget(fr, "_text") == "Recipe or item name" then found[#found + 1] = fr end
    end
    EXPECT(#found == 1, "expected one Recipe or item name text, found " .. #found)
    local ph = found[1]
    EXPECT(rawget(ph, "_parent") == box, "the placeholder is not on the search box")
    local pt = rawget(ph, "_lastPoint")
    EXPECT(pt and pt[1] == "LEFT" and pt[2] == box and pt[3] == "LEFT",
           "the placeholder is not anchored inside the box")
    for _, fr in ipairs(FRAMES) do
        local p = rawget(fr, "_lastPoint")
        EXPECT(not (p and p[2] == box and p[3] == "RIGHT"), "something is still anchored right of the box")
    end
    EXPECT(ph:IsShown(), "placeholder hidden on an empty box")
    local onChanged = box:GetScript("OnTextChanged")
    box:SetText("copper"); onChanged(box)
    EXPECT(not ph:IsShown(), "placeholder still shown with text in the box")
    box:SetText(""); onChanged(box)
    EXPECT(ph:IsShown(), "placeholder did not come back when the box was cleared")
    OP:ToggleFind()
    EXPECT(not OP.findFrame:IsShown(), "Find a Crafter did not close")
end
print("  PASS F60 Find a Crafter shows Recipe or item name inside the box while it is empty")

-- F61: 2.0.1 text pass. The Characters tab says "1 recipe", not "1 recipes",
-- and the profession bar reads "<Profession> 75/150", "<Name>: <Profession>
-- 113/150" for someone else's, and "<Profession>: Not learned", with no
-- " - " or spaced slash.
do
    local CP = ProfBuddy.CharacterPanel
    local r1 = CP:CreateProfessionRow("X-Forever", "Leatherworking",
        { skillLevel = 10, maxSkill = 75, recipes = { a = {} } }, 0, false)
    local t1 = rawget(r1.recipeText, "_text") or ""
    EXPECT(t1:find("1 recipe|r", 1, true) and not t1:find("1 recipes", 1, true), "one recipe reads " .. t1)
    local r2 = CP:CreateProfessionRow("X-Forever", "Tailoring",
        { skillLevel = 10, maxSkill = 75, recipes = { a = {}, b = {} } }, 0, false)
    local t2 = rawget(r2.recipeText, "_text") or ""
    EXPECT(t2:find("2 recipes|r", 1, true), "two recipes read " .. t2)

    local bar = TSF.skillBarText
    TSF:UpdateSkillBar()
    local own = bar:GetText()
    EXPECT(own:match("^.+ %d+/%d+$") and not own:find(" - ", 1, true) and not own:find(" / ", 1, true),
           "own profession bar reads " .. own)

    ProfBuddyDB.characters["Barpal-Forever"] = { isRemote = true, class = "MAGE", faction = "Horde",
        professions = { Tailoring = { skillLevel = 50, maxSkill = 75, recipes = { a = {} } } } }
    TSF:OpenWithCharacter("Barpal-Forever", "Tailoring")
    local other = bar:GetText()
    EXPECT(other:find("|r: Tailoring 50/75", 1, true) and not other:find(" - ", 1, true),
           "someone else's profession bar reads " .. other)

    TSF:OpenWithStatic("Alchemy")
    local unl = bar:GetText()
    EXPECT(unl:find(": Not learned", 1, true) and not unl:find(" - ", 1, true),
           "not-learned profession bar reads " .. unl)
    ProfBuddyDB.characters["Barpal-Forever"] = nil
end
print("  PASS F61 Characters tab says 1 recipe; the profession bar reads Profession 75/150 with no dash")

-- F62: Colorblind markers (2.0.1 item 10). With markers on, a recipe row
-- puts Blizzard's [+++]/[++]/[+] before the name, a missing recipe's red
-- learn tag reads [35 low], a gather line ends in its band's marker or
-- (too low), and the Characters tab's expanded list marks names too. Auto follows
-- the game's Colorblind Mode; Settings has the Auto / On / Off dropdown.
do
    local S = ProfBuddyDB.settings
    EXPECT(S.colorblindMarkers == "auto", "colorblind default: " .. tostring(S.colorblindMarkers))
    CVARS.colorblindMode = "1"
    EXPECT(ProfBuddy:ColorblindMarkers(), "Auto missed the game's Colorblind Mode")

    -- the missing Kodo Hide Bag row (F22): orange when learned, learn level 35 above your skill
    -- F61 left a static Alchemy view up: reopen your own Leatherworking
    TSF.frame:Hide()
    C_TradeSkillUI.OpenTradeSkill(165)
    FLUSH(); TS_LIST_READY(); FLUSH()
    local st = TSF.state
    EXPECT(st.profName == "Leatherworking" and not st._viewCharKey, "Leatherworking did not reopen: " .. tostring(st.profName))
    st.showTab, st.searchText, st.selected, st.filterSource = "missing", "kodo hide bag", nil, "All"
    TSF:RefreshRecipeList()
    local names, rights = {}, {}
    for i, row in ipairs(TSF.listRows) do
        rawset(row.nameText, "SetText", function(_, t) names[i] = t end)
        rawset(row.rightText, "SetText", function(_, t) rights[i] = t end)
    end
    local function kodo()
        names, rights = {}, {}
        TSF:UpdateListRows()
        for i, t in pairs(names) do
            if type(t) == "string" and t:find("Kodo Hide Bag", 1, true) then return t, rights[i] end
        end
    end
    local n, r = kodo()
    EXPECT(n == "[+++] Kodo Hide Bag", "marked missing row name: " .. tostring(n))
    EXPECT(r == "|cffffff00Vendor|r |cffff4444[35 low]|r", "marked learn tag: " .. tostring(r))
    S.colorblindMarkers = "off"
    n, r = kodo()
    EXPECT(n == "Kodo Hide Bag" and r == "|cffffff00Vendor|r |cffff4444[35]|r", "Off still marks: " .. tostring(n) .. " " .. tostring(r))
    S.colorblindMarkers = "auto"

    -- known rows: each name carries its own tier's marker
    st.showTab, st.searchText = "known", ""
    TSF:RefreshRecipeList()
    names = {}
    TSF:UpdateListRows()
    local checked = 0
    for i in ipairs(TSF.listRows) do
        local e = st.recipes[i + (st.scrollOffset or 0)]
        if e and not e.isHeader and e.isKnown and names[i] then
            EXPECT(names[i] == ProfBuddy:DiffMarker(e.difficulty) .. e.name, "known row: " .. names[i])
            checked = checked + 1
        end
    end
    EXPECT(checked > 0, "no known rows to check")
    for _, row in ipairs(TSF.listRows) do rawset(row.nameText, "SetText", nil); rawset(row.rightText, "SetText", nil) end

    -- a gather line: Copper Vein needs Mining 1
    local onUpdate = GameTooltip._h.OnUpdate
    local left = {}
    for i = 1, 3 do
        left[i] = CreateFrame("Frame", "GameTooltipTextLeft" .. i)
        rawset(left[i], "SetText", function(self, t) self._text = t end)
    end
    rawset(GameTooltip, "GetUnit", function() return nil end)
    rawset(GameTooltip, "GetItem", function() return nil end)
    rawset(GameTooltip, "NumLines", function() return 2 end)
    local added = {}
    rawset(GameTooltip, "AddLine", function(_, t) added[#added + 1] = t end)
    rawset(GameTooltip, "Show", function() end)
    left[1]._text, left[2]._text = "Copper Vein", "Requires Mining"
    onUpdate(GameTooltip, 1)
    local have = tonumber((added[1] or ""):match("Your Mining: (%d+)"))
    EXPECT(have, "no Your Mining line: " .. tostring(added[1]))
    local d = have - 1
    local want = (d < 25 and " [+++]") or (d < 50 and " [++]") or (d < 100 and " [+]") or ""
    EXPECT(left[2]._text:find("Requires Mining (1)" .. want .. "|r", 1, true), "marked vein line: " .. tostring(left[2]._text))
    -- Small Thorium Vein needs 245: too low
    left[1]._text, left[2]._text = "Small Thorium Vein", "Requires Mining"
    added = {}
    onUpdate(GameTooltip, 1)
    EXPECT(left[2]._text:find("Requires Mining (245) (too low)|r", 1, true), "too-low vein line: " .. tostring(left[2]._text))
    CVARS.colorblindMode = "0"
    left[1]._text, left[2]._text = "Small Thorium Vein", "Requires Mining"
    onUpdate(GameTooltip, 1)
    EXPECT(left[2]._text:find("Requires Mining (245)|r", 1, true), "unmarked vein line: " .. tostring(left[2]._text))
    rawset(GameTooltip, "NumLines", nil); rawset(GameTooltip, "GetItem", nil)

    -- the Characters tab's expanded recipe list
    CVARS.colorblindMode = "1"
    local CP = ProfBuddy.CharacterPanel
    CP:ReleaseAll()
    CP:RenderExpandedRecipes("X-Forever", "Leatherworking",
        { recipes = { ["Alpha"] = { difficulty = "optimal" }, ["Beta"] = { difficulty = "easy" },
                      ["Gamma"] = { difficulty = "trivial" } } }, 0)
    local got = {}
    local pool = CP._pools.recipeRow
    for i = 1, pool.n do got[#got + 1] = rawget(pool.objs[i].nameText, "_text") end
    EXPECT(got[1] == "[+++] Alpha" and got[2] == "[+] Beta" and got[3] == "Gamma",
           "expanded list: " .. table.concat(got, " | "))
    CP:ReleaseAll()
    CVARS.colorblindMode = "0"

    -- Settings: the dropdown shows the saved choice and sets it
    S.colorblindMarkers = "off"
    TSF:OpenSettings("main")
    local dd = TSF.colorblindDD
    EXPECT(dd and rawget(dd.btnText, "_text") == "Colorblind markers: Off", "dropdown text: " .. tostring(dd and rawget(dd.btnText, "_text")))
    local on
    for _, b in ipairs(dd.optionBtns) do if b.value == "On" then on = b end end
    EXPECT(on, "no On option")
    on:GetScript("OnClick")(on)
    EXPECT(S.colorblindMarkers == "on", "choosing On saved " .. tostring(S.colorblindMarkers))
    local auto
    for _, b in ipairs(dd.optionBtns) do if b.value == "Auto (game setting)" then auto = b end end
    auto:GetScript("OnClick")(auto)
    EXPECT(S.colorblindMarkers == "auto", "choosing Auto saved " .. tostring(S.colorblindMarkers))
    TSF:CloseSettings()
end
print("  PASS F62 Colorblind markers: rows, learn tag, gather line and the Characters tab list marked; Auto follows the game; Settings dropdown")

-- F63: Window style on WoW: Forever (feature/ui-themes phase 2). Match the
-- game stays Modern here until Forever's own look exists; the Settings
-- dropdown shows the saved style, saves a new one and offers a reload, and
-- choosing the same style again offers nothing.
do
    local Theme = ProfBuddy.Theme
    local S = ProfBuddy.db.settings
    EXPECT(S.windowStyle == "modern", "default " .. tostring(S.windowStyle))
    S.windowStyle = "game"; Theme._name = nil
    EXPECT(Theme:Name() == "modern", "Match the game on Forever is " .. Theme:Name())
    S.windowStyle = "classic"; Theme._name = nil
    EXPECT(Theme:Name() == "classic", "Classic on Forever is " .. Theme:Name())
    S.windowStyle = "modern"; Theme._name = nil
    EXPECT(Theme:Name() == "modern", "session look")   -- read once, as at login
    local shown = 0
    local oldDialogs, oldShow = StaticPopupDialogs, StaticPopup_Show
    StaticPopupDialogs, StaticPopup_Show = {}, function(n) if n == "PROFBUDDY_RELOAD_STYLE" then shown = shown + 1 end end
    TSF:OpenSettings("main")
    local dd = TSF.windowStyleDD
    EXPECT(dd and rawget(dd.btnText, "_text") == "Window style: Modern", "dropdown text: " .. tostring(dd and rawget(dd.btnText, "_text")))
    local function choose(label)
        for _, b in ipairs(dd.optionBtns) do if b.value == label then b:GetScript("OnClick")(b); return end end
        error("no option " .. label)
    end
    choose("Modern")
    EXPECT(shown == 0 and S.windowStyle == "modern", "same style offered a reload")
    choose("Classic")
    EXPECT(S.windowStyle == "classic" and shown == 1, "Classic saved " .. tostring(S.windowStyle) .. ", offers " .. shown)
    -- Match the game is greyed on Forever: picking it changes nothing,
    -- offers no reload, and hovering it says why
    choose("Match the game")
    EXPECT(S.windowStyle == "classic" and shown == 1, "Match the game was picked on Forever: " .. tostring(S.windowStyle))
    local game
    for _, b in ipairs(dd.optionBtns) do if b.value == "Match the game" then game = b end end
    local col = rawget(game.text, "_color") or {}
    EXPECT(dd.disabledOpts["Match the game"] == "Coming to WoW: Forever in a later update.", "no hover note")
    local hoverText
    local keepSet, keepAdd = GameTooltip.SetText, GameTooltip.AddLine
    rawset(GameTooltip, "AddLine", function(_, t) hoverText = t end)
    game:GetScript("OnEnter")(game)
    rawset(GameTooltip, "AddLine", nil)
    EXPECT(hoverText == "Coming to WoW: Forever in a later update.", "hover note: " .. tostring(hoverText))
    EXPECT(Theme:Name() == "modern", "the session look changed before a reload")
    S.windowStyle = "modern"
    TSF:CloseSettings()
    StaticPopupDialogs, StaticPopup_Show = oldDialogs, oldShow
end
print("  PASS F63 Window style: the dropdown saves the style and offers a reload; Match the game is greyed on Forever with a hover note")

-- F64: Quantity - and + (feature/ui-themes, Zorden 11). Both quantity boxes
-- step by one between 1 and 999; the craft bar's buttons hide and show with
-- its box. Classic selection (Zorden 9): the selected recipe's bar takes the
-- recipe's difficulty color and its name turns white, back to the color
-- when deselected; Modern leaves both alone.
do
    local box, minus, plus = TSF.qtyBox, TSF.qtyMinus, TSF.qtyPlus
    EXPECT(minus and plus, "no craft quantity buttons")
    box:SetText("1")
    minus:GetScript("OnClick")(minus)
    EXPECT(box:GetText() == "1", "minus went below 1: " .. box:GetText())
    plus:GetScript("OnClick")(plus); plus:GetScript("OnClick")(plus)
    EXPECT(box:GetText() == "3", "plus twice from 1 gave " .. box:GetText())
    box:SetText("999")
    plus:GetScript("OnClick")(plus)
    EXPECT(box:GetText() == "999", "plus went past 999: " .. box:GetText())
    minus:GetScript("OnClick")(minus)
    EXPECT(box:GetText() == "998", "minus from 999 gave " .. box:GetText())
    box:SetText("")
    plus:GetScript("OnClick")(plus)
    EXPECT(box:GetText() == "2", "plus on an empty box gave " .. box:GetText())
    box:SetText("1")
    TSF:SetQtyShown(false)
    EXPECT(not box:IsShown() and not minus:IsShown() and not plus:IsShown(), "buttons stayed with the box hidden")
    TSF:SetQtyShown(true)
    EXPECT(box:IsShown() and minus:IsShown() and plus:IsShown(), "buttons did not come back with the box")
    local cq, cplus = TSF.composerQty, TSF.composerQtyPlus
    EXPECT(cq and cplus and TSF.composerQtyMinus, "no Request Craft quantity buttons")
    cq:SetText("4"); cplus:GetScript("OnClick")(cplus)
    EXPECT(cq:GetText() == "5", "Request Craft plus gave " .. cq:GetText())

    local Theme = ProfBuddy.Theme
    local got = {}
    local row = { _dc = { r = 1, g = 0.5, b = 0.25 },
        selectedBg = { Show = function() got.shown = true end, Hide = function() got.shown = false end,
                       SetVertexColor = function(_, r, g, b, a) got.bar = { r, g, b, a } end },
        nameText = { SetTextColor = function(_, r, g, b) got.text = { r, g, b } end } }
    TSF:PaintSelected(row, true)
    EXPECT(got.shown and not got.bar and not got.text, "Modern recolored the selection")
    Theme._name = "classic"
    TSF:PaintSelected(row, true)
    EXPECT(got.bar and got.bar[1] == 1 and got.bar[2] == 0.5 and got.bar[3] == 0.25, "Classic bar not in the difficulty color")
    EXPECT(got.text and got.text[1] == 1 and got.text[2] == 1 and got.text[3] == 1, "Classic selected name not white")
    TSF:PaintSelected(row, false)
    EXPECT(not got.shown and got.text[2] == 0.5, "Classic deselect did not restore the name color")
    Theme._name = nil
end
print("  PASS F64 Quantity - and +: 1 to 999 on both boxes, hidden with the box; Classic selection takes the difficulty color, name white")

-- F65: The enchant Craft button wears Blizzard's red button artwork in both
-- looks (drawn by hand: the template would kill its secure cast). It shows
-- the pressed slices while held, the disabled ones when nothing can be
-- crafted, and never takes UIPanelButtonTemplate.
do
    local eb = TSF.enchantCraftBtn
    EXPECT(eb and eb.look, "no enchant button artwork")
    EXPECT(eb.lookState == "up", "enchant button starts " .. tostring(eb.lookState))
    eb.look("disabled")
    EXPECT(eb.lookState == "disabled", "disabled look")
    local down = eb._h and eb._h.OnMouseDown
    EXPECT(down, "no pressed-state hook")
    down(eb)
    EXPECT(eb.lookState == "disabled", "a disabled button showed pressed")
    eb.look("up"); down(eb)
    EXPECT(eb.lookState == "down", "pressed look")
    eb._h.OnMouseUp(eb)
    EXPECT(eb.lookState == "up", "released look")
    local src = assert(io.open(PB_BASE .. "/UI/TradeSkillFrame.lua")):read("*a"):gsub("\r\n", "\n")
    EXPECT(src:find('CreateFrame%("Button", "ProfBuddyEnchantCraftBtn", parent,%s*"SecureActionButtonTemplate"%)'),
        "the enchant button's template changed")
end
print("  PASS F65 Enchant Craft button: Blizzard's red button artwork, pressed and disabled states, secure template only")

-- F66: Layout shared by both looks (phase 2e). The bottom bar spans the
-- window's inner area (Blizzard's InsetBg), 3 px in for its border, at the
-- same 6 px from the bottom as before; the craft and Request Craft bars are
-- 58 px tall so two 22 px button rows clear the border by 6 px above and
-- below, and the detail pane ends 2 px above them where it did before (90).
do
    local bar = TSF.bottomBar
    local p = bar and rawget(bar, "_lastPoint")
    EXPECT(p and p[1] == "BOTTOMRIGHT" and p[2] == TSF.frame.InsetBg and p[4] == -3 and p[5] == 2,
        "bottom bar is not on the window's inner area")
    EXPECT(rawget(TSF.craftBar, "_size")[2] == 58 and rawget(TSF.composerBar, "_size")[2] == 58,
        "craft bars are not 58 px tall")
    local src = assert(io.open(PB_BASE .. "/UI/TradeSkillFrame.lua")):read("*a"):gsub("\r\n", "\n")
    EXPECT(src:find('detail:SetPoint%("BOTTOMRIGHT", parent, "BOTTOMRIGHT", %-10, 30 %+ CRAFT_BAR_H %+ 2%)'),
        "the detail pane's bottom moved")
    -- The detail pane's scroll area: 4 px in for Modern, 6 for Classic's
    -- thicker border (the harness runs Modern).
    local dsf = TSF.detScrollFrame
    local dp = dsf and rawget(dsf, "_lastPoint")
    EXPECT(dp and dp[1] == "BOTTOMRIGHT" and dp[2] == -24 and dp[3] == 4, "Modern detail scroll area moved")
    EXPECT(src:find('local inset = Theme:IsClassic%(%) and 6 or 4'), "Classic detail scroll inset missing")
    local cp = rawget(TSF.craftBtn, "_lastPoint")
    EXPECT(cp and cp[5] == -6, "the craft bar's first row is not 6 px down: " .. tostring(cp and cp[5]))
end
print("  PASS F66 Bottom bar on the window's inner area; craft and Request Craft bars 58 px tall, detail pane bottom unchanged")

-- F67: Classic recipe list scroll bar, bottom tabs and watermark (Zorden 2,
-- 5 and 8). The knob is Blizzard's classic one with its TexCoords on no
-- track; Classic tabs draw Blizzard's tab pieces in an unselected and a
-- selected set; the watermark shows the profession's icon (Smelting uses
-- Mining's) and hides for anything else, and is never built on Forever.
do
    local Theme = ProfBuddy.Theme
    local cl = Theme.STYLES.classic.fill
    EXPECT(cl.scrollThumb.file == "Interface\\Buttons\\UI-ScrollBar-Knob" and cl.scrollThumb.coords[3] == 0.125,
        "Classic knob")
    EXPECT(cl.scrollTrack[4] == 0, "Classic track not clear")
    Theme._name = "classic"
    local got = {}
    local tex = setmetatable({}, { __index = function(_, m) return function(_, ...) got[m] = { ... } end end })
    Theme:Fill(tex, "scrollThumb")
    EXPECT(got.SetTexCoord and got.SetTexCoord[1] == 0.20 and got.SetTexCoord[4] == 0.875, "knob TexCoords not set")
    -- A recording stand-in for the tab button and its textures
    local rec
    local function recorder(t)
        return setmetatable(t or {}, { __index = function(_, m)
            return function(self, a, b, c, ...)
                if m == "SetTexture" then rec.files[#rec.files + 1] = a end
                if m == "SetAtlas" then rec.atlases[#rec.atlases + 1] = a .. (b and "+size" or "") end
                if m == "SetPoint" and self._piece and (a == "TOPLEFT" or a == "TOPRIGHT") and type(b) == "number" then
                    rec.points[#rec.points + 1] = a .. " " .. b .. "," .. c
                end
                if m == "SetBlendMode" then rec.blend[#rec.blend + 1] = a end
                if m == "SetAlpha" and self._piece then rec.alpha[#rec.alpha + 1] = a end
                if m == "SetPoint" and self._label then rec.textY = c end
            end
        end })
    end
    local function drawTab(flavor)
        rec = { files = {}, atlases = {}, points = {}, blend = {}, alpha = {}, layers = {}, level = nil }
        local keep = ProfBuddy.Source.flavor
        ProfBuddy.Source.flavor = flavor
        local hlTex = recorder({ _piece = true })
        local btn = recorder({
            GetWidth = function() return 90 end,
            GetFrameLevel = function() return 1 end,
            SetFrameLevel = function(_, l) rec.level = l end,
            CreateTexture = function(_, _, layer) rec.layers[#rec.layers + 1] = layer; return recorder({ _piece = true }) end,
            SetHighlightTexture = function(_, f) rec.hlFile = f end,
            GetHighlightTexture = function() return hlTex end,
            SetNormalFontObject = function(_, f) rec.font = f end,
            GetFontString = function() return recorder({ _label = true }) end,
        })
        local normal, selected = Theme:DrawClassicTab(btn)
        ProfBuddy.Source.flavor = keep
        return normal, selected
    end
    local function lastAlphas(n)
        local out = {}
        for i = #rec.alpha - n + 1, #rec.alpha do out[#out + 1] = rec.alpha[i] end
        return table.concat(out, ",")
    end

    -- WoW: Forever draws its own Character window tabs
    -- (PanelTabButtonTemplate): the uiframe-tab atlases at their own sizes,
    -- ends 3/7 out (selected 1/8), a 0.4 hover light from the same pieces,
    -- and no TBC art or button highlight texture
    local normal, selected = drawTab("forever")
    EXPECT(normal and selected and normal.Show and selected.Hide, "tab sets")
    EXPECT(table.concat(rec.atlases, " ") == "uiframe-tab-left+size uiframe-tab-right+size _uiframe-tab-center+size"
        .. " uiframe-activetab-left+size uiframe-activetab-right+size _uiframe-activetab-center+size"
        .. " uiframe-tab-left+size uiframe-tab-right+size _uiframe-tab-center+size",
        "Forever tab atlases: " .. table.concat(rec.atlases, " "))
    EXPECT(table.concat(rec.points, " ") == "TOPLEFT -3,0 TOPRIGHT 7,0 TOPLEFT -1,0 TOPRIGHT 8,0 TOPLEFT -3,0 TOPRIGHT 7,0",
        "Forever tab ends: " .. table.concat(rec.points, " "))
    EXPECT(#rec.files == 0 and rec.hlFile == nil, "Forever tab drew TBC art")
    EXPECT(table.concat(rec.layers, " ") == "BACKGROUND BACKGROUND BACKGROUND BACKGROUND BACKGROUND BACKGROUND HIGHLIGHT HIGHLIGHT HIGHLIGHT"
        and table.concat(rec.blend, " ") == "ADD ADD ADD", "Forever hover light")
    EXPECT(rec.level == 5, "tab not 4 levels above its window")
    selected:Show()
    EXPECT(rec.font == GameFontHighlightSmall and rec.textY == -3, "Forever selected label " .. tostring(rec.textY))
    EXPECT(lastAlphas(3) == "0,0,0", "the selected tab still lights on hover")
    normal:Show()
    EXPECT(rec.font == GameFontNormalSmall and rec.textY == 2, "Forever unselected label " .. tostring(rec.textY))
    EXPECT(lastAlphas(3) == "0.4,0.4,0.4", "an unselected tab does not light on hover: " .. lastAlphas(3))
    local L = Theme:TabLayout()
    EXPECT(L.firstX == 11 and L.gap == 1, "Forever tab spacing")

    -- TBC Classic Anniversary keeps Blizzard's classic tab art and layout
    normal, selected = drawTab("classic")
    EXPECT(rec.files[1] == "Interface\\PaperDollInfoFrame\\UI-Character-InActiveTab"
        and rec.files[4] == "Interface\\PaperDollInfoFrame\\UI-Character-ActiveTab" and #rec.atlases == 0, "classic tab art")
    EXPECT(table.concat(rec.points, " ") == "TOPLEFT 0,0 TOPLEFT 0,4 TOPLEFT 3,5",
        "TBC Classic Anniversary tab offsets: " .. table.concat(rec.points, " "))
    EXPECT(rec.hlFile == "Interface\\PaperDollInfoFrame\\UI-Character-Tab-RealHighlight", "tab highlight")
    selected:Show()
    EXPECT(rec.font == GameFontHighlightSmall and rec.textY == 4, "selected tab label not white and raised")
    EXPECT(lastAlphas(1) == "0", "the selected tab still lights on hover")
    normal:Show()
    EXPECT(rec.font == GameFontNormalSmall and rec.textY == 2, "unselected tab label not gold")
    EXPECT(lastAlphas(1) == "1", "an unselected tab does not light on hover")
    local flavor = ProfBuddy.Source.flavor
    ProfBuddy.Source.flavor = "classic"
    L = Theme:TabLayout()
    ProfBuddy.Source.flavor = flavor
    EXPECT(L.firstX == 8 and L.gap == -15 and L.selectedTextY == 4, "TBC Classic Anniversary tab layout changed")

    -- Classic: the Orders count joins the tab's label ("Orders (1)", centred
    -- as one); Modern keeps a separate badge in the corner.
    local OP = ProfBuddy.OrdersPanel
    local function makeTab()
        local tab = { text = "Orders" }
        tab.GetText = function() return tab.text end
        tab.SetText = function(_, t) tab.text = t end
        tab.CreateFontString = function() return recorder({ SetPoint = function(_, a) tab.pt = a end }) end
        local n = #OP._badges
        local b = OP:CreateBadge(tab)
        table.remove(OP._badges, n + 1)
        return tab, b
    end
    local tab, b = makeTab()
    b:SetText("(1)"); b:Show()
    EXPECT(tab.text == "Orders (1)" and tab.pt == nil, "Classic count not in the label: " .. tab.text)
    b:SetText("(3)")
    EXPECT(tab.text == "Orders (3)", "Classic count did not update: " .. tab.text)
    b:Hide()
    EXPECT(tab.text == "Orders", "Classic label kept the count: " .. tab.text)
    Theme.NO_TEXTURES:Show()
    Theme._name = nil
    tab = makeTab()
    EXPECT(tab.pt == "TOPRIGHT" and tab.text == "Orders", "Modern badge moved")

    EXPECT(TSF.watermark == nil, "a watermark was built on Forever")
    local shown, texFile
    TSF.watermark = { SetTexture = function(_, f) texFile = f end,
                      Show = function() shown = true end, Hide = function() shown = false end }
    local st = TSF.state
    local keep = st.profName
    st.profName = "Smelting"; TSF:UpdateWatermark()
    EXPECT(shown and texFile == "Interface\\Icons\\Trade_Mining", "Smelting watermark: " .. tostring(texFile))
    st.profName = "Tailoring"; TSF:UpdateWatermark()
    EXPECT(shown and texFile == "Interface\\Icons\\Trade_Tailoring", "Tailoring watermark")
    st.profName = "Nothing"; TSF:UpdateWatermark()
    EXPECT(shown == false, "unknown profession kept a watermark")
    st.profName = "Tailoring"; texFile = nil
    TSF:UpdateSkillBar()
    EXPECT(texFile == "Interface\\Icons\\Trade_Tailoring", "a profession switch did not update the watermark")
    local src = assert(io.open(PB_BASE .. "/UI/TradeSkillFrame.lua")):read("*a"):gsub("\r\n", "\n")
    EXPECT(src:find('if Theme:IsClassic%(%) and addon%.Source%.flavor == "classic" then%s+%-%- Classic on TBC Classic Anniversary: a watermark'),
        "the watermark is not limited to Classic on TBC Classic Anniversary")
    st.profName = keep
    TSF.watermark = nil
end
print("  PASS F67 Classic knob and clear track, each client's own tab art (Forever's atlases, TBC's raised tab), profession watermark (none on Forever)")

-- F68: "Held by" on item tooltips. You first with (you), then alts, then
-- friends under their own heading, most held first; "68 (Bags 5, Bank
-- 63)" with a side that holds none dropped. The Show in tooltips boxes
-- gate alts and friends, the slider caps the lines (21 = All) with
-- "... and N more", and no row adds a second holder list.
do
    local DB, DS = ProfBuddy.db, ProfBuddy.DataStore
    local me = ProfBuddy:PlayerKey()
    local ITEM = 2318
    local keep = {}
    for k, v in pairs(DB.characters) do keep[k] = v end
    local myChar = DS:GetCharacter(me)
    local myInv = myChar.inventory
    myChar.inventory = { bags = { [ITEM] = 5 }, bank = { [ITEM] = 63 } }
    DB.characters["Altone-Forever"] = { class = "MAGE", inventory = { bags = {}, bank = { [ITEM] = 63 } } }
    DB.characters["Alttwo-Forever"] = { class = "ROGUE", inventory = { bags = { [ITEM] = 100 }, bank = {} } }
    DB.characters["Pal-Forever"] = { class = "PRIEST", isRemote = true, inventory = { bags = { [ITEM] = 7 }, bank = {} } }
    DB.characters["Empty-Forever"] = { class = "PRIEST", inventory = { bags = {}, bank = {} } }
    rawset(GameTooltip, "AddLine", nil)
    rawset(GameTooltip, "Show", nil)
    local S = DB.settings
    local keepS = { S.showAltInTooltips, S.showRemoteInTooltips, S.tooltipMaxHeldBy }
    S.showAltInTooltips, S.showRemoteInTooltips, S.tooltipMaxHeldBy = true, true, 8

    local function heldBy(lines)
        local out, on = {}, false
        for _, l in ipairs(lines) do
            if type(l) == "string" then
                if l == "Held by (ProfessionBuddy):" then on = true
                elseif on and l ~= " " then out[#out + 1] = l end
            end
        end
        return out
    end
    local h = heldBy(SHOW_ITEM_TOOLTIP(GameTooltip, ITEM))
    EXPECT(#h == 5, "Held by lines: " .. table.concat(h, " / "))
    EXPECT(h[1]:find("68 (Bags 5, Bank 63)", 1, true) and h[1]:find("(you)", 1, true), "you first: " .. tostring(h[1]))
    EXPECT(h[2]:find("Alttwo", 1, true) and h[2]:find("100 (Bags)", 1, true), "biggest alt second: " .. tostring(h[2]))
    EXPECT(h[3]:find("Altone", 1, true) and h[3]:find("63 (Bank)", 1, true), "bank-only alt: " .. tostring(h[3]))
    EXPECT(h[4] == "Friends:" and h[5]:find("Pal", 1, true) and h[5]:find("7 (Bags)", 1, true), "friend under Friends: " .. tostring(h[5]))
    for _, l in ipairs(h) do EXPECT(not l:find("Empty", 1, true), "a character holding none listed") end

    S.tooltipMaxHeldBy = 2
    h = heldBy(SHOW_ITEM_TOOLTIP(GameTooltip, ITEM))
    EXPECT(#h == 3 and h[3]:find("... and 2 more", 1, true), "cap 2: " .. table.concat(h, " / "))
    S.tooltipMaxHeldBy = 21
    h = heldBy(SHOW_ITEM_TOOLTIP(GameTooltip, ITEM))
    EXPECT(#h == 5, "All showed " .. #h)

    S.showRemoteInTooltips = false
    h = heldBy(SHOW_ITEM_TOOLTIP(GameTooltip, ITEM))
    EXPECT(#h == 3 and not table.concat(h, " "):find("Pal", 1, true), "friends with their box off: " .. table.concat(h, " / "))
    S.showAltInTooltips = false
    h = heldBy(SHOW_ITEM_TOOLTIP(GameTooltip, ITEM))
    EXPECT(#h == 0, "Held by with both boxes off")
    S.showAltInTooltips, S.showRemoteInTooltips = true, true

    -- Reagent and Material Calculator rows add no holder list of their own:
    -- hovering one shows the item tooltip and nothing else.
    local src = assert(io.open(PB_BASE .. "/UI/TradeSkillFrame.lua")):read("*a"):gsub("\r\n", "\n")
    EXPECT(not src:find("In bags:", 1, true) and not src:find('AddLine("Held by:"', 1, true)
        and not src:find("_ownHeldBy", 1, true), "a row still adds its own holder list")

    -- Settings: the slider shows and saves the cap, 21 = All
    TSF:OpenSettings("main")
    local sl = TSF.heldBySlider
    EXPECT(sl and TSF.heldByLabel, "no Held by slider")
    sl:GetScript("OnValueChanged")(sl, 21)
    EXPECT(S.tooltipMaxHeldBy == 21 and rawget(TSF.heldByLabel, "_text") == "Held by: All", "slider All: " .. tostring(rawget(TSF.heldByLabel, "_text")))
    sl:GetScript("OnValueChanged")(sl, 5)
    EXPECT(S.tooltipMaxHeldBy == 5 and rawget(TSF.heldByLabel, "_text") == "Held by: 5", "slider 5")
    TSF:CloseSettings()

    S.showAltInTooltips, S.showRemoteInTooltips, S.tooltipMaxHeldBy = keepS[1], keepS[2], keepS[3]
    myChar.inventory = myInv
    for k in pairs(DB.characters) do if not keep[k] then DB.characters[k] = nil end end
end
print("  PASS F68 Held by on item tooltips: you, alts and friends with bag and bank counts, the cap and All, the Show in tooltips boxes, one list everywhere, Settings slider")

-- F69: the Item Info box keeps its own look under tooltip skins. It is
-- marked IsEmbedded, which ElvUI's tooltip styling skips, and PB draws the
-- tooltip border behind it (itemInfoBox), one level below the box, shown
-- and hidden with it. Match the game is greyed only on Forever.
do
    local tip, box = TSF.embeddedTip, TSF.itemInfoBox
    EXPECT(tip.IsEmbedded == true, "Item Info box not marked IsEmbedded")
    EXPECT(box, "no border frame behind the Item Info box")
    local tsrc = assert(io.open(PB_BASE .. "/UI/TradeSkillFrame.lua")):read("*a"):gsub("\r\n", "\n")
    EXPECT(tsrc:find("embeddedTip:SetFrameLevel%(box:GetFrameLevel%(%) %+ 1%)"), "the border is not just below the box")
    tip:Show()
    if tip._h and tip._h.OnShow then tip._h.OnShow(tip) end
    EXPECT(box:IsShown(), "border not shown with the box")
    tip:Hide()
    if tip._h and tip._h.OnHide then tip._h.OnHide(tip) end
    EXPECT(not box:IsShown(), "border stayed after the box hid")
    local src = assert(io.open(PB_BASE .. "/UI/TradeSkillFrame.lua")):read("*a"):gsub("\r\n", "\n")
    EXPECT(src:find('if addon%.Source%.flavor == "forever" then%s+styleDD:SetOptionDisabled'), "Match the game greyed outside Forever")
end
print("  PASS F69 Item Info box marked IsEmbedded, PB's border behind it shows and hides with it; Match the game greyed on Forever only")

-- F70: the detail panel's Held by block reads like the Held by tooltip:
-- you first with (you), then alts, then friends under "Friends:", most held
-- first (Altone before Aalt), counts as "68 (Bags 5, Bank 63)"; the viewed
-- character left out.
do
    local TSF = ProfBuddy.TradeSkillFrame
    local db, S = ProfBuddy.db, ProfBuddy.db.settings
    local me = ProfBuddy:PlayerKey()
    local chars = db.characters
    local myInv, fac = chars[me].inventory, chars[me].faction
    local keepAlt, keepRemote, keepView = S.showAltInDetail, S.showRemoteInDetail, TSF.state._viewCharKey
    local added = {}
    local function add(key, t) t.faction = t.faction or fac; t.professions = {}; chars[key] = t; added[#added + 1] = key end
    chars[me].inventory = { bags = { [2589] = 2 }, bank = {} }
    add("Altone", { class = "WARRIOR", inventory = { bags = { [2589] = 5, [2592] = 3 }, bank = { [2589] = 63 } } })
    add("Aalt", { class = "MAGE", inventory = { bags = {}, bank = { [2589] = 1 } } })
    add("Pal", { class = "PRIEST", isRemote = true, inventory = { bags = { [2589] = 40 }, bank = { [2589] = 100 } } })
    add("Viewed", { class = "ROGUE", isRemote = true, inventory = { bags = { [2589] = 9 } } })
    add("Nothing", { class = "ROGUE", inventory = { bags = { [9999] = 9 } } })
    local recipe = { reagents = { { itemID = 2589, name = "Linen Cloth" }, { itemID = 2592, name = "Wool Cloth" } } }
    local function plain(t) return (t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) end
    local function show(viewKey)
        TSF.state._viewCharKey = viewKey
        TSF.altHeader:Hide()
        for _, l in ipairs(TSF.altLines) do l:Hide() end
        TSF:ShowAltMaterials(recipe)
        local out = {}
        for _, l in ipairs(TSF.altLines) do
            if l:IsShown() then
                local x = rawget(l, "_lastPoint")[4]
                out[#out + 1] = (x == 14 and "  " or "") .. plain(rawget(l, "_text"))
            end
        end
        return out, TSF.altHeader:IsShown()
    end
    local youName = ProfBuddy:ShortName(me)
    S.showAltInDetail, S.showRemoteInDetail = true, true
    local got = show("Viewed")
    local want = { "  " .. youName .. " (you)  Linen Cloth 2 (Bags)",
                   "  Altone  Linen Cloth 68 (Bags 5, Bank 63), Wool Cloth 3 (Bags)",
                   "  Aalt  Linen Cloth 1 (Bank)",
                   "Friends:",
                   "  Pal  Linen Cloth 140 (Bags 40, Bank 100)" }
    EXPECT(table.concat(got, "|") == table.concat(want, "|"), "Held by panel:\n" .. table.concat(got, "\n"))

    -- your own profession: you are the viewed character, so you are left out
    got = show(nil)
    EXPECT(got[1] == "  Altone  Linen Cloth 68 (Bags 5, Bank 63), Wool Cloth 3 (Bags)" and #got == 5
           and got[4] == "  Pal  Linen Cloth 140 (Bags 40, Bank 100)" and got[5]:find("^  Viewed"),
           "own profession:\n" .. table.concat(got, "\n"))

    -- the boxes: alts off keeps you and friends; both off hides the section
    S.showAltInDetail = false
    got = show("Viewed")
    EXPECT(#got == 3 and got[1]:find("%(you%)") and got[2] == "Friends:", "alts off:\n" .. table.concat(got, "\n"))
    S.showRemoteInDetail = false
    local shown
    got, shown = show("Viewed")
    EXPECT(#got == 0 and not shown, "both off still shows the section")
    S.showAltInDetail, S.showRemoteInDetail = true, true

    -- more characters than lines: the last line says how many are left
    for i = 1, 20 do add(string.format("Many%02d", i), { class = "MAGE", inventory = { bags = { [2589] = 1 }, bank = {} } }) end
    got = show("Viewed")
    -- you, Altone, then Aalt and Many01-Many20 (1 each, by key), Friends:
    -- and Pal: 25 lines, 24 of them characters. 13 lines show, so the last
    -- counts the 11 characters left (the heading is not one).
    EXPECT(#TSF.altLines == 14 and #got == 14 and got[13] == "  Many10  Linen Cloth 1 (Bags)"
           and got[14] == "  ... and 11 more",
           "overflow:\n" .. table.concat(got, "\n"))

    for _, k in ipairs(added) do chars[k] = nil end
    chars[me].inventory = myInv
    S.showAltInDetail, S.showRemoteInDetail, TSF.state._viewCharKey = keepAlt, keepRemote, keepView
end
print("  PASS F70 detail panel Held by: you first (you), alts, then Friends, most held first, tooltip counts; viewed character left out; boxes; overflow")

-- F71: right-click a guildmate's row for PB's own menu: Whisper and Invite
-- to group, using the roster's name; nothing on a left click or an empty row
do
    local GP = ProfBuddy.GuildPanel
    local told, invited = {}, {}
    local keepCFU, keepPI = ChatFrameUtil.SendTell, rawget(_G, "C_PartyInfo")
    ChatFrameUtil.SendTell = function(name) told[#told + 1] = name end
    C_PartyInfo = { InviteUnit = function(name) invited[#invited + 1] = name end }
    local row = GP:CreateRow(UIParent)
    local up = row:GetScript("OnMouseUp")
    EXPECT(up, "guild rows have no click handler")
    row._member = false   -- an empty row (the stub frames answer any unset field)
    up(row, "RightButton")
    EXPECT(not GP._memberMenu or not GP._memberMenu:IsShown(), "an empty row opened the menu")
    row._member = { name = "Noodle Stand", charKey = "Noodle Stand-Forever", online = true }
    up(row, "LeftButton")
    EXPECT(not GP._memberMenu or not GP._memberMenu:IsShown(), "a left click opened the menu")
    up(row, "RightButton")
    local m = GP._memberMenu
    EXPECT(m and m:IsShown(), "right-click did not open the menu")
    EXPECT(rawget(m.title, "_text") == "Noodle Stand", "menu title " .. tostring(rawget(m.title, "_text")))
    EXPECT(#m.buttons == 2 and rawget(m.buttons[1].text, "_text") == "Whisper"
           and rawget(m.buttons[2].text, "_text") == "Invite to group", "menu items")
    m.buttons[1]:GetScript("OnClick")(m.buttons[1])
    EXPECT(told[1] == "Noodle Stand" and not m:IsShown(), "Whisper: " .. tostring(told[1]))
    up(row, "RightButton")
    m.buttons[2]:GetScript("OnClick")(m.buttons[2])
    EXPECT(invited[1] == "Noodle Stand" and not m:IsShown(), "Invite: " .. tostring(invited[1]))
    up(row, "RightButton")
    ProfBuddy.CloseAllPopups()   -- the main window hiding or a tab switch
    EXPECT(not m:IsShown(), "the guild menu stays open when the window hides")
    -- greyed when they cannot work: offline, yourself, Invite when grouped
    local function usable() return m.buttons[1]:IsEnabled() and true or false, m.buttons[2]:IsEnabled() and true or false end
    up(row, "RightButton")
    local w, i = usable()
    EXPECT(w and i, "an online guildmate's actions greyed")
    m:Hide()
    row._member = { name = "Noodle Stand", charKey = "Noodle Stand-Forever", online = false }
    up(row, "RightButton"); w, i = usable()
    EXPECT(m:IsShown() and not w and not i, "an offline guildmate's Whisper or Invite not greyed")
    m:Hide()
    local me = ProfBuddy:PlayerKey()
    row._member = { name = me, charKey = me, online = true }
    up(row, "RightButton"); w, i = usable()
    EXPECT(not w and not i, "your own Whisper or Invite not greyed")
    m:Hide()
    local keepUIP, keepUIR = rawget(_G, "UnitInParty"), rawget(_G, "UnitInRaid")
    UnitInParty = function(n) return n == "Noodle Stand" end
    UnitInRaid = function() return nil end
    row._member = { name = "Noodle Stand-Forever", charKey = "Noodle Stand-Forever", online = true }
    up(row, "RightButton"); w, i = usable()
    EXPECT(w and not i, "Invite not greyed for a guildmate in your group")
    m:Hide()
    UnitInParty, UnitInRaid = keepUIP, keepUIR
    local csrc = assert(io.open(PB_BASE .. "/Core.lua")):read("*a"):gsub("\r\n", "\n")
    EXPECT(csrc:find('self:ShowCopyBox("ProfessionBuddy Bug Report",', 1, true)
           and csrc:find('"== ProfessionBuddy Bug Report =="', 1, true), "bug report window title and text differ")
    local osrc = assert(io.open(PB_BASE .. "/UI/OrdersPanel.lua")):read("*a"):gsub("\r\n", "\n")
    EXPECT(osrc:find('split     = "Split or discuss"', 1, true), "order details do not say Split or discuss")
    local src = assert(io.open(PB_BASE .. "/UI/GuildPanel.lua")):read("*a"):gsub("\r\n", "\n")
    EXPECT(not src:find("UnitPopup", 1, true) and not src:find("ToggleDropDownMenu", 1, true),
           "the guild menu uses Blizzard's unit menu")
    ChatFrameUtil.SendTell, C_PartyInfo = keepCFU, keepPI
end
print("  PASS F71 guild row right-click: PB's menu with Whisper and Invite to group, roster name, closes after a pick and with the window, greyed offline, for yourself, and Invite when grouped")

-- F72: the profession link button (WoW: Forever), as in Blizzard's own
-- window: the bar is shorter by its room while it shows (2.3.1); it shows for your own live
-- profession only; its menu lists Guild, Party, Raid and joined channels;
-- a pick opens the chat box with "/g <link>"; a click types the link only
-- into an open chat box. Then recipe-row shift-click: Share's link, or
-- Share's "still loading" line instead of selecting.
do
    local TSF = ProfBuddy.TradeSkillFrame
    local st = TSF.state
    local btn = TSF.linkButton
    EXPECT(btn, "no link button on Forever")
    local bw = 740 - 24 - 27
    local p = rawget(btn, "_lastPoint")
    EXPECT(p and p[1] == "LEFT" and p[3] == "RIGHT" and p[4] == 4, "link button not right of the bar")
    EXPECT(rawget(btn, "_size")[1] == 23, "link button size")

    local T = C_TradeSkillUI
    local keep = { T.CanTradeSkillListLink, T.GetTradeSkillListLink, T.IsNPCCrafting, T.IsTradeSkillLinked }
    local can = true
    T.CanTradeSkillListLink = function() return can end
    T.GetTradeSkillListLink = function() return "|cffffd000|Htrade:Player-1-00000001:165:393|h[Leatherworking]|h|r" end
    T.IsNPCCrafting = function() return false end
    T.IsTradeSkillLinked = function() return false end
    local save = { st._viewCharKey, st._isStaticView, st._isLinkedView, st.isCraftWindow }
    st._viewCharKey, st._isStaticView, st._isLinkedView, st.isCraftWindow = nil, false, false, false
    TSF:UpdateLinkButton()
    EXPECT(btn:IsShown(), "no link button on your own profession")
    st._viewCharKey = "Alt-Forever"; TSF:UpdateLinkButton()
    EXPECT(not btn:IsShown(), "link button on an alt's profession")
    EXPECT(rawget(TSF.skillBar, "_size")[1] == 740 - 24, "the bar is not full width without the button: " .. rawget(TSF.skillBar, "_size")[1])
    st._viewCharKey, st._isStaticView = nil, true; TSF:UpdateLinkButton()
    EXPECT(not btn:IsShown(), "link button on a profession not learned")
    st._isStaticView, st._isLinkedView = false, true; TSF:UpdateLinkButton()
    EXPECT(not btn:IsShown(), "link button on a linked profession")
    st._isLinkedView = false; can = false; TSF:UpdateLinkButton()
    EXPECT(not btn:IsShown(), "link button when the game says it cannot link")
    can = true; TSF:UpdateLinkButton()
    EXPECT(rawget(TSF.skillBar, "_size")[1] == bw, "the bar did not make room for the button again")

    -- the menu (the client's own strings, GlobalStrings build 70790)
    TRADESKILL_POST, GUILD, PARTY, RAID = "Post in chat", "Guild", "Party", "Raid"
    SLASH_GUILD1, SLASH_PARTY1, SLASH_RAID1 = "/g", "/p", "/raid"
    local keepG, keepCL = IsInGuild, GetChannelList
    IsInGuild = function() return true end
    GetChannelList = function() return 1, "General", false, 2, "Trade", true end
    local opened
    local keepOpen = ChatFrameUtil.OpenChat
    ChatFrameUtil.OpenChat = function(text) opened = text end
    local items, title = {}, nil
    local root = {
        CreateTitle = function(_, t) title = t end,
        CreateButton = function(_, text, fn)
            local it = { text = text, fn = fn }
            function it:SetEnabled(e) self.enabled = e end
            items[#items + 1] = it
            return it
        end,
    }
    TSF:FillLinkMenu(root)
    local names = {}
    for _, it in ipairs(items) do names[#names + 1] = tostring(it.text) .. (it.enabled and "" or "(off)") end
    EXPECT(title == "Post in chat", "menu title " .. tostring(title))
    EXPECT(#items == 5 and items[1].enabled and not items[2].enabled and not items[3].enabled
           and items[4].enabled and not items[5].enabled, "menu items: " .. table.concat(names, ", "))
    items[1].fn()
    EXPECT(opened and opened:find("^/g |cffffd000|Htrade:", 1), "Guild pick opened " .. tostring(opened))

    -- a click types the link only into an open chat box (macro editor closed)
    MacroFrameText = { IsShown = function() return false end }
    local keepAW = ChatFrameUtil.GetActiveWindow
    local n0 = 0
    for _, c in ipairs(CALLS) do if c == "ChatFrameUtil.InsertLink" then n0 = n0 + 1 end end
    ChatFrameUtil.GetActiveWindow = function() return nil end
    btn:GetScript("OnClick")(btn)
    ChatFrameUtil.GetActiveWindow = function() return {} end
    btn:GetScript("OnClick")(btn)
    local n1 = 0
    for _, c in ipairs(CALLS) do if c == "ChatFrameUtil.InsertLink" then n1 = n1 + 1 end end
    EXPECT(n1 - n0 == 1, "the click typed the link " .. (n1 - n0) .. " times")
    ChatFrameUtil.GetActiveWindow, ChatFrameUtil.OpenChat = keepAW, keepOpen
    IsInGuild, GetChannelList = keepG, keepCL
    T.CanTradeSkillListLink, T.GetTradeSkillListLink, T.IsNPCCrafting, T.IsTradeSkillLinked = keep[1], keep[2], keep[3], keep[4]
    st._viewCharKey, st._isStaticView, st._isLinkedView, st.isCraftWindow = save[1], save[2], save[3], save[4]
    TSF:UpdateLinkButton()

    -- the background fills the button and the icon is centred, as Blizzard's
    local src = assert(io.open(PB_BASE .. "/UI/TradeSkillFrame.lua")):read("*a"):gsub("\r\n", "\n")
    EXPECT(src:find('local bg = btn:CreateTexture%(nil, "BACKGROUND"%)%s+bg:SetAllPoints%(%)%s+local icon = btn:CreateTexture')
           and not src:find('square%-normal", true%)'), "link button background does not fill the button")
    -- shift-click on a recipe row: Share's link, or Share's loading line
    EXPECT(src:find('if IsModifiedClick%("CHATLINK"%) then%s+local chatLink = self:RecipeChatLink%(entry%)'),
           "row shift-click does not use Share's link")
    local row = TSF.listRows and TSF.listRows[1]
    local firstReal
    for idx, e in ipairs(st.recipes or {}) do if not e.isHeader then firstReal = idx; break end end
    EXPECT(row and firstReal, "no recipe row to click")
    local keepOff, keepMod, keepRCL = st.scrollOffset, IsModifiedClick, TSF.RecipeChatLink
    st.scrollOffset = firstReal - 1
    IsModifiedClick = function(k) return k == "CHATLINK" end
    TSF.RecipeChatLink = function() return nil end
    local before = st.selected
    st.selected = "nothing"
    PRINTS = {}
    row:GetScript("OnClick")(row)
    EXPECT(PRINTED("still loading; try again in a moment."), "no loading line on shift-click")
    EXPECT(st.selected == "nothing", "a loading shift-click selected the recipe")
    TSF.RecipeChatLink = keepRCL
    local n2 = 0
    for _, c in ipairs(CALLS) do if c == "ChatFrameUtil.InsertLink" then n2 = n2 + 1 end end
    row:GetScript("OnClick")(row)
    local n3 = 0
    for _, c in ipairs(CALLS) do if c == "ChatFrameUtil.InsertLink" then n3 = n3 + 1 end end
    -- the recipe's link, then the item's where the first was not taken (the
    -- auction house search box takes only items)
    local clicked = st.recipes[firstReal]
    local want = TSF:ItemChatLink(clicked) and TSF:ItemChatLink(clicked) ~= TSF:RecipeChatLink(clicked) and 2 or 1
    EXPECT(n3 - n2 == want, "shift-click tried " .. (n3 - n2) .. " links, want " .. want)
    -- the stub chat box takes nothing (no open chat box), so the click went
    -- on to select the recipe, as an unmodified click does
    EXPECT(st.selected == st.recipes[firstReal].name, "shift-click with no chat box did not select the recipe")
    IsModifiedClick, st.scrollOffset, st.selected = keepMod, keepOff, before
end
print("  PASS F72 profession link button: fixed bar, own live profession only, Blizzard's menu and click; row shift-click uses Share's link and loading line")

-- F73: drag to scale. Both windows have the grip; scales stay in 75-150%;
-- the top-left corner stays put; a drag scales by the farther of the two
-- directions and saves on release; right-click goes back to 100%; nothing
-- changes in combat; a saved scale is applied when the window is built, and
-- the Material Calculator follows the profession window.
do
    local UI, TSF, S = ProfBuddy.UI, ProfBuddy.TradeSkillFrame, ProfBuddy.db.settings
    EXPECT(UI.scaleGrip and TSF.scaleGrip, "a window has no scale grip")
    EXPECT(UI:ClampScale(0.5) == 0.75 and UI:ClampScale(2) == 1.5 and UI:ClampScale(1.234) == 1.23
           and UI:ClampScale(nil) == 1, "scale limits")
    local function fakeWindow(left, top, w, h)
        local f = CreateFrame("Frame", nil, UIParent)
        local st = { scale = 1, left = left, top = top }
        rawset(f, "GetScale", function() return st.scale end)
        rawset(f, "SetScale", function(_, v) st.scale = v end)
        rawset(f, "GetLeft", function() return st.left / st.scale end)
        rawset(f, "GetTop", function() return st.top / st.scale end)
        rawset(f, "GetWidth", function() return w end)
        rawset(f, "GetHeight", function() return h end)
        rawset(f, "SetPoint", function(_, p, rel, rp, x, y) st.point = { p, rp, x, y }; st.left, st.top = x * st.scale, y * st.scale end)
        return f, st
    end
    local keepW, keepH = rawget(UIParent, "GetWidth"), rawget(UIParent, "GetHeight")
    local screenW, screenH = 1920, 1080
    rawset(UIParent, "GetWidth", function() return screenW end)
    rawset(UIParent, "GetHeight", function() return screenH end)
    local follower = { SetScale = function(self, v) self.scale = v end }
    local win, st = fakeWindow(100, 500, 740, 540)
    EXPECT(UI:ApplyScale(win, 1.5, { follower }) and st.scale == 1.5 and follower.scale == 1.5, "scale not applied")
    EXPECT(st.point[1] == "TOPLEFT" and st.point[2] == "BOTTOMLEFT"
           and math.abs(st.left - 100) < 0.01 and math.abs(st.top - 500) < 0.01, "the top-left corner moved")
    local keepCombat = InCombatLockdown
    InCombatLockdown = function() return true end
    EXPECT(UI:ApplyScale(win, 1, { follower }) == false and st.scale == 1.5, "scaled in combat")
    InCombatLockdown = keepCombat

    -- a drag on a grip, then right-click
    local win2, st2 = fakeWindow(100, 500, 740, 540)
    local follower2 = { SetScale = function(self, v) self.scale = v end }
    S.testScale = nil
    local grip = UI:AddScaleGrip(win2, "testScale", { follower2 })
    rawset(UIParent, "GetEffectiveScale", function() return 1 end)
    -- pressed 7 px inside the corner, as on the grip: no change until it moves
    local cx, cy = 100 + 740 - 7, 500 - 540 + 7
    GetCursorPosition = function() return cx, cy end
    grip:GetScript("OnMouseDown")(grip, "LeftButton")
    grip:GetScript("OnUpdate")(grip)
    EXPECT(st2.scale == 1 and follower2.scale == nil, "a press without a move changed the size: " .. tostring(st2.scale))
    cx, cy = 100 + 733 * 1.2, 500 - 533 * 1.1
    grip:GetScript("OnUpdate")(grip)
    EXPECT(math.abs(st2.scale - 1.2) < 0.001 and follower2.scale == st2.scale, "drag scale " .. tostring(st2.scale))
    grip:GetScript("OnMouseUp")(grip)
    EXPECT(S.testScale == 1.2, "drag not saved: " .. tostring(S.testScale))
    -- a press and release without a move saves the size unchanged
    grip:GetScript("OnMouseDown")(grip, "LeftButton")
    grip:GetScript("OnUpdate")(grip)
    grip:GetScript("OnMouseUp")(grip)
    EXPECT(S.testScale == 1.2 and st2.scale == 1.2, "a click on the grip changed the size: " .. tostring(st2.scale))
    grip:GetScript("OnMouseDown")(grip, "LeftButton")
    cx, cy = 100 + 740 * 4, 500 - 540 * 4
    grip:GetScript("OnUpdate")(grip)
    grip:GetScript("OnMouseUp")(grip)
    EXPECT(S.testScale == 1.5, "drag past the limit saved " .. tostring(S.testScale))
    grip:GetScript("OnClick")(grip, "RightButton")
    EXPECT(st2.scale == 1 and S.testScale == 1, "right-click did not reset to 100%")
    InCombatLockdown = function() return true end
    grip:GetScript("OnMouseDown")(grip, "LeftButton")
    EXPECT(not grip:GetScript("OnUpdate"), "a drag started in combat")
    InCombatLockdown = keepCombat

    -- a saved scale applies when the window is built
    local win3, st3 = fakeWindow(100, 500, 740, 540)
    S.testScale = 1.3
    UI:AddScaleGrip(win3, "testScale")
    EXPECT(st3.scale == 1.3, "saved scale not applied at build: " .. tostring(st3.scale))
    -- built in combat: no scale then; it applies on the next open after combat
    local win4, st4 = fakeWindow(100, 500, 740, 540)
    InCombatLockdown = function() return true end
    UI:AddScaleGrip(win4, "testScale")
    EXPECT(st4.scale == 1, "scaled in combat at build")
    InCombatLockdown = keepCombat
    rawget(win4, "_h").OnShow(win4)
    EXPECT(st4.scale == 1.3, "saved scale not applied on the next open: " .. tostring(st4.scale))
    -- never bigger than the screen: 540 tall on a 768 tall screen stops at 1.42
    screenH = 768
    EXPECT(UI:FitScale(win, 1.5) == 1.42 and UI:FitScale(win, 1.2) == 1.2, "scale not capped to the screen")
    local win5, st5 = fakeWindow(100, 700, 740, 540)
    S.testScale = 1
    local grip5 = UI:AddScaleGrip(win5, "testScale")
    GetCursorPosition = function() return 100 + 733, 700 - 533 end
    grip5:GetScript("OnMouseDown")(grip5, "LeftButton")
    GetCursorPosition = function() return 100 + 733 * 1.5, 700 - 533 end   -- sideways
    grip5:GetScript("OnUpdate")(grip5)
    grip5:GetScript("OnMouseUp")(grip5)
    EXPECT(st5.scale == 1.42 and S.testScale == 1.42, "a sideways drag made the window taller than the screen: " .. tostring(st5.scale))
    S.testScale = 1.5
    rawget(win5, "_h").OnShow(win5)
    EXPECT(st5.scale == 1.42, "a saved scale bigger than the screen applied: " .. tostring(st5.scale))
    rawset(UIParent, "GetWidth", keepW); rawset(UIParent, "GetHeight", keepH)
    -- a dropdown list (UIParent's child) opens at the button and the window's
    -- size when the window is scaled
    local dd = TSF.sortDropdown
    local keepES = rawget(UIParent, "GetEffectiveScale")
    rawset(dd.btn, "GetEffectiveScale", function() return 1.5 end)
    rawset(UIParent, "GetEffectiveScale", function() return 1 end)
    rawset(dd.btn, "GetCenter", function() return 300, 400 end)
    rawset(dd.btn, "GetWidth", function() return 140 end)
    rawset(dd.btn, "GetRect", function() return 230, 390, 140, 20 end)
    local lp
    rawset(dd.listFrame, "SetPoint", function(_, ...) lp = { ... } end)
    rawset(dd.listFrame, "SetScale", function(self, v) rawset(self, "_scale", v) end)
    dd.btn:GetScript("OnClick")(dd.btn)
    EXPECT(rawget(dd.listFrame, "_scale") == 1.5 and lp and lp[4] == 230 and lp[5] == 390,
           "a dropdown list does not follow the window's scale")
    dd.listFrame:Hide()
    for _, k in ipairs({ "GetEffectiveScale", "GetCenter", "GetWidth", "GetRect" }) do rawset(dd.btn, k, nil) end
    rawset(dd.listFrame, "SetPoint", nil); rawset(dd.listFrame, "SetScale", nil)
    -- small menus take the size of the control they open from
    local menu, anchor = CreateFrame("Frame", nil, UIParent), CreateFrame("Button", nil, UIParent)
    rawset(anchor, "GetEffectiveScale", function() return 1.3 end)
    rawset(menu, "SetScale", function(self, v) rawset(self, "_scale", v) end)
    UI:MatchScale(menu, anchor)
    EXPECT(rawget(menu, "_scale") == 1.3, "a menu does not take its window's size")
    -- TradeSkillFrame: Share, and the enchant target menu (2.2.4)
    for file, n in pairs({ ["UI/TradeSkillFrame.lua"] = 2, ["UI/GuildPanel.lua"] = 1, ["UI/OrdersPanel.lua"] = 1,
                           ["UI/FriendsPanel.lua"] = 1, ["UI/MailHelper.lua"] = 1 }) do
        local fsrc = assert(io.open(PB_BASE .. "/" .. file)):read("*a"):gsub("\r\n", "\n")
        local _, c = fsrc:gsub("UI:MatchScale%(m, ", "")
        EXPECT(c == n, file .. ": a menu does not take its window's size")
    end
    rawset(UIParent, "GetEffectiveScale", keepES)
    -- Order History and Find a Crafter follow the main window's size
    local OP = ProfBuddy.OrdersPanel
    OP:BuildHistoryPanel(); OP:BuildFindPanel()
    local found = 0
    for _, fl in ipairs(UI.scaleFollowers) do
        if fl == OP.histFrame or fl == OP.findFrame then found = found + 1 end
    end
    EXPECT(found == 2, "Order History and Find a Crafter do not scale with the main window")
    rawset(UI.frame, "GetScale", function() return 1.3 end)
    for _, pf in ipairs({ OP.histFrame, OP.findFrame }) do
        rawset(pf, "SetScale", function(self, v) rawset(self, "_scale", v) end)
        pf:GetScript("OnShow")(pf)
        EXPECT(rawget(pf, "_scale") == 1.3, "a side panel opened at the wrong size")
        rawset(pf, "SetScale", nil)
    end
    rawset(UI.frame, "GetScale", nil)
    S.testScale = nil
    local src = assert(io.open(PB_BASE .. "/UI/TradeSkillFrame.lua")):read("*a"):gsub("\r\n", "\n")
    EXPECT(not src:find('targetName = "grey"', 1, true) and src:find('targetName = "gray"', 1, true),
           'the Skill-ups range still reads "to grey"')
    EXPECT(src:find('AddScaleGrip%(f, "professionWindowScale", { self%.calcPanel }%)'),
           "the Material Calculator does not follow the profession window's scale")
end
print("  PASS F73 drag to scale: both windows, 75-150%, top-left kept, drag and release save, a press alone keeps the size, right-click resets, not in combat, never bigger than the screen, dropdown lists, menus and side panels follow, applied at build")

-- F74: "Disenchants into" on item tooltips (Data/Forever/Disenchant.lua,
-- from VMaNGOS): the materials with count and chance, below Held by, on
-- every character; no "Requires Enchanting" line on Forever; nothing for an
-- item the data does not list; the Settings box turns it off.
do
    local D, TSF, S = ProfBuddy.Disenchant, ProfBuddy.TradeSkillFrame, ProfBuddy.db.settings
    EXPECT(D and D.source:find("^VMaNGOS db ") and D.groups and D.materials, "Forever disenchant data not loaded")
    for _, g in pairs(D.groups) do EXPECT(g.skill == nil, "a Forever group carries a skill") end
    local g = TSF:DisenchantGroup(821)
    EXPECT(g and g.loot[1][1] == 10940, "item 821 is not in the Strange Dust group")
    -- green off-hands and shields are armor: mostly dust, not essence
    for _, id in ipairs({ 15938, 6223 }) do
        local og = TSF:DisenchantGroup(id)
        local top = og and og.loot[1]
        for _, r in ipairs(og and og.loot or {}) do if r[2] > top[2] then top = r end end
        local dust = { [10940] = true, [11083] = true, [11137] = true, [11176] = true, [16204] = true }
        EXPECT(top and dust[top[1]] and top[2] >= 70, "item " .. id .. " does not disenchant mostly into dust")
    end
    -- items Forever changed use Forever's quality and level, marked estimate:
    -- blue on Forever gives a shard, level 46 gives Dream Dust
    for id, mat in pairs({ [6898] = 10978, [4125] = 11176 }) do
        local cg, est = TSF:DisenchantGroup(id)
        local top = cg and cg.loot[1]
        for _, r in ipairs(cg and cg.loot or {}) do if r[2] > top[2] then top = r end end
        EXPECT(top and top[1] == mat and est == true, "item " .. id .. " still uses its 1.12 quality or level")
    end
    -- a level 15 blue, below any blue the 1.12 database lists
    for _, id in ipairs({ 250482, 250620, 250621, 252424, 252425, 252426, 252427, 253885, 253887 }) do
        local cg, est = TSF:DisenchantGroup(id)
        EXPECT(cg and cg.loot[1][1] == 10978 and est == true, "level 15 blue " .. id .. " has no Small Glimmering Shard estimate")
    end
    -- items Forever cannot disenchant have no result: flagged, or no longer
    -- armor or a weapon
    for _, id in ipairs({ 12185, 18984, 18986, 19972, 20487, 20488, 21326, 23558, 23570 }) do
        EXPECT(TSF:DisenchantGroup(id) == nil, "item " .. id .. " can't be disenchanted but shows a result")
    end
    rawset(GameTooltip, "AddLine", nil); rawset(GameTooltip, "AddDoubleLine", nil); rawset(GameTooltip, "Show", nil)
    local lines = SHOW_ITEM_TOOLTIP(GameTooltip, 821)
    local head, dust
    for i, l in ipairs(lines) do
        if l == "Disenchants into (Classic data):" then head = i end
        if type(l) == "string" and l:find("Strange Dust 1-2 | 80%", 1, true) then dust = i end
    end
    EXPECT(head and dust and dust > head, "no disenchant section on item 821: " .. table.concat(lines, " / "))
    for _, l in ipairs(lines) do
        EXPECT(not tostring(l):find("Requires Enchanting", 1, true), "a skill line on Forever")
        EXPECT(not tostring(l):find("| estimate", 1, true), "a listed item says estimate")
    end
    -- an item the 1.12 database does not list, placed by Forever's own
    -- disenchant groups: the same section, marked estimate
    local estID, estGroup
    for _, eg in pairs(D.groups) do
        if eg.estimates and eg.estimates[1] then estID, estGroup = eg.estimates[1], eg; break end
    end
    EXPECT(estID, "no Forever estimates baked")
    for _, eg in pairs(D.groups) do
        for _, id in ipairs(eg.items) do EXPECT(id ~= estID, "an estimate is also listed") end
    end
    local g2, isEst = TSF:DisenchantGroup(estID)
    EXPECT(g2 == estGroup and isEst == true, "estimate not found as an estimate")
    lines = SHOW_ITEM_TOOLTIP(GameTooltip, estID)
    local estHead
    for _, l in ipairs(lines) do if l == "Disenchants into (Classic data): | estimate" then estHead = true end end
    EXPECT(estHead, "estimate item " .. estID .. ": " .. table.concat(lines, " / "))
    lines = SHOW_ITEM_TOOLTIP(GameTooltip, 2589)
    for _, l in ipairs(lines) do EXPECT(not tostring(l):find("Disenchants into", 1, true), "Linen Cloth disenchants") end
    S.tooltipShowDisenchant = false
    lines = SHOW_ITEM_TOOLTIP(GameTooltip, 821)
    for _, l in ipairs(lines) do EXPECT(not tostring(l):find("Disenchants into", 1, true), "the setting did not turn it off") end
    S.tooltipShowDisenchant = true
    local found
    TSF:OpenSettings("main")
    for _, cb in ipairs(TSF.settingsCheckboxes) do if cb.settingKey == "tooltipShowDisenchant" then found = cb end end
    EXPECT(found, "no Show disenchant results box in Settings")
end
print("  PASS F74 Disenchants into: materials, counts and chances on every character, no skill line on Forever, Forever estimates marked, other items skipped, Settings box")

-- F75: skill-up ranges at the trainer (UI/Trainer.lua). Blizzard's row
-- builder, loaded with the trainer window, gets the four colored numbers
-- after its Requires line for a recipe you have not learned; the row's
-- tooltip gets the labeled line with your tier marked; known recipes, a
-- weapon master, a profession rank and the setting off add nothing
do
    local TR, S = ProfBuddy.Trainer, ProfBuddy.db.settings
    EXPECT(TR and S.trainerShowRanges == true, "no Trainer module or the setting is not on by default")
    -- Blizzard_TrainerUI loads: its row builder sets the Requires line
    ClassTrainerFrame_InitServiceButton = function(button, elementData)
        local i = (elementData.data or elementData).skillIndex
        local _, rank = GetTrainerServiceSkillReq(i)
        button.subText:SetText(rank and rank > 0 and ("Requires: Leatherworking (" .. rank .. ")") or "")
    end
    FIRE("ADDON_LOADED", "Blizzard_TrainerUI")
    -- the row's Requires line is 240 wide; a character is 4 wide here
    local charW = 4
    local function row(i)
        local b = CreateFrame("Button", nil, UIParent)
        local fs = b:CreateFontString()
        rawset(fs, "GetWidth", function() return 240 end)
        rawset(fs, "GetUnboundedStringWidth", function(self)
            return #(self:GetText():gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) * charW
        end)
        rawset(b, "subText", fs)
        ClassTrainerFrame_InitServiceButton(b, { data = { skillIndex = i } })
        return fs:GetText()
    end
    local function index(name)
        for i = 1, GetNumTrainerServices() do if GetTrainerServiceInfo(i) == name then return i end end
    end
    TRAINER_FILTER.used = true
    TRAINER_OPEN(3008)                  -- Mak, Leatherworking
    local belt = index("Handstitched Leather Belt")
    -- yellow, green and grey inside Blizzard's parentheses, after its learn level
    EXPECT(row(belt) == "Requires: Leatherworking (25 |cffffff0055|r |cff00ff0070|r |cff80808085|r)",
           "row: " .. tostring(row(belt)))
    -- the row builder runs on every scroll: the numbers never double
    EXPECT(select(2, row(belt):gsub("|cffffff00", "")) == 1, "the numbers doubled")
    -- a learn level you are below: Blizzard's red stays on its number
    local redLine
    do
        local b = CreateFrame("Button", nil, UIParent)
        local fs = b:CreateFontString()
        rawset(fs, "GetWidth", function() return 240 end)
        rawset(fs, "GetUnboundedStringWidth", function() return 150 end)
        rawset(b, "subText", fs)
        fs:SetText("Requires: Leatherworking (|cffff202025|r)")
        ProfBuddy.Trainer:DecorateRow(b, { data = { skillIndex = belt } })
        redLine = fs:GetText()
    end
    EXPECT(redLine == "Requires: Leatherworking (|cffff202025|r |cffffff0055|r |cff00ff0070|r |cff80808085|r)",
           "red learn level: " .. tostring(redLine))
    -- a later requirement in parentheses is left alone: the numbers go
    -- inside the skill's own
    do
        local b = CreateFrame("Button", nil, UIParent)
        local fs = b:CreateFontString()
        rawset(fs, "GetWidth", function() return 240 end)
        rawset(fs, "GetUnboundedStringWidth", function() return 150 end)
        rawset(b, "subText", fs)
        fs:SetText("Requires: Leatherworking (25), Tanning (Expert)")
        ProfBuddy.Trainer:DecorateRow(b, { data = { skillIndex = belt } })
        EXPECT(fs:GetText() == "Requires: Leatherworking (25 |cffffff0055|r |cff00ff0070|r |cff80808085|r), Tanning (Expert)",
               "numbers outside the skill's parentheses: " .. tostring(fs:GetText()))
        -- and an earlier one too: the skill's "(" is found by its name
        fs:SetText("Requires: Level 20 (Rested), Leatherworking (25)")
        ProfBuddy.Trainer:DecorateRow(b, { data = { skillIndex = belt } })
        EXPECT(fs:GetText() == "Requires: Level 20 (Rested), Leatherworking (25 |cffffff0055|r |cff00ff0070|r |cff80808085|r)",
               "numbers not inside the skill's own parentheses: " .. tostring(fs:GetText()))
    end
    -- a line too wide for one line keeps Blizzard's text
    charW = 7
    EXPECT(row(belt) == "Requires: Leatherworking (25)", "a too-wide row was changed: " .. tostring(row(belt)))
    charW = 4
    EXPECT(row(index("Apprentice Leatherworking")) == "", "a profession rank got numbers")
    rawset(GameTooltip, "_lines", {})
    GameTooltip:SetTrainerService(belt)
    local tl = rawget(GameTooltip, "_lines")
    EXPECT(#tl == 1 and tl[1]:find("^Skill%-ups %(ProfessionBuddy%): |cffffffff>|r|cffff8000Orange: 25|r|cffffffff<|r  |cffffff00Yellow: 55|r"),
           "tooltip: " .. tostring(tl[1]))
    -- a recipe you already know: no numbers, no tooltip line
    local kept = TRAINERS[3008].services
    for _, sv in ipairs(kept) do if sv.name == "Handstitched Leather Belt" then sv.type = "used" end end
    TRAINER_CLOSE(); TRAINER_OPEN(3008)
    belt = index("Handstitched Leather Belt")
    EXPECT(row(belt) == "Requires: Leatherworking (25)", "a known recipe got numbers: " .. tostring(row(belt)))
    rawset(GameTooltip, "_lines", {})
    GameTooltip:SetTrainerService(belt)
    EXPECT(#rawget(GameTooltip, "_lines") == 0, "a known recipe got a tooltip line")
    for _, sv in ipairs(kept) do if sv.name == "Handstitched Leather Belt" then sv.type = "unavailable" end end
    -- the setting off: nothing
    S.trainerShowRanges = false
    TRAINER_CLOSE(); TRAINER_OPEN(3008)
    belt = index("Handstitched Leather Belt")
    EXPECT(row(belt) == "Requires: Leatherworking (25)", "numbers with the setting off")
    rawset(GameTooltip, "_lines", {})
    GameTooltip:SetTrainerService(belt)
    EXPECT(#rawget(GameTooltip, "_lines") == 0, "a tooltip line with the setting off")
    S.trainerShowRanges = true
    TRAINER_CLOSE()
    -- a weapon master: nothing
    TRAINER_OPEN(11869)
    rawset(GameTooltip, "_lines", {})
    GameTooltip:SetTrainerService(2)
    EXPECT(#rawget(GameTooltip, "_lines") == 0, "a weapon master got a tooltip line")
    TRAINER_CLOSE()
    TRAINER_FILTER.used = false
    rawset(GameTooltip, "_lines", nil)
    local found
    for _, cb in ipairs(ProfBuddy.TradeSkillFrame.settingsCheckboxes or {}) do
        if cb.settingKey == "trainerShowRanges" then found = cb end
    end
    EXPECT(found, "no Show skill-up ranges at trainers box in Settings")
end
print("  PASS F75 trainer ranges: colored numbers on unlearned recipe rows, no doubling, labeled tooltip line with your tier, nothing for known recipes, ranks, a weapon master or the setting off, Settings box")

-- F76: side panels never cover their window. The size limit leaves room
-- for the widest side panel; a panel opening with no room on the right
-- moves its window left (not in combat); a drag on the grip closes an open
-- dropdown list first
do
    local UI, TSF = ProfBuddy.UI, ProfBuddy.TradeSkillFrame
    local keepW, keepH = rawget(UIParent, "GetWidth"), rawget(UIParent, "GetHeight")
    rawset(UIParent, "GetWidth", function() return 1366 end)
    rawset(UIParent, "GetHeight", function() return 768 end)
    local st = { scale = 1.3, left = 600, top = 700 }
    local win = CreateFrame("Frame", nil, UIParent)
    rawset(win, "GetScale", function() return st.scale end)
    rawset(win, "SetScale", function(_, v) st.scale = v end)
    rawset(win, "GetLeft", function() return st.left / st.scale end)
    rawset(win, "GetTop", function() return st.top / st.scale end)
    rawset(win, "GetRight", function() return st.left / st.scale + 740 end)
    rawset(win, "GetWidth", function() return 740 end)
    rawset(win, "GetHeight", function() return 540 end)
    rawset(win, "SetPoint", function(_, p, rel, rp, x, y) st.left, st.top = x * st.scale, y * st.scale end)
    local panel = CreateFrame("Frame", nil, UIParent)
    rawset(panel, "GetWidth", function() return 280 end)
    rawset(panel, "GetScale", function() return st.scale end)
    rawset(panel, "SetScale", function() end)
    -- 740 wide plus a 280 wide panel on a 1366 wide screen: 1.33, not 1.42
    EXPECT(UI:FitScale(win, 1.5) == 1.42 and UI:FitScale(win, 1.5, { panel }) == 1.33,
           "the size limit leaves no room for the side panel: " .. tostring(UI:FitScale(win, 1.5, { panel })))
    -- the panel opens past the screen's right edge: the window moves left by the overflow
    UI:MakeRoomBeside(win, panel)
    EXPECT(math.abs(st.left - (600 - ((600 / 1.3 + 744) * 1.3 + 280 * 1.3 - 1366))) < 0.01 and math.abs(st.top - 700) < 0.01,
           "window not moved left for the panel: " .. tostring(st.left))
    -- room already: it stays
    local was = st.left
    UI:MakeRoomBeside(win, panel)
    EXPECT(math.abs(st.left - was) < 0.01, "a window with room moved")
    -- never past the screen's left edge, and never in combat
    st.left = 1000
    local keepCombat = InCombatLockdown
    InCombatLockdown = function() return true end
    UI:MakeRoomBeside(win, panel)
    EXPECT(st.left == 1000, "a window moved in combat")
    InCombatLockdown = keepCombat
    st.scale = 1.5; st.left = 200
    rawset(UIParent, "GetWidth", function() return 1000 end)
    UI:MakeRoomBeside(win, panel)
    EXPECT(st.left == 0, "a window moved past the screen's left edge: " .. tostring(st.left))
    rawset(UIParent, "GetWidth", function() return 1366 end)
    -- a scale change with the panel open makes room the same way
    st.scale, st.left = 1, 600
    rawset(panel, "IsShown", function() return true end)
    UI:ApplyScale(win, 1.33, { panel })
    EXPECT(st.scale == 1.33 and st.left < 600, "a scale change with the panel open left it covering the window")
    rawset(UIParent, "GetWidth", keepW); rawset(UIParent, "GetHeight", keepH)
    -- the Material Calculator, Order History and Find a Crafter make room when they open
    local calls = {}
    local keepMR = UI.MakeRoomBeside
    UI.MakeRoomBeside = function(_, f, p) calls[#calls + 1] = { f, p } end
    local calc = TSF.calcPanel
    calc:GetScript("OnShow")(calc)
    local OP = ProfBuddy.OrdersPanel
    OP.histFrame:GetScript("OnShow")(OP.histFrame)
    OP.findFrame:GetScript("OnShow")(OP.findFrame)
    UI.MakeRoomBeside = keepMR
    EXPECT(#calls == 3 and calls[1][1] == TSF.frame and calls[1][2] == calc
           and calls[2][1] == UI.frame and calls[2][2] == OP.histFrame
           and calls[3][1] == UI.frame and calls[3][2] == OP.findFrame, "a side panel does not make room when it opens")
    -- a drag on the grip closes an open dropdown list
    local dd = TSF.sortDropdown
    dd.listFrame:Show()
    TSF.scaleGrip:GetScript("OnMouseDown")(TSF.scaleGrip, "LeftButton")
    TSF.scaleGrip:GetScript("OnMouseUp")(TSF.scaleGrip)
    EXPECT(not dd.listFrame:IsShown(), "a grip drag left a dropdown list open")

    -- dragging: while a side panel is open, the window's clamp area reaches
    -- past its right edge by the panel and the gap, so both stop at the
    -- screen edge; back to the window alone when the panel hides; not in
    -- combat; a drag's end makes room as a panel opening does
    local win2 = CreateFrame("Frame", nil, UIParent)
    local clamp
    rawset(win2, "SetClampRectInsets", function(_, l, r, t, b) clamp = { l, r, t, b } end)
    local p1, p2 = CreateFrame("Frame", nil, UIParent), CreateFrame("Frame", nil, UIParent)
    rawset(p1, "GetWidth", function() return 280 end)
    rawset(p2, "GetWidth", function() return 360 end)
    p1:Show(); p2:Hide()
    UI:UpdateSideClamp(win2, { p1, p2 })
    EXPECT(clamp and clamp[1] == 0 and clamp[2] == 284 and clamp[3] == 0 and clamp[4] == 0,
           "the clamp area does not cover the open panel: " .. tostring(clamp and clamp[2]))
    p2:Show()
    UI:UpdateSideClamp(win2, { p1, p2 })
    EXPECT(clamp[2] == 364, "the clamp area does not cover the widest open panel")
    UI:UpdateSideClamp(win2, { p1, p2 }, p2)
    EXPECT(clamp[2] == 284, "a panel being hidden still counted")
    p1:Hide(); p2:Hide()
    UI:UpdateSideClamp(win2, { p1, p2 })
    EXPECT(clamp[2] == 0, "the clamp area did not go back to the window")
    p1:Show()
    InCombatLockdown = function() return true end
    UI:UpdateSideClamp(win2, { p1 })
    InCombatLockdown = keepCombat
    EXPECT(clamp[2] == 0, "the clamp area changed in combat")
    local stopped, roomFor = false, {}
    rawset(win2, "StopMovingOrSizing", function() stopped = true end)
    local keepMR2 = UI.MakeRoomBeside
    UI.MakeRoomBeside = function(_, f, panel) roomFor[#roomFor + 1] = panel end
    p2:Hide()
    UI:AfterDrag(win2, { p1, p2 })
    UI.MakeRoomBeside = keepMR2
    EXPECT(stopped and #roomFor == 1 and roomFor[1] == p1, "a drag's end did not make room for the open panel")
    p1:Hide()
    -- Order History or Find a Crafter closing stops counting, even while it
    -- still reads as shown
    do
        local OP = ProfBuddy.OrdersPanel
        local mainClamp
        rawset(UI.frame, "SetClampRectInsets", function(_, l, r) mainClamp = r end)
        for _, h in ipairs({ OP.histFrame, OP.findFrame }) do
            rawset(h, "GetWidth", function() return 300 end)
            rawset(h, "_shown", true)
            h:GetScript("OnShow")(h)
            EXPECT(mainClamp == 304, "a side panel opening did not set the clamp area: " .. tostring(mainClamp))
            rawget(h, "_h").OnHide(h)
            EXPECT(mainClamp == 0, "a side panel closing still counted: " .. tostring(mainClamp))
            rawset(h, "_shown", false)
            rawset(h, "GetWidth", nil)
        end
        rawset(UI.frame, "SetClampRectInsets", nil)
    end
    -- both windows use it: drag stops and the panels' show and hide
    local tsrc = assert(io.open(PB_BASE .. "/UI/TradeSkillFrame.lua")):read("*a"):gsub("\r\n", "\n")
    local msrc = assert(io.open(PB_BASE .. "/UI/Main.lua")):read("*a"):gsub("\r\n", "\n")
    local osrc = assert(io.open(PB_BASE .. "/UI/OrdersPanel.lua")):read("*a"):gsub("\r\n", "\n")
    EXPECT(tsrc:find("addon.UI:AfterDrag(fr, { self.calcPanel })", 1, true)
           and msrc:find("UI:AfterDrag(fr, UI.scaleFollowers)", 1, true), "a window's drag does not end with AfterDrag")
    -- the calculator's show and hide, and its Price columns widening it (2.1.0)
    EXPECT(select(2, tsrc:gsub("UpdateSideClamp%(self%.frame", "")) == 3
           and select(2, osrc:gsub("UpdateSideClamp%(addon%.UI%.frame", "")) == 4,
           "a side panel's show or hide does not update the clamp area")
end
print("  PASS F76 side panels: the size limit leaves room for the widest, opening one moves the window left by the overflow (not past the edge, not in combat), a scale change does the same, a grip drag closes dropdown lists; dragging stops window and panel at the edge together")

-- F77: a click on another player's profession link (2.3.1). The game goes
-- first: a book it opens prints nothing, and PB steps in only when none
-- opened in PL.OPEN_WAIT seconds, with m4ru's approved lines. A book that
-- opens late ends the wait for a reply; a double click is one question; an
-- open book of somebody else, or another profession, is not the one clicked
do
    local PL, C, S = ProfBuddy.ProfessionLink, ProfBuddy.Comm, ProfBuddy.db
    EXPECT(PL, "no ProfessionLink module")
    local LINK = "trade:Player-6926-001E5723:2108:165"
    local keep = {
        IsInGuild = IsInGuild, GetNumGuildMembers = GetNumGuildMembers, GetGuildRosterInfo = GetGuildRosterInfo,
        GetPlayerInfoByGUID = rawget(_G, "GetPlayerInfoByGUID"), IsInGroup = IsInGroup,
        GetNumSubgroupMembers = GetNumSubgroupMembers, UnitGUID = UnitGUID, GetUnitName = GetUnitName,
        IsModifiedClick = IsModifiedClick,
    }
    local roster = { "Bran Underhill", "Noodle Stand" }
    IsInGuild = function() return true end
    GetNumGuildMembers = function() return #roster end
    GetGuildRosterInfo = function(i) return roster[i], "Member", 1, 20, nil, nil, nil, nil, true end
    C._guildSet = nil
    local infoName = "Bran Underhill"
    GetPlayerInfoByGUID = function(g) if g == "Player-6926-001E5723" then return "Warrior", "WARRIOR", "Orc", "Orc", 2, infoName, "" end end
    local opened, asked = {}, {}
    local keepOpen, keepReq = PL.Open, C.RequestGuildSync
    PL.Open = function(_, key, prof) opened[#opened + 1] = key .. "|" .. prof end
    C.RequestGuildSync = function(_, key) asked[#asked + 1] = key end
    local BRAN = ProfBuddy:NormKey("Bran Underhill")
    S.characters[BRAN] = nil
    local keepTimer, keepLinked, keepLine, keepName = C_Timer.After, ProfBuddy.Source.IsLinked, ProfBuddy.Source.GetOpenSkillLine, ProfBuddy.Source.LinkedName
    local keepTime, clock, timers = GetTime, 5000, {}
    GetTime = function() return clock end
    C_Timer.After = function(d, fn) timers[#timers + 1] = { at = clock + d, fn = fn } end
    local function pass(secs)
        clock = clock + secs
        local due = {}
        for n = #timers, 1, -1 do if timers[n].at <= clock then table.insert(due, 1, table.remove(timers, n)) end end
        for _, t in ipairs(due) do t.fn() end
    end
    -- the game's side: whose book is open, and the event it fires
    local book
    local Src = ProfBuddy.Source
    Src.IsLinked = function() return book ~= nil end
    Src.LinkedName = function() return book and book.who end
    Src.GetOpenSkillLine = function() if book then return book.prof, 300, 300 end end
    local function gameOpens(who, prof)
        book = { who = who, prof = prof }
        FIRE("TRADE_SKILL_SHOW"); FIRE("TRADE_SKILL_LIST_UPDATE")
    end
    local function raw(link, button) PRINTS = {}; SetItemRef(link, "[Leatherworking]", button or "LeftButton") end
    -- a click the game does nothing with
    local function click(link, button) book = nil; raw(link, button); pass(PL.OPEN_WAIT) end
    local function quiet(what) EXPECT(#PRINTS == 0, what .. " printed: " .. tostring(PRINTS[1])) end
    local heard = {}
    local keepHeard = C.HasHeardFrom
    C.HasHeardFrom = function(self, key) if heard[key] ~= nil then return heard[key] end return keepHeard(self, key) end
    heard[BRAN] = true

    -- a guildmate with no stored recipes: PB asks, then opens when they arrive, once
    click(LINK)
    EXPECT(#asked == 1 and asked[1] == BRAN and #opened == 0, "a guildmate's link did not ask for recipes")
    EXPECT(#PRINTS == 1 and PRINTED("The game didn't open Bran Underhill's Leatherworking. Asking their ProfessionBuddy for it."), "no asked line")
    S.characters[BRAN] = { isRemote = true, professions = { Leatherworking = { skillLevel = 50, maxSkill = 75,
        recipes = { ["Light Armor Kit"] = true } } } }
    C:NotifyUIRefresh()
    C:NotifyUIRefresh()
    EXPECT(#opened == 1 and opened[1] == BRAN .. "|Leatherworking", "the reply did not open the profession once: " .. #opened)
    -- stored recipes: opens at once, and still asks for fresh ones
    opened, asked = {}, {}
    click(LINK)
    EXPECT(#opened == 1 and #asked == 1, "stored recipes did not open at once")
    EXPECT(#PRINTS == 1 and PRINTED("Showing ProfessionBuddy's saved copy of Bran Underhill's Leatherworking, because the game didn't open the link."), "no saved copy line")

    -- the game opens the book: nothing printed, asked or opened by PB
    local function opens(what, who, late)
        opened, asked, book = {}, {}, nil
        raw(LINK)
        pass(late or 0.4)
        quiet(what .. ", while waiting")
        gameOpens(who, "Leatherworking")
        pass(PL.OPEN_WAIT); pass(40)
        quiet(what)
        EXPECT(#opened == 0 and #asked == 0, what .. ": PB stepped in")
    end
    opens("the game's book", "Bran Underhill")
    opens("the game's book with no name", nil)
    opens("a book at the end of the wait", "Bran Underhill", PL.OPEN_WAIT - 0.1)
    -- the same book open already: the click is answered at once
    raw(LINK); pass(PL.OPEN_WAIT)
    quiet("a click on the open book's own link")
    -- the game opened it before PB's hook ran
    book = nil; raw("item:1"); pass(10)
    gameOpens(nil, "Leatherworking"); raw(LINK); pass(PL.OPEN_WAIT)
    quiet("a book opened inside the click")
    -- somebody else's book, or another profession, is not this one
    opened = {}
    book = { who = "Lucido Hoofdini", prof = "Leatherworking" }
    raw(LINK); pass(PL.OPEN_WAIT)
    EXPECT(#opened == 1 and PRINTED("saved copy"), "somebody else's open book counted")
    opened = {}
    book = { who = "Bran Underhill", prof = "Cooking" }
    raw(LINK); pass(PL.OPEN_WAIT)
    EXPECT(#opened == 1 and PRINTED("saved copy"), "another profession's open book counted")
    opened = {}
    book = { prof = "Leatherworking" }
    pass(10); raw(LINK); pass(PL.OPEN_WAIT)
    EXPECT(#opened == 1, "a nameless book open before the click counted")
    -- a double click is one question
    opened, asked, book = {}, {}, nil
    raw(LINK); pass(0.2); SetItemRef(LINK, "[Leatherworking]", "LeftButton"); pass(PL.OPEN_WAIT); pass(PL.OPEN_WAIT)
    EXPECT(#opened == 1 and #PRINTS == 1, "a double click answered " .. #PRINTS .. " times")
    -- and a later click asks again
    click(LINK)
    EXPECT(#PRINTS == 1, "a second click later said nothing")
    -- a first name alone (WoW: Forever's GetPlayerInfoByGUID) matches the one guildmate with it
    infoName = "Bran"
    opened = {}
    click(LINK)
    EXPECT(#opened == 1 and opened[1] == BRAN .. "|Leatherworking", "a first name did not match the guildmate")
    -- two guildmates with that first name: PB does not guess
    roster[3] = "Bran Otherfamily"; C._guildSet = nil
    opened = {}
    click(LINK)
    EXPECT(#opened == 0 and PRINTED("The game didn't open that profession link, and ProfessionBuddy couldn't tell whose it is."), "an ambiguous first name opened something")
    gameOpens("Bran Underhill", "Leatherworking"); book = nil
    raw(LINK); gameOpens("Bran Underhill", "Leatherworking"); pass(PL.OPEN_WAIT)
    quiet("a book whose poster PB can't name")
    roster[3] = nil; C._guildSet = nil
    infoName = "Bran Underhill"
    -- nobody answers: one line after the wait
    S.characters[BRAN] = nil
    click(LINK)
    PRINTS = {}
    pass(40)
    EXPECT(#PRINTS == 1 and PRINTED("Bran Underhill's ProfessionBuddy didn't answer, so it can't show their Leatherworking. They may be offline."), "no line when nobody answers")
    -- asked, then the game's book opens late: no line, and the reply does not
    -- open PB's copy over it
    opened = {}
    click(LINK)
    PRINTS = {}
    gameOpens("Bran Underhill", "Leatherworking")
    S.characters[BRAN] = { isRemote = true, professions = { Leatherworking = { recipes = { ["Light Armor Kit"] = true } } } }
    C:NotifyUIRefresh()
    pass(40)
    quiet("a late book")
    -- PB's own doing only: the client's late book leaves a Guild tab wait alone
    EXPECT(#opened == 0, "a reply opened PB's copy over the game's late book")
    S.characters[BRAN] = nil
    -- a guildmate whose PB was never heard from: said at once, nothing asked
    heard[BRAN], asked = false, {}
    click(LINK)
    EXPECT(#PRINTS == 1 and #asked == 0 and PRINTED("The game didn't open Bran Underhill's Leatherworking, and ProfessionBuddy hasn't heard from them, so it can't show it either."), "no never-heard line")
    pass(40)
    EXPECT(#PRINTS == 1, "a second line after never heard")
    heard[BRAN] = nil
    EXPECT(not C:HasHeardFrom(BRAN), "heard from somebody with no record")
    C._lastHeard = C._lastHeard or {}
    C._lastHeard[BRAN] = time()
    EXPECT(C:HasHeardFrom(BRAN), "a message this session does not count as heard")
    C._lastHeard[BRAN] = nil
    S.characters[BRAN] = { isRemote = true, professions = {} }
    EXPECT(C:HasHeardFrom(BRAN), "a stored record does not count as heard")
    S.characters[BRAN] = nil
    -- a stranger: no request, and PB says who it opens links for
    roster = { "Noodle Stand" }; C._guildSet = nil
    opened, asked = {}, {}
    click(LINK)
    EXPECT(#asked == 0 and #opened == 0 and #PRINTS == 1 and PRINTED("The game didn't open Bran Underhill's Leatherworking. ProfessionBuddy can only help with your guild, group, and ProfessionBuddy friends."),
           "a stranger's link was requested or opened")
    opens("a stranger's book", "Bran Underhill")
    -- a group member, found by their unit's GUID
    heard[ProfBuddy:NormKey("Sushi Cats")] = true
    IsInGroup = function() return true end
    GetNumSubgroupMembers = function() return 1 end
    local ownGUID = "Player-1-00000001"
    UnitGUID = function(u) if u == "party1" then return "Player-6926-001E5723" end return ownGUID end
    GetUnitName = function(u) if u == "party1" then return "Sushi Cats" end return "Me" end
    GetPlayerInfoByGUID = function() return nil end
    click(LINK)
    EXPECT(#asked == 1 and asked[1] == ProfBuddy:NormKey("Sushi Cats"), "a group member's link was not asked for: " .. tostring(asked[1]))
    -- your own link, a modified click, a right click, other links and
    -- unknown skill lines: nothing (the poster is still a group member here,
    -- so each one would ask if it got through)
    local function nothing(what)
        asked = {}
        click(LINK)
        EXPECT(#asked == 1, "the group member's link stopped asking before: " .. what)
        asked = {}
    end
    nothing("own link")
    ownGUID = "Player-6926-001E5723"
    click(LINK)
    ownGUID = "Player-1-00000001"
    EXPECT(#asked == 0, "your own link asked for recipes")
    nothing("modified click")
    IsModifiedClick = function() return true end
    click(LINK)
    IsModifiedClick = keep.IsModifiedClick
    EXPECT(#asked == 0, "a modified click asked for recipes")
    nothing("right click")
    click(LINK, "RightButton")
    EXPECT(#asked == 0, "a right click asked for recipes")
    click("item:2318::::::::")
    click("trade:Player-6926-001E5723:2108:999")
    EXPECT(#asked == 0, "another link or an unknown skill line asked for recipes")
    -- the link button's tooltip says who can open it
    local src = assert(io.open(PB_BASE .. "/UI/TradeSkillFrame.lua")):read("*a"):gsub("\r\n", "\n")
    EXPECT(src:find("If the game can't open it, guildmates, group members, and ProfessionBuddy friends who run ProfessionBuddy still can.", 1, true),
           "the link button's tooltip does not say who can open it")
    PL.Open, C.RequestGuildSync, C.HasHeardFrom = keepOpen, keepReq, keepHeard
    C_Timer.After, GetTime = keepTimer, keepTime
    Src.IsLinked, Src.GetOpenSkillLine, Src.LinkedName = keepLinked, keepLine, keepName
    PL._click, PL._shownAt, ProfBuddy.GuildPanel._pending = nil, nil, nil
    for k, v in pairs(keep) do _G[k] = v end
    C._guildSet = nil
    S.characters[BRAN] = nil
    PRINTS = {}
end
print("  PASS F77 profession links: the game's book prints nothing (named or not, late, already open, inside the click); when it doesn't open, the saved copy, asking, no answer, never heard from, not in your circle and unknown poster lines; a late book ends the wait; a double click is one; strangers' books, group members, your own link, modified and right clicks, other links")

-- F77b: a linked book in PB's window (2.3.1): whose it is on the skill bar,
-- and Missing, From Trainer and Learnable now count what the crafter lacks,
-- not what you do; your own book is as before
do
    local T, st, RDB, DS = C_TradeSkillUI, TSF.state, ProfBuddy.RecipeDB, ProfBuddy.DataStore
    local keepIs, keepLinked, keepAll, keepLearn = T.IsTradeSkillLinked, TS.linked, st.allRecipes, ProfBuddy.db.settings.foreverLearnAsYouGo
    local keepProf, keepSkill, keepView, keepName = st.profName, st.skillLevel, st._viewCharKey, st._linkedName
    local keepL, keepStatic = st._isLinkedView, st._isStaticView
    local KN = ProfBuddy.Knowledge
    local keepLAYG = KN.LearnAsYouGo
    KN.LearnAsYouGo = function() return false end
    T.IsTradeSkillLinked = function() return true, "Lucido Hoofdini" end
    local S = ProfBuddy.Source
    EXPECT(S:IsLinked(false) and S:LinkedName(false) == "Lucido Hoofdini", "the crafter's name was not read")
    T.IsTradeSkillLinked = function() return true end
    EXPECT(S:LinkedName(false) == nil, "a name from nowhere")
    T.IsTradeSkillLinked = function() return false, "Lucido Hoofdini" end
    EXPECT(S:LinkedName(false) == nil, "a name for your own book")
    T.IsTradeSkillLinked = function() return true, "" end
    EXPECT(S:LinkedName(false) == nil, "an empty name")

    local static, total, trainerAll = RDB.data.Leatherworking, 0, 0
    local known, k = {}, 0
    for name, info in pairs(static) do
        total = total + 1
        if k < 113 and info.spellID then
            k = k + 1
            -- by spell ID alone, as on a client in another language
            known[k % 2 == 0 and name or ("Anderer Name " .. k)] = { spellID = info.spellID }
        end
    end
    EXPECT(k == 113 and total > 113, "not enough Leatherworking recipes")
    st.profName, st._viewCharKey, st._isStaticView = "Leatherworking", nil, false
    st._isLinkedView, st._linkedName, st.allRecipes, st.skillLevel = true, "Lucido Hoofdini", known, 300
    local unknown, n = TSF:GetUnknownForView(), 0
    local taken = {}
    for _, r in pairs(known) do taken[r.spellID] = true end
    for name, info in pairs(unknown) do
        n = n + 1
        EXPECT(not taken[info.spellID], name .. " is known by the crafter and listed missing")
    end
    EXPECT(n == total - 113, "missing " .. n .. ", want " .. (total - 113))
    TSF:UpdateBottomBar()
    EXPECT(TSF.summaryText:GetText():find("Known: 113|r", 1, true) and TSF.summaryText:GetText():find("Missing: " .. n .. "|r", 1, true),
           "the bottom bar: " .. TSF.summaryText:GetText())
    TSF:UpdateSkillBar()
    EXPECT(TSF.skillBarText:GetText():find("Lucido Hoofdini|r: ", 1, true), "no crafter on the skill bar: " .. TSF.skillBarText:GetText())
    st._linkedName = nil
    TSF:UpdateSkillBar()
    EXPECT(not TSF.skillBarText:GetText():find("|r: ", 1, true), "a linked book with no name shows one")
    -- your own book: no name, your own missing recipes
    st._isLinkedView, st._linkedName = false, "Lucido Hoofdini"
    TSF:UpdateSkillBar()
    EXPECT(not TSF.skillBarText:GetText():find("Lucido", 1, true), "a crafter's name on your own book")
    local mine, m, want = TSF:GetUnknownForView(), 0, 0
    for _ in pairs(mine) do m = m + 1 end
    for _ in pairs(RDB:GetUnknownRecipes(ProfBuddy:PlayerKey(), "Leatherworking")) do want = want + 1 end
    EXPECT(m == want and m ~= n, "your own book counts " .. m .. ", want " .. want)
    KN.LearnAsYouGo = keepLAYG
    T.IsTradeSkillLinked, TS.linked, st.allRecipes = keepIs, keepLinked, keepAll
    st.profName, st.skillLevel, st._viewCharKey, st._linkedName = keepProf, keepSkill, keepView, keepName
    st._isLinkedView, st._isStaticView = keepL, keepStatic
    TSF:UpdateSkillBar()
end
print("  PASS F77b a linked book: the crafter's name on the skill bar, none when the game gives none or the book is yours; Missing and the bottom bar count the crafter's recipes, by spell ID; your own book as before")

-- F78: a test build's label in the login line ("v2.0.2 (TEST-g)"), set
-- only in a test zip's Core.lua; plain otherwise
do
    local PB = ProfBuddy
    EXPECT(PB.BUILD == nil, "the repo's Core.lua sets addon.BUILD")
    EXPECT(PB:LoadedLine() == "|cff00ccffProfessionBuddy|r v" .. PB.version .. " loaded. Type /pb or /profbuddy.",
           "plain login line: " .. PB:LoadedLine())
    PB.BUILD = "TEST-g"
    EXPECT(PB:LoadedLine() == "|cff00ccffProfessionBuddy|r v" .. PB.version .. " (TEST-g) loaded. Type /pb or /profbuddy.",
           "labeled login line: " .. PB:LoadedLine())
    PB.BUILD = nil
end
print("  PASS F78 login line: plain in the repo, the test label when a test zip sets addon.BUILD")

-- F79: prices (Prices.lua, 2.1.0). Handstitched Leather Cloak: 2 Light
-- Leather (crafted from 3 Ruined Leather Scraps with a known recipe) and 1
-- Coarse Thread (a vendor sells it, 10c in the baked table).
do
    local PB = ProfBuddy
    local P, S = PB.Prices, PB.db.settings
    local TSF = PB.TradeSkillFrame
    local function plain(t)
        return ((t or ""):gsub("|T[^|]*|t", function(icon)
            return icon:find("GoldIcon") and "g" or icon:find("SilverIcon") and "s" or "c"
        end):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    end
    EXPECT(S.showPrices == true and S.priceAuctionator == true and S.priceTSM == true
           and S.priceTSMSource == "DBMarket" and S.priceStaleDays == 7 and S.priceIntermediates == "both",
           "price settings defaults")
    for _, toc in ipairs({ "ProfessionBuddy_Forever.toc", "ProfessionBuddy_Mainline.toc" }) do
        local src = assert(io.open(PB_BASE .. "/" .. toc)):read("*a"):gsub("\r\n", "\n")
        -- 2.2.2 TEST-e: the rarity table for Sort: Rarity, Forever's own
        EXPECT(src:find("\nData/Forever/Rarity.lua", 1, true) and not src:find("\nData/Rarity.lua", 1, true),
               toc .. ": Forever rarity table")
        EXPECT(src:find("## OptionalDeps: Auctionator, TradeSkillMaster", 1, true)
               and src:find("\nData/Forever/VendorPrices.lua", 1, true) and src:find("\nPrices.lua", 1, true)
               and not src:find("\nData/VendorPrices.lua", 1, true), toc .. ": prices files or OptionalDeps")
    end
    EXPECT(PB.VendorPrices[2320] == 10 and PB.VendorPrices[2321] == 100 and PB.VendorPrices[2318] == nil,
           "baked Forever vendor prices")
    EXPECT(plain(P:Money(12345)) == "1g 23s 45c" and plain(P:Money(5)) == "5c" and plain(P:Money(0)) == "0c"
           and plain(P:Money(12345, true)) == "1g 23s" and plain(P:Money(12399, true)) == "1g 24s"
           and plain(P:SignedMoney(-150)) == "-1s 50c" and plain(P:SignedMoney(85)) == "+85c", "money text")

    C_TradeSkillUI.OpenTradeSkill(165)
    TS_LIST_READY()
    FLUSH()
    TSF.state.showTab, TSF.state.searchText = "known", ""
    TSF:RefreshRecipeList()
    local function detail(name)
        TSF.state.selected = name
        TSF:RefreshDetailPanel()
        return TSF.detPrice:IsShown() and plain(TSF.detPrice:GetText()) or nil, TSF.detPriceHover.result
    end
    local cloak = "Handstitched Leather Cloak"

    -- F21's Test Vendor sells Light Leather (55c, unlimited), so PB has
    -- recorded it as a vendor price already
    EXPECT(PB.db.prices.vendor[2318].p == 55, "F21's vendor Light Leather not recorded")
    P:ClearRecorded()
    -- neither Auctionator nor TSM, nothing recorded: the thread from the
    -- baked table, the leather has no price
    local line, r = detail(cloak)
    EXPECT(line == "Cost: 10c+ (1 material has no price)", "no auction prices: " .. tostring(line))
    EXPECT(r.missing == 1 and r.missingNames[1] == "Light Leather" and r.profit == nil, "missing material named")

    -- Auctionator: leather 50c (2 days old), scraps 10c, the cloak 3s (10
    -- days old, past the 7-day limit). Crafting the leather (3 x 10c) is
    -- cheaper than buying it. Profit = 3s less 5%, less 70c.
    local AUC = { [2318] = 50, [2934] = 10, [7276] = 300, [2320] = 25 }
    local AGE = { [2318] = 2, [7276] = 10 }
    local calls = {}
    Auctionator = { API = { v1 = {
        GetAuctionPriceByItemID = function(caller, id) calls[#calls + 1] = caller; return AUC[id] end,
        GetAuctionAgeByItemID = function(caller, id) return AGE[id] end,
    } } }
    line, r = detail(cloak)
    EXPECT(line == "Cost: 70c   Auction: 3s   Profit: +2s 15c (307% ROI)", "Auctionator: " .. tostring(line))
    EXPECT(TSF.detPrice:GetText():find("|cff808080" .. P:Money(300) .. "|r", 1, true), "an old sale price is not gray")
    EXPECT(calls[1] == "ProfessionBuddy", "Auctionator called without PB's name")
    local leather = r.parts[1].price
    EXPECT(leather.buy == 50 and leather.buySource == "Auctionator" and leather.craft == 30 and leather.used == "craft"
           and leather.unit == 30, "Light Leather buy 50 / craft 30")
    -- a vendor material is never priced above the vendor (25c at auction, 10c vendor)
    local thread = r.parts[2].price
    EXPECT(thread.unit == 10 and thread.buySource == "vendor", "Coarse Thread above the vendor price")
    AUC[2320] = 5
    EXPECT(P:MaterialPrice(2320).unit == 5, "an auction price below the vendor's lost")
    AUC[2320] = 25
    -- the tooltip: both prices for the crafted leather, the cheaper bright;
    -- "Cheaper price only" shows the one used
    local lines = {}
    local tt = { AddLine = function(_, t) lines[#lines + 1] = plain(t) end,
                 AddDoubleLine = function(_, a, b) lines[#lines + 1] = plain(a) .. " = " .. plain(b) end }
    P:FillTooltip(tt, r)
    local tip = table.concat(lines, "\n")
    EXPECT(tip:find("2 x Light Leather = buy 1s (Auctionator, 2 days old)  craft 60c", 1, true)
           and tip:find("1 x Coarse Thread = 10c (vendor)", 1, true)
           and tip:find("Sells at auction = 3s (Auctionator, 10 days old)", 1, true)
           and tip:find("Profit = +2s 15c", 1, true)
           and tip:find("Auction price less the 5% auction house cut, less the cost.", 1, true), "price tooltip:\n" .. tip)
    lines = {}
    P:FillTooltip({ AddLine = function(_, t) lines[#lines + 1] = t end,
                    AddDoubleLine = function(_, a, b) lines[#lines + 1] = a .. " = " .. b end }, r)
    -- the unused price is tan, not gray: gray only means an old price
    EXPECT(table.concat(lines, "\n"):find(P.TAN .. "buy " .. P:Money(100), 1, true)
           and table.concat(lines, "\n"):find("|cffffffffcraft " .. P:Money(60), 1, true), "the cheaper is not the bright one")
    S.priceIntermediates = "cheaper"
    lines = {}
    P:FillTooltip(tt, r)
    EXPECT(table.concat(lines, "\n"):find("2 x Light Leather = craft 60c", 1, true), "cheaper only:\n" .. table.concat(lines, "\n"))
    S.priceIntermediates = "both"

    -- TSM when Auctionator is switched off: the typed price source, i:<id>
    local asked = {}
    TSM_API = { GetCustomPriceValue = function(src, item) asked[#asked + 1] = src .. " " .. item
        return ({ ["i:2318"] = 40, ["i:2934"] = 20, ["i:7276"] = 500 })[item] end }
    S.priceAuctionator = false
    S.priceTSMSource = " DBMinBuyout "
    line = detail(cloak)
    EXPECT(asked[1] == "DBMinBuyout i:2318", "TSM asked: " .. tostring(asked[1]))
    EXPECT(line == "Cost: 90c   Auction: 5s   Profit: +3s 85c (428% ROI)", "TSM: " .. tostring(line))
    S.priceTSMSource = "DBMarket"
    -- both off: PB's recorded prices (3 days old), the vendor; the cloak
    -- falls back to the vendor's price
    S.priceTSM = false
    local house = P:HouseKey()
    EXPECT(house == "Realm-Horde", "house key " .. house)
    P:Store().auction[house] = { [2934] = { p = 12, t = time() - 3 * 86400 } }
    local keepItem = C_Item.GetItemInfo
    C_Item.GetItemInfo = function(id) if id == 7276 then return "Cloak", nil, 1, 5, 1, "Armor", "Cloth", 1, "", 1, 64 end end
    line, r = detail(cloak)
    EXPECT(line == "Cost: 82c   Vendor: 64c   Profit: -18c (-22% ROI)", "recorded + vendor: " .. tostring(line))
    EXPECT(r.parts[1].price.craftParts[1].price.buySource == "PB" and math.floor(r.parts[1].price.craftParts[1].price.age) == 3,
           "recorded price source and age")
    C_Item.GetItemInfo = keepItem
    P:Store().auction[house] = nil
    S.priceAuctionator, S.priceTSM = true, true

    -- vendors: a material sold for money with unlimited stock is recorded
    -- per item (a stack of 4 for 36c is 9c each) and beats the baked price;
    -- limited stock, a token price and a pattern are not recorded
    MERCHANT_OPEN(90105)
    MERCHANT_CLOSE()
    local V = PB.db.prices.vendor
    EXPECT(V[2320] and V[2320].p == 9 and V[2321] == nil and V[2678] == nil and V[5083] == nil,
           "vendor prices recorded: " .. tostring(V[2320] and V[2320].p))
    EXPECT(P:VendorBuy(2320) == 9, "a recorded vendor price did not beat the baked one")
    line = detail(cloak)
    EXPECT(line == "Cost: 69c   Auction: 3s   Profit: +2s 16c (313% ROI)", "recorded vendor price: " .. tostring(line))

    -- an enchant (no item): cost only
    C_TradeSkillUI.OpenTradeSkill(333)
    TS_LIST_READY()
    FLUSH()
    TSF.state.showTab = "known"
    TSF:RefreshRecipeList()
    AUC[10940] = 120
    line, r = detail("Enchant Bracer - Minor Stamina")
    EXPECT(line == "Cost: 2s 40c" and r.itemID == nil, "enchant: " .. tostring(line))
    -- 2.2.6 (rokartm): Recipe list shows: Cost gives the enchant its cost
    -- in the list, where Profit has only a dash
    ;(function()
        local function enchRow()
            for _, row in ipairs(TSF.listRows) do
                local n = row:IsShown() and rawget(row.nameText, "_text")
                if n and plain(n) == "Enchant Bracer - Minor Stamina" then return plain(rawget(row.rightText, "_text") or "") end
            end
        end
        local keep = ProfBuddyDB.settings.priceListShows
        ProfBuddyDB.settings.priceListShows = "cost"
        TSF:RefreshRecipeList()
        local c = enchRow()
        ProfBuddyDB.settings.priceListShows = "profit"
        TSF:RefreshRecipeList()
        local pr = enchRow()
        ProfBuddyDB.settings.priceListShows = keep
        TSF:RefreshRecipeList()
        EXPECT(c and c:find("^2s 40c  ") and pr and pr:find("^%-  "), "enchant row: Cost " .. tostring(c) .. ", Profit " .. tostring(pr))
    end)()
    C_TradeSkillUI.OpenTradeSkill(165)
    TS_LIST_READY()
    FLUSH()
    TSF.state.showTab = "known"
    TSF:RefreshRecipeList()

    -- the Material Calculator: Price and Cost columns widen it; To buy is
    -- the shopping list's shortfall
    TSF.state.selected = cloak
    TSF:RefreshDetailPanel()
    TSF.qtyBox:SetText("2")
    if not TSF.calcPanel then TSF:BuildCalcPanel() end
    local calcW
    rawset(TSF.calcPanel, "SetWidth", function(_, w) calcW = w end)
    rawset(TSF.calcPanel, "GetWidth", function() return calcW end)
    TSF:RefreshCalcPanel()
    EXPECT(TSF.calcPanel:GetWidth() == 404 and TSF.calcCols.price:IsShown(), "calculator not widened for prices")
    local rows = {}
    for _, row in ipairs(TSF.calcRows) do
        if row:IsShown() and row.itemID then
            rows[#rows + 1] = row.itemID .. " " .. plain(row.priceText:GetText()) .. " " .. plain(row.costText:GetText())
        end
    end
    local summary = plain(TSF.calcSummary:GetText())
    EXPECT(table.concat(rows, "|"):find("2318 30c 1s 20c", 1, true) and table.concat(rows, "|"):find("2320 9c 18c", 1, true),
           "calculator rows: " .. table.concat(rows, "|"))
    -- the character has the Light Leather, so the shopping list is the thread
    EXPECT(summary:find("To buy: 18c   All materials: 18c", 1, true), "calculator summary: " .. summary)
    -- one thread in the bags: To buy is the one still needed
    local myInv = PB.db.characters[PB:PlayerKey()].inventory
    local keepThread = myInv.bags[2320]
    myInv.bags[2320] = 1
    TSF:RefreshCalcPanel()
    summary = plain(TSF.calcSummary:GetText())
    EXPECT(summary:find("To buy: 9c   All materials: 18c", 1, true), "calculator with a thread in the bags: " .. summary)
    myInv.bags[2320] = keepThread
    TSF:RefreshCalcPanel()
    -- a material with no price: "?" and the count
    local keepBaked, keepSeen = PB.VendorPrices[2320], PB.db.prices.vendor[2320]
    PB.VendorPrices[2320], PB.db.prices.vendor[2320], AUC[2320] = nil, nil, nil
    TSF:RefreshCalcPanel()
    summary = plain(TSF.calcSummary:GetText())
    EXPECT(summary:find("To buy: ?   All materials: ?\n(1 material has no price)", 1, true), "missing in calculator: " .. summary)
    PB.VendorPrices[2320], PB.db.prices.vendor[2320], AUC[2320] = keepBaked, keepSeen, 25

    -- Show prices off: no line, the calculator back to its width
    S.showPrices = false
    line = detail(cloak)
    TSF:RefreshCalcPanel()
    EXPECT(line == nil and calcW == 280 and not TSF.calcCols.price:IsShown()
           and not plain(TSF.calcSummary:GetText()):find("To buy", 1, true), "Show prices off")
    S.showPrices = true

    -- Settings: the Prices section, Auctionator and TSM gray when not installed
    Auctionator, TSM_API = nil, nil
    EXPECT(TSF.showPricesCB and TSF.priceAucCB and TSF.priceTSMCB and TSF.priceTSMBox and TSF.priceStaleDD
           and TSF.priceInterDD and TSF.priceClearBtn, "Settings > Prices controls")
    EXPECT(not TSF.priceAucCB:IsEnabled() and not TSF.priceTSMCB:IsEnabled(), "Auctionator / TSM box usable while not installed")
    local tsrc = assert(io.open(PB_BASE .. "/UI/TradeSkillFrame.lua")):read("*a"):gsub("\r\n", "\n")
    EXPECT(tsrc:find('"Auctionator prices (not installed)"', 1, true) and tsrc:find('"Prices turn gray after: "', 1, true),
           "Settings labels")
    P:ClearRecorded()
    EXPECT(PB.db.prices == nil, "Clear recorded prices")
    TSF.calcPanel:Hide()
    rawset(TSF.calcPanel, "SetWidth", nil)
    rawset(TSF.calcPanel, "GetWidth", nil)
end
print("  PASS F79 prices: vendor table, Auctionator (PB's name, ages, gray when old), TSM with the typed source, PB's recorded prices, vendor cap, crafted material at the cheaper of buy and craft, missing materials named, 5% cut, vendor sale fallback, enchant cost only (its Cost in the recipe list, a dash for Profit); vendors recorded per item (unlimited, money only); calculator columns and To buy; Show prices off; Settings")

-- F80: TEST-b (2.1.0). Sale price settings, the list's Profit column,
-- sort and loss filter, plain clicks kept from other addons, the TSM box
-- on its own line, K in combat, and auction prices PB records itself
-- (browse, Scan my materials, full scan, neutral towns, the ProfessionBuddy tab).
do
    local PB = ProfBuddy
    local P, S, TSF, AP = PB.Prices, PB.db.settings, PB.TradeSkillFrame, PB.AuctionPrices
    local st = TSF.state
    local function plain(t)
        return ((t or ""):gsub("|T[^|]*|t", function(icon)
            return icon:find("GoldIcon") and "g" or icon:find("SilverIcon") and "s" or "c"
        end):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    end
    P:ClearRecorded()
    local AUC = { [2318] = 50, [2934] = 10, [7276] = 300, [2302] = 10, [2320] = 25 }
    Auctionator = { API = { v1 = {
        GetAuctionPriceByItemID = function(_, id) return AUC[id] end,
        GetAuctionAgeByItemID = function() return 0 end,
    } } }
    local SELL, BOP = { [7276] = 400, [2318] = 5 }, {}
    local keepItem = C_Item.GetItemInfo
    C_Item.GetItemInfo = function(id)
        if SELL[id] then return "x", nil, 1, 5, 1, "Armor", "Cloth", 1, "", 1, SELL[id], 4, 1, BOP[id] and 1 or 2 end
    end
    C_TradeSkillUI.OpenTradeSkill(165)
    TS_LIST_READY()
    FLUSH()
    st.showTab, st.searchText, st.sortBy, st.sortAsc = "known", "", "Category", true
    TSF:RefreshRecipeList()
    local cloak = "Handstitched Leather Cloak"
    local function line(name)
        st.selected = name or cloak
        TSF:RefreshDetailPanel()
        return plain(TSF.detPrice:GetText())
    end
    -- defaults: both sale prices, profit from the auction price (3s less 5%, less 70c)
    EXPECT(S.priceVendorSell == true and S.priceBetterSale == false and S.priceListShows == "none"
           and S.priceHideLoss == false, "sale and list settings defaults")
    EXPECT(line() == "Cost: 70c   Auction: 3s, vendor 4s   Profit: +2s 15c (307% ROI)", "both sale prices: " .. line())
    -- only the better: the vendor's 4s beats 3s less 5%
    S.priceBetterSale = true
    local r = P:RecipeCost(TSF:GetSelectedRecipe(), st.profName)
    EXPECT(line() == "Cost: 70c   Vendor: 4s   Profit: +3s 30c (471% ROI)" and r.profitFrom == "vendor", "better sale price: " .. line())
    AUC[7276] = 500
    EXPECT(line() == "Cost: 70c   Auction: 5s   Profit: +4s 05c (579% ROI)" or line() == "Cost: 70c   Auction: 5s   Profit: +4s 5c (579% ROI)",
           "better is the auction price: " .. line())
    AUC[7276] = 300
    -- no vendor sale price anywhere
    S.priceVendorSell = false
    r = P:RecipeCost(TSF:GetSelectedRecipe(), st.profName)
    EXPECT(line() == "Cost: 70c   Auction: 3s   Profit: +2s 15c (307% ROI)" and r.vendorSell == nil, "vendor sale price off: " .. line())
    local lines = {}
    P:FillTooltip({ AddLine = function(_, t) lines[#lines + 1] = plain(t) end,
                    AddDoubleLine = function(_, a, b) lines[#lines + 1] = plain(a) .. " = " .. plain(b) end }, r)
    EXPECT(not table.concat(lines, "\n"):find("Vendor pays", 1, true), "vendor price in the tooltip while off")
    S.priceVendorSell, S.priceBetterSale = true, false
    -- Settings: the better box is gray while the vendor box is off
    local vcb = TSF.priceVendorSellCB
    rawset(vcb, "GetChecked", function() return false end)
    vcb:GetScript("OnClick")(vcb)
    EXPECT(S.priceVendorSell == false and not TSF.priceBetterCB:IsEnabled(), "better box usable with the vendor box off")
    rawset(vcb, "GetChecked", function() return true end)
    vcb:GetScript("OnClick")(vcb)
    EXPECT(S.priceVendorSell == true and TSF.priceBetterCB:IsEnabled(), "better box gray with the vendor box on")
    rawset(vcb, "GetChecked", nil)
    -- the TSM price source sits on its own line, after its label
    EXPECT(rawget(TSF.priceTSMBox, "_lastPoint")[2] == TSF.priceTSMLabel, "TSM box not placed after its own label")

    -- the recipe list: Profit column, Profit sort, Hide crafts at a loss
    local function rowsText()
        local out = {}
        for _, row in ipairs(TSF.listRows) do
            if row:IsShown() and rawget(row.nameText, "_text") then
                out[#out + 1] = plain(rawget(row.nameText, "_text")) .. " | " .. plain(rawget(row.rightText, "_text") or "")
            end
        end
        return table.concat(out, "\n")
    end
    S.priceListShows = "profit"
    st.sortBy, st.sortAsc = "Profit", true
    TSF:RefreshRecipeList()
    local text = rowsText()
    local iCloak = text:find("Handstitched Leather Cloak | +2s 15c", 1, true)
    local iBoots = text:find("Handstitched Leather Boots | -", 1, true)
    EXPECT(iCloak and iBoots and iCloak < iBoots, "Profit column or sort:\n" .. text)
    EXPECT(text:find("Light Armor Kit | - ", 1, true), "a recipe with no profit has no dash:\n" .. text)
    S.priceHideLoss = true
    TSF:RefreshRecipeList()
    local found = false
    for _, e in ipairs(st.recipes) do if e.name == "Handstitched Leather Boots" then found = true end end
    EXPECT(not found, "a craft at a loss still listed")
    S.priceHideLoss, S.priceListShows = false, "none"
    st.sortBy = "Category"
    TSF:RefreshRecipeList()
    EXPECT(not rowsText():find("+2s 15c", 1, true), "Profit column with the box off")
    ;(function() -- its own function: this block is at Lua's 200-locals limit
    -- 2.2.6 (rokartm): Recipe list shows: Cost, the cost alone (BoP or
    -- not); the Cost sort cheapest first (^), dearest first (v), a recipe
    -- with an unpriced material last either way; ties by name
    local function order() local o = {} for l in rowsText():gmatch("[^\n]+") do o[#o + 1] = l end return o end
    S.priceListShows = "cost"
    -- picked from the Sort menu
    local sdd = TSF.sortDropdown
    if #sdd.optionBtns == 0 then sdd.btn:GetScript("OnClick")(sdd.btn) end
    local costOpt
    for _, b in ipairs(sdd.optionBtns) do if b.value == "Cost" then costOpt = b end end
    EXPECT(costOpt, "no Cost in the Sort menu")
    st.sortBy = "Category"
    costOpt:GetScript("OnClick")(costOpt)
    EXPECT(st.sortBy == "Cost" and st.sortAsc == true, "the Sort menu's Cost did not sort by cost")
    text = table.concat(order(), "\n")
    EXPECT(text == table.concat({ "Light Armor Kit | 30c  (1-60) ", "Light Leather | 30c  (1-40) [14]",
        "Handstitched Leather Boots | 70c  (1-70) ", "Handstitched Leather Cloak | 70c  (1-70) ",
        "Handstitched Leather Bracers | 90c  (1-70) ", "Handstitched Leather Vest | 1s  (1-70) " }, "\n"),
        "Cost column or cheapest-first sort:\n" .. text)
    EXPECT(not text:find("+2s 15c", 1, true), "Profit shown with Cost picked")
    st.sortAsc = false
    TSF:RefreshRecipeList()
    local o = order()
    EXPECT(o[1]:find("^Handstitched Leather Vest | 1s") and o[2]:find("^Handstitched Leather Bracers | 90c")
           and o[6]:find("^Light Leather | 30c"), "dearest-first sort:\n" .. table.concat(o, "\n"))
    -- a material of the vest unpriced (RecipeCost counts it missing): a
    -- dash, last both ways
    local keepRC = P.RecipeCost
    P.RecipeCost = function(self, recipe, ...)
        local r = keepRC(self, recipe, ...)
        if r and recipe.name == "Handstitched Leather Vest" then r.missing = 1 end
        return r
    end
    for _, asc in ipairs({ true, false }) do
        st.sortAsc = asc
        TSF:RefreshRecipeList()
        o = order()
        EXPECT(o[6] == "Handstitched Leather Vest | -  (1-70) ", "an unpriced recipe not last with a dash (asc "
               .. tostring(asc) .. "):\n" .. table.concat(o, "\n"))
    end
    P.RecipeCost = keepRC
    -- Settings: the dropdown sets it and follows it; Nothing hides the column
    local dd = TSF.priceListDD
    EXPECT(dd, "no Recipe list shows dropdown")
    local function ddText() return plain(dd.btnText:GetText() or "") end
    local function pickList(label)
        if #dd.optionBtns == 0 then dd.btn:GetScript("OnClick")(dd.btn) end
        local hit
        for _, b in ipairs(dd.optionBtns) do if b.value == label then hit = b end end
        EXPECT(hit, "no " .. label .. " in Recipe list shows")
        hit:GetScript("OnClick")(hit)
    end
    pickList("Profit")
    EXPECT(S.priceListShows == "profit" and ddText() == "Recipe list shows: Profit"
           and rowsText():find("Handstitched Leather Cloak | +2s 15c", 1, true), "picking Profit: " .. ddText() .. "\n" .. rowsText())
    pickList("Nothing")
    EXPECT(S.priceListShows == "none" and not rowsText():find("70c", 1, true), "picking Nothing:\n" .. rowsText())
    pickList("Cost")
    EXPECT(S.priceListShows == "cost" and ddText() == "Recipe list shows: Cost"
           and rowsText():find("Handstitched Leather Cloak | 70c", 1, true), "picking Cost:\n" .. rowsText())
    -- opening Settings shows the saved choice
    S.priceListShows = "none"
    TSF.settingsPanel:GetScript("OnShow")(TSF.settingsPanel)
    EXPECT(ddText() == "Recipe list shows: Nothing", "Settings opened showing " .. ddText())
    S.priceListShows = "cost"
    TSF:RefreshRecipeList()
    -- Hide crafts at a loss works the same under Cost
    S.priceHideLoss = true
    TSF:RefreshRecipeList()
    found = false
    for _, e in ipairs(st.recipes) do if e.name == "Handstitched Leather Boots" then found = true end end
    EXPECT(not found, "a craft at a loss listed under Cost")
    -- Show prices off: no column, the dropdown gray
    S.showPrices = false
    TSF:RefreshRecipeList()
    EXPECT(not rowsText():find("70c", 1, true) and P:ListShows() == "none", "Cost column with prices off")
    S.showPrices = true
    S.priceHideLoss, S.priceListShows = false, "none"
    st.sortBy, st.sortAsc = "Category", true
    TSF:RefreshRecipeList()
    end)()

    -- TEST-b2, BoP (guild): a product that binds when picked up has no
    -- auction price (Auctionator still has 3s for it), only the vendor's;
    -- a gray BoP in the list, last in the Profit sort, and hidden at a loss
    BOP[7276] = true
    r = P:RecipeCost(TSF:GetSelectedRecipe(), st.profName)
    EXPECT(r.bop and r.sell == nil and line() == "Cost: 70c   Vendor: 4s (BoP)   Profit: +3s 30c (471% ROI)",
           "BoP detail line: " .. line())
    lines = {}
    P:FillTooltip({ AddLine = function(_, t) lines[#lines + 1] = plain(t) end,
                    AddDoubleLine = function(_, a, b) lines[#lines + 1] = plain(a) .. " = " .. plain(b) end }, r)
    local tip = table.concat(lines, "\n")
    EXPECT(tip:find("Binds when picked up", 1, true) and not tip:find("Sells at auction", 1, true)
           and tip:find("Vendor price less the cost.", 1, true), "BoP tooltip:\n" .. tip)
    S.priceVendorSell = false
    EXPECT(line() == "Cost: 70c   BoP", "BoP with the vendor price off: " .. line())
    S.priceVendorSell = true
    S.priceListShows = "profit"
    st.sortBy, st.sortAsc = "Profit", true
    TSF:RefreshRecipeList()
    text = rowsText()
    iCloak = text:find("Handstitched Leather Cloak | BoP", 1, true)
    iBoots = text:find("Handstitched Leather Boots | -", 1, true)
    EXPECT(iCloak and iBoots and iBoots < iCloak, "BoP not shown or not last in the Profit sort:\n" .. text)
    S.priceHideLoss = true
    TSF:RefreshRecipeList()
    found = false
    for _, e in ipairs(st.recipes) do if e.name == cloak then found = true end end
    EXPECT(found, "a BoP craft at a profit was hidden")
    SELL[7276] = 10
    TSF:RefreshRecipeList()
    found = false
    for _, e in ipairs(st.recipes) do if e.name == cloak then found = true end end
    EXPECT(not found, "a BoP craft at a loss still listed")
    SELL[7276], BOP[7276] = 400, nil
    S.priceHideLoss, S.priceListShows = false, "none"
    st.sortBy = "Category"
    TSF:RefreshRecipeList()

    ;(function() -- its own function: F80's block is at Lua's 200-locals limit
    -- TEST-b2, BoP materials: never an auction price (Auctionator has 25c
    -- for the thread and 50c for the leather). A crafted one keeps its craft
    -- cost; one nothing prices reads "? (BoP)" and "binds when picked up"
    -- instead of "has no price".
    SELL[2318], SELL[2320] = 5, 1
    BOP[2318], BOP[2320] = true, true
    local mp = P:MaterialPrice(2318)
    EXPECT(mp.bop and mp.buy == nil and mp.used == "craft" and mp.unit == 30,
           "a crafted BoP material: " .. tostring(mp.buy) .. " " .. tostring(mp.used) .. " " .. tostring(mp.unit))
    local keepVP = PB.VendorPrices[2320]
    PB.VendorPrices[2320] = nil
    mp = P:MaterialPrice(2320)
    EXPECT(mp.bop and mp.unit == nil and mp.buy == nil, "a BoP material kept an auction price")
    EXPECT(plain(P:MaterialText(mp)) == "? (BoP)", "BoP material text: " .. plain(P:MaterialText(mp)))
    EXPECT(line() == "Cost: 60c+ (1 material binds when picked up)   Auction: 3s, vendor 4s", "BoP material line: " .. line())
    r = P:RecipeCost(TSF:GetSelectedRecipe(), st.profName)
    lines = {}
    P:FillTooltip({ AddLine = function(_, t) lines[#lines + 1] = plain(t) end,
                    AddDoubleLine = function(_, a, b) lines[#lines + 1] = plain(a) .. " = " .. plain(b) end }, r)
    tip = table.concat(lines, "\n")
    EXPECT(tip:find("1 x Coarse Thread = ? (BoP)", 1, true)
           and tip:find("1 material binds when picked up: Coarse Thread. It can't be bought.", 1, true)
           and tip:find("No profit shown: 1 material binds when picked up.", 1, true)
           and not tip:find("has no price", 1, true), "BoP material tooltip:\n" .. tip)
    EXPECT(P:MissingText(2, 1) == "1 material has no price, 1 material binds when picked up"
           and P:MissingText(3, 3) == "3 materials bind when picked up" and P:MissingText(2) == "2 materials have no price",
           "missing texts")
    -- the Material Calculator: BoP in its price cells, and in the summary
    if not TSF.calcPanel then TSF:BuildCalcPanel() end
    TSF.qtyBox:SetText("1")
    TSF:RefreshCalcPanel()
    local calcRows = {}
    for _, row in ipairs(TSF.calcRows) do
        if row:IsShown() and row.itemID then
            calcRows[#calcRows + 1] = row.itemID .. " " .. plain(row.priceText:GetText()) .. " " .. plain(row.costText:GetText())
        end
    end
    local sum = plain(TSF.calcSummary:GetText())
    EXPECT(table.concat(calcRows, "|"):find("2320 BoP BoP", 1, true) and sum:find("(1 material binds when picked up)", 1, true),
           "calculator BoP: " .. table.concat(calcRows, "|") .. " / " .. sum)
    -- an item the game hasn't loaded yet: PB asks for it, and the price
    -- line fills in BoP by itself shortly after
    local LOADING = { [2320] = true }
    local keepGII, keepReq = C_Item.GetItemInfo, C_Item.RequestLoadItemDataByID
    local asked = false
    C_Item.GetItemInfo = function(id) if LOADING[id] then return nil end return keepGII(id) end
    C_Item.RequestLoadItemDataByID = function(id) if id == 2320 then asked = true end end
    st.selected = cloak
    TSF:RefreshDetailPanel()
    -- until it loads PB can't tell it binds, so Auctionator's 25c shows
    EXPECT(asked and plain(TSF.detPrice:GetText()):find("Cost: 85c", 1, true),
           "an unloaded item: not asked for, or the line: " .. plain(TSF.detPrice:GetText()))
    LOADING[2320] = nil
    FLUSH()
    EXPECT(plain(TSF.detPrice:GetText()):find("(1 material binds when picked up)", 1, true),
           "the price line did not fill in BoP once the item loaded: " .. plain(TSF.detPrice:GetText()))
    -- an item that never loads: three more looks, then PB stops
    local looks = 0
    LOADING[2320] = true
    C_Item.RequestLoadItemDataByID = function(id) if id == 2320 then looks = looks + 1 end end
    TSF:RefreshDetailPanel()
    FLUSH()
    EXPECT(looks == 4, "looks for an item that never loads: " .. looks)
    C_Item.GetItemInfo, C_Item.RequestLoadItemDataByID = keepGII, keepReq
    if TSF.calcPanel then TSF.calcPanel:Hide() end
    PB.VendorPrices[2320] = keepVP
    SELL[2318], SELL[2320], BOP[2318], BOP[2320] = 5, nil, nil, nil
    end)()

    -- plain clicks stay with PB: another addon's item-click hook (TSM's
    -- Crafting window) cannot take them; with a modifier held they go there
    local handled = 0
    local keepHMIC = HandleModifiedItemClick
    HandleModifiedItemClick = function() handled = handled + 1; return true end
    local idx
    for k, e in ipairs(st.recipes) do if e.name == cloak then idx = k end end
    st.recipes[idx].itemLink = "|cffffffff|Hitem:7276::::::::|h[Handstitched Leather Cloak]|h|r"
    st.scrollOffset = idx - 1
    TSF:UpdateListRows()
    st.selected = "Light Armor Kit"
    MODIFIER_DOWN = false
    TSF.listRows[1]:GetScript("OnClick")(TSF.listRows[1])
    EXPECT(handled == 0 and st.selected == cloak, "a plain click went to the item-click handler")
    st.selected = "Light Armor Kit"
    MODIFIER_DOWN = true
    TSF.listRows[1]:GetScript("OnClick")(TSF.listRows[1])
    EXPECT(handled == 1 and st.selected == "Light Armor Kit", "a modified click did not go to the item-click handler")
    MODIFIER_DOWN = false
    HandleModifiedItemClick = keepHMIC
    st.scrollOffset = 0
    C_Item.GetItemInfo = keepItem

    -- K in combat (WoW: Forever, option C): the book's own Show in combat,
    -- PB's gate back after it; a profession opened meanwhile hides the book
    local PF = ProfessionsFrame
    local gate = rawget(PF, "Show")
    EXPECT(type(gate) == "function", "ProfessionsFrame has no PB gate")
    FIRE("PLAYER_REGEN_DISABLED")
    EXPECT(rawget(PF, "Show") == nil, "PB's gate still on the book in combat")
    rawset(PF, "_shown", true)
    FIRE("PLAYER_REGEN_ENABLED")
    EXPECT(rawget(PF, "Show") == gate and not PF:IsShown(), "after combat: gate not back, or the book over an open profession")
    C_TradeSkillUI.CloseTradeSkill()
    FLUSH()
    FIRE("PLAYER_REGEN_DISABLED")
    rawset(PF, "_shown", true)
    PF.BookPage:Hide(); PF.CraftingPage:Show()
    FIRE("PLAYER_REGEN_ENABLED")
    EXPECT(PF:IsShown() and PF.BookPage:IsShown() and not PF.CraftingPage:IsShown(),
           "a book opened in combat did not switch to the book page after it")
    PF:Hide()

    -- auction prices PB records (WoW: Forever, the modern auction house)
    local BROWSE, COMM, ITEMS, REPL = {}, {}, {}, {}
    local READY, sent, replicated = true, {}, false
    C_AuctionHouse = {
        GetBrowseResults = function() return BROWSE end,
        GetNumCommoditySearchResults = function(id) return #(COMM[id] or {}) end,
        GetCommoditySearchResultInfo = function(id, i)
            local p = COMM[id] and COMM[id][i]
            return p and { itemID = id, quantity = 5, unitPrice = p } or nil
        end,
        GetNumItemSearchResults = function(key) return #(ITEMS[key.itemID] or {}) end,
        GetItemSearchResultInfo = function(key, i)
            local e = ITEMS[key.itemID][i]
            return { itemKey = key, quantity = e[1], buyoutAmount = e[2] }
        end,
        IsThrottledMessageSystemReady = function() return READY end,
        MakeItemKey = function(id) return { itemID = id, itemLevel = 0, itemSuffix = 0, battlePetSpeciesID = 0 } end,
        SendSearchQuery = function(key, sorts)
            sent[#sent + 1] = key.itemID .. ":" .. tostring(sorts[1].sortOrder) .. ":" .. tostring(sorts[1].reverseSort)
            if COMM[key.itemID] then FIRE("COMMODITY_SEARCH_RESULTS_UPDATED", key.itemID)
            elseif ITEMS[key.itemID] then FIRE("ITEM_SEARCH_RESULTS_UPDATED", key) end
        end,
        ReplicateItems = function() replicated = true end,
        GetNumReplicateItems = function() return #REPL end,
        GetReplicateItemInfo = function(i)
            local e = REPL[i + 1]
            return nil, nil, e[2], 1, true, 1, nil, 0, 0, e[3], 0, nil, nil, nil, nil, 0, e[1], true
        end,
    }
    Enum = Enum or {}
    Enum.AuctionHouseSortOrder = Enum.AuctionHouseSortOrder or { Price = 0 }
    local AHF = CreateFrame("Frame", "AuctionHouseFrame", UIParent)
    -- what LibAHTab reads: Blizzard's own tabs and the display mode
    AHF.Tabs = { CreateFrame("Button", "AHTabBuy", AHF), CreateFrame("Button", "AHTabSell", AHF) }
    rawset(AHF, "SetDisplayMode", function(f, mode) rawset(f, "_mode", mode) end)
    rawset(AHF, "SetTitle", function(f, t) rawset(f, "_title", t) end)
    local popup
    local keepPopup = StaticPopup_Show
    StaticPopup_Show = function(n) popup = n end
    Auctionator = nil
    -- WoW: Forever's auctioneer reports no faction (TEST-b: nothing was
    -- recorded); outside Booty Bay, Gadgetzan and Everlook PB records
    local baseFaction = UnitFactionGroup
    UnitFactionGroup = function(u) if u == "npc" then return nil end return baseFaction(u) end
    local SUB = ""
    local keepSub, keepZone, keepMap = GetSubZoneText, GetRealZoneText, rawget(_G, "C_Map")
    GetSubZoneText = function() return SUB end
    GetRealZoneText = function() return "Orgrimmar" end
    local AREAS = { [35] = "Booty Bay", [976] = "Gadgetzan", [2255] = "Everlook" }
    C_Map = setmetatable({ GetAreaInfo = function(id) return AREAS[id] end }, { __index = keepMap })
    local house = P:HouseKey()
    local function rec(id) local h = PB.db.prices and PB.db.prices.auction[house]; return h and h[id] and h[id].p end
    FIRE("AUCTION_HOUSE_SHOW")
    FLUSH()
    -- the ProfessionBuddy tab, through LibAHTab, after Blizzard's tabs
    local LAT = LibStub("LibAHTab-1-0", true)
    EXPECT(LAT and AP.tab and AP.tab:IsShown() and LAT:GetButton("ProfessionBuddy") == AP.tab,
           "no ProfessionBuddy tab with neither Auctionator nor TSM")
    EXPECT(AP.panel and not AP.panel:IsShown(), "PB's page shown before its tab was clicked")
    AP.tab:GetScript("OnClick")(AP.tab)
    EXPECT(AP.panel:IsShown() and rawget(AHF, "_title") == "ProfessionBuddy", "PB's page not shown by its tab")
    EXPECT(AP.panel.scan:GetText() == "Scan my materials" and AP.panel.full:GetText() == "Full scan", "PB's page buttons")
    EXPECT(AP._record, "nothing recorded where the auctioneer reports no faction")
    -- browsing: lowest per item this visit, items PB's recipes use or make only
    BROWSE = { { itemKey = { itemID = 2934 }, minPrice = 12 }, { itemKey = { itemID = 99999 }, minPrice = 5 } }
    FIRE("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    EXPECT(rec(2934) == 12 and rec(99999) == nil, "browse prices: " .. tostring(rec(2934)))
    FIRE("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", { { itemKey = { itemID = 2934 }, minPrice = 15 } })
    EXPECT(rec(2934) == 12, "a higher price replaced the lowest this visit")
    FIRE("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", { { itemKey = { itemID = 2934 }, minPrice = 11 } })
    EXPECT(rec(2934) == 11, "a lower price not kept")
    -- the recorded price is what PB now uses (Auctionator gone)
    EXPECT(P:AuctionPrice(2934) == 11 and select(2, P:AuctionPrice(2934)) == "PB", "recorded price not used")
    -- Scan my materials: one search at a time, cheapest first, only when the game takes one
    COMM[2934] = { 9, 13 }
    COMM[2320] = { 30 }
    ITEMS[7276] = { { 1, 280 }, { 2, 500 } }
    READY = false
    AP:StartTargeted()
    EXPECT(#sent == 0 and AP.panel.scan:GetText() == "Stop scan", "searched before the game was ready")
    READY = true
    FLUSH()
    FLUSH()
    EXPECT(#sent > 3 and sent[1]:match(":0:false$"), "scan searches: " .. table.concat(sent, ", "))
    EXPECT(rec(2934) == 9 and rec(2320) == 30 and rec(7276) == 250, "scan prices: "
           .. tostring(rec(2934)) .. " " .. tostring(rec(2320)) .. " " .. tostring(rec(7276)))
    EXPECT(AP._scan == nil and AP.panel.scan:GetText() == "Scan my materials", "scan did not finish")
    -- stopping
    local n = #sent
    READY = false
    AP:StartTargeted()
    AP:StopScan()
    READY = true
    FLUSH()
    EXPECT(#sent == n, "a stopped scan kept searching")
    -- full scan: behind a warning, then the whole house, read from index 0
    AP.panel.full:GetScript("OnClick")(AP.panel.full)
    EXPECT(popup == "PROFBUDDY_FULL_SCAN", "no warning before a full scan")
    REPL = { { 2318, 4, 160 }, { 2318, 1, 35 }, { 12345, 1, 1 } }
    FIRE("REPLICATE_ITEM_LIST_UPDATE")
    EXPECT(rec(2318) == nil, "another addon's full scan was read")
    StaticPopupDialogs.PROFBUDDY_FULL_SCAN.OnAccept()
    EXPECT(replicated, "full scan not requested")
    FIRE("REPLICATE_ITEM_LIST_UPDATE")
    FLUSH()
    EXPECT(rec(2318) == 35 and rec(12345) == nil, "full scan prices: " .. tostring(rec(2318)))
    -- Auctionator switched on: the tab and PB's page go; recording carries on
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function() return nil end } } }
    P:Changed()
    EXPECT(not AP.tab:IsShown() and not AP.panel:IsShown(), "PB's tab shown with Auctionator on")
    S.priceAuctionator = false
    P:Changed()
    EXPECT(AP.tab:IsShown(), "PB's tab not back with Auctionator switched off")
    S.priceAuctionator = true
    FIRE("AUCTION_HOUSE_CLOSED")
    -- a neutral auction house is not recorded: in Booty Bay, Gadgetzan or
    -- Everlook, or where the auctioneer reports a faction not yours
    for _, town in ipairs({ "Booty Bay", "Gadgetzan", "Everlook" }) do
        SUB = town
        FIRE("AUCTION_HOUSE_SHOW")
        FLUSH()
        BROWSE = { { itemKey = { itemID = 2320 }, minPrice = 1 } }
        FIRE("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
        EXPECT(not AP._record and rec(2320) == 30, town .. "'s auction house was recorded")
        FIRE("AUCTION_HOUSE_CLOSED")
    end
    SUB = ""
    UnitFactionGroup = function(u) if u == "npc" then return "Alliance" end return baseFaction(u) end
    FIRE("AUCTION_HOUSE_SHOW")
    FLUSH()
    FIRE("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    EXPECT(rec(2320) == 30, "an auctioneer of the other faction was recorded")
    FIRE("AUCTION_HOUSE_CLOSED")
    UnitFactionGroup = baseFaction
    GetSubZoneText, GetRealZoneText, C_Map = keepSub, keepZone, keepMap
    -- recorded prices older than 30 days go at login
    PB.db.prices.auction[house][2934].t = time() - 31 * 86400
    EXPECT(P:PruneRecorded() == 1 and rec(2934) == nil, "an old recorded price not pruned")
    StaticPopup_Show = keepPopup
    UnitFactionGroup = baseFaction
    C_AuctionHouse, Auctionator = nil, nil
    P:ClearRecorded()
end
print("  PASS F80 TEST-b: sale price settings, Profit column, sort and loss filter, 2.2.6 Recipe list shows (Nothing, Profit, Cost: the Cost column, cheapest and dearest first with unpriced recipes last, the Settings dropdown, the loss filter under Cost, nothing with prices off), BoP crafts and materials, plain clicks kept from TSM, TSM box line, K in combat, auction prices recorded (browse, scan, full scan, neutral towns, PB's auction house tab, pruning)")

-- F81 TEST-b2: a profession that opens in combat (K in combat: Blizzard's
-- book reopens the last profession) leaves Blizzard's window alone; the
-- game blocks hiding it then. When combat ends it goes and PB's opens.
do
    local TSF = ProfBuddy.TradeSkillFrame
    local PF = ProfessionsFrame
    if TSF.frame:IsShown() then TSF.frame:Hide() end
    C_TradeSkillUI.CloseTradeSkill()
    FLUSH()
    local keepICL = InCombatLockdown
    FIRE("PLAYER_REGEN_DISABLED")
    InCombatLockdown = function() return true end
    local hides = 0
    rawset(PF, "Hide", function(f) hides = hides + 1 end)
    rawset(PF, "_shown", true)
    C_TradeSkillUI.OpenTradeSkill(165)
    TS_LIST_READY()
    FLUSH()
    EXPECT(hides == 0 and PF:IsShown(), "Blizzard's window hidden in combat")
    EXPECT(not TSF.frame:IsShown() and TSF._pendingOpen == "trade", "PB's window did not wait for combat to end")
    InCombatLockdown = keepICL
    rawset(PF, "Hide", nil)
    FIRE("PLAYER_REGEN_ENABLED")
    FLUSH()
    EXPECT(not PF:IsShown() and TSF.frame:IsShown(), "after combat: Blizzard's window still up or PB's not open")
    TSF.frame:Hide()
    FLUSH()
    -- combat starts after the profession opened but before its list
    -- arrived: PB's window still opens when combat ends
    C_TradeSkillUI.OpenTradeSkill(165)
    FLUSH()
    EXPECT(not TSF.frame:IsShown() and TSF._awaitingTradeList, "PB opened before its list arrived")
    FIRE("PLAYER_REGEN_DISABLED")
    InCombatLockdown = function() return true end
    TS_LIST_READY()
    FLUSH()
    EXPECT(not TSF.frame:IsShown() and TSF._pendingOpen == "trade", "a list arriving in combat: PB's window did not wait")
    InCombatLockdown = keepICL
    FIRE("PLAYER_REGEN_ENABLED")
    FLUSH()
    EXPECT(TSF.frame:IsShown() and not PF:IsShown(), "a list arriving in combat: PB's window not open after combat")
    TSF.frame:Hide()
    FLUSH()
end
print("  PASS F81 TEST-b2: a profession opened in combat leaves Blizzard's window alone until combat ends, then PB's window opens; also when combat starts before the list arrives")

-- F82 TEST-b3: the auction house tab reads PB when the tabs don't fit
-- (Auctionator's four and TSM's ran past the window's edge), with a
-- tooltip naming ProfessionBuddy; the full name comes back with room
do
    local AP = ProfBuddy.AuctionPrices
    local AHF, tab = AuctionHouseFrame, AP.tab
    EXPECT(tab and tab:GetText() == "ProfessionBuddy", "the tab before: " .. tostring(tab and tab:GetText()))
    local R, W = 0, 0
    rawset(AHF, "GetRight", function() return 975 end)
    rawset(tab, "GetRight", function() return R end)
    rawset(tab, "GetWidth", function() return W end)
    R, W = 1030, 158
    FIRE("AUCTION_HOUSE_SHOW")
    FLUSH()
    EXPECT(tab:IsShown() and tab:GetText() == "PB" and AP._tabShort, "crowded: the label is " .. tostring(tab:GetText()))
    rawset(GameTooltip, "_text", nil)
    tab._h.OnEnter(tab)
    EXPECT(rawget(GameTooltip, "_text") == "ProfessionBuddy", "no ProfessionBuddy tooltip on the short tab")
    GameTooltip:Show()
    tab._h.OnLeave(tab)
    EXPECT(not GameTooltip:IsShown() and not AP._tabTip, "the tab's tooltip stayed after leaving it")
    FIRE("AUCTION_HOUSE_CLOSED")
    -- still no room for the full name (900 - 70 + 158 = 988, past 975)
    R, W = 900, 70
    FIRE("AUCTION_HOUSE_SHOW")
    FLUSH()
    EXPECT(tab:GetText() == "PB", "the full name came back without room")
    FIRE("AUCTION_HOUSE_CLOSED")
    -- room again (800 - 70 + 158 = 888)
    R, W = 800, 70
    FIRE("AUCTION_HOUSE_SHOW")
    FLUSH()
    EXPECT(tab:GetText() == "ProfessionBuddy" and not AP._tabShort, "the full name did not come back with room")
    rawset(GameTooltip, "_text", nil)
    tab._h.OnEnter(tab)
    EXPECT(rawget(GameTooltip, "_text") == nil, "a tooltip on the full-name tab")
    FIRE("AUCTION_HOUSE_CLOSED")
    rawset(AHF, "GetRight", nil); rawset(tab, "GetRight", nil); rawset(tab, "GetWidth", nil)
end
print("  PASS F82 TEST-b3: the auction house tab reads PB when the tabs don't fit, with a ProfessionBuddy tooltip; the full name comes back when it fits")

-- F83 TEST-c items 9 and 3: closing with the X (or Escape, the same
-- frame:Hide) saves the window state; states and window positions are
-- kept across a reload per character, pulled back onto the screen; the
-- Keep box is gray while Remember is off; keeping off clears them
do
    local PB = ProfBuddy
    local TSF, UI, S = PB.TradeSkillFrame, PB.UI, PB.db.settings
    local st = TSF.state
    EXPECT(S.keepWindowState == true and S.rememberWindowState == true, "keep/remember defaults")
    local function open() C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH() end
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    C_TradeSkillUI.CloseTradeSkill(); FLUSH()
    open()
    local cats = {}
    for _, r in ipairs(st.recipes) do if r.isHeader then cats[#cats + 1] = r.name end end
    st.showTab, st.filterDiff, st.filterCat, st.sortBy = "known", "No Gray", cats[2] or cats[1], "Name"
    TSF:RefreshRecipeList()
    local cat = st.filterCat
    TSF.frame:Hide(); FLUSH()                       -- the X button
    open()
    EXPECT(st.filterDiff == "No Gray" and st.filterCat == cat and st.sortBy == "Name",
           "X close lost the state: " .. tostring(st.filterDiff) .. " " .. tostring(st.filterCat) .. " " .. tostring(st.sortBy))
    -- Missing view and Source, closed with the X
    st.showTab, st.filterSource = "missing", "Trainer"
    TSF:RefreshRecipeList()
    TSF.frame:Hide(); FLUSH()
    open()
    EXPECT(st.showTab == "missing" and st.filterSource == "Trainer", "X close lost View or Source")
    st.showTab, st.filterSource = "known", "All"
    TSF:RefreshRecipeList()
    -- positions: the screen and the windows' sizes
    rawset(UIParent, "GetWidth", function() return 1920 end)
    rawset(UIParent, "GetHeight", function() return 1080 end)
    local F = TSF.frame
    rawset(F, "GetWidth", function() return 700 end)
    rawset(F, "GetHeight", function() return 500 end)
    rawset(F, "GetScale", function() return 1 end)
    rawset(F, "GetLeft", function() return 300 end)
    rawset(F, "GetTop", function() return 900 end)
    F:GetScript("OnDragStop")(F)
    local key = PB:PlayerKey()
    local w = PB.db.windows[key]
    EXPECT(w and w.pos and w.pos.profession and w.pos.profession.x == 300 and w.pos.profession.y == 900,
           "drag end did not save the position")
    -- logout: the states go into the saved settings
    FIRE("PLAYER_LOGOUT")
    EXPECT(type(w.states) == "table" and w.states["Leatherworking|self"]
           and w.states["Leatherworking|self"].filterDiff == "No Gray", "states not kept at logout")
    -- a new session: states and position come back
    TSF.frame:Hide(); FLUSH()
    TSF._savedStates, TSF._keptLoaded = {}, nil
    rawset(F, "_pbPosRestored", false)
    UI._livePos = nil   -- a reload starts a new session
    open()
    EXPECT(st.filterDiff == "No Gray" and st.filterCat == cat, "states not back after a reload")
    local lp = rawget(F, "_lastPoint")
    EXPECT(lp and lp[1] == "TOPLEFT" and lp[2] == UIParent and lp[4] == 300 and lp[5] == 900,
           "position not back after a reload: " .. tostring(lp and lp[4]) .. "," .. tostring(lp and lp[5]))
    -- a smaller screen: pulled back on (1920 - 700, at least the height)
    TSF.frame:Hide(); FLUSH()
    w.pos.profession = { x = 5000, y = 99 }
    rawset(F, "_pbPosRestored", false)
    UI._livePos = nil
    open()
    lp = rawget(F, "_lastPoint")
    EXPECT(lp[4] == 1220 and lp[5] == 500, "off-screen position not pulled back: " .. tostring(lp[4]) .. "," .. tostring(lp[5]))
    -- the Keep box is gray while Remember is off
    local rcb, kcb = TSF.rememberCB, TSF.keepCB
    EXPECT(rcb and kcb and kcb:IsEnabled(), "Keep box missing or gray with Remember on")
    rawset(rcb, "GetChecked", function() return false end)
    rcb:GetScript("OnClick")(rcb)
    EXPECT(S.rememberWindowState == false and not kcb:IsEnabled(), "Keep box usable with Remember off")
    rawset(rcb, "GetChecked", function() return true end)
    rcb:GetScript("OnClick")(rcb)
    rawset(rcb, "GetChecked", nil)
    EXPECT(S.rememberWindowState == true and kcb:IsEnabled(), "Keep box gray with Remember back on")
    -- keeping off: nothing of this character's carries over
    S.keepWindowState = false
    FIRE("PLAYER_LOGOUT")
    EXPECT(w.states == nil and w.pos == nil, "kept states or positions with keeping off")
    S.keepWindowState = true
    -- the main window keeps its position too
    UI:Show()
    local M = UI.frame
    rawset(M, "GetScale", function() return 1 end)
    rawset(M, "GetLeft", function() return 40 end)
    rawset(M, "GetTop", function() return 700 end)
    M:Hide()
    -- under the profession window's key since TEST-c7: one position
    EXPECT(PB.db.windows[key].pos and PB.db.windows[key].pos.profession and PB.db.windows[key].pos.profession.x == 40
           and PB.db.windows[key].pos.main == nil, "the main window's position not saved on close")
    for _, k in ipairs({ "GetWidth", "GetHeight", "GetScale", "GetLeft", "GetTop" }) do rawset(F, k, nil); rawset(M, k, nil) end
    rawset(UIParent, "GetWidth", nil); rawset(UIParent, "GetHeight", nil)
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
end
print("  PASS F83 TEST-c: X and Escape save the window state (View, Skill-up, Source, Type, Sort); states and positions kept across a reload per character, pulled onto the screen; Keep gray with Remember off; keeping off clears them; the main window's position")

-- F84 TEST-c items 1 and 2 (N1, N2): a bottom tab parks the profession
-- (session kept, state kept); Back brings it back; the park ends on the
-- close event and when the main window closes (closing the session); the
-- main window's strip is plain buttons on WoW: Forever and opens a
-- profession by skill line; the tabs' content starts below it
do
    local PB = ProfBuddy
    local TSF, UI = PB.TradeSkillFrame, PB.UI
    local st = TSF.state
    local function open() C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH() end
    local function closes() local n = 0; for _, c in ipairs(TS_CALLS) do if c == "CloseTradeSkill" then n = n + 1 end end; return n end
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    C_TradeSkillUI.CloseTradeSkill(); FLUSH()
    EXPECT(UI.profStrip and UI.profStrip.secure == false and UI.backBtn, "no plain strip or Back button in the main window")
    EXPECT(UI.CONTENT_TOP == 52, "tab content not below the strip")
    EXPECT(UI.profStrip.byName.Leatherworking and not UI.profStrip.byName["Find Minerals"] and not UI.profStrip.byName.Poisons,
           "the plain strip kept a cast-only profession")
    open()
    st.filterDiff = "No Gray"
    TSF:RefreshRecipeList()
    local before = closes()
    TSF.navTabs[1]:GetScript("OnClick")(TSF.navTabs[1])        -- Characters
    FLUSH()
    EXPECT(not TSF.frame:IsShown() and UI.frame:IsShown(), "bottom tab: profession not parked or main window not shown")
    EXPECT(closes() == before and TS.open == "Leatherworking", "parking closed the game's session")
    EXPECT(TSF._parked and TSF._parked.prof == "Leatherworking" and UI.backBtn:IsShown()
           and UI.backBtn:GetText() == "Back to Leatherworking", "no Back button: " .. tostring(UI.backBtn:GetText()))
    EXPECT(UI.profStrip.byName.Leatherworking:IsShown(), "the strip has no Leatherworking icon")
    UI.backBtn:GetScript("OnClick")(UI.backBtn)
    FLUSH()
    EXPECT(TSF.frame:IsShown() and not UI.frame:IsShown() and st.filterDiff == "No Gray" and not TSF._parked,
           "Back did not bring the profession back as it was")
    -- the game closes the parked session: the park ends
    TSF.navTabs[2]:GetScript("OnClick")(TSF.navTabs[2])        -- Friends
    FLUSH()
    EXPECT(TSF._parked, "not parked from Friends")
    C_TradeSkillUI.CloseTradeSkill(); FLUSH()
    EXPECT(not TSF._parked and not UI.backBtn:IsShown(), "the park outlived the game's close event")
    -- closing the main window while parked closes the session (D2)
    open()
    TSF.navTabs[3]:GetScript("OnClick")(TSF.navTabs[3])        -- Guild
    FLUSH()
    EXPECT(TSF._parked and TS.open == "Leatherworking", "not parked from Guild")
    before = closes()
    UI:Hide()
    FLUSH()
    EXPECT(not TSF._parked and TS.open == nil and closes() == before + 1, "closing the main window left the session open")
    -- the strip opens a profession by skill line, and the main window goes
    UI:Show()
    FLUSH()
    local lw = UI.profStrip.byName.Leatherworking
    lw:GetScript("OnClick")(lw)
    TS_LIST_READY(); FLUSH()
    EXPECT(TS.open == "Leatherworking" and TSF.frame:IsShown() and not UI.frame:IsShown(),
           "the main window's Leatherworking icon did not open it")
    -- WoW: Forever: the main window is never locked in combat
    local keepICL = InCombatLockdown
    InCombatLockdown = function() return true end
    EXPECT(not UI:Locked(), "main window locked in combat on WoW: Forever")
    InCombatLockdown = keepICL
    TSF.frame:Hide(); FLUSH()
end
print("  PASS F84 TEST-c: a bottom tab parks the profession (session and state kept), Back brings it back, the park ends on the close event and closing the main window closes the session; the main window's plain strip opens a profession; content below the strip")

-- F85 TEST-c item 6 (G1): a guildmate's profession with no recipes: PB
-- asks, the icon reads as pending, and the profession opens when the
-- reply arrives, once; no answer says so after the wait; stored recipes
-- open at once and still ask
do
    local PB = ProfBuddy
    local GP, C, S = PB.GuildPanel, PB.Comm, PB.db
    local opened, asked = {}, {}
    local keepReq, keepOpen = C.RequestGuildSync, PB.TradeSkillFrame.OpenWithCharacter
    C.RequestGuildSync = function(_, key) asked[#asked + 1] = key end
    PB.TradeSkillFrame.OpenWithCharacter = function(_, key, prof) opened[#opened + 1] = key .. "|" .. prof end
    local HIR = PB:NormKey("Hircus Stone")
    S.characters[HIR] = nil
    PRINTS = {}
    EXPECT(GP:AskThenOpen(HIR, "Tailoring") == false and #asked == 1 and #opened == 0, "no recipes: did not ask, or opened")
    EXPECT(PRINTED("Asked Hircus Stone for their Tailoring recipes. They open when they arrive."), "no asked line")
    EXPECT(GP:IsPending(HIR, "Tailoring") and not GP:IsPending(HIR, "Cooking"), "not pending")
    S.characters[HIR] = { isRemote = true, lastSync = time(), professions = { Tailoring = { skillLevel = 80,
        recipes = { ["Bolt of Linen Cloth"] = true } } } }
    C:NotifyUIRefresh()
    C:NotifyUIRefresh()
    EXPECT(#opened == 1 and opened[1] == HIR .. "|Tailoring" and not GP:IsPending(HIR, "Tailoring"),
           "the reply did not open the profession once: " .. #opened)
    -- stored recipes: opens at once and still asks
    opened, asked = {}, {}
    EXPECT(GP:AskThenOpen(HIR, "Tailoring") == true and #opened == 1 and #asked == 1, "stored recipes did not open at once")
    -- nobody answers: one line after the wait, then not pending
    S.characters[HIR] = nil
    GP:AskThenOpen(HIR, "Tailoring")
    PRINTS = {}
    FLUSH()
    EXPECT(PRINTED("Hircus Stone didn't answer (offline or not running ProfessionBuddy).") and not GP:IsPending(HIR, "Tailoring"),
           "no line when nobody answers")
    C.RequestGuildSync, PB.TradeSkillFrame.OpenWithCharacter = keepReq, keepOpen
end
print("  PASS F85 TEST-c: G1, a guildmate's profession with no recipes asks, shows as pending, opens when the reply arrives (once); no answer says so; stored recipes open at once and still ask")

-- F86 TEST-c item 8 (G2): the background fill asks online guildmates who
-- run PB and have a profession page, no recipes first then the oldest,
-- one every FILL_GAP seconds, each once; skips fresh, offline, asked in
-- the last FILL_RETRY, and anyone pulled meanwhile; off with the setting;
-- starts on a roster change
do
    local PB = ProfBuddy
    local GP, C, S = PB.GuildPanel, PB.Comm, PB.db
    local keep = { IsInGuild = IsInGuild, GetNumGuildMembers = GetNumGuildMembers, GetGuildRosterInfo = GetGuildRosterInfo }
    local roster = {
        { "Amy Stitch", true }, { "Ben Hide", true }, { "Cal Fresh", true },
        { "Dot Away", false }, { "Eli Herb", true },
    }
    IsInGuild = function() return true end
    GetNumGuildMembers = function() return #roster end
    GetGuildRosterInfo = function(i) return roster[i][1], "Member", 1, 20, nil, nil, nil, nil, roster[i][2] end
    C._guildSet = nil
    local K = {}
    for _, r in ipairs(roster) do K[r[1]] = PB:NormKey(r[1]) end
    local now = time()
    local function tailor(recipes, at)
        return { isRemote = true, lastSync = at, professions = { Tailoring = { skillLevel = 80,
            recipes = recipes and { ["Bolt of Linen Cloth"] = true } or nil } } }
    end
    S.characters[K["Amy Stitch"]] = tailor(false, 0)                 -- no recipes yet
    S.characters[K["Ben Hide"]]   = tailor(true, now - 13 * 3600)     -- old
    S.characters[K["Cal Fresh"]]  = tailor(true, now - 3600)          -- fresh
    S.characters[K["Dot Away"]]   = tailor(false, 0)                  -- offline
    S.characters[K["Eli Herb"]]   = { isRemote = true, professions = {} }   -- runs PB, no professions
    local asked = {}
    local keepReq = C.RequestGuildSync
    C.RequestGuildSync = function(_, key) asked[#asked + 1] = key end
    GP._fillAsked, GP._fill, GP._lastFill, GP._fillTimer = {}, nil, nil, nil
    EXPECT(PB.db.settings.guildKeepRecipes == true, "the setting is not on by default")
    local q = GP:FillQueue()
    EXPECT(#q == 2 and q[1].key == K["Amy Stitch"] and q[2].key == K["Ben Hide"],
           "fill order: " .. #q .. " " .. tostring(q[1] and q[1].key) .. " " .. tostring(q[2] and q[2].key))
    GP:StartFill()
    EXPECT(#asked == 1 and asked[1] == K["Amy Stitch"] and GP._fill, "the fill did not ask the first guildmate at once")
    FLUSH()
    EXPECT(#asked == 2 and asked[2] == K["Ben Hide"] and not GP._fill and #GP._lastFill.asked == 2,
           "the fill did not go on to the next, or did not end")
    -- asked in the last FILL_RETRY: not again
    asked = {}
    GP:StartFill(); FLUSH()
    EXPECT(#asked == 0, "the fill asked the same guildmates again at once")
    -- pulled meanwhile (a click): skipped as fresh
    GP._fillAsked = {}
    GP:StartFill()
    S.characters[K["Ben Hide"]].lastSync = time()
    FLUSH()
    EXPECT(#asked == 1 and GP._lastFill.skipped[1] and GP._lastFill.skipped[1].why == "fresh", "a guildmate pulled meanwhile was asked")
    -- the setting off: nothing
    GP._fillAsked, asked = {}, {}
    PB.db.settings.guildKeepRecipes = false
    GP:StartFill(); FLUSH()
    EXPECT(#asked == 0, "the fill ran with the setting off")
    PB.db.settings.guildKeepRecipes = true
    -- a roster change starts one after the delay
    S.characters[K["Ben Hide"]].lastSync = now - 13 * 3600
    FIRE("GUILD_ROSTER_UPDATE")
    FLUSH()
    EXPECT(#asked == 2, "a roster change did not start a fill: " .. #asked)
    C.RequestGuildSync = keepReq
    for k, v in pairs(keep) do _G[k] = v end
    C._guildSet = nil
    for _, key in pairs(K) do S.characters[key] = nil end
    GP._fillAsked, GP._fill, GP._fillTimer = {}, nil, nil
end
print("  PASS F86 TEST-c: G2, the background fill asks online PB guildmates with a profession page, no recipes first then the oldest, one at a time, each once; skips fresh, offline, recently asked and pulled-meanwhile; off with the setting; starts on a roster change")

-- F87 TEST-c items 4 and 5: a Waylaid Supplies crate's and a
-- Craftsman's Writ's tooltip show the fill cost from Prices.lua, "?"
-- without a price, the writ's own auction price, and the gray rewards
-- line; nothing with Show prices off; the baked tables are well-formed
do
    local PB = ProfBuddy
    local P, S = PB.Prices, PB.db.settings
    local n, ok = 0, true
    for crate, e in pairs(PB.Waylaid or {}) do
        n = n + 1
        if not (type(e[1]) == "number" and e[2] >= 1 and e[3] > 0 and type(e[4]) == "string" and e[4] ~= "") then ok = false end
    end
    EXPECT(n == 104 and ok and PB.Waylaid[210771][1] == 2840 and PB.Waylaid[210771][2] == 20, "Waylaid table: " .. n)
    local w = 0
    for _, e in pairs(PB.Writs or {}) do w = w + 1; if not (e[1] > 0 and e[2] >= 1 and e[3] > 0 and type(e[4]) == "string" and e[4] ~= "") then ok = false end end
    EXPECT(w == 150 and ok and PB.Writs[264037][2] == 200, "Writs table: " .. w)
    -- every item post-call runs, as the game runs them
    local function post(tip)
        for _, c in ipairs(TOOLTIP_POSTCALLS) do if c.type == Enum.TooltipDataType.Item then c.fn(tip) end end
    end
    local function tipFor(id)
        local lines = {}
        local keepGD = TooltipUtil.GetDisplayedItem
        TooltipUtil.GetDisplayedItem = function() return "x", "|cffffffff|Hitem:" .. id .. "::::::::|h[x]|h|r" end
        rawset(GameTooltip, "AddLine", function(_, t) lines[#lines + 1] = tostring(t) end)
        rawset(GameTooltip, "AddDoubleLine", function(_, a, b) lines[#lines + 1] = tostring(a) .. " = " .. tostring(b) end)
        rawset(GameTooltip, "Show", function() end)
        post(GameTooltip)
        TooltipUtil.GetDisplayedItem = keepGD
        rawset(GameTooltip, "AddLine", nil); rawset(GameTooltip, "AddDoubleLine", nil); rawset(GameTooltip, "Show", nil)
        local plain = {}
        for _, l in ipairs(lines) do
            plain[#plain + 1] = (l:gsub("|T[^|]*|t", function(icon)
                return icon:find("GoldIcon") and "g" or icon:find("SilverIcon") and "s" or "c" end):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
        end
        return table.concat(plain, "\n")
    end
    P:ClearRecorded()
    local AUC = { [2840] = 30, [264037] = 4000 }
    local keepAuc = Auctionator
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return AUC[id] end,
                                   GetAuctionAgeByItemID = function() return 0 end } } }
    local t = tipFor(210771)
    EXPECT(t:find("Fill cost (ProfessionBuddy): = 6s", 1, true) and t:find("20 x ", 1, true)
           and t:find("Reward details: coming in a later update.", 1, true), "crate tooltip:\n" .. t)
    -- a writ: its item has no price here, and the writ's own auction price
    t = tipFor(264037)
    EXPECT(t:find("Fill cost (ProfessionBuddy): = ?", 1, true) and t:find("200 x ", 1, true)
           and t:find("Writ at auction = 40s", 1, true), "writ tooltip:\n" .. t)
    -- the item not loaded yet (m4ru, TEST-c4: "200 x item:8069"): the
    -- baked name
    local keepGII = GetItemInfo
    GetItemInfo = function(id, ...) if id == 8069 then return nil end; return keepGII(id, ...) end
    t = tipFor(264037)
    GetItemInfo = keepGII
    EXPECT(t:find("200 x Crafted Solid Shot", 1, true) and not t:find("item:", 1, true), "writ tooltip, item not loaded:\n" .. t)
    -- Show prices off: nothing
    S.showPrices = false
    t = tipFor(210771)
    EXPECT(not t:find("Fill cost", 1, true), "fill cost with Show prices off")
    S.showPrices = true
    -- an ordinary item: nothing
    EXPECT(not tipFor(2840):find("Fill cost", 1, true), "fill cost on an ordinary item")
    Auctionator = keepAuc
end
print("  PASS F87 TEST-c: Waylaid Supplies and Craftsman's Writs tooltips: fill cost from Prices.lua, ? without a price, the writ's own auction price, the rewards-later line; the baked item name before the item loads; off with Show prices; the baked tables")

-- F88 TEST-c rebuild: vendor prices only from vendors placed in the world
-- (VMaNGOS 17078, unplaced, was the only seller of Heavy Runecloth
-- Bandage); recipe names wrap to two lines at most
do
    local P = ProfBuddy.Prices
    EXPECT(P:VendorBuy(14530) == nil and P:VendorBuy(2320) == 10, "Forever vendor table")
    local src = assert(io.open(PB_BASE .. "/UI/TradeSkillFrame.lua")):read("*a"):gsub("\r\n", "\n")
    EXPECT(src:find("nameText:SetMaxLines(2)", 1, true), "recipe names not capped at two lines")
end
print("  PASS F88 TEST-c: vendor prices only from placed vendors; recipe names at most two lines")

-- F89 TEST-c2: m4ru's TBC Anniversary run, step A6: the /pb window came
-- back where he dragged it after a /reload with keeping off (the game's
-- own layout cache). A drag clears the game's mark; with nothing kept the
-- first open is the middle of the screen. Step 14: Back sits at the right
-- end of the icon row, the icons at the left.
local function F89()
    local PB = ProfBuddy
    local UI, S = PB.UI, PB.db.settings
    local M = UI.frame
    if M:IsShown() then M:Hide() end
    -- a drag: the game's mark is cleared at its end
    M:GetScript("OnDragStart")(M)
    EXPECT(M:IsUserPlaced(), "harness: StartMoving did not mark the window")
    M:GetScript("OnDragStop")(M)
    EXPECT(not M:IsUserPlaced(), "a drag left the window marked as placed by you")
    -- keeping off, and the game put it back from an older build's drag
    S.keepWindowState = false
    rawset(M, "_userPlaced", true)
    M:ClearAllPoints(); M:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 40, 700)
    rawset(M, "_pbPosRestored", false)
    UI._livePos = nil   -- a fresh session: no window has been placed yet
    UI:Show()
    local lp = rawget(M, "_lastPoint")
    EXPECT(lp and lp[1] == "CENTER" and rawget(M, "_points") == 1 and not M:IsUserPlaced(),
           "keeping off: the first open is not the middle: " .. tostring(lp and lp[1]))
    -- moved during the session: the next open keeps it there
    M:Hide()
    M:ClearAllPoints(); M:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 40, 700)
    UI:Show()
    lp = rawget(M, "_lastPoint")
    EXPECT(lp and lp[1] == "TOPLEFT", "a second open moved the window")
    M:Hide()
    S.keepWindowState = true
    -- Back at the right end of the row, the icons from the left
    local bp = rawget(UI.backBtn, "_lastPoint")
    EXPECT(bp and bp[1] == "TOPRIGHT" and bp[3] == "TOPRIGHT" and bp[4] == -12,
           "Back not at the right end of the row: " .. tostring(bp and bp[1]))
    local cp = rawget(UI.profStrip.container, "_lastPoint")
    EXPECT(cp and cp[1] == "TOPLEFT" and cp[4] == 12, "icons not from the left: " .. tostring(cp and cp[4]))
end
F89()
print("  PASS F89 TEST-c2: a drag clears the game's placed-by-you mark; keeping off opens the window in the middle once per session; Back at the right end of the icon row")

-- F90 TEST-c2: m4ru's TBC Anniversary run, step B5: Settings opened with
-- the main window's gear while a profession was parked closed the main
-- window, which ended the park, and Back was gone on the way back. The
-- way to Settings and back keeps the park; Settings closed with its X
-- ends it and closes the session (decision D2).
local function F90()
    local PB = ProfBuddy
    local TSF, UI = PB.TradeSkillFrame, PB.UI
    local function open() C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH() end
    local function closes() local n = 0; for _, c in ipairs(TS_CALLS) do if c == "CloseTradeSkill" then n = n + 1 end end; return n end
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    if UI.frame:IsShown() then UI.frame:Hide(); FLUSH() end
    C_TradeSkillUI.CloseTradeSkill(); FLUSH()
    open()
    TSF.navTabs[1]:GetScript("OnClick")(TSF.navTabs[1])        -- Characters
    FLUSH()
    EXPECT(TSF._parked and UI.backBtn:IsShown(), "not parked from Characters")
    local before = closes()
    UI.gearBtn:GetScript("OnClick")(UI.gearBtn)
    FLUSH()
    EXPECT(TSF.settingsPanel:IsShown() and TSF.frame:IsShown() and not UI.frame:IsShown(), "the gear did not open Settings")
    EXPECT(TSF._parked and TS.open == "Leatherworking" and closes() == before, "opening Settings ended the park")
    -- the setting he changed, then back to the main window
    PB.db.settings.showAllProfessions = true
    TSF:UpdateProfessionTabs()
    TSF:CloseSettings()
    FLUSH()
    EXPECT(UI.frame:IsShown() and not TSF.frame:IsShown(), "Settings did not go back to the main window")
    EXPECT(TSF._parked and UI.backBtn:IsShown() and UI.backBtn:GetText() == "Back to Leatherworking"
           and TS.open == "Leatherworking" and closes() == before, "Back gone after Settings")
    PB.db.settings.showAllProfessions = false
    TSF:UpdateProfessionTabs()
    UI.backBtn:GetScript("OnClick")(UI.backBtn)
    FLUSH()
    EXPECT(TSF.frame:IsShown() and not TSF._parked and TS.open == "Leatherworking", "Back after Settings did not bring it back")
    -- the same through /pb settings
    TSF.navTabs[1]:GetScript("OnClick")(TSF.navTabs[1])
    FLUSH()
    SlashCmdList.PROFBUDDY("settings")
    FLUSH()
    EXPECT(TSF.settingsPanel:IsShown() and TSF._parked, "/pb settings ended the park")
    TSF:CloseSettings()
    FLUSH()
    EXPECT(UI.frame:IsShown() and TSF._parked and UI.backBtn:IsShown(), "Back gone after /pb settings")
    UI.backBtn:GetScript("OnClick")(UI.backBtn)
    FLUSH()
    -- Settings closed with its X while parked: the session closes (D2)
    TSF.navTabs[1]:GetScript("OnClick")(TSF.navTabs[1])
    FLUSH()
    UI.gearBtn:GetScript("OnClick")(UI.gearBtn)
    FLUSH()
    before = closes()
    TSF.frame:Hide()
    FLUSH()
    EXPECT(not TSF._parked and TS.open == nil and closes() == before + 1, "Settings closed with the X left a hidden session open")
    TSF:RestoreContentPanels()
    if TSF.settingsPanel:IsShown() then TSF.settingsPanel:Hide() end
end
F90()
print("  PASS F90 TEST-c2: Settings from the main window's gear or /pb settings keeps a parked profession and its Back; Settings closed with the X ends the park and closes the session")

-- F91 TEST-c4: the parked profession's own icon in the main window works
-- as Back (m4ru); with keeping on and nothing saved yet, the first open
-- leaves the window where it is (a 2.0.2 window the game kept in place
-- would otherwise jump to the middle once after updating)
local function F91()
    local PB = ProfBuddy
    local TSF, UI, S = PB.TradeSkillFrame, PB.UI, PB.db.settings
    local function open() C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH() end
    local function closes() local n = 0; for _, c in ipairs(TS_CALLS) do if c == "CloseTradeSkill" then n = n + 1 end end; return n end
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    if UI.frame:IsShown() then UI.frame:Hide(); FLUSH() end
    C_TradeSkillUI.CloseTradeSkill(); FLUSH()
    local cover, lw = UI.parkedTab, UI.profStrip.byName.Leatherworking
    EXPECT(cover and not cover:IsShown(), "the cover shows with nothing parked")
    open()
    TSF.navTabs[1]:GetScript("OnClick")(TSF.navTabs[1])        -- Characters
    FLUSH()
    EXPECT(TSF._parked and cover:IsShown() and rawget(cover, "_allPoints") == lw,
           "no button over the parked Leatherworking icon")
    local opened = 0
    local keepOpen = C_TradeSkillUI.OpenTradeSkill
    C_TradeSkillUI.OpenTradeSkill = function(...) opened = opened + 1; return keepOpen(...) end
    local before = closes()
    cover:GetScript("OnClick")(cover)
    FLUSH()
    C_TradeSkillUI.OpenTradeSkill = keepOpen
    EXPECT(TSF.frame:IsShown() and not UI.frame:IsShown() and not TSF._parked and TS.open == "Leatherworking"
           and closes() == before and opened == 0, "the parked icon did not work as Back")
    -- the park ends on the game's close event: the cover goes
    TSF.navTabs[2]:GetScript("OnClick")(TSF.navTabs[2])        -- Friends
    FLUSH()
    EXPECT(cover:IsShown(), "no cover when parked from Friends")
    C_TradeSkillUI.CloseTradeSkill(); FLUSH()
    EXPECT(not TSF._parked and not cover:IsShown(), "the cover outlived the park")
    -- another profession's icon is not covered
    EXPECT(not (cover:IsShown() and rawget(cover, "_allPoints") ~= lw), "the cover sits over another icon")
    UI.frame:Hide(); FLUSH()
    -- keeping on, nothing saved: the first open leaves the window put
    local M = UI.frame
    local key = PB:PlayerKey()
    if PB.db.windows[key] then PB.db.windows[key].pos = nil end
    S.keepWindowState = true
    rawset(M, "_userPlaced", true)
    M:ClearAllPoints(); M:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 40, 700)
    rawset(M, "_pbPosRestored", false)
    UI._livePos = nil   -- a fresh session
    UI:Show()
    local lp = rawget(M, "_lastPoint")
    EXPECT(lp and lp[1] == "TOPLEFT" and lp[4] == 40 and rawget(M, "_points") == 1 and not M:IsUserPlaced(),
           "keeping on, nothing saved: the window moved on its first open: " .. tostring(lp and lp[1]))
    M:Hide()
end
F91()
print("  PASS F91 TEST-c4: the parked profession's icon in the main window works as Back, gone when the park ends; keeping on with nothing saved leaves the window where it is")

-- F92 TEST-c6: m4ru's TEST-c5 run on TBC Anniversary: in combat, a bottom
-- tab tried to hide the profession window and the game blocked it
-- (ADDON_ACTION_BLOCKED on ProfBuddyTradeSkillFrame:Hide()). The harness
-- now blocks what the game blocks (forever_env.lua, BLOCKED). Every way PB
-- shows, hides or moves the profession window, done in combat: nothing is
-- blocked, chat says what opens when combat ends, and it does then.
local function F92()
    local PB = ProfBuddy
    local TSF, UI = PB.TradeSkillFrame, PB.UI
    local keepICL = InCombatLockdown
    local function fight(on) InCombatLockdown = on and function() return true end or keepICL end
    local function open() C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH() end
    local function clean()
        fight(false)
        if TSF.settingsPanel and TSF.settingsPanel:IsShown() then TSF:CloseSettings() end
        if TSF.frame:IsShown() then TSF.frame:Hide() end
        if UI.frame:IsShown() then UI.frame:Hide() end
        C_TradeSkillUI.CloseTradeSkill(); FLUSH()
        BLOCKED = {}
    end
    local function ended() fight(false); FIRE("PLAYER_REGEN_ENABLED"); FLUSH() end
    local function ok(label) EXPECT(#BLOCKED == 0, label .. ": the game would block " .. table.concat(BLOCKED, ", ")) end
    clean()
    -- the profession window holds secure buttons: the game protects it
    EXPECT(TSF.frame:IsProtected(), "harness: the profession window is not protected")
    -- the bottom tabs, each in combat
    local names = { "Characters", "Friends", "Guild", "Orders", "Shuffle", "Cooldowns" }
    for i, name in ipairs(names) do
        clean(); open()
        fight(true); PRINTS = {}
        TSF.navTabs[i]:GetScript("OnClick")(TSF.navTabs[i]); FLUSH()
        ok(name .. " tab in combat")
        EXPECT(TSF.frame:IsShown() and not TSF._parked and PRINTED(name .. " opens when combat ends."),
               name .. " tab in combat: no wait, or something moved")
        ended()
        ok(name .. " tab after combat")
        EXPECT(not TSF.frame:IsShown() and TSF._parked and UI.frame:IsShown(), name .. " did not open when combat ended")
        EXPECT(UI.frame.tabs[UI.activeTab].name == name:lower(), name .. " opened the main window on tab " .. tostring(UI.frame.tabs[UI.activeTab].name))
    end
    -- /pb, /pb friends with the profession window open
    -- every one parks it, as each does out of combat (2.2.0: /pb and /pb
    -- friends closed it until TEST-a6)
    local parks = { [""] = true, friends = true, chars = true, guild = true, orders = true,
                    shuffle = true, cooldowns = true }
    for _, cmd in ipairs({ "", "friends", "chars", "guild", "orders", "shuffle", "cooldowns" }) do
        clean(); open()
        fight(true); PRINTS = {}
        SlashCmdList.PROFBUDDY(cmd); FLUSH()
        ok("/pb " .. cmd .. " in combat")
        EXPECT(TSF.frame:IsShown() and PRINTED("when combat ends."), "/pb " .. cmd .. " in combat: no wait")
        ended()
        ok("/pb " .. cmd .. " after combat")
        EXPECT(not TSF.frame:IsShown() and UI.frame:IsShown(), "/pb " .. cmd .. " did not open when combat ended")
        EXPECT((TSF._parked and true or false) == parks[cmd], "/pb " .. cmd .. " after combat: parked " .. tostring(TSF._parked ~= nil))
    end
    -- Settings: from the profession window it changes in place; from the
    -- main window it waits, opening and closing
    clean(); open()
    fight(true)
    SlashCmdList.PROFBUDDY("settings"); FLUSH()
    ok("/pb settings in the profession window in combat")
    EXPECT(TSF.settingsPanel:IsShown(), "Settings did not open in place")
    TSF:ToggleSettings(); FLUSH()
    ok("closing Settings in the profession window in combat")
    clean()
    UI:Show(); FLUSH()
    fight(true); PRINTS = {}
    UI.gearBtn:GetScript("OnClick")(UI.gearBtn); FLUSH()
    ok("the main window's gear in combat")
    EXPECT(UI.frame:IsShown() and not TSF.frame:IsShown() and PRINTED("Settings open when combat ends."), "the gear in combat: no wait")
    ended()
    EXPECT(TSF.settingsPanel:IsShown() and TSF.frame:IsShown() and not UI.frame:IsShown(), "Settings did not open when combat ended")
    fight(true); PRINTS = {}
    TSF:CloseSettings(); FLUSH()
    ok("closing Settings to the main window in combat")
    EXPECT(TSF.frame:IsShown() and PRINTED("Settings close when combat ends."), "closing Settings in combat: no wait")
    ended()
    EXPECT(not TSF.frame:IsShown() and UI.frame:IsShown(), "Settings did not go back to the main window after combat")
    clean()
    UI:Show(); FLUSH()
    fight(true)
    SlashCmdList.PROFBUDDY("settings"); FLUSH()
    ok("/pb settings from the main window in combat")
    EXPECT(UI.frame:IsShown() and not TSF.frame:IsShown(), "/pb settings in combat closed the main window with nothing to show")
    ended()
    EXPECT(TSF.settingsPanel:IsShown() and not UI.frame:IsShown(), "/pb settings did not open when combat ended")
    -- /pb settings with no window open
    clean()
    fight(true); PRINTS = {}
    SlashCmdList.PROFBUDDY("settings"); FLUSH()
    ok("/pb settings with no window open, in combat")
    EXPECT(not TSF.frame:IsShown() and PRINTED("Settings open when combat ends."), "/pb settings, no window, in combat: no wait")
    ended()
    EXPECT(TSF.settingsPanel:IsShown() and TSF.frame:IsShown(), "/pb settings did not open when combat ended")
    -- another character's recipes and read-only lists, from a hidden
    -- window (a guildmate's arriving by themselves comes this way too)
    clean()
    fight(true); PRINTS = {}
    TSF:OpenWithCharacter(PB:PlayerKey(), "Leatherworking"); FLUSH()
    ok("a character's recipes in combat")
    EXPECT(not TSF.frame:IsShown() and PRINTED("Leatherworking opens when combat ends."), "a character's recipes in combat: no wait")
    ended()
    EXPECT(TSF.frame:IsShown(), "a character's recipes did not open when combat ended")
    clean()
    fight(true)
    TSF:OpenWithStatic("Tailoring"); FLUSH()
    ok("a read-only list in combat")
    EXPECT(not TSF.frame:IsShown(), "a read-only list showed in combat")
    ended()
    EXPECT(TSF.frame:IsShown() and TSF.state._isStaticView, "a read-only list did not open when combat ended")
    -- with the window open, another list changes in place
    fight(true)
    TSF:OpenWithStatic("Blacksmithing"); FLUSH()
    ok("another read-only list, in place, in combat")
    TSF:OpenWithCharacter(PB:PlayerKey(), "Leatherworking"); FLUSH()
    ok("a character's recipes, in place, in combat")
    -- your own profession, asked to open on a hidden window in combat
    clean(); open()
    TSF._keepSession = true; TSF.frame:Hide(); TSF._keepSession = nil; FLUSH()
    fight(true); PRINTS = {}
    TSF:OpenWith("Leatherworking", 100, 300, false); FLUSH()
    ok("your profession opening on a hidden window in combat")
    EXPECT(not TSF.frame:IsShown() and PRINTED("opens when combat ends."), "your profession in combat: no wait")
    ended()
    EXPECT(TSF.frame:IsShown(), "your profession did not open when combat ended")
    -- dragging it, and PB closing it, in combat
    fight(true)
    TSF.frame:GetScript("OnDragStart")(TSF.frame)
    TSF.frame:GetScript("OnDragStop")(TSF.frame)
    ok("dragging the profession window in combat")
    PRINTS = {}
    TSF:Hide(); FLUSH()
    ok("PB closing the profession window in combat")
    EXPECT(TSF.frame:IsShown() and PRINTED("The profession window closes when combat ends."), "closing in combat: no wait")
    ended()
    EXPECT(not TSF.frame:IsShown(), "the profession window did not close when combat ended")
    -- the bottom-tab park itself, called in combat: nothing moves
    clean(); open()
    fight(true)
    TSF:HideForMain(); FLUSH()
    ok("HideForMain in combat")
    EXPECT(TSF.frame:IsShown() and not TSF._parked, "HideForMain parked in combat")
    -- the window's X or Escape in combat (the game's own close): what PB
    -- does after it is allowed
    GAME_CLOSE(TSF.frame); FLUSH()
    ok("the profession window's X in combat")
    EXPECT(not TSF.frame:IsShown(), "harness: GAME_CLOSE did not close it")
    ended()
    ok("after the X in combat")
    clean()
end
F92()
print("  PASS F92 TEST-c6: in combat, the bottom tabs, /pb and its tab commands, Settings from either window, a character's recipes, read-only lists, dragging, PB closing the profession window, and its X: nothing the game blocks, a chat line, and each runs when combat ends")

-- F93 TEST-c6: m4ru's TEST-c6 run: Leatherworking open in combat, the
-- game's list update redrew the craft bar and the game blocked its Show:
-- the secure Enchant button was anchored to it, which protects it too.
-- The harness protects what the game protects (secure frames, the frames
-- holding them, the frames they are anchored to) and blocks the calls
-- Blizzard's API documentation marks protected. In combat, every visible
-- button of the profession window, its Settings, and each main window tab
-- is clicked and the game's update events fire: nothing may be blocked,
-- and no click may error.
local function F93()
    local PB = ProfBuddy
    local TSF, UI = PB.TradeSkillFrame, PB.UI
    local function clean()
        if TSF.settingsPanel and TSF.settingsPanel:IsShown() then TSF:CloseSettings() end
        if TSF.frame:IsShown() then TSF.frame:Hide() end
        if UI.frame:IsShown() then UI.frame:Hide() end
        C_TradeSkillUI.CloseTradeSkill(); FLUSH(); FIRE("PLAYER_REGEN_ENABLED"); FLUSH()
    end
    local function none(tag, sites, errs)
        EXPECT(#sites == 0, tag .. ": the game would block:\n  " .. table.concat(sites, "\n  "))
        EXPECT(#errs == 0, tag .. ": a click errored:\n  " .. table.concat(errs, "\n  "))
    end
    local function open() C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH() end
    clean(); open()
    none("the profession window", COMBAT_SWEEP({ TSF.frame, TSF.calcPanel },
        { "TRADE_SKILL_LIST_UPDATE", "TRADE_SKILL_DATA_SOURCE_CHANGED", "BAG_UPDATE_DELAYED" }))
    clean(); open(); TSF:OpenSettings("profession"); FLUSH()
    none("Settings", COMBAT_SWEEP({ TSF.frame }, {}))
    for i = 1, #UI.frame.tabs do
        clean(); UI:Show(); UI:SelectTab(i); FLUSH()
        none("the main window, tab " .. i, COMBAT_SWEEP({ UI.frame }, {}))
    end
    clean()
end
F93()
print("  PASS F93 TEST-c6: in combat, every visible button of the profession window, its Settings, and each main window tab, and the game's update events: nothing the game blocks (its documented protected calls, on secure frames, their holders, and frames they're anchored to), no errors")

-- F94 2.1.1: a craft that makes more than one (Hircus: Smelt Bronze
-- makes 2 bars and PB didn't say). The count from the game's spell table
-- (tools/yield_db.py) on the detail panel's icon, after the category, and
-- in Can make; a random amount as a range, "priced as" the middle.
local function F94()
    local PB = ProfBuddy
    local TSF, P, RDB = PB.TradeSkillFrame, PB.Prices, PB.RecipeDB
    local st = TSF.state
    local cd = RDB.data.Engineering["Coarse Dynamite"]
    EXPECT(cd.yield == 2 and cd.yieldMin == 1 and cd.yieldMax == 3, "Coarse Dynamite's range in the data")
    EXPECT(RDB.data.Mining["Smelt Bronze"].yield == 2, "Smelt Bronze makes 2 in the data")
    EXPECT(RDB.data.Engineering["Handful of Copper Bolts"].yield == nil, "Handful of Copper Bolts makes 1")
    local function open() C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH() end
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    open()
    -- a known craft that makes 2, 3 of them in the bags' worth
    local fake = { name = "Cured Rugged Hide", isKnown = true, numAvail = 3, itemID = 15407, spellID = 19047,
                   category = "Leather" }
    table.insert(st.recipes, 1, fake)
    st.selected = fake.name
    TSF:RefreshDetailPanel()
    EXPECT(TSF.detCount:GetText() == "2", "the icon count: " .. tostring(TSF.detCount:GetText()))
    EXPECT((TSF.detCat:GetText() or ""):find("Makes 2", 1, true), "no Makes 2: " .. tostring(TSF.detCat:GetText()))
    EXPECT((TSF.detCanMake:GetText() or ""):find("Can make: 3 (6)", 1, true), "Can make: " .. tostring(TSF.detCanMake:GetText()))
    -- one item: no count anywhere
    local one = { name = "Light Armor Kit", isKnown = true, numAvail = 4, itemID = 2304, spellID = 2152, category = "Armor Kit" }
    table.insert(st.recipes, 1, one)
    st.selected = one.name
    TSF:RefreshDetailPanel()
    EXPECT(TSF.detCount:GetText() == "" and not (TSF.detCat:GetText() or ""):find("Makes", 1, true)
           and (TSF.detCanMake:GetText() or ""):find("Can make: 4|r", 1, true), "a single item shows a count")
    -- a random amount: a range everywhere, "priced as" the middle on the
    -- Category line, no mark on the price line
    local keepProf = st.profName
    st.profName = "Engineering"
    local made = TSF:Made({ name = "Coarse Dynamite" })
    EXPECT(made and made.text == "1-3" and made.mid == 2, "Coarse Dynamite's range")
    local dyn = { name = "Coarse Dynamite", isKnown = true, numAvail = 2, itemID = 4365, spellID = 3931, category = "Explosives" }
    table.insert(st.recipes, 1, dyn)
    st.selected = dyn.name
    TSF:RefreshDetailPanel()
    EXPECT(TSF.detCount:GetText() == "1-3" and (TSF.detCanMake:GetText() or ""):find("Can make: 2 (2-6)", 1, true),
           "the range: " .. tostring(TSF.detCount:GetText()) .. " / " .. tostring(TSF.detCanMake:GetText()))
    local keepShowP = PB.db.settings.showPrices
    PB.db.settings.showPrices = true
    TSF:RefreshDetailPanel()
    EXPECT((TSF.detCat:GetText() or ""):find("Makes 1-3 (priced as 2)", 1, true), "no priced as: " .. tostring(TSF.detCat:GetText()))
    PB.db.settings.showPrices = false
    TSF:RefreshDetailPanel()
    EXPECT((TSF.detCat:GetText() or ""):find("Makes 1-3|r", 1, true) and not (TSF.detCat:GetText() or ""):find("priced", 1, true),
           "priced as with prices off: " .. tostring(TSF.detCat:GetText()))
    PB.db.settings.showPrices = keepShowP
    st.selected = fake.name
    PB.db.settings.showPrices = true
    TSF:RefreshDetailPanel()
    EXPECT(not (TSF.detCat:GetText() or ""):find("priced", 1, true), "a fixed count says priced as")
    PB.db.settings.showPrices = keepShowP
    st.selected = dyn.name
    st.profName = keepProf
    local keepAuc, keepAucOn, keepShow = Auctionator, PB.db.settings.priceAuctionator, PB.db.settings.showPrices
    PB.db.settings.priceAuctionator, PB.db.settings.showPrices = true, true
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return ({ [4365] = 50, [4364] = 5, [2589] = 1 })[id] end,
                                   GetAuctionAgeByItemID = function() return 0 end } } }
    local r = P:RecipeCost({ name = "Coarse Dynamite" }, "Engineering")
    EXPECT(r and r.yield == 2 and r.yieldMin == 1 and r.yieldMax == 3, "the price's range")
    local line = P:DetailText(r)
    EXPECT(line:find("Auction: ", 1, true) and line:find("Profit: ", 1, true) and not line:find("~", 1, true)
           and not line:find("about", 1, true), "a mark on the price line: " .. line)
    -- TEST-a4: fits() moves a whole piece down; without it, one line as
    -- before. The harness has no vendor price for it: give it the game's 75c
    r = setmetatable({ vendorSell = 75 }, { __index = r })
    local pc = P:DetailPieces(r)
    local flat = pc[1].text
    for i = 2, #pc do flat = flat .. pc[i].sep .. pc[i].text end
    EXPECT(#pc == 4 and pc[3].sep == ", " and pc[3].text:find("^vendor ") and P:DetailText(r) == flat and P:DetailText(r, function() return true end) == flat, "one line: " .. P:DetailText(r))
    local wrapped = P:DetailText(r, function(t) return not t:find("Profit", 1, true) end)
    EXPECT(wrapped == flat:gsub("   Profit: ", "\nProfit: "), "the profit moves down whole: " .. wrapped)
    local each = P:DetailText(r, function() return false end)
    EXPECT(select(2, each:gsub("\n", "")) == #pc - 1 and not each:find(", \n", 1, true) and not each:find("   ", 1, true),
           "a piece per line: " .. each)
    -- 2.1.1: the tooltip names one item's price when a craft makes more
    local function tipLines(res)
        local tip = CreateFrame("GameTooltip")
        rawset(tip, "_lines", {})
        P:FillTooltip(tip, res)
        local out = {}
        for _, l in ipairs(rawget(tip, "_lines")) do
            out[#out + 1] = (l:gsub("|T[^|]*CopperIcon[^|]*|t", "c"):gsub("|T[^|]*SilverIcon[^|]*|t", "s")
                :gsub("|T[^|]*GoldIcon[^|]*|t", "g"):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
        end
        return table.concat(out, "\n")
    end
    local t = tipLines(r)
    EXPECT(t:find("One item: 50c at auction, 75c from a vendor", 1, true), "one item's price: " .. t)
    local t1 = tipLines(setmetatable({ yield = 1, yieldMin = false }, { __index = r }))
    EXPECT(not t1:find("One item", 1, true), "one item's price on a craft that makes one: " .. t1)
    local tb = tipLines(setmetatable({ bop = true }, { __index = r }))
    EXPECT(tb:find("One item: 75c from a vendor", 1, true) and not tb:find("One item: 50c", 1, true), "BoP one item: " .. tb)
    r = P:RecipeCost({ name = "Cured Rugged Hide" }, "Leatherworking")
    EXPECT(r and r.yieldMin == nil and not P:DetailText(r):find("~", 1, true), "a fixed count marked")
    Auctionator, PB.db.settings.priceAuctionator, PB.db.settings.showPrices = keepAuc, keepAucOn, keepShow
    for _, e in ipairs({ fake, one, dyn }) do
        for i, x in ipairs(st.recipes) do if x == e then table.remove(st.recipes, i); break end end
    end
    st.selected = nil
    TSF.frame:Hide(); FLUSH()
end
F94()
print("  PASS F94 2.1.1: a craft that makes more than one: the count on the detail panel's icon, Makes after the category, Can make with the items (3 (6)), none for one item; a random amount as 1-3, Can make 2 (2-6), 'priced as 2' on the Category line, no mark on the price line; whole pieces of the price line wrap; the tooltip names one item's price; the data's counts and ranges")

-- F95 2.1.1 (m4ru 2026-11-11): Leatherworking open, a greyed-out
-- profession, then the Leatherworking icon did nothing: the game's session
-- stayed open behind the read-only list, and the game does nothing for
-- the profession already open. The list closes the session; the icon
-- opens it again with one click. A character's stored recipes the same.
local function F95()
    local TSF, S = ProfBuddy.TradeSkillFrame, ProfBuddyDB.settings
    local keepAll = S.showAllProfessions
    S.showAllProfessions = true
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    TS_REOPEN(165); TS_LIST_READY(); FLUSH()
    EXPECT(TSF.frame:IsShown() and TSF.state.profName == "Leatherworking", "Leatherworking did not open")
    TSF:UpdateProfessionTabs()
    local dim
    for _, t in pairs(TSF.profTabsByName) do if t._isUnknown and t:IsShown() and not dim then dim = t end end
    EXPECT(dim, "no greyed-out profession icon")
    dim:GetScript("PostClick")(dim); FLUSH()
    EXPECT(TSF.frame:IsShown() and TSF.state._isStaticView and TSF.state.profName == dim.profName,
           "the greyed-out profession: " .. tostring(TSF.state.profName))
    EXPECT(TS.open == nil, "the Leatherworking session stayed open behind " .. dim.profName)
    -- the game's close event can come a moment later: the list stays
    FIRE("TRADE_SKILL_CLOSE"); FLUSH()
    EXPECT(TSF.frame:IsShown() and TSF.state._isStaticView, "a late close event closed the read-only list")
    local lw = TSF.profTabsByName.Leatherworking
    lw:GetScript("PostClick")(lw); TS_LIST_READY(); FLUSH()
    EXPECT(TSF.frame:IsShown() and TSF.state.profName == "Leatherworking" and not TSF.state._isStaticView,
           "the Leatherworking icon after a greyed-out profession: " .. tostring(TSF.state.profName))
    -- a character's stored recipes, then the icon
    TSF:OpenWithCharacter(ProfBuddy:PlayerKey(), "Leatherworking"); FLUSH()
    EXPECT(TSF.frame:IsShown() and TSF.state._viewCharKey and TS.open == nil,
           "a character's recipes left the session open, or closed the window")
    lw:GetScript("PostClick")(lw); TS_LIST_READY(); FLUSH()
    EXPECT(TSF.frame:IsShown() and not TSF.state._viewCharKey and not TSF.state._isStaticView
           and TSF.state.profName == "Leatherworking", "the Leatherworking icon after a character's recipes")
    S.showAllProfessions = keepAll
    TSF:UpdateProfessionTabs()
    TSF.frame:Hide(); FLUSH()
end
F95()
print("  PASS F95 2.1.1: your open profession's icon, after a greyed-out profession or a character's stored recipes, opens it with one click (the list closes the game's session; the game does nothing for the one already open)")

-- F96 2.1.1 (Sushicats): a recipe that needs a crafting station shows it
-- with the tools, "Tool: Tanning Rack": green at one, red "(not nearby)"
-- when not (the game's GetRecipeRequirements on a known recipe of your
-- open profession), white where the game can't tell; the detail panel
-- follows you as you walk to one
local function F96()
    local TSF, st = ProfBuddy.TradeSkillFrame, ProfBuddy.TradeSkillFrame.state
    EXPECT(ProfBuddy.Stations and ProfBuddy.Stations[2249] == "Tanning Rack"
           and ProfBuddy.RecipeStations[1255075] == 2249, "no Tanning Rack for Mender's Leather Belt in the data")
    EXPECT(TSF:StationFor(1255075) == "Tanning Rack" and TSF:StationFor(2152) == nil, "StationFor")
    local function toolLines(entry)
        local tip, out = CreateFrame("GameTooltip"), {}
        rawset(tip, "AddLine", function(_, t, r, g, b) if t ~= " " then out[#out + 1] = { t, r, g, b } end end)
        TSF:AppendRodLine(tip, entry)
        return out
    end
    local belt = { name = "Mender's Leather Belt", spellID = 1255075, itemID = 252523, gameIndex = 1255075, isKnown = true }
    -- a read-only list: the game can't tell, white
    TSF:OpenWithStatic("Tailoring"); FLUSH()
    local l = toolLines(belt)
    EXPECT(#l == 1 and l[1][1] == "Tool: Tanning Rack" and l[1][2] == 1 and l[1][3] == 1, "read-only list: " .. tostring(l[1] and l[1][1]))
    -- your open Leatherworking: the game's check
    TS_REOPEN(165); TS_LIST_READY(); FLUSH()
    local met
    C_TradeSkillUI.GetRecipeRequirements = function(id)
        if id == 1255075 then return { { name = "Tanning Rack", met = met, type = 0 } } end
        return {}
    end
    met = false
    l = toolLines(belt)
    EXPECT(#l == 1 and l[1][1] == "Tool: Tanning Rack (not nearby)" and l[1][2] == 1 and l[1][3] == 0.4, "not nearby: " .. tostring(l[1] and l[1][1]))
    met = true
    l = toolLines(belt)
    EXPECT(#l == 1 and l[1][1] == "Tool: Tanning Rack" and l[1][2] == 0.4 and l[1][3] == 1, "at one: " .. tostring(l[1] and l[1][1]))
    -- someone else's linked profession: not your check
    st._isLinkedView = true
    EXPECT(TSF:StationMet(belt, "Tanning Rack") == nil, "a linked profession checked your station")
    st._isLinkedView = false
    -- a recipe with no station: no line
    EXPECT(#toolLines({ name = "Light Armor Kit", spellID = 2152, itemID = 2304, gameIndex = 2152, isKnown = true }) == 0, "a station line with none")
    -- the detail panel follows you (the box open: F93's sweep clicks its fold)
    ProfBuddyDB.settings.itemInfoFolded, ProfBuddyDB.settings.showItemInfo = false, true
    table.insert(st.recipes, 1, belt)
    st.selected = belt.name
    met = false
    rawset(TSF.embeddedTip, "_lines", {})
    TSF:RefreshDetailPanel()
    local function has(t) for _, x in ipairs(rawget(TSF.embeddedTip, "_lines")) do if x == t then return true end end end
    EXPECT(has("Tool: Tanning Rack (not nearby)"), "the detail panel: no (not nearby)")
    met = true
    rawset(TSF.embeddedTip, "_lines", {})
    TSF._stationTicker:GetScript("OnUpdate")(TSF._stationTicker, 1.1)
    EXPECT(has("Tool: Tanning Rack") and not has("Tool: Tanning Rack (not nearby)"), "the panel did not follow you to the station")
    -- unchanged: no refresh
    rawset(TSF.embeddedTip, "_lines", {})
    TSF._stationTicker:GetScript("OnUpdate")(TSF._stationTicker, 1.1)
    EXPECT(#rawget(TSF.embeddedTip, "_lines") == 0, "the panel refreshed with nothing changed")
    table.remove(st.recipes, 1)
    st.selected = nil
    C_TradeSkillUI.GetRecipeRequirements = nil
    TSF.frame:Hide(); FLUSH()
end
F96()
print("  PASS F96 2.1.1: a crafting station shows with the tools (Tanning Rack): white on a read-only list, red (not nearby) or green from the game's check on your open profession, none for a recipe without one; the detail panel follows you")

-- F97 2.2.0 TEST-a: the vendor shuffle (Skeleton). Prices.lua works out
-- a craft sold to a vendor; the Shuffle tab lists the ones a vendor pays
-- at least the minimum profit for, for you, your alts, friends and
-- guildmates, best first; the profession window has a Vendor shuffle View.
local function F97()
    local PB = ProfBuddy
    local P, SP, TSF, UI, S = PB.Prices, PB.ShufflePanel, PB.TradeSkillFrame, PB.UI, PB.db.settings
    local st = TSF.state
    local me = PB:PlayerKey()
    local chars = PB.db.characters
    local keepChars = {}
    for k, v in pairs(chars) do keepChars[k] = v end
    local keepContacts = PB.db.contacts
    local keepGuild = PB.Comm.IsGuildMember
    local keepGII, keepSpell = C_Item.GetItemInfo, C_Spell.GetSpellInfo
    local keepAuc, keepAucOn = Auctionator, S.priceAuctionator
    S.priceAuctionator = true
    local keepShow = S.showPrices
    S.showPrices = true
    local keepMine = chars[me] and chars[me].professions and chars[me].professions.Poisons
    -- the people
    chars["Altie-Realm"] = { professions = { Leatherworking = { recipes = {
        ["Handstitched Leather Belt"] = {}, ["Light Armor Kit"] = {} } } } }
    chars["Pal-Realm"] = { isRemote = true, professions = { Leatherworking = { recipes = {
        ["Handstitched Leather Belt"] = {} } } } }
    chars["Guildie-Realm"] = { isRemote = true, professions = { Leatherworking = { recipes = {
        ["Light Armor Kit"] = {} } } } }
    chars["Stranger-Realm"] = { isRemote = true, professions = { Leatherworking = { recipes = {
        ["Handstitched Leather Belt"] = {} } } } }
    chars[me].professions.Poisons = { recipes = { ["Instant Poison"] = {} } }
    PB.db.contacts = { ["Pal-Realm"] = { name = "Pal" } }
    PB.Comm.IsGuildMember = function(_, key) return key == "Guildie-Realm" end
    -- prices: Light Leather 30c at auction; Coarse Thread 10c, Dust of Decay
    -- 20c and Empty Vial 4c from vendors (baked); what a vendor pays
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return ({ [2318] = 30 })[id] end,
                                   GetAuctionAgeByItemID = function() return 0 end } } }
    -- the products' vendor prices; the materials load too (sell 0)
    local SELL = { [4237] = 400, [2304] = 20, [6947] = 224, [2318] = 0, [2320] = 0, [2928] = 0, [3371] = 0 }
    local LOADING = {}
    C_Item.GetItemInfo = function(id)
        if LOADING[id] then return nil end
        local sell = SELL[id]
        if not sell then return keepGII(id) end
        return "item" .. id, nil, 1, 5, 1, "Trade Goods", "x", 20, "", 1, sell, 7, 0, 0
    end
    C_Spell.GetSpellInfo = function(id) if id == 3753 then return { name = "Belt", castTime = 5000 } end end
    S.shuffleMinProfit = nil
    EXPECT(P:ShuffleMin() == 100 and P:ShuffleMinLabel(0) == "Any profit", "the default minimum is not 1s")

    -- the numbers
    local v = P:VendorShuffle({ name = "Handstitched Leather Belt" }, "Leatherworking")
    EXPECT(v and v.cost == 190 and v.sell == 400 and v.profit == 210 and v.seconds == 5.5
           and math.abs(v.perHour - 210 * 3600 / 5.5) < 0.01 and not v.fromVendors,
           "the belt: " .. tostring(v and v.cost) .. " " .. tostring(v and v.profit) .. " " .. tostring(v and v.seconds))
    v = P:VendorShuffle({ name = "Instant Poison" }, "Poisons")
    EXPECT(v and v.cost == 24 and v.profit == 200 and v.seconds == 1.5 and v.fromVendors,
           "the poison: " .. tostring(v and v.cost) .. " " .. tostring(v and v.seconds) .. " " .. tostring(v and v.fromVendors))
    v = P:VendorShuffle({ name = "Light Armor Kit" }, "Leatherworking")
    EXPECT(v and v.profit == -10, "the armor kit's loss")
    -- the count per craft, worded as the detail panel (2.1.1): a random
    -- amount reads "(makes 1-3, priced as 2)", a fixed one "(makes 2)"
    local function sellLine(vv)
        local tipLines = {}
        rawset(GameTooltip, "_lines", tipLines)
        SP:ShowRowTip({ _entry = { name = "x", prof = "Engineering", v = vv, who = {} } })
        rawset(GameTooltip, "_lines", nil)
        for _, l in ipairs(tipLines) do if l:find("^Vendor pays") then return l end end
    end
    local dyn = { cost = 10, sell = 150, profit = 140, perHour = 1, seconds = 2, yield = 2, yieldMin = 1, yieldMax = 3, parts = {} }
    EXPECT((sellLine(dyn) or ""):find("Vendor pays (makes 1-3, priced as 2)", 1, true), "random amount: " .. tostring(sellLine(dyn)))
    dyn.yieldMin, dyn.yieldMax = nil, nil
    EXPECT((sellLine(dyn) or ""):find("Vendor pays (makes 2)", 1, true), "fixed count: " .. tostring(sellLine(dyn)))
    dyn.yield = 1
    EXPECT((sellLine(dyn) or ""):find("^Vendor pays |"), "one item: " .. tostring(sellLine(dyn)))
    do
        local keepAPI2, keepGII2 = Auctionator.API.v1.GetAuctionPriceByItemID, C_Item.GetItemInfo
        Auctionator.API.v1.GetAuctionPriceByItemID = function() return 1 end
        C_Item.GetItemInfo = function(id) return "item" .. id, nil, 1, 5, 1, "Trade Goods", "x", 20, "", 1, 75, 7, 0, 0 end
        P:ResetListCache()
        local cd = P:VendorShuffle({ name = "Coarse Dynamite" }, "Engineering")
        EXPECT(cd and cd.yield == 2 and cd.yieldMin == 1 and cd.yieldMax == 3, "Coarse Dynamite's range in the shuffle: "
               .. tostring(cd and cd.yieldMin) .. "-" .. tostring(cd and cd.yieldMax))
        Auctionator.API.v1.GetAuctionPriceByItemID, C_Item.GetItemInfo = keepAPI2, keepGII2
        P:ResetListCache()
    end
    -- a material with no price: the craft's profit is unknown, so it's left out
    local keepAPI = Auctionator.API.v1.GetAuctionPriceByItemID
    Auctionator.API.v1.GetAuctionPriceByItemID = function() return nil end
    EXPECT(P:VendorShuffle({ name = "Handstitched Leather Belt" }, "Leatherworking") == nil,
           "a craft with an unpriced material was worked out")
    Auctionator.API.v1.GetAuctionPriceByItemID = keepAPI

    -- the tab: the belt (alt first, and a friend) and the poison (you);
    -- the armor kit loses money; Stranger is neither friend nor guildmate
    UI:Show()
    local idx
    for i, tab in ipairs(UI.frame.tabs) do if tab.name == "shuffle" then idx = i end end
    EXPECT(idx == 5, "no Shuffle tab after Orders")
    UI:SelectTab(idx); FLUSH()
    -- F93's combat sweep clicked this tab's sort and filters, and its
    -- Crates and writs button
    SP.sortKey, SP.sortAsc, SP.whoFilter, SP.profFilter, SP.vendorOnly = "profit", false, "Everyone", nil, false
    SP:SetView("shuffle")
    local names = {}
    for _, e in ipairs(SP.list) do names[#names + 1] = e.name end
    EXPECT(#SP.list == 2 and SP.list[1].name == "Handstitched Leather Belt" and SP.list[2].name == "Instant Poison",
           "Shuffle rows: " .. table.concat(names, ", "))
    local belt = SP.list[1]
    EXPECT(#belt.who == 2 and belt.who[1].key == "Altie-Realm" and belt.who[2].key == "Pal-Realm",
           "the belt's people, nearest first")
    EXPECT(SP.rows[1].whoText:GetText() == "Altie +1" and SP.rows[1]:IsShown() and not SP.rows[3]:IsShown(),
           "row 1 who: " .. tostring(SP.rows[1].whoText:GetText()))
    EXPECT(not SP.empty:IsShown(), "the empty text shows over rows")
    -- sort by per hour: the poison is quicker
    SP.headerBtns.hour:GetScript("OnClick")(SP.headerBtns.hour)
    EXPECT(SP.list[1].name == "Instant Poison", "Per hour sort")
    SP.headerBtns.profit:GetScript("OnClick")(SP.headerBtns.profit)
    -- Who: friends only, then guild only (nothing over the minimum)
    SP.whoFilter = "Friends"; SP:Repaint()
    EXPECT(#SP.list == 1 and SP:Shown(SP.list[1]).key == "Pal-Realm", "Who: Friends")
    SP.whoFilter = "Guild"; SP:Repaint()
    EXPECT(#SP.list == 0 and SP.empty:IsShown(), "Who: Guild should be empty")
    SP.whoFilter = "Everyone"; SP:Repaint()
    -- Prof, picked from the dropdown's own list: one profession, then All
    -- brings every row back (TEST-a3: All emptied the list)
    do
        local dd = SP.profDD
        local function pickOpt(v)
            for _, b in ipairs(dd.optionBtns) do
                if b.value == v and b:IsShown() then b:GetScript("OnClick")(b); return true end
            end
        end
        EXPECT(pickOpt("Poisons") and #SP.list == 1 and SP.list[1].name == "Instant Poison", "Prof: Poisons")
        EXPECT(pickOpt("All") and SP.profFilter == nil and #SP.list == 2,
               "Prof: All after a profession: " .. #SP.list .. " rows, filter " .. tostring(SP.profFilter))
        -- the same trap nowhere else: `x and nil or y` always gives y
        for _, f in ipairs({ "UI/ShufflePanel.lua", "UI/GuildPanel.lua", "UI/TradeSkillFrame.lua",
                             "UI/FriendsPanel.lua", "UI/OrdersPanel.lua", "UI/CharacterPanel.lua", "Prices.lua" }) do
            local src = assert(io.open(PB_BASE .. "/" .. f)):read("*a"):gsub("\r\n", "\n"):gsub("%-%-[^\n]*", "")
            EXPECT(not src:find("and nil or", 1, true), f .. " has `and nil or`, which never gives nil")
        end
    end
    -- vendor materials only
    SP.vendorOnly = true; SP:Repaint()
    EXPECT(#SP.list == 1 and SP.list[1].name == "Instant Poison", "Vendor materials only")
    SP.vendorOnly = false
    -- the minimum: 5s leaves nothing, any profit brings the armor kit? (no: a loss)
    S.shuffleMinProfit = 500; SP:Repaint()
    EXPECT(#SP.list == 0, "minimum 5s")
    S.shuffleMinProfit = 0; SP:Repaint()
    EXPECT(#SP.list == 2, "any profit still leaves out a loss")
    S.shuffleMinProfit = nil; SP:Repaint()
    -- a product the game hasn't loaded: loading, then the row
    LOADING[4237] = true
    SP:Refresh()
    EXPECT(SP.loading and #SP.list == 1, "loading not noticed")
    LOADING[4237] = nil
    SP:Refresh()
    -- (other recipes of this test character have no item data here, so the
    -- tab may still be loading those)
    EXPECT(#SP.list == 2 and SP.list[1].name == "Handstitched Leather Belt", "the belt did not come back")
    -- prices off: the tab says so
    S.showPrices = false; SP:Refresh()
    EXPECT(#SP.list == 0 and SP.empty:IsShown() and SP.empty:GetText():find("Prices are off", 1, true), "prices off")
    S.showPrices = true; SP:Refresh()

    -- a click opens the alt's Leatherworking on the belt, Vendor shuffle view
    SP.rows[1]:GetScript("OnClick")(SP.rows[1])
    FLUSH()
    EXPECT(TSF.frame:IsShown() and st._viewCharKey == "Altie-Realm" and st.showTab == "vendor"
           and st.selected == "Handstitched Leather Belt", "the click did not open the belt: "
           .. tostring(st._viewCharKey) .. " " .. tostring(st.showTab) .. " " .. tostring(st.selected))
    local listed = {}
    for _, r in ipairs(st.recipes) do if not r.isHeader then listed[#listed + 1] = r.name end end
    EXPECT(#listed == 1 and listed[1] == "Handstitched Leather Belt", "the Vendor shuffle view lists: " .. table.concat(listed, ", "))
    local rowText = TSF.listRows[1].rightText:GetText() or ""
    EXPECT(rowText:find("/h", 1, true), "the view's row shows no per hour: " .. rowText)
    -- Settings' minimum follows the tab
    S.shuffleMinProfit = 1000
    TSF:SyncShuffleMin()
    EXPECT(#st.recipes == 0, "the view kept the belt under a 10s minimum")
    S.shuffleMinProfit = nil
    TSF:SyncShuffleMin()
    -- the View menu has Vendor shuffle while prices show
    local sig = rawget(TSF.viewDropdown, "_optionSig") or ""
    EXPECT(sig:find("Vendor shuffle", 1, true), "no Vendor shuffle in the View menu: " .. sig:gsub("\1", " | "))
    -- prices off: the view falls back to Known
    S.showPrices = false
    TSF:RefreshRecipeList()
    EXPECT(st.showTab == "known", "Vendor shuffle view with prices off")
    S.showPrices = true
    TSF.frame:Hide(); FLUSH()

    -- in combat, with rows: every button, and a row click waits
    UI:Show(); UI:SelectTab(idx); FLUSH()
    SP.sortKey, SP.sortAsc, SP.whoFilter, SP.profFilter, SP.vendorOnly = "profit", false, "Everyone", nil, false
    SP:Refresh()
    EXPECT(SP.rows[1]:IsShown(), "no rows for the combat sweep")
    local sites, errs = COMBAT_SWEEP({ UI.frame }, {})
    EXPECT(#sites == 0, "the Shuffle tab in combat, the game would block:\n  " .. table.concat(sites, "\n  "))
    EXPECT(#errs == 0, "the Shuffle tab in combat, a click errored:\n  " .. table.concat(errs, "\n  "))
    FIRE("PLAYER_REGEN_ENABLED"); FLUSH()
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    UI:Show(); UI:SelectTab(idx); FLUSH()
    SP.sortKey, SP.sortAsc, SP.whoFilter, SP.profFilter, SP.vendorOnly = "profit", false, "Everyone", nil, false
    SP:Refresh()
    local keepICL = InCombatLockdown
    InCombatLockdown = function() return true end
    PRINTS = {}
    SP.rows[1]:GetScript("OnClick")(SP.rows[1]); FLUSH()
    InCombatLockdown = keepICL
    EXPECT(not TSF.frame:IsShown() and PRINTED("Handstitched Leather Belt opens when combat ends."), "a row click in combat did not wait")
    FIRE("PLAYER_REGEN_ENABLED"); FLUSH()
    EXPECT(TSF.frame:IsShown() and st.selected == "Handstitched Leather Belt", "the row click did not open after combat")
    TSF.frame:Hide(); FLUSH()

    -- clean up
    for k in pairs(chars) do if keepChars[k] == nil then chars[k] = nil end end
    chars[me].professions.Poisons = keepMine
    PB.db.contacts, PB.Comm.IsGuildMember = keepContacts, keepGuild
    C_Item.GetItemInfo, C_Spell.GetSpellInfo, Auctionator = keepGII, keepSpell, keepAuc
    S.priceAuctionator, S.showPrices = keepAucOn, keepShow
    if UI.frame:IsShown() then UI.frame:Hide() end
    P:ResetListCache()
end
F97()
print("  PASS F97 2.2.0 TEST-a: vendor shuffle: cost, vendor sale, profit, per hour from the cast time plus 0.5 s; the Shuffle tab after Orders lists crafts over the minimum for you, alts, friends and guildmates, nearest person first; Who, Prof, Vendor materials, minimum, Per hour sort; loading items; prices off; a click opens the recipe in the Vendor shuffle View; Settings' minimum follows")

-- F97k 2.2.9 (Kluga): per hour counts the casts for the materials PB
-- prices as crafted. Coarse Dynamite needs 3 Coarse Blasting Powder; made
-- cheaper than bought, that is 4 casts, not 1. The row and column tooltips
-- say so.
local function F97k()
    local PB = ProfBuddy
    local P, SP, S = PB.Prices, PB.ShufflePanel, PB.db.settings
    local RDB = PB.RecipeDB
    local chars = PB.db.characters
    local keepChars = {}
    for k, v in pairs(chars) do keepChars[k] = v end
    local keepGII, keepSpell, keepAuc = C_Item.GetItemInfo, C_Spell.GetSpellInfo, Auctionator
    local keepAucOn, keepShow = S.priceAuctionator, S.showPrices
    S.priceAuctionator, S.showPrices = true, true
    chars["Altie-Realm"] = { professions = { Engineering = { recipes = {
        ["Coarse Dynamite"] = {}, ["Coarse Blasting Powder"] = {} } } } }
    -- Coarse Stone 5c, the powder 100c (so it is crafted), Linen 10c
    local AUC = { [2836] = 5, [4364] = 100, [2589] = 10 }
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return AUC[id] end,
                                   GetAuctionAgeByItemID = function() return 0 end } } }
    C_Item.GetItemInfo = function(id)
        return "item" .. id, nil, 1, 5, 1, "Trade Goods", "x", 20, "", 1, (id == 4365) and 75 or 0, 7, 0, 0
    end
    -- the dynamite 5 s, the powder 2 s
    C_Spell.GetSpellInfo = function(id)
        if id == 3931 then return { name = "Dynamite", castTime = 5000 } end
        if id == 3929 then return { name = "Powder", castTime = 2000 } end
    end
    P:ResetListCache()
    local v = P:VendorShuffle({ name = "Coarse Dynamite" }, "Engineering")
    EXPECT(v and v.parts[1].price.used == "craft", "the powder is not priced as crafted")
    EXPECT(v and math.abs(v.seconds - (5.5 + 3 * 2.5)) < 1e-9 and math.abs(v.casts - 4) < 1e-9,
           "Coarse Dynamite with crafted powder: " .. tostring(v and v.seconds) .. " s, " .. tostring(v and v.casts) .. " casts")
    EXPECT(v and math.abs(v.perHour - v.profit * 3600 / 13) < 1e-6, "per hour not over 13 s")
    -- bought powder: the dynamite's own cast only, as before
    AUC[4364] = 1
    P:ResetListCache()
    v = P:VendorShuffle({ name = "Coarse Dynamite" }, "Engineering")
    EXPECT(v and v.parts[1].price.used == "buy" and v.seconds == 5.5 and v.casts == 1,
           "bought powder: " .. tostring(v and v.seconds) .. " " .. tostring(v and v.casts))
    AUC[4364] = 100
    -- a material made 3 per cast: 3 needed is one cast
    local cbp = RDB.data.Engineering["Coarse Blasting Powder"]
    local keepYield = cbp.yield
    cbp.yield = 3
    P:ResetListCache()
    v = P:VendorShuffle({ name = "Coarse Dynamite" }, "Engineering")
    EXPECT(v and math.abs(v.seconds - 8) < 1e-9 and math.abs(v.casts - 2) < 1e-9,
           "yield 3: " .. tostring(v and v.seconds) .. " " .. tostring(v and v.casts))
    -- made 2 per cast: 3 needed is 1.5 casts
    cbp.yield = 2
    P:ResetListCache()
    v = P:VendorShuffle({ name = "Coarse Dynamite" }, "Engineering")
    EXPECT(v and math.abs(v.casts - 2.5) < 1e-9 and math.abs(v.seconds - (5.5 + 1.5 * 2.5)) < 1e-9,
           "yield 2: " .. tostring(v and v.seconds) .. " " .. tostring(v and v.casts))
    cbp.yield = keepYield

    -- a 3-deep chain and the cap, through ReagentsCost's parts
    local keepRC = P.ReagentsCost
    local function crafted(count, spell, yield, parts)
        return { count = count, name = "m", price = { used = "craft", unit = 1, craftSpellID = spell, craftYield = yield, craftParts = parts } }
    end
    -- 2 of A per craft (1 cast each); each A needs 2 of B (yield 2, so 1
    -- cast); each B needs 3 of C (1 cast each): 2 + 2 + 6 = 10 casts
    local chain = { crafted(2, 3929, 1, { crafted(2, 3929, 2, { crafted(3, 3929, 1, {}) }) }) }
    P.ReagentsCost = function() return { total = 1, missing = 0, parts = chain } end
    P:ResetListCache()
    v = P:VendorShuffle({ name = "Coarse Dynamite" }, "Engineering")
    EXPECT(v and math.abs(v.casts - 11) < 1e-9 and math.abs(v.seconds - (5.5 + 10 * 2.5)) < 1e-9,
           "3-deep chain: " .. tostring(v and v.seconds) .. " " .. tostring(v and v.casts))
    -- 300 crafted parts: the walk stops at its cap of 200
    local wide = {}
    for i = 1, 300 do wide[i] = crafted(1, 3929, 1, {}) end
    P.ReagentsCost = function() return { total = 1, missing = 0, parts = wide } end
    v = P:VendorShuffle({ name = "Coarse Dynamite" }, "Engineering")
    EXPECT(v and v.casts == 201, "the cap: " .. tostring(v and v.casts))
    P.ReagentsCost = keepRC

    -- the row tooltip
    local function timeLine(vv)
        local tipLines = {}
        rawset(GameTooltip, "_lines", tipLines)
        SP:ShowRowTip({ _entry = { name = "x", prof = "Engineering", v = vv, who = {} } })
        rawset(GameTooltip, "_lines", nil)
        for _, l in ipairs(tipLines) do if l:find("^About") then return l end end
    end
    local row = { cost = 10, sell = 150, profit = 140, perHour = 1, seconds = 1.5, casts = 1, yield = 1, parts = {} }
    EXPECT(timeLine(row) == "About 1.5 s a craft: the cast time plus 0.5 s between casts.", "one cast: " .. tostring(timeLine(row)))
    row.casts = nil
    EXPECT(timeLine(row) == "About 1.5 s a craft: the cast time plus 0.5 s between casts.", "no casts field: " .. tostring(timeLine(row)))
    row.seconds, row.casts = 7.5, 3
    EXPECT(timeLine(row) == "About 7.5 s a craft: 3 casts (2 for materials), each plus 0.5 s between casts.",
           "3 casts: " .. tostring(timeLine(row)))
    row.seconds, row.casts = 9.25, 2.5
    EXPECT(timeLine(row) == "About 9.2 s a craft: 2.5 casts (1.5 for materials), each plus 0.5 s between casts.",
           "2.5 casts: " .. tostring(timeLine(row)))

    -- the Per hour column's tooltip
    PB.UI:Show()
    local idx
    for i, tab in ipairs(PB.UI.frame.tabs) do if tab.name == "shuffle" then idx = i end end
    PB.UI:SelectTab(idx); FLUSH()
    SP:SetView("shuffle")
    local hb = SP.headerBtns and SP.headerBtns.hour
    local tipLines = {}
    rawset(GameTooltip, "_lines", tipLines)
    hb:GetScript("OnEnter")(hb)
    rawset(GameTooltip, "_lines", nil)
    EXPECT(table.concat(tipLines, "|"):find("Profit over each craft's cast time, and the casts for any material PB prices as crafted, plus 0.5 s between casts. Buying and selling time not counted.", 1, true),
           "the column tooltip: " .. table.concat(tipLines, "|"))

    for k in pairs(chars) do if keepChars[k] == nil then chars[k] = nil end end
    C_Item.GetItemInfo, C_Spell.GetSpellInfo, Auctionator = keepGII, keepSpell, keepAuc
    S.priceAuctionator, S.showPrices = keepAucOn, keepShow
    if PB.UI.frame:IsShown() then PB.UI.frame:Hide() end
    P:ResetListCache()
end
F97k()
print("  PASS F97k 2.2.9 (Kluga): Shuffle per hour counts the casts for materials priced as crafted (Coarse Dynamite + 3 crafted powder = 4 casts), none when bought, yield 3 and 2 give 1 and 1.5 casts, a 3-deep chain, the cap of 200 parts; the row tooltip with and without material casts; the Per hour column tooltip")

-- F98 2.2.0 TEST-a5 (m4ru): a Shuffle row of your own recipe opened your
-- saved list, with a Request Craft box for yourself. Now: the live
-- profession with the recipe selected, opened by skill line when it's
-- closed; your own saved list (Characters tab View) shows how to craft
-- instead of Request Craft
local function F98()
    local PB = ProfBuddy
    local TSF, UI = PB.TradeSkillFrame, PB.UI
    local st = TSF.state
    local me = PB:PlayerKey()
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    -- open in the game: shown at once
    TS_REOPEN(165); TS_LIST_READY(); FLUSH()
    TSF.frame:Hide(); FLUSH()          -- its window closed, the game's session too
    TS_REOPEN(165); TS_LIST_READY(); FLUSH()
    UI:Show()
    TSF:OpenRecipeFor(me, "Leatherworking", "Light Leather"); FLUSH()
    EXPECT(TSF.frame:IsShown() and not st._viewCharKey and not st._isStaticView and st.profName == "Leatherworking"
           and st.selected == "Light Leather", "open profession: " .. tostring(st._viewCharKey) .. " / " .. tostring(st.selected))
    EXPECT(TSF.craftBar:IsShown() and not TSF.composerBar:IsShown(), "the live profession has no Craft buttons")
    -- closed in the game: WoW: Forever opens it, then selects the recipe
    C_TradeSkillUI.CloseTradeSkill(); FLUSH()
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    TS_CALLS = {}
    TSF:OpenRecipeFor(me, "Leatherworking", "Light Leather"); FLUSH()
    local opened = false
    for _, c in ipairs(TS_CALLS) do if c == "OpenTradeSkill:165" then opened = true end end
    EXPECT(opened, "a closed profession was not opened: " .. table.concat(TS_CALLS, ", "))
    TS_LIST_READY(); FIRE("TRADE_SKILL_LIST_UPDATE"); FIRE("TRADE_SKILL_UPDATE"); FLUSH()
    EXPECT(TSF.frame:IsShown() and not st._viewCharKey and st.profName == "Leatherworking" and st.selected == "Light Leather"
           and TSF._pendingSelect == nil, "after opening: " .. tostring(st.selected) .. " pending " .. tostring(TSF._pendingSelect))
    -- your own saved list: the hint, no Request Craft
    TSF:OpenWithCharacter(me, "Leatherworking"); FLUSH()
    st.selected = "Light Leather"; TSF:UpdateCraftBar()
    EXPECT(TSF.ownHintBar:IsShown() and not TSF.composerBar:IsShown() and not TSF.craftBar:IsShown(),
           "your saved list: hint " .. tostring(TSF.ownHintBar:IsShown()) .. ", request " .. tostring(TSF.composerBar:IsShown()))
    EXPECT((TSF.ownHintBar.text:GetText() or ""):find("Open Leatherworking from your spellbook to craft", 1, true), "hint text")
    -- back to the live profession: the hint goes
    TS_REOPEN(165); TS_LIST_READY(); FLUSH()
    EXPECT(not TSF.ownHintBar:IsShown(), "the hint stayed on the live profession")
    TSF.frame:Hide(); FLUSH()
end
F98()
print("  PASS F98 2.2.0 TEST-a5: a Shuffle row of your own recipe opens the live profession with it selected (open: at once; closed: opened by skill line, selected when the list arrives); your own saved list says to open the profession instead of Request Craft")

-- F99 2.2.0 TEST-b: the Shuffle tab's Crates and writs view (Skeleton,
-- WAYLAID-WRITS-PLANNING-scope.md): one row per crate and writ, what it
-- needs, what you and your alts hold, the fill cost, who can craft it, a
-- writ's auction price; filters, sort, the row click, prices off, the
-- view switch and the profession window's Shuffle bottom tab
local function F99()
    local PB = ProfBuddy
    local SP, CV, TSF, UI, S = PB.ShufflePanel, PB.CratesView, PB.TradeSkillFrame, PB.UI, PB.db.settings
    local st = TSF.state
    local me = PB:PlayerKey()
    local chars = PB.db.characters
    EXPECT(CV and CV:Available(), "no Crates and writs view on WoW: Forever")
    local keepW, keepWr, keepWB, keepWU = PB.Waylaid, PB.Writs, PB.WaylaidBundles, PB.WaylaidUnopened
    PB.WaylaidBundles, PB.WaylaidUnopened = nil, nil   -- F103 and F105 cover them
    local keepAuc, keepAucOn, keepShow = Auctionator, S.priceAuctionator, S.showPrices
    local keepAlt = chars["Altie-Realm"]
    local inv = chars[me].inventory or {}
    chars[me].inventory = inv
    inv.bags, inv.bank = inv.bags or {}, inv.bank or {}
    local keepBags = { [2318] = inv.bags[2318], [900002] = inv.bags[900002], [2447] = inv.bags[2447] }
    local lw = chars[me].professions.Leatherworking
    local keepLL = lw and lw.recipes and lw.recipes["Light Leather"]
    if lw and lw.recipes then lw.recipes["Light Leather"] = lw.recipes["Light Leather"] or {} end
    -- two crates and a writ; you hold 10 Light Leather, your alt 4 in the
    -- bank (14 = ready), and you hold the writ
    -- plus a crate you hold enough for with no price (Peacebloom), and a
    -- writ with no price
    PB.Waylaid = { [900001] = { 2318, 14, 211365, "Light Leather" }, [900003] = { 765, 20, 211365, "Silverleaf" },
                   [900004] = { 2447, 5, 211365, "Peacebloom" } }
    PB.Writs = { [900002] = { 2304, 1, 94000, "Light Armor Kit" }, [900005] = { 765, 1, 94001, "Silverleaf" } }
    inv.bags[2318], inv.bags[900002], inv.bags[2447] = 10, 1, 5
    chars["Altie-Realm"] = { inventory = { bags = {}, bank = { [2318] = 4 } }, professions = {} }
    S.priceAuctionator, S.showPrices = true, true
    Auctionator = { API = { v1 = {
        GetAuctionPriceByItemID = function(_, id) return ({ [2318] = 50, [2304] = 200, [900002] = 500 })[id] end,
        GetAuctionAgeByItemID = function() return 0 end } } }
    PB.Prices:ResetListCache()

    EXPECT(CV:HeldByYou(2318) == 14, "held: " .. CV:HeldByYou(2318))
    local by, prof = CV:CraftedBy(2318)
    EXPECT(by and by.rel == "you" and by.recipe == "Light Leather" and prof == "Leatherworking", "crafted by")
    EXPECT(select(2, CV:CraftedBy(765)) == nil, "Silverleaf crafted")

    -- the view switch, from the Shuffle tab
    UI:Show()
    local idx
    for i, tab in ipairs(UI.frame.tabs) do if tab.name == "shuffle" then idx = i end end
    UI:SelectTab(idx); FLUSH()
    EXPECT(SP.viewBtns and rawget(SP.viewBtns.crates, "_vis") ~= false, "no Crates and writs button")   -- shown unless hidden (the stand-in starts frames unshown)
    SP.viewBtns.crates:GetScript("OnClick")(SP.viewBtns.crates); FLUSH()
    EXPECT(SP.view == "crates" and CV.frame:IsShown() and not SP.filterBar:IsShown() and not SP.listFrame:IsShown(),
           "the switch did not show Crates and writs")
    CV.typeFilter, CV.profFilter, CV.bagsOnly, CV.readyOnly, CV.sortKey, CV.sortAsc = "All", nil, false, false, "cost", true
    CV:Refresh()
    local byId = {}
    for _, e in ipairs(CV.all) do byId[e.id] = e end
    local c1, w2, c3, c4, w5 = byId[900001], byId[900002], byId[900003], byId[900004], byId[900005]
    EXPECT(#CV.all == 5 and c1 and w2 and c3 and c4 and w5, "rows: " .. #CV.all)
    EXPECT(c4.ready and c4.cost == 0, "held enough, no price: the fill cost is 0")
    EXPECT(w5.cost == nil, "the unpriced writ")
    EXPECT(c1.held == 14 and c1.ready and c1.cost == 0 and c1.by and c1.prof == "Leatherworking", "the leather crate")
    EXPECT(w2.held == 0 and not w2.ready and w2.cost and w2.cost > 0 and w2.sells == 500 and w2.inBags, "the writ")
    EXPECT(c3.cost == nil and c3.by == nil and c3.prof == "Not crafted" and c3.sells == nil, "the Silverleaf crate")
    EXPECT(c1.name:find("Light Leather", 1, true), "an unloaded crate's name: " .. c1.name)
    -- sort: fill cost, no price last (the unpriced writ's name sorts first,
    -- and it still comes after every priced row); the rows show it
    EXPECT(CV.list[1] == c1 and CV.list[2] == c4 and CV.list[3] == w2 and CV.list[4] == w5 and CV.list[5] == c3,
           "fill cost sort")
    EXPECT((CV.rows[1].holdText:GetText() or ""):find("14/14", 1, true) and (CV.rows[1].holdText:GetText() or ""):find("|cff00ff00", 1, true),
           "ready shows green: " .. tostring(CV.rows[1].holdText:GetText()))
    EXPECT((CV.rows[5].costText:GetText() or ""):find("?", 1, true), "no price shows ?")
    -- the labels (TEST-b review): To buy, You hold one; the row tooltip's To buy
    EXPECT(CV.headerBtns.cost.colLabel == "To buy" and CV.bagsCheck.label:GetText() == "You hold one", "labels")
    do
        local lines = {}
        local keepADL, keepAL, keepSID = GameTooltip.AddDoubleLine, GameTooltip.AddLine, GameTooltip.SetItemByID
        rawset(GameTooltip, "AddDoubleLine", function(_, l, r) lines[#lines + 1] = tostring(l) .. " " .. tostring(r) end)
        rawset(GameTooltip, "AddLine", function(_, l) lines[#lines + 1] = tostring(l) end)
        rawset(GameTooltip, "SetItemByID", function() end)
        CV.rows[1]:GetScript("OnEnter")(CV.rows[1])
        local all = table.concat(lines, " | ")
        EXPECT(all:find("To buy: 0", 1, true) and all:find("hold 14 of 14", 1, true), "row 1 tooltip: " .. all)
        lines = {}
        CV.rows[5]:GetScript("OnEnter")(CV.rows[5])
        all = table.concat(lines, " | ")
        EXPECT(all:find("To buy: |cffff4444?|r", 1, true), "no price tooltip: " .. all)
        rawset(GameTooltip, "AddDoubleLine", keepADL); rawset(GameTooltip, "AddLine", keepAL); rawset(GameTooltip, "SetItemByID", keepSID)
    end
    -- filters
    CV.typeFilter = "Crates"; CV:Repaint(); EXPECT(#CV.list == 3, "Type: Crates")
    CV.typeFilter = "Writs"; CV:Repaint(); EXPECT(#CV.list == 2, "Type: Writs")
    CV.typeFilter = "All"
    CV.readyOnly = true; CV:Repaint(); EXPECT(#CV.list == 2 and CV.list[1] == c1 and CV.list[2] == c4, "Ready to fill")
    CV.readyOnly = false
    CV.bagsOnly = true; CV:Repaint(); EXPECT(#CV.list == 1 and CV.list[1] == w2, "In my bags")
    CV.bagsOnly = false
    -- Prof from the dropdown's own list, then All
    local function pickOpt(dd, v)
        for _, b in ipairs(dd.optionBtns) do
            if b.value == v and b:IsShown() then b:GetScript("OnClick")(b); return true end
        end
    end
    EXPECT(pickOpt(CV.profDD, "Leatherworking") and #CV.list == 2, "Prof: Leatherworking")
    EXPECT(pickOpt(CV.profDD, "All") and CV.profFilter == nil and #CV.list == 5, "Prof: All")
    -- You hold header: ready first
    CV.headerBtns.hold:GetScript("OnClick")(CV.headerBtns.hold)
    EXPECT(CV.sortKey == "hold" and not CV.sortAsc and CV.list[1] == c1, "ready first")
    CV.headerBtns.cost:GetScript("OnClick")(CV.headerBtns.cost)
    -- the row click opens the requested item's recipe: your own, live
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    C_TradeSkillUI.CloseTradeSkill(); FLUSH()
    CV.rows[1]:GetScript("OnClick")(CV.rows[1])
    TS_LIST_READY(); FIRE("TRADE_SKILL_LIST_UPDATE"); FIRE("TRADE_SKILL_UPDATE"); FLUSH()
    EXPECT(TSF.frame:IsShown() and st.profName == "Leatherworking" and st.selected == "Light Leather" and not st._viewCharKey,
           "the row click: " .. tostring(st.profName) .. " / " .. tostring(st.selected))
    -- a View without the recipe goes to Known
    st.showTab = "missing"; TSF:RefreshRecipeList()
    EXPECT(TSF:SelectRecipeForView("Light Leather", false) and st.showTab == "known" and st.selected == "Light Leather",
           "a View without the recipe: " .. tostring(st.showTab))
    -- a row nobody can craft does nothing
    TSF.frame:Hide(); FLUSH()
    UI:Show(); UI:SelectTab(idx); FLUSH()
    EXPECT(SP.view == "crates" and CV.frame:IsShown(), "the view did not stay Crates and writs")
    CV.rows[5]:GetScript("OnClick")(CV.rows[5]); FLUSH()
    EXPECT(not TSF.frame:IsShown(), "a crate nobody crafts opened something")
    -- the tab's own refresh (its show) works out this view again
    inv.bags[2318] = 0
    SP:Refresh()
    local lc
    for _, e in ipairs(CV.all) do if e.id == 900001 then lc = e end end
    EXPECT(lc and lc.held == 4 and not lc.ready, "the tab's refresh did not redo Crates and writs")
    inv.bags[2318] = 10
    -- the profession window's Shuffle bottom tab keeps the view
    UI:Hide(); FLUSH()
    TS_REOPEN(165); TS_LIST_READY(); FLUSH()
    SP:Toggle(); FLUSH()
    EXPECT(UI.frame:IsShown() and SP.view == "crates" and CV.frame:IsShown(), "the Shuffle bottom tab lost the view")
    -- prices off
    S.showPrices = false; CV:Refresh()
    EXPECT(#CV.all == 0 and CV.empty:IsShown() and (CV.empty:GetText() or ""):find("Prices are off", 1, true), "prices off")
    S.showPrices = true
    -- back to the shuffle
    SP.viewBtns.shuffle:GetScript("OnClick")(SP.viewBtns.shuffle); FLUSH()
    EXPECT(SP.view == "shuffle" and not CV.frame:IsShown() and SP.filterBar:IsShown() and SP.listFrame:IsShown(), "back to the shuffle")

    PB.Waylaid, PB.Writs, PB.WaylaidBundles, PB.WaylaidUnopened = keepW, keepWr, keepWB, keepWU
    Auctionator, S.priceAuctionator, S.showPrices = keepAuc, keepAucOn, keepShow
    chars["Altie-Realm"] = keepAlt
    inv.bags[2318], inv.bags[900002], inv.bags[2447] = keepBags[2318], keepBags[900002], keepBags[2447]
    if lw and lw.recipes then lw.recipes["Light Leather"] = keepLL end
    PB.Prices:ResetListCache()
    if UI.frame:IsShown() then UI:Hide(); FLUSH() end
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
end
F99()
print("  PASS F99 2.2.0 TEST-b: Crates and writs: rows, held by you and alts, To buy (0 ready, ? no price, also in the row tooltip), crafted by, writ price; Type, Prof, You hold one, Ready to fill; sort; the row click opens your recipe live; the view switch, kept through the Shuffle bottom tab; prices off")

-- F100 2.2.0 TEST-b, GitHub #12 (philippeop): the recipe panel's Item info
-- box: its heading folds it ("- Item info" / "+ Item info", kept), Settings
-- "Show Item info" turns it off; folded or off, the tool and station lines
-- move under the price line and the Reagents move up
local function F100()
    local TSF = ProfBuddy.TradeSkillFrame
    local st, S = TSF.state, ProfBuddyDB.settings
    local keepFold, keepShow = S.itemInfoFolded, S.showItemInfo
    S.itemInfoFolded, S.showItemInfo = false, true
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    TS_REOPEN(165); TS_LIST_READY(); FLUSH()
    local belt = { name = "Mender's Leather Belt", spellID = 1255075, itemID = 252523, isKnown = true,
                   reagents = { { itemID = 4234, count = 8, name = "Heavy Leather" } } }
    table.insert(st.recipes, 1, belt)
    st.selected = belt.name
    local function anchorOf(region) local pt = rawget(region, "_lastPoint"); return pt and pt[2] end
    local function vis(f) return rawget(f, "_vis") ~= false and f:IsShown() end
    -- open
    TSF:RefreshDetailPanel()
    EXPECT(TSF.embeddedTip:IsShown() and TSF.itemTooltipHeader:IsShown() and TSF.itemTooltipHeader:GetText() == "- Item info"
           and TSF.itemInfoFold:IsShown() and not TSF.detTools:IsShown(), "open: " .. tostring(TSF.itemTooltipHeader:GetText()))
    EXPECT(TSF._reagentAnchor == TSF.embeddedTip, "open: Reagents not under the box")
    -- fold it
    TSF.itemInfoFold:GetScript("OnClick")(TSF.itemInfoFold); FLUSH()
    EXPECT(S.itemInfoFolded == true and not TSF.embeddedTip:IsShown() and TSF.itemTooltipHeader:IsShown()
           and TSF.itemTooltipHeader:GetText() == "+ Item info", "folded: " .. tostring(TSF.itemTooltipHeader:GetText()))
    EXPECT(TSF.detTools:IsShown() and (TSF.detTools:GetText() or ""):find("Tool: Tanning Rack", 1, true),
           "folded: the tool line did not move: " .. tostring(TSF.detTools:GetText()))
    EXPECT(anchorOf(TSF.detTools) == TSF.detPrice or anchorOf(TSF.detTools) == TSF.detCanMake, "folded: the tool line not under the price line")
    EXPECT(TSF:CanMakeBottom() == TSF.detTools and TSF._reagentAnchor == TSF.itemTooltipHeader,
           "folded: the heading under the tool line, the Reagents under the heading")
    -- kept: another recipe, then back, still folded; one with no tool
    local kit = { name = "Light Armor Kit", spellID = 2152, itemID = 2304, isKnown = true,
                  reagents = { { itemID = 2318, count = 1, name = "Light Leather" } } }
    table.insert(st.recipes, 1, kit)
    st.selected = kit.name; TSF:RefreshDetailPanel()
    EXPECT(TSF.itemTooltipHeader:GetText() == "+ Item info" and not TSF.detTools:IsShown()
           and TSF._reagentAnchor == TSF.itemTooltipHeader, "folded, no tool")
    st.selected = belt.name; TSF:RefreshDetailPanel()
    -- unfold
    TSF.itemInfoFold:GetScript("OnClick")(TSF.itemInfoFold); FLUSH()
    EXPECT(not S.itemInfoFolded and TSF.embeddedTip:IsShown() and not TSF.detTools:IsShown(), "unfolded")
    -- Settings: Show Item info off
    EXPECT(TSF.itemInfoCB and TSF.itemInfoCB.settingKey == "showItemInfo", "no Show Item info box in Settings")
    TSF.itemInfoCB:SetChecked(false); TSF.itemInfoCB:GetScript("OnClick")(TSF.itemInfoCB)
    EXPECT(S.showItemInfo == false, "the Settings box did not turn it off")
    TSF:RefreshDetailPanel()
    EXPECT(not TSF.embeddedTip:IsShown() and not TSF.itemTooltipHeader:IsShown() and not TSF.itemInfoFold:IsShown()
           and TSF.detTools:IsShown() and TSF._reagentAnchor == TSF.detTools, "off")
    -- the list's hover tooltip keeps its tool line either way
    local tip, lines = CreateFrame("GameTooltip"), {}
    rawset(tip, "AddLine", function(_, t) lines[#lines + 1] = t end)
    TSF:AppendRodLine(tip, belt)
    EXPECT(table.concat(lines, "|"):find("Tool: Tanning Rack", 1, true), "the hover tooltip lost its tool line")
    TSF.itemInfoCB:SetChecked(true); TSF.itemInfoCB:GetScript("OnClick")(TSF.itemInfoCB)
    for _, e in ipairs({ belt, kit }) do
        for i, x in ipairs(st.recipes) do if x == e then table.remove(st.recipes, i); break end end
    end
    st.selected = nil
    S.itemInfoFolded, S.showItemInfo = keepFold, keepShow
    TSF.frame:Hide(); FLUSH()
end
F100()
print("  PASS F100 2.2.0 TEST-b #12: Item info: the heading folds it (- / +, kept between recipes), Settings Show Item info turns it off; folded or off the tool lines sit under the price line and the Reagents move up; hover tooltips unchanged")

-- F101 2.2.0 TEST-c (Kluga; m4ru found the way in game): a batch kept
-- crafting while the profession was parked behind the main window, and
-- Back stopped the count: Craft 5, one done, Characters, Back, and the box
-- stayed at 4. Every way back into the profession being crafted keeps
-- counting: Back after each bottom tab and each /pb command, the parked
-- icon, a Shuffle row of your own recipe, Back in combat. A batch that
-- ends while parked, an interrupt, and another profession still stop it.
local function F101()
    local PB = ProfBuddy
    local TSF, UI = PB.TradeSkillFrame, PB.UI
    local st = TSF.state
    local me = PB:PlayerKey()
    -- FLUSH runs every pending timer at once, the 10-second watchdog too
    local keepArm = TSF.ArmCraftWatchdog
    TSF.ArmCraftWatchdog = function() end
    local keepICL = InCombatLockdown
    local function cast(event) FIRE(event or "UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", 2881) end
    local function clean()
        InCombatLockdown = keepICL
        if TSF.settingsPanel and TSF.settingsPanel:IsShown() then TSF:CloseSettings() end
        if TSF.frame:IsShown() then TSF.frame:Hide() end
        if UI.frame:IsShown() then UI.frame:Hide() end
        C_TradeSkillUI.CloseTradeSkill(); FLUSH()
        TSF:StopCraftTracking()
    end
    -- Craft 5 of Light Leather, one done: the box reads 4
    local function start(label)
        clean()
        TS_REOPEN(165); TS_LIST_READY(); FLUSH()
        st.selected = "Light Leather"; TSF:UpdateCraftBar()
        TSF:DoCraftImmediate(5)
        cast()
        EXPECT(TSF._craftingActive and TSF.qtyBox:GetText() == "4", label .. ": the first craft")
    end
    local function tab(i) return function() TSF.navTabs[i]:GetScript("OnClick")(TSF.navTabs[i]); FLUSH() end end
    local function slash(cmd) return function() SlashCmdList.PROFBUDDY(cmd); FLUSH() end end
    local function backBtn() UI.backBtn:GetScript("OnClick")(UI.backBtn); FLUSH() end
    local function cover() UI.parkedTab:GetScript("OnClick")(UI.parkedTab); FLUSH() end
    local function ownRow() TSF:OpenRecipeFor(me, "Leatherworking", "Light Leather"); FLUSH() end
    -- leave, one more craft while parked, back, one more craft
    local function run(label, leave, back)
        start(label)
        leave()
        EXPECT(TSF._parked and not TSF.frame:IsShown() and UI.frame:IsShown(), label .. ": not parked")
        cast()
        EXPECT(TSF._craftingActive and TSF._craftRemaining == 3, label .. ": a craft while parked did not count")
        back()
        EXPECT(TSF.frame:IsShown() and not TSF._parked and st.profName == "Leatherworking", label .. ": not back")
        EXPECT(TSF._craftingActive and TSF.qtyBox:GetText() == "3", label .. ": back stopped the count at " .. tostring(TSF.qtyBox:GetText()))
        cast()
        EXPECT(TSF.qtyBox:GetText() == "2" and TSF._craftRemaining == 2, label .. ": the next craft after back did not count: " .. tostring(TSF.qtyBox:GetText()))
        cast(); cast()
        EXPECT(not TSF._craftingActive and TSF.qtyBox:GetText() == "1", label .. ": the batch did not end at zero")
    end
    local names = { "Characters", "Friends", "Guild", "Orders", "Shuffle", "Cooldowns" }
    for i, name in ipairs(names) do run(name .. " tab, Back", tab(i), backBtn) end
    for _, cmd in ipairs({ "", "friends", "chars", "guild", "orders", "shuffle", "cooldowns" }) do
        run("/pb " .. cmd .. ", Back", slash(cmd), backBtn)
    end
    run("Characters tab, the parked icon", tab(1), cover)
    run("Friends tab, the parked icon", tab(2), cover)
    run("Shuffle tab, your own Shuffle row", tab(5), ownRow)
    -- Back in combat waits, and counts on when combat ends
    run("Back in combat", tab(1), function()
        InCombatLockdown = function() return true end
        PRINTS = {}
        UI.backBtn:GetScript("OnClick")(UI.backBtn); FLUSH()
        EXPECT(PRINTED("Leatherworking opens when combat ends."), "Back in combat: no wait")
        InCombatLockdown = keepICL
        FIRE("PLAYER_REGEN_ENABLED"); FLUSH()
    end)
    -- the batch ends while parked: Back shows 1 and counts nothing
    start("ends while parked")
    tab(1)()
    cast(); cast(); cast(); cast()
    EXPECT(not TSF._craftingActive, "ends while parked: still tracking")
    backBtn()
    EXPECT(TSF.frame:IsShown() and not TSF._craftingActive and TSF.qtyBox:GetText() == "1",
           "ends while parked: the box after Back reads " .. tostring(TSF.qtyBox:GetText()))
    -- an interrupt while parked: the box keeps what was left, nothing counts
    start("interrupted while parked")
    tab(1)()
    cast("UNIT_SPELLCAST_INTERRUPTED")
    backBtn()
    EXPECT(not TSF._craftingActive and TSF.qtyBox:GetText() == "4", "interrupted while parked: " .. tostring(TSF.qtyBox:GetText()))
    cast()
    EXPECT(TSF.qtyBox:GetText() == "4", "interrupted while parked: a later cast counted")
    -- another profession opens: the game's close of Leatherworking ends it
    start("another profession")
    tab(1)()
    local cook = UI.profStrip.byName.Cooking
    cook:GetScript("OnClick")(cook)
    TS_LIST_READY(); FLUSH()
    EXPECT(TSF.frame:IsShown() and st.profName == "Cooking" and not TSF._craftingActive and not TSF._parked,
           "another profession: " .. tostring(st.profName) .. " tracking " .. tostring(TSF._craftingActive))
    -- interrupted in PB's own window, then another profession opens there:
    -- the box keeps what was left, the other profession starts at 1, and so
    -- does the first one opened again (2.2.2, m4ru in game 11-23: 2 left of
    -- 3 Cured Medium Hide, then Skinning read 1)
    start("interrupted, then another profession")
    cast("UNIT_SPELLCAST_INTERRUPTED")
    EXPECT(not TSF._craftingActive and TSF.qtyBox:GetText() == "4",
           "interrupted: the box reads " .. tostring(TSF.qtyBox:GetText()))
    TS_REOPEN(185); TS_LIST_READY(); FLUSH()
    EXPECT(TSF.frame:IsShown() and st.profName == "Cooking" and TSF.qtyBox:GetText() == "1",
           "interrupted, then Cooking: " .. tostring(st.profName) .. " x" .. tostring(TSF.qtyBox:GetText()))
    TS_REOPEN(165); TS_LIST_READY(); FLUSH()
    EXPECT(st.profName == "Leatherworking" and TSF.qtyBox:GetText() == "1",
           "interrupted, then back in Leatherworking: x" .. tostring(TSF.qtyBox:GetText()))
    -- the same name on the other channel is not the batch's window
    start("other channel")
    EXPECT(TSF:IsCraftingIn("Leatherworking", false) and not TSF:IsCraftingIn("Leatherworking", true)
           and not TSF:IsCraftingIn("Cooking", false), "IsCraftingIn")
    clean()
    EXPECT(not TSF:IsCraftingIn("Leatherworking", false) and TSF._craftProf == nil, "IsCraftingIn after the stop")
    TSF.ArmCraftWatchdog = keepArm
end
F101()
print("  PASS F101 2.2.0 TEST-c: a batch keeps counting down through every way back into its profession (Back after each bottom tab and each /pb command, the parked icon, your own Shuffle row, Back in combat); a batch that ends or is interrupted while parked, or another profession opening, stops it; after an interrupt the next profession opened, and the same one again, start at 1")

-- F102 2.2.0 TEST-c (m4ru): every column of the Shuffle tab and of Crates
-- and writs sorts, a second click the other way, the header shows ^ or v,
-- and a blank (no price, nobody) goes last both ways
local function F102()
    local PB = ProfBuddy
    local SP, CV, UI, S = PB.ShufflePanel, PB.CratesView, PB.UI, PB.db.settings
    local keepMin = S.shuffleMinProfit
    S.shuffleMinProfit = 0
    if not UI.frame:IsShown() then UI:Show(); FLUSH() end
    for i, t in ipairs(UI.frame.tabs) do if t.name == "shuffle" then UI:SelectTab(i) end end
    FLUSH()
    -- a header click: the order follows `get` in `dir`, blanks last, only
    -- this header marked
    local function check(mod, key, get, asc, label)
        local list = mod.list
        local seenBlank = false
        for i, e in ipairs(list) do
            local v = get(e)
            if v == nil then
                seenBlank = true
            else
                EXPECT(not seenBlank, label .. ": a blank before a value at row " .. i)
                local prev = i > 1 and get(list[i - 1])
                if prev ~= nil and i > 1 then
                    if type(v) == "string" then v, prev = v:lower(), prev:lower() end
                    EXPECT(asc and prev <= v or (not asc and prev >= v), label .. ": out of order at row " .. i)
                end
            end
        end
        for k, btn in pairs(mod.headerBtns) do
            local want = btn.colLabel .. (k == key and (asc and " ^" or " v") or "")
            EXPECT(btn.label:GetText() == want, label .. ": header " .. k .. " reads " .. tostring(btn.label:GetText()))
        end
    end
    local function click(mod, key) mod.headerBtns[key]:GetScript("OnClick")(mod.headerBtns[key]) end
    local function both(mod, key, get, firstAsc, label)
        click(mod, key)
        EXPECT(mod.sortKey == key and mod.sortAsc == firstAsc, label .. ": first click direction")
        check(mod, key, get, firstAsc, label .. " first click")
        click(mod, key)
        EXPECT(mod.sortAsc == not firstAsc, label .. ": second click did not reverse")
        check(mod, key, get, not firstAsc, label .. " second click")
    end
    -- the Shuffle tab
    SP:SetView("shuffle")
    local function sv(name, prof, who, cost, sell, hour)
        return { name = name, prof = prof, who = { { key = who, rel = "alt" } },
                 v = { cost = cost, sell = sell, profit = sell - cost, perHour = hour } }
    end
    local keepAll, keepBuild = SP.all, SP.Build
    SP.Build = function() end
    SP.all = {
        sv("bolt", "Tailoring", "Zed-Realm", 50, 300, 900),
        sv("Armor Kit", "Leatherworking", "amy-Realm", 10, 200, 5000),
        sv("Copper Rod", "Blacksmithing", "Bo-Realm", 99, 100, 10),
        sv("Armor Kit", "Engineering", "Bo-Realm", 10, 200, 5000),
    }
    SP.whoFilter, SP.profFilter, SP.vendorOnly = "Everyone", nil, false
    SP.sortKey, SP.sortAsc = nil, false
    SP:Repaint()
    local short = PB.ShortName and function(k) return PB:ShortName(k) end
    both(SP, "recipe", function(e) return e.name end, true, "Shuffle Recipe")
    EXPECT(SP.list[1].name == "Copper Rod" and SP.list[4].name:lower() == "armor kit", "Shuffle Recipe Z to A")
    both(SP, "who", function(e) return short(SP:Shown(e).key) end, true, "Shuffle Who")
    both(SP, "cost", function(e) return e.v.cost end, true, "Shuffle Cost")
    both(SP, "sell", function(e) return e.v.sell end, false, "Shuffle Vendor pays")
    both(SP, "profit", function(e) return e.v.profit end, false, "Shuffle Profit")
    both(SP, "hour", function(e) return e.v.perHour end, false, "Shuffle Per hour")
    -- another column starts in its own direction
    click(SP, "profit")
    EXPECT(SP.sortKey == "profit" and SP.sortAsc == false and SP.list[1].name == "bolt", "Profit after Per hour")
    SP.all, SP.Build = keepAll, keepBuild
    SP.sortKey, SP.sortAsc = "profit", false
    -- Crates and writs
    SP:SetView("crates")
    local function cv(id, name, item, count, held, cost, by, sells)
        return { id = id, kind = sells and "writ" or "crate", item = 1, count = count, name = name, itemName = item,
                 held = held, ready = held >= count, cost = cost, by = by and { key = by, rel = "alt" } or nil,
                 prof = "Leatherworking", sells = sells, inBags = false }
    end
    local keepCV, keepCVBuild = CV.all, CV.Build
    CV.Build = function() end
    CV.all = {
        cv(1, "Waylaid Supplies: Light Leather", "Light Leather", 10, 10, 0, "Altie-Realm", nil),
        cv(2, "Craftsman's Writ: Heavy Armor Kit", "heavy armor kit", 4, 1, 3000, nil, 500),
        cv(3, "Waylaid Supplies: Bolt", "Bolt of Linen", 10, 0, nil, "bo-Realm", nil),
        cv(4, "Craftsman's Writ: Bolt", "Bolt of Linen", 12, 2, 120, "Altie-Realm", 50),
        cv(5, "craftsman's Writ: Belt", "Belt", 1, 0, nil, nil, nil),
    }
    CV.typeFilter, CV.profFilter, CV.bagsOnly, CV.readyOnly = "All", nil, false, false
    CV.sortKey, CV.sortAsc = nil, true
    CV:Repaint()
    both(CV, "name", function(e) return e.name end, true, "Crates name")
    both(CV, "needs", function(e) return e.itemName end, true, "Crates Needs")
    click(CV, "needs")   -- back to A to Z: the two Bolt of Linen rows by how many
    EXPECT(CV.list[2].itemName == "Bolt of Linen" and CV.list[2].count == 10 and CV.list[3].count == 12, "Needs: count second")
    both(CV, "hold", function(e) return math.min(e.held, e.count) / e.count end, false, "Crates You hold")
    click(CV, "hold")   -- back to highest first
    EXPECT(CV.list[1].id == 1 and CV.list[2].id == 2 and CV.list[3].id == 4, "You hold: ready first, then the most of the fill")
    both(CV, "cost", function(e) return e.cost end, true, "Crates To buy")
    EXPECT(CV.list[1].cost == 3000 and CV.list[4].cost == nil and CV.list[5].cost == nil, "To buy highest first: ? still last")
    click(CV, "cost")
    EXPECT(CV.list[1].cost == 0 and CV.list[5].cost == nil, "To buy: 0 first, ? last")
    both(CV, "by", function(e) return e.by and short(e.by.key) or nil end, true, "Crates Crafted by")
    both(CV, "sells", function(e) return e.sells end, false, "Crates Auction")
    EXPECT(CV.list[4].sells == nil and CV.list[5].sells == nil and CV.list[1].sells == 50, "Auction: lowest first after the second click, blanks last")
    -- the column says where the price comes from (2.2.0, m4ru: "sells" read as vendor)
    EXPECT((CV.headerBtns.sells.label:GetText() or ""):find("^Auction [%^v]$"), "the Auction heading: " .. tostring(CV.headerBtns.sells.label:GetText()))
    CV.all, CV.Build = keepCV, keepCVBuild
    CV.sortKey, CV.sortAsc = "cost", true
    SP:SetView("shuffle")
    S.shuffleMinProfit = keepMin
    UI:Hide(); FLUSH()
end
F102()
print("  PASS F102 2.2.0 TEST-c: every column of the Shuffle tab and of Crates and writs sorts, names A to Z and prices cheapest or highest first, a second click the other way; ^ or v on the sorted header only; a blank goes last both ways")

-- F103 2.2.0 TEST-c2 (Hircus): a "Waylaid Crate: <kind>" takes any one
-- bundle from a list, and PB had no data for it: no Fill cost on its
-- tooltip, no row in Crates and writs, so "You hold one" showed nothing for
-- the crates he held. The bundles come from the game's tables
-- (tools/waylaid_db.py); the tooltip prices each, the cheapest is the fill
-- cost; the row shows the bundle cheapest to fill from what you hold
local function F103()
    local PB = ProfBuddy
    local P, S, CV, SP, UI = PB.Prices, PB.db.settings, PB.CratesView, PB.ShufflePanel, PB.UI
    local WB = PB.WaylaidBundles
    -- the baked table
    local n, ok = 0, true
    for crate, list in pairs(WB or {}) do
        n = n + 1
        if not (type(list.name) == "string" and #list >= 2) then ok = false end
        for _, b in ipairs(list) do
            if not (type(b[1]) == "number" and b[2] >= 1 and type(b[3]) == "string" and b[3] ~= "") then ok = false end
        end
        if PB.Waylaid[crate] or PB.Writs[crate] then ok = false end
    end
    local eh = WB and WB[248690]
    EXPECT(n == 30 and ok and eh and eh.name == "Earthly Expert Herbs" and #eh == 4
           and eh[1][1] == 3357 and eh[1][2] == 20 and eh[2][1] == 3818 and eh[2][2] == 10
           and eh[3][1] == 3821 and eh[4][1] == 3358, "WaylaidBundles table: " .. n)
    -- the bag tooltip: each bundle priced, the cheapest is the fill cost
    local function tipFor(id)
        local lines = {}
        local keepGD = TooltipUtil.GetDisplayedItem
        TooltipUtil.GetDisplayedItem = function() return "x", "|cffffffff|Hitem:" .. id .. "::::::::|h[x]|h|r" end
        rawset(GameTooltip, "AddLine", function(_, t) lines[#lines + 1] = tostring(t) end)
        rawset(GameTooltip, "AddDoubleLine", function(_, a, b) lines[#lines + 1] = tostring(a) .. " = " .. tostring(b) end)
        rawset(GameTooltip, "Show", function() end)
        for _, c in ipairs(TOOLTIP_POSTCALLS) do if c.type == Enum.TooltipDataType.Item then c.fn(GameTooltip) end end
        TooltipUtil.GetDisplayedItem = keepGD
        rawset(GameTooltip, "AddLine", nil); rawset(GameTooltip, "AddDoubleLine", nil); rawset(GameTooltip, "Show", nil)
        local plain = {}
        for _, l in ipairs(lines) do
            plain[#plain + 1] = (l:gsub("|T[^|]*|t", function(icon)
                return icon:find("GoldIcon") and "g" or icon:find("SilverIcon") and "s" or "c" end):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
        end
        return table.concat(plain, "\n")
    end
    local keepAuc, keepAucOn, keepShow = Auctionator, S.priceAuctionator, S.showPrices
    S.priceAuctionator, S.showPrices = true, true
    local AUC = { [3357] = 10, [3818] = 50, [3358] = 5, [248690] = 900 }    -- Goldthorn: no price
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return AUC[id] end,
                                   GetAuctionAgeByItemID = function() return 0 end } } }
    P:ClearRecorded(); P:ResetListCache()
    local t = tipFor(248690)
    EXPECT(t:find("Fill cost (ProfessionBuddy): = 50c", 1, true) and t:find("20 x Liferoot = 2s", 1, true)
           and t:find("10 x Fadeleaf = 5s", 1, true) and t:find("10 x Goldthorn = ?", 1, true)
           and t:find("10 x Khadgar's Whisker = 50c", 1, true)
           and t:find("Any one of these fills it", 1, true) and t:find("Reward details", 1, true)
           and t:find("Crate at auction = 9s", 1, true), "bundle tooltip:\n" .. t)
    -- no bundle priced: ?
    AUC = {}
    P:ClearRecorded(); P:ResetListCache()
    t = tipFor(248690)
    EXPECT(t:find("Fill cost (ProfessionBuddy): = ?", 1, true) and not t:find("Crate at auction", 1, true), "bundle tooltip, no prices:\n" .. t)
    S.showPrices = false
    EXPECT(not tipFor(248690):find("Fill cost", 1, true), "bundle fill cost with Show prices off")
    S.showPrices = true
    AUC = { [3357] = 10, [3818] = 50, [3358] = 5, [248690] = 900 }
    P:ClearRecorded(); P:ResetListCache()

    -- Crates and writs: Hircus holds the crate in his bank
    local chars, me = PB.db.characters, PB:PlayerKey()
    local inv = chars[me].inventory or {}
    chars[me].inventory = inv
    inv.bags, inv.bank = inv.bags or {}, inv.bank or {}
    local keepBank, keepFade = inv.bank[248690], inv.bags[3818]
    local keepAlt = chars["Altie-Realm"]
    inv.bank[248690] = 1
    chars["Altie-Realm"] = { inventory = { bags = { [3818] = 8 }, bank = {} }, professions = {} }
    UI:Show()
    for i, tab in ipairs(UI.frame.tabs) do if tab.name == "shuffle" then UI:SelectTab(i) end end
    FLUSH()
    SP:SetView("crates")
    CV.typeFilter, CV.profFilter, CV.bagsOnly, CV.readyOnly, CV.sortKey, CV.sortAsc = "All", nil, false, false, "cost", true
    CV:Refresh()
    local function row()
        for _, e in ipairs(CV.all) do if e.id == 248690 then return e end end
    end
    local e = row()
    -- Liferoot 20 x 10c = 2s; Fadeleaf 2 more x 50c = 1s; Goldthorn no
    -- price; Khadgar's Whisker 10 x 5c = 50c: the cheapest
    EXPECT(e and e.item == 3358 and e.cost == 50 and not e.ready and e.more == 3 and e.inBags and e.kind == "crate"
           and e.sells == 900,
           "the bundle row: " .. tostring(e and e.item) .. " " .. tostring(e and e.cost))
    CV.bagsOnly = true; CV:Repaint()
    EXPECT(#CV.list >= 1 and CV.list[1].id == 248690, "You hold one: the crate in the bank is not listed")
    local shown
    for _, r in ipairs(CV.rows) do if r._entry == e then shown = r end end
    EXPECT(shown and shown.needsText:GetText() == "10 x Khadgar's Whisker (or 3 more)", "Needs: " .. tostring(shown and shown.needsText:GetText()))
    -- the row tooltip says which bundle the row shows
    local lines = {}
    rawset(GameTooltip, "AddDoubleLine", function(_, l, r) lines[#lines + 1] = tostring(l) .. " " .. tostring(r) end)
    rawset(GameTooltip, "AddLine", function(_, l) lines[#lines + 1] = tostring(l) end)
    rawset(GameTooltip, "SetItemByID", function() end)
    shown:GetScript("OnEnter")(shown)
    rawset(GameTooltip, "AddDoubleLine", nil); rawset(GameTooltip, "AddLine", nil); rawset(GameTooltip, "SetItemByID", nil)
    local lt = table.concat(lines, "\n")
    EXPECT(lt:find("hold 0 of 10 Khadgar's Whisker", 1, true) and lt:find("cheapest to fill from what you hold", 1, true), "row tooltip:\n" .. lt)
    CV.bagsOnly = false
    -- Type: a Waylaid Crate is a crate
    CV.typeFilter = "Writs"; CV:Repaint()
    local inWrits = false
    for _, x in ipairs(CV.list) do if x == e then inWrits = true end end
    CV.typeFilter = "Crates"; CV:Repaint()
    local inCrates = false
    for _, x in ipairs(CV.list) do if x == e then inCrates = true end end
    EXPECT(inCrates and not inWrits, "Type: the Waylaid Crate")
    CV.typeFilter = "All"
    -- enough Fadeleaf: that bundle, ready, To buy 0, kept by Ready to fill
    chars["Altie-Realm"].inventory.bags[3818] = 10
    CV:Refresh()
    e = row()
    EXPECT(e and e.item == 3818 and e.ready and e.cost == 0 and e.held == 10, "ready bundle: " .. tostring(e and e.item))
    CV.readyOnly = true; CV:Repaint()
    local found = false
    for _, x in ipairs(CV.list) do if x == e then found = true end end
    EXPECT(found, "Ready to fill dropped the ready crate")
    CV.readyOnly = false
    -- no prices: the bundle you hold the most of
    chars["Altie-Realm"].inventory.bags[3818] = 4
    AUC = {}
    P:ClearRecorded(); P:ResetListCache()
    CV:Refresh()
    e = row()
    EXPECT(e and e.item == 3818 and e.cost == nil and e.held == 4 and e.sells == nil, "no prices: " .. tostring(e and e.item))
    inv.bank[248690], inv.bags[3818] = keepBank, keepFade
    chars["Altie-Realm"] = keepAlt
    Auctionator, S.priceAuctionator, S.showPrices = keepAuc, keepAucOn, keepShow
    P:ClearRecorded(); P:ResetListCache()
    SP:SetView("shuffle")
    UI:Hide(); FLUSH()
end
F103()
print("  PASS F103 2.2.0 TEST-c2: Waylaid Crates (any one bundle from a list): 30 baked from the game's tables; the tooltip prices each bundle and the cheapest is the fill cost; Crates and writs lists each, You hold one finds one in the bank, the row shows the bundle you hold enough for, else the cheapest to fill, else the one you hold most of")

-- F104 2.2.0 TEST-c3 (Hircus, step 7): with only PB's own auction prices,
-- Writ sells stayed blank. PB recorded only what its recipes use or make,
-- and a writ is neither. It records writs and what crates and writs ask
-- for now, and Scan my materials searches the writs your characters hold
-- and what their crates and writs ask for (every bundle of a Waylaid Crate)
local function F104()
    local PB = ProfBuddy
    local AP, P = PB.AuctionPrices, PB.Prices
    -- recorded while you browse
    EXPECT(AP:Wanted(264037) and AP:Wanted(3357) and AP:Wanted(15869) and AP:Wanted(248690) and not AP:Wanted(211826)
           and not AP:Wanted(99999)
           and not AP:Wanted(nil), "Wanted: a writ, a bundle's herb, a crate's item")
    local keepOpen, keepRec, keepVisit, keepNoted = AP._open, AP._record, AP._visit, AP._noted
    local keepAuc, keepTSM = Auctionator, TSM_API
    Auctionator, TSM_API = nil, nil
    AP._open, AP._record, AP._visit, AP._noted = true, true, {}, 0
    AP:Note(264037, 4200)
    AP._open, AP._record, AP._visit, AP._noted = keepOpen, keepRec, keepVisit, keepNoted
    local price, src = P:AuctionPrice(264037)
    EXPECT(price == 4200 and src == "PB", "a writ's price PB saw: " .. tostring(price) .. " " .. tostring(src))
    -- Scan my materials: what your characters hold, not your friends
    local chars, me = PB.db.characters, PB:PlayerKey()
    local inv = chars[me].inventory or {}
    chars[me].inventory = inv
    inv.bags, inv.bank = inv.bags or {}, inv.bank or {}
    local keepB, keepK = inv.bags[264037], inv.bank[248690]
    local keepAlt, keepPal = chars["Altie-Realm"], chars["Remote-Realm"]
    inv.bags[264037], inv.bank[248690] = 1, 1
    chars["Altie-Realm"] = { inventory = { bags = { [211826] = 1 }, bank = {} }, professions = {} }
    chars["Remote-Realm"] = { isRemote = true, inventory = { bags = { [264011] = 1 }, bank = {} }, professions = {} }
    local ids = {}
    for _, e in ipairs(AP:MaterialList()) do ids[e.id] = e.name or true end
    EXPECT(ids[248690] and not ids[211826], "Scan my materials: the held Waylaid Crate, not the bound Waylaid Supplies")
    EXPECT(ids[264037] and ids[8069] and ids[3357] and ids[3818] and ids[3821] and ids[3358] and ids[15869],
           "Scan my materials left out a held writ, its item, a held crate's bundles or an alt's crate item")
    EXPECT(not ids[264011] and not ids[3391], "Scan my materials searched a friend's writ")
    EXPECT(ids[2318], "Scan my materials lost a recipe material")
    EXPECT(ids[3357] == "Liferoot", "a bundle item without its name: " .. tostring(ids[3357]))
    inv.bags[264037], inv.bank[248690] = keepB, keepK
    chars["Altie-Realm"], chars["Remote-Realm"] = keepAlt, keepPal
    Auctionator, TSM_API = keepAuc, keepTSM
    P:ClearRecorded()
end
F104()
print("  PASS F104 2.2.0 TEST-c3: PB records a writ's auction price and what crates and writs ask for; Scan my materials adds the writs your characters hold and what their crates and writs ask for, not your friends'")

-- F105 2.2.0 TEST-c5 (m4ru): the unopened ones, a plain Waylaid Crate and
-- the Sealed writs. They ask for nothing until used and sell at auction:
-- Crates and writs lists each with what it sells for, its bag tooltip
-- shows that price, PB records it, and Scan my materials searches the ones
-- your characters hold
local function F105()
    local PB = ProfBuddy
    local P, S, CV, SP, UI, AP = PB.Prices, PB.db.settings, PB.CratesView, PB.ShufflePanel, PB.UI, PB.AuctionPrices
    local U = PB.WaylaidUnopened or {}
    local n = 0
    for _ in pairs(U) do n = n + 1 end
    EXPECT(n == 6 and U[248549] and U[248549][1] == "crate" and U[248206] and U[248206][1] == "writ"
           and U[262887] and U[262888] and U[262889] and U[262890] and U[262890][2] == "Sealed Artisan's Writ",
           "WaylaidUnopened table: " .. n)
    local keepAuc, keepAucOn, keepShow = Auctionator, S.priceAuctionator, S.showPrices
    S.priceAuctionator, S.showPrices = true, true
    local AUC = { [262889] = 1200, [248549] = 300 }
    Auctionator = { API = { v1 = { GetAuctionPriceByItemID = function(_, id) return AUC[id] end,
                                   GetAuctionAgeByItemID = function() return 0 end } } }
    P:ClearRecorded(); P:ResetListCache()
    -- the bag tooltip: its price, and nothing without one
    local function tipFor(id)
        local lines = {}
        local keepGD = TooltipUtil.GetDisplayedItem
        TooltipUtil.GetDisplayedItem = function() return "x", "|cffffffff|Hitem:" .. id .. "::::::::|h[x]|h|r" end
        rawset(GameTooltip, "AddLine", function(_, t) lines[#lines + 1] = tostring(t) end)
        rawset(GameTooltip, "AddDoubleLine", function(_, a, b) lines[#lines + 1] = tostring(a) .. " = " .. tostring(b) end)
        rawset(GameTooltip, "Show", function() end)
        for _, c in ipairs(TOOLTIP_POSTCALLS) do if c.type == Enum.TooltipDataType.Item then c.fn(GameTooltip) end end
        TooltipUtil.GetDisplayedItem = keepGD
        rawset(GameTooltip, "AddLine", nil); rawset(GameTooltip, "AddDoubleLine", nil); rawset(GameTooltip, "Show", nil)
        local plain = {}
        for _, l in ipairs(lines) do
            plain[#plain + 1] = (l:gsub("|T[^|]*|t", function(icon)
                return icon:find("GoldIcon") and "g" or icon:find("SilverIcon") and "s" or "c" end):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
        end
        return table.concat(plain, "\n")
    end
    local t = tipFor(262889)
    EXPECT(t:find("Auction price (ProfessionBuddy): = 12s", 1, true) and not t:find("Fill cost", 1, true), "sealed writ tooltip:\n" .. t)
    EXPECT(not tipFor(262888):find("ProfessionBuddy", 1, true), "an unpriced sealed writ showed a PB line")
    -- recorded and scanned
    EXPECT(AP:Wanted(262889) and AP:Wanted(248549), "Wanted: the unopened ones")
    local chars, me = PB.db.characters, PB:PlayerKey()
    local inv = chars[me].inventory or {}
    chars[me].inventory = inv
    inv.bags, inv.bank = inv.bags or {}, inv.bank or {}
    local keepB, keepK = inv.bags[262889], inv.bank[248549]
    inv.bags[262889], inv.bank[248549] = 2, 1
    local ids = {}
    for _, e in ipairs(AP:MaterialList()) do ids[e.id] = true end
    EXPECT(ids[262889] and ids[248549] and not ids[262888], "Scan my materials and the unopened ones")
    -- Crates and writs
    UI:Show()
    for i, tab in ipairs(UI.frame.tabs) do if tab.name == "shuffle" then UI:SelectTab(i) end end
    FLUSH()
    SP:SetView("crates")
    CV.typeFilter, CV.profFilter, CV.bagsOnly, CV.readyOnly, CV.sortKey, CV.sortAsc = "All", nil, false, false, "cost", true
    CV:Refresh()
    local rows = {}
    for _, e in ipairs(CV.all) do if e.unopened then rows[e.id] = e end end
    local w, c = rows[262889], rows[248549]
    EXPECT(w and c and rows[262888] and w.kind == "writ" and c.kind == "crate" and w.sells == 1200 and c.sells == 300
           and w.inBags and c.inBags and not rows[262888].inBags, "unopened rows")
    -- You hold one: the two held, among the rest
    CV.bagsOnly = true; CV:Repaint()
    local seen = {}
    for _, e in ipairs(CV.list) do seen[e.id] = true end
    EXPECT(seen[262889] and seen[248549] and not seen[262888], "You hold one and the unopened ones")
    -- Type
    CV.bagsOnly = false; CV.typeFilter = "Writs"; CV:Repaint()
    seen = {}
    for _, e in ipairs(CV.list) do seen[e.id] = true end
    EXPECT(seen[262889] and not seen[248549], "Type: Writs")
    CV.typeFilter = "All"
    -- Ready to fill leaves them out
    CV.readyOnly = true; CV:Repaint()
    for _, e in ipairs(CV.list) do EXPECT(not e.unopened, "Ready to fill listed an unopened one") end
    CV.readyOnly = false
    -- blanks sort last both ways on Needs, You hold, To buy, Crafted by;
    -- Sells sorts them by price
    for _, key in ipairs({ "needs", "hold", "cost", "by" }) do
        for _, asc in ipairs({ true, false }) do
            CV.sortKey, CV.sortAsc = key, asc; CV:Repaint()
            local blank = false
            for _, e in ipairs(CV.list) do
                if e.unopened then blank = true
                elseif CV:SortValue(e, key) ~= nil then
                    EXPECT(not blank, key .. " " .. tostring(asc) .. ": an unopened row before a filled one")
                end
            end
        end
    end
    CV.sortKey, CV.sortAsc = "sells", false; CV:Repaint()
    local wi, ci
    for i, e in ipairs(CV.list) do if e == w then wi = i elseif e == c then ci = i end end
    EXPECT(wi and ci and wi < ci, "Sells: the 12s writ before the 3s crate")
    -- the row shows Unopened and only its price; the tooltip how many you hold
    CV.sortKey, CV.sortAsc = "sells", false; CV:Repaint()
    local shown
    for _, r in ipairs(CV.rows) do if r._entry == w then shown = r end end
    EXPECT(shown and shown.needsText:GetText():find("Unopened", 1, true) and shown.holdText:GetText() == ""
           and shown.costText:GetText() == "" and shown.byText:GetText() == "" and shown.sellsText:GetText() ~= "",
           "the unopened row")
    local lines = {}
    rawset(GameTooltip, "AddDoubleLine", function(_, l, r) lines[#lines + 1] = tostring(l) .. " " .. tostring(r) end)
    rawset(GameTooltip, "AddLine", function(_, l) lines[#lines + 1] = tostring(l) end)
    rawset(GameTooltip, "SetItemByID", function() end)
    shown:GetScript("OnEnter")(shown)
    shown:GetScript("OnClick")(shown)   -- nothing to open, no error
    rawset(GameTooltip, "AddDoubleLine", nil); rawset(GameTooltip, "AddLine", nil); rawset(GameTooltip, "SetItemByID", nil)
    local lt = table.concat(lines, "\n")
    EXPECT(lt:find("You and your alts hold 2.", 1, true) and not lt:find("To buy", 1, true), "unopened row tooltip:\n" .. lt)
    inv.bags[262889], inv.bank[248549] = keepB, keepK
    Auctionator, S.priceAuctionator, S.showPrices = keepAuc, keepAucOn, keepShow
    P:ClearRecorded(); P:ResetListCache()
    CV.sortKey, CV.sortAsc = "cost", true
    SP:SetView("shuffle")
    UI:Hide(); FLUSH()
end
F105()
print("  PASS F105 2.2.0 TEST-c5: the unopened Waylaid Crate and Sealed writs: listed in Crates and writs with what they sell for (Unopened, blank columns sorting last), You hold one, Type, their tooltip price, recorded and scanned when held")

-- F106 2.2.0 TEST-c6 (m4ru): the main window was 600 x 450 and its lists
-- cut names short; it is the profession window's 740 x 540. Every list
-- fills its taller space without a row below the window, the columns of
-- the Shuffle tab, Crates and writs and the Guild tab spread over the
-- wider rows and stop short of the scroll bar; "Vendor pays" is "Vendor"
-- with a tooltip; switching the Shuffle tab's view closes an open list
local function F106()
    local PB = ProfBuddy
    local UI, TSF, SP, CV, GP, FP, OP = PB.UI, PB.TradeSkillFrame, PB.ShufflePanel, PB.CratesView,
        PB.GuildPanel, PB.FriendsPanel, PB.OrdersPanel
    TSF:EnsureFrame()
    local ws, ts = rawget(UI.frame, "_size"), rawget(TSF.frame, "_size")
    EXPECT(ws and ts and ws[1] == 740 and ws[2] == 540 and ws[1] == ts[1] and ws[2] == ts[2],
           "main window " .. tostring(ws and ws[1]) .. " x " .. tostring(ws and ws[2]))
    local W, H = ws[1], ws[2]
    local contentW, contentH = W - 20, H - UI.CONTENT_TOP - 10   -- UI:AddTab's content frame
    local rowW = contentW - 16                                     -- rows stop at the scroll bar
    UI:Show()
    for i, tab in ipairs(UI.frame.tabs) do UI:SelectTab(i) end   -- builds every tab
    FLUSH()
    for i, tab in ipairs(UI.frame.tabs) do if tab.name == "shuffle" then UI:SelectTab(i) end end
    FLUSH()
    SP:SetView("crates"); SP:SetView("shuffle")
    -- columns: in order, apart, and 8 px or more short of the scroll bar
    local function columns(label, btns, order)
        local prevEnd = -1
        for _, key in ipairs(order) do
            local b = btns[key]
            local x, w = rawget(b, "_lastPoint")[2], rawget(b, "_size")[1]
            EXPECT(x > prevEnd, label .. ": " .. key .. " overlaps the column before it")
            prevEnd = x + w
        end
        EXPECT(prevEnd <= rowW - 8, label .. ": the last column ends at " .. prevEnd .. ", the scroll bar starts at " .. rowW)
    end
    columns("Shuffle", SP.headerBtns, { "recipe", "who", "cost", "sell", "profit", "roi", "hour" })
    columns("Crates and writs", CV.headerBtns, { "name", "needs", "hold", "cost", "by", "sells" })
    columns("Guild", GP.headerBtns, { "name", "level", "rank", "status", "professions" })
    EXPECT(rawget(SP.headerBtns.recipe, "_size")[1] > 172 and rawget(SP.headerBtns.who, "_size")[1] > 86
           and rawget(CV.headerBtns.name, "_size")[1] > 168 and rawget(CV.headerBtns.needs, "_size")[1] > 132
           and rawget(GP.headerBtns.name, "_size")[1] > 104, "the name columns did not get the room")
    -- rows: they fill the list, and none hangs below the window
    local function rows(label, n, rowH, space)
        EXPECT(n * rowH <= space and (n + 1) * rowH > space,
               label .. ": " .. n .. " rows of " .. rowH .. " in " .. space .. " px")
    end
    rows("Shuffle", #SP.rows, 20, contentH - 52 - 18 - 2)
    rows("Guild", #GP.rows, 20, contentH - 52 - 18 - 2)
    rows("Crates and writs", #CV.rows, 20, contentH - 26 - 26 - 18 - 2 - 18)
    rows("Friends", #FP.rows, 22, contentH - 28 - 4 - 18 - 2)
    EXPECT(#OP.activeCtx.rows * 36 <= contentH - 24 - 2 and #OP.activeCtx.rows == 12, "Orders: " .. #OP.activeCtx.rows)
    -- the side panels keep the main window's height
    OP:BuildHistoryPanel(); OP:BuildFindPanel()
    for _, f in ipairs({ OP.histFrame, OP.findFrame }) do
        EXPECT(rawget(f, "_size")[2] == H, "a side panel is not the window's height")
    end
    EXPECT(#OP.histCtx.rows * 36 <= H - 30 - 10, "Order history rows")
    -- Vendor, with its tooltip
    local sell = SP.headerBtns.sell
    EXPECT(sell.colLabel == "Vendor", "the heading reads " .. tostring(sell.colLabel))
    local lines, title = {}, nil
    rawset(GameTooltip, "SetText", function(_, t) title = t end)
    rawset(GameTooltip, "AddLine", function(_, t) lines[#lines + 1] = t end)
    sell:GetScript("OnEnter")(sell)
    rawset(GameTooltip, "SetText", nil); rawset(GameTooltip, "AddLine", nil)
    EXPECT(title == "Vendor" and (lines[1] or ""):find("What a vendor pays for what one craft makes", 1, true),
           "Vendor tooltip: " .. tostring(title) .. " / " .. tostring(lines[1]))
    -- switching the view closes an open list, both ways
    SP.whoDD.listFrame:Show()
    SP.viewBtns.crates:GetScript("OnClick")(SP.viewBtns.crates); FLUSH()
    EXPECT(SP.view == "crates" and not SP.whoDD.listFrame:IsShown(), "the Who list stayed open on Crates and writs")
    CV.typeDD.listFrame:Show()
    SP.viewBtns.shuffle:GetScript("OnClick")(SP.viewBtns.shuffle); FLUSH()
    EXPECT(SP.view == "shuffle" and not CV.typeDD.listFrame:IsShown(), "the Type list stayed open on Vendor shuffle")
    UI:Hide(); FLUSH()
end
F106()
print("  PASS F106 2.2.0 TEST-c6: the main window is the profession window's 740 x 540; every list fills it with no row below the window; Shuffle, Crates and writs and Guild columns spread out and stop short of the scroll bar; side panels keep its height; Vendor heading and tooltip; a view switch closes an open list")

-- F107 2.2.0 TEST-c7 (m4ru, TEST-c6 step 2): the two windows had their own
-- size and their own place, so going Back or to a bottom tab moved and
-- resized PB. They share the profession window's size setting and its
-- position (the profession window's win, his call), every open, also with
-- keeping off; the main window's own size setting is gone
local function F107()
    local PB = ProfBuddy
    local UI, TSF, S = PB.UI, PB.TradeSkillFrame, PB.db.settings
    local function open() C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH() end
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    if UI.frame:IsShown() then UI.frame:Hide(); FLUSH() end
    C_TradeSkillUI.CloseTradeSkill(); FLUSH()
    EXPECT(S.mainWindowScale == nil, "the main window still has its own size setting")
    -- frames that keep a scale and report where they are put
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
    local keepScale, keepKeep, keepRemember = S.professionWindowScale, S.keepWindowState, S.rememberWindowState
    S.rememberWindowState = true
    for _, keep in ipairs({ true, false }) do
        S.keepWindowState = keep
        UI._livePos = nil
        S.professionWindowScale = 1.2
        -- Leatherworking at 1.2, moved to (300, 900) on screen
        open()
        T:ClearAllPoints(); T:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 300 / 1.2, 900 / 1.2)
        T:GetScript("OnDragStop")(T)
        EXPECT(math.abs(T:GetScale() - 1.2) < 0.001, "keep " .. tostring(keep) .. ": the profession window's size")
        -- the Characters bottom tab: the main window in the same space
        TSF.navTabs[1]:GetScript("OnClick")(TSF.navTabs[1]); FLUSH()
        local x, y = placed(M)
        EXPECT(M:IsShown() and math.abs(M:GetScale() - 1.2) < 0.001 and x and math.abs(x * 1.2 - 300) < 0.01
               and math.abs(y * 1.2 - 900) < 0.01,
               "keep " .. tostring(keep) .. ": the main window is not where Leatherworking was: "
               .. tostring(x) .. "," .. tostring(y) .. " at " .. tostring(M:GetScale()))
        -- moved, and the grip right-clicked back to 100%: Back opens
        -- Leatherworking there, at 100%
        M:ClearAllPoints(); M:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", 120, 760)
        M:GetScript("OnDragStop")(M)
        UI.scaleGrip:GetScript("OnClick")(UI.scaleGrip)
        EXPECT(S.professionWindowScale == 1, "keep " .. tostring(keep) .. ": the main window's grip did not set the shared size")
        UI.backBtn:GetScript("OnClick")(UI.backBtn); FLUSH()
        x, y = placed(T)
        -- the grip keeps the corner on the screen: (120, 760) at 1.2 is
        -- (144, 912) at 100%
        EXPECT(T:IsShown() and math.abs(T:GetScale() - 1) < 0.001 and math.abs(x - 144) < 0.01 and math.abs(y - 912) < 0.01,
               "keep " .. tostring(keep) .. ": Back did not open Leatherworking where the main window was: "
               .. tostring(x) .. "," .. tostring(y) .. " at " .. tostring(T:GetScale()))
        T:Hide(); FLUSH()
        C_TradeSkillUI.CloseTradeSkill(); FLUSH()
    end
    -- after a reload, keeping on: the main window opens where the profession
    -- window was kept; an older build's own main position is not used
    S.keepWindowState = true
    local w = PB.db.windows[PB:PlayerKey()]
    w.pos = { profession = { x = 400, y = 950 }, main = { x = 10, y = 300 } }
    UI._livePos = nil
    rawset(M, "_pbPosRestored", false)
    UI:Show(); FLUSH()
    local x, y = placed(M)
    EXPECT(x == 400 and y == 950, "after a reload the main window is not at the kept position: " .. tostring(x) .. "," .. tostring(y))
    UI:Hide(); FLUSH()
    for _, f in ipairs(frames) do
        for _, k in ipairs({ "GetWidth", "GetHeight", "SetScale", "GetScale", "GetLeft", "GetTop" }) do rawset(f, k, nil) end
    end
    rawset(UIParent, "GetWidth", nil); rawset(UIParent, "GetHeight", nil)
    S.professionWindowScale, S.keepWindowState, S.rememberWindowState = keepScale, keepKeep, keepRemember
    w.pos = nil
    UI._livePos = nil
end
F107()
print("  PASS F107 2.2.0 TEST-c7: the main and profession windows share one size (the profession window's setting, either grip sets it) and one place: a bottom tab and Back open each in the other's space, keeping on or off; after a reload both use the profession window's kept position")

-- F108 2.2.0 TEST-c8 (m4ru, TEST-c7 re-scan and step 6): (1) the shared
-- size gave the two windows different sizes near the screen's limit: each
-- counted only its own side panels (the main window Order history, the
-- profession window the Material Calculator); both count all of them.
-- (2) the Characters tab's profession rows, 15 px in, had the bars' width
-- and ran 15 px past them to the scroll bar; every row ends at the scroll
-- child's right edge, and the scroll bar ends where every other tab's does
local function F108()
    local PB = ProfBuddy
    local UI, TSF, OP, CP = PB.UI, PB.TradeSkillFrame, PB.OrdersPanel, PB.CharacterPanel
    TSF:EnsureFrame()
    OP:BuildHistoryPanel(); OP:BuildFindPanel()
    local sized = { [TSF.frame] = 740, [UI.frame] = 740, [TSF.calcPanel] = 280, [OP.histFrame] = 470, [OP.findFrame] = 470 }
    for f, w in pairs(sized) do
        rawset(f, "GetWidth", function() return w end)
        rawset(f, "GetHeight", function() return 540 end)
    end
    local function screen(w, h)
        rawset(UIParent, "GetWidth", function() return w end)
        rawset(UIParent, "GetHeight", function() return h end)
    end
    for _, case in ipairs({ { 1366, 768, 1.5, 1.12 }, { 1024, 768, 1, 0.84 }, { 1920, 768, 1.3, 1.3 } }) do
        screen(case[1], case[2])
        local lw = UI:FitScale(TSF.frame, case[3], { TSF.calcPanel })
        local main = UI:FitScale(UI.frame, case[3], UI.scaleFollowers)
        EXPECT(lw == main and math.abs(lw - case[4]) < 0.001,
               case[1] .. "x" .. case[2] .. " at " .. case[3] .. ": profession window " .. lw .. ", main window " .. main)
    end
    for f in pairs(sized) do rawset(f, "GetWidth", nil); rawset(f, "GetHeight", nil) end
    rawset(UIParent, "GetWidth", nil); rawset(UIParent, "GetHeight", nil)
    -- the Characters tab: every row, bar and line ends at the same edge
    UI:Show()
    for i, tab in ipairs(UI.frame.tabs) do if tab.name == "characters" then UI:SelectTab(i) end end
    FLUSH()
    local W = CP.scrollChild:GetWidth()
    local kinds = {}
    local function edges(label)
        local checked = 0
        for kind, pool in pairs(CP._pools) do
            for i = 1, pool.n do
                local o = pool.objs[i]
                local sz, p = rawget(o, "_size"), rawget(o, "_lastPoint")
                if sz and type(sz[1]) == "number" and p and p[1] == "TOPLEFT" and type(p[2]) == "number" then
                    EXPECT(math.abs(p[2] + sz[1] - W) < 0.001, label .. ": " .. kind .. " at x " .. p[2]
                           .. " ends at " .. (p[2] + sz[1]) .. ", not at " .. W)
                    checked = checked + 1
                    kinds[kind] = true
                end
            end
        end
        EXPECT(checked >= 3, label .. ": no rows checked: " .. checked)
    end
    CP._searchText = nil
    CP:Refresh()
    edges("Characters")
    -- a search: its section lines and result rows too
    CP._searchText = "light leather"
    local keepFold = CP._searchFactionCollapsed
    CP._searchFactionCollapsed = setmetatable({}, { __index = function() return false end })   -- every result open
    CP:Refresh()
    -- the stand-in's textures record no size or place: the section lines
    -- get recorders, and the search draws again
    for _, t in ipairs(CP._pools.divider and CP._pools.divider.objs or {}) do
        rawset(t, "SetSize", function(self, w, h) rawset(self, "_size", { w, h }) end)
        rawset(t, "SetPoint", function(self, ...) rawset(self, "_lastPoint", { ... }) end)
    end
    CP:Refresh()
    edges("Characters search")
    CP._searchFactionCollapsed = keepFold
    CP._searchText = nil
    CP:Refresh()
    for _, k in ipairs({ "profRow", "divider", "searchCharRow" }) do
        EXPECT(kinds[k], "no " .. k .. " checked")
    end
    UI:Hide(); FLUSH()
    -- unopened crates and writs: under Prof: All only
    local SP, CV = PB.ShufflePanel, PB.CratesView
    UI:Show()
    for i, tab in ipairs(UI.frame.tabs) do if tab.name == "shuffle" then UI:SelectTab(i) end end
    FLUSH()
    local S = PB.db.settings
    local keepShow = S.showPrices
    S.showPrices = true   -- the list is empty with prices off
    SP:SetView("crates")
    CV.typeFilter, CV.profFilter, CV.bagsOnly, CV.readyOnly = "All", nil, false, false
    CV:Refresh()
    local unopened = 0
    for _, e in ipairs(CV.list) do if e.unopened then unopened = unopened + 1 end end
    EXPECT(unopened == 6, "Prof: All lists " .. unopened .. " unopened")
    CV.profFilter = "Not crafted"; CV:Repaint()
    for _, e in ipairs(CV.list) do EXPECT(not e.unopened, "Prof: Not crafted lists an unopened one") end
    CV.profFilter = nil
    S.showPrices = keepShow
    SP:SetView("shuffle")
    UI:Hide(); FLUSH()
end
F108()
print("  PASS F108 2.2.0 TEST-c8: windows on one size setting count each other's side panels, so they get one size at every screen; the Characters tab's rows all end at the same edge")

-- F109 2.2.0 TEST-c9 (m4ru, TEST-c8 step 5): the 740-wide window moved
-- the Friends row's controls right by 96, all but Order, which sat over
-- Sync and the Auto-sync box. No two controls in a row overlap.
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
local function F109()
    local PB = ProfBuddy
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
F109()
print("  PASS F109 2.2.0 TEST-c9: no two controls in a Friends row overlap, Order included, and none runs under the scroll bar")

-- F110 2.2.0 (Lucido): Can make counting your bank. The recipe list's
-- "[6] [10]" and the detail panel's "Can make: 6, 10 with bank", the bank
-- part in the Reagents list's azure; none where it would be wrong; the
-- counts draw again when the bank changes with the profession open
local function F110()
    local PB = ProfBuddy
    if not (TSF.frame and TSF.frame:IsShown()) then C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH() end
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
    local hide = { name = "Cured Rugged Hide", isKnown = true, numAvail = 3, itemID = 15407, spellID = 19047,
                   category = "Leather", reagents = { { itemID = 8171, count = 1, name = "Rugged Hide" } } }
    table.insert(st.recipes, 1, hide)
    st.selected = hide.name
    ITEM_COUNT[8171], inv.bank[8171] = 3, 2
    draw()
    EXPECT(can():find("Can make: 3 (6)|r|cff3fc7ff, 5 (10) with bank|r", 1, true), "makes 2: " .. can())
    table.remove(st.recipes, 1)
    -- a recipe as the game lists it (not a test entry): its materials
    -- carry item IDs. Light Leather, 3 scraps each, the game's count 14
    local live
    for _, e in ipairs(st.recipes) do if e.name == "Light Leather" and e.isKnown then live = e end end
    EXPECT(live and live.reagents and live.reagents[1] and live.reagents[1].itemID == 2934, "the game's Light Leather has no material ID")
    ITEM_COUNT[2934], inv.bank[2934] = 44, 6
    EXPECT(TSF:BankCraftCount(live, live.numAvail) == 16, "the game's Light Leather with the bank: "
           .. tostring(TSF:BankCraftCount(live, live.numAvail)) .. " (game count " .. tostring(live.numAvail) .. ")")
    ITEM_COUNT[2934], inv.bank[2934] = nil, nil
    -- the bank opened with the profession open: the counts draw again
    st.selected = kit.name
    kit.reagents = { { itemID = 2318, count = 1, name = "Light Leather" } }
    ITEM_COUNT[2318], kit.numAvail, inv.bank = 4, 4, {}
    draw()
    EXPECT(not list():find("3fc7ff", 1, true), "a bank count before the bank opened: " .. list())
    Enum.BankType = Enum.BankType or { Character = 0, Account = 2 }
    local keepCB = C_Bank
    C_Bank = { FetchPurchasedBankTabIDs = function(t) return t == 0 and { 6 } or {} end }
    BAGS[6] = { [1] = { id = 2318, count = 5 } }
    FIRE("BANKFRAME_OPENED")
    EXPECT(list():find("|cff3fc7ff[9]|r", 1, true) and can():find(", 9 with bank", 1, true),
           "the bank's visit did not redraw: " .. list() .. " / " .. can())
    FIRE("BANKFRAME_CLOSED")
    BAGS[6], C_Bank = nil, keepCB
    table.remove(st.recipes, 1)
    inv.bank, inv.bankScanned, st.scrollOffset, st._viewCharKey, st.selected = keepBank, keepScanned, keepOff, keepView, keepSel
    ITEM_COUNT = nil
    TSF:UpdateListRows(); TSF:RefreshDetailPanel()
end
F110()
print("  PASS F110 2.2.0: Can make counts your bank: [4] [10] and 'Can make: 4, 10 with bank' in azure, the bank alone as [6] and 'Can make: 0, 6 with bank', the items after each count, the name stops at the counts; none with no bank, an unseen bank, a game count not the bags', a cooldown, another character's list, a material with no ID; the bank's visit redraws")

-- F111 2.2.0 (GitHub #13, philippeop): click a material to go to the
-- recipe that makes it, with the crafts you still need in the box (bags
-- only; the bank's count in light blue on the hover line), "Back" under
-- Share to return (its tooltip names the recipe); another of your professions opens on WoW: Forever;
-- someone's saved list jumps within it and fills the order box; the
-- Material Calculator's rows do the same
local function F111()
    local PB = ProfBuddy
    local TSF, DS, RDB = PB.TradeSkillFrame, PB.DataStore, PB.RecipeDB
    local st = TSF.state
    if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    TS_REOPEN(165); TS_LIST_READY(); FLUSH()
    EXPECT(TSF.frame:IsShown() and st.profName == "Leatherworking" and not st._viewCharKey, "Leatherworking did not open")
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
    -- a recipe you pick yourself in the list, as a click on its row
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
    -- the Back button's tooltip
    local function backTip()
        local out = {}
        rawset(GameTooltip, "SetText", function(_, t) out[#out + 1] = tostring(t) end)
        rawset(GameTooltip, "AddLine", function(_, t) out[#out + 1] = tostring(t) end)
        rawset(GameTooltip, "Show", function() end)
        TSF.detBack:GetScript("OnEnter")(TSF.detBack)
        rawset(GameTooltip, "SetText", nil); rawset(GameTooltip, "AddLine", nil); rawset(GameTooltip, "Show", nil)
        return table.concat(out, "\n")
    end
    -- a craft that makes more than one: Coarse Dynamite makes 2 (1-3), so
    -- 5 with none in bags is 3 crafts
    local c3 = TSF:CraftsForMaterial({ prof = "Engineering", name = "Coarse Dynamite" }, 4365, 5)
    EXPECT(c3 == 3, "crafts for 5 Coarse Dynamite: " .. tostring(c3))
    local cloak = "Handstitched Leather Cloak"
    EXPECT(TSF:SelectRecipeForView(cloak, false), "no Handstitched Leather Cloak in the list")
    TSF.qtyBox:SetText("5")
    -- 2 Light Leather a cloak, 5 cloaks: 10; 4 in bags, 2 more in the bank
    local t = lines(rowFor(2318))
    EXPECT(t:find("Click: go to Light Leather", 1, true) and t:find("Needs 6 crafted|cff3fc7ff, 4 with bank|r", 1, true), "hover:\n" .. t)
    EXPECT(rawget(rowFor(2318).hover, "_on"), "the Light Leather row is not lit")
    click(rowFor(2318))
    EXPECT(st.selected == "Light Leather" and TSF.qtyBox:GetText() == "6", "jump: " .. tostring(st.selected) .. " x" .. tostring(TSF.qtyBox:GetText()))
    EXPECT(TSF.detBack:IsShown() and TSF.detBack:GetText() == "Back", "no Back: " .. tostring(TSF.detBack:GetText()))
    EXPECT(backTip() == "Back to " .. cloak, "Back's tooltip: " .. backTip())
    -- under Share, right of the Difficulty line, one size for every recipe
    local bp = rawget(TSF.detBack, "_lastPoint")
    EXPECT(bp and bp[1] == "TOPRIGHT" and bp[2] == TSF.shareBtn and bp[3] == "BOTTOMRIGHT" and bp[4] == 0 and bp[5] == -13
           and (rawget(TSF.detBack, "_size") or {})[1] == 56 and rawget(TSF.detBack, "_points") == 1
           and TSF:CanMakeBottom() ~= TSF.detBack, "Back is not under Share")
    back()
    EXPECT(st.selected == cloak and TSF.qtyBox:GetText() == "5" and not TSF.detBack:IsShown(), "Back: " .. tostring(st.selected))
    -- a batch running keeps its count
    -- (3 left: a jump would put 2 there, 6 Light Leather less the 4 in bags)
    TSF._craftingActive = true
    TSF.qtyBox:SetText("3")
    click(rowFor(2318))
    EXPECT(st.selected == "Light Leather" and TSF.qtyBox:GetText() == "3", "a jump during a batch changed the count")
    TSF._craftingActive = false
    back()
    -- a modifier click links, no jump; a vendor material has no click
    MODIFIER_DOWN = true
    click(rowFor(2318))
    MODIFIER_DOWN = nil
    EXPECT(st.selected == cloak, "a shift-click jumped")
    EXPECT(not lines(rowFor(2320)):find("Click", 1, true) and not rawget(rowFor(2320).hover, "_on"), "a hint on Coarse Thread")
    click(rowFor(2320))
    EXPECT(st.selected == cloak, "a click on Coarse Thread jumped")
    -- hidden by the search: the jump clears it
    st.searchText = "cloak"
    if TSF.searchBox then TSF.searchBox:SetText("cloak") end
    TSF:RefreshRecipeList()
    TSF:RefreshDetailPanel()
    click(rowFor(2318))
    EXPECT(st.selected == "Light Leather" and (st.searchText or "") == "", "the search kept Light Leather hidden")
    -- picking another recipe yourself drops the trail, and the quantity
    -- starts at 1, as Blizzard's window does; the same recipe again keeps it
    TSF.qtyBox:SetText("7")
    EXPECT(pick("Light Armor Kit"), "no Light Armor Kit to pick")
    EXPECT(not TSF.detBack:IsShown() and TSF._jumpStack == nil, "the trail stayed")
    EXPECT(TSF.qtyBox:GetText() == "1", "a recipe picked kept the quantity " .. tostring(TSF.qtyBox:GetText()))
    TSF.qtyBox:SetText("4")
    TSF:RefreshDetailPanel()
    pick("Light Armor Kit")
    EXPECT(TSF.qtyBox:GetText() == "4", "a refresh or the same recipe reset the quantity")
    -- a batch running keeps its count when you pick another recipe
    TSF._craftingActive = true
    TSF.qtyBox:SetText("3")
    pick(cloak)
    EXPECT(st.selected == cloak and TSF.qtyBox:GetText() == "3", "a pick during a batch changed the count")
    TSF._craftingActive = false
    -- closed and opened again on the same recipe (Remember window state
    -- on): 1, as Blizzard's OnShow sets it
    local keepRemember = PB.db.settings.rememberWindowState
    PB.db.settings.rememberWindowState = true
    TSF.qtyBox:SetText("8")
    TSF.frame:Hide(); FLUSH()
    TS_REOPEN(165); TS_LIST_READY(); FLUSH()
    EXPECT(TSF.frame:IsShown() and st.selected == cloak and TSF.qtyBox:GetText() == "1",
           "reopened on " .. tostring(st.selected) .. " with the quantity " .. tostring(TSF.qtyBox:GetText()))
    PB.db.settings.rememberWindowState = keepRemember
    for _, r in ipairs(TSF.reagentRows) do
        rawset(r.hover, "Show", function(x) rawset(x, "_on", true) end)
        rawset(r.hover, "Hide", function(x) rawset(x, "_on", false) end)
    end
    -- the bank covers it all: "none with bank"
    TSF:SelectRecipeForView(cloak, false)
    TSF.qtyBox:SetText("5")
    inv.bank = { [2318] = 8 }
    t = lines(rowFor(2318))
    EXPECT(t:find("Needs 6 crafted|cff3fc7ff, none with bank|r", 1, true), "bank covers it:\n" .. t)
    ITEM_COUNT[2318] = 10
    t = lines(rowFor(2318))
    EXPECT(t:find("You have enough", 1, true) and not t:find("with bank", 1, true), "bags cover it:\n" .. t)
    ITEM_COUNT[2318] = 4
    inv.bank = { [2318] = 2 }
    -- another of your professions (a stand-in: Cooking's Charred Wolf
    -- Meat makes Coarse Thread): WoW: Forever opens Cooking on it
    local keepItr = RDB.itemToRecipe[2320]
    RDB.itemToRecipe[2320] = { { recipeName = "Charred Wolf Meat", profName = "Cooking" } }
    local me = DS:GetCharacter()
    local keepCookProf = me.professions.Cooking
    me.professions.Cooking = keepCookProf or { skillLevel = 1, recipes = {} }
    me.professions.Cooking.recipes = me.professions.Cooking.recipes or {}
    local keepWolf = me.professions.Cooking.recipes["Charred Wolf Meat"]
    me.professions.Cooking.recipes["Charred Wolf Meat"] = keepWolf or {}
    TSF:SelectRecipeForView(cloak, false)
    TSF.qtyBox:SetText("3")
    ITEM_COUNT[2320] = 1    -- 3 cloaks take 3 Coarse Thread, 1 in bags: 2 crafts
    t = lines(rowFor(2320))
    EXPECT(t:find("Click: go to Charred Wolf Meat (Cooking)", 1, true) and t:find("Needs 2 crafted", 1, true), "other profession hover:\n" .. t)
    TS_CALLS = {}
    click(rowFor(2320))
    local opened = false
    for _, c in ipairs(TS_CALLS) do if c == "OpenTradeSkill:185" then opened = true end end
    EXPECT(opened, "Cooking was not opened: " .. table.concat(TS_CALLS, ","))
    TS_LIST_READY(); FLUSH()
    EXPECT(st.profName == "Cooking" and st.selected == "Charred Wolf Meat" and TSF.qtyBox:GetText() == "2",
           "in Cooking: " .. tostring(st.profName) .. " / " .. tostring(st.selected) .. " x" .. tostring(TSF.qtyBox:GetText()))
    EXPECT(TSF.detBack:IsShown() and backTip() == "Back to " .. cloak, "no Back in Cooking")
    back()
    TS_LIST_READY(); FLUSH()
    EXPECT(st.profName == "Leatherworking" and st.selected == cloak and TSF.qtyBox:GetText() == "3",
           "back in Leatherworking: " .. tostring(st.profName) .. " / " .. tostring(st.selected) .. " x" .. tostring(TSF.qtyBox:GetText()))
    -- the Material Calculator's rows: its own count for the quantity
    TSF.qtyBox:SetText("5")
    if not (TSF.calcPanel and TSF.calcPanel:IsShown()) then TSF:ToggleCalcPanel() end
    TSF:RefreshCalcPanel()
    local crow
    for _, r in ipairs(TSF.calcRows or {}) do
        rawset(r.hover, "Show", function(x) rawset(x, "_on", true) end)
        rawset(r.hover, "Hide", function(x) rawset(x, "_on", false) end)
        if r:IsShown() and r.itemID == 2318 and r.calcNeed == 10 then crow = r end
    end
    EXPECT(crow, "no Light Leather row of 10 in the Material Calculator")
    -- the stand-in answers an unset field with a stub; the game answers nil
    local pr = rawget(crow, "price")
    if pr == nil or getmetatable(pr) then rawset(crow, "price", false) end
    t = lines(crow)
    EXPECT(t:find("Click: go to Light Leather", 1, true) and t:find("Needs 6 crafted", 1, true) and rawget(crow.hover, "_on"), "calculator hover:\n" .. t)
    click(crow)
    EXPECT(st.selected == "Light Leather" and TSF.qtyBox:GetText() == "6", "calculator jump: " .. tostring(st.selected))
    back()
    TSF:ToggleCalcPanel()
    -- someone's saved list: the jump stays in it, never another profession,
    -- and fills the order box
    local fk = "Pal Jump-Forever"
    PB.db.characters[fk] = { isRemote = true, faction = UnitFactionGroup("player"), class = "WARRIOR",
        professions = { Leatherworking = { skillLevel = 50, maxSkill = 75,
            recipes = { ["Light Leather"] = {}, [cloak] = {} } } } }
    TSF:OpenWithCharacter(fk, "Leatherworking"); FLUSH()
    EXPECT(st._viewCharKey == fk, "the friend's list did not open")
    for _, r in ipairs(TSF.reagentRows) do
        rawset(r.hover, "Show", function(x) rawset(x, "_on", true) end)
        rawset(r.hover, "Hide", function(x) rawset(x, "_on", false) end)
    end
    TSF:SelectRecipeForView(cloak, false)
    TSF.composerQty:SetText("3")
    EXPECT(TSF:MaterialTarget(2320) == nil, "a friend's list offered your other profession")
    click(rowFor(2318))
    EXPECT(st.selected == "Light Leather" and st._viewCharKey == fk and TSF.composerQty:GetText() == "2",
           "friend jump: " .. tostring(st.selected) .. " x" .. tostring(TSF.composerQty:GetText()))
    back()
    EXPECT(st.selected == cloak and TSF.composerQty:GetText() == "3", "friend Back")
    -- on someone's list the order box starts at 1 for a recipe you pick
    EXPECT(pick("Light Leather") and TSF.composerQty:GetText() == "1", "friend pick kept the order quantity " .. tostring(TSF.composerQty:GetText()))
    TSF.frame:Hide(); FLUSH()
    PB.db.characters[fk] = nil
    RDB.itemToRecipe[2320] = keepItr
    me.professions.Cooking.recipes["Charred Wolf Meat"] = keepWolf
    me.professions.Cooking = keepCookProf
    inv.bank, inv.bankScanned = keepBank, keepScanned
    ITEM_COUNT = nil
    TSF._jumpStack = nil
end
F111()
print("  PASS F111 2.2.0 #13: a click on a material goes to its recipe with 'Needs N crafted' (bags; bank in light blue, 'none with bank'), Back under Share returns with the quantity; a recipe you pick or a reopened window starts at 1; a batch keeps its count; shift-click links; vendor materials don't jump; a search is cleared; another of your professions opens; the calculator's rows; a friend's list jumps within it and fills the order box")

-- F112 2.2.0 (Lucido, Kluga): the craft strip. From a craft's first cast to
-- its end, both windows show a strip across the bottom: the current cast
-- (UnitCastingInfo) and the whole batch with its time left, each with its
-- own Settings switch; the recipe list, the craft bar, the detail panel and
-- every main-window tab rise above it and show the rows that still fit. A
-- craft the game refuses shows nothing; in combat the change waits.
local function F112()
    local PB = ProfBuddy
    local TSF, UI, P, S = PB.TradeSkillFrame, PB.UI, PB.Prices, PB.db.settings
    local st = TSF.state
    local keepArm = TSF.ArmCraftWatchdog
    TSF.ArmCraftWatchdog = function() end
    local keepICL = InCombatLockdown
    local function cast(event) FIRE(event or "UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-guid", 2881) end
    local function clean()
        InCombatLockdown = keepICL
        CAST_INFO = nil
        if TSF.frame:IsShown() then TSF.frame:Hide() end
        if UI.frame:IsShown() then UI.frame:Hide() end
        C_TradeSkillUI.CloseTradeSkill(); FLUSH()
        TSF:StopCraftTracking()
    end
    local function shownRows()
        local n = 0
        for _, r in ipairs(TSF.listRows) do if r:IsShown() then n = n + 1 end end
        return n
    end
    local function y(frame) local p = rawget(frame, "_lastPoint"); return p and p[#p] end
    local strip = function() return TSF.craftStrip end
    for _, s0 in ipairs({ TSF.craftStrip, TSF:MainStrip() }) do
        for _, k in ipairs({ "cast", "batch" }) do
            rawset(s0[k], "SetValue", function(b, v) rawset(b, "_v", v) end)
        end
    end
    clean()
    S.craftBarCast, S.craftBarBatch = true, true
    TS_REOPEN(165); TS_LIST_READY(); FLUSH()
    -- the All view: more than 20 rows to fit
    local keepTab = st.showTab
    st.showTab = "all"; TSF:RefreshRecipeList()
    EXPECT(#st.recipes >= 20 and shownRows() == 20 and TSF:ListRows() == 20, "the list before a craft: " .. shownRows() .. " of " .. #st.recipes .. " tab " .. tostring(st.showTab))
    st.selected = "Light Leather"; TSF:UpdateCraftBar()
    -- clicked, not cast yet: no strip
    TSF:DoCraftImmediate(5)
    EXPECT(TSF._craftingActive and not strip():IsShown() and y(TSF.listPanel) == 30, "a strip before the first cast")
    TSF:UpdateCraftStrip()   -- a Settings click before the cast
    EXPECT(not strip():IsShown() and TSF:StripLift() == 0, "a strip before the first cast, after a refresh")
    -- the first cast: both bars, 2 x 14 + 3 between, 4 above: everything up 35
    CAST_INFO = { "Light Leather", "", 0, 999000, 1001000, true, nil, false, 2881 }
    cast("UNIT_SPELLCAST_START")
    EXPECT(strip():IsShown() and strip().cast:IsShown() and strip().batch:IsShown()
           and TSF:StripLift() == 35, "no strip at the first cast: lift " .. TSF:StripLift())
    EXPECT(y(TSF.listPanel) == 65 and y(TSF.craftBar) == 65 and y(TSF.composerBar) == 65 and y(TSF.ownHintBar) == 65
           and y(TSF.detailFrame) == 65 + 58 + 2 and y(TSF.enchantCraftBtn) == 65 + 58 - 6
           and y(TSF.settingsScroll) == 65,
           "the window did not rise: list " .. tostring(y(TSF.listPanel)) .. ", detail " .. tostring(y(TSF.detailFrame)))
    -- 540 - 106 - 65 = 369 px of list, 4 of it border: 18 rows of 20
    EXPECT(TSF:ListRows() == 18 and shownRows() == 18, "rows over the strip: " .. shownRows())
    -- halfway through a 2 s cast (GetTime 1000 s): the cast bar half full,
    -- the batch 0.5 of 5 crafts
    TSF:PaintStrip(strip())
    local per = P:CraftSeconds(2881)
    EXPECT(per >= 1.5, "seconds a craft: " .. tostring(per))
    local function want(n, left) return string.format("Crafting %d of 5, about %s left", n, (function(s0)
        s0 = math.floor(s0 + 0.5); return s0 >= 60 and string.format("%dm %02ds", math.floor(s0 / 60), s0 % 60) or (s0 .. "s") end)(left)) end
    EXPECT(rawget(strip().cast, "_v") == 0.5 and strip().cast.text:GetText() == "Light Leather",
           "cast bar: " .. tostring(rawget(strip().cast, "_v")) .. " " .. tostring(strip().cast.text:GetText()))
    EXPECT(math.abs(rawget(strip().batch, "_v") - 0.1) < 1e-9 and strip().batch.text:GetText() == want(1, 1 + 4 * per),
           "batch bar: " .. tostring(rawget(strip().batch, "_v")) .. " " .. tostring(strip().batch.text:GetText()))
    -- one done, between casts: 2 of 5, four crafts' time
    CAST_INFO = nil
    cast()
    TSF:PaintStrip(strip())
    EXPECT(strip():IsShown() and rawget(strip().cast, "_v") == 0 and math.abs(rawget(strip().batch, "_v") - 0.2) < 1e-9
           and strip().batch.text:GetText() == want(2, 4 * per), "after one craft: " .. tostring(strip().batch.text:GetText()))
    -- another spell casting is not the craft
    CAST_INFO = { "Hearthstone", "", 0, 999000, 1001000, false, nil, false, 8690 }
    TSF:PaintStrip(strip())
    EXPECT(rawget(strip().cast, "_v") == 0, "the cast bar filled for another spell")
    CAST_INFO = nil
    -- Settings: the cast bar off leaves the batch bar, 14 + 4 = 18 up, 19 rows
    S.craftBarCast = false; TSF:UpdateCraftStrip()
    EXPECT(strip():IsShown() and not strip().cast:IsShown() and strip().batch:IsShown() and TSF:StripLift() == 18
           and y(TSF.listPanel) == 48 and shownRows() == 19, "the batch bar alone: " .. TSF:StripLift() .. " " .. shownRows())
    -- a bar alone also carries the other's text: the batch bar the name,
    -- the cast bar the count
    TSF:PaintStrip(strip())
    EXPECT(strip().batch.text:GetText() == "Light Leather: " .. want(2, 4 * per):gsub("^Crafting ", ""),
           "the batch bar alone reads " .. tostring(strip().batch.text:GetText()))
    S.craftBarCast, S.craftBarBatch = true, false; TSF:UpdateCraftStrip()
    EXPECT(strip().cast:IsShown() and not strip().batch:IsShown() and TSF:StripLift() == 18, "the cast bar alone")
    TSF:PaintStrip(strip())
    EXPECT(strip().cast.text:GetText() == "Light Leather, 2 of 5",
           "the cast bar alone reads " .. tostring(strip().cast.text:GetText()))
    S.craftBarCast = false; TSF:UpdateCraftStrip()
    EXPECT(not strip():IsShown() and y(TSF.listPanel) == 30 and shownRows() == 20, "both off: a strip")
    S.craftBarCast, S.craftBarBatch = true, true; TSF:UpdateCraftStrip()
    EXPECT(strip():IsShown() and TSF:StripLift() == 35, "both back on")
    -- parked: the main window shows it, its tabs rise, Friends fits 2 rows
    -- fewer (22 px rows), Shuffle 2 fewer (20 px)
    for i = 1, 22 do PB.db.contacts["Pal" .. i .. "-Forever"] = { trusted = true, autoSync = false, lastSync = 0 } end
    TSF.navTabs[2]:GetScript("OnClick")(TSF.navTabs[2]); FLUSH()
    EXPECT(TSF._parked and UI.frame:IsShown() and TSF:MainStrip():IsShown(), "no strip in the main window")
    EXPECT(y(UI.frame.tabs[2].content) == 45 and UI:FitRows(19, 22) == 17 and UI:FitRows(12, 36) == 11,
           "the main window did not rise: " .. tostring(y(UI.frame.tabs[2].content)))
    local FP = PB.FriendsPanel
    local fr = 0
    for _, r in ipairs(FP.rows) do if r:IsShown() then fr = fr + 1 end end
    EXPECT(fr == 17, "Friends rows over the strip: " .. fr)
    -- every main-window list: its rows fit the space less the strip (F106's
    -- spaces), none hangs over it
    local SP, CV, GP, OP = PB.ShufflePanel, PB.CratesView, PB.GuildPanel, PB.OrdersPanel
    local contentH = 540 - UI.CONTENT_TOP - 10 - 35
    local function fits(label, n, rowH, space)
        EXPECT(n * rowH <= space and (n + 1) * rowH > space - rowH,
               label .. ": " .. n .. " rows of " .. rowH .. " in " .. space .. " px")
    end
    fits("Shuffle", SP.VisibleRows(), 20, contentH - 52 - 18 - 2)
    fits("Guild", GP.VisibleRows(), 20, contentH - 52 - 18 - 2)
    fits("Crates and writs", CV.VisibleRows(), 20, contentH - 26 - 26 - 18 - 2 - 18)
    fits("Friends", FP.VisibleRows(), 22, contentH - 28 - 4 - 18 - 2)
    -- the two Orders lists paint the rows that fit; the side panel's keep all
    local fake = {}
    for i = 1, 30 do fake[i] = { kind = "empty", text = "x" } end
    local function painted(ctx, paint)
        local keepItems, keepOff = ctx.items, ctx.scrollOffset
        ctx.items, ctx.scrollOffset = fake, 0
        paint(OP, ctx)
        local n = 0
        for _, r in ipairs(ctx.rows) do if r:IsShown() then n = n + 1 end end
        ctx.items, ctx.scrollOffset = keepItems, keepOff
        paint(OP, ctx)
        return n
    end
    EXPECT(painted(OP.activeCtx, OP.PaintList) == 11 and 11 * 36 <= contentH - 24 - 2, "Orders rows over the strip")
    EXPECT(painted(OP.boardCtx, OP.PaintBoardList) == 8, "Guild Board rows over the strip")
    OP:BuildHistoryPanel()
    EXPECT(painted(OP.histCtx, OP.PaintList) == #OP.histCtx.rows, "the history side panel lost rows")
    -- Crates and writs, painted
    for i, tab in ipairs(UI.frame.tabs) do if tab.name == "shuffle" then UI:SelectTab(i) end end
    FLUSH()
    -- (the harness's crate data is 5 rows: 30 unopened stand-ins)
    SP:SetView("crates")
    local keepList, keepCOff = CV.list, CV.scrollOffset
    CV.list, CV.scrollOffset = {}, 0
    for i = 1, 30 do CV.list[i] = { id = 900100 + i, name = "Crate " .. i, unopened = true } end
    CV:UpdateRows()
    local cr = 0
    for _, r in ipairs(CV.rows) do if r:IsShown() then cr = cr + 1 end end
    EXPECT(cr == CV.VisibleRows() and cr == 17, "Crates and writs rows over the strip: " .. cr)
    CV.list, CV.scrollOffset = keepList, keepCOff
    CV:Refresh()
    SP:SetView("shuffle")
    -- the Settings switches themselves (a stand-in check box keeps its tick)
    for _, cb in ipairs({ TSF.craftCastCB, TSF.craftBatchCB }) do
        rawset(cb, "SetChecked", function(x, v) rawset(x, "_ck", v and true or false) end)
        rawset(cb, "GetChecked", function(x) return rawget(x, "_ck") end)
    end
    TSF.craftCastCB:SetChecked(false)
    TSF.craftCastCB:GetScript("OnClick")(TSF.craftCastCB)
    EXPECT(S.craftBarCast == false and TSF:StripLift() == 18 and y(UI.frame.tabs[2].content) == 28
           and not TSF:MainStrip().cast:IsShown(), "the cast switch: " .. TSF:StripLift())
    TSF.craftCastCB:SetChecked(true)
    TSF.craftCastCB:GetScript("OnClick")(TSF.craftCastCB)
    TSF.craftBatchCB:SetChecked(false)
    TSF.craftBatchCB:GetScript("OnClick")(TSF.craftBatchCB)
    EXPECT(S.craftBarBatch == false and TSF:StripLift() == 18 and not TSF:MainStrip().batch:IsShown(), "the batch switch")
    TSF.craftBatchCB:SetChecked(true)
    TSF.craftBatchCB:GetScript("OnClick")(TSF.craftBatchCB)
    EXPECT(TSF:StripLift() == 35 and y(UI.frame.tabs[2].content) == 45, "both switches back")
    for i, tab in ipairs(UI.frame.tabs) do if tab.name == "friends" then UI:SelectTab(i) end end
    FLUSH()
    -- the batch ends while parked: gone from both, everything back down
    cast(); cast(); cast(); cast()
    EXPECT(not TSF._craftingActive and not TSF:MainStrip():IsShown() and not strip():IsShown()
           and y(UI.frame.tabs[2].content) == 10 and UI:FitRows(19, 22) == 19, "the strip stayed after the batch")
    fr = 0
    for _, r in ipairs(FP.rows) do if r:IsShown() then fr = fr + 1 end end
    EXPECT(fr == 19, "Friends rows after the batch: " .. fr)
    for i = 1, 22 do PB.db.contacts["Pal" .. i .. "-Forever"] = nil end
    UI.backBtn:GetScript("OnClick")(UI.backBtn); FLUSH()
    EXPECT(TSF.frame:IsShown() and y(TSF.listPanel) == 30 and TSF:ListRows() == 20 and shownRows() == math.min(20, #st.recipes),
           "the list after the batch: " .. shownRows())
    -- a craft the game refuses never casts: no strip
    st.selected = "Light Leather"; TSF:UpdateCraftBar()
    TSF:DoCraftImmediate(5)
    cast("UNIT_SPELLCAST_FAILED")
    EXPECT(not TSF._craftingActive and not strip():IsShown(), "a strip for a refused craft")
    -- in combat the strip waits for combat's end
    TSF:DoCraftImmediate(5)
    InCombatLockdown = function() return true end
    cast("UNIT_SPELLCAST_START")
    EXPECT(not strip():IsShown() and y(TSF.listPanel) == 30, "the strip moved the window in combat")
    InCombatLockdown = keepICL
    FIRE("PLAYER_REGEN_ENABLED"); FLUSH()
    EXPECT(strip():IsShown() and y(TSF.listPanel) == 65, "no strip after combat")
    clean()
    EXPECT(not strip():IsShown() and not TSF:MainStrip():IsShown() and y(TSF.listPanel) == 30, "the strip after the stop")
    st.showTab = keepTab
    TSF.ArmCraftWatchdog = keepArm
end
F112()
print("  PASS F112 2.2.0: the craft strip from the first cast to the end in both windows: the cast bar (UnitCastingInfo, only the craft's), the batch bar 'Crafting 2 of 5, about 8s left', each switch on its own; the list, craft bar, detail panel and main-window tabs rise and fit their rows; none for a refused craft; held in combat")

-- F113 2.2.1 (Bran): a craft whose cast outlasts the 10-second watchdog.
-- Until 2.2.1 the watchdog fired 10 s into a Runecloth Belt (60 s on WoW:
-- Forever) and the strip went for the rest of the batch. Each cast now moves
-- it to that cast's end plus 10 s; a refused craft still stops at 10 s.
local function F113()
    local PB = ProfBuddy
    local TSF, P, S = PB.TradeSkillFrame, PB.Prices, PB.db.settings
    local st = TSF.state
    -- the real watchdog, its timers kept instead of run
    local arms = {}
    local realArm = TSF.ArmCraftWatchdog
    TSF.ArmCraftWatchdog = function(self, sec)
        local keep = C_Timer.After
        C_Timer.After = function(d, fn) arms[#arms + 1] = { sec = d, fn = fn } end
        realArm(self, sec)
        C_Timer.After = keep
    end
    local function cast(event) FIRE(event, "player", "Cast-guid", 2881) end
    local function last() return arms[#arms].sec end
    local strip = function() return TSF.craftStrip end
    local function clean()
        CAST_INFO = nil
        if TSF.frame:IsShown() then TSF.frame:Hide() end
        C_TradeSkillUI.CloseTradeSkill(); FLUSH()
        TSF:StopCraftTracking()
    end
    clean()
    S.craftBarCast, S.craftBarBatch = true, true
    TS_REOPEN(165); TS_LIST_READY(); FLUSH()
    st.selected = "Light Leather"; TSF:UpdateCraftBar()
    -- three 60 s casts (GetTime 1000 s)
    TSF:DoCraftImmediate(3)
    EXPECT(#arms == 1 and last() == 10, "the watchdog at the click: " .. tostring(arms[1] and arms[1].sec))
    CAST_INFO = { "Light Leather", "", 0, 1000000, 1060000, true, nil, false, 2881 }
    cast("UNIT_SPELLCAST_START")
    EXPECT(last() == 70, "the watchdog at the first cast: " .. tostring(last()))
    arms[1].fn()   -- 10 s after the click, mid-cast
    EXPECT(TSF._craftingActive and strip():IsShown(), "the strip went 10 s into the first cast")
    cast("UNIT_SPELLCAST_SUCCEEDED")
    EXPECT(last() == 10 and TSF._craftRemaining == 2, "between casts: " .. tostring(last()))
    local between = arms[#arms]
    cast("UNIT_SPELLCAST_START")
    EXPECT(last() == 70, "the watchdog at the second cast: " .. tostring(last()))
    between.fn(); arms[2].fn()   -- 10 s into the second cast, and the first's
    EXPECT(TSF._craftingActive and strip():IsShown(), "the strip went 10 s into the second cast")
    cast("UNIT_SPELLCAST_SUCCEEDED"); cast("UNIT_SPELLCAST_START")
    EXPECT(last() == 70 and TSF._craftingActive and strip():IsShown(), "the third cast")
    cast("UNIT_SPELLCAST_SUCCEEDED")
    EXPECT(not TSF._craftingActive and not strip():IsShown(), "the strip after the batch")
    -- no cast bar data: the recipe's cast time
    TSF:DoCraftImmediate(2)
    CAST_INFO = nil
    cast("UNIT_SPELLCAST_START")
    EXPECT(math.abs(last() - (P:CraftSeconds(2881) + 10)) < 1e-9, "the watchdog without cast data: " .. tostring(last()))
    TSF:StopCraftTracking()
    -- a craft the game refuses: no cast, stopped 10 s after the click
    TSF:DoCraftImmediate(2)
    EXPECT(last() == 10, "the watchdog for a refused craft: " .. tostring(last()))
    arms[#arms].fn()
    EXPECT(not TSF._craftingActive and not strip():IsShown(), "a refused craft still tracked")
    clean()
    TSF.ArmCraftWatchdog = realArm
end
F113()
print("  PASS F113 2.2.1 (Bran): a 60 s cast keeps the strip past the 10-second watchdog, every cast of the batch; without cast data the recipe's cast time; a refused craft still stops at 10 s")

-- F115 2.2.2 (m4ru): placed camp items. Their tooltip shows the item's
-- name; PB adds the benefit, the item's use spell text read from the game,
-- up to its first blank line and without "Requires a Campfire nearby.".
-- Empty text (the spell not loaded yet) adds nothing and asks the game to
-- load it; the line comes on a later pass, once per tooltip. The kit's own
-- name works too, item and unit tooltips get nothing, and it does not hang
-- on the gathering setting.
local function F115()
    local S = ProfBuddy.db.settings
    -- F93 clicks every Settings box, this one too
    S.campBenefitTooltip = true
    local lines, wraps = {}, {}
    for i = 1, 30 do
        local fs = _G["GameTooltipTextLeft" .. i] or CreateFrame("Frame", "GameTooltipTextLeft" .. i)
        rawset(fs, "SetText", function(_, t) lines[i] = t end)
        rawset(fs, "GetText", function() return lines[i] end)
    end
    local unit, item
    rawset(GameTooltip, "GetUnit", function() return unit end)
    rawset(GameTooltip, "GetItem", function() return item end)
    rawset(GameTooltip, "NumLines", function() return #lines end)
    rawset(GameTooltip, "AddLine", function(_, t, r, g, b, wrap)
        lines[#lines + 1] = t; wraps[#lines] = { r, g, b, wrap } end)
    rawset(GameTooltip, "Show", function() end)
    local onUpdate = GameTooltip._h.OnUpdate
    local function hover(name, passes)
        lines, wraps = { name }, {}
        for _ = 1, passes or 1 do onUpdate(GameTooltip, 1) end
        return lines
    end
    local USE = { [279979] = 1307229, [279968] = 1307244, [279981] = 1307227 }
    local DESC = {
        [1307229] = "",
        [1307244] = "Lays out a first aid kit. Party members nearby gain 8 increased Stamina, mutually exclusive with Power Word: Fortitude. Requires a Campfire nearby. Lasts 1 hour.",
        [1307227] = "Builds a basic campfire. Cooking nearby is faster.\r\n\r\nAll camping features share a cooldown of 1 hour.",
    }
    local KIT = nil
    local spellAsks, itemAsks = {}, {}
    -- far from every world object with a camp name (F116 covers those)
    local realPos = UnitPosition
    UnitPosition = function() return 9000, 9000, 0, 1 end
    local real = { C_Item.GetItemSpell, C_Item.GetItemNameByID, C_Item.RequestLoadItemDataByID,
                   C_Spell.GetSpellDescription, C_Spell.RequestLoadSpellData }
    C_Item.GetItemSpell = function(id) if USE[id] then return "Use", USE[id] end end
    C_Item.GetItemNameByID = function(id) if id == 279981 then return KIT end end
    C_Item.RequestLoadItemDataByID = function(id) itemAsks[id] = (itemAsks[id] or 0) + 1 end
    C_Spell.GetSpellDescription = function(id) return DESC[id] end
    C_Spell.RequestLoadSpellData = function(id) spellAsks[id] = (spellAsks[id] or 0) + 1 end

    -- Camp Chair before its text loads: nothing, one load request
    local got = hover("Camp Chair", 3)
    EXPECT(#got == 1 and spellAsks[1307229] == 1, "Camp Chair before its text: " .. table.concat(got, " / "))
    -- the text arrives: the first paragraph, green and wrapped, once
    DESC[1307229] = "Assembles a camp chair. Party members nearby gain 2% increased critical strike chance with all spells and attacks, mutually exclusive with Moonkin Aura.\n\nRequires a Campfire nearby. All camping features share a cooldown of 1 hour."
    got = hover("Camp Chair", 4)
    EXPECT(#got == 2 and got[2] == "Assembles a camp chair. Party members nearby gain 2% increased critical strike chance with all spells and attacks, mutually exclusive with Moonkin Aura."
           and wraps[2][4] == true and wraps[2][2] == 1, "Camp Chair: " .. table.concat(got, " / "))
    -- the Requires sentence inside the first paragraph goes
    got = hover("First Aid Kit", 2)
    EXPECT(#got == 2 and got[2] == "Lays out a first aid kit. Party members nearby gain 8 increased Stamina, mutually exclusive with Power Word: Fortitude. Lasts 1 hour.",
           "First Aid Kit: " .. table.concat(got, " / "))
    -- the recipe's name, then the kit's own name once the game has it
    got = hover("Basic Campfire")
    EXPECT(#got == 2 and got[2] == "Builds a basic campfire. Cooking nearby is faster.", "Basic Campfire: " .. table.concat(got, " / "))
    EXPECT(#hover("Basic Campfire Kit") == 1 and (itemAsks[279981] or 0) == 1, "the kit before its name loads")
    hover("Basic Campfire Kit", 3)
    EXPECT(itemAsks[279981] == 1, "asked for the kit's name more than once: " .. tostring(itemAsks[279981]))
    KIT = "Basic Campfire Kit"
    got = hover("Basic Campfire Kit")
    EXPECT(#got == 2 and got[2] == "Builds a basic campfire. Cooking nearby is faster.", "the kit's own name: " .. table.concat(got, " / "))
    -- not a camp item, an item tooltip, a unit: nothing
    EXPECT(#hover("Mailbox") == 1, "a Mailbox got a line")
    item = "Camp Chair"
    EXPECT(#hover("Camp Chair") == 1, "an item tooltip got the line")
    item, unit = nil, "mouseover"
    EXPECT(#hover("Camp Chair") == 1, "a unit tooltip got the line")
    unit = nil
    -- the gathering setting does not hide it
    S.gatherSkillTooltip = false
    EXPECT(#hover("Camp Chair") == 2, "the line went with Gathering skill off")
    S.gatherSkillTooltip = true

    C_Item.GetItemSpell, C_Item.GetItemNameByID, C_Item.RequestLoadItemDataByID,
        C_Spell.GetSpellDescription, C_Spell.RequestLoadSpellData = unpack(real)
    UnitPosition = realPos
end
F115()
print("  PASS F115 2.2.2: a placed camp item's tooltip gets its benefit from the game, the first paragraph without 'Requires a Campfire nearby.', green and wrapped, once; nothing until the text loads, then it fills in; the recipe's name and the kit's own name; no line on items, units or other objects; the gathering setting does not hide it")

-- F116 2.2.2 TEST-c (m4ru): a town Anvil got the camp Anvil's line in
-- TEST-b, as the game shows both as the name alone. Within 60 yards of a
-- world object with that name (Data/Forever/CampWorld.lua) there is no
-- line; farther away, on another map, or for a name no world object has,
-- the line shows. With no position from the game, a name that world
-- objects have gets no line.
local function F116()
    local CW = ProfBuddy.CampWorld
    ProfBuddy.db.settings.campBenefitTooltip = true
    local n = 0
    for _, maps in pairs(CW or {}) do for _, pts in pairs(maps) do n = n + #pts / 2 end end
    EXPECT(CW and CW["Anvil"] and CW["Basic Campfire"] and n == 233, "CampWorld table: " .. n)
    local found
    for i = 1, #CW["Anvil"][1], 2 do
        if math.abs(CW["Anvil"][1][i] + 339.2) < 1 and math.abs(CW["Anvil"][1][i + 1] + 2573.7) < 1 then found = true end
    end
    EXPECT(found, "the Crossroads Anvil is not in CampWorld")

    local lines = {}
    for i = 1, 30 do
        local fs = _G["GameTooltipTextLeft" .. i] or CreateFrame("Frame", "GameTooltipTextLeft" .. i)
        rawset(fs, "SetText", function(_, t) lines[i] = t end)
        rawset(fs, "GetText", function() return lines[i] end)
    end
    rawset(GameTooltip, "GetUnit", function() end)
    rawset(GameTooltip, "GetItem", function() end)
    rawset(GameTooltip, "NumLines", function() return #lines end)
    rawset(GameTooltip, "AddLine", function(_, t) lines[#lines + 1] = t end)
    rawset(GameTooltip, "Show", function() end)
    local onUpdate = GameTooltip._h.OnUpdate
    local function hover(name)
        lines = { name }
        onUpdate(GameTooltip, 1)
        return #lines
    end
    local USE = { [279988] = 1263041, [279979] = 1307229 }
    local real = { C_Item.GetItemSpell, C_Spell.GetSpellDescription }
    C_Item.GetItemSpell = function(id) if USE[id] then return "Use", USE[id] end end
    C_Spell.GetSpellDescription = function(id)
        if id == 1263041 then return "Places an anvil, and provides all of the benefits of a Sharpening Wheel." end
        if id == 1307229 then return "Assembles a camp chair." end
    end
    local realPos = UnitPosition
    local px, py, pmap = -340, -2573.9, 1
    UnitPosition = function() return px, py, 0, pmap end

    -- m4ru's spot on the Crossroads Anvil: no line
    EXPECT(hover("Anvil") == 1, "the Crossroads Anvil got the camp line")
    -- from across the smithy, 50 yards off: still none
    px = -340 + 50
    EXPECT(hover("Anvil") == 1, "an Anvil 50 yards off got the camp line")
    -- out in the Barrens, far from any town: the camp Anvil gets its line
    px, py = 400, -1500
    EXPECT(hover("Anvil") == 2 and lines[2] == "Places an anvil, and provides all of the benefits of a Sharpening Wheel.",
           "a camp Anvil in the open: " .. table.concat(lines, " / "))
    -- the same spot on another map
    px, py, pmap = -340, -2573.9, 13
    EXPECT(hover("Anvil") == 2, "the Crossroads spot on another map hid the line")
    -- a name no world object has shows at the Crossroads Anvil too
    pmap = 1
    EXPECT(hover("Camp Chair") == 2, "a Camp Chair by a town Anvil lost its line")
    -- no position from the game: no line for Anvil, Camp Chair still has one
    UnitPosition = function() return nil end
    EXPECT(hover("Anvil") == 1, "Anvil without a position got the line")
    EXPECT(hover("Camp Chair") == 2, "Camp Chair without a position lost its line")

    UnitPosition = realPos
    C_Item.GetItemSpell, C_Spell.GetSpellDescription = unpack(real)
end
F116()
print("  PASS F116 2.2.2 TEST-c: no camp line on a world object that shares a camp item's name (the Crossroads Anvil, and from 50 yards off); the line on a camp Anvil out in the open, on another map, and on names no world object has; no position from the game hides only the shared names; the CampWorld table holds 233 spawns")

-- F117 2.2.2 TEST-d (m4ru): "Camp item benefits on tooltips" in Settings,
-- on by default, turns the camp line off. The gathering setting does not
-- touch it. W10 covers a player from before 2.2.2.
local function F117()
    local S = ProfBuddy.db.settings
    EXPECT(ProfBuddyDB.settings == S, "settings table")
    S.campBenefitTooltip = true
    local found
    TSF:OpenSettings("main")
    for _, cb in ipairs(TSF.settingsCheckboxes) do if cb.settingKey == "campBenefitTooltip" then found = cb end end
    EXPECT(found, "no Camp item benefits on tooltips box in Settings")

    local lines = {}
    for i = 1, 30 do
        local fs = _G["GameTooltipTextLeft" .. i] or CreateFrame("Frame", "GameTooltipTextLeft" .. i)
        rawset(fs, "SetText", function(_, t) lines[i] = t end)
        rawset(fs, "GetText", function() return lines[i] end)
    end
    rawset(GameTooltip, "GetUnit", function() end)
    rawset(GameTooltip, "GetItem", function() end)
    rawset(GameTooltip, "NumLines", function() return #lines end)
    rawset(GameTooltip, "AddLine", function(_, t) lines[#lines + 1] = t end)
    rawset(GameTooltip, "Show", function() end)
    local onUpdate = GameTooltip._h.OnUpdate
    local function hover(name)
        lines = { name }
        onUpdate(GameTooltip, 1)
        return #lines
    end
    local real = { C_Item.GetItemSpell, C_Spell.GetSpellDescription, UnitPosition }
    C_Item.GetItemSpell = function(id) if id == 279979 then return "Use", 1307229 end end
    C_Spell.GetSpellDescription = function() return "Assembles a camp chair." end
    UnitPosition = function() return 9000, 9000, 0, 1 end

    EXPECT(hover("Camp Chair") == 2, "Camp Chair with the box on")
    -- untick it the way a player does (the test frame's GetChecked is
    -- always false, so this box gets its own)
    local ticked = true
    rawset(found, "GetChecked", function() return ticked end)
    ticked = false
    found:GetScript("OnClick")(found)
    EXPECT(S.campBenefitTooltip == false, "unticking did not save")
    EXPECT(hover("Camp Chair") == 1, "Camp Chair with the box off got the line")
    -- the gathering setting on and off does not bring it back
    S.gatherSkillTooltip = false
    EXPECT(hover("Camp Chair") == 1, "the line came back with Gathering skill off")
    S.gatherSkillTooltip = true
    ticked = true
    found:GetScript("OnClick")(found)
    local n2 = hover("Camp Chair")
    EXPECT(S.campBenefitTooltip == true and n2 == 2, "ticking it again: " .. tostring(S.campBenefitTooltip) .. " " .. n2)


    C_Item.GetItemSpell, C_Spell.GetSpellDescription, UnitPosition = unpack(real)
end
F117()
print("  PASS F117 2.2.2 TEST-d: Camp item benefits on tooltips is in Settings and on by default; unticking it removes the camp line and ticking brings it back; the gathering setting does not change it")

-- F118 2.2.2 TEST-e (m4ru 11-21): Sort: Rarity keeps the category headers
-- and sorts inside each one: best first, choosing it again worst first; a
-- recipe with no rarity (an enchant) last either way; same rarity, known
-- first, then name. Rarity is baked (Data/Forever/Rarity.lua).
local function F118()
    local R = ProfBuddy.Rarity
    local n = 0
    for _ in pairs(R or {}) do n = n + 1 end
    EXPECT(R and R[1251] == 1 and R[4239] == 2 and R[277025] == 2 and n > 1900,
           "Forever rarity table: " .. n .. " items")
    C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH()
    st.showTab, st.searchText, st.filterCat, st.filterDiff = "all", "", "All", "All"
    st.collapsed = {}
    st.sortBy, st.sortAsc = "Category", true
    TSF:RefreshRecipeList()
    -- pick Rarity from the Sort menu, then again to reverse it
    local dd, btn = TSF.sortDropdown, nil
    for _, b in ipairs(dd.optionBtns) do if b.value == "Rarity" then btn = b end end
    EXPECT(btn, "no Rarity in the Sort menu")
    btn:GetScript("OnClick")(btn)
    EXPECT(st.sortBy == "Rarity" and st.sortAsc == true and dd.btnText:GetText() == "Sort: Rarity ^",
           "picking Rarity: " .. tostring(st.sortBy) .. " " .. tostring(dd.btnText:GetText()))

    local function q(e)
        local id = e.itemID
        if not id then local d = ProfBuddy.RecipeDB.data[st.profName][e.name]; id = d and d.itemID end
        local v = id and id ~= 0 and R[id]
        if not v and id and id ~= 0 then v = select(3, C_Item.GetItemInfo(id)) end
        return type(v) == "number" and v or nil
    end
    -- walk the list: headers in A to Z order; inside each header the rule
    local function check(asc, what)
        local cats, heads, rows, lastCat, prev = {}, 0, 0, nil, nil
        local nilSeen, rarities = false, {}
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
                if qe then rarities[qe] = true end
                if prev then
                    local qp = q(prev)
                    EXPECT(not (nilSeen and qe), what .. ": " .. e.name .. " after a recipe with no rarity")
                    if qp and qe and qp ~= qe then
                        EXPECT((asc and qp > qe) or (not asc and qp < qe), what .. ": " .. prev.name .. " (" .. qp .. ") before " .. e.name .. " (" .. qe .. ")")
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
        local kinds = 0
        for _ in pairs(rarities) do kinds = kinds + 1 end
        EXPECT(heads > 1 and rows > 10 and kinds >= 2, what .. ": " .. heads .. " headers, " .. rows .. " rows, " .. kinds .. " rarities")
    end
    check(true, "best first")
    btn:GetScript("OnClick")(btn)
    EXPECT(st.sortBy == "Rarity" and st.sortAsc == false and dd.btnText:GetText() == "Sort: Rarity v", "Rarity again")
    check(false, "worst first")

    -- a recipe with no rarity (an enchant makes no item, or the game has
    -- not loaded it) sorts last, either way. U34 covers the game's own.
    local first
    for _, e in ipairs(st.recipes) do
        if not e.isHeader and q(e) then first = e; break end
    end
    local id = first.itemID or ProfBuddy.RecipeDB.data[st.profName][first.name].itemID
    local keepQ = R[id]
    R[id] = nil
    for _, asc in ipairs({ true, false }) do
        st.sortAsc = asc
        TSF:RefreshRecipeList()
        local last
        for i, e in ipairs(st.recipes) do
            if e == first or (not e.isHeader and e.name == first.name) then
                local nxt = st.recipes[i + 1]
                EXPECT(not nxt or nxt.isHeader or not q(nxt), first.name .. " with no rarity is not last (" .. tostring(asc) .. "), before " .. (nxt and nxt.name or "?"))
                last = true
            end
        end
        EXPECT(last, first.name .. " not listed")
    end
    R[id] = keepQ

    -- Category is unchanged, and the saved window state keeps Rarity
    local S = ProfBuddy.db.settings
    local keepRem = S.rememberWindowState
    S.rememberWindowState = true
    st.sortBy, st.sortAsc = "Rarity", true
    TSF:SaveWindowState()
    st.sortBy = "Category"
    TSF:RestoreWindowState(st.profName)
    EXPECT(st.sortBy == "Rarity", "saved window state lost Rarity: " .. tostring(st.sortBy))
    S.rememberWindowState = keepRem
    st.sortBy, st.sortAsc = "Category", true
    dd:SetValue("Sort: Category ^", "Category")
    TSF:RefreshRecipeList()
end
F118()
print("  PASS F118 2.2.2 TEST-e: Sort: Rarity is in the Sort menu and keeps the category headers; best first, then worst first when picked again; same rarity known first, then by name; a recipe with no rarity last both ways; the saved window state keeps Rarity")

-- F119 2.2.3 (m4ru 11-23; decided 11-13, Hircus checked 11-21/23): a writ
-- this character turned in greys out in Crates and writs, with Already
-- turned in on this character in its tooltip (2.2.7 wording: one-time
-- since Forever's 12-08 hotfix). The game flags the writ's quest done;
-- asked on every draw, so a turn-in with the list open and a cleared flag
-- both show; crates never grey; rows reused for another entry come back
local function F119()
    local PB = ProfBuddy
    local SP, CV, UI, S = PB.ShufflePanel, PB.CratesView, PB.UI, PB.db.settings
    local keepW, keepWr, keepWB, keepWU = PB.Waylaid, PB.Writs, PB.WaylaidBundles, PB.WaylaidUnopened
    local keepAuc, keepAucOn, keepShow = Auctionator, S.priceAuctionator, S.showPrices
    local keepQL = rawget(_G, "C_QuestLog")
    PB.WaylaidBundles, PB.WaylaidUnopened = nil, nil
    PB.Waylaid = { [900001] = { 2318, 14, 94000, "Light Leather" } }
    PB.Writs = { [900002] = { 2304, 1, 94000, "Light Armor Kit" }, [900005] = { 765, 1, 94001, "Silverleaf" } }
    S.priceAuctionator, S.showPrices = true, true
    Auctionator = { API = { v1 = {
        GetAuctionPriceByItemID = function(_, id) return ({ [2318] = 50, [2304] = 200 })[id] end,
        GetAuctionAgeByItemID = function() return 0 end } } }
    PB.Prices:ResetListCache()
    local done = {}
    C_QuestLog = { IsQuestFlaggedCompleted = function(q) return done[q] == true end }

    UI:Show()
    local idx
    for i, tab in ipairs(UI.frame.tabs) do if tab.name == "shuffle" then idx = i end end
    UI:SelectTab(idx); FLUSH()
    SP.viewBtns.crates:GetScript("OnClick")(SP.viewBtns.crates); FLUSH()
    EXPECT(SP.view == "crates" and CV.frame:IsShown(), "Crates and writs did not show")
    CV.typeFilter, CV.profFilter, CV.bagsOnly, CV.readyOnly, CV.sortKey, CV.sortAsc = "All", nil, false, false, "cost", true
    for _, row in ipairs(CV.rows) do
        rawset(row.icon, "SetDesaturated", function(self, v) rawset(self, "_desat", v) end)
    end
    CV:Refresh()
    local function rowOf(id)
        for _, row in ipairs(CV.rows) do
            if row._entry and row._entry.id == id and row:IsShown() then return row end
        end
    end
    local function tip(row)
        local lines = {}
        local keepADL, keepAL, keepSID = GameTooltip.AddDoubleLine, GameTooltip.AddLine, GameTooltip.SetItemByID
        rawset(GameTooltip, "AddDoubleLine", function(_, l, r) lines[#lines + 1] = tostring(l) .. " " .. tostring(r) end)
        rawset(GameTooltip, "AddLine", function(_, l) lines[#lines + 1] = tostring(l) end)
        rawset(GameTooltip, "SetItemByID", function() end)
        row:GetScript("OnEnter")(row)
        rawset(GameTooltip, "AddDoubleLine", keepADL); rawset(GameTooltip, "AddLine", keepAL); rawset(GameTooltip, "SetItemByID", keepSID)
        return table.concat(lines, " | ")
    end
    local function grey(row) return row:GetAlpha() < 1 and rawget(row.icon, "_desat") == true end
    local function plain(row) return row:GetAlpha() == 1 and rawget(row.icon, "_desat") ~= true end
    local DONE = "Already turned in on this character."
    local w2, w5, c1 = rowOf(900002), rowOf(900005), rowOf(900001)
    EXPECT(w2 and w5 and c1, "rows missing")

    -- nothing turned in: every row plain, no Already turned in
    EXPECT(plain(w2) and plain(w5) and plain(c1), "a row is grey with nothing turned in")
    EXPECT(not tip(w2):find(DONE, 1, true), "Already turned in with nothing turned in: " .. tip(w2))

    -- turned in with the list open: the event greys it at once
    done[94000] = true
    FIRE("QUEST_TURNED_IN", 94000, 0, 0)
    w2, w5, c1 = rowOf(900002), rowOf(900005), rowOf(900001)
    EXPECT(grey(w2), "the turned-in writ is not grey: alpha " .. w2:GetAlpha())
    EXPECT(plain(w5), "the other writ greyed")
    -- a crate is never a done writ, even sharing the quest field
    EXPECT(plain(c1), "a crate greyed")
    EXPECT(tip(w2):find(DONE, 1, true), "no Already turned in on the turned-in writ: " .. tip(w2))
    EXPECT(not tip(w5):find(DONE, 1, true), "Already turned in on the other writ")
    EXPECT(not tip(c1):find(DONE, 1, true), "Already turned in on a crate")

    -- sorted the other way, the rows are reused: each follows its own entry
    CV.sortAsc = false
    CV:Repaint()
    w2, w5, c1 = rowOf(900002), rowOf(900005), rowOf(900001)
    EXPECT(grey(w2) and plain(w5) and plain(c1), "reused rows kept the wrong look")

    -- the flag cleared: plain again on the next draw
    done[94000] = nil
    CV:Refresh()
    w2 = rowOf(900002)
    EXPECT(plain(w2) and not tip(w2):find(DONE, 1, true), "still grey after the flag cleared")

    -- no quest API: nothing greys, no error
    C_QuestLog = {}   -- no IsQuestFlaggedCompleted (a missing global reads as a stub here)
    EXPECT(CV:WritDone(900002) == false, "WritDone without the API")
    CV:Refresh()
    EXPECT(plain(rowOf(900002)), "grey without the quest API")
    -- an id that is not a writ
    C_QuestLog = { IsQuestFlaggedCompleted = function() return true end }
    EXPECT(CV:WritDone(900001) == false and CV:WritDone(123) == false, "WritDone on a crate or an unknown id")

    C_QuestLog = keepQL
    PB.Waylaid, PB.Writs, PB.WaylaidBundles, PB.WaylaidUnopened = keepW, keepWr, keepWB, keepWU
    Auctionator, S.priceAuctionator, S.showPrices = keepAuc, keepAucOn, keepShow
    PB.Prices:ResetListCache()
    SP:SetView("shuffle")
    if UI.frame:IsShown() then UI:Hide(); FLUSH() end
end
F119()
print("  PASS F119 2.2.3: a writ this character turned in greys out in Crates and writs with Already turned in on this character in its tooltip; a turn-in with the list open shows at once; other writs and crates stay plain; reused rows follow their entry; plain again when the flag clears; no quest API, no grey")

-- F120 2.2.3 (Lucido): Skip vendor items. The checkbox left of the
-- search box leaves vendor-sold materials (Data/Forever/VendorPrices.lua)
-- out of Can make: the list's count, the detail panel's line with
-- "(vendor items skipped)" at its end, the bank count, and another
-- character's list. Only on a recipe that uses a vendor item and
-- something else; a recipe of vendor items only keeps the game's count.
-- Craft and the quantity box keep the game's count. Kept in the settings.
local function F120()
    local PB = ProfBuddy
    if not (TSF.frame and TSF.frame:IsShown()) then C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH() end
    local TSF, DS = PB.TradeSkillFrame, PB.DataStore
    local st = TSF.state
    local S = PB.db.settings
    local inv = DS:GetCharacter().inventory
    local keepBank, keepScanned, keepOff, keepView, keepSel = inv.bank, inv.bankScanned, st.scrollOffset, st._viewCharKey, st.selected
    local keepSkip = S.skipVendorReagents
    EXPECT(S.skipVendorReagents == false, "default: " .. tostring(S.skipVendorReagents))
    EXPECT(PB.VendorPrices[2320] and not PB.VendorPrices[2318], "Coarse Thread is not a vendor item, or Light Leather is")
    ITEM_COUNT = {}
    inv.bank, inv.bankScanned = {}, true
    st._viewCharKey = nil
    -- 2 Light Leather and 1 Coarse Thread a craft; 10 leather, no thread:
    -- the game makes none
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
    ITEM_COUNT[2318] = 10
    -- the checkbox: left of the search box, off
    local p = rawget(cb, "_lastPoint")
    EXPECT(p and p[1] == "RIGHT" and p[2] == TSF.searchBox and p[3] == "LEFT", "the checkbox is not left of the search box")
    EXPECT(cb.text:GetText() == "Skip vendor items", "checkbox: " .. tostring(cb.text:GetText()))
    -- off: as before
    draw()
    EXPECT(not list():find("[", 1, true) and can() == "|cffff4444Can make: 0 (missing reagents)|r", "off: " .. list() .. " / " .. can())
    -- on: 10 leather make 5, said at the end of the line
    click(true)
    EXPECT(S.skipVendorReagents == true, "the checkbox did not save")
    EXPECT(list():find("|cff00ff00[5]|r", 1, true), "on, list: " .. list())
    EXPECT(can() == "|cff00ff00Can make: 5|r|cffa0a0a0 (vendor items skipped)|r", "on, Can make: " .. can())
    -- too long for the panel: the note on a line of its own
    local line = TSF.detCanMake
    local sc = line:GetParent()
    rawset(line, "GetUnboundedStringWidth", function() return 380 end)
    rawset(line, "GetLeft", function() return 20 end)
    rawset(sc, "GetLeft", function() return 0 end)
    rawset(sc, "GetWidth", function() return 400 end)
    draw()
    -- the wrapped note starts at the left edge: the whole line is left
    -- aligned from its creation (2.2.4 CD-B)
    EXPECT(can() == "|cff00ff00Can make: 5|r\n|cffa0a0a0(vendor items skipped)|r" and line:GetJustifyH() == "LEFT",
           "too long: " .. can() .. " " .. tostring(line:GetJustifyH()))
    rawset(line, "GetUnboundedStringWidth", function() return 300 end)
    draw()
    EXPECT(can() == "|cff00ff00Can make: 5|r|cffa0a0a0 (vendor items skipped)|r", "fits again: " .. can())
    TSF:ClearDetailPanel()
    EXPECT(line:GetJustifyH() == "LEFT", "the left edge went after the panel cleared: " .. tostring(line:GetJustifyH()))
    rawset(line, "GetUnboundedStringWidth", nil); rawset(line, "GetLeft", nil)
    rawset(sc, "GetLeft", nil); rawset(sc, "GetWidth", nil)
    -- the game's count stays: Craft stays off, the box's limit is the game's
    -- (Settings may still be up from an earlier test: the craft bar hides under it)
    local sp = TSF.settingsPanel
    local keepSP = sp and sp:IsShown()
    if keepSP then sp:Hide() end
    kit.gameIndex = 1
    TSF:UpdateCraftBar()
    EXPECT(kit.numAvail == 0 and TSF.craftBar:IsShown() and not TSF.craftBtns[1]:IsEnabled(), "Craft is on with no thread")
    kit.gameIndex = nil
    if keepSP then sp:Show() end
    -- the leather runs short: 0, missing reagents, with the note
    ITEM_COUNT[2318] = 1
    draw()
    EXPECT(not list():find("[", 1, true) and can() == "|cffff4444Can make: 0 (missing reagents)|r|cffa0a0a0 (vendor items skipped)|r",
           "short: " .. list() .. " / " .. can())
    -- the bank: 1 in the bags and 9 there make 5, the thread left out
    inv.bank[2318] = 9
    draw()
    EXPECT(list():find("|cff3fc7ff[5]|r", 1, true), "bank, list: " .. list())
    EXPECT(can() == "|cffff4444Can make: 0|r|cff3fc7ff, 5 with bank|r|cffa0a0a0 (vendor items skipped)|r", "bank, Can make: " .. can())
    ITEM_COUNT[2318] = 4
    draw()
    EXPECT(list():find("|cff00ff00[2]|r |cff3fc7ff[6]|r", 1, true)
           and can() == "|cff00ff00Can make: 2|r|cff3fc7ff, 6 with bank|r|cffa0a0a0 (vendor items skipped)|r",
           "bags and bank: " .. list() .. " / " .. can())
    EXPECT(TSF:BankCraftCount(kit, 2, true) == 6 and TSF:BankCraftCount(kit, 2) == nil, "the bank count with the thread")
    inv.bank[2318] = nil
    -- the thread bought: the game's count and PB's agree, the note stays
    ITEM_COUNT[2318], ITEM_COUNT[2320], kit.numAvail = 10, 5, 5
    draw()
    EXPECT(can() == "|cff00ff00Can make: 5|r|cffa0a0a0 (vendor items skipped)|r", "thread bought: " .. can())
    ITEM_COUNT[2320], kit.numAvail = nil, 0
    -- no vendor item: no note, the game's count
    kit.reagents = { { itemID = 2318, count = 2, name = "Light Leather" } }
    kit.numAvail = 5
    draw()
    EXPECT(can() == "|cff00ff00Can make: 5|r", "no vendor item: " .. can())
    -- vendor items only: the game's count, no note
    kit.reagents = { { itemID = 2320, count = 1, name = "Coarse Thread" } }
    kit.numAvail = 0
    draw()
    EXPECT(not list():find("[", 1, true) and can() == "|cffff4444Can make: 0 (missing reagents)|r", "vendor items only: " .. list() .. " / " .. can())
    -- a material with no item ID: nothing to count, the game's count
    kit.reagents = { { itemID = 2318, count = 2, name = "Light Leather" }, { name = "No ID", count = 1 },
                     { itemID = 2320, count = 1, name = "Coarse Thread" } }
    draw()
    EXPECT(can() == "|cffff4444Can make: 0 (missing reagents)|r", "a material with no ID: " .. can())
    kit.reagents = { { itemID = 2318, count = 2, name = "Light Leather" }, { itemID = 2320, count = 1, name = "Coarse Thread" } }
    -- on cooldown: the game's 0 stays
    local keepCD = TSF.CooldownSuffix
    TSF.CooldownSuffix = function() return "\n|cffff8800On cooldown: ready in 3h|r" end
    draw()
    EXPECT(not can():find("skipped", 1, true) and not list():find("[5]", 1, true), "on cooldown: " .. list() .. " / " .. can())
    TSF.CooldownSuffix = keepCD
    -- another character's list: its own count with the vendor items left out
    st._viewCharKey = "Alt-Realm"
    kit.numAvail, kit.numAvailSkip = 1, 7
    draw()
    EXPECT(list():find("|cff00ff00[7]|r", 1, true) and can() == "|cff00ff00Can make: 7|r|cffa0a0a0 (vendor items skipped)|r",
           "another character: " .. list() .. " / " .. can())
    kit.numAvailSkip = nil
    draw()
    EXPECT(can() == "|cff00ff00Can make: 1|r", "another character, nothing skipped: " .. can())
    st._viewCharKey = nil
    kit.numAvail = 0
    -- the count follows the bags mid-batch (UpdateCraftableCounts redraws)
    ITEM_COUNT[2318] = 6
    TSF:UpdateListRows()
    EXPECT(list():find("|cff00ff00[3]|r", 1, true), "a bag change: " .. list())
    -- off again: as before, saved
    click(false)
    EXPECT(S.skipVendorReagents == false and not list():find("[", 1, true)
           and can() == "|cffff4444Can make: 0 (missing reagents)|r", "off again: " .. list() .. " / " .. can())
    table.remove(st.recipes, 1)
    -- an alt's saved list, built by OpenWithCharacter: a Leatherworking
    -- recipe of Light Leather and Coarse Thread, 8 leather in the bags and
    -- 4 in the bank, no thread
    local RDB, pick = PB.RecipeDB, nil
    for name, e in pairs(RDB.data.Leatherworking or {}) do
        local lea, thr, other = false, false, false
        for _, r in ipairs(e.reagents or {}) do
            if r.itemID == 2318 then lea = r.count elseif r.itemID == 2320 then thr = true else other = true end
        end
        if lea and thr and not other and (not pick or name < pick) then pick = name end
    end
    EXPECT(pick, "no Leatherworking recipe of Light Leather and Coarse Thread")
    local need
    for _, r in ipairs(RDB.data.Leatherworking[pick].reagents) do if r.itemID == 2318 then need = r.count end end
    ProfBuddyDB.characters["Skipalt-Forever"] = { class = "ROGUE", faction = "Horde",
        inventory = { bags = { [2318] = 8 }, bank = { [2318] = 4 } },
        professions = { Leatherworking = { skillLevel = 100, maxSkill = 150, recipes = { [pick] = {} } } } }
    TSF:OpenWithCharacter("Skipalt-Forever", "Leatherworking"); FLUSH()
    local saved = st.allRecipes[pick]
    EXPECT(saved and saved.numAvail == 0 and saved.numAvailSkip == math.floor(12 / need),
           "the alt's counts: " .. tostring(saved and saved.numAvail) .. " / " .. tostring(saved and saved.numAvailSkip))
    local entry
    for _, e in ipairs(st.recipes) do if e.name == pick then entry = e end end
    EXPECT(entry and entry.numAvailSkip == saved.numAvailSkip, "the alt's list entry lost its count")
    ProfBuddyDB.characters["Skipalt-Forever"] = nil
    -- the checkbox hides and shows with the search box
    TSF:HideContentPanels()
    EXPECT(not cb:IsShown(), "the checkbox shows with the panels hidden")
    TSF:RestoreContentPanels()
    EXPECT(cb:IsShown(), "the checkbox did not come back")
    TSF.frame:Hide()
    C_TradeSkillUI.OpenTradeSkill(165); FLUSH(); TS_LIST_READY(); FLUSH()
    S.skipVendorReagents = keepSkip
    inv.bank, inv.bankScanned, st.scrollOffset, st._viewCharKey, st.selected = keepBank, keepScanned, keepOff, keepView, keepSel
    ITEM_COUNT = nil
    TSF:UpdateListRows(); TSF:RefreshDetailPanel()
end
F120()
print("  PASS F120 2.2.3: Skip vendor items, left of the search box and off by default, leaves vendor items out of Can make in the list, the detail panel with (vendor items skipped), the bank count and an alt's list; only on a recipe with a vendor item and something else; vendor items only, a cooldown or a material with no ID keep the game's count; Craft keeps the game's count; saved; hides with the panels")

-- F121 2.2.3 (Hircus, 2.2.2 live, 11-23): a placed Fishing Rack's tooltip
-- grew a line 20 times a second until it vanished. Its text has a
-- duration with the game's word code ("for 1 |4hour:hrs;", m4ru's /run);
-- the tooltip reads the line back as words, so PB never found its own
-- line. Here the tooltip reads back like the game: PB writes the word
-- itself, the line comes once, and even a line that never reads back is
-- added once per showing, again after the tooltip is rebuilt.
local function F121()
    local S = ProfBuddy.db.settings
    S.campBenefitTooltip = true
    local lines, garble = {}, false
    local function shown(t)            -- the game's word for the number
        return (t:gsub("(%d*)(%s*)|4([^:;]*):([^:;]*)[^;]*;", function(n, sp, one, many)
            return n .. sp .. (tonumber(n) == 1 and one or many) end))
    end
    for i = 1, 30 do
        local fs = _G["GameTooltipTextLeft" .. i] or CreateFrame("Frame", "GameTooltipTextLeft" .. i)
        rawset(fs, "SetText", function(_, t) lines[i] = t end)
        rawset(fs, "GetText", function()
            local t = lines[i]
            if t and garble and i > 1 then return t .. " " end
            return t and shown(t)
        end)
    end
    rawset(GameTooltip, "GetUnit", function() end)
    rawset(GameTooltip, "GetItem", function() end)
    rawset(GameTooltip, "NumLines", function() return #lines end)
    rawset(GameTooltip, "AddLine", function(_, t) lines[#lines + 1] = t end)
    rawset(GameTooltip, "Show", function() end)
    local onUpdate = GameTooltip._h.OnUpdate
    local function passes(k) for _ = 1, k do onUpdate(GameTooltip, 1) end return lines end
    local function hover(name, k) lines = { name }; return passes(k or 1) end
    local USE = { [279965] = 1307247, [279966] = 1307246, [279967] = 1307245 }
    local DESC = {
        [1307247] = "Places a Fishing Rack that grants the ability to catch uncommon fish for 1 |4hour:hrs;, provides Fishing Skill lures, and provides all of the benefits of a Fish Bowl. Requires a Campfire nearby.\n\nMay be placed over a Fish Bowl to replace it. All camping features share a cooldown of 1 |4hour:hrs;.",
        [1307246] = "Places a Fishing Hut that grants the ability to catch rare fish for 2 |4hour:hrs;, provides Fishing Skill lures, and provides all of the benefits of a Fish Bowl. Requires a Campfire nearby.\n\nMay be placed over a Fish Bowl to replace it.",
        [1307245] = "Places a small fish bowl that allows you and others sitting nearby to gain 2% increased stats, mutually exclusive with Blessing of Kings.\n\nRequires a Campfire nearby.",
    }
    local realPos = UnitPosition
    UnitPosition = function() return 9000, 9000, 0, 1 end
    local real = { C_Item.GetItemSpell, C_Spell.GetSpellDescription }
    C_Item.GetItemSpell = function(id) if USE[id] then return "Use", USE[id] end end
    C_Spell.GetSpellDescription = function(id) return DESC[id] end

    -- the Rack: one line, "1 hour" in words, after many passes
    local got = hover("Fishing Rack", 200)
    EXPECT(#got == 2 and got[2] == "Places a Fishing Rack that grants the ability to catch uncommon fish for 1 hour, provides Fishing Skill lures, and provides all of the benefits of a Fish Bowl.",
           "Fishing Rack: " .. #got .. " lines: " .. tostring(got[2]))
    -- the Hut: the plural word
    got = hover("Fishing Hut", 50)
    EXPECT(#got == 2 and got[2]:find("catch rare fish for 2 hrs, provides", 1, true), "Fishing Hut: " .. #got .. " lines: " .. tostring(got[2]))
    -- no code: as before
    got = hover("Fish Bowl", 50)
    EXPECT(#got == 2 and got[2] == "Places a small fish bowl that allows you and others sitting nearby to gain 2% increased stats, mutually exclusive with Blessing of Kings.",
           "Fish Bowl: " .. #got .. " lines")
    -- a line that never reads back: still once per showing
    garble = true
    got = hover("Fish Bowl", 200)
    EXPECT(#got == 2, "a line that does not read back piled up: " .. #got .. " lines")
    -- the game rebuilds the tooltip: back once, not twice
    lines = { "Fish Bowl" }
    passes(100)
    EXPECT(#lines == 2, "after a rebuild: " .. #lines .. " lines")
    -- the game adds its own line after PB's: still no second copy
    lines[3] = "Fishing Skill lures"
    passes(100)
    EXPECT(#lines == 3, "a game line after PB's: " .. #lines .. " lines")
    -- another camp item in the same tooltip: its own line, once
    lines = { "Fishing Rack", "x", "y", "z" }
    passes(100)
    EXPECT(#lines == 5 and lines[5]:find("Fishing Rack", 1, true), "another item: " .. #lines .. " lines")
    -- shown anew: the line again
    got = hover("Fish Bowl", 100)
    EXPECT(#got == 2, "shown anew: " .. #got .. " lines")
    garble = false

    C_Item.GetItemSpell, C_Spell.GetSpellDescription = unpack(real)
    UnitPosition = realPos
end
F121()
print("  PASS F121 2.2.3 (Hircus): a Fishing Rack's tooltip gets its line once, its duration in words (1 hour, a Hut's 2 hrs); a line that never reads back is still added once per showing, again after the tooltip is rebuilt or names another camp item")

-- F122 2.2.3 (m4ru 11-23, after the Fishing Rack): the node hook adds its
-- Requires line, Your line and loot list at most once per showing. Here
-- every line PB adds reads back as a secret, so PB never finds its own;
-- the tooltip still gets them once, again after a rebuild, a new showing
-- or another node, and nothing is ever compared by its secret.
local function F122()
    local S = ProfBuddy.db.settings
    local keepLoot, keepUnl, keepYield = S.gatherLootUnlearned, S.gatherShowUnlearned, S.gatherYieldTooltip
    S.gatherLootUnlearned, S.gatherShowUnlearned, S.gatherYieldTooltip = true, true, true
    local SECRET = newproxy(true)
    getmetatable(SECRET).__eq = function() error("a secret was compared", 2) end
    local lines, secret = {}, false
    for i = 1, 40 do
        local fs = _G["GameTooltipTextLeft" .. i] or CreateFrame("Frame", "GameTooltipTextLeft" .. i)
        rawset(fs, "SetText", function(_, t) lines[i] = t end)
        rawset(fs, "GetText", function()
            if secret and i > 1 and lines[i] then return SECRET end
            return lines[i]
        end)
    end
    rawset(GameTooltip, "GetUnit", function() end)
    rawset(GameTooltip, "GetItem", function() end)
    rawset(GameTooltip, "NumLines", function() return #lines end)
    rawset(GameTooltip, "AddLine", function(_, t) lines[#lines + 1] = t end)
    rawset(GameTooltip, "AddDoubleLine", function(_, a) lines[#lines + 1] = a end)
    rawset(GameTooltip, "Show", function() end)
    local keepSecret = issecretvalue
    issecretvalue = function(v) return rawequal(v, SECRET) end
    local onUpdate = GameTooltip._h.OnUpdate
    local function passes(k) for _ = 1, k do onUpdate(GameTooltip, 1) end return #lines end
    local function hover(name, k) lines = { name, "Requires Mining" }; return passes(k or 1) end
    local function has(word)
        for i = 2, #lines do if type(lines[i]) == "string" and lines[i]:find(word, 1, true) then return true end end
    end

    -- readable: the lines once, the same after many passes
    local keepGather = ProfBuddyDB.lastGather
    local n = hover("Tin Vein", 1)
    EXPECT(n > 4 and has("Requires Mining (65)") and has("Your Mining") and has("Mines into") and has("Tin Ore"),
           "Tin Vein: " .. n .. " lines")
    EXPECT(passes(200) == n, "readable lines piled up: " .. #lines .. " vs " .. n)
    -- unreadable: still once per showing. The game's own Requires line
    -- cannot be read, so PB adds its line under it: one line more
    secret = true
    local m = hover("Tin Vein", 1)
    EXPECT(m == n + 1, "secret lines, first pass: " .. m .. " vs " .. n)
    EXPECT(passes(200) == m, "secret lines piled up: " .. #lines .. " vs " .. m)
    -- the game rebuilds it: back once
    lines = { "Tin Vein", "Requires Mining" }
    EXPECT(passes(100) == m, "after a rebuild: " .. #lines .. " vs " .. m)
    -- the game adds a line of its own after PB's: no second copy
    lines[#lines + 1] = "Game line"
    EXPECT(passes(100) == m + 1, "a game line after PB's: " .. #lines)
    -- another node in the same tooltip: its own lines, once
    lines = { "Copper Vein" }
    for i = 2, m + 1 do lines[i] = "x" end
    local c = passes(1)
    EXPECT(c > m + 1 and passes(100) == c, "another node: " .. c .. " then " .. #lines)
    -- shown anew: the lines again
    EXPECT(hover("Tin Vein", 100) == m, "shown anew: " .. #lines)
    secret = false

    issecretvalue = keepSecret
    ProfBuddyDB.lastGather = keepGather
    S.gatherLootUnlearned, S.gatherShowUnlearned, S.gatherYieldTooltip = keepLoot, keepUnl, keepYield
    for _, k in ipairs({ "GetUnit", "GetItem", "NumLines", "AddLine", "AddDoubleLine", "Show" }) do rawset(GameTooltip, k, nil) end
end
F122()
print("  PASS F122 2.2.3: a node's Requires line, Your line and loot list come once per showing even when every line PB adds reads back as a secret; again after the tooltip is rebuilt, shown anew or names another node")

-- F123 2.2.3 (m4ru 11-23): "Est. 1m 30s" under the quantity box: the box's
-- crafts at the batch bar's rate (Prices CraftSeconds), in the batch bar's
-- time format. It shows before crafting whatever the settings, follows the
-- box as a batch counts it down, and hides only while the batch bar is on
-- screen. An unknown recipe, an empty box or no box (an enchant): none.
local function F123()
    local PB = ProfBuddy
    if not (TSF.frame and TSF.frame:IsShown()) then C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH() end
    local st, S, P = TSF.state, PB.db.settings, PB.Prices
    local keepSel, keepPanel = st.selected, TSF.settingsPanel and TSF.settingsPanel:IsShown()
    local keepCast, keepBatch = S.craftBarCast, S.craftBarBatch
    if TSF.settingsPanel then TSF.settingsPanel:Hide() end
    local realCS = P.CraftSeconds
    local asked
    P.CraftSeconds = function(_, id) asked = id; return 2.5 end
    local r = { name = "PB Test Estimate", isKnown = true, gameIndex = 1, numAvail = 40, itemID = 4239,
                spellID = 3753, category = "Belt", reagents = {} }
    table.insert(st.recipes, 1, r)
    st.selected = r.name
    local est, box = TSF.craftEstimate, TSF.qtyBox
    -- the game runs OnTextChanged on SetText; the mock does not
    local function qty(v) box:SetText(v); box:GetScript("OnTextChanged")(box, false) end
    local function txt() return est:IsShown() and est:GetText() or "<hidden>" end
    TSF:UpdateCraftBar()
    -- the box starts at 1
    EXPECT(box:IsShown() and box:GetText() == "1" and txt() == "Est. 3s",
           "first draw: " .. tostring(box:GetText()) .. " / " .. txt())
    EXPECT(asked == 3753, "asked CraftSeconds for " .. tostring(asked))
    -- the slot under the box, row 2
    local pt = rawget(est, "_lastPoint")
    EXPECT(pt and pt[1] == "CENTER" and pt[2] == TSF.craftBar and pt[3] == "TOPLEFT", "the estimate is not in row 2's slot")
    qty("3");  EXPECT(txt() == "Est. 8s", "3 crafts: " .. txt())
    qty("36"); EXPECT(txt() == "Est. 1m 30s", "36 crafts: " .. txt())
    qty("");   EXPECT(txt() == "<hidden>", "empty box: " .. txt())
    qty("0");  EXPECT(txt() == "<hidden>", "0: " .. txt())
    -- the batch bar's setting on, before crafting: still shown
    S.craftBarCast, S.craftBarBatch = true, true
    qty("10"); EXPECT(txt() == "Est. 25s", "batch bar setting on, not crafting: " .. txt())
    -- a batch with the batch bar on screen: hidden, back when it ends
    TSF:BeginCraftTracking(r.name, 10, nil, r.spellID)
    EXPECT(txt() == "Est. 25s", "before the first cast: " .. txt())
    TSF._craftCastSeen = true; TSF:UpdateCraftStrip()
    EXPECT((TSF.craftStrip:IsShown() and TSF.craftStrip.batch:IsShown()) and txt() == "<hidden>", "batch bar on screen: " .. txt())
    qty("9");  EXPECT(txt() == "<hidden>", "counting down under the batch bar: " .. txt())
    TSF:StopCraftTracking(); qty("1")
    EXPECT(not (TSF.craftStrip:IsShown() and TSF.craftStrip.batch:IsShown()) and txt() == "Est. 3s", "after the batch: " .. txt())
    -- batch bar off: shown all through, a craft less after each
    S.craftBarBatch = false
    qty("10")
    TSF:BeginCraftTracking(r.name, 10, nil, r.spellID)
    TSF._craftCastSeen = true; TSF:UpdateCraftStrip()
    EXPECT((TSF.craftStrip:IsShown() and TSF.craftStrip.cast:IsShown()) and not (TSF.craftStrip:IsShown() and TSF.craftStrip.batch:IsShown()) and txt() == "Est. 25s", "cast bar only: " .. txt())
    qty("9");  EXPECT(txt() == "Est. 23s", "a craft done: " .. txt())
    TSF:StopCraftTracking(); qty("1")
    EXPECT(txt() == "Est. 3s", "after the second batch: " .. txt())
    -- an unknown recipe: Recipe unknown, no estimate
    r.isKnown = false; TSF:UpdateCraftBar()
    EXPECT(TSF.craftNotLearned:IsShown() and txt() == "<hidden>", "unknown recipe: " .. txt())
    r.isKnown = true
    -- no quantity box: none
    TSF:SetQtyShown(false); TSF:UpdateCraftEstimate()
    EXPECT(txt() == "<hidden>", "no quantity box: " .. txt())
    TSF:SetQtyShown(true)

    P.CraftSeconds = realCS
    S.craftBarCast, S.craftBarBatch = keepCast, keepBatch
    table.remove(st.recipes, 1)
    st.selected = keepSel
    if keepPanel then TSF.settingsPanel:Show() end
    TSF:UpdateCraftBar()
end
F123()
print("  PASS F123 2.2.3: Est. under the quantity box: the box's crafts at the batch bar's rate in its format (8s, 1m 30s); shown before crafting with the batch bar setting on; hidden only while the batch bar is on screen; counts down a craft at a time with the bar off; none for an unknown recipe, an empty box or no box")

-- F124 2.2.4 CD-A (m4ru 11-24): the baked cooldown table, Forever's own
-- (Data/Forever/Cooldowns.lua, tools/cooldown_db.py): every entry is a
-- recipe PB knows, with seconds and, for a shared timer, a category that
-- has a name. Anchors from the game's spell tables.
do
    local PB = ProfBuddy
    local C, G = PB.Cooldowns, PB.CooldownGroups
    EXPECT(type(C) == "table" and type(G) == "table", "no Forever cooldown table")
    for _, toc in ipairs({ "ProfessionBuddy_Forever.toc", "ProfessionBuddy_Mainline.toc" }) do
        local src = assert(io.open(PB_BASE .. "/" .. toc)):read("*a"):gsub("\r\n", "\n")
        EXPECT(src:find("\nData/Forever/Cooldowns.lua", 1, true) and not src:find("\nData/Cooldowns.lua", 1, true),
               toc .. ": Forever cooldown table")
    end
    local n = 0
    for sid, e in pairs(C) do
        n = n + 1
        EXPECT(PB.RecipeDB:GetRecipeBySpell(sid), "cooldown for spell " .. sid .. ", not a recipe")
        EXPECT(type(e[1]) == "number" and e[1] > 0 and (e[2] == nil or G[e[2]]),
               "cooldown entry for spell " .. sid)
    end
    EXPECT(n == 15, "Forever cooldown recipes: " .. n)
    -- Legionite and Arcanite 47h shared, Iron to Gold 1h own, Mooncloth 95h own
    EXPECT(C[1317279][1] == 169200 and C[1317279][2] == 310 and C[17187][2] == 310
           and C[11479][1] == 3600 and C[11479][2] == nil and C[18560][1] == 342000
           and G[310] == "Transmute - Alchemy", "Forever cooldown anchors")
    EXPECT(C[2881] == nil, "Light Leather has no cooldown")
end
print("  PASS F124 2.2.4 CD-A: Forever's baked cooldown table loads from both Forever tocs; 15 recipes, each a known recipe with seconds and a named shared timer or none (Legionite 47h shared, Iron to Gold 1h own, Mooncloth 95h)")

-- F125 2.2.4 CD-D (m4ru 11-24/25): a cooldown craft's cast success starts
-- the timer for it and every recipe the character knows on the same shared
-- timer, at the cast recipe's length; its own-timer recipes and other
-- characters are untouched. Any window counts (no craft tracked here).
do
    local PB = ProfBuddy
    local DS, SC, TSF = PB.DataStore, PB.Scanner, PB.TradeSkillFrame
    local me = DS:GetCharacter()
    local keepAlch = me.professions.Alchemy
    me.professions.Alchemy = { skillLevel = 300, maxSkill = 300, recipes = {
        ["Transmute: Arcanite"]       = { spellID = 17187 },
        ["Transmute: Air to Fire"]    = { spellID = 17559 },
        ["Transmute: Elemental Fire"] = { spellID = 25146 },
        ["Transmute: Iron to Gold"]   = { spellID = 11479 },
        ["Elixir of Lion's Strength"] = { spellID = 2329 },
    } }
    local A = me.professions.Alchemy.recipes
    local function ready(n) return A[n].cooldownReadyAt end
    local refreshed, listed = 0, 0
    local keepRefresh, keepFrame, keepList = TSF.RefreshDetailPanel, TSF.frame, TSF.UpdateListRows
    TSF.RefreshDetailPanel = function() refreshed = refreshed + 1 end
    TSF.UpdateListRows = function() listed = listed + 1 end
    TSF.frame = { IsShown = function() return true end }

    -- not the player, or not a cooldown recipe: nothing
    FIRE("UNIT_SPELLCAST_SUCCEEDED", "party1", "Cast-1", 17187)
    FIRE("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-2", 2329)
    FIRE("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3", 2881)
    EXPECT(not ready("Transmute: Arcanite") and not ready("Elixir of Lion's Strength")
           and refreshed == 0, "CD-D: a cast that is not a cooldown craft set a time")

    -- Arcanite: 47h on all three shared transmutes, Iron to Gold (own) not
    local t = time()
    FIRE("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-4", 17187)
    for _, n in ipairs({ "Transmute: Arcanite", "Transmute: Air to Fire", "Transmute: Elemental Fire" }) do
        EXPECT(ready(n) and ready(n) >= t + 169200 and ready(n) <= time() + 169200,
               "CD-D: " .. n .. " ready time " .. tostring(ready(n)))
    end
    EXPECT(not ready("Transmute: Iron to Gold") and not ready("Elixir of Lion's Strength"),
           "CD-D: an own-timer recipe was set by a shared-timer cast")
    EXPECT(refreshed == 1, "CD-D: detail panel refreshed " .. refreshed)
    EXPECT(listed == 1, "CD-D: list redrawn " .. listed .. " times (CD-B's pocket watches)")

    -- Iron to Gold: 1h on itself only
    local arc = ready("Transmute: Arcanite")
    FIRE("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-5", 11479)
    EXPECT(ready("Transmute: Iron to Gold") and ready("Transmute: Iron to Gold") <= time() + 3600
           and ready("Transmute: Iron to Gold") >= t + 3600 and ready("Transmute: Arcanite") == arc,
           "CD-D: Iron to Gold set only itself")

    -- it returns how many recipes it set
    EXPECT(SC:OnCooldownCast(17559) == 3, "CD-D: recipes set by Air to Fire")

    -- another character's Alchemy is never touched; a closed window is not refreshed
    TSF.frame = { IsShown = function() return false end }
    local other = { professions = { Alchemy = { recipes = { ["Transmute: Arcanite"] = { spellID = 17187 } } } } }
    PB.db.characters["Testalt-TestRealm"] = other
    refreshed, listed = 0, 0
    FIRE("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-6", 17187)
    EXPECT(other.professions.Alchemy.recipes["Transmute: Arcanite"].cooldownReadyAt == nil,
           "CD-D: another character's recipe was set")
    EXPECT(refreshed == 0 and listed == 0, "CD-D: refreshed a hidden window")
    PB.db.characters["Testalt-TestRealm"] = nil

    TSF.RefreshDetailPanel, TSF.frame, TSF.UpdateListRows = keepRefresh, keepFrame, keepList
    me.professions.Alchemy = keepAlch
end
print("  PASS F125 2.2.4 CD-D: a cooldown craft's cast success sets the ready time on it and every known recipe on its shared timer at the cast's length (Arcanite: 3 transmutes 47h, Iron to Gold untouched; Iron to Gold: itself 1h); other casts, other units and other characters untouched; the open list and detail panel refresh")

-- F126 2.2.4 CD-B (m4ru 11-25): a cooldown craft off cooldown says
-- "Cooldown ready" in green under Can make; on cooldown its Can make is red
-- (reagents yes, time no) and the list row ends with a pocket watch; the
-- Can make lines start at the left edge. Its own function: the main
-- chunk is at Lua's 200-local limit.
;(function()
    local PB = ProfBuddy
    if not (TSF.frame and TSF.frame:IsShown()) then C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH() end
    local TSF, DS = PB.TradeSkillFrame, PB.DataStore
    local st = TSF.state
    local keepOff, keepView, keepSel, keepLinked = st.scrollOffset, st._viewCharKey, st.selected, st._isLinkedView
    st._viewCharKey, st._isLinkedView = nil, nil
    EXPECT(PB.Cooldowns[17187] and not PB.Cooldowns[3753], "Arcanite is not a cooldown recipe, or PB Test Belt's spell is")
    local prof = DS:GetProfession(PB:PlayerKey(), st.profName)
    EXPECT(prof and prof.recipes, "no saved " .. tostring(st.profName))
    -- a cooldown craft and a plain one, no reagents (no bank count)
    local cdRec = { name = "Transmute: Arcanite", isKnown = true, numAvail = 0, itemID = 12360, spellID = 17187, reagents = {} }
    local plain = { name = "PB Test Belt", isKnown = true, numAvail = 0, itemID = 4239, spellID = 3753, reagents = {} }
    local saved = { [cdRec.name] = { spellID = 17187 }, [plain.name] = { spellID = 3753 } }
    for n, r in pairs(saved) do prof.recipes[n] = r end
    table.insert(st.recipes, 1, cdRec)
    st.scrollOffset = 0
    local row = TSF.listRows[1]
    local WATCH = "|TInterface\\Icons\\INV_Misc_PocketWatch_01:14:14|t"
    local function show(rec) st.recipes[1], st.selected = rec, rec.name; TSF:UpdateListRows(); TSF:RefreshDetailPanel() end
    local function list() return row.rightText:GetText() or "" end
    local function can() return TSF.detCanMake:GetText() or "" end
    local READY = "\n|cff00ff00Cooldown ready|r"

    -- ready, no reagents: the timer line only, no watch
    show(cdRec)
    EXPECT(can() == "|cffff4444Can make: 0 (missing reagents)|r" .. READY, "ready, none: " .. can())
    EXPECT(not list():find(WATCH, 1, true), "ready: a watch in the list " .. list())
    -- ready, reagents for 3: green count, the ready line under it
    cdRec.numAvail = 3
    show(cdRec)
    EXPECT(can():find("^|cff00ff00Can make: 3") and can():sub(-#READY) == READY, "ready, 3: " .. can())
    -- on cooldown: red count, the orange line, no ready line, the watch
    saved[cdRec.name].cooldownReadyAt = time() + 5 * 3600
    show(cdRec)
    EXPECT(can():find("^|cffff4444Can make: 3") and can():find("\n|cffff8800On cooldown: ready in 5h 0m|r", 1, true)
           and not can():find("Cooldown ready", 1, true), "on cooldown, 3: " .. can())
    EXPECT(list():sub(-#WATCH - 1) == " " .. WATCH, "on cooldown: no watch at the end of the list row " .. list())
    EXPECT(TSF.detCanMake:GetJustifyH() == "LEFT", "Can make is not left aligned")
    -- the counts and watch end 8 px in on Classic (4 px off its scroll bar)
    local rp, gap = rawget(row.rightText, "_lastPoint"), ProfBuddy.Theme:IsClassic() and -8 or -4
    EXPECT(rp and rp[1] == "RIGHT" and rp[2] == gap and rp[3] == 0,
           "list counts not " .. gap .. " px in: " .. tostring(rp and rp[2]))
    -- on cooldown, none made: as before, plus the watch
    cdRec.numAvail = 0
    show(cdRec)
    EXPECT(can() == "|cffff4444Can make: 0|r\n|cffff8800On cooldown: ready in 5h 0m|r", "on cooldown, 0: " .. can())
    EXPECT(list() == " " .. WATCH or list():sub(-#WATCH - 1) == " " .. WATCH, "on cooldown, 0: " .. list())
    -- the time passed: ready again, no watch
    saved[cdRec.name].cooldownReadyAt = time() - 10
    show(cdRec)
    EXPECT(can():sub(-#READY) == READY and not list():find(WATCH, 1, true), "expired: " .. can() .. " / " .. list())
    -- a linked list: no ready line
    st._isLinkedView = true
    show(cdRec)
    EXPECT(not can():find("Cooldown ready", 1, true), "linked: " .. can())
    -- nor your own running cooldown on someone else's recipe (2.3.1)
    saved[cdRec.name].cooldownReadyAt = time() + 5 * 3600
    show(cdRec)
    EXPECT(not can():find("ooldown", 1, true) and not list():find(WATCH, 1, true),
           "your cooldown in a linked book: " .. can() .. " / " .. list())
    st._isLinkedView = nil
    show(cdRec)
    EXPECT(can():find("On cooldown", 1, true) and list():find(WATCH, 1, true),
           "back in your own book: " .. can() .. " / " .. list())
    saved[cdRec.name].cooldownReadyAt = time() - 10
    -- not a cooldown craft: never "Cooldown ready"; a cooldown the game
    -- reports on it still shows, with the watch, and the count turns red
    plain.numAvail = 2
    show(plain)
    EXPECT(can() == "|cff00ff00Can make: 2 (2)|r" or can() == "|cff00ff00Can make: 2|r", "plain: " .. can())
    EXPECT(not list():find(WATCH, 1, true), "plain: " .. list())
    saved[plain.name].cooldownReadyAt = time() + 600
    show(plain)
    EXPECT(can():find("^|cffff4444Can make: 2") and can():find("On cooldown", 1, true)
           and not can():find("Cooldown ready", 1, true) and list():find(WATCH, 1, true), "plain on cooldown: " .. can() .. " / " .. list())
    saved[plain.name].cooldownReadyAt = time() - 10
    show(plain)
    EXPECT(not can():find("ooldown", 1, true) and not list():find(WATCH, 1, true), "plain expired: " .. can() .. " / " .. list())

    table.remove(st.recipes, 1)
    for n in pairs(saved) do prof.recipes[n] = nil end
    st.scrollOffset, st._viewCharKey, st.selected, st._isLinkedView = keepOff, keepView, keepSel, keepLinked
    TSF:UpdateListRows(); TSF:RefreshDetailPanel()
end)()
print("  PASS F126 2.2.4 CD-B: a cooldown craft off cooldown shows Cooldown ready in green under Can make (with or without reagents, and once its time has passed; not in a linked list); on cooldown its Can make is red, the orange line shows, and its list row ends with a pocket watch; a recipe that is no cooldown craft never says Cooldown ready but shows a cooldown the game reports; Can make is left aligned")

-- F127 2.2.4 enchant target (rokartm's CurseForge request, m4ru 11-26):
-- a slot where Craft 1 to Craft 20 sit picks a bag or worn item, and Craft
-- enchants it with CraftEnchant. The target stays across recipes, goes
-- when it leaves bags and gear, and the "replace this enchant?" prompt is
-- the player's once per target; then PB answers Yes itself, only to the
-- one prompt after its own Craft.
;(function()
    local st = TSF.state
    C_TradeSkillUI.OpenTradeSkill(333)
    TS_LIST_READY()
    FLUSH()
    EXPECT(st.profName == "Enchanting", "Enchanting did not open")
    local slot, label = TSF.enchantSlot, TSF.enchantLabel
    EXPECT(slot and label, "no enchant target slot on Forever")
    rawset(slot.icon, "SetTexture", function(t, v) rawset(t, "_tex", v) end)
    rawset(slot.icon, "SetDesaturated", function(t, v) rawset(t, "_desat", v and true or false) end)
    local BAD, OK = ProfBuddy.Theme:Style().border.enchantTargetBad, ProfBuddy.Theme:Style().border.input
    rawset(slot, "SetBackdropBorderColor", function(t, r) rawset(t, "_edge", r) end)
    local hides = 0
    local keepHide = rawget(_G, "StaticPopup_Hide")
    StaticPopup_Hide = function(which) if which == "REPLACE_TRADESKILL_ENCHANT" then hides = hides + 1 end end
    local BAG = "|cff1eff00|Hitem:2000::::::::|h[Green Bracers]|h|r"
    local WORN = "|cffffffff|Hitem:2001::::::::|h[Worn Bracers]|h|r"
    ITEM_GUIDS["G-bag"] = { link = BAG, icon = 111 }
    ITEM_GUIDS["G-worn"] = { link = WORN, icon = 222, worn = true }
    ENCHANT_ITEMS[7457] = { "G-bag", "G-worn" }
    -- the game's prompt, as Mainline/GameDialogDefs.lua defines it
    StaticPopupDialogs.REPLACE_TRADESKILL_ENCHANT = { OnAccept = function() C_Item.ReplaceTradeskillEnchant() end }
    local function YES() StaticPopupDialogs.REPLACE_TRADESKILL_ENCHANT.OnAccept() end
    TSF:SetEnchantTarget(nil)
    st.selected = "Enchant Bracer - Minor Stamina"; TSF:UpdateCraftBar()
    EXPECT(slot:IsShown() and label:IsShown() and label:GetText():find("No target picked", 1, true),
           "no empty slot: " .. tostring(label:GetText()))
    EXPECT(TSF.craftBtns[1]:IsShown() and not TSF.craftBtns[2]:IsShown() and not TSF.craftBtns[6]:IsShown()
           and not TSF.qtyBox:IsShown(), "the enchant bar is not Craft and the slot only")
    -- no target: the enchant goes on the cursor, as before
    TS_CALLS = {}
    TSF:DoCraft()
    EXPECT(called("CraftRecipe:7457x1") and #TS_CALLS == 1, "no target did not cast as before: " .. table.concat(TS_CALLS, ", "))
    TSF:StopCraftTracking()

    -- the menu: worn first, then bags; a pick sets the target
    slot:GetScript("OnClick")(slot, "LeftButton")
    local m = TSF._targetMenu
    EXPECT(m and m:IsShown() and m.buttons[1].text:GetText() == WORN .. " |cff9d9d9d(equipped)|r"
           and m.buttons[2].text:GetText() == BAG, "menu rows wrong: " .. tostring(m and m.buttons[1].text:GetText()))
    m.buttons[2]:GetScript("OnClick")(m.buttons[2])
    EXPECT(not m:IsShown() and TSF.enchantTarget and TSF.enchantTarget.guid == "G-bag", "the pick did not set the target")
    EXPECT(label:GetText() == BAG .. "\n(bags)" and rawget(slot.icon, "_tex") == 111 and not rawget(slot.icon, "_desat") and rawget(slot, "_edge") == OK[1], "slot shows " .. tostring(label:GetText()))

    -- a Yes to a prompt PB's Craft did not raise approves nothing
    C_Item.ReplaceTradeskillEnchant()
    EXPECT(not TSF._replaceOK, "a Yes to someone else's prompt approved the target")
    -- Craft enchants it: one CraftEnchant on that item, tracked
    TS_CALLS = {}
    TSF:DoCraft()
    EXPECT(#TS_CALLS == 1 and called("CraftEnchant:7457x1:G-bag") and TSF._craftingActive,
           "Craft did not enchant the target: " .. table.concat(TS_CALLS, ", "))
    TSF:StopCraftTracking()

    -- the first prompt is the player's: PB answers nothing
    TS_CALLS = {}
    FIRE("REPLACE_TRADESKILL_ENCHANT", "Minor Health", "Minor Stamina")
    FLUSH()
    EXPECT(#TS_CALLS == 0 and hides == 0 and TSF._askGuid == "G-bag" and not TSF._replaceOK, "PB answered the first prompt")
    -- the player's Yes in the game's prompt covers this target from now on
    YES()
    EXPECT(TSF._replaceOK == "G-bag" and not TSF._askGuid, "the player's Yes was not kept")
    -- Kluga and NotDave (12-05): after the Yes, a different enchant on the
    -- item is still the player's; PB answers nothing and keeps the Yes
    local function newReplaced(from)
        for i = from + 1, #PRINTS do if PRINTS[i]:find("Replaced", 1, true) then return true end end
        return false
    end
    local before = #PRINTS
    TS_CALLS = {}
    TSF:DoCraft()
    FIRE("REPLACE_TRADESKILL_ENCHANT", "Minor Health", "Minor Stamina")
    FLUSH()
    EXPECT(#TS_CALLS == 1 and not called("ReplaceTradeskillEnchant") and hides == 0 and not newReplaced(before)
           and TSF._replaceOK == "G-bag" and TSF._askGuid == "G-bag",
           "PB answered a different enchant: " .. table.concat(TS_CALLS, ", ") .. " hides " .. hides)
    -- the player's Yes to that one still counts for the item
    YES()
    EXPECT(TSF._replaceOK == "G-bag" and not TSF._askGuid, "the Yes to a different enchant was lost")
    TSF:StopCraftTracking()
    -- a missing or empty name is never the same enchant
    for _, pair in ipairs({ { nil, nil }, { "", "" }, { "Minor Stamina", nil }, { nil, "Minor Stamina" } }) do
        before = #PRINTS
        TS_CALLS = {}
        TSF:DoCraft()
        FIRE("REPLACE_TRADESKILL_ENCHANT", pair[1], pair[2])
        FLUSH()
        EXPECT(not called("ReplaceTradeskillEnchant") and hides == 0 and not newReplaced(before),
               "PB answered a prompt with names " .. tostring(pair[1]) .. " / " .. tostring(pair[2]))
        TSF:StopCraftTracking()
        TSF._askGuid = nil
    end
    -- a name that only starts the same is another enchant
    TS_CALLS = {}
    TSF:DoCraft()
    FIRE("REPLACE_TRADESKILL_ENCHANT", "Minor Stamina", "Minor Stamina II")
    FLUSH()
    EXPECT(not called("ReplaceTradeskillEnchant") and hides == 0, "PB answered a look-alike enchant")
    TSF:StopCraftTracking()
    TSF._askGuid = nil
    -- Leveling mode (2.2.6): the box under Craft, shown with the slot,
    -- unticked at first; unticked, PB answers not even the same enchant
    local SET = ProfBuddyDB.settings
    local lvl = TSF.levelingCB
    rawset(lvl, "SetChecked", function(t, v) rawset(t, "_checked", v and true or false) end)
    rawset(lvl, "GetChecked", function(t) return rawget(t, "_checked") end)
    TSF:UpdateCraftBar()
    EXPECT(lvl and lvl:IsShown() and SET.enchantLevelingMode == false and rawget(lvl, "_checked") == false
           and lvl.text:GetText() == "Leveling mode", "Leveling mode box missing or ticked at first")
    local tipText = {}
    rawset(GameTooltip, "SetText", function(_, t) tipText[#tipText + 1] = t end)
    rawset(GameTooltip, "AddLine", function(_, t) tipText[#tipText + 1] = t end)
    lvl:GetScript("OnEnter")(lvl)
    rawset(GameTooltip, "SetText", nil); rawset(GameTooltip, "AddLine", nil)
    local tip = table.concat(tipText, "\n")
    EXPECT(tip:find("^Leveling mode\n") and tip:find("answer Yes once to the game's replace prompt for this item", 1, true)
           and tip:find("when the same enchant goes over itself", 1, true)
           and tip:find("A different enchant always asks you.", 1, true), "Leveling mode tooltip:\n" .. tip)
    before = #PRINTS
    TS_CALLS = {}
    TSF:DoCraft()
    FIRE("REPLACE_TRADESKILL_ENCHANT", "Minor Stamina", "Minor Stamina")
    FLUSH()
    EXPECT(not called("ReplaceTradeskillEnchant") and hides == 0 and not newReplaced(before)
           and TSF._askGuid == "G-bag" and TSF._replaceOK == "G-bag", "PB answered with Leveling mode off")
    TSF:StopCraftTracking()
    TSF._askGuid = nil
    rawset(lvl, "_checked", true)
    lvl:GetScript("OnClick")(lvl)
    EXPECT(SET.enchantLevelingMode == true, "ticking Leveling mode did not save it")
    -- the same enchant over itself: PB answers Yes itself, hides the prompt,
    -- says what it replaced
    TS_CALLS = {}
    TSF:DoCraft()
    FIRE("REPLACE_TRADESKILL_ENCHANT", "Minor Stamina", "Minor Stamina")
    FLUSH()
    EXPECT(called("ReplaceTradeskillEnchant") and hides == 2, "PB did not answer: " .. table.concat(TS_CALLS, ", ") .. " hides " .. hides)
    EXPECT(PRINTED("Replaced Minor Stamina with Minor Stamina on " .. BAG .. "."), "no Replaced line")
    EXPECT(TSF._replaceOK == "G-bag", "PB's own Yes lost the approval")
    TSF:StopCraftTracking()
    -- unticked again: asks again, the Yes kept for when it is ticked
    rawset(lvl, "_checked", false)
    lvl:GetScript("OnClick")(lvl)
    TS_CALLS = {}
    TSF:DoCraft()
    FIRE("REPLACE_TRADESKILL_ENCHANT", "Minor Stamina", "Minor Stamina")
    FLUSH()
    EXPECT(SET.enchantLevelingMode == false and not called("ReplaceTradeskillEnchant") and hides == 2
           and TSF._replaceOK == "G-bag", "unticked, PB still answered, hides " .. hides)
    TSF:StopCraftTracking()
    TSF._askGuid = nil
    rawset(lvl, "_checked", true)
    lvl:GetScript("OnClick")(lvl)
    -- the cap: one prompt per Craft; a prompt with no Craft before it, or
    -- one after the window, is never answered
    TS_CALLS = {}
    FIRE("REPLACE_TRADESKILL_ENCHANT", "Minor Stamina", "Minor Stamina")
    EXPECT(not called("ReplaceTradeskillEnchant"), "PB answered a prompt it did not cause")
    TSF:DoCraft()
    local keepTime = GetTime
    GetTime = function() return keepTime() + 6 end
    TS_CALLS = {}
    FIRE("REPLACE_TRADESKILL_ENCHANT", "Minor Stamina", "Minor Stamina")
    GetTime = keepTime
    EXPECT(not called("ReplaceTradeskillEnchant"), "PB answered a prompt after its window")
    TSF:StopCraftTracking()

    -- the target stays across recipes: hidden on the wand, back on the enchant
    st.selected = "Lesser Magic Wand"; TSF:UpdateCraftBar()
    EXPECT(not slot:IsShown() and TSF.craftBtns[2]:IsShown() and TSF.enchantTarget, "the wand shows the slot or lost the target")
    EXPECT(not lvl:IsShown() and SET.enchantLevelingMode == true, "the wand shows Leveling mode, or it was unticked")
    ENCHANT_ITEMS[14293] = { "G-bag" }
    TS_CALLS = {}
    TSF:DoCraftImmediate(2)
    ENCHANT_ITEMS[14293] = nil
    EXPECT(called("CraftRecipe:14293x2") and not called("CraftEnchant"), "the wand went to the enchant target: " .. table.concat(TS_CALLS, ", "))
    TSF:StopCraftTracking()
    st.selected = "Enchant Bracer - Minor Stamina"; TSF:UpdateCraftBar()
    EXPECT(slot:IsShown() and label:GetText() == BAG .. "\n(bags)", "the target did not stay")
    EXPECT(lvl:IsShown() and rawget(lvl, "_checked") == true, "Leveling mode unticked by a recipe change")
    -- the Yes stayed across the recipe change, but a different enchant
    -- still asks
    TSF._askGuid = nil
    TS_CALLS = {}
    TSF:DoCraft()
    FIRE("REPLACE_TRADESKILL_ENCHANT", "Minor Health", "Minor Stamina")
    FLUSH()
    EXPECT(TSF._replaceOK == "G-bag" and not called("ReplaceTradeskillEnchant") and hides == 2,
           "after a recipe change PB answered a different enchant, hides " .. hides)
    TSF:StopCraftTracking()
    TSF._askGuid = nil
    -- an enchant that cannot take it: says so, greys it, Craft uses the cursor
    ENCHANT_ITEMS[7457] = { "G-worn" }
    TSF:UpdateCraftBar()
    EXPECT(label:GetText() == BAG .. "\n|cffff2020can't take this enchant|r" and rawget(slot.icon, "_desat") and rawget(slot, "_edge") == BAD[1], "unfit target shows " .. tostring(label:GetText()))
    TS_CALLS = {}
    TSF:DoCraft()
    EXPECT(called("CraftRecipe:7457x1") and not called("CraftEnchant"), "an unfit target was enchanted")
    TSF:StopCraftTracking()
    ENCHANT_ITEMS[7457] = { "G-bag", "G-worn" }
    TSF:UpdateCraftBar()
    EXPECT(rawget(slot, "_edge") == OK[1] and not rawget(slot.icon, "_desat"), "the red border stayed on a fitting target")

    -- a new target needs its own Yes
    TSF:SetEnchantTarget("G-worn")
    EXPECT(not TSF._replaceOK and label:GetText() == WORN .. "\n(equipped)", "a new target kept the old Yes")
    EXPECT(SET.enchantLevelingMode == true and rawget(lvl, "_checked") == true, "Leveling mode unticked by a new target")
    -- right-click clears
    slot:GetScript("OnClick")(slot, "RightButton")
    EXPECT(not TSF.enchantTarget and label:GetText():find("No target picked", 1, true) and rawget(slot, "_edge") == OK[1], "right-click did not clear, or left the slot red")

    -- gone from bags and gear: cleared at the bag event, and before a Craft
    TSF:SetEnchantTarget("G-bag")
    ITEM_GUIDS["G-bag"] = nil
    FIRE("BAG_UPDATE_DELAYED")
    EXPECT(not TSF.enchantTarget and PRINTED(BAG .. " is no longer in your bags or gear, so the enchant target is cleared."),
           "a gone target stayed")
    ITEM_GUIDS["G-bag"] = { link = BAG, icon = 111 }
    TSF:SetEnchantTarget("G-bag")
    ITEM_GUIDS["G-bag"] = nil
    TS_CALLS = {}
    TSF:DoCraft()
    EXPECT(#TS_CALLS == 0 and not TSF.enchantTarget, "Craft cast onto a gone target: " .. table.concat(TS_CALLS, ", "))
    -- equipping it from the bags keeps it (same GUID) and says (equipped)
    ITEM_GUIDS["G-bag"] = { link = BAG, icon = 111 }
    TSF:SetEnchantTarget("G-bag")
    ITEM_GUIDS["G-bag"].worn = true
    FIRE("PLAYER_EQUIPMENT_CHANGED", 9, true)
    EXPECT(TSF.enchantTarget and TSF.enchantTarget.guid == "G-bag" and label:GetText() == BAG .. "\n(equipped)",
           "equipping the target: " .. tostring(label:GetText()))

    -- nothing can take it: the menu says so
    ENCHANT_ITEMS[7457] = {}
    TSF:ShowEnchantTargetMenu(slot)
    EXPECT(m.buttons[1].text:GetText():find("Nothing in your bags or gear can take this enchant", 1, true)
           and not m.buttons[2]:IsShown(), "empty menu wrong")
    m:Hide()

    TSF:SetEnchantTarget(nil)
    EXPECT(lvl:IsShown(), "Leveling mode hid with no target")
    SET.enchantLevelingMode = false
    ENCHANT_ITEMS, ITEM_GUIDS = {}, {}
    StaticPopup_Hide = keepHide
    C_TradeSkillUI.OpenTradeSkill(165)
    TS_LIST_READY()
    FLUSH()
end)()
print("  PASS F127 2.2.4 enchant target: a slot where Craft 1 to Craft 20 sit; the menu lists worn items then bags; Craft enchants the pick with CraftEnchant, or uses the cursor with none or an unfit pick; an unfit pick is greyed with a red border, an empty or fitting slot keeps the plain one; the target stays across recipes, is cleared with a chat line when it leaves bags and gear (at the bag event and before a Craft), says (equipped) once worn, and right-click clears it; a Yes to a prompt PB did not raise approves nothing; the replace prompt is the player's once per target, then PB answers Yes itself only to the one prompt after its own Craft, within 5 s, only for the same enchant over itself (a different, look-alike, missing or empty name asks, even after a recipe change, and the Yes stays), and says what it replaced; 2.2.6 Leveling mode: the box under Craft shows with the slot, starts unticked, has its tooltip, and unticked PB answers nothing; it saves and stays ticked across recipe and target changes")

-- F128: SRC-A, recipe drops. Any loot window with a recipe item records
-- the mob it came from (by NPC ID, named by the game's tooltip, else the
-- target or mouseover, else no name) or, with no mob, the zone. One chat
-- line per new item and source; the same corpse looted again counts once.
-- The Source line shows up to 3 then "and N more".
;(function()
    local KN = ProfBuddy.Knowledge
    local names = { "GetNumLootItems", "GetLootSlotLink", "GetLootSlotInfo", "GetLootSourceInfo",
                    "C_TooltipInfo", "UnitGUID", "UnitName", "GetRealZoneText", "GetSubZoneText",
                    "issecretvalue", "type" }
    local real = {}
    for _, k in ipairs(names) do real[k] = rawget(_G, k) end
    local ITEM = 252772
    local rid = KN:TeachIndex()[ITEM] and KN:TeachIndex()[ITEM][1]
    EXPECT(rid == 1255135, "pattern 252772 does not teach Trapper's Leather Armor: " .. tostring(rid))
    local keep = ProfBuddyDB.knowledge and ProfBuddyDB.knowledge[rid]
    ProfBuddyDB.knowledge = ProfBuddyDB.knowledge or {}
    ProfBuddyDB.knowledge[rid] = nil
    KN._lootSeen, KN._lootSeenN = nil, nil
    KN._skinDone, KN._skinStart = nil, nil
    local slots, src, tipName, targetGUID, reads = {}, nil, nil, nil, 0
    local link = "|cffffffff|Hitem:" .. ITEM .. "::::::::|h[Pattern: Trapper's Leather Armor]|h|r"
    GetNumLootItems = function() return #slots end
    GetLootSlotLink = function(i) reads = reads + 1; return slots[i] end
    GetLootSlotInfo = function(i) return 134939, "x", 1, nil, 2 end
    GetLootSourceInfo = function() return src, 1 end
    C_TooltipInfo = { GetHyperlink = function(h)
        if tipName and h == "unit:" .. tostring(src) then return { lines = { { leftText = tipName } } } end
        return nil
    end }
    UnitGUID = function(u) if u == "target" then return targetGUID end return "Player-1-00000001" end
    UnitName = function(u) if u == "target" then return "Targeted Mob" end return "Me" end
    GetRealZoneText = function() return "Wailing Caverns" end
    GetSubZoneText = function() return "" end
    local function loot(guid, name, items)
        src, tipName = guid, name
        slots = items or { link }
        FIRE("LOOT_OPENED", false, false)
    end
    local function said() local n = 0 for _, l in ipairs(PRINTS) do if l:find("Recorded: ", 1, true) then n = n + 1 end end return n end
    PRINTS = {}
    local KRESH = "Creature-0-1-2-3-3653-0000AAAA"
    loot(KRESH, "Kresh")
    local e = ProfBuddyDB.knowledge[rid]
    local d = e and e.drops and e.drops[3653]
    EXPECT(d and d.name == "Kresh" and d.zone == "Wailing Caverns" and d.n == 1 and d.itemID == ITEM,
           "a drop not recorded under its NPC ID")
    EXPECT(said() == 1 and PRINTED("Recorded: " .. link .. " drops from Kresh (Wailing Caverns)."),
           "the chat line: " .. tostring(PRINTS[#PRINTS]))
    loot(KRESH, "Kresh")
    EXPECT(d.n == 1 and said() == 1, "the same corpse looted again counted twice or spoke")
    loot("Creature-0-1-2-3-3653-0000BBBB", nil)
    EXPECT(d.n == 2 and d.name == "Kresh" and said() == 1, "a second Kresh: n " .. tostring(d.n) .. ", name lost or a second line")
    -- not a recipe item: nothing recorded
    loot("Creature-0-1-2-3-9999-0000CCCC", "Rat", { "|cffffffff|Hitem:2934::::::::|h[Ruined Leather Scraps]|h|r" })
    EXPECT(not e.drops[9999], "a non-recipe item recorded")
    -- no tooltip name: the target's, when it is that mob
    targetGUID = "Creature-0-1-2-3-3654-0000DDDD"
    loot(targetGUID, nil)
    EXPECT(e.drops[3654] and e.drops[3654].name == "Targeted Mob", "the target's name not used")
    -- the target is another mob: no name, the zone stands in
    loot("Creature-0-1-2-3-3655-0000EEEE", nil)
    EXPECT(e.drops[3655] and e.drops[3655].name == nil, "a wrong unit's name used")
    EXPECT(PRINTED("drops from Wailing Caverns."), "the zone-only chat line")
    targetGUID = nil
    -- a chest (no creature) and a secret source: keyed by zone
    loot("GameObject-0-1-2-3-12345-0000FFFF", nil)
    EXPECT(e.drops["z:Wailing Caverns"] and e.drops["z:Wailing Caverns"].n == 1, "a chest not recorded by zone")
    local SECRET = newproxy(true)
    getmetatable(SECRET).__index = function() error("secret indexed") end
    issecretvalue = function(v) return rawequal(v, SECRET) end
    local realType = type
    type = function(v) if rawequal(v, SECRET) then return "string" end return realType(v) end
    local okS = pcall(loot, SECRET, nil)
    type, issecretvalue = realType, real.issecretvalue
    EXPECT(okS and not PRINTED("Recipe drop record failed") and e.drops["z:Wailing Caverns"].n == 2,
           "a secret source not recorded by zone")
    -- Source line: 3 then "and N more", replacing Undetermined, on known recipes too
    local m = KN:MergeSources({ { method = "undetermined" } }, rid, "Alliance")
    local detail = m[1] and m[1].detail or ""
    -- the unnamed mob and the chest both read "Wailing Caverns": once
    EXPECT(#m == 1 and m[1].method == "drop" and select(2, detail:gsub("Wailing Caverns,", "")) == 1
           and detail:find("Kresh (Wailing Caverns)", 1, true) and detail:find("Targeted Mob (Wailing Caverns)", 1, true)
           and not detail:find("more", 1, true), "the Source line: " .. detail)
    for i = 1, 3 do
        loot("Creature-0-1-2-3-" .. (3700 + i) .. "-0000" .. i, "Mob " .. i)
    end
    m = KN:MergeSources({ { method = "undetermined" } }, rid, "Alliance")
    detail = m[1] and m[1].detail or ""
    EXPECT(detail:find(", and 3 more", 1, true) and select(2, detail:gsub(", ", "")) == 3
           and not detail:find("Rat", 1, true), "3 then and N more: " .. detail)
    for i = 1, 3 do ProfBuddyDB.knowledge[rid].drops[3700 + i] = nil end
    local known = KN:MergeSources({}, rid, "Horde")
    EXPECT(known[1] and known[1].method == "drop", "a known recipe's Source line lacks the drop")
    local tip = table.concat(KN:TooltipLines(rid, "Horde") or {}, "\n")
    EXPECT(tip:find("Drops", 1, true) and tip:find("Kresh - Wailing Caverns", 1, true)
           and tip:find("x2", 1, true) and tip:find("Targeted Mob", 1, true), "the tooltip: " .. tip)
    -- without `drops` asked for (a peer before COMM_REV 13) none are sent
    local prof = { Leatherworking = true }
    local share = KN:BuildShare(0, prof, 9999, 10, 10, 10, 10)
    EXPECT(not share.r[rid], "a drops-only record was shared")
    e.learnLevel = 85
    share = KN:BuildShare(0, prof, 9999, 10, 10, 10, 10)
    EXPECT(share.r[rid] and share.r[rid].d == nil and share.r[rid].drops == nil, "drops went on the wire")
    e.learnLevel = nil
    -- the hard cap on slots read
    reads, slots = 0, {}
    for i = 1, 200 do slots[i] = "|cffffffff|Hitem:2934::::::::|h[x]|h|r" end
    src = "Creature-0-1-2-3-9998-0000ABCD"
    FIRE("LOOT_OPENED", false, false)
    EXPECT(reads > 0 and reads <= 40 + 200, "loot reads: " .. reads)
    reads = 0
    EXPECT(KN:NoteLootRecipes() == 0 and reads == 40, "the 40-slot cap: " .. reads)
    -- /pb drops: the copy box with every source
    local rep = KN:DropsReport()
    EXPECT(rep:find("recipe drops (WoW: Forever)", 1, true) and rep:find("Trapper's Leather Armor (Leatherworking, recipe 1255135, item 252772)", 1, true)
           and rep:find("  Kresh (NPC 3653), Wailing Caverns, x2, ", 1, true)
           and rep:find("  ? (NPC 3655), Wailing Caverns, x1", 1, true)
           and rep:find("  no mob named, Wailing Caverns, x2", 1, true), "the report: " .. rep)
    PRINTS = {}
    SlashCmdList.PROFBUDDY("drops"); FLUSH()
    local f = ProfBuddy.bugFrame
    EXPECT(f and f:IsShown() and f.title:GetText() == "ProfessionBuddy Recipe Drops", "the /pb drops box")
    f:Hide()
    SlashCmdList.PROFBUDDY("bug"); FLUSH()
    EXPECT(f:IsShown() and f.title:GetText() == "ProfessionBuddy Bug Report", "the /pb bug box after /pb drops")
    f:Hide()
    for _, k in ipairs(names) do _G[k] = real[k] end
    ProfBuddyDB.knowledge[rid] = keep
    KN._lootSeen, KN._lootSeenN = nil, nil
    -- a fresh account: the report says none yet
    local all = ProfBuddyDB.knowledge
    ProfBuddyDB.knowledge = {}
    EXPECT(KN:DropsReport():find("(none yet:", 1, true), "the empty report")
    ProfBuddyDB.knowledge = all
end)()
print("  PASS F128 SRC-A recipe drops: a recipe item in any loot window is recorded under its mob's NPC ID, named by the game's tooltip, else the target, else no name; a chest or secret source by zone; one chat line per new item and source, the same corpse counted once; the Source line shows 3 then and N more over Undetermined, known recipes too; drops-only records are not shared; 40 loot slots at most; /pb drops shows every source and /pb bug still works")

-- F129: SRC-c, recipe items in loot rolls. A roll on a recipe item waits
-- for the roll's time, then records the boss the loot history named, else
-- the zone; a roll on an item your own loot window had is skipped.
;(function()
    local KN = ProfBuddy.Knowledge
    local names = { "GetLootRollItemLink", "C_LootHistory", "GetRealZoneText", "GetSubZoneText",
                    "GetTime", "GetNumLootItems", "GetLootSlotLink", "GetLootSlotInfo",
                    "GetLootSourceInfo", "C_TooltipInfo", "issecretvalue" }
    local real = {}
    for _, k in ipairs(names) do real[k] = rawget(_G, k) end
    local keepAfter = C_Timer.After
    local timers = {}
    C_Timer.After = function(sec, fn) timers[#timers + 1] = { sec = sec, fn = fn } end
    local function runTimers()
        local t = timers
        timers = {}
        for _, x in ipairs(t) do x.fn() end
    end
    local ITEM = 252772
    local rid = KN:TeachIndex()[ITEM][1]
    local keep = ProfBuddyDB.knowledge[rid]
    ProfBuddyDB.knowledge[rid] = nil
    KN._rolls, KN._rollsN, KN._lootItemAt, KN._lootSeen, KN._lootSeenN = nil, nil, nil, nil, nil
    KN._skinDone, KN._skinStart = nil, nil
    local link = "|cffffffff|Hitem:" .. ITEM .. "::::::::|h[Pattern: Trapper's Leather Armor]|h|r"
    local junk = "|cffffffff|Hitem:2934::::::::|h[Ruined Leather Scraps]|h|r"
    local rollLinks, now = {}, 1000
    GetLootRollItemLink = function(id) return rollLinks[id] end
    GetTime = function() return now end
    GetRealZoneText = function() return "Wailing Caverns" end
    GetSubZoneText = function() return "" end
    local drops = {}
    C_LootHistory = {
        GetSortedInfoForDrop = function(enc, key) return drops[enc .. ":" .. key] end,
        GetInfoForEncounter = function(enc)
            if enc == 585 then return { encounterName = "Lord Cobrahn", encounterID = 585 } end
        end,
    }
    local function said() local n = 0 for _, l in ipairs(PRINTS) do if l:find("Recorded: ", 1, true) then n = n + 1 end end return n end
    PRINTS = {}
    -- a roll on something else: nothing waits
    rollLinks[1] = junk
    FIRE("START_LOOT_ROLL", 1, 60000)
    EXPECT(#timers == 0 and not (KN._rolls and KN._rolls[1]), "a non-recipe roll waited")
    -- a boss's pattern: the history names the boss, recorded when the roll ends
    rollLinks[2] = link
    FIRE("START_LOOT_ROLL", 2, 60000)
    EXPECT(#timers == 1 and timers[1].sec == 60, "the roll's wait: " .. tostring(timers[1] and timers[1].sec))
    EXPECT(not (ProfBuddyDB.knowledge[rid] and ProfBuddyDB.knowledge[rid].drops), "recorded before the roll ended")
    FIRE("START_LOOT_ROLL", 2, 60000)
    EXPECT(#timers == 1, "the same roll started twice waited twice")
    drops["585:1"] = { itemHyperlink = link }
    FIRE("LOOT_HISTORY_UPDATE_DROP", 585, 1)
    EXPECT(KN._rolls[2].boss == "Lord Cobrahn", "the loot history's boss not taken")
    runTimers()
    local e = ProfBuddyDB.knowledge[rid]
    local d = e and e.drops and e.drops["e:585"]
    EXPECT(d and d.name == "Lord Cobrahn" and d.zone == "Wailing Caverns" and d.n == 1 and d.itemID == ITEM,
           "a boss roll not recorded under its encounter")
    EXPECT(said() == 1 and PRINTED("Recorded: " .. link .. " drops from Lord Cobrahn (Wailing Caverns)."),
           "the boss roll's chat line: " .. tostring(PRINTS[#PRINTS]))
    EXPECT(not KN._rolls[2] and KN._rollsN == 0, "a finished roll still waits")
    -- trash: no history, the zone
    now = 2000
    rollLinks[3] = link
    FIRE("START_LOOT_ROLL", 3, 60000)
    runTimers()
    EXPECT(e.drops["z:Wailing Caverns"] and e.drops["z:Wailing Caverns"].n == 1 and said() == 2
           and PRINTED("drops from Wailing Caverns."), "a trash roll not recorded by zone")
    -- a history entry for another boss or item names nothing
    rollLinks[4] = link
    FIRE("START_LOOT_ROLL", 4, 60000)
    drops["586:1"] = { itemHyperlink = link }
    drops["585:2"] = { itemHyperlink = junk }
    FIRE("LOOT_HISTORY_UPDATE_DROP", 586, 1)
    FIRE("LOOT_HISTORY_UPDATE_DROP", 585, 2)
    EXPECT(KN._rolls[4].encounterID == nil, "an unnamed encounter or another item named the roll")
    runTimers()
    EXPECT(e.drops["z:Wailing Caverns"].n == 2 and not e.drops["e:586"], "the unnamed roll")
    -- your own loot window had it, before the roll or after: skipped
    local slots = { link }
    GetNumLootItems = function() return #slots end
    GetLootSlotLink = function(i) return slots[i] end
    GetLootSlotInfo = function() return 134939, "x", 1, nil, 2 end
    GetLootSourceInfo = function() return "Creature-0-1-2-3-3653-0000AAAA", 1 end
    C_TooltipInfo = { GetHyperlink = function() return { lines = { { leftText = "Kresh" } } } end }
    now = 3000
    FIRE("LOOT_OPENED", false, false)
    now = 3002
    rollLinks[5] = link
    FIRE("START_LOOT_ROLL", 5, 60000)
    now = 3005
    rollLinks[6] = link
    FIRE("START_LOOT_ROLL", 6, 60000)
    GetLootSourceInfo = function() return "Creature-0-1-2-3-3653-0000BBBB", 1 end
    now = 3006
    FIRE("LOOT_OPENED", false, false)
    local before = said()
    runTimers()
    EXPECT(said() == before and e.drops["z:Wailing Caverns"].n == 2 and e.drops[3653].n == 2,
           "a roll on your own loot window's item recorded again")
    -- a loot window long before the roll does not count
    now = 4000
    rollLinks[7] = link
    FIRE("START_LOOT_ROLL", 7, 60000)
    runTimers()
    EXPECT(e.drops["z:Wailing Caverns"].n == 3, "an old loot window hid a new roll")
    -- the wait: seconds, none, or too long are kept between 5 and 180
    for id, t in pairs({ [8] = 30, [9] = 0, [10] = 9999999 }) do
        rollLinks[id] = link
        timers = {}
        FIRE("START_LOOT_ROLL", id, t)
        local want = ({ [8] = 30, [9] = 5, [10] = 180 })[id]
        EXPECT(timers[1] and timers[1].sec == want, "roll time " .. t .. " waited " .. tostring(timers[1] and timers[1].sec))
        runTimers()
    end
    -- the hard cap on waiting rolls
    timers = {}
    for id = 100, 124 do rollLinks[id] = link; FIRE("START_LOOT_ROLL", id, 60000) end
    EXPECT(#timers == 20 and KN._rollsN == 20, "waiting rolls past the cap: " .. #timers)
    FIRE("START_LOOT_ROLL", 125, 60000)
    EXPECT(#timers == 20, "a roll past the cap waited")
    runTimers()
    EXPECT(KN._rollsN == 0 and not next(KN._rolls), "the cap's rolls still wait")
    EXPECT(KN:FinishRoll(999) == 0, "an unknown roll recorded")
    -- a secret roll ID: nothing, no error
    local SECRET = newproxy(true)
    issecretvalue = function(v) return rawequal(v, SECRET) end
    EXPECT(KN:NoteRollStart(SECRET, 60000) == false, "a secret roll ID")
    issecretvalue = real.issecretvalue
    EXPECT(not PRINTED("Recipe roll record failed"), "a roll handler failed")
    -- the Source line, tooltip and /pb drops name the boss
    local m = KN:MergeSources({ { method = "undetermined" } }, rid, "Alliance")
    local detail = m[1] and m[1].detail or ""
    EXPECT(m[1] and m[1].method == "drop" and detail:find("Lord Cobrahn (Wailing Caverns)", 1, true)
           and detail:find("Kresh (Wailing Caverns)", 1, true), "the Source line: " .. detail)
    local tip = table.concat(KN:TooltipLines(rid, "Horde") or {}, "\n")
    EXPECT(tip:find("Lord Cobrahn - Wailing Caverns", 1, true), "the tooltip: " .. tip)
    local rep = KN:DropsReport()
    EXPECT(rep:find("  Lord Cobrahn (boss encounter 585), Wailing Caverns, x1, ", 1, true)
           and rep:find("  Kresh (NPC 3653), Wailing Caverns, x2, ", 1, true), "the report: " .. rep)
    -- drops from rolls are not shared either
    local share = KN:BuildShare(0, { Leatherworking = true }, 9999, 10, 10, 10, 10)
    EXPECT(not share.r[rid], "a drops-only record was shared")
    C_Timer.After = keepAfter
    for _, k in ipairs(names) do _G[k] = real[k] end
    ProfBuddyDB.knowledge[rid] = keep
    KN._rolls, KN._rollsN, KN._lootItemAt, KN._lootSeen, KN._lootSeenN = nil, nil, nil, nil, nil
    -- a client without the roll events: Init still finishes (last: this
    -- registers every handler a second time)
    local f = _G.ProfBuddyEventFrame
    local reg = f.RegisterEvent
    local asked = {}
    f.RegisterEvent = function(fr, ev)
        asked[ev] = true
        if ev == "START_LOOT_ROLL" or ev == "LOOT_HISTORY_UPDATE_DROP" then error("unknown event " .. ev) end
        return reg(fr, ev)
    end
    local okI, errI = pcall(KN.Init, KN)
    f.RegisterEvent = reg
    EXPECT(okI and asked.MERCHANT_UPDATE and asked.START_LOOT_ROLL and asked.LOOT_HISTORY_UPDATE_DROP,
           "Init without the roll events: " .. tostring(errI))
end)()
print("  PASS F129 SRC-c recipe rolls: a roll on a recipe item waits for the roll's time (5 to 180 seconds), then records the boss the loot history named, else the zone; one chat line per new item and source; a roll on an item your own loot window had is skipped; 20 waiting rolls at most; the Source line, tooltip and /pb drops name the boss; not shared")

-- F130 2.2.4 enchant target, the No that did not stand (m4ru's paladin
-- test, 11-29): only a click on the prompt's Yes button approves a target.
-- A call to C_Item.ReplaceTradeskillEnchant from PB or another addon is no
-- Yes, a No stands through later prompts, a prompt PB did not cause drops
-- the ask, and the event's same-frame copy keeps it.
;(function()
    local st = TSF.state
    C_TradeSkillUI.OpenTradeSkill(333)
    TS_LIST_READY()
    FLUSH()
    EXPECT(st.profName == "Enchanting", "Enchanting did not open")
    StaticPopup_Hide = function() end
    local WORN = "|cffffffff|Hitem:2001::::::::|h[Worn Bracers]|h|r"
    ITEM_GUIDS["G-worn"] = { link = WORN, icon = 222, worn = true }
    ENCHANT_ITEMS[7457] = { "G-worn" }
    local function YES() StaticPopupDialogs.REPLACE_TRADESKILL_ENCHANT.OnAccept() end
    local function PROMPT() FIRE("REPLACE_TRADESKILL_ENCHANT", "Minor Stamina", "Minor Stamina"); FLUSH() end
    local keepTime, now = GetTime, 5000
    GetTime = function() return now end
    st.selected = "Enchant Bracer - Minor Stamina"
    TSF:SetEnchantTarget("G-worn")
    -- PB's own Yes needs Leveling mode (2.2.6)
    ProfBuddyDB.settings.enchantLevelingMode = true

    -- Craft, the prompt, No (nothing is called); then a stray call to the
    -- game's replace function, as PB's own Yes or another addon makes
    TS_CALLS = {}
    TSF:DoCraft(); PROMPT()
    EXPECT(called("CraftEnchant:7457x1:G-worn") and TSF._askGuid == "G-worn" and not TSF._replaceOK,
           "the first prompt did not wait for the player: " .. table.concat(TS_CALLS, ", "))
    TSF:StopCraftTracking()
    C_Item.ReplaceTradeskillEnchant()
    EXPECT(not TSF._replaceOK, "a stray ReplaceTradeskillEnchant approved the target after a No")
    -- the next Craft asks again, and PB answers nothing
    now = now + 10
    TS_CALLS = {}
    TSF:DoCraft(); PROMPT()
    EXPECT(not called("ReplaceTradeskillEnchant") and TSF._askGuid == "G-worn" and not TSF._replaceOK,
           "the Craft after a No did not ask: " .. table.concat(TS_CALLS, ", "))
    TSF:StopCraftTracking()

    -- No, then a prompt PB did not cause (an enchant on the cursor), Yes
    -- there: the target stays unapproved
    now = now + 10
    PROMPT()
    EXPECT(not TSF._askGuid, "a prompt PB did not cause kept the ask")
    YES()
    EXPECT(not TSF._replaceOK, "a Yes to a prompt PB did not cause approved the target")

    -- the game sends the event twice in one frame: the Yes still counts
    now = now + 10
    TSF:DoCraft()
    PROMPT(); PROMPT()
    EXPECT(TSF._askGuid == "G-worn", "the event's same-frame copy dropped the ask")
    TSF:StopCraftTracking()
    YES()
    EXPECT(TSF._replaceOK == "G-worn" and not TSF._askGuid, "the player's Yes after a doubled event was not kept")

    -- PB's own Yes does not run the player's Yes again
    local yes = 0
    local keepYes = TSF.OnReplaceYes
    TSF.OnReplaceYes = function(...) yes = yes + 1; return keepYes(...) end
    now = now + 10
    TS_CALLS = {}
    TSF:DoCraft(); PROMPT()
    EXPECT(called("ReplaceTradeskillEnchant") and yes == 0, "PB's own Yes ran OnReplaceYes " .. yes .. " times")
    EXPECT(PRINTED("Replaced Minor Stamina with Minor Stamina on " .. WORN .. "."), "no Replaced line")
    TSF.OnReplaceYes = keepYes
    TSF:StopCraftTracking()

    -- the Yes hook is placed once, however many prompts come
    local placed = 0
    local keepHook = ProfBuddy.Source.OnReplaceConfirmed
    ProfBuddy.Source.OnReplaceConfirmed = function(...) placed = placed + 1; return keepHook(...) end
    PROMPT(); PROMPT()
    ProfBuddy.Source.OnReplaceConfirmed = keepHook
    EXPECT(placed == 0, "the Yes hook was placed again: " .. placed)

    -- with the dialog not defined yet, the hook waits for a prompt
    local keepDlg = StaticPopupDialogs.REPLACE_TRADESKILL_ENCHANT
    StaticPopupDialogs.REPLACE_TRADESKILL_ENCHANT = nil
    EXPECT(ProfBuddy.Source:OnReplaceConfirmed(function() end) == false, "OnReplaceConfirmed hooked a missing dialog")
    StaticPopupDialogs.REPLACE_TRADESKILL_ENCHANT = keepDlg

    GetTime = keepTime
    TSF:SetEnchantTarget(nil)
    ProfBuddyDB.settings.enchantLevelingMode = false
end)()
print("  PASS F130 2.2.4 enchant target: only a click on the prompt's Yes approves a target; a stray ReplaceTradeskillEnchant after a No approves nothing and the next Craft asks again; a prompt PB did not cause drops the ask, so its Yes approves nothing; the event's same-frame copy keeps the ask; PB's own Yes is no player Yes; the hook is placed once and waits for a missing dialog")

-- F131 2.2.5 window layering (Kluga): PB's windows sit on the normal
-- layer and are toplevel, so the window you click comes to the front, and
-- each comes to the front when it opens. Settings > Keep ProfessionBuddy
-- on top puts every one of them, and the recipe panel's Item info box, on
-- HIGH, and unticked back; ticked in combat, it waits for combat to end.
;(function()
    local PB = ProfBuddy
    local UI, OP, S = PB.UI, PB.OrdersPanel, PB.db.settings
    local keepTop, keepICL = S.keepOnTop, InCombatLockdown
    -- (a fresh install's unticked box is checked at F2)
    S.keepOnTop = false
    C_TradeSkillUI.OpenTradeSkill(333)
    TS_LIST_READY()
    FLUSH()
    UI:Show()
    OP:BuildFindPanel(); OP:BuildHistoryPanel()
    local wins = {
        main = UI.frame, profession = TSF.frame, calculator = TSF.calcPanel,
        findCrafter = OP.findFrame, orderHistory = OP.histFrame,
    }
    local inside = { itemInfo = _G.ProfBuddyDetailTooltip }
    for _, w in ipairs(UI.layered) do
        if w.f == TSF.frame then for i, c in ipairs(w.inside) do inside["inside" .. i] = c end end
    end
    EXPECT(#UI.layered == 5, "PB layers " .. #UI.layered .. " windows, not 5")
    local function all(strata)
        for name, f in pairs(wins) do
            EXPECT(f and f:GetFrameStrata() == strata, name .. " is on " .. tostring(f and f:GetFrameStrata()) .. ", not " .. strata)
            EXPECT(f and f:IsToplevel(), name .. " is not toplevel")
        end
        for name, f in pairs(inside) do
            EXPECT(f:GetFrameStrata() == strata, name .. " is on " .. tostring(f:GetFrameStrata()) .. ", not " .. strata)
        end
    end
    -- a fresh install: unticked, the normal layer
    all("MEDIUM")
    -- opening a window raises it; in combat it does not try
    for name, f in pairs(wins) do
        f:Hide(); rawset(f, "_raised", 0); f:Show()
        EXPECT(rawget(f, "_raised") == 1, name .. " was raised " .. tostring(rawget(f, "_raised")) .. " times when it opened")
    end
    InCombatLockdown = function() return true end
    TSF.calcPanel:Hide(); rawset(TSF.calcPanel, "_raised", 0); TSF.calcPanel:Show()
    EXPECT(rawget(TSF.calcPanel, "_raised") == 0, "a window was raised in combat")
    InCombatLockdown = keepICL
    -- a click anywhere on a window or a panel beside it brings the window
    -- and its panels forward, the clicked one last (2.2.5 TEST-2)
    local names, order = {}, {}
    for name, f in pairs(wins) do
        names[f] = name
        rawset(f, "Raise", function(s) order[#order + 1] = names[s] end)
    end
    local keepFoci = GetMouseFoci
    local function click(region)
        order = {}
        GetMouseFoci = function() return { region } end
        FIRE("GLOBAL_MOUSE_DOWN")
        return table.concat(order, ",")
    end
    local function has(list, name) return ("," .. list .. ","):find("," .. name .. ",", 1, true) ~= nil end
    local calcBtn = CreateFrame("Button", nil, TSF.calcPanel)
    EXPECT(click(calcBtn) == "profession,calculator", "a click in the calculator raised " .. click(calcBtn))
    EXPECT(click(TSF.frame) == "calculator,profession", "a click on the profession window raised " .. click(TSF.frame))
    local mainBtn = CreateFrame("Button", nil, CreateFrame("Frame", nil, UI.frame))
    local got = click(mainBtn)
    EXPECT(got:match("main$") and has(got, "findCrafter") and has(got, "orderHistory") and #order == 3,
        "a click deep in the main window raised " .. got)
    got = click(OP.findFrame)
    EXPECT(got:match("^main,") and got:match("findCrafter$") and #order == 3, "a click on Find a Crafter raised " .. got)
    OP.histFrame:Hide()
    got = click(UI.frame)
    EXPECT(got == "findCrafter,main", "a hidden Order history was raised, or the main window was not: " .. got)
    OP.histFrame:Show()
    EXPECT(click(UIParent) == "", "a click outside PB raised a PB window")
    GetMouseFoci = function() return {} end
    order = {}; FIRE("GLOBAL_MOUSE_DOWN")
    EXPECT(#order == 0, "a click on nothing raised a PB window")
    -- a frame that is its own parent: the climb stops, nothing raised
    local loop = CreateFrame("Frame"); rawset(loop, "GetParent", function(s) return s end)
    EXPECT(click(loop) == "", "a frame that is its own parent raised a PB window")
    -- the game's trade confirmation button (m4ru's 2026-12-24 BugSack), and
    -- a plain frame inside a locked one: no error, nothing raised
    EXPECT(click(FORBIDDEN_FRAME()) == "", "a click on a locked frame raised a PB window")
    local inLocked = CreateFrame("Frame"); rawset(inLocked, "GetParent", function() return FORBIDDEN_FRAME() end)
    EXPECT(click(inLocked) == "", "a click inside a locked frame raised a PB window")
    InCombatLockdown = function() return true end
    EXPECT(click(calcBtn) == "", "a click in combat raised a PB window")
    InCombatLockdown = keepICL
    GetMouseFoci = keepFoci
    for _, f in pairs(wins) do rawset(f, "Raise", nil) end
    -- ticked: HIGH, every window; unticked: back
    local cb = TSF.onTopCB
    -- the box as the player leaves it (the stand-in check box reads unticked)
    local function tick(v) rawset(cb, "GetChecked", function() return v end); cb:GetScript("OnClick")(cb) end
    tick(true)
    EXPECT(S.keepOnTop == true, "ticking did not save the setting")
    all("HIGH")
    tick(false)
    EXPECT(S.keepOnTop == false, "unticking did not save the setting")
    all("MEDIUM")
    -- ticked in combat: nothing changes until combat ends
    InCombatLockdown = function() return true end
    tick(true)
    all("MEDIUM")
    InCombatLockdown = keepICL
    FIRE("PLAYER_REGEN_ENABLED"); FLUSH()
    all("HIGH")
    EXPECT(not UI._layerDirty, "the waiting change stayed after combat")
    -- a window built while the box is ticked starts on HIGH
    EXPECT(UI:WindowStrata() == "HIGH", "WindowStrata does not follow the setting")
    tick(false)
    for _, f in pairs(wins) do f:Hide() end
    rawset(cb, "GetChecked", nil)
    S.keepOnTop = keepTop
end)()
print("  PASS F131 2.2.5 window layering: the main window, profession window, Material Calculator, Find a Crafter and Order history sit on the normal layer and are toplevel; each is raised when it opens, never in combat; a click on a window or a panel beside it raises both, the clicked one on top; Keep ProfessionBuddy on top moves all of them and the Item info box to HIGH and back; ticked in combat it waits for combat to end")

-- F132 2.2.5 recipe indent (Avo's mockup): in a list with headers,
-- recipes indent 14 px under their category and 28 under a subcategory.
-- Name sort and the Vendor view have no headers and no indent.
;(function()
    local PB = ProfBuddy
    local st, S = TSF.state, PB.db.settings
    C_TradeSkillUI.OpenTradeSkill(333)
    TS_LIST_READY()
    FLUSH()
    local keepSort, keepTab, keepOff, keepPrices = st.sortBy, st.showTab, st.scrollOffset, S.showPrices
    local head = { isHeader = true, headerType = "category", headerKey = "PB Test", name = "PB Test", count = 3 }
    local plain = { name = "PB Plain", isKnown = true, icon = 111, category = "PB Test", reagents = {} }
    local sub = { name = "PB Sub", isKnown = true, icon = 112, category = "PB Test", subcategory = "PB Sub", reagents = {} }
    local bare = { name = "PB Bare", isKnown = true, category = "PB Test", reagents = {} }
    local function draw()
        st.recipes, st.scrollOffset = { head, plain, sub, bare }, 0
        TSF:UpdateListRows()
    end
    -- the list's icons are textures, which keep no point here: record it
    -- the list's icons are textures, which keep no point here, and a name
    -- also takes a RIGHT point: record each part's LEFT point
    local function leftOf(self, ...) if (...) == "LEFT" then rawset(self, "_left", { ... }) end end
    local keepNamePt = TSF.listRows[4].nameText.SetPoint
    for i = 2, 4 do
        rawset(TSF.listRows[i].icon, "SetPoint", leftOf)
        rawset(TSF.listRows[i].nameText, "SetPoint", function(self, ...) leftOf(self, ...); return keepNamePt(self, ...) end)
    end
    local function x(row, part)
        local p = rawget(row[part], "_left")
        return p and p[2]
    end
    local function check(grouped, why)
        draw()
        local r = TSF.listRows
        local a, b, c = grouped and 14 or 0, grouped and 28 or 0, grouped and 14 or 0
        EXPECT(x(r[2], "icon") == 2 + a, why .. ": a recipe's icon at " .. tostring(x(r[2], "icon")) .. ", not " .. (2 + a))
        EXPECT(x(r[3], "icon") == 2 + b, why .. ": a subcategory recipe's icon at " .. tostring(x(r[3], "icon")) .. ", not " .. (2 + b))
        EXPECT(x(r[4], "nameText") == 4 + c, why .. ": a recipe with no icon at " .. tostring(x(r[4], "nameText")) .. ", not " .. (4 + c))
    end
    for _, sort in ipairs({ "Category", "Rarity" }) do
        st.sortBy, st.showTab = sort, "known"
        TSF:RefreshRecipeList()
        EXPECT(TSF._listGrouped == true, sort .. " sort is not grouped")
        check(true, sort)
    end
    st.sortBy = "Name"
    TSF:RefreshRecipeList()
    EXPECT(TSF._listGrouped == false, "Name sort is grouped")
    check(false, "Name")
    S.showPrices = true
    st.sortBy, st.showTab = "Category", "vendor"
    TSF:RefreshRecipeList()
    EXPECT(st.showTab == "vendor", "the Vendor view did not open")
    EXPECT(TSF._listGrouped == false, "the Vendor view is grouped")
    check(false, "Vendor view")
    st.sortBy, st.showTab, S.showPrices = keepSort, keepTab, keepPrices
    for i = 2, 4 do rawset(TSF.listRows[i].icon, "SetPoint", nil); rawset(TSF.listRows[i].nameText, "SetPoint", nil) end
    TSF:RefreshRecipeList()
    st.scrollOffset = keepOff
end)()
print("  PASS F132 2.2.5 recipe indent: in Category and Rarity sort a recipe's icon sits 14 px in under its category and 28 under a subcategory, a recipe with no icon the same; Name sort and the Vendor view have no headers and no indent")

-- F133 2.2.6 Cooldowns tab, build A: a 6th tab and bottom tab, also
-- /pb cooldowns. One group per character (you and your alts here;
-- friends and guildmates in F134), one row per recipe with a cooldown, one row per
-- shared timer ("Transmutes (2)"). Groups go by their soonest cooldown,
-- or by name from the Who heading; Show ready hides the ready rows; a
-- heading click collapses its group and the state is saved; a row click
-- opens that recipe; a cast repaints the tab.
;(function()
    local PB = ProfBuddy
    local CDP, UI, TSF = PB.CooldownsPanel, PB.UI, PB.TradeSkillFrame
    local me = PB:PlayerKey()
    local chars = PB.db.characters
    local keepChars = {}
    for k, v in pairs(chars) do keepChars[k] = v end
    local keepContacts, keepTime = PB.db.contacts, time
    local keepAlch, keepTail = chars[me].professions.Alchemy, chars[me].professions.Tailoring
    local now = 100000
    time = function() return now end
    -- you: two transmutes on the shared timer (one saved later than the
    -- other), Iron to Gold on its own timer and ready
    chars[me].professions.Alchemy = { recipes = {
        ["Transmute: Arcanite"] = { spellID = 17187, cooldownReadyAt = now + 3600 },
        ["Transmute: Air to Fire"] = { spellID = 17559, cooldownReadyAt = now + 7200 },
        ["Transmute: Iron to Gold"] = { spellID = 11479 },
        ["Elixir of Lesser Agility"] = { spellID = 2333 } } }
    -- an alt: Mooncloth 2 days away
    chars["Altcd-Realm"] = { class = "MAGE", professions = { Tailoring = { recipes = {
        ["Mooncloth"] = { spellID = 18560, cooldownReadyAt = now + 2 * 86400 + 3 * 3600 } } } } }
    PB.db.contacts = {}
    PB.db.cooldownsCollapsed = nil

    -- the tabs: 6th on the main window and the profession window
    EXPECT(UI.frame.tabs[6] and UI.frame.tabs[6].name == "cooldowns" and #UI.frame.tabs == 6, "Cooldowns is not the 6th tab")
    TSF:EnsureFrame()
    EXPECT(#TSF.navTabs == 6 and TSF.navTabs[6]:GetText() == "Cooldowns", "the profession window has no Cooldowns bottom tab")
    SlashCmdList.PROFBUDDY("cooldowns"); FLUSH()
    EXPECT(UI.frame:IsShown() and UI.frame.tabs[UI.activeTab].name == "cooldowns", "/pb cooldowns did not open the tab")
    SlashCmdList.PROFBUDDY("shuffle"); FLUSH()
    EXPECT(UI.frame.tabs[UI.activeTab].name == "shuffle", "/pb shuffle did not open the Shuffle tab")
    SlashCmdList.PROFBUDDY("cooldowns"); FLUSH()
    -- 2.2.6 B2: the Who filter starts on You, alts and favorites
    EXPECT(CDP.whoFilter == "You, alts and favorites" and CDP.whoDD.selectedValue == "You, alts and favorites",
           "the Who default: " .. tostring(CDP.whoFilter))
    -- the tab as it opens for a player (F93's combat clicks untick the box)
    CDP.whoFilter, CDP.showFilter, CDP.sortKey, CDP.sortAsc = "Everyone", "All", "cooldown", true
    CDP:Refresh()

    local function lines()
        local out = {}
        for _, l in ipairs(CDP.list) do
            out[#out + 1] = l.group and ("G:" .. PB:ShortName(l.group.key)) or ("R:" .. l.entry.label .. "=" .. l.entry.left)
        end
        return table.concat(out, ", ")
    end
    local mine = PB:ShortName(me)
    local want = "G:" .. mine .. ", R:Transmute: Iron to Gold=0, R:Transmutes (2)=7200, G:Altcd, R:Mooncloth=" .. (2 * 86400 + 3 * 3600)
    EXPECT(lines() == want, "the list: " .. lines())
    -- the rows as shown
    local r = CDP.rows
    EXPECT(r[1].headText:GetText():find(mine, 1, true) and r[1].headText:GetText():find("1 ready, next in 2h 0m", 1, true),
           "your heading: " .. tostring(r[1].headText:GetText()))
    EXPECT(r[2].cdText:GetText() == "|cff00ff00Ready|r" and r[3].cdText:GetText() == "2h 0m"
           and r[5].cdText:GetText() == "2d 3h" and r[5].whoText:GetText() == "Altcd" and r[5].profText:GetText() == "Tailoring",
           "the times: " .. tostring(r[2].cdText:GetText()) .. " " .. tostring(r[3].cdText:GetText()) .. " " .. tostring(r[5].cdText:GetText()))
    -- a shared timer's tooltip lists its recipes and the exact time
    local tip = {}
    rawset(GameTooltip, "_lines", tip)
    CDP:ShowRowTip(r[3])
    local t = table.concat(tip, "\n")
    EXPECT(t:find("One shared timer for:", 1, true) and t:find("  Transmute: Air to Fire", 1, true)
           and t:find("  Transmute: Arcanite", 1, true) and t:find("Ready in 2h 0m | ", 1, true), "the shared timer's tooltip: " .. t)
    -- a heading's tooltip lists every cooldown that character has
    for i = #tip, 1, -1 do tip[i] = nil end
    CDP:ShowRowTip(r[1])
    t = table.concat(tip, "\n")
    EXPECT(t:find("Transmute: Iron to Gold | |cff00ff00Ready|r", 1, true) and t:find("Transmutes (2) | 2h 0m", 1, true)
           and t:find("Click to hide the rows.", 1, true), "your heading's tooltip: " .. t)
    rawset(GameTooltip, "_lines", nil)

    -- a row click opens that recipe, in the View as it is
    local keepOpen, opened = TSF.OpenRecipeFor, nil
    TSF.OpenRecipeFor = function(_, ...) opened = { ... } end
    r[3]:GetScript("OnClick")(r[3])
    EXPECT(opened and opened[1] == me and opened[2] == "Alchemy" and opened[3] == "Transmute: Air to Fire" and opened[4] == false,
           "a row click opened " .. tostring(opened and opened[3]))
    TSF.OpenRecipeFor = keepOpen

    -- Show: On cooldown: the ready row goes; a group with only ready rows goes
    -- (2.2.7: the dropdown that replaced the Show ready box)
    local function pickShow(v)
        for _, b in ipairs(CDP.showDD.optionBtns) do
            if b.value == v then b:GetScript("OnClick")(b); return end
        end
        error("no Show option " .. v)
    end
    pickShow("On cooldown")
    EXPECT(lines() == "G:" .. mine .. ", R:Transmutes (2)=7200, G:Altcd, R:Mooncloth=" .. (2 * 86400 + 3 * 3600), "Show On cooldown: " .. lines())
    -- unticked, the alt's 10 minutes is sooner than your 2 hours, but you
    -- stay first (2.2.6 B2)
    local moon = chars["Altcd-Realm"].professions.Tailoring.recipes["Mooncloth"]
    local keepMoon = moon.cooldownReadyAt
    moon.cooldownReadyAt = now + 600; CDP:Refresh()
    EXPECT(lines() == "G:" .. mine .. ", R:Transmutes (2)=7200, G:Altcd, R:Mooncloth=600", "Show On cooldown, you first: " .. lines())
    moon.cooldownReadyAt = keepMoon; CDP:Refresh()
    pickShow("All")

    -- Who: by name, both ways, you first either way (2.2.6 B2: a second
    -- alt to sort against); then back to the soonest
    chars["Zltcd-Realm"] = { class = "MAGE", professions = { Tailoring = { recipes = {
        ["Mooncloth"] = { spellID = 18560 } } } } }
    CDP:Refresh()
    local function heads()
        local t = {}
        for _, l in ipairs(CDP.list) do if l.group then t[#t + 1] = PB:ShortName(l.group.key) end end
        return table.concat(t, ",")
    end
    CDP.headerBtns.who:GetScript("OnClick")(CDP.headerBtns.who)
    EXPECT(heads() == mine .. ",Altcd,Zltcd", "Who A to Z: " .. heads())
    EXPECT(CDP.headerBtns.who.label:GetText() == "Who ^", "the Who heading: " .. tostring(CDP.headerBtns.who.label:GetText()))
    CDP.headerBtns.who:GetScript("OnClick")(CDP.headerBtns.who)
    EXPECT(heads() == mine .. ",Zltcd,Altcd", "Who Z to A: " .. heads())
    chars["Zltcd-Realm"] = nil; CDP:Refresh()
    CDP.headerBtns.cooldown:GetScript("OnClick")(CDP.headerBtns.cooldown)
    EXPECT(lines() == want, "back to Cooldown: " .. lines())

    -- collapse: one line for the character, saved by its key
    r[1]:GetScript("OnClick")(r[1])
    EXPECT(lines() == "G:" .. mine .. ", G:Altcd, R:Mooncloth=" .. (2 * 86400 + 3 * 3600), "collapsed: " .. lines())
    EXPECT(PB.db.cooldownsCollapsed and PB.db.cooldownsCollapsed[PB:NormKey(me)] == true, "the collapse was not saved")
    EXPECT(r[1].headText:GetText():find("1 ready, next in 2h 0m", 1, true), "the collapsed summary: " .. tostring(r[1].headText:GetText()))
    CDP:Refresh()
    EXPECT(lines() == "G:" .. mine .. ", G:Altcd, R:Mooncloth=" .. (2 * 86400 + 3 * 3600), "collapsed after a refresh: " .. lines())
    r[1]:GetScript("OnClick")(r[1])
    EXPECT(lines() == want and PB.db.cooldownsCollapsed[PB:NormKey(me)] == false, "expanded again: " .. lines())

    -- a cast: Iron to Gold's own hour starts and the tab repaints
    EXPECT(PB.Scanner:OnCooldownCast(11479) == 1, "the cast set no recipe")
    EXPECT(lines() == "G:" .. mine .. ", R:Transmute: Iron to Gold=3600, R:Transmutes (2)=7200, G:Altcd, R:Mooncloth="
           .. (2 * 86400 + 3 * 3600), "after the cast: " .. lines())
    -- time passes: the tab counts down on its own
    now = now + 3600
    CDP.listFrame:GetScript("OnUpdate")(CDP.listFrame, 30)
    EXPECT(CDP.rows[2].cdText:GetText() == "|cff00ff00Ready|r", "an hour on, Iron to Gold: " .. tostring(CDP.rows[2].cdText:GetText()))

    -- Who: Friends shows nothing with no friends
    CDP.whoFilter = "Friends"; CDP:Repaint()
    EXPECT(#CDP.list == 0 and CDP.empty:IsShown() and CDP.empty:GetText() == "No one here knows a recipe with a cooldown.",
           "Friends: " .. lines())
    CDP.whoFilter = "Everyone"; CDP:Repaint()

    UI:Hide(); FLUSH()
    time = keepTime
    for k in pairs(chars) do if keepChars[k] == nil then chars[k] = nil end end
    chars[me].professions.Alchemy, chars[me].professions.Tailoring = keepAlch, keepTail
    PB.db.contacts, PB.db.cooldownsCollapsed = keepContacts, nil
end)()
print("  PASS F133 2.2.6 Cooldowns tab A: the 6th tab, its bottom tab, /pb cooldowns and /pb shuffle; you and your alts grouped, soonest first, a shared timer as one row with its recipes in the tooltip, Ready in green and times as 2d 3h / 2h 0m; Show ready, Who sorting both ways with you first, a saved collapse with its summary, a row click opening the recipe, a cast and the countdown repainting it")

-- F134 2.2.6 Cooldowns tab, build B: friends' and guildmates' cooldowns
-- from their last sync, with a Synced column (the recipes' own sync time,
-- recipesSync; lastSync for a record from before 2.2.6). A friend or
-- guildmate synced longer ago than Settings > Friend data > "Cooldowns
-- turn gray after" (1, 3 or 7 days, 3 by default) shows gray with a
-- tooltip line. Right-click on their rows opens the Guild tab's Whisper
-- and Invite menu, greyed when PB knows they are offline; your own rows
-- have none. A sync landing repaints the open tab.
;(function()
    local PB = ProfBuddy
    local CDP, UI, TSF, GP, Comm = PB.CooldownsPanel, PB.UI, PB.TradeSkillFrame, PB.GuildPanel, PB.Comm
    local me = PB:PlayerKey()
    local realm = me:match("%-(.*)$")
    local FRIEND, GUILD, STRANGER = "Pal Cd-" .. realm, "Gild Cd-" .. realm, "Strange Cd-" .. realm
    local chars = PB.db.characters
    local keepChars = {}
    for k, v in pairs(chars) do keepChars[k] = v end
    local keepContacts, keepTime = PB.db.contacts, time
    local keepAlch, keepTail = chars[me].professions.Alchemy, chars[me].professions.Tailoring
    local keepIsGuild, keepGuildOn = Comm.IsGuildMember, Comm.GuildOnline
    local keepFL, keepTell = rawget(_G, "C_FriendList"), ChatFrameUtil.SendTell
    local S = PB.db.settings
    EXPECT(S.cooldownStaleDays == 3, "the old-data default is " .. tostring(S.cooldownStaleDays))
    local now = 1000000
    time = function() return now end
    -- you: Arcanite on the transmute timer, an hour away
    chars[me].professions.Alchemy = { recipes = {
        ["Transmute: Arcanite"] = { spellID = 17187, cooldownReadyAt = now + 3600 } } }
    chars[me].professions.Tailoring = nil
    -- a friend: both transmutes (one shared row), recipes synced 2 hours
    -- ago, an inventory change a minute ago
    chars[FRIEND] = { isRemote = true, class = "PALADIN", recipesSync = now - 7200, lastSync = now - 60,
        professions = { Alchemy = { recipes = {
            ["Transmute: Arcanite"] = { isKnown = true, spellID = 17187, cooldownReadyAt = now + 1800 },
            ["Transmute: Air to Fire"] = { isKnown = true, spellID = 17559 } } } } }
    -- a guildmate from before 2.2.6 (lastSync only), 4 days ago: old
    chars[GUILD] = { isRemote = true, class = "MAGE", lastSync = now - 4 * 86400,
        professions = { Tailoring = { recipes = { ["Mooncloth"] = { isKnown = true, spellID = 18560 } } } } }
    -- neither a contact nor a guildmate: not listed
    chars[STRANGER] = { isRemote = true, lastSync = now, professions = { Tailoring = { recipes = {
        ["Mooncloth"] = { isKnown = true, spellID = 18560 } } } } }
    PB.db.contacts = { [FRIEND] = { trusted = true, autoSync = false, lastSync = now - 60 } }
    PB.db.cooldownsCollapsed = nil
    Comm.IsGuildMember = function(_, k) return PB:SameKey(k, GUILD) end
    Comm.GuildOnline = function(_, k) if PB:SameKey(k, GUILD) then return false end return false end

    SlashCmdList.PROFBUDDY("cooldowns"); FLUSH()
    CDP.whoFilter, CDP.showFilter, CDP.sortKey, CDP.sortAsc = "Everyone", "All", "cooldown", true
    CDP:Refresh()
    local function lines()
        local out = {}
        for _, l in ipairs(CDP.list) do
            out[#out + 1] = l.group and ("G:" .. PB:ShortName(l.group.key)) or ("R:" .. l.entry.label .. "=" .. l.entry.left)
        end
        return table.concat(out, ", ")
    end
    local mine = PB:ShortName(me)
    -- 2.2.6 B2: you first; the friend and the guildmate start collapsed
    -- (never clicked), the soonest first
    EXPECT(lines() == "G:" .. mine .. ", R:Transmutes (1)=3600, G:Gild Cd, G:Pal Cd", "the list: " .. lines())
    local r = CDP.rows
    EXPECT(CDP.allBtn:GetText() == "Collapse all", "the button with you open: " .. tostring(CDP.allBtn:GetText()))
    CDP.allBtn:GetScript("OnClick")(CDP.allBtn)
    EXPECT(lines() == "G:" .. mine .. ", G:Gild Cd, G:Pal Cd" and CDP.allBtn:GetText() == "Expand all",
           "Collapse all: " .. lines() .. " " .. tostring(CDP.allBtn:GetText()))
    CDP.allBtn:GetScript("OnClick")(CDP.allBtn)
    local want = "G:" .. mine .. ", R:Transmutes (1)=3600, G:Gild Cd, R:Mooncloth=0, G:Pal Cd, R:Transmutes (2)=1800"
    EXPECT(lines() == want and CDP.allBtn:GetText() == "Collapse all", "Expand all: " .. lines())
    -- the tooltip up on the button follows its label after a click; once
    -- the mouse leaves, a click rebuilds no tooltip
    local tipTitle
    rawset(GameTooltip, "SetOwner", function(self, o) rawset(self, "_owner", o) end)
    rawset(GameTooltip, "SetText", function(_, t) tipTitle = t end)
    CDP.allBtn:GetScript("OnEnter")(CDP.allBtn)
    EXPECT(tipTitle == "Collapse all", "the button's tooltip: " .. tostring(tipTitle))
    CDP.allBtn:GetScript("OnClick")(CDP.allBtn)
    EXPECT(tipTitle == "Expand all" and CDP.allBtn:GetText() == "Expand all", "the tooltip after a click: " .. tostring(tipTitle))
    CDP.allBtn:GetScript("OnLeave")(CDP.allBtn)
    tipTitle = nil
    CDP.allBtn:GetScript("OnClick")(CDP.allBtn)
    EXPECT(tipTitle == nil and CDP.allBtn:GetText() == "Collapse all", "a tooltip came back after the mouse left: " .. tostring(tipTitle))
    rawset(GameTooltip, "SetText", nil)
    EXPECT(lines() == want, "the list after the tooltip clicks: " .. lines())
    local cs = PB.db.cooldownsCollapsed
    EXPECT(cs[PB:NormKey(FRIEND)] == false and cs[PB:NormKey(GUILD)] == false and cs[PB:NormKey(me)] == false,
           "Expand all saved no open state")
    -- the old guildmate: gray, with when it came
    EXPECT(r[3].headText:GetText():find("1 ready, synced 4d ago", 1, true), "the guildmate's heading: " .. tostring(r[3].headText:GetText()))
    EXPECT(r[4].cdText:GetText() == "|cff808080Ready|r" and r[4].nameText:GetText() == "|cff808080Mooncloth|r"
           and r[4].whoText:GetText() == "|cff808080Gild Cd|r" and r[4].syncText:GetText() == "|cff8080804d ago|r",
           "the old row: " .. tostring(r[4].cdText:GetText()) .. " " .. tostring(r[4].syncText:GetText()))
    -- the friend: as usual, synced when the recipes came, not the inventory
    EXPECT(r[6].cdText:GetText() == "30m" and r[6].nameText:GetText() == "Transmutes (2)"
           and r[6].syncText:GetText() == "|cffb3b3b32h ago|r", "the friend's row: " .. tostring(r[6].cdText:GetText())
           .. " " .. tostring(r[6].syncText:GetText()))
    EXPECT(not r[5].headText:GetText():find("synced", 1, true), "a fresh heading names its sync: " .. tostring(r[5].headText:GetText()))
    -- your own: no Synced
    EXPECT(r[2].syncText:GetText() == "" and r[2].cdText:GetText() == "1h 0m", "your row: " .. tostring(r[2].syncText:GetText()))
    -- the tooltips
    local tip = {}
    rawset(GameTooltip, "_lines", tip)
    local function tipOf(row)
        for i = #tip, 1, -1 do tip[i] = nil end
        CDP:ShowRowTip(row)
        return table.concat(tip, "\n")
    end
    local t = tipOf(r[6])
    EXPECT(t:find("Synced 2h ago.", 1, true) and t:find("Right-click to whisper or invite.", 1, true), "the friend's tooltip: " .. t)
    t = tipOf(r[4])
    EXPECT(t:find("Synced 4d ago, so these times may be out of date.", 1, true), "the old tooltip: " .. t)
    t = tipOf(r[3])
    EXPECT(t:find("Mooncloth | |cff808080Ready|r", 1, true) and t:find("Synced 4d ago, so these times may be out of date.", 1, true)
           and t:find("Right-click to whisper or invite.", 1, true), "the guildmate's heading tooltip: " .. t)
    t = tipOf(r[2])
    EXPECT(not t:find("Right-click", 1, true) and not t:find("Synced", 1, true), "your tooltip: " .. t)
    rawset(GameTooltip, "_lines", nil)

    -- the setting: 7 days, the guildmate is not old; 1 day, nor is the friend
    TSF:OpenSettings("main")
    local dd = TSF.cooldownStaleDD
    local opts = {}
    for _, o in ipairs(dd and dd.optionBtns or {}) do opts[#opts + 1] = o.value end
    EXPECT(table.concat(opts, ",") == "1 day,3 days,7 days" and dd.selectedValue == "3 days", "the setting: " .. table.concat(opts, ","))
    local function choose(v) for _, o in ipairs(dd.optionBtns) do if o.value == v then o:GetScript("OnClick")(o) end end end
    choose("7 days")
    EXPECT(S.cooldownStaleDays == 7 and r[4].cdText:GetText() == "|cff00ff00Ready|r" and r[4].nameText:GetText() == "Mooncloth"
           and not r[3].headText:GetText():find("synced", 1, true), "7 days: " .. tostring(r[4].cdText:GetText()))
    choose("1 day")
    EXPECT(S.cooldownStaleDays == 1 and r[6].cdText:GetText() == "30m", "1 day: " .. tostring(r[6].cdText:GetText()))
    choose("3 days")
    TSF:CloseSettings()
    SlashCmdList.PROFBUDDY("cooldowns"); FLUSH()

    -- Who: Friends, Guild, You and alts
    CDP.whoFilter = "Friends"; CDP:Repaint()
    EXPECT(lines() == "G:Pal Cd, R:Transmutes (2)=1800", "Friends: " .. lines())
    CDP.whoFilter = "Guild"; CDP:Repaint()
    EXPECT(lines() == "G:Gild Cd, R:Mooncloth=0", "Guild: " .. lines())
    CDP.whoFilter = "You and alts"; CDP:Repaint()
    EXPECT(lines() == "G:" .. mine .. ", R:Transmutes (1)=3600", "You and alts: " .. lines())
    -- 2.2.6 B2 favorites: the Who list and its default, the friend
    -- starred; a favorite goes after you and before everyone else
    local whoOpts = {}
    for _, o in ipairs(CDP.whoDD.optionBtns or {}) do whoOpts[#whoOpts + 1] = o.value end
    EXPECT(table.concat(whoOpts, ",") == "Everyone,You, alts and favorites,You and alts,Favorites,Friends,Guild",
           "the Who list: " .. table.concat(whoOpts, ","))
    local keepFavs = PB.db.favorites
    PB.db.favorites = { contacts = {} }
    CDP.whoFilter = "You, alts and favorites"; CDP:Repaint()
    EXPECT(lines() == "G:" .. mine .. ", R:Transmutes (1)=3600", "no favorites yet: " .. lines())
    CDP.whoFilter = "Favorites"; CDP:Repaint()
    EXPECT(#CDP.list == 0 and CDP.empty:GetText() == "No one here knows a recipe with a cooldown.", "Favorites, none: " .. lines())
    PB:SetFavorite(FRIEND, true)
    CDP:Repaint()
    EXPECT(lines() == "G:Pal Cd, R:Transmutes (2)=1800", "Favorites: " .. lines())
    CDP.whoFilter = "You, alts and favorites"; CDP:Repaint()
    EXPECT(lines() == "G:" .. mine .. ", R:Transmutes (1)=3600, G:Pal Cd, R:Transmutes (2)=1800", "You, alts and favorites: " .. lines())
    CDP.whoFilter = "Everyone"; CDP:Repaint()
    EXPECT(lines() == "G:" .. mine .. ", R:Transmutes (1)=3600, G:Pal Cd, R:Transmutes (2)=1800, G:Gild Cd, R:Mooncloth=0",
           "the favorite before the sooner guildmate: " .. lines())
    -- by name too: Pal Cd before Gild Cd
    CDP.headerBtns.who:GetScript("OnClick")(CDP.headerBtns.who)
    EXPECT(lines() == "G:" .. mine .. ", R:Transmutes (1)=3600, G:Pal Cd, R:Transmutes (2)=1800, G:Gild Cd, R:Mooncloth=0",
           "the favorite first by name: " .. lines())
    CDP.headerBtns.cooldown:GetScript("OnClick")(CDP.headerBtns.cooldown)
    -- the guildmate starred too: both favorites, the sooner first
    PB:SetFavorite(GUILD, true); CDP:Repaint()
    EXPECT(lines() == "G:" .. mine .. ", R:Transmutes (1)=3600, G:Gild Cd, R:Mooncloth=0, G:Pal Cd, R:Transmutes (2)=1800",
           "two favorites: " .. lines())
    -- an alt (2.2.6 B4, m4ru): right after you, before the favorites, even
    -- with a later cooldown, by time and by name both ways
    local ALT = "Alt Cd-" .. realm
    chars[ALT] = { class = "WARRIOR", faction = chars[me].faction, professions = { Alchemy = { recipes = {
        ["Transmute: Arcanite"] = { isKnown = true, spellID = 17187, cooldownReadyAt = now + 7200 } } } } }
    CDP:Refresh()
    local withAlt = "G:" .. mine .. ", R:Transmutes (1)=3600, G:Alt Cd, R:Transmutes (1)=7200, G:Gild Cd, R:Mooncloth=0, G:Pal Cd, R:Transmutes (2)=1800"
    EXPECT(lines() == withAlt, "the alt after you: " .. lines())
    CDP.headerBtns.who:GetScript("OnClick")(CDP.headerBtns.who)
    EXPECT(lines() == withAlt, "the alt after you by name: " .. lines())
    CDP.headerBtns.who:GetScript("OnClick")(CDP.headerBtns.who)
    EXPECT(lines() == "G:" .. mine .. ", R:Transmutes (1)=3600, G:Alt Cd, R:Transmutes (1)=7200, G:Pal Cd, R:Transmutes (2)=1800, G:Gild Cd, R:Mooncloth=0",
           "the alt after you by name, Z to A: " .. lines())
    CDP.headerBtns.cooldown:GetScript("OnClick")(CDP.headerBtns.cooldown)
    chars[ALT] = nil
    CDP:Refresh()
    -- the heading's star (2.2.6 B3): on a friend's or guildmate's heading
    -- only, dim until starred; a click stars them without collapsing
    PB.db.favorites = { contacts = {} }
    for _, row in ipairs(r) do rawset(row.favBtn.icon, "SetAlpha", function(t, a) rawset(t, "_a", a) end) end
    CDP.whoFilter = "Everyone"; CDP:Repaint()
    local function headRow(k)
        for _, row in ipairs(r) do
            if row:IsShown() and row._line and row._line.group and PB:SameKey(row._line.group.key, k) then return row end
        end
    end
    EXPECT(not headRow(me).favBtn:IsShown(), "a star on your own heading")
    local pal = headRow(FRIEND)
    EXPECT(pal.favBtn:IsShown() and rawget(pal.favBtn.icon, "_a") == 0.28 and headRow(GUILD).favBtn:IsShown(),
           "the friend's and guildmate's stars")
    -- an empty row hides whole, star and all, so only the rows on screen
    for _, row in ipairs(r) do
        if row:IsShown() and row._line and row._line.entry then EXPECT(not row.favBtn:IsShown(), "a star on a recipe row") end
    end
    pal.favBtn:GetScript("OnClick")(pal.favBtn)
    EXPECT(PB:IsFavorite(FRIEND) and lines() == "G:" .. mine .. ", R:Transmutes (1)=3600, G:Pal Cd, R:Transmutes (2)=1800, G:Gild Cd, R:Mooncloth=0",
           "the star clicked: " .. lines())
    pal = headRow(FRIEND)
    EXPECT(rawget(pal.favBtn.icon, "_a") == 1 and not CDP:IsCollapsed(FRIEND, "friend"), "the starred heading")
    pal.favBtn:GetScript("OnClick")(pal.favBtn)
    EXPECT(not PB:IsFavorite(FRIEND) and lines() == want, "the star clicked off: " .. lines())
    PB.db.favorites = keepFavs
    CDP.whoFilter = "Everyone"; CDP:Repaint()
    -- the Synced heading sorts the rows; your own come last either way
    CDP.headerBtns.synced:GetScript("OnClick")(CDP.headerBtns.synced)
    EXPECT(CDP.headerBtns.synced.label:GetText() == "Synced ^" and CDP:SortValue(CDP.list[6].entry, "synced") == 7200
           and CDP:SortValue(CDP.list[2].entry, "synced") == nil, "the Synced sort")
    CDP.headerBtns.cooldown:GetScript("OnClick")(CDP.headerBtns.cooldown)
    EXPECT(lines() == want, "back to Cooldown: " .. lines())

    -- right-click: the Guild tab's menu, Whisper to the whisper name
    local told = {}
    ChatFrameUtil.SendTell = function(name) told[#told + 1] = name end
    C_FriendList = nil
    r[6]:GetScript("OnClick")(r[6], "RightButton")
    local m = GP._memberMenu
    EXPECT(m and m:IsShown() and rawget(m.title, "_text") == "Pal Cd", "the friend's menu: " .. tostring(m and rawget(m.title, "_text")))
    EXPECT(m.buttons[1]:IsEnabled() and m.buttons[2]:IsEnabled(), "the friend's menu greyed with no friends list")
    m.buttons[1]:GetScript("OnClick")(m.buttons[1])
    EXPECT(told[1] == Comm:WhisperName(FRIEND) and told[1] == "Pal Cd", "Whisper: " .. tostring(told[1]))
    -- the friends list says offline: greyed
    C_FriendList = { GetFriendInfo = function(n) if n == "Pal Cd" then return { connected = false } end end }
    r[5]:GetScript("OnClick")(r[5], "RightButton")
    EXPECT(m:IsShown() and not m.buttons[1]:IsEnabled() and not m.buttons[2]:IsEnabled(), "an offline friend's menu not greyed")
    m:Hide()
    C_FriendList = { GetFriendInfo = function(n) if n == "Pal Cd" then return { connected = true } end end }
    r[5]:GetScript("OnClick")(r[5], "RightButton")
    EXPECT(m:IsShown() and m.buttons[1]:IsEnabled(), "an online friend's menu greyed")
    m:Hide()
    -- the guild roster says the guildmate is offline: greyed
    r[4]:GetScript("OnClick")(r[4], "RightButton")
    EXPECT(m:IsShown() and rawget(m.title, "_text") == "Gild Cd" and not m.buttons[1]:IsEnabled(), "an offline guildmate's menu")
    m:Hide()
    -- your own rows: no menu, and a right-click opens no recipe
    local keepOpen, opened = TSF.OpenRecipeFor, nil
    TSF.OpenRecipeFor = function(_, ...) opened = { ... } end
    r[1]:GetScript("OnClick")(r[1], "RightButton")
    r[2]:GetScript("OnClick")(r[2], "RightButton")
    EXPECT(not m:IsShown() and opened == nil, "your own row opened a menu or a recipe")
    -- a left click on a friend's row opens their recipe
    r[6]:GetScript("OnClick")(r[6], "LeftButton")
    EXPECT(opened and opened[1] == FRIEND and opened[2] == "Alchemy" and opened[3] == "Transmute: Air to Fire" and opened[4] == false,
           "the friend's row opened " .. tostring(opened and opened[3]))
    TSF.OpenRecipeFor = keepOpen
    EXPECT(cs[PB:NormKey(FRIEND)] == false and cs[PB:NormKey(GUILD)] == false and cs[PB:NormKey(me)] == false,
           "a right-click collapsed a group")

    -- a sync landing: the record and its recipesSync, and the open tab repaints
    local AS = LibStub("AceSerializer-3.0")
    local keepSend = Comm.SendWhisper
    Comm.SendWhisper = function() end
    now = now + 600
    Comm:OnMessageReceived("PBuddy", AS:Serialize({ _type = "SYNC_DATA", _commrev = 12, class = "PALADIN", level = 60,
        faction = chars[me].faction or "Horde", partial = true,
        professions = { Alchemy = { skillLevel = 300, maxSkill = 300, recipeNames = { "Transmute: Arcanite" },
                                    recipeSpells = { 17187 }, recipeCooldowns = { now + 900 } } } }), "WHISPER", FRIEND)
    FLUSH()
    Comm.SendWhisper = keepSend
    EXPECT(chars[FRIEND] and chars[FRIEND].recipesSync == now, "the sync kept no recipesSync")
    local got
    for _, l in ipairs(CDP.list) do
        if l.entry and l.entry.key == FRIEND then got = l.entry end
    end
    EXPECT(got and got.label == "Transmutes (1)" and got.left == 900 and got.age == 0, "the tab after the sync: " .. lines())
    EXPECT(r[6].syncText:GetText() == "|cffb3b3b3Just now|r", "Synced after the sync: " .. tostring(r[6].syncText:GetText()))
    rawset(GameTooltip, "_lines", tip)
    t = tipOf(r[6])
    EXPECT(t:find("Synced just now.", 1, true), "the tooltip after the sync: " .. t)

    -- WhisperName: Forever never sends a realm
    EXPECT(Comm:WhisperName("Bob Stone-" .. realm) == "Bob Stone" and Comm:WhisperName("Bob Stone-Elsewhere") == "Bob Stone",
           "WhisperName on Forever")

    UI:Hide(); FLUSH()
    time = keepTime
    Comm.IsGuildMember, Comm.GuildOnline = keepIsGuild, keepGuildOn
    C_FriendList, ChatFrameUtil.SendTell = keepFL, keepTell
    for k in pairs(chars) do if keepChars[k] == nil then chars[k] = nil end end
    chars[me].professions.Alchemy, chars[me].professions.Tailoring = keepAlch, keepTail
    PB.db.contacts, PB.db.cooldownsCollapsed = keepContacts, nil
end)()
print("  PASS F134 2.2.6 Cooldowns tab B: friends' and guildmates' cooldowns, a stranger's not; Synced from the recipes' own sync time (lastSync before 2.2.6); gray rows, heading and tooltip line past the old-data setting (1, 3 or 7 days, 3 by default); Who filters and the Synced sort; right-click Whisper and Invite, greyed when the roster or friends list says offline, none on your own rows; a sync landing repaints the tab; B2: friends and guildmates start collapsed, Collapse all and Expand all saved, the Who list with You, alts and favorites and Favorites, a favorite after you and before everyone else by time and by name; B3: the star on a friend's or guildmate's heading; B4: an alt right after you and before the favorites by time and by name both ways, the Collapse all tooltip following its label after a click and gone once the mouse leaves")

-- F135 (2.2.7 C): the Salt Shaker. An item cooldown, read with
-- C_Container.GetItemCooldown while the Shaker is in your bags (on
-- BAG_UPDATE_COOLDOWN and the bag scan), started on its use (spell 19566),
-- kept while it sits in the bank; a row for you and your alts only, under
-- Leatherworking, Unknown until PB has read it, and no click.
;(function()
    local PB = ProfBuddy
    local CDP, UI, TSF, SC = PB.CooldownsPanel, PB.UI, PB.TradeSkillFrame, PB.Scanner
    local me = PB:PlayerKey()
    local realm = me:match("%-(.*)$")
    local ALT, FRIEND = "Shalt-" .. realm, "Shfriend Cd-" .. realm
    local chars = PB.db.characters
    local keepChars = {}
    for k, v in pairs(chars) do keepChars[k] = v end
    local keepContacts, keepTime, keepGetTime = PB.db.contacts, time, GetTime
    local keepProfs, keepInv = chars[me].professions, chars[me].inventory
    local keepSecret = rawget(_G, "issecretvalue")
    local now, clock = 2000000, 5000
    time = function() return now end
    GetTime = function() return clock end
    ITEM_COOLDOWN = {}
    -- you: Leatherworking, no recipe with a cooldown, no Shaker yet
    chars[me].professions = { Leatherworking = { recipes = { ["Light Armor Kit"] = { spellID = 2152 } } } }
    chars[me].inventory = { bags = {}, bank = {}, bankScanned = true }
    chars[me].saltShakerReadyAt = nil
    PB.db.contacts = {}
    PB.db.cooldownsCollapsed = nil
    EXPECT(SC.SHAKER_ITEM == 15846 and SC.SHAKER_SPELL == 19566 and SC.SHAKER_SECONDS == 71 * 3600, "the Shaker's IDs")
    EXPECT(REGISTERED["BAG_UPDATE_COOLDOWN"], "BAG_UPDATE_COOLDOWN is not registered")

    SlashCmdList.PROFBUDDY("cooldowns"); FLUSH()
    CDP.whoFilter, CDP.showFilter, CDP.sortKey, CDP.sortAsc = "Everyone", "All", "cooldown", true
    CDP:Refresh()
    local function lines()
        local out = {}
        for _, l in ipairs(CDP.list) do
            out[#out + 1] = l.group and ("G:" .. PB:ShortName(l.group.key))
                or ("R:" .. l.entry.label .. "=" .. (l.entry.unknown and "?" or l.entry.left))
        end
        return table.concat(out, ", ")
    end
    local mine = PB:ShortName(me)
    local r = CDP.rows
    local tip = {}
    local function tipOf(row)
        for i = #tip, 1, -1 do tip[i] = nil end
        rawset(GameTooltip, "_lines", tip)
        CDP:ShowRowTip(row)
        rawset(GameTooltip, "_lines", nil)
        return table.concat(tip, "\n")
    end

    -- no Shaker: no read, no row
    FIRE("BAG_UPDATE_COOLDOWN")
    EXPECT(chars[me].saltShakerReadyAt == nil and lines() == "", "no Shaker: " .. lines())

    -- the bag scan finds one and reads it: ready, a row under Leatherworking,
    -- the tab repainting on its own
    -- (the fixture's backpack, forever_tradeskill.lua)
    BAGS[0][2] = { id = 15846, count = 1 }
    SC:ScanInventory()
    EXPECT(chars[me].inventory.bags[15846] == 1 and chars[me].saltShakerReadyAt == 0, "the bag scan's read: " .. tostring(chars[me].saltShakerReadyAt))
    EXPECT(lines() == "G:" .. mine .. ", R:Salt Shaker=0", "your Shaker, ready: " .. lines())
    EXPECT(r[2].cdText:GetText() == "|cff00ff00Ready|r" and r[2].profText:GetText() == "Leatherworking" and r[2].whoText:GetText() == mine,
           "the row: " .. tostring(r[2].cdText:GetText()) .. " " .. tostring(r[2].profText:GetText()))
    EXPECT(r[1].headText:GetText():find("1 ready", 1, true), "your heading: " .. tostring(r[1].headText:GetText()))
    local t = tipOf(r[2])
    EXPECT(t:find("Leatherworking", 1, true) and t:find("Ready", 1, true)
           and not t:find("Click to open", 1, true), "the ready tooltip: " .. t)

    -- the game's cooldown: 1 hour into its 71, read on BAG_UPDATE_COOLDOWN
    ITEM_COOLDOWN[15846] = { clock - 3600, 255600 }
    FIRE("BAG_UPDATE_COOLDOWN")
    EXPECT(chars[me].saltShakerReadyAt == now + 252000, "70 hours left: " .. tostring(chars[me].saltShakerReadyAt))
    EXPECT(lines() == "G:" .. mine .. ", R:Salt Shaker=252000" and r[2].cdText:GetText() == "2d 22h",
           "the tab after the read: " .. lines() .. " " .. tostring(r[2].cdText:GetText()))
    t = tipOf(r[2])
    EXPECT(t:find("Ready in 2d 22h | ", 1, true) and not t:find("Click to open", 1, true), "the running tooltip: " .. t)
    -- a read a second off is the same end
    ITEM_COOLDOWN[15846] = { clock - 3601, 255600 }
    EXPECT(SC:ReadSaltShaker() == false and chars[me].saltShakerReadyAt == now + 252000, "a second off changed it")
    -- a start past the game's clock (a use before the computer restarted)
    ITEM_COOLDOWN[15846] = { clock - 7200 + 2 ^ 32 / 1000, 255600 }
    FIRE("BAG_UPDATE_COOLDOWN")
    EXPECT(chars[me].saltShakerReadyAt == now + 248400, "the wrapped start: " .. tostring(chars[me].saltShakerReadyAt - now))
    -- the 1.5 s global cooldown is not the Shaker's: ready
    ITEM_COOLDOWN[15846] = { clock, 1.5 }
    FIRE("BAG_UPDATE_COOLDOWN")
    EXPECT(chars[me].saltShakerReadyAt == 0, "the global cooldown: " .. tostring(chars[me].saltShakerReadyAt))
    -- a secret value is not read
    -- (a number standing in for one, so a read would count it)
    local SECRET = clock - 100
    issecretvalue = function(v) return v == SECRET end
    ITEM_COOLDOWN[15846] = { SECRET, 255600 }
    EXPECT(SC:ReadSaltShaker() == false and chars[me].saltShakerReadyAt == 0, "a secret value was read")
    issecretvalue = keepSecret
    ITEM_COOLDOWN[15846] = nil

    -- the use: 71 hours from now, before the game's read; a cast of
    -- something else does not touch it
    FIRE("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-1", 19566)
    EXPECT(chars[me].saltShakerReadyAt == now + 255600 and lines() == "G:" .. mine .. ", R:Salt Shaker=255600",
           "after the use: " .. lines())
    FIRE("UNIT_SPELLCAST_SUCCEEDED", "party1", "Cast-2", 19566)
    FIRE("UNIT_SPELLCAST_SUCCEEDED", "player", "Cast-3", 2152)
    EXPECT(chars[me].saltShakerReadyAt == now + 255600, "another cast changed it")

    -- a click does not open anything
    local keepOpen, opened = TSF.OpenRecipeFor, nil
    TSF.OpenRecipeFor = function() opened = true end
    r[2]:GetScript("OnClick")(r[2], "LeftButton")
    EXPECT(not opened, "a Shaker click opened a recipe")
    TSF.OpenRecipeFor = keepOpen

    -- in the bank: the game says nothing now, the time saved stands
    BAGS[0][2] = nil
    SC:ScanInventory()
    EXPECT(chars[me].inventory.bags[15846] == nil and chars[me].saltShakerReadyAt == now + 255600, "out of the bags")
    chars[me].inventory.bank[15846] = 1
    ITEM_COOLDOWN[15846] = { 0, 0 }
    FIRE("BAG_UPDATE_COOLDOWN")
    CDP:Refresh()
    EXPECT(chars[me].saltShakerReadyAt == now + 255600 and lines() == "G:" .. mine .. ", R:Salt Shaker=255600",
           "in the bank: " .. lines())
    -- never read, in the bank: Unknown, gray, with how to read it
    chars[me].saltShakerReadyAt = nil; CDP:Refresh()
    EXPECT(lines() == "G:" .. mine .. ", R:Salt Shaker=?" and r[2].cdText:GetText() == "|cff808080Unknown|r",
           "unknown: " .. lines() .. " " .. tostring(r[2].cdText:GetText()))
    EXPECT(not r[1].headText:GetText():find("ready", 1, true) and not r[1].headText:GetText():find("next in", 1, true),
           "the unknown heading: " .. tostring(r[1].headText:GetText()))
    t = tipOf(r[2])
    EXPECT(t:find("Put the Salt Shaker in your bags so ProfessionBuddy can read its cooldown.", 1, true), "your unknown tooltip: " .. t)
    -- gone from the bags and bank: no row
    chars[me].inventory.bank[15846] = nil; CDP:Refresh()
    EXPECT(lines() == "", "no Shaker left: " .. lines())

    -- an alt with a Transmute and a Shaker in its bank: its own group, the
    -- Shaker as of its last login; never read, Unknown sorts last
    chars[ALT] = { class = "MAGE", inventory = { bags = {}, bank = { [15846] = 1 } }, saltShakerReadyAt = now + 600,
        professions = { Alchemy = { recipes = { ["Transmute: Arcanite"] = { spellID = 17187, cooldownReadyAt = now + 3600 } } } } }
    CDP:Refresh()
    EXPECT(lines() == "G:Shalt, R:Salt Shaker=600, R:Transmutes (1)=3600", "the alt: " .. lines())
    EXPECT(r[2].cdText:GetText() == "10m" and r[2].whoText:GetText() == "Shalt", "the alt's row: " .. tostring(r[2].cdText:GetText()))
    chars[ALT].saltShakerReadyAt = nil; CDP:Refresh()
    EXPECT(lines() == "G:Shalt, R:Transmutes (1)=3600, R:Salt Shaker=?", "the alt's unknown: " .. lines())
    EXPECT(r[1].headText:GetText():find("next in 1h 0m", 1, true), "the alt's heading: " .. tostring(r[1].headText:GetText()))
    t = tipOf(r[3])
    EXPECT(t:find("Log in on this character with the Salt Shaker in its bags so ProfessionBuddy can read its cooldown.", 1, true),
           "the alt's unknown tooltip: " .. t)
    t = tipOf(r[1])
    EXPECT(t:find("Salt Shaker | |cff808080Unknown|r", 1, true), "the alt's heading tooltip: " .. t)
    -- Show: Unknown lists only the unknown Shaker, On cooldown leaves it out
    -- (2.2.7: before the dropdown, unticking Show ready kept it)
    CDP.showFilter = "Unknown"; CDP:Repaint()
    EXPECT(lines() == "G:Shalt, R:Salt Shaker=?", "Show Unknown: " .. lines())
    CDP.showFilter = "On cooldown"; CDP:Repaint()
    EXPECT(lines() == "G:Shalt, R:Transmutes (1)=3600", "Show On cooldown: " .. lines())
    CDP.showFilter = "All"; CDP:Repaint()

    -- a friend's record with a Shaker and a time: no row (not sent, and
    -- not theirs to show)
    chars[FRIEND] = { isRemote = true, class = "PALADIN", recipesSync = now, lastSync = now,
        inventory = { bags = { [15846] = 1 }, bank = {} }, saltShakerReadyAt = now + 600,
        professions = { Leatherworking = { recipes = { ["Light Armor Kit"] = { isKnown = true, spellID = 2152 } } } } }
    PB.db.contacts = { [FRIEND] = { trusted = true, autoSync = false, lastSync = now } }
    CDP:Refresh()
    EXPECT(lines() == "G:Shalt, R:Transmutes (1)=3600, R:Salt Shaker=?", "a friend's Shaker: " .. lines())

    UI:Hide(); FLUSH()
    time, GetTime = keepTime, keepGetTime
    ITEM_COOLDOWN = nil
    BAGS[0][2] = nil
    for k in pairs(chars) do if keepChars[k] == nil then chars[k] = nil end end
    chars[me].professions, chars[me].inventory, chars[me].saltShakerReadyAt = keepProfs, keepInv, nil
    PB.db.contacts, PB.db.cooldownsCollapsed = keepContacts, nil
end)()
print("  PASS F135 2.2.7 Salt Shaker: read with C_Container.GetItemCooldown while in your bags, on BAG_UPDATE_COOLDOWN and the bag scan; 70 hours left as 2d 22h, a second off no change, a start past the clock wrapped back, the global cooldown and a secret value not read as its own; its use starts 71 hours and another cast does not; in the bank the time saved stands; Unknown when never read, gray, sorted last, outside the heading's count, with how to read it; your alts' Shakers in their group, a friend's never; no click")

-- F136 (2.2.7 D): the Cooldowns tab's Show menu (All, Ready, On cooldown,
-- Unknown; each but All its own rows), the empty line for each, Export to
-- calendar (the running rows listed, collapsed ones included, as .ics;
-- greyed with Ready or Unknown or nothing running, its tooltip saying
-- why), and F: 300, Forever's top skill, where a profession's max is
-- missing (Character tab tooltip, the profession window's skill bar, a
-- friend's HELLO and our own).
;(function()
    local PB = ProfBuddy
    local CDP, UI, TSF, CP, Comm = PB.CooldownsPanel, PB.UI, PB.TradeSkillFrame, PB.CharacterPanel, PB.Comm
    local me = PB:PlayerKey()
    local realm = me:match("%-(.*)$")
    local ALT = "Calt-" .. realm
    local chars = PB.db.characters
    local keepChars = {}
    for k, v in pairs(chars) do keepChars[k] = v end
    local keepContacts, keepTime = PB.db.contacts, time
    local keepProfs, keepInv, keepShaker = chars[me].professions, chars[me].inventory, chars[me].saltShakerReadyAt
    local now = 1700000000
    time = function() return now end
    -- you: two transmutes on the shared timer running, Iron to Gold ready,
    -- a Salt Shaker never read; an alt with Mooncloth running
    chars[me].professions = {
        Alchemy = { recipes = {
            ["Transmute: Arcanite"] = { spellID = 17187, cooldownReadyAt = now + 3600 },
            ["Transmute: Air to Fire"] = { spellID = 17559, cooldownReadyAt = now + 3600 },
            ["Transmute: Iron to Gold"] = { spellID = 11479 } } },
        Leatherworking = { recipes = { ["Light Armor Kit"] = { spellID = 2152 } } } }
    chars[me].inventory = { bags = { [15846] = 1 }, bank = {}, bankScanned = true }
    chars[me].saltShakerReadyAt = nil
    chars[ALT] = { class = "MAGE", professions = { Tailoring = { recipes = {
        ["Mooncloth"] = { spellID = 18560, cooldownReadyAt = now + 2 * 86400 } } } } }
    PB.db.contacts = {}
    PB.db.cooldownsCollapsed = nil

    SlashCmdList.PROFBUDDY("cooldowns"); FLUSH()
    -- the menu: four choices, All to start (a new session's default)
    local opts = {}
    for _, b in ipairs(CDP.showDD.optionBtns) do if b:IsShown() then opts[#opts + 1] = b.value end end
    EXPECT(table.concat(opts, ",") == "All,Ready,On cooldown,Unknown", "the Show choices: " .. table.concat(opts, ","))
    EXPECT(CDP.showDD.btnText:GetText() == "Show: All", "the Show label: " .. tostring(CDP.showDD.btnText:GetText()))
    CDP.whoFilter, CDP.sortKey, CDP.sortAsc = "Everyone", "cooldown", true
    CDP:Refresh()
    local mine = PB:ShortName(me)
    local function lines()
        local out = {}
        for _, l in ipairs(CDP.list) do
            out[#out + 1] = l.group and ("G:" .. PB:ShortName(l.group.key))
                or ("R:" .. l.entry.label .. "=" .. (l.entry.unknown and "?" or l.entry.left))
        end
        return table.concat(out, ", ")
    end
    local function pickShow(v)
        for _, b in ipairs(CDP.showDD.optionBtns) do
            if b.value == v then b:GetScript("OnClick")(b); return end
        end
        error("no Show option " .. v)
    end
    local tip = {}
    local function tipOf(f)
        for i = #tip, 1, -1 do tip[i] = nil end
        rawset(GameTooltip, "_lines", tip)
        f:GetScript("OnEnter")(f)
        rawset(GameTooltip, "_lines", nil)
        return table.concat(tip, "\n")
    end
    local cal = CDP.calBtn
    local all = "G:" .. mine .. ", R:Transmute: Iron to Gold=0, R:Transmutes (2)=3600, R:Salt Shaker=?, G:Calt, R:Mooncloth=" .. 2 * 86400
    pickShow("All")
    EXPECT(lines() == all, "Show All: " .. lines())
    EXPECT(cal:IsEnabled() and cal:GetText() == "Export to calendar", "the calendar button with All")
    EXPECT(tipOf(cal):find("a 15 minute event when each one is ready", 1, true), "the calendar tooltip: " .. tipOf(cal))
    pickShow("Ready")
    EXPECT(CDP.showFilter == "Ready" and CDP.showDD.btnText:GetText() == "Show: Ready", "picking Ready")
    EXPECT(lines() == "G:" .. mine .. ", R:Transmute: Iron to Gold=0", "Show Ready: " .. lines())
    EXPECT(not cal:IsEnabled() and tipOf(cal):find("Ready cooldowns have no time left to put in a calendar. Pick All or On cooldown under Show.", 1, true),
           "the calendar button with Ready: " .. tipOf(cal))
    pickShow("On cooldown")
    EXPECT(lines() == "G:" .. mine .. ", R:Transmutes (2)=3600, G:Calt, R:Mooncloth=" .. 2 * 86400, "Show On cooldown: " .. lines())
    EXPECT(cal:IsEnabled(), "the calendar button with On cooldown")
    pickShow("Unknown")
    EXPECT(lines() == "G:" .. mine .. ", R:Salt Shaker=?", "Show Unknown: " .. lines())
    EXPECT(not cal:IsEnabled() and tipOf(cal):find("An unknown cooldown has no time to put in a calendar. Pick All or On cooldown under Show.", 1, true),
           "the calendar button with Unknown: " .. tipOf(cal))
    -- a click on the greyed button opens nothing
    local keepBox, box = PB.ShowCopyBox, nil
    PB.ShowCopyBox = function(_, title, instr, text) box = { title = title, instr = instr, text = text } end
    cal:GetScript("OnClick")(cal)
    EXPECT(box == nil, "the greyed button opened the copy box")
    -- a tooltip up on the button follows the Show choice
    rawset(GameTooltip, "_lines", tip)
    for i = #tip, 1, -1 do tip[i] = nil end
    cal:GetScript("OnEnter")(cal)
    local keepOwned = GameTooltip.IsOwned
    GameTooltip.IsOwned = function(_, f) return f == cal end
    for i = #tip, 1, -1 do tip[i] = nil end
    pickShow("Ready")
    GameTooltip.IsOwned = keepOwned
    rawset(GameTooltip, "_lines", nil)
    EXPECT(table.concat(tip, "\n"):find("Ready cooldowns have no time left", 1, true), "the open tooltip after picking Ready: " .. table.concat(tip, "\n"))

    -- the empty line for each choice
    local keepIron = chars[me].professions.Alchemy.recipes["Transmute: Iron to Gold"]
    chars[me].professions.Alchemy.recipes["Transmute: Iron to Gold"] = nil
    CDP:Refresh()
    EXPECT(#CDP.list == 0 and CDP.empty:IsShown() and CDP.empty:GetText() == "Nothing here is ready yet. Pick On cooldown or All under Show to list them.",
           "Ready, none ready: " .. tostring(CDP.empty:GetText()))
    chars[me].professions.Alchemy.recipes["Transmute: Iron to Gold"] = keepIron
    chars[me].saltShakerReadyAt = now + 600
    pickShow("Unknown"); CDP:Refresh()
    EXPECT(CDP.empty:IsShown() and CDP.empty:GetText() == "Nothing here is unknown. Pick All under Show to list the rest.",
           "Unknown, none unknown: " .. tostring(CDP.empty:GetText()))
    chars[me].saltShakerReadyAt = nil
    now = now + 3 * 86400
    pickShow("On cooldown"); CDP:Refresh()
    EXPECT(CDP.empty:IsShown() and CDP.empty:GetText() == "Every cooldown here is ready. Pick Ready or All under Show to list them.",
           "On cooldown, all ready: " .. tostring(CDP.empty:GetText()))
    EXPECT(not cal:IsEnabled() and tipOf(cal):find("Nothing listed now is on cooldown, so there is nothing to put in a calendar.", 1, true),
           "the calendar button with nothing running: " .. tipOf(cal))
    CDP.whoFilter = "You and alts"
    chars[me].professions.Alchemy, chars[ALT] = nil, nil
    CDP:Refresh()
    EXPECT(CDP.empty:GetText() == "Nothing here is on cooldown. Pick Unknown or All under Show to list them.",
           "On cooldown, only an unknown Shaker: " .. tostring(CDP.empty:GetText()))
    now = now - 3 * 86400
    chars[me].professions = {
        Alchemy = { recipes = {
            ["Transmute: Arcanite"] = { spellID = 17187, cooldownReadyAt = now + 3600 },
            ["Transmute: Air to Fire"] = { spellID = 17559, cooldownReadyAt = now + 3600 },
            ["Transmute: Iron to Gold"] = { spellID = 11479 } } },
        Leatherworking = { recipes = { ["Light Armor Kit"] = { spellID = 2152 } } } }
    chars[ALT] = { class = "MAGE", professions = { Tailoring = { recipes = {
        ["Mooncloth"] = { spellID = 18560, cooldownReadyAt = now + 2 * 86400 } } } } }
    CDP.whoFilter = "Everyone"

    -- the export: All, the alt collapsed; the two running rows, not the
    -- ready one or the unknown Shaker
    pickShow("All")
    CDP:SetCollapsed(ALT, true); CDP:Refresh()
    EXPECT(lines() == "G:" .. mine .. ", R:Transmute: Iron to Gold=0, R:Transmutes (2)=3600, R:Salt Shaker=?, G:Calt", "collapsed: " .. lines())
    cal:GetScript("OnClick")(cal)
    PB.ShowCopyBox = keepBox
    EXPECT(box and box.title == "ProfessionBuddy Cooldowns Calendar" and box.instr:find("cooldowns.ics", 1, true), "the copy box: " .. tostring(box and box.title))
    local ics = box.text
    for line in ics:gmatch("[^\n]+") do
        EXPECT(#line <= 75, "a calendar line past 75 bytes: " .. line)
    end
    local flat = ics:gsub("\n ", "")
    local _, nEvents = flat:gsub("BEGIN:VEVENT", "")
    EXPECT(flat:sub(1, 15) == "BEGIN:VCALENDAR" and flat:find("VERSION:2.0\n", 1, true) and flat:find("\nEND:VCALENDAR\n$")
           and nEvents == 2, "the calendar: " .. flat)
    local function utc(t) return date("!%Y%m%dT%H%M%SZ", t) end
    EXPECT(flat:find("SUMMARY:Transmutes (2) ready (" .. mine .. ")\n", 1, true)
           and flat:find("DTSTART:" .. utc(now + 3600) .. "\nDTEND:" .. utc(now + 3600 + 900) .. "\n", 1, true)
           and flat:find("DESCRIPTION:Alchemy. One shared timer for: Transmute: Air to Fire\\, Transmute: Arcanite\n", 1, true),
           "the transmutes event: " .. flat)
    EXPECT(flat:find("SUMMARY:Mooncloth ready (Calt)\n", 1, true) and flat:find("DTSTART:" .. utc(now + 2 * 86400) .. "\n", 1, true)
           and flat:find("DESCRIPTION:Tailoring\n", 1, true), "the collapsed alt's event: " .. flat)
    EXPECT(not flat:find("Iron to Gold ready", 1, true) and not flat:find("Salt Shaker", 1, true), "a ready or unknown row exported: " .. flat)
    -- the same rows later: the same UIDs; a new ready time: a new UID
    local function uids(t)
        local u = {}
        for id in t:gmatch("UID:([^\n]+)") do u[#u + 1] = id end
        table.sort(u)
        return table.concat(u, " ")
    end
    local first = uids(flat)
    now = now + 60
    CDP:Refresh()
    EXPECT(uids((CDP:CalendarText():gsub("\n ", ""))) == first and first:find("@professionbuddy", 1, true), "the UIDs a minute later: " .. first)
    chars[ALT].professions.Tailoring.recipes["Mooncloth"].cooldownReadyAt = now + 4 * 86400
    CDP:Refresh()
    EXPECT(uids((CDP:CalendarText():gsub("\n ", ""))) ~= first, "a new ready time kept its UID")
    -- folding never splits a two-byte letter
    local long = "SUMMARY:" .. string.rep("\195\169", 80)
    local folded = CDP.IcsFold(long)
    EXPECT(folded:gsub("\n ", "") == long, "the fold lost text")
    for part in (folded .. "\n"):gmatch("([^\n]*)\n") do
        local b = part:gsub("^ ", ""):byte(1)
        EXPECT(#part <= 75 and not (b and b >= 128 and b <= 191), "a folded line split a letter: " .. #part)
    end

    -- F: 300 where the max is missing
    EXPECT(PB:SkillCap() == 300, "Forever's skill cap: " .. tostring(PB:SkillCap()))
    rawset(GameTooltip, "_lines", tip)
    for i = #tip, 1, -1 do tip[i] = nil end
    CP:ShowProfessionTooltip(UIParent, me, "Leatherworking", { skillLevel = 12, recipes = {} })
    rawset(GameTooltip, "_lines", nil)
    EXPECT(table.concat(tip, "\n"):find("Skill: 12 / 300", 1, true), "the Character tab tooltip: " .. table.concat(tip, "\n"))
    UI:Hide(); FLUSH()
    chars[me].professions = { Leatherworking = { skillLevel = 12, recipes = {} } }
    TSF:OpenWithCharacter(me, "Leatherworking"); FLUSH()
    EXPECT(TSF.skillBarText:GetText():find("Leatherworking 12/300$"), "the skill bar: " .. tostring(TSF.skillBarText:GetText()))
    TSF:Hide(); FLUSH()
    local hello = Comm:BuildHelloPayload()
    EXPECT(hello.professions.Leatherworking and hello.professions.Leatherworking.maxSkill == 300,
           "our HELLO's max: " .. tostring(hello.professions.Leatherworking and hello.professions.Leatherworking.maxSkill))
    local HELLO = "Hellocap-" .. realm
    Comm:StoreLightweight(HELLO, { class = "MAGE", level = 20, professions = { Tailoring = { skillLevel = 40 } } })
    EXPECT(chars[HELLO] and chars[HELLO].professions.Tailoring.maxSkill == 300,
           "a friend's HELLO with no max: " .. tostring(chars[HELLO] and chars[HELLO].professions.Tailoring.maxSkill))

    time = keepTime
    for k in pairs(chars) do if keepChars[k] == nil then chars[k] = nil end end
    chars[me].professions, chars[me].inventory, chars[me].saltShakerReadyAt = keepProfs, keepInv, keepShaker
    PB.db.contacts, PB.db.cooldownsCollapsed = keepContacts, nil
    CDP.showFilter, CDP.whoFilter = "All", "Everyone"
end)()
print("  PASS F136 2.2.7 D: the Show menu (All, Ready, On cooldown, Unknown, All to start, each but All its own rows) and its empty lines; Export to calendar: the running rows listed, a collapsed alt's included, ready and unknown ones out, 15 minute events in UTC, escaped and folded at 75 bytes without splitting a letter, the same UIDs a minute later and a new one for a new time; greyed with Ready, Unknown or nothing running, its tooltip saying why and following the choice, a greyed click opening nothing; F: 300 where a max is missing on the Character tab tooltip, the skill bar, our HELLO and a friend's")

-- F137 (2.2.7 G): cooldown-ready alerts. The first check ever marks what is
-- ready and says nothing; a row alerts once per ready time, only for whom
-- the setting covers, the ways Alert with ticks; the first check of a
-- session sends one summary line; the pop-up waits for combat and offers
-- Open Cooldowns; Off says nothing but still marks.
;(function()
    local PB = ProfBuddy
    local CDP, TSF = PB.CooldownsPanel, PB.TradeSkillFrame
    local me = PB:PlayerKey()
    local realm = me:match("%-(.*)$")
    local ALT, FR, GM = "Galt-" .. realm, "Fren-" .. realm, "Plain-" .. realm
    local chars, s = PB.db.characters, PB.db.settings
    local keepChars = {}
    for k, v in pairs(chars) do keepChars[k] = v end
    local keepS = {}
    for _, k in ipairs({ "cooldownAlertFor", "cooldownAlertChat", "cooldownAlertSound", "cooldownAlertOnScreen",
                         "cooldownAlertSummary" }) do keepS[k] = s[k] end
    local keep = { contacts = PB.db.contacts, alerted = PB.db.cooldownAlerted, time = time,
                   profs = chars[me].professions, inv = chars[me].inventory, shaker = chars[me].saltShakerReadyAt,
                   sound = PlaySound, show = StaticPopup_Show, hide = StaticPopup_Hide, dialogs = StaticPopupDialogs,
                   icl = InCombatLockdown, rwu = rawget(_G, "RaidWarningUtil") }
    -- set as a fresh install has them (F137's check at login); COMBAT_SWEEP
    -- (F93) clicked every box since
    s.cooldownAlertFor, s.cooldownAlertChat, s.cooldownAlertSound = "alts", true, false
    s.cooldownAlertOnScreen, s.cooldownAlertSummary = "none", true
    -- a button click as the game makes it (Blizzard_StaticPopup's
    -- StaticPopup_OnClick, the same on both clients): OnButton2 only with
    -- selectCallbackByIndex, else button 2 calls OnCancel alone; true when
    -- the pop-up closes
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
    local sounds, popups, screen, hid = {}, {}, {}, 0
    PlaySound = function(id) sounds[#sounds + 1] = id end
    StaticPopupDialogs = {}
    StaticPopup_Show = function(which, text) popups[#popups + 1] = { which = which, text = text } end
    StaticPopup_Hide = function() hid = hid + 1 end
    rawset(_G, "RaidWarningUtil", { AddMessage = function(text, c) screen[#screen + 1] = text end })
    local combat = false
    InCombatLockdown = function() return combat end
    local function said()
        local out = {}
        for _, l in ipairs(PRINTS) do
            if l:find("is ready (", 1, true) or l:find("Ready while you were away", 1, true) then out[#out + 1] = l end
        end
        for i = #PRINTS, 1, -1 do PRINTS[i] = nil end
        return out
    end
    -- you: Transmutes (2) ready a while ago; an alt: Mooncloth in a minute
    -- and a Salt Shaker never read; a favorite friend: Mooncloth in two
    -- minutes; another friend: Mooncloth in two minutes
    chars[me].professions = { Alchemy = { recipes = {
        ["Transmute: Arcanite"] = { spellID = 17187, cooldownReadyAt = now - 600 },
        ["Transmute: Air to Fire"] = { spellID = 17559, cooldownReadyAt = now - 600 },
        ["Transmute: Iron to Gold"] = { spellID = 11479 } } } }
    chars[me].inventory, chars[me].saltShakerReadyAt = {}, nil
    chars[ALT] = { class = "MAGE", inventory = { bags = { [15846] = 1 }, bank = {} },
        professions = { Tailoring = { recipes = { ["Mooncloth"] = { spellID = 18560, cooldownReadyAt = now + 60 } } } } }
    chars[FR] = { isRemote = true, class = "MAGE", professions = { Tailoring = { recipes = {
        ["Mooncloth"] = { spellID = 18560, cooldownReadyAt = now + 120 } } } } }
    chars[GM] = { isRemote = true, class = "MAGE", professions = { Tailoring = { recipes = {
        ["Mooncloth"] = { spellID = 18560, cooldownReadyAt = now + 120 } } } } }
    PB.db.contacts = { [FR] = { trusted = true }, [GM] = { trusted = true } }
    PB:SetFavorite(FR, true)
    for i = #PRINTS, 1, -1 do PRINTS[i] = nil end

    -- the first check ever (an update): your ready Transmutes marked, nothing said
    PB.db.cooldownAlerted, CDP.alertsChecked = nil, nil
    CDP:CheckAlerts()
    EXPECT(#said() == 0, "the first check after updating said something")
    local seenT
    for id, at in pairs(PB.db.cooldownAlerted) do if id:find("|t", 1, true) then seenT = at end end
    EXPECT(seenT == now - 600, "the ready Transmutes not marked seen: " .. tostring(seenT))
    -- a minute on: the alt's Mooncloth, one chat line, nothing else (defaults)
    now = now + 61
    CDP:CheckAlerts()
    local l = said()
    EXPECT(#l == 1 and l[1]:find("Mooncloth is ready (Galt).", 1, true), "the alt's alert: " .. table.concat(l, " | "))
    EXPECT(#sounds == 0 and #popups == 0 and #screen == 0, "sound, pop-up or screen with only Chat line ticked")
    -- once per ready time: again, a reload's first check, nothing
    CDP:CheckAlerts()
    CDP.alertsChecked = nil
    CDP:CheckAlerts()
    EXPECT(#said() == 0, "the same ready time alerted twice")
    -- You and alts: the friends' times pass, no alert, yet marked
    now = now + 120
    CDP:CheckAlerts()
    EXPECT(#said() == 0, "a friend alerted under You and alts")
    -- a sync moves the favorite's time: under You, alts and favorites, the
    -- new time alerts (the old one stays quiet), the other friend does not
    s.cooldownAlertFor = "favs"
    chars[FR].professions.Tailoring.recipes["Mooncloth"].cooldownReadyAt = now + 30
    chars[GM].professions.Tailoring.recipes["Mooncloth"].cooldownReadyAt = now + 30
    now = now + 31
    s.cooldownAlertSound, s.cooldownAlertOnScreen = true, "message"
    CDP:CheckAlerts()
    l = said()
    EXPECT(#l == 1 and l[1]:find("Mooncloth is ready (Fren).", 1, true), "the favorite's new time: " .. table.concat(l, " | "))
    EXPECT(#sounds == 1 and sounds[1] == SOUNDKIT.READY_CHECK, "the ready check sound once")
    EXPECT(#screen == 1 and screen[1] == "Mooncloth is ready (Fren).", "the screen message: " .. tostring(screen[1]))
    EXPECT(#popups == 0, "a pop-up with On screen: Message")
    -- Everyone, two at once, On screen: Message: a chat line each, one
    -- sound, one screen line naming both, no pop-up
    s.cooldownAlertFor = "all"
    chars[ALT].professions.Tailoring.recipes["Mooncloth"].cooldownReadyAt = now + 10
    chars[GM].professions.Tailoring.recipes["Mooncloth"].cooldownReadyAt = now + 20
    now = now + 21
    sounds, screen, popups = {}, {}, {}
    CDP:CheckAlerts()
    l = said()
    EXPECT(#l == 2 and l[1]:find("Mooncloth is ready (Galt).", 1, true) and l[2]:find("Mooncloth is ready (Plain).", 1, true),
        "two at once: " .. table.concat(l, " | "))
    EXPECT(#sounds == 1 and #screen == 1 and screen[1] == "Ready: Mooncloth (Galt), Mooncloth (Plain).",
        "one sound, one screen line: " .. tostring(screen[1]))
    EXPECT(#popups == 0, "a pop-up with On screen: Message")
    -- On screen: Pop-up box, in combat: no screen line; the pop-up waits
    -- for combat to end and lists both
    s.cooldownAlertOnScreen = "popup"
    chars[ALT].professions.Tailoring.recipes["Mooncloth"].cooldownReadyAt = now + 10
    chars[GM].professions.Tailoring.recipes["Mooncloth"].cooldownReadyAt = now + 20
    now = now + 21
    combat = true
    sounds, screen, popups = {}, {}, {}
    CDP:CheckAlerts()
    said()
    EXPECT(#sounds == 1 and #screen == 0, "a screen line with On screen: Pop-up box")
    EXPECT(#popups == 0, "the pop-up showed in combat")
    combat = false
    FIRE("PLAYER_REGEN_ENABLED")
    EXPECT(#popups == 1 and popups[1].which == "PROFBUDDY_COOLDOWNS_READY"
        and popups[1].text:find("Mooncloth (Galt)\nMooncloth (Plain)", 1, true), "the pop-up after combat: "
        .. tostring(popups[1] and popups[1].text))
    local D = StaticPopupDialogs.PROFBUDDY_COOLDOWNS_READY
    EXPECT(D and D.button1 and D.button2 == "Open Cooldowns", "the pop-up's buttons")
    -- clicked as the game clicks: Okay closes it and opens nothing; Open
    -- Cooldowns closes it and opens the tab (TEST-E: it did nothing)
    for i, tab in ipairs(PB.UI.frame.tabs) do if tab.name == "shuffle" then PB.UI:SelectTab(i) end end
    EXPECT(CLICK(D, 1) and PB.UI.frame.tabs[PB.UI.activeTab].name == "shuffle", "Okay did not just close the pop-up")
    D.OnHide()
    EXPECT(CLICK(D, 2), "Open Cooldowns did not close the pop-up")
    EXPECT(PB.UI.frame:IsShown() and PB.UI.frame.tabs[PB.UI.activeTab].name == "cooldowns", "Open Cooldowns did not open the tab")
    D.OnHide()
    -- the login summary: one line for what came ready while away
    s.cooldownAlertSound, s.cooldownAlertOnScreen = false, "none"
    chars[me].professions.Alchemy.recipes["Transmute: Arcanite"].cooldownReadyAt = now + 100
    chars[ALT].professions.Tailoring.recipes["Mooncloth"].cooldownReadyAt = now + 200
    now = now + 3600
    CDP.alertsChecked = nil
    CDP:CheckAlerts()
    l = said()
    EXPECT(#l == 1 and l[1]:find("Ready while you were away: Transmutes (2) (" .. PB:ShortName(me) .. "), Mooncloth (Galt).", 1, true),
        "the login summary: " .. table.concat(l, " | "))
    -- summary off: nothing at login, still marked; Off: nothing, still marked
    s.cooldownAlertSummary = false
    chars[ALT].professions.Tailoring.recipes["Mooncloth"].cooldownReadyAt = now + 50
    now = now + 60
    CDP.alertsChecked = nil
    CDP:CheckAlerts()
    CDP:CheckAlerts()
    EXPECT(#said() == 0, "said something with the summary off")
    s.cooldownAlertFor = "off"
    chars[ALT].professions.Tailoring.recipes["Mooncloth"].cooldownReadyAt = now + 50
    now = now + 60
    CDP:CheckAlerts()
    s.cooldownAlertFor = "alts"
    CDP:CheckAlerts()
    EXPECT(#said() == 0, "Off said something, or turning it on alerted an old time")
    -- the Settings rows
    SlashCmdList.PROFBUDDY("config"); FLUSH()
    local dd = TSF.cooldownAlertForDD
    local o = {}
    for _, b in ipairs(dd.optionBtns) do if b:IsShown() then o[#o + 1] = b.value end end
    EXPECT(table.concat(o, ",") == "Off,You and alts,You, alts and favorites,Everyone", "the Alert for choices: " .. table.concat(o, ","))
    for _, b in ipairs(dd.optionBtns) do if b.value == "Everyone" then b:GetScript("OnClick")(b) end end
    EXPECT(s.cooldownAlertFor == "all", "picking Everyone: " .. tostring(s.cooldownAlertFor))
    EXPECT(TSF.cooldownAlertChatCB and TSF.cooldownAlertSoundCB and TSF.cooldownAlertSummaryCB
        and not TSF.cooldownAlertScreenCB and not TSF.cooldownAlertPopupCB, "the Alert with check boxes")
    -- the mock check box reads unticked: say ticked, then click
    local cb = TSF.cooldownAlertSoundCB
    rawset(cb, "GetChecked", function() return true end)
    cb:GetScript("OnClick")(cb)
    rawset(cb, "GetChecked", nil)
    EXPECT(s.cooldownAlertSound == true and cb.settingKey == "cooldownAlertSound", "Sound did not tick")
    -- On screen: one of Nothing, Message, Pop-up box
    local od = TSF.cooldownAlertOnScreenDD
    o = {}
    for _, b in ipairs(od.optionBtns) do if b:IsShown() then o[#o + 1] = b.value end end
    EXPECT(table.concat(o, ",") == "Nothing,Message,Pop-up box", "the On screen choices: " .. table.concat(o, ","))
    for _, b in ipairs(od.optionBtns) do if b.value == "Pop-up box" then b:GetScript("OnClick")(b) end end
    EXPECT(s.cooldownAlertOnScreen == "popup", "picking Pop-up box: " .. tostring(s.cooldownAlertOnScreen))
    for _, b in ipairs(od.optionBtns) do if b.value == "Message" then b:GetScript("OnClick")(b) end end
    EXPECT(s.cooldownAlertOnScreen == "message", "picking Message: " .. tostring(s.cooldownAlertOnScreen))
    -- a 2.2.7 test build's two boxes become the one choice; both ticked
    -- keeps the pop-up; a set choice stays
    local function mig(t) PB:MigrateAlertOnScreen(t); return t end
    local m1 = mig({ cooldownAlertScreen = true, cooldownAlertPopup = true })
    local m2 = mig({ cooldownAlertScreen = true, cooldownAlertPopup = false })
    local m3 = mig({ cooldownAlertScreen = false, cooldownAlertPopup = false })
    local m4 = mig({ cooldownAlertOnScreen = "message", cooldownAlertPopup = true })
    local m5 = mig({})
    EXPECT(m1.cooldownAlertOnScreen == "popup" and m2.cooldownAlertOnScreen == "message"
        and m3.cooldownAlertOnScreen == "none" and m4.cooldownAlertOnScreen == "message" and m5.cooldownAlertOnScreen == nil
        and m1.cooldownAlertPopup == nil and m1.cooldownAlertScreen == nil and m4.cooldownAlertPopup == nil,
        "the old boxes' move to On screen")

    time, PlaySound, StaticPopup_Show, StaticPopup_Hide, StaticPopupDialogs, InCombatLockdown =
        keep.time, keep.sound, keep.show, keep.hide, keep.dialogs, keep.icl
    rawset(_G, "RaidWarningUtil", keep.rwu)
    for k in pairs(chars) do if keepChars[k] == nil then chars[k] = nil end end
    chars[me].professions, chars[me].inventory, chars[me].saltShakerReadyAt = keep.profs, keep.inv, keep.shaker
    PB:SetFavorite(FR, false)
    PB.db.contacts, PB.db.cooldownAlerted = keep.contacts, keep.alerted
    for k, v in pairs(keepS) do s[k] = v end
    CDP.popupLines, CDP.popupWaiting = nil, nil
end)()
print("  PASS F137 2.2.7 G: cooldown-ready alerts: the first check after updating marks and says nothing; a row alerts once per ready time, a reload or second check repeating nothing; You and alts leaves friends out, You, alts and favorites adds a starred friend's new time only, Everyone adds a guildmate; a chat line each, one ready check sound, and On screen's one choice: a screen line, or a pop-up that waits for combat to end, whose Okay closes it and whose Open Cooldowns opens the tab, clicked as the game clicks; the login summary in one line, none with it off; Off says nothing and turning it on alerts no old time; the Settings dropdowns and check boxes; a test build's two boxes move to On screen")

-- F138 2.2.7 H2 (m4ru 12-09/10): writs are one-time per character since
-- Forever's 12-08 hotfix, so each character saves the writs it turned in
-- (writsDone) at login and on a turn-in, and a writ's tooltip names your
-- other characters that have not turned it in, and those not seen since
-- the update. Friends and guildmates are never listed; an opposite-faction
-- alt follows Show opposite faction alts; writsDone is never sent
local function F138()
    local PB = ProfBuddy
    local SP, CV, UI, S = PB.ShufflePanel, PB.CratesView, PB.UI, PB.db.settings
    local keepW, keepWr, keepWB, keepWU = PB.Waylaid, PB.Writs, PB.WaylaidBundles, PB.WaylaidUnopened
    local keepQL, keepX = rawget(_G, "C_QuestLog"), S.showCrossFactionAlts
    local keepAuc, keepAucOn, keepShow = Auctionator, S.priceAuctionator, S.showPrices
    local chars, me = PB.db.characters, PB:PlayerKey()
    local keepChars = {}
    for k, v in pairs(chars) do keepChars[k] = v end
    local keepMine = chars[me].writsDone
    for k in pairs(chars) do if k ~= me then chars[k] = nil end end
    PB.WaylaidBundles, PB.WaylaidUnopened = nil, nil
    PB.Waylaid = { [900001] = { 2318, 14, 94000, "Light Leather" } }
    PB.Writs = { [900002] = { 2304, 1, 94000, "Light Armor Kit" }, [900005] = { 765, 1, 94001, "Silverleaf" } }
    S.priceAuctionator, S.showPrices = true, true
    Auctionator = { API = { v1 = {
        GetAuctionPriceByItemID = function(_, id) return ({ [2318] = 50, [2304] = 200, [765] = 10 })[id] end,
        GetAuctionAgeByItemID = function() return 0 end } } }
    PB.Prices:ResetListCache()
    local done = {}
    C_QuestLog = { IsQuestFlaggedCompleted = function(q) return done[q] == true end }
    local mine = UnitFactionGroup("player")
    local other = mine == "Horde" and "Alliance" or "Horde"
    local A, B, C, X, FR = "Bee Alt-Realm", "Aay Alt-Realm", "Cee Alt-Realm", "Ex Alt-Realm", "Fren Pal-Realm"
    chars[A] = { class = "MAGE", faction = mine, writsDone = {} }
    chars[B] = { class = "MAGE", faction = mine, writsDone = { [900002] = true } }
    chars[C] = { class = "MAGE", faction = mine }                          -- not seen since 2.2.7
    chars[X] = { class = "MAGE", faction = other, writsDone = {} }
    chars[FR] = { isRemote = true, class = "MAGE", faction = mine, writsDone = {} }
    S.showCrossFactionAlts = false

    -- login saves this character's own: the flagged writ only, never a crate
    chars[me].writsDone = nil
    done[94000] = true
    FIRE("PLAYER_ENTERING_WORLD", false, false)
    local wd = chars[me].writsDone
    EXPECT(type(wd) == "table" and wd[900002] == true and not wd[900005] and not wd[900001], "login save wrong")
    -- a turn-in saves at once from the event's quest ID, flag set or not
    FIRE("QUEST_TURNED_IN", 94001, 0, 0)
    EXPECT(chars[me].writsDone[900005] == true and chars[me].writsDone[900002] == true, "turn-in save wrong")
    -- nothing flagged: an empty list, not nil (known, none done)
    done = {}
    FIRE("PLAYER_ENTERING_WORLD", false, false)
    EXPECT(type(chars[me].writsDone) == "table" and next(chars[me].writsDone) == nil, "empty save wrong")

    -- the lists: you, friends and the other faction left out, sorted
    local function names(t) return table.concat(t, ",") end
    local notYet, unknown, any = CV:WritAlts(900002)
    EXPECT(names(notYet) == "Bee Alt" and names(unknown) == "Cee Alt" and any, "lists 1: " .. names(notYet) .. " / " .. names(unknown))
    notYet = CV:WritAlts(900005)
    EXPECT(names(notYet) == "Aay Alt,Bee Alt", "lists 2: " .. names(notYet))
    S.showCrossFactionAlts = true
    notYet = CV:WritAlts(900005)
    EXPECT(names(notYet) == "Aay Alt,Bee Alt,Ex Alt", "opposite faction shown: " .. names(notYet))
    S.showCrossFactionAlts = false

    -- the tooltip
    UI:Show()
    local idx
    for i, tab in ipairs(UI.frame.tabs) do if tab.name == "shuffle" then idx = i end end
    UI:SelectTab(idx); FLUSH()
    SP.viewBtns.crates:GetScript("OnClick")(SP.viewBtns.crates); FLUSH()
    CV.typeFilter, CV.profFilter, CV.bagsOnly, CV.readyOnly, CV.sortKey, CV.sortAsc = "All", nil, false, false, "cost", true
    CV:Refresh()
    local function rowOf(id)
        for _, row in ipairs(CV.rows) do
            if row._entry and row._entry.id == id and row:IsShown() then return row end
        end
    end
    EXPECT(rowOf(900001) and rowOf(900002) and rowOf(900005), "F138 rows missing")
    local function tip(row)
        local lines = {}
        local keepADL, keepAL, keepSID = GameTooltip.AddDoubleLine, GameTooltip.AddLine, GameTooltip.SetItemByID
        rawset(GameTooltip, "AddDoubleLine", function(_, l, r) lines[#lines + 1] = tostring(l) .. " " .. tostring(r) end)
        rawset(GameTooltip, "AddLine", function(_, l) lines[#lines + 1] = tostring(l) end)
        rawset(GameTooltip, "SetItemByID", function() end)
        row:GetScript("OnEnter")(row)
        rawset(GameTooltip, "AddDoubleLine", keepADL); rawset(GameTooltip, "AddLine", keepAL); rawset(GameTooltip, "SetItemByID", keepSID)
        return table.concat(lines, " | ")
    end
    local function has(t, s) return t:find(s, 1, true) ~= nil end
    done[94000] = true
    local t2 = tip(rowOf(900002))
    EXPECT(has(t2, "Already turned in on this character.") and has(t2, "Not turned in yet: Bee Alt")
        and has(t2, "Not known yet: Cee Alt (log in once)") and not has(t2, "Fren") and not has(t2, "Ex Alt")
        and not has(t2, "all your alts"), "tooltip 1: " .. t2)
    local t5 = tip(rowOf(900005))
    EXPECT(not has(t5, "Already turned in") and has(t5, "Not turned in yet: Aay Alt, Bee Alt"), "tooltip 2: " .. t5)
    -- a crate gets none of it
    local t1 = tip(rowOf(900001))
    EXPECT(not has(t1, "turned in") and not has(t1, "Not known"), "crate tooltip: " .. t1)
    -- every alt done: one line
    chars[A].writsDone[900002], chars[C].writsDone = true, { [900002] = true }
    t2 = tip(rowOf(900002))
    EXPECT(has(t2, "Turned in on all your alts.") and not has(t2, "Not turned in yet") and not has(t2, "Not known"), "all done: " .. t2)
    -- no other characters: no alt line at all
    chars[A], chars[B], chars[C], chars[X] = nil, nil, nil, nil
    t2 = tip(rowOf(900002))
    EXPECT(not has(t2, "all your alts") and not has(t2, "Not turned in yet") and not has(t2, "Not known"), "no alts: " .. t2)
    -- the row greys for this character only, as before
    done = {}
    CV:Refresh()
    EXPECT(rowOf(900002):GetAlpha() == 1, "grey without this character's turn-in")

    -- never sent: no writsDone anywhere in what friends get
    chars[me].writsDone = { [900002] = true }
    local ok, payload = pcall(function() return PB.Comm:BuildFullPayload() end)
    EXPECT(ok and type(payload) == "table", "payload: " .. tostring(payload))
    local seen = {}
    local function walk(t)
        if seen[t] then return false end
        seen[t] = true
        for k, v in pairs(t) do
            if k == "writsDone" then return true end
            if type(v) == "table" and walk(v) then return true end
        end
        return false
    end
    EXPECT(not walk(payload), "writsDone is in the sync payload")

    for k in pairs(chars) do chars[k] = nil end
    for k, v in pairs(keepChars) do chars[k] = v end
    chars[me].writsDone = keepMine
    C_QuestLog, S.showCrossFactionAlts = keepQL, keepX
    Auctionator, S.priceAuctionator, S.showPrices = keepAuc, keepAucOn, keepShow
    PB.Prices:ResetListCache()
    PB.Waylaid, PB.Writs, PB.WaylaidBundles, PB.WaylaidUnopened = keepW, keepWr, keepWB, keepWU
    SP:SetView("shuffle")
    if UI.frame:IsShown() then UI:Hide(); FLUSH() end
end
F138()
print("  PASS F138 2.2.7 H2: each character saves the writs it turned in at login and on a turn-in; a writ's tooltip says Already turned in on this character, then Not turned in yet with your other characters and Not known yet (log in once) for those not seen since, sorted; friends and the other faction (unless shown) left out; Turned in on all your alts when all have; nothing on a crate or with no alts; the row greys for this character only; writsDone is never sent")

-- F139 (2.2.8): every tab's filters, sort and search are kept per
-- character with the window state (UI:KeepTabFilters): saved at logout,
-- back in a new session, a tab not opened keeping what it had, a bad
-- saved value left out, nothing kept with keeping off; a saved profession
-- waits for the list; Reset window layout in Settings, after Yes: this
-- character's positions and kept filters gone, the windows in the middle,
-- every tab and the open profession on their start filters at once (its
-- recipe kept), another character's untouched, nothing in combat.
;(function()
    local PB = ProfBuddy
    local UI, TSF, S = PB.UI, PB.TradeSkillFrame, PB.db.settings
    local CDP, SP, CV, GP = PB.CooldownsPanel, PB.ShufflePanel, PB.CratesView, PB.GuildPanel
    local me = PB:PlayerKey()
    local st = TSF.state
    local keepKeep, keepRemember = S.keepWindowState, S.rememberWindowState
    S.keepWindowState, S.rememberWindowState = true, true
    -- every tab built, as a click on each does
    UI:Show(); FLUSH()
    for _, name in ipairs({ "cooldowns", "shuffle", "guild" }) do
        for i, t in ipairs(UI.frame.tabs) do if t.name == name then UI:SelectTab(i); FLUSH() end end
    end
    EXPECT(CDP.parent and SP.parent and CV.frame and GP.rows, "a tab was not built")
    -- each tab loads its kept filters when it is built, before its menus
    for file, fn in pairs({ ["UI/CooldownsPanel.lua"] = "CDP:CreateContent", ["UI/ShufflePanel.lua"] = "SP:CreateContent",
                            ["UI/CratesView.lua"] = "CV:Create", ["UI/GuildPanel.lua"] = "GP:CreateContent" }) do
        local src = assert(io.open(PB_BASE .. "/" .. file)):read("*a"):gsub("\r\n", "\n")
        local body = src:match("function " .. fn:gsub("%p", "%%%0") .. "%(parent%)(.-)\nend\n")
        local at = body and body:find("UI:LoadTabFilters(self)", 1, true)
        local dd = body and (body:find("CreateDropdown(", 1, true) or body:find("CreateFrame(", 1, true))
        EXPECT(at and dd and at < dd, fn .. " does not load its kept filters before its menus")
    end
    -- Shuffle and Crates built from what they kept, on a spare frame (both
    -- were built already): their menus and boxes show them. The panels'
    -- fields go back after.
    do
        local me2 = PB:PlayerKey()
        PB.db.windows = PB.db.windows or {}
        PB.db.windows[me2] = PB.db.windows[me2] or {}
        PB.db.windows[me2].tabs = {
            shuffle = { whoFilter = "Friends", vendorOnly = true, sortKey = "hour", sortAsc = true },
            crates = { typeFilter = "Writs", bagsOnly = true, readyOnly = true, sortKey = "hold", sortAsc = true } }
        local snapSP, snapCV = {}, {}
        for k, v in pairs(SP) do snapSP[k] = v end
        for k, v in pairs(CV) do snapCV[k] = v end
        for _, t in ipairs(UI._tabFilters) do if t.mod == SP or t.mod == CV then t.loaded = nil end end
        CV.frame = nil
        local checked = {}
        local keepCreate = CreateFrame
        CreateFrame = function(kind, ...)
            local f = keepCreate(kind, ...)
            if kind == "CheckButton" then rawset(f, "SetChecked", function(b, v) checked[b] = v and true or false end) end
            return f
        end
        local ok, err = pcall(SP.CreateContent, SP, keepCreate("Frame", nil, UIParent))
        CreateFrame = keepCreate
        EXPECT(ok, "the spare Shuffle build: " .. tostring(err))
        EXPECT(SP.whoFilter == "Friends" and SP.whoDD.selectedValue == "Friends" and checked[SP.vendorCheck] == true
               and SP.sortKey == "hour", "Shuffle was not built with what it kept")
        EXPECT(CV.typeFilter == "Writs" and CV.typeDD.selectedValue == "Writs" and checked[CV.bagsCheck] == true
               and checked[CV.readyCheck] == true and CV.sortKey == "hold", "Crates was not built with what it kept")
        for k in pairs(SP) do SP[k] = nil end
        for k, v in pairs(snapSP) do SP[k] = v end
        for k in pairs(CV) do CV[k] = nil end
        for k, v in pairs(snapCV) do CV[k] = v end
        PB.db.windows[me2].tabs = nil
    end
    -- the checks' and the search box's shown state
    local function spy(cb) rawset(cb, "SetChecked", function(b, v) rawset(b, "_chk", v and true or false) end) end
    for _, cb in ipairs({ SP.vendorCheck, CV.bagsCheck, CV.readyCheck, GP.onlineCheck, GP.favCheck }) do spy(cb) end
    local function chk(cb) return rawget(cb, "_chk") == true end

    -- not the start values, on every tab
    CDP.whoFilter, CDP.showFilter = "Everyone", "Ready"
    CDP:SetSort("recipe")
    SP.whoFilter, SP.vendorOnly, SP.profFilter = "You and alts", true, "Leatherworking"
    SP:SetSort("cost")
    CV.typeFilter, CV.bagsOnly, CV.readyOnly, CV.profFilter = "Writs", true, true, "Tailoring"
    CV:SetSort("name")
    GP.searchBox:SetText("mar"); GP.searchBox:GetScript("OnTextChanged")(GP.searchBox)
    GP:SetSort("name")
    -- after the sort: its repaint drops a profession the roster lacks
    GP.filterOnlineOnly, GP.filterFavOnly, GP.filterProf, GP.sortAsc = true, true, "Alchemy", true
    EXPECT(GP.searchText == "mar", "the Guild search box did not set the search")
    FIRE("PLAYER_LOGOUT")
    local w = PB.db.windows[me]
    local T = w and w.tabs
    EXPECT(T and T.cooldowns and T.cooldowns.whoFilter == "Everyone" and T.cooldowns.showFilter == "Ready"
           and T.cooldowns.sortKey == "recipe" and T.cooldowns.sortAsc == true, "Cooldowns not kept at logout")
    EXPECT(T.shuffle and T.shuffle.whoFilter == "You and alts" and T.shuffle.vendorOnly == true
           and T.shuffle.profFilter == "Leatherworking" and T.shuffle.sortKey == "cost" and T.shuffle.sortAsc == true,
           "Shuffle not kept at logout")
    EXPECT(T.crates and T.crates.typeFilter == "Writs" and T.crates.bagsOnly and T.crates.readyOnly
           and T.crates.profFilter == "Tailoring" and T.crates.sortKey == "name", "Crates not kept at logout")
    EXPECT(T.guild and T.guild.searchText == "mar" and T.guild.filterOnlineOnly and T.guild.filterFavOnly
           and T.guild.filterProf == "Alchemy" and T.guild.sortKey == "name" and T.guild.sortAsc == true,
           "Guild not kept at logout")
    EXPECT(PB.db.characters[me].tabs == nil, "kept filters went into the character record friends get")

    -- a new session: each tab on its start values until it is built
    local function newSession()
        for _, t in ipairs(UI._tabFilters) do
            t.loaded = nil
            for _, k in ipairs(t.keys) do t.mod[k] = t.defaults[k] end
        end
    end
    newSession()
    EXPECT(CDP.whoFilter == "You, alts and favorites" and CDP.showFilter == "All" and SP.profFilter == nil
           and GP.searchText == "", "start values")
    for _, m in ipairs({ CDP, SP, CV, GP }) do UI:LoadTabFilters(m); m:SyncFilterWidgets() end
    EXPECT(CDP.whoFilter == "Everyone" and CDP.showFilter == "Ready" and CDP.sortKey == "recipe", "Cooldowns not back")
    EXPECT(CDP.whoDD.selectedValue == "Everyone" and CDP.showDD.selectedValue == "Ready", "Cooldowns menus not back")
    EXPECT(SP.whoFilter == "You and alts" and SP.vendorOnly and SP.profFilter == "Leatherworking" and SP.sortKey == "cost",
           "Shuffle not back")
    EXPECT(SP.whoDD.selectedValue == "You and alts" and SP.profDD.selectedValue == "Leatherworking" and chk(SP.vendorCheck),
           "Shuffle menus not back")
    EXPECT(CV.typeFilter == "Writs" and CV.bagsOnly and CV.readyOnly and CV.profFilter == "Tailoring", "Crates not back")
    EXPECT(CV.typeDD.selectedValue == "Writs" and chk(CV.bagsCheck) and chk(CV.readyCheck), "Crates menus not back")
    EXPECT(GP.searchText == "mar" and GP.filterOnlineOnly and GP.filterFavOnly and GP.filterProf == "Alchemy"
           and GP.sortKey == "name", "Guild not back")
    EXPECT(GP.searchBox:GetText() == "mar" and chk(GP.onlineCheck) and chk(GP.favCheck), "Guild box and checks not back")
    -- a second load in the session changes nothing
    CDP.showFilter = "On cooldown"
    UI:LoadTabFilters(CDP)
    EXPECT(CDP.showFilter == "On cooldown", "a second load overwrote this session's choice")

    -- a tab not built this session keeps what it had
    newSession()
    FIRE("PLAYER_LOGOUT")
    T = PB.db.windows[me].tabs
    EXPECT(T.cooldowns.whoFilter == "Everyone" and T.guild.searchText == "mar", "an unopened tab lost its kept filters")
    -- a saved value the tab no longer has is left out
    T.cooldowns.whoFilter, T.cooldowns.showFilter, T.cooldowns.sortKey, T.cooldowns.sortAsc = "Nobody", 5, "zzz", "yes"
    T.shuffle.whoFilter, T.crates.typeFilter, T.guild.sortKey = "Nobody", "Boxes", "zzz"
    newSession()
    for _, m in ipairs({ CDP, SP, CV, GP }) do UI:LoadTabFilters(m) end
    EXPECT(CDP.whoFilter == "You, alts and favorites" and CDP.showFilter == "All" and CDP.sortKey == "cooldown"
           and CDP.sortAsc == true, "a bad Cooldowns value was loaded")
    EXPECT(SP.whoFilter == "Everyone" and CV.typeFilter == "All" and GP.sortKey == "status", "a bad saved value was loaded")
    EXPECT(SP.profFilter == "Leatherworking" and GP.searchText == "mar", "a good value beside a bad one was lost")

    -- a kept profession waits for a list to check it against
    local keepAll, keepPresent = SP.all, GP.profsPresent
    SP.profFilter, SP.all = "Leatherworking", {}
    SP:SyncProfDropdown()
    EXPECT(SP.profFilter == "Leatherworking", "Shuffle dropped a kept profession before its list")
    SP.all = { { prof = "Tailoring" } }
    SP:SyncProfDropdown()
    EXPECT(SP.profFilter == nil, "Shuffle kept a profession its list does not have")
    SP.all = keepAll
    GP.filterProf, GP.profsPresent = "Alchemy", {}
    GP:Repaint()
    EXPECT(GP.filterProf == "Alchemy", "Guild dropped a kept profession before the roster loaded")
    GP.profsPresent = { "Tailoring" }
    GP:Repaint()
    EXPECT(GP.filterProf == nil, "Guild kept a profession the roster does not have")
    GP.profsPresent = keepPresent

    -- keeping off: nothing loads, and logout clears them
    S.keepWindowState = false
    newSession()
    UI:LoadTabFilters(GP)
    EXPECT(GP.searchText == "", "loaded kept filters with keeping off")
    FIRE("PLAYER_LOGOUT")
    EXPECT(PB.db.windows[me].tabs == nil, "kept filters with keeping off")
    S.keepWindowState = true
    S.rememberWindowState = false
    FIRE("PLAYER_LOGOUT")
    EXPECT(PB.db.windows[me].tabs == nil, "kept filters with Remember off")
    S.rememberWindowState = true

    -- Reset window layout: an open profession with its filters set, kept
    -- states and positions, another character's, and every tab changed
    local function open() C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH() end
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    C_TradeSkillUI.CloseTradeSkill(); FLUSH()
    open()
    local pick
    for _, r in ipairs(st.recipes) do if not r.isHeader then pick = r.name; break end end
    st.selected, st.filterDiff, st.sortBy, st.sortAsc, st.searchText = pick, "No Gray", "Name", false, "kit"
    TSF:RefreshRecipeList()
    FIRE("PLAYER_LOGOUT")
    w = PB.db.windows[me]
    w.pos = { profession = { x = 300, y = 900 } }
    UI._livePos = { profession = { x = 300, y = 900 } }
    EXPECT(w.states and next(w.states), "no kept states to reset")
    local OTHER = "Otherchar-" .. (me:match("%-(.*)$") or "")
    PB.db.windows[OTHER] = { pos = { profession = { x = 1, y = 2 } }, tabs = { guild = { searchText = "x" } } }
    CDP.whoFilter, SP.vendorOnly, CV.typeFilter, GP.filterOnlineOnly = "Guild", true, "Crates", true
    GP.searchBox:SetText("zed"); GP.searchBox:GetScript("OnTextChanged")(GP.searchBox)
    rawset(UI.frame, "_pbPosRestored", true); rawset(TSF.frame, "_pbPosRestored", true)
    local shown
    local keepDialogs, keepShow = StaticPopupDialogs, StaticPopup_Show
    StaticPopupDialogs, StaticPopup_Show = {}, function(n) shown = n end
    -- the button sits under the Keep box, in the left column
    local btn = TSF.layoutResetBtn
    EXPECT(btn and btn:GetText() == "Reset window layout", "no Reset window layout button")
    local bp, kp = rawget(btn, "_lastPoint"), rawget(TSF.keepCB, "_lastPoint")
    EXPECT(bp and kp and bp[1] == "TOPLEFT" and bp[#bp] < kp[#kp], "the button is not under the Keep box")
    btn:GetScript("OnEnter")(btn)
    btn:GetScript("OnLeave")(btn)
    btn:GetScript("OnClick")(btn)
    local D = StaticPopupDialogs.PROFBUDDY_CONFIRM_LAYOUT_RESET
    EXPECT(shown == "PROFBUDDY_CONFIRM_LAYOUT_RESET" and D and D.button1 == YES and D.button2 == NO
           and D.hideOnEscape and not D.OnCancel, "no Yes/No pop-up")
    EXPECT(PB.db.windows[me] and CDP.whoFilter == "Guild", "the click reset before Yes")
    -- in combat: nothing changes
    local keepICL = InCombatLockdown
    InCombatLockdown = function() return true end
    D.OnAccept()
    InCombatLockdown = keepICL
    EXPECT(PB.db.windows[me] and PB.db.windows[me].pos and CDP.whoFilter == "Guild", "reset ran in combat")
    -- Yes
    D.OnAccept()
    StaticPopupDialogs, StaticPopup_Show = keepDialogs, keepShow
    EXPECT(PB.db.windows[me] == nil and UI._livePos == nil, "this character's positions or kept filters not cleared")
    EXPECT(PB.db.windows[OTHER] and PB.db.windows[OTHER].tabs.guild.searchText == "x", "another character's were touched")
    EXPECT(S.keepWindowState == true and S.rememberWindowState == true and PB.db.characters[me], "other saved data changed")
    for _, f in ipairs({ UI.frame, TSF.frame }) do
        local lp = rawget(f, "_lastPoint")
        EXPECT(lp and lp[1] == "CENTER" and rawget(f, "_pbPosRestored") == false and not f:IsUserPlaced(),
               "a window not back in the middle")
    end
    EXPECT(CDP.whoFilter == "You, alts and favorites" and CDP.whoDD.selectedValue == "You, alts and favorites"
           and CDP.showFilter == "All" and CDP.sortKey == "cooldown", "Cooldowns not on its start filters")
    EXPECT(not SP.vendorOnly and not chk(SP.vendorCheck) and SP.sortKey == "profit" and SP.whoDD.selectedValue == "Everyone",
           "Shuffle not on its start filters")
    EXPECT(CV.typeFilter == "All" and CV.typeDD.selectedValue == "All" and not chk(CV.bagsCheck), "Crates not on its start filters")
    EXPECT(GP.searchText == "" and GP.searchBox:GetText() == "" and not GP.filterOnlineOnly and not chk(GP.onlineCheck),
           "Guild not on its start filters")
    EXPECT(st.filterDiff == "All" and st.sortBy == "Category" and st.sortAsc == true and st.searchText == ""
           and TSF.searchBox:GetText() == "" and st.selected == pick, "the open profession: " .. tostring(st.filterDiff)
           .. " " .. tostring(st.sortBy) .. " " .. tostring(st.selected))
    EXPECT(next(TSF._savedStates) == nil, "the kept states of this session stayed")
    -- the next logout keeps the start values, not the old ones
    TSF.frame:Hide(); FLUSH()
    FIRE("PLAYER_LOGOUT")
    w = PB.db.windows[me]
    EXPECT(w and w.tabs.cooldowns.whoFilter == "You, alts and favorites" and w.tabs.guild.searchText == ""
           and w.states["Leatherworking|self"] and w.states["Leatherworking|self"].filterDiff == "All",
           "the old filters came back at logout")
    PB.db.windows[OTHER] = nil
    S.keepWindowState, S.rememberWindowState = keepKeep, keepRemember
    C_TradeSkillUI.CloseTradeSkill(); FLUSH()
    if UI.frame:IsShown() then UI:Hide(); FLUSH() end
end)()
print("  PASS F139 2.2.8: every tab's filters, sort and search kept per character with the window state, loaded when the tab is built and shown in its menus and boxes, an unopened tab keeping its own, bad values left out, none with keeping off, a kept profession waiting for its list; Reset window layout: a Yes/No pop-up, this character's positions and kept filters gone, windows in the middle, every tab and the open profession on their start filters at once with its recipe kept, others untouched, nothing in combat")

-- F140 (2.2.8 TEST-B): the Guild Board filter text is kept with the
-- other tabs' filters: saved at logout, shown in the box in a new session
-- and when the board is built, a bad saved value left out, cleared by a
-- post and by Reset window layout, none with keeping off.
;(function()
    local PB = ProfBuddy
    local UI, S, OP = PB.UI, PB.db.settings, PB.OrdersPanel
    local me = PB:PlayerKey()
    local keepKeep, keepRemember, keepG = S.keepWindowState, S.rememberWindowState, IsInGuild
    S.keepWindowState, S.rememberWindowState = true, true
    IsInGuild = function() return true end
    if not OP.boardFilterBox then OP:Toggle(); FLUSH() end
    EXPECT(OP.boardFilterBox and OP.boardCtx, "the Guild Board was not built")
    local src = assert(io.open(PB_BASE .. "/UI/OrdersPanel.lua")):read("*a"):gsub("\r\n", "\n")
    local body = src:match("function OP:CreateContent%(parent%)(.-)\nend\n")
    local at = body and body:find("UI:LoadTabFilters(self)", 1, true)
    local cf = body and body:find("CreateFrame(", 1, true)
    EXPECT(at and cf and at < cf, "Orders does not load its kept filter before its frames")
    -- the game runs OnTextChanged on SetText; the mock does not
    local box = OP.boardFilterBox
    local function typed(t) box:SetText(t); box:GetScript("OnTextChanged")(box) end
    typed("  silk ")
    EXPECT(OP.boardFilter == "silk" and OP.boardCtx.filter == "silk", "typing did not set the kept filter")
    FIRE("PLAYER_LOGOUT")
    local T = PB.db.windows[me] and PB.db.windows[me].tabs
    EXPECT(T and T.orders and T.orders.boardFilter == "silk", "the board filter not kept at logout")
    EXPECT(PB.db.characters[me].tabs == nil, "the board filter went into the character record")

    -- a new session: the box shows it again
    local function newSession()
        for _, t in ipairs(UI._tabFilters) do
            t.loaded = nil
            for _, k in ipairs(t.keys) do t.mod[k] = t.defaults[k] end
        end
    end
    newSession()
    EXPECT(OP.boardFilter == "", "start value")
    box:SetText("other"); OP.boardCtx.filter = "other"
    UI:LoadTabFilters(OP); OP:SyncFilterWidgets()
    EXPECT(OP.boardFilter == "silk" and box:GetText() == "silk" and OP.boardCtx.filter == "silk", "the board filter not back")
    -- a bad saved value is left out
    for _, bad in ipairs({ string.rep("a", 61), 5, true }) do
        PB.db.windows[me].tabs.orders.boardFilter = bad
        newSession(); UI:LoadTabFilters(OP)
        EXPECT(OP.boardFilter == "", "a bad board filter was loaded: " .. tostring(bad))
    end

    -- the board built from what it kept, on a spare frame (it was built
    -- already); a post there clears the filter. The panel's fields go back.
    do
        PB.db.windows[me].tabs = { orders = { boardFilter = "ore" } }
        local snap = {}
        for k, v in pairs(OP) do snap[k] = v end
        newSession()
        local boxes = {}
        local keepCreate = CreateFrame
        CreateFrame = function(kind, ...)
            local f = keepCreate(kind, ...)
            if kind == "EditBox" then boxes[#boxes + 1] = f end
            return f
        end
        local ok, err = pcall(OP.CreateContent, OP, keepCreate("Frame", nil, UIParent))
        CreateFrame = keepCreate
        EXPECT(ok, "the spare Orders build: " .. tostring(err))
        EXPECT(OP.boardFilter == "ore" and OP.boardFilterBox:GetText() == "ore" and OP.boardCtx.filter == "ore",
               "the board was not built with its kept filter")
        -- the item box is the second box the composer makes (count first)
        local item = boxes[2]
        local keepCO = PB.Orders.CreateOpen
        PB.Orders.CreateOpen = function() return nil end
        item:SetText("Silk Bag")
        OP.postComposer.postBtn:GetScript("OnClick")(OP.postComposer.postBtn)
        PB.Orders.CreateOpen = keepCO
        EXPECT(OP.boardFilter == "" and OP.boardFilterBox:GetText() == "" and OP.boardCtx.filter == "",
               "a post did not clear the kept filter")
        for k in pairs(OP) do OP[k] = nil end
        for k, v in pairs(snap) do OP[k] = v end
    end

    -- Reset window layout clears it, box and all
    for _, t in ipairs(UI._tabFilters) do t.loaded = true end
    typed("leather")
    FIRE("PLAYER_LOGOUT")
    EXPECT(PB.db.windows[me].tabs.orders.boardFilter == "leather", "the board filter not kept before the reset")
    UI:ResetWindowLayout()
    EXPECT(OP.boardFilter == "" and box:GetText() == "" and OP.boardCtx.filter == "", "the reset left the board filter")
    FIRE("PLAYER_LOGOUT")
    EXPECT(PB.db.windows[me].tabs.orders.boardFilter == "", "the old board filter came back at logout")

    -- keeping off: nothing loads
    typed("silk"); FIRE("PLAYER_LOGOUT")
    S.keepWindowState = false
    newSession(); UI:LoadTabFilters(OP)
    EXPECT(OP.boardFilter == "", "loaded the board filter with keeping off")
    FIRE("PLAYER_LOGOUT")
    EXPECT(PB.db.windows[me].tabs == nil, "kept the board filter with keeping off")
    typed("")
    S.keepWindowState, S.rememberWindowState, IsInGuild = keepKeep, keepRemember, keepG
    if UI.frame:IsShown() then UI:Hide(); FLUSH() end
end)()
print("  PASS F140 2.2.8 TEST-B: the Guild Board filter text kept per character with the window state, back in the box in a new session and when the board is built, bad values left out, cleared by a post and by Reset window layout, none with keeping off")

-- F141 2.2.9 TEST-B: the Materials filter keeps the recipes you have the
-- materials for, counted from PB's saved bags, bank and same-realm,
-- same-faction alts (never friends, whatever the calculator settings say).
-- It shows in Known and Vendor shuffle, in Source's spot; a reagent PB
-- cannot read fails it; a bag or bank scan recounts it, once at a time.
;(function()
    local PB = ProfBuddy
    local TSF, DS, S = PB.TradeSkillFrame, PB.DataStore, PB.db.settings
    local st = TSF.state
    local chars = PB.db.characters
    local me = PB:PlayerKey()
    local function opt(dd, v)
        for _, o in ipairs(dd.optionBtns) do if o.value == v then o:GetScript("OnClick")(o); return end end
        for _, o in ipairs(TSF.viewDropdown.optionBtns) do
            if dd == TSF.viewDropdown and o.value:match("^" .. v) then o:GetScript("OnClick")(o); return end
        end
        error("no option " .. v)
    end
    local function names()
        local t = {}
        for _, r in ipairs(st.recipes) do if not r.isHeader then t[#t + 1] = r.name end end
        table.sort(t)
        return table.concat(t, ",")
    end
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    C_TradeSkillUI.CloseTradeSkill(); FLUSH()
    C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH()
    st.searchText = ""
    opt(TSF.viewDropdown, "Known")
    local MD = TSF.materialsDropdown
    local vals = {}
    for _, o in ipairs(MD.optionBtns) do if o:IsShown() then vals[#vals + 1] = o.value end end
    EXPECT(table.concat(vals, ",") == "All,Bags,Bags + bank,Bags + bank + alts", "Materials options: " .. table.concat(vals, ","))
    EXPECT(MD.btnText:GetText() == "Materials: All", "Materials label: " .. tostring(MD.btnText:GetText()))

    -- where it shows: Known and Vendor shuffle, never with Source
    EXPECT(MD:IsShown() and not TSF.sourceDropdown:IsShown(), "Known view: Materials, not Source")
    local lp, sp = rawget(MD, "_lastPoint"), rawget(TSF.sourceDropdown, "_lastPoint")
    EXPECT(lp and sp and lp[1] == sp[1] and lp[2] == sp[2] and lp[3] == sp[3] and lp[4] == sp[4] and lp[5] == sp[5],
           "Materials not in Source's spot")
    for _, v in ipairs({ "Missing", "Learnable now", "All" }) do
        opt(TSF.viewDropdown, v)
        EXPECT(not MD:IsShown() and TSF.sourceDropdown:IsShown(), v .. " view showed Materials")
    end
    st.showTab = "vendor"; TSF:RefreshRecipeList()
    EXPECT(MD:IsShown() and not TSF.sourceDropdown:IsShown(), "Vendor shuffle view: Materials, not Source")
    TSF:HideContentPanels()
    EXPECT(not MD:IsShown(), "the settings panel left Materials up")
    TSF:RestoreContentPanels()
    EXPECT(MD:IsShown(), "Materials not back after the settings panel")
    opt(TSF.viewDropdown, "Known")

    -- the tooltip
    local tipTitle, tip = nil, {}
    local keepSet, keepAdd, keepOwn, keepShow = rawget(GameTooltip, "SetText"), rawget(GameTooltip, "AddLine"),
        rawget(GameTooltip, "SetOwner"), rawget(GameTooltip, "Show")
    rawset(GameTooltip, "SetText", function(_, t) tipTitle = t end)
    rawset(GameTooltip, "AddLine", function(_, l) tip[#tip + 1] = l end)
    rawset(GameTooltip, "SetOwner", function() end)
    rawset(GameTooltip, "Show", function() end)
    MD.btn:GetScript("OnEnter")(MD.btn)
    EXPECT(tipTitle == "Materials" and tip[1] == "Show only recipes you have the materials for. Bank counts are from your last bank visit. Alts' counts are from their last login. Friends and opposite-faction alts are not counted.",
           "Materials tooltip: " .. tostring(tipTitle) .. " / " .. tostring(tip[1]))
    EXPECT(TSF.sourceDropdown.btn:GetScript("OnEnter") == nil, "another dropdown got a tooltip")
    rawset(GameTooltip, "SetText", keepSet); rawset(GameTooltip, "AddLine", keepAdd)
    rawset(GameTooltip, "SetOwner", keepOwn); rawset(GameTooltip, "Show", keepShow)

    -- the counts. Light Leather 2318, Coarse Thread 2320, Ruined Leather Scraps 2934.
    local keepMine = chars[me].inventory
    local keepCalc = S.includeAltsInCalc
    chars[me].inventory = { bags = { [2318] = 2 }, bank = { [2318] = 1, [2320] = 1 } }
    chars["Alty-Forever"] = { faction = "Horde", inventory = { bags = { [2320] = 5 }, bank = { [2318] = 10 } } }
    chars["Ally-Forever"] = { faction = "Alliance", inventory = { bags = { [2318] = 99, [2320] = 99, [2934] = 99 }, bank = {} } }
    local fr = chars["Friend-Forever"]
    local keepFriend = fr.inventory
    fr.inventory = { bags = { [2934] = 99 }, bank = { [2318] = 99, [2320] = 99 } }
    S.includeAltsInCalc = false
    local ALL = "Handstitched Leather Boots,Handstitched Leather Bracers,Handstitched Leather Cloak,Handstitched Leather Vest,Light Armor Kit,Light Leather"
    EXPECT(names() == ALL, "Known list to start: " .. names())
    opt(MD, "Bags")
    EXPECT(st.filterMaterials == "Bags" and MD.btnText:GetText() == "Materials: Bags", "Bags not picked")
    EXPECT(names() == "Light Armor Kit", "Bags: " .. names())
    opt(MD, "Bags + bank")
    -- the Bracers need 3 thread and there is 1
    EXPECT(names() == "Handstitched Leather Boots,Handstitched Leather Cloak,Handstitched Leather Vest,Light Armor Kit",
           "Bags + bank: " .. names())
    opt(MD, "Bags + bank + alts")
    -- Light Leather's scraps are only on the friend and the Alliance alt
    EXPECT(names() == "Handstitched Leather Boots,Handstitched Leather Bracers,Handstitched Leather Cloak,Handstitched Leather Vest,Light Armor Kit",
           "Bags + bank + alts: " .. names())
    local c = DS:GetFilterItemCounts(true, true)
    EXPECT(c[2318] == 13 and c[2320] == 6 and c[2934] == nil, "alts' counts: " .. tostring(c[2318]) .. " " .. tostring(c[2320]))
    c = DS:GetFilterItemCounts(false, false)
    EXPECT(c[2318] == 2 and c[2320] == nil, "bags only counted more")
    -- a Missing view ignores it, Known applies it again
    opt(TSF.viewDropdown, "Missing")
    local missing = #st.recipes
    EXPECT(missing > 10 and st.filterMaterials == "Bags + bank + alts", "Missing view filtered by Materials")
    opt(TSF.viewDropdown, "Known")
    EXPECT(not names():find("Light Leather,", 1, true) and names():find("Bracers", 1, true), "Materials not back in Known")
    S.includeAltsInCalc = keepCalc

    -- reagents PB cannot read, a link only, none at all
    local function have(n) return function() return n end end
    EXPECT(TSF:MaterialsCanMake({ { name = "x", count = 1 } }, have(5)) == 0, "a reagent with no item counted")
    EXPECT(TSF:MaterialsCanMake({ { link = "item:2318:0:0", count = 2 } }, have(5)) == 2, "a reagent's link not read")
    EXPECT(TSF:MaterialsCanMake({}, have(5)) == 0 and TSF:MaterialsCanMake(nil, have(5)) == 0, "no reagents counted as makeable")
    EXPECT(TSF:MaterialsCanMake({ { itemID = 2318, count = 2 } }, have(1)) == 0, "2 needed, 1 on hand made one")
    local kit = st.allRecipes["Light Armor Kit"]
    local keepR = kit.reagents
    kit.reagents = { { name = "Light Leather", count = 1 } }
    TSF:RefreshRecipeList()
    EXPECT(not names():find("Light Armor Kit", 1, true), "a recipe with an unreadable reagent passed")
    kit.reagents = keepR

    -- a bag or bank scan recounts, one refresh per half second, only when it is on
    local refreshes = 0
    local realRefresh = TSF.RefreshRecipeList
    TSF.RefreshRecipeList = function(self, ...) refreshes = refreshes + 1; return realRefresh(self, ...) end
    opt(MD, "Bags")
    refreshes = 0
    chars[me].inventory.bags = { [2318] = 2, [2320] = 1 }
    TSF:OnInventoryChanged(); TSF:OnInventoryChanged()
    EXPECT(refreshes == 0 and TSF._matsRefreshQueued, "no refresh queued")
    FLUSH()
    EXPECT(refreshes == 1 and not TSF._matsRefreshQueued, "a bag change refreshed " .. refreshes .. " times")
    EXPECT(names() == "Handstitched Leather Boots,Handstitched Leather Cloak,Light Armor Kit", "after the bag change: " .. names())
    local Scanner = PB.Scanner
    local realOIC, scans = TSF.OnInventoryChanged, 0
    TSF.OnInventoryChanged = function() scans = scans + 1 end
    Scanner:ScanInventory()
    EXPECT(scans == 1, "a bag scan did not tell the list: " .. scans)
    Scanner._bankOpen = true; scans = 0
    Scanner:ScanBank()
    EXPECT(scans == 1, "a bank scan did not tell the list: " .. scans)
    Scanner._bankOpen = false
    TSF.OnInventoryChanged = realOIC
    chars[me].inventory = { bags = { [2318] = 2, [2320] = 1 }, bank = {} }
    opt(MD, "All")
    refreshes = 0
    TSF:OnInventoryChanged(); FLUSH()
    EXPECT(refreshes == 0, "Materials All still refreshed on a bag change")
    opt(MD, "Bags"); opt(TSF.viewDropdown, "Missing")
    refreshes = 0
    TSF:OnInventoryChanged(); FLUSH()
    EXPECT(refreshes == 0, "the Missing view refreshed for Materials")
    opt(TSF.viewDropdown, "Known")
    TSF.RefreshRecipeList = realRefresh

    -- another character's window counts the logged-in character's
    TSF:OpenWithCharacter(me, "Leatherworking"); FLUSH()
    st.showTab, st.filterMaterials = "known", "Bags"
    TSF:RefreshRecipeList()
    EXPECT(names() == "Handstitched Leather Boots,Handstitched Leather Cloak,Light Armor Kit", "a character's window: " .. names())
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end

    -- kept with the window state; a bad kept value goes back to All
    local keepRemember, keepKeep = S.rememberWindowState, S.keepWindowState
    S.rememberWindowState, S.keepWindowState = true, true
    C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH()
    st.showTab = "known"
    opt(MD, "Bags + bank")
    TSF.frame:Hide(); FLUSH()
    C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH()
    EXPECT(st.filterMaterials == "Bags + bank" and MD.btnText:GetText() == "Materials: Bags + bank",
           "Materials not kept: " .. tostring(st.filterMaterials))
    FIRE("PLAYER_LOGOUT")
    local w = PB.db.windows[me]
    EXPECT(w and w.states and w.states["Leatherworking|self"].filterMaterials == "Bags + bank", "Materials not kept at logout")
    TSF.frame:Hide(); FLUSH()
    TSF._savedStates["Leatherworking|self"].filterMaterials = "Pockets"
    C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH()
    EXPECT(st.filterMaterials == "All" and MD.btnText:GetText() == "Materials: All", "a bad kept value: " .. tostring(st.filterMaterials))
    opt(MD, "Bags")
    PB.UI:ResetWindowLayout()
    EXPECT(st.filterMaterials == "All" and MD.btnText:GetText() == "Materials: All", "Reset window layout kept Materials")

    S.rememberWindowState, S.keepWindowState = keepRemember, keepKeep
    chars[me].inventory, fr.inventory = keepMine, keepFriend
    chars["Alty-Forever"], chars["Ally-Forever"] = nil, nil
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
end)()
print("  PASS F141 2.2.9 TEST-B: the Materials filter: All / Bags / Bags + bank / Bags + bank + alts in Source's spot on Known and Vendor shuffle only; its tooltip; counts from saved bags, bank and same-faction alts, never friends or the Alliance alt, whatever the calculator setting; 3 needed with 1 on hand fails; an unreadable or missing reagent fails; a bag or bank scan recounts once, not with All or in Missing; another character's window counts yours; kept with the window state, a bad value and Reset window layout back to All")

-- F142 2.2.9 TEST-C: at a skill cap Forever says no recipe can skill up,
-- so a known recipe takes its color from its skill range (Hircus); one
-- with no range, or below the cap, stays grey. The top cap (300) is
-- colored too. The Skill-ups sort then follows color, not A to Z. The
-- detail panel hints "train the next rank" at a cap below the top one
-- only. The Materials and View buttons drop one font size only when
-- their label does not fit.
;(function()
    local PB = ProfBuddy
    local TSF, SR, S = PB.TradeSkillFrame, PB.SkillRange, PB.Source
    local st = TSF.state
    local T, FX = C_TradeSkillUI, FOREVER_FIXTURE
    local lw = FX.professions["Leatherworking"]
    local keepRank, keepMax = lw.rank, lw.maxRank
    local realInfo = T.GetRecipeInfo
    T.GetRecipeInfo = function(id)
        local info = realInfo(id)
        if info then info.canSkillUp = false end
        if id == 999002 then
            info = { recipeID = 999002, name = "PB No Range Test", learned = true,
                     canSkillUp = false, relativeDifficulty = 0 }
        end
        return info
    end
    -- a cap of 45: Light Leather (grey at 40) is grey, the Handstitched
    -- gear (yellow from 40) yellow and Light Armor Kit (green from 45) green
    local cap = 45
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    T.CloseTradeSkill(); FLUSH()
    T.OpenTradeSkill(165); TS_LIST_READY(); FLUSH()

    local function check(rank, maxRank, label)
        lw.rank, lw.maxRank = rank, maxRank
        local tiers, n = {}, 0
        for _, row in ipairs(S:ReadOpenWindow(false).rows) do
            local sr = SR.Get({ name = row.name, spellID = row.recipeID })
            local want = (rank >= maxRank and sr) and SR.Diff(sr, rank) or "trivial"
            EXPECT(row.difficulty == want, label .. ": " .. row.name .. " " .. tostring(row.difficulty) .. ", wanted " .. want)
            EXPECT(S:GetRowState(row.recipeID) == want, label .. ": row state " .. row.name)
            if not tiers[want] then tiers[want] = true; n = n + 1 end
        end
        return n
    end
    EXPECT(check(cap, cap, "at cap") >= 2, "at cap: every recipe one color")
    EXPECT(check(cap - 1, cap, "below cap") == 1, "below cap: not all grey")
    EXPECT(check(300, 300, "top cap") >= 1, "top cap")
    EXPECT(S:GetRowState(999002) == "trivial", "no range at cap not grey")
    lw.rank, lw.maxRank = cap, 0
    EXPECT(S:GetRowState(2881) == "trivial", "no cap read, not grey")

    -- the Skill-ups sort at cap puts the best color first, not A to Z
    lw.rank, lw.maxRank = cap, cap
    T.CloseTradeSkill(); FLUSH()
    T.OpenTradeSkill(165); TS_LIST_READY(); FLUSH()
    local keepSort, keepAsc, keepTab, keepSearch = st.sortBy, st.sortAsc, st.showTab, st.searchText
    st.sortBy, st.sortAsc, st.showTab, st.searchText = "Skill-ups", true, "known", ""
    TSF:RefreshRecipeList()
    local rank = { optimal = 1, medium = 2, easy = 3, trivial = 4 }
    local last, first = 0, nil
    for _, r in ipairs(st.recipes) do
        if not r.isHeader then
            first = first or r
            EXPECT(rank[r.difficulty] >= last, "Skill-ups sort at cap out of color order at " .. r.name)
            last = rank[r.difficulty]
        end
    end
    EXPECT(first and first.difficulty ~= "trivial", "Skill-ups sort at cap starts grey")

    -- the hint: a known, colored recipe at a cap below 300 only
    local said
    rawset(TSF.detDiff, "SetText", function(_, t) said = t end)
    local hint = "(train the next rank to gain skill)"
    st.selected = first.name
    st.skillLevel, st.maxSkill = cap, cap
    TSF:RefreshDetailPanel()
    EXPECT(said and said:find(hint, 1, true), "no hint at cap: " .. tostring(said))
    local function hintAt(skill, maxSkill, recipe)
        st.skillLevel, st.maxSkill = skill, maxSkill
        return TSF:CapRankHint(recipe)
    end
    EXPECT(hintAt(300, 300, first) == false, "hint at the top cap")
    EXPECT(hintAt(cap - 1, cap, first) == false, "hint below the cap")
    EXPECT(hintAt(cap, 0, first) == false, "hint with no cap read")
    EXPECT(hintAt(cap, cap, { isKnown = true, difficulty = "trivial" }) == false, "hint on a grey recipe")
    EXPECT(hintAt(cap, cap, { isKnown = false, difficulty = "optimal" }) == false, "hint on an unknown recipe")
    EXPECT(hintAt(cap, cap, { isKnown = true, difficulty = "easy" }) == true, "no hint on a green recipe")
    st.skillLevel, st.maxSkill = 300, 300
    TSF:RefreshDetailPanel()
    EXPECT(said and not said:find(hint, 1, true), "hint at the top cap: " .. tostring(said))
    rawset(TSF.detDiff, "SetText", nil)

    -- the label fit: one font size down only when it does not fit
    local MD, VD = TSF.materialsDropdown, TSF.viewDropdown
    -- TEST-D: Sort gave Materials its 21 px; View is back to 2.2.8's 160
    local mw, vw = rawget(MD, "_size")[1], rawget(VD, "_size")[1]
    local sw = rawget(TSF.sortDropdown, "_size")[1]
    EXPECT(mw == 151 and vw == 160 and sw == 119, "widths " .. mw .. " " .. vw .. " " .. sw)
    -- rawget: these stub frames make up a table for any missing field
    EXPECT(rawget(MD, "shrinkToFit") == true and rawget(VD, "shrinkToFit") ~= true
           and rawget(TSF.sortDropdown, "shrinkToFit") ~= true and rawget(TSF.catDropdown, "shrinkToFit") ~= true
           and rawget(TSF.diffDropdown, "shrinkToFit") ~= true, "shrinkToFit set on the wrong buttons")
    rawset(GameFontNormalSmall, "GetFont", function() return "Fonts\\ARIALN.TTF", 10, "" end)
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
    EXPECT(fit(MD, "Bags + bank + alts", 131) == 10, "Materials shrank at exactly its width")
    EXPECT(fit(VD, "Learnable now (888)", 125) == nil, "View changed its font")
    local sortSize
    rawset(TSF.sortDropdown.btnText, "SetFont", function(_, _, s) sortSize = s end)
    TSF.sortDropdown:SetValue("Sort: Category ^", "Category")
    rawset(TSF.sortDropdown.btnText, "SetFont", nil)
    EXPECT(sortSize == nil, "Sort changed its font")
    rawset(GameFontNormalSmall, "GetFont", nil)
    MD:SetValue("All"); VD:SetValue("Known")

    T.GetRecipeInfo = realInfo
    lw.rank, lw.maxRank = keepRank, keepMax
    st.sortBy, st.sortAsc, st.showTab, st.searchText = keepSort, keepAsc, keepTab, keepSearch
    st.selected = nil
    T.CloseTradeSkill(); FLUSH()
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
end)()
print("  PASS F142 2.2.9 TEST-C: at a cap a known recipe takes its range's color, top cap too; no range, no cap read or below the cap stays grey; the Skill-ups sort follows color at cap; the train-the-next-rank hint shows at a cap below 300 on known colored recipes only; Materials drops one font size only when the label does not fit, the other buttons never; Sort 119, Materials 151, View 160 wide")

-- F143 2.2.9 TEST-D: recipe favorites (Hircus). The detail panel's star
-- pins a recipe in a Favorites group at the top of the list in every sort,
-- moved out of its category, never twice, still under every filter; the
-- row gets a gold star on its icon. Sorts without categories put the rest
-- under "Recipes"; the Vendor shuffle view has no group. Saved account
-- wide by spell ID, or "profession|name" with none.
;(function()
    local PB = ProfBuddy
    local TSF = PB.TradeSkillFrame
    local st = TSF.state
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    C_TradeSkillUI.CloseTradeSkill(); FLUSH()
    C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH()
    local favs = PB:FavoriteRecipes()
    local keepFavs = {}
    for k, v in pairs(favs) do keepFavs[k] = v; favs[k] = nil end
    local keep = { st.showTab, st.sortBy, st.sortAsc, st.searchText, st.selected, st.collapsed, st.scrollOffset }
    st.showTab, st.searchText, st.sortBy, st.sortAsc, st.collapsed, st.scrollOffset = "known", "", "Category", true, {}, 0
    TSF:RefreshRecipeList()
    local function count(name)
        local n = 0
        for _, e in ipairs(st.recipes) do if e.name == name then n = n + 1 end end
        return n
    end
    EXPECT(count("Favorites") == 0, "a Favorites group with nothing starred")
    -- the last recipe in the list, so it visibly moves to the top
    local target
    for _, e in ipairs(st.recipes) do if not e.isHeader then target = e end end
    EXPECT(target and target.spellID, "no recipe with a spell ID to star")
    st.selected = target.name
    TSF:RefreshDetailPanel()
    local p = rawget(TSF.favBtn, "_lastPoint")
    EXPECT(p and p[1] == "RIGHT" and p[3] == "LEFT", "the star is not left of Share")
    TSF.favBtn:GetScript("OnClick")(TSF.favBtn)
    EXPECT(PB:IsFavoriteRecipe(target.spellID, st.profName, target.name) and favs[target.spellID] == true,
           "the star did not save by spell ID")
    EXPECT(PB.db.favorites.recipes == favs, "not saved account wide")
    local r1, r2 = st.recipes[1], st.recipes[2]
    EXPECT(r1.isHeader and r1.name == "Favorites" and r1.count == 1 and r2.name == target.name,
           "Category sort: no Favorites group on top: " .. tostring(r1.name) .. " / " .. tostring(r2.name))
    EXPECT(count(target.name) == 1, "the favorite shows twice")
    EXPECT(st.recipes[3].isHeader and st.recipes[3].name ~= "Recipes", "Category sort: a Recipes header")
    -- the row's gold star, on that row only (before the name when the row
    -- has no icon); the stub textures record Show and Hide here
    for _, row in ipairs(TSF.listRows) do
        rawset(row.favStar, "Show", function(t) rawset(t, "_on", true) end)
        rawset(row.favStar, "Hide", function(t) rawset(t, "_on", false) end)
    end
    TSF:UpdateListRows()
    local function starred(row)
        return rawget(row.favStar, "_on") == true or (row.nameText:GetText() or ""):find("FavoritesIcon", 1, true) ~= nil
    end
    EXPECT(starred(TSF.listRows[2]) and not starred(TSF.listRows[4]), "the row star")
    -- a sort without categories: the rest under Recipes
    st.sortBy = "Name"
    TSF:RefreshRecipeList()
    EXPECT(st.recipes[1].name == "Favorites" and st.recipes[2].name == target.name
           and st.recipes[3].isHeader and st.recipes[3].name == "Recipes", "Name sort: " .. tostring(st.recipes[3].name))
    -- a filter that leaves it out leaves out the group
    st.searchText = "zzzz no such recipe"
    TSF:RefreshRecipeList()
    EXPECT(count("Favorites") == 0, "the Favorites group ignores the search")
    st.searchText = ""
    -- the Vendor shuffle view (prices on, every recipe a profitable
    -- shuffle here): one list, no group
    local PR = PB.Prices
    local keepShow, keepShuffle = PB.db.settings.showPrices, rawget(PR, "ShuffleCached")
    PB.db.settings.showPrices = true
    PR.ShuffleCached = function() return { profit = 100000 } end
    st.showTab = "vendor"
    TSF:RefreshRecipeList()
    local onVendor
    for _, e in ipairs(st.recipes) do
        if not onVendor and not e.isHeader and e.name ~= target.name then onVendor = e end
    end
    EXPECT(onVendor, "nothing on the Vendor shuffle view")
    PB:SetFavoriteRecipe(onVendor.spellID, st.profName, onVendor.name, true)
    TSF:RefreshRecipeList()
    EXPECT(count("Favorites") == 0 and count("Recipes") == 0 and count(onVendor.name) == 1,
           "a group on the Vendor shuffle view")
    PB:SetFavoriteRecipe(onVendor.spellID, st.profName, onVendor.name, false)
    PB.db.settings.showPrices, PR.ShuffleCached = keepShow, keepShuffle
    st.showTab, st.sortBy = "known", "Category"
    TSF:RefreshRecipeList()
    -- unstar: back in its category, the flag gone
    TSF.favBtn:GetScript("OnClick")(TSF.favBtn)
    EXPECT(not PB:IsFavoriteRecipe(target.spellID, st.profName, target.name) and next(favs) == nil, "unstar")
    EXPECT(count("Favorites") == 0 and count(target.name) == 1, "unstar: still in a group")
    for _, e in ipairs(st.recipes) do EXPECT(e.inFavorites ~= true, "inFavorites kept on " .. tostring(e.name)) end
    -- no spell ID: keyed by profession and name, an unknown recipe too
    PB:SetFavoriteRecipe(nil, "Leatherworking", "PB Unknown Recipe", true)
    EXPECT(favs["Leatherworking|PB Unknown Recipe"] == true
           and TSF:IsFavoriteEntry({ name = "PB Unknown Recipe" }), "the name key")
    PB:SetFavoriteRecipe(nil, "Leatherworking", "PB Unknown Recipe", false)
    EXPECT(next(favs) == nil, "the name key not removed")
    for k, v in pairs(keepFavs) do favs[k] = v end
    st.showTab, st.sortBy, st.sortAsc, st.searchText, st.selected, st.collapsed, st.scrollOffset =
        keep[1], keep[2], keep[3], keep[4], keep[5], keep[6], keep[7]
    TSF:RefreshRecipeList()
end)()
print("  PASS F143 2.2.9 TEST-D: recipe favorites: the star left of Share saves by spell ID, account wide; a Favorites group on top in every sort, moved not duplicated, a Recipes header in a sort without categories, none on the Vendor shuffle view or when a filter leaves the favorites out; the row star; unstar puts it back; a recipe with no spell ID keyed by profession and name")

-- F144 2.2.9 TEST-D: Show totals (Kluga). A checkbox under the price line;
-- on, the price line for every craft under it: the Craft box number when
-- it is above 1 and below Can make, otherwise Can make (m4ru 12-20); no
-- line at Can make 0. Saved account wide, off by default.
;(function()
    local PB = ProfBuddy
    local P, S, TSF = PB.Prices, PB.db.settings, PB.TradeSkillFrame
    local st = TSF.state
    local function plain(t)
        return ((t or ""):gsub("|T[^|]*|t", function(icon)
            return icon:find("GoldIcon") and "g" or icon:find("SilverIcon") and "s" or "c"
        end):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""))
    end
    local keepS = { S.showPrices, S.priceAuctionator, S.priceVendorSell, S.priceBetterSale, S.showPriceTotals, S.skipVendorReagents }
    local keepAuc, keepItem = Auctionator, C_Item.GetItemInfo
    local keepSel, keepTab = st.selected, st.showTab
    EXPECT(S.showPriceTotals == false, "default: " .. tostring(S.showPriceTotals))
    S.showPrices, S.priceAuctionator, S.priceVendorSell, S.priceBetterSale, S.skipVendorReagents = true, true, true, false, false
    P:ClearRecorded()
    local AUC = { [2318] = 50, [2934] = 10, [7276] = 300, [2302] = 10, [2320] = 25 }
    Auctionator = { API = { v1 = {
        GetAuctionPriceByItemID = function(_, id) return AUC[id] end,
        GetAuctionAgeByItemID = function() return 0 end,
    } } }
    local SELL = { [7276] = 400, [2318] = 5 }
    C_Item.GetItemInfo = function(id)
        if SELL[id] then return "x", nil, 1, 5, 1, "Armor", "Cloth", 1, "", 1, SELL[id], 4, 1, 2 end
    end
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    C_TradeSkillUI.CloseTradeSkill(); FLUSH()
    C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH()
    st.showTab, st.searchText, st.sortBy, st.sortAsc = "known", "", "Category", true
    TSF:RefreshRecipeList()
    st.selected = "Handstitched Leather Cloak"
    local cloak = TSF:GetSelectedRecipe()
    local cb, line, box = TSF.detTotalsCB, TSF.detTotals, TSF.qtyBox
    local function draw(avail)
        cloak.numAvail = avail
        TSF:RefreshDetailPanel()
        return line:IsShown() and plain(line:GetText()) or nil
    end
    local function typed(q)
        box:SetText(tostring(q))
        box:GetScript("OnTextChanged")(box)
        return line:IsShown() and plain(line:GetText()) or nil
    end
    local function click(on) rawset(cb, "GetChecked", function() return on end); cb:GetScript("OnClick")(cb) end
    -- off: the checkbox under the price line, no totals
    EXPECT(draw(41) == nil and cb:IsShown() and cb.text:GetText() == "Show totals", "off")
    EXPECT(plain(TSF.detPrice:GetText()) == "Cost: 70c   Auction: 3s, vendor 4s   Profit: +2s 15c (307% ROI)", "price line: " .. plain(TSF.detPrice:GetText()))
    local p = rawget(cb, "_lastPoint")
    EXPECT(p and p[2] == TSF.detPrice and p[3] == "BOTTOMLEFT", "the checkbox is not under the price line")
    EXPECT(TSF:CanMakeBottom() == cb, "off: the panel goes on under the checkbox")
    -- on: Kluga's x 41, from Can make with the Craft box at 1
    click(true)
    EXPECT(S.showPriceTotals == true, "the checkbox did not save")
    local want41 = "Total for 41 crafts: Cost 28s 70c, Auction 1g 23s, vendor 1g 64s, Profit +88s 15c"
    EXPECT(draw(41) == want41, "x 41: " .. tostring(draw(41)))
    EXPECT(TSF:CanMakeBottom() == line, "on: the panel goes on under the totals")
    -- the Craft box: above 1 and below Can make counts, otherwise Can make
    EXPECT(typed(10) == "Total for 10 crafts: Cost 7s, Auction 30s, vendor 40s, Profit +21s 50c", "box 10: " .. tostring(typed(10)))
    EXPECT(typed(1) == want41, "box 1: " .. tostring(typed(1)))
    EXPECT(typed(50) == want41, "box above Can make: " .. tostring(typed(50)))
    EXPECT(typed(41) == want41, "box at Can make: " .. tostring(typed(41)))
    -- an enchant (no item) has no Craft box: Can make
    typed(10)
    local keepItemID = cloak.itemID
    cloak.itemID = 0
    TSF:ShowPriceTotals()
    EXPECT(plain(line:GetText()) == want41, "an enchant counted the Craft box: " .. plain(line:GetText()))
    cloak.itemID = keepItemID
    typed(1)
    -- one craft
    EXPECT(draw(1) == "Total for 1 craft: Cost 70c, Auction 3s, vendor 4s, Profit +2s 15c", "x 1: " .. tostring(draw(1)))
    -- Can make 0: no line, the checkbox stays
    EXPECT(draw(0) == nil and cb:IsShown() and TSF:CanMakeBottom() == cb, "Can make 0")
    -- an unknown recipe: no line
    cloak.isKnown = false
    EXPECT(draw(41) == nil, "unknown recipe")
    cloak.isKnown = true
    -- the better sale price only: the totals follow the price line
    S.priceBetterSale = true
    EXPECT(draw(3) == "Total for 3 crafts: Cost 2s 10c, Vendor 12s, Profit +9s 90c", "better: " .. tostring(draw(3)))
    S.priceBetterSale = false
    -- Show prices off: no checkbox
    S.showPrices = false
    EXPECT(draw(41) == nil and not cb:IsShown(), "Show prices off")
    S.showPrices = true
    -- off again
    click(false)
    EXPECT(S.showPriceTotals == false and draw(41) == nil, "off again")
    -- the formatter: items for a yield, a range, a missing price
    local r = { missing = 0, total = 100, cost = 100, sell = 60, yield = 2, profit = 14 }
    EXPECT(plain(P:TotalsText(r, 3)) == "Total for 3 crafts (6 items): Cost 3s, Auction 3s 60c, Profit +42c", "yield: " .. plain(P:TotalsText(r, 3)))
    r.yieldMin, r.yieldMax = 1, 3
    EXPECT(plain(P:TotalsText(r, 3)):find("(3-9 items):", 1, true), "range: " .. plain(P:TotalsText(r, 3)))
    r = { missing = 1, total = 50, cost = 50, sell = 60, yield = 1, profit = 4 }
    EXPECT(plain(P:TotalsText(r, 3)) == "Total for 3 crafts: Cost 1s 50c+, Auction 1s 80c", "missing: " .. plain(P:TotalsText(r, 3)))
    -- too long for the panel: whole pieces move down
    local n = 0
    EXPECT(select(2, P:TotalsText({ missing = 0, total = 100, cost = 100, sell = 60, yield = 1, profit = 4 }, 3,
        function(t) n = n + 1; return #plain(t) <= 30 end):gsub("\n", "")) >= 1 and n > 0, "no wrap")
    S.showPrices, S.priceAuctionator, S.priceVendorSell, S.priceBetterSale, S.showPriceTotals, S.skipVendorReagents =
        keepS[1], keepS[2], keepS[3], keepS[4], keepS[5], keepS[6]
    Auctionator, C_Item.GetItemInfo = keepAuc, keepItem
    st.selected, st.showTab = keepSel, keepTab
    TSF:RefreshRecipeList()
end)()
print("  PASS F144 2.2.9 TEST-D: Show totals: off by default and saved; the checkbox under the price line with Show prices on; Kluga's x 41 from Can make; the Craft box above 1 and below Can make counts, 1 or above Can make does not; an enchant uses Can make; one craft; no line at Can make 0 or on an unknown recipe; follows the better sale price; items for a yield or a range; a missing price keeps its + and drops the note; whole pieces wrap")

-- F145 2.2.9 TEST-E: grey recipes sort by learn level, highest first
-- (Hircus: a weaker enchant sat above a stronger one); a row name stops at
-- the right-hand text whenever there is any (Sushi: long enchant names ran
-- under "320 to yellow"); Source is 151 wide like Materials, so both end
-- 4 short of View as Source did in 2.2.8.
;(function()
    local PB = ProfBuddy
    local TSF = PB.TradeSkillFrame
    local st = TSF.state
    local T, FX = C_TradeSkillUI, FOREVER_FIXTURE
    local lw = FX.professions["Leatherworking"]
    local keepRank, keepMax = lw.rank, lw.maxRank
    local realInfo = T.GetRecipeInfo
    -- at the top cap every fixture recipe is grey
    T.GetRecipeInfo = function(id)
        local info = realInfo(id)
        if info then info.canSkillUp = false end
        return info
    end
    lw.rank, lw.maxRank = 300, 300
    if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
    T.CloseTradeSkill(); FLUSH()
    T.OpenTradeSkill(165); TS_LIST_READY(); FLUSH()
    local keepSort, keepAsc, keepTab, keepSearch = st.sortBy, st.sortAsc, st.showTab, st.searchText
    -- the fixture has one recipe per category: four more greys in one
    -- category, two at the same level
    local fakes = { { "PB Grey Low", 50 }, { "PB Grey Top B", 200 }, { "PB Grey Mid", 120 }, { "PB Grey Top A", 200 } }
    for i, f in ipairs(fakes) do
        st.allRecipes[f[1]] = { name = f[1], difficulty = "trivial", skillReq = f[2], category = "PB Test Greys",
                                spellID = 999100 + i, numAvail = 0 }
        table.insert(st.recipeOrder, f[1])
    end

    -- consecutive known grey recipes in one category: level down (up for
    -- Skill-ups v), then name; returns how many pairs differed in level
    local function greys(sortBy, asc, label, highFirst)
        st.sortBy, st.sortAsc, st.showTab, st.searchText = sortBy, asc, "known", ""
        TSF:RefreshRecipeList()
        local prev, n, greysSeen = nil, 0, 0
        for _, r in ipairs(st.recipes) do
            if r.isHeader then prev = nil
            elseif r.isKnown and r.difficulty == "trivial" then
                greysSeen = greysSeen + 1
                if prev and prev.category == r.category then
                    local a, b = prev.skillReq or 0, r.skillReq or 0
                    if a ~= b then
                        n = n + 1
                        EXPECT((a > b) == highFirst, label .. ": " .. prev.name .. " (" .. a .. ") before "
                               .. r.name .. " (" .. b .. ")")
                    else
                        EXPECT(prev.name < r.name, label .. ": same level not A to Z at " .. r.name)
                    end
                end
                prev = r
            else prev = nil end
        end
        EXPECT(greysSeen >= 3, label .. ": fixture not grey")
        return n
    end
    EXPECT(greys("Category", true, "Category ^", true) > 0, "Category: no two greys with different levels")
    EXPECT(greys("Category", false, "Category v", true) >= 0, "Category v")
    EXPECT(greys("Skill-ups", true, "Skill-ups ^", true) > 0, "Skill-ups: no two greys with different levels")
    EXPECT(greys("Skill-ups", false, "Skill-ups v", false) > 0, "Skill-ups v")

    for _, f in ipairs(fakes) do
        st.allRecipes[f[1]] = nil
        for i = #st.recipeOrder, 1, -1 do
            if st.recipeOrder[i] == f[1] then table.remove(st.recipeOrder, i) end
        end
    end

    -- the row name stops at the right-hand text, list prices off too
    local P = PB.Prices
    local keepShows = rawget(P, "ListShows")
    P.ListShows = function() return "none" end
    lw.rank, lw.maxRank = keepRank, keepMax
    T.GetRecipeInfo = realInfo
    T.CloseTradeSkill(); FLUSH()
    T.OpenTradeSkill(165); TS_LIST_READY(); FLUSH()
    local checked = 0
    for _, tab in ipairs({ "known", "missing" }) do
        for _, sortBy in ipairs({ "Skill-ups", "Category" }) do
            st.sortBy, st.sortAsc, st.showTab = sortBy, true, tab
            TSF:RefreshRecipeList()
            for _, row in ipairs(TSF.listRows) do
                local rt = row:IsShown() and row.rightText:GetText()
                if rt and rt ~= "" and not rawget(row, "isHeaderRow") then
                    local lp = rawget(row.nameText, "_lastPoint")
                    if lp and lp[1] == "RIGHT" then
                        checked = checked + 1
                        EXPECT(lp[2] == row.rightText and lp[3] == "LEFT",
                               tab .. " " .. sortBy .. ": name runs under \"" .. rt .. "\"")
                    end
                end
            end
        end
    end
    EXPECT(checked >= 4, "no rows with right-hand text checked: " .. checked)
    P.ListShows = keepShows

    -- Source in Materials' spot and width, 4 short of View
    local src, MD = TSF.sourceDropdown, TSF.materialsDropdown
    EXPECT(rawget(src, "_size")[1] == 151 and rawget(MD, "_size")[1] == 151, "Source " .. rawget(src, "_size")[1])
    local used = 12 + rawget(TSF.sortDropdown, "_size")[1] + 4 + rawget(TSF.catDropdown, "_size")[1] + 4
        + rawget(TSF.diffDropdown, "_size")[1] + 4 + 151 + 4 + rawget(TSF.viewDropdown, "_size")[1] + 12
    EXPECT(used == rawget(TSF.frame, "_size")[1], "toolbar adds up to " .. used)

    st.sortBy, st.sortAsc, st.showTab, st.searchText = keepSort, keepAsc, keepTab, keepSearch
    TSF:RefreshRecipeList()
end)()
print("  PASS F145 2.2.9 TEST-E: grey recipes by learn level, highest first (lowest for v), in the Category and Skill-ups sorts, same level A to Z; a row name stops at any right-hand text with list prices off; Source 151 wide like Materials, ending 4 short of View")

-- F146 2.2.10 CD-G: Find a Crafter shows each crafter's cooldown, ready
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
    local PROF, SA, SB, SO, SP = "Alchemy", 17187, 17559, 11479, 3753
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

    TSF.frame:Hide(); FLUSH()
    OP.findBox:SetText(""); OP.findFrame:Hide()
    time = keepTime
    PB.db.contacts, PB.db.settings.cooldownStaleDays = keepContacts, keepDays
    for k in pairs(chars) do if keepChars[k] == nil then chars[k] = nil end end
end)()
print("  PASS F146 2.2.10 CD-G: Find a Crafter shows Ready or the time left after each crafter, ready first, then soonest, then old syncs in gray (never synced too); a shared timer counts for all its recipes; the hover, the 30 s countdown, the days setting; the order view says when a friend synced, not an alt; a recipe without a cooldown as before")

-- F147 2.2.10 TEST-B: Blizzard's profession window first loads in combat (K
-- as the session's first press). m4ru's 2026-12-23 BugSack: ProfessionsFrame:
-- SetPoint() blocked in AdoptSharedFrame, and K dead until a reload
;(function()
    local keepICL = InCombatLockdown
    local create = CreateFrame
    local function fight(on)
        if on then FIRE("PLAYER_REGEN_DISABLED"); InCombatLockdown = function() return true end
        else InCombatLockdown = keepICL; FIRE("PLAYER_REGEN_ENABLED"); FLUSH() end
    end
    -- a session where the window has not loaded yet; the game protects it
    local function fresh()
        if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide() end
        C_TradeSkillUI.CloseTradeSkill(); FLUSH()
        if rawget(_G, "ProfessionsFrame") then rawset(ProfessionsFrame, "_shown", false) end
        ProfessionsFrame = nil
        TSF._killedFrames.ProfessionsFrame = nil
        UIPanelWindows.ProfessionsFrame, PANEL_SLOT = nil, false
        MARK(UIPanelWindows, "ProfessionsFrame", false)
        BOOK_PROTECTED = true
        BLOCKED, BLOCKED_TRACE, TS_CALLS = {}, {}, {}
        CreateFrame = function(t, name, ...)
            local f = create(t, name, ...)
            if name == "ProfessionsFrame" then rawset(f, "_secure", true) end
            return f
        end
    end
    local function clean(what)
        EXPECT(#BLOCKED == 0, what .. ": blocked " .. table.concat(BLOCKED, ", "))
    end
    local function adopted(what)
        local PF = ProfessionsFrame
        EXPECT(type(rawget(PF, "Show")) == "function", what .. ": no gate after combat")
        EXPECT(UIPanelWindows.ProfessionsFrame == nil and not PF:GetAttribute("UIPanelLayout-defined"),
               what .. ": the panel manager still has the window")
        EXPECT(PANEL_SLOT == false, what .. ": the panel slot is still taken")
        EXPECT(PF:GetNumPoints() == 1, what .. ": the window has no position")
        EXPECT((rawget(PF, "_lastPoint") or {})[4] == 51, what .. ": the window is not in Blizzard's spot")
        EXPECT(TSF._killedFrames.ProfessionsFrame and not next(TSF._gateWaits), what .. ": still waiting")
    end
    BLOCK_RECORD = true

    -- K in combat, the book left open: Blizzard's own code runs alone, and
    -- the book is still up on its page when combat ends
    fresh(); fight(true)
    ToggleProfessionsBook(); FLUSH()
    clean("first K")
    EXPECT(ProfessionsFrame:IsShown() and PANEL_MANAGED[#PANEL_MANAGED] == true, "first K in combat did not open Blizzard's book")
    EXPECT(rawget(ProfessionsFrame, "Show") == nil and TSF._gateWaits.ProfessionsFrame, "PB touched the book in combat")
    local shows = 0
    EventRegistry:RegisterCallback("ProfessionsFrame.Show", function() shows = shows + 1 end, { order = 99 })
    TS_CALLS = {}
    fight(false)
    clean("combat end"); adopted("book open")
    EXPECT(ProfessionsFrame:IsShown() and ProfessionsFrame.BookPage:IsShown(), "the book closed when combat ended")
    EXPECT(TS.open == nil, "putting the book back opened a profession")
    EXPECT(not SCRIPT_MARKED.OnShow, "PB replaced the window's OnShow")
    ToggleProfessionsBook()
    EXPECT(not ProfessionsFrame:IsShown(), "K did not close the book after combat")
    ToggleProfessionsBook()
    EXPECT(ProfessionsFrame:IsShown() and PANEL_MANAGED[#PANEL_MANAGED] == false, "K after combat did not open the book in PB's way")
    ToggleProfessionsBook()

    -- the next fight: K still works, as it did for a window loaded earlier
    fight(true)
    EXPECT(rawget(ProfessionsFrame, "Show") == nil, "the gate stayed on in the next fight")
    fight(false)
    EXPECT(type(rawget(ProfessionsFrame, "Show")) == "function", "the gate did not come back")

    -- 2.2.10 TEST-D, m4ru's two 2026-12-24 BugSacks: K in a LATER fight, with
    -- the window already PB's, gave ProfessionsFrame:Show() blocked (TEST-B),
    -- then BookPage:Show() blocked once a fight had ended with the book open
    -- (TEST-C). For a window first loaded in combat and one loaded before it.
    for _, first in ipairs({ "combat", "calm" }) do
        local w = "later fight (" .. first .. ")"
        fresh()
        if first == "combat" then fight(true); ToggleProfessionsBook(); FLUSH(); fight(false) else ToggleProfessionsBook(); FLUSH() end
        EXPECT(ProfessionsFrame:IsShown(), w .. ": the book is not open to start")
        ToggleProfessionsBook()
        local function K(open, what)
            ToggleProfessionsBook(); FLUSH()
            clean(w .. ", " .. what)
            EXPECT(ProfessionsFrame:IsShown() == open, w .. ", " .. what .. ": K did not " .. (open and "open" or "close") .. " the book")
            EXPECT(not open or ProfessionsFrame.BookPage:IsShown(), w .. ", " .. what .. ": not on the book page")
        end
        for round = 1, 3 do
            local r = "round " .. round
            fight(true)
            EXPECT(issecurevariable(UIPanelWindows, "ProfessionsFrame") and issecurevariable(ProfessionsFrame, "selectedSkillLine"),
                   w .. ": a fight started with a key still blamed on PB")
            K(true, r .. " open"); K(false, r .. " close"); K(true, r .. " open again")
            -- left open: still up after the fight, and never hidden for it
            local hides, realHide = 0, ProfessionsFrame.Hide
            rawset(ProfessionsFrame, "Hide", function(...) hides = hides + 1; return realHide(...) end)
            fight(false)
            rawset(ProfessionsFrame, "Hide", nil)
            clean(w .. ", end"); adopted(w)
            EXPECT(ProfessionsFrame:IsShown() and ProfessionsFrame.BookPage:IsShown() and hides == 0,
                   w .. ": the book closed or blinked when combat ended")
            EXPECT(not SCRIPT_MARKED.OnShow, w .. ": PB replaced the window's OnShow")
            -- open before the next fight: K closes it there
            fight(true); K(false, r .. " closes an open book"); fight(false)
            EXPECT(not ProfessionsFrame:IsShown(), w .. ": a closed book reopened")
        end
        -- after a profession, with PB's window: the book, then the next fight.
        -- Two rounds: PB hides Blizzard's window its own way each time.
        for round = 1, 2 do
            local r = "after a profession " .. round
            fight(true); K(true, r .. ", open")
            C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH()
            clean(w .. ", " .. r)
            fight(false); clean(w .. ", " .. r .. ", end"); adopted(w .. ", " .. r)
            EXPECT(not ProfessionsFrame:IsShown() and TSF.frame:IsShown() and TS.open == "Leatherworking",
                   w .. ": PB did not take the profession when combat ended")
            TSF.frame:Hide(); C_TradeSkillUI.CloseTradeSkill(); FLUSH()
            K(true, r .. ", calm open"); K(false, r .. ", calm close")
            fight(true); K(true, r .. ", K"); K(false, r .. ", K again"); fight(false)
            -- the fight right after a profession closes, no K in between: the
            -- book page, not that profession again
            C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH()
            TSF.frame:Hide(); C_TradeSkillUI.CloseTradeSkill(); FLUSH()
            TS_CALLS = {}
            fight(true); K(true, r .. ", straight to K")
            EXPECT(not called("OpenTradeSkill"), w .. ": K in combat reopened the last profession")
            K(false, r .. ", straight to K, close"); fight(false)
        end
    end

    -- K twice in combat (open, close): nothing reopens at the end
    fresh(); fight(true)
    ToggleProfessionsBook(); ToggleProfessionsBook(); FLUSH()
    clean("K twice")
    EXPECT(not ProfessionsFrame:IsShown(), "the second K did not close the book")
    fight(false)
    clean("K twice, end"); adopted("book closed")
    EXPECT(not ProfessionsFrame:IsShown(), "a closed book reopened when combat ended")
    ToggleProfessionsBook()
    EXPECT(ProfessionsFrame:IsShown() and ProfessionsFrame.BookPage:IsShown(), "K dead after the fight")
    ToggleProfessionsBook()

    -- a profession opened in combat as the first load: Blizzard's window
    -- shows it, and PB takes it over when combat ends without closing it
    fresh(); fight(true)
    C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH()
    clean("profession")
    EXPECT(ProfessionsFrame:IsShown(), "Blizzard's window did not open the profession")
    TS_CALLS = {}
    fight(false)
    clean("profession, end"); adopted("profession")
    EXPECT(not ProfessionsFrame:IsShown() and TSF.frame:IsShown() and st.profName == "Leatherworking",
           "PB did not take the profession when combat ended")
    EXPECT(TS.open == "Leatherworking", "taking it over closed the profession")
    TSF.frame:Hide(); FLUSH()

    -- first load out of combat: at once, as before
    fresh()
    ToggleProfessionsBook(); FLUSH()
    clean("no combat"); adopted("no combat")
    EXPECT(ProfessionsFrame:IsShown() and PANEL_MANAGED[#PANEL_MANAGED] == false, "K out of combat went to the panel manager")
    ToggleProfessionsBook()

    BLOCK_RECORD, BOOK_PROTECTED = false, nil
    CreateFrame, InCombatLockdown = create, keepICL
end)()
print("  PASS F147 2.2.10 TEST-B: the profession window first loaded in combat: K and a profession run Blizzard's code alone, nothing blocked; PB takes over when combat ends, an open book stays up, K works after; K in later fights opens and closes it too (TEST-D)")

-- F148 2.2.10 TEST-F: the bag check (Rockslam's report, m4ru's 2026-12-25
-- repro). Blizzard keeps one list of bag windows and builds it on first
-- use; a bag opened from a list an addon built holds item buttons marked as
-- the addon's, and using an item from it in combat is blocked. The model
-- below follows ContainerFrame.lua: IsBagOpen, OpenAllBags and the list.
;(function()
    local names = { "IsBagOpen", "OpenAllBags", "ContainerFrameCombinedBags", "ContainerFrameContainer" }
    local keep = {}
    for _, n in ipairs(names) do keep[n] = rawget(_G, n) end
    local keepICL = InCombatLockdown
    local combat = false
    InCombatLockdown = function() return combat end

    local combined, list, listBy, reopened, touched
    -- PB's own call or the player's: byPlayer is true inside player()
    local byPlayer = false
    local function player(fn, ...) byPlayer = true; local r = fn(...); byPlayer = false; return r end
    local function Window(id)
        return setmetatable({ _shown = false, _id = id }, {
            __index = { IsShown = function(w) return w._shown end, GetID = function(w) return w._id end },
            __newindex = function(_, k) touched = k end })
    end
    local function List()
        if not list then
            list, listBy = {}, byPlayer and "player" or "ProfessionBuddy"
            if combined then list[1] = ContainerFrameCombinedBags end
            for _, w in ipairs(ContainerFrameContainer.ContainerFrames) do list[#list + 1] = w end
        end
        return list
    end
    local function Mark(w)
        rawset(w, "_items", (listBy == "player" and byPlayer) and "player" or "ProfessionBuddy")
        rawset(w, "_shown", true)
    end
    local function fresh(useCombined)
        combined, list, listBy, reopened, touched = useCombined, nil, nil, 0, nil
        ContainerFrameCombinedBags = Window(0)
        ContainerFrameContainer = { ContainerFrames = {} }
        for i = 1, 13 do ContainerFrameContainer.ContainerFrames[i] = Window(0) end
        for _, k in ipairs({ "_cur", "_prev" }) do wipe(TSF._bagTracker[k]) end
    end
    IsBagOpen = function(id)
        if ContainerFrameCombinedBags:IsShown() then return true end
        for _, w in ipairs(List()) do
            if w:IsShown() and w:GetID() == id then return true end
        end
        return false
    end
    OpenAllBags = function()
        reopened = reopened + 1
        for id = 0, 4 do if IsBagOpen(id) then return end end
        List()
        if combined then return Mark(ContainerFrameCombinedBags) end
        for id = 0, 4 do
            local w = ContainerFrameContainer.ContainerFrames[id + 1]
            rawset(w, "_id", id); Mark(w)
        end
    end
    local function closeBags()
        rawset(ContainerFrameCombinedBags, "_shown", false)
        for _, w in ipairs(ContainerFrameContainer.ContainerFrames) do rawset(w, "_shown", false) end
    end
    local function anyShown()
        if ContainerFrameCombinedBags:IsShown() then return true end
        for _, w in ipairs(ContainerFrameContainer.ContainerFrames) do if w:IsShown() then return true end end
        return false
    end
    -- right-click an item in the first open bag, as the player
    local function useItem(what)
        local w = ContainerFrameCombinedBags:IsShown() and ContainerFrameCombinedBags or ContainerFrameContainer.ContainerFrames[1]
        EXPECT(w:IsShown(), what .. ": no bag open")
        EXPECT(not combat or w._items == "player", what .. ": [ADDON_ACTION_FORBIDDEN] AddOn '" .. tostring(w._items)
               .. "' tried to call the protected function 'UseContainerItem()'.")
    end
    local tracker = TSF._bagTracker
    local function frames(n) for _ = 1, n or 2 do local f = tracker:GetScript("OnUpdate"); if f then f(tracker) end end end
    local function openProf() C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY(); FLUSH() end
    local function closeAll() C_TradeSkillUI.CloseTradeSkill(); FLUSH(); if TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end end
    closeAll()

    for _, c in ipairs({ true, false }) do
        local w = c and "combined bags" or "separate bags"

        -- m4ru's part C: closed bags, a fight, bags opened for the first
        -- time in it, an item used
        fresh(c); frames(5)
        local built = listBy
        combat = true; frames(2)
        player(OpenAllBags); frames(2)
        useItem(w .. ", first opened in a fight")
        EXPECT(built == nil, w .. ": PB built Blizzard's list of bag windows")
        combat = false; closeBags()

        -- bags open and still open: PB opens the profession and leaves them
        fresh(c); player(OpenAllBags); frames(2); reopened = 0
        openProf()
        EXPECT(TSF.frame:IsShown(), w .. ": PB did not open")
        EXPECT(reopened == 0 and anyShown(), w .. ": PB opened bags that were already open")
        EXPECT(tracker:GetScript("OnUpdate"), w .. ": the bag check stopped")
        combat = true; useItem(w .. ", open the whole time"); combat = false
        closeAll()

        -- something closed them as the profession opened: PB opens them again
        fresh(c); player(OpenAllBags); frames(2); reopened = 0
        closeBags()
        openProf()
        EXPECT(reopened == 1 and anyShown(), w .. ": the bags did not come back")
        EXPECT(tracker:GetScript("OnUpdate"), w .. ": the bag check stopped after a reopen")
        closeAll()

        -- the same, with a fight starting before they come back
        fresh(c); player(OpenAllBags); frames(2); reopened = 0
        closeBags()
        C_TradeSkillUI.OpenTradeSkill(165); TS_LIST_READY()
        for _ = 1, 50 do
            if TSF._savedBagState == nil and #PENDING > 0 then break end
            local fn = table.remove(PENDING, 1); if fn then fn() end
        end
        EXPECT(#PENDING > 0, w .. ": no reopen waiting")
        combat = true; FLUSH()
        EXPECT(reopened == 0, w .. ": PB opened bags in combat")
        EXPECT(tracker:GetScript("OnUpdate"), w .. ": the bag check stopped after a skipped reopen")
        combat = false; closeAll()

        -- closed before: they stay closed
        fresh(c); frames(2)
        openProf()
        EXPECT(reopened == 0 and not anyShown() and list == nil, w .. ": PB opened closed bags")
        closeAll()
        EXPECT(touched == nil, w .. ": PB wrote " .. tostring(touched) .. " on a bag window")
    end

    -- one separate bag open counts; a bank bag's window does not
    fresh(false)
    local one = ContainerFrameContainer.ContainerFrames[1]
    rawset(one, "_id", 3); rawset(one, "_shown", true); frames(1)
    EXPECT(tracker._cur[3] and not tracker._cur[0], "one open bag not seen")
    rawset(one, "_id", 7); frames(1)
    EXPECT(not next(tracker._cur), "a bank bag counted as an open bag")

    -- no such windows (a client that renames them): nothing, no error
    -- false: the harness makes up a stub for a missing global
    ContainerFrameCombinedBags, ContainerFrameContainer = false, false
    frames(2)
    EXPECT(not next(tracker._cur), "bags open with no bag windows")

    for _, n in ipairs(names) do _G[n] = keep[n] end
    for _, k in ipairs({ "_cur", "_prev" }) do wipe(tracker[k]) end
    InCombatLockdown = keepICL
end)()
print("  PASS F148 2.2.10 TEST-F: the bag check asks each bag window itself and never builds Blizzard's list, so items in bags first opened in a fight work; bags that were open stay open or come back out of combat only; closed bags stay closed")

-- F149 2.2.10 TEST-F: a recipe that stays orange up to the top skill (the
-- 300/300/300/300 camping recipes) is orange at 300, not gray (Hircus). The
-- ones flat at a lower skill stay gray.
;(function()
    local PB = ProfBuddy
    local SR, S = PB.SkillRange, PB.Source
    local T, FX = C_TradeSkillUI, FOREVER_FIXTURE
    local lw = FX.professions["Leatherworking"]
    local keepRank, keepMax, realInfo = lw.rank, lw.maxRank, T.GetRecipeInfo
    local flat, low = 0, 0
    for prof, recipes in pairs(PB.RecipeDB.data) do
        for name, r in pairs(recipes) do
            local sr = r.skillRange
            if sr and sr[1] == sr[4] then
                local want = sr[1] == 300 and "optimal" or "trivial"
                if sr[1] == 300 then flat = flat + 1 else low = low + 1 end
                EXPECT(SR.Diff(sr, 300) == want, prof .. ": " .. name .. " at 300 is " .. SR.Diff(sr, 300))
            end
        end
    end
    EXPECT(flat == 12 and low > 0, "flat recipes: " .. flat .. " at 300, " .. low .. " lower")
    EXPECT(SR.Diff({ 285, 300, 300, 300 }, 300) == "optimal", "a trainer's lower learn level turned it gray")
    EXPECT(SR.Diff({ 285, 295, 300, 305 }, 300) == "easy", "a normal recipe changed at 300")
    EXPECT(SR.Diff({ 275, 290, 295, 300 }, 300) == "trivial", "a gray recipe changed at 300")

    -- a known one, as the game reports it at 300 of 300
    T.GetRecipeInfo = function(id)
        local info = realInfo(id)
        if info then info.canSkillUp = false end
        if id == 999003 then
            info = { recipeID = id, name = "Trapper's Workbench", learned = true, canSkillUp = false, relativeDifficulty = 3 }
        end
        return info
    end
    T.OpenTradeSkill(165); TS_LIST_READY(); FLUSH()
    lw.rank, lw.maxRank = 300, 300
    EXPECT(S:GetRowState(999003) == "optimal", "Trapper's Workbench at 300 is " .. tostring(S:GetRowState(999003)))
    local line = SR.Detailed({ 300, 300, 300, 300 }, 300, S:GetRowState(999003))
    EXPECT(line:find("|cffffffff>|r|cffff8000Orange", 1, true), "the detail line does not mark orange: " .. line)

    -- a friend's or alt's view: orange in the list and the details, and the
    -- label doesn't promise a skill-up; below 300 it does as before
    local TSF, chars = PB.TradeSkillFrame, PB.db.characters
    local keepAlt, said = chars["Zzf149-Test"], nil
    local function view(level)
        chars["Zzf149-Test"] = { class = "WARRIOR", realm = "Test", inventory = { bags = {}, bank = {} }, professions = {
            Blacksmithing = { level = level, maxLevel = 300, recipes = { ["Master Forge"] = {} } } } }
        said = nil
        TSF:OpenWithCharacter("Zzf149-Test", "Blacksmithing"); FLUSH()
        rawset(TSF.detDiff, "SetText", function(_, t) said = t end)
        TSF.state.selected = "Master Forge"
        TSF:RefreshDetailPanel()
        rawset(TSF.detDiff, "SetText", nil)
        return TSF.state.allRecipes["Master Forge"].difficulty, said
    end
    local d, t = view(300)
    EXPECT(d == "optimal" and t == "Difficulty: Orange: no skill gain at 300", "a friend's Master Forge at 300: " .. tostring(d) .. ", " .. tostring(t))
    d, t = view(290)
    EXPECT(d == "optimal" and t == "Difficulty: Orange: will level up", "a friend's Master Forge at 290: " .. tostring(d) .. ", " .. tostring(t))
    chars["Zzf149-Test"] = keepAlt
    TSF.frame:Hide(); FLUSH()
    T.GetRecipeInfo = realInfo
    lw.rank, lw.maxRank = keepRank, keepMax
    T.CloseTradeSkill(); FLUSH()
    if ProfBuddy.TradeSkillFrame.frame:IsShown() then ProfBuddy.TradeSkillFrame.frame:Hide(); FLUSH() end
end)()
print("  PASS F149 2.2.10 TEST-F: the 12 recipes at 300 for every color are orange at 300, in the list, the details and a friend's view, with no skill-up promised; recipes flat at a lower skill stay gray")

-- F150 2.2.10 CD-H: the item tooltip's Cooldowns lines
;(function()
    local PB = ProfBuddy
    local function TIPLINES(id) return SHOW_ITEM_TOOLTIP(GameTooltip, id) end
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
    EXPECT(n == 5 and table.concat(names, ", ") == "Mooncloth, Refined Scale of Onyxia, Transmute: Arcanite, Transmute: Elemental Fire, Transmute: Legionite", n .. " items: " .. table.concat(names, ", "))

    local RECIPE, PROF = "Transmute: Arcanite", "Alchemy"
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
    local PPROF, PLAIN = "Alchemy", "Transmute: Air to Fire"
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
print("  PASS F150 2.2.10 CD-H: 5 items get a Cooldowns section: you, alts, friends and guildmates with Ready or the time left, old syncs gray, the line limit and both boxes; plain materials and items nobody makes get none")

-- F151 2.2.10: ROI (Merder)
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
print("  PASS F151 2.2.10: ROI is whole percents up to >999%, red for a loss, gray under the Settings amount, on the detail line, its tooltip and a sorted Shuffle column, not on the totals line")

-- F152 2.2.11: Scan and Scan list (Avo), tests/scan_buttons.lua
dofile("tests/scan_buttons.lua")
SCAN_BUTTON_TESTS(function()
    C_TradeSkillUI.OpenTradeSkill(165)
    TS_LIST_READY()
    FLUSH()
end)
print("  PASS F152 2.2.11: Scan and Scan list: the items searched, who searches, the question, Stop, the auction house closing, Auctionator's names, error and few redraws, room in the header; Scan my materials as before")

-- F153: 2.2.11: ore vein and herb records that look wrong (another node's
-- main item, not in this node's own list) are left out of tooltips and of
-- what is shared, saved data untouched, until the player picks in Settings,
-- Review gathering loot.
;(function()
    local KN, GR, TSF = ProfBuddy.Knowledge, ProfBuddy.GatherReview, ProfBuddy.TradeSkillFrame
    local realTime, clock = time, 50000
    time = function() return clock end
    local keepNode, keepShared = ProfBuddyDB.nodeLoot, ProfBuddyDB.knowledgeShared
    local function it(c, min, max) return { c = c, min = min, max = max or min } end
    local function fresh()
        ProfBuddyDB.nodeLoot = {
            Mageroyal = { n = 22, prof = "Herbalism", at = 100, seenBy = {},
                          items = { [785] = it(20, 1, 3), [2452] = it(4, 1, 3), [2453] = it(2, 5, 6) } },
            Peacebloom = { n = 1, prof = "Herbalism", at = 100, seenBy = {}, items = { [765] = it(1, 2) } },
            ["Copper Vein"] = { n = 3, prof = "Mining", at = 100, seenBy = {},
                                items = { [2770] = it(3, 1), [2835] = it(1, 1), [99999] = it(1, 1) } },
        }
        ProfBuddyDB.knowledgeShared = { ["Pal One-X"] = { records = {}, since = 5, at = clock, nodeLoot = {
            Mageroyal = { n = 12, prof = "Herbalism", at = 90, items = { [785] = it(10, 1, 3), [2449] = it(2, 1, 4) } } } } }
    end
    -- the rule, over all of PB's lists: no node suspects its own items; a
    -- side item, or one PB does not know, is never suspect
    for node, idx in pairs(ProfBuddy.NodeLoot) do
        for _, row in ipairs(ProfBuddy.NodeLootTables[idx]) do EXPECT(not KN:IsSuspect(node, row[1]), node .. " suspects its own " .. row[1]) end
    end
    EXPECT(KN:IsSuspect("Mageroyal", 2453) and KN:IsSuspect("Tin Vein", 2770) and KN:IsSuspect("Copper Vein", 785), "a wrong item not suspect")
    EXPECT(not KN:IsSuspect("Earthroot", 2452) and not KN:IsSuspect("Copper Vein", 99999) and not KN:IsSuspect("Mystery Vein", 2770)
           and not KN:IsSuspect("Ooze Covered Gold Vein", 2776), "a good item suspect")

    -- tooltips: left out, with the gathers they came from
    fresh()
    local function rows(node)
        local n, list = KN:LearnedLoot(node, "node")
        local t = {}
        for _, x in ipairs(list or {}) do t[#t + 1] = x[1] .. "=" .. x[2] end
        return tostring(n) .. ":" .. table.concat(t, ",")
    end
    EXPECT(rows("Mageroyal") == "30:785=100,2452=13", "the tooltip's rows: " .. rows("Mageroyal"))
    -- shared: left out, and a record with nothing else is not sent
    local function share(since) return KN:BuildShare(since, {}, 10, 10, 10, 10, 10) end
    local g = share(0).g
    EXPECT(g.Mageroyal.n == 20 and #g.Mageroyal.i == 2 and g.Mageroyal.p == "Herbalism" and not g.Peacebloom
           and g["Copper Vein"].n == 3 and #g["Copper Vein"].i == 3, "what is shared")
    local M = ProfBuddyDB.nodeLoot.Mageroyal
    EXPECT(M.n == 22 and M.items[2453].c == 2 and M.at == 100 and ProfBuddyDB.nodeLoot.Peacebloom.n == 1, "saved data changed by itself")

    -- the login line: once, yours only
    PRINTS = {}
    GR._reminded = nil
    FIRE("PLAYER_LOGIN"); FLUSH()
    GR:Remind()
    local said = 0
    for _, l in ipairs(PRINTS) do if l:find("2 gathering loot records look wrong and are hidden", 1, true) then said = said + 1 end end
    EXPECT(said == 1 and PRINTED("Review gathering loot"), "the login line, " .. said .. " times")

    -- the window: every row ticked, the button counts; closing changes nothing
    GR:Toggle()
    local w = GR.window
    if not w:IsShown() then w:Show() end
    GR:Load()
    local function shown() local t = {}; for _, x in ipairs(w.rows) do if x:IsShown() then t[#t + 1] = x end end return t end
    local list = shown()
    EXPECT(#list == 3 and #GR.own == 2 and #GR.friends == 1, "rows: " .. #list)
    EXPECT(GR:RowText(GR.own[1]):find("^Mageroyal: .-, seen 2 times, 5 to 6 each$")
           and GR:RowText(GR.own[2]):find("^Peacebloom: .-, seen 1 time, 2 each$"), "row text: " .. GR:RowText(GR.own[1]))
    EXPECT(GR.own[1].ticked and GR.own[2].ticked and GR.friends[1].ticked, "not all ticked at the start")
    local label
    rawset(w.apply, "SetText", function(_, t) label = t end)
    GR:UpdateButton()
    EXPECT(label == "Remove 2", "button: " .. tostring(label))
    local function click(row, on)
        rawset(row, "GetChecked", function() return on end)
        row:GetScript("OnClick")(row)
        rawset(row, "GetChecked", nil)
    end
    click(list[1], false); EXPECT(label == "Remove 1", "button after one: " .. label)
    click(list[2], false); EXPECT(label == "Keep 2", "button with none ticked: " .. label)
    w:Hide()
    EXPECT(M.n == 22 and M.items[2453] and not M.items[2453].kept and ProfBuddyDB.nodeLoot.Peacebloom, "closing changed something")
    w:Show(); GR:Load()
    EXPECT(GR.own[1].ticked and label == "Remove 2", "opened again: not all ticked")

    -- remove Mageroyal's, keep Peacebloom's, show the friend's
    click(list[2], false); click(list[3], false)
    PRINTS = {}
    GR:Apply()
    EXPECT(PRINTED("removed 1, kept 1, changed 1 from friends"), "the result line: " .. table.concat(PRINTS, "|"))
    EXPECT(M.items[2453] == nil and M.n == 20 and M.items[785].c == 20 and M.items[2452].c == 4 and M.at == clock, "Mageroyal after Remove")
    local P = ProfBuddyDB.nodeLoot.Peacebloom
    EXPECT(P.n == 1 and P.items[765].kept and P.at == clock, "Peacebloom after Keep")
    EXPECT(ProfBuddyDB.knowledgeShared["Pal One-X"].nodeLoot.Mageroyal.items[2449].c == 2, "a friend's record changed")
    -- friends get both again, the friend's row shows on the tooltip
    g = share(100).g
    EXPECT(g.Mageroyal.n == 20 and g.Peacebloom and g.Peacebloom.i[1][1] == 765 and not g["Copper Vein"], "not sent again")
    EXPECT(rows("Mageroyal") == "32:785=94,2452=13,2449=6", "with the friend's shown: " .. rows("Mageroyal"))
    -- never asked about again; the friend's stays listed, unticked
    EXPECT(#GR.own == 0 and #GR.friends == 1 and not GR.friends[1].ticked and label == "Save", "after the choice")
    P.items[765].c, P.n = 9, 9
    EXPECT(#KN:SuspectLoot() == 0, "a kept record flagged again")
    PRINTS = {}; GR._reminded = nil; GR:Remind()
    EXPECT(#PRINTS == 0, "reminded about a friend's record: " .. table.concat(PRINTS, "|"))
    -- the friend sends the record again: the choice holds; hide it again
    KN:StoreShared("Pal One-X", { at = 95, records = {}, nodeLoot = { Mageroyal = { n = 13, at = 95, items = { [785] = it(10, 1, 3), [2449] = it(3, 1, 4) } } } })
    EXPECT(rows("Mageroyal"):find("2449", 1, true), "the choice went with a new record")
    GR:Load(); click(shown()[1], true); GR:Apply()
    EXPECT(not rows("Mageroyal"):find("2449", 1, true) and GR.friends[1].hidden, "hidden again")
    -- a record with only a wrong item goes entirely
    fresh(); GR:Load(); GR:Apply()
    EXPECT(ProfBuddyDB.nodeLoot.Peacebloom == nil and ProfBuddyDB.nodeLoot.Mageroyal.n == 20, "Peacebloom after Remove")
    -- a gather while the window is open is counted, not lost
    fresh(); GR:Load()
    ProfBuddyDB.nodeLoot.Mageroyal.n, ProfBuddyDB.nodeLoot.Mageroyal.items[785].c = 23, 21
    GR:Apply()
    EXPECT(ProfBuddyDB.nodeLoot.Mageroyal.n == 21, "a gather while open: " .. ProfBuddyDB.nodeLoot.Mageroyal.n)
    -- nothing wrong: says so
    ProfBuddyDB.nodeLoot, ProfBuddyDB.knowledgeShared = nil, nil
    GR:Load()
    EXPECT(#shown() == 0 and w.empty:IsShown() and label == "Save", "nothing to review")
    w:Hide()
    -- the Settings button opens it
    TSF:BuildSettingsPanel()
    EXPECT(TSF.gatherReviewBtn, "no button in Settings")
    TSF.gatherReviewBtn:GetScript("OnClick")(TSF.gatherReviewBtn)
    EXPECT(w:IsShown(), "the button did not open the window")
    w:Hide()
    ProfBuddyDB.nodeLoot, ProfBuddyDB.knowledgeShared = keepNode, keepShared
    time = realTime
end)()
print("  PASS F153 2.2.11: ore and herb records that look wrong: the rule, left out of tooltips and sharing, one login line, Review gathering loot (remove, keep, friends' shown or hidden, closing changes nothing), sent again after a choice")

-- F154 2.2.11: the column chooser, tests/column_chooser.lua
dofile("tests/column_chooser.lua")
;(function()
    local UI = ProfBuddy.UI
    UI:Show()
    for i, tab in ipairs(UI.frame.tabs) do if tab.name == "shuffle" then UI:SelectTab(i) end end
    FLUSH()
    COLUMN_CHOOSER_TESTS()
    UI:Hide(); FLUSH()
end)()
print("  PASS F154 2.2.11: column chooser: today's places until used, every mix on both Shuffle views ends in place, button and right-click, sort moves off a hidden column, saved per view, Show all, menu closes")

-- F155 2.2.11: since the 12-17 hotfix high herbs hold a bonus Black Lotus
;(function()
    local KN = ProfBuddy.Knowledge
    for _, node in ipairs({ "Gromsblood", "Golden Sansam", "Dreamfoil", "Mountain Silversage", "Plaguebloom", "Icecap", "Black Lotus" }) do
        EXPECT(ProfBuddy.NodeLoot[node], node .. " is not a node")
        EXPECT(not KN:IsSuspect(node, 13468), "Black Lotus suspect on " .. node)
    end
    EXPECT(KN:IsSuspect("Mageroyal", 13468) and KN:IsSuspect("Copper Vein", 13468), "Black Lotus from a low herb or a vein not suspect")
    EXPECT(KN:IsSuspect("Mountain Silversage", 8831), "another herb's item no longer suspect there")
end)()
print("  PASS F155 2.2.11: a bonus Black Lotus is kept on the high herbs, and suspect elsewhere")

-- F156 2.3.0: the mail PB button, tests/mail_button.lua
dofile("tests/mail_button.lua")
MAIL_BUTTON_TESTS(false)
print("  PASS F156 2.3.0: the mail PB button sits in the title bar above its art, its menu opens down and right, and a pick fills the To field")

-- F157 2.3.0: trainer ranks, tests/trainer_ranks.lua
dofile("tests/trainer_ranks.lua")
print("  PASS F157 2.3.0: trainer ranks: saved from a trainer, a rank not listed drops that trainer, shared with k, junk refused, a rev-12 peer asked again in full, the skill bar tooltip at every rank")

-- F158 2.3.0: shared recipe drops, tests/drop_share.lua
dofile("tests/drop_share.lua")
print("  PASS F158 2.3.0: recipe drops shared with w, junk and over-cap refused, one drop seen by a group counts once and by separate groups each, mob names looked up outside dungeons with a cap, a zone named once")

-- F159 2.3.0: recipe counts in HELLO, tests/guild_counts.lua
dofile("tests/guild_counts.lua")
print("  PASS F159 2.3.0: the recipe count in HELLO: the same count is not pulled again, a different one is at once, a cooldown recipe, an older version, 0 and junk keep the 12 h pull")

-- F160 2.3.0: learned disenchants, tests/disenchant_learn.lua
dofile("tests/disenchant_learn.lua")
print("  PASS F160 learned disenchants: once per item, boosted apart, unreadable buff skipped, 25 of a group, not seen yet, Salvager estimate, no-list items, shared with caps")

-- F161 2.3.0: "hasn't added you", tests/not_added.lua
dofile("tests/not_added.lua")
print("  PASS F161 says who has not added you: one short answer to a Sync click, silent for automatic syncs, older versions, sharing off and a loading roster; the Battle.net picker warns while trust is off and trusts a picked friend already listed from a group")

-- F162 2.3.1: friend requests, tests/friend_requests.lua
dofile("tests/friend_requests.lua")
print("  PASS F162 2.3.1: friend requests: one line per login, guildmates too, 20 and 30 days, per character, Accept syncs both ways, Decline is silent and for good, the section, and the count on both tabs")

-- F163 2.3.1: your professions while dead (Lucido), tests/dead_list.lua
ShowProfessionsFrame()
DEAD_LIST = { spells = { 2108, 3104, 3811, 10662 }, other = 2881, book = ProfessionsFrame }
dofile("tests/dead_list.lua")
print("  PASS F163 2.3.1: your saved list while dead: every rank, a second press closes it, the bar follows you, one line per death when nothing is saved, Replace off, combat, a Shuffle row, the K window")

print("ALL FOREVER TESTS PASS (164)")
