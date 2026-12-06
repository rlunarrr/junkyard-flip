--!strict
--[[
  AnalyticsService
  Purpose:  Wrapper for every Roblox AnalyticsService call (section 15.1), plus a playtest timer
            that prints milestone times to Output. Covers the plan's soft-launch "numbers to
            watch": Onboarding funnel (new players only, saved so steps log once per player
            ever), Shop and CrewHaul funnels, economy sources and sinks with vehicle class,
            garage-level progression, and custom events for invites, join source, legendary
            finds, hauls, purchases and data health. Day-1/Day-7 retention, session length and
            paying-user share come from Roblox's built-in dashboards; these events explain them.
  Doc:      Development guideline, section 15.1 (Analytics events); Launch plan (Numbers to watch);
            docs/LIVE_SAVING_AND_ANALYTICS.md (what each event is for, where to see it)
  Uses:     Roblox AnalyticsService, DataService, Config/Vehicles
  Used by:  EconomyService, ScavengeService, VehicleService, GarageService, ReferralService,
            HeavyHaulService, ShopService (Shop funnel)
  Analytics: Funnels Onboarding (7 steps), Shop (4), CrewHaul (3); progression Garage;
             custom InviteSent, JoinSource, LegendaryFound, HeavyHaulDelivered, VehicleSold,
             RobuxPurchase, FirstPurchase, RebirthDone, TradeCompleted, DataLoadFailed, DataRepaired
]]

local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RobloxAnalytics = game:GetService("AnalyticsService")

local Vehicles = require(ReplicatedStorage.Shared.Config.Vehicles)
local Types = require(ReplicatedStorage.Shared.Types)
local DataService = require(script.Parent.DataService)

local CURRENCY = "Cash"
local PLAYED_LONG_SECONDS = 10 * 60
local TICK_SECONDS = 15
-- Roblox allows about 120 + 20 x players requests a minute (section 15.1). Stay under it.
local BUDGET_BASE = 110
local BUDGET_PER_PLAYER = 18

-- Section 15.1 Onboarding funnel, in order. Logged for new players only (DataSchema migration
-- marks steps already done for older profiles).
local ONBOARDING_STEPS = {
	Joined = 1,
	FirstPileSearched = 2,
	FirstPartFitted = 3,
	FirstVehicleSold = 4,
	FirstUpgrade = 5,
	Played10Min = 6,
	InvitedFriend = 7,
}

-- Section 15.1 Shop funnel (ShopService calls AnalyticsService.Shop)
local SHOP_STEPS = {
	OpenedShop = 1,
	ViewedProduct = 2,
	PurchasePrompted = 3,
	PurchaseGranted = 4,
}

-- Section 15.1 CrewHaul funnel
local CREW_HAUL_STEPS = {
	HeavyHaulSeen = 1,
	SecondPlayerJoined = 2,
	HaulDelivered = 3,
}

local FIELD_1 = Enum.AnalyticsCustomFieldKeys.CustomField01.Name
local FIELD_2 = Enum.AnalyticsCustomFieldKeys.CustomField02.Name
local FIELD_3 = Enum.AnalyticsCustomFieldKeys.CustomField03.Name

type Session = { JoinedAt: number, ShopSessionId: string? }
local sessions: { [Player]: Session } = {}

local budgetWindow = 0
local budgetUsed = 0
local budgetWarned = false

local AnalyticsService = {}

local function allow(): boolean
	local minute = os.time() // 60
	if minute ~= budgetWindow then
		budgetWindow = minute
		budgetUsed = 0
		budgetWarned = false
	end
	local budget = BUDGET_BASE + BUDGET_PER_PLAYER * #Players:GetPlayers()
	if budgetUsed >= budget then
		if not budgetWarned then
			budgetWarned = true
			warn("[AnalyticsService] Per-minute event budget reached; dropping events until the next minute")
		end
		return false
	end
	budgetUsed += 1
	return true
end

local function safe(label: string, fn: () -> ())
	if not allow() then
		return
	end
	local ok, err = pcall(function()
		fn()
	end)
	if not ok then
		warn(`[AnalyticsService] {label} failed: {err}`)
	end
end

local function fields(a: any?, b: any?, c: any?): { [string]: any }?
	if a == nil and b == nil and c == nil then
		return nil
	end
	local result = {}
	if a ~= nil then
		result[FIELD_1] = tostring(a)
	end
	if b ~= nil then
		result[FIELD_2] = tostring(b)
	end
	if c ~= nil then
		result[FIELD_3] = tostring(c)
	end
	return result
end

