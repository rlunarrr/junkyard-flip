--!strict
--[[
  Config/Vehicles
  Purpose:  Every vehicle class: id, sockets, base value, unlock level.
  Doc:      Development guideline, section 3 (Economy rules), section 8 (catalogue)
  Uses:     nothing
  Used by:  PriceFormula, VehicleService, ScavengeService, Progression, UIController
]]

export type Vehicle = {
	Id: string,
	DisplayName: string,
	BaseValue: number,
	Sockets: { string },
	UnlockGarageLevel: number,
	RequiresTowTruckTier: number, -- 1 Rusty pickup, 2 Flatbed (section 5.4, tuned sim)
	EnabledInGraybox: boolean,
}

local CAR_SOCKETS = { "Engine", "Gearbox", "Wheels", "Suspension", "Exhaust", "Radiator" }

local List: { Vehicle } = {
	{
		Id = "car_hatch",
		DisplayName = "Hatchback",
		BaseValue = 700,
		Sockets = CAR_SOCKETS,
		UnlockGarageLevel = 1,
		RequiresTowTruckTier = 1,
		EnabledInGraybox = true,
	},
	{
		Id = "car_pickup",
		DisplayName = "Pickup",
		BaseValue = 1000,
		Sockets = CAR_SOCKETS,
		UnlockGarageLevel = 3,
		RequiresTowTruckTier = 2, -- sim assumption: the flatbed tows pickups home
		EnabledInGraybox = true, -- pulled forward from version 1 so Lv 3 has a cash payoff
	},
}

local ById: { [string]: Vehicle } = {}
for _, vehicle in List do
	ById[vehicle.Id] = vehicle
end

return {
	List = List,
	ById = ById,
	STARTER_VEHICLE_ID = "car_hatch",
}
