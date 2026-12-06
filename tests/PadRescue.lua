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

-- Runtime: a stuck pad, the line, Cross bound to the /reload button -------------------------
local combat = false
InCombatLockdown = function() return combat end
local reloadCalled = 0
ReloadUI = function() reloadCalled = reloadCalled + 1 end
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
SetOverrideBindingClick = function(owner, priority, key, button, mouse)
    overrides[key] = { owner = owner, priority = priority, action = "CLICK " .. button .. ":" .. mouse }
end
local hooks = {}
hooksecurefunc = function(t, name, fn)
    local orig = t[name]
    t[name] = function(...) local a, b = orig(...); fn(...); return a, b end
    hooks[#hooks + 1] = name
end
debugstack = function() return "Interface/AddOns/SomeAddon/Thing.lua:42: in function 'Open'\n[C]: ?" end
C_Timer = { NewTicker = function(_, fn) return { fn = fn } end }

local tainted = {}
local traced = {}
local passage = { shown = {} }
local claims = {}
local ns = {
    Keys = {
        PadSlots = function(into) for k, v in pairs(tainted) do into[k] = v end; return "x" end,
        Trace = function(line, list) traced[#traced + 1] = { line = line, list = list } end,
    },
    Shared = { Claim = function(keys, apply) claims[#claims + 1] = { keys = keys, apply = apply } end },
    Passage = {
        Show = function(owner, spec) passage.shown[owner] = spec end,
        Update = function(owner, spec) passage.shown[owner] = spec end,
        Hide = function(owner) passage.shown[owner] = nil end,
    },
    ControllerModel = { Glyph = function(n) return "[" .. n .. "]" end },
}
R = Load(ns)
local b = _G.GamepadCompanionPadRescue
check(b ~= nil and b.kind == "Button", "the rescue button")
eq(b.attributes.type, "macro", "a macro button")
eq(b.attributes.macrotext, "/reload", "running /reload (securely, from a press: ReloadUI of ours is refused)")
eq(b.attributes.useOnKeyDown, false, "on release")
eq(reloadCalled, 0, "never ReloadUI from our code")
eq(overrides.PAD1, nil, "not stuck: Cross untouched")
eq(passage.shown.pad, nil, "not stuck: no line")

combat = true
R.Stuck("Auctionator")
eq(R.StuckBy(), "Auctionator", "stuck by the blamed addon")
eq(overrides.PAD1, nil, "found in a fight: no binding yet")
eq(passage.shown.pad, nil, "in a fight: no line")
combat = false
local driver = frames[#frames]
driver.scripts.OnEvent(driver, "PLAYER_REGEN_ENABLED")
eq(overrides.PAD1 and overrides.PAD1.action, "CLICK GamepadCompanionPadRescue:LeftButton", "after the fight: Cross on the button")
eq(overrides.PAD1 and overrides.PAD1.priority, true, "with priority")
check(passage.shown.pad ~= nil, "the line comes up")
eq(passage.shown.pad and passage.shown.pad.title, "Pad stuck", "its title")
check(passage.shown.pad and passage.shown.pad.sub:find("[Shp_Cross]  Reload", 1, true) ~= nil, "Cross's glyph, Reload")
check(traced[#traced] and traced[#traced].line:find("RESCUE: Cross runs /reload (pad stuck by Auctionator)", 1, true) ~= nil, "traced once bound")
eq(#claims, 1, "Cross claimed back from Blizzard's rebinds")
eq(claims[1] and claims[1].keys.PAD1, "CLICK GamepadCompanionPadRescue:LeftButton", "the claim's action")
overrides.PAD1 = nil
claims[1].apply("PAD1")
eq(overrides.PAD1 and overrides.PAD1.action, "CLICK GamepadCompanionPadRescue:LeftButton", "taken back")
local n = #traced
R.Stuck("Details")
eq(R.StuckBy(), "Auctionator", "the first addon kept")
eq(#claims, 1, "claimed once")
driver.scripts.OnEvent(driver, "PLAYER_REGEN_DISABLED")
eq(passage.shown.pad, nil, "a fight: the line goes")
check(overrides.PAD1 ~= nil, "the binding stays (works in a fight too)")
b.scripts.PostClick(b, "LeftButton", false)
check(traced[#traced].line:find("RELOAD: Cross", 1, true) ~= nil, "the reload traced on release")


local ns2 = {}
for k, v in pairs(ns) do ns2[k] = v end
-- The catcher --------------------------------------------------------------------------------
local manager = { bindingSetStack = {} }
local bindingWrites = 0
function manager:AddBindingSet() end
function manager:RemoveSet() end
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
check(#hooks >= 13, "the writers hooked (" .. #hooks .. ")")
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
eq(#hooks >= 13 and #hooks < 26, true, "armed once")

io.write(("%d checks, %d failures\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
