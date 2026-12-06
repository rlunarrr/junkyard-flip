"""Part models (port of PartModels.luau). Pivot = mounting point:
  Engine, Gearbox, Radiator  bottom centre, front faces -Z
  Wheels                     hub centre, axle along X, outer face +X
  Suspension                 lower mount (hub height, inboard), strut grows up +Y
  Exhaust                    tailpipe tip; the pipe runs forward along -Z
  TowHitch                   receiver centre
"""

import math

from kit import (AXIS_Y, AXIS_Z, CF, IDENTITY, V, Angles, Asset, brand_color, lookAt, pos, seeded)
from layouts import LAYOUTS

PIVOTS = {
    "Engine": "bottom centre (mounting point), front of the part faces -Z",
    "Gearbox": "bottom centre (mounting point), front of the part faces -Z",
    "Radiator": "bottom centre (mounting point), core faces -Z",
    "Wheels": "hub centre, axle along X, outer face +X",
    "Suspension": "lower mount at hub height (inboard), strut grows up +Y",
    "Exhaust": "tailpipe tip; the pipe runs forward along -Z under the car",
    "TowHitch": "receiver centre at the TowHitch socket, ball towards +Z",
    "Frame": "bike chassis origin: centred between the hubs at hub height, forward -Z",
}


# ------------------------------------------------------------------------------ engines
def inline_engine(A, p):
    w, h, d, cyl = p["W"], p["H"], p["D"], p["Cylinders"]
    brand = brand_color(p.get("Brand"))
    A.roundBox("OilPan", (w - 0.9, 0.35, d - 0.5), CF(0, 0.175, 0), "SteelDark", "Metal", "Metal", 0.12)
    A.roundBox("Block", (d, h * 0.42, w * 0.62), CF(0, 0.35 + h * 0.21, 0) @ AXIS_Z, "Steel", "Metal", "Metal", 0.24)
    A.roundBox("Head", (w * 0.58, h * 0.78 - 0.35 - h * 0.42, d - 0.2), CF(0, (0.35 + h * 0.42 + h * 0.78) / 2, 0), "SteelDark", "Metal", "Metal", 0.1)
    A.span("TrimBand", IDENTITY, -w * 0.3, w * 0.3, h * 0.78, h * 0.82, -(d / 2 - 0.12), d / 2 - 0.12, "Steel", None, "Trim", bevel=0)
    A.roundBox("ValveCover", (d - 0.35, h * 0.14, w * 0.5), CF(0, h * 0.89, 0) @ AXIS_Z, brand, None, "Brand", 0.12)
    for i in range(1, cyl + 1):
        z = -d / 2 + (i - 0.5) * d / cyl
        A.cylinder("PlugBoots", 0.3, 0.2, CF(0, h * 0.98, z) @ AXIS_Y, "Black", segs=6)
        A.beam("Intake", IDENTITY, V(-w * 0.27, h * 0.72, z), V(-w * 0.47, h * 0.58, z), 0.3, "Aluminium", "Metal", "Metal", True)
        A.beam("ExhaustHeaders", IDENTITY, V(w * 0.27, h * 0.62, z), V(w * 0.45, h * 0.42, z * 0.6), 0.26, "CopperPipe", "Metal", "Metal", True)
    A.cylinder("Intake", d * 0.85, 0.55, CF(-w * 0.47, h * 0.56, 0) @ AXIS_Z, "Aluminium", "Metal", "Metal", segs=8)
    A.cylinder("ExhaustHeaders", 0.9, 0.36, CF(w * 0.45, h * 0.38, d * 0.1) @ AXIS_Y, "CopperPipe", "Metal", "Metal", segs=8)
    A.cylinder("CrankPulley", 0.15, 0.75, CF(0, h * 0.32, -d / 2 - 0.08) @ AXIS_Z, "SteelDark", "Metal", segs=12, bevel=0)
    A.cylinder("Alternator", 0.55, 0.65, CF(w * 0.3, h * 0.6, -d / 2 + 0.25) @ AXIS_Z, "Aluminium", "Metal", "Metal", segs=10)
    A.box("DriveBelt", (0.12, h * 0.36, 0.08), CF(w * 0.15, h * 0.46, -d / 2 - 0.12) @ Angles(0, 0, math.radians(-35)), "Black")
    A.cylinder("AirFilter", 0.3, 1.0, CF(-w * 0.12, h * 1.0 + 0.1, -d * 0.25) @ AXIS_Y, "Black", segs=12)
    A.cylinder("AirFilter_Lid", 0.08, 1.05, CF(-w * 0.12, h * 1.0 + 0.27, -d * 0.25) @ AXIS_Y, brand, None, "Brand", segs=12)
    if p.get("Turbo"):
        snail = CF(w * 0.58, h * 0.55, d * 0.12)
        A.cylinder("Turbo", 0.45, 0.95, snail, "Aluminium", "Metal", "Metal", segs=10)
        A.cylinder("Turbo_Hot", 0.4, 0.75, snail @ CF(-0.35, 0, 0), "CopperPipe", "Metal", "Metal", segs=10)
        A.cylinder("Turbo", 0.45, 0.5, snail @ CF(0, 0.2, -0.45) @ AXIS_Z, "Aluminium", "Metal", "Metal", segs=8)
        A.beam("Turbo_Pipe", IDENTITY, pos(snail) + V(0, 0.4, 0), V(-w * 0.12, h * 1.05, -d * 0.25), 0.3, brand, None, "Brand", True)


