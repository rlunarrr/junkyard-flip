--!strict
--[[
  VehicleService
  Purpose:  Projects on lifts, part sockets, fitting/removing parts, and selling.
            The sale price is calculated here, on the server only.
  Doc:      Development guideline, section 4.2 (Building vehicles), 4.4 (Selling), 4.1 step 6 (first project)
  Uses:     DataService, InventoryService, EconomyService, LootRoll, Progression, RateLimiter, PriceFormula,
            BuildRules, Config/Vehicles, Config/Items, Config/Economy, Config/Rarities
  Notes:    A project slot ("1".."5") is active only while a placed lift runs it (build mode, plan 5.3).
            A project on a lift that was picked up stays saved and comes back with the next lift.
  Used by:  TowService (towed-home wrecks), GarageService (new lifts), ScavengeService (missing sockets), ClientStateService
  Remotes:  Vehicle_FitPart, Vehicle_RemovePart, Vehicle_Sell
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Vehicles = require(Shared.Config.Vehicles)
local Items = require(Shared.Config.Items)
local Economy = require(Shared.Config.Economy)
local Rarities = require(Shared.Config.Rarities)
local PriceFormula = require(Shared.PriceFormula)
local Remotes = require(Shared.Remotes)
local Types = require(Shared.Types)
local BuildRules = require(Shared.BuildRules)
local ShopRules = require(Shared.ShopRules)

local Lib = script.Parent.Parent.Lib
local LootRoll = require(Lib.LootRoll)
local Progression = require(Lib.Progression)
local RateLimiter = require(Lib.RateLimiter)

local DataService = require(script.Parent.DataService)
local InventoryService = require(script.Parent.InventoryService)
local EconomyService = require(script.Parent.EconomyService)
local AnalyticsService = require(script.Parent.AnalyticsService)

local rng = Random.new()

local VehicleService = {}

export type MissingSocket = { Lift: string, VehicleId: string, Socket: string }
-- What a sold car looked like (ShopService shows VIP sales on the VIP Lot)
export type SoldVehicle = {
	VehicleId: string,
	Paint: string?,
	Fitted: { [string]: { ItemId: string, Rarity: number } },
}

local soldCallbacks: { (Player, SoldVehicle, Types.PriceBreakdown) -> () } = {}

-- Called after every sale (the cash is already added).
function VehicleService.OnSold(callback: (Player, SoldVehicle, Types.PriceBreakdown) -> ())
	table.insert(soldCallbacks, callback)
end

local function isNewPlayer(data: Types.PlayerData): boolean
	return data.LifetimeEarned == 0 and next(data.Projects) == nil and next(data.Inventory) == nil
end

-- Slots with a placed lift, within the garage level's lift cap, sorted "1", "2", ...
function VehicleService.ActiveLifts(data: Types.PlayerData): { string }
	local cap = BuildRules.LiftCap(data.GarageLevel, ShopRules.ExtraLifts(data.Passes)) -- Bigger Garage pass
	local active = {}
	for slot in BuildRules.LiftSlots(BuildRules.GetLayout(data.Plot)) do
		local number = tonumber(slot)
		if number and number >= 1 and number <= cap then
			table.insert(active, slot)
		end
	end
	table.sort(active, function(a, b)
		return (tonumber(a) or 0) < (tonumber(b) or 0)
	end)
	return active
end

function VehicleService.IsLiftActive(data: Types.PlayerData, lift: string): boolean
	return table.find(VehicleService.ActiveLifts(data), lift) ~= nil
end

-- Makes sure every placed lift has a project. Gives a brand-new player the starter hatchback
-- with 4 Used parts fitted (section 4.1 step 6). New projects use the most valuable unlocked
-- class (pickup once the player has Garage Lv 3 and a Flatbed); a project with nothing fitted
-- yet switches to that class too.
function VehicleService.EnsureProjects(player: Player)
	local data = DataService.Get(player)
	if not data then
		return
	end
	local giveStarter = isNewPlayer(data)
	local defaultVehicle = if giveStarter then Vehicles.STARTER_VEHICLE_ID else Progression.DefaultProjectVehicle(data)

	for index, key in VehicleService.ActiveLifts(data) do
		local existing = data.Projects[key]
		if existing and existing.VehicleId ~= defaultVehicle and next(existing.Sockets) == nil then
			existing.VehicleId = defaultVehicle
		end
		if not existing then
			local project: Types.Project = { VehicleId = defaultVehicle, Sockets = {} }
			data.Projects[key] = project
			if giveStarter and index == 1 then
				for _, socket in Economy.STARTER_FITTED_SOCKETS do
					local uid = InventoryService.AddPart(player, {
						ItemId = LootRoll.ItemForSocket(rng, project.VehicleId, socket),
						Rarity = Rarities.USED,
						Condition = Economy.STARTER_PART_CONDITION,
						HiddenFault = false,
					}, true)
					if uid then
						project.Sockets[socket] = uid
					end
				end
			end
		end
	end
	DataService.MarkChanged(player)
end

-- A wreck towed home whole (TowService, section 5.4): it replaces the empty project on `lift`
-- and arrives with `partCount` random parts already fitted (normal rarity and condition rolls).
function VehicleService.StartProjectFromWreck(player: Player, lift: string, vehicleId: string, partCount: number): boolean
	local data = DataService.Get(player)
	local existing = data and data.Projects[lift]
	local vehicle = Vehicles.ById[vehicleId]
	if not data or not existing or next(existing.Sockets) ~= nil or not vehicle or not VehicleService.IsLiftActive(data, lift) then
		return false
	end
	local project: Types.Project = { VehicleId = vehicleId, Sockets = {} }
	data.Projects[lift] = project
	local sockets = table.clone(vehicle.Sockets)
	for _ = 1, math.min(partCount, #sockets) do
		local socket = table.remove(sockets, rng:NextInteger(1, #sockets)) :: string
		local uid = InventoryService.AddPart(player, {
			ItemId = LootRoll.ItemForSocket(rng, vehicleId, socket),
			Rarity = LootRoll.Rarity(rng),
			Condition = LootRoll.Condition(rng),
			HiddenFault = false,
		}, true) -- fitted parts don't use storage
		if uid then
			project.Sockets[socket] = uid
		end
	end
	DataService.MarkChanged(player)
	return true
end

-- Sockets the player still needs and has no spare part for, lowest lift first.
function VehicleService.GetMissingSockets(player: Player): { MissingSocket }
	local data = DataService.Get(player)
	if not data then
		return {}
	end
	local fitted = InventoryService.GetFittedMap(data)
	local spare: { [string]: number } = {} -- ["vehicleId/socket"] = count
	for uid, part in data.Inventory do
		if not fitted[uid] then
			local item = Items.ById[part.ItemId]
			if item then
				local key = `{item.VehicleId}/{item.Socket}`
				spare[key] = (spare[key] or 0) + 1
			end
		end
	end

	local missing = {}
	for _, lift in VehicleService.ActiveLifts(data) do
		local project = data.Projects[lift]
		if not project then
			continue
		end
		local vehicle = Vehicles.ById[project.VehicleId]
		for _, socket in vehicle.Sockets do
			if not project.Sockets[socket] then
				local key = `{project.VehicleId}/{socket}`
				if (spare[key] or 0) > 0 then
					spare[key] -= 1
				else
					table.insert(missing, { Lift = lift, VehicleId = project.VehicleId, Socket = socket })
				end
			end
		end
	end
	return missing
end

function VehicleService.GetPrice(player: Player, lift: string): Types.PriceBreakdown?
	local data = DataService.Get(player)
	local project = data and data.Projects[lift]
	if not data or not project then
		return nil
	end
	local inventory = data.Inventory
	return PriceFormula.Calculate(project, function(uid)
		return inventory[uid]
	end, EconomyService.GetCrewBoost(player), nil, ShopRules.PaidSellMultiplier(data.Passes, ShopRules.CashRushActiveNow()))
end

function VehicleService.FitPart(player: Player, lift: string, socket: string, uid: string): (boolean, string?)
	local data = DataService.Get(player)
	if not data then
		return false, "Still loading"
	end
	local project = data.Projects[lift]
	local part = data.Inventory[uid]
	if not project or not part or not VehicleService.IsLiftActive(data, lift) then
		return false, "That part or lift doesn't exist"
	end
	local item = Items.ById[part.ItemId]
	if not item or item.VehicleId ~= project.VehicleId or item.Socket ~= socket then
		return false, "That part doesn't fit there"
	end
	if InventoryService.GetFittedMap(data)[uid] then
		return false, "That part is already fitted"
	end
	-- Swapping returns the old part to storage; net storage use is unchanged.
	project.Sockets[socket] = uid
	DataService.MarkChanged(player)
	AnalyticsService.Onboarding(player, "FirstPartFitted")
	return true
end

function VehicleService.RemovePart(player: Player, lift: string, socket: string): (boolean, string?)
	local data = DataService.Get(player)
	local project = data and data.Projects[lift]
	if not data or not project or not project.Sockets[socket] then
		return false, "Nothing fitted there"
	end
	if InventoryService.FreeSpace(player) <= 0 then
		return false, "Storage full: sell or scrap something first"
	end
	project.Sockets[socket] = nil
	DataService.MarkChanged(player)
	return true
end

-- Runs in one server step with no yields, so a sale can't half-happen.
function VehicleService.Sell(player: Player, lift: string): (boolean, string?)
	local data = DataService.Get(player)
	local project = data and data.Projects[lift]
	if not data or not project or not VehicleService.IsLiftActive(data, lift) then
		return false, "No vehicle on that lift"
	end
	local price = VehicleService.GetPrice(player, lift)
	if not price or not price.Complete then
		return false, "Fill every socket before selling"
	end

	local sold: SoldVehicle = { VehicleId = project.VehicleId, Paint = project.Paint, Fitted = {} }
	for socket, uid in project.Sockets do
		local part = data.Inventory[uid]
		if part then
			sold.Fitted[socket] = { ItemId = part.ItemId, Rarity = part.Rarity }
		end
		data.Inventory[uid] = nil
	end
	data.Collection[project.VehicleId] = true
	data.Projects[lift] = nil
	EconomyService.AddCash(player, price.Total, `VehicleSale_{project.VehicleId}`)
	for _, callback in soldCallbacks do
		task.spawn(callback, player, sold, price)
	end
	VehicleService.EnsureProjects(player)
	AnalyticsService.VehicleSold(player, project.VehicleId, price.Total)
	return true, `Sold for ${price.Total}`
end

local function bindRemote(name: string, handler: (Player, ...any) -> (boolean, string?))
	Remotes.GetFunction(name).OnServerInvoke = function(player: Player, ...)
		if not RateLimiter.Allow(player, name) then
			return false, "Slow down"
		end
		return handler(player, ...)
	end
end

function VehicleService.Init() end

function VehicleService.Start()
	DataService.OnLoaded(function(player)
		VehicleService.EnsureProjects(player)
	end)

	bindRemote(Remotes.Functions.Vehicle_FitPart, function(player, lift, socket, uid)
		if typeof(lift) ~= "string" or typeof(socket) ~= "string" or typeof(uid) ~= "string" then
			return false, "Bad request"
		end
		return VehicleService.FitPart(player, lift, socket, uid)
	end)
	bindRemote(Remotes.Functions.Vehicle_RemovePart, function(player, lift, socket)
		if typeof(lift) ~= "string" or typeof(socket) ~= "string" then
			return false, "Bad request"
		end
		return VehicleService.RemovePart(player, lift, socket)
	end)
	bindRemote(Remotes.Functions.Vehicle_Sell, function(player, lift)
		if typeof(lift) ~= "string" then
			return false, "Bad request"
		end
		return VehicleService.Sell(player, lift)
	end)
end

return VehicleService
