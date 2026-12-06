--!strict
--[[
  Config/Build
  Purpose:  Every build piece (id, size, price, layer, unlock level) and every build mode number:
            grid steps, rotation steps, refunds, undo depth, height limit, paint colours and materials.
  Doc:      Development guideline, section 5.3 (Build mode), 5.2 (Garage levels: what each level unlocks)
  Uses:     nothing
  Used by:  BuildRules, BuildService, GarageService, Progression, BuildController, Build/PieceModels
  Notes:    Sizes are plain { X, Y, Z } tables (studs) so BuildRules stays pure and testable.
            X = width, Y = height, Z = depth. The front of a piece faces -Z. A wall's length runs
            along X. Wall-mounted pieces (Layer "Wall") have their back on +Z.
            Keep depths of Wall-layer pieces a multiple of 0.5 so they sit flush on the 0.25 grid.
            Prices marked GUESS are not in the plan. Tune them in playtests.
]]

export type Size = { X: number, Y: number, Z: number }

-- Floor: floor tiles, driveways. Collide only with other Floor pieces; cars and pieces sit on them.
-- Object: anything standing on the floor. Collide with other Objects.
-- Wall: mounted on a wall (posters, tube lights). Must touch a Mountable piece; collide with other Wall pieces.
export type Layer = "Floor" | "Object" | "Wall"

export type Piece = {
	Id: string,
	Name: string,
	Category: string,
	Size: Size,
	Cost: number,
	Layer: Layer,
	RequiresGarageLevel: number,
	Kind: string?, -- "Lift" | "Tool" | nil (decor and structure)
	Limit: number?, -- max placed at once (tools: 1)
	Storage: number?, -- part storage this piece adds (shelves, racks, containers)
	Mountable: boolean?, -- Wall pieces can hang on it
	VehiclePassable: boolean?, -- a car can drive through or onto it (lifts, roller doors, gates, floors)
	Color: Color3, -- default colour (graybox fallback model and unpainted pieces)
	Material: string, -- default Enum.Material name
}

export type PaintColour = { Id: string, Name: string, Color: Color3 }
export type PaintMaterial = { Id: string, Name: string, Material: string, RequiresGarageLevel: number }

local function size(x: number, y: number, z: number): Size
	return { X = x, Y = y, Z = z }
end

local CONCRETE = Color3.fromRGB(165, 165, 160)
local BRICK = Color3.fromRGB(150, 80, 60)
local STEEL = Color3.fromRGB(120, 125, 130)
local YELLOW = Color3.fromRGB(230, 190, 40)
local WOOD = Color3.fromRGB(150, 110, 70)
local DARK = Color3.fromRGB(45, 45, 50)

-- Category order is the tab order in the build menu (plan 5.3 table).
local CATEGORIES = { "Structure", "Work", "Storage", "Lighting", "Outdoor", "Showroom", "Decor" }

