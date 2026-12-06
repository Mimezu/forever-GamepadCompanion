-- Profiles (docs/UX.md §10): each character uses a Controls profile and a
-- Feel profile, kept account-wide by name; Recommended ships. The live
-- places the code reads ARE the profile's tables: at ADDON_LOADED (this file
-- is first in the TOC, so before every module) they are pointed at the
-- character's profiles; at logout (a frame registered at PLAYER_LOGIN, after
-- every module's own logout work) they are set back to nil, so only the
-- profiles are saved. Only what this session pointed is ever cleared.
-- Switching a profile saves the choice and switches live (P.Switch): the
-- modules hear it (P.OnSwitch) and read their settings again; a reload only
-- when one of them could not.
local ADDON, ns = ...
local P = {}
ns.Profiles = P

local function Copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = Copy(x) end
    return t
end
P.Copy = Copy

---------------------------------------------------------------------------
-- What a Feel profile holds (GamepadCompanionHapticsDB), and what the
-- Controls profile's bars leave account-wide
---------------------------------------------------------------------------
P.FEEL_TABLES = { "events", "lightEvents", "lightBase", "lightStack", "triggerStack", "feelStack", "spells", "when" }
P.FEEL_VALUES = { "light", "lightGameOnly", "landMin", "landMax", "landLong", "stepNudge", "triggers", "kick", "minPulse", "fresh" }
P.FEEL_NESTED = { { "link", "cues", "cues" }, { "link", "sounds", "sounds" }, { "link", "trigRules", "triggerRules" }, { "volume", "feel", "volumeFeel" },
    { "volume", "sound", "volumeSound" }, { "link", "soundOff", "soundOff" } }
P.LEARNED = { "hitTiming", "strikes" }   -- inside vibration, but physical: account-wide
P.UI_KEYS = { "optionsStyle", "optionsStyleVersion", "minimap" }

