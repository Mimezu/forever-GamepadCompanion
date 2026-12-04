-- Quick use: food, drink, potions, trinkets, a random mount or pet, the
-- fishing pole swap, the item of the quest you're at, for any binder (zones, gestures, pad buttons) as
-- quick:<key>. The bags are read out
-- of combat (bags change, combat ends, level up) and the best items picked
-- (TouchModel's QuickOrder); a changed pick re-applies the binders. In combat
-- the last pick stays.
local _, ns = ...
local T, Sh = ns.TouchModel, ns.Shared
local Q = {}
ns.Quick = Q

local picks, scanned, pending = {}, false, false
local missing = {}           -- items whose info hadn't come yet at the last scan

local function Call(fn, ...)
    if type(fn) ~= "function" then return nil end
    local ok, a, b, c, d, e, f, g = pcall(fn, ...)
    if ok then return a, b, c, d, e, f, g end
end

local function InCombat() return InCombatLockdown and InCombatLockdown() end

-- Well Fed food, from its tooltip (kept once read: an item not loaded yet is read again)
local buffFood = {}
local function BuffFood(id)
    local known = buffFood[id]
    if known ~= nil then return known end
    local info = C_TooltipInfo and Call(C_TooltipInfo.GetItemByID, id)
    local result = false
    for _, line in ipairs(info and info.lines or {}) do
        local text = type(line.leftText) == "string" and line.leftText:lower() or ""
        if text:find("well fed", 1, true) then result = true; break end
    end
    if id ~= nil and info and info.lines then buffFood[id] = result end
    return result
end

local bagQuests = {}         -- quest items in the bags that have a use (the last scan)

-- The bags' items, as QuickOrder wants them (one entry per item); also the
-- quest items that have a use, as QuestOrder wants them
function Q.Scan()
    local items, seen = {}, {}
    bagQuests = {}
    if not (C_Container and C_Container.GetContainerNumSlots) then return items end
    for bag = 0, (NUM_BAG_SLOTS or 4) do
        for slot = 1, tonumber((Call(C_Container.GetContainerNumSlots, bag))) or 0 do
            local info = Call(C_Container.GetContainerItemInfo, bag, slot)
            local id = info and tonumber(info.itemID)
            if id and not seen[id] then
                seen[id] = true
                local _, _, _, _, _, classID, subclass = Call(C_Item.GetItemInfoInstant, id)
                -- (not a consumable nor a healthstone: never a pick (T.QuickKinds), so not read on;
                -- every item read in full made each bag change 5-15 ms, PerfProbe 2026-12-02)
                if classID == 0 or T.HEALTHSTONES[id] then
                    local name, _, quality, ilvl, reqLevel = Call(C_Item.GetItemInfo or GetItemInfo, id)
                    -- (not known yet: its info will come; only that one calls for a new scan)
                    if not name then missing[id] = true end
                    local item = { id = id, name = name, classID = classID, subclass = subclass,
                        spell = Call(C_Item.GetItemSpell or GetItemSpell, id), quality = quality, ilvl = ilvl,
                        reqLevel = reqLevel, usable = Call(C_Item.IsUsableItem, id) and true or false }
                    local kinds = T.QuickKinds(item)
                    if kinds then
                        if kinds.food then item.buff = BuffFood(id) end
                        items[#items + 1] = item
                    end
                elseif classID == 12 and Call(C_Item.GetItemSpell or GetItemSpell, id) then
                    bagQuests[#bagQuests + 1] = { id = id, usable = Call(C_Item.IsUsableItem, id) and true or false }
                end
            end
        end
    end
    return items, bagQuests
end

-- The quest log's own items (the ones the quest tracker shows), as QuestOrder
-- wants them; a finished quest's only when the game still shows it
function Q.QuestLog()
    local list, log, special = {}, C_QuestLog, rawget(_G, "GetQuestLogSpecialItemInfo")
    if not (log and log.GetNumQuestLogEntries and special) then return list end
    for i = 1, tonumber((Call(log.GetNumQuestLogEntries))) or 0 do
        local info = Call(log.GetInfo, i)
        local quest = info and not info.isHeader and info.questID
        local link, _, _, showComplete = nil, nil, nil, nil
        if quest then link, _, _, showComplete = Call(special, i) end
        local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
        if id then
            local complete = Call(log.IsComplete, quest) and true or false
            if not complete or showComplete then
                local d, here = Call(log.GetDistanceSqToQuest, quest)
                list[#list + 1] = { id = id, quest = true, complete = complete, dist = here and tonumber(d) or nil }
            end
        end
    end
    return list
end

local nearby = 0              -- quest log items on this map (two or more: the nearest is checked as you move)

-- The quest item pick: { id, ... }
local function QuestPick()
    local items = Q.QuestLog()
    nearby = 0
    for _, item in ipairs(items) do if item.dist then nearby = nearby + 1 end end
    for _, item in ipairs(bagQuests) do items[#items + 1] = item end
    return T.QuestOrder(items)
end

local function Same(a, b)
    if #a ~= #b then return false end
    for i = 1, #a do if a[i] ~= b[i] then return false end end
    return true
end

local function ApplyAll()
    for _, m in ipairs({ ns.Keys, ns.Touch, ns.Gestures, ns.SlotMacros }) do
        if m and m.Apply then pcall(m.Apply) end
    end
    if ns.Touch and ns.Touch.RefreshPreview then pcall(ns.Touch.RefreshPreview) end
end

-- Picks the best items again; re-applies the binders when a pick changed
function Q.Refresh()
    if InCombat() then pending = true; return false end
    pending = false
    local items, level = Q.Scan(), tonumber((Call(UnitLevel, "player")))
    local changed = not scanned
    for _, key in ipairs({ "food", "drink", "health", "mana" }) do
        local ids = T.QuickOrder(key, items, level)
        if not (picks[key] and Same(picks[key], ids)) then changed = true end
        picks[key] = ids
    end
    scanned = true
    local quest = QuestPick()
    if quest[1] ~= (picks.quest and picks.quest[1]) then changed = true end
    picks.quest = quest
    -- (the pole swap: its macro follows the bags and the hands)
    local fish = Q.FishMacro()
    if fish ~= picks.fish then changed = true end
    picks.fish = fish
    if changed then ApplyAll() end
    return changed
end

-- The quest item only (quests and places change, the bags don't): the first
-- pick only matters, so only a new first item re-applies the binders
function Q.RefreshQuest()
    if InCombat() then pending = true; return false end
    if not scanned then return Q.Refresh() end
    local quest = QuestPick()
    local changed = quest[1] ~= (picks.quest and picks.quest[1])
    picks.quest = quest
    if changed then ApplyAll() end
    return changed
end

function Q.Picks(key) return picks[key] end

-- The pole swap's macro (MimezuFishing.lua, shared with Halo); in combat the last one
function Q.FishMacro()
    local lib = _G.MimezuFishing
    if InCombat() or not (lib and lib.Macro) then return picks.fish end
    local ok, text = pcall(lib.Macro)
    return ok and text or nil
end

-- The macro a key runs now (the binders' lookup.quick)
function Q.Macro(key)
    if key == "fish" then
        if not InCombat() then picks.fish = Q.FishMacro() end
        return picks.fish
    end
    if not scanned and not InCombat() then
        scanned = true   -- (the first scan: no re-apply, the binder asking is applying)
        local items, level = Q.Scan(), tonumber((Call(UnitLevel, "player")))
        for _, k in ipairs({ "food", "drink", "health", "mana" }) do picks[k] = T.QuickOrder(k, items, level) end
        picks.quest = QuestPick()
    end
    return T.QuickMacro(key, picks[key])
end
Sh.lookup.quick = Q.Macro

-- name, icon for a key: the item picked (or the slot's trinket), else the
-- key's label and icon; empty: its "none" word
function Q.Look(key)
    local q = T.QUICK_BY_KEY[key]
    if not q then return key end
    if q.slot then
        local id = Call(GetInventoryItemID, "player", q.slot)
        if not id then return q.none, q.icon end
        local name = Call(C_Item.GetItemNameByID, id) or Call(GetItemInfo, id)
        return name or q.label, Call(GetInventoryItemTexture, "player", q.slot) or q.icon
    end
    if q.run then return q.label, q.icon end
    if q.swap then
        local lib = _G.MimezuFishing
        if lib and lib.Look then
            local ok, name, icon = pcall(lib.Look)
            if ok then return name, icon or q.icon end
        end
        return q.label, q.icon
    end
    local id = picks[key] and picks[key][1]
    if not id then return q.none, q.icon end
    local name = Call(C_Item.GetItemNameByID, id) or Call(GetItemInfo, id)
    local icon = Call(C_Item.GetItemIconByID, id) or Call(GetItemIcon, id)
    return name or q.label, icon or q.icon
end

local events = CreateFrame("Frame")
for _, event in ipairs({ "PLAYER_LOGIN", "BAG_UPDATE_DELAYED", "PLAYER_REGEN_ENABLED", "PLAYER_LEVEL_UP",
    "GET_ITEM_INFO_RECEIVED", "PLAYER_EQUIPMENT_CHANGED", "QUEST_LOG_UPDATE", "ZONE_CHANGED", "ZONE_CHANGED_NEW_AREA" }) do
    pcall(events.RegisterEvent, events, event)
end
local QUEST_EVENTS = { QUEST_LOG_UPDATE = true, ZONE_CHANGED = true, ZONE_CHANGED_NEW_AREA = true }
local wait, questWait = 0, false
events:SetScript("OnEvent", function(_, event, itemID)
    if event == "PLAYER_REGEN_ENABLED" and not pending then return end
    -- (the quest log updates in bursts: the quest item once, a moment later)
    if QUEST_EVENTS[event] then
        if questWait then return end
        questWait = true
        C_Timer.After(1, function() questWait = false; Q.RefreshQuest() end)
        return
    end
    -- (the hands changed in combat: the pole swap's macro after it)
    if event == "PLAYER_EQUIPMENT_CHANGED" and InCombat() then pending = true; return end
    -- (item info arrives in bursts, mostly for others' items: only ours that
    -- were missing, once, a moment later)
    if event == "GET_ITEM_INFO_RECEIVED" then
        if not missing[tonumber(itemID) or 0] then return end
        missing[tonumber(itemID)] = nil
        if wait > 0 then return end
        wait = 1
        C_Timer.After(1, function() wait = 0; Q.Refresh() end)
        return
    end
    Q.Refresh()
end)

-- (two quests with items on this map: the nearest one's, checked as you move)
if C_Timer and C_Timer.NewTicker then
    C_Timer.NewTicker(3, function() if nearby > 1 then Q.RefreshQuest() end end)
end
