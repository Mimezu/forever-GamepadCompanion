-- Two slips of the catch card's paper (FishingToast.lua), in dungeons (the chat card, chosen:
-- everywhere). No sound, no mouse.
--
-- The loot card: a group roll ended. Where the roll frames were: the item (its icon in a ring
-- of its quality's ink, its name in that ink), who won, the roll (Need or Greed) and its number;
-- under it, smaller, the other rolls of the same kind. Read from the game's loot history
-- (C_LootHistory.GetSortedInfoForDrop on LOOT_HISTORY_UPDATE_DROP: both in Forever 1.60.1's
-- client and its own loot history window). A drop is shown once, when its winner is known, and
-- only a drop seen rolling or one that ended just now (a /reload doesn't replay the old ones).
-- Two drops at once: the second follows after D.LOOT_MIN s of the first.
--
-- The chat card: party and instance chat (and, chosen, say and whispers), a line each. A new
-- line comes in at the foot and the card stays D.LINE_HOLD s more; each line fades out on its
-- own after D.LINE_HOLD s. Above the chat box.
--
-- Frame Gambit's Cinematic: both opt in to stay (FrameGambitAPI.RegisterCinematicWindow); each
-- can be kept out of it (the Cards tab: FishingToast's T.SetInCinematic). Their own choices
-- (Cards tab): the loot card's lowest quality, whose wins and place; the chat card's channels,
-- the player's own lines, how many lines and place. Pure: tests/DungeonToasts.lua
local _, ns = ...
local Sh = ns.Shared
local D = {}
ns.DungeonToasts = D

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if ok then return a, b, c, d end
end
local function secret(v) return issecretvalue ~= nil and issecretvalue(v) or false end
-- A value an addon may read, or nil
local function Plain(v) if v == nil or secret(v) then return nil end return v end

D.LOOT_HOLD = 6     -- s the loot card stays
D.LOOT_MIN = 2.5    -- s a loot card stays at least, when another waits
D.LINE_HOLD = 7     -- s a chat line stays
D.MAX_LINES = 5     -- chat lines on the card at most (the oldest goes)
local NBSP, DOT = "\194\160", "\194\183"

---------------------------------------------------------------------------
-- Settings: per character, on unless turned off (the Cards tab). Unset: as at first
---------------------------------------------------------------------------
function D.LootOn() return Sh.CharDB().lootCard ~= false end
function D.SetLootOn(on) Sh.CharDB().lootCard = on and true or false end
function D.ChatOn() return Sh.CharDB().chatCard ~= false end
function D.SetChatOn(on)
    Sh.CharDB().chatCard = on and true or false
    if not on and D.ClearChat then D.ClearChat() end
end

-- The loot card: the lowest quality shown (0: all), whose wins ("all", "mine"), its place
D.QUALITIES = { { 0, "All" }, { 2, "Uncommon" }, { 3, "Rare" }, { 4, "Epic" } }
D.WHOSE = { { "all", "All" }, { "mine", "Mine" } }
D.LOOT_PLACES = { { "rolls", "Rolls" }, { "top", "Top" }, { "centre", "Centre" } }
-- The chat card: its channels, the player's own lines, lines at most, its place
D.CHANNELS = { { "party", "Party" }, { "instance", "Instance" }, { "say", "Say" }, { "whisper", "Whispers" } }
D.CHANNEL_DEFAULT = { party = true, instance = true, say = false, whisper = false }
D.LINE_COUNTS = { { 3, "3" }, { 5, "5" }, { 8, "8" } }
D.CHAT_PLACES = { { "chat", "Chat box" }, { "left", "Left" }, { "top", "Top" } }
D.CHAT_WHERE = { { "dungeons", "Dungeons" }, { "everywhere", "Everywhere" } }

local function Pick(key, list, default)
    local v = Sh.CharDB()[key]
    for _, item in ipairs(list) do if item[1] == v then return v end end
    return default
end
function D.LootQuality() return Pick("lootQuality", D.QUALITIES, 0) end
function D.SetLootQuality(v) Sh.CharDB().lootQuality = v end
function D.LootWhose() return Pick("lootWhose", D.WHOSE, "all") end
function D.SetLootWhose(v) Sh.CharDB().lootWhose = v end
function D.LootPlace() return Pick("lootPlace", D.LOOT_PLACES, "rolls") end
function D.SetLootPlace(v) Sh.CharDB().lootPlace = v end
function D.Channel(key)
    local set = Sh.CharDB().chatChannels
    if type(set) == "table" and set[key] ~= nil then return set[key] == true end
    return D.CHANNEL_DEFAULT[key] == true
end
function D.SetChannel(key, on)
    local char = Sh.CharDB()
    if type(char.chatChannels) ~= "table" then char.chatChannels = {} end
    char.chatChannels[key] = on and true or false
end
function D.ChatMine() return Sh.CharDB().chatMine ~= false end
function D.SetChatMine(on) Sh.CharDB().chatMine = on and true or false end
function D.LineCount() return Pick("chatLines", D.LINE_COUNTS, D.MAX_LINES) end
function D.SetLineCount(v) Sh.CharDB().chatLines = v end
function D.ChatPlace() return Pick("chatPlace", D.CHAT_PLACES, "chat") end
function D.SetChatPlace(v) Sh.CharDB().chatPlace = v end
-- Where the chat card shows: in dungeons (as at first) or everywhere
function D.ChatWhere() return Pick("chatWhere", D.CHAT_WHERE, "dungeons") end
function D.SetChatWhere(v)
    Sh.CharDB().chatWhere = v
    if v ~= "everywhere" and D.ClearChat and not D.InDungeon() then D.ClearChat() end
end
-- The chat card may show here
function D.ChatHere() return D.ChatWhere() == "everywhere" or D.InDungeon() end

-- Frame Gambit's Cinematic: FishingToast's, per card (on unless turned off)
local function Look() return ns.FishingToast end
function D.Allowed(which)
    local T = Look()
    return not (T and T.Allowed) or T.Allowed(which)
end
-- Each card's time (its own, longer or shorter: the Cards tab's Linger)
local function Stay()
    local T = Look()
    return T and T.Stay and T.Stay() or 1
end
local function OptIn(f)
    local api = _G.FrameGambitAPI
    if api and type(api.RegisterCinematicWindow) == "function" then pcall(api.RegisterCinematicWindow, f) end
end

-- In a dungeon (a 5-man instance)
function D.InDungeon()
    local inside, kind = Call(IsInInstance)
    return inside == true and kind == "party"
end

---------------------------------------------------------------------------
-- The loot card's words (pure)
---------------------------------------------------------------------------
-- Enum.EncounterLootDropRollState: NeedMainSpec 0, NeedOffSpec 1, Transmog 2, Greed 3
local STATE = { [0] = "need", [1] = "need", [2] = "transmog", [3] = "greed" }
local KIND_LABEL = { need = "Need", greed = "Greed", transmog = "Transmog" }
function D.RollKind(state)
    state = Plain(state)
    local S = Enum and Enum.EncounterLootDropRollState
    if S and state ~= nil then
        if state == S.NeedMainSpec or state == S.NeedOffSpec then return "need" end
        if state == S.Greed then return "greed" end
        if state == S.Transmog then return "transmog" end
        if S.Greed ~= nil then return nil end
    end
    return STATE[state]
end
function D.KindLabel(kind) return KIND_LABEL[kind] end

-- The quality from a link's colour (the game's item colours)
local QUALITY_HEX = { ["9d9d9d"] = 0, ["ffffff"] = 1, ["1eff00"] = 2, ["0070dd"] = 3, ["a335ee"] = 4, ["ff8000"] = 5 }
function D.LinkQuality(link)
    if type(link) ~= "string" then return nil end
    -- (Forever's links name the quality's colour: |cnIQ3:)
    local iq = tonumber(link:match("|cnIQ(%d+):"))
    if iq then return iq end
    local hex = link:match("|c%x%x(%x%x%x%x%x%x)")
    return hex and QUALITY_HEX[hex:lower()] or nil
end
function D.LinkName(link)
    if type(link) ~= "string" then return nil end
    return link:match("|h%[(.-)%]|h") or link:match("%[(.-)%]")
end
function D.LinkID(link)
    return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end

-- A name without its realm ("Thrall-Nordrassil"; Forever's roll lines: "Dahlia Noir". A
-- character's name has no space)
function D.Short(name)
    name = Plain(name)
    if type(name) ~= "string" then return nil end
    return (name:gsub("[%s%-].*$", ""))
end

-- The card's words for a drop (GetSortedInfoForDrop's): { kicker, title, line1, line2, q, kind }
-- or nil (no winner yet, all passed). Line 2: the other rolls of the winner's kind, highest first
function D.LootWords(info)
    if type(info) ~= "table" then return nil end
    if Plain(info.allPassed) == true then return nil end
    local rolls = type(Plain(info.rollInfos)) == "table" and info.rollInfos or {}
    local winner = type(Plain(info.winner)) == "table" and info.winner or nil
    if not winner then
        for _, r in ipairs(rolls) do if type(r) == "table" and Plain(r.isWinner) == true then winner = r; break end end
    end
    if not winner then return nil end
    local link = Plain(info.itemHyperlink)
    local kind = D.RollKind(winner.state)
    local n = tonumber(Plain(winner.roll))
    local label = KIND_LABEL[kind]
    local w = { kind = kind, q = D.LinkQuality(link), title = D.LinkName(link) or "An item" }
    w.kicker = (label and label:upper() or "WON") .. (n and ("  " .. DOT .. "  " .. n) or "")
    local me = Plain(winner.isSelf) == true
    w.mine = me
    w.line1 = me and "You win" or ((D.Short(winner.playerName) or "Someone") .. " wins")
    local others, wguid = {}, Plain(winner.playerGUID)
    for _, r in ipairs(rolls) do
        local roll = type(r) == "table" and tonumber(Plain(r.roll))
        local same = r == winner or Plain(r.isWinner) == true or (wguid ~= nil and Plain(r.playerGUID) == wguid)
        if roll and not same and D.RollKind(r.state) == kind then
            local name = Plain(r.isSelf) == true and "You" or D.Short(r.playerName)
            if name then others[#others + 1] = { name = name, roll = roll } end
        end
    end
    table.sort(others, function(a, b) return a.roll > b.roll end)
    local parts = {}
    -- (the name and its number never part; the line breaks only after a dot)
    for i, o in ipairs(others) do parts[i] = o.name .. NBSP .. o.roll end
    if #parts > 0 then
        w.line2 = table.concat(parts, NBSP .. DOT .. " ")
    elseif label and not info.noList then
        w.line2 = "Only " .. label .. " roll"
    else
        w.line2 = ""
    end
    w.hold = D.LOOT_HOLD
    return w
end

---------------------------------------------------------------------------
-- The loot card
---------------------------------------------------------------------------
local LW, LH, LM = 290, 94, 14
local loot, lootMotion
local queue, upAt = {}, nil
D.queue = queue

-- Where the roll frames were (or the top, the centre: the Cards tab); y: the rise.
-- GroupLootContainer has a place only while a roll frame shows: hidden with the last one, the
-- game clears its points (ManagedFrameSystem RemoveManagedFrame), and the card shows just then.
-- On a box with no place the card was drawn nowhere (Uldaman 2026-12-02: 13 rolls, no card,
-- the trace said "shown"). So the box's spot is kept while it has one (screen pixels: its
-- centre, its foot) and the card goes there after; never seen: above the bars
D.boxSpot = nil
local function BoxPlaced(box)
    if not (type(box) == "table" and Call(box.IsShown, box)) then return false end
    local n = Call(box.GetNumPoints, box)
    return type(n) == "number" and not secret(n) and n > 0
end
local function KeepBoxSpot(box)
    local x, b, k = Call(box.GetCenter, box), Call(box.GetBottom, box), Call(box.GetEffectiveScale, box)
    if type(x) == "number" and type(b) == "number" and type(k) == "number" and not (secret(x) or secret(b) or secret(k)) then
        local spot = D.boxSpot or {}
        spot.x, spot.bottom = x * k, b * k
        D.boxSpot = spot
    end
end
local function LootAnchor(y)
    local box, place = _G.GroupLootContainer, D.LootPlace()
    loot:ClearAllPoints()
    if place == "top" then
        loot:SetPoint("TOP", UIParent, "TOP", 0, -150 + (y or 0))
    elseif place == "centre" then
        loot:SetPoint("BOTTOM", UIParent, "CENTER", 0, 90 + (y or 0))
    elseif BoxPlaced(box) then
        KeepBoxSpot(box)
        loot:SetPoint("BOTTOM", box, "BOTTOM", 0, 6 + (y or 0))
    elseif D.boxSpot then
        local k = Call(loot.GetEffectiveScale, loot) or 1
        if type(k) ~= "number" or secret(k) or k <= 0 then k = 1 end
        loot:SetPoint("BOTTOM", UIParent, "BOTTOMLEFT", D.boxSpot.x / k, D.boxSpot.bottom / k + 6 + (y or 0))
    else
        loot:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 300 + (y or 0))
    end
