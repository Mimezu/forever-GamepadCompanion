-- The two profile chips in the window's footer (Profiles.lua): Controls and
-- Feel, each with its own menu: the profiles (pick: switch, live), New,
-- Copy, Rename, For new <class>, Reset, Delete, Earlier copies, Share.
local _, ns = ...
local S, Shell, HUI, P = ns.OptionsSkin, ns.Shell, ns.HapticsUI, ns.Profiles
local M = {}
ns.ProfileMenu = M

local KINDS = { { "controls", "Controls" }, { "feel", "Feel" } }
local chips = {}

local function Say(text, warn) Shell.SetStatus(warn and ("|cffff7a5c" .. text .. "|r") or text, true) end
-- A live switch's word: Switched, After combat, or a reload when a part could not follow
local function Said(ok, needs, done)
    if ok == "after combat" then return Say("After combat") end
    if not ok then return Say("Not in combat", true) end
    if needs then return Say("Reload to apply · /reload", true) end
    Say(done)
end
local function Trim(text) return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

function M.Refresh()
    for _, c in ipairs(chips) do
        local name = P.Current(c.kind)
        c.label:SetText(c.word .. ": " .. (name or "—"))
        c:SetEnabled(name ~= nil)
    end
end

local function Confirm(anchor, title, word, fn)
    HUI.Popup(anchor, title, { { key = "yes", label = word, icon = false }, { key = "no", label = "Cancel", icon = false } }, nil,
        function(k) if k == "yes" then fn() end end, 2, 110, true)
end

local WHY = { day = "daily", deleted = "deleted", reset = "reset", restored = "restored" }
local function Ago(at)
    local s = math.max(0, (time and time() or 0) - (tonumber(at) or 0))
    if s < 3600 then return math.floor(s / 60) .. " min" end
    if s < 86400 then return math.floor(s / 3600) .. " h" end
    return math.floor(s / 86400) .. " d"
end

local function ClassName()
    local name = UnitClass and UnitClass("player")
    return type(name) == "string" and name or "class"
end

function M.Open(kind, anchor)
    local current = P.Current(kind)
    if not current then return end
    local word = kind == "feel" and "Feel" or "Controls"
    local entries = {}
    for _, name in ipairs(P.Names(kind)) do entries[#entries + 1] = { key = "use:" .. name, label = name, icon = false } end
    for _, a in ipairs({ { "new", "New" }, { "copy", "Copy" }, { "rename", "Rename" },
        { "start", P.IsStart(kind) and "Class start: on" or "Class start" },
        { "reset", "Reset" }, { "delete", "Delete" }, { "earlier", "Earlier copies" }, { "share", "Share" } }) do
        entries[#entries + 1] = { key = a[1], label = a[2], icon = false }
    end
    HUI.Popup(anchor, word, entries, "use:" .. current, function(key)
        local name = key:match("^use:(.+)$")
        if name then
            if name ~= current then
                local ok, needs = P.Switch(kind, name)
                Said(ok, needs, "Switched")
            end
        elseif key == "new" then
            HUI.TextWindow("New " .. word, P.Free(kind, word), function(text)
                local made = P.New(kind, Trim(text) ~= "" and Trim(text) or word)
                Say("Made: " .. made)
            end, "Make")
        elseif key == "copy" then
            Say("Made: " .. P.New(kind, current .. " copy", current))
        elseif key == "rename" then
            HUI.TextWindow("Rename " .. current, current, function(text)
                if P.Rename(kind, current, Trim(text)) then M.Refresh() else Say("Name taken", true) end
            end, "Rename")
        elseif key == "start" then
            P.StartHere(kind, not P.IsStart(kind))
            Say(P.IsStart(kind) and ("New " .. ClassName() .. ": " .. current) or "")
        elseif key == "reset" then
            Confirm(anchor, kind == "feel" and "Back to Recommended?" or "Start empty?", "Reset", function()
                local ok, needs = P.Reset(kind)
                Said(ok, needs, "Reset")
                M.Refresh()
            end)
        elseif key == "delete" then
            local unused = {}
            for _, n in ipairs(P.Names(kind)) do if not P.InUse(kind, n) then unused[#unused + 1] = { key = n, label = n, icon = false } end end
            if #unused == 0 then return Say("All in use", true) end
            HUI.Popup(anchor, "Delete", unused, nil, function(n)
                Confirm(anchor, "Delete " .. n .. "?", "Delete", function() P.Delete(kind, n); Say("Deleted: " .. n) end)
            end, 2, 150, true)
        elseif key == "earlier" then
            local list = {}
            for _, e in ipairs(P.Kept(kind)) do
                list[#list + 1] = { key = e.index, label = e.name .. " · " .. (WHY[e.why] or e.why or "") .. " · " .. Ago(e.at), icon = false }
            end
            if #list == 0 then return Say("None yet", true) end
            HUI.Popup(anchor, "Earlier copies", list, nil, function(i)
                local made = P.BringBack(i)
                Say(made and ("Made: " .. made) or "Gone", not made)
            end, 1, 240, true)
        elseif key == "share" then
            local text = P.Export(kind, current)
            HUI.TextWindow("Share · paste one to add it", text, function(pasted)
                if Trim(pasted) == Trim(text) then return end
                local made, why = P.Import(Trim(pasted))
                Say(made and ("Added: " .. made) or why, not made)
            end, "Add")
        end
        M.Refresh()
    end, 2, 150, true)
end

-- Into the footer, left of `right` (the version)
function M.Build(window, right)
    local x = -12
    for i = #KINDS, 1, -1 do
        local k = KINDS[i]
        local chip = S.NewButton(window, "", 0, 0, 180, nil, nil, 11, 26)
        chip:ClearAllPoints()
        chip:SetPoint("RIGHT", right, "LEFT", x, 0)
        chip.kind, chip.word = k[1], k[2]
        chip:SetScript("OnClick", function(self) M.Open(self.kind, self) end)
        S.Tooltip(chip, k[2], k[1] == "feel" and "Vibration, light, sound" or "Buttons, touchpad, bars")
        chips[#chips + 1] = chip
        x = x - 186
    end
    M.Refresh()
end

M.chips = chips

-- A switch (live, or after combat): the chips name the new profile
if P and P.OnSwitch then
    P.OnSwitch(function(phase) if phase == "switched" then M.Refresh() end end, 91)
end
