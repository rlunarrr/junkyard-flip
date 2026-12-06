--!strict
--[[
  GrayboxWorld
  Purpose:  Builds the prototype stage A world out of plain grey parts IF it isn't already in
            Workspace: one 300 x 300 scrapyard, 6 scrap piles, 2 hatchback wrecks, 8 garage plots
            and a spawn. Once you build these by hand in Studio (same names, tags and attributes),
            this module does nothing.
  Doc:      Investment (Prototype stage A), section 9 (Method step 1: block out first), section 2 (Naming)
  Uses:     CollectionService tags ScavengeSource, GaragePlot
  Used by:  Server bootstrap (before services start)
  Studio:   Workspace/Zones/Scrapyard/{ScrapPiles,Wrecks}, Workspace/Zones/Garages
]]

local CollectionService = game:GetService("CollectionService")
local Workspace = game:GetService("Workspace")

local GrayboxWorld = {}

local SCRAPYARD_CENTER = Vector3.new(-100, 0, 0)
local SCRAPYARD_SIZE = 300

local PILE_OFFSETS = {
	Vector3.new(40, 0, -30),
	Vector3.new(30, 0, 25),
	Vector3.new(-10, 0, -55),
	Vector3.new(-20, 0, 45),
	Vector3.new(-60, 0, -10),
	Vector3.new(-90, 0, 30),
}
local WRECK_OFFSETS = { Vector3.new(0, 0, 0), Vector3.new(-50, 0, -60) }
local PLOT_CENTERS = {
	Vector3.new(110, 0, -150),
	Vector3.new(110, 0, -50),
	Vector3.new(110, 0, 50),
	Vector3.new(110, 0, 150),
	Vector3.new(190, 0, -150),
	Vector3.new(190, 0, -50),
	Vector3.new(190, 0, 50),
	Vector3.new(190, 0, 150),
}
local PLOT_PAD_SIZE = 60 -- graybox pad; real plot sizes come from Config/Economy

local function folder(name: string, parent: Instance): Folder
	local existing = parent:FindFirstChild(name)
	if existing then
		return existing :: Folder
	end
	local f = Instance.new("Folder")
	f.Name = name
	f.Parent = parent
	return f
end

local function block(name: string, size: Vector3, position: Vector3, color: Color3, parent: Instance): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.Position = position
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

function GrayboxWorld.Build()
	local zones = folder("Zones", Workspace)
	if zones:FindFirstChild("Scrapyard") then
		return -- already built by hand in Studio
	end

	local scrapyard = folder("Scrapyard", zones)
	block(
		"Ground_Scrapyard",
		Vector3.new(SCRAPYARD_SIZE, 0.2, SCRAPYARD_SIZE),
		SCRAPYARD_CENTER + Vector3.new(0, 0.1, 0),
		Color3.fromRGB(196, 178, 140), -- dusty sand
		scrapyard
	)

	local piles = folder("ScrapPiles", scrapyard)
	for index, offset in PILE_OFFSETS do
		local pile = block(
			string.format("ScrapPile_Small_%02d", index),
			Vector3.new(7, 3, 7),
			SCRAPYARD_CENTER + offset + Vector3.new(0, 1.5, 0),
			Color3.fromRGB(170, 95, 55), -- rust orange
			piles
		)
		pile:SetAttribute("SourceType", "Pile")
		CollectionService:AddTag(pile, "ScavengeSource")
	end

	local wrecks = folder("Wrecks", scrapyard)
	for index, offset in WRECK_OFFSETS do
		local wreck = block(
			string.format("Wreck_Hatchback_%02d", index),
			Vector3.new(7, 4, 15),
			SCRAPYARD_CENTER + offset + Vector3.new(0, 2, 0),
			Color3.fromRGB(110, 120, 140), -- faded blue
			wrecks
		)
		wreck:SetAttribute("SourceType", "Wreck")
		wreck:SetAttribute("VehicleId", "car_hatch")
		CollectionService:AddTag(wreck, "ScavengeSource")
	end

	local garages = folder("Garages", zones)
	for index, center in PLOT_CENTERS do
		local pad = block(
			string.format("GaragePlot_%02d", index),
			Vector3.new(PLOT_PAD_SIZE, 0.4, PLOT_PAD_SIZE),
			center + Vector3.new(0, 0.2, 0),
			Color3.fromRGB(160, 160, 160), -- concrete
			garages
		)
		CollectionService:AddTag(pad, "GaragePlot")
	end

	if not Workspace:FindFirstChildWhichIsA("SpawnLocation", true) then
		local spawn = Instance.new("SpawnLocation")
		spawn.Name = "SpawnLocation_Main"
		spawn.Anchored = true
		spawn.Size = Vector3.new(12, 1, 12)
		spawn.Position = Vector3.new(65, 0.5, 0)
		spawn.Color = Color3.fromRGB(90, 200, 90)
		spawn.Neutral = true
		spawn.Parent = zones
	end
end

return GrayboxWorld
