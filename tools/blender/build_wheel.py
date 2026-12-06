"""Steel wheel with hubcap. Radius 1.45, width 1.3, outer face toward +X,
pivot at the hub centre. Meshes: Tire, Rim, Hubcap (all share the pivot)."""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402
from common import MeshBuilder  # noqa: E402

ASSET = "wheel"
SEGS = 20
R, W = 1.45, 1.3
H = W / 2


def build():
    common.reset_scene()

    # profile points are (radius, x); x>0 is the outer face
    tire = MeshBuilder("Tire")
    tire.lathe([
        (0.98, -H + 0.05),
        (1.22, -H),
        (1.38, -H + 0.06),
        (R, -H + 0.22),
        (R, H - 0.22),
        (1.38, H - 0.06),
        (1.22, H),
        (0.98, H - 0.05),
        (0.98, -H + 0.05),
    ], SEGS, "rubber")
    # chunky tread blocks are left to the bevel; keep the tyre low-poly

    rim = MeshBuilder("Rim")
    rim.lathe([
        (0.0, -0.25),
        (1.0, -0.25),       # inner barrel lip
        (1.0, H - 0.08),
        (0.93, H - 0.02),   # outer lip
        (0.8, H - 0.12),
        (0.62, 0.3),        # dish
        (0.0, 0.3),
    ], SEGS, "steel")
    # four lug bosses round the hub
    for i in range(4):
        import math
        a = i * math.pi / 2 + math.pi / 4
        rim.cylinder("x", (0.36, 0.48 * math.cos(a), 0.48 * math.sin(a)), 0.1, 0.16, 6, "steel")

    hub = MeshBuilder("Hubcap")
    hub.lathe([
        (0.0, 0.3),
        (0.42, 0.3),
        (0.42, 0.42),
        (0.3, 0.5),
        (0.0, 0.53),
    ], SEGS, "chrome")

    return [tire.to_object(), rim.to_object(), hub.to_object(bevel=0.04)]


if __name__ == "__main__":
    objs = build()
    common.report(ASSET, objs)
