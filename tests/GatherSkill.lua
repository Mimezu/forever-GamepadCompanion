-- The gathering skill widgets: which casts gather what, the bar and its words, when a widget
-- shows (the cast, its loot, a few seconds after, a point a moment longer), the skill-up read,
-- the seam's stitches, and each ore or herb card resting on its own widget, Edit Mode too.
-- lua5.1 tests/GatherSkill.lua <addon folder>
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
        if k == "SetTextColor" then return function(self, r, g, b) self.color = { r, g, b } end end
        if k == "SetPoint" then return function(self, ...) rawset(self, "point", { ... }) end end
        if k == "Show" then return function(self) self.shown = true end end
        if k == "Hide" then return function(self) self.shown = false end end
        if k == "SetScript" then return function(self, name, f) local sc = rawget(self, "scripts") or {}; rawset(self, "scripts", sc); sc[name] = f end end
        if k == "GetStringWidth" or k == "GetUnboundedStringWidth" then return function(self) return #(self.text or "") * 6 end end
        if k:match("^Create") then return function() return Obj() end end
        if not k:match("^%u") then return nil end   -- (a field, not a method)
        return function() end
    end })
end
CreateFrame = function() return Obj() end
UIParent = Obj()
local clock = 100
GetTime = function() return clock end
time = function() return 1795000000 end
date = os.date
SKILL_RANK_UP = "Your skill in %s has increased to %d."
local spellNames = { [99998] = "Skinning", [133] = "Fireball" }
GetSpellInfo = function(id) return spellNames[id] end
local lines = { { name = "Mining", rank = 112, maxRank = 150 }, { name = "Herbalism", rank = 41, maxRank = 75 },
    { name = "Fishing", rank = 60, maxRank = 75 } }
