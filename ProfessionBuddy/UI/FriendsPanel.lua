----------------------------------------------------------------------
-- ProfessionBuddy  --  UI/FriendsPanel.lua
-- Friends/contacts management panel: add, remove, sync, auto-sync
----------------------------------------------------------------------

local addon = ProfBuddy
local Theme = addon.Theme
local FP = addon:NewModule("FriendsPanel")

local DS   -- DataStore ref, set in Init
local Comm -- Comm ref, set in Init

local ROW_HEIGHT = 22
-- the list: 478 px of content in the 540-tall window less the 28 px add
-- bar, 4 px, the 18 px heading bar and a 2 px gap: 426 px (TEST-c6)
local VISIBLE_ROWS = 19

-- Friend requests (2.3.1): a section above the list, shown only while there
-- are any. Its title takes one list row's height, and each request one.
local REQUEST_ROWS = 3
local requestRows = 0       -- request rows on show

-- The rows that fit: fewer while the craft strip shows (UI:FitRows) or
-- friend requests do
local function Rows()
    local UI = addon.UI
    local n = UI and UI.FitRows and UI:FitRows(VISIBLE_ROWS, ROW_HEIGHT) or VISIBLE_ROWS
    return requestRows > 0 and math.max(1, n - requestRows - 1) or n
end
FP.VisibleRows = Rows   -- for the harness

-- The count on the Friends tab, in both windows
function FP.RequestCount()
    return addon.Comm and #addon.Comm:FriendRequests() or 0
end

----------------------------------------------------------------------
-- Profession icon paths for the summary column
----------------------------------------------------------------------
local MAX_FRIEND_PROF_ICONS = 7

local PROF_ICONS = {
    ["Alchemy"]         = "Interface\\Icons\\Trade_Alchemy",
    ["Blacksmithing"]   = "Interface\\Icons\\Trade_BlackSmithing",
    ["Cooking"]         = "Interface\\Icons\\INV_Misc_Food_15",
    ["Enchanting"]      = "Interface\\Icons\\Trade_Engraving",
    ["Engineering"]     = "Interface\\Icons\\Trade_Engineering",
    ["First Aid"]       = "Interface\\Icons\\Spell_Holy_SealOfSacrifice",
    ["Herbalism"]       = "Interface\\Icons\\Trade_Herbalism",
    ["Jewelcrafting"]   = "Interface\\Icons\\INV_Misc_Gem_02",
    ["Leatherworking"]  = "Interface\\Icons\\Trade_LeatherWorking",
    ["Mining"]          = "Interface\\Icons\\Trade_Mining",
    ["Skinning"]        = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01",
    ["Smelting"]        = "Interface\\Icons\\Spell_Fire_FlameBlades",
    ["Tailoring"]       = "Interface\\Icons\\Trade_Tailoring",
    ["Fishing"]         = "Interface\\Icons\\Trade_Fishing",
}

-- Craftable professions this character has actually synced recipes for,
-- sorted alphabetically. Empty = nothing to request from them. The
-- craftable set is addon.CRAFTABLE_PROFS (Core.lua), shared with the Guild
-- tab, the order board and the profession window.
local function craftableProfs(charData)
    local list = {}
    if not charData or not charData.professions then return list end
    for pn, pdata in pairs(charData.professions) do
        if addon.CRAFTABLE_PROFS[pn] and pdata.recipes and next(pdata.recipes) then
            table.insert(list, pn)
        end
    end
    table.sort(list)
    return list
end

----------------------------------------------------------------------
-- Removing a contact deletes every recipe, bag and bank entry we hold for
-- them, so it asks first. Registered on first use, the way Core.lua
-- registers the /pb reset popup.
----------------------------------------------------------------------
local function ensureRemovePopup()
    if StaticPopupDialogs["PROFBUDDY_REMOVE_CONTACT"] then return end
    StaticPopupDialogs["PROFBUDDY_REMOVE_CONTACT"] = {
        text = "Remove %s as a contact?\nTheir synced professions, recipes, and inventory are deleted with them, and they can no longer pull yours.",
        button1 = YES,
        button2 = NO,
        OnAccept = function(self, key)
            FP:RemoveContact(key or self.data)
        end,
        timeout = 0,
        whileDead = true,
        hideOnEscape = true,
        preferredIndex = 3,
    }
end