def v_engine(A, p):
    w, h, d, cyl = p["W"], p["H"], p["D"], p["Cylinders"]
    brand = brand_color(p.get("Brand"))
    A.span("OilPan", IDENTITY, -(w / 2 - 0.7), w / 2 - 0.7, 0, 0.4, -(d / 2 - 0.3), d / 2 - 0.3, "SteelDark", "Metal", "Metal")
    A.roundBox("Block", (d, h * 0.3, w * 0.55), CF(0, 0.4 + h * 0.15, 0) @ AXIS_Z, "Steel", "Metal", "Metal", 0.2)
    per = cyl // 2
    for s in (-1, 1):
        bank = CF(s * w * 0.24, h * 0.62, 0) @ Angles(0, 0, -s * math.radians(35))
        A.box("Block", (w * 0.3, h * 0.36, d), bank, "Steel", "Metal", "Metal", bevel=0.04)
        A.roundBox("ValveCovers", (d - 0.3, 0.26, w * 0.28), bank @ CF(0, h * 0.18 + 0.12, 0) @ AXIS_Z, brand, None, "Brand", 0.1)
        A.box("TrimBands", (w * 0.31, 0.05, d - 0.1), bank @ CF(0, h * 0.18, 0), "Steel", None, "Trim", bevel=0)
        for i in range(1, per + 1):
            z = -d / 2 + (i - 0.5) * d / per
            A.beam("ExhaustHeaders", IDENTITY, V(s * w * 0.38, h * 0.55, z), V(s * w * 0.52, h * 0.3, z * 0.7), 0.26, "CopperPipe", "Metal", "Metal", True)
            A.box("PlugBoots", (0.3, 0.18, 0.18), bank @ CF(w * 0.15 * s, h * 0.2, z), "Black", bevel=0)
        A.cylinder("ExhaustHeaders", 0.9, 0.38, CF(s * w * 0.52, h * 0.22, d * 0.15) @ AXIS_Y, "CopperPipe", "Metal", "Metal", segs=8)
    A.span("IntakeManifold", IDENTITY, -w * 0.17, w * 0.17, h * 0.6, h * 0.82, -(d / 2 - 0.3), d / 2 - 0.3, "Aluminium", "Metal", "Metal")
    A.cylinder("AirCleaner", 0.35, 1.7 if cyl >= 8 else 1.4, CF(0, h * 0.82 + 0.2, 0) @ AXIS_Y, "Chrome", "Metal", "Metal", segs=14)
    A.cylinder("AirCleaner_Nut", 0.2, 0.25, CF(0, h * 0.82 + 0.45, 0) @ AXIS_Y, brand, None, "Brand", segs=6)
    A.cylinder("CrankPulley", 0.15, 0.85, CF(0, h * 0.3, -d / 2 - 0.08) @ AXIS_Z, "SteelDark", "Metal", segs=12, bevel=0)
    A.cylinder("IntakeManifold", 0.3, 0.55, CF(0, h * 0.55, -d / 2 - 0.1) @ AXIS_Z, "Aluminium", "Metal", "Metal", segs=8)
    A.cylinder("Alternator", 0.55, 0.7, CF(w * 0.32, h * 0.72, -d / 2 + 0.25) @ AXIS_Z, "Aluminium", "Metal", "Metal", segs=10)


