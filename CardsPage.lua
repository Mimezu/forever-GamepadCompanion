-- The Cards tab: the slips of paper that rise and fade (FishingToast.lua's): the catch card,
-- the ore and herb card, the meal card, the flight card (a line, Passage.lua: its Paper and
-- Cinematic, no Size or Linger), and in dungeons the loot card and the chat card.
-- Which show and whether they stay in Frame Gambit's Cinematic; their look (size, paper,
-- linger); the loot card's lowest quality, whose wins and place; the chat card's channels,
-- own lines, where (dungeons or everywhere), line count and place. Preview shows them where
-- they rest. Unset: as they always were. Each card's switch lives here only (it was on Setup until 0.93.0).
local _, ns = ...
local S, Shell, HUI = ns.OptionsSkin, ns.Shell, ns.HapticsUI
local W = Shell.W
local GOLD, GREY = S.GOLD, S.GREY
local floor = math.floor

local pg = { refresh = {} }
local function Refresh()
    if not pg.built then return end
    for _, fn in ipairs(pg.refresh) do fn() end
end
pg.Refresh = Refresh
local function Stepper(...) return HUI.Stepper(pg, ...) end
local function Choice(...) return HUI.Choice(pg, ...) end

local COL = floor((W - 20) / 3)
local X2 = COL + 10
local function Pct(v) return floor((v or 0) * 100 + 0.5) .. "%" end

