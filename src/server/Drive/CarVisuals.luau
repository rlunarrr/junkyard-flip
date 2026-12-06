--!strict
--[[
  CarVisuals
  Purpose:  Dresses a driving chassis (ChassisBuilder) in the real vehicle model: the body with
            the player's paint, every fitted part in its rarity look, and the fitted wheels on the
            spinning physics wheels. The graybox Body, Cabin, Nose and wheels stay for physics but
            turn invisible. Same recipe as the lift view (Garage/ProjectCarView), minus ghosts.
  Doc:      Development guideline, section 4.4 step 4 (drive the car you built), 4.5, 11 (models)
  Uses:     Models/Assembler, Models/PartModels, Models/Kit, Models/VehicleLayouts
  Used by:  DriveService
  Notes:    Visual parts are Massless, CanCollide off and welded (Kit.weldTo), so physics and stats
            don't change. If building fails, the graybox car stays visible and a warning is logged.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Models = ReplicatedStorage.Shared.Models
local Assembler = require(Models.Assembler)
local PartModels = require(Models.PartModels)
local Kit = require(Models.Kit)
local VehicleLayouts = require(Models.VehicleLayouts)

local CarVisuals = {}

local BODY_ABOVE_AXLE = 0.3 -- ChassisBuilder puts Body's centre this far above axle height
local GRAYBOX_PARTS = { "Body", "Cabin", "Nose", "DriveSeat" }
local CORNERS = { "FL", "FR", "RL", "RR" }
local LEFT = CFrame.Angles(0, math.pi, 0) -- left wheels face their outer side the other way

-- modelId: a VehicleLayouts id (car_hatch, tow_flatbed...). fitted: what is in each socket.
-- sockets: every socket the vehicle has (nil = the model's defaults).
function CarVisuals.Dress(
	car: Model,
	modelId: string,
	fitted: Assembler.Fitted,
	sockets: { string }?,
	color: Color3?
): boolean
	local body = car:FindFirstChild("Body") :: BasePart?
	if not body or not VehicleLayouts[modelId] then
		return false
	end

	-- Body and parts, without wheels (those go on the physics wheels so they spin)
	local withoutWheels: Assembler.Fitted = {}
	for socket, entry in fitted do
		if socket ~= "Wheels" then
			withoutWheels[socket] = entry
		end
	end
	local socketList = table.clone(sockets or Assembler.socketsOf(modelId))
	local wheelIndex = table.find(socketList, "Wheels")
	if wheelIndex then
		table.remove(socketList, wheelIndex)
	end
	local ok, built = pcall(Assembler.build, modelId, withoutWheels, socketList, { Color = color })
	if not ok then
		warn(`[CarVisuals] Could not build {modelId}: {built}`)
		return false
	end
	local visual = built :: Model
	visual.Name = "Visual"
	visual:PivotTo(body.CFrame * CFrame.new(0, -BODY_ABOVE_AXLE, 0))
	Kit.weldTo(visual, body)
	visual.Parent = car

	-- Wheels: the fitted wheel model, one per physics wheel
	local wheels = fitted.Wheels
	local template = wheels and PartModels.build(wheels.ItemId, wheels.Rarity, modelId)
	if template then
		for _, corner in CORNERS do
			local wheelPart = car:FindFirstChild(`Wheel_{corner}`) :: BasePart?
			if wheelPart then
				local wheel = template:Clone()
				wheel.Name = `VisualWheel_{corner}`
				local flip = if string.sub(corner, 2, 2) == "L" then LEFT else CFrame.identity
				wheel:PivotTo(wheelPart.CFrame * flip)
				Kit.weldTo(wheel, wheelPart)
				wheel.Parent = car
				wheelPart.Transparency = 1
			end
		end
		template:Destroy()
	end

	for _, name in GRAYBOX_PARTS do
		local part = car:FindFirstChild(name) :: BasePart?
		if part then
			part.Transparency = 1
		end
	end
	return true
end

return CarVisuals