# ------------------------------------------------------------------------------ gearboxes
def gearbox(A, p):
    L, k = p["L"], p.get("Scale", 1)
    brand = brand_color(p.get("Brand"))
    front = -L / 2
    A.cylinder("Case", 0.7 * k, 1.45 * k, CF(0, 0.75 * k, front + 0.35 * k) @ AXIS_Z, "Aluminium", "Metal", "Metal", segs=14)
    A.cylinder("Case", 0.4 * k, 1.1 * k, CF(0, 0.7 * k, front + 0.85 * k) @ AXIS_Z, "Aluminium", "Metal", "Metal", segs=12)
    A.cylinder("TrimRing", 0.08, 1.5 * k, CF(0, 0.75 * k, front + 0.05) @ AXIS_Z, "Steel", None, "Trim", segs=14)
    cl = L - 1.1 * k
    A.roundBox("Case", (cl, 0.85 * k, 0.95 * k), CF(0, 0.55 * k, front + 1.05 * k + cl / 2) @ AXIS_Z, "Aluminium", "Metal", "Metal", 0.2 * k)
    for i in range(1, 4):
        z = front + 1.05 * k + i * cl / 4
        A.box("Case_Ribs", (1.0 * k, 0.9 * k, 0.08), CF(0, 0.55 * k, z), "Steel", "Metal", "Metal")
    A.cylinder("TailShaft", 0.5, 0.35 * k, CF(0, 0.55 * k, L / 2 + 0.1) @ AXIS_Z, "SteelDark", "Metal", "Metal", segs=8)
    A.box("BrandPlate", (0.06, 0.35 * k, 0.8 * k), CF(0.49 * k, 0.6 * k, front + 1.1 * k + cl / 2), brand, None, "Brand")
    if p.get("Auto"):
        A.span("FluidPan", IDENTITY, -0.45 * k, 0.45 * k, 0, 0.15 * k, front + 1.2 * k, L / 2 - 0.3, "SteelDark", "Metal", "Metal")
        for s in (-1, 1):
            A.beam("CoolerLines", IDENTITY, V(s * 0.45 * k, 0.4 * k, front + 1.4 * k), V(s * 0.45 * k, 0.9 * k, front - 0.2), 0.1, "Hose", None, None, True)
        A.box("Solenoid", (0.4, 0.3, 0.5), CF(-0.55 * k, 0.4 * k, L * 0.1), brand, None, "Brand")
    else:
        top = V(0, 0.95 * k, front + 1.3 * k + cl * 0.3)
        lever = 0.55 if p.get("Sport") else 0.85
        A.box("ShifterBoot", (0.4, 0.2, 0.4), CF(top), "Black")
        A.beam("ShiftLever", IDENTITY, top, top + V(0, lever, -0.1), 0.12, "Chrome", "Metal", "Metal", True)
        if p.get("Sport"):
            A.ball("ShiftKnob", 0.34, CF(top + V(0, lever, -0.1)), brand, None, "Brand")
        else:
            A.ball("ShifterBoot", 0.28, CF(top + V(0, lever, -0.1)), "Black")


# ------------------------------------------------------------------------------ wheels
def tyre_profile(rim_r, tr, face, rs=0.34, n=4):
    """Rounded tyre cross-section (r, x): bulged sidewalls, round shoulders, flat tread."""
    half = []
    half.append((rim_r + 0.02, -face + 0.1))
    half.append((rim_r + (tr - rim_r) * 0.3, -face - 0.03))
    half.append((rim_r + (tr - rim_r) * 0.6, -face - 0.02))
    for k in range(n + 1):
        t = (math.pi / 2) * k / n
        half.append((tr - rs + rs * math.sin(t), -face + rs - rs * math.cos(t)))
    other = [(r, -x) for r, x in reversed(half)]
    return half + other


