--!strict
--[[
  BuildService
  Purpose:  Build mode on the server: place, move, rotate, paint and delete pieces, floor fill, and
            undo/redo (20 steps). Every request is re-checked with BuildRules before anything changes;
            the client's ghost preview is only a hint. Keeps the saved layout in
            PlayerData.Plot.Layouts[ActiveLayout], spawns the piece models in the player's garage and
            sends the owner a BuildState after every change.
  Doc:      Development guideline, section 5.3 (Build mode), 5.2 (Garage levels), 13 (Security)
  Uses:     DataService, EconomyService, GarageService, VehicleService, AnalyticsService, RateLimiter,
            BuildRules, Build/PieceModels, Config/Build
  Used by:  nothing (remotes only)
  Remotes:  Build_RequestState, Build_Place, Build_Move, Build_Paint, Build_Delete, Build_Fill,
            Build_Undo, Build_Redo; Build_StateChanged (server -> owner)
  Analytics: Sinks Build_<pieceId>; refunds BuildRefund_<pieceId>, BuildUndo_<pieceId>
  Studio:   Workspace/Zones/Garages/<plot>/Garage_<UserId>/Pieces/<uid> (attributes BuildUid, PieceId)
  Notes:    Payment: a bought piece waiting in PlayerData.BuildInventory (e.g. a repair bench bought
            in the Upgrades panel) is used first; otherwise the piece's price is charged.
            Undo/redo history lives in memory for the session only.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Players = game:GetService("Players")

local Shared = ReplicatedStorage.Shared
local Build = require(Shared.Config.Build)
local BuildRules = require(Shared.BuildRules)
local ShopRules = require(Shared.ShopRules)
local PieceModels = require(Shared.Build.PieceModels)
local Remotes = require(Shared.Remotes)
local Types = require(Shared.Types)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)

local DataService = require(script.Parent.DataService)
local EconomyService = require(script.Parent.EconomyService)
local GarageService = require(script.Parent.GarageService)
local VehicleService = require(script.Parent.VehicleService)
local AnalyticsService = require(script.Parent.AnalyticsService)

type Placement = BuildRules.Placement
type Layout = BuildRules.Layout

-- One undoable step. Place/Delete remember how the piece was paid for so undo is exact.
type Op = {
	Kind: string, -- "Place" | "Delete" | "Edit" | "Batch"
	Uid: string?,
	Before: Placement?, -- Edit, Delete
	After: Placement?, -- Edit, Place
	Source: string?, -- Place: "Inventory" | "Cash" | "Free"
	Refund: number?, -- Delete: cash given back
	Ops: { Op }?, -- Batch (floor fill)
}
type History = { Undo: { Op }, Redo: { Op } }

local histories: { [Player]: History } = {}
local signatures: { [Player]: string } = {}

local BuildService = {}

-- Helpers --------------------------------------------------------------------------------------

local function getLayout(data: Types.PlayerData): Layout
	local layout = BuildRules.GetLayout(data.Plot)
	if not layout then
		-- DataService seeds a starter layout on load; this only guards against odd saves.
		layout = BuildRules.NewLayout()
		data.Plot.ActiveLayout = 1
		data.Plot.Layouts = { layout }
	end
	return layout :: Layout
end

local function context(player: Player, data: Types.PlayerData): BuildRules.Context?
	local plot = GarageService.GetPlot(player)
	if not plot then
		return nil
	end
	return {
		Half = BuildRules.PlotHalf(data.GarageLevel, plot.Size.X, plot.Size.Z),
		GarageLevel = data.GarageLevel,
		LiftCap = BuildRules.LiftCap(data.GarageLevel, ShopRules.ExtraLifts(data.Passes)), -- Bigger Garage pass
	}
end

local function history(player: Player): History
	local h = histories[player]
	if not h then
		h = { Undo = {}, Redo = {} }
		histories[player] = h
	end
	return h
end

local function record(player: Player, op: Op)
	local h = history(player)
	table.insert(h.Undo, op)
	if #h.Undo > Build.UNDO_STEPS then
		table.remove(h.Undo, 1)
	end
	table.clear(h.Redo)
end

local function isLift(placement: Placement?): boolean
	local piece = placement and Build.ById[placement.Id]
	return piece ~= nil and piece.Kind == "Lift"
end

-- Rendering ------------------------------------------------------------------------------------

local function render(player: Player, uid: string, placement: Placement?)
	local folder = GarageService.GetPiecesFolder(player)
	local origin = GarageService.GetOrigin(player)
	if not folder or not origin then
		return
	end
	local existing = folder:FindFirstChild(uid)
	if existing then
		existing:Destroy()
	end
	if not placement then
		return
	end
	local model = PieceModels.Spawn(origin, placement)
	if model then
		model.Name = uid
		model:SetAttribute("BuildUid", uid)
		model:SetAttribute("PieceId", placement.Id)
		model.Parent = folder
	end
end

local function renderAll(player: Player)
	local data = DataService.Get(player)
	local folder = GarageService.GetPiecesFolder(player)
	if not data or not folder then
		return
	end
	folder:ClearAllChildren()
	for uid, placement in getLayout(data).Pieces do
		render(player, uid, placement)
	end
end

-- State to the owner ---------------------------------------------------------------------------

function BuildService.GetState(player: Player): BuildRules.BuildState?
	local data = DataService.Get(player)
	local origin = GarageService.GetOrigin(player)
	local ctx = data and context(player, data)
	if not data or not origin or not ctx then
		return nil
	end
	local layout = getLayout(data)
	local h = history(player)
	return {
		Layout = layout,
		Origin = origin,
		Half = ctx.Half,
		GarageLevel = data.GarageLevel,
		LiftCap = ctx.LiftCap,
		Inventory = table.clone(data.BuildInventory),
		Unreachable = BuildRules.UnreachableLifts(layout, ctx.Half),
		CanUndo = #h.Undo > 0,
		CanRedo = #h.Redo > 0,
		Now = os.time(),
	}
end

local function pushState(player: Player)
	local state = BuildService.GetState(player)
	if state then
		Remotes.GetEvent(Remotes.Events.Build_StateChanged):FireClient(player, state)
	end
end

-- Pieces changed: update lifts/projects, save, tell the client. Returns a warning to append, if any.
local function changed(player: Player, data: Types.PlayerData, liftsChanged: boolean): string?
	if liftsChanged then
		VehicleService.EnsureProjects(player)
	end
	DataService.MarkChanged(player)
	pushState(player)
	local ctx = context(player, data)
	if liftsChanged and ctx and #BuildRules.UnreachableLifts(getLayout(data), ctx.Half) > 0 then
		return "Warning: a car can't drive to one of your lifts. Leave a roller door or gate open to it."
	end
	return nil
end

-- Payment --------------------------------------------------------------------------------------

local function pay(player: Player, data: Types.PlayerData, pieceId: string): (string?, string?)
	local piece = Build.ById[pieceId]
	local owned = data.BuildInventory[pieceId] or 0
	if owned > 0 then
		if owned > 1 then
			data.BuildInventory[pieceId] = owned - 1
		else
			data.BuildInventory[pieceId] = nil
		end
		return "Inventory", nil
	end
	if piece.Cost <= 0 then
		return "Free", nil
	end
	if EconomyService.TrySpend(player, piece.Cost, `Build_{pieceId}`) then
		return "Cash", nil
	end
	return nil, `Need ${piece.Cost}`
end

-- Exact reverse of pay(), used by undo.
local function unpay(player: Player, data: Types.PlayerData, placement: Placement, source: string?)
	if source == "Inventory" then
		data.BuildInventory[placement.Id] = (data.BuildInventory[placement.Id] or 0) + 1
	elseif source == "Cash" and placement.Paid > 0 then
		EconomyService.Refund(player, placement.Paid, `BuildUndo_{placement.Id}`)
	end
end

-- Core operations (validate, change, no history) ---------------------------------------------

local function doPlace(
	player: Player,
	data: Types.PlayerData,
	placement: Placement,
	uid: string?
): (string?, string?, string?)
	local ctx = context(player, data)
	if not ctx then
		return nil, nil, "Your garage isn't ready yet"
	end
	local layout = getLayout(data)
	if isLift(placement) then
		local slot = placement.Slot
		if not slot or BuildRules.LiftSlots(layout)[slot] or (tonumber(slot) or 0) > ctx.LiftCap then
			placement.Slot = BuildRules.FreeSlot(layout, ctx.LiftCap)
		end
	end
	local reason = BuildRules.Validate(layout, placement, ctx)
	if reason then
		return nil, nil, reason
	end
	local source, payReason = pay(player, data, placement.Id)
	if not source then
		return nil, nil, payReason
	end
	local newUid = BuildRules.Add(layout, placement, uid)
	render(player, newUid, placement)
	return newUid, source, nil
end

local function doRemove(player: Player, data: Types.PlayerData, uid: string): (Placement?, string?)
	local layout = getLayout(data)
	local placement = layout.Pieces[uid]
	if not placement then
		return nil, "That piece is gone"
	end
	local hanging = BuildRules.DependentsOf(layout, uid)
	if #hanging > 0 then
		return nil, `Take down the {#hanging} piece{if #hanging == 1 then "" else "s"} hanging on it first`
	end
	layout.Pieces[uid] = nil
	render(player, uid, nil)
	return placement, nil
end

local function doEdit(player: Player, data: Types.PlayerData, uid: string, after: Placement): string?
	local ctx = context(player, data)
	local layout = getLayout(data)
	if not ctx or not layout.Pieces[uid] then
		return "That piece is gone"
	end
	local reason = BuildRules.Validate(layout, after, ctx, uid)
	if reason then
		return reason
	end
	if #BuildRules.DependentsOf(layout, uid, after) > 0 then
		return "Move the pieces hanging on it first"
	end
	layout.Pieces[uid] = after
	render(player, uid, after)
	return nil
end

-- Public actions -------------------------------------------------------------------------------

function BuildService.Place(
	player: Player,
	pieceId: string,
	x: number,
	y: number,
	z: number,
	r: number
): (boolean, string?)
	local data = DataService.Get(player)
	if not data then
		return false, "Still loading"
	end
	local piece = Build.ById[pieceId]
	local placement: Placement = {
		Id = pieceId,
		X = x,
		Y = y,
		Z = z,
		R = BuildRules.NormalizeRotation(r),
		T = os.time(),
		Paid = piece.Cost,
	}
	local uid, source, reason = doPlace(player, data, placement)
	if not uid then
		return false, reason
	end
	record(player, { Kind = "Place", Uid = uid, After = BuildRules.Copy(placement), Source = source })
	AnalyticsService.Milestone(player, `Placed {piece.Name}`)
	return true, changed(player, data, piece.Kind == "Lift")
end

function BuildService.Move(player: Player, uid: string, x: number, y: number, z: number, r: number): (boolean, string?)
	local data = DataService.Get(player)
	if not data then
		return false, "Still loading"
	end
	local before = getLayout(data).Pieces[uid]
	if not before then
		return false, "That piece is gone"
	end
	local after = BuildRules.Copy(before)
	after.X, after.Y, after.Z, after.R = x, y, z, BuildRules.NormalizeRotation(r)
	if after.X == before.X and after.Y == before.Y and after.Z == before.Z and after.R == before.R then
		return true, nil
	end
	local reason = doEdit(player, data, uid, after)
	if reason then
		return false, reason
	end
	record(player, { Kind = "Edit", Uid = uid, Before = BuildRules.Copy(before), After = BuildRules.Copy(after) })
	return true, changed(player, data, isLift(after))
end

function BuildService.Paint(player: Player, uid: string, colourId: string?, materialId: string?): (boolean, string?)
	local data = DataService.Get(player)
	if not data then
		return false, "Still loading"
	end
	local before = getLayout(data).Pieces[uid]
	if not before then
		return false, "That piece is gone"
	end
	if colourId and not Build.ColourById[colourId] then
		return false, "Unknown colour"
	end
	local material = materialId and Build.MaterialById[materialId]
	if materialId and not material then
		return false, "Unknown material"
	end
	if material and data.GarageLevel < material.RequiresGarageLevel then
		return false, `{material.Name} needs Garage Lv {material.RequiresGarageLevel}`
	end
	local after = BuildRules.Copy(before)
	after.Color = colourId or before.Color
	after.Material = materialId or before.Material
	if after.Color == before.Color and after.Material == before.Material then
		return true, nil
	end
	local reason = doEdit(player, data, uid, after)
	if reason then
		return false, reason
	end
	record(player, { Kind = "Edit", Uid = uid, Before = BuildRules.Copy(before), After = BuildRules.Copy(after) })
	changed(player, data, false)
	return true, nil
end

function BuildService.Delete(player: Player, uid: string): (boolean, string?)
	local data = DataService.Get(player)
	if not data then
		return false, "Still loading"
	end
	local placement, reason = doRemove(player, data, uid)
	if not placement then
		return false, reason
	end
	local refund = BuildRules.Refund(placement, os.time())
	if refund > 0 then
		EconomyService.Refund(player, refund, `BuildRefund_{placement.Id}`)
	end
	record(player, { Kind = "Delete", Uid = uid, Before = BuildRules.Copy(placement), Refund = refund })
	local warning = changed(player, data, isLift(placement))
	local message = if refund > 0 then `Refunded ${refund}` else nil
	if isLift(placement) and placement.Slot and data.Projects[placement.Slot] then
		message = "Lift picked up. Its project waits for the next lift you place."
	end
	return true, warning or message
end

-- Floor fill: lays tiles over the dragged rectangle, skipping spots that are taken. One undo step.
function BuildService.Fill(
	player: Player,
	pieceId: string,
	x1: number,
	z1: number,
	x2: number,
	z2: number
): (boolean, string?)
	local data = DataService.Get(player)
	if not data then
		return false, "Still loading"
	end
	local tiles, reason = BuildRules.FillTiles(pieceId, x1, z1, x2, z2)
	if not tiles then
		return false, reason
	end
	local piece = Build.ById[pieceId]
	local ops: { Op } = {}
	local lastReason: string? = nil
	for _, tile in tiles do
		local placement: Placement =
			{ Id = pieceId, X = tile.X, Y = 0, Z = tile.Z, R = 0, T = os.time(), Paid = piece.Cost }
		local uid, source, why = doPlace(player, data, placement)
		if uid then
			table.insert(ops, { Kind = "Place", Uid = uid, After = BuildRules.Copy(placement), Source = source })
		else
			lastReason = why
			if why and string.sub(why, 1, 4) == "Need" then
				break -- out of cash
			end
		end
	end
	if #ops == 0 then
		return false, lastReason or "Nothing to fill"
	end
	record(player, { Kind = "Batch", Ops = ops })
	changed(player, data, false)
	if #ops < #tiles then
		return true, `Placed {#ops} of {#tiles} tiles`
	end
	return true, nil
end

-- Undo / redo ----------------------------------------------------------------------------------

-- Applies op forwards (redo) or backwards (undo). Returns an error and leaves data unchanged on failure.
local function apply(player: Player, data: Types.PlayerData, op: Op, forward: boolean): string?
	local layout = getLayout(data)
	if op.Kind == "Batch" then
		local ops = op.Ops or {}
		local done = {}
		local first, last, step = 1, #ops, 1
		if not forward then
			first, last, step = #ops, 1, -1
		end
		for i = first, last, step do
			local reason = apply(player, data, ops[i], forward)
			if reason then
				for j = #done, 1, -1 do -- roll back the part that worked
					apply(player, data, done[j], not forward)
				end
				return reason
			end
			table.insert(done, ops[i])
		end
		return nil
	end

	local uid = op.Uid :: string
	if (op.Kind == "Place" and forward) or (op.Kind == "Delete" and not forward) then
		-- Put the piece back under its old uid.
		local placement = BuildRules.Copy((if op.Kind == "Place" then op.After else op.Before) :: Placement)
		if layout.Pieces[uid] then
			return "That spot changed"
		end
		local ctx = context(player, data)
		if not ctx then
			return "Your garage isn't ready yet"
		end
		if isLift(placement) and (not placement.Slot or BuildRules.LiftSlots(layout)[placement.Slot]) then
			placement.Slot = BuildRules.FreeSlot(layout, ctx.LiftCap)
		end
		local reason = BuildRules.Validate(layout, placement, ctx)
		if reason then
			return reason
		end
		if op.Kind == "Place" then
			local source, payReason = pay(player, data, placement.Id)
			if not source then
				return payReason
			end
			op.Source = source
		elseif (op.Refund or 0) > 0 then
			if not EconomyService.TrySpend(player, op.Refund :: number, `BuildUndo_{placement.Id}`) then
				return `Need ${op.Refund} to undo`
			end
		end
		BuildRules.Add(layout, placement, uid)
		render(player, uid, placement)
		return nil
	elseif op.Kind == "Place" or op.Kind == "Delete" then
		-- Take the piece away again.
		local placement, reason = doRemove(player, data, uid)
		if not placement then
			return reason
		end
		if op.Kind == "Place" then
			unpay(player, data, placement, op.Source)
		elseif (op.Refund or 0) > 0 then
			EconomyService.Refund(player, op.Refund :: number, `BuildRefund_{placement.Id}`)
		end
		return nil
	elseif op.Kind == "Edit" then
		local target = BuildRules.Copy((if forward then op.After else op.Before) :: Placement)
		local current = layout.Pieces[uid]
		if current then
			target.Slot = current.Slot -- slots belong to the live lift
		end
		return doEdit(player, data, uid, target)
	end
	return "Can't undo that"
end

local function step(player: Player, forward: boolean): (boolean, string?)
	local data = DataService.Get(player)
	if not data then
		return false, "Still loading"
	end
	local h = history(player)
	local from = if forward then h.Redo else h.Undo
	local to = if forward then h.Undo else h.Redo
	local op = from[#from]
	if not op then
		return false, if forward then "Nothing to redo" else "Nothing to undo"
	end
	local reason = apply(player, data, op, forward)
	if reason then
		return false, reason
	end
	table.remove(from)
	table.insert(to, op)
	return true, changed(player, data, true)
end

function BuildService.Undo(player: Player): (boolean, string?)
	return step(player, false)
end

function BuildService.Redo(player: Player): (boolean, string?)
	return step(player, true)
end

-- Remotes --------------------------------------------------------------------------------------

local function bindRemote(name: string, handler: (Player, ...any) -> (boolean, string?))
	Remotes.GetFunction(name).OnServerInvoke = function(player: Player, ...)
		if not RateLimiter.Allow(player, name) then
			return false, "Slow down"
		end
		return handler(player, ...)
	end
end

function BuildService.Init() end

function BuildService.Start()
	GarageService.OnClaimed(function(player)
		renderAll(player)
		VehicleService.EnsureProjects(player)
		GarageService.Refresh(player)
		pushState(player)
	end)

	-- Garage level or build inventory changes (upgrades, Upgrades panel purchases) change what the
	-- client may build, so resend the build state when they do.
	DataService.OnChanged(function(player)
		local data = DataService.Get(player)
		if not data then
			return
		end
		local parts = { tostring(data.GarageLevel) }
		for id, count in data.BuildInventory do
			table.insert(parts, `{id}={count}`)
		end
		table.sort(parts)
		local signature = table.concat(parts, ",")
		if signatures[player] ~= signature then
			signatures[player] = signature
			pushState(player)
		end
	end)

	Players.PlayerRemoving:Connect(function(player)
		histories[player] = nil
		signatures[player] = nil
	end)

	Remotes.GetFunction(Remotes.Functions.Build_RequestState).OnServerInvoke = function(player)
		if not RateLimiter.Allow(player, "Build_RequestState") then
			return nil
		end
		return BuildService.GetState(player)
	end

	bindRemote(Remotes.Functions.Build_Place, function(player, pieceId, x, y, z, r)
		local bad = BuildRules.CheckShape(pieceId, x, y, z, r)
		if bad then
			return false, bad
		end
		return BuildService.Place(player, pieceId, x, y, z, r)
	end)
	bindRemote(Remotes.Functions.Build_Move, function(player, uid, x, y, z, r)
		if typeof(uid) ~= "string" then
			return false, "Bad request"
		end
		local bad = BuildRules.CheckShape(Build.LIFT_ID, x, y, z, r) -- any valid id: checks the numbers
		if bad then
			return false, bad
		end
		return BuildService.Move(player, uid, x, y, z, r)
	end)
	bindRemote(Remotes.Functions.Build_Paint, function(player, uid, colourId, materialId)
		if
			typeof(uid) ~= "string"
			or (colourId ~= nil and typeof(colourId) ~= "string")
			or (materialId ~= nil and typeof(materialId) ~= "string")
		then
			return false, "Bad request"
		end
		return BuildService.Paint(player, uid, colourId, materialId)
	end)
	bindRemote(Remotes.Functions.Build_Delete, function(player, uid)
		if typeof(uid) ~= "string" then
			return false, "Bad request"
		end
		return BuildService.Delete(player, uid)
	end)
	bindRemote(Remotes.Functions.Build_Fill, function(player, pieceId, x1, z1, x2, z2)
		if BuildRules.CheckShape(pieceId, x1, 0, z1, 0) or BuildRules.CheckShape(pieceId, x2, 0, z2, 0) then
			return false, "Bad request"
		end
		return BuildService.Fill(player, pieceId, x1, z1, x2, z2)
	end)
	bindRemote(Remotes.Functions.Build_Undo, function(player)
		return BuildService.Undo(player)
	end)
	bindRemote(Remotes.Functions.Build_Redo, function(player)
		return BuildService.Redo(player)
	end)
end

return BuildService
