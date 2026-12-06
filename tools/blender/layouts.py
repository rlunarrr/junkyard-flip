"""Copies of the numbers in src/shared/Models/VehicleLayouts.luau and CarBody.luau Specs.
Keep in sync by hand (source of truth is the Luau)."""

LAYOUTS = {
    "car_hatch": dict(Length=15, Width=7, Height=6.2, Wheelbase=9.6, Track=6.2, WheelRadius=1.45,
                      WheelWidth=1.3,
                      Seats={"Seat_Driver": (-1.15, 0.35, 0.9), "Seat_Passenger": (1.15, 0.35, 0.9)},
                      Sockets={"Engine": (0, 0.1, -4.6), "Radiator": (0, 0.1, -6.25),
                               "Gearbox": (0, -0.1, -2.1), "Exhaust": (1.4, -0.75, 7.55)},
                      Hitch=(0, -0.2, 7.7)),
    "car_pickup": dict(Length=18, Width=7.6, Height=7.4, Wheelbase=11.6, Track=6.6, WheelRadius=1.75,
                       WheelWidth=1.6,
                       Seats={"Seat_Driver": (-1.2, 0.75, 0.4), "Seat_Passenger": (1.2, 0.75, 0.4)},
                       Sockets={"Engine": (0, 0.5, -5.7), "Radiator": (0, 0.5, -8.05),
                                "Gearbox": (0, 0.2, -2.3), "Exhaust": (1.6, -0.55, 9.35),
                                "TowHitch": (0, -0.3, 9.25)},
                       Hitch=(0, -0.3, 9.6)),
    "tow_flatbed": dict(Length=24, Width=8, Height=8.4, Wheelbase=14, Track=7, WheelRadius=1.9,
                        WheelWidth=1.7,
                        Seats={"Seat_Driver": (-1.25, 1.0, -2.6), "Seat_Passenger": (1.25, 1.0, -2.6)},
                        Sockets={"Engine": (0, 0.6, -8.6), "Radiator": (0, 0.6, -10.95),
                                 "Gearbox": (0, 0.4, -5.3), "Exhaust": (2.0, -0.6, 4.0)},
                        Hitch=(0, -0.2, 12.4)),
    "tow_wrecker": dict(Length=21, Width=8, Height=8.4, Wheelbase=12, Track=7, WheelRadius=1.9,
                        WheelWidth=1.7,
                        Seats={"Seat_Driver": (-1.25, 1.0, -1.6), "Seat_Passenger": (1.25, 1.0, -1.6)},
                        Sockets={"Engine": (0, 0.6, -7.6), "Radiator": (0, 0.6, -9.95),
                                 "Gearbox": (0, 0.4, -4.3), "Exhaust": (2.0, -0.6, 3.0)},
                        Hitch=(0, -0.6, 11.4)),
}
LAYOUTS["tow_rusty"] = dict(LAYOUTS["car_pickup"])

SPECS = {
    "car_hatch": dict(LayoutId="car_hatch", HalfWidth=3.5, CoreHalf=2.3, CabHalf=2.95, NoseZ=-7.2,
                      TailZ=7.2, FrontAxleZ=-4.8, RearAxleZ=4.8, ArchHalf=1.8, SillY=-0.5,
                      ArchTopY=1.7, BeltY=2.3, BayFloorY=0.1, CabinFloorY=-0.1, FirewallZ=-2.9,
                      WindshieldBottomZ=-2.8, WindshieldTopZ=-0.9, RoofY=4.4, RoofEndZ=4.9,
                      DoorFromZ=-3.0, DoorToZ=1.2, Rear="Hatch", RearGlassBottomZ=6.7,
                      RearFloorY=0.6, BumperColor="SteelDark", BumperMaterial="SmoothPlastic"),
    "car_pickup": dict(LayoutId="car_pickup", HalfWidth=3.8, CoreHalf=2.35, CabHalf=3.2, NoseZ=-9.0,
                       TailZ=9.0, FrontAxleZ=-5.8, RearAxleZ=5.8, ArchHalf=2.05, SillY=-0.25,
                       ArchTopY=2.05, BeltY=3.0, BayFloorY=0.5, CabinFloorY=0.2, FirewallZ=-3.1,
                       WindshieldBottomZ=-3.0, WindshieldTopZ=-1.2, RoofY=5.4, RoofEndZ=2.1,
                       DoorFromZ=-3.0, DoorToZ=1.6, Rear="Bed", CabBackZ=2.1, BedFloorY=1.25,
                       BumperColor="Chrome", BumperMaterial="Metal"),
    "tow_flatbed": dict(LayoutId="tow_flatbed", HalfWidth=4.0, CoreHalf=2.45, CabHalf=3.4, NoseZ=-12.0,
                        TailZ=12.0, FrontAxleZ=-7.0, RearAxleZ=7.0, ArchHalf=2.2, SillY=-0.4,
                        ArchTopY=2.2, BeltY=3.4, BayFloorY=0.6, CabinFloorY=0.4, FirewallZ=-6.2,
                        WindshieldBottomZ=-6.0, WindshieldTopZ=-4.4, RoofY=6.4, RoofEndZ=-0.6,
                        DoorFromZ=-4.8, DoorToZ=-1.2, Rear="Frame", CabBackZ=-0.6,
                        BumperColor="SafetyBlack", BumperMaterial="DiamondPlate"),
}
SPECS["tow_rusty"] = dict(SPECS["car_pickup"], LayoutId="tow_rusty", BumperColor="SteelDark",
                          BumperMaterial="DiamondPlate")
SPECS["tow_wrecker"] = dict(SPECS["tow_flatbed"], LayoutId="tow_wrecker", NoseZ=-11.0, TailZ=10.5,
                            FrontAxleZ=-6.0, RearAxleZ=6.0, FirewallZ=-5.2, WindshieldBottomZ=-5.0,
                            WindshieldTopZ=-3.4, RoofEndZ=0.4, CabBackZ=0.4, DoorFromZ=-3.8,
                            DoorToZ=-0.2)
