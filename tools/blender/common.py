"""Shared helpers for the Junkyard Flip Blender mesh pipeline.

Conventions
-----------
* 1 Blender unit = 1 Roblox stud.
* All geometry in the build scripts is written in *Roblox / chassis space*:
  +X right, +Y up, forward is -Z. ``rb()`` converts that to Blender space
  (Z-up, forward +Y) so the FBX exporter (axis_forward='-Z', axis_up='Y')
  turns it back into exactly the coordinates the build script used.
* Each Roblox MeshPart shows a single colour, so every part also carries a
  per-corner vertex colour ("Col") taken from its material.
"""

import json
import math
import os
import sys

import bmesh
import bpy
from mathutils import Vector

REPO_ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
MESH_DIR = os.path.join(REPO_ROOT, "assets", "meshes")
PREVIEW_DIR = os.path.join(REPO_ROOT, "assets", "previews")

# sRGB 0-255 colours (+ alpha 0-1)
PALETTE = {
    "body_paint": ((104, 150, 190), 1.0),
    "rubber": ((36, 36, 40), 1.0),
    "steel": ((150, 155, 162), 1.0),
    "steel_dark": ((78, 82, 90), 1.0),
    "underbody": ((52, 54, 60), 1.0),
    "chrome": ((222, 226, 232), 1.0),
    "glass": ((150, 196, 220), 0.4),
    "headlight": ((255, 246, 214), 1.0),
    "taillight": ((226, 40, 40), 1.0),
    "rust": ((171, 96, 56), 1.0),
    "engine_yellow": ((244, 204, 40), 1.0),
}

BEVEL_WIDTH = 0.07  # studs; brief asks 0.05-0.1


def rb(x, y, z):
    """Roblox chassis-space point -> Blender-space Vector."""
    return Vector((x, -z, y))


def srgb_to_linear(c):
    c = c / 255.0
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.unit_settings.system = "METRIC"
    scene.unit_settings.scale_length = 1.0
    return scene


def get_material(name):
    mat = bpy.data.materials.get(name)
    if mat:
        return mat
    (r, g, b), a = PALETTE[name]
    lin = (srgb_to_linear(r), srgb_to_linear(g), srgb_to_linear(b), a)
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = lin
    mat.roughness = 0.6
    mat.use_nodes = True
    bsdf = mat.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = lin
        bsdf.inputs["Alpha"].default_value = a
        bsdf.inputs["Roughness"].default_value = 0.25 if name in ("chrome", "glass") else 0.6
        if name == "chrome":
            bsdf.inputs["Metallic"].default_value = 1.0
    if a < 1.0:
        for attr, val in (("surface_render_method", "BLENDED"), ("blend_method", "BLEND")):
            if hasattr(mat, attr):
                try:
                    setattr(mat, attr, val)
                except Exception:
                    pass
    return mat


class MeshBuilder:
    """Accumulates closed primitives (in Roblox space) into one mesh."""

    def __init__(self, name):
        self.name = name
        self.bm = bmesh.new()
        self.mats = []  # material names, index = slot

    def _slot(self, mat):
        if mat not in self.mats:
            self.mats.append(mat)
        return self.mats.index(mat)

    def _v(self, x, y, z):
        return self.bm.verts.new(rb(x, y, z))

    def _face(self, verts, slot):
        f = self.bm.faces.new(verts)
        f.material_index = slot
        return f

    # -- primitives ---------------------------------------------------------
    def box(self, x0, x1, y0, y1, z0, z1, mat):
        return self.prism([(z0, y0), (z1, y0), (z1, y1), (z0, y1)], x0, x1, mat)

    def prism(self, profile_zy, x0, x1, mat):
        """Extrude a (z, y) side profile polygon across x0..x1."""
        s = self._slot(mat)
        a = [self._v(x0, y, z) for z, y in profile_zy]
        b = [self._v(x1, y, z) for z, y in profile_zy]
        n = len(profile_zy)
        self._face(a, s)
        self._face(list(reversed(b)), s)
        for i in range(n):
            j = (i + 1) % n
            self._face([a[i], a[j], b[j], b[i]], s)

    def prism_xy(self, profile_xy, z0, z1, mat):
        """Extrude an (x, y) front profile polygon along z0..z1."""
        s = self._slot(mat)
        a = [self._v(x, y, z0) for x, y in profile_xy]
        b = [self._v(x, y, z1) for x, y in profile_xy]
        n = len(profile_xy)
        self._face(a, s)
        self._face(list(reversed(b)), s)
        for i in range(n):
            j = (i + 1) % n
            self._face([a[i], a[j], b[j], b[i]], s)

    def beam(self, p0, p1, thick, x0, x1, mat):
        """A slab between two (z, y) points, `thick` measured perpendicular."""
        (z0, y0), (z1, y1) = p0, p1
        dz, dy = z1 - z0, y1 - y0
        ln = math.hypot(dz, dy)
        nz, ny = -dy / ln * thick / 2, dz / ln * thick / 2
        self.prism(
            [(z0 - nz, y0 - ny), (z1 - nz, y1 - ny), (z1 + nz, y1 + ny), (z0 + nz, y0 + ny)],
            x0, x1, mat,
        )

    def lathe(self, profile, segs, mat, axis="x", center=(0, 0, 0)):
        """Revolve a list of (r, a) points around an axis through `center`.

        ``a`` is the coordinate along the axis. r == 0 collapses to one vertex.
        Profile is treated as an open polyline; close it with r=0 ends.
        """
        s = self._slot(mat)
        cx, cy, cz = center
        rings = []
        for r, a in profile:
            ring = []
            count = 1 if r == 0 else segs
            for k in range(count):
                t = 2 * math.pi * k / segs
                u, w = r * math.cos(t), r * math.sin(t)
                if axis == "x":
                    p = (cx + a, cy + u, cz + w)
                elif axis == "y":
                    p = (cx + u, cy + a, cz + w)
                else:
                    p = (cx + u, cy + w, cz + a)
                ring.append(self._v(*p))
            rings.append(ring)
        for ra, rb_ in zip(rings, rings[1:]):
            if len(ra) == 1 and len(rb_) == 1:
                continue
            for k in range(segs):
                k2 = (k + 1) % segs
                if len(ra) == 1:
                    self._face([ra[0], rb_[k], rb_[k2]], s)
                elif len(rb_) == 1:
                    self._face([ra[k], ra[k2], rb_[0]], s)
                else:
                    self._face([ra[k], ra[k2], rb_[k2], rb_[k]], s)

    def cylinder(self, axis, center, r, length, segs, mat):
        h = length / 2
        self.lathe([(0, -h), (r, -h), (r, h), (0, h)], segs, mat, axis, center)

    # -- output -------------------------------------------------------------
    def to_object(self, pivot=(0, 0, 0), bevel=BEVEL_WIDTH):
        """Create the object. `pivot` is a Roblox-space point that becomes the
        object's origin (its location); vertices are stored relative to it."""
        bm = self.bm
        bmesh.ops.remove_doubles(bm, verts=bm.verts, dist=1e-5)
        bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
        pv = rb(*pivot)
        for v in bm.verts:
            v.co -= pv
        me = bpy.data.meshes.new(self.name)
        bm.to_mesh(me)
        bm.free()
        for m in self.mats:
            me.materials.append(get_material(m))
        obj = bpy.data.objects.new(self.name, me)
        obj.location = pv
        bpy.context.scene.collection.objects.link(obj)
        _vertex_colours(obj)
        _finish(obj, bevel)
        obj["roblox_pivot"] = list(pivot)
        return obj


