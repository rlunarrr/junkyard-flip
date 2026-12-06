--!strict
--[[
  DataService
  Purpose:  Loads and saves player profiles with ProfileStore (session locking, auto-save).
            Owns the data template and migrations. Other services read data through
            DataService.Get(player) and call DataService.MarkChanged(player) after editing it.
  Doc:      Development guideline, section 3 (Saving, Player data shape)
  Uses:     ProfileStore (Wally: ServerStorage/ServerPackages), Config/Game, Config/Economy, BuildRules
  Used by:  Every other service; ClientStateService listens to OnChanged; ReferralService uses
            SendMessage/OnMessage for offline inviter rewards (section 6.3 step 6)
  Notes:    While Config/Game.SAVING_ENABLED is false it uses ProfileStore's Mock store
            (in memory, nothing saved), which is what prototype stage A asks for.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local packages = ServerStorage:FindFirstChild("ServerPackages")
local profileStoreModule = packages and packages:FindFirstChild("ProfileStore")
if not profileStoreModule then
	error(
		"[DataService] ProfileStore is missing. Run `wally install` in the project folder, then restart `rojo serve`."
	)
end
local ProfileStore = require(profileStoreModule :: ModuleScript) :: any
local GameConfig = require(ReplicatedStorage.Shared.Config.Game)
local Economy = require(ReplicatedStorage.Shared.Config.Economy)
local Types = require(ReplicatedStorage.Shared.Types)
local BuildRules = require(ReplicatedStorage.Shared.BuildRules)

local CURRENT_DATA_VERSION = 1

-- Section 3 "Player data shape (version 1)". Never store Instances here.
local TEMPLATE: Types.PlayerData = {
	DataVersion = CURRENT_DATA_VERSION,
	Cash = Economy.STARTING_CASH,
	LifetimeEarned = 0,
	GarageLevel = 1,
	TowTruckTier = 1,
	ZonesUnlocked = { "Scrapyard" },
	Plot = { ActiveLayout = 1, Layouts = {} },
	BuildInventory = {},
	Inventory = {},
	Projects = {},
	KeptVehicles = {},
	Repairs = {},
	Collection = {},
	Passes = {},
	PurchaseIds = {},
	StarterPackBought = false,
	Tickets = { GoldenPile = 0, BarnFindKey = 0 },
	ReferralRewardsThisWeek = 0,
	ReferralWeekStart = 0,
	Referral = { ReferredBy = 0, PlaySeconds = 0, Done = false },
	Vouchers = {},
	RebirthCount = 0,
	Settings = { Music = 0.6, Sfx = 0.8 },
	Onboarding = { GuaranteedSearchesLeft = Economy.GUARANTEED_FIRST_SEARCHES },
}

-- [fromVersion] = function(data) that upgrades data to fromVersion + 1
local MIGRATIONS: { [number]: (any) -> () } = {}

local DataService = {}

local store: any
local profiles: { [Player]: any } = {}
local messageHandlers: { [string]: (Player, any) -> boolean } = {}
local loadedCallbacks: { (Player, Types.PlayerData) -> () } = {}
local changedCallbacks: { (Player) -> () } = {}
local pendingChange: { [Player]: boolean } = {}

local function migrate(data: any)
	while (data.DataVersion or 1) < CURRENT_DATA_VERSION do
		local from = data.DataVersion or 1
		local step = MIGRATIONS[from]
		assert(step, `Missing migration from DataVersion {from}`)
		step(data)
		data.DataVersion = from + 1
	end
end

local function onPlayerAdded(player: Player)
	local profile = store:StartSessionAsync(`Player_{player.UserId}`, {
		Cancel = function()
			return player.Parent ~= Players
		end,
	})

	if profile == nil then
		-- Another server holds the session lock, or Roblox servers are down.
		player:Kick("Could not load your garage. Please rejoin in a minute.")
		return
	end

	profile:AddUserId(player.UserId) -- GDPR
	profile:Reconcile() -- fills fields added to TEMPLATE since this profile was made
	migrate(profile.Data)
	-- A garage with no layout yet gets the starter layout (one lift) before any service sees it,
	-- so the first project and the 60-second first sale work without opening build mode.
	if not BuildRules.GetLayout(profile.Data.Plot) then
		profile.Data.Plot.ActiveLayout = 1
		profile.Data.Plot.Layouts = { BuildRules.StarterLayout(os.time()) }
	end

	profile.OnSessionEnd:Connect(function()
		profiles[player] = nil
		player:Kick("Your garage was opened on another server. Please rejoin.")
	end)

	if player.Parent ~= Players then
		profile:EndSession()
		return
	end

	profiles[player] = profile
	-- Messages other servers queued for this player while they were offline (ProfileStore
	-- MessageAsync). A handler returns true once it has applied the message.
	profile:MessageHandler(function(message: any, processed: () -> ())
		local handler = if typeof(message) == "table" then messageHandlers[message.Type] else nil
		if handler and handler(player, message) then
			processed()
			DataService.MarkChanged(player)
		end
	end)
	for _, callback in loadedCallbacks do
		task.spawn(callback, player, profile.Data)
	end
	DataService.MarkChanged(player)
end

function DataService.Init()
	local realStore = ProfileStore.New(GameConfig.PROFILE_STORE_NAME, TEMPLATE)
	store = if GameConfig.SAVING_ENABLED then realStore else realStore.Mock
	print(`[DataService] Saving {if GameConfig.SAVING_ENABLED then "ON" else "OFF (Mock store)"}`)
end

function DataService.Start()
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(function(player)
		local profile = profiles[player]
		if profile then
			profile:EndSession()
		end
		profiles[player] = nil
		pendingChange[player] = nil
	end)
end

-- Returns the live data table, or nil while the profile is still loading.
function DataService.Get(player: Player): Types.PlayerData?
	local profile = profiles[player]
	return if profile then profile.Data else nil
end

-- Called once per player after their profile loads (and for already-loaded players).
function DataService.OnLoaded(callback: (Player, Types.PlayerData) -> ())
	table.insert(loadedCallbacks, callback)
	for player, profile in profiles do
		task.spawn(callback, player, profile.Data)
	end
end

-- True during a player's very first session (their profile was just created).
function DataService.IsNewProfile(player: Player): boolean
	local profile = profiles[player]
	return profile ~= nil and profile.SessionLoadCount <= 1
end

-- Queues a message on another player's profile, online or not (yields; ProfileStore MessageAsync).
-- It is delivered to the OnMessage handler for message.Type when that profile is next active.
function DataService.SendMessage(userId: number, message: { [string]: any }): boolean
	local ok, result = pcall(function()
		return store:MessageAsync(`Player_{userId}`, message)
	end)
	if not ok then
		warn(`[DataService] MessageAsync to {userId} failed: {result}`)
	end
	return ok and result == true
end

-- Register before players load (in a service's Init). handler returns true when applied.
function DataService.OnMessage(messageType: string, handler: (Player, any) -> boolean)
	messageHandlers[messageType] = handler
end

function DataService.OnChanged(callback: (Player) -> ())
	table.insert(changedCallbacks, callback)
end

-- Coalesces many edits in one frame into one OnChanged call.
function DataService.MarkChanged(player: Player)
	if pendingChange[player] then
		return
	end
	pendingChange[player] = true
	task.defer(function()
		pendingChange[player] = nil
		if profiles[player] then
			for _, callback in changedCallbacks do
				task.spawn(callback, player)
			end
		end
	end)
end

return DataService
