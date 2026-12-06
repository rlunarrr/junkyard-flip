"""Garage build pieces (port of src/shared/Models/PieceBuilders.luau), v3 style.

Contract: pivot = bottom centre on the floor (y = 0 is the floor); the Root box of def.Size
is centred at (0, Size.Y/2, 0). Front faces -Z; walls run along X with thickness along Z;
Wall-layer pieces (tube_light, neon_sign, poster) have their back on +Z. Every mesh stays
inside the size box and the meshes together span it exactly (the game stretches the mesh
bounds to def.Size). Paint role = surfaces the paint tool may recolour (never glass, neon,
rubber). Light-emitting surfaces are separate untextured Light meshes; text surfaces are
flat meshes named SignFace.
"""

import math

from kit import AXIS_Y, AXIS_Z, CF, IDENTITY, V, Angles, Asset, BRANDS, seeded

SIZES = {
    "wall_4": (4, 10, 1), "wall_8": (8, 10, 1), "wall_16": (16, 10, 1), "wall_door": (8, 10, 1),
    "wall_window": (8, 10, 1), "door_roller": (16, 10, 1), "pillar": (1, 10, 1),
    "wall_brick_8": (8, 10, 1), "wall_glass_8": (8, 10, 1), "floor_concrete": (8, 0.2, 8),
    "floor_epoxy": (8, 0.2, 8), "workbench": (8, 4, 3), "compressor": (3, 4, 3),
    "tyre_machine": (4, 5, 4), "shelf": (8, 8, 2), "rack": (12, 10, 3), "container": (20, 9, 8),
    "lamp_floor": (2, 8, 2), "tube_light": (6, 1, 1), "neon_sign": (8, 3, 0.5), "spotlight": (2, 3, 2),
    "fence_8": (8, 5, 0.5), "gate_16": (16, 5, 0.5), "driveway": (16, 0.2, 16), "sign_post": (6, 8, 1),
    "display_platform": (16, 1, 20), "rope_barrier": (8, 3, 0.5), "poster": (4, 5, 0.5),
    "plant": (2, 4, 2), "tool_chest": (4, 4, 2), "radio": (2, 2, 1), "sofa": (8, 3, 3),
    "vending": (4, 7, 3),
}

BOX_COLORS = [BRANDS["Vortex"], BRANDS["Kestrel"], BRANDS["Bolt & Co"], BRANDS["Nordlys"], "Wood"]


class Ctx:
    def __init__(self, A, size):
        self.A = A
        self.X, self.Y, self.Z = size
        self.hx, self.hz = self.X / 2, self.Z / 2

    def S(self, mesh, x0, x1, y0, y1, z0, z1, color, material=None, role=None, bevel=None):
        self.A.span(mesh, IDENTITY, x0, x1, y0, y1, z0, z1, color, material, role, bevel=bevel)


def _asset(name):
    W, H, D = SIZES[name]
    A = Asset(name, f"bottom centre on the floor; Root box {W}x{H}x{D} centred at (0, {H / 2}, 0), front -Z")
    A.extra["root"] = {"size": [W, H, D], "center": [0, H / 2, 0]}
    A.segments = 2
    A.small_segments = 1
    return A, Ctx(A, (W, H, D))


def _light_structure(A):
    """Walls and floors: one-segment chamfers, very light."""
    A.segments = 1
    A.bevel = 0.06


# ------------------------------------------------------------------------------ structure
def _plain_wall(c, color, material, mesh="Wall"):
    c.S(mesh, -c.hx, c.hx, 0.3, c.Y - 0.3, -c.hz + 0.05, c.hz - 0.05, color, material, "Paint")
    c.S("Skirting", -c.hx, c.hx, 0, 0.3, -c.hz, c.hz, "ConcreteDark", "Concrete")
    c.S("Cap", -c.hx, c.hx, c.Y - 0.3, c.Y, -c.hz, c.hz, "ConcreteDark", "Concrete")


def wall_n(name):
    def build():
        A, c = _asset(name)
        _light_structure(A)
        _plain_wall(c, "Concrete", "Concrete")
        if name == "wall_16":
            for x in range(-int(c.hx) + 8, int(c.hx), 8):
                c.S("Joint", x - 0.06, x + 0.06, 0.3, c.Y - 0.3, -c.hz + 0.02, c.hz - 0.02, "ConcreteDark", "Concrete", bevel=0)
        return A
    return build


def wall_brick_8():
    A, c = _asset("wall_brick_8")
    _light_structure(A)
    _plain_wall(c, (160, 80, 60), "Brick", mesh="Brick")
    return A


def pillar():
    A, c = _asset("pillar")
    _light_structure(A)
    c.S("Pillar", -c.hx + 0.05, c.hx - 0.05, 0.3, c.Y - 0.3, -c.hz + 0.05, c.hz - 0.05, "Concrete", "Concrete", "Paint")
    c.S("Base", -c.hx, c.hx, 0, 0.3, -c.hz, c.hz, "ConcreteDark", "Concrete")
    c.S("Cap", -c.hx, c.hx, c.Y - 0.3, c.Y, -c.hz, c.hz, "ConcreteDark", "Concrete")
    for i in range(4):
        a, b = 0.3 + 2.0 * i / 4, 0.3 + 2.0 * (i + 1) / 4
        c.S("Hazard_Yellow" if i % 2 == 0 else "Hazard_Black", -c.hx + 0.05, c.hx - 0.05, a, b, -c.hz, -c.hz + 0.06,
            "Safety" if i % 2 == 0 else "SafetyBlack", bevel=0)
    return A


