-- PadBars: the pad without gamepad mode plays the Controller's bars, or nothing.
-- lua5.1 tests/PadBars.lua <addon folder>
local root = arg[1] or "."
local failures, checks = 0, 0
local function check(ok, label)
    checks = checks + 1
    if not ok then failures = failures + 1; io.write("FAIL: " .. label .. "\n") end
end
local function eq(a, b, label) check(a == b, label .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")") end
local function Load(ns)
    assert(loadfile(root .. "/ControllerModel.lua"))("GamepadCompanion", ns)
    assert(loadfile(root .. "/PadBars.lua"))("GamepadCompanion", ns)
    return ns.PadBars
end

-- Pure ------------------------------------------------------------------------------------------
CreateFrame = nil
local PB = Load({})
local combos = PB.Combos()
eq(#combos, 8, "every modifier form")
eq(combos[1], "", "the plain key first")
local seen = {}
for _, c in ipairs(combos) do seen[c] = true end
check(seen["CTRL-SHIFT-"] and seen["ALT-CTRL-SHIFT-"] and seen["SHIFT-"], "WoW's order: Alt, Ctrl, Shift")

check(PB.TriggerSendsModifier({ SHIFT = "PADLTRIGGER", CTRL = "PADRTRIGGER", ALT = "NONE" }), "L2 Shift, R2 Ctrl")
check(not PB.TriggerSendsModifier({ SHIFT = "PADLTRIGGER", CTRL = "NONE" }), "R2 sends nothing")
check(not PB.TriggerSendsModifier({ CTRL = "PADLSHOULDER", SHIFT = "NONE" }), "the shoulders only")
check(not PB.TriggerSendsModifier(nil), "no CVars")

local p, l = PB.StanceTarget("Page1LeftBar")
eq(p, 1, "stance page"); eq(l, "lt", "Left is L2")
p, l = PB.StanceTarget("Page2TopBar")
eq(p, 2, "page 2"); eq(l, "base", "Top is Base")
p, l = PB.StanceTarget("Page3BottomBar")
eq(l, "both", "Bottom is L2 + R2")
eq(PB.StanceTarget("None"), nil, "None: nowhere")

-- storage: page 1 has every slot; 100 + layer * 10 + slot
local LI = { base = 0, lt = 1, rt = 2, both = 3 }
local function Storage(page, layer, slot)
    if page ~= 1 then return nil end
    if layer == "base" and slot >= 5 then return nil end
    return 100 + LI[layer] * 10 + slot
end
local plan = PB.Plan({ storage = Storage, page = 1, modifiers = true })
eq(plan.keys["PAD1"], "JUMP", "Cross jumps")
eq(plan.keys["PAD3"], "INTERACTTARGET", "Square interacts")
eq(plan.keys["PAD4"], nil, "Triangle (Target menu): unbound")
eq(plan.keys["PAD2"], nil, "Circle (Back): unbound")
eq(plan.keys["SHIFT-PAD1"], "s8", "L2 + Cross: the click")
eq(plan.keys["CTRL-SHIFT-PAD4"], "s6", "both + Triangle: the click")
eq(plan.keys["PADDUP"], "s2", "the d-pad's plain key: the click")
eq(plan.keys["ALT-PADDLEFT"], "s1", "any modifier: the click decides")
eq(plan.attrs["gpc-base-2"], 102, "Base Up: its slot")
eq(plan.attrs["gpc-lt-8"], 118, "L2 Cross: its slot")
eq(plan.attrs["gpc-base-8"], false, "Base Cross: no slot")
eq(plan.attrs["gpc-both-5"], 135, "L2 + R2 Square")
eq(plan.attrs["gpc-slot-s7"], 7, "the click's slot")
eq(plan.attrs["gpc-stance-layer"], "none", "no stance bar")
local n = 0
for _ in pairs(plan.keys) do n = n + 1 end
eq(n, 8 * 8 - 4 + 2 + 16, "every key and form, Base's four plain face keys theirs (two bound), the shoulders")
eq(plan.keys["PADLSHOULDER"], "l1", "L1: its tap")
eq(plan.keys["SHIFT-PADRSHOULDER"], "r1", "R1 with L2 held too")

plan = PB.Plan({ storage = Storage, page = 1, modifiers = false })
eq(plan.keys["PAD1"], nil, "no trigger modifier: Cross not bound plain (L2 + Cross would jump)")
eq(plan.keys["SHIFT-PAD1"], "s8", "its other forms still the click")

eq(PB.Plan({ storage = Storage, page = 4, modifiers = true }), nil, "the special page: nothing")
plan = PB.Plan({ storage = Storage, page = 2, modifiers = true })
eq(plan.keys["PAD1"], "JUMP", "a page with no slots: Cross still jumps, as in gamepad mode")
eq(plan.attrs["gpc-lt-1"], false, "and its slots run nothing")
eq(PB.Plan({ storage = Storage, page = 2, modifiers = false }), nil, "nothing at all to match: nothing")
eq(PB.Plan({ storage = Storage, modifiers = true }), nil, "no page: nothing")

plan = PB.Plan({ storage = Storage, page = 1, modifiers = true, stancePage = 1, stanceLayer = "lt" })
eq(plan.attrs["gpc-stance-layer"], "lt", "the stance bar on L2")
plan = PB.Plan({ storage = Storage, page = 1, modifiers = true, stancePage = 2, stanceLayer = "lt" })
eq(plan.attrs["gpc-stance-layer"], "none", "a stance bar on another page: not here")

-- The snippet ------------------------------------------------------------------------------------
local snippet = assert(loadstring("local self, button, down = ...\n" .. PB.SNIPPET))
local padState = {}
GetGamePadState = function() return { buttons = padState } end
local function Fake(attrs)
    local f = { a = {} }
    for k, v in pairs(attrs) do f.a[k] = v end
    function f:GetAttribute(k) return self.a[k] end
    function f:SetAttribute(k, v) self.a[k] = v end
    return f
end
plan = PB.Plan({ storage = Storage, page = 1, modifiers = true, stancePage = 1, stanceLayer = "lt" })
local btn = Fake(plan.attrs)
btn.a["gpc-lt"], btn.a["gpc-rt"], btn.a["gpc-l1"], btn.a["gpc-r1"] = 7, 8, 5, 6
btn.a["state-bars"] = "0"
eq(snippet(btn, "s2", true), "a", "Base Up: an action")
eq(btn.a["*action-a"], 102, "its slot")
padState[7] = true
eq(snippet(btn, "s2", false), "a", "the release")
eq(btn.a["*action-a"], 102, "runs the press's pick, L2 down since")
padState[7] = nil
padState[8] = true
snippet(btn, "s5", true)
eq(btn.a["*action-a"], 125, "R2 Square")
snippet(btn, "s5", false)
padState[7] = true
snippet(btn, "s8", true)
eq(btn.a["*action-a"], 138, "L2 + R2 Cross")
snippet(btn, "s8", false)
padState[7], padState[8] = nil, nil
eq(snippet(btn, "s8", true), false, "Base Cross through the click: nothing (its plain key jumps)")
eq(snippet(btn, "s8", false), false, "and its release nothing")
padState[5] = true
eq(snippet(btn, "s2", true), false, "L1 held: Blizzard's target bar, nothing")
snippet(btn, "s2", false)
padState[5] = nil
btn.a["state-bars"] = "x"
eq(snippet(btn, "s2", true), false, "possess / vehicle: nothing")
snippet(btn, "s2", false)
-- the state driver's 0 as a number (the game's, 2026-11-29: R2 ran nothing with the stance bar on R2)
btn.a["state-bars"] = 0
padState[7] = true
eq(snippet(btn, "s3", true), "a", "no stance (0, a number): the stance layer's own bar")
eq(btn.a["*action-a"], 113, "L2 Right")
snippet(btn, "s3", false)
padState[7] = nil
btn.a["state-bars"] = 1
padState[7] = true
eq(snippet(btn, "s3", true), false, "a stance (1, a number), not learned: nothing")
snippet(btn, "s3", false)
padState[7] = nil
-- a stance: on L2, learned or not
btn.a["state-bars"] = "1"
padState[7] = true
eq(snippet(btn, "s3", true), false, "a stance not learned: nothing on its bar")
snippet(btn, "s3", false)
btn.a["gpc-stance-1"] = 300
eq(snippet(btn, "s3", true), "a", "learned")
eq(btn.a["*action-a"], 302, "the stance bar's slot 3")
snippet(btn, "s3", false)
padState[7] = nil
snippet(btn, "s3", true)
eq(btn.a["*action-a"], 103, "Base in a stance on L2: Base as ever")
snippet(btn, "s3", false)
-- a stance bar on Base: the d-pad, not the face
btn.a["gpc-stance-layer"] = "base"
snippet(btn, "s1", true)
eq(btn.a["*action-a"], 300, "stance on Base: Left is its first")
snippet(btn, "s1", false)
eq(snippet(btn, "s6", true), false, "its face buttons stay Blizzard's")

