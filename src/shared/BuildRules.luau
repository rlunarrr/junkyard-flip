--!strict
--[[
  BuildRules
  Purpose:  Pure rules for build mode: snapping, footprints, overlap, plot bounds, height and support,
            piece limits, lift slots, storage from shelves, refunds, floor fill and lift reachability.
            Plain numbers and tables only (no Instances), so the server, the client's ghost preview
            and Tests/BuildTests all run the exact same checks.
  Doc:      Development guideline, section 5.3 (Build mode: tools, rules the game checks), 5.2, 13 (Security)
  Uses:     Config/Build, Config/Economy
  Used by:  BuildService, GarageService, VehicleService, InventoryService, Progression, ClientStateService,
            BuildController, Tests/BuildTests
  Notes:    Coordinates are plot-local studs: (0, 0, 0) is the centre of the plot's top surface, Y up.
            R is the yaw in degrees, applied like CFrame.Angles(0, math.rad(R), 0).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Build = require(ReplicatedStorage.Shared.Config.Build)
local Economy = require(ReplicatedStorage.Shared.Config.Economy)

-- One placed piece. Saved in PlayerData.Plot.Layouts[n].Pieces[uid]; keep it small.
export type Placement = {
	Id: string, -- Config/Build piece id
	X: number,
	Y: number, -- bottom of the piece above the plot floor (0 unless wall-mounted)
	Z: number,
	R: number, -- degrees, 0 <= R < 360
	Color: string?, -- Config/Build colour id; nil = piece default
	Material: string?, -- Config/Build material id; nil = piece default
	T: number, -- os.time() when first placed (refund clock; moving keeps it)
	Paid: number, -- what the piece cost; the refund is based on this
	Slot: string?, -- lifts only: the project slot ("1".."5") this lift runs
}

export type Layout = {
	Pieces: { [string]: Placement }, -- [uid] = placement; string keys so saves never see sparse arrays
	NextId: number,
}

export type Context = {
	Half: number, -- half the buildable square's side
	GarageLevel: number,
	LiftCap: number,
}

-- What the plot owner's client gets after every build change (Remotes.Build_StateChanged).
export type BuildState = {
	Layout: Layout,
	Origin: CFrame, -- world CFrame of plot-local (0, 0, 0)
	Half: number,
	GarageLevel: number,
	LiftCap: number,
	Inventory: { [string]: number }, -- bought pieces waiting to be placed (PlayerData.BuildInventory)
	Unreachable: { string }, -- lift uids a car can't drive to (warning only)
	CanUndo: boolean,
	CanRedo: boolean,
	Now: number, -- server os.time(), for refund previews
}

type Point = { X: number, Z: number }
type Rect = { X: number, Z: number, HX: number, HZ: number, Cos: number, Sin: number }

local EPS = Build.EPSILON

local BuildRules = {}

-- Basics ---------------------------------------------------------------------------------------

function BuildRules.NewLayout(): Layout
	return { Pieces = {}, NextId = 1 }
end

-- A new player's layout: one lift so the first project (and the 60-second first sale) works
-- before they ever open build mode. It is a normal piece they can move or delete.
function BuildRules.StarterLayout(now: number): Layout
	local layout = BuildRules.NewLayout()
	BuildRules.Add(layout, {
		Id = Build.LIFT_ID,
		X = Build.STARTER_LIFT.X,
		Y = 0,
		Z = Build.STARTER_LIFT.Z,
		R = Build.STARTER_LIFT.R,
		T = now,
		Paid = 0,
		Slot = "1",
	})
	return layout
end

-- Adds a placement under a fresh uid and returns the uid. Does NOT validate.
function BuildRules.Add(layout: Layout, placement: Placement, uid: string?): string
	local id = uid or `p{layout.NextId}`
	if not uid then
		layout.NextId += 1
	end
	layout.Pieces[id] = placement
	return id
end

-- The active layout inside PlayerData.Plot, or nil before DataService has seeded one.
function BuildRules.GetLayout(plot: { ActiveLayout: number, Layouts: { any } }?): Layout?
	if not plot then
		return nil
	end
	local layout = plot.Layouts[plot.ActiveLayout]
	if typeof(layout) == "table" and typeof(layout.Pieces) == "table" then
		return layout :: Layout
	end
	return nil
end

function BuildRules.Copy(placement: Placement): Placement
	return table.clone(placement)
end

function BuildRules.Count(layout: Layout): number
	local count = 0
	for _ in layout.Pieces do
		count += 1
	end
	return count
end

function BuildRules.CountPlaced(layout: Layout, pieceId: string, ignoreUid: string?): number
	local count = 0
	for uid, placement in layout.Pieces do
		if placement.Id == pieceId and uid ~= ignoreUid then
			count += 1
		end
	end
	return count
end

function BuildRules.HasPlaced(layout: Layout?, pieceId: string): boolean
	return layout ~= nil and BuildRules.CountPlaced(layout, pieceId) > 0
end

-- Half the side of the buildable square: the garage level's plot size, clipped to the plot part.
function BuildRules.PlotHalf(garageLevel: number, plotSizeX: number, plotSizeZ: number): number
	local level = Economy.GarageLevels[garageLevel] or Economy.GarageLevels[1]
	return math.min(level.PlotSize, plotSizeX, plotSizeZ) / 2
end

-- extra: lifts above the level's cap (Bigger Garage pass, ShopRules.ExtraLifts)
function BuildRules.LiftCap(garageLevel: number, extra: number?): number
	local level = Economy.GarageLevels[garageLevel] or Economy.GarageLevels[1]
	return level.Lifts + (extra or 0)
end

function BuildRules.Snap(value: number, step: number): number
	return math.floor(value / step + 0.5) * step
end

function BuildRules.NormalizeRotation(r: number): number
	local value = r % 360
	if value >= 360 - EPS then
		value = 0
	end
	return value
end

local function isMultiple(value: number, step: number): boolean
	return math.abs(value / step - math.floor(value / step + 0.5)) < 1e-6
end

local function finite(value: any): boolean
	return typeof(value) == "number" and value == value and value ~= math.huge and value ~= -math.huge
end

-- Geometry -------------------------------------------------------------------------------------

local function rectOf(pieceId: string, x: number, z: number, r: number): Rect?
	local piece = Build.ById[pieceId]
	if not piece then
		return nil
	end
	local rad = math.rad(r)
	return { X = x, Z = z, HX = piece.Size.X / 2, HZ = piece.Size.Z / 2, Cos = math.cos(rad), Sin = math.sin(rad) }
end

-- Plot-local point for a piece-local (lx, lz) offset. Matches CFrame.Angles(0, rad, 0):
-- local +X maps to (cos, -sin), local +Z maps to (sin, cos).
local function toWorld(rect: Rect, lx: number, lz: number): (number, number)
	return rect.X + lx * rect.Cos + lz * rect.Sin, rect.Z - lx * rect.Sin + lz * rect.Cos
end

local function toLocal(rect: Rect, x: number, z: number): (number, number)
	local dx, dz = x - rect.X, z - rect.Z
	return dx * rect.Cos - dz * rect.Sin, dx * rect.Sin + dz * rect.Cos
end

local function corners(rect: Rect): { Point }
	local result = {}
	for _, sign in { { -1, -1 }, { 1, -1 }, { 1, 1 }, { -1, 1 } } do
		local x, z = toWorld(rect, sign[1] * rect.HX, sign[2] * rect.HZ)
		table.insert(result, { X = x, Z = z })
	end
	return result
end

function BuildRules.Corners(placement: Placement): { Point }
	local rect = rectOf(placement.Id, placement.X, placement.Z, placement.R)
	return if rect then corners(rect) else {}
end

-- Separating axis test on two rotated rectangles. Touching edges do not count as overlap.
local function rectsOverlap(a: Rect, b: Rect): boolean
	local ca, cb = corners(a), corners(b)
	local axes = {
		{ a.Cos, -a.Sin },
		{ a.Sin, a.Cos },
		{ b.Cos, -b.Sin },
		{ b.Sin, b.Cos },
	}
	for _, axis in axes do
		local minA, maxA, minB, maxB = math.huge, -math.huge, math.huge, -math.huge
		for _, p in ca do
			local d = p.X * axis[1] + p.Z * axis[2]
			minA, maxA = math.min(minA, d), math.max(maxA, d)
		end
		for _, p in cb do
			local d = p.X * axis[1] + p.Z * axis[2]
			minB, maxB = math.min(minB, d), math.max(maxB, d)
		end
		if maxA <= minB + EPS or maxB <= minA + EPS then
			return false
		end
	end
	return true
end

function BuildRules.Overlaps(a: Placement, b: Placement): boolean
	local ra = rectOf(a.Id, a.X, a.Z, a.R)
	local rb = rectOf(b.Id, b.X, b.Z, b.R)
	if not ra or not rb then
		return false
	end
	-- Wall-mounted pieces at different heights don't touch.
	local pa, pb = Build.ById[a.Id], Build.ById[b.Id]
	if a.Y + pa.Size.Y <= b.Y + EPS or b.Y + pb.Size.Y <= a.Y + EPS then
		return false
	end
	return rectsOverlap(ra, rb)
end

local function pointInRect(rect: Rect, x: number, z: number, grow: number): boolean
	local lx, lz = toLocal(rect, x, z)
	return math.abs(lx) <= rect.HX + grow and math.abs(lz) <= rect.HZ + grow
end

local function distanceToRect(rect: Rect, x: number, z: number): number
	local lx, lz = toLocal(rect, x, z)
	local dx = math.max(math.abs(lx) - rect.HX, 0)
	local dz = math.max(math.abs(lz) - rect.HZ, 0)
	return math.sqrt(dx * dx + dz * dz)
end

-- Validation -----------------------------------------------------------------------------------

-- Checks only the request's shape: known piece, finite numbers, on the fine grid, rotation step.
-- Returns nil when fine, otherwise the reason. Use this on raw remote arguments first.
function BuildRules.CheckShape(pieceId: any, x: any, y: any, z: any, r: any): string?
	if typeof(pieceId) ~= "string" or not Build.ById[pieceId] then
		return "Unknown piece"
	end
	if not (finite(x) and finite(y) and finite(z) and finite(r)) then
		return "Bad position"
	end
	if not (isMultiple(x, Build.FINE_GRID) and isMultiple(y, Build.FINE_GRID) and isMultiple(z, Build.FINE_GRID)) then
		return "Off the grid"
	end
	if not isMultiple(r, Build.FINE_ROTATE_STEP) then
		return "Bad rotation"
	end
	return nil
end

-- Is the wall-mounted placement hanging on a Mountable piece (other than ignoreUid)?
local function mountedOn(layout: Layout, placement: Placement, ignoreUid: string?): boolean
	local piece = Build.ById[placement.Id]
	local self = rectOf(placement.Id, placement.X, placement.Z, placement.R)
	if not self then
		return false
	end
	-- A point just behind the middle of the piece's back (+Z) face must be inside a wall.
	local bx, bz = toWorld(self, 0, piece.Size.Z / 2 + 0.25)
	for uid, other in layout.Pieces do
		local otherPiece = Build.ById[other.Id]
		if uid == ignoreUid or not otherPiece or not otherPiece.Mountable then
			continue
		end
		local rect = rectOf(other.Id, other.X, other.Z, other.R)
		if
			rect
			and pointInRect(rect, bx, bz, EPS)
			and placement.Y >= other.Y - EPS
			and placement.Y + piece.Size.Y <= other.Y + otherPiece.Size.Y + EPS
		then
			return true
		end
	end
	return false
end

-- Every rule a placement must pass. ignoreUid is the piece being moved (it doesn't block itself
-- and doesn't count toward limits). Returns nil when the placement is allowed, otherwise the reason.
function BuildRules.Validate(layout: Layout, placement: Placement, ctx: Context, ignoreUid: string?): string?
	local shape = BuildRules.CheckShape(placement.Id, placement.X, placement.Y, placement.Z, placement.R)
	if shape then
		return shape
	end
	local piece = Build.ById[placement.Id]
	if ctx.GarageLevel < piece.RequiresGarageLevel then
		return `Needs Garage Lv {piece.RequiresGarageLevel}`
	end

	-- Limits
	if not ignoreUid and BuildRules.Count(layout) >= Build.MAX_PIECES then
		return `Piece limit reached ({Build.MAX_PIECES})`
	end
	if piece.Kind == "Lift" and BuildRules.CountPlaced(layout, piece.Id, ignoreUid) >= ctx.LiftCap then
		return `Garage Lv {ctx.GarageLevel} has room for {ctx.LiftCap} lift{if ctx.LiftCap == 1 then "" else "s"}`
	end
	if piece.Limit and BuildRules.CountPlaced(layout, piece.Id, ignoreUid) >= piece.Limit then
		return `You can only place {piece.Limit} {piece.Name}`
	end

	-- Plot bounds and height
	local rect = rectOf(placement.Id, placement.X, placement.Z, placement.R) :: Rect
	for _, corner in corners(rect) do
		if math.abs(corner.X) > ctx.Half + EPS or math.abs(corner.Z) > ctx.Half + EPS then
			return "Outside your plot"
		end
	end
	if placement.Y < -EPS or placement.Y + piece.Size.Y > Build.MAX_HEIGHT + EPS then
		return "Too high"
	end

	-- Support: floor and standing pieces sit on the plot floor; wall pieces hang on a wall.
	if piece.Layer == "Wall" then
		if not mountedOn(layout, placement, ignoreUid) then
			return "Needs a wall behind it"
		end
	elseif math.abs(placement.Y) > EPS then
		return "Must stand on the floor"
	end

	-- Overlap with pieces on the same layer
	for uid, other in layout.Pieces do
		if uid == ignoreUid then
			continue
		end
		local otherPiece = Build.ById[other.Id]
		if otherPiece and otherPiece.Layer == piece.Layer and BuildRules.Overlaps(placement, other) then
			return `Overlaps a {otherPiece.Name}`
		end
	end
	return nil
end

-- Wall pieces left hanging if `uid` were removed or moved to `replacement`.
function BuildRules.DependentsOf(layout: Layout, uid: string, replacement: Placement?): { string }
	local base = layout.Pieces[uid]
	if not base or not Build.ById[base.Id].Mountable then
		return {}
	end
	local trial: Layout = { Pieces = table.clone(layout.Pieces), NextId = layout.NextId }
	trial.Pieces[uid] = replacement :: any -- nil = removed
	local result = {}
	for otherUid, other in layout.Pieces do
		if otherUid ~= uid and Build.ById[other.Id].Layer == "Wall" and not mountedOn(trial, other, nil) then
			table.insert(result, otherUid)
		end
	end
	table.sort(result)
	return result
end

-- Lifts ----------------------------------------------------------------------------------------

-- [slot] = lift uid, for every placed lift that has a slot.
function BuildRules.LiftSlots(layout: Layout?): { [string]: string }
	local slots = {}
	if layout then
		for uid, placement in layout.Pieces do
			if placement.Slot and Build.ById[placement.Id] and Build.ById[placement.Id].Kind == "Lift" then
				slots[placement.Slot] = uid
			end
		end
	end
	return slots
end

-- The lowest project slot ("1".."cap") no placed lift is using, or nil when all are taken.
function BuildRules.FreeSlot(layout: Layout, cap: number): string?
	local used = BuildRules.LiftSlots(layout)
	for slot = 1, cap do
		if not used[tostring(slot)] then
			return tostring(slot)
		end
	end
	return nil
end

-- Storage --------------------------------------------------------------------------------------

function BuildRules.StorageCapacity(layout: Layout?, levelCap: number): number
	local total = Build.BASE_STORAGE
	if layout then
		for _, placement in layout.Pieces do
			local piece = Build.ById[placement.Id]
			total += piece and piece.Storage or 0
		end
	end
	return math.min(total, levelCap)
end

-- Refunds --------------------------------------------------------------------------------------

function BuildRules.Refund(placement: Placement, now: number): number
	if now - placement.T <= Build.FULL_REFUND_SECONDS then
		return placement.Paid
	end
	return math.floor(placement.Paid * Build.LATE_REFUND_SHARE)
end

-- Floor fill -----------------------------------------------------------------------------------

-- Tile centres that cover the rectangle between two corner points (inclusive), for a Floor piece
-- at rotation 0. Tiles are laid edge to edge starting from the first corner. Returns nil and the
-- reason if the drag is too big.
function BuildRules.FillTiles(pieceId: string, x1: number, z1: number, x2: number, z2: number): ({ Point }?, string?)
	local piece = Build.ById[pieceId]
	if not piece or piece.Layer ~= "Floor" then
		return nil, "Only floors can be filled"
	end
	local sx, sz = piece.Size.X, piece.Size.Z
	local countX = math.floor(math.abs(x2 - x1) / sx + EPS) + 1
	local countZ = math.floor(math.abs(z2 - z1) / sz + EPS) + 1
	if countX * countZ > Build.MAX_FILL_TILES then
		return nil, `Fill at most {Build.MAX_FILL_TILES} tiles at once`
	end
	local dirX = if x2 >= x1 then 1 else -1
	local dirZ = if z2 >= z1 then 1 else -1
	local tiles = {}
	for i = 0, countX - 1 do
		for j = 0, countZ - 1 do
			table.insert(tiles, { X = x1 + dirX * i * sx, Z = z1 + dirZ * j * sz })
		end
	end
	return tiles, nil
end

-- Lift reachability ----------------------------------------------------------------------------

-- Lifts a car can't reach from the plot edge (through open edges, roller doors or gates). A car is
-- a disc of radius VEHICLE_CLEARANCE moving on a REACH_CELL grid. Plan 5.3: show a warning, don't block.
function BuildRules.UnreachableLifts(layout: Layout, half: number): { string }
	local cell = Build.REACH_CELL
	local n = math.max(1, math.floor(2 * half / cell))
	local clearance = Build.VEHICLE_CLEARANCE
	local blocked: { [number]: boolean } = {}

	local function index(i: number, j: number): number
		return (j - 1) * n + i
	end
	local function centre(i: number): number
		return -half + (i - 0.5) * cell
	end

	local lifts: { [string]: Placement } = {}
	for uid, placement in layout.Pieces do
		local piece = Build.ById[placement.Id]
		if not piece then
			continue
		end
		if piece.Kind == "Lift" then
			lifts[uid] = placement
		end
		if piece.Layer ~= "Object" or piece.VehiclePassable then
			continue
		end
		local rect = rectOf(placement.Id, placement.X, placement.Z, placement.R) :: Rect
		local reach = math.sqrt(rect.HX * rect.HX + rect.HZ * rect.HZ) + clearance
		local iMin = math.max(1, math.floor((placement.X - reach + half) / cell))
		local iMax = math.min(n, math.ceil((placement.X + reach + half) / cell) + 1)
		local jMin = math.max(1, math.floor((placement.Z - reach + half) / cell))
		local jMax = math.min(n, math.ceil((placement.Z + reach + half) / cell) + 1)
		for i = iMin, iMax do
			for j = jMin, jMax do
				if distanceToRect(rect, centre(i), centre(j)) < clearance then
					blocked[index(i, j)] = true
				end
			end
		end
	end
	if next(lifts) == nil then
		return {}
	end

	-- Flood fill from every open cell on the plot edge.
	local reached: { [number]: boolean } = {}
	local queue: { number } = {}
	local head = 1
	local function push(i: number, j: number)
		if i < 1 or j < 1 or i > n or j > n then
			return
		end
		local k = index(i, j)
		if not blocked[k] and not reached[k] then
			reached[k] = true
			table.insert(queue, k)
		end
	end
	for k = 1, n do
		push(k, 1)
		push(k, n)
		push(1, k)
		push(n, k)
	end
	while head <= #queue do
		local k = queue[head]
		head += 1
		local i = (k - 1) % n + 1
		local j = (k - i) // n + 1
		push(i + 1, j)
		push(i - 1, j)
		push(i, j + 1)
		push(i, j - 1)
	end

	local result = {}
	for uid, placement in lifts do
		local i = math.clamp(math.floor((placement.X + half) / cell) + 1, 1, n)
		local j = math.clamp(math.floor((placement.Z + half) / cell) + 1, 1, n)
		if not reached[index(i, j)] then
			table.insert(result, uid)
		end
	end
	table.sort(result)
	return result
end

return BuildRules
