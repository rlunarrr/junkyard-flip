--!strict
--!native
--[[
  TerrainBuilder
  Purpose:  Writes the map's terrain (hills, edge mountains, flat pads, graded roads and trails,
            ground materials) into Workspace.Terrain from Map/MapHeight, so the whole landscape
            lives in code and Rojo can sync it. Rojo can't sync Terrain itself, so it's either
            generated when the server starts or baked once into the place (see MapBuilder).
            How: a coarse field every TERRAIN_FIELD_STEP studs holds road level, relief, nearest
            road edge and that road's level; each 4-stud column interpolates it (exact road lookup
            near roads, so road edges stay crisp) and the result is written in 128-stud chunks
            with Terrain:WriteVoxels, nearest-to-spawn first.
  Doc:      Development guideline, section 5.5, 9.5 (terrain for hills), 14 (performance)
  Uses:     Config/Map, Map/MapHeight, Map/RoadNetwork
  Used by:  World/MapBuilder
  Studio:   Workspace.Terrain (attribute MapVersion once generated)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local MapConfig = require(ReplicatedStorage.Shared.Config.Map)
local MapHeight = require(ReplicatedStorage.Shared.Map.MapHeight)
local RoadNetwork = require(ReplicatedStorage.Shared.Map.RoadNetwork)

local TerrainBuilder = {}

export type Options = {
	SyncRadius: number?, -- chunks within this many studs of the spawn are written before Generate returns
	Yield: boolean?, -- false = never yield (command bar bake); default true
}

local VOXEL = MapConfig.VOXEL
local HALF = MapConfig.HALF_SIZE
local STEP = MapConfig.TERRAIN_FIELD_STEP
local FIELD_N = math.floor(2 * HALF / STEP) + 1 -- samples per side
local EXACT_NEAR = 30 -- columns whose coarse edge distance is below this look the road up exactly
local FRAME_BUDGET = 0.04 -- seconds of work between yields

local materialCache: { [string]: Enum.Material } = {}
local function material(name: string): Enum.Material
	local m = materialCache[name]
	if not m then
		m = (Enum.Material :: any)[name] :: Enum.Material
		materialCache[name] = m
	end
	return m
end

type Field = {
	level: { number },
	relief: { number },
	edge: { number },
	roadLevel: { number },
	follow: { number },
	road: { number },
}

local function buildField(maybeYield: () -> ()): Field
	local count = FIELD_N * FIELD_N
	local field: Field = {
		level = table.create(count, 0),
		relief = table.create(count, 0),
		edge = table.create(count, 0),
		roadLevel = table.create(count, 0),
		follow = table.create(count, 0),
		road = table.create(count, 0),
	}
	local radius = MapConfig.ROAD_BLEND + STEP
	for j = 0, FIELD_N - 1 do
		local z = -HALF + j * STEP
		for i = 0, FIELD_N - 1 do
			local x = -HALF + i * STEP
			local k = j * FIELD_N + i + 1
			local level = MapHeight.RoadLevel(x, z)
			field.level[k] = level
			field.relief[k] = MapHeight.Relief(x, z)
			-- No road in reach: edge = reach and road level = own level, so interpolation stays smooth
			field.edge[k] = radius
			field.roadLevel[k] = level
			local near = RoadNetwork.Nearest(x, z, radius)
			if near then
				field.edge[k] = near.Edge
				field.roadLevel[k] = MapHeight.RoadLevel(near.X, near.Z)
				field.follow[k] = near.Follow
				field.road[k] = near.Road
			end
		end
		maybeYield()
	end
	return field
end

-- Bilinear sample of one field array at world (x, z)
local function sample(values: { number }, x: number, z: number): number
	local fx = math.clamp((x + HALF) / STEP, 0, FIELD_N - 1.0001)
	local fz = math.clamp((z + HALF) / STEP, 0, FIELD_N - 1.0001)
	local i, j = math.floor(fx), math.floor(fz)
	local tx, tz = fx - i, fz - j
	local k = j * FIELD_N + i + 1
	local a, b = values[k], values[k + 1]
	local c, d = values[k + FIELD_N], values[k + FIELD_N + 1]
	return (a + (b - a) * tx) + ((c + (d - c) * tx) - (a + (b - a) * tx)) * tz
end

-- Height, nearest-road edge and road index for one column
local function column(field: Field, x: number, z: number): (number, number, number)
	local level = sample(field.level, x, z)
	local relief = sample(field.relief, x, z)
	local edge = sample(field.edge, x, z)
	if edge >= MapConfig.ROAD_BLEND then
		return level + relief, math.huge, 0
	end
	local roadLevel = sample(field.roadLevel, x, z)
	local follow = sample(field.follow, x, z)
	-- Which road: the closest field sample's (only its HillFollow and materials depend on it)
	local fx = math.clamp(math.floor((x + HALF) / STEP + 0.5), 0, FIELD_N - 1)
	local fz = math.clamp(math.floor((z + HALF) / STEP + 0.5), 0, FIELD_N - 1)
	local road = field.road[fz * FIELD_N + fx + 1]
	if edge < EXACT_NEAR then
		local near = RoadNetwork.Nearest(x, z, EXACT_NEAR + STEP)
		if near then
			edge, road, follow = near.Edge, near.Road, near.Follow
			roadLevel = sample(field.level, near.X, near.Z)
		end
	end
	if road == 0 then
		return level + relief, math.huge, 0
	end
	return MapHeight.ComposeParts(level, relief, edge, roadLevel, follow), edge, road
