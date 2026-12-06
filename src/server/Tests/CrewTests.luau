--!strict
--[[
  CrewTests
  Purpose:  Automated checks for the social systems: Crew Boost maths and friend counting,
            invite reward rules (once per invitee, weekly cap, week reset, voucher price, offline
            inviter via a queued message) and Heavy Haul rules (2 players needed, hold together,
            20-stud limit, escort, loot of 5-8 parts one rarity step better).
            Pure: no players, remotes or DataStores. Runs in Studio on Play when
            Config/Game.RUN_TESTS_IN_STUDIO is true. Output: Output window.
  Doc:      Development guideline, section 6 "Done when", 6.1, 6.2, 6.3, 15.2 (Testing)
  Uses:     CrewBoost, Referral, HeavyHaulRules, Progression, LootRoll, Config/Crew,
            Config/HeavyHauls, Config/Economy, Config/Rarities, Config/Items, Types
  Used by:  Server bootstrap
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Crew = require(Shared.Config.Crew)
local HeavyHauls = require(Shared.Config.HeavyHauls)
local Economy = require(Shared.Config.Economy)
local Rarities = require(Shared.Config.Rarities)
local Items = require(Shared.Config.Items)
local Types = require(Shared.Types)
local Lib = script.Parent.Parent.Lib
local CrewBoost = require(Lib.CrewBoost)
local Referral = require(Lib.Referral)
local HeavyHaulRules = require(Lib.HeavyHaulRules)
local Progression = require(Lib.Progression)

local failures = 0

local function check(condition: boolean, message: string)
	if not condition then
		failures += 1
		warn(`[Tests] FAIL {message}`)
	end
end

local function makeData(): Types.PlayerData
	return {
		DataVersion = 2,
		Cash = 0,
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
		Cosmetics = {},
		EquippedHorn = "horn_classic",
		RedeemedCodes = {},
		Purchases = { Count = 0, RobuxSpent = 0, FirstAt = 0, LastAt = 0, ByProduct = {} },
		Tickets = { GoldenPile = 0, BarnFindKey = 0 },
		ReferralRewardsThisWeek = 0,
		ReferralWeekStart = 0,
		Referral = { ReferredBy = 0, PlaySeconds = 0, Done = false },
		Vouchers = {},
		RebirthCount = 0,
		Settings = { Music = 0.6, Sfx = 0.8 },
		Onboarding = { GuaranteedSearchesLeft = 0, FunnelDone = {} },
		Stats = {
			FirstJoinAt = 0,
			LastJoinAt = 0,
			Sessions = 0,
			PlaySeconds = 0,
			VehiclesSold = 0,
			InvitesSent = 0,
			HaulsDelivered = 0,
			LegendariesFound = 0,
		},
	}
end

-- Section 6.1 ---------------------------------------------------------------------------------

local function testCrewBoost()
	local expected = { [0] = 1.0, [1] = 1.1, [2] = 1.2, [3] = 1.3, [4] = 1.4, [5] = 1.4, [7] = 1.4 }
	for friends, boost in expected do
		check(CrewBoost.FromFriendCount(friends) == boost, `{friends} friends = x{boost}`)
	end
	check(CrewBoost.FromFriendCount(-3) == 1, "negative friend count = x1.0")
	check(CrewBoost.MaxFriends() == 4, "cap reached at 4 friends")
	check(math.abs(CrewBoost.NextFriendAdds(0) - 0.1) < 1e-9, "first friend adds +0.1")
	check(CrewBoost.NextFriendAdds(4) == 0, "a 5th friend adds nothing")
	check(Economy.CREW_BOOST_MAX == 1.4, "boost cap is 1.4 (plan 6.1)")

	-- Pair cache: friendship is symmetric and only counts players in the server
	check(CrewBoost.PairKey(5, 2) == CrewBoost.PairKey(2, 5), "pair key is order-independent")
	local pairs = {
		[CrewBoost.PairKey(1, 2)] = true,
		[CrewBoost.PairKey(1, 3)] = false,
		[CrewBoost.PairKey(1, 4)] = true,
	}
	local friendsOf1 = CrewBoost.CountFriends(1, { 1, 2, 3 }, pairs) -- 4 is not in the server
	check(#friendsOf1 == 1 and friendsOf1[1] == 2, "player 1 has one friend in the server")
	check(#CrewBoost.CountFriends(2, { 1, 2, 3 }, pairs) == 1, "friendship counts both ways")
	check(#CrewBoost.CountFriends(3, { 1, 2, 3 }, pairs) == 0, "non-friends and unchecked pairs don't count")
end

-- Section 6.3 ---------------------------------------------------------------------------------

local function testReferral()
	check(not Referral.IsValidReferrer(nil, 10), "nil referrer ignored")
	check(not Referral.IsValidReferrer(0, 10), "0 referrer ignored")
	check(not Referral.IsValidReferrer(10, 10), "can't invite yourself")
	check(not Referral.IsValidReferrer("12", 10), "string referrer ignored")
	check(Referral.IsValidReferrer(12, 10), "real referrer accepted")

	-- Recording
	local invitee = makeData()
	check(not Referral.Record(invitee, 77, 10, false) or not Crew.INVITEE_MUST_BE_NEW, "existing players don't count")
	check(Referral.Record(invitee, 77, 10, true), "new player invited by 77 is recorded")
	check(not Referral.Record(invitee, 88, 10, true), "first invite wins")
	check(invitee.Referral.ReferredBy == 77, "referrer saved")

	-- 10 minutes of play, across sessions
	local needed = Crew.REWARD_AFTER_SECONDS
	check(needed == 600, "reward after 10 minutes (plan 6.3 step 3)")
	check(not Referral.AddPlayTime(invitee, needed / 2, needed), "not due after 5 minutes")
	check(not Referral.IsDue(invitee, needed), "IsDue false after 5 minutes")
	check(Referral.AddPlayTime(invitee, needed / 2, needed), "due exactly at 10 minutes")
	check(not Referral.AddPlayTime(invitee, 5, needed), "becomes due only once")
	check(Referral.IsDue(invitee, needed), "IsDue true after 10 minutes")

	-- Invitee reward: Flatbed 50% off, once
	local flatbed = Economy.TowTrucks[2]
	check(Progression.TowTruckCost(invitee, flatbed) == flatbed.Cost, "no discount before the reward")
	Referral.GrantInvitee(invitee)
	check(not Referral.IsDue(invitee, needed), "paid invite is no longer due")
	check(Progression.TowTruckCost(invitee, flatbed) == math.floor(flatbed.Cost / 2 + 0.5), "Flatbed is 50% off")
	check(
		Progression.TowTruckCost(invitee, Economy.TowTrucks[3]) == Economy.TowTrucks[3].Cost,
		"voucher is Flatbed only"
	)
	Referral.UseVoucherFor(invitee, flatbed.Id)
	check(Progression.TowTruckCost(invitee, flatbed) == flatbed.Cost, "voucher is used up by the purchase")

	-- Inviter reward: Golden Pile ticket, max 3 a week, resets on Monday 00:00 UTC
	local inviter = makeData()
	local monday = 1796601600 -- 2026-12-07 00:00 UTC, a Monday
	check(Referral.WeekIndex(monday) ~= Referral.WeekIndex(monday - 1), "week turns over at Monday 00:00 UTC")
	check(Referral.WeekIndex(monday) == Referral.WeekIndex(monday + 6 * 86400 + 86399), "week lasts until Sunday night")
	for index = 1, Crew.MAX_INVITER_REWARDS_PER_WEEK do
		check(Referral.GrantInviter(inviter, monday + index * 3600), `inviter reward {index} given`)
	end
	check(inviter.Tickets.GoldenPile == 3, "3 Golden Pile tickets")
	check(not Referral.GrantInviter(inviter, monday + 2 * 86400), "4th reward in one week is capped")
	check(inviter.Tickets.GoldenPile == 3, "capped reward gives nothing")
	check(Referral.GrantInviter(inviter, monday + 7 * 86400), "cap resets the next week")
	check(inviter.Tickets.GoldenPile == 4, "4th ticket in week 2")

	-- Offline inviter: the reward is a queued message applied when they load. Simulate the queue.
	local offlineInviter = makeData()
	local queue: { { Type: string, InviteeName: string } } = {}
	table.insert(queue, { Type = "ReferralReward", InviteeName = "Friend" })
	for _, message in queue do
		if message.Type == "ReferralReward" then
			Referral.GrantInviter(offlineInviter, monday)
		end
	end
	check(offlineInviter.Tickets.GoldenPile == 1, "offline inviter gets the ticket on next join")
end

-- Section 6.2 ---------------------------------------------------------------------------------

local function testHeavyHaul()
	local bus = HeavyHauls.Types[HeavyHauls.VERSION_1_TYPE]
	check(bus ~= nil and bus.HooksNeeded == 2, "v1 haul needs 2 tow trucks")
	check(bus.RequiredTowTruckTier == 1, "any tow truck (the free Rusty pickup) can pull the bus")
	check(HeavyHauls.SPAWN_INTERVAL == 600, "spawns every 10 minutes")
	check(HeavyHauls.SECURE_MAX_DISTANCE == 20, "players within 20 studs")

	-- Solo player can never complete it (section 6 "Done when")
	local solo = HeavyHaulRules.New(bus.Id)
	check((HeavyHaulRules.TryHook(solo, 1, 1)), "player 1 hooks up")
	check(not HeavyHaulRules.TryHook(solo, 1, 1), "same player can't take both tow points")
	HeavyHaulRules.HoldBegan(solo, 1)
	local ok, reason = HeavyHaulRules.TrySecure(solo, 1, 10, nil)
	check(not ok and reason ~= nil and solo.Phase == "Waiting", "one player alone can't secure the chains")

	-- Two players, holding together, close together
	local haul = HeavyHaulRules.New(bus.Id)
	check(not HeavyHaulRules.TrySecure(haul, 1, 0, 5), "can't secure before hooking")
	HeavyHaulRules.TryHook(haul, 1, 1)
	HeavyHaulRules.TryHook(haul, 2, 1)
	check(not HeavyHaulRules.TryHook(haul, 3, 1), "a third truck can't hook")
	check(HeavyHaulRules.Destination(haul) == 1, "the haul goes to the first player's garage")

	-- Not holding at the same time
	check(not HeavyHaulRules.TrySecure(haul, 1, 100, 5), "fails if the partner isn't holding")
	check(
		not HeavyHaulRules.TrySecure(haul, 2, 100 + HeavyHauls.SECURE_GRACE_SECONDS + 1, 5),
		"fails if holds are far apart in time"
	)
	-- Too far apart
	HeavyHaulRules.HoldBegan(haul, 2)
	check(not HeavyHaulRules.TrySecure(haul, 1, 200, HeavyHauls.SECURE_MAX_DISTANCE + 1), "fails beyond 20 studs")
	check(not HeavyHaulRules.TrySecure(haul, 1, 200, nil), "fails if the partner has no character")
	check(haul.Phase == "Waiting", "still waiting after failed secures")
	-- Partner let go: no longer counts
	HeavyHaulRules.HoldEnded(haul, 2)
	haul.Finished[2] = nil
	check(not HeavyHaulRules.TrySecure(haul, 1, 300, 5), "fails after the partner lets go")
	-- Success: partner holding, 12 studs apart
	HeavyHaulRules.HoldBegan(haul, 2)
	check((HeavyHaulRules.TrySecure(haul, 1, 400, 12)), "secures with both holding within 20 studs")
	check(haul.Phase == "Towing", "haul is towing")
	check(not HeavyHaulRules.TryHook(haul, 3, 1), "can't hook once towing")

	-- Grace window: one hold finished a moment before the other
	local grace = HeavyHaulRules.New(bus.Id)
	HeavyHaulRules.TryHook(grace, 5, 1)
	HeavyHaulRules.TryHook(grace, 6, 1)
	HeavyHaulRules.TrySecure(grace, 5, 50, 8)
	check(
		(HeavyHaulRules.TrySecure(grace, 6, 50 + HeavyHauls.SECURE_GRACE_SECONDS / 2, 8)),
		"holds finishing a fraction apart count as together"
	)

	-- Unhook frees the tow point
	local swap = HeavyHaulRules.New(bus.Id)
	HeavyHaulRules.TryHook(swap, 1, 1)
	HeavyHaulRules.TryHook(swap, 2, 1)
	HeavyHaulRules.Unhook(swap, 1)
	check((HeavyHaulRules.TryHook(swap, 3, 1)), "after an unhook someone else can hook")
	check(HeavyHaulRules.Destination(swap) == 2, "destination moves to the remaining first hooker")

	-- Towing: both hooked trucks must stay hitched
	check(HeavyHaulRules.AllHitched(haul, { 2, 1 }), "towing while both trucks are hitched")
	check(not HeavyHaulRules.AllHitched(haul, { 1 }), "not towing when one truck unhitched")
	check(not HeavyHaulRules.AllHitched(haul, { 1, 3 }), "a stranger's truck doesn't count")
	check(not HeavyHaulRules.AllHitched(solo, { 1 }), "one hitched truck is never enough")
	HeavyHaulRules.BackToWaiting(haul)
	check(haul.Phase == "Waiting" and #haul.Hooks == 0, "a broken tow goes back to hooking up")
	check((HeavyHaulRules.TryHook(haul, 1, 1)), "players can hook up again after a broken tow")

	-- Loot: 5-8 parts, rarity one step better, only unlocked classes
	local rng = Random.new(2026)
	local onlyHatch = { car_hatch = true }
	local minCount, maxCount, rustyFound, leaked = math.huge, 0, false, false
	local rarityCounts: { [number]: number } = {}
	local totalParts = 0
	for _ = 1, 4000 do
		local loot = HeavyHaulRules.RollLoot(rng, onlyHatch)
		minCount = math.min(minCount, #loot)
		maxCount = math.max(maxCount, #loot)
		for _, part in loot do
			totalParts += 1
			rarityCounts[part.Rarity] = (rarityCounts[part.Rarity] or 0) + 1
			if part.Rarity == Rarities.List[1].Id then
				rustyFound = true
			end
			if Items.ById[part.ItemId].VehicleId ~= "car_hatch" then
				leaked = true
			end
		end
	end
	check(minCount == 5 and maxCount == 8, `loot is 5-8 parts (got {minCount}-{maxCount})`)
	check(not rustyFound, "one step better: no Rusty parts")
	check(not leaked, "loot only rolls unlocked vehicle classes")
	-- Used share should match the Rusty weight (50%) within 1.5 points
	local usedShare = (rarityCounts[2] or 0) / totalParts * 100
	check(
		math.abs(usedShare - Rarities.List[1].Weight) < 1.5,
		string.format("Used share %.1f%% ≈ Rusty weight", usedShare)
	)
	local legendaryShare = (rarityCounts[5] or 0) / totalParts * 100
	local expectedLegendary = Rarities.List[4].Weight + Rarities.List[5].Weight
	check(
		math.abs(legendaryShare - expectedLegendary) < 1,
		string.format("Legendary share %.1f%% ≈ Mint+Legendary weight", legendaryShare)
	)
	check(HeavyHaulRules.BumpRarity(5, 1) == 5, "Legendary stays Legendary")
end

return function(): boolean
	failures = 0
	testCrewBoost()
	testReferral()
	testHeavyHaul()
	if failures == 0 then
		print("[Tests] Crew, invite and Heavy Haul tests passed")
	else
		warn(`[Tests] {failures} crew/invite/Heavy Haul test(s) FAILED (see above)`)
	end
	return failures == 0
end
