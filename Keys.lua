-- Button bindings: what L3, R3, Create, Options, PS and Mute run, on each
-- layer, per character.
--
-- A key with no action of ours on any layer: the game's own, untouched.
-- A key whose only action is a Blizzard gamepad function on Base (Focus UI,
-- Radial, Ping wheel): that function bound on the key itself.
-- Any other key: one secure click binding, "CLICK GamepadCompanionKeys:p<n>",
-- written in place on one owner, only when the settings change, out of
-- combat; never when L2 / R2 move. At the press the snippet reads L2 / R2
-- from GetGamePadState and picks that layer's action:
--   k<n>   a macro of ours
--   h<n>   a WoW Helper chord, held while the key is: 1 Focus UI, 2 Radial,
--          3 Ping wheel; 4-9 the key's own game command (Base empty); 10 Talk
--          (no chord: WoW Helper itself records the microphone while it is held)
--   none   nothing
-- A ping (T.HoldsWheel): held WHEEL_HOLD s, WoW Helper holds chord 3 (the game's ping wheel,
-- as Blizzard's own ping key) and the release sends nothing of ours, the wheel's ping instead;
-- a tap: WoW Helper taps the ping's own chord (our click w<n><layer>) at the release. Without
-- WoW Helper the snippet sends it on the release, never a wheel
-- A key's Hold (with WoW Helper): pressed bare, Base waits for the release, a tap, as a ping
-- does; held KEY_HOLD s, WoW Helper holds the Hold's chord as long as the key is (1-3 a
-- gamepad function; 4-9 a Halo ring's own key "CLICK HaloButton:p<id>", or our click x<n>
-- running its macro). The snippet runs nothing on such a press: at the release, if the Hold
-- never fired, WoW Helper taps Base's chord (a gamepad function, the key's own command, or our
-- click y<n> running Base's macro). Not Alt-Ctrl-Shift: WoW Helper lets go of them 30 ms into
-- a chord, only the digit stays down.
-- A key with a gamepad function on L2 / R2 (with WoW Helper): L2 is a trigger, read held only
-- part-way into its pull, so a chord's key can come first. A bare press waits LATE s for a
-- trigger: one down in time runs that layer's chord pick, as if held at the press. Else Base,
-- through WoW Helper's chord: held from LATE s, or tapped at an earlier release; with a Hold,
-- as above.
-- The helper reads the hold cells (HelperLink K.Hold) and holds the chord
-- ALT-CTRL-SHIFT-<n>, bound here once: a gamepad function never goes on a pad
-- key that shares it with other actions.
local _, ns = ...
local T, Sh = ns.TouchModel, ns.Shared
local Keys = {}
ns.Keys = Keys

