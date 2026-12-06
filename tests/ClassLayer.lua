-- Class spells per class (ClassLayer.lua, Profiles.lua): a Controls profile's shared slots hold
-- no class spell; each class's spells sit in char.classKeys[CLASS]. Migration (the shared spells
-- to the owner class, once), resolution (class layer over shared; a shared spell not known:
-- empty), assignment routing (a spell to the class layer, anything else to the shared slot and
-- that slot cleared in the class layer), a second class on the same profile, live switching.
-- lua5.1 tests/ClassLayer.lua <addon folder>
local root = arg and arg[1] or "."
local failures, checks = 0, 0
local function check(ok, label)
    checks = checks + 1
    if not ok then failures = failures + 1; io.write("FAIL: " .. label .. "\n") end
end
local function eq(a, b, label) check(a == b, label .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")") end
local function Copy(v)
    if type(v) ~= "table" then return v end
    local t = {}
    for k, x in pairs(v) do t[k] = Copy(x) end
    return t
end
local function Same(a, b, path)
    path = path or ""
    if type(a) ~= type(b) then return false, path end
    if type(a) ~= "table" then return a == b, path end
    for k, v in pairs(a) do local ok, p = Same(v, b[k], path .. "." .. tostring(k)); if not ok then return false, p end end
    for k in pairs(b) do if a[k] == nil then return false, path .. "." .. tostring(k) end end
    return true
end

-- Frames ------------------------------------------------------------------------
local created, methods = {}, {}
local function new(kind, name, parent)
    local f = setmetatable({ kind = kind, name = name, parent = parent, scripts = {}, shown = true, points = {},
        attributes = {}, events = {} }, { __index = function(_, key)
        if methods[key] then return methods[key] end
        if type(key) == "string" and key:match("^%u") then return function() end end
    end })
    created[#created + 1] = f
    if name then _G[name] = f end
    return f
end
function methods:SetScript(key, callback) self.scripts[key] = callback end
function methods:GetScript(key) return self.scripts[key] end
function methods:HookScript(key, callback)
    local previous = self.scripts[key]
    self.scripts[key] = function(...) if previous then previous(...) end; callback(...) end
end
function methods:CreateFontString() return new("FontString", nil, self) end
function methods:CreateTexture() return new("Texture", nil, self) end
function methods:IsShown() return self.shown end
function methods:Show() self.shown = true end
function methods:Hide() self.shown = false end
function methods:SetAttribute(key, value) self.attributes[key] = value end
function methods:GetAttribute(key) return self.attributes[key] end
function methods:GetName() return self.name end
function methods:RegisterEvent(e) self.events[e] = true end
function methods:RegisterUnitEvent(e) self.events[e] = true end
function methods:GetWidth() return 0 end
function methods:GetHeight() return 0 end
function CreateFrame(kind, name, parent) return new(kind, name, parent) end
UIParent = new("Frame", "UIParent")
UISpecialFrames, SlashCmdList = {}, {}

-- Game -------------------------------------------------------------------------
local combat = false
local cvars = { GamePadEmulateCtrl = "none" }
InCombatLockdown = function() return combat end
GetTime = function() return 100 end
GetCVar = function(n) return cvars[n] end
SetCVar = function(n, v) cvars[n] = tostring(v) end
C_CVar = { GetCVar = GetCVar, SetCVar = SetCVar }
function print() end
function wipe(t) for k in pairs(t) do t[k] = nil end; return t end
function hooksecurefunc() end
local timers = {}
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end, NewTicker = function() return { Cancel = function() end } end }
local function RunTimers() local list = timers; timers = {}; for _, fn in ipairs(list) do pcall(fn) end end
function SecureHandlerWrapScript() end
function SetOverrideBinding() end
function SetOverrideBindingClick() end
function ClearOverrideBindings() end
function GetBindingAction() return "" end
function GetBindingKey() end
C_KeyBindings = { GetBindingByKey = function() end }
C_GamePad = { GetActiveDeviceID = function() return 1 end, ButtonBindingToIndex = function() return 0 end,
    GetDeviceMappedState = function() return { labelStyle = "Shapes", sticks = {}, buttons = {} } end,
    GetDeviceRawState = function() return { vendorID = 1356, productID = 3302 } end,
    GetConfig = function() end, SetConfig = function() end, DeleteConfig = function() end, ApplyConfigs = function() end }
