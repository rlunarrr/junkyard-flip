--!strict
--[[
  HeavyHaulWorld
  Purpose:  Fallback Heavy Haul spawn points. If nothing in Workspace is tagged HeavyHaulSpawn
            (the map builds its own), adds two flat invisible markers in the scrapyard, clear of
            the graybox piles and wrecks.
  Doc:      Development guideline, section 6.2 (Heavy Hauls), section 2 (system map: Studio paths)
  Uses:     CollectionService tag HeavyHaulSpawn
  Used by:  HeavyHaulService (Init)
  Studio:   Workspace/Zones/Scrapyard/HeavyHaulSpawnPoints/HeavyHaulSpawnPoint_Scrapyard_01..02
            A spawn point is any BasePart tagged HeavyHaulSpawn; the bus sits on its top face,
            facing its LookVector.
]]

local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")

local TAG = "HeavyHaulSpawn"
local MARKER_SIZE = Vector3.new(30, 1, 50)
local OFFSETS = { Vector3.new(0.37, 0, -0.37), Vector3.new(0.37, 0, 0.37) } -- fraction of yard size

local HeavyHaulWorld = {}

function HeavyHaulWorld.Ensure()
	if #CollectionService:GetTagged(TAG) > 0 then
		return
	end
	local zones = Workspace:FindFirstChild("Zones")
	local scrapyard = zones and zones:FindFirstChild("Scrapyard")
	if not scrapyard then
		warn("[HeavyHaulWorld] No Workspace/Zones/Scrapyard and no HeavyHaulSpawn parts: no Heavy Hauls")
		return
	end
	local ground = scrapyard:FindFirstChild("Ground_Scrapyard") :: BasePart?
	local center = if ground then ground.Position else Vector3.zero
	local size = if ground then ground.Size else Vector3.new(300, 0, 300)
	local groundTop = if ground then ground.Position.Y + ground.Size.Y / 2 else 0

	local folder = Instance.new("Folder")
	folder.Name = "HeavyHaulSpawnPoints"
	folder.Parent = scrapyard
	for index, fraction in OFFSETS do
		local marker = Instance.new("Part")
		marker.Name = string.format("HeavyHaulSpawnPoint_Scrapyard_%02d", index)
		marker.Anchored = true
		marker.CanCollide = false
		marker.CanQuery = false
		marker.Transparency = 1
		marker.Size = MARKER_SIZE
		local position =
			Vector3.new(center.X + fraction.X * size.X, groundTop - MARKER_SIZE.Y / 2, center.Z + fraction.Z * size.Z)
		marker.CFrame = CFrame.lookAt(position, position + Vector3.new(0, 0, -1))
		marker.Parent = folder
		CollectionService:AddTag(marker, TAG)
	end
end

return HeavyHaulWorld
