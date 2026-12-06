-- Profiles switched live (P.Switch, no /reload): Feel (the mixer's defaults filled for
-- the new profile's blanks), Controls (bars, keys, gestures, touchpad read again: a later
-- Save writes the new profile's bars, never the old), a lent modifier given back before the
-- release, a switch in combat queued till its end, a listener's failure asks for a reload,
-- the old profile unchanged after switching away and back.
-- lua5.1 tests/ProfileSwitch.lua <addon folder>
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
UnitName = function() return "Tester" end
GetRealmName = function() return "Noir" end
UnitClass = function() return "Paladin", "PALADIN" end
UnitGUID = function() return "Player-1-A" end
time = function() return 1000000 end

-- The account: two Controls profiles, two Feel profiles; Tester uses A and Calm -----------
local function Controls(spell, gesture, enabled)
    return { char = { version = 1, keys = { PAD5 = { base = "spell:" .. spell } }, gestures = { [1] = gesture },
        touch = { enabled = false } }, bars = { enabled = enabled, version = 2 } }
end
GamepadCompanionHapticsDB = { version = 8, profiles = { version = 1, before = { feel = {}, bars = {} },
    controls = { A = Controls(1, "text:/dance", true), B = Controls(2, "text:/wave", false) },
    feel = { Calm = { minPulse = 0.08, events = { hit = { on = false } }, vibration = { intensity = 0.5 } },
        Loud = { events = { hit = { on = true } }, vibration = { intensity = 1 } } },
    use = { ["Tester-Noir"] = { controls = "A", feel = "Calm", guid = "Player-1-A" } },
    startControls = {}, startFeel = {}, beforeChar = {}, kept = {} }, learned = {}, ui = {} }
GamepadCompanionDB = nil
GamepadCompanionCharDB = { profiled = 1 }
GamepadCompanionTouchDB = { split = {} }

local ns = {}
for _, file in ipairs({ "Profiles.lua", "ClassLayer.lua", "Model.lua", "Shared.lua", "Core.lua", "Haptics.lua", "TouchModel.lua",
    "SlotMacros.lua", "Touchpad.lua", "Keys.lua", "Gestures.lua" }) do
    assert(loadfile(root .. "/" .. file))("GamepadCompanion", ns)
end
local P, H, Keys, G, Touch, API = ns.Profiles, ns.Haptics, ns.Keys, ns.Gestures, ns.Touch, GamepadCompanionAPI
local reloads = 0
P.reload = function() reloads = reloads + 1 end
local function Fire(event, arg)
    for _, f in ipairs(created) do
        if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, arg) end
    end
end
Fire("ADDON_LOADED", "GamepadCompanion")
Fire("PLAYER_LOGIN")
Fire("PLAYER_ENTERING_WORLD")
RunTimers()
local p = P.DB()

check(P.state.pointed, "profiles pointed at load")
eq(P.Current("controls"), "A", "A in use")
eq(Keys.Get("PAD5", "base"), "spell:1", "A's key at login")
eq(G.Get(1), "text:/dance", "A's gesture at login")
eq(API.GetSettings().enabled, true, "A's bars at login")
eq(H.DB().minPulse, 0.08, "Calm's minPulse at login")

-- A as it is at login, saved (the switch back compares to this)
P.Release(); P.Point(P.state.use)
local snapA = Copy(p.controls.A)
local snapCalm = Copy(p.feel.Calm)

-- 1. Feel live ---------------------------------------------------------------------------
local ok, needs = P.Switch("feel", "Loud")
check(ok == true and needs == false, "feel switch: live, no reload")
eq(reloads, 0, "feel switch: no reload")
eq(p.use["Tester-Noir"].feel, "Loud", "feel choice saved")
eq(H.DB().events.hit.on, true, "feel switch: Loud's events live")
eq(H.DB().minPulse, H.DEFAULTS.minPulse, "feel switch: a blank takes the default")
eq(GamepadCompanionCharDB.vibration.intensity, 1, "feel switch: Loud's vibration on the character")
eq(Keys.Get("PAD5", "base"), "spell:1", "feel switch: the keys stay")
H.DB().minPulse = 0.07   -- (an edit in Loud)
ok = P.Switch("feel", "Calm")
eq(H.DB().minPulse, 0.08, "feel back: Calm's own")
eq(GamepadCompanionCharDB.vibration.intensity, 0.5, "feel back: Calm's vibration")
eq(p.feel.Loud.minPulse, 0.07, "feel back: Loud kept its edit")

