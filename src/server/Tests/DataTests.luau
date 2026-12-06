--!strict
--[[
  DataTests
  Purpose:  Automated checks for the saved data shape (Lib/DataSchema): template, migration from
            version 1, refusing newer data, template fill, repair of impossible values, and the
            capped receipt id log. Pure: no ProfileStore or players. Runs in Studio on Play when
            Config/Game.RUN_TESTS_IN_STUDIO is true, and offline (tools/offline/README.md).
  Doc:      Development guideline, section 3 (Saving), 12.2 (receipts), 15.2 (Testing)
  Uses:     DataSchema, Config/Economy
  Used by:  Server bootstrap
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Economy = require(ReplicatedStorage.Shared.Config.Economy)
local DataSchema = require(script.Parent.Parent.Lib.DataSchema)

local failures = 0

local function check(condition: boolean, message: string)
	if not condition then
		failures += 1
		warn(`[Tests] FAIL {message}`)
	end
end

-- A profile as the graybox (version 1) saved it, with a few numeric receipt ids.
local function versionOneData(): any
	local ids = {}
	for i = 1, 130 do
		table.insert(ids, i)
	end
	return {
		DataVersion = 1,
		Cash = 1234,
		LifetimeEarned = 5000,
		GarageLevel = 2,
		TowTruckTier = 1,
		ZonesUnlocked = { "Scrapyard" },
		Plot = { ActiveLayout = 1, Layouts = {} },
		BuildInventory = { wall_8 = 2 },
		Inventory = {
			p1 = { ItemId = "hatch_engine_i3", Rarity = 2, Condition = 0.7, HiddenFault = false },
		},
		Projects = { ["1"] = { VehicleId = "car_hatch", Sockets = { Engine = "p1" } } },
		KeptVehicles = {},
		Repairs = {},
		Collection = { car_hatch = true },
		Passes = {},
		PurchaseIds = ids,
		StarterPackBought = false,
		Tickets = { GoldenPile = 1, BarnFindKey = 0 },
		ReferralRewardsThisWeek = 0,
		ReferralWeekStart = 0,
		Referral = { ReferredBy = 0, PlaySeconds = 0, Done = false },
		Vouchers = {},
		RebirthCount = 0,
		Settings = { Music = 0.6, Sfx = 0.8 },
		Onboarding = { GuaranteedSearchesLeft = 0 },
	}
end

local function testTemplate()
	local a = DataSchema.Template()
	local b = DataSchema.Template()
	check(a.DataVersion == DataSchema.VERSION, "template has the current version")
	check(a.Cash == Economy.STARTING_CASH, "template starting cash")
	check(a.Stats ~= nil and a.Purchases ~= nil and a.Cosmetics ~= nil and a.RedeemedCodes ~= nil, "template v2 fields")
	a.Inventory.x = { ItemId = "x", Rarity = 1, Condition = 1, HiddenFault = false }
	check(b.Inventory.x == nil, "templates don't share tables")
end

local function testMigrateFromOne()
	local data = versionOneData()
	local ok, reason = DataSchema.Migrate(data)
	check(ok and reason == nil, `v1 migrates ({reason})`)
	check(data.DataVersion == DataSchema.VERSION, "version bumped to current")
	check(#data.PurchaseIds == DataSchema.MAX_PURCHASE_IDS, "receipt ids capped")
	check(data.PurchaseIds[1] == "31" and data.PurchaseIds[100] == "130", "newest receipt ids kept, as strings")
	check(data.Onboarding.FunnelDone.FirstVehicleSold == true, "v1 seller skips early onboarding steps")
	check(data.Onboarding.FunnelDone.FirstUpgrade == nil, "later onboarding steps still open")
	DataSchema.Reconcile(data, DataSchema.Template())
	check(data.Stats.Sessions == 0 and data.Purchases.Count == 0, "reconcile adds v2 tables")
	check(data.Cash == 1234 and data.Tickets.GoldenPile == 1, "reconcile keeps existing values")
	check(data.Onboarding.GuaranteedSearchesLeft == 0, "reconcile keeps nested values")
	check(data.Projects["1"].Sockets.Engine == "p1", "projects untouched")
	check(#DataSchema.Repair(data) == 0, "migrated v1 data needs no repair")

	local again = DataSchema.Template()
	check((DataSchema.Migrate(again)), "current data migrates as a no-op")

	local missingVersion = versionOneData()
	missingVersion.DataVersion = nil
	check((DataSchema.Migrate(missingVersion)), "data with no version is treated as v1")
end

local function testNewerRefused()
	local data = DataSchema.Template() :: any
	data.DataVersion = DataSchema.VERSION + 1
	local ok, reason = DataSchema.Migrate(data)
	check(not ok and reason ~= nil, "newer data refused")
	check(data.DataVersion == DataSchema.VERSION + 1, "refused data left untouched")
end

local function testRepair()
	local data = DataSchema.Template() :: any
	data.Cash = 0 / 0
	data.LifetimeEarned = -5
	data.GarageLevel = 99
	data.TowTruckTier = 0
	data.Tickets.GoldenPile = math.huge
	data.Inventory.good = { ItemId = "hatch_engine_i3", Rarity = 3, Condition = 1.4, HiddenFault = false }
	data.Inventory.bad = { ItemId = "hatch_engine_i3", Rarity = 9, Condition = 0.5 }
	data.Inventory.junk = "nope"
	data.Projects["1"] = { VehicleId = "car_hatch", Sockets = { Engine = "good", Gearbox = "missing", Wheels = "bad" } }
	data.Projects["2"] = { VehicleId = "car_hatch", Sockets = { Engine = "good" } } -- same part twice
	data.Projects["3"] = "broken"
	data.Repairs.missing = 123
	data.BuildInventory.wall_8 = -1
	data.BuildInventory.wall_4 = 0
	local fixes = DataSchema.Repair(data)
	check(#fixes > 0, "repair reports fixes")
	check(data.Cash == 0, "NaN cash -> 0")
	check(data.LifetimeEarned == 0, "negative lifetime -> 0")
	check(data.GarageLevel == Economy.MAX_GARAGE_LEVEL, "garage level clamped")
	check(data.TowTruckTier == 1, "tow tier at least 1")
	check(data.Tickets.GoldenPile == 0, "infinite tickets -> 0")
	check(data.Inventory.good ~= nil and data.Inventory.good.Condition == 1, "condition clamped")
	check(data.Inventory.bad == nil and data.Inventory.junk == nil, "invalid parts removed")
	check(data.Projects["1"].Sockets.Engine == "good", "valid socket kept")
	check(
		data.Projects["1"].Sockets.Gearbox == nil and data.Projects["1"].Sockets.Wheels == nil,
		"dangling sockets cleared"
	)
	local twice = (data.Projects["2"].Sockets.Engine ~= nil) and (data.Projects["1"].Sockets.Engine ~= nil)
	check(not twice, "one part can't sit in two projects")
	check(data.Projects["3"] == nil, "broken project removed")
	check(data.Repairs.missing == nil, "repair timer for missing part removed")
	check(data.BuildInventory.wall_8 == nil and data.BuildInventory.wall_4 == nil, "bad build counts removed")
	check(#DataSchema.Repair(data) == 0, "repair is idempotent")
end

local function testPurchaseLog()
	local data = DataSchema.Template()
	for i = 1, DataSchema.MAX_PURCHASE_IDS + 5 do
		DataSchema.RecordPurchaseId(data, `r{i}`)
	end
	check(#data.PurchaseIds == DataSchema.MAX_PURCHASE_IDS, "receipt log stays capped")
	check(not DataSchema.HasPurchaseId(data, "r1"), "oldest receipt dropped")
	check(DataSchema.HasPurchaseId(data, `r{DataSchema.MAX_PURCHASE_IDS + 5}`), "newest receipt kept")
	DataSchema.RecordPurchaseId(data, "r50")
	check(#data.PurchaseIds == DataSchema.MAX_PURCHASE_IDS, "duplicate receipt not added twice")

	check(DataSchema.CountPurchase(data, "StarterPack", 99, 1000) == true, "first purchase flagged")
	check(DataSchema.CountPurchase(data, "CashRush", 79, 2000) == false, "second purchase not first")
	check(data.Purchases.Count == 2 and data.Purchases.RobuxSpent == 178, "purchase totals")
	check(data.Purchases.FirstAt == 1000 and data.Purchases.LastAt == 2000, "purchase times")
	check(data.Purchases.ByProduct.CashRush == 1, "per-product count")
end

return function(): boolean
	failures = 0
	testTemplate()
	testMigrateFromOne()
	testNewerRefused()
	testRepair()
	testPurchaseLog()
	if failures == 0 then
		print("[Tests] DataTests: all passed")
	else
		warn(`[Tests] DataTests: {failures} failed`)
	end
	return failures == 0
end
