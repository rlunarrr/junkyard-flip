--!strict
--[[
  MapTests
  Purpose:  Automated checks for the version 1 open map layout (section 5.5 "Done when", 9.5):
            - every road joins the network, and every area can be reached by road from the ring
            - main roads stay under their max grade (starter hatchback can drive them), the drag
              strip is dead flat, and no ground is near the fall-off height
            - plots: inside the town, 240 x 240, never touching each other or a road, and each
              driveway reaches a street
            - spawn faces the scrapyard gate and is close to it (section 9.4)
            - scrap piles and wrecks sit inside the scrapyard, off the lane, apart
            - every zone gate and petrol station is reachable by road
            Pure maths (no Instances), so it also runs offline with Lune (tools/run-map-tests).
            Runs in Studio on Play when Config/Game.RUN_TESTS_IN_STUDIO is true. Output: Output window.
  Doc:      Development guideline, section 5.5, 9.5, 15.2 (Testing)
  Uses:     Config/Map, Config/Driving, Map/RoadNetwork, Map/MapHeight, Map/MapLayout
  Used by:  Server bootstrap
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local MapConfig = require(Shared.Config.Map)
local Driving = require(Shared.Config.Driving)
local RoadNetwork = require(Shared.Map.RoadNetwork)
local MapHeight = require(Shared.Map.MapHeight)
local MapLayout = require(Shared.Map.MapLayout)

type Point = MapConfig.Point

local failures = 0
local function check(ok: boolean, message: string)
	if not ok then
		failures += 1
		warn(`[MapTests] FAIL: {message}`)
	end
end

local function dist(a: Point, b: Point): number
	return math.sqrt((a.x - b.x) ^ 2 + (a.z - b.z) ^ 2)
end

-- Edge distance from (x, z) to one road (ignores every other road).
local function edgeToRoad(roadIndex: number, x: number, z: number): number
	local best = math.huge
	for _, seg in RoadNetwork.Segments do
		if seg.road ~= roadIndex then
			continue
		end
		local t = math.clamp((x - seg.ax) * seg.ux + (z - seg.az) * seg.uz, 0, seg.len)
		local px, pz = seg.ax + seg.ux * t, seg.az + seg.uz * t
		best = math.min(best, math.sqrt((x - px) ^ 2 + (z - pz) ^ 2) - seg.halfWidth)
	end
	return best
end

local function testConnectivity()
	local roads = RoadNetwork.Roads
	local links: { [number]: { number } } = {}
	for i = 1, #roads do
		links[i] = {}
	end
	for i, road in roads do
		local ends = { road.Polyline[1], road.Polyline[#road.Polyline] }
		local joined = MapConfig.Roads[i].Closed == true
		for _, p in ends do
			for j = 1, #roads do
				if j ~= i and edgeToRoad(j, p.x, p.z) < 0 then
					table.insert(links[i], j)
					table.insert(links[j], i)
					joined = true
				end
			end
		end
		check(joined, `road {road.Name} doesn't start or end on another road`)
	end
	-- Everything reachable from the highway ring
	local seen = { [1] = true }
	local queue = { 1 }
	while #queue > 0 do
		local i = table.remove(queue, 1) :: number
		for _, j in links[i] do
			if not seen[j] then
				seen[j] = true
				table.insert(queue, j)
			end
		end
	end
	for i, road in roads do
		check(seen[i] == true, `road {road.Name} can't be reached from the highway ring`)
	end
end

local function testGrades()
	for index, road in RoadNetwork.Roads do
		local maxGrade = 0
		local worstAt: Point = road.Polyline[1]
		local poly = road.Polyline
		-- Sample every ~8 studs along the centre line
		local prevX, prevZ = poly[1].x, poly[1].z
		local prevH = MapHeight.Ground(prevX, prevZ)
		for i = 2, #poly do
			local a, b = poly[i - 1], poly[i]
			local len = dist(a, b)
			local steps = math.max(1, math.ceil(len / 8))
			for k = 1, steps do
				local x = a.x + (b.x - a.x) * k / steps
				local z = a.z + (b.z - a.z) * k / steps
				local h = MapHeight.Ground(x, z)
				local run = math.sqrt((x - prevX) ^ 2 + (z - prevZ) ^ 2)
				if run > 0.5 then
					local grade = math.abs(h - prevH) / run
					if grade > maxGrade then
						maxGrade, worstAt = grade, { x = x, z = z }
					end
				end
				prevX, prevZ, prevH = x, z, h
			end
		end
		check(
			maxGrade <= road.Kind.MaxGrade + 0.002,
			`road {road.Name} grade {string.format("%.1f", maxGrade * 100)}% > {road.Kind.MaxGrade * 100}% near ({math.floor(
				worstAt.x
			)}, {math.floor(worstAt.z)})`
		)
	end
end

local function testGroundHeights()
	local low, high = math.huge, -math.huge
	local step = 64
	for x = -MapConfig.HALF_SIZE, MapConfig.HALF_SIZE, step do
		for z = -MapConfig.HALF_SIZE, MapConfig.HALF_SIZE, step do
			local h = MapHeight.Ground(x, z)
			low = math.min(low, h)
			high = math.max(high, h)
		end
	end
	check(low > MapConfig.FALL_LIMIT_Y + 20, `lowest ground {math.floor(low)} is too close to the fall limit`)
	check(high < 400, `highest ground {math.floor(high)} is taller than expected`)
end

local function testPlots()
	local townPad = MapConfig.Pads[1]
	check(#MapConfig.Plots == 8, "section 5.1: 8 plots per server")
	for i, plot in MapConfig.Plots do
		local min, max = MapLayout.PlotBounds(plot, false)
		check(
			min.x >= townPad.Min.x and max.x <= townPad.Max.x and min.z >= townPad.Min.z and max.z <= townPad.Max.z,
			`{plot.Name} isn't inside the flat town pad`
		)
		-- No road or pavement on the plot (sample every 8 studs)
		local clear = true
		for x = min.x, max.x, 8 do
			for z = min.z, max.z, 8 do
				local near = RoadNetwork.Nearest(x, z, 8)
				if near and near.Edge < RoadNetwork.Roads[near.Road].Kind.ShoulderWidth then
					clear = false
				end
			end
		end
		check(clear, `{plot.Name} overlaps a road`)
		-- Flat
		check(math.abs(MapHeight.Ground(plot.Center.x, plot.Center.z)) < 0.01, `{plot.Name} isn't at height 0`)
		-- Driveway reaches a street: the end of the apron touches road or pavement
		local spawnAt, _ = MapLayout.DriveSpawn(plot)
		local f = MapLayout.FacingVector(plot.Facing)
		local tip = {
			x = spawnAt.x + f.x * (MapConfig.DRIVEWAY_LENGTH / 2 + 1),
			z = spawnAt.z + f.z * (MapConfig.DRIVEWAY_LENGTH / 2 + 1),
		}
		local near = RoadNetwork.Nearest(tip.x, tip.z, 4)
		check(
			near ~= nil and near.Edge < RoadNetwork.Roads[near.Road].Kind.ShoulderWidth + 0.5,
			`{plot.Name} driveway doesn't reach a street`
		)
		-- Plots never touch each other (with driveways)
		for j = i + 1, #MapConfig.Plots do
			local other = MapConfig.Plots[j]
			local aMin, aMax = MapLayout.PlotBounds(plot, true)
			local bMin, bMax = MapLayout.PlotBounds(other, true)
			local overlap = aMin.x < bMax.x and bMin.x < aMax.x and aMin.z < bMax.z and bMin.z < aMax.z
			check(not overlap, `{plot.Name} touches {other.Name}`)
		end
		check(plot.Name == string.format("GaragePlot_%02d", i), `plot {i} should be named GaragePlot_{i}`)
	end
	-- Numbered nearest-to-spawn first
	for i = 2, #MapConfig.Plots do
		local a = dist(MapConfig.Plots[i - 1].Center, MapConfig.SPAWN_POSITION)
		local b = dist(MapConfig.Plots[i].Center, MapConfig.SPAWN_POSITION)
		check(a <= b + 1, `{MapConfig.Plots[i].Name} is closer to spawn than the plot before it`)
	end
end

local function testDragStrip()
	local start, yaw = MapLayout.DragStart()
	local d = MapConfig.DRAG_DIRECTION
	local total = Driving.DRAG_LENGTH_STUDS + 500 + 80 -- strip + run-off + turn-around (DragStripWorld)
	local h0 = MapHeight.Ground(start.x, start.z)
	local flat = true
	for s = -40, total, 10 do
		for _, side in { -30, 0, 30 } do
			local x = start.x + d.x * s - d.z * side
			local z = start.z + d.z * s + d.x * side
			if math.abs(MapHeight.Ground(x, z) - h0) > 0.01 then
				flat = false
			end
		end
	end
	check(flat, "the drag strip and its run-off aren't perfectly flat")
	local finishX = start.x + d.x * total
	local finishZ = start.z + d.z * total
	local ring = MapConfig.RING_HALF - MapConfig.RoadKinds.Highway.Width
	check(math.abs(finishX) < ring and math.abs(finishZ) < ring, "the drag strip runs into the highway ring")
	check(math.abs(-math.sin(yaw) - d.x) < 1e-6 and math.abs(-math.cos(yaw) - d.z) < 1e-6, "drag strip yaw")
	local strip = RoadNetwork.FindRoad("DragStrip")
	check(strip ~= nil, "no DragStrip road")
end

local function testSpawnAndScrapyard()
	local spawn = MapConfig.SPAWN_POSITION
	local gate = MapConfig.Zones[1].Gate :: Point
	local toGate = { x = gate.x - spawn.x, z = gate.z - spawn.z }
	local len = math.sqrt(toGate.x ^ 2 + toGate.z ^ 2)
	local look = MapConfig.SPAWN_LOOK
	check(len < 200, `spawn is {math.floor(len)} studs from the scrapyard gate (section 9.4: first thing seen)`)
	check((toGate.x * look.x + toGate.z * look.z) / len > 0.95, "spawn doesn't face the scrapyard gate")

	local piles, wrecks = MapLayout.ScrapSources()
	check(#piles == MapConfig.SCRAPYARD_PILES, `expected {MapConfig.SCRAPYARD_PILES} pile spots, got {#piles}`)
	check(#wrecks == MapConfig.SCRAPYARD_WRECKS, `expected {MapConfig.SCRAPYARD_WRECKS} wreck spots, got {#wrecks}`)
	local all = table.clone(piles)
	for _, w in wrecks do
		table.insert(all, w)
	end
	for _, extra in MapConfig.HEAVY_HAUL_SPOTS do
		table.insert(all, extra)
	end
	for i, p in all do
		local zone = MapLayout.ZoneAt(p.x, p.z)
		check(zone ~= nil and zone.Id == "Scrapyard", `scavenge spot {i} isn't inside the scrapyard`)
		local near = RoadNetwork.Nearest(p.x, p.z, 10)
		check(near == nil, `scavenge spot {i} is on or next to the lane`)
		for j = i + 1, #all do
			check(dist(p, all[j]) >= 28, `scavenge spots {i} and {j} are too close`)
		end
		check(math.abs(MapHeight.Ground(p.x, p.z)) < 0.01, `scavenge spot {i} isn't on flat ground`)
	end
	-- The nearest pile is a short walk from spawn
	local nearest = math.huge
	for _, p in piles do
		nearest = math.min(nearest, dist(p, spawn))
	end
	check(nearest < 260, `nearest pile is {math.floor(nearest)} studs from spawn`)
end

local function testZonesAndStations()
	for _, zone in MapConfig.Zones do
		if zone.Gate then
			local near = RoadNetwork.Nearest(zone.Gate.x, zone.Gate.z, 30)
			check(near ~= nil, `{zone.Name} gate has no road to it`)
		end
		check(zone.Status == "Open" or zone.Status == "ComingSoon", `{zone.Name} has unknown status {zone.Status}`)
	end
	for _, station in MapConfig.PETROL_STATIONS do
		local near = RoadNetwork.Nearest(station.Center.x, station.Center.z, 60)
		check(near ~= nil and near.Edge > 10, `{station.Name} should sit beside a road, not on it`)
	end
	for index, sign in MapConfig.Signs do
		local near = RoadNetwork.Nearest(sign.At.x, sign.At.z, 40)
		local shoulder = if near then RoadNetwork.Roads[near.Road].Kind.ShoulderWidth else 0
		check(near ~= nil and near.Edge > shoulder and near.Edge < shoulder + 30, `road sign {index} ("{sign.Text}") should stand just beside a road`)
	end
	-- Ring perimeter: long straights for top speed
	local ring = RoadNetwork.FindRoad("HighwayRing")
	check(ring ~= nil and ring.Length > 10000, "highway ring is shorter than 10,000 studs")
	check(MapConfig.HALF_SIZE * 2 >= 4000, "map is smaller than version 1's 4,000 x 4,000")
	for _, road in RoadNetwork.Roads do
		for _, p in road.Polyline do
			if math.abs(p.x) > MapConfig.HALF_SIZE - 300 or math.abs(p.z) > MapConfig.HALF_SIZE - 300 then
				check(false, `road {road.Name} runs into the edge mountains`)
				break
			end
		end
	end
end

return function(): boolean
	failures = 0
	local started = os.clock()
	testConnectivity()
	testGrades()
	testGroundHeights()
	testPlots()
	testDragStrip()
	testSpawnAndScrapyard()
	testZonesAndStations()
	if failures == 0 then
		print(`[Tests] Map layout tests passed ({string.format("%.2f", os.clock() - started)} s)`)
	else
		warn(`[Tests] {failures} map layout test(s) FAILED (see above)`)
	end
	return failures == 0
end