-- A contact key we will store: "Name" or "Name-Realm", letters only, 2 to 12
-- CHARACTERS, canonicalized to Name-Realm. Without this, anything the user
-- types (color codes included) becomes a key in SavedVariables and a string
-- painted into a row. The realm half is checked too: it reaches the same key
-- and the same chat lines, and a realm holding junk addresses a whisper no
-- server can deliver, so that contact would silently never sync.
-- UTF-8 note: a name is up to 12 characters, which is up to 24 BYTES, so the
-- length is counted in characters (every byte that is not a continuation byte
-- \128-\191 starts one) or a Cyrillic / Hangul name is refused out of hand.
-- WoW: Forever (Source.FULL_NAMES) also takes "First Surname": two words,
-- one space, each capitalized. Blizzard has not published the surname
-- rules, so that half is looser: 2 to 24 characters, letters and
-- apostrophes. First names on Forever are not unique, only the full name.
local function nameWordOK(word, maxChars, extra)
    local chars = select(2, word:gsub("[^\128-\191]", ""))
    return chars >= 2 and chars <= (maxChars or 12)
        and not word:find("[^%a" .. (extra or "") .. "\128-\255]")
end
local function capitalized(word)
    local first = word:sub(1, 1)
    if first:match("%l") then                       -- ASCII only; leave UTF-8 alone
        return first:upper() .. word:sub(2)
    end
    return word
end

