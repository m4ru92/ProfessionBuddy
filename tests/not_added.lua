----------------------------------------------------------------------
-- 2.3.0: "hasn't added you" (Comm.lua, NOT_ADDED) and the Battle.net
-- picker's warning while "Also trust them" is off. Run by the Forever and
-- TBC window harnesses with their EXPECT and FLUSH.
----------------------------------------------------------------------
local PB = ProfBuddy
local C, BN, S = PB.Comm, PB.BattleNet, PB.db
local ser = LibStub("AceSerializer-3.0")
local FOREVER = PB.Source.REALM_TOKEN ~= nil
local keep = { print = print, time = time, IsInGuild = IsInGuild, GetNumGuildMembers = GetNumGuildMembers,
    GetGuildRosterInfo = GetGuildRosterInfo, IsInGroup = IsInGroup, BNConnected = BNConnected,
    BNGetNumFriends = BNGetNumFriends, C_BattleNet = C_BattleNet }
local keepWhisper, keepContacts, keepShare = C.SendWhisper, S.contacts, S.settings.shareData
local keepBN = { S.settings.bnetAutoAdd, S.settings.bnetTrust, S.settings.bnetPicks }
local clock = keep.time()
time = function() return clock end
IsInGuild = function() return false end
IsInGroup = function() return false end
local lines, sent = {}, {}
print = function(...) lines[#lines + 1] = tostring((...)) end
C.SendWhisper = function(_, t, d, to) sent[#sent + 1] = { t = t, d = d, to = to } end
local function said(s) for _, l in ipairs(lines) do if l:find(s, 1, true) then return true end end return false end
local function fresh() lines, sent = {}, {}; C._toldNotAdded, C._pendingSync, C._trustPending, C._servedUsAt = nil, nil, nil, nil end
local function wire(t, d) d = d or {}; d._type, d._commrev = t, 13; return ser:Serialize(d) end
local function hear(who, text, dist) C:OnMessageReceived("PBuddy", text, dist or "WHISPER", who) end
local HIM = "Nora Added"
local KEY = PB:NormKey(HIM)
S.contacts = {}
S.settings.shareData = true

-- the one who is asked
fresh(); hear(HIM, wire("SYNC_REQ", { ask = true }))
EXPECT(#sent == 1 and sent[1].t == "NOT_ADDED" and sent[1].to == KEY, "a stranger's Sync click got no answer")
EXPECT(next(sent[1].d) == nil, "the answer carries data")
EXPECT(not S.contacts[KEY] and not S.characters[KEY], "a stranger's click left a record")
EXPECT(#wire("NOT_ADDED") <= #wire("SYNC_REQ", { ask = true }), "the answer is longer than the question")
hear(HIM, wire("SYNC_REQ", { ask = true }))
EXPECT(#sent == 1, "answered twice inside 30 s")
clock = clock + 31; hear(HIM, wire("SYNC_REQ", { ask = true }))
EXPECT(#sent == 2, "not answered again after 30 s")
fresh(); hear(HIM, wire("SYNC_REQ")); hear(HIM, wire("SYNC_REQ", { scope = "recipes" })); hear(HIM, wire("HELLO", { ask = true }))
EXPECT(#sent == 0, "answered an automatic request, an older version, or another message")
hear(HIM, wire("SYNC_REQ", { ask = true }), "GUILD")
hear(HIM, wire("SYNC_REQ", { ask = true, pad = ("x"):rep(300) }))
EXPECT(#sent == 0, "answered a broadcast or an oversized message")
S.settings.shareData = false; hear(HIM, wire("SYNC_REQ", { ask = true })); S.settings.shareData = true
EXPECT(#sent == 0, "answered with sharing off")
IsInGuild = function() return true end; GetNumGuildMembers = function() return 0 end; C._guildSet = nil
hear(HIM, wire("SYNC_REQ", { ask = true }))
EXPECT(#sent == 0, "answered while the guild roster was still loading")
GetNumGuildMembers = function() return 1 end
GetGuildRosterInfo = function() return "Some Oneelse", "M", 1, 20, nil, nil, nil, nil, true end
hear(HIM, wire("SYNC_REQ", { ask = true }))
EXPECT(#sent == 1 and sent[1].t == "NOT_ADDED", "not answered once the roster had loaded")
IsInGuild = function() return false end; C._guildSet = nil
fresh(); for i = 1, 40 do hear("Flood" .. ("abcdefghijklmnopqrstuvwxyzabcdefghijklmnop"):sub(1, i) .. " Er", wire("SYNC_REQ", { ask = true })) end
EXPECT(#sent == 16, "a flood of names got " .. #sent .. " answers")

-- the one who asks
fresh(); hear(HIM, wire("NOT_ADDED"))
EXPECT(#lines == 0, "a stranger's NOT_ADDED printed a line")
C:RequestSync(HIM, true)
EXPECT(#sent == 1 and sent[1].d.ask == true, "a Sync click does not say it was a click")
hear(HIM, wire("NOT_ADDED"), "GUILD")
EXPECT(not said("hasn't added you"), "taken from a broadcast")
C._heardContact = {}; S.contacts[KEY].autoSync = true
local pushes, keepPush = 0, C.QueueIncrementalUpdate
C.QueueIncrementalUpdate = function() pushes = pushes + 1 end
hear(HIM, wire("NOT_ADDED"))
C.QueueIncrementalUpdate = keepPush
local me = PB:PlayerKey()
if FOREVER then me = PB:ShortName(me) end
EXPECT(said("hasn't added you") and said("/pb sync " .. me .. ","), "the line: " .. tostring(lines[#lines]))
EXPECT(PB:SameKey(C:NormalizeContactKey(me), PB:PlayerKey()), "the name in the line is not ours: " .. me)
EXPECT(pushes == 0, "started pushing to someone who drops it")
local n = #lines; hear(HIM, wire("NOT_ADDED")); FLUSH()
EXPECT(#lines == n and not said("didn't respond"), "a second line after the answer")
fresh(); C:RequestSync(HIM)
EXPECT(sent[1] and sent[1].d.ask == nil, "an automatic sync asks for the answer")
hear(HIM, wire("NOT_ADDED")); EXPECT(#lines == 0, "an automatic sync printed a line")
-- nobody answers: a stranger may not have added us, a guildmate needs nothing
fresh(); C:RequestSync(HIM, true); FLUSH()
EXPECT(said("didn't respond (offline, not running ProfessionBuddy, or they haven't added you)."), "the timeout line")
IsInGuild = function() return true end
GetGuildRosterInfo = function() return HIM, "M", 1, 20, nil, nil, nil, nil, true end; C._guildSet = nil
fresh(); C:RequestSync(HIM, true); FLUSH()
EXPECT(said("didn't respond (offline or not running ProfessionBuddy)."), "the timeout line for a guildmate")
IsInGuild = function() return false end; C._guildSet = nil

-- the Battle.net picker
S.contacts = {}
BNConnected = function() return true end
BNGetNumFriends = function() return 1 end
local char, fac = "Bnet Pal"
C_BattleNet = {
    GetFriendAccountInfo = function() return { battleTag = "Pal#1" } end,
    GetFriendNumGameAccounts = function() return 1 end,
    GetFriendGameAccountInfo = function() return { clientProgram = "WoW", isOnline = true, wowProjectID = WOW_PROJECT_ID,
        isInCurrentRegion = true, characterName = char, realmName = not FOREVER and "Test Realm" or nil, factionName = fac or (UnitFactionGroup("player")) } end,
}
S.settings.bnetAutoAdd, S.settings.bnetTrust, S.settings.bnetPicks = false, false, {}
BN.window = nil                 -- as after a login: the first click builds it
fresh(); BN:ToggleWindow()
EXPECT(BN.window:IsShown(), "the first click on Battle.net did not open the window")
local function hint() return BN.window.hint:GetText() or "" end
local function status() return BN.window.rows[1].status:GetText() or "" end
EXPECT(hint():find("Also trust them is off", 1, true) and BN.window.trust:IsEnabled(), "auto-add off: " .. hint())
EXPECT(status():find(FOREVER and "playing Bnet Pal|r" or "playing Bnet Pal (Test Realm)|r", 1, true), "status: " .. status())
-- Auto-add off: a tick adds the character they are on, and only that one
local function count() local n = 0; for _ in pairs(S.contacts) do n = n + 1 end return n end
BN:Scan(); EXPECT(count() == 0, "a scan added someone with auto-add off")
S.settings.bnetTrust = true; BN:SetPicked("Pal#1", true); BN:RefreshWindow()
local first = S.contacts[PB:NormKey(FOREVER and "Bnet Pal" or "Bnet Pal-Test Realm")]
EXPECT(first and first.trusted and first.autoSync and #sent == 1, "a tick with auto-add off did not add and sync them")
EXPECT(sent[1].d.ask == true, "a Battle.net pick sends no friend request")
EXPECT(hint():find("they're playing now", 1, true) and status():find("playing", 1, true), "after the tick: " .. hint() .. status())
char = "Alt Pal"; BN:Scan(); BN:SetTrust(true); BN:RefreshWindow()
EXPECT(count() == 1, "auto-add off, but a later character was added")
EXPECT(status():find("not added: Auto-add is off", 1, true), "no reason shown: " .. status())
-- no reason for someone not ticked; the other faction says so
S.settings.bnetPicks = {}; BN:RefreshWindow()
EXPECT(not status():find("not added", 1, true), "a reason for a friend you did not tick")
S.settings.bnetPicks = { ["Pal#1"] = true }; fac = "Neither"; BN:SetAutoAdd(true); BN:RefreshWindow()
EXPECT(count() == 1 and status():find("not added: on the other faction", 1, true), "faction: " .. status())
fac = nil; char = "Bnet Pal"; S.contacts = {}; S.settings.bnetPicks = {}; BN:SetTrust(false); BN:SetAutoAdd(false); fresh()
BN:SetAutoAdd(true); BN:RefreshWindow()
EXPECT(hint():find("Also trust them is off", 1, true), "no warning: " .. hint())
BN:SetPicked("Pal#1", true)
EXPECT(said("Added ") and said("They can't sync with you yet"), "the added line without trust: " .. tostring(lines[1]))
BN.window.trust.GetChecked = function() return true end; BN.window.trust:GetScript("OnClick")(BN.window.trust)
EXPECT(S.settings.bnetTrust and hint():find("Tick the friends to add", 1, true), "the warning stayed: " .. hint())
fresh(); char = "Second Pal"; BN:Scan()
EXPECT(said("Added ") and not said("can't sync"), "a trusted add still warns")
-- already listed untrusted from a group: trusted with the rest, once
local GRP = PB:NormKey(FOREVER and "Group Pal" or "Group Pal-Test Realm")
local function grp(t, tag) return { trusted = t, autoSync = false, lastSync = 5, bnet = tag } end
char = "Group Pal"
BN:SetTrust(false); S.contacts = { [GRP] = grp(false) }; fresh(); BN:Scan()
EXPECT(not S.contacts[GRP].trusted and not S.contacts[GRP].bnet and #sent == 0 and #lines == 0, "a group contact changed while trust is off")
BN:SetTrust(true)
local g = S.contacts[GRP]
EXPECT(g.trusted and g.autoSync and g.bnet == "Pal#1" and g.lastSync == 5, "ticking trust skipped a group contact")
EXPECT(#sent == 1 and sent[1].t == "SYNC_REQ" and said("Now trusting "), "synced " .. #sent .. " times")
BN:Scan(); BN:Scan()
EXPECT(#sent == 1 and #lines == 1, "trusted again on a later scan")
BN:SetTrust(false)
EXPECT(not S.contacts[GRP].trusted and not S.contacts[GRP].autoSync, "unticking trust kept it trusted")
fresh(); BN:SetTrust(true)
EXPECT(S.contacts[GRP].trusted and #sent == 1, "ticking again synced " .. #sent .. " times")
S.contacts = { [GRP] = grp(false) }; fresh(); BN:Scan()
EXPECT(S.contacts[GRP].trusted and #sent == 1, "a friend logging in later was skipped")
S.contacts = { [GRP] = grp(true) }; fresh(); BN:Scan()
EXPECT(not S.contacts[GRP].bnet and not S.contacts[GRP].autoSync and #sent == 0, "a contact you trusted was changed")
S.contacts = { [GRP] = grp(false) }; S.settings.bnetPicks = {}; fresh(); BN:Scan()
EXPECT(not S.contacts[GRP].trusted and #sent == 0, "a friend you did not tick was trusted")
BN.window.trust.GetChecked = nil
BN.window:Hide()

S.contacts, S.settings.shareData, C.SendWhisper = keepContacts, keepShare, keepWhisper
S.settings.bnetAutoAdd, S.settings.bnetTrust, S.settings.bnetPicks = keepBN[1], keepBN[2], keepBN[3]
FLUSH(); fresh(); C._guildSet = nil; C._pendingReq = nil
for _, k in ipairs({ "print", "time", "IsInGuild", "GetNumGuildMembers", "GetGuildRosterInfo", "IsInGroup", "BNConnected",
    "BNGetNumFriends", "C_BattleNet" }) do _G[k] = keep[k] end
