--!strict
--[[
  EconomyService
  Purpose:  The ONLY place cash is added or removed. Every change logs an economy event.
  Doc:      Development guideline, section 3 (Economy rules), section 15.1 (economy events)
  Uses:     DataService, AnalyticsService, CrewService (Crew Boost)
  Used by:  VehicleService (sales), GarageService (upgrades), InventoryService (scrap), BuildService (pieces, refunds)
  Remotes:  Economy_CashEarned (server -> client, for the floating cash effect)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Remotes = require(ReplicatedStorage.Shared.Remotes)

local DataService = require(script.Parent.DataService)
local AnalyticsService = require(script.Parent.AnalyticsService)
local CrewService = require(script.Parent.CrewService)

local EconomyService = {}

local function isValidAmount(amount: number): boolean
	return amount == amount and amount ~= math.huge and amount >= 0
end

function EconomyService.GetCash(player: Player): number
	local data = DataService.Get(player)
	return if data then data.Cash else 0
end

-- source: short sku-style name such as "VehicleSale_car_hatch"
function EconomyService.AddCash(player: Player, amount: number, source: string): boolean
	local data = DataService.Get(player)
	if not data or not isValidAmount(amount) or amount <= 0 then
		return false
	end
	amount = math.floor(amount)
	data.Cash += amount
	data.LifetimeEarned += amount
	AnalyticsService.LogEconomy(player, true, amount, data.Cash, source)
	Remotes.GetEvent(Remotes.Events.Economy_CashEarned):FireClient(player, amount, source)
	DataService.MarkChanged(player)
	return true
end

-- Returns true and removes the cash only if the player can afford it.
function EconomyService.TrySpend(player: Player, amount: number, sink: string): boolean
	local data = DataService.Get(player)
	if not data or not isValidAmount(amount) or data.Cash < amount then
		return false
	end
	amount = math.floor(amount)
	data.Cash -= amount
	AnalyticsService.LogEconomy(player, false, amount, data.Cash, sink)
	DataService.MarkChanged(player)
	return true
end

-- Gives back cash the player spent (build mode delete refunds, undo). Not income: it doesn't
-- raise LifetimeEarned or show the floating cash effect.
function EconomyService.Refund(player: Player, amount: number, source: string): boolean
	local data = DataService.Get(player)
	if not data or not isValidAmount(amount) or amount <= 0 then
		return false
	end
	amount = math.floor(amount)
	data.Cash += amount
	AnalyticsService.LogEconomy(player, true, amount, data.Cash, source)
	DataService.MarkChanged(player)
	return true
end

-- Crew Boost (section 6.1): the only place the boost is read for prices. CrewService keeps it.
function EconomyService.GetCrewBoost(player: Player): number
	return CrewService.GetBoost(player)
end

return EconomyService
