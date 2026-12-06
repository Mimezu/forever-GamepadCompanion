-- The Setup tab: the pad itself, set once. WoW Helper (the link, HD), the
-- grips' range (the faintest felt, low battery, the battery), the light bar's
-- light (resting light, colour, brightness, mic), the triggers' cues, and timing (footsteps, mining, landing).
-- What happens on each moment is the Moments tab's; the lab's tuning is Lab's.
local _, ns = ...
local S, Shell, H, L, V, HUI = ns.OptionsSkin, ns.Shell, ns.Haptics, ns.HapticsLab, ns.Rumble, ns.HapticsUI
local W, PH = Shell.W, Shell.H
local GOLD, GREY, DIM, YELLOW = S.GOLD, S.GREY, S.DIM, S.YELLOW
local floor = math.floor
local NL = string.char(10)

local pg = { refresh = {} }
local function Refresh()
    if not pg.built then return end
    for _, fn in ipairs(pg.refresh) do fn() end
end
pg.Refresh = Refresh
local function Stepper(...) return HUI.Stepper(pg, ...) end
local function Choice(...) return HUI.Choice(pg, ...) end
local function Say(text, warn) Shell.SetStatus(warn and ("|cffff7a5c" .. text .. "|r") or text, true) end

local COL = floor((W - 20) / 3)
local X2, X3 = COL + 10, 2 * (COL + 10)
local function Pct(v) return floor((v or 0) * 100 + 0.5) .. "%" end

-- The page's cards in three columns, each top to bottom, 10 px apart: the pad and WoW Helper
-- (the link, the faintest feel, timing); light and controls (the resting light, triggers,
-- camera); out in the world (fishing, nodes, windows). Each card's place comes from here only,
-- so no two meet (tests/SetupPage.lua)
pg.GAP = 10
pg.COLUMNS = {
    { { "helper", 190 }, { "range", 190 }, { "timing", 196 } },
    { { "base", 320 }, { "triggers", 110 }, { "camera", 138 } },
    { { "fishing", 190 }, { "nodes", 140 }, { "bags", 110 } },
}
-- key -> { x, y, w, h }
function pg.Layout()
    local out = {}
    for c, cards in ipairs(pg.COLUMNS) do
        local x = ({ 0, X2, X3 })[c]
        local w = c == 3 and (W - X3) or COL
        local y = 0
        for _, card in ipairs(cards) do
            out[card[1]] = { x = x, y = y, w = w, h = card[2] }
            y = y - card[2] - pg.GAP
        end
    end
    return out
end
local function Spot(key)
    local s = pg.Layout()[key]
    return s.x, s.y, s.w, s.h
end

