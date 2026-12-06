-- The pad without Blizzard's gamepad mode: the same bars as in it, or nothing.
--
-- With gamepad mode off (InputUtil.IsGamepadUIEnabled false) and the pad on (GamePadEnable),
-- the d-pad and the face buttons play the gamepad bars as the Controller window shows them:
-- each layer's slot (Base, L2, R2, L2 + R2) on the page gamepad mode is on, its storage slot
-- used as gamepad mode uses it. Base's fixed face buttons: Cross jumps, Square interacts (the
-- game's own JUMP and INTERACTTARGET); Triangle (Target menu) and Circle (Back) stay unbound.
-- A stance, form or stealth bar takes the bar gamepad mode gives it (GamepadStanceBarOverride),
-- on its page. L1 / R1 (asked, as in your gamepad mode): a tap targets the next friendly /
-- hostile at its release; both held, the right stick sets the camera's distance (up closer),
-- the camera's turn and pitch stilled meanwhile. After a loot, the game's pad cursor (R2 its
-- left click) is turned off again. Nothing else: no sticks, no menus.
--
-- Anything that wouldn't match runs nothing, never something else:
--   a possess, override or vehicle bar, the special page; L1 / R1 held (Blizzard's target bars);
--   a stance whose gamepad bar isn't known yet (learned the first time you're in it);
--   Cross and Square on Base when L2 / R2 don't send a modifier (GamePadEmulate*): a plain
--   Cross bound to Jump would jump with L2 held too.
--
-- How: the plain key and every Alt / Ctrl / Shift form of it run one secure click
-- (GamepadCompanionPadBars:s<n>, n the slot 1-8), bound out of combat without priority, so
-- every priority binding of ours (Fishing, PadRescue, BankMove, FlightCard) and Blizzard's
-- still wins. At the press the snippet reads L2 / R2 / L1 / R1 from GetGamePadState, picks
-- that layer's storage slot and runs it as an action; the release runs the press's pick.
-- Only Base's Cross and Square go on their plain key as the game command itself.
-- Pure: PB.Combos, PB.TriggerPrefixes, PB.StanceTarget, PB.Plan (tests/PadBars.lua)
local _, ns = ...
local PB = {}
ns.PadBars = PB

PB.BUTTON = "GamepadCompanionPadBars"
PB.LAYERS = { "base", "lt", "rt", "both" }
-- Bar slots in Blizzard's order (ControllerModel C.SLOTS): d-pad left, up, right, down; face
-- left, up, right, down
PB.KEYS = { "PADDLEFT", "PADDUP", "PADDRIGHT", "PADDDOWN", "PAD3", "PAD4", "PAD2", "PAD1" }
-- Base's fixed face buttons (C.FIXED): the game command each is, or false (unbound)
PB.FIXED = { [5] = "INTERACTTARGET", [6] = false, [7] = false, [8] = "JUMP" }
PB.PAGES = 3

