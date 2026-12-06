"""Vehicle bodies (port of CarBody.luau + VehicleModels.luau tow gear and wrecks).

Pivot: chassis origin, centred between the axles at axle height (wheel centres).
Named pieces kept from CarBody so game code can find them: Hood, Door_L, Door_R,
Tailgate, Glass_*.
"""

import math

from kit import (AXIS_Y, AXIS_Z, CF, IDENTITY, V, Angles, Asset, lookAt, pos, seeded)
from layouts import LAYOUTS, SPECS

R = 0.25
THIN = 0.35
PIVOT = "chassis origin: centred between the axles at axle height, forward -Z, ground at y=-WheelRadius"


def _dedupe(pts):
    out = []
    for p in pts:
        if not out or abs(out[-1][0] - p[0]) > 1e-4 or abs(out[-1][1] - p[1]) > 1e-4:
            out.append(p)
    if len(out) > 1 and abs(out[0][0] - out[-1][0]) < 1e-4 and abs(out[0][1] - out[-1][1]) < 1e-4:
        out.pop()
    return out


def _arch_pts(a, R, sill, n=12, grow=0.0):
    """Round wheel-arch cut-out: circle of radius R round the axle (y=0), above the sill."""
    r = R + grow
    t0 = math.asin(max(-0.99, min(0.99, sill / r)))
    a0, a1 = math.pi - t0, t0
    return [(a + r * math.cos(a0 + (a1 - a0) * i / n), r * math.sin(a0 + (a1 - a0) * i / n))
            for i in range(n + 1)]


def _side_profile(z0, z1, sill, top, arches, R):
    pts = [(z0, sill)]
    for a in sorted(arches):
        if z0 - 0.05 <= a - R and a + R <= z1 + 0.05:
            arc = _arch_pts(a, R, sill)
            z0 = min(z0, arc[0][0])
            z1 = max(z1, arc[-1][0])
            pts[0] = (z0, sill)
            pts += arc
    pts += [(z1, sill), (z1, top), (z0, top)]
    return _dedupe(pts)


def _arch_flare(A, a, R, sill, W, s, paint):
    """Rounded flared lip round the arch on the outer skin."""
    inner = _arch_pts(a, R, sill)
    outer = _arch_pts(a, R, sill, grow=0.3)
    band = outer + list(reversed(inner))
    x0, x1 = (W - 0.12, W + 0.16) if s > 0 else (-(W + 0.16), -(W - 0.12))
    A.prism("Body", band, x0, x1, paint, None, "Paint", bevel=0.06)


def _bumper(A, mesh, W, z_face, depth, y0, y1, color, material, sign, n=6):
    """Bumper that wraps round the corners: plan-view C shape with big corner radii."""
    rc, t = 0.6, 0.38
    pts_o, pts_i = [], []
    for s in (1, -1):
        cx, cz = s * (W + 0.05 - rc), z_face + sign * rc
        rng = range(n + 1) if s > 0 else range(n + 1)
        arc_o, arc_i = [], []
        for k in rng:
            ang = (math.pi / 2) * k / n
            dx, dz = math.cos(ang), math.sin(ang)
            arc_o.append((cx + s * rc * dx, cz - sign * rc * dz))
            arc_i.append((cx + s * (rc - t) * dx, cz - sign * (rc - t) * dz))
        if s > 0:
            pts_o += [(W + 0.05, z_face + sign * depth)] + arc_o
            pts_i += [(W + 0.05 - t, z_face + sign * depth)] + arc_i
        else:
            pts_o += list(reversed(arc_o)) + [(-(W + 0.05), z_face + sign * depth)]
            pts_i += list(reversed(arc_i)) + [(-(W + 0.05 - t), z_face + sign * depth)]
    poly = _dedupe(pts_o + list(reversed(pts_i)))
    A.prism_xz(mesh, poly, y0, y1, color, material, "Metal", bevel=0.16)