---------------------------------------------------------------------------
-- WoW Helper: the link and HD
---------------------------------------------------------------------------
local function BuildHelper(frame)
    local K, C = ns.HelperLink, ns.HelperCues
    local x, y, w, h = Spot("helper")
    local card = S.Card(frame, "WoW Helper", x, y, w, h, "Interface\\Icons\\INV_Misc_Gear_01")
    if not (K and C) then return end
    local link = S.NewCheck(card, "Link", 12, -38, function(self)
        K.SetEnabled(self:GetChecked() == true)
        if Shell.RefreshLink then Shell.RefreshLink() end
        C.Refresh()
        Refresh()
    end, 90)
    S.Tooltip(link, "Link", "A few pixels bottom left")
    -- the pad's link as WoW Helper found it (read-only)
    local via = S.Note(card, COL - 112, -42, 100, 1, 11, GREY)
    via:SetJustifyH("RIGHT")
    pg.via = via
    -- (the exe to run; the limit: the game windowed)
    S.Text(card, "Run WowHelper.exe", 12, -72, COL - 24, 12, GOLD)
    S.Text(card, "Windowed or borderless", 12, -90, COL - 24, 11, DIM)
    -- HD: the setup flow's mode when there, else the cue switch
    local function HD()
        if type(C.HDMode) == "function" then return C.HDMode() end
        return C.Settings().hdFeels == true and "auto" or "off"
    end
    local function SetHD(v)
        if type(C.SetHDMode) == "function" then return C.SetHDMode(v) end
        C.Settings().hdFeels = v == "auto"
        C.Refresh()
    end
    -- (Link off: no HD, the game's own rumble; the switch shows Off, dimmed, until Link is on)
    local hdRow = Choice(card, "HD", 12, -112, { { "auto", "On" }, { "off", "Off" } },
        function() return K.Enabled() and HD() or "off" end,
        function(v) if K.Enabled() then SetHD(v) end end)
    S.Text(card, "Bluetooth only", 124, -142, COL - 136, 11, DIM)
    local data = S.Note(card, 12, -166, COL - 24, 1, 11, DIM)
    pg.refresh[#pg.refresh + 1] = function()
        link:SetChecked(K.Enabled())
        hdRow:SetAlpha(K.Enabled() and 1 or 0.45)
        for _, b in ipairs(hdRow.buttons) do if b.EnableMouse then b:EnableMouse(K.Enabled()) end end
        local l = ns.Timing and ns.Timing.Link and ns.Timing.Link()
        via:SetText(l == "usb" and "USB" or l == "bt" and "Bluetooth" or "")
        -- (the footer chip's words: what the addon knows, read at login)
        local words = Shell.LinkWords and Shell.LinkWords() or ""
        data:SetText("WoW Helper · " .. words)
    end
end

---------------------------------------------------------------------------
-- Triggers: on the stack now, Moments › Triggers (one place per setting)
---------------------------------------------------------------------------
local function BuildTriggers(frame)
    local x, y, w, h = Spot("triggers")
    local card = S.Card(frame, "Triggers", x, y, w, h, "Interface\\Icons\\INV_Gauntlets_04")
    S.Text(card, "Moments › Triggers", 12, -44, COL - 24, 12, GREY)
    S.NewButton(card, "Open", 12, -70, 90, function()
        Shell.Open("moments")
        if ns.RumblePage and ns.RumblePage.SetKind then ns.RumblePage.SetKind("trigger") end
    end, nil, 12, 26)
    -- (the pad with gamepad mode off: the Controller's bars, Jump and Interact; PadBars.lua)
    local PB = ns.PadBars
    if PB then
        local check = S.NewCheck(card, "Without gamepad mode", 112, -70, function(self)
            PB.SetEnabled(self:GetChecked() == true)
        end, COL - 150)
        S.Tooltip(check, "Without gamepad mode", "Same bars as Controller")
        pg.padBars = check
        pg.refresh[#pg.refresh + 1] = function() check:SetChecked(PB.Enabled()) end
    end
end

---------------------------------------------------------------------------
-- Range: the faintest each grip feels (set by hand while it taps; or Check,
-- yes or no tap by tap: no timing), low battery, the battery
---------------------------------------------------------------------------
-- (the arrows and the d-pad nudge a hovered side)
local NUDGE = { LEFT = -1, DOWN = -1, PADDLEFT = -1, PADDDOWN = -1, RIGHT = 1, UP = 1, PADDRIGHT = 1, PADDUP = 1 }
local FLOOR_TOP = 0.4
local min, max = math.min, math.max

local function BuildRange(frame)
    -- (the check climbs no higher than the floor can be set)
    if ns.Staircase then ns.Staircase.TOP = FLOOR_TOP end
    local x, y, w, h = Spot("range")
    local card = S.Card(frame, "Faintest feel", x, y, w, h, "Interface\\AddOns\\GamepadCompanion\\art\\rumble\\ic_mod_vibration")
    local St = ns.Staircase
    local check -- { side, s }: a check under way
    local function SetFloor(side, v)
        local db = H.DB()
        db.floor[side] = max(0, min(FLOOR_TOP, floor(v * 100 + 0.5) / 100))
        if db.ceil[side] <= db.floor[side] then db.ceil[side] = 1 end
    end
    local rows, checks = {}, {}
    local cw = 64
    for side = 1, 2 do
        local y = side == 1 and -56 or -86
        local name = side == 1 and "Left" or "Right"
        local row = Stepper(card, name, 12, y, { labelWidth = 44, width = COL - 24 - cw - 8, step = 0.01, min = 0, max = FLOOR_TOP,
            format = Pct, get = function() return H.DB().floor[side] or 0 end,
            set = function(v) SetFloor(side, v); if not check then HUI.Audition(side) end end })
        rows[side] = row
        pg.range = rows
        local function Press(self, key)
            local n = NUDGE[key]
            -- (in combat: nothing nudged, every key passes on)
            if InCombatLockdown() then return end
            if self.SetPropagateKeyboardInput then pcall(self.SetPropagateKeyboardInput, self, not n) end
            if n and not check then
                SetFloor(side, (H.DB().floor[side] or 0) + n * 0.01)
                HUI.Audition(side)
                Refresh()
            end
        end
        row:SetScript("OnKeyDown", Press)
        row:SetScript("OnGamePadButtonDown", Press)
        checks[side] = S.NewButton(card, "Check", COL - 12 - cw, y, cw, function()
            if check and check.side == side then
                check = nil
                HUI.StopTaps()
            else
                local start = min(0.3, max(0.1, (H.DB().floor[side] or 0) + 0.08))
                check = { side = side, s = St.New(start) }
                HUI.Tap(side, check.s:Level(), 0.3)
            end
            Refresh()
        end, nil, 11, 24)
        S.Tooltip(checks[side], "Check", "Yes or no, tap by tap")
    end
    -- hovering a side: taps at its level, and the keys nudge it
    local hovered
    -- (keys taken only out of combat; let go whenever asked, in combat too)
    local function Keys(row, on)
        if on and InCombatLockdown() then on = false end
        if row.gpcKeys == on then return end
        pcall(row.EnableKeyboard, row, on)
        if row.EnableGamePadButton then pcall(row.EnableGamePadButton, row, on) end
        row.gpcKeys = on
    end
    pg.rangeKeys = Keys
    local watch = CreateFrame("Frame", nil, card)
    watch:SetScript("OnUpdate", function()
        local h
        for side = 1, 2 do if rows[side]:IsMouseOver() then h = side end end
        if h ~= hovered then
            if hovered then Keys(rows[hovered], false) end
            if h then Keys(rows[h], true) end
            hovered = h
        end
        if h and not check then HUI.Audition(h, 0.7) end
    end)
    watch:SetScript("OnHide", function()
        for side = 1, 2 do Keys(rows[side], false) end
        hovered, check = nil, nil
        HUI.StopTaps()
    end)
    -- (a fight: both rows let go of the keys; after it, the hovered one takes them again)
    for _, e in ipairs({ "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do pcall(watch.RegisterEvent, watch, e) end
    watch:SetScript("OnEvent", function(_, event)
        if event == "PLAYER_REGEN_DISABLED" then
            for side = 1, 2 do Keys(rows[side], false) end
        elseif hovered then
            Keys(rows[hovered], true)
        end
    end)

    -- the check: Felt? Yes / No / Again, in place of low battery while it runs
    local ask = CreateFrame("Frame", nil, card)
    ask:SetPoint("TOPLEFT", 12, -120)
    ask:SetSize(COL - 24, 60)
    S.Text(ask, "Felt?", 0, -6, 70, 12, GOLD)
    local function Answer(felt)
        if not check then return end
        check.s:Answer(felt)
        if check.s.done then
            local side, v = check.side, check.s:Result()
            SetFloor(side, v)
            check = nil
            -- (what was stored: the floor's own clamp)
            Say((side == 1 and "Left " or "Right ") .. Pct(H.DB().floor[side]))
            HUI.Audition(side, 1.3)
        else
            HUI.Tap(check.side, check.s:Level(), 0.3)
        end
        Refresh()
    end
    local abw = floor((COL - 24 - 70 - 12) / 3)
    S.NewButton(ask, "Yes", 70, 0, abw, function() Answer(true) end, nil, 12, 26)
    S.NewButton(ask, "No", 70 + abw + 6, 0, abw, function() Answer(false) end, nil, 12, 26)
    S.NewButton(ask, "Again", 70 + 2 * (abw + 6), 0, abw, function()
        if check then HUI.Tap(check.side, check.s:Level(), 0.1) end
    end, nil, 12, 26)
    local progress = S.Text(ask, "", 0, -36, COL - 24, 11, GREY)

    local lowBattery = Choice(card, "Low battery", 12, -120, { { true, "Softer" }, { false, "Same" } },
        function() return H.DB().battery end, function(v) H.DB().battery = v end)
    local battery = S.Text(card, "", 12, -158, COL - 24, 12, GREY)
    pg.refresh[#pg.refresh + 1] = function()
        for side = 1, 2 do
            local on = check and check.side == side
            checks[side].label:SetText(on and "Stop" or "Check")
            S.SetSelected(checks[side], on and true or false)
            checks[side]:SetEnabled(not check or on)
            rows[side]:SetEnabled(not check)
        end
        ask:SetShown(check ~= nil)
        lowBattery:SetShown(check == nil)
        battery:SetShown(check == nil)
        if check then progress:SetText((check.side == 1 and "Left" or "Right") .. " · tap " .. (check.s.trials + 1)) end
        local B = ns.Battery
        local _, _, name = nil, nil, nil
        if B then _, _, name = B.Look(B.Level()) end
        battery:SetText("Battery  " .. (name or "—"))
    end
end

---------------------------------------------------------------------------
-- Timing: footsteps and mining in step with the game
---------------------------------------------------------------------------
local function BuildTiming(frame)
    local x, y, w, h = Spot("timing")
    local card = S.Card(frame, "Timing", x, y, w, h, "Interface\\Icons\\INV_Misc_PocketWatch_01")
    -- (WoW Helper learns these by listening and owns them (one place): read
    -- only here; Reset and the one Pad delay are WoW Helper's)
    local rows = {}
    local function Row(y, title, reset, try)
        local r = {}
        S.Text(card, title, 12, y, 90, 12, GOLD)
        r.text = S.Text(card, "", 12, y - 18, COL - 24, 11, GREY)
        if try then
            r.try = S.NewButton(card, "Try", COL - 138, y + 6, 60, try, nil, 11, 24)
            S.Tooltip(r.try, "Try", "The next swings")
        end

        rows[#rows + 1] = r
        return r
    end
    -- (the same words as WoW Helper's Timing card)
    local function word(source, n)
        if source == "learned" then return "Learned |TInterface\\RaidFrame\\ReadyCheck-Ready:0|t" .. (n and (" · " .. n) or "") end
        return "Learning…"
    end
    -- (hits and mining: Moments › Learned, one place, U2-14; Landing: its row's When chip)
    local steps = Row(-40, "Footsteps")
    local wading = Row(-84, "Wading")
    wading.text:SetText(L.HelperPlaysSteps() and "By ear" or "Not yet")
    local status = S.Note(card, 12, -128, COL - 24, 2, 11, GOLD)
    local learned = S.NewButton(card, "Learned ›", 12, -160, 120, function()
        Shell.Open("moments")
        local page = ns.RumblePage
        if page and page.SetKind then page.SetKind("feel") end
        if page and page.browser and page.browser.buttons.learnedWeapons then page.browser.Select("learnedWeapons") end
    end, nil, 11, 24)
    S.Tooltip(learned, "Learned", "Hits and gathering · Moments")
    V.onHitSync = function(text) status:SetText(text); Refresh() end
    pg.refresh[#pg.refresh + 1] = function()
        local parts = {}
        for _, g in ipairs({ { "run", "Run" }, { "walk", "Walk" } }) do
            local source, sn = L.StepSource(g[1])
            parts[#parts + 1] = g[2] .. " " .. word(source, sn)
        end
        local footsteps = L.EventSettings("footsteps").on
        wading.text:SetText(L.HelperPlaysSteps() and "By ear" or "Not yet")
        steps.text:SetText(table.concat(parts, " · ") .. (footsteps and "" or " · off in Moments"))
    end
end

---------------------------------------------------------------------------
-- Base colour: the light bar between moments
---------------------------------------------------------------------------
local function BuildBase(frame)
    local LT = ns.Lights
    local x, y, cw, h = Spot("base")
    local card = S.Card(frame, "Resting light", x, y, cw, h, "Interface\\Icons\\INV_Misc_Gem_Ruby_01")
    if not LT then return end
    local swatch = card:CreateTexture(nil, "ARTWORK")
    swatch:SetPoint("TOPRIGHT", -14, -10)
    swatch:SetSize(60, 20)
    local rim = card:CreateTexture(nil, "BORDER")
    rim:SetPoint("TOPLEFT", swatch, "TOPLEFT", -1, 1)
    rim:SetPoint("BOTTOMRIGHT", swatch, "BOTTOMRIGHT", 1, -1)
    rim:SetColorTexture(0.68, 0.5, 0.26, 0.8)
    local tick = CreateFrame("Frame", nil, card)
    local tickAcc = 0
    local sr, sg, sb   -- (the colour as set: set again only when it changes)
    tick:SetScript("OnUpdate", function(_, elapsed)
        tickAcc = tickAcc + (elapsed or 0)
        if tickAcc < 0.05 then return end
        tickAcc = 0
        local r, g, b, on = H.LedNow()
        if not on then r, g, b = 0.08, 0.08, 0.08 end
        if r ~= sr or g ~= sg or b ~= sb then
            sr, sg, sb = r, g, b
            swatch:SetColorTexture(r, g, b, 1)
        end
    end)
    Choice(card, "", -100, -40, LT.BASE_MODES, function() return LT.Base().mode end, function(v)
        LT.Base().mode = v
        LT.ApplyBase()
    end, 64)
    local swatches, n = {}, 0
    local sw = floor((cw - 24 - 4 * 6) / 5)
    for _, c in ipairs(LT.PALETTE) do
        if c.rgb then
            n = n + 1
            local col, row = (n - 1) % 5, floor((n - 1) / 5)
            local b = CreateFrame("Button", nil, card)
            b:SetSize(sw, 26)
            b:SetPoint("TOPLEFT", 12 + col * (sw + 6), -78 - row * 34)
            b.tex = b:CreateTexture(nil, "ARTWORK")
            b.tex:SetPoint("TOPLEFT", 3, -3)
            b.tex:SetPoint("BOTTOMRIGHT", -3, 3)
            b.tex:SetColorTexture(c.rgb[1], c.rgb[2], c.rgb[3], 1)
            b.sel = b:CreateTexture(nil, "BACKGROUND")
            b.sel:SetAllPoints()
            b.sel:SetColorTexture(1, 0.82, 0, 1)
            b:SetScript("OnClick", function()
                local base = LT.Base()
                base.mode, base.color = "color", c.key
                LT.ApplyBase()
                Refresh()
            end)
            b:SetScript("OnEnter", S.ShowTooltip)
            b:SetScript("OnLeave", S.HideTooltip)
            S.Tooltip(b, c.label)
            b.key = c.key
            swatches[#swatches + 1] = b
        end
    end
    local y = -78 - math.ceil(n / 5) * 34 - 8
    Stepper(card, "Brightness", 12, y, { labelWidth = 110, width = cw - 24, step = 0.125, min = 0.125, max = 1, format = Pct,
        get = function() return LT.Base().level end, set = function(v) LT.Base().level = v; LT.ApplyBase() end })
    -- (its motion between moments; "Shape" is the verb only)
    Choice(card, "Resting", 12, y - 28, LT.RESTING, function() return LT.Base().light end,
        function(v) LT.Base().light = v; LT.ApplyBase() end, math.floor((cw - 24 - 112) / 3))
    -- the mic light (WoW Helper only: the game can't reach it); moments' lights can pulse it
    S.Heading(card, "Mic light", 10, y - 64, cw - 20)
    local mic = Choice(card, "", -100, y - 84, LT.MIC_MODES, function() return LT.Base().mic end, function(v)
        LT.Base().mic = v
        LT.ApplyMic()
    end, floor((cw - 24 - 8) / 3))
    -- the moments whose light uses it, and the way to them (each moment's Mic is in its light)
    local micNote = S.Text(card, "", 12, y - 118, cw - 130, 11, GREY)
    micNote:SetWordWrap(false)
    local toMoments = S.NewButton(card, "Moments", cw - 108, y - 112, 96, function()
        if GamepadCompanionAPI and GamepadCompanionAPI.OpenMoments then GamepadCompanionAPI.OpenMoments("light") end
    end, nil, 11, 24)
    S.Tooltip(toMoments, "Mic light", "Per moment")
    -- who draws the lights now
    local who = S.Text(card, "", 12, y - 134, cw - 24, 11, GREY)
    pg.refresh[#pg.refresh + 1] = function()
        local helper = LT.HelperDrives()
        who:SetText("")
        mic:SetAlpha(helper and 1 or 0.45)
        local used = LT.MicMoments and LT.MicMoments() or {}
        micNote:SetText(not helper and "Needs WoW Helper" or #used > 0 and ("Used by " .. table.concat(used, ", ")) or "No moment uses it")
    end
    pg.refresh[#pg.refresh + 1] = function()
        local base = LT.Base()
        for _, b in ipairs(swatches) do b.sel:SetShown(base.mode == "color" and base.color == b.key) end
    end
end

---------------------------------------------------------------------------
-- Camera: autorun counts as moving for Turn Player with Camera; Lazy one hand (LazyHand.lua)
---------------------------------------------------------------------------
local function BuildCamera(frame)
    local AT = ns.AutorunTurn
    if not AT then return end
    local x, y, w, h = Spot("camera")
    local card = S.Card(frame, "Camera", x, y, w, h, "Interface\\Icons\\Ability_Rogue_Sprint")
    local check = S.NewCheck(card, "Autorun turns too", 12, -38, function(self)
        AT.SetEnabled(self:GetChecked() == true)
    end, COL - 60)
    S.Tooltip(check, "Autorun turns too", "Needs Turn with camera: When moving")
    pg.autorun = check
    pg.refresh[#pg.refresh + 1] = function()
        check:SetChecked(AT.Enabled())
        -- (it acts only with the game's "When moving": dimmed otherwise)
        local get = C_CVar and C_CVar.GetCVar
        local ok, v = pcall(function() return get and get(AT.CVAR) end)
        check:SetAlpha((not ok or v == nil or tostring(v) == AT.MOVING) and 1 or 0.45)
    end
    local CP = ns.CameraPitch
    if CP then
        local frame = S.NewCheck(card, "Low camera", 12, -66, function(self)
            CP.SetEnabled(self:GetChecked() == true)
        end, COL - 60)
        S.Tooltip(frame, "Low camera", "Changes game camera settings")
        pg.cameraFraming = frame
        pg.refresh[#pg.refresh + 1] = function() frame:SetChecked(CP.Enabled()) end
    end
    local LH = ns.LazyHand
    if LH then
        local lazy = S.NewCheck(card, "Lazy one hand", 12, -94, function(self)
            local result = LH.Set(self:GetChecked() == true)
            if result == "later" then Say("After combat") end
        end, COL - 60)
        S.Tooltip(lazy, "Lazy one hand", "Right stick moves, camera follows")
        pg.lazyHand = lazy
        pg.refresh[#pg.refresh + 1] = function() lazy:SetChecked(LH.Wanted()) end
        if LH.OnChange then LH.OnChange(function() if pg.built then lazy:SetChecked(LH.Wanted()) end end) end
    end
end

---------------------------------------------------------------------------
-- Windows: the combined bag as a plain grid for the d-pad; the flight list. (The slips that
-- rise and fade, the catch card, the flight card and the rest: the Cards tab, CardsPage.lua)
---------------------------------------------------------------------------
local function BuildBags(frame)
    local BG, FLT = ns.BagGrid, ns.FlightList
    if not (BG or FLT) then return end
    local x, y, w, h = Spot("bags")
    local card = S.Card(frame, "Windows", x, y, w, h, "Interface\\Icons\\INV_Misc_Bag_08")
    if BG then
        local check = S.NewCheck(card, "Bag grid", 12, -38, function(self)
            BG.SetEnabled(self:GetChecked() == true)
        end, COL / 2 - 20)
        S.Tooltip(check, "Bag grid", "D-pad moves item by item")
        pg.bagGrid = check
        pg.refresh[#pg.refresh + 1] = function() check:SetChecked(BG.Enabled()) end
    end
    if FLT then
        local check = S.NewCheck(card, "Flight list", 12, -66, function(self)
            FLT.SetEnabled(self:GetChecked() == true)
        end, COL / 2 - 20)
        S.Tooltip(check, "Flight list", "Beside the flight map")
        pg.flightList = check
        pg.refresh[#pg.refresh + 1] = function() check:SetChecked(FLT.Enabled()) end
        local noteCheck = S.NewCheck(card, "Quest note", COL / 2, -66, function(self)
            FLT.SetNote(self:GetChecked() == true)
        end, COL / 2 - 20)
        S.Tooltip(noteCheck, "Quest note", "Beside the chosen flight")
        pg.flightNote = noteCheck
        pg.refresh[#pg.refresh + 1] = function() noteCheck:SetChecked(FLT.NoteOn()) end
    end
end

---------------------------------------------------------------------------
-- Fishing: R2 casts and catches, L2 puts the lure on (Fishing.lua), which lure
---------------------------------------------------------------------------
local function BuildFishing(frame)
    local F, FL = ns.Fishing, ns.FishingLure
    if not (F and FL) then return end
    local x, y, cw, h = Spot("fishing")
    local card = S.Card(frame, "Fishing", x, y, cw, h, "Interface\\Icons\\Trade_Fishing")
    local function Changed() F.Apply(); FL.Refresh(); Refresh() end
    local r2 = S.NewCheck(card, "R2 casts", 12, -38, function(self) F.Settings().r2 = self:GetChecked() == true; Changed() end, 95)
    S.Tooltip(r2, "R2 casts", "With a pole: cast, then catch")
    local l2 = S.NewCheck(card, "L2 lure", 120, -38, function(self) F.Settings().l2 = self:GetChecked() == true; Changed() end, 95)
    S.Tooltip(l2, "L2 lure", "With a pole: the lure on it")
    local ring = S.NewCheck(card, "Cast ring", 228, -38, function(self) FL.Setting().castRing = self:GetChecked() == true; Changed() end, 95)
    S.Tooltip(ring, "Cast ring", "Replaces the cast bar")
    -- the lure: Auto (the best the skill allows) or one from the bags
    S.Text(card, "Lure", 14, -82, 60, 12, GOLD)
    local icon = card:CreateTexture(nil, "ARTWORK")
    icon:SetSize(22, 22)
    icon:SetPoint("TOPLEFT", 104, -76)
    local name = S.Text(card, "", 132, -82, cw - 200, 12, YELLOW)
    name:SetWordWrap(false)
    -- the choices now: "auto", then each lure in the bags, the chosen one too if it's gone
    local function Choices()
        local list, setting = { "auto" }, FL.Setting().lure
        local have = false
        for _, item in ipairs(FL.Bags()) do
            list[#list + 1] = item.id
            if item.id == tonumber(setting) then have = true end
        end
        if tonumber(setting) and not have then list[#list + 1] = tonumber(setting) end
        return list
    end
    local function Step(dir)
        local list, cur = Choices(), FL.Setting().lure or "auto"
        local i = 1
        for k, v in ipairs(list) do if tostring(v) == tostring(cur) then i = k end end
        i = (i - 1 + dir) % #list + 1
        FL.Setting().lure = list[i]
        Changed()
    end
    local prev = S.NewButton(card, "<", 76, -76, 24, function() Step(-1) end, nil, 13, 24)
    local nextB = S.NewButton(card, ">", cw - 40, -76, 24, function() Step(1) end, nil, 13, 24)
    S.Tooltip(prev, "Lure", "Auto: the best you can use")
    S.Tooltip(nextB, "Lure", "Auto: the best you can use")
    local hint = S.Text(card, "", 14, -116, cw - 28, 11, GREY)
    -- Mining (Mining.lua): a vein in front of you, R2 mines it
    local M = ns.Mining
    local mine = M and S.NewCheck(card, "Mining", 12, -150, function(self)
        M.Settings().r2 = self:GetChecked() == true
        M.Apply()
        Refresh()
    end, 95)
    if mine then S.Tooltip(mine, "Mining", "A vein ahead: R2 mines") end
    -- Herbs (Mining.lua): an herb ahead, R2 picks it
    local herbs = M and S.NewCheck(card, "Herbs", 120, -150, function(self)
        M.Settings().herbs = self:GetChecked() == true
        M.Apply()
        Refresh()
    end, 95)
    if herbs then S.Tooltip(herbs, "Herbs", "An herb ahead: R2 picks") end
    pg.refresh[#pg.refresh + 1] = function()
        local s = F.Settings()
        r2:SetChecked(s.r2 ~= false)
        l2:SetChecked(s.l2 ~= false)
        if mine then mine:SetChecked(M.Settings().r2 ~= false) end
        if herbs then herbs:SetChecked(M.Settings().herbs ~= false) end
        ring:SetChecked(FL.Setting().castRing ~= false)
        local setting = FL.Setting().lure or "auto"
        local pick = FL.Current()
        if setting == "auto" then
            name:SetText("Auto" .. (pick and pick.name and ("  ·  " .. pick.name) or ""))
            icon:SetTexture(pick and pick.icon or "Interface\\Icons\\INV_Misc_Orb_03")
        else
            local id = tonumber(setting)
            name:SetText((C_Item and C_Item.GetItemNameByID and C_Item.GetItemNameByID(id)) or ("Item " .. id))
            icon:SetTexture((C_Item and C_Item.GetItemIconByID and C_Item.GetItemIconByID(id)) or "Interface\\Icons\\INV_Misc_Orb_03")
        end
        icon:SetDesaturated(pick == nil)
        hint:SetText(pick and "" or "None in bags")
    end
end

---------------------------------------------------------------------------
-- Nodes: the node compass's arrows named and coloured (NodeSense.lua, experimental): on or
-- off, and each kind shown, tracked (a halo on its arrow) or muted (no arrow once known), in two
-- popups: Ores (each vein) and Herbs (all at once, then each herb). One view each, a row a
-- kind, its name dimmed above your skill. The card: how many are tracked and muted
---------------------------------------------------------------------------
local MODE_LABELS = { show = "Show", track = "Track", mute = "Mute" }
-- A kind's words: "copper vein" -> "Copper", "khadgar's whisker" -> "Khadgar's Whisker"
local function KindName(name)
    name = name:gsub(" vein$", ""):gsub(" deposit$", ""):gsub(" mineral$", "")
    return (name:gsub("(%a)([%w']*)", function(a, b) return a:upper() .. b end))
end
pg.KindName = KindName

-- The kinds a popup offers: { kind, label, need (skill), apart (a rule above it) }. Ores ends
-- with Treasure (the old card's last kind, 0.93)
function pg.NodeKinds(which)
    local NS, out = ns.NodeSense, {}
    if which == "ores" then
        for _, o in ipairs(NS.ORES) do out[#out + 1] = { o[2], KindName(o[1]), o[3] } end
        out[#out + 1] = { NS.TREASURE, "Treasure", 1, true }
    else
        for i, h in ipairs(NS.HERBS) do out[#out + 1] = { NS.HerbKind(i), KindName(h[1]), h[2] } end
    end
    return out
end

-- "Track 6 · Mute 2", or "All shown"
function pg.NodeSummary(which)
    local NS, track, mute = ns.NodeSense, 0, 0
    for _, k in ipairs(pg.NodeKinds(which)) do
        local m = NS.Mode(k[1])
        if m == "track" then track = track + 1 elseif m == "mute" then mute = mute + 1 end
    end
    if track == 0 and mute == 0 then return "All shown" end
    local parts = {}
    if track > 0 then parts[#parts + 1] = "Track " .. track end
    if mute > 0 then parts[#parts + 1] = "Mute " .. mute end
    return table.concat(parts, "  ·  ")
end

-- One kind's row on f at x, y: its name, then Show / Track / Mute; set(mode), get() -> mode
local ROW_H, NAME_W, SEG_W = 30, 150, 62
local function KindRow(f, x, y, label, get, set)
    local row = { name = S.Text(f, label, x, y - 6, NAME_W - 8, 12, YELLOW) }
    row.name:SetWordWrap(false)
    S.Segments(f, x + NAME_W - 1, y + 1, { SEG_W, SEG_W, SEG_W }, 24)
    row.buttons = {}
    for i, m in ipairs(ns.NodeSense.MODES) do
        row.buttons[m] = S.Segment(f, MODE_LABELS[m], x + NAME_W + (i - 1) * SEG_W, y, SEG_W, function()
            set(m)
            if f.Paint then f.Paint() end
            Refresh()
        end, 11, 24)
    end
    function row.Paint(dim)
        local mode = get()
        for m, b in pairs(row.buttons) do S.SetSelected(b, m == mode) end
        local c = dim and DIM or YELLOW
        row.name:SetTextColor(c[1], c[2], c[3])
    end
    return row
end

-- The popups: made the first time each opens, over the window's middle
local pops = {}
local ROW_W = NAME_W + 3 * SEG_W
function pg.NodePopup(which)
    local NS = ns.NodeSense
    if pops[which] then return pops[which] end
    local kinds = pg.NodeKinds(which)
    local herbs = which == "herbs"
    local cols = herbs and 2 or 1
    local perCol = math.ceil(#kinds / cols)
    local top = herbs and -86 or -48
    local APART = 12   -- (the rule's room above an apart row)
    local extra = 0
    for _, k in ipairs(kinds) do if k[4] then extra = extra + APART end end
    local f = CreateFrame("Frame", herbs and "GamepadCompanionNodeHerbs" or "GamepadCompanionNodeOres", Shell.Window())
    f:SetFrameStrata("DIALOG")
    f:SetToplevel(true)
    f:EnableMouse(true)
    f:SetSize(cols * ROW_W + (cols - 1) * 28 + 32, -top + perCol * ROW_H + extra + 40)
    f:SetPoint("CENTER", Shell.Window(), "CENTER", 0, 0)
    S.Panel(f)
    S.Text(f, herbs and "Herbs" or "Ores", 14, -12, 300, 13, YELLOW)
    f:Hide()
    S.Popup(f, f:GetName(), { outside = true })
    f.rows = {}
    local skill = herbs and NS.HerbSkill or NS.MiningSkill
    -- (Herbs: every herb at once first, each herb's own choice after)
    if herbs then
        local all = KindRow(f, 16, -46, "All herbs", function()
            local first
            for _, k in ipairs(kinds) do
                local m = NS.Mode(k[1])
                if first == nil then first = m elseif m ~= first then return nil end
            end
            return first
        end, function(m) NS.SetAllHerbs(m) end)
        f.all = all
        local rule = f:CreateTexture(nil, "BORDER")
        rule:SetPoint("TOPLEFT", 14, -78); rule:SetPoint("TOPRIGHT", -14, -78); rule:SetHeight(1)
        rule:SetColorTexture(0.68, 0.5, 0.26, 0.35)
    end
    local shift = 0
    for i, k in ipairs(kinds) do
        local col, r = math.floor((i - 1) / perCol), (i - 1) % perCol
        if k[4] then
            shift = shift + APART
            local rule = f:CreateTexture(nil, "BORDER")
            rule:SetPoint("TOPLEFT", 14 + col * (ROW_W + 28), top - r * ROW_H - shift + APART / 2 + 2)
            rule:SetSize(ROW_W + 4, 1)
            rule:SetColorTexture(0.68, 0.5, 0.26, 0.35)
        end
        local row = KindRow(f, 16 + col * (ROW_W + 28), top - r * ROW_H - shift, k[2],
            function() return NS.Mode(k[1]) end, function(m) NS.SetMode(k[1], m) end)
        row.kind, row.need = k[1], k[3]
        for _, b in pairs(row.buttons) do S.Tooltip(b, k[2], k[3] > 1 and ("Skill " .. k[3]) or nil) end
        f.rows[#f.rows + 1] = row
    end
    -- (each herb's own choice needs a WoW Helper that reads it; the herbs' one works with any)
    if herbs then
        f.note = S.Text(f, "Needs newer WoW Helper", 16, -(f:GetHeight() - 26), 400, 11, DIM)
    end
    function f.Paint()
        local ok, have = pcall(skill)
        if not ok then have = nil end
        for _, row in ipairs(f.rows) do row.Paint(have ~= nil and row.need > have) end
        if f.all then f.all.Paint(false) end
        if f.note then
            local K = ns.HelperLink
            f.note:SetShown(not (K and K.HerbChoicesOn and K.HerbChoicesOn()) and NS.HerbModes() ~= nil)
        end
    end
    f:SetScript("OnShow", f.Paint)
    pops[which] = f
    return f
end

function pg.OpenNodes(which)
    local f = pg.NodePopup(which)
    if f:IsShown() then f:Hide() return end
    for k, other in pairs(pops) do if k ~= which then other:Hide() end end
    f:Show()
    f.Paint()
end

local function BuildNodes(frame)
    local NS = ns.NodeSense
    if not NS then return end
    local x, y, cw, h = Spot("nodes")
    local card = S.Card(frame, "Nodes", x, y, cw, h, "Interface\\Icons\\Spell_Nature_Earthquake")
    local names = S.NewCheck(card, "Name the arrows", 12, -38, function(self)
        -- (on: nil, the default; off: false. "x and nil or false" is always false)
        if self:GetChecked() then ns.Shared.CharDB().nodeSense = nil else ns.Shared.CharDB().nodeSense = false end
    end, cw - 40)
    S.Tooltip(names, "Name the arrows", "Experimental · WoW Helper colours them")
    local lines = {}
    for i, which in ipairs({ "ores", "herbs" }) do
        local by = -70 - (i - 1) * 30
        local b = S.NewButton(card, which == "ores" and "Ores" or "Herbs", 12, by, 110, function() pg.OpenNodes(which) end,
            nil, 12, 26)
        S.Tooltip(b, which == "ores" and "Ores" or "Herbs", "Show, Track, Mute")
        pg["nodes" .. which] = b
        lines[which] = S.Text(card, "", 134, by - 7, cw - 146, 11, GREY)
        lines[which]:SetWordWrap(false)
    end
    pg.refresh[#pg.refresh + 1] = function()
        names:SetChecked(NS.Enabled())
        for which, fs in pairs(lines) do fs:SetText(pg.NodeSummary(which)) end
        for _, f in pairs(pops) do if f:IsShown() then f.Paint() end end
    end
end

local function Build(frame)
    BuildHelper(frame)
    BuildNodes(frame)
    BuildTriggers(frame)
    BuildCamera(frame)
    BuildBags(frame)
    BuildFishing(frame)
    BuildRange(frame)
    BuildTiming(frame)
    BuildBase(frame)
    pg.built = true
end

ns.SetupPage = pg

Shell.AddPage({
    key = "setup", name = "Setup", order = 4, icon = "Interface\\Icons\\INV_Misc_Wrench_01",
    build = Build, refresh = Refresh,
    hide = function()
        if L.Ramping() then L.StopRamp() end
    end,
})