local function contactKeyFromInput(text)
    text = addon:CleanNameInput(text)
    local name, realm = text:match("^([^-]+)%-?(.*)$")
    if not name then return nil end
    local firstName, surname = name:match("^(%S+) (%S+)$")
    if firstName and addon.Source and addon.Source.FULL_NAMES then
        if not (nameWordOK(firstName) and nameWordOK(surname, 24, "'")) then return nil end
        name = capitalized(firstName) .. " " .. capitalized(surname)
    else
        if not nameWordOK(name) then return nil end
        name = capitalized(name)
    end
    if realm ~= "" then
        -- Letters, spaces, apostrophes and hyphens only (Kel'Thuzad, Mirage
        -- Raceway, Drak'thul), high bytes passed through for localized realms.
        local rchars = select(2, realm:gsub("[^\128-\191]", ""))
        if rchars > 32 or realm:find("[^%a '%-\128-\255]") then return nil end
        name = name .. "-" .. addon:CanonicalRealm(realm)
    end
    return addon:NormKey(name)
end
-- The harness checks the typed-name rules through this.
FP.ContactKeyFromInput = contactKeyFromInput

----------------------------------------------------------------------
-- Lightweight popup menu for picking a profession to order from.
-- (UIDropDownMenu and EasyMenu do exist in 2.5.6, but a hand-rolled popup
-- keeps the addon clear of the dropdown taint class entirely.)
----------------------------------------------------------------------
local function ensureOrderMenu()
    if FP._orderMenu then return FP._orderMenu end

    local m = CreateFrame("Frame", "ProfBuddyOrderMenu", UIParent, "BackdropTemplate")
    m:SetFrameStrata("FULLSCREEN_DIALOG")
    Theme:SetBackdrop(m, "menu")
    Theme:BackdropColor(m, "menu")
    Theme:BorderColor(m, "menu")
    m:EnableMouse(true)
    -- Anchored under its row button, so the bottom rows would otherwise run
    -- off the screen.
    m:SetClampedToScreen(true)
    m:Hide()

    m.title = m:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    m.title:SetPoint("TOPLEFT", 8, -7)
    m.title:SetTextColor(1, 0.82, 0)

    m.buttons = {}

    -- Click-outside-to-close catcher (one strata below the menu). It swallows
    -- the click that dismisses the menu, so it takes any button: a right
    -- click outside has to close the menu too, not go through to the world.
    local catcher = CreateFrame("Button", nil, UIParent)
    catcher:SetAllPoints(UIParent)
    catcher:SetFrameStrata("DIALOG")
    catcher:RegisterForClicks("AnyUp")
    catcher:Hide()
    catcher:SetScript("OnClick", function() m:Hide() end)
    m:SetScript("OnShow", function() catcher:Show() end)
    m:SetScript("OnHide", function() catcher:Hide() end)

    table.insert(UISpecialFrames, "ProfBuddyOrderMenu") -- Escape closes it

    FP._orderMenu = m
    return m
end

local function showOrderMenu(anchorBtn, key, profs)
    local m = ensureOrderMenu()
    m.title:SetText("Order from " .. addon:ShortName(key))

    local ROW_H = 18
    local maxW = m.title:GetStringWidth() + 16

    for i, pn in ipairs(profs) do
        local b = m.buttons[i]
        if not b then
            b = CreateFrame("Button", nil, m)
            b:SetHeight(ROW_H)
            local hl = b:CreateTexture(nil, "HIGHLIGHT")
            hl:SetAllPoints()
            Theme:Fill(hl, "menuHover")
            b.text = b:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            b.text:SetPoint("LEFT", 8, 0)
            b.text:SetJustifyH("LEFT")
            m.buttons[i] = b
        end
        b.text:SetText(pn)
        b._key, b._prof = key, pn
        b:SetScript("OnClick", function(self)
            m:Hide()
            local tsf = addon.TradeSkillFrame
            if tsf and tsf.OpenWithCharacter then
                tsf:OpenWithCharacter(self._key, self._prof)
            end
        end)
        b:ClearAllPoints()
        b:SetPoint("TOPLEFT", m, "TOPLEFT", 4, -24 - (i - 1) * ROW_H)
        b:SetPoint("RIGHT", m, "RIGHT", -4, 0)
        b:Show()
        local tw = b.text:GetStringWidth() + 28
        if tw > maxW then maxW = tw end
    end
    for i = #profs + 1, #m.buttons do m.buttons[i]:Hide() end

    m:SetWidth(math.max(130, maxW))
    m:SetHeight(24 + #profs * ROW_H + 8)
    m:ClearAllPoints()
    if addon.UI and addon.UI.MatchScale then addon.UI:MatchScale(m, anchorBtn) end
    m:SetPoint("TOPLEFT", anchorBtn, "BOTTOMLEFT", 0, -2)
    m:Show()
end

----------------------------------------------------------------------
-- Init: register as a tab on the main UI
----------------------------------------------------------------------
function FP:Init()
    DS   = addon.DataStore
    Comm = addon.Comm

    if addon.UI and addon.UI.AddTab then
        addon.UI:AddTab("friends", "Friends", function(parent)
            self:CreateContent(parent)
        end)
        for _, tab in ipairs(addon.UI.frame and addon.UI.frame.tabs or {}) do
            if tab.name == "friends" and tab.button and not self._tabBadge
               and addon.OrdersPanel and addon.OrdersPanel.CreateBadge then
                self._tabBadge = addon.OrdersPanel:CreateBadge(tab.button, FP.RequestCount)
            end
        end
    end
end

-- Toggle (called from /pb friends)
function FP:Toggle()
    if not addon.UI then return end

    -- Close profession window if open
    if addon.TradeSkillFrame and addon.TradeSkillFrame.frame
       and addon.TradeSkillFrame.frame:IsShown() then
        -- in combat the game blocks hiding it: when combat ends (TEST-c6)
        if addon.TradeSkillFrame:WaitForCombat("Friends opens", function() FP:Toggle() end) then return end
        addon.TradeSkillFrame:HideForMain()
    end

    if not addon.UI.frame:IsShown() then
        addon.UI:Show()
    end
    -- Select the friends tab
    for i, tab in ipairs(addon.UI.frame.tabs) do
        if tab.name == "friends" then
            addon.UI:SelectTab(i)
            break
        end
    end
end

----------------------------------------------------------------------
-- Build the content inside our tab frame
----------------------------------------------------------------------
function FP:CreateContent(parent)
    self.parent = parent

    -- ── Add contact bar ──────────────────────────────────────────
    local addBar = CreateFrame("Frame", nil, parent)
    addBar:SetPoint("TOPLEFT", 0, 0)
    addBar:SetPoint("TOPRIGHT", 0, 0)
    addBar:SetHeight(28)

    local addLabel = addBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    addLabel:SetPoint("LEFT", 4, 0)
    addLabel:SetText("Add contact:")

    local addBox = CreateFrame("EditBox", "ProfBuddyFriendAddBox", addBar, "InputBoxTemplate")
    addBox:SetSize(180, 20)
    addBox:SetPoint("LEFT", addLabel, "RIGHT", 8, 0)
    addBox:SetAutoFocus(false)
    addBox:SetFontObject(ChatFontNormal)
    addBox:SetTextInsets(4, 4, 0, 0)

    local addBtn = CreateFrame("Button", nil, addBar, "UIPanelButtonTemplate")
    addBtn:SetSize(50, 22)
    addBtn:SetPoint("LEFT", addBox, "RIGHT", 6, 0)
    addBtn:SetText("Add")
    addBtn:SetScript("OnClick", function()
        local typed = strtrim(addBox:GetText())
        if typed == "" then return end

        -- Validate and canonicalize (letters only, capitalized name,
        -- normalized realm) so the stored key matches how this contact's
        -- messages arrive at the trust gate.
        local key = contactKeyFromInput(typed)
        if not key then
            -- There is no key to print on this path, so the RAW input is echoed
            -- back: capped first so one bad paste cannot flood the chat frame,
            -- then pipe-escaped so a typed color code prints as text.
            print("|cff00ccffProfessionBuddy:|r " .. (typed:sub(1, 40):gsub("|", "||"))
                .. " is not a character name. Use " .. ((addon.Source and addon.Source.FULL_NAMES)
                    and "First Surname." or "Name or Name-Realm."))
            return
        end

        -- Don't add yourself
        if addon:SameKey(key, addon:PlayerKey()) then
            print("|cff00ccffProfessionBuddy:|r Cannot add yourself as a contact.")
            addBox:SetText("")
            addBox:ClearFocus()
            return
        end

        -- Don't add duplicates
        if addon.db.contacts[key] then
            print("|cff00ccffProfessionBuddy:|r " .. key .. " is already a contact.")
            addBox:SetText("")
            addBox:ClearFocus()
            return
        end

        -- Adding a contact is a deliberate local action, so it is trusted.
        addon.db.contacts[key] = {
            autoSync = false,
            lastSync = 0,
            trusted = true,
        }

        addBox:SetText("")
        -- Leave the box: keystrokes after an add belong to the game, not to
        -- an edit box the user is done with.
        addBox:ClearFocus()
        print("|cff00ccffProfessionBuddy:|r Added " .. key .. " as a contact.")

        -- Attempt an immediate sync
        if Comm and Comm._ready then
            Comm:RequestSync(key, true)
        end

        self:Refresh()
    end)

    -- Battle.net auto-add picker (BattleNet.lua); greyed out on a client
    -- whose friend list does not reach addons (none since 2.0.2).
    local bnBtn = CreateFrame("Button", nil, addBar, "UIPanelButtonTemplate")
    bnBtn:SetSize(90, 22)
    bnBtn:SetPoint("RIGHT", addBar, "RIGHT", -4, 0)
    bnBtn:SetText("Battle.net")
    local BNm = addon.BattleNet
    local bnTitle, bnText
    if BNm and BNm:Available() then
        bnBtn:SetScript("OnClick", function() BNm:ToggleWindow() end)
        bnTitle, bnText = "Battle.net friends", "Add friends via Battle.net. Friends must also be using ProfessionBuddy."
    else
        bnBtn:Disable()
        if bnBtn.SetMotionScriptsWhileDisabled then bnBtn:SetMotionScriptsWhileDisabled(true) end
        bnTitle, bnText = "Battle.net auto-add", "Not available on this game client."
    end
    bnBtn:SetScript("OnEnter", function(btn)
        GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
        GameTooltip:SetText(bnTitle, 1, 1, 1)
        GameTooltip:AddLine(bnText, nil, nil, nil, true)
        GameTooltip:Show()
    end)
    bnBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    self.bnetBtn = bnBtn

    addBox:SetScript("OnEnterPressed", function()
        addBtn:Click()
    end)
    addBox:SetScript("OnEscapePressed", function()
        addBox:ClearFocus()
        if addon.UI and addon.UI.frame and addon.UI.frame:IsShown() then
            addon.UI:Hide()
        end
    end)

    self:CreateRequests(parent, addBar)

    -- ── Column headers ───────────────────────────────────────────
    local headerBar = CreateFrame("Frame", nil, parent)
    headerBar:SetHeight(18)
    self.addBar, self.headerBar = addBar, headerBar
    self:PlaceHeader()

    local headerBg = headerBar:CreateTexture(nil, "BACKGROUND")
    headerBg:SetAllPoints()
    Theme:Fill(headerBg, "columnHeader")

    local function MakeHeader(text, x, width)
        local fs = headerBar:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        fs:SetPoint("LEFT", x, 0)
        fs:SetWidth(width)
        fs:SetJustifyH("LEFT")
        fs:SetText(text)
        return fs
    end

    -- the 740-wide window (TEST-c6): Name gets the room, the rest moves right
    MakeHeader("Name", 22, 220)
    MakeHeader("Professions", 246, 140)
    MakeHeader("Last Sync", 390, 80)
    MakeHeader("Auto-sync", 474, 60)
    -- Actions column implied at the right

    -- ── Scrollable contact list ──────────────────────────────────
    local listFrame = CreateFrame("Frame", nil, parent)
    listFrame:SetPoint("TOPLEFT", headerBar, "BOTTOMLEFT", 0, -2)
    listFrame:SetPoint("BOTTOMRIGHT", parent, "BOTTOMRIGHT", 0, 0)

    -- Create row frames
    self.rows = {}
    for i = 1, VISIBLE_ROWS do
        local row = self:CreateRow(listFrame, i)
        row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_HEIGHT)
        row:SetPoint("RIGHT", -16, 0)
        row:SetHeight(ROW_HEIGHT)
        self.rows[i] = row
    end

    -- Scroll bar (plain Slider, not UIPanelScrollBarTemplate which
    -- requires a ScrollFrame parent)
    local scrollBar = CreateFrame("Slider", "ProfBuddyFriendsScroll", listFrame)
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
        local cur = scrollBar:GetValue()
        scrollBar:SetValue(cur - delta)
    end)

    -- Empty state. It belongs to the list frame: a string on the parent lands
    -- behind the header bar, where nothing can see it.
    self.empty = listFrame:CreateFontString(nil, "OVERLAY", "GameFontDisable")
    self.empty:SetPoint("TOPLEFT", 6, -8)
    self.empty:SetText("No contacts yet. Type a name above and click Add.")
    self.empty:Hide()

    self.scrollOffset = 0
    self.contactKeys = {}

    -- The "Last Sync" column ages in place, so repaint it every 30 seconds
    -- while the tab is up. A ticker costs one call every 30 s where the old
    -- OnUpdate cost one per frame drawn.
    if not self._timeTicker and C_Timer and C_Timer.NewTicker then
        self._timeTicker = C_Timer.NewTicker(30, function()
            if self.rows and self.parent and self.parent:IsVisible() then
                self:UpdateRows()
            end
        end)
    end

    -- The tab system repaints us through this on every show (UI:AddTab's
    -- OnShow hook).
    parent.Refresh = function() self:Refresh() end

    self:Refresh()
