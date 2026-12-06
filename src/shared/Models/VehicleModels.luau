--!strict
--[[
  Models/VehicleModels
  Purpose:  Builds the bare vehicle models (no swappable parts): hatchback, pickup, e-bike root,
            and the three tow trucks (Rusty pickup, Flatbed, Heavy wrecker) with their tow gear.
            Also wreck versions of the car bodies for the scrapyard.
  Doc:      Development guideline, section 5.4 (Tow trucks), 8.1-8.3 (vehicles), 9.1 (wreck bodies)
  Uses:     Models/Kit, Models/CarBody, Models/VehicleLayouts
  Used by:  Models/Assembler, Models/PropModels (wrecks), Server/Dev/ModelGallery
  Notes:    Model ids: car_hatch, car_pickup, bike_ebike, tow_rusty, tow_flatbed, tow_wrecker.
            Returned models are centred on the chassis origin (see VehicleLayouts).
]]

local Kit = require(script.Parent.Kit)
local CarBody = require(script.Parent.CarBody)
local VehicleLayouts = require(script.Parent.VehicleLayouts)
local MeshCache = require(script.Parent.MeshCache)

local P = Kit.Palette

export type Options = {
	Color: Color3?,
	HoodOpen: boolean?,
	Interior: boolean?,
}

local VehicleModels = {}

VehicleModels.Ids = { "car_hatch", "car_pickup", "bike_ebike", "tow_rusty", "tow_flatbed", "tow_wrecker" }

local function lightBar(parent: Instance, spec: CarBody.Spec, width: number)
	local z = (spec.WindshieldTopZ + (spec.CabBackZ or spec.RoofEndZ)) / 2
	local y = spec.RoofY + 0.35
	Kit.span(parent, "LightBar_Base", CFrame.identity, -width / 2, width / 2, y, y + 0.15, z - 0.35, z + 0.35, P.SafetyBlack)
	local segments = math.max(2, math.floor(width / 0.8))
	for i = 0, segments - 1 do
		local x0 = -width / 2 + 0.1 + i * (width - 0.2) / segments
		local x1 = x0 + (width - 0.2) / segments - 0.08
		local lamp = Kit.span(parent, "LightBar_Lamp", CFrame.identity, x0, x1, y + 0.15, y + 0.5, z - 0.28, z + 0.28, P.Indicator, Enum.Material.Neon, "Light")
		lamp.Transparency = 0.1
	end
end

-- Simple hook + cable hanging from `tip` down to `bottomY`.
local function hookAndCable(parent: Instance, tip: Vector3, bottomY: number)
	Kit.beam(parent, "TowCable", CFrame.identity, tip, Vector3.new(tip.X, bottomY + 0.5, tip.Z), 0.1, P.Black, nil, nil, true)
	Kit.box(parent, "TowHook_Block", Vector3.new(0.5, 0.6, 0.4), CFrame.new(tip.X, bottomY + 0.4, tip.Z), P.Safety, Enum.Material.Metal, "Metal")
	Kit.ring(parent, "TowHook", CFrame.new(tip.X, bottomY - 0.05, tip.Z) * Kit.AXIS_Z, 0.7, 0.14, 0.18, 8, P.SteelDark, Enum.Material.Metal, "Metal")
end

local function stripe(parent: Instance, spec: CarBody.Spec, color: Color3)
	local W = spec.HalfWidth
	for _, s in { -1, 1 } do
		Kit.span(parent, "Stripe", CFrame.identity, s * (W + 0.01), s * (W + 0.04), spec.BeltY - 0.95, spec.BeltY - 0.65, spec.NoseZ + 0.3, spec.CabBackZ or spec.TailZ, color)
	end
end

