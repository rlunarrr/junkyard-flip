--!strict
--[[
  Config/HeavyHauls
  Purpose:  Heavy Haul numbers: spawn timer, two-player chain securing, towing, loot.
  Doc:      Development guideline, section 6.2 (Heavy Hauls), 4.1 (Scavenging table), 8 (Bus)
  Uses:     nothing (Config/Towing has the bus's Mass and HITCH_DISTANCE)
  Used by:  HeavyHaulService, Lib/HeavyHaulRules, HeavyHaulController, Tests/CrewTests
  Notes:    Version 1 has one haul: a bus in the scrapyard that any two tow trucks can pull.
            Marked GUESS = not in the plan; starting values to tune in playtests.
]]

export type HaulType = {
	Id: string,
	DisplayName: string,
	RequiredTowTruckTier: number, -- 1 = any tow truck (Rusty pickup)
	HooksNeeded: number,
	Size: Vector3, -- graybox block size
	Color: Color3,
}

return {
	-- Section 6.2 step 1
	SPAWN_INTERVAL = 10 * 60,
	FIRST_SPAWN_DELAY = 60, -- GUESS: first bus a minute after the server starts
	STUDIO_FIRST_SPAWN_DELAY = 5, -- Studio only, so a test doesn't wait
	-- GUESS: if nobody has hooked the bus when the timer fires again, it moves to a new spot.

	-- Section 6.2 step 2
	HOOK_HOLD_SECONDS = 1, -- GUESS
	SECURE_HOLD_SECONDS = 2, -- GUESS: length of the "Secure chains" hold
	SECURE_MAX_DISTANCE = 20, -- studs between the two players (plan)
	SECURE_GRACE_SECONDS = 0.75, -- GUESS: one hold may finish this long before the other
	PROMPT_DISTANCE = 24, -- GUESS: prompts sit on the front tow point; drivers sit a truck-length away

	-- Towing (section 5.4 / 6.2): real tow trucks through TowService. Each player backs their
	-- truck's hitch ball up to the bus's front tow point (Config/Towing.HITCH_DISTANCE) and hooks
	-- up; when the chains are secured, both trucks are hitched and pull it together.
	TOW_POINT_HEIGHT = 2, -- studs above the bus's bottom face, near hitch-ball height. GUESS
	UNHOOK_DISTANCE = 45, -- GUESS: before securing, a hook drops if the truck's hitch goes this far
	ABANDON_SECONDS = 90, -- GUESS: bus left away from its spot, unhitched, this long = goes back
	ARRIVE_DISTANCE = 40, -- studs from the garage plot centre
	CHECK_INTERVAL = 0.25, -- delivery and unhitch checks

	-- Section 6.2 step 3 / 4.1 table: each player gets their own 5-8 parts, rarity one step better
	LOOT_PARTS_MIN = 5,
	LOOT_PARTS_MAX = 8,
	RARITY_STEPS_BETTER = 1, -- roll normally, then move up this many tiers (capped at Legendary)

	-- Analytics: "Heavy Haul seen" when a player comes this close (section 15.1 CrewHaul funnel)
	SEEN_DISTANCE = 80,

	Types = {
		bus = {
			Id = "bus",
			DisplayName = "Bus",
			RequiredTowTruckTier = 1,
			HooksNeeded = 2,
			Size = Vector3.new(10, 10, 34),
			Color = Color3.fromRGB(230, 170, 40), -- faded school-bus yellow
		},
	} :: { [string]: HaulType },
	VERSION_1_TYPE = "bus",
}
