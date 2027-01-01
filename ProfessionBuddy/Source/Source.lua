----------------------------------------------------------------------
-- ProfessionBuddy  --  Source/Source.lua
-- The profession-API seam.
--
-- Everything PB reads from or does to a profession window goes through
-- ProfBuddy.Source. Exactly one implementation is loaded, chosen by the
-- .toc: Source/Classic.lua for TBC Classic Anniversary, a separate one
-- for WoW: Forever. Nothing above this layer calls the game's
-- trade-skill, craft or skill-line API directly.
--
-- Contract (every implementation provides all of it):
--
--   Source.flavor                 "classic" | ...
--   Source.EVENT                  role -> event name, or nil when the
--                                 flavor has no such event:
--                                 TRADE_SHOW, TRADE_UPDATE, TRADE_CLOSE,
--                                 CRAFT_SHOW, CRAFT_UPDATE, CRAFT_CLOSE
--   Source.DEFAULT_FRAMES         Blizzard LoD addon -> frame name PB hides
--   Source.SHARED_FRAMES          (optional) frame name -> true for a default
--                                 frame that also serves something PB does
--                                 NOT replace; it is gated, not killed
--
--   Source:ReadProfessionSkills() { {name, rank, maxRank}, ... }
--       every non-header skill line, headers expanded first and the
--       user's collapsed headers restored after (login path)
--   Source:ReadVisibleSkillLines() { {name, isHeader, rank}, ... }
--       the rows currently displayed, no expanding (live gather skill)
--   Source:GetOpenSkillLine(isCraft)   rawName, rank, maxRank
--   Source:IsLinked(isCraft)           true for a chat-linked window
--   Source:LinkedName(isCraft)         whose it is, or nil
--   Source:IsPetTraining()             true for the hunter pet trainer
--   Source:CraftCount()                number, or nil with no Craft API
--   Source:ReadOpenWindow(isCraft)     { nameFilter, collapsedHeader,
--       rows = { {name, index, difficulty, numAvail, itemLink,
--                 recipeLink, icon, cooldown, reagents =
--                 { {name, icon, count, link}, ... }}, ... } }
--       header rows are excluded; numAvail and cooldown are RAW, each
--       caller applies its own default exactly as before
--   Source:GetRowState(index, isCraft) skillType, numAvail
--   Source:Craft(index, qty, isCraft)
--   Source:CloseWindow(isCraft)
--   Source:IsSessionOpen(isCraft)      is that channel's backend session
--       open right now (it can be open with no window showing)
--
-- Optional, for a flavor that differs from Classic. Absent means the
-- Classic behaviour, so Source/Classic.lua sets none of them:
--
--   Source.MINING_IS_SMELTING     false: Mining is its own profession,
--                                 never filed under Smelting
--   Source.LIST_ARRIVES_LATE      true: the recipe list is not readable at
--                                 TRADE_SHOW, only at the next TRADE_UPDATE
--   Source.GATHERING_HAS_RECIPES  true: Herbalism gets a profession tab
--   Source.TRACK_BY_SPELL_ID      true: a finished cast is matched to the
--                                 craft by spell ID, not spell name
--   Source.ENCHANT_BY_CRAFT       true: an enchant is cast through Craft,
--                                 not the secure macro button
--   Source.ENCHANT_TARGET         true: an enchant can be cast onto an item
--                                 picked in the craft bar (EnchantTargets,
--                                 TargetInInventory, TargetInfo,
--                                 CraftEnchantOn, ConfirmReplaceEnchant,
--                                 OnReplaceConfirmed)
--   Source.HAS_REAGENT_BAG        true: the bag scan includes the equipped
--                                 reagent bag (NUM_TOTAL_EQUIPPED_BAG_SLOTS)
--   Source.TOOLTIP_DATA           true: item tooltips are extended through
--                                 TooltipDataProcessor, not OnTooltipSetItem
--   Source.REALM_TOKEN            a string: every character key's realm half
--                                 is this token (names are unique across
--                                 realms), and whispers carry no realm
--   Source.NUMBERED_CHUNKS        true: a long addon message goes out as
--                                 numbered chunks joined by number
--                                 (Comm.lua), not AceComm's ordered ones
--   Source.SKILL_CAP              a number: the highest profession skill,
--                                 when it is not Classic's 375 (addon:SkillCap)
--   Source.TOP_RANGE_ORANGE       true: a recipe that stays orange up to
--                                 SKILL_CAP is orange at it, not gray
--   Source.FULL_NAMES             true: characters are "First Surname"; our
--                                 own name joins UnitFullName's two values
--                                 (addon:PlayerName) and a typed contact may
--                                 hold a space
--   Source:BankBags()             the containers that make up the character's
--                                 bank, for a client whose bank is not
--                                 Classic's bag -1 plus bank bags 5 to 11
--   Source:IsBagOpen(bag)         whether bags 0 to 4 are open, for a client
--                                 where the global IsBagOpen is not safe
--   Source:MayReopenBags()        with it: whether PB may open the bags again
--   Source:TabSkillLine(profName) the skill line a profession tab opens,
--                                 or nil for a tab that stays a /cast macro
--   Source:OpenProfession(skillLine)
--   Source:Requirements(index, isCraft) the open window's live check of
--                                 what a known recipe needs, { { name, met } },
--                                 or nil; a crafting station's met is whether
--                                 you stand at one (2.1.1, WoW: Forever only:
--                                 TBC Anniversary's answer ignores distance)
--   ReadOpenWindow may also set win.itemsPending (reagent names still
--   loading) and give each row a category name.
----------------------------------------------------------------------

local addon = ProfBuddy
local Source = addon.Source or {}
addon.Source = Source

-- Every method the contract requires. The source harness checks a loaded
-- implementation against this list, so a new flavor cannot ship half-done.
Source.CONTRACT = {
    "ReadProfessionSkills", "ReadVisibleSkillLines", "GetOpenSkillLine",
    "IsLinked", "IsPetTraining", "CraftCount", "ReadOpenWindow",
    "GetRowState", "Craft", "CloseWindow", "IsSessionOpen",
}

function Source:Missing()
    local gone = {}
    for _, m in ipairs(self.CONTRACT) do
        if type(self[m]) ~= "function" then gone[#gone + 1] = m end
    end
    if type(self.EVENT) ~= "table" then gone[#gone + 1] = "EVENT" end
    if type(self.DEFAULT_FRAMES) ~= "table" then gone[#gone + 1] = "DEFAULT_FRAMES" end
    return gone
end

-- Is this one of the Blizzard frames PB replaces? Derived from
-- DEFAULT_FRAMES so an implementation only has to list them once.
function Source:IsDefaultFrame(name)
    if not name then return false end
    for _, frameName in pairs(self.DEFAULT_FRAMES or {}) do
        if frameName == name then return true end
    end
    return false
end
