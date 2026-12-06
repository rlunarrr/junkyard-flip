--!strict
--[[
  ChassisBuilder
  Purpose:  Builds the graybox drivable car out of plain parts and constraints, and writes the
            part-derived chassis values onto it. One chassis system for every class (section 4.4):
              Body (heavy, low) + Cabin + DriveSeat (VehicleSeat)
              per corner: Body -Prismatic+Spring-> Strut [-Servo hinge-> Knuckle (front)] -Motor hinge-> Wheel
            The DRIVER's client runs the motors and steering (DriveController); the server sets
            springs, friction and the attributes, and owns the car whenever nobody drives it.
  Doc:      Development guideline, section 4.4 step 4, 4.5 (Implementation), 9 (block out first)
  Uses:     Config/Driving, VehicleStats (ChassisParams)
  Used by:  DriveService
  Studio:   Workspace/Vehicles/Car_<UserId> (tag: DrivableVehicle). Tow trucks also get a "Hitch"
            attachment on Body and a HitchBall. Attributes on the model:
            OwnerUserId, VehicleId, Kind ("Project" | "Truck"), TowMass, Lift, TopSpeed, PeakAccel, BrakeDecel, SteerAngle,
            ReverseTopSpeed, Gears, DrivenWheels, WheelRadius, TyreFriction, OffroadFriction, Class, Overall
  Notes:    When the real hatchback model exists, keep these part and constraint names and the
            attributes, and DriveController keeps working.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Driving = require(Shared.Config.Driving)
local VehicleStats = require(Shared.VehicleStats)

local ChassisBuilder = {}

ChassisBuilder.TAG = "DrivableVehicle"
ChassisBuilder.CORNERS = { "FL", "FR", "RL", "RR" }

-- Attachment orientation whose primary axis (X) points up: used for suspension slide and steering.
local AXIS_UP = CFrame.Angles(0, 0, math.rad(90))

local BODY_COLOR = Color3.fromRGB(200, 200, 200)
local WHEEL_COLOR = Color3.fromRGB(35, 35, 35)

local function part(name: string, size: Vector3, cframe: CFrame, parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.CFrame = cframe
	p.Anchored = true -- unanchored after the whole car is assembled
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function attachment(name: string, parent: BasePart, worldCFrame: CFrame): Attachment
	local a = Instance.new("Attachment")
	a.Name = name
	a.CFrame = parent.CFrame:ToObjectSpace(worldCFrame)
	a.Parent = parent
	return a
end

local function weld(a: BasePart, b: BasePart)
	local w = Instance.new("WeldConstraint")
	w.Part0 = a
	w.Part1 = b
	w.Parent = a
end

local function noCollide(a: BasePart, b: BasePart, parent: Instance)
	local n = Instance.new("NoCollisionConstraint")
	n.Part0 = a
	n.Part1 = b
	n.Parent = parent
end

-- Builds the car at `pivot` (the point on the ground under the car's centre, facing forward).
function ChassisBuilder.Build(vehicleId: string, ownerUserId: number, pivot: CFrame): Model
	local class = Driving.Classes[vehicleId]
	assert(class, `No chassis class for {vehicleId}`)

	local model = Instance.new("Model")
	model.Name = `Car_{ownerUserId}`

	local r = class.WheelRadius
	local axleY = r
	local bodyCF = pivot * CFrame.new(0, axleY + 0.3, 0)
	local body = part("Body", class.BodySize, bodyCF, model)
	body.Color = class.BodyColor or BODY_COLOR
	body.CustomPhysicalProperties = PhysicalProperties.new(class.BodyDensity, 0.3, 0)
	model.PrimaryPart = body

	local cabin =
		part("Cabin", class.CabinSize, bodyCF * CFrame.new(0, class.BodySize.Y / 2 + class.CabinSize.Y / 2, 1), model)
	cabin.Color = class.BodyColor or BODY_COLOR
	cabin.Transparency = 0.4
	cabin.Massless = true
	weld(body, cabin)

	local seat = Instance.new("VehicleSeat")
	seat.Name = "DriveSeat"
	seat.Size = Vector3.new(2, 1, 2)
	seat.CFrame = bodyCF * CFrame.new(-1.2, class.BodySize.Y / 2 + 0.5, 0.5)
	seat.Anchored = true
	seat.MaxSpeed = 0 -- DriveController moves the car, not the legacy seat drive
	seat.Torque = 0
	seat.TurnSpeed = 0
	seat.HeadsUpDisplay = false
	seat.Transparency = 0.5
	seat.Massless = true
	seat.Parent = model
	weld(body, seat)

	-- Forward marker, so it's obvious which way the grey box faces
	local nose = part("Nose", Vector3.new(4, 0.4, 0.6), bodyCF * CFrame.new(0, 0.3, -class.BodySize.Z / 2 - 0.2), model)
	nose.Color = Color3.fromRGB(230, 190, 40)
	nose.Massless = true
	weld(body, nose)

	-- Tow point (tow trucks): attachment "Hitch" on Body, plus a visible ball (TowService uses it)
	if class.Hitch then
		local hitchCF = pivot * CFrame.new(class.Hitch + Vector3.new(0, axleY, 0))
		attachment("Hitch", body, hitchCF)
		local ball = part("HitchBall", Vector3.new(0.8, 0.8, 0.8), hitchCF, model)
		ball.Shape = Enum.PartType.Ball
		ball.Color = Color3.fromRGB(40, 40, 40)
		ball.CanCollide = false
		ball.Massless = true
		weld(body, ball)
	end

	local halfTrack = class.TrackWidth / 2
	local halfBase = class.WheelBase / 2
	local offsets = {
		FL = Vector3.new(-halfTrack, 0, -halfBase),
		FR = Vector3.new(halfTrack, 0, -halfBase),
		RL = Vector3.new(-halfTrack, 0, halfBase),
		RR = Vector3.new(halfTrack, 0, halfBase),
	}

	for _, corner in ChassisBuilder.CORNERS do
		local front = string.sub(corner, 1, 1) == "F"
		local centre = pivot * CFrame.new(offsets[corner] + Vector3.new(0, axleY, 0))

		-- Suspension: strut slides vertically on the body, held up by a spring
		local strut = part(`Strut_{corner}`, Vector3.new(0.8, 0.8, 0.8), centre, model)
		strut.CanCollide = false
		strut.Transparency = 1
		local bodySlide = attachment(`Slide_{corner}`, body, centre * AXIS_UP)
		local strutSlide = attachment("Slide", strut, centre * AXIS_UP)
		local prismatic = Instance.new("PrismaticConstraint")
		prismatic.Name = `Suspension_{corner}`
		prismatic.Attachment0 = bodySlide
		prismatic.Attachment1 = strutSlide
		prismatic.LimitsEnabled = true
		prismatic.LowerLimit = -class.SuspensionTravel
		prismatic.UpperLimit = class.SuspensionTravel
		prismatic.Parent = model

		local springTop = attachment(`SpringTop_{corner}`, body, centre * CFrame.new(0, 2, 0))
		local springBottom = attachment("SpringBottom", strut, centre)
		local spring = Instance.new("SpringConstraint")
		spring.Name = `Spring_{corner}`
		spring.Attachment0 = springTop
		spring.Attachment1 = springBottom
		spring.LimitsEnabled = false
		spring.Visible = false
		spring.Parent = model

		-- Steering (front only): knuckle turns around a vertical axis on the strut
		local hub: BasePart = strut
		if front then
			local knuckle = part(`Knuckle_{corner}`, Vector3.new(0.8, 0.8, 0.8), centre, model)
			knuckle.CanCollide = false
			knuckle.Transparency = 1
			local steer = Instance.new("HingeConstraint")
			steer.Name = `Steer_{corner}`
			steer.Attachment0 = attachment("SteerBase", strut, centre * AXIS_UP)
			steer.Attachment1 = attachment("Steer", knuckle, centre * AXIS_UP)
			steer.ActuatorType = Enum.ActuatorType.Servo
			steer.ServoMaxTorque = 1e7
			steer.AngularSpeed = Driving.STEER_RATE
			steer.TargetAngle = 0
			steer.LimitsEnabled = true
			steer.LowerAngle = -45
			steer.UpperAngle = 45
			steer.Parent = model
			hub = knuckle
		end

		-- Wheel: cylinder along X, driven by a motor hinge around the axle (car's X axis)
		local wheel = part(`Wheel_{corner}`, Vector3.new(class.WheelWidth, r * 2, r * 2), centre, model)
		wheel.Shape = Enum.PartType.Cylinder
		wheel.Color = WHEEL_COLOR
		local axle = Instance.new("HingeConstraint")
		axle.Name = `Axle_{corner}`
		axle.Attachment0 = attachment("AxleBase", hub, centre)
		axle.Attachment1 = attachment("Axle", wheel, centre)
		axle.ActuatorType = Enum.ActuatorType.Motor
		axle.MotorMaxTorque = 0
		axle.AngularVelocity = 0
		axle.MotorMaxAcceleration = math.huge
		axle.Parent = model

		noCollide(wheel, body, model)
		noCollide(wheel, cabin, model)
	end

	-- Wheels get their density now so the mass used for the springs is right.
	for _, corner in ChassisBuilder.CORNERS do
		local wheel = model:FindFirstChild(`Wheel_{corner}`) :: BasePart
		wheel.CustomPhysicalProperties = PhysicalProperties.new(class.WheelDensity, 1, 0, 100, 1)
	end

	model:SetAttribute("OwnerUserId", ownerUserId)
	model:SetAttribute("VehicleId", vehicleId)
	model:SetAttribute("WheelRadius", r)
	model:SetAttribute("DrivenWheels", class.DrivenWheels)
	CollectionService:AddTag(model, ChassisBuilder.TAG)
	return model
end

-- Total mass of every part that counts (Massless parts welded to the body don't).
function ChassisBuilder.GetMass(model: Model): number
	local mass = 0
	for _, child in model:GetChildren() do
		if child:IsA("BasePart") and not child.Massless then
			mass += child:GetMass()
		end
	end
	return mass
end

-- Writes the part-derived values onto the car (section 4.5: "the server calculates the stats and
-- writes them as attributes on the chassis"). Safe to call again while driving after a part swap.
function ChassisBuilder.Apply(model: Model, params: VehicleStats.ChassisParams, stats: VehicleStats.Stats)
	local class = Driving.Classes[params.VehicleId]
	model:SetAttribute("TopSpeed", params.TopSpeed)
	model:SetAttribute("PeakAccel", params.PeakAccel)
	model:SetAttribute("BrakeDecel", params.BrakeDecel)
	model:SetAttribute("SteerAngle", params.SteerAngle)
	model:SetAttribute("ReverseTopSpeed", params.ReverseTopSpeed)
	model:SetAttribute("Gears", params.Gears)
	model:SetAttribute("TyreFriction", params.TyreFriction)
	model:SetAttribute("OffroadFriction", params.OffroadFriction)
	model:SetAttribute("Class", stats.Class)
	model:SetAttribute("Overall", stats.Overall)
	model:SetAttribute("Mass", ChassisBuilder.GetMass(model))

	-- Tyre grip from Handling
	for _, corner in ChassisBuilder.CORNERS do
		local wheel = model:FindFirstChild(`Wheel_{corner}`) :: BasePart?
		if wheel then
			wheel.CustomPhysicalProperties = PhysicalProperties.new(class.WheelDensity, params.TyreFriction, 0, 100, 1)
		end
	end

	-- Springs sized so the car sits SUSPENSION_SAG studs down, stiffer with better Handling
	local gravity = Workspace.Gravity
	local cornerMass = ChassisBuilder.GetMass(model) / 4
	local stiffness = cornerMass * gravity / Driving.SUSPENSION_SAG * params.SpringStiffnessMult
	local damping = 2 * math.sqrt(stiffness * cornerMass) * Driving.SUSPENSION_DAMPING_RATIO
	for _, corner in ChassisBuilder.CORNERS do
		local spring = model:FindFirstChild(`Spring_{corner}`) :: SpringConstraint?
		if spring then
			spring.Stiffness = stiffness
			spring.Damping = damping
			-- Rest length (2 studs) plus the sag, so the strut rests mid-travel under the car's weight
			spring.FreeLength = 2 + cornerMass * gravity / stiffness
		end
	end
end

-- Unanchors everything so physics takes over. Call after parenting into Workspace.
function ChassisBuilder.Release(model: Model)
	for _, child in model:GetDescendants() do
		if child:IsA("BasePart") then
			child.Anchored = false
		end
	end
end

return ChassisBuilder
