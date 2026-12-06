--!strict
--[[
  Build/PieceModels
  Purpose:  Makes the Model for a build piece and places it. Uses the 3D models thread's builder at
            Shared/Models/Pieces/<PieceId> when one exists, otherwise a graybox stand-in.
            Shared so the server's real pieces and the client's ghost preview look the same.
  Doc:      Development guideline, section 5.3 (Build mode), 9 (Art: block out first)
  Uses:     Config/Build, BuildRules (types), Shared/Models/Pieces/* (optional)
  Used by:  BuildService (server), BuildController (client ghost)
  Contract: A piece builder is a ModuleScript returning function(def: { Id: string, Size: Vector3 }): Model.
            PrimaryPart "Root": invisible, CanCollide false, exactly def.Size, bottom on the floor.
            Front faces -Z; wall-mounted backs on +Z. Everything Anchored and inside def.Size.
            Parts with attribute Paintable = true take the paint tool's colour and material.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Build = require(Shared.Config.Build)
local BuildRules = require(Shared.BuildRules)

local PieceModels = {}

local function vector(size: Build.Size): Vector3
	return Vector3.new(size.X, size.Y, size.Z)
end

local function material(name: string): Enum.Material
	local ok, value = pcall(function()
		return (Enum.Material :: any)[name]
	end)
	return if ok and value then value else Enum.Material.SmoothPlastic
end

local function part(model: Model, name: string, size: Vector3, offset: CFrame, paintable: boolean): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = offset
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if paintable then
		p:SetAttribute("Paintable", true)
	end
	p.Parent = model
	return p
end

-- Graybox shapes: a box, plus a few cut-outs so lifts, doors and windows read at a glance.
local function graybox(piece: Build.Piece): Model
	local model = Instance.new("Model")
	local size = vector(piece.Size)
	local root = part(model, "Root", size, CFrame.new(), false)
	root.Transparency = 1
	root.CanCollide = false
	model.PrimaryPart = root

	local sx, sy, sz = size.X, size.Y, size.Z
	local dark = Color3.fromRGB(35, 35, 40)
	if piece.Kind == "Lift" then
		-- Two posts on the sides and low arms; the middle stays clear for the project car.
		for _, side in { -1, 1 } do
			part(model, "Post", Vector3.new(1, sy, 1.5), CFrame.new(side * (sx / 2 - 0.5), 0, 0), true)
			part(
				model,
				"Arm",
				Vector3.new(sx / 2 - 3, 0.4, 1),
				CFrame.new(side * (sx / 4 + 0.75), -sy / 2 + 0.6, -4),
				true
			)
			part(
				model,
				"Arm",
				Vector3.new(sx / 2 - 3, 0.4, 1),
				CFrame.new(side * (sx / 4 + 0.75), -sy / 2 + 0.6, 4),
				true
			)
		end
		local plate = part(model, "FloorMark", Vector3.new(sx - 2, 0.05, sz), CFrame.new(0, -sy / 2 + 0.03, 0), false)
		plate.Color = dark
		plate.Transparency = 0.6
	elseif piece.Id == "wall_door" then
		part(model, "Left", Vector3.new(2, sy, sz), CFrame.new(-sx / 2 + 1, 0, 0), true)
		part(model, "Right", Vector3.new(2, sy, sz), CFrame.new(sx / 2 - 1, 0, 0), true)
		part(model, "Top", Vector3.new(sx - 4, sy - 7, sz), CFrame.new(0, sy / 2 - (sy - 7) / 2, 0), true)
		local door = part(model, "Door", Vector3.new(sx - 4, 7, sz * 0.4), CFrame.new(0, -sy / 2 + 3.5, 0), false)
		door.Color = Color3.fromRGB(110, 80, 50)
		door.Material = Enum.Material.Wood
	elseif piece.Id == "wall_window" then
		part(model, "Bottom", Vector3.new(sx, 3.5, sz), CFrame.new(0, -sy / 2 + 1.75, 0), true)
		part(model, "Top", Vector3.new(sx, 2.5, sz), CFrame.new(0, sy / 2 - 1.25, 0), true)
		part(model, "Left", Vector3.new(1.5, 4, sz), CFrame.new(-sx / 2 + 0.75, -sy / 2 + 5.5, 0), true)
		part(model, "Right", Vector3.new(1.5, 4, sz), CFrame.new(sx / 2 - 0.75, -sy / 2 + 5.5, 0), true)
		local glass = part(model, "Glass", Vector3.new(sx - 3, 4, 0.2), CFrame.new(0, -sy / 2 + 5.5, 0), false)
		glass.Material = Enum.Material.Glass
		glass.Transparency = 0.5
		glass.Color = Color3.fromRGB(170, 210, 230)
	elseif piece.Id == "door_roller" or piece.Id == "gate_16" then
		part(model, "Frame_Top", Vector3.new(sx, 1, sz), CFrame.new(0, sy / 2 - 0.5, 0), true)
		part(model, "Frame_Left", Vector3.new(0.5, sy, sz), CFrame.new(-sx / 2 + 0.25, 0, 0), true)
		part(model, "Frame_Right", Vector3.new(0.5, sy, sz), CFrame.new(sx / 2 - 0.25, 0, 0), true)
		-- Rolled up: cars drive through (VehiclePassable).
		local roll = part(model, "Roll", Vector3.new(sx - 1, 1.2, sz * 1.4), CFrame.new(0, sy / 2 - 1.6, 0), false)
		roll.Color = dark
	else
		part(model, "Body", size, CFrame.new(), true)
	end
	if piece.Storage then
		-- Shelf boards so storage pieces don't look like plain blocks.
		for level = 1, 3 do
			local board = part(
				model,
				"Board",
				Vector3.new(sx + 0.05, 0.15, sz + 0.05),
				CFrame.new(0, -sy / 2 + level * sy / 4, 0),
				false
			)
			board.Color = dark
		end
	end
	for _, child in model:GetDescendants() do
		if child:IsA("BasePart") and child ~= root and child:GetAttribute("Paintable") then
			child.Color = piece.Color
			child.Material = material(piece.Material)
		end
	end
	return model
end

-- A new, unparented model for the piece, pivoted at its centre.
function PieceModels.Create(pieceId: string): Model?
	local piece = Build.ById[pieceId]
	if not piece then
		return nil
	end
	local model: Model? = nil
	local models = Shared:FindFirstChild("Models")
	local pieces = models and models:FindFirstChild("Pieces")
	local builder = pieces and pieces:FindFirstChild(pieceId)
	if builder and builder:IsA("ModuleScript") then
		local ok, result = pcall(function()
			local build = require(builder) :: any
			return build({ Id = pieceId, Size = vector(piece.Size) })
		end)
		if ok and typeof(result) == "Instance" and result:IsA("Model") and result.PrimaryPart then
			model = result
		else
			warn(`[PieceModels] {pieceId} builder failed, using graybox: {result}`)
		end
	end
	local made = model or graybox(piece)
	made.Name = pieceId
	for _, child in made:GetDescendants() do
		if child:IsA("BasePart") then
			child.Anchored = true
		end
	end
	return made
end

-- World CFrame of a placement's centre, given the plot origin (top centre of the plot part).
function PieceModels.PlacementCFrame(origin: CFrame, placement: BuildRules.Placement): CFrame
	local piece = Build.ById[placement.Id]
	local height = if piece then piece.Size.Y else 0
	return origin
		* CFrame.new(placement.X, placement.Y + height / 2, placement.Z)
		* CFrame.Angles(0, math.rad(placement.R), 0)
end

-- Applies the placement's paint to every Paintable part. Unpainted pieces keep the model's own
-- colours, so call this on a freshly created model.
function PieceModels.ApplyPaint(model: Model, placement: BuildRules.Placement)
	local colour = placement.Color and Build.ColourById[placement.Color]
	local paint = placement.Material and Build.MaterialById[placement.Material]
	if not colour and not paint then
		return
	end
	for _, child in model:GetDescendants() do
		if child:IsA("BasePart") and child:GetAttribute("Paintable") then
			if colour then
				child.Color = colour.Color
			end
			if paint then
				child.Material = material(paint.Material)
			end
		end
	end
end

-- Creates, paints and places a piece's model. Returns nil for unknown pieces.
function PieceModels.Spawn(origin: CFrame, placement: BuildRules.Placement): Model?
	local model = PieceModels.Create(placement.Id)
	if not model then
		return nil
	end
	PieceModels.ApplyPaint(model, placement)
	model:PivotTo(PieceModels.PlacementCFrame(origin, placement))
	return model
end

return PieceModels
