-- Addons: shortcuts to our own addons' main windows (MimezuAddons.lua, shared with Halo), as
-- actions ("window:addon_<key>", TouchModel.lua) and Choose's Addons category (Picker.lua).
-- lua5.1 tests/Addons.lua <addon folder>
local root = arg[1] or "."
local failures, checks = 0, 0
local function check(ok, label)
    checks = checks + 1
    if not ok then failures = failures + 1; io.write("FAIL: " .. label .. "\n") end
end
local function eq(a, b, label) check(a == b, label .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")") end

local function read(path)
    local f = io.open(path, "rb")
    if not f then return nil end
    local s = f:read("*a"); f:close()
    return (s:gsub("\r\n", "\n"))
end

-- the game: a few addons loaded, their .toc, their commands
local loaded = { CompanionJournal = true, Halo = true, GamepadCompanion = true, FrameGambit = true }
local meta = {
    CompanionJournal = { Title = "Companion Journal", IconTexture = "Interface\\Icons\\INV_Misc_Book_11" },
    Halo = { Title = "Halo", IconTexture = "Interface\\Icons\\Spell_Holy_Aspiration" },
    GamepadCompanion = { Title = "Gamepad Companion", IconAtlas = "gamepad-radial-icon-gamemenu" },
    FrameGambit = { Title = "|cff8fc6ffFrame|r Gambit", IconTexture = "Interface\\AddOns\\FrameGambit\\Assets\\FrameGambitIcon" },
    BindCards = { Title = "BindCards", IconTexture = "Interface\\AddOns\\BindCards\\Assets\\BindCardsIcon" },
}
C_AddOns = {
    IsAddOnLoaded = function(name) return loaded[name] == true end,
    GetAddOnMetadata = function(name, field) return meta[name] and meta[name][field] end,
}
local ran = {}
SlashCmdList = {
    COMPANIONJOURNAL = function(msg) ran[#ran + 1] = "cj:" .. msg end,
    HALO = function(msg) ran[#ran + 1] = "halo:" .. msg end,
}

-- the library
assert(loadfile(root .. "/MimezuAddons.lua"))()
local lib = MimezuAddons
check(type(lib) == "table" and lib.version == 1, "the library loads as MimezuAddons")
local first = lib
assert(loadfile(root .. "/MimezuAddons.lua"))()
check(MimezuAddons == first, "a second copy of the same version keeps the first")
local mine = read(root .. "/MimezuAddons.lua")
local theirs = read(root .. "/../Halo/MimezuAddons.lua")
if theirs then check(theirs == mine, "Halo's copy is the same file") end

local seen = {}
for _, e in ipairs(lib.LIST) do
    check(not seen[e.key], e.key .. ": one entry")
    seen[e.key] = true
    check(type(e.addon) == "string" and type(e.slash) == "string", e.key .. ": an addon and its command")
end
eq(lib.Label(lib.Get("journal")), "Companion Journal", "the name from the .toc")
eq(lib.Label(lib.Get("myjournal")), "My journal", "an entry's own name")
eq(lib.Label(lib.Get("framegambit")), "Frame Gambit", "colours left out")
eq(lib.Icon(lib.Get("halo")), "Interface\\Icons\\Spell_Holy_Aspiration", "the icon from the .toc")
eq(lib.Atlas(lib.Get("companion")), nil, "an entry with its own texture: no atlas")
check(lib.Icon(lib.Get("companion")):find("^Interface\\Icons\\") ~= nil, "a texture for a ring slice")
local names = {}
for _, e in ipairs(lib.Available()) do names[#names + 1] = e.key end
eq(table.concat(names, ","), "journal,myjournal,companion,halo,framegambit", "only loaded addons, in order")
eq(lib.Macro("halo"), '/run MimezuAddons.Open("halo")', "a pick is a macro")
check(lib.Open("halo"), "Halo opens")
check(lib.Open("myjournal"), "My journal opens")
eq(table.concat(ran, ","), "halo:,cj:me", "as typed: /halo, /cj me")
check(not lib.Open("bindcards"), "an addon without its command: nothing")
check(not lib.Open("nope"), "an unknown key: nothing")

-- the actions
local tns = {}
assert(loadfile(root .. "/TouchModel.lua"))("GamepadCompanion", tns)
local T = tns.TouchModel
eq(#T.ADDONS, #lib.LIST, "one action per addon")
local w = T.WINDOW_BY_KEY.addon_halo
eq(w and w.label, "Halo", "Halo is a window action")
eq(T.MacroText("window:addon_halo", { button = function() return false end }), '/run MimezuAddons.Open("halo")', "its macro")

-- Choose: Addons, the loaded ones
local ns2 = { OptionsSkin = {}, TouchModel = T, Shared = { HaloRings = function() return {} end },
    Touch = { ActionLook = function(action) local x = T.WINDOW_BY_KEY[action:match("^window:(.+)$")]; return x and x.label, x and x.icon end } }
assert(loadfile(root .. "/Picker.lua"))("GamepadCompanion", ns2)
local cats = ns2.Picker.Categories({ accepts = { window = true } })
local by = {}
for _, c in ipairs(cats) do by[c.key] = c end
check(by.addons ~= nil, "an Addons category")
eq(by.addons and #by.addons.list, 5, "the loaded ones")
eq(by.addons and by.addons.list[1].action, "window:addon_journal", "Companion Journal first")
loaded = {}
cats = ns2.Picker.Categories({ accepts = { window = true } })
by = {}
for _, c in ipairs(cats) do by[c.key] = c end
check(by.addons == nil, "none loaded: no category")

io.write(("%d checks, %d failures\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