-- Logs a custom event (value defaults to 1). Up to 3 custom fields (section 15.1 limit).
function AnalyticsService.Custom(player: Player, eventName: string, value: number?, a: any?, b: any?, c: any?)
	safe(eventName, function()
		RobloxAnalytics:LogCustomEvent(player, eventName, value or 1, fields(a, b, c))
	end)
end

-- "VehicleSale_car_hatch" -> "car_hatch"; anything without a vehicle id -> nil
local function vehicleClassOf(sku: string): string?
	for _, vehicle in Vehicles.List do
		if string.find(sku, vehicle.Id, 1, true) then
			return vehicle.Id
		end
	end
	return nil
end

-- Economy transaction type from the sku prefix: Robux-bought cash is IAP, timed/daily rewards are
-- TimedReward, everything else is Gameplay.
local function transactionTypeOf(sku: string): string
	if string.sub(sku, 1, 5) == "Shop_" or string.sub(sku, 1, 8) == "Product_" then
		return Enum.AnalyticsEconomyTransactionType.IAP.Name
	elseif string.sub(sku, 1, 6) == "Daily_" or string.sub(sku, 1, 6) == "Timed_" then
		return Enum.AnalyticsEconomyTransactionType.TimedReward.Name
	end
	return Enum.AnalyticsEconomyTransactionType.Gameplay.Name
end

function AnalyticsService.LogEconomy(player: Player, isSource: boolean, amount: number, balance: number, sku: string)
	local class = vehicleClassOf(sku)
	safe("economy event", function()
		RobloxAnalytics:LogEconomyEvent(
			player,
			if isSource then Enum.AnalyticsEconomyFlowType.Source else Enum.AnalyticsEconomyFlowType.Sink,
			CURRENCY,
			amount,
			balance,
			transactionTypeOf(sku),
			sku,
			fields(class)
		)
	end)
end

local function sinceJoin(player: Player): number?
	local session = sessions[player]
	return if session then os.clock() - session.JoinedAt else nil
end

-- Logs an Onboarding funnel step once per player ever (saved in Onboarding.FunnelDone) and
-- prints the time since join (playtest timer).
function AnalyticsService.Onboarding(player: Player, stepName: string)
	local step = ONBOARDING_STEPS[stepName]
	local data = DataService.Get(player)
	if not step or not data or data.Onboarding.FunnelDone[stepName] then
		return
	end
	data.Onboarding.FunnelDone[stepName] = true
	local seconds = sinceJoin(player) or 0
	print(string.format("[Playtest] %s: %s at %d s", player.Name, stepName, math.floor(seconds)))
	safe("onboarding step", function()
		RobloxAnalytics:LogOnboardingFunnelStepEvent(player, step, stepName)
	end)
end

