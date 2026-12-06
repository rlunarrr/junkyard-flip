--!strict
--[[
  AnalyticsService
  Purpose:  Wrapper for all analytics events, plus a playtest timer that prints each player's
            milestone times to Output (first search, fit, sale, Lv 2) so prototype go criteria
            can be checked by watching a tester.
  Doc:      Development guideline, section 15.1 (Analytics events); Investment (Prototype go criteria)
  Uses:     Roblox AnalyticsService
  Used by:  EconomyService, ScavengeService, VehicleService, GarageService, ReferralService,
            HeavyHaulService
  Analytics: Onboarding funnel steps 1-7, CrewHaul funnel, custom InviteSent and HeavyHaulDelivered
]]

local Players = game:GetService("Players")
local RobloxAnalytics = game:GetService("AnalyticsService")

local CURRENCY = "Cash"
local PLAYED_LONG_SECONDS = 10 * 60

-- Section 15.1 Onboarding funnel, in order
local ONBOARDING_STEPS = {
	Joined = 1,
	FirstPileSearched = 2,
	FirstPartFitted = 3,
	FirstVehicleSold = 4,
	FirstUpgrade = 5,
	Played10Min = 6,
	InvitedFriend = 7,
}

-- Section 15.1 CrewHaul funnel
local CREW_HAUL_STEPS = {
	HeavyHaulSeen = 1,
	SecondPlayerJoined = 2,
	HaulDelivered = 3,
}

type Session = { JoinedAt: number, Logged: { [string]: boolean } }
local sessions: { [Player]: Session } = {}

local AnalyticsService = {}

local function safe(label: string, fn: () -> ())
	local ok, err = pcall(fn)
	if not ok then
		warn(`[AnalyticsService] {label} failed: {err}`)
	end
end

function AnalyticsService.LogEconomy(player: Player, isSource: boolean, amount: number, balance: number, sku: string)
	safe("economy event", function()
		RobloxAnalytics:LogEconomyEvent(
			player,
			if isSource then Enum.AnalyticsEconomyFlowType.Source else Enum.AnalyticsEconomyFlowType.Sink,
			CURRENCY,
			amount,
			balance,
			Enum.AnalyticsEconomyTransactionType.Gameplay.Name,
			sku
		)
	end)
end

-- Logs a funnel step once per session and prints the time since join (playtest timer).
function AnalyticsService.Onboarding(player: Player, stepName: string)
	local session = sessions[player]
	local step = ONBOARDING_STEPS[stepName]
	if not session or not step or session.Logged[stepName] then
		return
	end
	session.Logged[stepName] = true
	local seconds = os.clock() - session.JoinedAt
	print(string.format("[Playtest] %s: %s at %d s", player.Name, stepName, math.floor(seconds)))
	safe("onboarding step", function()
		RobloxAnalytics:LogOnboardingFunnelStepEvent(player, step, stepName)
	end)
end

-- Prints a progression purchase with the time since join, so playtests can be compared with the
-- economy sim's pacing table (plan section 3). Print only; Roblox already gets the economy event.
function AnalyticsService.Milestone(player: Player, name: string)
	local session = sessions[player]
	if not session then
		return
	end
	local seconds = math.floor(os.clock() - session.JoinedAt)
	print(string.format("[Playtest] %s: %s at %d min %02d s", player.Name, name, seconds // 60, seconds % 60))
end

-- Onboarding step 7 plus the InviteSent custom event (section 15.1). Called when the invite
-- prompt opens: Roblox doesn't tell the game whether an invite was actually sent.
function AnalyticsService.InviteOpened(player: Player)
	AnalyticsService.Onboarding(player, "InvitedFriend")
	safe("InviteSent", function()
		RobloxAnalytics:LogCustomEvent(player, "InviteSent", 1)
	end)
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
		safe("HeavyHaulDelivered", function()
			RobloxAnalytics:LogCustomEvent(player, "HeavyHaulDelivered", 1)
		end)
	end
end

function AnalyticsService.Init() end

function AnalyticsService.Start()
	local function onJoin(player: Player)
		sessions[player] = { JoinedAt = os.clock(), Logged = {} }
		AnalyticsService.Onboarding(player, "Joined")
		task.delay(PLAYED_LONG_SECONDS, function()
			if sessions[player] then
				AnalyticsService.Onboarding(player, "Played10Min")
			end
		end)
	end
	for _, player in Players:GetPlayers() do
		onJoin(player)
	end
	Players.PlayerAdded:Connect(onJoin)
	Players.PlayerRemoving:Connect(function(player)
		sessions[player] = nil
	end)
end

return AnalyticsService
