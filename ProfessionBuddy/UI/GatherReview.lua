----------------------------------------------------------------------
-- ProfessionBuddy  --  UI/GatherReview.lua
-- WoW: Forever: "Review gathering loot" (Settings). Lists the ore vein and
-- herb records PB hides because the item is another node's (Knowledge.lua
-- SuspectLoot) and lets the player pick what happens to each. PB never
-- changes a saved record by itself (m4ru, 2026-12-26): only the button at
-- the bottom of this window does.
----------------------------------------------------------------------

local addon = ProfBuddy
local Theme = addon.Theme
local GR = addon:NewModule("GatherReview")

local ROW_H = 22
-- the first look for records waits this long after login
local LOGIN_DELAY = 5

local function Say(text) print("|cff00ccffProfessionBuddy:|r " .. text) end

local function Count(n, one, many) return n .. " " .. (n == 1 and one or many) end

function GR:Init()
    addon:RegisterEvent("PLAYER_LOGIN", function()
        C_Timer.After(LOGIN_DELAY, function() GR:Remind() end)
    end)
end

-- One chat line per login or /reload, only for your own undecided records
function GR:Remind()
    if self._reminded then return end
    self._reminded = true
    local own = addon.Knowledge:SuspectLoot()
    if #own == 0 then return end
    Say(Count(#own, "gathering loot record looks", "gathering loot records look") .. " wrong and "
        .. (#own == 1 and "is" or "are") .. " hidden from tooltips. To keep or remove "
        .. (#own == 1 and "it" or "them") .. ", open Settings and click Review gathering loot.")
end

-- "Mageroyal: Bruiseweed, seen 2 times, 5 to 6 each"
function GR:RowText(r)
    local min, max = r.min or 1, r.max or 1
    return r.node .. ": " .. r.name .. ", seen " .. Count(r.c, "time", "times") .. ", "
        .. (min == max and tostring(max) or (min .. " to " .. max)) .. " each"
end

function GR:BuildWindow()
    local f = CreateFrame("Frame", "PBGatherReviewFrame", UIParent, "BackdropTemplate")
    f:SetSize(560, 420)
    f:SetPoint("CENTER")
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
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
    title:SetText("Review gathering loot")

    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -4, -4)

    local hint = f:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    hint:SetPoint("TOPLEFT", 16, -40)
    hint:SetPoint("TOPRIGHT", -16, -40)
    hint:SetJustifyH("LEFT")
    hint:SetText("|cffccccccEach item below is what another herb or ore vein gives, so it was probably recorded "
        .. "for the wrong one. ProfessionBuddy leaves these out of tooltips and sharing. "
        .. "Nothing changes until you click the button at the bottom.|r")

    local box = CreateFrame("Frame", nil, f, "BackdropTemplate")
    box:SetPoint("TOPLEFT", 14, -84)
    box:SetPoint("BOTTOMRIGHT", -14, 46)
    Theme:SetBackdrop(box, "dialogBox")
    Theme:BackdropColor(box, "dialogBox")
    Theme:BorderColor(box, "dialogBox")

    local sf = CreateFrame("ScrollFrame", nil, box, "UIPanelScrollFrameTemplate")
    sf:SetPoint("TOPLEFT", 8, -8)
    sf:SetPoint("BOTTOMRIGHT", -28, 8)
    local child = CreateFrame("Frame", nil, sf)
    child:SetSize(490, 1)
    sf:SetScrollChild(child)
    f.child, f.rows, f.heads = child, {}, {}

    local empty = child:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    empty:SetPoint("TOPLEFT", 4, -4)
    empty:SetText("|cff888888Nothing to review.|r")
    f.empty = empty

    local closeBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    closeBtn:SetSize(100, 22)
    closeBtn:SetPoint("BOTTOMRIGHT", -14, 14)
    closeBtn:SetText("Close")
    closeBtn:SetScript("OnClick", function() f:Hide() end)

    local apply = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    apply:SetSize(140, 22)
    apply:SetPoint("RIGHT", closeBtn, "LEFT", -8, 0)
    apply:SetScript("OnClick", function() GR:Apply() end)
    f.apply = apply

    f:SetScript("OnShow", function() GR:Load() end)
    tinsert(UISpecialFrames, "PBGatherReviewFrame")
    f:Hide()
    self.window = f
    return f
end

local function RowAt(f, i)
    local row = f.rows[i]
    if row then return row end
    row = CreateFrame("CheckButton", nil, f.child, "UICheckButtonTemplate")
    row:SetSize(24, 24)
    local t = row:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    t:SetPoint("LEFT", row, "RIGHT", 4, 0)
    t:SetWidth(455)
    t:SetJustifyH("LEFT")
    t:SetWordWrap(false)
    t:SetTextColor(0.9, 0.9, 0.9)
    row.label = t
    row:SetScript("OnClick", function(cb)
        cb.entry.ticked = cb:GetChecked() and true or false
        GR:UpdateButton()
    end)
    f.rows[i] = row
    return row
end

local function HeadAt(f, i)
    local h = f.heads[i]
    if h then return h end
    h = f.child:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    h:SetWidth(480)
    h:SetJustifyH("LEFT")
    h:SetWordWrap(false)
    h:SetTextColor(1, 0.82, 0)
    f.heads[i] = h
    return h
end

-- Read the records again and draw them: your own first, all ticked, then
-- each friend's, ticked while hidden.
function GR:Load()
    local f = self.window
    local own, friends = addon.Knowledge:SuspectLoot()
    self.own, self.friends = own, friends
    local y, nRow, nHead, peer = 0, 0, 0, nil
    local function head(text)
        nHead = nHead + 1
        local h = HeadAt(f, nHead)
        if y > 0 then y = y + 8 end
        h:ClearAllPoints()
        h:SetPoint("TOPLEFT", 4, -y - 4)
        h:SetText(text)
        h:Show()
        y = y + ROW_H
    end
    local function add(r)
        nRow = nRow + 1
        local row = RowAt(f, nRow)
        row.entry = r
        row:ClearAllPoints()
        row:SetPoint("TOPLEFT", 0, -y)
        row.label:SetText(self:RowText(r))
        row:SetChecked(r.ticked)
        row:Show()
        y = y + ROW_H
    end
    if #own > 0 then head("Yours. Ticked: removed. Unticked: kept and shown again.") end
    for _, r in ipairs(own) do r.ticked = true; add(r) end
    for _, r in ipairs(friends) do
        if r.peer ~= peer then
            peer = r.peer
            head("From " .. addon:ShortName(peer) .. ". Ticked: hidden. Unticked: shown.")
        end
        r.ticked = r.hidden
        add(r)
    end
    for i = nRow + 1, #f.rows do f.rows[i]:Hide() end
    for i = nHead + 1, #f.heads do f.heads[i]:Hide() end
    f.child:SetHeight(math.max(1, y))
    if nRow > 0 then f.empty:Hide() else f.empty:Show() end
    self:UpdateButton()
end

-- The button says what a click does: remove, keep, or save friends' choices
function GR:UpdateButton()
    local b, remove, changed = self.window.apply, 0, false
    for _, r in ipairs(self.own) do if r.ticked then remove = remove + 1 end end
    for _, r in ipairs(self.friends) do if r.ticked ~= r.hidden then changed = true end end
    if remove > 0 then b:SetText("Remove " .. remove)
    elseif #self.own > 0 then b:SetText("Keep " .. #self.own)
    else b:SetText("Save") end
    if #self.own > 0 or changed then b:Enable() else b:Disable() end
end

function GR:Apply()
    local removed, kept, changed = addon.Knowledge:DecideSuspects(self.own, self.friends)
    local said = {}
    if removed > 0 then said[#said + 1] = "removed " .. removed end
    if kept > 0 then said[#said + 1] = "kept " .. kept end
    if changed > 0 then said[#said + 1] = "changed " .. changed .. " from friends" end
    if #said > 0 then Say("Gathering loot: " .. table.concat(said, ", ") .. ".") end
    self:Load()
end

function GR:Toggle()
    local f = self.window or self:BuildWindow()
    if f:IsShown() then f:Hide() else f:Show() end
end
