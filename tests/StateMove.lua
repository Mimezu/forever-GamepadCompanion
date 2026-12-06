-- History out of profiles (Profiles.lua P.MoveState, GamepadCompanionStateDB per character): once
-- per character, the history the Controls profile in use holds moves to the character's own
-- store, only for the character whose profile it is (named after it; named after nobody: the
-- first to log in), and leaves the profile. Profiles off: the character's own file's. The
-- modules read and write the new store.
-- lua5.1 tests/StateMove.lua <addon folder>
local root = arg and arg[1] or "."
local failures, checks = 0, 0
local function check(ok, label)
    checks = checks + 1
    if not ok then failures = failures + 1; io.write("FAIL: " .. label .. "\n") end
end
local function eq(a, b, label) check(a == b, label .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")") end

-- Frames ------------------------------------------------------------------------
local created, methods = {}, {}
local function new(kind, name, parent)
    local f = setmetatable({ kind = kind, name = name, parent = parent, scripts = {}, shown = true, points = {},
        attributes = {}, events = {} }, { __index = function(_, key)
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
function methods:CreateFontString() return new("FontString", nil, self) end
function methods:CreateTexture() return new("Texture", nil, self) end
function methods:IsShown() return self.shown end
function methods:Show() self.shown = true end
function methods:Hide() self.shown = false end
function methods:SetAttribute(key, value) self.attributes[key] = value end
function methods:GetAttribute(key) return self.attributes[key] end
function methods:GetName() return self.name end
function methods:RegisterEvent(e) self.events[e] = true end
function methods:RegisterUnitEvent(e) self.events[e] = true end
function methods:GetWidth() return 0 end
function methods:GetHeight() return 0 end
function CreateFrame(kind, name, parent) return new(kind, name, parent) end
UIParent = new("Frame", "UIParent")
UISpecialFrames, SlashCmdList = {}, {}

-- Game -------------------------------------------------------------------------
local combat = false
local cvars = { GamePadEmulateCtrl = "none" }
InCombatLockdown = function() return combat end
GetTime = function() return 100 end
GetCVar = function(n) return cvars[n] end
SetCVar = function(n, v) cvars[n] = tostring(v) end
C_CVar = { GetCVar = GetCVar, SetCVar = SetCVar }
function print() end
function wipe(t) for k in pairs(t) do t[k] = nil end; return t end
function hooksecurefunc() end
local timers = {}
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end, NewTicker = function() return { Cancel = function() end } end }
local function RunTimers() local list = timers; timers = {}; for _, fn in ipairs(list) do pcall(fn) end end
function SecureHandlerWrapScript() end
function SetOverrideBinding() end
function SetOverrideBindingClick() end
function ClearOverrideBindings() end
function GetBindingAction() return "" end
function GetBindingKey() end
C_KeyBindings = { GetBindingByKey = function() end }
C_GamePad = { GetActiveDeviceID = function() return 1 end, ButtonBindingToIndex = function() return 0 end,
    GetDeviceMappedState = function() return { labelStyle = "Shapes", sticks = {}, buttons = {} } end,
    GetDeviceRawState = function() return { vendorID = 1356, productID = 3302 } end,
    GetConfig = function() end, SetConfig = function() end, DeleteConfig = function() end, ApplyConfigs = function() end }
InputUtil = { IsGamepadUIEnabled = function() return true end }
GamepadMode = { FrameControlsManager = { isUIFocused = false } }
GamepadSharedUtility = { InputBindingManager = { IsOnlyCoreBindingSetActive = function() return true end } }
GetMacroInfo = function() end
GetNumMacros = function() return 0, 0 end
GetMacroIndexByName = function() return 0 end
GetRealmName = function() return "Noir" end
time = function() return 1000000 end


local function History(tag)
    return { navLog = { tag .. " nav" }, flightLast = { Here = tag }, flightProbe = { tag .. " probe" },
        flightNow = { from = tag }, fishJournal = { outings = {}, outing = { n = 4, start = 1, last = 2 } },
        gatherJournal = { trips = {}, trip = { veins = 5, start = 1, last = 2 } }, fishingWeapons = { [16] = 111 },
        chatChannels = { guild = false }, padZoom = { GamePadCameraYawSpeed = "1.5" }, nodeKinds = { [3] = "track" } }
end
local function Controls(tag, keys)
    local char = History(tag)
    char.version = 1
    char.keys = keys or { PADSOCIAL = { base = "text:/wave" } }
    char.fishing = { r2 = true }
    return { char = char, bars = { version = 2 } }
end
local function Account()
    GamepadCompanionHapticsDB = { version = 8, profiles = { version = 1, before = { feel = {}, bars = {} },
        controls = { Alberich = Controls("alb"), Main = Controls("main"), ["Alberich 2"] = Controls("alb2") },
        feel = { Calm = { events = {}, vibration = {} } },
        use = { ["Alberich-Noir"] = { controls = "Alberich", feel = "Calm" }, ["Mime-Noir"] = { controls = "Alberich", feel = "Calm" } },
        startControls = {}, startFeel = {}, beforeChar = {}, kept = {} }, learned = {}, ui = {},
        characters = { ["Alberich-Noir"] = { n = 1, class = "PALADIN" }, ["Mime-Noir"] = { n = 2, class = "WARRIOR" } } }
end

local ns
local function Login(name, class, state, charDB)
    for i = #created, 1, -1 do created[i] = nil end
    UnitName = function() return name end
    UnitClass = function() return class, class end
    UnitGUID = function() return nil end
    GamepadCompanionDB = nil
    GamepadCompanionCharDB = charDB or { profiled = 1 }
    GamepadCompanionStateDB = state
    ns = {}
    for _, file in ipairs({ "Profiles.lua", "ClassLayer.lua", "Shared.lua" }) do
        assert(loadfile(root .. "/" .. file))("GamepadCompanion", ns)
    end
    for _, f in ipairs(created) do
        if f.events.ADDON_LOADED and f.scripts.OnEvent then f.scripts.OnEvent(f, "ADDON_LOADED", "GamepadCompanion") end
    end
    return ns.Profiles
end
local function Logout(P) P.Release(); return GamepadCompanionStateDB end

-- 1. a profile named after another character: not mine to take -------------------------------
Account()
local P = Login("Mime", "WARRIOR", nil)
local p = P.DB()
eq(GamepadCompanionStateDB.version, 1, "Mime: the move decided")
eq(GamepadCompanionStateDB.navLog, nil, "Mime: Alberich's history not taken")
eq(p.controls.Alberich.char.navLog[1], "alb nav", "Mime: Alberich's history left in his profile")
local mime = Logout(P)

-- 2. the character it's named after: all of it moves, the profile keeps its settings -------------
P = Login("Alberich", "PALADIN", nil)
p = P.DB()
local st = GamepadCompanionStateDB
for _, k in ipairs(P.HISTORY) do
    check(st[k] ~= nil, "Alberich: " .. k .. " moved")
end
eq(st.navLog[1], "alb nav", "Alberich: his nav log")
eq(st.gatherJournal.trip.veins, 5, "Alberich: the mining trip")
eq(st.fishJournal.outing.n, 4, "Alberich: the fishing outing")
eq(st.padZoom.GamePadCameraYawSpeed, "1.5", "Alberich: the saved CVars")
eq(st.nodeKinds[3], "track", "Alberich: node kinds")
local alberich = Logout(P)
local c = p.controls.Alberich.char
for _, k in ipairs(P.HISTORY) do eq(c[k], nil, "the profile lets go of " .. k) end
eq(c.fishing.r2, true, "the profile keeps its fishing settings")
eq(c.keys.PADSOCIAL.base, "text:/wave", "the profile keeps its keys")

-- 3. once per character: a later login moves nothing more -----------------------------------------
p.controls.Alberich.char.navLog = { "later" }
P = Login("Alberich", "PALADIN", alberich)
eq(GamepadCompanionStateDB.navLog[1], "alb nav", "once: the store kept")
eq(P.DB().controls.Alberich.char.navLog[1], "later", "once: nothing taken again")
Logout(P)

-- 4. named after nobody: the first to log in; "Name 2": that character's ------------------------
Account()
p = GamepadCompanionHapticsDB.profiles
p.use["Mime-Noir"].controls = "Main"
P = Login("Mime", "WARRIOR", nil)
eq(GamepadCompanionStateDB.navLog[1], "main nav", "Main (nobody's name): Mime, first in, takes it")
eq(P.DB().controls.Main.char.navLog, nil, "Main: let go")
Logout(P)
Account()
p = GamepadCompanionHapticsDB.profiles
p.use["Alberich-Noir"].controls = "Alberich 2"
p.use["Mime-Noir"].controls = "Alberich 2"
P = Login("Mime", "WARRIOR", nil)
eq(GamepadCompanionStateDB.navLog, nil, "Alberich 2: not Mime's")
Logout(P)
P = Login("Alberich", "PALADIN", nil)
eq(GamepadCompanionStateDB.navLog[1], "alb2 nav", "Alberich 2: Alberich's")
Logout(P)

-- 5. profiles off this session: the character's own file -----------------------------------------
Account()
P = Login(nil, "PALADIN", nil, { version = 1, navLog = { "own" }, keys = {} })
eq(GamepadCompanionStateDB.navLog[1], "own", "profiles off: the file's history moved")
eq(GamepadCompanionCharDB.navLog, nil, "profiles off: gone from the file")
P = Login(nil, "PALADIN", nil, { profiled = 1 })
check(GamepadCompanionStateDB == nil or GamepadCompanionStateDB.version == nil, "profiles off, nothing to read: decided next time")

-- 6. the modules read and write the new store ----------------------------------------------------
Account()
P = Login("Alberich", "PALADIN", nil)
local Sh = ns.Shared
check(Sh.State() == GamepadCompanionStateDB, "Sh.State is the character's store")
local mods = { Shared = Sh, Mining = { Settings = function() return {} end }, FishingLure = { Setting = function() end } }
local frame = CreateFrame
-- (the logic only: no game wiring where the file can do without)
for _, file in ipairs({ "FlightList.lua", "FlightCard.lua", "FishingJournal.lua", "MiningCard.lua", "NodeSense.lua",
    "DungeonToasts.lua", "BagGrid.lua" }) do
    CreateFrame = (file == "MiningCard.lua" or file == "DungeonToasts.lua" or file == "BagGrid.lua") and frame or nil
    local ok, err = pcall(function() assert(loadfile(root .. "/" .. file))("GamepadCompanion", mods) end)
    check(ok, file .. " loads (" .. tostring(err) .. ")")
end
CreateFrame = frame
st = GamepadCompanionStateDB
local live = GamepadCompanionCharDB
eq(mods.FlightList.LastFrom("Here"), "alb", "FlightList reads the moved last flight")
mods.FlightList.Remember("There", "Far")
eq(st.flightLast.There, "Far", "FlightList writes the store")
eq(live.flightLast, nil, "FlightList: nothing in the profile")
check(mods.FishingJournal.DB() == st.fishJournal, "FishingJournal: the store's record")
eq(mods.FishingJournal.DB().outing.n, 4, "FishingJournal: the moved outing")
check(mods.MiningCard.DB() == st.gatherJournal, "MiningCard: the store's ledger")
eq(mods.NodeSense.Mode(3), "track", "NodeSense reads the moved kinds")
mods.NodeSense.SetMode(4, "mute")
eq(st.nodeKinds[4], "mute", "NodeSense writes the store")
eq(mods.DungeonToasts.Channel("guild"), false, "DungeonToasts reads the moved channels")
mods.DungeonToasts.SetChannel("party", false)
eq(st.chatChannels.party, false, "DungeonToasts writes the store")
eq(live.chatChannels, nil, "DungeonToasts: nothing in the profile")
check(mods.BagGrid.Log() == st.navLog and st.navLog[1] == "alb nav", "BagGrid: the moved nav log")
-- (a Controls switch keeps the character's store)
P.DB().controls.Other = { char = { version = 1 }, bars = {} }
P.Switch("controls", "Other")
check(Sh.State() == st, "after a switch: the same store")
eq(mods.FlightList.LastFrom("There"), "Far", "after a switch: the history stays")

if failures > 0 then io.write(failures, " failures\n"); os.exit(1) end
io.write("StateMove: ", checks, " checks, 0 failures\n")
