--!strict
--[[
  Config/Economy
  Purpose:  Every tunable number for prices, upgrades, timers and loot behaviour.
  Doc:      Development guideline, section 3 (Data and economy), 4.1 (Scavenging), 5.2 (Garage levels), 5.4 (Tow trucks)
  Uses:     nothing
  Used by:  EconomyService, GarageService, UpgradeService, ScavengeService, VehicleService, InventoryService,
            PriceFormula, Progression, UIController
  See also: Config/Tools (repair bench, paint booth, paint jobs: the other cash sinks)
  Notes:    Values come from the tuned economy simulation in the plan. Change numbers HERE only.
]]

export type GarageLevel = {
	Level: number,
	Cost: number,
	PlotSize: number, -- studs, square
	Lifts: number, -- project slots
	StorageCap: number, -- max part storage; shelves, racks and containers fill it up (Config/Build)
	Unlocks: string, -- shown in the upgrade toast and the Upgrades panel
}

export type TowTruck = {
	Tier: number, -- saved as PlayerData.TowTruckTier
	Id: string,
	Name: string,
	Cost: number,
	Enabled: boolean, -- false = can't be bought in this build
	Unlocks: string,
}

local Economy = {
	STARTING_CASH = 0,

	-- Version 1 ships all 5 levels (the sim showed a Lv 3 cap runs out of upgrades after ~1 h solo).
	-- Lower this to cap progression in a test build.
	MAX_GARAGE_LEVEL = 5,

	-- Section 5.2, costs from the tuned economy sim. StorageCap for levels 3-5 is a placeholder
	-- until shelves/build mode exist. PlotSize is not used by the graybox pad yet.
	-- stylua: ignore
	GarageLevels = {
		{ Level = 1, Cost = 0,     PlotSize = 120, Lifts = 1, StorageCap = 20,  Unlocks = "Room for 1 lift" },
		{ Level = 2, Cost = 750,   PlotSize = 150, Lifts = 2, StorageCap = 40,  Unlocks = "Room for lift 2, storage up to 40, repair bench" },
		{ Level = 3, Cost = 3500,  PlotSize = 180, Lifts = 3, StorageCap = 60,  Unlocks = "Room for lift 3, pickup projects (with a Flatbed)" },
		{ Level = 4, Cost = 12000, PlotSize = 210, Lifts = 4, StorageCap = 80,  Unlocks = "Room for lift 4, paint booth" },
		{ Level = 5, Cost = 40000, PlotSize = 240, Lifts = 5, StorageCap = 100, Unlocks = "Room for lift 5, showroom pieces" },
	} :: { GarageLevel },

	-- Section 5.4. Tier is what PlayerData.TowTruckTier stores. Trucks must be bought in order.
	-- The heavy wrecker is a "month 3" item in the plan; it is enabled here because the economy sim
	-- counts it as the $25,000 sink between Lv 4 and Lv 5. In the graybox it unlocks nothing yet.
	-- stylua: ignore
	TowTrucks = {
		{ Tier = 1, Id = "tow_rusty",   Name = "Rusty pickup",  Cost = 0,     Enabled = true, Unlocks = "Starter truck" },
		{ Tier = 2, Id = "tow_flatbed", Name = "Flatbed",       Cost = 2500,  Enabled = true, Unlocks = "Carries cars and pickups home; pickups need it" },
		{ Tier = 3, Id = "tow_wrecker", Name = "Heavy wrecker", Cost = 25000, Enabled = true, Unlocks = "Lorries and big Heavy Hauls (later zones)" },
	} :: { TowTruck },

	-- Part condition is rolled uniformly in this range (section 3)
	CONDITION_MIN = 0.30,
	CONDITION_MAX = 1.00,

	-- Sale price formula (section 3)
	SET_BONUS_ENABLED = false, -- set bonuses ship in the week 3-4 update
	SET_BONUS_MIN_PARTS = 4,
	SET_BONUS_MULTIPLIER = 1.4,
	DEMAND_DEFAULT = 1.0, -- demand board moves this 0.7-1.6 after launch
	CREW_BOOST_PER_FRIEND = 0.1, -- Crew Boost (section 6.1), applied via CrewService/EconomyService
	CREW_BOOST_MAX = 1.4,
	SCRAP_INCOMPLETE_FRACTION = 0.2, -- incomplete vehicle scraps for 20% of base
	-- Scrapping a loose part pays item BaseValue x PartScore x this (starting value, not from the plan)
	SCRAP_PART_FRACTION = 0.25,

	-- First 60 seconds (section 4.1, step 6)
	STARTER_FITTED_SOCKETS = { "Engine", "Gearbox", "Wheels", "Suspension" },
	STARTER_PART_CONDITION = 0.60, -- chosen so the starter hatchback sells for about $420
	GUARANTEED_FIRST_SEARCHES = 2,

	-- Scavenging (section 4.1)
	MAX_SCAVENGE_DISTANCE = 10, -- studs
	PILE_HOLD_SECONDS = 1.5,
	PILE_RESPAWN_MIN = 45, -- seconds, per player
	PILE_RESPAWN_MAX = 90,
	WRECK_HOLD_SECONDS = 3,
	WRECK_RESPAWN = 180,
	WRECK_PARTS_MIN = 2,
	WRECK_PARTS_MAX = 3,
	USEFUL_DROP_CHANCE = 0.6, -- share of pile rolls that fill a missing socket

	-- Security (section 13)
	REMOTE_RATE_LIMIT_PER_SECOND = 10,
}

return Economy