-- Every modifier form of a key, in WoW's order (Alt, Ctrl, Shift)
function PB.Combos()
    local out = {}
    for _, alt in ipairs({ "", "ALT-" }) do
        for _, ctrl in ipairs({ "", "CTRL-" }) do
            for _, shift in ipairs({ "", "SHIFT-" }) do out[#out + 1] = alt .. ctrl .. shift end
        end
    end
    table.sort(out, function(a, b) return #a < #b or (#a == #b and a < b) end)
    return out
end

-- emulate: { ALT = key, CTRL = key, SHIFT = key } (the GamePadEmulate CVars). True when L2 and
-- R2 each send a modifier of their own: a plain face key then means no trigger held
function PB.TriggerSendsModifier(emulate)
    if type(emulate) ~= "table" then return false end
    local l, r
    for _, mod in ipairs({ "ALT", "CTRL", "SHIFT" }) do
        local key = type(emulate[mod]) == "string" and emulate[mod]:upper() or ""
        if key == "PADLTRIGGER" then l = mod end
        if key == "PADRTRIGGER" then r = mod end
    end
    return l ~= nil and r ~= nil and l ~= r
end

-- The stance bar's place from GamepadStanceBarOverride's enum name: page, layer; nil for None
local BAR_LAYER = { Top = "base", Left = "lt", Right = "rt", Bottom = "both" }
function PB.StanceTarget(name)
    if type(name) ~= "string" then return nil end
    local page, bar = name:match("^Page(%d)(%a+)Bar$")
    page = tonumber(page)
    if not page or not BAR_LAYER[bar] then return nil end
    return page, BAR_LAYER[bar]
end

-- What to bind and set. o:
--   storage(page, layer, slot) -> storage slot or nil
--   page        the gamepad page now (1-3; else nothing)
--   modifiers   PB.TriggerSendsModifier
--   stancePage, stanceLayer   where a stance bar goes (nil: nowhere)
-- Returns { keys = { [bind key] = command | click name }, attrs = { [name] = value } }, or
-- nil (nothing at all)
function PB.Plan(o)
    if type(o) ~= "table" or type(o.storage) ~= "function" then return nil end
    local page = o.page
    if type(page) ~= "number" or page < 1 or page > PB.PAGES then return nil end
    local keys, attrs, any = {}, {}, false
    local stanceLayer = (o.stancePage == page) and o.stanceLayer or nil
    attrs["gpc-stance-layer"] = stanceLayer or "none"
    for slot, key in ipairs(PB.KEYS) do
        local click = "s" .. slot
        attrs["gpc-slot-" .. click] = slot
        for _, layer in ipairs(PB.LAYERS) do
            local fixed = layer == "base" and PB.FIXED[slot] ~= nil
            local id = not fixed and o.storage(page, layer, slot) or nil
            attrs["gpc-" .. layer .. "-" .. slot] = id or false
            if id then any = true end
        end
        for _, prefix in ipairs(PB.Combos()) do
            if prefix == "" and PB.FIXED[slot] ~= nil then
                -- (Base's own: the command itself, only when a held trigger can't come plain)
                if PB.FIXED[slot] and o.modifiers then keys[key] = PB.FIXED[slot]; any = true end
            else
                keys[prefix .. key] = click
            end
        end
    end
    -- (L1 / R1: friendly and hostile targets, a tap; held together, the zoom)
    for _, prefix in ipairs(PB.Combos()) do
        keys[prefix .. "PADLSHOULDER"], keys[prefix .. "PADRSHOULDER"] = "l1", "r1"
    end
    if not any and not stanceLayer then return nil end
    return { keys = keys, attrs = attrs }
end

--[[ The secure click (pre-body: self, button, down). button: "s1".."s8". Attributes, set out
of combat:
  gpc-lt / gpc-rt / gpc-l1 / gpc-r1   the pad keys' indexes in GetGamePadState().buttons
  gpc-<layer>-<n>     that layer's storage slot for slot n, or false
  gpc-stance-layer    the layer a stance bar takes on this page, or "none"
  gpc-stance-<b>      [bonusbar:b]'s first gamepad storage slot (learned)
  gpc-slot-s<n>       n (no string methods in the snippet)
  state-bars          the state driver: "x" (possess, override, vehicle), "0", or the bonus bar ]]
PB.SNIPPET = [[
    self:SetAttribute("useOnKeyDown", nil)
    if button == "l1" or button == "r1" then
        -- (a tap targets at its release; both held, for the zoom, target nothing)
        local st = GetGamePadState()
        local p = st and st.buttons
        local oi = self:GetAttribute(button == "l1" and "gpc-r1" or "gpc-l1")
        local other = p and oi and p[oi] and true or false
        if down then
            if other then self:SetAttribute("gpc-both", true) end
            return false
        end
        if self:GetAttribute("gpc-both") then
            if not other then self:SetAttribute("gpc-both", nil) end
            return false
        end
        self:SetAttribute("useOnKeyDown", false)
        return button == "l1" and "f" or "e"
    end
    local memo = "gpc-pick-" .. button
    if not down then
        local id = self:GetAttribute(memo)
        self:SetAttribute(memo, nil)
        if not id then return false end
        self:SetAttribute("*action-a", id)
        return "a"
    end
    self:SetAttribute(memo, nil)
    local bars = self:GetAttribute("state-bars")
    if bars == "x" then return false end
    local state = GetGamePadState()
    local pad = state and state.buttons
    if not pad then return false end
    local li, ri = self:GetAttribute("gpc-l1"), self:GetAttribute("gpc-r1")
    if (li and pad[li]) or (ri and pad[ri]) then return false end
    local lti, rti = self:GetAttribute("gpc-lt"), self:GetAttribute("gpc-rt")
    local lt = lti and pad[lti] and true or false
    local rt = rti and pad[rti] and true or false
    local layer = (lt and rt and "both") or (lt and "lt") or (rt and "rt") or "base"
    local slot = self:GetAttribute("gpc-slot-" .. button)
    if not slot then return false end
    local id
    -- (Base's face buttons are Blizzard's own, under a stance bar too)
    -- (the state driver hands numbers back as numbers: 0, not "0")
    if bars and bars ~= "0" and bars ~= 0 and layer == self:GetAttribute("gpc-stance-layer") and not (layer == "base" and slot >= 5) then
        local first = self:GetAttribute("gpc-stance-" .. bars)
        if not first then return false end
        id = first + slot - 1
    else
        id = self:GetAttribute("gpc-" .. layer .. "-" .. slot)
    end
    if not id then return false end
    self:SetAttribute(memo, id)
    self:SetAttribute("*action-a", id)
    return "a"
]]
PB.STATES = "[overridebar][possessbar][vehicleui]x;[bonusbar:1]1;[bonusbar:2]2;[bonusbar:3]3;[bonusbar:4]4;[bonusbar:5]5;0"

if not CreateFrame then return end

local Sh, C = ns.Shared, ns.ControllerModel

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a = pcall(fn, ...)
    if ok then return a end
end
local function Combat() return InCombatLockdown and InCombatLockdown() end

function PB.Settings()
    local char = Sh.CharDB()
    if type(char.padBars) ~= "table" then char.padBars = {} end
    local s = char.padBars
    if s.on == nil then s.on = true end
    if type(s.stance) ~= "table" then s.stance = {} end
    return s
end
function PB.Enabled() return PB.Settings().on == true end

local button = CreateFrame("Button", PB.BUTTON, UIParent, "SecureActionButtonTemplate,SecureHandlerBaseTemplate")
button:SetSize(1, 1)
button:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -20, 20)
button:RegisterForClicks("AnyDown", "AnyUp")
button:SetAttribute("*type-a", "action")
button:SetAttribute("*type-f", "macro")
button:SetAttribute("*macrotext-f", "/targetfriend")
button:SetAttribute("*type-e", "macro")
button:SetAttribute("*macrotext-e", "/targetenemy")
SecureHandlerWrapScript(button, "OnClick", button, PB.SNIPPET)
if RegisterStateDriver then RegisterStateDriver(button, "bars", PB.STATES) end
-- (each press, after the click: what the snippet picked and what the slot holds; /gpc trace)
button:HookScript("OnClick", function(self, b, down)
    if not (Sh and Sh.Tracing and Sh.Tracing()) then return end
    local id = self:GetAttribute("*action-a")
    local kind, what = nil, nil
    if type(id) == "number" then kind, what = GetActionInfo(id) end
    PB.Trace(("press %s %s bars %s action %s %s %s shift %s ctrl %s cursor %s"):format(tostring(b), down and "down" or "up",
        tostring(self:GetAttribute("state-bars")), tostring(id), tostring(kind), tostring(what),
        tostring(IsShiftKeyDown and IsShiftKeyDown()), tostring(IsControlKeyDown and IsControlKeyDown()),
        tostring(IsGamePadCursorControlEnabled and IsGamePadCursorControlEnabled())))
end)

local owner = CreateFrame("Frame")
local applied = false   -- bindings on now
local pending = false
local last              -- the plan's attributes last set (to skip unchanged applies)

-- Game state ------------------------------------------------------------------------------------
local function GamepadUI()
    local util = _G.InputUtil
    if not (util and util.IsGamepadUIEnabled) then return nil end
    local on = Call(util.IsGamepadUIEnabled)
    if type(on) ~= "boolean" then return nil end
    return on
end

local function CVar(name)
    local get = C_CVar and C_CVar.GetCVar or GetCVar
    return Call(get, name)
end

local function PadOn()
    local v = CVar("GamePadEnable")
    return v == "1" or v == 1 or v == true
end

local function Page()
    local root = _G.GamepadMainActionBarFrame
    local unit = root and root.PageUnit
    if not unit then return 1 end
    local page = Call(unit.GetCurrentPage, unit)
    if type(page) == "number" then return page end
    return 1
end

local function Storage(page, layer, slot)
    local id = C.PageUnitSlot(layer, slot)
    if not id then return nil end
    local util = _G.GamepadActionBarBindingUtil
    local storage
    if util and type(util.GetGamepadStorageSlotIndexFromPageAndPageUnitSlotID) == "function" then
        storage = Call(util.GetGamepadStorageSlotIndexFromPageAndPageUnitSlotID, page, id)
    else
        storage = C.StorageSlot(page, layer, slot, C.Constants())
    end
    if type(storage) ~= "number" then return nil end
    if C_GamepadUI and C_GamepadUI.IsValidGamepadActionStorageSlotIndex
        and Call(C_GamepadUI.IsValidGamepadActionStorageSlotIndex, storage) ~= true then return nil end
    return storage
end

local function StanceName()
    local value = tonumber(CVar("GamepadStanceBarOverride"))
    local enum = Enum and Enum.GamepadStanceBarOverride
    if not value or type(enum) ~= "table" then return nil end
    for name, v in pairs(enum) do if v == value then return name end end
end

local function Emulate()
    return { ALT = CVar("GamePadEmulateAlt"), CTRL = CVar("GamePadEmulateCtrl"), SHIFT = CVar("GamePadEmulateShift") }
end

local function PadIndex(binding)
    local index = C_GamePad and Call(C_GamePad.ButtonBindingToIndex, binding)
    return type(index) == "number" and index + 1 or nil
end

-- The stance now: [bonusbar:b]'s gamepad bar, kept per character (reads work in a fight)
local function Learn()
    if not (C_GamepadUI and C_GamepadUI.GetFirstGamepadActionBarStorageSlotIndexForActiveStance) then return false end
    if C_ActionBar and C_ActionBar.HasBonusActionBar and Call(C_ActionBar.HasBonusActionBar) ~= true then return false end
    local offset = Call(GetBonusBarOffset)
    if type(offset) ~= "number" or offset < 1 or offset > 5 then return false end
    local first = Call(C_GamepadUI.GetFirstGamepadActionBarStorageSlotIndexForActiveStance)
    if type(first) ~= "number" then return false end
    local s = PB.Settings()
    if s.stance[offset] == first then return false end
    s.stance[offset] = first
    return true
end

-- Bind ------------------------------------------------------------------------------------------
local function Clear()
    if not applied then return end
    ClearOverrideBindings(owner)
    applied, last = false, nil
end

local function Signature(plan)
    local parts = {}
    for k, v in pairs(plan.attrs) do parts[#parts + 1] = k .. "=" .. tostring(v) end
    for k, v in pairs(plan.keys) do parts[#parts + 1] = k .. ">" .. v end
    for b, first in pairs(PB.Settings().stance) do parts[#parts + 1] = "st" .. b .. "=" .. first end
    table.sort(parts)
    return table.concat(parts, ";")
end

function PB.Apply()
    if Combat() then pending = true; return false end
    pending = false
    local ui = GamepadUI()
    if not PB.Enabled() or ui ~= false or not PadOn() then Clear(); return true end
    local stancePage, stanceLayer = PB.StanceTarget(StanceName())
    local plan = PB.Plan({ storage = Storage, page = Page(), modifiers = PB.TriggerSendsModifier(Emulate()),
        stancePage = stancePage, stanceLayer = stanceLayer })
    if not plan then Clear(); return true end
    local sig = Signature(plan)
    if applied and sig == last then return true end
    for name, value in pairs(plan.attrs) do button:SetAttribute(name, value) end
    for b, first in pairs(PB.Settings().stance) do button:SetAttribute("gpc-stance-" .. b, first) end
    button:SetAttribute("gpc-lt", PadIndex("PADLTRIGGER"))
    button:SetAttribute("gpc-rt", PadIndex("PADRTRIGGER"))
    button:SetAttribute("gpc-l1", PadIndex("PADLSHOULDER"))
    button:SetAttribute("gpc-r1", PadIndex("PADRSHOULDER"))
    ClearOverrideBindings(owner)
    for key, what in pairs(plan.keys) do
        if what:match("^s%d$") or what == "l1" or what == "r1" then SetOverrideBindingClick(owner, false, key, PB.BUTTON, what)
        else SetOverrideBinding(owner, false, key, what) end
    end
    applied, last = true, sig
    if PB.WakeZoom then PB.WakeZoom() end
    PB.Trace(("apply page %s mods %s stance %s/%s util %s consts %s base2 %s lt5 %s rt3 %s both8 %s SHIFT-PAD3 %s PADDUP %s")
        :format(tostring(Page()), tostring(PB.TriggerSendsModifier(Emulate())), tostring(stancePage), tostring(stanceLayer),
        tostring(_G.GamepadActionBarBindingUtil ~= nil), tostring(C.Constants() ~= nil),
        tostring(plan.attrs["gpc-base-2"]), tostring(plan.attrs["gpc-lt-5"]), tostring(plan.attrs["gpc-rt-3"]),
        tostring(plan.attrs["gpc-both-8"]), tostring(Call(GetBindingAction, "SHIFT-PAD3", true)),
        tostring(Call(GetBindingAction, "PADDUP", true))))
    return true
end

-- (the trace: GamepadCompanionTraceDB.padbars, read after a /reload; only while /gpc trace is on)
function PB.Trace(line)
    if not (Sh and Sh.Tracing and Sh.Tracing()) then return end
    if ns.Keys and ns.Keys.Trace then pcall(ns.Keys.Trace, line, "padbars") end
end

function PB.SetEnabled(on)
    PB.Settings().on = on == true
    PB.Apply()
end

-- Bound now: for the Controller window and the trace
function PB.Active() return applied end

local function Soon()
    if C_Timer and C_Timer.After then C_Timer.After(0, PB.Apply) else PB.Apply() end
end

-- The zoom: L1 + R1 held, the right stick's y. The stick's turn and pitch are stilled while
-- both are held (the CVars kept in the character's settings, padZoom, put back at the release or
-- the next login. Not GamepadCompanionDB: Profiles leaves that nil, 2026-11-30)
PB.ZOOM_RATE = 18        -- yards a second at full tilt
PB.ZOOM_DEAD = 0.2
PB.STILL = { "GamePadCameraYawSpeed", "GamePadCameraPitchSpeed" }
function PB.ZoomStep(y, dt)
    if type(y) ~= "number" or type(dt) ~= "number" or math.abs(y) < PB.ZOOM_DEAD then return 0 end
    local tilt = (math.abs(y) - PB.ZOOM_DEAD) / (1 - PB.ZOOM_DEAD)
    return (y > 0 and -1 or 1) * tilt * PB.ZOOM_RATE * dt   -- (< 0 closer)
end
local function SetCV(name, value)
    local set = C_CVar and C_CVar.SetCVar or SetCVar
    pcall(set, name, value)
end
local function Still(on)
    local char = Sh.CharDB()
    local kept = char.padZoom
    if on and not kept then
        kept = {}
        for _, name in ipairs(PB.STILL) do kept[name] = CVar(name) end
        char.padZoom = kept
        for _, name in ipairs(PB.STILL) do SetCV(name, "0") end
    elseif not on and kept then
        for name, value in pairs(kept) do if value ~= nil then SetCV(name, value) end end
        char.padZoom = nil
    end
end
PB.Still = Still
local zoomer = CreateFrame("Frame")
local checkIn, zooming = 0, false
zoomer:SetScript("OnUpdate", function(self, dt)
    if not applied then
        if zooming then zooming = false; Still(false) end
        -- (asleep while the bars are off: PB.Apply wakes it when they bind)
        self:Hide()
        return
    end
    -- (both shoulders looked at 20 times a second; the stick each frame while they're held)
    if not zooming then
        checkIn = checkIn - dt
        if checkIn > 0 then return end
        checkIn = 0.05
    end
    local buttons = Sh.PadButtons()
    local both = Sh.PadDown(buttons, "PADLSHOULDER") and Sh.PadDown(buttons, "PADRSHOULDER")
    if both ~= zooming then zooming = both and true or false; Still(zooming) end
    if not zooming then return end
    local P = C_GamePad
    local st = P and P.GetDeviceMappedState and Call(P.GetDeviceMappedState, Call(P.GetActiveDeviceID))
    -- (the camera's stick: the left one with Lazy one hand)
    local camStick = ns.LazyHand and ns.LazyHand.CameraStick() or 2
    local right = type(st) == "table" and type(st.sticks) == "table" and st.sticks[camStick]
    local step = PB.ZoomStep(type(right) == "table" and right.y, dt)
    if step < 0 and CameraZoomIn then CameraZoomIn(-step)
    elseif step > 0 and CameraZoomOut then CameraZoomOut(step) end
end)
function PB.WakeZoom() zoomer:Show() end

-- After a loot (ore, herbs, fish, a mob) the game turns its pad cursor on and leaves it on
-- till a stick moves; with that cursor R2 is a mouse left click (GamePadCursorLeftClick) and R1
-- a right click, so R2 couldn't mine, fish or cast again. Gamepad mode turns it off itself;
-- without it: off again when the loot closes, if it was off at the loot with the pad in
-- free-look (a pad player's loot)
local lootPad
local function GiveBack()
    local before = lootPad
    lootPad = nil
    if not (applied and before and before.cursor == false and before.freelook == true) then return end
    if SetGamePadCursorControl and IsGamePadCursorControlEnabled and Call(IsGamePadCursorControlEnabled) then
        pcall(SetGamePadCursorControl, false)
        PB.Trace("loot closed: pad cursor off again")
    end
end
PB.GiveBack = GiveBack   -- (tests)
local loot = CreateFrame("Frame")
loot:SetScript("OnEvent", function(_, event)
    if event == "LOOT_READY" or event == "LOOT_OPENED" then
        if not lootPad and applied then
            lootPad = { cursor = Call(IsGamePadCursorControlEnabled) == true, freelook = Call(IsGamePadFreelookEnabled) == true }
        end
    elseif event == "LOOT_CLOSED" then
        if C_Timer and C_Timer.After then C_Timer.After(0, GiveBack) else GiveBack() end
    end
end)
for _, event in ipairs({ "LOOT_READY", "LOOT_OPENED", "LOOT_CLOSED" }) do pcall(loot.RegisterEvent, loot, event) end

owner:SetScript("OnEvent", function(_, event, name)
    if event == "CVAR_UPDATE" and ns.Shared.PadCVar and not ns.Shared.PadCVar(name) then return end
    if event == "UPDATE_BONUS_ACTIONBAR" or event == "UPDATE_SHAPESHIFT_FORM" or event == "PLAYER_ENTERING_WORLD" then
        if Learn() then
            if Combat() then pending = true else Soon() end
        end
        if event ~= "PLAYER_ENTERING_WORLD" then return end
    end
    if event == "PLAYER_ENTERING_WORLD" then Still(false) end
    if event == "PLAYER_REGEN_ENABLED" and not pending then return end
    if Combat() then pending = true; return end
    Soon()
end)
for _, event in ipairs({ "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED", "CVAR_UPDATE", "UPDATE_BINDINGS",
    "INPUT_DEVICE_INTERFACE_TRANSITION", "GAME_PAD_CONNECTED", "GAME_PAD_ACTIVE_CHANGED",
    "GAMEPAD_STANCE_BAR_OVERRIDE_CHANGED", "UPDATE_BONUS_ACTIONBAR", "UPDATE_SHAPESHIFT_FORM" }) do
    pcall(owner.RegisterEvent, owner, event)
end
-- (the gamepad page: when gamepad mode turns it)
local root = _G.GamepadMainActionBarFrame
local unit = root and root.PageUnit
if unit and type(unit.SetCurrentPage) == "function" and hooksecurefunc then
    pcall(hooksecurefunc, unit, "SetCurrentPage", function() if Combat() then pending = true else Soon() end end)
end
-- (gamepad mode switched with no event of its own: checked every few seconds, out of combat)
if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(3, function()
        if Combat() then return end
        local ui = GamepadUI()
        local want = PB.Enabled() and ui == false and PadOn()
        if want ~= applied or pending then PB.Apply() end
    end)
end

-- A Controls switch (Profiles.lua): the new profile's bars
if ns.Profiles and ns.Profiles.OnSwitch then
    ns.Profiles.OnSwitch(function(phase, kind)
        if phase == "switched" and ns.Profiles.Touches(kind, "controls") then PB.Apply() end
    end, 45)
end
