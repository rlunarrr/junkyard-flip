--!strict
--[[
  BuildTests
  Purpose:  Automated checks for build mode rules (shared/BuildRules) and the piece catalogue
            (Config/Build): grid and rotation steps, plot bounds, overlap (including rotated pieces),
            support, level gates, lift and tool limits, lift slots, storage from shelves, refunds,
            floor fill and lift reachability. Pure: no players, no Instances.
            Runs in Studio on Play when Config/Game.RUN_TESTS_IN_STUDIO is true. Output: Output window.
  Doc:      Development guideline, section 5.3 (Build mode), 15.2 (Testing)
  Uses:     BuildRules, Config/Build, Config/Economy
  Used by:  Server bootstrap
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Build = require(Shared.Config.Build)
local Economy = require(Shared.Config.Economy)
local BuildRules = require(Shared.BuildRules)

type Placement = BuildRules.Placement
type Layout = BuildRules.Layout

local failures = 0

local function check(condition: boolean, message: string)
	if not condition then
		failures += 1
		warn(`[Tests] FAIL {message}`)
	end
end

local function ctx(level: number, half: number?): BuildRules.Context
	return {
		Half = half or BuildRules.PlotHalf(level, 240, 240),
		GarageLevel = level,
		LiftCap = BuildRules.LiftCap(level),
	}
end

local function at(id: string, x: number, z: number, r: number?, y: number?): Placement
	return { Id = id, X = x, Y = y or 0, Z = z, R = r or 0, T = 0, Paid = 0 }
end

local function place(layout: Layout, c: BuildRules.Context, placement: Placement): string?
	local reason = BuildRules.Validate(layout, placement, c)
	if reason then
		return nil
	end
	return BuildRules.Add(layout, placement)
end

local function materialExists(name: string): boolean
	local ok, value = pcall(function()
		return (Enum.Material :: any)[name]
	end)
	return ok and value ~= nil
end

local function testCatalogue()
	local categories = {}
	for _, name in Build.Categories do
		categories[name] = true
	end
	for _, piece in Build.List do
		check(categories[piece.Category] == true, `{piece.Id} has a known category`)
		check(piece.Size.X > 0 and piece.Size.Y > 0 and piece.Size.Z > 0, `{piece.Id} has a size`)
		check(piece.Size.Y <= Build.MAX_HEIGHT, `{piece.Id} fits under the height limit`)
		check(piece.Cost >= 0 and piece.Cost == math.floor(piece.Cost), `{piece.Id} has a whole price`)
		check(piece.RequiresGarageLevel >= 1 and piece.RequiresGarageLevel <= 5, `{piece.Id} unlock level`)
		check(materialExists(piece.Material), `{piece.Id} material exists`)
	end
	check(Build.ById[Build.LIFT_ID].Kind == "Lift", "the lift piece is a Lift")
	check(Build.ById[Build.LIFT_ID].Cost == 0, "lifts are free (the level caps them)")
	check(Build.ById.work_repair_bench.RequiresGarageLevel == 2, "repair bench from Lv 2 (plan 4.3)")
	check(Build.ById.work_paint_booth.RequiresGarageLevel == 4, "paint booth from Lv 4 (plan 5.2)")
	for _, material in Build.Materials do
		check(materialExists(material.Material), `paint material {material.Id} exists`)
	end
end

local function testShape()
	check(BuildRules.CheckShape("wall_8", 1, 0, 2.25, 90) == nil, "fine grid and 90° are allowed")
	check(BuildRules.CheckShape("wall_8", 1.1, 0, 2, 0) ~= nil, "off the 0.25 grid is rejected")
	check(BuildRules.CheckShape("wall_8", 0, 0, 0, 15) == nil, "15° fine rotation is allowed")
	check(BuildRules.CheckShape("wall_8", 0, 0, 0, 7) ~= nil, "7° is rejected")
	check(BuildRules.CheckShape("wall_8", 0 / 0, 0, 0, 0) ~= nil, "NaN is rejected")
	check(BuildRules.CheckShape("wall_8", math.huge, 0, 0, 0) ~= nil, "infinity is rejected")
	check(BuildRules.CheckShape("nope", 0, 0, 0, 0) ~= nil, "unknown piece is rejected")
	check(BuildRules.CheckShape(5 :: any, 0, 0, 0, 0) ~= nil, "non-string piece is rejected")
	check(BuildRules.Snap(1.3, 1) == 1 and BuildRules.Snap(1.13, 0.25) == 1.25, "snap to grid")
	check(BuildRules.NormalizeRotation(-90) == 270 and BuildRules.NormalizeRotation(360) == 0, "rotation wraps")
end

local function testBounds()
	check(BuildRules.PlotHalf(1, 240, 240) == 60, "Lv 1 plot is 120 studs")
	check(BuildRules.PlotHalf(5, 240, 240) == 120, "Lv 5 plot is 240 studs")
	check(BuildRules.PlotHalf(5, 60, 60) == 30, "plot is clipped to the plot part")
	local layout = BuildRules.NewLayout()
	local c = ctx(1)
	check(BuildRules.Validate(layout, at("wall_16", 52, 59.5), c) == nil, "wall flush with the plot edge fits")
	check(BuildRules.Validate(layout, at("wall_16", 53, 59.5), c) ~= nil, "wall past the side edge is rejected")
	check(BuildRules.Validate(layout, at("wall_16", 0, 60), c) ~= nil, "wall half outside is rejected")
	-- A 16-stud wall turned 45° near a corner pokes out even though its centre is inside.
	check(BuildRules.Validate(layout, at("wall_16", 55, 0, 45), c) ~= nil, "rotated corner outside is rejected")
	check(BuildRules.Validate(layout, at("wall_16", 50, 0, 45), c) == nil, "rotated wall inside fits")
end

local function testOverlapAndLayers()
	local layout = BuildRules.NewLayout()
	local c = ctx(1)
	check(place(layout, c, at("shelf", 0, 0)) ~= nil, "first shelf placed")
	check(BuildRules.Validate(layout, at("shelf", 4, 0), c) ~= nil, "overlapping shelf is rejected")
	check(BuildRules.Validate(layout, at("shelf", 8, 0), c) == nil, "shelf touching edge to edge is allowed")
	check(BuildRules.Validate(layout, at("shelf", 0, 2), c) == nil, "shelf touching back to back is allowed")
	check(BuildRules.Validate(layout, at("floor_concrete", 0, 0), c) == nil, "floor goes under a shelf")
	-- Rotated: a 16-long wall at 45° through the shelf is caught; one whose bounding box overlaps a
	-- second shelf but whose real outline doesn't is allowed (separating axis test, not boxes).
	check(BuildRules.Validate(layout, at("wall_16", 0, 3, 45), c) ~= nil, "rotated overlap is caught")
	BuildRules.Add(layout, at("shelf", 9.5, 9.5))
	check(BuildRules.Validate(layout, at("wall_16", 14, 14, 45), c) == nil, "rotated wall beside a shelf fits")
	check(BuildRules.Validate(layout, at("shelf", 0, 20, 0, 2), c) ~= nil, "standing piece in the air is rejected")
end

local function testWallMounted()
	local layout = BuildRules.NewLayout()
	local c = ctx(4)
	check(BuildRules.Validate(layout, at("poster", 0, 0, 0, 3), c) ~= nil, "poster with no wall is rejected")
	local wall = place(layout, c, at("wall_8", 0, 0)) :: string
	check(wall ~= nil, "wall placed")
	-- Wall is 1 thick at z = 0; the poster (0.5 deep, back on +Z) hangs on its -Z face.
	local poster = at("poster", 0, -0.75, 0, 3)
	check(BuildRules.Validate(layout, poster, c) == nil, "poster on the wall face is allowed")
	check(
		BuildRules.Validate(layout, at("poster", 0, -0.75, 0, 6), c) ~= nil,
		"poster sticking above the wall is rejected"
	)
	check(BuildRules.Validate(layout, at("poster", 0, -3, 0, 3), c) ~= nil, "poster away from the wall is rejected")
	check(
		BuildRules.Validate(layout, at("poster", 0, -0.75, 180, 3), c) ~= nil,
		"poster facing into the wall is rejected"
	)
	local posterUid = BuildRules.Add(layout, poster)
	check(BuildRules.Validate(layout, at("shelf", 0, -2), c) == nil, "a shelf can stand under a poster")
	local dependents = BuildRules.DependentsOf(layout, wall)
	check(#dependents == 1 and dependents[1] == posterUid, "removing the wall would drop the poster")
	check(#BuildRules.DependentsOf(layout, wall, at("wall_8", 0.25, 0)) == 0, "nudging the wall keeps the poster")
end

local function testLimitsAndSlots()
	local layout = BuildRules.StarterLayout(0)
	local c1 = ctx(1)
	for uid, placement in layout.Pieces do
		check(BuildRules.Validate(layout, placement, c1, uid) == nil, "starter lift is a valid placement at Lv 1")
		check(BuildRules.Validate(layout, placement, ctx(1, 30), uid) == nil, "starter lift fits a 60-stud graybox pad")
		check(placement.Slot == "1", "starter lift runs slot 1")
	end
	check(BuildRules.Validate(layout, at(Build.LIFT_ID, -30, -30), c1) ~= nil, "Lv 1 can't place a second lift")
	local c2 = ctx(2)
	check(BuildRules.Validate(layout, at(Build.LIFT_ID, -30, -30), c2) == nil, "Lv 2 can place a second lift")
	check(BuildRules.FreeSlot(layout, 2) == "2", "the second lift gets slot 2")
	check(BuildRules.FreeSlot(layout, 1) == nil, "no free slot at the cap")
	local starterUid = next(layout.Pieces) :: string
	check(
		BuildRules.Validate(layout, at(Build.LIFT_ID, 20, 8), c1, starterUid) == nil,
		"moving the only lift is fine at the cap"
	)

	check(BuildRules.Validate(layout, at("work_repair_bench", -30, 30), c1) ~= nil, "repair bench locked at Lv 1")
	check(place(layout, c2, at("work_repair_bench", -30, 30)) ~= nil, "repair bench placed at Lv 2")
	check(BuildRules.Validate(layout, at("work_repair_bench", -30, 40), c2) ~= nil, "only one repair bench")
	check(BuildRules.HasPlaced(layout, "work_repair_bench"), "HasPlaced sees the bench")
	check(BuildRules.Validate(layout, at("work_paint_booth", 30, -30), ctx(3)) ~= nil, "paint booth locked at Lv 3")
	check(BuildRules.Validate(layout, at("work_paint_booth", 30, -30), ctx(4)) == nil, "paint booth at Lv 4")
	check(BuildRules.LiftSlots(layout)["1"] == starterUid, "LiftSlots maps slot 1 to the starter lift")
end

local function testStorage()
	local layout = BuildRules.NewLayout()
	check(BuildRules.StorageCapacity(layout, 20) == 20, "no shelves: base storage")
	check(BuildRules.StorageCapacity(nil, 40) == Build.BASE_STORAGE, "no layout: base storage")
	BuildRules.Add(layout, at("shelf", 0, 0))
	check(BuildRules.StorageCapacity(layout, 40) == 30, "one shelf adds 10")
	BuildRules.Add(layout, at("shelf", 10, 0))
	BuildRules.Add(layout, at("shelf", 20, 0))
	check(BuildRules.StorageCapacity(layout, 40) == 40, "storage stops at the level cap")
	check(BuildRules.StorageCapacity(layout, Economy.GarageLevels[1].StorageCap) == 20, "Lv 1 cap is unchanged")
end

local function testRefunds()
	local placement = at("shelf", 0, 0)
	placement.Paid = 100
	placement.T = 1000
	check(BuildRules.Refund(placement, 1030) == 100, "100% refund within 60 s")
	check(BuildRules.Refund(placement, 1060) == 100, "100% refund at exactly 60 s")
	check(BuildRules.Refund(placement, 1061) == 50, "50% refund after 60 s")
	placement.Paid = 25
	check(BuildRules.Refund(placement, 5000) == 12, "late refunds round down")
end

local function testFill()
	local tiles = BuildRules.FillTiles("floor_concrete", 0, 0, 16, 8)
	check(tiles ~= nil and #tiles == 6, "3 x 2 floor fill")
	local reverse = BuildRules.FillTiles("floor_concrete", 0, 0, -8, -8)
	check(reverse ~= nil and #reverse == 4 and reverse[4].X == -8, "fill works in any drag direction")
	local big, reason = BuildRules.FillTiles("floor_concrete", 0, 0, 200, 200)
	check(big == nil and reason ~= nil, "huge fill is rejected")
	check(BuildRules.FillTiles("shelf", 0, 0, 8, 8) == nil, "only floor pieces fill")
end

local function testReachability()
	local c = ctx(2)
	local layout = BuildRules.NewLayout()
	local lift = BuildRules.Add(layout, at(Build.LIFT_ID, 0, 8))
	check(#BuildRules.UnreachableLifts(layout, c.Half) == 0, "a lift on an open plot is reachable")

	-- Box the lift in: x from -16 to 16, z from -12 to 28.
	local topRight = BuildRules.Add(layout, at("wall_16", 8, -12.5))
	BuildRules.Add(layout, at("wall_16", -8, -12.5))
	BuildRules.Add(layout, at("wall_16", 8, 28.5))
	BuildRules.Add(layout, at("wall_16", -8, 28.5))
	for _, z in { -8, 0, 8, 16, 24 } do
		BuildRules.Add(layout, at("wall_8", -16.5, z, 90))
		BuildRules.Add(layout, at("wall_8", 16.5, z, 90))
	end
	local blocked = BuildRules.UnreachableLifts(layout, c.Half)
	check(#blocked == 1 and blocked[1] == lift, "a walled-in lift is unreachable")

	layout.Pieces[topRight] = at("door_roller", 8, -12.5)
	check(#BuildRules.UnreachableLifts(layout, c.Half) == 0, "a roller door opens the way")

	layout.Pieces[topRight] = at("wall_door", 8, -12.5)
	layout.Pieces["x"] = at("wall_8", 0, -12.5) -- not placed through Validate; only blocks
	check(#BuildRules.UnreachableLifts(layout, c.Half) == 1, "a person door is too small for a car")

	local empty = BuildRules.NewLayout()
	check(#BuildRules.UnreachableLifts(empty, c.Half) == 0, "no lifts, no warnings")
end

-- Returns true when every check passed (the offline runner uses this).
return function(): boolean
	failures = 0
	testCatalogue()
	testShape()
	testBounds()
	testOverlapAndLayers()
	testWallMounted()
	testLimitsAndSlots()
	testStorage()
	testRefunds()
	testFill()
	testReachability()
	if failures == 0 then
		print("[Tests] Build tests passed")
	else
		warn(`[Tests] {failures} build test(s) FAILED (see above)`)
	end
	return failures == 0
end
