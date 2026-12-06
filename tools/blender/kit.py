"""Mesh kit: a Python mirror of src/shared/Models/Kit.luau that builds real meshes.

Every primitive call names the mesh it goes into. One mesh = one colour, one Roblox
material and one role (Paint, Metal, Trim, Brand, Rubber, Glass, Light, Plain), so in
Roblox each mesh becomes one MeshPart that the game can recolour by role.

Coordinates and CFrames are in Roblox space (+X right, +Y up, forward -Z), 1 unit = 1
stud, around the asset pivot. CFrames are 4x4 mathutils matrices built with CF(),
Angles(), lookAt() and the AXIS_* constants, so Luau builders port almost line by line.

If the same mesh name is used with a different colour/material/role, the second bucket
gets a suffix (e.g. Body_SteelDark), so mesh names are always unique.
"""

import math
import random

import bmesh
import bpy
from mathutils import Matrix, Vector

# --------------------------------------------------------------------------- palette
P = {
    "Concrete": (163, 162, 158), "ConcreteDark": (118, 117, 114), "Sand": (196, 178, 140),
    "Dirt": (120, 92, 66), "FadedBlue": (104, 128, 160), "Rust": (171, 96, 56),
    "RustDark": (118, 64, 40), "Olive": (112, 122, 72), "Rubber": (36, 36, 40),
    "RubberWorn": (58, 56, 56), "Steel": (150, 155, 162), "SteelDark": (78, 82, 90),
    "Underbody": (52, 54, 60), "Chrome": (222, 226, 232), "Aluminium": (190, 196, 204),
    "Glass": (150, 196, 220), "Interior": (58, 56, 62), "Fabric": (84, 70, 64),
    "Wood": (176, 124, 76), "WoodDark": (128, 86, 54), "ToolRed": (206, 50, 46),
    "Safety": (242, 196, 40), "SafetyBlack": (34, 34, 38), "White": (242, 242, 240),
    "Black": (28, 28, 32), "HeadLight": (255, 246, 214), "TailLight": (226, 40, 40),
    "Indicator": (255, 150, 30), "Orange": (242, 140, 40), "CopperPipe": (196, 120, 80),
    "Hose": (40, 40, 44), "WorkLight": (255, 244, 220), "Grass": (104, 140, 70),
    "OilStain": (70, 66, 60),
}
BRANDS = {
    "Vortex": (214, 44, 44), "Ironhide": (70, 72, 80), "Kestrel": (36, 170, 160),
    "Nordlys": (240, 244, 244), "Bolt & Co": (244, 204, 40),
}
VEHICLE_COLORS = {
    "car_hatch": (104, 150, 190), "car_pickup": (186, 84, 60), "bike_ebike": (40, 170, 160),
    "tow_rusty": (118, 128, 80), "tow_flatbed": (60, 98, 170), "tow_wrecker": (242, 140, 40),
    "bus_wreck": (232, 182, 50),
}
NORDLYS_ACCENT = (80, 232, 150)

ROLES = {"Paint", "Metal", "Trim", "Brand", "Rubber", "Glass", "Light", "Plain"}
MATERIALS = {"SmoothPlastic", "Metal", "DiamondPlate", "Glass", "Neon", "Fabric", "Wood",
             "CorrodedMetal", "ForceField", "Concrete", "Plastic"}

BEVEL = 0.12          # default edge bevel (studs); bodies use more
BEVEL_ANGLE = math.radians(50)  # only edges sharper than this are bevelled


def color_of(c):
    if isinstance(c, str):
        if c in P:
            return P[c]
        if c in BRANDS:
            return BRANDS[c]
        if c in VEHICLE_COLORS:
            return VEHICLE_COLORS[c]
        raise KeyError(c)
    return tuple(int(round(v)) for v in c)


