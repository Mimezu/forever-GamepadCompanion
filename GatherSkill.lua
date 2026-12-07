-- The gathering skills: one small widget for each gathering trade (Mining, Herbalism,
-- Skinning), the fishing float's kin (FishingLure.lua). A medallion in a brass rim with the
-- trade's mark on its own ground (stone, loam, hide), the trade's name as in an old book, a
-- thin bar of the skill up to its cap and the count beside it. Shown only while gathering (the
-- cast, then its loot) and a few seconds after; a point gained keeps it a moment longer,
-- celebrated quietly in the trade's own way (no sound, about two seconds): leaves lifting off
-- for herbs, a glint on the rim and stone chips for ore, a seam sewn round the medallion for
-- hides. The ore and herb cards (MiningCard.lua) rest on their widget, as the catch card on the
-- float: Edit Mode moves each widget, its card with it. Pure: tests/GatherSkill.lua
local _, ns = ...
local G = {}
ns.GatherSkill = G

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if ok then return a, b, c, d end
end
local function Secret(v) return issecretvalue ~= nil and issecretvalue(v) or false end

---------------------------------------------------------------------------
-- The trades (pure)
---------------------------------------------------------------------------
G.ORDER = { "mine", "herb", "skin" }
-- name: the skill line's (and the skill-up message's); ground: inside the rim; tint: the bar
G.KINDS = {
    mine = { name = "Mining", icon = "Interface\\Icons\\Trade_Mining",
        ground = { 0.08, 0.075, 0.07 }, tint = { 0.66, 0.70, 0.76 }, bloom = { 0.82, 0.88, 1 } },
    herb = { name = "Herbalism", icon = "Interface\\Icons\\Trade_Herbalism",
        ground = { 0.05, 0.08, 0.04 }, tint = { 0.50, 0.72, 0.30 }, bloom = { 0.80, 0.95, 0.52 } },
    skin = { name = "Skinning", icon = "Interface\\Icons\\INV_Misc_Pelt_Wolf_01",
        ground = { 0.09, 0.06, 0.04 }, tint = { 0.74, 0.54, 0.32 }, bloom = { 0.96, 0.70, 0.42 } },
}
-- Skinning's casts, every rank (Mining's and Herb Gathering's: MiningCard.lua's MC.Gathers)
G.SKINNING = { [8613] = true, [8617] = true, [8618] = true, [10768] = true, [32678] = true }
-- The ranks' caps, when the game gives none
G.CAPS = { 75, 150, 225, 300, 375 }
-- s: shown after the gathering ends; after a point; the point's count bright
G.LINGER, G.UP_LINGER, G.BRIGHT_FOR = 5, 8, 2.5
-- s after a gathering cast that its loot window still counts
G.LOOT_WITHIN = 5
-- s a cast or a loot window counts as going on at most (an end the game never said)
G.CAST_MAX, G.LOOT_MAX = 15, 60

-- What a cast gathers: "mine", "herb", "skin" or nil
function G.Kind(spellID)
    if spellID == nil or Secret(spellID) then return nil end
    local MC = ns.MiningCard
    local what = MC and MC.Gathers and MC.Gathers(spellID)
    if what then return what end
    if G.SKINNING[spellID] then return "skin" end
    local name = (C_Spell and Call(C_Spell.GetSpellName, spellID)) or Call(GetSpellInfo, spellID)
    if type(name) == "string" and not Secret(name) and name == G.KINDS.skin.name then return "skin" end
    return nil
end

-- The cap the bar fills to: the game's, else the rank's
function G.Cap(rank, max)
    rank, max = tonumber(rank), tonumber(max)
    if max and max > 0 then return max end
    if not rank then return nil end
    for _, c in ipairs(G.CAPS) do if rank <= c then return c end end
    return rank
end

-- The bar's share, 0-1
function G.Share(rank, max)
    rank = tonumber(rank)
    local cap = G.Cap(rank, max)
    if not (rank and cap and cap > 0) then return 0 end
    return math.max(0, math.min(1, rank / cap))
