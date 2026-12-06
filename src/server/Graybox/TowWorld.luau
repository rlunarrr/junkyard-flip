--!strict
--[[
  TowWorld
  Purpose:  Places the graybox spawn markers for wrecks you can tow home whole, IF there are none
            yet. Once you place markers by hand (any part tagged TowWreckSpawn, front facing -Z),
            this module does nothing.
  Doc:      Development guideline, section 5.4 (Tow trucks), 9 (block out first)
  Uses:     Config/Towing (WRECK_SPOTS), Map/MapHeight; CollectionService tag TowWreckSpawn
  Used by:  Server bootstrap (after GrayboxWorld)
  Studio:   Workspace/Zones/Scrapyard/TowWreckSpawns/TowWreckSpawn_NN (tag: TowWreckSpawn)
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Towing = require(ReplicatedStorage.Shared.Config.Towing)
local MapHeight = require(ReplicatedStorage.Shared.Map.MapHeight)

local TowWorld = {}

local TAG = "TowWreckSpawn"

function TowWorld.Build()
	if #CollectionService:GetTagged(TAG) > 0 then
		return
	end
	local zones = Workspace:FindFirstChild("Zones")
	local parent = zones and zones:FindFirstChild("Scrapyard") or zones or Workspace
	local folder = Instance.new("Folder")
	folder.Name = "TowWreckSpawns"
	folder.Parent = parent
	for index, spot in Towing.WRECK_SPOTS do
		local position = Vector3.new(spot.x, MapHeight.Ground(spot.x, spot.z), spot.z)
		local marker = Instance.new("Part")
		marker.Name = string.format("TowWreckSpawn_%02d", index)
		marker.Anchored = true
		marker.CanCollide = false
		marker.CanQuery = false
		marker.CanTouch = false
		marker.Transparency = 1
		marker.Size = Vector3.new(2, 0.2, 2)
		marker.CFrame = CFrame.new(position + Vector3.new(0, 0.1, 0))
		marker.Parent = folder
		CollectionService:AddTag(marker, TAG)
	end
end

return TowWorld
