--!strict
--[[
  ScavengeService
  Purpose:  Scrap piles and wrecks: hold-to-search prompts, per-player cooldowns, loot rolls.
            The server checks distance, cooldown and storage before every roll (section 13).
  Doc:      Development guideline, section 4.1 (Scavenging)
  Uses:     DataService, InventoryService, VehicleService, ClientStateService, LootRoll, Progression, Config/Economy
  Used by:  nothing (driven by ProximityPrompt.Triggered on the server)
  Remotes:  Scavenge_PartRevealed (server -> client)
  Studio:   Any BasePart tagged ScavengeSource with attribute SourceType = "Pile" | "Wreck"
            (wrecks also need VehicleId). Graybox ones live in Workspace/Zones/Scrapyard.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Economy = require(Shared.Config.Economy)
local Vehicles = require(Shared.Config.Vehicles)
local Rarities = require(Shared.Config.Rarities)
local Remotes = require(Shared.Remotes)
local Types = require(Shared.Types)
local LootRoll = require(script.Parent.Parent.Lib.LootRoll)
local Progression = require(script.Parent.Parent.Lib.Progression)

local DataService = require(script.Parent.DataService)
local InventoryService = require(script.Parent.InventoryService)
local VehicleService = require(script.Parent.VehicleService)
local ClientStateService = require(script.Parent.ClientStateService)
local AnalyticsService = require(script.Parent.AnalyticsService)

local TAG = "ScavengeSource"
local DISTANCE_TOLERANCE = 4 -- studs of slack for movement/latency on top of the config distance

local rng = Random.new()
local readyAt: { [Instance]: { [Player]: number } } = {}

local ScavengeService = {}

local function rollPart(player: Player, data: Types.PlayerData, wreckVehicleId: string?): Types.PartInstance
	local missing = VehicleService.GetMissingSockets(player)
	if wreckVehicleId then
		local filtered = {}
		for _, entry in missing do
			if entry.VehicleId == wreckVehicleId then
				table.insert(filtered, entry)
			end
		end
		missing = filtered
	end

	-- First searches: guaranteed Used part for a missing socket (section 4.1 step 6)
	if data.Onboarding.GuaranteedSearchesLeft > 0 and #missing > 0 then
		data.Onboarding.GuaranteedSearchesLeft -= 1
		local entry = missing[1]
		return {
			ItemId = LootRoll.ItemForSocket(rng, entry.VehicleId, entry.Socket),
			Rarity = Rarities.USED,
			Condition = LootRoll.Condition(rng),
			HiddenFault = false,
		}
	end

	local itemId: string
	if #missing > 0 and rng:NextNumber() < Economy.USEFUL_DROP_CHANCE then
		local entry = missing[rng:NextInteger(1, #missing)]
		itemId = LootRoll.ItemForSocket(rng, entry.VehicleId, entry.Socket)
	elseif wreckVehicleId then
		local sockets = Vehicles.ById[wreckVehicleId].Sockets
		itemId = LootRoll.ItemForSocket(rng, wreckVehicleId, sockets[rng:NextInteger(1, #sockets)])
	else
		-- Only classes the player has unlocked, so pickup parts don't clutter a hatchback-only garage
		local allowed: { [string]: boolean } = {}
		for _, vehicleId in Progression.UnlockedVehicles(data) do
			allowed[vehicleId] = true
		end
		itemId = LootRoll.AnyItem(rng, allowed)
	end

	return {
		ItemId = itemId,
		Rarity = LootRoll.Rarity(rng),
		Condition = LootRoll.Condition(rng),
		HiddenFault = false,
	}
end

local function onSearch(player: Player, source: BasePart)
	local data = DataService.Get(player)
	if not data then
		return
	end

	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if
		not root
		or (root.Position - source.Position).Magnitude
			> Economy.MAX_SCAVENGE_DISTANCE + DISTANCE_TOLERANCE + source.Size.Magnitude / 2
	then
		return
	end

	local now = os.clock()
	local perSource = readyAt[source]
	if not perSource then
		perSource = {}
		readyAt[source] = perSource
	end
	local ready = perSource[player]
	if ready and now < ready then
		ClientStateService.Toast(player, `Already searched. Back in {math.ceil(ready - now)} s`)
		return
	end

	local free = InventoryService.FreeSpace(player)
	if free <= 0 then
		ClientStateService.Toast(player, "Storage full: sell, scrap or build more shelves")
		return
	end

	local isWreck = source:GetAttribute("SourceType") == "Wreck"
	local wreckVehicleId = if isWreck then source:GetAttribute("VehicleId") :: string? else nil
	local count = if isWreck then rng:NextInteger(Economy.WRECK_PARTS_MIN, Economy.WRECK_PARTS_MAX) else 1
	count = math.min(count, free)

	local revealed = Remotes.GetEvent(Remotes.Events.Scavenge_PartRevealed)
	local announced = Remotes.GetEvent(Remotes.Events.Scavenge_LegendaryAnnounced)
	local legendaryId = Rarities.List[#Rarities.List].Id
	for index = 1, count do
		local part = rollPart(player, data, wreckVehicleId)
		local uid = InventoryService.AddPart(player, part)
		if uid then
			-- Stagger multi-part wreck reveals so each card is readable
			task.delay((index - 1) * 0.6, function()
				revealed:FireClient(player, {
					Uid = uid,
					ItemId = part.ItemId,
					Rarity = part.Rarity,
					Condition = part.Condition,
					HiddenFault = false,
				}, source.Position)
			end)
			if part.Rarity == legendaryId then
				-- Fixed template, no player-written text (section 6.5)
				announced:FireAllClients(player.DisplayName, part.ItemId)
			end
		end
	end
	AnalyticsService.Onboarding(player, "FirstPileSearched")

	perSource[player] = now
		+ if isWreck then Economy.WRECK_RESPAWN else rng:NextNumber(Economy.PILE_RESPAWN_MIN, Economy.PILE_RESPAWN_MAX)
end

local function setupSource(instance: Instance)
	if not instance:IsA("BasePart") then
		warn(`[ScavengeService] {instance:GetFullName()} is tagged {TAG} but is not a BasePart`)
		return
	end
	local source = instance :: BasePart
	local isWreck = source:GetAttribute("SourceType") == "Wreck"

	local prompt: ProximityPrompt
	local existing = source:FindFirstChildWhichIsA("ProximityPrompt")
	if existing then
		prompt = existing
	else
		prompt = Instance.new("ProximityPrompt")
		prompt.Name = "SearchPrompt"
		prompt.ActionText = "Search"
		prompt.ObjectText = if isWreck then "Wreck" else "Scrap pile"
		prompt.HoldDuration = if isWreck then Economy.WRECK_HOLD_SECONDS else Economy.PILE_HOLD_SECONDS
		prompt.MaxActivationDistance = Economy.MAX_SCAVENGE_DISTANCE + source.Size.Magnitude / 2
		prompt.RequiresLineOfSight = false
		prompt.Parent = source
	end
	prompt.Triggered:Connect(function(player)
		onSearch(player, source)
	end)
end

function ScavengeService.Init() end

function ScavengeService.Start()
	for _, instance in CollectionService:GetTagged(TAG) do
		setupSource(instance)
	end
	CollectionService:GetInstanceAddedSignal(TAG):Connect(setupSource)
	CollectionService:GetInstanceRemovedSignal(TAG):Connect(function(instance)
		readyAt[instance] = nil
	end)
	Players.PlayerRemoving:Connect(function(player)
		for _, perSource in readyAt do
			perSource[player] = nil
		end
	end)
end

return ScavengeService
