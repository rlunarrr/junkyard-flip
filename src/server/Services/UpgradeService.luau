--!strict
--[[
  UpgradeService
  Purpose:  Cash purchases besides garage levels: tow trucks (Flatbed, Heavy wrecker), work pieces
            (repair bench, paint booth) and paint jobs on project cars. Rules live in
            Lib/Progression; this service checks them, spends through EconomyService and saves.
  Doc:      Development guideline, section 3 (Economy rules: sinks), 5.2, 5.3 (Work pieces), 5.4 (Tow trucks)
  Uses:     DataService, EconomyService, VehicleService, AnalyticsService, Progression, Referral, RateLimiter,
            Config/Economy, Config/Tools
  Used by:  nothing
  Remotes:  Upgrade_BuyTowTruck, Upgrade_BuyTool, Upgrade_PaintProject
  Analytics: Sinks: TowTruck_<id>, Tool_<id>, Paint_<colourId>
  Notes:    Graybox: the tow truck is only a number (PlayerData.TowTruckTier) that unlocks pickups;
            no truck spawns yet. Tools go into BuildInventory; they work once placed in build mode
            (BuildService). They can also be bought straight from the build catalogue.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Tools = require(Shared.Config.Tools)
local Remotes = require(Shared.Remotes)
local Lib = script.Parent.Parent.Lib
local Progression = require(Lib.Progression)
local Referral = require(Lib.Referral)
local RateLimiter = require(Lib.RateLimiter)

local DataService = require(script.Parent.DataService)
local EconomyService = require(script.Parent.EconomyService)
local VehicleService = require(script.Parent.VehicleService)
local AnalyticsService = require(script.Parent.AnalyticsService)

local UpgradeService = {}

function UpgradeService.BuyTowTruck(player: Player, tier: number): (boolean, string?)
	local data = DataService.Get(player)
	if not data then
		return false, "Still loading"
	end
	local truck, reason = Progression.CheckTowTruck(data, tier)
	if not truck then
		return false, reason
	end
	local cost = Progression.TowTruckCost(data, truck) -- invite voucher: Flatbed 50% off
	if not EconomyService.TrySpend(player, cost, `TowTruck_{truck.Id}`) then
		return false, `Need ${cost}`
	end
	Referral.UseVoucherFor(data, truck.Id)
	data.TowTruckTier = truck.Tier
	VehicleService.EnsureProjects(player) -- a Flatbed can turn empty lifts into pickup projects
	DataService.MarkChanged(player)
	AnalyticsService.Milestone(player, truck.Name)
	return true, `Bought the {truck.Name}! {truck.Unlocks}`
end

function UpgradeService.BuyTool(player: Player, toolId: string): (boolean, string?)
	local data = DataService.Get(player)
	if not data then
		return false, "Still loading"
	end
	local tool, reason = Progression.CheckTool(data, toolId)
	if not tool then
		return false, reason
	end
	if not EconomyService.TrySpend(player, tool.Cost, `Tool_{tool.Id}`) then
		return false, `Need ${tool.Cost}`
	end
	data.BuildInventory[tool.Id] = (data.BuildInventory[tool.Id] or 0) + 1
	DataService.MarkChanged(player)
	AnalyticsService.Milestone(player, tool.Name)
	return true, `Bought a {tool.Name}! Press Build and place it in your garage to use it.`
end

function UpgradeService.PaintProject(player: Player, lift: string, colourId: string): (boolean, string?)
	local data = DataService.Get(player)
	if not data then
		return false, "Still loading"
	end
	local project = data.Projects[lift]
	local reason = Progression.CheckPaint(data, project, colourId)
	if reason or not project then
		return false, reason
	end
	if not EconomyService.TrySpend(player, Tools.PAINT_JOB_COST, `Paint_{colourId}`) then
		return false, `Need ${Tools.PAINT_JOB_COST}`
	end
	project.Paint = colourId
	DataService.MarkChanged(player)
	return true, `Painted {Tools.PaintById[colourId].Name}`
end

local function bindRemote(name: string, handler: (Player, ...any) -> (boolean, string?))
	Remotes.GetFunction(name).OnServerInvoke = function(player: Player, ...)
		if not RateLimiter.Allow(player, name) then
			return false, "Slow down"
		end
		return handler(player, ...)
	end
end

function UpgradeService.Init() end

function UpgradeService.Start()
	bindRemote(Remotes.Functions.Upgrade_BuyTowTruck, function(player, tier)
		if typeof(tier) ~= "number" or tier ~= math.floor(tier) then
			return false, "Bad request"
		end
		return UpgradeService.BuyTowTruck(player, tier)
	end)
	bindRemote(Remotes.Functions.Upgrade_BuyTool, function(player, toolId)
		if typeof(toolId) ~= "string" then
			return false, "Bad request"
		end
		return UpgradeService.BuyTool(player, toolId)
	end)
	bindRemote(Remotes.Functions.Upgrade_PaintProject, function(player, lift, colourId)
		if typeof(lift) ~= "string" or typeof(colourId) ~= "string" then
			return false, "Bad request"
		end
		return UpgradeService.PaintProject(player, lift, colourId)
	end)
end

return UpgradeService
