-- PadRescue: the held Cross that reloads a stuck pad, and the first-taint catcher.
-- lua5.1 tests/PadRescue.lua <addon folder>
local root = arg[1] or "."
local failures, checks = 0, 0
local function check(ok, label)
    checks = checks + 1
    if not ok then failures = failures + 1; io.write("FAIL: " .. label .. "\n") end
end
local function eq(a, b, label) check(a == b, label .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")") end
local function Load(ns)
    local chunk = assert(loadfile(root .. "/PadRescue.lua"))
    chunk("GamepadCompanion", ns)
    return ns.PadRescue
end

-- Pure ------------------------------------------------------------------------------------
CreateFrame = nil
local R = Load({})
local new = R.New({ ["top.style"] = "X" }, { ["top.style"] = "X", ["binding PADLTRIGGER"] = "Auctionator", catcher = "Y" })
eq(#new, 2, "two new slots")
eq(new[1], "binding PADLTRIGGER=Auctionator", "sorted, label=addon")
eq(new[2], "catcher=Y", "second")
eq(#R.New({ a = "X" }, { a = "X" }), 0, "nothing new")
eq(#R.New(nil, nil), 0, "no maps")

-- TAINT READ: which stored value the binding write read
local marks = {}   -- table -> key -> addon; marks.globals: name -> addon
local function Secure(t, k)
    if k == nil then local who = (marks.globals or {})[t]; return who == nil, who end
    local who = (marks[t] or {})[k]
    return who == nil, who
end
local s = R.Suspects({ { "a.x", { }, "x" }, { "global pairs", nil, "pairs" } }, Secure)
eq(#s, 0, "all secure: none")
local tb = {}
marks[tb] = { OnOverbound = "Auctionator" }
marks.globals = { unpack = "Other" }
s = R.Suspects({ { "prev PAD1.OnOverbound", tb, "OnOverbound" }, { "global unpack", nil, "unpack" }, { "b", tb, "key" } }, Secure)
eq(#s, 2, "two tainted")
eq(s[1], "global unpack=Other", "sorted: the global")
eq(s[2], "prev PAD1.OnOverbound=Auctionator", "the previous binding's method")
s = R.Suspects({ { "boom", tb, "x" } }, function() error("no") end)
eq(#s, 0, "an error reads as nothing")
marks = {}

local setT = { name = "Footer_9", type = "InputBindingSet", bindings = {} }
local newB = { key = "PAD1", type = "InputFunctionBinding", set = setT, registerTypes = { "AnyDown", "AnyUp" } }
setT.bindings.PAD1 = newB
local oldB = { key = "PAD1", type = "InputFunctionBinding" }
local button = { key = "PAD1", name = "InputFunctionBindingButton_PAD1" }
local readChecks = R.ReadChecks({ "PAD1" }, { PAD1 = oldB }, { PAD1 = newB }, setT, { activeBindings = {} },
    function(name) return name == "InputFunctionBindingButton_PAD1" and button or nil end)
local labels = {}
for _, c in ipairs(readChecks) do labels[c[1]] = c end
check(labels["prev PAD1.OnOverbound"] and labels["prev PAD1.OnOverbound"][2] == oldB, "the key's binding before: its OnOverbound")
check(labels["now PAD1.registerTypes2"] ~= nil, "the binding's register types, each")
check(labels["now PAD1.set.name"] ~= nil, "the binding's set")
check(labels["InputFunctionBindingButton_PAD1.key"] and labels["InputFunctionBindingButton_PAD1.key"][2] == button, "the shared button's key")
check(labels["global InputFunctionBindingButton_PAD1"] and labels["global InputFunctionBindingButton_PAD1"][2] == nil, "the shared button's global")
check(labels["set.bindings.PAD1"] ~= nil and labels["set PAD1.Bind"] ~= nil, "the set's bindings")
check(labels["manager.SetNewActiveKey"] ~= nil, "the manager's method")
check(labels["global SetOverrideBindingClick"] ~= nil and labels["global unpack"] ~= nil, "the globals it calls")
local same = R.ReadChecks({ "PAD1" }, { PAD1 = newB }, { PAD1 = newB }, nil, nil, nil)
local hasPrev = false
for _, c in ipairs(same) do if c[1]:find("^prev ") then hasPrev = true end end
check(not hasPrev, "the same binding before and now: no prev")
eq(#R.ReadChecks(nil, nil, nil, nil, nil, nil), #R.GLOBALS, "nothing known: only the globals")

-- Pure self-healing helpers: CoreKeys, IsGameplayActive, Plan -------------------------------
local mockRoot = {
    PageUnit = {
        actionBars = {
            topBar = {
                Right = {
                    ActionButton1 = { GetName = function() return "TopRightBtn1" end },
                    ActionButton3 = { GetName = function() return "TopRightBtn3" end },
                    ActionButton4 = { GetName = function() return "TopRightBtn4" end },
                },
            },
        },
    },
}
local mockMgr = {
    coreSet = {
        bindings = {
            PAD1 = { key = "PAD1", buttonToClick = "TopRightBtn1" },
            PAD2 = { key = "PAD2", buttonToClick = "TopRightBtn3" },
            PAD4 = { key = "PAD4", buttonToClick = "TopRightBtn4" },
            ["SHIFT-PAD1"] = { key = "SHIFT-PAD1", buttonToClick = "TopRightBtn1" },
        },
    },
    bindingSetStack = {},
}
local ck = R.CoreKeys(mockMgr, mockRoot)
eq(ck.interact, "PAD1", "CoreKeys discovers interact key from coreSet")
eq(ck.back, "PAD2", "CoreKeys discovers back key from coreSet")
eq(ck.jump, "PAD4", "CoreKeys discovers jump key from coreSet")

local fb = R.CoreKeys(nil, nil)
eq(fb.jump, "PAD1", "fallback jump")
eq(fb.interact, "PAD3", "fallback interact")
eq(fb.back, "PAD2", "fallback back")

eq(R.IsGameplayActive(mockMgr), true, "empty stack: gameplay active")
mockMgr.bindingSetStack = { { treatBindsAsCore = true } }
eq(R.IsGameplayActive(mockMgr), true, "treatBindsAsCore only: gameplay active")
mockMgr.bindingSetStack = { { treatBindsAsCore = false } }
eq(R.IsGameplayActive(mockMgr), false, "UI binding set on stack: UI active")
mockMgr.assumeCoreBindingsUsable = true
eq(R.IsGameplayActive(mockMgr), true, "assumeCoreBindingsUsable overrides stack")
mockMgr.assumeCoreBindingsUsable = false
mockMgr.bindingSetStack = {}

local pGame = R.Plan(ck, true, function(k) return k == "PAD2" end)
eq(pGame.PAD4 and pGame.PAD4.value, "JUMP", "plan maps jump to JUMP")
eq(pGame.PAD1 and pGame.PAD1.value, "INTERACTTARGET", "plan maps interact to INTERACTTARGET")
eq(pGame.PAD2, nil, "plan yields claimed key (e.g. FlightCard on PAD2)")
local pUI = R.Plan(ck, false)
eq(next(pUI), nil, "UI focused: empty plan")

-- Runtime: self-healing core takeover + UI focus handoff ------------------------------------
local combat = false
InCombatLockdown = function() return combat end
local frames = {}
CreateFrame = function(kind, name)
    local fr = { kind = kind, name = name, scripts = {}, events = {}, attributes = {} }
    function fr:SetScript(k, fn) self.scripts[k] = fn end
    function fr:HookScript(k, fn) self.scripts[k] = fn end
    function fr:RegisterEvent(e) self.events[e] = true end
    function fr:SetAttribute(k, v) self.attributes[k] = v end
    function fr:RegisterForClicks(...) self.clicks = { ... } end
    function fr:SetSize() end
    function fr:SetPoint() end
    if name then _G[name] = fr end
    frames[#frames + 1] = fr
    return fr
end
UIParent = {}
local overrides = {}
SetOverrideBinding = function(owner, priority, key, action)
    overrides[key] = { owner = owner, priority = priority, action = action }
end
SetOverrideBindingClick = function(owner, priority, key, button, mouse)
    overrides[key] = { owner = owner, priority = priority, action = "CLICK " .. button .. ":" .. mouse }
end
ClearOverrideBindings = function(owner)
    for k, v in pairs(overrides) do
        if v.owner == owner then overrides[k] = nil end
    end
end
local hooks = {}
hooksecurefunc = function(t, name, fn)
    local orig = t[name]
    t[name] = function(...) local a, b = orig(...); fn(...); return a, b end
    hooks[#hooks + 1] = name
end
debugstack = function() return "Interface/AddOns/SomeAddon/Thing.lua:42: in function 'Open'\n[C]: ?" end
local timers = {}
C_Timer = {
    NewTicker = function(_, fn) return { fn = fn } end,
    After = function(_, fn) timers[#timers + 1] = fn end,
}
local function FlushTimers()
    while #timers > 0 do
        local fn = table.remove(timers, 1)
        fn()
    end
end

local gamepadUI = true
InputUtil = { IsGamepadUIEnabled = function() return gamepadUI end }
GamepadMainActionBarFrame = mockRoot
local runtimeMgr = {
    coreSet = mockMgr.coreSet,
    bindingSetStack = {},
}
function runtimeMgr:AddBindingSet(set) table.insert(self.bindingSetStack, set) end
function runtimeMgr:RemoveSet(set)
    for i, s in ipairs(self.bindingSetStack) do
        if s == set then table.remove(self.bindingSetStack, i); break end
    end
end
function runtimeMgr:ClearBindings() self.bindingSetStack = {} end
function runtimeMgr:AssumeCoreBindingsAreUsable(v) self.assumeCoreBindingsUsable = v end
local runtimeFcm = {}
for _, m in ipairs({ "FrameShown", "FrameHidden", "SetUIFocusState", "SetFallThroughCatcherActive",
    "HandlePopupShown", "HandlePopupHide", "FocusNextFrame", "FocusPreviousFrame" }) do runtimeFcm[m] = function() end end
GamepadMode = { FrameControlsManager = runtimeFcm, ActivateBindingGroup = function() end, DeactivateBindingGroup = function() end }
GamepadSharedUtility = { InputBindingManager = runtimeMgr }

local tainted = {}
local traced = {}
local claims = {}
local externalClaimed = {}
local ns = {
    Keys = {
        PadSlots = function(into) for k, v in pairs(tainted) do into[k] = v end; return "x" end,
        Trace = function(line, list) traced[#traced + 1] = { line = line, list = list } end,
    },
    Shared = {
        Claim = function(keys, apply) claims[#claims + 1] = { keys = keys, apply = apply } end,
        IsClaimed = function(key, except) return externalClaimed[key] == true end,
    },
}
R = Load(ns)
local backBtn = _G.GamepadCompanionRescueBack
check(backBtn ~= nil and backBtn.kind == "Button", "the rescue back button")
eq(backBtn.attributes.type, "macro", "back button is a secure macro")
eq(backBtn.attributes.macrotext, "/stopcasting\n/cleartarget", "back macro stops casting and clears target")
eq(overrides.PAD1, nil, "not stuck: PAD1 untouched")
eq(overrides.PAD4, nil, "not stuck: PAD4 untouched")

combat = true
eq(R.Stuck("Auctionator"), true, "R.Stuck returns true (self-heal engaged)")
eq(R.StuckBy(), "Auctionator", "stuck by the blamed addon")
eq(overrides.PAD4, nil, "found in a fight: no binding yet")
combat = false
local driver = frames[#frames]
driver.scripts.OnEvent(driver, "PLAYER_REGEN_ENABLED")
eq(overrides.PAD4 and overrides.PAD4.action, "JUMP", "after combat: jump healed via JUMP")
eq(overrides.PAD1 and overrides.PAD1.action, "INTERACTTARGET", "after combat: interact healed via INTERACTTARGET")
eq(overrides.PAD2 and overrides.PAD2.action, "CLICK GamepadCompanionRescueBack:LeftButton", "after combat: back healed via secure macro")
eq(overrides.PAD4 and overrides.PAD4.priority, true, "with priority")
eq(R.Healed(), true, "healed flag set")
check(traced[#traced] and traced[#traced].line:find("RESCUE: self-healed Jump=PAD4 Interact=PAD1 Back=PAD2 (taint by Auctionator)", 1, true) ~= nil, "traced once healed")
eq(#claims, 1, "live claims table registered once")

-- UI panel opens -> rescue clears so SmartNavigation owns PAD1/PAD2/PAD4
local uiSet = { name = "Bags", treatBindsAsCore = false }
runtimeMgr:AddBindingSet(uiSet)
FlushTimers()
eq(overrides.PAD1, nil, "UI focused: PAD1 cleared for Blizzard UI")
eq(overrides.PAD2, nil, "UI focused: PAD2 cleared for Blizzard UI")
eq(overrides.PAD4, nil, "UI focused: PAD4 cleared for Blizzard UI")
eq(R.Bound(), false, "Bound() false while UI focused")

-- UI panel closes -> rescue re-applies automatically
runtimeMgr:RemoveSet(uiSet)
FlushTimers()
eq(overrides.PAD4 and overrides.PAD4.action, "JUMP", "UI closed: jump restored")
eq(overrides.PAD1 and overrides.PAD1.action, "INTERACTTARGET", "UI closed: interact restored")
eq(overrides.PAD2 and overrides.PAD2.action, "CLICK GamepadCompanionRescueBack:LeftButton", "UI closed: back restored")

-- Another GPC module claims PAD2 (e.g. FlightCard) -> rescue yields PAD2
externalClaimed.PAD2 = true
R.Sync()
eq(overrides.PAD2, nil, "yields PAD2 to external GPC claim")
eq(overrides.PAD4 and overrides.PAD4.action, "JUMP", "jump still healed")
externalClaimed.PAD2 = false

-- Gamepad UI disabled -> rescue clears
gamepadUI = false
driver.scripts.OnEvent(driver, "GAME_PAD_ACTIVE_CHANGED")
eq(overrides.PAD4, nil, "gamepad UI off: overrides cleared")
gamepadUI = true
driver.scripts.OnEvent(driver, "GAME_PAD_ACTIVE_CHANGED")
eq(overrides.PAD4 and overrides.PAD4.action, "JUMP", "gamepad UI back on: overrides restored")

-- Second Stuck call keeps first blamed addon
R.Stuck("Details")
eq(R.StuckBy(), "Auctionator", "the first addon kept")
eq(#claims, 1, "claimed once")

-- The catcher --------------------------------------------------------------------------------
local ns2 = {}
for k, v in pairs(ns) do ns2[k] = v end
hooks = {}
local manager = { bindingSetStack = {} }
function manager:AddBindingSet() end
function manager:RemoveSet() end
function manager:ClearBindings() end
function manager:AssumeCoreBindingsAreUsable() end
local named = { GetName = function() return "AuctionHouseFrame" end }
local fcm = {}
for _, m in ipairs({ "FrameShown", "FrameHidden", "SetUIFocusState", "SetFallThroughCatcherActive",
    "HandlePopupShown", "HandlePopupHide", "FocusNextFrame", "FocusPreviousFrame" }) do fcm[m] = function() end end
GamepadMode = { FrameControlsManager = fcm, ActivateBindingGroup = function() end, DeactivateBindingGroup = function() end }
GamepadSharedUtility = { InputBindingManager = manager }
traced = {}
tainted = { ["top.style"] = "Old" }
local R3 = Load(ns2)
R3.Arm()
check(#hooks >= 14, "the writers hooked (" .. #hooks .. ")")
check(traced[1] and traced[1].line:find("TAINT at login top.style=Old", 1, true) ~= nil, "what was tainted at login: traced")
local before = #traced
local oldL2 = { key = "PADLTRIGGER", type = "InputFunctionBinding" }
local newL2 = { key = "PADLTRIGGER", type = "InputFunctionBinding" }
manager.activeBindings = { PADLTRIGGER = oldL2 }
local readMarks = { [oldL2] = { OnOverbound = "Spoken" } }
issecurevariable = function(t, k)
    if k == nil then return true end
    local who = (readMarks[t] or {})[k]
    return who == nil, who
end
fcm.FrameShown(fcm, named)
eq(#traced, before, "nothing new: nothing traced")
tainted["binding PADLTRIGGER"] = "Auctionator"
manager.activeBindings = { PADLTRIGGER = newL2 }
GamepadMode.ActivateBindingGroup({ name = "FrameControlsManagerBindings" })
local first = traced[before + 1] and traced[before + 1].line or ""
check(first:find("TAINT FIRST binding PADLTRIGGER=Auctionator after ActivateBindingGroup(FrameControlsManagerBindings)", 1, true) ~= nil,
    "the first new slot, the call and its argument: " .. first)
check(first:find("clean after FrameShown", 1, true) ~= nil, "the last clean call named")
check(not first:find("top.style", 1, true), "the old taint isn't new")
local stack = traced[before + 2] and traced[before + 2].line or ""
check(stack:find("TAINT STACK SomeAddon/Thing.lua:42", 1, true) ~= nil, "the caller's stack: " .. stack)
local read = traced[before + 3] and traced[before + 3].line or ""
check(read:find("TAINT READ prev PADLTRIGGER.OnOverbound=Spoken (1 of ", 1, true) ~= nil,
    "the stored value read: the key's binding before, from the last clean look: " .. read)
tainted.catcher = "Other"
fcm.FrameHidden(fcm, named)
eq(#traced, before + 3, "once a session")
R3.Arm()
eq(#hooks >= 14 and #hooks < 28, true, "armed once")

io.write(("%d checks, %d failures\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
