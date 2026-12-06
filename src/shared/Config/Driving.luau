--!strict
--[[
  Config/Driving
  Purpose:  Every tunable number for vehicle stats, the chassis and the drag strip.
  Doc:      Development guideline, section 4.5 (Driving and vehicle stats), 5.5 (Drag strip);
            Investment (Prototype stage B)
  Uses:     nothing
  Used by:  VehicleStats, DriveModel, DragSim, ChassisBuilder, DriveService, DragStripService,
            DragStripWorld, DriveController
  Notes:    Starting values; tune in playtests. Speeds are studs/s, accelerations studs/s².
            Change numbers HERE only.
]]

export type Range = { Min: number, Max: number }

export type ChassisClass = {
	-- Each physical value is lerped from Min (stat 0) to Max (stat 100).
	TopSpeed: Range, -- studs/s, from the TopSpeed stat
	PeakAccel: Range, -- studs/s² in first gear, from the Acceleration stat
	BrakeDecel: Range, -- studs/s², from the Braking stat
	SteerAngle: Range, -- degrees at standstill, from the Handling stat
	TyreFriction: Range, -- wheel friction on tarmac, from the Handling stat
	OffroadFriction: Range, -- wheel friction on loose ground (dirt, grass, sand), from OffroadGrip
	SpringStiffness: Range, -- multiplier on the stiffness that holds the car at SUSPENSION_SAG

	ReverseTopSpeed: number,
	DefaultGears: number, -- if the gearbox somehow has no Gears value
	DrivenWheels: string, -- "Front" | "Rear" | "All"

	-- Graybox body (studs). Replace with the real model later; keep the same names.
	BodySize: Vector3,
	CabinSize: Vector3,
	WheelRadius: number,
	WheelWidth: number,
	WheelBase: number, -- distance between front and rear axles
	TrackWidth: number, -- distance between left and right wheel centres
	BodyDensity: number, -- heavy, low body keeps the centre of mass low (no flipping)
	WheelDensity: number,
	SuspensionTravel: number, -- studs up and down from rest
	Hitch: Vector3?, -- tow point, relative to the point between the axles at axle height (tow trucks)
	BodyColor: Color3?, -- graybox colour; project cars use their paint job instead
}

-- Tow trucks are owned, not built, so their stats are fixed here instead of coming from parts.
export type TruckStats = {
	TopSpeed: number,
	Acceleration: number,
	Handling: number,
	Braking: number,
	OffroadGrip: number,
	Cooling: number,
	Gears: number,
}

