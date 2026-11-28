-- GatherMate's nodes on OpenMap's controller view: which continent, which nodes.
-- lua5.1 tests/MapNodes.lua <addon folder>
local root = arg[1] or "."
local failures, checks = 0, 0
local function check(ok, label)
    checks = checks + 1
    if not ok then failures = failures + 1; io.write("FAIL: " .. label .. "\n") end
end
local function eq(a, b, label) check(a == b, label .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")") end

CreateFrame = nil   -- (the logic only: no game wiring)
local ns = {}
assert(loadfile(root .. "/MapNodes.lua"))("GamepadCompanion", ns)
local O = ns.MapNodes

check(O.LIB:match("^HereBeDragons.*%-Pins%-2%.0$") ~= nil, "OpenMap finds the library by its name")

-- Continent
local T = { Cosmic = 0, World = 1, Continent = 2, Zone = 3, Dungeon = 4 }
local maps = {
    [947] = { mapType = T.World, parentMapID = 946 },
    [946] = { mapType = T.Cosmic, parentMapID = 0 },
    [1415] = { mapType = T.Continent, parentMapID = 947 },
    [1426] = { mapType = T.Zone, parentMapID = 1415 },
    [1453] = { mapType = T.Zone, parentMapID = 1426 },   -- (a city in a zone)
}
local function info(id) return maps[id] end
eq(O.Continent(1426, info, T), 1415, "zone -> its continent")
eq(O.Continent(1453, info, T), 1415, "city -> its continent")
eq(O.Continent(1415, info, T), 1415, "a continent is its own")
eq(O.Continent(947, info, T), nil, "the world: none")
eq(O.Continent(nil, info, T), nil, "no map: none")
eq(O.Continent(9999, info, T), nil, "unknown map: none")

-- Collect: GatherMate's own filters
local function gm(profile)
    local nodes = {
        Mine = { [1426] = { [5000500000] = 10, [2500750000] = 11 } },
        Herb = { [1426] = { [1000100000] = 20 }, [2000] = { [3000300000] = 21 } },
    }
    return {
        db = { profile = profile },
        db_types = { "Mine", "Herb" },
        Visible = { Mine = true, Herb = false },
        phasing = { [1453] = 2000 },
        nodeIDReplacementMap = { [11] = 12 },
        GetNodesForZone = function(_, zone, kind) return pairs(nodes[kind][zone] or {}) end,
        DecodeLoc = function(_, id) return math.floor(id / 1000000) / 10000, math.floor(id % 1000000 / 100) / 10000 end,
    }
end

local out = O.Collect(gm({ showWorldMap = true }), { 1426 })
eq(#out, 2, "visible kinds only (herbs hidden)")
local byID = {}
for _, n in ipairs(out) do byID[n.nodeID] = n end
check(byID[10] and math.abs(byID[10].x - 0.5) < 1e-9 and math.abs(byID[10].y - 0.5) < 1e-9, "decoded point")
check(byID[12] ~= nil and byID[11] == nil, "node id replaced as GatherMate does")
eq(byID[10] and byID[10].zone, 1426, "zone kept")

eq(#O.Collect(gm({ showWorldMap = false }), { 1426 }), 0, "GatherMate's world map off: none")
eq(#O.Collect(nil, { 1426 }), 0, "no GatherMate: none")

local g = gm({ showWorldMap = true })
g.Visible = nil
eq(#O.Collect(g, { 1426 }), 3, "no Visible table yet: every kind")
local phased = O.Collect(g, { 1453 })
eq(#phased, 1, "phased zone read from its phase's nodes")
eq(phased[1] and phased[1].zone, 1453, "... placed on the zone itself")

io.write(("MapNodes: %d checks, %d failures\n"):format(checks, failures))
os.exit(failures == 0 and 0 or 1)
