--!strict
--[[
  InventoryService
  Purpose:  Parts the player owns. Each part is a unique instance with its own uid.
            Fitted parts stay in Inventory (Projects point at them by uid) but do not use storage.
  Doc:      Development guideline, section 3 (data shape), section 4.1 step 5 (storage capacity)
  Uses:     DataService, Config/Economy, Config/Items
  Used by:  ScavengeService, VehicleService, ClientStateService
]]

local HttpService = game:GetService("HttpService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local DataService = require(script.Parent.DataService)
local Economy = require(ReplicatedStorage.Shared.Config.Economy)
local Items = require(ReplicatedStorage.Shared.Config.Items)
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
	return Economy.GarageLevels[data.GarageLevel].StorageCap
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

return InventoryService
