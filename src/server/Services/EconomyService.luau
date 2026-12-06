--!strict
--[[
  EconomyService
  Purpose:  The ONLY place cash is added or removed. Every change logs an economy event.
  Doc:      Development guideline, section 3 (Economy rules), section 15.1 (economy events)
  Uses:     DataService
  Used by:  VehicleService (sales), GarageService (upgrades)
]]

local AnalyticsService = game:GetService("AnalyticsService")

local DataService = require(script.Parent.DataService)

local CURRENCY = "Cash"

local EconomyService = {}

local function logEvent(player: Player, flow: Enum.AnalyticsEconomyFlowType, amount: number, balance: number, reason: string)
	local ok, err = pcall(function()
		AnalyticsService:LogEconomyEvent(
			player,
			flow,
			CURRENCY,
			amount,
			balance,
			Enum.AnalyticsEconomyTransactionType.Gameplay.Name,
			reason
		)
	end)
	if not ok then
		warn(`[EconomyService] analytics failed: {err}`)
	end
end

function EconomyService.GetCash(player: Player): number
	local data = DataService.Get(player)
	return if data then data.Cash else 0
end

-- source: short sku-style name such as "VehicleSale_car_hatch"
function EconomyService.AddCash(player: Player, amount: number, source: string): boolean
	local data = DataService.Get(player)
	if not data or amount <= 0 or amount ~= amount or amount == math.huge then
		return false
	end
	amount = math.floor(amount)
	data.Cash += amount
	data.LifetimeEarned += amount
	logEvent(player, Enum.AnalyticsEconomyFlowType.Source, amount, data.Cash, source)
	DataService.MarkChanged(player)
	return true
end

-- Returns true and removes the cash only if the player can afford it.
function EconomyService.TrySpend(player: Player, amount: number, sink: string): boolean
	local data = DataService.Get(player)
	if not data or amount < 0 or amount ~= amount or data.Cash < amount then
		return false
	end
	amount = math.floor(amount)
	data.Cash -= amount
	logEvent(player, Enum.AnalyticsEconomyFlowType.Sink, amount, data.Cash, sink)
	DataService.MarkChanged(player)
	return true
end

-- Crew Boost (section 6.1) ships in version 1; graybox has no boost.
function EconomyService.GetCrewBoost(_player: Player): number
	return 1
end

return EconomyService
