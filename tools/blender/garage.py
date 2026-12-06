"""Garage pieces with the build-mode contract: Root box = piece size, bottom on the floor,
front -Z. Pivot (asset origin) = bottom centre of the Root box, on the floor."""

import math

from kit import AXIS_Y, AXIS_Z, CF, IDENTITY, V, Angles, Asset

SIZES = {"lift_2post": (12, 9, 18), "work_repair_bench": (8, 4, 3), "work_paint_booth": (14, 10, 22)}


def _asset(name):
    W, H, D = SIZES[name]
    A = Asset(name, f"bottom centre on the floor; Root box {W}x{H}x{D} centred at (0, {H / 2}, 0), front -Z")
    A.extra["root"] = {"size": [W, H, D], "center": [0, H / 2, 0]}
    A.segments = 2  # props: lighter rounds keep them within 1,500 triangles
    A.small_segments = 1
    return A, W, H, D


def lift_2post():
    A, W, H, D = _asset("lift_2post")
    O = IDENTITY
    for s in (-1, 1):
        x0, x1 = s * (W / 2 - 1.0), s * (W / 2 - 0.15)
        # base plate, post, carriage, control box on the right
        A.span("BasePlates", O, x0 - s * 0.3, x1, 0, 0.15, -1.1, 1.1, "SteelDark", "DiamondPlate", "Metal")
        A.span("Posts", O, x0, x1, 0.15, H - 0.7, -0.5, 0.5, "ToolRed", "Metal", "Metal")
        A.span("Posts", O, x0 + s * 0.15, x1 - s * 0.15, 0.15, H - 0.7, 0.5, 0.65, "ToolRed", "Metal", "Metal")
        A.span("Carriages", O, x0 - s * 0.35, x0 + s * 0.1, 0.6, 2.2, -0.6, 0.6, "SteelDark", "Metal", "Metal")
        # two swing arms per side reaching under the car (inner ends at x +-2.6)
        for dz in (-1, 1):
            p0 = V(x0 - s * 0.3, 0.9, dz * 0.4)
            p1 = V(s * 2.6, 0.9, dz * 3.6)
            A.beam("Arms", O, p0, p1, 0.35, "SteelDark", "Metal", "Metal")
            A.cylinder("ArmPads", 0.25, 0.8, CF(p1.x, 1.18, p1.z) @ AXIS_Y, "Rubber", None, "Rubber", segs=10, bevel=0.035)
        A.span("SafetyStripes", O, s * (W / 2 - 0.05), s * (W / 2 - 0.25), 0.15, H - 0.7, -0.52, 0.52, "Safety", None, None, bevel=0)
    # overhead beam, hydraulic lines, control box
    A.span("OverheadBeam", O, -W / 2 + 0.15, W / 2 - 0.15, H - 0.7, H, -0.4, 0.4, "SteelDark", "Metal", "Metal")
    A.beam("Hoses", O, V(W / 2 - 0.6, H - 0.5, 0.45), V(-W / 2 + 0.6, H - 0.5, 0.45), 0.12, "Hose", None, None, True)
    A.span("ControlBox", O, W / 2 - 0.15, W / 2 + 0.0, 3.0, 4.4, -0.45, 0.25, "Black")
    A.span("ControlButtons", O, W / 2, W / 2 + 0.08, 3.9, 4.15, -0.3, 0.05, "Safety", "Neon", "Light")
    # floor guide lines for the 7x15 car (yellow/black hazard strips at the ends)
    for s in (-1, 1):
        A.span("FloorLines", O, s * 3.7, s * 3.9, 0, 0.03, -D / 2 + 0.3, D / 2 - 0.3, "Safety", None, None, bevel=0)
    for zs in (-1, 1):
        for i in range(8):
            x = -3.5 + i * 1.0
            A.box("FloorHazard_Yellow" if i % 2 == 0 else "FloorHazard_Black", (0.9, 0.03, 0.5),
                  CF(x + 0.5, 0.015, zs * (D / 2 - 0.4)), "Safety" if i % 2 == 0 else "SafetyBlack", bevel=0)
    return A


