--!strict
--[[
  DrivingTests
  Purpose:  Automated checks for prototype stage B (section 15.2 style):
            - stats come from parts: rarity and condition change them, empty sockets lower them
            - condition 30% gives about 70% of the 100% value (section 4.5)
            - upgraded parts beat basic parts; class letters line up with the overall rating
            - the gearbox model reaches top speed and more gears accelerate harder
            - two cars of the same model with different parts give clearly different drag times
              (section 4.5 "Done when")
            - the drag-run state machine: staging, lights, jump start, finish time, timeout
            - ground surfaces: dirt/grass/sand use the Off-road grip stat, tarmac uses Handling
            - tow trucks: every tier drivable with a hitch; towing rules (tier, distance, tow
              points, load share, wreck mix, which lift a towed wreck lands on)
            Runs in Studio on Play when Config/Game.RUN_TESTS_IN_STUDIO is true. Output: Output window.
  Doc:      Development guideline, section 4.5, 15.2 (Testing)
  Uses:     VehicleStats, DriveModel, DragSim, Config/Driving, Config/Towing, Config/Economy,
            Drive/DragRun, Drive/TowRules
  Used by:  Server bootstrap
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Driving = require(Shared.Config.Driving)
local VehicleStats = require(Shared.VehicleStats)
local DriveModel = require(Shared.DriveModel)
local DragSim = require(Shared.DragSim)
local Types = require(Shared.Types)
local DragRun = require(script.Parent.Parent.Drive.DragRun)
local TowRules = require(script.Parent.Parent.Drive.TowRules)
local Towing = require(Shared.Config.Towing)
local Economy = require(Shared.Config.Economy)

local SOCKETS = { "Engine", "Gearbox", "Wheels", "Suspension", "Exhaust", "Radiator" }
local BASIC = {
	Engine = "hatch_engine_i3",
	Gearbox = "hatch_gearbox_4spd",
	Wheels = "hatch_wheels_steel",
	Suspension = "hatch_susp_struts",
	Exhaust = "hatch_exhaust_single",
	Radiator = "hatch_radiator_dented",
}
local UPGRADED = {
	Engine = "hatch_engine_i4_turbo",
	Gearbox = "hatch_gearbox_6spd",
	Wheels = "hatch_wheels_alloy",
	Suspension = "hatch_susp_coilovers",
	Exhaust = "hatch_exhaust_twin",
	Radiator = "hatch_radiator_race",
}

local failures = 0

local function check(condition: boolean, message: string)
	if not condition then
		failures += 1
		warn(`[Tests] FAIL driving: {message}`)
	end
end

local function build(
	itemsBySocket: { [string]: string },
	rarity: number,
	condition: number,
	skip: { [string]: boolean }?
)
	local parts: { [string]: Types.PartInstance } = {}
	local project: Types.Project = { VehicleId = "car_hatch", Sockets = {} }
	for _, socket in SOCKETS do
		if not (skip and skip[socket]) then
			local uid = `uid_{socket}`
			parts[uid] = { ItemId = itemsBySocket[socket], Rarity = rarity, Condition = condition, HiddenFault = false }
			project.Sockets[socket] = uid
		end
	end
	local getPart = function(uid: string): Types.PartInstance?
		return parts[uid]
	end
	return project, getPart, parts
end

local function statsOf(
	itemsBySocket: { [string]: string },
	rarity: number,
	condition: number,
	skip: { [string]: boolean }?
)
	local project, getPart = build(itemsBySocket, rarity, condition, skip)
	return VehicleStats.Calculate(project, getPart)
end

local function dragTime(stats: VehicleStats.Stats): number
	return DragSim.Run(VehicleStats.ToChassis("car_hatch", stats), Driving.DRAG_LENGTH_STUDS).Time
end

local function testStats()
	-- Condition factor (section 4.5: 100% -> full, 30% -> about 70%)
	check(math.abs(VehicleStats.ConditionFactor(1) - 1) < 1e-9, "condition 100% should give factor 1.0")
	check(math.abs(VehicleStats.ConditionFactor(0.3) - 0.7) < 1e-9, "condition 30% should give factor 0.70")

	local basicUsed = statsOf(BASIC, 2, 1.0)
	check(
		basicUsed.TopSpeed == 44 and basicUsed.Acceleration == 44 and basicUsed.Handling == 44,
		`basic Used 100% should be 44 per stat, got TopSpeed {basicUsed.TopSpeed}`
	)
	check(basicUsed.Complete, "all six sockets filled should be Complete")
	check(basicUsed.Gears == 4, "4-speed gearbox should give 4 gears")

	local upgradedLegend = statsOf(UPGRADED, 5, 1.0)
	check(
		upgradedLegend.TopSpeed >= 95 and upgradedLegend.TopSpeed <= 100,
		`upgraded Legendary 100% should be ~100, got {upgradedLegend.TopSpeed}`
	)
	check(upgradedLegend.Class == "S", `upgraded Legendary should be class S, got {upgradedLegend.Class}`)
	check(upgradedLegend.Gears == 6, "6-speed gearbox should give 6 gears")

	local rusty30 = statsOf(BASIC, 1, 0.3)
	check(rusty30.Class == "D", `basic Rusty 30% should be class D, got {rusty30.Class}`)
	check(rusty30.Acceleration < basicUsed.Acceleration, "worse rarity/condition should lower Acceleration")

	local worn = statsOf(BASIC, 2, 0.3)
	local ratio = worn.Acceleration / basicUsed.Acceleration
	check(ratio > 0.65 and ratio < 0.75, `30% condition should give ~70% of the stat, got {ratio}`)

	local missingEngine = statsOf(BASIC, 2, 1.0, { Engine = true })
	check(not missingEngine.Complete, "a missing socket should make it incomplete")
	check(missingEngine.TopSpeed < basicUsed.TopSpeed, "a missing engine should lower TopSpeed")

	for _, stats in { basicUsed, upgradedLegend, rusty30 } do
		for _, name in Driving.STAT_NAMES do
			local value = (stats :: any)[name]
			check(value >= 0 and value <= 100, `{name} must stay within 0-100, got {value}`)
		end
	end

	-- "+12 Acceleration" preview
	local project, getPart, parts = build(BASIC, 2, 1.0)
	parts.spare_engine = { ItemId = "hatch_engine_i4_turbo", Rarity = 2, Condition = 1.0, HiddenFault = false }
	local diff = VehicleStats.Diff(project, getPart, "Engine", "spare_engine")
	check(#diff == 2 and diff[1].Delta == 14, `turbo engine swap should change 2 stats by +14, got {#diff}`)
end

local function testDriveModel()
	local params = VehicleStats.ToChassis("car_hatch", statsOf(BASIC, 2, 1.0))
	check(DriveModel.GearAt(params, 0).Gear == 1, "standing start should be first gear")
	check(DriveModel.GearAt(params, params.TopSpeed * 0.99).Gear == params.Gears, "near top speed should be top gear")
	check(DriveModel.GearAt(params, params.TopSpeed).DriveAccel == 0, "no drive force at the limiter")
	check(
		DriveModel.GearAt(params, 1).DriveAccel > DriveModel.GearAt(params, params.TopSpeed * 0.9).DriveAccel,
		"first gear should pull harder than top gear"
	)

	-- With the same engine, a 6-speed should beat a 4-speed (closer ratios)
	local four = table.clone(params)
	local six = table.clone(params)
	six.Gears = 6
	check(
		DragSim.Run(six, Driving.DRAG_LENGTH_STUDS).Time < DragSim.Run(four, Driving.DRAG_LENGTH_STUDS).Time,
		"6 gears should beat 4 gears"
	)

	-- Surfaces: tarmac uses Handling grip, dirt uses Off-road grip, sand is worse than dirt
	local offroadStats = statsOf(BASIC, 2, 1.0)
	local roadParams = VehicleStats.ToChassis("car_hatch", offroadStats)
	check(DriveModel.SurfaceFriction(roadParams, "Asphalt") == roadParams.TyreFriction, "tarmac uses tyre friction")
	check(
		DriveModel.SurfaceFriction(roadParams, "SmoothPlastic") == roadParams.TyreFriction,
		"unknown surfaces count as road"
	)
	check(
		DriveModel.SurfaceFriction(roadParams, "Sand") < DriveModel.SurfaceFriction(roadParams, "Ground"),
		"sand grips less than dirt"
	)
	local lifted = statsOf(UPGRADED, 2, 1.0)
	local liftedParams = VehicleStats.ToChassis("car_hatch", lifted)
	check(
		DriveModel.SurfaceFriction(liftedParams, "Ground") > DriveModel.SurfaceFriction(roadParams, "Ground"),
		"better Off-road grip must grip more on dirt"
	)
	check(
		DriveModel.SurfaceFriction(roadParams, "Ground") < DriveModel.SurfaceFriction(roadParams, "Asphalt"),
		"a basic car grips less on dirt than on tarmac"
	)

	-- The weakest possible car must still finish the strip
	local worst = DragSim.Run(VehicleStats.ToChassis("car_hatch", statsOf(BASIC, 1, 0.3)), Driving.DRAG_LENGTH_STUDS)
	check(worst.Finished, "the worst hatchback must finish the drag strip")

	-- Every vehicle class has a chassis, and a basic pickup finishes too
	local Vehicles = require(Shared.Config.Vehicles)
	for _, vehicle in Vehicles.List do
		check(Driving.Classes[vehicle.Id] ~= nil, `{vehicle.Id} needs a chassis class in Config/Driving.Classes`)
	end
	local pickupParts = {
		Engine = "pickup_engine_v6",
		Gearbox = "pickup_gearbox_5spd",
		Wheels = "pickup_wheels_steel",
		Suspension = "pickup_susp_leaf",
		Exhaust = "pickup_exhaust_single",
		Radiator = "pickup_radiator_stock",
	}
	local pickupProject, pickupGet = build(pickupParts, 1, 0.3)
	pickupProject.VehicleId = "car_pickup"
	local pickupStats = VehicleStats.Calculate(pickupProject, pickupGet)
	check(pickupStats.Complete and pickupStats.Gears == 5, "basic pickup should be complete with 5 gears")
	check(
		DragSim.Run(VehicleStats.ToChassis("car_pickup", pickupStats), Driving.DRAG_LENGTH_STUDS).Finished,
		"the worst pickup must finish the drag strip"
	)
end

local function testDragTimes()
	local starter = dragTime(statsOf(BASIC, 2, 0.6)) -- roughly the starter car fully filled
	local basicNew = dragTime(statsOf(BASIC, 2, 1.0))
	local upgraded = dragTime(statsOf(UPGRADED, 3, 1.0))
	local best = dragTime(statsOf(UPGRADED, 5, 1.0))
	print(
		string.format(
			"[Tests] Drag times (ideal): starter-ish %.2fs, basic Used 100%% %.2fs, upgraded Good %.2fs, upgraded Legendary %.2fs",
			starter,
			basicNew,
			upgraded,
			best
		)
	)
	-- "Clearly different": at least half a second apart between neighbouring builds
	check(starter - basicNew > 0.5, "repairing a worn car should be clearly faster at the strip")
	check(basicNew - upgraded > 0.5, "upgraded parts should be clearly faster at the strip")
	check(upgraded - best > 0.3, "Legendary should be faster than Good")
end

local function testDragRun()
	local L = 100
	local run = DragRun.new(L)
	-- Not still long enough: not staged yet
	run:Update(0, -5, 0, true)
	run:Update(0.5, -5, 0, true)
	check(run.State == "Staging", `expected Staging, got {run.State}`)
	run:Update(1.1, -5, 0, true)
	check(run.State == "Countdown", `expected Countdown after holding still, got {run.State}`)
	-- Lights: 3 ambers then green
	local greenAt = run.GreenAt :: number
	run:Update(greenAt - 0.01, -5, 0, true)
	check(run.State == "Countdown" and run:AmberCount(greenAt - 0.01) == 3, "three ambers just before green")
	run:Update(greenAt, -5, 0, true)
	check(run.State == "Racing", `expected Racing at green, got {run.State}`)
	-- Cross the finish between two samples: interpolate
	run:Update(greenAt + 4, 90, 30, true)
	run:Update(greenAt + 5, 110, 30, true)
	check(run.State == "Finished", `expected Finished, got {run.State}`)
	check(math.abs((run.Time :: number) - 4.5) < 1e-6, `expected 4.5 s, got {run.Time}`)

	-- Jump start: crossing the start line before green is a foul
	local jump = DragRun.new(L)
	jump:Update(0, -5, 0, true)
	jump:Update(1.1, -5, 0, true)
	jump:Update(1.3, 1, 10, true)
	check(jump.State == "Fouled", `expected Fouled for a jump start, got {jump.State}`)

	-- Leaving the lane mid-run aborts it
	local leave = DragRun.new(L)
	leave:Update(0, -5, 0, true)
	leave:Update(1.1, -5, 0, true)
	leave:Update(leave.GreenAt :: number, -5, 0, true)
	leave:Update((leave.GreenAt :: number) + 1, 20, 20, false)
	check(leave.State == "Aborted", `expected Aborted after leaving the lane, got {leave.State}`)

	-- Timeout
	local slow = DragRun.new(L)
	slow:Update(0, -5, 0, true)
	slow:Update(1.1, -5, 0, true)
	slow:Update(slow.GreenAt :: number, -5, 0, true)
	slow:Update((slow.GreenAt :: number) + Driving.DRAG_RUN_TIMEOUT + 1, 10, 1, true)
	check(slow.State == "Aborted", `expected Aborted after the timeout, got {slow.State}`)
end

local function testTowTrucks()
	-- Every enabled tow truck has a chassis class, fixed stats and a hitch; better tiers are better
	local lastOverall = -1
	for _, truck in Economy.TowTrucks do
		local class = Driving.Classes[truck.Id]
		local fixed = Driving.Trucks[truck.Id]
		check(class ~= nil and fixed ~= nil, `{truck.Id} needs Config/Driving.Classes and .Trucks entries`)
		if class and fixed then
			check(class.Hitch ~= nil, `{truck.Id} needs a Hitch point`)
			local stats = VehicleStats.FromFixed(fixed)
			check(stats.Overall > lastOverall, `{truck.Id} should rate higher than the tier below`)
			lastOverall = stats.Overall
			check(
				DragSim.Run(VehicleStats.ToChassis(truck.Id, stats), Driving.DRAG_LENGTH_STUDS).Finished,
				`{truck.Id} must finish the drag strip`
			)
		end
	end
end

local function testTowRules()
	local load: TowRules.Load = { RequiredTier = 2, MaxHitches = 2, Hitched = {} }
	check(not TowRules.CanHitch(load, 1, 1, 5), "a Rusty pickup must not hitch a tier-2 load")
	check(not TowRules.CanHitch(load, 1, 2, Towing.HITCH_DISTANCE + 1), "too far away must not hitch")
	check(TowRules.CanHitch(load, 1, 2, 5), "tier 2 truck close by should hitch")
	table.insert(load.Hitched, 1)
	check(not TowRules.CanHitch(load, 1, 3, 5), "the same player can't hitch twice")
	check(TowRules.CanHitch(load, 2, 3, 5), "a second truck can take the second tow point")
	table.insert(load.Hitched, 2)
	check(not TowRules.CanHitch(load, 3, 3, 5), "no third tow point on a 2-truck load")

	check(TowRules.TowMassPerTruck(700, 2) == 700 * Towing.TOW_LOAD_FACTOR / 2, "two trucks share the load")
	check(TowRules.TowMassPerTruck(700, 0) == 0, "no trucks, no load")

	check(TowRules.TierForVehicle("car_hatch") == 1, "any truck tows a hatchback wreck")
	check(TowRules.TierForVehicle("car_pickup") == 2, "pickup wrecks need the Flatbed")

	local rng = Random.new(7)
	local counts: { [string]: number } = {}
	for _ = 1, 4000 do
		local id = TowRules.PickWreckVehicle(rng)
		counts[id] = (counts[id] or 0) + 1
	end
	local hatchShare = (counts.car_hatch or 0) / 4000
	check(hatchShare > 0.7 and hatchShare < 0.8, `hatchback wrecks should be ~75%, got {hatchShare}`)

	local projects: { [string]: Types.Project } = {
		["1"] = { VehicleId = "car_hatch", Sockets = { Engine = "a" } },
		["3"] = { VehicleId = "car_hatch", Sockets = {} },
		["2"] = { VehicleId = "car_hatch", Sockets = {} },
	}
	check(TowRules.FreeLift(projects) == "2", "a towed wreck goes to the lowest empty lift")
	projects["2"].Sockets.Engine = "b"
	projects["3"].Sockets.Engine = "c"
	check(TowRules.FreeLift(projects) == nil, "no empty lift = nowhere to unload")
end

return function(): boolean
	failures = 0
	testTowTrucks()
	testTowRules()
	testStats()
	testDriveModel()
	testDragTimes()
	testDragRun()
	if failures == 0 then
		print("[Tests] Driving and drag strip tests passed")
	else
		warn(`[Tests] {failures} driving/drag strip test(s) FAILED (see above)`)
	end
	return failures == 0
end
