--!strict
--[[
  ShopTests
  Purpose:  Automated checks for the shop: plan prices, no random paid items, bundle contents,
            Bigger Garage lift cap, paid sell bonus never above 2x, Cash Rush stacking time (not
            multiplier), Starter Pack window, what each product grants (duplicate paint becomes a
            ticket, never nothing), codes, premium paints blocked at the cash paint booth.
            Pure: no players, MarketplaceService or DataStores. Runs in Studio on Play when
            Config/Game.RUN_TESTS_IN_STUDIO is true. Output: Output window.
  Doc:      Development guideline, section 12 ("Done when"), 15.2 (Testing); business plan
            "Monetization"
  Uses:     ShopRules, PriceFormula, BuildRules, Progression, Config/Shop, Config/Tools, Config/Economy,
            Config/Audio
  Used by:  Server bootstrap
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Shop = require(Shared.Config.Shop)
local Tools = require(Shared.Config.Tools)
local Economy = require(Shared.Config.Economy)
local ShopRules = require(Shared.ShopRules)
local PriceFormula = require(Shared.PriceFormula)
local BuildRules = require(Shared.BuildRules)
local Types = require(Shared.Types)
local Progression = require(script.Parent.Parent.Lib.Progression)

local failures = 0

local function check(condition: boolean, message: string)
	if not condition then
		failures += 1
		warn(`[Tests] FAIL {message}`)
	end
end

local function near(a: number, b: number): boolean
	return math.abs(a - b) < 1e-6
end

local function testCatalogue()
	-- Business plan "Monetization" prices
	local expectedPasses: { [string]: number } = { BiggerGarage = 149, AutoSearchDrone = 299, VipLot = 499, GarageBundle = 1299 }
	for key, price in expectedPasses do
		local pass = Shop.PassByKey[key]
		check(pass ~= nil and pass.Price == price, `{key} pass costs {price} Robux`)
	end
	check(Shop.ProductByKey.StarterPack.Price == 99, "Starter Pack costs 99 Robux")
	check(Shop.ProductByKey.CashRush.Price == 79, "Cash Rush costs 79 Robux")

	local keys: { [string]: boolean } = {}
	local paintProducts = 0
	for _, product in Shop.Products do
		check(not keys[product.Key], `product key {product.Key} is unique`)
		keys[product.Key] = true
		check(
			product.Kind == "StarterPack" or product.Kind == "CashRush" or product.Kind == "Paint" or product.Kind == "Horn",
			`{product.Key} is a fixed (not random) item`
		)
		if product.Kind == "Paint" then
			paintProducts += 1
			check(product.Price >= 25 and product.Price <= 150, `{product.Key} paint costs 25-150 Robux`)
			check(product.PaintId ~= nil and Shop.PaintById[product.PaintId :: string] ~= nil, `{product.Key} names a paint`)
		end
	end
	check(paintProducts >= 4, "at least 4 premium paints are for sale")

	for _, pass in Shop.Passes do
		local includes: { string } = pass.Includes or {}
		for _, included in includes do
			check(Shop.PassByKey[included] ~= nil, `{pass.Key} includes the real pass {included}`)
		end
	end
	check(Shop.PaintById[Shop.STARTER_PACK_PAINT] ~= nil, "Starter Pack paint exists")
	check(Shop.PaintById[Shop.BUNDLE_PAINT] ~= nil, "Bundle paint exists")
	check(Shop.PaintById[Shop.BUNDLE_PAINT].Price == nil, "Bundle paint is not sold on its own")
	for _, paint in Shop.PremiumPaints do
		check(Tools.PaintById[paint.Id] ~= nil and Tools.PaintById[paint.Id].Premium == true, `{paint.Id} is a premium paint in Tools.PaintById`)
		check(Tools.PaintById[paint.Id].Color == paint.Color, `{paint.Id} keeps its colour`)
	end
	for _, colour in Tools.PaintColours do
		check(not Tools.PaintById[colour.Id].Premium, `{colour.Id} stays a cash colour`)
	end
end

local function testPasses()
	check(ShopRules.HasPass({ GarageBundle = true }, "BiggerGarage"), "the bundle gives Bigger Garage")
	check(ShopRules.HasPass({ GarageBundle = true }, "AutoSearchDrone"), "the bundle gives the drone")
	check(ShopRules.HasPass({ GarageBundle = true }, "VipLot"), "the bundle gives VIP Lot")
	check(not ShopRules.HasPass({ VipLot = true }, "BiggerGarage"), "VIP Lot alone gives no extra lift")
	check(not ShopRules.HasPass(nil, "VipLot"), "no passes table = no pass")
	check(ShopRules.ExtraLifts({}) == 0, "no pass, no extra lift")
	check(ShopRules.ExtraLifts({ BiggerGarage = true }) == 1, "Bigger Garage adds exactly 1 lift")
	for level = 1, Economy.MAX_GARAGE_LEVEL do
		check(
			BuildRules.LiftCap(level, ShopRules.ExtraLifts({ BiggerGarage = true })) == BuildRules.LiftCap(level) + 1,
			`Bigger Garage gives +1 lift above the Lv {level} cap`
		)
	end
end

local function testSellBonus()
	check(ShopRules.PaidSellMultiplier({}, false) == 1, "no paid bonus by default")
	check(ShopRules.PaidSellMultiplier({}, true) == 2, "Cash Rush is 2x")
	check(near(ShopRules.PaidSellMultiplier({ VipLot = true }, false), Shop.VIP_SELL_BONUS), "VIP alone is the small bonus")
	check(ShopRules.PaidSellMultiplier({ VipLot = true }, true) <= 2, "Cash Rush + VIP never above 2x")
	check(ShopRules.PaidSellMultiplier({ GarageBundle = true }, true) <= Shop.PAID_SELL_MULTIPLIER_CAP, "bundle + rush capped")

	-- PriceFormula applies and clamps the paid multiplier
	local project: Types.Project = { VehicleId = "car_hatch", Sockets = {} }
	local parts: { [string]: Types.PartInstance } = {}
	local Vehicles = require(Shared.Config.Vehicles)
	local Items = require(Shared.Config.Items)
	for index, socket in Vehicles.ById.car_hatch.Sockets do
		for _, item in Items.List do
			if item.VehicleId == "car_hatch" and item.Socket == socket then
				local uid = `u{index}`
				parts[uid] = { ItemId = item.Id, Rarity = 2, Condition = 1, HiddenFault = false }
				project.Sockets[socket] = uid
				break
			end
		end
	end
	local function getPart(uid: string)
		return parts[uid]
	end
	local base = PriceFormula.Calculate(project, getPart, 1, 1)
	local rush = PriceFormula.Calculate(project, getPart, 1, 1, 2)
	local silly = PriceFormula.Calculate(project, getPart, 1, 1, 10)
	check(base.Complete and base.Paid == 1, "no paid multiplier by default")
	check(math.abs(rush.Total - base.Total * 2) <= 1, "Cash Rush doubles the sale price")
	check(silly.Paid == Shop.PAID_SELL_MULTIPLIER_CAP, "PriceFormula clamps paid bonus to 2x")
end

local function testCashRush()
	local now = 1000
	local endsAt = ShopRules.ExtendCashRush(nil, now, Shop.CASH_RUSH_SECONDS)
	check(endsAt == now + Shop.CASH_RUSH_SECONDS, "first Cash Rush lasts 15 min")
	check(ShopRules.CashRushSecondsLeft(endsAt, now + 60) == Shop.CASH_RUSH_SECONDS - 60, "time counts down")
	endsAt = ShopRules.ExtendCashRush(endsAt, now + 60, Shop.CASH_RUSH_SECONDS)
	check(endsAt == now + 2 * Shop.CASH_RUSH_SECONDS, "a second Cash Rush adds time")
	for _ = 1, 10 do
		endsAt = ShopRules.ExtendCashRush(endsAt, now, Shop.CASH_RUSH_SECONDS)
	end
	check(endsAt == now + Shop.CASH_RUSH_MAX_SECONDS, "queued Cash Rush time is capped")
	check(ShopRules.CashRushSecondsLeft(endsAt, endsAt + 5) == 0, "Cash Rush ends")
	check(ShopRules.CashRushSecondsLeft(nil, now) == 0, "no Cash Rush = 0 s")
	-- An expired rush doesn't carry over
	check(ShopRules.ExtendCashRush(now - 500, now, 60) == now + 60, "an old rush doesn't add time")
end

local function testStarterPack()
	local now = 100000
	check(ShopRules.StarterPackVisible(false, now - 60, now), "shown in the first 24 h")
	check(not ShopRules.StarterPackVisible(false, now - 25 * 3600, now), "hidden after 24 h")
	check(not ShopRules.StarterPackVisible(true, now - 60, now), "hidden once bought")
	check(ShopRules.StarterPackVisible(false, nil, now), "unknown first join counts as new")
end

local function testGrants()
	local owned: { [string]: boolean } = {}
	local starter = ShopRules.PlanGrant("StarterPack", owned)
	check(starter ~= nil and starter.Cash == Shop.STARTER_PACK_CASH, "Starter Pack gives cash")
	check(starter ~= nil and starter.GoldenPile == Shop.STARTER_PACK_GOLDEN_TICKETS, "Starter Pack gives tickets")
	check(starter ~= nil and starter.Paint == Shop.STARTER_PACK_PAINT and starter.StarterPack, "Starter Pack gives its paint and flag")

	local rush = ShopRules.PlanGrant("CashRush", owned)
	check(rush ~= nil and rush.CashRushSeconds == Shop.CASH_RUSH_SECONDS and rush.Cash == 0, "Cash Rush gives only time")

	local paintKey = `Paint_{Shop.PremiumPaints[1].Id}`
	local paint = ShopRules.PlanGrant(paintKey, owned)
	check(paint ~= nil and paint.Paint == Shop.PremiumPaints[1].Id, "a paint product unlocks its paint")
	owned[Shop.PremiumPaints[1].Id] = true
	local again = ShopRules.PlanGrant(paintKey, owned)
	check(again ~= nil and again.Paint == nil and again.GoldenPile > 0, "a duplicate paint gives a ticket, not nothing")
	check(ShopRules.PlanGrant("NoSuchThing", owned) == nil, "unknown product grants nothing (receipt not processed)")

	-- "Buying each product 3 times in a row gives exactly 3 grants" (12.2 Done when):
	-- every grant is a whole, separate grant (repeatable products, no hidden once-only state)
	local total = 0
	for _ = 1, 3 do
		local grant = ShopRules.PlanGrant("CashRush", owned)
		total += if grant then grant.CashRushSeconds else 0
	end
	check(total == 3 * Shop.CASH_RUSH_SECONDS, "3 Cash Rush grants = 3x the time")

	-- every product has a non-empty grant for a fresh player
	for _, product in Shop.Products do
		local grant = ShopRules.PlanGrant(product.Key, {})
		check(
			grant ~= nil
				and (grant.Cash > 0 or grant.GoldenPile > 0 or grant.Paint ~= nil or grant.Horn ~= nil or grant.CashRushSeconds > 0),
			`{product.Key} always grants something`
		)
	end
end

local function testCodesAndPaint()
	check(ShopRules.NormaliseCode("  junk yard ") == "JUNKYARD", "codes ignore spaces and case")
	check(ShopRules.CheckCode("JUNKYARD", {}, os.time()) == nil, "a fresh code works")
	check(ShopRules.CheckCode("JUNKYARD", { JUNKYARD = true }, os.time()) ~= nil, "a code works once")
	check(ShopRules.CheckCode("NOPE", {}, os.time()) ~= nil, "unknown codes fail")

	local premium = Shop.PremiumPaints[1].Id
	check(ShopRules.CanUsePaint({}, premium) ~= nil, "a premium paint needs unlocking")
	check(ShopRules.CanUsePaint({ [premium] = true }, premium) == nil, "an owned premium paint can be used")
	check(ShopRules.CanUsePaint({ red = true }, "red") ~= nil, "cash colours aren't applied from the shop")

	-- The cash paint booth refuses premium paints
	local data = {
		BuildInventory = {},
		Plot = { ActiveLayout = 1, Layouts = { { Pieces = { b = { Id = Tools.PAINT_BOOTH_ID, X = 0, Y = 0, Z = 0, R = 0, T = 0, Paid = 0 } }, NextId = 2 } } },
		GarageLevel = 5,
	} :: any
	local project: Types.Project = { VehicleId = "car_hatch", Sockets = {} }
	local reason = Progression.CheckPaint(data, project, premium)
	check(reason ~= nil, "the paint booth won't sell premium paints for cash")
end

local function testHorns()
	local Audio = require(Shared.Config.Audio)
	check(Shop.HornById[Shop.DEFAULT_HORN] ~= nil and Shop.HornById[Shop.DEFAULT_HORN].Price == nil, "the default horn is free")
	for _, horn in Shop.Horns do
		check(Audio.Slots[horn.Slot] ~= nil, `{horn.Id} uses a real Config/Audio slot`)
		if horn.Price then
			check(horn.Price >= 25 and horn.Price <= 150, `{horn.Id} costs 25-150 Robux`)
			local product = Shop.ProductByKey[`Horn_{horn.Id}`]
			check(product ~= nil and product.Kind == "Horn" and product.HornId == horn.Id, `{horn.Id} has a product`)
			local grant = ShopRules.PlanGrant(`Horn_{horn.Id}`, {})
			check(grant ~= nil and grant.Horn == horn.Id, `buying {horn.Id} unlocks it`)
			local again = ShopRules.PlanGrant(`Horn_{horn.Id}`, { [horn.Id] = true })
			check(again ~= nil and again.Horn == nil and again.GoldenPile > 0, `a duplicate {horn.Id} gives a ticket`)
			check(not ShopRules.OwnsHorn({}, horn.Id), `{horn.Id} isn't owned until bought`)
		else
			check(ShopRules.OwnsHorn({}, horn.Id), `{horn.Id} is owned by everyone`)
		end
		-- a horn without a sound can't be equipped; with one, ownership decides
		if not ShopRules.HornHasSound(horn.Id) then
			check(ShopRules.CanEquipHorn({ [horn.Id] = true }, horn.Id) ~= nil, `{horn.Id} without a sound can't be equipped`)
		end
	end
	-- ResolveHorn only ever returns a horn that can play
	local resolved = ShopRules.ResolveHorn("horn_nope", {})
	check(resolved == nil or ShopRules.HornHasSound(resolved), "the resolved horn has a sound")
	check(resolved == nil or resolved == Shop.DEFAULT_HORN, "an unknown equipped horn falls back to the default")
	check(ShopRules.CanEquipHorn({}, "horn_nope") ~= nil, "unknown horns can't be equipped")
end

return function(): boolean
	failures = 0
	testHorns()
	testCatalogue()
	testPasses()
	testSellBonus()
	testCashRush()
	testStarterPack()
	testGrants()
	testCodesAndPaint()
	if failures == 0 then
		print("[Tests] Shop tests passed")
	else
		warn(`[Tests] {failures} shop test(s) FAILED (see above)`)
	end
	return failures == 0
end