end

-- The count beside the bar: "112 / 150", or nil
function G.Count(rank, max)
    rank = tonumber(rank)
    if not rank then return nil end
    local cap = G.Cap(rank, max)
    return cap and (rank .. " / " .. cap) or tostring(rank)
end

-- The quiet line under it: at a trainer's cap (the game's), as the float says it
function G.Whisper(rank, max)
    rank, max = tonumber(rank), tonumber(max)
    if rank and max and rank >= max and max < 300 then return "Train to learn more" end
    return nil
end

-- The rank to show: the game's list, else the last point's word; just after a point the
-- point's (the list can lag a moment behind the message)
function G.RankNow(listed, told, fresh)
    listed, told = tonumber(listed), tonumber(told)
    if not listed then return told end
    if fresh and told and told > listed then return told end
    return listed
end

-- The count's ink a point ago: bright, then warm gold, then plain (nil)
G.BRIGHT = { 1, 0.90, 0.58 }
G.WISE = { 0.96, 0.80, 0.42 }
G.TRAIN = { 1, 0.82, 0.45 }
function G.Ink(now, upAt)
    if not upAt then return nil end
    local since = now - upAt
    if since < 0 then return nil end
    if since < G.BRIGHT_FOR then return G.BRIGHT end
    if since < G.UP_LINGER + 2 then return G.WISE end
    return nil
end

---------------------------------------------------------------------------
-- When it shows (pure): the state { kind, casting, looting, last, gotAt, upAt, upKind,
-- told = { [kind] = rank } }. Each step takes the time; G.Visible says whether kind's shows
---------------------------------------------------------------------------
function G.Fresh(s)
    if type(s) ~= "table" then s = {} end
    if type(s.told) ~= "table" then s.told = {} end
    return s
end

-- A gathering cast begins
function G.Begin(s, kind, now)
    s.kind, s.casting, s.last = kind, true, now
    if s.upKind ~= kind then s.upAt = nil end
end

-- It went through (an instant one never says it began or stopped): the loot window soon
-- after is its
function G.Got(s, kind, now)
    if s.kind ~= kind then G.Begin(s, kind, now) end
    s.casting, s.gotAt, s.last = false, now, now
end

-- The cast is over (done, stopped or failed)
function G.Stop(s, now)
    if not s.casting then return end
    s.casting, s.last = false, now
end

-- A loot window opens (open) or closes: the gathering's own only
function G.Loot(s, open, now)
    if open then
        if s.kind and s.gotAt and now - s.gotAt <= G.LOOT_WITHIN then s.looting, s.last = true, now end
    elseif s.looting then
        s.looting, s.last = false, now
    end
end

-- A point of kind's skill, now at rank
function G.Point(s, kind, rank, now)
    s.kind, s.upKind, s.upAt, s.last = kind, kind, now, now
    s.told[kind] = tonumber(rank) or s.told[kind]
end

function G.Visible(s, kind, now)
    if not (s and s.kind == kind) then return false end
    if s.casting and s.last and now - s.last < G.CAST_MAX then return true end
    if s.looting and s.last and now - s.last < G.LOOT_MAX then return true end
    if s.last and now - s.last < G.LINGER then return true end
    if s.upAt and s.upKind == kind and now - s.upAt < G.UP_LINGER then return true end
    return false
end

-- A skill-up message's kind and rank, or nil. fmt: the game's SKILL_RANK_UP
function G.SkillUp(message, fmt)
    local L = ns.FishingLure
    if not (L and L.SkillUp) then return nil end
    for _, kind in ipairs(G.ORDER) do
        local rank = L.SkillUp(message, fmt, G.KINDS[kind].name)
        if rank then return kind, rank end
    end
    return nil
end

if not CreateFrame then return G end