-- stylua: ignore
local List: { Piece } = {
	-- Structure. Walls are 1 stud thick and 10 high. Doors and windows are full wall pieces.
	{ Id = "wall_4",       Name = "Wall 4",        Category = "Structure", Size = size(4, 10, 1),    Cost = 10,  Layer = "Object", RequiresGarageLevel = 1, Mountable = true, Color = CONCRETE, Material = "Concrete" },
	{ Id = "wall_8",       Name = "Wall 8",        Category = "Structure", Size = size(8, 10, 1),    Cost = 20,  Layer = "Object", RequiresGarageLevel = 1, Mountable = true, Color = CONCRETE, Material = "Concrete" },
	{ Id = "wall_16",      Name = "Wall 16",       Category = "Structure", Size = size(16, 10, 1),   Cost = 35,  Layer = "Object", RequiresGarageLevel = 1, Mountable = true, Color = CONCRETE, Material = "Concrete" },
	{ Id = "wall_door",    Name = "Wall with door", Category = "Structure", Size = size(8, 10, 1),   Cost = 40,  Layer = "Object", RequiresGarageLevel = 1, Mountable = true, Color = CONCRETE, Material = "Concrete" },
	{ Id = "wall_window",  Name = "Wall with window", Category = "Structure", Size = size(8, 10, 1), Cost = 40,  Layer = "Object", RequiresGarageLevel = 2, Mountable = true, Color = CONCRETE, Material = "Concrete" },
	{ Id = "door_roller",  Name = "Roller door",   Category = "Structure", Size = size(16, 10, 1),   Cost = 150, Layer = "Object", RequiresGarageLevel = 1, Mountable = true, VehiclePassable = true, Color = STEEL, Material = "Metal" },
	{ Id = "pillar",       Name = "Pillar",        Category = "Structure", Size = size(1, 10, 1),    Cost = 8,   Layer = "Object", RequiresGarageLevel = 1, Mountable = true, Color = CONCRETE, Material = "Concrete" },
	{ Id = "wall_brick_8", Name = "Brick wall 8",  Category = "Structure", Size = size(8, 10, 1),    Cost = 45,  Layer = "Object", RequiresGarageLevel = 3, Mountable = true, Color = BRICK, Material = "Brick" },
	{ Id = "wall_glass_8", Name = "Glass wall 8",  Category = "Structure", Size = size(8, 10, 1),    Cost = 120, Layer = "Object", RequiresGarageLevel = 5, Mountable = false, Color = Color3.fromRGB(170, 210, 230), Material = "Glass" },
	{ Id = "floor_concrete", Name = "Concrete floor", Category = "Structure", Size = size(8, 0.2, 8), Cost = 5,  Layer = "Floor",  RequiresGarageLevel = 1, VehiclePassable = true, Color = CONCRETE, Material = "Concrete" },
	{ Id = "floor_epoxy",  Name = "Epoxy floor",   Category = "Structure", Size = size(8, 0.2, 8),   Cost = 15,  Layer = "Floor",  RequiresGarageLevel = 3, VehiclePassable = true, Color = Color3.fromRGB(70, 90, 120), Material = "SmoothPlastic" },

	-- Work. Lifts are free; the garage level caps how many (Config/Economy GarageLevels[n].Lifts).
	{ Id = "lift_2post",        Name = "Two-post lift", Category = "Work", Size = size(12, 9, 18), Cost = 0,    Layer = "Object", RequiresGarageLevel = 1, Kind = "Lift", VehiclePassable = true, Color = YELLOW, Material = "Metal" },
	{ Id = "work_repair_bench", Name = "Repair bench",  Category = "Work", Size = size(8, 4, 3),   Cost = 500,  Layer = "Object", RequiresGarageLevel = 2, Kind = "Tool", Limit = 1, Color = Color3.fromRGB(70, 120, 180), Material = "Metal" },
	{ Id = "work_paint_booth",  Name = "Paint booth",   Category = "Work", Size = size(14, 10, 22), Cost = 6000, Layer = "Object", RequiresGarageLevel = 4, Kind = "Tool", Limit = 1, Color = Color3.fromRGB(220, 220, 225), Material = "SmoothPlastic" },
	{ Id = "workbench",         Name = "Workbench",     Category = "Work", Size = size(8, 4, 3),   Cost = 60,   Layer = "Object", RequiresGarageLevel = 1, Color = WOOD, Material = "WoodPlanks" },
	{ Id = "compressor",        Name = "Compressor",    Category = "Work", Size = size(3, 4, 3),   Cost = 80,   Layer = "Object", RequiresGarageLevel = 1, Color = Color3.fromRGB(190, 50, 50), Material = "Metal" },
	{ Id = "tyre_machine",      Name = "Tyre machine",  Category = "Work", Size = size(4, 5, 4),   Cost = 120,  Layer = "Object", RequiresGarageLevel = 2, Color = Color3.fromRGB(40, 90, 160), Material = "Metal" },

	-- Storage. Each adds part storage, up to the garage level's StorageCap (GUESS amounts and prices).
	{ Id = "shelf",     Name = "Shelf",     Category = "Storage", Size = size(8, 8, 2),  Cost = 100, Layer = "Object", RequiresGarageLevel = 1, Storage = 10, Color = STEEL, Material = "Metal" },
	{ Id = "rack",      Name = "Parts rack", Category = "Storage", Size = size(12, 10, 3), Cost = 250, Layer = "Object", RequiresGarageLevel = 2, Storage = 20, Color = Color3.fromRGB(210, 110, 40), Material = "Metal" },
	{ Id = "container", Name = "Container", Category = "Storage", Size = size(20, 9, 8), Cost = 900, Layer = "Object", RequiresGarageLevel = 3, Storage = 40, Color = Color3.fromRGB(60, 110, 80), Material = "CorrodedMetal" },

	-- Lighting
	{ Id = "lamp_floor", Name = "Work lamp",  Category = "Lighting", Size = size(2, 8, 2),  Cost = 25, Layer = "Object", RequiresGarageLevel = 1, Color = DARK, Material = "Metal" },
	{ Id = "tube_light", Name = "Tube light", Category = "Lighting", Size = size(6, 1, 1),  Cost = 30, Layer = "Wall",   RequiresGarageLevel = 2, Color = Color3.fromRGB(240, 240, 255), Material = "Neon" },
	{ Id = "neon_sign",  Name = "Neon sign",  Category = "Lighting", Size = size(8, 3, 0.5), Cost = 150, Layer = "Wall",  RequiresGarageLevel = 3, Color = Color3.fromRGB(255, 60, 160), Material = "Neon" },
	{ Id = "spotlight",  Name = "Spotlight",  Category = "Lighting", Size = size(2, 3, 2),  Cost = 60, Layer = "Object", RequiresGarageLevel = 5, Color = DARK, Material = "Metal" },

	-- Outdoor
	{ Id = "fence_8",   Name = "Fence 8",   Category = "Outdoor", Size = size(8, 5, 0.5),  Cost = 15, Layer = "Object", RequiresGarageLevel = 1, Mountable = true, Color = STEEL, Material = "DiamondPlate" },
	{ Id = "gate_16",   Name = "Gate",      Category = "Outdoor", Size = size(16, 5, 0.5), Cost = 80, Layer = "Object", RequiresGarageLevel = 1, VehiclePassable = true, Color = STEEL, Material = "Metal" },
	{ Id = "driveway",  Name = "Driveway",  Category = "Outdoor", Size = size(16, 0.2, 16), Cost = 20, Layer = "Floor", RequiresGarageLevel = 1, VehiclePassable = true, Color = DARK, Material = "Asphalt" },
	{ Id = "sign_post", Name = "Garage sign", Category = "Outdoor", Size = size(6, 8, 1),  Cost = 40, Layer = "Object", RequiresGarageLevel = 2, Color = Color3.fromRGB(40, 40, 60), Material = "Metal" },

	-- Showroom
	{ Id = "display_platform", Name = "Display platform", Category = "Showroom", Size = size(16, 1, 20), Cost = 500, Layer = "Object", RequiresGarageLevel = 5, VehiclePassable = true, Color = Color3.fromRGB(230, 230, 235), Material = "Marble" },
	{ Id = "rope_barrier",     Name = "Rope barrier",     Category = "Showroom", Size = size(8, 3, 0.5), Cost = 30,  Layer = "Object", RequiresGarageLevel = 5, Color = Color3.fromRGB(180, 30, 40), Material = "Fabric" },

	-- Decor
	{ Id = "poster",     Name = "Poster",          Category = "Decor", Size = size(4, 5, 0.5), Cost = 10,  Layer = "Wall",   RequiresGarageLevel = 4, Color = Color3.fromRGB(230, 200, 120), Material = "SmoothPlastic" },
	{ Id = "plant",      Name = "Plant",           Category = "Decor", Size = size(2, 4, 2),   Cost = 15,  Layer = "Object", RequiresGarageLevel = 1, Color = Color3.fromRGB(60, 140, 70), Material = "Grass" },
	{ Id = "tool_chest", Name = "Tool chest",      Category = "Decor", Size = size(4, 4, 2),   Cost = 70,  Layer = "Object", RequiresGarageLevel = 1, Color = Color3.fromRGB(190, 40, 40), Material = "Metal" },
	{ Id = "radio",      Name = "Radio",           Category = "Decor", Size = size(2, 2, 1),   Cost = 25,  Layer = "Object", RequiresGarageLevel = 2, Color = DARK, Material = "SmoothPlastic" },
	{ Id = "sofa",       Name = "Sofa",            Category = "Decor", Size = size(8, 3, 3),   Cost = 90,  Layer = "Object", RequiresGarageLevel = 1, Color = Color3.fromRGB(110, 70, 50), Material = "Fabric" },
	{ Id = "vending",    Name = "Vending machine", Category = "Decor", Size = size(4, 7, 3),   Cost = 200, Layer = "Object", RequiresGarageLevel = 1, Color = Color3.fromRGB(200, 40, 60), Material = "SmoothPlastic" },
}

