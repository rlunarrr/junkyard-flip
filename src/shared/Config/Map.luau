--!strict
--[[
  Config/Map
  Purpose:  Every number and position of the version 1 open map: size, terrain shape, road kinds,
            the road network (control points), flat pads, zones and their unlocks, garage plots,
            the spawn square, petrol stations and the drag strip. Change map numbers HERE only.
  Doc:      Development guideline, section 5.5 (Open world map), 5.1 (plots), 9.1 / 9.4 / 9.5
            (Scrapyard, Spawn and Sell Lot, Roads), 14 (Performance: instance streaming)
  Uses:     nothing (plain numbers and tables, so the pure map modules can be tested outside Roblox)
  Used by:  Map/RoadNetwork, Map/MapHeight, Map/MapLayout, World/*, MapController, Tests/MapTests
  Notes:    Coordinates are studs in world space, written { x, z } (y comes from the terrain).
            North on the minimap = -Z. Starting values; tune in playtests. Bump VERSION whenever
            anything here changes the terrain, so a baked terrain is regenerated.
]]

export type Point = { x: number, z: number }

export type RoadKind = {
	Width: number, -- studs, tarmac/dirt edge to edge
	ShoulderWidth: number, -- pavement/verge each side (0 = none)
	Material: string, -- terrain material name for the road surface
	ShoulderMaterial: string?,
	MaxGrade: number, -- steepest slope allowed along the road (rise/run), checked by MapTests
	HillFollow: number, -- 0 = road is graded flat crosswise; 0.3 = follows 30% of the hills (bumpy trail)
	CentreLine: boolean, -- yellow centre line parts
	EdgeLines: boolean, -- white edge line parts
	MinimapColor: { number }, -- RGB 0-255
	MinimapWidth: number, -- pixels on the full map
}

export type Road = {
	Name: string,
	Kind: string, -- key into RoadKinds
	Points: { Point },
	Closed: boolean?, -- loop back to the first point (the highway ring)
	CornerRadius: number?, -- fillet radius at every interior corner (default ROAD_CORNER_RADIUS)
	Label: string?, -- shown on the full map
}

export type Pad = {
	Name: string,
	Min: Point,
	Max: Point,
	Height: number, -- keep a multiple of 4 so the terrain surface is exactly flat
	Blend: number, -- studs over which the land eases back to its natural height
	Material: string?, -- ground material on the pad (roads still win)
	HillScale: number?, -- 0 = perfectly flat pad (default); >0 lets some hills through (Barn Country)
}

export type Zone = {
	Id: string, -- matches PlayerData.ZonesUnlocked
	Name: string,
	Min: Point,
	Max: Point,
	Status: string, -- "Open" | "ComingSoon" (gate shown closed with its price sign)
	UnlockCost: number, -- cash; 0 = free
	RequiresTowTruckTier: number?, -- Config/Economy.TowTrucks tier needed (section 5.4)
	Gate: Point?, -- where the zone's gate stands (on its fence line)
	GateFacing: Point?, -- direction a player approaching the gate looks (unit-ish)
	MinimapColor: { number },
}

export type Plot = {
	Name: string, -- GaragePlot_NN; numbered nearest-to-spawn first
	Center: Point,
	Facing: string, -- "N" | "S" | "E" | "W": the plot's local -Z points this way, onto its street
}

local Map = {
	VERSION = 1, -- bump when anything below changes the terrain (forces regeneration of a baked terrain)
	SEED = 1701,

	-- Size (section 5.5: version 1 is about 4,000 x 4,000 studs; target 10,000 x 10,000 later)
	HALF_SIZE = 2048, -- map spans -2048..2048 on X and Z (4,096 studs)
	VOXEL = 4, -- terrain resolution in studs (Roblox's only WriteVoxels resolution)
	BOUNDARY_WALL_HEIGHT = 800, -- invisible walls at the map edge
	FALL_LIMIT_Y = -60, -- DriveService despawns cars below this; keep all ground well above it

	-- Terrain generation (runtime vs baked)
	GENERATE_TERRAIN_AT_RUNTIME = true, -- skipped when Workspace.Terrain already has MapVersion == VERSION
	TERRAIN_CHUNK_COLUMNS = 32, -- columns per WriteVoxels call side (32 x 4 = 128 studs)
	TERRAIN_FIELD_STEP = 16, -- studs between samples of the coarse road-distance field

	-- Land shape (heights in studs). Road level is a gentle field; hills rise away from roads.
	ROAD_LEVEL_AMPLITUDE = 12, -- low rolling of the road network itself (keeps grades under 8%)
	ROAD_LEVEL_WAVELENGTH = 1400,
	HILL_MIN_AMPLITUDE = 6,
	HILL_MAX_AMPLITUDE = 70,
	HILL_MASK_WAVELENGTH = 1100, -- where the big hills are
	HILL_WAVELENGTH = 520,
	HILL_DETAIL_WAVELENGTH = 190,
	HILL_DETAIL_WEIGHT = 0.35,
	ROAD_FLAT_MARGIN = 10, -- studs past the road edge that stay at road height
	ROAD_BLEND = 150, -- studs past the road edge over which hills fade back in
	MOUNTAIN_START = 1780, -- |x| or |z| where the edge mountains start rising (outside the highway ring)
	MOUNTAIN_HEIGHT = 260,

	-- Road kinds (section 9 method: roads 24 studs wide; highway multi-lane)
	ROAD_CORNER_RADIUS = 60,
	RoadKinds = {
		Highway = {
			Width = 40, -- 2 lanes each way
			ShoulderWidth = 4,
			Material = "Asphalt",
			ShoulderMaterial = "Pavement",
			MaxGrade = 0.08,
			HillFollow = 0,
			CentreLine = true,
			EdgeLines = true,
			MinimapColor = { 235, 235, 240 },
			MinimapWidth = 4,
		},
		Street = {
			Width = 28,
			ShoulderWidth = 4, -- pavement
			Material = "Asphalt",
			ShoulderMaterial = "Pavement",
			MaxGrade = 0.08,
			HillFollow = 0,
			CentreLine = true,
			EdgeLines = false,
			MinimapColor = { 200, 200, 205 },
			MinimapWidth = 3,
		},
		Lane = { -- scrapyard dirt lane
			Width = 24,
			ShoulderWidth = 0,
			Material = "Ground",
			MaxGrade = 0.08,
			HillFollow = 0,
			CentreLine = false,
			EdgeLines = false,
			MinimapColor = { 170, 130, 90 },
			MinimapWidth = 3,
		},
		Trail = { -- dirt trail: narrower, follows some of the hills
			Width = 16,
			ShoulderWidth = 0,
			Material = "Ground",
			MaxGrade = 0.2,
			HillFollow = 0.3,
			CentreLine = false,
			EdgeLines = false,
			MinimapColor = { 150, 110, 70 },
			MinimapWidth = 2,
		},
		DragStrip = { -- terrain under the timed strip parts (Graybox/DragStripWorld)
			Width = 60,
			ShoulderWidth = 0,
			Material = "Asphalt",
			MaxGrade = 0,
			HillFollow = 0,
			CentreLine = false,
			EdgeLines = false,
			MinimapColor = { 255, 200, 60 },
			MinimapWidth = 5,
		},
	} :: { [string]: RoadKind },

	-- Highway ring: rounded square around the whole map (section 5.5: top speed)
	RING_HALF = 1600,
	RING_CORNER_RADIUS = 350,

	-- Town grid: 3 x 3 cells, 8 garage plots + the spawn square (section 5.1: 8 large plots)
	TOWN_PITCH = 320, -- cell centre to cell centre; streets run between cells
	PLOT_SIZE = 240, -- max plot (Garage Lv 5, section 5.2); build mode uses the level size centred on it
	PLOT_THICKNESS = 0.4,
	DRIVEWAY_LENGTH = 22, -- apron from the plot's -Z edge to the street pavement
	DRIVEWAY_WIDTH = 30,

	-- Spawn square (section 9.4): spawn faces the scrapyard gate
	SPAWN_CELL = { x = -320, z = 0 },
	SPAWN_POSITION = { x = -420, z = 0 },
	SPAWN_LOOK = { x = -1, z = 0 }, -- towards the scrapyard gate
	SELL_LOT_CENTER = { x = -270, z = 80 },
	SHOP_STAND_CENTER = { x = -270, z = -90 },

	-- Scrapyard (zone 1, section 9.1). Pile and wreck counts match prototype stage A, which the
	-- economy was tuned and playtested with (per-player respawn timers: more piles = faster cash).
	SCRAPYARD_CENTER = { x = -820, z = 0 },
	SCRAPYARD_SIZE = 560,
	SCRAPYARD_FENCE_HEIGHT = 12,
	SCRAPYARD_GATE_WIDTH = 44,
	SCRAPYARD_PILES = 6,
	SCRAPYARD_WRECKS = 2,
	SCRAPYARD_SEARCH_AREA = { Min = { x = -720, z = -150 }, Max = { x = -570, z = 150 } }, -- near the gate
	HEAVY_HAUL_SPOTS = { { x = -1010, z = -200 }, { x = -1010, z = 200 } },

	-- Drag strip (section 5.5): start line here, runs towards DRAG_DIRECTION. Strip parts come from
	-- Graybox/DragStripWorld; lengths from Config/Driving.
	DRAG_START = { x = 950, z = -1150 },
	DRAG_DIRECTION = { x = -1, z = 0 },

	PETROL_STATIONS = {
		{ Name = "PetrolStation_Town", Center = { x = 900, z = -56 }, Facing = "S" },
		{ Name = "PetrolStation_West", Center = { x = -1530, z = 700 }, Facing = "W" },
	},

	-- Streaming (section 14). Applied to Workspace by World/MapBuilder.
	STREAMING_MIN_RADIUS = 128,
	STREAMING_TARGET_RADIUS = 1024,
}

local P = Map.TOWN_PITCH
local H = Map.RING_HALF
local Ttop = -1.5 * P -- outer town streets at +-480
local Tin = -0.5 * P -- inner town streets at +-160

-- Garage plots (section 5.1). Facing = side of the plot that has the driveway (its local -Z).
Map.Plots = {
	{ Name = "GaragePlot_01", Center = { x = -P, z = -P }, Facing = "N" },
	{ Name = "GaragePlot_02", Center = { x = -P, z = P }, Facing = "S" },
	{ Name = "GaragePlot_03", Center = { x = 0, z = 0 }, Facing = "N" },
	{ Name = "GaragePlot_04", Center = { x = 0, z = -P }, Facing = "N" },
	{ Name = "GaragePlot_05", Center = { x = 0, z = P }, Facing = "S" },
	{ Name = "GaragePlot_06", Center = { x = P, z = 0 }, Facing = "E" },
	{ Name = "GaragePlot_07", Center = { x = P, z = -P }, Facing = "N" },
	{ Name = "GaragePlot_08", Center = { x = P, z = P }, Facing = "S" },
} :: { Plot }

local function pt(x: number, z: number): Point
	return { x = x, z = z }
end

-- Road network. Every road must start or end on another road (MapTests checks this).
Map.Roads = {
	{
		Name = "HighwayRing",
		Kind = "Highway",
		Points = { pt(-H, -H), pt(H, -H), pt(H, H), pt(-H, H) },
		Closed = true,
		CornerRadius = Map.RING_CORNER_RADIUS,
		Label = "Highway ring",
	},
	-- Town grid (outer and inner streets)
	{ Name = "Street_North", Kind = "Street", Points = { pt(Ttop, Ttop), pt(-Ttop, Ttop) }, CornerRadius = 0 },
	{ Name = "Street_South", Kind = "Street", Points = { pt(Ttop, -Ttop), pt(-Ttop, -Ttop) }, CornerRadius = 0 },
	{ Name = "Street_West", Kind = "Street", Points = { pt(Ttop, Ttop), pt(Ttop, -Ttop) }, CornerRadius = 0 },
	{ Name = "Street_East", Kind = "Street", Points = { pt(-Ttop, Ttop), pt(-Ttop, -Ttop) }, CornerRadius = 0 },
	{ Name = "Street_InnerNorth", Kind = "Street", Points = { pt(Ttop, Tin), pt(-Ttop, Tin) }, CornerRadius = 0 },
	{ Name = "Street_InnerSouth", Kind = "Street", Points = { pt(Ttop, -Tin), pt(-Ttop, -Tin) }, CornerRadius = 0 },
	{ Name = "Street_InnerWest", Kind = "Street", Points = { pt(Tin, Ttop), pt(Tin, -Ttop) }, CornerRadius = 0 },
	{ Name = "Street_InnerEast", Kind = "Street", Points = { pt(-Tin, Ttop), pt(-Tin, -Ttop) }, CornerRadius = 0 },
	-- Connectors from town to the ring and the driving areas
	{ Name = "EastAvenue", Kind = "Street", Points = { pt(-Ttop, 0), pt(H, 0) }, Label = "East Avenue" },
	{
		Name = "NorthRoad",
		Kind = "Street",
		Points = { pt(-Tin, Ttop), pt(-Tin, -850), pt(1250, -850), pt(1250, -1150) },
		CornerRadius = 90,
		Label = "North Road",
	},
	{ Name = "DragStripRoad", Kind = "Street", Points = { pt(H, -1150), pt(950, -1150) } },
	{ Name = "DragStrip", Kind = "DragStrip", Points = { pt(950, -1150), pt(-1070, -1150) }, Label = "Drag strip" },
	{ Name = "DragReturnRoad", Kind = "Street", Points = { pt(-1070, -1150), pt(-H, -1150) } },
	{ Name = "SouthRoad", Kind = "Street", Points = { pt(Tin, -Ttop), pt(Tin, H) }, Label = "South Road" },
	{ Name = "BarnCountryRoad", Kind = "Street", Points = { pt(1100, 0), pt(1100, 450) } },
	{ Name = "ScrapyardLane", Kind = "Lane", Points = { pt(Ttop, 0), pt(-1100, 0) }, Label = "Scrapyard" },
	{ Name = "WestRoad", Kind = "Street", Points = { pt(-1100, 0), pt(-H, 0) } },
	-- Dirt trails through the hills (section 5.5: roads AND trails)
	{
		Name = "Trail_NorthEast",
		Kind = "Trail",
		Points = { pt(700, -850), pt(880, -620), pt(1250, -520), pt(H, -430) },
		CornerRadius = 120,
		Label = "Hill trail",
	},
	{
		Name = "Trail_SouthWest",
		Kind = "Trail",
		Points = { pt(-1350, 0), pt(-1300, 480), pt(-900, 900), pt(-500, 1020), pt(Tin, 1100) },
		CornerRadius = 160,
		Label = "Forest trail (trees in an update)",
	},
	{
		Name = "Trail_NorthWest",
		Kind = "Trail",
		Points = { pt(-H, -700), pt(-1250, -600), pt(-900, -760), pt(-500, -650), pt(-Tin, -620) },
		CornerRadius = 140,
		Label = "Ridge trail",
	},
} :: { Road }

-- Flat pads: town, scrapyard, drag strip (section 9.5: keep main areas flat and drivable)
Map.Pads = {
	{
		Name = "Town",
		Min = pt(-560, -560),
		Max = pt(560, 560),
		Height = 0,
		Blend = 260,
		Material = "Grass",
	},
	{
		Name = "Scrapyard",
		Min = pt(-1100, -280),
		Max = pt(-540, 280),
		Height = 0,
		Blend = 220,
		Material = "Sand",
	},
	{
		Name = "DragStrip",
		Min = pt(-1110, -1290),
		Max = pt(1130, -1010),
		Height = 0,
		Blend = 220,
		Material = "Grass",
	},
	{
		Name = "BarnCountry",
		Min = pt(700, 450),
		Max = pt(1450, 1400),
		Height = 8,
		Blend = 200,
		Material = "LeafyGrass",
		HillScale = 0.25, -- gentle rolling farmland
	},
} :: { Pad }

-- Zones and their unlocks (section 5.5 map rules: locked zones visible behind a gate with a price
-- sign). Version 1 ships the scrapyard; Barn Country is fenced off as "coming soon".
Map.Zones = {
	{
		Id = "Scrapyard",
		Name = "Scrapyard",
		Min = pt(-1100, -280),
		Max = pt(-540, 280),
		Status = "Open",
		UnlockCost = 0,
		Gate = pt(-540, 0),
		GateFacing = pt(-1, 0),
		MinimapColor = { 196, 160, 110 },
	},
	{
		Id = "BarnCountry",
		Name = "Barn Country",
		Min = pt(700, 450),
		Max = pt(1450, 1400),
		Status = "ComingSoon",
		UnlockCost = 10000, -- placeholder until the barn-find update is tuned
		RequiresTowTruckTier = 2, -- Flatbed (section 5.4: "Needed for Barn Country")
		Gate = pt(1100, 450),
		GateFacing = pt(0, 1),
		MinimapColor = { 150, 170, 90 },
	},
} :: { Zone }

-- Areas shown on the full map (labels only; positions are their centres)
Map.Areas = {
	{ Name = "Town", At = pt(0, 0) },
	{ Name = "Scrapyard", At = pt(-820, 0) },
	{ Name = "Drag strip", At = pt(0, -1150) },
	{ Name = "Barn Country (soon)", At = pt(1075, 925) },
	{ Name = "Highway ring", At = pt(0, H - 60) },
}

-- Road signs: a post with a text board, placed beside the road at these points.
Map.Signs = {
	{ At = pt(-505, 40), Text = "SCRAPYARD  <" },
	{ At = pt(505, -40), Text = "HIGHWAY  >   DRAG STRIP" },
	{ At = pt(-140, -505), Text = "^  DRAG STRIP" },
	{ At = pt(-180, 505), Text = "v  HIGHWAY" },
	{ At = pt(1070, 40), Text = "BARN COUNTRY  v" },
	{ At = pt(1300, -1110), Text = "<  DRAG STRIP" },
	{ At = pt(1560, -40), Text = "TOWN  <" },
	{ At = pt(-1560, 40), Text = "SCRAPYARD  >" },
	{ At = pt(720, -880), Text = "HILL TRAIL  >" },
}

return Map
