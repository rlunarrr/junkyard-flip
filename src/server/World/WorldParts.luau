--!strict
--[[
  WorldParts
  Purpose:  Small helpers every world builder uses: folders, anchored blocks, non-colliding
            markers, text signs, and fences that follow the ground.
  Doc:      Development guideline, section 2 (Naming), 9 (block out with grey parts first)
  Uses:     Map/MapHeight
  Used by:  World/ZoneBuilder, World/RoadDressing
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MapHeight = require(ReplicatedStorage.Shared.Map.MapHeight)

local WorldParts = {}

function WorldParts.Folder(name: string, parent: Instance): Folder
	local existing = parent:FindFirstChild(name)
	if existing then
		return existing :: Folder
	end
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

function WorldParts.Model(name: string, parent: Instance, atomic: boolean?): Model
	local m = Instance.new("Model")
	m.Name = name
	if atomic then
		m.ModelStreamingMode = Enum.ModelStreamingMode.Atomic -- never half-streamed (section 14)
	end
	m.Parent = parent
	return m
end

function WorldParts.Block(
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	parent: Instance,
	material: Enum.Material?
): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- Visual only: no collisions, raycasts or touches (cheap for physics)
function WorldParts.Marker(name: string, size: Vector3, cframe: CFrame, color: Color3, parent: Instance): Part
	local p = WorldParts.Block(name, size, cframe, color, parent)
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	return p
end

function WorldParts.Billboard(parent: BasePart, text: string, size: UDim2, offset: Vector3, maxDistance: number?): TextLabel
	local gui = Instance.new("BillboardGui")
	gui.Name = "Billboard"
	gui.Size = size
	gui.StudsOffset = offset
	gui.MaxDistance = maxDistance or 400
	local label = Instance.new("TextLabel")
	label.Name = "Text"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundColor3 = Color3.fromRGB(25, 30, 50)
	label.BackgroundTransparency = 0.2
	label.TextScaled = true
	label.Font = Enum.Font.FredokaOne
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Text = text
	label.Parent = gui
	gui.Parent = parent
	return label
end

-- Text painted on both big faces of a board part (readable from both sides of the road)
function WorldParts.SignText(board: BasePart, text: string, textColor: Color3?, background: Color3?)
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local gui = Instance.new("SurfaceGui")
		gui.Name = `Sign_{face.Name}`
		gui.Face = face
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 20
		gui.MaxDistance = 600
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundColor3 = background or Color3.fromRGB(30, 90, 50)
		label.BackgroundTransparency = 0
		label.TextScaled = true
		label.Font = Enum.Font.FredokaOne
		label.TextColor3 = textColor or Color3.new(1, 1, 1)
		label.Text = text
		label.Parent = gui
		gui.Parent = board
	end
end

-- Road-side sign: post + board, facing along `yaw`, standing on the ground.
function WorldParts.RoadSign(name: string, x: number, z: number, yaw: number, text: string, parent: Instance): Model
	local model = WorldParts.Model(name, parent, true)
	local ground = MapHeight.Ground(x, z)
	local base = CFrame.new(x, ground, z) * CFrame.Angles(0, yaw, 0)
	WorldParts.Block("Post", Vector3.new(0.8, 10, 0.8), base * CFrame.new(0, 5, 0), Color3.fromRGB(90, 90, 95), model)
	local width = math.max(10, #text * 1.1)
	local board = WorldParts.Block(
		"Board",
		Vector3.new(width, 3.5, 0.4),
		base * CFrame.new(0, 10, 0),
		Color3.fromRGB(30, 90, 50),
		model
	)
	WorldParts.SignText(board, text)
	model.PrimaryPart = board
	return model
end

-- Fence from a to b (x, z) in panels of at most `panel` studs, each standing on the ground.
-- gapCenter/gapWidth leave an opening (a gateway) measured along the line from a.
function WorldParts.Fence(
	name: string,
	ax: number,
	az: number,
	bx: number,
	bz: number,
	height: number,
	color: Color3,
	parent: Instance,
	gapCenter: number?,
	gapWidth: number?
)
	local dx, dz = bx - ax, bz - az
	local length = math.sqrt(dx * dx + dz * dz)
	local ux, uz = dx / length, dz / length
	local panel = 40
	local gapFrom = if gapCenter then gapCenter - (gapWidth or 0) / 2 else math.huge
	local gapTo = if gapCenter then gapCenter + (gapWidth or 0) / 2 else -math.huge
	local s = 0
	local index = 0
	while s < length - 0.01 do
		local e = math.min(length, s + panel)
		if s < gapFrom and e > gapFrom then
			e = gapFrom
		end
		if s >= gapFrom and s < gapTo then
			s = gapTo
			continue
		end
		local mid = (s + e) / 2
		local mx, mz = ax + ux * mid, az + uz * mid
		local ground = math.min(MapHeight.Ground(ax + ux * s, az + uz * s), MapHeight.Ground(ax + ux * e, az + uz * e))
		index += 1
		local p = WorldParts.Block(
			`{name}_{index}`,
			Vector3.new(1, height, e - s),
			CFrame.lookAt(Vector3.new(mx, ground + height / 2 - 1, mz), Vector3.new(mx + ux, ground + height / 2 - 1, mz + uz)),
			color,
			parent,
			Enum.Material.CorrodedMetal
		)
		p.Size = Vector3.new(1, height + 2, e - s) -- 2 studs sunk into the ground so slopes don't show gaps
		s = e
	end
end

return WorldParts