local ById: { [string]: Piece } = {}
for _, piece in List do
	assert(ById[piece.Id] == nil, `Duplicate build piece {piece.Id}`)
	ById[piece.Id] = piece
end

-- Paint tool. Free, cosmetic only.
-- stylua: ignore
local Colours: { PaintColour } = {
	{ Id = "concrete", Name = "Concrete",    Color = CONCRETE },
	{ Id = "white",    Name = "White",       Color = Color3.fromRGB(240, 240, 240) },
	{ Id = "black",    Name = "Black",       Color = Color3.fromRGB(30, 30, 35) },
	{ Id = "steel",    Name = "Steel",       Color = STEEL },
	{ Id = "red",      Name = "Red",         Color = Color3.fromRGB(200, 45, 45) },
	{ Id = "orange",   Name = "Orange",      Color = Color3.fromRGB(230, 120, 30) },
	{ Id = "yellow",   Name = "Yellow",      Color = YELLOW },
	{ Id = "green",    Name = "Green",       Color = Color3.fromRGB(60, 140, 70) },
	{ Id = "blue",     Name = "Blue",        Color = Color3.fromRGB(40, 90, 190) },
	{ Id = "purple",   Name = "Purple",      Color = Color3.fromRGB(120, 60, 170) },
	{ Id = "brick",    Name = "Brick red",   Color = BRICK },
	{ Id = "wood",     Name = "Wood brown",  Color = WOOD },
}
-- stylua: ignore
local Materials: { PaintMaterial } = {
	{ Id = "plastic",  Name = "Smooth",       Material = "SmoothPlastic", RequiresGarageLevel = 1 },
	{ Id = "concrete", Name = "Concrete",     Material = "Concrete",      RequiresGarageLevel = 1 },
	{ Id = "wood",     Name = "Wood planks",  Material = "WoodPlanks",    RequiresGarageLevel = 1 },
	{ Id = "metal",    Name = "Metal",        Material = "Metal",         RequiresGarageLevel = 1 },
	{ Id = "plate",    Name = "Diamond plate", Material = "DiamondPlate", RequiresGarageLevel = 2 },
	{ Id = "brick",    Name = "Brick",        Material = "Brick",         RequiresGarageLevel = 3 },
	{ Id = "marble",   Name = "Marble",       Material = "Marble",        RequiresGarageLevel = 5 },
}

