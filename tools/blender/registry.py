"""Every asset the pipeline can build, keyed by its game model id, with its group."""

import bodies
import garage
import parts
import pieces
import scrapyard

ASSETS = {}
GROUPS = {}


def _reg(group, name, fn):
    ASSETS[name] = fn
    GROUPS.setdefault(group, []).append(name)


_reg("base", "car_hatch", bodies.car_hatch)
_reg("base", "hatch_wheels_steel", lambda: parts.build_part("hatch_wheels_steel"))
_reg("base", "hatch_engine_i3", lambda: parts.build_part("hatch_engine_i3"))
for _id in ("hatch_engine_i4_turbo", "hatch_gearbox_4spd", "hatch_gearbox_6spd", "hatch_wheels_alloy",
            "hatch_susp_struts", "hatch_susp_coilovers", "hatch_exhaust_single", "hatch_exhaust_twin",
            "hatch_radiator_dented", "hatch_radiator_race"):
    _reg("a", _id, lambda _id=_id: parts.build_part(_id))
_reg("b", "car_pickup", bodies.car_pickup)
for _id in [k for k in parts.CATALOGUE if k.startswith("pickup_")]:
    _reg("b", _id, lambda _id=_id: parts.build_part(_id))
_reg("c", "tow_rusty", bodies.tow_rusty)
_reg("c", "tow_flatbed", bodies.tow_flatbed)
_reg("c", "tow_wrecker", bodies.tow_wrecker)
for _n in scrapyard.PILE_SIZES:
    _reg("d", _n, lambda _n=_n: scrapyard.scrap_pile(_n))
_reg("d", "Wreck_car_hatch", bodies.wreck_car_hatch)
_reg("d", "Wreck_car_pickup", bodies.wreck_car_pickup)
_reg("d", "Wreck_bus", scrapyard.wreck_bus)
_reg("d", "Wreck_bike", scrapyard.wreck_bike)
_reg("e", "lift_2post", garage.lift_2post)
_reg("e", "work_repair_bench", garage.work_repair_bench)
_reg("e", "work_paint_booth", garage.work_paint_booth)
# garage build pieces in batches of ~8 (f1..f4)
for _i, _n in enumerate(pieces.BUILDERS):
    _reg(f"f{_i // 9 + 1}", _n, pieces.BUILDERS[_n])
    GROUPS.setdefault("f", []).append(_n)


def resolve(args):
    """Asset names and/or group:<g> tokens -> ordered list of asset names."""
    out = []
    for a in args or ["all"]:
        if a == "all":
            names = list(ASSETS)
        elif a.startswith("group:"):
            names = GROUPS[a[6:]]
        else:
            if a not in ASSETS:
                raise SystemExit(f"unknown asset {a}; known: {', '.join(ASSETS)}")
            names = [a]
        out += [n for n in names if n not in out]
    return out
