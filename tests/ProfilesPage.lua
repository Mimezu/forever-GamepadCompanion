-- The Profiles page (ProfilesPage.lua): it builds; "Used by" names the right characters; the
-- shared badge only when shared; Make my own copies and switches; Delete only for a profile no
-- character uses; Restore as copy makes a new profile; a class's start row sets startControls;
-- the footer chips open the page on their kind; B closes a row's actions.
-- lua5.1 tests/ProfilesPage.lua <addon folder>
local root = arg and arg[1] or "."
local failures, checks = 0, 0
local function check(ok, label)
    checks = checks + 1
    if not ok then failures = failures + 1; io.write("FAIL: " .. label .. "\n") end
end
local function eq(a, b, label) check(a == b, label .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")") end

-- Frames (as tests/Window.lua) ---------------------------------------------------
local created, methods = {}, {}
local function new(kind, name, parent)
    local f = setmetatable({ kind = kind, name = name, parent = parent, scripts = {}, shown = true, points = {},
        attributes = {}, enabled = true, events = {} }, { __index = function(_, key)
        if methods[key] then return methods[key] end
        if type(key) == "string" and key:match("^%u") then return function() end end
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
function methods:GetParent() return self.parent end
function methods:IsEnabled() return self.enabled end
function methods:SetEnabled(v)
    local was = self.enabled; self.enabled = v and true or false
    if was ~= self.enabled and self.scripts[self.enabled and "OnEnable" or "OnDisable"] then
        self.scripts[self.enabled and "OnEnable" or "OnDisable"](self)
    end
end
function methods:IsObjectType(t) return self.kind == t end
function methods:IsMouseEnabled() return true end
function methods:IsProtected() return false end
function methods:GetAttribute(key) return self.attributes[key] end
function methods:SetAttribute(key, value) self.attributes[key] = value end
function methods:GetAlpha() return 1 end
function methods:RegisterEvent(e) self.events[e] = true end
function methods:SetTextColor(r, g, b) self.color = { r, g, b } end
function methods:GetChildren()
    local list = {}
    for _, f in ipairs(created) do if f.parent == self and f.kind ~= "Texture" and f.kind ~= "FontString" then list[#list + 1] = f end end
    return unpack(list)
end
function methods:Click() if self.scripts.OnClick then self.scripts.OnClick(self) end end
function CreateFrame(kind, name, parent) return new(kind, name, parent) end
UIParent = new("Frame", "UIParent")
function UIParent:GetWidth() return 1920 end
function UIParent:GetHeight() return 1080 end
UISpecialFrames, SlashCmdList = {}, {}
GameTooltip = new("Frame", "GameTooltip")
GamepadCompanionAPI = {}

-- Game -------------------------------------------------------------------------
local combat = false
InCombatLockdown = function() return combat end
GetTime = function() return 100 end
function print() end
local clock = 1000000
time = function() return clock end
UnitName = function() return "Mime" end
GetRealmName = function() return "Noir" end
UnitClass = function() return "Warrior", "WARRIOR" end
UnitGUID = function() return "Player-1-M" end
RAID_CLASS_COLORS = { WARRIOR = { r = 0.78, g = 0.61, b = 0.43, colorStr = "ffc79c6e" },
    PRIEST = { r = 1, g = 1, b = 1, colorStr = "ffffffff" } }
LOCALIZED_CLASS_NAMES_MALE = { WARRIOR = "Warrior", PRIEST = "Priest", MAGE = "Mage" }
C_Texture = { GetAtlasInfo = function() return { file = 1, width = 43, height = 60, leftTexCoord = 0, rightTexCoord = 1, topTexCoord = 0, bottomTexCoord = 1 } end }

-- The account: Mime (Warrior) and Alberich share Controls "Main"; Mime's Feel "Mime" is its own;
-- Priestly uses "Holy" / "Calm"; "Spare" is unused
local function Controls() return { char = { version = 1 }, bars = {} } end
GamepadCompanionHapticsDB = { version = 8, profiles = { version = 1, before = { feel = {}, bars = {} },
    controls = { Main = Controls(), Holy = Controls(), Spare = Controls() },
    feel = { Mime = { events = {} }, Calm = { events = {} } },
    use = { ["Mime-Noir"] = { controls = "Main", feel = "Mime", guid = "Player-1-M" },
        ["Alberich-Noir"] = { controls = "Main", feel = "Calm" },
        ["Priestly-Noir"] = { controls = "Holy", feel = "Calm" } },
    startControls = { PRIEST = "Holy" }, startFeel = {}, beforeChar = {}, kept = {} }, learned = {}, ui = {},
    characters = { ["Alberich-Noir"] = { n = 1, class = "WARRIOR" }, ["Priestly-Noir"] = { n = 2, class = "PRIEST" } } }
GamepadCompanionDB = nil
GamepadCompanionCharDB = { profiled = 1 }

local ns = {}
for _, file in ipairs({ "Profiles.lua", "ClassLayer.lua", "OptionsSkin.lua", "Window.lua", "Focus.lua", "HapticsUI.lua",
    "ProfileMenu.lua", "ProfilesPage.lua" }) do
    assert(loadfile(root .. "/" .. file))("GamepadCompanion", ns)
end
local P, pg, Shell = ns.Profiles, ns.ProfilesPage, ns.Shell
P.reload = function() end
assert(P.Load("Mime", "Noir", "WARRIOR", "Player-1-M"), "Mime loads")
local db = P.DB()

-- Builds; the chips open it on their kind ---------------------------------------
Shell.Open()
local window, tabs, built = ns.ShellWindow()
check(tabs.profiles ~= nil, "a Profiles side tab")
local chips = ns.ProfileMenu.chips
eq(#chips, 2, "two chips")
local feelChip, controlsChip = chips[1], chips[2]
eq(controlsChip.label.text, "Controls: Main", "Controls chip: status")
eq(feelChip.label.text, "Feel: Mime", "Feel chip: status")
feelChip.scripts.OnClick(feelChip)
eq(Shell.Current(), "profiles", "a chip opens the Profiles page")
check(built.profiles ~= nil and pg.built, "the page builds")
eq(pg.kind, "feel", "Feel chip: on Feel")
check(not _G.GamepadCompanionBetaFeels or not GamepadCompanionBetaFeels:IsShown(), "no popup grid from a chip")
controlsChip.scripts.OnClick(controlsChip)
eq(pg.kind, "controls", "Controls chip: on Controls")
check(pg.who.text:find("Mime", 1, true) and pg.who.text:find("Warrior", 1, true), "this character: name and class")
check(pg.who.text:find("ffc79c6e", 1, true) ~= nil, "the name in its class colour")
eq(pg.rows.controls.plate.label.text, "Main", "Controls plate: Main")
eq(pg.rows.feel.plate.label.text, "Mime", "Feel plate: Mime")
io.write("PASS: page builds; chips show status and open it on their kind\n")

-- Used by ------------------------------------------------------------------------
local function Row(name)
    for _, r in ipairs(pg.list) do if r:IsShown() and r.name == name then return r end end
end
local main, spare, holy = Row("Main"), Row("Spare"), Row("Holy")
check(main and spare and holy, "a row per Controls profile")
check(main.used.text:find("Mime", 1, true) and main.used.text:find("Alberich", 1, true) and not main.used.text:find("Priestly", 1, true),
    "Main: used by Mime and Alberich")
check(main.used.text:find("Mime", 1, true) < main.used.text:find("Alberich", 1, true), "this character first")
check(holy.used.text:find("Priestly", 1, true) and not holy.used.text:find("Mime", 1, true), "Holy: used by Priestly")
eq(spare.used.text, "Unused", "Spare: Unused")
check(main.here:IsShown() and not spare.here:IsShown(), "In use here: on the current one only")
io.write("PASS: used by: the right characters, Unused, In use here\n")

-- Shared badge ------------------------------------------------------------------
check(pg.rows.controls.badge:IsShown() and pg.rows.controls.badge.text == "Shared with Alberich", "Controls shared with Alberich")
check(pg.rows.controls.own:IsShown(), "Make my own beside a shared profile")
check(pg.rows.controls.spells:IsShown() and pg.rows.controls.spells.text == "Spells: Warrior", "Controls: spells per class noted")
check(pg.rows.feel.spells == nil, "Feel: no spells note")
check(not pg.rows.feel.badge:IsShown() and not pg.rows.feel.own:IsShown(), "Feel (its own): no badge, no Make my own")
io.write("PASS: shared badge only when shared\n")

-- Actions: Delete only for a profile nobody uses; Reset on the current one only ----
main.scripts.OnClick(main)
eq(pg.selected, "Main", "a click selects")
check(main.actions.reset:IsShown() and not main.actions.delete:IsShown() and not main.actions.use:IsShown(),
    "current: Reset, no Delete, no Use here")
eq(main.actions.reset.label.text, "Start empty", "Controls' reset: Start empty")
check(main.actions.duplicate:IsShown() and main.actions.rename:IsShown() and main.actions.share:IsShown(), "Duplicate, Rename, Share")
holy.scripts.OnClick(holy)
check(not holy.actions.delete:IsShown() and holy.actions.use:IsShown() and not holy.actions.reset:IsShown(),
    "used elsewhere: Use here, no Delete, no Reset")
check(not main.actions.reset:IsShown(), "one row's actions at a time")
spare.scripts.OnClick(spare)
check(spare.actions.delete:IsShown(), "unused: Delete")
local red = spare.actions.delete.label.color
check(red and red[1] > 0.9 and red[2] < 0.6, "Delete in the danger colour")
-- B closes the actions
check(spare.gpcBack() == true and pg.selected == nil and not spare.actions.delete:IsShown(), "B: the actions close")
check(spare.gpcBack() == false, "B again: nothing to close (the window's)")
-- Delete: asks, then gone, a safety copy kept
spare.scripts.OnClick(spare)
spare.actions.delete.scripts.OnClick(spare.actions.delete)
local pop = GamepadCompanionBetaFeels
local yes
for _, t in ipairs(pop.tiles) do if t:IsShown() and t.label.text == "Delete" then yes = t end end
check(yes ~= nil, "Delete asks")
yes.scripts.OnClick(yes)
check(db.controls.Spare == nil and not Row("Spare"), "Spare deleted, its row gone")
check(not pg.Delete("controls", "Holy") and db.controls.Holy, "a profile in use is never deleted")
io.write("PASS: Delete only when unused (asks, red); Reset on the current one; B closes the actions\n")

-- Safety copies: Restore as copy ----------------------------------------------------
local kept = pg.keptRows[1]
check(kept:IsShown() and kept.text.text:find("Spare", 1, true) and kept.text.text:find("deleted", 1, true), "the deleted copy listed")
check(pg.keptEmpty and not pg.keptEmpty:IsShown(), "not empty")
kept.restore.scripts.OnClick(kept.restore)
check(db.controls.Spare ~= nil and pg.selected == "Spare" and Row("Spare"), "Restore as copy: a new profile, selected")
pg.kind = "feel"; pg.Refresh()
check(pg.keptRows[1]:IsShown() and pg.keptRows[1].text.text:find("Mime", 1, true) and pg.keptRows[1].text.text:find("daily", 1, true),
    "Feel: the daily copy from login")
local keptBefore = db.kept
db.kept = {}
pg.Refresh()
check(pg.keptEmpty:IsShown() and pg.keptEmpty.text == "None yet" and not pg.keptRows[1]:IsShown(), "no copies: None yet")
db.kept = keptBefore
pg.kind = "controls"; pg.Refresh()
io.write("PASS: safety copies: Restore as copy makes a new profile; None yet\n")

-- Make my own: a copy named after the character, in use -------------------------------
local made = pg.MakeOwn("controls")
eq(made, "Mime", "Make my own: named after the character")
eq(P.Current("controls"), "Mime", "switched to it")
check(db.controls.Mime ~= nil and db.controls.Main ~= nil, "a copy; Main kept")
eq(db.use["Alberich-Noir"].controls, "Main", "Alberich still on Main")
check(not pg.rows.controls.badge:IsShown() and not pg.rows.controls.own:IsShown(), "no longer shared")
eq(controlsChip.label.text, "Controls: Mime", "the chip follows")
check(Row("Main").used.text:find("Alberich", 1, true) and not Row("Main").used.text:find("Mime", 1, true), "Main: used by Alberich only")
io.write("PASS: Make my own copies and switches\n")

-- Use here, Duplicate, Rename, Import ------------------------------------------------
local mainRow = Row("Main")
mainRow.scripts.OnClick(mainRow)
mainRow.actions.use.scripts.OnClick(mainRow.actions.use)
eq(P.Current("controls"), "Main", "Use here switches")
local dup = pg.Duplicate("controls", "Main")
eq(dup, "Main copy", "Duplicate: a copy")
check(pg.Rename("controls", "Main copy", "Bank alt") and db.controls["Bank alt"] and pg.selected == "Bank alt", "Rename")
local text = P.Export("feel", "Calm")
local added = pg.Import(text)
check(added ~= nil and db.feel[added] and pg.kind == "feel", "Import: added, on its kind")
pg.kind = "controls"; pg.Refresh()
io.write("PASS: Use here, Duplicate, Rename, Import\n")

-- New characters start with: this class's row sets startControls ---------------------
local warrior, priest
for _, r in ipairs(pg.startRows) do
    if r.key == "WARRIOR" then warrior = r elseif r.key == "PRIEST" then priest = r end
end
check(warrior and priest, "rows: this class and a class with a start")
check(pg.startRows[1].key == "WARRIOR", "this class first")
eq(priest.controls.label.text, "Holy", "Priest starts with Holy")
check(warrior.controls.label.text:find("Empty", 1, true) ~= nil, "Warrior: Empty")
check(warrior.feel.label.text:find("Recommended", 1, true) ~= nil, "Warrior Feel: Recommended")
warrior.controls.scripts.OnClick(warrior.controls)
local pick
for _, t in ipairs(pop.tiles) do if t:IsShown() and t.label.text == "Main" then pick = t end end
check(pick ~= nil, "the start picker lists the profiles")
pick.scripts.OnClick(pick)
eq(db.startControls.WARRIOR, "Main", "picked: startControls set")
eq(warrior.controls.label.text, "Main", "the row shows it")
warrior.controls.scripts.OnClick(warrior.controls)
local none
for _, t in ipairs(pop.tiles) do if t:IsShown() and t.label.text == "Empty" then none = t end end
none.scripts.OnClick(none)
eq(db.startControls.WARRIOR, nil, "Empty: start cleared")
io.write("PASS: class start row sets startControls\n")

-- The picker on this character's row switches live ------------------------------------
local plate = pg.rows.feel.plate
plate.scripts.OnClick(plate)
local calm
for _, t in ipairs(pop.tiles) do if t:IsShown() and t.label.text == "Calm" then calm = t end end
calm.scripts.OnClick(calm)
eq(P.Current("feel"), "Calm", "the Feel picker switches")
check(pg.rows.feel.badge:IsShown() and pg.rows.feel.badge.text:find("Alberich", 1, true) and pg.rows.feel.badge.text:find("Priestly", 1, true),
    "now shared with Alberich and Priestly")
eq(feelChip.label.text, "Feel: Calm", "the Feel chip follows")
io.write("PASS: this character's pickers switch live\n")

-- The pad: B on a row's action closes the actions (Focus), the ring back on the row --------
do
    local F = ns.Focus
    local r = Row("Main")
    pg.kind = "controls"; pg.Refresh()
    r = Row("Main")
    F.state.active = true
    r.scripts.OnClick(r)
    local first = F.state.focus
    check(first ~= nil and first.parent == r and first:IsShown(), "A on a row: the ring on its first action")
    F.ACTIONS.PAD2()
    check(pg.selected == nil and window:IsShown(), "B: the actions close, the window stays")
    eq(F.state.focus, r, "the ring back on the row")
    F.ACTIONS.PAD2()
    check(not window:IsShown(), "B again: the window closes")
    F.state.active = false
end
io.write("PASS: pad: A opens a row's actions, B backs out\n")

if failures > 0 then
    io.write(string.format("%d of %d checks failed\n", failures, checks))
    os.exit(1)
end
io.write(string.format("PASS: ProfilesPage (%d checks)\n", checks))
