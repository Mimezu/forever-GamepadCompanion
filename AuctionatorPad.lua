-- Auctionator's Selling tab on the pad (MimezuPad, the ring every Mimezu window has). Out of
-- combat, as the library is. Nothing of Auctionator's is changed: its frames get only the
-- library's hooks (fields it reads), and every click is Auctionator's own button's.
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

return AP
