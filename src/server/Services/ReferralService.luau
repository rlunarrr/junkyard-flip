--!strict
--[[
  ReferralService
  Purpose:  Invite rewards (section 6.3) with the Friend Invite Reward System. On join it reads
            GetJoinData().ReferredByPlayerId; once the new player has played 10 minutes in total,
            the invitee gets 50% off the Flatbed and the inviter gets a Golden Pile ticket.
            Each invitee pays out once (DataStore ledger); max 3 inviter rewards a week; an
            offline inviter gets theirs through a ProfileStore message when they next join.
  Doc:      Development guideline, section 6.3 (Invite rewards), Investment viral engine "Rules"
  Uses:     DataService, AnalyticsService, Referral, RateLimiter, Config/Crew, Config/Game
  Used by:  nothing
  Remotes:  Crew_InviteOpened (analytics only), UI_Toast
  Studio:   DataStore ReferralRewards_v1 (only when Config/Game.SAVING_ENABLED; otherwise in memory)
  Notes:    Config/Crew.STUDIO_SIMULATE_REFERRAL treats each new Studio test player as invited by
            Player1 (the highest Studio user id in the server), with a 30 s wait instead of 10 min.
]]

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local Crew = require(Shared.Config.Crew)
local GameConfig = require(Shared.Config.Game)
local Remotes = require(Shared.Remotes)
local Lib = script.Parent.Parent.Lib
local Referral = require(Lib.Referral)
local RateLimiter = require(Lib.RateLimiter)

local DataService = require(script.Parent.DataService)
local AnalyticsService = require(script.Parent.AnalyticsService)

local MESSAGE_TYPE = "ReferralReward"
local TICK_SECONDS = 5

local ReferralService = {}

local isStudio = RunService:IsStudio()
local rewardAfter = if isStudio then Crew.STUDIO_REWARD_AFTER_SECONDS else Crew.REWARD_AFTER_SECONDS
local ledgerStore: DataStore? = nil
local memoryLedger: { [number]: boolean } = {}
local inFlight: { [Player]: boolean } = {}

local function toast(player: Player, message: string)
	Remotes.GetEvent(Remotes.Events.UI_Toast):FireClient(player, message)
end

-- Section 6.3 step 5: atomically claims the invitee. Returns true only the first time ever.
local function claimInvitee(inviteeId: number, inviterId: number): boolean
	-- (recursive once, below, when Studio has no DataStore access)
	if not ledgerStore then
		if memoryLedger[inviteeId] then
			return false
		end
		memoryLedger[inviteeId] = true
		return true
	end
	local claimed = false
	local ok, err = pcall(function()
		(ledgerStore :: DataStore):UpdateAsync(`Invitee_{inviteeId}`, function(existing)
			if existing ~= nil then
				claimed = false
				return nil -- already rewarded: cancel the write
			end
			claimed = true
			return { InviterId = inviterId, At = os.time() }
		end)
	end)
	if not ok then
		warn(`[ReferralService] ledger write failed for {inviteeId}: {err}`)
		if isStudio then
			-- Studio without API access: fall back to the in-memory ledger so invites can be tested
			ledgerStore = nil
			return claimInvitee(inviteeId, inviterId)
		end
		return false -- try again on the next tick
	end
	return claimed
end

-- Applies the inviter's reward to a loaded inviter. Returns true when handled (given or capped).
local function rewardInviter(inviter: Player, inviteeName: string): boolean
	local data = DataService.Get(inviter)
	if not data then
		return false
	end
	if Referral.GrantInviter(data, os.time()) then
		toast(inviter, `{inviteeName} joined from your invite: +1 Golden Pile ticket!`)
	else
		toast(inviter, `{inviteeName} joined from your invite (weekly reward limit reached)`)
	end
	DataService.MarkChanged(inviter)
	return true
end

