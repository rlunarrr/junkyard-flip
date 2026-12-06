--!strict
--[[
  GarageService
  Purpose:  Plots, project cars and garage upgrades (Lv 1-5). Claims a plot, builds the garage model
            (owner sign, Pieces folder for BuildService, Cars folder) and puts a project car on every
            lift the player placed in build mode. The level sets the plot size and the lift cap
            (Config/Economy.GarageLevels). Project cars are boxes (grey hatchback, tan pickup, or
            their paint colour) whose 6 socket cubes take the fitted part's rarity colour.
  Doc:      Development guideline, section 5.1 (plots), 5.2 (Garage levels), 5.3 (Build mode)
  Uses:     DataService, EconomyService, VehicleService, Progression, BuildRules, RateLimiter,
            Config/Rarities, Config/Vehicles, Config/Tools
  Used by:  BuildService (plot, origin, Pieces folder)
  Remotes:  Garage_Upgrade
  Studio:   Workspace/Zones/Garages (tag: GaragePlot); each owned plot gets a Garage_<UserId> model
            with {Sign_Owner, Pieces/<uid>, Cars/ProjectCar_Lift_<slot>}
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Rarities = require(Shared.Config.Rarities)
local Vehicles = require(Shared.Config.Vehicles)
local Tools = require(Shared.Config.Tools)
local Remotes = require(Shared.Remotes)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)
local Progression = require(script.Parent.Parent.Lib.Progression)
local BuildRules = require(Shared.BuildRules)

-- Optional: the 3D models thread's real project-car view and mesh library. When they're in the
-- place (and Config/Game.MODEL_VIEWS isn't false) they replace the graybox car boxes.
local GameConfig = require(Shared.Config.Game) :: any
local garageLib = script.Parent.Parent:FindFirstChild("Garage")
local viewModule = garageLib and garageLib:FindFirstChild("ProjectCarView")
local ProjectCarView: any = if viewModule and viewModule:IsA("ModuleScript") then require(viewModule) :: any else nil
local meshModule = script.Parent:FindFirstChild("MeshLibraryService")
local MeshLibraryService: any = if meshModule and meshModule:IsA("ModuleScript")
	then require(meshModule) :: any
	else nil
local useViews = ProjectCarView ~= nil and GameConfig.MODEL_VIEWS ~= false
local forceViews = false -- set while new meshes arrive so every car view rebuilds

local DataService = require(script.Parent.DataService)
local EconomyService = require(script.Parent.EconomyService)
local VehicleService = require(script.Parent.VehicleService)
local AnalyticsService = require(script.Parent.AnalyticsService)

local PLOT_TAG = "GaragePlot"
local EMPTY_SOCKET_COLOR = Color3.fromRGB(60, 60, 60)
local CAR_BODY_LIFT = 0.3 -- studs between the floor and the bottom of a project car on a lift
-- Unpainted body colour per vehicle class, so a pickup is easy to tell from a hatchback
local BODY_COLORS: { [string]: Color3 } = {
	car_hatch = Color3.fromRGB(200, 200, 200),
	car_pickup = Color3.fromRGB(190, 160, 110),
}
local DEFAULT_BODY_COLOR = Color3.fromRGB(200, 200, 200)

type Garage = { Plot: BasePart, Model: Model, Cars: Folder, Pieces: Folder }
local garages: { [Player]: Garage } = {}
local claimedCallbacks: { (Player) -> () } = {}

local GarageService = {}

local function block(name: string, size: Vector3, cframe: CFrame, color: Color3, parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.Parent = parent
	return p
end

local function label(parent: BasePart, name: string, text: string)
	local gui = Instance.new("BillboardGui")
	gui.Name = name
	gui.Size = UDim2.fromOffset(220, 40)
	gui.StudsOffset = Vector3.new(0, 4, 0)
	gui.AlwaysOnTop = false
	gui.MaxDistance = 80
	local textLabel = Instance.new("TextLabel")
	textLabel.Name = "Text"
	textLabel.Size = UDim2.fromScale(1, 1)
	textLabel.BackgroundTransparency = 1
	textLabel.TextScaled = true
	textLabel.Font = Enum.Font.FredokaOne
	textLabel.TextColor3 = Color3.new(1, 1, 1)
	textLabel.TextStrokeTransparency = 0.3
	textLabel.Text = text
	textLabel.Parent = gui
	gui.Parent = parent
end

local function setLabel(parent: Instance, name: string, text: string)
	local gui = parent:FindFirstChild(name)
	local textLabel = gui and gui:FindFirstChild("Text") :: TextLabel?
	if textLabel then
		textLabel.Text = text
	end
end

local function folder(name: string, parent: Instance): Folder
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

local function buildGarage(player: Player, plot: BasePart): Garage
	local model = Instance.new("Model")
	model.Name = `Garage_{player.UserId}`
	local top = plot.CFrame * CFrame.new(0, plot.Size.Y / 2, 0)

	-- Just outside the plot's street (-Z) edge, near a corner, so it never blocks building or driving.
	local sign = block(
		"Sign_Owner",
		Vector3.new(10, 0.5, 2),
		top * CFrame.new(-plot.Size.X / 2 + 8, 0.25, -plot.Size.Z / 2 - 1.5),
		Color3.fromRGB(40, 40, 60),
		model
	)
	label(sign, "OwnerLabel", `{player.DisplayName}'s Garage`)

	local garage = {
		Plot = plot,
		Model = model,
		Pieces = folder("Pieces", model), -- BuildService puts placed pieces here, one Model per uid
		Cars = folder("Cars", model), -- project cars, one per active lift slot
	}
	model.Parent = plot
	return garage
end

-- A graybox project car: a body box with 6 socket cubes on top. Pivot = centre of the lift floor.
local function buildCar(slot: string, sockets: { string }): Model
	local car = Instance.new("Model")
	car.Name = `ProjectCar_Lift_{slot}`
	local base = Instance.new("Part")
	base.Name = "Base"
	base.Anchored = true
	base.CanCollide = false
	base.Transparency = 1
	base.Size = Vector3.new(1, 0.2, 1)
	base.CFrame = CFrame.new()
	base.Parent = car
	car.PrimaryPart = base

	local body = block("Body", Vector3.new(7, 3, 15), CFrame.new(0, CAR_BODY_LIFT + 1.5, 0), DEFAULT_BODY_COLOR, car)
	for index, socket in sockets do
		local column = (index - 1) % 3
		local row = math.floor((index - 1) / 3)
		block(
			`Socket_{socket}`,
			Vector3.new(1.8, 1.8, 1.8),
			body.CFrame * CFrame.new((row - 0.5) * 3, 2.4, (column - 1) * 4.5),
			EMPTY_SOCKET_COLOR,
			car
		)
	end
	return car
end

-- World CFrame of plot-local (0, 0, 0): the centre of the plot's top surface.
function GarageService.GetOrigin(player: Player): CFrame?
	local garage = garages[player]
	if not garage then
		return nil
	end
	return garage.Plot.CFrame * CFrame.new(0, garage.Plot.Size.Y / 2, 0)
end

function GarageService.GetPlot(player: Player): BasePart?
	local garage = garages[player]
	return garage and garage.Plot
end

-- The folder placed build pieces live in (BuildService).
function GarageService.GetPiecesFolder(player: Player): Folder?
	local garage = garages[player]
	return garage and garage.Pieces
end

-- Called once a player's plot is claimed and their garage model exists.
function GarageService.OnClaimed(callback: (Player) -> ())
	table.insert(claimedCallbacks, callback)
	for player in garages do
		task.spawn(callback, player)
	end
end

-- Puts a project car on every placed lift and keeps their labels and colours up to date.
function GarageService.Refresh(player: Player)
	local garage = garages[player]
	local data = DataService.Get(player)
	local origin = GarageService.GetOrigin(player)
	if not garage or not data or not origin then
		return
	end
	local layout = BuildRules.GetLayout(data.Plot)
	local liftUids = BuildRules.LiftSlots(layout)
	local active = {}
	for _, slot in VehicleService.ActiveLifts(data) do
		active[slot] = true
	end

	for _, child in garage.Cars:GetChildren() do
		local slot = string.match(child.Name, "^ProjectCar_Lift_(.+)$") or string.match(child.Name, "^Label_Lift_(.+)$")
		if not slot or not active[slot] then
			child:Destroy()
		end
	end

	for slot in active do
		local project = data.Projects[slot]
		local placement = layout and layout.Pieces[liftUids[slot]]
		if not placement then
			continue
		end
		local vehicle = project and Vehicles.ById[project.VehicleId]
		local floor = origin * CFrame.new(placement.X, 0, placement.Z) * CFrame.Angles(0, math.rad(placement.R), 0)

		-- Label above the lift, separate from the car so either car view can be used.
		local labelName = `Label_Lift_{slot}`
		local anchor = garage.Cars:FindFirstChild(labelName) :: BasePart?
		if not anchor then
			local made = block(labelName, Vector3.new(1, 0.2, 1), floor, DEFAULT_BODY_COLOR, garage.Cars)
			made.Transparency = 1
			made.CanCollide = false
			made.CanQuery = false
			label(made, "LiftLabel", "")
			local gui = made:FindFirstChild("LiftLabel") :: BillboardGui
			gui.StudsOffset = Vector3.new(0, 11, 0) -- above the lift's posts
			anchor = made
		end
		local labelPart = anchor :: BasePart
		labelPart.CFrame = floor
		local price = if project then VehicleService.GetPrice(player, slot) else nil
		setLabel(
			labelPart,
			"LiftLabel",
			if project and vehicle
				then `Lift {slot}: {vehicle.DisplayName}  ${price and price.Total or 0}`
				else `Lift {slot}`
		)

		if useViews then
			local holder = garage.Cars:FindFirstChild(`ProjectCar_Lift_{slot}`) :: Model?
			if not holder then
				local made = Instance.new("Model")
				made.Name = `ProjectCar_Lift_{slot}`
				made.Parent = garage.Cars
				holder = made
			end
			ProjectCarView.Refresh(holder, floor, project, data, project ~= nil, forceViews)
			continue
		end

		local sockets = if vehicle then vehicle.Sockets else Vehicles.ById[Vehicles.STARTER_VEHICLE_ID].Sockets
		local car = garage.Cars:FindFirstChild(`ProjectCar_Lift_{slot}`) :: Model?
		if car and car:GetAttribute("VehicleId") ~= (project and project.VehicleId) then
			car:Destroy() -- socket layout differs per vehicle class
			car = nil
		end
		if not car then
			local made = buildCar(slot, sockets)
			made:SetAttribute("VehicleId", project and project.VehicleId)
			made.Parent = garage.Cars
			car = made
		end
		local carModel = car :: Model
		carModel:PivotTo(floor)

		for _, child in carModel:GetChildren() do
			if child:IsA("BasePart") and child.Name ~= "Base" then
				child.Transparency = if project then 0 else 1
			end
		end
		local body = carModel:FindFirstChild("Body") :: BasePart?
		if body and project then
			local paint = project.Paint and Tools.PaintById[project.Paint]
			body.Color = if paint then paint.Color else (BODY_COLORS[project.VehicleId] or DEFAULT_BODY_COLOR)
		end
		if project and vehicle then
			for _, child in carModel:GetChildren() do
				local socket = string.match(child.Name, "^Socket_(.+)$")
				if socket and child:IsA("BasePart") then
					local uid = project.Sockets[socket]
					local part = uid and data.Inventory[uid]
					local rarity = part and Rarities.ById[part.Rarity]
					child.Color = if rarity then rarity.Color else EMPTY_SOCKET_COLOR
				end
			end
		end
	end
end

local function claimPlot(player: Player)
	if garages[player] then
		return
	end
	-- Lowest name first: the map numbers plots closest-to-spawn first (GetTagged order is random).
	local plots = CollectionService:GetTagged(PLOT_TAG)
	table.sort(plots, function(a, b)
		return a.Name < b.Name
	end)
	for _, plot in plots do
		if plot:IsA("BasePart") and plot:GetAttribute("OwnerUserId") == nil then
			plot:SetAttribute("OwnerUserId", player.UserId)
			garages[player] = buildGarage(player, plot)
			for _, callback in claimedCallbacks do
				task.spawn(callback, player)
			end
			GarageService.Refresh(player)
			return
		end
	end
	warn(`[GarageService] No free plot for {player.Name}`)
end

local function releasePlot(player: Player)
	local garage = garages[player]
	if not garage then
		return
	end
	garage.Model:Destroy() -- unload immediately (section 14 step 7)
	garage.Plot:SetAttribute("OwnerUserId", nil)
	garages[player] = nil
end

function GarageService.Upgrade(player: Player): (boolean, string?)
	local data = DataService.Get(player)
	if not data then
		return false, "Still loading"
	end
	local nextLevel, reason = Progression.CheckGarageUpgrade(data)
	if not nextLevel then
		return false, reason
	end
	if not EconomyService.TrySpend(player, nextLevel.Cost, `GarageUpgrade_Lv{nextLevel.Level}`) then
		return false, `Need ${nextLevel.Cost}`
	end
	data.GarageLevel = nextLevel.Level
	VehicleService.EnsureProjects(player) -- a lift may have been waiting for the higher cap
	DataService.MarkChanged(player)
	AnalyticsService.Onboarding(player, "FirstUpgrade")
	AnalyticsService.GarageLevel(player, nextLevel.Level)
	AnalyticsService.Milestone(player, `Garage Lv {nextLevel.Level}`)
	return true, `Garage Lv {nextLevel.Level}! {nextLevel.Unlocks}. Press Build to place the new lift.`
end

function GarageService.Init() end

function GarageService.Start()
	DataService.OnLoaded(function(player)
		claimPlot(player)
	end)
	DataService.OnChanged(function(player)
		GarageService.Refresh(player)
	end)
	Players.PlayerRemoving:Connect(releasePlot)
	if MeshLibraryService and MeshLibraryService.OnLoaded then
		MeshLibraryService.OnLoaded(function()
			forceViews = true
			for player in garages do
				GarageService.Refresh(player)
			end
			forceViews = false
		end)
	end

	Remotes.GetFunction(Remotes.Functions.Garage_Upgrade).OnServerInvoke = function(player)
		if not RateLimiter.Allow(player, "Garage_Upgrade") then
			return false, "Slow down"
		end
		return GarageService.Upgrade(player)
	end
end

return GarageService
