--!strict
--[[
  Models/PieceBuilders
  Purpose:  Builders for every garage build piece (Config/Build on the build-mode branch):
            walls, doors, floors, lift, repair bench, paint booth, storage, lights, outdoor,
            showroom and decor. Each Models/Pieces/<PieceId> module returns get("<PieceId>").
  Doc:      Development guideline, section 5.3 (Build mode), 9.2 (Garage interior), section 1
  Uses:     Models/Kit, Models/MeshCache
  Used by:  Models/Pieces/*, build mode (src/shared/Build/PieceModels.luau), Server/Dev/ModelGallery
  Notes:    Build-mode contract (agreed with the build-mode thread):
              function(def: { Id: string, Size: Vector3 }): Model
              PrimaryPart "Root": invisible, CanCollide=false box of def.Size, bottom on the floor,
              pivot = Root CFrame. Front faces -Z; walls run along X, thickness along Z;
              Wall-layer pieces have their back on +Z. Everything anchored and inside def.Size.
              Parts the paint tool may recolour carry Paintable=true (never glass/neon/rubber).
            A Blender mesh with the piece id is used when loaded (stretched to def.Size);
            otherwise the part-built version below.
]]

local Kit = require(script.Parent.Kit)
local MeshCache = require(script.Parent.MeshCache)

local P = Kit.Palette
local M = Enum.Material

export type PieceDef = { Id: string, Size: Vector3 }
type Ctx = {
	model: Model,
	size: Vector3,
	X: number,
	Y: number,
	Z: number,
	hx: number,
	hz: number,
	color: Color3?,
}
type Builder = (ctx: Ctx) -> ()

local PieceBuilders = {}

local function paintable(part: Instance)
	for _, p in (if part:IsA("BasePart") then { part } else part:GetDescendants()) :: { Instance } do
		if p:IsA("BasePart") and p.Name ~= "Root" then
			p:SetAttribute("Paintable", true)
			p:SetAttribute("Role", "Paint")
		end
	end
end

-- Box from ranges, in floor space (y = 0 is the floor, piece centred on X/Z).
local function S(ctx: Ctx, name: string, x0: number, x1: number, y0: number, y1: number, z0: number, z1: number, color: Color3, material: Enum.Material?, role: string?): Part
	local part = Kit.span(ctx.model, name, CFrame.identity, x0, x1, y0, y1, z0, z1, color, material, role)
	if role == "Paint" then
		part:SetAttribute("Paintable", true)
	end
	return part
end

local function light(parent: BasePart, kind: string, color: Color3, range: number, brightness: number, face: Enum.NormalId?)
	local l: Light
	if kind == "Spot" then
		local spot = Instance.new("SpotLight")
		spot.Face = face or Enum.NormalId.Bottom
		spot.Angle = 70
		l = spot
	elseif kind == "Surface" then
		local surface = Instance.new("SurfaceLight")
		surface.Face = face or Enum.NormalId.Bottom
		surface.Angle = 110
		l = surface
	else
		l = Instance.new("PointLight")
	end
	l.Color = color
	l.Range = range
	l.Brightness = brightness
	l.Shadows = false
	l.Parent = parent
end

local function signText(part: BasePart, face: Enum.NormalId, text: string, color: Color3, font: Enum.Font?)
	local gui = Instance.new("SurfaceGui")
	gui.Name = "SignText"
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.Name = "Text"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.TextScaled = true
	label.Font = font or Enum.Font.FredokaOne
	label.Text = text
	label.TextColor3 = color
	label.Parent = gui
	gui.Parent = part
end

local function hazardStripes(ctx: Ctx, x0: number, x1: number, y0: number, y1: number, z0: number, z1: number, count: number)
	for i = 0, count - 1 do
		local a = y0 + (y1 - y0) * i / count
		local b = y0 + (y1 - y0) * (i + 1) / count
		S(ctx, "HazardStripe", x0, x1, a, b, z0, z1, if i % 2 == 0 then P.Safety else P.SafetyBlack)
	end
end

local Builders: { [string]: Builder } = {}
local decorateMesh: (ctx: Ctx, id: string) -> ()

------------------------------------------------------------------------------------ structure
local function plainWall(ctx: Ctx, color: Color3, material: Enum.Material)
	S(ctx, "Wall", -ctx.hx, ctx.hx, 0.3, ctx.Y - 0.3, -ctx.hz + 0.05, ctx.hz - 0.05, ctx.color or color, material, "Paint")
	S(ctx, "Skirting", -ctx.hx, ctx.hx, 0, 0.3, -ctx.hz, ctx.hz, P.ConcreteDark, M.Concrete)
	S(ctx, "Cap", -ctx.hx, ctx.hx, ctx.Y - 0.3, ctx.Y, -ctx.hz, ctx.hz, P.ConcreteDark, M.Concrete)
end

Builders.wall_4 = function(ctx)
	plainWall(ctx, P.Concrete, M.Concrete)
end
Builders.wall_8 = Builders.wall_4
Builders.wall_16 = function(ctx)
	plainWall(ctx, P.Concrete, M.Concrete)
	-- expansion joint every 8 studs keeps long walls on the 8-stud grid look
	for x = -ctx.hx + 8, ctx.hx - 1, 8 do
		S(ctx, "Joint", x - 0.05, x + 0.05, 0.3, ctx.Y - 0.3, -ctx.hz - 0.01, ctx.hz + 0.01, P.ConcreteDark, M.Concrete)
	end
end
Builders.wall_brick_8 = function(ctx)
	plainWall(ctx, Color3.fromRGB(160, 80, 60), M.Brick)
end
Builders.pillar = function(ctx)
	S(ctx, "Pillar", -ctx.hx + 0.05, ctx.hx - 0.05, 0.3, ctx.Y - 0.3, -ctx.hz + 0.05, ctx.hz - 0.05, ctx.color or P.Concrete, M.Concrete, "Paint")
	S(ctx, "Base", -ctx.hx, ctx.hx, 0, 0.3, -ctx.hz, ctx.hz, P.ConcreteDark, M.Concrete)
	S(ctx, "Cap", -ctx.hx, ctx.hx, ctx.Y - 0.3, ctx.Y, -ctx.hz, ctx.hz, P.ConcreteDark, M.Concrete)
	hazardStripes(ctx, -ctx.hx - 0.0, ctx.hx, 0.3, 2.3, -ctx.hz - 0.02, -ctx.hz + 0.02, 4)
end

Builders.wall_door = function(ctx)
	local door = math.min(4, ctx.X - 2) / 2
	local top = math.min(8, ctx.Y - 1)
	S(ctx, "Wall_Left", -ctx.hx, -door - 0.2, 0, ctx.Y, -ctx.hz, ctx.hz, ctx.color or P.Concrete, M.Concrete, "Paint")
	S(ctx, "Wall_Right", door + 0.2, ctx.hx, 0, ctx.Y, -ctx.hz, ctx.hz, ctx.color or P.Concrete, M.Concrete, "Paint")
	S(ctx, "Wall_Lintel", -door - 0.2, door + 0.2, top + 0.2, ctx.Y, -ctx.hz, ctx.hz, ctx.color or P.Concrete, M.Concrete, "Paint")
	S(ctx, "DoorFrame_L", -door - 0.2, -door, 0, top + 0.2, -ctx.hz - 0.02, ctx.hz + 0.02, P.SteelDark, M.Metal)
	S(ctx, "DoorFrame_R", door, door + 0.2, 0, top + 0.2, -ctx.hz - 0.02, ctx.hz + 0.02, P.SteelDark, M.Metal)
	S(ctx, "DoorFrame_Top", -door - 0.2, door + 0.2, top, top + 0.2, -ctx.hz - 0.02, ctx.hz + 0.02, P.SteelDark, M.Metal)
	local leaf = Kit.box(ctx.model, "DoorLeaf", Vector3.new(2 * door, top, 0.2), CFrame.new(0, top / 2, 0), P.Wood, M.WoodPlanks, "Paint")
	leaf:SetAttribute("Paintable", true)
	Kit.box(ctx.model, "DoorHandle", Vector3.new(0.4, 0.15, 0.15), leaf.CFrame * CFrame.new(door - 0.5, 0, -0.15), P.Chrome, M.Metal)
	Kit.box(ctx.model, "DoorWindow", Vector3.new(1.2, 1.4, 0.22), leaf.CFrame * CFrame.new(0, top * 0.25, 0), P.Glass, M.Glass, "Glass").Transparency = 0.4
	S(ctx, "Skirting", -ctx.hx, -door - 0.2, 0, 0.3, -ctx.hz - 0.01, ctx.hz + 0.01, P.ConcreteDark, M.Concrete)
	S(ctx, "Skirting", door + 0.2, ctx.hx, 0, 0.3, -ctx.hz - 0.01, ctx.hz + 0.01, P.ConcreteDark, M.Concrete)
end

Builders.wall_window = function(ctx)
	local w = math.min(5, ctx.X - 2) / 2
	local y0, y1 = 3.5, math.min(7.5, ctx.Y - 1)
	local c = ctx.color or P.Concrete
	S(ctx, "Wall_Lower", -ctx.hx, ctx.hx, 0, y0, -ctx.hz, ctx.hz, c, M.Concrete, "Paint")
	S(ctx, "Wall_Upper", -ctx.hx, ctx.hx, y1, ctx.Y, -ctx.hz, ctx.hz, c, M.Concrete, "Paint")
	S(ctx, "Wall_Left", -ctx.hx, -w, y0, y1, -ctx.hz, ctx.hz, c, M.Concrete, "Paint")
	S(ctx, "Wall_Right", w, ctx.hx, y0, y1, -ctx.hz, ctx.hz, c, M.Concrete, "Paint")
	S(ctx, "Sill", -w - 0.3, w + 0.3, y0 - 0.2, y0, -ctx.hz - 0.25, ctx.hz + 0.05, P.ConcreteDark, M.Concrete)
	local glass = S(ctx, "Glass", -w, w, y0, y1, -0.05, 0.05, P.Glass, M.Glass, "Glass")
	glass.Transparency = 0.5
	S(ctx, "Mullion", -0.08, 0.08, y0, y1, -0.12, 0.12, P.SteelDark, M.Metal)
	S(ctx, "Transom", -w, w, (y0 + y1) / 2 - 0.08, (y0 + y1) / 2 + 0.08, -0.12, 0.12, P.SteelDark, M.Metal)
	S(ctx, "Skirting", -ctx.hx, ctx.hx, 0, 0.3, -ctx.hz - 0.01, ctx.hz + 0.01, P.ConcreteDark, M.Concrete)
end

Builders.wall_glass_8 = function(ctx)
	S(ctx, "Frame_Bottom", -ctx.hx, ctx.hx, 0, 0.4, -ctx.hz, ctx.hz, P.SteelDark, M.Metal)
	S(ctx, "Frame_Top", -ctx.hx, ctx.hx, ctx.Y - 0.4, ctx.Y, -ctx.hz, ctx.hz, P.SteelDark, M.Metal)
	local panes = math.max(1, math.floor(ctx.X / 2.7))
	for i = 0, panes do
		local x = -ctx.hx + i * ctx.X / panes
		S(ctx, "Frame_Post", math.max(-ctx.hx, x - 0.12), math.min(ctx.hx, x + 0.12), 0.4, ctx.Y - 0.4, -ctx.hz, ctx.hz, P.SteelDark, M.Metal)
	end
	local glass = S(ctx, "Glass", -ctx.hx + 0.1, ctx.hx - 0.1, 0.4, ctx.Y - 0.4, -0.06, 0.06, P.Glass, M.Glass, "Glass")
	glass.Transparency = 0.6
end

Builders.door_roller = function(ctx)
	local c = ctx.color or P.Steel
	S(ctx, "Post_L", -ctx.hx, -ctx.hx + 0.6, 0, ctx.Y, -ctx.hz, ctx.hz, P.SteelDark, M.Metal)
	S(ctx, "Post_R", ctx.hx - 0.6, ctx.hx, 0, ctx.Y, -ctx.hz, ctx.hz, P.SteelDark, M.Metal)
	hazardStripes(ctx, -ctx.hx - 0.01, -ctx.hx + 0.61, 0, 2.4, -ctx.hz - 0.02, -ctx.hz + 0.01, 6)
	hazardStripes(ctx, ctx.hx - 0.61, ctx.hx + 0.01, 0, 2.4, -ctx.hz - 0.02, -ctx.hz + 0.01, 6)
	S(ctx, "RollHousing", -ctx.hx, ctx.hx, ctx.Y - 1.2, ctx.Y, -ctx.hz, ctx.hz, P.SteelDark, M.Metal)
	-- door half open: slats from the housing down to ~4 studs so cars visibly pass under
	local bottom = math.max(ctx.Y * 0.45, 4.2)
	local y = ctx.Y - 1.2
	local i = 0
	while y - 0.5 >= bottom do
		S(ctx, "Slat", -ctx.hx + 0.6, ctx.hx - 0.6, y - 0.5, y - 0.04, -0.15, 0.15, if i % 2 == 0 then c else c:Lerp(P.SteelDark, 0.15), M.Metal, "Paint")
		y -= 0.5
		i += 1
	end
	S(ctx, "BottomBar", -ctx.hx + 0.6, ctx.hx - 0.6, y - 0.3, y, -0.2, 0.2, P.SteelDark, M.Metal)
	S(ctx, "Handle", -0.6, 0.6, y - 0.25, y - 0.1, -0.35, -0.2, P.Chrome, M.Metal)
end

Builders.floor_concrete = function(ctx)
	S(ctx, "Slab", -ctx.hx, ctx.hx, 0, ctx.Y, -ctx.hz, ctx.hz, ctx.color or P.Concrete, M.Concrete, "Paint")
	S(ctx, "Seam", -0.04, 0.04, ctx.Y, ctx.Y + 0.01, -ctx.hz, ctx.hz, P.ConcreteDark, M.Concrete)
	S(ctx, "Seam", -ctx.hx, ctx.hx, ctx.Y, ctx.Y + 0.01, -0.04, 0.04, P.ConcreteDark, M.Concrete)
	local stain = Kit.cylinder(ctx.model, "OilStain", 0.01, math.min(ctx.X, ctx.Z) * 0.3, CFrame.new(ctx.hx * 0.35, ctx.Y + 0.005, -ctx.hz * 0.3) * Kit.AXIS_Y, P.OilStain)
	stain.Transparency = 0.4
end

Builders.floor_epoxy = function(ctx)
	S(ctx, "Slab", -ctx.hx, ctx.hx, 0, ctx.Y, -ctx.hz, ctx.hz, ctx.color or Color3.fromRGB(70, 90, 120), M.SmoothPlastic, "Paint").Reflectance = 0.08
	-- yellow safety line along the front and back edges (level 3+ look, section 9.2)
	S(ctx, "SafetyLine", -ctx.hx, ctx.hx, ctx.Y, ctx.Y + 0.01, -ctx.hz + 0.2, -ctx.hz + 0.5, P.Safety)
	S(ctx, "SafetyLine", -ctx.hx, ctx.hx, ctx.Y, ctx.Y + 0.01, ctx.hz - 0.5, ctx.hz - 0.2, P.Safety)
end

------------------------------------------------------------------------------------ work
Builders.lift_2post = function(ctx)
	local postX = ctx.hx - 0.7
	local c = ctx.color or P.Safety
	for _, s in { -1, 1 } do
		local x = s * postX
		S(ctx, "BasePlate", x - 0.7, x + 0.7, 0, 0.15, -1.1, 1.1, P.SteelDark, M.DiamondPlate)
		S(ctx, "Post", x - 0.5, x + 0.5, 0.15, ctx.Y - 0.6, -0.7, 0.7, c, M.Metal, "Paint")
		S(ctx, "Post_Channel", x - 0.15 * s - 0.15, x - 0.15 * s + 0.15, 0.4, ctx.Y - 0.8, -0.72, 0.72, P.SteelDark, M.Metal)
		-- carriage holding the two swing arms
		S(ctx, "Carriage", x - 0.75 * s - 0.35, x - 0.75 * s + 0.35, 0.2, 1.4, -0.8, 0.8, P.SteelDark, M.Metal)
		Kit.cylinder(ctx.model, "HydraulicRam", ctx.Y * 0.55, 0.35, CFrame.new(x + s * 0.55, ctx.Y * 0.3, 0.5) * Kit.AXIS_Y, P.Chrome, M.Metal)
		for _, dz in { -1, 1 } do
			local from = Vector3.new(x - 0.9 * s, 0.35, dz * 0.6)
			local to = Vector3.new(s * 2.4, 0.35, dz * math.min(4.2, ctx.hz - 1))
			Kit.beam(ctx.model, "SwingArm", CFrame.identity, from, to, 0.35, P.SteelDark, M.Metal)
			Kit.cylinder(ctx.model, "ArmPad", 0.2, 0.8, CFrame.new(to + Vector3.new(0, 0.25, 0)) * Kit.AXIS_Y, P.Rubber, nil, "Rubber")
		end
		hazardStripes(ctx, x - 0.51, x + 0.51, 0.15, 1.65, -0.72, -0.7, 4)
	end
	-- overhead bar with the safety shut-off
	S(ctx, "OverheadBar", -postX - 0.5, postX + 0.5, ctx.Y - 0.6, ctx.Y, -0.4, 0.4, c, M.Metal, "Paint")
	S(ctx, "ShutoffBar", -postX + 0.6, postX - 0.6, ctx.Y - 1.0, ctx.Y - 0.8, -0.1, 0.1, P.SafetyBlack, M.Metal)
	-- control box on the left post
	local box = S(ctx, "ControlBox", -postX - 0.5, -postX + 0.4, 3.2, 4.4, -1.1, -0.7, P.SafetyBlack, M.Metal)
	Kit.cylinder(ctx.model, "Button_Up", 0.1, 0.25, CFrame.new(-postX - 0.05, 4.0, -1.15) * Kit.AXIS_Z, Color3.fromRGB(60, 190, 80), M.Neon, "Light")
	Kit.cylinder(ctx.model, "Button_Down", 0.1, 0.25, CFrame.new(-postX - 0.05, 3.6, -1.15) * Kit.AXIS_Z, P.TailLight, M.Neon, "Light")
	box:SetAttribute("Interact", "LiftControl")
end

local function benchTop(ctx: Ctx, topColor: Color3, topMaterial: Enum.Material)
	local top = ctx.Y - 0.5
	S(ctx, "Top", -ctx.hx, ctx.hx, top - 0.3, top, -ctx.hz, ctx.hz, topColor, topMaterial)
	return top
end

Builders.work_repair_bench = function(ctx)
	local top = benchTop(ctx, P.Wood, M.WoodPlanks)
	local c = ctx.color or P.ToolRed
	-- red drawer cabinets at both ends
	for _, s in { -1, 1 } do
		local x0, x1 = s * (ctx.hx - 0.1), s * (ctx.hx - 2.4)
		S(ctx, "Cabinet", x0, x1, 0.1, top - 0.3, -ctx.hz + 0.1, ctx.hz - 0.1, c, M.Metal, "Paint")
		for i = 0, 3 do
			local y = 0.4 + i * (top - 0.8) / 4
			S(ctx, "Drawer_Handle", (x0 + x1) / 2 - 0.5, (x0 + x1) / 2 + 0.5, y + 0.35, y + 0.45, -ctx.hz, -ctx.hz + 0.1, P.Chrome, M.Metal)
			S(ctx, "Drawer_Seam", x0, x1, y, y + 0.05, -ctx.hz + 0.05, -ctx.hz + 0.1, P.SteelDark, M.Metal)
		end
	end
	S(ctx, "Shelf", -ctx.hx + 2.4, ctx.hx - 2.4, 0.6, 0.8, -ctx.hz + 0.2, ctx.hz - 0.2, P.WoodDark, M.WoodPlanks)
	-- bench vice on the right end (the repair mini-game prop)
	local vx = ctx.hx - 1.0
	S(ctx, "Vice_Body", vx - 0.4, vx + 0.4, top, top + 0.6, -ctx.hz + 0.2, -ctx.hz + 1.2, P.FadedBlue, M.Metal)
	S(ctx, "Vice_Jaw", vx - 0.45, vx + 0.45, top + 0.6, top + 0.9, -ctx.hz + 0.2, -ctx.hz + 0.45, P.SteelDark, M.Metal)
	Kit.cylinder(ctx.model, "Vice_Screw", 0.9, 0.15, CFrame.new(vx, top + 0.35, -ctx.hz - 0.1) * Kit.AXIS_Z, P.Chrome, M.Metal)
	-- tools and a part on the bench
	S(ctx, "Wrench", -1.2, 0.1, top, top + 0.08, -0.4, -0.15, P.Chrome, M.Metal)
	Kit.cylinder(ctx.model, "Gauge", 0.12, 0.5, CFrame.new(0.8, top + 0.06, 0.3) * Kit.AXIS_Y, P.Black)
	local lamp = Vector3.new(-ctx.hx + 1, top, ctx.hz - 0.4)
	Kit.beam(ctx.model, "Lamp_Arm", CFrame.identity, lamp, lamp + Vector3.new(0.6, math.min(0.45, ctx.Y - top - 0.05), -0.3), 0.1, P.SteelDark, M.Metal)
end

Builders.workbench = function(ctx)
	local top = benchTop(ctx, ctx.color or P.Wood, M.WoodPlanks)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			S(ctx, "Leg", sx * (ctx.hx - 0.2) - 0.2, sx * (ctx.hx - 0.2) + 0.2, 0, top - 0.3, sz * (ctx.hz - 0.2) - 0.2, sz * (ctx.hz - 0.2) + 0.2, P.WoodDark, M.Wood)
		end
	end
	S(ctx, "Shelf", -ctx.hx + 0.2, ctx.hx - 0.2, 0.6, 0.8, -ctx.hz + 0.2, ctx.hz - 0.2, P.WoodDark, M.WoodPlanks)
	Kit.cylinder(ctx.model, "Tyre", 0.6, 1.6, CFrame.new(-ctx.hx + 1.3, 1.1, 0) * Kit.AXIS_Y, P.Rubber, nil, "Rubber")
	S(ctx, "Toolbox", 0.5, 2.0, top, top + 0.5, -0.5, 0.3, P.ToolRed, M.Metal)
end

Builders.work_paint_booth = function(ctx)
	local hx, hz, Y = ctx.hx, ctx.hz, ctx.Y
	local c = ctx.color or P.White
	S(ctx, "FloorGrate", -hx + 0.3, hx - 0.3, 0, 0.15, -hz + 0.3, hz - 0.3, P.Steel, M.DiamondPlate)
	for _, sx in { -1, 1 } do
		for _, z in { -hz + 0.3, 0, hz - 0.3 } do
			S(ctx, "Post", sx * (hx - 0.3) - 0.3, sx * (hx - 0.3) + 0.3, 0, Y - 0.8, z - 0.3, z + 0.3, c, M.Metal, "Paint")
		end
		-- translucent side curtains
		local curtain = S(ctx, "Curtain", sx * (hx - 0.35) - 0.05, sx * (hx - 0.35) + 0.05, 0.15, Y - 0.8, -hz + 0.6, hz - 0.6, Color3.fromRGB(235, 240, 245), M.SmoothPlastic)
		curtain.Transparency = 0.45
		curtain.CastShadow = false
		S(ctx, "LightStrip", sx * (hx - 0.9) - 0.15, sx * (hx - 0.9) + 0.15, Y - 1.0, Y - 0.85, -hz + 1, hz - 1, P.WorkLight, M.Neon, "Light")
	end
	-- roof with two extraction fans
	S(ctx, "Roof", -hx, hx, Y - 0.8, Y - 0.4, -hz, hz, c, M.Metal, "Paint")
	for _, z in { -hz * 0.45, hz * 0.45 } do
		Kit.cylinder(ctx.model, "FanHousing", 0.4, 3.2, CFrame.new(0, Y - 0.2, z) * Kit.AXIS_Y, P.SteelDark, M.Metal)
		for i = 0, 3 do
			Kit.box(ctx.model, "FanBlade", Vector3.new(0.3, 0.05, 1.3), CFrame.new(0, Y - 0.02, z) * CFrame.Angles(0, i * math.pi / 2, 0) * CFrame.new(0, 0, 0.7) * CFrame.Angles(0, 0, 0.4), P.Steel, M.Metal)
		end
	end
	-- back wall with the filter grid
	S(ctx, "BackWall", -hx + 0.3, hx - 0.3, 0.15, Y - 0.8, hz - 0.3, hz, c, M.Metal, "Paint")
	for i = 1, 5 do
		local x = -hx + i * (2 * hx) / 6
		S(ctx, "Filter", x - 0.8, x + 0.8, 1.5, Y - 2.5, hz - 0.36, hz - 0.3, Color3.fromRGB(200, 205, 190), M.Fabric)
	end
	-- spray gun stand and hose
	local stand = Vector3.new(hx - 1.6, 0, hz - 1.6)
	Kit.cylinder(ctx.model, "Stand_Pole", 3.5, 0.2, CFrame.new(stand + Vector3.new(0, 1.85, 0)) * Kit.AXIS_Y, P.SteelDark, M.Metal)
	Kit.cylinder(ctx.model, "Stand_Base", 0.15, 1.2, CFrame.new(stand + Vector3.new(0, 0.22, 0)) * Kit.AXIS_Y, P.SteelDark, M.Metal)
	Kit.box(ctx.model, "SprayGun", Vector3.new(0.25, 0.6, 0.7), CFrame.new(stand + Vector3.new(0, 3.2, -0.3)), P.Chrome, M.Metal)
	Kit.ring(ctx.model, "HoseReel", CFrame.new(stand + Vector3.new(0.4, 2.4, 0)), 1.0, 0.18, 0.4, 10, P.TailLight)
	-- sign over the entrance
	local sign = S(ctx, "Sign", -2.5, 2.5, Y - 2.0, Y - 0.85, -hz + 0.05, -hz + 0.25, P.SafetyBlack, M.SmoothPlastic)
	signText(sign, Enum.NormalId.Front, "PAINT", P.Safety)
end

Builders.compressor = function(ctx)
	local r = math.min(ctx.X, ctx.Z) / 2 - 0.2
	Kit.cylinder(ctx.model, "Tank", ctx.Y - 1.4, 2 * r, CFrame.new(0, (ctx.Y - 1.4) / 2 + 0.4, 0) * Kit.AXIS_Y, ctx.color or P.ToolRed, M.Metal, "Paint"):SetAttribute("Paintable", true)
	Kit.cylinder(ctx.model, "Tank_Cap", 0.1, 2 * r - 0.2, CFrame.new(0, ctx.Y - 0.95, 0) * Kit.AXIS_Y, P.SteelDark, M.Metal)
	S(ctx, "Motor", -r * 0.7, r * 0.7, ctx.Y - 1.0, ctx.Y - 0.1, -r * 0.5, r * 0.5, P.SteelDark, M.Metal)
	Kit.cylinder(ctx.model, "Gauge", 0.1, 0.45, CFrame.new(0, ctx.Y - 0.55, -r * 0.5 - 0.05) * Kit.AXIS_Z, P.White)
	for _, s in { -1, 1 } do
		Kit.cylinder(ctx.model, "Wheel", 0.25, 0.8, CFrame.new(s * (r - 0.1), 0.4, r * 0.3), P.Rubber, nil, "Rubber")
	end
	Kit.ring(ctx.model, "HoseCoil", CFrame.new(r + 0.05, 1.4, 0), 1.2, 0.15, 0.2, 10, P.Indicator)
end

Builders.tyre_machine = function(ctx)
	local c = ctx.color or Color3.fromRGB(40, 90, 160)
	S(ctx, "Base", -ctx.hx + 0.3, ctx.hx - 0.3, 0, 2.2, -ctx.hz + 0.6, ctx.hz - 0.3, c, M.Metal, "Paint")
	Kit.cylinder(ctx.model, "Turntable", 0.25, 2.6, CFrame.new(0, 2.35, -0.2) * Kit.AXIS_Y, P.SteelDark, M.Metal)
	Kit.cylinder(ctx.model, "Tyre", 0.9, 2.4, CFrame.new(0, 2.95, -0.2) * Kit.AXIS_Y, P.Rubber, nil, "Rubber")
	Kit.cylinder(ctx.model, "Rim", 0.95, 1.5, CFrame.new(0, 2.95, -0.2) * Kit.AXIS_Y, P.Chrome, M.Metal)
	S(ctx, "Column", -0.35, 0.35, 2.2, ctx.Y - 0.2, ctx.hz - 1.0, ctx.hz - 0.3, c, M.Metal, "Paint")
	S(ctx, "Arm", -0.2, 0.2, ctx.Y - 0.7, ctx.Y - 0.3, -0.2, ctx.hz - 0.6, P.SteelDark, M.Metal)
	S(ctx, "Head", -0.25, 0.25, 3.5, ctx.Y - 0.7, -0.4, 0, P.SteelDark, M.Metal)
	for i = 0, 2 do
		S(ctx, "Pedal", -0.9 + i * 0.7, -0.5 + i * 0.7, 0, 0.2, -ctx.hz + 0.1, -ctx.hz + 0.6, P.SafetyBlack, M.Metal)
	end
end

------------------------------------------------------------------------------------ storage
local BOX_COLORS = { Kit.Brands.Vortex, Kit.Brands.Kestrel, Kit.Brands["Bolt & Co"], Kit.Brands.Nordlys, P.Wood }

local function shelving(ctx: Ctx, levels: number, upright: Color3, beam: Color3, beamRole: string?)
	local rng = Random.new(#ctx.model.Name + levels)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			S(ctx, "Upright", sx * (ctx.hx - 0.15) - 0.15, sx * (ctx.hx - 0.15) + 0.15, 0, ctx.Y, sz * (ctx.hz - 0.15) - 0.15, sz * (ctx.hz - 0.15) + 0.15, upright, M.Metal)
		end
	end
	for i = 0, levels - 1 do
		local y = 0.4 + i * (ctx.Y - 0.6) / levels
		S(ctx, "ShelfDeck", -ctx.hx + 0.3, ctx.hx - 0.3, y, y + 0.12, -ctx.hz + 0.2, ctx.hz - 0.2, P.Steel, M.DiamondPlate)
		for _, sz in { -1, 1 } do
			S(ctx, "Beam", -ctx.hx, ctx.hx, y, y + 0.3, sz * (ctx.hz - 0.1) - 0.1, sz * (ctx.hz - 0.1) + 0.1, beam, M.Metal, beamRole)
		end
		-- boxed parts in brand colours, with gaps
		local x = -ctx.hx + 0.5
		while x < ctx.hx - 1.2 do
			local w = rng:NextNumber(0.8, 1.6)
			local h = math.min(rng:NextNumber(0.6, 1.2), (ctx.Y - 0.6) / levels - 0.4)
			if rng:NextNumber() < 0.75 and x + w < ctx.hx - 0.4 then
				S(ctx, "PartBox", x, x + w, y + 0.12, y + 0.12 + h, -ctx.hz + 0.35, ctx.hz - 0.35, BOX_COLORS[rng:NextInteger(1, #BOX_COLORS)], M.SmoothPlastic)
			end
			x += w + 0.25
		end
	end
end

Builders.shelf = function(ctx)
	shelving(ctx, 4, P.SteelDark, ctx.color or P.Steel, "Paint")
end
Builders.rack = function(ctx)
	shelving(ctx, 3, Color3.fromRGB(40, 70, 140), ctx.color or Color3.fromRGB(210, 110, 40), "Paint")
end

Builders.container = function(ctx)
	local c = ctx.color or Color3.fromRGB(60, 110, 80)
	S(ctx, "Shell", -ctx.hx + 0.1, ctx.hx - 0.1, 0.1, ctx.Y - 0.1, -ctx.hz + 0.1, ctx.hz - 0.1, c, M.CorrodedMetal, "Paint")
	-- corrugation ribs along both long sides and the roof edge
	for x = -ctx.hx + 0.6, ctx.hx - 0.6, 0.8 do
		for _, sz in { -1, 1 } do
			S(ctx, "Rib", x - 0.15, x + 0.15, 0.3, ctx.Y - 0.3, sz * (ctx.hz - 0.1) - 0.08, sz * (ctx.hz - 0.1) + 0.08, c:Lerp(P.Black, 0.12), M.CorrodedMetal, "Paint")
		end
	end
	-- corner castings and the door end (-X)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			for _, y in { 0, ctx.Y - 0.5 } do
				S(ctx, "CornerCasting", sx * ctx.hx - sx * 0.5, sx * ctx.hx, y, y + 0.5, sz * ctx.hz - sz * 0.5, sz * ctx.hz, P.SteelDark, M.Metal)
			end
		end
	end
	for _, sz in { -1, 1 } do
		for _, offset in { 0.25, 0.65 } do
			local z = sz * ctx.hz * offset
			S(ctx, "LockBar", -ctx.hx - 0.02, -ctx.hx + 0.08, 0.6, ctx.Y - 0.6, z - 0.08, z + 0.08, P.Steel, M.Metal)
		end
	end
	S(ctx, "DoorSeam", -ctx.hx - 0.01, -ctx.hx + 0.05, 0.3, ctx.Y - 0.3, -0.04, 0.04, P.Black)
end

------------------------------------------------------------------------------------ lighting
Builders.lamp_floor = function(ctx)
	for i = 0, 2 do
		local a = i / 3 * 2 * math.pi
		Kit.beam(ctx.model, "TripodLeg", CFrame.identity, Vector3.new(math.cos(a) * (ctx.hx - 0.1), 0, math.sin(a) * (ctx.hz - 0.1)), Vector3.new(0, 2.2, 0), 0.12, P.SteelDark, M.Metal, nil, true)
	end
	Kit.cylinder(ctx.model, "Pole", ctx.Y - 2.8, 0.16, CFrame.new(0, (ctx.Y - 2.8) / 2 + 2.2, 0) * Kit.AXIS_Y, P.SteelDark, M.Metal)
	local head = Kit.box(ctx.model, "LampHead", Vector3.new(1.4, 0.9, 0.4), CFrame.new(0, ctx.Y - 0.5, -0.1) * CFrame.Angles(math.rad(-15), 0, 0), ctx.color or P.Safety, M.Metal, "Paint")
	head:SetAttribute("Paintable", true)
	local lens = Kit.box(ctx.model, "Lens", Vector3.new(1.2, 0.7, 0.06), head.CFrame * CFrame.new(0, 0, -0.22), P.WorkLight, M.Neon, "Light")
	light(lens, "Spot", P.WorkLight, 24, 2, Enum.NormalId.Front)
end

Builders.tube_light = function(ctx)
	-- wall-mounted: back on +Z
	S(ctx, "Bracket", -ctx.hx + 0.2, ctx.hx - 0.2, ctx.Y * 0.35, ctx.Y * 0.65, ctx.hz - 0.15, ctx.hz, P.Steel, M.Metal)
	local tube = Kit.cylinder(ctx.model, "Tube", ctx.X - 0.6, math.min(ctx.Y, ctx.Z) * 0.45, CFrame.new(0, ctx.Y / 2, 0), Color3.fromRGB(240, 240, 255), M.Neon, "Light")
	light(tube, "Surface", Color3.fromRGB(240, 240, 255), 16, 1.5, Enum.NormalId.Bottom)
	for _, s in { -1, 1 } do
		S(ctx, "EndCap", s * (ctx.hx - 0.3) - 0.1, s * (ctx.hx - 0.3) + 0.1, ctx.Y * 0.2, ctx.Y * 0.8, -ctx.hz * 0.6, ctx.hz, P.SteelDark, M.Metal)
	end
end

Builders.neon_sign = function(ctx)
	local back = S(ctx, "Backboard", -ctx.hx, ctx.hx, 0, ctx.Y, ctx.hz - 0.15, ctx.hz, P.SafetyBlack, M.SmoothPlastic)
	local neon = ctx.color or Color3.fromRGB(255, 60, 160)
	for _, y in { 0.15, ctx.Y - 0.15 } do
		S(ctx, "NeonTube", -ctx.hx + 0.15, ctx.hx - 0.15, y - 0.07, y + 0.07, ctx.hz - 0.3, ctx.hz - 0.15, neon, M.Neon, "Light")
	end
	for _, x in { -ctx.hx + 0.15, ctx.hx - 0.15 } do
		S(ctx, "NeonTube", x - 0.07, x + 0.07, 0.15, ctx.Y - 0.15, ctx.hz - 0.3, ctx.hz - 0.15, neon, M.Neon, "Light")
	end
	signText(back, Enum.NormalId.Front, "GARAGE", neon, Enum.Font.Bangers)
	light(back, "Point", neon, 10, 1)
end

Builders.spotlight = function(ctx)
	Kit.cylinder(ctx.model, "Base", 0.2, math.min(ctx.X, ctx.Z) - 0.2, CFrame.new(0, 0.1, 0) * Kit.AXIS_Y, P.SteelDark, M.Metal)
	Kit.cylinder(ctx.model, "Stem", ctx.Y - 1.4, 0.2, CFrame.new(0, (ctx.Y - 1.4) / 2 + 0.2, 0) * Kit.AXIS_Y, P.SteelDark, M.Metal)
	local can = Kit.cylinder(ctx.model, "Can", 1.0, 0.9, CFrame.new(0, ctx.Y - 0.6, 0) * CFrame.Angles(math.rad(-35), 0, 0) * Kit.AXIS_Z, ctx.color or P.Black, M.Metal, "Paint")
	can:SetAttribute("Paintable", true)
	local lens = Kit.cylinder(ctx.model, "Lens", 0.05, 0.75, can.CFrame * CFrame.new(-0.52, 0, 0), P.WorkLight, M.Neon, "Light")
	light(lens, "Spot", P.WorkLight, 30, 3, Enum.NormalId.Left)
end

------------------------------------------------------------------------------------ outdoor
Builders.fence_8 = function(ctx)
	local c = ctx.color or P.Steel
	for _, s in { -1, 1 } do
		S(ctx, "Post", s * ctx.hx - s * 0.3, s * ctx.hx, 0, ctx.Y, -ctx.hz, ctx.hz, P.SteelDark, M.Metal)
	end
	for x = -ctx.hx + 0.45, ctx.hx - 0.45, 0.5 do
		S(ctx, "Corrugation", x - 0.2, x + 0.2, 0.2, ctx.Y - 0.3, -0.1 + ((x * 2) % 2) * 0.05, 0.1, c, M.DiamondPlate, "Paint")
	end
	S(ctx, "TopRail", -ctx.hx, ctx.hx, ctx.Y - 0.3, ctx.Y, -ctx.hz, ctx.hz, P.SteelDark, M.Metal)
end

Builders.gate_16 = function(ctx)
	local c = ctx.color or P.Steel
	for _, s in { -1, 1 } do
		S(ctx, "GatePost", s * ctx.hx - s * 0.5, s * ctx.hx, 0, ctx.Y, -ctx.hz, ctx.hz, P.SteelDark, M.Metal)
	end
	local x0, x1 = -ctx.hx + 0.6, ctx.hx - 0.6
	S(ctx, "Frame_Top", x0, x1, ctx.Y - 0.6, ctx.Y - 0.3, -0.12, 0.12, c, M.Metal, "Paint")
	S(ctx, "Frame_Bottom", x0, x1, 0.3, 0.6, -0.12, 0.12, c, M.Metal, "Paint")
	for x = x0, x1, 0.8 do
		S(ctx, "Bar", x - 0.06, x + 0.06, 0.6, ctx.Y - 0.6, -0.06, 0.06, c, M.Metal, "Paint")
	end
	Kit.beam(ctx.model, "Brace", CFrame.identity, Vector3.new(x0, 0.6, 0), Vector3.new(0, ctx.Y - 0.6, 0), 0.2, c, M.Metal, "Paint")
	Kit.beam(ctx.model, "Brace", CFrame.identity, Vector3.new(x1, 0.6, 0), Vector3.new(0, ctx.Y - 0.6, 0), 0.2, c, M.Metal, "Paint")
	local sign = S(ctx, "Sign_NoParking", -1.2, 1.2, ctx.Y * 0.45, ctx.Y * 0.45 + 1.2, -0.2, -0.13, P.White)
	signText(sign, Enum.NormalId.Front, "KEEP CLEAR", P.TailLight)
end

Builders.driveway = function(ctx)
	S(ctx, "Asphalt", -ctx.hx, ctx.hx, 0, ctx.Y, -ctx.hz, ctx.hz, ctx.color or Color3.fromRGB(60, 60, 66), M.Asphalt, "Paint")
	for _, s in { -1, 1 } do
		S(ctx, "EdgeLine", s * (ctx.hx - 0.6) - 0.15, s * (ctx.hx - 0.6) + 0.15, ctx.Y, ctx.Y + 0.01, -ctx.hz, ctx.hz, P.White)
	end
	for z = -ctx.hz + 1, ctx.hz - 2, 3 do
		S(ctx, "CentreDash", -0.12, 0.12, ctx.Y, ctx.Y + 0.01, z, z + 1.5, P.Safety)
	end
end

Builders.sign_post = function(ctx)
	for _, s in { -1, 1 } do
		S(ctx, "SignPost", s * (ctx.hx - 0.6) - 0.2, s * (ctx.hx - 0.6) + 0.2, 0, ctx.Y - 0.5, -0.2, 0.2, P.SteelDark, M.Metal)
	end
	local board = S(ctx, "Board", -ctx.hx, ctx.hx, ctx.Y - 3.6, ctx.Y - 0.6, -ctx.hz, ctx.hz, ctx.color or Color3.fromRGB(40, 40, 60), M.Metal, "Paint")
	signText(board, Enum.NormalId.Front, "JUNKYARD FLIP\nGARAGE", P.Safety)
	S(ctx, "BoardTrim", -ctx.hx, ctx.hx, ctx.Y - 0.65, ctx.Y - 0.5, -ctx.hz, ctx.hz, P.Safety, M.Metal)
	for _, s in { -1, 1 } do
		local lamp = Kit.box(ctx.model, "SignLamp", Vector3.new(0.5, 0.3, 0.4), CFrame.new(s * ctx.hx * 0.5, ctx.Y - 0.25, -ctx.hz + 0.2), P.WorkLight, M.Neon, "Light")
		light(lamp, "Spot", P.WorkLight, 8, 1.5, Enum.NormalId.Bottom)
	end
end

------------------------------------------------------------------------------------ showroom
Builders.display_platform = function(ctx)
	S(ctx, "Platform", -ctx.hx + 0.15, ctx.hx - 0.15, 0, ctx.Y - 0.1, -ctx.hz + 0.15, ctx.hz - 0.15, ctx.color or Color3.fromRGB(230, 230, 235), M.Marble, "Paint")
	S(ctx, "Top", -ctx.hx + 0.3, ctx.hx - 0.3, ctx.Y - 0.1, ctx.Y, -ctx.hz + 0.3, ctx.hz - 0.3, Color3.fromRGB(245, 245, 248), M.Marble)
	for _, s in { -1, 1 } do
		S(ctx, "ChromeEdge", -ctx.hx, ctx.hx, 0, ctx.Y, s * ctx.hz - s * 0.15, s * ctx.hz, P.Chrome, M.Metal)
		S(ctx, "ChromeEdge", s * ctx.hx - s * 0.15, s * ctx.hx, 0, ctx.Y, -ctx.hz, ctx.hz, P.Chrome, M.Metal)
	end
	local led = S(ctx, "LedStrip", -ctx.hx + 0.2, ctx.hx - 0.2, 0.05, 0.2, -ctx.hz - 0.02, -ctx.hz + 0.02, Color3.fromRGB(120, 200, 255), M.Neon, "Light")
	light(led, "Point", Color3.fromRGB(120, 200, 255), 8, 1)
end

Builders.rope_barrier = function(ctx)
	local h = ctx.Y - 0.3
	for _, s in { -1, 1 } do
		local x = s * (ctx.hx - 0.3)
		Kit.cylinder(ctx.model, "PostBase", 0.15, 0.6, CFrame.new(x, 0.08, 0) * Kit.AXIS_Y, P.Chrome, M.Metal)
		Kit.cylinder(ctx.model, "Post", h - 0.2, 0.18, CFrame.new(x, h / 2, 0) * Kit.AXIS_Y, P.Chrome, M.Metal)
		Kit.ball(ctx.model, "PostTop", 0.35, CFrame.new(x, h, 0), P.Chrome, M.Metal)
	end
	local sag = Vector3.new(0, h - 0.9, 0)
	local rope = ctx.color or Color3.fromRGB(180, 30, 40)
	Kit.beam(ctx.model, "Rope", CFrame.identity, Vector3.new(-(ctx.hx - 0.3), h - 0.3, 0), sag, 0.14, rope, M.Fabric, "Paint", true):SetAttribute("Paintable", true)
	Kit.beam(ctx.model, "Rope", CFrame.identity, sag, Vector3.new(ctx.hx - 0.3, h - 0.3, 0), 0.14, rope, M.Fabric, "Paint", true):SetAttribute("Paintable", true)
end

------------------------------------------------------------------------------------ decor
Builders.poster = function(ctx)
	S(ctx, "Frame", -ctx.hx, ctx.hx, 0, ctx.Y, ctx.hz - 0.1, ctx.hz, P.Black)
	local paper = S(ctx, "Paper", -ctx.hx + 0.15, ctx.hx - 0.15, 0.15, ctx.Y - 0.15, ctx.hz - 0.14, ctx.hz - 0.1, ctx.color or Color3.fromRGB(230, 200, 120), M.SmoothPlastic, "Paint")
	S(ctx, "Stripe", -ctx.hx + 0.15, ctx.hx - 0.15, ctx.Y * 0.25, ctx.Y * 0.35, ctx.hz - 0.16, ctx.hz - 0.14, Kit.Brands.Vortex)
	S(ctx, "Stripe", -ctx.hx + 0.15, ctx.hx - 0.15, ctx.Y * 0.38, ctx.Y * 0.43, ctx.hz - 0.16, ctx.hz - 0.14, Kit.Brands["Bolt & Co"])
	signText(paper, Enum.NormalId.Front, "VORTEX\nRACING OIL", P.Black, Enum.Font.Bangers)
end

Builders.plant = function(ctx)
	local potH = ctx.Y * 0.3
	Kit.cylinder(ctx.model, "Pot", potH, math.min(ctx.X, ctx.Z) * 0.7, CFrame.new(0, potH / 2, 0) * Kit.AXIS_Y, ctx.color or Color3.fromRGB(190, 110, 70), M.SmoothPlastic, "Paint"):SetAttribute("Paintable", true)
	Kit.cylinder(ctx.model, "Soil", 0.05, math.min(ctx.X, ctx.Z) * 0.62, CFrame.new(0, potH + 0.02, 0) * Kit.AXIS_Y, P.Dirt)
	local rng = Random.new(5)
	for i = 0, 6 do
		local a = i / 7 * 2 * math.pi
		local tip = Vector3.new(math.cos(a) * ctx.hx * 0.8, ctx.Y * rng:NextNumber(0.75, 0.98), math.sin(a) * ctx.hz * 0.8)
		Kit.beam(ctx.model, "Leaf", CFrame.identity, Vector3.new(0, potH, 0), tip, 0.35, P.Grass:Lerp(P.Olive, rng:NextNumber(0, 0.5)), M.Grass)
	end
end

Builders.tool_chest = function(ctx)
	local c = ctx.color or P.ToolRed
	S(ctx, "Body", -ctx.hx + 0.1, ctx.hx - 0.1, 0.4, ctx.Y - 0.3, -ctx.hz + 0.1, ctx.hz - 0.1, c, M.Metal, "Paint")
	S(ctx, "Lid", -ctx.hx, ctx.hx, ctx.Y - 0.3, ctx.Y, -ctx.hz, ctx.hz, P.SteelDark, M.Metal)
	local drawers = 5
	for i = 0, drawers - 1 do
		local y = 0.5 + i * (ctx.Y - 0.9) / drawers
		S(ctx, "Drawer_Seam", -ctx.hx + 0.1, ctx.hx - 0.1, y, y + 0.04, -ctx.hz + 0.06, -ctx.hz + 0.1, P.Black)
		S(ctx, "Drawer_Handle", -ctx.hx + 0.4, ctx.hx - 0.4, y + 0.25, y + 0.33, -ctx.hz - 0.02, -ctx.hz + 0.1, P.Chrome, M.Metal)
	end
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			Kit.cylinder(ctx.model, "Caster", 0.2, 0.4, CFrame.new(sx * (ctx.hx - 0.4), 0.2, sz * (ctx.hz - 0.4)), P.Rubber, nil, "Rubber")
		end
	end
	Kit.cylinder(ctx.model, "PushBar", ctx.X - 0.4, 0.15, CFrame.new(0, ctx.Y - 0.6, ctx.hz + 0.0), P.Chrome, M.Metal)
end

Builders.radio = function(ctx)
	local c = ctx.color or P.Black
	Kit.roundBox(ctx.model, "Body", Vector3.new(ctx.X - 0.1, ctx.Y * 0.65, ctx.Z - 0.1), CFrame.new(0, ctx.Y * 0.33, 0), c, M.SmoothPlastic, "Paint", 0.15)
	for _, s in { -1, 1 } do
		Kit.cylinder(ctx.model, "Speaker", 0.06, ctx.Y * 0.45, CFrame.new(s * ctx.X * 0.25, ctx.Y * 0.33, -ctx.hz + 0.02) * Kit.AXIS_Z, P.SteelDark, M.Fabric)
	end
	S(ctx, "Dial", -0.15, 0.15, ctx.Y * 0.4, ctx.Y * 0.55, -ctx.hz - 0.01, -ctx.hz + 0.05, P.Indicator, M.Neon, "Light")
	Kit.beam(ctx.model, "Handle", CFrame.identity, Vector3.new(-ctx.hx * 0.6, ctx.Y * 0.66, 0), Vector3.new(ctx.hx * 0.6, ctx.Y * 0.66, 0), 0.12, P.Chrome, M.Metal)
	Kit.beam(ctx.model, "Antenna", CFrame.identity, Vector3.new(ctx.hx * 0.7, ctx.Y * 0.66, 0), Vector3.new(ctx.hx * 0.9, ctx.Y - 0.05, 0.1), 0.05, P.Chrome, M.Metal, nil, true)
end

Builders.sofa = function(ctx)
	local c = ctx.color or Color3.fromRGB(110, 70, 50)
	S(ctx, "Base", -ctx.hx + 0.1, ctx.hx - 0.1, 0.3, 1.1, -ctx.hz + 0.1, ctx.hz - 0.1, c:Lerp(P.Black, 0.2), M.Fabric, "Paint")
	local cushions = math.max(1, math.floor((ctx.X - 1.6) / 2.2))
	local inner = ctx.X - 1.6
	for i = 0, cushions - 1 do
		local x0 = -inner / 2 + i * inner / cushions
		Kit.roundBox(ctx.model, "SeatCushion", Vector3.new(inner / cushions - 0.1, 0.5, ctx.Z - 1.0), CFrame.new(x0 + inner / cushions / 2, 1.35, -0.35), c, M.Fabric, "Paint", 0.2)
	end
	S(ctx, "Back", -ctx.hx + 0.1, ctx.hx - 0.1, 1.1, ctx.Y, ctx.hz - 0.8, ctx.hz - 0.1, c, M.Fabric, "Paint")
	for _, s in { -1, 1 } do
		Kit.roundBox(ctx.model, "Arm", Vector3.new(0.75, 1.0, ctx.Z - 0.2), CFrame.new(s * (ctx.hx - 0.45), 1.6, 0), c, M.Fabric, "Paint", 0.3)
	end
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			S(ctx, "Foot", sx * (ctx.hx - 0.5) - 0.15, sx * (ctx.hx - 0.5) + 0.15, 0, 0.3, sz * (ctx.hz - 0.4) - 0.15, sz * (ctx.hz - 0.4) + 0.15, P.WoodDark, M.Wood)
		end
	end
	paintable(ctx.model)
	-- feet are wood: keep them unpaintable
	for _, foot in ctx.model:GetChildren() do
		if foot.Name == "Foot" then
			foot:SetAttribute("Paintable", nil)
			foot:SetAttribute("Role", nil)
		end
	end
end

Builders.vending = function(ctx)
	local c = ctx.color or Color3.fromRGB(200, 40, 60)
	S(ctx, "Cabinet", -ctx.hx + 0.05, ctx.hx - 0.05, 0, ctx.Y, -ctx.hz + 0.05, ctx.hz - 0.05, c, M.SmoothPlastic, "Paint")
	local glass = S(ctx, "Window", -ctx.hx + 0.3, ctx.hx * 0.3, 1.6, ctx.Y - 1.4, -ctx.hz - 0.01, -ctx.hz + 0.1, P.Glass, M.Glass, "Glass")
	glass.Transparency = 0.5
	local rng = Random.new(9)
	for row = 0, 3 do
		local y = 1.8 + row * (ctx.Y - 3.4) / 4
		for col = 0, 3 do
			local x = -ctx.hx + 0.55 + col * (ctx.hx * 1.3 - 0.4) / 4
			Kit.cylinder(ctx.model, "Can", 0.5, 0.35, CFrame.new(x, y + 0.25, -ctx.hz + 0.4) * Kit.AXIS_Y, BOX_COLORS[rng:NextInteger(1, #BOX_COLORS)], M.Metal)
		end
	end
	S(ctx, "CoinPanel", ctx.hx * 0.4, ctx.hx - 0.3, ctx.Y * 0.45, ctx.Y * 0.7, -ctx.hz - 0.02, -ctx.hz + 0.05, P.SteelDark, M.Metal)
	S(ctx, "Slot", -ctx.hx + 0.6, ctx.hx * 0.2, 0.5, 1.0, -ctx.hz - 0.02, -ctx.hz + 0.05, P.Black)
	local sign = S(ctx, "TopSign", -ctx.hx + 0.2, ctx.hx - 0.2, ctx.Y - 1.1, ctx.Y - 0.3, -ctx.hz - 0.03, -ctx.hz + 0.05, P.White, M.Neon, "Light")
	signText(sign, Enum.NormalId.Front, "COLD DRINKS", c)
	light(sign, "Point", P.White, 6, 0.6)
end

------------------------------------------------------------------------------------ factory

-- Mesh pieces arrive without lights or text: add them to Light-role meshes and SignFace meshes.
local SIGN_TEXT: { [string]: { string } } = {
	neon_sign = { "GARAGE", "Bangers" },
	sign_post = { "JUNKYARD FLIP\nGARAGE", "FredokaOne" },
	work_paint_booth = { "PAINT", "FredokaOne" },
	gate_16 = { "KEEP CLEAR", "FredokaOne" },
	poster = { "VORTEX\nRACING OIL", "Bangers" },
	vending = { "COLD DRINKS", "FredokaOne" },
}
local SPOT_LIGHTS = { lamp_floor = true, spotlight = true, sign_post = true }

decorateMesh = function(ctx: Ctx, id: string)
	for _, part in ctx.model:GetChildren() do
		if not part:IsA("BasePart") then
			continue
		end
		if part:GetAttribute("Role") == "Light" and not part:FindFirstChildWhichIsA("Light") then
			if SPOT_LIGHTS[id] then
				light(part, "Spot", P.WorkLight, 24, 2, Enum.NormalId.Front)
			elseif id == "tube_light" then
				light(part, "Surface", Color3.fromRGB(240, 240, 255), 16, 1.5, Enum.NormalId.Bottom)
			elseif part.Size.Magnitude > 1.5 then
				light(part, "Point", part.Color, 8, 0.8)
			end
		end
		local text = SIGN_TEXT[id]
		if text and string.find(part.Name, "SignFace") then
			local color = if id == "neon_sign" then Color3.fromRGB(255, 60, 160) elseif id == "gate_16" then P.TailLight else P.Safety
			if id == "poster" then
				color = P.Black
			end
			signText(part, Enum.NormalId.Front, text[1], color, (Enum.Font :: any)[text[2]])
		end
	end
end

local function fallbackBox(ctx: Ctx)
	S(ctx, "Block", -ctx.hx, ctx.hx, 0, ctx.Y, -ctx.hz, ctx.hz, ctx.color or P.Concrete, M.SmoothPlastic, "Paint")
end

function PieceBuilders.build(def: PieceDef): Model
	local size = def.Size
	local model, root = Kit.newModel(`Piece_{def.Id}`, "Root", size, CFrame.new(0, size.Y / 2, 0))
	local ctx: Ctx = { model = model, size = size, X = size.X, Y = size.Y, Z = size.Z, hx = size.X / 2, hz = size.Z / 2 }

	local lo, hi = MeshCache.bounds(def.Id)
	local mesh = nil
	if lo and hi and MeshCache.has(def.Id) then
		local native = hi - lo
		local scale = Vector3.new(size.X / math.max(native.X, 0.01), size.Y / math.max(native.Y, 0.01), size.Z / math.max(native.Z, 0.01))
		mesh = MeshCache.build(def.Id, "MeshRoot", scale)
	end
	if mesh then
		-- the Blender pivot is the floor centre, same as ours
		for _, child in mesh:GetChildren() do
			if child:IsA("BasePart") and child.Name ~= "MeshRoot" then
				if child:GetAttribute("Role") == "Paint" then
					child:SetAttribute("Paintable", true)
				end
				child.Parent = model
			end
		end
		mesh:Destroy()
		decorateMesh(ctx, def.Id)
	else
		local builder = Builders[def.Id] or fallbackBox
		builder(ctx)
	end
	model.PrimaryPart = root
	model.WorldPivot = root.CFrame
	model:SetAttribute("PieceId", def.Id)
	return model
end

function PieceBuilders.get(id: string): (def: PieceDef) -> Model
	return function(def: PieceDef): Model
		return PieceBuilders.build({ Id = def.Id or id, Size = def.Size })
	end
end

PieceBuilders.Ids = {}
for id in Builders do
	table.insert(PieceBuilders.Ids, id)
end
table.sort(PieceBuilders.Ids)

-- Default sizes (mirror of Config/Build on the build-mode branch) so the gallery works without it.
PieceBuilders.DefaultSizes = {
	wall_4 = Vector3.new(4, 10, 1), wall_8 = Vector3.new(8, 10, 1), wall_16 = Vector3.new(16, 10, 1),
	wall_door = Vector3.new(8, 10, 1), wall_window = Vector3.new(8, 10, 1), door_roller = Vector3.new(16, 10, 1),
	pillar = Vector3.new(1, 10, 1), wall_brick_8 = Vector3.new(8, 10, 1), wall_glass_8 = Vector3.new(8, 10, 1),
	floor_concrete = Vector3.new(8, 0.2, 8), floor_epoxy = Vector3.new(8, 0.2, 8),
	lift_2post = Vector3.new(12, 9, 18), work_repair_bench = Vector3.new(8, 4, 3), work_paint_booth = Vector3.new(14, 10, 22),
	workbench = Vector3.new(8, 4, 3), compressor = Vector3.new(3, 4, 3), tyre_machine = Vector3.new(4, 5, 4),
	shelf = Vector3.new(8, 8, 2), rack = Vector3.new(12, 10, 3), container = Vector3.new(20, 9, 8),
	lamp_floor = Vector3.new(2, 8, 2), tube_light = Vector3.new(6, 1, 1), neon_sign = Vector3.new(8, 3, 0.5),
	spotlight = Vector3.new(2, 3, 2), fence_8 = Vector3.new(8, 5, 0.5), gate_16 = Vector3.new(16, 5, 0.5),
	driveway = Vector3.new(16, 0.2, 16), sign_post = Vector3.new(6, 8, 1), display_platform = Vector3.new(16, 1, 20),
	rope_barrier = Vector3.new(8, 3, 0.5), poster = Vector3.new(4, 5, 0.5), plant = Vector3.new(2, 4, 2),
	tool_chest = Vector3.new(4, 4, 2), radio = Vector3.new(2, 2, 1), sofa = Vector3.new(8, 3, 3),
	vending = Vector3.new(4, 7, 3),
}

return PieceBuilders
