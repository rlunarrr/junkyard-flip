--!strict
--[[
  MapController
  Purpose:  Minimap (bottom right, north up, follows you) and a full map (press M or tap the
            minimap) with every road, zone, garage plot, petrol station and area name, your
            position and heading, and other players near you. Both are drawn from Config/Map and
            Map/RoadNetwork, not from Workspace, so they work with instance streaming.
            In Studio the full map also shows your x/z and zone (debug overview for map work).
  Doc:      Development guideline, section 5.5 (map rules: a minimap and a full map), 10.2 (HUD),
            14 (streaming)
  Uses:     Config/Map, Map/RoadNetwork, Map/MapLayout
  Studio:   PlayerGui/MapHUD/{Minimap, FullMap}
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local MapConfig = require(Shared.Config.Map)
local MapLayout = require(Shared.Map.MapLayout)
local RoadNetwork = require(Shared.Map.RoadNetwork)

local PANEL_COLOR = Color3.fromRGB(25, 30, 50)
local LAND_COLOR = Color3.fromRGB(70, 110, 60)
local MOUNTAIN_COLOR = Color3.fromRGB(110, 105, 100)
local PLOT_COLOR = Color3.fromRGB(160, 160, 160)
local OWN_PLOT_COLOR = Color3.fromRGB(90, 200, 90)
local STATION_COLOR = Color3.fromRGB(220, 60, 50)
local ME_COLOR = Color3.fromRGB(255, 220, 60)
local OTHER_COLOR = Color3.fromRGB(80, 170, 255)

local MINIMAP_SIZE = 170 -- pixels
local MINIMAP_STUDS = 900 -- studs across the minimap
local HALF = MapConfig.HALF_SIZE

local player = Players.LocalPlayer

local MapController = {}

local gui: ScreenGui
local minimap: TextButton
local miniWorld: Frame
local miniArrow: Frame
local fullMap: Frame
local fullWorld: Frame?
local fullArrow: Frame
local debugLabel: TextLabel?
local otherDots: { [Player]: Frame } = {}

local function create(className: string, props: { [string]: any }, parent: Instance?): any
	local instance = Instance.new(className)
	for key, value in props do
		(instance :: any)[key] = value
	end
	instance.Parent = parent
	return instance
end

local function rgb(c: { number }): Color3
	return Color3.fromRGB(c[1], c[2], c[3])
end

-- World (x, z) -> pixel offset inside a world frame drawn at `scale` px/stud
local function toPixels(x: number, z: number, scale: number): (number, number)
	return (x + HALF) * scale, (z + HALF) * scale
end

local function rect(name: string, minX: number, minZ: number, maxX: number, maxZ: number, scale: number, color: Color3, parent: Instance, transparency: number?): Frame
	local x0, z0 = toPixels(minX, minZ, scale)
	local x1, z1 = toPixels(maxX, maxZ, scale)
	return create("Frame", {
		Name = name,
		Position = UDim2.fromOffset(x0, z0),
		Size = UDim2.fromOffset(math.max(1, x1 - x0), math.max(1, z1 - z0)),
		BackgroundColor3 = color,
		BackgroundTransparency = transparency or 0,
		BorderSizePixel = 0,
	}, parent)
end

-- A road piece from a to b as a rotated bar
local function bar(ax: number, az: number, bx: number, bz: number, width: number, scale: number, color: Color3, parent: Instance)
	local x0, z0 = toPixels(ax, az, scale)
	local x1, z1 = toPixels(bx, bz, scale)
	local dx, dz = x1 - x0, z1 - z0
	local length = math.sqrt(dx * dx + dz * dz)
	create("Frame", {
		Name = "Road",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset((x0 + x1) / 2, (z0 + z1) / 2),
		Size = UDim2.fromOffset(length + width, width),
		Rotation = math.deg(math.atan2(dz, dx)),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
	}, parent)
end

local function label(text: string, x: number, z: number, scale: number, size: number, parent: Instance): TextLabel
	local px, pz = toPixels(x, z, scale)
	return create("TextLabel", {
		Name = "Label",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset(px, pz),
		Size = UDim2.fromOffset(200, size + 4),
		BackgroundTransparency = 1,
		Font = Enum.Font.FredokaOne,
		TextSize = size,
		TextColor3 = Color3.new(1, 1, 1),
		TextStrokeTransparency = 0.3,
		Text = text,
		ZIndex = 5,
	}, parent)
end

-- Draws the whole map into `world` at `scale` px/stud. Straight runs of a road become one bar.
local function drawWorld(world: Frame, scale: number, detailed: boolean)
	-- Land and the mountain rim
	rect("Mountains", -HALF, -HALF, HALF, HALF, scale, MOUNTAIN_COLOR, world)
	local inner = MapConfig.MOUNTAIN_START
	rect("Land", -inner, -inner, inner, inner, scale, LAND_COLOR, world)
	for _, zone in MapConfig.Zones do
		local frame = rect(`Zone_{zone.Id}`, zone.Min.x, zone.Min.z, zone.Max.x, zone.Max.z, scale, rgb(zone.MinimapColor), world, if zone.Status == "Open" then 0.1 else 0.45)
		if zone.Status ~= "Open" then
			create("UIStroke", { Color = Color3.fromRGB(255, 255, 255), Thickness = 1, Transparency = 0.4 }, frame)
		end
	end
	-- Roads, widest last so highways sit on top
	local order = table.clone(RoadNetwork.Roads)
	table.sort(order, function(a, b)
		return a.Kind.Width < b.Kind.Width
	end)
	for _, road in order do
		local width = math.max(road.Kind.MinimapWidth, road.Kind.Width * scale)
		local color = rgb(road.Kind.MinimapColor)
		local poly = road.Polyline
		local startIndex = 1
		for i = 2, #poly do
			local a, b = poly[startIndex], poly[i]
			local nextPoint = poly[i + 1]
			local straight = false
			if nextPoint then
				local d1x, d1z = b.x - a.x, b.z - a.z
				local d2x, d2z = nextPoint.x - b.x, nextPoint.z - b.z
				local cross = math.abs(d1x * d2z - d1z * d2x) / (math.sqrt(d1x * d1x + d1z * d1z) * math.sqrt(d2x * d2x + d2z * d2z) + 1e-6)
				straight = cross < 0.01
			end
			if not straight then
				bar(a.x, a.z, b.x, b.z, width, scale, color, world)
				startIndex = i
			end
		end
	end
	-- Garage plots
	for index, plot in MapConfig.Plots do
		local min, max = MapLayout.PlotBounds(plot, false)
		local frame = rect(plot.Name, min.x, min.z, max.x, max.z, scale, PLOT_COLOR, world, 0.2)
		if detailed then
			label(string.format("%d", index), plot.Center.x, plot.Center.z, scale, 14, world).Name = `PlotLabel_{plot.Name}`
		end
		frame:SetAttribute("PlotName", plot.Name)
	end
	-- Petrol stations
	for _, station in MapConfig.PETROL_STATIONS do
		local px, pz = toPixels(station.Center.x, station.Center.z, scale)
		create("Frame", {
			Name = station.Name,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(px, pz),
			Size = UDim2.fromOffset(8, 8),
			BackgroundColor3 = STATION_COLOR,
			BorderSizePixel = 0,
			ZIndex = 4,
		}, world)
	end
	if detailed then
		for _, area in MapConfig.Areas do
			label(area.Name, area.At.x, area.At.z, scale, 16, world)
		end
		for _, road in RoadNetwork.Roads do
			if road.Label and road.Label ~= "Highway ring" then
				local mid = road.Polyline[math.max(1, math.floor(#road.Polyline / 2))]
				label(road.Label, mid.x, mid.z - 30, scale, 12, world)
			end
		end
	end
end

local function arrow(parent: Instance, size: number): Frame
	local holder = create("Frame", {
		Name = "Me",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(size, size),
		BackgroundTransparency = 1,
		ZIndex = 10,
	}, parent)
	-- A dot with a nose: points "up" at rotation 0 (north = -Z)
	create("Frame", {
		Name = "Dot",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.7, 0.7),
		BackgroundColor3 = ME_COLOR,
		ZIndex = 10,
	}, holder)
	create("UICorner", { CornerRadius = UDim.new(1, 0) }, holder:FindFirstChild("Dot"))
	create("Frame", {
		Name = "Nose",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.fromScale(0.5, 0.25),
		Size = UDim2.fromScale(0.25, 0.4),
		BackgroundColor3 = ME_COLOR,
		ZIndex = 10,
	}, holder)
	return holder
end

local function buildGui()
	gui = create("ScreenGui", {
		Name = "MapHUD",
		ResetOnSpawn = false,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 2,
	}, player:WaitForChild("PlayerGui"))

	-- Minimap: bottom right, above the touch jump button on phones
	local lift = if UserInputService.TouchEnabled then 150 else 8
	minimap = create("TextButton", {
		Name = "Minimap",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -8, 1, -lift),
		Size = UDim2.fromOffset(MINIMAP_SIZE, MINIMAP_SIZE),
		BackgroundColor3 = PANEL_COLOR,
		Text = "",
		AutoButtonColor = false,
	}, gui)
	create("UICorner", { CornerRadius = UDim.new(0, 12) }, minimap)
	create("UIStroke", { Color = Color3.new(1, 1, 1), Thickness = 2, Transparency = 0.3 }, minimap)
	-- CanvasGroup clips rotated road bars (a plain ClipsDescendants frame doesn't)
	local clip = create("CanvasGroup", {
		Name = "Clip",
		Position = UDim2.fromOffset(3, 3),
		Size = UDim2.new(1, -6, 1, -6),
		BackgroundColor3 = MOUNTAIN_COLOR,
	}, minimap)
	create("UICorner", { CornerRadius = UDim.new(0, 10) }, clip)
	local miniScale = MINIMAP_SIZE / MINIMAP_STUDS
	miniWorld = create("Frame", {
		Name = "World",
		Size = UDim2.fromOffset(2 * HALF * miniScale, 2 * HALF * miniScale),
		BackgroundTransparency = 1,
	}, clip)
	drawWorld(miniWorld, miniScale, false)
	miniArrow = arrow(clip, 14)
	miniArrow.Position = UDim2.fromScale(0.5, 0.5)
	create("TextLabel", {
		Name = "North",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 2),
		Size = UDim2.fromOffset(20, 16),
		BackgroundTransparency = 1,
		Font = Enum.Font.FredokaOne,
		TextSize = 14,
		TextColor3 = Color3.new(1, 1, 1),
		TextStrokeTransparency = 0.3,
		Text = "N",
		ZIndex = 20,
	}, minimap)
	create("TextLabel", {
		Name = "Hint",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -6, 1, -4),
		Size = UDim2.fromOffset(60, 14),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextSize = 11,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Color3.new(1, 1, 1),
		TextStrokeTransparency = 0.4,
		Text = if UserInputService.TouchEnabled then "Tap: map" else "M: map",
		ZIndex = 20,
	}, minimap)

	-- Full map: centred square, hidden until opened
	fullMap = create("Frame", {
		Name = "FullMap",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(600, 600),
		BackgroundColor3 = PANEL_COLOR,
		Visible = false,
		ZIndex = 1,
	}, gui)
	create("UICorner", { CornerRadius = UDim.new(0, 12) }, fullMap)
	create("UIAspectRatioConstraint", { AspectRatio = 1 }, fullMap)
	local closeButton = create("TextButton", {
		Name = "Close",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -6, 0, 6),
		Size = UDim2.fromOffset(36, 36),
		BackgroundColor3 = Color3.fromRGB(190, 60, 60),
		Font = Enum.Font.FredokaOne,
		TextSize = 20,
		TextColor3 = Color3.new(1, 1, 1),
		Text = "X",
		ZIndex = 30,
	}, fullMap)
	create("UICorner", { CornerRadius = UDim.new(0, 8) }, closeButton)
	closeButton.Activated:Connect(function()
		fullMap.Visible = false
	end)
	minimap.Activated:Connect(function()
		fullMap.Visible = not fullMap.Visible
	end)

	if RunService:IsStudio() then
		debugLabel = create("TextLabel", {
			Name = "Debug",
			Position = UDim2.fromOffset(10, 8),
			Size = UDim2.new(1, -60, 0, 18),
			BackgroundTransparency = 1,
			Font = Enum.Font.Code,
			TextSize = 14,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextColor3 = Color3.new(1, 1, 1),
			TextStrokeTransparency = 0.3,
			Text = "",
			ZIndex = 30,
		}, fullMap)
	end
end

-- The full map is drawn on first open, sized to the screen
local fullScale = 0
local function ensureFullMap()
	local camera = Workspace.CurrentCamera
	local viewport = if camera then camera.ViewportSize else Vector2.new(800, 600)
	local side = math.floor(math.clamp(math.min(viewport.X, viewport.Y) * 0.85, 300, 900))
	local scale = (side - 16) / (2 * HALF)
	if math.abs(scale - fullScale) < 1e-4 and fullWorld then
		return
	end
	fullScale = scale
	fullMap.Size = UDim2.fromOffset(side, side)
	if fullWorld then
		fullWorld:Destroy()
	end
	table.clear(otherDots)
	local world: Frame = create("Frame", {
		Name = "World",
		Position = UDim2.fromOffset(8, 8),
		Size = UDim2.fromOffset(2 * HALF * scale, 2 * HALF * scale),
		BackgroundTransparency = 1,
	}, fullMap)
	drawWorld(world, scale, true)
	fullArrow = arrow(world, 18)
	fullWorld = world
end

local function heading(root: BasePart): number
	local look = root.CFrame.LookVector
	return math.deg(math.atan2(look.X, -look.Z)) -- clockwise from north (-Z)
end

local function ownPlotName(): string?
	local zones = Workspace:FindFirstChild("Zones")
	local garages = zones and zones:FindFirstChild("Garages")
	if not garages then
		return nil
	end
	for _, plot in garages:GetChildren() do
		if plot:GetAttribute("OwnerUserId") == player.UserId then
			return plot.Name
		end
	end
	return nil
end

local lastPlotCheck = 0
local function update()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	local pos = root.Position
	local h = heading(root)

	-- Minimap: move the world so you're in the middle
	local miniScale = MINIMAP_SIZE / MINIMAP_STUDS
	local px, pz = toPixels(pos.X, pos.Z, miniScale)
	local clipSize = MINIMAP_SIZE - 6
	miniWorld.Position = UDim2.fromOffset(clipSize / 2 - px, clipSize / 2 - pz)
	miniArrow.Rotation = h

	if not fullMap.Visible then
		return
	end
	ensureFullMap()
	local world = fullWorld :: Frame
	local fx, fz = toPixels(pos.X, pos.Z, fullScale)
	fullArrow.Position = UDim2.fromOffset(fx, fz)
	fullArrow.Rotation = h

	-- Other players you can see (streamed in)
	for _, other in Players:GetPlayers() do
		if other == player then
			continue
		end
		local otherRoot = other.Character and other.Character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local dot = otherDots[other]
		if otherRoot then
			if not dot then
				dot = create("Frame", {
					Name = `Player_{other.Name}`,
					AnchorPoint = Vector2.new(0.5, 0.5),
					Size = UDim2.fromOffset(10, 10),
					BackgroundColor3 = OTHER_COLOR,
					ZIndex = 9,
				}, world)
				create("UICorner", { CornerRadius = UDim.new(1, 0) }, dot)
				otherDots[other] = dot
			end
			local ox, oz = toPixels(otherRoot.Position.X, otherRoot.Position.Z, fullScale)
			;(dot :: Frame).Position = UDim2.fromOffset(ox, oz)
			;(dot :: Frame).Visible = true
		elseif dot then
			dot.Visible = false
		end
	end

	-- Highlight your plot (checked once a second)
	if os.clock() - lastPlotCheck > 1 then
		lastPlotCheck = os.clock()
		local mine = ownPlotName()
		for _, frame in world:GetChildren() do
			local name = frame:GetAttribute("PlotName")
			if name and frame:IsA("Frame") then
				frame.BackgroundColor3 = if name == mine then OWN_PLOT_COLOR else PLOT_COLOR
			end
		end
	end

	if debugLabel then
		local zone = MapLayout.ZoneAt(pos.X, pos.Z)
		debugLabel.Text = string.format("x %.0f  y %.0f  z %.0f   %s", pos.X, pos.Y, pos.Z, if zone then zone.Name else "open country")
	end
end

function MapController.Init()
	buildGui()
end

function MapController.Start()
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		if input.KeyCode == Enum.KeyCode.M or input.KeyCode == Enum.KeyCode.ButtonSelect then
			fullMap.Visible = not fullMap.Visible
		end
	end)
	Players.PlayerRemoving:Connect(function(other)
		local dot = otherDots[other]
		if dot then
			dot:Destroy()
			otherDots[other] = nil
		end
	end)
	RunService.RenderStepped:Connect(update)
end

return MapController
