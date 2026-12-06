--!strict
--[[
  Models/Assembler
  Purpose:  Puts a whole vehicle together: the body from VehicleModels plus every fitted part
            from PartModels on its socket attachments (wheels and suspension on all corners),
            and a glowing "+" ghost on every empty socket (section 4.2 step 1).
  Doc:      Development guideline, section 4.2 (Building vehicles), section 8
  Uses:     Models/Kit, Models/VehicleModels, Models/PartModels, Models/VehicleLayouts
  Used by:  Server/Services/GarageService (project cars on lifts), Server/Dev/ModelGallery,
            the driving chassis (visual shell for a finished car)
  Notes:    Socket names follow Config/Vehicles (Engine, Gearbox, Wheels, Suspension, Exhaust,
            Radiator; e-bike: Frame, Wheelset, Motor, Battery, Controller, Brakes).
            Fitted parts go in a child Model "Parts", each named Socket_<Socket>[_<Corner>].
]]

local Kit = require(script.Parent.Kit)
local VehicleModels = require(script.Parent.VehicleModels)
local PartModels = require(script.Parent.PartModels)
local VehicleLayouts = require(script.Parent.VehicleLayouts)

export type Fitted = { [string]: { ItemId: string, Rarity: number? } }
export type Options = {
	Color: Color3?,
	HoodOpen: boolean?,
	ShowGhosts: boolean?,
	Interior: boolean?,
}

local Assembler = {}

-- Basic parts per vehicle model (gallery, tow trucks, kept cars without data).
Assembler.DefaultFitted = {
	car_hatch = {
		Engine = { ItemId = "hatch_engine_i3" },
		Gearbox = { ItemId = "hatch_gearbox_4spd" },
		Wheels = { ItemId = "hatch_wheels_steel" },
		Suspension = { ItemId = "hatch_susp_struts" },
		Exhaust = { ItemId = "hatch_exhaust_single" },
		Radiator = { ItemId = "hatch_radiator_dented" },
	},
	car_pickup = {
		Engine = { ItemId = "pickup_engine_v6" },
		Gearbox = { ItemId = "pickup_gearbox_5spd" },
		Wheels = { ItemId = "pickup_wheels_steel" },
		Suspension = { ItemId = "pickup_susp_leaf" },
		Exhaust = { ItemId = "pickup_exhaust_single" },
		Radiator = { ItemId = "pickup_radiator_stock" },
	},
	bike_ebike = {
		Frame = { ItemId = "ebike_frame_city" },
		Wheelset = { ItemId = "ebike_wheels_26" },
		Motor = { ItemId = "ebike_motor_hub" },
		Battery = { ItemId = "ebike_battery_400" },
		Controller = { ItemId = "ebike_controller_basic" },
		Brakes = { ItemId = "ebike_brakes_rim" },
	},
} :: { [string]: Fitted }
-- tow trucks run on pickup parts
Assembler.DefaultFitted.tow_rusty = Assembler.DefaultFitted.car_pickup
Assembler.DefaultFitted.tow_flatbed = {
	Engine = { ItemId = "pickup_engine_v8" },
	Gearbox = { ItemId = "pickup_gearbox_auto" },
	Wheels = { ItemId = "pickup_wheels_steel" },
	Suspension = { ItemId = "pickup_susp_leaf" },
	Exhaust = { ItemId = "pickup_exhaust_single" },
	Radiator = { ItemId = "pickup_radiator_hd" },
}
Assembler.DefaultFitted.tow_wrecker = Assembler.DefaultFitted.tow_flatbed

-- Ghost sizes for empty sockets, per vehicle kind.
local GHOSTS: { [string]: Vector3 } = {
	Engine = Vector3.new(2.8, 1.8, 2.4),
	Gearbox = Vector3.new(1.2, 1.1, 2.0),
	Radiator = Vector3.new(3.2, 1.7, 0.4),
	Exhaust = Vector3.new(0.6, 0.6, 3.0),
	Suspension = Vector3.new(0.8, 2.0, 0.8),
	Frame = Vector3.new(0.6, 2.4, 4.6),
	Motor = Vector3.new(0.6, 0.9, 0.9),
	Battery = Vector3.new(0.5, 0.5, 1.6),
	Controller = Vector3.new(0.6, 0.4, 0.4),
	Brakes = Vector3.new(0.4, 0.8, 0.8),
}

-- Every mount CFrame (chassis space) for a socket on a layout, keyed by mount name.
function Assembler.mountsFor(layout: VehicleLayouts.Layout, socket: string): { [string]: CFrame }
	local mounts: { [string]: CFrame } = {}
	if socket == "Wheels" then
		for name, cf in layout.Wheels do
			mounts[`Socket_Wheels_{string.sub(name, 7)}`] = cf -- Wheel_FL -> Socket_Wheels_FL
		end
	elseif layout.CornerSockets[socket] then
		for corner, cf in layout.CornerSockets[socket] do
			mounts[`Socket_{socket}_{corner}`] = cf
		end
	elseif socket == "Wheelset" or socket == "Frame" then
		mounts[`Socket_{socket}`] = CFrame.identity
	elseif layout.Sockets[socket] then
		mounts[`Socket_{socket}`] = layout.Sockets[socket]
	end
	return mounts
end

function Assembler.socketsOf(vehicleModelId: string): { string }
	local defaults = Assembler.DefaultFitted[vehicleModelId]
	local list = {}
	if defaults then
		for socket in defaults do
			table.insert(list, socket)
		end
	end
	table.sort(list)
	return list
end

-- Builds the full vehicle around the chassis origin. `sockets` lists every socket the vehicle
-- has (from Config/Vehicles); fitted holds what is in them. Missing = ghost (if ShowGhosts).
function Assembler.build(vehicleModelId: string, fitted: Fitted?, sockets: { string }?, options: Options?): Model
	local opts: Options = options or {}
	local layout = VehicleLayouts[vehicleModelId]
	assert(layout, `No layout for {vehicleModelId}`)
	local model = VehicleModels.build(vehicleModelId, { Color = opts.Color, HoodOpen = opts.HoodOpen, Interior = opts.Interior })
	local partsFolder = Instance.new("Model")
	partsFolder.Name = "Parts"
	partsFolder.Parent = model
	local origin = model:GetPivot()
	local fit: Fitted = fitted or {}
	local socketList = sockets or Assembler.socketsOf(vehicleModelId)
	for _, socket in socketList do
		local entry = fit[socket]
		local mounts = Assembler.mountsFor(layout, socket)
		if entry then
			local template = PartModels.build(entry.ItemId, entry.Rarity, vehicleModelId)
			if template then
				for mountName, cf in mounts do
					local part = template:Clone()
					part.Name = mountName
					part:PivotTo(origin * cf)
					part.Parent = partsFolder
				end
				template:Destroy()
			end
		elseif opts.ShowGhosts then
			for mountName, cf in mounts do
				local size = GHOSTS[socket]
				if socket == "Wheels" then
					size = Vector3.new(layout.WheelWidth, layout.WheelRadius * 2, layout.WheelRadius * 2)
					Kit.ghost(partsFolder, `Ghost_{mountName}`, size, origin * cf)
				else
					size = size or Vector3.new(1, 1, 1)
					-- mounts are bottom-centre (engine, gearbox, radiator, suspension): lift the box
					local lift = if socket == "Exhaust" then CFrame.new(0, 0, -size.Z / 2) else CFrame.new(0, size.Y / 2, 0)
					Kit.ghost(partsFolder, `Ghost_{mountName}`, size, origin * cf * lift)
				end
			end
		end
	end
	return model
end

return Assembler
