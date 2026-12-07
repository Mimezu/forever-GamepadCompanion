-- HelperLink: the compact line (encode / decode, the rows' own coders, the event queue, the line
-- on screen, 1 px cells from the bottom-left corner), the fixtures shared with WoW Helper.
-- lua5.1 tests/HelperLink.lua <addon folder> [--write]
--   --write regenerates tests/fixtures/helperlink-compact-vectors.txt (WoW Helper's cargo test compact reads it)
local root = arg[1] or "."
local write = arg[2] == "--write"

-- Minimal client ------------------------------------------------------------------
local created = {}
local methods = {}
local function new(kind, name, parent)
    local f = setmetatable({ kind = kind, name = name, parent = parent, scripts = {}, shown = true, points = {},
        events = {} }, { __index = function(_, key)
        if methods[key] then return methods[key] end
        if type(key) == "string" and key:match("^%u") then return function() end end
    end })
    created[#created + 1] = f
    if name then _G[name] = f end
    return f
end
function methods:SetScript(key, fn) self.scripts[key] = fn end
function methods:RegisterEvent(e) self.events[e] = true end
function methods:CreateTexture() return new("Texture", nil, self) end
function methods:SetPoint(...) self.points[#self.points + 1] = { ... } end
function methods:ClearAllPoints() self.points = {} end
function methods:SetSize(w, h) self.width, self.height = w, h end
function methods:Show() self.shown = true end
function methods:Hide() self.shown = false end
function methods:IsShown() return self.shown end
function methods:SetShown(v) self.shown = v and true or false end
function methods:SetFrameStrata(s) self.strata = s end
function methods:SetScale(s) self.scale = s end
function methods:GetEffectiveScale() return self.scale or 1 end
function methods:SetColorTexture(r, g, b, a) self.color = { r, g, b, a } end
function CreateFrame(kind, name, parent) return new(kind, name, parent) end
local physW, physH = 2560, 1440
function GetPhysicalScreenSize() return physW, physH end
GamepadCompanionHapticsDB = { engine = true }   -- (other fields must survive)

local ns = {}
assert(loadfile(root .. "/HelperLink.lua"))("GamepadCompanion", ns)
local K = ns.HelperLink
assert(K and K.frame, "module and frame")
assert(K.frame.parent == nil and K.frame.strata == "TOOLTIP", "parentless, tooltip strata")
assert(not K.frame.shown, "hidden while off")

local function eq(a, b, path)
    path = path or "state"
    if type(a) ~= type(b) then error(path .. ": " .. tostring(a) .. " vs " .. tostring(b)) end
    if type(a) == "table" then
        for k, v in pairs(a) do eq(v, b[k], path .. "." .. tostring(k)) end
        for k in pairs(b) do if a[k] == nil then error(path .. "." .. tostring(k) .. " missing") end end
    elseif a ~= b then error(path .. ": " .. tostring(a) .. " vs " .. tostring(b)) end
end

-- Deterministic generator (same numbers on every Lua build: the fixture must not drift)
local seed = 12345
local function rand(n)   -- 0 .. n-1
    seed = (seed * 1103515245 + 12345) % 2147483648
    return math.floor(seed / 65536) % n
end
local function randTrigger() return { mode = rand(8), start = rand(16), finish = rand(16), force = rand(16) } end

-- Protocol v2: the helper's vectors (C:\games\WowHelper writes them) ----------------------------
assert(K.Crc8({ 49, 50, 51, 52, 53, 54, 55, 56, 57 }) == 0xF4, "CRC-8 check value")
local v2count = 0
local FIELDS = { "seq", "lmode", "lstart", "lfinish", "lforce", "rmode", "rstart", "rfinish", "rforce",
    "touch", "sound", "gain", "level", "side", "intensity", "seed", "mic", "moment", "open" }
for row in io.lines(root .. "/tests/fixtures/helperlink-v2-vectors.txt") do
    if row:sub(1, 1) ~= "#" and row:find(":") then
        local head, digits = row:match("^(.-)%s*:%s*(%d+)%s*$")
        local n, i = {}, 0
        for num in head:gmatch("%d+") do i = i + 1; n[FIELDS[i]] = tonumber(num) end
        assert(i == 19 and #digits == 34, "v2 vector line: " .. row)
        local s = { seq = n.seq, left = { mode = n.lmode, start = n.lstart, finish = n.lfinish, force = n.lforce },
            right = { mode = n.rmode, start = n.rstart, finish = n.rfinish, force = n.rforce },
            touch = n.touch, sound = n.sound, gain = n.gain, level = n.level, side = n.side,
            intensity = n.intensity, seed = n.seed, mic = n.mic, moment = n.moment, open = n.open == 1 }
        local cells, out = K.EncodeV2(s), {}
        for c = 1, #cells do out[c] = tostring(cells[c][1] * 4 + cells[c][2] * 2 + cells[c][3]) end
        assert(table.concat(out) == digits, "v2 vector: " .. row .. " got " .. table.concat(out))
        local d = assert(K.DecodeV2(cells))
        for _, f in ipairs({ "seq", "touch", "sound", "gain", "level", "side", "intensity", "seed", "mic", "moment", "open" }) do
            assert(d[f] == s[f], "v2 round trip " .. f)
        end
        assert(d.right.mode == s.right.mode and d.left.force == s.left.force, "v2 triggers")
        -- one flipped bit: refused by the CRC
        local flip = K.EncodeV2(s)
        local c = 3 + (v2count % 32)
        flip[c] = { 1 - flip[c][1], flip[c][2], flip[c][3] }
        assert(K.DecodeV2(flip) == nil, "v2 flip rejected")
        v2count = v2count + 1
    end
end
assert(v2count == 81, "81 v2 vectors: " .. v2count)

-- Fall damage (moment 92): the race and sex in the cue's seed, the helper's vectors
local fallcount = 0
for row in io.lines(root .. "/tests/fixtures/helperlink-fall-vectors.txt") do
    if row:sub(1, 1) ~= "#" and row:find(":") then
        local race, sex, head, digits = row:match("^(%d+) (%d+) : (.-)%s*:%s*(%d+)%s*$")
        race, sex = tonumber(race), tonumber(sex)
        local n, i = {}, 0
        for num in head:gmatch("%d+") do i = i + 1; n[FIELDS[i]] = tonumber(num) end
        assert(i == 19 and #digits == 34 and n.moment == 92, "fall vector line: " .. row)
        assert(K.RaceSexSeed(race, sex) == n.seed, "fall vector seed: " .. row)
        local r2, s2 = K.RaceSexOf(n.seed)
        assert(r2 == race and s2 == sex, "fall vector read back: " .. row)
        local s = { seq = n.seq, left = {}, right = {}, touch = n.touch, gain = n.gain, intensity = n.intensity,
            seed = K.RaceSexSeed(race, sex), moment = 92 }
        local cells, out = K.EncodeV2(s), {}
        for c = 1, #cells do out[c] = tostring(cells[c][1] * 4 + cells[c][2] * 2 + cells[c][3]) end
        assert(table.concat(out) == digits, "fall vector: " .. row .. " got " .. table.concat(out))
        fallcount = fallcount + 1
    end
end
assert(fallcount == 26, "26 fall vectors: " .. fallcount)

-- Emote voices (marker 99): the emote id in side/gain/intensity/level, race and sex in the seed
local emotecount = 0
for row in io.lines(root .. "/tests/fixtures/helperlink-emote-vectors.txt") do
    if row:sub(1, 1) ~= "#" and row:find(":") then
        local id, race, sex, head, digits = row:match("^(%d+) (%d+) (%d+) : (.-)%s*:%s*(%d+)%s*$")
        id, race, sex = tonumber(id), tonumber(race), tonumber(sex)
        local n, i = {}, 0
        for num in head:gmatch("%d+") do i = i + 1; n[FIELDS[i]] = tonumber(num) end
        assert(i == 19 and #digits == 34 and n.moment == K.EMOTE_MARKER and n.touch == 0 and n.sound == 0, "emote vector line: " .. row)
        local side, gain, intensity, level = K.EmoteFields(id)
        assert(side == n.side and gain == n.gain and intensity == n.intensity and level == n.level, "emote vector fields: " .. row)
        assert(K.EmoteOf(n.side, n.gain, n.intensity, n.level) == id, "emote vector read back: " .. row)
        assert(K.RaceSexSeed(race, sex) == n.seed, "emote vector seed: " .. row)
        local s = { seq = n.seq, left = {}, right = {}, touch = 0, sound = 0, side = side, gain = gain, intensity = intensity,
            level = level, seed = K.RaceSexSeed(race, sex), moment = K.EMOTE_MARKER }
        local cells, out = K.EncodeV2(s), {}
        for c = 1, #cells do out[c] = tostring(cells[c][1] * 4 + cells[c][2] * 2 + cells[c][3]) end
        assert(table.concat(out) == digits, "emote vector: " .. row .. " got " .. table.concat(out))
        emotecount = emotecount + 1
    end
end
assert(emotecount == 8, "8 emote vectors: " .. emotecount)

-- Who plays (marker 127): the character's number in side/gain/intensity, the faction in level,
-- race and sex in the seed (WoW Helper's src/who.rs writes the vectors)
local whocount = 0
for row in io.lines(root .. "/tests/fixtures/helperlink-who-vectors.txt") do
    if row:sub(1, 1) ~= "#" and row:find(":") then
        local num, f, race, sex, head, digits = row:match("^(%d+) (%d+) (%d+) (%d+) : (.-)%s*:%s*(%d+)%s*$")
        num, f, race, sex = tonumber(num), tonumber(f), tonumber(race), tonumber(sex)
        local faction = ({ [1] = "Horde", [2] = "Alliance" })[f]
        local n, i = {}, 0
        for x in head:gmatch("%d+") do i = i + 1; n[FIELDS[i]] = tonumber(x) end
        assert(i == 19 and #digits == 34 and n.moment == K.WHO_MARKER and n.touch == 0 and n.sound == 0, "who vector line: " .. row)
        local side, gain, intensity, level = K.WhoFields(num, faction)
        assert(side == n.side and gain == n.gain and intensity == n.intensity and level == n.level, "who vector fields: " .. row)
        assert(K.RaceSexSeed(race, sex) == n.seed, "who vector seed: " .. row)
        local s = { seq = n.seq, left = {}, right = {}, touch = 0, sound = 0, side = side, gain = gain, intensity = intensity,
            level = level, seed = K.RaceSexSeed(race, sex), moment = K.WHO_MARKER }
        local cells, out = K.EncodeV2(s), {}
        for c = 1, #cells do out[c] = tostring(cells[c][1] * 4 + cells[c][2] * 2 + cells[c][3]) end
        assert(table.concat(out) == digits, "who vector: " .. row .. " got " .. table.concat(out))
        whocount = whocount + 1
    end
end
assert(whocount == 8, "8 who vectors: " .. whocount)
assert(select(1, K.WhoFields(5000, "Horde")) == 15 and select(3, K.WhoFields(5000)) == 7, "who: the number capped at 1023")

-- Emote voices: a chat line to its emote, the longest wording first
do
    local list = K.EmoteLines({
        [60] = { "LAUGH", "%s laughs at %s.", "%s laughs at you.", "You laugh at %s.", "%s laughs.", "You laugh." },
        [31] = { "CRY", "%s cries on %s's shoulder.", "%s cries." },
        [97] = { "THANK", "%s thanks %s.", "%s thanks you.", "You thank %s.", "%s thanks everyone around %s.", "You thank everyone around you." },
        [1] = "not a list", x = { "BAD", "%s." },
    })
    local function of(t) return (K.EmoteOfLine(list, t)) end
    assert(of("Bob laughs.") == 60 and of("You laugh.") == 60 and of("Bob laughs at you.") == 60, "laugh lines")
    assert(of("Bob laughs at Alice.") == 60 and select(2, K.EmoteOfLine(list, "You laugh at Alice.")) == "LAUGH", "laugh at someone")
    assert(of("Bob cries on Alice's shoulder.") == 31 and of("Bob-Realm cries.") == 31, "a name with a realm, a possessive")
    assert(of("Bob thanks everyone around him.") == 97 and of("You thank everyone around you.") == 97, "thank")
    assert(of("Bob waves.") == nil and of(nil) == nil and of("(Bob laughs.)") == nil, "not a voiced line")
    assert(of("Bob.") == nil, "a non-number key is skipped")
    assert(of("100% laughs.") == 60, "magic characters in a name")
end

-- Live: switch, layout, queue -----------------------------------------------------------------
-- (the line as drawn: its textures' colours back to levels 0-7, decoded)
local function lineCells()
    local cells = {}
    for i, tex in ipairs(K.compactTextures) do
        if not tex:IsShown() then break end
        local col = tex.color
        cells[i] = { math.floor(col[1] * 7 + 0.5), math.floor(col[2] * 7 + 0.5), math.floor(col[3] * 7 + 0.5) }
    end
    return cells
end
local function line() return assert(K.DecodeCompact(lineCells())) end
-- (an event's id on screen: the sound, else the touch; 0 none)
local function ev(s) return s.sound ~= 0 and s.sound or s.touch end
local frameCount = 0
local drawn          -- the line's main fields on screen
local function render(elapsed)
    frameCount = frameCount + 1
    if K.frame.shown and K.frame.scripts.OnUpdate then K.frame.scripts.OnUpdate(K.frame, elapsed or 1 / 144) end
    drawn = line().state
end
local realDraw = K.DrawCompact

assert(K.Play("thump") == false, "Play ignored while off")
K.SetEnabled(true)
assert(K.Enabled() and GamepadCompanionHapticsDB.link.on == true and GamepadCompanionHapticsDB.engine == true, "saved, others kept")
assert(K.frame.shown, "shown while on")
-- pixel-exact size: 1 physical px at 1440p = 768 / 1440 units; room for the longest line
local unit = 768 / 1440
assert(math.abs(K.frame.width - unit * K.COMPACT_MAX) < 1e-9 and math.abs(K.frame.height - unit) < 1e-9, "strip size")
assert(K.frame.points[1][1] == "BOTTOMLEFT" and K.frame.points[1][4] == 0 and K.frame.points[1][5] == 0, "bottom-left")
-- the cell textures got their colours: the first is magenta, the line 17 cells with no row
local tex1 = K.compactTextures[1]
assert(tex1.color[1] == 1 and tex1.color[2] == 0 and tex1.color[3] == 1, "marker drawn")
assert(#lineCells() == 17 and not K.compactTextures[18]:IsShown(), "17 cells, the rest hidden")
-- a redraw of the same line touches no cell; a changed line only the cells that changed
do
    local sets, set = 0, methods.SetColorTexture
    methods.SetColorTexture = function(self, ...) sets = sets + 1; return set(self, ...) end
    local cells = K.EncodeCompact(K.CompactParts())
    K.DrawCompact(cells); sets = 0
    K.DrawCompact(cells)
    assert(sets == 0, "the same line again: no cell set")
    local other = {}
    for i, c in ipairs(cells) do other[i] = { c[1], c[2], c[3] } end
    other[9] = { (other[9][1] + 1) % 8, other[9][2], other[9][3] }
    K.DrawCompact(other)
    assert(sets == 1 and math.floor(K.compactTextures[9].color[1] * 7 + 0.5) == other[9][1], "one cell changed: one set")
    other[#other] = nil
    K.DrawCompact(other)
    assert(not K.compactTextures[#cells]:IsShown() and K.compactTextures[#cells - 1]:IsShown(), "a cell shorter: the last hidden")
    K.DrawCompact(cells)
    assert(#lineCells() == #cells, "back as it was")
    methods.SetColorTexture = set
end
K.frame:SetScale(2); K.Layout()
assert(math.abs(K.frame.height - unit / 2) < 1e-9, "effective scale")
K.frame:SetScale(1); K.Layout()

-- queue: five events at once, a 144 fps client; each must stay >= 3 frames and >= 50 ms
for _, name in ipairs({ "micro_tap", "thump", "chime", "error", "landing_hard" }) do
    assert((K.CLIPS[name] and K.Play or K.PlaySound)(name, 5), name)
end
local runs, last, startSeq = {}, nil, K.state.seq
for _ = 1, 200 do
    render(1 / 144)
    if ev(drawn) ~= 0 then
        if last and last.seq == drawn.seq then
            runs[#runs].frames = runs[#runs].frames + 1
        else
            runs[#runs + 1] = { seq = drawn.seq, event = ev(drawn), gain = drawn.gain, frames = 1 }
        end
    end
    last = drawn
end
assert(#runs == 5, "five events shown: " .. #runs)
local ids = { K.CLIPS.micro_tap, K.CLIPS.thump, K.SOUNDS.chime, K.SOUNDS.error, K.CLIPS.landing_hard }
for i, r in ipairs(runs) do
    assert(r.event == ids[i] and r.gain == 5, "order")
    assert(r.seq == (startSeq + i) % 16, "seq increments")
    assert(r.frames >= 3 and r.frames / 144 >= 0.05 - 1e-9, "shown long enough: " .. r.frames)
end
assert(ev(drawn) == 0 and drawn.seq == (startSeq + 5) % 16, "cleared after, seq kept")
-- slow client (30 fps): still >= 3 frames
assert(K.Play(K.CLIPS.crackle))
local n = 0
for _ = 1, 10 do render(1 / 30); if ev(drawn) == K.CLIPS.crackle then n = n + 1 end end
assert(n == 3, "3 frames at 30 fps: " .. n)
-- triggers are continuous state, no event
local seqBefore = K.state.seq
K.SetTrigger("R2", "resist", 3, 0, 9)
K.SetTrigger("left", K.MODES.weapon, 4, 8, 12)
render(1 / 60)
assert(drawn.seq == seqBefore and ev(drawn) == 0, "trigger change is no event")
assert(drawn.right.mode == 1 and drawn.right.start == 3 and drawn.right.force == 9, "right trigger")
assert(drawn.left.mode == 3 and drawn.left.finish == 8, "left trigger")
-- unchanged: no redraw
local redraws = 0
K.DrawCompact = function(cells) redraws = redraws + 1; realDraw(cells) end
K.SetTrigger("R2", "resist", 3, 0, 9)
render(1 / 60); render(1 / 60)
assert(redraws == 0, "no redraw when unchanged")
K.DrawCompact = realDraw
-- queue cap
for _ = 1, 20 do K.Play(1) end
assert(#K.queue == K.QUEUE_MAX, "queue capped")
-- off: hidden, queue and triggers cleared
K.SetEnabled(false)
assert(not K.frame.shown and #K.queue == 0 and K.state.right.mode == 0, "off clears")
assert(GamepadCompanionHapticsDB.link.on == false, "saved off")
-- names: ids unique, clips 1-127, sounds 128-255
local seen = {}
for name, id in pairs(K.CLIPS) do assert(id >= 1 and id <= 127 and not seen[id], name); seen[id] = true end
for name, id in pairs(K.SOUNDS) do assert(id >= 128 and id <= 255 and not seen[id], name); seen[id] = true end

-- Live: touch and sound apart, HD feels, the mic (the line's main fields: v2's)
K.SetEnabled(true)
local function renderV2(elapsed)
    if K.frame.scripts.OnUpdate then K.frame.scripts.OnUpdate(K.frame, elapsed or 1 / 144) end
    return line().state
end
local d0 = renderV2()
-- the id spaces never mix: a sound never through Play, a library sound (1000) as a sound
assert(K.Play("chime") == false and K.Play(1000) == false and K.Play(300) == false, "Play: clips only")
assert(K.PlaySound("chime", 3) and K.Play("thump", 6) and K.PlayFeel(300, 7, -1, 6))
assert(K.PlayFeel(12) == false, "HD feels from 128")
local seen2, prev = {}, d0
for _ = 1, 100 do
    local d = renderV2()
    if d.seq ~= prev.seq then seen2[#seen2 + 1] = d end
    prev = d
end
assert(#seen2 == 3, "three cues: " .. #seen2)
assert(seen2[1].sound == K.SOUNDS.chime and seen2[1].touch == 0 and seen2[1].gain == 3, "a sound: sound field only")
assert(seen2[2].touch == K.CLIPS.thump and seen2[2].sound == 0 and seen2[2].gain == 6, "a clip: touch field")
assert(seen2[3].touch == 300 and seen2[3].side == 1 and seen2[3].intensity == 6 and seen2[3].gain == 7, "an HD feel, left")
assert(K.PlaySound(1000, 5, 52), "a library sound")
local lib
for _ = 1, 30 do
    local d = renderV2()
    if d.seq ~= prev.seq then lib = d end
    prev = d
end
assert(lib and lib.sound == 1000 and lib.touch == 0 and lib.gain == 5 and lib.moment == 52, "library sound: the sound field")
assert(prev.touch == 0 and prev.sound == 0, "cleared after")
-- a moment's cue: HD feel and sound together, its number, open
assert(K.Cue({ moment = 42, touch = 300, sound = 900, gain = 5, open = true }))
assert(K.Cue({ moment = 1 }) == false, "nothing to play")
assert(K.Cue({ moment = 7, open = true }), "open alone")
local cues = {}
for _ = 1, 100 do
    local d = renderV2()
    if d.seq ~= prev.seq then cues[#cues + 1] = d end
    prev = d
end
assert(#cues == 2, "two moment cues: " .. #cues)
assert(cues[1].moment == 42 and cues[1].open and cues[1].touch == 300 and cues[1].sound == 900, "moment, open, both")
assert(cues[2].moment == 7 and cues[2].open and cues[2].touch == 0, "open alone")
assert(prev.moment == 0 and not prev.open, "moment cleared after")
-- Fall damage: its seed (race and sex) on screen as sent; Hush drops it (the yell is a sound)
assert(K.Cue({ moment = 92, touch = 300, seed = K.RaceSexSeed(8, 3) }))
local fallCue
for _ = 1, 50 do
    local d = renderV2()
    if d.seq ~= prev.seq then fallCue = d end
    prev = d
end
assert(fallCue and fallCue.moment == 92 and fallCue.seed == 136, "the fall's seed: " .. tostring(fallCue and fallCue.seed))
-- Who plays: a marker on screen as sent (an Undead man of the Horde, character 3)
assert(K.Who(3, "Horde", 5, 2), "who: queued")
local whoSeen
for _ = 1, 50 do
    local d = renderV2()
    if d.seq ~= prev.seq and d.moment == K.WHO_MARKER then whoSeen = d end
    prev = d
end
assert(whoSeen and whoSeen.side == 3 and whoSeen.gain == 0 and whoSeen.level == 1 and whoSeen.seed == 5 and whoSeen.touch == 0
    and whoSeen.sound == 0, "who on screen")
-- (with the speaker's master: 128 + percent in touch, on screen as sent; under 128 a marker
-- keeps no touch, and the master never reached WoW Helper, 2026-11-22)
assert(K.Who(3, "Horde", 5, 2, 0.7), "who with the master: queued")
whoSeen = nil
for _ = 1, 50 do
    local d = renderV2()
    if d.seq ~= prev.seq and d.moment == K.WHO_MARKER then whoSeen = d end
    prev = d
end
assert(whoSeen and whoSeen.touch == 198 and whoSeen.side == 3, "the master on screen: " .. tostring(whoSeen and whoSeen.touch))
do
    local stack = ns.Stack
    ns.Stack = { Is = function(k) return k == "hush" end }
    assert(K.Cue({ moment = 92, touch = 300, seed = 136 }) and K.queue[#K.queue].seed == nil, "hushed: no race and sex")
    ns.Stack = stack
    for _ = 1, 50 do prev = renderV2() end
end
K.SetMic("pulse")
local dm = renderV2()
assert(dm.mic == K.MIC.pulse and dm.seq == prev.seq, "mic: a state, no cue")
-- the trigger row (WoW Helper docs/TRIGGERS.md): the vector pinned in protocol2.rs too
do
    local cells = K.EncodeTrigRow({ left = { shape = 12, value = 0.35, count = 0 }, right = { shape = 1023, value = nil, count = 15 } })
    local t = {}
    for i, c in ipairs(cells) do t[i] = c[1] * 4 + c[2] * 2 + c[3] end
    assert(table.concat(t, " ") == "4 0 3 0 0 6 1 0 1 7 7 7 7 7 7 7 7 6 0", "trigger row vector: " .. table.concat(t, " "))
    local d = K.DecodeTrigRow(cells)
    assert(d.left.shape == 12 and d.left.value == 0.35 and d.right.shape == 1023 and d.right.value == nil and d.right.count == 15, "decoded")
    for k = 2, #cells do
        for ch = 1, 3 do
            local bad = {}
            for i, c in ipairs(cells) do bad[i] = { c[1], c[2], c[3] } end
            bad[k][ch] = 1 - bad[k][ch]
            assert(K.DecodeTrigRow(bad) == nil, "a flipped bit is caught: cell " .. k)
        end
    end
    -- drawn only while a trigger holds a shape; redrawn when a value moves by 1/100
    K.SetTrigRow({ left = { shape = 0 }, right = { shape = 0 } })
    assert(K.trig == nil, "no shape: no row")
    K.SetTrigRow({ right = { shape = 6, value = 0.401 } })
    local first = K.trig
    K.SetTrigRow({ right = { shape = 6, value = 0.403 } })
    assert(K.trig == first, "under 1/100: unchanged")
    K.SetTrigRow({ right = { shape = 6, value = 0.42 } })
    assert(K.trig ~= first and K.trig.right.value == 0.42, "moved: redrawn")
    K.SetTrigRow(nil)
    assert(K.trig == nil, "cleared")
end
-- the trigger row: WoW Helper's generated vectors (tests/fixtures, written by its protocol2.rs)
local trigcount = 0
for row in io.lines(root .. "/tests/fixtures/helperlink-trigger-vectors.txt") do
    if row:sub(1, 1) ~= "#" and row:find(":") then
        local head, digits = row:match("^(.-)%s*:%s*(%d+)%s*$")
        local v = {}
        for num in head:gmatch("%d+") do v[#v + 1] = tonumber(num) end
        local function pick(shape, value, count) return { shape = shape, value = value <= 100 and value / 100 or nil, count = count } end
        local r = { left = pick(v[1], v[2], v[3]), right = pick(v[4], v[5], v[6]) }
        local cells, out = K.EncodeTrigRow(r), {}
        for c = 1, #cells do out[c] = tostring(cells[c][1] * 4 + cells[c][2] * 2 + cells[c][3]) end
        assert(#cells == 19 and table.concat(out) == digits, "trigger vector: " .. row .. " got " .. table.concat(out))
        local d = assert(K.DecodeTrigRow(cells), "decoded: " .. row)
        for _, side in ipairs({ "left", "right" }) do
            assert(d[side].shape == r[side].shape and d[side].count == r[side].count and d[side].value == r[side].value, "round trip " .. side .. ": " .. row)
        end
        trigcount = trigcount + 1
    end
end
assert(trigcount == 61, "61 trigger vectors: " .. trigcount)

-- Fishing (WoW Helper's src/fishing.rs): the cues of moments 93-95 as any cue, and the trigger
-- rows WoW Helper plays while the line is out (R2 one of shapes 18-21, L2 the addon's)
do
    local C = { fishLand = 93, fishBite = 94, fishCatch = 95 }
    local SHAPES = { flick = 18, tug = 19, reel = 20, line = 21 }
    local cues, trigs = 0, 0
    for row in io.lines(root .. "/tests/fixtures/helperlink-fishing-vectors.txt") do
        local key, head, digits = row:match("^cue (%w+) : (.-)%s*:%s*(%d+)%s*$")
        if key then
            local n, i = {}, 0
            for num in head:gmatch("%d+") do i = i + 1; n[FIELDS[i]] = tonumber(num) end
            assert(i == 19 and n.moment == C[key], "fishing cue: " .. row)
            local s = { seq = n.seq, left = {}, right = {}, touch = n.touch, gain = n.gain, intensity = n.intensity,
                seed = n.seed, moment = n.moment }
            local cells, out = K.EncodeV2(s), {}
            for c = 1, #cells do out[c] = tostring(cells[c][1] * 4 + cells[c][2] * 2 + cells[c][3]) end
            assert(table.concat(out) == digits, "fishing cue: " .. row .. " got " .. table.concat(out))
            cues = cues + 1
        end
        local shape, thead, tdigits = row:match("^trig (%w+) : (.-)%s*:%s*(%d+)%s*$")
        if shape then
            local v = {}
            for num in thead:gmatch("%d+") do v[#v + 1] = tonumber(num) end
            assert(v[4] == SHAPES[shape], "fishing trigger shape: " .. row)
            local d = assert(K.DecodeTrigRow((function()
                local cells = {}
                for ch in tdigits:gmatch("%d") do
                    local x = tonumber(ch)
                    cells[#cells + 1] = { math.floor(x / 4) % 2, math.floor(x / 2) % 2, x % 2 }
                end
                return cells
            end)()), "fishing trigger row decodes: " .. row)
            assert(d.right.shape == SHAPES[shape] and d.right.value == nil and d.left.shape == v[1], "fishing trigger row: " .. row)
            trigs = trigs + 1
        end
    end
    assert(cues == 3 and trigs == 8, "fishing vectors: " .. cues .. " cues, " .. trigs .. " trigger rows")
end

-- Mining (WoW Helper's src/mining.rs): the addon's row with the Pickaxe (22) on R2 while R2
-- mines, and the row WoW Helper plays at a strike (R2 the Strike, 23; L2 the addon's)
do
    local SHAPES = { pick = 22, kick = 23 }
    local trigs = 0
    for row in io.lines(root .. "/tests/fixtures/helperlink-mining-vectors.txt") do
        local shape, thead, tdigits = row:match("^trig (%w+) : (.-)%s*:%s*(%d+)%s*$")
        if shape then
            local v = {}
            for num in thead:gmatch("%d+") do v[#v + 1] = tonumber(num) end
            assert(v[4] == SHAPES[shape], "mining trigger shape: " .. row)
            local r = { left = { shape = v[1], value = v[2] <= 100 and v[2] / 100 or nil, count = v[3] }, right = { shape = v[4] } }
            local cells, out = K.EncodeTrigRow(r), {}
            for c = 1, #cells do out[c] = tostring(cells[c][1] * 4 + cells[c][2] * 2 + cells[c][3]) end
            assert(table.concat(out) == tdigits, "mining trigger row: " .. row .. " got " .. table.concat(out))
            local d = assert(K.DecodeTrigRow(cells), "mining trigger row decodes: " .. row)
            assert(d.right.shape == SHAPES[shape] and d.right.value == nil and d.left.shape == v[1], "mining trigger row: " .. row)
            trigs = trigs + 1
        end
    end
    assert(trigs == 4, "mining vectors: " .. trigs .. " trigger rows")
    -- (TriggerStack knows both by heart, the same ids and words as WoW Helper's triggers.txt)
    local ts = io.open(root .. "/TriggerStack.lua"):read("*a")
    assert(ts:find('%[22%] = { key = "pick"') and ts:find('%[23%] = { key = "kick"'), "TriggerStack's presets 22 pick, 23 kick")
end

-- HD off on light row bit 3 (WoW Helper's HD-RELEASE.md): in the CRC, both versions; a row
-- drawn even without lights while HD is off
do
    for _, v in ipairs({ 0, 1 }) do
        local row = K.DecodeLight(K.EncodeLight({ version = v, hold = 3, hdOff = true }))
        assert(row and row.hdOff == true and row.hold == 3, "hdOff round trip, version " .. v)
        row = K.DecodeLight(K.EncodeLight({ version = v, hold = 3 }))
        assert(row and row.hdOff == false, "HD on: bit 3 clear, version " .. v)
    end
    local light = K.light
    K.light = nil
    local hd = true
    ns.HelperCues = { HDMode = function() return hd and "auto" or "off" end }
    assert(K.LightRow() == nil, "HD on, no lights: no row")
    hd = false
    local r = K.LightRow()
    assert(r and r.hdOff == true and K.DecodeLight(K.EncodeLight(r)).hdOff == true, "HD off, no lights: a bare row says so")
    K.light = { version = 1, hold = 5 }
    assert(K.LightRow().hdOff == true and K.LightRow().hold == 5, "HD off with lights: their row, bit 3 set")
    hd = true
    assert(K.LightRow().hdOff == nil, "HD back on: bit clear")
    K.light, ns.HelperCues = light, nil
    print("PASS: HD off on the light row's bit 3")
end

-- The strip's old choices (Lab's Strip and Cell size, the v1 strip) are gone: their saved values
-- cleared at load, the link's switch kept; the line as ever, 1 px cells
do
    local saved = GamepadCompanionHapticsDB
    GamepadCompanionHapticsDB = { link = { on = true, strip = "stacked", cell = 4, v1 = true, v1Cleared = true } }
    K.frame.scripts.OnEvent(K.frame, "ADDON_LOADED", "GamepadCompanion")
    local l = GamepadCompanionHapticsDB.link
    assert(l.on == true and l.strip == nil and l.cell == nil and l.v1 == nil and l.v1Cleared == nil, "old strip settings cleared, the switch kept")
    assert(K.frame.shown and math.abs(K.frame.height - 768 / 1440) < 1e-9, "the line, 1 px cells")
    assert(#lineCells() == 17 and lineCells()[2][1] == 7 and lineCells()[2][2] == 7, "the compact line (yellow second)")
    K.SetEnabled(false)
    GamepadCompanionHapticsDB = saved
    print("PASS: the old strip settings (layout, cell size, v1) cleared at load")
end

-- The spell row (WoW Helper's reader, same contract): 13 cells, blue first, 36 bits LE: seq 0-3,
-- phase 4-5, spell id 6-25, spare 26-27, CRC-8 (0x07, init 0) over bits 0-27 at 28-35; in the line
-- only while WowHelperData.spellRow
do
    -- (an independent CRC: the 28 bits as bytes, LSB first, the last padded with zeros)
    local function bxor(a, b)
        local r, m = 0, 1
        while a > 0 or b > 0 do
            if a % 2 ~= b % 2 then r = r + m end
            a, b, m = math.floor(a / 2), math.floor(b / 2), m * 2
        end
        return r
    end
    local function crc28(seq, phase, id)
        local v = seq + phase * 16 + id * 64
        local crc = 0
        for _ = 1, 4 do
            crc = bxor(crc, v % 256)
            v = math.floor(v / 256)
            for _ = 1, 8 do
                if crc >= 128 then crc = bxor((crc * 2) % 256, 7) else crc = (crc * 2) % 256 end
            end
        end
        return crc
    end
    local function bitsOf(cells)
        local bits = {}
        for c = 2, #cells do for k = 1, 3 do bits[#bits + 1] = cells[c][k] end end
        return bits
    end
    local function num(bits, from, n)
        local v = 0
        for i = n - 1, 0, -1 do v = v * 2 + bits[from + i + 1] end
        return v
    end
    -- a known vector, field by field
    local cells = K.EncodeSpellRow({ seq = 5, phase = 1, id = 133 })
    assert(#cells == 13 and cells[1][1] == 0 and cells[1][2] == 0 and cells[1][3] == 1, "13 cells, blue first")
    local bits = bitsOf(cells)
    assert(#bits == 36 and num(bits, 0, 4) == 5 and num(bits, 4, 2) == 1 and num(bits, 6, 20) == 133
        and num(bits, 26, 2) == 0, "fields little-endian at 0, 4, 6, 26")
    assert(num(bits, 28, 8) == crc28(5, 1, 133), "CRC-8 over bits 0-27: " .. num(bits, 28, 8) .. " " .. crc28(5, 1, 133))
    -- round trips; a flipped bit rejected
    local rejected, n = 0, 0
    for _, id in ipairs({ 0, 1, 133, 2050, 19750, 1048575 }) do
        for phase = 0, 3 do
            for _, seq in ipairs({ 0, 7, 15 }) do
                local c = K.EncodeSpellRow({ seq = seq, phase = phase, id = id })
                local d = assert(K.DecodeSpellRow(c), "decoded")
                assert(d.seq == seq and d.phase == phase and d.id == id, "round trip " .. id)
                assert(num(bitsOf(c), 28, 8) == crc28(seq, phase, id), "crc " .. id)
                n = n + 1
                local flip = c[2 + (id + phase + seq) % 12]
                local k = 1 + (seq % 3)
                flip[k] = 1 - flip[k]
                if not K.DecodeSpellRow(c) then rejected = rejected + 1 end
            end
        end
    end
    assert(n == 72 and rejected == 72, "every flip rejected: " .. rejected)
    assert(select(2, K.DecodeSpellRow(K.EncodeTrigRow({}))) == "marker", "a trigger row is not a spell row")
    -- (past 20 bits: phase only)
    assert(K.DecodeSpellRow(K.EncodeSpellRow({ seq = 1, phase = 2, id = 1311676 })).id == 0, "an id past 20 bits: 0")

    -- the line: gated on spellRow, with its cue
    local t = 100
    GetTime = function() return t end
    K.SetEnabled(true)
    K.MarkDirty()
    K.Step(0)
    assert(line().spell == nil, "WoW Helper hasn't said it reads it: no row")
    WowHelperData = { spellRow = true }
    K.MarkDirty()
    K.Step(0)
    assert(line().spell, "spellRow: in the line")
    -- (a spell event with a cue in the same frame: on screen with that cue)
    while #K.queue > 0 do K.Step(1) end
    for _ = 1, 10 do K.Step(1) end
    t = t + 1
    assert(K.Cue({ moment = 72, touch = 200 }), "a cue")
    local ev = K.SpellEvent(K.SPELL_CASTING, 133)
    assert(K.queue[#K.queue].spell == ev, "the spell event goes with the cue of its frame")
    t = t + 0.02
    K.Step(0.02)
    local d = line()
    assert(d.spell.phase == 1 and d.spell.id == 133 and d.spell.seq == ev.seq and d.state.moment == 72, "drawn with its cue")
    -- (the event first, the cue after, same frame: still together)
    for _ = 1, 10 do t = t + 0.1; K.Step(0.1) end
    local ev2 = K.SpellEvent(K.SPELL_RELEASED, 133)
    assert(K.Cue({ moment = 73, sound = 5 }) and K.queue[#K.queue].spell == ev2, "the cue after, same frame")
    -- (no cue that frame: on its own, the next frame)
    for _ = 1, 10 do t = t + 0.1; K.Step(0.1) end
    local ev3 = K.SpellEvent(K.SPELL_STOPPED, 0)
    t = t + 0.02
    K.Step(0.02)
    assert(K.spell == ev3 and ev3.seq == (ev2.seq + 1) % 16, "on its own, seq + 1")
    assert(line().spell.seq == ev3.seq and line().spell.phase == 3, "in the line")
    -- (WoW Helper drops it: no row)
    WowHelperData.spellRow = nil
    K.MarkDirty()
    K.Step(0)
    assert(line().spell == nil, "no spell row")
    WowHelperData = nil
    K.SetEnabled(false)
    GetTime = nil
    print("PASS: spell row: 13 cells, CRC, round trips, in the line, gated on spellRow, with its cue")
end

-- The map row (WoW Helper's node compass, same contract): 28 cells, white first; WoW Helper's
-- vectors (tests/fixtures/helperlink-map-vectors.txt, written by its protocol2.rs); in the line
-- only while WowHelperData.mapRow is 2
local mapcount = 0
do
    for row in io.lines(root .. "/tests/fixtures/helperlink-map-vectors.txt") do
        row = row:gsub("\r$", "")
        if row ~= "" and not row:match("^#") then
            local f, digits = row:match("^(.-) : (%d+)$")
            local v = {}
            for n in f:gmatch("%d+") do v[#v + 1] = tonumber(n) end
            local m = { facing = v[1], x = v[2], y = v[3], radius = v[4], yards = v[5], rotates = v[6] == 1, tracking = v[7],
                camera = v[8] < 1024 and v[8] or nil }
            local cells = K.EncodeMapRow(m)
            local got = {}
            for i, c in ipairs(cells) do got[i] = tostring(c[1] * 4 + c[2] * 2 + c[3]) end
            assert(table.concat(got) == digits, "map vector " .. row .. " -> " .. table.concat(got))
            local d = assert(K.DecodeMapRow(cells))
            for _, k in ipairs({ "facing", "x", "y", "radius", "yards", "rotates", "tracking", "camera" }) do
                assert(d[k] == m[k], "map round trip " .. k)
            end
            -- every bit flip rejected (but the spare bits 70-71 and 80: read past)
            for c = 2, 28 do
                for k = 1, 3 do
                    local bit = (c - 2) * 3 + k - 1
                    if bit == 70 or bit == 71 or bit == 80 then break end
                    cells[c][k] = 1 - cells[c][k]
                    assert(not K.DecodeMapRow(cells), "flip " .. c .. "," .. k)
                    cells[c][k] = 1 - cells[c][k]
                end
            end
            mapcount = mapcount + 1
        end
    end
    assert(mapcount >= 60, "map vectors: " .. mapcount)
    local sp = K.EncodeSpellRow({}); for i = 14, 28 do sp[i] = { 0, 0, 0 } end
    assert(select(2, K.DecodeMapRow(sp)) == "marker", "a spell row is not a map row")

    K.SetEnabled(true)
    local m = { facing = 256, x = 1800, y = 120, radius = 70, yards = 467, rotates = false, tracking = 1 }
    K.SetMap(m)
    K.MarkDirty()
    K.Step(0)
    local function drawn() return line().map end
    assert(drawn() == nil, "WoW Helper hasn't said it reads it: no row")
    WowHelperData = { mapRow = true }
    K.MarkDirty()
    K.Step(0)
    assert(drawn() == nil, "an older WoW Helper (version 0 rows): no row")
    WowHelperData = { mapRow = 2 }
    K.MarkDirty()
    K.Step(0)
    assert(drawn() and drawn().facing == 256 and drawn().x == 1800, "mapRow: in the line, as set")
    K.SetMap({ facing = 300, x = 1800, y = 120, radius = 70, yards = 467, rotates = false, tracking = 1 })
    K.Step(0)
    assert(drawn().facing == 300 and drawn().camera == nil, "a turn redraws")
    K.SetMap({ facing = 300, x = 1800, y = 120, radius = 70, yards = 467, rotates = false, tracking = 1, camera = 40 })
    K.Step(0)
    assert(drawn().camera == 40, "the camera")
    -- no map (tracking off): no row
    K.SetMap(nil)
    K.Step(0)
    assert(drawn() == nil, "no map row")
    WowHelperData = nil
    K.SetEnabled(false)
    print("PASS: map row: 28 cells, " .. mapcount .. " vectors, flips rejected, in the line, gated on mapRow 2")
end

-- The node row (NodeSense.lua): 54 cells, cyan first, six named dots at most; every bit flip
-- rejected; in the line only with the map row and WowHelperData.nodeRow = 1
do
    local nodes = { { dx = -127, dy = 127, kind = 6, wanted = true, gatherable = true },
        { dx = 0, dy = 0, kind = 32, wanted = false, gatherable = true },
        { dx = 40, dy = -3, kind = 13, wanted = true, gatherable = false } }
    local cells = K.EncodeNodeRow(nodes)
    assert(#cells == 54 and cells[1][1] == 0 and cells[1][2] == 1 and cells[1][3] == 1, "54 cells, cyan first")
    local d = assert(K.DecodeNodeRow(cells))
    assert(#d == 3, "three dots")
    for i, n in ipairs(nodes) do
        for _, k in ipairs({ "dx", "dy", "kind", "wanted", "gatherable" }) do assert(d[i][k] == n[k], "node round trip " .. i .. " " .. k) end
    end
    for c = 2, 54 do
        for k = 1, 3 do
            local bit = (c - 2) * 3 + k - 1
            if bit >= 157 then break end
            cells[c][k] = 1 - cells[c][k]
            assert(not K.DecodeNodeRow(cells), "node flip " .. c .. "," .. k)
            cells[c][k] = 1 - cells[c][k]
        end
    end
    local seven = {}
    for i = 1, 7 do seven[i] = { dx = i, dy = -i, kind = i } end
    assert(#assert(K.DecodeNodeRow(K.EncodeNodeRow(seven))) == 6, "six at most")
    assert(#assert(K.DecodeNodeRow(K.EncodeNodeRow({}))) == 0, "none: an empty row")
    assert(select(2, K.DecodeNodeRow(K.EncodeMapRow({}))) ~= nil, "a map row is not a node row")

    K.SetEnabled(true)
    local function drawn() return line().node end
    K.SetMap({ facing = 0, x = 1800, y = 120, radius = 70, yards = 467, rotates = false, tracking = 1 })
    K.SetNodes(nodes)
    WowHelperData = { mapRow = 2 }
    K.MarkDirty(); K.Step(0)
    assert(drawn() == nil, "WoW Helper hasn't said it reads it: no node row")
    WowHelperData = { mapRow = 2, nodeRow = 1 }
    K.MarkDirty(); K.Step(0)
    assert(drawn() and drawn()[1].kind == 6 and drawn()[3].gatherable == false, "nodeRow 1: in the line, as set")
    K.SetNodes({ { dx = 5, dy = 5, kind = 4 } })
    K.Step(0)
    assert(#drawn() == 1 and drawn()[1].kind == 4, "changed: redrawn")
    K.SetMap(nil)
    K.Step(0)
    assert(drawn() == nil, "no map row: no node row")
    K.SetNodes(nil)


    -- version 2 (WowHelperData.nodeRow = 2): each kind's choice, drawn with no dots too
    local p = { mode = { [0] = 2, [5] = 1 }, gatherable = { [9] = false } }
    local v2 = assert(K.DecodeNodeRow(K.EncodeNodeRow({}, p)))
    assert(#v2 == 0 and v2.prefs.mode[0] == 2 and v2.prefs.mode[5] == 1 and v2.prefs.mode[3] == 0, "v2: the modes")
    assert(v2.prefs.gatherable[9] == false and v2.prefs.gatherable[0] == true, "v2: gatherable")
    assert(#assert(K.DecodeNodeRow(K.EncodeNodeRow(seven, p))) == 4, "v2: four dots at most")
    local c = K.EncodeNodeRow({}, p)
    local function bit(i) return c[2 + math.floor(i / 3)][i % 3 + 1] end
    assert(bit(0) == 0 and bit(1) == 1, "version 2")
    assert(bit(101) == 0 and bit(102) == 1 and bit(103) == 1, "Copper: mute, gatherable (as WoW Helper reads it)")
    assert(bit(116) == 1 and bit(117) == 0, "Mithril: track")
    assert(bit(101 + 27 + 2) == 0, "Rich Thorium: not gatherable")
    assert(K.NodeSlot(6) == 5 and K.NodeSlot(32) == 13 and K.NodeSlot(48) == 14 and K.NodeSlot(0) == nil, "slots")
    assert(K.NodeSlot(14) == 13 and K.NodeSlot(42) == 13 and K.NodeSlot(43) == nil, "every herb: the herbs' slot")
    local chosen = p
    ns.NodeSense = { Prefs = function() return chosen end }
    WowHelperData = { mapRow = 2, nodeRow = 2 }
    K.SetMap({ facing = 3, x = 1800, y = 120, radius = 70, yards = 467, rotates = false, tracking = 1 })
    K.Step(0)
    local d2 = drawn()
    assert(d2 and #d2 == 0 and d2.prefs.mode[5] == 1 and d2.prefs.mode[0] == 2, "nodeRow 2: drawn with no dots, the choices")
    chosen = { mode = {}, gatherable = {} }
    K.SetMap({ facing = 3, x = 1800, y = 120, radius = 70, yards = 467, rotates = false, tracking = 1 })
    K.Step(0)
    assert(drawn().prefs.mode[5] == 0, "a new choice: redrawn (the map unchanged)")
    K.SetMap(nil)
    K.Step(0)
    ns.NodeSense = nil
    WowHelperData = nil
    K.SetEnabled(false)
    print("PASS: node row: 54 cells, flips rejected, in the line, gated on nodeRow 1 and the map row")
end

-- Ultrawide: the line in physical pixels at any width, height and UI scale. The frame's units
-- turned back into pixels (units * effective scale * height / 768) must be whole 1 px cells from
-- the bottom-left corner; the width never enters. The map row's centre past 4095 (5120 px wide)
-- rides on bits 70-71.
local uwcount = 0
do
    local ct = K.compactTextures
    assert(#ct == K.COMPACT_MAX, "the line's textures")
    for _, wh in ipairs({ { 3440, 1440 }, { 2560, 1080 }, { 5120, 1440 }, { 1920, 1080 }, { 3840, 2160 } }) do
        physW, physH = wh[1], wh[2]
        for _, eff in ipairs({ 0.64, 0.9, 1, 1.15 }) do
            K.frame:SetScale(eff)
            K.Layout()
            local px = eff * physH / 768   -- frame units -> physical pixels
            local function whole(v, want, what)
                assert(math.abs(v * px - want) < 1e-3, what .. ": " .. v * px .. " px, want " .. want
                    .. " (" .. physW .. "x" .. physH .. " scale " .. eff .. ")")
            end
            assert(K.frame.points[1][1] == "BOTTOMLEFT" and K.frame.points[1][4] == 0 and K.frame.points[1][5] == 0, "bottom-left")
            whole(K.frame.height, 1, "strip height")
            whole(K.frame.width, K.COMPACT_MAX, "strip width")
            for i, tex in ipairs(ct) do
                whole(tex.width, 1, "cell width")
                whole(tex.height, 1, "cell height")
                whole(tex.points[1][4], i - 1, "cell " .. i .. " x")
                assert(tex.points[1][5] == 0, "one line: cell " .. i)
            end
            uwcount = uwcount + 1
        end
    end
    -- the minimap's centre on a 5120 px wide screen
    for _, xy in ipairs({ { 4990, 140 }, { 4096, 4096 }, { 8191, 8191 }, { 4095, 1439 } }) do
        local d = assert(K.DecodeMapRow(K.EncodeMapRow({ x = xy[1], y = xy[2], radius = 131, yards = 467, tracking = 1 })))
        assert(d.x == xy[1] and d.y == xy[2], "map row x/y " .. xy[1] .. "," .. xy[2])
    end
    assert(K.DecodeMapRow(K.EncodeMapRow({ x = 9000, y = 140 })).x == 8191, "x clamps at 8191")
    -- and in the line
    WowHelperData = { spellRow = true, mapRow = 2 }
    K.SetEnabled(true)
    K.SetMap({ facing = 1, x = 4990, y = 140, radius = 131, yards = 467, rotates = false, tracking = 1 })
    K.Step(0)
    assert(K.map.x == 4990 and line().map.x == 4990, "kept, in the line")
    K.SetMap(nil)
    K.SetEnabled(false)
    WowHelperData = nil
    physW, physH = 2560, 1440
    K.frame:SetScale(1)
    K.Layout()
    print("PASS: ultrawide: " .. uwcount .. " screen x scale layouts pixel-exact, 1 px cells; map row x past 4095")
end

K.SetEnabled(false)

-- a fresh install: the link starts on once WoW Helper's data addon is here; off stays off
do
    local saved, data = GamepadCompanionHapticsDB, WowHelperData
    GamepadCompanionHapticsDB, WowHelperData = {}, nil
    K.AutoOn()
    assert(not K.Enabled(), "fresh, no helper: off")
    WowHelperData = {}
    assert(not K.Enabled(), "only at load")
    K.AutoOn()
    assert(K.Enabled(), "fresh, helper data: on")
    K.SetEnabled(false)
    K.AutoOn()
    assert(not K.Enabled(), "turned off: stays off")
    GamepadCompanionHapticsDB, WowHelperData = saved, data
end

-- The hold value: n 0-10 in the line's header, only while the link is on and WoW Helper reads it
do
    local data, db = WowHelperData, GamepadCompanionHapticsDB
    WowHelperData = {}
    assert(not K.HoldCellsOn(), "no WoW Helper reading them: off")
    K.Hold(2)
    assert(K.hold == 2, "the hold kept")
    assert(not K.frame.shown, "the link off: no line")
    K.SetEnabled(true)
    assert(line().hold == 0, "WoW Helper not reading it: 0 in the line")
    WowHelperData = { holdCells = 1 }
    assert(K.HoldCellsOn(), "the link on, WoW Helper reading them: on")
    K.Hold(3)
    assert(line().hold == 3, "on: drawn at once")
    -- (a tap: n stays on screen 2 rendered frames before 0; the frame Hold came in counts once)
    K.Hold(0)
    assert(K.hold == 3 and line().hold == 3, "let go in the same frame: n still drawn")
    K.HoldTick()
    assert(K.hold == 3, "1 frame: still")
    K.HoldTick()
    assert(K.hold == 3, "2 frames: still")
    K.HoldTick()
    assert(K.hold == 0 and line().hold == 0, "then 0")
    K.HoldTick()
    assert(K.hold == 0, "and stays")
    -- (held long: 0 at once)
    K.Hold(4)
    for _ = 1, 5 do K.HoldTick() end
    K.Hold(0)
    assert(K.hold == 0, "held 5 frames: let go at once")
    -- (a new press while a let-go waits: the new n)
    K.Hold(5); K.Hold(0); K.Hold(6)
    assert(K.hold == 6 and not K.holdLetGo, "the new press wins")
    for _ = 1, 3 do K.HoldTick() end
    assert(K.hold == 6, "and stays held")
    K.Hold(12)
    assert(K.hold == 0, "out of range: 0")
    -- (10, Talk: drawn only once WoW Helper says it takes it)
    K.Hold(10)
    assert(K.hold == 0, "Talk, WoW Helper without it: 0")
    WowHelperData = { holdCells = 1, talk = 1 }
    assert(K.TalkOn(), "WoW Helper takes Talk")
    K.Hold(10)
    assert(K.hold == 10 and line().hold == 10, "Talk drawn")
    for _ = 1, 5 do K.HoldTick() end
    K.Hold(0)
    assert(K.hold == 0, "let go")
    WowHelperData = { holdCells = 1 }
    -- (the link turned off: let go)
    K.Hold(7)
    K.SetEnabled(false)
    assert(K.hold == 0, "the link off: 0")
    assert(not K.HoldCellsOn(), "the link off: off")
    WowHelperData, GamepadCompanionHapticsDB = data, db
end

-- The check pixel: the same pair, its own swap; only while WoW Helper reads it (and the link is on)
do
    local data, db = WowHelperData, GamepadCompanionHapticsDB
    WowHelperData = {}
    local before = K.checkBlue
    assert(K.AskCheck() == false and K.checkBlue == before, "check: no WoW Helper reading it: nothing")
    assert(GamepadCompanionCheckMinimap() == false, "check: the action's macro call, nothing")
    WowHelperData = data
end
-- The compact strip (WoW Helper's docs/STRIP-COMPACT.md): every row in one line of 8-level cells.
-- Decoded, each row equals what its own encoder and decoder give (byte-identical); every level
-- change is caught by the CRC-16; the fixture is read by WoW Helper (cargo test compact). Ten
-- Minute Goblin's row rides along (flag 32 here: the second header cell): its own HelperRow.lua,
-- when found beside this addon (or at $TMG_HELPERROW), must agree bit for bit.
local compactcount, compactflips, goblincross = 0, 0, 0
do
    assert(K.Crc16({ 49, 50, 51, 52, 53, 54, 55, 56, 57 }) == 0x29B1, "CRC-16/CCITT-FALSE check value")
    -- (the table CRC is the bit by bit one, byte for byte; its own block: no name of the
    -- vectors' generator shadowed)
    do
    assert(K.Crc16({}) == 0xFFFF and K.Crc16Slow({}) == 0xFFFF, "CRC-16 of nothing: its init")
    local seed = 12345
    local function rnd(n) seed = (seed * 1103515245 + 12345) % 2147483648; return seed % n end
    for _ = 1, 400 do
        local bytes = {}
        for i = 1, rnd(40) + 1 do bytes[i] = rnd(256) end
        assert(K.Crc16(bytes) == K.Crc16Slow(bytes), "CRC-16 by table = bit by bit")
    end
    assert(K.Crc16({ 0, 255, 128, 1 }) == K.Crc16Slow({ 0, 255, 128, 1 }), "CRC-16 edges")
    end
    -- Ten Minute Goblin's pure row coder, loaded without the game part (no CreateFrame while it loads)
    local TMG
    do
        local path = os.getenv("TMG_HELPERROW") or (root .. "/../TenMinuteGoblin/HelperRow.lua")
        local f = io.open(path, "r")
        if f then
            f:close()
            local cf, saved = CreateFrame, TenMinuteGoblin
            CreateFrame = nil
            TenMinuteGoblin = nil
            dofile(path)
            TMG = TenMinuteGoblin.HelperRow
            CreateFrame, TenMinuteGoblin = cf, saved
        else
            print("note: Ten Minute Goblin's HelperRow.lua not found (" .. path .. "): its coder not cross-checked")
        end
    end
    seed = 777
    local function randV2()
        return { seq = rand(16), left = randTrigger(), right = randTrigger(), touch = rand(4096), sound = rand(4096),
            gain = rand(8), level = rand(4), side = rand(16), intensity = rand(8), seed = rand(256), mic = rand(4),
            moment = rand(128), open = rand(2) == 1 }
    end
    local function randLight(v)
        return { version = v, resting = rand(2) == 1, hdOff = rand(2) == 1, hold = rand(256), holdTint = rand(32),
            holdStrength = rand(8), progress = rand(16), cue = rand(256), cueTint = rand(32), cueStrength = rand(8),
            holdDots = rand(16), holdMic = rand(8), cueDots = rand(16), cueMic = rand(8) }
    end
    local function randPick()
        local v = rand(102)
        return { shape = rand(1024), value = v <= 100 and v / 100 or nil, count = rand(16) }
    end
    local function randTrig() return { left = randPick(), right = randPick() } end
    local function randSpell() return { seq = rand(16), phase = rand(4), id = rand(1048576) } end
    local function randMap()
        return { facing = rand(1024), x = rand(8192), y = rand(8192), radius = rand(1024), yards = rand(1024),
            rotates = rand(2) == 1, tracking = rand(4), camera = rand(3) > 0 and rand(1024) or nil }
    end
    local function randNodes(v2)
        local nodes = {}
        for i = 1, rand(v2 and 5 or 7) do
            nodes[i] = { dx = rand(255) - 127, dy = rand(255) - 127, kind = rand(64), wanted = rand(2) == 1, gatherable = rand(2) == 1 }
        end
        local prefs
        if v2 then
            prefs = { mode = {}, gatherable = {} }
            for k = 0, K.NODE_SLOTS - 1 do prefs.mode[k] = rand(3); prefs.gatherable[k] = rand(2) == 1 end
        end
        return { nodes = nodes, prefs = prefs }
    end
    -- the goblin row's fields as Ten Minute Goblin sends them (its HelperRow.Encode's ranges)
    local GFLAGS = { "combat", "instance", "dead", "ah", "merchant", "resting" }
    local function randGoblin()
        local g = { seq = rand(16), event = rand(8), mode = 1 + rand(3), index = rand(256), id = rand(1048576), value = rand(65536) }
        for _, name in ipairs(GFLAGS) do g[name] = rand(2) == 1 end
        return g
    end
    -- the world section's fields (NodeCompass.lua, as K.WorldOf gives them)
    local function randWorld()
        return { zone = rand(2048), east = rand(65536), north = rand(65536), known = rand(2) == 1, minimap = rand(4), moving = rand(2) == 1 }
    end
    -- what the line gives back for them: the encoder's own caps (there is no row of their own)
    local function ownWorld(w)
        local function cap(v, hi) v = math.floor((tonumber(v) or 0) + 0.5); return math.max(0, math.min(v, hi)) end
        return { zone = cap(w.zone, 2047), east = cap(w.east, 65535), north = cap(w.north, 65535), known = w.known and true or false,
            minimap = cap(w.minimap, 3), moving = w.moving and true or false }
    end
    local function worldText(w)
        w = ownWorld(w)
        return table.concat({ w.zone, w.east, w.north, w.known and 1 or 0, w.minimap, w.moving and 1 or 0 }, ",")
    end
    -- what the goblin row's own decoder gives for those fields (Ten Minute Goblin's, when here;
    -- else the same floors and caps written out)
    local function ownGoblin(g)
        if TMG then return assert(TMG.Decode(TMG.Encode(g))) end
        local function cap(v, hi, default) v = math.floor(tonumber(v) or default); return math.max(0, math.min(v, hi)) end
        local o = { seq = math.floor(tonumber(g.seq) or 0) % 16, event = math.floor(tonumber(g.event) or 0) % 16,
            mode = cap(g.mode, 3, 1), index = cap(g.index, 255, 0), id = cap(g.id, 1048575, 0), value = cap(g.value, 65535, 0) }
        for _, name in ipairs(GFLAGS) do o[name] = g[name] and true or false end
        return o
    end
    local function randParts(flags)
        return { state = randV2(), light = flags % 2 == 1 and randLight(rand(2)) or nil,
            trig = math.floor(flags / 2) % 2 == 1 and randTrig() or nil,
            spell = math.floor(flags / 4) % 2 == 1 and randSpell() or nil,
            map = math.floor(flags / 8) % 2 == 1 and randMap() or nil,
            node = math.floor(flags / 16) % 2 == 1 and randNodes(rand(2) == 1) or nil,
            goblin = math.floor(flags / 32) % 2 == 1 and randGoblin() or nil,
            world = math.floor(flags / 64) % 2 == 1 and randWorld() or nil,
            hold = rand(11), check = rand(2) == 1 }
    end
    -- (Talk, the hold value 10, in both headers)
    for _, flags in ipairs({ 0, 32 }) do
        local parts = randParts(flags)
        parts.hold = 10
        local back = assert(K.DecodeCompact(K.EncodeCompact(parts)))
        assert(back.hold == 10, "compact: Talk read back (flags " .. flags .. ")")
    end
    do
        local cells = K.EncodeCompact({ state = randV2(), hold = 11 })
        assert(assert(K.DecodeCompact(cells)).hold == 10, "past Talk: clamped")
    end
    -- the rows' own decoders, on the rows' own cells: what the compact line must give back
    local function own(parts)
        return { state = assert(K.DecodeV2(K.EncodeV2(parts.state))),
            light = parts.light and assert(K.DecodeLight(K.EncodeLight(parts.light))) or nil,
            trig = parts.trig and assert(K.DecodeTrigRow(K.EncodeTrigRow(parts.trig))) or nil,
            spell = parts.spell and assert(K.DecodeSpellRow(K.EncodeSpellRow(parts.spell))) or nil,
            map = parts.map and assert(K.DecodeMapRow(K.EncodeMapRow(parts.map))) or nil,
            node = parts.node and assert(K.DecodeNodeRow(K.EncodeNodeRow(parts.node.nodes, parts.node.prefs))) or nil,
            goblin = parts.goblin and ownGoblin(parts.goblin) or nil,
            world = parts.world and ownWorld(parts.world) or nil,
            hold = parts.hold, check = parts.check }
    end
    -- the goblin fields as Ten Minute Goblin's fixture prints them (seq event mode flags index id value), with commas
    local function goblinText(g)
        g = ownGoblin(g)
        local flags = {}
        for k, name in ipairs(GFLAGS) do flags[k] = g[name] and "1" or "0" end
        return table.concat({ g.seq, g.event, g.mode, table.concat(flags), g.index, g.id, g.value }, ",")
    end
    local function digits(cells)
        local t = {}
        for i, c in ipairs(cells) do t[i] = tostring(c[1] * 4 + c[2] * 2 + c[3]) end
        return table.concat(t)
    end
    local function octal(cells)
        local t = {}
        for i, c in ipairs(cells) do t[i] = c[1] .. c[2] .. c[3] end
        return table.concat(t)
    end
    local lines = {}
    local function vector(p)
        lines[#lines + 1] = table.concat({ digits(K.EncodeV2(p.state)), p.light and digits(K.EncodeLight(p.light)) or "-",
            p.trig and digits(K.EncodeTrigRow(p.trig)) or "-", p.spell and digits(K.EncodeSpellRow(p.spell)) or "-",
            p.map and digits(K.EncodeMapRow(p.map)) or "-",
            p.node and digits(K.EncodeNodeRow(p.node.nodes, p.node.prefs)) or "-",
            tostring(p.hold), p.check and "1" or "0", p.goblin and goblinText(p.goblin) or "-",
            p.world and worldText(p.world) or "-" }, " ") .. " : " .. octal(K.EncodeCompact(p))
    end
    local sizes = {}
    for i = 1, 4000 do
        -- (the first 256: every flag set twice, so the fixture holds 128 lines with the goblin row
        -- and 128 with the world section)
        local flags = (i <= 256) and ((i - 1) % 128) or rand(128)
        local parts = randParts(flags)
        local cells = K.EncodeCompact(parts)
        for k, c in ipairs(cells) do
            for ch = 1, 3 do assert(c[ch] >= 0 and c[ch] <= 7 and c[ch] == math.floor(c[ch]), "levels 0-7") end
            if k <= 4 then eq(c, K.COMPACT_HEAD[k], "head cell " .. k) end
        end
        local _, ncells = K.CompactLength(flags % 32, math.floor(flags / 32))
        assert(#cells == ncells and ncells >= K.COMPACT_MIN and ncells <= K.COMPACT_MAX, "cells: " .. #cells .. " for flags " .. flags)
        -- the second header cell (hold nibble 15: green bit 2 and blue 7) only with the goblin row or the world
        local ext = cells[5][2] >= 4 and cells[5][3] == 7
        assert(ext == (flags >= 32), "second header for flags " .. flags)
        sizes[flags] = ncells
        local d = assert(K.DecodeCompact(cells))
        eq(d, own(parts), "compact " .. flags)
        if parts.goblin and TMG then
            -- Ten Minute Goblin's own row for these fields decodes to what the line carries
            eq(d.goblin, TMG.Decode(TMG.Encode(parts.goblin)), "goblin as its own row " .. flags)
            goblincross = goblincross + 1
        end
        -- one level changed anywhere in the stream: caught (the CRC, or the length it implies)
        local k, ch = 5 + rand(ncells - 4), 1 + rand(3)
        local was = cells[k][ch]
        cells[k][ch] = (was + 1 + rand(7)) % 8
        local bad, why = K.DecodeCompact(cells)
        assert(bad == nil and (why == "crc" or why == "length" or why == "value"), "a level change caught: " .. tostring(why))
        compactflips = compactflips + 1
        cells[k][ch] = was
        if i <= 64 * 4 then vector(parts) end
        compactcount = compactcount + 1
    end
    assert(sizes[0] == 17 and sizes[31] == 55 and sizes[7] == 31, "17 cells bare, 31 with lights, triggers and spells, 55 with every row")
    assert(sizes[32] == 25 and sizes[36] == 28 and sizes[63] == 62, "with the goblin row: 25 bare, 28 with the spell row (today's line), 62 with every row")
    assert(sizes[64] == 23 and sizes[124] == 57 and sizes[127] == 68, "with the world: 23 bare, 57 for a mining line (spell, map, node, goblin, world), 68 with everything")
    -- the edges: everything zero, everything at its top
    local zero = { state = { seq = 0, left = {}, right = {}, touch = 0, sound = 0, gain = 0, level = 0, side = 0, intensity = 0, seed = 0, mic = 0, moment = 0, open = false },
        light = { version = 0 }, trig = { left = { shape = 0, value = 0, count = 0 }, right = {} }, spell = { seq = 0, phase = 0, id = 0 },
        map = { facing = 0, x = 0, y = 0, radius = 0, yards = 0, rotates = false, tracking = 0 }, node = { nodes = {} }, hold = 0, check = false }
    local six = {}
    for i = 1, 6 do six[i] = { dx = 127, dy = -127, kind = 63, wanted = true, gatherable = true } end
    local top = { state = { seq = 15, left = { mode = 7, start = 15, finish = 15, force = 15 }, right = { mode = 7, start = 15, finish = 15, force = 15 },
            touch = 4095, sound = 4095, gain = 7, level = 3, side = 15, intensity = 7, seed = 255, mic = 3, moment = 127, open = true },
        light = { version = 1, resting = true, hdOff = true, hold = 255, holdTint = 31, holdStrength = 7, progress = 15, cue = 255, cueTint = 31,
            cueStrength = 7, holdDots = 15, holdMic = 7, cueDots = 15, cueMic = 7 },
        trig = { left = { shape = 1023, value = 1, count = 15 }, right = { shape = 1023, value = nil, count = 15 } },
        spell = { seq = 15, phase = 3, id = K.SPELL_ID_MAX },
        map = { facing = 1023, x = 8191, y = 8191, radius = 1023, yards = 1023, rotates = true, tracking = 3, camera = 1023 },
        node = { nodes = six }, hold = 9, check = true }
    local zeroG = { seq = 0, event = 0, mode = 0, index = 0, id = 0, value = 0 }
    local topG = { seq = 15, event = 15, mode = 3, combat = true, instance = true, dead = true, ah = true, merchant = true, resting = true,
        index = 255, id = 1048575, value = 65535 }
    local zeroW = { zone = 0, east = 0, north = 0, known = false, minimap = 0, moving = false }
    local topW = { zone = 2047, east = 65535, north = 65535, known = true, minimap = 3, moving = true }
    local zeroWith, topWith = {}, {}
    for k, v in pairs(zero) do zeroWith[k] = v end
    for k, v in pairs(top) do topWith[k] = v end
    zeroWith.goblin, topWith.goblin = zeroG, topG
    zeroWith.world, topWith.world = zeroW, topW
    for _, p in ipairs({ zero, top, zeroWith, topWith }) do
        eq(assert(K.DecodeCompact(K.EncodeCompact(p))), own(p), "edge")
        vector(p)
    end
    -- (the goblin fields clamp as the addon's own row clamps them: its floors and caps, mode 1 when unsaid)
    local wildG = { seq = 17, event = -1, mode = 9, index = 999, id = 5000000, value = 99999 }
    local wg = assert(K.DecodeCompact(K.EncodeCompact({ goblin = wildG })))
    eq(wg.goblin, ownGoblin(wildG), "wild goblin")
    assert(wg.goblin.seq == 1 and wg.goblin.mode == 3 and wg.goblin.id == 1048575 and wg.goblin.value == 65535 and wg.goblin.index == 255, "goblin caps")
    assert(K.DecodeCompact(K.EncodeCompact({ goblin = {} })).goblin.mode == 1, "mode 1 unsaid")
    -- (the world's fields cap as the encoder puts them; a hidden minimap reads back as 2)
    local wildW = { zone = 5000, east = -1, north = 99999, known = 1, minimap = 2, moving = 1 }
    local ww = assert(K.DecodeCompact(K.EncodeCompact({ world = wildW })))
    eq(ww.world, { zone = 2047, east = 0, north = 65535, known = true, minimap = 2, moving = true }, "wild world")
    eq(K.DecodeCompact(K.EncodeCompact({ world = {} })).world, zeroW, "world unsaid: zeros")
    assert(#K.EncodeCompact({ world = zeroW }) == 23, "a bare world line: 23 cells")
    -- (clamps as the rows': a value past its range reads as the rows read it)
    local wild = { state = { seq = 17, left = { mode = 9, start = -3 }, right = {}, touch = 9000, moment = 300 }, trig = { left = { shape = 5000, value = 2 } },
        spell = { seq = 1, phase = 2, id = 1311676 }, map = { x = 9000, y = -5, facing = 2000 }, hold = 12 }
    local w = assert(K.DecodeCompact(K.EncodeCompact(wild)))
    eq(w.state, K.DecodeV2(K.EncodeV2(wild.state)), "wild state")
    eq(w.trig, K.DecodeTrigRow(K.EncodeTrigRow(wild.trig)), "wild trig")
    eq(w.spell, K.DecodeSpellRow(K.EncodeSpellRow(wild.spell)), "wild spell")
    eq(w.map, K.DecodeMapRow(K.EncodeMapRow(wild.map)), "wild map")
    assert(w.hold == 10 and w.light == nil and w.node == nil and w.check == false, "wild: hold capped at 10 (Talk), no rows")
    -- malformed: a head cell off, a cell short, a value past 7
    local c = K.EncodeCompact(zero); c[2] = { 0, 7, 7 }
    assert(select(2, K.DecodeCompact(c)) == "marker", "marker")
    c = K.EncodeCompact(zero); c[#c] = nil
    assert(select(2, K.DecodeCompact(c)) == "length", "a cell short")
    c = K.EncodeCompact(zero); c[#c + 1] = { 0, 0, 0 }
    assert(select(2, K.DecodeCompact(c)) == "length", "a cell long")
    c = K.EncodeCompact(zero); c[6][2] = 8
    assert(select(2, K.DecodeCompact(c)) == "value", "value")
    assert(select(2, K.DecodeCompact({})) == "length", "empty")
    -- the hold nibble 11-14 is never a line (10 is Talk, 15 the second header's mark); a second header with
    -- no flag or an unknown one neither; a goblin line a cell short is "length"
    for h = 11, 14 do
        c = K.EncodeCompact(zero)
        c[5][2] = (h % 2) * 4; c[5][3] = math.floor(h / 2)
        assert(select(2, K.DecodeCompact(c)) == "value", "hold " .. h)
    end
    local bareG = { state = zero.state, goblin = zeroG }
    c = K.EncodeCompact(bareG)
    assert(#c == 25 and c[5][1] == 0 and c[5][2] == 4 and c[5][3] == 7 and c[6][1] == 0 and c[6][2] == 2 and c[6][3] == 0,
        "a bare goblin line: 25 cells, no flags, the mark, then hold 0 and the goblin flag in cell 5")
    c = K.EncodeCompact(zeroWith)
    assert(#c == 68 and c[5][2] == 7 and c[5][3] == 7 and c[6][2] == 6, "every row, the goblin row and the world: 68 cells, flags 1 and 2 in cell 5")
    c[6][2] = 0
    assert(select(2, K.DecodeCompact(c)) == "value", "second header without a flag")
    c = K.EncodeCompact(bareG); c[6][3] = 4   -- (blue bit 0 is herb, bit 1 is voice, bit 2 a wide moment)
    assert(select(2, K.DecodeCompact(c)) == "length", "a wide moment's flag without its section")
    -- a wide moment (128 and up): 0 in the main fields, its number - 128 in the last section
    do
        local st = {}
        for k, v in pairs(zero.state) do st[k] = v end
        st.moment = 131
        local mc = K.EncodeCompact({ state = st, moment = 3 })
        assert(#mc == select(2, K.CompactLength(0, 16)) and mc[6][3] == 4, "the moment flag, blue bit 2 of the second header")
        local md = assert(K.DecodeCompact(mc))
        assert(md.moment == 3 and md.state.moment == 131, "wide moment round trip")
        local plain = assert(K.DecodeCompact(K.EncodeCompact({ state = st })))
        assert(plain.state.moment == 0 and plain.moment == nil, "no section: the main field says 0, never 127")
    end
    do
        local v = { to = 6, chan = 2, normal = false, autoSend = true, rpOn = true, dirty = false, chatOpen = true }
        local vc = K.EncodeCompact({ state = zero.state, voice = v })
        local vd = assert(K.DecodeCompact(vc))
        assert(vd.voice and vd.voice.to == 6 and vd.voice.chan == 2 and not vd.voice.normal and vd.voice.autoSend and vd.voice.rpOn and not vd.voice.dirty and vd.voice.chatOpen, "voice round trip")
    end
    c = K.EncodeCompact(bareG); c[#c] = nil
    assert(select(2, K.DecodeCompact(c)) == "length", "goblin line a cell short")
    -- a line without the goblin row is the first compact line, cell for cell (710e301's encoder)
    do
        local p = randParts(13)
        local cells = K.EncodeCompact(p)
        local bits = {}
        for ci = 5, #cells do
            for ch = 1, 3 do
                local v = cells[ci][ch]
                for b = 0, 2 do bits[(ci - 5) * 9 + (ch - 1) * 3 + b] = v % 2; v = math.floor(v / 2) end
            end
        end
        local function get(pos, n) local v, m = 0, 1; for b = 0, n - 1 do v = v + bits[pos + b] * m; m = m * 2 end; return v end
        assert(get(0, 5) == 13 and get(5, 4) == p.hold and get(9, 4) == p.state.seq % 16, "flags, hold, then v2's seq at bit 9")
    end

    -- the fixture WoW Helper reads (tests/fixtures/helperlink-compact-vectors.txt; --write regenerates it)
    local path = root .. "/tests/fixtures/helperlink-compact-vectors.txt"
    local text = { "# HelperLink compact vectors: v2 light trig spell map node (each row's cells as r*4+g*2+b, - for none) hold check goblin (Ten Minute Goblin's fields seq,event,mode,flags,index,id,value or -) world (zone,east,north,known,minimap,moving or -) : the compact line, each cell's levels rgb (0-7)",
        "# Written by: lua5.1 tests/HelperLink.lua . --write ; read by: WoW Helper cargo test compact" }
    for _, l in ipairs(lines) do text[#text + 1] = l end
    text = table.concat(text, "\n") .. "\n"
    if write then
        local f = assert(io.open(path, "wb")); f:write(text); f:close()
        print("wrote " .. path)
    else
        local f = io.open(path, "rb")
        assert(f, "compact fixture missing: run with --write")
        local old = f:read("*a"):gsub("\r\n", "\n"); f:close()
        assert(old == text, "compact fixture differs from this encoder: regenerate with --write and rerun cargo test")
    end
    assert(#lines == 260, "260 compact vectors (130 with the goblin row): " .. #lines)
    -- the first compact lines (0.76.0's fixture, kept as tests/fixtures/helperlink-compact-first-vectors.txt)
    -- and the lines with the goblin row (0.77.0's, helperlink-compact-goblin-vectors.txt): still
    -- read, each to the rows it was written from, and encoded the same today
    local function keptFixture(name, columns, count)
        local f = assert(io.open(root .. "/tests/fixtures/" .. name, "rb"), name .. " missing")
        local old = f:read("*a"); f:close()
        local function cells(digits)
            local t = {}
            for d in digits:gmatch("%d") do
                d = tonumber(d)
                t[#t + 1] = { math.floor(d / 4) % 2, math.floor(d / 2) % 2, d % 2 }
            end
            return t
        end
        local first = 0
        for line in old:gmatch("[^\r\n]+") do
            if line:sub(1, 1) ~= "#" then
                local rows, compact = line:match("^(.-) : (%d+)$")
                local f = {}
                for w in rows:gmatch("%S+") do f[#f + 1] = w end
                assert(#f == columns, columns .. " columns: " .. line)
                local levels = {}
                for i = 1, #compact, 3 do levels[#levels + 1] = { tonumber(compact:sub(i, i)), tonumber(compact:sub(i + 1, i + 1)), tonumber(compact:sub(i + 2, i + 2)) } end
                local d = assert(K.DecodeCompact(levels))
                local want = { state = assert(K.DecodeV2(cells(f[1]))), light = f[2] ~= "-" and assert(K.DecodeLight(cells(f[2]))) or nil,
                    trig = f[3] ~= "-" and assert(K.DecodeTrigRow(cells(f[3]))) or nil, spell = f[4] ~= "-" and assert(K.DecodeSpellRow(cells(f[4]))) or nil,
                    map = f[5] ~= "-" and assert(K.DecodeMapRow(cells(f[5]))) or nil, node = f[6] ~= "-" and assert(K.DecodeNodeRow(cells(f[6]))) or nil,
                    hold = tonumber(f[7]), check = f[8] == "1" }
                if f[9] and f[9] ~= "-" then
                    -- (the goblin fields as the fixture prints them: seq,event,mode,flags,index,id,value)
                    local g = {}
                    for v in f[9]:gmatch("[^,]+") do g[#g + 1] = v end
                    want.goblin = { seq = tonumber(g[1]), event = tonumber(g[2]), mode = tonumber(g[3]), index = tonumber(g[5]), id = tonumber(g[6]), value = tonumber(g[7]) }
                    for k, name in ipairs(GFLAGS) do want.goblin[name] = g[4]:sub(k, k) == "1" end
                end
                eq(d, want, "a kept compact line still reads: " .. line:sub(1, 40))
                assert(d.world == nil, "no world section in a kept line")
                -- (the encoder takes the node row as { nodes, prefs })
                local enc = {}
                for k, v in pairs(want) do enc[k] = v end
                enc.node = want.node and { nodes = want.node, prefs = want.node.prefs } or nil
                eq(K.EncodeCompact(enc), levels, "and is encoded the same today: " .. line:sub(1, 40))
                first = first + 1
            end
        end
        assert(first == count, count .. " kept compact lines in " .. name .. ": " .. first)
    end
    keptFixture("helperlink-compact-first-vectors.txt", 8, 130)
    keptFixture("helperlink-compact-goblin-vectors.txt", 9, 260)

    -- live: always the compact line; one line of 74 cells at most, levels drawn as level / 7; the
    -- hold and the check pixel ride in it, redrawn at once
    local data = WowHelperData
    WowHelperData = { lightRow = 1, spellRow = true, holdCells = 1, minimapCheck = 1 }
    K.SetEnabled(true)
    K.MarkDirty(); K.Step(0)
    local unit = K.frame.height
    assert(math.abs(K.frame.width - K.COMPACT_MAX * unit) < 1e-6 and K.COMPACT_MAX == 76, "76 cells wide (with voice state and a wide moment)")
    local ct = K.compactTextures
    assert(math.abs(ct[2].points[1][4] - unit) < 1e-6 and ct[2].points[1][5] == 0, "cells along the line")
    -- a wide moment's cue: its number only to a WoW Helper that reads the moment section
    do
        local function cueMoment()
            K.queue = {}
            assert(K.Cue({ moment = 131, touch = 300, sound = 0 }), "a wide moment's cue goes")
            return K.queue[#K.queue].moment
        end
        assert(cueMoment() == 0, "no momentRow: no number")
        WowHelperData.momentRow = 1
        assert(cueMoment() == 131, "momentRow 1: 131")
        local seen
        for _ = 1, 12 do K.Step(0.05); if K.state.moment == 131 then seen = K.EncodeCompact({ state = K.state, moment = 3 }) end end
        assert(seen, "on the line")
        WowHelperData.momentRow = nil
        K.queue = {}
        for _ = 1, 12 do K.Step(0.05) end
    end
    local drawnCells = lineCells
    local d = assert(K.DecodeCompact(drawnCells()))
    assert(#drawnCells() == 20 and d.spell and d.light == nil and d.trig == nil, "lights off, no trigger shape: spell row only (20 cells)")
    K.SetTrigRow({ right = { shape = 6, value = 0.42 } })
    K.SetLight({ version = 1, hold = 5, holdTint = 3, holdStrength = 2, holdDots = 4, holdMic = 1 })
    K.Step(0)
    d = assert(K.DecodeCompact(drawnCells()))
    assert(d.trig.right.shape == 6 and d.trig.right.value == 0.42 and d.light.hold == 5 and d.light.holdDots == 4, "rows in the line")
    assert(#drawnCells() == 31 and not ct[32]:IsShown(), "lights, triggers and spells: 31 cells, the rest hidden")
    -- the hold chord at once (no Step), and let go
    K.Hold(3)
    assert(K.DecodeCompact(drawnCells()).hold == 3, "hold drawn at once")
    for _ = 1, 5 do K.HoldTick() end
    K.Hold(0)
    assert(K.DecodeCompact(drawnCells()).hold == 0, "let go")
    -- the check pixel's swap at once
    local before = K.DecodeCompact(drawnCells()).check
    assert(K.AskCheck() == true and K.DecodeCompact(drawnCells()).check == (not before), "check swapped at once")
    -- a cue: the main fields as in the wide strip
    assert(K.Cue({ moment = 42, touch = 300, sound = 900, gain = 5 }))
    K.Step(1)
    d = assert(K.DecodeCompact(drawnCells()))
    assert(d.state.moment == 42 and d.state.touch == 300 and d.state.sound == 900 and d.state.gain == 5, "a cue in the line")
    eq(d.state, K.DecodeV2(K.EncodeV2(K.state)), "the line's main fields are the wide strip's")
    -- the map and node rows: 55 cells
    ns.NodeSense = { Prefs = function() return { mode = { [5] = 1 }, gatherable = {} } end }
    WowHelperData.mapRow, WowHelperData.nodeRow = 2, 2
    K.SetMap({ facing = 256, x = 1800, y = 120, radius = 70, yards = 467, rotates = false, tracking = 1 })
    K.SetNodes({ { dx = 5, dy = 5, kind = 4 } })
    K.Step(0)
    d = assert(K.DecodeCompact(drawnCells()))
    assert(#drawnCells() == 55 and d.map.x == 1800 and d.node[1].kind == 4 and d.node.prefs.mode[5] == 1, "map and nodes: 55 cells")
    for _ = 1, 10 do K.Step(1) end
    K.SetMap(nil); K.SetNodes(nil); ns.NodeSense = nil
    K.SetTrigRow(nil); K.SetLight(nil)
    K.Step(0)
    assert(#drawnCells() == 20, "back to 20")
    -- Ten Minute Goblin's row rides along: once the addon is here (ADDON_LOADED hooks it), its
    -- word of a change redraws the line next step, its fields decode as sent
    local gstate = { seq = 3, event = 2, mode = 2, merchant = true, index = 7, id = 1286, value = 66 }
    TenMinuteGoblin = { HelperRow = { Fields = function() return gstate end } }
    local R = TenMinuteGoblin.HelperRow
    K.frame.scripts.OnEvent(K.frame, "ADDON_LOADED", "TenMinuteGoblin")
    assert(R.Changed == K.GoblinChanged and R.Carried == nil, "hooked at ADDON_LOADED: its word of a change")
    assert(K.Step(0) == true, "hooked: redrawn")
    d = assert(K.DecodeCompact(drawnCells()))
    assert(#drawnCells() == 28, "the spell row and the goblin row: 28 cells (one line, 1 px cells: 28 px)")
    eq(d.goblin, ownGoblin(gstate), "the goblin fields in the line")
    assert(d.goblin.id == 1286 and d.goblin.merchant == true and d.goblin.mode == 2 and d.spell, "fields as sent, the spell row still there")
    -- the addon's word: redrawn at the next step, no polling
    gstate.seq, gstate.event, gstate.id, gstate.value = 4, 6, 2880, 150
    assert(K.DecodeCompact(drawnCells()).goblin.seq == 3, "not yet")
    R.Changed()
    assert(K.Step(0) == true, "redrawn at the step")
    assert(K.DecodeCompact(drawnCells()).goblin.seq == 4 and K.DecodeCompact(drawnCells()).goblin.id == 2880, "the change in the line")
    assert(K.Step(0) == false, "then quiet")
    -- a cue beside it: the main fields as in the wide strip, the goblin row untouched
    assert(K.Cue({ moment = 42, touch = 300, sound = 900, gain = 5 }))
    K.Step(1)
    d = assert(K.DecodeCompact(drawnCells()))
    assert(d.state.moment == 42 and d.goblin.id == 2880, "a cue and the goblin row in one line")
    -- the hold chord lives in the second header cell now, drawn at once
    K.Hold(5)
    assert(K.DecodeCompact(drawnCells()).hold == 5 and K.DecodeCompact(drawnCells()).goblin.id == 2880, "hold in the second header")
    for _ = 1, 5 do K.HoldTick() end
    K.Hold(0)
    assert(K.DecodeCompact(drawnCells()).hold == 0, "let go")
    -- the addon has nothing to send (WoW Helper not reading goblin at all): no section
    local fields = R.Fields
    R.Fields = function() return nil end
    K.MarkDirty(); K.Step(0)
    assert(#drawnCells() == 20, "no fields: no section")
    R.Fields = fields
    -- the link off: no fields
    K.SetEnabled(false)
    assert(K.GoblinFields() == nil, "link off: no goblin fields")
    K.SetEnabled(true)
    K.Step(0)
    assert(#drawnCells() == 28, "on again")
    TenMinuteGoblin = nil
    K.MarkDirty(); K.Step(0)
    assert(#drawnCells() == 20 and K.GoblinFields() == nil, "the addon gone: no section")
    -- the world section (NodeCompass.lua): with the map row, once WoW Helper reads it
    -- (compactWorld = 1); only then does the map row keep coming while the minimap is faded or
    -- hidden (an older helper gets no row then, as before)
    WowHelperData.mapRow, WowHelperData.nodeRow = 2, nil
    local row = { facing = 256, x = 1800, y = 120, radius = 70, yards = 467, rotates = false, tracking = 1, minimap = 0, zone = 37, east = 18001, north = 2401, moving = false }
    K.SetMap(row)
    K.MarkDirty(); K.Step(0)
    d = assert(K.DecodeCompact(drawnCells()))
    assert(d.map and d.map.facing == 256 and d.world == nil and #drawnCells() == 28, "the map row without the world section: 28 cells")
    row.minimap = 1
    K.SetMap(row)
    K.MarkDirty(); K.Step(0)
    assert(not K.MapRowOn() and K.DecodeCompact(drawnCells()).map == nil and #drawnCells() == 20, "the minimap faded: no map row for a helper without the world section")
    WowHelperData.compactWorld = 1
    K.MarkDirty(); K.Step(0)
    d = assert(K.DecodeCompact(drawnCells()))
    assert(K.MapRowOn() and d.map and d.map.facing == 256, "with the world section the map row keeps coming while the minimap is faded")
    eq(d.world, { zone = 37, east = 18001, north = 2401, known = true, minimap = 1, moving = false }, "the world section in the line")
    assert(#drawnCells() == 34, "spell, map and world: 34 cells")
    row.minimap, row.moving = 2, true
    K.SetMap(row)
    K.MarkDirty(); K.Step(0)
    d = assert(K.DecodeCompact(drawnCells()))
    assert(d.world.minimap == 2 and d.world.moving == true and d.map.facing == 256, "hidden, moving: in the line")
    row.minimap, row.zone, row.east, row.north = 0, nil, nil, nil
    K.SetMap(row)
    K.MarkDirty(); K.Step(0)
    eq(K.DecodeCompact(drawnCells()).world, { zone = 0, east = 0, north = 0, known = false, minimap = 0, moving = true }, "shown again, nothing known: zeros, position not known")
    K.SetMap(nil)
    K.MarkDirty(); K.Step(0)
    assert(K.DecodeCompact(drawnCells()).world == nil and #drawnCells() == 20, "no map row: no world section")
    WowHelperData = data
    K.SetEnabled(false)
    print("PASS: compact strip: " .. compactcount .. " lines byte-identical to the rows, " .. compactflips .. " level changes caught, 17-68 cells, "
        .. goblincross .. " goblin rows agreed with Ten Minute Goblin's coder, live")
end

-- Each herb's choice (the second header's third section, with a version 2 node row): its own
-- coder and WoW Helper's agree on a fixed line (src/protocol3.rs gpc_herb_line)
do
    local herbs = {}
    for i = 1, K.HERB_COUNT do herbs[i] = (i * 7) % 3 end
    local prefs = { mode = {}, gatherable = {} }
    for k = 0, K.NODE_SLOTS - 1 do prefs.mode[k], prefs.gatherable[k] = k % 3, k % 4 ~= 0 end
    local parts = { state = { seq = 3, left = { mode = 0, start = 0, finish = 0, force = 0 },
        right = { mode = 0, start = 0, finish = 0, force = 0 }, gain = 0, touch = 0, sound = 0, level = 0, side = 0,
        intensity = 4, seed = 0, mic = 0, moment = 0, open = false }, hold = 2, check = true,
        node = { nodes = { { dx = 30, dy = -45, kind = 15, wanted = true, gatherable = true } }, prefs = prefs },
        herbs = herbs }
    local cells = K.EncodeCompact(parts)
    local n, ncells = K.CompactLength(16, 4)
    assert(#cells == ncells, "the herb line's length: " .. #cells .. " for " .. ncells)
    assert(cells[5][2] >= 4 and cells[5][3] == 7, "a second header cell carries the herb flag")
    local back = assert(K.DecodeCompact(cells))
    for i = 1, K.HERB_COUNT do assert(back.herbs[i] == herbs[i], "herb " .. i) end
    assert(back.node.prefs.mode[13] == 13 % 3, "the herb slot still there")
    -- (without a version 2 node row: no herb section, the line as it was)
    local alone = K.EncodeCompact({ state = parts.state, hold = 2, herbs = herbs })
    assert(#alone == K.CompactLength(0, 0) and not K.DecodeCompact(alone).herbs or select(2, K.CompactLength(0, 0)) == #alone,
        "herbs alone: dropped")
    assert(K.DecodeCompact(alone).herbs == nil, "herbs alone: none read")
    -- every section: the longest line
    local _, most = K.CompactLength(31, 31)
    assert(most == K.COMPACT_MAX, "76 cells at most: " .. most)
    -- the fixed line, for WoW Helper's test
    local t = {}
    for i, c in ipairs(cells) do t[i] = c[1] .. c[2] .. c[3] end
    herbLine = table.concat(t)
    print("PASS: each herb's choice: the line (" .. #cells .. " cells) " .. herbLine)
end

print("HelperLink: ok (" .. v2count .. " v2 vectors, " .. trigcount .. " trigger vectors, " .. fallcount .. " fall vectors, " .. emotecount .. " emote vectors, " .. mapcount .. " map vectors, " .. compactcount .. " compact lines)")
