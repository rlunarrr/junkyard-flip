"""Render 3/4 front and 3/4 rear previews (1024x768, Workbench).

    blender --background --factory-startup --python tools/blender/render_preview.py -- <asset|group:g|all> ...

Writes assets/previews/<asset>_front.png and <asset>_rear.png.
"""

import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy  # noqa: E402
from mathutils import Vector  # noqa: E402
import kit  # noqa: E402
import registry  # noqa: E402
from export import REPO, args, build  # noqa: E402

PREVIEW_DIR = os.path.join(REPO, "assets", "previews")
VIEWS = [("front", (1.0, 0.6, -1.0)), ("rear", (-1.0, 0.6, 1.0))]


def setup(scene):
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.resolution_x, scene.render.resolution_y = 1024, 768
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    sh = scene.display.shading
    sh.light = "STUDIO"
    sh.color_type = "MATERIAL"
    sh.show_cavity = True
    sh.cavity_type = "WORLD"
    sh.show_object_outline = True
    sh.show_specular_highlight = True
    scene.world = scene.world or bpy.data.worlds.new("World")
    scene.world.color = (0.62, 0.64, 0.68)
    scene.display.render_aa = "8"


def render(name):
    _, objs = build(name)
    scene = bpy.context.scene
    setup(scene)
    dg = bpy.context.evaluated_depsgraph_get()
    pts = []
    for o in objs:
        ev = o.evaluated_get(dg)
        me = ev.to_mesh()
        pts += [o.matrix_world @ v.co for v in me.vertices]
        ev.to_mesh_clear()
    mn = Vector([min(p[i] for p in pts) for i in range(3)])
    mx = Vector([max(p[i] for p in pts) for i in range(3)])
    centre, radius = (mn + mx) / 2, (mx - mn).length / 2
    bpy.ops.mesh.primitive_plane_add(size=radius * 10, location=(centre.x, centre.y, mn.z - 0.01))
    gm = bpy.data.materials.new("ground")
    gm.diffuse_color = (0.42, 0.40, 0.37, 1)
    bpy.context.active_object.data.materials.append(gm)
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
    print(f"RENDERED {name}")


if __name__ == "__main__":
    for n in registry.resolve(args()):
        render(n)