end

----------------------------------------------------------------------
-- Friend requests: people who added you and whom you have not added
-- (Comm:FriendRequests). Three show at a time; the mouse wheel scrolls.
----------------------------------------------------------------------
function FP:CreateRequests(parent, addBar)
    local box = CreateFrame("Frame", nil, parent)
    box:SetPoint("TOPLEFT", addBar, "BOTTOMLEFT", 0, -4)
    box:SetPoint("TOPRIGHT", addBar, "BOTTOMRIGHT", 0, -4)
    box:Hide()

    local head = CreateFrame("Frame", nil, box)
    head:SetPoint("TOPLEFT")
    head:SetPoint("TOPRIGHT")
    head:SetHeight(18)
    local bg = head:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    Theme:Fill(bg, "columnHeader")
    box.title = head:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    box.title:SetPoint("LEFT", 4, 0)
    box.more = head:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    box.more:SetPoint("RIGHT", -4, 0)
    box.more:SetText("Scroll for more")

    box.rows, box.offset = {}, 0
    for i = 1, REQUEST_ROWS do
        local row = CreateFrame("Frame", nil, box)
        row:SetPoint("TOPLEFT", 0, -18 - (i - 1) * ROW_HEIGHT)
        row:SetPoint("RIGHT", 0, 0)
        row:SetHeight(ROW_HEIGHT)
        local rowBg = row:CreateTexture(nil, "BACKGROUND")
        rowBg:SetAllPoints()
        Theme:Fill(rowBg, i % 2 == 0 and "rowEven" or "rowOdd")
        row.nameText = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        row.nameText:SetPoint("LEFT", 22, 0)
        row.nameText:SetWidth(360)
        row.nameText:SetJustifyH("LEFT")
        row.nameText:SetWordWrap(false)
        local function button(text, x, tip, act)
            local b = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
            b:SetSize(64, 18)
            b:SetPoint("LEFT", x, 0)
            b:SetText(text)
            b:SetNormalFontObject(GameFontNormalSmall)
            b:SetHighlightFontObject(GameFontHighlightSmall)
            b:SetScript("OnClick", function()
                GameTooltip:Hide()
                if row._key and Comm then act(row._key) end
            end)
            b:SetScript("OnEnter", function(btn)
                GameTooltip:SetOwner(btn, "ANCHOR_RIGHT")
                GameTooltip:SetText(text, 1, 1, 1)
                GameTooltip:AddLine(tip, nil, nil, nil, true)
                GameTooltip:Show()
            end)
            b:SetScript("OnLeave", function() GameTooltip:Hide() end)
            return b
        end
        row.accept = button("Accept", 508, "Add them and sync with each other.",
            function(key) Comm:AcceptRequest(key) end)
        row.decline = button("Decline", 576, "Hide this request for good. They aren't told.",
            function(key) Comm:DeclineRequest(key) end)
        box.rows[i] = row
    end
    box:EnableMouseWheel(true)
    box:SetScript("OnMouseWheel", function(_, delta)
        box.offset = box.offset - delta
        self:UpdateRequests()
    end)
    self.requests = box