end
D.LootAnchor = function(y) if loot then LootAnchor(y) end end
-- The box's spot while rolls are up (reads only): after Blizzard places it, and just after a roll starts
function D.KeepBoxSpot()
    local box = _G.GroupLootContainer
    if BoxPlaced(box) then KeepBoxSpot(box) end
end
if hooksecurefunc and type(_G.GroupLootContainer_Update) == "function" then
    hooksecurefunc("GroupLootContainer_Update", function() D.KeepBoxSpot() end)
end

local function Height(fs)
    local h = fs and fs.GetStringHeight and Call(fs.GetStringHeight, fs)
    if type(h) ~= "number" or secret(h) then return nil end
    return h
end

local ShowLoot
local function BuildLoot()
    local T = ns.FishingToast
    if not (T and T.Slip and T.Motion) then return nil end
    local f = T.Slip("GamepadCompanionLootCard", LW, LH, LM)
    f:SetFrameStrata("MEDIUM")
    lootMotion = T.Motion(f, LootAnchor, "loot")
    OptIn(f)
    f:SetScript("OnUpdate", function(_, elapsed)
        local phase = lootMotion.Step(elapsed)
        -- (the next drop, once this one was read)
        if #queue > 0 and (not phase or (phase == "hold" and upAt and (Call(GetTime) or 0) - upAt >= D.LOOT_MIN)) then
            ShowLoot(table.remove(queue, 1))
        end
    end)
    return f
