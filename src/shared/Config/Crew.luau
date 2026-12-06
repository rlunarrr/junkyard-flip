--!strict
--[[
  Config/Crew
  Purpose:  Crew Boost and invite reward numbers, plus the Studio-only test switches for both.
  Doc:      Development guideline, section 6.1 (Crew Boost), 6.3 (Invite rewards), 1 (viral engine)
  Uses:     nothing
  Used by:  CrewService, ReferralService, Lib/CrewBoost, Lib/Referral, CrewController, Tests/CrewTests
  See also: Config/Economy CREW_BOOST_PER_FRIEND / CREW_BOOST_MAX (the boost numbers live there
            because PriceFormula reads them too)
]]

return {
	-- Section 6.3 step 3: reward once the new player has played this long (matches Creator Rewards)
	REWARD_AFTER_SECONDS = 10 * 60,
	-- Section 6.3 step 5 / viral engine "Rules": at most 3 inviter rewards per week
	MAX_INVITER_REWARDS_PER_WEEK = 3,
	-- Week boundary for the cap. GUESS: Monday 00:00 UTC (the plan only says "per week").
	WEEK_STARTS_MONDAY_UTC = true,
	-- GUESS: only brand-new players count as invitees ("a new friend"). An existing player who
	-- joins through an invite pays nothing, so re-inviting old friends can't farm tickets.
	INVITEE_MUST_BE_NEW = true,
	-- DataStore that records every invitee already rewarded (section 6.3 step 5)
	REWARD_LEDGER_STORE = "ReferralRewards_v1",

	-- Section 6.3 step 4. Inviter: 1 Golden Pile ticket. Invitee: 50% off the Flatbed (once).
	INVITER_TICKET = "GoldenPile",
	INVITEE_VOUCHER_ID = "voucher_flatbed_half",
	INVITEE_VOUCHER_TOW_TRUCK_ID = "tow_flatbed",
	INVITEE_VOUCHER_DISCOUNT = 0.5,
	-- Golden Pile ticket: one pile search with Good-or-better guaranteed (viral engine table)
	GOLDEN_PILE_MIN_RARITY = 3, -- Config/Rarities id 3 = Good

	-- Studio only (RunService:IsStudio()). Studio test players are not Roblox friends and can't
	-- arrive through a real invite, so these stand in for that. They do nothing in a live server.
	STUDIO_TREAT_ALL_AS_FRIENDS = true, -- every other test player counts as a friend for Crew Boost
	STUDIO_SIMULATE_REFERRAL = true, -- each new test player counts as invited by the first player
	STUDIO_REWARD_AFTER_SECONDS = 30, -- instead of 10 minutes
}