---------------------------------------------------------------------------
-- The widgets
---------------------------------------------------------------------------
local Sh = ns.Shared
local SIZE = 52
local MASK = "Interface\\CharacterFrame\\TempPortraitAlphaMask"
local TITLE_FONT = "Fonts\\MORPHEUS.TTF"
local BODY_FONT = "Fonts\\FRIZQT__.TTF"
local PARCHMENT = { 0.93, 0.86, 0.68 }
local DUST = { 0.74, 0.70, 0.62 }   -- the count's plain ink: the float's mist, warmed for land
local BRASS = { 0.62, 0.50, 0.30 }
local BAR_W, BAR_H = 112, 4
local state = G.Fresh(nil)
G.state = state

-- Spots (bottom-left, UIParent units) until moved in Edit Mode: a row right of the float's
G.HOME = { mine = { 336, 210 }, herb = { 636, 210 }, skin = { 936, 210 } }
function G.Setting()
    local char = Sh.CharDB()
    if type(char.gatherSkill) ~= "table" then char.gatherSkill = {} end
    if type(char.gatherSkill.pos) ~= "table" then char.gatherSkill.pos = {} end
    return char.gatherSkill
end
function G.Spot(kind)
    local pos = G.Setting().pos[kind]
    if type(pos) == "table" and tonumber(pos[1]) and tonumber(pos[2]) then return pos[1], pos[2] end
    local home = G.HOME[kind] or G.HOME.mine
    return home[1], home[2]
end

local function Disc(parent, layer, sub, size, c, a)
    local t = parent:CreateTexture(nil, layer, nil, sub)
    t:SetTexture(MASK)
    t:SetSize(size, size)
    t:SetPoint("CENTER")
    t:SetVertexColor(c[1], c[2], c[3], a or 1)
    return t
end

-- A light (ADD) or a bit, unseen till its animation lifts it: its own alpha 0, its colour full
local function Speck(f, layer, sub, w, h, c, add, masked)
    local t = f:CreateTexture(nil, layer, nil, sub)
    if masked then
        t:SetTexture(MASK)
        t:SetVertexColor(c[1], c[2], c[3], 1)
    else
        t:SetColorTexture(c[1], c[2], c[3], 1)
    end
    t:SetSize(w, h)
    if add then t:SetBlendMode("ADD") end
    t:SetAlpha(0)
    return t
end

local function Fade(g, from, to, duration, delay, smoothing)
    local a = g:CreateAnimation("Alpha")
    a:SetFromAlpha(from); a:SetToAlpha(to); a:SetDuration(duration)
    if delay and delay > 0 then a:SetStartDelay(delay) end
    if smoothing then a:SetSmoothing(smoothing) end
    return a
end
local function Move(g, x, y, duration, delay, smoothing)
    local a = g:CreateAnimation("Translation")
    a:SetOffset(x, y); a:SetDuration(duration)
    if delay and delay > 0 then a:SetStartDelay(delay) end
    if smoothing then a:SetSmoothing(smoothing) end
    return a
end
local function Grow(g, from, to, duration, delay, smoothing)
    local a = g:CreateAnimation("Scale")
    if a.SetScaleFrom then a:SetScaleFrom(from, from); a:SetScaleTo(to, to) else a:SetScale(to / from, to / from) end
    a:SetDuration(duration)
    if delay and delay > 0 then a:SetStartDelay(delay) end
    if smoothing then a:SetSmoothing(smoothing) end
    return a
end
local function Turn(g, degrees, duration, delay)
    local a = g:CreateAnimation("Rotation")
    a:SetDegrees(degrees); a:SetDuration(duration)
    if delay and delay > 0 then a:SetStartDelay(delay) end
    return a
end

-- The warm (or cool) bloom swelling from the medallion, as the float's
local function Bloom(w, c, peak, to)
    local bloom = Speck(w, "OVERLAY", 6, SIZE, SIZE, c, true, true)
    bloom:SetPoint("CENTER", w.medal, "CENTER")
    local g = bloom:CreateAnimationGroup()
    Grow(g, 0.8, to, 1.4, 0, "OUT")
    Fade(g, 0, peak, 0.25, 0, "OUT")
    Fade(g, peak, 0, 1.15, 0.25, "IN")
    return g
