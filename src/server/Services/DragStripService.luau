--!strict
--[[
  DragStripService
  Purpose:  Timed quarter-mile runs (section 4.5 timers, 5.5 Drag strip). A driver stops in a
            lane's yellow staging box, the light tree counts down (3 ambers, green), and the server
            times the run from green to the finish line. Times are checked against the car's ideal
            simulated time (DragSim) and its top speed, so a hacked car can't post a time.
            Keeps each player's best per vehicle model and a server top-5 board for this session.
  Doc:      Development guideline, section 4.5, 5.5, 13 (Security)
  Uses:     DriveService, DragRun, DragSim, DragStripWorld (LaneOffset),
            Config/Driving, Config/Vehicles, Config/Economy
  Used by:  nothing
  Remotes:  Drive_DragUpdate (server -> racer)
  Studio:   Workspace/Zones/DragStrip (StartFrame, LightTree, Leaderboard)
  Notes:    Session-only times in the graybox (no saving). Version 1 stores best times per kept
            vehicle (section 4.5) and adds the weekly leaderboards (section 6).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Driving = require(Shared.Config.Driving)
local Vehicles = require(Shared.Config.Vehicles)
local Economy = require(Shared.Config.Economy)
local DragSim = require(Shared.DragSim)
local Remotes = require(Shared.Remotes)
local Types = require(Shared.Types)

local DragRun = require(script.Parent.Parent.Drive.DragRun)
local DragStripWorld = require(script.Parent.Parent.Graybox.DragStripWorld)
local DriveService = require(script.Parent.DriveService)

local LIGHT_OFF = Color3.fromRGB(40, 40, 40)
local LIGHT_COLORS = {
	Amber = Color3.fromRGB(255, 170, 0),
	Green = Color3.fromRGB(0, 255, 60),
	Red = Color3.fromRGB(255, 30, 30),
}
local LANE_SLACK = 3 -- studs outside the lane before a run counts as "left the lane"
local SHOW_RESULT_SECONDS = 4 -- lights stay on the result this long

type Lane = {
	Index: number,
	Offset: number,
	Player: Player?,
	Run: DragRun.DragRun?,
	LastState: string?,
	LastAmber: number,
	ClearLightsAt: number?,
}

type BoardEntry = { Name: string, Vehicle: string, Class: string, Time: number }

local DragStripService = {}

local startFrame: BasePart? = nil
local lanes: { Lane } = {}
local bests: { [Player]: { [string]: number } } = {}
local board: { BoardEntry } = {}

local function setLights(lane: number, amber: number, green: boolean, red: boolean)
	local tree = startFrame and startFrame.Parent and startFrame.Parent:FindFirstChild("LightTree")
	if not tree then
		return
	end
	for i = 1, 3 do
		local light = tree:FindFirstChild(`Light_{lane}_Amber{i}`) :: BasePart?
		if light then
			light.Color = if i <= amber then LIGHT_COLORS.Amber else LIGHT_OFF
		end
	end
	local greenLight = tree:FindFirstChild(`Light_{lane}_Green`) :: BasePart?
	if greenLight then
		greenLight.Color = if green then LIGHT_COLORS.Green else LIGHT_OFF
	end
	local redLight = tree:FindFirstChild(`Light_{lane}_Red`) :: BasePart?
	if redLight then
		redLight.Color = if red then LIGHT_COLORS.Red else LIGHT_OFF
	end
end

local function renderBoard()
	local strip = startFrame and startFrame.Parent
	local post = strip and strip:FindFirstChild("Leaderboard")
	local gui = post and post:FindFirstChild("Billboard")
	local label = gui and gui:FindFirstChild("Text") :: TextLabel?
	if not label then
		return
	end
	local lines = { "DRAG STRIP · best today" }
	for rank, entry in board do
		table.insert(
			lines,
			string.format("%d. %s  %.2fs  %s (%s)", rank, entry.Name, entry.Time, entry.Vehicle, entry.Class)
		)
	end
	if #board == 0 then
		table.insert(lines, "No times yet")
	end
	label.Text = table.concat(lines, "\n")
end

local function recordBoard(player: Player, vehicleName: string, class: string, time: number)
	for index, entry in board do
		if entry.Name == player.DisplayName then
			if time >= entry.Time then
				return
			end
			table.remove(board, index)
			break
		end
	end
	table.insert(board, { Name = player.DisplayName, Vehicle = vehicleName, Class = class, Time = time })
	table.sort(board, function(a, b)
		return a.Time < b.Time
	end)
	while #board > Driving.DRAG_LEADERBOARD_SIZE do
		table.remove(board)
	end
	renderBoard()
end

-- Project vehicles by their catalogue name, tow trucks by theirs
local function displayNameOf(classId: string): string
	local vehicle = Vehicles.ById[classId]
	if vehicle then
		return vehicle.DisplayName
	end
	for _, truck in Economy.TowTrucks do
		if truck.Id == classId then
			return truck.Name
		end
	end
	return classId
end

local function send(player: Player, update: Types.DragUpdate)
	Remotes.GetEvent(Remotes.Events.Drive_DragUpdate):FireClient(player, update)
end

-- Where the car is relative to the strip: lateral offset, and how far the FRONT is past the start line.
local function measure(car: DriveService.Car): (number, number, number)
	local frame = (startFrame :: BasePart).CFrame
	local localPos = frame:PointToObjectSpace(car.Body.Position)
	local forward = -localPos.Z + car.Body.Size.Z / 2
	local speed = car.Body.AssemblyLinearVelocity:Dot(frame.LookVector)
	return localPos.X, forward, speed
end

local function isDriving(player: Player, car: DriveService.Car): boolean
	local occupant = car.Seat.Occupant
	return occupant ~= nil and Players:GetPlayerFromCharacter(occupant.Parent) == player
end

local function laneOf(player: Player): Lane?
	for _, lane in lanes do
		if lane.Player == player then
			return lane
		end
	end
	return nil
end

local function release(lane: Lane)
	lane.Player = nil
	lane.Run = nil
	lane.LastState = nil
	lane.LastAmber = 0
end

local function finishRun(player: Player, lane: Lane, car: DriveService.Car, run: DragRun.DragRun)
	local update: Types.DragUpdate = { State = run.State, Lane = lane.Index, Amber = 3, Message = run.Reason }
	if run.State == "Finished" then
		local time = run.Time :: number
		local ideal = DragSim.Run(car.Params, Driving.DRAG_LENGTH_STUDS).Time
		local speedLimit = car.Params.TopSpeed * Driving.SPEED_TOLERANCE + Driving.SPEED_TOLERANCE_FLAT
		local counted = time >= ideal * Driving.DRAG_MIN_TIME_FACTOR and run.MaxSpeed <= speedLimit
		update.Time = time
		update.TrapSpeed = run.TrapSpeed
		update.Counted = counted
		if counted then
			local vehicleId = car.Params.VehicleId
			local playerBests = bests[player] or {}
			bests[player] = playerBests
			if not playerBests[vehicleId] or time < playerBests[vehicleId] then
				playerBests[vehicleId] = time
			end
			update.Best = playerBests[vehicleId]
			recordBoard(player, displayNameOf(vehicleId), car.Stats.Class, time)
		else
			warn(
				string.format(
					"[DragStripService] Rejected %s: %.2fs (ideal %.2fs), max speed %.0f",
					player.Name,
					time,
					ideal,
					run.MaxSpeed
				)
			)
			update.Message = "Run not counted"
		end
	end
	send(player, update)
	setLights(lane.Index, if run.State == "Finished" then 3 else 0, run.State == "Finished", run.State ~= "Finished")
	lane.ClearLightsAt = os.clock() + SHOW_RESULT_SECONDS
	release(lane)
end

local function step()
	if not startFrame or not startFrame:IsDescendantOf(Workspace) then
		return
	end
	local now = os.clock()

	for _, lane in lanes do
		if lane.ClearLightsAt and now >= lane.ClearLightsAt and not lane.Player then
			lane.ClearLightsAt = nil
			setLights(lane.Index, 0, false, false)
		end
		local player = lane.Player
		if not player then
			continue
		end
		local run = lane.Run :: DragRun.DragRun
		local car = DriveService.GetCar(player)
		if not car or player.Parent ~= Players then
			if run.State == "Racing" or run.State == "Countdown" then
				run.State = "Aborted"
				run.Reason = "Car returned"
				if car then
					finishRun(player, lane, car, run)
					continue
				end
			end
			release(lane)
			setLights(lane.Index, 0, false, false)
			continue
		end

		local x, forward, speed = measure(car)
		local inLane = isDriving(player, car) and math.abs(x - lane.Offset) <= Driving.DRAG_LANE_WIDTH / 2 + LANE_SLACK
		run:Update(now, forward, speed, inLane)

		-- Still staging but drove away from the box: give the lane back
		if run.State == "Staging" and (not inLane or forward < -Driving.DRAG_STAGE_DEPTH - 10 or forward > 0) then
			send(player, { State = "Left", Lane = lane.Index, Amber = 0 })
			release(lane)
			continue
		end

		if run:IsDone() then
			finishRun(player, lane, car, run)
			continue
		end

		local amber = run:AmberCount(now)
		if run.State ~= lane.LastState or amber ~= lane.LastAmber then
			lane.LastState = run.State
			lane.LastAmber = amber
			setLights(lane.Index, if run.State == "Racing" then 3 else amber, run.State == "Racing", false)
			send(player, { State = run.State, Lane = lane.Index, Amber = amber })
		end
	end

	-- Anyone sitting in a free staging box gets that lane
	for player in pairs(DriveService.GetAllCars()) do
		if laneOf(player) then
			continue
		end
		local car = DriveService.GetCar(player)
		if not car or not isDriving(player, car) then
			continue
		end
		local x, forward = measure(car)
		if forward > 0 or forward < -Driving.DRAG_STAGE_DEPTH then
			continue
		end
		for _, lane in lanes do
			if not lane.Player and math.abs(x - lane.Offset) <= Driving.DRAG_LANE_WIDTH / 2 then
				lane.Player = player
				lane.Run = DragRun.new(Driving.DRAG_LENGTH_STUDS)
				lane.LastState = "Staging"
				lane.LastAmber = 0
				lane.ClearLightsAt = nil
				setLights(lane.Index, 0, false, false)
				send(player, { State = "Staging", Lane = lane.Index, Amber = 0 })
				break
			end
		end
	end
end

function DragStripService.Init()
	for index = 1, Driving.DRAG_LANES do
		table.insert(lanes, { Index = index, Offset = DragStripWorld.LaneOffset(index), LastAmber = 0 })
	end
end

function DragStripService.Start()
	local zones = Workspace:FindFirstChild("Zones")
	local strip = zones and zones:FindFirstChild("DragStrip")
	startFrame = strip and strip:FindFirstChild("StartFrame") :: BasePart?
	if not startFrame then
		warn("[DragStripService] No Workspace/Zones/DragStrip/StartFrame: drag strip timing is off")
		return
	end
	renderBoard()
	Players.PlayerRemoving:Connect(function(player)
		bests[player] = nil
	end)
	RunService.Heartbeat:Connect(step)
end

return DragStripService
