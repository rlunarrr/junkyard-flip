--!strict
--[[
  DriveController
  Purpose:  Everything driving on the client (project cars and tow trucks):
            - Vehicle card: each project's stats as 0-100 bars, overall class (D-S), an estimated
              quarter-mile time, and the Drive button once every socket is filled (section 4.5)
            - Driving: while the local player sits in THEIR car's DriveSeat, reads throttle/steer
              from the VehicleSeat (keyboard, gamepad and mobile thumbstick all work) and runs the
              wheel motors and steering from the stats the server wrote on the car
            - Driving HUD: speed, gear, RPM bar, Flip (R), Hitch (H, tow trucks) and Put away
            - Tyre grip follows the ground under each wheel (Off-road grip stat on dirt, grass, sand)
            - Tow truck button (section 5.4); a hitched load's TowMass is added to the car's mass
            - Drag strip HUD: lights, result and best time
            The server decides stats and times; this only drives the physics it was handed and shows.
  Doc:      Development guideline, section 4.4 step 4, 4.5, 5.5, 10.2 (HUD layout)
  Uses:     StateController, Remotes, VehicleStats, DriveModel, DragSim, Config/Driving,
            Config/Vehicles, Config/Economy, Types
  Used by:  Client bootstrap
  UI:       PlayerGui/DriveHUD/{VehicleCards, Speedo, DragPanel}
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = ReplicatedStorage.Shared
local Driving = require(Shared.Config.Driving)
local Vehicles = require(Shared.Config.Vehicles)
local Economy = require(Shared.Config.Economy)
local VehicleStats = require(Shared.VehicleStats)
local DriveModel = require(Shared.DriveModel)
local DragSim = require(Shared.DragSim)
local Remotes = require(Shared.Remotes)
local Types = require(Shared.Types)
local StateController = require(script.Parent.StateController)

local PANEL_COLOR = Color3.fromRGB(25, 30, 50)
local GREEN = Color3.fromRGB(60, 170, 80)
local BLUE = Color3.fromRGB(60, 110, 200)
local RED = Color3.fromRGB(190, 60, 60)
local BAR_BACK = Color3.fromRGB(55, 60, 80)
local BAR_FILL = Color3.fromRGB(230, 190, 40)
local LIGHT_OFF = Color3.fromRGB(40, 40, 40)
local CLASS_COLORS = {
	D = Color3.fromRGB(150, 150, 150),
	C = Color3.fromRGB(90, 200, 90),
	B = Color3.fromRGB(70, 140, 255),
	A = Color3.fromRGB(170, 90, 255),
	S = Color3.fromRGB(255, 200, 40),
}
local CORNERS = { "FL", "FR", "RL", "RR" }

local player = Players.LocalPlayer

local DriveController = {}

local gui: ScreenGui
local cards: ScrollingFrame
local speedo: Frame
local speedLabel: TextLabel
local gearLabel: TextLabel
local rpmFill: Frame
local hitchButton: TextButton
local dragPanel: Frame
local dragLights: { Frame } = {}
local dragLabel: TextLabel

local function create(className: string, props: { [string]: any }, parent: Instance?): any
	local instance = Instance.new(className)
	for key, value in props do
		(instance :: any)[key] = value
	end
	if className == "Frame" or className == "TextButton" or className == "ScrollingFrame" then
		create("UICorner", { CornerRadius = UDim.new(0, 10) }, instance)
	end
	instance.Parent = parent
	return instance
end

local function text(name: string, value: string, size: number, parent: Instance): TextLabel
	return create("TextLabel", {
		Name = name,
		Text = value,
		TextSize = size,
		Font = Enum.Font.FredokaOne,
		TextColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
		Size = UDim2.new(1, 0, 0, size + 4),
	}, parent)
end

local function button(name: string, label: string, color: Color3, parent: Instance): TextButton
	return create("TextButton", {
		Name = name,
		Text = label,
		TextSize = 16,
		Font = Enum.Font.FredokaOne,
		TextColor3 = Color3.new(1, 1, 1),
		BackgroundColor3 = color,
		AutoButtonColor = true,
		Size = UDim2.new(1, 0, 0, 44), -- 44 px touch target (section 10.1)
	}, parent)
end

local toastFallback: TextLabel? = nil
local function request(remoteName: string, ...: any)
	local args = table.pack(...)
	task.spawn(function()
		local ok, message = Remotes.GetFunction(remoteName):InvokeServer(table.unpack(args, 1, args.n))
		if (message or not ok) and toastFallback then
			toastFallback.Text = message or "Couldn't do that"
			toastFallback.Visible = true
			task.delay(2, function()
				if toastFallback then
					toastFallback.Visible = false
				end
			end)
		end
	end)
end

local function mph(studsPerSecond: number): number
	return math.floor(math.abs(studsPerSecond) * Driving.MPH_PER_STUD_PER_SECOND + 0.5)
end

-- ===== Vehicle cards (stats preview; the server recomputes at spawn) =====

local function statBar(parent: Instance, label: string, value: number, order: number)
	local row = create(
		"Frame",
		{ Name = `Stat_{label}`, BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 16), LayoutOrder = order },
		parent
	)
	local name = text("Name", label, 12, row)
	name.Size = UDim2.new(0.42, 0, 1, 0)
	local back = create("Frame", {
		Name = "Bar",
		BackgroundColor3 = BAR_BACK,
		Position = UDim2.new(0.42, 0, 0.2, 0),
		Size = UDim2.new(0.46, 0, 0.6, 0),
	}, row)
	create("Frame", { Name = "Fill", BackgroundColor3 = BAR_FILL, Size = UDim2.new(value / 100, 0, 1, 0) }, back)
	local number = text("Value", tostring(value), 12, row)
	number.Position = UDim2.new(0.9, 0, 0, 0)
	number.Size = UDim2.new(0.1, 0, 1, 0)
	number.TextXAlignment = Enum.TextXAlignment.Right
end

local function renderCards(state: Types.ClientState)
	for _, child in cards:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	-- Tow truck (section 5.4): always available, best tier the player owns
	local truck = Economy.TowTrucks[state.TowTruckTier]
	if truck and Driving.Classes[truck.Id] then
		local truckButton =
			button("TowTruckButton", `DRIVE TOW TRUCK · {truck.Name}`, Color3.fromRGB(200, 120, 30), cards)
		truckButton.LayoutOrder = 0
		truckButton.Activated:Connect(function()
			request(Remotes.Functions.Drive_SpawnTruck)
		end)
	end

	local partsByUid: { [string]: Types.ClientPart } = {}
	for _, part in state.Parts do
		partsByUid[part.Uid] = part
	end

	for index, project in state.Projects do
		if not Driving.Classes[project.VehicleId] then
			continue
		end
		local stats = VehicleStats.Calculate({ VehicleId = project.VehicleId, Sockets = project.Sockets }, function(uid)
			return partsByUid[uid]
		end)
		local card = create("Frame", {
			Name = `Card_{project.Lift}`,
			BackgroundColor3 = PANEL_COLOR,
			BackgroundTransparency = 0.15,
			AutomaticSize = Enum.AutomaticSize.Y,
			Size = UDim2.new(1, 0, 0, 0),
			LayoutOrder = index,
		}, cards)
		create("UIPadding", {
			PaddingLeft = UDim.new(0, 8),
			PaddingRight = UDim.new(0, 8),
			PaddingTop = UDim.new(0, 6),
			PaddingBottom = UDim.new(0, 6),
		}, card)
		create("UIListLayout", { Padding = UDim.new(0, 2), SortOrder = Enum.SortOrder.LayoutOrder }, card)

		local vehicle = Vehicles.ById[project.VehicleId]
		local title = text(
			"Title",
			`Lift {project.Lift} · {vehicle.DisplayName} · Class {stats.Class} ({stats.Overall})`,
			15,
			card
		)
		title.TextColor3 = CLASS_COLORS[stats.Class] or Color3.new(1, 1, 1)
		title.LayoutOrder = 0
		for order, name in Driving.STAT_NAMES do
			statBar(card, Driving.STAT_LABELS[name], (stats :: any)[name], order)
		end
		if stats.Complete then
			local params = VehicleStats.ToChassis(project.VehicleId, stats)
			local sim = DragSim.Run(params, Driving.DRAG_LENGTH_STUDS)
			local info = text(
				"Estimate",
				string.format(
					"Top %d mph · %d gears · ¼ mile about %.1fs",
					mph(params.TopSpeed),
					stats.Gears,
					sim.Time
				),
				12,
				card
			)
			info.LayoutOrder = 20
			local drive = button(`DriveButton_{project.Lift}`, "DRIVE", BLUE, card)
			drive.LayoutOrder = 21
			drive.Activated:Connect(function()
				request(Remotes.Functions.Drive_Spawn, project.Lift)
			end)
		else
			local info = text("Estimate", "Fill every socket to drive it", 12, card)
			info.LayoutOrder = 20
		end
	end
end

-- ===== Driving =====

type Active = {
	Model: Model,
	Body: BasePart,
	Seat: VehicleSeat,
	Axles: { [string]: HingeConstraint },
	Steers: { HingeConstraint },
	Wheels: { [string]: BasePart },
	WheelFriction: { [string]: number }, -- last friction set per wheel
	NextSurfaceCheck: number,
	Surface: string, -- "Road" | "Loose", for the HUD
}

-- Section 4.5 off-road grip: friction of each wheel follows the ground under it. The driver's
-- client owns the physics, so setting it here is what the simulation uses.
local surfaceParams = RaycastParams.new()
surfaceParams.FilterType = Enum.RaycastFilterType.Exclude
surfaceParams.IgnoreWater = true

local function updateSurfaces(car: Active, params: VehicleStats.ChassisParams, radius: number)
	local now = os.clock()
	if now < car.NextSurfaceCheck then
		return
	end
	car.NextSurfaceCheck = now + Driving.SURFACE_CHECK_INTERVAL
	surfaceParams.FilterDescendantsInstances = { car.Model, player.Character :: Instance }
	local loose = 0
	for corner, wheel in car.Wheels do
		local down = -car.Body.CFrame.UpVector * (radius + 1.5)
		local hit = workspace:Raycast(wheel.Position, down, surfaceParams)
		if not hit then
			continue -- in the air: keep the last value
		end
		local material = hit.Material.Name
		local surface = Driving.SURFACES[material]
		if surface and surface.Kind == "Loose" then
			loose += 1
		end
		local friction = DriveModel.SurfaceFriction(params, material)
		if car.WheelFriction[corner] ~= friction then
			car.WheelFriction[corner] = friction
			local current = wheel.CurrentPhysicalProperties
			wheel.CustomPhysicalProperties = PhysicalProperties.new(current.Density, friction, 0, 100, 1)
		end
	end
	car.Surface = if loose >= 2 then "Loose" else "Road"
end

local active: Active? = nil

local function attr(model: Model, name: string, default: number): number
	local value = model:GetAttribute(name)
	return if typeof(value) == "number" then value else default
end

local function paramsOf(model: Model): VehicleStats.ChassisParams
	return {
		VehicleId = (model:GetAttribute("VehicleId") :: string?) or "",
		TopSpeed = attr(model, "TopSpeed", 60),
		PeakAccel = attr(model, "PeakAccel", 20),
		BrakeDecel = attr(model, "BrakeDecel", 40),
		SteerAngle = attr(model, "SteerAngle", 25),
		TyreFriction = attr(model, "TyreFriction", 1),
		OffroadFriction = attr(model, "OffroadFriction", 0.6),
		SpringStiffnessMult = 1,
		ReverseTopSpeed = attr(model, "ReverseTopSpeed", 20),
		Gears = attr(model, "Gears", 4),
	}
end

local function isDriven(drivenWheels: string, corner: string): boolean
	if drivenWheels == "All" then
		return true
	end
	local front = string.sub(corner, 1, 1) == "F"
	return if drivenWheels == "Front" then front else not front
end

local function driveStep()
	local car = active
	if not car then
		return
	end
	local model = car.Model
	local params = paramsOf(model)
	-- A hitched load adds its share of mass (TowService sets TowMass), so towing is slower
	local mass = attr(model, "Mass", car.Body.AssemblyMass) + attr(model, "TowMass", 0)
	local radius = attr(model, "WheelRadius", 1.4)
	local drivenWheels = (model:GetAttribute("DrivenWheels") :: string?) or "All"
	local drivenCount = 0
	for _, corner in CORNERS do
		if isDriven(drivenWheels, corner) then
			drivenCount += 1
		end
	end

	local throttle = car.Seat.ThrottleFloat
	local steer = car.Seat.SteerFloat
	local speed = car.Body.AssemblyLinearVelocity:Dot(car.Body.CFrame.LookVector) -- + forward
	local gear = DriveModel.GearAt(params, speed)
	local spin = Driving.WHEEL_SPIN_SIGN

	-- Decide what each wheel's motor does this frame
	local driveTorque, driveTarget = 0, 0
	local brakeTorque = 0
	if throttle > 0 and speed > -2 then
		local accel = math.max(gear.DriveAccel - DriveModel.Resistance(speed), 0) * throttle
		driveTorque = mass * accel * radius / math.max(drivenCount, 1)
		driveTarget = spin * params.TopSpeed / radius
	elseif throttle < 0 and speed < 2 then
		local accel = params.PeakAccel * Driving.REVERSE_ACCEL_FRACTION * -throttle
		driveTorque = mass * accel * radius / math.max(drivenCount, 1)
		driveTarget = -spin * params.ReverseTopSpeed / radius
	elseif throttle ~= 0 then
		brakeTorque = mass * params.BrakeDecel * radius / 4 * math.abs(throttle)
	else
		brakeTorque = mass * Driving.COAST_BRAKE_DECEL * radius / 4
	end

	for corner, axle in car.Axles do
		if brakeTorque > 0 then
			axle.AngularVelocity = 0
			axle.MotorMaxTorque = brakeTorque
		elseif isDriven(drivenWheels, corner) then
			axle.AngularVelocity = driveTarget
			axle.MotorMaxTorque = driveTorque
		else
			axle.AngularVelocity = 0
			axle.MotorMaxTorque = 0
		end
	end

	local speedAlpha = math.clamp(math.abs(speed) / params.TopSpeed, 0, 1)
	local angle = params.SteerAngle * (1 - Driving.STEER_SPEED_FALLOFF * speedAlpha)
	for _, hinge in car.Steers do
		hinge.TargetAngle = Driving.STEER_SIGN * steer * angle
	end

	updateSurfaces(car, params, radius)

	if hitchButton.Visible then
		hitchButton.Text = if model:GetAttribute("Towing") == true then "Unhitch (H)" else "Hitch (H)"
	end
	speedLabel.Text = `{mph(speed)} mph`
	gearLabel.Text = (if throttle < 0 and speed < 2 then "R" else `Gear {gear.Gear}`)
		.. (if car.Surface == "Loose" then "  ·  off-road" else "")
	rpmFill.Size = UDim2.new((gear.Rpm - Driving.IDLE_RPM) / (Driving.REDLINE_RPM - Driving.IDLE_RPM), 0, 1, 0)
end

local function stopDriving()
	active = nil
	speedo.Visible = false
	cards.Visible = true
end

local function startDriving(seat: VehicleSeat)
	local model = seat.Parent
	if not model or not model:IsA("Model") or not CollectionService:HasTag(model, "DrivableVehicle") then
		return
	end
	if model:GetAttribute("OwnerUserId") ~= player.UserId then
		return
	end
	local body = model:FindFirstChild("Body") :: BasePart?
	if not body then
		return
	end
	local axles: { [string]: HingeConstraint } = {}
	local steers: { HingeConstraint } = {}
	local wheels: { [string]: BasePart } = {}
	for _, corner in CORNERS do
		local wheel = model:FindFirstChild(`Wheel_{corner}`)
		if wheel and wheel:IsA("BasePart") then
			wheels[corner] = wheel
		end
		local axle = model:FindFirstChild(`Axle_{corner}`)
		if axle and axle:IsA("HingeConstraint") then
			axles[corner] = axle
		end
		local steerHinge = model:FindFirstChild(`Steer_{corner}`)
		if steerHinge and steerHinge:IsA("HingeConstraint") then
			table.insert(steers, steerHinge)
		end
	end
	active = {
		Model = model,
		Body = body,
		Seat = seat,
		Axles = axles,
		Steers = steers,
		Wheels = wheels,
		WheelFriction = {},
		NextSurfaceCheck = 0,
		Surface = "Road",
	}
	hitchButton.Visible = model:GetAttribute("Kind") == "Truck"
	speedo.Visible = true
	cards.Visible = false
end

local function watchCharacter(character: Model)
	local humanoid = character:WaitForChild("Humanoid") :: Humanoid
	humanoid.Seated:Connect(function(seated, seatPart)
		if seated and seatPart and seatPart:IsA("VehicleSeat") then
			startDriving(seatPart)
		else
			stopDriving()
		end
	end)
	humanoid.Died:Connect(stopDriving)
	if humanoid.SeatPart and humanoid.SeatPart:IsA("VehicleSeat") then
		startDriving(humanoid.SeatPart)
	end
end

-- ===== Drag strip HUD =====

local dragToken = 0
local function onDragUpdate(update: Types.DragUpdate)
	dragToken += 1
	local token = dragToken
	dragPanel.Visible = true
	for i = 1, 3 do
		dragLights[i].BackgroundColor3 = if i <= update.Amber then Color3.fromRGB(255, 170, 0) else LIGHT_OFF
	end
	local racingOrDone = update.State == "Racing" or update.State == "Finished"
	dragLights[4].BackgroundColor3 = if racingOrDone then Color3.fromRGB(0, 255, 60) else LIGHT_OFF
	dragLights[5].BackgroundColor3 = if update.State == "Fouled" or update.State == "Aborted"
		then Color3.fromRGB(255, 30, 30)
		else LIGHT_OFF

	local message
	if update.State == "Staging" then
		message = `Lane {update.Lane}: hold still to stage`
	elseif update.State == "Countdown" then
		message = "Get ready…"
	elseif update.State == "Racing" then
		message = "GO GO GO!"
	elseif update.State == "Finished" and update.Time then
		message = string.format("%.2fs  ·  %d mph trap", update.Time, mph(update.TrapSpeed or 0))
		if update.Counted == false then
			message ..= "\nRun not counted"
		elseif update.Best then
			message ..= if math.abs(update.Best - update.Time) < 1e-6
				then "\nNew best!"
				else string.format("\nBest %.2fs", update.Best)
		end
	elseif update.State == "Left" then
		message = "Left the staging box"
	else
		message = update.Message or update.State
	end
	dragLabel.Text = message

	local done = update.State ~= "Staging" and update.State ~= "Countdown" and update.State ~= "Racing"
	if done then
		task.delay(6, function()
			if token == dragToken then
				dragPanel.Visible = false
			end
		end)
	end
end

-- ===== GUI =====

local function buildGui()
	local playerGui = player:WaitForChild("PlayerGui")
	gui = create("ScreenGui", {
		Name = "DriveHUD",
		ResetOnSpawn = false,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, playerGui)

	-- Left column, under UIController's cash panel and Garage/Storage/Upgrades buttons (y 8-310)
	cards = create("ScrollingFrame", {
		Name = "VehicleCards",
		Position = UDim2.fromOffset(8, 320),
		Size = UDim2.new(0, 260, 1, -336),
		BackgroundTransparency = 1,
		ScrollBarThickness = 6,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
	}, gui)
	create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, cards)

	-- Bottom left while driving
	speedo = create("Frame", {
		Name = "Speedo",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 8, 1, -8),
		AutomaticSize = Enum.AutomaticSize.Y,
		Size = UDim2.fromOffset(220, 0),
		BackgroundColor3 = PANEL_COLOR,
		BackgroundTransparency = 0.15,
		Visible = false,
	}, gui)
	create("UIPadding", {
		PaddingLeft = UDim.new(0, 10),
		PaddingRight = UDim.new(0, 10),
		PaddingTop = UDim.new(0, 6),
		PaddingBottom = UDim.new(0, 8),
	}, speedo)
	create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, speedo)
	speedLabel = text("Speed", "0 mph", 30, speedo)
	speedLabel.LayoutOrder = 1
	gearLabel = text("Gear", "Gear 1", 16, speedo)
	gearLabel.LayoutOrder = 2
	local rpmBack = create(
		"Frame",
		{ Name = "Rpm", BackgroundColor3 = BAR_BACK, Size = UDim2.new(1, 0, 0, 8), LayoutOrder = 3 },
		speedo
	)
	rpmFill = create("Frame", { Name = "Fill", BackgroundColor3 = RED, Size = UDim2.new(0, 0, 1, 0) }, rpmBack)
	local flip = button("FlipButton", "Flip car (R)", GREEN, speedo)
	flip.LayoutOrder = 4
	flip.Activated:Connect(function()
		request(Remotes.Functions.Drive_Flip)
	end)
	hitchButton = button("HitchButton", "Hitch (H)", Color3.fromRGB(200, 120, 30), speedo)
	hitchButton.LayoutOrder = 5
	hitchButton.Visible = false
	hitchButton.Activated:Connect(function()
		request(Remotes.Functions.Tow_Hitch)
	end)
	local back = button("ReturnButton", "Put it away", RED, speedo)
	back.LayoutOrder = 6
	back.Activated:Connect(function()
		request(Remotes.Functions.Drive_Return)
	end)

	-- Top centre, below the toast (y 8-48) and the onboarding hint (y 56-96)
	dragPanel = create("Frame", {
		Name = "DragPanel",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 104),
		Size = UDim2.fromOffset(300, 110),
		BackgroundColor3 = PANEL_COLOR,
		BackgroundTransparency = 0.15,
		Visible = false,
	}, gui)
	local lightRow = create("Frame", {
		Name = "Lights",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, 8),
		Size = UDim2.new(1, 0, 0, 30),
	}, dragPanel)
	create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		Padding = UDim.new(0, 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, lightRow)
	for i = 1, 5 do
		local light = create(
			"Frame",
			{ Name = `Light_{i}`, BackgroundColor3 = LIGHT_OFF, Size = UDim2.fromOffset(30, 30), LayoutOrder = i },
			lightRow
		)
		light:FindFirstChildOfClass("UICorner").CornerRadius = UDim.new(1, 0)
		table.insert(dragLights, light)
	end
	dragLabel = text("Status", "", 18, dragPanel)
	dragLabel.Position = UDim2.fromOffset(0, 44)
	dragLabel.Size = UDim2.new(1, 0, 0, 60)
	dragLabel.TextWrapped = true
	dragLabel.TextXAlignment = Enum.TextXAlignment.Center

	toastFallback = text("DriveToast", "", 16, gui)
	local toast = toastFallback :: TextLabel
	toast.AnchorPoint = Vector2.new(0.5, 1)
	toast.Position = UDim2.new(0.5, 0, 1, -90)
	toast.Size = UDim2.fromOffset(320, 30)
	toast.TextXAlignment = Enum.TextXAlignment.Center
	toast.BackgroundTransparency = 0.2
	toast.BackgroundColor3 = PANEL_COLOR
	toast.Visible = false
end

function DriveController.Init()
	buildGui()
end

function DriveController.Start()
	StateController.OnChanged(renderCards)
	Remotes.GetEvent(Remotes.Events.Drive_DragUpdate).OnClientEvent:Connect(onDragUpdate)

	if player.Character then
		task.spawn(watchCharacter, player.Character)
	end
	player.CharacterAdded:Connect(watchCharacter)

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or not active then
			return
		end
		if input.KeyCode == Enum.KeyCode.R then
			request(Remotes.Functions.Drive_Flip)
		elseif input.KeyCode == Enum.KeyCode.H and hitchButton.Visible then
			request(Remotes.Functions.Tow_Hitch)
		end
	end)

	RunService.Heartbeat:Connect(driveStep)
end

return DriveController
