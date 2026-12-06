--!strict
--[[
  Config/Items
  Purpose:  Every part type: id, name, socket, vehicle class, tier, brand, base value.
  Doc:      Development guideline, section 8.2 Hatchback, 8.3 Pickup
  Uses:     nothing
  Used by:  LootRoll, PriceFormula, VehicleStats, VehicleService, InventoryService, UIController
  Notes:    Hatchback and pickup, 6 sockets x 2 part types (basic, upgraded) each = 24 part types.
            Pickup names follow 8.3 where it names them (V6 -> V8, off-road tyres, lift kit); the
            other pickup names, brands and BaseValues are GUESSES (hatchback values x ~1.4).
            The pickup's optional tow-hitch socket is not here yet.
            Rarity is a property of the part instance, never a separate item.
            BaseValue is for display/sorting; the sale price comes from PriceFormula.
            Stats/Gears feed VehicleStats (section 4.5); tune them here.
]]

export type Item = {
	Id: string,
	DisplayName: string,
	Socket: string,
	VehicleId: string,
	Tier: string, -- "Basic" | "Upgraded"
	Brand: string, -- Vortex, Ironhide, Kestrel, Nordlys, Bolt & Co
	BaseValue: number,
	-- Driving stat points this part gives at Used rarity and 100% condition (section 4.5).
	-- Fitted value = points x Config/Driving.RarityPerformance x condition factor.
	-- A full set of Basic hatchback parts sums to about 44 per stat; Upgraded to about 74.
	-- Pickup: lower top speed, more off-road grip. Pickup points are GUESSES; tune in playtests.
	Stats: { [string]: number },
	Gears: number?, -- gearboxes only: number of forward gears
}

