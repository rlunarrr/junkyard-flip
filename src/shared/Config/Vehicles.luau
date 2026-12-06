--!strict
--[[
  Config/Vehicles
  Purpose:  Every vehicle class: id, sockets, base value, unlock level.
  Doc:      Development guideline, section 3 (Economy rules), section 8 (catalogue)
  Uses:     nothing
  Used by:  PriceFormula, VehicleService, ScavengeService, UIController
]]

export type Vehicle = {
	Id: string,
	DisplayName: string,
	BaseValue: number,
	Sockets: { string },
	UnlockGarageLevel: number,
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
		EnabledInGraybox = true,
	},
	{
		Id = "car_pickup",
		DisplayName = "Pickup",
		BaseValue = 1000,
		Sockets = CAR_SOCKETS,
		UnlockGarageLevel = 3,
		EnabledInGraybox = false, -- version 1, not prototype stage A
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
