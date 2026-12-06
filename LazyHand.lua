-- Lazy one hand: the sticks swapped (the right stick moves, the left one turns the camera) and
-- the camera following as you move (Blizzard's Options › Gamepad › Follow camera, CVar
-- GamepadCameraFollowOnStick). Setup › Camera, a key (Bindings.xml) or /gpc lazy.
--
-- On: each setting it changes is kept first, exactly as it was, in GamepadCompanionHapticsDB
-- (account-wide like the settings themselves; Profiles never touches lazyHand), so off puts
-- each back, also after a /reload or a logout with it on.
-- The sticks: this pad's gamepad config (C_GamePad.SetConfig, which the game keeps in
-- WTF\GamePadConfig_Addons.json). Its Movement and Camera stick entries trade axes, each keeping
-- its own deadzones; no other entry is touched, so the touchpad's PAD6 config stays. Off puts
-- the two entries back as they were (none: removed); a config made only for this is deleted.
-- In combat the change waits for the end of the fight.
local _, ns = ...
local LH = {}
ns.LazyHand = LH

LH.FOLLOW = "GamepadCameraFollowOnStick"
LH.CVARS = { { name = LH.FOLLOW, value = "1" } }
LH.ROLES = { "Movement", "Camera" }
LH.SWAP_AXES = { Movement = { "RStickX", "RStickY" }, Camera = { "LStickX", "LStickY" } }
-- The client's All Devices entries (WTF\GamePadConfig_Default.json, 1.60.1), for a pad config without its own
LH.DEFAULT_STICKS = {
    Movement = { stick = "Movement", axisX = "LStickX", axisY = "LStickY", deadzoneX = 0.05, deadzoneY = 0.05, deadzone = 0.25 },
    Camera = { stick = "Camera", axisX = "RStickX", axisY = "RStickY", deadzoneX = 0.05, deadzoneY = 0.2, deadzone = 0.25 },
}

---------------------------------------------------------------------------
-- Pure: the configs
---------------------------------------------------------------------------
local function Copy(v)
    if type(v) ~= "table" then return v end
    local out = {}
    for k, x in pairs(v) do out[k] = Copy(x) end
    return out
end
LH.Copy = Copy

local function Find(list, role)
    if type(list) ~= "table" then return nil end
    for i, e in ipairs(list) do
        if type(e) == "table" and tostring(e.stick):lower() == role:lower() then return i, e end
    end
end

