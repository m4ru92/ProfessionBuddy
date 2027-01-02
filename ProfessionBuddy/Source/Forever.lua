----------------------------------------------------------------------
-- ProfessionBuddy  --  Source/Forever.lua
-- The profession seam for WoW: Forever (1.60.x, Interface 16001).
--
-- Forever has no classic trade-skill, craft or skill-line API. Everything
-- here reads the modern C_TradeSkillUI namespace instead, and answers the
-- same contract Source/Classic.lua answers, so nothing above the seam
-- needs to know which client it runs on. Checked against Blizzard's own
-- `forever` UI source and ForeverProbe runs on the Forever beta.
--
-- Differences from the Classic source that callers see:
--   * a row's index is the recipe ID, which is stable, so the stored
--     index never goes stale when the list is filtered or sorted;
--   * the recipe list arrives after TRADE_SKILL_SHOW, with
--     TRADE_SKILL_LIST_UPDATE (LIST_ARRIVES_LATE);
--   * there is no Craft channel, so every isCraft call answers "none";
--   * Mining is its own profession, with no Smelting skill line;
--   * gathering professions have recipe lists (camp objects).
----------------------------------------------------------------------

local addon  = ProfBuddy
local Source = addon.Source
Source.flavor = "forever"
-- Professions stop at 300 here (Artisan), not TBC's 375
Source.SKILL_CAP = 300
-- The camping recipes learned at 300 are 300 for every color, so by the
-- numbers they were gray the moment you learned them (Hircus 2026-12-25).
Source.TOP_RANGE_ORANGE = true

-- Moved off the global table on this client; see TradeSkillFrame.lua.
local GetItemInfo = GetItemInfo or (C_Item and C_Item.GetItemInfo)
local GetItemIcon = GetItemIcon or (C_Item and C_Item.GetItemIconByID)

Source.EVENT = {
    TRADE_SHOW   = "TRADE_SKILL_SHOW",
    TRADE_UPDATE = "TRADE_SKILL_LIST_UPDATE",
    TRADE_CLOSE  = "TRADE_SKILL_CLOSE",
}

Source.DEFAULT_FRAMES = {
    Blizzard_Professions = "ProfessionsFrame",
}
-- ProfessionsFrame is also the profession book the K key opens, so PB
-- gates it instead of killing it: it shows while no profession is open.
Source.SHARED_FRAMES = {
    ProfessionsFrame = true,
}

Source.MINING_IS_SMELTING    = false
Source.LIST_ARRIVES_LATE     = true
Source.GATHERING_HAS_RECIPES = true
-- 67 recipe names belong to two recipe IDs, so a finished cast is matched
-- to the craft by its spell ID (the recipe ID), not its name.
Source.TRACK_BY_SPELL_ID     = true
-- Enchants go through Craft like any recipe: the enchant lands on the
-- cursor to click an item, as Blizzard's own window does with no target
-- picked. No secure macro (TBCCA needs one; DoTradeSkill is protected for
-- enchants there).
Source.ENCHANT_BY_CRAFT      = true
-- The equipped reagent bag (bag 5) holds reagents too.
Source.HAS_REAGENT_BAG       = true
-- Characters have a surname; everyone else sees "First Surname", and
-- Blizzard's chat takes that as a whisper target ("Wherever regional unique
-- names are enabled we need to support 'FirstName-SecondName' and
-- 'FirstName SecondName' whisper constructions", ChatFrameEditBox.lua).
Source.FULL_NAMES            = true
-- Tooltips are built from tooltip data: an item tooltip is extended with a
-- TooltipDataProcessor post-call and read with TooltipUtil.GetDisplayedItem.
-- There is no OnTooltipSetItem.
Source.TOOLTIP_DATA          = true
-- The chunks of one long addon message can arrive out of order when they
-- go out in a burst (m4ru's two-client traces, 2026-09-30: three middle
-- chunks of a 7-chunk SYNC_DATA arrived before its first). AceComm joins
-- chunks in arrival order, so PB numbers them here (Comm.lua).
Source.NUMBERED_CHUNKS       = true
-- Names are unique across realms and every sender arrives as "First
-- Surname" with no realm, while the beta has connected realms (m4ru on
-- Classic Beta PvP, a friend on Classic Beta PvP 2). So a key's realm half
-- is this fixed token for everyone (Core NormKey / PlayerKey), and whispers
-- go to "First Surname" alone (Comm SendWhisper).
Source.REALM_TOKEN           = "Forever"

