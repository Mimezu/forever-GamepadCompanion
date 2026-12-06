-- The compact line, bit for bit: K.EncodeCompact's cells for a wide set of inputs (every row,
-- each herb's choice, wild and missing values) and the lines the live strip draws through a
-- run of row changes (K.SetMap / SetNodes / SetNodePrefs / SetTrigRow / SetLight, holds, the
-- check pixel, events), recorded with the encoder before 2026-12-06's garbage pass
-- (tests/fixtures/compact-golden.txt). WoW Helper reads these cells: they must never move.
-- lua5.1 tests/CompactGolden.lua <addon folder> [--write]
local root = arg[1] or "."
local write = arg[2] == "--write"

local clock = 1000
function GetTime() return clock end
GamepadCompanionHapticsDB = { link = { on = true } }
local ns = {}
assert(loadfile(root .. "/HelperLink.lua"))("GamepadCompanion", ns)
local K = ns.HelperLink
math.randomseed(7)

local seed = 20261206
local function rand(n)   -- 0 .. n-1
    seed = (seed * 1103515245 + 12345) % 2147483648
    return math.floor(seed / 65536) % n
end
local function chance(n) return rand(n) == 0 end
-- a number as the game may give it: whole, fractional, past either end, or missing
local function num(hi)
    local r = rand(10)
    if r == 0 then return nil end
    if r == 1 then return -rand(50) - 0.25 end
    if r == 2 then return hi + rand(5000) + 0.5 end
    if r == 3 then return rand(hi + 1) + rand(1000) / 1000 end
    return rand(hi + 1)
end
local function bool() local r = rand(3); if r == 0 then return nil end return r == 1 end

local function randTrigger() return { mode = num(7), start = num(15), finish = num(15), force = num(15) } end
local function randState()
    return { seq = num(40), left = chance(5) and nil or randTrigger(), right = randTrigger(), touch = num(4095), sound = num(4095),
        gain = num(7), level = num(3), side = num(15), intensity = num(7), seed = num(255), mic = num(3), moment = num(127), open = bool() }
end
local function randLight()
    return { version = rand(3) == 0 and nil or rand(2), resting = bool(), hdOff = bool(), hold = num(255), holdTint = num(31),
        holdStrength = num(7), progress = num(15), cue = num(255), cueTint = num(31), cueStrength = num(7), holdDots = num(15),
        holdMic = num(7), cueDots = num(15), cueMic = num(7) }
end
local function randSide() if chance(6) then return nil end return { shape = num(1023), value = chance(4) and nil or rand(1001) / 1000 * (chance(8) and 2 or 1), count = num(15) } end
local function randTrig() return { left = randSide(), right = randSide() } end
local function randSpell() return { seq = num(15), phase = num(3), id = chance(5) and (K.SPELL_ID_MAX + rand(10)) or num(K.SPELL_ID_MAX) } end
local function randMap()
    return { facing = num(1023), x = num(8191), y = num(8191), radius = num(1023), yards = num(1023), rotates = bool(),
        tracking = num(3), camera = chance(3) and nil or num(1023), minimap = num(3), zone = num(2047), east = num(65535),
        north = num(65535), moving = bool() }
end
local function randNodes(n)
    local list = {}
    for i = 1, n do
        list[i] = { dx = chance(7) and nil or (rand(301) - 150), dy = chance(7) and nil or (rand(301) - 150), kind = num(63),
            wanted = bool(), gatherable = bool() }
    end
    return list
end
local function randPrefs()
    local p = { mode = {}, gatherable = {} }
    for k = 0, K.NODE_SLOTS - 1 do
        if not chance(4) then p.mode[k] = rand(4) end
        if not chance(3) then p.gatherable[k] = rand(2) == 1 end
    end
    if chance(2) then
        p.herbs = {}
        for i = 1, K.HERB_COUNT do p.herbs[i] = rand(4) end
    end
    return p
end
local function randHerbs()
    local h = {}
    for i = 1, K.HERB_COUNT do if not chance(10) then h[i] = rand(4) end end
    return h
end
local function randGoblin()
    local g = { seq = num(20), event = num(20), mode = num(4), index = num(255), id = num(1048575), value = num(65535) }
    for _, name in ipairs({ "combat", "instance", "dead", "ah", "merchant", "resting" }) do g[name] = bool() end
    return g
end
local function randWorld() return { zone = num(2047), east = num(65535), north = num(65535), known = bool(), minimap = num(3), moving = bool() } end
local function randParts()
    local p = { state = chance(15) and nil or randState(), hold = num(12), check = bool() }
    if chance(2) then p.light = randLight() end
    if chance(2) then p.trig = randTrig() end
    if chance(2) then p.spell = randSpell() end
    if chance(2) then p.map = randMap() end
    if chance(2) then p.node = { nodes = chance(5) and nil or randNodes(rand(9)), prefs = chance(2) and randPrefs() or nil } end
    if chance(3) then p.goblin = randGoblin() end
    if chance(3) then p.world = randWorld() end
    if chance(3) then p.herbs = randHerbs() end   -- (with no version 2 node row: dropped, as WoW Helper wants)
    return p