-- A copy of config with Movement on the right stick and Camera on the left, and what was there:
-- { Movement = entry or false, Camera = entry or false, list = had a stickConfigs list }
function LH.SwapSticks(config)
    if type(config) ~= "table" then return nil end
    local out = Copy(config)
    local before = { list = type(out.stickConfigs) == "table" }
    if not before.list then out.stickConfigs = {} end
    for _, role in ipairs(LH.ROLES) do
        local i, e = Find(out.stickConfigs, role)
        before[role] = e and Copy(e) or false
        local entry = e or Copy(LH.DEFAULT_STICKS[role])
        entry.axisX, entry.axisY = LH.SWAP_AXES[role][1], LH.SWAP_AXES[role][2]
        if not i then out.stickConfigs[#out.stickConfigs + 1] = entry end
    end
    return out, before
end

-- Whether config has the sticks swapped
function LH.IsSwapped(config)
    local _, m = Find(type(config) == "table" and config.stickConfigs, "Movement")
    local _, c = Find(type(config) == "table" and config.stickConfigs, "Camera")
    return m ~= nil and c ~= nil and tostring(m.axisX):lower() == LH.SWAP_AXES.Movement[1]:lower()
        and tostring(c.axisX):lower() == LH.SWAP_AXES.Camera[1]:lower()
end

-- A copy of config with the two entries as before says (anything else as it is now)
function LH.UnswapSticks(config, before)
    if type(config) ~= "table" then return nil end
    local out = Copy(config)
    if type(out.stickConfigs) ~= "table" then out.stickConfigs = {} end
    for _, role in ipairs(LH.ROLES) do
        local was = type(before) == "table" and before[role] or false
        local i = Find(out.stickConfigs, role)
        if was then
            if i then out.stickConfigs[i] = Copy(was) else out.stickConfigs[#out.stickConfigs + 1] = Copy(was) end
        elseif i then
            table.remove(out.stickConfigs, i)
        end
    end
    if type(before) == "table" and before.list == false and #out.stickConfigs == 0 then out.stickConfigs = nil end
    return out
end

-- A copy of config with Movement and Camera written out on their own sticks (the fallback when
-- the game keeps entries a config left out)
function LH.PlainSticks(config)
    if type(config) ~= "table" then return nil end
    local out = Copy(config)
    if type(out.stickConfigs) ~= "table" then out.stickConfigs = {} end
    for _, role in ipairs(LH.ROLES) do
        local i, e = Find(out.stickConfigs, role)
        local plain = Copy(LH.DEFAULT_STICKS[role])
        if e then e.axisX, e.axisY = plain.axisX, plain.axisY
        else out.stickConfigs[#out.stickConfigs + 1] = plain end
    end
    return out
end

-- Whether config still has the sticks swapped while off: left over from an off that didn't take
-- (0.96.0, 0.96.1). The axes only: the game gives the deadzones back as floats (0.05 is
-- 0.0500000007), so 0.96.1's exact match never saw the leftover
function LH.Leftover(config) return LH.IsSwapped(config) end

-- A config's stick entries in a few words (the trace)
function LH.Describe(config)
    if type(config) ~= "table" then return "no config" end
    local list = config.stickConfigs
    if type(list) ~= "table" then return "no stick list" end
    local parts = {}
    for _, e in ipairs(list) do
        if type(e) == "table" then parts[#parts + 1] = tostring(e.stick) .. "=" .. tostring(e.axisX) end
    end
    return #list .. " sticks" .. (#parts > 0 and (": " .. table.concat(parts, " ")) or "")
end

-- The button mappings as one string (two configs told apart)
local function Signature(config)
    if type(config) ~= "table" or type(config.rawButtonMappings) ~= "table" then return "" end
    local parts = {}
    for _, m in ipairs(config.rawButtonMappings) do parts[#parts + 1] = tostring(m.rawIndex) .. "=" .. tostring(m.button) end
    table.sort(parts)
    return table.concat(parts, ",")
end

-- What turning off does to the pad config now (current), given what was kept (saved.sticks):
-- "delete" (made only for this, nothing else changed since), "set", config or "none"
function LH.RestorePlan(current, sticks)
    if type(sticks) ~= "table" or type(current) ~= "table" then return "none" end
    local restored = LH.UnswapSticks(current, sticks.before)
    if sticks.created then
        local left = type(restored.stickConfigs) == "table" and #restored.stickConfigs or 0
        if left == 0 and Signature(restored) == Signature(sticks.made) then return "delete" end
    end
    return "set", restored
end

---------------------------------------------------------------------------
-- The game
---------------------------------------------------------------------------
local function Call(fn, ...)
    if type(fn) ~= "function" then return false end
    return pcall(fn, ...)
end

local function Say(text)
    if ns.Shell and ns.Shell.IsShown and ns.Shell.IsShown() and ns.Shell.SetStatus then ns.Shell.SetStatus(text, true) end
    print("|cff80c0ffGamepad Companion:|r " .. text)
end

-- The last few switches and what the pad's config read (GamepadCompanionTraceDB.lazy, 30 lines)
function LH.Note(text)
    if type(GamepadCompanionTraceDB) ~= "table" then GamepadCompanionTraceDB = {} end
    local t = GamepadCompanionTraceDB
    if type(t.lazy) ~= "table" then t.lazy = {} end
    local stamp = type(date) == "function" and date("%Y-%m-%d %H:%M:%S ") or ""
    t.lazy[#t.lazy + 1] = stamp .. tostring(text)
    while #t.lazy > 30 do table.remove(t.lazy, 1) end
end

local function InCombat() return InCombatLockdown and InCombatLockdown() and true or false end

local function DB()
    if type(GamepadCompanionHapticsDB) ~= "table" then GamepadCompanionHapticsDB = {} end
    local h = GamepadCompanionHapticsDB
    if type(h.lazyHand) ~= "table" then h.lazyHand = {} end
    return h.lazyHand
end
LH.DB = DB

local function GetCV(name)
    local ok, v = Call((C_CVar and C_CVar.GetCVar) or GetCVar, name)
    if ok and v ~= nil then return tostring(v) end
end
local function SetCV(name, value) return (Call((C_CVar and C_CVar.SetCVar) or SetCVar, name, value)) end

-- The pad's vendor and product (the raw state; a PlayStation pad without it is a DualSense, as
-- Touchpad.lua takes it)
local DUALSENSE = { vendorID = 1356, productID = 3302 }
local function DeviceID()
    local P = C_GamePad
    if not (P and P.GetActiveDeviceID) then return nil end
    local okId, id = pcall(P.GetActiveDeviceID)
    if not okId or id == nil then return nil end
    local ok, raw = Call(P.GetDeviceRawState, id)
    if ok and type(raw) == "table" and raw.vendorID then return { vendorID = raw.vendorID, productID = raw.productID } end
    local okM, mapped = Call(P.GetDeviceMappedState, id)
    if okM and type(mapped) == "table" and mapped.labelStyle == "Shapes" then return Copy(DUALSENSE) end
end

local function GetConfig(id)
    local ok, config = Call(C_GamePad and C_GamePad.GetConfig, id)
    return ok and type(config) == "table" and config or nil
end
local function ApplyConfigs() Call(C_GamePad and C_GamePad.ApplyConfigs) end

-- The config to swap on: the pad's own, else (a DualSense) the client's default
local function Base(id)
    local current = GetConfig(id)
    if current then return current, false end
    local T = ns.TouchModel
    if id.vendorID == DUALSENSE.vendorID and id.productID == DUALSENSE.productID and T and T.DualSenseDefault then
        return T.DualSenseDefault(), true
    end
end

-- Swap the sticks on this pad's config. keep: what was there before (a swap again after the
-- config was replaced keeps the first one). Returns the kept record, or nil: no pad or no config
local function SwapPad(keep)
    local id = keep and keep.device or DeviceID()
    if not id or not (C_GamePad and C_GamePad.SetConfig) then return nil end
    local base, created = Base(id)
    if not base then return nil end
    local config, before = LH.SwapSticks(base)
    config.configID = Copy(id)
    if not Call(C_GamePad.SetConfig, config) then return nil end
    ApplyConfigs()
    if keep then return keep end
    return { device = Copy(id), before = before, created = created, made = created and Copy(base) or nil }
end

-- The pad's config back as sticks.before says. Deleted, then set again: SetConfig alone keeps
-- stick entries a config leaves out (seen in game 2026-12-06: off left the sticks swapped). Then
-- checked; still swapped (and not swapped before): the two entries written out on their own sticks
-- (0.96.2: set again with Movement and Camera written out on their own sticks, the game's own
-- values, so no kept entry can win over them; when there were none of the pad's own before, that
-- is the same sticks as before. A config made only for this is deleted, if the game lets it go.)
local function PutBack(device, sticks)
    if not (C_GamePad and device) then return end
    local current = GetConfig(device)
    local plan, config = LH.RestorePlan(current, sticks)
    local wasSwapped = LH.IsSwapped(LH.UnswapSticks({}, sticks.before))
    local okDel = Call(C_GamePad.DeleteConfig, device)
    ApplyConfigs()
    local left = GetConfig(device)
    if plan == "delete" and not left then
        LH.Note("back: deleted (" .. LH.Describe(current) .. ")")
        return
    end
    if plan ~= "set" then config = left or current or Base(device) end
    if not config then LH.Note("back: no config to set (" .. LH.Describe(current) .. ")"); return end
    if not wasSwapped then config = LH.PlainSticks(config) end
    config.configID = Copy(device)
    local okSet = Call(C_GamePad.SetConfig, config)
    ApplyConfigs()
    LH.Note(("back: %s, delete %s, set %s; was %s; now %s"):format(plan, tostring(okDel), tostring(okSet),
        LH.Describe(current), LH.Describe(GetConfig(device))))
end

-- A swap left over while off (an off that didn't take, 0.96.0): put back, as from a config
-- without its own Movement and Camera entries
local function Repair(why)
    local db = DB()
    if db.on or db.want ~= nil or InCombat() then return false end
    local id = DeviceID()
    local current = id and GetConfig(id)
    if why then
        LH.Note(("%s: pad %s, %s"):format(why, id and (tostring(id.vendorID) .. ":" .. tostring(id.productID)) or "none",
            LH.Describe(current)))
    end
    if not id or not LH.Leftover(current) then return false end
    PutBack(id, { device = id, before = { Movement = false, Camera = false, list = true } })
    return true
end
LH.Repair = Repair

local function TurnOn()
    local db = DB()
    if db.on then return end
    Repair()   -- (a leftover swap is never kept as "before")
    local saved = { cvars = {} }
    -- (kept before anything is changed)
    for _, c in ipairs(LH.CVARS) do
        local v = GetCV(c.name)
        if v ~= nil then saved.cvars[c.name] = v end
    end
    db.saved, db.on = saved, true
    for _, c in ipairs(LH.CVARS) do
        if saved.cvars[c.name] ~= nil then SetCV(c.name, c.value) end
    end
    saved.sticks = SwapPad()
    local d = saved.sticks and saved.sticks.device
    LH.Note("on: " .. (d and LH.Describe(GetConfig(d)) or "no pad"))
end

local function TurnOff()
    local db = DB()
    if not db.on then return end
    local saved = db.saved or {}
    for name, value in pairs(saved.cvars or {}) do SetCV(name, value) end
    local s = saved.sticks
    if s and s.device then PutBack(s.device, s) end
    db.on, db.saved = nil, nil
end

-- (a config replaced while on, or no pad at the switch: the sticks swapped again, the first record kept)
local function Reassert()
    local db = DB()
    if not db.on or InCombat() then return end
    local saved = db.saved
    if type(saved) ~= "table" then return end
    local s = saved.sticks
    if s and s.device then
        if not LH.IsSwapped(GetConfig(s.device)) then SwapPad(s) end
    else
        saved.sticks = SwapPad()
    end
end
LH.Reassert = Reassert

---------------------------------------------------------------------------
-- The switch
---------------------------------------------------------------------------
function LH.On() return DB().on == true end
-- What it will be: a switch made in combat waits
function LH.Wanted()
    local db = DB()
    if db.want ~= nil then return db.want end
    return db.on == true
end
function LH.Pending() return DB().want ~= nil end
-- Whether the sticks are swapped now (the camera on the left stick)
function LH.SticksSwapped()
    local db = DB()
    return db.on == true and type(db.saved) == "table" and type(db.saved.sticks) == "table"
end
-- The camera's stick in GetDeviceMappedState().sticks: 1 (left) while swapped, else 2
function LH.CameraStick() return LH.SticksSwapped() and 1 or 2 end
function LH.MoveStick() return LH.SticksSwapped() and 2 or 1 end

local listeners = {}
function LH.OnChange(fn) listeners[#listeners + 1] = fn end
local function Changed() for _, fn in ipairs(listeners) do pcall(fn, LH.Wanted()) end end

local waiter = CreateFrame("Frame")

function LH.Set(on)
    on = on and true or false
    local db = DB()
    if InCombat() then
        db.want = on
        pcall(waiter.RegisterEvent, waiter, "PLAYER_REGEN_ENABLED")
        Changed()
        return "later"
    end
    db.want = nil
    if on then TurnOn() else TurnOff(); Repair() end
    Changed()
    return on
end

local function Word(result)
    if result == "later" then return "Lazy one hand: after combat" end
    return result and "Lazy one hand on" or "Lazy one hand off"
end
function LH.Toggle()
    local result = LH.Set(not LH.Wanted())
    Say(Word(result))
    return result
end

function LH.Command(arg)
    arg = (arg or ""):lower()
    local result
    if arg == "reset" then return LH.Reset() end
    if arg == "on" then result = LH.Set(true)
    elseif arg == "off" then result = LH.Set(false)
    else result = LH.Set(not LH.Wanted()) end
    Say(Word(result))
end

-- /gpc lazy reset: off, and the sticks written back on their own sticks whatever the config reads
function LH.Reset()
    if InCombat() then Say("Not in combat"); return false end
    LH.Set(false)
    local id = DeviceID() or Copy(DUALSENSE)
    PutBack(id, { device = id, before = { Movement = false, Camera = false, list = true } })
    Say("Sticks back")
    return true
end

-- The key binding (Bindings.xml)
BINDING_NAME_GAMEPADCOMPANION_LAZYHAND = "Lazy one hand"
function GamepadCompanion_LazyHand() return LH.Toggle() end

waiter:RegisterEvent("PLAYER_ENTERING_WORLD")
pcall(waiter.RegisterEvent, waiter, "GAME_PAD_CONNECTED")
pcall(waiter.RegisterEvent, waiter, "GAME_PAD_ACTIVE_CHANGED")
waiter:SetScript("OnEvent", function(self, event)
    if InCombat() then
        pcall(self.RegisterEvent, self, "PLAYER_REGEN_ENABLED")
        return
    end
    if event == "PLAYER_REGEN_ENABLED" then pcall(self.UnregisterEvent, self, "PLAYER_REGEN_ENABLED") end
    local db = DB()
    if db.want ~= nil then
        local result = LH.Set(db.want)
        Say(Word(result))
        return
    end
    Reassert()
    if Repair(event == "PLAYER_ENTERING_WORLD" and "login" or nil) then Say("Sticks back") end
end)
