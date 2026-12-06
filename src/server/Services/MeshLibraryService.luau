--!strict
--[[
  MeshLibraryService
  Purpose:  Loads the Blender meshes listed in ReplicatedStorage.MeshManifest (assetId per model)
            with InsertService into ReplicatedStorage.MeshCache, so Models/* builders can use the
            detailed meshes. Anything not loaded falls back to the part-built model.
  Doc:      Development guideline, section 1 (Modelling rules), section 14 (reuse meshes)
  Uses:     Models/MeshCache, Config/Game (USE_MESHES)
  Used by:  GarageService and WorldDressing (rebuild views when meshes arrive)
  Studio:   ReplicatedStorage/MeshCache/<assetName> (runtime)
  Notes:    InsertService:LoadAsset only loads assets owned by the experience's owner (or Roblox),
            so publish the place under the same account that uploaded the meshes
            (tools/blender/upload.py, creator 2330033756). In an unpublished place, loads fail
            and everything stays part-built; the output window says so once.
]]

local AssetService = game:GetService("AssetService")
local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MeshCache = require(ReplicatedStorage.Shared.Models.MeshCache)
local GameConfig = require(ReplicatedStorage.Shared.Config.Game) :: any

local MeshLibraryService = {}

local listeners: { (assetName: string) -> () } = {}
local loadedCount = 0

function MeshLibraryService.OnLoaded(callback: (assetName: string) -> ())
	table.insert(listeners, callback)
end

function MeshLibraryService.LoadedCount(): number
	return loadedCount
end

-- One SurfaceAppearance per asset from its uploaded texture images (scripts can't set texture ids,
-- but CreateSurfaceAppearanceAsync can build one). MeshCache clones it onto textured meshes.
local function buildTextureTemplate(container: Instance, textures: { [string]: string }?)
	if not textures then
		return
	end
	local maps = {}
	for mapName, id in textures do
		local number = tonumber(id)
		if number and number > 0 then
			maps[mapName] = Content.fromAssetId(number)
		end
	end
	if next(maps) == nil then
		return
	end
	local ok, result = pcall(function()
		return (AssetService :: any):CreateSurfaceAppearanceAsync(maps)
	end)
	if ok and result then
		result.Name = MeshCache.TEXTURE_TEMPLATE
		result.Parent = container
	else
		warn(`[MeshLibrary] Could not build textures for {container.Name}: {result}`)
	end
end

local function load(folder: Folder, assetName: string, assetId: number)
	local ok, result = pcall(function()
		return InsertService:LoadAsset(assetId)
	end)
	if not ok or not result then
		warn(`[MeshLibrary] Could not load {assetName} ({assetId}): {result}`)
		return
	end
	local container = result :: Instance
	container.Name = assetName
	-- keep only the mesh parts; scripts or other junk never come along
	for _, descendant in container:GetDescendants() do
		if descendant:IsA("LuaSourceContainer") then
			descendant:Destroy()
		elseif descendant:IsA("BasePart") then
			descendant.Anchored = true
		end
	end
	buildTextureTemplate(container, MeshCache.Manifest[assetName] and MeshCache.Manifest[assetName].textures)
	container.Parent = folder
	loadedCount += 1
	for _, callback in listeners do
		task.spawn(callback, assetName)
	end
end

function MeshLibraryService.Init()
	local folder = ReplicatedStorage:FindFirstChild(MeshCache.CACHE_FOLDER)
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = MeshCache.CACHE_FOLDER
		folder.Parent = ReplicatedStorage
	end
end

function MeshLibraryService.Start()
	if GameConfig.USE_MESHES == false then
		return
	end
	local folder = ReplicatedStorage:FindFirstChild(MeshCache.CACHE_FOLDER) :: Folder
	for assetName, info in MeshCache.Manifest do
		local id = tonumber(info.assetId)
		if id and id > 0 then
			task.spawn(load, folder, assetName, id)
		end
	end
end

return MeshLibraryService
