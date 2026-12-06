--!strict
--!native
--[[
  Map/MapHeight
  Purpose:  The shape of the land: ground height and ground material at any (x, z). One function
            used by the terrain generator, by everything that places parts on the ground (signs,
            petrol stations, props), and by the offline map tests, so they always agree.
            How it works: a gentle "road level" field (low rolling + flat pads for the town,
            scrapyard and drag strip) carries the road network, so road grades stay low and
            junctions meet at the same height. Hills and the edge mountains are added on top,
            faded out near roads (roads are graded flat crosswise; trails keep some bumps).
  Doc:      Development guideline, section 5.5 (Open world map), 9.5 (terrain: keep slopes
            drivable for a starter hatchback on main roads, steeper only off-road)
  Uses:     Config/Map, Map/MapNoise, Map/RoadNetwork
  Used by:  World/TerrainBuilder, World/ZoneBuilder, World/RoadDressing, Tests/MapTests
]]

local MapConfig = require(script.Parent.Parent.Config.Map)
local MapNoise = require(script.Parent.MapNoise)
local RoadNetwork = require(script.Parent.RoadNetwork)

local MapHeight = {}

local noise = MapNoise.new(MapConfig.SEED)

local function smoothstep(edge0: number, edge1: number, x: number): number
	local t = math.clamp((x - edge0) / (edge1 - edge0), 0, 1)
	return t * t * (3 - 2 * t)
end
MapHeight.Smoothstep = smoothstep

-- How far (x, z) is outside a pad's rectangle (0 inside).
local function outside(pad: MapConfig.Pad, x: number, z: number): number
	local dx = math.max(pad.Min.x - x, 0, x - pad.Max.x)
	local dz = math.max(pad.Min.z - z, 0, z - pad.Max.z)
	return math.sqrt(dx * dx + dz * dz)
end

-- The strongest pad influence at (x, z): pad (or nil) and weight 0..1 (1 = on the pad).
function MapHeight.PadAt(x: number, z: number): (MapConfig.Pad?, number)
	local best: MapConfig.Pad? = nil
	local bestWeight = 0
	for _, pad in MapConfig.Pads do
		local w = 1 - smoothstep(0, pad.Blend, outside(pad, x, z))
		if w > bestWeight then
			best, bestWeight = pad, w
		end
	end
	return best, bestWeight
end

-- Height of the road network's "level" at (x, z): low rolling plus flat pads. Every pad blends in
-- by its own weight (not just the strongest), so where two pads' blends overlap there's no step.
function MapHeight.RoadLevel(x: number, z: number): number
	local wave = MapConfig.ROAD_LEVEL_WAVELENGTH
	local level = MapConfig.ROAD_LEVEL_AMPLITUDE * noise:At(x / wave + 11.3, z / wave - 7.9)
	for _, pad in MapConfig.Pads do
		local w = 1 - smoothstep(0, pad.Blend, outside(pad, x, z))
		if w > 0 then
			level += (pad.Height - level) * w
		end
	end
	return level
end

-- Hills and mountains on top of the road level (before fading near roads).
function MapHeight.Relief(x: number, z: number): number
	local maskWave = MapConfig.HILL_MASK_WAVELENGTH
	local mask = math.clamp(noise:At(x / maskWave - 51.2, z / maskWave + 23.4) * 1.6 + 0.3, 0, 1)
	local amplitude = MapConfig.HILL_MIN_AMPLITUDE + (MapConfig.HILL_MAX_AMPLITUDE - MapConfig.HILL_MIN_AMPLITUDE) * mask
	local fbm = noise:At(x / MapConfig.HILL_WAVELENGTH + 3.7, z / MapConfig.HILL_WAVELENGTH + 19.1)
		+ MapConfig.HILL_DETAIL_WEIGHT
			* noise:At(x / MapConfig.HILL_DETAIL_WAVELENGTH - 8.8, z / MapConfig.HILL_DETAIL_WAVELENGTH + 4.4)
	local hills = amplitude * math.clamp(fbm + 0.25, -0.25, 1.6)

	-- Pads flatten the hills (Barn Country keeps a little roll)
	for _, pad in MapConfig.Pads do
		local w = 1 - smoothstep(0, pad.Blend, outside(pad, x, z))
		if w > 0 then
			hills *= 1 - w * (1 - (pad.HillScale or 0))
		end
	end

	-- Edge mountains outside the highway ring keep players in and frame the map
	local edge = math.max(math.abs(x), math.abs(z))
	local t = smoothstep(MapConfig.MOUNTAIN_START, MapConfig.HALF_SIZE - 40, edge)
	local mountains = 0
	if t > 0 then
		local ridge = 1 - math.abs(noise:At(x / 260 + 91.1, z / 260 - 33.3))
		mountains = t * MapConfig.MOUNTAIN_HEIGHT * (0.6 + 0.4 * ridge)
	end
	return hills + mountains
end

-- Ground height from its parts: the road level here, the relief here, and the nearest road
-- (edge distance, road level at its closest centre-line point, how much that road follows hills there).
-- Pass edge = math.huge when there's no road nearby. Shared by Compose and the terrain builder.
function MapHeight.ComposeParts(level: number, relief: number, edge: number, roadLevel: number, hillFollow: number): number
	if edge == math.huge then
		return level + relief
	end
	local s = smoothstep(MapConfig.ROAD_FLAT_MARGIN, MapConfig.ROAD_BLEND, edge)
	local follow = hillFollow + (1 - hillFollow) * s
	return roadLevel + (level - roadLevel) * s + relief * follow
end

-- Ground height at (x, z) given the nearest road (RoadNetwork.Nearest result, or nil for none).
function MapHeight.Compose(x: number, z: number, near: RoadNetwork.Nearest?): number
	local level = MapHeight.RoadLevel(x, z)
	local relief = MapHeight.Relief(x, z)
	if not near then
		return level + relief
	end
	return MapHeight.ComposeParts(level, relief, near.Edge, MapHeight.RoadLevel(near.X, near.Z), near.Follow)
end

-- Exact ground height at (x, z) (slower: looks up the nearest road). Use it to put things on the
-- ground; on a road's centre line it is the road surface.
function MapHeight.Ground(x: number, z: number): number
	return MapHeight.Compose(x, z, RoadNetwork.Nearest(x, z, MapConfig.ROAD_BLEND))
end

-- Terrain material name at (x, z). slope = rise/run of the ground there.
function MapHeight.Material(x: number, z: number, height: number, slope: number, edge: number, road: number): string
	if road ~= 0 and edge < 0 then
		return RoadNetwork.Roads[road].Kind.Material
	end
	if road ~= 0 then
		local kind = RoadNetwork.Roads[road].Kind
		if edge < kind.ShoulderWidth then
			return kind.ShoulderMaterial or kind.Material
		end
	end
	if slope > 1.1 then
		return "Rock"
	end
	if height > 160 + 40 * noise:At(x / 150, z / 150) then
		return if slope > 0.5 then "Rock" else "Slate"
	end
	if slope > 0.6 then
		return "Ground"
	end
	local pad, w = MapHeight.PadAt(x, z)
	if pad and pad.Material and w > 0.98 then
		return pad.Material
	end
	local patch = noise:At(x / 90 - 17.5, z / 90 + 61.2)
	if patch > 0.35 then
		return "LeafyGrass"
	elseif patch < -0.45 then
		return "Ground"
	end
	return "Grass"
end

return MapHeight
