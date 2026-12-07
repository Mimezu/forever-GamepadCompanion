local _, ns = ...
ns.Model = {}
local M = ns.Model
M.layers = { "base", "lt", "rt", "both" }
M.classLayers = { "classLeft", "classRight" }
-- Standard layout: one entry per native bar. Compact layout: Blizzard stacks the
-- four trigger bars on one anchor and shows only the active one, so a single
-- "bars" entry drives all four there.
M.layoutLayers = { "base", "lt", "rt", "both", "stance", "classLeft", "classRight" }
M.compactLayers = { "bars", "stance", "classLeft", "classRight" }
M.barKeys = { base = "topBar", lt = "leftBar", rt = "rightBar", both = "bottomBar", stance = "stanceBar" }
M.classKeys = { classLeft = "LeftClassAction", classRight = "RightClassAction" }
M.promptKeys = { classLeft = "LeftInputPrompt", classRight = "RightInputPrompt" }
-- What each placed bar is called, and the class buttons by what they open
M.layerNames = { bars = "Action bars", base = "Base", lt = "L2", rt = "R2", both = "L2 + R2", stance = "Stance",
    classLeft = "L1 + L2", classRight = "R1 + R2" }
M.classMenuNames = { Forms = "Form menu", Auras = "Aura menu", Stances = "Stance menu", Pet = "Pet menu",
    ["Pet spells"] = "Pet spells" }
M.modes = { "compact", "standard" }
-- Active zoom was removed in 0.4.0: Blizzard's Edit Mode "Expand" setting on the
-- controller action bar enlarges the selected bar natively.
M.bounds = { x = { -2000, 2000 }, y = { -2000, 2000 }, scale = { 0.5, 2 } }
-- Options window styles: A controller-friendly (default), B Legacy window,
-- C classic. Version 2 swapped A and C; older saves keep the look they had.
M.styles = { A = true, B = true, C = true }
M.styleVersion = 2
function M.OptionsStyle(raw)
    local style = M.styles[raw.optionsStyle] and raw.optionsStyle or "A"
    if raw.optionsStyleVersion ~= M.styleVersion and style == "C" then style = "A" end
    return style
end

-- Which native class-action button each class receives in Forever (Camelot).
M.classButtonUse = {
    DRUID = { classLeft = "Forms" },
    PALADIN = { classLeft = "Auras" },
    WARRIOR = { classRight = "Stances" },
    HUNTER = { classLeft = "Pet", classRight = "Pet spells" },
    WARLOCK = { classLeft = "Pet", classRight = "Pet spells" },
}

function M.Readable(value)
    return not (issecretvalue and issecretvalue(value))
end

function M.Copy(value)
    if not M.Readable(value) then return nil end
    if type(value) ~= "table" then return value end
    local result = {}
    for key, child in pairs(value) do result[key] = M.Copy(child) end
    return result
end

function M.Number(value, low, high, fallback)
    if not M.Readable(value) or type(value) ~= "number" or value ~= value or value == math.huge or value == -math.huge then
        return fallback
    end
    return math.max(low, math.min(high, value))
end

local function Entry(raw)
    raw = type(raw) == "table" and raw or {}
    return {
        x = M.Number(raw.x, -2000, 2000, 0), y = M.Number(raw.y, -2000, 2000, 0),
        scale = M.Number(raw.scale, 0.5, 2, 1),
    }
end
M.Entry = Entry

function M.IsLayer(mode, layer)
    for _, key in ipairs(mode == "compact" and M.compactLayers or M.layoutLayers) do
        if key == layer then return true end
    end
    return false
end

function M.Normalize(raw)
    raw = type(raw) == "table" and raw or {}
    local result = { version = 2, enabled = raw.enabled ~= false, bars = {}, compact = {},
        classPrompts = raw.classPrompts ~= false, optionsStyle = M.OptionsStyle(raw),
        optionsStyleVersion = M.styleVersion }
    local bars = type(raw.bars) == "table" and raw.bars or {}
    for _, layer in ipairs(M.layoutLayers) do result.bars[layer] = Entry(bars[layer]) end
    -- Version 1 saves predate compact mode; its layout starts at native placement.
    local compact = type(raw.compact) == "table" and raw.compact or {}
    for _, layer in ipairs(M.compactLayers) do result.compact[layer] = Entry(compact[layer]) end
    -- Minimap icon: shown unless turned off; its angle round the minimap, in degrees
    local minimap = type(raw.minimap) == "table" and raw.minimap or {}
    result.minimap = { shown = minimap.shown ~= false, angle = M.Number(minimap.angle, 0, 360, 200) }
    -- Per class: the class-dependent bars' own places (perClass[CLASS][mode][layer])
    result.perClass = {}
    if type(raw.perClass) == "table" then
        for class, modes in pairs(raw.perClass) do
            if type(class) == "string" and M.Readable(class) and type(modes) == "table" then
                for _, mode in ipairs(M.modes) do
                    local saved = type(modes[mode]) == "table" and modes[mode] or nil
                    for layer in pairs(M.perClassLayers) do
                        if saved and type(saved[layer]) == "table" and M.IsLayer(mode, layer) then
                            result.perClass[class] = result.perClass[class] or {}
                            result.perClass[class][mode] = result.perClass[class][mode] or {}
                            result.perClass[class][mode][layer] = Entry(saved[layer])
                        end
                    end
                end
            end
        end
    end
    if next(result.perClass) == nil then result.perClass = nil end
    return result
