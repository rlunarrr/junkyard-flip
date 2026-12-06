--!strict
--[[
  ModelGallery
  Purpose:  Studio-only showroom of every model, so the art can be reviewed without playing:
            row 1 vehicles with basic parts, row 2 a hatchback and pickup with upgraded parts and
            the hood open, row 3 every part type (Used rarity), row 4 one engine and one wheel in
            all five rarities, row 5 scrapyard props and wrecks, row 6 every garage build piece.
            Rebuilds when the Blender meshes finish loading.
  Doc:      Development guideline, section 1 (Quality checks before any asset is accepted)
  Uses:     Models/Assembler, Models/PartModels, Models/PropModels, Models/PieceBuilders, Models/Kit
  Used by:  Server bootstrap (Studio only, Config/Game.SHOW_MODEL_GALLERY)
  Studio:   Workspace/ModelGallery (south of the map, around z = 320). Fly there with the camera.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Models = ReplicatedStorage.Shared.Models
local Kit = require(Models.Kit)
local Assembler = require(Models.Assembler)
local PartModels = require(Models.PartModels)
local PropModels = require(Models.PropModels)
local PieceBuilders = require(Models.PieceBuilders)

local ModelGallery = {}

local ORIGIN = Vector3.new(-120, 0, 320)
local ROW_GAP = 34

local function label(model: Model, text: string, height: number)
	local anchor = Kit.box(model, "LabelAnchor", Vector3.new(0.2, 0.2, 0.2), CFrame.new(model:GetPivot().Position + Vector3.new(0, height, 0)), Kit.Palette.White)
	anchor.Transparency = 1
	local gui = Instance.new("BillboardGui")
	gui.Name = "Label"
	gui.Size = UDim2.fromOffset(200, 30)
	gui.MaxDistance = 140
	local text_ = Instance.new("TextLabel")
	text_.Name = "Text"
	text_.Size = UDim2.fromScale(1, 1)
	text_.BackgroundTransparency = 1
	text_.TextScaled = true
	text_.Font = Enum.Font.FredokaOne
	text_.TextColor3 = Color3.new(1, 1, 1)
	text_.TextStrokeTransparency = 0.3
	text_.Text = text
	text_.Parent = gui
	gui.Parent = anchor
end

local function place(folder: Instance, model: Model, position: Vector3, text: string, labelHeight: number)
	model:PivotTo(CFrame.new(position))
	Kit.forEachPart(model, function(part)
		part.Anchored = true
	end)
	label(model, text, labelHeight)
	model.Parent = folder
end

local function safely(what: string, fn: () -> ())
	local ok, err = pcall(fn)
	if not ok then
		warn(`[ModelGallery] {what}: {err}`)
	end
end

function ModelGallery.Build()
	local old = Workspace:FindFirstChild("ModelGallery")
	if old then
		old:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "ModelGallery"
	local floor = Kit.box(folder, "GalleryFloor", Vector3.new(540, 1, 6 * ROW_GAP + 30), CFrame.new(ORIGIN + Vector3.new(240, -0.5, 2.5 * ROW_GAP)), Kit.Palette.Concrete, Enum.Material.Concrete)
	floor.CanCollide = true
	floor.CanQuery = true

	-- row 1: every vehicle with basic parts
	local x = 0
	for _, id in { "car_hatch", "car_pickup", "bike_ebike", "tow_rusty", "tow_flatbed", "tow_wrecker" } do
		safely(id, function()
			local layout = require(Models.VehicleLayouts)[id]
			local car = Assembler.build(id, Assembler.DefaultFitted[id], nil, {})
			place(folder, car, ORIGIN + Vector3.new(x, layout.WheelRadius, 0), id, 9)
		end)
		x += 32
	end

	-- row 2: upgraded builds, hood open, plus ghosts on an empty hatchback
	safely("upgraded hatch", function()
		local car = Assembler.build("car_hatch", {
			Engine = { ItemId = "hatch_engine_i4_turbo", Rarity = 3 },
			Gearbox = { ItemId = "hatch_gearbox_6spd", Rarity = 3 },
			Wheels = { ItemId = "hatch_wheels_alloy", Rarity = 4 },
			Suspension = { ItemId = "hatch_susp_coilovers", Rarity = 3 },
			Exhaust = { ItemId = "hatch_exhaust_twin", Rarity = 4 },
			Radiator = { ItemId = "hatch_radiator_race", Rarity = 3 },
		}, nil, { HoodOpen = true, Color = Color3.fromRGB(200, 45, 45) })
		place(folder, car, ORIGIN + Vector3.new(0, 1.45, ROW_GAP), "hatch, upgraded parts", 9)
	end)
	safely("upgraded pickup", function()
		local car = Assembler.build("car_pickup", {
			Engine = { ItemId = "pickup_engine_v8", Rarity = 5 },
			Gearbox = { ItemId = "pickup_gearbox_auto", Rarity = 3 },
			Wheels = { ItemId = "pickup_wheels_offroad", Rarity = 3 },
			Suspension = { ItemId = "pickup_susp_liftkit", Rarity = 3 },
			Exhaust = { ItemId = "pickup_exhaust_stack", Rarity = 4 },
			Radiator = { ItemId = "pickup_radiator_hd", Rarity = 3 },
		}, nil, { HoodOpen = true, Color = Color3.fromRGB(25, 25, 30) })
		place(folder, car, ORIGIN + Vector3.new(32, 1.75, ROW_GAP), "pickup, Legendary V8", 10)
	end)
	safely("ghosts", function()
		local car = Assembler.build("car_hatch", { Engine = { ItemId = "hatch_engine_i3", Rarity = 2 } }, nil, { HoodOpen = true, ShowGhosts = true })
		place(folder, car, ORIGIN + Vector3.new(64, 1.45, ROW_GAP), "project: empty sockets", 9)
	end)
	safely("trail ebike", function()
		local bike = Assembler.build("bike_ebike", {
			Frame = { ItemId = "ebike_frame_trail", Rarity = 3 },
			Wheelset = { ItemId = "ebike_wheels_29", Rarity = 3 },
			Motor = { ItemId = "ebike_motor_mid", Rarity = 3 },
			Battery = { ItemId = "ebike_battery_750", Rarity = 3 },
			Controller = { ItemId = "ebike_controller_tune", Rarity = 3 },
			Brakes = { ItemId = "ebike_brakes_disc", Rarity = 3 },
		}, nil, {})
		place(folder, bike, ORIGIN + Vector3.new(96, 1.25, ROW_GAP), "e-bike, trail build", 6)
	end)

	-- row 3: every part type at Used rarity
	x = 0
	for _, id in PartModels.Ids do
		safely(id, function()
			local part = PartModels.build(id, 2)
			if part then
				local lift = if PartModels.socketOf(id) == "Wheels" then 2 else 0.2
				place(folder, part, ORIGIN + Vector3.new(x, lift, 2 * ROW_GAP), id, 4.5)
			end
		end)
		x += 9
	end

	-- row 4: rarity ladder (Rusty -> Legendary) for one engine and one wheel
	for rarity = 1, 5 do
		safely(`rarity {rarity}`, function()
			local engine = PartModels.build("pickup_engine_v8", rarity)
			if engine then
				place(folder, engine, ORIGIN + Vector3.new((rarity - 1) * 10, 0.2, 3 * ROW_GAP), `V8 rarity {rarity}`, 5)
			end
			local wheel = PartModels.build("hatch_wheels_alloy", rarity)
			if wheel then
				place(folder, wheel, ORIGIN + Vector3.new(60 + (rarity - 1) * 6, 1.45, 3 * ROW_GAP), `alloy rarity {rarity}`, 3.5)
			end
		end)
	end

	-- row 5: scrapyard props and wrecks
	x = 0
	for _, variant in { "Small", "Medium", "Large" } do
		safely(variant, function()
			place(folder, PropModels.scrapPile(variant, 1), ORIGIN + Vector3.new(x, 0, 4 * ROW_GAP), `ScrapPile_{variant}`, 8)
		end)
		x += 18
	end
	for i, id in { "car_hatch", "car_pickup", "bike", "bus" } do
		safely(`wreck {id}`, function()
			place(folder, PropModels.wreck(id, i), ORIGIN + Vector3.new(x, 0, 4 * ROW_GAP), `Wreck_{id}`, 12)
		end)
		x += if id == "bus" then 30 else 22
	end
	safely("props", function()
		place(folder, PropModels.crushedStack(5, 2), ORIGIN + Vector3.new(x + 10, 0, 4 * ROW_GAP), "CrushedStack", 10)
		place(folder, PropModels.tyreStack(4), ORIGIN + Vector3.new(x + 24, 0, 4 * ROW_GAP), "TyreStack", 5)
	end)

	-- row 6: every garage build piece at its default size
	x = 0
	for _, id in PieceBuilders.Ids do
		safely(id, function()
			local size = PieceBuilders.DefaultSizes[id] or Vector3.new(4, 4, 4)
			local piece = PieceBuilders.build({ Id = id, Size = size })
			place(folder, piece, ORIGIN + Vector3.new(x + size.X / 2, size.Y / 2, 5 * ROW_GAP), id, size.Y / 2 + 2)
			x += size.X + 4
		end)
	end

	folder.Parent = Workspace
	print(`[ModelGallery] Built at {ORIGIN} ({Kit.countParts(folder)} parts). Fly the Studio camera there to review.`)
end

return ModelGallery