end

-- Herbalism: a soft green-gold bloom and a few leaves lifting off the medallion, turning as
-- they drift away on the air
local function Leaves(w, out)
    local LEAF = { { 0.46, 0.70, 0.26 }, { 0.68, 0.80, 0.34 }, { 0.56, 0.74, 0.30 } }
    -- { start x, drift x, rise, delay, turn }
    local paths = { { -10, -22, 30, 0.00, 150 }, { 6, 14, 40, 0.12, -120 }, { 14, 26, 24, 0.24, 170 },
        { -4, -10, 48, 0.38, -150 }, { 10, 20, 36, 0.52, 110 }, { -14, -26, 20, 0.66, -90 } }
    for i, p in ipairs(paths) do
        local leaf = Speck(w.glow, "OVERLAY", 7, 4, 9, LEAF[i % #LEAF + 1], false, true)
        leaf:SetPoint("CENTER", w.medal, "CENTER", p[1], 4)
        local g = leaf:CreateAnimationGroup()
        -- (up off the medallion, then the air takes it sideways)
        Move(g, p[2] * 0.4, p[3] * 0.7, 0.8, p[4], "OUT")
        Move(g, p[2] * 0.6, p[3] * 0.3, 1.1, p[4] + 0.8, "IN_OUT")
        Turn(g, p[5], 1.9, p[4])
        Fade(g, 0, 0.95, 0.25, p[4], "OUT")
        Fade(g, 0.95, 0, 1.65, p[4] + 0.25, "IN")
        out[#out + 1] = g
    end
end

-- Mining: a cool glint catching the rim (a four-point star, twice) and a few chips of stone and
-- ore knocked loose, up and falling back; the medallion jolts as from a strike
local function Glints(w, out)
    local LIGHT = { 1, 0.97, 0.88 }
    local function Star(x, y, size, delay)
        for _, dims in ipairs({ { 1.5, size }, { size, 1.5 }, { 5, 5 } }) do
            local t = Speck(w.glow, "OVERLAY", 7, dims[1], dims[2], LIGHT, true, dims[1] == dims[2])
            t:SetPoint("CENTER", w.medal, "CENTER", x, y)
            local g = t:CreateAnimationGroup()
            Grow(g, 0.2, 1.2, 0.6, delay, "OUT")
            if dims[1] ~= dims[2] then Turn(g, -45, 0.6, delay) end
            Fade(g, 0, 1, 0.12, delay, "OUT")
            Fade(g, 1, 0, 0.48, delay + 0.12, "IN")
            out[#out + 1] = g
        end
    end
    Star(15, 15, 18, 0.05)
    Star(-17, -6, 12, 0.4)
    local STONE = { { 0.46, 0.44, 0.41 }, { 0.62, 0.60, 0.56 }, { 0.72, 0.46, 0.26 } }
    -- { dx, dy (the burst), delay, spin }
    local chips = { { -16, 14, 0.02, 200 }, { 12, 18, 0.05, -260 }, { 20, 10, 0.08, 180 }, { -8, 20, 0.04, -220 },
        { 4, 16, 0.10, 300 } }
    for i, p in ipairs(chips) do
        local chip = Speck(w.glow, "OVERLAY", 7, 3, 3, STONE[i % #STONE + 1], false, false)
        if chip.SetRotation then pcall(chip.SetRotation, chip, math.pi / 4) end
        chip:SetPoint("CENTER", w.medal, "CENTER", p[1] * 0.3, 10)
        local g = chip:CreateAnimationGroup()
        Move(g, p[1], p[2], 0.35, p[3], "OUT")
        Move(g, p[1] * 0.5, -(p[2] + 22), 0.7, p[3] + 0.35, "IN")
        Turn(g, p[4], 1.05, p[3])
        Fade(g, 0, 1, 0.05, p[3])
        Fade(g, 1, 0, 1.0, p[3] + 0.05, "IN")
        out[#out + 1] = g
    end
    local jolt = w.medal:CreateAnimationGroup()
    Move(jolt, 0, -2, 0.06, 0)
    Move(jolt, 0, 2, 0.3, 0.06, "OUT")
    out[#out + 1] = jolt
end

-- Skinning: a seam sewn round the medallion, stitch after stitch in pale thread, held, then
-- gone; the hide drawn taut a moment (drawn in OnUpdate, as the float's cast ring)
local STITCHES, SEAM_R = 16, SIZE / 2 + 5
local THREAD = { 0.93, 0.84, 0.66 }
G.SEAM = 2.4   -- s, the seam from first stitch to gone
-- A stitch's light (pure): i of n, t s into the seam
function G.Stitch(i, n, t)
    local on = (i - 1) * 0.07
    if t < on then return 0 end
    local a = math.min(1, (t - on) / 0.12)
    if t > 1.7 then a = a * math.max(0, 1 - (t - 1.7) / (G.SEAM - 1.7)) end
    return a * 0.9
end
local function Seam(w, out)
    w.stitches = {}
    for i = 1, STITCHES do
        local line = w.medal.CreateLine and w.medal:CreateLine(nil, "OVERLAY", nil, 3)
        if line then
            local mid, half = (i - 1) / STITCHES * 2 * math.pi, 0.09
            line:SetThickness(1.5)
            line:SetColorTexture(THREAD[1], THREAD[2], THREAD[3], 1)
            line:SetStartPoint("CENTER", w.medal, SEAM_R * math.sin(mid - half), SEAM_R * math.cos(mid - half))
            line:SetEndPoint("CENTER", w.medal, SEAM_R * math.sin(mid + half), SEAM_R * math.cos(mid + half))
            line:SetAlpha(0)
            w.stitches[i] = line
        end
    end
    local tug = w.medal:CreateAnimationGroup()
    Grow(tug, 1, 1.06, 0.15, 0, "OUT")
    Grow(tug, 1.06, 1, 0.5, 0.15, "IN_OUT")
    out[#out + 1] = tug
end
local function SewStep(w, elapsed)
    if not w.seamT then return end
    w.seamT = w.seamT + (elapsed or 0)
    local done = w.seamT >= G.SEAM
    for i, line in ipairs(w.stitches or {}) do line:SetAlpha(done and 0 or G.Stitch(i, STITCHES, w.seamT)) end
    if done then w.seamT = nil end
end

local widgets = {}

local function Build(kind)
    local K = G.KINDS[kind]
    local w = CreateFrame("Frame", "GamepadCompanionGather" .. K.name, UIParent)
    w.kind = kind
    w:SetSize(240, SIZE + 8)
    local x, y = G.HOME[kind][1], G.HOME[kind][2]
    w:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x, y)
    w:SetMovable(true)
    w:SetClampedToScreen(true)
    w:SetFrameStrata("LOW")
    w:SetAlpha(0)
    w:Hide()

    -- the medallion: a soft shadow, the brass rim, the trade's ground, its mark
    local medal = CreateFrame("Frame", nil, w)
    medal:SetSize(SIZE, SIZE)
    medal:SetPoint("LEFT", w, "LEFT", 4, 0)
    w.medal = medal
    Disc(medal, "BACKGROUND", 0, SIZE + 22, { 0, 0, 0 }, 0.45)
    Disc(medal, "BACKGROUND", 1, SIZE + 3, BRASS, 0.95)
    Disc(medal, "BACKGROUND", 2, SIZE, K.ground, 0.96)
    medal.icon = medal:CreateTexture(nil, "ARTWORK")
    medal.icon:SetSize(SIZE - 10, SIZE - 10)
    medal.icon:SetPoint("CENTER")
    medal.icon:SetTexture(K.icon)
    -- (the celebration's lights and bits over the medallion; its bloom under it, as the float's)
    w.glow = CreateFrame("Frame", nil, w)
    w.glow:SetAllPoints(w)
    w.glow:SetFrameLevel((medal:GetFrameLevel() or 0) + 5)
    if medal.CreateMaskTexture then
        local mask = medal:CreateMaskTexture()
        mask:SetTexture(MASK, "CLAMPTOBLACKADDITIVE", "CLAMPTOBLACKADDITIVE")
        mask:SetAllPoints(medal.icon)
        medal.icon:AddMaskTexture(mask)
    end

    -- the words: the trade's name; under it the bar and the count; a quiet line at a cap
    local words = CreateFrame("Frame", nil, w)
    words:SetSize(170, 30)
    words:SetPoint("LEFT", medal, "RIGHT", 15, 0)
    w.words = words
    local function Ink(fs, font, size, c)
        fs:SetFont(font, size, "")
        fs:SetShadowColor(0, 0, 0, 0.9)
        fs:SetShadowOffset(1, -1)
        fs:SetTextColor(c[1], c[2], c[3])
        fs:SetJustifyH("LEFT")
    end
    w.title = words:CreateFontString(nil, "OVERLAY")
    Ink(w.title, TITLE_FONT, 16, PARCHMENT)
    w.title:SetPoint("TOPLEFT", words, "TOPLEFT", 0, 0)
    w.title:SetText(K.name)

    -- the bar: a brass edge, a dark groove, the skill in the trade's own colour
    w.edge = words:CreateTexture(nil, "BACKGROUND", nil, 0)
    w.edge:SetColorTexture(BRASS[1], BRASS[2], BRASS[3], 0.55)
    w.edge:SetSize(BAR_W + 2, BAR_H + 2)
    w.edge:SetPoint("TOPLEFT", w.title, "BOTTOMLEFT", 0, -6)
    w.groove = words:CreateTexture(nil, "BACKGROUND", nil, 1)
    w.groove:SetColorTexture(0.04, 0.035, 0.03, 0.92)
    w.groove:SetSize(BAR_W, BAR_H)
    w.groove:SetPoint("CENTER", w.edge, "CENTER")
    w.fill = words:CreateTexture(nil, "ARTWORK", nil, 0)
    w.fill:SetColorTexture(K.tint[1], K.tint[2], K.tint[3], 1)
    w.fill:SetHeight(BAR_H)
    w.fill:SetPoint("LEFT", w.groove, "LEFT", 0, 0)
    w.sheen = words:CreateTexture(nil, "ARTWORK", nil, 1)
    w.sheen:SetColorTexture(1, 1, 1, 0.22)
    w.sheen:SetHeight(1)
    w.sheen:SetPoint("TOPLEFT", w.fill, "TOPLEFT", 0, 0)
    w.sheen:SetPoint("TOPRIGHT", w.fill, "TOPRIGHT", 0, 0)
    w.count = words:CreateFontString(nil, "OVERLAY")
    Ink(w.count, BODY_FONT, 11, DUST)
    w.count:SetPoint("LEFT", w.edge, "RIGHT", 8, 0)
    w.whisper = words:CreateFontString(nil, "OVERLAY")
    Ink(w.whisper, BODY_FONT, 10, G.TRAIN)
    w.whisper:SetPoint("TOPLEFT", w.edge, "BOTTOMLEFT", 0, -5)

    -- the point: the trade's bloom and its own moment; the count up into place
    w.celebration = {}
    local c = w.celebration
    if kind == "herb" then
        c[#c + 1] = Bloom(w, K.bloom, 0.45, 1.8)
        Leaves(w, c)
    elseif kind == "mine" then
        c[#c + 1] = Bloom(w, K.bloom, 0.30, 1.5)
        Glints(w, c)
    else
        c[#c + 1] = Bloom(w, K.bloom, 0.35, 1.6)
        Seam(w, c)
    end
    local lift = w.count:CreateAnimationGroup()
    Move(lift, 0, 5, 0.01, 0)
    Move(lift, 0, -5, 0.9, 0.01, "OUT")
    Fade(lift, 0.2, 1, 0.9, 0.01)
    c[#c + 1] = lift

    -- fading in and out, as the float
    w.fadeIn = w:CreateAnimationGroup()
    Fade(w.fadeIn, 0, 1, 0.9, 0, "OUT")
    w.fadeIn:SetScript("OnFinished", function() w:SetAlpha(1) end)
    w.fadeOut = w:CreateAnimationGroup()
    Fade(w.fadeOut, 1, 0, 0.7, 0, "IN")
    w.fadeOut:SetScript("OnFinished", function() w:SetAlpha(0); w:Hide() end)

    w.share = nil   -- the bar as drawn (glides to the skill's)
    w:SetScript("OnUpdate", function(_, elapsed) G.Step(w, elapsed) end)
    return w
end

-- The skill now: rank, max (the game's list; FishingLure's reader for any trade)
local function Skill(kind)
    local L = ns.FishingLure
    local rank, max
    if L and L.SkillInfo then rank, max = L.SkillInfo(G.KINDS[kind].name) end
    local now = Call(GetTime) or 0
    local fresh = state.upKind == kind and state.upAt and now - state.upAt < 30
    return G.RankNow(rank, state.told[kind], fresh), max
end

-- A sample's skill in Edit Mode when the trade isn't known
local SAMPLES = { mine = { 112, 150 }, herb = { 87, 150 }, skin = { 64, 75 } }

local function SetShare(w, share)
    w.share = share
    w.fill:SetWidth(math.max(0.01, share * BAR_W))
    w.fill:SetShown(share > 0.004)
    w.sheen:SetShown(share > 0.004)
end

-- The words and the bar's aim
function G.Refresh(w, now)
    local rank, max = Skill(w.kind)
    if not rank and G.editing then rank, max = SAMPLES[w.kind][1], SAMPLES[w.kind][2] end
    w.count:SetText(G.Count(rank, max) or "")
    local ink = state.upKind == w.kind and G.Ink(now, state.upAt) or nil
    ink = ink or DUST
    w.count:SetTextColor(ink[1], ink[2], ink[3])
    local whisper = G.Whisper(rank, max)
    w.whisper:SetText(whisper or "")
    local function H(fs) local v = fs.GetStringHeight and fs:GetStringHeight(); return tonumber(v or 0) or 0 end
    local h = H(w.title) + 6 + BAR_H + 2 + (whisper and (5 + H(w.whisper)) or 0)
    if h > 0 then w.words:SetHeight(h) end
    w.aim = G.Share(rank, max)
    if not w.share then SetShare(w, w.aim) end
    return rank, max
end

local function Show(w, on)
    if (w.on == true) == on then return end
    w.on = on
    if on then
        w.fadeOut:Stop()
        w.share = nil
        w:Show()
        G.Refresh(w, Call(GetTime) or 0)
        w.fadeIn:Play()
    else
        w.fadeIn:Stop()
        w.fadeOut:Play()
    end
end

-- Each widget shown or not, as the state says (Edit Mode: all)
function G.Update(now)
    now = now or Call(GetTime) or 0
    for _, kind in ipairs(G.ORDER) do
        local w = widgets[kind]
        if w then Show(w, G.editing == true or G.Visible(state, kind, now)) end
    end
end

-- While shown: the bar glides, the seam sews, the words and the state each half second
function G.Step(w, elapsed)
    elapsed = elapsed or 0
    if w.aim and w.share and w.share ~= w.aim then
        local d = w.aim - w.share
        SetShare(w, math.abs(d) < 0.002 and w.aim or (w.share + d * math.min(1, elapsed * 3)))
    end
    SewStep(w, elapsed)
    w.tick = (w.tick or 0) - elapsed
    if w.tick > 0 then return end
    w.tick = 0.5
    local now = Call(GetTime) or 0
    G.Refresh(w, now)
    G.Update(now)
end

-- A point, celebrated (the widget shown first: it fades in under the bloom)
function G.Celebrate(kind)
    local w = widgets[kind]
    if not w then return end
    for _, g in ipairs(w.celebration) do g:Stop(); g:Play() end
    if w.stitches then w.seamT = 0 end
end

function G.Frame(kind) return widgets[kind] end

for _, kind in ipairs(G.ORDER) do widgets[kind] = Build(kind) end

---------------------------------------------------------------------------
-- The game: gathering casts, their loot, the skill's points
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
for _, ev in ipairs({ "LOOT_OPENED", "LOOT_CLOSED", "CHAT_MSG_SKILL", "SKILL_LINES_CHANGED" }) do
    pcall(events.RegisterEvent, events, ev)
end
for _, ev in ipairs({ "UNIT_SPELLCAST_START", "UNIT_SPELLCAST_SUCCEEDED", "UNIT_SPELLCAST_STOP",
    "UNIT_SPELLCAST_FAILED", "UNIT_SPELLCAST_INTERRUPTED" }) do
    if not pcall(events.RegisterUnitEvent, events, ev, "player") then pcall(events.RegisterEvent, events, ev) end
end
function G.OnEvent(event, a, b, spellID)
    local now = Call(GetTime) or 0
    if event == "UNIT_SPELLCAST_START" or event == "UNIT_SPELLCAST_SUCCEEDED" then
        if a ~= "player" then return end
        local kind = G.Kind(spellID)
        if not kind then return end
        if event == "UNIT_SPELLCAST_START" then G.Begin(state, kind, now) else G.Got(state, kind, now) end
    elseif event == "UNIT_SPELLCAST_STOP" or event == "UNIT_SPELLCAST_FAILED" or event == "UNIT_SPELLCAST_INTERRUPTED" then
        if a ~= "player" or not state.casting then return end
        G.Stop(state, now)
    elseif event == "LOOT_OPENED" then
        if Call(IsFishingLoot) then return end
        G.Loot(state, true, now)
    elseif event == "LOOT_CLOSED" then
        G.Loot(state, false, now)
    elseif event == "CHAT_MSG_SKILL" then
        local kind, rank = G.SkillUp(a, SKILL_RANK_UP)
        if not kind then return end
        G.Point(state, kind, rank, now)
        G.Update(now)
        local w = widgets[kind]
        if w then G.Refresh(w, now); G.Celebrate(kind) end
        return
    elseif event == "SKILL_LINES_CHANGED" then
        for _, w in pairs(widgets) do if w.on then G.Refresh(w, now) end end
        return
    end
    G.Update(now)
end
events:SetScript("OnEvent", function(_, event, ...) G.OnEvent(event, ...) end)

---------------------------------------------------------------------------
-- Edit Mode: each widget shows (a sample's skill when the trade isn't known) in a box of its
-- own (EditSpots.lua): drag it, its card with it; right-click puts it home. The character's
---------------------------------------------------------------------------
local function Place(kind)
    local w = widgets[kind]
    local x, y = G.Spot(kind)
    w:ClearAllPoints()
    w:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x, y)
end
G.Place = Place

if ns.EditSpots and ns.EditSpots.Add then
    for _, kind in ipairs(G.ORDER) do
        ns.EditSpots.Add({ name = "gather-" .. kind, label = G.KINDS[kind].name, frame = widgets[kind],
            get = function() return G.Spot(kind) end,
            set = function(x, y) G.Setting().pos[kind] = (x and y) and { x, y } or nil end })
    end
end

function G.EditMode(on)
    G.editing = on == true
    G.Update()
    for _, w in pairs(widgets) do if w.on then G.Refresh(w, Call(GetTime) or 0) end end
end
if EventRegistry and EventRegistry.RegisterCallback then
    EventRegistry:RegisterCallback("EditMode.Enter", function() G.EditMode(true) end, G)
    EventRegistry:RegisterCallback("EditMode.Exit", function() G.EditMode(false) end, G)
end
-- (their spots once the character's settings are there)
local placer = CreateFrame("Frame")
pcall(placer.RegisterEvent, placer, "PLAYER_LOGIN")
placer:SetScript("OnEvent", function() for _, kind in ipairs(G.ORDER) do Place(kind) end end)

return G
