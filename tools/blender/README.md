# Blender mesh pipeline

Scripted, reproducible meshes for Junkyard Flip. Every asset is built from code
(no hand-edited .blend files), exported to `assets/meshes/`, previewed to
`assets/previews/` and uploaded to Roblox with Open Cloud.

## Conventions

- 1 Blender unit = 1 Roblox stud.
- Build scripts write coordinates in **Roblox / chassis space**: +X right,
  +Y up, forward **-Z**. `common.rb()` converts to Blender (Z-up); the FBX
  export (`axis_forward=-Z`, `axis_up=Y`, baked space transform) turns it back,
  so the numbers in the scripts are the numbers you get in Roblox.
- Chunky toy look: Bevel modifier (0.04-0.07 stud, angle-limited, 1 segment) +
  Weighted Normal; no textures. Palette lives in `common.PALETTE`.
- A Roblox MeshPart has one colour, so assets are split into one mesh per
  colour where it matters (wheel: Tire/Rim/Hubcap; engine: Block/ValveCover/
  Intake/AirFilter). Mixed-colour meshes (e.g. `Lights`, the bumpers in
  `Body`) also carry per-corner vertex colours (`Col`).
- Each export writes `assets/meshes/<asset>.json`: per mesh triangle count,
  pivot, bounds and size in studs. If Roblox's importer rescales the FBX, set
  `MeshPart.Size` from that `size` and place it by `pivot`.

## Assets

| asset       | script               | meshes                                   | pivot |
|-------------|----------------------|------------------------------------------|-------|
| `hatchback` | `build_hatchback.py` | Body, Hood, Door_L, Door_R, Glass, Lights | Body at chassis origin; Hood at hinge (0, 2.3, -2.9); doors at front hinge (+-3.5, 1.0, -2.9) |
| `wheel`     | `build_wheel.py`     | Tire, Rim, Hubcap                        | hub centre, outer face +X |
| `engine_i3` | `build_engine_i3.py` | Engine_Block, Engine_ValveCover, Engine_Intake, Engine_AirFilter | bottom centre |

## Running (PowerShell, from the repo root)

```powershell
$blender = "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe"
```

Build one asset and print triangle counts (optionally save a .blend to inspect):

```powershell
& $blender --background --factory-startup --python tools/blender/build_hatchback.py
```

```powershell
& $blender --background --factory-startup --python tools/blender/build_hatchback.py -- "$env:TEMP\hatchback.blend"
```

Export FBX + manifest (all assets, or name some after `--`):

```powershell
& $blender --background --factory-startup --python tools/blender/export.py -- hatchback wheel engine_i3
```

Render 3/4 front and rear previews (1024x768, Workbench):

```powershell
& $blender --background --factory-startup --python tools/blender/render_preview.py -- hatchback
```

Upload one FBX as a Roblox Model (needs `ROBLOX_API_KEY` in your user env,
with the Assets API Read + Write permission; plain Python 3, no packages):

```powershell
python tools/blender/upload.py assets/meshes/wheel.fbx
```

The asset id is recorded in `assets/mesh_assets.json`.

## Adding an asset

1. Copy a `build_*.py`, build with `MeshBuilder` (`box`, `prism`, `beam`,
   `lathe`, `cylinder`), return the objects from `build()`.
2. Register it in `ASSETS` in `export.py`.
3. Export, render, check the triangle budget in the printed report.