def _vertex_colours(obj):
    me = obj.data
    attr = me.color_attributes.new("Col", "BYTE_COLOR", "CORNER")
    cols = []
    for poly in me.polygons:
        mat = me.materials[poly.material_index]
        (r, g, b), a = PALETTE[mat.name]
        c = (srgb_to_linear(r), srgb_to_linear(g), srgb_to_linear(b), a)
        cols.extend([c] * poly.loop_total)
    for i, c in enumerate(cols):
        attr.data[i].color = c
    me.color_attributes.active_color = attr


def _finish(obj, bevel):
    """Chunky toy look: bevel hard edges, flat faces via weighted normals."""
    me = obj.data
    me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
    if bevel and bevel > 0:
        bev = obj.modifiers.new("Bevel", "BEVEL")
        bev.width = bevel
        bev.segments = 1
        bev.limit_method = "ANGLE"
        bev.angle_limit = math.radians(35)
        bev.use_clamp_overlap = True
        bev.harden_normals = True
    wn = obj.modifiers.new("WeightedNormal", "WEIGHTED_NORMAL")
    wn.keep_sharp = True
    wn.mode = "FACE_AREA"


def tri_count(obj):
    dg = bpy.context.evaluated_depsgraph_get()
    ev = obj.evaluated_get(dg)
    me = ev.to_mesh()
    n = sum(len(p.vertices) - 2 for p in me.polygons)
    ev.to_mesh_clear()
    return n


def bounds_roblox(obj):
    """World-space AABB of the evaluated mesh, in Roblox space (min, max)."""
    dg = bpy.context.evaluated_depsgraph_get()
    ev = obj.evaluated_get(dg)
    me = ev.to_mesh()
    pts = [obj.matrix_world @ v.co for v in me.vertices]
    ev.to_mesh_clear()
    rpts = [(p.x, p.z, -p.y) for p in pts]
    mn = [round(min(p[i] for p in rpts), 3) for i in range(3)]
    mx = [round(max(p[i] for p in rpts), 3) for i in range(3)]
    return mn, mx


def report(asset, objs):
    """Print and return a manifest of the asset's meshes."""
    meshes = {}
    total = 0
    for o in objs:
        t = tri_count(o)
        total += t
        mn, mx = bounds_roblox(o)
        meshes[o.name] = {
            "triangles": t,
            "pivot": [round(v, 3) for v in o["roblox_pivot"]],
            "bounds_min": mn,
            "bounds_max": mx,
            "size": [round(mx[i] - mn[i], 3) for i in range(3)],
            "materials": [m.name for m in o.data.materials],
        }
    manifest = {"asset": asset, "space": "roblox (+X right, +Y up, -Z forward), 1 unit = 1 stud",
                "triangles": total, "meshes": meshes}
    for name, m in meshes.items():
        print(f"  {name:12s} {m['triangles']:5d} tris  size {m['size']}")
    print(f"TRIS {asset} {total}")
    return manifest


def write_manifest(asset, manifest):
    os.makedirs(MESH_DIR, exist_ok=True)
    with open(os.path.join(MESH_DIR, f"{asset}.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=2)
        f.write("\n")


def script_args():
    """Arguments after '--' on the blender command line."""
    return sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
