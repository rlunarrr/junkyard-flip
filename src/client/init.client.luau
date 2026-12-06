--!strict
--[[
  Client (bootstrap)
  Purpose:  Initialises and starts every controller in order. Controllers only show things and
            send requests; the server decides everything that matters.
  Doc:      Development guideline, section 2 (Project setup and code architecture)
  Uses:     Controllers/*
  Studio:   StarterPlayer/StarterPlayerScripts/Client
]]

local Controllers = script.Controllers
local ORDER = {
	"DataStatusController", -- first: covers the screen until saved data has loaded
	"StateController",
	"SoundController", -- before UIController: the UI plays clicks and stingers through it
	"UIController", -- starts UI/Skin, which styles every ScreenGui made after it
	"FXController",
	"OnboardingController",
	"DriveController",
	"CrewController",
	"HeavyHaulController", -- after CrewController: it adds its card to CrewHUD
	"BuildController",
	"MapController",
	"ShopController", -- after UIController: adds its Shop button to the HUD rail
}

local loaded = {}
for _, name in ORDER do
	loaded[name] = require(Controllers:FindFirstChild(name) :: ModuleScript) :: any
end
for _, name in ORDER do
	if loaded[name].Init then
		loaded[name].Init()
	end
end
for _, name in ORDER do
	if loaded[name].Start then
		loaded[name].Start()
	end
end
