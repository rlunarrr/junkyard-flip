"""Render 3/4 front and 3/4 rear previews (1024x768, Workbench).

    blender --background --factory-startup --python tools/blender/render_preview.py -- <asset> [<asset> ...]

Writes assets/previews/<asset>_front.png and <asset>_rear.png.
"""

import importlib
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import bpy  # noqa: E402
from mathutils import Vector  # noqa: E402
import common  # noqa: E402
from export import ASSETS  # noqa: E402

# (name, direction in Roblox space): front of the car is -Z
VIEWS = [("front", (1.0, 0.55, -1.0)), ("rear", (-1.0, 0.55, 1.0))]


def setup_render(scene):
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.resolution_x, scene.render.resolution_y = 1024, 768
    scene.render.resolution_percentage = 100
    scene.render.film_transparent = False
    scene.render.image_settings.file_format = "PNG"
    sh = scene.display.shading
    sh.light = "STUDIO"
    sh.color_type = "MATERIAL"
    sh.show_cavity = True
    sh.cavity_type = "WORLD"
    sh.show_object_outline = True
    sh.show_specular_highlight = True
    world = bpy.data.worlds.new("World") if not scene.world else scene.world
    scene.world = world
    world.color = (0.62, 0.64, 0.68)
    scene.display.render_aa = "8"


def bounds(objs):
    dg = bpy.context.evaluated_depsgraph_get()
    pts = []
    for o in objs:
        ev = o.evaluated_get(dg)
        me = ev.to_mesh()
        pts += [o.matrix_world @ v.co for v in me.vertices]
        ev.to_mesh_clear()
    mn = Vector([min(p[i] for p in pts) for i in range(3)])
    mx = Vector([max(p[i] for p in pts) for i in range(3)])
    return mn, mx


def render(asset):
    mod = importlib.import_module(ASSETS[asset])
    objs = mod.build()
    scene = bpy.context.scene
    setup_render(scene)
    mn, mx = bounds(objs)
    centre = (mn + mx) / 2
    radius = (mx - mn).length / 2

    # ground plane at the lowest point
    bpy.ops.mesh.primitive_plane_add(size=radius * 8, location=(centre.x, centre.y, mn.z - 0.001))
    ground = bpy.context.active_object
    gm = bpy.data.materials.new("ground")
    gm.diffuse_color = (0.42, 0.40, 0.37, 1)
    ground.data.materials.append(gm)

    cam_data = bpy.data.cameras.new("cam")
    cam_data.lens = 50
    cam = bpy.data.objects.new("cam", cam_data)
    scene.collection.objects.link(cam)
    scene.camera = cam
    fov = 2 * math.atan(cam_data.sensor_width / (2 * cam_data.lens)) * 0.75  # vertical-ish
    dist = radius / math.sin(fov / 2) * 1.05

    os.makedirs(common.PREVIEW_DIR, exist_ok=True)
    for name, d in VIEWS:
        dv = common.rb(*d).normalized()
        cam.location = centre + dv * dist
        cam.rotation_euler = (centre - cam.location).to_track_quat("-Z", "Y").to_euler()
        scene.render.filepath = os.path.join(common.PREVIEW_DIR, f"{asset}_{name}.png")
        bpy.ops.render.render(write_still=True)
        print(f"RENDERED {scene.render.filepath}")


if __name__ == "__main__":
    for a in common.script_args() or list(ASSETS):
        render(a)
