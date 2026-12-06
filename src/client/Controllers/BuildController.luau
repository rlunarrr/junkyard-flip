--!strict
--[[
  BuildController
  Purpose:  Build mode on the client: the Build button, an overhead build camera, the piece
            catalogue, a ghost preview that turns red where a piece can't go, grid/fine snapping,
            rotate, select, move, paint, delete, floor fill and undo/redo. It only previews and asks;
            BuildService checks every rule again and decides.
  Doc:      Development guideline, section 5.3 (Build mode), 10 (UI), 10.1 (44 px touch targets)
  Uses:     StateController, Remotes, BuildRules, Build/PieceModels, Config/Build
  Used by:  Client bootstrap
  UI:       PlayerGui/BuildGui/{BuildButton, TopBar, Catalogue, SelectionPanel, PaintPanel, TouchBar}
  Controls: PC: click place/select, R rotate, F fine rotation, G fine grid, Del/X delete, M move,
            Ctrl+Z undo, Ctrl+Y redo, Esc/Backspace cancel/exit, WASD pan, Q/E turn, wheel zoom, right-drag orbit.
            Touch: tap to aim the ghost, then the Place button; drag to pan, pinch to zoom.
            Gamepad: ghost at screen centre, left stick pan, right stick turn, LB/RB zoom,
            A place/select, X rotate, Y delete, B cancel/exit.
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Build = require(Shared.Config.Build)
local BuildRules = require(Shared.BuildRules)
local PieceModels = require(Shared.Build.PieceModels)
local Remotes = require(Shared.Remotes)
local StateController = require(script.Parent.StateController)

type Placement = BuildRules.Placement

local player = Players.LocalPlayer

local PANEL = Color3.fromRGB(25, 30, 50)
local GREEN = Color3.fromRGB(60, 170, 80)
local BLUE = Color3.fromRGB(60, 110, 200)
local RED = Color3.fromRGB(190, 60, 60)
local GREY = Color3.fromRGB(90, 90, 90)
local ORANGE = Color3.fromRGB(210, 130, 40)
local GHOST_OK = Color3.fromRGB(80, 220, 110)
local GHOST_BAD = Color3.fromRGB(235, 60, 60)
local SELECT_COLOR = Color3.fromRGB(80, 160, 255)

local CAMERA_PITCH_MIN, CAMERA_PITCH_MAX = math.rad(25), math.rad(85)
local CAMERA_ZOOM_MIN, CAMERA_ZOOM_MAX = 25, 260
local PAN_SPEED = 1.1 -- plot widths per second at full zoom-out, scaled by zoom
local TURN_SPEED = math.rad(120) -- degrees per second for Q/E and the right stick
local SINK_ACTION = "BuildMode_Sink"

local BuildController = {}

-- State ----------------------------------------------------------------------------------------

local state: BuildRules.BuildState? = nil
local receivedAt = 0 -- os.time() when state arrived; with state.Now it gives the server clock
local active = false
local mode = "Select" -- "Select" | "Place" | "Move" | "Fill"
local pieceId: string? = nil -- piece being placed
local selectedUid: string? = nil
local rotation = 0
local fineRotate = false
local fineGrid = false
local category = Build.Categories[1]
local busy = false

-- Camera
local focus = Vector3.zero -- plot-local
local yaw, pitch, zoom = 0, math.rad(55), 90
local panInput = Vector2.zero
local turnInput = 0
local gamepadPan = Vector2.zero
local gamepadTurn = 0
local orbiting = false

-- Ghost
local ghost: Model? = nil
local ghostFor: string? = nil
local ghostHighlight: Highlight? = nil
local selectHighlight: Highlight? = nil
local warnHighlights: { Highlight } = {}
local current: Placement? = nil -- the ghost's placement this frame
local currentReason: string? = nil
local cursorOverride: Vector2? = nil -- touch: last tap; gamepad: screen centre
local fillStart: Placement? = nil
local fillBox: Part? = nil
local boundsBox: Part? = nil -- outlines the buildable square for the current garage level

-- UI
local gui: ScreenGui
local buildButton: TextButton
local topBar: Frame
local statusLabel: TextLabel
local cashLabel: TextLabel
local undoButton: TextButton
local redoButton: TextButton
local gridButton: TextButton
local rotateButton: TextButton
local catalogue: Frame
local tabs: Frame
local cards: ScrollingFrame
local selectionPanel: Frame
local selectionTitle: TextLabel
local deleteButton: TextButton
local paintPanel: Frame
local touchBar: Frame
local hiddenGuis: { ScreenGui } = {}
local renderConnection: RBXScriptConnection? = nil

-- UI helpers -----------------------------------------------------------------------------------

local function create(className: string, props: { [string]: any }, parent: Instance?): any
	local instance = Instance.new(className)
	for key, value in props do
		(instance :: any)[key] = value
	end
	if className == "Frame" or className == "TextButton" or className == "ScrollingFrame" then
		create("UICorner", { CornerRadius = UDim.new(0, 10) }, instance)
	end
	instance.Parent = parent
	return instance
end

local function text(name: string, value: string, size: number, parent: Instance): TextLabel
	return create("TextLabel", {
		Name = name,
		Text = value,
		TextSize = size,
		Font = Enum.Font.FredokaOne,
		TextColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 1,
		TextWrapped = true,
		Size = UDim2.new(1, 0, 0, size + 6),
	}, parent)
end

local function button(name: string, label: string, color: Color3, size: UDim2, parent: Instance): TextButton
	return create("TextButton", {
		Name = name,
		Text = label,
		TextSize = 16,
		Font = Enum.Font.FredokaOne,
		TextColor3 = Color3.new(1, 1, 1),
		BackgroundColor3 = color,
		AutoButtonColor = true,
		Size = size,
	}, parent)
end

local function setStatus(message: string?, bad: boolean?)
	statusLabel.Text = message or ""
	statusLabel.TextColor3 = if bad then Color3.fromRGB(255, 140, 140) else Color3.new(1, 1, 1)
end

-- Geometry helpers -----------------------------------------------------------------------------

local function context(): BuildRules.Context?
	if not state then
		return nil
	end
	return { Half = state.Half, GarageLevel = state.GarageLevel, LiftCap = state.LiftCap }
end

local function grid(): number
	return if fineGrid then Build.FINE_GRID else Build.GRID
end

local function rotateStep(): number
	return if fineRotate then Build.FINE_ROTATE_STEP else Build.ROTATE_STEP
end

-- Half extents of the piece's footprint along plot X and Z at rotation r.
local function extents(id: string, r: number): (number, number)
	local piece = Build.ById[id]
	local rad = math.rad(r)
	local c, s = math.abs(math.cos(rad)), math.abs(math.sin(rad))
	local hx, hz = piece.Size.X / 2, piece.Size.Z / 2
	return hx * c + hz * s, hx * s + hz * c
end

-- Snaps so the piece's EDGES land on the grid (walls meet cleanly at corners). Pieces turned by
-- a fine angle snap by their centre instead. Results always sit on the 0.25 fine grid.
local function snapPosition(id: string, x: number, z: number, r: number): (number, number)
	local step = grid()
	if r % 90 ~= 0 then
		return BuildRules.Snap(x, step), BuildRules.Snap(z, step)
	end
	local ex, ez = extents(id, r)
	local sx = BuildRules.Snap(x - ex, step) + ex
	local sz = BuildRules.Snap(z - ez, step) + ez
	return BuildRules.Snap(sx, Build.FINE_GRID), BuildRules.Snap(sz, Build.FINE_GRID)
end

local function screenRay(position: Vector2): Ray
	local camera = Workspace.CurrentCamera
	return camera:ViewportPointToRay(position.X, position.Y)
end

local function cursorPosition(): Vector2
	if cursorOverride then
		return cursorOverride
	end
	return UserInputService:GetMouseLocation()
end

-- Where the cursor ray meets the plot floor, in plot-local studs.
local function floorPoint(position: Vector2): Vector3?
	if not state then
		return nil
	end
	local ray = screenRay(position)
	local o = state.Origin:PointToObjectSpace(ray.Origin)
	local d = state.Origin:VectorToObjectSpace(ray.Direction)
	if math.abs(d.Y) < 1e-4 then
		return nil
	end
	local t = -o.Y / d.Y
	if t < 0 then
		return nil
	end
	return o + d * t
end

local cachedFolder: Instance? = nil
local function piecesFolder(): Instance?
	if cachedFolder and cachedFolder:IsDescendantOf(Workspace) then
		return cachedFolder
	end
	local garage = Workspace:FindFirstChild(`Garage_{player.UserId}`, true)
	cachedFolder = garage and garage:FindFirstChild("Pieces")
	return cachedFolder
end

-- The placed piece under the cursor, if any.
local function pieceUnderCursor(position: Vector2): (string?, RaycastResult?)
	local folder = piecesFolder()
	if not folder then
		return nil, nil
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { folder }
	local ray = screenRay(position)
	local result = Workspace:Raycast(ray.Origin, ray.Direction * 1000, params)
	local hit = result and result.Instance
	while hit and hit ~= folder do
		local uid = hit:GetAttribute("BuildUid")
		if typeof(uid) == "string" then
			return uid, result
		end
		hit = hit.Parent
	end
	return nil, result
end

-- Ghost ----------------------------------------------------------------------------------------

local function clearGhost()
	if ghost then
		ghost:Destroy()
	end
	ghost, ghostFor, ghostHighlight, current, currentReason = nil, nil, nil, nil, nil
end

local function ensureGhost(id: string)
	if ghost and ghostFor == id then
		return
	end
	clearGhost()
	local model = PieceModels.Create(id)
	if not model then
		return
	end
	for _, child in model:GetDescendants() do
		if child:IsA("BasePart") then
			child.CanCollide = false
			child.CanQuery = false
			child.CanTouch = false
			child.CastShadow = false
			if child.Transparency < 1 then
				child.Transparency = 0.45
			end
		end
	end
	model.Name = "BuildGhost"
	local highlight = Instance.new("Highlight")
	highlight.FillTransparency = 0.55
	highlight.OutlineTransparency = 0.1
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.Parent = model
	model.Parent = Workspace
	ghost, ghostFor, ghostHighlight = model, id, highlight
end

-- A ghost placement for `id` under the cursor (floor or wall), or nil if the cursor is off the plot.
local function aim(id: string, ignoreUid: string?): Placement?
	if not state then
		return nil
	end
	local piece = Build.ById[id]
	local position = cursorPosition()
	if piece.Layer == "Wall" then
		local uid, result = pieceUnderCursor(position)
		local target = uid and state.Layout.Pieces[uid]
		if not result or not target or uid == ignoreUid or not Build.ById[target.Id].Mountable then
			return nil
		end
		local hitLocal = state.Origin:PointToObjectSpace(result.Position)
		local normal = state.Origin:VectorToObjectSpace(result.Normal)
		if math.abs(normal.Y) > 0.5 then
			return nil -- top of the wall, not a face
		end
		-- The piece's back (+Z) goes against the wall: local +Z maps to (sin R, cos R) = -normal.
		local r = BuildRules.NormalizeRotation(
			BuildRules.Snap(math.deg(math.atan2(-normal.X, -normal.Z)), Build.FINE_ROTATE_STEP)
		)
		local out = hitLocal + Vector3.new(normal.X, 0, normal.Z).Unit * (piece.Size.Z / 2)
		local x, z = BuildRules.Snap(out.X, Build.FINE_GRID), BuildRules.Snap(out.Z, Build.FINE_GRID)
		local y = math.max(0, BuildRules.Snap(hitLocal.Y - piece.Size.Y / 2, grid()))
		return { Id = id, X = x, Y = y, Z = z, R = r, T = 0, Paid = piece.Cost }
	end
	local point = floorPoint(position)
	if not point then
		return nil
	end
	local x, z = snapPosition(id, point.X, point.Z, rotation)
	return { Id = id, X = x, Y = 0, Z = z, R = rotation, T = 0, Paid = piece.Cost }
end

local function canAfford(id: string): (boolean, string?)
	if not state then
		return false, nil
	end
	local piece = Build.ById[id]
	if (state.Inventory[id] or 0) > 0 or piece.Cost <= 0 then
		return true, nil
	end
	local clientState = StateController.Get()
	if clientState and clientState.Cash < piece.Cost then
		return false, `Need ${piece.Cost}`
	end
	return true, nil
end

local function updateGhost()
	local id: string? = nil
	local ignoreUid: string? = nil
	if mode == "Place" or mode == "Fill" then
		id = pieceId
	elseif mode == "Move" and selectedUid and state and state.Layout.Pieces[selectedUid] then
		id = state.Layout.Pieces[selectedUid].Id
		ignoreUid = selectedUid
	end
	if not id or not state then
		clearGhost()
		return
	end
	ensureGhost(id)
	local placement = aim(id, ignoreUid)
	current = placement
	if not placement or not ghost then
		if ghost then
			ghost:PivotTo(CFrame.new(0, -1000, 0))
		end
		currentReason = if Build.ById[id].Layer == "Wall" then "Point at a wall" else "Point at your plot"
		setStatus(currentReason, true)
		return
	end
	local ctx = context() :: BuildRules.Context
	local reason = BuildRules.Validate(state.Layout, placement, ctx, ignoreUid)
	if not reason and ignoreUid and #BuildRules.DependentsOf(state.Layout, ignoreUid, placement) > 0 then
		reason = "Move the pieces hanging on it first"
	end
	if not reason and mode ~= "Move" then
		local ok, why = canAfford(id)
		if not ok then
			reason = why
		end
	end
	currentReason = reason
	ghost:PivotTo(PieceModels.PlacementCFrame(state.Origin, placement))
	if ghostHighlight then
		ghostHighlight.FillColor = if reason then GHOST_BAD else GHOST_OK
		ghostHighlight.OutlineColor = if reason then GHOST_BAD else GHOST_OK
	end
	if reason then
		setStatus(reason, true)
	else
		local piece = Build.ById[id]
		local owned = state.Inventory[id] or 0
		local price = if mode == "Move" then "" elseif owned > 0 then " (owned)" else `  ${piece.Cost}`
		setStatus(`{piece.Name}{price}  ·  {rotation}°`, false)
	end

	-- Floor fill preview box
	if mode == "Fill" and fillStart and fillBox then
		local piece = Build.ById[id]
		local minX = math.min(fillStart.X, placement.X) - piece.Size.X / 2
		local maxX = math.max(fillStart.X, placement.X) + piece.Size.X / 2
		local minZ = math.min(fillStart.Z, placement.Z) - piece.Size.Z / 2
		local maxZ = math.max(fillStart.Z, placement.Z) + piece.Size.Z / 2
		fillBox.Size = Vector3.new(maxX - minX, 0.3, maxZ - minZ)
		fillBox.CFrame = state.Origin * CFrame.new((minX + maxX) / 2, 0.2, (minZ + maxZ) / 2)
	end
end

-- Highlights -----------------------------------------------------------------------------------

local function modelFor(uid: string): Model?
	local folder = piecesFolder()
	local model = folder and folder:FindFirstChild(uid)
	return if model and model:IsA("Model") then model else nil
end

local function refreshHighlights()
	if selectHighlight then
		selectHighlight.Adornee = if active and selectedUid and mode ~= "Move" then modelFor(selectedUid) else nil
	end
	for _, highlight in warnHighlights do
		highlight:Destroy()
	end
	table.clear(warnHighlights)
	if active and state then
		for _, uid in state.Unreachable do
			local model = modelFor(uid)
			if model then
				local highlight = Instance.new("Highlight")
				highlight.FillColor = GHOST_BAD
				highlight.OutlineColor = GHOST_BAD
				highlight.FillTransparency = 0.7
				highlight.Adornee = model
				highlight.Parent = gui
				table.insert(warnHighlights, highlight)
			end
		end
	end
end

local function updateBounds()
	if not boundsBox or not state then
		return
	end
	boundsBox.Size = Vector3.new(state.Half * 2, 0.2, state.Half * 2)
	boundsBox.CFrame = state.Origin * CFrame.new(0, 0.1, 0)
	boundsBox.Parent = if active then Workspace else nil
end

-- Server requests ------------------------------------------------------------------------------

local function request(name: string, ...: any): boolean
	if busy then
		return false
	end
	busy = true
	local ok, success, message = pcall(function(...)
		return Remotes.GetFunction(name):InvokeServer(...)
	end, ...)
	busy = false
	if not ok then
		setStatus("Couldn't reach the server", true)
		return false
	end
	if message then
		setStatus(message, not success or string.sub(message, 1, 7) == "Warning")
	end
	return success == true
end

-- Catalogue ------------------------------------------------------------------------------------

local selectPiece: (string) -> ()
local renderCatalogue: () -> ()
local renderSelection: () -> ()

function renderCatalogue()
	for _, child in tabs:GetChildren() do
		if child:IsA("TextButton") then
			child.BackgroundColor3 = if child.Name == category then BLUE else GREY
		end
	end
	for _, child in cards:GetChildren() do
		if child:IsA("TextButton") then
			child:Destroy()
		end
	end
	if not state then
		return
	end
	local order = 0
	for _, piece in Build.List do
		if piece.Category ~= category then
			continue
		end
		order += 1
		local owned = state.Inventory[piece.Id] or 0
		local locked = state.GarageLevel < piece.RequiresGarageLevel
		local placedLifts = if piece.Kind == "Lift" then BuildRules.CountPlaced(state.Layout, piece.Id) else 0
		local subtitle = if locked
			then `Lv {piece.RequiresGarageLevel}`
			elseif owned > 0 then `Owned x{owned}`
			elseif piece.Kind == "Lift" then `{placedLifts}/{state.LiftCap} placed`
			elseif piece.Cost == 0 then "Free"
			else `${piece.Cost}`
		local card = button(
			piece.Id,
			`{piece.Name}\n{subtitle}`,
			if locked then GREY elseif pieceId == piece.Id then GREEN else PANEL,
			UDim2.fromOffset(110, 70),
			cards
		)
		card.LayoutOrder = order
		card.TextSize = 14
		card.TextWrapped = true
		card.AutoButtonColor = not locked
		card.Activated:Connect(function()
			if locked then
				setStatus(`{piece.Name} unlocks at Garage Lv {piece.RequiresGarageLevel}`, true)
				return
			end
			selectPiece(piece.Id)
		end)
	end
end

local function setMode(newMode: string)
	mode = newMode
	fillStart = nil
	if fillBox then
		fillBox.Parent = nil
	end
	if newMode ~= "Place" and newMode ~= "Fill" then
		pieceId = nil
	end
	if newMode ~= "Move" and newMode ~= "Select" then
		selectedUid = nil
	end
	paintPanel.Visible = false
	touchBar.Visible = active and UserInputService.TouchEnabled and newMode ~= "Select"
	clearGhost()
	renderSelection()
	renderCatalogue()
	refreshHighlights()
	if newMode == "Select" then
		setStatus("Pick a piece below, or click a placed piece to change it", false)
	end
end

function selectPiece(id: string)
	pieceId = id
	selectedUid = nil
	setMode(if Build.ById[id].Layer == "Floor" then "Fill" else "Place")
	pieceId = id
	renderCatalogue()
	if mode == "Fill" then
		setStatus("Click to place one tile, or drag to fill an area", false)
	end
end

-- Selection panel ------------------------------------------------------------------------------

function renderSelection()
	local placement = selectedUid and state and state.Layout.Pieces[selectedUid]
	selectionPanel.Visible = active and placement ~= nil and mode == "Select"
	if not placement or not state then
		return
	end
	local piece = Build.ById[placement.Id]
	local refund = BuildRules.Refund(placement, state.Now + (os.time() - receivedAt))
	selectionTitle.Text = piece.Name .. (if placement.Slot then `  (lift {placement.Slot})` else "")
	deleteButton.Text = if refund > 0 then `Delete (+${refund})` else "Delete"
end

local function rotateSelected()
	local placement = selectedUid and state and state.Layout.Pieces[selectedUid]
	if not placement or not selectedUid then
		return
	end
	local r = BuildRules.NormalizeRotation(placement.R + rotateStep())
	local x, z = placement.X, placement.Z
	if Build.ById[placement.Id].Layer ~= "Wall" and r % 90 == 0 then
		x, z = snapPosition(placement.Id, x, z, r)
	end
	request(Remotes.Functions.Build_Move, selectedUid, x, placement.Y, z, r)
end

local function deleteSelected()
	if selectedUid then
		local uid = selectedUid
		if request(Remotes.Functions.Build_Delete, uid) then
			selectedUid = nil
			setMode("Select")
		end
	end
end

local function startMove()
	local placement = selectedUid and state and state.Layout.Pieces[selectedUid]
	if placement then
		rotation = placement.R
		setMode("Move")
		setStatus("Click where it should go. R rotates, Esc cancels", false)
	end
end

local function buildPaintPanel()
	for _, child in paintPanel:GetChildren() do
		if child:IsA("TextButton") then
			child:Destroy()
		end
	end
	local order = 0
	for _, colour in Build.Colours do
		order += 1
		local swatch = button(colour.Id, "", colour.Color, UDim2.fromOffset(44, 44), paintPanel)
		swatch.LayoutOrder = order
		swatch.Activated:Connect(function()
			if selectedUid then
				request(Remotes.Functions.Build_Paint, selectedUid, colour.Id, nil)
			end
		end)
	end
	for _, material in Build.Materials do
		order += 1
		local locked = state ~= nil and state.GarageLevel < material.RequiresGarageLevel
		local chip = button(
			`Material_{material.Id}`,
			if locked then `Lv {material.RequiresGarageLevel}` else material.Name,
			if locked then GREY else PANEL,
			UDim2.fromOffset(92, 44),
			paintPanel
		)
		chip.TextSize = 13
		chip.LayoutOrder = order
		chip.Activated:Connect(function()
			if selectedUid then
				request(Remotes.Functions.Build_Paint, selectedUid, nil, material.Id)
			end
		end)
	end
end

-- Actions --------------------------------------------------------------------------------------

local function confirm()
	if not active or busy then
		return
	end
	if mode == "Select" then
		local uid = pieceUnderCursor(cursorPosition())
		selectedUid = uid
		paintPanel.Visible = false
		renderSelection()
		refreshHighlights()
		if not uid then
			setStatus("Pick a piece below, or click a placed piece to change it", false)
		end
		return
	end
	updateGhost()
	local placement = current
	if not placement then
		return
	end
	if mode == "Fill" then
		if not fillStart then
			fillStart = placement
			if fillBox then
				fillBox.Parent = Workspace
			end
			return
		end
		local start = fillStart
		fillStart = nil
		if fillBox then
			fillBox.Parent = nil
		end
		if start.X == placement.X and start.Z == placement.Z then
			request(Remotes.Functions.Build_Place, placement.Id, placement.X, 0, placement.Z, 0)
		else
			request(Remotes.Functions.Build_Fill, placement.Id, start.X, start.Z, placement.X, placement.Z)
		end
		return
	end
	if currentReason then
		return
	end
	if mode == "Place" then
		request(Remotes.Functions.Build_Place, placement.Id, placement.X, placement.Y, placement.Z, placement.R)
	elseif mode == "Move" and selectedUid then
		local uid = selectedUid
		if request(Remotes.Functions.Build_Move, uid, placement.X, placement.Y, placement.Z, placement.R) then
			setMode("Select")
			selectedUid = uid
			renderSelection()
			refreshHighlights()
		end
	end
end

local function rotate()
	if mode == "Select" then
		rotateSelected()
		return
	end
	rotation = BuildRules.NormalizeRotation(BuildRules.Snap(rotation, rotateStep()) + rotateStep())
end

local function cancel()
	if mode == "Fill" and fillStart then
		fillStart = nil
		if fillBox then
			fillBox.Parent = nil
		end
	elseif mode ~= "Select" then
		local uid = if mode == "Move" then selectedUid else nil
		setMode("Select")
		selectedUid = uid
		renderSelection()
		refreshHighlights()
	elseif selectedUid then
		selectedUid = nil
		renderSelection()
		refreshHighlights()
	else
		BuildController.Exit()
	end
end

local function toggleFineGrid()
	fineGrid = not fineGrid
	gridButton.Text = if fineGrid then "Grid 0.25" else "Grid 1"
end

local function toggleFineRotate()
	fineRotate = not fineRotate
	rotateButton.Text = if fineRotate then "Turn 15°" else "Turn 90°"
end

-- Camera ---------------------------------------------------------------------------------------

local function updateCamera(dt: number)
	if not state then
		return
	end
	local camera = Workspace.CurrentCamera
	local move = panInput + gamepadPan
	if move.Magnitude > 0 then
		local speed = PAN_SPEED * zoom * dt
		local forward = Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
		local right = Vector3.new(math.cos(yaw), 0, -math.sin(yaw))
		focus += (right * move.X + forward * move.Y) * speed
	end
	yaw += (turnInput + gamepadTurn) * TURN_SPEED * dt
	local limit = state.Half + 20
	focus = Vector3.new(math.clamp(focus.X, -limit, limit), 0, math.clamp(focus.Z, -limit, limit))
	local offset = CFrame.Angles(0, yaw, 0) * CFrame.Angles(-pitch, 0, 0) * Vector3.new(0, 0, zoom)
	local eye = state.Origin * (focus + offset)
	camera.CFrame = CFrame.lookAt(eye, state.Origin * focus)
end

local function onRender(dt: number)
	if not active then
		return
	end
	if UserInputService.GamepadEnabled and UserInputService:GetLastInputType().Name:find("Gamepad") then
		local camera = Workspace.CurrentCamera
		cursorOverride = camera.ViewportSize / 2
	end
	updateCamera(dt)
	updateGhost()
end

local function sinkMovement(
	_name: string,
	inputState: Enum.UserInputState,
	input: InputObject
): Enum.ContextActionResult
	local down = if inputState == Enum.UserInputState.Begin
		then 1
		elseif inputState == Enum.UserInputState.End then -1
		else 0
	if down ~= 0 then
		local key = input.KeyCode
		if key == Enum.KeyCode.W or key == Enum.KeyCode.Up then
			panInput += Vector2.new(0, down)
		elseif key == Enum.KeyCode.S or key == Enum.KeyCode.Down then
			panInput -= Vector2.new(0, down)
		elseif key == Enum.KeyCode.A or key == Enum.KeyCode.Left then
			panInput -= Vector2.new(down, 0)
		elseif key == Enum.KeyCode.D or key == Enum.KeyCode.Right then
			panInput += Vector2.new(down, 0)
		elseif key == Enum.KeyCode.Q then
			turnInput += down
		elseif key == Enum.KeyCode.E then
			turnInput -= down
		end
	end
	if input.KeyCode == Enum.KeyCode.Thumbstick1 then
		gamepadPan = Vector2.new(input.Position.X, input.Position.Y)
		if gamepadPan.Magnitude < 0.15 then
			gamepadPan = Vector2.zero
		end
	elseif input.KeyCode == Enum.KeyCode.Thumbstick2 then
		gamepadTurn = if math.abs(input.Position.X) > 0.15 then -input.Position.X else 0
	end
	return Enum.ContextActionResult.Sink
end

-- Enter / exit ---------------------------------------------------------------------------------

function BuildController.Enter()
	if active then
		return
	end
	local humanoid = player.Character and player.Character:FindFirstChildOfClass("Humanoid")
	if humanoid and humanoid.SeatPart then
		setStatus("Get out of the car first", true)
		return
	end
	if not state then
		local fresh = Remotes.GetFunction(Remotes.Functions.Build_RequestState):InvokeServer()
		if fresh then
			state = fresh
			receivedAt = os.time()
		end
	end
	if not state then
		return
	end
	active = true
	focus, yaw, pitch = Vector3.zero, 0, math.rad(55)
	zoom = math.clamp(state.Half * 1.4, CAMERA_ZOOM_MIN, CAMERA_ZOOM_MAX)
	Workspace.CurrentCamera.CameraType = Enum.CameraType.Scriptable
	ContextActionService:BindActionAtPriority(
		SINK_ACTION,
		sinkMovement,
		false,
		Enum.ContextActionPriority.High.Value + 10,
		Enum.KeyCode.W,
		Enum.KeyCode.A,
		Enum.KeyCode.S,
		Enum.KeyCode.D,
		Enum.KeyCode.Up,
		Enum.KeyCode.Down,
		Enum.KeyCode.Left,
		Enum.KeyCode.Right,
		Enum.KeyCode.Q,
		Enum.KeyCode.E,
		Enum.KeyCode.Space,
		Enum.KeyCode.Thumbstick1,
		Enum.KeyCode.Thumbstick2
	)
	-- Hide the regular HUD while building; the top bar shows cash.
	table.clear(hiddenGuis)
	local playerGui = player:FindFirstChildOfClass("PlayerGui")
	if playerGui then
		for _, other in playerGui:GetChildren() do
			if other:IsA("ScreenGui") and other ~= gui and other.Enabled then
				other.Enabled = false
				table.insert(hiddenGuis, other)
			end
		end
	end
	topBar.Visible = true
	catalogue.Visible = true
	buildButton.Text = "Done"
	buildPaintPanel()
	setMode("Select")
	updateBounds()
	renderConnection = RunService.RenderStepped:Connect(onRender)
end

function BuildController.Exit()
	if not active then
		return
	end
	active = false
	setMode("Select")
	clearGhost()
	if renderConnection then
		renderConnection:Disconnect()
		renderConnection = nil
	end
	ContextActionService:UnbindAction(SINK_ACTION)
	panInput, turnInput, gamepadPan, gamepadTurn = Vector2.zero, 0, Vector2.zero, 0
	cursorOverride = nil
	Workspace.CurrentCamera.CameraType = Enum.CameraType.Custom
	for _, other in hiddenGuis do
		other.Enabled = true
	end
	table.clear(hiddenGuis)
	topBar.Visible = false
	catalogue.Visible = false
	selectionPanel.Visible = false
	paintPanel.Visible = false
	touchBar.Visible = false
	buildButton.Text = "Build"
	updateBounds()
	refreshHighlights()
end

-- UI construction ------------------------------------------------------------------------------

local function buildGui()
	gui = create("ScreenGui", {
		Name = "BuildGui",
		ResetOnSpawn = false,
		IgnoreGuiInset = false,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 5,
	}, player:WaitForChild("PlayerGui"))

	buildButton = button("BuildButton", "Build", ORANGE, UDim2.fromOffset(120, 44), gui)
	buildButton.Position = UDim2.fromOffset(8, 316)
	buildButton.Activated:Connect(function()
		if active then
			BuildController.Exit()
		else
			BuildController.Enter()
		end
	end)

	-- Top bar: cash, status, undo/redo, grid, rotation step
	topBar = create("Frame", {
		Name = "TopBar",
		BackgroundColor3 = PANEL,
		BackgroundTransparency = 0.15,
		Position = UDim2.new(0.5, 0, 0, 8),
		AnchorPoint = Vector2.new(0.5, 0),
		Size = UDim2.new(0.9, 0, 0, 96),
		Visible = false,
	}, gui)
	local row = create("Frame", {
		Name = "Buttons",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(8, 6),
		Size = UDim2.new(1, -16, 0, 44),
	}, topBar)
	create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, row)
	cashLabel = text("Cash", "$0", 22, row)
	cashLabel.Size = UDim2.fromOffset(120, 44)
	cashLabel.LayoutOrder = 1
	undoButton = button("Undo", "Undo", GREY, UDim2.fromOffset(80, 44), row)
	undoButton.LayoutOrder = 2
	redoButton = button("Redo", "Redo", GREY, UDim2.fromOffset(80, 44), row)
	redoButton.LayoutOrder = 3
	gridButton = button("Grid", "Grid 1", BLUE, UDim2.fromOffset(100, 44), row)
	gridButton.LayoutOrder = 4
	rotateButton = button("RotateStep", "Turn 90°", BLUE, UDim2.fromOffset(100, 44), row)
	rotateButton.LayoutOrder = 5
	local rotateNow = button("Rotate", "Rotate (R)", BLUE, UDim2.fromOffset(100, 44), row)
	rotateNow.LayoutOrder = 6
	local exitButton = button("Exit", "Done", GREEN, UDim2.fromOffset(80, 44), row)
	exitButton.LayoutOrder = 7
	statusLabel = text("Status", "", 16, topBar)
	statusLabel.Position = UDim2.fromOffset(8, 56)
	statusLabel.Size = UDim2.new(1, -16, 0, 34)

	undoButton.Activated:Connect(function()
		request(Remotes.Functions.Build_Undo)
	end)
	redoButton.Activated:Connect(function()
		request(Remotes.Functions.Build_Redo)
	end)
	gridButton.Activated:Connect(toggleFineGrid)
	rotateButton.Activated:Connect(toggleFineRotate)
	rotateNow.Activated:Connect(rotate)
	exitButton.Activated:Connect(BuildController.Exit)

	-- Catalogue: category tabs + piece cards
	catalogue = create("Frame", {
		Name = "Catalogue",
		BackgroundColor3 = PANEL,
		BackgroundTransparency = 0.15,
		Position = UDim2.new(0.5, 0, 1, -8),
		AnchorPoint = Vector2.new(0.5, 1),
		Size = UDim2.new(0.9, 0, 0, 140),
		Visible = false,
	}, gui)
	tabs = create("Frame", {
		Name = "Tabs",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(8, 6),
		Size = UDim2.new(1, -16, 0, 44),
	}, catalogue)
	create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, tabs)
	for index, name in Build.Categories do
		local tab = button(name, name, GREY, UDim2.fromOffset(96, 44), tabs)
		tab.LayoutOrder = index
		tab.TextSize = 14
		tab.Activated:Connect(function()
			category = name
			renderCatalogue()
		end)
	end
	cards = create("ScrollingFrame", {
		Name = "Cards",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(8, 56),
		Size = UDim2.new(1, -16, 0, 78),
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.X,
		ScrollingDirection = Enum.ScrollingDirection.X,
		ScrollBarThickness = 6,
	}, catalogue)
	create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, cards)

	-- Selection panel: move, rotate, paint, delete
	selectionPanel = create("Frame", {
		Name = "SelectionPanel",
		BackgroundColor3 = PANEL,
		BackgroundTransparency = 0.1,
		Position = UDim2.new(1, -8, 0.5, 0),
		AnchorPoint = Vector2.new(1, 0.5),
		Size = UDim2.fromOffset(190, 290),
		Visible = false,
	}, gui)
	create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, selectionPanel)
	create("UIPadding", {
		PaddingTop = UDim.new(0, 8),
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 8),
	}, selectionPanel)
	selectionTitle = text("Title", "", 18, selectionPanel)
	selectionTitle.LayoutOrder = 1
	local full = UDim2.new(1, 0, 0, 44)
	local moveButton = button("Move", "Move (M)", BLUE, full, selectionPanel)
	moveButton.LayoutOrder = 2
	local turnButton = button("Rotate", "Rotate (R)", BLUE, full, selectionPanel)
	turnButton.LayoutOrder = 3
	local paintButton = button("Paint", "Paint", ORANGE, full, selectionPanel)
	paintButton.LayoutOrder = 4
	deleteButton = button("Delete", "Delete", RED, full, selectionPanel)
	deleteButton.LayoutOrder = 5
	local closeButton = button("Close", "Close", GREY, full, selectionPanel)
	closeButton.LayoutOrder = 6
	moveButton.Activated:Connect(startMove)
	turnButton.Activated:Connect(rotateSelected)
	paintButton.Activated:Connect(function()
		paintPanel.Visible = not paintPanel.Visible
	end)
	deleteButton.Activated:Connect(deleteSelected)
	closeButton.Activated:Connect(function()
		selectedUid = nil
		renderSelection()
		refreshHighlights()
	end)

	paintPanel = create("Frame", {
		Name = "PaintPanel",
		BackgroundColor3 = PANEL,
		BackgroundTransparency = 0.1,
		Position = UDim2.new(1, -206, 0.5, 0),
		AnchorPoint = Vector2.new(1, 0.5),
		Size = UDim2.fromOffset(210, 330),
		Visible = false,
	}, gui)
	create("UIGridLayout", {
		CellSize = UDim2.fromOffset(44, 44),
		CellPadding = UDim2.fromOffset(6, 6),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, paintPanel)
	create("UIPadding", { PaddingTop = UDim.new(0, 8), PaddingLeft = UDim.new(0, 8) }, paintPanel)

	-- Touch: confirm and cancel buttons for the ghost
	touchBar = create("Frame", {
		Name = "TouchBar",
		BackgroundTransparency = 1,
		Position = UDim2.new(1, -8, 1, -156),
		AnchorPoint = Vector2.new(1, 1),
		Size = UDim2.fromOffset(150, 150),
		Visible = false,
	}, gui)
	create("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder }, touchBar)
	local touchPlaceButton = button("Place", "Place", GREEN, UDim2.new(1, 0, 0, 44), touchBar)
	touchPlaceButton.LayoutOrder = 1
	local touchRotate = button("Rotate", "Rotate", BLUE, UDim2.new(1, 0, 0, 44), touchBar)
	touchRotate.LayoutOrder = 2
	local touchCancel = button("Cancel", "Cancel", GREY, UDim2.new(1, 0, 0, 44), touchBar)
	touchCancel.LayoutOrder = 3
	touchPlaceButton.Activated:Connect(confirm)
	touchRotate.Activated:Connect(rotate)
	touchCancel.Activated:Connect(cancel)

	selectHighlight = create("Highlight", {
		Name = "SelectionHighlight",
		FillColor = SELECT_COLOR,
		OutlineColor = SELECT_COLOR,
		FillTransparency = 0.75,
		DepthMode = Enum.HighlightDepthMode.AlwaysOnTop,
	}, gui)

	boundsBox = create("Part", {
		Name = "BuildBounds",
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		Transparency = 1,
	}, nil)
	create("SelectionBox", {
		Adornee = boundsBox,
		LineThickness = 0.25,
		Color3 = Color3.fromRGB(255, 210, 60),
		SurfaceTransparency = 1,
	}, boundsBox)

	fillBox = create("Part", {
		Name = "FillPreview",
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		Transparency = 0.6,
		Color = GHOST_OK,
		Material = Enum.Material.Neon,
	}, nil)
end

local function onState(newState: BuildRules.BuildState)
	state = newState
	receivedAt = os.time()
	if selectedUid and not newState.Layout.Pieces[selectedUid] then
		selectedUid = nil
	end
	undoButton.BackgroundColor3 = if newState.CanUndo then BLUE else GREY
	redoButton.BackgroundColor3 = if newState.CanRedo then BLUE else GREY
	updateBounds()
	if active then
		renderCatalogue()
		renderSelection()
		-- Highlights need the new models, which replicate a moment after the state.
		task.delay(0.2, refreshHighlights)
	end
end

-- Input ----------------------------------------------------------------------------------------

local function onInputBegan(input: InputObject, processed: boolean)
	if not active then
		if not processed and input.KeyCode == Enum.KeyCode.B then
			BuildController.Enter()
		end
		return
	end
	if processed then
		return
	end
	local ctrl = UserInputService:IsKeyDown(Enum.KeyCode.LeftControl)
		or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)
	local key = input.KeyCode
	if input.UserInputType == Enum.UserInputType.MouseButton1 then
		cursorOverride = nil
		confirm()
	elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
		orbiting = true
	elseif ctrl and key == Enum.KeyCode.Z then
		request(Remotes.Functions.Build_Undo)
	elseif ctrl and key == Enum.KeyCode.Y then
		request(Remotes.Functions.Build_Redo)
	elseif key == Enum.KeyCode.R or key == Enum.KeyCode.ButtonX then
		rotate()
	elseif key == Enum.KeyCode.F then
		toggleFineRotate()
	elseif key == Enum.KeyCode.G then
		toggleFineGrid()
	elseif key == Enum.KeyCode.M and mode == "Select" then
		startMove()
	elseif
		(key == Enum.KeyCode.Delete or key == Enum.KeyCode.X or key == Enum.KeyCode.ButtonY) and mode == "Select"
	then
		deleteSelected()
	elseif key == Enum.KeyCode.Escape or key == Enum.KeyCode.Backspace or key == Enum.KeyCode.ButtonB then
		cancel()
	elseif key == Enum.KeyCode.ButtonA then
		confirm()
	elseif key == Enum.KeyCode.ButtonL1 then
		zoom = math.clamp(zoom * 1.2, CAMERA_ZOOM_MIN, CAMERA_ZOOM_MAX)
	elseif key == Enum.KeyCode.ButtonR1 then
		zoom = math.clamp(zoom / 1.2, CAMERA_ZOOM_MIN, CAMERA_ZOOM_MAX)
	end
end

local function onInputEnded(input: InputObject, _processed: boolean)
	if input.UserInputType == Enum.UserInputType.MouseButton2 then
		orbiting = false
	elseif active and mode == "Fill" and fillStart and input.UserInputType == Enum.UserInputType.MouseButton1 then
		confirm() -- mouse up ends the drag (click-click also works)
	end
end

local function onInputChanged(input: InputObject, processed: boolean)
	if not active then
		return
	end
	if input.UserInputType == Enum.UserInputType.MouseWheel and not processed then
		zoom = math.clamp(zoom * (1 - input.Position.Z * 0.1), CAMERA_ZOOM_MIN, CAMERA_ZOOM_MAX)
	elseif input.UserInputType == Enum.UserInputType.MouseMovement then
		cursorOverride = nil -- back to the mouse after touch or gamepad
		if orbiting then
			yaw -= math.rad(input.Delta.X * 0.4)
			pitch = math.clamp(pitch + math.rad(input.Delta.Y * 0.3), CAMERA_PITCH_MIN, CAMERA_PITCH_MAX)
		end
	end
end

function BuildController.Init()
	buildGui()
end

function BuildController.Start()
	Remotes.GetEvent(Remotes.Events.Build_StateChanged).OnClientEvent:Connect(onState)
	StateController.OnChanged(function(clientState)
		cashLabel.Text = `${clientState.Cash}`
	end)
	UserInputService.InputBegan:Connect(onInputBegan)
	UserInputService.InputEnded:Connect(onInputEnded)
	UserInputService.InputChanged:Connect(onInputChanged)

	-- Touch: tap aims the ghost (or selects), one-finger drag pans, pinch zooms.
	UserInputService.TouchTap:Connect(function(positions, processed)
		if not active or processed or #positions == 0 then
			return
		end
		cursorOverride = positions[1]
		if mode == "Select" then
			confirm()
		end
	end)
	local lastPan = Vector2.zero
	UserInputService.TouchPan:Connect(function(_positions, translation: Vector2, _velocity, touchState, processed)
		if not active or processed then
			return
		end
		if touchState == Enum.UserInputState.Begin then
			lastPan = Vector2.zero
		end
		local delta = translation - lastPan
		lastPan = translation
		-- Drag the ground: the plot follows the finger.
		local studsPerPixel = 2 * zoom / math.max(Workspace.CurrentCamera.ViewportSize.Y, 1)
		local forward = Vector3.new(-math.sin(yaw), 0, -math.cos(yaw))
		local right = Vector3.new(math.cos(yaw), 0, -math.sin(yaw))
		focus -= (right * delta.X - forward * delta.Y) * studsPerPixel
	end)
	local pinchStartZoom = zoom
	UserInputService.TouchPinch:Connect(function(_positions, scale, _velocity, touchState, processed)
		if not active or processed then
			return
		end
		if touchState == Enum.UserInputState.Begin then
			pinchStartZoom = zoom
		end
		zoom = math.clamp(pinchStartZoom / math.max(scale, 0.05), CAMERA_ZOOM_MIN, CAMERA_ZOOM_MAX)
	end)
	player.CharacterAdded:Connect(function()
		BuildController.Exit()
	end)
end

return BuildController
