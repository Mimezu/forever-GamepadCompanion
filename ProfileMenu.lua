-- The two profile chips in the window's footer (Profiles.lua): "Controls: <name>"
-- and "Feel: <name>", the profiles this character uses. A click opens the
-- Profiles page (ProfilesPage.lua) on that kind.
local _, ns = ...
local S, P = ns.OptionsSkin, ns.Profiles
local M = {}
ns.ProfileMenu = M

local KINDS = { { "controls", "Controls" }, { "feel", "Feel" } }
local chips = {}

function M.Refresh()
    for _, c in ipairs(chips) do
        local name = P.Current(c.kind)
        c.label:SetText(c.word .. ": " .. (name or "—"))
    end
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
        chip:SetScript("OnClick", function(self)
            if ns.ProfilesPage then ns.ProfilesPage.Open(self.kind) end
        end)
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