local ColourById: { [string]: PaintColour } = {}
for _, colour in Colours do
	ColourById[colour.Id] = colour
end
local MaterialById: { [string]: PaintMaterial } = {}
for _, material in Materials do
	MaterialById[material.Id] = material
end

return {
	Categories = CATEGORIES,
	List = List,
	ById = ById,
	Colours = Colours,
	ColourById = ColourById,
	Materials = Materials,
	MaterialById = MaterialById,

	LIFT_ID = "lift_2post",
	-- Where the starter lift goes in a brand-new layout (plot-local, studs). Players can move it.
	STARTER_LIFT = { X = 0, Z = 8, R = 0 },

	-- Grid snapping (plan 5.3): 1-stud steps, 0.25 fine grid toggle
	GRID = 1,
	FINE_GRID = 0.25,
	-- Rotation: 90° steps, 15° in fine mode
	ROTATE_STEP = 90,
	FINE_ROTATE_STEP = 15,

	-- Delete refunds 100% within 60 seconds of placing, 50% after that
	FULL_REFUND_SECONDS = 60,
	LATE_REFUND_SHARE = 0.5,

	UNDO_STEPS = 20,
	MAX_HEIGHT = 24, -- studs above the plot floor (no second floor in v1 graybox)
	MAX_PIECES = 400, -- per layout; keeps saves and server load bounded
	MAX_FILL_TILES = 64, -- floor fill: tiles in one drag
	-- Storage you get with no storage pieces placed (the level's StorageCap is the ceiling).
	-- GUESS: equals the Lv 1 cap so the first session never needs a shelf.
	BASE_STORAGE = 20,

	-- Lift reachability (plan 5.3 "A lift must be reachable by a vehicle from a door or gate").
	-- A car is treated as a disc this wide (radius, studs) on a grid of this cell size.
	VEHICLE_CLEARANCE = 3.5,
	REACH_CELL = 2,

	-- Floating-point slack for "touching is not overlapping"
	EPSILON = 0.01,
}
