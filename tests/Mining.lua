-- Mining on R2 (Mining.lua): a vein as the soft target binds R2 to Interact; out of combat,
-- alive, on the ground, Mining known, no pole in hand (fishing wins); never mid-press (the
-- shared gate), dropped by the secure driver as a fight starts; the event and the poll.
-- lua5.1 tests/Mining.lua <addon folder>
local root = arg[1] or "."
local failures, checks = 0, 0
local function check(ok, label)
    checks = checks + 1
    if not ok then failures = failures + 1; io.write("FAIL: " .. label .. "\n") end
end
local function eq(a, b, label) check(a == b, label .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")") end

-- NodeSense's pure part (no CreateFrame yet: its sweep stays out)
local ns = { Shared = {} }
assert(loadfile(root .. "/NodeSense.lua"))("GamepadCompanion", ns)
local S = ns.NodeSense

-- Game stubs ---------------------------------------------------------------------
local combat, dead, taxi, poleOn, skill = false, false, false, false, 75
local soft              -- the soft-interact target: { name, object } or nil
local overrides, frames, tickers, drivers = {}, {}, {}, {}
local now = 100
function GetTime() return now end
function InCombatLockdown() return combat end
function issecretvalue() return false end
-- (as the client answered in game, 2026-11-28: false for the soft-interact vein it names)
function UnitExists() return false end
function UnitIsGameObject(u) return u == "softinteract" and soft ~= nil and soft.object == true end
function UnitName(u) return u == "softinteract" and soft and soft.name or nil end
function UnitIsUnit(a, b) return a == b end
function UnitIsDeadOrGhost() return dead end
function UnitOnTaxi() return taxi end
function ClearOverrideBindings(owner) overrides[owner] = {} end
function SetOverrideBinding(owner, _, key, action) overrides[owner] = overrides[owner] or {}; overrides[owner][key] = action end
function wipe(t) for k in pairs(t) do t[k] = nil end return t end
function RegisterStateDriver(frame, state, cond) drivers[#drivers + 1] = { frame = frame, state = state, cond = cond } end
C_Timer = { NewTicker = function(period, fn) tickers[#tickers + 1] = { period = period, fn = fn } end, After = function() end }
UIParent = {}
MimezuFishing = { PoleEquipped = function() return poleOn end }
function CreateFrame(_, name)
    local f = { name = name, attrs = {}, events = {} }
    function f:SetSize() end
    function f:SetPoint() end
    function f:SetAttribute(k, v) self.attrs[k] = v end
    function f:RegisterEvent(e) self.events[e] = true end
    function f:SetScript(what, fn) if what == "OnUpdate" then self.onUpdate = fn else self.handler = fn end end
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false end
    frames[#frames + 1] = f
    if name then _G[name] = f end
    return f
end
-- the pad: R2 held or not
local r2Down = false
C_GamePad = {
    GetActiveDeviceID = function() return 1 end,
    GetDeviceMappedState = function() return { buttons = { false, false, false, false, false, false, false, r2Down } } end,
    ButtonBindingToIndex = function(key) return (key == "PADRTRIGGER" and 7) or (key == "PADLTRIGGER" and 6) or nil end,
}
local function Tick() for _, f in ipairs(frames) do if f.shown and f.onUpdate then f.onUpdate(f, 0.02) end end end
-- NodeSense's skill: stubbed (the real one reads the game's skill lines)
S.MiningSkill = function() return skill end

-- The real Shared.lua: the gate, the pad, Claim
do
    local hook = hooksecurefunc
    hooksecurefunc = hook or function() end
    assert(loadfile(root .. "/Shared.lua"))("GamepadCompanion", ns)
    hooksecurefunc = hook
end
local char = {}
ns.Shared.CharDB = function() return char end
local resent = 0
ns.TriggerStack = { Resend = function() resent = resent + 1 end }
ns.Fishing = { R2Held = function() return r2Down end, GRACE = 0 }

assert(loadfile(root .. "/Mining.lua"))("GamepadCompanion", ns)
local M = ns.Mining

-- The vein: NodeSense's ore list, "Ooze Covered " dropped ----------------------------------
eq(M.Vein("Copper Vein") and M.Vein("Copper Vein").kind, 1, "Copper Vein is an ore")
eq(M.Vein("Ooze Covered Mithril Deposit") and M.Vein("Ooze Covered Mithril Deposit").word, "mithril", "Ooze Covered dropped")
eq(M.Vein("Rich Thorium Vein") and M.Vein("Rich Thorium Vein").skill, 275, "the skill it needs comes along")
eq(M.Vein("Strange Deposit") and M.Vein("Strange Deposit").kind, 0, "a deposit the list doesn't know: still a vein")
eq(M.Vein("Fishing Bobber"), nil, "the bobber isn't")
eq(M.Vein("Peacebloom"), nil, "an herb isn't")
eq(M.Vein(nil), nil, "no name")

-- What R2 runs -----------------------------------------------------------------------------
local vein = M.Vein("Copper Vein")
local fit = { combat = false, dead = false, taxi = false, mining = true }
eq(M.Want(true, vein, false, fit), "mine", "a vein in front: R2 mines")
eq(M.Want(false, vein, false, fit), nil, "switched off: R2 is yours")
eq(M.Want(true, nil, false, fit), nil, "no vein: yours")
eq(M.Want(true, vein, true, fit), nil, "a pole in hand: fishing wins")
eq(M.Want(true, vein, false, { combat = true, mining = true }), nil, "in combat: yours")
eq(M.Want(true, vein, false, { dead = true, mining = true }), nil, "dead: yours")
eq(M.Want(true, vein, false, { taxi = true, mining = true }), nil, "on a taxi: yours")
eq(M.Want(true, vein, false, { mining = false }), nil, "Mining not known: yours")
eq(M.Want(true, M.Vein("Rich Thorium Vein"), false, fit), "mine", "a vein above your skill: bound anyway (the game says why)")

-- The binding ------------------------------------------------------------------------------
local events
for _, f in ipairs(frames) do if f.events.PLAYER_SOFT_INTERACT_CHANGED then events = f end end
check(events ~= nil, "listens for PLAYER_SOFT_INTERACT_CHANGED")
local owner = _G.GamepadCompanionMiningBinds
local function R2() return overrides[owner] and overrides[owner].PADRTRIGGER end
local changes = 0
M.OnChange(function() changes = changes + 1 end)

events.handler(events, "PLAYER_LOGIN")
eq(R2(), nil, "nothing in front: no binding")
eq(#tickers, 1, "a poll besides the event")
eq(tickers[1].period, M.POLL, "twice a second")
check(M.Settings().r2 == true, "on by default")

soft = { name = "Copper Vein", object = true }
events.handler(events, "PLAYER_SOFT_INTERACT_CHANGED")
eq(R2(), "INTERACTTARGET", "a vein the soft target: R2 interacts")
eq(M.Bound(), true, "R2 mines (the vein's prompt shows R2)")
eq(changes, 1, "the change is told")
check(resent >= 1, "the trigger row is sent again (the Pickaxe on R2)")
check(M.IsVein("softinteract"), "the soft target is the vein")

soft = { name = "Lumak", object = false }
events.handler(events, "PLAYER_SOFT_INTERACT_CHANGED")
eq(R2(), nil, "an NPC in front: R2 is yours")
eq(M.Bound(), false, "no longer mines")

-- the poll: the target changed with no event
soft = { name = "Ooze Covered Silver Vein", object = true }
tickers[1].fn()
eq(R2(), "INTERACTTARGET", "the poll finds the vein")
soft = nil
tickers[1].fn()
eq(R2(), nil, "and sees it go")

-- never mid-press: R2 held as the vein comes
r2Down = true
soft = { name = "Tin Vein", object = true }
events.handler(events, "PLAYER_SOFT_INTERACT_CHANGED")
eq(R2(), nil, "R2 held: no change mid-press")
Tick()
eq(R2(), nil, "still held: still waiting")
r2Down = false
ns.Fishing.GRACE = 0.25
Tick()
eq(R2(), nil, "just released: not yet (the game may not have run its release)")
now = now + 0.3
Tick()
eq(R2(), "INTERACTTARGET", "released a quarter second: bound")
ns.Fishing.GRACE = 0
-- the vein mined while R2 is held (its press mines it): unbound once R2 is up
r2Down = true
soft = nil
events.handler(events, "PLAYER_SOFT_INTERACT_CHANGED")
eq(R2(), "INTERACTTARGET", "R2 held through the swing: no change mid-press")
r2Down = false
Tick()
eq(R2(), nil, "R2 released: yours again")

-- a pole in hand: fishing wins; off again: the vein
soft = { name = "Copper Vein", object = true }
poleOn = true
events.handler(events, "PLAYER_EQUIPMENT_CHANGED")
eq(R2(), nil, "a pole in hand: R2 is the line, not the pickaxe")
poleOn = false
events.handler(events, "PLAYER_EQUIPMENT_CHANGED")
eq(R2(), "INTERACTTARGET", "the pole off: the vein again")

-- dead, on a taxi, Mining unknown
dead = true
events.handler(events, "PLAYER_DEAD")
eq(R2(), nil, "dead: yours")
dead = false
events.handler(events, "PLAYER_ALIVE")
eq(R2(), "INTERACTTARGET", "alive: the vein")
taxi = true
tickers[1].fn()
eq(R2(), nil, "on a taxi: yours")
taxi = false
tickers[1].fn()
eq(R2(), "INTERACTTARGET", "landed: the vein")
skill = nil
events.handler(events, "SKILL_LINES_CHANGED")
eq(R2(), nil, "Mining not known: yours")
skill = 1
events.handler(events, "SKILL_LINES_CHANGED")
eq(R2(), "INTERACTTARGET", "Mining learned: the vein (its skill not checked)")

-- the switch
M.Settings().r2 = false
M.Apply()
eq(R2(), nil, "Mining off: R2 is yours")
M.Settings().r2 = true
M.Apply()
eq(R2(), "INTERACTTARGET", "on again")

-- a fight: the secure driver drops the binding at once; after it, the vein again
local d = drivers[#drivers]
check(d and d.frame == owner and d.state == "fight", "the binding on a secure state driver")
eq(d and d.cond, "[combat] on; off", "it follows combat")
local function Driver(newstate)
    local snippet = owner.attrs["_onstate-fight"] or ""
    if newstate == "on" and snippet:find("self:ClearBindings()", 1, true) then ClearOverrideBindings(owner) end
    if snippet:find('self:CallMethod("FightState", newstate)', 1, true) then owner:FightState(newstate) end
end
combat = true
Driver("on")
eq(R2(), nil, "a fight starts: R2 back at once")
soft = nil
events.handler(events, "PLAYER_SOFT_INTERACT_CHANGED")
soft = { name = "Iron Deposit", object = true }
events.handler(events, "PLAYER_SOFT_INTERACT_CHANGED")
eq(R2(), nil, "a vein in the fight: nothing (addon code can't bind in combat)")
combat = false
Driver("off")
events.handler(events, "PLAYER_REGEN_ENABLED")
eq(R2(), "INTERACTTARGET", "after the fight: the vein")

-- Herbs: an herb in front, Herbalism known, R2 picks it (no Pickaxe) --------------------------
eq(M.Herb("Peacebloom") and M.Herb("Peacebloom").kind, 14, "Peacebloom is an herb, its own kind")
eq(M.Herb("Copper Vein"), nil, "a vein isn't an herb")
local hfit = { herbalism = true }
eq(M.WantHerb(true, M.Herb("Peacebloom"), false, hfit), "herb", "an herb in front: R2 picks")
eq(M.WantHerb(false, M.Herb("Peacebloom"), false, hfit), nil, "Herbs off: yours")
eq(M.WantHerb(true, M.Herb("Peacebloom"), true, hfit), nil, "a pole in hand: fishing wins")
eq(M.WantHerb(true, M.Herb("Peacebloom"), false, { herbalism = false }), nil, "Herbalism not known: yours")
eq(M.WantHerb(true, M.Herb("Peacebloom"), false, { herbalism = true, combat = true }), nil, "in combat: yours")
local herbSkill = nil
S.HerbSkill = function() return herbSkill end
check(M.Settings().herbs == true, "Herbs on by default")
soft = { name = "Silverleaf", object = true }
events.handler(events, "PLAYER_SOFT_INTERACT_CHANGED")
eq(R2(), nil, "an herb, Herbalism not known: R2 is yours")
herbSkill = 40
events.handler(events, "SKILL_LINES_CHANGED")
eq(R2(), "INTERACTTARGET", "Herbalism known: R2 picks the herb")
eq(M.Bound(), false, "picking is not mining (no Pickaxe on R2)")
eq(M.Gathering(), true, "but R2 gathers (the herb's prompt shows R2)")
check(M.IsNode("softinteract") and not M.IsVein("softinteract"), "the soft target is a node, not a vein")
M.Settings().herbs = false
tickers[1].fn()
eq(R2(), nil, "Herbs switched off: yours")
M.Settings().herbs = true
tickers[1].fn()
eq(R2(), "INTERACTTARGET", "on again: picks")
soft = { name = "Gold Vein", object = true }
tickers[1].fn()
eq(M.Bound(), true, "a vein again: mining, the Pickaxe")

-- /gpc gather: each check, the node in front named
local why = M.Why()
eq(#why, 4, "/gpc gather: four lines")
check(why[1]:find("Gold Vein", 1, true) and why[1]:find("ore yes", 1, true), "/gpc gather names the vein: " .. why[1])
check(why[4]:find("R2 now: mine", 1, true), "/gpc gather: R2 mines: " .. why[4])

io.write(string.format("%s: mining: %d checks, %d failed\n", failures == 0 and "PASS" or "FAIL", checks, failures))
os.exit(failures == 0 and 0 or 1)
