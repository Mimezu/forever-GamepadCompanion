-- The ore and herb cards: the catch card's slip (FishingToast.lua), for gathering. Each vein's
-- or herb's loot: what came out, this trip's haul of that kind, and the whole trip's worth.
-- Each card rests on its trade's skill widget (GatherSkill.lua): Edit Mode moves them together.
--
-- A trip: from the first vein or herb to the next rest, mining and herbs together. It ends when
-- you rest in a town or an inn (back to sell) or after 30 minutes without a node; the next node
-- starts a new one. The worth:
-- each item's usual auction price as Ten Minute Goblin reads it (Auctionator, its hourly data,
-- TSM), else Auctionator's or TSM's own, else the vendor's; priced when mined, so a trip's sum
-- never moves. The hour's rate shows once a trip is 10 minutes old.
-- Pure but for the loot window, the prices and the slip: tests/MiningCard.lua
local _, ns = ...
local T = ns.FishingToast
local MC = {}
ns.MiningCard = MC

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f, g, h, i, j, k = pcall(fn, ...)
    if ok then return a, b, c, d, e, f, g, h, i, j, k end
end
local function Secret(v) return issecretvalue ~= nil and issecretvalue(v) or false end

---------------------------------------------------------------------------
-- The ledger (StateDB.gatherJournal)
--   kinds[id]  { name, icon, q, items, first, what ("mine" | "herb") }
--   trip       { start, last, veins, plants, items = { [id] = n }, value (copper), rested, guids = { [guid] = true } }
--   trips      { { start, stop, veins, items, value } } the last TRIPS_MAX
---------------------------------------------------------------------------
MC.TRIP_GAP = 30 * 60     -- s without a vein: a new trip
MC.RATE_AFTER = 10 * 60   -- s into a trip before the hour's rate shows
MC.TRIPS_MAX = 50

function MC.Fresh(db)
    if type(db) ~= "table" then db = {} end
    if type(db.kinds) ~= "table" then db.kinds = {} end
    if type(db.trips) ~= "table" then db.trips = {} end
    return db
end

local function Count(items)
    local n = 0
    for _, c in pairs(items or {}) do n = n + (tonumber(c) or 0) end
    return n
end

-- The trip a vein at `now` belongs to: the current one, else a new one (the old kept)
local function Trip(db, now)
    local t = db.trip
    if type(t) == "table" and not t.rested and tonumber(t.last) and now - t.last <= MC.TRIP_GAP then return t, false end
    if type(t) == "table" and ((tonumber(t.veins) or 0) + (tonumber(t.plants) or 0)) > 0 then
        table.insert(db.trips, { start = t.start, stop = t.last, veins = t.veins, plants = t.plants, items = Count(t.items), value = t.value })
        while #db.trips > MC.TRIPS_MAX do table.remove(db.trips, 1) end
    end
    t = { start = now, last = now, veins = 0, items = {}, value = 0, guids = {} }
    db.trip = t
    return t, true
end

-- A rest in a town or an inn: the trip ends with the next vein
function MC.Rest(db)
    db = MC.Fresh(db)
    if type(db.trip) == "table" then db.trip.rested = true end
end

