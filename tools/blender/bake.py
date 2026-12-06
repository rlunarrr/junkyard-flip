"""PBR texture baking: one atlas set per asset (ColorMap, NormalMap, RoughnessMap, MetalnessMap).

All textured meshes of an asset share one UV atlas, so the game needs 4 images per asset and
gives every MeshPart its own SurfaceAppearance (same maps) with SurfaceAppearance.Color set to
the mesh colour. ColorMaps are therefore near-neutral (white with grime, wear and chips): the
tint supplies the hue, so paint jobs and rarity recolours keep working through .Color.
Trim, Light and Glass meshes get no textures.

Procedural surfaces: paint (orange peel, edge chips, crevice grime), cast metal (grain, rust in
crevices), brushed aluminium, chrome, rubber (tyres: tread + sidewall lettering), plastic,
fabric, wood, diamond plate, corroded metal.
"""

import math
import os

import bpy

MAPS = ("ColorMap", "NormalMap", "RoughnessMap", "MetalnessMap")


def surface_of(obj):
    role, mat, rgb = obj["role"], obj["roblox_material"], tuple(obj["rgb"])
    if role in ("Trim", "Light", "Glass") or obj.name.startswith("SignFace"):
        return None
    special = {"Concrete": "concrete", "Brick": "brick", "Asphalt": "asphalt", "Marble": "marble",
               "WoodPlanks": "planks", "Grass": "leaf"}
    if mat in special:
        return special[mat]
    if mat == "CorrodedMetal":
        return "corroded"
    if role == "Rubber":
        return "tyre" if obj.name.startswith("Tyre") and "Tread" not in obj.name else "rubber"
    if role in ("Paint", "Brand"):
        return "paint"
    if mat == "Fabric":
        return "fabric"
    if mat == "Wood":
        return "wood"
    if mat == "DiamondPlate":
        return "diamond"
    if mat == "Metal":
        if rgb == (222, 226, 232):
            return "chrome"
        if rgb == (190, 196, 204):
            return "alu"
        return "cast"
    return "plastic"


# ------------------------------------------------------------------------------ node helpers
class G:
    def __init__(self, mat):
        self.nt = mat.node_tree
        self.n = self.nt.nodes
        self.l = self.nt.links
        self.n.clear()
        tc = self.n.new("ShaderNodeTexCoord")
        self.obj = tc.outputs["Object"]

    def node(self, t, **inputs):
        nd = self.n.new(t)
        for k, v in inputs.items():
            self.set(nd, k, v)
        return nd

    def set(self, nd, key, v):
        sock = None
        for s in nd.inputs:
            if s.identifier == key or (s.name == key and s.enabled):
                sock = s
                break
        if sock is None:
            raise KeyError(f"{nd.bl_idname}.{key}")
        if hasattr(v, "is_output") or hasattr(v, "links"):
            self.l.new(v, sock)
        else:
            sock.default_value = v

    def noise(self, scale, detail=4.0, vec=None, rough=0.55):
        nd = self.node("ShaderNodeTexNoise", Scale=scale, Detail=detail, Roughness=rough)
        self.l.new(vec or self.obj, nd.inputs["Vector"])
        return nd.outputs["Fac"]

    def math(self, op, a, b=0.0, clamp=False):
        nd = self.n.new("ShaderNodeMath")
        nd.operation = op
        nd.use_clamp = clamp
        for i, v in enumerate((a, b)):
            if hasattr(v, "is_output"):
                self.l.new(v, nd.inputs[i])
            else:
                nd.inputs[i].default_value = v
        return nd.outputs[0]

    def mr(self, v, a, b, c=0.0, d=1.0):
        nd = self.node("ShaderNodeMapRange")
        nd.clamp = True
        self.set(nd, "Value", v)
        nd.inputs["From Min"].default_value = a
        nd.inputs["From Max"].default_value = b
        nd.inputs["To Min"].default_value = c
        nd.inputs["To Max"].default_value = d
        return nd.outputs["Result"]

    def mixc(self, fac, a, b):
        nd = self.n.new("ShaderNodeMix")
        nd.data_type = "RGBA"
        nd.blend_type = "MIX"
        self.set(nd, "Factor_Float", fac)
        self.set(nd, "A_Color", a if hasattr(a, "is_output") else (*a, 1.0))
        self.set(nd, "B_Color", b if hasattr(b, "is_output") else (*b, 1.0))
        return [o for o in nd.outputs if o.identifier == "Result_Color"][0]

    def mixf(self, fac, a, b):
        nd = self.n.new("ShaderNodeMix")
        nd.data_type = "FLOAT"
        self.set(nd, "Factor_Float", fac)
        self.set(nd, "A_Float", a)
        self.set(nd, "B_Float", b)
        return [o for o in nd.outputs if o.identifier == "Result_Float"][0]

    def grey(self, v):
        nd = self.n.new("ShaderNodeCombineColor")
        for i in range(3):
            if hasattr(v, "is_output"):
                self.l.new(v, nd.inputs[i])
            else:
                nd.inputs[i].default_value = v
        return nd.outputs[0]

    def grime(self, dist=0.35):
        ao = self.node("ShaderNodeAmbientOcclusion", Distance=dist)
        ao.samples = 8
        return self.mr(ao.outputs["AO"], 0.35, 1.0, 1.0, 0.0)

    def edges(self, lo=0.52, hi=0.6):
        geo = self.n.new("ShaderNodeNewGeometry")
        return self.mr(geo.outputs["Pointiness"], lo, hi)

    def scaled(self, sx, sy, sz):
        nd = self.n.new("ShaderNodeVectorMath")
        nd.operation = "MULTIPLY"
        self.l.new(self.obj, nd.inputs[0])
        nd.inputs[1].default_value = (sx, sy, sz)
        return nd.outputs[0]


