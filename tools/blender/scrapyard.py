"""Scrapyard props: scrap piles and wrecks (bus, bike frame). Car wrecks live in bodies.py."""

import math

from mathutils import Matrix

from bodies import _side_profile
from kit import AXIS_Y, AXIS_Z, CF, IDENTITY, V, Angles, Asset, seeded
from parts import bike_frame

PILE_SIZES = {"ScrapPile_Small": (7, 3, 7, 8, 101), "ScrapPile_Medium": (10, 4, 10, 13, 202),
              "ScrapPile_Large": (14, 6, 14, 20, 303)}


def scrap_pile(name):
    W, H, D, n, seed = PILE_SIZES[name]
    A = Asset(name, f"bottom centre on the ground; footprint {W}x{D}, height {H}")
    A.segments = 2
    rng = seeded(seed)
    rx, rz, mh = W / 2 * 0.92, D / 2 * 0.92, H * 0.55
    dome = [(0, 0), (1, 0), (0.88, 0.3), (0.65, 0.62), (0.35, 0.88), (0, 1)]
    A.lathe("Mound", dome, Matrix.Diagonal((rx, mh, rz, 1)) @ AXIS_Y, "Dirt", None, None, segs=12, closed=False)

    def ground(x, z):
        d = min(1.0, math.hypot(x / rx, z / rz))
        return mh * max(0.0, 1 - d * d) ** 0.7

    k = (W / 10) ** 0.5  # item scale follows pile size a little
    kinds = ["tyre", "panel", "drum", "pipe"]
    for i in range(n):
        kind = kinds[i % 4] if i < 8 else rng.choice(kinds)
        a = rng.uniform(0, 2 * math.pi)
        rr = rng.uniform(0, 0.75) ** 0.8
        x, z = rx * rr * math.cos(a), rz * rr * math.sin(a)
        y = ground(x, z)
        yaw = rng.uniform(0, 2 * math.pi)
        tilt = rng.uniform(-0.6, 0.6)
        if kind == "tyre":
            d = 2.2 * k
            cf = CF(x, min(y + 0.2, H - d / 2), z) @ Angles(0, yaw, 0) @ Angles(0, 0, rng.choice([0.2, 1.3, 1.45]))
            A.ring("Tyres", cf, d, 0.55 * k, 0.8 * k, 12, "Rubber", None, "Rubber")
        elif kind == "panel":
            col = rng.choice(["Rust", "FadedBlue", "Olive", "RustDark", "car_pickup"])
            cf = CF(x, min(y + 0.3, H - 0.6), z) @ Angles(0, yaw, 0) @ Angles(tilt, 0, rng.uniform(-0.9, 0.9))
            A.box(f"Panels_{col}", (2.6 * k, 0.15, 1.7 * k), cf, col, bevel=0.035)
        elif kind == "drum":
            col = rng.choice(["Rust", "ToolRed", "FadedBlue", "Safety"])
            lying = rng.random() < 0.5
            h, d = 1.7 * k, 1.15 * k
            if lying:
                cf = CF(x, min(y + d / 2 - 0.1, H - d / 2), z) @ Angles(0, yaw, 0)
            else:
                cf = CF(x, min(y + h / 2 - 0.2, H - h / 2), z) @ Angles(tilt * 0.4, yaw, 0) @ AXIS_Y
            A.cylinder(f"Drums_{col}", h, d, cf, col, "Metal", segs=12, bevel=0.035)
        else:
            col = rng.choice(["SteelDark", "Rust", "CopperPipe"])
            ln = rng.uniform(3.0, 4.5) * k
            cf = CF(x, min(y + 0.3, H - 0.4), z) @ Angles(0, yaw, tilt * 0.5) @ AXIS_Z
            A.cylinder(f"Pipes_{col}", ln, 0.4 * k, cf, col, "Metal", segs=8)
    A.extra["footprint"] = [W, H, D]
    return A