-- the shoulders: a tap targets at its release, both held target nothing
btn.a["state-bars"] = "0"
padState = {}
eq(snippet(btn, "l1", true), false, "L1 down: nothing yet")
padState[5] = true
eq(snippet(btn, "l1", false), "f", "L1 up: the next friendly")
eq(btn.a["useOnKeyDown"], false, "acting on the release")
padState[5] = nil
eq(snippet(btn, "r1", true), false, "R1 down")
eq(btn.a["useOnKeyDown"], nil, "a press puts key-down back")
eq(snippet(btn, "r1", false), "e", "R1 up: the next hostile")
-- both: L1 down, R1 down, released either way
padState[5] = true
snippet(btn, "l1", true)
padState[6] = true
snippet(btn, "r1", true)
padState[5] = nil
eq(snippet(btn, "l1", false), false, "L1 up with R1 still held: no target")
padState[6] = nil
eq(snippet(btn, "r1", false), false, "R1 up after: no target")
eq(btn.a["gpc-both"], nil, "the pair forgotten")
eq(snippet(btn, "l1", true), false, "L1 again")
eq(snippet(btn, "l1", false), "f", "a tap targets again")
eq(snippet(btn, "s2", true), "a", "a bar press")
eq(btn.a["useOnKeyDown"], nil, "acts on key-down again")
snippet(btn, "s2", false)

