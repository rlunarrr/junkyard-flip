--!strict
--[[
  DriveModel
  Purpose:  The engine and gearbox maths, with no Instances: which gear a car is in at a speed,
            how hard it can accelerate there, and the RPM to show. Automatic gearbox. Also tyre
            friction per ground surface (Off-road grip on dirt, grass, sand...).
  Doc:      Development guideline, section 4.5 (Driving and vehicle stats: top speed, acceleration)
  Uses:     Config/Driving, VehicleStats (ChassisParams type)
  Used by:  DriveController (client, sets wheel motors), DragSim (server/tests), DrivingTests
]]

local Driving = require(script.Parent.Config.Driving)
local VehicleStats = require(script.Parent.VehicleStats)

export type GearState = {
	Gear: number,
	Rpm: number,
	DriveAccel: number, -- studs/s² the engine can give at this speed and full throttle
}

local DriveModel = {}

function DriveModel.GearTopSpeed(params: VehicleStats.ChassisParams, gear: number): number
	return params.TopSpeed * (gear / params.Gears) ^ Driving.GEAR_SPREAD
end

-- Lowest gear whose top speed is above the current speed (an automatic shifts up as soon as it can).
function DriveModel.GearAt(params: VehicleStats.ChassisParams, speed: number): GearState
	local absSpeed = math.abs(speed)
	local gear = params.Gears
	for g = 1, params.Gears do
		if absSpeed < DriveModel.GearTopSpeed(params, g) then
			gear = g
			break
		end
	end
	local gearTop = DriveModel.GearTopSpeed(params, gear)
	local gearLow = if gear > 1 then DriveModel.GearTopSpeed(params, gear - 1) * 0.7 else 0
	local rpmAlpha = math.clamp((absSpeed - gearLow) / math.max(gearTop - gearLow, 1), 0, 1)

	-- Taller gears give less force at the wheels; full force up to GEAR_FULL_FORCE_FRACTION of top speed.
	local fullForceTop = params.TopSpeed * Driving.GEAR_FULL_FORCE_FRACTION
	local accel = params.PeakAccel * math.min(1, (fullForceTop / gearTop) ^ Driving.GEAR_FORCE_FALLOFF)
	if absSpeed >= params.TopSpeed then
		accel = 0 -- at the limiter
	end
	return {
		Gear = gear,
		Rpm = Driving.IDLE_RPM + (Driving.REDLINE_RPM - Driving.IDLE_RPM) * rpmAlpha,
		DriveAccel = accel,
	}
end

-- Tyre friction on a ground material (Enum.Material name), section 4.5 off-road grip.
function DriveModel.SurfaceFriction(params: VehicleStats.ChassisParams, materialName: string): number
	local surface = Driving.SURFACES[materialName]
	if not surface then
		return params.TyreFriction
	end
	local base = if surface.Kind == "Loose" then params.OffroadFriction else params.TyreFriction
	return math.clamp(base * surface.Factor, 0.05, 2)
end

-- Losses that always act against motion (rolling + air), studs/s².
function DriveModel.Resistance(speed: number): number
	return Driving.ROLLING_DECEL + Driving.AERO_DRAG * speed * speed
end

return DriveModel
