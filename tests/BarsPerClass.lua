-- Bar places per class (Model.lua perClass, Core.lua): the class-dependent bars (stance, the
-- class buttons, Standard and Compact) are placed per class, a class without its own place takes
-- the shared one; Base / L2 / R2 / both / the compact bars stay shared. A nudge, a scale, a reset
-- or a copy on a class bar writes this class's; Alberich's saved places stay as they were.
-- lua5.1 tests/BarsPerClass.lua <addon folder>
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

EventRegistry = { RegisterCallback = function() end }

-- The account: one Controls profile; Alberich's saved bar places (shared, from before) ----------
local SAVED = { version = 2, enabled = true,
    bars = { base = { x = 5, y = 6, scale = 1 }, stance = { x = 30, y = -10, scale = 1 }, classLeft = { x = 40, y = 2, scale = 1.2 },
        classRight = { x = -15, y = 0, scale = 1 } },
    compact = { bars = { x = 7, y = 0, scale = 1 }, classLeft = { x = 44, y = 0, scale = 1 }, stance = { x = 1, y = 1, scale = 1 } } }
local function Account()
    GamepadCompanionHapticsDB = { version = 8, profiles = { version = 1, before = { feel = {}, bars = {} },
        controls = { Main = { char = { version = 1 }, bars = Copy(SAVED) } },
        feel = { Calm = { events = {}, vibration = {} } },
        use = { ["Alberich-Noir"] = { controls = "Main", feel = "Calm" }, ["Mime-Noir"] = { controls = "Main", feel = "Calm" } },
        startControls = {}, startFeel = {}, beforeChar = {}, kept = {} }, learned = {}, ui = {},
        characters = { ["Alberich-Noir"] = { n = 1, class = "PALADIN" }, ["Mime-Noir"] = { n = 2, class = "WARRIOR" } } }
end
local ns
local function Login(name, class)
    for i = #created, 1, -1 do created[i] = nil end
    UnitName = function() return name end
    UnitClass = function() return class, class end
    UnitGUID = function() return nil end
    GamepadCompanionDB = nil
    GamepadCompanionCharDB = { profiled = 1 }
    ns = {}
    for _, file in ipairs({ "Profiles.lua", "ClassLayer.lua", "Model.lua", "Shared.lua", "Core.lua", "EditModeBars.lua" }) do
        assert(loadfile(root .. "/" .. file))("GamepadCompanion", ns)
    end
    for _, f in ipairs(created) do
        if f.events.ADDON_LOADED and f.scripts.OnEvent then f.scripts.OnEvent(f, "ADDON_LOADED", "GamepadCompanion") end
    end
    return ns.Profiles, ns.Model, GamepadCompanionAPI
end
local function Entry(s, mode, layer) local e = s[layer]; return e and e.x, e and e.y, e and e.scale end

-- 0. the model --------------------------------------------------------------------------------
do
    local mns = {}
    assert(loadfile(root .. "/Model.lua"))("GamepadCompanion", mns)
    local M = mns.Model
    local s = M.Normalize({ bars = { stance = { x = 3 } }, perClass = { WARRIOR = { standard = { stance = { x = 9000, y = 4 },
        base = { x = 50 } }, compact = { classRight = { x = 8 }, bars = { x = 1 } } }, [1] = { standard = {} } } })
    eq(s.perClass.WARRIOR.standard.stance.x, 2000, "normalize: a class's entry kept, clamped")
    eq(s.perClass.WARRIOR.standard.base, nil, "normalize: Base never per class")
    eq(s.perClass.WARRIOR.compact.bars, nil, "normalize: the compact bars never per class")
    eq(s.perClass.WARRIOR.compact.classRight.x, 8, "normalize: compact class button per class")
    eq(s.perClass[1], nil, "normalize: a bad class key dropped")
    check(M.Layout(s, "standard", "PALADIN") == s.bars, "layout: a class without its own: the shared table itself")
    eq(M.Layout(s, "standard", "WARRIOR").stance.x, 2000, "layout: the class's own stance")
    eq(M.Layout(s, "standard", "WARRIOR").base, s.bars.base, "layout: Base shared")
    M.class = "WARRIOR"
    eq(M.Config(s, "standard", "stance").x, 2000, "config: the class's own drives the bar")
    eq(M.Config(s, "compact", "classLeft"), s.compact.classLeft, "config: no own entry: the shared one")
    M.class = "PALADIN"
    eq(M.Config(s, "standard", "stance").x, 3, "config: another class: the shared one")
    M.Own(s, "standard", "classLeft").x = 12
    eq(s.perClass.PALADIN.standard.classLeft.x, 12, "own: a class button's change to the class")
    eq(s.bars.classLeft.x, 0, "own: the shared place kept")
    M.Own(s, "standard", "lt").x = 6
    eq(s.bars.lt.x, 6, "own: L2 stays shared")
    eq(s.perClass.PALADIN.standard.lt, nil, "own: L2 never per class")
    M.class = nil
end
io.write("PASS: model: per class entries, fallback, Own\n")