def wheel(A, p, layout):
    r, w = layout["WheelRadius"], layout["WheelWidth"]
    brand = brand_color(p.get("Brand"))
    style = p["Style"]
    face = w / 2
    tr = r - 0.1 if style == "Offroad" else r
    # tyre: rounded lathe profile, open in the middle for the rim
    rim_r = 2 * r * 0.62 / 2
    A.lathe("Tyre", tyre_profile(rim_r, tr, face), IDENTITY, "Rubber", None, "Rubber",
            segs=20 if style == "Offroad" else 24, closed=True)
    if style == "Offroad":
        for i in range(12):
            a = i / 12 * 2 * math.pi
            off = w * 0.22 if i % 2 == 0 else -w * 0.22
            A.box("Tyre_Tread", (w * 0.5, 0.24, 0.7), Angles(a, 0, 0) @ CF(off, tr + 0.02, 0), "Rubber", None, "Rubber", bevel=0)
    A.ring("SidewallStripe", CF(face + 0.01, 0, 0), 2 * tr - 0.42, 0.1, 0.03, 12 if style == "Offroad" else 16, "Steel", None, "Trim")
    rimD = 2 * r * 0.62
    if style == "Steel":
        A.lathe("Rim", [(0, -0.25), (rimD / 2 + 0.03, -0.25), (rimD / 2 + 0.03, face - 0.05),
                        (rimD / 2 - 0.05, face + 0.03), (rimD / 2 - 0.2, face - 0.08), (rimD * 0.3, face - 0.05),
                        (0, face - 0.05)], IDENTITY, "SteelDark", "Metal", "Metal", segs=16)
        A.lathe("Hubcap", [(0, face - 0.06), (rimD * 0.41, face - 0.06), (rimD * 0.41, face + 0.06),
                           (rimD * 0.33, face + 0.13), (0, face + 0.15)], IDENTITY, "Chrome", "Metal", "Metal", segs=16)
        for i in range(8):
            a = i / 8 * 2 * math.pi
            A.box("Hubcap_Vents", (0.04, 0.1, rimD * 0.16), CF(face + 0.12, 0, 0) @ Angles(a, 0, 0) @ CF(0, rimD * 0.26, 0), "SteelDark", "Metal", bevel=0)
        A.cylinder("Hubcap_Badge", 0.06, rimD * 0.22, CF(face + 0.16, 0, 0), brand, None, "Brand", segs=12)
    elif style == "Alloy5":
        A.lathe("Rim_Barrel", [(0, -0.3), (rimD / 2, -0.3), (rimD / 2, face - 0.06), (0, face - 0.06)], IDENTITY, "Black", segs=16)
        A.ring("Rim_Lip", CF(face + 0.0, 0, 0), rimD + 0.1, 0.16, 0.14, 16, "Aluminium", "Metal", "Metal")
        for i in range(5):
            a = i / 5 * 2 * math.pi
            A.prism_xy("Spokes", [(-0.16, 0), (0.16, 0), (0.1, rimD / 2 - 0.03), (-0.1, rimD / 2 - 0.03)],
                       -0.07, 0.07, "Aluminium", "Metal", "Metal",
                       cf=CF(face - 0.02, 0, 0) @ Angles(a, 0, 0) @ Angles(0, math.pi / 2, 0), bevel=0)
        A.cylinder("CentreCap", 0.12, rimD * 0.25, CF(face + 0.04, 0, 0), brand, None, "Brand", segs=12)
        A.cylinder("BrakeDisc", 0.1, rimD * 0.8, CF(face - 0.35, 0, 0), "Steel", "Metal", segs=16)
        A.box("BrakeCaliper", (0.3, 0.5, 0.35), CF(face - 0.27, rimD * 0.3, -rimD * 0.12), brand, None, "Brand")
    else:  # SteelWork
        A.lathe("Rim", [(0, -0.25), (rimD / 2 + 0.03, -0.25), (rimD / 2 + 0.03, face - 0.02),
                        (0, face - 0.02)], IDENTITY, "White", "Metal", "Metal", segs=16)
        for i in range(5):
            a = i / 5 * 2 * math.pi
            A.cylinder("Rim_Holes", 0.04, rimD * 0.16, CF(face, 0, 0) @ Angles(a, 0, 0) @ CF(0, rimD * 0.32, 0), "Black", segs=6)
        A.cylinder("Hub", 0.3, rimD * 0.35, CF(face + 0.1, 0, 0), brand, "Metal", "Brand", segs=12)
        for i in range(5):
            a = i / 5 * 2 * math.pi
            A.cylinder("LugNuts", 0.12, 0.12, CF(face + 0.26, 0, 0) @ Angles(a, 0, 0) @ CF(0, rimD * 0.12, 0), "Chrome", "Metal", "Metal", segs=6)


