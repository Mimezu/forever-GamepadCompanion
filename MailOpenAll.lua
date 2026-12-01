-- The mailbox's Open All in gamepad mode. Blizzard hides the Open All button
-- in gamepad mode (InboxMixin:InitializeGamepad) and the pad's □ calls the
-- hidden button's OnClick: the first item is taken and a 0.15 s timer set, but
-- the stepper is the button's OnUpdate, which a hidden frame never runs. So it
-- stops after one item, stuck "opening".
--
-- This drives their own stepper while the button is hidden: their OnUpdate,
-- with their pacing, skips (COD, GM mail, failed items) and stop at full bags.
-- It stands down when the button is shown (their OnUpdate runs: nothing
-- doubles) or when nothing is opening. It waits out combat, stops when the
-- mailbox closes, and says why when the bags are full.
local _, ns = ...
local M = {}
ns.MailOpenAll = M

M.FULL = "Bags full"

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b = pcall(fn, ...)
    if ok then return a, b end
end

local function InCombat() return InCombatLockdown and InCombatLockdown() end

local function Button() return _G.OpenAllMail end

local function FreeSlots()
    return C_Container and tonumber((Call(C_Container.CalculateTotalNumberOfFreeBagSlots))) or 1
end

-- True while Blizzard's Open All is opening on a hidden button (ours to drive)
function M.Stalled()
    local b = Button()
    if type(b) ~= "table" or b.timeUntilNextRetrieval == nil then return false end
    return not Call(b.IsVisible, b)
end

local driving = false
function M.IsDriving() return driving end

-- One frame of their stepper; returns true when it ran
function M.Step(dt)
    local b = Button()
    if not M.Stalled() then
        if driving then
            driving = false
            -- (their stepper stops quietly at full bags: a few words why)
            if FreeSlots() == 0 and UIErrorsFrame then
                Call(UIErrorsFrame.AddMessage, UIErrorsFrame, M.FULL, 1, 0.1, 0.1)
            end
        end
        return false
    end
    if InCombat() then return false end   -- (waits: resumes after combat)
    driving = true
    Call(b:GetScript("OnUpdate"), b, dt)
    return true
end

-- The mailbox closed: their OnHide never fires on a hidden button
function M.Stop()
    local b = Button()
    if M.Stalled() then Call(b.StopOpening, b) end
    driving = false
end

local driver = CreateFrame("Frame")
driver:Hide()
driver:SetScript("OnUpdate", function(_, dt) M.Step(dt) end)

-- Without gamepad mode (the pad bars on: PadBars), Open All is a plain button
-- and □ is the bars' Interact. While the inbox shows the button, □ clicks it:
-- a priority binding of ours on Blizzard's own button (their click; nothing of
-- theirs called from here). Out of combat; given back when it hides.
M.KEY = _G.GAMEPAD_FACE_LEFT or "PAD3"
M.ACTION = "CLICK OpenAllMail:LeftButton"

local owner = CreateFrame("Frame")
local claim = {}   -- key -> our action while bound (Shared keeps it on top)
local bound = false
function M.IsBound() return bound end

-- □ wanted on Open All now: the pad bars on, the button in view, no fight
function M.Want()
    local b = Button()
    if type(b) ~= "table" or InCombat() then return false end
    local bars = ns.PadBars
    if not (bars and Call(bars.Active)) then return false end
    return Call(b.IsVisible, b) and true or false
end

-- (force: bound again even when it looks bound: Blizzard took the key)
function M.Bind(force)
    if InCombat() then return false end
    local want = M.Want()
    if want == bound and not force then return true end
    ClearOverrideBindings(owner)
    claim[M.KEY] = nil
    bound = false
    if want then
        SetOverrideBindingClick(owner, true, M.KEY, "OpenAllMail", "LeftButton")
        claim[M.KEY] = M.ACTION
        bound = true
    end
    return true
end
if ns.Shared and ns.Shared.Claim then ns.Shared.Claim(claim, function() M.Bind(true) end) end

local hooked = false
local function Hook()
    local b = Button()
    if hooked or not (type(b) == "table" and b.HookScript) then return end
    hooked = true
    b:HookScript("OnShow", function() M.Bind() end)
    b:HookScript("OnHide", function() M.Bind() end)
end

local function Soon(fn)
    if C_Timer and C_Timer.After then C_Timer.After(0, fn) else fn() end
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "MAIL_SHOW", "MAIL_CLOSED", "PLAYER_REGEN_DISABLED", "PLAYER_REGEN_ENABLED" }) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_REGEN_DISABLED" then
        -- (the last moment before combat locks bindings: □ back to the bars)
        if bound then ClearOverrideBindings(owner) end
        claim[M.KEY] = nil
        bound = false
        return
    end
    if event == "PLAYER_REGEN_ENABLED" then M.Bind(); return end
    if event == "MAIL_SHOW" then
        driver:Show()
        Hook()
        -- (the mail window shows after the event: a frame later)
        Soon(function() M.Bind() end)
    else
        M.Stop()
        driver:Hide()
        M.Bind()
    end
end)
