--!strict
--[[
  DragSim
  Purpose:  A straight-line simulation of a drag run with the same engine maths the real car uses
            (DriveModel). Gives the ideal time a car could do over a distance.
  Doc:      Development guideline, section 4.5 (timers), 13 (server checks), 15.2 (tests)
  Uses:     DriveModel, VehicleStats (ChassisParams type)
  Used by:  DragStripService (rejects impossible times), DriveController (shows an estimate),
            DrivingTests (two builds give clearly different times)
  Notes:    Ignores wheelspin and the launch, so real runs are a bit SLOWER than this. That is what
            makes it a safe lower bound for the anti-cheat check.
]]

local DriveModel = require(script.Parent.DriveModel)
local VehicleStats = require(script.Parent.VehicleStats)

export type Result = { Time: number, TrapSpeed: number, Finished: boolean }

local DragSim = {}

local STEP = 1 / 120
local MAX_TIME = 120

function DragSim.Run(params: VehicleStats.ChassisParams, distance: number): Result
	local t, x, v = 0, 0, 0
	while x < distance and t < MAX_TIME do
		local gear = DriveModel.GearAt(params, v)
		local accel = gear.DriveAccel - DriveModel.Resistance(v)
		local newV = math.min(math.max(v + accel * STEP, 0), params.TopSpeed)
		local newX = x + (v + newV) / 2 * STEP
		if newX >= distance then
			-- interpolate the exact crossing inside this step
			local fraction = (distance - x) / math.max(newX - x, 1e-6)
			return { Time = t + STEP * fraction, TrapSpeed = v + (newV - v) * fraction, Finished = true }
		end
		x, v, t = newX, newV, t + STEP
	end
	return { Time = t, TrapSpeed = v, Finished = x >= distance }
end

return DragSim
