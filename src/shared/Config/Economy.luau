--!strict
--[[
  Config/Economy
  Purpose:  Every tunable number for prices, upgrades, timers and loot behaviour.
  Doc:      Development guideline, section 3 (Data and economy), 4.1 (Scavenging), 5.2 (Garage levels), 5.4 (Tow trucks)
  Uses:     nothing
  Used by:  EconomyService, GarageService, ScavengeService, VehicleService, InventoryService, PriceFormula, UIController
  Notes:    Values come from the tuned economy simulation in the plan. Change numbers HERE only.
]]

export type GarageLevel = {
	Level: number,
	Cost: number,
	PlotSize: number, -- studs, square
	Lifts: number, -- project slots
	StorageCap: number, -- max part storage (graybox: no shelves yet, so this IS the storage)
}

local Economy = {
	STARTING_CASH = 0,

	-- Prototype stage A only allows levels 1-2 (second lift, double storage).
	GRAYBOX_MAX_GARAGE_LEVEL = 2,

	-- Section 5.2. StorageCap for levels 3-5 is a placeholder until shelves/build mode exist.
	GarageLevels = {
		{ Level = 1, Cost = 0, PlotSize = 120, Lifts = 1, StorageCap = 20 },
		{ Level = 2, Cost = 750, PlotSize = 150, Lifts = 2, StorageCap = 40 },
		{ Level = 3, Cost = 3500, PlotSize = 180, Lifts = 3, StorageCap = 60 },
		{ Level = 4, Cost = 12000, PlotSize = 210, Lifts = 4, StorageCap = 80 },
		{ Level = 5, Cost = 40000, PlotSize = 240, Lifts = 5, StorageCap = 100 },
	} :: { GarageLevel },

	-- Section 5.4 (not used in graybox)
	TowTrucks = {
		{ Tier = 1, Name = "Rusty pickup", Cost = 0 },
		{ Tier = 2, Name = "Flatbed", Cost = 2500 },
		{ Tier = 3, Name = "Heavy wrecker", Cost = 25000 },
	},

	-- Part condition is rolled uniformly in this range (section 3)
	CONDITION_MIN = 0.30,
	CONDITION_MAX = 1.00,

	-- Sale price formula (section 3)
	SET_BONUS_ENABLED = false, -- set bonuses ship in the week 3-4 update
	SET_BONUS_MIN_PARTS = 4,
	SET_BONUS_MULTIPLIER = 1.4,
	DEMAND_DEFAULT = 1.0, -- demand board moves this 0.7-1.6 after launch
	CREW_BOOST_PER_FRIEND = 0.1, -- Crew Boost ships in version 1, not graybox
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
