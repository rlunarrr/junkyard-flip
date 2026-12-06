--!strict
--[[
  Server (bootstrap)
  Purpose:  Builds the graybox world if needed, then initialises and starts every service in order.
  Doc:      Development guideline, section 2 (Project setup and code architecture)
  Uses:     Graybox/GrayboxWorld, Graybox/DragStripWorld, Graybox/TowWorld, Services/*, Tests/LootAndPriceTests,
            Tests/ProgressionTests, Tests/DrivingTests
  Studio:   ServerScriptService/Server
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local GameConfig = require(ReplicatedStorage.Shared.Config.Game)
local Remotes = require(ReplicatedStorage.Shared.Remotes)

-- Create the remotes before any client asks for them.
Remotes.GetEvent(Remotes.Events.Data_StateChanged)

require(script.Graybox.GrayboxWorld).Build()
require(script.Graybox.DragStripWorld).Build() -- after GrayboxWorld: it places a car pad per garage plot
require(script.Graybox.TowWorld).Build() -- towable wreck spawn markers in the scrapyard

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
	"TowService",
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
end