def build_body(A, spec_id, color=None, hood_open=False, interior=True, lose_door=None,
               lose_hood=False, smash=None):
    spec = SPECS[spec_id]
    layout = LAYOUTS[spec["LayoutId"]]
    paint = color or spec_id if spec_id in ("car_hatch", "car_pickup", "tow_rusty", "tow_flatbed",
                                            "tow_wrecker") else "FadedBlue"
    O = IDENTITY
    W, C, CH = spec["HalfWidth"], spec["CoreHalf"], spec["CabHalf"]
    nose, tail = spec["NoseZ"], spec["TailZ"]
    fa, ra, ah = spec["FrontAxleZ"], spec["RearAxleZ"], spec["ArchHalf"]
    sill, archTop, belt = spec["SillY"], spec["ArchTopY"], spec["BeltY"]
    fw, wb, wt, roof = spec["FirewallZ"], spec["WindshieldBottomZ"], spec["WindshieldTopZ"], spec["RoofY"]
    rear = spec["Rear"]
    AR = layout["WheelRadius"] + 0.35  # round arch radius
    A.bevel = 0.22
    cabBack = spec.get("CabBackZ", ra - ah)
    bodyEnd = cabBack if rear == "Frame" else tail
    smash = smash or set()

    def S(mesh, x0, x1, y0, y1, z0, z1, color, material=None, role=None):
        # hidden structure gets a small chamfer only
        bev = 0 if mesh in ("Underbody", "Frame") else None
        A.span(mesh, O, x0, x1, y0, y1, z0, z1, color, material, role, bevel=bev)

    def panel(x0, x1, y0, y1, z0, z1, mesh="Body"):
        if abs(z1 - z0) < 0.05 or abs(y1 - y0) < 0.05:
            return
        S(mesh, x0, x1, y0, y1, z0, z1, paint, None, "Paint")

    # ---------------------------------------------------------------- floors / inner structure
    S("Underbody", -C, C, sill, spec["BayFloorY"], nose + 0.6, fw, "Underbody", "Metal", "Metal")
    S("Underbody", -C, C, spec["BayFloorY"], belt, fw, fw + 0.2, "Underbody", "Metal", "Metal")
    S("Underbody", -C, C, sill, spec["CabinFloorY"], fw, cabBack, "Underbody", "Metal", "Metal")
    for s in (-1, 1):
        S("Underbody", s * (C - 0.2), s * C, spec["BayFloorY"], belt, nose + 0.6, fw, "Underbody", "Metal", "Metal")
    panel(-C, C, sill, belt - R, nose, nose + 0.6)

    if rear == "Hatch":
        rf = spec.get("RearFloorY", 0.5)
        gb = spec.get("RearGlassBottomZ", tail - 0.5)
        S("Underbody", -C, C, sill, rf, cabBack, tail - 0.6, "Underbody", "Metal", "Metal")
        for s in (-1, 1):
            S("Underbody", s * (C - 0.2), s * C, rf, belt, cabBack, tail - 0.6, "Underbody", "Metal", "Metal")
        panel(-C, C, sill, belt - R, tail - 0.6, tail)
        panel(-C, C, belt - 0.3, belt, gb, tail)
    elif rear == "Bed":
        bf = spec.get("BedFloorY", 1)
        S("Underbody", -C, C, sill, bf - 0.2, cabBack, tail, "Underbody", "Metal", "Metal")
        S("BedFloor", -(W - THIN), W - THIN, bf - 0.2, bf, cabBack, tail - THIN, "SteelDark", "DiamondPlate", "Metal")
        for s in (-1, 1):
            panel(s * C, s * (W - THIN), bf, archTop + 0.35, ra - ah, ra + ah)
        S("Tailgate", -(W - THIN), W - THIN, bf - 0.2, belt - 0.1, tail - THIN, tail, paint, None, "Paint")
        S("Tailgate_Handle", -0.5, 0.5, belt - 0.55, belt - 0.4, tail, tail + 0.05, "Chrome", "Metal")
    else:  # Frame
        for s in (-1, 1):
            S("Frame", s * 1.3, s * 2.0, sill, sill + 0.9, cabBack, tail, "SafetyBlack", "Metal", "Metal")
            wo = layout["Track"] / 2 + layout["WheelWidth"] / 2 + 0.15
            wi = layout["Track"] / 2 - layout["WheelWidth"] / 2 - 0.1
            S("Mudguards", s * wi, s * wo, archTop - 0.1, archTop + 0.1, ra - ah, ra + ah, "SafetyBlack", "DiamondPlate")
            S("MudFlaps", s * wi, s * wo, sill - 0.3, archTop - 0.1, ra + ah - 0.1, ra + ah, "Rubber", None, "Rubber")
        z = cabBack + 1
        while z <= tail - 0.5 + 1e-6:
            S("Frame", -1.3, 1.3, sill + 0.2, sill + 0.7, z, z + 0.4, "SafetyBlack", "Metal", "Metal")
            z += 3
        S("Frame_RearBar", -(W - 0.4), W - 0.4, sill, sill + 0.8, tail - 0.4, tail, "SafetyBlack", "DiamondPlate", "Metal")
        panel(-C, C, spec["CabinFloorY"], belt, cabBack - 0.25, cabBack)

    # ---------------------------------------------------------------- outer sides with arches
    dF, dT = spec["DoorFromZ"], spec["DoorToZ"]
    for s in (-1, 1):
        side = "L" if s < 0 else "R"
        xi, xo = (C, W) if s > 0 else (-W, -C)
        A.prism("Body", _side_profile(nose, dF, sill, belt, [fa], AR), xi, xo, paint, None, "Paint")
        if rear == "Hatch":
            A.prism("Body", _side_profile(dT, tail, sill, belt, [ra], AR), xi, xo, paint, None, "Paint")
            S("TailLights", s * (W - 1.1), s * (W - 0.25), belt - 1.0, belt - 0.4, tail, tail + 0.06, "TailLight", "Neon", "Light")
        elif rear == "Bed":
            A.prism("Body", _side_profile(dT, cabBack, sill, belt, [], AR), xi, xo, paint, None, "Paint")
            ti, to = (W - THIN, W) if s > 0 else (-W, -(W - THIN))
            A.prism("Body", _side_profile(cabBack, tail, sill, belt, [ra], AR), ti, to, paint, None, "Paint")
            S("TailLights", s * (W - 0.05), s * (W + 0.02), belt - 1.4, belt - 0.45, tail - 0.3, tail + 0.03, "TailLight", "Neon", "Light")
        else:
            A.prism("Body", _side_profile(dT, cabBack, sill, belt, [], AR), xi, xo, paint, None, "Paint")
            S("TailLights", s * (W - 1.2), s * (W - 0.5), sill + 0.15, sill + 0.65, tail, tail + 0.06, "TailLight", "Neon", "Light")
        # sill strip under the door
        panel(xi, xo, sill, sill + 0.06, dF, dT)

        if lose_door != side:
            d = f"Door_{side}"
            S(d, xi, xo, sill + 0.1, belt - 0.02, dF + 0.04, dT - 0.04, paint, None, "Paint")
            S(f"{d}_Handle", s * W, s * (W + 0.1), belt - R - 0.45, belt - R - 0.3, dT - 0.8, dT - 0.3, "Chrome", "Metal", "Metal")
            S(f"{d}_Mirror", s * (W - 0.1), s * (W + 0.45), belt + 0.15, belt + 0.65, dF + 0.25, dF + 0.6, "Black")

        # flared lips round the round arches
        for a in [fa] + ([ra] if rear != "Frame" else []):
            _arch_flare(A, a, AR, sill, W, s, paint)
        S("SideSkirts", s * (W - 0.05), s * (W + 0.08), sill, sill + 0.3, fa + ah, min(ra - ah, bodyEnd), "SteelDark")

    # ---------------------------------------------------------------- front / rear details
    S("Grille", -(C - 0.35), C - 0.35, belt - 1.35, belt - 0.45, nose - 0.06, nose, "Black")
    for i in range(3):
        y = belt - 1.2 + i * 0.3
        S("Grille_Slats", -(C - 0.45), C - 0.45, y, y + 0.08, nose - 0.1, nose - 0.05, "Chrome", "Metal", "Metal")
    for s in (-1, 1):
        x = s * (W - 0.85)
        A.cylinder("HeadLight_Bezels", 0.1, 1.2, CF(x, belt - 0.75, nose - 0.03) @ AXIS_Z, "Chrome", "Metal", "Metal")
        A.cylinder("HeadLights", 0.12, 0.95, CF(x, belt - 0.75, nose - 0.08) @ AXIS_Z, "HeadLight", "Neon", "Light")
        S("Indicators", x - 0.3, x + 0.3, belt - 1.55, belt - 1.35, nose - 0.08, nose, "Indicator", "Neon", "Light")
    bc, bmat = spec["BumperColor"], spec["BumperMaterial"]
    bn = 6 if spec["LayoutId"] in ("car_hatch", "car_pickup") else 4
    _bumper(A, "Bumper_Front", W, nose - 0.6, 1.4, sill - 0.08, sill + 0.78, bc, bmat, 1, bn)
    _bumper(A, "Bumper_Rear", W, tail + 0.6, 1.4, sill - 0.08, sill + 0.78, bc, bmat, -1, bn)
    S("NumberPlates", -0.8, 0.8, sill + 0.15, sill + 0.6, tail + 0.6, tail + 0.65, "White")
    S("NumberPlates", -0.8, 0.8, sill + 0.15, sill + 0.6, nose - 0.65, nose - 0.6, "White")

    # ---------------------------------------------------------------- hood (hinged at the firewall)
    if not lose_hood:
        hl = fw - (nose + 0.05)
        ang = math.radians(72) if hood_open else 0
        hinge = CF(0, belt, fw) @ Angles(ang, 0, 0)
        A.pillow("Hood", (2 * (W - 0.3), 0.25, hl), hinge @ CF(0, 0.125, -hl / 2), paint, None, "Paint", crown=0.12, cuts=6, bevel=0.1)
        if hood_open:
            A.beam("Hood_PropRod", O, V(C - 0.3, belt, nose + 1), pos(hinge @ CF(C - 0.3, 0, -hl + 0.6)), 0.08, "Steel", "Metal", None, True)
        A.extra["Hood_hinge"] = [0, belt, fw]

    # ---------------------------------------------------------------- greenhouse
    glassRear = spec["RoofEndZ"] if rear == "Hatch" else cabBack - 0.25

    def glass(mesh, fn):
        if mesh not in smash:
            fn()

    mid = V(0, (belt + roof) / 2, (wb + wt) / 2)
    d = V(0, roof - belt, wt - wb)
    glass("Glass_Windshield", lambda: A.box("Glass_Windshield", (2 * (CH - 0.15), 0.12, d.length), lookAt(mid, mid + d), "Glass", None, "Glass"))
    for s in (-1, 1):
        x = s * (CH - 0.15)
        A.beam("Body", O, V(x, belt, wb), V(x, roof + 0.05, wt), 0.32, paint, None, "Paint")
        sx = s * (CH - 0.08)
        glass("Glass_Side", lambda sx=sx: A.span("Glass_Side", O, sx - 0.05, sx + 0.05, belt, roof, wt, glassRear, "Glass", None, "Glass"))
        glass("Glass_SideFront", lambda sx=sx: A.wedge("Glass_SideFront", (0.1, roof - belt, wt - wb), CF(sx, (belt + roof) / 2, (wb + wt) / 2), "Glass", None, "Glass"))
        S("Body", x - 0.14, x + 0.14, belt, roof, dT - 0.2, dT + 0.15, paint, None, "Paint")

    if rear == "Hatch":
        gb = spec.get("RearGlassBottomZ", tail - 0.5)
        re = spec["RoofEndZ"]
        rmid = V(0, (belt + roof) / 2, (re + gb) / 2)
        rdir = V(0, roof - belt, re - gb)
        glass("Glass_Rear", lambda: A.box("Glass_Rear", (2 * (CH - 0.15), 0.12, rdir.length), lookAt(rmid, rmid + rdir), "Glass", None, "Glass"))
        for s in (-1, 1):
            x = s * (CH - 0.15)
            A.beam("Body", O, V(x, belt, gb), V(x, roof + 0.05, re), 0.38, paint, None, "Paint")
            sx = s * (CH - 0.08)
            glass("Glass_SideRear", lambda sx=sx: A.wedge("Glass_SideRear", (0.1, roof - belt, gb - re), CF(sx, (belt + roof) / 2, (re + gb) / 2) @ Angles(0, math.pi, 0), "Glass", None, "Glass"))
        S("Body", -(CH - 0.2), CH - 0.2, roof - 0.05, roof + 0.25, re, re + 0.6, paint, None, "Paint")
    else:
        S("Body", -CH, CH, belt, roof, cabBack - 0.25, cabBack, paint, None, "Paint")
        glass("Glass_Back", lambda: A.span("Glass_Back", O, -(CH - 0.6), CH - 0.6, belt + 0.35, roof - 0.35, cabBack, cabBack + 0.05, "Glass", None, "Glass"))
        if rear == "Bed":
            panel(-C, C, spec["CabinFloorY"], belt, cabBack - 0.25, cabBack)

    roofEnd = spec["RoofEndZ"] if rear == "Hatch" else cabBack
    roofFront = wt - 0.15
    A.pillow("Body", (2 * (CH - 0.17) + 0.35, 0.35, roofEnd + 0.1 - roofFront), CF(0, roof + 0.175, (roofFront + roofEnd + 0.1) / 2), paint, None, "Paint", crown=0.15, cuts=6, bevel=0.16)

    # ---------------------------------------------------------------- interior
    if interior:
        S("Dashboard", -C, C, belt - 0.9, belt, fw + 0.2, wb + 1.0, "Interior")
        for seat, (sx, sy, sz) in layout["Seats"].items():
            base = CF(sx, sy, sz)
            A.roundBox("Seats", (1.6, 0.45, 1.6), base @ CF(0, -0.1, 0), "Fabric", "Fabric", None, 0.16)
            A.roundBox("Seats", (1.6, 2.0, 0.4), base @ CF(0, 0.95, 0.75) @ Angles(math.radians(-10), 0, 0), "Fabric", "Fabric", None, 0.16)
            A.box("Seats", (1.0, 0.55, 0.35), base @ CF(0, 2.25, 0.95), "Fabric", "Fabric")
            if seat == "Seat_Driver":
                wcf = base @ CF(0, 1.55, -1.55) @ Angles(math.radians(-28), 0, 0)
                A.ring("SteeringWheel", wcf @ AXIS_Z, 1.15, 0.14, 0.14, 12, "Black")
                A.beam("SteeringWheel", O, pos(wcf), pos(base @ CF(0, 1.2, -2.6)), 0.18, "Black", None, None, True)
                A.cylinder("SteeringWheel_Hub", 0.15, 0.35, wcf @ AXIS_Z, "SteelDark")
        if rear == "Hatch":
            bz = spec["DoorToZ"] + 0.9
            A.roundBox("Seats", (2 * C - 0.4, 0.45, 1.3), CF(0, spec["CabinFloorY"] + 0.45, bz), "Fabric", "Fabric", None, 0.16)
            A.roundBox("Seats", (2 * C - 0.4, 1.8, 0.35), CF(0, spec["CabinFloorY"] + 1.5, bz + 0.75) @ Angles(math.radians(-12), 0, 0), "Fabric", "Fabric", None, 0.16)

    A.extra["layout"] = spec["LayoutId"]
    if not lose_door:
        A.extra["Door_hinges"] = {"Door_L": [-W, (sill + belt) / 2, dF], "Door_R": [W, (sill + belt) / 2, dF]}


