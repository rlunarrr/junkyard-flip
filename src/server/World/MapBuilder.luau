--!strict
--[[
  MapBuilder
  Purpose:  Builds the version 1 open map when the server starts: zone parts (ZoneBuilder), road
            lines and signs (RoadDressing), then the terrain (TerrainBuilder). The terrain near
            the spawn is written before this returns; the rest fills in over the next seconds.
            Rojo can't sync Terrain, so terrain lives in code. To skip the wait in live servers,
            bake it once in Studio (edit mode) from the command bar:
              require(game.ServerScriptService.Server.World.MapBuilder).BakeTerrain()
            then save/publish. A baked terrain carries attribute MapVersion; when Config/Map.VERSION
            changes, the server regenerates it (and you bake again).
  Doc:      Development guideline, section 5.5 (Open world map), 14 (instance streaming)
  Uses:     World/ZoneBuilder, World/RoadDressing, World/TerrainBuilder, Config/Map
  Used by:  Server bootstrap (before services start), Studio command bar (BakeTerrain)
  Studio:   Workspace/Zones/*, Workspace.Terrain
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local MapConfig = require(ReplicatedStorage.Shared.Config.Map)
local RoadDressing = require(script.Parent.RoadDressing)
local TerrainBuilder = require(script.Parent.TerrainBuilder)
local ZoneBuilder = require(script.Parent.ZoneBuilder)

local MapBuilder = {}

local SYNC_RADIUS = 700 -- studs around the spawn written before the server starts its services

local function removeTemplateBaseplate()
	-- The default place's 512 x 512 Baseplate would cover the town; the terrain replaces it.
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if baseplate and baseplate:IsA("BasePart") then
		baseplate:Destroy()
	end
end

local function terrainIsCurrent(): boolean
	return Workspace.Terrain:GetAttribute("MapVersion") == MapConfig.VERSION
end

function MapBuilder.Build()
	local started = os.clock()
	removeTemplateBaseplate()
	ZoneBuilder.Build()
	RoadDressing.Build()
	print(`[Map] Zones, roads and signs built in {string.format("%.2f", os.clock() - started)} s`)

	if terrainIsCurrent() then
		print(`[Map] Using the baked terrain (MapVersion {MapConfig.VERSION})`)
	elseif MapConfig.GENERATE_TERRAIN_AT_RUNTIME then
		local oldVersion = Workspace.Terrain:GetAttribute("MapVersion")
		if oldVersion ~= nil then
			warn(`[Map] Baked terrain is MapVersion {oldVersion}, config is {MapConfig.VERSION}: regenerating. Bake again before publishing.`)
			Workspace.Terrain:Clear()
		end
		TerrainBuilder.Generate({ SyncRadius = SYNC_RADIUS, Yield = true })
	else
		warn("[Map] No current terrain and GENERATE_TERRAIN_AT_RUNTIME is off: the map has no ground")
	end
end

-- Studio, edit mode, command bar. Clears and writes the whole terrain (Studio freezes for a few
-- seconds), then you save the place. Only the terrain: the parts are still built at Play.
function MapBuilder.BakeTerrain()
	removeTemplateBaseplate()
	Workspace.Terrain:Clear()
	TerrainBuilder.Generate({ Yield = false })
	print("[Map] Terrain baked. Save the place (and publish) to keep it.")
end

return MapBuilder
