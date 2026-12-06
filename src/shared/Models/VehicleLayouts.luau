--!strict
--[[
  Models/VehicleLayouts
  Purpose:  The shared contract between vehicle models, part models and the driving chassis:
            body dimensions, wheel centres, seats and socket mounting points per vehicle model.
  Doc:      Development guideline, section 1 (Scale: small car ~15, pickup ~18, bike ~7 studs),
            section 4.2 (sockets), section 4.5 (one chassis per class), section 8 (catalogue)
  Uses:     nothing
  Used by:  Models/CarBody, Models/VehicleModels, Models/PartModels, Models/Assembler,
            driving chassis (Config/Driving reads Wheels/Seats from here)
  Notes:    Chassis space: origin is centred between the axles at AXLE height (wheel centres),
            forward is -Z (LookVector), +X is the driver's right, +Y is up. Ground is at
            y = -WheelRadius. The chassis Body part sits 0.3 above this origin, so to fit a body
            shell: model:PivotTo(Body.CFrame * CFrame.new(0, -0.3, 0)) then Kit.weldTo(model, Body).
            Wheel CFrames face the wheel's outer side along +X (left wheels are turned 180 deg),
            so one wheel model fits all four corners. Suspension also has one CFrame per corner.
]]

export type Layout = {
	Id: string,
	Kind: string, -- "Car" | "Truck" | "Bike"
	Length: number,
	Width: number,
	Height: number, -- roof above ground
	Wheelbase: number,
	Track: number,
	WheelRadius: number,
	WheelWidth: number,
	Wheels: { [string]: CFrame }, -- Wheel_FL, Wheel_FR, Wheel_RL, Wheel_RR (bike: Wheel_F, Wheel_R)
	Seats: { [string]: CFrame }, -- Seat_Driver, Seat_Passenger
	Sockets: { [string]: CFrame }, -- single-mount sockets (Engine, Gearbox, Exhaust, Radiator, ...)
	CornerSockets: { [string]: { [string]: CFrame } }, -- per-corner sockets: Suspension = { FL = ..., ... }
	Hitch: CFrame?, -- tow point at the rear (tow trucks, pickup)
}

local LEFT = CFrame.Angles(0, math.pi, 0)

local function corners(wheelbase: number, x: number, y: number): { [string]: CFrame }
	local front, rear = -wheelbase / 2, wheelbase / 2
	return {
		FL = CFrame.new(-x, y, front) * LEFT,
		FR = CFrame.new(x, y, front),
		RL = CFrame.new(-x, y, rear) * LEFT,
		RR = CFrame.new(x, y, rear),
	}
end

local function wheels(wheelbase: number, track: number): { [string]: CFrame }
	local result = {}
	for corner, cf in corners(wheelbase, track / 2, 0) do
		result[`Wheel_{corner}`] = cf
	end
	return result
end

local Layouts: { [string]: Layout } = {}

-- Hatchback: 15 long, 7 wide, ~1.25x real scale (section 1).
Layouts.car_hatch = {
	Id = "car_hatch",
	Kind = "Car",
	Length = 15,
	Width = 7,
	Height = 6.2,
	Wheelbase = 9.6,
	Track = 6.2,
	WheelRadius = 1.45,
	WheelWidth = 1.3,
	Wheels = wheels(9.6, 6.2),
	Seats = {
		Seat_Driver = CFrame.new(-1.15, 0.35, 0.9), -- left-hand drive
		Seat_Passenger = CFrame.new(1.15, 0.35, 0.9),
	},
	Sockets = {
		-- pivots are each part's mounting point: bottom-centre for engine/gearbox/radiator,
		-- the tailpipe tip for exhausts (the pipe runs forward, -Z, under the car)
		Engine = CFrame.new(0, 0.1, -4.6),
		Radiator = CFrame.new(0, 0.1, -6.25),
		Gearbox = CFrame.new(0, -0.1, -2.1),
		Exhaust = CFrame.new(1.4, -0.75, 7.55),
	},
	CornerSockets = {
		Suspension = corners(9.6, 1.85, 0),
	},
	Hitch = CFrame.new(0, -0.2, 7.7),
}

