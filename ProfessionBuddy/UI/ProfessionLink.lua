----------------------------------------------------------------------
-- ProfessionBuddy  --  UI/ProfessionLink.lua
-- WoW: Forever: a click on another player's profession link.
-- The game opens some players' links and not others, with or without PB
-- (in game, 2026-12-31). So the game goes first (2.3.1): this is a post-hook
-- on SetItemRef, and while the game opens the book PB says nothing. When no
-- book opened OPEN_WAIT seconds after the click, PB says so and helps with
-- the players it shares data with: guildmates, group members and PB friends.
-- A profession link carries the poster's GUID, the profession spell and
-- its skill line:  trade:Player-6926-001E5723:2108:165
-- PB finds the poster, opens their stored recipes, and asks them for their
-- recipes the way the Guild tab does (Comm:RequestGuildSync, SYNC_REQ, no
-- comm change), opening them when the reply arrives. A book the game opens
-- late still replaces PB's copy and ends the wait for a reply.
----------------------------------------------------------------------

local addon = ProfBuddy
local PL = addon:NewModule("ProfessionLink")

-- Seconds the game gets to open a book before PB steps in. Six it opened in
-- game (m4ru, 2027-01-01) took 0.32 to 0.45 s.
PL.OPEN_WAIT = 2


local function Say(text)
    print("|cff00ccffProfessionBuddy:|r " .. text)
end

local function Secret(v)
    return type(issecretvalue) == "function" and issecretvalue(v)
end

local function Usable(name)
    return type(name) == "string" and not Secret(name) and name ~= ""
end

-- "trade:<guid>:<spell>:<skill line>" -> guid, skill line. The link a
-- SetItemRef hook gets has no "|" codes, only the hyperlink's own text.
function PL:Parse(link)
    if type(link) ~= "string" or Secret(link) or link:sub(1, 6) ~= "trade:" then return nil end
    local guid, _, line = strsplit(":", link:sub(7))
    if not (Usable(guid) and guid:sub(1, 7) == "Player-") then return nil end
    return guid, tonumber(line)
end

