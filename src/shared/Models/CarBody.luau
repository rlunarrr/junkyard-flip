--!strict
--[[
  Models/CarBody
  Purpose:  One parametric body-shell builder for every four-wheeled vehicle (hatchback, pickup,
            tow-truck cabs). Builds the shell, glass, lights, bumpers, doors, hood and a simple
            interior around the chassis origin, plus the Chassis root with wheel, seat and socket
            attachments from Models/VehicleLayouts. Parts (engine, wheels, ...) are NOT included;
            Models/Assembler fits them onto the socket attachments.
  Doc:      Development guideline, section 1 (Modelling rules), 4.2 (sockets), 8.2/8.3 (vehicles)
  Uses:     Models/Kit, Models/VehicleLayouts
  Used by:  Models/VehicleModels
  Notes:    Wheel arches are made by leaving gaps in the side panels, so no unions are needed.
            Named pieces other code can find: Chassis (root), Hood, Door_L, Door_R, Tailgate,
            Interior (model), Glass_*. Doors and hood are separate so wrecks can lose them and
            a future "doors" socket can swap them.
]]

local Kit = require(script.Parent.Kit)
local VehicleLayouts = require(script.Parent.VehicleLayouts)

export type Spec = {
	LayoutId: string,
	HalfWidth: number, -- outer body half-width
	CoreHalf: number, -- inner body half-width (clear of the wheels' inner faces)
	CabHalf: number, -- greenhouse half-width
	NoseZ: number,
	TailZ: number,
	FrontAxleZ: number,
	RearAxleZ: number,
	ArchHalf: number, -- half-length of each wheel-arch gap
	SillY: number,
	ArchTopY: number,
	BeltY: number,
	BayFloorY: number,
	CabinFloorY: number,
	FirewallZ: number,
	WindshieldBottomZ: number,
	WindshieldTopZ: number,
	RoofY: number,
	RoofEndZ: number,
	DoorFromZ: number,
	DoorToZ: number,
	Rear: string, -- "Hatch" | "Bed" | "Frame" (tow trucks: bare frame behind the cab)
	RearGlassBottomZ: number?, -- Hatch
	RearFloorY: number?, -- Hatch
	CabBackZ: number?, -- Bed / Frame
	BedFloorY: number?, -- Bed
	BumperColor: Color3,
	BumperMaterial: Enum.Material,
}

export type Options = {
	Color: Color3?,
	HoodOpen: boolean?,
	Interior: boolean?, -- default true
}

local P = Kit.Palette
local R = 0.25 -- shoulder edge radius
local THIN = 0.35 -- bed wall thickness

local Specs: { [string]: Spec } = {}

Specs.car_hatch = {
	LayoutId = "car_hatch",
	HalfWidth = 3.5,
	CoreHalf = 2.3,
	CabHalf = 2.95,
	NoseZ = -7.2,
	TailZ = 7.2,
	FrontAxleZ = -4.8,
	RearAxleZ = 4.8,
	ArchHalf = 1.8,
	SillY = -0.5,
	ArchTopY = 1.7,
	BeltY = 2.3,
	BayFloorY = 0.1,
	CabinFloorY = -0.1,
	FirewallZ = -2.9,
	WindshieldBottomZ = -2.8,
	WindshieldTopZ = -0.9,
	RoofY = 4.4,
	RoofEndZ = 4.9,
	DoorFromZ = -3.0,
	DoorToZ = 1.2,
	Rear = "Hatch",
	RearGlassBottomZ = 6.7,
	RearFloorY = 0.6,
	BumperColor = P.SteelDark,
	BumperMaterial = Enum.Material.SmoothPlastic,
}

Specs.car_pickup = {
	LayoutId = "car_pickup",
	HalfWidth = 3.8,
	CoreHalf = 2.35,
	CabHalf = 3.2,
	NoseZ = -9.0,
	TailZ = 9.0,
	FrontAxleZ = -5.8,
	RearAxleZ = 5.8,
	ArchHalf = 2.05,
	SillY = -0.25,
	ArchTopY = 2.05,
	BeltY = 3.0,
	BayFloorY = 0.5,
	CabinFloorY = 0.2,
	FirewallZ = -3.1,
	WindshieldBottomZ = -3.0,
	WindshieldTopZ = -1.2,
	RoofY = 5.4,
	RoofEndZ = 2.1,
	DoorFromZ = -3.0,
	DoorToZ = 1.6,
	Rear = "Bed",
	CabBackZ = 2.1,
	BedFloorY = 1.25,
	BumperColor = P.Chrome,
	BumperMaterial = Enum.Material.Metal,
}

Specs.tow_rusty = table.clone(Specs.car_pickup)
Specs.tow_rusty.LayoutId = "tow_rusty"
Specs.tow_rusty.BumperColor = P.SteelDark
Specs.tow_rusty.BumperMaterial = Enum.Material.DiamondPlate

Specs.tow_flatbed = {
	LayoutId = "tow_flatbed",
	HalfWidth = 4.0,
	CoreHalf = 2.45,
	CabHalf = 3.4,
	NoseZ = -12.0,
	TailZ = 12.0,
	FrontAxleZ = -7.0,
	RearAxleZ = 7.0,
	ArchHalf = 2.2,
	SillY = -0.4,
	ArchTopY = 2.2,
	BeltY = 3.4,
	BayFloorY = 0.6,
	CabinFloorY = 0.4,
	FirewallZ = -6.2,
	WindshieldBottomZ = -6.0,
	WindshieldTopZ = -4.4,
	RoofY = 6.4,
	RoofEndZ = -0.6,
	DoorFromZ = -4.8,
	DoorToZ = -1.2,
	Rear = "Frame",
	CabBackZ = -0.6,
	BumperColor = P.SafetyBlack,
	BumperMaterial = Enum.Material.DiamondPlate,
}

Specs.tow_wrecker = table.clone(Specs.tow_flatbed)
Specs.tow_wrecker.LayoutId = "tow_wrecker"
Specs.tow_wrecker.NoseZ = -11.0
Specs.tow_wrecker.TailZ = 10.5
Specs.tow_wrecker.FrontAxleZ = -6.0
Specs.tow_wrecker.RearAxleZ = 6.0
Specs.tow_wrecker.FirewallZ = -5.2
Specs.tow_wrecker.WindshieldBottomZ = -5.0
Specs.tow_wrecker.WindshieldTopZ = -3.4
Specs.tow_wrecker.RoofEndZ = 0.4
Specs.tow_wrecker.CabBackZ = 0.4
Specs.tow_wrecker.DoorFromZ = -3.8
Specs.tow_wrecker.DoorToZ = -0.2

local CarBody = {}
CarBody.Specs = Specs

-- The contract attachments on the Chassis root: wheels, seats, sockets, corner sockets, hitch.
function CarBody.addAttachments(chassis: BasePart, layout: VehicleLayouts.Layout)
	for name, cf in layout.Wheels do
		Kit.attachment(chassis, name, cf)
	end
	for name, cf in layout.Seats do
		Kit.attachment(chassis, name, cf)
	end
	for socket, cf in layout.Sockets do
		Kit.attachment(chassis, `Socket_{socket}`, cf)
	end
	for socket, cornersMap in layout.CornerSockets do
		for corner, cf in cornersMap do
			Kit.attachment(chassis, `Socket_{socket}_{corner}`, cf)
		end
	end
	if layout.Hitch then
		Kit.attachment(chassis, "Hitch", layout.Hitch)
	end
end

-- Opens a mesh-built hood: rotates every part named *Hood* about the firewall hinge.
function CarBody.openMeshHood(model: Model, spec: Spec, angle: number?)
	local hinge = CFrame.new(0, spec.BeltY, spec.FirewallZ)
	local turn = hinge * CFrame.Angles(angle or math.rad(72), 0, 0) * hinge:Inverse()
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") and string.find(part.Name, "Hood") then
			part.CFrame = turn * part.CFrame
		end
	end
end

function CarBody.build(spec: Spec, options: Options?): Model
	local opts: Options = options or {}
	local layout = VehicleLayouts[spec.LayoutId]
	assert(layout, `No layout for {spec.LayoutId}`)
	local paint = opts.Color or Kit.VehicleColors[spec.LayoutId] or P.FadedBlue

	local O = CFrame.identity
	local W, C, CH = spec.HalfWidth, spec.CoreHalf, spec.CabHalf
	local nose, tail = spec.NoseZ, spec.TailZ
	local fa, ra, ah = spec.FrontAxleZ, spec.RearAxleZ, spec.ArchHalf
	local sill, archTop, belt = spec.SillY, spec.ArchTopY, spec.BeltY
	local fw, wb, wt, roof = spec.FirewallZ, spec.WindshieldBottomZ, spec.WindshieldTopZ, spec.RoofY
	local cabBack = spec.CabBackZ or ra - ah
	local bodyEnd = if spec.Rear == "Frame" then cabBack else tail

	local model, chassis = Kit.newModel(
		`Vehicle_{spec.LayoutId}`,
		"Chassis",
		Vector3.new(2 * C, 0.4, math.max(layout.Wheelbase - 1, 1))
	)
	local shell = Instance.new("Model")
	shell.Name = "Shell"
	shell.Parent = model

	local function S(name: string, x0: number, x1: number, y0: number, y1: number, z0: number, z1: number, color: Color3, material: Enum.Material?, role: string?): Part
		return Kit.span(shell, name, O, x0, x1, y0, y1, z0, z1, color, material, role)
	end
	local function bodyPanel(name: string, x0: number, x1: number, y0: number, y1: number, z0: number, z1: number): Part?
		if math.abs(z1 - z0) < 0.05 or math.abs(y1 - y0) < 0.05 then
			return nil
		end
		return S(name, x0, x1, y0, y1, z0, z1, paint, nil, "Paint")
	end

	------------------------------------------------------------------ floors and inner structure
	S("Floor_EngineBay", -C, C, sill, spec.BayFloorY, nose + 0.6, fw, P.Underbody, Enum.Material.Metal, "Metal")
	S("Firewall", -C, C, spec.BayFloorY, belt, fw, fw + 0.2, P.Underbody, Enum.Material.Metal, "Metal")
	S("Floor_Cabin", -C, C, sill, spec.CabinFloorY, fw, cabBack, P.Underbody, Enum.Material.Metal, "Metal")
	for _, s in { -1, 1 } do
		S("InnerWall_EngineBay", s * (C - 0.2), s * C, spec.BayFloorY, belt, nose + 0.6, fw, P.Underbody, Enum.Material.Metal, "Metal")
	end
	bodyPanel("NosePanel", -C, C, sill, belt - R, nose, nose + 0.6)

	if spec.Rear == "Hatch" then
		local rearFloor = spec.RearFloorY or 0.5
		local glassBottom = spec.RearGlassBottomZ or tail - 0.5
		S("Floor_Trunk", -C, C, sill, rearFloor, cabBack, tail - 0.6, P.Underbody, Enum.Material.Metal, "Metal")
		for _, s in { -1, 1 } do
			S("InnerWall_Trunk", s * (C - 0.2), s * C, rearFloor, belt, cabBack, tail - 0.6, P.Underbody, Enum.Material.Metal, "Metal")
		end
		bodyPanel("TailPanel", -C, C, sill, belt - R, tail - 0.6, tail)
		bodyPanel("TrunkLid", -C, C, belt - 0.3, belt, glassBottom, tail)
	elseif spec.Rear == "Bed" then
		local bedFloor = spec.BedFloorY or 1
		S("Floor_UnderBed", -C, C, sill, bedFloor - 0.2, cabBack, tail, P.Underbody, Enum.Material.Metal, "Metal")
		S("BedFloor", -(W - THIN), W - THIN, bedFloor - 0.2, bedFloor, cabBack, tail - THIN, P.SteelDark, Enum.Material.DiamondPlate, "Metal")
		for _, s in { -1, 1 } do
			bodyPanel("BedWheelTub", s * C, s * (W - THIN), bedFloor, archTop + 0.35, ra - ah, ra + ah)
		end
		local tailgate = bodyPanel("Tailgate", -(W - THIN), W - THIN, bedFloor - 0.2, belt - 0.1, tail - THIN, tail)
		if tailgate then
			S("Tailgate_Handle", -0.5, 0.5, belt - 0.55, belt - 0.4, tail, tail + 0.05, P.Chrome, Enum.Material.Metal)
		end
	else -- "Frame": tow trucks have a bare ladder frame behind the cab; VehicleModels adds the rest
		for _, s in { -1, 1 } do
			S("FrameRail", s * 1.3, s * 2.0, sill, sill + 0.9, cabBack, tail, P.SafetyBlack, Enum.Material.Metal, "Metal")
			-- rear mudguards over the rear wheels
			local wheelOuter = layout.Track / 2 + layout.WheelWidth / 2 + 0.15
			local wheelInner = layout.Track / 2 - layout.WheelWidth / 2 - 0.1
			S("Mudguard", s * wheelInner, s * wheelOuter, archTop - 0.1, archTop + 0.1, ra - ah, ra + ah, P.SafetyBlack, Enum.Material.DiamondPlate)
			S("Mudguard_Flap", s * wheelInner, s * wheelOuter, sill - 0.3, archTop - 0.1, ra + ah - 0.1, ra + ah, P.Rubber, nil, "Rubber")
		end
		for z = cabBack + 1, tail - 0.5, 3 do
			S("FrameCrossmember", -1.3, 1.3, sill + 0.2, sill + 0.7, z, z + 0.4, P.SafetyBlack, Enum.Material.Metal, "Metal")
		end
		S("FrameRearBar", -(W - 0.4), W - 0.4, sill, sill + 0.8, tail - 0.4, tail, P.SafetyBlack, Enum.Material.DiamondPlate, "Metal")
		S("CabBackWall_Lower", -C, C, spec.CabinFloorY, belt, cabBack - 0.25, cabBack, paint, nil, "Paint")
	end

	------------------------------------------------------------------ outer side panels
	local doorFrom, doorTo = spec.DoorFromZ, spec.DoorToZ
	for _, s in { -1, 1 } do
		local side = if s < 0 then "L" else "R"
		local inner, outer = s * C, s * W
		local top = belt - R
		bodyPanel(`Side_FrontEnd_{side}`, inner, outer, sill, top, nose, fa - ah)
		bodyPanel(`Side_FrontArch_{side}`, inner, outer, archTop, top, fa - ah, fa + ah)
		bodyPanel(`Side_PreDoor_{side}`, inner, outer, sill, top, fa + ah, doorFrom)

		local door = bodyPanel(`Door_{side}`, inner, outer, sill + 0.1, top, doorFrom, doorTo)
		if door then
			door:SetAttribute("BodyPanel", "Door")
			-- seams, handle and mirror make it read as a door from far away
			for _, z in { doorFrom, doorTo } do
				S("Door_Seam", s * (W - 0.02), s * (W + 0.03), sill + 0.15, top, z - 0.04, z + 0.04, P.Black)
			end
			S("Door_Handle", s * W, s * (W + 0.1), top - 0.45, top - 0.3, doorTo - 0.8, doorTo - 0.3, P.Chrome, Enum.Material.Metal, "Metal")
			S("Mirror", s * (W - 0.1), s * (W + 0.45), belt + 0.15, belt + 0.65, doorFrom + 0.25, doorFrom + 0.6, P.Black)
		end

		local rearMid = math.min(ra - ah, bodyEnd)
		if spec.Rear == "Bed" then
			bodyPanel(`Side_PostDoor_{side}`, inner, outer, sill, top, doorTo, cabBack)
			local thinInner = s * (W - THIN)
			bodyPanel(`Side_BedFront_{side}`, thinInner, outer, sill, top, cabBack, ra - ah)
			bodyPanel(`Side_RearArch_{side}`, thinInner, outer, archTop, top, ra - ah, ra + ah)
			bodyPanel(`Side_RearEnd_{side}`, thinInner, outer, sill, top, ra + ah, tail)
			S("TailLight", s * (W - 0.05), s * (W + 0.02), belt - 1.4, belt - 0.45, tail - 0.3, tail + 0.03, P.TailLight, Enum.Material.Neon, "Light")
		elseif spec.Rear == "Hatch" then
			bodyPanel(`Side_PostDoor_{side}`, inner, outer, sill, top, doorTo, rearMid)
			bodyPanel(`Side_RearArch_{side}`, inner, outer, archTop, top, ra - ah, ra + ah)
			bodyPanel(`Side_RearEnd_{side}`, inner, outer, sill, top, ra + ah, tail)
			S("TailLight", s * (W - 1.1), s * (W - 0.25), belt - 1.0, belt - 0.4, tail, tail + 0.06, P.TailLight, Enum.Material.Neon, "Light")
		else
			bodyPanel(`Side_PostDoor_{side}`, inner, outer, sill, top, doorTo, cabBack)
			S("TailLight", s * (W - 1.2), s * (W - 0.5), sill + 0.15, sill + 0.65, tail, tail + 0.06, P.TailLight, Enum.Material.Neon, "Light")
		end

		-- shoulder: flat strip plus a round edge along the whole side (section 1: bevel hard edges)
		local stripInnerBack = if spec.Rear == "Bed" then W - THIN else C
		S(`Shoulder_{side}`, s * C, s * (W - R), belt - R, belt, nose, math.min(cabBack, bodyEnd), paint, nil, "Paint")
		Kit.cylinder(shell, `ShoulderEdge_{side}`, math.min(cabBack, bodyEnd) - nose, 2 * R, O * CFrame.new(s * (W - R), belt - R, (nose + math.min(cabBack, bodyEnd)) / 2) * Kit.AXIS_Z, paint, nil, "Paint")
		if spec.Rear ~= "Frame" and cabBack < tail then
			S(`ShoulderRear_{side}`, s * stripInnerBack, s * (W - R), belt - R, belt, cabBack, tail, paint, nil, "Paint")
			Kit.cylinder(shell, `ShoulderEdgeRear_{side}`, tail - cabBack, 2 * R, O * CFrame.new(s * (W - R), belt - R, (cabBack + tail) / 2) * Kit.AXIS_Z, paint, nil, "Paint")
		end

		-- dark arch trims so the wheel arches read from far away
		S("ArchTrim", s * (W - 0.05), s * (W + 0.12), archTop - 0.1, archTop + 0.2, fa - ah, fa + ah, P.Rubber, nil, "Rubber")
		if spec.Rear ~= "Frame" then
			S("ArchTrim", s * (W - 0.05), s * (W + 0.12), archTop - 0.1, archTop + 0.2, ra - ah, ra + ah, P.Rubber, nil, "Rubber")
		end
		-- sill strip between the arches
		S("SideSkirt", s * (W - 0.05), s * (W + 0.08), sill, sill + 0.3, fa + ah, math.min(ra - ah, bodyEnd), P.SteelDark)
	end

	------------------------------------------------------------------ front and rear details
	S("Grille", -(C - 0.35), C - 0.35, belt - 1.35, belt - 0.45, nose - 0.06, nose, P.Black)
	for i = 0, 2 do
		local y = belt - 1.2 + i * 0.3
		S("Grille_Slat", -(C - 0.45), C - 0.45, y, y + 0.08, nose - 0.1, nose - 0.05, P.Chrome, Enum.Material.Metal, "Metal")
	end
	for _, s in { -1, 1 } do
		local x = s * (W - 0.85)
		Kit.cylinder(shell, "HeadLight_Bezel", 0.1, 1.2, O * CFrame.new(x, belt - 0.75, nose - 0.03) * Kit.AXIS_Z, P.Chrome, Enum.Material.Metal, "Metal")
		Kit.cylinder(shell, "HeadLight", 0.12, 0.95, O * CFrame.new(x, belt - 0.75, nose - 0.08) * Kit.AXIS_Z, P.HeadLight, Enum.Material.Neon, "Light")
		S("Indicator", x - 0.3, x + 0.3, belt - 1.55, belt - 1.35, nose - 0.08, nose, P.Indicator, Enum.Material.Neon, "Light")
	end
	Kit.roundBox(shell, "Bumper_Front", Vector3.new(2 * W - 0.1, 0.85, 0.7), O * CFrame.new(0, sill + 0.35, nose - 0.25), spec.BumperColor, spec.BumperMaterial, "Metal")
	Kit.roundBox(shell, "Bumper_Rear", Vector3.new(2 * W - 0.1, 0.85, 0.7), O * CFrame.new(0, sill + 0.35, tail + 0.25), spec.BumperColor, spec.BumperMaterial, "Metal")
	S("NumberPlate_Rear", -0.8, 0.8, sill + 0.15, sill + 0.6, tail + 0.6, tail + 0.65, P.White)
	S("NumberPlate_Front", -0.8, 0.8, sill + 0.15, sill + 0.6, nose - 0.65, nose - 0.6, P.White)

	------------------------------------------------------------------ hood (hinged at the firewall)
	local hoodLength = fw - (nose + 0.05)
	local hoodAngle = if opts.HoodOpen then math.rad(72) else 0
	local hinge = O * CFrame.new(0, belt, fw) * CFrame.Angles(hoodAngle, 0, 0)
	local hood = Kit.box(shell, "Hood", Vector3.new(2 * (W - 0.3), 0.25, hoodLength), hinge * CFrame.new(0, 0.125, -hoodLength / 2), paint, nil, "Paint")
	hood:SetAttribute("BodyPanel", "Hood")
	Kit.box(shell, "Hood_Crease", Vector3.new(0.5, 0.1, hoodLength - 0.6), hinge * CFrame.new(0, 0.29, -hoodLength / 2), paint, nil, "Paint")
	if opts.HoodOpen then
		-- prop rod so the open hood looks held up
		Kit.beam(shell, "Hood_PropRod", O, Vector3.new(C - 0.3, belt, nose + 1), (hinge * CFrame.new(C - 0.3, 0, -hoodLength + 0.6)).Position, 0.08, P.Steel, Enum.Material.Metal, nil, true)
	end

	------------------------------------------------------------------ greenhouse
	local glassRear = if spec.Rear == "Hatch" then spec.RoofEndZ else cabBack - 0.25
	local function glass(name: string, part: BasePart)
		part.Name = name
		part.Transparency = 0.45
		part.Material = Enum.Material.Glass
		part.CastShadow = false
	end
	local shieldMid = Vector3.new(0, (belt + roof) / 2, (wb + wt) / 2)
	local shieldDir = Vector3.new(0, roof - belt, wt - wb)
	local shield = Kit.box(shell, "Glass_Windshield", Vector3.new(2 * (CH - 0.15), 0.12, shieldDir.Magnitude), O * CFrame.lookAt(shieldMid, shieldMid + shieldDir), P.Glass, nil, "Glass")
	glass("Glass_Windshield", shield)
	for _, s in { -1, 1 } do
		local x = s * (CH - 0.15)
		Kit.beam(shell, "Pillar_A", O, Vector3.new(x, belt, wb), Vector3.new(x, roof + 0.05, wt), 0.32, paint, nil, "Paint")
		local sideX = s * (CH - 0.08)
		glass("Glass_Side", Kit.span(shell, "Glass_Side", O, sideX - 0.05, sideX + 0.05, belt, roof, wt, glassRear, P.Glass, nil, "Glass"))
		glass("Glass_SideFront", Kit.wedge(shell, "Glass_SideFront", Vector3.new(0.1, roof - belt, wt - wb), O * CFrame.new(sideX, (belt + roof) / 2, (wb + wt) / 2), P.Glass, nil, "Glass"))
		-- B pillar at the back edge of the door
		S("Pillar_B", x - 0.14, x + 0.14, belt, roof, doorTo - 0.2, doorTo + 0.15, paint, nil, "Paint")
	end

	if spec.Rear == "Hatch" then
		local glassBottom = spec.RearGlassBottomZ or tail - 0.5
		local rearMid = Vector3.new(0, (belt + roof) / 2, (spec.RoofEndZ + glassBottom) / 2)
		local rearDir = Vector3.new(0, roof - belt, spec.RoofEndZ - glassBottom)
		glass("Glass_Rear", Kit.box(shell, "Glass_Rear", Vector3.new(2 * (CH - 0.15), 0.12, rearDir.Magnitude), O * CFrame.lookAt(rearMid, rearMid + rearDir), P.Glass, nil, "Glass"))
		for _, s in { -1, 1 } do
			local x = s * (CH - 0.15)
			Kit.beam(shell, "Pillar_C", O, Vector3.new(x, belt, glassBottom), Vector3.new(x, roof + 0.05, spec.RoofEndZ), 0.38, paint, nil, "Paint")
			local sideX = s * (CH - 0.08)
			glass(
				"Glass_SideRear",
				Kit.wedge(shell, "Glass_SideRear", Vector3.new(0.1, roof - belt, glassBottom - spec.RoofEndZ), O * CFrame.new(sideX, (belt + roof) / 2, (spec.RoofEndZ + glassBottom) / 2) * CFrame.Angles(0, math.pi, 0), P.Glass, nil, "Glass")
			)
		end
		-- rear wiper and spoiler lip: small details that sell the hatchback silhouette
		S("Spoiler", -(CH - 0.2), CH - 0.2, roof - 0.05, roof + 0.25, spec.RoofEndZ, spec.RoofEndZ + 0.6, paint, nil, "Paint")
	else
		S("CabBackWall", -CH, CH, belt, roof, cabBack - 0.25, cabBack, paint, nil, "Paint")
		glass("Glass_Back", Kit.span(shell, "Glass_Back", O, -(CH - 0.6), CH - 0.6, belt + 0.35, roof - 0.35, cabBack, cabBack + 0.05, P.Glass, nil, "Glass"))
		if spec.Rear == "Bed" then
			S("CabBackWall_Lower", -C, C, spec.CabinFloorY, belt, cabBack - 0.25, cabBack, paint, nil, "Paint")
		end
	end

	local roofEnd = if spec.Rear == "Hatch" then spec.RoofEndZ else cabBack
	local roofFront = wt - 0.15
	S("Roof", -(CH - 0.17), CH - 0.17, roof, roof + 0.35, roofFront, roofEnd + 0.1, paint, nil, "Paint")
	for _, s in { -1, 1 } do
		Kit.cylinder(shell, "Roof_Edge", roofEnd + 0.1 - roofFront, 0.35, O * CFrame.new(s * (CH - 0.17), roof + 0.175, (roofFront + roofEnd + 0.1) / 2) * Kit.AXIS_Z, paint, nil, "Paint")
	end

	------------------------------------------------------------------ interior
	if opts.Interior ~= false then
		local interior = Instance.new("Model")
		interior.Name = "Interior"
		interior.Parent = model
		Kit.span(interior, "Dashboard", O, -C, C, belt - 0.9, belt, fw + 0.2, wb + 1.0, P.Interior)
		for seatName, seatCF in layout.Seats do
			local base = O * seatCF
			Kit.roundBox(interior, `{seatName}_Cushion`, Vector3.new(1.6, 0.45, 1.6), base * CFrame.new(0, -0.1, 0), P.Fabric, Enum.Material.Fabric)
			Kit.roundBox(interior, `{seatName}_Back`, Vector3.new(1.6, 2.0, 0.4), base * CFrame.new(0, 0.95, 0.75) * CFrame.Angles(math.rad(-10), 0, 0), P.Fabric, Enum.Material.Fabric)
			Kit.box(interior, `{seatName}_Headrest`, Vector3.new(1.0, 0.55, 0.35), base * CFrame.new(0, 2.25, 0.95), P.Fabric, Enum.Material.Fabric)
			if seatName == "Seat_Driver" then
				local wheelCF = base * CFrame.new(0, 1.55, -1.55) * CFrame.Angles(math.rad(-28), 0, 0)
				Kit.ring(interior, "SteeringWheel", wheelCF * Kit.AXIS_Z, 1.15, 0.14, 0.14, 10, P.Black)
				Kit.cylinder(interior, "SteeringWheel_Hub", 0.15, 0.35, wheelCF * Kit.AXIS_Z, P.SteelDark)
				Kit.beam(interior, "SteeringColumn", O, wheelCF.Position, (base * CFrame.new(0, 1.2, -2.6)).Position, 0.18, P.Black, nil, nil, true)
			end
		end
		if spec.Rear == "Hatch" then
			local benchZ = spec.DoorToZ + 0.9
			Kit.roundBox(interior, "RearBench_Cushion", Vector3.new(2 * C - 0.4, 0.45, 1.3), O * CFrame.new(0, spec.CabinFloorY + 0.45, benchZ), P.Fabric, Enum.Material.Fabric)
			Kit.roundBox(interior, "RearBench_Back", Vector3.new(2 * C - 0.4, 1.8, 0.35), O * CFrame.new(0, spec.CabinFloorY + 1.5, benchZ + 0.75) * CFrame.Angles(math.rad(-12), 0, 0), P.Fabric, Enum.Material.Fabric)
		end
	end

	CarBody.addAttachments(chassis, layout)

	model:SetAttribute("VehicleModel", spec.LayoutId)
	return model
end

return CarBody