def wall_door():
    A, c = _asset("wall_door")
    _light_structure(A)
    door, top = min(4, c.X - 2) / 2, min(8, c.Y - 1)
    for x0, x1 in ((-c.hx, -door - 0.2), (door + 0.2, c.hx)):
        c.S("Wall", x0, x1, 0.3, c.Y, -c.hz + 0.05, c.hz - 0.05, "Concrete", "Concrete", "Paint")
        c.S("Skirting", x0, x1, 0, 0.3, -c.hz, c.hz, "ConcreteDark", "Concrete", bevel=0)
    c.S("Wall", -door - 0.2, door + 0.2, top + 0.2, c.Y, -c.hz + 0.05, c.hz - 0.05, "Concrete", "Concrete", "Paint")
    c.S("DoorFrame", -door - 0.2, -door, 0, top + 0.2, -c.hz, c.hz, "SteelDark", "Metal", bevel=0)
    c.S("DoorFrame", door, door + 0.2, 0, top + 0.2, -c.hz, c.hz, "SteelDark", "Metal", bevel=0)
    c.S("DoorFrame", -door, door, top, top + 0.2, -c.hz, c.hz, "SteelDark", "Metal", bevel=0)
    # closed wooden door with a window (leaf around the window as four boxes)
    wx0, wx1, wy0, wy1 = -0.6, 0.6, top * 0.75 - 0.7, top * 0.75 + 0.7
    for (x0, x1, y0, y1) in ((-door, door, 0.02, wy0), (-door, door, wy1, top), (-door, wx0, wy0, wy1), (wx1, door, wy0, wy1)):
        c.S("DoorLeaf", x0, x1, y0, y1, -0.12, 0.12, "Wood", "WoodPlanks", "Paint", bevel=0)
    c.S("DoorWindow", wx0, wx1, wy0, wy1, -0.04, 0.04, "Glass", "Glass", "Glass", bevel=0)
    c.S("DoorHandle", door - 0.75, door - 0.3, top * 0.45, top * 0.45 + 0.15, -0.3, 0.3, "Chrome", "Metal", bevel=0)
    return A


def wall_window():
    A, c = _asset("wall_window")
    _light_structure(A)
    w, y0, y1 = min(5, c.X - 2) / 2, 3.5, min(7.5, c.Y - 1)
    c.S("Wall", -c.hx, c.hx, 0.3, y0, -c.hz + 0.05, c.hz - 0.05, "Concrete", "Concrete", "Paint")
    c.S("Wall", -c.hx, c.hx, y1, c.Y, -c.hz + 0.05, c.hz - 0.05, "Concrete", "Concrete", "Paint")
    c.S("Wall", -c.hx, -w, y0, y1, -c.hz + 0.05, c.hz - 0.05, "Concrete", "Concrete", "Paint")
    c.S("Wall", w, c.hx, y0, y1, -c.hz + 0.05, c.hz - 0.05, "Concrete", "Concrete", "Paint")
    c.S("Skirting", -c.hx, c.hx, 0, 0.3, -c.hz, c.hz, "ConcreteDark", "Concrete")
    c.S("Sill", -w - 0.3, w + 0.3, y0 - 0.2, y0, -c.hz, c.hz, "ConcreteDark", "Concrete", bevel=0)
    c.S("Glass", -w, w, y0, y1, -0.05, 0.05, "Glass", "Glass", "Glass", bevel=0)
    c.S("WindowFrame", -0.08, 0.08, y0, y1, -0.12, 0.12, "SteelDark", "Metal", bevel=0)
    c.S("WindowFrame", -w, w, (y0 + y1) / 2 - 0.08, (y0 + y1) / 2 + 0.08, -0.12, 0.12, "SteelDark", "Metal", bevel=0)
    return A


