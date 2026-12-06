"""1.0 three-cylinder engine (transverse). About 3.0 wide (x), 1.9 high (y),
2.4 deep (z); pivot at bottom centre. Intake side faces -Z (front of car).
Meshes: Engine_Block, Engine_ValveCover, Engine_Intake, Engine_AirFilter."""

import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import common  # noqa: E402
from common import MeshBuilder  # noqa: E402

ASSET = "engine_i3"


def build():
    common.reset_scene()

    block = MeshBuilder("Engine_Block")
    block.box(-1.15, 1.15, 0.0, 0.35, -0.75, 0.75, "steel")       # oil pan
    block.box(-1.35, 1.35, 0.35, 1.2, -0.85, 0.85, "steel")       # block
    block.box(-1.3, 1.3, 1.2, 1.45, -0.8, 0.8, "steel")           # head
    block.cylinder("x", (1.42, 0.75, -0.2), 0.42, 0.16, 12, "steel")   # crank pulley / timing side
    block.beam((0.95, 1.25), (1.2, 0.7), 0.2, -1.0, 1.0, "steel")     # exhaust manifold (+Z side)

    cover = MeshBuilder("Engine_ValveCover")
    cover.box(-1.2, 1.2, 1.45, 1.66, -0.68, 0.68, "engine_yellow")

    intake = MeshBuilder("Engine_Intake")
    intake.box(-1.25, 1.25, 0.55, 1.0, -1.2, -0.98, "steel_dark")     # plenum
    for x in (-0.8, 0.0, 0.8):                                         # 3 runners
        # L-shaped runner: out of the head port, then down into the plenum
        intake.prism([(-0.78, 1.2), (-0.78, 1.44), (-1.2, 1.44), (-1.2, 0.95),
                      (-0.97, 0.95), (-0.97, 1.2)], x - 0.13, x + 0.13, "steel_dark")

    filt = MeshBuilder("Engine_AirFilter")
    # 12 sides keeps facet angles (30 deg) under the bevel angle limit
    filt.cylinder("y", (-0.55, 1.83, 0.35), 0.55, 0.14, 12, "chrome")
    filt.cylinder("y", (-0.55, 1.7, 0.35), 0.46, 0.14, 12, "rubber")

    return [block.to_object(bevel=0.06), cover.to_object(bevel=0.05),
            intake.to_object(bevel=0.04), filt.to_object(bevel=0.04)]


if __name__ == "__main__":
    objs = build()
    common.report(ASSET, objs)