-- (not L1 / R1: Blizzard's target bars live on them. Saved actions on them drop at load: Normalize)
Keys.KEYS = { "PADLSTICK", "PADRSTICK", "PADSOCIAL", "PADFORWARD", "PADSYSTEM", "PAD5" }
Keys.LOCKED = { PADLSHOULDER = true, PADRSHOULDER = true }
local ALLOWED, CLICK_NAME = {}, {}
-- (click names fixed by the pad's order, so they never shift)
local ORDER = { "PADLSHOULDER", "PADRSHOULDER", "PADLSTICK", "PADRSTICK", "PADSOCIAL", "PADFORWARD", "PADSYSTEM", "PAD5" }
for _, key in ipairs(Keys.KEYS) do ALLOWED[key] = true end
for i, key in ipairs(ORDER) do CLICK_NAME[key] = "p" .. i end
-- (a Hold's own click: x<n>, n the key's place in ORDER)
local function HoldName(key) return "x" .. CLICK_NAME[key]:sub(2) end
-- (and Base's, a macro, on a key with a Hold: y<n>)
local function TapName(key) return "y" .. CLICK_NAME[key]:sub(2) end
-- (and a ping's, on its key and layer: w<n><layer>)
local function PingName(key, layer) return "w" .. CLICK_NAME[key]:sub(2) .. layer end
-- The settings' slots of a key: the layers, then its Hold
Keys.SLOTS = { "base", "lt", "rt", "both", "hold" }
local KEY_OF = {}         -- click name -> pad key
for key, name in pairs(CLICK_NAME) do KEY_OF[name] = key end
Keys.BUTTON = "GamepadCompanionKeys"

-- WoW Helper's chords: Keys.CHORD .. n. 1-3 the gamepad functions, bound once;
-- 4-9 the keys' own game commands, as needed
Keys.CHORD = "ALT-CTRL-SHIFT-"   -- (WoW names chords Alt, Ctrl, Shift in that order)
Keys.HELPER = { TOGGLEUIFOCUS = 1, OPENRADIAL = 2, TOGGLEPINGSYSTEM = 3 }
Keys.GAME_CHORDS = { 4, 5, 6, 7, 8, 9 }

local settings = {}
local bound = {}          -- key -> "click" | a function | nil: what is on it now
local onOwner = { click = {}, native = {} }   -- key -> held there (native: its function)
local basePick = {}       -- key -> its click's Base pick, last Apply
local gameChord = {}      -- 4..9 -> the command bound on that chord
local claimed = {}        -- key -> what it runs, for keys of ours (Sh.Claim)
local used = 0            -- macro attributes set last time
local pending, loaded, helperBound = false, false, false
local holding             -- the click name whose press holds a chord
local holdChord = {}      -- click name -> its Hold's chord n (a late key without a Hold: Base's)
local holdDelay = {}      -- click name -> after how long holdChord is held (KEY_HOLD, or LATE)
local lateKey = {}        -- click name -> true: a bare press waits LATE s for a trigger
local lateAt              -- the waiting bare press's time, while a trigger may still come
local tapChord = {}       -- click name -> Base's chord n, tapped at a tap's release (key with a Hold)
local pingChord = {}      -- a ping's pick (k<n>) -> its w<n><layer> click's chord, tapped at a tap's release
local tapKey, tapPick     -- a key with a Hold, down bare: its click name, Base's chord n
local listeners = {}

--[[ The secure click (pre-body: self, button, down). button is the key's
click name ("p6"); attributes, set out of combat:
  gpc-lt / gpc-rt     the triggers' indexes in GetGamePadState().buttons
  gpc-<p>-<layer>     that key and layer's pick ("k3", "h1"), or "none"
The pick is read at the press and kept for its release, so the action runs on
the half the game's key-down setting says, with the layer of the press.
  gpc-wheel-<id>      true: a ping, run on the release unless the wheel is held
  gpc-hold-<p>        true: the key has a Hold, or waits for a late trigger (with WoW
                      Helper). Pressed bare (gpc-tap-<p>
                      till the release), the snippet runs nothing: PostClick sends the
                      tap's or the Hold's chord
gpc-down / gpc-up: the key of the last press / release, for PostClick. ]]
Keys.SNIPPET = [[
    local pick = "gpc-pick-" .. button
    local tap = "gpc-tap-" .. button
    if not down then
        self:SetAttribute("gpc-up", button)
        local id = self:GetAttribute(pick)
        local tapped = self:GetAttribute(tap)
        self:SetAttribute(pick, nil)
        self:SetAttribute(tap, nil)
        -- (a key with a Hold: the tap or the Hold is WoW Helper's chord, sent from PostClick)
        if tapped then return "none" end
        if id and self:GetAttribute("gpc-wheel-" .. id) then
            -- (a ping on a chord: the tap or the wheel is WoW Helper's, sent from PostClick)
            if self:GetAttribute("gpc-chord-" .. id) then return "none" end
            self:SetAttribute("useOnKeyDown", false)
        else
            self:SetAttribute("useOnKeyDown", nil)
        end
        return id or false
    end
    self:SetAttribute("gpc-down", button)
    local state = GetGamePadState()
    local pad = state and state.buttons
    local lti, rti = self:GetAttribute("gpc-lt"), self:GetAttribute("gpc-rt")
    local lt = pad and lti and pad[lti] and true or false
    local rt = pad and rti and pad[rti] and true or false
    local layer = (lt and rt and "both") or (lt and "lt") or (rt and "rt") or "base"
    local id = self:GetAttribute("gpc-" .. button .. "-" .. layer)
    if id == nil and layer ~= "base" then
        id = self:GetAttribute("gpc-" .. button .. "-base")
    end
    self:SetAttribute("gpc-layer", layer)
    local tapped = layer == "base" and self:GetAttribute("gpc-hold-" .. button) or nil
    self:SetAttribute(tap, tapped)
    if tapped then
        -- (nothing of the snippet's: "none" runs nothing, and PostClick still sees the press)
        self:SetAttribute(pick, nil)
        return "none"
    end
    if id == nil or id == "none" then
        self:SetAttribute(pick, nil)
        return false
    end
    self:SetAttribute(pick, id)
    if self:GetAttribute("gpc-wheel-" .. id) then
        if self:GetAttribute("gpc-chord-" .. id) then return "none" end
        self:SetAttribute("useOnKeyDown", false)
    else
        self:SetAttribute("useOnKeyDown", nil)
    end
    return id
]]

local button = CreateFrame("Button", Keys.BUTTON, UIParent, "SecureActionButtonTemplate,SecureHandlerBaseTemplate")
button:SetSize(1, 1)
button:SetPoint("TOPLEFT", UIParent, "TOPLEFT", -20, 20)
button:RegisterForClicks("AnyDown", "AnyUp")
SecureHandlerWrapScript(button, "OnClick", button, Keys.SNIPPET)
-- A chord pick held: the hold cells say n from the press to that key's release
-- (two keys: the last press wins, its release lets go). While held, the pad
-- itself is read every HOLD_POLL s: a release a window ate lets go too
Keys.HOLD_POLL = 0.05
-- A ping key held this long: the game's ping wheel (Blizzard's own tap / hold split, 0.15 s)
Keys.WHEEL_HOLD = 0.15
Keys.WHEEL_CHORD = 3
-- A key's Hold: held this long
Keys.KEY_HOLD = 0.25
-- A late trigger: L2 / R2 down this soon after a bare press of a key with a gamepad function on
-- a trigger layer still counts as held at the press
Keys.LATE = 0.1
-- a ping key (or a key with a Hold) down, not yet held: its click name, when, the chord it
-- holds then, after how long
local wheelKey, wheelAt, wheelChord, wheelDelay
local heldAt = 0
local watch = CreateFrame("Frame", "GamepadCompanionKeyHold")
local function HelperOn()
    local K = ns.HelperLink
    return K and K.HoldCellsOn and K.HoldCellsOn() or false
end
-- (Talk: WoW Helper says it takes the hold value 10)
local function TalkOn()
    local K = ns.HelperLink
    return K and K.TalkOn and K.TalkOn() or false
end
local function Now() return GetTime and GetTime() or 0 end
local function Release()
    wheelKey, tapKey, tapPick, lateAt = nil, nil, nil, nil
    if not holding then watch:SetScript("OnUpdate", nil); return end
    holding = nil
    watch:SetScript("OnUpdate", nil)
    local K = ns.HelperLink
    if K and K.Hold then K.Hold(0) end
end
Keys.Release = Release
local since = 0
-- A bare press waiting for a late trigger, read each frame: L2 / R2 down in time, that layer's
-- chord pick held as long as the key is (a macro pick can't run from here: Base stays)
local function Late()
    if Now() - lateAt > Keys.LATE then lateAt = nil; return false end
    local pad = Sh.PadButtons()
    local lt, rt = Sh.PadDown(pad, "PADLTRIGGER"), Sh.PadDown(pad, "PADRTRIGGER")
    local layer = (lt and rt and "both") or (lt and "lt") or (rt and "rt")
    local pick = layer and button:GetAttribute("gpc-" .. wheelKey .. "-" .. layer)
    local n = type(pick) == "string" and tonumber(pick:match("^h(%d+)$"))
    if not n then return false end
    holding, heldAt, since = wheelKey, 0, 0
    wheelKey, tapKey, tapPick, lateAt = nil, nil, nil, nil
    local K = ns.HelperLink
    if K and K.Hold then K.Hold(n) end
    return true
end
local function Watch(_, elapsed)
    if wheelKey and lateAt and wheelKey == tapKey and Late() then return end
    since = since + (elapsed or 0)
    if since < Keys.HOLD_POLL then return end
    since = 0
    if wheelKey then
        local key = KEY_OF[wheelKey]
        if Sh.PadDown(Sh.PadButtons(), key) == false then wheelKey = nil
        elseif not wheelChord then
            -- (a late key, Base nothing: the wait over, the release runs nothing)
            if Now() - wheelAt >= wheelDelay then wheelKey = nil end
        elseif Now() - wheelAt >= wheelDelay then
            -- (held: the wheel or the Hold, as long as the key is)
            holding, wheelKey, heldAt = wheelKey, nil, Now()
            local K = ns.HelperLink
            if K and K.Hold then K.Hold(wheelChord) end
        end
        if not wheelKey and not holding then watch:SetScript("OnUpdate", nil) end
        return
    end
    if holding and Sh.PadDown(Sh.PadButtons(), KEY_OF[holding]) == false then Release() end
end
local function Wait(name, chord, delay)
    wheelKey, wheelAt, wheelChord, wheelDelay, since = name, Now(), chord, delay, 0
    watch:SetScript("OnUpdate", Watch)
end
button:HookScript("PostClick", function(self, _, down)
    if down then
        local name = self:GetAttribute("gpc-down")
        local pick = name and self:GetAttribute("gpc-pick-" .. name)
        local n = type(pick) == "string" and tonumber(pick:match("^h(%d+)$"))
        if name and self:GetAttribute("gpc-tap-" .. name) then
            -- (a Hold: its chord once held KEY_HOLD s; else Base's chord tapped at the release)
            -- (a late key: a trigger awaited LATE s first; without a Hold, Base held from then)
            if holding or wheelKey then Release() end
            tapKey, tapPick = name, tapChord[name]
            if holdChord[name] then Wait(name, holdChord[name], holdDelay[name] or Keys.KEY_HOLD)
            elseif lateKey[name] then Wait(name, nil, Keys.LATE) end
            lateAt = lateKey[name] and Now() or nil
        elseif pick and self:GetAttribute("gpc-wheel-" .. pick) and pingChord[pick] then
            -- (a ping: the wheel once held WHEEL_HOLD s, else its own chord tapped at the
            -- release; a chord another key holds let go)
            if holding or wheelKey then Release() end
            tapKey, tapPick = name, pingChord[pick]
            Wait(name, Keys.WHEEL_CHORD, Keys.WHEEL_HOLD)
        elseif n then
            holding, since = name, 0
            watch:SetScript("OnUpdate", Watch)
            local K = ns.HelperLink
            if K and K.Hold then K.Hold(n) end
        end
    elseif tapKey and self:GetAttribute("gpc-up") == tapKey then
        -- (held: the Hold's chord or the wheel let go with the key. Else a tap: Base's chord or
        -- the ping's, a tap of it)
        local n, held = tapPick, holding
        Release()
        local K = ns.HelperLink
        if not held and n and K and K.Hold then K.Hold(n); K.Hold(0) end
    elseif wheelKey and self:GetAttribute("gpc-up") == wheelKey then
        Release()
    elseif holding and self:GetAttribute("gpc-up") == holding then
        -- (the wheel let go at once if the helper can't have pressed it yet: the tap's ping ran)
        local K = ns.HelperLink
        if K and K.Hold and Now() - heldAt < 0.05 and holding then holding = nil; watch:SetScript("OnUpdate", nil); K.Hold(0, true); return end
        Release()
    end
end)

local clickOwner = CreateFrame("Frame", "GamepadCompanionKeyBinds")
local nativeOwner = CreateFrame("Frame", "GamepadCompanionKeyNative")
local helperOwner = CreateFrame("Frame", "GamepadCompanionHelperChords")
local gameOwner = CreateFrame("Frame", "GamepadCompanionGameChords")

-- The helper's chords 1-3, once (out of combat)
function Keys.BindHelperChords()
    if helperBound or (InCombatLockdown and InCombatLockdown()) then return helperBound end
    for fn, n in pairs(Keys.HELPER) do SetOverrideBinding(helperOwner, true, Keys.CHORD .. n, fn) end
    helperBound = true
    return true
end

-- A button's index in GetGamePadState().buttons (1-based)
local function PadIndex(binding)
    local index = C_GamePad and C_GamePad.ButtonBindingToIndex and C_GamePad.ButtonBindingToIndex(binding)
    return index and index + 1 or nil
end

-- key -> layer -> action, valid entries only
function Keys.Normalize(raw)
    local out = {}
    if type(raw) ~= "table" then return out end
    for key, layers in pairs(raw) do
        if ALLOWED[key] and type(layers) == "table" then
            for _, layer in ipairs(Keys.SLOTS) do
                local action = layers[layer]
                if Keys.Takes(layer, action) then
                    out[key] = out[key] or {}
                    out[key][layer] = action
                end
            end
        end
    end
    return out
end

function Keys.Allowed(key) return ALLOWED[key] == true end
-- Can this slot take action (a Hold: not Talk, itself a hold of WoW Helper's)
function Keys.Takes(layer, action)
    if not T.ValidAction(action) then return false end
    return not (layer == "hold" and T.HoldOf(action))
end
function Keys.Get(key, layer) return settings[key] and settings[key][layer] or nil end
function Keys.IsPending() return pending end
function Keys.OnChange(callback) listeners[#listeners + 1] = callback end

-- A pad key Halo holds for a ring (R3: hold R2 for its chord ring): Halo hands a press on a
-- trigger layer it has no ring for (L2 + R2) to us, as this macro. Plain actions only: no
-- gamepad function, Talk, ping wheel or Halo ring (those need our own click or WoW Helper)
function Keys.LayerMacro(key, layer)
    if not ALLOWED[key] or layer == "base" or layer == "hold" then return nil end
    local action = Keys.Get(key, layer)
    if not action or T.BindingOf(action) or T.HoldOf(action) or T.HoldsWheel(action)
        or action:match("^halo:") then return nil end
    return T.MacroText(action, Sh.lookup)
end
if type(GamepadCompanionAPI) == "table" then
    GamepadCompanionAPI.PadLayerMacro = function(key, layer) return Keys.LayerMacro(key, layer) end
end
-- (Halo builds its rings with them again when ours change)
Keys.OnChange(function()
    local halo = _G.Halo
    if type(halo) == "table" and type(halo.RequestCompile) == "function" then halo.RequestCompile() end
end)
local function Notify() for _, callback in ipairs(listeners) do pcall(callback) end end

-- A bare pad key a Halo ring of this character opens on (R3: Supplies), with nothing of ours
-- Halo can't run itself (no Base, no Hold, every trigger layer a plain macro it passes on):
-- the key is Halo's alone. Bound by us too, the newer binding won: our Base is the game's
-- command, so R3 pinged instead of opening the ring (warrior's L2 + R2 + R3, 0.99.0 class layer)
function Keys.HaloHolds(key)
    if not ALLOWED[key] or Keys.Get(key, "base") or Keys.Get(key, "hold") then return false end
    local ringHere = false
    for _, ring in ipairs(Sh.HaloRings()) do
        if ring.padKey == key then ringHere = true; break end
    end
    if not ringHere then return false end
    for _, layer in ipairs(Sh.LAYERS) do
        if layer ~= "base" and layer ~= "hold" and Keys.Get(key, layer) and not Keys.LayerMacro(key, layer) then
            return false
        end
    end
    return true
end
-- Which keys Halo holds now ("" none): Apply again when it changes (rings edited, character)
function Keys.HaloSignature()
    local list = {}
    for _, ring in ipairs(Sh.HaloRings()) do
        if type(ring.padKey) == "string" and ALLOWED[ring.padKey] then list[#list + 1] = ring.padKey end
    end
    table.sort(list)
    return table.concat(list, ",")
end

local function HasLayer(key)
    for _, layer in ipairs(Keys.SLOTS) do
        if layer ~= "base" and Keys.Get(key, layer) then return true end
    end
    return false
end

-- How a key is bound: "click" (our secure button, every layer), "binding",
-- function (only a Blizzard function, on Base), or nil (the game's)
function Keys.Mode(key)
    local base = Keys.Get(key, "base")
    local layers = HasLayer(key)
    if not base and not layers then return nil end
    local binding = T.BindingOf(base)
    if binding and not layers then return "binding", binding end
    return "click"
end

-- Does the key's action on a layer run; and a note, a few words, when not
-- (no action: a note only when Base's game command needs WoW Helper)
function Keys.Runs(key, layer)
    local action = Keys.Get(key, layer)
    if not action then
        if layer == "base" and bound[key] == "click" and (basePick[key] or ""):find("^h") and not HelperOn() then
            return false, "needs WoW Helper"
        end
        return false
    end
    if layer == "hold" then
        if not HelperOn() then return false, "needs WoW Helper" end
        local name = CLICK_NAME[key]
        if not holdChord[name] or holdDelay[name] ~= Keys.KEY_HOLD then return false, "not available" end
        return true
    end
    if T.BindingOf(action) and bound[key] == "click" and not HelperOn() then return false, "needs WoW Helper" end
    if T.HoldOf(action) and not TalkOn() then return false, "needs WoW Helper" end
    return true
end

local function ClickCommand(key) return "CLICK " .. Keys.BUTTON .. ":" .. CLICK_NAME[key] end

-- What the game runs on key without us ("" none): its own keybinding, never an
-- override (a window's or ours); a gamepad function reads back empty, found by
-- its keys; else Blizzard's core set's default
local FUNCTIONS = { "TOGGLEUIFOCUS", "OPENRADIAL", "TOGGLEPINGSYSTEM", "TOGGLEGAMEMENU" }
local CORE = { PADFORWARD = "TOGGLEGAMEMENU", PADLSTICK = "TOGGLEAUTORUN", PADRSTICK = "TOGGLEPINGSYSTEM" }
local function GameCommand(key)
    local now = GetBindingAction and GetBindingAction(key) or ""
    if now == "" and GetBindingKey then
        for _, fn in ipairs(FUNCTIONS) do
            for _, k in ipairs({ GetBindingKey(fn) }) do if k == key then now = fn end end
            if now ~= "" then break end
        end
    end
    if now == "" then now = CORE[key] or "" end
    if now:find("^CLICK " .. Keys.BUTTON .. ":") then now = "" end
    return now
end

-- Chords 4-9 for these commands: a chord keeps its command while needed; one
-- no longer needed is written over in place
local function AssignChords(needed)
    local keep = {}
    for _, c in ipairs(needed) do keep[c] = true end
    for _, c in ipairs(needed) do
        local have
        for _, n in ipairs(Keys.GAME_CHORDS) do if gameChord[n] == c then have = n end end
        if not have then
            for _, n in ipairs(Keys.GAME_CHORDS) do
                if not gameChord[n] or not keep[gameChord[n]] then have = n; break end
            end
            if have then
                gameChord[have] = c
                SetOverrideBinding(gameOwner, true, Keys.CHORD .. have, c)
            end
        end
    end
end
-- A command's chord pick ("h2", "h5"), or nil
local function ChordPick(command)
    if not command or command == "" then return nil end
    if Keys.HELPER[command] then return "h" .. Keys.HELPER[command] end
    for _, n in ipairs(Keys.GAME_CHORDS) do if gameChord[n] == command then return "h" .. n end end
end
-- A command's chord n, or nil
local function ChordOf(command) return tonumber((ChordPick(command) or ""):match("^h(%d+)$")) end

-- One owner's binding on key: in place when it holds one (newest on the key)
local function Write(kind, key, command)
    if kind == "click" then
        SetOverrideBindingClick(clickOwner, true, key, Keys.BUTTON, CLICK_NAME[key])
        onOwner.click[key] = true
    else
        SetOverrideBinding(nativeOwner, true, key, command)
        onOwner.native[key] = command
    end
end
-- key to run want ("click", a function, nil). A record that carried a function
-- is never let go (the game would hand the function to the next binding of the
-- key, anyone's): a click goes on a newer record above it, and a key given back
-- stays our click (Apply: its game command through a chord) till /reload
local function Put(key, want)
    if want == bound[key] then return end
    if want == "click" then
        Write("click", key)
    elseif want then
        Write("native", key, want)
    elseif onOwner.click[key] then
        SetOverrideBinding(clickOwner, true, key, nil)
        onOwner.click[key] = nil
    end
    bound[key] = want
end

-- Does a bare press of key wait for a late trigger: a gamepad function on L2 / R2 / both
-- (never with a ping on Base: its own tap / hold split)
local function LateKey(key)
    if T.HoldsWheel(Keys.Get(key, "base")) then return nil end
    for _, layer in ipairs(Sh.LAYERS) do
        if layer ~= "base" and T.BindingOf(Keys.Get(key, layer)) then return true end
    end
    return nil
end

-- Every key's attributes and binding, from the settings (out of combat)
function Keys.Apply()
    if InCombatLockdown and InCombatLockdown() then pending = true; return false end
    pending = false
    Keys.BindHelperChords()
    button:SetAttribute("gpc-lt", PadIndex("PADLTRIGGER"))
    button:SetAttribute("gpc-rt", PadIndex("PADRTRIGGER"))
    local want, game, needed, listed = {}, {}, {}, {}
    for _, key in ipairs(Keys.KEYS) do
        game[key] = GameCommand(key)
        local mode, fn = Keys.Mode(key)
        -- (given back after a function: our click still, Base the game's command)
        if not mode and onOwner.native[key] then mode = "click" end
        want[key] = mode == "click" and "click" or fn
        -- (a key Halo holds: left to Halo, which runs our trigger layers on it)
        if want[key] == "click" and Keys.HaloHolds(key) then want[key] = nil; mode = nil end
        -- (Base empty on a click: the game's own command through a chord)
        local c = game[key]
        if mode == "click" and not Keys.Get(key, "base") and c ~= "" and not Keys.HELPER[c] and not listed[c] then
            listed[c] = true
            needed[#needed + 1] = c
        end
    end
    -- (each Hold not a gamepad function: its command on a chord 4-9; its key's Base, a macro,
    -- too: our y<n> click, tapped at the release. Without WoW Helper: no Hold at all)
    local holdCommand, tapCommand, pingCommand = {}, {}, {}
    local helper = HelperOn()
    for _, key in ipairs(Keys.KEYS) do
        -- (each ping, held its wheel: its macro on our w<n><layer> click, on a chord 4-9 tapped
        -- at the release. Not on Base under a Hold: that is the Hold's tap)
        for _, layer in ipairs(Sh.LAYERS) do
            local action = helper and want[key] == "click" and Keys.Get(key, layer)
            if action and T.HoldsWheel(action) and T.MacroText(action, Sh.lookup)
                and not (layer == "base" and Keys.Get(key, "hold")) then
                local c = "CLICK " .. Keys.BUTTON .. ":" .. PingName(key, layer)
                pingCommand[key .. layer] = c
                needed[#needed + 1] = c
            end
        end
    end
    local late = {}
    for _, key in ipairs(Keys.KEYS) do
        late[key] = helper and want[key] == "click" and LateKey(key) or nil
        local action = helper and want[key] == "click" and Keys.Get(key, "hold")
        local base = (action or late[key]) and Keys.Get(key, "base")
        if base and not T.BindingOf(base) and not T.HoldOf(base) and T.MacroText(base, Sh.lookup) then
            local c = "CLICK " .. Keys.BUTTON .. ":" .. TapName(key)
            tapCommand[key] = c
            needed[#needed + 1] = c
        end
        if action and not T.BindingOf(action) then
            local ring = action:match("^halo:(%d+)$")
            local c
            if ring then
                if Sh.lookup and Sh.lookup.haloRing and Sh.lookup.haloRing(ring) then c = "CLICK HaloButton:p" .. ring end
            elseif T.MacroText(action, Sh.lookup) then
                c = "CLICK " .. Keys.BUTTON .. ":" .. HoldName(key)
            end
            holdCommand[key] = c
            if c and not listed[c] then
                listed[c] = true
                needed[#needed + 1] = c
            end
        end
    end
    AssignChords(needed)
    local n, pingMacro = 0, {}
    for _, key in ipairs(Keys.KEYS) do
        local name = CLICK_NAME[key]
        for _, layer in ipairs(Sh.LAYERS) do
            local id
            local action = Keys.Get(key, layer)
            if want[key] == "click" then
                local binding, hold = T.BindingOf(action), T.HoldOf(action)
                if binding then
                    id = ChordPick(binding) or "none"
                elseif hold then
                    id = "h" .. hold
                elseif action then
                    local macro = T.MacroText(action, Sh.lookup)
                    if macro then
                        n = n + 1
                        id = "k" .. n
                        button:SetAttribute("*type-" .. id, "macro")
                        button:SetAttribute("*macrotext-" .. id, macro)
                        button:SetAttribute("gpc-wheel-" .. id, T.HoldsWheel(action) or nil)
                        local chord = pingCommand[key .. layer] and ChordOf(pingCommand[key .. layer])
                        pingChord[id] = chord
                        button:SetAttribute("gpc-chord-" .. id, chord and true or nil)
                        pingMacro[PingName(key, layer)] = chord and macro or nil
                    else
                        id = "none"  -- (nothing to run in this client)
                    end
                elseif layer == "base" then
                    id = ChordPick(game[key]) or "none"
                elseif not Keys.Mode(key) then
                    id = "none"
                end
            end
            if layer == "base" then basePick[key] = id end
            button:SetAttribute("gpc-" .. name .. "-" .. layer, id)
        end
        -- The Hold: its chord, and our x<n> click's macro when it runs one; Base's chord for a
        -- tap (a macro: our y<n> click's)
        local action, x, y = Keys.Get(key, "hold"), HoldName(key), TapName(key)
        local chord, macro, tap, tapMacro
        if helper and want[key] == "click" and action then
            local binding = T.BindingOf(action)
            if binding then chord = Keys.HELPER[binding]
            elseif holdCommand[key] then chord = ChordOf(holdCommand[key]) end
            if chord and holdCommand[key] == "CLICK " .. Keys.BUTTON .. ":" .. x then macro = T.MacroText(action, Sh.lookup) end
        end
        if chord or late[key] then
            if tapCommand[key] then
                tap = ChordOf(tapCommand[key])
                tapMacro = tap and T.MacroText(Keys.Get(key, "base"), Sh.lookup)
            else
                tap = tonumber((basePick[key] or ""):match(chord and "^h(%d)$" or "^h(%d+)$"))
            end
        end
        -- (a late key without a Hold: Base itself held once the wait is over. Base with no chord
        -- to run through (all 4-9 taken): no wait, Base at the press as before)
        if late[key] and not chord and not tap and Keys.Get(key, "base") then late[key] = nil end
        local delay = chord and Keys.KEY_HOLD or Keys.LATE
        if not chord and late[key] then chord = tap end
        holdChord[name], tapChord[name], holdDelay[name] = chord, tap, delay
        lateKey[name] = late[key]
        button:SetAttribute("gpc-hold-" .. name, (chord or late[key]) and true or nil)
        for click, text in pairs({ [x] = macro or false, [y] = tapMacro or false }) do
            button:SetAttribute("*type-" .. click, text and "macro" or nil)
            button:SetAttribute("*macrotext-" .. click, text or nil)
            button:SetAttribute("gpc-" .. click .. "-base", text and click or nil)
        end
    end
    for i = n + 1, used do
        button:SetAttribute("*type-k" .. i, nil)
        button:SetAttribute("*macrotext-k" .. i, nil)
        button:SetAttribute("gpc-wheel-k" .. i, nil)
        button:SetAttribute("gpc-chord-k" .. i, nil)
        pingChord["k" .. i] = nil
    end
    -- (the pings' own clicks, each key and layer: its macro, or nothing)
    for _, key in ipairs(Keys.KEYS) do
        for _, layer in ipairs(Sh.LAYERS) do
            local w = PingName(key, layer)
            local text = pingMacro[w]
            button:SetAttribute("*type-" .. w, text and "macro" or nil)
            button:SetAttribute("*macrotext-" .. w, text)
            button:SetAttribute("gpc-" .. w .. "-base", text and w or nil)
        end
    end
    used = n
    wipe(claimed)
    for _, key in ipairs(Keys.KEYS) do
        Put(key, want[key])
        if want[key] then claimed[key] = want[key] == "click" and ClickCommand(key) or want[key] end
    end
    return true
end

-- action nil or "none" clears
function Keys.Set(key, layer, action)
    if not ALLOWED[key] then return false end
    if action == "none" then action = nil end
    if action ~= nil and not Keys.Takes(layer, action) then return false end
    settings[key] = settings[key] or {}
    settings[key][layer] = action
    if next(settings[key]) == nil then settings[key] = nil end
    Keys.Apply()
    Notify()
    return true
end

-- (a key of ours covered by Blizzard's binding (its core set again after a
-- window, a window's footer): ours written again in place, back on top)
Sh.Claim(claimed, function()
    if InCombatLockdown and InCombatLockdown() then pending = true; return end
    for key, command in pairs(claimed) do
        local actual = GetBindingAction(key, true) or ""
        -- (a Blizzard function reads back empty: only another command over it is a cover)
        if actual ~= command and (bound[key] == "click" or actual ~= "") then
            Write(bound[key] == "click" and "click" or "native", key, bound[key])
        end
    end
end)

-- A trace kept in the saved settings (read after a /reload), a list per
-- topic (PadRescue's "errors"), 200 lines each
local function Trace(line, list)
    if type(GamepadCompanionTraceDB) ~= "table" then GamepadCompanionTraceDB = {} end
    list = list or "errors"
    local t = GamepadCompanionTraceDB[list]
    if type(t) ~= "table" then t = {}; GamepadCompanionTraceDB[list] = t end
    t[#t + 1] = ("%.2f %s"):format(GetTime and GetTime() or 0, line)
    while #t > 200 do table.remove(t, 1) end
end
function Keys.Trace(line, list) return Trace(line, list) end

-- The game's own pad hand-back blocked. A window closing runs Blizzard's chain (!BugGrabber's
-- stacks, 2026-11-24, 12 addons blamed): HideUIPanel -> FrameControlsManager:FrameHidden ->
-- CheckForInputBinding -> DeactivateBindingGroup -> InputBindingManager:RemoveSet ->
-- CheckCoreBindingActive -> MainActionBarFrame:UpdateActionBarFocusedState ->
-- UpdateInteractIcons -> SetPreferredGamepadInteractTarget (protected). With another addon's
-- taint on the closing (the window's OnHide reading a field that addon wrote: Auctionator's
-- on the Auction House's own frames, the AH closing on an Auctionator tab), the game refuses
-- that one call and the rest of the listener runs tainted: it rewrites the HUD buttons'
-- ApplyExtraButtonStylesForState closures (ActionBarStyles.lua) and the manager's
-- currentCoreBindingActive / activeBindings. Cross and the jump button are plain OnClick
-- handlers that read that closure first (ApplyPressedStyle), so RunBinding("JUMP") and
-- InteractUnit are refused from then on; spells keep working (secure attributes). Every later
-- hand-back reads the tainted manager fields before writing, so it stays so until /reload.
-- Nothing here can undo it; it is said at once, with the addon the game blames, and the trace
-- keeps the stack and which slots are tainted (issecurevariable: reads, no writes of ours).
Keys.PAD_HANDBACK = { SetPreferredGamepadInteractTarget = true, ["SetPreferredGamepadInteractTarget()"] = true }
-- "name=addon" for each tainted slot among the hand-back's, then how many are clean. into
-- (optional): each tainted slot put there, label -> addon, an active binding by its own key
-- ("binding PADLTRIGGER"): PadRescue's first-taint catcher compares two of them
function Keys.PadSlots(into)
    if type(issecurevariable) ~= "function" then return "no issecurevariable" end
    local tainted, clean = {}, 0
    local function Add(label, t, key)
        if type(t) ~= "table" then return end
        local ok, who = issecurevariable(t, key)
        if ok then clean = clean + 1 else
            tainted[#tainted + 1] = ("%s=%s"):format(label, tostring(who or "?"))
            if into then into[label] = tostring(who or "?") end
        end
    end
    local manager = GamepadSharedUtility and GamepadSharedUtility.InputBindingManager
    if type(manager) == "table" then
        Add("core-active", manager, "currentCoreBindingActive")
        Add("assume-core", manager, "assumeCoreBindingsUsable")
        local stack = manager.bindingSetStack
        if type(stack) == "table" then
            for i = 1, #stack do
                local set = stack[i]
                Add(("stack%d(%s)"):format(i, type(set) == "table" and tostring(set.name) or "?"), stack, i)
            end
        end
        local active = manager.activeBindings
        if type(active) == "table" then
            local n, first = 0, nil
            for key in pairs(active) do
                local ok, who = issecurevariable(active, key)
                if not ok then
                    n = n + 1; first = first or ("%s=%s"):format(tostring(key), tostring(who or "?"))
                    if into then into["binding " .. tostring(key)] = tostring(who or "?") end
                else clean = clean + 1 end
            end
            if n > 0 then tainted[#tainted + 1] = ("active-bindings:%d(%s)"):format(n, first) end
        end
    end
    local focus = GamepadMode and GamepadMode.FrameControlsManager
    if type(focus) == "table" then
        Add("ui-focused", focus, "isUIFocused")
        Add("catcher", focus, "fallThroughCatcherActive")
        Add("focused-frame", focus, "focusedFrame")
        local shown = focus.shownFrames
        if type(shown) == "table" then for i = 1, #shown do Add("shown" .. i, shown, i) end end
    end
    local root = _G.GamepadMainActionBarFrame
    local top = root and type(root.PageUnit) == "table" and type(root.PageUnit.actionBars) == "table" and root.PageUnit.actionBars.topBar
    if type(top) == "table" then
        Add("top.style", top, "appliedStyle")
        Add("top.scaled", top, "actionBarScaledUp")
        for name, index in pairs({ interact = 1, back = 3, jump = 4 }) do
            local button = type(top.Right) == "table" and top.Right["ActionButton" .. index]
            Add(name .. ".closure", button, "ApplyExtraButtonStylesForState")
            Add(name .. ".mouse", button, "clickedUsingMouse")
        end
    end
    local ah = _G.AuctionHouseFrame
    if type(ah) == "table" then
        Add("ah.displayMode", ah, "displayMode")
        for _, key in ipairs({ "ItemSellFrame", "CommoditiesSellFrame" }) do
            local f = ah[key]
            Add(key .. ".itemLocation", f, "itemLocation")
            Add(key .. ".pendingPost", f, "pendingPost")
            Add(key .. ".listKey", f, "listDisplayedItemKey")
            Add(key .. ".prevKey", f, "previousItemKey")
        end
    end
    return (#tainted > 0 and ("tainted " .. table.concat(tainted, " ")) or "none tainted") .. ("; %d clean"):format(clean)
end
-- The stuck pad found by its own mark, no event needed: Cross's style closure tainted. The
-- addon whose taint it carries, or nil while the pad is fine.
function Keys.PadStuckBy()
    if type(issecurevariable) ~= "function" then return nil end
    local root = _G.GamepadMainActionBarFrame
    local bars = root and type(root.PageUnit) == "table" and root.PageUnit.actionBars
    local button = type(bars) == "table" and type(bars.topBar) == "table" and type(bars.topBar.Right) == "table"
        and bars.topBar.Right.ActionButton1
    if type(button) ~= "table" then return nil end
    local ok, who = issecurevariable(button, "ApplyExtraButtonStylesForState")
    if ok then return nil end
    return tostring(who or "?")
end
local stuckSaid, blockedTraced, blockedLines = {}, 0, 0
local function SayStuck(addon)
    -- (self-heal: PadRescue takes over Jump, Interact and Back with taint-immune bindings)
    local healed = ns.PadRescue and ns.PadRescue.Stuck and ns.PadRescue.Stuck(addon)
    if stuckSaid[addon] then return end
    stuckSaid[addon] = true
    if UIErrorsFrame and UIErrorsFrame.AddMessage then
        local msg = healed
            and ("Pad self-healed (%s taint)"):format(tostring(addon))
            or ("Pad stuck by %s · /reload if needed"):format(tostring(addon))
        UIErrorsFrame:AddMessage(msg, 1, 0.82, 0, 1, 5)
    end
end
function Keys.PadHealth()
    local who = Keys.PadStuckBy()
    if not who or stuckSaid[who] then return who end
    Trace(("STUCK by %s: Cross's style closure tainted (jump, Interact refused until /reload)"):format(who), "errors")
    Trace("SLOTS " .. Keys.PadSlots(), "errors")
    SayStuck(who)
    return who
end
function Keys.Blocked(addon, fn)
    if not (fn and Keys.PAD_HANDBACK[fn]) then return end
    -- (the first few of a session: a stuck pad sends one at each window, five a second, and they
    -- pushed the TAINT FIRST / STACK lines out of the 200, TraceDB 2026-12-02)
    blockedLines = blockedLines + 1
    if blockedLines <= 10 then
        Trace(("BLOCKED %s by %s: the pad's hand-back stopped (jump, Interact)%s"):format(tostring(fn), tostring(addon),
            blockedLines == 10 and "; the last written this session" or ""), "errors")
    end
    -- (the event comes inside the refused call: the stack is the closing's, Blizzard's frames
    -- and the addon's; the first three of a session, the rest would say the same)
    if blockedTraced < 3 then
        blockedTraced = blockedTraced + 1
        local stack = type(debugstack) == "function" and debugstack(2, 30, 30) or "?"
        Trace("STACK " .. (stack:gsub("Interface/AddOns/", ""):gsub("\n", " | ")), "errors")
        Trace("SLOTS " .. Keys.PadSlots(), "errors")
        -- (the listener writes its tainted closures after the refused call: read them next frame)
        if C_Timer and C_Timer.After then C_Timer.After(0, function() Trace("SLOTS+1 " .. Keys.PadSlots(), "errors") end) end
    end
    SayStuck(tostring(addon))
end

-- The character's keys (at load; a Controls switch, Profiles.lua: the new profile's)
function Keys.Load()
    local char = Sh.CharDB()
    settings = Keys.Normalize(char.keys)
    char.keys = settings
    loaded = true
end
if ns.Profiles and ns.Profiles.OnSwitch then
    ns.Profiles.OnSwitch(function(phase, kind)
        if phase ~= "switched" or not ns.Profiles.Touches(kind, "controls") then return end
        Keys.Load()
        Keys.Apply()
        Notify()
    end, 40)
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "ADDON_LOADED", "PLAYER_LOGIN", "PLAYER_ENTERING_WORLD", "PLAYER_REGEN_ENABLED",
    "UPDATE_MACROS", "SPELLS_CHANGED", "GAME_PAD_ACTIVE_CHANGED", "GAME_PAD_CONNECTED",
    "ADDON_ACTION_FORBIDDEN", "ADDON_ACTION_BLOCKED" }) do
    pcall(events.RegisterEvent, events, event)
end
events:SetScript("OnEvent", function(_, event, arg, msg)
    if event == "ADDON_LOADED" then
        if arg ~= "GamepadCompanion" then return end
        Keys.Load()
        return
    end
    if not loaded then return end
    if event == "ADDON_ACTION_FORBIDDEN" or event == "ADDON_ACTION_BLOCKED" then
        Keys.Blocked(arg, msg)
        return
    end
    if event == "GAME_PAD_ACTIVE_CHANGED" or event == "GAME_PAD_CONNECTED" then
        -- (another pad: the triggers' indexes again; the bindings stay)
        if Sh.ForgetPadIndexes then Sh.ForgetPadIndexes() end
        Release()
        if InCombatLockdown and InCombatLockdown() then pending = true; return end
        button:SetAttribute("gpc-lt", PadIndex("PADLTRIGGER"))
        button:SetAttribute("gpc-rt", PadIndex("PADRTRIGGER"))
        return
    end
    -- (the stuck pad found by its mark every few seconds, out of combat: said once per addon)
    if event == "PLAYER_LOGIN" and C_Timer and C_Timer.NewTicker then
        C_Timer.NewTicker(5, function() if not (InCombatLockdown and InCombatLockdown()) then pcall(Keys.PadHealth) end end)
    end
    -- (Halo's ring keys change: the keys it holds bound again, ours given back or let go)
    if event == "PLAYER_LOGIN" and type(_G.Halo) == "table" and type(_G.Halo.On) == "function" then
        local seen = Keys.HaloSignature()
        pcall(_G.Halo.On, "compiled", function()
            local now = Keys.HaloSignature()
            if now == seen then return end
            seen = now
            Keys.Apply()
        end)
    end
    if event == "PLAYER_ENTERING_WORLD" then Release() end
    if event == "PLAYER_REGEN_ENABLED" then
        Keys.BindHelperChords()
        if not pending then return end
    end
    Keys.Apply()
end)
