-- The Controller page: the whole DualSense as line art, every gamepad bar
-- slot on its button for the layer and page shown, the other buttons with
-- what they run, and the touchpad's zones. One editor in the side card sets
-- any of them: Choose (the picker), drop, clear. Holding L2 / R2 shows that
-- layer; pressed buttons light up. Opened by /gpc pad and the options
-- window's Controller button.
local _, ns = ...
local C, S, T, Sh = ns.ControllerModel, ns.OptionsSkin, ns.TouchModel, ns.Shared
local API = GamepadCompanionAPI

local BODY_W, BODY_H = ns.Shell.W, ns.Shell.H
local TOP = 0                                   -- (the layer and page tabs sit in the page header)
local AREA_W = 798                              -- the pad's card, left of the editing card
local CARD_X, CARD_W = AREA_W + 16, 286
local MARGIN, STATUS_H = 16, 26                 -- the pad's margin in its card; the status line at its foot
local K = (AREA_W - 2 * MARGIN) / C.ART_W       -- art scale: the card's width, less its margins
local ART_W, ART_H = C.ART_W * K, C.ART_H * K   -- 766 x 509
-- (the pad centred in what's left above the status line)
local ART_X = math.floor((AREA_W - ART_W) / 2)
local ART_Y = math.floor((BODY_H - STATUS_H - ART_H) / 2)
local W = CARD_W - 24                           -- the card's content width

local window, body      -- the page frame (Window.lua's Controller page)
local ui = { layers = {}, pages = {}, slots = {}, buttons = {}, zones = {}, rows = {} }
local selectedLayer, selectedPage, heldLayer = "base", 1, nil
local selected = { kind = "slot", slot = 1 }    -- or { kind = "button", id = ... }
local tpZone, tpSlot = "r1c1", "click"          -- the touchpad zone (or swipe) and slot edited
local holdKey                                   -- the pad key whose Hold row is picked
local Refresh

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d = pcall(fn, ...)
    if ok then return a, b, c, d end
end

local function Layer() return heldLayer or selectedLayer end
-- The slot the card edits: the layer, or a pad key's Hold
local function EditLayer()
    if holdKey and not heldLayer and selected.kind == "button" and selected.id == holdKey then return "hold" end
    return Layer()
end
local function PickRow(l)
    if l == "hold" then holdKey = selected.id else holdKey = nil; selectedLayer = l end
end
local function InCombat() return InCombatLockdown and InCombatLockdown() end
local function TouchSettings() return ns.Touch and ns.Touch.Settings and ns.Touch.Settings() end
local function Look(action) if ns.Touch then return ns.Touch.ActionLook(action) end end

-- Game state ---------------------------------------------------------------------

local function ActivePage()
    local root = _G.GamepadMainActionBarFrame
    local unit = root and root.PageUnit
    local page = unit and Call(unit.GetCurrentPage, unit)
    if type(page) == "number" and page >= 1 and page <= C.PAGES then return page end
    return nil
end

-- Stance bars: in a stance, form or stealth the game's stance bar takes one
-- bar's place (GamepadStanceBarOverride), from its own storage group. That
-- row then edits the picked stance's slots; "No stance", the normal bar.
-- (group i is [bonusbar:i]: the class's forms in that order; a name seen in
-- the form, SpreadOverview's, wins)
local STANCE_SPELLS = {
    WARRIOR = { { 2457 }, { 71 }, { 2458 } },
    ROGUE = { { 1784 } },
    DRUID = { { 768 }, { 768, stealth = true }, { 5487 }, { 24858 } },
}
local stancePick        -- nil: the stance she's in; false: No stance; else a group's first slot
local stanceCache       -- this refresh's { page, layer, groups, active } or false

local function Readable(v)
    local M = ns.Model
    return not (M and M.Readable) or M.Readable(v)
end

local function StanceName(group, spells)
    local name = ns.FormBarName and ns.FormBarName(group.first)
    if type(name) ~= "string" or name == "" then
        local known = spells and spells[group.index]
        local spell = known and (Call(C_Spell and C_Spell.GetSpellName, known[1]) or Call(GetSpellInfo, known[1]))
        if type(spell) == "string" and Readable(spell) and spell ~= "" then
            name = spell .. (known.stealth and " (stealth)" or "")
        end
    end
    if type(name) ~= "string" or name == "" then return "Form bar " .. group.index end
    -- (a rogue's Stealth, seen stealthed: once)
    return (name:gsub("^(.-Stealth) %(stealth%)$", "%1"))
end

-- The stance bar's row and this character's groups, or false
local function Stance()
    if stanceCache ~= nil then return stanceCache end
    stanceCache = false
    local page, layer = C.StanceBar()
    if not page or not ns.DiscoverFormStorage then return false end
    local active
    if not (C_ActionBar and Call(C_ActionBar.HasBonusActionBar) == false) then
        active = C_GamepadUI and Call(C_GamepadUI.GetFirstGamepadActionBarStorageSlotIndexForActiveStance)
        if type(active) ~= "number" or not Readable(active) then active = nil end
    end
    local _, class = Call(UnitClass, "player")
    local spells = Readable(class) and STANCE_SPELLS[class] or nil
    local groups = {}
    for _, group in ipairs(ns.DiscoverFormStorage()) do
        local named = ns.FormBarName and ns.FormBarName(group.first)
        -- (the class's own groups, one seen in the form, the one she's in)
        if (spells and spells[group.index]) or named or group.first == active then
            groups[#groups + 1] = { first = group.first, index = group.index, name = StanceName(group, spells) }
        end
    end
    if #groups == 0 then return false end
    stanceCache = { page = page, layer = layer, groups = groups, active = active }
    return stanceCache
end

-- The picked group ({ first, name }), or nil: the normal bar
local function StanceGroup()
    local st = Stance()
    if not st then return nil end
    local want = stancePick
    if want == nil then want = st.active end
    if not want then return nil end
    for _, group in ipairs(st.groups) do if group.first == want then return group end end
    return nil
end

-- The stance bar's group for a row on the page shown, or nil
local function StanceFirst(layer)
    local st = Stance()
    if not (st and st.page == selectedPage and st.layer == layer) then return nil end
    local group = StanceGroup()
    return group and group.first
end

local function Storage(layer, slot)
    local first = StanceFirst(layer)
    if first then return C.StanceSlot(first, layer, slot) end
    local util = _G.GamepadActionBarBindingUtil
    local id = C.PageUnitSlot(layer, slot)
    if util and id and type(util.GetGamepadStorageSlotIndexFromPageAndPageUnitSlotID) == "function" then
        return Call(util.GetGamepadStorageSlotIndexFromPageAndPageUnitSlotID, selectedPage, id)
    end
    return C.StorageSlot(selectedPage, layer, slot, C.Constants())
end

local KINDS = { spell = "Spell", item = "Item", macro = "Macro", flyout = "Flyout", companion = "Mount",
    summonmount = "Mount", summonpet = "Pet", equipmentset = "Equipment set" }
-- (Companion's own actions' kinds: not the game's slot kinds above)
local ACTION_KINDS = { spell = "Spell", item = "Item", macro = "Macro", window = "Window", halo = "Halo ring",
    text = "Typed macro", quick = "Quick use", pet = "Pet", bind = "Gamepad" }

-- name, texture, kind label for a storage slot (nil when empty)
local function ActionOf(storage)
    if not storage then return nil end
    local kind, id = Call(GetActionInfo, storage)
    if not kind then return nil end
    local texture = Call(C_ActionBar and C_ActionBar.GetActionTexture or GetActionTexture, storage)
    local name
    if kind == "spell" then
        name = Call(C_Spell and C_Spell.GetSpellName, id) or Call(GetSpellInfo, id)
    elseif kind == "item" then
        name = Call(C_Item and C_Item.GetItemNameByID, id) or Call(GetItemInfo, id)
    elseif kind == "macro" then
        name = Call(GetActionText, storage) or Call(GetMacroInfo, id)
    end
    name = name or Call(GetActionText, storage) or KINDS[kind] or kind
    return name, texture, KINDS[kind] or kind
end

-- What the game binds to a key on a layer (not Companion's), as a name
local commandKeys
local function GameBinding(key, layer)
    local bindKey = Sh.LayerPrefix(layer) .. key
    local action = Call(GetBindingAction, bindKey, true)
    if type(action) == "string" and action ~= "" and not action:find(ns.Keys.BUTTON, 1, true) then
        return C.CommandName(action)
    end
    if layer ~= "base" then return nil end
    -- (under our click: the key's own binding)
    local own = Call(GetBindingAction, key)
    if type(own) == "string" and own ~= "" and not own:find(ns.Keys.BUTTON, 1, true) then return C.CommandName(own) end
    if not commandKeys then
        commandKeys = {}
        for _, command in ipairs(C.LOOKUP_COMMANDS) do
            local k1, k2 = Call(GetBindingKey, command)
            if k1 then commandKeys[k1] = commandKeys[k1] or command end
            if k2 then commandKeys[k2] = commandKeys[k2] or command end
        end
    end
    if commandKeys[key] then return C.CommandName(commandKeys[key]) end
    -- (Blizzard's core set: cleared while a window has the gamepad's focus)
    return C.BLIZZARD[key]
end

-- (the pad's own state, Shared.lua: what the key watcher and the secure clicks read)
local PadState = Sh.PadButtons
local function Down(buttons, key) return Sh.PadDown(buttons, key) == true end

-- Targets ------------------------------------------------------------------------
-- What the card edits: a bar slot, a button, or a touchpad zone. Each gives,
-- per layer, { name, icon, atlas, kind, own } and sets / clears an action.

local notice   -- (a few words for the status line: "Macros full")

-- A spell, item or macro goes on the slot as it is; any other action as the
-- macro Companion makes for it (SlotMacros.lua)
local function PlaceOnSlot(storage, action)
    if not storage or not (ns.GamepadSlotEditable and ns.GamepadSlotEditable(storage)) then return end
    local kind, value = action:match("^(%a+):(.+)$")
    Call(ClearCursor)
    local spell = kind == "spell" and tonumber(value)
    -- (a spell picked goes on at its top rank, which follows; SpellRanks.lua)
    if spell and ns.SpellRanks then spell = ns.SpellRanks.Higher(spell) or spell end
    if spell then Call(C_Spell and C_Spell.PickupSpell or PickupSpell, spell)
    elseif kind == "item" then Call(C_Item and C_Item.PickupItem or PickupItem, tonumber(value))
    elseif kind == "macro" then Call(PickupMacro, value)
    else
        local name, why = ns.SlotMacros.Ensure(action)
        if not name then notice = why; return end
        Call(PickupMacro, name)
    end
    if not (GetCursorInfo and GetCursorInfo()) then return end
    ns.GamepadSlotDrop({ slot = storage })
    Call(ClearCursor)   -- (the action it replaced)
    ns.SlotMacros.SweepSoon()
end

local function TpSlot(zone)
    local s = TouchSettings()
    local dual = s and s.mode == "chord" and s.input == "dual"
    return (dual and not T.GESTURE_LABELS[zone]) and tpSlot or "click"
end

-- A touchpad zone's action on a layer: own, or Base's (inherited)
local function ZoneAction(zone, layer, slot)
    local s = TouchSettings()
    local set = slot == "touch" and s.touchActions or s.actions[s.mode]
    local own = set[layer] and set[layer][zone]
    if own == "none" then own = nil end
    local action = own
    if not action and layer ~= "base" and set.base then action = set.base[zone] end
    if action == "none" then action = nil end
    return action, own ~= nil
end

local function FromAction(action, own, inherited)
    if not action then return nil end
    local name, icon, atlas = Look(action)
    local kind = action:match("^(%a+):")
    return { name = name, icon = icon, atlas = atlas, kind = (ACTION_KINDS[kind] or kind) .. (inherited and " · Base" or ""),
        own = own, inherited = inherited, action = action }
end

local function Target()
    local layer = Layer()
    if selected.kind == "slot" then
        local info = C.SLOTS[selected.slot]
        return {
            kind = "slot", glyph = info.glyph,
            title = C.Combo(layer, info.glyph, 18) .. "   " .. (layer == "base" and "" or (C.LAYER_LABELS[layer] .. " + ")) .. info.name,
            entry = function(l)
                local fixed = C.Fixed(l, selected.slot)
                if fixed then return { name = fixed.name, icon = fixed.atlas or fixed.icon, atlas = fixed.atlas ~= nil, kind = "Blizzard", fixed = true } end
                local storage = Storage(l, selected.slot)
                local action = storage and ns.SlotMacros.SlotAction(storage)
                if action then return FromAction(action, true) end
                local name, texture, kind = ActionOf(storage)
                if not name then return nil end
                local what, id = Call(GetActionInfo, storage)
                return { name = name, icon = texture, kind = kind, own = true,
                    action = (what == "spell" or what == "item" or what == "macro") and (what .. ":" .. tostring(id)) or nil }
            end,
            set = function(l, action) PlaceOnSlot(Storage(l, selected.slot), action) end,
            clear = function(l)
                local storage = Storage(l, selected.slot)
                if storage and ns.GamepadSlotEditable(storage) and not (GetCursorInfo and GetCursorInfo()) then
                    Call(PickupAction, storage)
                    Call(ClearCursor)
                    ns.SlotMacros.SweepSoon()
                end
            end,
            drop = function(l, swap) local storage = Storage(l, selected.slot); if storage then ns.GamepadSlotDrop({ slot = storage }, swap) end end,
            editable = function(l) return not InCombat() and Storage(l, selected.slot) ~= nil end,
        }
    end
    local info = C.BUTTON_BY_ID[selected.id]
    if info.role == "touchpad" then
        local zone = tpZone
        return {
            kind = "zone",
            entry = function(l)
                local action, own = ZoneAction(zone, l, TpSlot(zone))
                return FromAction(action, own, action ~= nil and not own)
            end,
            set = function(l, action) ns.Touch.SetZone(l, zone, action, TpSlot(zone)) end,
            clear = function(l) ns.Touch.SetZone(l, zone, "none", TpSlot(zone)) end,
            drop = function(l)
                local action = ns.Touch.TakeCursor()
                if action then ns.Touch.SetZone(l, zone, action, TpSlot(zone)) end
            end,
            editable = function() return true end,
        }
    end
    if info.role == "binding" then
        local key = info.key
        local hold = EditLayer() == "hold"
        return {
            kind = "key", glyph = info.glyph, locked = not ns.Keys.Allowed(key),
            title = hold and (C.Glyph(info.glyph, 18) .. "   Hold " .. info.name)
                or (C.Combo(layer, info.glyph, 18) .. "   " .. (layer == "base" and "" or (C.LAYER_LABELS[layer] .. " + ")) .. info.name),
            entry = function(l)
                local action = ns.Keys.Get(key, l)
                if action then
                    local entry = FromAction(action, true)
                    -- (where it runs, in a few words; one that can't: dim)
                    local runs, note = ns.Keys.Runs(key, l)
                    if note then entry.kind = entry.kind .. " · " .. note end
                    if not runs then entry.dim = true end
                    return entry
                end
                local game = l ~= "hold" and GameBinding(key, l)
                if not game then return nil end
                -- (the game's command through WoW Helper: a note without it)
                local _, note = ns.Keys.Runs(key, l)
                return { name = game, icon = "Gamepad_" .. info.glyph .. "_64", atlas = true,
                    kind = "Blizzard" .. (note and (" · " .. note) or ""), dim = note ~= nil or nil }
            end,
            set = function(l, action) ns.Keys.Set(key, l, action) end,
            clear = function(l) ns.Keys.Set(key, l, nil) end,
            drop = function(l)
                local action = ns.Touch.TakeCursor()
                if action then ns.Keys.Set(key, l, action) end
            end,
            -- (L1 / R1: Blizzard's target bars, locked)
            editable = function() return ns.Keys.Allowed(key) end,
        }
    end
    return nil
end

-- Widgets ------------------------------------------------------------------------

local function Glow(frame, round)
    local t = frame:CreateTexture(nil, "OVERLAY", nil, 2)
    t:SetPoint("TOPLEFT", -3, 3)
    t:SetPoint("BOTTOMRIGHT", 3, -3)
    t:SetColorTexture(1, 0.78, 0.3, 0.35)
    if t.SetBlendMode then t:SetBlendMode("ADD") end
    if round and frame.CreateMaskTexture then
        local mask = frame:CreateMaskTexture()
        mask:SetAllPoints(t)
        mask:SetAtlas("CircleMask")
        t:AddMaskTexture(mask)
    end
    t:Hide()
    return t
end

local function SetIcon(texture, icon, atlas)
    if not icon then texture:Hide(); return end
    if atlas then texture:SetAtlas(icon) else texture:SetTexture(icon) end
    texture:Show()
end

local function Select(kind, value)
    if kind == "slot" then selected = { kind = "slot", slot = value } else selected = { kind = "button", id = value } end
    Refresh()
end

local function HasCursor() return GetCursorInfo and GetCursorInfo() ~= nil end

-- Drop what the cursor holds on the selected target, on the layer shown
-- (swap: a drag from another slot ends here, the replaced action goes there)
local function DropOnTarget(swap)
    local target = Target()
    if not (target and HasCursor() and target.editable(EditLayer())) then return false end
    target.drop(EditLayer(), swap)
    Refresh()
    return true
end

local function SlotButton(info)
    local square = info.shape == "square"
    local size = (square and C.SQUARE or C.CIRCLE) * K
    local b = CreateFrame("Button", nil, ui.art)
    b:SetSize(size, size)
    b:SetPoint("CENTER", ui.art, "TOPLEFT", C.ToFrame(info.x, info.y, K))
    b:SetFrameLevel((ui.art:GetFrameLevel() or 0) + 4)
    local shape = square and "square" or "circle"
    b.shadow = b:CreateTexture(nil, "BACKGROUND", nil, -2)
    b.shadow:SetPoint("TOPLEFT", -4, 4)
    b.shadow:SetPoint("BOTTOMRIGHT", 4, -4)
    b.shadow:SetAtlas("gamepad-actionbar-" .. shape .. "slot-dropshadow")
    b.background = b:CreateTexture(nil, "BACKGROUND")
    b.background:SetAllPoints()
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetPoint("TOPLEFT", 3, -3)
    b.icon:SetPoint("BOTTOMRIGHT", -3, 3)
    if b.CreateMaskTexture then
        b.mask = b:CreateMaskTexture()
        b.mask:SetAllPoints(b.icon)
        b.mask:SetAtlas(square and "SquareMask" or "CircleMask")
        b.icon:AddMaskTexture(b.mask)
    end
    b.rim = b:CreateTexture(nil, "OVERLAY")
    b.rim:SetAllPoints()
    b.rim:SetAtlas("gamepad-actionbar-" .. shape .. "slot-border-normal")
    b.selection = b:CreateTexture(nil, "OVERLAY", nil, 1)
    b.selection:SetPoint("TOPLEFT", -2, 2)
    b.selection:SetPoint("BOTTOMRIGHT", 2, -2)
    b.selection:SetAtlas("gamepad-actionbar-" .. shape .. "slot-border-hover")
    b.selection:SetVertexColor(1, 0.82, 0.2)
    b.selection:Hide()
    b.pressed = Glow(b, not square)
    -- (the button's glyph, small, on the slot's outer corner)
    b.glyph = b:CreateTexture(nil, "OVERLAY", nil, 3)
    b.glyph:SetSize(18, 18)
    b.glyph:SetAtlas("Gamepad_" .. info.glyph .. "_32")
    b.glyph:SetPoint("CENTER", b, "BOTTOMRIGHT", -5, 5)
    local hover = b:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetAtlas("gamepad-actionbar-" .. shape .. "slot-border-hover")
    b.info = info
    b:RegisterForDrag("LeftButton")
    b:RegisterForClicks("LeftButtonUp")
    local function PickAndDrop(swap)
        selected = { kind = "slot", slot = info.slot }
        if not DropOnTarget(swap) then Refresh() end
    end
    b:SetScript("OnClick", function() PickAndDrop() end)
    b:SetScript("OnReceiveDrag", function() PickAndDrop(true) end)
    b:SetScript("OnDragStart", function(self)
        if self.storage and ns.GamepadSlotEditable and ns.GamepadSlotEditable(self.storage) and not HasCursor() then
            Call(PickupAction, self.storage)
            if HasCursor() and ns.GamepadSlotDragFrom then ns.GamepadSlotDragFrom(self.storage) end
            Refresh()
        end
    end)
    b:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        if self.fixed then
            GameTooltip:SetText(self.fixed.name, 1, 0.82, 0)
        elseif self.storage and Call(GetActionInfo, self.storage) then
            GameTooltip:SetAction(self.storage)
        else
            GameTooltip:SetText(C.LAYER_LABELS[Layer()] .. " · " .. info.name, 1, 0.82, 0)
            GameTooltip:AddLine("Empty", 0.62, 0.62, 0.62)
        end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    return b
end

local ROUND = { l3 = true, r3 = true, ps = true }
-- Where a button's label sits on the art: x, y, width, anchor
local LABELS = {
    l2 = { 212, 46, 120 }, r2 = { 812, 46, 120 }, l1 = { 212, 75, 150 }, r1 = { 812, 75, 150 },
    create = { 290, 124, 150, "RIGHT" }, options = { 734, 124, 150, "LEFT" },
    l3 = { 382, 392, 100 }, r3 = { 642, 392, 100 }, ps = { 512, 350, 130, "BOTTOM" },
}

local function HotSpot(info)
    local b = CreateFrame("Button", nil, ui.art)
    b:SetSize(info.w * K, info.h * K)
    b:SetPoint("CENTER", ui.art, "TOPLEFT", C.ToFrame(info.x, info.y, K))
    b:SetFrameLevel((ui.art:GetFrameLevel() or 0) + (info.role == "touchpad" and 1 or 3))
    local hover = b:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 0.78, 0.3, 0.12)
    if ROUND[info.id] and b.CreateMaskTexture then
        local mask = b:CreateMaskTexture()
        mask:SetAllPoints(hover)
        mask:SetAtlas("CircleMask")
        hover:AddMaskTexture(mask)
    end
    b.selection = Glow(b, ROUND[info.id])
    b.selection:SetColorTexture(1, 0.82, 0.2, 0.18)
    b.pressed = Glow(b, ROUND[info.id])
    local spot = LABELS[info.id]
    if spot then
        b.text = ui.art:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        local anchor = spot[4] or "CENTER"
        b.text:SetPoint(anchor, ui.art, "TOPLEFT", C.ToFrame(spot[1], spot[2], K))
        b.text:SetWidth(spot[3] * K)
        b.text:SetJustifyH(anchor == "RIGHT" and "RIGHT" or anchor == "LEFT" and "LEFT" or "CENTER")
        -- (shoulders and the side buttons: glyph and binding on one line)
        b.oneLine = info.id == "l1" or info.id == "r1" or anchor == "RIGHT" or anchor == "LEFT"
        if b.oneLine then b.text:SetWordWrap(false) end
        b.text:SetFont("Fonts\\FRIZQT__.TTF", 10, "")
    end
    b.info = info
    b:RegisterForClicks("LeftButtonUp")
    b:SetScript("OnClick", function()
        if info.role == "layer" then
            selectedLayer = selectedLayer == info.layer and "base" or info.layer
        end
        selected = { kind = "button", id = info.id }
        if info.role ~= "binding" or not DropOnTarget() then Refresh() end
    end)
    if info.role == "binding" then
        b:SetScript("OnReceiveDrag", function()
            selected = { kind = "button", id = info.id }
            if not DropOnTarget() then Refresh() end
        end)
    end
    b:SetScript("OnEnter", function(self)
        if not GameTooltip then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(C.Glyph(info.glyph, 18) .. " " .. info.name, 1, 0.82, 0)
        if self.runs then GameTooltip:AddLine(self.runs, 1, 1, 1) end
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
    return b
end

-- The touchpad's zones, drawn on the pad -----------------------------------------

local function PickZone(zone)
    tpZone = zone
    selected = { kind = "button", id = "touchpad" }
    if not DropOnTarget() then Refresh() end
end

local function ZoneCell(zone)
    local c = CreateFrame("Button", nil, ui.art)
    c:RegisterForClicks("LeftButtonUp")
    c:SetScript("OnClick", function() PickZone(zone) end)
    c:SetScript("OnReceiveDrag", function() PickZone(zone) end)
    local hover = c:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 0.78, 0.3, 0.14)
    c:SetFrameLevel((ui.art:GetFrameLevel() or 0) + 2)
    S.SkinFill(c, 1, 0.8, -2)
    c.bg = c:CreateTexture(nil, "BACKGROUND")
    c.bg:SetAllPoints()
    c.bg:SetColorTexture(1, 0.85, 0.55, 0.06)
    c.icon = c:CreateTexture(nil, "ARTWORK")
    c.icon:SetSize(22, 22)
    c.icon:SetPoint("CENTER", 0, 5)
    c.touch = c:CreateTexture(nil, "OVERLAY")
    c.touch:SetSize(12, 12)
    c.touch:SetPoint("CENTER", c.icon, "TOPRIGHT", 1, -1)
    c.label = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    c.label:SetFont("Fonts\\FRIZQT__.TTF", 9, "")
    c.label:SetPoint("BOTTOMLEFT", 2, 2)
    c.label:SetPoint("BOTTOMRIGHT", -2, 2)
    c.label:SetJustifyH("CENTER")
    c.label:SetWordWrap(false)
    return c
end

local function LayoutZones(layer)
    for _, c in pairs(ui.zones) do c:Hide() end
    local s = TouchSettings()
    if not (s and T) then ui.padText:SetText(""); return end
    if not s.enabled then
        ui.padText:SetText("Touchpad")
        return
    end
    ui.padText:SetText("")
    local mode, grid = s.mode, T.Grid(s, s.mode)
    local r = C.TOUCHPAD_RECT
    local x0, w = r.x0, r.x1 - r.x0
    if mode == "split" then x0, w = r.x0 + w / 2, w / 2 end
    local cw, ch = w / grid.cols, (r.y1 - r.y0) / grid.rows
    local dual = mode == "chord" and s.input == "dual"
    for _, zone in ipairs(T.Zones(s)) do
        local row, col = zone:match("^r(%d)c(%d)$")
        row, col = tonumber(row), tonumber(col)
        local c = ui.zones[zone] or ZoneCell(zone)
        ui.zones[zone] = c
        c:ClearAllPoints()
        c:SetPoint("TOPLEFT", ui.art, "TOPLEFT", C.ToFrame(x0 + (col - 1) * cw + 2, r.y0 + (row - 1) * ch + 2, K))
        c:SetSize((cw - 4) * K, (ch - 4) * K)
        local action = ZoneAction(zone, layer, "click")
        local label, icon, atlas = Look(action)
        SetIcon(c.icon, icon, atlas)
        c.label:SetText(label or "")
        if dual then
            local _, tIcon, tAtlas = Look((ZoneAction(zone, layer, "touch")))
            SetIcon(c.touch, tIcon, tAtlas)
        else
            c.touch:Hide()
        end
        local picked = selected.kind == "button" and selected.id == "touchpad" and tpZone == zone
        if picked then c.bg:SetColorTexture(1, 0.82, 0.2, 0.3) else c.bg:SetColorTexture(1, 0.85, 0.55, 0.06) end
        c:Show()
    end
end

-- Card: the editor ---------------------------------------------------------------

local function OpenPicker()
    local target = Target()
    if not target or not target.editable(EditLayer()) or not ns.Picker then return end
    local layer = EditLayer()
    local entry = target.entry(layer)
    ns.Picker.Open({
        title = "Choose · " .. (target.kind == "zone"
            and ((T.GESTURE_LABELS[tpZone] or T.ZoneLabel(tpZone, T.Grid(TouchSettings(), TouchSettings().mode))) .. " · " .. C.LAYER_LABELS[layer])
            or layer == "hold" and ("Hold " .. C.BUTTON_BY_ID[selected.id].name)
            or (C.LAYER_LABELS[layer] .. " + " .. (selected.kind == "slot" and C.SLOTS[selected.slot].name or C.BUTTON_BY_ID[selected.id].name))),
        -- (a Blizzard binding needs a key of its own: not a bar slot, nor a touchpad zone; a
        -- Hold is itself held: no Talk)
        accepts = (target.kind == "slot" or target.kind == "zone") and T.SLOT_ACCEPTS
            or (target.kind == "key" and layer ~= "hold" and T.KEY_ACCEPTS or T.ACCEPTS),
        current = entry and entry.own and entry.action or nil,
        onPick = function(action)
            -- (the same spell again: its rank stays as chosen)
            if action == (entry and entry.action) then return end
            target.set(layer, action)
            Refresh()
        end,
    })
end

local function BuildEditor(card)
    local ed = CreateFrame("Frame", nil, card)
    ed:SetSize(W, 66)
    ed.icon = CreateFrame("Button", nil, ed)
    ed.icon:SetSize(50, 50)
    ed.icon:SetPoint("TOPLEFT", 0, 0)
    ed.icon.texture = ed.icon:CreateTexture(nil, "ARTWORK")
    ed.icon.texture:SetAllPoints()
    ed.icon.empty = ed.icon:CreateTexture(nil, "BACKGROUND")
    ed.icon.empty:SetAllPoints()
    ed.icon.empty:SetColorTexture(1, 0.85, 0.55, 0.08)
    local hover = ed.icon:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 0.78, 0.3, 0.2)
    ed.icon:RegisterForClicks("LeftButtonUp")
    ed.icon:SetScript("OnClick", function() if not DropOnTarget() then OpenPicker() end end)
    ed.icon:SetScript("OnReceiveDrag", function() DropOnTarget() end)
    S.Tooltip(ed.icon, "Choose", "Or drop a spell, item or macro")
    ed.icon:SetScript("OnEnter", S.ShowTooltip)
    ed.icon:SetScript("OnLeave", S.HideTooltip)
    ed.name = S.Text(ed, "", 60, -2, W - 60, 14, S.GOLD)
    ed.name:SetWordWrap(false)
    ed.kind = S.Text(ed, "", 60, -22, W - 60, 11, S.GREY)
    ed.kind:SetWordWrap(false)
    ed.choose = S.NewButton(ed, "Choose", 60, -40, 84, OpenPicker, nil, 11, 24)
    ed.clear = S.NewButton(ed, "Clear", 148, -40, 54, function()
        local target = Target()
        if target and target.editable(EditLayer()) then target.clear(EditLayer()); Refresh() end
    end, nil, 11, 24)
    ed.pickup = S.NewButton(ed, "Pick up", 206, -40, W - 206, function()
        local storage = selected.kind == "slot" and Storage(Layer(), selected.slot)
        if storage and ns.GamepadSlotEditable(storage) and not HasCursor() then
            Call(PickupAction, storage)
            Refresh()
        end
    end, nil, 11, 24)
    return ed
end

local function RefreshEditor(target)
    local ed, layer = ui.ed, EditLayer()
    local entry = target.entry(layer)
    local editable = target.editable(layer) and not (entry and entry.fixed)
    if entry and entry.icon then
        SetIcon(ed.icon.texture, entry.icon, entry.atlas)
        ed.icon.texture:SetAlpha((entry.inherited or entry.dim) and 0.45 or 1)
    else
        ed.icon.texture:Hide()
    end
    ed.icon.empty:SetShown(not (entry and entry.icon))
    ed.name:SetText(entry and entry.name or "Empty")
    if entry and not entry.dim then ed.name:SetTextColor(S.GOLD[1], S.GOLD[2], S.GOLD[3]) else ed.name:SetTextColor(S.DIM[1], S.DIM[2], S.DIM[3]) end
    ed.kind:SetText(entry and entry.kind or "")
    ed.choose:SetEnabled(editable)
    ed.clear:SetEnabled(editable and entry ~= nil and entry.own == true)
    ed.pickup:SetShown(target.kind == "slot")
    ed.pickup:SetEnabled(editable and entry ~= nil)
    ed.icon:EnableMouse(editable)
end

-- Rank: a spell slot at its top rank follows every rank you train (Highest);
-- a lower rank stays. Left / right (the pad, the arrows, the wheel) step
-- Rank 1 .. Highest.
local function SlotStorage()
    return selected.kind == "slot" and not C.Fixed(Layer(), selected.slot) and Storage(Layer(), selected.slot) or nil
end

local function StepRank(dir)
    local R, storage = ns.SpellRanks, SlotStorage()
    if not (R and storage) or InCombat() or HasCursor() then return end
    local list, at = R.Choices(storage)
    local to = list and list[at + dir]
    if not to then return end
    R.Set(storage, to.id)
    Refresh()
end

local function BuildRank(card)
    local row = CreateFrame("Frame", nil, card)
    row:SetSize(W, 24)
    row.label = S.Text(row, "Rank", 0, -6, 60, 11, S.GREY)
    row.minus = S.NewButton(row, "<", 60, 0, 26, function() StepRank(-1) end, nil, 13, 24)
    row.value = S.Text(row, "", 88, -6, W - 116, 12, S.YELLOW)
    row.value:SetJustifyH("CENTER")
    row.plus = S.NewButton(row, ">", W - 26, 0, 26, function() StepRank(1) end, nil, 13, 24)
    row:EnableMouseWheel(true)
    row:SetScript("OnMouseWheel", function(_, delta) if row.enabled ~= false then StepRank(delta > 0 and 1 or -1) end end)
    -- (the pad: one focus stop, left / right step it; Focus.lua)
    row.gpcNudge = StepRank
    return row
end

-- Shown for a spell with ranks; true when shown
local function RefreshRank(target)
    local row, R = ui.rank, ns.SpellRanks
    row:Hide()
    local storage = target.kind == "slot" and R and SlotStorage()
    if not storage then return false end
    local list, at = R.Choices(storage)
    if not list or #list < 2 then return false end
    row.value:SetText(list[at].label)
    local on = not InCombat()
    row.enabled = on
    row.minus:SetEnabled(on and at > 1)
    row.plus:SetEnabled(on and at < #list)
    row:SetAlpha(on and 1 or 0.45)
    return true
end

-- Stance: which stance's bar the stance row edits. Left / right (the pad, the
-- arrows, the wheel) step No stance, then each stance. Only a view: writes nothing.
local function StanceChoices()
    local st = Stance()
    if not st then return nil end
    local list = { { first = false, name = "No stance" } }
    for _, group in ipairs(st.groups) do list[#list + 1] = group end
    local group = StanceGroup()
    local at = 1
    for i, c in ipairs(list) do if c.first == (group and group.first or false) then at = i end end
    return list, at
end

local function StepStance(dir)
    local list, at = StanceChoices()
    local to = list and list[at + dir]
    if not to then return end
    stancePick = to.first
    Refresh()
end

local function BuildStance(card)
    local row = CreateFrame("Frame", nil, card)
    row:SetSize(W, 24)
    row.minus = S.NewButton(row, "<", 0, 0, 26, function() StepStance(-1) end, nil, 13, 24)
    row.value = S.Text(row, "", 28, -6, W - 56, 12, S.YELLOW)
    row.value:SetJustifyH("CENTER")
    row.value:SetWordWrap(false)
    row.plus = S.NewButton(row, ">", W - 26, 0, 26, function() StepStance(1) end, nil, 13, 24)
    row:EnableMouseWheel(true)
    row:SetScript("OnMouseWheel", function(_, delta) StepStance(delta > 0 and 1 or -1) end)
    -- (the pad: one focus stop, left / right step it; Focus.lua)
    row.gpcNudge = StepStance
    return row
end

-- Shown on the stance bar's row of its page; true when shown
local function RefreshStance(target)
    local row = ui.stance
    row:Hide()
    local st = target.kind == "slot" and Stance()
    if not (st and st.page == selectedPage and st.layer == Layer()) then return false end
    local list, at = StanceChoices()
    row.value:SetText(C.LAYER_LABELS[st.layer] .. " · " .. list[at].name)
    row.minus:SetEnabled(at > 1)
    row.plus:SetEnabled(at < #list)
    return true
end

local function Row(index)
    if ui.rows[index] then return ui.rows[index] end
    local r = CreateFrame("Button", nil, ui.card)
    r:SetSize(W + 4, 38)
    local hover = r:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 0.7, 0.2, 0.1)
    r.selection = r:CreateTexture(nil, "BACKGROUND")
    r.selection:SetAllPoints()
    r.selection:SetColorTexture(1, 0.72, 0.2, 0.16)
    r.combo = S.Text(r, "", 4, -13, 64, 12, S.GOLD)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(30, 30)
    r.icon:SetPoint("LEFT", 72, 0)
    r.name = S.Text(r, "", 110, -13, W - 108, 12, S.GOLD)
    r.name:SetWordWrap(false)
    r:RegisterForClicks("LeftButtonUp")
    r:SetScript("OnClick", function(self) PickRow(self.layer); Refresh() end)
    -- (double-click: Choose for that layer)
    r:SetScript("OnDoubleClick", function(self)
        PickRow(self.layer)
        Refresh()
        OpenPicker()
    end)
    ui.rows[index] = r
    return r
end

-- The target on every layer, from y down
local HOLD_ROWS = { "base", "lt", "rt", "both", "hold" }
local LOCKED_ROWS = { "base" }
local function RefreshRows(target, y, glyph)
    ui.layersTitle:ClearAllPoints()
    ui.layersTitle:SetPoint("TOPLEFT", ui.card, "TOPLEFT", 12, y)
    ui.layersTitle:Show()
    local layer = EditLayer()
    -- (a pad key: its Hold under the layers; L1 / R1, Blizzard's alone: Base only)
    local slots = target.kind == "key" and (target.locked and LOCKED_ROWS or HOLD_ROWS) or C.LAYERS
    for index, l in ipairs(slots) do
        local r = Row(index)
        r:ClearAllPoints()
        r:SetPoint("TOPLEFT", ui.card, "TOPLEFT", 10, y - 18 - (index - 1) * 40)
        r.combo:SetText(l == "hold" and (C.Glyph(glyph, 16) .. " Hold") or C.Combo(l, glyph, 16))
        local entry = target.entry(l)
        if entry and entry.icon then
            SetIcon(r.icon, entry.icon, entry.atlas)
            r.icon:SetAlpha((entry.inherited or entry.dim) and 0.45 or 1)
        else
            r.icon:Hide()
        end
        r.name:SetText(entry and entry.name or "Empty")
        if entry and not entry.inherited and not entry.dim then r.name:SetTextColor(S.GOLD[1], S.GOLD[2], S.GOLD[3])
        else r.name:SetTextColor(S.DIM[1], S.DIM[2], S.DIM[3]) end
        r.selection:SetShown(l == layer)
        r.layer = l
        r:Show()
    end
end

-- Card: the touchpad's settings --------------------------------------------------

local function BuildTouchPanel(card)
    local Touch = ns.Touch
    local p = CreateFrame("Frame", nil, card)
    p:SetPoint("TOPLEFT", 12, -40)
    p:SetSize(W, 220)
    ui.tp = p
    local tp = { inputs = {}, modes = {}, slots = {}, swipes = {} }
    ui.tpw = tp
    local function Settings() return Touch.Settings() end

    tp.enable = S.NewCheck(p, "Touch zones", -2, 0, function(self) Touch.SetEnabled(self:GetChecked() == true) end, 100)
    tp.preview = S.NewCheck(p, "Preview", 116, 0, function(self) Touch.SetPreview(self:GetChecked() == true) end, 52)
    tp.move = S.NewButton(p, "Move", W - 46, 0, 46, function(self)
        local moving = Touch.MovePreview()
        self.label:SetText(moving and "Done" or "Move")
        S.SetSelected(self, moving)
    end, nil, 11, 24)
    S.Tooltip(tp.move, "Move preview")
    local x = 0
    S.Segments(p, -1, -31, { 74, 90, 90 }, 24)
    for _, e in ipairs({ { "click", "Click", 74 }, { "tap", "Tap or click", 90 }, { "dual", "Touch + click", 90 } }) do
        tp.inputs[e[1]] = S.Segment(p, e[2], x, -32, e[3], function() Touch.SetInput(e[1]) end, 11, 24)
        x = x + e[3]
    end
    S.Tooltip(tp.inputs.click, "Click")
    S.Tooltip(tp.inputs.tap, "Tap or click", "Taps out of combat only")
    S.Tooltip(tp.inputs.dual, "Touch + click", "Whole pad only")
    local half = W / 2
    S.Segments(p, -1, -61, { half, half }, 24)
    tp.modes.chord = S.Segment(p, "Whole pad", 0, -62, half, function() Touch.SetMode("chord") end, 11, 24)
    tp.modes.split = S.Segment(p, "Right half", half, -62, half, function() Touch.SetMode("split") end, 11, 24)
    S.Tooltip(tp.modes.chord, "Whole pad", "All zones")
    S.Tooltip(tp.modes.split, "Right half", "Left half: Blizzard's")

    local function Step(sx, tip, dc, dr)
        local b = S.NewButton(p, dc + dr < 0 and "-" or "+", sx, -92, 24, function()
            local s = Settings()
            local g = T.Grid(s, s.mode)
            Touch.SetGrid(g.cols + dc, g.rows + dr)
        end, nil, 13, 24)
        S.Tooltip(b, tip)
        return b
    end
    tp.colsMinus = Step(0, "Fewer columns", -1, 0)
    tp.cols = S.Text(p, "", 26, -98, 66, 11, S.YELLOW)
    tp.cols:SetJustifyH("CENTER")
    tp.colsPlus = Step(94, "More columns", 1, 0)
    tp.rowsMinus = Step(W - 118, "Fewer rows", 0, -1)
    tp.rows = S.Text(p, "", W - 92, -98, 66, 11, S.YELLOW)
    tp.rows:SetJustifyH("CENTER")
    tp.rowsPlus = Step(W - 24, "More rows", 0, 1)

    tp.tapLabel = S.Text(p, "Tap", 0, -128, 30, 11, S.GOLD)
    tp.tapMinus = S.NewButton(p, "-", 30, -122, 24, function() Touch.SetTapTime(Settings().tapMs - T.TAP_MS.step) end, nil, 13, 24)
    tp.tapTime = S.Text(p, "", 56, -128, 60, 11, S.YELLOW)
    tp.tapTime:SetJustifyH("CENTER")
    tp.tapPlus = S.NewButton(p, "+", 118, -122, 24, function() Touch.SetTapTime(Settings().tapMs + T.TAP_MS.step) end, nil, 13, 24)
    S.Tooltip(tp.tapMinus, "Shorter tap")
    S.Tooltip(tp.tapPlus, "Longer tap")

    -- The picked zone's heading and slot, then swipes
    local rule = p:CreateTexture(nil, "ARTWORK")
    rule:SetColorTexture(1, 0.82, 0, 0.18)
    rule:SetHeight(1)
    rule:SetPoint("TOPLEFT", 0, -154)
    rule:SetWidth(W)
    tp.zoneTitle = S.Text(p, "", 0, -166, W - 122, 12, S.YELLOW)
    tp.zoneTitle:SetWordWrap(false)
    for i, e in ipairs({ { "touch", "Touch" }, { "click", "Click" } }) do
        tp.slots[e[1]] = S.NewButton(p, e[2], W - 116 + (i - 1) * 60, -161, 56, function()
            tpSlot = e[1]
            Refresh()
        end, nil, 11, 22)
    end
    tp.swipeRow = CreateFrame("Frame", nil, card)
    tp.swipeRow:SetSize(W, 24)
    local sw = (W - 12) / 4
    for i, gesture in ipairs(T.GESTURES) do
        local label = T.GESTURE_LABELS[gesture]:gsub("^Swipe ", "")
        label = label:sub(1, 1):upper() .. label:sub(2)
        local b = S.NewButton(tp.swipeRow, label, (i - 1) * (sw + 4), 0, sw, function() PickZone(gesture) end, nil, 11, 24)
        b:SetScript("OnReceiveDrag", function() PickZone(gesture) end)
        S.Tooltip(b, T.GESTURE_LABELS[gesture])
        tp.swipes[gesture] = b
    end
end

local function RefreshTouchPanel()
    local s, tp, layer = TouchSettings(), ui.tpw, Layer()
    local grid, limit = T.Grid(s, s.mode), T.GRID_LIMITS[s.mode]
    if not T.IsZone(s, s.mode, tpZone) then tpZone = "r1c1" end
    tp.enable:SetChecked(s.enabled)
    tp.preview:SetChecked(s.preview)
    if ui.tp.GetChildren then
        for _, child in ipairs({ ui.tp:GetChildren() }) do
            if child ~= tp.enable then child:SetAlpha(s.enabled and 1 or 0.45) end
        end
    end
    for input, b in pairs(tp.inputs) do
        S.SetSelected(b, input == s.input)
        b:SetEnabled(input ~= "dual" or s.mode == "chord")
    end
    for mode, b in pairs(tp.modes) do S.SetSelected(b, mode == s.mode) end
    tp.cols:SetText(grid.cols .. (grid.cols == 1 and " column" or " columns"))
    tp.rows:SetText(grid.rows .. (grid.rows == 1 and " row" or " rows"))
    tp.colsMinus:SetEnabled(grid.cols > 1); tp.colsPlus:SetEnabled(grid.cols < limit.cols)
    tp.rowsMinus:SetEnabled(grid.rows > 1); tp.rowsPlus:SetEnabled(grid.rows < limit.rows)
    local taps = s.input ~= "click"
    for _, w in ipairs({ tp.tapLabel, tp.tapMinus, tp.tapTime, tp.tapPlus }) do w:SetShown(taps) end
    tp.tapTime:SetText(s.tapMs .. " ms")
    tp.tapMinus:SetEnabled(s.tapMs > T.TAP_MS.min)
    tp.tapPlus:SetEnabled(s.tapMs < T.TAP_MS.max)
    local dual = s.mode == "chord" and s.input == "dual"
    local swipe = T.GESTURE_LABELS[tpZone] ~= nil
    tp.zoneTitle:SetText((swipe and T.GESTURE_LABELS[tpZone] or T.ZoneLabel(tpZone, grid)) .. " · " .. T.LAYER_LABELS[layer])
    local slot = TpSlot(tpZone)
    for key, b in pairs(tp.slots) do
        b:SetShown(dual)
        S.SetSelected(b, key == slot)
        b:SetEnabled(key == "click" or not swipe)
    end
    for gesture, b in pairs(tp.swipes) do S.SetSelected(b, gesture == tpZone) end
end

-- Card ---------------------------------------------------------------------------

local function Place(frame, y)
    frame:ClearAllPoints()
    frame:SetPoint("TOPLEFT", ui.card, "TOPLEFT", 12, y)
    frame:Show()
end

local function RefreshCard()
    local layer = Layer()
    local card = ui.card
    for _, w in ipairs({ ui.ed, ui.rank, ui.stance, ui.tp, ui.tpw and ui.tpw.swipeRow, ui.sub, ui.layersTitle, ui.info, ui.showLayer }) do
        if w then w:Hide() end
    end
    for _, r in ipairs(ui.rows) do r:Hide() end
    local info = selected.kind == "button" and C.BUTTON_BY_ID[selected.id] or nil
    local target = Target()
    if info and info.role == "layer" then
        card.title:SetText(C.Glyph(info.glyph, 18) .. "   " .. info.name)
        ui.info:Show()
        ui.infoIcon:SetAtlas("Gamepad_" .. info.glyph .. "_64")
        ui.infoName:SetText(info.name .. " bar")
        ui.showLayer.label:SetText(selectedLayer == info.layer and "Show Base" or ("Show " .. info.name))
        ui.showLayer:Show()
        return
    end
    if target.kind == "zone" then
        card.title:SetText(C.Glyph("Shp_TouchpadL", 18) .. "   Touchpad")
        if ui.tp then ui.tp:Show(); RefreshTouchPanel() end
        Place(ui.ed, -228)
        RefreshEditor(target)
        Place(ui.tpw.swipeRow, -300)
        RefreshRows(target, -336, nil)
        return
    end
    card.title:SetText(target.title)
    Place(ui.ed, -40)
    RefreshEditor(target)
    local shift = 0
    if RefreshRank(target) then Place(ui.rank, -110); shift = 30 end
    if target.kind == "slot" and RefreshStance(target) then
        Place(ui.stance, -110 - shift)
    elseif target.kind == "slot" then
        Place(ui.sub, -112 - shift)
        ui.sub:SetText("Page " .. selectedPage .. " · " .. (layer == "base" and "Base bar" or (C.LAYER_LABELS[layer] .. " bar")))
    end
    RefreshRows(target, -140 - shift, target.glyph)
end

-- Refresh ------------------------------------------------------------------------

Refresh = function()
    stanceCache = nil
    if not window or not window:IsVisible() then return end
    local layer = Layer()
    local active = ActivePage()
    for l, button in pairs(ui.layers) do S.SetSelected(button, l == layer) end
    for p, button in ipairs(ui.pages) do
        S.SetSelected(button, p == selectedPage)
        button.label:SetText(p == active and (p .. " •") or tostring(p))
    end
    for index, b in ipairs(ui.slots) do
        b.fixed = C.Fixed(layer, index)
        b.storage = not b.fixed and Storage(layer, index) or nil
        b.background:SetAtlas(ns.GamepadEmptyAtlas and ns.GamepadEmptyAtlas(index) or "")
        if b.fixed then
            SetIcon(b.icon, b.fixed.atlas or b.fixed.icon, b.fixed.atlas ~= nil)
            b.background:Hide()
        else
            local _, texture = ActionOf(b.storage)
            b.icon:SetTexture(texture)
            b.icon:SetShown(texture ~= nil)
            b.background:SetShown(texture == nil)
        end
        b.selection:SetShown(selected.kind == "slot" and selected.slot == index)
    end
    for id, b in pairs(ui.buttons) do
        local info = b.info
        b.selection:SetShown(selected.kind == "button" and selected.id == id)
        local runs
        if info.role == "layer" then runs = info.name .. " bar"
        elseif info.role == "binding" then
            local own = ns.Keys.Get(info.key, layer)
            runs = own and (Look(own)) or GameBinding(info.key, layer)
        end
        b.runs = runs
        if b.text then
            if info.role == "layer" then
                b.text:SetText(C.Glyph(info.glyph, 18))
                if layer == info.layer or layer == "both" then b.text:SetTextColor(S.YELLOW[1], S.YELLOW[2], S.YELLOW[3])
                else b.text:SetTextColor(S.GOLD[1], S.GOLD[2], S.GOLD[3]) end
            else
                b.text:SetText(C.Glyph(info.glyph, 14) .. (runs and ((b.oneLine and " " or "\n") .. runs) or ""))
                if info.role == "binding" and ns.Keys.Get(info.key, layer) and not ns.Keys.Runs(info.key, layer) then
                    b.text:SetTextColor(S.DIM[1], S.DIM[2], S.DIM[3])
                elseif info.role == "binding" and ns.Keys.Get(info.key, layer) then b.text:SetTextColor(S.YELLOW[1], S.YELLOW[2], S.YELLOW[3])
                else b.text:SetTextColor(S.GOLD[1], S.GOLD[2], S.GOLD[3]) end
            end
        end
    end
    LayoutZones(layer)
    RefreshCard()
    local note = InCombat() and "Not in combat" or notice or (ns.Keys.IsPending() and "Applies after combat" or "")
    notice = nil
    ui.status:SetText(note)
end

-- Build --------------------------------------------------------------------------

local function Build(frame, header)
    window, body = frame, frame

    -- Layers and pages, in the page header
    -- (each a joined control: one well, its segments)
    local x = 170
    local widths = {}
    for i, layer in ipairs(C.LAYERS) do widths[i] = layer == "both" and 84 or 64 end
    S.Segments(header, x - 1, -2, widths, 28)
    for i, layer in ipairs(C.LAYERS) do
        local glyphs = C.Combo(layer, nil, 14)
        local label = layer == "base" and "Base" or glyphs
        ui.layers[layer] = S.Segment(header, label, x, -3, widths[i], function()
            PickRow(layer)
            Refresh()
        end, 12, 28)
        S.Tooltip(ui.layers[layer], C.LAYER_LABELS[layer])
        x = x + widths[i]
    end
    local pageX = AREA_W - C.PAGES * 36 - 50
    ui.pageLabel = S.Text(header, "Page", pageX, -11, 46, 12, S.GOLD)
    local pw = {}
    for p = 1, C.PAGES do pw[p] = 36 end
    S.Segments(header, pageX + 45, -2, pw, 28)
    for p = 1, C.PAGES do
        ui.pages[p] = S.Segment(header, tostring(p), pageX + 46 + (p - 1) * 36, -3, 36, function()
            selectedPage = p
            Refresh()
        end, 12, 28)
        S.Tooltip(ui.pages[p], "Page " .. p, "Bar slots only")
    end

    -- The controller, on a card of the skin's surface
    ui.artCard = S.Card(body, nil, 0, -TOP, AREA_W, BODY_H)
    ui.art = CreateFrame("Frame", nil, body)
    ui.art:SetPoint("TOPLEFT", ART_X, -(TOP + ART_Y))
    ui.art:SetSize(ART_W, ART_H)
    ui.art:SetFrameLevel((ui.artCard:GetFrameLevel() or 0) + 1)
    local art = ui.art:CreateTexture(nil, "BACKGROUND", nil, 1)
    art:SetAllPoints()
    art:SetTexture(C.TEXTURE)
    art:SetTexCoord(0, 1, 0, C.ART_H / C.TEX_SIZE)
    ui.artTexture = art
    ui.padText = ui.art:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    ui.padText:SetPoint("CENTER", ui.art, "TOPLEFT", C.ToFrame(512, 192, K))
    for _, info in ipairs(C.BUTTONS) do ui.buttons[info.id] = HotSpot(info) end
    for index, info in ipairs(C.SLOTS) do ui.slots[index] = SlotButton(info) end
    ui.status = S.Note(ui.artCard, MARGIN, -(BODY_H - STATUS_H + 4), AREA_W - 2 * MARGIN, 1, 11, S.GREY)

    -- Card
    ui.card = S.Card(body, " ", CARD_X, 0, CARD_W, BODY_H)
    local card = ui.card
    ui.ed = BuildEditor(card)
    ui.name, ui.kind, ui.clear, ui.pickup, ui.choose = ui.ed.name, ui.ed.kind, ui.ed.clear, ui.ed.pickup, ui.ed.choose
    ui.rank = BuildRank(card)
    ui.stance = BuildStance(card)
    ui.sub = S.Note(card, 12, -112, W, 1, 11, S.GREY)
    ui.layersTitle = S.Text(card, "Every layer", 12, -140, nil, 11, S.YELLOW)
    -- (L2 / R2: what they are, and a button to show their bar)
    ui.info = CreateFrame("Frame", nil, card)
    ui.info:SetPoint("TOPLEFT", 12, -40)
    ui.info:SetSize(W, 60)
    ui.infoIcon = ui.info:CreateTexture(nil, "ARTWORK")
    ui.infoIcon:SetSize(50, 50)
    ui.infoIcon:SetPoint("TOPLEFT")
    ui.infoName = S.Text(ui.info, "", 60, -14, W - 60, 14, S.GOLD)
    ui.showLayer = S.NewButton(card, "", 12, -110, W, function()
        local info = C.BUTTON_BY_ID[selected.id]
        selectedLayer = selectedLayer == info.layer and "base" or info.layer
        Refresh()
    end)
    if ns.Touch and T then BuildTouchPanel(card) end

    -- Live: held triggers show their layer, pressed buttons light up
    local wait, pageWait, lastActive = 0, 0, nil
    window:SetScript("OnUpdate", function(_, elapsed)
        wait = wait - elapsed
        if wait > 0 then return end
        wait = 0.05
        local buttons = PadState()
        local held = Sh.LayerOf(Down(buttons, "PADLTRIGGER"), Down(buttons, "PADRTRIGGER"))
        held = held ~= "base" and held or nil
        if held ~= heldLayer then heldLayer = held; Refresh() end
        for _, b in ipairs(ui.slots) do b.pressed:SetShown(Down(buttons, b.info.key)) end
        for _, b in pairs(ui.buttons) do
            local down = Down(buttons, b.info.key) or (b.info.role == "touchpad" and Down(buttons, "PAD6"))
            b.pressed:SetShown(down)
        end
        pageWait = pageWait - math.max(elapsed, 0.05)
        if pageWait <= 0 then
            pageWait = 0.5
            local active = ActivePage()
            if active ~= lastActive then lastActive = active; Refresh() end
        end
    end)
    local events = CreateFrame("Frame")
    for _, event in ipairs({ "ACTIONBAR_SLOT_CHANGED", "UPDATE_MACROS", "SPELLS_CHANGED", "UPDATE_BINDINGS",
        "PLAYER_REGEN_ENABLED", "PLAYER_REGEN_DISABLED", "CURSOR_CHANGED",
        "UPDATE_BONUS_ACTIONBAR", "UPDATE_SHAPESHIFT_FORM", "GAMEPAD_STANCE_BAR_OVERRIDE_CHANGED" }) do
        pcall(events.RegisterEvent, events, event)
    end
    -- (event bursts: a spec swap's 100+ slot changes, a drag's cursor: one redraw a frame)
    local queued
    local function RefreshSoon()
        if queued then return end
        queued = true
        C_Timer.After(0, function() queued = false; Refresh() end)
    end
    events:SetScript("OnEvent", function(_, event)
        if event == "UPDATE_BINDINGS" then commandKeys = nil end
        RefreshSoon()
    end)
    if ns.Touch and ns.Touch.OnChange then ns.Touch.OnChange(Refresh) end
    if ns.Keys then ns.Keys.OnChange(Refresh) end
end

-- The main page of the Gamepad Companion window
ns.Shell.AddPage({
    key = "controller", name = "Controller", order = 1, icon = "Interface\\Icons\\Trade_Engineering",
    build = Build, refresh = function() Refresh() end,
    show = function() selectedPage, heldLayer, stancePick = ActivePage() or selectedPage, nil, nil end,
    hide = function()
        if ns.Picker then ns.Picker.Close() end
        -- (moving the touch preview ends with the page)
        if ns.Touch and ns.Touch.PreviewMoving and ns.Touch.PreviewMoving() then
            ns.Touch.MovePreview(false)
            if ui.tpw and ui.tpw.move then ui.tpw.move.label:SetText("Move"); S.SetSelected(ui.tpw.move, false) end
        end
    end,
})

function API.ToggleController() ns.Shell.Toggle("controller") end

-- /gpc touch: this page, on the touchpad
function API.ToggleTouchpad()
    local open = ns.Shell.IsShown("controller")
    if open and selected.kind == "button" and selected.id == "touchpad" then
        ns.Shell.Window():Hide()
        return
    end
    selected = { kind = "button", id = "touchpad" }
    if open then Refresh() else ns.Shell.Open("controller") end
end

-- Harness access
ns.ControllerWindow = function() return window, ui end