InputUtil = { IsGamepadUIEnabled = function() return true end }
GamepadMode = { FrameControlsManager = { isUIFocused = false } }
GamepadSharedUtility = { InputBindingManager = { IsOnlyCoreBindingSetActive = function() return true end } }
GetMacroInfo = function() end
GetNumMacros = function() return 0, 0 end
GetMacroIndexByName = function() return 0 end
GetRealmName = function() return "Noir" end
time = function() return 1000000 end

-- Spells: the ones this character knows (nil: every spell known)
local known
IsPlayerSpell = function(id) if known == nil then return true end return known[id] == true end

-- The account: Main (Tester the paladin's, Mime the warrior uses it too), B --------------------
local function Account()
    local main = { char = { version = 1,
        keys = { PAD5 = { base = "spell:1", lt = "text:/wave" }, PADFORWARD = { base = "text:/dance" } },
        gestures = { [1] = "spell:7", [2] = "text:/bow" },
        touch = { enabled = true, touchActions = { base = { r1c1 = "spell:5", r1c2 = "text:/cheer" } } },
        slotMacros = { ["gpc:s:8"] = "spell:8", ["gpc:q:food"] = "quick:food" },
        padBars = { on = true, stance = { [1] = 73, [2] = 85 } },
        navLog = { "a", "b" }, fishJournal = { outings = { 1 }, outing = { n = 3 } } }, bars = { version = 2 } }
    local b = { char = { version = 1, keys = { PAD5 = { base = "spell:2" } } }, bars = { version = 2 } }
    GamepadCompanionHapticsDB = { version = 8, profiles = { version = 1, before = { feel = {}, bars = {} },
        controls = { Main = main, B = b },
        feel = { Calm = { events = {}, vibration = {} } },
        use = { ["Tester-Noir"] = { controls = "Main", feel = "Calm", guid = "Player-1-A" },
            ["Mime-Noir"] = { controls = "Main", feel = "Calm", guid = "Player-1-B" } },
        startControls = {}, startFeel = {}, beforeChar = {}, kept = {} }, learned = {}, ui = {},
        characters = { ["Tester-Noir"] = { n = 1, class = "PALADIN" } } }
end

local bookTabs = 4   -- (the spellbook as GetNumSpellTabs reads it at load)
local FILES = { "Profiles.lua", "ClassLayer.lua", "Model.lua", "Shared.lua", "Core.lua", "Haptics.lua", "TouchModel.lua",
    "SlotMacros.lua", "Touchpad.lua", "Keys.lua", "Gestures.lua" }
local ns
local states = {}   -- (each character's own GamepadCompanionStateDB)
-- A session: the files loaded fresh, the character logged in
local function Login(name, class, guid)
    if ns then states[ns.Profiles.Me() or "?"] = GamepadCompanionStateDB end
    GamepadCompanionStateDB = states[name]
    for i = #created, 1, -1 do created[i] = nil end
    UnitName = function() return name end
    UnitClass = function() return class:sub(1, 1) .. class:sub(2):lower(), class end
    UnitGUID = function() return guid end
    GetNumSpellTabs = function() return bookTabs end
    GamepadCompanionDB = nil
    GamepadCompanionCharDB = { profiled = 1 }
    GamepadCompanionTouchDB = { split = {} }
    ns = {}
    for _, file in ipairs(FILES) do assert(loadfile(root .. "/" .. file))("GamepadCompanion", ns) end
    ns.Profiles.reload = function() end
    local function Fire(event, arg)
        for _, f in ipairs(created) do
            if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, arg) end
        end
    end
    Fire("ADDON_LOADED", "GamepadCompanion")
    Fire("PLAYER_LOGIN")
    Fire("PLAYER_ENTERING_WORLD")
    RunTimers()
    return Fire
end

-- 0. the resolver on its own -------------------------------------------------------------------
do
    local cns = {}
    assert(loadfile(root .. "/ClassLayer.lua"))("GamepadCompanion", cns)
    local CL = cns.ClassLayer
    check(CL.IsSpell("spell:12") and not CL.IsSpell("item:3") and not CL.IsSpell(nil), "IsSpell")
    -- (the spellbook: not read yet, then read)
    GetNumSpellTabs = nil
    check(not CL.Ready(), "Ready: no spell tabs, no SPELLS_CHANGED: not yet")
    GetNumSpellTabs = function() return 0 end
    check(not CL.Ready(), "Ready: no spell tabs yet")
    known = { [1] = true }
    check(CL.Known("spell:2"), "Known: the spellbook not read yet counts as known")
    local early = { keys = { PAD5 = { base = "spell:1" } } }
    check(not CL.Migrate(early, "PALADIN"), "migrate: never before the spellbook is read")
    eq(early.keys.PAD5.base, "spell:1", "migrate: nothing moved early")
    GetNumSpellTabs = function() return 4 end
    check(CL.Ready(), "Ready: spell tabs there")
    GetNumSpellTabs = nil
    CL.BookRead()
    check(CL.Ready(), "Ready: SPELLS_CHANGED seen")
    check(CL.Known("spell:1") and not CL.Known("spell:2"), "Known: IsPlayerSpell")
    check(CL.Known("text:/wave"), "Known: not a spell")
    local was = IsPlayerSpell
    IsPlayerSpell = function() error("secret") end
    check(CL.Known("spell:2"), "Known: unreadable counts as known")
    IsPlayerSpell = nil
    check(CL.Known("spell:2"), "Known: no API counts as known")
    IsPlayerSpell = was
    known = nil
    -- a char migrated: only spells (and the stance bar) move, the rest stays
    local char = { keys = { PAD5 = { base = "spell:1", lt = "text:/wave" } }, padBars = { on = true, stance = { [1] = 73 } } }
    check(CL.Migrate(char, "PALADIN"), "migrate: done")
    eq(char.keys.PAD5.base, nil, "migrate: the spell left the shared slot")
    eq(char.keys.PAD5.lt, "text:/wave", "migrate: the rest stays shared")
    eq(char.classKeys.PALADIN.keys.PAD5.base, "spell:1", "migrate: the spell in the class layer")
    eq(char.classKeys.PALADIN.padBars.stance[1], 73, "migrate: the stance bar in the class layer")
    eq(char.padBars.on, true, "migrate: the bars' switch stays shared")
    eq(next(char.padBars.stance), nil, "migrate: no stance bar shared")
    check(not CL.Migrate(char, "WARRIOR"), "migrate: once")
    check(not CL.Migrate({}, nil), "migrate: no class, waits")
    -- a spell not known here: the one other class holding it in another profile's layer, else shared
    known = { [1] = true }
    local other = { classKeys = { PALADIN = { keys = { PAD5 = { base = "spell:2" } }, padBars = { stance = { [1] = 73 } } } } }
    local clone = { keys = { PAD5 = { base = "spell:2" }, PADSOCIAL = { base = "spell:3" }, PADSYSTEM = { base = "spell:1" } },
        padBars = { stance = { [1] = 73, [2] = 40 } } }
    check(CL.Migrate(clone, "WARRIOR", { other }), "clone: migrated")
    eq(clone.classKeys.PALADIN.keys.PAD5.base, "spell:2", "clone: an unknown spell to the class holding it")
    eq(clone.keys.PADSOCIAL.base, "spell:3", "clone: an unknown spell nobody holds stays shared")
    eq(clone.classKeys.WARRIOR.keys.PADSYSTEM.base, "spell:1", "clone: a known spell to my class")
    eq(clone.classKeys.PALADIN.padBars.stance[1], 73, "clone: the same stance value to the class holding it")
    eq(clone.classKeys.WARRIOR.padBars.stance[2], 40, "clone: another stance value mine")
    eq(CL.Holder({ other, { classKeys = { MAGE = { keys = { PAD5 = { base = "spell:2" } } } } } }, { "keys", "PAD5", "base" }, "spell:2", "WARRIOR"),
        nil, "Holder: two classes hold it: none")
    known = nil
    -- an unknown shared spell: empty here, kept in the shared slot
    char.keys.PADSYSTEM = { base = "spell:99" }
    known = { [1] = true }
    local st = CL.Resolve(char, "WARRIOR")
    eq(char.keys.PADSYSTEM and char.keys.PADSYSTEM.base, nil, "unknown shared spell: shown empty")
    eq(char.keys.PAD5.base, nil, "another class: the paladin's spell not here")
    eq(char.keys.PAD5.lt, "text:/wave", "another class: the shared slot here")
    local stored = CL.Stored(char, st)
    eq(stored.keys.PADSYSTEM.base, "spell:99", "unknown shared spell: kept when stored")
    CL.Split(char, st)
    eq(char.keys.PADSYSTEM.base, "spell:99", "unknown shared spell: kept after the release")
    known = nil
end
io.write("PASS: resolver: migrate, owner, known, unknown kept\n")

-- 1. Tester (paladin) logs in: migrated, the spells live ----------------------------------------
Account()
local Fire = Login("Tester", "PALADIN", "Player-1-A")
local P, Keys, G, Touch = ns.Profiles, ns.Keys, ns.Gestures, ns.Touch
local p = P.DB()
local main = p.controls.Main
check(P.state.pointed, "pointed")
eq(main.char.classLayer, 1, "Main migrated")
eq(Keys.Get("PAD5", "base"), "spell:1", "live: the class's spell on PAD5")
eq(Keys.Get("PAD5", "lt"), "text:/wave", "live: the shared PAD5 L2")
eq(G.Get(1), "spell:7", "live: the class's gesture")
eq(Touch.Settings().touchActions.base.r1c1, "spell:5", "live: the class's touch zone")
eq(GamepadCompanionCharDB.padBars.stance[1], 73, "live: the class's stance bar")
eq(ns.SlotMacros.ActionFor("gpc:s:8"), "spell:8", "live: the class's slot macro")
local stored = P.StoredChar()
eq(stored.keys.PAD5.base, nil, "stored: no spell in the shared slot")
eq(stored.classKeys.PALADIN.keys.PAD5.base, "spell:1", "stored: the spell in the paladin layer")
eq(stored.classKeys.PALADIN.gestures[1], "spell:7", "stored: gesture spell in the layer")
eq(stored.classKeys.PALADIN.touch.touchActions.base.r1c1, "spell:5", "stored: zone spell in the layer")
eq(stored.classKeys.PALADIN.slotMacros["gpc:s:8"], "spell:8", "stored: slot macro spell in the layer")
eq(stored.slotMacros["gpc:q:food"], "quick:food", "stored: a plain slot macro shared")
eq(stored.classKeys.PALADIN.padBars.stance[2], 85, "stored: stance bar in the layer")
eq(stored.touch.touchActions.base.r1c2, "text:/cheer", "stored: a plain zone shared")
local shared = P.Parse((P.Export("controls", "Main")):match("^GPC1:controls:(.+)$"))
eq(shared.char.keys.PAD5.base, nil, "share: no spell in the shared slot")
eq(shared.char.classKeys.PALADIN.keys.PAD5.base, "spell:1", "share: the class layer with it")

-- 2. assignment routing -------------------------------------------------------------------------
Keys.Set("PADSOCIAL", "base", "spell:9")        -- a spell on an empty key
Keys.Set("PADFORWARD", "base", "spell:10")            -- a spell over a shared action
Keys.Set("PAD5", "base", "text:/sit")           -- an action over the class's spell
G.Set(1, nil)                                   -- the class's gesture cleared
Keys.Set("PAD5", "lt", nil)                     -- a shared slot cleared
P.Release()
local c = main.char
eq(c.classKeys.PALADIN.keys.PADSOCIAL.base, "spell:9", "spell assigned: the class layer")
check(c.keys.PADSOCIAL == nil or c.keys.PADSOCIAL.base == nil, "spell assigned: nothing shared")
eq(c.classKeys.PALADIN.keys.PADFORWARD.base, "spell:10", "spell over shared: the class layer")
eq(c.keys.PADFORWARD.base, "text:/dance", "spell over shared: the shared slot keeps its action")
eq(c.keys.PAD5.base, "text:/sit", "action over spell: the shared slot")
eq(c.classKeys.PALADIN.keys.PAD5 and c.classKeys.PALADIN.keys.PAD5.base, nil, "action over spell: cleared in the layer")
eq(c.classKeys.PALADIN.gestures[1], nil, "gesture cleared: gone from the layer")
eq(c.gestures[1], nil, "gesture cleared: nothing shared")
eq(c.keys.PAD5.lt, nil, "shared slot cleared")
eq(c.gestures[2], "text:/bow", "untouched: the shared gesture stays")
P.Point(P.state.use)
eq(Keys.Get("PADFORWARD", "base"), "spell:10", "pointed again: the spell over the shared action")
eq(Keys.Get("PADSOCIAL", "base"), "spell:9", "pointed again: the new spell")

-- 3. history moved out of the profile (Tester's: named after nobody, first to log in) ------------
eq(GamepadCompanionStateDB.navLog[2], "b", "history: the nav log moved to the character")
eq(GamepadCompanionStateDB.fishJournal.outing.n, 3, "history: the fishing outing moved")
eq(main.char.navLog, nil, "history: gone from the profile")

-- 4. live switch keeps working -------------------------------------------------------------------
local ok, needs = P.Switch("controls", "B")
check(ok == true and needs == false, "switch to B: live")
eq(p.controls.B.char.classLayer, 1, "B migrated at its first point")
eq(Keys.Get("PAD5", "base"), "spell:2", "on B: B's spell (now the paladin's)")
eq(Keys.Get("PADSOCIAL", "base"), nil, "on B: Main's spell not here")
Keys.Set("PADSYSTEM", "base", "spell:11")
ok, needs = P.Switch("controls", "Main")
check(ok == true and needs == false, "back to Main: live")
eq(Keys.Get("PADFORWARD", "base"), "spell:10", "back on Main: the layer's spell")
eq(Keys.Get("PAD5", "base"), "text:/sit", "back on Main: the shared action")
eq(Keys.Get("PADSYSTEM", "base"), nil, "back on Main: B's spell not here")
eq(p.controls.B.char.classKeys.PALADIN.keys.PADSYSTEM.base, "spell:11", "B kept its new spell in its layer")
-- (a copy of the one in use mid-session: the modules' tables stay live)
local made = P.New("controls", "Copy", "Main")
eq(p.controls[made].char.classKeys.PALADIN.keys.PADFORWARD.base, "spell:10", "copy: the class layer with it")
Keys.Set("PADLSTICK", "base", "spell:12")
eq(Keys.Get("PADLSTICK", "base"), "spell:12", "after a copy: a set still live")
P.Release()
eq(main.char.classKeys.PALADIN.keys.PADLSTICK.base, "spell:12", "after a copy: a set still saved")
P.Point(P.state.use)
local snap = Copy(main)
P.Release(); P.Point(P.state.use)
local same, where = Same(snap, main)
check(same, "release and point again: nothing changes (" .. tostring(where) .. ")")

-- 5. Mime (warrior) on the same profile: shared slots, none of the paladin's spells ------------
P.Release()
Login("Mime", "WARRIOR", "Player-1-B")
P, Keys, G, Touch = ns.Profiles, ns.Keys, ns.Gestures, ns.Touch
p = P.DB()
main = p.controls.Main
eq(P.Current("controls"), "Main", "Mime on Main")
eq(Keys.Get("PAD5", "base"), "text:/sit", "warrior: the shared action")
eq(Keys.Get("PADFORWARD", "base"), "text:/dance", "warrior: the shared action under the paladin's spell")
eq(Keys.Get("PADSOCIAL", "base"), nil, "warrior: the paladin's spell not here")
eq(G.Get(2), "text:/bow", "warrior: the shared gesture")
eq(Touch.Settings().touchActions.base.r1c1, nil, "warrior: the paladin's zone spell not here")
eq(Touch.Settings().touchActions.base.r1c2, "text:/cheer", "warrior: the shared zone")
check(GamepadCompanionCharDB.padBars.stance[1] == nil, "warrior: no paladin stance bar")
eq(ns.SlotMacros.ActionFor("gpc:s:8"), nil, "warrior: the paladin's slot macro not here")
check(GamepadCompanionStateDB == nil or GamepadCompanionStateDB.navLog == nil, "warrior: Tester's history not here")
Keys.Set("PADSOCIAL", "base", "spell:20")
Keys.Set("PADFORWARD", "lt", "text:/roar")
P.Release()
eq(main.char.classKeys.WARRIOR.keys.PADSOCIAL.base, "spell:20", "warrior's spell: the warrior layer")
eq(main.char.classKeys.PALADIN.keys.PADSOCIAL.base, "spell:9", "the paladin's spell on the same key kept")
eq(main.char.keys.PADFORWARD.lt, "text:/roar", "warrior's action: shared")

-- 6. Tester again: his spells, the warrior's shared action ---------------------------------------
Login("Tester", "PALADIN", "Player-1-A")
P, Keys = ns.Profiles, ns.Keys
eq(Keys.Get("PADSOCIAL", "base"), "spell:9", "paladin again: his spell")
eq(Keys.Get("PADFORWARD", "lt"), "text:/roar", "paladin again: the warrior's shared action")
eq(Keys.Get("PADFORWARD", "base"), "spell:10", "paladin again: his spell over the shared")

-- 7. Heirloom's clone: Mime's copy of Alberich's controls ---------------------------------------
local function Paladin()
    return { char = { version = 1, keys = { PADLSTICK = { both = "spell:465" }, PADRSTICK = { both = "spell:465", base = "text:/wave" },
        PAD5 = { base = "spell:635" } }, gestures = { [1] = "spell:19740" } }, bars = { version = 2 } }
end
local function CloneAccount()
    GamepadCompanionHapticsDB = { version = 8, profiles = { version = 1, before = { feel = {}, bars = {} },
        controls = { Alberich = Paladin(), ["Mime Silverstring"] = Paladin() },
        feel = { Alberich = { events = {}, vibration = {} } },
        use = { ["Alberich-Noir"] = { controls = "Alberich", feel = "Alberich", guid = "Player-1-A" },
            ["Mime-Noir"] = { controls = "Mime Silverstring", feel = "Alberich", guid = "Player-1-B" } },
        startControls = {}, startFeel = {}, beforeChar = { ["Mime-Noir"] = { version = 1 } }, kept = {} },
        learned = {}, ui = {},
        characters = { ["Alberich-Noir"] = { n = 1, class = "PALADIN" }, ["Mime-Noir"] = { n = 2, class = "WARRIOR" } } }
end
local PALADIN_KNOWS = { [465] = true, [635] = true, [19740] = true }
local WARRIOR_KNOWS = { [6673] = true, [78] = true }

-- a. Mime first, the spellbook read only after the load: nothing moves till SPELLS_CHANGED;
-- then the paladin's spells (no class layer holds them yet) stay shared, hidden for her
CloneAccount()
states = {}
ns = nil
known, bookTabs = WARRIOR_KNOWS, 0
local alberichBefore = Copy(GamepadCompanionHapticsDB.profiles.controls.Alberich)
Fire = Login("Mime", "WARRIOR", "Player-1-B")
P, Keys, G = ns.Profiles, ns.Keys, ns.Gestures
local clone = P.DB().controls["Mime Silverstring"]
eq(clone.char.classLayer, nil, "clone, book not read: not migrated at load")
Fire("SPELLS_CHANGED")
eq(clone.char.classLayer, 1, "clone: migrated at SPELLS_CHANGED")
eq(Keys.Get("PADLSTICK", "both"), nil, "clone: the paladin's spell hidden for the warrior")
eq(Keys.Get("PAD5", "base"), nil, "clone: the paladin's seal hidden")
eq(G.Get(1), nil, "clone: the paladin's gesture hidden")
eq(Keys.Get("PADRSTICK", "base"), "text:/wave", "clone: the shared action")
P.Release()
check(#ns.ClassLayer.Classes(clone.char) == 0, "clone: no class layer with spells (no WARRIOR spells)")
eq(clone.char.keys.PADLSTICK.both, "spell:465", "clone: the paladin's spell kept shared")
local same, where = Same(alberichBefore, P.DB().controls.Alberich)
check(same, "clone: Alberich's profile untouched (" .. tostring(where) .. ")")

-- b. Alberich first (his own profile: his spells to PALADIN), then Mime: the clone's paladin spells
-- go to the PALADIN layer the other profile shows, none to WARRIOR
CloneAccount()
states = {}
ns = nil
known, bookTabs = PALADIN_KNOWS, 4
Login("Alberich", "PALADIN", "Player-1-A")
P, Keys = ns.Profiles, ns.Keys
eq(Keys.Get("PADLSTICK", "both"), "spell:465", "Alberich: his spell live")
P.Release()
local alb = P.DB().controls.Alberich
eq(alb.char.classKeys.PALADIN.keys.PADLSTICK.both, "spell:465", "Alberich: his spell in the PALADIN layer")
eq(alb.char.keys.PADRSTICK.base, "text:/wave", "Alberich: the shared action stays shared")
alberichBefore = Copy(alb)
known = WARRIOR_KNOWS
Login("Mime", "WARRIOR", "Player-1-B")
P, Keys, G = ns.Profiles, ns.Keys, ns.Gestures
eq(Keys.Get("PADLSTICK", "both"), nil, "Mime after Alberich: the paladin's spell hidden")
eq(G.Get(1), nil, "Mime after Alberich: the paladin's gesture hidden")
eq(Keys.Get("PADRSTICK", "base"), "text:/wave", "Mime after Alberich: the shared action")
P.Release()
clone = P.DB().controls["Mime Silverstring"]
eq(clone.char.classKeys.WARRIOR, nil, "Mime after Alberich: no WARRIOR layer")
eq(clone.char.classKeys.PALADIN.keys.PADLSTICK.both, "spell:465", "Mime after Alberich: the spell to the PALADIN layer")
eq(clone.char.classKeys.PALADIN.gestures[1], "spell:19740", "Mime after Alberich: the gesture to the PALADIN layer")
check((clone.char.keys.PADLSTICK or {}).both == nil, "Mime after Alberich: nothing paladin shared")
same, where = Same(alberichBefore, P.DB().controls.Alberich)
check(same, "Mime after Alberich: Alberich's profile untouched (" .. tostring(where) .. ")")
known = nil

if failures > 0 then io.write(failures, " failures\n"); os.exit(1) end
io.write("ClassLayer: ", checks, " checks, 0 failures\n")
