-- Self-healing protection against Blizzard Forever's gamepad hand-back taint
-- (docs/PAD-HANDBACK-TAINT.md): when another addon taints InputBindingManager /
-- GamepadMainActionBarFrame, Blizzard's 3 non-bindable plain-Lua OnClick buttons
-- (topBar.Right.ActionButton4 Jump, ActionButton1 Interact, ActionButton3 Back) fail
-- on ApplyPressedStyle before calling RunBinding("JUMP") / InteractUnit / ClearTarget,
-- while spell buttons (secure attributes), sticks and UI navigation keep working.
--
-- Two things here:
-- 1. Self-healing core takeover: the instant hand-back taint is detected (Keys.PadStuckBy
--    or Keys.Blocked -> R.Stuck), PadRescue takes over ONLY those 3 plain unmodified keys
--    with taint-immune bindings (JUMP, INTERACTTARGET, and a SecureActionButtonTemplate
--    macro for /stopcasting + /cleartarget) whenever gameplay core bindings are active
--    (IsOnlyCoreBindingSetActive), and clears them whenever a UI frame/menu/popup takes
--    focus. No /reload required. Yields to GPC's own priority owners (FlightCard, etc.).
-- 2. The first-taint catcher: post-hooks (hooksecurefunc, reads only) on Blizzard's
--    gamepad writers trace TAINT FIRST / TAINT STACK / TAINT READ once a session.
-- Pure: R.New, R.Suspects, R.ReadChecks, R.CoreKeys, R.IsGameplayActive, R.Plan
local _, ns = ...
local R = {}
ns.PadRescue = R

