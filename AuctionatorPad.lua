-- Auctionator's Selling tab on the pad (MimezuPad, the ring every Mimezu window has). Out of
-- combat, as the library is. Auctionator's frames get the library's hooks (fields it reads),
-- every click is Auctionator's own button's, and its switched buttons wait while Blizzard's pad
-- cursor is on them (the stuck pad, below).
--
--   D-pad     the bag's items, the sale panel, the price list (spatial)
--   A         pick: an item is selected and the ring waits on Post (once its price is in);
--             a price row takes its price; Post posts
--   left/right on Price: a step up or down (a tenth of its first figure: 45s by 1s, 12g by 1g);
--             on Quantity: one more or less (1 to the most it can post)
--   L2 / R2   the price lists: Current, History, Yours
--   B         closes the auction house: the press passes on to the game's own B (the auction
--             house closed from addon code runs Blizzard's pad hand-back tainted: the pad
--             stuck until /reload, 2026-11-30)
local _, ns = ...
local AP = {}
ns.AuctionatorPad = AP

-- B passes on to the game: on the page itself (no typing, no row being edited, no menu,
-- dialog or popup of the ring's own to go back from first)
function AP.GameCloses(button, kind, typing, editing)
    return button == "PAD2" and kind == "page" and not typing and not editing
end

---------------------------------------------------------------------------
-- Pure: the price's step and the quantity's range (tests/AuctionatorPad.lua)
---------------------------------------------------------------------------
-- A price's step: a tenth of its leading figure, at least 1 copper
function AP.Step(price)
    price = math.floor(tonumber(price) or 0)
    if price < 100 then return 1 end
    return math.floor(10 ^ math.floor(math.log10 and math.log10(price) or (math.log(price) / math.log(10))) / 10)
end

-- The price one step that way, on the step's grid, never under 1 copper
function AP.NudgePrice(price, dir)
    price = math.max(0, math.floor(tonumber(price) or 0))
    if price == 0 then return dir > 0 and 1 or 0 end
    local step = AP.Step(price)
    local new = math.floor((price + dir * step) / step + 0.5) * step
    if new == price then new = price + dir * step end
    return math.max(1, new)
end

function AP.NudgeQuantity(n, dir, most)
    n = math.floor(tonumber(n) or 0) + dir
    most = math.max(1, math.floor(tonumber(most) or 1))
    if n < 1 then n = 1 end
    if n > most then n = most end
    return n
end

---------------------------------------------------------------------------
-- The stuck pad (2026-12-06: trace TAINT READ, docs/PAD-HANDBACK-TAINT.md)
-- Blizzard's pad cursor hooks OnEnable / OnDisable on the button it sits on and refreshes the
-- bag / mail footers from there, in the caller's taint. Auctionator's Selling OnUpdate switches
-- Post, Max, Skip, Prev every frame: a switch under the cursor ran Blizzard's CreateBindingGroup
-- from Auctionator's code, its group counter went tainted and every binding group after it was
-- born tainted (jump, Interact dead until /reload). So a switch of one of Auctionator's own
-- buttons waits while Blizzard's cursor is on it and lands once the cursor leaves; a held "off"
-- button ignores its clicks, as a disabled one does.
---------------------------------------------------------------------------
AP.held = {} -- button -> the state it waits for

-- What a switch does now: "same" (nothing to do), "hold" (the cursor is on it) or "apply"
function AP.Switch(on, enabled, under)
    if (not not on) == (not not enabled) then return "same" end
    return under and "hold" or "apply"
end

-- Wraps one button's Enable / Disable / SetEnabled and its OnClick. under(button): Blizzard's
-- cursor is on it; onHold(button, on): a switch is held. False if already wrapped or no button.
function AP.Guard(b, under, onHold)
    if type(b) ~= "table" or rawget(b, "padHold") then return false end
    local enable, disable = b.Enable, b.Disable
    if type(enable) ~= "function" or type(disable) ~= "function" or type(b.IsEnabled) ~= "function" then
        return false
    end
    local held = AP.held
    local function Set(self, on)
        on = not not on
        local what = AP.Switch(on, self:IsEnabled(), under(self))
        if what == "hold" then
            if held[self] ~= on then
                held[self] = on
                if onHold then onHold(self, on) end
            end
            return
        end
        held[self] = nil
        if what == "apply" then
            if on then enable(self) else disable(self) end
        end
    end
    b.padHold = Set
    b.Enable = function(self) Set(self, true) end
    b.Disable = function(self) Set(self, false) end
    b.SetEnabled = function(self, on) Set(self, on) end
    local click = type(b.GetScript) == "function" and b:GetScript("OnClick")
    if click then
        b:SetScript("OnClick", function(self, ...)
            if held[self] == false then return end
            return click(self, ...)
        end)
    end
    return true
end

-- Lands each held switch whose button the cursor has left; true while some still wait
function AP.Release(under)
    local waiting = false
    for b, on in pairs(AP.held) do
        if under(b) then waiting = true else b.padHold(b, on) end
    end
    return waiting
end

-- Auctionator's buttons its own code switches: { mixin, one of its methods (to know the frame),
-- the buttons' keys }. Blizzard's own buttons (its Post, its Buy) are never wrapped: Blizzard's
-- code would call ours.
AP.TARGETS = {
    { "AuctionatorSaleItemMixin", "UpdatePostButtonState", { "PostButton", "MaxButton", "SkipButton", "PrevButton" } },
    { "AuctionatorUndercutScanMixin", "CancelNextAuction", { "StartScanButton", "CancelNextButton" } },
    { "AuctionatorShoppingItemMixin", "OnFinishedClicked", { "Finished" } },
    { "AuctionatorShoppingTabSearchOptionsMixin", "OnListExpanded", { "AddToListButton" } },
    { "AuctionatorBuyCommodityFrameTemplateMixin", "ReceiveEvent", { "DetailsContainer.BuyButton" } },
}

-- Wraps the target buttons of frame f, if f is one of the targets' frames; the count wrapped
function AP.GuardFrame(f, env, under, onHold)
    local n = 0
    if type(f) ~= "table" then return n end
    for _, t in ipairs(AP.TARGETS) do
        local mixin = env[t[1]]
        local method = type(mixin) == "table" and mixin[t[2]]
        if method and rawget(f, t[2]) == method then
            for _, path in ipairs(t[3]) do
                local b = f
                for key in path:gmatch("[^.]+") do b = type(b) == "table" and rawget(b, key) or nil end
                if AP.Guard(b, under, onHold) then n = n + 1 end
            end
        end
    end
    return n
end

-- Every Auctionator-owned root frame whose child buttons are safe to guard (never Blizzard's)
AP.ROOTS = {
    "AuctionatorSellingFrame",
    "AuctionatorShoppingFrame",
    "AuctionatorCancellingFrame",
    "AuctionatorBuyItemFrame",
    "AuctionatorBuyCommodityFrame",
    "AuctionatorCraftingInfoProfessionsFrame",
}

-- Walk an Auctionator-owned subtree, guarding every button (never Blizzard's own buttons)
function AP.GuardTree(root, under, onHold, seen)
    seen = seen or {}
    local n = 0
    local function Visit(f)
        if type(f) ~= "table" or seen[f] then return end
        seen[f] = true
        if type(f.IsForbidden) == "function" then
            local ok, forb = pcall(f.IsForbidden, f)
            if ok and forb then return end
        end
        local isBtn = type(f.GetObjectType) == "function" and pcall(f.GetObjectType, f) and f:GetObjectType() == "Button"
        if isBtn or (type(f.Enable) == "function" and type(f.Disable) == "function" and type(f.IsEnabled) == "function") then
            if AP.Guard(f, under, onHold) then n = n + 1 end
        end
        if type(f.GetChildren) == "function" then
            local kids = { f:GetChildren() }
            for i = 1, #kids do Visit(kids[i]) end
        end
    end
    Visit(root)
    return n
end

---------------------------------------------------------------------------
-- The game
---------------------------------------------------------------------------
if not CreateFrame then return AP end


local function Call(f, method, ...)
    if f and type(f[method]) == "function" then
        local ok, a = pcall(f[method], f, ...)
        if ok then return a end
    end
end

local attached, pad

-- The bag's item buttons (an item's button carries its itemInfo)
local function IsItem(control, sell)
    return type(control) == "table" and rawget(control, "itemInfo") ~= nil
        and MimezuPad.Within(control, sell.BagListing)
end

-- The top-left item of the bag, the ring's start
local function FirstItem(sell)
    local points = {}
    for _, c in ipairs(MimezuPad.Collect(sell.BagListing, {})) do
        if IsItem(c, sell) then
            local x, y = MimezuPad.Center(c)
            if x then points[#points + 1] = { x, y, c } end
        end
    end
    return MimezuPad.First(points)
end

-- After a pick: the ring goes to Post once Auctionator has the price (Post enabled), for 3 s
local function WaitForPost(sale)
    local post, tries = sale.PostButton, 0
    local function Try()
        if not (pad and pad:HasPad()) then return end
        if post and post:IsVisible() and post:IsEnabled() then pad:Set(post); return end
        tries = tries + 1
        if tries < 30 and C_Timer and C_Timer.After then C_Timer.After(0.1, Try) end
    end
    Try()
end

local function Attach(sell)
    local sale = sell.SaleItemFrame
    if not (sale and sell.BagListing) then return end
    attached = true

    -- (the lists' column headers sort with the mouse; the chosen item's icon only clears it)
    for _, key in ipairs({ "CurrentPricesListing", "HistoricalPriceListing", "PostingHistoryListing" }) do
        local list = sell[key]
        if list and list.HeaderContainer then list.HeaderContainer.padSkip = true end
    end
    if sale.Icon then sale.Icon.padSkip = true end

    -- Price and Quantity: one stop each, left / right change them
    if sale.Price then
        sale.Price.padNudge = function(dir)
            sale.Price:SetAmount(AP.NudgePrice(Call(sale.Price, "GetAmount"), dir))
        end
    end
    if sale.Quantity then
        sale.Quantity.padNudge = function(dir)
            local most = Call(sale, "GetPostLimit") or 1
            sale.Quantity:SetNumber(AP.NudgeQuantity(Call(sale.Quantity, "GetNumber"), dir, most))
        end
    end

    -- An item's tooltip, as the mouse shows it
    sell.BagListing.padTip = function(control, shown)
        if not GameTooltip then return end
        if not shown then
            if GameTooltip:GetOwner() == control then GameTooltip:Hide() end
            return
        end
        local info = rawget(control, "itemInfo")
        local link = type(info) == "table" and info.itemLink
        if not link then return end
        GameTooltip:SetOwner(control, "ANCHOR_RIGHT")
        GameTooltip:SetHyperlink(link)
        GameTooltip:Show()
    end

    -- L2 / R2: the three price lists
    local container = sell.PricesTabsContainer
    local tabs = container and { container.CurrentPricesTab, container.PriceHistoryTab, container.YourHistoryTab } or {}
    local current = 1
    for i, tab in ipairs(tabs) do
        if tab.HookScript then tab:HookScript("OnClick", function() current = i end) end
        tab.padSkip = true
    end
    local function Shown()
        local list = {}
        for i, tab in ipairs(tabs) do if tab:IsShown() then list[#list + 1] = i end end
        return list
    end

    pad = MimezuPad.Attach(sell, {
        own = function(button)
            if button ~= "PAD1" or not pad.awake then return false end
            local focus = pad.focus
            if not IsItem(focus, sell) then return false end
            focus:Click("LeftButton")
            WaitForPost(sale)
            return true
        end,
        groups = function(dir)
            local list = Shown()
            if #list < 2 then return false end
            local at = 1
            for k, i in ipairs(list) do if i == current then at = k end end
            local tab = tabs[list[(at - 1 + dir) % #list + 1]]
            tab:Click()
            return true
        end,
        hasGroups = function() return #Shown() >= 2 end,
        -- (B on the page: the game's own, never ours)
        busy = function(button)
            if not (button and pad) then return false end
            local _, kind = pad:Scope()
            return AP.GameCloses(button, kind, pad:TypingBox(), pad.editing)
        end,
        close = function() end,
        first = function() return FirstItem(sell) end,
        footer = { sell, "BOTTOMLEFT", 8, 6 },
        words = { PADTRIGGERS = "Prices" },
    })
    AP.pad = pad
end

-- Auctionator makes its tabs when the auction house first opens
local events = CreateFrame("Frame")
pcall(events.RegisterEvent, events, "AUCTION_HOUSE_SHOW")
events:SetScript("OnEvent", function()
    if attached or type(MimezuPad) ~= "table" or type(MimezuPad.Attach) ~= "function" then return end
    local function Try()
        local sell = _G.AuctionatorSellingFrame
        if sell and not attached then Attach(sell) end
    end
    Try()
    -- (Auctionator may build its tabs a frame later)
    if not attached and C_Timer and C_Timer.After then C_Timer.After(0, Try) end
end)

-- Blizzard's pad cursor on that button (the very test its OnEnable / OnDisable hook makes)
local function Under(b)
    local nav = _G.SmartNavigation
    return type(nav) == "table" and rawget(nav, "currentButton") == b
end

local release = CreateFrame("Frame")
release:Hide()
release:SetScript("OnUpdate", function(self)
    if not AP.Release(Under) then self:Hide() end
end)

local heldTraced
local function OnHold(b, on)
    release:Show()
    if heldTraced then return end
    heldTraced = true
    local keys = ns.Keys
    if keys and keys.Trace then
        local name = (b.GetName and b:GetName()) or (b.GetParentKey and b:GetParentKey()) or "?"
        keys.Trace(("HELD %s %s: Blizzard's pad cursor on it (the stuck pad's switch, kept out)"):format(
            tostring(name), on and "on" or "off"), "errors")
    end
end

-- Every frame under f (once each)
local function Walk(f, seen)
    if type(f) ~= "table" or seen[f] then return end
    seen[f] = true
    AP.GuardFrame(f, _G, Under, OnHold)
    if type(f.GetChildren) == "function" then
        local kids = { f:GetChildren() }
        for i = 1, #kids do Walk(kids[i], seen) end
    end
end

local function GuardAll()
    local seen = {}
    for _, name in ipairs(AP.ROOTS) do
        local root = _G[name]
        if root then AP.GuardTree(root, Under, OnHold, seen) end
    end
    if _G.AuctionHouseFrame then Walk(_G.AuctionHouseFrame, seen) end
end

-- (Auctionator builds several tabs lazily on first view: scan while AH or Professions is open)
local ticker
local guard = CreateFrame("Frame")
pcall(guard.RegisterEvent, guard, "AUCTION_HOUSE_SHOW")
pcall(guard.RegisterEvent, guard, "AUCTION_HOUSE_CLOSED")
pcall(guard.RegisterEvent, guard, "TRADE_SKILL_SHOW")
pcall(guard.RegisterEvent, guard, "TRADE_SKILL_CLOSE")
guard:SetScript("OnEvent", function(_, event)
    if event == "AUCTION_HOUSE_CLOSED" or event == "TRADE_SKILL_CLOSE" then
        if ticker then ticker:Cancel(); ticker = nil end
        return
    end
    GuardAll()
    if C_Timer and C_Timer.After then C_Timer.After(0, GuardAll) end
    if C_Timer and C_Timer.NewTicker and not ticker then
        ticker = C_Timer.NewTicker(1, GuardAll)
    end
end)

return AP
