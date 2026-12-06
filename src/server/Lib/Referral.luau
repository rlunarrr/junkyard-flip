--!strict
--[[
  Referral
  Purpose:  Pure invite reward rules: who counts as a valid referrer, the weekly cap, and granting
            the inviter's ticket and the invitee's voucher on a PlayerData table. ReferralService
            does the timing, the DataStore ledger and the cross-server messages.
  Doc:      Development guideline, section 6.3 (Invite rewards), Investment viral engine "Rules"
  Uses:     Config/Crew, Types
  Used by:  ReferralService, Progression (voucher price), Tests/CrewTests
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Crew = require(ReplicatedStorage.Shared.Config.Crew)
local Types = require(ReplicatedStorage.Shared.Types)

local SECONDS_PER_WEEK = 7 * 24 * 60 * 60
-- 1970-01-01 was a Thursday; shifting by 3 days puts week boundaries on Monday 00:00 UTC.
local MONDAY_OFFSET = 3 * 24 * 60 * 60

local Referral = {}

-- Week number for the inviter cap. Saved in PlayerData.ReferralWeekStart.
function Referral.WeekIndex(unixTime: number): number
	local shifted = if Crew.WEEK_STARTS_MONDAY_UTC then unixTime + MONDAY_OFFSET else unixTime
	return shifted // SECONDS_PER_WEEK
end

-- Section 6.3 step 2: a referrer id that is nil, 0, not a number, or yourself doesn't count.
function Referral.IsValidReferrer(referredBy: any, selfUserId: number): boolean
	return typeof(referredBy) == "number"
		and referredBy == referredBy
		and referredBy ~= 0
		and referredBy ~= selfUserId
		and referredBy == math.floor(referredBy)
end

-- Starts tracking an invite on the invitee's data. Returns false if it doesn't count.
function Referral.Record(data: Types.PlayerData, referredBy: any, selfUserId: number, isNewPlayer: boolean): boolean
	if data.Referral.ReferredBy ~= 0 then
		return false -- already invited by someone; the first invite wins
	end
	if not Referral.IsValidReferrer(referredBy, selfUserId) then
		return false
	end
	if Crew.INVITEE_MUST_BE_NEW and not isNewPlayer then
		return false
	end
	data.Referral.ReferredBy = referredBy
	data.Referral.PlaySeconds = 0
	data.Referral.Done = false
	return true
end

-- Adds play time; returns true the moment the invite becomes due for its reward.
function Referral.AddPlayTime(data: Types.PlayerData, seconds: number, needed: number): boolean
	local referral = data.Referral
	if referral.ReferredBy == 0 or referral.Done then
		return false
	end
	local before = referral.PlaySeconds
	referral.PlaySeconds = before + math.max(0, seconds)
	return before < needed and referral.PlaySeconds >= needed
end

function Referral.IsDue(data: Types.PlayerData, needed: number): boolean
	local referral = data.Referral
	return referral.ReferredBy ~= 0 and not referral.Done and referral.PlaySeconds >= needed
end

-- Invitee side: 50% off the Flatbed, once.
function Referral.GrantInvitee(data: Types.PlayerData)
	data.Referral.Done = true
	data.Vouchers[Crew.INVITEE_VOUCHER_ID] = 1
end

-- Inviter side. Returns true if the ticket was given, false if this week's cap is reached.
function Referral.GrantInviter(data: Types.PlayerData, unixTime: number): boolean
	local week = Referral.WeekIndex(unixTime)
	if data.ReferralWeekStart ~= week then
		data.ReferralWeekStart = week
		data.ReferralRewardsThisWeek = 0
	end
	if data.ReferralRewardsThisWeek >= Crew.MAX_INVITER_REWARDS_PER_WEEK then
		return false
	end
	data.ReferralRewardsThisWeek += 1
	data.Tickets.GoldenPile += 1
	return true
end

-- Tow truck price after the invitee voucher (Flatbed only, one use).
function Referral.TowTruckCost(data: Types.PlayerData, truckId: string, cost: number): number
	if truckId == Crew.INVITEE_VOUCHER_TOW_TRUCK_ID and (data.Vouchers[Crew.INVITEE_VOUCHER_ID] or 0) > 0 then
		return math.floor(cost * (1 - Crew.INVITEE_VOUCHER_DISCOUNT) + 0.5)
	end
	return cost
end

-- Call after a tow truck purchase: uses up the voucher if it applied.
function Referral.UseVoucherFor(data: Types.PlayerData, truckId: string)
	if truckId == Crew.INVITEE_VOUCHER_TOW_TRUCK_ID and (data.Vouchers[Crew.INVITEE_VOUCHER_ID] or 0) > 0 then
		data.Vouchers[Crew.INVITEE_VOUCHER_ID] = nil
	end
end

return Referral
