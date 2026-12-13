-- Mining: a vein in front of you turns R2 into the pickaxe. R2 mines it (Interact, on the soft
-- target) the way Square does; the vein gone, R2 is yours again. An override binding on R2 alone
-- (Fishing.lua's way): it changes out of combat, and never while R2 is held (read from the pad,
-- the shared Sh.BindGate), and a secure state driver drops it the moment a fight starts.
--
-- The vein: the game's soft-interact target (what Square would interact with), a game object
-- whose name is one of NodeSense's ores ("Ooze Covered " dropped; a vein or deposit the list
-- doesn't know counts too). Read when PLAYER_SOFT_INTERACT_CHANGED fires (the client lists it:
-- Blizzard_APIDocumentationGenerated, payload the old and new GUIDs) and twice a second besides,
-- so a client that never fires it still works. R2 mines only out of combat, alive, on the
-- ground, with Mining known; a vein above your skill is bound anyway (the game says why).
-- A pole in hand: fishing wins, R2 is the line (Fishing.lua).
--
-- Herbs the same way (2026-11-29): an herb in front (NodeSense's S.HERBS), Herbalism known, the
-- Herbs switch on: R2 picks it (Interact). Only mining's R2 is the Pickaxe (M.Bound); picking
-- is M.Gathering.
--
-- Felt: WoW Helper reads R2's pick on the trigger row (TriggerStack.lua sends the Pickaxe shape,
-- 22, while R2 mines) and plays a kick (23) on R2 at each strike of a mining cast it times
-- (src/mining.rs). The vein's prompt over it shows R2 (BobberPrompt.lua).
local _, ns = ...
local Sh = ns.Shared
local M = {}
ns.Mining = M

M.KEY = "PADRTRIGGER"
M.OWNER = "GamepadCompanionMiningBinds"
-- The soft target read this often besides the event (s)
M.POLL = 0.5

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if ok then return a, b, c, d end
end
local function Now() return GetTime and GetTime() or 0 end
local function InCombat() return InCombatLockdown and InCombatLockdown() end
local function Secret(v) return issecretvalue ~= nil and issecretvalue(v) or false end

function M.Settings()
    local char = Sh.CharDB()
    if type(char.mining) ~= "table" then char.mining = {} end
    local s = char.mining
    if s.r2 == nil then s.r2 = true end
    if s.herbs == nil then s.herbs = true end
    return s
end

---------------------------------------------------------------------------
-- What is in front (pure parts tested in tests/Mining.lua)
---------------------------------------------------------------------------
-- The vein a game object's name is: NodeSense's ore ({ kind, skill, word, name }; kind 0 a
-- vein or deposit the list doesn't know), or nil
function M.Vein(name)
    local S = ns.NodeSense
    if not (S and S.Kind) or type(name) ~= "string" or Secret(name) then return nil end
    return S.Kind(name, 1)
end

-- What R2 runs: "mine" or nil (yours). enabled: the Mining switch; vein: M.Vein's; poleOn: a
-- fishing pole in hand (fishing wins); fit = { combat, dead, taxi, mining = the skill known }
function M.Want(enabled, vein, poleOn, fit)
    if not (enabled and vein) or poleOn then return nil end
    fit = fit or {}
    if fit.combat or fit.dead or fit.taxi or fit.mining == false then return nil end
    return "mine"
end

-- The herb a game object's name is: NodeSense's herb ({ kind, skill, word, name }), or nil
function M.Herb(name)
    local S = ns.NodeSense
    if not (S and S.Kind) or type(name) ~= "string" or Secret(name) then return nil end
    return S.Kind(name, 2)
end

-- What R2 runs with an herb in front: "herb" or nil. The same rules as a vein's (fit.herbalism:
-- the skill known)
function M.WantHerb(enabled, herb, poleOn, fit)
    if not (enabled and herb) or poleOn then return nil end
    fit = fit or {}
    if fit.combat or fit.dead or fit.taxi or fit.herbalism == false then return nil end
    return "herb"
end

