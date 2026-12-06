# Blender mesh pipeline

Scripted, reproducible meshes for Junkyard Flip. Every asset is built from code, gets a
baked PBR texture set, is exported to `assets/meshes/`, previewed to `assets/previews/`,
uploaded to Roblox with Open Cloud and listed in `assets/mesh_manifest.json`
(synced into the game as `ReplicatedStorage.MeshManifest`).

## Files

| file | what it does |
|------|--------------|
| `kit.py` | Python mirror of `src/shared/Models/Kit.luau`: Roblox-space CFrames (`CF`, `Angles`, `lookAt`, `AXIS_*`) and primitives (`box`, `span`, `wedge`, `cylinder`, `ball`, `beam`, `roundBox`, `ring`, `coil`, `lathe`, `prism`, `prism_xz`, `pillow`). Every call names its mesh; one mesh = one colour + Roblox material + role. Rounded 3-segment bevels, weighted normals. |
| `layouts.py` | Copies of `VehicleLayouts.luau` / `CarBody.luau` numbers (keep in sync by hand). |
| `bodies.py` | Car bodies (port of `CarBody.luau`): round wheel-arch cut-outs with flared lips, wrap-around bumpers, domed hood/roof; tow-truck gear; car wrecks. |
| `parts.py` | Part models (port of `PartModels.luau`) and the catalogue of item ids. |
| `scrapyard.py`, `garage.py` | Scrap piles, bus and bike wrecks; garage pieces (build-mode Root box contract). |
| `registry.py` | Every asset name (= game model id) and its group (`base`, `a`..`e`). |
| `bake.py` | Procedural PBR surfaces and baking of one atlas per asset. |
| `pipeline.py` | build -> bake -> export FBX + json -> Eevee previews. |
| `upload.py` | Uploads texture PNGs (Image) and the FBX (Model) via Open Cloud, then rewrites the manifest. |
| `manifest.py` | Writes `assets/mesh_manifest.json` from `assets/meshes/*.json` + `assets/mesh_assets.json`. |

## Conventions

- 1 Blender unit = 1 stud. Code is written in Roblox space (+X right, +Y up, forward -Z);
  the FBX export converts back, so numbers in the scripts are the numbers in Roblox.
- Each mesh's origin is its bounding-box centre and its transforms are baked, so every
  MeshPart only needs a position (`center` in the manifest, relative to the asset pivot).
- Roles: Paint, Metal, Trim, Brand, Rubber, Glass, Light, Plain (see `Kit.luau`).
- Budgets: vehicle body <= 10,000 triangles, parts and wheels <= 1,500, props <= 1,500.

## Textures

One atlas per asset: `ColorMap` (sRGB), `NormalMap` (OpenGL tangent space),
`RoughnessMap`, `MetalnessMap`; 1024 px for bodies/props, 512 px for parts, saved to
`assets/textures/<asset>_<Map>.png`. ColorMaps are near-neutral (white with grime, chips
and wear) so `SurfaceAppearance.Color` = the mesh colour supplies the hue and paint jobs /
rarity tints keep working. Trim, Light and Glass meshes are untextured.

In game: build one SurfaceAppearance per asset with
`AssetService:CreateSurfaceAppearanceAsync` from the four image ids in the manifest, clone it
into every MeshPart whose entry has `"surfaceAppearance": true`, set `.Color` to its `color`.
The FBX also embeds the textures, but Open Cloud does not document whether they survive.

## Running (PowerShell, repo root)

```powershell
$blender = "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe"
```

Build, bake, export and render (asset names, `group:base|a|b|c|d|e`, or `all`):

```powershell
& $blender --background --factory-startup --python tools/blender/pipeline.py -- car_hatch group:a
```

Faster iterations: add `--no-bake` (flat colours) and/or `--no-render`.

Upload (needs `ROBLOX_API_KEY` in your user environment with the Assets API Read + Write
permission; plain Python 3):

```powershell
python tools/blender/upload.py assets/meshes/car_hatch.fbx assets/meshes/hatch_wheels_steel.fbx
```

Rewrite the manifest only:

```powershell
python tools/blender/manifest.py
```
