----------------------------------------------------------------------
-- ProfessionBuddy  --  Core.lua
-- Addon bootstrap, event dispatch, slash commands
----------------------------------------------------------------------

ProfBuddy = ProfBuddy or {}

local addon = ProfBuddy
addon.version = "2.2.10"
addon.modules = {}

-- Professions with a browsable recipe list in the static DB. The gathering
-- professions have no recipe list to open, so nothing routes a click or an
-- order at them. Defined once here; the panels and the profession window all
-- read this table rather than keeping their own copy.
addon.CRAFTABLE_PROFS = {
    ["Alchemy"] = true, ["Blacksmithing"] = true, ["Cooking"] = true,
    ["Enchanting"] = true, ["Engineering"] = true, ["First Aid"] = true,
    ["Jewelcrafting"] = true, ["Leatherworking"] = true,
    ["Smelting"] = true, ["Tailoring"] = true,
}

-- Professions only one class has (class file name). Poisons is the rogue's
-- class skill and benefits nobody else, so it is shown only to the rogue
-- using it: never synced, never listed for an alt, friend or guildmate, and
-- never in CRAFTABLE_PROFS (which feeds the panels, orders and guild sync).
addon.CLASS_PROFS = {
    ["Poisons"] = "ROGUE",
}

-- The highest skill a profession reaches on this client: 375 on TBC
-- Anniversary, 300 on WoW: Forever (Source.SKILL_CAP). The fallback for a
-- profession whose max is missing.
function addon:SkillCap()
    local S = self.Source
    return S and S.SKILL_CAP or 375
end

-- WoW: Forever's Comprehension is a spellbook skill with no profession
-- window, so PB no longer lists it. 2.0.0 saved it for mages: drop it from
-- every saved character.
function addon:DropComprehension(db)
    for _, char in pairs(db and db.characters or {}) do
        if type(char) == "table" and type(char.professions) == "table" then
            char.professions.Comprehension = nil
        end
    end
end

-- Can a character of classFile have this profession? classFile nil means the
-- logged-in character. Every profession not in CLASS_PROFS is open to all.
function addon:ProfessionForClass(profName, classFile)
    local need = self.CLASS_PROFS[profName]
    if not need then return true end
    classFile = classFile or select(2, UnitClass("player"))
    return classFile == need
end

----------------------------------------------------------------------
-- Canonical character key
-- A character is "Name-Realm" everywhere in the addon, with the realm
-- normalized the way the game normalizes it in comm sender strings:
-- spaces, hyphens and apostrophes removed, so "Old Blanchy" becomes
-- "OldBlanchy". On a single-word realm every helper here is a no-op.
----------------------------------------------------------------------

-- Realm as it appears in a canonical key. The parens keep gsub's second
-- return (the substitution count) away from the caller.
function addon:NormRealm(realm)
    return ((realm or ""):gsub("[%s%-']", ""))
end

-- A typed "Name-Realm": spaces around the hyphen dropped ("Bob - Realm"
-- was refused as not a name, m4ru 2026-10-13), the ends trimmed.
function addon:CleanNameInput(text)
    if type(text) ~= "string" then return text end
    return (strtrim(text):gsub("%s*%-%s*", "-"))
end

-- A typed realm in the spelling the game uses: matched, ignoring case,
-- against our realm, our connected realms and the realms PB already knows
-- (characters, contacts). "spheal-dreamscythe" otherwise keyed
-- "Spheal-dreamscythe", which never matches the game's "Dreamscythe".
-- Unknown realms keep the typed spelling.
function addon:CanonicalRealm(realm)
    local want = addon:NormRealm(realm)
    local low = want:lower()
    local function try(r)
        if type(r) == "string" and r ~= "" then
            local n = addon:NormRealm(r)
            if n:lower() == low then return n end
        end
    end
    local hit = try(GetRealmName())
    if hit then return hit end
    local getRealms = GetAutoCompleteRealms or (C_AutoComplete and C_AutoComplete.GetAutoCompleteRealms)
    if getRealms then
        local ok, list = pcall(getRealms)
        if ok and type(list) == "table" then
            for _, r in ipairs(list) do
                hit = try(r)
                if hit then return hit end
            end
        end
    end
    local db = addon.db
    for _, tbl in ipairs({ db and db.characters, db and db.contacts }) do
        for key in pairs(tbl or {}) do
            hit = try(type(key) == "string" and key:match("%-(.+)$"))
            if hit then return hit end
        end
    end
    return want
end

-- "Name" -> "Name-<our realm>"; "Name-Any Realm" -> "Name-AnyRealm".
-- Anything that is not a string returns nil.
-- On WoW: Forever (Source.REALM_TOKEN) the realm half is that one fixed
-- token whatever the key carried: names there are unique across realms
-- and arrive with no realm, so filling in OUR realm named a player on a
-- connected realm differently from how their own PB names itself (m4ru's
-- two-client session, 2026-09-30: every order to a friend on Classic
-- Beta PvP 2 was refused).
function addon:NormKey(key)
    if type(key) ~= "string" then return nil end
    local name, realm = key:match("^([^-]+)%-?(.*)$")
    if not name then return nil end
    local token = addon.Source and addon.Source.REALM_TOKEN
    if token then return name .. "-" .. token end
    if realm == "" then realm = GetRealmName() end
    return name .. "-" .. addon:NormRealm(realm)
end

-- WoW: Forever characters have a surname, and everyone else knows them as
-- "First Surname": the guild roster, addon message senders and
-- GetUnitName(unit, true). UnitName("player") gives the first name only,
-- and UnitFullName("player") hands the surname back where the realm used
-- to be (m4ru's client 2026-09-28; GuildOS, WoWForeverRace and CraftBoard
-- found the same on build 1.60.1.70009). So there our own name is the two
-- joined with a space (Source.FULL_NAMES). Elsewhere it is UnitName, as
-- before.
function addon:PlayerName()
    if addon.Source and addon.Source.FULL_NAMES and UnitFullName then
        local first, surname = UnitFullName("player")
        if type(issecretvalue) == "function" and issecretvalue(surname) then surname = nil end
        if type(first) == "string" and first ~= "" and type(surname) == "string" and surname ~= "" then
            return first .. " " .. surname
        end
    end
    return UnitName("player")
end

-- How a character name is typed, for usage lines and errors.
function addon:NameHint()
    if addon.Source and addon.Source.FULL_NAMES then return "First Surname" end
    return "PlayerName-Realm"
end

-- Shorthand for the player's canonical key, used everywhere.
function addon:PlayerKey()
    local token = addon.Source and addon.Source.REALM_TOKEN
    return addon:PlayerName() .. "-" .. (token or addon:NormRealm(GetRealmName()))
end

-- Display half of a key. Non-strings pass straight through so callers keep
-- whatever fallback they already have.
function addon:ShortName(key)
    if type(key) ~= "string" then return key end
    return key:match("^([^-]+)") or key
end

-- Do two keys name the same character? nil matches nothing, not even nil.
function addon:SameKey(a, b)
    local ka = addon:NormKey(a)
    return ka ~= nil and ka == addon:NormKey(b)
end

-- Favorites: a personal, account-wide, LOCAL-ONLY pin on a contact or guildmate
-- (never synced, so no comm). Keyed by the canonical NormKey, so one pin covers a
-- friend and the guildmate who are the same character and it survives a realm
-- respelling. The table is created lazily, so it needs no db-defaults change.
function addon:FavoriteContacts()
    self.db = self.db or {}
    self.db.favorites = self.db.favorites or {}
    self.db.favorites.contacts = self.db.favorites.contacts or {}
    return self.db.favorites.contacts
end

-- May this character's data be shown here? Your current character always,
-- one whose faction PB does not know yet (a contact never synced), and one
-- of your own faction. An opposite-faction alt follows "Show opposite
-- faction alts", an opposite-faction friend or guildmate "Show opposite
-- faction friends": neither can trade, mail or craft for you.
function addon:ShowsFaction(charData, key)
    if key and addon:SameKey(key, addon:PlayerKey()) then return true end
    local faction = type(charData) == "table" and charData.faction
    if not faction or faction == UnitFactionGroup("player") then return true end
    local s = (addon.db and addon.db.settings) or {}
    if charData.isRemote then return s.showCrossFactionFriends == true end
    return s.showCrossFactionAlts == true
