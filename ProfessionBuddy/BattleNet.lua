----------------------------------------------------------------------
-- ProfessionBuddy  --  BattleNet.lua
-- Battle.net auto-add (BNET-SYNC-scope.md, decided 2026-10-11/12):
-- the player ticks Battle.net friends in a picker (PB's own picks, kept by
-- BattleTag, because TBC Anniversary does not report Blizzard favorites:
-- isFavorite read 0 of 32 there). When a picked friend is online on a
-- character in this game, region and faction, that character becomes a
-- PB contact, untrusted unless "Also trust them" is on (then trusted, with
-- Auto-sync ticked, and synced once). Removing the
-- Battle.net friend removes the contacts added this way, never a manual
-- one, and never while Battle.net is down or the list reads empty.
-- Both clients since 2.0.2: live WoW: Forever gives addons the friend list
-- (the beta read it empty). There a friend's realmName is an internal name
-- per character or, since December 2026, nil (m4ru's /pbt bnet, 7 of 7
-- friends). Neither matters: NormKey makes the Forever key, Name-Forever.
-- Local only: no wire change. The Real ID name is never read.
----------------------------------------------------------------------

local addon = ProfBuddy
local Theme = addon.Theme
local BN = addon:NewModule("BattleNet")

local WOW = "WoW"            -- BNET_CLIENT_WOW on both clients
local SCAN_DELAY = 2         -- seconds; friend events arrive in bursts
local PREFIX = "|cff00ccffProfessionBuddy:|r "

local function plain(v)
    if type(issecretvalue) == "function" and issecretvalue(v) then return nil end
    return v
end

-- On both clients since 2.0.2 (m4ru's /pbt bnet on live Forever,
-- 2026-11-06: 32 friends at login, project 18, names whole). Kept as the
-- one switch, should a client ever lose the list again.
function BN:Available()
    return true
end

function BN:Settings()
    local s = addon.db.settings
    if type(s.bnetPicks) ~= "table" then s.bnetPicks = {} end
    return s
end

