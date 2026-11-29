-- The ore card: the catch card's slip (FishingToast.lua), for mining. Each vein's loot: what
-- came out of the rock, this trip's haul, and what it is worth.
--
-- A trip: from the first vein to the next rest. It ends when you rest in a town or an inn
-- (back to sell) or after 30 minutes without a vein; the next vein starts a new one. The worth:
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
-- The ledger (CharDB.mineJournal)
--   kinds[id]  { name, icon, q, items, first }
--   trip       { start, last, veins, items = { [id] = n }, value (copper), rested, guids = { [guid] = true } }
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
    if type(t) == "table" and (tonumber(t.veins) or 0) > 0 then
        table.insert(db.trips, { start = t.start, stop = t.last, veins = t.veins, items = Count(t.items), value = t.value })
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

-- One loot window from a vein: items { { id, name, icon, q, n } }, the time, the vein's GUID
-- (nil: each window a vein), price(id) -> copper or nil. Returns { items (as given, with
-- first = new to the ledger and value), value (this window's), trip, newTrip }
function MC.Record(db, items, now, guid, price)
    db = MC.Fresh(db)
    if type(items) ~= "table" or #items == 0 then return nil end
    local trip, newTrip = Trip(db, now)
    if type(trip.guids) ~= "table" then trip.guids = {} end
    if not guid or not trip.guids[guid] then
        trip.veins = (trip.veins or 0) + 1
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
            local each = price and tonumber(price(id)) or nil
            local worth = each and math.floor(each * n) or 0
            value = value + worth
            trip.items[id] = (trip.items[id] or 0) + n
            out[#out + 1] = { id = id, name = k.name, icon = k.icon, q = k.q or 1, n = n, first = first, value = worth }
        end
    end
    trip.value = (trip.value or 0) + value
    return { items = out, value = value, trip = trip, newTrip = newTrip }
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

-- The trip's haul in a few words: "7 veins · 41 ore · 12 stone · 3 gems"
function MC.Haul(trip, kinds)
    local by = { ore = 0, stone = 0, gem = 0 }
    for id, n in pairs(trip.items or {}) do
        local k = kinds and kinds[id]
        local sort = MC.Sort(k and k.name)
        by[sort] = by[sort] + n
    end
    local dot = "  \194\183  "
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

local VEIN_MARKS = { [10] = "TEN VEINS", [25] = "TWENTY-FIVE VEINS", [50] = "FIFTY VEINS", [100] = "A HUNDRED VEINS" }

-- The card's words for one window (MC.Record's): { kicker, title, line1, line2, line3, hold,
-- icon, q }. The title: the first item; line 1: what else came out, or a first; line 2: the
-- trip's haul; line 3: its worth
function MC.Words(rec, kinds, place, now)
    local items = rec.items
    local main = items[1]
    for _, it in ipairs(items) do
        if MC.Sort(it.name) == "ore" then main = it; break end
    end
    local w = { title = (main.n > 1 and (main.n .. " ") or "") .. (main.name or "?"), icon = main.icon, q = main.q, hold = 5 }
    local rest, rare, new = {}, nil, nil
    for _, it in ipairs(items) do
        if it ~= main then rest[#rest + 1] = (it.n > 1 and (it.n .. " ") or "") .. (it.name or "?") end
        if it.first then new = new or it end
        if (it.q or 1) >= 2 and (not rare or (it.q or 1) > (rare.q or 1)) then rare = it end
    end
    local veins = rec.trip.veins or 0
    if new then
        w.kicker, w.hold = "FIRST OF ITS KIND", 7
    elseif rare then
        w.kicker, w.hold = (rare.q or 1) >= 3 and "A RARE FIND" or "A FINE FIND", 6
    elseif VEIN_MARKS[veins] then
        w.kicker, w.hold = VEIN_MARKS[veins], 6
    elseif rec.newTrip then
        w.kicker = "A NEW TRIP"
    else
        w.kicker = (place and place ~= "" and place ~= "?") and place:upper() or "A VEIN"
    end
    if #rest > 0 then
        w.line1 = "And " .. table.concat(rest, ", ")
    elseif new then
        w.line1 = "New to your journal"
    elseif (rec.value or 0) > 0 then
        w.line1 = "Worth " .. MC.Money(rec.value)
    end
    w.line2 = MC.Haul(rec.trip, kinds)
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
    local char = ns.Shared.CharDB()
    char.mineJournal = MC.Fresh(char.mineJournal)
    return char.mineJournal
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
local card, motion

-- Where the catch card rests: on the lure float's spot (Edit Mode moves it)
local function Anchor(y)
    local float = _G.GamepadCompanionLure
    card:ClearAllPoints()
    if float then
        card:SetPoint("BOTTOMLEFT", float, "TOPLEFT", 2, 14 + (y or 0))
    else
        card:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 38, 284 + (y or 0))
    end
end

local function Build()
    local f = T.Slip("GamepadCompanionOreCard", W, H, M)
    f.line3 = T.Text(f, T.BODY_FONT, 11, T.RUBRIC)
    f.line3:SetPoint("TOPLEFT", f, "TOPLEFT", M + 46, -87)
    motion = T.Motion(f, Anchor)
    f:SetScript("OnUpdate", function(_, elapsed) motion.Step(elapsed) end)
    return f
end

function MC.Show(w)
    if not card then card = Build() end
    T.FillSlip(card, w, w.icon or "Interface\\Icons\\INV_Ore_Copper_01", T.RINGS[w.q or 1] or T.RINGS[1])
    card.line3:SetText(w.line3 or "")
    motion.Show(w.hold or 5)
    MC.shown = w
    return w
end

function MC.Step(elapsed) return motion and motion.Step(elapsed) end

-- The vein just mined: a Mining cast that ended well a moment ago
MC.MINED_WITHIN = 5
local minedAt = -100
local MINING = { [2575] = true, [2576] = true, [3564] = true, [10248] = true, [29354] = true }
function MC.IsMining(spellID)
    if spellID == nil or Secret(spellID) then return false end
    if MINING[spellID] then return true end
    local name = (C_Spell and Call(C_Spell.GetSpellName, spellID)) or Call(GetSpellInfo, spellID)
    return type(name) == "string" and not Secret(name) and name == "Mining"
end
function MC.Mined(at) minedAt = at end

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
    now = now or Call(time) or 0
    local db = MC.DB()
    local rec = MC.Record(db, items, now, guid, MC.Price)
    if not rec or not MC.Enabled() then return nil end
    local place = Call(GetSubZoneText) or ""
    if place == "" then place = Call(GetZoneText) or "" end
    return MC.Show(MC.Words(rec, db.kinds, place, now))
end

local function Source()
    local guid = Call(GetLootSourceInfo, 1)
    if type(guid) ~= "string" or Secret(guid) then return nil end
    return guid
end

local events = CreateFrame("Frame")
for _, ev in ipairs({ "LOOT_READY", "LOOT_OPENED", "PLAYER_UPDATE_RESTING" }) do pcall(events.RegisterEvent, events, ev) end
pcall(events.RegisterUnitEvent, events, "UNIT_SPELLCAST_SUCCEEDED", "player")
events:SetScript("OnEvent", function(_, event, _, _, spellID)
    if event == "UNIT_SPELLCAST_SUCCEEDED" then
        if MC.IsMining(spellID) then MC.Mined(Call(GetTime) or 0) end
    elseif event == "PLAYER_UPDATE_RESTING" then
        if Call(IsResting) then MC.Rest(MC.DB()) end
    else
        if Call(IsFishingLoot) then return end
        local J = ns.FishingJournal
        MC.Loot(J and J.Loot() or {}, Call(GetTime) or 0, nil, Source())
    end
end)

return MC
