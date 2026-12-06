--!strict
--[[
  PriceFormula
  Purpose:  The sale price formula, in one place.
            Price = VehicleBase x avg(PartScore) x SetBonus x Demand x CrewBoost x Paid
            Paid = Robux sell bonus (Cash Rush, VIP Lot), capped at 2x by ShopRules.
            PartScore = rarity multiplier x condition, averaged over ALL sockets (empty = 0).
  Doc:      Development guideline, section 3 (Sale price formula)
  Uses:     Config/Vehicles, Config/Items, Config/Rarities, Config/Economy, Config/Shop, Types
  Used by:  VehicleService (authoritative sale price), UIController (preview only), Tests
  Notes:    Shared so the client can PREVIEW prices. The server always recomputes on sale.
]]

local Config = script.Parent.Config
local Vehicles = require(Config.Vehicles)
local Items = require(Config.Items)
local Rarities = require(Config.Rarities)
local Economy = require(Config.Economy)
local Shop = require(Config.Shop)
local Types = require(script.Parent.Types)

local PriceFormula = {}

function PriceFormula.PartScore(part: Types.PartInstance): number
	local rarity = Rarities.ById[part.Rarity]
	if not rarity then
		return 0
	end
	return rarity.ValueMultiplier * part.Condition
end

function PriceFormula.Calculate(
	project: Types.Project,
	getPart: (string) -> Types.PartInstance?,
	crewBoost: number?,
	demand: number?,
	paid: number?
): Types.PriceBreakdown
	local vehicle = Vehicles.ById[project.VehicleId]
	assert(vehicle, `Unknown vehicle {project.VehicleId}`)

	local scoreSum = 0
	local missing: { string } = {}
	local brandCounts: { [string]: number } = {}

	for _, socket in vehicle.Sockets do
		local uid = project.Sockets[socket]
		local part = if uid then getPart(uid) else nil
		if part then
			scoreSum += PriceFormula.PartScore(part)
			local item = Items.ById[part.ItemId]
			if item then
				brandCounts[item.Brand] = (brandCounts[item.Brand] or 0) + 1
			end
		else
			table.insert(missing, socket)
		end
	end

	local partScore = scoreSum / #vehicle.Sockets

	local setBonus = 1.0
	if Economy.SET_BONUS_ENABLED then
		for _, count in brandCounts do
			if count >= Economy.SET_BONUS_MIN_PARTS then
				setBonus = Economy.SET_BONUS_MULTIPLIER
				break
			end
		end
	end

	local finalDemand = demand or Economy.DEMAND_DEFAULT
	local finalCrew = math.clamp(crewBoost or 1, 1, Economy.CREW_BOOST_MAX)
	local finalPaid = math.clamp(paid or 1, 1, Shop.PAID_SELL_MULTIPLIER_CAP)
	local raw = vehicle.BaseValue * partScore * setBonus * finalDemand * finalCrew * finalPaid

	return {
		Base = vehicle.BaseValue,
		PartScore = partScore,
		SetBonus = setBonus,
		Demand = finalDemand,
		CrewBoost = finalCrew,
		Paid = finalPaid,
		Total = math.floor(raw + 0.5),
		Complete = #missing == 0,
		MissingSockets = missing,
	}
end

return PriceFormula
