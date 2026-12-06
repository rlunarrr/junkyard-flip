--!strict
--[[
  ZoneBuilder
  Purpose:  Builds the map's parts (everything that isn't terrain) from Config/Map, each block
            only IF it isn't already in Workspace (build it by hand with the same names, tags and
            attributes and this module leaves it alone):
            - Town: 8 garage plots (240 x 240) with driveways and car spawn pads, the spawn
              square (spawn facing the scrapyard gate, Sell Lot, shop stand, ground arrow)
            - Scrapyard (zone 1): fence, "SCRAP HERE" gate, scrap piles, wrecks, landmarks
              (crane, car stack, tyre tower, office), Heavy Haul spawn markers
            - Locked zones (Barn Country): fence, closed gate with a price sign, a teaser barn
            - Petrol stations (landmarks; later fast travel and safe vehicle spawns)
            - Invisible walls at the map edge
  Doc:      Development guideline, section 5.1, 5.5 (map rules), 9.1 (Scrapyard), 9.4 (Spawn and
            Sell Lot), 9.5 (petrol stations as landmarks)
  Uses:     Config/Map, Map/MapLayout, Map/MapHeight, World/WorldParts;
            CollectionService tags GaragePlot, DriveSpawn, ScavengeSource, HeavyHaulSpawn, PetrolStation
  Used by:  World/MapBuilder
  Studio:   Workspace/Zones/{Garages, Town, Scrapyard, BarnCountry, PetrolStations, MapBoundary}
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local MapConfig = require(ReplicatedStorage.Shared.Config.Map)
local MapHeight = require(ReplicatedStorage.Shared.Map.MapHeight)
local MapLayout = require(ReplicatedStorage.Shared.Map.MapLayout)
local WorldParts = require(script.Parent.WorldParts)

local Folder = WorldParts.Folder
local Block = WorldParts.Block
local Marker = WorldParts.Marker

local ZoneBuilder = {}

local CONCRETE = Color3.fromRGB(160, 160, 160)
local RUST = Color3.fromRGB(150, 85, 50)
local YELLOW = Color3.fromRGB(255, 200, 40)

local function v3(p: MapConfig.Point, y: number): Vector3
	return Vector3.new(p.x, y, p.z)
end

-- ===== Town: plots, driveways, car spawn pads =====

local function buildGarages(zones: Folder)
	if zones:FindFirstChild("Garages") then
		return
	end
	local garages = Folder("Garages", zones)
	local spawns = Folder("DriveSpawns", garages)
	local size = MapConfig.PLOT_SIZE
	for _, plot in MapConfig.Plots do
		local yaw = MapLayout.FacingYaw(plot.Facing)
		local rotation = CFrame.Angles(0, yaw, 0)
		local pad = Block(
			plot.Name,
			Vector3.new(size, MapConfig.PLOT_THICKNESS, size),
			CFrame.new(plot.Center.x, MapConfig.PLOT_THICKNESS / 2, plot.Center.z) * rotation,
			CONCRETE,
			garages,
			Enum.Material.Concrete
		)
		pad:SetAttribute("MaxSize", size)
		CollectionService:AddTag(pad, "GaragePlot")

		-- Driveway apron off the plot's -Z edge, onto the street (section 5.5: every plot connects)
		local spawnAt, spawnYaw = MapLayout.DriveSpawn(plot)
		Block(
			`Driveway_{plot.Name}`,
			Vector3.new(MapConfig.DRIVEWAY_WIDTH, 0.2, MapConfig.DRIVEWAY_LENGTH),
			CFrame.new(spawnAt.x, 0.1, spawnAt.z) * rotation,
			Color3.fromRGB(140, 140, 140),
			garages,
			Enum.Material.Concrete
		)
		local carPad = Marker(
			`DriveSpawn_{plot.Name}`,
			Vector3.new(8, 0.2, 14),
			CFrame.new(spawnAt.x, 0.25, spawnAt.z) * CFrame.Angles(0, spawnYaw, 0), -- faces the street
			Color3.fromRGB(90, 200, 90),
			spawns
		)
		carPad.Transparency = 0.6
		carPad:SetAttribute("PlotName", plot.Name)
		CollectionService:AddTag(carPad, "DriveSpawn")
	end
end

-- ===== Town: spawn square (section 9.4) =====

