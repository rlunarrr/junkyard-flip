--!strict
--[[
  DriveService
  Purpose:  Test drives (section 4.4 step 4): spawns a drivable car for a FINISHED project, with
            stats calculated on the server from the exact parts fitted (section 4.5), seats the
            owner, hands them network ownership, and cleans the car up again. One car per player.
            Fitting a different part while driving updates the car's stats live.
  Doc:      Development guideline, section 4.4 (Selling, keeping and test drives), 4.5, 13 (Security)
  Uses:     DataService, ClientStateService, RateLimiter, ChassisBuilder, CarVisuals, Models/Assembler, VehicleStats,
            Config/Driving, Config/Vehicles, Config/Tools, Config/Economy
  Used by:  DragStripService, TowService (GetCar, OnDespawn)
            Also spawns the player's tow truck (section 5.4) on the same chassis, with fixed stats.
  Remotes:  Drive_Spawn, Drive_SpawnTruck, Drive_Return, Drive_Flip
  Studio:   Workspace/Vehicles/Car_<UserId>; spawn pads are parts tagged DriveSpawn with a
            PlotName attribute (built by World/ZoneBuilder)
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Driving = require(Shared.Config.Driving)
local Economy = require(Shared.Config.Economy)
local Vehicles = require(Shared.Config.Vehicles)
local Tools = require(Shared.Config.Tools)
local PaintFinish = require(Shared.Models.PaintFinish)
local VehicleStats = require(Shared.VehicleStats)
local Remotes = require(Shared.Remotes)

local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)
local ChassisBuilder = require(script.Parent.Parent.Drive.ChassisBuilder)
local CarVisuals = require(script.Parent.Parent.Drive.CarVisuals)
local Assembler = require(Shared.Models.Assembler)
local DataService = require(script.Parent.DataService)
local ClientStateService = require(script.Parent.ClientStateService)

local SPAWN_TAG = "DriveSpawn"
local PLOT_TAG = "GaragePlot"
local FALLEN_Y = -60

export type Car = {
	Model: Model,
	Body: BasePart,
	Seat: VehicleSeat,
	Kind: string, -- "Project" (test drive) | "Truck" (tow truck)
	ClassId: string, -- Config/Driving.Classes key: vehicle id or tow truck id
	Lift: string?, -- projects only
	Params: VehicleStats.ChassisParams,
	Stats: VehicleStats.Stats,
	EmptySince: number?,
	LastFlip: number,
	Flags: number, -- speed check violations (section 13)
}

local cars: { [Player]: Car } = {}

local DriveService = {}

local function vehiclesFolder(): Folder
	local folder = Workspace:FindFirstChild("Vehicles")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "Vehicles"
		folder.Parent = Workspace
	end
	return folder :: Folder
end

-- Stats for the project on `lift`, straight from saved data. nil if it isn't finished.
local function statsFor(player: Player, lift: string): (VehicleStats.Stats?, VehicleStats.ChassisParams?)
	local data = DataService.Get(player)
	local project = data and data.Projects[lift]
	if not data or not project or not Driving.Classes[project.VehicleId] then
		return nil, nil
	end
	local inventory = data.Inventory
	local stats = VehicleStats.Calculate(project, function(uid)
		return inventory[uid]
	end)
	if not stats.Complete then
		return nil, nil
	end
	return stats, VehicleStats.ToChassis(project.VehicleId, stats)
end

local function setOwner(car: Car, owner: Player?)
	for _, child in car.Model:GetDescendants() do
		if child:IsA("BasePart") and child.AssemblyRootPart == child and child:CanSetNetworkOwnership() then
			child:SetNetworkOwner(owner)
		end
	end
end

-- Empty car: the server owns it, so hold it still. A driver's client overrides the motors locally.
local function setParkingBrake(car: Car, on: boolean)
	local mass = (car.Model:GetAttribute("Mass") :: number?) or 0
	local radius = (car.Model:GetAttribute("WheelRadius") :: number?) or 1
	for _, corner in ChassisBuilder.CORNERS do
		local axle = car.Model:FindFirstChild(`Axle_{corner}`) :: HingeConstraint?
		if axle then
			axle.AngularVelocity = 0
			axle.MotorMaxTorque = if on then mass * Driving.PARKING_BRAKE_DECEL * radius / 4 else 0
		end
	end
end

local function findSpawn(player: Player): CFrame
	local plotName: string? = nil
	for _, plot in CollectionService:GetTagged(PLOT_TAG) do
		if plot:GetAttribute("OwnerUserId") == player.UserId then
			plotName = plot.Name
			break
		end
	end
	for _, pad in CollectionService:GetTagged(SPAWN_TAG) do
		if pad:IsA("BasePart") and pad:GetAttribute("PlotName") == plotName then
			return pad.CFrame * CFrame.new(0, pad.Size.Y / 2, 0)
		end
	end
	-- No pad: put it on the ground in front of the player
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		local look = root.CFrame.LookVector * Vector3.new(1, 0, 1)
		local position = root.Position + look.Unit * 12 - Vector3.new(0, 3, 0)
		return CFrame.lookAt(position, position + look)
	end
	return CFrame.new(0, 2, 0)
end

function DriveService.GetCar(player: Player): Car?
	return cars[player]
end

-- Read-only view for other services; don't edit the table.
function DriveService.GetAllCars(): { [Player]: Car }
	return cars
end

-- Called just before a car is removed (TowService unhitches with this).
local despawnListeners: { (Player, Car) -> () } = {}
function DriveService.OnDespawn(callback: (Player, Car) -> ())
	table.insert(despawnListeners, callback)
end

function DriveService.Despawn(player: Player, message: string?)
	local car = cars[player]
	if not car then
		return
	end
	for _, listener in despawnListeners do
		task.spawn(listener, player, car)
	end
	cars[player] = nil
	car.Model:Destroy()
	if message then
		ClientStateService.Toast(player, message)
	end
end

-- Builds a car of chassis class `classId`, parks it on the player's spawn pad and seats them.
local function spawnVehicle(
	player: Player,
	classId: string,
	kind: string,
	stats: VehicleStats.Stats,
	params: VehicleStats.ChassisParams,
	lift: string?,
	color: Color3?,
	fitted: Assembler.Fitted,
	sockets: { string }?
): Car
	DriveService.Despawn(player)

	local model = ChassisBuilder.Build(classId, player.UserId, findSpawn(player))
	model:SetAttribute("Kind", kind)
	if lift then
		model:SetAttribute("Lift", lift)
	end
	if color then
		(model:FindFirstChild("Body") :: BasePart).Color = color;
		(model:FindFirstChild("Cabin") :: BasePart).Color = color
	end
	ChassisBuilder.Apply(model, params, stats)
	-- Look like the real vehicle: the player's parts, rarity looks and paint (graybox goes invisible)
	CarVisuals.Dress(model, classId, fitted, sockets, color)
	model.Parent = vehiclesFolder()
	ChassisBuilder.Release(model)

	local body = model:FindFirstChild("Body") :: BasePart
	local seat = model:FindFirstChild("DriveSeat") :: VehicleSeat
	local car: Car = {
		Model = model,
		Body = body,
		Seat = seat,
		Kind = kind,
		ClassId = classId,
		Lift = lift,
		Params = params,
		Stats = stats,
		EmptySince = os.clock(),
		LastFlip = 0,
		Flags = 0,
	}
	cars[player] = car
	setParkingBrake(car, true)

	-- Only the owner may drive (co-op passengers come with version 1 seats)
	seat:GetPropertyChangedSignal("Occupant"):Connect(function()
		if cars[player] ~= car then
			return
		end
		local humanoid = seat.Occupant
		local driver = humanoid and Players:GetPlayerFromCharacter(humanoid.Parent)
		if humanoid and driver ~= player then
			humanoid.Sit = false
			local seatWeld = seat:FindFirstChild("SeatWeld")
			if seatWeld then
				seatWeld:Destroy()
			end
			return
		end
		if driver == player then
			car.EmptySince = nil
			setParkingBrake(car, false)
			setOwner(car, player) -- smooth driving (section 4.5); the server still checks speed
		else
			car.EmptySince = os.clock()
			setOwner(car, nil)
			setParkingBrake(car, true)
		end
	end)

	body.AncestryChanged:Connect(function()
		if not body:IsDescendantOf(Workspace) and cars[player] == car then
			DriveService.Despawn(player, "Your vehicle fell off the world. Spawn it again.")
		end
	end)

	-- Put the player straight in the driver's seat
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.Health > 0 then
		seat:Sit(humanoid)
	end
	return car
end

-- Test drive a finished project (section 4.4 step 4).
function DriveService.Spawn(player: Player, lift: string): (boolean, string?)
	local stats, params = statsFor(player, lift)
	if not stats or not params then
		return false, "Fill every socket before driving"
	end
	local data = DataService.Get(player)
	local project = data and data.Projects[lift]
	if not project then
		return false, "No vehicle on that lift"
	end
	local paint = project.Paint and Tools.PaintById[project.Paint]
	local fitted: Assembler.Fitted = {}
	for socket, uid in project.Sockets do
		local part = data and data.Inventory[uid]
		if part then
			fitted[socket] = { ItemId = part.ItemId, Rarity = part.Rarity }
		end
	end
	local car = spawnVehicle(
		player,
		project.VehicleId,
		"Project",
		stats,
		params,
		lift,
		paint and paint.Color,
		fitted,
		Vehicles.ById[project.VehicleId].Sockets
	)
	PaintFinish.Apply(car.Model, project.Paint) -- premium finishes (neon, chrome)
	return true, `Test drive: {Vehicles.ById[project.VehicleId].DisplayName}, class {stats.Class}`
end

-- The player's best tow truck (section 5.4). Trucks have fixed stats (Config/Driving.Trucks).
function DriveService.SpawnTruck(player: Player): (boolean, string?)
	local data = DataService.Get(player)
	if not data then
		return false, "Still loading"
	end
	local truck = Economy.TowTrucks[data.TowTruckTier]
	local fixed = truck and Driving.Trucks[truck.Id]
	if not truck or not fixed or not Driving.Classes[truck.Id] then
		return false, "No tow truck to drive"
	end
	local stats = VehicleStats.FromFixed(fixed)
	local params = VehicleStats.ToChassis(truck.Id, stats)
	local car =
		spawnVehicle(player, truck.Id, "Truck", stats, params, nil, nil, Assembler.DefaultFitted[truck.Id] or {}, nil)
	car.Model:SetAttribute("TowTruckTier", truck.Tier)
	return true, `{truck.Name} ready. Back up to a wreck and press Hitch (H).`
end

function DriveService.Flip(player: Player): (boolean, string?)
	local car = cars[player]
	if not car then
		return false, "You have no car out"
	end
	local now = os.clock()
	if now - car.LastFlip < Driving.FLIP_COOLDOWN_SECONDS then
		return false, "Wait a moment"
	end
	car.LastFlip = now
	local look = car.Body.CFrame.LookVector * Vector3.new(1, 0, 1)
	if look.Magnitude < 0.1 then
		look = Vector3.new(0, 0, -1)
	end
	local position = car.Body.Position + Vector3.new(0, 4, 0)
	setOwner(car, nil)
	car.Model:PivotTo(CFrame.lookAt(position, position + look.Unit))
	for _, child in car.Model:GetDescendants() do
		if child:IsA("BasePart") then
			child.AssemblyLinearVelocity = Vector3.zero
			child.AssemblyAngularVelocity = Vector3.zero
		end
	end
	local occupant = car.Seat.Occupant
	if occupant and Players:GetPlayerFromCharacter(occupant.Parent) == player then
		setOwner(car, player)
	end
	return true
end

-- After any data change: keep the car's stats in step with its parts, or return it to the lift.
local function onDataChanged(player: Player)
	local car = cars[player]
	if not car or not car.Lift then
		return -- tow trucks don't change with data
	end
	local stats, params = statsFor(player, car.Lift)
	if not stats or not params then
		DriveService.Despawn(player, "Test drive ended: the car is back on the lift")
		return
	end
	if
		stats.Overall ~= car.Stats.Overall
		or params.TopSpeed ~= car.Params.TopSpeed
		or params.PeakAccel ~= car.Params.PeakAccel
		or params.TyreFriction ~= car.Params.TyreFriction
		or params.OffroadFriction ~= car.Params.OffroadFriction
		or params.BrakeDecel ~= car.Params.BrakeDecel
	then
		car.Stats, car.Params = stats, params
		ChassisBuilder.Apply(car.Model, params, stats)
	end
end

-- Section 13: the driver simulates the car, so the server checks its speed. Too fast = the server
-- takes the car back for a moment and slows it to the legal limit.
local function checkCars()
	local now = os.clock()
	for player, car in cars do
		if car.EmptySince and now - car.EmptySince > Driving.DESPAWN_EMPTY_SECONDS then
			DriveService.Despawn(player, "Your empty car was returned to the lift")
			continue
		end
		if car.Body.Position.Y < FALLEN_Y then
			DriveService.Despawn(player, "Your car fell off the world. Press Drive to get it back.")
			continue
		end
		local velocity = car.Body.AssemblyLinearVelocity
		local flat = Vector3.new(velocity.X, 0, velocity.Z)
		local limit = car.Params.TopSpeed * Driving.SPEED_TOLERANCE + Driving.SPEED_TOLERANCE_FLAT
		if flat.Magnitude > limit then
			car.Flags += 1
			warn(
				`[DriveService] {player.Name} car at {math.floor(flat.Magnitude)} studs/s, limit {math.floor(limit)} (flag {car.Flags})`
			)
			setOwner(car, nil)
			for _, child in car.Model:GetDescendants() do
				if child:IsA("BasePart") then
					child.AssemblyLinearVelocity = child.AssemblyLinearVelocity * (car.Params.TopSpeed / flat.Magnitude)
				end
			end
			task.delay(1, function()
				local occupant = car.Seat.Occupant
				if cars[player] == car and occupant and Players:GetPlayerFromCharacter(occupant.Parent) == player then
					setOwner(car, player)
				end
			end)
		end
	end
end

local function bindRemote(name: string, handler: (Player, ...any) -> (boolean, string?))
	Remotes.GetFunction(name).OnServerInvoke = function(player: Player, ...)
		if not RateLimiter.Allow(player, name) then
			return false, "Slow down"
		end
		return handler(player, ...)
	end
end

function DriveService.Init()
	vehiclesFolder()
end

function DriveService.Start()
	DataService.OnChanged(onDataChanged)
	Players.PlayerRemoving:Connect(function(player)
		DriveService.Despawn(player)
	end)

	bindRemote(Remotes.Functions.Drive_Spawn, function(player, lift)
		if typeof(lift) ~= "string" then
			return false, "Bad request"
		end
		return DriveService.Spawn(player, lift)
	end)
	bindRemote(Remotes.Functions.Drive_SpawnTruck, function(player)
		return DriveService.SpawnTruck(player)
	end)
	bindRemote(Remotes.Functions.Drive_Return, function(player)
		if not cars[player] then
			return false, "You have no car out"
		end
		DriveService.Despawn(player)
		return true, "Car returned to the lift"
	end)
	bindRemote(Remotes.Functions.Drive_Flip, function(player)
		return DriveService.Flip(player)
	end)

	task.spawn(function()
		while true do
			task.wait(Driving.SPEED_CHECK_INTERVAL)
			checkCars()
		end
	end)
end

return DriveService
