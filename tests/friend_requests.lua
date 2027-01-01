----------------------------------------------------------------------
-- 2.3.1: friend requests (Comm.lua NoteRequest, the Friends tab). Run by
-- the Forever and both TBC window harnesses with their EXPECT and FLUSH.
----------------------------------------------------------------------
local PB = ProfBuddy
local C, FP, OP, S, UI = PB.Comm, PB.FriendsPanel, PB.OrdersPanel, PB.db, PB.UI
local ser = LibStub("AceSerializer-3.0")
local keep = { print = print, time = time, IsInGuild = IsInGuild, GetNumGuildMembers = GetNumGuildMembers,
    GetGuildRosterInfo = GetGuildRosterInfo, IsInGroup = IsInGroup, PlayerKey = PB.PlayerKey }
local keepWhisper, keepContacts, keepShare = C.SendWhisper, S.contacts, S.settings.shareData
local keepReq, keepDec = S.friendRequests, S.declinedRequests
local clock = keep.time()
time = function() return clock end
IsInGuild = function() return false end
IsInGroup = function() return false end
local lines, sent = {}, {}
print = function(...) lines[#lines + 1] = tostring((...)) end
C.SendWhisper = function(_, t, d, to) sent[#sent + 1] = { t = t, d = d, to = to } end
local function said(s) local n = 0; for _, l in ipairs(lines) do if l:find(s, 1, true) then n = n + 1 end end return n end
local function sentTo(t) local n = 0; for _, m in ipairs(sent) do if m.t == t then n = n + 1 end end return n end
local function login() C._saidRequest, C._toldNotAdded, C._pendingSync, C._trustPending, C._servedUsAt, C._pushOnReply = nil end
local function fresh()
    lines, sent = {}, {}; login(); C:_ResetServeCooldown()
    S.contacts, S.friendRequests, S.declinedRequests = {}, nil, nil
end
local function wire(t, d) d = d or {}; d._type, d._commrev = t, 13; return ser:Serialize(d) end
local function hear(who, text, dist) C:OnMessageReceived("PBuddy", text, dist or "WHISPER", who) end
local function ask(who) hear(who, wire("SYNC_REQ", { ask = true })) end
local function open() local o = {}; for _, r in ipairs(C:FriendRequests()) do o[#o + 1] = PB:ShortName(r.key) end return table.concat(o, ",") end
local LINE = "added you in ProfessionBuddy. Accept or decline in the Friends tab."
local HIM = "Nora Added"
local KEY = PB:NormKey(HIM)
S.settings.shareData = true

-- a stranger: listed once, one line per login, still told "not added"
fresh(); ask(HIM)
EXPECT(open() == PB:ShortName(KEY) and said(PB:ShortName(KEY) .. " " .. LINE) == 1, "a stranger's add: " .. open() .. " / " .. tostring(lines[1]))
EXPECT(sentTo("NOT_ADDED") == 1 and not S.contacts[KEY] and not S.characters[KEY], "listing them trusted or stored them")
clock = clock + 60; ask(HIM); ask(HIM)
EXPECT(#C:FriendRequests() == 1 and said(LINE) == 1, "a second line in the same login")
login(); ask(HIM); EXPECT(said(LINE) == 2, "no line after the next login")
-- what is not an add
fresh()
hear(HIM, wire("SYNC_REQ")); hear(HIM, wire("SYNC_REQ", { scope = "recipes" })); hear(HIM, wire("HELLO", { ask = true }))
hear(HIM, wire("SYNC_REQ", { ask = true }), "GUILD"); hear(HIM, wire("SYNC_REQ", { ask = true, pad = ("x"):rep(300) }))
EXPECT(#C:FriendRequests() == 0 and #lines == 0, "an automatic sync, a broadcast, or an oversized message was listed")
-- a guildmate (the Hircus case): served as before, and listed
IsInGuild = function() return true end
GetNumGuildMembers = function() return 1 end
GetGuildRosterInfo = function() return HIM, "M", 1, 20, nil, nil, nil, nil, true end; C._guildSet = nil
ask(HIM)
EXPECT(#C:FriendRequests() == 1 and said(LINE) == 1 and sentTo("SYNC_DATA") == 1 and sentTo("NOT_ADDED") == 0, "a guildmate's add")
ask(HIM); EXPECT(said(LINE) == 1 and sentTo("SYNC_DATA") == 1, "the serve cooldown changed")
fresh(); hear(HIM, wire("SYNC_REQ", { scope = "recipes" }))
EXPECT(#C:FriendRequests() == 0, "a Guild tab pull was listed as an add")
-- while the guild roster is still loading, and once it has
fresh(); GetNumGuildMembers = function() return 0 end; C._guildSet = nil
ask(HIM); EXPECT(#C:FriendRequests() == 1, "not listed while the roster loads")
GetNumGuildMembers = function() return 1 end; C._guildSet = nil; C:FlushTrustPending()
EXPECT(#C:FriendRequests() == 1 and said(LINE) == 1, "the replayed message listed them twice")
IsInGuild = function() return false end; C._guildSet = nil
-- already added: nothing. Listed but not trusted (Auto-add party members): shown
fresh(); S.contacts[KEY] = { trusted = true, autoSync = false, lastSync = 0 }; ask(HIM)
EXPECT(#C:FriendRequests() == 0 and #lines == 0, "someone already added was listed")
S.contacts[KEY].trusted = false; ask(HIM); EXPECT(#C:FriendRequests() == 1, "an untrusted contact's add was not listed")

-- 20 at most; someone listed already can still press Sync
fresh()
local AB = "abcdefghijklmnopqrstuvwxyz"
for i = 1, 26 do clock = clock + 31; ask("Flood" .. AB:sub(i, i) .. " Er") end
EXPECT(#C:FriendRequests() == 20 and said(LINE) == 20, "the cap: " .. #C:FriendRequests())
local firstAt = C:FriendRequests()[1].at; ask("Flooda Er")
EXPECT(#C:FriendRequests() == 20 and C:FriendRequests()[1].at > firstAt, "a listed one's new press did not count")
-- 30 days from their last press
clock = clock + 30 * 86400 - 10; EXPECT(#C:FriendRequests() > 0, "expired early")
clock = clock + 31 * 86400; EXPECT(#C:FriendRequests() == 0 and next(S.friendRequests) == nil, "not expired")
-- per character
fresh(); ask(HIM); PB.PlayerKey = function() return PB:NormKey("Other Me") end
EXPECT(#C:FriendRequests() == 0, "listed on a character they did not add")
PB.PlayerKey = keep.PlayerKey; EXPECT(#C:FriendRequests() == 1, "lost on the character they added")

-- Accept: trusted, asked, and ours goes back once when theirs arrives
fresh(); ask(HIM); lines, sent = {}, {}
C:AcceptRequest(KEY)
EXPECT(S.contacts[KEY] and S.contacts[KEY].trusted and #C:FriendRequests() == 0, "Accept did not add and trust them")
EXPECT(#lines == 1 and said("Added " .. PB:ShortName(KEY) .. ". Syncing now.") == 1, "Accept's line: " .. table.concat(lines, " | "))
EXPECT(#sent == 1 and sent[1].t == "SYNC_REQ" and sent[1].to == KEY, "Accept did not ask for theirs")
local data = { class = "MAGE", level = 20, professions = {}, inventory = { bags = {}, bank = {} }, epoch = 5 }
hear(HIM, wire("SYNC_DATA", data))
EXPECT(sentTo("SYNC_DATA") == 1, "ours was not sent back")
hear(HIM, wire("SYNC_DATA", data)); EXPECT(sentTo("SYNC_DATA") == 1, "ours was sent twice")
ask(HIM); EXPECT(#C:FriendRequests() == 0, "an accepted friend was listed again")
-- they are offline: the usual line, and no push out of nowhere
fresh(); ask(HIM); C:AcceptRequest(KEY); FLUSH()
EXPECT(said("didn't respond") == 1 and sentTo("SYNC_DATA") == 0, "an offline accept")

-- Decline: silent, for good, until you add them yourself
fresh(); ask(HIM); lines, sent = {}, {}; C:DeclineRequest(KEY)
EXPECT(#lines == 0 and #sent == 0 and #C:FriendRequests() == 0 and not S.contacts[KEY], "Decline said or sent something")
login(); clock = clock + 40 * 86400; ask(HIM)
EXPECT(#C:FriendRequests() == 0 and said(LINE) == 0, "a declined one came back")
S.contacts[KEY] = { trusted = false, autoSync = false, lastSync = 0 }; FP:RemoveContact(KEY); ask(HIM)
EXPECT(#C:FriendRequests() == 0, "removing an untrusted contact undid Decline")
C:RequestSync(HIM, true); EXPECT(not S.declinedRequests[KEY], "adding them did not undo Decline")
FP:RemoveContact(KEY); ask(HIM); EXPECT(#C:FriendRequests() == 1, "not listed after an add and a remove")

-- the section on the Friends tab, and the counts on both windows' tabs
fresh()
local TSF = PB.TradeSkillFrame
if TSF.frame and TSF.frame:IsShown() then TSF.frame:Hide(); FLUSH() end
FP:Toggle(); FP.parent.IsVisible = function() return true end
FP:Refresh()
local box, rows = FP.requests, FP.VisibleRows()
local function headerUnder() local p = rawget(FP.headerBar, "_lastPoint"); return p and p[2] end
EXPECT(not box:IsShown() and headerUnder() == FP.addBar, "an empty section shows")
local badge = rawget(FP, "_tabBadge")
EXPECT(type(badge) == "table" and OP._badgeCounts[badge] == FP.RequestCount, "no count on the Friends tab")
local strip = 0
for _, b in ipairs(OP._badges) do if OP._badgeCounts[b] == FP.RequestCount then strip = strip + 1 end end
EXPECT(not TSF.navTabs or strip == 2, "no count on the profession window's Friends button: " .. strip)
local texts = {}
local keepSet, keepHide = badge.SetText, badge.Hide
badge.SetText = function(b, t) texts[#texts + 1] = t; return keepSet(b, t) end
badge.Hide = function(b) texts[#texts + 1] = "hidden"; return keepHide(b) end
for i = 1, 5 do clock = clock + 31; ask("Askr" .. AB:sub(i, i) .. " Er") end
EXPECT(texts[#texts] == "(5)", "the tab's count: " .. tostring(texts[#texts]))
EXPECT(box:IsShown() and box.title:GetText() == "Friend requests (5)" and box.more:IsShown(), "the title: " .. tostring(box.title:GetText()))
EXPECT(headerUnder() == box and FP.VisibleRows() == rows - 4 and rawget(box, "_size")[2] + 4 == 22 * 4, "the list did not make room")
EXPECT(box.rows[3]:IsShown() and box.rows[1]._key == PB:NormKey("Askra Er"), "the rows, oldest first")
box:GetScript("OnMouseWheel")(box, -1); box:GetScript("OnMouseWheel")(box, -1); box:GetScript("OnMouseWheel")(box, -1)
EXPECT(box.rows[3]._key == PB:NormKey("Askre Er"), "scrolled to " .. tostring(box.rows[3]._key))
box.rows[3].decline:GetScript("OnClick")(box.rows[3].decline)
box.rows[1].accept:GetScript("OnClick")(box.rows[1].accept)
EXPECT(S.declinedRequests[PB:NormKey("Askre Er")] and S.contacts[PB:NormKey("Askrb Er")], "a button acted on another row")
EXPECT(box.title:GetText() == "Friend requests (3)" and not box.more:IsShown() and box.rows[3]:IsShown(), "after two answers")
for _ = 1, 3 do box.rows[1].decline:GetScript("OnClick")(box.rows[1].decline) end
EXPECT(not box:IsShown() and FP.VisibleRows() == rows and headerUnder() == FP.addBar and texts[#texts] == "hidden", "the section stayed after the last answer")
badge.SetText, badge.Hide = keepSet, keepHide
FP.parent.IsVisible = nil
UI:Hide()

print, time, IsInGuild, GetNumGuildMembers = keep.print, keep.time, keep.IsInGuild, keep.GetNumGuildMembers
GetGuildRosterInfo, IsInGroup = keep.GetGuildRosterInfo, keep.IsInGroup
C.SendWhisper, S.contacts, S.settings.shareData = keepWhisper, keepContacts, keepShare
S.friendRequests, S.declinedRequests = keepReq, keepDec
login(); C._guildSet = nil