local function buildRustyTow(model: Model, spec: CarBody.Spec)
	local extras = Instance.new("Model")
	extras.Name = "TowGear"
	extras.Parent = model
	local bed = spec.BedFloorY or 1.25
	local tail = spec.TailZ
	local cab = spec.CabBackZ or 2.1
	-- A-frame boom bolted in the bed, leaning back over the tailgate
	local apex = Vector3.new(0, spec.RoofY + 0.6, tail + 0.6)
	for _, s in { -1, 1 } do
		Kit.beam(extras, "Boom_Leg", CFrame.identity, Vector3.new(s * 2.4, bed, cab + 1.2), apex, 0.35, P.Safety, Enum.Material.Metal, "Metal")
	end
	Kit.beam(extras, "Boom_Brace", CFrame.identity, Vector3.new(0, bed, tail - 0.6), apex, 0.3, P.Safety, Enum.Material.Metal, "Metal")
	Kit.cylinder(extras, "Winch_Drum", 1.4, 0.7, CFrame.new(0, bed + 0.45, cab + 0.8), P.SteelDark, Enum.Material.Metal, "Metal")
	hookAndCable(extras, apex, spec.SillY + 0.3)
	-- one rotating-beacon style lamp
	local z = (spec.WindshieldTopZ + cab) / 2
	Kit.cylinder(extras, "Beacon_Base", 0.2, 0.7, CFrame.new(0, spec.RoofY + 0.45, z) * Kit.AXIS_Y, P.SafetyBlack)
	Kit.ball(extras, "Beacon", 0.6, CFrame.new(0, spec.RoofY + 0.7, z), P.Indicator, Enum.Material.Neon, "Light")
	-- spare tyre and jerrycan in the bed
	Kit.cylinder(extras, "SpareTyre", 0.7, 2.4, CFrame.new(-1.4, bed + 0.35, cab + 3.2) * Kit.AXIS_Y, P.Rubber, nil, "Rubber")
	Kit.box(extras, "Jerrycan", Vector3.new(0.5, 1.0, 0.8), CFrame.new(2.6, bed + 0.5, cab + 1.0), P.ToolRed, nil, "Metal")
end

local function buildFlatbed(model: Model, spec: CarBody.Spec, layout: VehicleLayouts.Layout)
	local gear = Instance.new("Model")
	gear.Name = "TowGear"
	gear.Parent = model
	local W = spec.HalfWidth
	local cab = spec.CabBackZ or 0
	local tail = spec.TailZ
	local deckY = spec.ArchTopY + 0.4
	local deckFront, deckBack = cab + 0.6, tail + 0.4
	-- deck: diamond plate with yellow/black edge rails, tilted 2 degrees so it reads as a carrier
	local deckCF = CFrame.new(0, deckY, (deckFront + deckBack) / 2)
	local deckLen = deckBack - deckFront
	Kit.box(gear, "Deck", Vector3.new(2 * W - 0.2, 0.3, deckLen), deckCF, P.Steel, Enum.Material.DiamondPlate, "Metal")
	for _, s in { -1, 1 } do
		Kit.box(gear, "Deck_Rail", Vector3.new(0.25, 0.35, deckLen), deckCF * CFrame.new(s * (W - 0.1), 0.25, 0), P.Safety, Enum.Material.Metal, "Paint")
		for i = 0, 5 do
			local z = -deckLen / 2 + 0.6 + i * (deckLen - 1.2) / 5
			Kit.box(gear, "Deck_RailStripe", Vector3.new(0.27, 0.37, 0.4), deckCF * CFrame.new(s * (W - 0.1), 0.25, z), P.SafetyBlack)
			Kit.box(gear, "TieDown", Vector3.new(0.2, 0.15, 0.35), deckCF * CFrame.new(s * (W - 0.55), 0.2, z), P.SteelDark, Enum.Material.Metal, "Metal")
		end
		-- deck supports onto the frame rails
		Kit.span(gear, "Deck_Support", CFrame.identity, s * 1.3, s * 2.0, spec.SillY + 0.9, deckY - 0.15, deckFront + 0.5, deckBack - 0.5, P.SafetyBlack, Enum.Material.Metal, "Metal")
		-- toolbox under the deck in front of the rear wheels
		Kit.span(gear, "Toolbox", CFrame.identity, s * 2.0, s * (W - 0.1), spec.SillY + 0.3, deckY - 0.2, cab + 0.6, layout.Wheels.Wheel_RR.Position.Z - 2.4, P.Steel, Enum.Material.DiamondPlate, "Metal")
	end
	-- loading ramp lip at the back
	Kit.wedge(gear, "Deck_RampLip", Vector3.new(2 * W - 0.4, 0.3, 1.2), CFrame.new(0, deckY - 0.3, deckBack + 0.6) * CFrame.Angles(0, math.pi, 0), P.Steel, Enum.Material.DiamondPlate, "Metal")
	-- headache rack behind the cab with work lights
	local rackZ = cab + 0.45
	for _, s in { -1, 1 } do
		Kit.span(gear, "HeadacheRack_Post", CFrame.identity, s * (W - 0.5), s * (W - 0.15), deckY, spec.RoofY + 0.5, rackZ - 0.2, rackZ + 0.2, P.SafetyBlack, Enum.Material.Metal, "Metal")
		Kit.box(gear, "WorkLight", Vector3.new(0.6, 0.4, 0.2), CFrame.new(s * (W - 0.9), spec.RoofY + 0.3, rackZ + 0.25), P.WorkLight, Enum.Material.Neon, "Light")
	end
	for i = 0, 3 do
		local y = deckY + 0.6 + i * (spec.RoofY - deckY) / 3.5
		Kit.span(gear, "HeadacheRack_Bar", CFrame.identity, -(W - 0.5), W - 0.5, y, y + 0.2, rackZ - 0.1, rackZ + 0.1, P.SafetyBlack, Enum.Material.Metal, "Metal")
	end
	-- winch at the front of the deck
	Kit.cylinder(gear, "Winch_Drum", 1.6, 0.8, CFrame.new(0, deckY + 0.55, cab + 1.3), P.SteelDark, Enum.Material.Metal, "Metal")
	Kit.box(gear, "Winch_Motor", Vector3.new(0.6, 0.6, 0.6), CFrame.new(1.2, deckY + 0.55, cab + 1.3), P.Safety, nil, "Paint")
	lightBar(gear, spec, 4.4)
	stripe(gear, spec, P.White)