def build_surface(g, kind, obj):
    """Returns (colour, roughness, metalness, height, bump_strength) sockets/values."""
    fine = g.noise(90, 3)
    if kind == "paint":
        peel = g.noise(55, 2, rough=0.4)
        chip = g.math("MULTIPLY", g.edges(0.56, 0.64), g.mr(g.noise(9, 5), 0.62, 0.66), True)
        grime = g.grime(0.3)
        col = g.mixc(g.math("MULTIPLY", grime, 0.4), (0.98, 0.98, 0.98), (0.7, 0.66, 0.6))
        col = g.mixc(chip, col, (0.42, 0.43, 0.45))
        rough = g.mixf(chip, g.mr(peel, 0.3, 0.7, 0.28, 0.4), 0.8)
        height = g.math("SUBTRACT", g.math("MULTIPLY", peel, 0.25), chip)
        return col, rough, 0.0, height, 0.12
    if kind == "cast":
        grain = g.noise(28, 8)
        rust = g.math("MULTIPLY", g.grime(0.3), g.mr(g.noise(3.5, 4), 0.48, 0.6), True)
        col = g.mixc(g.mr(grain, 0.3, 0.7), (0.78, 0.78, 0.78), (0.97, 0.97, 0.97))
        col = g.mixc(rust, col, (0.8, 0.48, 0.3))
        rough = g.mixf(rust, g.mr(grain, 0.3, 0.7, 0.55, 0.8), 0.92)
        metal = g.mixf(rust, 0.35, 0.05)
        return col, rough, metal, g.math("ADD", g.math("MULTIPLY", grain, 0.6), fine), 0.35
    if kind == "alu":
        brush = g.noise(1.0, 6, vec=g.scaled(1, 140, 140))
        col = g.mixc(g.mr(brush, 0.3, 0.7), (0.9, 0.9, 0.9), (1, 1, 1))
        return col, g.mr(brush, 0.3, 0.7, 0.22, 0.38), 1.0, brush, 0.05
    if kind == "chrome":
        return g.grey(1.0), g.mr(fine, 0.3, 0.7, 0.06, 0.14), 1.0, fine, 0.01
    if kind == "tyre":
        return tyre_surface(g, obj)
    if kind == "rubber":
        n = g.noise(12, 4)
        return g.mixc(n, (0.9, 0.9, 0.9), (1, 1, 1)), 0.88, 0.0, g.math("ADD", n, fine), 0.15
    if kind == "fabric":
        wa = g.node("ShaderNodeTexWave", Scale=40.0, Distortion=0.0)
        wa.wave_type = "BANDS"
        wa.bands_direction = "X"
        wb = g.node("ShaderNodeTexWave", Scale=40.0, Distortion=0.0)
        wb.wave_type = "BANDS"
        wb.bands_direction = "Z"
        g.l.new(g.obj, wa.inputs["Vector"])
        g.l.new(g.obj, wb.inputs["Vector"])
        weave = g.math("MULTIPLY", wa.outputs["Fac"], wb.outputs["Fac"])
        col = g.mixc(g.mr(g.noise(6, 3), 0.3, 0.7), (0.86, 0.86, 0.86), (1, 1, 1))
        return col, 0.95, 0.0, weave, 0.3
    if kind == "wood":
        rings = g.node("ShaderNodeTexWave", Scale=3.0, Distortion=6.0, Detail=3.0)
        rings.wave_type = "RINGS"
        g.l.new(g.scaled(1, 1, 0.15), rings.inputs["Vector"])
        col = g.mixc(rings.outputs["Fac"], (0.78, 0.78, 0.78), (1, 1, 1))
        return col, 0.62, 0.0, g.math("ADD", rings.outputs["Fac"], fine), 0.12
    if kind == "diamond":
        rot = g.n.new("ShaderNodeMapping")
        g.l.new(g.obj, rot.inputs["Vector"])
        rot.inputs["Rotation"].default_value = (math.radians(45), 0, math.radians(45))
        wa = g.node("ShaderNodeTexWave", Scale=6.0, Distortion=0.0)
        wa.wave_type = "BANDS"
        wa.wave_profile = "SIN"
        g.l.new(rot.outputs[0], wa.inputs["Vector"])
        wb = g.node("ShaderNodeTexWave", Scale=6.0, Distortion=0.0)
        wb.wave_type = "BANDS"
        wb.wave_profile = "SIN"
        wb.bands_direction = "Y"
        g.l.new(rot.outputs[0], wb.inputs["Vector"])
        bumps = g.mr(g.math("MULTIPLY", wa.outputs["Fac"], wb.outputs["Fac"]), 0.55, 0.7)
        col = g.mixc(bumps, (0.86, 0.86, 0.86), (1, 1, 1))
        return col, g.mixf(bumps, 0.45, 0.28), 0.85, bumps, 0.5
    if kind == "concrete":
        speck = g.noise(40, 6)
        blot = g.noise(1.5, 4)
        col = g.mixc(g.mr(blot, 0.35, 0.65), (0.86, 0.86, 0.86), (1, 1, 1))
        col = g.mixc(g.mr(speck, 0.62, 0.7), col, (0.7, 0.7, 0.7))
        col = g.mixc(g.math("MULTIPLY", g.grime(0.4), 0.5), col, (0.6, 0.58, 0.55))
        return col, g.mr(speck, 0.3, 0.7, 0.78, 0.92), 0.0, g.math("ADD", speck, g.math("MULTIPLY", fine, 0.5)), 0.25
    if kind == "brick":
        sep = g.n.new("ShaderNodeSeparateXYZ")
        g.l.new(g.obj, sep.inputs[0])
        uv = g.n.new("ShaderNodeCombineXYZ")
        g.l.new(sep.outputs["X"], uv.inputs["X"])
        g.l.new(sep.outputs["Z"], uv.inputs["Y"])   # Blender Z = Roblox up
        g.l.new(sep.outputs["Y"], uv.inputs["Z"])
        br = g.node("ShaderNodeTexBrick", Scale=1.0)
        br.inputs["Mortar Size"].default_value = 0.035
        br.inputs["Brick Width"].default_value = 1.0
        br.inputs["Row Height"].default_value = 0.42
        br.inputs["Color1"].default_value = (1, 1, 1, 1)
        br.inputs["Color2"].default_value = (0.82, 0.82, 0.82, 1)
        br.inputs["Mortar"].default_value = (1.6, 1.6, 1.6, 1)
        g.l.new(uv.outputs[0], br.inputs["Vector"])
        mortar = br.outputs["Fac"]
        n = g.noise(18, 5)
        col = g.mixc(g.mr(n, 0.3, 0.7), br.outputs["Color"], g.math("MULTIPLY", n, 1.0))
        col = g.mixc(mortar, br.outputs["Color"], (1.0, 0.95, 0.9))
        height = g.math("SUBTRACT", g.math("MULTIPLY", n, 0.25), mortar)
        return col, g.mixf(mortar, 0.82, 0.95), 0.0, height, 0.9
    if kind == "asphalt":
        vor = g.node("ShaderNodeTexVoronoi", Scale=60.0)
        g.l.new(g.obj, vor.inputs["Vector"])
        agg = vor.outputs["Distance"]
        col = g.mixc(g.mr(g.noise(3, 4), 0.3, 0.7), (0.85, 0.85, 0.85), (1.05, 1.05, 1.05))
        col = g.mixc(g.mr(agg, 0.05, 0.0), col, (1.4, 1.4, 1.4))
        return col, 0.9, 0.0, g.math("MULTIPLY", agg, -1.0), 0.4
    if kind == "marble":
        veins = g.node("ShaderNodeTexWave", Scale=1.2, Distortion=9.0, Detail=6.0)
        g.l.new(g.obj, veins.inputs["Vector"])
        col = g.mixc(g.mr(veins.outputs["Fac"], 0.0, 0.08), (0.72, 0.72, 0.74), (1, 1, 1))
        return col, 0.12, 0.0, fine, 0.02
    if kind == "planks":
        sep = g.n.new("ShaderNodeSeparateXYZ")
        g.l.new(g.obj, sep.inputs[0])
        uv = g.n.new("ShaderNodeCombineXYZ")
        g.l.new(sep.outputs["X"], uv.inputs["X"])
        g.l.new(sep.outputs["Z"], uv.inputs["Y"])
        br = g.node("ShaderNodeTexBrick", Scale=1.0)
        br.inputs["Mortar Size"].default_value = 0.02
        br.inputs["Brick Width"].default_value = 0.55
        br.inputs["Row Height"].default_value = 3.0
        g.l.new(uv.outputs[0], br.inputs["Vector"])
        rings = g.node("ShaderNodeTexWave", Scale=2.5, Distortion=5.0, Detail=3.0)
        rings.wave_type = "RINGS"
        g.l.new(g.scaled(1, 1, 0.12), rings.inputs["Vector"])
        col = g.mixc(rings.outputs["Fac"], (0.8, 0.8, 0.8), (1, 1, 1))
        col = g.mixc(br.outputs["Fac"], col, (0.45, 0.42, 0.4))
        return col, 0.6, 0.0, g.math("SUBTRACT", g.math("MULTIPLY", rings.outputs["Fac"], 0.2), br.outputs["Fac"]), 0.5
    if kind == "leaf":
        n = g.noise(6, 3)
        col = g.mixc(g.mr(n, 0.3, 0.7), (0.82, 0.86, 0.8), (1, 1, 1))
        return col, 0.55, 0.0, g.math("ADD", n, fine), 0.15
    if kind == "corroded":
        n = g.noise(4, 8)
        col = g.mixc(g.mr(n, 0.3, 0.7), (0.62, 0.55, 0.5), (1, 1, 1))
        return col, 0.92, 0.12, g.math("ADD", n, fine), 0.6
    # plastic
    n = g.noise(10, 3)
    col = g.mixc(g.math("MULTIPLY", g.grime(0.3), 0.5), (0.97, 0.97, 0.97), (0.7, 0.68, 0.65))
    return col, g.mr(n, 0.3, 0.7, 0.45, 0.6), 0.0, fine, 0.08


