-- Auctionator's Selling tab on the pad: the price's steps, the quantity's range, and the wiring
-- (hooks on the tab, A on an item selects it and waits on Post, L2 / R2 step the price lists).
-- lua5.1 tests/AuctionatorPad.lua <addon folder>
local root = arg[1] or "."
local failures, checks = 0, 0
local function check(ok, label)
    checks = checks + 1
    if not ok then failures = failures + 1; io.write("FAIL: " .. label .. "\n") end
end
local function eq(a, b, label) check(a == b, label .. " (got " .. tostring(a) .. ", want " .. tostring(b) .. ")") end

-- Game stubs
local frames = {}
CreateFrame = function()
    local f = { scripts = {} }
    function f:RegisterEvent() end
    function f:SetScript(n, fn) self.scripts[n] = fn end
    frames[#frames + 1] = f
    return f
end
local later = {}
C_Timer = { After = function(_, fn) later[#later + 1] = fn end }
local function RunLater() local l = later; later = {}; for _, fn in ipairs(l) do fn() end end
local closed = false
C_AuctionHouse = { CloseAuctionHouse = function() closed = true end }

local ns = {}
assert(loadfile(root .. "/AuctionatorPad.lua"))("GamepadCompanion", ns)
local AP = ns.AuctionatorPad

-- Steps ------------------------------------------------------------------------------------------
eq(AP.Step(4500), 100, "45s steps by 1s")
eq(AP.Step(125000), 10000, "12g 50s steps by 1g")
eq(AP.Step(99), 1, "under a silver: a copper")
eq(AP.Step(1000000), 100000, "100g steps by 10g")
eq(AP.NudgePrice(4500, -1), 4400, "45s down: 44s")
eq(AP.NudgePrice(4550, 1), 4700, "45s 50c up: onto the grid, 47s")
eq(AP.NudgePrice(10000, -1), 9000, "1g down: 90s")
eq(AP.NudgePrice(1, -1), 1, "never under a copper")
eq(AP.NudgePrice(0, 1), 1, "from nothing: a copper")
eq(AP.NudgeQuantity(5, 1, 20), 6, "one more")
eq(AP.NudgeQuantity(20, 1, 20), 20, "not past the most")
eq(AP.NudgeQuantity(1, -1, 20), 1, "not under one")

-- Wiring -------------------------------------------------------------------------------------------
local function Button(parent)
    local b = { parent = parent, shown = true, enabled = true, clicks = 0 }
    function b:GetParent() return self.parent end
    function b:IsShown() return self.shown end
    function b:IsVisible() return self.shown end
    function b:IsEnabled() return self.enabled end
    function b:Click() self.clicks = self.clicks + 1; if self.onClick then self.onClick() end end
    function b:HookScript(_, fn) self.onClick = fn end
    return b
end
local sell = Button(nil)
sell.BagListing = Button(sell)
local item = Button(sell.BagListing); item.itemInfo = { itemLink = "|Hitem:2772|h" }
local sale = Button(sell); sell.SaleItemFrame = sale
sale.PostButton = Button(sale); sale.PostButton.enabled = false
local price, qty = 4500, 5
sale.Price = Button(sale); function sale.Price:GetAmount() return price end; function sale.Price:SetAmount(v) price = v end
sale.Quantity = Button(sale); function sale.Quantity:GetNumber() return qty end; function sale.Quantity:SetNumber(v) qty = v end
function sale:GetPostLimit() return 6 end
sale.Icon = Button(sale)
sell.CurrentPricesListing = { HeaderContainer = {} }
local c = Button(sell); sell.PricesTabsContainer = c
c.CurrentPricesTab, c.PriceHistoryTab, c.YourHistoryTab = Button(c), Button(c), Button(c)
AuctionatorSellingFrame = sell

local opts, handle
MimezuPad = {
    Attach = function(_, o) opts = o; handle = { awake = true, HasPad = function() return true end,
        Set = function(self, ctl) self.focus = ctl end }; return handle end,
    Within = function(f, r) while f do if f == r then return true end; f = f.GetParent and f:GetParent() end; return false end,
    Collect = function() return { item } end,
    Center = function() return 10, 20 end,
    First = function(points) return points[1] and points[1][3] end,
}
frames[1].scripts.OnEvent(frames[1], "AUCTION_HOUSE_SHOW")
check(opts ~= nil, "attached when the auction house opens")
check(sell.CurrentPricesListing.HeaderContainer.padSkip and sale.Icon.padSkip, "headers and the chosen icon skipped")
eq(opts.first(), item, "the ring starts on the bag's first item")
sale.Price.padNudge(-1)
eq(price, 4400, "left on Price: a step down")
sale.Quantity.padNudge(1); sale.Quantity.padNudge(1)
eq(qty, 6, "right on Quantity: up to the most")
-- A on an item: selected, and Post once it lights
handle.focus = item
eq(opts.own("PAD1"), true, "A on an item is ours")
eq(item.clicks, 1, "the item clicked")
check(handle.focus == item, "Post not lit yet: the ring stays")
sale.PostButton.enabled = true
RunLater()
eq(handle.focus, sale.PostButton, "Post lit: the ring waits on it")
eq(opts.own("PAD1"), false, "A on Post: the library clicks it")
eq(opts.own("PAD2"), false, "B: the library's")
-- L2 / R2
eq(opts.hasGroups(), true, "three price lists")
opts.groups(1)
eq(c.PriceHistoryTab.clicks, 1, "R2: History")
opts.groups(1)
eq(c.YourHistoryTab.clicks, 1, "R2 again: Yours")
opts.groups(1)
eq(c.CurrentPricesTab.clicks, 1, "and round to Current")
-- B on the page: the game's own B closes the auction house (never closed from our code)
local kind, typing = "page", nil
function handle:Scope() return {}, kind end
function handle:TypingBox() return typing end
eq(opts.busy("PAD2"), true, "B on the page: passed on to the game")
eq(opts.busy("PAD1"), false, "A: ours")
eq(opts.busy(nil), false, "the poll (no button): not busy")
kind = "menu"
eq(opts.busy("PAD2"), false, "B in a menu: the ring closes the menu")
kind, typing = "page", {}
eq(opts.busy("PAD2"), false, "B while typing: the box lets go")
typing, handle.editing = nil, true
eq(opts.busy("PAD2"), false, "B while a row is edited: the edit ends")
handle.editing = nil
opts.close()
eq(closed, false, "never closed from our code")

io.write(("AuctionatorPad: %d checks, %d failures\n"):format(checks, failures))
if failures > 0 then os.exit(1) end
