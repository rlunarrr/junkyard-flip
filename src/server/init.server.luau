--!strict
--[[
  Server (bootstrap)
  Purpose:  Builds the open map and the drag strip if needed, then initialises and starts every
            service in order.
  Doc:      Development guideline, section 2 (Project setup and code architecture)
  Uses:     World/MapBuilder, Graybox/DragStripWorld, Services/*, Tests/LootAndPriceTests,
            Tests/ProgressionTests, Tests/DrivingTests, Tests/MapTests
  Studio:   ServerScriptService/Server
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Shared.Config.Game)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

-- Create the remotes before any client asks for them.
Remotes.GetEvent(Remotes.Events.Data_StateChanged)

require(script.World.MapBuilder).Build() -- zones, plots, roads; terrain near spawn now, the rest in the background
require(script.Graybox.DragStripWorld).Build()

local Services = script.Services
-- Order matters: a service may only use services listed above it in Start().
local ORDER = {
	"DataService",
	"AnalyticsService",
	"EconomyService",
	"InventoryService",
	"VehicleService",
	"ClientStateService",
	"GarageService",
	"UpgradeService",
	"RepairService",
	"ScavengeService",
	"DriveService",
	"DragStripService",
}

local loaded = {}
for _, name in ORDER do
	loaded[name] = require(Services:FindFirstChild(name) :: ModuleScript) :: any
end
for _, name in ORDER do
	local service = loaded[name]
	if service.Init then
		service.Init()
	end
end
for _, name in ORDER do
	local service = loaded[name]
	if service.Start then
		service.Start()
	end
end

print(`[Server] Junkyard Flip {GameConfig.GAME_VERSION} started`)

if RunService:IsStudio() and GameConfig.RUN_TESTS_IN_STUDIO then
	task.spawn(require(script.Tests.LootAndPriceTests) :: any)
	task.spawn(require(script.Tests.ProgressionTests) :: any)
	task.spawn(require(script.Tests.DrivingTests) :: any)
	task.spawn(require(script.Tests.MapTests) :: any)
end