-- One loot window from a node: items { { id, name, icon, q, n } }, the time, the node's GUID
-- (nil: each window a node), price(id) -> copper or nil, what ("mine", the default, or "herb").
-- Returns { items (as given, with first = new to the ledger and value), value (this window's),
-- trip, newTrip, what }
function MC.Record(db, items, now, guid, price, what)
    what = what == "herb" and "herb" or "mine"
    db = MC.Fresh(db)
    if type(items) ~= "table" or #items == 0 then return nil end
    local trip, newTrip = Trip(db, now)
    if type(trip.guids) ~= "table" then trip.guids = {} end
    if not guid or not trip.guids[guid] then
        local key = what == "herb" and "plants" or "veins"
        trip[key] = (trip[key] or 0) + 1
        if guid then trip.guids[guid] = true end
    end
    trip.last = now
    local out, value = {}, 0
    for _, item in ipairs(items) do
        local id = tonumber(item.id)
        if id then
            local n = tonumber(item.n) or 1
            local k = db.kinds[id]
            local first = type(k) ~= "table"
            if first then k = { items = 0, first = now }; db.kinds[id] = k end
            k.name, k.icon, k.q = item.name or k.name, item.icon or k.icon, tonumber(item.q) or k.q
            k.items = (k.items or 0) + n
            k.what = what
            local each = price and tonumber(price(id)) or nil
            local worth = each and math.floor(each * n) or 0
            value = value + worth
            trip.items[id] = (trip.items[id] or 0) + n
            out[#out + 1] = { id = id, name = k.name, icon = k.icon, q = k.q or 1, n = n, first = first, value = worth }
        end
    end
    trip.value = (trip.value or 0) + value
    return { items = out, value = value, trip = trip, newTrip = newTrip, what = what }
end

---------------------------------------------------------------------------
-- The words (pure)
---------------------------------------------------------------------------
-- Copper as a purse says it: "12g 40s", "40s", "35c"
function MC.Money(c)
    c = math.floor(tonumber(c) or 0)
    local g, s = math.floor(c / 10000), math.floor(c / 100) % 100
    if g > 0 then return s > 0 and (g .. "g " .. s .. "s") or (g .. "g") end
    if s > 0 then return s .. "s" end
    return c .. "c"
end

-- What an item is in a haul: "ore", "stone" or "gem"
function MC.Sort(name)
    name = tostring(name or "")
    if name:match(" Ore$") then return "ore" end
    if name:match("Stone$") then return "stone" end
    return "gem"
end

local function Plural(n, word) return n .. " " .. (n == 1 and word or word .. "s") end

-- The trip's haul of one kind in a few words: "7 veins \194\183 41 ore \194\183 12 stone \194\183 3 gems",
-- or for herbs "5 plants \194\183 14 herbs"
function MC.Haul(trip, kinds, what)
    local dot = "  \194\183  "
    if what == "herb" then
        local n = 0
        for id, c in pairs(trip.items or {}) do
            local k = kinds and kinds[id]
            if k and k.what == "herb" then n = n + c end
        end
        return Plural(trip.plants or 0, "plant") .. dot .. Plural(n, "herb")
    end
    local by = { ore = 0, stone = 0, gem = 0 }
    for id, n in pairs(trip.items or {}) do
        local k = kinds and kinds[id]
        if not (k and k.what == "herb") then
            local sort = MC.Sort(k and k.name)
            by[sort] = by[sort] + n
        end
    end
    local words = { Plural(trip.veins or 0, "vein") }
    if by.ore > 0 then words[#words + 1] = by.ore .. " ore" end
    if by.stone > 0 then words[#words + 1] = by.stone .. " stone" end
    if by.gem > 0 then words[#words + 1] = Plural(by.gem, "gem") end
    return table.concat(words, dot)
end

-- The trip's worth, and the hour's once the trip is RATE_AFTER old: "About 12g 40s  ·  18g an hour"
function MC.Worth(trip, now)
    local value = tonumber(trip.value) or 0
    if value <= 0 then return nil end
    local text = "About " .. MC.Money(value)
    local span = (now or trip.last or 0) - (trip.start or 0)
    if span >= MC.RATE_AFTER then
        text = text .. "  \194\183  " .. MC.Money(value * 3600 / span) .. " an hour"
    end
    return text
end

local MARKS = { [10] = "TEN", [25] = "TWENTY-FIVE", [50] = "FIFTY", [100] = "A HUNDRED" }

-- The card's words for one window (MC.Record's): { kicker, title, line1, line2, line3, hold,
-- icon, q }. The title: the ore (or the first item); line 1: what else came out, or a first;
-- line 2: the trip's haul of this kind; line 3: the whole trip's worth
function MC.Words(rec, kinds, place, now)
    local items = rec.items
    local herb = rec.what == "herb"
    local main = items[1]
    for _, it in ipairs(items) do
        if not herb and MC.Sort(it.name) == "ore" then main = it; break end
    end
    local w = { title = (main.n > 1 and (main.n .. " ") or "") .. (main.name or "?"), icon = main.icon, q = main.q, hold = 5 }
    local rest, rare, new = {}, nil, nil
    for _, it in ipairs(items) do
        if it ~= main then rest[#rest + 1] = (it.n > 1 and (it.n .. " ") or "") .. (it.name or "?") end
        if it.first then new = new or it end
        if (it.q or 1) >= 2 and (not rare or (it.q or 1) > (rare.q or 1)) then rare = it end
    end
    local nodes = (herb and rec.trip.plants or rec.trip.veins) or 0
    if new then
        w.kicker, w.hold = "FIRST OF ITS KIND", 7
    elseif rare then
        w.kicker, w.hold = (rare.q or 1) >= 3 and "A RARE FIND" or "A FINE FIND", 6
    elseif MARKS[nodes] then
        w.kicker, w.hold = MARKS[nodes] .. (herb and " PLANTS" or " VEINS"), 6
    elseif rec.newTrip then
        w.kicker = "A NEW TRIP"
    else
        w.kicker = (place and place ~= "" and place ~= "?") and place:upper() or (herb and "AN HERB" or "A VEIN")
    end
    if #rest > 0 then
        w.line1 = "And " .. table.concat(rest, ", ")
    elseif new then
        w.line1 = "New to your journal"
    elseif (rec.value or 0) > 0 then
        w.line1 = "Worth " .. MC.Money(rec.value)
    end
    w.line2 = MC.Haul(rec.trip, kinds, rec.what)
    w.line3 = MC.Worth(rec.trip, now)
    return w
end

---------------------------------------------------------------------------
-- The game: prices, the vein, the card
---------------------------------------------------------------------------
-- An item's usual worth in copper: Ten Minute Goblin's reading, else Auctionator's, TSM's, the vendor's
function MC.Price(id)
    local G = rawget(_G, "TenMinuteGoblin")
    local P = type(G) == "table" and G.Prices
    local v = P and Call(P.Usual, id)
    if type(v) == "number" and v > 0 then return v end
    local A = rawget(_G, "Auctionator")
    local api = type(A) == "table" and A.API and A.API.v1
    v = api and Call(api.GetAuctionPriceByItemID, "GamepadCompanion", id)
    if type(v) == "number" and v > 0 then return v end
    local tsm = rawget(_G, "TSM_API")
    v = type(tsm) == "table" and Call(tsm.GetCustomPriceValue, "dbmarket", "i:" .. id)
    if type(v) == "number" and v > 0 then return v end
    local info = C_Item and C_Item.GetItemInfo or GetItemInfo
    v = select(11, Call(info, id))
    if type(v) == "number" and v > 0 then return v end
    return nil
end

function MC.DB()
    local char = ns.Shared.State()
    char.gatherJournal = MC.Fresh(char.gatherJournal)
    return char.gatherJournal
end

function MC.Enabled()
    local M = ns.Mining
    return not (M and M.Settings and M.Settings().card == false)
end
function MC.SetEnabled(on)
    local M = ns.Mining
    if M and M.Settings then M.Settings().card = on == true end
end

local W, H, M = 300, 112, 14
-- One card a trade (the herb card its own since 0.100.0: each rests on its own widget), made
-- the first time it shows: cards[what] = { frame, motion }
local cards = {}

-- Where a card rests: on its trade's skill widget (GatherSkill.lua; its spot even while it's
-- hidden, Edit Mode moves both), as the catch card on the float; else the float's spot
local function Rest(card, what, y)
    local G = ns.GatherSkill
    local base = (G and G.Frame and G.Frame(what)) or _G.GamepadCompanionLure
    card:ClearAllPoints()
    if base then
        card:SetPoint("BOTTOMLEFT", base, "TOPLEFT", 2, 14 + (y or 0))
        if base.GetFrameLevel then card:SetFrameLevel((base:GetFrameLevel() or 0) + 10) end
    else
        card:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 38, 284 + (y or 0))
    end
end

local function Build(what)
    local f = T.Slip(what == "herb" and "GamepadCompanionHerbCard" or "GamepadCompanionOreCard", W, H, M)
    f.line3 = T.Text(f, T.BODY_FONT, 11, T.RUBRIC)
    f.line3:SetPoint("TOPLEFT", f, "TOPLEFT", M + 46, -87)
    local c = { frame = f }
    c.motion = T.Motion(f, function(y) Rest(f, what, y) end, "ore")
    f:SetScript("OnUpdate", function(_, elapsed) c.motion.Step(elapsed) end)
    cards[what] = c
    return c
end

function MC.Show(w)
    local what = w.herb and "herb" or "mine"
    local c = cards[what] or Build(what)
    local icon = w.icon or (w.herb and "Interface\\Icons\\INV_Misc_Flower_02" or "Interface\\Icons\\INV_Ore_Copper_01")
    T.FillSlip(c.frame, w, icon, T.RINGS[w.q or 1] or T.RINGS[1])
    c.frame.line3:SetText(w.line3 or "")
    c.motion.Show(w.hold or 5)
    MC.shown = w
    return w
end

function MC.Step(elapsed, what)
    local c = cards[what or "mine"]
    return c and c.motion.Step(elapsed)
end
function MC.Card(what) local c = cards[what or "mine"]; return c and c.frame end

-- The node just gathered: a Mining or Herb Gathering cast that ended well a moment ago
MC.MINED_WITHIN = 5
local minedAt, minedWhat = -100, nil
local SPELLS = { [2575] = "mine", [2576] = "mine", [3564] = "mine", [10248] = "mine", [29354] = "mine",
    [2366] = "herb", [2368] = "herb", [3570] = "herb", [11993] = "herb", [28695] = "herb" }
local NAMES = { ["Mining"] = "mine", ["Herb Gathering"] = "herb" }
-- What a cast gathers: "mine", "herb" or nil
function MC.Gathers(spellID)
    if spellID == nil or Secret(spellID) then return nil end
    if SPELLS[spellID] then return SPELLS[spellID] end
    local name = (C_Spell and Call(C_Spell.GetSpellName, spellID)) or Call(GetSpellInfo, spellID)
    return type(name) == "string" and not Secret(name) and NAMES[name] or nil
end
function MC.IsMining(spellID) return MC.Gathers(spellID) == "mine" end
function MC.Mined(at, what) minedAt, minedWhat = at, what or "mine" end

local lastAt, lastKey = -1, nil
-- A loot window: a vein's when a Mining cast just ended. items: J.Loot's; clock: GetTime
function MC.Loot(items, clock, now, guid)
    if type(items) ~= "table" or #items == 0 then return nil end
    if not clock or clock - minedAt > MC.MINED_WITHIN then return nil end
    -- (LOOT_READY then LOOT_OPENED: the same window read twice)
    local key = {}
    for i, item in ipairs(items) do key[i] = item.id .. "x" .. (item.n or 1) end
    key = table.concat(key, ",") .. (guid or "")
    if lastKey == key and clock - lastAt < 1 then return nil end
    lastAt, lastKey = clock, key
    minedAt = -100
    local what = minedWhat
    now = now or Call(time) or 0
    local db = MC.DB()
    local rec = MC.Record(db, items, now, guid, MC.Price, what)
    if not rec or not MC.Enabled() then return nil end
    local place = Call(GetSubZoneText) or ""
    if place == "" then place = Call(GetZoneText) or "" end
    local w = MC.Words(rec, db.kinds, place, now)
    w.herb = rec.what == "herb"
    return MC.Show(w)
end

local function Source()
    local guid = Call(GetLootSourceInfo, 1)
    if type(guid) ~= "string" or Secret(guid) then return nil end
    return guid
end

-- Edit Mode: a sample card rests on each widget while it's moved (the ledger untouched)
local SAMPLES = {
    mine = { item = { id = 2772, name = "Iron Ore", q = 1, n = 3 }, other = { id = 2836, name = "Coarse Stone" },
        veins = 4, place = "Witherbark Village", value = 13500, worth = 54000 },
    herb = { item = { id = 2447, name = "Peacebloom", q = 1, n = 2 }, other = { id = 765, name = "Silverleaf" },
        plants = 4, place = "Elwynn Forest", value = 1600, worth = 7200 },
}
function MC.Sample(what, now)
    local s = SAMPLES[what]
    local item = {}
    for k, v in pairs(s.item) do item[k] = v end
    item.icon = C_Item and Call(C_Item.GetItemIconByID, item.id)
    local kinds = { [s.item.id] = { name = s.item.name, what = what }, [s.other.id] = { name = s.other.name, what = what } }
    local trip = { start = now - 300, last = now, veins = s.veins or 0, plants = s.plants or 0,
        items = { [s.item.id] = 11, [s.other.id] = 3 }, value = s.worth }
    local w = MC.Words({ items = { item }, value = s.value, trip = trip, what = what }, kinds, s.place, now)
    w.herb = what == "herb"
    return w
end

function MC.EditMode(on)
    for _, what in ipairs({ "mine", "herb" }) do
        local c = cards[what]
        if on then
            c = c or Build(what)
            c.motion.Hold(true)
            MC.Show(MC.Sample(what, Call(time) or 0))
        elseif c then
            c.motion.Hold(false)
            c.motion.Hide()
        end
    end
end
if EventRegistry and EventRegistry.RegisterCallback then
    EventRegistry:RegisterCallback("EditMode.Enter", function() MC.EditMode(true) end, MC)
    EventRegistry:RegisterCallback("EditMode.Exit", function() MC.EditMode(false) end, MC)
end

local events = CreateFrame("Frame")
for _, ev in ipairs({ "LOOT_READY", "LOOT_OPENED", "PLAYER_UPDATE_RESTING" }) do pcall(events.RegisterEvent, events, ev) end
pcall(events.RegisterUnitEvent, events, "UNIT_SPELLCAST_SUCCEEDED", "player")
events:SetScript("OnEvent", function(_, event, _, _, spellID)
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        local what = MC.Gathers(spellID)
        if what then MC.Mined(Call(GetTime) or 0, what) end
    elseif event == "PLAYER_UPDATE_RESTING" then
        if Call(IsResting) then MC.Rest(MC.DB()) end
    else
        if Call(IsFishingLoot) then return end
        local J = ns.FishingJournal
        MC.Loot(J and J.Loot() or {}, Call(GetTime) or 0, nil, Source())
    end
end)

return MC
