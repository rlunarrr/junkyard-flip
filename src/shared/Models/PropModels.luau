--!strict
--[[
  Models/PropModels
  Purpose:  Scrapyard models: scrap piles (3 sizes), wrecks (hatchback, pickup, bus, bike frame)
            and set dressing (tyres, tyre stacks, oil drums, pallets, crushed-car stacks).
  Doc:      Development guideline, section 9.1 (Scrapyard: scavenge sources, set dressing)
  Uses:     Models/Kit, Models/VehicleModels, Models/VehicleLayouts, Models/MeshCache
  Used by:  Server/Graybox/WorldDressing, Server/Dev/ModelGallery
  Notes:    Every prop's pivot is its ground centre (y = 0 is the ground). A Blender mesh with
            the same name (ScrapPile_Small, Wreck_car_hatch, ...) replaces the part-built version.
]]

local Kit = require(script.Parent.Kit)
local VehicleModels = require(script.Parent.VehicleModels)
local VehicleLayouts = require(script.Parent.VehicleLayouts)
local MeshCache = require(script.Parent.MeshCache)

local P = Kit.Palette
local M = Enum.Material

local PropModels = {}

PropModels.PileSizes = {
	Small = Vector3.new(7, 3, 7),
	Medium = Vector3.new(10, 4, 10),
	Large = Vector3.new(14, 6, 14),
}

local function fromMesh(name: string): Model?
	local mesh = MeshCache.build(name, "Root")
	if mesh then
		mesh.Name = name
	end
	return mesh
end

function PropModels.tyre(parent: Instance, cf: CFrame, diameter: number?): Model
	local d = diameter or 2.4
	local group = Instance.new("Model")
	group.Name = "Tyre"
	Kit.cylinder(group, "Tyre_Rubber", d * 0.32, d, cf, P.Rubber, nil, "Rubber")
	Kit.cylinder(group, "Tyre_Hole", d * 0.34, d * 0.5, cf, P.Black)
	group.Parent = parent
	return group
end

function PropModels.drum(parent: Instance, cf: CFrame, color: Color3?): Model
	local group = Instance.new("Model")
	group.Name = "OilDrum"
	local c = color or P.FadedBlue
	Kit.cylinder(group, "Drum", 2.6, 1.7, cf * Kit.AXIS_Y, c, M.Metal, "Paint")
	for _, y in { -0.85, 0, 0.85 } do
		Kit.cylinder(group, "Drum_Rib", 0.1, 1.76, cf * CFrame.new(0, y, 0) * Kit.AXIS_Y, c:Lerp(P.Black, 0.2), M.Metal, "Paint")
	end
	Kit.cylinder(group, "Drum_Lid", 0.06, 1.6, cf * CFrame.new(0, 1.31, 0) * Kit.AXIS_Y, P.SteelDark, M.Metal, "Metal")
	group.Parent = parent
	return group
end

function PropModels.pallet(parent: Instance, cf: CFrame): Model
	local group = Instance.new("Model")
	group.Name = "Pallet"
	for i = -2, 2 do
		Kit.box(group, "Pallet_Board", Vector3.new(4, 0.15, 0.6), cf * CFrame.new(0, 0.55, i * 0.85), P.Wood, M.WoodPlanks)
	end
	for _, x in { -1.7, 0, 1.7 } do
		Kit.box(group, "Pallet_Block", Vector3.new(0.5, 0.45, 4), cf * CFrame.new(x, 0.25, 0), P.WoodDark, M.Wood)
	end
	group.Parent = parent
	return group
end

