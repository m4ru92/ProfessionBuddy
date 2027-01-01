----------------------------------------------------------------------
-- Shared stub environment for the WoW: Forever load harnesses.
--
-- Models what matters for "does PB load cleanly on a modern client":
--   * the 11 legacy globals WoW: Forever removed are ABSENT (ForeverProbe,
--     2026-09-22), plus ChatEdit_InsertLink, ChatFrame_AddMessageEventFilter
--     and GuildRoster, which only exist there as deprecated fallbacks, and
--     GetItemCooldown (m4ru's /run, 2026-11-23);
--   * their C_ replacements are PRESENT and record their calls;
--   * GameTooltip has no OnTooltipSetItem / OnTooltipSetUnit script, and
--     hooking a missing script raises an error, as on the client; item
--     tooltips are extended through TooltipDataProcessor post-calls
--     (TOOLTIP_POSTCALLS) and read with TooltipUtil.GetDisplayedItem, which
--     answers from a tooltip's `_item` link (SHOW_ITEM_TOOLTIP);
--   * registering an event the Forever client does not know raises an
--     error (TRADE_SKILL_UPDATE, CRAFT_*, UPDATE_TRADESKILL_RECAST: probe);
--   * Blizzard_Professions loads on demand, and ProfessionsFrame opens
--     through ShowUIPanel, as in Blizzard's own `forever` UI source.
-- Any other global a file touches resolves to a do-nothing stub value and
-- is recorded in FALLBACK, so a real missing function shows up there
-- instead of passing silently.
----------------------------------------------------------------------

local BASE = assert(PB_BASE, "PB_BASE not set")

PRINTS = {}
local realPrint = print
function print(...)
    local t = {}
    for i = 1, select("#", ...) do t[#t + 1] = tostring((select(i, ...))) end
    local line = table.concat(t, " ")
    PRINTS[#PRINTS + 1] = line
    realPrint(line)
end

-- Globals that must NOT exist on Forever. Reading one gives nil.
REMOVED = {
    GetItemInfo = true, GetItemCount = true, GetItemIcon = true,
    GetSpellInfo = true, GetSpellLink = true, GetSpellTexture = true,
    GetContainerNumSlots = true, GetContainerItemInfo = true, GetContainerItemLink = true,
    -- no global GetItemCooldown (m4ru's /run, 2026-11-23): C_Container's
    GetItemCooldown = true,
    IsAddOnLoaded = true, GetAddOnMetadata = true,
    ChatEdit_InsertLink = true, ChatFrame_AddMessageEventFilter = true, GuildRoster = true,
    -- the classic profession API, which only Source/Classic.lua may touch
    GetTradeSkillLine = true, GetNumTradeSkills = true, GetTradeSkillInfo = true,
    GetNumCrafts = true, GetCraftInfo = true, GetCraftDisplaySkillLine = true,
    GetNumSkillLines = true, GetSkillLineInfo = true, CloseTradeSkill = true, CloseCraft = true,
    DoTradeSkill = true, DoCraft = true, CraftIsEnchanting = true, CraftIsPetTraining = true,
}
UNKNOWN_EVENTS = {
    TRADE_SKILL_UPDATE = true, CRAFT_SHOW = true, CRAFT_UPDATE = true, CRAFT_CLOSE = true,
    UPDATE_TRADESKILL_RECAST = true,
}

-- A value that is callable, indexable and arithmetic-safe, for UI calls
-- nobody asserts on.
local W = {}
W.__index = function(t, k) local v = setmetatable({}, W); rawset(t, k, v); return v end
W.__call = function() return setmetatable({}, W) end
W.__add = function() return 0 end; W.__sub = W.__add; W.__mul = W.__add; W.__div = W.__add
W.__unm = W.__add; W.__mod = W.__add; W.__pow = W.__add
W.__concat = function(a, b) return (type(a) == "string" and a or "") .. (type(b) == "string" and b or "") end
W.__lt = function() return false end; W.__le = function() return false end
W.__len = function() return 0 end
function NEW() return setmetatable({}, W) end

FALLBACK = {}
-- Globals a file tests for before creating them (libraries, the saved
-- variable) must read nil.
local NOT_YET = { LibStub = true, ChatThrottleLib = true, ProfBuddyDB = true, ProfBuddy = true, ElvUI = true,
                  ProfessionsFrame = true,
                  GetMinimapShape = true }   -- defined only by minimap-shape addons
setmetatable(_G, { __index = function(_, k)
    if REMOVED[k] or NOT_YET[k] then return nil end
    FALLBACK[k] = true
    local v = NEW(); rawset(_G, k, v); return v
end })

-- The minimap's addon compartment (Blizzard_Minimap, mainline family:
-- WoW: Forever and retail). LibDBIcon checks for it when it loads.
AddonCompartmentFrame = { registeredAddons = {} }
function AddonCompartmentFrame:RegisterAddon(data) table.insert(self.registeredAddons, data) end
function AddonCompartmentFrame:UpdateDisplay() end

-- ------------------------------------------------------------ frames
FRAMES = {}
REGISTERED = {}
HOOKED = {}
local F = {}
-- Plain data fields code reads on a frame before it ever sets them; a game
-- frame answers nil for those (LibDBIcon reads compartmentData and
-- minimapPos before it sets them).
local FRAME_NIL_FIELDS = { compartmentData = true, minimapPos = true }
F.__index = function(t, k)
    local m = rawget(F, k); if m then return m end
    if FRAME_NIL_FIELDS[k] then return nil end
    local v = NEW(); rawset(t, k, v); return v
end
-- tbc_env.lua sets TOOLTIP_SCRIPTS_KEEP before loading this file: TBC
-- Anniversary's tooltips still have these scripts.
local TOOLTIP_SCRIPTS_GONE = rawget(_G, "TOOLTIP_SCRIPTS_KEEP") and {}
    or { OnTooltipSetItem = true, OnTooltipSetUnit = true, OnTooltipSetSpell = true }
function F:SetScript(s, fn) self._s[s] = fn end
function F:GetScript(s) return self._s[s] end
function F:HasScript(s) return not (self._tooltip and TOOLTIP_SCRIPTS_GONE[s]) end
function F:HookScript(s, fn)
    if self._tooltip and TOOLTIP_SCRIPTS_GONE[s] then
        error(("%s doesn't have a \"%s\" script"):format(tostring(self._name), s))
    end
    HOOKED[#HOOKED + 1] = tostring(self._name) .. ":" .. s
    -- several hooks on one script all run, in order, as in the game
    local prev = self._h[s]
    self._h[s] = prev and function(...) prev(...); fn(...) end or fn
end
function F:RegisterEvent(e)
    if UNKNOWN_EVENTS[e] then error("Attempt to register unknown event \"" .. e .. "\"") end
    REGISTERED[e] = true
    self._ev[e] = true
end
function F:UnregisterEvent(e) self._ev[e] = nil end
function F:UnregisterAllEvents() self._ev = {} end
-- the script, then its hooks (HookScript), as the game runs them
function F:Show() rawset(self, "_vis", true); if not self._shown then self._shown = true
    if self._s.OnShow then self._s.OnShow(self) end
    if self._h.OnShow then self._h.OnShow(self) end end end
function F:Hide() rawset(self, "_vis", false); if self._shown then self._shown = false
    if self._s.OnHide then self._s.OnHide(self) end
    if self._h.OnHide then self._h.OnHide(self) end end end
function F:IsShown() return self._shown end
function F:IsForbidden() return false end
-- A frame the game locks to addons (SecureTransferDialog's buttons): every
-- method but IsForbidden errors when an addon calls it.
function FORBIDDEN_FRAME()
    return setmetatable({ IsForbidden = function() return true end }, { __index = function(_, k)
        return function() error("Attempt to access forbidden object from code tainted by an AddOn (" .. tostring(k) .. ")", 2) end
    end })
end
function F:SetShown(v) if v then self:Show() else self:Hide() end end
-- a modifier key held (Shift, Ctrl or Alt); tests set MODIFIER_DOWN
function IsModifierKeyDown() return MODIFIER_DOWN == true end
function F:IsVisible() return self._shown end
function F:GetName() return self._name end
-- a tab button's index (PanelTemplates tabs, the classic auction house's)
function F:SetID(i) rawset(self, "_id", i) end
function F:GetID() return rawget(self, "_id") or 0 end
function F:SetAttribute(k, v) self._attr[k] = v end
function F:GetAttribute(k) return self._attr[k] end
function F:GetFrameLevel() return 1 end
-- rawget: an unset field reads as a stub table here, and a new edit box or
-- font string answers "" in game
function F:GetText() return rawget(self, "_text") or "" end
-- A tooltip line, kept in _lines so a harness can read what was added.
function F:AddLine(text) local l = rawget(self, "_lines"); if l then l[#l + 1] = text end end
function F:AddDoubleLine(left, right) local l = rawget(self, "_lines"); if l then l[#l + 1] = tostring(left) .. " | " .. tostring(right) end end
function F:SetText(t) self._text = t end
-- a font string's lines centre on each other until it is set otherwise
function F:SetJustifyH(j) rawset(self, "_justH", j) end
function F:GetJustifyH() return rawget(self, "_justH") or "CENTER" end
-- A font string keeps its text, so a harness can read a label back
function F:CreateFontString(name) return CreateFrame("FontString", name, self) end
function F:GetWidth() return 100 end
function F:GetHeight() return 100 end
function F:GetVerticalScroll() return 0 end
function F:GetVerticalScrollRange() return 0 end
function F:SetPoint(...)
    rawset(self, "_points", (rawget(self, "_points") or 0) + 1)
    rawset(self, "_lastPoint", { ... })
    local rel = select(2, ...)
    if type(rel) == "string" then rel = rawget(_G, rel) end
    if type(rel) == "table" and getmetatable(rel) == F then ANCHOR(self, rel) end
end
-- sizes and scroll state, recorded for layout checks (getters stay fixed)
function F:SetSize(w, h) rawset(self, "_size", { w, h }) end
function F:SetWidth(w) local sz = rawget(self, "_size") or {}; sz[1] = w; rawset(self, "_size", sz) end
function F:SetHeight(h) local sz = rawget(self, "_size") or {}; sz[2] = h; rawset(self, "_size", sz) end
function F:SetScrollChild(c) rawset(self, "_child", c) end
function F:SetVerticalScroll(v) rawset(self, "_scroll", v) end
function F:ClearAllPoints() rawset(self, "_points", 0); rawset(self, "_allPoints", nil); UNANCHOR(self) end
-- the frame it covers, for checks that a button sits over another
function F:SetAllPoints(rel)
    rawset(self, "_points", 2); rawset(self, "_allPoints", rel or self._parent)
    local r = rel or rawget(self, "_parent")
    if type(r) == "table" and getmetatable(r) == F then ANCHOR(self, r) end
end
-- the game marks a window you drag as placed by you, and puts it back
-- there after a /reload (its layout cache) while the mark stays
function F:StartMoving() rawset(self, "_userPlaced", true) end
function F:StopMovingOrSizing() end
function F:SetUserPlaced(v) rawset(self, "_userPlaced", v and true or false) end
function F:IsUserPlaced() return rawget(self, "_userPlaced") == true end
function F:GetPoint() return unpack(rawget(self, "_lastPoint") or {}) end
function F:GetNumPoints() return rawget(self, "_points") or 0 end
function F:NumLines() return 0 end
function F:IsMouseOver() return false end
function F:GetChecked() return false end
-- _disabled is stored as true/false: an unset field reads as a stub table here
function F:Disable() rawset(self, "_disabled", true) end
function F:Enable() rawset(self, "_disabled", false) end
function F:IsEnabled() return rawget(self, "_disabled") ~= true end
function F:SetEnabled(on) if on then self:Enable() else self:Disable() end end
function F:GetValue() return 0 end
-- alpha is not protected (SetAlpha isn't in the game's protected list)
function F:SetAlpha(a) rawset(self, "_alpha", a) end
function F:GetAlpha() return rawget(self, "_alpha") or 1 end
function F:EnableMouse(on) rawset(self, "_mouse", on and true or false) end
function F:IsMouseEnabled() return rawget(self, "_mouse") == true end
function F:GetMinMaxValues() return 0, 0 end
function F:GetParent() return self._parent end
function F:GetChildren() return end
function F:GetRegions() return end
-- As in the game, a new frame is shown until something hides it.
function CreateFrame(kind, name, parent, template)
    local f = setmetatable({ _s = {}, _h = {}, _attr = {}, _ev = {}, _name = name, _shown = true,
        _parent = parent, _tooltip = (kind == "GameTooltip"), _kids = {},
        _secure = (type(template) == "string" and template:find("Secure", 1, true)) and true or false }, F)
    FRAMES[#FRAMES + 1] = f
    if name then rawset(_G, name, f) end
    if type(parent) == "table" and type(rawget(parent, "_kids")) == "table" then
        local k = rawget(parent, "_kids"); k[#k + 1] = f
    end
    return f
end

-- Protected frames, as the game has them: a frame made from a secure
-- template, and every frame that holds one (m4ru's TEST-c5 run: the game
-- blocked ProfBuddyTradeSkillFrame:Hide() in combat, a plain frame whose
-- profession icons are secure buttons). In combat, an addon can't show,
-- hide, move or size one: the game blocks the call (ADDON_ACTION_BLOCKED).
-- BLOCKED records each one, and the call errors, so a test fails on it.
BLOCKED, BLOCKED_TRACE = {}, {}
-- Anchors: ANCHORED_TO[r] holds the frames anchored to r. The game also
-- protects a frame that a protected frame is anchored to (moving it would
-- move the protected one): m4ru's TEST-c6 run, Frame:Show() blocked on the
-- craft bar, which the secure Enchant button is anchored to.
ANCHORED_TO = setmetatable({}, { __mode = "k" })
function ANCHOR(f, r)
    local list = rawget(f, "_anchoredTo")
    if not list then list = {}; rawset(f, "_anchoredTo", list) end
    list[#list + 1] = r
    ANCHORED_TO[r] = ANCHORED_TO[r] or {}
    ANCHORED_TO[r][f] = true
end
function UNANCHOR(f)
    for _, r in ipairs(rawget(f, "_anchoredTo") or {}) do
        if ANCHORED_TO[r] then ANCHORED_TO[r][f] = nil end
    end
    rawset(f, "_anchoredTo", nil)
end
-- Protected: made from a secure template, or holding a protected frame,
-- or a protected frame is anchored to it
local function Prot(f, seen)
    if seen[f] then return false end
    seen[f] = true
    if rawget(f, "_secure") then return true end
    for _, k in ipairs(rawget(f, "_kids") or {}) do
        if Prot(k, seen) then return true end
    end
    for g in pairs(ANCHORED_TO[f] or {}) do
        if Prot(g, seen) then return true end
    end
    return false
end
function F:IsProtected()
    if rawget(self, "_secure") then return true, true end
    return Prot(self, {}), false
end
-- The game's own close paths (a window's X, Escape) are secure code, so
-- their Hide goes through; what PB's own OnHide then does is checked.
-- GAME_CLOSE(frame) closes a window that way.
local secureCall
function GAME_CLOSE(f)
    secureCall = f
    f:Hide()
    secureCall = nil
end
-- BLOCK_RECORD: the blocked call does nothing, as in the game, and is
-- only recorded (COMBAT_SWEEP lists them all); otherwise it errors.
BLOCK_RECORD = false
local function Guard(f, op)
    if EXEC and rawget(f, "_game") then return false end
    if secureCall == f and (op == "Hide" or op == "Show") then secureCall = nil; return false end
    if InCombatLockdown() and f:IsProtected() then
        local what = tostring(rawget(f, "_name") or "frame") .. ":" .. op .. "()"
        BLOCKED[#BLOCKED + 1] = what
        BLOCKED_TRACE[#BLOCKED_TRACE + 1] = debug.traceback(what, 3)
        if BLOCK_RECORD then return true end
        error("ADDON_ACTION_BLOCKED: " .. what, 3)
    end
    return false
end

-- Where a blocked call came from: the first ProfessionBuddy line of its trace
function BLOCKED_SITE(trace)
    for line in trace:gmatch("[^\n]+") do
        local at = line:match("(ProfessionBuddy/[%w_/]+%.lua:%d+: in [^\n]*)")
        if at then return trace:match("^[^\n]+") .. " at " .. at end
    end
    return trace:match("^[^\n]+")
end

-- Is f on screen: neither it nor a parent hidden. A new frame is shown in
-- the game until something hides it, so only an explicit Hide (_vis false)
-- counts as hidden.
local function Visible(f)
    while f do
        if rawget(f, "_vis") == false then return false end
        f = rawget(f, "_parent")
        if f == UIParent then return true end
    end
    return true
end
local function Under(f, root)
    while f do
        if f == root then return true end
        f = rawget(f, "_parent")
    end
    return false
end

-- In combat, click every visible button under the given windows (OnClick,
-- PostClick, OnMouseDown, OnMouseUp; a secure one's own click is the
-- game's, so only its PostClick), fire the game's update events, and
-- collect what the game would block. Returns the distinct sites.
function COMBAT_SWEEP(roots, events)
    local keepICL = InCombatLockdown
    InCombatLockdown = function() return true end
    BLOCK_RECORD = true
    BLOCKED, BLOCKED_TRACE = {}, {}
    -- the sweep clicks the detail panel's Favorite star (2.2.9): put the
    -- recipe favorites back afterwards, so later tests start as before
    local PBa = rawget(_G, "ProfBuddy")
    local favs = PBa and PBa.db and type(PBa.db.favorites) == "table" and PBa.db.favorites
    local keepFavs = favs and favs.recipes
    if type(keepFavs) == "table" then
        local copy = {}
        for k, v in pairs(keepFavs) do copy[k] = v end
        keepFavs = copy
    end
    local errors = {}
    for _, e in ipairs(events or {}) do
        local ok, err = pcall(FIRE, e); if not ok then errors[#errors + 1] = e .. ": " .. tostring(err) end
        pcall(FLUSH)
    end
    local list = {}
    for _, f in ipairs(FRAMES) do
        for _, root in ipairs(roots) do
            if root and Under(f, root) then list[#list + 1] = f; break end
        end
    end
    for _, f in ipairs(list) do
        if Visible(f) then
            for _, sc in ipairs({ "OnMouseDown", "OnClick", "PostClick", "OnMouseUp" }) do
                local fn = rawget(f, "_s") and f._s[sc]
                if fn and not (sc == "OnClick" and rawget(f, "_secure")) then
                    local ok, err = pcall(fn, f, "LeftButton", true)
                    if not ok then errors[#errors + 1] = tostring(rawget(f, "_name") or "frame") .. " " .. sc .. ": " .. tostring(err) end
                    pcall(FLUSH)
                end
            end
        end
    end
    for _, e in ipairs(events or {}) do pcall(FIRE, e); pcall(FLUSH) end
    InCombatLockdown = keepICL
    BLOCK_RECORD = false
    if favs then favs.recipes = keepFavs end
    local sites, seen = {}, {}
    for _, t in ipairs(BLOCKED_TRACE) do
        local site = BLOCKED_SITE(t)
        if not seen[site] then seen[site] = true; sites[#sites + 1] = site end
    end
    BLOCKED, BLOCKED_TRACE = {}, {}
    return sites, errors
end
-- A frame's layer and toplevel flag, and how often it was raised, for the
-- window layering checks (2.2.5)
function F:SetFrameStrata(s) rawset(self, "_strata", s) end
function F:GetFrameStrata() return rawget(self, "_strata") or "MEDIUM" end
function F:SetToplevel(v) rawset(self, "_toplevel", v and true or false) end
function F:IsToplevel() return rawget(self, "_toplevel") == true end
function F:Raise() rawset(self, "_raised", (rawget(self, "_raised") or 0) + 1) end
-- The calls Blizzard's API documentation marks IsProtectedFunction
-- (Simple*APIDocumentation, classic_era and classic, 2026-11-10) that PB
-- can reach, plus SetAttribute, which the secure environment guards.
for _, op in ipairs({ "Show", "Hide", "SetShown", "SetPoint", "ClearAllPoints", "SetAllPoints",
                      "SetSize", "SetHeight", "SetWidth", "SetScale", "SetParent",
                      "SetFrameLevel", "SetFrameStrata", "Raise", "Lower", "SetToplevel",
                      "EnableMouse", "EnableMouseWheel", "EnableKeyboard", "SetMouseClickEnabled",
                      "SetMouseMotionEnabled", "SetClampRectInsets", "SetClampedToScreen",
                      "SetHitRectInsets", "SetID", "SetIgnoreParentScale", "StartMoving",
                      "StartSizing", "StopMovingOrSizing", "Enable", "Disable", "SetEnabled",
                      "RegisterForClicks", "RegisterForMouse", "SetAttribute" }) do
    local orig = rawget(F, op)
    F[op] = function(self, ...)
        if Guard(self, op) then return end
        if orig then return orig(self, ...) end
        if op == "SetScale" then rawset(self, "_scale", (...)) end
    end
end
UIParent = CreateFrame("Frame", "UIParent")
GameTooltip = CreateFrame("GameTooltip", "GameTooltip", UIParent)
-- The tooltip knows its owner until it hides, as in the game
rawset(GameTooltip, "SetOwner", function(self, owner) rawset(self, "_owner", owner) end)
rawset(GameTooltip, "IsOwned", function(self, f) return f ~= nil and rawget(self, "_owner") == f end)
rawset(GameTooltip, "Hide", function(self, ...)
    rawset(self, "_owner", nil)
    return F.Hide(self, ...)
end)
-- A trainer service's tooltip (both clients); the trainer harness steps
-- post-hook it, so it is a real method on the tooltip itself
rawset(GameTooltip, "SetTrainerService", function(self, i) rawset(self, "_trainerService", i) end)
UISpecialFrames = {}

-- How the game blames an addon (2.2.10). EXEC is true while the K key runs
-- Blizzard's own code; reading a key an addon wrote, or running a script an
-- addon set, turns it false for the rest of that press, and a protected call
-- is then blocked in combat. An emptied key stays marked until its table is
-- rebuilt, here after 47 unused keys are set to nil, as measured in game.
EXEC = false
local MARKS, SPARE = {}, {}
function MARK(t, k, on) MARKS[t] = MARKS[t] or {}; MARKS[t][k] = on or nil end
function issecurevariable(t, k)
    if type(t) ~= "table" then t, k = _G, t end
    return not (MARKS[t] and MARKS[t][k])
end
local function SpareKey(t)
    SPARE[t] = (SPARE[t] or 0) + 1
    if SPARE[t] >= 47 then
        SPARE[t] = 0
        for k in pairs(MARKS[t] or {}) do
            local v = rawget(t, k)
            if t == UIPanelWindows then v = t[k] end
            if v == nil then MARKS[t][k] = nil end
        end
    end
end
local function Read(t, k)
    if not issecurevariable(t, k) then EXEC = false end
    return t[k]
end
local panels = {}
UIPanelWindows = setmetatable({}, { __index = panels, __newindex = function(t, k, v)
    if type(k) == "number" then return SpareKey(t) end
    panels[k] = v; MARK(t, k, true)
end })

-- Blizzard's panel manager, reduced to the branch PB depends on: a frame
-- with a UIPanelWindows entry is laid out by the (secure) manager, any
-- other frame is simply shown. PANEL_MANAGED records which branch ran.
-- The manager copies the entry to the frame's attributes the first time and
-- reads only those afterwards (GetUIPanelAttribute), so removing the entry
-- later does not release the frame. It shows and hides from secure code,
-- unless the frame's own Show was replaced by an addon. PANEL_SLOT is the
-- frame holding the left slot, taken even if that Show does nothing.
PANEL_MANAGED, SCRIPT_MARKED = {}, {}
PANEL_SLOT = false
function GetUIPanel(key) return key == "left" and PANEL_SLOT or nil end
local function Managed(f)
    if not f._attr["UIPanelLayout-defined"] then
        if not Read(UIPanelWindows, f:GetName()) then return false end
        f._attr["UIPanelLayout-defined"] = true
    end
    return true
end
function ShowUIPanel(f)
    if not f or f:IsShown() then return end
    local managed = Managed(f)
    PANEL_MANAGED[#PANEL_MANAGED + 1] = managed
    if managed then
        PANEL_SLOT = f
        rawset(f, "_points", 1); rawset(f, "_lastPoint", { "MANAGER" })
        if not rawget(f, "Show") then secureCall = f end
    end
    if rawget(f, "Show") then EXEC = false end   -- PB's gate is addon code
    f:Show()
    secureCall = nil
end
function HideUIPanel(f)
    if not f or not f:IsShown() then return end
    if Managed(f) then
        if PANEL_SLOT == f then PANEL_SLOT = false end
        secureCall = f
    end
    f:Hide()
    secureCall = nil
end

-- Blizzard_UIParentPanelManager/Shared/UIPanelLayoutFrame.lua values.
function GetUIPanelLayoutAttribute(name)
    return ({ TOP_OFFSET = -116, LEFT_OFFSET = 16 })[name]
end

-- EventRegistry, reduced to callbacks keyed by owner.
EventRegistry = { _cb = {} }
function EventRegistry:RegisterCallback(event, fn, owner)
    self._cb[event] = self._cb[event] or {}
    self._cb[event][owner or fn] = fn
end
function EventRegistry:UnregisterCallback(event, owner)
    if self._cb[event] then self._cb[event][owner] = nil end
end
function EventRegistry:TriggerEvent(event, ...)
    local list = {}
    for owner, fn in pairs(self._cb[event] or {}) do list[#list + 1] = { owner, fn } end
    table.sort(list, function(a, b) return (a[1].order or 0) < (b[1].order or 0) end)
    for _, e in ipairs(list) do e[2](...) end
end

function ToggleFrame(f)
    if f:IsShown() then HideUIPanel(f) else ShowUIPanel(f) end
end

-- Blizzard_Professions is load-on-demand: ProfessionsFrame does not exist
-- until the first profession window opens (Blizzard_Professions_Bootstrap:
-- ShowProfessionsFrame loads the addon, which registers the panel and
-- fires ADDON_LOADED, then calls ShowUIPanel). On Forever the same frame
-- is the profession book: a BookPage and a CraftingPage, and hiding it
-- closes the open profession (ProfessionsMixin:OnHide).
function ShowProfessionsFrame()
    if not rawget(_G, "ProfessionsFrame") then
        local f = CreateFrame("Frame", "ProfessionsFrame", UIParent)
        f._shown = false      -- hidden="true" in Blizzard's XML
        f.BookPage = CreateFrame("Frame", nil, f)
        f.CraftingPage = CreateFrame("Frame", nil, f)
        f.CraftingPage:Show()
        rawset(f, "_game", true); rawset(f.BookPage, "_game", true)
        if BOOK_PROTECTED then rawset(f.BookPage, "_secure", true) end
        -- the selected profession: marked when addon code ran the write
        local function Select(sl) rawset(f, "selectedSkillLine", sl); MARK(f, "selectedSkillLine", not EXEC) end
        local meta = getmetatable(f)
        setmetatable(f, { __index = meta.__index, __newindex = function(t, k, v)
            if type(k) == "number" and v == nil then return SpareKey(t) end
            rawset(t, k, v)
        end })
        function f:SelectBookPage() self.BookPage:Show(); self.CraftingPage:Hide(); Select(nil) end
        -- The profession tabs on the right (Camelot ProfessionsFrame.xml:
        -- LW, Skinning, Cooking here). Each casts its profession on
        -- "ProfessionsFrame.Show" unless it is the one still loaded
        -- (ProfessionsLargeRightTabMixin); the frame fills spellOffsetIndex in
        -- RefreshRightTabs, AFTER that event, so the first show casts nothing.
        f.rightProfessionTabs = {}
        for i, sl in ipairs({ 165, 393, 185 }) do
            local tab = CreateFrame("Frame", nil, f)
            tab.order, tab.skillLine = i, sl
            EventRegistry:RegisterCallback("ProfessionsFrame.Show", function()
                local info = C_TradeSkillUI.GetBaseProfessionInfo()
                if rawget(tab, "spellOffsetIndex") and info.professionID ~= tab.skillLine then
                    C_TradeSkillUI.OpenTradeSkill(tab.skillLine)   -- CastSpellBookItem
                end
            end, tab)
            f.rightProfessionTabs[i] = tab
        end
        f:SetScript("OnShow", function(self)
            EventRegistry:TriggerEvent("ProfessionsFrame.Show")
            for _, tab in ipairs(self.rightProfessionTabs) do tab.spellOffsetIndex = 1 end
            -- RecastSelectedProfession (Camelot ProfessionsFrame.lua:91)
            if C_TradeSkillUI.GetBaseProfessionInfo().professionID ~= 0 then return end
            if not issecurevariable(self, "selectedSkillLine") then EXEC = false end
            local sl = rawget(self, "selectedSkillLine")   -- a missing field reads as a stub
            if sl then C_TradeSkillUI.OpenTradeSkill(sl) else self:SelectBookPage() end
        end)
        f:SetScript("OnHide", function() C_TradeSkillUI.CloseTradeSkill() end)
        f:SetScript("OnEvent", function(self, event)
            if event == "TRADE_SKILL_SHOW" then
                local was = EXEC
                EXEC = true   -- the game's event, Blizzard's handler
                self.BookPage:Hide(); self.CraftingPage:Show()
                Select(C_TradeSkillUI.GetBaseProfessionInfo().professionID)
                EXEC = was
            end
        end)
        -- a script set from here on is addon code to the game
        for _, script in ipairs({ "OnShow", "OnHide" }) do
            local fn = f:GetScript(script)
            local own = function(...) if SCRIPT_MARKED[script] then EXEC = false end; return fn(...) end
            f:SetScript(script, own)
        end
        SCRIPT_MARKED = {}
        local set = f.SetScript
        rawset(f, "SetScript", function(self, script, fn) SCRIPT_MARKED[script] = true; return set(self, script, fn) end)
        f:RegisterEvent("TRADE_SKILL_SHOW")
        UIPanelWindows.ProfessionsFrame = { area = "left", pushable = 1, xoffset = 35 }
        MARK(UIPanelWindows, "ProfessionsFrame", false)   -- Blizzard's own write
        local was = EXEC
        EXEC = false   -- an addon's event handler
        FIRE("ADDON_LOADED", "Blizzard_Professions")
        EXEC = was
    end
    ShowUIPanel(ProfessionsFrame)
end

-- The K key (Blizzard_ProfessionsBook_Bootstrap.lua, forever branch).
function ToggleProfessionsBook()
    EXEC = true
    if rawget(_G, "ProfessionsFrame") then
        ToggleFrame(ProfessionsFrame)
    else
        ShowProfessionsFrame()
        if ProfessionsFrame and ProfessionsFrame.SelectBookPage then ProfessionsFrame:SelectBookPage() end
    end
    EXEC = false
end
SOUNDKIT = setmetatable({}, { __index = function() return 0 end })

-- Game options through C_CVar. Without this the catch-all answers a truthy
-- stub, which reads as every option ticked. Tests set CVARS.colorblindMode
-- = "1" for the game's Colorblind Mode (Settings > Accessibility).
CVARS = { colorblindMode = "0" }
C_CVar = {
    GetCVar = function(name) return CVARS[name] end,
    GetCVarBool = function(name) return CVARS[name] == "1" end,
}

-- ------------------------------------------------------------ client
-- Forever reports WOW_PROJECT_CAMELOT (18) since build 70245 (Patch 1.60.1
-- API changes); retail (interface 17000 and up) reports 1.
WOW_PROJECT_CAMELOT = 18
WOW_PROJECT_ID = ((rawget(_G, "BUILD_INTERFACE") or 16001) >= 17000) and 1 or 18
WOW_PROJECT_MAINLINE = 1
WOW_PROJECT_CLASSIC = 2
BUILD_INTERFACE = rawget(_G, "BUILD_INTERFACE") or 16001
function GetBuildInfo() return "1.60.1", "69977", "Sep 22 2026", BUILD_INTERFACE end
function PlaySound() end
function InCombatLockdown() return false end
function UnitIsDeadOrGhost() return false end
-- Post-hook a function, as the client does: hooksecurefunc("Global", fn)
-- or hooksecurefunc(table, "key", fn).
function hooksecurefunc(a, b, c)
    local tbl, name, fn = _G, a, b
    if type(a) == "table" then tbl, name, fn = a, b, c end
    if type(name) ~= "string" then return end
    local orig = rawget(tbl, name)
    if type(orig) ~= "function" then return end
    rawset(tbl, name, function(...)
        local r = { orig(...) }
        fn(...)
        return unpack(r)
    end)
end
Enum = { CraftingReagentType = { Basic = 1 }, TooltipDataType = { Item = 0, Spell = 1, Unit = 2 } }

-- Data-driven tooltips (Blizzard_SharedXMLGame/Tooltip, `forever` branch).
TOOLTIP_POSTCALLS = {}
TooltipDataProcessor = { AllTypes = "ALL" }
function TooltipDataProcessor.AddTooltipPostCall(tooltipType, func)
    TOOLTIP_POSTCALLS[#TOOLTIP_POSTCALLS + 1] = { type = tooltipType, fn = func }
end
TooltipUtil = {}
function TooltipUtil.GetDisplayedItem(tip)
    local link = rawget(tip, "_item")
    if not link then return nil end
    return "x", link, tonumber(link:match("item:(%d+)"))
end
-- Show an item on a tooltip the way the client does: clear it, set the item,
-- run every item post-call. Lines added land in tip._lines.
function SHOW_ITEM_TOOLTIP(tip, itemID)
    rawset(tip, "_lines", {})
    rawset(tip, "_item", "|cffffffff|Hitem:" .. itemID .. "::::::::|h[x]|h|r")
    for _, c in ipairs(TOOLTIP_POSTCALLS) do
        if c.type == Enum.TooltipDataType.Item then c.fn(tip, { id = itemID }) end
    end
    return rawget(tip, "_lines")
end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function strtrim(s) return (s or ""):match("^%s*(.-)%s*$") end
function strsplit(sep, s) local out = {}
    for p in (s .. sep):gmatch("(.-)" .. sep:gsub("%p", "%%%0")) do out[#out + 1] = p end
    return unpack(out) end
function GetTime() return 1000 end
-- The game's cast bar data: a harness sets CAST_INFO to UnitCastingInfo's
-- returns (name, text, texture, startMs, endMs, isTradeSkill, castID,
-- notInterruptible, spellID); nil is no cast
CAST_INFO = nil
function UnitCastingInfo(unit) if unit == "player" and CAST_INFO then return unpack(CAST_INFO) end end
function time() return 5000 end
function date() return "2026-09-24" end
function GetLocale() return "enUS" end
-- Forever's own wording (GlobalStrings, build 1.60.1.70205); TBC
-- Anniversary's is "<Random enchantment>"
ITEM_RANDOM_ENCHANT = "<Random additional stats>"
function GetRealmName() return "Realm" end
-- securecallfunction(f, ...) calls f (CallbackHandler, and so AceComm's
-- delivery, goes through it)
function securecallfunction(f, ...) return f(...) end
-- Ambiguate(name, "none"): a same-realm name loses its "-Realm"
function Ambiguate(name)
    local short, realm = tostring(name):match("^(.-)%-(.+)$")
    if short and realm == GetRealmName() then return short end
    return name
end
function UnitName() return "Me" end
-- Not in a group: no unit is in your party or raid
function UnitInParty() return false end
function UnitInRaid() return nil end
function GetUnitName() return "Me" end
function UnitClass() return "Hunter", "HUNTER" end
function UnitRace() return "Tauren", "Tauren" end
function UnitLevel() return 6 end
function UnitFactionGroup() return "Horde" end
function UnitGUID() return "Player-1-00000001" end
function IsShiftKeyDown() return false end
function IsModifiedClick() return false end
-- A chat link click (Blizzard_UIPanels_Game ItemRef.lua); PB post-hooks it
function SetItemRef() end
function IsInGuild() return false end
function IsInGroup() return false end
function IsInRaid() return false end
function GetNumGroupMembers() return 0 end
function GetNumSubgroupMembers() return 0 end
function GetNumGuildMembers() return 0 end
function GetProfessions() return nil end
function GetNumTrainerServices() return 0 end

CALLS = {}
local function rec(name, ret) return function(...) CALLS[#CALLS + 1] = name; return ret end end
-- GetItemCount: bags only (no includeBank), 0 unless a test sets ITEM_COUNT[id]
C_Item = { GetItemInfo = rec("C_Item.GetItemInfo"),
           GetItemCount = function(id) CALLS[#CALLS + 1] = "C_Item.GetItemCount"
               local t = rawget(_G, "ITEM_COUNT"); return t and t[id] or 0 end,
           GetItemIconByID = rec("C_Item.GetItemIconByID") }
C_Spell = { GetSpellInfo = rec("C_Spell.GetSpellInfo"), GetSpellLink = rec("C_Spell.GetSpellLink"),
            GetSpellTexture = rec("C_Spell.GetSpellTexture") }
-- GetItemCooldown: start, duration, enable; 0, 0, 1 unless a test sets
-- ITEM_COOLDOWN[id] = { start, duration } (2.2.7 Salt Shaker)
local function itemCooldown(name)
    return function(id)
        CALLS[#CALLS + 1] = name
        local t = rawget(_G, "ITEM_COOLDOWN")
        local c = t and t[id]
        if c then return c[1], c[2], 1 end
        return 0, 0, 1
    end
end
C_Container = { GetContainerNumSlots = rec("C_Container.GetContainerNumSlots", 0),
                GetContainerItemInfo = rec("C_Container.GetContainerItemInfo"),
                GetContainerItemLink = rec("C_Container.GetContainerItemLink"),
                GetItemCooldown = itemCooldown("C_Container.GetItemCooldown") }
C_AddOns = { IsAddOnLoaded = rec("C_AddOns.IsAddOnLoaded", false), GetAddOnMetadata = rec("C_AddOns.GetAddOnMetadata") }
C_GuildInfo = { GuildRoster = rec("C_GuildInfo.GuildRoster") }
C_ChatInfo = { SendAddonMessage = rec("C_ChatInfo.SendAddonMessage", 0),
               SendChatMessage = rec("C_ChatInfo.SendChatMessage"),
               RegisterAddonMessagePrefix = rec("C_ChatInfo.RegisterAddonMessagePrefix", true),
               IsAddonMessagePrefixRegistered = rec("C_ChatInfo.IsAddonMessagePrefixRegistered", false) }
ChatFrameUtil = { InsertLink = rec("ChatFrameUtil.InsertLink"),
                  AddMessageEventFilter = rec("ChatFrameUtil.AddMessageEventFilter") }
PENDING = {}
C_Timer = { After = function(_, fn) PENDING[#PENDING + 1] = fn end,
            NewTimer = function(_, fn) PENDING[#PENDING + 1] = fn; return { Cancel = function() end } end,
            NewTicker = function() return { Cancel = function() end } end }
function FLUSH() local n = 0
    while #PENDING > 0 and n < 200 do n = n + 1; local fn = table.remove(PENDING, 1); fn() end end

-- ------------------------------------------------------------ loader
-- Load one toc's files in order, the way the client does. libs.xml is
-- expanded to its <Script file="..."/> entries.
function LOAD_TOC(tocName)
    local errs = {}
    local fh = assert(io.open(BASE .. "/" .. tocName, "r"), "no " .. tocName)
    local files = {}
    for line in fh:lines() do
        line = line:gsub("\r", ""):gsub("^%s+", ""):gsub("%s+$", "")
        if line ~= "" and line:sub(1, 1) ~= "#" then files[#files + 1] = line end
    end
    fh:close()
    for _, rel in ipairs(files) do
        if rel:match("%.xml$") then
            local dir = rel:match("^(.*)/") or ""
            local x = assert(io.open(BASE .. "/" .. rel, "r"))
            local body = x:read("*a"); x:close()
            for f in body:gmatch('<Script file="([^"]+)"') do
                local p = BASE .. "/" .. dir .. "/" .. f:gsub("\\", "/")
                local ok, err = pcall(dofile, p)
                if not ok then errs[#errs + 1] = p .. ": " .. tostring(err) end
            end
        else
            local ok, err = pcall(dofile, BASE .. "/" .. rel)
            if not ok then errs[#errs + 1] = rel .. ": " .. tostring(err) end
        end
    end
    return files, errs
end

-- Fire an event at every frame registered for it, the way the client does.
function FIRE(event, ...)
    for _, f in ipairs(FRAMES) do
        if f._s.OnEvent and f._ev[event] then f._s.OnEvent(f, event, ...) end
    end
end

function EXPECT(cond, msg) if not cond then error("FAIL: " .. msg, 2) end end
function PRINTED(pat) for _, l in ipairs(PRINTS) do if l:find(pat, 1, true) then return true end end return false end
