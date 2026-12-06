"""Build -> bake textures -> export FBX + json -> render previews, for one asset.

    blender --background --factory-startup --python tools/blender/pipeline.py -- [--no-bake] [--no-render] <asset|group:g|all> ...
"""

import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy  # noqa: E402
from mathutils import Vector  # noqa: E402

import bake  # noqa: E402
import kit  # noqa: E402
import parts  # noqa: E402
import pieces  # noqa: E402
import registry  # noqa: E402

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
MESH_DIR = os.path.join(REPO, "assets", "meshes")
TEX_DIR = os.path.join(REPO, "assets", "textures")
PREVIEW_DIR = os.path.join(REPO, "assets", "previews")
VIEWS = [("front", (1.0, 0.6, -1.0)), ("rear", (-1.0, 0.6, 1.0))]


def describe(A, objs, tex_paths):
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
            "surfaceAppearance": bool(o.get("surfaceAppearance", False)),
            "triangles": t,
        }
    rel = {m: os.path.relpath(p, REPO).replace("\\", "/") for m, p in tex_paths.items()}
    return {"asset": A.name, "pivot": A.pivot, "triangles": total, "textures": rel,
            "meshes": meshes, "extra": A.extra}


def export_fbx(name, embed):
    path = os.path.join(MESH_DIR, f"{name}.fbx")
    bpy.ops.export_scene.fbx(
        filepath=path, use_selection=False, object_types={"MESH"},
        use_mesh_modifiers=True, mesh_smooth_type="OFF", use_triangles=True,
        axis_forward="-Z", axis_up="Y", bake_space_transform=True,
        apply_unit_scale=True, apply_scale_options="FBX_SCALE_NONE", global_scale=1.0,
        add_leaf_bones=False, bake_anim=False,
        path_mode="COPY" if embed else "STRIP", embed_textures=embed,
    )
    return path


def render(name, objs):
    scene = bpy.context.scene
    eng = bake._find_eevee()
    scene.render.engine = eng
    scene.render.resolution_x, scene.render.resolution_y = 1024, 768
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "Standard"
    scene.world = scene.world or bpy.data.worlds.new("World")
    scene.world.use_nodes = True
    bg = scene.world.node_tree.nodes.get("Background")
    bg.inputs["Color"].default_value = (0.55, 0.6, 0.68, 1)
    bg.inputs["Strength"].default_value = 1.6
    pts = []
    dg = bpy.context.evaluated_depsgraph_get()
    for o in objs:
        ev = o.evaluated_get(dg)
        me = ev.to_mesh()
        pts += [o.matrix_world @ v.co for v in me.vertices]
        ev.to_mesh_clear()
    mn = Vector([min(p[i] for p in pts) for i in range(3)])
    mx = Vector([max(p[i] for p in pts) for i in range(3)])
    centre, radius = (mn + mx) / 2, (mx - mn).length / 2
    bpy.ops.mesh.primitive_plane_add(size=radius * 12, location=(centre.x, centre.y, mn.z - 0.01))
    ground = bpy.context.active_object
    gm = bpy.data.materials.new("ground")
    gm.use_nodes = True
    gb = gm.node_tree.nodes.get("Principled BSDF")
    gb.inputs["Base Color"].default_value = (0.25, 0.23, 0.21, 1)
    gb.inputs["Roughness"].default_value = 0.9
    ground.data.materials.append(gm)
    sun = bpy.data.lights.new("sun", "SUN")
    sun.energy = 3.5
    sun.angle = math.radians(8)
    so = bpy.data.objects.new("sun", sun)
    so.rotation_euler = (math.radians(50), math.radians(10), math.radians(35))
    scene.collection.objects.link(so)
    fill = bpy.data.lights.new("fill", "SUN")
    fill.energy = 1.2
    fo = bpy.data.objects.new("fill", fill)
    fo.rotation_euler = (math.radians(60), math.radians(-15), math.radians(215))
    scene.collection.objects.link(fo)
    cam_data = bpy.data.cameras.new("cam")
    cam_data.lens = 50
    cam = bpy.data.objects.new("cam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    fov = 2 * math.atan(cam_data.sensor_width / (2 * cam_data.lens)) * 0.75
    dist = radius / math.sin(fov / 2) * 1.02
    os.makedirs(PREVIEW_DIR, exist_ok=True)
    for view, d in VIEWS:
        dv = kit.rb(d).normalized()
        cam.location = centre + dv * dist
        cam.rotation_euler = (centre - cam.location).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = os.path.join(PREVIEW_DIR, f"{name}_{view}.png")
        bpy.ops.render.render(write_still=True)


def tex_size(name):
    if name in parts.CATALOGUE:
        return 512
    if name in pieces.SIZES:
        return 1024 if max(pieces.SIZES[name]) >= 8 else 512
    return 1024


def process(name, do_bake=True, do_render=True):
    kit.reset_scene()
    A = registry.ASSETS[name]()
    objs = A.build_objects()
    paths, images = {}, {}
    if do_bake:
        paths, _ = bake.bake_asset(name, objs, tex_size(name), TEX_DIR)
        images = bake.load_images(paths) if paths else {}
    bake.apply_final_materials(objs, images, tint_preview=False)
    os.makedirs(MESH_DIR, exist_ok=True)
    export_fbx(name, embed=bool(images))
    info = describe(A, objs, paths)
    info["fbx"] = f"assets/meshes/{name}.fbx"
    with open(os.path.join(MESH_DIR, f"{name}.json"), "w", encoding="utf-8", newline="\n") as f:
        json.dump(info, f, indent=2)
        f.write("\n")
    if name in pieces.SIZES:
        lo = [min(m["center"][i] - m["size"][i] / 2 for m in info["meshes"].values()) for i in range(3)]
        hi = [max(m["center"][i] + m["size"][i] / 2 for m in info["meshes"].values()) for i in range(3)]
        W, H, D = pieces.SIZES[name]
        want_lo, want_hi = [-W / 2, 0, -D / 2], [W / 2, H, D / 2]
        off = max(max(abs(lo[i] - want_lo[i]), abs(hi[i] - want_hi[i])) for i in range(3))
        if off > 0.02:
            print(f"WARN {name} bounds {[round(v, 3) for v in lo]}..{[round(v, 3) for v in hi]} vs size {W}x{H}x{D}")
    print(f"TRIS {name} {info['triangles']} meshes={len(info['meshes'])} textured={sum(m['surfaceAppearance'] for m in info['meshes'].values())}")
    if do_render:
        bake.apply_final_materials(objs, images, tint_preview=True)
        render(name, objs)
        print(f"RENDERED {name}")


if __name__ == "__main__":
    a = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    flags = {x for x in a if x.startswith("--")}
    names = registry.resolve([x for x in a if not x.startswith("--")])
    for n in names:
        process(n, "--no-bake" not in flags, "--no-render" not in flags)
