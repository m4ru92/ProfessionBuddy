-- 2.3.0: the mail PB button in the Send Mail title bar (m4ru: the postage text
-- covered it beside the To field). Run by both window harnesses; the stand-in
-- mail window has only what MailHelper reads.
function MAIL_BUTTON_TESTS(hasTitleText)
    local MH = ProfBuddy.MailHelper
    local NAMES = { "SendMailFrame", "SendMailNameEditBox", "SendMailSubjectEditBox", "SendMailTitleText", "MailFrame" }
    local keep, keepBtn, keepContacts = {}, MH._btn, ProfBuddy.db.contacts
    for _, n in ipairs(NAMES) do keep[n] = rawget(_G, n) end

    local function frame(level)
        local f = CreateFrame("Frame")
        rawset(f, "GetFrameLevel", function() return level end)
        return f
    end
    local titlePoint = { "CENTER", nil, "CENTER", 0, 245 }
    MailFrame = frame(3)
    rawset(MailFrame, "NineSlice", frame(500)); rawset(MailFrame, "TitleContainer", frame(510))
    SendMailFrame = frame(4)
    SendMailNameEditBox, SendMailSubjectEditBox = CreateFrame("EditBox"), CreateFrame("EditBox")
    local to
    rawset(SendMailNameEditBox, "SetText", function(_, t) to = t end)
    SendMailTitleText = hasTitleText and { GetPoint = function() return unpack(titlePoint) end } or false

    MH._btn = nil
    MH:Init()
    local btn, at, level = MH._btn, nil, nil
    EXPECT(btn, "no mail button")
    rawset(btn, "SetPoint", function(_, ...) at = { ... } end)
    rawset(btn, "SetFrameLevel", function(_, l) level = l end)
    local function show() at, level = nil, nil; SendMailFrame:Hide(); SendMailFrame:Show() end
    local function spot(y, l, what)
        EXPECT(at and at[1] == "LEFT" and at[2] == SendMailFrame and at[3] == "TOPLEFT" and at[4] == 62 and at[5] == y,
               what .. ": at " .. tostring(at and at[4]) .. ", " .. tostring(at and at[5]))
        EXPECT(level == l, what .. ": level " .. tostring(level))
    end
    show(); spot(-11, 511, "Blizzard's window")
    if hasTitleText then
        titlePoint = { "CENTER", SendMailFrame, "TOP", -10, -17 }
        show(); spot(-17, 511, "ElvUI's lowered title")
    end
    rawset(MailFrame, "NineSlice", false); rawset(MailFrame, "TitleContainer", false)
    show(); spot(hasTitleText and -17 or -11, 14, "no title bar parts")

    -- the menu opens down and to the right, and a pick fills the To field
    ProfBuddy.db.contacts = { [ProfBuddy:PlayerKey()] = true }
    btn:GetScript("OnClick")(btn)
    local m = MH._menu
    EXPECT(m and m:IsShown(), "the menu did not open")
    local p, rel, rp = m:GetPoint(1)
    EXPECT(p == "TOPLEFT" and rel == btn and rp == "BOTTOMLEFT", "menu at " .. tostring(p) .. " " .. tostring(rp))
    m.buttons[1]:GetScript("OnClick")(m.buttons[1])
    EXPECT(to == ProfBuddy:ShortName(ProfBuddy:PlayerKey()) and not m:IsShown(), "To field: " .. tostring(to))

    for _, n in ipairs(NAMES) do rawset(_G, n, keep[n]) end
    MH._btn, ProfBuddy.db.contacts = keepBtn, keepContacts
end