end

-- The class-dependent bars (each class's own stance bar and menu buttons): placed per class,
-- a class without a place of its own takes the shared one. The other bars are shared.
M.perClassLayers = { stance = true, classLeft = true, classRight = true }

-- This character's class ("WARRIOR"), nil when not known (M.class: set by a test)
function M.Class()
    if M.class then return M.class end
    if not UnitClass then return nil end
    local ok, _, class = pcall(UnitClass, "player")
    if ok and type(class) == "string" and M.Readable(class) then return class end
    return nil
end

local function ModeKey(mode) return mode == "compact" and "compact" or "standard" end

-- A class's own entry for a layer, or nil
function M.ClassEntry(settings, mode, layer, class)
    class = class or M.Class()
    if not (class and M.perClassLayers[layer]) then return nil end
    local per = type(settings.perClass) == "table" and settings.perClass[class]
    local t = type(per) == "table" and per[ModeKey(mode)]
    return type(t) == "table" and type(t[layer]) == "table" and t[layer] or nil
end

-- Settings table for one mode: standard is `bars`, compact is `compact`; this class's own
-- entries in place of the shared ones (a view; write through M.Own / M.SetEntry)
function M.Layout(settings, mode, class)
    local shared = mode == "compact" and settings.compact or settings.bars
    class = class or M.Class()
    local per = class and type(settings.perClass) == "table" and settings.perClass[class]
    local own = type(per) == "table" and per[ModeKey(mode)]
    if type(own) ~= "table" or next(own) == nil then return shared end
    local view = {}
    for layer, entry in pairs(shared) do view[layer] = entry end
    for layer, entry in pairs(own) do if M.perClassLayers[layer] then view[layer] = entry end end
    return view
end

-- The entry a change to a layer writes: a class-dependent bar's this class's own (made from the
-- shared one the first time), any other the shared one
function M.Own(settings, mode, layer, class)
    local shared = mode == "compact" and settings.compact or settings.bars
    class = class or M.Class()
    if not (class and M.perClassLayers[layer]) then return shared[layer] end
    local mine = M.ClassEntry(settings, mode, layer, class)
    if mine then return mine end
    if type(settings.perClass) ~= "table" then settings.perClass = {} end
    settings.perClass[class] = settings.perClass[class] or {}
    local key = ModeKey(mode)
    settings.perClass[class][key] = settings.perClass[class][key] or {}
    local from = shared[layer]
    -- (a compact stance bar still following the stack starts from the stack's place)
    if mode == "compact" and layer == "stance" and (not from or M.IsDefault(from)) then from = shared.bars end
    mine = M.Copy(from) or Entry()
    settings.perClass[class][key][layer] = mine
    return mine
end

-- A layer's entry replaced (Reset, Copy): a class-dependent bar's for this class only
function M.SetEntry(settings, mode, layer, entry, class)
    class = class or M.Class()
    if class and M.perClassLayers[layer] then
        M.Own(settings, mode, layer, class)
        settings.perClass[class][ModeKey(mode)][layer] = entry
        return
    end
    local shared = mode == "compact" and settings.compact or settings.bars
    shared[layer] = entry
end

-- The entry that actually drives a native layer in the given mode.
function M.Config(settings, mode, layer)
    local mine = M.ClassEntry(settings, mode, layer)
    -- Compact: a stance bar takes a trigger bar's place in the stack, so until it is
    -- placed on its own it follows the stacked bars (their scale and offsets)
    if mode == "compact" and layer == "stance" then
        local own = mine or settings.compact.stance
        if own and not M.IsDefault(own) then return own end
        return settings.compact.bars
    end
    if mine then return mine end
    if mode == "compact" then
        if M.barKeys[layer] and layer ~= "stance" then layer = "bars" end
        return settings.compact[layer]
    end
    return settings.bars[layer]
end

function M.DesiredScale(hostScale, settings)
    return hostScale * settings.scale
end

function M.IsDefault(settings)
    return settings.x == 0 and settings.y == 0 and settings.scale == 1
end

function M.SameState(a, b)
    for key, value in pairs(a) do if b[key] ~= value then return false end end
    for key, value in pairs(b) do if a[key] ~= value then return false end end
    return true
end