end

local function buildWrecker(model: Model, spec: CarBody.Spec, layout: VehicleLayouts.Layout)
	local gear = Instance.new("Model")
	gear.Name = "TowGear"
	gear.Parent = model
	local W, C = spec.HalfWidth, spec.CoreHalf
	local cab = spec.CabBackZ or 0
	local tail = spec.TailZ
	local paint = Kit.VehicleColors.tow_wrecker
	local rearAxle = layout.Wheels.Wheel_RR.Position.Z
	-- body boxes either side (tool lockers), stopping before the rear wheels
	for _, s in { -1, 1 } do
		Kit.span(gear, "Locker", CFrame.identity, s * C, s * W, spec.SillY + 0.2, spec.BeltY, cab + 0.1, rearAxle - spec.ArchHalf, paint, nil, "Paint")
		for i = 0, 1 do
			local z0 = cab + 0.4 + i * (rearAxle - spec.ArchHalf - cab - 0.6) / 2
			local z1 = z0 + (rearAxle - spec.ArchHalf - cab - 0.6) / 2 - 0.2
			Kit.span(gear, "Locker_Door", CFrame.identity, s * W, s * (W + 0.05), spec.SillY + 0.5, spec.BeltY - 0.3, z0, z1, P.Steel, Enum.Material.DiamondPlate, "Metal")
		end
		Kit.span(gear, "Locker_Rear", CFrame.identity, s * C, s * W, spec.SillY + 1.2, spec.BeltY, rearAxle + spec.ArchHalf, tail - 0.4, paint, nil, "Paint")
	end
	Kit.span(gear, "Wrecker_Deck", CFrame.identity, -C, C, spec.ArchTopY - 0.2, spec.ArchTopY + 0.1, cab + 0.1, tail - 0.4, P.Steel, Enum.Material.DiamondPlate, "Metal")
	-- boom: turret, two-stage boom leaning back, sheave and hook
	local turret = Vector3.new(0, spec.ArchTopY + 0.1, rearAxle - 1.0)
	Kit.cylinder(gear, "Boom_Turret", 1.2, 2.6, CFrame.new(turret + Vector3.new(0, 0.6, 0)) * Kit.AXIS_Y, P.SafetyBlack, Enum.Material.Metal, "Metal")
	local boomBase = turret + Vector3.new(0, 1.4, 0)
	local boomTip = Vector3.new(0, spec.RoofY + 3.2, tail + 1.6)
	Kit.beam(gear, "Boom_Outer", CFrame.identity, boomBase, boomBase:Lerp(boomTip, 0.65), 0.9, paint, Enum.Material.Metal, "Paint")
	Kit.beam(gear, "Boom_Inner", CFrame.identity, boomBase:Lerp(boomTip, 0.55), boomTip, 0.6, P.Safety, Enum.Material.Metal, "Metal")
	for _, s in { -1, 1 } do
		Kit.beam(gear, "Boom_Ram", CFrame.identity, turret + Vector3.new(s * 0.55, 0.9, 1.0), boomBase:Lerp(boomTip, 0.45) + Vector3.new(s * 0.55, 0, 0), 0.3, P.Chrome, Enum.Material.Metal, "Metal", true)
	end
	Kit.cylinder(gear, "Boom_Sheave", 0.4, 0.9, CFrame.new(boomTip), P.SafetyBlack, Enum.Material.Metal, "Metal")
	hookAndCable(gear, boomTip, spec.SillY + 1.0)
	-- underlift (wheel-lift) arm sticking out of the back
	local armY = spec.SillY + 0.2
	Kit.span(gear, "Underlift_Arm", CFrame.identity, -0.4, 0.4, armY, armY + 0.5, tail - 1.0, tail + 2.6, P.SafetyBlack, Enum.Material.Metal, "Metal")
	Kit.span(gear, "Underlift_Crossbar", CFrame.identity, -2.4, 2.4, armY, armY + 0.45, tail + 2.3, tail + 2.8, P.Safety, Enum.Material.Metal, "Metal")
	for _, s in { -1, 1 } do
		Kit.span(gear, "Underlift_Fork", CFrame.identity, s * 1.8, s * 2.3, armY, armY + 0.35, tail + 2.8, tail + 4.0, P.Safety, Enum.Material.Metal, "Metal")
	end
	-- chevron stripes on the rear lockers
	for _, s in { -1, 1 } do
		for i = 0, 2 do
			local x = s * (C + 0.3 + i * (W - C - 0.6) / 3)
			Kit.box(gear, "Chevron", Vector3.new(0.35, 0.9, 0.05), CFrame.new(x, spec.SillY + 1.9, tail - 0.37) * CFrame.Angles(0, 0, s * math.rad(35)), if i % 2 == 0 then P.Safety else P.SafetyBlack)
		end
	end
	lightBar(gear, spec, 4.6)
	stripe(gear, spec, P.SafetyBlack)
