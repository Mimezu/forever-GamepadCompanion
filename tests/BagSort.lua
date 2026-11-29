-- BagSort: hold R3 in the focused bags sorts them; a tap replays R3's old binding.
-- lua5.1 tests/BagSort.lua <addon folder>
local root = arg[1] or "."
local failures, checks = 0, 0
local function check(ok, label)
    checks = checks + 1
    if not ok then failures = failures + 1; io.write("FAIL: " .. label .. "\n") end
end
local function eq(a, b, label) check(a == b, label .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")") end
local function Load(ns)
    assert(loadfile(root .. "/PadLegend.lua"))("GamepadCompanion", ns)
    assert(loadfile(root .. "/BagSort.lua"))("GamepadCompanion", ns)
    return ns.BagSort
end

-- Pure ------------------------------------------------------------------------------------------
CreateFrame = nil
local BS = Load({})
eq(BS.TapMacro("CLICK HaloButton:p1"), "/click HaloButton t1 LeftButton true", "Halo's R3 ring: its macro form")
eq(BS.TapMacro("CLICK GamepadCompanionKeys:p4"), "/click GamepadCompanionKeys p4", "another click: that click")
eq(BS.TapMacro("TOGGLEAUTORUN"), nil, "a game command: nothing")
eq(BS.TapMacro(nil), nil, "nothing on R3")
eq(BS.TapMacro("CLICK GamepadCompanionBagSort:LeftButton"), nil, "never ours")
eq(BS.Countdown("Sort"), "Sort (hold)", "at rest")
eq(BS.Countdown("Sort", 0.1), "Sort 2", "held: thirds of a second left")
eq(BS.Countdown("Sort", 5), "Sort 0", "past the hold")

-- Runtime ---------------------------------------------------------------------------------------
local combat, now, gamepadUI = false, 100, true
InCombatLockdown = function() return combat end
GetTime = function() return now end
InputUtil = { IsGamepadUIEnabled = function() return gamepadUI end }
local sorts = 0
C_Container = { SortBags = function() sorts = sorts + 1 end }
local bindings = { PADRSTICK = { cmd = "CLICK HaloButton:p1" } }
GetBindingAction = function(key) return bindings[key] and bindings[key].cmd end
local ours = {}
ClearOverrideBindings = function(owner) for k, v in pairs(bindings) do if v.owner == owner then bindings[k] = v.under end end end
SetOverrideBindingClick = function(owner, prio, key, name, b)
    bindings[key] = { owner = owner, prio = prio, cmd = "CLICK " .. name .. ":" .. b, under = bindings[key] }
