-- Touchpad zones: the pure part (settings, zones, which keys are bound, the
-- split config, the secure snippet). No game calls here, so tests/Touchpad.lua
-- can run it under lua5.1. The runtime is Touchpad.lua.
--
-- The secure-click method (a real touchpad press clicks a secure button whose
-- snippet reads the finger position and runs that zone's macro) comes from
-- Improved Forever's Touchpad.lua (markgravity, MIT License).
local _, ns = ...
ns = ns or {}
local T = {}
ns.TouchModel = T

-- Two modes; Blizzard's touchpad function (TOGGLEUIFOCUS) never has the
-- whole pad (Focus UI goes where you put it, Choose › Gamepad):
--   chord: the whole pad is zones, always.
--   split: the right half becomes button PAD6 (a gamepad config) and is all
--          zones; the left half stays Blizzard's PADBACK, untouched.
T.MODES = { chord = true, split = true }
T.MODE_ALIASES = { b = "chord", chord = "chord", a = "split", split = "split" }

-- Zones are a grid: "r<row>c<col>", row 1 at the top. chord covers the whole
-- pad; split covers the right half only.
T.GRID_LIMITS = { chord = { cols = 4, rows = 3 }, split = { cols = 2, rows = 4 } }
T.DEFAULT_GRID = { chord = { cols = 3, rows = 2 }, split = { cols = 1, rows = 3 } }
-- Swipes: the finger moves at least SWIPE_MIN (the pad is 2 wide) while pressed
T.GESTURES = { "swipe-up", "swipe-down", "swipe-left", "swipe-right" }
T.GESTURE_LABELS = { ["swipe-up"] = "Swipe up", ["swipe-down"] = "Swipe down",
    ["swipe-left"] = "Swipe left", ["swipe-right"] = "Swipe right" }
T.SWIPE_MIN = 0.6

-- How the pad is pressed:
--   click  a full click runs the zone
--   tap    a light tap or a full click runs it (the game's tap to click)
--   dual   a light tap runs the zone's Touch action, a full click its Click
--          action: the click (raw button 20) moves to PAD6, whole pad only
T.INPUTS = { click = true, tap = true, dual = true }
T.CLICK_RAW = 20
-- How long a touch may last and still be a tap (the game's GamePadTouchTapMaxMs)
T.TAP_MS = { default = 350, min = 150, max = 600, step = 50 }

function T.ZoneId(row, col) return "r" .. row .. "c" .. col end

-- Every zone id a mode can have (its largest grid)
T.ALL_ZONES = {}
for mode, limit in pairs(T.GRID_LIMITS) do
    T.ALL_ZONES[mode] = {}
    for row = 1, limit.rows do
        for col = 1, limit.cols do T.ALL_ZONES[mode][#T.ALL_ZONES[mode] + 1] = T.ZoneId(row, col) end
    end
end

-- The grid a settings table uses for a mode
function T.Grid(settings, mode)
    local g = settings and settings.grid and settings.grid[mode]
    return g or T.DEFAULT_GRID[mode]
end

-- The zones in use, row by row
function T.Zones(settings, mode)
    mode = mode or settings.mode
    local g, list = T.Grid(settings, mode), {}
    for row = 1, g.rows do
        for col = 1, g.cols do list[#list + 1] = T.ZoneId(row, col) end
    end
    return list
end

local ROW_NAMES = { [2] = { "Top", "Bottom" }, [3] = { "Top", "Middle", "Bottom" } }
local COL_NAMES = { [2] = { "left", "right" }, [3] = { "left", "centre", "right" } }
-- "Top left", "Middle", "Row 2, column 4", "Whole pad"
function T.ZoneLabel(zone, grid)
    local gesture = T.GESTURE_LABELS[zone]
    if gesture then return gesture end
    local row, col = tostring(zone):match("^r(%d)c(%d)$")
    row, col = tonumber(row), tonumber(col)
    if not row then return tostring(zone) end
    grid = grid or { cols = 4, rows = 4 }
    local r = ROW_NAMES[grid.rows] and ROW_NAMES[grid.rows][row]
    local c = COL_NAMES[grid.cols] and COL_NAMES[grid.cols][col]
    if grid.rows == 1 and grid.cols == 1 then return "Whole pad" end
    if grid.rows == 1 then return c and (c:sub(1, 1):upper() .. c:sub(2)) or ("Column " .. col) end
    if grid.cols == 1 then return r or ("Row " .. row) end
    if r and c then return r .. " " .. c end
    return "Row " .. row .. ", column " .. col
end

-- As the crossbar's: Base, L2 held, R2 held, both held
T.LAYERS = { "base", "lt", "rt", "both" }
T.LAYER_LABELS = { base = "Base", lt = "L2", rt = "R2", both = "L2 + R2" }

-- Old zone names (0.5.0)
T.OLD_ZONES = {
    chord = { tl = "r1c1", tc = "r1c2", tr = "r1c3", bl = "r2c1", bc = "r2c2", br = "r2c3" },
    split = { top = "r1c1", mid = "r2c1", bot = "r3c1" },
}


T.PAD_STICK = 4            -- the touchpad's finger position (PStick)
T.PAD_KEY = "PADBACK"      -- the touchpad click, both halves by default
T.SPLIT_KEY = "PAD6"       -- the right half, in split mode (unused by the game)

T.DEFAULT_CHORD_BUTTON = "PADLSHOULDER"

-- Modifier prefixes in the game's order; the CVar that makes a pad button act as each
T.MODIFIERS = { "ALT", "CTRL", "SHIFT" }
T.EMULATE_CVARS = { ALT = "GamePadEmulateAlt", CTRL = "GamePadEmulateCtrl", SHIFT = "GamePadEmulateShift" }

local DEFAULT_ACTIONS = {
    chord = { base = { r1c1 = "window:character", r1c2 = "window:spellbook", r1c3 = "window:questlog",
        r2c1 = "window:talents", r2c2 = "window:professions", r2c3 = "window:bags" } },
    split = { base = { r1c1 = "window:character", r2c1 = "window:questlog", r3c1 = "window:bags" } },
}

local function Copy(value)
    if type(value) ~= "table" then return value end
    local out = {}
    for k, v in pairs(value) do out[k] = Copy(v) end
    return out
end
T.Copy = Copy
-- Settings that belong to the controller, not the character
T.DEVICE_FIELDS = { "split", "tapSaved", "tapMsSaved", "touchCursor" }

local function ValidAction(action)
    return type(action) == "string" and action:match("^(%a+):(.+)$") ~= nil
end
T.ValidAction = ValidAction

local function Clamp(value, low, high, default)
    value = tonumber(value)
    if not value then return default end
    value = math.floor(value)
    return value < low and low or (value > high and high or value)
end

function T.Normalize(raw)
    raw = type(raw) == "table" and raw or {}
    local out = {
        version = 2,
        enabled = raw.enabled == true,
        mode = T.MODES[raw.mode] and raw.mode or "chord",
        preview = raw.preview ~= false,
        input = T.INPUTS[raw.input] and raw.input or (raw.tap == true and "tap" or "click"),
        touchActions = {},
        tapMs = Clamp(raw.tapMs, T.TAP_MS.min, T.TAP_MS.max, T.TAP_MS.default),
        tapMsSaved = raw.tapMsSaved,
        tapSaved = raw.tapSaved,
        -- (a modifier lent to the chord button while a window was open: given back at login)
        chordSaved = type(raw.chordSaved) == "table" and raw.chordSaved or nil,
        chordButton = type(raw.chordButton) == "string" and raw.chordButton or T.DEFAULT_CHORD_BUTTON,
        actions = {},
        split = type(raw.split) == "table" and Copy(raw.split) or {},
        grid = {},
    }
    for mode, limit in pairs(T.GRID_LIMITS) do
        local g = type(raw.grid) == "table" and type(raw.grid[mode]) == "table" and raw.grid[mode] or {}
        out.grid[mode] = { cols = Clamp(g.cols, 1, limit.cols, T.DEFAULT_GRID[mode].cols),
            rows = Clamp(g.rows, 1, limit.rows, T.DEFAULT_GRID[mode].rows) }
    end
    -- Touch actions (dual input, whole pad)
    local touchSaved = type(raw.touchActions) == "table" and raw.touchActions or {}
    for _, layer in ipairs(T.LAYERS) do
        out.touchActions[layer] = {}
        local saved = type(touchSaved[layer]) == "table" and touchSaved[layer] or {}
        for _, zone in ipairs(T.ALL_ZONES.chord) do
            local action = saved[zone]
            if action == "none" or ValidAction(action) then out.touchActions[layer][zone] = action end
        end
    end
    local actions = type(raw.actions) == "table" and raw.actions or nil
    for mode in pairs(T.MODES) do
        out.actions[mode] = {}
        local saved = actions and type(actions[mode]) == "table" and actions[mode] or nil
        for _, layer in ipairs(T.LAYERS) do
            local layerSaved = saved and type(saved[layer]) == "table" and saved[layer] or nil
            local defaults = not saved and DEFAULT_ACTIONS[mode][layer] or nil
            out.actions[mode][layer] = {}
            local function Take(zone, action)
                -- ("none": cleared by the player, kept so defaults don't come back)
                if action == "none" or ValidAction(action) then out.actions[mode][layer][zone] = action end
            end
            if layerSaved == nil and defaults then
                for zone, action in pairs(defaults) do Take(zone, action) end
            elseif layerSaved then
                for old, zone in pairs(T.OLD_ZONES[mode]) do
                    if layerSaved[zone] == nil then Take(zone, layerSaved[old]) end
                end
                for _, zone in ipairs(T.ALL_ZONES[mode]) do
                    if layerSaved[zone] ~= nil then Take(zone, layerSaved[zone]) end
                end
                for _, gesture in ipairs(T.GESTURES) do Take(gesture, layerSaved[gesture]) end
            end
        end
    end
    return out
end

-- A zone of the grid in use, or a swipe
function T.IsZone(settings, mode, zone)
    for _, z in ipairs(T.Zones(settings, mode)) do if z == zone then return true end end
    for _, g in ipairs(T.GESTURES) do if g == zone then return true end end
    return false
end

-- Whether any layer of a mode has a swipe set (then zones act on release)
function T.HasSwipes(settings, mode)
    for _, layer in ipairs(T.LAYERS) do
        for _, g in ipairs(T.GESTURES) do
            local a = settings.actions[mode][layer][g]
            if a and a ~= "none" then return true end
        end
    end
    return false
end

function T.IsLayer(layer)
    for _, l in ipairs(T.LAYERS) do if l == layer then return true end end
    return false
end

-- The zone under a finger at x, y (-1..1, y up); the snippet below does the same
function T.ZoneAt(mode, x, y, grid)
    grid = grid or T.DEFAULT_GRID[mode]
    local left, width = -1, 2
    if mode == "split" then left, width = 0, 1 end
    local col, row = grid.cols, grid.rows
    for i = 1, grid.cols do if x < left + width * i / grid.cols then col = i; break end end
    for i = 1, grid.rows do if y > 1 - 2 * i / grid.rows then row = i; break end end
    return T.ZoneId(row, col)
end

-- The swipe from (x0, y0) to (x, y), or nil for a tap
function T.SwipeOf(x0, y0, x, y, min)
    local dx, dy = x - x0, y - y0
    min = min or T.SWIPE_MIN
    if dx * dx + dy * dy < min * min then return nil end
    local ax, ay = dx < 0 and -dx or dx, dy < 0 and -dy or dy
    if ax > ay then return dx > 0 and "swipe-right" or "swipe-left" end
    return dy > 0 and "swipe-up" or "swipe-down"
end

-- Every prefix of the three modifiers ("", "ALT-", ..., "ALT-CTRL-SHIFT-")
function T.Prefixes()
    local list = {}
    for mask = 0, 7 do
        local prefix = ""
        for i, mod in ipairs(T.MODIFIERS) do
            if math.floor(mask / 2 ^ (i - 1)) % 2 == 1 then prefix = prefix .. mod .. "-" end
        end
        list[#list + 1] = prefix
    end
    return list
end

-- The modifier a pad button emulates ("CTRL"), from the CVars' values, or nil
function T.ModifierFor(button, emulate)
    for _, mod in ipairs(T.MODIFIERS) do
        if emulate and emulate[mod] == button then return mod end
    end
end

--[[ The bindings wanted now. env:
  padStyle   "Shapes" for a PlayStation pad
  conflict   another addon's touchpad zones are on (Improved Forever): chord mode yields
  emulate    { ALT = button, CTRL = button, SHIFT = button } (the GamePadEmulate CVars)
  splitReady split mode: PAD6 is in place
Returns { { key, click = true, mouse } }, and a note. ]]
function T.BindingPlan(settings, env)
    local plan = {}
    if not settings.enabled then return plan, nil end
    if env.padStyle ~= "Shapes" then return plan, "not a PlayStation controller" end
    if settings.mode == "split" then
        if not env.splitReady then return plan, "the right half isn't PAD6 yet" end
        for _, prefix in ipairs(T.Prefixes()) do
            plan[#plan + 1] = { key = prefix .. T.SPLIT_KEY, click = true }
        end
        return plan, nil
    end
    if env.conflict then return plan, "Improved Forever's touchpad corners are on" end
    local dual = settings.input == "dual" and env.clickReady
    for _, prefix in ipairs(T.Prefixes()) do
        local key = prefix .. T.PAD_KEY
        local clickKey = dual and (prefix .. T.SPLIT_KEY) or nil
        -- (always: never Blizzard's Focus UI; dual: the touch is the left button, the click the right one)
        plan[#plan + 1] = { key = key, click = true, mouse = dual and "LeftButton" or nil }
        if clickKey then plan[#plan + 1] = { key = clickKey, click = true, mouse = "RightButton" } end
    end
    -- (no chord for Blizzard's Focus UI: put it where you like, Choose › Gamepad › Focus UI)
    local why = nil
    if settings.input == "dual" and not env.clickReady then why = why or "the click isn't PAD6 yet" end
    return plan, why
end

-- A gamepad config with the touchpad's right half on PAD6: a copy of config,
-- or nil when it has no right half to move. Found by its comment, else raw
-- button 22 (DualSense 1356:3302).
function T.SplitConfig(config)
    if type(config) ~= "table" or type(config.rawButtonMappings) ~= "table" then return nil end
    local out = Copy(config)
    local target
    for _, m in ipairs(out.rawButtonMappings) do
        if type(m.comment) == "string" and m.comment:find("TouchPad right side", 1, true) then target = m end
    end
    if not target and out.configID and out.configID.vendorID == 1356 and out.configID.productID == 3302 then
        for _, m in ipairs(out.rawButtonMappings) do if m.rawIndex == 22 then target = m end end
    end
    if not target then return nil end
    target.button = T.SPLIT_KEY
    return out
end

-- Whether a config has the right half on PAD6 already
function T.IsSplit(config)
    if type(config) ~= "table" or type(config.rawButtonMappings) ~= "table" then return false end
    for _, m in ipairs(config.rawButtonMappings) do
        if m.button == T.SPLIT_KEY and m.rawIndex ~= T.CLICK_RAW then return true end
    end
    return false
end

-- A copy of config with the touchpad's physical click (raw 20) on PAD6, or nil
function T.ClickConfig(config)
    if type(config) ~= "table" or type(config.rawButtonMappings) ~= "table" then return nil end
    local out = Copy(config)
    local found = false
    for _, m in ipairs(out.rawButtonMappings) do
        if m.rawIndex == T.CLICK_RAW then m.button = T.SPLIT_KEY; found = true end
    end
    return found and out or nil
end

-- Whether a config has the click on PAD6 already
function T.IsClickMoved(config)
    if type(config) ~= "table" or type(config.rawButtonMappings) ~= "table" then return false end
    for _, m in ipairs(config.rawButtonMappings) do
        if m.rawIndex == T.CLICK_RAW and m.button == T.SPLIT_KEY then return true end
    end
    return false
end

-- A config's button mappings as one string, to tell two configs apart
function T.Signature(config)
    if type(config) ~= "table" or type(config.rawButtonMappings) ~= "table" then return "" end
    local parts = {}
    for _, m in ipairs(config.rawButtonMappings) do
        parts[#parts + 1] = tostring(m.rawIndex) .. "=" .. tostring(m.button)
    end
    table.sort(parts)
    return table.concat(parts, ",")
end

-- The client's default DualSense config (WTF\GamePadConfig_Default.json, client
-- 1.60.1), used when C_GamePad.GetConfig has none to start from
function T.DualSenseDefault()
    local buttons = { "PAD1", "PAD2", "PAD3", "PAD4", "PADSOCIAL", "PADSYSTEM", "PADFORWARD", "PADLSTICK",
        "PADRSTICK", "PADLSHOULDER", "PADRSHOULDER", "PADDUP", "PADDDOWN", "PADDLEFT", "PADDRIGHT", "PAD5",
        "PADPADDLE1", "PADPADDLE2", "PADPADDLE3", "PADPADDLE4" }
    local raw = {}
    for i, button in ipairs(buttons) do raw[i] = { rawIndex = i - 1, button = button } end
    raw[#raw + 1] = { rawIndex = 20, button = "None", comment = "TouchPad hardware button" }
    raw[#raw + 1] = { rawIndex = 21, button = "PADBACK",
        comment = "TouchPad left side (Also if hardware button clicked, but no touch detected)" }
    raw[#raw + 1] = { rawIndex = 22, button = "PADBACK", comment = "TouchPad right side" }
    local axes = { "LStickX", "LStickY", "RStickX", "RStickY", "LTrigger", "RTrigger", "GStickX", "GStickY",
        "PStickX", "PStickY" }
    local rawAxes = {}
    for i, axis in ipairs(axes) do rawAxes[i] = { rawIndex = i - 1, axis = axis } end
    local axisConfigs = {
        { axis = "LStickX", shift = 0, scale = 1 }, { axis = "LStickY", shift = 0, scale = -1 },
        { axis = "RStickX", shift = 0, scale = 1 }, { axis = "RStickY", shift = 0, scale = -1 },
        { axis = "GStickX", shift = 0, scale = 1 }, { axis = "GStickY", shift = 0, scale = 1 },
        { axis = "PStickX", shift = -0.5, scale = 2 }, { axis = "PStickY", shift = -0.5, scale = -2 },
        { axis = "LTrigger", shift = 0, scale = 1 }, { axis = "RTrigger", shift = 0, scale = 1 },
    }
    return {
        configID = { vendorID = 1356, productID = 3302 },
        comment = "Default Configuration for a 1356:3302 'DualSense Wireless Controller'",
        labelStyle = "Shapes",
        rawButtonMappings = raw, rawAxisMappings = rawAxes, axisConfigs = axisConfigs, stickConfigs = {},
    }
end

--[[ What the secure click runs, for the button's OnClick wrap (pre-body: self,
button, down). Attributes, set out of combat by Touchpad.lua:
  gpc-mode      "chord" | "split"
  gpc-cols/rows the grid
  gpc-stick     the touchpad's stick index
  gpc-lt/rt     the triggers' button indexes in GetGamePadState().buttons
  gpc-swipe     1: swipes are set, so act on the release (the finger may move)
  gpc-swipe-min how far the finger moves for a swipe
  gpc-m-<layer>-<zone>  that zone's (or swipe's) macro text
useOnKeyDown follows, so the secure button runs the macro on the same half of
the click (it ignores the other half). It acts once per click (both halves of the pad can report the same press, so
a held flag debounces: the restricted environment has no clock). It acts on the
release, at the finger's spot then. A layer with nothing there falls back to Base. ]]
T.SNIPPET = [[
    self:SetAttribute("type", nil)
    if self:GetAttribute("gpc-dual") == 1 and button ~= "RightButton" then
        -- A light tap (dual input): its Touch action, at the spot it touched.
        -- A full click presses the halves too; that touch is part of the
        -- click, not a tap: skipped.
        local state = GetGamePadState()
        local stick = state and state.sticks and state.sticks[self:GetAttribute("gpc-stick")]
        local x, y = stick and stick.x or 0, stick and stick.y or 0
        -- A tap reaches us after the finger left the pad, which then reads 0, 0:
        -- out of combat, the spot Touchpad.lua kept from just before (gpc-lx/ly);
        -- in combat that can't be kept, so the spot is unknown
        if not stick or ((stick.len or 0) == 0 and x == 0 and y == 0) then
            if SecureCmdOptionParse("[combat] 1; 0") == "1" then
                x, y = nil, nil
            else
                x, y = self:GetAttribute("gpc-lx"), self:GetAttribute("gpc-ly")
            end
        end
        local buttons = state and state.buttons
        local clickIndex = self:GetAttribute("gpc-click-key")
        local clicking = self:GetAttribute("gpc-held") or (clickIndex and buttons and buttons[clickIndex])
        if down then
            if self:GetAttribute("gpc-t-held") then
                return false
            end
            self:SetAttribute("gpc-t-held", true)
            self:SetAttribute("useOnKeyDown", false)
            self:SetAttribute("gpc-t-click", clicking and true or nil)
            return false
        end
        if not self:GetAttribute("gpc-t-held") then
            return false
        end
        self:SetAttribute("gpc-t-held", nil)
        self:SetAttribute("gpc-tx", x)
        self:SetAttribute("gpc-ty", y)
        if x == nil then
            return false
        end
        local partOfClick = self:GetAttribute("gpc-t-click") or clicking
            or (self:GetAttribute("gpc-c-echo") and x == self:GetAttribute("gpc-xl") and y == self:GetAttribute("gpc-yl"))
        self:SetAttribute("gpc-t-click", nil)
        self:SetAttribute("gpc-c-echo", nil)
        if partOfClick then
            return false
        end
        local cols, rows = self:GetAttribute("gpc-cols") or 1, self:GetAttribute("gpc-rows") or 1
        local col, row = cols, rows
        for i = 1, cols do
            if x < -1 + 2 * i / cols then
                col = i
                break
            end
        end
        for i = 1, rows do
            if y > 1 - 2 * i / rows then
                row = i
                break
            end
        end
        local zone = "r" .. row .. "c" .. col
        local lti, rti = self:GetAttribute("gpc-lt"), self:GetAttribute("gpc-rt")
        local lt = buttons and lti and buttons[lti] and true or false
        local rt = buttons and rti and buttons[rti] and true or false
        local layer = (lt and rt and "both") or (lt and "lt") or (rt and "rt") or "base"
        local macro = self:GetAttribute("gpc-t-" .. layer .. "-" .. zone)
        if not macro and layer ~= "base" then
            macro = self:GetAttribute("gpc-t-base-" .. zone)
        end
        self:SetAttribute("gpc-zone", zone)
        self:SetAttribute("gpc-layer", layer)
        self:SetAttribute("gpc-input", "touch")
        if not macro then
            return false
        end
        self:SetAttribute("macrotext", macro)
        self:SetAttribute("type", "macro")
        return
    end
    self:SetAttribute("gpc-input", "click")
    local swipes = self:GetAttribute("gpc-swipe") == 1
    do
        local st = GetGamePadState()
        local sk = st and st.sticks and st.sticks[self:GetAttribute("gpc-stick")]
        self:SetAttribute("gpc-tx", sk and sk.x or 0)
        self:SetAttribute("gpc-ty", sk and sk.y or 0)
    end
    -- Always on the release: at the press the game still reports the last touch's spot
    local keydown = false
    local state = GetGamePadState()
    local stick = state and state.sticks and state.sticks[self:GetAttribute("gpc-stick")]
    local x, y = stick and stick.x or 0, stick and stick.y or 0
    -- A tap reaches us after the finger left the pad, which then reads 0, 0:
    -- out of combat, the spot Touchpad.lua kept from just before (gpc-lx/ly);
    -- in combat that can't be kept, so the spot is unknown
    if not stick or ((stick.len or 0) == 0 and x == 0 and y == 0) then
        if SecureCmdOptionParse("[combat] 1; 0") == "1" then
            x, y = nil, nil
        else
            x, y = self:GetAttribute("gpc-lx"), self:GetAttribute("gpc-ly")
        end
    end
    if down then
        if self:GetAttribute("gpc-held") then
            return false
        end
        self:SetAttribute("gpc-held", true)
        self:SetAttribute("useOnKeyDown", keydown)
        -- The last release's spot again: the new touch hasn't arrived, so the
        -- start is unknown and this press can't be a swipe
        if x == self:GetAttribute("gpc-xl") and y == self:GetAttribute("gpc-yl") then
            self:SetAttribute("gpc-x0", nil)
            self:SetAttribute("gpc-y0", nil)
        else
            self:SetAttribute("gpc-x0", x)
            self:SetAttribute("gpc-y0", y)
        end
        if not keydown then
            return false
        end
    else
        if not self:GetAttribute("gpc-held") then
            return false
        end
        -- One half of the pad let go while the other is still pressed (the
        -- finger slid across the middle): wait for the last release. Only at
        -- the seam, so a pressed state that lags its own release can't block
        -- every other press.
        local keyIndex = self:GetAttribute("gpc-key")
        local buttons = state and state.buttons
        if keyIndex and buttons and buttons[keyIndex] and x and x > -0.25 and x < 0.25 then
            return false
        end
        self:SetAttribute("gpc-held", nil)
        if x == nil then
            return false
        end
        -- The game's own tap (tap to click) right after a swipe: a press at
        -- exactly the spot the swipe ended. Swallowed once.
        local echo = self:GetAttribute("gpc-swiped") and x == self:GetAttribute("gpc-xl")
            and y == self:GetAttribute("gpc-yl")
        self:SetAttribute("gpc-swiped", nil)
        self:SetAttribute("gpc-xl", x)
        self:SetAttribute("gpc-yl", y)
        self:SetAttribute("gpc-c-echo", true)
        if echo then
            return false
        end
        if keydown then
            return false
        end
    end
    local x0, y0 = self:GetAttribute("gpc-x0"), self:GetAttribute("gpc-y0")
    local zone
    if swipes and not down and x0 and y0 then
        local dx, dy = x - x0, y - y0
        local min = self:GetAttribute("gpc-swipe-min") or 0.6
        if dx * dx + dy * dy >= min * min then
            local ax, ay = dx < 0 and -dx or dx, dy < 0 and -dy or dy
            if ax > ay then
                zone = dx > 0 and "swipe-right" or "swipe-left"
            else
                zone = dy > 0 and "swipe-up" or "swipe-down"
            end
        end
    end
    if zone then
        self:SetAttribute("gpc-swiped", true)
    else
        local cols, rows = self:GetAttribute("gpc-cols") or 1, self:GetAttribute("gpc-rows") or 1
        local left, width = -1, 2
        if self:GetAttribute("gpc-mode") == "split" then
            left, width = 0, 1
        end
        local col, row = cols, rows
        for i = 1, cols do
            if x < left + width * i / cols then
                col = i
                break
            end
        end
        for i = 1, rows do
            if y > 1 - 2 * i / rows then
                row = i
                break
            end
        end
        zone = "r" .. row .. "c" .. col
    end
    local pad = state and state.buttons
    local lti, rti = self:GetAttribute("gpc-lt"), self:GetAttribute("gpc-rt")
    local lt = pad and lti and pad[lti] and true or false
    local rt = pad and rti and pad[rti] and true or false
    local layer = (lt and rt and "both") or (lt and "lt") or (rt and "rt") or "base"
    local macro = self:GetAttribute("gpc-m-" .. layer .. "-" .. zone)
    if not macro and layer ~= "base" then
        macro = self:GetAttribute("gpc-m-base-" .. zone)
    end
    self:SetAttribute("gpc-zone", zone)
    self:SetAttribute("gpc-layer", layer)
    if not macro then
        return false
    end
    self:SetAttribute("macrotext", macro)
    self:SetAttribute("type", "macro")
]]

-- The game windows a zone can open: the game's own button for each (the first
-- one this client has), clicked by the zone's macro, else the toggle Forever's
-- bindings and gamepad radial run (/run). Character things, then social, then
-- system. Started from Improved Forever's Actions.lua (MIT).
local R, I = "gamepad-radial-icon-", "Interface\\Icons\\"
T.WINDOWS = {
    { key = "character", label = "Character", atlas = R .. "character", icon = I .. "INV_Chest_Cloth_17",
        buttons = { "CharacterMicroButton" }, run = 'ToggleCharacter("PaperDollFrame")' },
    { key = "reputation", label = "Reputation", icon = I .. "Achievement_Reputation_01",
        run = 'ToggleCharacter("ReputationFrame")' },
    { key = "currency", label = "Currency", icon = I .. "INV_Misc_Coin_01", run = "CharacterFrame:ToggleTokenFrame()" },
    { key = "honor", label = "Honor", icon = I .. "INV_BannerPVP_01", run = 'ToggleCharacter("PVPRankFrame")' },
    { key = "bags", label = "Bags", atlas = R .. "bags", icon = I .. "INV_Misc_Bag_08",
        buttons = { "MainMenuBarBackpackButton", "BagsBarBackpackButton" }, run = "ToggleAllBags()" },
    { key = "spellbook", label = "Spellbook", atlas = R .. "spellbook", icon = I .. "INV_Misc_Book_09",
        buttons = { "SpellbookMicroButton", "PlayerSpellsMicroButton" } },
    { key = "talents", label = "Talents", atlas = R .. "talents", icon = I .. "Ability_Marksmanship",
        buttons = { "TalentMicroButton", "PlayerSpellsMicroButton" } },
    { key = "professions", label = "Professions", atlas = R .. "professions", icon = I .. "Trade_BlackSmithing",
        buttons = { "ProfessionMicroButton" }, run = "ToggleProfessionsBook()" },
    { key = "legacy", label = "Legacy", atlas = R .. "legacy", icon = I .. "INV_Misc_Book_11",
        buttons = { "LegacyMicroButton" }, run = "ToggleLegacySystemUI()" },
    { key = "questlog", label = "Quests & Map", atlas = R .. "quests", icon = I .. "INV_Misc_Book_08",
        buttons = { "QuestLogMicroButton" }, run = "ToggleQuestLog()" },
    -- (Floating Map's own card: its own window, Blizzard's map untouched; nothing without the addon)
    { key = "floatingmap", label = "Floating map", icon = I .. "INV_Misc_Map02",
        run = "if FloatingMap_Toggle then FloatingMap_Toggle() end" },
    -- (Frame Gambit's own keybinds, as cards: the same functions its Bindings.xml runs; nothing
    -- without the addon. Its keybinds stay where they are)
    { key = "fgcinematic", label = "Cinematic mode", icon = I .. "INV_Misc_Spyglass_03",
        run = "if FrameGambit_ToggleCinematic then FrameGambit_ToggleCinematic() end" },
    { key = "fgcamera", label = "Cinematic camera", icon = I .. "Ability_Hunter_EagleEye",
        run = "if FrameGambit_ToggleCinematicCamera then FrameGambit_ToggleCinematicCamera() end" },
    { key = "fgscreenshot", label = "Clean screenshot", icon = I .. "INV_Misc_Gem_Pearl_04",
        run = "if FrameGambit_CleanScreenshot then FrameGambit_CleanScreenshot() end" },
    { key = "collections", label = "Collections", atlas = R .. "collections", icon = I .. "Ability_Mount_RidingHorse",
        buttons = { "CollectionsMicroButton" }, run = "ToggleCollectionsJournal()" },
    { key = "mounts", label = "Mounts", icon = I .. "Ability_Mount_RidingHorse",
        run = "ToggleCollectionsJournal(COLLECTIONS_JOURNAL_TAB_INDEX_MOUNTS)" },
    { key = "pets", label = "Pets", icon = I .. "INV_Box_PetCarrier_01",
        run = "ToggleCollectionsJournal(COLLECTIONS_JOURNAL_TAB_INDEX_PETS)" },
    { key = "toys", label = "Toys", icon = I .. "INV_Misc_Toy_10",
        run = "ToggleCollectionsJournal(COLLECTIONS_JOURNAL_TAB_INDEX_TOYS)" },
    { key = "social", label = "Social", atlas = R .. "social", icon = I .. "INV_Misc_GroupLooking",
        run = "ToggleFriendsFrame(FRIEND_TAB_FRIENDS)" },
    { key = "who", label = "Who", icon = I .. "INV_Misc_Spyglass_02", run = "LFGVanilla_ToggleFrame(LFG_TAB_WHO)" },
    { key = "raid", label = "Raid", icon = I .. "INV_Misc_GroupNeedMore", run = "ToggleRaidFrame()" },
    { key = "channels", label = "Chat Channels", atlas = R .. "chat", icon = I .. "INV_Letter_15", run = "ToggleChannelFrame()" },
    { key = "guild", label = "Communities", atlas = R .. "communities", icon = I .. "INV_BannerPVP_02",
        buttons = { "GuildMicroButton", "CommunitiesMicroButton" }, run = "ToggleGuildFrame()" },
    { key = "groupfinder", label = "Group Finder", atlas = R .. "groupfinder", icon = I .. "INV_Misc_Eye_01",
        buttons = { "LFDMicroButton", "LFGMicroButton", "GroupFinderMicroButton" } },
    { key = "calendar", label = "Calendar", atlas = R .. "calendar", icon = I .. "INV_Misc_Note_02", run = "ToggleCalendar()" },
    { key = "macros", label = "Macros", icon = I .. "INV_Misc_Note_01", run = "ShowMacroFrame()" },
    { key = "clock", label = "Clock", atlas = R .. "stopwatch", icon = I .. "INV_Misc_PocketWatch_01", run = "TimeManager_Toggle()" },
    { key = "shop", label = "Shop", atlas = R .. "shop", icon = I .. "INV_Misc_Coin_02",
        buttons = { "StoreMicroButton" }, run = "ToggleStoreUI()" },
    { key = "support", label = "Support", icon = I .. "INV_Misc_QuestionMark", run = "ToggleHelpFrame()" },
    { key = "gamemenu", label = "Game Menu", atlas = R .. "gamemenu", icon = I .. "INV_Misc_Gear_01",
        buttons = { "MainMenuMicroButton" }, run = "ToggleGameMenu()" },
    -- (WoW Helper puts the cursor on the minimap's next node dot, its tooltip shown: HelperLink's
    -- check pixel; nothing without WoW Helper)
    { key = "checkminimap", label = "Check minimap", icon = I .. "INV_Misc_Map_01",
        run = "GamepadCompanionCheckMinimap()" },
}
-- Raid markers and pings: secure slash commands (/tm, /ping) in the key's macro, so they run on
-- combos too. Chosen as "window:<key>" (the same plumbing), listed under Markers.
local RT = "Interface\\TargetingFrame\\UI-RaidTargetingIcon_"
T.MARKS = {
    { key = "mark8", label = "Skull", icon = RT .. "8", macro = "/tm 8" },
    { key = "mark7", label = "Cross", icon = RT .. "7", macro = "/tm 7" },
    { key = "mark6", label = "Square", icon = RT .. "6", macro = "/tm 6" },
    { key = "mark5", label = "Moon", icon = RT .. "5", macro = "/tm 5" },
    { key = "mark4", label = "Triangle", icon = RT .. "4", macro = "/tm 4" },
    { key = "mark3", label = "Diamond", icon = RT .. "3", macro = "/tm 3" },
    { key = "mark2", label = "Circle", icon = RT .. "2", macro = "/tm 2" },
    { key = "mark1", label = "Star", icon = RT .. "1", macro = "/tm 1" },
    { key = "mark0", label = "Clear mark", icon = I .. "Spell_ChargeNegative", macro = "/tm 0" },
    -- (on the target, else where the game aims; Ping: the game picks the kind, as its own button.
    -- wheel: on a pad key held, the game's ping wheel instead: Keys.lua)
    { key = "ping", label = "Ping", icon = I .. "Ability_Hunter_MarkedForDeath", macro = "/ping", wheel = true },
    { key = "pingattack", label = "Ping: Attack", icon = I .. "Ability_DualWield", macro = "/ping attack", wheel = true },
    { key = "pingwarning", label = "Ping: Warning", icon = I .. "Spell_Shadow_DeathScream", macro = "/ping warning", wheel = true },
    { key = "pingonmyway", label = "Ping: On my way", icon = I .. "Ability_Tracking", macro = "/ping onmyway", wheel = true },
    { key = "pingassist", label = "Ping: Assist", icon = I .. "Spell_Holy_HolyBolt", macro = "/ping assist", wheel = true },
}
-- Where a talk goes (Say, Party, Guild...) and how (Voice, Normal words): MimezuChat.lua, the
-- same list as Halo's Chat slices. Each is its secure macro (it only saves the pick: no chat
-- call, which would taint the pad); WoW Helper types "/p " before the next talk. "window:chat_<key>"
T.CHAT = {}
local Chat = rawget(_G, "MimezuChat")   -- (loaded first in the .toc; absent in tests that leave it out)
for _, p in ipairs(type(Chat) == "table" and Chat.PICKS or {}) do
    T.CHAT[#T.CHAT + 1] = { key = "chat_" .. p.key, label = p.label, icon = p.icon, macro = Chat.Macro(p.key) }
end
-- Our own addons' main windows: MimezuAddons.lua, the same list as Halo's Addons slices. Each
-- runs the addon's slash command, as typed. "window:addon_<key>"; Choose lists the loaded ones
T.ADDONS = {}
local Addons = rawget(_G, "MimezuAddons")   -- (loaded first in the .toc; absent in tests that leave it out)
for _, e in ipairs(type(Addons) == "table" and Addons.LIST or {}) do
    T.ADDONS[#T.ADDONS + 1] = { key = "addon_" .. e.key, addon = e.key, label = Addons.Label(e), icon = Addons.Icon(e),
        atlas = Addons.Atlas(e), macro = Addons.Macro(e.key) }
end
T.WINDOW_BY_KEY = {}
for _, w in ipairs(T.WINDOWS) do T.WINDOW_BY_KEY[w.key] = w end
for _, w in ipairs(T.ADDONS) do T.WINDOW_BY_KEY[w.key] = w end
for _, w in ipairs(T.MARKS) do T.WINDOW_BY_KEY[w.key] = w end
for _, w in ipairs(T.CHAT) do T.WINDOW_BY_KEY[w.key] = w end
-- (World Map, removed: Forever's map is Quests & Map)
T.WINDOW_BY_KEY.map = T.WINDOW_BY_KEY.questlog

-- Quick use: the best item of a kind in the bags, or a fixed use. Quick.lua
-- picks the items out of combat and gives each its macro; in combat the last
-- pick stays. Used by every binder (zones, gestures, pad buttons).
T.QUICK = {
    { key = "food", label = "Food", icon = I .. "INV_Misc_Food_15", none = "No food" },
    { key = "drink", label = "Drink", icon = I .. "INV_Drink_07", none = "No drink" },
    { key = "health", label = "Health potion", icon = I .. "INV_Potion_54", none = "No potion" },
    { key = "mana", label = "Mana potion", icon = I .. "INV_Potion_76", none = "No potion" },
    { key = "trinket1", label = "Trinket 1", icon = I .. "INV_Jewelry_Talisman_01", slot = 13, none = "Empty slot" },
    { key = "trinket2", label = "Trinket 2", icon = I .. "INV_Jewelry_Talisman_02", slot = 14, none = "Empty slot" },
    { key = "mount", label = "Random mount", icon = I .. "Ability_Mount_RidingHorse", run = "C_MountJournal.SummonByID(0)" },
    { key = "pet", label = "Random pet", icon = I .. "INV_Box_PetCarrier_01", run = "C_PetJournal.SummonRandomPet(false)" },
    -- (the best pole from the bags, or back to your weapons: MimezuFishing's macro, Quick.lua)
    { key = "fish", label = "Fishing pole", icon = I .. "INV_Fishingpole_02", swap = true, none = "No fishing pole" },
    -- (the item of the quest you're at: T.QuestOrder, Quick.lua)
    { key = "quest", label = "Quest item", icon = I .. "INV_Misc_Note_01", none = "No quest item" },
}
T.QUICK_BY_KEY = {}
for _, q in ipairs(T.QUICK) do T.QUICK_BY_KEY[q.key] = q end

-- A mage's food and water
T.CONJURED = {}
for _, id in ipairs({ 5349, 1113, 1114, 1487, 8075, 8076, 22895, 5350, 2288, 2136, 3772, 8077, 8078, 8079 }) do
    T.CONJURED[id] = true
end
-- A warlock's healthstones (Minor to Major, with the Improved ones)
T.HEALTHSTONES = {}
for _, id in ipairs({ 5512, 19004, 19005, 5511, 19006, 19007, 5509, 19008, 19009,
    5510, 19010, 19011, 9421, 19012, 19013 }) do
    T.HEALTHSTONES[id] = true
end

--[[ What a bag item is for: { food = true, drink = true, health = true, mana = true }
or nil. item: { id, name, spell (its use spell's name), classID, subclass }.
Food and drink by the use spell ("Food", "Drink", "Refreshment"); potions by
name ("Healing", "Mana", "Rejuvenation"). ]]
function T.QuickKinds(item)
    if T.HEALTHSTONES[item.id] then return { health = true } end
    if item.classID ~= 0 then return nil end
    local spell = (item.spell or ""):lower()
    if item.subclass == 5 then
        local drink, food = spell:find("drink") ~= nil, spell:find("food") ~= nil
        if spell:find("refreshment") or (drink and food) then return { food = true, drink = true } end
        if drink then return { drink = true } end
        if food then return { food = true } end
        return nil
    end
    if item.subclass == 1 then
        local text = ((item.name or "") .. " " .. spell):lower()
        local both = text:find("rejuvenation") ~= nil
        local health = both or text:find("heal") ~= nil
        local mana = both or text:find("mana") ~= nil
        if health or mana then return { health = health or nil, mana = mana or nil } end
    end
    return nil
end

--[[ The items for a Quick use key, best first: { id, ... }. items: as above,
plus reqLevel, ilvl, quality, buff (Well Fed food), usable (false: the game
says no). Conjured first, then healthstones, then the highest level; buff
food only when nothing else is left. ]]
function T.QuickOrder(key, items, level)
    local list = {}
    for _, item in ipairs(items) do
        local kinds = T.QuickKinds(item)
        local fits = kinds and kinds[key] and item.usable ~= false
            and not (item.reqLevel and level and item.reqLevel > level)
        if fits then list[#list + 1] = item end
    end
    local function Rank(item)
        return (T.CONJURED[item.id] or T.HEALTHSTONES[item.id]) and 0 or (item.buff and 2 or 1)
    end
    table.sort(list, function(a, b)
        local ra, rb = Rank(a), Rank(b)
        if ra ~= rb then return ra < rb end
        if (a.reqLevel or 0) ~= (b.reqLevel or 0) then return (a.reqLevel or 0) > (b.reqLevel or 0) end
        if (a.ilvl or 0) ~= (b.ilvl or 0) then return (a.ilvl or 0) > (b.ilvl or 0) end
        if (a.quality or 0) ~= (b.quality or 0) then return (a.quality or 0) > (b.quality or 0) end
        return a.id > b.id
    end)
    local ids = {}
    for i, item in ipairs(list) do ids[i] = item.id end
    return ids
end

--[[ The quest item to use, best first: { id, ... }. items: { id, quest (a
quest log item, not just a bag one), dist (yards squared to its quest; nil:
not on this map), complete, usable (false: the game says no) }. Quest log
items first, unfinished before finished, the nearest first; then quest items
from the bags that have a use. ]]
function T.QuestOrder(items)
    local list = {}
    for _, item in ipairs(items) do
        if item.id and item.usable ~= false then list[#list + 1] = item end
    end
    local function Rank(item)
        if not item.quest then return 4 end
        return (item.complete and 2 or 0) + (item.dist and 0 or 1)
    end
    table.sort(list, function(a, b)
        local ra, rb = Rank(a), Rank(b)
        if ra ~= rb then return ra < rb end
        if a.dist and b.dist and a.dist ~= b.dist then return a.dist < b.dist end
        return a.id < b.id
    end)
    -- (one item, two quests or also in the bags: its best place counts)
    local ids, seen = {}, {}
    for _, item in ipairs(list) do
        if not seen[item.id] then seen[item.id] = true; ids[#ids + 1] = item.id end
    end
    return ids
end

--[[ The macro for a Quick use key, from its picked items (best first), or nil.
Food and drink: the best one (they can't be used in combat, and the pick is
redone as soon as the bags change). Potions: the best and up to two more, all
sharing one cooldown, so a press uses the first one still in the bags.
Healthstones and potions don't share it: a stone in the bags is the only pick. ]]
function T.QuickMacro(key, ids)
    local q = T.QUICK_BY_KEY[key]
    if not q then return nil end
    if q.slot then return "/use " .. q.slot end
    if q.run then return "/run " .. q.run end
    if q.swap then return nil end   -- (Quick.lua: Q.Macro)
    if not (ids and ids[1]) then return nil end
    if key == "food" or key == "drink" or key == "quest" then return "/use item:" .. ids[1] end
    local stone = T.HEALTHSTONES[ids[1]] == true
    local lines = {}
    for _, id in ipairs(ids) do
        if #lines >= 3 then break end
        if (T.HEALTHSTONES[id] == true) == stone then lines[#lines + 1] = "/use item:" .. id end
    end
    return table.concat(lines, "\n")
end

-- The kinds of action every binder takes: zones, gestures, keys and bar slots
-- (a slot runs the others through a macro, SlotMacros.lua)
T.ACCEPTS = { spell = true, item = true, macro = true, halo = true, window = true, text = true, quick = true, pet = true,
    bind = true }
-- Bar slots run actions through macros: a Blizzard binding can't run from one
T.SLOT_ACCEPTS = {}
for kind, on in pairs(T.ACCEPTS) do if kind ~= "bind" then T.SLOT_ACCEPTS[kind] = on end end

-- Blizzard's own gamepad functions, run as key bindings ("bind:focus"). A
-- binding runs Blizzard's code securely; a macro or /run would taint its
-- focus state (gamepad item use then fails). So these go on keys only: pad
-- buttons, gestures, and touchpad zones (the zone under the finger has the
-- touchpad's key, out of combat). Not on bar slots.
T.BINDINGS = {
    { key = "focus", label = "Focus UI", binding = "TOGGLEUIFOCUS", icon = "Interface\\Icons\\Spell_Holy_MindVision" },
    { key = "radial", label = "Radial", binding = "OPENRADIAL", icon = "Interface\\Icons\\INV_Misc_Gear_01" },
    { key = "ping", label = "Ping wheel", binding = "TOGGLEPINGSYSTEM", icon = "Interface\\Icons\\Ability_Hunter_MarkedForDeath" },
    -- (no binding: WoW Helper's own hold. While the key is held the strip's hold value says 10
    -- and WoW Helper records the microphone; the release puts your words in chat, RP Voice's
    -- way. Pad keys only: a hold)
    { key = "talk", label = "Talk", hold = 10, icon = "Interface\\Icons\\Ability_Warrior_BattleShout" },
}
T.BINDING_BY_KEY = {}
for _, b in ipairs(T.BINDINGS) do T.BINDING_BY_KEY[b.key] = b end
-- Pad keys take everything, and WoW Helper's holds (Talk)
T.KEY_ACCEPTS = { hold = true }
for kind, on in pairs(T.ACCEPTS) do T.KEY_ACCEPTS[kind] = on end

-- A ping whose pad key, held, opens the game's ping wheel (Keys.lua)
function T.HoldsWheel(action)
    if type(action) ~= "string" then return false end
    local w = T.WINDOW_BY_KEY[action:match("^window:(.+)$") or ""]
    return w and w.wheel == true or false
end

-- The Blizzard binding an action runs ("TOGGLEUIFOCUS"), or nil
function T.BindingOf(action)
    if type(action) ~= "string" then return nil end
    local b = T.BINDING_BY_KEY[action:match("^bind:(.+)$") or ""]
    return b and b.binding or nil
end

-- The hold value WoW Helper acts on itself while the key is held (Talk: 10), or nil
function T.HoldOf(action)
    if type(action) ~= "string" then return nil end
    local b = T.BINDING_BY_KEY[action:match("^bind:(.+)$") or ""]
    return b and b.hold or nil
end

-- The name of the character macro a bar slot runs an action through (16
-- letters at most): "gpc:q:food", or a hash of a long one ("gpc:t:1a2b3c4d").
-- Spells, items and macros go on a slot as they are: nil.
local SHORT = { quick = "q", window = "w", halo = "h", text = "t", pet = "p" }
function T.SlotMacroName(action)
    if not ValidAction(action) then return nil end
    local kind, value = action:match("^(%a+):(.+)$")
    local short = SHORT[kind]
    if not short then return nil end
    local name = "gpc:" .. short .. ":" .. value
    if #name <= 16 and not name:find("%c") then return name end
    local h = 5381
    for i = 1, #action do h = (h * 33 + action:byte(i)) % 2147483648 end
    return ("gpc:%s:%08x"):format(short, h)
end

--[[ A zone's macro text, or nil. lookup has the game calls:
  button(name)   true when that global button exists
  spellName(id), macroBody(name) ]]
function T.MacroText(action, lookup)
    if not ValidAction(action) then return nil end
    local kind, value = action:match("^(%a+):(.+)$")
    if kind == "window" then
        local w = T.WINDOW_BY_KEY[value]
        if w and w.macro then return w.macro end
        for _, name in ipairs(w and w.buttons or {}) do
            if lookup.button(name) then return "/click " .. name end
        end
        return w and w.run and ("/run " .. w.run) or nil
    elseif kind == "quick" then
        return lookup.quick and lookup.quick(value) or nil
    elseif kind == "pet" then
        -- (a battle pet GUID: letters, digits, dashes)
        return value:match("^[%w%-]+$") and ('/run C_PetJournal.SummonPetByGUID("' .. value .. '")') or nil
    elseif kind == "spell" then
        local name = lookup.spellName(tonumber(value))
        return name and ("/cast " .. name) or nil
    elseif kind == "item" then
        return tonumber(value) and ("/use item:" .. value) or nil
    elseif kind == "macro" then
        return lookup.macroBody(value)
    elseif kind == "text" then
        return value
    elseif kind == "halo" then
        return T.HaloMacro(value, lookup)
    end
end

-- A Halo ring's macro: "/click HaloButton t<id> true". The game's /click reads
-- <name> <mouse button> <down>, and Halo opens a ring from t<id> on a down
-- click only, like its tap mode. (Not "t<id> LeftButton true": the down was
-- "LeftButton true", read as false, and the ring never opened, 2026-11-22.)
function T.HaloMacro(id, lookup)
    id = tostring(id or ""):match("^%d+$")
    if not id or not (lookup and lookup.haloRing and lookup.haloRing(id)) then return nil end
    return "/click HaloButton t" .. id .. " true"
end

-- A Halo ring's name in the layout: "Halo: Utility"
function T.HaloLabel(name)
    if type(name) ~= "string" or name == "" then return "Halo ring" end
    return "Halo: " .. name
end

return T