end

-- E-bike: the frame is a part (socket "Frame"), so the vehicle model is the root with attachments.
local function buildBikeRoot(): Model
	local layout = VehicleLayouts.bike_ebike
	local model, chassis = Kit.newModel("Vehicle_bike_ebike", "Chassis", Vector3.new(0.4, 0.4, layout.Wheelbase - 0.5))
	for name, cf in layout.Wheels do
		Kit.attachment(chassis, name, cf)
	end
	for name, cf in layout.Seats do
		Kit.attachment(chassis, name, cf)
	end
	for socket, cf in layout.Sockets do
		Kit.attachment(chassis, `Socket_{socket}`, cf)
	end
	model:SetAttribute("VehicleModel", "bike_ebike")
	return model
end

function VehicleModels.build(id: string, options: Options?): Model
	if id == "bike_ebike" then
		return buildBikeRoot()
	end
	local spec = CarBody.Specs[id]
	assert(spec, `Unknown vehicle model {id}`)
	local layout = VehicleLayouts[id]
	local opts: Options = options or {}
	-- Prefer the Blender mesh body (tow trucks' meshes include their tow gear)
	local mesh = MeshCache.build(id, "MeshRoot")
	if mesh then
		local model, chassis = Kit.newModel(`Vehicle_{id}`, "Chassis", Vector3.new(2 * spec.CoreHalf, 0.4, math.max(layout.Wheelbase - 1, 1)))
		for _, child in mesh:GetChildren() do
			if child:IsA("BasePart") and child.Name ~= "MeshRoot" then
				child.Parent = model
			end
		end
		mesh:Destroy()
		if opts.Color then
			Kit.paint(model, opts.Color)
		end
		if opts.HoodOpen then
			CarBody.openMeshHood(model, spec)
		end
		CarBody.addAttachments(chassis, layout)
		model:SetAttribute("VehicleModel", id)
		model:SetAttribute("FromMesh", true)
		return model
	end
	local model = CarBody.build(spec, opts)
	if id == "tow_rusty" then
		buildRustyTow(model, spec)
		Kit.weather(model, 0.45, 11)
	elseif id == "tow_flatbed" then
		buildFlatbed(model, spec, layout)
	elseif id == "tow_wrecker" then
		buildWrecker(model, spec, layout)
	end
	return model
end

-- Scrapyard wreck of a car body: weathered, hood up or gone, a door missing, no interior.
function VehicleModels.buildWreck(id: string, seed: number): Model
	local rng = Random.new(seed)
	local model = VehicleModels.build(id, { HoodOpen = rng:NextNumber() < 0.5, Interior = false })
	local shell = model:FindFirstChild("Shell")
	if shell then
		local doors = { "Door_L", "Door_R" }
		local lost = shell:FindFirstChild(doors[rng:NextInteger(1, 2)])
		if lost then
			lost:Destroy()
		end
		if rng:NextNumber() < 0.35 then
			local hood = shell:FindFirstChild("Hood")
			if hood then
				hood:Destroy()
			end
		end
		-- smash some glass
		for _, child in shell:GetChildren() do
			if child:IsA("BasePart") and child:GetAttribute("Role") == "Glass" and rng:NextNumber() < 0.5 then
				child:Destroy()
			end
		end
	end
	Kit.weather(model, 0.85, seed)
	model.Name = `Wreck_{id}`
	return model
end

return VehicleModels
