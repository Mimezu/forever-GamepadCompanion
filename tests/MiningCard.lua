-- The ore card: the ledger's trips (a rest or 30 minutes end one), veins counted once, prices
-- kept as mined, the words, and a loot window read only after a Mining cast.
-- lua5.1 tests/MiningCard.lua <addon folder>
local root = arg[1] or "."
local failures, checks = 0, 0
local function check(ok, label)
    checks = checks + 1
    if not ok then failures = failures + 1; io.write("FAIL: " .. label .. "\n") end
end
local function eq(a, b, label) check(a == b, label .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")") end

local function Obj()
    local o = {}
    return setmetatable(o, { __index = function(t, k)
        if k == "SetText" then return function(self, v) self.text = v end end
        if k == "SetAlpha" then return function(self, v) self.alpha = v end end
        if k == "Show" then return function(self) self.shown = true end end
        if k == "Hide" then return function(self) self.shown = false end end
        if k == "SetScript" then return function(self, name, f) local sc = rawget(self, "scripts") or {}; rawset(self, "scripts", sc); sc[name] = f end end
        if k == "GetStringWidth" or k == "GetUnboundedStringWidth" then return function(self) return #(self.text or "") * 6 end end
        if k:match("^Create") then return function() return Obj() end end
        return function() end
    end })