def color_name(c):
    if isinstance(c, str):
        return c.replace(" & ", "And").replace(" ", "")
    for k, v in P.items():
        if v == tuple(c):
            return k
    return "C%02x%02x%02x" % tuple(color_of(c))


def brand_color(brand):
    return brand if brand in BRANDS else "Steel"


def lerp_color(a, b, t):
    a, b = color_of(a), color_of(b)
    return tuple(int(round(a[i] + (b[i] - a[i]) * t)) for i in range(3))


# --------------------------------------------------------------------------- CFrame math
def V(x=0.0, y=0.0, z=0.0):
    return Vector((x, y, z))


def CF(x=0.0, y=0.0, z=0.0):
    if isinstance(x, Vector):
        return Matrix.Translation(x)
    return Matrix.Translation((x, y, z))


def Angles(rx=0.0, ry=0.0, rz=0.0):
    return (Matrix.Rotation(rx, 4, "X") @ Matrix.Rotation(ry, 4, "Y")
            @ Matrix.Rotation(rz, 4, "Z"))


IDENTITY = Matrix.Identity(4)
AXIS_X = IDENTITY
AXIS_Y = Angles(0, 0, math.pi / 2)
AXIS_Z = Angles(0, math.pi / 2, 0)
LEFT = Angles(0, math.pi, 0)


def lookAt(at, target):
    at = Vector(at)
    f = Vector(target) - at
    if f.length < 1e-6:
        return CF(at)
    f.normalize()
    up = V(0, 1, 0)
    if abs(f.dot(up)) > 0.999:
        up = V(0, 0, 1) if f.y < 0 else V(0, 0, -1)
    r = f.cross(up).normalized()
    u = r.cross(f)
    return Matrix(((r.x, u.x, -f.x, at.x), (r.y, u.y, -f.y, at.y),
                   (r.z, u.z, -f.z, at.z), (0, 0, 0, 1)))


def pos(m):
    return m.to_translation()


def rb(p):
    """Roblox-space point -> Blender-space vector (Blender is Z-up, forward +Y)."""
    return Vector((p[0], -p[2], p[1]))


# --------------------------------------------------------------------------- local geometry
def _box_geo(sx, sy, sz):
    hx, hy, hz = sx / 2, sy / 2, sz / 2
    vs = [V(x, y, z) for x in (-hx, hx) for y in (-hy, hy) for z in (-hz, hz)]
    # index = xi*4 + yi*2 + zi
    fs = [(0, 1, 3, 2), (4, 6, 7, 5), (0, 4, 5, 1), (2, 3, 7, 6), (0, 2, 6, 4), (1, 5, 7, 3)]
    return vs, fs


def _prism_geo(poly, a0, a1, plane="zy"):
    """Extrude a 2D polygon. plane 'zy': points (z, y), extruded along x a0..a1.
    plane 'xy': points (x, y), extruded along z a0..a1."""
    n = len(poly)
    vs = []
    for a in (a0, a1):
        for u, w in poly:
            vs.append(V(a, w, u) if plane == "zy" else V(u, w, a))
    fs = [tuple(range(n)), tuple(range(2 * n - 1, n - 1, -1))]
    for i in range(n):
        j = (i + 1) % n
        fs.append((i, j, n + j, n + i))
    return vs, fs


def _lathe_geo(profile, segs, closed=False):
    """Revolve (r, x) points around the local X axis. r == 0 -> single vertex."""
    vs, fs, rings = [], [], []
    for r, x in profile:
        if r <= 1e-6:
            rings.append([len(vs)])
            vs.append(V(x, 0, 0))
            continue
        ring = []
        for k in range(segs):
            t = 2 * math.pi * k / segs
            ring.append(len(vs))
            vs.append(V(x, r * math.cos(t), r * math.sin(t)))
        rings.append(ring)
    pairs = list(zip(rings, rings[1:]))
    if closed:
        pairs.append((rings[-1], rings[0]))
    for a, b in pairs:
        for k in range(segs):
            k2 = (k + 1) % segs
            if len(a) == 1 and len(b) == 1:
                continue
            if len(a) == 1:
                fs.append((a[0], b[k], b[k2]))
            elif len(b) == 1:
                fs.append((a[k], a[k2], b[0]))
            else:
                fs.append((a[k], a[k2], b[k2], b[k]))
    return vs, fs


