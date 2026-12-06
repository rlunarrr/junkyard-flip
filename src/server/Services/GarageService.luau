--!strict
--[[
  GarageService
  Purpose:  Plots, lifts and garage upgrades (Lv 1-5). In the graybox a fixed 5-lift pad stands in
            for build mode: lift N opens at Garage Lv N (costs in Config/Economy.GarageLevels).
            Project cars are boxes (grey hatchback, tan pickup, or their paint colour) whose 6 socket
            cubes take the fitted part's rarity colour.
  Doc:      Development guideline, section 5.1 (plots), 5.2 (Garage levels); Investment (stage A)
  Uses:     DataService, EconomyService, VehicleService, Progression, RateLimiter, Config/Economy,
            Config/Rarities, Config/Vehicles, Config/Tools
  Used by:  nothing
  Remotes:  Garage_Upgrade
  Studio:   Workspace/Zones/Garages (tag: GaragePlot); each owned plot gets a Garage_<UserId> model
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Economy = require(Shared.Config.Economy)
local Rarities = require(Shared.Config.Rarities)
local Vehicles = require(Shared.Config.Vehicles)
local Tools = require(Shared.Config.Tools)
local Remotes = require(Shared.Remotes)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)
local Progression = require(script.Parent.Parent.Lib.Progression)

local GameConfig = require(Shared.Config.Game) :: any
local ProjectCarView = require(script.Parent.Parent.Garage.ProjectCarView)
local MeshLibraryService = require(script.Parent.MeshLibraryService)

local DataService = require(script.Parent.DataService)
local EconomyService = require(script.Parent.EconomyService)
local VehicleService = require(script.Parent.VehicleService)
local AnalyticsService = require(script.Parent.AnalyticsService)

local PLOT_TAG = "GaragePlot"
local GRAYBOX_LIFTS = 5 -- one per garage level; the 60-stud graybox pad fits 3 + 2
local LIFTS_PER_ROW = 3
local LIFT_SPACING = 18 -- x, between lift centres
local ROW_SPACING = 20 -- z, between the two rows
local EMPTY_SOCKET_COLOR = Color3.fromRGB(60, 60, 60)
local LOCKED_LIFT_COLOR = Color3.fromRGB(120, 50, 50)
local OPEN_LIFT_COLOR = Color3.fromRGB(230, 190, 40) -- yellow safety colour
-- Unpainted body colour per vehicle class, so a pickup is easy to tell from a hatchback
local BODY_COLORS: { [string]: Color3 } = {
	car_hatch = Color3.fromRGB(200, 200, 200),
	car_pickup = Color3.fromRGB(190, 160, 110),
}
local DEFAULT_BODY_COLOR = Color3.fromRGB(200, 200, 200)

-- Lift centre relative to the top of the plot: lifts 1-3 in the back row, 4-5 in the front row.
local function liftOffset(lift: number): CFrame
	local row = math.floor((lift - 1) / LIFTS_PER_ROW)
	local column = (lift - 1) % LIFTS_PER_ROW
	local inRow = math.min(LIFTS_PER_ROW, GRAYBOX_LIFTS - row * LIFTS_PER_ROW)
	local x = (column - (inRow - 1) / 2) * LIFT_SPACING
	local z = (row - 0.5) * ROW_SPACING + 2 -- +2 keeps the back row clear of the owner sign
	return CFrame.new(x, 0.3, z)
end

type Garage = { Plot: BasePart, Model: Model }
local garages: { [Player]: Garage } = {}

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

local function buildGarage(player: Player, plot: BasePart): Model
	local model = Instance.new("Model")
	model.Name = `Garage_{player.UserId}`
	local top = plot.CFrame * CFrame.new(0, plot.Size.Y / 2, 0)

	local sign = block(
		"Sign_Owner",
		Vector3.new(10, 0.5, 2),
		top * CFrame.new(0, 0.25, -plot.Size.Z / 2 + 3),
		Color3.fromRGB(40, 40, 60),
		model
	)
	label(sign, "OwnerLabel", `{player.DisplayName}'s Garage`)

	for lift = 1, GRAYBOX_LIFTS do
		local liftCFrame = top * liftOffset(lift)
		local liftPart = block(`Lift_{lift}`, Vector3.new(9, 0.6, 17), liftCFrame, OPEN_LIFT_COLOR, model)
		label(liftPart, "LiftLabel", "")

		local car = Instance.new("Model")
		car.Name = `ProjectCar_Lift_{lift}`
		if GameConfig.MODEL_VIEWS ~= false then
			-- real models: a two-post lift on the pad and the assembled project car (ProjectCarView)
			ProjectCarView.AddLift(model, `LiftModel_{lift}`, liftCFrame * CFrame.new(0, 0.3, 0))
			local liftLabel = liftPart:FindFirstChild("LiftLabel") :: BillboardGui?
			if liftLabel then
				liftLabel.StudsOffset = Vector3.new(0, 11, 0) -- above the lift's overhead bar
			end
			car.Parent = model
			continue
		end
		local body =
			block("Body", Vector3.new(7, 3, 15), liftCFrame * CFrame.new(0, 1.8, 0), Color3.fromRGB(200, 200, 200), car)
		car.PrimaryPart = body
		local sockets = Vehicles.ById[Vehicles.STARTER_VEHICLE_ID].Sockets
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
		car.Parent = model
	end

	model.Parent = plot
	return model
end

-- Set while meshes arrive so every car view rebuilds with the new meshes.
local forceViews = false

function GarageService.Refresh(player: Player)
	local garage = garages[player]
	local data = DataService.Get(player)
	if not garage or not data then
		return
	end
	local lifts = Economy.GarageLevels[data.GarageLevel].Lifts

	for lift = 1, GRAYBOX_LIFTS do
		local liftPart = garage.Model:FindFirstChild(`Lift_{lift}`) :: BasePart?
		local car = garage.Model:FindFirstChild(`ProjectCar_Lift_{lift}`) :: Model?
		if not liftPart or not car then
			continue
		end
		local unlocked = lift <= lifts
		liftPart.Color = if unlocked then OPEN_LIFT_COLOR else LOCKED_LIFT_COLOR

		local project = data.Projects[tostring(lift)]
		if GameConfig.MODEL_VIEWS ~= false then
			local top = garage.Plot.CFrame * CFrame.new(0, garage.Plot.Size.Y / 2, 0) * liftOffset(lift) * CFrame.new(0, 0.3, 0)
			ProjectCarView.Refresh(car, top, project, data, unlocked and project ~= nil, forceViews)
		else
			for _, child in car:GetChildren() do
				if child:IsA("BasePart") then
					child.Transparency = if unlocked and project then 0 else 1
				end
			end
			local body = car:FindFirstChild("Body") :: BasePart?
			if body and project then
				local paint = project.Paint and Tools.PaintById[project.Paint]
				body.Color = if paint then paint.Color else (BODY_COLORS[project.VehicleId] or DEFAULT_BODY_COLOR)
			end
		end

		if not unlocked then
			setLabel(liftPart, "LiftLabel", `Locked: Garage Lv {lift}`)
		elseif project then
			for _, child in car:GetChildren() do
				local socket = string.match(child.Name, "^Socket_(.+)$")
				if socket and child:IsA("BasePart") then
					local uid = project.Sockets[socket]
					local part = uid and data.Inventory[uid]
					local rarity = part and Rarities.ById[part.Rarity]
					child.Color = if rarity then rarity.Color else EMPTY_SOCKET_COLOR
				end
			end
			local price = VehicleService.GetPrice(player, tostring(lift))
			local vehicle = Vehicles.ById[project.VehicleId]
			setLabel(liftPart, "LiftLabel", `{vehicle.DisplayName}  ${price and price.Total or 0}`)
		end
	end
end

local function claimPlot(player: Player)
	if garages[player] then
		return
	end
	for _, plot in CollectionService:GetTagged(PLOT_TAG) do
		if plot:IsA("BasePart") and plot:GetAttribute("OwnerUserId") == nil then
			plot:SetAttribute("OwnerUserId", player.UserId)
			garages[player] = { Plot = plot, Model = buildGarage(player, plot) }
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
	VehicleService.EnsureProjects(player)
	DataService.MarkChanged(player)
	AnalyticsService.Onboarding(player, "FirstUpgrade")
	AnalyticsService.Milestone(player, `Garage Lv {nextLevel.Level}`)
	return true, `Garage Lv {nextLevel.Level}! {nextLevel.Unlocks}`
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
	MeshLibraryService.OnLoaded(function()
		forceViews = true
		for player in garages do
			GarageService.Refresh(player)
		end
		forceViews = false
	end)

	Remotes.GetFunction(Remotes.Functions.Garage_Upgrade).OnServerInvoke = function(player)
		if not RateLimiter.Allow(player, "Garage_Upgrade") then
			return false, "Slow down"
		end
		return GarageService.Upgrade(player)
	end
end

return GarageService