-- Prints a progression purchase with the time since join, so playtests can be compared with the
-- economy sim's pacing table (plan section 3). Print only; Roblox already gets the economy event.
function AnalyticsService.Milestone(player: Player, name: string)
	local seconds = sinceJoin(player)
	if not seconds then
		return
	end
	local whole = math.floor(seconds)
	print(string.format("[Playtest] %s: %s at %d min %02d s", player.Name, name, whole // 60, whole % 60))
end

-- Garage level progression path (Roblox Progression dashboard shows where players stall).
function AnalyticsService.GarageLevel(player: Player, level: number)
	safe("garage progression", function()
		RobloxAnalytics:LogProgressionCompleteEvent(player, "Garage", level, `Lv {level}`)
	end)
end

-- Onboarding step 7 plus the InviteSent custom event (section 15.1). Called when the invite
-- prompt opens: Roblox doesn't tell the game whether an invite was actually sent.
function AnalyticsService.InviteOpened(player: Player)
	AnalyticsService.Onboarding(player, "InvitedFriend")
	local data = DataService.Get(player)
	if data then
		data.Stats.InvitesSent += 1
	end
	AnalyticsService.Custom(player, "InviteSent", 1)
end

function AnalyticsService.VehicleSold(player: Player, vehicleId: string, price: number)
	AnalyticsService.Onboarding(player, "FirstVehicleSold")
	local data = DataService.Get(player)
	if data then
		data.Stats.VehiclesSold += 1
	end
	AnalyticsService.Custom(player, "VehicleSold", price, vehicleId)
end

-- source: "Pile" | "Wreck" | "HeavyHaul"
function AnalyticsService.LegendaryFound(player: Player, itemId: string, source: string)
	local data = DataService.Get(player)
	if data then
		data.Stats.LegendariesFound += 1
	end
	AnalyticsService.Custom(player, "LegendaryFound", 1, itemId, source)
end

function AnalyticsService.RebirthDone(player: Player, rebirthCount: number)
	AnalyticsService.Custom(player, "RebirthDone", rebirthCount)
end

function AnalyticsService.TradeCompleted(player: Player, partCount: number)
	AnalyticsService.Custom(player, "TradeCompleted", partCount)
end

-- Shop funnel (ShopService). OpenedShop starts a new funnel session; PurchaseGranted without an
-- open shop (bought on the game page, or receipt re-sent on join) gets its own session.
function AnalyticsService.Shop(player: Player, stepName: string, productKey: string?)
	local step = SHOP_STEPS[stepName]
	local session = sessions[player]
	if not step or not session then
		return
	end
	if stepName == "OpenedShop" or session.ShopSessionId == nil then
		session.ShopSessionId = HttpService:GenerateGUID(false)
	end
	local funnelId = session.ShopSessionId :: string
	safe("Shop step", function()
		RobloxAnalytics:LogFunnelStepEvent(player, "Shop", funnelId, step, stepName, fields(productKey))
	end)
	if stepName == "PurchaseGranted" then
		session.ShopSessionId = nil
	end
end

-- CrewHaul funnel step for one player in one haul. haulId groups the steps of one haul.
function AnalyticsService.CrewHaul(player: Player, haulId: string, stepName: string)
	local step = CREW_HAUL_STEPS[stepName]
	if not step then
		return
	end
	print(`[Playtest] {player.Name}: CrewHaul {stepName}`)
	safe("CrewHaul step", function()
		RobloxAnalytics:LogFunnelStepEvent(player, "CrewHaul", haulId, step, stepName)
	end)
	if stepName == "HaulDelivered" then
		local data = DataService.Get(player)
		if data then
			data.Stats.HaulsDelivered += 1
		end
		AnalyticsService.Custom(player, "HeavyHaulDelivered", 1)
	end
end

-- "New players from invites and Share Links" (Numbers to watch). Logged once, on a first session.
-- Roblox's Acquisition dashboard also counts Share Link joins by itself.
local function logJoinSource(player: Player)
	local ok, joinData = pcall(function()
		return player:GetJoinData() :: any
	end)
	local source = "Direct"
	if ok and typeof(joinData) == "table" then
		local referredBy = joinData.ReferredByPlayerId
		if typeof(referredBy) == "number" and referredBy ~= 0 then
			source = "Invite"
		elseif joinData.LaunchData ~= nil and joinData.LaunchData ~= "" then
			source = "ShareLink"
		elseif joinData.SourcePlaceId ~= nil and joinData.SourcePlaceId ~= 0 then
			source = "Teleport"
		end
	end
	AnalyticsService.Custom(player, "JoinSource", 1, source)
end

local function onLoaded(player: Player, data: Types.PlayerData)
	sessions[player] = sessions[player] or { JoinedAt = os.clock() }
	if DataService.IsNewProfile(player) then
		logJoinSource(player)
	end
	AnalyticsService.Onboarding(player, "Joined")
end

function AnalyticsService.Init()
	DataService.OnDataEvent(function(player, name, info)
		if name == "LoadFailed" then
			AnalyticsService.Custom(player, "DataLoadFailed", 1, info.Reason)
		elseif name == "Repaired" then
			AnalyticsService.Custom(player, "DataRepaired", info.Count, info.Fields)
		elseif name == "Purchase" then
			AnalyticsService.Shop(player, "PurchaseGranted", info.ProductKey)
			AnalyticsService.Custom(player, "RobuxPurchase", info.Robux, info.ProductKey)
			if info.First then
				AnalyticsService.Custom(player, "FirstPurchase", info.Robux, info.ProductKey)
			end
		end
	end)
end

function AnalyticsService.Start()
	Players.PlayerAdded:Connect(function(player)
		sessions[player] = { JoinedAt = os.clock() }
	end)
	for _, player in Players:GetPlayers() do
		sessions[player] = sessions[player] or { JoinedAt = os.clock() }
	end
	DataService.OnLoaded(onLoaded)
	Players.PlayerRemoving:Connect(function(player)
		sessions[player] = nil
	end)
	-- Onboarding step 6: 10 minutes of total play (saved play time + this session)
	task.spawn(function()
		while true do
			task.wait(TICK_SECONDS)
			for player in sessions do
				local data = DataService.Get(player)
				if data and not data.Onboarding.FunnelDone.Played10Min then
					if DataService.GetPlaySeconds(player) >= PLAYED_LONG_SECONDS then
						AnalyticsService.Onboarding(player, "Played10Min")
					end
				end
			end
		end
	end)
end

return AnalyticsService