end

-- The column headers sit under the requests while there are any
function FP:PlaceHeader()
    local above = requestRows > 0 and self.requests or self.addBar
    self.headerBar:ClearAllPoints()
    self.headerBar:SetPoint("TOPLEFT", above, "BOTTOMLEFT", 0, -4)
    self.headerBar:SetPoint("TOPRIGHT", above, "BOTTOMRIGHT", 0, -4)
end

function FP:UpdateRequests()
    local box = self.requests
    local list = Comm and Comm:FriendRequests() or {}
    local shown = math.min(#list, REQUEST_ROWS)
    box.offset = math.max(0, math.min(box.offset, #list - shown))
    for i, row in ipairs(box.rows) do
        local req = i <= shown and list[box.offset + i] or nil
        row._key = req and req.key
        row:SetShown(req ~= nil)
        if req then
            local char = addon.db.characters[req.key]
            local name = addon:ShortName(req.key)
            if char and char.class then name = addon:ClassColor(char.class) .. name .. "|r" end
            row.nameText:SetText(name)
        end
    end
    box.title:SetText("Friend requests (" .. #list .. ")")
    box.more:SetShown(#list > shown)
    box:SetHeight(18 + shown * ROW_HEIGHT)
    box:SetShown(shown > 0)
    if shown ~= requestRows then
        requestRows = shown
        self:PlaceHeader()
    end
end

----------------------------------------------------------------------
-- Create a single contact row
----------------------------------------------------------------------
function FP:CreateRow(parent, index)
    local row = CreateFrame("Frame", nil, parent)

    -- Alternating background
    local bg = row:CreateTexture(nil, "BACKGROUND")
    bg:SetAllPoints()
    if index % 2 == 0 then
        Theme:Fill(bg, "rowEven")
    else
        Theme:Fill(bg, "rowOdd")
    end

    -- Favorite star: its own hit-area so it toggles the pin without triggering
    -- the row's Sync/Order actions. Filled gold = favorited, which sorts the row
    -- to the top; dim = not favorited.
    local favBtn = CreateFrame("Button", nil, row)
    favBtn:SetSize(16, 16)
    favBtn:SetPoint("LEFT", 4, 0)
    local favTex = favBtn:CreateTexture(nil, "ARTWORK")
    favTex:SetAllPoints()
    favTex:SetTexture("Interface\\Common\\FavoritesIcon")
    favBtn.icon = favTex
    favBtn:SetScript("OnClick", function()
        local key = row._contactKey
        if not key then return end
        addon:ToggleFavorite(key)
        FP:Refresh()
    end)
    favBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Favorite")
        GameTooltip:AddLine("Pin this contact to the top of the list.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    favBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.favBtn = favBtn

    -- Name
    local name = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    name:SetPoint("LEFT", 22, 0)
    name:SetWidth(220)
    name:SetJustifyH("LEFT")
    row.nameText = name

    -- Profession icons: up to 7 (2 primaries and up to 5 secondaries, the
    -- most a WoW: Forever character has). 4 dropped the fifth one
    -- alphabetically (Shreks Swamp's Herbalism, m4ru 2026-10-13); 7 end
    -- at 382 px, before Last Sync at 390.
    row.profIcons = {}
    for i = 1, MAX_FRIEND_PROF_ICONS do
        local icon = row:CreateTexture(nil, "ARTWORK")
        icon:SetSize(16, 16)
        icon:SetPoint("LEFT", 246 + (i - 1) * 20, 0)
        icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
        icon:Hide()
        row.profIcons[i] = icon
    end

    -- Last sync text
    local syncText = row:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    syncText:SetPoint("LEFT", 390, 0)
    syncText:SetWidth(80)
    syncText:SetJustifyH("LEFT")
    row.syncText = syncText

    -- Auto-sync checkbox
    local autoCB = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    autoCB:SetSize(20, 20)
    autoCB:SetPoint("LEFT", 478, 0)
    autoCB:SetScript("OnClick", function(self)
        local key = row._contactKey
        if key and addon.db.contacts[key] then
            local checked = self:GetChecked()
            addon.db.contacts[key].autoSync = checked
            -- Enabling auto-sync is a deliberate local action: it trusts them.
            if checked then addon.db.contacts[key].trusted = true end
        end
        -- The list is sorted auto-sync first, so it has to re-sort here or the
        -- rows only move on some later unrelated refresh.
        FP:Refresh()
    end)
    autoCB:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Auto-sync")
        GameTooltip:AddLine("Lets this contact pull your recipes and inventory automatically, "
            .. "and pushes your inventory changes to them.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    autoCB:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.autoCB = autoCB

    -- Sync Now button
    local syncBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    syncBtn:SetSize(44, 18)
    syncBtn:SetPoint("LEFT", 508, 0)
    syncBtn:SetText("Sync")
    syncBtn:SetNormalFontObject(GameFontNormalSmall)
    syncBtn:SetHighlightFontObject(GameFontHighlightSmall)
    syncBtn:SetScript("OnClick", function()
        local key = row._contactKey
        if key and Comm and Comm._ready then
            Comm:RequestSync(key, true)
        elseif key then
            print("|cff00ccffProfessionBuddy:|r Sync not available.")
        end
    end)
    row.syncBtn = syncBtn

    -- Remove button
    local removeBtn = CreateFrame("Button", nil, row)
    removeBtn:SetSize(16, 16)
    removeBtn:SetPoint("LEFT", 558, 0)

    local removeIcon = removeBtn:CreateTexture(nil, "ARTWORK")
    removeIcon:SetAllPoints()
    removeIcon:SetTexture("Interface\\Buttons\\UI-StopButton")
    removeBtn.icon = removeIcon

    removeBtn:SetScript("OnEnter", function(self)
        self.icon:SetVertexColor(1, 0.3, 0.3)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Remove contact")
        GameTooltip:Show()
    end)
    removeBtn:SetScript("OnLeave", function(self)
        self.icon:SetVertexColor(1, 1, 1)
        GameTooltip:Hide()
    end)
    removeBtn:SetScript("OnClick", function()
        local key = row._contactKey
        if not key then return end
        -- Confirm first: this is a 16x16 button 22 pixels from Order, and the
        -- removal takes their recipes, bags and bank with it.
        ensureRemovePopup()
        StaticPopup_Show("PROFBUDDY_REMOVE_CONTACT", addon:ShortName(key), nil, key)
    end)
    row.removeBtn = removeBtn

    -- Request Order: deep-link into this friend's profession view (the
    -- order composer). Hidden for friends with no synced craftable
    -- profession (nothing to request). 6 px after the Remove button, as
    -- before the 740-wide window moved the row right by 96 (TEST-c9).
    local orderBtn = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    orderBtn:SetSize(72, 18)
    orderBtn:SetPoint("LEFT", 580, 0)
    orderBtn:SetText("Order")
    orderBtn:SetNormalFontObject(GameFontNormalSmall)
    orderBtn:SetHighlightFontObject(GameFontHighlightSmall)
    orderBtn:SetScript("OnClick", function()
        local key = row._contactKey
        if not key then return end
        local profs = craftableProfs(addon.db.characters[key])
        if #profs == 0 then return end

        local tsf = addon.TradeSkillFrame
        if not (tsf and tsf.OpenWithCharacter) then return end

        -- Single craftable profession: open it directly.
        if #profs == 1 then
            tsf:OpenWithCharacter(key, profs[1])
            return
        end

        -- Multiple: popup to pick which profession to order from.
        showOrderMenu(orderBtn, key, profs)
    end)
    orderBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Request a craft order")
        GameTooltip:Show()
    end)
    orderBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    row.orderBtn = orderBtn

    return row
end

----------------------------------------------------------------------
-- Remove a contact: the contact entry, their synced character record and
-- the delta-sync bookkeeping Comm keeps for them. Called from the
-- confirmation popup, never straight from the button.
----------------------------------------------------------------------
function FP:RemoveContact(key)
    key = addon:NormKey(key)
    if not key or not addon.db.contacts[key] then return end

    -- An old request from someone you had added goes with them; one you
    -- declined (they were only listed, not trusted) stays declined
    if addon.db.contacts[key].trusted and addon.Comm and addon.Comm.ClearRequest then
        addon.Comm:ClearRequest(key)
    end
    addon.db.contacts[key] = nil
    if DS then
        DS:RemoveRemoteCharacter(key)
    end
    -- Drop their push/receive epoch state so a later re-add starts clean.
    if addon.Comm and addon.Comm.ForgetPeer then
        addon.Comm:ForgetPeer(key)
    end
    self:Refresh()
end

----------------------------------------------------------------------
-- Refresh: rebuild the sorted contact list
----------------------------------------------------------------------
function FP:Refresh()
    if not self.rows then return end
    -- Nothing to paint behind a hidden tab; the OnShow hook rebuilds.
    if not (self.parent and self.parent:IsVisible()) then
        self._dirty = true
        return
    end
    self._dirty = false

    self:UpdateRequests()

    -- Build sorted list of contact keys. An opposite-faction contact is
    -- listed only with "Show opposite faction friends" on.
    self.contactKeys = {}
    local hidden = 0
    for key, _ in pairs(addon.db.contacts or {}) do
        if addon:ShowsFaction(addon.db.characters and addon.db.characters[key], key) then
            table.insert(self.contactKeys, key)
        else
            hidden = hidden + 1
        end
    end

    -- Sort: favorites first, then auto-sync, then alphabetical
    table.sort(self.contactKeys, function(a, b)
        local aFav = addon:IsFavorite(a) and 1 or 0
        local bFav = addon:IsFavorite(b) and 1 or 0
        if aFav ~= bFav then return aFav > bFav end
        local aAuto = addon.db.contacts[a].autoSync and 1 or 0
        local bAuto = addon.db.contacts[b].autoSync and 1 or 0
        if aAuto ~= bAuto then return aAuto > bAuto end
        return a < b
    end)

    -- Update scroll range
    local maxScroll = math.max(0, #self.contactKeys - Rows())
    self.scrollBar:SetMinMaxValues(0, maxScroll)
    if self.scrollOffset > maxScroll then
        self.scrollOffset = maxScroll
        self.scrollBar:SetValue(maxScroll)
    end

    -- Empty list: say so, and take the lone scroll bar off the blank area.
    local hasContacts = #self.contactKeys > 0
    self.empty:SetText(hidden > 0
        and "Your contacts are all of the other faction. Settings, Friend data: Show opposite-faction friends."
        or "No contacts yet. Type a name above and click Add.")
    self.empty:SetShown(not hasContacts)
    self.scrollBar:SetShown(hasContacts)

    self:UpdateRows()
end

----------------------------------------------------------------------
-- UpdateRows: populate visible rows from contactKeys
----------------------------------------------------------------------
function FP:UpdateRows()
    local shown = Rows()
    for i, row in ipairs(self.rows) do
        local idx = self.scrollOffset + i
        local key = i <= shown and self.contactKeys[idx] or nil

        if key then
            row:Show()
            row._contactKey = key

            -- Favorite star: bright gold when pinned, dim otherwise.
            local fav = addon:IsFavorite(key)
            row.favBtn.icon:SetDesaturated(not fav)
            row.favBtn.icon:SetAlpha(fav and 1 or 0.28)

            local contact = addon.db.contacts[key]
            local charData = addon.db.characters[key]

            -- Name (class-colored if we have data). The realm is not shown:
            -- it is part of the key, not of what the user reads.
            local displayName = addon:ShortName(key)
            if charData and charData.class then
                displayName = addon:ClassColor(charData.class) .. displayName .. "|r"
            end
            row.nameText:SetText(displayName)

            -- Profession icons
            local profIdx = 1
            for _, icon in ipairs(row.profIcons) do icon:Hide() end
            if charData and charData.professions then
                -- Sort professions for consistent display
                local profNames = {}
                for pn, _ in pairs(charData.professions) do
                    -- Skip Smelting (it's part of Mining)
                    if pn ~= "Smelting" then
                        table.insert(profNames, pn)
                    end
                end
                table.sort(profNames)
                for _, pn in ipairs(profNames) do
                    if profIdx <= MAX_FRIEND_PROF_ICONS and PROF_ICONS[pn] then
                        row.profIcons[profIdx]:SetTexture(PROF_ICONS[pn])
                        row.profIcons[profIdx]:Show()
                        profIdx = profIdx + 1
                    end
                end
            end

            -- Last sync
            if contact and contact.lastSync and contact.lastSync > 0 then
                local elapsed = time() - contact.lastSync
                row.syncText:SetText(self:FormatElapsed(elapsed))
                row.syncText:SetTextColor(0.7, 0.7, 0.7)
            elseif charData and charData.lastSync and charData.lastSync > 0 then
                local elapsed = time() - charData.lastSync
                row.syncText:SetText(self:FormatElapsed(elapsed))
                row.syncText:SetTextColor(0.7, 0.7, 0.7)
            else
                row.syncText:SetText("Never")
                row.syncText:SetTextColor(0.5, 0.5, 0.5)
            end

            -- Auto-sync checkbox
            row.autoCB:SetChecked(contact and contact.autoSync)

            -- Request Order button: only if they have a synced craftable
            -- profession to order from
            if #craftableProfs(charData) > 0 then
                row.orderBtn:Show()
            else
                row.orderBtn:Hide()
            end

        else
            row:Hide()
            row._contactKey = nil
        end
    end
end

----------------------------------------------------------------------
-- Format elapsed time
----------------------------------------------------------------------
function FP:FormatElapsed(seconds)
    if seconds < 60 then
        return "Just now"
    elseif seconds < 3600 then
        return math.floor(seconds / 60) .. "m ago"
    elseif seconds < 86400 then
        return math.floor(seconds / 3600) .. "h ago"
    else
        return math.floor(seconds / 86400) .. "d ago"
    end
end