-- Pickup: 18 long, 7.6 wide, higher ride.
Layouts.car_pickup = {
	Id = "car_pickup",
	Kind = "Car",
	Length = 18,
	Width = 7.6,
	Height = 7.4,
	Wheelbase = 11.6,
	Track = 6.6,
	WheelRadius = 1.75,
	WheelWidth = 1.6,
	Wheels = wheels(11.6, 6.6),
	Seats = {
		Seat_Driver = CFrame.new(-1.2, 0.75, 0.4),
		Seat_Passenger = CFrame.new(1.2, 0.75, 0.4),
	},
	Sockets = {
		Engine = CFrame.new(0, 0.5, -5.7),
		Radiator = CFrame.new(0, 0.5, -8.05),
		Gearbox = CFrame.new(0, 0.2, -2.3),
		Exhaust = CFrame.new(1.6, -0.55, 9.35),
		TowHitch = CFrame.new(0, -0.3, 9.25), -- optional cosmetic socket (section 8.3)
	},
	CornerSockets = {
		Suspension = corners(11.6, 2.0, -0.35),
	},
	Hitch = CFrame.new(0, -0.3, 9.6),
}

-- Tow trucks (section 5.4). Rusty pickup shares the pickup layout.
Layouts.tow_rusty = table.clone(Layouts.car_pickup)
Layouts.tow_rusty.Id = "tow_rusty"
Layouts.tow_rusty.Kind = "Truck"

Layouts.tow_flatbed = {
	Id = "tow_flatbed",
	Kind = "Truck",
	Length = 24,
	Width = 8,
	Height = 8.4,
	Wheelbase = 14,
	Track = 7,
	WheelRadius = 1.9,
	WheelWidth = 1.7,
	Wheels = wheels(14, 7),
	Seats = {
		Seat_Driver = CFrame.new(-1.25, 1.0, -2.6),
		Seat_Passenger = CFrame.new(1.25, 1.0, -2.6),
	},
	Sockets = {
		Engine = CFrame.new(0, 0.6, -8.6),
		Radiator = CFrame.new(0, 0.6, -10.95),
		Gearbox = CFrame.new(0, 0.4, -5.3),
		Exhaust = CFrame.new(2.0, -0.6, 4.0),
	},
	CornerSockets = {
		Suspension = corners(14, 2.1, -0.4),
	},
	Hitch = CFrame.new(0, -0.2, 12.4),
}

Layouts.tow_wrecker = {
	Id = "tow_wrecker",
	Kind = "Truck",
	Length = 21,
	Width = 8,
	Height = 8.4,
	Wheelbase = 12,
	Track = 7,
	WheelRadius = 1.9,
	WheelWidth = 1.7,
	Wheels = wheels(12, 7),
	Seats = {
		Seat_Driver = CFrame.new(-1.25, 1.0, -1.6),
		Seat_Passenger = CFrame.new(1.25, 1.0, -1.6),
	},
	Sockets = {
		Engine = CFrame.new(0, 0.6, -7.6),
		Radiator = CFrame.new(0, 0.6, -9.95),
		Gearbox = CFrame.new(0, 0.4, -4.3),
		Exhaust = CFrame.new(2.0, -0.6, 3.0),
	},
	CornerSockets = {
		Suspension = corners(12, 2.1, -0.4),
	},
	Hitch = CFrame.new(0, -0.6, 11.4),
}

-- E-bike (first update after launch, section 8.1): ~7 studs long.
-- Bike origin is centred between the hubs at hub height; there is no track.
Layouts.bike_ebike = {
	Id = "bike_ebike",
	Kind = "Bike",
	Length = 7,
	Width = 2.4,
	Height = 4.6,
	Wheelbase = 4.6,
	Track = 0,
	WheelRadius = 1.25,
	WheelWidth = 0.45,
	Wheels = {
		Wheel_F = CFrame.new(0, 0, -2.3),
		Wheel_R = CFrame.new(0, 0, 2.3),
	},
	Seats = {
		Seat_Driver = CFrame.new(0, 2.35, 0.95),
	},
	Sockets = {
		Frame = CFrame.identity,
		Motor = CFrame.new(0, 0, 2.3), -- hub motor at the rear hub; mid-drive model offsets itself to the cranks
		-- battery lies along the down tube (bottom bracket -> head tube), its length on local -Z
		Battery = CFrame.lookAt(Vector3.new(0, 0.5, -0.55), Vector3.new(0, 1.75, -2.45)),
		Controller = CFrame.new(0, 0.95, 1.05),
		Brakes = CFrame.new(0, 0, -2.3),
	},
	CornerSockets = {},
}

return Layouts
