--!strict
--[[
  RoadDressing
  Purpose:  Painted lines and road signs for the road network (the road surfaces themselves are
            terrain, see TerrainBuilder). Lines are thin non-colliding parts that follow the
            road's height; they're left out where another road crosses (junctions).
  Doc:      Development guideline, section 9.5 (painted lines, road signs), 5.5 (road signs)
  Uses:     Config/Map, Map/RoadNetwork, Map/MapHeight, Map/MapLayout, World/WorldParts
  Used by:  World/MapBuilder
  Studio:   Workspace/Zones/Roads/{Lines/<RoadName>, Signs}
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local MapConfig = require(ReplicatedStorage.Shared.Config.Map)
local MapHeight = require(ReplicatedStorage.Shared.Map.MapHeight)
local MapLayout = require(ReplicatedStorage.Shared.Map.MapLayout)
local RoadNetwork = require(ReplicatedStorage.Shared.Map.RoadNetwork)
local WorldParts = require(script.Parent.WorldParts)

local RoadDressing = {}

local LINE_LIFT = 0.12 -- studs above the road surface
local YELLOW = Color3.fromRGB(250, 200, 40)
local WHITE = Color3.fromRGB(240, 240, 240)

local function line(name: string, a: Vector3, b: Vector3, width: number, color: Color3, parent: Instance)
	local mid = (a + b) / 2
	local length = (b - a).Magnitude
	local part = WorldParts.Marker(name, Vector3.new(width, 0.2, length), CFrame.lookAt(mid, b), color, parent)
	part.Material = Enum.Material.SmoothPlastic
end

local function buildLines(roadsFolder: Folder)
	local linesFolder = WorldParts.Folder("Lines", roadsFolder)
	for index, road in RoadNetwork.Roads do
		local kind = road.Kind
		if not kind.CentreLine and not kind.EdgeLines then
			continue
		end
		local folder = WorldParts.Folder(road.Name, linesFolder)
		local poly = road.Polyline
		local edgeOffset = kind.Width / 2 - 1.5
		local count = 0
		for i = 2, #poly do
			local a, b = poly[i - 1], poly[i]
			local mx, mz = (a.x + b.x) / 2, (a.z + b.z) / 2
			-- Skip pieces inside a junction (another road's surface within a few studs)
			local other = RoadNetwork.Nearest(mx, mz, 4, index)
			if other and other.Edge < 2 then
				continue
			end
			local ha = MapHeight.Ground(a.x, a.z) + LINE_LIFT
			local hb = MapHeight.Ground(b.x, b.z) + LINE_LIFT
			local pa, pb = Vector3.new(a.x, ha, a.z), Vector3.new(b.x, hb, b.z)
			count += 1
			if kind.CentreLine then
				line(`Centre_{count}`, pa, pb, if kind.EdgeLines then 0.9 else 0.5, YELLOW, folder)
			end
			if kind.EdgeLines then
				local dir = (pb - pa).Unit
				local side = Vector3.new(-dir.Z, 0, dir.X).Unit * edgeOffset
				line(`EdgeL_{count}`, pa - side, pb - side, 0.5, WHITE, folder)
				line(`EdgeR_{count}`, pa + side, pb + side, 0.5, WHITE, folder)
			end
		end
	end
end

-- Direction of the road nearest to (x, z), for turning a sign to face the traffic
local function roadDirection(x: number, z: number): (number, number)
	local best, ux, uz = math.huge, 0, -1
	for _, seg in RoadNetwork.Segments do
		local t = math.clamp((x - seg.ax) * seg.ux + (z - seg.az) * seg.uz, 0, seg.len)
		local px, pz = seg.ax + seg.ux * t, seg.az + seg.uz * t
		local d = (x - px) ^ 2 + (z - pz) ^ 2
		if d < best then
			best, ux, uz = d, seg.ux, seg.uz
		end
	end
	return ux, uz
end

local function buildSigns(roadsFolder: Folder)
	local signs = WorldParts.Folder("Signs", roadsFolder)
	for index, sign in MapConfig.Signs do
		local ux, uz = roadDirection(sign.At.x, sign.At.z)
		WorldParts.RoadSign(
			string.format("RoadSign_%02d", index),
			sign.At.x,
			sign.At.z,
			MapLayout.YawFromDirection(ux, uz), -- board across the road, readable both ways
			sign.Text,
			signs
		)
	end
end

function RoadDressing.Build()
	local zones = WorldParts.Folder("Zones", Workspace)
	if zones:FindFirstChild("Roads") then
		return
	end
	local roads = WorldParts.Folder("Roads", zones)
	buildLines(roads)
	buildSigns(roads)
end

return RoadDressing