# ------------------------------------------------------------------------------ tow gear
def _light_bar(A, spec, width):
    z = (spec["WindshieldTopZ"] + spec.get("CabBackZ", spec["RoofEndZ"])) / 2
    y = spec["RoofY"] + 0.35
    A.span("LightBar_Base", IDENTITY, -width / 2, width / 2, y, y + 0.15, z - 0.35, z + 0.35, "SafetyBlack")
    n = max(2, int(width // 0.8))
    for i in range(n):
        x0 = -width / 2 + 0.1 + i * (width - 0.2) / n
        x1 = x0 + (width - 0.2) / n - 0.08
        A.span("LightBar_Lamps", IDENTITY, x0, x1, y + 0.15, y + 0.5, z - 0.28, z + 0.28, "Indicator", "Neon", "Light")


def _hook_and_cable(A, tip, bottom_y):
    A.beam("TowCable", IDENTITY, tip, V(tip.x, bottom_y + 0.5, tip.z), 0.1, "Black", None, None, True)
    A.box("TowHook_Block", (0.5, 0.6, 0.4), CF(tip.x, bottom_y + 0.4, tip.z), "Safety", "Metal", "Metal")
    A.ring("TowHook", CF(tip.x, bottom_y - 0.05, tip.z) @ AXIS_Z, 0.7, 0.14, 0.18, 10, "SteelDark", "Metal", "Metal")


def _stripe(A, spec, color):
    W = spec["HalfWidth"]
    for s in (-1, 1):
        A.span("Stripes", IDENTITY, s * (W + 0.01), s * (W + 0.04), spec["BeltY"] - 0.95, spec["BeltY"] - 0.65,
               spec["NoseZ"] + 0.3, spec.get("CabBackZ", spec["TailZ"]), color)


def tow_rusty_gear(A):
    spec = SPECS["tow_rusty"]
    bed, tail, cab = spec["BedFloorY"], spec["TailZ"], spec["CabBackZ"]
    apex = V(0, spec["RoofY"] + 0.6, tail + 0.6)
    for s in (-1, 1):
        A.beam("Boom", IDENTITY, V(s * 2.4, bed, cab + 1.2), apex, 0.35, "Safety", "Metal", "Metal")
    A.beam("Boom", IDENTITY, V(0, bed, tail - 0.6), apex, 0.3, "Safety", "Metal", "Metal")
    A.cylinder("Winch_Drum", 1.4, 0.7, CF(0, bed + 0.45, cab + 0.8), "SteelDark", "Metal", "Metal")
    _hook_and_cable(A, apex, spec["SillY"] + 0.3)
    z = (spec["WindshieldTopZ"] + cab) / 2
    A.cylinder("Beacon_Base", 0.2, 0.7, CF(0, spec["RoofY"] + 0.45, z) @ AXIS_Y, "SafetyBlack")
    A.ball("Beacon", 0.6, CF(0, spec["RoofY"] + 0.7, z), "Indicator", "Neon", "Light")
    A.cylinder("SpareTyre", 0.7, 2.4, CF(-1.4, bed + 0.35, cab + 3.2) @ AXIS_Y, "Rubber", None, "Rubber")
    A.box("Jerrycan", (0.5, 1.0, 0.8), CF(2.6, bed + 0.5, cab + 1.0), "ToolRed", None, "Metal")


def tow_flatbed_gear(A):
    spec, layout = SPECS["tow_flatbed"], LAYOUTS["tow_flatbed"]
    W, cab, tail = spec["HalfWidth"], spec["CabBackZ"], spec["TailZ"]
    deckY = spec["ArchTopY"] + 0.4
    df, db = cab + 0.6, tail + 0.4
    dcf = CF(0, deckY, (df + db) / 2)
    dl = db - df
    A.box("Deck", (2 * W - 0.2, 0.3, dl), dcf, "Steel", "DiamondPlate", "Metal")
    rr_z = layout["Wheelbase"] / 2
    for s in (-1, 1):
        A.box("Deck_Rails", (0.25, 0.35, dl), dcf @ CF(s * (W - 0.1), 0.25, 0), "Safety", "Metal", "Paint")
        for i in range(6):
            z = -dl / 2 + 0.6 + i * (dl - 1.2) / 5
            A.box("Deck_RailStripes", (0.27, 0.37, 0.4), dcf @ CF(s * (W - 0.1), 0.25, z), "SafetyBlack", bevel=0)
            A.box("TieDowns", (0.2, 0.15, 0.35), dcf @ CF(s * (W - 0.55), 0.2, z), "SteelDark", "Metal", "Metal", bevel=0)
        A.span("Deck_Supports", IDENTITY, s * 1.3, s * 2.0, spec["SillY"] + 0.9, deckY - 0.15, df + 0.5, db - 0.5, "SafetyBlack", "Metal", "Metal")
        A.span("Toolboxes", IDENTITY, s * 2.0, s * (W - 0.1), spec["SillY"] + 0.3, deckY - 0.2, cab + 0.6, rr_z - 2.4, "Steel", "DiamondPlate", "Metal")
    A.wedge("Deck_RampLip", (2 * W - 0.4, 0.3, 1.2), CF(0, deckY - 0.3, db + 0.6) @ Angles(0, math.pi, 0), "Steel", "DiamondPlate", "Metal")
    rz = cab + 0.45
    for s in (-1, 1):
        A.span("HeadacheRack", IDENTITY, s * (W - 0.5), s * (W - 0.15), deckY, spec["RoofY"] + 0.5, rz - 0.2, rz + 0.2, "SafetyBlack", "Metal", "Metal")
        A.box("WorkLights", (0.6, 0.4, 0.2), CF(s * (W - 0.9), spec["RoofY"] + 0.3, rz + 0.25), "WorkLight", "Neon", "Light")
    for i in range(4):
        y = deckY + 0.6 + i * (spec["RoofY"] - deckY) / 3.5
        A.span("HeadacheRack", IDENTITY, -(W - 0.5), W - 0.5, y, y + 0.2, rz - 0.1, rz + 0.1, "SafetyBlack", "Metal", "Metal")
    A.cylinder("Winch_Drum", 1.6, 0.8, CF(0, deckY + 0.55, cab + 1.3), "SteelDark", "Metal", "Metal")
    A.box("Winch_Motor", (0.6, 0.6, 0.6), CF(1.2, deckY + 0.55, cab + 1.3), "Safety", None, "Paint")
    _light_bar(A, spec, 4.4)
    _stripe(A, spec, "White")


def tow_wrecker_gear(A):
    spec, layout = SPECS["tow_wrecker"], LAYOUTS["tow_wrecker"]
    W, C, cab, tail = spec["HalfWidth"], spec["CoreHalf"], spec["CabBackZ"], spec["TailZ"]
    paint = "tow_wrecker"
    ra = layout["Wheelbase"] / 2
    ah, sill, belt, at = spec["ArchHalf"], spec["SillY"], spec["BeltY"], spec["ArchTopY"]
    for s in (-1, 1):
        A.span("Body", IDENTITY, s * C, s * W, sill + 0.2, belt, cab + 0.1, ra - ah, paint, None, "Paint")
        n = (ra - ah - cab - 0.6) / 2
        for i in range(2):
            z0 = cab + 0.4 + i * n
            A.span("Locker_Doors", IDENTITY, s * W, s * (W + 0.05), sill + 0.5, belt - 0.3, z0, z0 + n - 0.2, "Steel", "DiamondPlate", "Metal")
        A.span("Body", IDENTITY, s * C, s * W, sill + 1.2, belt, ra + ah, tail - 0.4, paint, None, "Paint")
    A.span("Wrecker_Deck", IDENTITY, -C, C, at - 0.2, at + 0.1, cab + 0.1, tail - 0.4, "Steel", "DiamondPlate", "Metal")
    turret = V(0, at + 0.1, ra - 1.0)
    A.cylinder("Boom_Turret", 1.2, 2.6, CF(turret + V(0, 0.6, 0)) @ AXIS_Y, "SafetyBlack", "Metal", "Metal")
    base = turret + V(0, 1.4, 0)
    tip = V(0, spec["RoofY"] + 3.2, tail + 1.6)
    A.beam("Boom_Outer", IDENTITY, base, base.lerp(tip, 0.65), 0.9, paint, "Metal", "Paint")
    A.beam("Boom_Inner", IDENTITY, base.lerp(tip, 0.55), tip, 0.6, "Safety", "Metal", "Metal")
    for s in (-1, 1):
        A.beam("Boom_Rams", IDENTITY, turret + V(s * 0.55, 0.9, 1.0), base.lerp(tip, 0.45) + V(s * 0.55, 0, 0), 0.3, "Chrome", "Metal", "Metal", True)
    A.cylinder("Boom_Sheave", 0.4, 0.9, CF(tip), "SafetyBlack", "Metal", "Metal")
    _hook_and_cable(A, tip, sill + 1.0)
    ay = sill + 0.2
    A.span("Underlift", IDENTITY, -0.4, 0.4, ay, ay + 0.5, tail - 1.0, tail + 2.6, "SafetyBlack", "Metal", "Metal")
    A.span("Underlift_Bar", IDENTITY, -2.4, 2.4, ay, ay + 0.45, tail + 2.3, tail + 2.8, "Safety", "Metal", "Metal")
    for s in (-1, 1):
        A.span("Underlift_Bar", IDENTITY, s * 1.8, s * 2.3, ay, ay + 0.35, tail + 2.8, tail + 4.0, "Safety", "Metal", "Metal")
    for s in (-1, 1):
        for i in range(3):
            x = s * (C + 0.3 + i * (W - C - 0.6) / 3)
            A.box("Chevrons_Yellow" if i % 2 == 0 else "Chevrons_Black", (0.35, 0.9, 0.05),
                  CF(x, sill + 1.9, tail - 0.37) @ Angles(0, 0, s * math.radians(35)),
                  "Safety" if i % 2 == 0 else "SafetyBlack")
    _light_bar(A, spec, 4.6)
    _stripe(A, spec, "SafetyBlack")


# ------------------------------------------------------------------------------ asset builders
def car_hatch():
    A = Asset("car_hatch", PIVOT)
    build_body(A, "car_hatch")
    return A


def car_pickup():
    A = Asset("car_pickup", PIVOT)
    build_body(A, "car_pickup")
    return A


def tow_rusty():
    A = Asset("tow_rusty", PIVOT)
    A.weathering = (0.45, seeded(11))
    A.segments = 2  # trucks carry tow gear too; 2-segment rounds on the shell
    build_body(A, "tow_rusty")
    A.segments = 1  # tow gear: single chamfers keep the truck under the 10k budget
    tow_rusty_gear(A)
    return A


def tow_flatbed():
    A = Asset("tow_flatbed", PIVOT)
    A.segments = 2  # trucks carry tow gear too; 2-segment rounds on the shell
    build_body(A, "tow_flatbed")
    A.segments = 1  # tow gear: single chamfers keep the truck under the 10k budget
    tow_flatbed_gear(A)
    return A


def tow_wrecker():
    A = Asset("tow_wrecker", PIVOT)
    A.segments = 2  # trucks carry tow gear too; 2-segment rounds on the shell
    build_body(A, "tow_wrecker")
    A.segments = 1  # tow gear: single chamfers keep the truck under the 10k budget
    tow_wrecker_gear(A)
    return A


def _wreck(spec_id, seed):
    rng = seeded(seed)
    A = Asset(f"Wreck_{spec_id}", PIVOT + " (wreck: weathered, no interior)")
    A.weathering = (0.85, seeded(seed + 1))
    smash = {g for g in ("Glass_Windshield", "Glass_Side", "Glass_SideFront", "Glass_SideRear",
                         "Glass_Rear", "Glass_Back") if rng.random() < 0.5}
    build_body(A, spec_id, hood_open=rng.random() < 0.5, interior=False,
               lose_door=rng.choice(["L", "R"]), lose_hood=rng.random() < 0.35, smash=smash)
    return A


def wreck_car_hatch():
    return _wreck("car_hatch", 21)


def wreck_car_pickup():
    return _wreck("car_pickup", 34)