end

-- Fills and shows the card: w = D.LootWords', icon
function ShowLoot(entry)
    if not loot then loot = BuildLoot() end
    if not loot then return nil end
    local T, w = ns.FishingToast, entry.w
    T.FillSlip(loot, w, entry.icon, T.RINGS[w.q or 1] or T.RINGS[1])
    -- the title in its quality's ink (the parchment's, never the game's neon)
    local ink = (w.q or 1) >= 2 and T.RINGS[w.q] or nil
    if ink then loot.title:SetTextColor(ink[1], ink[2], ink[3]) end
    -- the other rolls: two lines at most, the card grows to hold them
    local room = LW - (LM + 46) - LM
    loot.line2:SetFont(T.BODY_FONT, 11, "")
    loot.line2:SetWidth(room)
    if loot.line2.SetWordWrap then loot.line2:SetWordWrap(true) end
    if loot.line2.SetMaxLines then loot.line2:SetMaxLines(2) end
    loot.line2:SetText(w.line2 or "")
    local h = Height(loot.line2)
    loot:SetHeight((h and h > 16) and (LH + 13) or LH)
    lootMotion.Show(w.hold or D.LOOT_HOLD)
    upAt = Call(GetTime) or 0
    D.lootShown = w
    return w
end

function D.LootPhase() return lootMotion and lootMotion.Phase() end
function D.LootStep(elapsed) return lootMotion and lootMotion.Step(elapsed) end

