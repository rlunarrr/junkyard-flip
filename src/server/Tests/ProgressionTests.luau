--!strict
--[[
  ProgressionTests
  Purpose:  Automated checks for garage levels 1-5, tow trucks, pickup unlock, tools, repair and
            paint rules (Lib/Progression) and the config they read. Pure: no players or remotes.
            Runs in Studio on Play when Config/Game.RUN_TESTS_IN_STUDIO is true. Output: Output window.
  Doc:      Development guideline, section 15.2 (Testing), 3 (pacing table), 4.3, 5.2, 5.4
  Uses:     Progression, LootRoll, BuildRules, Config/Economy, Config/Tools, Config/Vehicles, Config/Items,
            Config/Build, Types
  Used by:  Server bootstrap
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Economy = require(Shared.Config.Economy)
local Tools = require(Shared.Config.Tools)
local Vehicles = require(Shared.Config.Vehicles)
local Items = require(Shared.Config.Items)
local Types = require(Shared.Types)
local BuildRules = require(Shared.BuildRules)
local Build = require(Shared.Config.Build)
local Lib = script.Parent.Parent.Lib
local Progression = require(Lib.Progression)
local LootRoll = require(Lib.LootRoll)

local failures = 0

local function check(condition: boolean, message: string)
	if not condition then
		failures += 1
		warn(`[Tests] FAIL {message}`)
	end
end

-- tools are placed in the garage; unplacedTools are bought but still in the build inventory.
local function makeData(
	garageLevel: number,
	towTier: number,
	tools: { string }?,
	unplacedTools: { string }?
): Types.PlayerData
	local buildInventory: { [string]: number } = {}
	for _, id in unplacedTools or ({} :: { string }) do
		buildInventory[id] = 1
	end
	local layout = BuildRules.NewLayout()
	for index, id in tools or ({} :: { string }) do
		BuildRules.Add(layout, { Id = id, X = index * 30, Y = 0, Z = 0, R = 0, T = 0, Paid = 0 })
	end
	return {
		DataVersion = 2,
		Cash = 0,
		LifetimeEarned = 0,
		GarageLevel = garageLevel,
		TowTruckTier = towTier,
		ZonesUnlocked = { "Scrapyard" },
		Plot = { ActiveLayout = 1, Layouts = { layout } },
		BuildInventory = buildInventory,
		Inventory = {},
		Projects = {},
		KeptVehicles = {},
		Repairs = {},
		Collection = {},
		Passes = {},
		PurchaseIds = {},
		StarterPackBought = false,
		Cosmetics = {},
		EquippedHorn = "horn_classic",
		RedeemedCodes = {},
		Purchases = { Count = 0, RobuxSpent = 0, FirstAt = 0, LastAt = 0, ByProduct = {} },
		Tickets = { GoldenPile = 0, BarnFindKey = 0 },
		ReferralRewardsThisWeek = 0,
		ReferralWeekStart = 0,
		Referral = { ReferredBy = 0, PlaySeconds = 0, Done = false },
		Vouchers = {},
		RebirthCount = 0,
		Settings = { Music = 0.6, Sfx = 0.8 },
		Onboarding = { GuaranteedSearchesLeft = 0, FunnelDone = {} },
		Stats = {
			FirstJoinAt = 0,
			LastJoinAt = 0,
			Sessions = 0,
			PlaySeconds = 0,
			VehiclesSold = 0,
			InvitesSent = 0,
			HaulsDelivered = 0,
			LegendariesFound = 0,
		},
	}
end

local function part(itemId: string, rarity: number, condition: number): Types.PartInstance
	return { ItemId = itemId, Rarity = rarity, Condition = condition, HiddenFault = false }
end

local function findOffer(offers: { Types.ShopOffer }, id: string): Types.ShopOffer?
	for _, offer in offers do
		if offer.Id == id then
			return offer
		end
	end
	return nil
end

-- Tuned costs from the economy sim (plan section 3 pacing table, 5.2, 5.4)
local function testTunedCosts()
	local expected = { 0, 750, 3500, 12000, 40000 }
	check(#Economy.GarageLevels == 5, "there are 5 garage levels")
	for index, cost in expected do
		local level = Economy.GarageLevels[index]
		check(level ~= nil and level.Cost == cost, `Garage Lv {index} costs ${cost}`)
		check(level ~= nil and level.Lifts == index, `Garage Lv {index} has {index} lifts`)
		if index > 1 and level then
			check(level.StorageCap > Economy.GarageLevels[index - 1].StorageCap, `Lv {index} storage grows`)
		end
	end
	check(Economy.MAX_GARAGE_LEVEL == 5, "version 1 ships all 5 garage levels")
	check(Economy.TowTrucks[2].Cost == 2500, "Flatbed costs $2,500")
	check(Economy.TowTrucks[3].Cost == 25000, "Heavy wrecker costs $25,000")
	check(Vehicles.ById.car_pickup.BaseValue == 1000, "Pickup base value is $1,000")
	check(Vehicles.ById.car_pickup.UnlockGarageLevel == 3, "Pickups unlock at Garage Lv 3")
end

local function testGarageUpgrade()
	for level = 1, 4 do
		local nextLevel = Progression.CheckGarageUpgrade(makeData(level, 1))
		check(nextLevel ~= nil and nextLevel.Level == level + 1, `Lv {level} can upgrade to Lv {level + 1}`)
	end
	local atMax, reason = Progression.CheckGarageUpgrade(makeData(5, 1))
	check(atMax == nil and reason ~= nil, "Lv 5 can't upgrade further")
end

local function testTowTrucks()
	local data = makeData(1, 1)
	local flatbed = Progression.CheckTowTruck(data, 2)
	check(flatbed ~= nil and flatbed.Name == "Flatbed", "Flatbed can be bought first")
	local wrecker, reason = Progression.CheckTowTruck(data, 3)
	check(wrecker == nil and reason ~= nil, "Wrecker needs the Flatbed first")
	check(Progression.CheckTowTruck(makeData(1, 2), 3) ~= nil, "Wrecker can be bought after the Flatbed")
	check(Progression.CheckTowTruck(makeData(1, 2), 2) == nil, "Flatbed can't be bought twice")
	check(Progression.CheckTowTruck(data, 1) == nil, "starter truck can't be bought")
	check(Progression.CheckTowTruck(data, 99) == nil, "unknown tier is rejected")
end

local function testPickupUnlock()
	check(not Progression.IsVehicleUnlocked(makeData(2, 2), "car_pickup"), "pickup locked at Lv 2 with Flatbed")
	check(not Progression.IsVehicleUnlocked(makeData(3, 1), "car_pickup"), "pickup locked at Lv 3 without Flatbed")
	check((Progression.IsVehicleUnlocked(makeData(3, 2), "car_pickup")), "pickup unlocked at Lv 3 with Flatbed")
	check(Progression.DefaultProjectVehicle(makeData(1, 1)) == "car_hatch", "new player builds hatchbacks")
	check(Progression.DefaultProjectVehicle(makeData(3, 1)) == "car_hatch", "Lv 3 without Flatbed builds hatchbacks")
	check(Progression.DefaultProjectVehicle(makeData(3, 2)) == "car_pickup", "Lv 3 with Flatbed builds pickups")
end

local function testCatalogue()
	for _, vehicle in Vehicles.List do
		if vehicle.EnabledInGraybox then
			for _, socket in vehicle.Sockets do
				local options = Items.BySocket[vehicle.Id] and Items.BySocket[vehicle.Id][socket]
				check(options ~= nil and #options == 2, `{vehicle.Id} has 2 part types for {socket}`)
			end
		end
	end
	check(#Items.List == 24, "24 part types (2 per socket, 2 vehicles)")

	-- Random pile drops only roll unlocked classes
	local rng = Random.new(7)
	local onlyHatch = { car_hatch = true }
	local leaked = false
	for _ = 1, 2000 do
		if Items.ById[LootRoll.AnyItem(rng, onlyHatch)].VehicleId ~= "car_hatch" then
			leaked = true
		end
	end
	check(not leaked, "hatchback-only players never roll pickup parts")
end

local function testTools()
	check(Progression.CheckTool(makeData(1, 1), Tools.REPAIR_BENCH_ID) == nil, "repair bench needs Lv 2")
	check(Progression.CheckTool(makeData(2, 1), Tools.REPAIR_BENCH_ID) ~= nil, "repair bench buyable at Lv 2")
	check(Progression.CheckTool(makeData(3, 1), Tools.PAINT_BOOTH_ID) == nil, "paint booth needs Lv 4")
	check(Progression.CheckTool(makeData(4, 1), Tools.PAINT_BOOTH_ID) ~= nil, "paint booth buyable at Lv 4")
	check(
		Progression.CheckTool(makeData(4, 1, { Tools.PAINT_BOOTH_ID }), Tools.PAINT_BOOTH_ID) == nil,
		"paint booth can't be bought twice"
	)
	check(Progression.CheckTool(makeData(5, 1), "work_unknown") == nil, "unknown tool is rejected")
	check(
		Progression.CheckTool(makeData(4, 1, nil, { Tools.PAINT_BOOTH_ID }), Tools.PAINT_BOOTH_ID) == nil,
		"a paint booth waiting in the build inventory counts as owned"
	)
	-- Tools are build pieces too: same price and unlock level in both configs.
	for _, tool in Tools.List do
		local piece = Build.ById[tool.Id]
		check(piece ~= nil and piece.Kind == "Tool", `{tool.Id} is a placeable build piece`)
		check(piece ~= nil and piece.Cost == tool.Cost, `{tool.Id} costs the same in build mode`)
		check(piece ~= nil and piece.RequiresGarageLevel == tool.RequiresGarageLevel, `{tool.Id} unlock level matches`)
	end
end

local function testRepair()
	local worn = part("hatch_engine_i3", 2, 0.45)
	check(Progression.CheckRepair(makeData(2, 1), worn) == nil, "repair needs a repair bench")
	local _, unplaced = Progression.CheckRepair(makeData(2, 1, nil, { Tools.REPAIR_BENCH_ID }), worn)
	check(unplaced ~= nil and string.find(unplaced, "Place") ~= nil, "an unplaced repair bench doesn't work yet")
	local withBench = makeData(2, 1, { Tools.REPAIR_BENCH_ID })
	check(Progression.CheckRepair(withBench, worn) == 7, "hatchback Used part repair costs $7")
	check(Progression.CheckRepair(withBench, part("hatch_engine_i3", 5, 0.45)) == 35, "hatchback Legendary repair $35")
	check(Progression.CheckRepair(withBench, part("pickup_engine_v6", 2, 0.45)) == 10, "pickup Used repair costs $10")
	check(
		Progression.CheckRepair(withBench, part("hatch_engine_i3", 2, 0.60)) == nil,
		"parts at 60%+ can't be repaired"
	)

	local rng = Random.new(99)
	local rolls, totalGain, outOfRange = 20000, 0, false
	for _ = 1, rolls do
		local after, hits = Progression.RollRepair(rng, 0.40)
		local gain = after - 0.40
		totalGain += gain
		if gain < -0.001 or gain > Tools.REPAIR_HITS * Tools.REPAIR_GAIN_MAX + 0.006 or hits > Tools.REPAIR_HITS then
			outOfRange = true
		end
	end
	check(not outOfRange, "a repair adds 0-30% condition")
	local expectedGain = Tools.REPAIR_HITS
		* Tools.REPAIR_HIT_CHANCE
		* (Tools.REPAIR_GAIN_MIN + Tools.REPAIR_GAIN_MAX)
		/ 2
	check(math.abs(totalGain / rolls - expectedGain) < 0.005, "average repair gain matches config")
	local capped = Progression.RollRepair(Random.new(1), 0.99)
	check(capped <= 1, "condition never goes above 100%")
end

local function testPaint()
	local project: Types.Project = { VehicleId = "car_hatch", Sockets = {} }
	check(Progression.CheckPaint(makeData(4, 1), project, "red") ~= nil, "paint needs a paint booth")
	check(
		Progression.CheckPaint(makeData(4, 1, nil, { Tools.PAINT_BOOTH_ID }), project, "red") ~= nil,
		"an unplaced paint booth doesn't paint"
	)
	local withBooth = makeData(4, 1, { Tools.PAINT_BOOTH_ID })
	check(Progression.CheckPaint(withBooth, project, "red") == nil, "paint booth paints a project")
	check(Progression.CheckPaint(withBooth, project, "plaid") ~= nil, "unknown colour is rejected")
	check(Progression.CheckPaint(withBooth, nil, "red") ~= nil, "empty lift can't be painted")
	project.Paint = "red"
	check(Progression.CheckPaint(withBooth, project, "red") ~= nil, "same colour twice is rejected")
end

local function testOffers()
	local fresh = Progression.Offers(makeData(1, 1))
	local function status(offers: { Types.ShopOffer }, id: string): string?
		local offer = findOffer(offers, id)
		return offer and offer.Status
	end
	check(status(fresh, "garage_lv2") == "Available", "new player: Lv 2 available")
	check(status(fresh, "garage_lv3") == "Locked", "new player: Lv 3 locked")
	check(status(fresh, "tow_flatbed") == "Available", "new player: Flatbed available")
	check(status(fresh, "tow_wrecker") == "Locked", "new player: wrecker locked")
	check(status(fresh, Tools.REPAIR_BENCH_ID) == "Locked", "new player: repair bench locked")

	local mid = Progression.Offers(makeData(4, 2, { Tools.REPAIR_BENCH_ID }))
	check(status(mid, "garage_lv4") == "Owned", "Lv 4 player: Lv 4 owned")
	check(status(mid, "garage_lv5") == "Available", "Lv 4 player: Lv 5 available")
	check(status(mid, "tow_flatbed") == "Owned", "Lv 4 player: Flatbed owned")
	check(status(mid, "tow_wrecker") == "Available", "Lv 4 player: wrecker available")
	check(status(mid, Tools.REPAIR_BENCH_ID) == "Owned", "Lv 4 player: repair bench owned")
	check(status(mid, Tools.PAINT_BOOTH_ID) == "Available", "Lv 4 player: paint booth available")
end

-- Returns true when every check passed (the offline runner uses this).
return function(): boolean
	failures = 0
	testTunedCosts()
	testGarageUpgrade()
	testTowTrucks()
	testPickupUnlock()
	testCatalogue()
	testTools()
	testRepair()
	testPaint()
	testOffers()
	if failures == 0 then
		print("[Tests] Progression tests passed")
	else
		warn(`[Tests] {failures} progression test(s) FAILED (see above)`)
	end
	return failures == 0
end
