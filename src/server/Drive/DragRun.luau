--!strict
--[[
  DragRun
  Purpose:  One drag strip run as a plain state machine, fed with samples of the car's position
            along the lane. No Instances, so it is fully testable.
              Staging   -> car sits still in the staging box for DRAG_STAGE_HOLD_SECONDS
              Countdown -> 3 amber lights, DRAG_AMBER_SECONDS each (leave early = Fouled)
              Racing    -> green; the clock starts AT GREEN, so reaction time counts
              Finished  -> front of the car crossed the finish line (time interpolated between samples)
              Fouled / Aborted -> jump start / left the lane, the driver got out, or timed out
  Doc:      Development guideline, section 4.5 (timers), 5.5 (Drag strip)
  Uses:     Config/Driving
  Used by:  DragStripService, DrivingTests
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Driving = require(ReplicatedStorage.Shared.Config.Driving)

export type State = "Staging" | "Countdown" | "Racing" | "Finished" | "Fouled" | "Aborted"

local DragRun = {}
DragRun.__index = DragRun

export type DragRun = typeof(setmetatable(
	{} :: {
		Length: number,
		State: State,
		StillSince: number?,
		CountdownAt: number?,
		GreenAt: number?,
		Time: number?, -- seconds from green to the finish line
		TrapSpeed: number?,
		MaxSpeed: number,
		Reason: string?,
		LastT: number?,
		LastD: number?,
		LastSpeed: number?,
	},
	DragRun
))

function DragRun.new(length: number): DragRun
	return setmetatable({
		Length = length,
		State = "Staging" :: State,
		MaxSpeed = 0,
	}, DragRun)
end

function DragRun.IsDone(self: DragRun): boolean
	return self.State == "Finished" or self.State == "Fouled" or self.State == "Aborted"
end

-- Number of amber lights lit at time `now` (0-3) during the countdown.
function DragRun.AmberCount(self: DragRun, now: number): number
	if self.State ~= "Countdown" or not self.CountdownAt then
		return if self.State == "Racing" or self.State == "Finished" then 3 else 0
	end
	return math.clamp(math.floor((now - self.CountdownAt) / Driving.DRAG_AMBER_SECONDS) + 1, 0, 3)
end

local function finish(self: DragRun, state: State, reason: string?)
	self.State = state
	self.Reason = reason
end

-- now: seconds (any clock); distance: studs the FRONT of the car is past the start line
-- (negative = behind it); speed: studs/s; inLane: still inside this lane and driven by its racer.
function DragRun.Update(self: DragRun, now: number, distance: number, speed: number, inLane: boolean)
	if self:IsDone() then
		return
	end

	if self.State == "Staging" then
		local inBox = inLane and distance <= 0 and distance >= -Driving.DRAG_STAGE_DEPTH
		if inBox and math.abs(speed) <= Driving.DRAG_STAGE_MAX_SPEED then
			self.StillSince = self.StillSince or now
			if now - (self.StillSince :: number) >= Driving.DRAG_STAGE_HOLD_SECONDS then
				self.State = "Countdown"
				self.CountdownAt = now
				self.GreenAt = now + 3 * Driving.DRAG_AMBER_SECONDS
			end
		else
			self.StillSince = nil
		end
	elseif self.State == "Countdown" then
		if distance > 0 then
			finish(self, "Fouled", "Jump start! Wait for green.")
			return
		end
		if not inLane or distance < -Driving.DRAG_STAGE_DEPTH then
			-- rolled out of the box: back to staging, no penalty
			self.State = "Staging"
			self.StillSince = nil
			self.CountdownAt = nil
			self.GreenAt = nil
			return
		end
		if now >= (self.GreenAt :: number) then
			self.State = "Racing"
		end
	end

	if self.State == "Racing" then
		local greenAt = self.GreenAt :: number
		self.MaxSpeed = math.max(self.MaxSpeed, math.abs(speed))
		if not inLane then
			finish(self, "Aborted", "Left the lane")
		elseif distance >= self.Length then
			local lastT, lastD, lastSpeed = self.LastT, self.LastD, self.LastSpeed
			local crossT, trap = now, speed
			if lastT and lastD and lastSpeed and lastD < self.Length and distance > lastD then
				local fraction = (self.Length - lastD) / (distance - lastD)
				crossT = lastT + (now - lastT) * fraction
				trap = lastSpeed + (speed - lastSpeed) * fraction
			end
			self.Time = math.max(crossT - greenAt, 0)
			self.TrapSpeed = trap
			finish(self, "Finished")
		elseif now - greenAt > Driving.DRAG_RUN_TIMEOUT then
			finish(self, "Aborted", "Too slow: run timed out")
		end
	end

	self.LastT, self.LastD, self.LastSpeed = now, distance, speed
end

return DragRun