local List: { Item } = {
	-- Hatchback (section 8.2)
	{
		Id = "hatch_engine_i3",
		DisplayName = "1.0 Three-Cylinder",
		Socket = "Engine",
		VehicleId = "car_hatch",
		Tier = "Basic",
		Brand = "Bolt & Co",
		BaseValue = 120,
		Stats = { TopSpeed = 24, Acceleration = 26 },
	},
	{
		Id = "hatch_engine_i4_turbo",
		DisplayName = "1.6 Four-Cylinder Turbo",
		Socket = "Engine",
		VehicleId = "car_hatch",
		Tier = "Upgraded",
		Brand = "Vortex",
		BaseValue = 200,
		Stats = { TopSpeed = 38, Acceleration = 40 },
	},
	{
		Id = "hatch_gearbox_4spd",
		DisplayName = "4-Speed Manual",
		Socket = "Gearbox",
		VehicleId = "car_hatch",
		Tier = "Basic",
		Brand = "Bolt & Co",
		BaseValue = 70,
		Stats = { TopSpeed = 12, Acceleration = 14 },
		Gears = 4,
	},
	{
		Id = "hatch_gearbox_6spd",
		DisplayName = "6-Speed Sport",
		Socket = "Gearbox",
		VehicleId = "car_hatch",
		Tier = "Upgraded",
		Brand = "Vortex",
		BaseValue = 120,
		Stats = { TopSpeed = 20, Acceleration = 22 },
		Gears = 6,
	},
	{
		Id = "hatch_wheels_steel",
		DisplayName = "Steel Wheels",
		Socket = "Wheels",
		VehicleId = "car_hatch",
		Tier = "Basic",
		Brand = "Ironhide",
		BaseValue = 60,
		Stats = { Handling = 20, Braking = 44, OffroadGrip = 20 },
	},
	{
		Id = "hatch_wheels_alloy",
		DisplayName = "Alloy 5-Spoke",
		Socket = "Wheels",
		VehicleId = "car_hatch",
		Tier = "Upgraded",
		Brand = "Kestrel",
		BaseValue = 110,
		Stats = { Handling = 34, Braking = 74, OffroadGrip = 30 },
	},
	{
		Id = "hatch_susp_struts",
		DisplayName = "Basic Struts",
		Socket = "Suspension",
		VehicleId = "car_hatch",
		Tier = "Basic",
		Brand = "Ironhide",
		BaseValue = 50,
		Stats = { Handling = 24, OffroadGrip = 24 },
	},
	{
		Id = "hatch_susp_coilovers",
		DisplayName = "Lowered Coilovers",
		Socket = "Suspension",
		VehicleId = "car_hatch",
		Tier = "Upgraded",
		Brand = "Kestrel",
		BaseValue = 100,
		Stats = { Handling = 40, OffroadGrip = 44 },
	},
	{
		Id = "hatch_exhaust_single",
		DisplayName = "Rusty Single Pipe",
		Socket = "Exhaust",
		VehicleId = "car_hatch",
		Tier = "Basic",
		Brand = "Bolt & Co",
		BaseValue = 30,
		Stats = { TopSpeed = 8, Acceleration = 4 },
	},
	{
		Id = "hatch_exhaust_twin",
		DisplayName = "Twin Sport Tips",
		Socket = "Exhaust",
		VehicleId = "car_hatch",
		Tier = "Upgraded",
		Brand = "Nordlys",
		BaseValue = 70,
		Stats = { TopSpeed = 16, Acceleration = 12 },
	},
	{
		Id = "hatch_radiator_dented",
		DisplayName = "Dented Radiator",
		Socket = "Radiator",
		VehicleId = "car_hatch",
		Tier = "Basic",
		Brand = "Ironhide",
		BaseValue = 30,
		Stats = { Cooling = 44 },
	},
	{
		Id = "hatch_radiator_race",
		DisplayName = "Aluminium Race Radiator",
		Socket = "Radiator",
		VehicleId = "car_hatch",
		Tier = "Upgraded",
		Brand = "Nordlys",
		BaseValue = 80,
		Stats = { Cooling = 74 },
	},
	-- Pickup (section 8.3). Unlocks at garage Lv 3 with a Flatbed.
	{
		Id = "pickup_engine_v6",
		DisplayName = "3.6 V6",
		Socket = "Engine",
		VehicleId = "car_pickup",
		Tier = "Basic",
		Brand = "Ironhide",
		BaseValue = 170,
		Stats = { TopSpeed = 22, Acceleration = 28 },
	},
	{
		Id = "pickup_engine_v8",
		DisplayName = "5.0 V8",
		Socket = "Engine",
		VehicleId = "car_pickup",
		Tier = "Upgraded",
		Brand = "Vortex",
		BaseValue = 280,
		Stats = { TopSpeed = 34, Acceleration = 44 },
	},
	{
		Id = "pickup_gearbox_5spd",
		DisplayName = "5-Speed Manual",
		Socket = "Gearbox",
		VehicleId = "car_pickup",
		Tier = "Basic",
		Brand = "Ironhide",
		BaseValue = 100,
		Stats = { TopSpeed = 12, Acceleration = 14 },
		Gears = 5,
	},
	{
		Id = "pickup_gearbox_auto",
		DisplayName = "6-Speed Heavy-Duty Auto",
		Socket = "Gearbox",
		VehicleId = "car_pickup",
		Tier = "Upgraded",
		Brand = "Nordlys",
		BaseValue = 170,
		Stats = { TopSpeed = 18, Acceleration = 20 },
		Gears = 6,
	},
	{
		Id = "pickup_wheels_steel",
		DisplayName = "Steel Work Wheels",
		Socket = "Wheels",
		VehicleId = "car_pickup",
		Tier = "Basic",
		Brand = "Bolt & Co",
		BaseValue = 85,
		Stats = { Handling = 18, Braking = 44, OffroadGrip = 30 },
	},
	{
		Id = "pickup_wheels_offroad",
		DisplayName = "Off-Road Tyres",
		Socket = "Wheels",
		VehicleId = "car_pickup",
		Tier = "Upgraded",
		Brand = "Kestrel",
		BaseValue = 155,
		Stats = { Handling = 28, Braking = 70, OffroadGrip = 44 },
	},
	{
		Id = "pickup_susp_leaf",
		DisplayName = "Leaf Springs",
		Socket = "Suspension",
		VehicleId = "car_pickup",
		Tier = "Basic",
		Brand = "Bolt & Co",
		BaseValue = 70,
		Stats = { Handling = 22, OffroadGrip = 20 },
	},
	{
		Id = "pickup_susp_liftkit",
		DisplayName = "Lift Kit",
		Socket = "Suspension",
		VehicleId = "car_pickup",
		Tier = "Upgraded",
		Brand = "Kestrel",
		BaseValue = 140,
		Stats = { Handling = 32, OffroadGrip = 40 },
	},
	{
		Id = "pickup_exhaust_single",
		DisplayName = "Dented Tailpipe",
		Socket = "Exhaust",
		VehicleId = "car_pickup",
		Tier = "Basic",
		Brand = "Bolt & Co",
		BaseValue = 40,
		Stats = { TopSpeed = 8, Acceleration = 4 },
	},
	{
		Id = "pickup_exhaust_stack",
		DisplayName = "Side-Exit Stack",
		Socket = "Exhaust",
		VehicleId = "car_pickup",
		Tier = "Upgraded",
		Brand = "Vortex",
		BaseValue = 100,
		Stats = { TopSpeed = 14, Acceleration = 10 },
	},
	{
		Id = "pickup_radiator_stock",
		DisplayName = "Stock Radiator",
		Socket = "Radiator",
		VehicleId = "car_pickup",
		Tier = "Basic",
		Brand = "Ironhide",
		BaseValue = 40,
		Stats = { Cooling = 44 },
	},
	{
		Id = "pickup_radiator_hd",
		DisplayName = "Heavy-Duty Radiator",
		Socket = "Radiator",
		VehicleId = "car_pickup",
		Tier = "Upgraded",
		Brand = "Nordlys",
		BaseValue = 110,
		Stats = { Cooling = 74 },
	},
}

local ById: { [string]: Item } = {}
local BySocket: { [string]: { [string]: { Item } } } = {} -- [VehicleId][Socket] = items
for _, item in List do
	ById[item.Id] = item
	BySocket[item.VehicleId] = BySocket[item.VehicleId] or {}
	BySocket[item.VehicleId][item.Socket] = BySocket[item.VehicleId][item.Socket] or {}
	table.insert(BySocket[item.VehicleId][item.Socket], item)
end

return {
	List = List,
	ById = ById,
	BySocket = BySocket,
}
