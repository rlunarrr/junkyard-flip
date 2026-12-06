--!strict
--[[
  Models/PartModels
  Purpose:  One procedural model per part type (24 launch car parts + 12 e-bike parts + tow hitch).
            Rarity is a look, not a model: Kit.applyRarity recolours the Trim surface, rusts or
            chromes the Metal surfaces and adds sparkles/glow (section 8 rules for all parts).
  Doc:      Development guideline, section 8.1 (e-bike), 8.2 (hatchback), 8.3 (pickup), section 1
  Uses:     Models/Kit, Models/VehicleLayouts, Config/Items
  Used by:  Models/Assembler, Server/Dev/ModelGallery, (later) part icons and the reveal card
  Notes:    Pivot convention (section 1: "pivot at its mounting point"):
              Engine, Gearbox, Radiator  bottom centre, front of the part faces -Z
              Wheels                     hub centre, axle along X, outer face +X
              Suspension                 lower mount (hub height, inboard), strut grows up +Y
              Exhaust                    the tailpipe tip; the pipe runs forward along -Z
              E-bike parts               see VehicleLayouts.bike_ebike sockets
            Wheel sizes come from the layout of the vehicle the part is fitted to, so the same
            item also fits a tow truck's bigger wheel arches.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Kit = require(script.Parent.Kit)
local VehicleLayouts = require(script.Parent.VehicleLayouts)
local MeshCache = require(script.Parent.MeshCache)
local Items = require(ReplicatedStorage.Shared.Config.Items)

local P = Kit.Palette
local M = Enum.Material

type Params = { [string]: any }
type Builder = (model: Model, params: Params, layout: VehicleLayouts.Layout, rarity: number?) -> ()

local PartModels = {}

----------------------------------------------------------------------------------------------
-- Engines
----------------------------------------------------------------------------------------------

local function inlineEngine(model: Model, p: Params, _layout: VehicleLayouts.Layout, rarity: number?)
	local w, h, d, cyl = p.W, p.H, p.D, p.Cylinders
	local brand = Kit.BrandColor(p.Brand)
	Kit.span(model, "OilPan", CFrame.identity, -(w / 2 - 0.45), w / 2 - 0.45, 0, 0.35, -(d / 2 - 0.25), d / 2 - 0.25, P.SteelDark, M.Metal, "Metal")
	Kit.roundBox(model, "Block", Vector3.new(d, h * 0.42, w * 0.62), CFrame.new(0, 0.35 + h * 0.21, 0) * Kit.AXIS_Z, P.Steel, M.Metal, "Metal", 0.2)
	Kit.span(model, "Head", CFrame.identity, -w * 0.29, w * 0.29, 0.35 + h * 0.42, h * 0.8, -(d / 2 - 0.1), d / 2 - 0.1, P.SteelDark, M.Metal, "Metal")
	Kit.span(model, "TrimBand", CFrame.identity, -w * 0.3, w * 0.3, h * 0.78, h * 0.82, -(d / 2 - 0.12), d / 2 - 0.12, P.Steel, nil, "Trim")
	Kit.roundBox(model, "ValveCover", Vector3.new(d - 0.35, h * 0.14, w * 0.5), CFrame.new(0, h * 0.89, 0) * Kit.AXIS_Z, brand, nil, "Brand", 0.12)
	-- per cylinder: spark plug boot on top, intake runner on the left, exhaust header on the right
	for i = 1, cyl do
		local z = -d / 2 + (i - 0.5) * d / cyl
		Kit.cylinder(model, "PlugBoot", 0.3, 0.2, CFrame.new(0, h * 0.98, z) * Kit.AXIS_Y, P.Black)
		Kit.beam(model, "IntakeRunner", CFrame.identity, Vector3.new(-w * 0.27, h * 0.72, z), Vector3.new(-w * 0.47, h * 0.58, z), 0.3, P.Aluminium, M.Metal, "Metal", true)
		Kit.beam(model, "ExhaustHeader", CFrame.identity, Vector3.new(w * 0.27, h * 0.62, z), Vector3.new(w * 0.45, h * 0.42, z * 0.6), 0.26, P.CopperPipe, M.Metal, "Metal", true)
	end
	Kit.cylinder(model, "IntakePlenum", d * 0.85, 0.55, CFrame.new(-w * 0.47, h * 0.56, 0) * Kit.AXIS_Z, P.Aluminium, M.Metal, "Metal")
	Kit.cylinder(model, "ExhaustCollector", 0.9, 0.36, CFrame.new(w * 0.45, h * 0.38, d * 0.1) * Kit.AXIS_Y, P.CopperPipe, M.Metal, "Metal")
	-- front of the engine: pulleys and alternator
	Kit.cylinder(model, "CrankPulley", 0.15, 0.75, CFrame.new(0, h * 0.32, -d / 2 - 0.08) * Kit.AXIS_Z, P.SteelDark, M.Metal)
	Kit.cylinder(model, "Alternator", 0.55, 0.65, CFrame.new(w * 0.3, h * 0.6, -d / 2 + 0.25) * Kit.AXIS_Z, P.Aluminium, M.Metal, "Metal")
	Kit.box(model, "DriveBelt", Vector3.new(0.12, h * 0.36, 0.08), CFrame.new(w * 0.15, h * 0.46, -d / 2 - 0.12) * CFrame.Angles(0, 0, math.rad(-35)), P.Black)
	-- air filter: round canister on top towards the front
	Kit.cylinder(model, "AirFilter", 0.3, 1.0, CFrame.new(-w * 0.12, h * 1.0 + 0.1, -d * 0.25) * Kit.AXIS_Y, P.Black)
	Kit.cylinder(model, "AirFilter_Lid", 0.08, 1.05, CFrame.new(-w * 0.12, h * 1.0 + 0.27, -d * 0.25) * Kit.AXIS_Y, brand, nil, "Brand")
	if p.Turbo then
		-- the snail-shaped turbo housing on the exhaust side, piped to the intake
		local snail = CFrame.new(w * 0.58, h * 0.55, d * 0.12)
		Kit.cylinder(model, "Turbo_Housing", 0.45, 0.95, snail, P.Aluminium, M.Metal, "Metal")
		Kit.cylinder(model, "Turbo_Hot", 0.4, 0.75, snail * CFrame.new(-0.35, 0, 0), P.CopperPipe, M.Metal, "Metal")
		Kit.cylinder(model, "Turbo_Inlet", 0.45, 0.5, snail * CFrame.new(0, 0.2, -0.45) * Kit.AXIS_Z, P.Aluminium, M.Metal, "Metal")
		Kit.beam(model, "Turbo_Pipe", CFrame.identity, snail.Position + Vector3.new(0, 0.4, 0), Vector3.new(-w * 0.12, h * 1.05, -d * 0.25), 0.3, brand, nil, "Brand", true)
	end
	if rarity == 5 then
		-- Legendary: chrome velocity stacks poking up
		for i = 1, cyl do
			local z = -d / 2 + (i - 0.5) * d / cyl
			Kit.cylinder(model, "VelocityStack", 0.55, 0.32, CFrame.new(-w * 0.47, h * 0.85, z) * Kit.AXIS_Y, P.Chrome, M.Metal, "Metal")
		end
	end
end

local function vEngine(model: Model, p: Params, _layout: VehicleLayouts.Layout, rarity: number?)
	local w, h, d, cyl = p.W, p.H, p.D, p.Cylinders
	local brand = Kit.BrandColor(p.Brand)
	Kit.span(model, "OilPan", CFrame.identity, -(w / 2 - 0.7), w / 2 - 0.7, 0, 0.4, -(d / 2 - 0.3), d / 2 - 0.3, P.SteelDark, M.Metal, "Metal")
	Kit.roundBox(model, "Block", Vector3.new(d, h * 0.3, w * 0.55), CFrame.new(0, 0.4 + h * 0.15, 0) * Kit.AXIS_Z, P.Steel, M.Metal, "Metal", 0.2)
	local perBank = cyl // 2
	for _, s in { -1, 1 } do
		local bank = CFrame.new(s * w * 0.24, h * 0.62, 0) * CFrame.Angles(0, 0, -s * math.rad(35))
		Kit.box(model, "Bank", Vector3.new(w * 0.3, h * 0.36, d), bank, P.Steel, M.Metal, "Metal")
		Kit.roundBox(model, "ValveCover", Vector3.new(d - 0.3, 0.26, w * 0.28), bank * CFrame.new(0, h * 0.18 + 0.12, 0) * Kit.AXIS_Z, brand, nil, "Brand", 0.1)
		Kit.box(model, "TrimBand", Vector3.new(w * 0.31, 0.05, d - 0.1), bank * CFrame.new(0, h * 0.18, 0), P.Steel, nil, "Trim")
		for i = 1, perBank do
			local z = -d / 2 + (i - 0.5) * d / perBank
			Kit.beam(model, "ExhaustHeader", CFrame.identity, Vector3.new(s * w * 0.38, h * 0.55, z), Vector3.new(s * w * 0.52, h * 0.3, z * 0.7), 0.26, P.CopperPipe, M.Metal, "Metal", true)
			Kit.cylinder(model, "PlugBoot", 0.3, 0.18, (bank * CFrame.new(w * 0.15 * s, h * 0.2, z)) * Kit.AXIS_X, P.Black)
		end
		Kit.cylinder(model, "ExhaustCollector", 0.9, 0.38, CFrame.new(s * w * 0.52, h * 0.22, d * 0.15) * Kit.AXIS_Y, P.CopperPipe, M.Metal, "Metal")
	end
	-- intake manifold in the valley and a big round chrome air cleaner (classic V8 read)
	Kit.span(model, "IntakeManifold", CFrame.identity, -w * 0.17, w * 0.17, h * 0.6, h * 0.82, -(d / 2 - 0.3), d / 2 - 0.3, P.Aluminium, M.Metal, "Metal")
	Kit.cylinder(model, "AirCleaner", 0.35, if cyl >= 8 then 1.7 else 1.4, CFrame.new(0, h * 0.82 + 0.2, 0) * Kit.AXIS_Y, P.Chrome, M.Metal, "Metal")
	Kit.cylinder(model, "AirCleaner_Nut", 0.2, 0.25, CFrame.new(0, h * 0.82 + 0.45, 0) * Kit.AXIS_Y, brand, nil, "Brand")
	Kit.cylinder(model, "CrankPulley", 0.15, 0.85, CFrame.new(0, h * 0.3, -d / 2 - 0.08) * Kit.AXIS_Z, P.SteelDark, M.Metal)
	Kit.cylinder(model, "WaterPump", 0.3, 0.55, CFrame.new(0, h * 0.55, -d / 2 - 0.1) * Kit.AXIS_Z, P.Aluminium, M.Metal, "Metal")
	Kit.cylinder(model, "Alternator", 0.55, 0.7, CFrame.new(w * 0.32, h * 0.72, -d / 2 + 0.25) * Kit.AXIS_Z, P.Aluminium, M.Metal, "Metal")
	if rarity == 5 then
		-- "Nordlys V8 Twin-Turbo" look: chrome intake stacks sticking out of the bonnet (section 8.3)
		for i = 1, perBank do
			local z = -d / 2 + (i - 0.5) * d / perBank
			for _, s in { -1, 1 } do
				Kit.cylinder(model, "IntakeStack", 1.1, 0.34, CFrame.new(s * 0.35, h * 0.82 + 0.75, z) * Kit.AXIS_Y, P.Chrome, M.Metal, "Metal")
			end
		end
		for _, s in { -1, 1 } do
			Kit.cylinder(model, "Turbo_Housing", 0.45, 0.85, CFrame.new(s * (w * 0.55), h * 0.5, d * 0.35), P.Aluminium, M.Metal, "Metal")
		end
	end
end

----------------------------------------------------------------------------------------------
-- Gearboxes
----------------------------------------------------------------------------------------------

local function gearbox(model: Model, p: Params)
	local L, k = p.L, p.Scale or 1
	local brand = Kit.BrandColor(p.Brand)
	local front = -L / 2
	Kit.cylinder(model, "BellHousing", 0.7 * k, 1.45 * k, CFrame.new(0, 0.75 * k, front + 0.35 * k) * Kit.AXIS_Z, P.Aluminium, M.Metal, "Metal")
	Kit.cylinder(model, "BellHousing_Taper", 0.4 * k, 1.1 * k, CFrame.new(0, 0.7 * k, front + 0.85 * k) * Kit.AXIS_Z, P.Aluminium, M.Metal, "Metal")
	Kit.cylinder(model, "TrimRing", 0.08, 1.5 * k, CFrame.new(0, 0.75 * k, front + 0.05) * Kit.AXIS_Z, P.Steel, nil, "Trim")
	local caseLen = L - 1.1 * k
	Kit.roundBox(model, "Case", Vector3.new(caseLen, 0.85 * k, 0.95 * k), CFrame.new(0, 0.55 * k, front + 1.05 * k + caseLen / 2) * Kit.AXIS_Z, P.Aluminium, M.Metal, "Metal", 0.2 * k)
	for i = 1, 3 do
		local z = front + 1.05 * k + i * caseLen / 4
		Kit.box(model, "Case_Rib", Vector3.new(1.0 * k, 0.9 * k, 0.08), CFrame.new(0, 0.55 * k, z), P.Steel, M.Metal, "Metal")
	end
	Kit.cylinder(model, "TailShaft", 0.5, 0.35 * k, CFrame.new(0, 0.55 * k, L / 2 + 0.1) * Kit.AXIS_Z, P.SteelDark, M.Metal, "Metal")
	Kit.box(model, "BrandPlate", Vector3.new(0.06, 0.35 * k, 0.8 * k), CFrame.new(0.49 * k, 0.6 * k, front + 1.1 * k + caseLen / 2), brand, nil, "Brand")
	if p.Auto then
		Kit.span(model, "FluidPan", CFrame.identity, -0.45 * k, 0.45 * k, 0, 0.15 * k, front + 1.2 * k, L / 2 - 0.3, P.SteelDark, M.Metal, "Metal")
		for _, s in { -1, 1 } do
			Kit.beam(model, "CoolerLine", CFrame.identity, Vector3.new(s * 0.45 * k, 0.4 * k, front + 1.4 * k), Vector3.new(s * 0.45 * k, 0.9 * k, front - 0.2), 0.1, P.Hose, nil, nil, true)
		end
		Kit.box(model, "Solenoid", Vector3.new(0.4, 0.3, 0.5), CFrame.new(-0.55 * k, 0.4 * k, L * 0.1), brand, nil, "Brand")
	else
		local top = Vector3.new(0, 0.95 * k, front + 1.3 * k + caseLen * 0.3)
		local lever = if p.Sport then 0.55 else 0.85
		Kit.box(model, "ShifterBoot", Vector3.new(0.4, 0.2, 0.4), CFrame.new(top), P.Black)
		Kit.beam(model, "ShiftLever", CFrame.identity, top, top + Vector3.new(0, lever, -0.1), 0.12, P.Chrome, M.Metal, "Metal", true)
		Kit.ball(model, "ShiftKnob", if p.Sport then 0.34 else 0.28, CFrame.new(top + Vector3.new(0, lever, -0.1)), if p.Sport then brand else P.Black, nil, if p.Sport then "Brand" else nil)
	end
end

----------------------------------------------------------------------------------------------
-- Wheels (one wheel; the assembler clones it to every corner)
----------------------------------------------------------------------------------------------

local function wheel(model: Model, p: Params, layout: VehicleLayouts.Layout)
	local r, w = layout.WheelRadius, layout.WheelWidth
	local brand = Kit.BrandColor(p.Brand)
	local style = p.Style
	local face = w / 2
	local tyreD = if style == "Offroad" then 2 * r - 0.2 else 2 * r
	Kit.cylinder(model, "Tyre", w, tyreD, CFrame.identity, P.Rubber, nil, "Rubber")
	Kit.cylinder(model, "Tyre_Shoulder", w + 0.06, tyreD - 0.3, CFrame.identity, P.Rubber, nil, "Rubber")
	if style == "Offroad" then
		-- chunky tread blocks, staggered
		for i = 0, 15 do
			local angle = i / 16 * 2 * math.pi
			local offset = if i % 2 == 0 then w * 0.22 else -w * 0.22
			Kit.box(model, "Tread", Vector3.new(w * 0.5, 0.22, 0.55), CFrame.Angles(angle, 0, 0) * CFrame.new(offset, r - 0.12, 0), P.Rubber, nil, "Rubber")
		end
	end
	-- rarity stripe on the outer sidewall (Trim)
	Kit.ring(model, "SidewallStripe", CFrame.new(face + 0.035, 0, 0), tyreD - 0.35, 0.1, 0.03, 16, P.Steel, nil, "Trim")
	local rimD = 2 * r * 0.62
	if style == "Steel" then
		Kit.cylinder(model, "Rim", 0.1, rimD, CFrame.new(face + 0.02, 0, 0), P.SteelDark, M.Metal, "Metal")
		Kit.cylinder(model, "Hubcap", 0.1, rimD * 0.82, CFrame.new(face + 0.09, 0, 0), P.Chrome, M.Metal, "Metal")
		for i = 0, 7 do
			local a = i / 8 * 2 * math.pi
			Kit.box(model, "Hubcap_Vent", Vector3.new(0.04, 0.1, rimD * 0.18), CFrame.new(face + 0.15, 0, 0) * CFrame.Angles(a, 0, 0) * CFrame.new(0, rimD * 0.28, 0), P.SteelDark, M.Metal)
		end
		Kit.cylinder(model, "Hubcap_Badge", 0.06, rimD * 0.22, CFrame.new(face + 0.17, 0, 0), brand, nil, "Brand")
	elseif style == "Alloy5" then
		Kit.cylinder(model, "Rim_Barrel", 0.08, rimD, CFrame.new(face + 0.0, 0, 0), P.Black)
		Kit.ring(model, "Rim_Lip", CFrame.new(face + 0.06, 0, 0), rimD + 0.1, 0.14, 0.12, 16, P.Aluminium, M.Metal, "Metal")
		for i = 0, 4 do
			local a = i / 5 * 2 * math.pi
			Kit.box(model, "Spoke", Vector3.new(0.12, rimD / 2 - 0.05, 0.28), CFrame.new(face + 0.08, 0, 0) * CFrame.Angles(a, 0, 0) * CFrame.new(0, rimD / 4, 0), P.Aluminium, M.Metal, "Metal")
		end
		Kit.cylinder(model, "CentreCap", 0.1, rimD * 0.25, CFrame.new(face + 0.12, 0, 0), brand, nil, "Brand")
		-- brake disc visible through the spokes
		Kit.cylinder(model, "BrakeDisc", 0.1, rimD * 0.8, CFrame.new(face - 0.2, 0, 0), P.Steel, M.Metal)
		Kit.box(model, "BrakeCaliper", Vector3.new(0.3, 0.5, 0.35), CFrame.new(face - 0.12, rimD * 0.3, -rimD * 0.12), brand, nil, "Brand")
	else -- "SteelWork": plain work wheel with round cut-outs and a big hub
		Kit.cylinder(model, "Rim", 0.1, rimD, CFrame.new(face + 0.02, 0, 0), P.White, M.Metal, "Metal")
		for i = 0, 5 do
			local a = i / 6 * 2 * math.pi
			Kit.cylinder(model, "Rim_Hole", 0.04, rimD * 0.16, CFrame.new(face + 0.08, 0, 0) * CFrame.Angles(a, 0, 0) * CFrame.new(0, rimD * 0.32, 0), P.Black)
		end
		Kit.cylinder(model, "Hub", 0.3, rimD * 0.35, CFrame.new(face + 0.12, 0, 0), brand, M.Metal, "Brand")
		for i = 0, 5 do
			local a = i / 6 * 2 * math.pi
			Kit.cylinder(model, "LugNut", 0.12, 0.12, CFrame.new(face + 0.28, 0, 0) * CFrame.Angles(a, 0, 0) * CFrame.new(0, rimD * 0.12, 0), P.Chrome, M.Metal, "Metal")
		end
	end
end

----------------------------------------------------------------------------------------------
-- Suspension (one corner)
----------------------------------------------------------------------------------------------

local function suspension(model: Model, p: Params)
	local brand = Kit.BrandColor(p.Brand)
	local kind = p.Kind
	if kind == "Leaf" then
		-- leaf pack along Z, U-bolts, shackle, angled damper
		for i = 0, 3 do
			local len = 3.6 - i * 0.6
			Kit.box(model, "Leaf", Vector3.new(0.55, 0.12, len), CFrame.new(0, 0.1 - i * 0.13, 0), if i == 0 then P.SteelDark else P.Steel, M.Metal, "Metal")
		end
		Kit.box(model, "ClampPlate", Vector3.new(0.7, 0.12, 0.8), CFrame.new(0, 0.22, 0), brand, nil, "Brand")
		Kit.box(model, "Spacer", Vector3.new(0.6, 0.3, 0.6), CFrame.new(0, 0.43, 0), P.Steel, nil, "Trim")
		for _, s in { -1, 1 } do
			Kit.box(model, "UBolt", Vector3.new(0.08, 0.9, 0.08), CFrame.new(s * 0.32, 0.1, 0.3), P.Chrome, M.Metal, "Metal")
			Kit.box(model, "UBolt", Vector3.new(0.08, 0.9, 0.08), CFrame.new(s * 0.32, 0.1, -0.3), P.Chrome, M.Metal, "Metal")
			Kit.box(model, "Shackle", Vector3.new(0.5, 0.5, 0.15), CFrame.new(0, 0.3, s * 1.85), P.SteelDark, M.Metal, "Metal")
		end
		Kit.beam(model, "Damper", CFrame.identity, Vector3.new(-0.1, 0.2, 0.7), Vector3.new(-0.1, 1.7, 1.3), 0.3, P.SteelDark, M.Metal, "Metal", true)
		return
	end
	local lifted = kind == "LiftKit"
	local lowered = kind == "Coilover"
	local height = if lifted then 2.6 elseif lowered then 1.75 else 2.1
	local bodyColor = if lowered then brand else P.SteelDark
	Kit.cylinder(model, "Damper_Body", height * 0.55, 0.38, CFrame.new(0, height * 0.275, 0) * Kit.AXIS_Y, bodyColor, M.Metal, if lowered then "Brand" else "Metal")
	Kit.cylinder(model, "Damper_Rod", height * 0.5, 0.15, CFrame.new(0, height * 0.75, 0) * Kit.AXIS_Y, P.Chrome, M.Metal, "Metal")
	Kit.cylinder(model, "SpringSeat_Lower", 0.1, 0.95, CFrame.new(0, height * 0.3, 0) * Kit.AXIS_Y, P.Steel, nil, "Trim")
	Kit.cylinder(model, "TopMount", 0.18, 0.95, CFrame.new(0, height, 0) * Kit.AXIS_Y, P.SteelDark, M.Metal, "Metal")
	Kit.coil(model, "Spring", CFrame.new(0, height * 0.32, 0), height * 0.62, if lifted then 1.0 else 0.85, if lowered then 6 else 5, 0.13, if lowered then P.Chrome else brand, M.Metal, if lowered then "Metal" else "Brand")
	Kit.cylinder(model, "LowerMount", 0.35, 0.3, CFrame.new(0, 0, 0), P.SteelDark, M.Metal, "Metal")
	if lowered then
		Kit.cylinder(model, "AdjustCollar", 0.12, 0.6, CFrame.new(0, height * 0.24, 0) * Kit.AXIS_Y, P.Aluminium, M.Metal, "Metal")
		Kit.cylinder(model, "AdjustCollar", 0.12, 0.6, CFrame.new(0, height * 0.18, 0) * Kit.AXIS_Y, P.Aluminium, M.Metal, "Metal")
	end
	if lifted then
		Kit.box(model, "LiftBlock", Vector3.new(0.8, 0.45, 0.8), CFrame.new(0, height + 0.3, 0), brand, nil, "Brand")
		Kit.cylinder(model, "Reservoir", 0.8, 0.3, CFrame.new(0.4, height * 0.6, 0.25) * Kit.AXIS_Y, P.Aluminium, M.Metal, "Metal")
		Kit.beam(model, "ReservoirHose", CFrame.identity, Vector3.new(0.4, height * 0.4, 0.25), Vector3.new(0.1, height * 0.3, 0.1), 0.08, P.Hose, nil, nil, true)
	end
end

----------------------------------------------------------------------------------------------
-- Exhausts (pivot at the tailpipe tip, pipe runs forward)
----------------------------------------------------------------------------------------------

local function exhaust(model: Model, p: Params, layout: VehicleLayouts.Layout)
	local brand = Kit.BrandColor(p.Brand)
	local tip = layout.Sockets.Exhaust or CFrame.identity
	local gearboxZ = (layout.Sockets.Gearbox or CFrame.new(0, 0, -2)).Position.Z
	local L = math.max(3, tip.Position.Z - gearboxZ)
	local frontX = -tip.Position.X -- pipe starts under the car's centre line
	local kind = p.Kind
	local pipeColor = if kind == "Twin" then P.Steel else P.SteelDark
	local front = Vector3.new(frontX, 0.25, -L)
	if kind == "SideStack" then
		local turnZ = -math.min(6, L - 1)
		Kit.beam(model, "Pipe_Front", CFrame.identity, front, Vector3.new(frontX * 0.5, 0.15, turnZ), 0.34, pipeColor, M.Metal, "Metal", true)
		Kit.roundBox(model, "Muffler", Vector3.new(1.8, 0.65, 0.95), CFrame.new(frontX * 0.4, 0.15, turnZ + 2.0) * Kit.AXIS_Z, pipeColor, M.Metal, "Metal", 0.25)
		Kit.box(model, "Muffler_Label", Vector3.new(0.05, 0.35, 0.9), CFrame.new(frontX * 0.4 + 0.49, 0.15, turnZ + 2.0), brand, nil, "Brand")
		Kit.beam(model, "Pipe_Side", CFrame.identity, Vector3.new(frontX * 0.5, 0.15, turnZ), Vector3.new(2.3, 0.15, turnZ), 0.34, pipeColor, M.Metal, "Metal", true)
		for _, dz in { -0.25, 0.25 } do
			Kit.cylinder(model, "Tip", 0.7, 0.42, CFrame.new(2.4, 0.2, turnZ + dz), P.Chrome, M.Metal, "Metal")
		end
		Kit.cylinder(model, "TipTrim", 0.08, 0.5, CFrame.new(2.0, 0.2, turnZ), P.Steel, nil, "Trim")
		return
	end
	-- main pipe from the gearbox area back to the muffler
	local mufflerZ = if kind == "Twin" then -1.2 else -L * 0.4
	Kit.beam(model, "Pipe_Front", CFrame.identity, front, Vector3.new(0, 0.05, mufflerZ - 1.0), 0.32, pipeColor, M.Metal, "Metal", true)
	Kit.cylinder(model, "Catalyst", 1.0, 0.55, CFrame.new(frontX * 0.6, 0.2, -L * 0.75) * Kit.AXIS_Z, P.Steel, M.Metal, "Metal")
	if kind == "Twin" then
		Kit.roundBox(model, "RearBox", Vector3.new(2.2, 0.6, 1.2), CFrame.new(-0.2, 0.05, mufflerZ), P.Steel, M.Metal, "Metal", 0.25)
		Kit.box(model, "RearBox_Label", Vector3.new(0.9, 0.3, 0.05), CFrame.new(-0.2, 0.05, mufflerZ + 0.61), brand, nil, "Brand")
		Kit.cylinder(model, "Resonator", 1.2, 0.5, CFrame.new(frontX * 0.3, 0.1, -L * 0.45) * Kit.AXIS_Z, P.Steel, M.Metal, "Metal")
		for _, dx in { -0.55, 0.15 } do
			Kit.beam(model, "Pipe_Tip", CFrame.identity, Vector3.new(dx, 0.05, mufflerZ + 0.5), Vector3.new(dx, 0.05, 0), 0.3, P.Steel, M.Metal, "Metal", true)
			Kit.cylinder(model, "Tip", 0.55, 0.48, CFrame.new(dx, 0.05, 0.05) * Kit.AXIS_Z, P.Chrome, M.Metal, "Metal")
			Kit.cylinder(model, "TipTrim", 0.06, 0.52, CFrame.new(dx, 0.05, -0.25) * Kit.AXIS_Z, P.Steel, nil, "Trim")
		end
		return
	end
	-- single pipe ("Single" rusty hatch pipe / "Tailpipe" dented pickup pipe)
	Kit.roundBox(model, "Muffler", Vector3.new(1.8, 0.6, 0.9), CFrame.new(0, 0.05, mufflerZ) * Kit.AXIS_Z, pipeColor, M.Metal, "Metal", 0.25)
	Kit.box(model, "Muffler_Label", Vector3.new(0.05, 0.3, 0.8), CFrame.new(0.46, 0.05, mufflerZ), brand, nil, "Brand")
	Kit.cylinder(model, "MufflerBand", 0.1, 0.95, CFrame.new(0, 0.05, mufflerZ + 0.5) * Kit.AXIS_Z, P.Steel, nil, "Trim")
	local kink = if kind == "Tailpipe" then Vector3.new(0.25, -0.1, -0.8) else Vector3.new(0, 0, -0.8)
	Kit.beam(model, "Pipe_Rear", CFrame.identity, Vector3.new(0, 0.05, mufflerZ + 0.9), kink, 0.28, pipeColor, M.Metal, "Metal", true)
	Kit.beam(model, "Pipe_Tail", CFrame.identity, kink, Vector3.new(0, 0, 0), 0.28, pipeColor, M.Metal, "Metal", true)
	Kit.cylinder(model, "Tip", 0.3, 0.36, CFrame.new(0, 0, 0) * Kit.AXIS_Z, P.Steel, M.Metal, "Metal")
	Kit.box(model, "Hanger", Vector3.new(0.12, 0.3, 0.12), CFrame.new(0, 0.3, mufflerZ + 1.2), P.Rubber, nil, "Rubber")
end

----------------------------------------------------------------------------------------------
-- Radiators (bottom centre, faces -Z)
----------------------------------------------------------------------------------------------

local function radiator(model: Model, p: Params)
	local w, h = p.W, p.H
	local brand = Kit.BrandColor(p.Brand)
	local kind = p.Kind
	local depth = if kind == "HD" then 0.5 elseif kind == "Race" then 0.3 else 0.38
	local frame = if kind == "Race" then P.Aluminium elseif kind == "Dented" then P.SteelDark else P.Steel
	Kit.span(model, "Tank_Top", CFrame.identity, -w / 2, w / 2, h - 0.28, h, -depth / 2 - 0.05, depth / 2 + 0.05, frame, M.Metal, "Metal")
	Kit.span(model, "Tank_Bottom", CFrame.identity, -w / 2, w / 2, 0, 0.28, -depth / 2 - 0.05, depth / 2 + 0.05, frame, M.Metal, "Metal")
	Kit.span(model, "Core", CFrame.identity, -(w / 2 - 0.12), w / 2 - 0.12, 0.28, h - 0.28, -depth / 2, depth / 2, P.Underbody, M.Metal)
	for _, s in { -1, 1 } do
		Kit.span(model, "SideBracket", CFrame.identity, s * (w / 2 - 0.12), s * (w / 2 + 0.02), 0, h, -depth / 2 - 0.06, depth / 2 + 0.06, P.Steel, nil, "Trim")
	end
	local fins = math.floor((w - 0.4) / 0.24)
	local rng = Random.new(3)
	for i = 0, fins - 1 do
		local x = -(w / 2 - 0.25) + i * (w - 0.5) / math.max(fins - 1, 1)
		local cf = CFrame.new(x, h / 2, -depth / 2 - 0.02)
		if kind == "Dented" and i >= fins * 0.35 and i <= fins * 0.55 then
			cf = cf * CFrame.new(0, 0, 0.12) * CFrame.Angles(0, 0, math.rad(rng:NextNumber(-12, 12)))
		end
		Kit.box(model, "Fin", Vector3.new(0.06, h - 0.62, 0.06), cf, frame, M.Metal, "Metal")
	end
	if kind == "Dented" then
		Kit.box(model, "Dent", Vector3.new(w * 0.22, h * 0.35, 0.05), CFrame.new(w * 0.05, h * 0.45, -depth / 2 - 0.03) * CFrame.Angles(0, 0, 0.3), P.RustDark, M.CorrodedMetal)
	end
	-- radiator cap on the top tank and hoses back towards the engine
	Kit.cylinder(model, "Cap", 0.12, 0.35, CFrame.new(w * 0.32, h + 0.06, 0) * Kit.AXIS_Y, brand, nil, "Brand")
	local hoseColor = if kind == "Race" then brand else P.Hose
	Kit.beam(model, "Hose_Upper", CFrame.identity, Vector3.new(-w * 0.3, h - 0.15, depth / 2), Vector3.new(-w * 0.15, h - 0.25, depth / 2 + 1.0), 0.28, hoseColor, nil, if kind == "Race" then "Brand" else nil, true)
	Kit.beam(model, "Hose_Lower", CFrame.identity, Vector3.new(w * 0.3, 0.2, depth / 2), Vector3.new(w * 0.1, 0.35, depth / 2 + 1.0), 0.28, hoseColor, nil, if kind == "Race" then "Brand" else nil, true)
	if kind == "HD" or kind == "Stock" then
		-- fan shroud and fan behind the core
		local fanD = h * (if kind == "HD" then 0.82 else 0.7)
		Kit.cylinder(model, "FanShroud", 0.3, fanD, CFrame.new(0, h / 2, depth / 2 + 0.2) * Kit.AXIS_Z, P.Black)
		for i = 0, 4 do
			local a = i / 5 * 2 * math.pi
			Kit.box(model, "FanBlade", Vector3.new(0.3, fanD * 0.42, 0.05), CFrame.new(0, h / 2, depth / 2 + 0.4) * CFrame.Angles(0, 0, a) * CFrame.new(0, fanD * 0.22, 0) * CFrame.Angles(0, 0.4, 0), if kind == "HD" then brand else P.SteelDark, nil, if kind == "HD" then "Brand" else nil)
		end
	end
	if kind == "HD" then
		Kit.box(model, "BrandPlate", Vector3.new(0.9, 0.18, 0.05), CFrame.new(0, h - 0.14, -depth / 2 - 0.08), brand, nil, "Brand")
	end
end

----------------------------------------------------------------------------------------------
-- Tow hitch (optional cosmetic pickup socket, section 8.3)
----------------------------------------------------------------------------------------------

local function towHitch(model: Model, p: Params)
	local brand = Kit.BrandColor(p.Brand)
	Kit.span(model, "Receiver", CFrame.identity, -0.3, 0.3, -0.3, 0.3, -1.0, 0.3, P.SafetyBlack, M.Metal, "Metal")
	Kit.span(model, "Crossbar", CFrame.identity, -2.2, 2.2, -0.15, 0.25, -1.0, -0.6, P.SafetyBlack, M.Metal, "Metal")
	Kit.span(model, "Drawbar", CFrame.identity, -0.22, 0.22, -0.2, 0.2, 0.3, 1.0, P.Chrome, M.Metal, "Metal")
	Kit.ball(model, "Ball", 0.5, CFrame.new(0, 0.45, 0.8), P.Chrome, M.Metal, "Metal")
	Kit.box(model, "TrimPin", Vector3.new(0.7, 0.08, 0.08), CFrame.new(0, 0, 0.1), P.Steel, nil, "Trim")
	Kit.box(model, "Cover", Vector3.new(0.5, 0.06, 0.4), CFrame.new(0, 0.33, -0.2), brand, nil, "Brand")
end

----------------------------------------------------------------------------------------------
-- E-bike parts (section 8.1)
----------------------------------------------------------------------------------------------

local BB = Vector3.new(0, -0.35, 0.35) -- bottom bracket, bike chassis space
local HT_BOTTOM = Vector3.new(0, 0.9, -1.55)
local HT_TOP = Vector3.new(0, 1.95, -1.85)
local ST_TOP = Vector3.new(0, 1.85, 0.95)
local REAR_HUB = Vector3.new(0, 0, 2.3)
local FRONT_HUB = Vector3.new(0, 0, -2.3)

local function bikeFrame(model: Model, p: Params)
	local trail = p.Kind == "Trail"
	local t = if trail then 0.32 else 0.24
	local paint = Kit.VehicleColors.bike_ebike
	local brand = Kit.BrandColor(p.Brand)
	local O = CFrame.identity
	local topTubeEnd = if trail then ST_TOP + Vector3.new(0, -0.45, -0.1) else ST_TOP + Vector3.new(0, -0.15, 0)
	Kit.beam(model, "DownTube", O, BB, HT_BOTTOM, t + 0.14, paint, M.Metal, "Paint", true)
	Kit.beam(model, "SeatTube", O, BB, ST_TOP, t, paint, M.Metal, "Paint", true)
	if trail then
		Kit.beam(model, "TopTube", O, topTubeEnd, HT_TOP + Vector3.new(0, -0.15, 0), t, paint, M.Metal, "Paint", true)
	else
		-- city frame: low step-through tube
		Kit.beam(model, "StepTube", O, BB + Vector3.new(0, 0.5, -0.2), HT_BOTTOM + Vector3.new(0, 0.4, -0.05), t, paint, M.Metal, "Paint", true)
	end
	Kit.beam(model, "HeadTube", O, HT_BOTTOM, HT_TOP, t + 0.12, paint, M.Metal, "Paint", true)
	for _, s in { -1, 1 } do
		local hub = REAR_HUB + Vector3.new(s * 0.28, 0, 0)
		Kit.beam(model, "ChainStay", O, BB + Vector3.new(s * 0.15, 0, 0), hub, t * 0.7, paint, M.Metal, "Paint", true)
		Kit.beam(model, "SeatStay", O, ST_TOP + Vector3.new(s * 0.12, -0.25, 0), hub, t * 0.6, paint, M.Metal, "Paint", true)
		local fork = FRONT_HUB + Vector3.new(s * 0.28, 0, 0)
		Kit.beam(model, "Fork", O, HT_BOTTOM + Vector3.new(s * 0.2, 0, 0), fork, if trail then 0.26 else 0.18, if trail then P.SteelDark else P.Steel, M.Metal, "Metal", true)
	end
	Kit.box(model, "DownTube_Decal", Vector3.new(t + 0.16, 0.25, 0.9), CFrame.lookAt(BB:Lerp(HT_BOTTOM, 0.7), HT_BOTTOM) * CFrame.new(0, 0, 0), brand, nil, "Brand")
	Kit.box(model, "TrimBand", Vector3.new(t + 0.18, t + 0.18, 0.1), CFrame.lookAt(BB:Lerp(ST_TOP, 0.75), ST_TOP), P.Steel, nil, "Trim")
	-- cockpit: stem, bars, grips
	local barCentre = HT_TOP + Vector3.new(0, 0.3, -0.1)
	Kit.beam(model, "Stem", O, HT_TOP, barCentre, 0.2, P.SteelDark, M.Metal, "Metal", true)
	local barHalf = if trail then 1.25 else 1.0
	Kit.cylinder(model, "Handlebar", 2 * barHalf, 0.16, CFrame.new(barCentre), P.SteelDark, M.Metal, "Metal")
	for _, s in { -1, 1 } do
		Kit.cylinder(model, "Grip", 0.5, 0.24, CFrame.new(barCentre + Vector3.new(s * (barHalf - 0.2), 0, 0)), P.Black)
	end
	-- seat post and saddle
	Kit.beam(model, "SeatPost", O, ST_TOP, ST_TOP + Vector3.new(0, 0.45, 0.08), 0.16, P.SteelDark, M.Metal, "Metal", true)
	Kit.roundBox(model, "Saddle", Vector3.new(0.55, 0.22, 1.1), CFrame.new(ST_TOP + Vector3.new(0, 0.55, 0.05)) * Kit.AXIS_Z, P.Black, nil, nil, 0.1)
	-- cranks, chainring and pedals
	Kit.cylinder(model, "Chainring", 0.06, 0.9, CFrame.new(BB + Vector3.new(0.3, 0, 0)), P.Steel, M.Metal, "Metal")
	for _, s in { -1, 1 } do
		local pedal = BB + Vector3.new(s * 0.45, s * 0.55, s * 0.15)
		Kit.beam(model, "Crank", O, BB + Vector3.new(s * 0.38, 0, 0), pedal, 0.12, P.SteelDark, M.Metal, "Metal")
		Kit.box(model, "Pedal", Vector3.new(0.45, 0.08, 0.3), CFrame.new(pedal + Vector3.new(s * 0.2, 0, 0)), P.Black)
	end
	Kit.beam(model, "Chain", O, BB + Vector3.new(0.3, 0.42, 0), REAR_HUB + Vector3.new(0.3, 0.2, 0), 0.06, P.SteelDark, M.Metal)
	Kit.beam(model, "Chain", O, BB + Vector3.new(0.3, -0.42, 0), REAR_HUB + Vector3.new(0.3, -0.2, 0), 0.06, P.SteelDark, M.Metal)
	if trail then
		-- suspension fork stanchions and a rear shock
		Kit.beam(model, "RearShock", O, BB:Lerp(ST_TOP, 0.55), ST_TOP:Lerp(HT_TOP, 0.25) + Vector3.new(0, -0.35, 0), 0.22, brand, M.Metal, "Brand", true)
	else
		-- city extras: fenders, rear rack and a front basket
		Kit.ring(model, "Fender_Rear", CFrame.new(REAR_HUB) * CFrame.Angles(math.rad(-30), 0, 0), 2.85, 0.06, 0.4, 9, paint, nil, "Paint")
		Kit.span(model, "RearRack", O, -0.4, 0.4, 1.35, 1.42, 1.5, 2.9, P.SteelDark, M.Metal, "Metal")
		Kit.beam(model, "RearRack_Strut", O, Vector3.new(0, 1.38, 2.8), REAR_HUB + Vector3.new(0, 0.1, 0.1), 0.08, P.SteelDark, M.Metal, "Metal")
		Kit.span(model, "Basket", O, -0.6, 0.6, HT_TOP.Y - 0.6, HT_TOP.Y + 0.1, HT_TOP.Z - 1.25, HT_TOP.Z - 0.3, P.WoodDark, M.Wood)
		Kit.box(model, "HeadLight", Vector3.new(0.3, 0.25, 0.1), CFrame.new(HT_TOP + Vector3.new(0, -0.3, -1.3)), P.HeadLight, M.Neon, "Light")
	end
end

local function bikeWheelOne(model: Model, centre: CFrame, trail: boolean, brand: Color3)
	local outer = if trail then 2.7 else 2.5
	local band = if trail then 0.4 else 0.3
	Kit.ring(model, "Tyre", centre, outer, band, if trail then 0.5 else 0.4, 18, P.Rubber, nil, "Rubber")
	Kit.ring(model, "Rim", centre, outer - 2 * band + 0.05, 0.12, 0.3, 18, if trail then P.Black else P.Aluminium, M.Metal, "Metal")
	Kit.ring(model, "RimStripe", centre * CFrame.new(0.16, 0, 0), outer - 2 * band - 0.02, 0.06, 0.02, 18, P.Steel, nil, "Trim")
	Kit.cylinder(model, "Hub", 0.45, 0.28, centre, P.SteelDark, M.Metal, "Metal")
	local spokes = if trail then 6 else 12
	local spokeR = (outer - 2 * band) / 2
	for i = 0, spokes - 1 do
		local a = i / spokes * 2 * math.pi
		local side = if i % 2 == 0 then 0.1 else -0.1
		local tip = (centre * CFrame.Angles(a, 0, 0) * CFrame.new(0, spokeR, 0)).Position
		local hub = (centre * CFrame.new(side, 0, 0)).Position
		Kit.beam(model, "Spoke", CFrame.identity, hub, tip, if trail then 0.14 else 0.05, if trail then brand else P.Steel, M.Metal, if trail then "Brand" else "Metal")
	end
	if trail then
		for i = 0, 15 do
			local a = i / 16 * 2 * math.pi
			Kit.box(model, "Knob", Vector3.new(0.45, 0.12, 0.3), centre * CFrame.Angles(a, 0, 0) * CFrame.new(0, outer / 2, 0), P.Rubber, nil, "Rubber")
		end
	end
end

local function bikeWheels(model: Model, p: Params, layout: VehicleLayouts.Layout)
	local trail = p.Kind == "Trail"
	local brand = Kit.BrandColor(p.Brand)
	-- Wheelset socket is the bike origin; one model holds both wheels
	bikeWheelOne(model, layout.Wheels.Wheel_F or CFrame.new(0, 0, -2.3), trail, brand)
	bikeWheelOne(model, layout.Wheels.Wheel_R or CFrame.new(0, 0, 2.3), trail, brand)
end

local function bikeMotor(model: Model, p: Params)
	local brand = Kit.BrandColor(p.Brand)
	if p.Kind == "Mid" then
		-- box at the cranks; the socket is the rear hub, so offset to the bottom bracket
		local at = CFrame.new(BB - REAR_HUB)
		Kit.roundBox(model, "MidMotor", Vector3.new(0.55, 0.75, 0.8), at * CFrame.new(0, 0.05, -0.1), P.SteelDark, M.Metal, "Metal", 0.2)
		Kit.box(model, "MidMotor_Cover", Vector3.new(0.05, 0.4, 0.5), at * CFrame.new(0.3, 0.05, -0.1), brand, nil, "Brand")
		Kit.box(model, "TrimBand", Vector3.new(0.6, 0.06, 0.82), at * CFrame.new(0, 0.3, -0.1), P.Steel, nil, "Trim")
	else
		-- fat round drum in the rear wheel centre
		Kit.cylinder(model, "HubMotor", 0.55, 0.95, CFrame.identity, P.SteelDark, M.Metal, "Metal")
		Kit.cylinder(model, "HubMotor_Cap", 0.6, 0.55, CFrame.identity, brand, nil, "Brand")
		Kit.ring(model, "TrimRing", CFrame.new(0.29, 0, 0), 0.95, 0.08, 0.03, 12, P.Steel, nil, "Trim")
		Kit.beam(model, "MotorCable", CFrame.identity, Vector3.new(-0.3, 0.1, 0), Vector3.new(-0.3, 1.2, -1.2), 0.07, P.Black, nil, nil, true)
	end
end

local function bikeBattery(model: Model, p: Params)
	local big = p.Kind == "750"
	local len = if big then 1.9 else 1.4
	local paint = Kit.VehicleColors.bike_ebike
	local brand = Kit.BrandColor(p.Brand)
	-- lies along local -Z (the socket CFrame points down the down tube)
	Kit.roundBox(model, "Pack", Vector3.new(len, if big then 0.5 else 0.45, 0.5), CFrame.new(0, 0.05, -len / 2 - 0.1) * Kit.AXIS_Z, if big then paint else P.Black, nil, if big then "Paint" else nil, 0.15)
	Kit.box(model, "BrandStrip", Vector3.new(0.52, 0.06, len * 0.5), CFrame.new(0, 0.29, -len / 2 - 0.1), brand, nil, "Brand")
	Kit.box(model, "TrimBand", Vector3.new(0.54, 0.4, 0.06), CFrame.new(0, 0.05, -0.18), P.Steel, nil, "Trim")
	-- charge LEDs (glow by condition later)
	for i = 0, 3 do
		Kit.box(model, "ChargeLed", Vector3.new(0.08, 0.06, 0.1), CFrame.new(0.2, 0.3, -0.3 - i * 0.15), Kit.NordlysAccent, M.Neon, "Light")
	end
end

local function bikeController(model: Model, p: Params)
	local brand = Kit.BrandColor(p.Brand)
	Kit.roundBox(model, "ControllerBox", Vector3.new(0.6, 0.35, 0.4), CFrame.new(0, 0, 0) * Kit.AXIS_Z, P.SteelDark, M.Metal, "Metal", 0.1)
	Kit.box(model, "BrandStrip", Vector3.new(0.42, 0.06, 0.62), CFrame.new(0, 0.18, 0), brand, nil, "Brand")
	Kit.box(model, "TrimBand", Vector3.new(0.44, 0.05, 0.05), CFrame.new(0, 0.18, 0.29), P.Steel, nil, "Trim")
	Kit.beam(model, "Wire", CFrame.identity, Vector3.new(0, -0.1, 0.3), Vector3.new(0, -0.5, 1.2), 0.06, P.Black, nil, nil, true)
	Kit.beam(model, "Wire", CFrame.identity, Vector3.new(0.1, 0, -0.3), Vector3.new(0, -0.3, -1.3), 0.06, P.Black, nil, nil, true)
	if p.Kind == "Tune" then
		-- handlebar display, offset from the controller socket to the bar centre
		local bar = (HT_TOP + Vector3.new(0, 0.3, -0.1)) - Vector3.new(0, 0.95, 1.05)
		Kit.box(model, "Display", Vector3.new(0.6, 0.4, 0.08), CFrame.new(bar + Vector3.new(0, 0.25, 0.15)) * CFrame.Angles(math.rad(-25), 0, 0), P.Black)
		local screen = Kit.box(model, "Display_Screen", Vector3.new(0.48, 0.3, 0.02), CFrame.new(bar + Vector3.new(0, 0.25, 0.2)) * CFrame.Angles(math.rad(-25), 0, 0), Kit.NordlysAccent, M.Neon, "Light")
		screen.Transparency = 0.15
	end
end

local function bikeBrakes(model: Model, p: Params)
	local brand = Kit.BrandColor(p.Brand)
	for _, hubZ in { 0, 4.6 } do -- socket is the front hub; the rear hub is 4.6 behind it
		if p.Kind == "Disc" then
			Kit.cylinder(model, "Rotor", 0.05, 1.05, CFrame.new(-0.32, 0, hubZ), P.Steel, M.Metal, "Metal")
			Kit.box(model, "Caliper", Vector3.new(0.2, 0.3, 0.4), CFrame.new(-0.35, 0.45, hubZ + 0.2), brand, nil, "Brand")
			Kit.box(model, "TrimBand", Vector3.new(0.22, 0.05, 0.42), CFrame.new(-0.35, 0.6, hubZ + 0.2), P.Steel, nil, "Trim")
		else
			-- rim brakes: calipers that grab the rim at the top of the wheel
			Kit.box(model, "RimCaliper", Vector3.new(0.75, 0.2, 0.15), CFrame.new(0, 1.05, hubZ + (if hubZ == 0 then 0.1 else -0.1)), P.SteelDark, M.Metal, "Metal")
			Kit.box(model, "BrakePad", Vector3.new(0.12, 0.2, 0.3), CFrame.new(0.28, 0.9, hubZ), brand, nil, "Brand")
			Kit.box(model, "TrimBand", Vector3.new(0.12, 0.2, 0.3), CFrame.new(-0.28, 0.9, hubZ), P.Steel, nil, "Trim")
		end
	end
end

----------------------------------------------------------------------------------------------
-- Catalogue: model params per item id
----------------------------------------------------------------------------------------------

type Entry = { Socket: string, Build: Builder, Params: Params, VehicleId: string, Brand: string? }

local function wrap(fn: (Model, Params) -> ()): Builder
	return function(model, params)
		fn(model, params)
	end
end

local Catalogue: { [string]: Entry } = {
	-- Hatchback (section 8.2)
	hatch_engine_i3 = { Socket = "Engine", VehicleId = "car_hatch", Build = inlineEngine, Params = { Cylinders = 3, W = 2.8, H = 1.8, D = 2.3 } },
	hatch_engine_i4_turbo = { Socket = "Engine", VehicleId = "car_hatch", Build = inlineEngine, Params = { Cylinders = 4, W = 2.9, H = 1.85, D = 2.6, Turbo = true } },
	hatch_gearbox_4spd = { Socket = "Gearbox", VehicleId = "car_hatch", Build = wrap(gearbox), Params = { L = 2.0, Scale = 1 } },
	hatch_gearbox_6spd = { Socket = "Gearbox", VehicleId = "car_hatch", Build = wrap(gearbox), Params = { L = 2.2, Scale = 1, Sport = true } },
	hatch_wheels_steel = { Socket = "Wheels", VehicleId = "car_hatch", Build = wheel, Params = { Style = "Steel" } },
	hatch_wheels_alloy = { Socket = "Wheels", VehicleId = "car_hatch", Build = wheel, Params = { Style = "Alloy5" } },
	hatch_susp_struts = { Socket = "Suspension", VehicleId = "car_hatch", Build = wrap(suspension), Params = { Kind = "Strut" } },
	hatch_susp_coilovers = { Socket = "Suspension", VehicleId = "car_hatch", Build = wrap(suspension), Params = { Kind = "Coilover" } },
	hatch_exhaust_single = { Socket = "Exhaust", VehicleId = "car_hatch", Build = exhaust, Params = { Kind = "Single" } },
	hatch_exhaust_twin = { Socket = "Exhaust", VehicleId = "car_hatch", Build = exhaust, Params = { Kind = "Twin" } },
	hatch_radiator_dented = { Socket = "Radiator", VehicleId = "car_hatch", Build = wrap(radiator), Params = { Kind = "Dented", W = 3.4, H = 1.8 } },
	hatch_radiator_race = { Socket = "Radiator", VehicleId = "car_hatch", Build = wrap(radiator), Params = { Kind = "Race", W = 3.5, H = 1.85 } },
	-- Pickup (section 8.3)
	pickup_engine_v6 = { Socket = "Engine", VehicleId = "car_pickup", Build = vEngine, Params = { Cylinders = 6, W = 3.2, H = 1.9, D = 2.8 } },
	pickup_engine_v8 = { Socket = "Engine", VehicleId = "car_pickup", Build = vEngine, Params = { Cylinders = 8, W = 3.4, H = 2.0, D = 3.2 } },
	pickup_gearbox_5spd = { Socket = "Gearbox", VehicleId = "car_pickup", Build = wrap(gearbox), Params = { L = 2.2, Scale = 1.15 } },
	pickup_gearbox_auto = { Socket = "Gearbox", VehicleId = "car_pickup", Build = wrap(gearbox), Params = { L = 2.4, Scale = 1.2, Auto = true } },
	pickup_wheels_steel = { Socket = "Wheels", VehicleId = "car_pickup", Build = wheel, Params = { Style = "SteelWork" } },
	pickup_wheels_offroad = { Socket = "Wheels", VehicleId = "car_pickup", Build = wheel, Params = { Style = "Offroad" } },
	pickup_susp_leaf = { Socket = "Suspension", VehicleId = "car_pickup", Build = wrap(suspension), Params = { Kind = "Leaf" } },
	pickup_susp_liftkit = { Socket = "Suspension", VehicleId = "car_pickup", Build = wrap(suspension), Params = { Kind = "LiftKit" } },
	pickup_exhaust_single = { Socket = "Exhaust", VehicleId = "car_pickup", Build = exhaust, Params = { Kind = "Tailpipe" } },
	pickup_exhaust_stack = { Socket = "Exhaust", VehicleId = "car_pickup", Build = exhaust, Params = { Kind = "SideStack" } },
	pickup_radiator_stock = { Socket = "Radiator", VehicleId = "car_pickup", Build = wrap(radiator), Params = { Kind = "Stock", W = 3.8, H = 2.1 } },
	pickup_radiator_hd = { Socket = "Radiator", VehicleId = "car_pickup", Build = wrap(radiator), Params = { Kind = "HD", W = 3.9, H = 2.2 } },
	pickup_towhitch = { Socket = "TowHitch", VehicleId = "car_pickup", Brand = "Ironhide", Build = wrap(towHitch), Params = {} },
	-- E-bike (section 8.1; first update after launch, not in Config/Items yet, brands are GUESSES)
	ebike_frame_city = { Socket = "Frame", VehicleId = "bike_ebike", Brand = "Bolt & Co", Build = wrap(bikeFrame), Params = { Kind = "City" } },
	ebike_frame_trail = { Socket = "Frame", VehicleId = "bike_ebike", Brand = "Kestrel", Build = wrap(bikeFrame), Params = { Kind = "Trail" } },
	ebike_wheels_26 = { Socket = "Wheelset", VehicleId = "bike_ebike", Brand = "Bolt & Co", Build = bikeWheels, Params = { Kind = "City" } },
	ebike_wheels_29 = { Socket = "Wheelset", VehicleId = "bike_ebike", Brand = "Kestrel", Build = bikeWheels, Params = { Kind = "Trail" } },
	ebike_motor_hub = { Socket = "Motor", VehicleId = "bike_ebike", Brand = "Bolt & Co", Build = wrap(bikeMotor), Params = { Kind = "Hub" } },
	ebike_motor_mid = { Socket = "Motor", VehicleId = "bike_ebike", Brand = "Vortex", Build = wrap(bikeMotor), Params = { Kind = "Mid" } },
	ebike_battery_400 = { Socket = "Battery", VehicleId = "bike_ebike", Brand = "Ironhide", Build = wrap(bikeBattery), Params = { Kind = "400" } },
	ebike_battery_750 = { Socket = "Battery", VehicleId = "bike_ebike", Brand = "Nordlys", Build = wrap(bikeBattery), Params = { Kind = "750" } },
	ebike_controller_basic = { Socket = "Controller", VehicleId = "bike_ebike", Brand = "Bolt & Co", Build = wrap(bikeController), Params = { Kind = "Basic" } },
	ebike_controller_tune = { Socket = "Controller", VehicleId = "bike_ebike", Brand = "Nordlys", Build = wrap(bikeController), Params = { Kind = "Tune" } },
	ebike_brakes_rim = { Socket = "Brakes", VehicleId = "bike_ebike", Brand = "Ironhide", Build = wrap(bikeBrakes), Params = { Kind = "Rim" } },
	ebike_brakes_disc = { Socket = "Brakes", VehicleId = "bike_ebike", Brand = "Vortex", Build = wrap(bikeBrakes), Params = { Kind = "Disc" } },
}

PartModels.Catalogue = Catalogue

-- Ids in a stable display order (gallery, tests)
PartModels.Ids = {}
for id in Catalogue do
	table.insert(PartModels.Ids, id)
end
table.sort(PartModels.Ids)

function PartModels.has(itemId: string): boolean
	return Catalogue[itemId] ~= nil
end

function PartModels.socketOf(itemId: string): string?
	local entry = Catalogue[itemId]
	return entry and entry.Socket
end

-- Builds the part model for `itemId`. `layoutId` is the vehicle model it is fitted to (wheel and
-- exhaust sizes follow it); defaults to the item's own vehicle. Pivot = mounting point.
function PartModels.build(itemId: string, rarity: number?, layoutId: string?): Model?
	local entry = Catalogue[itemId]
	if not entry then
		warn(`[PartModels] No model for item {itemId}`)
		return nil
	end
	local layout = VehicleLayouts[layoutId or entry.VehicleId] or VehicleLayouts[entry.VehicleId]
	local item = Items.ById[itemId]
	local params = table.clone(entry.Params)
	params.Brand = params.Brand or entry.Brand or (item and item.Brand)
	local model: Model
	local mesh: Model? = nil
	if MeshCache.has(itemId) then
		-- wheels scale to the fitted vehicle's wheel radius; everything else is used as modelled
		local scale = 1
		local native = MeshCache.largestMeshSize(itemId)
		if entry.Socket == "Wheels" and native and native.Y > 0 then
			scale = 2 * layout.WheelRadius / native.Y
		end
		mesh = MeshCache.build(itemId, "Mount", scale)
	end
	if mesh then
		model = mesh
		model.Name = `Part_{itemId}`
	else
		model = Kit.newModel(`Part_{itemId}`, "Mount")
		entry.Build(model, params, layout, rarity)
	end
	model:SetAttribute("ItemId", itemId)
	model:SetAttribute("Socket", entry.Socket)
	if rarity then
		Kit.applyRarity(model, rarity)
	end
	return model
end

return PartModels
