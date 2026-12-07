-- Horizon's titles (that addon's HorizonAPI): a capital, any place, a first discovery, each a
-- moment of the Lab's with a number past the strip's (HelperCues.WIDE_MOMENTS).
-- lua5.1 tests/Horizon.lua <addon folder>
local root = arg[1] or "."
local T = dofile(root .. "/tests/support/ClassHarness.lua")
local check, eq = T.check, T.eq
local L, H, C = T.L, T.H, T.ns.HelperCues

-- the moments, their feels in the library, on the Rumble tab's Progress group
for key, feel in pairs({ horizonCapital = "crest", horizonPlace = "vista", horizonDiscovery = "unveil" }) do
    local e = L.EVENT[key]
    check(e ~= nil and e.feel == feel and e.on == true and e.group == "Progress", key .. ": a Lab moment, on, " .. feel)
    check(H.Feel(feel) ~= nil, feel .. ": in the library")
end

-- numbers past the strip's 7 bits, never one of the 7-bit moments' or WoW Helper's own
eq(C.MOMENT_N.horizonCapital, 130, "capital 130")
eq(C.MOMENT_N.horizonPlace, 131, "place 131")
eq(C.MOMENT_N.horizonDiscovery, 132, "discovery 132")
for key, n in pairs(C.WIDE_MOMENTS) do
    check(n >= 130 and n <= 255 and not C.MOMENTS[n], key .. ": a free wide number")
    for k2, n2 in pairs(C.HELPER_MOMENTS) do check(n ~= n2, key .. " not " .. k2) end
end

-- exported for WoW Helper with their numbers (a full feel there takes each over)
local export = L.Export()
local m = export.moments and export.moments.horizonDiscovery
check(m ~= nil and m.n == 132 and m.label == "Discovered" and m.feel == "unveil", "Discovered exported: 132, its feel")
check(export.moments.horizonCapital and export.moments.horizonCapital.n == 130, "Capital title exported")

-- Horizon's API: each kind fires its moment through the Lab
T.Capture()
local listeners = {}
HorizonAPI = { Register = function(fn) listeners[#listeners + 1] = fn end }
L.horizonHooked = nil
check(L.HookHorizon() == true and #listeners == 1, "hooked once Horizon is there")
check(L.HookHorizon() == false and #listeners == 1, "never twice")
listeners[1]("capital", "Orgrimmar")
listeners[1]("place", "Razor Hill")
listeners[1]("discovery", "Skull Rock")
listeners[1]("something else", "x")
eq(table.concat(T.fired, ","), "lab:horizonCapital,lab:horizonPlace,lab:horizonDiscovery", "each kind its moment")
HorizonAPI = nil

T.Done("Horizon")