-- 1. Alberich: exactly as before, nothing moved ---------------------------------------------------
Account()
local P, M, API = Login("Alberich", "PALADIN")
local s = API.GetSettings()
eq(s.perClass, nil, "Alberich: no per-class values made at load")
for _, mode in ipairs({ "standard", "compact" }) do
    for layer, e in pairs(mode == "compact" and SAVED.compact or SAVED.bars) do
        local c = M.Config(s, mode, layer)
        check(c.x == e.x and c.y == e.y and c.scale == e.scale, "Alberich " .. mode .. " " .. layer .. ": his saved place")
    end
end
P.Release()
eq(P.DB().controls.Main.bars.perClass, nil, "Alberich: the profile's bars carry no per-class table")

-- 2. Mime nudges her stance bar and her R1 + R2 button: hers only -------------------------------
P, M, API = Login("Mime", "WARRIOR")
eq(M.Config(API.GetSettings(), "standard", "stance").x, 30, "Mime before: the shared stance place")
local EB = ns.EditModeBars
EB.MoveBy("stance", 4, -3)                                   -- (the dialog's arrows, /gpc bars nudge)
API.SetBarOption("classRight", "scale", 1.5, "standard")     -- (the dialog's Scale)
API.SetBarOptions("classRight", { x = 20, y = 8 }, "compact")
API.SetBarOptions("base", { x = 9 }, "standard")              -- (a shared bar: shared)
s = API.GetSettings()
eq(s.perClass.WARRIOR.standard.stance.x, 34, "Mime: the nudge on her stance bar")
eq(s.perClass.WARRIOR.standard.stance.y, -13, "Mime: the nudge's y")
eq(s.bars.stance.x, 30, "Mime: the shared stance place kept")
eq(s.perClass.WARRIOR.standard.classRight.scale, 1.5, "Mime: her R1 + R2 scale")
eq(s.perClass.WARRIOR.standard.classRight.x, -15, "Mime: her own entry made from the shared one")
eq(s.bars.classRight.scale, 1, "Mime: the shared R1 + R2 scale kept")
eq(s.perClass.WARRIOR.compact.classRight.x, 20, "Mime: compact R1 + R2 hers")
eq(s.compact.classRight.x, 0, "Mime: compact shared kept")
eq(s.bars.base.x, 9, "Mime: Base stays shared")
eq(M.Config(s, "standard", "stance").x, 34, "Mime: her stance place drives the bar")
-- reset: her own back to neutral, the shared place kept
API.ResetBar("classRight", "standard")
s = API.GetSettings()
eq(s.perClass.WARRIOR.standard.classRight.scale, 1, "Mime reset: her R1 + R2 neutral")
eq(s.bars.classRight.x, -15, "Mime reset: the shared place kept")
-- copy standard -> compact: the class's own
API.CopyLayout("standard", "compact")
s = API.GetSettings()
eq(s.perClass.WARRIOR.compact.stance.x, 34, "Mime copy: her stance place to compact, hers")
eq(s.compact.stance.x, 1, "Mime copy: the shared compact stance kept")
P.Release()
local saved = P.DB().controls.Main.bars
eq(saved.perClass.WARRIOR.standard.stance.x, 34, "saved in the profile's bars")

-- 3. Alberich again: unchanged except the shared Base ------------------------------------------------
P, M, API = Login("Alberich", "PALADIN")
s = API.GetSettings()
eq(M.Config(s, "standard", "stance").x, 30, "Alberich after Mime: the shared stance place")
eq(M.Config(s, "standard", "classLeft").scale, 1.2, "Alberich after Mime: his L1 + L2 Aura")
eq(M.Config(s, "standard", "classRight").scale, 1, "Alberich after Mime: R1 + R2 shared, not Mime's")
eq(M.Config(s, "compact", "stance").x, 1, "Alberich after Mime: compact stance shared")
eq(M.Config(s, "standard", "base").x, 9, "Alberich after Mime: Base shared (Mime's edit)")
eq(s.perClass.PALADIN, nil, "Alberich after Mime: still no paladin entries")
P.Release()

-- 4. Compact: a stance bar not placed on its own follows the stacked bars (it takes R2's spot)
do
    local st = { bars = {}, compact = { bars = { x = 0, y = -50, scale = 0.85 }, stance = { x = 0, y = 0, scale = 1 },
        classLeft = { x = 0, y = 0, scale = 1 }, classRight = { x = 0, y = 0, scale = 1 } } }
    local c = M.Config(st, "compact", "stance")
    eq(c.scale, 0.85, "compact stance at default: the stack's scale")
    eq(c.y, -50, "compact stance at default: the stack's offset")
    st.compact.stance = { x = 5, y = 0, scale = 1.1 }
    eq(M.Config(st, "compact", "stance").scale, 1.1, "compact stance placed: its own")
    st.compact.stance = { x = 0, y = 0, scale = 1 }
    st.perClass = { WARRIOR = { compact = { stance = { x = 0, y = 0, scale = 1 } } } }
    eq(M.Config(st, "compact", "stance").scale, 0.85, "warrior's default stance entry: still the stack")
    st.perClass = nil
    local own = M.Own(st, "compact", "stance", "WARRIOR")
    eq(own.scale, 0.85, "first edit of a following stance starts from the stack")
    eq(own.y, -50, "first edit starts from the stack's offset")
    eq(st.compact.stance.scale, 1, "first edit: shared stance untouched")
end

if failures > 0 then io.write(failures, " failures\n"); os.exit(1) end
io.write("BarsPerClass: ", checks, " checks, 0 failures\n")
