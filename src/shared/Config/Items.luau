--!strict
--[[
  Config/Items
  Purpose:  Every part type: id, name, socket, vehicle class, tier, brand, base value.
  Doc:      Development guideline, section 8.2 Hatchback, 8.3 Pickup
  Uses:     nothing
  Used by:  LootRoll, PriceFormula, VehicleService, InventoryService, UIController
  Notes:    Hatchback and pickup, 6 sockets x 2 part types (basic, upgraded) each = 24 part types.
            Pickup names follow 8.3 where it names them (V6 -> V8, off-road tyres, lift kit); the
            other pickup names, brands and BaseValues are GUESSES (hatchback values x ~1.4).
            The pickup's optional tow-hitch socket is not here yet.
            Rarity is a property of the part instance, never a separate item.
            BaseValue is for display/sorting; the sale price comes from PriceFormula.
            Driving stats per part are added in prototype stage B (section 4.5).
]]

export type Item = {
	Id: string,
	DisplayName: string,
	Socket: string,
	VehicleId: string,
	Tier: string, -- "Basic" | "Upgraded"
	Brand: string, -- Vortex, Ironhide, Kestrel, Nordlys, Bolt & Co
	BaseValue: number,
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
	},
	{
		Id = "hatch_engine_i4_turbo",
		DisplayName = "1.6 Four-Cylinder Turbo",
		Socket = "Engine",
		VehicleId = "car_hatch",
		Tier = "Upgraded",
		Brand = "Vortex",
		BaseValue = 200,
	},
	{
		Id = "hatch_gearbox_4spd",
		DisplayName = "4-Speed Manual",
		Socket = "Gearbox",
		VehicleId = "car_hatch",
		Tier = "Basic",
		Brand = "Bolt & Co",
		BaseValue = 70,
	},
	{
		Id = "hatch_gearbox_6spd",
		DisplayName = "6-Speed Sport",
		Socket = "Gearbox",
		VehicleId = "car_hatch",
		Tier = "Upgraded",
		Brand = "Vortex",
		BaseValue = 120,
	},
	{
		Id = "hatch_wheels_steel",
		DisplayName = "Steel Wheels",
		Socket = "Wheels",
		VehicleId = "car_hatch",
		Tier = "Basic",
		Brand = "Ironhide",
		BaseValue = 60,
	},
	{
		Id = "hatch_wheels_alloy",
		DisplayName = "Alloy 5-Spoke",
		Socket = "Wheels",
		VehicleId = "car_hatch",
		Tier = "Upgraded",
		Brand = "Kestrel",
		BaseValue = 110,
	},
	{
		Id = "hatch_susp_struts",
		DisplayName = "Basic Struts",
		Socket = "Suspension",
		VehicleId = "car_hatch",
		Tier = "Basic",
		Brand = "Ironhide",
		BaseValue = 50,
	},
	{
		Id = "hatch_susp_coilovers",
		DisplayName = "Lowered Coilovers",
		Socket = "Suspension",
		VehicleId = "car_hatch",
		Tier = "Upgraded",
		Brand = "Kestrel",
		BaseValue = 100,
	},
	{
		Id = "hatch_exhaust_single",
		DisplayName = "Rusty Single Pipe",
		Socket = "Exhaust",
		VehicleId = "car_hatch",
		Tier = "Basic",
		Brand = "Bolt & Co",
		BaseValue = 30,
	},
	{
		Id = "hatch_exhaust_twin",
		DisplayName = "Twin Sport Tips",
		Socket = "Exhaust",
		VehicleId = "car_hatch",
		Tier = "Upgraded",
		Brand = "Nordlys",
		BaseValue = 70,
	},
	{
		Id = "hatch_radiator_dented",
		DisplayName = "Dented Radiator",
		Socket = "Radiator",
		VehicleId = "car_hatch",
		Tier = "Basic",
		Brand = "Ironhide",
		BaseValue = 30,
	},
	{
		Id = "hatch_radiator_race",
		DisplayName = "Aluminium Race Radiator",
		Socket = "Radiator",
		VehicleId = "car_hatch",
		Tier = "Upgraded",
		Brand = "Nordlys",
		BaseValue = 80,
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
	},
	{
		Id = "pickup_engine_v8",
		DisplayName = "5.0 V8",
		Socket = "Engine",
		VehicleId = "car_pickup",
		Tier = "Upgraded",
		Brand = "Vortex",
		BaseValue = 280,
	},
	{
		Id = "pickup_gearbox_5spd",
		DisplayName = "5-Speed Manual",
		Socket = "Gearbox",
		VehicleId = "car_pickup",
		Tier = "Basic",
		Brand = "Ironhide",
		BaseValue = 100,
	},
	{
		Id = "pickup_gearbox_auto",
		DisplayName = "6-Speed Heavy-Duty Auto",
		Socket = "Gearbox",
		VehicleId = "car_pickup",
		Tier = "Upgraded",
		Brand = "Nordlys",
		BaseValue = 170,
	},
	{
		Id = "pickup_wheels_steel",
		DisplayName = "Steel Work Wheels",
		Socket = "Wheels",
		VehicleId = "car_pickup",
		Tier = "Basic",
		Brand = "Bolt & Co",
		BaseValue = 85,
	},
	{
		Id = "pickup_wheels_offroad",
		DisplayName = "Off-Road Tyres",
		Socket = "Wheels",
		VehicleId = "car_pickup",
		Tier = "Upgraded",
		Brand = "Kestrel",
		BaseValue = 155,
	},
	{
		Id = "pickup_susp_leaf",
		DisplayName = "Leaf Springs",
		Socket = "Suspension",
		VehicleId = "car_pickup",
		Tier = "Basic",
		Brand = "Bolt & Co",
		BaseValue = 70,
	},
	{
		Id = "pickup_susp_liftkit",
		DisplayName = "Lift Kit",
		Socket = "Suspension",
		VehicleId = "car_pickup",
		Tier = "Upgraded",
		Brand = "Kestrel",
		BaseValue = 140,
	},
	{
		Id = "pickup_exhaust_single",
		DisplayName = "Dented Tailpipe",
		Socket = "Exhaust",
		VehicleId = "car_pickup",
		Tier = "Basic",
		Brand = "Bolt & Co",
		BaseValue = 40,
	},
	{
		Id = "pickup_exhaust_stack",
		DisplayName = "Side-Exit Stack",
		Socket = "Exhaust",
		VehicleId = "car_pickup",
		Tier = "Upgraded",
		Brand = "Vortex",
		BaseValue = 100,
	},
	{
		Id = "pickup_radiator_stock",
		DisplayName = "Stock Radiator",
		Socket = "Radiator",
		VehicleId = "car_pickup",
		Tier = "Basic",
		Brand = "Ironhide",
		BaseValue = 40,
	},
	{
		Id = "pickup_radiator_hd",
		DisplayName = "Heavy-Duty Radiator",
		Socket = "Radiator",
		VehicleId = "car_pickup",
		Tier = "Upgraded",
		Brand = "Nordlys",
		BaseValue = 110,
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
