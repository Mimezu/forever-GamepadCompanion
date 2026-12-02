-- The Cards tab: built in the window; each card listed with its switch and Cinematic switch,
-- the switches write what each card reads, the look and the dungeon cards' choices kept,
-- Preview shows the samples and stops when the tab hides. (The harness: tests/Haptics.lua's.)
-- lua5.1 tests/CardsPage.lua <addon folder>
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
    "FishingJournal.lua", "FishingToast.lua", "Passage.lua", "MealFoods.lua", "MealCard.lua", "DungeonToasts.lua", "CardsPage.lua" }) do
    assert(loadfile(root .. "/" .. file))("GamepadCompanion", ns)
end
-- (the catch card's and the ore card's settings: their modules' own, stood in for)
local fishing, mining, flight = {}, {}, {}
ns.FishingLure = { Setting = function() return fishing end }
ns.MiningCard = { Enabled = function() return mining.card ~= false end, SetEnabled = function(on) mining.card = on == true end }
ns.FlightCard = { Enabled = function() return flight.on ~= false end, SetEnabled = function(on) flight.on = on == true end }
for _, f in ipairs(created) do
    if f.events and f.events.ADDON_LOADED and f.scripts.OnEvent then f.scripts.OnEvent(f, "ADDON_LOADED", "GamepadCompanion") end
end
local pg, T, D = ns.CardsPage, ns.FishingToast, ns.DungeonToasts
local char = ns.Shared.CharDB()

ns.Shell.Open("cards")
assert(pg.built, "the Cards tab builds")
local keys = {}
for _, c in ipairs(pg.Cards()) do keys[#keys + 1] = c.key end
assert(table.concat(keys, ",") == "catch,ore,meal,campfire,bedroll,flight,loot,chat", "the eight cards: " .. table.concat(keys, ","))
for _, k in ipairs(keys) do
    assert(pg.shown[k] and pg.shown[k]:GetChecked(), k .. ": shown by default")
    assert(pg.cine[k] and pg.cine[k]:GetChecked(), k .. ": kept in Cinematic by default")
end
-- Unset, as they always were: nothing written by opening the tab
assert(char.cards == nil, "opening the tab writes nothing")
assert(T.Scale() == 1 and T.Solid() == 1 and T.Stay() == 1, "the look: as it was")

-- The switches write what each card reads
local function click(check) check:SetChecked(not check:GetChecked()); check.scripts.OnClick(check) end
click(pg.shown.catch); assert(fishing.toast == false, "catch off")
click(pg.shown.ore); assert(mining.card == false, "ore off")
local MD = ns.MealCard
click(pg.shown.campfire)
assert(char.campfireCard == false and MD.Enabled("meal") and MD.Enabled("bag"), "campfire off alone")
click(pg.shown.bedroll)
assert(char.bedrollCard == false and MD.Enabled("meal") and not MD.Enabled("fire"), "bedroll off alone")
click(pg.shown.meal); assert(char.mealCard == false, "meal off")
click(pg.shown.flight); assert(flight.on == false, "flight off")
click(pg.shown.loot); assert(char.lootCard == false, "loot off")
click(pg.shown.chat); assert(char.chatCard == false, "chat off")
ns.Shell.Open("cards")
assert(not pg.cine.loot:IsEnabled(), "a card off: its Cinematic switch dimmed")
for _, k in ipairs(keys) do click(pg.shown[k]) end
assert(fishing.toast == true and mining.card == true and char.mealCard == true and flight.on == true and char.lootCard and char.chatCard, "all on again")
assert(char.campfireCard == true and char.bedrollCard == true, "campfire and bedroll on again")
-- (unset, campfire and bedroll take the meal card's switch, as before the split)
char.campfireCard, char.bedrollCard, char.mealCard = nil, nil, false
assert(not MD.Enabled("fire") and not MD.Enabled("bag"), "a meal card turned off before: campfire and bedroll stay off")
char.mealCard = nil
assert(MD.Enabled("fire") and MD.Enabled("bag") and MD.Enabled("meal"), "on by default")
char.bedrollCard = false
assert(MD.Wait("bag", "bag@2", 0, 60) == nil, "Bedroll off: no minute on the line")
assert(MD.Wait("fire", "fire@2", 0, 60) ~= nil, "Campfire still on: its wait shows")
MD.EndWait()
char.bedrollCard = nil
-- The flight line: Paper and Cinematic, as the slips
local P = ns.Passage
assert(P.Look("flight") == 1 and P.Look("meal") == 1, "the lines: solid by default")
assert(P.Look("pad") == 1, "the pad line: never a card")
T.Look(true).paper = 0.6
assert(math.abs(P.Look("flight") - 0.6) < 1e-9 and math.abs(P.Look("meal") - 0.6) < 1e-9 and P.Look("pad") == 1,
    "Paper: the flight line and the meal's wait, never the pad line")
T.SetInCinematic("bedroll", false)
FrameGambitDB = { profile = "C", cinematic = { profileName = "C" } }
assert(P.Look("meal") > 0, "Cinematic: the meal's wait kept while the meal is")
MD.Wait("bag", "bag@1", 0, 60)
assert(P.Look("meal") == 0, "Cinematic: the bedroll's minute out of it when Bedroll is")
MD.EndWait()
FrameGambitDB = nil
T.SetInCinematic("bedroll", true)
FrameGambitDB = { profile = "C", cinematic = { profileName = "C" } }
click(pg.cine.flight)
assert(P.Look("flight") == 0, "kept out of Cinematic: the flight line unseen there")
click(pg.cine.flight)
FrameGambitDB = nil
T.Look(true).paper = nil
click(pg.cine.meal)
assert(char.cards.cine.meal == false and not T.InCinematic("meal"), "meal kept out of Cinematic")
click(pg.cine.meal)
assert(char.cards.cine.meal == nil and T.InCinematic("meal"), "meal kept in Cinematic again")
-- Channels and own lines
click(pg.channels.say); assert(D.Channel("say") == true, "say on")
click(pg.mine); assert(D.ChatMine() == false, "own lines off")

-- Preview: the samples, then gone when the tab hides
assert(pg.Preview() == true and pg.Previewing(), "preview on")
assert(#D.lines == 2, "preview: the chat sample")
assert(D.LootPhase() ~= nil, "preview: the loot sample")
assert(_G.GamepadCompanionPassageFlight and _G.GamepadCompanionPassageFlight.shown, "preview: the flight line's sample")
assert(_G.GamepadCompanionPassageFlight:GetFrameStrata() == "DIALOG", "preview: the flight line over the window")
local lootCard = _G.GamepadCompanionLootCard
assert(lootCard:GetFrameStrata() == "DIALOG", "preview: the samples over the window (HIGH)")
local why = ns.FishingToast.Why()
assert(why[1]:find("size 100%%") and why[1]:find("paper 100%%"), "why: the look " .. why[1])
local found = false
for _, line in ipairs(why) do if line:find("^loot: shown") then found = true end end
assert(found, "why: the loot card shown")
pg.Preview(false)
assert(not pg.Previewing(), "preview off")
assert(lootCard:GetFrameStrata() == "MEDIUM", "preview off: the samples back on their own layer")
assert(_G.GamepadCompanionPassageFlight:GetFrameStrata() ~= "DIALOG", "preview off: the flight line back on its own layer")
pg.Preview(true)
ns.Shell.AddPage({ key = "other", name = "Other", order = 8, build = function() end })
ns.Shell.Open("other")
assert(not pg.Previewing(), "leaving the tab stops the preview")
io.write("PASS: cards tab: eight cards (meal, campfire, bedroll apart), switches, Cinematic, channels, the lines, preview" .. string.char(10))
