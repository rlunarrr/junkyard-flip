--!strict
--[[
  Config/Towing
  Purpose:  Every tunable number for hitching and pulling things with a tow truck: wrecks in the
            graybox, and the bus Heavy Haul through TowService's API.
  Doc:      Development guideline, section 5.4 (Tow trucks), 6.2 (Heavy Hauls)
  Uses:     nothing
  Used by:  TowService, TowRules, TowWorld, DriveController, DrivingTests
  Notes:    Marked GUESS = not in the plan; starting values to tune in playtests.
]]

export type TowableKind = {
	Mass: number, -- what the towed thing weighs (its density is set to hit this), GUESS
	Size: Vector3, -- graybox block
	Color: Color3,
}

return {
	-- Hitching: the truck's hitch ball must be this close to the towable's TowPoint.
	HITCH_DISTANCE = 12, -- GUESS
	ROD_MIN_LENGTH = 3, -- the tow bar is at least this long (stops the load hitting the truck)
	-- Towed things slide on low friction so a truck can pull them (no wheels in the graybox).
	TOWED_FRICTION = 0.05,
	-- Share of the towed mass a truck's engine "feels": with 1.0 a hitched truck accelerates as if
	-- the load weighed nothing extra; lower = towing is slower. Divided between all hitched trucks.
	TOW_LOAD_FACTOR = 0.6, -- GUESS

	-- Wrecks you can tow home whole (section 5.4: towing whole vehicles home). Delivering one to
	-- your garage turns an EMPTY lift into that vehicle with some parts already fitted. GUESS.
	WRECK_SPAWN_WEIGHTS = { car_hatch = 3, car_pickup = 1 } :: { [string]: number },
	-- Where towable wrecks spawn (map x/z; height comes from the ground). Inside the scrapyard
	-- (Config/Map.SCRAPYARD_CENTER -820, 0), clear of the search area, landmarks and haul spots.
	WRECK_SPOTS = { { x = -830, z = -75 }, { x = -830, z = 85 } },
	WRECK_RESPAWN_SECONDS = 120,
	WRECK_ABANDON_SECONDS = 90, -- left unhitched this long away from its spot = goes back
	WRECK_PARTS_MIN = 2,
	WRECK_PARTS_MAX = 3,
	DELIVER_DISTANCE = 45, -- studs from your garage plot's centre

	CHECK_INTERVAL = 0.25, -- delivery / ownership / abandon checks

	Kinds = {
		car_hatch = { Mass = 250, Size = Vector3.new(7, 4, 15), Color = Color3.fromRGB(110, 120, 140) },
		car_pickup = { Mass = 350, Size = Vector3.new(7.6, 4.6, 18), Color = Color3.fromRGB(120, 110, 100) },
		bus = { Mass = 700, Size = Vector3.new(10, 10, 34), Color = Color3.fromRGB(230, 170, 40) },
	} :: { [string]: TowableKind },
}