local function Icon(link)
    local id = D.LinkID(link)
    local icon = id and C_Item and Call(C_Item.GetItemIconByID, id)
    return Plain(icon) or "Interface\\Icons\\INV_Misc_QuestionMark"
end

-- Queues a drop's words; shown now when nothing is up
function D.QueueLoot(w, icon)
    local entry = { w = w, icon = icon }
    if not (lootMotion and lootMotion.Phase()) and #queue == 0 then return ShowLoot(entry) end
    queue[#queue + 1] = entry
    return w
end

-- Drops seen rolling, and shown: by encounter, list key and start
local rolling, done = {}, {}
function D.ForgetLoot() rolling, done = {}, {}; for i = #queue, 1, -1 do queue[i] = nil end end

-- The roll trace: GamepadCompanionTraceDB.loot, the last 60 lines (each roll event and what
-- the card did). /gpc cards loot prints it
function D.Trace(line)
    if type(GamepadCompanionTraceDB) ~= "table" then GamepadCompanionTraceDB = {} end
    local t = GamepadCompanionTraceDB
    t.loot = type(t.loot) == "table" and t.loot or {}
    t.loot[#t.loot + 1] = ("%s %s"):format(Call(date, "%H:%M:%S") or "", tostring(line))
    while #t.loot > 60 do table.remove(t.loot, 1) end
end
function D.TraceLines()
    local t = type(GamepadCompanionTraceDB) == "table" and GamepadCompanionTraceDB.loot
    return type(t) == "table" and t or {}
end

-- Settled: D.SETTLE s after login or a loading screen (the history's replays come before)
D.SETTLE = 8
D.SAME = 30   -- s: a drop offered by both the history and the chat is shown once
local enteredAt = -math.huge
function D.Entered(at) enteredAt = at or (Call(GetTime) or 0) end
local function Settled() return (Call(GetTime) or 0) - enteredAt >= D.SETTLE end

-- Ended just now (its time not long past): a /reload's replay is not
local function JustEnded(info)
    local H = C_LootHistory
    local now = H and tonumber(Plain(Call(H.GetLootHistoryTime)))
    local start, length = tonumber(Plain(info.startTime)), tonumber(Plain(info.duration))
    if not (now and start and length and length > 0) then return false end
    return now - start <= length * 1.2
end

-- LOOT_HISTORY_UPDATE_DROP: the drop's state now
function D.OnDrop(encounterID, listKey)
    local H = C_LootHistory
    if not (H and H.GetSortedInfoForDrop) then return nil end
    encounterID, listKey = Plain(encounterID), Plain(listKey)
    if encounterID == nil or listKey == nil then return nil end
    local info = Call(H.GetSortedInfoForDrop, encounterID, listKey)
    if type(info) ~= "table" then return nil end
    local key = tostring(encounterID) .. ":" .. tostring(listKey) .. ":" .. tostring(Plain(info.startTime))
    if done[key] then return nil end
    local link = Plain(info.itemHyperlink)
    local w = D.LootWords(info)
    if not w then
        if Plain(info.allPassed) ~= true and not rolling[key] then
            rolling[key] = true
            D.Trace(("drop %s: rolling %s"):format(key, tostring(D.LinkName(link))))
        end
        return nil
    end
    -- (a drop that ended before this session, sent again at login or a /reload: not shown)
    if not (rolling[key] or JustEnded(info) or Settled()) then
        done[key] = true
        D.Trace(("drop %s: old, not shown"):format(key))
        return nil
    end
    done[key], rolling[key] = true, nil
    D.Trace(("drop %s: %s won %s (%s %s)"):format(key, tostring(w.line1), tostring(w.title), tostring(w.kind),
        tostring(Plain(info.winner) and Plain(info.winner.roll))))
    return D.Offer(w, link, "history")
end

-- A won drop's words, from the loot history or the chat: shown once per item and winner, if
-- the card is on, here, and the drop passes the Cards tab's choices
local offered = {}
function D.Offer(w, link, from)
    local now = Call(GetTime) or 0
    local id = D.LinkID(link) or w.title
    local who = w.mine and "@me" or w.line1
    -- (one card a drop: the other source, or the same winner again, within D.SAME s is the same
    -- drop; the same source with another winner is a second one of that item)
    local last = offered[id]
    if last and now - last.at < D.SAME and (last.from ~= from or last.who == who) then
        D.Trace(("%s: %s already shown"):format(from, tostring(w.title)))
        return nil
    end
    local why = not D.LootOn() and "off" or not D.InDungeon() and "not in a dungeon" or not D.Allowed("loot") and "Cinematic"
        or (D.LootWhose() == "mine" and not w.mine) and "not mine" or (w.q and w.q < D.LootQuality()) and "below quality"
    if why then D.Trace(("%s: %s, not shown"):format(from, why)); return nil end
    offered[id] = { at = now, from = from, who = who }
    D.Trace(("%s: shown %s"):format(from, tostring(w.title)))
    return D.QueueLoot(w, Icon(link))
end

---------------------------------------------------------------------------
-- The loot chat (CHAT_MSG_LOOT): the same rolls in the game's own words, read with its own
-- strings (LOOT_ROLL_ROLLED_NEED "Need Roll - %d for %s by %s", LOOT_ROLL_WON_NO_SPAM_NEED
-- "%1$s won: %3$s (Need - %2$d)", LOOT_ROLL_YOU_WON ...). Each roll line is kept by item; a
-- won line makes the card. Pure: D.ChatPattern, D.ChatMatch, D.OnLootChat
---------------------------------------------------------------------------
-- A format string as a pattern: captures in order, and the argument each one is
function D.ChatPattern(fmt)
    if type(fmt) ~= "string" or fmt == "" then return nil end
    -- (the line's loot history link before the words: not in the chat's text we read)
    fmt = fmt:gsub("|HlootHistory:[^|]*|h.-|h:?%s*", "")
    local out, order, i, n = {}, {}, 1, 0
    while i <= #fmt do
        local c = fmt:sub(i, i)
        if c == "%" then
            local pos, conv = fmt:match("^%%(%d)%$([sd])", i)
            local skip = 4
            if not conv then conv = fmt:match("^%%([sd])", i); skip = 2 end
            if conv then
                n = n + 1
                order[#order + 1] = tonumber(pos) or n
                out[#out + 1] = conv == "d" and "(%d+)" or "(.-)"
                i = i + skip
            else
                out[#out + 1] = "%%"
                i = i + (fmt:sub(i + 1, i + 1) == "%" and 2 or 1)
            end
        elseif c:find("[%(%)%.%+%-%*%?%[%]%^%$]") then
            out[#out + 1] = "%" .. c
            i = i + 1
        else
            out[#out + 1] = c
            i = i + 1
        end
    end
    return { pattern = "^" .. table.concat(out) .. "$", order = order }
end

-- A line's words as the format's arguments (by their place in it), or nil
local function Clean(text)
    return (text:gsub("|Hplayer:[^|]*|h%[?([^%]|]*)%]?|h", "%1"))
end
function D.ChatMatch(p, text)
    if not p or type(text) ~= "string" then return nil end
    text = text:gsub("|HlootHistory:[^|]*|h.-|h:?%s*", "")
    local caps = { text:match(p.pattern) }
    if #caps == 0 then caps = { Clean(text):match(p.pattern) } end
    if #caps == 0 then return nil end
    local args = {}
    for k, at in ipairs(p.order) do
        local v = caps[k]
        if type(v) == "string" and not v:find("|Hitem:", 1, true) then
            v = Clean(v):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[^:]*:", ""):gsub("|r", "")
        end
        args[at] = v
    end
    return args
end

-- The arguments' item link, number and name, whatever their order
local function Parts(args)
    local link, n, name
    for _, v in pairs(args or {}) do
        if type(v) == "string" then
            if v:find("|Hitem:", 1, true) then link = link or v
            elseif not n and v:match("^%d+$") then n = tonumber(v)
            elseif v ~= "" then name = name or v end
        end
    end
    return link, n, name
end

-- The game's strings, read once: { global, what, kind }. rolled: one roll; won (its kind and
-- number in it, or not); youWon the same for the player
local CHAT_STRINGS = {
    { "LOOT_ROLL_ROLLED_NEED", "rolled", "need" }, { "LOOT_ROLL_ROLLED_GREED", "rolled", "greed" },
    { "LOOT_ROLL_ROLLED_TRANSMOG", "rolled", "transmog" },
    { "LOOT_ROLL_YOU_WON_NO_SPAM_NEED", "youWon", "need" }, { "LOOT_ROLL_YOU_WON_NO_SPAM_NEED_OFF_SPEC", "youWon", "need" },
    { "LOOT_ROLL_YOU_WON_NO_SPAM_GREED", "youWon", "greed" }, { "LOOT_ROLL_YOU_WON_NO_SPAM_TRANSMOG", "youWon", "transmog" },
    { "LOOT_ROLL_WON_NO_SPAM_NEED", "won", "need" }, { "LOOT_ROLL_WON_NO_SPAM_NEED_OFF_SPEC", "won", "need" },
    { "LOOT_ROLL_WON_NO_SPAM_GREED", "won", "greed" }, { "LOOT_ROLL_WON_NO_SPAM_TRANSMOGRIFICATION", "won", "transmog" },
    { "LOOT_ROLL_YOU_WON", "youWon" }, { "LOOT_ROLL_WON", "won" },
}
local chatPatterns
function D.ChatPatterns(reset)
    if chatPatterns and not reset then return chatPatterns end
    chatPatterns = {}
    for _, s in ipairs(CHAT_STRINGS) do
        local p = D.ChatPattern(_G[s[1]])
        if p then chatPatterns[#chatPatterns + 1] = { name = s[1], what = s[2], kind = s[3], p = p } end
    end
    return chatPatterns
end

-- Whether a name in a roll line is the player's (Forever may add a surname)
local function IsMe(name)
    local me = Plain(Call(UnitName, "player"))
    if type(me) ~= "string" or type(name) ~= "string" then return false end
    return name == me or name:sub(1, #me + 1) == me .. " " or name:sub(1, #me + 1) == me .. "-"
end
D.IsMe = IsMe

local STATE_OF = { need = 0, greed = 3, transmog = 2 }
local heard = {}   -- item id -> { at, link, rolls = { name -> { name, kind, n, me } } }
D.heard = heard

-- A loot chat line: a roll kept, or a won drop made into the card's words (and offered)
function D.OnLootChat(text)
    if secret(text) then D.Trace("chat: a secret loot line"); return nil end
    if type(text) ~= "string" then return nil end
    local now = Call(GetTime) or 0
    for _, c in ipairs(D.ChatPatterns()) do
        local args = D.ChatMatch(c.p, text)
        if args then
            local link, n, name = Parts(args)
            local id = D.LinkID(link)
            if not id then return nil end
            local item = heard[id]
            if not item or now - item.at > 300 then item = { rolls = {} }; heard[id] = item end
            item.at, item.link = now, link
            if c.what == "rolled" then
                if name and n then
                    item.rolls[name] = { name = name, kind = c.kind, n = n, me = IsMe(name) }
                    D.Trace(("chat: %s %s %d for %s"):format(tostring(name), c.kind, n, tostring(D.LinkName(link))))
                end
                return nil
            end
            -- won: the winner's kind and number from the line, else from the roll heard
            local me = c.what == "youWon" or IsMe(name)
            local theirs
            for _, r in pairs(item.rolls) do if (me and r.me) or (not me and r.name == name) then theirs = r end end
            local kind = c.kind or (theirs and theirs.kind)
            n = n or (theirs and theirs.n)
            local winner = { playerName = me and (Plain(Call(UnitName, "player")) or name) or name, state = STATE_OF[kind],
                roll = n, isSelf = me, isWinner = true }
            local infos, count = { winner }, 0
            for _, r in pairs(item.rolls) do
                count = count + 1
                if r ~= theirs then
                    infos[#infos + 1] = { playerName = r.name, isSelf = r.me, state = STATE_OF[r.kind], roll = r.n }
                end
            end
            heard[id] = nil
            D.Trace(("chat: %s won %s (%s %s; %d rolls heard)"):format(me and "you" or tostring(name),
                tostring(D.LinkName(link)), tostring(kind), tostring(n), count))
            local w = D.LootWords({ itemHyperlink = link, winner = winner, rollInfos = infos, noList = count == 0 })
            if not w then return nil end
            return D.Offer(w, link, "chat")
        end
    end
    -- (a roll's line the strings didn't read: kept whole, for the next run's proof)
    if text:find("|HlootHistory:", 1, true) then D.Trace("chat: unread " .. text:gsub("|", "!"):sub(1, 160)) end
    return nil
end

---------------------------------------------------------------------------
-- The chat card: lines from the foot up, each with its own clock
---------------------------------------------------------------------------
local CW, CM, NAME_W, TOP, FOOT, GAP = 300, 14, 74, 31, 11, 4
local IN = 0.25   -- s a new line takes to come in
local OUT = 0.6   -- s a line takes to fade
local chat, chatMotion
local lines = {}   -- oldest first: { name, text, me, age, row }
D.lines = lines
local held = false   -- Edit Mode's sample: the lines stay

-- Above the chat box (its tabs clear), wherever it is (or the left, the top: the Cards tab);
-- y: the rise
local function ChatAnchor(y)
    local box, place = _G.ChatFrame1, D.ChatPlace()
    chat:ClearAllPoints()
    if place == "left" then
        chat:SetPoint("BOTTOMLEFT", UIParent, "LEFT", 38, -40 + (y or 0))
    elseif place == "top" then
        chat:SetPoint("TOP", UIParent, "TOP", 0, -110 + (y or 0))
    elseif box then
        chat:SetPoint("BOTTOMLEFT", box, "TOPLEFT", -4, 34 + (y or 0))
    else
        chat:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 38, 284 + (y or 0))
    end
end

local rows = {}   -- pooled { name, text }
local function Row()
    local T = ns.FishingToast
    local r = table.remove(rows)
    if r then return r end
    r = {}
    r.name = T.Text(chat, T.BODY_FONT, 11, T.LAPIS)
    r.name:SetWidth(NAME_W)
    r.text = T.Text(chat, T.BODY_FONT, 12, T.INK)
    r.text:SetWidth(CW - CM - NAME_W - 8 - CM)
    if r.text.SetWordWrap then r.text:SetWordWrap(true) end
    if r.text.SetMaxLines then r.text:SetMaxLines(3) end
    return r
end
local function Free(r)
    r.name:Hide(); r.text:Hide()
    rows[#rows + 1] = r
end

local function BuildChat()
    local T = ns.FishingToast
    if not (T and T.Slip and T.Motion and T.Paper) then return nil end
    local f = CreateFrame("Frame", "GamepadCompanionChatCard", UIParent)
    f:SetSize(CW, TOP + FOOT + 16)
    f:SetFrameStrata("MEDIUM")
    f:SetClampedToScreen(true)
    if f.EnableMouse then f:EnableMouse(false) end
    f:SetAlpha(0)
    f:Hide()
    f.w, f.m = CW, CM
    T.Paper(f)
    T.Kicker(f, CM, -17)
    chat = f
    chatMotion = T.Motion(f, ChatAnchor, "chat")
    f:SetScript("OnUpdate", function(_, elapsed) D.ChatStep(elapsed) end)
    OptIn(f)
    return f
end

-- Lays the lines out from the foot up; the card's height follows. Each line's place eases
-- toward its own (shift: s since the last frame, 0 to place them at once). True while any
-- still moves (laid out each frame only then)
local shownH, settling
local function Ease(from, to, shift)
    if not from or shift <= 0 or math.abs(to - from) < 0.5 then return to end
    return from + (to - from) * math.min(1, shift * 12)
end
local function Layout(shift)
    local y, moving = FOOT, false
    for i = #lines, 1, -1 do
        local l = lines[i]
        local h = math.max(14, Height(l.row.text) or 14)
        l.ty = y
        l.y = Ease(l.y, y, shift)
        if l.y ~= y then moving = true end
        l.row.text:ClearAllPoints()
        l.row.text:SetPoint("BOTTOMLEFT", chat, "BOTTOMLEFT", CM + NAME_W + 8, l.y)
        l.row.name:ClearAllPoints()
        l.row.name:SetPoint("TOPLEFT", l.row.text, "TOPLEFT", -(NAME_W + 8), -1)
        y = y + h + GAP
    end
    local want = y - GAP + TOP - 4
    shownH = Ease(shownH, want, shift)
    if shownH ~= want then moving = true end
    chat:SetHeight(math.floor(shownH + 0.5))
    return moving
end

-- The card fades out with its lines; now: the lines go at once (a new sample follows)
function D.ClearChat(now)
    if now then
        for i = #lines, 1, -1 do Free(table.remove(lines, i).row) end
        shownH = nil
    end
    if chatMotion then chatMotion.Hold(false); chatMotion.Hide() end
end

-- Each frame: the lines' clocks, their fade, the card's motion
function D.ChatStep(elapsed)
    if not chatMotion then return nil end
    elapsed = elapsed or 0
    local phase = chatMotion.Step(elapsed)
    if not phase then
        -- (the card faded: its lines go with it)
        for i = #lines, 1, -1 do Free(table.remove(lines, i).row) end
        shownH = nil
        return nil
    end
    local removed, hold = false, D.LINE_HOLD * Stay()
    for i = #lines, 1, -1 do
        local l = lines[i]
        if not held and phase ~= "out" then l.age = l.age + elapsed end
        l.fresh = math.min(IN, (l.fresh or 0) + elapsed)
        local a = l.fresh / IN
        -- (the newest fades with the card)
        local gone = i < #lines and l.age > hold
        if gone then a = math.min(a, 1 - (l.age - hold) / OUT) end
        if gone and a <= 0 then
            Free(table.remove(lines, i).row)
            removed = true
        else
            l.row.name:SetAlpha(a); l.row.text:SetAlpha(a)
        end
    end
    if removed or settling then settling = Layout(elapsed) end
    return phase
end

-- A channel's kicker and its names' ink
local KICKERS = { party = "PARTY", instance = "PARTY", say = "SAY", whisper = "WHISPER" }
local function NameInk(T, channel, me)
    if me then return T.INK_FADED end
    if channel == "whisper" then return T.RUBRIC end
    if channel == "say" then return T.INK end
    return T.LAPIS
end

-- One line said: name (the sender), text, me (the player's own), channel (D.CHANNELS' key)
function D.AddLine(name, text, me, channel)
    if not chat then BuildChat() end
    if not chat then return nil end
    local T = ns.FishingToast
    while #lines >= D.LineCount() do Free(table.remove(lines, 1).row) end
    local l = { age = 0, me = me, row = Row() }
    -- (a secret name or text is shown as it is, never read)
    l.name = secret(name) and name or (D.Short(name) or "?")
    l.text = text
    l.row.name:SetText(l.name)
    local ink = NameInk(T, channel, me)
    l.row.name:SetTextColor(ink[1], ink[2], ink[3])
    l.row.text:SetText(text)
    l.row.name:SetAlpha(0); l.row.text:SetAlpha(0)
    l.row.name:Show(); l.row.text:Show()
    lines[#lines + 1] = l
    T.SetKicker(chat, KICKERS[channel] or "PARTY", CW - CM)
    settling = Layout(lines[2] and 1 / 60 or 0)
    chatMotion.Show(D.LINE_HOLD)
    return l
end

function D.ChatPhase() return chatMotion and chatMotion.Phase() end

-- The chat events and their channel
local CHAT_EVENTS = { CHAT_MSG_PARTY = "party", CHAT_MSG_PARTY_LEADER = "party", CHAT_MSG_INSTANCE_CHAT = "instance",
    CHAT_MSG_INSTANCE_CHAT_LEADER = "instance", CHAT_MSG_SAY = "say", CHAT_MSG_WHISPER = "whisper" }
D.CHAT_EVENTS = CHAT_EVENTS

-- A chat event's text, sender and channel (party when none is given)
function D.OnChat(text, sender, guid, channel)
    channel = channel or "party"
    if not (D.ChatOn() and D.ChatHere() and D.Allowed("chat") and D.Channel(channel)) then return nil end
    if text == nil or (not secret(text) and text == "") then return nil end
    local mine = Plain(guid) ~= nil and Plain(guid) == Plain(Call(UnitGUID, "player"))
    if mine and not D.ChatMine() then return nil end
    return D.AddLine(sender, text, mine, channel)
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
for ev in pairs(CHAT_EVENTS) do pcall(events.RegisterEvent, events, ev) end
D.Entered()
for _, ev in ipairs({ "LOOT_HISTORY_UPDATE_DROP", "LOOT_HISTORY_CLEAR_HISTORY", "PLAYER_ENTERING_WORLD", "CHAT_MSG_LOOT",
    "START_LOOT_ROLL", "LOOT_ROLLS_COMPLETE", "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED" }) do
    pcall(events.RegisterEvent, events, ev)
end
events:SetScript("OnEvent", function(_, event, ...)
    if event == "LOOT_HISTORY_UPDATE_DROP" then
        D.OnDrop(...)
    elseif event == "CHAT_MSG_LOOT" then
        D.OnLootChat((...))
    elseif event == "START_LOOT_ROLL" or event == "LOOT_ROLLS_COMPLETE" then
        -- (the roll frames' spot, for the card after the last one goes)
        if event == "START_LOOT_ROLL" and C_Timer and C_Timer.After then C_Timer.After(0, D.KeepBoxSpot) end
        -- (traced only: what the game sends, for the next run's proof)
        local rollID = ...
        local link = type(GetLootRollItemLink) == "function" and Plain(Call(GetLootRollItemLink, rollID)) or nil
        D.Trace(("%s %s %s"):format(event, tostring(Plain(rollID)), tostring(D.LinkName(link))))
    elseif event == "UI_SCALE_CHANGED" or event == "DISPLAY_SIZE_CHANGED" then
        -- (the roll box's kept spot is in screen pixels: seen again at the next roll)
        D.boxSpot = nil
    elseif event == "LOOT_HISTORY_CLEAR_HISTORY" then
        D.ForgetLoot()
    elseif event == "PLAYER_ENTERING_WORLD" then
        D.Entered()
        -- (out of the dungeon, the chat card kept to dungeons: it goes at once)
        if not D.ChatHere() then D.ClearChat() end
    else
        local text, sender = ...
        D.OnChat(text, sender, select(12, ...), CHAT_EVENTS[event])
    end
end)

-- Edit Mode: a sample of each rests in its place while it's moved
function D.EditMode(on)
    if on then
        if not loot then loot = BuildLoot() end
        if loot then
            lootMotion.Hold(true)
            ShowLoot({ icon = C_Item and Call(C_Item.GetItemIconByID, 6505) or nil, w = D.LootWords({
                itemHyperlink = "|cff1eff00|Hitem:6505::::|h[Crescent Staff]|h|r",
                winner = { playerName = "Thrall", state = 0, roll = 87, isWinner = true },
                rollInfos = { { playerName = "Jaina", state = 0, roll = 64 }, { playerName = "Varian", state = 3, roll = 90 } },
            }) })
        end
        if not chat then BuildChat() end
        if chat then
            D.ClearChat(true)
            held = true
            chatMotion.Hold(true)
            D.AddLine("Thrall", "Pull after drink", false, "party")
            D.AddLine("Jaina", "Ready", false, "party")
        end
    else
        held = false
        if lootMotion then lootMotion.Hold(false); lootMotion.Hide() end
        if chatMotion then D.ClearChat() end
    end
end
if EventRegistry and EventRegistry.RegisterCallback then
    EventRegistry:RegisterCallback("EditMode.Enter", function() D.EditMode(true) end, D)
    EventRegistry:RegisterCallback("EditMode.Exit", function() D.EditMode(false) end, D)
end