-- 2. Controls live -----------------------------------------------------------------------
ok, needs = P.Switch("controls", "B")
check(ok == true and needs == false, "controls switch: live, no reload")
eq(p.use["Tester-Noir"].controls, "B", "controls choice saved")
check(GamepadCompanionCharDB == p.controls.B.char, "controls switch: the character's table is B's")
eq(Keys.Get("PAD5", "base"), "spell:2", "controls switch: B's key")
eq(G.Get(1), "text:/wave", "controls switch: B's gesture")
check(Touch.Settings() == GamepadCompanionCharDB.touch, "controls switch: the touchpad reads B's table")
eq(API.GetSettings().enabled, false, "controls switch: Core reads B's bars")
-- a Save now writes B's bars (never A's over them)
API.SetClassPrompts(false)
eq(GamepadCompanionDB.enabled, false, "Save after the switch: B's bars written")
eq(GamepadCompanionDB.classPrompts, false, "Save after the switch: the edit written")
Keys.Set("PADSOCIAL", "base", "spell:9")
eq(GamepadCompanionCharDB.keys.PADSOCIAL and GamepadCompanionCharDB.keys.PADSOCIAL.base, "spell:9", "a key set lands in B")
G.Set(2, "text:/bow")
eq(GamepadCompanionCharDB.gestures[2], "text:/bow", "a gesture set lands in B")

-- 3. a lent modifier given back before the release ----------------------------------------
Touch.Settings().chordSaved = { mod = "CTRL", value = "PADLSHOULDER" }
cvars.GamePadEmulateCtrl = "PADLTRIGGER"
local release, seen = P.Release, "unset"
P.Release = function(...)
    local t = type(GamepadCompanionCharDB) == "table" and GamepadCompanionCharDB.touch
    if t then seen = t.chordSaved else seen = "no touch" end
    return release(...)
end

-- 4. combat: queued, then applied at its end --------------------------------------------
combat = true
eq(P.Switch("controls", "A"), "after combat", "in combat: queued")
eq(P.Current("controls"), "B", "in combat: B still")
eq(P.Queued("controls"), "A", "in combat: A waits")
combat = false
Fire("PLAYER_REGEN_ENABLED")
eq(P.Current("controls"), "A", "after combat: A")
check(P.Queued("controls") == nil, "after combat: nothing waits")
eq(seen, nil, "chord given back before the release")
eq(cvars.GamePadEmulateCtrl, "PADLSHOULDER", "the lent modifier's value back")
P.Release = release
eq(Keys.Get("PAD5", "base"), "spell:1", "back on A: A's key")
eq(Keys.Get("PADSOCIAL", "base"), nil, "back on A: B's new key not here")
eq(G.Get(2), nil, "back on A: B's new gesture not here")
eq(API.GetSettings().enabled, true, "back on A: A's bars")
check(API.GetSettings().classPrompts ~= false, "back on A: B's bar edit not here")
eq(p.controls.B.bars.classPrompts, false, "B kept its bar edit")
eq(p.controls.B.char.classKeys.PALADIN.keys.PADSOCIAL.base, "spell:9", "B kept its key (a spell: the class's layer)")

-- 5. the old profiles unchanged after switching away and back ----------------------------
P.Release(); P.Point(P.state.use)
local same, where = Same(snapA, p.controls.A)
check(same, "A unchanged after B and back (" .. tostring(where) .. ")")
same, where = Same(snapCalm, p.feel.Calm)
check(same, "Calm unchanged after Loud and back (" .. tostring(where) .. ")")

-- 6. a listener that fails: a reload asked for -------------------------------------------
local fail = true
P.OnSwitch(function(phase) if phase == "switched" and fail then error("boom") end end)
ok, needs = P.Switch("feel", "Loud")
check(ok == true and needs == true, "a listener failed: needsReload")
eq(reloads, 1, "a listener failed: reload asked once")
check(P.state.failures and P.state.failures[1]:find("boom") ~= nil, "the failure kept")
eq(H.DB().events.hit.on, true, "a listener failed: the switch still made")
fail = false
ok, needs = P.Switch("feel", "Calm")
check(ok == true and needs == false, "listeners fine again: no reload")

-- 7. unknown name, same name, Use ------------------------------------------------------
eq(P.Switch("feel", "Nope"), false, "unknown profile refused")
ok, needs = P.Use("controls", "A")
check(ok == true and needs == false, "Use: the one in use, nothing to do")
ok = P.Use("controls", "B")
check(ok == true and P.Current("controls") == "B", "Use switches live")

-- 8. Reset live: kept, fresh, the modules on it ------------------------------------------
ok, needs = P.Reset("controls")
check(ok == true and needs == false, "reset: live")
eq(Keys.Get("PAD5", "base") ~= "spell:2", true, "reset: B's keys gone live")
local kept = P.Kept("controls")
check(kept[1] and kept[1].why == "reset" and kept[1].name == "B", "reset: B kept first")
eq(p.kept[kept[1].index].data.char.classKeys.PALADIN.keys.PADSOCIAL.base, "spell:9", "reset: the kept copy has the live edit")
combat = true
eq(P.Reset("controls"), false, "reset in combat refused")
combat = false

if failures > 0 then io.write(failures, " failures\n"); os.exit(1) end
io.write("ProfileSwitch: ", checks, " checks, 0 failures\n")