end

local function octal(cells)
    local t = {}
    for i, c in ipairs(cells) do t[i] = c[1] .. c[2] .. c[3] end
    return table.concat(t)
end

local out = {}
-- 1. The encoder on its own (each call's result its own: callers may keep or change it)
for i = 1, 3000 do
    local p = randParts()
    local a = K.EncodeCompact(p)
    local b = K.EncodeCompact(p)
    assert(a ~= b and a[5] ~= b[5], "each call: its own cells")
    out[#out + 1] = "e" .. i .. " " .. octal(a)
end

-- 2. The live strip: a run of row changes, each frame's K.Step; what K.DrawCompact got
local drawn
K.DrawCompact = function(cells) drawn = octal(cells) end
local prefs = nil
ns.NodeSense = { Prefs = function() return prefs end }
local lastMap
for i = 1, 4000 do
    clock = clock + 0.016
    local r = rand(20)
    if r == 0 then
        WowHelperData = { mapRow = chance(4) and 1 or 2, nodeRow = rand(4), compactWorld = rand(2), spellRow = rand(2) == 1,
            holdCells = rand(2), talk = rand(2), minimapCheck = rand(2), lightRow = rand(2) }
    elseif r == 1 then prefs = randPrefs()
    elseif r == 2 then K.SetNodes(chance(4) and nil or randNodes(rand(7)))
    elseif r == 3 then K.SetTrigRow(chance(4) and nil or randTrig())
    elseif r == 4 then K.SetLight(chance(5) and nil or randLight())
    elseif r == 5 then K.Hold(rand(12), chance(2))
    elseif r == 6 then K.AskCheck()
    elseif r == 7 then K.Play(rand(40), rand(8))
    elseif r == 8 then K.SpellEvent(rand(4), rand(1048575))
    elseif r == 9 then K.SetMap(nil); lastMap = nil
    elseif r == 10 then K.LightCue(rand(256), rand(32), rand(8), rand(15), rand(5))
    else
        -- (mostly the map: often the very same fields again, in a new table or the same one)
        if lastMap and chance(2) then
            if chance(2) then
                local m = {}
                for k, v in pairs(lastMap) do m[k] = v end
                lastMap = m
            end
            if chance(3) then lastMap.facing = (tonumber(lastMap.facing) or 0) + (chance(2) and 0.3 or 1) end
            if chance(4) then lastMap.east = chance(5) and nil or rand(65536) end
            if chance(6) then lastMap.camera = chance(2) and nil or (chance(5) and false or rand(1024)) end
            if chance(6) then lastMap.moving = not lastMap.moving end
        else
            lastMap = randMap()
        end
        K.SetMap(lastMap)
    end
    K.HoldTick()
    drawn = nil
    local redrawn = K.Step(0.016)
    out[#out + 1] = "s" .. i .. " " .. (redrawn and tostring(drawn) or "-")
end

local text = table.concat(out, "\n") .. "\n"
-- (the fixture keeps two hashes per block of 25 lines, not the 750 KB of lines: --dump <file>
-- writes the lines themselves, to compare two encoders line by line)
local function Hash(s, mul)
    local h = 0
    for i = 1, #s do h = (h * mul + s:byte(i)) % 2147483647 end
    return h
end
local blocks = {}
for b = 1, #out, 25 do
    local chunk = table.concat(out, "\n", b, math.min(b + 24, #out))
    blocks[#blocks + 1] = ("%s %d %d %d"):format(out[b]:match("^(%S+)"), #chunk, Hash(chunk, 31), Hash(chunk, 131))
end
local digest = "# CompactGolden: the lines in blocks of 25 (first label, bytes, two hashes). Written by: lua5.1 tests/CompactGolden.lua . --write\n"
    .. table.concat(blocks, "\n") .. "\n"
if arg[2] == "--dump" and arg[3] then
    local f = assert(io.open(arg[3], "wb")); f:write(text); f:close()
end
local path = root .. "/tests/fixtures/compact-golden.txt"
if write then
    local f = assert(io.open(path, "wb")); f:write(digest); f:close()
    print("wrote " .. path)
else
    local f = assert(io.open(path, "rb"), "compact golden fixture missing")
    local want = f:read("*a"):gsub("\r\n", "\n"); f:close()
    if want ~= digest then
        local got = {}
        for l in digest:gmatch("[^\n]+") do got[#got + 1] = l end
        local i = 0
        for l in want:gmatch("[^\n]+") do
            i = i + 1
            if got[i] ~= l then error("compact lines differ in the block: " .. l .. " (got " .. tostring(got[i]) .. "); --dump to compare") end
        end
        error("compact golden differs in length")
    end
end
local redraws = 0
for l in text:gmatch("s%d+ (%S+)") do if l ~= "-" then redraws = redraws + 1 end end
print(("CompactGolden: ok (%d encodes, 4000 frames, %d redraws, bit for bit)"):format(3000, redraws))
