--!strict
--[[
  DataService
  Purpose:  Loads and saves player profiles with ProfileStore (session locking, auto-save, saves on
            leave and on server shutdown). Runs every profile through DataSchema on load
            (migrations, template fill, repair), handles load failures safely, keeps lifetime
            Stats, and processes developer product receipts exactly once. Other services read
            data through DataService.Get(player) and call DataService.MarkChanged(player) after
            editing it.
  Doc:      Development guideline, section 3 (Saving, Player data shape), 12.2 (receipts)
  Uses:     ProfileStore (Wally: ServerStorage/ServerPackages), Lib/DataSchema, Config/Game, BuildRules
  Used by:  Every other service; ClientStateService listens to OnChanged; ReferralService uses
            SendMessage/OnMessage for offline inviter rewards (section 6.3 step 6); ShopService
            uses WaitForProfile/ProcessPurchase/IsDataSafe; AnalyticsService listens to OnDataEvent
  Studio:   DataStore named Config/Game.PROFILE_STORE_NAME. Needs "Enable Studio Access to API
            Services" in Studio, and a published place (section 3 rule 5).
  Notes:    Player attribute DataStatus = "Loading" | "Ready" | "Failed" (DataStatusController
            shows the loading / failed screen). Config/Game.SAVING_ENABLED = false, or
            USE_MOCK_STORE_IN_STUDIO in Studio, swaps to ProfileStore's in-memory Mock store.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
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
local Types = require(ReplicatedStorage.Shared.Types)
local BuildRules = require(ReplicatedStorage.Shared.BuildRules)
local DataSchema = require(script.Parent.Parent.Lib.DataSchema)

local STATUS_ATTRIBUTE = "DataStatus"
local PURCHASE_SAVE_RETRY_SECONDS = 10

local DataService = {}

-- Event names passed to OnDataEvent callbacks (AnalyticsService logs them):
--   "LoadFailed"   fields { Reason: string }
--   "Repaired"     fields { Count: number, Fields: string }
--   "Purchase"     fields { ProductKey: string, Robux: number, First: boolean }
export type DataEvent = "LoadFailed" | "Repaired" | "Purchase"

local store: any
local usingMock = false
local profiles: { [Player]: any } = {}
local failed: { [Player]: boolean } = {}
local sessionStart: { [Player]: number } = {}
local messageHandlers: { [string]: (Player, any) -> boolean } = {}
local loadedCallbacks: { (Player, Types.PlayerData) -> () } = {}
local changedCallbacks: { (Player) -> () } = {}
local eventCallbacks: { (Player, string, { [string]: any }) -> () } = {}
local pendingChange: { [Player]: boolean } = {}

local function fireEvent(player: Player, name: DataEvent, fields: { [string]: any })
	for _, callback in eventCallbacks do
		task.spawn(callback, player, name, fields)
	end
end

local function setStatus(player: Player, status: string)
	if player.Parent == Players then
		player:SetAttribute(STATUS_ATTRIBUTE, status)
	end
end

local function fail(player: Player, reason: string, kickMessage: string)
	warn(`[DataService] {player.Name} ({player.UserId}): {reason}`)
	failed[player] = true
	setStatus(player, "Failed")
	fireEvent(player, "LoadFailed", { Reason = reason })
	-- A moment for the client to show the failed screen and for analytics to flush
	task.delay(GameConfig.DATA_FAIL_KICK_DELAY, function()
		if player.Parent == Players then
			player:Kick(kickMessage)
		end
	end)
end

-- Adds this session's play time to the lifetime counter (called on leave and before saves).
local function flushPlayTime(player: Player, data: Types.PlayerData)
	local started = sessionStart[player]
	if started then
		local now = os.clock()
		data.Stats.PlaySeconds += math.floor(now - started)
		sessionStart[player] = now - (now - started) % 1
	end
end

local function onPlayerAdded(player: Player)
	setStatus(player, "Loading")
	local started = os.clock()
	local profile = store:StartSessionAsync(`Player_{player.UserId}`, {
		-- Stop trying when the player leaves, or after the timeout (DataStores down, or another
		-- server refuses to release the session lock).
		Cancel = function()
			return player.Parent ~= Players or os.clock() - started > GameConfig.DATA_LOAD_TIMEOUT
		end,
	})

	if profile == nil then
		if player.Parent == Players then
			fail(
				player,
				"profile did not load in time",
				"We couldn't load your garage (Roblox saving may be busy). Your progress is safe. Please rejoin in a minute."
			)
		end
		return
	end

	-- Never play on data this server can't understand: a newer DataVersion means an updated
	-- server saved it, and writing it back from this old server could lose fields.
	local ok, reason = DataSchema.Migrate(profile.Data)
	if not ok then
		profile:EndSession()
		fail(
			player,
			`migration refused: {reason}`,
			"Junkyard Flip was just updated. Please rejoin to get the new version."
		)
		return
	end

	profile:AddUserId(player.UserId) -- GDPR erasure requests find the key by user id
	DataSchema.Reconcile(profile.Data, DataSchema.Template()) -- fields added since this profile was made
	local data = profile.Data :: Types.PlayerData
	local fixes = DataSchema.Repair(data)
	if #fixes > 0 then
		warn(`[DataService] Repaired {player.Name}'s data: {table.concat(fixes, ", ")}`)
		-- Analytics gets only the top-level field names (few distinct values; no part uids)
		local kinds: { string } = {}
		for _, fix in fixes do
			local kind = string.match(fix, "^[^%.]+") or fix
			if not table.find(kinds, kind) then
				table.insert(kinds, kind)
			end
		end
		table.sort(kinds)
		fireEvent(player, "Repaired", { Count = #fixes, Fields = table.concat(kinds, ",") })
	end

	-- A garage with no layout yet gets the starter layout (one lift) before any service sees it,
	-- so the first project and the 60-second first sale work without opening build mode.
	if not BuildRules.GetLayout(data.Plot) then
		data.Plot.ActiveLayout = 1
		data.Plot.Layouts = { BuildRules.StarterLayout(os.time()) }
	end

	local now = os.time()
	if data.Stats.FirstJoinAt == 0 then
		data.Stats.FirstJoinAt = now
	end
	data.Stats.LastJoinAt = now
	data.Stats.Sessions += 1

	profile.OnSessionEnd:Connect(function()
		profiles[player] = nil
		if player.Parent == Players then
			player:Kick("Your garage was opened on another server. Please rejoin.")
		end
	end)
	profile.OnSave:Connect(function()
		if profiles[player] == profile then
			flushPlayTime(player, profile.Data)
		end
	end)

	if player.Parent ~= Players then
		profile:EndSession()
		return
	end

	profiles[player] = profile
	sessionStart[player] = os.clock()
	-- Messages other servers queued for this player while they were offline (ProfileStore
	-- MessageAsync). A handler returns true once it has applied the message.
	profile:MessageHandler(function(message: any, processed: () -> ())
		local handler = if typeof(message) == "table" then messageHandlers[message.Type] else nil
		if handler and handler(player, message) then
			processed()
			DataService.MarkChanged(player)
		end
	end)
	setStatus(player, "Ready")
	print(
		`[DataService] Loaded {player.Name} (session {data.Stats.Sessions}, data v{data.DataVersion}) in {math.floor(
			(os.clock() - started) * 10
		) / 10} s`
	)
	for _, callback in loadedCallbacks do
		task.spawn(callback, player, data)
	end
	DataService.MarkChanged(player)
end

function DataService.Init()
	local realStore = ProfileStore.New(GameConfig.PROFILE_STORE_NAME, DataSchema.Template())
	usingMock = not GameConfig.SAVING_ENABLED or (RunService:IsStudio() and GameConfig.USE_MOCK_STORE_IN_STUDIO)
	store = if usingMock then realStore.Mock else realStore
	print(
		`[DataService] Saving {if usingMock
			then "OFF (Mock store, nothing is saved)"
			else `ON ({GameConfig.PROFILE_STORE_NAME})`}, data v{DataSchema.VERSION}`
	)
end

function DataService.Start()
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(function(player)
		local profile = profiles[player]
		profiles[player] = nil
		if profile then
			flushPlayTime(player, profile.Data)
			profile:EndSession() -- saves and releases the session lock
		end
		sessionStart[player] = nil
		failed[player] = nil
		pendingChange[player] = nil
	end)
	-- ProfileStore saves and releases every active profile in its own BindToClose on shutdown.
end

-- Returns the live data table, or nil while the profile is still loading (or failed to load).
function DataService.Get(player: Player): Types.PlayerData?
	local profile = profiles[player]
	return if profile then profile.Data else nil
end

-- Yields until the player's profile is loaded. Returns nil if they leave or loading fails.
function DataService.WaitForProfile(player: Player): Types.PlayerData?
	while profiles[player] == nil and not failed[player] and player.Parent == Players do
		task.wait(0.1)
	end
	return DataService.Get(player)
end

-- True while the player's profile is loaded and its session lock is held, so changes will save.
-- The shop must not prompt purchases otherwise.
function DataService.IsDataSafe(player: Player): boolean
	local profile = profiles[player]
	return profile ~= nil and profile:IsActive()
end

-- Lifetime play time in seconds, including the part of this session not yet saved.
function DataService.GetPlaySeconds(player: Player): number
	local profile = profiles[player]
	if not profile then
		return 0
	end
	local started = sessionStart[player]
	return profile.Data.Stats.PlaySeconds + (if started then os.clock() - started else 0)
end

-- True when saving is off (Mock store): data lives in memory only.
function DataService.IsMock(): boolean
	return usingMock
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

-- Register in Init. See DataEvent above for names and fields.
function DataService.OnDataEvent(callback: (Player, string, { [string]: any }) -> ())
	table.insert(eventCallbacks, callback)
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

-- Developer product receipts (section 12.2, ProfileStore "devproducts" pattern). Call from the one
-- ProcessReceipt handler. grant(data) runs synchronously inside pcall with the live data table and
-- must not yield; validate first and write last, because a grant that errors is retried later.
-- Returns PurchaseGranted only once the receipt id is confirmed saved to the DataStore.
function DataService.ProcessPurchase(
	player: Player,
	purchaseId: string,
	productKey: string,
	robux: number,
	grant: (Types.PlayerData) -> ()
): Enum.ProductPurchaseDecision
	DataService.WaitForProfile(player)
	local profile = profiles[player]
	if not profile or not profile:IsActive() then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local data = profile.Data :: Types.PlayerData
	purchaseId = tostring(purchaseId)

	if not DataSchema.HasPurchaseId(data, purchaseId) then
		local ok, err = pcall(function()
			grant(data)
		end)
		if not ok then
			warn(`[DataService] Grant failed for {player.Name}, {productKey}, receipt {purchaseId}: {err}`)
			return Enum.ProductPurchaseDecision.NotProcessedYet
		end
		DataSchema.RecordPurchaseId(data, purchaseId)
		local first = DataSchema.CountPurchase(data, productKey, robux, os.time())
		fireEvent(player, "Purchase", { ProductKey = productKey, Robux = robux, First = first })
		DataService.MarkChanged(player)
	end

	if usingMock then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end

	local function isSaved(): boolean
		local saved = profile.LastSavedData
		return saved ~= nil and saved.PurchaseIds ~= nil and table.find(saved.PurchaseIds, purchaseId) ~= nil
	end
	while profile:IsActive() do
		if isSaved() then
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end
		local before = profile.LastSavedData
		profile:Save()
		if profile.LastSavedData == before then
			profile.OnAfterSave:Wait()
		end
		if isSaved() then
			return Enum.ProductPurchaseDecision.PurchaseGranted
		end
		if profile:IsActive() then
			task.wait(PURCHASE_SAVE_RETRY_SECONDS)
		end
	end
	-- Session ended before the save was confirmed: Roblox re-sends the receipt on the next join,
	-- and the saved PurchaseIds stop a double grant if the save did land.
	return Enum.ProductPurchaseDecision.NotProcessedYet
end

-- Asks ProfileStore to save now (it also auto-saves every few minutes and on leave).
function DataService.SaveNow(player: Player)
	local profile = profiles[player]
	if profile and profile:IsActive() then
		profile:Save()
	end
end

return DataService