local function buildSpawnSquare(zones: Folder)
	if zones:FindFirstChild("Town") then
		return
	end
	local town = Folder("Town", zones)
	local cell = MapConfig.SPAWN_CELL
	Block("Plaza", Vector3.new(280, 0.2, 280), CFrame.new(cell.x, 0.1, cell.z), Color3.fromRGB(175, 170, 160), town, Enum.Material.Concrete)

	local spawnPos = MapConfig.SPAWN_POSITION
	local look = MapConfig.SPAWN_LOOK
	if not Workspace:FindFirstChildWhichIsA("SpawnLocation", true) then
		local spawn = Instance.new("SpawnLocation")
		spawn.Name = "SpawnLocation_Main"
		spawn.Anchored = true
		spawn.Size = Vector3.new(12, 1, 12)
		spawn.CFrame = CFrame.lookAt(v3(spawnPos, 0.7), Vector3.new(spawnPos.x + look.x, 0.7, spawnPos.z + look.z))
		spawn.Color = Color3.fromRGB(90, 200, 90)
		spawn.Neutral = true
		spawn.Duration = 0
		spawn.Parent = town
	end

	-- Yellow arrow on the ground pointing at the scrapyard gate (section 9.4)
	local arrow = WorldParts.Model("SpawnArrow", town)
	local origin = CFrame.lookAt(v3(spawnPos, 0.26), Vector3.new(spawnPos.x + look.x, 0.26, spawnPos.z + look.z))
	Marker("Shaft", Vector3.new(4, 0.1, 26), origin * CFrame.new(0, 0, -21), YELLOW, arrow).Material = Enum.Material.Neon
	for _, side in { -1, 1 } do
		Marker(
			`Head_{side}`,
			Vector3.new(3, 0.1, 13.4), -- arms from the tip (0, -42) back to (+-6, -30)
			origin * CFrame.new(side * 3, 0, -36) * CFrame.Angles(0, side * math.atan(0.5), 0),
			YELLOW,
			arrow
		).Material = Enum.Material.Neon
	end

	-- Sell Lot: where finished cars are shown off and sold (selling itself is the Sell button)
	local sell = MapConfig.SELL_LOT_CENTER
	local lot = WorldParts.Model("SellLot", town, true)
	Block("Lot", Vector3.new(60, 0.3, 50), CFrame.new(sell.x, 0.25, sell.z), Color3.fromRGB(70, 70, 75), lot, Enum.Material.Asphalt)
	local office = Block("Office", Vector3.new(16, 10, 10), CFrame.new(sell.x, 5.3, sell.z + 32), Color3.fromRGB(220, 220, 210), lot)
	WorldParts.Billboard(office, "SELL LOT", UDim2.fromOffset(200, 50), Vector3.new(0, 9, 0), 600)
	for i = -2, 2 do
		Marker(`Bay_{i + 3}`, Vector3.new(0.4, 0.05, 20), CFrame.new(sell.x + i * 11, 0.42, sell.z - 10), Color3.new(1, 1, 1), lot)
	end

	local shopAt = MapConfig.SHOP_STAND_CENTER
	local shop = WorldParts.Model("ShopStand", town, true)
	local booth = Block("Booth", Vector3.new(14, 8, 8), CFrame.new(shopAt.x, 4.2, shopAt.z), Color3.fromRGB(60, 120, 200), shop)
	WorldParts.Billboard(booth, "SHOP (soon)", UDim2.fromOffset(180, 44), Vector3.new(0, 7, 0), 400)
end

-- ===== Scrapyard (zone 1, section 9.1) =====

