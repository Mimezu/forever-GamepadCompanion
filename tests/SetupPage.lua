-- The Setup tab: three columns of cards placed from one layout (pg.COLUMNS): none meet, all
-- inside the page, each card where the layout says; every control there exactly once, and the
-- cards' switches (the flight card's too) on the Cards tab only. (The harness: tests/Haptics.lua's.)
-- lua5.1 tests/SetupPage.lua <addon folder>
local root = arg[1] or "."
local ns = {}
local combat, now = false, 100
local created, registered, calls = {}, {}, {}
local methods = {}
local function new(kind, name, parent)
    local f = setmetatable({ kind = kind, name = name, parent = parent, scripts = {}, shown = true, points = {},
        attributes = {}, enabled = true }, { __index = function(_, key)
        if methods[key] then return methods[key] end
        if type(key) == "string" and key:match("^%u") and not key:match("^C_") and not key:match("^[A-Z_]+$") then return function() end end
    end })
    created[#created + 1] = f
    if name then _G[name] = f end
    return f
end
function methods:SetScript(key, callback) self.scripts[key] = callback end
function methods:GetScript(key) return self.scripts[key] end
function methods:HookScript(key, callback)
    local previous = self.scripts[key]
    self.scripts[key] = function(...) if previous then previous(...) end; callback(...) end
end
function methods:SetText(text) self.text = text end
function methods:GetText() return self.text end
function methods:CreateFontString() return new("FontString", nil, self) end
function methods:CreateTexture() return new("Texture", nil, self) end
function methods:SetPoint(point, a, b, c, d)
    if type(a) == "number" then self.points[#self.points + 1] = { point, self.parent, point, a, b }
    else self.points[#self.points + 1] = { point, a, b, c, d } end
end
function methods:ClearAllPoints() self.points = {} end
function methods:SetSize(w, h) self.width, self.height = w, h end
function methods:SetWidth(w) self.width = w end
function methods:SetHeight(h) self.height = h end
function methods:GetWidth() return self.width or 0 end
function methods:GetHeight() return self.height or 0 end
function methods:GetSize() return self:GetWidth(), self:GetHeight() end
function methods:IsShown() return self.shown end
function methods:Show()
    local was = self.shown; self.shown = true
    if not was and self.scripts.OnShow then self.scripts.OnShow(self) end
end
function methods:Hide()
    local was = self.shown; self.shown = false
    if was and self.scripts.OnHide then self.scripts.OnHide(self) end
end
function methods:SetShown(v) if v then self:Show() else self:Hide() end end
function methods:IsVisible()
    local f = self
    while f do if not f.shown then return false end; f = f.parent end
    return true
end
function methods:IsEnabled() return self.enabled end
function methods:SetEnabled(v)
    local was = self.enabled; self.enabled = v and true or false
    if was ~= self.enabled and self.scripts[self.enabled and "OnEnable" or "OnDisable"] then
        self.scripts[self.enabled and "OnEnable" or "OnDisable"](self)
    end
end
function methods:SetChecked(v) self.checked = v and true or false end
function methods:GetChecked() return self.checked end
function methods:SetAttribute(key, value) self.attributes[key] = value end
function methods:HasFocus() return self.focus == true end
local focused
function methods:SetFocus()
    -- Like the client: focusing one box takes focus from the other.
    if focused and focused ~= self then focused:ClearFocus() end
    focused = self
    self.focus = true
    if self.scripts.OnEditFocusGained then self.scripts.OnEditFocusGained(self) end
end
function methods:ClearFocus()
    local was = self.focus; self.focus = false
    if was and self.scripts.OnEditFocusLost then self.scripts.OnEditFocusLost(self) end
end
function methods:SetScale(s) self.scale = s end
function methods:SetTextColor(r, g, b) self.color = { r, g, b } end
function CreateFrame(kind, name, parent) return new(kind, name, parent) end
UIParent = new("Frame", "UIParent")
function UIParent:GetWidth() return 1920 end
function UIParent:GetHeight() return 1080 end
UISpecialFrames = {}
GameTooltip = new("Frame", "GameTooltip")
NineSliceUtil = { ApplyLayoutByName = function(frame, layout) frame.nineslice = layout end }
C_Texture = { GetAtlasInfo = function() return { file = 1, width = 64, height = 64, leftTexCoord = 0, rightTexCoord = 1, topTexCoord = 0, bottomTexCoord = 1 } end }

-- Game ----------------------------------------------------------------------------
local vib, otherLoaded = {}, false
function methods:RegisterEvent(e) self.events = self.events or {}; self.events[e] = true end
function methods:RegisterUnitEvent(e) self.events = self.events or {}; self.events[e] = true end
function methods:SetDesaturated(v) self.desaturated = v end
function methods:SetTexture(t) self.texture = t end
function methods:SetAlpha(a) self.alpha = a end
local timers = {}
C_Timer = {
    After = function(_, fn) timers[#timers + 1] = fn end,
    NewTimer = function(_, fn) local t = { fn = fn, Cancel = function(self) self.cancelled = true end }; timers[#timers + 1] = t; return t end,
}
local function RunTimers()
    local list = timers; timers = {}
    for _, t in ipairs(list) do
        if type(t) == "function" then t() elseif not t.cancelled then t.fn() end
    end
end
C_GamePad = {
    SetVibration = function(motor, v) vib[#vib + 1] = { motor, v } end,
    StopVibration = function() vib[#vib + 1] = { "stop" } end,
}
C_AddOns = { IsAddOnLoaded = function(name) return name == "ImprovedForever_Vibration" and otherLoaded end }
function hooksecurefunc() end
function wipe(t) for k in pairs(t) do t[k] = nil end; return t end
format = string.format
function print() end
UnitRace = function() return "Human", "Human", 1 end
UnitSex = function() return 2 end
GetSpellInfo = function(id) return "Spell " .. tostring(id) end
LowHealthFrame, FrameGambitAPI, SettingsPanel, SOUNDKIT, GAMEPAD_MOD_LEFT = false, false, false, false, "SHIFT"
-- (any other game function the addon reads: a no-op. Only those listed in
-- tests/fixtures/game-globals.txt: any other capitalised global is an error, never
-- a silent no-op (night review 2 V-1: a local used before its declaration hid here))
local GAME_GLOBALS = {}
for line in io.lines(root .. "/tests/fixtures/game-globals.txt") do
    local name = line:match("^([%w_]+)")
    if name then GAME_GLOBALS[name] = true end
end
-- (the addon's SavedVariables: nil until the game loads them, as in the game)
local SAVED_VARS = {}
for line in io.lines(root .. "/GamepadCompanion.toc") do
    local list = line:match("^## SavedVariables[%w]*:%s*(.+)")
    if list then for name in list:gmatch("[%w_]+") do SAVED_VARS[name] = true end end
end
setmetatable(_G, { __index = function(_, key)
    if type(key) == "string" and key:match("^%u") and not key:match("^C_") and not key:match("^[A-Z_]+$") then
        if GAME_GLOBALS[key] then return function() end end
        if SAVED_VARS[key] then return nil end
        error("unknown global " .. key .. " (not the addon's, not in tests/fixtures/game-globals.txt)", 2)
    end
end })

local settings = { optionsStyle = "A" }
GamepadCompanionAPI = { GetSettings = function() return settings end, GetCapabilities = function() return {} end }
local API = GamepadCompanionAPI
GamepadCompanionCharDB = nil
local haloListeners = {}
Halo = { On = function(kind, fn) haloListeners[kind] = haloListeners[kind] or {}; table.insert(haloListeners[kind], fn) end }
local function HaloFire(kind, ...) for _, fn in ipairs(haloListeners[kind] or {}) do fn(...) end end

-- More of the game for the Beta engine ------------------------------------------------
function GetTime() return now end
date = os.date
local led = {}
C_GamePad.SetLedColor = function(c) led[#led + 1] = c end
C_GamePad.ClearLedColor = function() led[#led + 1] = "clear" end
C_GamePad.GetPowerLevel = function() return 3 end
C_GamePad.GetActiveDeviceID = function() return 1 end
local axes = { 0, 0, 0, 0, 0, 0 }
C_GamePad.GetDeviceMappedState = function() return { axes = axes, buttons = {}, labelStyle = "Shapes" } end
CreateColor = function(r, g, b) return { r = r, g = g, b = b } end
C_Timer.NewTicker = function(_, fn) local t = { fn = fn, Cancel = function() end }; return t end
UnitClass = function() return "Rogue", "ROGUE" end
RAID_CLASS_COLORS = { ROGUE = { r = 1, g = 0.96, b = 0.41 } }
InCombatLockdown = function() return combat end
IsShiftKeyDown = function() return false end
function methods:HighlightText() end
function methods:SetMaxLetters() end

UnitName = function() return "Tester" end
GetRealmName = function() return "Noir" end
GamepadCompanionCharDB = { version = 1 }   -- (an existing character: the code's defaults, not Recommended)
EventRegistry = { RegisterCallback = function() end }
Enum = { EncounterLootDropRollState = { NeedMainSpec = 0, NeedOffSpec = 1, Transmog = 2, Greed = 3, NoRoll = 4, Pass = 5 } }
function methods:CreateMaskTexture() return new("Texture", nil, self) end
function methods:CreateAnimationGroup() return new("AnimationGroup", nil, self) end
function methods:CreateAnimation() return new("Animation", nil, self) end
function methods:IsPlaying() return false end
function methods:SetFrameStrata(s) self.strata = s end
function methods:GetFrameStrata() return self.strata or "MEDIUM" end
for _, file in ipairs({ "Profiles.lua", "Model.lua", "Shared.lua", "TouchModel.lua", "Gestures.lua", "OptionsSkin.lua", "Window.lua", "Rumble.lua", "Haptics.lua", "Timing.lua", "Volume.lua",
    "HapticsLab.lua", "HelperLink.lua", "TriggerRules.lua", "Stack.lua", "Hush.lua", "LightPresets.lua", "Lights.lua", "HelperCues.lua", "FullFeel.lua", "TriggerStack.lua", "HapticsDebug.lua", "Battery.lua", "Staircase.lua", "HapticsUI.lua",
    "ProfileMenu.lua", "LightPicker.lua", "SpellOverrides.lua", "RumblePage.lua", "LearnedPage.lua", "BetaPage.lua", "SetupPage.lua",
    "FishingJournal.lua", "FishingToast.lua", "Passage.lua", "MealFoods.lua", "MealCard.lua", "DungeonToasts.lua", "CardsPage.lua" }) do
    assert(loadfile(root .. "/" .. file))("GamepadCompanion", ns)
end
-- (the modules the Setup cards read, stood in for: each switch's own)
local function Switch() local on = true; return function() return on end, function(v) on = v end end
local fishing, mining = {}, {}
ns.Fishing = { Settings = function() return fishing end, Apply = function() end }
ns.FishingLure = { Setting = function() return fishing end, Refresh = function() end, Bags = function() return {} end,
    Current = function() return nil end }
ns.Mining = { Settings = function() return mining end, Apply = function() end }
ns.MiningCard = { Enabled = function() return true end, SetEnabled = function() end }
assert(loadfile(root .. "/NodeSense.lua"))("GamepadCompanion", ns)
local at, set = Switch(); ns.AutorunTurn = { Enabled = at, SetEnabled = set, CVAR = "x", MOVING = "1" }
local cp, cps = Switch(); ns.CameraPitch = { Enabled = cp, SetEnabled = cps }
local lh, lhs = Switch(); ns.LazyHand = { Wanted = lh, Set = function(v) lhs(v); return v end }
local bg, bgs = Switch(); ns.BagGrid = { Enabled = bg, SetEnabled = bgs }
local fl, fls = Switch(); local fn, fns = Switch()
ns.FlightList = { Enabled = fl, SetEnabled = fls, NoteOn = fn, SetNote = fns }
local fc, fcs = Switch(); ns.FlightCard = { Enabled = fc, SetEnabled = fcs }
local pb, pbs = Switch(); ns.PadBars = { Enabled = pb, SetEnabled = pbs }
for _, f in ipairs(created) do
    if f.events and f.events.ADDON_LOADED and f.scripts.OnEvent then f.scripts.OnEvent(f, "ADDON_LOADED", "GamepadCompanion") end
end
local pg, Shell = ns.SetupPage, ns.Shell

-- The layout: inside the page, no two cards meet
local L = pg.Layout()
local keys = {}
for key in pairs(L) do keys[#keys + 1] = key end
table.sort(keys)
assert(#keys == 9, "nine cards: " .. table.concat(keys, ","))
for _, k in ipairs(keys) do
    local r = L[k]
    assert(r.x >= 0 and r.x + r.w <= Shell.W, k .. ": inside the page's width")
    assert(r.y <= 0 and -r.y + r.h <= Shell.H, k .. ": inside the page's height (" .. (-r.y + r.h) .. " of " .. Shell.H .. ")")
end
for i, a in ipairs(keys) do
    for j = i + 1, #keys do
        local r, s = L[a], L[keys[j]]
        local apart = r.x + r.w <= s.x or s.x + s.w <= r.x or -r.y + r.h <= -s.y or -s.y + s.h <= -r.y
        assert(apart, a .. " and " .. keys[j] .. " meet")
    end
end

-- Built: each card where the layout says, every control once
ns.Shell.Open("setup")
assert(pg.built, "the Setup tab builds")
local function Texts()
    local count = {}
    for _, f in ipairs(created) do
        local t = rawget(f, "text")
        if type(t) == "string" and t ~= "" then count[t] = (count[t] or 0) + 1 end
    end
    return count
end
local count = Texts()
local TITLES = { helper = "WoW Helper", range = "Faintest feel", timing = "Timing", base = "Resting light",
    triggers = "Triggers", camera = "Camera", fishing = "Fishing", nodes = "Nodes", bags = "Windows" }
for key, title in pairs(TITLES) do
    local card
    for _, f in ipairs(created) do if rawget(f, "text") == title and f.parent and f.parent.points then card = f.parent; break end end
    assert(card, title .. ": built")
    local p, r = card.points[1], L[key]
    assert(p and p[4] == r.x and p[5] == r.y, title .. ": at its layout spot")
    assert(card.width == r.w and card.height == r.h, title .. ": its layout size")
end
for _, label in ipairs({ "Link", "HD", "Without gamepad mode", "Open", "Left", "Right", "Low battery", "Learned ›",
    "Brightness", "Resting", "Autorun turns too", "Low camera", "Lazy one hand", "R2 casts", "L2 lure", "Cast ring", "Mining",
    "Name the arrows", "Ores", "Bag grid", "Flight list", "Quest note" }) do
    assert(count[label] == 1, label .. ": once on Setup (" .. tostring(count[label]) .. ")")
end
assert(count["Herbs"] == 2, "Herbs: Fishing's R2 switch and the Nodes popup's button (" .. tostring(count["Herbs"]) .. ")")
for _, gone in ipairs({ "Flight card", "Catch card", "Meal card", "Loot rolls", "Party chat", "Cards" }) do
    assert(count[gone] == nil, gone .. ": not on Setup (the Cards tab's)")
end
-- Nodes: Ores and Herbs popups, a row a kind; the herbs' old choice carried over, each herb its own
local NS = ns.NodeSense
local char = ns.Shared.CharDB()
char.nodeKinds = { [32] = "track", [1] = "mute", [6] = "track" }   -- (as 0.94.0 saved them)
eq = function(a, b, label) assert(a == b, label .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")") end
eq(NS.Mode(NS.HerbKind(1)), "track", "carried over: every herb tracked as the herbs were")
eq(NS.HerbModes(), nil, "no herb of its own: no herb section, the herb slot as before")
eq(NS.PrefsFor(nil).mode[13], 1, "the herb slot keeps the herbs' choice")
pg.Refresh()
local ores = pg.NodePopup("ores")
eq(#ores.rows, 14, "Ores: a row a vein, then Treasure")
eq(ores.rows[14].kind, NS.TREASURE, "Treasure: its choice kept (the 0.93 card had it)")
ores.rows[14].buttons.mute.scripts.OnClick(ores.rows[14].buttons.mute)
eq(NS.Mode(NS.TREASURE), "mute", "Treasure muted")
eq(NS.PrefsFor(nil).mode[14], 2, "sent on the node row (slot 14)")
ores.rows[14].buttons.show.scripts.OnClick(ores.rows[14].buttons.show)
pg.OpenNodes("ores")
assert(ores:IsShown(), "Ores opens")
eq(pg.NodeSummary("ores"), "Track 1  ·  Mute 1", "the card's line: counts that fit")
ores.rows[1].buttons.show.scripts.OnClick(ores.rows[1].buttons.show)
eq(NS.Mode(1), "show", "Copper shown again")
local herbs = pg.NodePopup("herbs")
pg.OpenNodes("herbs")
assert(herbs:IsShown() and not ores:IsShown(), "Herbs opens, Ores closes")
eq(#herbs.rows, 28, "Herbs: a row a herb")
assert(herbs.rows[1].buttons.track.selected == true and not herbs.rows[1].buttons.mute.selected, "painted: the herbs' Track selected on each herb")
-- Peacebloom muted, alone
herbs.rows[1].buttons.mute.scripts.OnClick(herbs.rows[1].buttons.mute)
eq(NS.Mode(NS.HerbKind(1)), "mute", "Peacebloom muted")
eq(NS.Mode(NS.HerbKind(2)), "track", "Silverleaf still the herbs' track")
local hm = NS.HerbModes()
assert(hm and #hm == 28 and hm[1] == 2 and hm[2] == 1, "each herb's choice for WoW Helper")
eq(NS.PrefsFor(nil).herbs and NS.PrefsFor(nil).herbs[1], 2, "carried in the prefs")
-- Show over the herbs' track is a choice of its own
herbs.rows[3].buttons.show.scripts.OnClick(herbs.rows[3].buttons.show)
eq(NS.Mode(NS.HerbKind(3)), "show", "Earthroot shown, the herbs tracked")
-- All herbs: every herb at once, each one's own cleared
herbs.all.buttons.mute.scripts.OnClick(herbs.all.buttons.mute)
eq(NS.Mode(NS.HerbKind(1)), "mute", "all muted")
eq(NS.Mode(NS.HerbKind(3)), "mute", "Earthroot too")
eq(NS.HerbModes(), nil, "all the same again: no herb section")
eq(pg.NodeSummary("herbs"), "Mute 28", "the herbs' line")
herbs:Hide()
char.nodeKinds = nil

-- The flight card's switch: on the Cards tab, once
ns.Shell.Open("cards")
assert(ns.CardsPage.shown.flight, "the flight card: on the Cards tab")
count = Texts()
assert(count["Flight"] == 1, "Flight: once on the Cards tab (" .. tostring(count["Flight"]) .. ")")
io.write("PASS: setup tab: nine cards in three columns, none meet, every control once; the flight card on Cards" .. string.char(10))
