--!strict
--[[
  Config/Items
  Purpose:  Every part type: id, name, socket, vehicle class, tier, brand, base value.
  Doc:      Development guideline, section 8.2 Hatchback (and 8.3 Pickup later)
  Uses:     nothing
  Used by:  LootRoll, PriceFormula, VehicleService, InventoryService, UIController
  Notes:    Graybox = hatchback only, 6 sockets x 2 part types (basic, upgraded).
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