local function buildScrapyard(zones: Folder)
	if zones:FindFirstChild("Scrapyard") then
		return
	end
	local yard = Folder("Scrapyard", zones)
	local zone = MapConfig.Zones[1]
	local minX, maxX, minZ, maxZ = zone.Min.x, zone.Max.x, zone.Min.z, zone.Max.z
	local h = MapConfig.SCRAPYARD_FENCE_HEIGHT
	local fence = Folder("Fence", yard)
	local depth = maxZ - minZ
	WorldParts.Fence("Fence_East", maxX, minZ, maxX, maxZ, h, RUST, fence, depth / 2, MapConfig.SCRAPYARD_GATE_WIDTH)
	WorldParts.Fence("Fence_West", minX, minZ, minX, maxZ, h, RUST, fence, depth / 2, 34) -- back gate to West Road
	WorldParts.Fence("Fence_North", minX, minZ, maxX, minZ, h, RUST, fence)
	WorldParts.Fence("Fence_South", minX, maxZ, maxX, maxZ, h, RUST, fence)

	-- Front gate facing the spawn: two pillars and a "SCRAP HERE" board (section 9.4)
	local gate = WorldParts.Model("Gate_Main", yard, true)
	local gx, gz = maxX, (minZ + maxZ) / 2
	local half = MapConfig.SCRAPYARD_GATE_WIDTH / 2
	for _, side in { -1, 1 } do
		Block(`Pillar_{side}`, Vector3.new(3, 22, 3), CFrame.new(gx, 11, gz + side * (half + 1.5)), Color3.fromRGB(80, 80, 85), gate)
	end
	local board = Block(
		"Board",
		Vector3.new(MapConfig.SCRAPYARD_GATE_WIDTH + 6, 6, 0.6),
		CFrame.lookAt(Vector3.new(gx, 19, gz), Vector3.new(gx + 1, 19, gz)),
		YELLOW,
		gate
	)
	WorldParts.SignText(board, "SCRAP HERE", Color3.fromRGB(30, 30, 30), YELLOW)

	-- Scavenge sources (same names, tags and attributes as prototype stage A)
	local piles, wrecks = MapLayout.ScrapSources()
	local pileFolder = Folder("ScrapPiles", yard)
	for index, p in piles do
		local pile = Block(
			string.format("ScrapPile_Small_%02d", index),
			Vector3.new(7, 3, 7),
			CFrame.new(p.x, 1.5, p.z) * CFrame.Angles(0, index * 0.7, 0),
			Color3.fromRGB(170, 95, 55),
			pileFolder
		)
		pile:SetAttribute("SourceType", "Pile")
		CollectionService:AddTag(pile, "ScavengeSource")
	end
	local wreckFolder = Folder("Wrecks", yard)
	for index, p in wrecks do
		local wreck = Block(
			string.format("Wreck_Hatchback_%02d", index),
			Vector3.new(7, 4, 15),
			CFrame.new(p.x, 2, p.z) * CFrame.Angles(0, 0.4 + index * 1.1, 0),
			Color3.fromRGB(110, 120, 140),
			wreckFolder
		)
		wreck:SetAttribute("SourceType", "Wreck")
		wreck:SetAttribute("VehicleId", "car_hatch")
		CollectionService:AddTag(wreck, "ScavengeSource")
	end

	-- Heavy Haul spots for the crew co-op bus (flat, top face at y = 0, facing -Z)
	local hauls = Folder("HeavyHaulSpawnPoints", yard)
	for index, p in MapConfig.HEAVY_HAUL_SPOTS do
		local spot = Marker(
			string.format("HeavyHaulSpawnPoint_Scrapyard_%02d", index),
			Vector3.new(30, 1, 50),
			CFrame.new(p.x, -0.5, p.z),
			Color3.fromRGB(255, 150, 0),
			hauls
		)
		spot.Transparency = 1
		CollectionService:AddTag(spot, "HeavyHaulSpawn")
	end

	-- Hero landmarks (graybox; the Models thread replaces them): visible from the town
	local marks = MapLayout.ScrapyardLandmarks
	local crane = WorldParts.Model("Landmark_Crane", yard, true)
	local c = marks.Crane
	Block("Tower", Vector3.new(6, 64, 6), CFrame.new(c.x, 32, c.z), YELLOW, crane, Enum.Material.Metal)
	Block("Cab", Vector3.new(10, 8, 10), CFrame.new(c.x, 66, c.z), Color3.fromRGB(230, 170, 30), crane, Enum.Material.Metal)
	Block("Boom", Vector3.new(4, 4, 80), CFrame.new(c.x, 70, c.z + 30), YELLOW, crane, Enum.Material.Metal)
	Block("Cable", Vector3.new(0.4, 30, 0.4), CFrame.new(c.x, 53, c.z + 64), Color3.fromRGB(40, 40, 40), crane)
	Block("Magnet", Vector3.new(8, 2, 8), CFrame.new(c.x, 37, c.z + 64), Color3.fromRGB(60, 60, 60), crane, Enum.Material.Metal)

	local stack = WorldParts.Model("Landmark_CarStack", yard, true)
	local s = marks.CarStack
	local colours = { Color3.fromRGB(150, 40, 40), Color3.fromRGB(40, 80, 150), Color3.fromRGB(200, 180, 60), Color3.fromRGB(60, 120, 60), Color3.fromRGB(120, 120, 130) }
	for i, colour in colours do
		Block(`FlatCar_{i}`, Vector3.new(7, 1.6, 15), CFrame.new(s.x, 0.8 + (i - 1) * 1.7, s.z) * CFrame.Angles(0, (i % 2) * 0.25 - 0.1, 0), colour, stack, Enum.Material.CorrodedMetal)
	end

	local tyres = WorldParts.Model("Landmark_TyreTower", yard, true)
	local t = marks.TyreTower
	for i = 1, 12 do
		local tyre = Block(`Tyre_{i}`, Vector3.new(2.2, 7, 7), CFrame.new(t.x, 1.1 + (i - 1) * 2.2, t.z) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(30, 30, 30), tyres)
		tyre.Shape = Enum.PartType.Cylinder
	end

	local officeAt = marks.Office
	local office = WorldParts.Model("Office", yard, true)
	Block("Cabin", Vector3.new(22, 10, 12), CFrame.new(officeAt.x, 5, officeAt.z), Color3.fromRGB(200, 200, 190), office)
	Block("Roof", Vector3.new(24, 1, 14), CFrame.new(officeAt.x, 10.5, officeAt.z), Color3.fromRGB(120, 60, 40), office)
