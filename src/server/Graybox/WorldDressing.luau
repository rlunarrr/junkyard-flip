--!strict
--[[
  WorldDressing
  Purpose:  Swaps the graybox scrapyard's grey boxes for real models without touching gameplay:
            each ScavengeSource part (pile or wreck) keeps its size, tag and prompt but turns
            invisible, and gets a "Visual" model child (scrap pile or wreck). Adds a little set
            dressing (tyre stacks, crushed-car stack, drums, pallets) around the yard.
  Doc:      Development guideline, section 9.1 (Scrapyard), section 9 method step 3 (dress areas)
  Uses:     Models/PropModels, Config/Game (MODEL_VIEWS)
  Used by:  Server bootstrap (after World/MapBuilder.Build), re-run when meshes load
  Studio:   Workspace/Zones/Scrapyard/{ScrapPiles,Wrecks}/*/Visual, Workspace/Zones/Scrapyard/Dressing
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local PropModels = require(ReplicatedStorage.Shared.Models.PropModels)
local Kit = require(ReplicatedStorage.Shared.Models.Kit)
local GameConfig = require(ReplicatedStorage.Shared.Config.Game) :: any

local WorldDressing = {}

local function pileVariant(size: Vector3): string
	local footprint = math.max(size.X, size.Z)
	if footprint >= 13 then
		return "Large"
	elseif footprint >= 9 then
		return "Medium"
	end
	return "Small"
end

local function dressSource(source: BasePart, index: number)
	local old = source:FindFirstChild("Visual")
	if old then
		old:Destroy()
	end
	local ground = source.CFrame * CFrame.new(0, -source.Size.Y / 2, 0)
	local visual: Model
	if source:GetAttribute("SourceType") == "Wreck" then
		visual = PropModels.wreck(tostring(source:GetAttribute("VehicleId") or "car_hatch"), index)
	else
		visual = PropModels.scrapPile(pileVariant(source.Size), index)
	end
	visual.Name = "Visual"
	visual:PivotTo(ground)
	Kit.forEachPart(visual, function(part)
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
	end)
	visual.Parent = source
	-- the box stays as the collision and prompt volume, just invisible
	source.Transparency = 1
	source.CastShadow = false
end

local function addDressing(scrapyard: Instance)
	local oldDressing = scrapyard:FindFirstChild("Dressing")
	if oldDressing then
		oldDressing:Destroy()
	end
	local ground = scrapyard:FindFirstChild("Ground_Scrapyard") :: BasePart?
	if not ground then
		return -- a hand-built scrapyard brings its own dressing
	end
	local folder = Instance.new("Folder")
	folder.Name = "Dressing"
	folder.Parent = scrapyard
	local centre = ground.Position + Vector3.new(0, ground.Size.Y / 2, 0)
	local half = ground.Size.X / 2
	local function place(model: Model, offset: Vector3, yaw: number?)
		model:PivotTo(CFrame.new(centre + offset) * CFrame.Angles(0, yaw or 0, 0))
		Kit.forEachPart(model, function(part)
			part.Anchored = true
		end)
		model.Parent = folder
	end
	-- landmark: crushed-car stack near the yard entrance (+X side faces the garages)
	local stack = PropModels.crushedStack(5, 3)
	stack.Name = "CrushedStack_01"
	place(stack, Vector3.new(half - 25, 0, -40), 0.3)
	local tyres = { Vector3.new(half - 20, 0, 30), Vector3.new(60, 0, -80), Vector3.new(-80, 0, 70), Vector3.new(-120, 0, -100) }
	for i, offset in tyres do
		local stackModel = PropModels.tyreStack(3 + i % 3)
		stackModel.Name = string.format("TyreStack_%02d", i)
		place(stackModel, offset)
	end
	local drums = Kit.newModel("OilDrums_01", "Root")
	PropModels.drum(drums, CFrame.new(0, 1.3, 0))
	PropModels.drum(drums, CFrame.new(1.9, 1.3, 0.4), Kit.Palette.ToolRed)
	PropModels.drum(drums, CFrame.new(0.8, 1.3, 1.8), Kit.Palette.Olive)
	place(drums, Vector3.new(half - 30, 0, 45))
	local pallets = Kit.newModel("Pallets_01", "Root")
	for i = 0, 2 do
		PropModels.pallet(pallets, CFrame.new(0, i * 0.7, 0) * CFrame.Angles(0, i * 0.15, 0))
	end
	place(pallets, Vector3.new(half - 18, 0, 50), 0.5)
end

function WorldDressing.Dress()
	if GameConfig.MODEL_VIEWS == false then
		return
	end
	local zones = Workspace:FindFirstChild("Zones")
	local scrapyard = zones and zones:FindFirstChild("Scrapyard")
	local index = 0
	for _, source in CollectionService:GetTagged("ScavengeSource") do
		-- hand-built sources can opt out with attribute KeepLook = true
		if source:IsA("BasePart") and not source:GetAttribute("KeepLook") then
			index += 1
			local ok, err = pcall(dressSource, source, index)
			if not ok then
				warn(`[WorldDressing] {source:GetFullName()}: {err}`)
			end
		end
	end
	if scrapyard then
		local ok, err = pcall(addDressing, scrapyard)
		if not ok then
			warn(`[WorldDressing] dressing: {err}`)
		end
	end
end

return WorldDressing
