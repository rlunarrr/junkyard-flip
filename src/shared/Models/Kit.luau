--!strict
--[[
  Models/Kit
  Purpose:  The shared style kit every procedural model is built from: palette, brand colours,
            materials, primitive helpers (boxes, wedges, cylinders, rounded boxes, beams, rings)
            and the finishing passes (paint, rarity look, weathering, welding for driving).
  Doc:      Development guideline, section 1 (Art pillars, Colour palette, Modelling rules),
            section 8 (brands, rarity is a look not a model)
  Uses:     Config/Rarities
  Used by:  Models/* builders, Models/Assembler, Server/Dev/ModelGallery
  Notes:    Every builder makes its model around the origin (pivot = mounting point) and returns it
            with PrimaryPart and WorldPivot set; callers move it with Model:PivotTo.
            Parts carry an attribute "Role" so finishing passes know what to touch:
              Paint = body colour (paint jobs, rust on wrecks)
              Metal = bare metal (rusts when Rusty, turns chrome when Legendary)
              Trim  = rarity-coloured trim (one clear surface per part model)
              Brand = brand-coloured surface (set bonuses must be visible)
              Glass, Light, Rubber = never recoloured
            Decorative parts have CanCollide/CanTouch/CanQuery off (section 1 modelling rules).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Rarities = require(ReplicatedStorage.Shared.Config.Rarities)

local Kit = {}

local function rgb(r: number, g: number, b: number): Color3
	return Color3.fromRGB(r, g, b)
end

-- Section 1 palette. World base colours are slightly desaturated so items and UI pop.
Kit.Palette = {
	Concrete = rgb(163, 162, 158),
	ConcreteDark = rgb(118, 117, 114),
	Sand = rgb(196, 178, 140),
	Dirt = rgb(120, 92, 66),
	FadedBlue = rgb(104, 128, 160),
	Rust = rgb(171, 96, 56),
	RustDark = rgb(118, 64, 40),
	Olive = rgb(112, 122, 72),
	Rubber = rgb(36, 36, 40),
	RubberWorn = rgb(58, 56, 56),
	Steel = rgb(150, 155, 162),
	SteelDark = rgb(78, 82, 90),
	Underbody = rgb(52, 54, 60),
	Chrome = rgb(222, 226, 232),
	Aluminium = rgb(190, 196, 204),
	Glass = rgb(150, 196, 220),
	Interior = rgb(58, 56, 62),
	Fabric = rgb(84, 70, 64),
	Wood = rgb(176, 124, 76),
	WoodDark = rgb(128, 86, 54),
	ToolRed = rgb(206, 50, 46),
	Safety = rgb(242, 196, 40),
	SafetyBlack = rgb(34, 34, 38),
	White = rgb(242, 242, 240),
	Black = rgb(28, 28, 32),
	HeadLight = rgb(255, 246, 214),
	TailLight = rgb(226, 40, 40),
	Indicator = rgb(255, 150, 30),
	Orange = rgb(242, 140, 40),
	CopperPipe = rgb(196, 120, 80),
	Hose = rgb(40, 40, 44),
	WorkLight = rgb(255, 244, 220),
	Grass = rgb(104, 140, 70),
	OilStain = rgb(70, 66, 60),
}

-- Section 8 invented brands. Every part shows its brand colour on one clear surface.
Kit.Brands = {
	["Vortex"] = rgb(214, 44, 44), -- sporty, red
	["Ironhide"] = rgb(70, 72, 80), -- tough, dark grey
	["Kestrel"] = rgb(36, 170, 160), -- light, teal
	["Nordlys"] = rgb(240, 244, 244), -- premium, white (+ aurora green accent)
	["Bolt & Co"] = rgb(244, 204, 40), -- budget, yellow
}
Kit.NordlysAccent = rgb(80, 232, 150)

function Kit.BrandColor(brand: string?): Color3
	return (brand and Kit.Brands[brand]) or Kit.Palette.Steel
end

-- Unpainted factory colours per vehicle model id (paint booth overrides these).
Kit.VehicleColors = {
	car_hatch = rgb(104, 150, 190), -- faded sky blue
	car_pickup = rgb(186, 84, 60), -- brick red
	bike_ebike = rgb(40, 170, 160),
	tow_rusty = rgb(118, 128, 80), -- olive work truck
	tow_flatbed = rgb(60, 98, 170), -- fjord blue
	tow_wrecker = rgb(242, 140, 40), -- safety orange
	bus_wreck = rgb(232, 182, 50),
}

-- Standard edge radius: "bevel every hard edge a little" (section 1). One size keeps one family.
Kit.BEVEL = 0.2

----------------------------------------------------------------------------------------------
-- Primitives. All build anchored, non-colliding, smooth-surfaced parts.
----------------------------------------------------------------------------------------------

local function setup(part: BasePart, parent: Instance, name: string, color: Color3, material: Enum.Material?, role: string?)
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Color = color
	part.Material = material or Enum.Material.SmoothPlastic
	if role then
		part:SetAttribute("Role", role)
	end
	if role == "Light" then
		part.CastShadow = false
	end
	part.Parent = parent
end

-- Roblox rejects sizes under 0.001; tiny details stay at least this thick.
local MIN = 0.05
local function safeSize(size: Vector3): Vector3
	return Vector3.new(math.max(size.X, MIN), math.max(size.Y, MIN), math.max(size.Z, MIN))
end

function Kit.box(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?,
	role: string?
): Part
	local part = Instance.new("Part")
	part.Size = safeSize(size)
	part.CFrame = cframe
	setup(part, parent, name, color, material, role)
	return part
end

-- Box from coordinate ranges (min/max on each axis) in the frame `origin`.
function Kit.span(
	parent: Instance,
	name: string,
	origin: CFrame,
	x0: number,
	x1: number,
	y0: number,
	y1: number,
	z0: number,
	z1: number,
	color: Color3,
	material: Enum.Material?,
	role: string?
): Part
	local size = Vector3.new(math.abs(x1 - x0), math.abs(y1 - y0), math.abs(z1 - z0))
	local centre = Vector3.new((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)
	return Kit.box(parent, name, size, origin * CFrame.new(centre), color, material, role)
end

-- Roblox wedge: full bottom and back (+Z) faces; the slope runs from the top-back edge down to
-- the bottom-front (-Z) edge. Rotate the CFrame to point the slope elsewhere.
function Kit.wedge(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?,
	role: string?
): WedgePart
	local part = Instance.new("WedgePart")
	part.Size = safeSize(size)
	part.CFrame = cframe
	setup(part, parent, name, color, material, role)
	return part
end

-- Cylinder whose axis runs along the CFrame's X axis (Roblox's cylinder convention).
function Kit.cylinder(
	parent: Instance,
	name: string,
	length: number,
	diameter: number,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?,
	role: string?
): Part
	local part = Instance.new("Part")
	part.Shape = Enum.PartType.Cylinder
	part.Size = safeSize(Vector3.new(length, diameter, diameter))
	part.CFrame = cframe
	setup(part, parent, name, color, material, role)
	return part
end

function Kit.ball(
	parent: Instance,
	name: string,
	diameter: number,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?,
	role: string?
): Part
	local part = Instance.new("Part")
	part.Shape = Enum.PartType.Ball
	part.Size = safeSize(Vector3.new(diameter, diameter, diameter))
	part.CFrame = cframe
	setup(part, parent, name, color, material, role)
	return part
end

-- Rotations that turn the cylinder axis (X) to point along Y or Z.
Kit.AXIS_X = CFrame.identity
Kit.AXIS_Y = CFrame.Angles(0, 0, math.pi / 2)
Kit.AXIS_Z = CFrame.Angles(0, math.pi / 2, 0)

-- A box or round rod from p0 to p1 (positions in `origin` space).
function Kit.beam(
	parent: Instance,
	name: string,
	origin: CFrame,
	p0: Vector3,
	p1: Vector3,
	thickness: number,
	color: Color3,
	material: Enum.Material?,
	role: string?,
	round: boolean?
): BasePart
	local length = (p1 - p0).Magnitude
	local mid = (p0 + p1) / 2
	local look = if length > 1e-4 then CFrame.lookAt(mid, p1) else CFrame.new(mid)
	if round then
		-- lookAt points -Z at p1; turn the cylinder axis (X) onto that line.
		return Kit.cylinder(parent, name, length, thickness, origin * look * Kit.AXIS_Z, color, material, role)
	end
	return Kit.box(parent, name, Vector3.new(thickness, thickness, length), origin * look, color, material, role)
end

-- Box whose four edges parallel to its local X axis are rounded with radius r.
-- Six parts: two crossing boxes and four edge cylinders. Returns a Model named `name`.
function Kit.roundBox(
	parent: Instance,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	material: Enum.Material?,
	role: string?,
	radius: number?
): Model
	local r = math.min(radius or Kit.BEVEL, size.Y / 2 - 0.01, size.Z / 2 - 0.01)
	local group = Instance.new("Model")
	group.Name = name
	if r <= 0.02 then
		Kit.box(group, `{name}_Core`, size, cframe, color, material, role)
	else
		Kit.box(group, `{name}_CoreY`, Vector3.new(size.X, size.Y - 2 * r, size.Z), cframe, color, material, role)
		Kit.box(group, `{name}_CoreZ`, Vector3.new(size.X, size.Y, size.Z - 2 * r), cframe, color, material, role)
		for _, sy in { -1, 1 } do
			for _, sz in { -1, 1 } do
				Kit.cylinder(
					group,
					`{name}_Edge`,
					size.X,
					2 * r,
					cframe * CFrame.new(0, sy * (size.Y / 2 - r), sz * (size.Z / 2 - r)),
					color,
					material,
					role
				)
			end
		end
	end
	group.Parent = parent
	return group
end

-- Ring of `count` boxes around the CFrame's X axis (tyres on bikes, coil springs, hose clamps).
-- `outer` is the outer diameter, `band` the radial thickness, `width` the size along X.
function Kit.ring(
	parent: Instance,
	name: string,
	cframe: CFrame,
	outer: number,
	band: number,
	width: number,
	count: number,
	color: Color3,
	material: Enum.Material?,
	role: string?
): Model
	local group = Instance.new("Model")
	group.Name = name
	local radius = (outer - band) / 2
	local segment = 2 * math.pi * radius / count * 1.08 -- small overlap so no gaps show
	for i = 0, count - 1 do
		local angle = i / count * 2 * math.pi
		local cf = cframe * CFrame.Angles(angle, 0, 0) * CFrame.new(0, radius, 0)
		Kit.box(group, `{name}_Segment`, Vector3.new(width, band, segment), cf, color, material, role)
	end
	group.Parent = parent
	return group
end

-- Coil spring along the CFrame's Y axis: a stack of tilted rings, bottom at the CFrame.
function Kit.coil(
	parent: Instance,
	name: string,
	cframe: CFrame,
	height: number,
	diameter: number,
	turns: number,
	wire: number,
	color: Color3,
	material: Enum.Material?,
	role: string?
): Model
	local group = Instance.new("Model")
	group.Name = name
	local pitch = height / turns
	for i = 0, turns - 1 do
		local y = (i + 0.5) * pitch
		-- each turn is a flat ring tilted a little, which reads as a helix at play distance
		local ringCF = cframe * CFrame.new(0, y, 0) * CFrame.Angles(0, i * 0.9, 0) * Kit.AXIS_Y * CFrame.Angles(0.12, 0, 0)
		local ring = Kit.ring(group, `{name}_Turn`, ringCF, diameter, wire, wire, 10, color, material, role)
		ring.Parent = group
	end
	group.Parent = parent
	return group
end

----------------------------------------------------------------------------------------------
-- Model helpers
----------------------------------------------------------------------------------------------

-- New model with an invisible root part at `rootCFrame` (the pivot / mounting point).
function Kit.newModel(name: string, rootName: string?, rootSize: Vector3?, rootCFrame: CFrame?): (Model, Part)
	local model = Instance.new("Model")
	model.Name = name
	local root = Kit.box(model, rootName or "Root", rootSize or Vector3.new(0.4, 0.4, 0.4), rootCFrame or CFrame.identity, Kit.Palette.Steel)
	root.Transparency = 1
	root.CastShadow = false
	model.PrimaryPart = root
	model.WorldPivot = rootCFrame or CFrame.identity
	return model, root
end

function Kit.attachment(root: BasePart, name: string, localCFrame: CFrame): Attachment
	local attachment = Instance.new("Attachment")
	attachment.Name = name
	attachment.CFrame = localCFrame
	attachment.Parent = root
	return attachment
end

function Kit.forEachPart(model: Instance, callback: (BasePart) -> ())
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			callback(descendant)
		end
	end
end

-- Sets a part's colour; on textured meshes also tints the SurfaceAppearance (MeshPart.Color has
-- no effect once a SurfaceAppearance is present; its ColorMap is near-white so Color multiplies it).
function Kit.setColor(part: BasePart, color: Color3)
	part.Color = color
	local surface = part:FindFirstChildWhichIsA("SurfaceAppearance")
	if surface then
		pcall(function()
			(surface :: any).Color = color
		end)
	end
end

function Kit.countParts(model: Instance): number
	local count = 0
	Kit.forEachPart(model, function()
		count += 1
	end)
	return count
end

-- Recolour every Paint-role part (paint booth, factory colour).
function Kit.paint(model: Instance, color: Color3)
	Kit.forEachPart(model, function(part)
		if part:GetAttribute("Role") == "Paint" then
			Kit.setColor(part, color)
		end
	end)
end

-- Rarity look (section 1 "Value glows", section 8 "rarity changes the glow, outline and particles";
-- Legendary gets a chrome/gold material variant).
function Kit.applyRarity(model: Model, rarityId: number)
	local rarity = Rarities.ById[rarityId]
	if not rarity then
		return
	end
	model:SetAttribute("Rarity", rarityId)
	Kit.forEachPart(model, function(part)
		local role = part:GetAttribute("Role")
		if role == "Trim" then
			Kit.setColor(part, rarity.Color)
			part.Material = if rarityId >= 4 then Enum.Material.Neon else Enum.Material.SmoothPlastic
		elseif role == "Metal" then
			if rarityId == 1 then
				Kit.setColor(part, part.Color:Lerp(Kit.Palette.Rust, 0.55))
				part.Material = Enum.Material.CorrodedMetal
			elseif rarityId == 5 then
				Kit.setColor(part, Kit.Palette.Chrome)
				part.Material = Enum.Material.Metal
				part.Reflectance = 0.35
			end
		elseif role == "Brand" and rarityId == 1 then
			Kit.setColor(part, part.Color:Lerp(Kit.Palette.Rust, 0.35))
		end
	end)
	local root = model.PrimaryPart
	if not root then
		return
	end
	for _, old in root:GetChildren() do
		if old:GetAttribute("RarityFx") then
			old:Destroy()
		end
	end
	if rarityId >= 4 then
		local sparkles = Instance.new("Sparkles")
		sparkles.Name = "RaritySparkles"
		sparkles.SparkleColor = rarity.Color
		sparkles:SetAttribute("RarityFx", true)
		sparkles.Parent = root
	end
	if rarityId >= 5 then
		local light = Instance.new("PointLight")
		light.Name = "RarityGlow"
		light.Color = rarity.Color
		light.Brightness = 1.5
		light.Range = 8
		light.Shadows = false
		light:SetAttribute("RarityFx", true)
		light.Parent = root
	end
end

-- Rust and fading for wrecks and junk: Paint parts drift towards rust, some go fully corroded.
function Kit.weather(model: Instance, amount: number, seed: number?)
	local rng = Random.new(seed or 7)
	Kit.forEachPart(model, function(part)
		local role = part:GetAttribute("Role")
		if role == "Paint" or role == "Metal" then
			local roll = rng:NextNumber()
			if roll < amount * 0.45 then
				Kit.setColor(part, (if rng:NextNumber() < 0.5 then Kit.Palette.Rust else Kit.Palette.RustDark))
				part.Material = Enum.Material.CorrodedMetal
			else
				Kit.setColor(part, part.Color:Lerp(Kit.Palette.Sand, amount * 0.35):Lerp(Kit.Palette.Rust, amount * 0.2))
			end
		elseif role == "Glass" then
			part.Transparency = math.min(part.Transparency + 0.1, 0.8)
			Kit.setColor(part, part.Color:Lerp(Kit.Palette.Sand, 0.5))
		elseif role == "Light" then
			part.Material = Enum.Material.SmoothPlastic
			Kit.setColor(part, part.Color:Lerp(Kit.Palette.SteelDark, 0.5))
		end
	end)
end

-- Make a built model ready to ride on a physics part (driving thread's chassis): unanchor,
-- massless, welded to `anchorPart`. Physics stays on the chassis; visuals add no mass.
function Kit.weldTo(model: Instance, anchorPart: BasePart)
	Kit.forEachPart(model, function(part)
		if part == anchorPart then
			return
		end
		part.Anchored = false
		part.Massless = true
		part.CanCollide = false
		local weld = Instance.new("WeldConstraint")
		weld.Name = "VisualWeld"
		weld.Part0 = anchorPart
		weld.Part1 = part
		weld.Parent = part
	end)
end

-- Ghost marker for an empty socket: a glowing translucent box with a "+" (section 4.2 step 1).
function Kit.ghost(parent: Instance, name: string, size: Vector3, cframe: CFrame): Part
	local ghost = Kit.box(parent, name, size, cframe, Kit.Palette.HeadLight, Enum.Material.ForceField, "Ghost")
	ghost.Transparency = 0.35
	ghost.CastShadow = false
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "PlusIcon"
	billboard.Size = UDim2.fromOffset(36, 36)
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = 40
	local label = Instance.new("TextLabel")
	label.Name = "Plus"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = "+"
	label.TextScaled = true
	label.Font = Enum.Font.FredokaOne
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.2
	label.Parent = billboard
	billboard.Parent = ghost
	return ghost
end

return Kit
