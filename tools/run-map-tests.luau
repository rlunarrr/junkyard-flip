--[[
  tools/run-map-tests.luau
  Purpose:  Runs the pure map modules and Tests/MapTests outside Roblox, with Lune:
              lune run tools/run-map-tests            (layout tests)
              lune run tools/run-map-tests -- --png   (also writes map-overview.ppm, a top view)
            Fakes just enough of Roblox (`script`, `game:GetService("ReplicatedStorage")`,
            `require` of a script path) to load Rojo-style modules from src/.
  Doc:      Development guideline, section 15.2 (Testing)
]]

local fs = require("@lune/fs")
local luau = require("@lune/luau")
local process = require("@lune/process")
local roblox = require("@lune/roblox")

local cache = {}

local function makeRef(path: string)
	return setmetatable({ __path = path }, {
		__index = function(self, key)
			if key == "Parent" then
				return makeRef(string.match(path, "^(.*)/[^/]+$") or "")
			end
			return makeRef(path .. "/" .. key)
		end,
	})
end

local loadModule

local function fakeRequire(ref)
	local path = if type(ref) == "table" then rawget(ref, "__path") else ref
	return loadModule(path)
end

loadModule = function(path: string)
	if cache[path] ~= nil then
		return cache[path]
	end
	local file = path .. ".luau"
	if not fs.isFile(file) then
		file = path .. "/init.luau"
	end
	local source = fs.readFile(file)
	local env = setmetatable({
		script = makeRef(path),
		require = fakeRequire,
		Vector3 = roblox.Vector3,
		Vector2 = roblox.Vector2,
		Color3 = roblox.Color3,
		CFrame = roblox.CFrame,
		game = {
			GetService = function(_, name)
				if name == "Workspace" then
					return {}
				end
				assert(name == "ReplicatedStorage", "only ReplicatedStorage and Workspace are faked: " .. name)
				return makeRef("src/shared/__rs")
			end,
		},
	}, { __index = _G })
	local fn = luau.load(source, { debugName = file, environment = env })
	local result = fn()
	cache[path] = result
	return result
end

-- ReplicatedStorage.Shared -> src/shared
local originalLoad = loadModule
loadModule = function(path: string)
	path = string.gsub(path, "^src/shared/__rs/Shared", "src/shared")
	return originalLoad(path)
end

local runTests = loadModule("src/server/Tests/MapTests")
local ok = runTests()

if table.find(process.args, "--terrain") then
	-- Compare the terrain generator's fast column heights with the exact MapHeight.Ground
	local MapHeight = loadModule("src/shared/Map/MapHeight")
	local TerrainBuilder = loadModule("src/server/World/TerrainBuilder")
	local t0 = os.clock()
	local field = TerrainBuilder.BuildField(function() end)
	print(string.format("coarse field: %.2f s", os.clock() - t0))
	local worst, worstX, worstZ, total, n = 0, 0, 0, 0, 0
	t0 = os.clock()
	for x = -2046, 2046, 12 do
		for z = -2046, 2046, 12 do
			local h = TerrainBuilder.ColumnHeight(field, x, z)
			local exact = MapHeight.Ground(x, z)
			local d = math.abs(h - exact)
			total += d
			n += 1
			if d > worst then
				worst, worstX, worstZ = d, x, z
			end
		end
	end
	local RoadNetwork = loadModule("src/shared/Map/RoadNetwork")
	local near = RoadNetwork.Nearest(worstX, worstZ, 150)
	print("worst near:", near and near.Edge, near and near.Road and RoadNetwork.Roads[near.Road].Name, near and near.Follow)
	for dx = -8, 8, 4 do
		print(dx, TerrainBuilder.ColumnHeight(field, worstX + dx, worstZ), MapHeight.Ground(worstX + dx, worstZ))
	end
	print(string.format("%d columns in %.2f s; mean diff %.3f, worst %.2f at (%d, %d)", n, os.clock() - t0, total / n, worst, worstX, worstZ))
end

if table.find(process.args, "--timing") then
	-- How long the generator's maths takes for the whole map (WriteVoxels itself not included)
	local MapHeight = loadModule("src/shared/Map/MapHeight")
	local TerrainBuilder = loadModule("src/server/World/TerrainBuilder")
	local t0 = os.clock()
	local field = TerrainBuilder.BuildField(function() end)
	local t1 = os.clock()
	local count = 0
	for x = -2046, 2046, 4 do
		for z = -2046, 2046, 4 do
			local h, e, r = TerrainBuilder.ColumnHeight(field, x, z)
			MapHeight.Material(x, z, h, 0.1, e, r)
			count += 1
		end
	end
	print(string.format("field %.1f s, %d columns + materials %.1f s", t1 - t0, count, os.clock() - t1))
end

if table.find(process.args, "--png") then
	-- Top view: height shaded, roads drawn, written as a binary PPM (convert with any viewer)
	local MapConfig = loadModule("src/shared/Config/Map")
	local MapHeight = loadModule("src/shared/Map/MapHeight")
	local RoadNetwork = loadModule("src/shared/Map/RoadNetwork")
	local size = 512
	local half = MapConfig.HALF_SIZE
	local step = half * 2 / size
	local colors = {
		Asphalt = { 70, 70, 75 },
		Pavement = { 150, 150, 150 },
		Ground = { 120, 90, 60 },
		Sand = { 200, 180, 130 },
		Grass = { 90, 140, 70 },
		LeafyGrass = { 70, 120, 55 },
		Rock = { 110, 105, 100 },
		Slate = { 85, 85, 90 },
	}
	local buf = {}
	for j = 0, size - 1 do
		for i = 0, size - 1 do
			local x = -half + (i + 0.5) * step
			local z = -half + (j + 0.5) * step
			local near = RoadNetwork.Nearest(x, z, MapConfig.ROAD_BLEND)
			local edge, road = math.huge, 0
			if near then
				edge, road = near.Edge, near.Road
			end
			local h = MapHeight.Compose(x, z, near)
			local hx = MapHeight.Compose(x + 4, z, near)
			local hz = MapHeight.Compose(x, z + 4, near)
			local slope = math.max(math.abs(hx - h), math.abs(hz - h)) / 4
			local mat = MapHeight.Material(x, z, h, slope, edge, road)
			local c = colors[mat] or { 255, 0, 255 }
			local shade = math.clamp(0.8 + (hx - h) * 0.25 + h / 300, 0.35, 1.4)
			table.insert(buf, string.char(
				math.clamp(math.floor(c[1] * shade), 0, 255),
				math.clamp(math.floor(c[2] * shade), 0, 255),
				math.clamp(math.floor(c[3] * shade), 0, 255)
			))
		end
	end
	fs.writeFile("map-overview.ppm", `P6\n{size} {size}\n255\n` .. table.concat(buf))
	print("wrote map-overview.ppm")
end

process.exit(if ok then 0 else 1)
