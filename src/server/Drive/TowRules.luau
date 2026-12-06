--!strict
--[[
  TowRules
  Purpose:  Pure towing rules, no Instances: can this truck hitch this load, how much of the load
            each truck feels, which wreck spawns, and which lift a delivered wreck goes onto.
  Doc:      Development guideline, section 5.4 (Tow trucks), 6.2 (Heavy Hauls)
  Uses:     Config/Towing, Config/Vehicles, Types
  Used by:  TowService, DrivingTests
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Towing = require(ReplicatedStorage.Shared.Config.Towing)
local Vehicles = require(ReplicatedStorage.Shared.Config.Vehicles)
local Types = require(ReplicatedStorage.Shared.Types)

local TowRules = {}

export type Load = {
	RequiredTier: number, -- lowest tow truck tier that may hitch it
	MaxHitches: number,
	Hitched: { number }, -- user ids, hitch order
}

function TowRules.CanHitch(load: Load, userId: number, truckTier: number, distance: number): (boolean, string?)
	if table.find(load.Hitched, userId) then
		return false, "Already hitched"
	end
	if truckTier < load.RequiredTier then
		return false, "You need a bigger tow truck for this one"
	end
	if #load.Hitched >= load.MaxHitches then
		return false, "No free tow point"
	end
	if distance > Towing.HITCH_DISTANCE then
		return false, "Back your hitch up to the tow point"
	end
	return true, nil
end

-- Extra mass each hitched truck's engine pulls (DriveController adds it to the car's mass).
function TowRules.TowMassPerTruck(mass: number, trucks: number): number
	if trucks <= 0 then
		return 0
	end
	return mass * Towing.TOW_LOAD_FACTOR / trucks
end

-- Tow truck tier a wreck of this vehicle needs: same rule as building it (Config/Vehicles).
function TowRules.TierForVehicle(vehicleId: string): number
	local vehicle = Vehicles.ById[vehicleId]
	return if vehicle then vehicle.RequiresTowTruckTier else 1
end

-- Weighted pick of the next towable wreck's vehicle class.
function TowRules.PickWreckVehicle(rng: Random): string
	local ids = {}
	local total = 0
	for id, weight in Towing.WRECK_SPAWN_WEIGHTS do
		if Vehicles.ById[id] and Vehicles.ById[id].EnabledInGraybox then
			table.insert(ids, id)
			total += weight
		end
	end
	table.sort(ids) -- stable order, so a seeded rng gives the same answer everywhere
	local pick = rng:NextNumber() * total
	for _, id in ids do
		pick -= Towing.WRECK_SPAWN_WEIGHTS[id]
		if pick < 0 then
			return id
		end
	end
	return ids[#ids]
end

-- Lowest lift whose project has nothing fitted yet: a delivered wreck replaces it. nil = no room.
function TowRules.FreeLift(projects: { [string]: Types.Project }): string?
	local best: string? = nil
	for lift, project in projects do
		if next(project.Sockets) == nil then
			if not best or (tonumber(lift) or 0) < (tonumber(best) or 0) then
				best = lift
			end
		end
	end
	return best
end

return TowRules