def work_repair_bench():
    A, W, H, D = _asset("work_repair_bench")
    O = IDENTITY
    top = 3.0
    A.span("Top", O, -W / 2, W / 2, top, top + 0.35, -D / 2, D / 2, "Wood", "Wood")
    # legs and lower shelf on the right, red drawer cabinet on the left
    for x in (W / 2 - 0.35, 0.6):
        for z in (-D / 2 + 0.3, D / 2 - 0.3):
            A.span("Frame", O, x - 0.15, x + 0.15, 0, top, z - 0.15, z + 0.15, "SteelDark", "Metal", "Metal")
    A.span("Shelf", O, 0.45, W / 2 - 0.2, 0.6, 0.75, -D / 2 + 0.2, D / 2 - 0.2, "WoodDark", "Wood")
    A.span("Drawers", O, -W / 2 + 0.05, 0.45, 0, top, -D / 2 + 0.05, D / 2 - 0.1, "ToolRed", "Metal")
    for i in range(4):
        y0 = 0.25 + i * 0.68
        A.span("Drawer_Gaps", O, -W / 2 + 0.2, 0.3, y0 + 0.6, y0 + 0.66, -D / 2 - 0.01, -D / 2 + 0.05, "Black", bevel=0)
        A.span("Drawer_Handles", O, -W / 4 - 0.5 + 0.2, -W / 4 + 0.5 + 0.2, y0 + 0.3, y0 + 0.42, -D / 2 - 0.12, -D / 2 + 0.05, "Chrome", "Metal", "Metal")
    # bench vice on the front right corner
    vx = W / 2 - 1.1
    A.span("Vice", O, vx - 0.5, vx + 0.5, top + 0.35, top + 0.55, -D / 2 + 0.2, -D / 2 + 1.1, "SteelDark", "Metal", "Metal")
    A.span("Vice", O, vx - 0.45, vx + 0.45, top + 0.55, H - 0.1, -D / 2 + 0.75, -D / 2 + 1.1, "SteelDark", "Metal", "Metal")
    A.span("Vice_Jaw", O, vx - 0.45, vx + 0.45, top + 0.55, H - 0.1, -D / 2 - 0.05, -D / 2 + 0.3, "FadedBlue", "Metal", "Metal")
    A.beam("Vice_Screw", O, V(vx, top + 0.7, -D / 2 - 0.6), V(vx, top + 0.7, -D / 2 + 0.8), 0.14, "Chrome", "Metal", "Metal", True)
    A.cylinder("Vice_Screw", 1.0, 0.1, CF(vx, top + 0.7, -D / 2 - 0.55), "Chrome", "Metal", "Metal", segs=6)
    # a few tools on top
    A.box("Tools_Red", (0.9, 0.35, 0.5), CF(-1.6, top + 0.53, 0.3) @ Angles(0, 0.2, 0), "ToolRed", "Metal")
    A.beam("Tools_Steel", O, V(-0.4, top + 0.4, -0.5), V(0.6, top + 0.4, -0.2), 0.12, "Steel", "Metal", "Metal", True)
    A.box("Tools_Steel", (0.25, 0.2, 0.5), CF(0.65, top + 0.45, -0.18) @ Angles(0, 0.3, 0), "Steel", "Metal", "Metal")
    return A


def work_paint_booth():
    A, W, H, D = _asset("work_paint_booth")
    O = IDENTITY
    t = 0.3
    # frame posts at the corners and mid-sides
    for x0, x1 in ((-W / 2, -W / 2 + t), (W / 2 - t, W / 2)):
        for z in (-D / 2, 0, D / 2):
            z0, z1 = max(z - t / 2, -D / 2), min(z + t / 2, D / 2)
            A.span("Frame", O, x0, x1, 0, H, z0, z1, "SteelDark", "Metal", "Metal", bevel=0.035)
    # side walls and back wall (open front, -Z)
    for s in (-1, 1):
        x0, x1 = (W / 2 - 0.2, W / 2 - 0.05) if s > 0 else (-W / 2 + 0.05, -W / 2 + 0.2)
        A.span("Walls", O, x0, x1, 0, H - 0.6, -D / 2 + 0.1, D / 2 - 0.1, "White")
        # windows into the booth
        for z in (-D / 4, D / 4):
            gx = s * (W / 2 - 0.02)
            A.span("Windows", O, gx - 0.04, gx + 0.04, 3.2, 6.0, z - 2.5, z + 2.5, "Glass", None, "Glass")
        A.span("Stripes", O, s * (W / 2 - 0.02), s * (W / 2 + 0.03), 1.4, 1.9, -D / 2 + 0.3, D / 2 - 0.3, "Safety", bevel=0)
    A.span("Walls", O, -W / 2 + 0.05, W / 2 - 0.05, 0, H - 0.6, D / 2 - 0.2, D / 2 - 0.05, "White")
    # back wall exhaust filters
    for i in range(3):
        x = -W / 2 + 2.5 + i * (W - 5) / 2
        A.span("Filters", O, x - 1.6, x + 1.6, 0.6, 3.4, D / 2 - 0.3, D / 2 - 0.18, "Concrete")
    # roof with an extraction plenum and ceiling light strips
    A.span("Roof", O, -W / 2, W / 2, H - 0.6, H - 0.2, -D / 2, D / 2, "SteelDark", "Metal", "Metal")
    A.span("Roof_Plenum", O, -W / 2 + 2, W / 2 - 2, H - 0.2, H, -D / 2 + 3, D / 2 - 3, "Steel", "Metal", "Metal")
    for x in (-W / 4, W / 4):
        A.span("CeilingLights", O, x - 0.5, x + 0.5, H - 0.75, H - 0.6, -D / 2 + 1.5, D / 2 - 1.5, "WorkLight", "Neon", "Light")
    # front header with a sign strip, floor grate
    A.span("Header", O, -W / 2, W / 2, H - 1.4, H - 0.6, -D / 2, -D / 2 + 0.3, "SteelDark", "Metal", "Metal")
    A.span("Header_Sign", O, -3, 3, H - 1.25, H - 0.75, -D / 2 - 0.05, -D / 2, "ToolRed")
    A.span("FloorGrate", O, -W / 2 + 0.3, W / 2 - 0.3, 0, 0.1, -D / 2 + 0.3, D / 2 - 0.3, "Steel", "DiamondPlate", "Metal", bevel=0)
    # spray gun hose reel on the back wall
    A.cylinder("HoseReel", 0.4, 1.4, CF(W / 2 - 1.2, 4.5, D / 2 - 0.5) @ AXIS_Z, "ToolRed", "Metal", segs=14)
    A.beam("Hose", O, V(W / 2 - 1.2, 3.8, D / 2 - 0.5), V(W / 2 - 2.5, 1.0, D / 2 - 1.8), 0.12, "Hose", None, None, True)
    return A