end

-- ===== Locked zones: fence, closed gate, price sign (section 5.5 map rules) =====

local function buildLockedZone(zones: Folder, zone: MapConfig.Zone)
	if zones:FindFirstChild(zone.Id) then
		return
	end
	local folder = Folder(zone.Id, zones)
	local fence = Folder("Fence", folder)
	local wood = Color3.fromRGB(120, 85, 55)
	local gate = zone.Gate :: MapConfig.Point
	local gapWidth = 30
	local minX, maxX, minZ, maxZ = zone.Min.x, zone.Max.x, zone.Min.z, zone.Max.z
	local function side(name: string, ax: number, az: number, bx: number, bz: number)
		-- Leave the gate gap on whichever side the gate is on
		local onSide = (ax == bx and math.abs(gate.x - ax) < 1) or (az == bz and math.abs(gate.z - az) < 1)
		local along = if ax == bx then gate.z - az else gate.x - ax
		WorldParts.Fence(name, ax, az, bx, bz, 5, wood, fence, if onSide then along else nil, if onSide then gapWidth else nil)
	end
	side("Fence_North", minX, minZ, maxX, minZ)
	side("Fence_South", minX, maxZ, maxX, maxZ)
	side("Fence_West", minX, minZ, minX, maxZ)
	side("Fence_East", maxX, minZ, maxX, maxZ)

	local facing = zone.GateFacing or { x = 0, z = 1 }
	local ground = MapHeight.Ground(gate.x, gate.z)
	-- Gate frame: local -Z faces the approaching player
	local frame = CFrame.new(gate.x, ground, gate.z) * CFrame.Angles(0, MapLayout.YawFromDirection(-facing.x, -facing.z), 0)
	local model = WorldParts.Model("Gate", folder, true)
	model:SetAttribute("ZoneId", zone.Id)
	model:SetAttribute("Status", zone.Status)
	model:SetAttribute("UnlockCost", zone.UnlockCost)
	model:SetAttribute("RequiresTowTruckTier", zone.RequiresTowTruckTier or 0)
	for _, s in { -1, 1 } do
		Block(`Post_{s}`, Vector3.new(2, 10, 2), frame * CFrame.new(s * (gapWidth / 2 + 1), 5, 0), wood, model)
	end
	if zone.Status ~= "Open" then
		for _, s in { -1, 1 } do
			Block(`Leaf_{s}`, Vector3.new(gapWidth / 2, 6, 0.6), frame * CFrame.new(s * gapWidth / 4, 3.5, 0), Color3.fromRGB(90, 60, 40), model)
		end
		local price = if zone.UnlockCost > 0 then `${zone.UnlockCost}` else "Free"
		local text = `{string.upper(zone.Name)}\n`
			.. (if zone.Status == "ComingSoon" then "Coming in an update" else `Unlock: {price}`)
			.. (if zone.RequiresTowTruckTier and zone.RequiresTowTruckTier >= 2 then "\nNeeds a Flatbed" else "")
		local board = Block("PriceSign", Vector3.new(16, 7, 0.5), frame * CFrame.new(0, 11, -1), Color3.fromRGB(60, 40, 30), model)
		WorldParts.SignText(board, text, Color3.new(1, 1, 1), Color3.fromRGB(60, 40, 30))
		WorldParts.Billboard(board, `{zone.Name}: locked`, UDim2.fromOffset(200, 40), Vector3.new(0, 7, 0), 900)
	end

	-- Teaser: one red barn visible over the fence (Barn Country's look comes with its update)
	if zone.Id == "BarnCountry" then
		local cx, cz = (minX + maxX) / 2, (minZ + maxZ) / 2
		local barnGround = MapHeight.Ground(cx, cz)
		local barn = WorldParts.Model("TeaserBarn", folder, true)
		Block("Walls", Vector3.new(40, 22, 60), CFrame.new(cx, barnGround + 10, cz), Color3.fromRGB(160, 40, 35), barn, Enum.Material.WoodPlanks)
		local roof = Instance.new("WedgePart")
		roof.Name = "Roof"
		roof.Anchored = true
		roof.Size = Vector3.new(60, 10, 22)
		roof.CFrame = CFrame.new(cx - 11, barnGround + 26, cz) * CFrame.Angles(0, math.rad(-90), 0)
		roof.Color = Color3.fromRGB(70, 70, 75)
		roof.Parent = barn
		local roof2 = roof:Clone()
		roof2.CFrame = CFrame.new(cx + 11, barnGround + 26, cz) * CFrame.Angles(0, math.rad(90), 0)
		roof2.Parent = barn
	end
end

-- ===== Petrol stations (section 9.5) =====

local function buildPetrolStations(zones: Folder)
	if zones:FindFirstChild("PetrolStations") then
		return
	end
	local folder = Folder("PetrolStations", zones)
	for _, station in MapConfig.PETROL_STATIONS do
		local ground = MapHeight.Ground(station.Center.x, station.Center.z)
		local frame = CFrame.new(station.Center.x, ground, station.Center.z) * CFrame.Angles(0, MapLayout.FacingYaw(station.Facing), 0)
		local model = WorldParts.Model(station.Name, folder, true)
		model:SetAttribute("StationName", station.Name)
		CollectionService:AddTag(model, "PetrolStation")
		Block("Forecourt", Vector3.new(60, 2, 40), frame * CFrame.new(0, -0.8, 0), Color3.fromRGB(120, 120, 125), model, Enum.Material.Concrete)
		for _, px in { -16, 16 } do
			for _, pz in { -8, 8 } do
				Block(`Pillar_{px}_{pz}`, Vector3.new(1.2, 14, 1.2), frame * CFrame.new(px, 7.2, pz), Color3.new(1, 1, 1), model)
			end
		end
		local canopy = Block("Canopy", Vector3.new(40, 1.5, 24), frame * CFrame.new(0, 14.8, 0), Color3.fromRGB(220, 60, 50), model)
		WorldParts.Billboard(canopy, "PETROL", UDim2.fromOffset(160, 40), Vector3.new(0, 4, 0), 900)
		for _, px in { -8, 8 } do
			Block(`Pump_{px}`, Vector3.new(2, 5, 3), frame * CFrame.new(px, 2.7, 0), Color3.fromRGB(240, 240, 240), model)
		end
		Block("Shop", Vector3.new(24, 10, 10), frame * CFrame.new(0, 5.2, 15), Color3.fromRGB(230, 225, 210), model)
		-- Safe vehicle spawn / fast-travel point for later (section 5.5): faces the road
		local pad = Marker("VehicleSpawn", Vector3.new(8, 0.2, 14), frame * CFrame.new(-20, 0.3, -12), Color3.fromRGB(90, 200, 90), model)
		pad.Transparency = 1
		model.PrimaryPart = canopy
	end
end

-- ===== Map edge =====

local function buildBoundary(zones: Folder)
	if zones:FindFirstChild("MapBoundary") then
		return
	end
	local folder = Folder("MapBoundary", zones)
	local half = MapConfig.HALF_SIZE
	local h = MapConfig.BOUNDARY_WALL_HEIGHT
	local walls = {
		{ "Wall_North", Vector3.new(half * 2, h, 4), Vector3.new(0, h / 2 - 50, -half) },
		{ "Wall_South", Vector3.new(half * 2, h, 4), Vector3.new(0, h / 2 - 50, half) },
		{ "Wall_West", Vector3.new(4, h, half * 2), Vector3.new(-half, h / 2 - 50, 0) },
		{ "Wall_East", Vector3.new(4, h, half * 2), Vector3.new(half, h / 2 - 50, 0) },
	}
	for _, w in walls do
		local wall = Block(w[1] :: string, w[2] :: Vector3, CFrame.new(w[3] :: Vector3), Color3.new(1, 1, 1), folder)
		wall.Transparency = 1
		wall.CanQuery = false
		wall.CanTouch = false
		wall.CastShadow = false
	end
end

function ZoneBuilder.Build()
	local zones = Folder("Zones", Workspace)
	buildSpawnSquare(zones)
	buildGarages(zones)
	buildScrapyard(zones)
	for _, zone in MapConfig.Zones do
		if zone.Id ~= "Scrapyard" then
			buildLockedZone(zones, zone)
		end
	end
	buildPetrolStations(zones)
	buildBoundary(zones)
end

return ZoneBuilder
