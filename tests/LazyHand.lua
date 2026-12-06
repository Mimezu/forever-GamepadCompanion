-- Lazy one hand (LazyHand.lua): the sticks swapped on the pad's config, Follow camera on, and
-- everything back exactly as it was on the way off (through a /reload too); combat waits; the key.
-- lua5.1 tests/LazyHand.lua <addon folder>
local root = arg[1] or "."
local failures, checks = 0, 0
local function check(ok, label)
    checks = checks + 1
    if not ok then failures = failures + 1; io.write("FAIL: " .. label .. "\n") end
end
local function eq(a, b, label) check(a == b, label .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")") end
local function Same(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return a == b end
    for k, v in pairs(a) do if not Same(v, b[k]) then return false end end
    for k in pairs(b) do if a[k] == nil then return false end end
    return true
end
local function Copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = Copy(x) end
    return out
end

---------------------------------------------------------------------------
-- The game, stubbed
---------------------------------------------------------------------------
local combat = false
local cvars = {}
local configs = {}            -- "v:p" -> config (as the game keeps it)
local pad = { id = 1, vendorID = 1356, productID = 3302, labelStyle = "Shapes" }
local frames, printed = {}, {}
local applied, deleted = 0, 0
local deleteBroken = false

function InCombatLockdown() return combat end
function print(text) printed[#printed + 1] = tostring(text) end
C_CVar = {
    GetCVar = function(name) return cvars[name] end,
    SetCVar = function(name, value)
        if cvars[name] == nil then error("no such CVar " .. tostring(name)) end
        cvars[name] = tostring(value)
    end,
}
local function Key(id) return tostring(id.vendorID) .. ":" .. tostring(id.productID) end
C_GamePad = {
    GetActiveDeviceID = function() return pad and pad.id or nil end,
    GetDeviceRawState = function() return pad and { vendorID = pad.vendorID, productID = pad.productID } or nil end,
    GetDeviceMappedState = function() return pad and { labelStyle = pad.labelStyle } or nil end,
    GetConfig = function(id) return Copy(configs[Key(id)]) end,
    -- (as the game does, seen 2026-12-06: a config set over one kept keeps the stick entries it
    -- leaves out; only DeleteConfig clears them)
    SetConfig = function(config)
        local key = Key(config.configID)
        local old, new = configs[key], Copy(config)
        if old and type(old.stickConfigs) == "table" then
            new.stickConfigs = new.stickConfigs or {}
            for _, e in ipairs(old.stickConfigs) do
                local there = false
                for _, n in ipairs(new.stickConfigs) do if n.stick == e.stick then there = true end end
                if not there then new.stickConfigs[#new.stickConfigs + 1] = Copy(e) end
            end
        end
        configs[key] = new
    end,
    DeleteConfig = function(id) if not deleteBroken then configs[Key(id)] = nil end; deleted = deleted + 1 end,
    ApplyConfigs = function() applied = applied + 1 end,
}
function CreateFrame()
    local f = { events = {} }
    function f:RegisterEvent(e) self.events[e] = true end
    function f:UnregisterEvent(e) self.events[e] = nil end
    function f:SetScript(_, fn) self.onEvent = fn end
    frames[#frames + 1] = f
    return f
end
local function Fire(event)
    for _, f in ipairs(frames) do
        if f.events[event] and f.onEvent then f.onEvent(f, event) end
    end
end

-- (the DualSense config the touchpad set: the click on PAD6, as in WTF\GamePadConfig_Addons.json)
local ns
local function Load()
    frames = {}
    ns = {}
    assert(loadfile(root .. "/TouchModel.lua"))("GamepadCompanion", ns)
    assert(loadfile(root .. "/LazyHand.lua"))("GamepadCompanion", ns)
    return ns.LazyHand
end
local LH = Load()
local T = ns.TouchModel
local function TouchConfig()
    local c = T.ClickConfig(T.DualSenseDefault())
    c.configID = { vendorID = 1356, productID = 3302 }
    return c
end
local function Entry(config, role)
    for _, e in ipairs(config and config.stickConfigs or {}) do if e.stick == role then return e end end
end
-- The sticks back as before: everything but Movement and Camera exactly as orig, and those two
-- each on its own stick with the game's own deadzones (or not there at all)
local function Back(config, orig)
    if type(config) ~= "table" then return false end
    local none = { Movement = false, Camera = false, list = true }
    if not Same(LH.UnswapSticks(config, none), LH.UnswapSticks(orig, none)) then return false end
    for role, axis in pairs({ Movement = "LStickX", Camera = "RStickX" }) do
        local e = Entry(config, role)
        if e then
            if e.axisX ~= axis then return false end
            for k, v in pairs(LH.DEFAULT_STICKS[role]) do if k ~= "stick" and math.abs((tonumber(e[k]) or -1) - (tonumber(v) or 0)) > 1e-4 and k:find("dead") then return false end end
        end
    end
    return true
end

---------------------------------------------------------------------------
-- Pure: the swap and back
---------------------------------------------------------------------------
do
    local base = TouchConfig()
    local swapped, before = LH.SwapSticks(base)
    eq(Entry(swapped, "Movement").axisX, "RStickX", "swap: moving on the right stick")
    eq(Entry(swapped, "Movement").axisY, "RStickY", "swap: moving on the right stick (y)")
    eq(Entry(swapped, "Camera").axisX, "LStickX", "swap: the camera on the left stick")
    eq(Entry(swapped, "Camera").deadzoneY, 0.2, "swap: the camera keeps its own deadzones")
    eq(Entry(swapped, "Movement").deadzoneY, 0.05, "swap: moving keeps its own deadzones")
    eq(T.Signature(swapped), T.Signature(base), "swap: the buttons untouched (PAD6 stays)")
    check(Same(base, TouchConfig()), "swap: the config given is left as it was")
    check(before.Movement == false and before.Camera == false, "swap: none there before")
    check(LH.IsSwapped(swapped) and not LH.IsSwapped(base), "IsSwapped")
    check(Same(LH.UnswapSticks(swapped, before), base), "back: exactly the config before")

    -- a config with its own entries: they keep their deadzones, and come back exactly
    local own = TouchConfig()
    own.stickConfigs = { { stick = "Movement", axisX = "LStickX", axisY = "LStickY", deadzone = 0.3 },
        { stick = "Cursor", axisX = "RStickX", axisY = "RStickY" } }
    local s2, b2 = LH.SwapSticks(own)
    eq(Entry(s2, "Movement").deadzone, 0.3, "own entry: its deadzone kept")
    eq(Entry(s2, "Movement").axisX, "RStickX", "own entry: swapped")
    eq(Entry(s2, "Cursor").axisX, "RStickX", "the cursor stick untouched")
    check(Same(LH.UnswapSticks(s2, b2), own), "own entries: exactly back")

    -- no stickConfigs list at all: none after
    local bare = TouchConfig(); bare.stickConfigs = nil
    local s3, b3 = LH.SwapSticks(bare)
    check(Same(LH.UnswapSticks(s3, b3), bare), "no list before: no list after")

    -- turning off keeps what something else changed meanwhile
    local later = Copy(s2)
    later.rawButtonMappings[1].button = "PAD2"
    local back = LH.UnswapSticks(later, b2)
    eq(back.rawButtonMappings[1].button, "PAD2", "back: another change since stays")
end

---------------------------------------------------------------------------
-- The switch: the player's case (the touchpad's config, Follow camera off)
---------------------------------------------------------------------------
cvars.GamepadCameraFollowOnStick = "0"
configs["1356:3302"] = TouchConfig()
local original = Copy(configs["1356:3302"])

eq(LH.On(), false, "off at first")
eq(LH.Set(true), true, "on")
eq(cvars.GamepadCameraFollowOnStick, "1", "on: Follow camera on")
check(LH.IsSwapped(configs["1356:3302"]), "on: the sticks swapped")
eq(T.Signature(configs["1356:3302"]), T.Signature(original), "on: the touchpad's buttons untouched")
check(applied > 0, "on: the configs applied")
eq(GamepadCompanionHapticsDB.lazyHand.saved.cvars.GamepadCameraFollowOnStick, "0", "kept: Follow camera as it was")
eq(LH.CameraStick(), 1, "the camera's stick: the left one")
eq(LH.MoveStick(), 2, "the move stick: the right one")

-- a /reload with it on: the record is in the saved variables
LH = Load()
eq(LH.On(), true, "after a reload: still on")
Fire("PLAYER_ENTERING_WORLD")
check(LH.IsSwapped(configs["1356:3302"]), "after a reload: still swapped")
eq(LH.Set(false), false, "off")
eq(cvars.GamepadCameraFollowOnStick, "0", "off: Follow camera back off")
check(Back(configs["1356:3302"], original), "off: the pad's config exactly as before")
eq(GamepadCompanionHapticsDB.lazyHand.saved, nil, "off: nothing kept")
eq(LH.CameraStick(), 2, "off: the camera's stick the right one again")

-- Follow camera on already: on and off leave it on
cvars.GamepadCameraFollowOnStick = "1"
LH.Set(true); LH.Set(false)
eq(cvars.GamepadCameraFollowOnStick, "1", "Follow camera on before: still on")
check(Back(configs["1356:3302"], original), "a second round: the config as before")

---------------------------------------------------------------------------
-- No config of the pad's own: one made, then deleted
---------------------------------------------------------------------------
configs = {}
cvars.GamepadCameraFollowOnStick = "0"
deleted = 0
LH.Set(true)
check(LH.IsSwapped(configs["1356:3302"]), "no config: one made, swapped")
LH.Set(false)
eq(configs["1356:3302"], nil, "no config: deleted on the way off")
eq(deleted, 1, "no config: one delete")

---------------------------------------------------------------------------
-- Combat: the switch waits for the end of the fight
---------------------------------------------------------------------------
configs["1356:3302"] = TouchConfig()
combat = true
printed = {}
eq(GamepadCompanion_LazyHand(), "later", "the key in combat: later")
eq(cvars.GamepadCameraFollowOnStick, "0", "in combat: nothing changed yet")
check(not LH.IsSwapped(configs["1356:3302"]), "in combat: sticks as they were")
eq(LH.Wanted(), true, "in combat: wanted on")
eq(LH.Pending(), true, "in combat: pending")
check(printed[#printed]:find("after combat", 1, true) ~= nil, "the key in combat says so")
combat = false
Fire("PLAYER_REGEN_ENABLED")
eq(LH.On(), true, "after combat: on")
eq(cvars.GamepadCameraFollowOnStick, "1", "after combat: Follow camera on")
check(LH.IsSwapped(configs["1356:3302"]), "after combat: swapped")
eq(LH.Pending(), false, "after combat: nothing pending")
-- toggled twice in one fight: back where it was
combat = true
GamepadCompanion_LazyHand(); GamepadCompanion_LazyHand()
combat = false
Fire("PLAYER_REGEN_ENABLED")
eq(LH.On(), true, "twice in combat: as it was")
GamepadCompanion_LazyHand()
eq(LH.On(), false, "the key: off")
check(Back(configs["1356:3302"], TouchConfig()), "the key off: config as before")
eq(cvars.GamepadCameraFollowOnStick, "0", "the key off: Follow camera as before")
check(printed[#printed]:find("Lazy one hand off", 1, true) ~= nil, "the key says off")
-- off in combat, then a reload before the fight ends: applied at login
LH.Set(true)
combat = true
LH.Set(false)
combat = false
LH = Load()
Fire("PLAYER_ENTERING_WORLD")
eq(LH.On(), false, "off asked in combat, reload: off at login")
check(Back(configs["1356:3302"], TouchConfig()), "off at login: config as before")

---------------------------------------------------------------------------
-- The config replaced while on (the touchpad's mode changed): swapped again, still back exactly
---------------------------------------------------------------------------
LH.Set(true)
configs["1356:3302"] = TouchConfig()       -- (rewritten without our entries)
Fire("PLAYER_ENTERING_WORLD")
check(LH.IsSwapped(configs["1356:3302"]), "replaced: swapped again")
LH.Set(false)
check(Back(configs["1356:3302"], TouchConfig()), "replaced: back as before")

---------------------------------------------------------------------------
-- No pad at the switch: the sticks when it connects
---------------------------------------------------------------------------
local savedPad = pad
pad = nil
LH.Set(true)
eq(cvars.GamepadCameraFollowOnStick, "1", "no pad: Follow camera on")
eq(LH.SticksSwapped(), false, "no pad: sticks not yet")
pad = savedPad
Fire("GAME_PAD_CONNECTED")
check(LH.IsSwapped(configs["1356:3302"]), "pad connected: swapped")
eq(LH.SticksSwapped(), true, "pad connected: sticks swapped")
LH.Set(false)
check(Back(configs["1356:3302"], TouchConfig()), "pad connected: back as before")

---------------------------------------------------------------------------
-- A client without the CVar: nothing set, nothing put back
---------------------------------------------------------------------------
cvars.GamepadCameraFollowOnStick = nil
LH.Set(true)
eq(cvars.GamepadCameraFollowOnStick, nil, "no CVar: not made")
LH.Set(false)
eq(cvars.GamepadCameraFollowOnStick, nil, "no CVar: still none")
check(Back(configs["1356:3302"], TouchConfig()), "no CVar: sticks still back")

---------------------------------------------------------------------------
-- 0.96.0's off left the sticks swapped (SetConfig kept the entries): put back at login, and
-- by the switch's off; never kept as "before" by the next on
---------------------------------------------------------------------------
do
    local stub = TouchConfig()
    C_GamePad.SetConfig(LH.SwapSticks(stub))
    local gone = TouchConfig()
    C_GamePad.SetConfig(gone)
    check(LH.IsSwapped(configs["1356:3302"]), "the stub keeps left-out entries, as the game did")
end
check(LH.Leftover(configs["1356:3302"]), "a leftover swap is told")
local own = TouchConfig()
own.stickConfigs = { { stick = "Movement", axisX = "RStickX", axisY = "RStickY" }, { stick = "Camera", axisX = "LStickX", axisY = "LStickY" } }
-- (the game gives deadzones back as floats: 0.05 is 0.0500000007)
local floats = LH.SwapSticks(TouchConfig())
for _, e in ipairs(floats.stickConfigs) do e.deadzone = 0.25000000372529; e.deadzoneX = 0.050000000745058 end
check(LH.Leftover(floats), "a leftover with float deadzones is told (0.96.1 missed it)")
GamepadCompanionHapticsDB.lazyHand = {}       -- (the player's record: off)
LH = Load()
printed = {}
Fire("PLAYER_ENTERING_WORLD")
check(Back(configs["1356:3302"], TouchConfig()), "leftover at login: put back")
check(printed[#printed]:find("Sticks back", 1, true) ~= nil, "leftover at login: says so")
-- the switch's off puts a leftover back too
C_GamePad.SetConfig(LH.SwapSticks(TouchConfig()))
LH.Set(false)
check(Back(configs["1356:3302"], TouchConfig()), "leftover: off puts it back")
-- on over a leftover: the leftover is not what off brings back
C_GamePad.SetConfig(LH.SwapSticks(TouchConfig()))
LH.Set(true)
check(LH.IsSwapped(configs["1356:3302"]), "on over a leftover: swapped")
LH.Set(false)
check(not LH.IsSwapped(configs["1356:3302"]), "on over a leftover, then off: not swapped")
check(Back(configs["1356:3302"], TouchConfig()), "on over a leftover, then off: as before")
-- a delete that doesn't take: the two entries written out on their own sticks
LH.Set(true)
deleteBroken = true
LH.Set(false)
deleteBroken = false
check(not LH.IsSwapped(configs["1356:3302"]), "delete refused: not swapped anyway")
eq(Entry(configs["1356:3302"], "Movement").axisX, "LStickX", "delete refused: moving on the left stick")
eq(Entry(configs["1356:3302"], "Camera").axisX, "RStickX", "delete refused: the camera on the right stick")
configs["1356:3302"] = TouchConfig()
-- /gpc lazy reset: written back even when GetConfig can't read the entries
C_GamePad.SetConfig(LH.SwapSticks(TouchConfig()))
local realGet = C_GamePad.GetConfig
C_GamePad.GetConfig = function() return nil end
deleteBroken = true
LH.Reset()
deleteBroken = false
C_GamePad.GetConfig = realGet
eq(Entry(configs["1356:3302"], "Movement").axisX, "LStickX", "reset, config unread: moving on the left stick")
eq(Entry(configs["1356:3302"], "Camera").axisX, "RStickX", "reset, config unread: the camera on the right stick")
check(type(GamepadCompanionTraceDB.lazy) == "table" and #GamepadCompanionTraceDB.lazy > 0, "the trace has lines")
configs["1356:3302"] = TouchConfig()

---------------------------------------------------------------------------
-- /gpc lazy
---------------------------------------------------------------------------
cvars.GamepadCameraFollowOnStick = "0"
LH.Command("on"); eq(LH.On(), true, "/gpc lazy on")
LH.Command("on"); eq(LH.On(), true, "/gpc lazy on twice: on")
LH.Command(""); eq(LH.On(), false, "/gpc lazy: toggles")
eq(cvars.GamepadCameraFollowOnStick, "0", "/gpc lazy: back")

---------------------------------------------------------------------------
-- The key binding: in Bindings.xml, under Gamepad Companion, named
---------------------------------------------------------------------------
local fh = assert(io.open(root .. "/Bindings.xml", "r"))
local xml = fh:read("*a"); fh:close()
check(xml:find('name="GAMEPADCOMPANION_LAZYHAND" category="BINDING_CATEGORY_GAMEPADCOMPANION"', 1, true) ~= nil,
    "Bindings.xml: the key, in Companion's category")
check(xml:find("GamepadCompanion_LazyHand()", 1, true) ~= nil, "Bindings.xml: calls the toggle")
eq(BINDING_NAME_GAMEPADCOMPANION_LAZYHAND, "Lazy one hand", "the key's name")
local th = assert(io.open(root .. "/GamepadCompanion.toc", "r"))
local toc = th:read("*a"); th:close()
check(toc:find("\nLazyHand.lua", 1, true) ~= nil, "in the .toc")
check(toc:find("TouchModel.lua", 1, true) < toc:find("LazyHand.lua", 1, true), ".toc: after TouchModel.lua")

if failures > 0 then
    io.write(("%d checks, %d failures\n"):format(checks, failures))
    os.exit(1)
end
print = io.write
io.write(("PASS: lazy one hand: sticks swapped + Follow camera, back exactly (reload, combat, the key)\n%d checks, 0 failures\n"):format(checks))
