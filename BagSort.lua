-- Hold R3 in the bags: Blizzard's bag clean-up (C_Container.SortBags).
--
-- While a bag window has the gamepad's focus (gamepad mode, out of combat), R3 (PADRSTICK) is
-- ours: held HOLD s it sorts the bags; a shorter tap does what R3 did before, through a /click
-- of its old binding ("CLICK HaloButton:p1" -> Halo's ring as its macro opens it; any other
-- click -> that click; a game command can't be replayed: the tap does nothing). Bound with
-- priority, taken back when another binding takes R3 while the bags have focus.
--
-- The bag bar gets a prompt of its own beside Blizzard's: R3 "Sort (hold)", counting down as
-- Blizzard's press-and-hold buttons do while it is held (GamepadPressAndHoldButtonMixin). A
-- legend of ours (InputPromptLegends), nothing written into Blizzard's footer.
-- Pure: BS.TapMacro, BS.Countdown (tests/BagSort.lua)
local _, ns = ...
local BS = {}
ns.BagSort = BS

BS.KEY = "PADRSTICK"
BS.BUTTON = "GamepadCompanionBagSort"
BS.HOLD = 0.8
BS.LABEL = "Sort"

-- What a tap replays, from the binding R3 had: a macro, or nil
function BS.TapMacro(action)
    if type(action) ~= "string" then return nil end
    local frame, button = action:match("^CLICK ([^:]+):(.+)$")
    if not frame then return nil end
    if frame == "HaloButton" then
        local id = button:match("^p(%d+)$")
        if id then return "/click HaloButton t" .. id .. " LeftButton true" end
    end
    if frame == BS.BUTTON then return nil end
    return "/click " .. frame .. " " .. button
end

-- The prompt's text while held, as Blizzard's press-and-hold buttons count: thirds of a second left
function BS.Countdown(label, held)
    if type(held) ~= "number" or held <= 0 then return label .. " (hold)" end
    local left = math.max(0, BS.HOLD - held)
    return label .. " " .. math.floor(left * 3)
end

if not CreateFrame then return end

local Sh, PL = ns.Shared, ns.PadLegend
local Call = PL.Call
local function InCombat() return InCombatLockdown and InCombatLockdown() end

function BS.Enabled() return Sh.CharDB().bagSort ~= false end
function BS.SetEnabled(on) Sh.CharDB().bagSort = on == true; BS.Refresh() end

local BagFrames = PL.BagFrames

local function GamepadUI()
    local util = _G.InputUtil
    return util and util.IsGamepadUIEnabled and Call(util.IsGamepadUIEnabled) == true or false
end

-- The bag window with the gamepad's focus, or nil
function BS.FocusedBag()
    local manager = GamepadMode and GamepadMode.FrameControlsManager
    local focused = manager and manager.isUIFocused and manager.focusedFrame
    if not focused then return nil end
    for _, frame in ipairs(BagFrames()) do
        if frame and frame == focused and Call(frame.IsShown, frame) then return frame end
    end
    return nil
end

-- Sort ----------------------------------------------------------------------------------------
function BS.Sort()
    if InCombat() then return false end
    local sort = C_Container and C_Container.SortBags or _G.SortBags
    if not sort then return false end
    Call(sort)
    if PlaySound then pcall(PlaySound, SOUNDKIT and SOUNDKIT.UI_BAG_SORTING_01 or 852) end
    return true
end

-- The button: a tap replays R3's old binding (its macro, set for the release), a hold sorts --
local button = CreateFrame("Button", BS.BUTTON, UIParent, "SecureActionButtonTemplate")
button:SetSize(1, 1)
button:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -20, 20)
button:RegisterForClicks("AnyDown", "AnyUp")
button:SetAttribute("useOnKeyDown", false)   -- (the tap acts on the release)
local tapMacro            -- R3's old binding as a macro, read when bound
local downAt, sorted      -- the press under way
local Prompt              -- (below)

button:SetScript("PreClick", function(self, _, down)
    if InCombat() then return end
    if down then
        downAt, sorted = GetTime(), false
        self:SetAttribute("type", nil)
        return
    end
    local tap = downAt and not sorted and (GetTime() - downAt) < BS.HOLD
    downAt = nil
    if tap and tapMacro then
        self:SetAttribute("type", "macro")
        self:SetAttribute("macrotext", tapMacro)
    else
        self:SetAttribute("type", nil)
    end
end)
button:SetScript("PostClick", function(self, _, down)
    if down or InCombat() then return end
    self:SetAttribute("type", nil)
    if Prompt then Prompt() end
end)

-- Bound ----------------------------------------------------------------------------------------
local owner = CreateFrame("Frame")
local bound = false
local ACTION = "CLICK " .. BS.BUTTON .. ":LeftButton"
local claim = {}