local Driving = {
	-- Section 4.5: "value fitted = base × rarity multiplier × condition factor".
	-- This is a PERFORMANCE multiplier, much flatter than the sale value multiplier.
	RarityPerformance = {
		[1] = 0.85, -- Rusty
		[2] = 1.00, -- Used
		[3] = 1.10, -- Good
		[4] = 1.22, -- Mint
		[5] = 1.35, -- Legendary
	} :: { [number]: number },

	-- Condition factor: 100% condition = 1.0, CONDITION_FACTOR_AT_MIN at Economy.CONDITION_MIN (30%).
	-- Section 4.5: "30% condition gives about 70%".
	CONDITION_FACTOR_AT_MIN = 0.70,

	STAT_NAMES = { "TopSpeed", "Acceleration", "Handling", "Braking", "OffroadGrip", "Cooling" },
	STAT_LABELS = {
		TopSpeed = "Top speed",
		Acceleration = "Acceleration",
		Handling = "Handling",
		Braking = "Braking",
		OffroadGrip = "Off-road grip",
		Cooling = "Cooling",
	} :: { [string]: string },

	-- Overall rating = weighted average of the stats; class from the overall.
	OVERALL_WEIGHTS = {
		TopSpeed = 1.0,
		Acceleration = 1.0,
		Handling = 1.0,
		Braking = 0.6,
		OffroadGrip = 0.4,
		Cooling = 0.4,
	} :: { [string]: number },
	CLASSES = { -- lowest overall needed for each class, best first
		{ Name = "S", MinOverall = 85 },
		{ Name = "A", MinOverall = 70 },
		{ Name = "B", MinOverall = 55 },
		{ Name = "C", MinOverall = 40 },
		{ Name = "D", MinOverall = 0 },
	},

	-- Gearbox model (DriveModel). Gear n tops out at TopSpeed × (n / gears) ^ GEAR_SPREAD.
	-- Force in a gear = PeakAccel × min(1, (TopSpeed × GEAR_FULL_FORCE_FRACTION / gear top speed) ^ GEAR_FORCE_FALLOFF),
	-- so more, closer gears keep the engine in its strong range and accelerate harder.
	GEAR_SPREAD = 0.8,
	GEAR_FULL_FORCE_FRACTION = 0.25,
	GEAR_FORCE_FALLOFF = 0.6,
	IDLE_RPM = 900,
	REDLINE_RPM = 6500,
	-- Resistances used by DriveModel/DragSim and by the client controller when coasting.
	ROLLING_DECEL = 2, -- studs/s²
	AERO_DRAG = 0.0008, -- studs/s² per (studs/s)²
	COAST_BRAKE_DECEL = 6, -- engine braking with no throttle

	-- Ground surfaces (section 4.5: off-road grip). The client raycasts under each wheel and sets
	-- its friction: "Road" surfaces use TyreFriction (Handling); "Loose" ones use OffroadFriction
	-- (Off-road grip stat) × Factor. Names are Enum.Material names (terrain or parts).
	-- Anything not listed counts as Road with Factor 1.
	SURFACES = {
		Asphalt = { Kind = "Road", Factor = 1 },
		Pavement = { Kind = "Road", Factor = 1 },
		Concrete = { Kind = "Road", Factor = 1 },
		Cobblestone = { Kind = "Road", Factor = 0.95 },
		Brick = { Kind = "Road", Factor = 0.95 },
		Slate = { Kind = "Road", Factor = 0.95 },
		Basalt = { Kind = "Road", Factor = 0.95 },
		Ground = { Kind = "Loose", Factor = 1 }, -- dirt trails
		Rock = { Kind = "Loose", Factor = 1 },
		Pebble = { Kind = "Loose", Factor = 0.95 },
		Grass = { Kind = "Loose", Factor = 0.9 },
		LeafyGrass = { Kind = "Loose", Factor = 0.85 },
		Sand = { Kind = "Loose", Factor = 0.7 },
		Sandstone = { Kind = "Loose", Factor = 0.9 },
		Mud = { Kind = "Loose", Factor = 0.6 },
		Snow = { Kind = "Loose", Factor = 0.55 },
		Glacier = { Kind = "Loose", Factor = 0.4 },
		Ice = { Kind = "Loose", Factor = 0.3 },
	} :: { [string]: { Kind: string, Factor: number } },
	SURFACE_CHECK_INTERVAL = 0.1, -- seconds between wheel ground checks (client)

	-- Steering gets tighter at speed so fast cars don't spin out.
	STEER_SPEED_FALLOFF = 0.55, -- at top speed the steer angle is (1 - this) of the standstill angle
	STEER_RATE = 3, -- how fast the wheels turn, radians/s
	-- If a car drives BACKWARDS on W, flip WHEEL_SPIN_SIGN; if it steers the wrong way, flip STEER_SIGN.
	WHEEL_SPIN_SIGN = -1,
	STEER_SIGN = -1,
	REVERSE_ACCEL_FRACTION = 0.5, -- reverse pulls with this share of PeakAccel
	PARKING_BRAKE_DECEL = 60, -- holds an empty car still (server)

	-- Suspension: springs are sized from the car's mass so it sits SUSPENSION_SAG studs down.
	SUSPENSION_SAG = 0.5,
	SUSPENSION_DAMPING_RATIO = 0.6,

	Classes = {
		-- Dimensions match the 3D model layouts (Models thread): hatchback 15 long, wheelbase 9.6,
		-- track 6.2, wheel radius 1.45; pickup 18 long, wheelbase 11.6, track 6.6, radius 1.75.
		car_hatch = {
			TopSpeed = { Min = 70, Max = 160 },
			PeakAccel = { Min = 20, Max = 70 },
			BrakeDecel = { Min = 35, Max = 110 },
			SteerAngle = { Min = 22, Max = 36 },
			TyreFriction = { Min = 0.8, Max = 1.6 },
			OffroadFriction = { Min = 0.35, Max = 1.15 },
			SpringStiffness = { Min = 0.8, Max = 1.4 },
			ReverseTopSpeed = 25,
			DefaultGears = 4,
			DrivenWheels = "Front",
			BodySize = Vector3.new(6.4, 1.6, 14),
			CabinSize = Vector3.new(5.6, 2.4, 7),
			WheelRadius = 1.45,
			WheelWidth = 1,
			WheelBase = 9.6,
			TrackWidth = 6.2,
			BodyDensity = 2,
			WheelDensity = 1,
			SuspensionTravel = 0.6,
		},
		car_pickup = { -- GUESSES until the pickup is playtested: slower, heavier, rear-wheel drive
			TopSpeed = { Min = 60, Max = 140 },
			PeakAccel = { Min = 18, Max = 62 },
			BrakeDecel = { Min = 30, Max = 95 },
			SteerAngle = { Min = 20, Max = 32 },
			TyreFriction = { Min = 0.8, Max = 1.5 },
			OffroadFriction = { Min = 0.35, Max = 1.15 },
			SpringStiffness = { Min = 0.7, Max = 1.2 },
			ReverseTopSpeed = 22,
			DefaultGears = 5,
			DrivenWheels = "Rear",
			BodySize = Vector3.new(7, 1.8, 17),
			CabinSize = Vector3.new(6.2, 2.8, 5.5),
			WheelRadius = 1.75,
			WheelWidth = 1.2,
			WheelBase = 11.6,
			TrackWidth = 6.6,
			BodyDensity = 2.2,
			WheelDensity = 1,
			SuspensionTravel = 0.9,
		},
		-- Tow trucks (section 5.4). Dimensions and hitch points from Models/VehicleLayouts.
		tow_rusty = { -- shares the pickup layout
			TopSpeed = { Min = 50, Max = 120 },
			PeakAccel = { Min = 16, Max = 55 },
			BrakeDecel = { Min = 30, Max = 90 },
			SteerAngle = { Min = 20, Max = 32 },
			TyreFriction = { Min = 0.9, Max = 1.5 },
			OffroadFriction = { Min = 0.35, Max = 1.15 },
			SpringStiffness = { Min = 0.8, Max = 1.2 },
			ReverseTopSpeed = 22,
			DefaultGears = 4,
			DrivenWheels = "Rear",
			BodySize = Vector3.new(7, 1.8, 17),
			CabinSize = Vector3.new(6.2, 2.8, 5.5),
			WheelRadius = 1.75,
			WheelWidth = 1.2,
			WheelBase = 11.6,
			TrackWidth = 6.6,
			BodyDensity = 2.2,
			WheelDensity = 1,
			SuspensionTravel = 0.9,
			Hitch = Vector3.new(0, -0.3, 9.6),
			BodyColor = Color3.fromRGB(150, 95, 60), -- rust
		},
		tow_flatbed = {
			TopSpeed = { Min = 50, Max = 120 },
			PeakAccel = { Min = 16, Max = 55 },
			BrakeDecel = { Min = 30, Max = 90 },
			SteerAngle = { Min = 18, Max = 30 },
			TyreFriction = { Min = 0.9, Max = 1.5 },
			OffroadFriction = { Min = 0.35, Max = 1.15 },
			SpringStiffness = { Min = 0.9, Max = 1.3 },
			ReverseTopSpeed = 20,
			DefaultGears = 5,
			DrivenWheels = "Rear",
			BodySize = Vector3.new(7.4, 2, 23),
			CabinSize = Vector3.new(7, 3.4, 5.5),
			WheelRadius = 1.9,
			WheelWidth = 1.4,
			WheelBase = 14,
			TrackWidth = 7,
			BodyDensity = 2.4,
			WheelDensity = 1,
			SuspensionTravel = 0.9,
			Hitch = Vector3.new(0, -0.2, 12.4),
			BodyColor = Color3.fromRGB(230, 150, 30), -- tow-truck orange
		},
		tow_wrecker = {
			TopSpeed = { Min = 50, Max = 120 },
			PeakAccel = { Min = 18, Max = 60 },
			BrakeDecel = { Min = 30, Max = 95 },
			SteerAngle = { Min = 18, Max = 30 },
			TyreFriction = { Min = 1.0, Max = 1.6 },
			OffroadFriction = { Min = 0.35, Max = 1.15 },
			SpringStiffness = { Min = 1.0, Max = 1.4 },
			ReverseTopSpeed = 20,
			DefaultGears = 6,
			DrivenWheels = "All",
			BodySize = Vector3.new(7.4, 2, 20),
			CabinSize = Vector3.new(7, 3.4, 5.5),
			WheelRadius = 1.9,
			WheelWidth = 1.4,
			WheelBase = 12,
			TrackWidth = 7,
			BodyDensity = 2.6,
			WheelDensity = 1,
			SuspensionTravel = 0.9,
			Hitch = Vector3.new(0, -0.6, 11.4),
			BodyColor = Color3.fromRGB(200, 40, 40), -- wrecker red
		},
	} :: { [string]: ChassisClass },

	-- Fixed tow truck stats (0-100), keyed by Config/Economy.TowTrucks Id. GUESSES: slow and
	-- sure-footed, each tier a step better. They map through the classes above like project cars.
	Trucks = {
		tow_rusty = {
			TopSpeed = 35,
			Acceleration = 40,
			Handling = 40,
			Braking = 45,
			OffroadGrip = 55,
			Cooling = 45,
			Gears = 4,
		},
		tow_flatbed = {
			TopSpeed = 50,
			Acceleration = 50,
			Handling = 45,
			Braking = 60,
			OffroadGrip = 55,
			Cooling = 60,
			Gears = 5,
		},
		tow_wrecker = {
			TopSpeed = 55,
			Acceleration = 70,
			Handling = 50,
			Braking = 70,
			OffroadGrip = 70,
			Cooling = 75,
			Gears = 6,
		},
	} :: { [string]: TruckStats },

	-- Driving session rules (DriveService)
	DESPAWN_EMPTY_SECONDS = 120, -- a car nobody sits in is returned after this long
	FLIP_COOLDOWN_SECONDS = 3,
	-- Anti-exploit (section 13): the driver owns the physics, so the server checks speed.
	SPEED_CHECK_INTERVAL = 0.25,
	SPEED_TOLERANCE = 1.25, -- flag if faster than TopSpeed × this (+ SPEED_TOLERANCE_FLAT)
	SPEED_TOLERANCE_FLAT = 15,

	-- Display: 1 stud = 0.28 m (Roblox's character scale), so studs/s × 0.626 = mph.
	METERS_PER_STUD = 0.28,
	MPH_PER_STUD_PER_SECOND = 0.28 * 2.23694,

	-- Drag strip (section 5.5): a quarter mile = 402.3 m = 1,437 studs at 0.28 m/stud.
	DRAG_LENGTH_STUDS = 1437,
	DRAG_LANES = 2,
	DRAG_LANE_WIDTH = 16,
	DRAG_STAGE_DEPTH = 24, -- the staging box: this many studs behind the start line
	DRAG_STAGE_HOLD_SECONDS = 1, -- sit still in the staging box this long to start the lights
	DRAG_STAGE_MAX_SPEED = 2, -- studs/s that still counts as "still"
	DRAG_AMBER_SECONDS = 0.5, -- each of the 3 amber lights
	DRAG_RUN_TIMEOUT = 60, -- abort a run that takes longer than this
	DRAG_MIN_TIME_FACTOR = 0.85, -- reject times faster than 85% of the ideal simulated time
	DRAG_LEADERBOARD_SIZE = 5,
}

return Driving