end

-- Colorblind markers (Settings, "Colorblind markers"): text beside the
-- colors that carry meaning on their own. "auto" follows the game's
-- Colorblind Mode check box (CVar colorblindMode, Settings > Accessibility
-- on both games), "on" shows them always, "off" never. Read on every draw,
-- so a change to the game's check box shows at the next list refresh.
function addon:ColorblindMarkers()
    local s = self.db and self.db.settings
    local mode = (s and s.colorblindMarkers) or "auto"
    if mode == "on" then return true end
    if mode == "off" then return false end
    if C_CVar and C_CVar.GetCVarBool then
        return C_CVar.GetCVarBool("colorblindMode") and true or false
    end
    if GetCVarBool then return GetCVarBool("colorblindMode") and true or false end
    return false
end

-- Blizzard's own colorblind difficulty prefixes (TradeSkillTypePrefix in
-- its Wrath and Mists trade skill windows). Grey gets none.
addon.DIFF_MARKERS = { optimal = "[+++] ", medium = "[++] ", easy = "[+] " }

-- The marker that goes before a recipe name for a difficulty tier, or "".
function addon:DiffMarker(diff)
    if not diff or not self:ColorblindMarkers() then return "" end
    return self.DIFF_MARKERS[diff] or ""
end

function addon:IsFavorite(key)
    key = self:NormKey(key)
    return key ~= nil and self:FavoriteContacts()[key] == true
end

function addon:SetFavorite(key, on)
    key = self:NormKey(key)
    if not key then return end
    self:FavoriteContacts()[key] = on and true or nil
end

function addon:ToggleFavorite(key)
    self:SetFavorite(key, not self:IsFavorite(key))
    return self:IsFavorite(key)
end

-- Item favorites: pinned crafting-order item NAMES. The order composer is a free
-- text field, so these key by a normalized (trimmed, lower-cased) name and store
-- the display spelling as the value. Account-wide and LOCAL only, like contacts.
local function normFavItem(name)
    if type(name) ~= "string" then return nil end
    name = name:gsub("^%s+", ""):gsub("%s+$", "")
    if name == "" then return nil end
    return name:lower(), name
end

function addon:FavoriteItems()
    self.db = self.db or {}
    self.db.favorites = self.db.favorites or {}
    self.db.favorites.items = self.db.favorites.items or {}
    return self.db.favorites.items
end

function addon:IsFavoriteItem(name)
    local k = normFavItem(name)
    return k ~= nil and self:FavoriteItems()[k] ~= nil
end

function addon:SetFavoriteItem(name, on)
    local k, display = normFavItem(name)
    if not k then return end
    self:FavoriteItems()[k] = on and display or nil
end

function addon:ToggleFavoriteItem(name)
    self:SetFavoriteItem(name, not self:IsFavoriteItem(name))
    return self:IsFavoriteItem(name)
end

