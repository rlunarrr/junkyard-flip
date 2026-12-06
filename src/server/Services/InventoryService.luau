--!strict
--[[
  InventoryService
  Purpose:  Parts the player owns. Each part is a unique instance with its own uid.
            Fitted parts stay in Inventory (Projects point at them by uid) but do not use storage.
  Doc:      Development guideline, section 3 (data shape), section 4.1 step 5 (storage capacity)
  Uses:     DataService, EconomyService, RateLimiter, PriceFormula, BuildRules, Config/Economy, Config/Items
  Used by:  ScavengeService, VehicleService, ClientStateService
  Remotes:  Inventory_ScrapPart
]]

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DataService = require(script.Parent.DataService)
local EconomyService = require(script.Parent.EconomyService)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)
local Economy = require(ReplicatedStorage.Shared.Config.Economy)
local Items = require(ReplicatedStorage.Shared.Config.Items)
local PriceFormula = require(ReplicatedStorage.Shared.PriceFormula)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local BuildRules = require(ReplicatedStorage.Shared.BuildRules)
local Types = require(ReplicatedStorage.Shared.Types)

local InventoryService = {}

-- Returns [uid] = lift for every fitted part.
function InventoryService.GetFittedMap(data: Types.PlayerData): { [string]: string }
	local fitted = {}
	for lift, project in data.Projects do
		for _, uid in project.Sockets do
			fitted[uid] = lift
		end
	end
	return fitted
end

function InventoryService.GetCapacity(player: Player): number
	local data = DataService.Get(player)
	if not data then
		return 0
	end
	-- Storage comes from the shelves, racks and containers the player placed; the level sets the cap.
	return BuildRules.StorageCapacity(
		BuildRules.GetLayout(data.Plot),
		Economy.GarageLevels[data.GarageLevel].StorageCap
	)
end

function InventoryService.GetUsed(player: Player): number
	local data = DataService.Get(player)
	if not data then
		return 0
	end
	local fitted = InventoryService.GetFittedMap(data)
	local used = 0
	for uid in data.Inventory do
		if not fitted[uid] then
			used += 1
		end
	end
	return used
end

function InventoryService.FreeSpace(player: Player): number
	return math.max(0, InventoryService.GetCapacity(player) - InventoryService.GetUsed(player))
end

-- Adds a part. Pass ignoreCapacity only for parts that are fitted immediately (starter project).
function InventoryService.AddPart(player: Player, part: Types.PartInstance, ignoreCapacity: boolean?): string?
	local data = DataService.Get(player)
	if not data or not Items.ById[part.ItemId] then
		return nil
	end
	if not ignoreCapacity and InventoryService.FreeSpace(player) <= 0 then
		return nil
	end
	local uid = HttpService:GenerateGUID(false)
	data.Inventory[uid] = {
		ItemId = part.ItemId,
		Rarity = part.Rarity,
		Condition = part.Condition,
		HiddenFault = part.HiddenFault,
	}
	DataService.MarkChanged(player)
	return uid
end

function InventoryService.GetPart(player: Player, uid: string): Types.PartInstance?
	local data = DataService.Get(player)
	return if data then data.Inventory[uid] else nil
end

function InventoryService.RemovePart(player: Player, uid: string): boolean
	local data = DataService.Get(player)
	if not data or not data.Inventory[uid] then
		return false
	end
	data.Inventory[uid] = nil
	DataService.MarkChanged(player)
	return true
end

function InventoryService.GetScrapValue(part: Types.PartInstance): number
	local item = Items.ById[part.ItemId]
	if not item then
		return 0
	end
	return math.max(1, math.floor(item.BaseValue * PriceFormula.PartScore(part) * Economy.SCRAP_PART_FRACTION))
end

-- Scraps a loose (unfitted) part for cash. No yields between the checks and the change.
function InventoryService.ScrapPart(player: Player, uid: string): (boolean, string?)
	local data = DataService.Get(player)
	local part = data and data.Inventory[uid]
	if not data or not part then
		return false, "You don't have that part"
	end
	if InventoryService.GetFittedMap(data)[uid] then
		return false, "Remove it from the car first"
	end
	local value = InventoryService.GetScrapValue(part)
	data.Inventory[uid] = nil
	EconomyService.AddCash(player, value, "PartScrap")
	return true, `Scrapped for ${value}`
end

function InventoryService.Init() end

function InventoryService.Start()
	Remotes.GetFunction(Remotes.Functions.Inventory_ScrapPart).OnServerInvoke = function(player, uid)
		if not RateLimiter.Allow(player, "Inventory_ScrapPart") then
			return false, "Slow down"
		end
		if typeof(uid) ~= "string" then
			return false, "Bad request"
		end
		return InventoryService.ScrapPart(player, uid)
	end
end

return InventoryService
