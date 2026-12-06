-- The Profiles tab (Profiles.lua): what this character uses, what new characters
-- start with, every profile with the characters using it, and the safety copies.
--
--  Left                                   Right
--  This character                         [ Controls | Feel ]              Import
--    Alberich  Warrior                    Alberich · In use here
--    Controls [Alberich]  Make my own       Used by Alberich, Mime   Duplicate Rename Share Reset
--      Shared with Mime                   Calm
--    Feel     [Calm]                        Unused
--  New characters start with              Safety copies
--    Warrior  [Alberich]  [Recommended]     Alberich · daily · 3 h          Restore as copy
--
-- A row selected shows its actions in the row (Use here, Duplicate, Rename,
-- Share, Delete only when no character uses it; the one in use: Reset). The
-- footer chips open it on their kind. The pad: the window's ring (Focus.lua)
-- reaches every row and button; A on a row opens its actions (the ring on the
-- first), B closes them again (gpcBack), the pickers are popups the ring enters.
local _, ns = ...
local S, Shell, HUI, P = ns.OptionsSkin, ns.Shell, ns.HapticsUI, ns.Profiles
if not (S and Shell and HUI and P) then return end
local W, PH = Shell.W, Shell.H
local GOLD, GREY, DIM, YELLOW = S.GOLD, S.GREY, S.DIM, S.YELLOW
local RED = HUI.RED or { 1, 0.48, 0.36 }
local WARM = { 1, 0.7, 0.35 }
local floor, min, max = math.floor, math.min, math.max

local pg = { kind = "controls", page = 1, keptPage = 1 }
ns.ProfilesPage = pg

local WORD = { controls = "Controls", feel = "Feel" }
local KINDS = { "controls", "feel" }
local LEFT_W = 410
local RX = LEFT_W + 12
local RW = W - RX
local ROW_H = 44
local LIST_ROWS = 7
local LIST_TOP = -80
local KEPT_TOP = 412
local KEPT_ROWS = 4
local KEPT_H = 34

---------------------------------------------------------------------------
-- Words
---------------------------------------------------------------------------
local function Say(text, warn) Shell.SetStatus(warn and ("|cffff7a5c" .. text .. "|r") or text, true) end
pg.Say = Say
-- A live switch's word: done, After combat, or a reload when a part could not follow
local function Said(ok, needs, done)
    if ok == "after combat" then return Say("After combat") end
    if not ok then return Say("Not now", true) end
    if needs then return Say("Reload to apply · /reload", true) end
    Say(done)
end
local function Trim(text) return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

local function Hex(class)
    local c = class and type(RAID_CLASS_COLORS) == "table" and RAID_CLASS_COLORS[class]
    if type(c) ~= "table" then return nil end
    if type(c.colorStr) == "string" then return c.colorStr end
    if type(c.r) ~= "number" then return nil end
    return string.format("ff%02x%02x%02x", floor(c.r * 255 + 0.5), floor(c.g * 255 + 0.5), floor(c.b * 255 + 0.5))
end
local function Colored(text, class)
    local h = Hex(class)
    return h and ("|c" .. h .. text .. "|r") or text
end
function pg.ClassName(class)
    local names = type(LOCALIZED_CLASS_NAMES_MALE) == "table" and LOCALIZED_CLASS_NAMES_MALE or nil
    if names and type(names[class]) == "string" then return names[class] end
    if type(class) ~= "string" then return "?" end
    return class:sub(1, 1) .. class:sub(2):lower()
end