local function Unbind()
    if not bound or InCombat() then return end
    ClearOverrideBindings(owner)
    claim[BS.KEY] = nil
    bound, tapMacro, downAt = false, nil, nil
end

local function Bind()
    if InCombat() then return end
    local current = Call(GetBindingAction, BS.KEY, true)
    if bound and current == ACTION then return end
    -- (R3's own binding under ours: what a tap replays)
    if current ~= ACTION then tapMacro = BS.TapMacro(current) end
    ClearOverrideBindings(owner)
    SetOverrideBindingClick(owner, true, BS.KEY, BS.BUTTON, "LeftButton")
    claim[BS.KEY] = ACTION
    bound = true
end
Sh.Claim(claim, function() if bound then bound = false; Bind() end end)
BS.IsBound = function() return bound end

-- The prompt beside the bag bar -----------------------------------------------------------------
local holder = CreateFrame("Frame", nil, UIParent)
holder:Hide()
local legend, prompt   -- Blizzard's legend widget, or false

local function Legend()
    if legend ~= nil then return legend or nil end
    legend = false
    local l, prompts, err = PL.New(holder, { { "sort", BS.KEY, BS.Countdown(BS.LABEL) } })
    if l then legend, prompt = l, prompts.sort
    elseif err and ns.Keys and ns.Keys.Trace then pcall(ns.Keys.Trace, "bag sort prompt: " .. tostring(err)) end
    return legend or nil
end

local shownText
local function SetText(text)
    if not prompt or text == shownText then return end
    shownText = text
    PL.SetText(prompt, legend, text)
end

-- (beside Blizzard's bar under that bag: our box's left on their box's right. Their legend
-- frame has no size of its own: its prompt box has)
local function Place(bag)
    local theirs = PL.BagLegend(bag)
    if Call(holder.GetParent, holder) ~= bag then Call(holder.SetParent, holder, bag) end
    legend:ClearAllPoints()
    if theirs and Call(theirs.IsShown, theirs) then
        legend:SetPoint("TOPLEFT", PL.Box(theirs), "TOPRIGHT", 4, 0)
    else
        legend:SetPoint("TOPLEFT", bag, "BOTTOMLEFT", 0, -4)
    end
end

function Prompt()
    local bag = bound and BS.FocusedBag()
    if not bag or not Legend() then holder:Hide(); return end
    Place(bag)
    SetText(BS.Countdown(BS.LABEL, downAt and (GetTime() - downAt) or nil))
    holder:Show()
end

-- The watch: focus, the hold's time -------------------------------------------------------------
function BS.Refresh()
    local want = BS.Enabled() and GamepadUI() and not InCombat() and BS.FocusedBag() ~= nil
    if want then Bind() else Unbind() end
    Prompt()
end

local wait = 0
local watch = CreateFrame("Frame")
watch:Hide()
watch:SetScript("OnUpdate", function(_, elapsed)
    if downAt and not sorted and bound then
        if GetTime() - downAt >= BS.HOLD then
            sorted = true
            BS.Sort()
        end
        Prompt()
        return
    end
    wait = wait - (elapsed or 0)
    if wait > 0 then return end
    wait = 0.1
    BS.Refresh()
end)

local function AnyBagShown()
    for _, frame in ipairs(BagFrames()) do
        if frame and Call(frame.IsShown, frame) then return true end
    end
    return false
end

local function Watch()
    local shown = AnyBagShown()
    watch:SetShown(shown)
    if not shown then BS.Refresh() end
end

local hookedBags = setmetatable({}, { __mode = "k" })
local function HookBags()
    for _, frame in ipairs(BagFrames()) do
        if type(frame) == "table" and frame.HookScript and not hookedBags[frame] then
            hookedBags[frame] = true
            frame:HookScript("OnShow", Watch)
            frame:HookScript("OnHide", Watch)
        end
    end
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_LOGIN", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED", "UPDATE_BINDINGS" }) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event)
    HookBags()
    if event == "PLAYER_REGEN_DISABLED" then
        -- (the last moment before combat locks bindings: R3 back)
        ClearOverrideBindings(owner)
        claim[BS.KEY] = nil
        bound, downAt = false, nil
        holder:Hide()
        return
    end
    -- (another binding took R3 while the bags have focus: ours again, next frame)
    if event == "UPDATE_BINDINGS" and not bound then return end
    if C_Timer and C_Timer.After then C_Timer.After(0, BS.Refresh) else BS.Refresh() end
    Watch()
end)

-- A Controls switch (Profiles.lua): the new profile's switch
if ns.Profiles and ns.Profiles.OnSwitch then
    ns.Profiles.OnSwitch(function(phase, kind)
        if phase == "switched" and ns.Profiles.Touches(kind, "controls") then BS.Refresh() end
    end, 45)
end