end
local frames = {}
CreateFrame = function() local f = Obj(); frames[#frames + 1] = f; return f end
UIParent = Obj()
local clock, epoch = 50, 1795000000
GetTime = function() return clock end
time = function() return epoch end
date = os.date
GetZoneText = function() return "Arathi Highlands" end
GetSubZoneText = function() return "Witherbark Village" end
local loot, source, resting = {}, "GameObject-0-1-2-3-1735-100", false
GetNumLootItems = function() return #loot end
GetLootSlotInfo = function(i) local l = loot[i]; return "icon" .. l[1], l[2], l[4] or 1, nil, l[3] end
GetLootSlotLink = function(i) return "|Hitem:" .. loot[i][1] .. "::::|h[" .. loot[i][2] .. "]|h" end
GetLootSourceInfo = function() return source end
IsFishingLoot = function() return false end
IsResting = function() return resting end
GetSpellInfo = function(id) return id == 99999 and "Mining" or "Fireball" end
local prices = { [2772] = 4500, [2836] = 300, [1705] = 30000 }
TenMinuteGoblin = { Prices = { Usual = function(id) return prices[id] end } }

local char = {}
local ns = { Shared = { CharDB = function() return char end, State = function() return char end }, Mining = { Settings = function()
    char.mining = char.mining or {}; return char.mining end } }
assert(loadfile(root .. "/FishingJournal.lua"))("GamepadCompanion", ns)
assert(loadfile(root .. "/FishingToast.lua"))("GamepadCompanion", ns)
local before = #frames
assert(loadfile(root .. "/MiningCard.lua"))("GamepadCompanion", ns)
local MC = ns.MiningCard
local events = frames[before + 1]
local function Fire(ev, ...) events.scripts.OnEvent(events, ev, ...) end

-- Money and sorts ------------------------------------------------------------------------------
eq(MC.Money(124000), "12g 40s", "gold and silver")
eq(MC.Money(120000), "12g", "even gold")
eq(MC.Money(4500), "45s", "silver")
eq(MC.Money(35), "35c", "copper")
eq(MC.Sort("Iron Ore") .. MC.Sort("Coarse Stone") .. MC.Sort("Moss Agate") .. MC.Sort("Elemental Earth"), "orestonegemgem", "sorts")

-- The ledger -------------------------------------------------------------------------------------
local db = {}
local function P(id) return prices[id] end
local iron = { id = 2772, name = "Iron Ore", icon = "i", q = 1, n = 3 }
local rec = MC.Record(db, { iron }, 1000, "g1", P)
eq(rec.newTrip, true, "the first vein starts a trip")
eq(rec.trip.veins, 1, "one vein")
eq(rec.value, 13500, "3 Iron Ore at 45s")
eq(rec.items[1].first, true, "new to the ledger")
rec = MC.Record(db, { { id = 2772, name = "Iron Ore", n = 2 }, { id = 1705, name = "Lesser Moonstone", q = 2, n = 1 } }, 1030, "g1", P)
eq(rec.trip.veins, 1, "the same vein mined again: still one")
eq(rec.trip.value, 13500 + 9000 + 30000, "the trip's worth adds up")
rec = MC.Record(db, { iron }, 1100, "g2", P)
eq(rec.trip.veins, 2, "another vein")
eq(rec.newTrip, false, "the same trip")
-- prices move: the trip keeps what it was worth when mined
prices[2772] = 99999
eq(db.trip.value, 13500 + 9000 + 30000 + 13500, "worth kept as mined")
prices[2772] = 4500
-- a rest ends it
MC.Rest(db)
rec = MC.Record(db, { iron }, 1200, "g3", P)
eq(rec.newTrip, true, "after a rest: a new trip")
eq(#db.trips, 1, "the old trip kept")
eq(db.trips[1].veins, 2, "with its veins")
eq(db.trips[1].items, 9, "and its items")
-- 30 minutes away ends it too
rec = MC.Record(db, { iron }, 1200 + MC.TRIP_GAP + 1, "g4", P)
eq(rec.newTrip, true, "half an hour without a vein: a new trip")
-- no price known: worth nothing, no worth line
local db2 = {}
rec = MC.Record(db2, { { id = 5, name = "Odd Ore", n = 1 } }, 10, nil, function() return nil end)
eq(rec.value, 0, "no price: nothing")
eq(MC.Worth(rec.trip, 10), nil, "and no worth line")

-- The words --------------------------------------------------------------------------------------
db = {}
rec = MC.Record(db, { iron }, 1000, "a", P)
local w = MC.Words(rec, db.kinds, "Witherbark Village", 1000)
eq(w.kicker, "FIRST OF ITS KIND", "a first")
eq(w.title, "3 Iron Ore", "the haul's title")
eq(w.line1, "New to your journal", "a first's line")
eq(w.line2, "1 vein  \194\183  3 ore", "the trip")
eq(w.line3, "About 1g 35s", "the worth (3 x 45s)")
rec = MC.Record(db, { iron, { id = 2836, name = "Coarse Stone", n = 2 } }, 1100, "b", P)
w = MC.Words(rec, db.kinds, "Witherbark Village", 1100)
eq(w.kicker, "FIRST OF ITS KIND", "Coarse Stone is new")
eq(w.line1, "And 2 Coarse Stone", "what else came out")
rec = MC.Record(db, { iron, { id = 2836, name = "Coarse Stone", n = 1 } }, 1200, "c", P)
w = MC.Words(rec, db.kinds, "Witherbark Village", 1200)
eq(w.kicker, "WITHERBARK VILLAGE", "a plain vein: the place")
eq(w.line2, "3 veins  \194\183  9 ore  \194\183  3 stone", "the haul")
rec = MC.Record(db, { { id = 1705, name = "Lesser Moonstone", q = 2, n = 1 }, iron }, 1300, "d", P)
w = MC.Words(rec, db.kinds, "x", 1300)
eq(w.title, "3 Iron Ore", "the ore leads, the gem after")
eq(w.line1, "And Lesser Moonstone", "the gem named")
rec = MC.Record(db, { iron }, 1400, "e", P)
w = MC.Words(rec, db.kinds, "x", 1400)
eq(w.line1, "Worth 1g 35s", "a lone haul: its worth")
check(w.line3 and not w.line3:find("an hour"), "under 10 minutes: no hour's rate")
w = MC.Words(rec, db.kinds, "x", 1000 + 30 * 60)
check(w.line3 and w.line3:find("an hour") ~= nil, "after 10 minutes: the hour's rate")
local value = db.trip.value
eq(w.line3, "About " .. MC.Money(value) .. "  \194\183  " .. MC.Money(value * 2) .. " an hour", "the hour's rate over the trip")

-- The game: a loot window counts only after a Mining cast ------------------------------------------
char = {}
loot = { { 2772, "Iron Ore", 1, 2 } }
Fire("LOOT_READY")
eq(char.gatherJournal, nil, "loot with no Mining cast: not a vein")
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2575)
clock = clock + 2
Fire("LOOT_READY")
eq(char.gatherJournal and char.gatherJournal.trip.veins, 1, "after Mining: a vein")
eq(MC.shown and MC.shown.title, "2 Iron Ore", "the card shows the haul")
Fire("LOOT_OPENED")
eq(char.gatherJournal.trip.items[2772], 2, "the same window read twice: counted once")
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 99999)
clock = clock + 10
Fire("LOOT_READY")
eq(char.gatherJournal.trip.items[2772], 2, "a Mining cast long ago: not this loot")
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 99999)
clock = clock + 1
source = "GameObject-0-1-2-3-1735-200"
Fire("LOOT_READY")
eq(char.gatherJournal.trip.veins, 2, "a Mining cast by name: a vein")
resting = true
Fire("PLAYER_UPDATE_RESTING")
eq(char.gatherJournal.trip.rested, true, "a rest in town noted")
-- the switch
MC.SetEnabled(false)
eq(MC.Enabled(), false, "the card off")
MC.shown = nil
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2575)
clock = clock + 1
source = "GameObject-0-1-2-3-1735-300"
Fire("LOOT_READY")
eq(MC.shown, nil, "off: no card")
eq(#char.gatherJournal.trips, 1, "but the ledger still kept (the rest ended the trip)")

-- Herbs: the same card, its own haul, the trip shared with mining ---------------------------------
do
    local db = {}
    local function P(id) return ({ [2447] = 800, [765] = 300, [2772] = 4500 })[id] end
    local peace = { id = 2447, name = "Peacebloom", icon = "p", q = 1, n = 2 }
    local rec = MC.Record(db, { peace }, 5000, "h1", P, "herb")
    eq(rec.what, "herb", "an herb's window")
    eq(rec.trip.plants, 1, "one plant")
    eq(rec.trip.veins or 0, 0, "no vein")
    local w = MC.Words(rec, db.kinds, "Elwynn", 5000)
    eq(w.title, "2 Peacebloom", "the herb's title")
    eq(w.line2, "1 plant  \194\183  2 herbs", "the herbs' haul")
    eq(w.line3, "About 16s", "its worth")
    rec = MC.Record(db, { { id = 2772, name = "Iron Ore", n = 1 } }, 5100, "v1", P, "mine")
    eq(rec.newTrip, false, "a vein after an herb: the same trip")
    w = MC.Words(rec, db.kinds, "Elwynn", 5100)
    eq(w.line2, "1 vein  \194\183  1 ore", "the ore card counts only ore")
    eq(w.line3, "About 61s", "the worth is the whole trip's")
    rec = MC.Record(db, { peace, { id = 765, name = "Silverleaf", n = 1 } }, 5200, "h2", P, "herb")
    w = MC.Words(rec, db.kinds, "Elwynn", 5200)
    eq(w.line1, "And Silverleaf", "what else came")
    eq(w.line2, "2 plants  \194\183  5 herbs", "the herbs only")
    for i = 3, 10 do rec = MC.Record(db, { peace }, 5200 + i, "h" .. i, P, "herb") end
    w = MC.Words(rec, db.kinds, "Elwynn", 5300)
    eq(w.kicker, "TEN PLANTS", "ten plants: a mark")
    MC.Rest(db)
    rec = MC.Record(db, { peace }, 6000, "h11", P, "herb")
    eq(db.trips[#db.trips].plants, 10, "the trip kept with its plants")
    eq(db.trips[#db.trips].veins, 1, "and its vein")
end
eq(MC.Gathers(2366), "herb", "Herb Gathering's cast")
eq(MC.Gathers(2575), "mine", "Mining's")
eq(MC.Gathers(133), nil, "a Fireball's: nothing")
-- the game: a Herb Gathering cast, then its loot
char = {}
loot = { { 2447, "Peacebloom", 1, 3 } }
source = "GameObject-0-1-2-3-1617-900"
Fire("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366)
clock = clock + 1
Fire("LOOT_READY")
eq(char.gatherJournal and char.gatherJournal.trip.plants, 1, "after Herb Gathering: a plant")
check(MC.shown and MC.shown.herb == true and MC.shown.title == "3 Peacebloom", "the herb card")

io.write(("MiningCard: %d checks, %d failures\n"):format(checks, failures))
if failures > 0 then os.exit(1) end