-- "Used by Alberich, Mime" (three names, then +n), or "Unused"
function pg.UsedBy(users)
    if #users == 0 then return "Unused" end
    local parts = {}
    for i = 1, min(3, #users) do parts[i] = Colored(users[i].name, users[i].class) end
    local s = "Used by " .. table.concat(parts, ", ")
    if #users > 3 then s = s .. " +" .. (#users - 3) end
    return s
end

-- The others using this character's profile: "Shared with Alberich" (two names at most), "Shared · 3"; nil: its own
function pg.Shared(kind)
    local name = P.Current(kind)
    if not name then return nil end
    local others = {}
    for _, u in ipairs(P.Users(kind, name)) do if not u.here then others[#others + 1] = u end end
    if #others == 0 then return nil end
    local names = {}
    for i, u in ipairs(others) do names[i] = u.name end
    if #others > 2 then return "Shared · " .. #others, names end
    return "Shared with " .. table.concat(names, ", "), names
end

-- The Controls row's note: its spells are this class's own ("Spells: Warrior"); nil: no class
function pg.Spells()
    local _, class = P.Me()
    if not (class and ns.ClassLayer) then return nil end
    return "Spells: " .. pg.ClassName(class)
end

local WHY = { day = "daily", deleted = "deleted", reset = "reset", restored = "restored" }
local function Ago(at)
    local s = max(0, (time and time() or 0) - (tonumber(at) or 0))
    if s < 60 then return "now" end
    if s < 3600 then return floor(s / 60) .. " min" end
    if s < 86400 then return floor(s / 3600) .. " h" end
    return floor(s / 86400) .. " d"
end

-- The kept copies of a kind, newest first
function pg.Kept(kind)
    local list = P.Kept(kind)
    table.sort(list, function(a, b)
        if (a.at or 0) ~= (b.at or 0) then return (a.at or 0) > (b.at or 0) end
        return a.index < b.index
    end)
    return list
end

---------------------------------------------------------------------------
-- Refresh: every part reads again (after any action, a switch, a show)
---------------------------------------------------------------------------
local parts = {}
local function Refresh()
    if not pg.built then return end
    for _, fn in ipairs(parts) do fn() end
end
pg.Refresh = Refresh
local function Changed()
    Refresh()
    if ns.ProfileMenu and ns.ProfileMenu.Refresh then ns.ProfileMenu.Refresh() end
end
pg.Changed = Changed

-- The pad's ring on a control (only while the pad is in use)
local function PadFocus(control)
    local F = ns.Focus
    if F and F.state and F.state.active and control then F.Set(control) end
end

-- A row's page shows this name
local function ShowName(name)
    for i, n in ipairs(P.Names(pg.kind)) do
        if n == name then pg.page = floor((i - 1) / LIST_ROWS) + 1 end
    end
end

local function Confirm(anchor, title, word, fn)
    -- (key "off": the danger word in red)
    HUI.Popup(anchor, title, { { key = "off", label = word, icon = false }, { key = "no", label = "Cancel", icon = false } }, nil,
        function(k) if k == "off" then fn() end end, 2, 110, true)
end

---------------------------------------------------------------------------
-- The actions (also the test's way in)
---------------------------------------------------------------------------
function pg.Use(kind, name)
    local ok, needs = P.Switch(kind, name)
    Said(ok, needs, "Switched")
    Changed()
    return ok, needs
end

-- This character's own copy of a shared profile, in use at once
function pg.MakeOwn(kind)
    local current = P.Current(kind)
    if not current then return nil end
    local me = P.Me()
    local made = P.New(kind, me or WORD[kind], current)
    local ok, needs = P.Switch(kind, made)
    Said(ok, needs, "Made: " .. made)
    pg.kind, pg.selected = kind, nil
    ShowName(made)
    Changed()
    return made
end

function pg.Duplicate(kind, name)
    local made = P.New(kind, name .. " copy", name)
    pg.selected = made
    ShowName(made)
    Say("Made: " .. made)
    Changed()
    return made
end

function pg.Rename(kind, old, new)
    new = Trim(new)
    if new == "" or new == old then return false end
    if not P.Rename(kind, old, new) then Say("Name taken", true); return false end
    if pg.selected == old then pg.selected = new end
    Say("Renamed")
    Changed()
    return true
end

function pg.Delete(kind, name)
    if not P.Delete(kind, name) then Say("In use", true); return false end
    if pg.selected == name then pg.selected = nil end
    Say("Deleted · safety copy kept")
    Changed()
    return true
end

function pg.Reset(kind)
    local ok, needs = P.Reset(kind)
    Said(ok, needs, "Reset · safety copy kept")
    Changed()
    return ok
end

function pg.RestoreCopy(index)
    local made, kind = P.BringBack(index)
    if not made then Say("Gone", true); Changed(); return nil end
    pg.kind, pg.selected = kind, made
    ShowName(made)
    Say("Made: " .. made)
    Changed()
    return made
end

function pg.Import(text)
    local made, kind = P.Import(Trim(text))
    if not made then Say(kind or "Not a profile", true); return nil end
    pg.kind, pg.selected = kind, made
    ShowName(made)
    Say("Added: " .. made)
    Changed()
    return made
end

function pg.SetStart(kind, class, name)
    local ok = P.SetStart(kind, class, name)
    Changed()
    return ok
end

---------------------------------------------------------------------------
-- A plate that opens a picker (a profile name, left aligned)
---------------------------------------------------------------------------
local function Plate(parent, x, y, w, h, onClick)
    local b = S.NewButton(parent, "", x, y, w, onClick, nil, 12, h or 28)
    b.label:ClearAllPoints()
    b.label:SetPoint("LEFT", 10, 0)
    b.label:SetPoint("RIGHT", -8, 0)
    b.label:SetJustifyH("LEFT")
    return b
end

-- Profile names for a picker; first (optional): { key, label } on top (Empty, Recommended)
local NONE = "\001none"
local function Entries(kind, first)
    local list = {}
    if first then list[1] = { key = first[1], label = first[2], icon = false } end
    for _, name in ipairs(P.Names(kind)) do list[#list + 1] = { key = name, label = name, icon = false } end
    return list
end

local function Danger(button, on)
    button.danger = on
    local c = on and RED or GOLD
    if button:IsEnabled() then button.label:SetTextColor(c[1], c[2], c[3]) end
end

---------------------------------------------------------------------------
-- This character: name and class, the two profiles, shared, Make my own
---------------------------------------------------------------------------
local function BuildMine(frame)
    local card = S.Card(frame, "This character", 0, 0, LEFT_W, 186, "Interface\\Icons\\INV_Misc_GroupLooking")
    pg.mine = card
    local who = S.Text(card, "", 12, -42, LEFT_W - 24, 14, GOLD)
    who:SetWordWrap(false)
    pg.who = who
    pg.rows = {}
    for i, kind in ipairs(KINDS) do
        local y = -66 - (i - 1) * 58
        S.Text(card, WORD[kind], 14, y - 8, 76, 12, GOLD)
        local plate
        plate = Plate(card, 92, y, 196, 28, function()
            local current = P.Current(kind)
            if not current then return end
            HUI.Popup(plate, WORD[kind], Entries(kind), current, function(name)
                if name ~= P.Current(kind) then pg.Use(kind, name) end
            end, 1, 220, "down")
        end)
        S.Tooltip(plate, WORD[kind], kind == "feel" and "Vibration, light, sound" or "Buttons, touchpad, bars · spells per class")
        local own = S.NewButton(card, "Make my own", 294, y, 104, function() pg.MakeOwn(kind) end, nil, 11, 28)
        S.Tooltip(own, "Make my own", "A copy for this character")
        local badge = S.Text(card, "", 96, y - 34, LEFT_W - 110, 11, WARM)
        badge:SetWordWrap(false)
        -- (Controls: the spells are this class's own, a quiet note at the badge line's end)
        local spells
        if kind == "controls" then
            spells = S.Text(card, "", 96, y - 34, LEFT_W - 110, 11, GREY)
            spells:SetJustifyH("RIGHT")
            spells:SetWordWrap(false)
        end
        pg.rows[kind] = { plate = plate, own = own, badge = badge, spells = spells }
        parts[#parts + 1] = function()
            local name = P.Current(kind)
            plate.label:SetText(name or "—")
            plate:SetEnabled(name ~= nil)
            local text = pg.Shared(kind)
            badge:SetText(text or "")
            badge:SetShown(text ~= nil)
            own:SetShown(text ~= nil)
            if spells then
                local note = pg.Spells()
                spells:SetText(note or "")
                spells:SetShown(note ~= nil)
            end
        end
    end
    parts[#parts + 1] = function()
        local name, class = P.Me()
        if name then who:SetText(Colored(name, class) .. "   |cff9e9e9e" .. (class and pg.ClassName(class) or "") .. "|r")
        else who:SetText("|cff9e9e9eProfiles off this session|r") end
    end
end

---------------------------------------------------------------------------
-- New characters start with: a row per class with a start, and this class
---------------------------------------------------------------------------
local START_TOP, START_ROW = -62, 30
local function BuildStart(frame)
    local top = -196
    local card = S.Card(frame, "New characters start with", 0, top, LEFT_W, PH + top, "Interface\\Icons\\INV_Misc_Note_02")
    pg.start = card
    S.Text(card, "Controls", 112, -40, 140, 11, GREY)
    S.Text(card, "Feel", 262, -40, 140, 11, GREY)
    local rows = {}
    pg.startRows = rows
    local FIRST = { controls = "Empty", feel = "Recommended" }
    -- (every row made now, never while the window is open: as many as fit; a class past them keeps its start)
    local fit = floor((PH + top + START_TOP - 8) / START_ROW)
    for i = 1, fit do
        local y = START_TOP - (i - 1) * START_ROW
        local r = { y = y }
        r.class = S.Text(card, "", 14, y - 7, 94, 12, GOLD)
        r.class:SetWordWrap(false)
        for j, kind in ipairs(KINDS) do
            local plate
            plate = Plate(card, 108 + (j - 1) * 150, y, 144, 26, function()
                local class = r.key
                local first = { NONE, FIRST[kind] }
                HUI.Popup(plate, pg.ClassName(class) .. " · " .. WORD[kind], Entries(kind, first), P.Start(kind, class) or NONE,
                    function(name)
                        pg.SetStart(kind, class, name ~= NONE and name or nil)
                        Say(pg.ClassName(class) .. ": " .. (name ~= NONE and name or FIRST[kind]))
                    end, 1, 220, "down")
            end)
            S.Tooltip(plate, WORD[kind])
            r[kind] = plate
        end
        rows[i] = r
    end
    pg.startEmpty = S.Text(card, "Profiles off this session", 14, START_TOP - 6, LEFT_W - 28, 12, DIM)
    parts[#parts + 1] = function()
        local _, mine = P.Me()
        local list = {}
        if mine then list[1] = mine end
        for _, class in ipairs(P.StartClasses()) do if class ~= mine then list[#list + 1] = class end end
        for i, r in ipairs(rows) do
            local class = list[i]
            r.key = class
            r.class:SetShown(class ~= nil)
            for _, kind in ipairs(KINDS) do r[kind]:SetShown(class ~= nil) end
            if class then
                r.class:SetText(Colored(pg.ClassName(class), class))
                for _, kind in ipairs(KINDS) do
                    local name = P.Start(kind, class)
                    r[kind].label:SetText(name or ("|cff9e9e9e" .. FIRST[kind] .. "|r"))
                end
            end
        end
        pg.startEmpty:SetShown(#list == 0)
    end
end

---------------------------------------------------------------------------
-- The list: Controls | Feel, Import, a row per profile, its actions in it
---------------------------------------------------------------------------
local ACTIONS = {
    { key = "use", label = "Use here", w = 84 },
    { key = "duplicate", label = "Duplicate", w = 84 },
    { key = "rename", label = "Rename", w = 74 },
    { key = "share", label = "Share", w = 62 },
    { key = "delete", label = "Delete", w = 66, danger = true },
    { key = "reset", label = "", w = 108, danger = true },
}

local function Act(row, key, button)
    local kind, name = pg.kind, row.name
    if not name then return end
    if key == "use" then pg.Use(kind, name)
    elseif key == "duplicate" then pg.Duplicate(kind, name)
    elseif key == "rename" then
        HUI.TextWindow("Rename " .. name, name, function(text) pg.Rename(kind, name, text) end, "Rename")
    elseif key == "share" then
        HUI.TextWindow("Share " .. name, P.Export(kind, name) or "")
    elseif key == "delete" then
        Confirm(button, "Delete " .. name .. "?", "Delete", function() pg.Delete(kind, name) end)
    elseif key == "reset" then
        Confirm(button, kind == "feel" and "Back to Recommended?" or "Start empty?", "Reset", function() pg.Reset(kind) end)
    end
end

-- The actions a profile has: in use here (Reset), used elsewhere (no Delete), unused (Delete)
function pg.ActionsFor(kind, name)
    local here = P.Current(kind) == name
    return { use = not here, duplicate = true, rename = true, share = true,
        delete = not here and not P.InUse(kind, name), reset = here }
end

local function Select(row)
    if pg.selected == row.name then pg.selected = nil else pg.selected = row.name end
    Refresh()
    -- (the pad: the ring on the first action)
    if pg.selected == row.name then
        for _, a in ipairs(ACTIONS) do
            local b = row.actions[a.key]
            if b:IsShown() then PadFocus(b); break end
        end
    end
end

-- B: the actions close, the ring back on their row
local function Back()
    if not pg.selected then return false end
    local name = pg.selected
    pg.selected = nil
    Refresh()
    for _, r in ipairs(pg.list) do if r.name == name and r:IsShown() then PadFocus(r) end end
    return true
end
pg.Back = Back

local function ListRow(card, i)
    local w = RW - 24
    local row = CreateFrame("Button", nil, card)
    row:SetPoint("TOPLEFT", 12, LIST_TOP - (i - 1) * ROW_H)
    row:SetSize(w, ROW_H - 4)
    local wash = row:CreateTexture(nil, "BACKGROUND")
    wash:SetAllPoints()
    wash:SetColorTexture(1, 0.85, 0.55, i % 2 == 0 and 0.07 or 0.04)
    local hover = row:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 0.8, 0.4, 0.06)
    row.sel = row:CreateTexture(nil, "BACKGROUND", nil, 1)
    row.sel:SetAllPoints()
    row.sel:SetColorTexture(1, 0.75, 0.3, 0.12)
    row.sel:Hide()
    row.accent = row:CreateTexture(nil, "ARTWORK")
    row.accent:SetPoint("TOPLEFT", 0, -4); row.accent:SetPoint("BOTTOMLEFT", 0, 4); row.accent:SetWidth(2)
    row.accent:SetColorTexture(1, 0.78, 0.25, 0.9)
    row.label = S.Text(row, "", 12, -6, 260, 13, GOLD)
    row.label:SetWordWrap(false)
    row.here = S.Text(row, "In use here", 0, 0, 110, 11, YELLOW)
    row.here:ClearAllPoints()
    row.here:SetPoint("LEFT", row.label, "RIGHT", 10, 0)
    row.used = S.Text(row, "", 12, -23, 300, 11, GREY)
    row.used:SetWordWrap(false)
    row.actions = {}
    for _, a in ipairs(ACTIONS) do
        local b
        b = S.NewButton(row, a.label, 0, -6, a.w, function() Act(row, a.key, b) end, nil, 11, 28)
        b:Hide()
        row.actions[a.key] = b
    end
    S.Tooltip(row.actions.delete, "Delete", "A safety copy is kept")
    S.Tooltip(row.actions.share, "Share", "A text to paste")
    row:SetScript("OnClick", function() Select(row) end)
    row:SetScript("OnEnter", S.ShowTooltip)
    row:SetScript("OnLeave", S.HideTooltip)
    row.gpcBack = Back
    return row
end

local function BuildList(frame)
    local card = S.Card(frame, nil, RX, 0, RW, KEPT_TOP - 10)
    pg.listCard = card
    -- Controls | Feel
    S.Segments(card, 12, -12, { 110, 110 }, 28)
    pg.kinds = {}
    for i, kind in ipairs(KINDS) do
        local b = S.Segment(card, WORD[kind], 13 + (i - 1) * 110, -13, 110, function()
            if pg.kind ~= kind then pg.kind, pg.page, pg.keptPage, pg.selected = kind, 1, 1, nil end
            Refresh()
        end, 12, 28)
        pg.kinds[kind] = b
    end
    local import = S.NewButton(card, "Import", RW - 12 - 90, -12, 90, function()
        HUI.TextWindow("Import", "", function(text) pg.Import(text) end, "Add")
    end, nil, 12, 30)
    S.Tooltip(import, "Import", "Paste a shared profile")
    pg.importButton = import
    -- pages: ‹ 1/2 ›
    pg.prev = S.NewButton(card, "‹", 0, 0, 26, function() pg.page = pg.page - 1; pg.selected = nil; Refresh() end, nil, 13, 24)
    pg.next = S.NewButton(card, "›", 0, 0, 26, function() pg.page = pg.page + 1; pg.selected = nil; Refresh() end, nil, 13, 24)
    pg.pageText = S.Text(card, "", 0, 0, 44, 11, GREY)
    pg.pageText:SetJustifyH("CENTER")
    pg.next:ClearAllPoints(); pg.next:SetPoint("RIGHT", import, "LEFT", -12, 0)
    pg.pageText:ClearAllPoints(); pg.pageText:SetPoint("RIGHT", pg.next, "LEFT", -2, 0)
    pg.prev:ClearAllPoints(); pg.prev:SetPoint("RIGHT", pg.pageText, "LEFT", -2, 0)
    local rule = card:CreateTexture(nil, "BORDER")
    rule:SetPoint("TOPLEFT", 10, -52); rule:SetSize(RW - 20, 1)
    rule:SetColorTexture(0.68, 0.50, 0.26, 0.25)
    pg.list = {}
    for i = 1, LIST_ROWS do pg.list[i] = ListRow(card, i) end
    pg.listEmpty = S.Text(card, "Profiles off this session", 14, LIST_TOP - 6, RW - 28, 12, DIM)

    parts[#parts + 1] = function()
        local kind = pg.kind
        for k, b in pairs(pg.kinds) do S.SetSelected(b, k == kind) end
        local names = P.Names(kind)
        if pg.selected and not P.DB()[kind][pg.selected] then pg.selected = nil end
        local pages = max(1, math.ceil(#names / LIST_ROWS))
        pg.page = max(1, min(pages, pg.page))
        local paged = pages > 1
        pg.prev:SetShown(paged); pg.next:SetShown(paged); pg.pageText:SetShown(paged)
        if paged then
            pg.pageText:SetText(pg.page .. "/" .. pages)
            pg.prev:SetEnabled(pg.page > 1)
            pg.next:SetEnabled(pg.page < pages)
        end
        local on = P.Current(kind) ~= nil
        pg.listEmpty:SetShown(not on)
        pg.importButton:SetEnabled(on)
        local first = (pg.page - 1) * LIST_ROWS
        for i, row in ipairs(pg.list) do
            local name = on and names[first + i] or nil
            row.name = name
            row:SetShown(name ~= nil)
            if name then
                local here = P.Current(kind) == name
                local users = P.Users(kind, name)
                local selected = pg.selected == name
                row.label:SetText(name)
                -- (the name as wide as it is, "In use here" after it; a long one is cut, its tooltip whole)
                local sw = row.label:GetStringWidth()
                row.label:SetWidth(min(type(sw) == "number" and sw > 0 and (sw + 4) or 260, here and 240 or 340))
                row.here:SetShown(here)
                row.used:SetText(pg.UsedBy(users))
                row.sel:SetShown(selected)
                row.accent:SetShown(here)
                -- (more than three: every name in the tooltip)
                local all = {}
                for j, u in ipairs(users) do all[j] = u.name end
                S.Tooltip(row, name, #users > 3 and table.concat(all, ", ") or nil)
                -- its actions, right to left
                local has = pg.ActionsFor(kind, name)
                local x = row:GetWidth() - 6
                if type(x) ~= "number" or x <= 0 then x = RW - 30 end
                for j = #ACTIONS, 1, -1 do
                    local a = ACTIONS[j]
                    local b = row.actions[a.key]
                    local show = selected and has[a.key] == true
                    b:SetShown(show)
                    if show then
                        if a.key == "reset" then b.label:SetText(kind == "feel" and "Recommended" or "Start empty") end
                        x = x - a.w
                        b:ClearAllPoints()
                        b:SetPoint("TOPLEFT", x, -6)
                        x = x - 4
                        S.SetSelected(b, a.key == "use")
                        if a.danger then Danger(b, true) end
                    end
                end
                S.Tooltip(row.actions.reset, kind == "feel" and "Back to Recommended" or "Start empty", "A safety copy is kept")
                row.used:SetWidth(max(120, (selected and x or (RW - 30)) - 16))
            end
        end
    end
end

---------------------------------------------------------------------------
-- Safety copies: the kept copies of the kind, newest first; Restore as copy
---------------------------------------------------------------------------
local function BuildKept(frame)
    local card = S.Card(frame, "Safety copies", RX, -KEPT_TOP, RW, PH - KEPT_TOP, "Interface\\Icons\\INV_Misc_Bag_10")
    pg.keptCard = card
    pg.keptPrev = S.NewButton(card, "‹", 0, 0, 26, function() pg.keptPage = pg.keptPage - 1; Refresh() end, nil, 13, 22)
    pg.keptNext = S.NewButton(card, "›", 0, 0, 26, function() pg.keptPage = pg.keptPage + 1; Refresh() end, nil, 13, 22)
    pg.keptText = S.Text(card, "", 0, 0, 44, 11, GREY)
    pg.keptText:SetJustifyH("CENTER")
    pg.keptNext:ClearAllPoints(); pg.keptNext:SetPoint("TOPRIGHT", -10, -4)
    pg.keptText:ClearAllPoints(); pg.keptText:SetPoint("RIGHT", pg.keptNext, "LEFT", -2, 0)
    pg.keptPrev:ClearAllPoints(); pg.keptPrev:SetPoint("RIGHT", pg.keptText, "LEFT", -2, 0)
    pg.keptRows = {}
    for i = 1, KEPT_ROWS do
        local r = CreateFrame("Frame", nil, card)
        r:SetPoint("TOPLEFT", 12, -40 - (i - 1) * KEPT_H)
        r:SetSize(RW - 24, KEPT_H - 4)
        local wash = r:CreateTexture(nil, "BACKGROUND")
        wash:SetAllPoints()
        wash:SetColorTexture(1, 0.85, 0.55, i % 2 == 0 and 0.07 or 0.04)
        r.text = S.Text(r, "", 12, -8, RW - 200, 12, GOLD)
        r.text:SetWordWrap(false)
        r.restore = S.NewButton(r, "Restore as copy", RW - 24 - 140, -2, 136, function()
            if r.index then pg.RestoreCopy(r.index) end
        end, nil, 11, 26)
        S.Tooltip(r.restore, "Restore as copy", "A new profile; none replaced")
        pg.keptRows[i] = r
    end
    pg.keptEmpty = S.Text(card, "None yet", 14, -46, RW - 28, 12, DIM)
    parts[#parts + 1] = function()
        local list = pg.Kept(pg.kind)
        local pages = max(1, math.ceil(#list / KEPT_ROWS))
        pg.keptPage = max(1, min(pages, pg.keptPage))
        local paged = pages > 1
        pg.keptPrev:SetShown(paged); pg.keptNext:SetShown(paged); pg.keptText:SetShown(paged)
        if paged then
            pg.keptText:SetText(pg.keptPage .. "/" .. pages)
            pg.keptPrev:SetEnabled(pg.keptPage > 1)
            pg.keptNext:SetEnabled(pg.keptPage < pages)
        end
        pg.keptEmpty:SetShown(#list == 0)
        local first = (pg.keptPage - 1) * KEPT_ROWS
        for i, r in ipairs(pg.keptRows) do
            local e = list[first + i]
            r.index = e and e.index or nil
            r:SetShown(e ~= nil)
            if e then
                r.text:SetText(e.name .. "|cff9e9e9e  ·  " .. (WHY[e.why] or e.why or "") .. "  ·  " .. Ago(e.at) .. "|r")
            end
        end
    end
end

local function Build(frame)
    BuildMine(frame)
    BuildStart(frame)
    BuildList(frame)
    BuildKept(frame)
    pg.built = true
end

-- Open on a kind (the footer chips)
function pg.Open(kind)
    if kind == "controls" or kind == "feel" then
        if pg.kind ~= kind then pg.page, pg.keptPage = 1, 1 end
        pg.kind, pg.selected = kind, nil
        local current = P.Current(kind)
        if current then ShowName(current) end
    end
    Shell.Open("profiles")
end

Shell.AddPage({
    key = "profiles", name = "Profiles", order = 6.5, glyph = "topic-profiles",
    icon = "Interface\\Icons\\INV_Misc_GroupLooking",
    build = Build, refresh = Refresh,
    hide = function() pg.selected = nil; if HUI.HidePopup then HUI.HidePopup() end end,
})
