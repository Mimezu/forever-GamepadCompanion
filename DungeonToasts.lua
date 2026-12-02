-- Two slips of the catch card's paper (FishingToast.lua), in dungeons only. No sound, no mouse.
--
-- The loot card: a group roll ended. Where the roll frames were: the item (its icon in a ring
-- of its quality's ink, its name in that ink), who won, the roll (Need or Greed) and its number;
-- under it, smaller, the other rolls of the same kind. Read from the game's loot history
-- (C_LootHistory.GetSortedInfoForDrop on LOOT_HISTORY_UPDATE_DROP: both in Forever 1.60.1's
-- client and its own loot history window). A drop is shown once, when its winner is known, and
-- only a drop seen rolling or one that ended just now (a /reload doesn't replay the old ones).
-- Two drops at once: the second follows after D.LOOT_MIN s of the first.
--
-- The chat card: party and instance chat, a line each. A new line comes in at the foot and the
-- card stays D.LINE_HOLD s more; each line fades out on its own after D.LINE_HOLD s. Above the
-- chat box.
--
-- Frame Gambit's Cinematic: both opt in to stay (FrameGambitAPI.RegisterCinematicWindow); each
-- can be kept out of it (D.SetLootCinematic, D.SetChatCinematic). Pure: tests/DungeonToasts.lua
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
-- Settings: per character, on unless turned off (Setup > Windows)
---------------------------------------------------------------------------
function D.LootOn() return Sh.CharDB().lootCard ~= false end
function D.SetLootOn(on) Sh.CharDB().lootCard = on and true or false end
function D.ChatOn() return Sh.CharDB().chatCard ~= false end
function D.SetChatOn(on)
    Sh.CharDB().chatCard = on and true or false
    if not on and D.ClearChat then D.ClearChat() end
end

-- Frame Gambit's Cinematic is on (its profile is the Cinematic one; read only)
function D.Cinematic()
    local db = _G.FrameGambitDB
    local c = type(db) == "table" and type(db.cinematic) == "table" and db.cinematic or nil
    return c ~= nil and type(c.profileName) == "string" and db.profile == c.profileName
end
-- Shown in Cinematic (on unless turned off): the cards opt in to stay (FrameGambitAPI)
function D.LootCinematic() return Sh.CharDB().lootCinematic ~= false end
function D.SetLootCinematic(on) Sh.CharDB().lootCinematic = on and true or false end
function D.ChatCinematic() return Sh.CharDB().chatCinematic ~= false end
function D.SetChatCinematic(on) Sh.CharDB().chatCinematic = on and true or false end
-- A card may show now: Cinematic off, or kept in it
function D.Allowed(which)
    if not D.Cinematic() then return true end
    if which == "loot" then return D.LootCinematic() end
    return D.ChatCinematic()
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

-- A name without its realm
function D.Short(name)
    name = Plain(name)
    if type(name) ~= "string" then return nil end
    return (name:gsub("%-.*$", ""))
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
    elseif label then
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

-- Where the roll frames were; y: the rise
local function LootAnchor(y)
    local box = _G.GroupLootContainer
    loot:ClearAllPoints()
    if box then
        loot:SetPoint("BOTTOM", box, "BOTTOM", 0, 6 + (y or 0))
    else
        loot:SetPoint("BOTTOM", UIParent, "BOTTOM", 0, 300 + (y or 0))
    end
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
    lootMotion = T.Motion(f, LootAnchor)
    OptIn(f)
    f:SetScript("OnUpdate", function(_, elapsed)
        local phase = lootMotion.Step(elapsed)
        if phase and not D.Allowed("loot") then f:SetAlpha(0) end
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
    local w = D.LootWords(info)
    if not w then
        if Plain(info.allPassed) ~= true then rolling[key] = true end
        return nil
    end
    if not (rolling[key] or JustEnded(info)) then done[key] = true; return nil end
    done[key], rolling[key] = true, nil
    if not (D.LootOn() and D.InDungeon() and D.Allowed("loot")) then return nil end
    return D.QueueLoot(w, Icon(Plain(info.itemHyperlink)))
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

-- Above the chat box (its tabs clear), wherever it is; y: the rise
local function ChatAnchor(y)
    local box = _G.ChatFrame1
    chat:ClearAllPoints()
    if box then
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
    chatMotion = T.Motion(f, ChatAnchor)
    f:SetScript("OnUpdate", function(_, elapsed)
        if D.ChatStep(elapsed) and not D.Allowed("chat") then f:SetAlpha(0) end
    end)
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
    local removed = false
    for i = #lines, 1, -1 do
        local l = lines[i]
        if not held and phase ~= "out" then l.age = l.age + elapsed end
        l.fresh = math.min(IN, (l.fresh or 0) + elapsed)
        local a = l.fresh / IN
        -- (the newest fades with the card)
        local gone = i < #lines and l.age > D.LINE_HOLD
        if gone then a = math.min(a, 1 - (l.age - D.LINE_HOLD) / OUT) end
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

-- One line said: name (the sender), text, me (the player's own), kind ("party"/"instance")
function D.AddLine(name, text, me)
    if not chat then BuildChat() end
    if not chat then return nil end
    local T = ns.FishingToast
    if #lines >= D.MAX_LINES then Free(table.remove(lines, 1).row) end
    local l = { age = 0, me = me, row = Row() }
    -- (a secret name or text is shown as it is, never read)
    l.name = secret(name) and name or (D.Short(name) or "?")
    l.text = text
    l.row.name:SetText(l.name)
    local ink = me and T.INK_FADED or T.LAPIS
    l.row.name:SetTextColor(ink[1], ink[2], ink[3])
    l.row.text:SetText(text)
    l.row.name:SetAlpha(0); l.row.text:SetAlpha(0)
    l.row.name:Show(); l.row.text:Show()
    lines[#lines + 1] = l
    T.SetKicker(chat, "PARTY", CW - CM)
    settling = Layout(lines[2] and 1 / 60 or 0)
    chatMotion.Show(D.LINE_HOLD)
    return l
end

function D.ChatPhase() return chatMotion and chatMotion.Phase() end

local CHAT_EVENTS = { "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER" }
D.CHAT_EVENTS = CHAT_EVENTS

-- A chat event's text and sender
function D.OnChat(text, sender, guid)
    if not (D.ChatOn() and D.InDungeon() and D.Allowed("chat")) then return nil end
    if text == nil or (not secret(text) and text == "") then return nil end
    local mine = Plain(guid) ~= nil and Plain(guid) == Plain(Call(UnitGUID, "player"))
    return D.AddLine(sender, text, mine)
end

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
for _, ev in ipairs(CHAT_EVENTS) do pcall(events.RegisterEvent, events, ev) end
for _, ev in ipairs({ "LOOT_HISTORY_UPDATE_DROP", "LOOT_HISTORY_CLEAR_HISTORY", "PLAYER_ENTERING_WORLD" }) do
    pcall(events.RegisterEvent, events, ev)
end
events:SetScript("OnEvent", function(_, event, ...)
    if event == "LOOT_HISTORY_UPDATE_DROP" then
        D.OnDrop(...)
    elseif event == "LOOT_HISTORY_CLEAR_HISTORY" then
        D.ForgetLoot()
    elseif event == "PLAYER_ENTERING_WORLD" then
        -- (out of the dungeon: the chat card goes at once)
        if not D.InDungeon() then D.ClearChat() end
    else
        local text, sender = ...
        D.OnChat(text, sender, select(12, ...))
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
            D.AddLine("Thrall", "Pull after drink", false)
            D.AddLine("Jaina", "Ready", false)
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
