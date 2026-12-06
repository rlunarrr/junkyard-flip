--!strict
--[[
  TowService
  Purpose:  Real towing with drivable tow trucks (section 5.4). A truck backs its hitch ball up to
            a load's TowPoint and hitches: a RodConstraint (tow bar) joins them, the load goes
            unanchored on low friction, and the truck's driver simulates it. Each hitched truck's
            engine feels a share of the load (TowMass attribute, read by DriveController).
            Graybox content: towable wrecks in the scrapyard. Tow one to your garage and it becomes
            the project on your lowest EMPTY lift, with 2-3 random parts already fitted.
            Other systems (the bus Heavy Haul) use the API below: Register, Hitch, Unhitch,
            GetHitched, HitchDistance, OnUnhitched.
  Doc:      Development guideline, section 5.4 (Tow trucks), 6.2 (Heavy Hauls), 13 (Security)
  Uses:     DataService, DriveService, VehicleService, ClientStateService, RateLimiter,
            Progression, TowRules, Config/Towing, Config/Vehicles
  Used by:  HeavyHaulService (bus towing, once merged)
  Remotes:  Tow_Hitch (toggle: hitch the nearest towable, or unhitch)
  Studio:   Workspace/Towables/TowWreck_<VehicleId>_<n> (tag: Towable); spawn markers tagged
            TowWreckSpawn. A load's tow point is an Attachment named TowPoint on its body part.
            Trucks show "Towing" (bool) and "TowMass" (number) attributes while hitched.
  Notes:    A load must be ONE assembly: weld every part to its body. TowService sets its density
            so the whole assembly weighs Mass, and its friction to Config/Towing.TOWED_FRICTION.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Towing = require(Shared.Config.Towing)
local Vehicles = require(Shared.Config.Vehicles)
local Economy = require(Shared.Config.Economy)
local Remotes = require(Shared.Remotes)

local Lib = script.Parent.Parent.Lib
local RateLimiter = require(Lib.RateLimiter)
local Progression = require(Lib.Progression)
local TowRules = require(script.Parent.Parent.Drive.TowRules)

local DataService = require(script.Parent.DataService)
local VehicleService = require(script.Parent.VehicleService)
local ClientStateService = require(script.Parent.ClientStateService)
local DriveService = require(script.Parent.DriveService)

local SPAWN_TAG = "TowWreckSpawn"
local TOWABLE_TAG = "Towable"
local PLOT_TAG = "GaragePlot"
local FALLEN_Y = -60
local NO_ROOM_TOAST_SECONDS = 10

export type Options = {
	RequiredTier: number?, -- default 1 (any tow truck)
	MaxHitches: number?, -- default 1
	Mass: number, -- what the whole load should weigh while towed
	ButtonHitch: boolean?, -- default true: the Hitch (H) button can hitch it. false = only Hitch()
}

type Towable = {
	Body: BasePart,
	TowPoint: Attachment,
	Options: Options,
	Load: TowRules.Load,
	Rods: { [number]: RodConstraint }, -- [userId]
	-- Graybox wrecks only
	IsWreck: boolean,
	VehicleId: string?,
	Home: CFrame?,
	Marker: BasePart?,
	LeftSince: number?,
	LastNoRoomToast: number,
}

local towables: { [BasePart]: Towable } = {}
local hitchedBy: { [Player]: Towable } = {}
local unhitchListeners: { (Player, BasePart) -> () } = {}
local rng = Random.new()

local TowService = {}

local function towablesFolder(): Folder
	local folder = Workspace:FindFirstChild("Towables")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "Towables"
		folder.Parent = Workspace
	end
	return folder :: Folder
end

local function truckOf(player: Player): DriveService.Car?
	local car = DriveService.GetCar(player)
	if car and car.Kind == "Truck" then
		return car
	end
	return nil
end

local function hitchAttachment(car: DriveService.Car): Attachment?
	return car.Body:FindFirstChild("Hitch") :: Attachment?
end

local function plotOf(player: Player): BasePart?
	for _, plot in CollectionService:GetTagged(PLOT_TAG) do
		if plot:IsA("BasePart") and plot:GetAttribute("OwnerUserId") == player.UserId then
			return plot
		end
	end
	return nil
end

-- Every truck hitched to this load feels its share of the mass.
local function refreshTowMass(towable: Towable)
	local share = TowRules.TowMassPerTruck(towable.Options.Mass, #towable.Load.Hitched)
	for _, userId in towable.Load.Hitched do
		local player = Players:GetPlayerByUserId(userId)
		local car = player and truckOf(player)
		if car then
			car.Model:SetAttribute("TowMass", share)
			car.Model:SetAttribute("Towing", true)
		end
	end
end

local function clearTruck(player: Player)
	local car = truckOf(player)
	if car then
		car.Model:SetAttribute("TowMass", 0)
		car.Model:SetAttribute("Towing", false)
	end
end

-- Set the whole load's density so it weighs Options.Mass, on low friction.
local function prepareLoad(towable: Towable)
	local parts = towable.Body:GetConnectedParts(true)
	local volume = 0
	for _, part in parts do
		if part:IsA("BasePart") and not part.Massless then
			volume += part.Size.X * part.Size.Y * part.Size.Z
		end
	end
	local density = math.clamp(towable.Options.Mass / math.max(volume, 1), 0.01, 100)
	for _, part in parts do
		if part:IsA("BasePart") then
			part.CustomPhysicalProperties = PhysicalProperties.new(density, Towing.TOWED_FRICTION, 0, 100, 1)
			part.Anchored = false
		end
	end
end

-- Distance from the player's truck hitch to the load's tow point (math.huge if no truck).
function TowService.HitchDistance(player: Player, body: BasePart): number
	local towable = towables[body]
	local car = truckOf(player)
	local hitch = car and hitchAttachment(car)
	if not towable or not hitch then
		return math.huge
	end
	return (hitch.WorldPosition - towable.TowPoint.WorldPosition).Magnitude
end

function TowService.GetHitched(body: BasePart): { number }
	local towable = towables[body]
	return if towable then table.clone(towable.Load.Hitched) else {}
end

function TowService.IsHitched(player: Player): boolean
	return hitchedBy[player] ~= nil
end

function TowService.OnUnhitched(callback: (Player, BasePart) -> ())
	table.insert(unhitchListeners, callback)
end

-- Makes `body` towable. towPoint: an Attachment on body where the tow bar connects.
function TowService.Register(body: BasePart, towPoint: Attachment, options: Options)
	towables[body] = {
		Body = body,
		TowPoint = towPoint,
		Options = options,
		Load = { RequiredTier = options.RequiredTier or 1, MaxHitches = options.MaxHitches or 1, Hitched = {} },
		Rods = {},
		IsWreck = false,
		LastNoRoomToast = 0,
	}
	CollectionService:AddTag(body, TOWABLE_TAG)
end

function TowService.Unhitch(player: Player)
	local towable = hitchedBy[player]
	if not towable then
		return
	end
	hitchedBy[player] = nil
	local rod = towable.Rods[player.UserId]
	if rod then
		rod:Destroy()
		towable.Rods[player.UserId] = nil
	end
	local index = table.find(towable.Load.Hitched, player.UserId)
	if index then
		table.remove(towable.Load.Hitched, index)
	end
	clearTruck(player)
	refreshTowMass(towable)
	if
		#towable.Load.Hitched == 0
		and towable.Body:IsDescendantOf(Workspace)
		and towable.Body:CanSetNetworkOwnership()
	then
		towable.Body:SetNetworkOwner(nil)
	end
	for _, listener in unhitchListeners do
		task.spawn(listener, player, towable.Body)
	end
end

-- Hitch the player's tow truck to `body`. Checks distance, truck tier and free tow points.
function TowService.Hitch(player: Player, body: BasePart): (boolean, string?)
	local towable = towables[body]
	if not towable then
		return false, "That can't be towed"
	end
	local car = truckOf(player)
	local hitch = car and hitchAttachment(car)
	if not car or not hitch then
		return false, "Drive your tow truck first"
	end
	if hitchedBy[player] then
		return false, "Unhitch your current load first"
	end
	local tier = (car.Model:GetAttribute("TowTruckTier") :: number?) or 1
	local distance = (hitch.WorldPosition - towable.TowPoint.WorldPosition).Magnitude
	local ok, reason = TowRules.CanHitch(towable.Load, player.UserId, tier, distance)
	if not ok then
		return false, reason
	end
	if towable.IsWreck and towable.VehicleId then
		local data = DataService.Get(player)
		local unlocked, why =
			if data then Progression.IsVehicleUnlocked(data, towable.VehicleId) else false, "Still loading"
		if not unlocked then
			return false, why
		end
	end

	if #towable.Load.Hitched == 0 then
		prepareLoad(towable)
	end
	local rod = Instance.new("RodConstraint")
	rod.Name = `TowBar_{player.UserId}`
	rod.Attachment0 = hitch
	rod.Attachment1 = towable.TowPoint
	rod.Length = math.max(distance, Towing.ROD_MIN_LENGTH)
	rod.Thickness = 0.3
	rod.Color = BrickColor.new("Really black")
	rod.Visible = true
	rod.Parent = towable.Body
	towable.Rods[player.UserId] = rod
	table.insert(towable.Load.Hitched, player.UserId)
	hitchedBy[player] = towable
	towable.LeftSince = nil
	refreshTowMass(towable)
	return true, if towable.IsWreck then "Hitched! Tow it to your garage." else "Hitched!"
end

-- Tow_Hitch button: unhitch if towing, else hitch the nearest button-hitchable load in range.
function TowService.Toggle(player: Player): (boolean, string?)
	if hitchedBy[player] then
		TowService.Unhitch(player)
		return true, "Unhitched"
	end
	local car = truckOf(player)
	local hitch = car and hitchAttachment(car)
	if not car or not hitch then
		return false, "Drive your tow truck first"
	end
	local best: BasePart? = nil
	local bestDistance = math.huge
	for body, towable in towables do
		if towable.Options.ButtonHitch ~= false then
			local distance = (hitch.WorldPosition - towable.TowPoint.WorldPosition).Magnitude
			if distance < bestDistance then
				best, bestDistance = body, distance
			end
		end
	end
	if not best or bestDistance > Towing.HITCH_DISTANCE then
		return false, "Back your hitch (rear ball) up to a wreck's tow point"
	end
	return TowService.Hitch(player, best)
end

function TowService.Unregister(body: BasePart)
	local towable = towables[body]
	if not towable then
		return
	end
	for _, userId in table.clone(towable.Load.Hitched) do
		local player = Players:GetPlayerByUserId(userId)
		if player then
			TowService.Unhitch(player)
		end
	end
	towables[body] = nil
	CollectionService:RemoveTag(body, TOWABLE_TAG)
end

-- ===== Graybox towable wrecks =====

local spawnWreck: (BasePart) -> ()

local function wreckLabel(body: BasePart, vehicleId: string)
	local tier = TowRules.TierForVehicle(vehicleId)
	local truck = Economy.TowTrucks[tier]
	local gui = Instance.new("BillboardGui")
	gui.Name = "TowLabel"
	gui.Size = UDim2.fromOffset(220, 44)
	gui.StudsOffset = Vector3.new(0, body.Size.Y / 2 + 2, 0)
	gui.MaxDistance = 120
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.TextScaled = true
	label.Font = Enum.Font.FredokaOne
	label.TextColor3 = Color3.new(1, 1, 1)
	label.TextStrokeTransparency = 0.3
	label.Text = `TOW HOME: {Vehicles.ById[vehicleId].DisplayName}\nneeds {truck and truck.Name or "a tow truck"}`
	label.Parent = gui
	gui.Parent = body
end

spawnWreck = function(marker: BasePart)
	local vehicleId = TowRules.PickWreckVehicle(rng)
	local kind = Towing.Kinds[vehicleId]
	if not kind then
		return
	end
	local home = marker.CFrame * CFrame.new(0, kind.Size.Y / 2, 0)
	local body = Instance.new("Part")
	body.Name = `TowWreck_{vehicleId}_{marker.Name}`
	body.Size = kind.Size
	body.CFrame = home
	body.Color = kind.Color
	body.Material = Enum.Material.CorrodedMetal
	body.Anchored = true
	body.Parent = towablesFolder()
	local towPoint = Instance.new("Attachment")
	towPoint.Name = "TowPoint"
	towPoint.Position = Vector3.new(0, -kind.Size.Y / 2 + 1, -kind.Size.Z / 2) -- low on the front
	towPoint.Parent = body
	local hook = Instance.new("Part")
	hook.Name = "TowEye"
	hook.Shape = Enum.PartType.Ball
	hook.Size = Vector3.new(1, 1, 1)
	hook.Color = Color3.fromRGB(230, 190, 40)
	hook.CanCollide = false
	hook.Massless = true
	hook.CFrame = towPoint.WorldCFrame
	hook.Parent = body
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = body
	weld.Part1 = hook
	weld.Parent = body
	wreckLabel(body, vehicleId)

	TowService.Register(body, towPoint, {
		RequiredTier = TowRules.TierForVehicle(vehicleId),
		MaxHitches = 1,
		Mass = kind.Mass,
	})
	local towable = towables[body]
	towable.IsWreck = true
	towable.VehicleId = vehicleId
	towable.Home = home
	towable.Marker = marker
end

local function removeWreck(towable: Towable, respawn: boolean)
	TowService.Unregister(towable.Body)
	towable.Body:Destroy()
	local marker = towable.Marker
	if respawn and marker then
		task.delay(Towing.WRECK_RESPAWN_SECONDS, function()
			if marker.Parent then
				spawnWreck(marker)
			end
		end)
	end
end

local function resetWreck(towable: Towable)
	local home = towable.Home
	if not home then
		return
	end
	towable.Body.Anchored = true -- welded parts are part of its assembly and follow it
	towable.Body.AssemblyLinearVelocity = Vector3.zero
	towable.Body.AssemblyAngularVelocity = Vector3.zero
	towable.Body.CFrame = home
	towable.LeftSince = nil
end

local function tryDeliver(player: Player, towable: Towable)
	local plot = plotOf(player)
	if not plot or not towable.VehicleId then
		return
	end
	local flat = (towable.Body.Position - plot.Position) * Vector3.new(1, 0, 1)
	if flat.Magnitude > Towing.DELIVER_DISTANCE then
		return
	end
	local data = DataService.Get(player)
	-- Only lifts placed in the garage count (build mode: a picked-up lift's project stays saved)
	local activeProjects = {}
	if data then
		for _, slot in VehicleService.ActiveLifts(data) do
			activeProjects[slot] = data.Projects[slot]
		end
	end
	local lift = data and TowRules.FreeLift(activeProjects)
	if not lift then
		local now = os.clock()
		if now - towable.LastNoRoomToast > NO_ROOM_TOAST_SECONDS then
			towable.LastNoRoomToast = now
			ClientStateService.Toast(player, "No empty lift: sell a car or clear a lift to unload this wreck")
		end
		return
	end
	local partCount = rng:NextInteger(Towing.WRECK_PARTS_MIN, Towing.WRECK_PARTS_MAX)
	if VehicleService.StartProjectFromWreck(player, lift, towable.VehicleId, partCount) then
		ClientStateService.Toast(player, `{Vehicles.ById[towable.VehicleId].DisplayName} unloaded onto lift {lift}!`)
		removeWreck(towable, true)
	end
end

local function check()
	local now = os.clock()
	for _, towable in table.clone(towables) do
		local body = towable.Body
		if not body:IsDescendantOf(Workspace) then
			continue
		end
		if #towable.Load.Hitched > 0 then
			-- The load follows the first truck's physics owner (the driver, or the server)
			local first = Players:GetPlayerByUserId(towable.Load.Hitched[1])
			local car = first and truckOf(first)
			if car and body:CanSetNetworkOwnership() then
				local ok, owner = pcall(function()
					return car.Body:GetNetworkOwner()
				end)
				if ok and body:GetNetworkOwner() ~= owner then
					body:SetNetworkOwner(owner)
				end
			end
			if towable.IsWreck and first then
				tryDeliver(first, towable)
			end
		elseif towable.IsWreck and towable.Home then
			local moved = (body.Position - towable.Home.Position).Magnitude > 5
			if body.Position.Y < FALLEN_Y then
				resetWreck(towable)
			elseif moved then
				local leftSince = towable.LeftSince or now
				towable.LeftSince = leftSince
				if now - leftSince > Towing.WRECK_ABANDON_SECONDS then
					resetWreck(towable)
				end
			else
				towable.LeftSince = nil
			end
		end
	end
end

function TowService.Init()
	towablesFolder()
end

function TowService.Start()
	DriveService.OnDespawn(function(player)
		TowService.Unhitch(player)
	end)
	Players.PlayerRemoving:Connect(function(player)
		TowService.Unhitch(player)
	end)

	Remotes.GetFunction(Remotes.Functions.Tow_Hitch).OnServerInvoke = function(player)
		if not RateLimiter.Allow(player, "Tow_Hitch") then
			return false, "Slow down"
		end
		return TowService.Toggle(player)
	end

	for _, marker in CollectionService:GetTagged(SPAWN_TAG) do
		if marker:IsA("BasePart") then
			spawnWreck(marker)
		end
	end

	task.spawn(function()
		while true do
			task.wait(Towing.CHECK_INTERVAL)
			check()
		end
	end)
end

return TowService