-- The poster's key from their GUID: a group member by their unit's GUID,
-- then the name the game gives for the GUID. On WoW: Forever that name can
-- be the first name alone (UnitName gives only that, Core PlayerName), so a
-- first name is matched to the one guildmate or PB friend who has it.
function PL:KeyForGUID(guid)
    local units = {}
    if IsInRaid and IsInRaid() then
        for i = 1, 40 do units[#units + 1] = "raid" .. i end
    elseif IsInGroup and IsInGroup() then
        for i = 1, 4 do units[#units + 1] = "party" .. i end
    end
    for _, unit in ipairs(units) do
        local g = UnitGUID(unit)
        if g == guid and not Secret(g) then
            local full = GetUnitName(unit, true)
            if Usable(full) then return addon:NormKey(full) end
        end
    end

    local name
    if GetPlayerInfoByGUID then
        local ok, _, _, _, _, _, n = pcall(GetPlayerInfoByGUID, guid)
        if ok and Usable(n) then name = n end
    end
    if not name then return nil end
    if not (addon.Source.FULL_NAMES and not name:find(" ", 1, true)) then
        return addon:NormKey(name)
    end

    -- A first name alone: the one guildmate or PB friend with that first name
    local found
    local function try(key)
        if not key or found == false then return end
        local first = addon:ShortName(key):match("^(%S+)")
        if first == name then
            if found and found ~= key then found = false else found = key end
        end
    end
    local C = addon.Comm
    local set = C and C.GuildSet and C:GuildSet()
    for key in pairs(set or {}) do try(key) end
    for key in pairs(addon.db and addon.db.contacts or {}) do try(addon:NormKey(key)) end
    return found or nil
end

-- Stored recipes for this profession?
function PL:HasRecipes(key, profName)
    return addon.GuildPanel and addon.GuildPanel:HasRecipes(key, profName) or false
end

function PL:Open(key, profName)
    local tsf = addon.TradeSkillFrame
    if tsf and tsf.OpenWithCharacter then tsf:OpenWithCharacter(key, profName) end
end

-- A click on a link in chat
function PL:OnLink(link, button)
    if button and button ~= "LeftButton" then return end
    if IsModifiedClick and IsModifiedClick() then return end
    local guid, line = self:Parse(link)
    if not guid then return end
    -- Your own link: the game opens it, from the recipes your client has
    if guid == UnitGUID("player") then return end
    local profName = addon.Source.ProfForSkillLine and addon.Source:ProfForSkillLine(line)
    if not profName then return end

    -- A new click replaces the last one, so a double click gets one answer.
    -- The game's own handler ran just before this hook, so its show event
    -- may already have fired this frame
    local click = { guid = guid, profName = profName, shown = self._shownAt == GetTime() }
    self._click = click
    if self:CheckOpened() then return end
    C_Timer.After(self.OPEN_WAIT, function()
        if self._click ~= click or click.done or self:CheckOpened() then return end
        click.done = true
        self:GameFailed(click)
    end)
end

local function FirstName(name) return name and name:match("^[^%s%-]+") end

-- Is the book of the last clicked link open in the game? Its profession must
-- match, and its owner's name when both names are known. An open book whose
-- owner is not known counts only if it opened after the click.
function PL:IsOpened(click)
    local S = addon.Source
    if not S:IsLinked(false) then return false end
    local raw = S:GetOpenSkillLine(false)
    if raw and raw ~= "" and raw ~= "UNKNOWN" then
        local Sc = addon.Scanner
        if (Sc and Sc.Canonicalize and Sc:Canonicalize(raw) or raw) ~= click.profName then return false end
    elseif not click.shown then
        return false
    end
    local owner = FirstName(S:LinkedName(false))
    local key = self:KeyForGUID(click.guid)
    local poster = FirstName(key and addon:ShortName(key))
    if owner and poster then return owner == poster end
    return click.shown == true
end

function PL:CheckOpened()
    local click = self._click
    if not (click and self:IsOpened(click)) then return false end
    self._click, click.done = nil, true
    -- PB had already asked their PB: the game's book is the better answer
    local GP = addon.GuildPanel
    if click.asked and GP then GP:CancelPending(click.asked, click.profName) end
    return true
end

-- The game did not open the book: say so, and what PB can do about it
function PL:GameFailed(click)
    local profName = click.profName
    local key = self:KeyForGUID(click.guid)
    if not key then
        Say("The game didn't open that profession link, and ProfessionBuddy couldn't tell whose it is.")
        return
    end
    local who = addon:ShortName(key)
    local failed = "The game didn't open " .. who .. "'s " .. profName
    local C, GP = addon.Comm, addon.GuildPanel
    if not (C and GP and C:TrustLevel(key)) then
        Say(failed .. ". ProfessionBuddy can only help with your guild, group, and ProfessionBuddy friends.")
        return
    end
    if self:HasRecipes(key, profName) then
        Say("Showing ProfessionBuddy's saved copy of " .. who .. "'s " .. profName
            .. ", because the game didn't open the link.")
    elseif not C:HasHeardFrom(key) then
        Say(failed .. ", and ProfessionBuddy hasn't heard from them, so it can't show it either.")
        return
    end
    -- Ask, and open now or when the reply arrives, once: the Guild tab's path
    click.asked = key
    GP:AskThenOpen(key, profName, function(k, p) PL:Open(k, p) end, {
        asked    = failed .. ". Asking their ProfessionBuddy for it.",
        noAnswer = who .. "'s ProfessionBuddy didn't answer, so it can't show their " .. profName
            .. ". They may be offline.",
    })
end

function PL:Init()
    if addon.Source.flavor ~= "forever" then return end
    if type(SetItemRef) == "function" then
        hooksecurefunc("SetItemRef", function(link, _, button) PL:OnLink(link, button) end)
    end
    -- The list can arrive after the show event, and only then names the book
    local E = addon.Source.EVENT
    addon:RegisterEvent(E.TRADE_SHOW, function()
        self._shownAt = GetTime()
        if self._click then self._click.shown = true; self:CheckOpened() end
    end)
    addon:RegisterEvent(E.TRADE_UPDATE, function() self:CheckOpened() end)
end