-- The cards, in the order they come in a day: { key, label, on(), set(on) }
function pg.Cards()
    local FL, MC, MD, FC, D = ns.FishingLure, ns.MiningCard, ns.MealCard, ns.FlightCard, ns.DungeonToasts
    local list = {}
    if FL and FL.Setting then
        list[#list + 1] = { key = "catch", label = "Catch", on = function() return FL.Setting().toast ~= false end,
            set = function(on) FL.Setting().toast = on end }
    end
    if MC then list[#list + 1] = { key = "ore", label = "Ore and herbs", on = MC.Enabled, set = MC.SetEnabled } end
    if MD then
        -- (one card each: the meal's, the fire's, the bedroll's minute)
        for _, k in ipairs({ { "meal", "Meal" }, { "fire", "Campfire" }, { "bag", "Bedroll" } }) do
            list[#list + 1] = { key = MD.KEYS and MD.KEYS[k[1]] or k[1], label = k[2],
                on = function() return MD.Enabled(k[1]) end, set = function(on) MD.SetEnabled(on, k[1]) end }
        end
    end
    if FC then list[#list + 1] = { key = "flight", label = "Flight", on = FC.Enabled, set = FC.SetEnabled } end
    if D then
        list[#list + 1] = { key = "loot", label = "Loot rolls", on = D.LootOn, set = D.SetLootOn }
        list[#list + 1] = { key = "chat", label = "Party chat", on = D.ChatOn, set = D.SetChatOn }
    end
    return list
end

---------------------------------------------------------------------------
-- Preview: each card's sample where it rests (their Edit Mode samples), till pressed again
---------------------------------------------------------------------------
local previewing = false
local function Samples(on)
    for _, mod in ipairs({ ns.FishingToast, ns.MealCard, ns.DungeonToasts }) do
        if mod and mod.EditMode then pcall(mod.EditMode, on) end
    end
    -- (over the window while shown: under it, they were hidden)
    local T = ns.FishingToast
    if T and T.Lift then T.Lift(on) end
    -- (the flight card: its line at the bottom left)
    local P = ns.Passage
    if P and P.Preview then pcall(P.Preview, "flight", on) end
end
function pg.Preview(on)
    if on == nil then on = not previewing end
    if on == previewing then return previewing end
    previewing = on
    Samples(on)
    Refresh()
    return previewing
end
function pg.Previewing() return previewing end
-- A setting changed while the samples show: shown again in the new way
local function Restage()
    local T = ns.FishingToast
    if T and T.ApplyLook then T.ApplyLook() end
    if previewing then Samples(true) end
end

---------------------------------------------------------------------------
-- Cards: shown, and kept in Cinematic
---------------------------------------------------------------------------
local function BuildCards(frame)
    local T = ns.FishingToast
    local cards = pg.Cards()
    local card = S.Card(frame, "Cards", 0, 0, COL, 66 + #cards * 28, "Interface\\Icons\\INV_Scroll_03")
    local CINE_X = COL - 100
    S.Text(card, "Cinematic", CINE_X - 8, -38, 90, 11, GREY)
    pg.shown, pg.cine = {}, {}
    for i, c in ipairs(cards) do
        local y = -54 - (i - 1) * 28
        local shown = S.NewCheck(card, c.label, 12, y, function(self)
            c.set(self:GetChecked() == true)
            Refresh()
        end, CINE_X - 60)
        S.Tooltip(shown, c.label, c.key == "loot" and "In dungeons" or nil)
        local cine = S.NewCheck(card, "", CINE_X, y, function(self)
            if T and T.SetInCinematic then T.SetInCinematic(c.key, self:GetChecked() == true) end
        end, 20)
        S.Tooltip(cine, "Cinematic", "Frame Gambit")
        pg.shown[c.key], pg.cine[c.key] = shown, cine
        pg.refresh[#pg.refresh + 1] = function()
            local on = c.on() and true or false
            shown:SetChecked(on)
            cine:SetChecked(not (T and T.InCinematic) or T.InCinematic(c.key))
            cine:SetEnabled(on)
        end
    end
    return card
end

---------------------------------------------------------------------------
-- Look: size, paper, linger; Preview
---------------------------------------------------------------------------
local SIZES = { { 0.8, "80%" }, { 0.9, "90%" }, { 1, "100%" }, { 1.1, "110%" }, { 1.2, "120%" }, { 1.3, "130%" } }
local LINGER = { { "short", "Short" }, { "normal", "Normal" }, { "long", "Long" } }
local function BuildLook(frame, top)
    local T = ns.FishingToast
    if not (T and T.Look) then return end
    local card = S.Card(frame, "Look", 0, top, COL, 184, "Interface\\Icons\\INV_Misc_Note_01")
    Stepper(card, "Size", 12, -40, { labelWidth = 110, width = COL - 24, list = SIZES,
        get = function() return T.Scale() end,
        set = function(v) T.Look(true).scale = (v ~= 1) and v or nil; Restage() end,
        format = function(v) for _, s in ipairs(SIZES) do if s[1] == v then return s[2] end end return Pct(v) end })
    Stepper(card, "Paper", 12, -72, { labelWidth = 110, width = COL - 24, step = 0.1, min = 0.5, max = 1, format = Pct,
        get = function() return T.Solid() end,
        set = function(v) T.Look(true).paper = (v < 0.999) and v or nil end })
    Choice(card, "Linger", 12, -104, LINGER, function() return T.Look().stay or "normal" end,
        function(v) T.Look(true).stay = (v ~= "normal") and v or nil; Restage() end, 76)
    local preview = S.NewButton(card, "Preview", 12, -144, 110, function() pg.Preview() end)
    pg.previewButton = preview
    pg.refresh[#pg.refresh + 1] = function() preview:SetText(previewing and "Stop" or "Preview") end
end

---------------------------------------------------------------------------
-- Loot rolls: lowest quality, whose wins, place
---------------------------------------------------------------------------
local function BuildLoot(frame)
    local D = ns.DungeonToasts
    if not D then return end
    local cw = W - X2
    local card = S.Card(frame, "Loot rolls", X2, 0, cw, 150, "Interface\\Icons\\INV_Misc_Bag_10")
    Choice(card, "Lowest", 12, -40, D.QUALITIES, D.LootQuality, function(v) D.SetLootQuality(v) end, 90)
    Choice(card, "Wins", 12, -74, D.WHOSE, D.LootWhose, function(v) D.SetLootWhose(v) end, 90)
    Choice(card, "Place", 12, -108, D.LOOT_PLACES, D.LootPlace, function(v) D.SetLootPlace(v); Restage() end, 90)
end

---------------------------------------------------------------------------
-- Party chat: channels, own lines, where, lines, place
---------------------------------------------------------------------------
local function BuildChat(frame)
    local D = ns.DungeonToasts
    if not D then return end
    local cw = W - X2
    local card = S.Card(frame, "Party chat", X2, -160, cw, 218, "Interface\\Icons\\INV_Letter_15")
    S.Text(card, "Channels", 14, -46, 100, 12, GOLD)
    pg.channels = {}
    for i, ch in ipairs(D.CHANNELS) do
        local check = S.NewCheck(card, ch[2], 112 + (i - 1) * 120, -40, function(self)
            D.SetChannel(ch[1], self:GetChecked() == true)
        end, 80)
        pg.channels[ch[1]] = check
        pg.refresh[#pg.refresh + 1] = function() check:SetChecked(D.Channel(ch[1])) end
    end
    local mine = S.NewCheck(card, "Own lines", 112, -72, function(self) D.SetChatMine(self:GetChecked() == true) end, 100)
    pg.mine = mine
    pg.refresh[#pg.refresh + 1] = function() mine:SetChecked(D.ChatMine()) end
    Choice(card, "Where", 12, -108, D.CHAT_WHERE, D.ChatWhere, function(v) D.SetChatWhere(v) end, 90)
    Choice(card, "Lines", 12, -142, D.LINE_COUNTS, D.LineCount, function(v) D.SetLineCount(v) end, 60)
    Choice(card, "Place", 12, -176, D.CHAT_PLACES, D.ChatPlace, function(v) D.SetChatPlace(v); Restage() end, 90)
end

local function Build(frame)
    local cards = BuildCards(frame)
    BuildLook(frame, -(66 + #pg.Cards() * 28) - 10)
    BuildLoot(frame)
    BuildChat(frame)
    pg.built = cards ~= nil
end

ns.CardsPage = pg

Shell.AddPage({
    key = "cards", name = "Cards", order = 4.5, icon = "Interface\\Icons\\INV_Scroll_03",
    build = Build, refresh = Refresh,
    hide = function() pg.Preview(false) end,
})