-- Is this bag (0 to 4) open. Asked of each bag window itself, never with
-- IsBagOpen: Blizzard keeps one list of bag windows and builds it on first
-- use, and IsBagOpen builds it. Built by PB, every bag then opened in a
-- fight counted as PB's and the game blocked its items (UseContainerItem,
-- Rockslam's report, reproduced 2026-12-25). Read only: a field PB writes
-- on these windows would do the same.
function Source:IsBagOpen(bag)
    local all = ContainerFrameCombinedBags
    if all and all:IsShown() then return true end
    local windows = ContainerFrameContainer and ContainerFrameContainer.ContainerFrames
    for _, w in ipairs(windows or {}) do
        if w:IsShown() and w:GetID() == bag then return true end
    end
    return false
end

-- May PB open the bags again after a profession window opened: not in
-- combat, and not when one is still open.
function Source:MayReopenBags()
    if InCombatLockdown() then return false end
    for bag = 0, 4 do
        if self:IsBagOpen(bag) then return false end
    end
    return true
end

-- The bank is a tab bank (Blizzard's Camelot BankFrame.lua): the character
-- bank is its purchased tabs, bags 6 to 14 (Enum.BagIndex). Here bag -1 is
-- the keyring and bag 5 the reagent bag, so Classic's list is wrong.
function Source:BankBags()
    if C_Bank and C_Bank.FetchPurchasedBankTabIDs and Enum.BankType then
        return C_Bank.FetchPurchasedBankTabIDs(Enum.BankType.Character) or {}
    end
    local bags = {}
    local first = Enum.BagIndex and Enum.BagIndex.CharacterBankTab_1
    local last = Enum.BagIndex and Enum.BagIndex.CharacterBankTab_9
    if first and last then
        for bag = first, last do bags[#bags + 1] = bag end
    end
    return bags
end

-- Gathering professions have recipe lists here, so they can be browsed,
-- ordered and synced like any crafting profession. Smelting does not exist.
addon.CRAFTABLE_PROFS["Smelting"]  = nil
addon.CRAFTABLE_PROFS["Mining"]    = true
addon.CRAFTABLE_PROFS["Herbalism"] = true
addon.CRAFTABLE_PROFS["Skinning"]  = true
addon.CRAFTABLE_PROFS["Fishing"]   = true

-- Profession skill lines (SkillLine DB2, build 1.60.1.70009). These are
-- the IDs C_TradeSkillUI.OpenTradeSkill takes. Opening by skill line, not
-- by /cast, because several Forever spells share a profession's name.
local SKILL_LINE = {
    ["Alchemy"]        = 171, ["Blacksmithing"] = 164, ["Cooking"]   = 185,
    ["Enchanting"]     = 333, ["Engineering"]   = 202, ["First Aid"] = 129,
    ["Fishing"]        = 356, ["Herbalism"]     = 182, ["Leatherworking"] = 165,
    ["Mining"]         = 186, ["Skinning"]      = 393, ["Tailoring"] = 197,
}

-- Skill lines in the profession slots that are not professions: the mage's
-- Comprehension (3012) is a spellbook skill with no profession window.
-- Matched by ID, so any client language skips it.
local NOT_PROFESSIONS = { [3012] = true }

-- Enum.TradeskillRelativeDifficulty: Optimal 0, Medium 1, Easy 2, Trivial 3.
local DIFFICULTY = { [0] = "optimal", [1] = "medium", [2] = "easy", [3] = "trivial" }

-- A recipe that cannot give a skill-up is grey, whatever its tier says.
-- This also covers the recipes with no skill-up range at all (the camp
-- abilities and the Adaptive gear), which would otherwise have no color.
-- At a skill cap the game says no recipe can skill up, so a known recipe
-- with a range takes its color from that range instead, the way TBCCA
-- keeps its colors at a cap (Hircus 2026-12-15). skill and maxSkill come
-- from OpenInfo; without them the recipe stays grey as before.
local function Difficulty(info, recipeID, skill, maxSkill)
    if not info.canSkillUp then
        local SR = addon.SkillRange
        if SR and skill and maxSkill and maxSkill > 0 and skill >= maxSkill then
            local sr = SR.Get({ name = info.name, spellID = recipeID })
            if sr then return SR.Diff(sr, skill) end
        end
        return "trivial"
    end
    return DIFFICULTY[info.relativeDifficulty] or "trivial"
end

local function BasicReagentType()
    local e = Enum and Enum.CraftingReagentType
    return (e and e.Basic) or 1
end

-- The profession the window shows, or nil while the list is still loading.
-- Blizzard's own rank bar uses the same test.
function Source:OpenInfo()
    local T = C_TradeSkillUI
    if not (T and T.IsTradeSkillReady and T.IsTradeSkillReady()) then return nil end
    -- Mid-swap from one profession to another the list can hold both
    -- (Blizzard's own window yields here too; other Forever addons saw an
    -- Alchemy window list Cooking's recipes)
    if T.IsDataSourceChanging and T.IsDataSourceChanging() == true then return nil end
    local info = T.GetBaseProfessionInfo and T.GetBaseProfessionInfo()
    if not info or not info.professionID or info.professionID == 0
       or not info.professionName or info.professionName == "" then
        return nil
    end
    return info
end

-- A test for "does this recipe belong to the open profession", the way
-- Blizzard's own list filters (IsRecipeInSkillLine against the child
-- profession, else the base one). If it would turn away every recipe the
-- game lists, the API is not answering as expected, so nothing is filtered.
function Source:RecipeFilter()
    local T = C_TradeSkillUI
    local keep = function() return true end
    if not (T and T.IsRecipeInSkillLine) then return keep end
    local child = T.GetChildProfessionInfo and T.GetChildProfessionInfo()
    local base = T.GetBaseProfessionInfo and T.GetBaseProfessionInfo()
    local id = (type(child) == "table" and type(child.professionID) == "number" and child.professionID ~= 0
                and child.professionID)
        or (type(base) == "table" and type(base.professionID) == "number" and base.professionID ~= 0
            and base.professionID)
    if not id then return keep end
    local ids = T.GetAllRecipeIDs() or {}
    local any = false
    for _, recipeID in ipairs(ids) do
        if T.IsRecipeInSkillLine(recipeID, id) == true then any = true; break end
    end
    if not any then return keep end
    return function(recipeID) return T.IsRecipeInSkillLine(recipeID, id) == true end
end

-- Is a profession open or opening? The profession is set when
-- TRADE_SKILL_SHOW fires, before its recipe list is ready.
function Source:ProfessionOpen()
    local T = C_TradeSkillUI
    local info = T and T.GetBaseProfessionInfo and T.GetBaseProfessionInfo()
    return (info and info.professionID and info.professionID ~= 0) and true or false
end

function Source:SharedFrameOpen()
    return not self:ProfessionOpen()
end

-- Taking over ProfessionsFrame as the profession book, once:
--   * Out of Blizzard's panel manager it has no position (the manager set
--     it), so it goes where the manager would put it.
--   * Every profession tab on its right casts its profession spell each
--     time the frame shows (ProfessionsLargeRightTabMixin, on
--     "ProfessionsFrame.Show"), skipping only the profession the game
--     still reports as loaded. After a profession was open the book would
--     reopen one (the last tab, Cooking) instead of showing, so the book
--     stops doing that; clicking a tab still opens its profession.
--   * K toggles the book, so with a profession open in PB's window it
--     closes that window (onToggle), as it closes Blizzard's.
function Source:AdoptSharedFrame(frame, layout, onToggle)
    if frame:GetNumPoints() == 0 then
        local left = (GetUIPanelLayoutAttribute and GetUIPanelLayoutAttribute("LEFT_OFFSET")) or 16
        local top  = (GetUIPanelLayoutAttribute and GetUIPanelLayoutAttribute("TOP_OFFSET")) or -116
        frame:SetPoint("TOPLEFT", UIParent, "TOPLEFT", left + ((layout and layout.xoffset) or 0), top)
    end
    if EventRegistry and EventRegistry.UnregisterCallback then
        for _, tab in ipairs(frame.rightProfessionTabs or {}) do
            EventRegistry:UnregisterCallback("ProfessionsFrame.Show", tab)
        end
    end
    if onToggle and type(ToggleProfessionsBook) == "function" then
        hooksecurefunc("ToggleProfessionsBook", onToggle)
    end
end

-- A key addon code set to nil stays in its table, and the game blames the
-- addon for whatever Blizzard's code does after reading it: in combat, K was
-- blocked (2.2.10). Lua drops such a key only when the table is rebuilt, so
-- set unused keys to nil until that happens. 47 were needed in game; the
-- limit only keeps a client that never drops the key from looping.
local CLEAN_TRIES = 2000
local function DropEmptied(tbl, key)
    tbl[key] = nil
    for i = 1, CLEAN_TRIES do
        if issecurevariable(tbl, key) then return end
        if rawget(tbl, i) == nil then tbl[i] = nil end
    end
end

-- Just before combat (PLAYER_REGEN_DISABLED), so K runs Blizzard's code
-- alone: the panel entry PB removed, which ShowUIPanel and HideUIPanel read,
-- and the selected profession, which SelectBookPage empties when PB calls
-- it. The window's OnShow reads that one, and shows the book page when it
-- is empty.
function Source:CleanSharedFrame(frame, frameName)
    if not issecurevariable then return end
    if UIPanelWindows then DropEmptied(UIPanelWindows, frameName) end
    DropEmptied(frame, "selectedSkillLine")
end

-- Always the book page. Once Blizzard_Professions is loaded, Blizzard's
-- ToggleProfessionsBook shows the frame on whatever page it last had,
-- which after any profession window is an empty recipe page.
function Source:BeforeSharedShow(frame)
    if frame.SelectBookPage and frame.BookPage and not frame.BookPage:IsShown() then
        frame:SelectBookPage()
    end
end

-- Primary professions, then archaeology, fishing, cooking and first aid.
-- GetProfessions leaves a nil for every slot the character has not filled.
local function ProfessionLines()
    local rows = {}
    if not (GetProfessions and GetProfessionInfo) then return rows end
    -- Forever's own profession window reads seven slots: two primaries and
    -- up to five secondaries (Camelot ProfessionsMixin:RefreshRightTabs).
    -- With six, a mage's or a rogue's last secondary was cut.
    local slots = { GetProfessions() }
    for i = 1, 7 do
        local slot = slots[i]
        if slot then
            local name, _, rank, maxRank, _, _, skillLine = GetProfessionInfo(slot)
            if name and not NOT_PROFESSIONS[skillLine] then
                rows[#rows + 1] = { name = name, rank = rank, maxRank = maxRank }
            end
        end
    end
    return rows
end

-- There are no skill-line headers to expand here.
function Source:ReadProfessionSkills()
    return ProfessionLines()
end

function Source:ReadVisibleSkillLines()
    local rows = {}
    for _, line in ipairs(ProfessionLines()) do
        rows[#rows + 1] = { name = line.name, isHeader = false, rank = line.rank }
    end
    return rows
end

function Source:GetOpenSkillLine(isCraft)
    if isCraft then return nil end
    local info = self:OpenInfo()
    if not info then return nil end
    return info.professionName, info.skillLevel, info.maxSkillLevel
end

-- A guild member's profession opens the same window and is not ours either.
function Source:IsLinked(isCraft)
    if isCraft then return false end
    local T = C_TradeSkillUI
    if T and T.IsTradeSkillLinked and T.IsTradeSkillLinked() then return true end
    if T and T.IsTradeSkillGuild and T.IsTradeSkillGuild() then return true end
    return false
end

-- Whose linked book is open, or nil: Blizzard's own window titles it with
-- IsTradeSkillLinked's second value (Blizzard_ProfessionsFrame.lua).
function Source:LinkedName(isCraft)
    local T = C_TradeSkillUI
    if isCraft or not (T and T.IsTradeSkillLinked) then return nil end
    local linked, name = T.IsTradeSkillLinked()
    if not linked or type(name) ~= "string" then return nil end
    if type(issecretvalue) == "function" and issecretvalue(name) then return nil end
    return name ~= "" and name or nil
end

function Source:IsPetTraining() return false end
function Source:CraftCount()    return nil end

-- Required basic reagents from the recipe schematic. Names come from the
-- item cache, which can be empty for an item this session has not seen
-- yet: those are requested and reported as pending so the caller reads
-- the window again once they load.
local function ReadReagents(schematic)
    local reagents, pending = {}, false
    local basic = BasicReagentType()
    for _, slot in ipairs((schematic and schematic.reagentSlotSchematics) or {}) do
        local first = slot.reagents and slot.reagents[1]
        local itemID = first and first.itemID
        if itemID and slot.required and slot.reagentType == basic then
            local name, link = GetItemInfo(itemID)
            if not name then
                pending = true
                if C_Item and C_Item.RequestLoadItemDataByID then
                    C_Item.RequestLoadItemDataByID(itemID)
                end
            end
            reagents[#reagents + 1] = {
                name  = name or ("item:" .. itemID),
                icon  = GetItemIcon and GetItemIcon(itemID),
                count = slot.quantityRequired,
                link  = link or ("item:" .. itemID),
            }
        end
    end
    return reagents, pending
end

-- Every LEARNED recipe of the open profession, as Classic lists only known
-- recipes. GetAllRecipeIDs ignores the search box and the filters of
-- Blizzard's window, so the list is never partial. A few recipe names
-- belong to two recipe IDs on Forever (an old ID beside its Forever
-- replacement); a character knows one of them, and the first learned one
-- wins, so a name is never listed twice.
function Source:ReadOpenWindow(isCraft)
    local win = { rows = {}, collapsedHeader = false }
    local open = not isCraft and self:OpenInfo()
    if not open then return win end

    local T = C_TradeSkillUI
    local categoryName = {}
    local seen = {}
    local inLine = self:RecipeFilter()
    for _, recipeID in ipairs(T.GetAllRecipeIDs() or {}) do
        local info = T.GetRecipeInfo(recipeID)
        if info and info.learned and not info.isDummyRecipe
           and info.name and not seen[info.name] and inLine(recipeID) then
            seen[info.name] = true

            local schematic = T.GetRecipeSchematic(recipeID, false)
            local reagents, pending = ReadReagents(schematic)
            if pending then win.itemsPending = true end

            local catID = info.categoryID
            if catID and categoryName[catID] == nil then
                local cat = T.GetCategoryInfo and T.GetCategoryInfo(catID)
                categoryName[catID] = (cat and cat.name) or false
            end

            local cooldown = T.GetRecipeCooldown and T.GetRecipeCooldown(recipeID)
            local outputID = schematic and schematic.outputItemID
            local itemLink = T.GetRecipeItemLink and T.GetRecipeItemLink(recipeID)
            if not itemLink and outputID and outputID > 0 then
                itemLink = "item:" .. outputID
            end

            win.rows[#win.rows + 1] = {
                name       = info.name,
                index      = recipeID,
                recipeID   = recipeID,
                difficulty = Difficulty(info, recipeID, open.skillLevel, open.maxSkillLevel),
                numAvail   = T.GetCraftableCount and T.GetCraftableCount(recipeID) or 0,
                itemLink   = itemLink,
                recipeLink = (T.GetRecipeLink and T.GetRecipeLink(recipeID)) or ("enchant:" .. recipeID),
                icon       = info.icon,
                cooldown   = (type(cooldown) == "number" and cooldown > 0) and cooldown or nil,
                category   = (catID and categoryName[catID]) or nil,
                reagents   = reagents,
            }
        end
    end
    return win
end

function Source:GetRowState(index, isCraft)
    if isCraft then return nil end
    local T = C_TradeSkillUI
    local info = T.GetRecipeInfo(index)
    if not info then return nil end
    local open = self:OpenInfo()
    return Difficulty(info, index, open and open.skillLevel, open and open.maxSkillLevel),
        T.GetCraftableCount and T.GetCraftableCount(index) or 0
end

-- The game repeats the cast qty times itself, as DoTradeSkill does on
-- TBCCA. The same call Blizzard's Create button ends in.
function Source:Craft(index, qty, isCraft)
    if isCraft then return end
    C_TradeSkillUI.CraftRecipe(index, qty or 1)
end

-- Enchant targets (2.2.4, rokartm's CurseForge request): pick an item once
-- and Craft enchants it each press, as Blizzard's own window does with an
-- item in its enchant slot (Blizzard_ProfessionsCrafting.lua CreateInternal
-- -> C_TradeSkillUI.CraftEnchant). Items are held by GUID; the location is
-- looked up at each cast, so moving the item between bags is fine.
Source.ENCHANT_TARGET        = true

-- GUIDs of the bag and equipped items this enchant can go on (the list
-- Blizzard's enchant slot offers)
function Source:EnchantTargets(recipeID)
    local T = C_TradeSkillUI
    if not (T and T.GetEnchantItems and recipeID) then return {} end
    local ok, items = pcall(T.GetEnchantItems, recipeID)
    return (ok and type(items) == "table") and items or {}
end

-- Still in your bags or gear (Blizzard clears its slot on the same test)
function Source:TargetInInventory(guid)
    return guid and C_Item.IsItemGUIDInInventory(guid) and true or false
end

-- link, icon, and whether it is worn; nil when the item is gone
function Source:TargetInfo(guid)
    local loc = guid and C_Item.GetItemLocation(guid)
    if not loc then return nil end
    return C_Item.GetItemLinkByGUID(guid), C_Item.GetItemIcon(loc), loc:IsEquipmentSlot()
end

-- One cast onto the item; false when it cannot be found
function Source:CraftEnchantOn(recipeID, guid)
    local loc = guid and C_Item.GetItemLocation(guid)
    if not loc then return false end
    C_TradeSkillUI.CraftEnchant(recipeID, 1, nil, loc)
    return true
end

-- The Yes of the game's "replace this enchant?" prompt
-- (StaticPopupDialogs.REPLACE_TRADESKILL_ENCHANT, Mainline/GameDialogDefs.lua)
Source.REPLACE_EVENT         = "REPLACE_TRADESKILL_ENCHANT"
Source.REPLACE_POPUP         = "REPLACE_TRADESKILL_ENCHANT"
function Source:ConfirmReplaceEnchant()
    C_Item.ReplaceTradeskillEnchant()
end

-- fn runs after the player clicks Yes in that prompt, and only then: PB's
-- own ConfirmReplaceEnchant or another addon calling
-- C_Item.ReplaceTradeskillEnchant is no Yes (m4ru 11-29: a Yes nobody
-- clicked made PB answer for him after he said No). StaticPopup_OnClick
-- reads OnAccept from StaticPopupDialogs at click time (StaticPopup.lua).
-- False while the dialog is not defined yet, so the caller can try again.
function Source:OnReplaceConfirmed(fn)
    local dlg = StaticPopupDialogs and StaticPopupDialogs[self.REPLACE_POPUP]
    if not (dlg and type(dlg.OnAccept) == "function") then return false end
    hooksecurefunc(dlg, "OnAccept", fn)
    return true
end

-- What a known recipe needs, as Blizzard's window reads it
-- (Blizzard_ProfessionsRecipeSchematicForm: "Required tools: Tanning
-- Rack", red when not met). The 09-22 probe: it answers for learned
-- recipes only.
function Source:Requirements(index)
    local T = C_TradeSkillUI
    if not (index and T and T.GetRecipeRequirements) then return nil end
    local ok, req = pcall(T.GetRecipeRequirements, index)
    if not ok or type(req) ~= "table" then return nil end
    local out = {}
    for _, r in ipairs(req) do
        if type(r) == "table" and type(r.name) == "string" then
            out[#out + 1] = { name = r.name, met = r.met and true or false }
        end
    end
    return out
end

function Source:CloseWindow(isCraft)
    if isCraft then return end
    if C_TradeSkillUI and C_TradeSkillUI.CloseTradeSkill then
        C_TradeSkillUI.CloseTradeSkill()
    end
end

function Source:IsSessionOpen(isCraft)
    if isCraft then return false end
    return self:OpenInfo() ~= nil
end

-- The skill line a profession tab opens, or nil for a tab that is not a
-- profession window (Find Minerals).
function Source:TabSkillLine(profName)
    return SKILL_LINE[profName]
end

-- The profession a skill line belongs to (a profession link carries the
-- skill line), or nil.
function Source:ProfForSkillLine(skillLine)
    for profName, id in pairs(SKILL_LINE) do
        if id == skillLine then return profName end
    end
    return nil
end

function Source:OpenProfession(skillLine)
    if skillLine and C_TradeSkillUI and C_TradeSkillUI.OpenTradeSkill then
        C_TradeSkillUI.OpenTradeSkill(skillLine)
    end
end