end

local function writeChunk(terrain: Terrain, field: Field, x0: number, z0: number, columns: number)
	-- Heights with a 1-column border (for slopes)
	local n = columns + 2
	local heights = table.create(n * n, 0)
	local edges = table.create(n * n, 0)
	local roads = table.create(n * n, 0)
	local minH, maxH = math.huge, -math.huge
	for j = 0, n - 1 do
		for i = 0, n - 1 do
			local x = x0 + (i - 1) * VOXEL + VOXEL / 2
			local z = z0 + (j - 1) * VOXEL + VOXEL / 2
			local h, e, r = column(field, x, z)
			local k = j * n + i + 1
			heights[k], edges[k], roads[k] = h, e, r
			if i > 0 and i < n - 1 and j > 0 and j < n - 1 then
				minH = math.min(minH, h)
				maxH = math.max(maxH, h)
			end
		end
	end

	local yMin = math.floor((minH - 8) / VOXEL) * VOXEL
	local yMax = math.ceil((maxH + 1) / VOXEL) * VOXEL
	local layers = (yMax - yMin) // VOXEL

	local air = Enum.Material.Air
	local materials = table.create(columns)
	local occupancy = table.create(columns)
	for i = 1, columns do
		local matX = table.create(layers)
		local occX = table.create(layers)
		for y = 1, layers do
			matX[y] = table.create(columns, air)
			occX[y] = table.create(columns, 0)
		end
		materials[i] = matX
		occupancy[i] = occX
	end

	for j = 1, columns do
		for i = 1, columns do
			local k = j * n + i + 1
			local h = heights[k]
			local slope = math.max(
				math.abs(heights[k + 1] - heights[k - 1]),
				math.abs(heights[k + n] - heights[k - n])
			) / (2 * VOXEL)
			local x = x0 + (i - 1) * VOXEL + VOXEL / 2
			local z = z0 + (j - 1) * VOXEL + VOXEL / 2
			local mat = material(MapHeight.Material(x, z, h, slope, edges[k], roads[k]))
			local matX, occX = materials[i], occupancy[i]
			for y = 1, layers do
				local bottom = yMin + (y - 1) * VOXEL
				local occ = (h - bottom) / VOXEL
				if occ <= 0.02 then
					break -- everything above is air (already filled)
				end
				matX[y][j] = mat
				occX[y][j] = if occ > 1 then 1 else occ
			end
		end
	end

	local region = Region3.new(
		Vector3.new(x0, yMin, z0),
		Vector3.new(x0 + columns * VOXEL, yMax, z0 + columns * VOXEL)
	)
	terrain:WriteVoxels(region, VOXEL, materials, occupancy)
end

-- For offline checks (tools/run-map-tests): the column height the generator would write.
TerrainBuilder.BuildField = buildField
TerrainBuilder.ColumnHeight = column

-- Generates the whole map's terrain. With Yield (default), chunks outside SyncRadius are written
-- in the background after this returns.
function TerrainBuilder.Generate(options: Options?)
	local opts = options or {}
	local yield = opts.Yield ~= false
	local syncRadius = opts.SyncRadius or 0
	local terrain = Workspace.Terrain
	local started = os.clock()
	local lastYield = os.clock()
	local syncing = true
	local function maybeYield()
		if yield and not syncing and os.clock() - lastYield > FRAME_BUDGET then
			task.wait()
			lastYield = os.clock()
		end
	end

	local field = buildField(maybeYield)

	local columns = MapConfig.TERRAIN_CHUNK_COLUMNS
	local chunkSize = columns * VOXEL
	local chunks = {}
	for x0 = -HALF, HALF - chunkSize, chunkSize do
		for z0 = -HALF, HALF - chunkSize, chunkSize do
			table.insert(chunks, { x0, z0 })
		end
	end
	local spawn = MapConfig.SPAWN_POSITION
	local function distance(c: { number }): number
		local cx, cz = c[1] + chunkSize / 2, c[2] + chunkSize / 2
		return math.sqrt((cx - spawn.x) ^ 2 + (cz - spawn.z) ^ 2)
	end
	table.sort(chunks, function(a, b)
		return distance(a) < distance(b)
	end)

	local function writeFrom(first: number)
		for index = first, #chunks do
			local c = chunks[index]
			writeChunk(terrain, field, c[1], c[2], columns)
			maybeYield()
		end
		terrain:SetAttribute("MapVersion", MapConfig.VERSION)
		print(`[Map] Terrain generated: {#chunks} chunks in {string.format("%.1f", os.clock() - started)} s`)
	end

	-- Near the spawn first, without yielding, so players never land on missing ground
	local index = 1
	while index <= #chunks and distance(chunks[index]) <= syncRadius do
		writeChunk(terrain, field, chunks[index][1], chunks[index][2], columns)
		index += 1
	end
	syncing = false
	if yield then
		task.spawn(writeFrom, index)
	else
		writeFrom(index)
	end
end

return TerrainBuilder
