--!strict
--[[
  LootRoll
  Purpose:  Pure random rolls: rarity by weight, condition in range, item by socket.
            No player state here, so it can be tested in isolation (Tests/LootAndPriceTests).
  Doc:      Development guideline, section 3 (Rarity and drop rates), section 4.1
  Uses:     Config/Rarities, Config/Items, Config/Vehicles, Config/Economy
  Used by:  ScavengeService, VehicleService (starter parts), Tests
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Config = ReplicatedStorage.Shared.Config
local Rarities = require(Config.Rarities)
local Items = require(Config.Items)
local Vehicles = require(Config.Vehicles)
local Economy = require(Config.Economy)

local LootRoll = {}

function LootRoll.Rarity(rng: Random): number
	local total = 0
	for _, rarity in Rarities.List do
		total += rarity.Weight
	end
	local pick = rng:NextNumber() * total
	for _, rarity in Rarities.List do
		pick -= rarity.Weight
		if pick < 0 then
			return rarity.Id
		end
	end
	return Rarities.List[#Rarities.List].Id
end

function LootRoll.Condition(rng: Random): number
	local value = rng:NextNumber(Economy.CONDITION_MIN, Economy.CONDITION_MAX)
	return math.floor(value * 100 + 0.5) / 100 -- whole percent
end

-- Random part type for one socket of one vehicle class.
function LootRoll.ItemForSocket(rng: Random, vehicleId: string, socket: string): string
	local options = Items.BySocket[vehicleId][socket]
	return options[rng:NextInteger(1, #options)].Id
end

-- Fully random part type from the vehicle classes enabled in this build. Pass allowedVehicles
-- (a set of vehicle ids) to only roll parts for classes the player has unlocked.
function LootRoll.AnyItem(rng: Random, allowedVehicles: { [string]: boolean }?): string
	local pool = {}
	for _, item in Items.List do
		local vehicle = Vehicles.ById[item.VehicleId]
		local allowed = allowedVehicles == nil or allowedVehicles[item.VehicleId] == true
		if vehicle and vehicle.EnabledInGraybox and allowed then
			table.insert(pool, item.Id)
		end
	end
	return pool[rng:NextInteger(1, #pool)]
end

return LootRoll