def tyre_surface(g, obj):
    """Tread blocks on the running surface, raised lettering ring on the sidewalls."""
    dims = obj.dimensions           # Blender space: X = axle
    tr = max(dims.y, dims.z) / 2
    half_w = dims.x / 2
    sep = g.n.new("ShaderNodeSeparateXYZ")
    g.l.new(g.obj, sep.inputs[0])
    swz = g.n.new("ShaderNodeCombineXYZ")
    g.l.new(sep.outputs["Y"], swz.inputs["X"])
    g.l.new(sep.outputs["Z"], swz.inputs["Y"])
    g.l.new(sep.outputs["X"], swz.inputs["Z"])
    rad = g.n.new("ShaderNodeTexGradient")
    rad.gradient_type = "RADIAL"
    g.l.new(swz.outputs[0], rad.inputs["Vector"])
    ang = rad.outputs["Fac"]                       # 0..1 round the axle
    rv = g.n.new("ShaderNodeCombineXYZ")
    g.l.new(sep.outputs["Y"], rv.inputs["X"])
    g.l.new(sep.outputs["Z"], rv.inputs["Y"])
    ln = g.n.new("ShaderNodeVectorMath")
    ln.operation = "LENGTH"
    g.l.new(rv.outputs[0], ln.inputs[0])
    radius = ln.outputs["Value"]
    ax = g.math("ABSOLUTE", sep.outputs["X"])
    # tread: zig-zag blocks = fract(angle*N + |x|*k), plus a centre groove
    zig = g.math("FRACT", g.math("ADD", g.math("MULTIPLY", ang, 36.0), g.math("MULTIPLY", ax, 1.4)))
    groove = g.math("MAXIMUM", g.mr(zig, 0.12, 0.08), g.mr(ax, 0.06, 0.03))
    on_tread = g.mr(radius, tr - 0.2, tr - 0.04)
    tread = g.math("MULTIPLY", groove, on_tread, True)
    # sidewall lettering: blocky glyphs in a ring band on both sides
    gl = g.n.new("ShaderNodeCombineXYZ")
    g.l.new(g.math("MULTIPLY", ang, 90.0), gl.inputs["X"])
    g.l.new(g.math("MULTIPLY", radius, 14.0), gl.inputs["Y"])
    glyph_noise = g.noise(1.6, 0.0, vec=gl.outputs[0], rough=0.0)
    glyph = g.mr(glyph_noise, 0.52, 0.56)
    band = g.math("MULTIPLY", g.mr(radius, tr * 0.7, tr * 0.72), g.mr(radius, tr * 0.86, tr * 0.84), True)
    side = g.mr(ax, half_w - 0.2, half_w - 0.1)
    # only half the ring carries text, like a brand name
    text_arc = g.mr(g.math("FRACT", g.math("MULTIPLY", ang, 2.0)), 0.55, 0.5)
    letters = g.math("MULTIPLY", g.math("MULTIPLY", glyph, band, True), g.math("MULTIPLY", side, text_arc, True), True)
    height = g.math("SUBTRACT", g.math("MULTIPLY", letters, 0.8), tread)
    col = g.mixc(letters, (0.9, 0.9, 0.9), (1.0, 1.0, 1.0))
    col = g.mixc(tread, col, (0.7, 0.7, 0.7))
    rough = g.mixf(letters, 0.86, 0.7)
    return col, rough, 0.0, height, 0.35


