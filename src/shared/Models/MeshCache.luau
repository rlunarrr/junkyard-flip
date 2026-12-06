--!strict
--[[
  Models/MeshCache
  Purpose:  Builds a model from the Blender meshes when they are loaded, so every builder can
            prefer the detailed mesh and fall back to its part-built version.
            Meshes are uploaded from tools/blender (see tools/blender/README.md); the manifest
            (assets/mesh_manifest.json, synced to ReplicatedStorage.MeshManifest) says where each
            MeshPart goes, its role, colour and material. MeshLibraryService (server) loads the
            assets with InsertService into ReplicatedStorage.MeshCache.
  Doc:      Development guideline, section 1 (Modelling rules), section 14 (reuse meshes)
  Uses:     Models/Kit, ReplicatedStorage.MeshManifest, ReplicatedStorage.MeshCache (runtime)
  Used by:  Models/PartModels, Models/VehicleModels, Models/PropModels, Server/Services/MeshLibraryService
  Notes:    Set Config/Game.USE_MESHES = false to force the part-built versions everywhere.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Kit = require(script.Parent.Kit)
local GameConfig = require(ReplicatedStorage.Shared.Config.Game) :: any

export type MeshInfo = {
	role: string?,
	color: { number }?,
	material: string?,
	transparency: number?,
	surfaceAppearance: boolean?,
	center: { number },
	size: { number },
}
export type AssetInfo = {
	assetId: string?,
	pivot: string?,
	textures: { [string]: string }?, -- ColorMap/NormalMap/RoughnessMap/MetalnessMap image ids
	meshes: { [string]: MeshInfo },
}

local MeshCache = {}

local manifest: { [string]: AssetInfo } = {}
do
	local module = ReplicatedStorage:FindFirstChild("MeshManifest")
	if module and module:IsA("ModuleScript") then
		local ok, result = pcall(require, module)
		if ok and typeof(result) == "table" then
			manifest = result :: any
		else
			warn("[MeshCache] MeshManifest could not be read; using part-built models")
		end
	end
end

MeshCache.Manifest = manifest
MeshCache.CACHE_FOLDER = "MeshCache"
MeshCache.TEXTURE_TEMPLATE = "TextureTemplate"

local function cacheFolder(): Instance?
	return ReplicatedStorage:FindFirstChild(MeshCache.CACHE_FOLDER)
end

local function vec(list: { number }?, default: Vector3): Vector3
	if not list or #list < 3 then
		return default
	end
	return Vector3.new(list[1], list[2], list[3])
end

local function enumMaterial(name: string?): Enum.Material
	if name then
		local ok, value = pcall(function()
			return (Enum.Material :: any)[name]
		end)
		if ok and value then
			return value
		end
	end
	return Enum.Material.SmoothPlastic
end

-- True when meshes are switched on and this asset has been loaded.
function MeshCache.has(name: string): boolean
	if GameConfig.USE_MESHES == false then
		return false
	end
	local folder = cacheFolder()
	return folder ~= nil and folder:FindFirstChild(name) ~= nil and manifest[name] ~= nil
end

-- The asset's native size along an axis of its largest mesh (used to scale wheels to a layout).
function MeshCache.largestMeshSize(name: string): Vector3?
	local info = manifest[name]
	if not info then
		return nil
	end
	local best: Vector3? = nil
	for _, mesh in info.meshes do
		local size = vec(mesh.size, Vector3.zero)
		if not best or size.Magnitude > best.Magnitude then
			best = size
		end
	end
	return best
end

-- Bounding box (min, max) of all meshes of an asset, relative to its pivot.
function MeshCache.bounds(name: string): (Vector3?, Vector3?)
	local info = manifest[name]
	if not info then
		return nil, nil
	end
	local lo, hi = Vector3.one * math.huge, -Vector3.one * math.huge
	for _, mesh in info.meshes do
		local c, s = vec(mesh.center, Vector3.zero), vec(mesh.size, Vector3.zero) / 2
		lo = lo:Min(c - s)
		hi = hi:Max(c + s)
	end
	return lo, hi
end

-- Clones the loaded meshes into a new model around the origin (pivot = the asset pivot).
-- `scale` scales sizes and positions: a number (wheels on bigger trucks) or a Vector3 per axis
-- (build pieces stretched to a different def.Size). Meshes are axis-aligned, so per-axis works.
function MeshCache.build(name: string, rootName: string?, scale: (number | Vector3)?): Model?
	if not MeshCache.has(name) then
		return nil
	end
	local folder = cacheFolder() :: Instance
	local source = folder:FindFirstChild(name) :: Instance
	local info = manifest[name]
	local k: Vector3 = if typeof(scale) == "Vector3" then scale elseif typeof(scale) == "number" then Vector3.one * scale else Vector3.one
	local model, _root = Kit.newModel(name, rootName or "Mount")
	local placed = 0
	for meshName, mesh in info.meshes do
		local template = source:FindFirstChild(meshName, true)
		if template and template:IsA("BasePart") then
			local part = template:Clone()
			part.Name = meshName
			part.Anchored = true
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
			part.Size = vec(mesh.size, part.Size) * k
			part.CFrame = CFrame.new(vec(mesh.center, Vector3.zero) * k)
			if mesh.color then
				part.Color = Color3.fromRGB(mesh.color[1], mesh.color[2], mesh.color[3])
			end
			part.Material = enumMaterial(mesh.material)
			part.Transparency = mesh.transparency or 0
			if mesh.role and mesh.role ~= "Plain" then
				part:SetAttribute("Role", mesh.role)
			end
			if mesh.role == "Light" or mesh.role == "Glass" then
				part.CastShadow = false
			end
			for _, child in part:GetChildren() do
				if not child:IsA("SurfaceAppearance") then
					child:Destroy()
				end
			end
			if mesh.surfaceAppearance and not part:FindFirstChildWhichIsA("SurfaceAppearance") then
				-- textures embedded in the upload didn't come through: use the one MeshLibraryService
				-- built from the asset's image ids (AssetService:CreateSurfaceAppearanceAsync)
				local template = source:FindFirstChild(MeshCache.TEXTURE_TEMPLATE)
				if template then
					template:Clone().Parent = part
				end
			end
			if mesh.color then
				Kit.setColor(part, part.Color) -- tint the SurfaceAppearance with the mesh colour
			end
			part.Parent = model
			placed += 1
		end
	end
	if placed == 0 then
		model:Destroy()
		return nil
	end
	model:SetAttribute("FromMesh", true)
	return model
end

return MeshCache
