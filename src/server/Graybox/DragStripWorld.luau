--!strict
--[[
  DragStripWorld
  Purpose:  Builds the prototype stage B driving area out of plain parts IF it isn't already in
            Workspace: a service road past the garage plots with one car spawn pad per plot, and a
            2-lane quarter-mile drag strip with staging boxes, a start light tree, a finish line,
            a run-off and a leaderboard. Once you build these by hand (same names, tags and
            attributes), this module does nothing.
  Doc:      Investment (Prototype stage B), section 5.5 (Drag strip), 9 (block out first)
  Uses:     Config/Driving; CollectionService tags GaragePlot (reads), DriveSpawn (adds)
  Used by:  Server bootstrap (after GrayboxWorld, before services start)
  Studio:   Workspace/Zones/DriveArea/{Road_Service, DriveSpawns/DriveSpawn_GaragePlot_NN}
            Workspace/Zones/DragStrip/{StartFrame, Strip, LaneLine_N, StagingBox_N, StartLine,
            FinishLine, LightTree/Light_<lane>_<Amber1|Amber2|Amber3|Green|Red>, Leaderboard}
            StartFrame: invisible part ON the start line, centred between the lanes, facing
            down the strip. DragStripService measures everything from it.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Driving = require(ReplicatedStorage.Shared.Config.Driving)

local DragStripWorld = {}

-- Layout (graybox). Cars face -Z; the strip runs from the end of the service road towards -Z.
local ROAD_X = 250
local ROAD_WIDTH = 34
local ROAD_FROM_Z = 200
local START_LINE_Z = -260
local RUNOFF = 500
local STRIP_WIDTH = 60
local SPAWN_LANE_OFFSET = 8 -- plots west of the road centre use the left lane, east ones the right

local ASPHALT = Color3.fromRGB(60, 60, 65)
local GRASS = Color3.fromRGB(90, 140, 70)
local WHITE = Color3.fromRGB(240, 240, 240)
local LIGHT_OFF = Color3.fromRGB(40, 40, 40)

local function folder(name: string, parent: Instance): Folder
	local existing = parent:FindFirstChild(name)
	if existing then
		return existing :: Folder
	end
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

local function block(name: string, size: Vector3, cframe: CFrame, color: Color3, parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function marker(name: string, size: Vector3, cframe: CFrame, color: Color3, parent: Instance): Part
	local p = block(name, size, cframe, color, parent)
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	return p
end

local function billboard(parent: BasePart, text: string, size: UDim2, offset: Vector3): TextLabel
	local gui = Instance.new("BillboardGui")
	gui.Name = "Billboard"
	gui.Size = size
	gui.StudsOffset = offset
	gui.MaxDistance = 400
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

-- Lateral offset of lane `lane` from the strip centre line.
function DragStripWorld.LaneOffset(lane: number): number
	return (lane - (Driving.DRAG_LANES + 1) / 2) * Driving.DRAG_LANE_WIDTH
end

local function buildServiceRoad(zones: Folder)
	local area = folder("DriveArea", zones)
	if area:FindFirstChild("Road_Service") then
		return
	end
	local length = ROAD_FROM_Z - START_LINE_Z
	block(
		"Road_Service",
		Vector3.new(ROAD_WIDTH, 0.2, length),
		CFrame.new(ROAD_X, 0.1, START_LINE_Z + length / 2),
		ASPHALT,
		area
	)

	local spawns = folder("DriveSpawns", area)
	for _, plot in CollectionService:GetTagged("GaragePlot") do
		if not plot:IsA("BasePart") then
			continue
		end
		local x = ROAD_X + (if plot.Position.X < ROAD_X - 100 then -SPAWN_LANE_OFFSET else SPAWN_LANE_OFFSET)
		local pad = marker(
			`DriveSpawn_{plot.Name}`,
			Vector3.new(8, 0.2, 14),
			CFrame.new(x, 0.25, plot.Position.Z), -- identity rotation = facing -Z, towards the strip
			Color3.fromRGB(90, 200, 90),
			spawns
		)
		pad.Transparency = 0.6
		pad:SetAttribute("PlotName", plot.Name)
		CollectionService:AddTag(pad, "DriveSpawn")
	end
end

local function buildStrip(zones: Folder)
	if zones:FindFirstChild("DragStrip") then
		return
	end
	local strip = folder("DragStrip", zones)
	local length = Driving.DRAG_LENGTH_STUDS
	local start = CFrame.new(ROAD_X, 0, START_LINE_Z) -- facing -Z, down the strip
	local laneSpan = Driving.DRAG_LANES * Driving.DRAG_LANE_WIDTH

	local startFrame = marker("StartFrame", Vector3.new(1, 1, 1), start, WHITE, strip)
	startFrame.Transparency = 1

	-- Ground: grass apron so a car that leaves the tarmac doesn't fall off the world
	local total = length + RUNOFF
	block(
		"Ground_DragStrip",
		Vector3.new(STRIP_WIDTH + 160, 2, total + 40),
		start * CFrame.new(0, -1, -total / 2 + 20),
		GRASS,
		strip
	)
	block("Strip", Vector3.new(STRIP_WIDTH, 0.2, total), start * CFrame.new(0, 0.1, -total / 2), ASPHALT, strip)
	-- Turn-around pad at the end of the run-off
	block("TurnAround", Vector3.new(160, 0.2, 80), start * CFrame.new(0, 0.1, -total - 30), ASPHALT, strip)

	for line = 0, Driving.DRAG_LANES do
		local edge = marker(
			`LaneLine_{line}`,
			Vector3.new(0.4, 0.05, length),
			start * CFrame.new(-laneSpan / 2 + line * Driving.DRAG_LANE_WIDTH, 0.22, -length / 2),
			WHITE,
			strip
		)
		edge.Transparency = 0.3
	end
	for lane = 1, Driving.DRAG_LANES do
		local x = DragStripWorld.LaneOffset(lane)
		local box = marker(
			`StagingBox_{lane}`,
			Vector3.new(Driving.DRAG_LANE_WIDTH - 2, 0.05, Driving.DRAG_STAGE_DEPTH),
			start * CFrame.new(x, 0.23, Driving.DRAG_STAGE_DEPTH / 2),
			Color3.fromRGB(230, 190, 40),
			strip
		)
		box.Transparency = 0.5
	end
	marker("StartLine", Vector3.new(laneSpan, 0.05, 1), start * CFrame.new(0, 0.24, 0), WHITE, strip)
	local finish =
		marker("FinishLine", Vector3.new(laneSpan, 0.05, 2), start * CFrame.new(0, 0.24, -length), WHITE, strip)
	billboard(finish, "FINISH", UDim2.fromOffset(200, 50), Vector3.new(0, 8, 0))

	-- Start light tree between the lanes, just past the start line (the strip's landmark)
	local tree = folder("LightTree", strip)
	block("Pole", Vector3.new(1, 12, 1), start * CFrame.new(0, 6, -3), LIGHT_OFF, tree)
	local lights = { "Amber1", "Amber2", "Amber3", "Green", "Red" }
	for lane = 1, Driving.DRAG_LANES do
		local side = if DragStripWorld.LaneOffset(lane) < 0 then -1 else 1
		for index, name in lights do
			local light = block(
				`Light_{lane}_{name}`,
				Vector3.new(1.4, 1.4, 1),
				start * CFrame.new(side * 1.2, 13 - index * 1.6, -3),
				LIGHT_OFF,
				tree
			)
			light.Material = Enum.Material.Neon
			light.CanCollide = false
		end
	end

	local board =
		block("Leaderboard", Vector3.new(1, 14, 1), start * CFrame.new(-STRIP_WIDTH / 2 - 8, 7, 10), LIGHT_OFF, strip)
	billboard(board, "DRAG STRIP\nNo times yet", UDim2.fromOffset(260, 200), Vector3.new(0, 10, 0))
	local sign = block(
		"Sign_DragStrip",
		Vector3.new(30, 0.5, 4),
		start * CFrame.new(0, 0.3, 40),
		Color3.fromRGB(40, 40, 60),
		strip
	)
	billboard(sign, "DRAG STRIP: stop in a yellow box to stage", UDim2.fromOffset(300, 40), Vector3.new(0, 6, 0))
end

function DragStripWorld.Build()
	local zones = folder("Zones", Workspace)
	buildServiceRoad(zones)
	buildStrip(zones)
end

return DragStripWorld