-- Runtime --------------------------------------------------------------------------------------
local combat, gamepadUI = false, false
InCombatLockdown = function() return combat end
local cvars = { GamePadEnable = "1", GamePadEmulateShift = "PADLTRIGGER", GamePadEmulateCtrl = "PADRTRIGGER",
    GamePadEmulateAlt = "NONE", GamepadStanceBarOverride = "1" }
C_CVar = { GetCVar = function(k) return cvars[k] end }
InputUtil = { IsGamepadUIEnabled = function() return gamepadUI end }
C_GamePad = { ButtonBindingToIndex = function(k) return ({ PADLTRIGGER = 6, PADRTRIGGER = 7, PADLSHOULDER = 4, PADRSHOULDER = 5 })[k] end }
GamepadActionBarBindingUtil = { GetGamepadStorageSlotIndexFromPageAndPageUnitSlotID = function(page, id)
    if page ~= 1 or (id >= 5 and id <= 8) then return nil end
    return 200 + id
end }
Enum = { GamepadStanceBarOverride = { None = 1, Page1LeftBar = 2 } }
GamepadCompanionCharDB = nil
local bindings, frames, drivers = {}, {}, {}
CreateFrame = function(kind, name)
    local fr = { kind = kind, name = name, attributes = {}, events = {} }
    function fr:SetAttribute(k, v) self.attributes[k] = v end
    function fr:GetAttribute(k) return self.attributes[k] end
    function fr:RegisterForClicks() end
    function fr:SetSize() end
    function fr:SetPoint() end
    function fr:SetScript(k, fn) self[k] = fn end
    function fr:HookScript(k, fn) self["hook" .. k] = fn end
    function fr:RegisterEvent(e) self.events[e] = true end
    fr.shown = true
    function fr:Show() self.shown = true end
    function fr:Hide() self.shown = false end
    frames[#frames + 1] = fr
    return fr
end
UIParent = {}
SecureHandlerWrapScript = function() end
RegisterStateDriver = function(f, state, text) drivers[state] = text end
ClearOverrideBindings = function(owner) for k, v in pairs(bindings) do if v.owner == owner then bindings[k] = nil end end end
SetOverrideBinding = function(owner, prio, key, cmd) bindings[key] = { owner = owner, prio = prio, cmd = cmd } end
SetOverrideBindingClick = function(owner, prio, key, name, b) bindings[key] = { owner = owner, prio = prio, cmd = "CLICK " .. name .. ":" .. b } end
local ns = { Shared = { CharDB = function()
    if type(GamepadCompanionCharDB) ~= "table" then GamepadCompanionCharDB = {} end
    return GamepadCompanionCharDB
end, State = function()
    if type(GamepadCompanionStateDB) ~= "table" then GamepadCompanionStateDB = {} end
    return GamepadCompanionStateDB
end } }
PB = Load(ns)
check(drivers.bars ~= nil, "the bars' state driver")
local button = frames[1]
eq(button.name, "GamepadCompanionPadBars", "the secure click")
eq(button.attributes["*type-a"], "action", "its pick runs an action")
local owner = frames[2]
check(PB.Apply(), "applied")
check(PB.Active(), "bound with gamepad mode off")
eq(bindings["PAD1"] and bindings["PAD1"].cmd, "JUMP", "Cross: Jump")
eq(bindings["PAD1"].prio, false, "without priority: our priority keys and Blizzard's win")
eq(bindings["PAD3"].cmd, "INTERACTTARGET", "Square: Interact")
eq(bindings["SHIFT-PAD1"].cmd, "CLICK GamepadCompanionPadBars:s8", "L2 + Cross: the click")
eq(bindings["PADDUP"].cmd, "CLICK GamepadCompanionPadBars:s2", "Up: the click")
eq(button.attributes["gpc-base-2"], 202, "Base Up's storage slot")
eq(button.attributes["gpc-lt"], 7, "L2's index in GetGamePadState")
eq(bindings["PADLSHOULDER"].cmd, "CLICK GamepadCompanionPadBars:l1", "L1: its tap")
eq(bindings["PADRTRIGGER"], nil, "R2 not ours")

-- the zoom's frame: awake while the bars are bound, asleep once they are not
local zoomer
for _, fr in ipairs(frames) do if fr.OnUpdate then zoomer = fr end end
check(zoomer and zoomer.shown, "bound: the zoom's frame awake")

-- gamepad mode on: nothing of ours
gamepadUI = true
PB.Apply()
check(not PB.Active(), "gamepad mode: cleared")
zoomer.OnUpdate(zoomer, 0.016)
check(not zoomer.shown, "cleared: the zoom's frame asleep")
gamepadUI = false
PB.Apply()
check(PB.Active() and zoomer.shown, "bound again: awake")
gamepadUI = true
PB.Apply()
eq(bindings["PAD1"], nil, "Cross Blizzard's again")
gamepadUI = false
PB.Apply()
check(PB.Active(), "back on")
-- off in the settings
PB.SetEnabled(false)
check(not PB.Active(), "switched off")
eq(bindings["PADDUP"], nil, "unbound")
PB.SetEnabled(true)
check(PB.Active(), "on again")
-- the pad off in the game
cvars.GamePadEnable = "0"
PB.Apply()
check(not PB.Active(), "GamePadEnable 0: nothing")
cvars.GamePadEnable = "1"
-- a fight: waits
combat = true
check(not PB.Apply(), "in a fight: waits")
combat = false
PB.Apply()
check(PB.Active(), "after it")
-- the stance bar on Page 1 Left, a stance learned
cvars.GamepadStanceBarOverride = "2"
C_ActionBar = { HasBonusActionBar = function() return true end }
GetBonusBarOffset = function() return 1 end
C_GamepadUI = { GetFirstGamepadActionBarStorageSlotIndexForActiveStance = function() return 400 end }
owner.OnEvent(owner, "UPDATE_BONUS_ACTIONBAR")
PB.Apply()
eq(PB.Settings().stance[1], 400, "stance 1 learned")
eq(button.attributes["gpc-stance-1"], 400, "and set")
eq(button.attributes["gpc-stance-layer"], "lt", "on L2")

-- the zoom
eq(PB.ZoomStep(0.1, 1), 0, "the dead zone")
check(PB.ZoomStep(1, 1) < 0, "stick up: closer")
check(PB.ZoomStep(-1, 1) > 0, "stick down: farther")
eq(PB.ZoomStep(1, 0.5), -PB.ZOOM_RATE * 0.5, "full tilt: the rate")
GamepadCompanionDB = nil   -- (Profiles leaves it nil)
local sets = {}
C_CVar.SetCVar = function(k, v) cvars[k] = v; sets[#sets + 1] = k end
cvars.GamePadCameraYawSpeed, cvars.GamePadCameraPitchSpeed = "1.5", "0.9"
PB.Still(true)
eq(cvars.GamePadCameraYawSpeed, "0", "held: turn stilled")
eq(cvars.GamePadCameraPitchSpeed, "0", "and pitch")
eq(GamepadCompanionStateDB.padZoom.GamePadCameraYawSpeed, "1.5", "kept")
PB.Still(true)
eq(GamepadCompanionStateDB.padZoom.GamePadCameraYawSpeed, "1.5", "kept once (not the 0)")
PB.Still(false)
eq(cvars.GamePadCameraYawSpeed, "1.5", "released: back")
eq(cvars.GamePadCameraPitchSpeed, "0.9", "both")
eq(GamepadCompanionStateDB.padZoom, nil, "nothing kept")
-- a login after a crash mid-zoom
GamepadCompanionStateDB.padZoom = { GamePadCameraPitchSpeed = "0.9" }
cvars.GamePadCameraPitchSpeed = "0"
owner.OnEvent(owner, "PLAYER_ENTERING_WORLD")
eq(cvars.GamePadCameraPitchSpeed, "0.9", "a login puts it back")

-- a loot gives the pad back: the cursor off again if it was off
local cursorOn, freelook, cursorSets = false, true, 0
IsGamePadCursorControlEnabled = function() return cursorOn end
IsGamePadFreelookEnabled = function() return freelook end
SetGamePadCursorControl = function(on) cursorOn = on; cursorSets = cursorSets + 1 end
local lootFrame
for _, f in ipairs(frames) do if f.events.LOOT_CLOSED then lootFrame = f end end
check(lootFrame ~= nil, "the loot watcher")
lootFrame.OnEvent(lootFrame, "LOOT_READY")
cursorOn = true                      -- (the game's, with the loot window)
lootFrame.OnEvent(lootFrame, "LOOT_CLOSED")
eq(cursorOn, false, "loot closed: the pad cursor off again")
eq(cursorSets, 1, "once")
-- the cursor already on at the loot (a window open): left as it is
cursorOn = true
lootFrame.OnEvent(lootFrame, "LOOT_READY")
lootFrame.OnEvent(lootFrame, "LOOT_CLOSED")
eq(cursorOn, true, "on before the loot: stays on")
-- a mouse player (no free-look): untouched
cursorOn, freelook = false, false
lootFrame.OnEvent(lootFrame, "LOOT_READY")
cursorOn = true
lootFrame.OnEvent(lootFrame, "LOOT_CLOSED")
eq(cursorOn, true, "no free-look at the loot: untouched")
-- gamepad mode on: not ours
cursorOn, freelook = false, true
gamepadUI = true
PB.Apply()
lootFrame.OnEvent(lootFrame, "LOOT_READY")
cursorOn = true
lootFrame.OnEvent(lootFrame, "LOOT_CLOSED")
eq(cursorOn, true, "gamepad mode: Blizzard's")
gamepadUI = false
PB.Apply()

-- a game setting changed: a camera CVar (autorun's turn, the zoom) applies nothing again
do
    local shared = {}
    hooksecurefunc = hooksecurefunc or function() end   -- (Shared.lua hooks at load)
    assert(loadfile(root .. "/Shared.lua"))("GamepadCompanion", shared)
    ns.Shared.PadCVar = shared.Shared.PadCVar
    local applies, real = 0, PB.Apply
    PB.Apply = function(...) applies = applies + 1; return real(...) end
    local savedTimer = C_Timer
    C_Timer = { After = function(_, fn) fn() end, NewTicker = savedTimer and savedTimer.NewTicker }
    owner.OnEvent(owner, "CVAR_UPDATE", "GamePadTurnWithCamera", "2")
    owner.OnEvent(owner, "CVAR_UPDATE", "GamePadCameraYawSpeed", "0")
    eq(applies, 0, "camera CVars: not applied again")
    owner.OnEvent(owner, "CVAR_UPDATE", "GamePadEmulateShift", "PADLTRIGGER")
    eq(applies, 1, "a gamepad CVar: applied again")
    C_Timer, PB.Apply = savedTimer, real
end

print(("PadBars: %d checks, %d failures"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
