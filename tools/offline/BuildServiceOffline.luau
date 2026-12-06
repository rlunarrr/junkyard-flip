-- Offline check of BuildService with fake neighbours.
local P = "ServerScriptService.Server.Services."
local BR = __require(__node("ReplicatedStorage.Shared.BuildRules"))
local data = { GarageLevel = 1, Cash = 1000, BuildInventory = {}, Projects = {}, Inventory = {},
	Plot = { ActiveLayout = 1, Layouts = { BR.StarterLayout(os.time()) } } }
local log = {}
__defs[P.."DataService"] = function() return { Get = function() return data end, MarkChanged = function() end, OnChanged = function() end } end
__defs[P.."EconomyService"] = function() return {
	TrySpend = function(_, a) if data.Cash < a then return false end data.Cash -= a return true end,
	Refund = function(_, a) data.Cash += a return true end } end
local plot = { Size = { X = 240, Y = 0.4, Z = 240 } }
__defs[P.."GarageService"] = function() return { GetPlot = function() return plot end, GetOrigin = function() return {} end,
	GetPiecesFolder = function() return nil end, OnClaimed = function() end, Refresh = function() end } end
local ensured = 0
__defs[P.."VehicleService"] = function() return { EnsureProjects = function() ensured += 1 end } end
__defs[P.."AnalyticsService"] = function() return { Milestone = function() end } end
__defs["ReplicatedStorage.Shared.Remotes"] = function() return { Events = {}, Functions = {}, GetEvent = function() return { FireClient = function() end } end } end
__defs["ReplicatedStorage.Shared.Build.PieceModels"] = function() return {} end
local BS = __require(__node(P.."BuildService"))
local player = {}
local fails = 0
local function check(c, m) if not c then fails += 1 print("FAIL", m) end end
local function count() return BR.Count(data.Plot.Layouts[1]) end

check(count() == 1, "starter lift")
local ok, msg = BS.Place(player, "shelf", 20, 0, 20, 0)
check(ok and data.Cash == 900, "shelf costs 100 " .. tostring(msg))
check(not (BS.Place(player, "shelf", 20, 0, 20, 0)), "overlap rejected")
check(not (BS.Place(player, "lift_2post", -30, 0, -30, 0)), "lift cap")
ok = BS.Undo(player); check(ok and data.Cash == 1000 and count() == 1, "undo place refunds")
ok = BS.Redo(player); check(ok and data.Cash == 900 and count() == 2, "redo place charges")
local shelfUid
for uid, p in data.Plot.Layouts[1].Pieces do if p.Id == "shelf" then shelfUid = uid end end
ok = BS.Move(player, shelfUid, 30, 0, 20, 90); check(ok and data.Plot.Layouts[1].Pieces[shelfUid].R == 90, "move+rotate")
ok = BS.Undo(player); check(ok and data.Plot.Layouts[1].Pieces[shelfUid].X == 20, "undo move")
ok = BS.Paint(player, shelfUid, "red", "brick"); check(not ok, "brick needs Lv3")
ok = BS.Paint(player, shelfUid, "red", nil); check(ok and data.Plot.Layouts[1].Pieces[shelfUid].Color == "red", "paint")
ok, msg = BS.Delete(player, shelfUid); check(ok and data.Cash == 1000, "delete within 60s full refund " .. tostring(msg))
ok = BS.Undo(player); check(ok and data.Cash == 900 and data.Plot.Layouts[1].Pieces[shelfUid] ~= nil, "undo delete recharges")
check(data.Plot.Layouts[1].Pieces[shelfUid].Color == "red", "undo delete keeps paint")
data.Plot.Layouts[1].Pieces[shelfUid].T -= 120
ok = BS.Delete(player, shelfUid); check(ok and data.Cash == 950, "late delete 50%")
-- fill
ok, msg = BS.Fill(player, "floor_concrete", 0, 40, 16, 48); check(ok and data.Cash == 920, "fill 6 tiles $30 " .. tostring(msg))
ok = BS.Undo(player); check(ok and data.Cash == 950, "undo fill")
-- tools from inventory
data.GarageLevel = 2
data.BuildInventory.work_repair_bench = 1
ok = BS.Place(player, "work_repair_bench", -40, 0, -40, 0); check(ok and data.Cash == 950 and data.BuildInventory.work_repair_bench == nil, "bench from inventory")
ok = BS.Undo(player); check(ok and data.BuildInventory.work_repair_bench == 1, "undo returns bench to inventory")
-- lift slots
ok = BS.Place(player, "lift_2post", -30, 0, 30, 0)
local slots = BR.LiftSlots(data.Plot.Layouts[1]); check(ok and slots["2"] ~= nil, "second lift slot 2")
local firstLift = slots["1"]
ok = BS.Delete(player, firstLift); check(ok and BR.LiftSlots(data.Plot.Layouts[1])["1"] == nil, "lift 1 removed")
ok = BS.Place(player, "lift_2post", 30, 0, 30, 0); check(ok and BR.LiftSlots(data.Plot.Layouts[1])["1"] ~= nil, "new lift takes slot 1")
-- wall + poster dependency
data.GarageLevel = 4
ok = BS.Place(player, "wall_8", 0, 0, -40.5, 0); check(ok, "wall")
local wallUid; for uid, p in data.Plot.Layouts[1].Pieces do if p.Id == "wall_8" then wallUid = uid end end
ok, msg = BS.Place(player, "poster", 0, 3, -41.25, 0); check(ok, "poster " .. tostring(msg))
ok, msg = BS.Delete(player, wallUid); check(not ok, "wall with poster can't be deleted " .. tostring(msg))
ok, msg = BS.Move(player, wallUid, 10, 0, -40.5, 0); check(not ok, "wall with poster can't move")
-- bad input
check(not (BS.Place(player, "shelf", 5000, 0, 0, 0)), "outside plot")
for i = 1, 25 do BS.Place(player, "plant", -50 + (i % 10) * 3, 0, -10 - math.floor(i / 10) * 3, 0) end
local undone = 0
while BS.Undo(player) do undone += 1 end
check(undone == 20, "undo depth 20, got " .. undone)
print(fails == 0 and "BuildService offline checks passed" or (fails .. " failed"))
return function() return fails == 0 end