C_SkillInfo = { GetNumSkillLines = function() return #lines end, GetSkillLineInfo = function(i) return lines[i] end }
GetZoneText = function() return "Elwynn Forest" end
GetSubZoneText = function() return "" end
IsFishingLoot = function() return false end

local char, state = {}, {}
local spots = {}
local ns = {
    Shared = { CharDB = function() return char end, State = function() return state end },
    Mining = { Settings = function() char.mining = char.mining or {}; return char.mining end },
    EditSpots = { Add = function(spot) if spot.name:match("^gather") then spots[#spots + 1] = spot end; return spot end },
}
for _, file in ipairs({ "FishingJournal.lua", "FishingToast.lua", "FishingLure.lua", "MiningCard.lua", "GatherSkill.lua" }) do
    assert(loadfile(root .. "/" .. file))("GamepadCompanion", ns)
end
local G, MC, L = ns.GatherSkill, ns.MiningCard, ns.FishingLure

-- Which casts gather what -----------------------------------------------------------------------
eq(G.Kind(2575), "mine", "Mining's cast")
eq(G.Kind(2366), "herb", "Herb Gathering's")
eq(G.Kind(8613), "skin", "Skinning's")
eq(G.Kind(10768), "skin", "Skinning's top rank")
eq(G.Kind(99998), "skin", "Skinning by name")
eq(G.Kind(133), nil, "a Fireball: nothing")
eq(G.Kind(nil), nil, "no spell")

-- The skill read, for any trade (Fishing's own unchanged) -----------------------------------------
local r, m = L.SkillInfo("Mining")
eq(r, 112, "Mining's rank")
eq(m, 150, "and its cap")
eq((L.SkillInfo()), 60, "no name: Fishing, as before")
eq((L.SkillInfo("Skinning")), nil, "an unknown trade: nil")

-- The bar and its words ----------------------------------------------------------------------------
eq(G.Cap(112, 150), 150, "the game's cap")
eq(G.Cap(112), 150, "no cap given: the rank's")
eq(G.Cap(75), 75, "at a rank's cap")
eq(G.Cap(76), 150, "past it")
eq(G.Cap(nil), nil, "no rank")
eq(G.Share(75, 150), 0.5, "half way")
eq(G.Share(nil, 150), 0, "no rank: empty")
eq(G.Share(160, 150), 1, "never over full")
eq(G.Count(112, 150), "112 / 150", "the count")
eq(G.Count(nil), nil, "no count")
eq(G.Whisper(75, 75), "Train to learn more", "at a trainer's cap")
eq(G.Whisper(74, 75), nil, "below it")
eq(G.Whisper(300, 300), nil, "the last cap: nothing to train")
eq(G.RankNow(41, 42, true), 42, "just after a point: the point's rank (the list lags)")
eq(G.RankNow(43, 42, true), 43, "the list ahead: the list")
eq(G.RankNow(41, 42, false), 41, "later: the list")
eq(G.RankNow(nil, 42, false), 42, "no list: the last point's")
eq(G.Ink(100, 99), G.BRIGHT, "a point a moment ago: bright")
eq(G.Ink(100, 95), G.WISE, "a few seconds: warm gold")
eq(G.Ink(100, 80), nil, "long ago: plain")
eq(G.Ink(100, nil), nil, "no point")

-- The skill-up read -----------------------------------------------------------------------------
local kind, rank = G.SkillUp("Your skill in Herbalism has increased to 42.", SKILL_RANK_UP)
eq(kind, "herb", "a Herbalism point")
eq(rank, 42, "its rank")
kind, rank = G.SkillUp("Your skill in Skinning has increased to 9.", SKILL_RANK_UP)
eq(kind .. rank, "skin9", "a Skinning point")
eq((G.SkillUp("Your skill in Fishing has increased to 61.", SKILL_RANK_UP)), nil, "Fishing's: the float's, not ours")
eq((G.SkillUp("Your skill in Tailoring has increased to 61.", SKILL_RANK_UP)), nil, "a craft: not gathering")

-- When a widget shows -----------------------------------------------------------------------------
do
    local s = G.Fresh(nil)
    eq(G.Visible(s, "mine", 0), false, "nothing gathered: hidden")
    G.Begin(s, "mine", 10)
    eq(G.Visible(s, "mine", 12.9), true, "while the cast lasts")
    eq(G.Visible(s, "herb", 12.9), false, "only its own trade")
    G.Got(s, "mine", 13)
    G.Stop(s, 13)
    eq(G.Visible(s, "mine", 13 + G.LINGER - 0.1), true, "a few seconds after")
    eq(G.Visible(s, "mine", 13 + G.LINGER), false, "then gone")
    -- the loot window after the cast keeps it while open
    G.Begin(s, "mine", 30); G.Got(s, "mine", 32)
    G.Loot(s, true, 33)
    eq(G.Visible(s, "mine", 50), true, "the vein's loot open: still shown")
    G.Loot(s, false, 50)
    eq(G.Visible(s, "mine", 54), true, "closed: a few seconds more")
    eq(G.Visible(s, "mine", 55.1), false, "then gone")
    -- a loot window long after (a mob's): not the gathering's
    G.Loot(s, true, 90)
    check(not s.looting, "a later loot window: not counted")
    eq(G.Visible(s, "mine", 91), false, "and nothing shows")
    -- an instant cast: only "succeeded", never "stopped"
    local t = G.Fresh(nil)
    G.Got(t, "skin", 200)
    eq(t.casting, false, "an instant cast is over at once")
    eq(G.Visible(t, "skin", 204), true, "shown a few seconds")
    eq(G.Visible(t, "skin", 206), false, "never stuck")
    -- a cast whose end the game never said: not forever
    G.Begin(t, "herb", 300)
    eq(G.Visible(t, "herb", 310), true, "a long cast: shown")
    eq(G.Visible(t, "herb", 300 + G.CAST_MAX), false, "past any cast: gone")
    -- a point keeps it a moment longer
    local u = G.Fresh(nil)
    G.Begin(u, "herb", 400); G.Got(u, "herb", 401); G.Point(u, "herb", 42, 401.2)
    eq(u.told.herb, 42, "the point's rank kept")
    eq(G.Visible(u, "herb", 401.2 + G.LINGER + 1), true, "after a point: longer")
    eq(G.Visible(u, "herb", 401.2 + G.UP_LINGER), false, "then gone")
    -- another trade starts: the first goes
    G.Begin(u, "mine", 402)
    eq(G.Visible(u, "herb", 402.5), false, "mining now: the herb widget goes")
    eq(G.Visible(u, "mine", 402.5), true, "the mining one shows")
    eq(u.upAt, nil, "the herb's point no longer kept up")
end

-- The seam's stitches (Skinning) -----------------------------------------------------------------
eq(G.Stitch(1, 16, 0), 0, "the first stitch starts dark")
eq(G.Stitch(1, 16, 0.5), 0.9, "then sewn")
eq(G.Stitch(16, 16, 0.5), 0, "the last not yet")
eq(G.Stitch(16, 16, 1.5), 0.9, "then it too")
eq(G.Stitch(1, 16, G.SEAM), 0, "and all gone at the end")

-- The game: a cast shows its widget, a point is said --------------------------------------------
local mine, herb, skin = G.Frame("mine"), G.Frame("herb"), G.Frame("skin")
check(mine and herb and skin and mine ~= herb, "a widget for each trade")
clock = 1000
G.OnEvent("UNIT_SPELLCAST_START", "player", "cast", 2575)
eq(mine.on, true, "a Mining cast: its widget")
check(not herb.on and not skin.on, "the others not")
eq(mine.count.text, "112 / 150", "its count")
eq(mine.title.text, "Mining", "its name")
G.OnEvent("UNIT_SPELLCAST_START", "target", "cast", 8613)
check(not skin.on, "someone else's cast: nothing")
G.OnEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2575)
G.OnEvent("UNIT_SPELLCAST_STOP", "player", "cast", 2575)
clock = clock + G.LINGER + 0.5
G.Update()
eq(mine.on, false, "gathering over: gone after a few seconds")
-- a Herbalism point: the herb widget, the point's rank before the list has it
clock = 2000
G.OnEvent("UNIT_SPELLCAST_START", "player", "cast", 2366)
G.OnEvent("UNIT_SPELLCAST_SUCCEEDED", "player", "cast", 2366)
G.OnEvent("CHAT_MSG_SKILL", "Your skill in Herbalism has increased to 42.")
eq(herb.on, true, "the herb widget")
eq(herb.count.text, "42 / 75", "the point's count")
check(herb.count.color and herb.count.color[1] == G.BRIGHT[1] and herb.count.color[3] == G.BRIGHT[3], "bright a moment")
clock = clock + G.LINGER + 1
G.Update()
eq(herb.on, true, "kept a moment longer for the point")
clock = 2000 + G.UP_LINGER + 0.1
G.Update()
eq(herb.on, false, "then gone")
-- Skinning: shown by its cast, at a trainer's cap
lines[#lines + 1] = { name = "Skinning", rank = 75, maxRank = 75 }
clock = 3000
G.OnEvent("UNIT_SPELLCAST_START", "player", "cast", 8613)
eq(skin.on, true, "the skinning widget")
eq(skin.count.text, "75 / 75", "its count")
eq(skin.whisper.text, "Train to learn more", "at the cap: a trainer")

-- Each card rests on its own widget -------------------------------------------------------------
MC.Show({ title = "2 Peacebloom", herb = true, hold = 5 })
local herbCard, oreCard = MC.Card("herb"), MC.Card("mine")
check(herbCard ~= nil, "a herb card")
eq(herbCard.point and herbCard.point[2], herb, "the herb card sits on the herb widget")
eq(herbCard.point and herbCard.point[1], "BOTTOMLEFT", "its foot")
eq(herbCard.point and herbCard.point[3], "TOPLEFT", "on the widget's top")
eq(oreCard, nil, "no ore card yet")
MC.Show({ title = "3 Iron Ore", hold = 5 })
oreCard = MC.Card("mine")
eq(oreCard.point and oreCard.point[2], mine, "the ore card sits on the mining widget")
check(oreCard ~= herbCard, "two cards")

-- Edit Mode: every widget, each with its card, moved together ----------------------------------
eq(#spots, 3, "a box for each widget")
eq(spots[1].name .. spots[2].name .. spots[3].name, "gather-minegather-herbgather-skin", "named")
eq(spots[2].label, "Herbalism", "labelled")
eq(spots[2].frame, herb, "the herb box holds the herb widget")
local x, y = spots[2].get()
eq(x .. "," .. y, G.HOME.herb[1] .. "," .. G.HOME.herb[2], "home until moved")
spots[2].set(500, 300)
x, y = spots[2].get()
eq(x .. "," .. y, "500,300", "moved, kept")
eq(char.gatherSkill.pos.herb[1], 500, "the character's")
spots[2].set(nil, nil)
x = spots[2].get()
eq(x, G.HOME.herb[1], "right-click: home again")
lines[#lines] = nil
clock = 9000
G.EditMode(true)
check(mine.on and herb.on and skin.on, "all three show in Edit Mode")
eq(skin.count.text, "64 / 75", "a sample's skill for a trade not known")
MC.EditMode(true)
eq(MC.shown and MC.shown.herb, true, "the herb card's sample")
eq(MC.Card("herb").point[2], herb, "on its widget")
eq(MC.Card("mine").point[2], mine, "the ore card's on the mining widget")
eq(state.gatherJournal == nil or state.gatherJournal.trip == nil, true, "samples never touch the ledger")
G.EditMode(false)
MC.EditMode(false)
check(not mine.on and not herb.on and not skin.on, "out of Edit Mode: hidden again")

io.write(("GatherSkill: %d checks, %d failures\n"):format(checks, failures))
if failures > 0 then os.exit(1) end
