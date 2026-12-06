--!strict
--[[
  Config/Items
  Purpose:  Every part type: id, name, socket, vehicle class, tier, brand, base value.
  Doc:      Development guideline, section 8.2 Hatchback (and 8.3 Pickup later)
  Uses:     nothing
  Used by:  LootRoll, PriceFormula, VehicleStats, VehicleService, InventoryService, UIController
  Notes:    Graybox = hatchback only, 6 sockets x 2 part types (basic, upgraded).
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
	-- A full set of Basic parts sums to about 44 per stat; Upgraded to about 74.
	Stats: { [string]: number },
	Gears: number?, -- gearboxes only: number of forward gears
}

local List: { Item } = {
	-- Hatchback (section 8.2)
	{ Id = "hatch_engine_i3", DisplayName = "1.0 Three-Cylinder", Socket = "Engine", VehicleId = "car_hatch", Tier = "Basic", Brand = "Bolt & Co", BaseValue = 120, Stats = { TopSpeed = 24, Acceleration = 26 } },
	{ Id = "hatch_engine_i4_turbo", DisplayName = "1.6 Four-Cylinder Turbo", Socket = "Engine", VehicleId = "car_hatch", Tier = "Upgraded", Brand = "Vortex", BaseValue = 200, Stats = { TopSpeed = 38, Acceleration = 40 } },
	{ Id = "hatch_gearbox_4spd", DisplayName = "4-Speed Manual", Socket = "Gearbox", VehicleId = "car_hatch", Tier = "Basic", Brand = "Bolt & Co", BaseValue = 70, Stats = { TopSpeed = 12, Acceleration = 14 }, Gears = 4 },
	{ Id = "hatch_gearbox_6spd", DisplayName = "6-Speed Sport", Socket = "Gearbox", VehicleId = "car_hatch", Tier = "Upgraded", Brand = "Vortex", BaseValue = 120, Stats = { TopSpeed = 20, Acceleration = 22 }, Gears = 6 },
	{ Id = "hatch_wheels_steel", DisplayName = "Steel Wheels", Socket = "Wheels", VehicleId = "car_hatch", Tier = "Basic", Brand = "Ironhide", BaseValue = 60, Stats = { Handling = 20, Braking = 44, OffroadGrip = 20 } },
	{ Id = "hatch_wheels_alloy", DisplayName = "Alloy 5-Spoke", Socket = "Wheels", VehicleId = "car_hatch", Tier = "Upgraded", Brand = "Kestrel", BaseValue = 110, Stats = { Handling = 34, Braking = 74, OffroadGrip = 30 } },
	{ Id = "hatch_susp_struts", DisplayName = "Basic Struts", Socket = "Suspension", VehicleId = "car_hatch", Tier = "Basic", Brand = "Ironhide", BaseValue = 50, Stats = { Handling = 24, OffroadGrip = 24 } },
	{ Id = "hatch_susp_coilovers", DisplayName = "Lowered Coilovers", Socket = "Suspension", VehicleId = "car_hatch", Tier = "Upgraded", Brand = "Kestrel", BaseValue = 100, Stats = { Handling = 40, OffroadGrip = 44 } },
	{ Id = "hatch_exhaust_single", DisplayName = "Rusty Single Pipe", Socket = "Exhaust", VehicleId = "car_hatch", Tier = "Basic", Brand = "Bolt & Co", BaseValue = 30, Stats = { TopSpeed = 8, Acceleration = 4 } },
	{ Id = "hatch_exhaust_twin", DisplayName = "Twin Sport Tips", Socket = "Exhaust", VehicleId = "car_hatch", Tier = "Upgraded", Brand = "Nordlys", BaseValue = 70, Stats = { TopSpeed = 16, Acceleration = 12 } },
	{ Id = "hatch_radiator_dented", DisplayName = "Dented Radiator", Socket = "Radiator", VehicleId = "car_hatch", Tier = "Basic", Brand = "Ironhide", BaseValue = 30, Stats = { Cooling = 44 } },
	{ Id = "hatch_radiator_race", DisplayName = "Aluminium Race Radiator", Socket = "Radiator", VehicleId = "car_hatch", Tier = "Upgraded", Brand = "Nordlys", BaseValue = 80, Stats = { Cooling = 74 } },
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