# ------------------------------------------------------------------------------ suspension
def suspension(A, p):
    brand = brand_color(p.get("Brand"))
    kind = p["Kind"]
    if kind == "Leaf":
        for i in range(4):
            ln = 3.6 - i * 0.6
            A.box("Leaves_Top" if i == 0 else "Leaves", (0.55, 0.12, ln), CF(0, 0.1 - i * 0.13, 0), "SteelDark" if i == 0 else "Steel", "Metal", "Metal")
        A.box("ClampPlate", (0.7, 0.12, 0.8), CF(0, 0.22, 0), brand, None, "Brand")
        A.box("Spacer", (0.6, 0.3, 0.6), CF(0, 0.43, 0), "Steel", None, "Trim")
        for s in (-1, 1):
            A.box("UBolts", (0.08, 0.9, 0.08), CF(s * 0.32, 0.1, 0.3), "Chrome", "Metal", "Metal")
            A.box("UBolts", (0.08, 0.9, 0.08), CF(s * 0.32, 0.1, -0.3), "Chrome", "Metal", "Metal")
            A.box("Leaves_Top", (0.5, 0.5, 0.15), CF(0, 0.3, s * 1.85), "SteelDark", "Metal", "Metal")
        A.beam("Leaves_Top", IDENTITY, V(-0.1, 0.2, 0.7), V(-0.1, 1.7, 1.3), 0.3, "SteelDark", "Metal", "Metal", True)
        return
    lifted, lowered = kind == "LiftKit", kind == "Coilover"
    h = 2.6 if lifted else 1.75 if lowered else 2.1
    A.cylinder("Damper_Body", h * 0.55, 0.38, CF(0, h * 0.275, 0) @ AXIS_Y, brand if lowered else "SteelDark", "Metal", "Brand" if lowered else "Metal", segs=10)
    A.cylinder("Damper_Rod", h * 0.5, 0.15, CF(0, h * 0.75, 0) @ AXIS_Y, "Chrome", "Metal", "Metal", segs=8)
    A.cylinder("SpringSeat", 0.1, 0.95, CF(0, h * 0.3, 0) @ AXIS_Y, "Steel", None, "Trim", segs=14)
    A.cylinder("Mounts", 0.18, 0.95, CF(0, h, 0) @ AXIS_Y, "SteelDark", "Metal", "Metal", segs=14)
    A.coil("Spring", CF(0, h * 0.32, 0), h * 0.62, 1.0 if lifted else 0.85, 6 if lowered else 5, 0.13,
           "Chrome" if lowered else brand, "Metal", "Metal" if lowered else "Brand")
    A.cylinder("Mounts", 0.35, 0.3, IDENTITY, "SteelDark", "Metal", "Metal", segs=8)
    if lowered:
        A.cylinder("AdjustCollars", 0.12, 0.6, CF(0, h * 0.24, 0) @ AXIS_Y, "Aluminium", "Metal", "Metal", segs=10)
        A.cylinder("AdjustCollars", 0.12, 0.6, CF(0, h * 0.18, 0) @ AXIS_Y, "Aluminium", "Metal", "Metal", segs=10)
    if lifted:
        A.box("LiftBlock", (0.8, 0.45, 0.8), CF(0, h + 0.3, 0), brand, None, "Brand")
        A.cylinder("Reservoir", 0.8, 0.3, CF(0.4, h * 0.6, 0.25) @ AXIS_Y, "Aluminium", "Metal", "Metal", segs=8)
        A.beam("ReservoirHose", IDENTITY, V(0.4, h * 0.4, 0.25), V(0.1, h * 0.3, 0.1), 0.08, "Hose", None, None, True)


# ------------------------------------------------------------------------------ exhausts
def exhaust(A, p, layout):
    brand = brand_color(p.get("Brand"))
    tip = V(*layout["Sockets"]["Exhaust"])
    gz = layout["Sockets"].get("Gearbox", (0, 0, -2))[2]
    L = max(3, tip.z - gz)
    fx = -tip.x
    kind = p["Kind"]
    pc = "Steel" if kind == "Twin" else "SteelDark"
    front = V(fx, 0.25, -L)
    if kind == "SideStack":
        tz = -min(6, L - 1)
        A.beam("Pipes", IDENTITY, front, V(fx * 0.5, 0.15, tz), 0.34, pc, "Metal", "Metal", True)
        A.roundBox("Pipes", (1.8, 0.65, 0.95), CF(fx * 0.4, 0.15, tz + 2.0) @ AXIS_Z, pc, "Metal", "Metal", 0.25)
        A.box("Muffler_Label", (0.05, 0.35, 0.9), CF(fx * 0.4 + 0.49, 0.15, tz + 2.0), brand, None, "Brand")
        A.beam("Pipes", IDENTITY, V(fx * 0.5, 0.15, tz), V(2.3, 0.15, tz), 0.34, pc, "Metal", "Metal", True)
        for dz in (-0.25, 0.25):
            A.cylinder("Tips", 0.7, 0.42, CF(2.4, 0.2, tz + dz), "Chrome", "Metal", "Metal", segs=10)
        A.cylinder("TipTrim", 0.08, 0.5, CF(2.0, 0.2, tz), "Steel", None, "Trim", segs=10)
        return
    mz = -1.2 if kind == "Twin" else -L * 0.4
    A.beam("Pipes", IDENTITY, front, V(0, 0.05, mz - 1.0), 0.32, pc, "Metal", "Metal", True)
    A.cylinder("Pipes" if pc == "Steel" else "Catalyst", 1.0, 0.55, CF(fx * 0.6, 0.2, -L * 0.75) @ AXIS_Z, "Steel", "Metal", "Metal", segs=10)
    if kind == "Twin":
        A.roundBox("Pipes", (2.2, 0.6, 1.2), CF(-0.2, 0.05, mz), "Steel", "Metal", "Metal", 0.25)
        A.box("RearBox_Label", (0.9, 0.3, 0.05), CF(-0.2, 0.05, mz + 0.61), brand, None, "Brand")
        A.cylinder("Pipes", 1.2, 0.5, CF(fx * 0.3, 0.1, -L * 0.45) @ AXIS_Z, "Steel", "Metal", "Metal", segs=10)
        for dx in (-0.55, 0.15):
            A.beam("Pipes", IDENTITY, V(dx, 0.05, mz + 0.5), V(dx, 0.05, 0), 0.3, "Steel", "Metal", "Metal", True)
            A.cylinder("Tips", 0.55, 0.48, CF(dx, 0.05, 0.05) @ AXIS_Z, "Chrome", "Metal", "Metal", segs=10)
            A.cylinder("TipTrim", 0.06, 0.52, CF(dx, 0.05, -0.25) @ AXIS_Z, "Steel", None, "Trim", segs=10)
        return
    A.roundBox("Pipes", (1.8, 0.6, 0.9), CF(0, 0.05, mz) @ AXIS_Z, pc, "Metal", "Metal", 0.25)
    A.box("Muffler_Label", (0.05, 0.3, 0.8), CF(0.46, 0.05, mz), brand, None, "Brand")
    A.cylinder("MufflerBand", 0.1, 0.95, CF(0, 0.05, mz + 0.5) @ AXIS_Z, "Steel", None, "Trim", segs=12)
    kink = V(0.25, -0.1, -0.8) if kind == "Tailpipe" else V(0, 0, -0.8)
    A.beam("Pipes", IDENTITY, V(0, 0.05, mz + 0.9), kink, 0.28, pc, "Metal", "Metal", True)
    A.beam("Pipes", IDENTITY, kink, V(0, 0, 0), 0.28, pc, "Metal", "Metal", True)
    A.cylinder("Tips", 0.3, 0.36, CF(0, 0, 0) @ AXIS_Z, "Steel", "Metal", "Metal", segs=10)
    A.box("Hanger", (0.12, 0.3, 0.12), CF(0, 0.3, mz + 1.2), "Rubber", None, "Rubber")