def wreck_bus():
    A = Asset("Wreck_bus", "chassis origin at axle height (wheel radius 1.9, ground y=-1.9), forward -Z; 36 long")
    A.weathering = (0.85, seeded(55))
    rng = seeded(56)
    paint = "bus_wreck"
    W, C, L = 4.5, 4.15, 18.0
    sill, belt, win_top, roof = -0.9, 3.4, 6.4, 6.9
    fa, ra, ah, at = -12.0, 11.0, 2.4, 2.4
    for s in (-1, 1):
        xi, xo = (C, W) if s > 0 else (-W, -C)
        A.prism("Body", _side_profile(-L, L, sill, belt, [fa, ra], 1.9 + 0.4), xi, xo, paint, None, "Paint")
        # window band: pillars, some glass, black seal strip
        z = -L + 1.0
        while z < L - 1.0:
            A.span("Body", IDENTITY, xi, xo, belt, win_top, z, z + 0.45, paint, None, "Paint")
            if rng.random() < 0.45:
                gx = s * (W - 0.15)
                A.span("Glass", IDENTITY, gx - 0.05, gx + 0.05, belt + 0.1, win_top - 0.1, z + 0.45, min(z + 3.0, L - 1.0), "Glass", None, "Glass")
            z += 3.0
        A.span("Body", IDENTITY, xi, xo, belt, win_top, L - 1.0, L, paint, None, "Paint")
        A.span("Body", IDENTITY, xi, xo, belt, win_top, -L, -L + 1.0, paint, None, "Paint")
        A.span("Stripes", IDENTITY, s * (W - 0.02), s * (W + 0.03), belt - 0.6, belt - 0.3, -L + 0.3, L - 0.3, "Black")
        for a in (fa, ra):
            A.span("ArchTrims", IDENTITY, s * (W - 0.05), s * (W + 0.1), at - 0.1, at + 0.15, a - ah, a + ah, "Rubber", None, "Rubber")
    A.span("Underbody", IDENTITY, -C, C, sill, 0.4, -L, L, "Underbody", "Metal", "Metal")
    A.span("Body", IDENTITY, -W, W, sill, win_top, -L - 0.4, -L, paint, None, "Paint")
    A.span("Body", IDENTITY, -W, W, sill, win_top, L, L + 0.4, paint, None, "Paint")
    A.roundBox("Body", (2 * W, roof - win_top + 0.2, 2 * L + 0.8), CF(0, (roof + win_top) / 2, 0), paint, None, "Paint", 0.35)
    # windshield (cracked: one side gone), rear window
    A.span("Glass", IDENTITY, -W + 0.4, -0.1, belt + 0.2, win_top - 0.2, -L - 0.5, -L - 0.4, "Glass", None, "Glass")
    A.span("Glass", IDENTITY, -W + 0.6, W - 0.6, belt + 1.0, win_top - 0.3, L + 0.4, L + 0.5, "Glass", None, "Glass")
    A.roundBox("Bumpers", (2 * W + 0.2, 0.8, 0.6), CF(0, sill + 0.3, -L - 0.6), "Black", None, "Metal", 0.2)
    A.roundBox("Bumpers", (2 * W + 0.2, 0.8, 0.6), CF(0, sill + 0.3, L + 0.6), "Black", None, "Metal", 0.2)
    for s in (-1, 1):
        A.cylinder("Lights", 0.12, 0.9, CF(s * (W - 0.9), 0.9, -L - 0.45) @ AXIS_Z, "HeadLight", "Neon", "Light", segs=10)
        A.span("Lights_Rear", IDENTITY, s * (W - 1.2), s * (W - 0.4), 0.6, 1.4, L + 0.4, L + 0.46, "TailLight", "Neon", "Light")
    A.span("Sign", IDENTITY, -2.5, 2.5, win_top - 0.05, roof - 0.15, -L - 0.45, -L - 0.4, "Black")
    # flat, sagging tyres; one corner has only a brake drum
    missing = rng.randrange(4)
    for i, (x, z) in enumerate([(-3.4, fa), (3.4, fa), (-3.4, ra), (3.4, ra)]):
        cf = CF(x, -0.25, z) @ Matrix.Diagonal((1, 0.82, 1, 1))
        if i == missing:
            A.cylinder("BrakeDrums", 0.6, 1.6, CF(x * 0.8, 0, z), "Rust", "CorrodedMetal", segs=10)
            continue
        A.lathe("Tyres", [(0.9, -0.7), (1.6, -0.75), (1.9, -0.45), (1.9, 0.45), (1.6, 0.75), (0.9, 0.7)],
                cf, "Rubber", None, "Rubber", segs=14, closed=True)
        A.cylinder("Rims", 1.3, 1.8, cf, "SteelDark", "Metal", "Metal", segs=12)
    return A


def wreck_bike():
    A = Asset("Wreck_bike", "bottom centre on the ground; e-bike frame lying on its left side, front -Z")
    A.weathering = (0.85, seeded(77))
    A.root = CF(1.0, 1.08, 0) @ Angles(0, 0, math.pi / 2)
    bike_frame(A, {"Kind": "City", "Brand": "Bolt & Co"})
    return A
