--!strict
--[[
  HeavyHaulService
  Purpose:  Spawns heavy wrecks every 10 min and runs the 2-player towing flow (version 1: a bus
            that any two tow trucks can pull). Two players hook up their tow trucks, hold
            "Secure chains" at the same time within 20 studs, and the haul goes to the garage of
            the player who hooked up first. There, both get their own 5-8 part loot roll with
            rarity odds one step better. Hooking needs your tow truck's hitch at the bus's front
            tow point; securing hitches both trucks through TowService, and they pull it home.
  Doc:      Development guideline, section 6.2 Heavy Hauls
  Uses:     DataService, EconomyService, InventoryService, ClientStateService, AnalyticsService, TowService,
            HeavyHaulRules, LootRoll, Progression, RateLimiter, Graybox/HeavyHaulWorld,
            Config/HeavyHauls, Config/Towing, Config/Rarities
  Used by:  HeavyHaulController (client), Remotes.HeavyHaul_*
  Remotes:  HeavyHaul_Status, HeavyHaul_Announced (server -> all), HeavyHaul_RequestStatus.
            Hooking and securing are server-side ProximityPrompt events, so no client remote can
            fake them (section 13).
  Studio:   Workspace/Zones/*/HeavyHaulSpawnPoints (tag: HeavyHaulSpawn); the live haul is
            Workspace/HeavyHauls/HeavyHaul_Bus
  Notes:    The bus is ONE part (Body) with the TowPoint attachment and both prompts at its front.
]]

local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local HeavyHauls = require(Shared.Config.HeavyHauls)
local Towing = require(Shared.Config.Towing)
local Rarities = require(Shared.Config.Rarities)
local Remotes = require(Shared.Remotes)
local Types = require(Shared.Types)
local Lib = script.Parent.Parent.Lib
local HeavyHaulRules = require(Lib.HeavyHaulRules)
local Progression = require(Lib.Progression)
local RateLimiter = require(Lib.RateLimiter)
local HeavyHaulWorld = require(script.Parent.Parent.Graybox.HeavyHaulWorld)

local DataService = require(script.Parent.DataService)
local EconomyService = require(script.Parent.EconomyService)
local InventoryService = require(script.Parent.InventoryService)
local ClientStateService = require(script.Parent.ClientStateService)
local AnalyticsService = require(script.Parent.AnalyticsService)
local TowService = require(script.Parent.TowService)

local SPAWN_TAG = "HeavyHaulSpawn"
local PLOT_TAG = "GaragePlot"
local SEEN_CHECK_SECONDS = 1
local TOW_POINT_NAME = "TowPoint"

type Active = {
	Id: string,
	Haul: HeavyHaulRules.Haul,
	Model: Model,
	Body: BasePart,
	Marker: TextLabel,
	TowPoint: Attachment,
	Home: CFrame, -- where it spawned; it goes back here if it's abandoned
	ZoneName: string,
	AwaySince: number?, -- standing away from Home with nobody hitched (abandon timer)
	Seen: { [Player]: boolean },
}

local rng = Random.new()
local active: Active? = nil
local lastMoveBroadcast = 0

local HeavyHaulService = {}

local function haulType(): HeavyHauls.HaulType
	return HeavyHauls.Types[HeavyHauls.VERSION_1_TYPE]
end

local function registerTow(current: Active)
	local kind = Towing.Kinds[haulType().Id]
	TowService.Register(current.Body, current.TowPoint, {
		RequiredTier = haulType().RequiredTowTruckTier,
		MaxHitches = haulType().HooksNeeded,
		Mass = kind.Mass,
		ButtonHitch = false, -- only Secure chains hitches the bus, never the H button
	})
end

-- Holds the bus still where it is (nobody pulling it)
local function park(current: Active)
	current.Body.Anchored = true
	current.Body.AssemblyLinearVelocity = Vector3.zero
	current.Body.AssemblyAngularVelocity = Vector3.zero
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	return character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
end

local function zoneNameOf(instance: Instance): string
	local zones = Workspace:FindFirstChild("Zones")
	local node: Instance? = instance
	while node and node.Parent ~= zones do
		node = node.Parent
	end
	return if node and zones then node.Name else "the scrapyard"
end

local function plotOf(userId: number): BasePart?
	for _, plot in CollectionService:GetTagged(PLOT_TAG) do
		if plot:IsA("BasePart") and plot:GetAttribute("OwnerUserId") == userId then
			return plot
		end
	end
	return nil
end

local function displayName(userId: number): string
	local player = Players:GetPlayerByUserId(userId)
	return if player then player.DisplayName else "?"
end

function HeavyHaulService.GetStatus(): Types.HaulStatus
	local current = active
	if not current then
		return { Active = false, Hooked = {}, HooksNeeded = haulType().HooksNeeded }
	end
	local hooked = {}
	for _, userId in current.Haul.Hooks do
		table.insert(hooked, displayName(userId))
	end
	local destination = HeavyHaulRules.Destination(current.Haul)
	return {
		Active = true,
		TypeName = haulType().DisplayName,
		Phase = current.Haul.Phase,
		Position = current.Body.Position,
		Hooked = hooked,
		HooksNeeded = HeavyHaulRules.HooksNeeded(current.Haul),
		Destination = if destination then displayName(destination) else nil,
	}
end

-- World marker text + status to every client (section 6.2 step 4: solo players see the tag too)
local function broadcast()
	local status = HeavyHaulService.GetStatus()
	local current = active
	if current then
		local needed = status.HooksNeeded
		if status.Phase == "Towing" then
			current.Marker.Text = `HEAVY HAUL · {status.TypeName}\nOn its way to {status.Destination}'s garage`
		else
			current.Marker.Text =
				`HEAVY HAUL · {status.TypeName}\nNeeds {needed} players · tow trucks {#status.Hooked}/{needed}`
		end
	end
	Remotes.GetEvent(Remotes.Events.HeavyHaul_Status):FireAllClients(status)
end

local function resetToHome(current: Active, reason: string)
	for _, userId in current.Haul.Hooks do
		local player = Players:GetPlayerByUserId(userId)
		if player and reason ~= "" then
			ClientStateService.Toast(player, reason)
		end
	end
	current.Haul = HeavyHaulRules.New(current.Haul.TypeId)
	current.AwaySince = nil
	TowService.Unregister(current.Body) -- unhitches any truck still on it
	park(current)
	current.Model:PivotTo(current.Home)
	registerTow(current)
	broadcast()
end

local function despawn()
	local current = active
	active = nil
	if current then
		TowService.Unregister(current.Body)
		current.Model:Destroy()
	end
	broadcast()
end

-- Section 6.2 step 3: each player gets their own full loot roll
local function giveLoot(player: Player, current: Active)
	local data = DataService.Get(player)
	if not data then
		return
	end
	local allowed: { [string]: boolean } = {}
	for _, vehicleId in Progression.UnlockedVehicles(data) do
		allowed[vehicleId] = true
	end
	local revealed = Remotes.GetEvent(Remotes.Events.Scavenge_PartRevealed)
	local announced = Remotes.GetEvent(Remotes.Events.Scavenge_LegendaryAnnounced)
	local legendaryId = Rarities.List[#Rarities.List].Id
	local scrapCash = 0
	local loot = HeavyHaulRules.RollLoot(rng, allowed)
	for index, part in loot do
		local uid = InventoryService.AddPart(player, part)
		if uid then
			task.delay((index - 1) * 0.6, function()
				revealed:FireClient(player, {
					Uid = uid,
					ItemId = part.ItemId,
					Rarity = part.Rarity,
					Condition = part.Condition,
					HiddenFault = false,
				}, current.Body.Position)
			end)
			if part.Rarity == legendaryId then
				announced:FireAllClients(player.DisplayName, part.ItemId)
				AnalyticsService.LegendaryFound(player, part.ItemId, "HeavyHaul")
			end
		else
			-- GUESS: storage full = the part is scrapped for cash, so a full garage loses nothing
			scrapCash += InventoryService.GetScrapValue(part)
		end
	end
	if scrapCash > 0 then
		EconomyService.AddCash(player, scrapCash, "HeavyHaulScrap")
	end
	local message = `Heavy Haul delivered: {#loot} parts!`
	if scrapCash > 0 then
		message ..= ` Storage full, extras scrapped for ${scrapCash}`
	end
	ClientStateService.Toast(player, message)
	AnalyticsService.CrewHaul(player, current.Id, "HaulDelivered")
end

local function deliver(current: Active)
	print(`[HeavyHaulService] Haul {current.Id} delivered`)
	current.Haul.Phase = "Delivered" -- before Unregister, so onUnhitched ignores the unhitches
	TowService.Unregister(current.Body)
	park(current)
	for _, userId in current.Haul.Hooks do
		local player = Players:GetPlayerByUserId(userId)
		if player then
			giveLoot(player, current)
		end
	end
	task.delay(1, function()
		if active == current then
			despawn()
		end
	end)
end

local function onHook(player: Player)
	local current = active
	local data = DataService.Get(player)
	if not current or not data then
		return
	end
	if current.Haul.Phase == "Waiting" and HeavyHaulRules.IsHooked(current.Haul, player.UserId) then
		-- Using the prompt again unhooks, so nobody can block a tow point by walking away
		HeavyHaulRules.Unhook(current.Haul, player.UserId)
		ClientStateService.Toast(player, "Tow truck unhooked")
		broadcast()
		return
	end
	if TowService.HitchDistance(player, current.Body) > Towing.HITCH_DISTANCE then
		ClientStateService.Toast(player, "Back your tow truck's hitch up to the bus's front tow point")
		return
	end
	local ok, reason = HeavyHaulRules.TryHook(current.Haul, player.UserId, data.TowTruckTier)
	if not ok then
		ClientStateService.Toast(player, reason or "Can't hook up")
		return
	end
	local needed = HeavyHaulRules.HooksNeeded(current.Haul)
	local missing = needed - #current.Haul.Hooks
	ClientStateService.Toast(
		player,
		if missing > 0
			then `Tow truck hooked. Needs {missing} more: invite a friend!`
			else "Both tow trucks hooked. Hold Secure chains together!"
	)
	if not current.Seen[player] then
		current.Seen[player] = true
		AnalyticsService.CrewHaul(player, current.Id, "HeavyHaulSeen")
	end
	broadcast()
end

local function onSecure(player: Player)
	local current = active
	if not current then
		return
	end
	local partnerDistance: number? = nil
	local myRoot = rootOf(player)
	for _, userId in current.Haul.Hooks do
		local partner = Players:GetPlayerByUserId(userId)
		local partnerRoot = partner and partner ~= player and rootOf(partner)
		if myRoot and partnerRoot then
			partnerDistance = (myRoot.Position - partnerRoot.Position).Magnitude
		end
	end
	local ok, reason = HeavyHaulRules.TrySecure(current.Haul, player.UserId, os.clock(), partnerDistance)
	if not ok then
		if reason then
			ClientStateService.Toast(player, reason)
		end
		return
	end
	local destination = HeavyHaulRules.Destination(current.Haul)
	if not destination or not plotOf(destination) then
		resetToHome(current, "No garage to tow it to")
		return
	end
	-- Hitch both trucks. If either can't (moved away, truck put back), nothing stays hitched.
	for _, userId in table.clone(current.Haul.Hooks) do
		local hooked = Players:GetPlayerByUserId(userId)
		local hitched: boolean, why: string? = false, "left the game"
		if hooked then
			hitched, why = TowService.Hitch(hooked, current.Body)
		end
		if not hitched then
			for _, other in table.clone(current.Haul.Hooks) do
				local otherPlayer = Players:GetPlayerByUserId(other)
				if otherPlayer then
					TowService.Unhitch(otherPlayer)
					ClientStateService.Toast(otherPlayer, `Couldn't hitch: {why or "try again"}`)
				end
			end
			HeavyHaulRules.BackToWaiting(current.Haul)
			park(current)
			broadcast()
			return
		end
	end
	current.AwaySince = nil
	for _, userId in current.Haul.Hooks do
		local hooked = Players:GetPlayerByUserId(userId)
		if hooked then
			ClientStateService.Toast(
				hooked,
				`Chains secured! Pull the {haulType().DisplayName} to {displayName(destination)}'s garage together`
			)
			AnalyticsService.CrewHaul(hooked, current.Id, "SecondPlayerJoined")
		end
	end
	broadcast()
end

local function buildModel(home: CFrame): (Model, BasePart, TextLabel, Attachment)
	local spec = haulType()
	local model = Instance.new("Model")
	model.Name = `HeavyHaul_{spec.DisplayName}`
	model.ModelStreamingMode = Enum.ModelStreamingMode.Persistent -- marker visible across the map

	local body = Instance.new("Part")
	body.Name = "Body"
	body.Anchored = true
	body.Size = spec.Size
	body.Color = spec.Color
	body.Material = Enum.Material.CorrodedMetal
	body.CFrame = home
	body.Parent = model
	model.PrimaryPart = body

	-- Front centre (LookVector side), near hitch-ball height: both tow bars connect here, and the
	-- prompts sit here so a driver backing up to it can reach them from the truck.
	local towPoint = Instance.new("Attachment")
	towPoint.Name = TOW_POINT_NAME
	towPoint.Position = Vector3.new(0, -spec.Size.Y / 2 + HeavyHauls.TOW_POINT_HEIGHT, -spec.Size.Z / 2)
	towPoint.Parent = body

	local hook = Instance.new("ProximityPrompt")
	hook.Name = "HookPrompt"
	hook.ActionText = "Hook tow truck"
	hook.ObjectText = `Heavy Haul: {spec.DisplayName}`
	hook.HoldDuration = HeavyHauls.HOOK_HOLD_SECONDS
	hook.MaxActivationDistance = HeavyHauls.PROMPT_DISTANCE
	hook.RequiresLineOfSight = false
	hook.KeyboardKeyCode = Enum.KeyCode.E
	hook.Parent = towPoint

	local secure = Instance.new("ProximityPrompt")
	secure.Name = "SecurePrompt"
	secure.ActionText = "Secure chains"
	secure.ObjectText = "Both players hold together"
	secure.HoldDuration = HeavyHauls.SECURE_HOLD_SECONDS
	secure.MaxActivationDistance = HeavyHauls.PROMPT_DISTANCE
	secure.RequiresLineOfSight = false
	secure.KeyboardKeyCode = Enum.KeyCode.F
	secure.UIOffset = Vector2.new(0, 80) -- so the two prompts don't overlap
	secure.Parent = towPoint

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "HeavyHaulMarker"
	billboard.Size = UDim2.fromOffset(260, 60)
	billboard.StudsOffset = Vector3.new(0, spec.Size.Y / 2 + 4, 0)
	billboard.AlwaysOnTop = true
	billboard.MaxDistance = 2000
	billboard.Parent = body
	local marker = Instance.new("TextLabel")
	marker.Size = UDim2.fromScale(1, 1)
	marker.BackgroundColor3 = Color3.fromRGB(25, 30, 50)
	marker.BackgroundTransparency = 0.2
	marker.TextColor3 = Color3.fromRGB(255, 210, 60)
	marker.Font = Enum.Font.FredokaOne
	marker.TextScaled = true
	marker.Parent = billboard

	return model, body, marker, towPoint
end

local function spawnHaul()
	local points = {}
	for _, point in CollectionService:GetTagged(SPAWN_TAG) do
		if point:IsA("BasePart") then
			table.insert(points, point)
		end
	end
	if #points == 0 then
		warn("[HeavyHaulService] No HeavyHaulSpawn points: skipping spawn")
		return
	end
	local point = points[rng:NextInteger(1, #points)]
	local spec = haulType()
	local top = point.CFrame * CFrame.new(0, point.Size.Y / 2 + spec.Size.Y / 2, 0)

	local folder = Workspace:FindFirstChild("HeavyHauls")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "HeavyHauls"
		folder.Parent = Workspace
	end
	local model, body, marker, towPoint = buildModel(top)
	model.Parent = folder

	local current: Active = {
		Id = HttpService:GenerateGUID(false),
		Haul = HeavyHaulRules.New(spec.Id),
		Model = model,
		Body = body,
		Marker = marker,
		TowPoint = towPoint,
		Home = top,
		ZoneName = zoneNameOf(point),
		AwaySince = nil,
		Seen = {},
	}
	active = current
	registerTow(current)

	local hookPrompt = towPoint:FindFirstChild("HookPrompt") :: ProximityPrompt
	local securePrompt = towPoint:FindFirstChild("SecurePrompt") :: ProximityPrompt
	hookPrompt.Triggered:Connect(function(player)
		if active == current then
			onHook(player)
		end
	end)
	securePrompt.PromptButtonHoldBegan:Connect(function(player)
		if active == current then
			HeavyHaulRules.HoldBegan(current.Haul, player.UserId)
		end
	end)
	securePrompt.PromptButtonHoldEnded:Connect(function(player)
		if active == current then
			HeavyHaulRules.HoldEnded(current.Haul, player.UserId)
		end
	end)
	securePrompt.Triggered:Connect(function(player)
		if active == current then
			onSecure(player)
		end
	end)

	print(`[HeavyHaulService] {spec.DisplayName} spawned in {current.ZoneName}`)
	Remotes.GetEvent(Remotes.Events.HeavyHaul_Announced):FireAllClients(spec.DisplayName, current.ZoneName)
	broadcast()
end

-- Section 6.2 step 1: every 10 minutes. An untouched haul moves to a new spot; one in use stays.
local function onSpawnTimer()
	local current = active
	if current == nil then
		spawnHaul()
	elseif current.Haul.Phase == "Waiting" and #current.Haul.Hooks == 0 then
		despawn()
		spawnHaul()
	end
end

-- Runs every CHECK_INTERVAL: delivery, a lost destination, and the abandon timer.
local function checkTow()
	local current = active
	if not current then
		return
	end
	if current.Haul.Phase == "Waiting" then
		local away = (current.Body.Position - current.Home.Position).Magnitude > 10
		if away and #current.Haul.Hooks == 0 then
			current.AwaySince = current.AwaySince or os.clock()
			if os.clock() - (current.AwaySince :: number) > HeavyHauls.ABANDON_SECONDS then
				resetToHome(current, "")
			end
		else
			current.AwaySince = nil
		end
		return
	end
	if current.Haul.Phase ~= "Towing" then
		return
	end
	local destination = HeavyHaulRules.Destination(current.Haul)
	local plot = destination and plotOf(destination)
	if not plot then
		resetToHome(current, "The garage owner left: the haul went back")
		return
	end
	local busPosition = current.Body.Position
	if current.Body.Position.Y < -60 then
		resetToHome(current, "The haul fell off the world and went back to the yard")
		return
	end
	local flat = Vector3.new(plot.Position.X - busPosition.X, 0, plot.Position.Z - busPosition.Z)
	if flat.Magnitude <= HeavyHauls.ARRIVE_DISTANCE then
		deliver(current)
		broadcast()
		return
	end
	if os.clock() - lastMoveBroadcast > 1 then -- HUD distance stays roughly right while it moves
		lastMoveBroadcast = os.clock()
		broadcast()
	end
end

-- Section 6.2: the tow needs both trucks. If one unhitches (H, truck put back, left the game),
-- the other is unhitched too and the bus waits where it is for both to hook up again.
local function onUnhitched(player: Player, body: BasePart)
	local current = active
	if not current or current.Body ~= body or current.Haul.Phase ~= "Towing" then
		return
	end
	if not HeavyHaulRules.IsHooked(current.Haul, player.UserId) then
		return
	end
	local hooks = table.clone(current.Haul.Hooks)
	HeavyHaulRules.BackToWaiting(current.Haul)
	for _, userId in hooks do
		local other = Players:GetPlayerByUserId(userId)
		if other then
			TowService.Unhitch(other)
			ClientStateService.Toast(other, "A tow truck came off: both hook up and secure the chains again")
		end
	end
	park(current)
	broadcast()
end

local function checkSeen()
	local current = active
	if not current then
		return
	end
	-- GUESS: before securing, a hooked truck that drives off (or is put back) is unhooked again
	if current.Haul.Phase == "Waiting" then
		for _, userId in table.clone(current.Haul.Hooks) do
			local player = Players:GetPlayerByUserId(userId)
			if player and TowService.HitchDistance(player, current.Body) > HeavyHauls.UNHOOK_DISTANCE then
				HeavyHaulRules.Unhook(current.Haul, userId)
				ClientStateService.Toast(player, "Your tow truck moved away: unhooked")
				broadcast()
			end
		end
	end
	for _, player in Players:GetPlayers() do
		local root = rootOf(player)
		if
			not current.Seen[player]
			and root
			and (root.Position - current.Body.Position).Magnitude <= HeavyHauls.SEEN_DISTANCE
		then
			current.Seen[player] = true
			AnalyticsService.CrewHaul(player, current.Id, "HeavyHaulSeen")
		end
	end
end

local function onPlayerRemoving(player: Player)
	local current = active
	if not current then
		return
	end
	current.Seen[player] = nil
	if not HeavyHaulRules.IsHooked(current.Haul, player.UserId) then
		return
	end
	if current.Haul.Phase == "Towing" then
		-- TowService unhitches their truck too; onUnhitched would also catch it
		local hooks = table.clone(current.Haul.Hooks)
		HeavyHaulRules.BackToWaiting(current.Haul)
		for _, userId in hooks do
			local other = Players:GetPlayerByUserId(userId)
			if other and other ~= player then
				TowService.Unhitch(other)
				ClientStateService.Toast(other, `{player.DisplayName} left: find a new partner to tow it`)
			end
		end
		park(current)
		broadcast()
	elseif current.Haul.Phase == "Waiting" then
		HeavyHaulRules.Unhook(current.Haul, player.UserId)
		broadcast()
	end
end

function HeavyHaulService.Init()
	HeavyHaulWorld.Ensure()
end

function HeavyHaulService.Start()
	Remotes.GetFunction(Remotes.Functions.HeavyHaul_RequestStatus).OnServerInvoke = function(player)
		if not RateLimiter.Allow(player, "HeavyHaul_RequestStatus") then
			return nil
		end
		return HeavyHaulService.GetStatus()
	end
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	TowService.OnUnhitched(onUnhitched)
	task.spawn(function()
		while true do
			task.wait(HeavyHauls.CHECK_INTERVAL)
			checkTow()
		end
	end)

	task.spawn(function()
		local firstDelay = if RunService:IsStudio()
			then HeavyHauls.STUDIO_FIRST_SPAWN_DELAY
			else HeavyHauls.FIRST_SPAWN_DELAY
		task.wait(firstDelay)
		onSpawnTimer()
		while true do
			task.wait(HeavyHauls.SPAWN_INTERVAL)
			onSpawnTimer()
		end
	end)
	task.spawn(function()
		while true do
			task.wait(SEEN_CHECK_SECONDS)
			checkSeen()
		end
	end)
end

return HeavyHaulService
