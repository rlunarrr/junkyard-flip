--!strict
--[[
  Server (bootstrap)
  Purpose:  Builds the open map and the drag strip if needed, then initialises and starts every
            service in order.
  Doc:      Development guideline, section 2 (Project setup and code architecture)
  Uses:     World/MapBuilder, Graybox/WorldDressing, Graybox/DragStripWorld, Graybox/TowWorld,
            Services/*,
            Tests/LootAndPriceTests, Tests/ProgressionTests, Tests/DrivingTests, Tests/BuildTests,
            Tests/CrewTests, Tests/MapTests, Tests/DataTests, Tests/ShopTests
  Studio:   ServerScriptService/Server
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Shared.Config.Game)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

-- Create the remotes before any client asks for them.
Remotes.GetEvent(Remotes.Events.Data_StateChanged)

require(script.World.MapBuilder).Build() -- zones, plots, roads; terrain near spawn now, the rest in the background
local WorldDressing = require(script.Graybox.WorldDressing)
WorldDressing.Dress() -- after the map: swaps scrap pile/wreck boxes for models
require(script.Graybox.DragStripWorld).Build()
require(script.Graybox.TowWorld).Build() -- towable wreck spawn markers in the scrapyard

local Services = script.Services
-- Order matters: a service may only use services listed above it in Start().
local ORDER = {
	"DataService",
	"AnalyticsService",
	"CrewService", -- before EconomyService: the Crew Boost is read there
	"EconomyService",
	"InventoryService",
	"VehicleService",
	"ClientStateService",
	"MeshLibraryService",
	"GarageService",
	"BuildService",
	"UpgradeService",
	"RepairService",
	"ScavengeService",
	"DriveService",
	"DragStripService",
	"TowService",
	"ReferralService",
	"HeavyHaulService",
	"ShopService", -- last: uses ScavengeService (drone), VehicleService (sales), GarageService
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

-- Re-dress the scrapyard (and rebuild the Studio gallery) when Blender meshes arrive.
local showGallery = RunService:IsStudio() and GameConfig.SHOW_MODEL_GALLERY
local ModelGallery = if showGallery then require(script.Dev.ModelGallery) :: any else nil
if ModelGallery then
	task.spawn(ModelGallery.Build)
end
local redressQueued = false
loaded.MeshLibraryService.OnLoaded(function()
	if redressQueued then
		return
	end
	redressQueued = true
	task.delay(2, function() -- batch: assets arrive one by one
		redressQueued = false
		WorldDressing.Dress()
		if ModelGallery then
			ModelGallery.Build()
		end
	end)
end)

if RunService:IsStudio() and GameConfig.RUN_TESTS_IN_STUDIO then
	task.spawn(require(script.Tests.LootAndPriceTests) :: any)
	task.spawn(require(script.Tests.ProgressionTests) :: any)
	task.spawn(require(script.Tests.DrivingTests) :: any)
	task.spawn(require(script.Tests.CrewTests) :: any)
	task.spawn(require(script.Tests.BuildTests) :: any)
	task.spawn(require(script.Tests.MapTests) :: any)
	task.spawn(require(script.Tests.DataTests) :: any)
	task.spawn(require(script.Tests.ShopTests) :: any)
end
