"""Build an asset and export it as one FBX with named meshes.

    blender --background --factory-startup --python tools/blender/export.py -- <asset> [<asset> ...]

Writes assets/meshes/<asset>.fbx and assets/meshes/<asset>.json (per-mesh
triangle count, pivot, bounds and size in Roblox studs).
"""

import importlib
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy  # noqa: E402
import common  # noqa: E402

ASSETS = {"hatchback": "build_hatchback", "wheel": "build_wheel", "engine_i3": "build_engine_i3"}


def export(asset):
    mod = importlib.import_module(ASSETS[asset])
    objs = mod.build()
    manifest = common.report(asset, objs)
    os.makedirs(common.MESH_DIR, exist_ok=True)
    path = os.path.join(common.MESH_DIR, f"{asset}.fbx")
    bpy.ops.export_scene.fbx(
        filepath=path,
        use_selection=False,
        object_types={"MESH"},
        use_mesh_modifiers=True,          # apply bevel + weighted normals
        mesh_smooth_type="OFF",           # export custom (weighted) normals as-is
        use_triangles=True,
        colors_type="SRGB",
        axis_forward="-Z",
        axis_up="Y",
        bake_space_transform=True,        # vertices land in Y-up / -Z-forward space
        apply_unit_scale=True,
        apply_scale_options="FBX_SCALE_NONE",
        global_scale=1.0,
        add_leaf_bones=False,
        bake_anim=False,
        path_mode="STRIP",
        embed_textures=False,
    )
    manifest["fbx"] = f"assets/meshes/{asset}.fbx"
    common.write_manifest(asset, manifest)
    print(f"EXPORTED {path}")


if __name__ == "__main__":
    targets = common.script_args() or list(ASSETS)
    for a in targets:
        export(a)