-- Every Battle.net friend: { tag, name, chars = { {name, realm, faction} },
-- skip = why a character online in WoW is not in chars, or nil }. chars are
-- only the ones PB could add right now (online, this game, this region, and
-- a realm where names need one). ok is false when the list cannot be read.
function BN:Friends()
    local out = {}
    local C = C_BattleNet
    if type(BNGetNumFriends) ~= "function" or not (C and C.GetFriendAccountInfo
       and C.GetFriendNumGameAccounts and C.GetFriendGameAccountInfo) then
        return out, false
    end
    local total = BNGetNumFriends() or 0
    for i = 1, total do
        local acc = C.GetFriendAccountInfo(i)
        local tag = acc and plain(acc.battleTag)
        if type(tag) == "string" and tag ~= "" then
            local f = { tag = tag, name = tag:match("^([^#]+)") or tag, chars = {} }
            for j = 1, (C.GetFriendNumGameAccounts(i) or 0) do
                local g = C.GetFriendGameAccountInfo(i, j)
                if g and plain(g.clientProgram) == WOW and plain(g.isOnline) == true then
                    local cn, rn = plain(g.characterName), plain(g.realmName)
                    if type(rn) ~= "string" or rn == "" then rn = nil end
                    if plain(g.wowProjectID) ~= WOW_PROJECT_ID then
                        f.skip = "in another version of WoW"
                    elseif plain(g.isInCurrentRegion) ~= true then
                        f.skip = "in another region"
                    elseif type(cn) ~= "string" or cn == "" then
                        f.skip = "the game didn't send their name"
                    elseif not rn and not (addon.Source and addon.Source.REALM_TOKEN) then
                        -- Names need a realm here: never fill in our own (a
                        -- friend on another realm or game can read nil).
                        f.skip = "the game didn't send their realm"
                    else
                        f.chars[#f.chars + 1] = { name = cn, realm = rn, faction = plain(g.factionName) }
                    end
                end
            end
            out[#out + 1] = f
        end
    end
    return out, true
end

-- Same faction as this character. factionName read English on TBCCA; the
-- localized name is accepted too in case another locale returns that.
local function sameFaction(fac)
    if type(fac) ~= "string" then return false end
    local token, localized = UnitFactionGroup("player")
    return fac == token or (localized ~= nil and fac == localized)
end

local function keyOf(c)
    return addon:NormKey(c.realm and (c.name .. "-" .. c.realm) or c.name)
end

-- With Auto-add off, only what the player just clicked: ticked is the friend
-- they ticked (added now), trusting is "Also trust them" (nobody is added,
-- but ticked friends already listed are trusted).
function BN:Scan(ticked, trusting)
    if not self:Available() then return end
    local s = self:Settings()
    if not (s.bnetAutoAdd or ticked or trusting) then return end
    if not (type(BNConnected) == "function" and BNConnected()) then return end
    local friends, ok = self:Friends()
    if not ok then return end
    local contacts = addon.db.contacts
    local me = addon:PlayerKey()
    local changed = false
    local present = {}
    for _, f in ipairs(friends) do
        present[f.tag] = true
        local add = s.bnetAutoAdd or f.tag == ticked
        if s.bnetPicks[f.tag] and (add or trusting) then
            for _, c in ipairs(f.chars) do
                local key = sameFaction(c.faction) and keyOf(c)
                local known = key and contacts[key]
                if known and s.bnetTrust and not known.trusted and not known.bnet then
                    -- Listed untrusted because we once shared a group: "Also
                    -- trust them" covers them like a new add. One the player
                    -- trusted is never touched.
                    known.trusted, known.autoSync, known.bnet = true, true, f.tag
                    changed = true
                    print(PREFIX .. "Now trusting " .. key .. " (Battle.net friend " .. f.name .. ").")
                    if addon.Comm and addon.Comm._ready then addon.Comm:RequestSync(key, nil, { ask = true }) end
                elseif add and key and not known and not addon:SameKey(key, me) then
                    local trust = s.bnetTrust and true or false
                    contacts[key] = { autoSync = trust, lastSync = 0, trusted = trust, bnet = f.tag }
                    changed = true
                    print(PREFIX .. "Added " .. key .. " (Battle.net friend " .. f.name .. ")."
                        .. (trust and "" or " They can't sync with you yet: tick \"Also trust them\" in the "
                            .. "Battle.net window, or click Sync next to their name on the Friends tab."))
                    -- Trusted: sync once, and ask as a manual add does, so they
                    -- get a friend request.
                    if s.bnetTrust and addon.Comm and addon.Comm._ready then
                        addon.Comm:RequestSync(key, nil, { ask = true })
                    end
                end
            end
        end
    end
    -- A Battle.net friend removed: drop the contacts that came from them.
    -- Only with a real list in hand: an empty read is not "everyone left".
    if s.bnetAutoAdd and #friends > 0 then
        for key, c in pairs(contacts) do
            if type(c) == "table" and c.bnet and not present[c.bnet] then
                self:RemoveContact(key)
                changed = true
                print(PREFIX .. "Removed " .. key .. ": no longer a Battle.net friend.")
            end
        end
    end
    if changed and addon.FriendsPanel and addon.FriendsPanel.Refresh then
        addon.FriendsPanel:Refresh()
    end
end

function BN:RemoveContact(key)
    local FP = addon.FriendsPanel
    if FP and FP.RemoveContact then return FP:RemoveContact(key) end
    addon.db.contacts[key] = nil
end

function BN:SetAutoAdd(on)
    self:Settings().bnetAutoAdd = on and true or false
    if on then self:Scan() end
end

-- "Also trust them" covers every contact added from Battle.net, now and
-- later: trusted with Auto-sync ticked, or neither (an untrusted contact is
-- never pushed to). Ticking it syncs once with each one online right now,
-- as a manual add does (m4ru 2026-10-13).
function BN:SetTrust(on)
    local s = self:Settings()
    s.bnetTrust = on and true or false
    local online = {}
    if s.bnetTrust and self:Available() and type(BNConnected) == "function" and BNConnected() then
        for _, f in ipairs((self:Friends())) do
            for _, c in ipairs(f.chars) do
                local key = keyOf(c)
                if key then online[key] = true end
            end
        end
    end
    for key, c in pairs(addon.db.contacts or {}) do
        if type(c) == "table" and c.bnet then
            c.trusted = s.bnetTrust
            c.autoSync = s.bnetTrust
            if s.bnetTrust and online[key] and addon.Comm and addon.Comm._ready then
                addon.Comm:RequestSync(key, nil, { ask = true })
            end
        end
    end
    -- After the loop, so nobody is synced twice: picked friends already on
    -- the list untrusted from a group.
    if s.bnetTrust then self:Scan(nil, true) end
    if addon.FriendsPanel and addon.FriendsPanel.Refresh then addon.FriendsPanel:Refresh() end
end

function BN:SetPicked(tag, on)
    local s = self:Settings()
    s.bnetPicks[tag] = on and true or nil
    if on then self:Scan(tag) end
end

function BN:QueueScan()
    if self._timer then self._timer:Cancel() end
    self._timer = C_Timer.NewTimer(SCAN_DELAY, function()
        self._timer = nil
        self:Scan()
    end)
end

function BN:Init()
    self:Settings()
    if not self:Available() then return end
    for _, e in ipairs({ "PLAYER_LOGIN", "BN_CONNECTED", "BN_FRIEND_LIST_SIZE_CHANGED",
                         "BN_FRIEND_INFO_CHANGED", "BN_FRIEND_ACCOUNT_ONLINE" }) do
        addon:RegisterEvent(e, function() BN:QueueScan() end)
    end
end

----------------------------------------------------------------------
-- Picker window (Friends tab, "Battle.net" button)
----------------------------------------------------------------------
local ROW_H = 22

local function tooltip(widget, title, text)
    widget:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title, 1, 1, 1)
        GameTooltip:AddLine(text, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function checkbox(parent, label)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    local t = cb:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    t:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    t:SetText(label)
    t:SetTextColor(0.9, 0.9, 0.9)
    cb.label = t
    return cb
end

function BN:BuildWindow()
    local f = CreateFrame("Frame", "PBBattleNetFrame", UIParent, "BackdropTemplate")
    f:SetSize(420, 460)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    Theme:SetBackdrop(f, "dialog")
    Theme:BackdropColor(f, "dialog")
    Theme:BorderColor(f, "dialog")
    f:EnableMouse(true)
    f:SetMovable(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", f.StopMovingOrSizing)

    local title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOP", 0, -14)
    title:SetText("Battle.net friends")

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)

    local auto = checkbox(f, "Auto-add picked friends")
    auto:SetPoint("TOPLEFT", 14, -40)
    auto:SetScript("OnClick", function(cb)
        BN:SetAutoAdd(cb:GetChecked() and true or false)
        BN:RefreshWindow()
    end)
    tooltip(auto, "Auto-add picked friends",
        "Ticking a friend below adds the character they're playing now, if it's in this game, region, "
        .. "and faction. With this on, their other characters are added too, as they log in, and "
        .. "removing them as a Battle.net friend removes those contacts.")
    f.auto = auto

    local trust = checkbox(f, "Also trust them")
    trust:SetPoint("TOPLEFT", 34, -64)
    trust:SetScript("OnClick", function(cb) BN:SetTrust(cb:GetChecked() and true or false) BN:RefreshWindow() end)
    tooltip(trust, "Also trust them",
        "Contacts added from Battle.net are trusted, as if you had added them yourself: "
        .. "they can sync your professions, bags, and bank. Their Auto-sync is ticked, "
        .. "and the ones online now sync once. With this off, they are only listed: they can't sync "
        .. "with you until you click Sync next to their name on the Friends tab.")
    f.trust = trust

    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hint:SetPoint("TOPLEFT", 16, -94)
    hint:SetPoint("TOPRIGHT", -16, -94)
    hint:SetJustifyH("LEFT")
    f.hint = hint

    local box = CreateFrame("Frame", nil, f, "BackdropTemplate")
    box:SetPoint("TOPLEFT", 14, -112)
    box:SetPoint("BOTTOMRIGHT", -14, 46)
    Theme:SetBackdrop(box, "dialogBox")
    Theme:BackdropColor(box, "dialogBox")
    Theme:BorderColor(box, "dialogBox")

    local sf = CreateFrame("ScrollFrame", nil, box, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 8, -8)
    sf:SetPoint("BOTTOMRIGHT", -28, 8)
    local child = CreateFrame("Frame", nil, sf)
    child:SetSize(350, 1)
    sf:SetScrollChild(child)
    f.child, f.rows = child, {}

    local empty = child:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    empty:SetPoint("TOPLEFT", 4, -4)
    empty:SetText("|cff888888No Battle.net friends to show.|r")
    f.empty = empty

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    closeBtn:SetSize(120, 22)
    closeBtn:SetPoint("BOTTOMRIGHT", -14, 14)
    closeBtn:SetText("Close")
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    -- A full sync arrives in chunks, so a just-added contact's professions
    -- show up a little later; say so before it looks broken (m4ru 2026-10-14).
    local wait = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    wait:SetPoint("BOTTOMLEFT", 16, 14)
    wait:SetPoint("RIGHT", closeBtn, "LEFT", -10, 0)
    wait:SetHeight(22)
    wait:SetJustifyH("LEFT")
    wait:SetJustifyV("MIDDLE")
    wait:SetText("|cff888888A new contact's data can take a minute or two to arrive.|r")
    f.waitNote = wait

    f:Hide()          -- a new frame starts shown: the first click would close it
    f:SetScript("OnShow", function() BN:RefreshWindow() end)
    tinsert(UISpecialFrames, "PBBattleNetFrame")
    self.window = f
    return f
end

function BN:RowAt(i)
    local f = self.window
    local row = f.rows[i]
    if row then return row end
    row = checkbox(f.child, "")
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row.status = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    row.status:SetPoint("LEFT", row.label, "RIGHT", 8, 0)
    row:SetScript("OnClick", function(cb)
        if cb.tag then BN:SetPicked(cb.tag, cb:GetChecked() and true or false) end
        BN:RefreshWindow()
    end)
    f.rows[i] = row
    return row
end

-- Why a ticked friend who is in WoW is not a contact, or nil when one of
-- their characters is (or they are not in WoW).
function BN:WhyNot(fr)
    local why = fr.skip
    for _, c in ipairs(fr.chars) do
        local key = keyOf(c)
        if key and (addon.db.contacts[key] or addon:SameKey(key, addon:PlayerKey())) then return nil end
        if type(c.faction) ~= "string" then
            why = "the game didn't send their faction"
        elseif not sameFaction(c.faction) then
            why = "on the other faction"
        elseif not self:Settings().bnetAutoAdd then
            why = "Auto-add is off"
        else
            return nil                      -- the next scan adds them
        end
    end
    return why
end

function BN:RefreshWindow()
    local f = self.window
    if not (f and f:IsShown()) then return end
    local s = self:Settings()
    f.auto:SetChecked(s.bnetAutoAdd and true or false)
    f.trust:SetChecked(s.bnetTrust and true or false)
    if not s.bnetTrust then
        f.hint:SetText("|cffffcc00Also trust them is off: friends you add can't sync with you.|r")
    elseif s.bnetAutoAdd then
        f.hint:SetText("|cff888888Tick the friends to add. Their characters are added as they log in.|r")
    else
        f.hint:SetText("|cff888888Tick a friend to add the character they're playing now.|r")
    end
    local friends = self:Friends()
    -- friends in this game now first, then by name
    table.sort(friends, function(a, b)
        local ia, ib = #a.chars > 0, #b.chars > 0
        if ia ~= ib then return ia end
        return a.name:lower() < b.name:lower()
    end)
    for i, fr in ipairs(friends) do
        local row = self:RowAt(i)
        row.tag = fr.tag
        row.label:SetText(fr.name)
        row:SetChecked(s.bnetPicks[fr.tag] and true or false)
        local c, why = fr.chars[1], s.bnetPicks[fr.tag] and self:WhyNot(fr)
        if why then
            row.status:SetText("|cffffcc00not added: " .. why .. "|r")
        else
            -- Forever has no realms to show
            local realm = c and c.realm and not (addon.Source and addon.Source.REALM_TOKEN)
            row.status:SetText(c and ("|cff888888playing " .. c.name .. (realm and (" (" .. c.realm .. ")") or "") .. "|r") or "")
        end
        row:Show()
    end
    for i = #friends + 1, #f.rows do f.rows[i]:Hide() end
    f.child:SetHeight(math.max(1, #friends * ROW_H))
    if #friends > 0 then f.empty:Hide() else f.empty:Show() end
end

function BN:ToggleWindow()
    if not self:Available() then return end
    local f = self.window or self:BuildWindow()
    if f:IsShown() then f:Hide() else f:Show() end
end