-- Pinned item display names, sorted case-insensitively (for the composer picker).
function addon:FavoriteItemList()
    local out = {}
    for _, display in pairs(self:FavoriteItems()) do out[#out + 1] = display end
    table.sort(out, function(a, b) return a:lower() < b:lower() end)
    return out
end

-- Recipe favorites (2.2.9, Hircus): a star on a recipe, account wide and
-- LOCAL only, like contacts. Keyed by the recipe's spell ID; a recipe with
-- no spell ID keys by "profession|name" instead. Either key counts, so a
-- recipe starred where PB had no spell ID stays starred where it has one.
function addon:FavoriteRecipes()
    self.db = self.db or {}
    self.db.favorites = self.db.favorites or {}
    self.db.favorites.recipes = self.db.favorites.recipes or {}
    return self.db.favorites.recipes
end

local function favRecipeNameKey(prof, name)
    if type(prof) ~= "string" or type(name) ~= "string" or name == "" then return nil end
    return prof .. "|" .. name
end

function addon:IsFavoriteRecipe(spellID, prof, name)
    local favs = self:FavoriteRecipes()
    if type(spellID) == "number" and favs[spellID] then return true end
    local nk = favRecipeNameKey(prof, name)
    return nk ~= nil and favs[nk] == true
end

function addon:SetFavoriteRecipe(spellID, prof, name, on)
    local favs = self:FavoriteRecipes()
    local nk = favRecipeNameKey(prof, name)
    local id = type(spellID) == "number" and spellID or nil
    if on then
        if id then favs[id] = true elseif nk then favs[nk] = true end
    else
        if id then favs[id] = nil end
        if nk then favs[nk] = nil end
    end
end

function addon:ToggleFavoriteRecipe(spellID, prof, name)
    self:SetFavoriteRecipe(spellID, prof, name, not self:IsFavoriteRecipe(spellID, prof, name))
    return self:IsFavoriteRecipe(spellID, prof, name)
end

-- Relationship of an order's counterparty, derived live (no storage) so a mixed
-- orders list reads at a glance: a saved contact is "friend"; a guildmate who is
-- not a contact is "guild" (a contact who is also a guildmate reads as friend);
-- self, the open board, or a past/unknown character is nil.
function addon:OrderRelation(counterpartyKey)
    if not counterpartyKey or self:SameKey(counterpartyKey, self:PlayerKey()) then return nil end
    local ckey = self:NormKey(counterpartyKey) or counterpartyKey
    if self.db and self.db.contacts and self.db.contacts[ckey] ~= nil then return "friend" end
    if self.Comm and self.Comm.IsGuildMember and self.Comm:IsGuildMember(counterpartyKey) then return "guild" end
    return nil
end

-- Origin of an order, for the source badge: "board" if it was posted to the
-- guild board (the requester's copy carries origin; the crafter's copy carries
-- the fromClaim flag the ORDER_NEW handoff already sends), else "direct". nil
-- only for a non-order.
function addon:OrderOrigin(order)
    if type(order) ~= "table" then return nil end
    if order.origin == "board" or order.fromClaim then return "board" end
    return "direct"
end

----------------------------------------------------------------------
-- Recipe source faction visibility (Increment 3 rules, data layer).
-- A recipe carries sources[] of { method, faction, detail }, each tagged
-- Alliance / Horde / Both. These live here rather than in the UI file so the
-- recipe browser, the "Used in" tooltip and the harness all read one rule.
----------------------------------------------------------------------

-- Normalize a recipe to a sources[] array, folding in the legacy single
-- source/sourceDetail fields for any un-migrated data. nil = no source data.
function addon:RecipeSources(recipe)
    if type(recipe) ~= "table" then return nil end
    if type(recipe.sources) == "table" and #recipe.sources > 0 then
        return recipe.sources
    elseif recipe.source then
        return { { method = recipe.source, faction = "Both", detail = recipe.sourceDetail } }
    end
    return nil
end

-- The subset of a recipe's sources usable by `faction`. nil means the recipe
-- has no source data at all; an EMPTY table means it has sources but every one
-- of them belongs to the other faction. An untagged source counts as Both.
function addon:VisibleSources(recipe, faction)
    local all = self:RecipeSources(recipe)
    if not all then return nil end
    local out = {}
    for _, s in ipairs(all) do
        if s.faction == nil or s.faction == "Both" or s.faction == faction then
            out[#out + 1] = s
        end
    end
    return out
end

-- Can only the OTHER faction obtain this recipe? False when the recipe has no
-- source data: an unknown source is not an opposite-faction source, and hiding
-- on missing data would silently drop recipes.
function addon:IsOppositeFactionOnly(recipe, faction)
    local vis = self:VisibleSources(recipe, faction)
    return vis ~= nil and #vis == 0
end

----------------------------------------------------------------------
-- Schema 2 migration: canonical character keys
-- Keys used to be stored with the realm spelled exactly as GetRealmName()
-- returns it, while trust comparisons normalized it, so on a multi-word
-- realm one character could sit under two spellings and match neither.
-- Schema 2 stores the normalized spelling everywhere. Order IDs are opaque
-- and are never rewritten: the counterparty still holds the original.
----------------------------------------------------------------------

-- How recently a record was touched, for collapse tie-breaks.
local function recordStamp(rec)
    if type(rec) ~= "table" then return 0 end
    local best = tonumber(rec.lastSync) or 0
    local seen = tonumber(rec.lastSeen) or 0
    local scan = tonumber(rec.lastScan) or 0
    if seen > best then best = seen end
    if scan > best then best = scan end
    return best
end

-- When two old keys collapse onto one canonical key: a real local character
-- always beats a synced copy of itself, otherwise the newest record wins.
local function preferRecord(candidate, incumbent)
    if type(incumbent) ~= "table" then return true end
    if type(candidate) ~= "table" then return false end
    local newLocal, oldLocal = not candidate.isRemote, not incumbent.isRemote
    if newLocal ~= oldLocal then return newLocal end
    return recordStamp(candidate) > recordStamp(incumbent)
end

-- Re-key a character-keyed table in place. Collect first, then write: Lua
-- leaves pairs() undefined if you add a key during the traversal.
local function rekeyByCharacter(tbl)
    if type(tbl) ~= "table" then return end
    local moves
    for oldKey, rec in pairs(tbl) do
        local newKey = addon:NormKey(oldKey)
        if newKey and newKey ~= oldKey then
            moves = moves or {}
            table.insert(moves, { old = oldKey, new = newKey, rec = rec })
        end
    end
    if not moves then return end
    for _, m in ipairs(moves) do
        tbl[m.old] = nil
    end
    for _, m in ipairs(moves) do
        if preferRecord(m.rec, tbl[m.new]) then
            tbl[m.new] = m.rec
        end
    end
end

-- Character-key fields on an order, a board post, or an outbox order copy.
-- A field the shape does not carry stays nil.
local function rekeyOrderFields(o)
    if type(o) ~= "table" then return end
    o.requester  = addon:NormKey(o.requester) or o.requester
    o.crafter    = addon:NormKey(o.crafter) or o.crafter
    o.lastSentBy = addon:NormKey(o.lastSentBy) or o.lastSentBy
end

local function migrateToSchema2(db)
    rekeyByCharacter(db.characters)
    rekeyByCharacter(db.contacts)

    -- The guild echo bug could file our own character as a remote record.
    -- Re-keying already collapsed it onto our key and kept the local copy;
    -- if the phantom is all that survived, it is still our data, so drop the
    -- remote marks rather than the character.
    local myRec = db.characters and db.characters[addon:PlayerKey()]
    if type(myRec) == "table" and myRec.isRemote then
        myRec.isRemote = nil
        myRec.lastSync = nil
    end

    for _, o in pairs(db.orders or {}) do
        rekeyOrderFields(o)
    end
    -- db.orderBoard is keyed by order ID, not by character key, so only the
    -- fields inside each post move.
    for _, post in pairs(db.orderBoard or {}) do
        rekeyOrderFields(post)
    end
    for _, entry in pairs(db.orderOutbox or {}) do
        if type(entry) == "table" then
            entry.target = addon:NormKey(entry.target) or entry.target
            if type(entry.data) == "table" then
                rekeyOrderFields(entry.data.order)
            end
        end
    end
end

----------------------------------------------------------------------
-- WoW: Forever: saved keys lose their realm (Source.REALM_TOKEN). Every
-- character, contact, favorite, order and board name, outbox target,
-- knowledge sighting and shared-knowledge peer is re-keyed through NormKey,
-- which there puts the fixed token in the realm half. Two keys that become
-- one merge: a local character beats a synced copy, otherwise the newest
-- wins (as in schema 2); contacts keep trust and auto-sync if either had
-- them; shared knowledge keeps the newest. Order and post ids keep their
-- text (they compare through NormKey). Before anything moves, the tables
-- are copied to db.realmKeyBackup, kept until the player clears it
-- (/pb realmkeys). Nothing to move means no backup and no message.
----------------------------------------------------------------------
local REALM_KEY_TABLES = { "characters", "contacts", "favorites", "orders", "orderBoard",
                           "orderOutbox", "knowledge", "knowledgeShared" }

local function deepCopy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = deepCopy(x) end
    return t
end

-- Re-key a plain key -> value table; merge(new, old) picks what stays
-- when two keys land on one. "*" (knowledge seenBy: everyone) is no key.
local function rekeyWith(tbl, merge)
    if type(tbl) ~= "table" then return 0 end
    local moves = {}
    for oldKey, v in pairs(tbl) do
        local newKey = oldKey ~= "*" and addon:NormKey(oldKey)
        if newKey and newKey ~= oldKey then moves[#moves + 1] = { old = oldKey, new = newKey, v = v } end
    end
    for _, m in ipairs(moves) do tbl[m.old] = nil end
    for _, m in ipairs(moves) do tbl[m.new] = merge(m.v, tbl[m.new]) end
    return #moves
end

local function mergeContact(a, b)
    if type(b) ~= "table" then return a end
    if type(a) ~= "table" then return b end
    local keep, other = a, b
    if (tonumber(b.lastSync) or 0) > (tonumber(a.lastSync) or 0) then keep, other = b, a end
    keep.trusted = (a.trusted or b.trusted) or nil
    keep.autoSync = (a.autoSync or b.autoSync) and true or false
    for k, v in pairs(other) do if keep[k] == nil then keep[k] = v end end
    return keep
end

local function mergeShared(a, b)
    if type(b) ~= "table" then return a end
    if type(a) ~= "table" then return b end
    return ((tonumber(a.at) or 0) >= (tonumber(b.at) or 0)) and a or b
end

-- How many saved names would change, without changing any.
local function countRealmKeys(db)
    local n = 0
    local function keys(tbl)
        for k in pairs(type(tbl) == "table" and tbl or {}) do
            if type(k) == "string" and addon:NormKey(k) ~= k then n = n + 1 end
        end
    end
    local function field(v) if type(v) == "string" and addon:NormKey(v) ~= v then n = n + 1 end end
    local function orderFields(o)
        if type(o) ~= "table" then return end
        field(o.requester); field(o.crafter); field(o.lastSentBy)
    end
    keys(db.characters); keys(db.contacts); keys(db.knowledgeShared)
    keys(type(db.favorites) == "table" and db.favorites.contacts)
    for _, o in pairs(db.orders or {}) do orderFields(o) end
    for _, p in pairs(db.orderBoard or {}) do orderFields(p) end
    for _, e in pairs(db.orderOutbox or {}) do
        if type(e) == "table" then
            field(e.target)
            if type(e.data) == "table" then orderFields(e.data.order) end
        end
    end
    for _, e in pairs(db.knowledge or {}) do
        if type(e) == "table" and type(e.seenBy) == "table" then
            for k in pairs(e.seenBy) do if k ~= "*" and addon:NormKey(k) ~= k then n = n + 1 end end
        end
    end
    return n
end

function addon:MigrateForeverRealms()
    local db = ProfBuddyDB
    if not (db and addon.Source and addon.Source.REALM_TOKEN) then return end
    if db.realmKeysRestored then return end      -- the player put the old names back
    local changes = countRealmKeys(db)
    if changes == 0 then return end
    if not db.realmKeyBackup then
        local backup = { at = time() }
        for _, name in ipairs(REALM_KEY_TABLES) do backup[name] = deepCopy(db[name]) end
        db.realmKeyBackup = backup
    end
    local before = 0
    for _ in pairs(db.characters or {}) do before = before + 1 end
    for _ in pairs(db.contacts or {}) do before = before + 1 end
    rekeyByCharacter(db.characters)
    rekeyWith(db.contacts, mergeContact)
    rekeyWith(db.knowledgeShared, mergeShared)
    if type(db.favorites) == "table" then
        rekeyWith(db.favorites.contacts, function(a, b) return a or b end)
    end
    for _, o in pairs(db.orders or {}) do rekeyOrderFields(o) end
    for _, p in pairs(db.orderBoard or {}) do rekeyOrderFields(p) end
    for _, e in pairs(db.orderOutbox or {}) do
        if type(e) == "table" then
            e.target = addon:NormKey(e.target) or e.target
            if type(e.data) == "table" then rekeyOrderFields(e.data.order) end
        end
    end
    for _, e in pairs(db.knowledge or {}) do
        if type(e) == "table" and type(e.seenBy) == "table" then
            rekeyWith(e.seenBy, function(a, b) return a or b end)
        end
    end
    local after = 0
    for _ in pairs(db.characters or {}) do after = after + 1 end
    for _ in pairs(db.contacts or {}) do after = after + 1 end
    print(string.format("|cff00ccffProfessionBuddy:|r WoW: Forever player names no longer carry a realm: "
        .. "%d saved name%s updated, %d duplicate%s merged. The old data is backed up: "
        .. "/pb realmkeys to restore or clear it.",
        changes, changes == 1 and "" or "s", before - after, (before - after) == 1 and "" or "s"))
end

-- /pb realmkeys [restore|clear]
function addon:RealmKeysCommand(sub)
    local db = ProfBuddyDB
    local backup = db and db.realmKeyBackup
    if sub == "restore" then
        if not backup then print("|cff00ccffProfessionBuddy:|r No realm-name backup to restore."); return end
        for _, name in ipairs(REALM_KEY_TABLES) do db[name] = backup[name] end
        db.realmKeyBackup = nil
        db.realmKeysRestored = true
        print("|cff00ccffProfessionBuddy:|r The saved data from before the realm-name change is back. "
            .. "This build still names Forever players without a realm, so go back to the previous build. "
            .. "/reload to finish.")
    elseif sub == "clear" then
        if not backup then print("|cff00ccffProfessionBuddy:|r No realm-name backup to clear."); return end
        db.realmKeyBackup = nil
        print("|cff00ccffProfessionBuddy:|r Realm-name backup deleted.")
    elseif backup then
        print("|cff00ccffProfessionBuddy:|r A backup of your saved data from before the realm-name change is kept "
            .. "(" .. date("%Y-%m-%d %H:%M", backup.at or 0) .. "). "
            .. "/pb realmkeys clear deletes it; /pb realmkeys restore puts it back.")
    else
        print("|cff00ccffProfessionBuddy:|r No realm-name backup is kept.")
    end
end

----------------------------------------------------------------------
-- WoW: Forever: move this character's own records from its first-name key
-- ("Maru-Realm", what PB used before it knew about surnames) to its full
-- key ("Maru Hunt-Realm"). Only the logged-in character, whose two keys we
-- know for certain, so another player who shares the first name is never
-- touched; each alt moves when it logs in. Runs at load and again at login
-- (the surname may not be readable yet at load), and does nothing once the
-- old key is gone.
----------------------------------------------------------------------
function addon:MigrateToFullName()
    local db = ProfBuddyDB
    if not (db and addon.Source and addon.Source.FULL_NAMES) then return end
    local newKey = addon:PlayerKey()
    local oldKey = addon:NormKey(UnitName("player"))
    if not (newKey and oldKey) or newKey == oldKey then return end

    local chars = db.characters
    local old = chars and chars[oldKey]
    if type(old) == "table" and not old.isRemote then
        chars[oldKey] = nil
        local new = chars[newKey]
        -- A record made under the new key this very load has no professions
        -- yet; the old one holds the character's data.
        if type(new) ~= "table" or next(new.professions or {}) == nil then
            chars[newKey] = old
        end
    end
    local function move(o)
        if type(o) ~= "table" then return end
        if o.requester == oldKey then o.requester = newKey end
        if o.crafter == oldKey then o.crafter = newKey end
        if o.lastSentBy == oldKey then o.lastSentBy = newKey end
    end
    for _, o in pairs(db.orders or {}) do move(o) end
    for _, post in pairs(db.orderBoard or {}) do move(post) end
    for _, entry in pairs(db.orderOutbox or {}) do
        if type(entry) == "table" and type(entry.data) == "table" then move(entry.data.order) end
    end
    for _, e in pairs(db.knowledge or {}) do
        if type(e) == "table" and type(e.seenBy) == "table" and e.seenBy[oldKey] then
            e.seenBy[oldKey] = nil
            e.seenBy[newKey] = true
        end
    end
end

----------------------------------------------------------------------
-- Event frame
----------------------------------------------------------------------
local frame = CreateFrame("Frame", "ProfBuddyEventFrame")
local handlers = {}

function addon:RegisterEvent(event, fn)
    handlers[event] = handlers[event] or {}
    table.insert(handlers[event], fn)
    frame:RegisterEvent(event)
end

frame:SetScript("OnEvent", function(self, event, ...)
    if handlers[event] then
        for _, fn in ipairs(handlers[event]) do
            fn(event, ...)
        end
    end
end)

----------------------------------------------------------------------
-- Lifecycle
----------------------------------------------------------------------
-- 2.2.7 test builds had Message on screen and Pop-up box as two boxes;
-- they overlapped, so now one On screen choice. Both ticked keeps the pop-up.
function addon:MigrateAlertOnScreen(st)
    if st.cooldownAlertOnScreen == nil and (st.cooldownAlertPopup ~= nil or st.cooldownAlertScreen ~= nil) then
        st.cooldownAlertOnScreen = st.cooldownAlertPopup and "popup" or (st.cooldownAlertScreen and "message") or "none"
    end
    st.cooldownAlertScreen, st.cooldownAlertPopup = nil, nil
end

addon:RegisterEvent("ADDON_LOADED", function(_, loadedName)
    if loadedName ~= "ProfessionBuddy" then return end

    -- WoW: Forever (interface 16xxx) loads ProfessionBuddy_Forever.toc.
    -- Retail loads ProfessionBuddy_Mainline.toc, a byte-identical copy, but
    -- is not supported: say so once, then stop before any module starts.
    local tocVersion = GetBuildInfo and select(4, GetBuildInfo())
    if WOW_PROJECT_ID and WOW_PROJECT_MAINLINE and WOW_PROJECT_ID == WOW_PROJECT_MAINLINE
       and tocVersion and (tocVersion < 16000 or tocVersion >= 17000) then
        frame:UnregisterAllEvents()
        print("|cff00ccffProfessionBuddy|r does not support this game client.")
        return
    end

    -- Init saved variables
    ProfBuddyDB = ProfBuddyDB or {}
    ProfBuddyDB.characters = ProfBuddyDB.characters or {}
    ProfBuddyDB.contacts = ProfBuddyDB.contacts or {}
    ProfBuddyDB.orders = ProfBuddyDB.orders or {}
    ProfBuddyDB.orderBoard = ProfBuddyDB.orderBoard or {}  -- open orders posted by guildmates
    ProfBuddyDB.skillReqOverrides = ProfBuddyDB.skillReqOverrides or {}
    if ProfBuddyDB.orderSeq == nil then ProfBuddyDB.orderSeq = 0 end
    ProfBuddyDB.schemaVersion = tonumber(ProfBuddyDB.schemaVersion) or 1
    ProfBuddyDB.settings = ProfBuddyDB.settings or {
        tooltipShowUsedIn   = true,
        tooltipShowSkillRange = true,  -- colored skill-up range on each "Used in" line
        gatherSkillTooltip  = true,  -- required skin/mine/herb skill on mob + node tooltips
        gatherShowUnlearned = true,  -- show gather info for professions you have not learned
        gatherYieldTooltip  = true,  -- "Yields: Leather/Scale" line on skinnable mob tooltips
        gatherLootUnlearned = false, -- that loot (and node loot) for professions you have not learned
        campBenefitTooltip  = true,  -- WoW: Forever: a placed camp item's benefit on its tooltip
        skipVendorReagents  = false, -- Can make leaves out vendor-sold materials (the profession window's checkbox)
        showPriceTotals     = false, -- the detail panel's Show totals: the price line for every craft
        skillReqNotify      = false, -- dev-only: chat alert when a trainer learn-level correction is found
        tooltipMaxOwn       = 16,   -- 16 = "All" (uncapped)
        tooltipMaxAlt       = 16,   -- 16 = "All" (uncapped)
        tooltipMaxOther     = 5,
        tooltipMaxHeldBy    = 8,    -- "Held by" lines on item tooltips; 21 = "All"
        tooltipShowDisenchant = true, -- "Disenchants into" on item tooltips (Data/Disenchant.lua)
        trainerShowRanges   = true, -- skill-up ranges on a profession trainer's recipes (UI/Trainer.lua)
        showPrices          = true, -- Prices.lua: craft cost, sale price and profit
        priceAuctionator    = true, -- read Auctionator's prices when it is installed
        priceTSM            = true, -- read TSM's prices when it is installed
        priceTSMSource      = "DBMarket", -- the TSM price source
        priceStaleDays      = 7,    -- prices older than this show gray
        priceIntermediates  = "both", -- a material you craft: "both" (buy and craft) | "cheaper"
        priceVendorSell     = true, -- show the vendor's sale price beside the auction price
        priceBetterSale     = false, -- only the better of the two (auction less 5%, vendor)
        priceROIGray        = 1000, -- ROI shows gray when one craft's profit is under this, in copper; 0 = never (2.2.10)
        priceListShows      = "none", -- the recipe list's column: "none" | "profit" | "cost" (2.2.6)
        priceHideLoss       = false, -- hide recipes that lose money
        cooldownStaleDays   = 3,    -- friends' and guildmates' cooldowns synced longer ago show gray (2.2.6)
        -- 2.2.7: cooldown-ready alerts (UI/CooldownsPanel.lua): for whom
        -- ("off" | "alts" | "favs" | "all"), how, and the login summary
        cooldownAlertFor    = "alts",
        cooldownAlertChat   = true,
        cooldownAlertSound  = false,
        cooldownAlertOnScreen = "none", -- "none" | "message" | "popup": one only, both sit top center
        cooldownAlertSummary = true,
        showAltInDetail     = true,
        showAltInTooltips   = true,
        showCrossFactionAlts = false,
        showCrossFactionFriends = false,
        hideOppositeFactionRecipes = true, -- hide recipes only the other faction can obtain
        replaceTradeSkill   = true,
        openBesideBlizzard  = false, -- Replace off: also open PB's window beside Blizzard's
        rememberWindowState = true,
        keepOnTop           = false, -- PB's windows above most others (2.2.5, Kluga)
        showAllProfessions  = false,
        showItemInfo        = true,  -- the recipe panel's Item info box (2.2.0, #12)
        craftBarCast        = true,  -- the craft strip's current cast bar (2.2.0)
        craftBarBatch       = true,  -- the craft strip's whole batch bar, with time left (2.2.0)
        includeAltsInCalc   = true,
        showRemoteInDetail  = true,
        showRemoteInTooltips = true,
        includeRemoteInCalc = false,
        orderChatMessages   = true,
        orderSoundOnRequest = false,
        boardAlert          = "known", -- new guild board posts: "known" | "alts" | "any" | "off"
        minimapIcon         = { hide = false }, -- LibDBIcon's table: hide, minimapPos
        shareData           = true,  -- master switch for AceComm data sharing
        orderHistoryLimit   = 50,    -- keep the most recent N terminal orders per character (hard-pruned)
        orderHistorySortOldest = false, -- History sort: false = newest-closed first
        orderExpiryDays     = 14,    -- auto-expire pending orders older than N days (0 = off)
        autoAddParty        = false, -- add party members as contacts automatically
        bnetAutoAdd         = false, -- BattleNet.lua: add picked Battle.net friends as contacts
        bnetTrust           = false, -- ...and trust them
        colorblindMarkers   = "auto", -- "auto" (follow the game's Colorblind Mode) | "on" | "off"
        windowStyle         = "modern", -- UI/Theme.lua: "modern" | "classic" | "game" (Match the game); applies after /reload
        -- the drag-to-scale grip (UI/Main.lua), 0.75-1.5: one size for the
        -- profession window and the main window (TEST-c7)
        professionWindowScale = 1,
    }
    -- Migrate old single-slider setting
    if ProfBuddyDB.settings.tooltipMaxRecipes then
        ProfBuddyDB.settings.tooltipMaxOwn   = 16
        ProfBuddyDB.settings.tooltipMaxOther = ProfBuddyDB.settings.tooltipMaxRecipes
        ProfBuddyDB.settings.tooltipMaxRecipes = nil
    end
    -- Migrate showAltInventory -> showAltInDetail
    if ProfBuddyDB.settings.showAltInventory ~= nil then
        ProfBuddyDB.settings.showAltInDetail = ProfBuddyDB.settings.showAltInventory
        ProfBuddyDB.settings.showAltInventory = nil
    end
    -- Ensure new keys exist for pre-existing SavedVariables
    if ProfBuddyDB.settings.showAltInDetail == nil then
        ProfBuddyDB.settings.showAltInDetail = true
    end
    if ProfBuddyDB.settings.showAltInTooltips == nil then
        ProfBuddyDB.settings.showAltInTooltips = true
    end
    if ProfBuddyDB.settings.tooltipShowSkillRange == nil then
        ProfBuddyDB.settings.tooltipShowSkillRange = true
    end
    if ProfBuddyDB.settings.gatherSkillTooltip == nil then
        ProfBuddyDB.settings.gatherSkillTooltip = true
    end
    if ProfBuddyDB.settings.gatherShowUnlearned == nil then
        ProfBuddyDB.settings.gatherShowUnlearned = true
    end
    if ProfBuddyDB.settings.campBenefitTooltip == nil then
        ProfBuddyDB.settings.campBenefitTooltip = true
    end
    if ProfBuddyDB.settings.gatherYieldTooltip == nil then
        ProfBuddyDB.settings.gatherYieldTooltip = true
    end
    if ProfBuddyDB.settings.hideOppositeFactionRecipes == nil then
        ProfBuddyDB.settings.hideOppositeFactionRecipes = true
    end
    if ProfBuddyDB.settings.tooltipMaxAlt == nil then
        ProfBuddyDB.settings.tooltipMaxAlt = 16
    end
    if ProfBuddyDB.settings.tooltipMaxOwn == nil then
        ProfBuddyDB.settings.tooltipMaxOwn = 16
    end
    if ProfBuddyDB.settings.tooltipMaxHeldBy == nil then ProfBuddyDB.settings.tooltipMaxHeldBy = 8 end
    if ProfBuddyDB.settings.tooltipMaxOther == nil then
        ProfBuddyDB.settings.tooltipMaxOther = 5
    end
    if ProfBuddyDB.settings.showAllProfessions == nil then
        ProfBuddyDB.settings.showAllProfessions = false
    end
    if ProfBuddyDB.settings.showItemInfo == nil then
        ProfBuddyDB.settings.showItemInfo = true
    end
    if ProfBuddyDB.settings.craftBarCast == nil then
        ProfBuddyDB.settings.craftBarCast = true
    end
    if ProfBuddyDB.settings.craftBarBatch == nil then
        ProfBuddyDB.settings.craftBarBatch = true
    end
    if ProfBuddyDB.settings.orderHistoryLimit == nil then
        ProfBuddyDB.settings.orderHistoryLimit = 50
    end
    if ProfBuddyDB.settings.orderHistorySortOldest == nil then
        ProfBuddyDB.settings.orderHistorySortOldest = false
    end
    if ProfBuddyDB.settings.orderExpiryDays == nil then
        ProfBuddyDB.settings.orderExpiryDays = 14
    end
    if ProfBuddyDB.settings.includeAltsInCalc == nil then
        ProfBuddyDB.settings.includeAltsInCalc = true
    end
    if ProfBuddyDB.settings.showRemoteInDetail == nil then
        ProfBuddyDB.settings.showRemoteInDetail = true
    end
    if ProfBuddyDB.settings.showRemoteInTooltips == nil then
        ProfBuddyDB.settings.showRemoteInTooltips = true
    end
    if ProfBuddyDB.settings.includeRemoteInCalc == nil then
        ProfBuddyDB.settings.includeRemoteInCalc = false
    end
    if ProfBuddyDB.settings.orderChatMessages == nil then
        ProfBuddyDB.settings.orderChatMessages = true
    end
    if ProfBuddyDB.settings.orderSoundOnRequest == nil then
        ProfBuddyDB.settings.orderSoundOnRequest = false
    end
    if ProfBuddyDB.settings.boardAlert == nil then
        ProfBuddyDB.settings.boardAlert = "known"
    end
    if ProfBuddyDB.settings.shareData == nil then
        ProfBuddyDB.settings.shareData = true
    end
    if ProfBuddyDB.settings.autoAddParty == nil then
        ProfBuddyDB.settings.autoAddParty = false
    end
    if ProfBuddyDB.settings.bnetAutoAdd == nil then ProfBuddyDB.settings.bnetAutoAdd = false end
    if ProfBuddyDB.settings.bnetTrust == nil then ProfBuddyDB.settings.bnetTrust = false end
    if ProfBuddyDB.settings.colorblindMarkers == nil then ProfBuddyDB.settings.colorblindMarkers = "auto" end
    if ProfBuddyDB.settings.windowStyle == nil then ProfBuddyDB.settings.windowStyle = "modern" end
    if ProfBuddyDB.settings.replaceTradeSkill == nil then ProfBuddyDB.settings.replaceTradeSkill = true end
    if ProfBuddyDB.settings.tooltipShowDisenchant == nil then ProfBuddyDB.settings.tooltipShowDisenchant = true end
    if ProfBuddyDB.settings.trainerShowRanges == nil then ProfBuddyDB.settings.trainerShowRanges = true end
    -- 2.1.0 prices (Prices.lua)
    local PRICE_DEFAULTS = { showPrices = true, priceAuctionator = true, priceTSM = true,
        priceTSMSource = "DBMarket", priceStaleDays = 7, priceIntermediates = "both",
        priceVendorSell = true, priceBetterSale = false, priceHideLoss = false }
    for k, v in pairs(PRICE_DEFAULTS) do
        if ProfBuddyDB.settings[k] == nil then ProfBuddyDB.settings[k] = v end
    end
    -- 2.2.6 (rokartm): the Profit in the recipe list box became Recipe list
    -- shows: Nothing / Profit / Cost; a ticked box carries over as Profit
    if ProfBuddyDB.settings.priceListShows == nil then
        ProfBuddyDB.settings.priceListShows = ProfBuddyDB.settings.priceListProfit == true and "profit" or "none"
    end
    -- 2.2.6: Leveling mode beside the enchant target (UI/TradeSkillFrame.lua)
    if ProfBuddyDB.settings.enchantLevelingMode == nil then ProfBuddyDB.settings.enchantLevelingMode = false end
    -- 2.1.0 TEST-c: window state and positions kept across a reload or
    -- logout (UI/Main.lua), per character in ProfBuddyDB.windows
    if ProfBuddyDB.settings.keepWindowState == nil then ProfBuddyDB.settings.keepWindowState = true end
    ProfBuddyDB.windows = ProfBuddyDB.windows or {}
    -- TEST-c G2: guildmates' recipes filled in the background (UI/GuildPanel.lua)
    if ProfBuddyDB.settings.guildKeepRecipes == nil then ProfBuddyDB.settings.guildKeepRecipes = true end
    -- 2.2.6: the Cooldowns tab's old data (UI/CooldownsPanel.lua)
    if ProfBuddyDB.settings.cooldownStaleDays == nil then ProfBuddyDB.settings.cooldownStaleDays = 3 end
    -- 2.2.7: the Cooldowns tab's ready alerts (UI/CooldownsPanel.lua)
    addon:MigrateAlertOnScreen(ProfBuddyDB.settings)
    local ALERT_DEFAULTS = { cooldownAlertFor = "alts", cooldownAlertChat = true, cooldownAlertSound = false,
        cooldownAlertOnScreen = "none", cooldownAlertSummary = true }
    for k, v in pairs(ALERT_DEFAULTS) do
        if ProfBuddyDB.settings[k] == nil then ProfBuddyDB.settings[k] = v end
    end
    -- 2.0.2: before this setting, Replace off always opened both windows.
    -- Players who had it off keep that; everyone else starts with it off.
    if ProfBuddyDB.settings.openBesideBlizzard == nil then
        ProfBuddyDB.settings.openBesideBlizzard = ProfBuddyDB.settings.replaceTradeSkill == false
    end

    -- Trust migration: `trusted` now gates serving full data (see Comm.lua).
    -- Earlier builds auto-created a contact for every group-mate ever seen, so a
    -- pre-existing entry proves nothing by itself; autoSync is the only reliable
    -- signal of a deliberately chosen peer. Everyone else re-earns trust with one
    -- Add/Sync action or by being grouped.
    for _, contact in pairs(ProfBuddyDB.contacts) do
        if contact.trusted == nil then
            contact.trusted = contact.autoSync == true
        end
    end

    addon.db = ProfBuddyDB

    -- Canonical character keys. Runs once, with the defaults already in
    -- place and before any module Init reads a key.
    if ProfBuddyDB.schemaVersion < 2 then
        migrateToSchema2(ProfBuddyDB)
        ProfBuddyDB.schemaVersion = 2
    end
    -- WoW: Forever: saved names lose their realm, then surnames
    -- (again at PLAYER_LOGIN below).
    addon:MigrateForeverRealms()
    addon:MigrateToFullName()
    addon:DropComprehension(ProfBuddyDB)

    -- Init modules in declared order. A module that errors here must not
    -- take the rest of the addon down with it.
    for _, mod in ipairs(addon.modules) do
        if mod.Init then
            local ok, err = pcall(mod.Init, mod)
            if not ok then
                print("|cff00ccffProfessionBuddy:|r " .. tostring(mod.name)
                    .. " failed to load: " .. tostring(err))
            end
        end
    end

    -- the login line waits for PLAYER_LOGIN: ElvUI's chat setup drops a
    -- line printed this early (2.0.2 TEST-d, TBC Anniversary)
    addon.started = true
end)

-- The surname may not be readable at ADDON_LOADED; by login it is.
addon:RegisterEvent("PLAYER_LOGIN", function()
    addon:MigrateToFullName()
    if addon.started and not addon.saidLoaded then
        addon.saidLoaded = true
        print(addon:LoadedLine())
    end
end)

-- Full scan on login / reload only. Zoning, instance entry and every other
-- loading screen fire this event too, and a rescan on each one is wasted work.
local didLoginScan = false
addon:RegisterEvent("PLAYER_ENTERING_WORLD", function(_, isInitialLogin, isReloadingUi)
    if isInitialLogin == nil and isReloadingUi == nil then
        if didLoginScan then return end          -- client passed neither arg
        didLoginScan = true
    elseif not (isInitialLogin or isReloadingUi) then
        return
    end

    C_Timer.After(2, function()
        if addon.Scanner then
            addon.Scanner:ScanProfessions()
            addon.Scanner:ScanInventory()
        end
    end)
end)

-- The login line. A test build carries its label in addon.BUILD (set in
-- the test zip only; tools/release.py refuses a Core.lua that sets it), so
-- a tester sees which build is loaded: "v2.0.2 (TEST-g)".
function addon:LoadedLine()
    local label = type(self.BUILD) == "string" and self.BUILD ~= "" and (" (" .. self.BUILD .. ")") or ""
    return "|cff00ccffProfessionBuddy|r v" .. self.version .. label .. " loaded. Type /pb or /profbuddy."
end

----------------------------------------------------------------------
-- Module registration helper
----------------------------------------------------------------------
function addon:NewModule(name)
    local mod = { name = name }
    addon[name] = mod
    table.insert(addon.modules, mod)
    return mod
end

----------------------------------------------------------------------
-- /pb reset confirmation. The popup is registered on first use, the same
-- way the bug report frame below is built on first use.
----------------------------------------------------------------------
local function ConfirmReset()
    if not StaticPopupDialogs["PROFBUDDY_CONFIRM_RESET"] then
        StaticPopupDialogs["PROFBUDDY_CONFIRM_RESET"] = {
            text = "Erase all ProfessionBuddy data (characters, contacts, orders, and settings) and reload the UI?",
            button1 = YES,
            button2 = NO,
            OnAccept = function()
                ProfBuddyDB = nil
                ReloadUI()
            end,
            timeout = 0,
            whileDead = true,
            hideOnEscape = true,
            preferredIndex = 3,
        }
    end
    StaticPopup_Show("PROFBUDDY_CONFIRM_RESET")
end

----------------------------------------------------------------------
-- Slash commands
----------------------------------------------------------------------
SLASH_PROFBUDDY1 = "/pb"
SLASH_PROFBUDDY2 = "/profbuddy"

SlashCmdList["PROFBUDDY"] = function(msg)
    local rawMsg = strtrim(msg or "")   -- original case, for name args
    msg = rawMsg:lower()

    if msg == "realmkeys" or msg:sub(1, 10) == "realmkeys " then
        addon:RealmKeysCommand(strtrim(msg:sub(10)))

    elseif msg == "scan" then
        addon.Scanner:ScanProfessions()
        addon.Scanner:ScanInventory()
        print("|cff00ccffProfessionBuddy:|r Manual scan complete.")

    elseif msg == "chars" then
        addon.CharacterPanel:Toggle()

    elseif msg == "reset" then
        ConfirmReset()

    elseif msg:sub(1, 6) == "forget" then
        -- Take the name from the raw message: lowercasing it would look for
        -- "bob-Realm" while the record is stored as "Bob-Realm".
        local key = addon:NormKey(strtrim(rawMsg:sub(7)))
        local rec = key and addon.db.characters[key]
        if not key then
            print("|cff00ccffProfessionBuddy:|r Usage: /pb forget " .. addon:NameHint())
        elseif not rec then
            print("|cff00ccffProfessionBuddy:|r No stored character " .. key .. ".")
        else
            local what = rec.isRemote and "remote" or "local"
            if addon.ForgetCharacter then
                addon:ForgetCharacter(key)          -- DataStore owns the removal
            else
                addon.db.characters[key] = nil
            end
            -- Drop the sync state we hold for that peer as well, or a stale
            -- epoch/seq would make their next update look like a gap.
            if addon.Comm and addon.Comm.ForgetPeer then
                addon.Comm:ForgetPeer(key)
            end
            if addon.db.characters[key] then
                print("|cff00ccffProfessionBuddy:|r Could not forget " .. key .. ".")
            else
                print("|cff00ccffProfessionBuddy:|r Forgot " .. what .. " character " .. key .. ".")
            end
        end

    elseif msg == "friends" then
        -- Park the profession window if open
        if addon.TradeSkillFrame and addon.TradeSkillFrame.frame
           and addon.TradeSkillFrame.frame:IsShown() then
            -- in combat the game blocks hiding it: when combat ends (TEST-c6)
            if addon.TradeSkillFrame:WaitForCombat("Friends opens", function() SlashCmdList.PROFBUDDY(rawMsg) end) then return end
            -- keeps your profession open behind, with Back (2.2.0)
            addon.TradeSkillFrame:HideForMain()
        end
        if addon.FriendsPanel then
            addon.FriendsPanel:Toggle()
        end

    elseif msg == "orders" then
        if addon.OrdersPanel then
            addon.OrdersPanel:Toggle()
        end

    elseif msg == "guild" then
        if addon.GuildPanel then
            addon.GuildPanel:Toggle()
        end

    -- the Shuffle and Cooldowns tabs (2.2.6); each keeps an open
    -- profession behind it, as the bottom tabs do
    elseif msg == "shuffle" then
        if addon.ShufflePanel then
            addon.ShufflePanel:Toggle()
        end

    elseif msg == "cooldowns" then
        if addon.CooldownsPanel then
            addon.CooldownsPanel:Toggle()
        end

    elseif msg:sub(1, 4) == "comm" or msg:sub(1, 5) == "share" then
        local arg = msg:match("(%a+)$")
        local s = ProfBuddyDB.settings
        if arg == "on" then s.shareData = true
        elseif arg == "off" then s.shareData = false
        else s.shareData = not s.shareData end
        print("|cff00ccffProfessionBuddy:|r Data sharing is now "
            .. (s.shareData and "ON." or "OFF: no profession or inventory data is sent to others."))

    elseif msg == "debug" then
        local s = ProfBuddyDB.settings
        s.debugComm = not s.debugComm
        print("|cff00ccffProfessionBuddy:|r Comm debug is now "
            .. (s.debugComm and "ON." or "OFF."))

    elseif msg:sub(1, 4) == "sync" then
        -- Take the target from the raw message: lowercasing the name would save
        -- the contact as "bob-Realm" while replies arrive from "Bob-Realm".
        local target = strtrim(rawMsg:sub(5))
        if target == "" then
            print("|cff00ccffProfessionBuddy:|r Usage: /pb sync " .. addon:NameHint())
        elseif addon.Comm then
            addon.Comm:RequestSync(target, true)
        end

    elseif msg == "config" or msg == "settings" then
        if addon.TradeSkillFrame then
            local tsf = addon.TradeSkillFrame
            local tsfOpen = tsf.frame and tsf.frame:IsShown()
            local mainOpen = addon.UI and addon.UI.frame and addon.UI.frame:IsShown()

            if tsfOpen and tsf.settingsPanel and tsf.settingsPanel:IsShown() then
                -- Already in settings, toggle it off
                tsf:ToggleSettings()
            elseif tsfOpen then
                tsf:OpenSettings("profession")
            elseif mainOpen then
                -- Settings live in the profession window, which can't show in
                -- combat: all of this waits for combat to end (TEST-c6)
                if tsf:WaitForCombat("Settings open", function() SlashCmdList.PROFBUDDY(rawMsg) end) then return end
                if addon.OrdersPanel then addon.OrdersPanel:CaptureHistoryState() end
                -- a parked profession stays parked for the way back (TEST-c2)
                addon.UI._toSettings = true
                addon.UI:Hide()
                addon.UI._toSettings = nil
                tsf:OpenSettings("main")
            else
                tsf:OpenSettings("main")
            end
        end

    elseif msg == "bug" or msg == "report" then
        addon:ShowBugReport()

    elseif msg == "drops" then
        -- recipe drops this account recorded (WoW: Forever, Knowledge.lua)
        if addon.Knowledge and addon.Knowledge.DropsReport then
            addon:ShowCopyBox("ProfessionBuddy Recipe Drops",
                "Press |cffffd100Ctrl+C|r to copy, then paste it into a comment on ProfessionBuddy's CurseForge page or a new issue at:\n|cff33ccffgithub.com/m4ru92/ProfessionBuddy/issues|r",
                addon.Knowledge:DropsReport())
        else
            print("|cff00ccffProfessionBuddy:|r /pb drops is for WoW: Forever only.")
        end

    elseif msg == "skillreq" then
        local ov = ProfBuddyDB.skillReqOverrides or {}
        local RDB = addon.RecipeDB
        local n = 0
        print("|cff00ccffProfessionBuddy:|r Trainer-scanned learn-level reconciliations:")
        for name, tv in pairs(ov) do
            n = n + 1
            local static = RDB and RDB:StaticSkillReq(name)
            if static and static ~= tv then
                print(string.format("  %s: static %d -> trainer %d  (correction)", name, static, tv))
            else
                print(string.format("  %s: trainer %d  (gap-fill; static had none)", name, tv))
            end
        end
        if n == 0 then print("  (none yet: visit profession trainers to build this up)") end

    else
        -- Default: open the /pb main window.
        -- A profession window open first: kept open behind (parked).
        if addon.TradeSkillFrame then
            local tsf = addon.TradeSkillFrame
            if tsf.frame and tsf.frame:IsShown() then
                -- in combat the game blocks hiding it: when combat ends (TEST-c6)
                if tsf:WaitForCombat("The ProfessionBuddy window opens", function() SlashCmdList.PROFBUDDY(rawMsg) end) then return end
                -- keeps your profession open behind the main window, with
                -- Back, as the bottom tabs do (2.1.0's park; /pb closed it
                -- until 2.2.0, m4ru TEST-a6)
                tsf:HideForMain()
            end
        end
        if addon.CharacterPanel then
            addon.CharacterPanel:Toggle()
        else
            print("|cff00ccffProfessionBuddy:|r Use /pb chars, /pb scan, /pb forget, /pb reset, /pb bug")
        end
    end
end

----------------------------------------------------------------------
-- /pb bug -- pre-fills safe context + a template into a selectable editbox to
-- copy into a GitHub issue (WoW has no clipboard API). Deliberately no
-- BugGrabber auto-pull -- it'd grab whatever unrelated error was last caught.
----------------------------------------------------------------------
local BUG_URL = "https://github.com/m4ru92/ProfessionBuddy/issues"

-- The last gathering tooltip PB added lines to (ProfBuddyDB.lastGather,
-- written by UI/TradeSkillFrame.lua), so a wrong skill or loot value can
-- be reported with what PB showed and why. Empty when there is none.
local function GatherSection()
    local g = addon.db and addon.db.lastGather
    if type(g) ~= "table" or not g.name then return {} end
    local what
    if g.kind == "node" then
        what = "Node: " .. g.name
    else
        local bits = {}
        if g.npcID then bits[#bits + 1] = "NPC " .. g.npcID end
        if g.level then bits[#bits + 1] = "level " .. g.level end
        bits[#bits + 1] = g.kind
        what = "Mob: " .. g.name .. " (" .. table.concat(bits, ", ") .. ")"
    end
    -- where and when on a line of their own: on the mob line they wrapped
    -- mid-date (m4ru, 2026-10-04)
    local where = {}
    if g.zone and g.zone ~= "" then where[#where + 1] = g.zone end
    if g.at then where[#where + 1] = date("%Y-%m-%d %H:%M", g.at) end
    local shown = "PB showed: " .. (g.shown or "?") .. ", " .. (g.yours or "skill not learned")
    if g.loot then shown = shown .. ", loot from " .. g.loot end
    local out = {
        "Last gathering tooltip (filled in by PB; check it is the one you mean):",
        "  " .. what,
    }
    if #where > 0 then out[#out + 1] = "  Where: " .. table.concat(where, ", ") end
    for _, line in ipairs({
        "  " .. shown,
        "  Why: " .. (g.why or "?") .. (g.gameLine and ("; the game's line: " .. g.gameLine) or ""),
        "Could you gather it (yes or no)?",
        "",
        "",
    }) do out[#out + 1] = line end
    return out
end

local function BuildBugReport()
    local wv, wb, _, wtoc = GetBuildInfo()

    -- Known professions (name + skill) from THIS character's scanned data --
    -- highly relevant for a profession addon, and it's the user's own char.
    local profStr = "(none scanned yet: open your professions, then run it again)"
    local key = addon.PlayerKey and addon:PlayerKey()
    local ds = addon.DataStore
    local char = key and ds and ds.GetCharacter and ds:GetCharacter(key)
    if char and char.professions then
        local names = {}
        for pname, pdata in pairs(char.professions) do
            names[#names + 1] = pname .. " " .. (pdata.skillLevel or 0)
        end
        table.sort(names)
        if #names > 0 then profStr = table.concat(names, ", ") end
    end

    local _, class = UnitClass("player")
    local lines = {
        "== ProfessionBuddy Bug Report ==",
        "PB version: " .. (addon.version or "?"),
        "WoW: " .. (wv or "?") .. " (" .. (wb or "?") .. ") interface " .. (wtoc or "?"),
        "Locale: " .. GetLocale(),
        "Character: level " .. UnitLevel("player") .. " " .. (UnitRace("player") or "?")
            .. " " .. (class or "?") .. " (" .. (UnitFactionGroup("player") or "?") .. ")",
        "Professions: " .. profStr,
        "",
    }
    for _, line in ipairs(GatherSection()) do lines[#lines + 1] = line end
    for _, line in ipairs({
        "What happened:",
        "",
        "",
        "What I expected:",
        "",
        "",
        "Steps to reproduce:",
        "1. ",
        "2. ",
        "3. ",
        "",
        "Other addons possibly involved (optional):",
        "",
        "ProfessionBuddy Lua errors, if any (paste from BugSack or BugGrabber):",
        "",
    }) do lines[#lines + 1] = line end
    return table.concat(lines, "\n")
end
addon.BuildBugReport = BuildBugReport

-- The copy box /pb bug and /pb drops share: `title` on top, `instr`
-- under it, `text` selected in a scrolling editbox.
function addon:ShowCopyBox(title, instr, text)
    local f = addon.bugFrame
    if not f then
        f = CreateFrame("Frame", "PBBugReportFrame", UIParent, "BackdropTemplate")
        addon.bugFrame = f
        f:SetSize(480, 540)   -- room for the gathering section
        f:SetPoint("CENTER")
        f:SetFrameStrata("DIALOG")
        addon.Theme:SetBackdrop(f, "dialog")
        addon.Theme:BackdropColor(f, "dialog")
        addon.Theme:BorderColor(f, "dialog")
        f:EnableMouse(true)
        f:SetMovable(true)
        f:RegisterForDrag("LeftButton")
        f:SetScript("OnDragStart", f.StartMoving)
        f:SetScript("OnDragStop", f.StopMovingOrSizing)

        f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        f.title:SetPoint("TOP", 0, -14)

        f.instr = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        f.instr:SetPoint("TOPLEFT", 16, -40)
        f.instr:SetPoint("TOPRIGHT", -16, -40)
        f.instr:SetJustifyH("LEFT")

        local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
        close:SetPoint("TOPRIGHT", -4, -4)

        -- Bordered box holding a multiline editbox in a scroll frame. The
        -- scroll frame clips: a bare editbox drew its text and selection past
        -- the box's bottom once the report outgrew it (m4ru, 2026-10-04).
        -- HighlightText still copies the whole buffer, scrolled or not.
        local box = CreateFrame("Frame", nil, f, "BackdropTemplate")
        box:SetPoint("TOPLEFT", 14, -80)
        box:SetPoint("BOTTOMRIGHT", -14, 46)
        addon.Theme:SetBackdrop(box, "dialogBox")
        addon.Theme:BackdropColor(box, "dialogBox")
        addon.Theme:BorderColor(box, "dialogBox")

        -- UIPanelScrollFrameTemplate, as the recipe detail panel uses on both
        -- clients; its bar sits inside the box's right edge.
        local sf = CreateFrame("ScrollFrame", nil, box, "UIPanelScrollFrameTemplate")
        sf:SetPoint("TOPLEFT", 8, -8)
        sf:SetPoint("BOTTOMRIGHT", -28, 8)
        f.sf = sf

        local eb = CreateFrame("EditBox", nil, sf)
        eb:SetMultiLine(true)
        eb:SetFontObject(ChatFontNormal)
        eb:SetAutoFocus(false)
        eb:SetWidth(416)   -- the box's 452 less its insets and the scroll bar
        eb:SetJustifyH("LEFT")
        eb:SetScript("OnEscapePressed", function() f:Hide() end)
        -- keep the cursor in view while typing (Blizzard's helpers, both clients)
        if ScrollingEdit_OnCursorChanged and ScrollingEdit_OnUpdate then
            eb:SetScript("OnCursorChanged", ScrollingEdit_OnCursorChanged)
            eb:SetScript("OnUpdate", function(self, elapsed) ScrollingEdit_OnUpdate(self, elapsed, sf) end)
        end
        sf:SetScrollChild(eb)
        -- a click below the text still lands in the editbox
        box:EnableMouse(true)
        box:SetScript("OnMouseDown", function() eb:SetFocus() end)
        f.eb = eb

        local selBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        selBtn:SetSize(120, 22)
        selBtn:SetPoint("BOTTOMLEFT", 14, 14)
        selBtn:SetText("Select all")
        selBtn:SetScript("OnClick", function() eb:SetFocus(); eb:HighlightText() end)

        local closeBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        closeBtn:SetSize(120, 22)
        closeBtn:SetPoint("BOTTOMRIGHT", -14, 14)
        closeBtn:SetText("Close")
        closeBtn:SetScript("OnClick", function() f:Hide() end)

        tinsert(UISpecialFrames, "PBBugReportFrame") -- Esc closes it
    end

    f.title:SetText(title)
    f.instr:SetText(instr)
    f.eb:SetText(text)
    f:Show()
    -- open at the top: the cursor would sit at the end of the text
    f.eb:SetCursorPosition(0)
    f.sf:SetVerticalScroll(0)
    f.eb:SetFocus()
    f.eb:HighlightText()
end

function addon:ShowBugReport()
    self:ShowCopyBox("ProfessionBuddy Bug Report",
        "Fill in the blanks, press |cffffd100Ctrl+C|r to copy, then paste into a new issue at:\n|cff33ccffgithub.com/m4ru92/ProfessionBuddy/issues|r",
        BuildBugReport())
end

----------------------------------------------------------------------
-- Utility: safe item ID extraction from a link
----------------------------------------------------------------------
function addon:ItemIDFromLink(link)
    if not link then return nil end
    local id = link:match("item:(%d+)")
    return id and tonumber(id) or nil
end

----------------------------------------------------------------------
-- Utility: class color for display
----------------------------------------------------------------------
function addon:ClassColor(class)
    local colors = RAID_CLASS_COLORS[class]
    if colors then
        return format("|cff%02x%02x%02x", colors.r * 255, colors.g * 255, colors.b * 255)
    end
    return "|cffffffff"
end