-- Is `unit` the soft-interact target, a game object, a vein
function M.IsVein(unit)
    if not unit then return false end
    if not Call(UnitIsUnit, unit, "softinteract") then return false end
    if not Call(UnitIsGameObject, unit) then return false end
    return M.Vein(Call(UnitName, unit)) ~= nil
end

-- Is `unit` the soft-interact target, a game object, a vein or an herb (BobberPrompt: R2's prompt)
function M.IsNode(unit)
    if M.IsVein(unit) then return true end
    if not unit or not Call(UnitIsUnit, unit, "softinteract") then return false end
    if not Call(UnitIsGameObject, unit) then return false end
    return M.Herb(Call(UnitName, unit)) ~= nil
end

-- The herb in front now (the soft-interact target), or nil
function M.FrontHerb()
    if not Call(UnitIsGameObject, "softinteract") then return nil end
    return M.Herb(Call(UnitName, "softinteract"))
end

-- The vein in front now (the soft-interact target), or nil. (No UnitExists: in game it says
-- false for the soft-interact vein whose name and game-object-ness it gives, 2026-11-28.)
function M.Front()
    if not Call(UnitIsGameObject, "softinteract") then return nil end
    return M.Vein(Call(UnitName, "softinteract"))
end

-- You, now: what keeps R2 yours even with a vein in front
function M.Fit()
    local S = ns.NodeSense
    return {
        combat = InCombat() and true or false,
        dead = Call(UnitIsDeadOrGhost, "player") and true or false,
        taxi = Call(UnitOnTaxi, "player") and true or false,
        mining = (S and S.MiningSkill and S.MiningSkill()) ~= nil,
        herbalism = (S and S.HerbSkill and S.HerbSkill()) ~= nil,
    }
end

local function PoleOn()
    local lib = _G.MimezuFishing
    return lib ~= nil and lib.PoleEquipped ~= nil and Call(lib.PoleEquipped) == true
end

---------------------------------------------------------------------------
-- R2: Interact while a vein is in front
---------------------------------------------------------------------------
-- The binding lives on a secure frame whose state driver follows combat: the fight starting
-- drops it at once (addon code can't; a driver can). Everything else out of combat (M.Apply).
local owner = CreateFrame("Frame", M.OWNER, UIParent, "SecureHandlerStateTemplate")
owner:SetAttribute("_onstate-fight", [[ if newstate == "on" then self:ClearBindings() end self:CallMethod("FightState", newstate) ]])
M.FIGHT_CONDITION = "[combat] on; off"

local bound = {}            -- M.KEY -> what it runs now (Sh.Claim keeps it on top)
local current = nil         -- "mine", "herb" or nil
local listeners = {}
local loggedIn = false

-- R2 mines now (bound to Interact: a vein in front)
function M.Bound() return current == "mine" end
-- R2 mines or picks now (bound to Interact: a vein or an herb in front)
function M.Gathering() return current ~= nil end
-- Called whenever what R2 runs changes (BobberPrompt.lua: the vein's prompt)
function M.OnChange(fn) listeners[#listeners + 1] = fn end
-- (the trigger row: R2's pick is the Pickaxe while R2 mines, TriggerStack.Send)
M.OnChange(function()
    local TS = ns.TriggerStack
    if TS and TS.Resend then TS.Resend() end
end)

local function Held()
    local F = ns.Fishing
    if F and F.R2Held then return F.R2Held() end
    return Sh.PadDown(Sh.PadButtons(), M.KEY)
end
-- (the same grace as fishing's triggers: the pad reads a release a moment before the game runs it)
local function Grace()
    local F = ns.Fishing
    return F and F.GRACE or 0.25
end
local gate = Sh.BindGate(Held, Grace, Now, function() M.Apply() end)

function M.Apply()
    if gate.Fighting() then return false end
    local s, poleOn, fit = M.Settings(), PoleOn(), M.Fit()
    local want = M.Want(s.r2, M.Front(), poleOn, fit) or M.WantHerb(s.herbs, M.FrontHerb(), poleOn, fit)
    -- (nothing to change: the binding stays as it is, R2 held or not)
    if want == current then gate.Idle(); return true end
    -- (never mid-press: R2 held, the change waits till it has been up GRACE)
    if not gate.Open() then return false end
    current = want
    ClearOverrideBindings(owner)
    wipe(bound)
    if want then
        SetOverrideBinding(owner, true, M.KEY, "INTERACTTARGET")
        bound[M.KEY] = "INTERACTTARGET"
    end
    for _, fn in ipairs(listeners) do pcall(fn) end
    return true
end

-- (the state driver moved: in a fight it dropped the binding itself; this keeps the books
-- right and decides again after the fight)
function owner:FightState()
    if not loggedIn then return end
    current = nil
    wipe(bound)
    gate.Soon()
end
if RegisterStateDriver then RegisterStateDriver(owner, "fight", M.FIGHT_CONDITION) end

Sh.Claim(bound, function()
    if InCombat() then gate.pending = true; return end
    current = nil     -- (rebind what it should be)
    M.Apply()
end)

-- /gpc gather: R2 at the node in front, each check (why R2 picks or doesn't)
function M.Why()
    local s, fit = M.Settings(), M.Fit()
    local obj = Call(UnitIsGameObject, "softinteract")
    local name = Call(UnitName, "softinteract")
    local shown = name == nil and "none" or Secret(name) and "secret" or tostring(name)
    local vein, herb = M.Front(), M.FrontHerb()
    local action = GetBindingAction and Call(GetBindingAction, M.KEY, true) or "?"
    local function yes(v) return v and "yes" or "no" end
    return {
        ("in front: %s (object %s) · ore %s · herb %s"):format(shown, yes(obj), yes(vein), yes(herb)),
        ("Mining %s · Herbalism %s · switches: Mining %s, Herbs %s"):format(
            tostring((ns.NodeSense and ns.NodeSense.MiningSkill and ns.NodeSense.MiningSkill()) or "no"),
            tostring((ns.NodeSense and ns.NodeSense.HerbSkill and ns.NodeSense.HerbSkill()) or "no"), yes(s.r2), yes(s.herbs)),
        ("combat %s · dead %s · taxi %s · pole %s"):format(yes(fit.combat), yes(fit.dead), yes(fit.taxi), yes(PoleOn())),
        ("R2 now: %s · bound to %s"):format(tostring(current or "yours"), action == "" and "nothing" or tostring(action)),
        ("object icons (R2's prompt): %s"):format(
            (C_CVar and C_CVar.GetCVarBool and Call(C_CVar.GetCVarBool, "SoftTargetIconGameObject")) and "on" or "off"),
    }
end

---------------------------------------------------------------------------
-- Events: the soft target, and what else changes the answer
---------------------------------------------------------------------------
local events = CreateFrame("Frame")
for _, ev in ipairs({ "PLAYER_LOGIN", "PLAYER_REGEN_ENABLED", "PLAYER_SOFT_INTERACT_CHANGED", "PLAYER_EQUIPMENT_CHANGED",
    "SKILL_LINES_CHANGED", "PLAYER_DEAD", "PLAYER_ALIVE", "PLAYER_UNGHOST" }) do
    pcall(events.RegisterEvent, events, ev)
end
events:SetScript("OnEvent", function(_, event)
    if event == "PLAYER_LOGIN" then
        loggedIn = true
        M.Apply()
        -- (the poll: a client without the event, a taxi, a vein that despawns under the target)
        if C_Timer and C_Timer.NewTicker then C_Timer.NewTicker(M.POLL, function() M.Apply() end) end
    elseif event == "PLAYER_REGEN_ENABLED" then
        gate.Resume()
    elseif loggedIn then
        gate.Soon()
    end
end)

-- A Controls switch (Profiles.lua): R2 as the new profile says
if ns.Profiles and ns.Profiles.OnSwitch then
    ns.Profiles.OnSwitch(function(phase, kind)
        if phase == "switched" and ns.Profiles.Touches(kind, "controls") then M.Apply() end
    end, 45)
end

return M
