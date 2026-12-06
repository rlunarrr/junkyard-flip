"""Build assets and export each as one FBX (one mesh per colour/material/role).

    blender --background --factory-startup --python tools/blender/export.py -- <asset|group:g|all> ...

Writes assets/meshes/<asset>.fbx and assets/meshes/<asset>.json (per mesh: role, colour,
material, transparency, centre, size, triangles; plus the pivot and extras).
"""

import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy  # noqa: E402
import kit  # noqa: E402
import registry  # noqa: E402

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
MESH_DIR = os.path.join(REPO, "assets", "meshes")


def args():
    return sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []


def build(name):
    kit.reset_scene()
    A = registry.ASSETS[name]()
    objs = A.build_objects()
    return A, objs


def describe(A, objs):
    meshes, total = {}, 0
    for o in objs:
        t = kit.tri_count(o)
        total += t
        mn, mx = kit.bounds_roblox(o)
        meshes[o.name] = {
            "role": o["role"],
            "color": list(o["rgb"]),
            "material": o["roblox_material"],
            "transparency": round(float(o["transparency"]), 3),
            "center": [round((mn[i] + mx[i]) / 2, 3) for i in range(3)],
            "size": [round(mx[i] - mn[i], 3) for i in range(3)],
            "triangles": t,
        }
    return {"asset": A.name, "pivot": A.pivot, "triangles": total, "meshes": meshes, "extra": A.extra}


def export(name):
    A, objs = build(name)
    info = describe(A, objs)
    os.makedirs(MESH_DIR, exist_ok=True)
    path = os.path.join(MESH_DIR, f"{name}.fbx")
    bpy.ops.export_scene.fbx(
        filepath=path, use_selection=False, object_types={"MESH"},
        use_mesh_modifiers=True, mesh_smooth_type="OFF", use_triangles=True,
        axis_forward="-Z", axis_up="Y", bake_space_transform=True,
        apply_unit_scale=True, apply_scale_options="FBX_SCALE_NONE", global_scale=1.0,
        add_leaf_bones=False, bake_anim=False, path_mode="STRIP", embed_textures=False,
    )
    info["fbx"] = f"assets/meshes/{name}.fbx"
    with open(os.path.join(MESH_DIR, f"{name}.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(info, f, indent=2)
        f.write("\n")
    print(f"TRIS {name} {info['triangles']} meshes={len(info['meshes'])}")
    return info


if __name__ == "__main__":
    for n in registry.resolve(args()):
        export(n)