end
local frames = {}
CreateFrame = function(kind, name)
    local f = { kind = kind, name = name, attributes = {}, scripts = {}, shown = false }
    function f:SetAttribute(k, v) self.attributes[k] = v end
    function f:GetAttribute(k) return self.attributes[k] end
    function f:SetScript(k, fn) self.scripts[k] = fn end
    function f:HookScript(k, fn) self.scripts[k] = fn end
    function f:RegisterForClicks() end
    function f:RegisterEvent() end
    function f:SetSize() end
    function f:SetPoint() end
    function f:ClearAllPoints() end
    function f:Hide() self.shown = false end
    function f:Show() self.shown = true end
    function f:SetShown(on) self.shown = on and true or false end
    function f:IsShown() return self.shown end
    function f:GetParent() return self.parent end
    function f:SetParent(p) self.parent = p end
    frames[#frames + 1] = f
    return f
end
UIParent = {}
local bag = CreateFrame("Frame", "ContainerFrameCombinedBags")
bag.shown = true
ContainerFrameCombinedBags = bag
GamepadMode = { FrameControlsManager = { isUIFocused = true, focusedFrame = bag } }
local ns = { Shared = { CharDB = function() GamepadCompanionCharDB = GamepadCompanionCharDB or {}; return GamepadCompanionCharDB end,
    Claim = function() end } }
local theirBox = { name = "their box" }
bag.gamepadFooter = { inputLegend = { promptContainerFrame = theirBox, IsShown = function() return true end } }
local made, anchor
local function Prompt()
    local p = { texts = {} }
    function p:SetPromptText(t) self.text = t end
    function p:EnablePrompt() end
    function p:Show() end
    return p
end
InputPromptLegends = { CreateInputLegend = function()
    made = { prompt = Prompt() }
    function made:GetOrCreatePromptFrameUsingTemplateAndInputs(_, keys) self.keys = keys; return self.prompt end
    function made:ApplyDefaultPromptPositioning() end
    function made:ClearAllPoints() end
    function made:SetPoint(p, rel, rp, x) anchor = { p, rel, rp, x } end
    return made
end }
BS = Load(ns)
local button = frames[2]
eq(button.name, "GamepadCompanionBagSort", "the button")
eq(button.attributes.useOnKeyDown, false, "acts on the release")
BS.Refresh()
check(BS.IsBound(), "bags focused: R3 ours")
eq(bindings.PADRSTICK.cmd, "CLICK GamepadCompanionBagSort:LeftButton", "bound")
eq(bindings.PADRSTICK.prio, true, "with priority")
-- a tap: Halo's ring
button.scripts.PreClick(button, "LeftButton", true)
eq(button.attributes.type, nil, "the press runs nothing")
now = now + 0.2
button.scripts.PreClick(button, "LeftButton", false)
eq(button.attributes.type, "macro", "a tap: a macro")
eq(button.attributes.macrotext, "/click HaloButton t1 LeftButton true", "R3's ring")
button.scripts.PostClick(button, "LeftButton", false)
eq(button.attributes.type, nil, "then nothing again")
eq(sorts, 0, "no sort on a tap")
-- a hold: sorts once, the release replays nothing
local watch
for _, f in ipairs(frames) do if f.scripts.OnUpdate and f ~= button then watch = f end end
button.scripts.PreClick(button, "LeftButton", true)
now = now + 0.5
watch.scripts.OnUpdate(watch, 0.5)
eq(sorts, 0, "not yet")
now = now + 0.4
watch.scripts.OnUpdate(watch, 0.4)
eq(sorts, 1, "held 0.9 s: sorted")
now = now + 0.5
watch.scripts.OnUpdate(watch, 0.5)
eq(sorts, 1, "once")
button.scripts.PreClick(button, "LeftButton", false)
eq(button.attributes.type, nil, "the release after a hold: nothing")
-- focus elsewhere: R3 back
GamepadMode.FrameControlsManager.focusedFrame = {}
BS.Refresh()
check(not BS.IsBound(), "focus away: unbound")
eq(bindings.PADRSTICK.cmd, "CLICK HaloButton:p1", "Halo's ring back on R3")
GamepadMode.FrameControlsManager.focusedFrame = bag
-- gamepad mode off: nothing
gamepadUI = false
BS.Refresh()
check(not BS.IsBound(), "no gamepad mode: not ours")
gamepadUI = true
-- switched off
BS.SetEnabled(false)
check(not BS.IsBound(), "off")
BS.SetEnabled(true)
check(BS.IsBound(), "on")
-- the prompt: our legend's box beside Blizzard's box (not their sizeless legend frame)
BS.Refresh()
check(made ~= nil, "a legend of ours")
eq(made.keys and made.keys[1], "PADRSTICK", "R3's glyph")
eq(made.prompt.text, "Sort (hold)", "at rest")
eq(anchor and anchor[2], theirBox, "beside Blizzard's prompt box")
eq(anchor and anchor[3], "TOPRIGHT", "on its right")
button.scripts.PreClick(button, "LeftButton", true)
now = now + 0.3
watch.scripts.OnUpdate(watch, 0.3)
eq(made.prompt.text, "Sort 1", "held: counting down")
button.scripts.PreClick(button, "LeftButton", false)
button.scripts.PostClick(button, "LeftButton", false)
eq(made.prompt.text, "Sort (hold)", "let go: at rest again")

-- a fight
combat = true
eq(BS.Sort(), false, "no sort in a fight")

print(("BagSort: %d checks, %d failures"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