# ------------------------------------------------------------------------------ baking
def _find_eevee():
    for e in ("BLENDER_EEVEE", "BLENDER_EEVEE_NEXT"):
        try:
            bpy.context.scene.render.engine = e
            return e
        except TypeError:
            continue
    return "BLENDER_WORKBENCH"


def unwrap(objs):
    bpy.ops.object.select_all(action="DESELECT")
    for o in objs:
        o.select_set(True)
        if not o.data.uv_layers:
            o.data.uv_layers.new(name="UVMap")
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.mode_set(mode="EDIT")
    bpy.ops.mesh.select_all(action="SELECT")
    bpy.ops.uv.smart_project(angle_limit=math.radians(60), island_margin=0.004,
                             area_weight=0.0, correct_aspect=True, scale_to_bounds=False)
    try:
        bpy.ops.uv.pack_islands(rotate=True, margin=0.006)
    except TypeError:
        bpy.ops.uv.pack_islands(margin=0.006)
    bpy.ops.object.mode_set(mode="OBJECT")


def bake_asset(name, objs, size, out_dir, samples=12):
    """Bake the 4 maps for every textured object. Returns {map: path} and the textured objs."""
    tex_objs = [o for o in objs if surface_of(o)]
    if not tex_objs:
        return {}, []
    unwrap(tex_objs)
    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.device = "CPU"
    scene.cycles.samples = samples
    scene.render.bake.margin = 6
    scene.render.bake.use_clear = True
    images = {}
    for m in MAPS:
        img = bpy.data.images.new(f"{name}_{m}", size, size, alpha=False)
        img.colorspace_settings.name = "sRGB" if m == "ColorMap" else "Non-Color"
        images[m] = img

    # one bake material per object holding the procedural surface
    sockets = {}
    for o in tex_objs:
        mat = bpy.data.materials.new(f"bake_{o.name}")
        mat.use_nodes = True
        g = G(mat)
        col, rough, metal, height, strength = build_surface(g, surface_of(o), o)
        bump = g.node("ShaderNodeBump", Strength=strength, Distance=0.03)
        g.set(bump, "Height", height)
        bsdf = g.node("ShaderNodeBsdfPrincipled")
        g.l.new(bump.outputs["Normal"], bsdf.inputs["Normal"])
        emit = g.node("ShaderNodeEmission", Strength=1.0)
        out = g.n.new("ShaderNodeOutputMaterial")
        imgnode = g.n.new("ShaderNodeTexImage")
        g.n.active = imgnode
        o.data.materials.clear()
        o.data.materials.append(mat)
        sockets[o.name] = dict(g=g, col=col, rough=rough, metal=metal, bsdf=bsdf, emit=emit, out=out, img=imgnode)

    bpy.ops.object.select_all(action="DESELECT")
    for o in tex_objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = tex_objs[0]

    def wire(map_name):
        for o in tex_objs:
            s = sockets[o.name]
            g = s["g"]
            s["img"].image = images[map_name]
            for link in list(s["out"].inputs["Surface"].links):
                g.l.remove(link)
            for link in list(s["emit"].inputs["Color"].links):
                g.l.remove(link)
            if map_name == "NormalMap":
                g.l.new(s["bsdf"].outputs[0], s["out"].inputs["Surface"])
                continue
            src = {"ColorMap": s["col"], "RoughnessMap": s["rough"], "MetalnessMap": s["metal"]}[map_name]
            if hasattr(src, "is_output"):
                g.l.new(src, s["emit"].inputs["Color"])
            else:
                s["emit"].inputs["Color"].default_value = (src, src, src, 1.0)
            g.l.new(s["emit"].outputs[0], s["out"].inputs["Surface"])

    for m in MAPS:
        wire(m)
        if m == "NormalMap":
            bpy.ops.object.bake(type="NORMAL", normal_space="TANGENT", normal_r="POS_X",
                                normal_g="POS_Y", normal_b="POS_Z", use_clear=True, margin=6)
        else:
            bpy.ops.object.bake(type="EMIT", use_clear=True, margin=6)

    os.makedirs(out_dir, exist_ok=True)
    paths = {}
    for m, img in images.items():
        p = os.path.join(out_dir, f"{name}_{m}.png")
        img.filepath_raw = p
        img.file_format = "PNG"
        img.save()
        paths[m] = p
    for o in tex_objs:
        o["surfaceAppearance"] = True
    return paths, tex_objs


