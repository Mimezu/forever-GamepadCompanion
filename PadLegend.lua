-- Our own legend bars, built as Blizzard's footers build theirs (InputPromptLegends): one prompt
-- per key, their template and divider, then their layout. Nothing written into Blizzard's
-- footers: a legend of ours on a frame of ours. Used by BankMove (the bank's bar) and BagSort
-- (R3 Sort beside the bag bar).
local _, ns = ...
local PL = {}
ns.PadLegend = PL

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e = pcall(fn, ...)
    if ok then return a, b, c, d, e end
end
PL.Call = Call

-- The game's own text for a label, else ours
function PL.Text(name, fallback)
    local t = _G[name]
    return type(t) == "string" and t ~= "" and t or fallback
end

-- Blizzard's bag windows (each has a gamepadFooter with its inputLegend)
function PL.BagFrames()
    local list = { _G.ContainerFrameCombinedBags }
    for i = 1, (_G.NUM_CONTAINER_FRAMES or 13) do list[#list + 1] = _G["ContainerFrame" .. i] end
    return list
end

-- A bag window's own legend (Blizzard's), or nil
function PL.BagLegend(frame)
    local footer = type(frame) == "table" and frame.gamepadFooter
    local legend = type(footer) == "table" and footer.inputLegend
    return type(legend) == "table" and legend or nil
end

-- A legend on holder with entries { { id, key, text }, ... }: legend, prompts (id -> prompt
-- frame), or nil when this client has no legends
function PL.New(holder, entries)
    local L = _G.InputPromptLegends
    if not (L and L.CreateInputLegend) then return nil end
    local prompts = {}
    local ok, made = pcall(function()
        local l = L.CreateInputLegend(holder, "legend")
        local divider = _G.GAMEPAD_PROMPT_DIVIDER_SLASH or "SLASH"
        for _, e in ipairs(entries) do
            local prompt = l:GetOrCreatePromptFrameUsingTemplateAndInputs("StandardOneIcon", { e[2] }, divider)
            prompt:SetPromptText(e[3])
            prompt:EnablePrompt()
            prompt:Show()
            prompts[e[1]] = prompt
        end
        l:ApplyDefaultPromptPositioning()
        return l
    end)
    if not (ok and made) then return nil, nil, (not ok) and made or nil end
    return made, prompts
end

-- A prompt's new text, the legend laid out again
function PL.SetText(prompt, legend, text)
    Call(prompt.SetPromptText, prompt, text)
    Call(legend.ApplyDefaultPromptPositioning, legend)
end

-- A prompt's text now
function PL.TextOf(prompt)
    local desc = type(prompt) == "table" and prompt.ControlDescText
    local fs = type(desc) == "table" and desc.FontString
    return fs and Call(fs.GetText, fs)
end

-- The box a legend draws (its prompts and background): Blizzard's legend frame itself has no size
function PL.Box(legend)
    local box = type(legend) == "table" and legend.promptContainerFrame
    return type(box) == "table" and box or legend
end
