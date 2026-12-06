--!strict
--[[
  Map/MapLayout
  Purpose:  Positions derived from Config/Map that more than one system needs: plot rotations,
            driveway and car spawn spots, scrap pile and wreck spots, landmark spots. Pure maths.
  Doc:      Development guideline, section 5.1 (plots: every plot has a driveway onto the road
            network), 5.5, 9.1 (Scrapyard)
  Uses:     Config/Map
  Used by:  World/ZoneBuilder, Graybox/DragStripWorld, MapController, Tests/MapTests
]]

local MapConfig = require(script.Parent.Parent.Config.Map)

type Point = MapConfig.Point

local MapLayout = {}

local FACING: { [string]: Point } = {
	N = { x = 0, z = -1 },
	S = { x = 0, z = 1 },
	E = { x = 1, z = 0 },
	W = { x = -1, z = 0 },
}
-- Yaw (radians about +Y) that turns local -Z to face this way: CFrame.Angles(0, yaw, 0)
local YAW: { [string]: number } = { N = 0, S = math.pi, E = -math.pi / 2, W = math.pi / 2 }

function MapLayout.FacingVector(facing: string): Point
	return assert(FACING[facing], `unknown facing {facing}`)
end

function MapLayout.FacingYaw(facing: string): number
	return assert(YAW[facing], `unknown facing {facing}`)
end

-- Yaw that turns local -Z towards direction (dx, dz).
function MapLayout.YawFromDirection(dx: number, dz: number): number
	return math.atan2(-dx, -dz)
end

-- Where a plot's car spawn pad goes: middle of the driveway apron, facing out onto the street.
function MapLayout.DriveSpawn(plot: MapConfig.Plot): (Point, number)
	local f = MapLayout.FacingVector(plot.Facing)
	local d = MapConfig.PLOT_SIZE / 2 + MapConfig.DRIVEWAY_LENGTH / 2
	return { x = plot.Center.x + f.x * d, z = plot.Center.z + f.z * d }, MapLayout.FacingYaw(plot.Facing)
end

-- Rectangle (min, max) a plot covers, including its driveway apron.
function MapLayout.PlotBounds(plot: MapConfig.Plot, includeDriveway: boolean): (Point, Point)
	local half = MapConfig.PLOT_SIZE / 2
	local minX, maxX = plot.Center.x - half, plot.Center.x + half
	local minZ, maxZ = plot.Center.z - half, plot.Center.z + half
	if includeDriveway then
		local f = MapLayout.FacingVector(plot.Facing)
		local d = MapConfig.DRIVEWAY_LENGTH
		if f.x > 0 then
			maxX += d
		elseif f.x < 0 then
			minX -= d
		elseif f.z > 0 then
			maxZ += d
		else
			minZ -= d
		end
	end
	return { x = minX, z = minZ }, { x = maxX, z = maxZ }
end

-- Landmarks inside the scrapyard (section 9.1 hero landmarks), offsets from its centre
MapLayout.ScrapyardLandmarks = {
	Crane = { x = -880, z = -170 },
	CarStack = { x = -760, z = 205 },
	TyreTower = { x = -960, z = 110 },
	Office = { x = -600, z = 220 }, -- by the gate
}

local function dist(a: Point, b: Point): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

-- Scavenge spots: piles first (closest to the gate), then wrecks. Kept inside the search area,
-- off the lane, and apart from each other, so the first searches are a short walk from spawn.
function MapLayout.ScrapSources(): ({ Point }, { Point })
	local area = MapConfig.SCRAPYARD_SEARCH_AREA
	local gate = MapConfig.Zones[1].Gate :: Point
	local candidates: { Point } = {}
	for x = area.Max.x - 10, area.Min.x, -25 do
		for z = area.Min.z, area.Max.z, 25 do
			if math.abs(z) >= 40 then
				table.insert(candidates, { x = x, z = z })
			end
		end
	end
	table.sort(candidates, function(a, b)
		local da, db = dist(a, gate), dist(b, gate)
		if da == db then
			return a.z < b.z
		end
		return da < db
	end)
	local taken: { Point } = {}
	local function pick(count: number, spacing: number): { Point }
		local out: { Point } = {}
		for _, c in candidates do
			if #out >= count then
				break
			end
			local ok = true
			for _, t in taken do
				if dist(c, t) < spacing then
					ok = false
					break
				end
			end
			if ok then
				table.insert(out, c)
				table.insert(taken, c)
			end
		end
		return out
	end
	local piles = pick(MapConfig.SCRAPYARD_PILES, 30)
	local wrecks = pick(MapConfig.SCRAPYARD_WRECKS, 40)
	return piles, wrecks
end

-- Drag strip start line as a position and the yaw facing down the strip.
function MapLayout.DragStart(): (Point, number)
	local d = MapConfig.DRAG_DIRECTION
	return MapConfig.DRAG_START, MapLayout.YawFromDirection(d.x, d.z)
end

-- Zone a point is in (nil = open country).
function MapLayout.ZoneAt(x: number, z: number): MapConfig.Zone?
	for _, zone in MapConfig.Zones do
		if x >= zone.Min.x and x <= zone.Max.x and z >= zone.Min.z and z <= zone.Max.z then
			return zone
		end
	end
	return nil
end

return MapLayout