def wall_glass_8():
    A, c = _asset("wall_glass_8")
    _light_structure(A)
    c.S("Frame", -c.hx, c.hx, 0, 0.4, -c.hz, c.hz, "SteelDark", "Metal", "Paint")
    c.S("Frame", -c.hx, c.hx, c.Y - 0.4, c.Y, -c.hz, c.hz, "SteelDark", "Metal", "Paint")
    panes = max(1, int(c.X // 2.7))
    for i in range(panes + 1):
        x = -c.hx + i * c.X / panes
        c.S("Frame", max(-c.hx, x - 0.12), min(c.hx, x + 0.12), 0.4, c.Y - 0.4, -c.hz + 0.2, c.hz - 0.2, "SteelDark", "Metal", "Paint")
    c.S("Glass", -c.hx + 0.1, c.hx - 0.1, 0.4, c.Y - 0.4, -0.06, 0.06, "Glass", "Glass", "Glass", bevel=0)
    return A


def door_roller():
    A, c = _asset("door_roller")
    _light_structure(A)
    for x0, x1 in ((-c.hx, -c.hx + 0.6), (c.hx - 0.6, c.hx)):
        c.S("Posts", x0, x1, 0, c.Y - 1.0, -c.hz, c.hz, "SteelDark", "Metal", bevel=0)
        for i in range(6):
            a, b = 2.4 * i / 6, 2.4 * (i + 1) / 6
            c.S("Hazard_Yellow" if i % 2 == 0 else "Hazard_Black", x0 + 0.02, x1 - 0.02, a, b, -c.hz - 0.0, -c.hz + 0.04,
                "Safety" if i % 2 == 0 else "SafetyBlack", bevel=0)
    A.cylinder("RollHousing", c.X, 1.0, CF(0, c.Y - 0.5, 0), "SteelDark", "Metal", segs=12, bevel=0)
    # half open: rounded slats, alternating shade read as corrugation
    bottom = max(c.Y * 0.45, 4.2)
    y, i = c.Y - 1.2, 0
    while y - 0.5 >= bottom:
        c.S("Slats" if i % 2 == 0 else "Slats_Dark", -c.hx + 0.6, c.hx - 0.6, y - 0.5, y - 0.03, -0.15, 0.15,
            "Steel" if i % 2 == 0 else (141, 146, 154), "Metal", "Paint", bevel=0)
        y -= 0.5
        i += 1
    c.S("BottomBar", -c.hx + 0.6, c.hx - 0.6, y - 0.3, y, -0.2, 0.2, "SteelDark", "Metal", bevel=0.05)
    c.S("Handle", -0.6, 0.6, y - 0.25, y - 0.1, -0.35, -0.2, "Chrome", "Metal", bevel=0)
    return A


def _floor(name, color, material, lines):
    A, c = _asset(name)
    _light_structure(A)
    top = c.Y - (0.006 if lines else 0)
    c.S("Slab", -c.hx, c.hx, 0, top, -c.hz, c.hz, color, material, "Paint", bevel=0.04)
    for (x0, x1, z0, z1) in lines:
        c.S("Lines", x0, x1, top, c.Y, z0, z1, "Safety", bevel=0)
    return A


def floor_concrete():
    return _floor("floor_concrete", "Concrete", "Concrete", [])


def floor_epoxy():
    hx = hz = 4
    return _floor("floor_epoxy", (70, 90, 120), "SmoothPlastic",
                  [(-hx, hx, -hz + 0.2, -hz + 0.5), (-hx, hx, hz - 0.5, hz - 0.2)])


def driveway():
    A, c = _asset("driveway")
    _light_structure(A)
    top = c.Y - 0.006
    c.S("Asphalt", -c.hx, c.hx, 0, top, -c.hz, c.hz, (60, 60, 66), "Asphalt", "Paint", bevel=0.04)
    for s in (-1, 1):
        c.S("EdgeLines", s * (c.hx - 0.6) - 0.15, s * (c.hx - 0.6) + 0.15, top, c.Y, -c.hz, c.hz, "White", bevel=0)
    z = -c.hz + 1
    while z <= c.hz - 2:
        c.S("CentreDashes", -0.12, 0.12, top, c.Y, z, z + 1.5, "Safety", bevel=0)
        z += 3
    return A


# ------------------------------------------------------------------------------ work
def workbench():
    A, c = _asset("workbench")
    top = c.Y - 0.5
    A.roundBox("Top", (c.X, 0.35, c.Z), CF(0, top - 0.175, 0), "Wood", "WoodPlanks", "Paint", 0.1)
    for sx in (-1, 1):
        for sz in (-1, 1):
            x, z = sx * (c.hx - 0.25), sz * (c.hz - 0.25)
            c.S("Legs", x - 0.2, x + 0.2, 0, top - 0.35, z - 0.2, z + 0.2, "WoodDark", "Wood")
    c.S("Shelf", -c.hx + 0.2, c.hx - 0.2, 0.6, 0.8, -c.hz + 0.2, c.hz - 0.2, "WoodDark", "WoodPlanks")
    A.ring("Tyre", CF(-c.hx + 1.3, 1.1, 0) @ AXIS_Y, 1.6, 0.45, 0.6, 16, "Rubber", None, "Rubber")
    A.roundBox("Toolbox", (1.5, 0.4, 0.8), CF(1.25, top + 0.2, -0.1), "ToolRed", "Metal", None, 0.08)
    A.beam("Toolbox_Handle", IDENTITY, V(0.8, top + 0.45, -0.1), V(1.7, top + 0.45, -0.1), 0.08, "Chrome", "Metal", None, True)
    # a wrench and a part so the bench reads as used; the vice reaches the box top
    A.box("Wrench", (1.2, 0.06, 0.18), CF(-1.4, top + 0.03, -0.6) @ Angles(0, 0.3, 0), "Chrome", "Metal", bevel=0)
    A.span("Vice", IDENTITY, -c.hx + 0.3, -c.hx + 1.1, top, c.Y, -c.hz + 0.1, -c.hz + 0.9, "FadedBlue", "Metal")
    return A


def compressor():
    A, c = _asset("compressor")
    r = min(c.X, c.Z) / 2 - 0.25
    th = c.Y - 1.4
    A.lathe("Tank", [(0, 0.4), (r - 0.25, 0.4), (r, 0.55), (r, 0.4 + th - 0.15), (r - 0.25, 0.4 + th), (0, 0.4 + th)],
            AXIS_Y, "ToolRed", "Metal", "Paint", segs=20)
    A.roundBox("Motor", (1.6, 1.0, 1.0), CF(0, c.Y - 0.5, 0), "SteelDark", "Metal", None, 0.15)
    for s in (-1, 1):
        A.beam("PushHandle", IDENTITY, V(s * 0.6, 2.6, c.hz - 0.06), V(s * 0.6, 3.3, c.hz - 0.06), 0.12, "SteelDark", "Metal", None, True)
    A.beam("PushHandle", IDENTITY, V(-0.6, 3.3, c.hz - 0.06), V(0.6, 3.3, c.hz - 0.06), 0.12, "SteelDark", "Metal", None, True)
    A.cylinder("Gauge", 0.1, 0.45, CF(0.5, c.Y - 0.55, -0.55) @ AXIS_Z, "White", segs=12)
    for s in (-1, 1):
        A.lathe("Wheels", [(0.2, -0.12), (0.4, -0.12), (0.4, 0.12), (0.2, 0.12)], CF(s * (c.hx - 0.12), 0.4, 0.5),
                "Rubber", None, "Rubber", segs=14, closed=True)
    A.ring("HoseCoil", CF(0.6, 1.6, -c.hz + 0.15) @ AXIS_Z, 1.1, 0.15, 0.3, 12, "Indicator")
    A.span("Feet", IDENTITY, -0.8, 0.8, 0, 0.4, -c.hz, -c.hz + 0.4, "SteelDark", "Metal", "Metal")
    return A


def tyre_machine():
    A, c = _asset("tyre_machine")
    col = (40, 90, 160)
    A.roundBox("Base", (c.X - 0.6, 2.2, c.Z - 0.9), CF(0, 1.1, 0.15), col, "Metal", "Paint", 0.2)
    A.cylinder("Turntable", 0.25, 2.6, CF(0, 2.35, -0.2) @ AXIS_Y, "SteelDark", "Metal", segs=20)
    A.lathe("Tyre", [(0.75, -0.45), (1.05, -0.45), (1.2, -0.25), (1.2, 0.25), (1.05, 0.45), (0.75, 0.45)],
            CF(0, 2.95, -0.2) @ AXIS_Y, "Rubber", None, "Rubber", segs=20, closed=True)
    A.cylinder("Rim", 0.95, 1.5, CF(0, 2.95, -0.2) @ AXIS_Y, "Chrome", "Metal", segs=18)
    c.S("Column", -0.35, 0.35, 2.2, c.Y - 0.2, c.hz - 1.0, c.hz - 0.3, col, "Metal", "Paint")
    c.S("Arm", -0.2, 0.2, c.Y - 0.7, c.Y, -0.2, c.hz - 0.2, "SteelDark", "Metal")
    c.S("Arm", -0.25, 0.25, 3.5, c.Y - 0.7, -0.4, 0, "SteelDark", "Metal")
    for i in range(3):
        c.S("Pedals", -0.9 + i * 0.7, -0.5 + i * 0.7, 0, 0.2, -c.hz, -c.hz + 0.6, "SafetyBlack", "Metal", bevel=0.03)
    A.span("Base_Foot", IDENTITY, -c.hx, c.hx, 0, 0.15, -c.hz + 0.6, c.hz, "SteelDark", "Metal", "Metal")
    return A


# ------------------------------------------------------------------------------ storage
def _shelving(name, levels, upright, beam):
    A, c = _asset(name)
    rng = seeded(len(name) + levels)
    for sx in (-1, 1):
        for sz in (-1, 1):
            x, z = sx * (c.hx - 0.15), sz * (c.hz - 0.15)
            c.S("Uprights", x - 0.15, x + 0.15, 0, c.Y, z - 0.15, z + 0.15, upright, "Metal")
    for i in range(levels):
        y = 0.4 + i * (c.Y - 0.6) / levels
        c.S("Decks", -c.hx + 0.3, c.hx - 0.3, y, y + 0.12, -c.hz + 0.2, c.hz - 0.2, "Steel", "DiamondPlate", bevel=0)
        for sz in (-1, 1):
            c.S("Beams", -c.hx + 0.3, c.hx - 0.3, y, y + 0.3, sz * (c.hz - 0.1) - 0.1, sz * (c.hz - 0.1) + 0.1, beam, "Metal", "Paint", bevel=0.04)
        x = -c.hx + 0.5
        while x < c.hx - 1.2:
            w = rng.uniform(0.8, 1.6)
            h = min(rng.uniform(0.6, 1.2), (c.Y - 0.6) / levels - 0.4)
            if rng.random() < 0.75 and x + w < c.hx - 0.4:
                col = rng.choice(BOX_COLORS)
                A.roundBox(f"Boxes_{['Red', 'Teal', 'Yellow', 'White', 'Card'][BOX_COLORS.index(col)]}",
                           (w, h, c.Z - 0.7), CF(x + w / 2, y + 0.12 + h / 2, 0), col, None, None, 0.06)
            x += w + 0.25
    c.S("Uprights", -c.hx + 0.3, c.hx - 0.3, c.Y - 0.12, c.Y, -c.hz + 0.05, -c.hz + 0.15, upright, "Metal", bevel=0)
    return A


def shelf():
    return _shelving("shelf", 4, "SteelDark", "Steel")


def rack():
    return _shelving("rack", 3, (40, 70, 140), (210, 110, 40))


def container():
    A, c = _asset("container")
    A.segments = 1
    col = (60, 110, 80)
    c.S("Shell", -c.hx + 0.1, c.hx - 0.1, 0.1, c.Y - 0.1, -c.hz + 0.15, c.hz - 0.15, col, "CorrodedMetal", "Paint", bevel=0.04)
    # corrugation: trapezoid ribs on both long sides (one prism each, extruded along y)
    x = -c.hx + 0.9
    while x < c.hx - 0.9:
        for sz in (-1, 1):
            z0, z1 = sz * (c.hz - 0.15), sz * c.hz
            A.prism_xz("Ribs", [(x - 0.22, z0), (x + 0.22, z0), (x + 0.12, z1), (x - 0.12, z1)], 0.3, c.Y - 0.3,
                       col, "CorrodedMetal", "Paint", bevel=0)
        x += 0.8
    for sx in (-1, 1):
        for sz in (-1, 1):
            for y in (0, c.Y - 0.5):
                c.S("CornerCastings", sx * c.hx - sx * 0.5, sx * c.hx, y, y + 0.5, sz * c.hz - sz * 0.5, sz * c.hz, "SteelDark", "Metal", bevel=0.04)
    # door end on -X: two leaves, lock bars, hinges
    c.S("Doors", -c.hx, -c.hx + 0.1, 0.4, c.Y - 0.4, -c.hz + 0.5, -0.03, col, "CorrodedMetal", "Paint", bevel=0)
    c.S("Doors", -c.hx, -c.hx + 0.1, 0.4, c.Y - 0.4, 0.03, c.hz - 0.5, col, "CorrodedMetal", "Paint", bevel=0)
    for sz in (-1, 1):
        for off in (0.25, 0.65):
            z = sz * c.hz * off
            A.cylinder("LockBars", c.Y - 1.2, 0.16, CF(-c.hx + 0.08, c.Y / 2, z) @ AXIS_Y, "Steel", "Metal", "Metal", segs=8)
    return A


# ------------------------------------------------------------------------------ lighting
def lamp_floor():
    A, c = _asset("lamp_floor")
    for i in range(4):
        a = i / 4 * 2 * math.pi
        A.beam("Stand", IDENTITY, V(math.cos(a) * (c.hx - 0.05), 0.03, math.sin(a) * (c.hz - 0.05)), V(0, 2.2, 0), 0.12, "SteelDark", "Metal", None, True)
    A.cylinder("Stand", c.Y - 3.0, 0.16, CF(0, (c.Y - 3.0) / 2 + 2.2, 0) @ AXIS_Y, "SteelDark", "Metal", segs=8)
    head = CF(0, c.Y - 0.47, -0.1) @ Angles(math.radians(-15), 0, 0)
    A.roundBox("LampHead", (1.4, 0.9, 0.45), head, "Safety", "Metal", "Paint", 0.15)
    A.box("Lens", (1.2, 0.7, 0.06), head @ CF(0, 0, -0.24), "WorkLight", "Neon", "Light", bevel=0)
    return A


def tube_light():
    A, c = _asset("tube_light")
    c.S("Bracket", -c.hx + 0.3, c.hx - 0.3, c.Y * 0.3, c.Y * 0.7, c.hz - 0.2, c.hz, "Steel", "Metal", bevel=0.03)
    A.cylinder("Tube", c.X - 0.6, 0.45, CF(0, c.Y / 2, -0.05), (240, 240, 255), "Neon", "Light", segs=12, bevel=0)
    for x0, x1 in ((-c.hx, -c.hx + 0.3), (c.hx - 0.3, c.hx)):
        c.S("EndCaps", x0, x1, 0, c.Y, -c.hz, c.hz, "SteelDark", "Metal", bevel=0.04)
    return A


def neon_sign():
    A, c = _asset("neon_sign")
    c.S("Backboard", -c.hx, c.hx, 0, c.Y, c.hz - 0.15, c.hz, "SafetyBlack", None, None, bevel=0.03)
    c.S("SignFace", -c.hx + 0.35, c.hx - 0.35, 0.35, c.Y - 0.35, c.hz - 0.17, c.hz - 0.15, "SafetyBlack", None, None, bevel=0)
    neon = (255, 60, 160)
    for y in (0.15, c.Y - 0.15):
        A.beam("NeonTube", IDENTITY, V(-c.hx + 0.15, y, -c.hz + 0.07), V(c.hx - 0.15, y, -c.hz + 0.07), 0.14, neon, "Neon", "Light", True)
    for x in (-c.hx + 0.15, c.hx - 0.15):
        A.beam("NeonTube", IDENTITY, V(x, 0.08, -c.hz + 0.07), V(x, c.Y - 0.08, -c.hz + 0.07), 0.14, neon, "Neon", "Light", True)
    for x in (-c.hx + 1, 0, c.hx - 1):
        A.span("Standoffs", IDENTITY, x - 0.06, x + 0.06, c.Y - 0.22, c.Y - 0.08, -c.hz + 0.05, c.hz - 0.15, "Steel", "Metal", None, bevel=0)
    return A


def spotlight():
    A, c = _asset("spotlight")
    A.cylinder("Base", 0.2, min(c.X, c.Z), CF(0, 0.1, 0) @ AXIS_Y, "SteelDark", "Metal", segs=16)
    A.cylinder("Base", c.Y - 1.5, 0.2, CF(0, (c.Y - 1.5) / 2 + 0.2, 0) @ AXIS_Y, "SteelDark", "Metal", segs=8)
    can = CF(0, c.Y - 0.655, 0) @ Angles(math.radians(-35), 0, 0)
    A.lathe("Can", [(0, 0.45), (0.3, 0.5), (0.45, 0.4), (0.48, -0.45), (0.42, -0.5)], can @ AXIS_Z,
            "Black", "Metal", "Paint", segs=16)
    A.cylinder("Lens", 0.04, 0.8, can @ CF(0, 0, -0.5) @ AXIS_Z, "WorkLight", "Neon", "Light", segs=16, bevel=0)
    A.beam("Base", IDENTITY, V(-0.55, c.Y - 1.3, 0), V(-0.55, c.Y - 0.62, 0), 0.1, "SteelDark", "Metal")
    A.beam("Base", IDENTITY, V(0.55, c.Y - 1.3, 0), V(0.55, c.Y - 0.62, 0), 0.1, "SteelDark", "Metal")
    A.beam("Base", IDENTITY, V(-0.55, c.Y - 1.3, 0), V(0.55, c.Y - 1.3, 0), 0.1, "SteelDark", "Metal")
    return A


# ------------------------------------------------------------------------------ outdoor
def fence_8():
    A, c = _asset("fence_8")
    for x0, x1 in ((-c.hx, -c.hx + 0.3), (c.hx - 0.3, c.hx)):
        c.S("Posts", x0, x1, 0, c.Y, -c.hz, c.hz, "SteelDark", "Metal")
    # corrugated sheet as a zig-zag prism (one mesh, cheap)
    pts_f, pts_b, x, k = [], [], -c.hx + 0.3, 0
    while x <= c.hx - 0.3 + 1e-6:
        dz = 0.08 if k % 2 == 0 else -0.08
        pts_f.append((x, dz - 0.04))
        pts_b.append((x, dz + 0.04))
        x += 0.25
        k += 1
    A.prism_xz("Sheet", pts_f + list(reversed(pts_b)), 0.2, c.Y - 0.3, "Steel", "Metal", "Paint", bevel=0)
    c.S("TopRail", -c.hx, c.hx, c.Y - 0.3, c.Y, -c.hz + 0.05, c.hz - 0.05, "SteelDark", "Metal")
    return A


def gate_16():
    A, c = _asset("gate_16")
    for x0, x1 in ((-c.hx, -c.hx + 0.5), (c.hx - 0.5, c.hx)):
        c.S("GatePosts", x0, x1, 0, c.Y, -c.hz, c.hz, "SteelDark", "Metal")
    x0, x1 = -c.hx + 0.6, c.hx - 0.6
    c.S("Frame", x0, x1, c.Y - 0.6, c.Y - 0.3, -0.12, 0.12, "Steel", "Metal", "Paint")
    c.S("Frame", x0, x1, 0.3, 0.6, -0.12, 0.12, "Steel", "Metal", "Paint")
    x = x0
    while x <= x1 + 1e-6:
        A.cylinder("Frame", c.Y - 1.2, 0.12, CF(x, c.Y / 2, 0) @ AXIS_Y, "Steel", "Metal", "Paint", segs=6)
        x += 0.8
    A.beam("Frame", IDENTITY, V(x0, 0.6, 0), V(0, c.Y - 0.6, 0), 0.2, "Steel", "Metal", "Paint")
    A.beam("Frame", IDENTITY, V(x1, 0.6, 0), V(0, c.Y - 0.6, 0), 0.2, "Steel", "Metal", "Paint")
    c.S("SignBoard", -1.25, 1.25, c.Y * 0.45 - 0.05, c.Y * 0.45 + 1.25, -0.2, -0.12, "SteelDark", "Metal", bevel=0.03)
    c.S("SignFace", -1.2, 1.2, c.Y * 0.45, c.Y * 0.45 + 1.2, -c.hz, -0.2, "White", bevel=0)
    return A


def sign_post():
    A, c = _asset("sign_post")
    for s in (-1, 1):
        x = s * (c.hx - 0.6)
        A.cylinder("Posts", c.Y - 0.5, 0.4, CF(x, (c.Y - 0.5) / 2, 0.3) @ AXIS_Y, "SteelDark", "Metal", segs=10)
    A.roundBox("Board", (c.X, 3.0, 0.4), CF(0, c.Y - 2.1, 0.1), (40, 40, 60), "Metal", "Paint", 0.12)
    c.S("SignFace", -c.hx + 0.25, c.hx - 0.25, c.Y - 3.35, c.Y - 0.85, -0.12, -0.1, (40, 40, 60), bevel=0)
    c.S("BoardTrim", -c.hx, c.hx, c.Y - 0.65, c.Y - 0.5, -0.1, 0.3, "Safety", "Metal", bevel=0.03)
    for s in (-1, 1):
        A.beam("LampArms", IDENTITY, V(s * c.hx * 0.5, c.Y - 0.5, 0.1), V(s * c.hx * 0.5, c.Y - 0.25, -c.hz + 0.25), 0.08, "SteelDark", "Metal")
        A.box("SignLamps", (0.5, 0.25, 0.4), CF(s * c.hx * 0.5, c.Y - 0.125, -c.hz + 0.2), "WorkLight", "Neon", "Light", bevel=0)
    return A


# ------------------------------------------------------------------------------ showroom
def display_platform():
    A, c = _asset("display_platform")
    A.segments = 1
    c.S("Platform", -c.hx + 0.15, c.hx - 0.15, 0, c.Y - 0.1, -c.hz + 0.15, c.hz - 0.15, (230, 230, 235), "Marble", "Paint", bevel=0.04)
    c.S("Top", -c.hx + 0.3, c.hx - 0.3, c.Y - 0.1, c.Y, -c.hz + 0.3, c.hz - 0.3, (245, 245, 248), "Marble", bevel=0.03)
    for s in (-1, 1):
        c.S("ChromeEdge", -c.hx, c.hx, 0, c.Y - 0.05, s * c.hz - s * 0.15, s * c.hz, "Chrome", "Metal", bevel=0.04)
        c.S("ChromeEdge", s * c.hx - s * 0.15, s * c.hx, 0, c.Y - 0.05, -c.hz + 0.15, c.hz - 0.15, "Chrome", "Metal", bevel=0.04)
    c.S("LedStrip", -c.hx + 0.2, c.hx - 0.2, 0.05, 0.2, -c.hz + 0.15, -c.hz + 0.18, (120, 200, 255), "Neon", "Light", bevel=0)
    return A


def rope_barrier():
    A, c = _asset("rope_barrier")
    h = c.Y - 0.25
    for s in (-1, 1):
        x = s * (c.hx - 0.25)
        A.cylinder("Posts", 0.15, 0.5, CF(x, 0.075, 0) @ AXIS_Y, "Chrome", "Metal", segs=12)
        A.cylinder("Posts", h - 0.2, 0.16, CF(x, h / 2, 0) @ AXIS_Y, "Chrome", "Metal", segs=8)
        A.ball("Posts", 0.5, CF(x, c.Y - 0.25, 0), "Chrome", "Metal")
    sag = V(0, h - 0.9, 0)
    for a, b in ((V(-(c.hx - 0.25), h - 0.3, 0), sag), (sag, V(c.hx - 0.25, h - 0.3, 0))):
        A.beam("Rope", IDENTITY, a, b, 0.14, (180, 30, 40), "Fabric", "Paint", True)
    return A


# ------------------------------------------------------------------------------ decor
def poster():
    A, c = _asset("poster")
    A.segments = 1
    c.S("Frame", -c.hx, c.hx, 0, c.Y, c.hz - 0.1, c.hz, "Black", bevel=0.03)
    c.S("SignFace", -c.hx + 0.15, c.hx - 0.15, 0.15, c.Y - 0.15, c.hz - 0.14, c.hz - 0.1, (230, 200, 120), None, "Paint", bevel=0)
    c.S("Stripe_Red", -c.hx + 0.15, c.hx - 0.15, c.Y * 0.25, c.Y * 0.35, c.hz - 0.16, c.hz - 0.14, BRANDS["Vortex"], bevel=0)
    c.S("Stripe_Yellow", -c.hx + 0.15, c.hx - 0.15, c.Y * 0.38, c.Y * 0.43, c.hz - 0.16, c.hz - 0.14, BRANDS["Bolt & Co"], bevel=0)
    # thin wall-mount spacers so the box depth is filled at the front
    for x in (-c.hx + 0.3, c.hx - 0.3):
        c.S("Frame", x - 0.08, x + 0.08, c.Y - 0.35, c.Y - 0.2, -c.hz, c.hz - 0.1, "Black", bevel=0)
    return A


def plant():
    A, c = _asset("plant")
    pot_h = c.Y * 0.3
    pr = min(c.X, c.Z) * 0.35
    A.lathe("Pot", [(0, 0), (pr * 0.8, 0), (pr, pot_h - 0.12), (pr + 0.06, pot_h - 0.12), (pr + 0.06, pot_h), (pr - 0.08, pot_h), (pr - 0.08, pot_h - 0.04), (0, pot_h - 0.04)],
            IDENTITY @ AXIS_Y, (190, 110, 70), None, "Paint", segs=18)
    A.cylinder("Soil", 0.05, pr * 1.8, CF(0, pot_h - 0.06, 0) @ AXIS_Y, "Dirt", segs=14, bevel=0)
    rng = seeded(5)
    for i in range(8):
        a = i / 8 * 2 * math.pi
        reach = 1.0 if i % 2 == 0 else 0.75
        tip = V(math.cos(a) * (c.hx - 0.06) * reach, c.Y - 0.02 if i == 0 else c.Y * rng.uniform(0.7, 0.95), math.sin(a) * (c.hz - 0.06) * reach)
        mid = V(math.cos(a) * 0.4, pot_h + (tip.y - pot_h) * 0.6, math.sin(a) * 0.4)
        leaf = "Leaves" if i % 2 else "Leaves_Light"
        col = "Grass" if i % 2 else (124, 156, 80)
        A.beam(leaf, IDENTITY, V(0, pot_h - 0.05, 0), mid, 0.3, col, "Grass")
        A.beam(leaf, IDENTITY, mid, tip, 0.22, col, "Grass")
    return A


def tool_chest():
    A, c = _asset("tool_chest")
    A.roundBox("Body", (c.X - 0.2, c.Y - 0.7, c.Z - 0.3), CF(0, (c.Y - 0.7) / 2 + 0.4, 0.05), "ToolRed", "Metal", "Paint", 0.12)
    A.roundBox("Lid", (c.X, 0.3, c.Z - 0.2), CF(0, c.Y - 0.15, 0.05), "SteelDark", "Metal", None, 0.1)
    n = 5
    for i in range(n):
        y = 0.5 + i * (c.Y - 0.9) / n
        c.S("Drawer_Seams", -c.hx + 0.15, c.hx - 0.15, y, y + 0.04, -c.hz + 0.08, -c.hz + 0.12, "Black", bevel=0)
        A.beam("Drawer_Handles", IDENTITY, V(-c.hx + 0.45, y + 0.3, -c.hz + 0.06), V(c.hx - 0.45, y + 0.3, -c.hz + 0.06), 0.08, "Chrome", "Metal", None, True)
    c.S("Drawer_Seams", -0.05, 0.05, 0, 0.02, -c.hz, -c.hz + 0.02, "Black", bevel=0)
    for sx in (-1, 1):
        for sz in (-1, 1):
            A.lathe("Casters", [(0.05, -0.08), (0.2, -0.08), (0.2, 0.08), (0.05, 0.08)], CF(sx * (c.hx - 0.4), 0.2, sz * (c.hz - 0.4)),
                    "Rubber", None, "Rubber", segs=10, closed=True)
    A.cylinder("PushBar", c.X - 0.4, 0.15, CF(0, c.Y - 0.6, c.hz - 0.08), "Chrome", "Metal", segs=8)
    return A


def radio():
    A, c = _asset("radio")
    A.roundBox("Body", (c.X, c.Y * 0.66, c.Z), CF(0, c.Y * 0.33, 0), "Black", None, "Paint", 0.15)
    for s in (-1, 1):
        A.cylinder("Speakers", 0.06, c.Y * 0.42, CF(s * c.X * 0.25, c.Y * 0.33, -c.hz + 0.03) @ AXIS_Z, "SteelDark", "Fabric", segs=16, bevel=0)
    c.S("Dial", -0.15, 0.15, c.Y * 0.4, c.Y * 0.55, -c.hz, -c.hz + 0.06, "Indicator", "Neon", "Light", bevel=0)
    A.beam("Handle", IDENTITY, V(-c.hx * 0.6, c.Y * 0.66, 0), V(-c.hx * 0.6, c.Y * 0.85, 0), 0.1, "Chrome", "Metal", None, True)
    A.beam("Handle", IDENTITY, V(c.hx * 0.6, c.Y * 0.66, 0), V(c.hx * 0.6, c.Y * 0.85, 0), 0.1, "Chrome", "Metal", None, True)
    A.beam("Handle", IDENTITY, V(-c.hx * 0.6, c.Y * 0.85, 0), V(c.hx * 0.6, c.Y * 0.85, 0), 0.12, "Chrome", "Metal", None, True)
    A.beam("Handle", IDENTITY, V(c.hx * 0.75, c.Y * 0.66, 0.1), V(c.hx - 0.03, c.Y - 0.008, 0.2), 0.05, "Chrome", "Metal", None, True)
    return A


def sofa():
    A, c = _asset("sofa")
    col = (110, 70, 50)
    A.roundBox("Base", (c.X - 0.2, 0.8, c.Z - 0.2), CF(0, 0.7, 0), (90, 58, 42), "Fabric", "Paint", 0.15)
    inner = c.X - 1.6
    n = max(1, int(inner // 2.2))
    for i in range(n):
        x0 = -inner / 2 + i * inner / n
        A.roundBox("Cushions", (inner / n - 0.1, 0.5, c.Z - 1.0), CF(x0 + inner / n / 2, 1.35, -0.4), col, "Fabric", "Paint", 0.2)
    A.roundBox("Back", (c.X - 0.2, c.Y - 1.1, 0.8), CF(0, (c.Y + 1.1) / 2, c.hz - 0.4), col, "Fabric", "Paint", 0.25)
    for s in (-1, 1):
        A.roundBox("Arms", (0.75, 1.0, c.Z - 0.2), CF(s * (c.hx - 0.45), 1.6, 0), col, "Fabric", "Paint", 0.3)
    for sx in (-1, 1):
        for sz in (-1, 1):
            x, z = sx * (c.hx - 0.5), sz * (c.hz - 0.4)
            c.S("Feet", x - 0.15, x + 0.15, 0, 0.3, z - 0.15, z + 0.15, "WoodDark", "Wood", bevel=0.03)
    # fill the box edges (cushion/back reach the size box): front lip of the base
    c.S("Base_Front", -c.hx, c.hx, 0.3, 0.45, -c.hz, -c.hz + 0.1, (90, 58, 42), "Fabric", "Paint", bevel=0)
    return A


def vending():
    A, c = _asset("vending")
    col = (200, 40, 60)
    A.roundBox("Cabinet", (c.X, c.Y, c.Z - 0.08), CF(0, c.Y / 2, 0.04), col, None, "Paint", 0.2)
    c.S("Window", -c.hx + 0.3, c.hx * 0.3, 1.6, c.Y - 1.4, -c.hz, -c.hz + 0.08, "Glass", "Glass", "Glass", bevel=0)
    rng = seeded(9)
    names = ["Cans_Red", "Cans_Teal", "Cans_Yellow", "Cans_White", "Cans_Brown"]
    for row in range(4):
        y = 1.8 + row * (c.Y - 3.4) / 4
        for col_i in range(4):
            x = -c.hx + 0.55 + col_i * (c.hx * 1.3 - 0.4) / 4
            k = rng.randrange(5)
            A.cylinder(names[k], 0.5, 0.35, CF(x, y + 0.25, -c.hz + 0.45) @ AXIS_Y, BOX_COLORS[k], "Metal", segs=8)
    c.S("CoinPanel", c.hx * 0.4, c.hx - 0.3, c.Y * 0.45, c.Y * 0.7, -c.hz, -c.hz + 0.08, "SteelDark", "Metal", bevel=0.03)
    c.S("Slot", -c.hx + 0.6, c.hx * 0.2, 0.5, 1.0, -c.hz, -c.hz + 0.08, "Black", bevel=0)
    c.S("SignFace", -c.hx + 0.2, c.hx - 0.2, c.Y - 1.1, c.Y - 0.3, -c.hz, -c.hz + 0.08, "White", "Neon", "Light", bevel=0)
    return A


BUILDERS = {
    "wall_4": wall_n("wall_4"), "wall_8": wall_n("wall_8"), "wall_16": wall_n("wall_16"),
    "wall_door": wall_door, "wall_window": wall_window, "door_roller": door_roller, "pillar": pillar,
    "wall_brick_8": wall_brick_8, "wall_glass_8": wall_glass_8, "floor_concrete": floor_concrete,
    "floor_epoxy": floor_epoxy, "workbench": workbench, "compressor": compressor,
    "tyre_machine": tyre_machine, "shelf": shelf, "rack": rack, "container": container,
    "lamp_floor": lamp_floor, "tube_light": tube_light, "neon_sign": neon_sign, "spotlight": spotlight,
    "fence_8": fence_8, "gate_16": gate_16, "driveway": driveway, "sign_post": sign_post,
    "display_platform": display_platform, "rope_barrier": rope_barrier, "poster": poster, "plant": plant,
    "tool_chest": tool_chest, "radio": radio, "sofa": sofa, "vending": vending,
}
