--!strict
--[[
  Progression
  Purpose:  Pure rules for what a player may buy or unlock: garage levels, tow trucks, tools,
            vehicle classes, repairs and paint jobs, plus the Upgrades panel rows.
            Takes a PlayerData table and returns answers; never changes data or cash, so it can be
            tested in isolation (Tests/ProgressionTests). Services do the spending.
  Doc:      Development guideline, section 3 (Economy rules), 4.3 (Repair), 5.2 (Garage levels),
            5.4 (Tow trucks), 8.3 (Pickup from Lv 3)
  Uses:     Referral (invite voucher price), Config/Economy, Config/Tools, Config/Vehicles, Config/Items,
            Config/Rarities, Types, BuildRules
  Used by:  GarageService, UpgradeService, RepairService, VehicleService, ScavengeService,
            ClientStateService, Tests/ProgressionTests
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Shared = ReplicatedStorage.Shared
local Economy = require(Shared.Config.Economy)
local Tools = require(Shared.Config.Tools)
local Vehicles = require(Shared.Config.Vehicles)
local Items = require(Shared.Config.Items)
local Rarities = require(Shared.Config.Rarities)
local Types = require(Shared.Types)
local Referral = require(script.Parent.Referral)
local BuildRules = require(Shared.BuildRules)

local Progression = {}

-- Garage ---------------------------------------------------------------------------------------

-- The next garage level, or nil and the reason it can't be bought (cash is checked by the caller).
function Progression.CheckGarageUpgrade(data: Types.PlayerData): (Economy.GarageLevel?, string?)
	local nextLevel = Economy.GarageLevels[data.GarageLevel + 1]
	if not nextLevel then
		return nil, "Garage is at max level"
	end
	if nextLevel.Level > Economy.MAX_GARAGE_LEVEL then
		return nil, "Max level for this build"
	end
	return nextLevel, nil
end

-- Tow trucks -----------------------------------------------------------------------------------

function Progression.CheckTowTruck(data: Types.PlayerData, tier: number): (Economy.TowTruck?, string?)
	local truck = Economy.TowTrucks[tier]
	if not truck then
		return nil, "Unknown tow truck"
	end
	if data.TowTruckTier >= tier then
		return nil, "You already have it"
	end
	if not truck.Enabled then
		return nil, "Not in this build yet"
	end
	if tier ~= data.TowTruckTier + 1 then
		local previous = Economy.TowTrucks[tier - 1]
		return nil, `Buy the {previous and previous.Name or "previous truck"} first`
	end
	return truck, nil
end

-- Price this player pays, after the invite voucher (section 6.3: 50% off the Flatbed).
function Progression.TowTruckCost(data: Types.PlayerData, truck: Economy.TowTruck): number
	return Referral.TowTruckCost(data, truck.Id, truck.Cost)
end

-- Tools (work pieces) --------------------------------------------------------------------------

-- Owned = bought, whether it is placed in the garage or still waiting in the build inventory.
function Progression.OwnsTool(data: Types.PlayerData, toolId: string): boolean
	return (data.BuildInventory[toolId] or 0) > 0 or Progression.HasPlacedTool(data, toolId)
end

-- Work pieces only work when placed (plan 5.3).
function Progression.HasPlacedTool(data: Types.PlayerData, toolId: string): boolean
	return BuildRules.HasPlaced(BuildRules.GetLayout(data.Plot), toolId)
end

-- nil when the tool works; otherwise what the player has to do first.
local function toolMissing(data: Types.PlayerData, toolId: string): string?
	if Progression.HasPlacedTool(data, toolId) then
		return nil
	end
	local tool = Tools.ById[toolId]
	local name = if tool then tool.Name else toolId
	if Progression.OwnsTool(data, toolId) then
		return `Place your {string.lower(name)} in Build mode first`
	end
	return `Buy a {string.lower(name)} first (Garage Lv {if tool then tool.RequiresGarageLevel else "?"})`
end

function Progression.CheckTool(data: Types.PlayerData, toolId: string): (Tools.Tool?, string?)
	local tool = Tools.ById[toolId]
	if not tool then
		return nil, "Unknown tool"
	end
	if Progression.OwnsTool(data, toolId) then
		return nil, "You already have it"
	end
	if data.GarageLevel < tool.RequiresGarageLevel then
		return nil, `Needs Garage Lv {tool.RequiresGarageLevel}`
	end
	return tool, nil
end

-- Vehicle classes ------------------------------------------------------------------------------

function Progression.IsVehicleUnlocked(data: Types.PlayerData, vehicleId: string): (boolean, string?)
	local vehicle = Vehicles.ById[vehicleId]
	if not vehicle or not vehicle.EnabledInGraybox then
		return false, "Not in this build"
	end
	if data.GarageLevel < vehicle.UnlockGarageLevel then
		return false, `Needs Garage Lv {vehicle.UnlockGarageLevel}`
	end
	if data.TowTruckTier < vehicle.RequiresTowTruckTier then
		local truck = Economy.TowTrucks[vehicle.RequiresTowTruckTier]
		return false, `Needs the {truck and truck.Name or "next tow truck"}`
	end
	return true, nil
end

-- Unlocked vehicle ids, most valuable first.
function Progression.UnlockedVehicles(data: Types.PlayerData): { string }
	local unlocked = {}
	for _, vehicle in Vehicles.List do
		if Progression.IsVehicleUnlocked(data, vehicle.Id) then
			table.insert(unlocked, vehicle.Id)
		end
	end
	table.sort(unlocked, function(a, b)
		return Vehicles.ById[a].BaseValue > Vehicles.ById[b].BaseValue
	end)
	return unlocked
end

-- New projects use the most valuable class the player has unlocked (the sim's assumption:
-- "players always build the most valuable vehicle class they can tow").
function Progression.DefaultProjectVehicle(data: Types.PlayerData): string
	return Progression.UnlockedVehicles(data)[1] or Vehicles.STARTER_VEHICLE_ID
end

-- Repair ---------------------------------------------------------------------------------------

function Progression.RepairCost(part: Types.PartInstance): number
	local item = Items.ById[part.ItemId]
	local vehicle = item and Vehicles.ById[item.VehicleId]
	local rarity = Rarities.ById[part.Rarity]
	if not vehicle or not rarity then
		return Tools.REPAIR_COST_MIN
	end
	return math.max(
		Tools.REPAIR_COST_MIN,
		math.floor(vehicle.BaseValue * rarity.ValueMultiplier * Tools.REPAIR_COST_SHARE + 0.5)
	)
end

-- The cost of repairing this part now, or nil and why not.
function Progression.CheckRepair(data: Types.PlayerData, part: Types.PartInstance): (number?, string?)
	local missing = toolMissing(data, Tools.REPAIR_BENCH_ID)
	if missing then
		return nil, missing
	end
	if part.Condition >= Tools.REPAIR_BELOW_CONDITION then
		return nil, `Only parts under {math.floor(Tools.REPAIR_BELOW_CONDITION * 100 + 0.5)}% can be repaired`
	end
	return Progression.RepairCost(part), nil
end

-- Graybox stand-in for the timing mini-game: REPAIR_HITS tries, each lands with REPAIR_HIT_CHANCE
-- and adds REPAIR_GAIN_MIN..MAX condition. Returns the new condition (whole percent, max 100%) and hits.
function Progression.RollRepair(rng: Random, condition: number): (number, number)
	local hits = 0
	local value = condition
	for _ = 1, Tools.REPAIR_HITS do
		if rng:NextNumber() < Tools.REPAIR_HIT_CHANCE then
			hits += 1
			value += rng:NextNumber(Tools.REPAIR_GAIN_MIN, Tools.REPAIR_GAIN_MAX)
		end
	end
	value = math.min(1, math.floor(value * 100 + 0.5) / 100)
	return value, hits
end

-- Paint ----------------------------------------------------------------------------------------

-- nil when the paint job is allowed, otherwise the reason.
function Progression.CheckPaint(data: Types.PlayerData, project: Types.Project?, colourId: string): string?
	local missing = toolMissing(data, Tools.PAINT_BOOTH_ID)
	if missing then
		return missing
	end
	if not project then
		return "No vehicle on that lift"
	end
	local colour = Tools.PaintById[colourId]
	if not colour then
		return "Unknown colour"
	end
	if colour.Premium then
		return "Premium paints are applied from the Shop"
	end
	if project.Paint == colourId then
		return "It's already that colour"
	end
	return nil
end

-- Upgrades panel -------------------------------------------------------------------------------

function Progression.Offers(data: Types.PlayerData): { Types.ShopOffer }
	local offers: { Types.ShopOffer } = {}

	for _, level in Economy.GarageLevels do
		if level.Level == 1 then
			continue
		end
		local status, reason = "Locked", nil :: string?
		if data.GarageLevel >= level.Level then
			status = "Owned"
		elseif level.Level > Economy.MAX_GARAGE_LEVEL then
			reason = "Not in this build"
		elseif level.Level == data.GarageLevel + 1 then
			status = "Available"
		else
			reason = `Needs Garage Lv {level.Level - 1} first`
		end
		table.insert(offers, {
			Kind = "Garage",
			Id = `garage_lv{level.Level}`,
			Name = `Garage Lv {level.Level}`,
			Cost = level.Cost,
			Unlocks = level.Unlocks,
			Status = status,
			LockedReason = reason,
		})
	end

	for _, truck in Economy.TowTrucks do
		if truck.Tier == 1 then
			continue
		end
		local status = "Locked"
		local _, reason = Progression.CheckTowTruck(data, truck.Tier)
		if data.TowTruckTier >= truck.Tier then
			status, reason = "Owned", nil
		elseif reason == nil then
			status = "Available"
		end
		table.insert(offers, {
			Kind = "TowTruck",
			Id = truck.Id,
			Name = truck.Name,
			Cost = Progression.TowTruckCost(data, truck),
			Unlocks = truck.Unlocks,
			Status = status,
			LockedReason = reason,
		})
	end

	for _, tool in Tools.List do
		local status = "Locked"
		local _, reason = Progression.CheckTool(data, tool.Id)
		if Progression.OwnsTool(data, tool.Id) then
			status, reason = "Owned", nil
		elseif reason == nil then
			status = "Available"
		end
		table.insert(offers, {
			Kind = "Tool",
			Id = tool.Id,
			Name = tool.Name,
			Cost = tool.Cost,
			Unlocks = tool.Unlocks,
			Status = status,
			LockedReason = reason,
		})
	end

	return offers
end

return Progression
