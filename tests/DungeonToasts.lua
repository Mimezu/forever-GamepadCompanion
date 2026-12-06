-- The dungeon cards: the loot card's words for a drop (the winner, the roll, the other rolls of
-- its kind), a drop shown once and only when seen rolling or just ended, in dungeons, the queue;
-- the chat card's lines, their clocks, the cap, the card kept up by a new line.
-- lua5.1 tests/DungeonToasts.lua <addon folder>
local root = arg[1] or "."
local failures, checks = 0, 0
local function check(ok, label)
    checks = checks + 1
    if not ok then failures = failures + 1; io.write("FAIL: " .. label .. "\n") end
end
local function eq(a, b, label) check(a == b, label .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")") end

-- Game stubs: any frame method is a no-op; font strings keep their text, width and alpha
local frames, onEvent = {}, nil
local function Obj()
    local o = {}
    return setmetatable(o, { __index = function(t, k)
        if k == "SetText" then return function(self, v) self.text = v end end
        if k == "GetText" then return function(self) return self.text end end
        if k == "SetWidth" then return function(self, v) self.width = v end end
        if k == "SetHeight" then return function(self, v) self.height = v end end
        if k == "SetAlpha" then return function(self, v) self.alpha = v end end
        if k == "Show" then return function(self) self.shown = true end end
        if k == "Hide" then return function(self) self.shown = false end end
        if k == "SetTextColor" then return function(self, r, g, b) self.color = { r, g, b } end end
        if k == "SetPoint" then return function(self, ...) self.point = { ... } end end
        if k == "SetScript" then return function(self, name, f)
            local sc = rawget(self, "scripts") or {}; rawset(self, "scripts", sc); sc[name] = f
            if name == "OnEvent" then onEvent = f end
        end end
        if k == "GetStringWidth" or k == "GetUnboundedStringWidth" then return function(self) return #(self.text or "") * 7 end end
        if k == "GetStringHeight" then return function(self)
            local w = rawget(self, "width")
            return (w and w > 0 and #(self.text or "") * 6 > w) and 26 or 13
        end end
        if k:match("^Create") then return function() return Obj() end end
        return function() end
    end })
end
CreateFrame = function(_, name) local f = Obj(); if name then frames[name] = f end; return f end
UIParent = Obj()
local clock = 100
GetTime = function() return clock end
time = function() return 1795000000 end
date = os.date
local inside, kind = true, "party"
IsInInstance = function() return inside, kind end
UnitGUID = function() return "Player-1-ME" end
Enum = { EncounterLootDropRollState = { NeedMainSpec = 0, NeedOffSpec = 1, Transmog = 2, Greed = 3, NoRoll = 4, Pass = 5 } }
local SECRET = "<secret>"
issecretvalue = function(v) return v == SECRET end
local drops, historyTime = {}, 1000
C_LootHistory = {
    GetSortedInfoForDrop = function(e, k) return drops[e .. ":" .. k] end,
    GetLootHistoryTime = function() return historyTime end,
}
C_Item = { GetItemIconByID = function(id) return "icon" .. id end }
local registered = {}
FrameGambitAPI = { RegisterCinematicWindow = function(f) registered[f] = true; return true end }

local char = {}
local ns = { Shared = { CharDB = function() return char end, State = function() return char end }, FishingLure = { Setting = function()
    char.fishing = char.fishing or {}; return char.fishing end } }
assert(loadfile(root .. "/FishingJournal.lua"))("GamepadCompanion", ns)
assert(loadfile(root .. "/FishingToast.lua"))("GamepadCompanion", ns)
assert(loadfile(root .. "/DungeonToasts.lua"))("GamepadCompanion", ns)
local D, T = ns.DungeonToasts, ns.FishingToast
local NB, DOT = "\194\160", "\194\183"

local STAFF = "|cff1eff00|Hitem:6505::::|h[Crescent Staff]|h|r"
local BLUE = "|cff0070dd|Hitem:6909::::|h[Strike of the Hydra]|h|r"
local function Roll(name, state, roll, extra)
    local r = { playerName = name, playerGUID = "Player-1-" .. name, state = state, roll = roll }
    for k, v in pairs(extra or {}) do r[k] = v end
    return r
end

---------------------------------------------------------------------------
-- Words
---------------------------------------------------------------------------
eq(D.RollKind(0), "need", "need (main spec)")
eq(D.RollKind(1), "need", "need (off spec)")
eq(D.RollKind(3), "greed", "greed")
eq(D.RollKind(5), nil, "pass is no kind")
eq(D.RollKind(4), nil, "no roll is no kind")
eq(D.LinkQuality(STAFF), 2, "a green link's quality")
eq(D.LinkQuality(BLUE), 3, "a blue link's quality")
eq(D.LinkName(STAFF), "Crescent Staff", "a link's name")
eq(D.LinkID(STAFF), 6505, "a link's item id")
eq(D.Short("Thrall-Nordrassil"), "Thrall", "the realm goes")

-- A Need win: the other Need rolls, highest first; greed and passes not
local winner = Roll("Thrall", 0, 87, { isWinner = true })
local w = D.LootWords({ itemHyperlink = STAFF, winner = winner, rollInfos = {
    winner, Roll("Arthas", 1, 12), Roll("Jaina", 0, 64), Roll("Varian", 3, 90), Roll("Me", 5, nil, { isSelf = true }),
} })
eq(w.kicker, "NEED  " .. DOT .. "  87", "need win: the kicker")
eq(w.title, "Crescent Staff", "need win: the item")
eq(w.q, 2, "need win: the quality")
eq(w.line1, "Thrall wins", "need win: who")
eq(w.line2, "Jaina" .. NB .. "64" .. NB .. DOT .. " Arthas" .. NB .. "12", "need win: the other need rolls")

-- A Greed win, the player's own: the other Greed rolls; the winner known by isWinner alone
local mine = Roll("Me", 3, 77, { isSelf = true, isWinner = true })
w = D.LootWords({ itemHyperlink = BLUE, rollInfos = { mine, Roll("Jaina", 3, 40), Roll("Thrall", 5), Roll("Anduin", 3, 76) } })
eq(w.kicker, "GREED  " .. DOT .. "  77", "greed win: the kicker")
eq(w.line1, "You win", "greed win: the player")
eq(w.line2, "Anduin" .. NB .. "76" .. NB .. DOT .. " Jaina" .. NB .. "40", "greed win: the other greed rolls")

-- The winner's own entry, a separate table: known by its GUID
w = D.LootWords({ itemHyperlink = STAFF, winner = Roll("Thrall", 0, 50), rollInfos = { Roll("Thrall", 0, 50) } })
eq(w.line2, "Only Need roll", "the only roll of its kind")
eq(D.LootWords({ itemHyperlink = STAFF, allPassed = true, rollInfos = {} }), nil, "all passed: no card")
eq(D.LootWords({ itemHyperlink = STAFF, rollInfos = { Roll("Jaina", 0, nil) } }), nil, "no winner yet: no card")
eq(D.LootWords({ itemHyperlink = STAFF, winner = { playerName = SECRET, state = 0, roll = 9 }, rollInfos = {} }).line1,
    "Someone wins", "a secret name is never read")

---------------------------------------------------------------------------
-- Drops: seen rolling, then won: shown once; a replayed old one never
---------------------------------------------------------------------------
drops["7:1"] = { itemHyperlink = STAFF, startTime = 900, duration = 60, rollInfos = { Roll("Jaina", 0, nil) } }
eq(D.OnDrop(7, 1), nil, "rolling: nothing yet")
drops["7:1"].winner = Roll("Jaina", 0, 55)
drops["7:1"].rollInfos = { drops["7:1"].winner, Roll("Thrall", 0, 20) }
w = D.OnDrop(7, 1)
eq(w and w.line1, "Jaina wins", "won: the card")
eq(D.lootShown and D.lootShown.title, "Crescent Staff", "the card shows the item")
eq(frames.GamepadCompanionLootCard.icon and frames.GamepadCompanionLootCard.title.text, "Crescent Staff", "the card's title")
local ring = T.RINGS[2]
local tc = frames.GamepadCompanionLootCard.title.color
check(tc and tc[1] == ring[1] and tc[2] == ring[2] and tc[3] == ring[3], "the title in its quality's ink")
eq(D.OnDrop(7, 1), nil, "won: shown once")

-- An old drop, never seen rolling (a /reload's replay): no card
drops["3:2"] = { itemHyperlink = BLUE, startTime = 100, duration = 60, winner = Roll("Thrall", 3, 5), rollInfos = {} }
eq(D.OnDrop(3, 2), nil, "an old drop: no card")
-- One that ended just now, never seen rolling: queued behind the card up
drops["7:2"] = { itemHyperlink = BLUE, startTime = 980, duration = 60, winner = Roll("Thrall", 3, 61), rollInfos = {} }
check(D.OnDrop(7, 2) ~= nil, "just ended: a card")
eq(#D.queue, 1, "a second drop waits")
eq(D.lootShown.title, "Crescent Staff", "the first stays up")
local card = frames.GamepadCompanionLootCard
card.scripts.OnUpdate(card, 0.5)
eq(#D.queue, 1, "it waits D.LOOT_MIN")
clock = clock + 3
card.scripts.OnUpdate(card, 0.016)
eq(#D.queue, 0, "then it shows")
eq(D.lootShown.title, "Strike of the Hydra", "the second card")

-- Outside a dungeon, or turned off: none
inside = false
drops["8:1"] = { itemHyperlink = STAFF, startTime = 990, duration = 60, winner = Roll("Jaina", 0, 3), rollInfos = {} }
eq(D.OnDrop(8, 1), nil, "outside a dungeon: no card")
inside = true
D.SetLootOn(false)
drops["8:2"] = { itemHyperlink = STAFF, startTime = 990, duration = 60, winner = Roll("Jaina", 0, 3), rollInfos = {} }
eq(D.OnDrop(8, 2), nil, "turned off: no card")
eq(char.lootCard, false, "the setting kept per character")
D.SetLootOn(true)
kind = "raid"
drops["8:3"] = { itemHyperlink = STAFF, startTime = 990, duration = 60, winner = Roll("Jaina", 0, 3), rollInfos = {} }
eq(D.OnDrop(8, 3), nil, "a raid is no dungeon")
kind = "party"

-- The event: LOOT_HISTORY_UPDATE_DROP reads the drop
drops["9:1"] = { itemHyperlink = STAFF, startTime = 995, duration = 60, winner = Roll("Anduin", 0, 99), rollInfos = {} }
local queued = #D.queue
onEvent(nil, "LOOT_HISTORY_UPDATE_DROP", 9, 1)
check(#D.queue == queued + 1 or (D.lootShown and D.lootShown.line1 == "Anduin wins"), "the event shows the drop")

---------------------------------------------------------------------------
-- Chat
---------------------------------------------------------------------------
inside = false
eq(D.OnChat("hi", "Thrall-Realm", "Player-1-Thrall"), nil, "outside a dungeon: no line")
inside = true
local l = D.OnChat("pull after drink", "Thrall-Realm", "Player-1-Thrall")
eq(l and l.name, "Thrall", "a line: the name without its realm")
eq(l.row.text.text, "pull after drink", "a line: the words")
eq(frames.GamepadCompanionChatCard.kicker.text, "PARTY", "the card's kicker")
eq(D.ChatPhase(), "in", "the card comes in")
eq(D.OnChat("", "Thrall"), nil, "an empty line: nothing")
local me = D.OnChat("ok", "Me", "Player-1-ME")
eq(me.me, true, "the player's own line")
eq(#D.lines, 2, "two lines")

-- Each line on its own clock; a new line keeps the card up
D.ChatStep(0.4)
eq(D.ChatPhase(), "hold", "held")
D.ChatStep(5)
D.OnChat("ready", "Jaina", "Player-1-Jaina")
eq(#D.lines, 3, "a third line")
for _ = 1, 30 do D.ChatStep(0.1) end   -- the first two: 8.4 s old
eq(#D.lines, 1, "the old lines faded on their own")
eq(D.lines[1].row.text.text, "ready", "the newest stays")
eq(D.ChatPhase(), "hold", "the card stays for the newest")
for _ = 1, 50 do D.ChatStep(0.1) end
eq(D.ChatPhase(), nil, "then the card goes")
eq(#D.lines, 0, "with its lines")

-- The cap: the oldest goes
for i = 1, D.MAX_LINES + 2 do D.OnChat("line " .. i, "Thrall") end
eq(#D.lines, D.MAX_LINES, "at most D.MAX_LINES")
eq(D.lines[1].row.text.text, "line 3", "the oldest went")
-- A long line wraps: the card grows
local before = frames.GamepadCompanionChatCard.height
D.OnChat(string.rep("word ", 40), "Thrall")
check((frames.GamepadCompanionChatCard.height or 0) >= (before or 0), "a long line: the card no smaller")

-- A secret name and line: shown as they are, never read
local s = D.OnChat(SECRET, SECRET, nil)
eq(s and s.row.name.text, SECRET, "a secret name shown as it is")
eq(s.row.text.text, SECRET, "a secret line shown as it is")

-- Leaving the dungeon: the card goes
inside = false
onEvent(nil, "PLAYER_ENTERING_WORLD")
eq(D.ChatPhase(), "out", "out of the dungeon: the card fades")
inside = true
-- Turned off: none
D.SetChatOn(false)
eq(D.OnChat("hi", "Thrall"), nil, "turned off: no line")
eq(char.chatCard, false, "the chat setting kept per character")
D.SetChatOn(true)
-- The chat event: text, sender, ..., guid (12th)
onEvent(nil, "CHAT_MSG_INSTANCE_CHAT", "go go", "Jaina-Realm", nil, nil, nil, nil, nil, nil, nil, nil, nil, "Player-1-Jaina")
eq(D.lines[#D.lines].row.text.text, "go go", "instance chat: a line")

-- Edit Mode: a sample of each, held
D.EditMode(true)
eq(#D.lines, 2, "Edit Mode: two sample lines")
for _ = 1, 200 do D.ChatStep(0.1) end
eq(#D.lines, 2, "Edit Mode: the sample stays")
D.EditMode(false)
eq(D.ChatPhase(), "out", "Edit Mode over: the sample fades")

---------------------------------------------------------------------------
-- Frame Gambit's Cinematic: the cards opted in; each kept there unless turned off
---------------------------------------------------------------------------
check(registered[frames.GamepadCompanionLootCard] and registered[frames.GamepadCompanionChatCard], "both cards opt in to Cinematic")
FrameGambitDB = { profile = "Cinematic", cinematic = { profileName = "Cinematic" } }
eq(T.Cinematic(), true, "Cinematic read from Frame Gambit")
eq(D.Allowed("loot"), true, "in Cinematic by default: the loot card")
eq(D.Allowed("chat"), true, "in Cinematic by default: the chat card")
T.SetInCinematic("chat", false)
eq(D.OnChat("hi", "Thrall"), nil, "kept out of Cinematic: no chat line")
eq(char.cards.cine.chat, false, "the Cinematic setting kept per character")
T.SetInCinematic("loot", false)
drops["11:1"] = { itemHyperlink = STAFF, startTime = 995, duration = 60, winner = Roll("Jaina", 0, 3), rollInfos = {} }
eq(D.OnDrop(11, 1), nil, "kept out of Cinematic: no loot card")
FrameGambitDB.profile = "Default"
eq(T.Cinematic(), false, "Cinematic off")
check(D.OnChat("hi", "Thrall") ~= nil, "Cinematic off: the line shows")
local cc = frames.GamepadCompanionChatCard
FrameGambitDB.profile = "Cinematic"
cc.scripts.OnUpdate(cc, 0.016)
eq(cc.alpha, 0, "Cinematic turned on: the card up goes out of sight")
FrameGambitDB = nil
T.SetInCinematic("loot", true); T.SetInCinematic("chat", true)
eq(char.cards.cine.chat, nil, "kept in Cinematic: the default again")

---------------------------------------------------------------------------
-- The Cards tab's choices: unset, as at first
---------------------------------------------------------------------------
eq(D.LootQuality(), 0, "loot: all qualities by default")
eq(D.LootWhose(), "all", "loot: all wins by default")
eq(D.LootPlace(), "rolls", "loot: on the rolls by default")
eq(D.ChatPlace(), "chat", "chat: above the chat box by default")
eq(D.LineCount(), 5, "chat: 5 lines by default")
check(D.Channel("party") and D.Channel("instance") and not D.Channel("say") and not D.Channel("whisper"),
    "chat: party and instance by default")
D.ClearChat(true)
-- The lowest quality: a green under Rare is not shown
D.SetLootQuality(3)
drops["12:1"] = { itemHyperlink = STAFF, startTime = 995, duration = 60, winner = Roll("Jaina", 0, 3), rollInfos = {} }
eq(D.OnDrop(12, 1), nil, "below the lowest quality: no card")
drops["12:2"] = { itemHyperlink = BLUE, startTime = 995, duration = 60, winner = Roll("Jaina", 0, 3), rollInfos = {} }
check(D.OnDrop(12, 2) ~= nil, "a rare at Rare: a card")
D.SetLootQuality(0)
-- Mine only: another's win is not shown, the player's is
D.SetLootWhose("mine")
drops["12:3"] = { itemHyperlink = STAFF, startTime = 995, duration = 60, winner = Roll("Jaina", 0, 3), rollInfos = {} }
eq(D.OnDrop(12, 3), nil, "mine only: not another's win")
drops["12:4"] = { itemHyperlink = STAFF, startTime = 995, duration = 60, winner = Roll("Me", 3, 50, { isSelf = true }), rollInfos = {} }
check(D.OnDrop(12, 4) ~= nil, "mine only: the player's win")
D.SetLootWhose("all")
-- A stale value read as the default
char.lootPlace = "nowhere"
eq(D.LootPlace(), "rolls", "an unknown place: the default")
-- Channels: say off by default, on when chosen; whispers named in red ink
eq(D.OnChat("hello", "Thrall", nil, "say"), nil, "say: off by default")
D.SetChannel("say", true)
check(D.OnChat("hello", "Thrall", nil, "say") ~= nil, "say: on when chosen")
eq(frames.GamepadCompanionChatCard.kicker.text, "SAY", "say: its kicker")
D.SetChannel("whisper", true)
local wl = D.OnChat("psst", "Jaina", nil, "whisper")
eq(wl.row.name.color[1], T.RUBRIC[1], "a whisper's name in red ink")
D.SetChannel("instance", false)
eq(D.OnChat("x", "Thrall", nil, "instance"), nil, "instance turned off")
-- The player's own lines can be left out
D.SetChatMine(false)
eq(D.OnChat("ok", "Me", "Player-1-ME"), nil, "own lines left out")
D.SetChatMine(true)
-- Fewer lines
D.SetLineCount(3)
for i = 1, 6 do D.OnChat("n" .. i, "Thrall") end
eq(#D.lines, 3, "3 lines at most")
D.SetLineCount(5)
-- Linger: a line stays longer
T.Look(true).stay = "long"
D.ClearChat(true)
D.OnChat("a", "Thrall"); D.OnChat("b", "Thrall")
for _ = 1, 90 do D.ChatStep(0.1) end   -- 9 s: past 7, under 10.5
eq(#D.lines, 2, "linger long: the older line still up at 9 s")
T.Look(true).stay = nil

---------------------------------------------------------------------------
-- The look, shared by every slip (here the catch card): paper, size, Cinematic
---------------------------------------------------------------------------
local catchWords = T.Words({ name = "Raw Brilliant Smallfish", q = 1, ever = 12, outingTotal = 3, place = "Crystal Lake" })
T.Show(catchWords, "icon", 1)
T.Step(0.4)
local cat = frames.GamepadCompanionCatchCard
eq(cat.alpha, 1, "the catch card: solid by default")
T.Look(true).paper = 0.5
T.Step(0.016)
eq(cat.alpha, 0.5, "paper 50%: half seen")
T.Look(true).scale = 1.2
local scaled
cat.SetScale = function(_, v) scaled = v end
T.Show(catchWords, "icon", 1)
eq(scaled, 1.2, "size 120%: set as it shows")
FrameGambitDB = { profile = "C", cinematic = { profileName = "C" } }
T.SetInCinematic("catch", false)
T.Step(0.016)
eq(cat.alpha, 0, "kept out of Cinematic: the catch card unseen")
T.SetInCinematic("catch", true)
T.Step(0.016)
eq(cat.alpha, 0.5, "kept in Cinematic: seen")
FrameGambitDB = nil
char.cards = nil

---------------------------------------------------------------------------
-- Where: the chat card in dungeons only by default, or everywhere
---------------------------------------------------------------------------
D.ClearChat(true)
eq(D.ChatWhere(), "dungeons", "chat: dungeons only by default")
inside = false
eq(D.OnChat("in town", "Thrall"), nil, "dungeons only: no line outside")
D.SetChatWhere("everywhere")
eq(char.chatWhere, "everywhere", "where kept per character")
local town = D.OnChat("in town", "Thrall")
eq(town and town.row.text.text, "in town", "everywhere: a line outside a dungeon")
kind = "none"; inside = false
onEvent(nil, "PLAYER_ENTERING_WORLD")
check(D.ChatPhase() ~= "out", "everywhere: a loading screen keeps the card")
D.SetChannel("say", false)
eq(D.OnChat("hi", "Thrall", nil, "say"), nil, "everywhere: the channels still apply")
FrameGambitDB = { profile = "C", cinematic = { profileName = "C" } }
T.SetInCinematic("chat", false)
eq(D.OnChat("hi", "Thrall"), nil, "everywhere: Cinematic still applies")
T.SetInCinematic("chat", true)
FrameGambitDB = nil
D.SetChatWhere("dungeons")
eq(D.ChatPhase(), "out", "back to dungeons, outside one: the card goes")
eq(D.OnChat("again", "Thrall"), nil, "back to dungeons: no line outside")
inside, kind = true, "party"
char.cards = nil

---------------------------------------------------------------------------
-- The loot chat: the game's own roll lines (retail enUS strings, the loot history link first)
---------------------------------------------------------------------------
LOOT_ROLL_ROLLED_NEED = "|HlootHistory:%d|h[Loot]|h: Need Roll - %d for %s by %s"
LOOT_ROLL_ROLLED_GREED = "|HlootHistory:%d|h[Loot]|h: Greed Roll - %d for %s by %s"
LOOT_ROLL_WON = "|HlootHistory:%d|h[Loot]|h: %s won: %s"
LOOT_ROLL_YOU_WON = "|HlootHistory:%d|h[Loot]|h: You won: %s"
LOOT_ROLL_WON_NO_SPAM_NEED = "|HlootHistory:%1$d|h[Loot]|h: %2$s won: %4$s |cff818181(Need - %3$d)|r"
LOOT_ROLL_YOU_WON_NO_SPAM_GREED = "|HlootHistory:%1$d|h[Loot]|h: You won: %3$s |cff818181(Greed - %2$d)|r"
UnitName = function() return "Alberich" end
D.ChatPatterns(true)
clock = clock + D.SAME + 1   -- (past the history cards above: the same items)
D.ClearChat(true)
local FV = "|cnIQ3:|Hitem:9403::::::::45:1486::1::1:28:5253:::::|h[Battered Viking Shield]|h|r"
eq(D.LinkQuality(FV), 3, "Forever's links: the quality from |cnIQ3:")
eq(D.Short("Dahlia Noir"), "Dahlia", "Forever's roll names: the first word")
check(D.IsMe("Alberich Noir") and D.IsMe("Alberich") and not D.IsMe("Alberic"), "the player's name, with or without its realm")
local H = "|HlootHistory:12|h[Loot]|h: "
local before = #D.queue
eq(D.OnLootChat(H .. "Need Roll - 64 for " .. FV .. " by Jaina Noir"), nil, "a roll line: kept, no card")
D.OnLootChat(H .. "Need Roll - 87 for " .. FV .. " by Thrall Rotmoor")
D.OnLootChat(H .. "Greed Roll - 90 for " .. FV .. " by Varian Noir")
D.OnLootChat(H .. "Need Roll - 12 for " .. FV .. " by Alberich Noir")
local cw = D.OnLootChat(H .. "Thrall Rotmoor won: " .. FV .. " |cff818181(Need - 87)|r")
check(cw ~= nil, "a won line: the card")
eq(cw and cw.kicker, "NEED  " .. DOT .. "  87", "chat: the roll in the kicker")
eq(cw and cw.line1, "Thrall wins", "chat: who, without the realm")
eq(cw and cw.q, 3, "chat: the quality")
eq(cw and cw.line2, "Jaina" .. NB .. "64" .. NB .. DOT .. " You" .. NB .. "12", "chat: the other need rolls, the player's as You")
-- The loot history's word on the same drop after it: one card
local histWinner = Roll("Thrall", 0, 87, { isWinner = true })
drops["20:1"] = { itemHyperlink = FV, startTime = 995, duration = 60, winner = histWinner, rollInfos = { histWinner } }
eq(D.OnDrop(20, 1), nil, "the history after the chat: shown once")
-- The player's win, kind and number in the line, no roll lines heard
local yw = D.OnLootChat(H .. "You won: " .. STAFF .. " |cff818181(Greed - 41)|r")
eq(yw and yw.line1, "You win", "you won: the player")
eq(yw and yw.kicker, "GREED  " .. DOT .. "  41", "you won: its kind and number")
eq(yw and yw.line2, "", "no roll lines heard: no others line")
-- The plain won line: the kind and number from the winner's roll heard
D.OnLootChat(H .. "Greed Roll - 55 for " .. BLUE .. " by Anduin Noir")
D.OnLootChat(H .. "Greed Roll - 20 for " .. BLUE .. " by Jaina Noir")
local pw = D.OnLootChat(H .. "Anduin Noir won: " .. BLUE)
eq(pw and pw.kicker, "GREED  " .. DOT .. "  55", "a plain won line: the kind and number heard")
eq(pw and pw.line2, "Jaina" .. NB .. "20", "a plain won line: the other greed rolls")
-- Outside a dungeon: traced, not shown
inside = false
D.OnLootChat(H .. "Need Roll - 5 for " .. STAFF .. " by Jaina Noir")
eq(D.OnLootChat(H .. "Jaina Noir won: " .. STAFF .. " |cff818181(Need - 5)|r"), nil, "chat: outside a dungeon, no card")
inside = true
-- Not a roll line: nothing
eq(D.OnLootChat("You receive loot: " .. STAFF .. "."), nil, "a loot line: nothing")
D.OnLootChat(H .. "Something new about " .. STAFF)
check(D.TraceLines()[#D.TraceLines()]:find("chat: unread !HlootHistory", 1, true) ~= nil, "trace: a roll line not read, kept whole")
-- The trace: each roll and what the card did
local tr = table.concat(D.TraceLines(), string.char(10))
check(tr:find("chat: Jaina Noir need 64", 1, true) ~= nil, "trace: a roll heard")
check(tr:find("chat: shown Battered Viking Shield", 1, true) ~= nil, "trace: a card shown")
check(tr:find("history: Battered Viking Shield already shown", 1, true) ~= nil, "trace: the second word on it")
check(tr:find("chat: not in a dungeon, not shown", 1, true) ~= nil, "trace: why not shown")
check(#D.TraceLines() <= 60, "trace: 60 lines at most")
-- A drop from before the session (the history's replay at login), settled or not
D.Entered(clock)
drops["21:1"] = { itemHyperlink = STAFF, startTime = 100, duration = 60, winner = Roll("Varian", 3, 7), rollInfos = {} }
eq(D.OnDrop(21, 1), nil, "just after a loading screen: an old drop not shown")
clock = clock + D.SETTLE + 1
drops["21:2"] = { itemHyperlink = "|cff0070dd|Hitem:7000::::|h[Gnarled Staff]|h|r", startTime = 100, duration = 60, winner = Roll("Garrosh", 3, 8), rollInfos = {} }
check(D.OnDrop(21, 2) ~= nil, "settled: a won drop shown, seen rolling or not")

-- The loot card's place on the rolls: the roll box only while it has a place. Hidden with its last
-- roll frame, the game clears its points, and a card on it was drawn nowhere (Uldaman 2026-12-02)
do
    local lootCard = frames.GamepadCompanionLootCard
    local box = { shown = true, points = 1 }
    function box:IsShown() return self.shown end
    function box:GetNumPoints() return self.points end
    function box:GetCenter() return 640, 200 end
    function box:GetBottom() return 150 end
    function box:GetEffectiveScale() return 1 end
    GroupLootContainer = box
    D.SetLootPlace("rolls")
    D.boxSpot = nil
    D.LootAnchor(0)
    eq(lootCard.point[2], box, "rolls up: on the roll box")
    D.KeepBoxSpot()
    check(D.boxSpot and D.boxSpot.x == 640 and D.boxSpot.bottom == 150, "its spot kept while placed")
    box.shown, box.points = false, 0
    D.LootAnchor(0)
    check(lootCard.point[2] == UIParent and lootCard.point[3] == "BOTTOMLEFT" and lootCard.point[4] == 640 and lootCard.point[5] == 156,
        "the last roll gone: where the box was, not on it")
    D.boxSpot = nil
    D.LootAnchor(0)
    check(lootCard.point[2] == UIParent and lootCard.point[3] == "BOTTOM" and lootCard.point[5] == 300, "never placed: above the bars")
    GroupLootContainer = nil
end

io.write(("%d checks, %d failures\n"):format(checks, failures))
if failures > 0 then os.exit(1) end