# ------------------------------------------------------------------------------ radiators
def radiator(A, p):
    w, h, kind = p["W"], p["H"], p["Kind"]
    brand = brand_color(p.get("Brand"))
    depth = 0.5 if kind == "HD" else 0.3 if kind == "Race" else 0.38
    frame = "Aluminium" if kind == "Race" else "SteelDark" if kind == "Dented" else "Steel"
    A.span("Tanks", IDENTITY, -w / 2, w / 2, h - 0.28, h, -depth / 2 - 0.05, depth / 2 + 0.05, frame, "Metal", "Metal")
    A.span("Tanks", IDENTITY, -w / 2, w / 2, 0, 0.28, -depth / 2 - 0.05, depth / 2 + 0.05, frame, "Metal", "Metal")
    A.span("Core", IDENTITY, -(w / 2 - 0.12), w / 2 - 0.12, 0.28, h - 0.28, -depth / 2, depth / 2, "Underbody", "Metal")
    for s in (-1, 1):
        A.span("SideBrackets", IDENTITY, s * (w / 2 - 0.12), s * (w / 2 + 0.02), 0, h, -depth / 2 - 0.06, depth / 2 + 0.06, "Steel", None, "Trim")
    fins = int((w - 0.4) // 0.24)
    rng = seeded(3)
    for i in range(fins):
        x = -(w / 2 - 0.25) + i * (w - 0.5) / max(fins - 1, 1)
        cf = CF(x, h / 2, -depth / 2 - 0.02)
        if kind == "Dented" and fins * 0.35 <= i <= fins * 0.55:
            cf = cf @ CF(0, 0, 0.12) @ Angles(0, 0, math.radians(rng.uniform(-12, 12)))
        A.box("Tanks", (0.06, h - 0.62, 0.06), cf, frame, "Metal", "Metal", bevel=0)
    if kind == "Dented":
        A.box("Dent", (w * 0.22, h * 0.35, 0.05), CF(w * 0.05, h * 0.45, -depth / 2 - 0.03) @ Angles(0, 0, 0.3), "RustDark", "CorrodedMetal")
    A.cylinder("Cap", 0.12, 0.35, CF(w * 0.32, h + 0.06, 0) @ AXIS_Y, brand, None, "Brand", segs=10)
    hose = brand if kind == "Race" else "Hose"
    hrole = "Brand" if kind == "Race" else None
    hname = "Cap" if kind == "Race" else "Hoses"
    A.beam(hname, IDENTITY, V(-w * 0.3, h - 0.15, depth / 2), V(-w * 0.15, h - 0.25, depth / 2 + 1.0), 0.28, hose, None, hrole, True)
    A.beam(hname, IDENTITY, V(w * 0.3, 0.2, depth / 2), V(w * 0.1, 0.35, depth / 2 + 1.0), 0.28, hose, None, hrole, True)
    if kind in ("HD", "Stock"):
        fd = h * (0.82 if kind == "HD" else 0.7)
        A.lathe("FanShroud", [(fd / 2 - 0.08, -0.15), (fd / 2, -0.15), (fd / 2, 0.15), (fd / 2 - 0.08, 0.15)],
                CF(0, h / 2, depth / 2 + 0.2) @ AXIS_Z, "Black", segs=16, closed=True)
        for i in range(5):
            a = i / 5 * 2 * math.pi
            A.box("FanBlades", (0.3, fd * 0.42, 0.05), CF(0, h / 2, depth / 2 + 0.3) @ Angles(0, 0, a) @ CF(0, fd * 0.22, 0) @ Angles(0, 0.4, 0),
                  brand if kind == "HD" else "SteelDark", None, "Brand" if kind == "HD" else None, bevel=0)
    if kind == "HD":
        A.box("BrandPlate", (0.9, 0.18, 0.05), CF(0, h - 0.14, -depth / 2 - 0.08), brand, None, "Brand")


def tow_hitch(A, p):
    brand = brand_color(p.get("Brand"))
    A.span("Receiver", IDENTITY, -0.3, 0.3, -0.3, 0.3, -1.0, 0.3, "SafetyBlack", "Metal", "Metal")
    A.span("Receiver", IDENTITY, -2.2, 2.2, -0.15, 0.25, -1.0, -0.6, "SafetyBlack", "Metal", "Metal")
    A.span("Drawbar", IDENTITY, -0.22, 0.22, -0.2, 0.2, 0.3, 1.0, "Chrome", "Metal", "Metal")
    A.ball("Drawbar", 0.5, CF(0, 0.45, 0.8), "Chrome", "Metal", "Metal")
    A.box("TrimPin", (0.7, 0.08, 0.08), CF(0, 0, 0.1), "Steel", None, "Trim")
    A.box("Cover", (0.5, 0.06, 0.4), CF(0, 0.33, -0.2), brand, None, "Brand")


# ------------------------------------------------------------------------------ e-bike frame (for the wreck)
BB, HT_B, HT_T, ST_T = V(0, -0.35, 0.35), V(0, 0.9, -1.55), V(0, 1.95, -1.85), V(0, 1.85, 0.95)
REAR_HUB, FRONT_HUB = V(0, 0, 2.3), V(0, 0, -2.3)


def bike_frame(A, p):
    trail = p.get("Kind") == "Trail"
    t = 0.32 if trail else 0.24
    paint = "bike_ebike"
    brand = brand_color(p.get("Brand"))
    O = IDENTITY
    tte = ST_T + (V(0, -0.45, -0.1) if trail else V(0, -0.15, 0))
    A.beam("Frame", O, BB, HT_B, t + 0.14, paint, "Metal", "Paint", True)
    A.beam("Frame", O, BB, ST_T, t, paint, "Metal", "Paint", True)
    if trail:
        A.beam("Frame", O, tte, HT_T + V(0, -0.15, 0), t, paint, "Metal", "Paint", True)
    else:
        A.beam("Frame", O, BB + V(0, 0.5, -0.2), HT_B + V(0, 0.4, -0.05), t, paint, "Metal", "Paint", True)
    A.beam("Frame", O, HT_B, HT_T, t + 0.12, paint, "Metal", "Paint", True)
    for s in (-1, 1):
        hub = REAR_HUB + V(s * 0.28, 0, 0)
        A.beam("Frame", O, BB + V(s * 0.15, 0, 0), hub, t * 0.7, paint, "Metal", "Paint", True)
        A.beam("Frame", O, ST_T + V(s * 0.12, -0.25, 0), hub, t * 0.6, paint, "Metal", "Paint", True)
        A.beam("Fork", O, HT_B + V(s * 0.2, 0, 0), FRONT_HUB + V(s * 0.28, 0, 0), 0.26 if trail else 0.18, "SteelDark" if trail else "Steel", "Metal", "Metal", True)
    A.box("Decal", (t + 0.16, 0.25, 0.9), lookAt(BB.lerp(HT_B, 0.7), HT_B), brand, None, "Brand")
    A.box("TrimBand", (t + 0.18, t + 0.18, 0.1), lookAt(BB.lerp(ST_T, 0.75), ST_T), "Steel", None, "Trim")
    bc = HT_T + V(0, 0.3, -0.1)
    A.beam("Cockpit", O, HT_T, bc, 0.2, "SteelDark", "Metal", "Metal", True)
    bh = 1.25 if trail else 1.0
    A.cylinder("Cockpit", 2 * bh, 0.16, CF(bc), "SteelDark", "Metal", "Metal", segs=8)
    for s in (-1, 1):
        A.cylinder("Grips", 0.5, 0.24, CF(bc + V(s * (bh - 0.2), 0, 0)), "Black", segs=8)
    A.beam("Cockpit", O, ST_T, ST_T + V(0, 0.45, 0.08), 0.16, "SteelDark", "Metal", "Metal", True)
    A.roundBox("Grips", (0.55, 0.22, 1.1), CF(ST_T + V(0, 0.55, 0.05)), "Black", None, None, 0.1)
    A.cylinder("Chainring", 0.06, 0.9, CF(BB + V(0.3, 0, 0)), "Steel", "Metal", "Metal", segs=14)
    for s in (-1, 1):
        pedal = BB + V(s * 0.45, s * 0.55, s * 0.15)
        A.beam("Cockpit", O, BB + V(s * 0.38, 0, 0), pedal, 0.12, "SteelDark", "Metal", "Metal")
        A.box("Grips", (0.45, 0.08, 0.3), CF(pedal + V(s * 0.2, 0, 0)), "Black")


# ------------------------------------------------------------------------------ catalogue
H, PU = "car_hatch", "car_pickup"
CATALOGUE = {
    "hatch_engine_i3": ("Engine", H, inline_engine, dict(Cylinders=3, W=2.8, H=1.8, D=2.3, Brand="Bolt & Co")),
    "hatch_engine_i4_turbo": ("Engine", H, inline_engine, dict(Cylinders=4, W=2.9, H=1.85, D=2.6, Turbo=True, Brand="Vortex")),
    "hatch_gearbox_4spd": ("Gearbox", H, gearbox, dict(L=2.0, Scale=1, Brand="Bolt & Co")),
    "hatch_gearbox_6spd": ("Gearbox", H, gearbox, dict(L=2.2, Scale=1, Sport=True, Brand="Vortex")),
    "hatch_wheels_steel": ("Wheels", H, wheel, dict(Style="Steel", Brand="Ironhide")),
    "hatch_wheels_alloy": ("Wheels", H, wheel, dict(Style="Alloy5", Brand="Kestrel")),
    "hatch_susp_struts": ("Suspension", H, suspension, dict(Kind="Strut", Brand="Ironhide")),
    "hatch_susp_coilovers": ("Suspension", H, suspension, dict(Kind="Coilover", Brand="Kestrel")),
    "hatch_exhaust_single": ("Exhaust", H, exhaust, dict(Kind="Single", Brand="Bolt & Co")),
    "hatch_exhaust_twin": ("Exhaust", H, exhaust, dict(Kind="Twin", Brand="Nordlys")),
    "hatch_radiator_dented": ("Radiator", H, radiator, dict(Kind="Dented", W=3.4, H=1.8, Brand="Ironhide")),
    "hatch_radiator_race": ("Radiator", H, radiator, dict(Kind="Race", W=3.5, H=1.85, Brand="Nordlys")),
    "pickup_engine_v6": ("Engine", PU, v_engine, dict(Cylinders=6, W=3.2, H=1.9, D=2.8, Brand="Ironhide")),
    "pickup_engine_v8": ("Engine", PU, v_engine, dict(Cylinders=8, W=3.4, H=2.0, D=3.2, Brand="Vortex")),
    "pickup_gearbox_5spd": ("Gearbox", PU, gearbox, dict(L=2.2, Scale=1.15, Brand="Ironhide")),
    "pickup_gearbox_auto": ("Gearbox", PU, gearbox, dict(L=2.4, Scale=1.2, Auto=True, Brand="Nordlys")),
    "pickup_wheels_steel": ("Wheels", PU, wheel, dict(Style="SteelWork", Brand="Bolt & Co")),
    "pickup_wheels_offroad": ("Wheels", PU, wheel, dict(Style="Offroad", Brand="Kestrel")),
    "pickup_susp_leaf": ("Suspension", PU, suspension, dict(Kind="Leaf", Brand="Bolt & Co")),
    "pickup_susp_liftkit": ("Suspension", PU, suspension, dict(Kind="LiftKit", Brand="Kestrel")),
    "pickup_exhaust_single": ("Exhaust", PU, exhaust, dict(Kind="Tailpipe", Brand="Bolt & Co")),
    "pickup_exhaust_stack": ("Exhaust", PU, exhaust, dict(Kind="SideStack", Brand="Vortex")),
    "pickup_radiator_stock": ("Radiator", PU, radiator, dict(Kind="Stock", W=3.8, H=2.1, Brand="Ironhide")),
    "pickup_radiator_hd": ("Radiator", PU, radiator, dict(Kind="HD", W=3.9, H=2.2, Brand="Nordlys")),
    "pickup_towhitch": ("TowHitch", PU, tow_hitch, dict(Brand="Ironhide")),
}


def build_part(item_id):
    socket, vehicle, fn, params = CATALOGUE[item_id]
    A = Asset(item_id, PIVOTS[socket])
    if socket == "Engine":
        A.segments = 2  # engines are busy; 2-segment rounds keep them under 1,500 triangles
    layout = LAYOUTS[vehicle]
    if fn in (wheel, exhaust):
        fn(A, params, layout)
    else:
        fn(A, params)
    A.extra["socket"] = socket
    A.extra["vehicle"] = vehicle
    return A
