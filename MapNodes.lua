-- GatherMate's nodes on OpenMap's controller view (its PadView.lua, Options' padView).
--
-- That view draws OpenMap's map over Blizzard's and makes Blizzard's canvas see-through, so whatever
-- GatherMate puts on Blizzard's map is there, unseen. The view does show other addons' HereBeDragons
-- icons: it reads each "HereBeDragons...-Pins-2.0" library's worldmapPins (icon -> data) and places those
-- icons itself. So this is such a library of our own, holding only that table: GatherMate's nodes, one
-- icon each, for the zones of the continent Blizzard's map is on. Nothing is put on Blizzard's map (the
-- library has no map provider), so the Gamepad UI's own code stays clean. Kept here, not in GatherMate,
-- so it outlives a GatherMate update. Only while the Gamepad UI and OpenMap's controller view are on.
local _, ns = ...
local O = {}
ns.MapNodes = O

O.LIB = "HereBeDragons-GamepadCompanion-Pins-2.0"   -- (OpenMap looks for ^HereBeDragons.*%-Pins%-2%.0$)

-- the continent a map is on (itself if it is one); nil for the world, the cosmos, or none.
-- getInfo is C_Map.GetMapInfo; types Enum.UIMapType
function O.Continent(mapID, getInfo, types)
    local guard = 0
    while mapID and mapID > 0 and guard < 10 do
        guard = guard + 1
        local info = getInfo(mapID)
        if not info then return nil end
        if info.mapType == types.Continent then return mapID end
        if info.mapType == types.World or info.mapType == types.Cosmic then return nil end
        mapID = info.parentMapID
    end
    return nil
end

-- the nodes GatherMate shows in these zones, as it filters them for its own world map:
-- { { zone = uiMapID, x = 0..1, y = 0..1, nodeID, kind }, ... }
function O.Collect(gm, zones)
    local out = {}
    local profile = gm and gm.db and gm.db.profile
    if not (profile and profile.showWorldMap) or type(gm.db_types) ~= "table" then return out end
    for _, zone in ipairs(zones) do
        local dbZone = gm.phasing and gm.phasing[zone] or zone
        for _, kind in pairs(gm.db_types) do
            if not gm.Visible or gm.Visible[kind] then
                for coord, nodeID in gm:GetNodesForZone(dbZone, kind) do
                    local x, y = gm:DecodeLoc(coord)
                    out[#out + 1] = {
                        zone = zone, x = x, y = y, kind = kind,
                        nodeID = gm.nodeIDReplacementMap and gm.nodeIDReplacementMap[nodeID] or nodeID,
                    }
                end
            end
        end
    end
    return out
end

-- Game wiring ------------------------------------------------------------------
local LibStub = _G.LibStub      -- (GatherMate's and OpenMap's: Companion carries none)
if not CreateFrame or not LibStub then return end

local lib = LibStub:NewLibrary(O.LIB, 1)
if not lib then return end
lib.worldmapPins = {}           -- icon -> { uiMapID, worldMapShowFlag, instanceID, x, y }: what OpenMap reads

local SCAN_EVERY = 0.5          -- seconds between looks at the map while it's up
local SIZE = 12                 -- GatherMate's world map icon, before its scale

local pool, used = {}, 0
local holder                    -- (hidden: the icons' parent when OpenMap hasn't got them)
local tip
local lastKey, dirty = nil, true
local wait = 0

local function GatherMate()
    local ace = LibStub("AceAddon-3.0", true)
    return ace and ace:GetAddon("GatherMate2", true)
end

local function GamepadUI()
    return InputUtil and InputUtil.IsGamepadUIEnabled and InputUtil.IsGamepadUIEnabled() and true or false
end

-- OpenMap's controller view chosen (its setting: off by default) and the Gamepad UI on
local function Wanted()
    local w = _G.OpenMapAPI and type(_G.OpenMapDB) == "table" and _G.OpenMapDB.worldmap
    return type(w) == "table" and w.padView == true and GamepadUI()
end

local function ShowTip(icon)
    if not (icon.title and tip) then return end
    local x = icon:GetCenter()
    local mid = UIParent:GetCenter()
    tip:SetOwner(icon, x and mid and x > mid and "ANCHOR_LEFT" or "ANCHOR_RIGHT")
    local c = icon.color
    if c then tip:SetText(icon.title, c.Red, c.Green, c.Blue) else tip:SetText(icon.title) end
    tip:Show()
end

local function HideTip()
    if tip then tip:Hide() end
end

local function Icon(i)
    local icon = pool[i]
    if icon then return icon end
    holder = holder or CreateFrame("Frame")
    holder:Hide()
    -- (made with no parent, then placed: as GatherMate's own pad icons)
    icon = CreateFrame("Frame")
    icon:SetParent(holder)
    icon:Hide()
    icon:EnableMouse(false)     -- (OpenMap's view finds icons near its cursor itself)
    icon.texture = icon:CreateTexture(nil, "OVERLAY")
    icon.texture:SetAllPoints()
    icon:SetScript("OnEnter", ShowTip)
    icon:SetScript("OnLeave", HideTip)
    pool[i] = icon
    return icon
end

local function Clear()
    wipe(lib.worldmapPins)
    for i = 1, used do
        local icon = pool[i]
        icon:Hide()
        icon:SetParent(holder)
    end
    used = 0
    HideTip()
end

local function Zones(continent, mapID)
    local zones = {}
    if continent then
        local ok, kids = pcall(C_Map.GetMapChildrenInfo, continent, Enum.UIMapType.Zone, true)
        for _, kid in ipairs(ok and kids or {}) do zones[#zones + 1] = kid.mapID end
    elseif mapID then
        zones[1] = mapID
    end
    return zones
end

local function Build(gm, continent, mapID)
    Clear()
    local nodes = O.Collect(gm, Zones(continent, mapID))
    local profile = gm.db.profile
    local size = SIZE * (tonumber(profile.scale) or 1)
    local alpha = tonumber(profile.alpha) or 1
    local textures = gm.nodeTextures or {}
    local colors = profile.trackColors or {}
    local HBD = LibStub("HereBeDragons-2.0", true)
    for i, node in ipairs(nodes) do
        local icon = Icon(i)
        icon:SetSize(size, size)
        icon:SetAlpha(alpha)
        icon.texture:SetTexture(textures[node.kind] and textures[node.kind][node.nodeID])
        icon.title = gm:GetNameForNode(node.kind, node.nodeID)
        icon.color = colors[node.kind]
        -- where it is: the zone's map point (percent, as Questie's icons give it), and its world point
        -- for a zone OpenMap's stitched map has no rectangle for
        icon.UiMapID, icon.x, icon.y = node.zone, node.x * 100, node.y * 100
        local data = { uiMapID = node.zone, worldMapShowFlag = 0 }
        if HBD then
            local wx, wy, instance = HBD:GetWorldCoordinatesFromZone(node.x, node.y, node.zone)
            data.x, data.y, data.instanceID = wx, wy, instance
        end
        lib.worldmapPins[icon] = data
        used = i
    end
end

local function Look()
    local gm = GatherMate()
    local map = _G.WorldMapFrame
    if not (gm and gm.db and map and Wanted()) then
        if used > 0 then Clear() end
        lastKey = nil
        return
    end
    local mapID = map:GetMapID()
    local continent = O.Continent(mapID, C_Map.GetMapInfo, Enum.UIMapType)
    if not continent then
        continent = O.Continent(C_Map.GetBestMapForUnit("player"), C_Map.GetMapInfo, Enum.UIMapType)
    end
    local key = tostring(continent or mapID) .. (gm.db.profile.showWorldMap and "+" or "-")
    if key == lastKey and not dirty then return end
    lastKey, dirty = key, false
    Build(gm, continent, mapID)
end

local shown = false
local driver = CreateFrame("Frame")
driver:SetScript("OnUpdate", function(_, elapsed)
    local map = _G.WorldMapFrame
    if not (map and map:IsVisible()) then shown = false return end
    -- (the map opened: built again, for what GatherMate shows changed while it was shut: its
    -- tracking, its filters. Its own world map refresh has run by now, its Visible set)
    if not shown then shown, dirty, wait = true, true, 0 end
    wait = wait - elapsed
    if wait > 0 then return end
    wait = SCAN_EVERY
    pcall(Look)
end)

-- GatherMate's nodes or settings changed: built again on the next look
driver:RegisterEvent("PLAYER_LOGIN")
driver:SetScript("OnEvent", function()
    -- (our own tooltip, not GameTooltip: the Gamepad UI reads that one; made now, not with the map open)
    tip = CreateFrame("GameTooltip", "GamepadCompanionMapNodeTip", UIParent, "GameTooltipTemplate")
    local events = LibStub("AceEvent-3.0", true)
    if not (events and GatherMate()) then return end
    local owner = {}
    local function Changed() dirty = true end
    for _, message in ipairs({ "GatherMate2NodeAdded", "GatherMate2NodeDeleted", "GatherMate2ConfigChanged", "GatherMate2Cleanup" }) do
        events.RegisterMessage(owner, message, Changed)
    end
end)