def _cyl_segs(d):
    return max(10, min(24, int(d * 6 + 8) // 2 * 2))


# --------------------------------------------------------------------------- asset
class _Bucket:
    def __init__(self, name, color, material, role, transparency):
        self.name = name
        self.color = color
        self.material = material
        self.role = role
        self.transparency = transparency
        self.bm = bmesh.new()


class Asset:
    def __init__(self, name, pivot):
        self.name = name
        self.pivot = pivot           # one-line description of the pivot
        self.buckets = {}
        self.order = []
        self.bevel = BEVEL
        self.segments = 3            # bevel segments: rounded, not chamfered
        self.small_segments = 2      # segments for small bevels (< 0.15 stud)
        self.weathering = None       # (amount, rng)
        self.extra = {}              # extra info for the per-asset json (hinges, root box...)
        self.root = Matrix.Identity(4)  # applied to every primitive (e.g. a bike lying on its side)

    # ------------------------------------------------------------------ buckets
    def _bucket(self, mesh, color, material, role):
        material = material or "SmoothPlastic"
        role = role or "Plain"
        assert role in ROLES, role
        if self.weathering:
            color, material = self._weather(color, material, role)
        rgb = color_of(color)
        transparency = 0.45 if role == "Glass" else 0.0
        if role == "Glass":
            material = "Glass"
        name = mesh
        b = self.buckets.get(name)
        if b and (b.color, b.material, b.role) != (rgb, material, role):
            base = f"{mesh}_{color_name(color)}"
            name = base
            i = 2
            while name in self.buckets and (self.buckets[name].color, self.buckets[name].material,
                                            self.buckets[name].role) != (rgb, material, role):
                name = f"{base}{i}"
                i += 1
            b = self.buckets.get(name)
        if not b:
            b = _Bucket(name, rgb, material, role, transparency)
            self.buckets[name] = b
            self.order.append(name)
        return b

    def _weather(self, color, material, role):
        amount, rng = self.weathering
        if role in ("Paint", "Metal"):
            if rng.random() < amount * 0.45:
                return ("Rust" if rng.random() < 0.5 else "RustDark"), "CorrodedMetal"
            c = lerp_color(color, "Sand", amount * 0.35)
            c = lerp_color(c, "Rust", amount * 0.2)
            # quantise so weathered panels share a few meshes instead of one each
            c = tuple(int(v) // 12 * 12 for v in c)
            return c, material
        if role == "Glass":
            return lerp_color(color, "Sand", 0.5), material
        if role == "Light":
            return lerp_color(color, "SteelDark", 0.5), "SmoothPlastic"
        return color, material

    def _add(self, mesh, color, material, role, vs, fs, cf, bevel=None, segments=None):
        b = self._bucket(mesh, color, material, role)
        bm = b.bm
        cf = self.root @ cf
        verts = [bm.verts.new(rb(cf @ v)) for v in vs]
        faces = []
        for f in fs:
            try:
                faces.append(bm.faces.new([verts[i] for i in f]))
            except ValueError:
                pass
        bmesh.ops.recalc_face_normals(bm, faces=faces)
        bm.normal_update()
        w =self.bevel if bevel is None else bevel
        if w and w > 0:
            if segments is None:
                segments = 1 if w < 0.04 else self.small_segments if w < 0.15 else self.segments
            edges = set()
            for f in faces:
                for e in f.edges:
                    if len(e.link_faces) == 2 and e.calc_face_angle(0) > BEVEL_ANGLE:
                        edges.add(e)
            if edges:
                bmesh.ops.bevel(bm, geom=list(edges), offset=w, offset_type="OFFSET",
                                segments=segments, profile=0.5, affect="EDGES",
                                clamp_overlap=True)

    def _bev(self, *dims):
        m = min(abs(d) for d in dims)
        if m < 0.1:
            return 0
        return min(self.bevel, m * 0.3)

    # ------------------------------------------------------------------ primitives
    def box(self, mesh, size, cf, color, material=None, role=None, bevel=None):
        sx, sy, sz = (max(abs(s), 0.005) for s in size)
        vs, fs = _box_geo(sx, sy, sz)
        self._add(mesh, color, material, role, vs, fs, cf,
                  self._bev(sx, sy, sz) if bevel is None else bevel)

    def span(self, mesh, origin, x0, x1, y0, y1, z0, z1, color, material=None, role=None, bevel=None):
        size = (abs(x1 - x0), abs(y1 - y0), abs(z1 - z0))
        centre = CF((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2)
        self.box(mesh, size, origin @ centre, color, material, role, bevel)

    def wedge(self, mesh, size, cf, color, material=None, role=None):
        hx, hy, hz = (max(abs(s), 0.05) / 2 for s in size)
        vs = [V(-hx, -hy, -hz), V(hx, -hy, -hz), V(hx, -hy, hz), V(-hx, -hy, hz),
              V(-hx, hy, hz), V(hx, hy, hz)]
        fs = [(0, 1, 2, 3), (3, 2, 5, 4), (0, 4, 5, 1), (0, 3, 4), (1, 5, 2)]
        self._add(mesh, color, material, role, vs, fs, cf, self._bev(2 * hx, 2 * hy, 2 * hz) * 0.6)

    def cylinder(self, mesh, length, diameter, cf, color, material=None, role=None, segs=None, bevel=None):
        r, h = max(diameter, 0.05) / 2, max(length, 0.05) / 2
        vs, fs = _lathe_geo([(0, -h), (r, -h), (r, h), (0, h)], segs or _cyl_segs(diameter))
        # replace fans with ngon caps (fewer, cleaner bevels)
        n = segs or _cyl_segs(diameter)
        vs = [v for v in vs[1:1 + 2 * n]]
        fs = [tuple(range(n - 1, -1, -1)), tuple(range(n, 2 * n))]
        for k in range(n):
            k2 = (k + 1) % n
            fs.append((k, k2, n + k2, n + k))
        # small round parts read fine without a bevel and it would double their triangles
        self._add(mesh, color, material, role, vs, fs, cf,
                  bevel if bevel is not None else
                  min(self._bev(length, diameter), diameter * 0.12) if diameter >= 0.6 else 0)

    def ball(self, mesh, diameter, cf, color, material=None, role=None):
        r = diameter / 2
        rings, segs = 8, 12
        prof = [(r * math.sin(math.pi * i / rings), -r * math.cos(math.pi * i / rings))
                for i in range(rings + 1)]
        prof[0] = (0, -r)
        prof[-1] = (0, r)
        vs, fs = _lathe_geo(prof, segs)
        self._add(mesh, color, material, role, vs, fs, cf, 0)

    def lathe(self, mesh, profile, cf, color, material=None, role=None, segs=24, closed=False, bevel=0):
        vs, fs = _lathe_geo(profile, segs, closed)
        self._add(mesh, color, material, role, vs, fs, cf, bevel)

    def prism(self, mesh, poly_zy, x0, x1, color, material=None, role=None, cf=IDENTITY, bevel=None):
        vs, fs = _prism_geo(poly_zy, x0, x1, "zy")
        self._add(mesh, color, material, role, vs, fs, cf, self.bevel if bevel is None else bevel)

    def prism_xy(self, mesh, poly_xy, z0, z1, color, material=None, role=None, cf=IDENTITY, bevel=None):
        vs, fs = _prism_geo(poly_xy, z0, z1, "xy")
        self._add(mesh, color, material, role, vs, fs, cf, self.bevel if bevel is None else bevel)

    def prism_xz(self, mesh, poly_xz, y0, y1, color, material=None, role=None, cf=IDENTITY, bevel=None):
        """Extrude a plan-view (x, z) polygon from y0 to y1."""
        n = len(poly_xz)
        vs = [V(x, y, z) for y in (y0, y1) for x, z in poly_xz]
        fs = [tuple(range(n)), tuple(range(2 * n - 1, n - 1, -1))]
        for i in range(n):
            j = (i + 1) % n
            fs.append((i, j, n + j, n + i))
        self._add(mesh, color, material, role, vs, fs, cf, self.bevel if bevel is None else bevel)

    def pillow(self, mesh, size, cf, color, material=None, role=None, crown=0.08, cuts=6, bevel=None):
        """Box whose top face is subdivided and domed by `crown` (hoods, roofs)."""
        sx, sy, sz = size
        nx, nz = cuts, cuts
        vs, idx = [], {}
        for i in range(nx + 1):
            for j in range(nz + 1):
                u, v = i / nx * 2 - 1, j / nz * 2 - 1
                idx[(i, j)] = len(vs)
                vs.append(V(u * sx / 2, sy / 2 + crown * (1 - u * u) * (1 - v * v), v * sz / 2))
        fs = [(idx[(i, j)], idx[(i, j + 1)], idx[(i + 1, j + 1)], idx[(i + 1, j)])
              for i in range(nx) for j in range(nz)]
        per = ([(i, 0) for i in range(nx)] + [(nx, j) for j in range(nz)] +
               [(i, nz) for i in range(nx, 0, -1)] + [(0, j) for j in range(nz, 0, -1)])
        bot = {}
        for (i, j) in per:
            bot[(i, j)] = len(vs)
            vs.append(V(vs[idx[(i, j)]].x, -sy / 2, vs[idx[(i, j)]].z))
        fs.append(tuple(bot[p] for p in reversed(per)))
        for k in range(len(per)):
            a, b = per[k], per[(k + 1) % len(per)]
            fs.append((idx[a], idx[b], bot[b], bot[a]))
        self._add(mesh, color, material, role, vs, fs, cf,
                  self._bev(sx, sy, sz) if bevel is None else bevel)

    def beam(self, mesh, origin, p0, p1, thickness, color, material=None, role=None, round_=False):
        p0, p1 = Vector(p0), Vector(p1)
        length = (p1 - p0).length
        mid = (p0 + p1) / 2
        look = lookAt(mid, p1) if length > 1e-4 else CF(mid)
        if round_:
            self.cylinder(mesh, length, thickness, origin @ look @ AXIS_Z, color, material, role,
                          segs=6 if thickness < 0.3 else 8 if thickness < 0.5 else None)
        else:
            self.box(mesh, (thickness, thickness, length), origin @ look, color, material, role)

    def roundBox(self, mesh, size, cf, color, material=None, role=None, radius=None):
        sx, sy, sz = size
        r = min(radius if radius is not None else 0.2, sy / 2 - 0.01, sz / 2 - 0.01, sx / 2 - 0.01)
        vs, fs = _box_geo(sx, sy, sz)
        self._add(mesh, color, material, role, vs, fs, cf, max(r, 0) * 0.85)

    def ring(self, mesh, cf, outer, band, width, count, color, material=None, role=None):
        ro = outer / 2
        ri = max(ro - band, 0.01)
        h = width / 2
        vs, fs = _lathe_geo([(ri, -h), (ro, -h), (ro, h), (ri, h)], max(count, 8), closed=True)
        self._add(mesh, color, material, role, vs, fs, cf, 0)

    def coil(self, mesh, cf, height, diameter, turns, wire, color, material=None, role=None):
        R = (diameter - wire) / 2
        steps = int(turns * 8)
        h = wire / 2
        vs, fs = [], []
        for i in range(steps + 1):
            t = i / steps
            a = t * turns * 2 * math.pi
            y = h + t * (height - wire)
            c, s = math.cos(a), math.sin(a)
            for dr, dy in ((-h, -h), (h, -h), (h, h), (-h, h)):
                vs.append(V((R + dr) * c, y + dy, (R + dr) * s))
        for i in range(steps):
            for k in range(4):
                k2 = (k + 1) % 4
                a0, a1 = i * 4 + k, i * 4 + k2
                fs.append((a0, a1, a1 + 4, a0 + 4))
        fs.append((3, 2, 1, 0))
        last = steps * 4
        fs.append((last, last + 1, last + 2, last + 3))
        self._add(mesh, color, material, role, vs, fs, cf, 0)

    # ------------------------------------------------------------------ output
    def build_objects(self):
        objs = []
        for name in self.order:
            b = self.buckets[name]
            bm = b.bm
            if not bm.verts:
                continue
            bmesh.ops.dissolve_degenerate(bm, edges=bm.edges, dist=1e-5)
            mn = Vector([min(v.co[i] for v in bm.verts) for i in range(3)])
            mx = Vector([max(v.co[i] for v in bm.verts) for i in range(3)])
            centre = (mn + mx) / 2
            for v in bm.verts:
                v.co -= centre
            me = bpy.data.meshes.new(name)
            bm.to_mesh(me)
            bm.free()
            me.polygons.foreach_set("use_smooth", [True] * len(me.polygons))
            me.materials.append(_blender_material(b))
            obj = bpy.data.objects.new(name, me)
            obj.location = centre
            bpy.context.scene.collection.objects.link(obj)
            wn = obj.modifiers.new("WeightedNormal", "WEIGHTED_NORMAL")
            wn.keep_sharp = True
            wn.mode = "FACE_AREA"
            obj["role"] = b.role
            obj["rgb"] = list(b.color)
            obj["roblox_material"] = b.material
            obj["transparency"] = b.transparency
            objs.append(obj)
        return objs


def _srgb_to_linear(c):
    c = c / 255.0
    return c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4


def _blender_material(b):
    key = f"{b.material}_{b.color[0]}_{b.color[1]}_{b.color[2]}_{b.transparency}"
    mat = bpy.data.materials.get(key)
    if mat:
        return mat
    lin = tuple(_srgb_to_linear(v) for v in b.color) + (1.0 - b.transparency,)
    mat = bpy.data.materials.new(key)
    mat.diffuse_color = lin
    mat.metallic = 0.3 if b.material == "Metal" else 0.0
    mat.roughness = 0.3 if b.material in ("Metal", "Glass") else 0.6
    if b.transparency > 0:
        for attr, val in (("surface_render_method", "BLENDED"), ("blend_method", "BLEND")):
            if hasattr(mat, attr):
                try:
                    setattr(mat, attr, val)
                except Exception:
                    pass
    return mat


def reset_scene():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.unit_settings.system = "METRIC"
    bpy.context.scene.unit_settings.scale_length = 1.0


def tri_count(obj):
    dg = bpy.context.evaluated_depsgraph_get()
    ev = obj.evaluated_get(dg)
    me = ev.to_mesh()
    n = sum(len(p.vertices) - 2 for p in me.polygons)
    ev.to_mesh_clear()
    return n


def bounds_roblox(obj):
    dg = bpy.context.evaluated_depsgraph_get()
    ev = obj.evaluated_get(dg)
    me = ev.to_mesh()
    pts = [obj.matrix_world @ v.co for v in me.vertices]
    ev.to_mesh_clear()
    r = [(p.x, p.z, -p.y) for p in pts]
    mn = [min(p[i] for p in r) for i in range(3)]
    mx = [max(p[i] for p in r) for i in range(3)]
    return mn, mx


def seeded(seed):
    return random.Random(seed)
