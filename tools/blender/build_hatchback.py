"""Hatchback body shell, in chassis space.

Origin centred between the axles at axle height, forward -Z, +X right, +Y up.
Ground y=-1.45. Wheels at x +-3.1, z +-4.8, r 1.45, w 1.3.
Meshes: Body, Hood, Door_L, Door_R, Glass, Lights.
"""

import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402
from common import MeshBuilder  # noqa: E402

ASSET = "hatchback"

ARCH_R = 1.8      # wheel r 1.45 -> 0.35 clearance
SILL_Y = -0.6     # bottom of the body sides
BELT_Y = 2.3      # belt line / hood hinge height
ROOF_Y0, ROOF_Y1 = 4.4, 4.75
X_OUT = 3.5       # body side outer face
X_IN = 2.95       # body side inner face
X_GH = 2.75       # greenhouse pillars inner face (tumblehome)


def arch(cz, n=10, r=ARCH_R, base=SILL_Y):
    """(z, y) points over a wheel arch from front to rear (z ascending)."""
    t0 = math.asin(base / r)  # negative angle where circle meets sill line
    a_front, a_rear = math.pi - t0, t0
    return [(cz + r * math.cos(a_front + (a_rear - a_front) * i / n),
             r * math.sin(a_front + (a_rear - a_front) * i / n)) for i in range(n + 1)]


def both_sides(fn):
    for s in (1, -1):
        fn(s)


def sx(s, a, b):
    """x range a..b on side s (a, b positive)."""
    return (a, b) if s > 0 else (-b, -a)