R.BACK_BUTTON = "GamepadCompanionRescueBack"
R.BACK_ACTION = "CLICK " .. R.BACK_BUTTON .. ":LeftButton"
R.FALLBACK_KEYS = { jump = "PAD1", interact = "PAD3", back = "PAD2" }
-- The slots tainted in now and not in before (label -> addon maps): "label=addon", sorted
function R.New(before, now)
    local out = {}
    for label, who in pairs(now or {}) do
        if (before or {})[label] == nil then out[#out + 1] = ("%s=%s"):format(label, tostring(who)) end
    end
    table.sort(out)
    return out
end

-- The stored value read (2026-12-06). Every TAINT FIRST so far came on Blizzard's own path (a
-- bag click, the mailbox, /click quest log or professions), no addon on the stack, the binding
-- stack's slot written clean and only the keys tainted: inside AddBindingSet's BindAll, the
-- taint is a value it reads that some addon wrote before. Checks { label, table, key } (table
-- nil: a global) with isSecure (issecurevariable): the tainted ones, "label=addon", sorted
function R.Suspects(checks, isSecure)
    local out = {}
    for _, c in ipairs(checks or {}) do
        local ok, secure, who
        if c[2] == nil then ok, secure, who = pcall(isSecure, c[3])
        else ok, secure, who = pcall(isSecure, c[2], c[3]) end
        if ok and not secure then out[#out + 1] = ("%s=%s"):format(c[1], tostring(who or "?")) end
    end
    table.sort(out)
    return out
end

-- What BindAll reads, field by field (InputBindingManager, InputFunctionBinding,
-- InputButtonBinding, BindingSetFactory): a binding's own, its set's
R.BINDING_FIELDS = { "Bind", "OnOverbound", "overboundCallback", "boundFunction", "registerTypes",
    "mouseButton", "buttonToClick", "action", "key", "type", "set", "isActive" }
R.SET_FIELDS = { "name", "type", "manager", "bindings", "stayOnTop", "treatBindsAsCore" }
R.MANAGER_FIELDS = { "SetNewActiveKey", "AddBindingSet", "RemoveSet", "activeBindings", "bindingSetStack",
    "coreSet", "coreBindingListenerFunctions" }
R.GLOBALS = { "pairs", "ipairs", "unpack", "type", "error", "table", "SetOverrideBindingClick",
    "SetOverrideBinding", "GamepadSharedUtility", "GamepadMode", "C_Timer", "CreateAndInitFromMixin",
    "GenerateClosure", "GenerateFlatClosure", "GAMEPAD_BUTTON_ANY_DOWN", "GAMEPAD_BUTTON_ANY_DOWN_OR_UP", "UIParent" }

-- The checks for keys newly tainted ({ "PAD1", ... }) after a call on set (or nil): the key's
-- binding before (prev: key -> binding) and now (active), its shared button, the set's
-- bindings, the manager, the globals
function R.ReadChecks(keys, prev, active, set, manager, getGlobal)
    local list = {}
    local function Add(label, t, key) if type(t) == "table" then list[#list + 1] = { label, t, key } end end
    local function Binding(label, b)
        if type(b) ~= "table" then return end
        for _, f in ipairs(R.BINDING_FIELDS) do Add(label .. "." .. f, b, f) end
        local types = rawget(b, "registerTypes")
        if type(types) == "table" then for i = 1, #types do Add(label .. ".registerTypes" .. i, types, i) end end
        local s = rawget(b, "set")
        if type(s) == "table" then for _, f in ipairs(R.SET_FIELDS) do Add(label .. ".set." .. f, s, f) end end
    end
    for _, key in ipairs(keys or {}) do
        local before, now = (prev or {})[key], type(active) == "table" and rawget(active, key) or nil
        if before ~= nil and before ~= now then Binding("prev " .. key, before) end
        Binding("now " .. key, now)
        local name = "InputFunctionBindingButton_" .. tostring(key)
        list[#list + 1] = { "global " .. name, nil, name }
        local button = getGlobal and getGlobal(name)
        Add(name .. ".key", button, "key")
        Add(name .. ".name", button, "name")
    end
    if type(set) == "table" then
        for _, f in ipairs(R.SET_FIELDS) do Add("set." .. f, set, f) end
        local bindings = rawget(set, "bindings")
        if type(bindings) == "table" then
            for k, b in pairs(bindings) do Add("set.bindings." .. tostring(k), bindings, k); Binding("set " .. tostring(k), b) end
        end
    end
    if type(manager) == "table" then
        for _, f in ipairs(R.MANAGER_FIELDS) do Add("manager." .. f, manager, f) end
    end
    for _, g in ipairs(R.GLOBALS) do list[#list + 1] = { "global " .. g, nil, g } end
    return list
end

-- Pure self-healing helpers (reads only, never writes into Blizzard tables) ----------------
local function ButtonName(btn)
    if type(btn) ~= "table" or type(btn.GetName) ~= "function" then return nil end
    local ok, name = pcall(btn.GetName, btn)
    return ok and type(name) == "string" and name or nil
end

-- Discover the physical unmodified pad keys mapped to Interact (ActionButton1),
-- Back (ActionButton3), and Jump (ActionButton4) from InputBindingManager.coreSet.
function R.CoreKeys(manager, root)
    local out = {}
    local bars = type(root) == "table" and type(root.PageUnit) == "table" and root.PageUnit.actionBars
    local right = type(bars) == "table" and type(bars.topBar) == "table" and bars.topBar.Right
    local want = {}
    if type(right) == "table" then
        local n1 = ButtonName(right.ActionButton1)
        local n3 = ButtonName(right.ActionButton3)
        local n4 = ButtonName(right.ActionButton4)
        if n1 then want[n1] = "interact" end
        if n3 then want[n3] = "back" end
        if n4 then want[n4] = "jump" end
    end
    local core = type(manager) == "table" and rawget(manager, "coreSet")
    local bindings = type(core) == "table" and rawget(core, "bindings")
    if type(bindings) == "table" then
        for key, b in pairs(bindings) do
            if type(key) == "string" and not key:find("-", 1, true) and type(b) == "table" then
                local target = rawget(b, "buttonToClick")
                local role = target and want[target]
                if not role and type(target) == "string" then
                    if target:find("Right%.ActionButton1$") or target:find("RightActionButton1$") then role = "interact"
                    elseif target:find("Right%.ActionButton3$") or target:find("RightActionButton3$") then role = "back"
                    elseif target:find("Right%.ActionButton4$") or target:find("RightActionButton4$") then role = "jump" end
                end
                if role and not out[role] then out[role] = key end
            end
        end
    end
    local used = {}
    for _, k in pairs(out) do used[k] = true end
    for role, fallback in pairs(R.FALLBACK_KEYS) do
        if not out[role] and not used[fallback] then
            out[role] = fallback
            used[fallback] = true
        end
    end
    return out
end

-- Read-only mirror of InputBindingManager:IsOnlyCoreBindingSetActive()
function R.IsGameplayActive(manager)
    if type(manager) ~= "table" then return false end
    if rawget(manager, "assumeCoreBindingsUsable") then return true end
    local stack = rawget(manager, "bindingSetStack")
    if type(stack) ~= "table" then return true end
    for _, set in ipairs(stack) do
        if type(set) == "table" and not rawget(set, "treatBindsAsCore") then
            return false
        end
    end
    return true
end

-- Build the override plan for the 3 broken core buttons when gameplay is active.
-- Skips any key currently claimed by another GPC contextual owner (e.g. FlightCard).
function R.Plan(keys, gameplay, isClaimed)
    local plan = {}
    if not gameplay or type(keys) ~= "table" then return plan end
    local function Free(key)
        return type(key) == "string" and key ~= "" and not (isClaimed and isClaimed(key))
    end
    if Free(keys.jump) then
        plan[keys.jump] = { kind = "binding", value = "JUMP", action = "JUMP" }
    end
    if Free(keys.interact) then
        plan[keys.interact] = { kind = "binding", value = "INTERACTTARGET", action = "INTERACTTARGET" }
    end
    if Free(keys.back) then
        plan[keys.back] = { kind = "click", button = R.BACK_BUTTON, mouse = "LeftButton", action = R.BACK_ACTION }
    end
    return plan
end

if not CreateFrame then return end

local Keys, Sh = ns.Keys, ns.Shared
local function Trace(line) if Keys and Keys.Trace then Keys.Trace(line, "errors") end end
local function Combat() return InCombatLockdown and InCombatLockdown() end

-- The catcher -------------------------------------------------------------------------------
local baseline, caught, armed = nil, false, false
local lastClean = "arming"
local function Name(x)
    if type(x) ~= "table" then return x == nil and "" or tostring(x) end
    local ok, name = pcall(function() return x.GetName and x:GetName() end)
    if ok and name then return name end
    return tostring(rawget(x, "name") or rawget(x, "debugName") or "a table")
end
-- The bindings as they were at the last clean look (key -> binding): the "prev" of TAINT READ
local prevBindings = {}
local function Manager() return GamepadSharedUtility and GamepadSharedUtility.InputBindingManager end
local function Snapshot()
    local active = type(Manager()) == "table" and Manager().activeBindings
    local copy = {}
    if type(active) == "table" then for key, b in pairs(active) do copy[key] = b end end
    prevBindings = copy
end
-- Which stored value the binding write read (reads only: issecurevariable)
local function ReadSuspects(fresh, arg)
    if type(issecurevariable) ~= "function" then return end
    local keys = {}
    for _, entry in ipairs(fresh) do
        local key = entry:match("^binding (.-)=")
        if key then keys[#keys + 1] = key end
    end
    local manager = Manager()
    local active = type(manager) == "table" and manager.activeBindings or nil
    local checks = R.ReadChecks(keys, prevBindings, active, arg, manager, function(name) return _G[name] end)
    local found = R.Suspects(checks, issecurevariable)
    local shown = {}
    for i = 1, math.min(#found, 40) do shown[i] = found[i] end
    Trace(("TAINT READ %s (%d of %d checked)"):format(#found > 0 and table.concat(shown, " ") or "none", #found, #checks))
end
local function Look(label, arg)
    if caught or not baseline or not (Keys and Keys.PadSlots) then return end
    local now = {}
    if not pcall(Keys.PadSlots, now) then return end
    local fresh = R.New(baseline, now)
    if #fresh == 0 then lastClean = label; pcall(Snapshot); return end
    caught = true
    Trace(("TAINT FIRST %s after %s(%s); clean after %s"):format(table.concat(fresh, " "), label, Name(arg), lastClean))
    local stack = type(debugstack) == "function" and debugstack(2, 40, 0) or "?"
    Trace("TAINT STACK " .. (stack:gsub("Interface/AddOns/", ""):gsub("\n", " | ")))
    pcall(ReadSuspects, fresh, arg)
end
R.Look = Look
-- Hooked once Blizzard's gamepad code is there (login); what was tainted already is the
-- baseline (traced), only a new slot counts
local function Arm()
    if armed or not (Keys and Keys.PadSlots) then return end
    local fcm = GamepadMode and GamepadMode.FrameControlsManager
    local ibm = GamepadSharedUtility and GamepadSharedUtility.InputBindingManager
    if type(fcm) ~= "table" or type(ibm) ~= "table" then return end
    armed = true
    baseline = {}
    pcall(Keys.PadSlots, baseline)
    local already = R.New({}, baseline)
    if #already > 0 then Trace("TAINT at login " .. table.concat(already, " ")) end
    local function Hook(t, method, isMethod, syncAfter)
        if type(t) == "table" and type(t[method]) == "function" then
            hooksecurefunc(t, method, function(a, b)
                Look(method, isMethod and b or a)
                if syncAfter then R.ScheduleSync() end
            end)
        end
    end
    for _, m in ipairs({ "FrameShown", "FrameHidden", "SetUIFocusState", "SetFallThroughCatcherActive",
        "HandlePopupShown", "HandlePopupHide", "FocusNextFrame", "FocusPreviousFrame" }) do Hook(fcm, m, true, false) end
    for _, m in ipairs({ "AddBindingSet", "RemoveSet", "ClearBindings", "AssumeCoreBindingsAreUsable" }) do
        Hook(ibm, m, true, true)
    end
    if type(GamepadMode) == "table" then
        for _, f in ipairs({ "ActivateBindingGroup", "DeactivateBindingGroup" }) do Hook(GamepadMode, f, false, false) end
    end
end
R.Arm = Arm

-- Self-healing core takeover ----------------------------------------------------------------
local stuckBy, bound, healed, pending, syncQueued = nil, false, false, false, false
local rescueClaims = {}   -- live key -> action table registered with Sh.Claim

local backBtn = CreateFrame("Button", R.BACK_BUTTON, UIParent, "SecureActionButtonTemplate")
backBtn:SetSize(1, 1)
backBtn:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -20, 20)
backBtn:RegisterForClicks("AnyDown")
backBtn:SetAttribute("type", "macro")
backBtn:SetAttribute("macrotext", "/stopcasting\n/cleartarget")

local owner = CreateFrame("Frame", "GamepadCompanionPadRescueKey")

local function GamepadUIEnabled()
    local U = _G.InputUtil
    if type(U) == "table" and type(U.IsGamepadUIEnabled) == "function" then
        local ok, on = pcall(U.IsGamepadUIEnabled)
        if ok then return on == true end
    end
    return true
end

local function IsOtherClaimed(key)
    return Sh and Sh.IsClaimed and Sh.IsClaimed(key, rescueClaims) or false
end

local function Sync()
    if not stuckBy then return false end
    if Combat() then pending = true; return false end
    pending = false
    for k in pairs(rescueClaims) do rescueClaims[k] = nil end
    if ClearOverrideBindings then ClearOverrideBindings(owner) end
    local manager = Manager()
    local gameplay = GamepadUIEnabled() and (manager == nil or R.IsGameplayActive(manager))
    local keys = R.CoreKeys(manager, _G.GamepadMainActionBarFrame)
    local plan = R.Plan(keys, gameplay, IsOtherClaimed)
    local any = false
    for key, entry in pairs(plan) do
        if entry.kind == "binding" and SetOverrideBinding then
            SetOverrideBinding(owner, true, key, entry.value)
            rescueClaims[key] = entry.action
            any = true
        elseif entry.kind == "click" and SetOverrideBindingClick then
            SetOverrideBindingClick(owner, true, key, entry.button, entry.mouse)
            rescueClaims[key] = entry.action
            any = true
        end
    end
    bound = any
    if bound and not healed then
        healed = true
        Trace(("RESCUE: self-healed Jump=%s Interact=%s Back=%s (taint by %s)"):format(
            tostring(keys.jump or "-"), tostring(keys.interact or "-"), tostring(keys.back or "-"), stuckBy))
    end
    return bound
end
R.Sync = Sync
R.Bind = Sync

function R.ScheduleSync()
    if not stuckBy or syncQueued then return end
    if C_Timer and C_Timer.After then
        syncQueued = true
        C_Timer.After(0, function()
            syncQueued = false
            Sync()
        end)
    else
        Sync()
    end
end

local claimed = false
-- Keys says Blizzard's hand-back is tainted (addon: the one the game blames)
function R.Stuck(addon)
    if stuckBy then return true end
    stuckBy = tostring(addon or "?")
    Arm()
    if not claimed and Sh and Sh.Claim then
        claimed = true
        Sh.Claim(rescueClaims, function() Sync() end)
    end
    Sync()
    R.ScheduleSync()
    return true
end
function R.StuckBy() return stuckBy end
function R.Bound() return bound end
function R.Healed() return healed end

local driver = CreateFrame("Frame")
driver:RegisterEvent("PLAYER_LOGIN")
driver:RegisterEvent("PLAYER_ENTERING_WORLD")
driver:RegisterEvent("PLAYER_REGEN_ENABLED")
driver:RegisterEvent("GAME_PAD_ACTIVE_CHANGED")
driver:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_ENABLED" then
        if stuckBy and (pending or not bound) then Sync() end
        return
    end
    if event == "GAME_PAD_ACTIVE_CHANGED" then
        if stuckBy then Sync() end
        return
    end
    Arm()
    -- (a write no hook saw: the time it was found, once a second out of combat)
    if C_Timer and C_Timer.NewTicker and not R.ticker then
        R.ticker = C_Timer.NewTicker(1, function() if not Combat() then Look("the 1 s check") end end)
    end
end)