local function payOut(invitee: Player)
	local data = DataService.Get(invitee)
	if not data or not Referral.IsDue(data, rewardAfter) or inFlight[invitee] then
		return
	end
	inFlight[invitee] = true
	local inviterId = data.Referral.ReferredBy
	if claimInvitee(invitee.UserId, inviterId) then
		Referral.GrantInvitee(data)
		toast(invitee, "Thanks for joining your friend! Your Flatbed tow truck is 50% off")
		DataService.MarkChanged(invitee)
		local inviter = Players:GetPlayerByUserId(inviterId)
		if not (inviter and rewardInviter(inviter, invitee.DisplayName)) then
			-- Offline or in another server: queue it on their profile (section 6.3 step 6)
			DataService.SendMessage(inviterId, { Type = MESSAGE_TYPE, InviteeName = invitee.DisplayName })
		end
		print(`[ReferralService] {invitee.Name} invited by {inviterId}: rewards paid`)
	elseif data.Referral.ReferredBy ~= 0 then
		-- Ledger says this invitee already paid out (e.g. lost profile): don't pay again
		data.Referral.Done = true
		DataService.MarkChanged(invitee)
	end
	inFlight[invitee] = nil
end

local function studioReferrer(player: Player): number?
	if not (isStudio and Crew.STUDIO_SIMULATE_REFERRAL) then
		return nil
	end
	-- Studio test players are Player1 = -1, Player2 = -2, ... so the player with the highest id in
	-- the server (Player1) "invited" everyone else. Deterministic, and never two ways round.
	local best: number? = nil
	for _, other in Players:GetPlayers() do
		if other.UserId > player.UserId and (best == nil or other.UserId > best) then
			best = other.UserId
		end
	end
	return best
end

local function onLoaded(player: Player)
	local data = DataService.Get(player)
	if not data then
		return
	end
	local joinData = player:GetJoinData() :: any -- ReferredByPlayerId: Friend Invite Reward System
	local referredBy = joinData.ReferredByPlayerId
	if referredBy == nil and isStudio and Crew.STUDIO_SIMULATE_REFERRAL then
		-- Studio clients join a few seconds apart: give Player1 a moment to arrive
		for _ = 1, 10 do
			referredBy = studioReferrer(player)
			if referredBy or player.Parent ~= Players then
				break
			end
			task.wait(1)
		end
	end
	if Referral.Record(data, referredBy, player.UserId, DataService.IsNewProfile(player)) then
		print(`[ReferralService] {player.Name} was invited by {referredBy}`)
		DataService.MarkChanged(player)
	end
	payOut(player) -- if they reached 10 minutes last session but the payout didn't finish
end

function ReferralService.Init()
	if GameConfig.SAVING_ENABLED and not DataService.IsMock() then
		local ok, store = pcall(function()
			return DataStoreService:GetDataStore(Crew.REWARD_LEDGER_STORE)
		end)
		if ok then
			ledgerStore = store
		else
			warn(`[ReferralService] No DataStore access, ledger in memory only: {store}`)
		end
	end
	-- Must be registered before profiles load (DataService.Start)
	DataService.OnMessage(MESSAGE_TYPE, function(player, message)
		local name = if typeof(message.InviteeName) == "string" then message.InviteeName else "A friend"
		return rewardInviter(player, name)
	end)
end

function ReferralService.Start()
	DataService.OnLoaded(onLoaded)

	Remotes.GetFunction(Remotes.Functions.Crew_InviteOpened).OnServerInvoke = function(player)
		if not RateLimiter.Allow(player, "Crew_InviteOpened") then
			return false
		end
		AnalyticsService.InviteOpened(player)
		return true
	end

	-- Count play time for invitees still waiting for their reward
	task.spawn(function()
		while true do
			task.wait(TICK_SECONDS)
			for _, player in Players:GetPlayers() do
				local data = DataService.Get(player)
				if data and Referral.AddPlayTime(data, TICK_SECONDS, rewardAfter) then
					task.spawn(payOut, player)
				end
			end
		end
	end)
	Players.PlayerRemoving:Connect(function(player)
		inFlight[player] = nil
	end)
end

return ReferralService