def build():
    common.reset_scene()
    body = MeshBuilder("Body")

    # --- side panels with wheel arches ------------------------------------
    front_quarter = ([(-7.2, SILL_Y)] + arch(-4.8) +
                     [(-2.9, SILL_Y), (-2.9, BELT_Y), (-7.2, 2.0)])
    rear_quarter = ([(1.2, SILL_Y)] + arch(4.8) +
                    [(7.2, SILL_Y), (7.2, BELT_Y), (1.2, BELT_Y)])

    def sides(s):
        body.prism(front_quarter, *sx(s, X_IN, X_OUT), "body_paint")
        body.prism(rear_quarter, *sx(s, X_IN, X_OUT), "body_paint")
        # sill under the door
        body.box(*sx(s, X_IN, X_OUT), SILL_Y, -0.35, -2.9, 1.2, "body_paint")
        # A pillar, B pillar, C pillar
        body.beam((-2.85, BELT_Y), (-0.95, ROOF_Y0 + 0.05), 0.28, *sx(s, X_GH, X_IN), "body_paint")
        body.box(*sx(s, X_GH, X_IN), BELT_Y, ROOF_Y0 + 0.05, 1.2, 1.5, "body_paint")
        body.prism([(3.8, BELT_Y), (6.75, BELT_Y), (4.95, ROOF_Y0 + 0.05), (3.4, ROOF_Y0 + 0.05)],
                   *sx(s, X_GH, X_IN + 0.1), "body_paint")
    both_sides(sides)

    # --- front: fascia, grille, bumper, engine bay, firewall --------------
    body.box(-X_IN, X_IN, SILL_Y, 1.9, -7.2, -6.6, "body_paint")          # fascia / rad support
    body.box(-1.6, 1.6, 0.4, 1.4, -7.3, -7.15, "steel_dark")               # grille
    body.box(-3.45, 3.45, -0.75, 0.25, -7.65, -7.1, "steel_dark")          # front bumper
    body.box(-2.3, 2.3, -0.2, 0.1, -6.6, -2.9, "underbody")                # engine bay floor (top y=0.1)
    body.box(-X_IN, X_IN, -0.1, BELT_Y, -2.9, -2.7, "body_paint")          # firewall
    body.box(-X_IN, X_IN, 2.05, 2.35, -2.95, -2.55, "body_paint")          # cowl under windshield
    body.box(-2.7, 2.7, 1.3, 2.15, -2.7, -1.95, "steel_dark")              # dashboard

    # --- cabin floor (top y=-0.1), narrowed between the rear wheels -------
    body.box(-3.2, 3.2, -0.4, -0.1, -2.7, 2.9, "underbody")
    body.box(-2.3, 2.3, -0.4, -0.1, 2.9, 6.8, "underbody")

    # --- roof, rear ------------------------------------------------------
    body.box(-3.0, 3.0, ROOF_Y0, ROOF_Y1, -1.05, 5.05, "body_paint")       # roof
    body.box(-X_IN, X_IN, SILL_Y, BELT_Y, 6.7, 7.2, "body_paint")          # tail panel
    body.box(-3.45, 3.45, -0.75, 0.25, 7.1, 7.65, "steel_dark")            # rear bumper
    body.box(-2.75, 2.75, 4.3, 4.55, 4.75, 5.15, "body_paint")             # hatch header / spoiler lip

    # --- hood (pivot = hinge at z=-2.9, y=2.3) ----------------------------
    hood = MeshBuilder("Hood")
    hood.prism([(-7.15, 1.88), (-2.92, 2.18), (-2.92, 2.38), (-7.15, 2.08)], -2.92, 2.92, "body_paint")
    hood.box(-1.2, 1.2, 2.3, 2.42, -6.2, -3.3, "body_paint")              # bonnet bulge

    # --- doors (pivot = front hinge line on the outer skin) ---------------
    def door(s):
        d = MeshBuilder("Door_R" if s > 0 else "Door_L")
        z0, z1 = -2.86, 1.16
        d.box(*sx(s, X_IN, X_OUT), -0.32, BELT_Y, z0, z1, "body_paint")      # lower panel
        # window frame (outboard of the body pillars)
        d.beam((-2.75, BELT_Y), (-0.95, 4.3), 0.16, *sx(s, X_IN, 3.15), "body_paint")
        d.box(*sx(s, X_IN, 3.15), 4.18, 4.36, -1.0, z1, "body_paint")
        d.box(*sx(s, X_IN, 3.15), BELT_Y, 4.36, 0.98, z1, "body_paint")
        d.box(*sx(s, X_OUT - 0.05, X_OUT + 0.08), 1.35, 1.55, -0.1, 0.5, "body_paint")  # handle
        d.box(*sx(s, X_OUT, 3.95), 2.4, 2.85, -2.55, -2.05, "body_paint")       # mirror
        return d.to_object(pivot=(s * X_OUT, 1.0, -2.9))

    # --- glass (separate mesh, 40% alpha) ---------------------------------
    glass = MeshBuilder("Glass")
    glass.beam((-2.8, 2.3), (-0.9, 4.4), 0.08, -X_GH, X_GH, "glass")         # windshield
    glass.beam((4.9, 4.4), (6.7, 2.3), 0.08, -X_GH, X_GH, "glass")           # hatch glass

    def side_glass(s):
        g0, g1 = sx(s, 3.0, 3.08)
        glass.prism([(-2.6, 2.32), (0.98, 2.32), (0.98, 4.18), (-1.0, 4.18)], g0, g1, "glass")
        r0, r1 = sx(s, 2.82, 2.9)
        glass.prism([(1.5, 2.32), (3.85, 2.32), (3.45, 4.4), (1.5, 4.4)], r0, r1, "glass")
    both_sides(side_glass)

    # --- lights ----------------------------------------------------------
    lights = MeshBuilder("Lights")

    def lamp(s):
        lights.cylinder("z", (s * 2.25, 1.25, -7.24), 0.45, 0.12, 10, "headlight")
        lights.box(*sx(s, 2.3, 3.3), 1.2, 2.0, 7.15, 7.28, "taillight")
    both_sides(lamp)

    objs = [
        body.to_object(),
        hood.to_object(pivot=(0, 2.3, -2.9)),
        door(1),
        door(-1),
        glass.to_object(bevel=0.03),
        lights.to_object(bevel=0.04),
    ]
    return objs


if __name__ == "__main__":
    objs = build()
    common.report(ASSET, objs)
    args = common.script_args()
    if args:
        import bpy
        bpy.ops.wm.save_as_mainfile(filepath=os.path.abspath(args[0]))
