--!strict
--[[
  ProjectCarView
  Purpose:  The 3D view of a project vehicle on a garage lift: the real body with its fitted parts
            (rarity look included), ghosts on empty sockets, hood open, raised on a two-post lift.
            Rebuilds only when the project's look changes (vehicle, paint, parts or rarities).
  Doc:      Development guideline, section 4.2 (Building vehicles), 9.2 (Garage interior)
  Uses:     Models/Assembler, Models/Pieces/lift_2post, Models/VehicleLayouts, Config/Tools, Config/Vehicles
  Used by:  GarageService (when Config/Game.MODEL_VIEWS is on)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Assembler = require(Shared.Models.Assembler)
local VehicleLayouts = require(Shared.Models.VehicleLayouts)
local Kit = require(Shared.Models.Kit)
local Tools = require(Shared.Config.Tools)
local PaintFinish = require(Shared.Models.PaintFinish)
local Vehicles = require(Shared.Config.Vehicles)
local Types = require(Shared.Types)
local LiftPiece = require(Shared.Models.Pieces.lift_2post) :: any

local ProjectCarView = {}

local LIFT_SIZE = Vector3.new(12, 9, 18)
local RAISE = 1.2 -- the car sits this far above wheels-on-floor, held by the lift arms

-- Graybox only: adds the lift piece on a lift pad (build mode places its own lift pieces).
-- `top` is the pad's top-centre CFrame.
function ProjectCarView.AddLift(parent: Instance, name: string, top: CFrame): Model
	local lift = LiftPiece({ Id = "lift_2post", Size = LIFT_SIZE }) :: Model
	lift.Name = name
	lift:PivotTo(top * CFrame.new(0, LIFT_SIZE.Y / 2, 0))
	lift.Parent = parent
	return lift
end

local function signature(project: Types.Project?, data: Types.PlayerData, visible: boolean): string
	if not visible or not project then
		return "hidden"
	end
	local parts = {}
	for socket, uid in project.Sockets do
		local part = data.Inventory[uid]
		if part then
			table.insert(parts, `{socket}={part.ItemId}:{part.Rarity}`)
		end
	end
	table.sort(parts)
	return `{project.VehicleId}|{project.Paint or ""}|{table.concat(parts, ",")}`
end

-- `holder` is the ProjectCar_Lift_N model; `top` is the lift pad's top-centre CFrame.
function ProjectCarView.Refresh(holder: Model, top: CFrame, project: Types.Project?, data: Types.PlayerData, visible: boolean, force: boolean?)
	local sig = signature(project, data, visible)
	if not force and holder:GetAttribute("ViewSignature") == sig then
		-- same look: just follow the lift (players can move lifts in build mode)
		if sig ~= "hidden" and holder.WorldPivot ~= top then
			holder:PivotTo(top)
		end
		return
	end
	holder:SetAttribute("ViewSignature", sig)
	for _, child in holder:GetChildren() do
		child:Destroy()
	end
	if sig == "hidden" or not project then
		return
	end
	local layout = VehicleLayouts[project.VehicleId]
	local vehicle = Vehicles.ById[project.VehicleId]
	if not layout or not vehicle then
		return
	end
	local fitted: Assembler.Fitted = {}
	for socket, uid in project.Sockets do
		local part = data.Inventory[uid]
		if part then
			fitted[socket] = { ItemId = part.ItemId, Rarity = part.Rarity }
		end
	end
	local paint = project.Paint and Tools.PaintById[project.Paint]
	local ok, car = pcall(Assembler.build, project.VehicleId, fitted, vehicle.Sockets, {
		Color = if paint then paint.Color else nil,
		HoodOpen = true,
		ShowGhosts = true,
	})
	if not ok then
		warn(`[ProjectCarView] Could not build {project.VehicleId}: {car}`)
		return
	end
	local model = car :: Model
	PaintFinish.Apply(model, project.Paint)
	model:PivotTo(top * CFrame.new(0, layout.WheelRadius + RAISE, 0))
	Kit.forEachPart(model, function(part)
		part.Anchored = true
	end)
	-- move the built parts into the holder so GarageService keeps one stable instance per lift
	for _, child in model:GetChildren() do
		child.Parent = holder
	end
	model:Destroy()
	-- holder pivot = lift floor centre, so later calls can move the whole car with the lift
	holder.WorldPivot = top
end

return ProjectCarView