-- Scrap pile: a mound with panels, tyres, a drum, pipes and a glinting part sticking out.
function PropModels.scrapPile(variant: string, seed: number?): Model
	local mesh = fromMesh(`ScrapPile_{variant}`)
	if mesh then
		return mesh
	end
	local size = PropModels.PileSizes[variant] or PropModels.PileSizes.Small
	local rng = Random.new(seed or #variant)
	local model = Kit.newModel(`ScrapPile_{variant}`, "Root", Vector3.new(0.4, 0.4, 0.4), CFrame.identity)
	local hx, hz, H = size.X / 2, size.Z / 2, size.Y
	-- mound: stacked, shrinking dirt/rust slabs with rounded edges
	local layers = 3
	for i = 0, layers - 1 do
		local t = i / layers
		local w, d = size.X * (1 - t * 0.55), size.Z * (1 - t * 0.55)
		Kit.roundBox(model, "Mound", Vector3.new(w, H * 0.3, d), CFrame.new(0, H * 0.15 + i * H * 0.24, 0) * CFrame.Angles(0, rng:NextNumber(0, math.pi), 0), if i == 0 then P.Dirt else P.RustDark, if i == 0 then M.Ground else M.CorrodedMetal, "Metal", 0.6)
	end
	-- junk sticking out at angles
	local junk = math.floor(6 + size.X * 0.8)
	for _ = 1, junk do
		local a = rng:NextNumber(0, 2 * math.pi)
		local r = rng:NextNumber(0.1, 0.75)
		local pos = Vector3.new(math.cos(a) * hx * r, 0, math.sin(a) * hz * r)
		local height = H * (1 - r) * 0.85 + 0.3
		local tilt = CFrame.Angles(rng:NextNumber(-0.7, 0.7), rng:NextNumber(0, 2 * math.pi), rng:NextNumber(-0.7, 0.7))
		local roll = rng:NextNumber()
		local cf = CFrame.new(pos + Vector3.new(0, height, 0)) * tilt
		if roll < 0.3 then
			Kit.box(model, "Panel", Vector3.new(rng:NextNumber(1.5, 3.2), 0.15, rng:NextNumber(1, 2.4)), cf, ({ P.FadedBlue, P.Olive, P.Rust, P.Steel, Kit.VehicleColors.car_pickup })[rng:NextInteger(1, 5)], M.CorrodedMetal, "Paint")
		elseif roll < 0.5 then
			PropModels.tyre(model, cf, rng:NextNumber(1.8, 2.6))
		elseif roll < 0.7 then
			Kit.cylinder(model, "Pipe", rng:NextNumber(1.5, 3.5), rng:NextNumber(0.2, 0.4), cf, P.Steel, M.Metal, "Metal")
		elseif roll < 0.82 then
			Kit.box(model, "Crate", Vector3.new(1, 0.8, 1), cf, P.WoodDark, M.WoodPlanks)
		elseif roll < 0.92 then
			Kit.roundBox(model, "EngineBlock", Vector3.new(1.4, 1, 1), cf, P.SteelDark, M.Metal, "Metal", 0.15)
		else
			Kit.beam(model, "Spring", CFrame.identity, cf.Position, (cf * CFrame.new(0, 1.2, 0)).Position, 0.5, P.Indicator, M.Metal, "Metal", true)
		end
	end
	if size.X >= 10 then
		PropModels.drum(model, CFrame.new(hx * 0.55, 1.3, -hz * 0.4) * CFrame.Angles(0, 0, 0.15), P.ToolRed)
	end
	-- something shiny on top: the "there might be loot" hook
	Kit.ball(model, "Glint", 0.5, CFrame.new(0, H * 0.95, 0), P.Chrome, M.Metal, "Metal")
	return model
end

-- Wreck of a car body sitting on the ground (no wheels or a flat one), pivot at ground centre.
function PropModels.wreck(vehicleId: string, seed: number?): Model
	local mesh = fromMesh(`Wreck_{vehicleId}`)
	if mesh then
		return mesh
	end
	local s = seed or 1
	local rng = Random.new(s)
	local model = Kit.newModel(`Wreck_{vehicleId}`, "Root", Vector3.new(0.4, 0.4, 0.4), CFrame.identity)
	if vehicleId == "bus" then
		PropModels.busShell(model, rng)
		return model
	elseif vehicleId == "bike" then
		PropModels.bikeFrame(model, rng)
		return model
	end
	local layout = VehicleLayouts[vehicleId]
	local body = VehicleModels.buildWreck(vehicleId, s)
	-- sits low on its axles: chassis origin = wheel radius minus a sag above the ground, tilted
	local sag = 0.6
	local cf = CFrame.new(0, layout.WheelRadius - sag, 0) * CFrame.Angles(rng:NextNumber(-0.05, 0.05), rng:NextNumber(-0.3, 0.3), rng:NextNumber(-0.08, 0.08))
	body:PivotTo(cf)
	for _, child in body:GetChildren() do
		if child.Name ~= "Chassis" then
			child.Parent = model
		end
	end
	body:Destroy()
	-- one flat tyre left on, the rest of the corners sit on blocks
	local corners = { "Wheel_FL", "Wheel_FR", "Wheel_RL", "Wheel_RR" }
	local keep = corners[rng:NextInteger(1, 4)]
	for _, corner in corners do
		local wheelCF = cf * (layout.Wheels[corner] or CFrame.identity)
		if corner == keep then
			Kit.cylinder(model, "FlatTyre", layout.WheelWidth, layout.WheelRadius * 2 - 0.5, wheelCF * CFrame.new(0, -0.3, 0), P.RubberWorn, nil, "Rubber")
		else
			Kit.box(model, "Block", Vector3.new(1.2, layout.WheelRadius - sag + 0.2, 1.2), CFrame.new(wheelCF.Position.X * 0.8, (layout.WheelRadius - sag) / 2, wheelCF.Position.Z), P.Concrete, M.Concrete)
		end
	end
	return model
end

-- Bus shell for Heavy Hauls (section 6.2): long faded-yellow box with a window row.
function PropModels.busShell(model: Model, rng: Random)
	local L, W, H = 36, 9, 10
	local c = Kit.VehicleColors.bus_wreck
	local O = CFrame.Angles(0, rng:NextNumber(-0.1, 0.1), rng:NextNumber(-0.05, 0.05))
	local function S(name: string, x0: number, x1: number, y0: number, y1: number, z0: number, z1: number, color: Color3, material: Enum.Material?, role: string?)
		return Kit.span(model, name, O, x0, x1, y0, y1, z0, z1, color, material, role)
	end
	S("Bus_Floor", -W / 2, W / 2, 1.0, 2.4, -L / 2, L / 2, P.Underbody, M.Metal, "Metal")
	S("Bus_SideLower", -W / 2, -W / 2 + 0.3, 2.4, 5.5, -L / 2, L / 2, c, M.Metal, "Paint")
	S("Bus_SideLower", W / 2 - 0.3, W / 2, 2.4, 5.5, -L / 2, L / 2, c, M.Metal, "Paint")
	S("Bus_Roof", -W / 2, W / 2, H - 0.4, H, -L / 2, L / 2, c, M.Metal, "Paint")
	S("Bus_Front", -W / 2, W / 2, 2.4, H, -L / 2, -L / 2 + 0.3, c, M.Metal, "Paint")
	S("Bus_Back", -W / 2, W / 2, 2.4, H, L / 2 - 0.3, L / 2, c, M.Metal, "Paint")
	for i = 0, 8 do
		local z0 = -L / 2 + 2 + i * 3.6
		for _, s in { -1, 1 } do
			S("Bus_Pillar", s * W / 2 - 0.15, s * W / 2 + 0.15, 5.5, H - 0.4, z0 - 0.25, z0 + 0.25, c, M.Metal, "Paint")
			if rng:NextNumber() < 0.5 then
				local glass = S("Bus_Window", s * W / 2 - 0.05, s * W / 2 + 0.05, 5.6, H - 0.6, z0 + 0.25, z0 + 3.35, P.Glass, M.Glass, "Glass")
				glass.Transparency = 0.5
			end
		end
	end
	S("Bus_Stripe", -W / 2 - 0.02, W / 2 + 0.02, 4.2, 4.6, -L / 2, L / 2, P.Black)
	for _, z in { -L / 2 + 6, L / 2 - 7 } do
		for _, s in { -1, 1 } do
			Kit.cylinder(model, "Bus_Tyre", 1.4, 3.6, O * CFrame.new(s * (W / 2 - 0.7), 1.4, z), P.RubberWorn, nil, "Rubber")
		end
	end
	Kit.weather(model, 0.8, 21)
end

function PropModels.bikeFrame(model: Model, rng: Random)
	local O = CFrame.new(0, 0.3, 0) * CFrame.Angles(0, rng:NextNumber(0, 6), math.rad(80)) -- lying on its side
	local c = Kit.VehicleColors.bike_ebike
	local pts = {
		BB = Vector3.new(0, -0.35, 0.35),
		HT = Vector3.new(0, 0.9, -1.55),
		HTT = Vector3.new(0, 1.95, -1.85),
		ST = Vector3.new(0, 1.85, 0.95),
		RH = Vector3.new(0, 0, 2.3),
	}
	for _, pair in { { "BB", "HT" }, { "BB", "ST" }, { "ST", "HTT" }, { "HT", "HTT" }, { "BB", "RH" }, { "ST", "RH" } } do
		Kit.beam(model, "BikeTube", O, pts[pair[1]], pts[pair[2]], 0.26, c, M.Metal, "Paint", true)
	end
	Kit.weather(model, 0.8, 31)
end

-- Stack of flattened cars (scrapyard landmark, section 9.1).
function PropModels.crushedStack(count: number, seed: number?): Model
	local mesh = fromMesh("CrushedStack")
	if mesh then
		return mesh
	end
	local rng = Random.new(seed or 4)
	local model = Kit.newModel("CrushedStack", "Root", Vector3.new(0.4, 0.4, 0.4), CFrame.identity)
	local colors = { Kit.VehicleColors.car_hatch, Kit.VehicleColors.car_pickup, P.Olive, P.White, P.FadedBlue, P.Rust }
	for i = 0, count - 1 do
		local cf = CFrame.new(rng:NextNumber(-0.4, 0.4), 0.7 + i * 1.45, rng:NextNumber(-0.4, 0.4)) * CFrame.Angles(0, rng:NextNumber(-0.2, 0.2), rng:NextNumber(-0.03, 0.03))
		Kit.roundBox(model, "CrushedCar", Vector3.new(7, 1.4, 14), cf, colors[rng:NextInteger(1, #colors)], M.CorrodedMetal, "Paint", 0.3)
		Kit.box(model, "CrushedCar_Glass", Vector3.new(4, 0.2, 3), cf * CFrame.new(0, 0.65, -1), P.Glass:Lerp(P.Sand, 0.5), M.Glass, "Glass")
	end
	Kit.weather(model, 0.6, seed)
	return model
end

function PropModels.tyreStack(height: number): Model
	local model = Kit.newModel("TyreStack", "Root", Vector3.new(0.4, 0.4, 0.4), CFrame.identity)
	for i = 0, height - 1 do
		PropModels.tyre(model, CFrame.new(0, 0.4 + i * 0.78, 0) * CFrame.Angles(0, i * 0.4, 0) * Kit.AXIS_Y, 2.4)
	end
	return model
end

return PropModels
