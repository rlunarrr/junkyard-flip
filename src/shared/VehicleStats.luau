--!strict
--[[
  VehicleStats
  Purpose:  Turns the parts fitted to ONE vehicle into its driving stats (0-100 each), an overall
            rating and class (D-S), and the physical chassis values those stats produce.
            stat = sum over fitted parts of (item points × rarity performance × condition factor)
  Doc:      Development guideline, section 4.5 (Driving and vehicle stats)
  Uses:     Config/Driving, Config/Items, Config/Vehicles, Config/Economy, Types
  Used by:  DriveService (authoritative, at spawn), DragStripService, DragSim,
            DriveController and UIController (preview only), DrivingTests
  Notes:    Shared and pure (no Instances) so the client can preview and tests can run anywhere.
            The server always recomputes from saved data when a car spawns.
]]

local Config = script.Parent.Config
local Driving = require(Config.Driving)
local Items = require(Config.Items)
local Vehicles = require(Config.Vehicles)
local Economy = require(Config.Economy)
local Types = require(script.Parent.Types)

export type Stats = {
	TopSpeed: number,
	Acceleration: number,
	Handling: number,
	Braking: number,
	OffroadGrip: number,
	Cooling: number,
	Overall: number,
	Class: string,
	Gears: number,
	Complete: boolean,
}

-- Physical values for the chassis, written as attributes on the car at spawn (section 4.5).
export type ChassisParams = {
	VehicleId: string,
	TopSpeed: number, -- studs/s
	PeakAccel: number, -- studs/s², first gear
	BrakeDecel: number, -- studs/s²
	SteerAngle: number, -- degrees
	TyreFriction: number,
	OffroadFriction: number, -- loose-ground friction before the surface factor
	SpringStiffnessMult: number,
	ReverseTopSpeed: number,
	Gears: number,
}

local VehicleStats = {}

local function lerp(range: Driving.Range, alpha: number): number
	return range.Min + (range.Max - range.Min) * math.clamp(alpha, 0, 1)
end

-- 1.0 at 100% condition, CONDITION_FACTOR_AT_MIN at the lowest possible condition, linear between.
function VehicleStats.ConditionFactor(condition: number): number
	local low = Economy.CONDITION_MIN
	local alpha = math.clamp((condition - low) / (1 - low), 0, 1)
	return Driving.CONDITION_FACTOR_AT_MIN + (1 - Driving.CONDITION_FACTOR_AT_MIN) * alpha
end

function VehicleStats.PartMultiplier(part: Types.PartInstance): number
	local rarity = Driving.RarityPerformance[part.Rarity] or 1
	return rarity * VehicleStats.ConditionFactor(part.Condition)
end

function VehicleStats.ClassFor(overall: number): string
	for _, class in Driving.CLASSES do
		if overall >= class.MinOverall then
			return class.Name
		end
	end
	return "D"
end

function VehicleStats.Calculate(project: Types.Project, getPart: (string) -> Types.PartInstance?): Stats
	local vehicle = Vehicles.ById[project.VehicleId]
	assert(vehicle, `Unknown vehicle {project.VehicleId}`)
	local class = Driving.Classes[project.VehicleId]

	local sums: { [string]: number } = {}
	for _, name in Driving.STAT_NAMES do
		sums[name] = 0
	end
	local gears = if class then class.DefaultGears else 4
	local complete = true

	for _, socket in vehicle.Sockets do
		local uid = project.Sockets[socket]
		local part = if uid then getPart(uid) else nil
		local item = part and Items.ById[part.ItemId]
		if part and item then
			local mult = VehicleStats.PartMultiplier(part)
			for name, points in item.Stats do
				if sums[name] then
					sums[name] += points * mult
				end
			end
			if item.Gears then
				gears = item.Gears
			end
		else
			complete = false
		end
	end

	local overallSum, weightSum = 0, 0
	for _, name in Driving.STAT_NAMES do
		local value = math.clamp(math.floor(sums[name] + 0.5), 0, 100)
		sums[name] = value
		local weight = Driving.OVERALL_WEIGHTS[name] or 0
		overallSum += value * weight
		weightSum += weight
	end
	local overall = if weightSum > 0 then math.floor(overallSum / weightSum + 0.5) else 0

	return {
		TopSpeed = sums.TopSpeed,
		Acceleration = sums.Acceleration,
		Handling = sums.Handling,
		Braking = sums.Braking,
		OffroadGrip = sums.OffroadGrip,
		Cooling = sums.Cooling,
		Overall = overall,
		Class = VehicleStats.ClassFor(overall),
		Gears = gears,
		Complete = complete,
	}
end

-- Stats for something with fixed numbers instead of parts (tow trucks, Config/Driving.Trucks).
function VehicleStats.FromFixed(fixed: Driving.TruckStats): Stats
	local overallSum, weightSum = 0, 0
	for _, name in Driving.STAT_NAMES do
		local weight = Driving.OVERALL_WEIGHTS[name] or 0
		overallSum += (fixed :: any)[name] * weight
		weightSum += weight
	end
	local overall = math.floor(overallSum / weightSum + 0.5)
	return {
		TopSpeed = fixed.TopSpeed,
		Acceleration = fixed.Acceleration,
		Handling = fixed.Handling,
		Braking = fixed.Braking,
		OffroadGrip = fixed.OffroadGrip,
		Cooling = fixed.Cooling,
		Overall = overall,
		Class = VehicleStats.ClassFor(overall),
		Gears = fixed.Gears,
		Complete = true,
	}
end

function VehicleStats.ToChassis(vehicleId: string, stats: Stats): ChassisParams
	local class = Driving.Classes[vehicleId]
	assert(class, `No chassis class for {vehicleId} in Config/Driving.Classes`)
	return {
		VehicleId = vehicleId,
		TopSpeed = lerp(class.TopSpeed, stats.TopSpeed / 100),
		PeakAccel = lerp(class.PeakAccel, stats.Acceleration / 100),
		BrakeDecel = lerp(class.BrakeDecel, stats.Braking / 100),
		SteerAngle = lerp(class.SteerAngle, stats.Handling / 100),
		TyreFriction = lerp(class.TyreFriction, stats.Handling / 100),
		OffroadFriction = lerp(class.OffroadFriction, stats.OffroadGrip / 100),
		SpringStiffnessMult = lerp(class.SpringStiffness, stats.Handling / 100),
		ReverseTopSpeed = class.ReverseTopSpeed,
		Gears = stats.Gears,
	}
end

-- Stat changes if `uid` were fitted to `socket` (for "+12 Acceleration" in the part picker).
-- Returns only the stats that change, as { Name, Delta }, biggest change first.
function VehicleStats.Diff(
	project: Types.Project,
	getPart: (string) -> Types.PartInstance?,
	socket: string,
	uid: string
): { { Name: string, Delta: number } }
	local before = VehicleStats.Calculate(project, getPart) :: any
	local sockets = table.clone(project.Sockets)
	sockets[socket] = uid
	local after = VehicleStats.Calculate({ VehicleId = project.VehicleId, Sockets = sockets }, getPart) :: any
	local changes = {}
	for _, name in Driving.STAT_NAMES do
		local delta = after[name] - before[name]
		if delta ~= 0 then
			table.insert(changes, { Name = name, Delta = delta })
		end
	end
	table.sort(changes, function(a, b)
		return math.abs(a.Delta) > math.abs(b.Delta)
	end)
	return changes
end

return VehicleStats