def apply_final_materials(objs, images, tint_preview):
    """Export material (maps wired straight into a Principled BSDF) or preview material
    (ColorMap multiplied by the mesh tint, as SurfaceAppearance.Color does in Roblox)."""
    for o in objs:
        rgb = [(c / 255.0) for c in o["rgb"]]
        lin = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb]
        mat = bpy.data.materials.new(f"{o.name}_{'preview' if tint_preview else 'export'}")
        mat.use_nodes = True
        nt = mat.node_tree
        bsdf = nt.nodes.get("Principled BSDF")
        textured = o.get("surfaceAppearance") and images
        if textured:
            def img(m, non_color):
                n = nt.nodes.new("ShaderNodeTexImage")
                n.image = images[m]
                if non_color:
                    n.image.colorspace_settings.name = "Non-Color"
                return n
            c = img("ColorMap", False)
            if tint_preview:
                mix = nt.nodes.new("ShaderNodeMix")
                mix.data_type = "RGBA"
                mix.blend_type = "MULTIPLY"
                mix.inputs["Factor"].default_value = 1.0
                [s for s in mix.inputs if s.identifier == "B_Color"][0].default_value = (*lin, 1)
                nt.links.new(c.outputs["Color"], [s for s in mix.inputs if s.identifier == "A_Color"][0])
                nt.links.new([s for s in mix.outputs if s.identifier == "Result_Color"][0], bsdf.inputs["Base Color"])
            else:
                nt.links.new(c.outputs["Color"], bsdf.inputs["Base Color"])
            nt.links.new(img("RoughnessMap", True).outputs["Color"], bsdf.inputs["Roughness"])
            nt.links.new(img("MetalnessMap", True).outputs["Color"], bsdf.inputs["Metallic"])
            nm = nt.nodes.new("ShaderNodeNormalMap")
            nt.links.new(img("NormalMap", True).outputs["Color"], nm.inputs["Color"])
            nt.links.new(nm.outputs["Normal"], bsdf.inputs["Normal"])
        else:
            bsdf.inputs["Base Color"].default_value = (*lin, 1)
            bsdf.inputs["Roughness"].default_value = 0.4
            if o["role"] == "Light":
                bsdf.inputs["Emission Color"].default_value = (*lin, 1)
                bsdf.inputs["Emission Strength"].default_value = 2.0
            if o["role"] == "Glass":
                bsdf.inputs["Alpha"].default_value = 1 - float(o["transparency"])
                bsdf.inputs["Roughness"].default_value = 0.05
                for attr, val in (("surface_render_method", "BLENDED"), ("blend_method", "BLEND")):
                    if hasattr(mat, attr):
                        try:
                            setattr(mat, attr, val)
                        except Exception:
                            pass
        mat.diffuse_color = (*lin, 1 - float(o["transparency"]))
        o.data.materials.clear()
        o.data.materials.append(mat)


def load_images(paths):
    out = {}
    for m, p in paths.items():
        img = bpy.data.images.load(p, check_existing=True)
        img.colorspace_settings.name = "sRGB" if m == "ColorMap" else "Non-Color"
        out[m] = img
    return out