---------------------------------------------------------------------------
-- Recommended: a few changes over the code's own defaults (the calm set
-- tuned on Alberich), and a class's touches
---------------------------------------------------------------------------
P.RECOMMENDED = {
    events = { hit = false, miss = false, targetDodge = false, targetParry = false, targetBlock = false, dodge = false,
        parry = false, missedYou = false, hitTaken = false, aggro = false, targetCast = false, gcd = false,
        combo = false, full = false, tension = false, heartbeat = false, rested = false, riding = false, oom = false },
}
-- What a new (or reset) Feel profile also gets: Alberich's choices. Stamped on the profile
-- (`fresh`): only stamped profiles take these as their defaults, so a profile made before
-- keeps the code's own, and none of its rows turns "changed".
P.FRESH = {
    version = 1,
    -- (UI errors: every mashed button out of range; a shield's block: every few seconds tanking)
    events = { money = true, uiError = false, block = false },
    feels = { landing = "flick", money = "gravel" },   -- (events' feels other than the code's own)
    -- (a jump's take-off: off, it comes often and outweighs its landing)
    vibration = { autoAttack = true },
    intensity = 1,   -- Strength: full (the code's own is 80 %)
    -- (the frequent big ones softer: a kill's Boom on every mob, low health's loop, a two-hander's swing)
    feelVolumes = { kill = 0.5, lowHp = 0.6, autoAttack = 0.6 },
    -- (trigger reactions off: L2 / R2 are the layer buttons, held most; resisting them on every
    -- global cooldown or all through combat fights the player)
    triggersOff = { gcd = true, rage = true, energy = true },
    sounds = { loot = "thud", lowHp = "heartbeat_thump", money = "coin", uiError = false },   -- (false: none)
    soundVolumes = { loot = 0.5, whisper = 0.7, money = 0.8, emoteVoice = 0.8 },
    lightBase = { light = "ember", level = 0.375 },
    lights = { combat = { on = true, light = 0, dots = "pass", mic = "on" } },   -- (In combat: the mic lit, the bar passes)
}

-- The profile in use was made with P.FRESH (its defaults are those)
function P.Fresh()
    local h = GamepadCompanionHapticsDB
    return type(h) == "table" and type(h.fresh) == "number" and h.fresh >= 1 or false
end

-- A FRESH part's value for a stamped profile, else nil
function P.FreshOf(part, key)
    if not P.Fresh() then return nil end
    local t = P.FRESH[part]
    if type(t) ~= "table" then return nil end
    return t[key]
end
P.CLASS = {
    ROGUE = { events = { combo = true, comboFull = true } },
    -- (a druid: the combo points of a cat; low mana for the casting shapes)
    DRUID = { events = { combo = true, comboFull = true, oom = true } },
    -- (a shaman: low mana; an enemy's cast, for Earth Shock's interrupt)
    SHAMAN = { events = { oom = true, targetCast = true } },
    -- (a hunter: every shot felt, its crits too: a hunter's big moments are ranged)
    HUNTER = { vibration = { shot = true, critRanged = true } },
    -- (a mage: low mana, an enemy's cast (Counterspell's moment) and aggro matter to cloth;
    -- the wand's shots on; melee swings stay off)
    MAGE = { events = { oom = true, targetCast = true, aggro = true }, vibration = { shot = true, autoAttack = false } },
    -- (a priest, a warlock: cloth, as a mage; the wand's shots on, melee swings off)
    PRIEST = { events = { oom = true, targetCast = true, aggro = true }, vibration = { shot = true, autoAttack = false } },
    WARLOCK = { events = { oom = true, targetCast = true, aggro = true }, vibration = { shot = true, autoAttack = false } },
}

-- A Feel profile as shipped for a class
function P.Recommended(class)
    local feel = { events = {}, cues = {}, vibration = { events = {} } }
    local function Apply(r)
        for key, on in pairs(r.events or {}) do
            feel.events[key] = feel.events[key] or {}
            feel.events[key].on = on
        end
        for key, f in pairs(r.feels or {}) do
            feel.events[key] = feel.events[key] or {}
            feel.events[key].feel = f
        end
        for key, v in pairs(r.cues or {}) do feel.cues[key] = v end
        for key, on in pairs(r.vibration or {}) do feel.vibration.events[key] = { on = on } end
        if r.intensity then feel.vibration.intensity = r.intensity end
    end
    Apply(P.RECOMMENDED)
    Apply(P.FRESH)
    feel.fresh = P.FRESH.version
    if class and P.CLASS[class] then Apply(P.CLASS[class]) end
    return feel
end

-- One meaning of Default: a row's Default and the profile's Reset both go to Recommended.
-- A moment's Recommended on/off for this character's class, or nil where Recommended keeps
-- the code's own. part: "events" (the engine's moments), "vibration" (Rumble's) or "feels".
-- FRESH counts only for a profile made with it.
function P.RecommendedOn(part, key)
    local function Of(r)
        local t = r and r[part]
        if type(t) ~= "table" then return nil end
        return t[key]
    end
    local class = P.state and P.state.class
    local v = Of(class and P.CLASS[class])
    if v == nil then v = P.FreshOf(part, key) end
    if v == nil then v = Of(P.RECOMMENDED) end
    return v
end

---------------------------------------------------------------------------
-- Storage
---------------------------------------------------------------------------
local function HDB()
    if type(GamepadCompanionHapticsDB) ~= "table" then GamepadCompanionHapticsDB = {} end
    return GamepadCompanionHapticsDB
end

function P.DB()
    local h = HDB()
    if type(h.profiles) ~= "table" then h.profiles = {} end
    local p = h.profiles
    for _, k in ipairs({ "controls", "feel", "use", "startControls", "startFeel", "beforeChar", "kept" }) do
        if type(p[k]) ~= "table" then p[k] = {} end
    end
    return p
end

local state = { pointed = false }

-- (a logout stub: only the mark; a file with buttons in it, even marked, is real)
local function Stub(t)
    if type(t) ~= "table" then return true end
    for k in pairs(t) do if k ~= "profiled" and k ~= "fresh" and k ~= "version" then return false end end
    return true
end
P.Stub = Stub

P.state = state

-- The account Feel parts as they are now (for the snapshot)
local function TakeFeel(h)
    local feel = {}
    for _, k in ipairs(P.FEEL_TABLES) do feel[k] = Copy(h[k]) end
    for _, k in ipairs(P.FEEL_VALUES) do feel[k] = h[k] end
    for _, n in ipairs(P.FEEL_NESTED) do
        local parent = h[n[1]]
        feel[n[3]] = type(parent) == "table" and Copy(parent[n[2]]) or nil
    end
    return feel
end

local function TakeBars(db)
    local bars = Copy(type(db) == "table" and db or nil)
    if bars then for _, k in ipairs(P.UI_KEYS) do bars[k] = nil end end
    return bars
end

-- A free profile name
local function Free(kind, name)
    local list = P.DB()[kind]
    if not list[name] then return name end
    local n = 2
    while list[name .. " " .. n] do n = n + 1 end
    return name .. " " .. n
end
P.Free = Free

---------------------------------------------------------------------------
-- Kept copies: a profile is never lost. Delete, Reset and Restore keep the
-- profile as it was; each profile in use also keeps a copy a day (as it was
-- at login). Earlier copies brings one back under a free name.
---------------------------------------------------------------------------
P.KEEP_MAX = 12          -- deleted / reset / restored copies kept (newest first)
P.DAY = 20 * 3600        -- a profile's day copy is renewed after this long

local function Now() return (time or os.time)() end

function P.Keep(kind, name, why)
    local p = P.DB()
    local data = p[kind] and p[kind][name]
    if type(data) ~= "table" then return false end
    local list = p.kept
    -- (live tables: the one in use keeps what this session changed)
    if state.pointed and state.use and state.use[kind] == name and kind == "controls"
        and not Stub(GamepadCompanionCharDB) then
        data = Copy(data); data.char = P.StoredChar()
    end
    local entry = { kind = kind, name = name, why = why, at = Now(), data = Copy(data) }
    if why == "day" then
        for i = #list, 1, -1 do
            local e = list[i]
            if type(e) ~= "table" or (e.why == "day" and e.kind == kind and e.name == name) then table.remove(list, i) end
        end
    else
        local n = 0
        for i = 1, #list do
            local e = list[i]
            if type(e) == "table" and e.why ~= "day" then
                n = n + 1
                if n >= P.KEEP_MAX then table.remove(list, i); break end
            end
        end
    end
    table.insert(list, 1, entry)
    return true
end

-- The day copies of the profiles in use (once a day, at login)
local function DayCopies(use)
    local p = P.DB()
    for _, kind in ipairs({ "controls", "feel" }) do
        local name, last = use[kind], nil
        for _, e in ipairs(p.kept) do
            if type(e) == "table" and e.why == "day" and e.kind == kind and e.name == name then last = e.at end
        end
        if name and p[kind][name] and (not last or Now() - last > P.DAY) then P.Keep(kind, name, "day") end
    end
end

function P.Kept(kind)
    local list = {}
    for i, e in ipairs(P.DB().kept) do
        if type(e) == "table" and e.kind == kind and type(e.data) == "table" then list[#list + 1] = { index = i, name = e.name, why = e.why, at = e.at } end
    end
    return list
end

-- A kept copy back as a profile of its own (never over one): its new name
function P.BringBack(index)
    local p = P.DB()
    local e = p.kept[index]
    if type(e) ~= "table" or type(e.data) ~= "table" or not p[e.kind] then return nil end
    local name = Free(e.kind, e.name)
    p[e.kind][name] = Copy(e.data)
    return name, e.kind
end

---------------------------------------------------------------------------
-- The characters this account plays (for WoW Helper: a full feel for one character, a race, a
-- sex, a faction): each with a number of its own, never reused (its marker, HelperLink K.Who),
-- its class, race, sex and faction once it has logged in with this version
---------------------------------------------------------------------------
local function secret(v) return issecretvalue ~= nil and issecretvalue(v) or false end

function P.Characters()
    local h = HDB()
    if type(h.characters) ~= "table" then h.characters = {} end
    return h.characters
end

-- A character in the list (a new one: the next number); the one logged in: what it is now
local function Entry(list, key)
    local c = list[key]
    if type(c) ~= "table" then
        local h = HDB()
        local top = tonumber(h.characterNext) or 0
        for _, x in pairs(list) do
            if type(x) == "table" and type(x.n) == "number" and x.n > top then top = x.n end
        end
        c = { n = math.min(top + 1, 1023) }
        h.characterNext = c.n
        list[key] = c
    end
    return c
end

function P.Register(key, class)
    if type(key) ~= "string" or key == "" or key:sub(-1) == "-" then return nil end
    local list = P.Characters()
    -- (the characters with profiles from before this version: listed too, their class unknown)
    for k in pairs(P.DB().use) do
        if type(k) == "string" and k ~= key and k:find("-", 1, true) and k:sub(-1) ~= "-" then Entry(list, k) end
    end
    local c = Entry(list, key)
    if type(class) == "string" and not secret(class) then c.class = class end
    -- (UnitRace's third value: the race id; "a and f()" would keep only the first)
    local okr, _, _, race = pcall(function() if UnitRace then return UnitRace("player") end end)
    if okr and type(race) == "number" and not secret(race) and race >= 1 and race <= 127 then c.race = race end
    local oks, sex = pcall(function() return UnitSex and UnitSex("player") end)
    if oks and (sex == 2 or sex == 3) then c.sex = sex end
    local okf, faction = pcall(function() return UnitFactionGroup and UnitFactionGroup("player") end)
    if okf and (faction == "Horde" or faction == "Alliance") then c.faction = faction end
    return c
end

-- This character's key ("Name-Realm"), nil: no profile this session (WoW Helper learns the
-- footsteps under it)
function P.Key() return state.key end

-- Who plays now, for WoW Helper's marker: number, faction, race, sex (nil: no profile this session)
function P.Who()
    if not state.key then return nil end
    local c = P.Register(state.key, state.class)
    if not c then return nil end
    return c.n, c.faction, c.race, c.sex
end

function P.SendWho()
    local K = ns.HelperLink
    if not (K and K.Who) then return false end
    local n, faction, race, sex = P.Who()
    -- (no profile this session: number 0, the rest read now; the speaker's master goes all the same)
    if not n then
        local okr, _, _, r = pcall(function() if UnitRace then return UnitRace("player") end end)
        local oks, x = pcall(function() return UnitSex and UnitSex("player") end)
        local okf, f = pcall(function() return UnitFactionGroup and UnitFactionGroup("player") end)
        n, faction, race, sex = 0, okf and f or nil, okr and r or nil, oks and x or nil
    end
    return K.Who(n, faction, race, sex, ns.Volume and ns.Volume.Sounds() or nil)
end

---------------------------------------------------------------------------
-- A brand-new install (nothing saved yet, at ADDON_LOADED): what only a player who chose it
-- gets starts off. Account-wide, in the profiles' UI part (never cleared at logout).
---------------------------------------------------------------------------
function P.MarkNewInstall()
    local h0 = GamepadCompanionHapticsDB
    if GamepadCompanionDB ~= nil or (type(h0) == "table" and type(h0.profiles) == "table") then return false end
    local h = HDB()
    if type(h.ui) ~= "table" then h.ui = {} end
    if h.ui.cameraFraming == nil then h.ui.cameraFraming = false end
    return true
end

-- Camera framing (CameraPitch.lua): on unless turned off (an install from before it was a choice
-- keeps it; a new one starts off)
function P.CameraFraming()
    local h = GamepadCompanionHapticsDB
    local ui = type(h) == "table" and type(h.ui) == "table" and h.ui or nil
    return not (ui and ui.cameraFraming == false)
end
function P.SetCameraFraming(on)
    local h = HDB()
    if type(h.ui) ~= "table" then h.ui = {} end
    h.ui.cameraFraming = on and true or false
end

---------------------------------------------------------------------------
-- Load: migrate once, give the character its profiles, point the live places
---------------------------------------------------------------------------
-- (profiles off this session: a character with nothing saved yet stays new for the next
-- login, not "existing" with the code's own defaults: its file says so)
local function KeepNew()
    if GamepadCompanionCharDB == nil then GamepadCompanionCharDB = { version = 1, fresh = true } end
end

function P.Load(name, realm, class, guid)
    if not (type(name) == "string" and name ~= "" and type(realm) == "string") then
        KeepNew()
        state.note = "Profiles: off this session (no character name yet)"
        return false
    end
    local h, p = HDB(), P.DB()
    -- (the realm can come back blank at load: a blank one once made "Name-" a new character,
    -- with fresh profiles. Blank: the one realm this name is known on, else off this session)
    if type(guid) ~= "string" or guid == "" or secret(guid) then guid = nil end
    local function Other(u) return guid and type(u) == "table" and type(u.guid) == "string" and u.guid ~= guid end
    local key
    if realm == "" then
        local found, realms, n = nil, {}, 0
        for k, u in pairs(p.use) do
            local r = type(k) == "string" and k:sub(1, #name + 1) == name .. "-" and k:sub(#name + 2)
            if r and r ~= "" and not Other(u) then
                if found then found = false else found = r end
            end
            local any = type(k) == "string" and k:match("^[^-]+%-(.+)$")
            if any and not any:find("^Player%-") and not realms[any] then realms[any] = true; n = n + 1 end
        end
        if found then
            realm = found
        elseif found == nil and guid and n == 1 then
            -- (a character new to profiles: the one realm this account plays on; a same
            -- name already there with another GUID: keyed by its own GUID)
            realm = next(realms)
            if Other(p.use[name .. "-" .. realm]) then key = name .. "-" .. guid end
        else
            KeepNew()
            state.note = "Profiles: off this session (no realm yet)"
            return false
        end
    end
    -- (a character keyed with a blank realm by an older version: it was this one)
    p.use[name .. "-"] = nil
    key = key or (name .. "-" .. realm)
    state.key, state.name, state.class = key, name, class
    P.Register(key, class)
    -- (once: the account parts frozen as they were, the backup)
    if not p.version then
        p.before = { feel = TakeFeel(h), bars = TakeBars(GamepadCompanionDB) }
        p.version = 1
    end
    if type(h.learned) ~= "table" then h.learned = {} end
    if type(h.ui) ~= "table" then
        h.ui = {}
        if type(GamepadCompanionDB) == "table" then for _, k in ipairs(P.UI_KEYS) do h.ui[k] = GamepadCompanionDB[k] end end
    end
    local use = p.use[key]
    if type(use) ~= "table" or not (p.controls[use.controls] and p.feel[use.feel]) then
        use = type(use) == "table" and use or {}
        local char = GamepadCompanionCharDB
        local existing = not Stub(char) and not char.fresh
        if existing then
            -- an existing character: its own tables and the account parts as they were
            p.beforeChar[key] = p.beforeChar[key] or Copy(char)
            char.profiled, char.fresh = nil, nil
            local vibration = char.vibration
            char.vibration = nil
            -- (its own Feel if it played unprofiled and nobody pointed since, else the snapshot)
            local live = not h.liveOwner and type(h.events) == "table" and next(h.events) ~= nil
            local feel = (live and TakeFeel(h)) or Copy(p.before.feel) or {}
            feel.vibration = type(vibration) == "table" and vibration or {}
            -- (learned timings join the account's, the first one known kept)
            for _, k in ipairs(P.LEARNED) do
                local mine = feel.vibration[k]
                if type(mine) == "table" then
                    if type(h.learned[k]) ~= "table" then h.learned[k] = {} end
                    for kk, v in pairs(mine) do if h.learned[k][kk] == nil then h.learned[k][kk] = v end end
                end
                feel.vibration[k] = nil
            end
            if not p.controls[use.controls] then
                use.controls = Free("controls", name)
                p.controls[use.controls] = { char = char, bars = Copy(p.before.bars) }
            end
            if not p.feel[use.feel] then
                use.feel = Free("feel", name)
                p.feel[use.feel] = feel
            end
            state.note = "Profile: " .. use.feel
        else
            -- a new character: its class's start, else Recommended (Feel) and fresh (Controls)
            if not p.controls[use.controls] then
                local start = class and p.startControls[class]
                local from = start and p.controls[start]
                use.controls = Free("controls", name)
                p.controls[use.controls] = from and Copy(from) or { char = { version = 1 }, bars = Copy(p.before.bars) }
                if from then state.note = "Controls: " .. use.controls .. " · from " .. start end
            end
            if not p.feel[use.feel] then
                local start = class and p.startFeel[class]
                local from = start and p.feel[start]
                use.feel = Free("feel", name)
                p.feel[use.feel] = from and Copy(from) or P.Recommended(class)
                state.note = "Feel: " .. use.feel .. " · from " .. (from and start or "Recommended")
            end
        end
        p.use[key] = use
    end
    if guid and not use.guid then use.guid = guid end
    DayCopies(use)
    P.Point(use)
    return true
end

-- The class layer (ClassLayer.lua): the live char's parts as stored (a copy; the live untouched)
function P.StoredChar()
    local CL = ns.ClassLayer
    if CL and state.layer then return CL.Stored(GamepadCompanionCharDB, state.layer) end
    return Copy(GamepadCompanionCharDB)
end

-- The class layer on the pointed char: migrated once the spellbook is read (ClassLayer.lua), then
-- the effective tables live (the tables the modules held refilled in place)
local function LayerOn(controls, name)
    local CL = ns.ClassLayer
    state.layer = nil
    if not (CL and state.class) then return end
    -- (a fault here never stops the pointing: the profile as stored, no layer this time)
    local ok, err = pcall(function()
        if not CL.Migrated(controls.char) then
            local others = {}
            for n, c in pairs(P.DB().controls) do
                if n ~= name and type(c) == "table" and type(c.char) == "table" then others[#others + 1] = c.char end
            end
            CL.Migrate(controls.char, state.class, others)
        end
        state.layer = CL.Resolve(controls.char, state.class, state.layerLive)
    end)
    if not ok then state.layer, state.layerError = nil, err end
end

-- The live places become the profiles' tables
function P.Point(use)
    local h, p = HDB(), P.DB()
    local controls, feel = p.controls[use.controls], p.feel[use.feel]
    if type(controls.char) ~= "table" then controls.char = { version = 1 } end
    if type(feel.vibration) ~= "table" then feel.vibration = {} end
    controls.char.profiled = nil
    GamepadCompanionCharDB = controls.char
    LayerOn(controls, use.controls)
    controls.char.vibration = feel.vibration
    for _, k in ipairs(P.LEARNED) do
        if type(h.learned[k]) ~= "table" then h.learned[k] = {} end
        feel.vibration[k] = h.learned[k]
    end
    local bars = Copy(controls.bars) or {}
    for _, k in ipairs(P.UI_KEYS) do bars[k] = h.ui[k] end
    GamepadCompanionDB = next(bars) and bars or nil
    for _, k in ipairs(P.FEEL_TABLES) do
        if type(feel[k]) ~= "table" then feel[k] = {} end
        h[k] = feel[k]
    end
    for _, k in ipairs(P.FEEL_VALUES) do h[k] = feel[k] end
    for _, n in ipairs(P.FEEL_NESTED) do
        if type(h[n[1]]) ~= "table" then h[n[1]] = {} end
        if type(feel[n[3]]) ~= "table" then feel[n[3]] = {} end
        h[n[1]][n[2]] = feel[n[3]]
    end
    h.liveOwner = state.key
    state.use, state.controls, state.feel = use, controls, feel
    state.pointed = true
end

-- Logout: the profiles keep what changed; the live places let go
function P.Release()
    if not state.pointed then return end
    local h = HDB()
    local controls, feel = state.controls, state.feel
    -- (a module may have replaced a table: keep the live one)
    -- (never a stub or a fresh file over the profile's buttons)
    local live = GamepadCompanionCharDB
    if not Stub(live) then controls.char = live end
    -- (the class layer: what changed routed, the stored form back)
    if state.layer and ns.ClassLayer then
        state.layerLive = ns.ClassLayer.Split(controls.char, state.layer)
        state.layer = nil
    end
    local vibration = type(controls.char.vibration) == "table" and controls.char.vibration or feel.vibration
    feel.vibration = vibration
    controls.char.vibration = nil
    for _, k in ipairs(P.LEARNED) do
        if type(vibration[k]) == "table" then h.learned[k] = vibration[k] end
        vibration[k] = nil
    end
    GamepadCompanionCharDB = { profiled = 1 }
    if type(GamepadCompanionDB) == "table" then
        for _, k in ipairs(P.UI_KEYS) do h.ui[k] = GamepadCompanionDB[k] end
        controls.bars = TakeBars(GamepadCompanionDB)
    end
    GamepadCompanionDB = nil
    for _, k in ipairs(P.FEEL_TABLES) do
        if type(h[k]) == "table" then feel[k] = h[k] end
        h[k] = nil
    end
    for _, k in ipairs(P.FEEL_VALUES) do feel[k] = h[k]; h[k] = nil end
    for _, n in ipairs(P.FEEL_NESTED) do
        local parent = h[n[1]]
        if type(parent) == "table" then
            if type(parent[n[2]]) == "table" then feel[n[3]] = parent[n[2]] end
            parent[n[2]] = nil
        end
    end
    h.liveOwner = nil
    state.pointed = false
end

---------------------------------------------------------------------------
-- A character's own history (GamepadCompanionStateDB, per character): never in a profile.
-- Once per character: what the profile in use holds of it moves there, only for the
-- character whose profile it is (named after it; named after nobody: the first to log in)
---------------------------------------------------------------------------
P.HISTORY = { "navLog", "flightLast", "flightProbe", "flightNow", "fishJournal", "gatherJournal", "fishingWeapons",
    "chatChannels", "padZoom", "nodeKinds" }
P.STATE_VERSION = 1

function P.StateDB()
    if type(GamepadCompanionStateDB) ~= "table" then GamepadCompanionStateDB = {} end
    return GamepadCompanionStateDB
end

-- Is a Controls profile named after me (or after no other character): its history mine
function P.HistoryMine(profile, me)
    if type(profile) ~= "string" or type(me) ~= "string" then return false end
    if profile == me or profile:match("^(.-) %d+$") == me then return true end
    local names = {}
    for key in pairs(P.Characters()) do names[P.CharName(key)] = true end
    for key in pairs(P.DB().use) do names[P.CharName(key)] = true end
    for n in pairs(names) do
        if n ~= me and (profile == n or profile:match("^(.-) %d+$") == n) then return false end
    end
    return true
end

-- The move (once per character): true when something moved
function P.MoveState()
    local st = P.StateDB()
    if st.version then return false end
    local from
    if state.pointed and state.controls then
        if P.HistoryMine(state.use and state.use.controls, state.name) then from = state.controls.char end
    elseif type(GamepadCompanionCharDB) == "table" and not Stub(GamepadCompanionCharDB) then
        -- (profiles off: the file is this character's own)
        from = GamepadCompanionCharDB
    else
        return false   -- (nothing to decide from this session: the next one)
    end
    st.version = P.STATE_VERSION
    if type(from) ~= "table" then return false end
    local moved = false
    for _, k in ipairs(P.HISTORY) do
        if from[k] ~= nil then
            if st[k] == nil then st[k] = from[k] end
            from[k] = nil
            moved = true
        end
    end
    return moved
end

---------------------------------------------------------------------------
-- The menu's actions (a change of the profile in use switches live)
---------------------------------------------------------------------------
function P.Current(kind) return state.use and state.use[kind] end
function P.Names(kind)
    local list = {}
    for name in pairs(P.DB()[kind]) do list[#list + 1] = name end
    table.sort(list)
    return list
end

-- Used by any character
function P.InUse(kind, name)
    for _, use in pairs(P.DB().use) do if use[kind] == name then return true end end
    return false
end

-- A character key's name: "Alberich-Noir" and "Alberich-Player-1-A" are Alberich
function P.CharName(key)
    if type(key) ~= "string" then return "?" end
    return key:match("^([^-]+)%-") or key
end

-- The characters using a profile: { key, name, class, here } (this character first, then by name)
function P.Users(kind, name)
    local list, chars = {}, P.Characters()
    for key, use in pairs(P.DB().use) do
        if type(use) == "table" and use[kind] == name then
            local c = chars[key]
            list[#list + 1] = { key = key, name = P.CharName(key), class = type(c) == "table" and c.class or nil,
                here = key == state.key }
        end
    end
    table.sort(list, function(a, b)
        if a.here ~= b.here then return a.here end
        if a.name ~= b.name then return a.name < b.name end
        return a.key < b.key
    end)
    return list
end

-- This character's name and class (nil: no profile this session)
function P.Me() return state.name, state.class end

-- What new characters of a class start with (nil: Recommended for Feel, empty for Controls)
function P.Start(kind, class)
    local p = P.DB()
    local start = kind == "feel" and p.startFeel or p.startControls
    local name = class and start[class]
    return name and p[kind][name] and name or nil
end
function P.SetStart(kind, class, name)
    local p = P.DB()
    if type(class) ~= "string" or (name ~= nil and not p[kind][name]) then return false end
    local start = kind == "feel" and p.startFeel or p.startControls
    start[class] = name
    return true
end
-- The classes with a start profile of either kind
function P.StartClasses()
    local p, seen, list = P.DB(), {}, {}
    for _, start in ipairs({ p.startControls, p.startFeel }) do
        for class in pairs(start) do
            if type(class) == "string" and not seen[class] then seen[class] = true; list[#list + 1] = class end
        end
    end
    table.sort(list)
    return list
end

-- (the game refuses ReloadUI from a pick made with the pad: not a hardware click,
-- ADDON_ACTION_BLOCKED. A StaticPopup of ours taints Blizzard's gamepad popup path
-- (SetPreferredGamepadInteractTarget forbidden, 2026-12-06): no popup, no ReloadUI.
-- The menu says "Reload to apply" and the player types /reload.)
local function Reload()
    state.needsReload = true
    if P.reload then return P.reload() end
end

local function Busy() return InCombatLockdown and InCombatLockdown() end

-- Who hears a switch: fn(phase, kind), phase "before" (the old tables still live: stop,
-- give back) or "switched" (the new ones live: read again, apply); kind "controls",
-- "feel" or "all". order: lower first (Feel's data 10, Feel 20, Controls' data 30,
-- Controls 40, the window 90); the same order: as registered.
local listeners = {}
function P.OnSwitch(fn, order)
    if type(fn) ~= "function" then return false end
    listeners[#listeners + 1] = { fn = fn, order = tonumber(order) or 50, n = #listeners + 1 }
    table.sort(listeners, function(a, b)
        if a.order ~= b.order then return a.order < b.order end
        return a.n < b.n
    end)
    return true
end

-- A kind of switch touches this part
function P.Touches(kind, part) return kind == part or kind == "all" end

-- Every listener, each in its own pcall: ok, the failures ({ "error", ... })
function P.Fire(phase, kind)
    local failed = {}
    for _, l in ipairs(listeners) do
        local ok, err = pcall(l.fn, phase, kind)
        if not ok then failed[#failed + 1] = tostring(err) end
    end
    if #failed > 0 then state.failures = failed end
    return #failed == 0, failed
end

-- The live switch: the modules let go, the live places become the new tables, the
-- modules read again. change(): between (nothing live: a profile replaced). true, needsReload
local function Live(kind, change)
    local okBefore = P.Fire("before", kind)
    P.Release()
    if change then change() end
    P.Point(state.use)
    local okAfter = P.Fire("switched", kind)
    local needs = not (okBefore and okAfter)
    if needs then Reload() end
    return true, needs
end

-- Switch the profile in use: true, needsReload; "after combat" (queued); false (unknown)
function P.Switch(kind, name)
    if not (state.use and (kind == "controls" or kind == "feel") and P.DB()[kind][name]) then return false end
    if not state.pointed then
        state.use[kind] = name
        Reload()
        return true, true
    end
    if Busy() then
        state.queued = state.queued or {}
        state.queued[kind] = name
        return "after combat"
    end
    if state.queued then state.queued[kind] = nil end
    if state.use[kind] == name then return true, false end
    return Live(kind, function() state.use[kind] = name end)
end

function P.Use(kind, name) return P.Switch(kind, name) end

-- The spellbook read (SPELLS_CHANGED): a Controls profile in use not yet migrated to the class
-- layer is, live (the modules let go and read again); in a fight, after it. true: done now
function P.LayerAgain()
    local CL = ns.ClassLayer
    if not (CL and state.pointed and state.controls and state.class) then return false end
    if CL.Migrated(state.controls.char) or not CL.Ready() then return false end
    if Busy() then state.layerQueued = true; return false end
    state.layerQueued = nil
    Live("controls")
    return true
end

-- After the fight: the switches asked for in it
function P.RunQueued()
    local q = state.queued
    if not q or Busy() then return false end
    state.queued = nil
    for _, kind in ipairs({ "controls", "feel" }) do
        if q[kind] then P.Switch(kind, q[kind]) end
    end
    if P.onQueued then pcall(P.onQueued) end
    return true
end
function P.Queued(kind) return state.queued and state.queued[kind] or nil end

-- New: Recommended (Feel) or fresh (Controls), or a copy of a profile
function P.New(kind, name, from)
    local p = P.DB()
    name = Free(kind, name)
    if from then
        -- (the one in use: its live tables saved into it first; the same tables pointed again)
        if from == P.Current(kind) and state.pointed then P.Release(); P.Point(state.use or {}) end
        p[kind][name] = Copy(p[kind][from])
    elseif kind == "feel" then
        p[kind][name] = P.Recommended(state.class)
    else
        p[kind][name] = { char = { version = 1 }, bars = Copy(p.before and p.before.bars) }
    end
    return name
end

function P.Rename(kind, old, new)
    local p = P.DB()
    if not p[kind][old] or type(new) ~= "string" or new == "" or p[kind][new] then return false end
    p[kind][new], p[kind][old] = p[kind][old], nil
    for _, use in pairs(p.use) do if use[kind] == old then use[kind] = new end end
    for _, start in ipairs({ kind == "feel" and p.startFeel or p.startControls }) do
        for class, n in pairs(start) do if n == old then start[class] = new end end
    end
    return true
end

function P.Delete(kind, name)
    local p = P.DB()
    if not p[kind][name] or P.InUse(kind, name) then return false end
    P.Keep(kind, name, "deleted")
    p[kind][name] = nil
    local start = kind == "feel" and p.startFeel or p.startControls
    for class, n in pairs(start) do if n == name then start[class] = nil end end
    return true
end

-- Reset the one in use: Recommended (Feel), fresh (Controls). true, needsReload
function P.Reset(kind)
    local name = P.Current(kind)
    if not name or Busy() then return false end
    local p = P.DB()
    local function Fresh()
        P.Keep(kind, name, "reset")
        if kind == "feel" then p.feel[name] = P.Recommended(state.class)
        else p.controls[name] = { char = { version = 1 }, bars = Copy(p.before and p.before.bars) } end
    end
    if not state.pointed then
        Fresh()
        Reload()
        return true, true
    end
    -- (kept as it was live: the modules let go, the tables saved, then replaced)
    return Live(kind, Fresh)
end

-- New characters of this class start from it
function P.StartHere(kind, on)
    local p = P.DB()
    local start = kind == "feel" and p.startFeel or p.startControls
    if not state.class then return end
    start[state.class] = on and P.Current(kind) or nil
end
function P.IsStart(kind)
    local p = P.DB()
    local start = kind == "feel" and p.startFeel or p.startControls
    return state.class ~= nil and start[state.class] == P.Current(kind)
end

-- Back to the account as it was before profiles (the Feel and bars in use). true, needsReload
function P.Restore()
    local p = P.DB()
    if not (p.before and state.use) or Busy() then return false end
    local function Back()
        P.Keep("feel", state.use.feel, "restored")
        P.Keep("controls", state.use.controls, "restored")
        local feel = Copy(p.before.feel) or {}
        local old = p.feel[state.use.feel]
        feel.vibration = old and old.vibration or {}
        p.feel[state.use.feel] = feel
        p.controls[state.use.controls].bars = Copy(p.before.bars)
    end
    if not state.pointed then
        Back()
        Reload()
        return true, true
    end
    return Live("all", Back)
end

---------------------------------------------------------------------------
-- Share: a profile as a line of text, and back
---------------------------------------------------------------------------
local function Serialize(v)
    local t = type(v)
    if t == "string" then return string.format("%q", v) end
    if t == "number" or t == "boolean" then return tostring(v) end
    if t ~= "table" then return "nil" end
    local keys = {}
    for k in pairs(v) do keys[#keys + 1] = k end
    table.sort(keys, function(a, b) return tostring(a) < tostring(b) end)
    local parts = {}
    for _, k in ipairs(keys) do
        local ks = type(k) == "number" and ("[" .. k .. "]") or ("[" .. string.format("%q", k) .. "]")
        parts[#parts + 1] = ks .. "=" .. Serialize(v[k])
    end
    return "{" .. table.concat(parts, ",") .. "}"
end

function P.Export(kind, name)
    local p = P.DB()
    local t = Copy(p[kind][name])
    if not t then return nil end
    if kind == "controls" and state.pointed and P.Current(kind) == name and t.char then t.char = P.StoredChar() end
    if t.vibration then for _, k in ipairs(P.LEARNED) do t.vibration[k] = nil end end
    if t.char then t.char.vibration = nil end
    -- your own feels it uses go with it
    if kind == "feel" and type(HDB().feels) == "table" then
        local mine = {}
        local text = Serialize(t)
        for key, f in pairs(HDB().feels) do if text:find(key, 1, true) then mine[key] = Copy(f) end end
        if next(mine) then t.feels = mine end
    end
    return "GPC1:" .. kind .. ":" .. Serialize(t)
end

-- A shared text -> a new profile (its name), or nil, why
-- The body is read as data only, never run: a Lua table literal of strings,
-- numbers, booleans, nil and tables (what Serialize writes, plus the plain
-- forms a hand edit may use: name = value, list items, ' quotes, ; and a
-- trailing comma). Anything else (a call, an operator, a comment, a long
-- bracket) is refused. A bare name reads as nil, as the old sandboxed load did.
local ESCAPES = { a = "\a", b = "\b", f = "\f", n = "\n", r = "\r", t = "\t", v = "\v", ["\n"] = "\n", ["\r"] = "\n" }
local KEYWORDS = { ["true"] = true, ["false"] = false }
local MAX_DEPTH = 200
local function Parse(s)
    local pos, n = 1, #s
    local Value
    local function Fail() error("not data", 0) end
    local function Skip() pos = s:find("[^%s]", pos) or n + 1 end
    local function Str(q)
        local out = {}
        pos = pos + 1
        while true do
            local stop = s:find("[\\\n\r" .. q .. "]", pos)
            if not stop then Fail() end
            out[#out + 1] = s:sub(pos, stop - 1)
            local c = s:sub(stop, stop)
            if c == q then pos = stop + 1; return table.concat(out) end
            if c ~= "\\" then Fail() end   -- (a raw line break: an unfinished string)
            local e = s:sub(stop + 1, stop + 1)
            if e == "" then Fail() end
            local digits = s:match("^%d%d?%d?", stop + 1)
            if digits then
                local b = tonumber(digits)
                if b > 255 then Fail() end
                out[#out + 1] = string.char(b)
                pos = stop + 1 + #digits
            else
                if (e == "\n" and s:sub(stop + 2, stop + 2) == "\r") or (e == "\r" and s:sub(stop + 2, stop + 2) == "\n") then
                    pos = stop + 3
                else
                    pos = stop + 2
                end
                out[#out + 1] = ESCAPES[e] or e
            end
        end
    end
    local function Number()
        local num = s:match("^%.?%d[%w%.]*", pos)
        if not num then return nil end
        if num:find("[eE]$") then
            local tail = s:match("^[-+][%w]*", pos + #num)
            if tail then num = num .. tail end
        end
        local v = tonumber(num)
        if not v then Fail() end
        pos = pos + #num
        return v
    end
    local function Table(depth)
        if depth > MAX_DEPTH then Fail() end
        pos = pos + 1
        local t, i = {}, 0
        while true do
            Skip()
            local c = s:sub(pos, pos)
            if c == "}" then pos = pos + 1; return t end
            local key, keyed
            if c == "[" then
                pos = pos + 1
                Skip()
                if s:sub(pos, pos) == "[" or s:sub(pos, pos) == "=" then Fail() end   -- (a long bracket)
                key = Value(depth)
                Skip()
                if s:sub(pos, pos) ~= "]" then Fail() end
                pos = pos + 1
                Skip()
                if s:sub(pos, pos) ~= "=" then Fail() end
                pos = pos + 1
                if key == nil or key ~= key then Fail() end   -- (a nil or NaN key)
                keyed = true
            else
                local name, after = s:match("^([%a_][%w_]*)%s*()=", pos)
                if name and KEYWORDS[name] == nil and name ~= "nil" and s:sub(after + 1, after + 1) ~= "=" then
                    key, keyed = name, true
                    pos = after + 1
                end
            end
            local v = Value(depth)
            if keyed then t[key] = v else i = i + 1; t[i] = v end
            Skip()
            c = s:sub(pos, pos)
            if c == "," or c == ";" then pos = pos + 1
            elseif c ~= "}" then Fail() end
        end
    end
    Value = function(depth)
        Skip()
        local c = s:sub(pos, pos)
        if c == "{" then return Table(depth + 1) end
        if c == '"' or c == "'" then return Str(c) end
        if c == "-" then
            if s:sub(pos + 1, pos + 1) == "-" then Fail() end   -- (a comment)
            pos = pos + 1
            Skip()
            local v = Number()
            if v == nil then Fail() end
            return -v
        end
        local v = Number()
        if v ~= nil then return v end
        local name = s:match("^[%a_][%w_]*", pos)
        if not name then Fail() end
        pos = pos + #name
        if KEYWORDS[name] ~= nil then return KEYWORDS[name] end
        -- nil, or a bare name (nil in the old empty sandbox); never followed by a call or an index
        Skip()
        local nxt = s:sub(pos, pos)
        if nxt == "(" or nxt == "." or nxt == ":" or nxt == "[" or nxt == "{" or nxt == '"' or nxt == "'" then Fail() end
        return nil
    end
    local v = Value(0)
    Skip()
    if s:sub(pos, pos) == ";" then pos = pos + 1; Skip() end
    if pos <= n then Fail() end
    return v
end
P.Parse = function(s) local ok, v = pcall(Parse, s); if ok then return v end return nil end

function P.Import(text, name)
    if type(text) ~= "string" then return nil, "Not a profile" end
    local kind, body = text:match("^%s*GPC1:(%a+):(.+)$")
    if not (kind == "feel" or kind == "controls") then return nil, "Not a profile" end
    local t = P.Parse(body)
    if type(t) ~= "table" then return nil, "Not a profile" end
    if t.feels then
        local feels = HDB().feels
        if type(feels) == "table" then for key, f in pairs(t.feels) do if feels[key] == nil then feels[key] = f end end end
        t.feels = nil
    end
    name = Free(kind, name or "Shared")
    P.DB()[kind][name] = t
    return name, kind
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local frame = CreateFrame("Frame")
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("PLAYER_LOGIN")
frame:RegisterEvent("PLAYER_REGEN_ENABLED")
frame:RegisterEvent("SPELLS_CHANGED")
frame:SetScript("OnEvent", function(_, event, arg)
    if event == "ADDON_LOADED" and arg == ADDON then
        P.MarkNewInstall()
        local name = UnitName and UnitName("player")
        local realm = GetRealmName and GetRealmName()
        local _, class = nil, nil
        if UnitClass then _, class = UnitClass("player") end
        local guid = UnitGUID and UnitGUID("player")
        local ok, err = pcall(P.Load, name, realm, class, guid)
        if not ok then state.note = "Profiles: off this session"; state.error = err end
        pcall(P.MoveState)
    elseif event == "SPELLS_CHANGED" then
        if ns.ClassLayer then ns.ClassLayer.BookRead() end
        pcall(P.LayerAgain)
    elseif event == "PLAYER_REGEN_ENABLED" then
        if state.queued then P.RunQueued() end
        if state.layerQueued then pcall(P.LayerAgain) end
    elseif event == "PLAYER_LOGIN" and not state.logout then
        -- (registered now, so it runs after every module's own logout work)
        state.logout = CreateFrame("Frame")
        state.logout:RegisterEvent("PLAYER_LOGOUT")
        state.logout:SetScript("OnEvent", function() P.Release() end)
        -- who plays, for WoW Helper: at login (race, sex and faction known by now), then every
        -- 30 s (a WoW Helper started later learns it too)
        if state.key then P.Register(state.key, state.class) end
        if C_Timer and C_Timer.After then
            C_Timer.After(3, P.SendWho)
            if C_Timer.NewTicker then C_Timer.NewTicker(30, P.SendWho) end
        end
    end
end)
