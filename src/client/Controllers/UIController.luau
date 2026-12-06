--!strict
--[[
  UIController
  Purpose:  The game's HUD and menus in the house style (UI/Theme + UI/Kit):
            - Top left: cash counter (counts up, flashes green, "+$" floats), garage level,
              storage bar and the garage upgrade button; the Crew badge sits next to it
            - Left rail: Garage, Storage, Upgrades, Build, Shop, Invite, Settings (icon + label);
              other systems add theirs with UIController.AddRailButton
            - Right: "Next goal" card and the Golden Pile button; driving actions while driving
            - Side sheets (the car stays visible): Garage (Parts and Drive tabs), Storage,
              Upgrades, Settings; the part picker opens beside the Garage sheet
            - Bottom centre: part reveal card (slides up, tap to dismiss), sell breakdown card
              (total counts up, confetti on records); top centre: toasts (max 2) and banners
            Works with touch, mouse and keyboard, gamepad (D-pad left focuses the rail, B closes)
            and console (bigger scale). Every request still goes to the server, which decides.
  Doc:      Development guideline, section 4.2-4.4, 5.2, 5.4, 10.1-10.4, 11.3
  Uses:     StateController, SoundController, BuildController (Enter), UI/Theme, UI/Kit, UI/Juice,
            UI/Platform, UI/Skin, Remotes, PriceFormula, VehicleStats, Config/Items, Config/Rarities,
            Config/Vehicles, Config/Economy, Config/Tools, Config/Driving
  Used by:  Client bootstrap, OnboardingController, ShopController (AddRailButton)
  UI:       PlayerGui/HUD/Root/{TopRow/CashPanel(/UpgradeButton), Rail/{GarageButton, StorageButton,
            UpgradesButton, BuildButton, SettingsButton, ...}, RightColumn/{NextGoal, ...},
            GarageSheet/{Tabs, Pages/{BuildPanel, DrivePage}}, StorageSheet/StoragePanel,
            UpgradesSheet/UpgradesPanel, SettingsSheet, PartPicker, RevealCard, SellCard,
            TopCenter/Toast, CashEarnedFloat}
  Adopts:   Restyles and places elements other controllers make, by name, without changing them:
            CrewHUD/{CrewBadge, InviteButton, GoldenPileButton, HeavyHaulCard},
            DriveHUD/{VehicleCards, Speedo + its Flip/Hitch/Return buttons, DragPanel, DriveToast},
            BuildGui/BuildButton (hidden: the rail's Build button replaces it),
            MapHUD/Minimap (top right on touch screens), ShopGui/CashRushBanner
]]

local ContextActionService = game:GetService("ContextActionService")
local GuiService = game:GetService("GuiService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SocialService = game:GetService("SocialService")
local TweenService = game:GetService("TweenService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Items = require(Shared.Config.Items)
local Rarities = require(Shared.Config.Rarities)
local Vehicles = require(Shared.Config.Vehicles)
local Economy = require(Shared.Config.Economy)
local Tools = require(Shared.Config.Tools)
local PriceFormula = require(Shared.PriceFormula)
local VehicleStats = require(Shared.VehicleStats)
local Driving = require(Shared.Config.Driving)
local Remotes = require(Shared.Remotes)
local Types = require(Shared.Types)
local StateController = require(script.Parent.StateController)
local SoundController = require(script.Parent.SoundController)

local UI = script.Parent.Parent.UI
local Theme = require(UI.Theme)
local Kit = require(UI.Kit)
local Juice = require(UI.Juice)
local Platform = require(UI.Platform)
local Skin = require(UI.Skin)

local C = Theme.Color
local REVEAL_SECONDS = 2
local TOAST_SECONDS = 2
local MAX_TOASTS = 2
local SELL_CARD_SECONDS = 3.5
local SCRAP_CONFIRM_SECONDS = 2.5
local CLOSE_ACTION = "JF_CloseSheet"
local FOCUS_ACTION = "JF_FocusRail"

local UIController = {}

local player = Players.LocalPlayer
local gui: ScreenGui
local root: Frame
local rootScale: UIScale
local topRow: Frame
local cashPanel: Frame
local cashLabel: TextLabel
local levelChip: TextLabel
local storageText: TextLabel
local storageFill: Frame
local upgradeButton: TextButton
local rail: Frame
local railGrid: UIGridLayout
local rightColumn: Frame
local goalCard: TextButton
local goalTitle: TextLabel
local goalText: TextLabel
local goalFill: Frame
local goalBar: Frame
local goalAction: (() -> ())? = nil
local driveActions: Frame
local topCenter: Frame
local toastStack: Frame
local revealCard: TextButton
local sellCard: TextButton
local picker: Kit.Panel
local pickerList: ScrollingFrame
local buildPanel: ScrollingFrame
local drivePage: Frame
local storagePanel: ScrollingFrame
local storageList: Frame
local storageHeader: Frame
local upgradesPanel: ScrollingFrame
local versionLabel: TextLabel
local garageTab = "Parts"
local tabButtons: { [string]: TextButton } = {}

type Sheet = { Id: string, Panel: Kit.Panel, Button: TextButton? }
local sheets: { [string]: Sheet } = {}
local openSheetId: string? = nil

type RailEntry = { Id: string, Button: TextButton, Key: Enum.KeyCode? }
local railEntries: { [string]: RailEntry } = {}

local lastCash: number? = nil
local bestSale = 0
local storageFilter = "All"
local pendingPunch: string? = nil

-- ===== Helpers =====

local function money(amount: number): string
	local whole = tostring(math.floor(math.abs(amount) + 0.5))
	local formatted = whole:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if formatted:sub(1, 1) == "," then
		formatted = formatted:sub(2)
	end
	return (if amount < 0 then "-$" else "$") .. formatted
end
UIController.Money = money

local function rarityColor(part: Types.PartInstance): Color3
	local rarity = Rarities.ById[part.Rarity]
	return if rarity then rarity.Color else C.Disabled
end

local function partName(part: Types.PartInstance): string
	local item = Items.ById[part.ItemId]
	if not item then
		return part.ItemId
	end
	return `{item.Brand} {item.DisplayName}`
end

local function rarityName(part: Types.PartInstance): string
	local rarity = Rarities.ById[part.Rarity]
	return if rarity then rarity.Name else "?"
end

local function percent(condition: number): string
	return `{math.floor(condition * 100 + 0.5)}%`
end

local function findPart(state: Types.ClientState, uid: string): Types.ClientPart?
	for _, part in state.Parts do
		if part.Uid == uid then
			return part
		end
	end
	return nil
end

local function clear(container: Instance)
	for _, child in container:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

-- Re-renders destroy and rebuild rows; keep the gamepad selection on the same-named button.
local function keepSelection(container: Instance, rebuild: () -> ())
	local selected = GuiService.SelectedObject
	local name = if selected and selected:IsDescendantOf(container) then selected.Name else nil
	rebuild()
	if name then
		local again = container:FindFirstChild(name, true)
		if again and again:IsA("GuiObject") then
			GuiService.SelectedObject = again
		end
	end
end

-- ===== Toasts (top centre, max 2, 2 s) =====

local function showToast(message: string, isError: boolean?)
	if typeof(message) ~= "string" or message == "" then
		return
	end
	local toasts = {}
	for _, child in toastStack:GetChildren() do
		if child:IsA("TextLabel") then
			table.insert(toasts, child)
		end
	end
	table.sort(toasts, function(a, b)
		return a.LayoutOrder < b.LayoutOrder
	end)
	while #toasts >= MAX_TOASTS do
		local oldest = table.remove(toasts, 1)
		if oldest then
			oldest:Destroy()
		end
	end
	local toast = Kit.Label(message, 18, nil, {
		Heading = true,
		Align = Enum.TextXAlignment.Center,
		Wrap = true,
		Name = "ToastMessage",
	})
	toast:SetAttribute("SkinDone", true)
	toast.LayoutOrder = math.floor(os.clock() * 100)
	toast.AutomaticSize = Enum.AutomaticSize.Y
	toast.Size = UDim2.new(1, 0, 0, 40)
	toast.BackgroundColor3 = C.Panel
	toast.BackgroundTransparency = 0.05
	Kit.Corner(toast, 20)
	Kit.Padding(toast, 16, 16, 8, 8)
	Kit.Stroke(toast, if isError then C.Danger else C.Ink, 3)
	toast.Parent = toastStack
	Juice.Open(toast)
	SoundController.Play(if isError then "UiError" else "Toast")
	task.delay(TOAST_SECONDS, function()
		if not toast.Parent then
			return
		end
		local fade = TweenInfo.new(0.25)
		TweenService:Create(toast, fade, { TextTransparency = 1, BackgroundTransparency = 1 }):Play()
		local stroke = toast:FindFirstChildOfClass("UIStroke")
		if stroke then
			TweenService:Create(stroke, fade, { Transparency = 1 }):Play()
		end
		task.delay(0.3, function()
			toast:Destroy()
		end)
	end)
end
UIController.ShowToast = showToast

-- Sends a request; the server decides. Shows the server's message, runs onOk on success.
local function call(remoteName: string, args: { any }, onOk: (() -> ())?)
	task.spawn(function()
		local ok, message = Remotes.GetFunction(remoteName):InvokeServer(table.unpack(args))
		if ok and onOk then
			onOk()
		end
		if message then
			showToast(message, not ok)
		elseif not ok then
			showToast("Couldn't do that", true)
		end
	end)
end

-- ===== Sheets =====

local function selectFirstIn(container: Instance)
	if not Platform.IsGamepad() then
		return
	end
	task.defer(function()
		for _, descendant in container:GetDescendants() do
			if descendant:IsA("GuiButton") and descendant.Visible and descendant.Selectable and descendant.Name ~= "CloseButton" then
				GuiService.SelectedObject = descendant
				return
			end
		end
	end)
end

local closeSheet: () -> ()

local function bindClose(on: boolean)
	if on then
		ContextActionService:BindActionAtPriority(CLOSE_ACTION, function(_, inputState)
			if inputState == Enum.UserInputState.Begin then
				closeSheet()
				return Enum.ContextActionResult.Sink
			end
			return Enum.ContextActionResult.Pass
		end, false, Enum.ContextActionPriority.High.Value, Enum.KeyCode.ButtonB)
	else
		ContextActionService:UnbindAction(CLOSE_ACTION)
	end
end

local function closePicker()
	if picker.Frame.Visible then
		Juice.Close(picker.Frame)
	end
end

local function openSheet(id: string)
	local sheet = sheets[id]
	if not sheet then
		return
	end
	if openSheetId == id then
		return
	end
	for otherId, other in sheets do
		if otherId ~= id and other.Panel.Frame.Visible then
			other.Panel.Frame.Visible = false
		end
	end
	closePicker()
	openSheetId = id
	Juice.Open(sheet.Panel.Frame)
	SoundController.Play("UiOpen")
	rightColumn.Visible = false
	for railId, entry in railEntries do
		entry.Button:SetAttribute("Active", railId == id)
		local face = if railId == id then C.Accent else (entry.Button:GetAttribute("Face") :: Color3?) or C.Header
		Kit.SetButtonColor(entry.Button, face)
	end
	bindClose(true)
	selectFirstIn(sheet.Panel.Body)
end
UIController.OpenSheet = openSheet

closeSheet = function()
	local id = openSheetId
	if not id then
		return
	end
	openSheetId = nil
	closePicker()
	local sheet = sheets[id]
	if sheet then
		Juice.Close(sheet.Panel.Frame)
	end
	SoundController.Play("UiClose")
	rightColumn.Visible = true
	for _, entry in railEntries do
		Kit.SetButtonColor(entry.Button, (entry.Button:GetAttribute("Face") :: Color3?) or C.Header)
	end
	bindClose(false)
	local selected = GuiService.SelectedObject
	if Platform.IsGamepad() and (not selected or (sheet and selected:IsDescendantOf(sheet.Panel.Frame))) then
		local entry = railEntries[id]
		GuiService.SelectedObject = if entry then entry.Button else nil
	end
end
UIController.CloseSheet = closeSheet

function UIController.IsSheetOpen(id: string): boolean
	return openSheetId == id
end

local function toggleSheet(id: string)
	if openSheetId == id then
		closeSheet()
	else
		openSheet(id)
	end
end

local function makeSheet(id: string, title: string, icon: string, accent: Color3?): Sheet
	local panel = Kit.Panel(root, {
		Name = `{id}Sheet`,
		Title = title,
		Icon = icon,
		Accent = accent,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -10, 0, 8),
		Size = UDim2.new(0, Theme.Size.SheetWidth, 1, -24),
	})
	panel.Frame.Visible = false
	panel.Frame.ZIndex = 5
	if panel.CloseButton then
		panel.CloseButton.Activated:Connect(closeSheet)
	end
	local sheet = { Id = id, Panel = panel, Button = nil }
	sheets[id] = sheet
	return sheet
end

-- ===== Rail =====

local function railButton(id: string, label: string, icon: string, order: number, face: Color3?): TextButton
	local color = face or C.Header
	local button = Kit.Button(rail, {
		Name = `{id}Button`,
		Text = "",
		Color = color,
		Order = order,
	})
	button:SetAttribute("Face", color)
	local onAccent = color == C.Accent
	local iconLabel = Kit.Label(icon, 26, button, { Heading = true, Align = Enum.TextXAlignment.Center, Name = "Icon", Height = 30 })
	iconLabel.Position = UDim2.fromOffset(0, 5)
	local name = Kit.Label(label, 14, button, {
		Bold = true,
		Align = Enum.TextXAlignment.Center,
		Name = "Label",
		Color = if onAccent then C.TextDark else C.Text,
		Height = 16,
	})
	name.AnchorPoint = Vector2.new(0, 1)
	name.Position = UDim2.new(0, 0, 1, -9)
	return button
end

local function refreshHints()
	local first: RailEntry? = nil
	for _, entry in railEntries do
		if not first or entry.Button.LayoutOrder < first.Button.LayoutOrder then
			first = entry
		end
		Kit.Hint(entry.Button, if entry.Key and Platform.Input() == "KeyboardMouse" then Platform.Hint(entry.Key, nil) else nil)
	end
	if first and Platform.IsGamepad() then
		Kit.Hint(first.Button, Platform.Hint(nil, Enum.KeyCode.DPadLeft))
	end
	for _, child in driveActions:GetChildren() do
		if child:IsA("GuiButton") then
			local key = child:GetAttribute("HintKey")
			if typeof(key) == "string" then
				Kit.Hint(child, if Platform.Input() == "KeyboardMouse" then key else nil)
			end
		end
	end
end

-- Adds a menu button to the left rail. Other controllers (shop, collection book) use this.
-- order: Garage 10, Storage 20, Upgrades 30, Build 40, Shop 50, Invite 60, Settings 90.
function UIController.AddRailButton(
	id: string,
	label: string,
	icon: string,
	order: number,
	onActivated: () -> (),
	accent: Color3?,
	key: Enum.KeyCode?
): TextButton
	local existing = railEntries[id]
	if existing then
		existing.Button:Destroy()
	end
	local face = accent or (if id == "Shop" then C.Accent else nil)
	local button = railButton(id, label, icon, order, face)
	button.Activated:Connect(onActivated)
	railEntries[id] = { Id = id, Button = button, Key = key }
	refreshHints()
	return button
end

function UIController.GetRailButton(id: string): TextButton?
	local entry = railEntries[id]
	return if entry then entry.Button else nil
end

local function layout()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local scale = Platform.Scale()
	rootScale.Scale = scale
	local compact = Platform.IsCompact()
	local view = camera.ViewportSize / scale
	-- Rail sits under the top row; on touch screens it stays out of the thumbstick zone.
	local top = 8 + topRow.AbsoluteSize.Y / scale + 12
	local bottomReserve = if Platform.IsTouch() then view.Y * 0.38 else 16
	local cell = if compact then 58 else Theme.Size.RailCell
	local rows = math.max(2, math.floor((view.Y - top - bottomReserve) / (cell + 8)))
	railGrid.CellSize = UDim2.fromOffset(cell, cell)
	railGrid.FillDirectionMaxCells = rows
	rail.Position = UDim2.fromOffset(10, top)
	-- Sheets: full height on the right; leave room above the jump button on touch
	for _, sheet in sheets do
		local width = math.min(Theme.Size.SheetWidth, view.X * 0.45)
		sheet.Panel.Frame.Size = UDim2.new(0, width, 1, if Platform.IsTouch() then -28 else -20)
	end
	picker.Frame.Position = UDim2.new(1, -(math.min(Theme.Size.SheetWidth, view.X * 0.45) + 22), 0, 8)
	-- Right column: below the minimap when the minimap moves to the top right (touch)
	if Platform.IsTouch() then
		rightColumn.AnchorPoint = Vector2.new(1, 0)
		rightColumn.Position = UDim2.new(1, -10, 0, 200 / scale)
	else
		rightColumn.AnchorPoint = Vector2.new(1, 0.5)
		rightColumn.Position = UDim2.new(1, -10, 0.45, 0)
	end
	refreshHints()
end

-- ===== Cash panel and next goal =====

local function renderCash(state: Types.ClientState)
	local previous = lastCash or state.Cash
	lastCash = state.Cash
	if previous ~= state.Cash then
		Juice.CountUp(cashLabel, previous, state.Cash, money)
		if state.Cash > previous then
			Juice.Punch(cashLabel, 0.14)
		end
	else
		cashLabel.Text = money(state.Cash)
	end
	levelChip.Text = `Lv {state.GarageLevel}`
	storageText.Text = `{Theme.Icon.Storage} {state.StorageUsed}/{state.StorageCap}`
	local fill = if state.StorageCap > 0 then state.StorageUsed / state.StorageCap else 0
	TweenService:Create(storageFill, Theme.Motion.Fade, { Size = UDim2.fromScale(math.clamp(fill, 0, 1), 1) }):Play()
	storageFill.BackgroundColor3 = if fill >= 1 then C.Danger elseif fill >= 0.8 then C.Rust else C.Positive
	if state.NextUpgradeCost then
		upgradeButton.Visible = true
		upgradeButton.Text = `{Theme.Icon.Upgrades} Lv {state.GarageLevel + 1}  {money(state.NextUpgradeCost)}`
		Kit.SetButtonColor(upgradeButton, if state.Cash >= state.NextUpgradeCost then C.Positive else C.Disabled)
	else
		upgradeButton.Visible = false
	end
	versionLabel.Text = `Junkyard Flip v{state.GameVersion}`
end

local function readyCount(state: Types.ClientState, project: Types.ClientProject, socket: string): number
	local ready = 0
	for _, spare in state.Parts do
		local item = Items.ById[spare.ItemId]
		if not spare.FittedTo and item and item.VehicleId == project.VehicleId and item.Socket == socket then
			ready += 1
		end
	end
	return ready
end

-- "Next goal" card (section 10.2): the most useful next step, tap to go there.
local function renderGoal(state: Types.ClientState)
	if state.Onboarding then
		goalCard.Visible = false -- the onboarding hint guides instead
		return
	end
	local title, text, progress, action = "NEXT GOAL", "", nil :: number?, nil :: (() -> ())?
	for _, project in state.Projects do
		local vehicle = Vehicles.ById[project.VehicleId]
		if project.Price.Complete then
			title, text = "READY TO SELL", `Sell your {vehicle and vehicle.DisplayName or "car"} for {money(project.Price.Total)}`
			action = function()
				garageTab = "Parts"
				openSheet("Garage")
			end
			break
		end
		local fittable = 0
		for _, socket in (if vehicle then vehicle.Sockets else {}) :: { string } do
			if not project.Sockets[socket] and readyCount(state, project, socket) > 0 then
				fittable += 1
			end
		end
		if fittable > 0 and action == nil then
			title, text = "FIT PARTS", `{fittable} part{if fittable == 1 then "" else "s"} ready to fit on Lift {project.Lift}`
			action = function()
				openSheet("Garage")
			end
		end
	end
	if not action and state.StorageCap > 0 and state.StorageUsed >= state.StorageCap then
		title, text = "STORAGE FULL", "Scrap or fit parts to keep scavenging"
		action = function()
			openSheet("Storage")
		end
	end
	if not action and state.NextUpgradeCost then
		title = "NEXT GOAL"
		text = `Garage Lv {state.GarageLevel + 1}: {money(math.min(state.Cash, state.NextUpgradeCost))} / {money(state.NextUpgradeCost)}`
		progress = math.clamp(state.Cash / state.NextUpgradeCost, 0, 1)
		action = function()
			openSheet("Upgrades")
		end
	end
	if not action then
		title, text = "NEXT GOAL", "Search the scrapyard for rare parts"
	end
	goalTitle.Text = `{Theme.Icon.Goal} {title}`
	goalText.Text = text
	goalBar.Visible = progress ~= nil
	if progress then
		TweenService:Create(goalFill, Theme.Motion.Fade, { Size = UDim2.fromScale(progress, 1) }):Play()
	end
	goalAction = action
	goalCard.Visible = true
end

-- ===== Part picker (fit panel with price preview) =====

local function openPickerPanel(title: string)
	(picker.Title :: TextLabel).Text = title
	if not picker.Frame.Visible then
		Juice.Open(picker.Frame)
	end
	selectFirstIn(pickerList)
end

local function optionRow(name: string, part: Types.ClientPart, chips: { { Text: string, Color: Color3 } }): TextButton
	local row = Kit.Button(pickerList, { Name = name, Text = "", Color = C.PanelDeep, Size = UDim2.new(1, 0, 0, 62) })
	Kit.RarityBadge(row, part.Rarity, 36).Position = UDim2.fromOffset(10, 13)
	local title = Kit.Label(partName(part), 17, row, { Heading = true, Color = rarityColor(part), Name = "PartName" })
	title.Position = UDim2.fromOffset(56, 6)
	title.Size = UDim2.new(1, -66, 0, 22)
	title.TextTruncate = Enum.TextTruncate.AtEnd
	local chipRow = Kit.new("Frame", {
		Name = "Chips",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(56, 32),
		Size = UDim2.new(1, -66, 0, 22),
	}, row)
	Kit.List(chipRow, 4, true)
	Kit.Chip(chipRow, `{rarityName(part)} · {percent(part.Condition)}`, C.Header).LayoutOrder = 0
	for index, chip in chips do
		Kit.Chip(chipRow, chip.Text, chip.Color).LayoutOrder = index
	end
	return row
end

local function openPicker(project: Types.ClientProject, socket: string)
	local state = StateController.Get()
	if not state then
		return
	end
	clear(pickerList)
	local fittedUid = project.Sockets[socket]
	if fittedUid then
		local fittedPart = findPart(state, fittedUid)
		if fittedPart and fittedPart.RepairCost then
			Kit.Button(pickerList, {
				Name = "RepairButton",
				Icon = Theme.Icon.Repair,
				Text = `Repair fitted part  {money(fittedPart.RepairCost)}`,
				Color = C.Rust,
				TextSize = 16,
				Order = -2,
			}).Activated:Connect(function()
				call(Remotes.Functions.Repair_Part, { fittedUid }, function()
					SoundController.Play("Repair")
				end)
				closePicker()
			end)
		end
		Kit.Button(pickerList, {
			Name = "RemoveButton",
			Text = "Remove fitted part",
			Color = C.Danger,
			TextSize = 16,
			Order = -1,
		}).Activated:Connect(function()
			call(Remotes.Functions.Vehicle_RemovePart, { project.Lift, socket }, function()
				SoundController.Play("Remove")
			end)
			closePicker()
		end)
	end

	-- Compatible parts in storage, best first, each with the price it would give (section 4.2 step 5)
	local options: { Types.ClientPart } = {}
	for _, part in state.Parts do
		local item = Items.ById[part.ItemId]
		if not part.FittedTo and item and item.VehicleId == project.VehicleId and item.Socket == socket then
			table.insert(options, part)
		end
	end
	table.sort(options, function(a, b)
		return PriceFormula.PartScore(a) > PriceFormula.PartScore(b)
	end)
	if #options == 0 then
		Kit.Label("No spare parts for this socket yet. Search the scrapyard!", 16, pickerList, {
			Wrap = true,
			Height = 48,
			Color = C.TextDim,
		})
	end
	for index, part in options do
		local preview = table.clone(project.Sockets)
		preview[socket] = part.Uid
		local price = PriceFormula.Calculate({ VehicleId = project.VehicleId, Sockets = preview }, function(uid)
			return findPart(state, uid)
		end, project.Price.CrewBoost)
		local delta = price.Total - project.Price.Total
		local chips = {
			{
				Text = `{if delta >= 0 then "+" else "-"}{money(math.abs(delta))}`,
				Color = if delta >= 0 then C.PositiveDeep else C.DangerLip,
			},
		}
		-- Biggest driving stat change, e.g. "+12 Acceleration" (section 4.5)
		local statChanges = VehicleStats.Diff({ VehicleId = project.VehicleId, Sockets = project.Sockets }, function(uid)
			return findPart(state, uid)
		end, socket, part.Uid)
		if statChanges[1] then
			local change = statChanges[1]
			table.insert(chips, {
				Text = `{if change.Delta > 0 then "+" else ""}{change.Delta} {Driving.STAT_LABELS[change.Name]}`,
				Color = C.InfoLip,
			})
		end
		local row = optionRow(`Option_{part.Uid}`, part, chips)
		row.LayoutOrder = index
		row.Activated:Connect(function()
			pendingPunch = `Socket_{project.Lift}_{socket}`
			call(Remotes.Functions.Vehicle_FitPart, { project.Lift, socket, part.Uid }, function()
				SoundController.Play("Fit")
			end)
			closePicker()
		end)
	end
	openPickerPanel(`Lift {project.Lift} · {socket}`)
end

-- Paint booth: one swatch per cash colour (section 5.2 Lv 4)
local function openPaintPicker(project: Types.ClientProject)
	clear(pickerList)
	for index, colour in Tools.PaintColours do
		local current = project.Paint == colour.Id
		local row = Kit.Button(pickerList, {
			Name = `Paint_{colour.Id}`,
			Text = if current then `{colour.Name}  ✓` else colour.Name,
			Color = colour.Color,
			TextSize = 17,
			Order = index,
		})
		row.TextStrokeTransparency = 0.2
		row.Activated:Connect(function()
			call(Remotes.Functions.Upgrade_PaintProject, { project.Lift, colour.Id }, function()
				SoundController.Play("Paint")
			end)
			closePicker()
		end)
	end
	openPickerPanel(`{Theme.Icon.Paint} Paint  {money(Tools.PAINT_JOB_COST)}`)
end

-- ===== Sell breakdown card =====

local sellToken = 0
local function showSellCard(vehicleName: string, price: Types.PriceBreakdown, firstSale: boolean)
	sellToken += 1
	local token = sellToken
	clear(sellCard)
	local record = price.Total > bestSale and bestSale > 0
	bestSale = math.max(bestSale, price.Total)
	Kit.Label(`{Theme.Icon.Sell} SOLD!`, 34, sellCard, {
		Heading = true,
		Align = Enum.TextXAlignment.Center,
		Color = C.Accent,
		Stroke = true,
		Height = 40,
		Order = 1,
	})
	Kit.Label(vehicleName, 18, sellCard, { Bold = true, Align = Enum.TextXAlignment.Center, Color = C.TextDim, Order = 2 })
	local lines = {
		{ "Base price", money(price.Base) },
		{ "Parts", string.format("× %.2f", price.PartScore) },
	}
	if price.SetBonus ~= 1 then
		table.insert(lines, { "Set bonus", string.format("× %.1f", price.SetBonus) })
	end
	if price.Demand ~= 1 then
		table.insert(lines, { "Demand", string.format("× %.2f", price.Demand) })
	end
	if price.CrewBoost ~= 1 then
		table.insert(lines, { "Crew boost", string.format("× %.1f", price.CrewBoost) })
	end
	local paid = (price :: any).Paid
	if typeof(paid) == "number" and paid ~= 1 then
		table.insert(lines, { "Cash Rush", string.format("× %.1f", paid) })
	end
	for index, line in lines do
		local row = Kit.new("Frame", { Name = "Line", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 22), LayoutOrder = 2 + index }, sellCard)
		Kit.Label(line[1], 16, row, { Color = C.TextDim }).Size = UDim2.fromScale(0.6, 1)
		local value = Kit.Label(line[2], 16, row, { Bold = true, Align = Enum.TextXAlignment.Right })
		value.Size = UDim2.fromScale(0.4, 1)
		value.Position = UDim2.fromScale(0.6, 0)
	end
	local total = Kit.Label(money(0), 40, sellCard, {
		Heading = true,
		Align = Enum.TextXAlignment.Center,
		Color = C.Cash,
		Stroke = true,
		Height = 46,
		Order = 20,
		Name = "Total",
	})
	Juice.CountUp(total, 0, price.Total, money, TweenInfo.new(0.9, Enum.EasingStyle.Quart, Enum.EasingDirection.Out))
	if record or firstSale then
		local chip = Kit.Chip(sellCard, if firstSale then "FIRST SALE!" else "NEW RECORD!", C.Accent)
		chip.LayoutOrder = 21
		Juice.Pulse(chip, 0.08)
		Juice.Confetti(root, UDim2.fromScale(0.5, 0.45), if firstSale then 60 else 45)
		SoundController.Play("Celebrate")
		SoundController.Duck(3)
	end
	Kit.Label("Tap to close", 14, sellCard, { Align = Enum.TextXAlignment.Center, Color = C.TextDim, Order = 30 })
	Juice.Open(sellCard)
	task.delay(SELL_CARD_SECONDS, function()
		if token == sellToken and sellCard.Visible then
			Juice.Close(sellCard)
		end
	end)
end

-- ===== Garage sheet =====

local function socketRow(state: Types.ClientState, project: Types.ClientProject, socket: string, order: number)
	local uid = project.Sockets[socket]
	local part = uid and findPart(state, uid)
	local ready = if part then 0 else readyCount(state, project, socket)
	local face = if part then C.PanelDeep elseif ready > 0 then C.PositiveDeep else C.Header
	local row = Kit.Button(buildPanel, {
		Name = `Socket_{project.Lift}_{socket}`,
		Text = "",
		Color = face,
		Size = UDim2.new(1, 0, 0, 54),
		Order = order,
	})
	if part then
		Kit.RarityBadge(row, part.Rarity, 34).Position = UDim2.fromOffset(10, 10)
	else
		local plus = Kit.Label(if ready > 0 then "+" else "·", 26, row, { Heading = true, Align = Enum.TextXAlignment.Center })
		plus.Size = UDim2.fromOffset(34, 34)
		plus.Position = UDim2.fromOffset(10, 10)
	end
	local socketLabel = Kit.Label(string.upper(socket), 14, row, { Bold = true, Color = C.TextDim, Name = "Socket" })
	socketLabel.Position = UDim2.fromOffset(54, 5)
	socketLabel.Size = UDim2.new(1, -64, 0, 18)
	local detail = if part
		then `{partName(part)}  ·  {percent(part.Condition)}`
		elseif ready > 0 then `Fit a part  ({ready} ready)`
		else "Empty: find one in the scrapyard"
	local text = Kit.Label(detail, 16, row, {
		Heading = part ~= nil or ready > 0,
		Color = if part then rarityColor(part) else C.Text,
		Name = "Detail",
	})
	text.Position = UDim2.fromOffset(54, 24)
	text.Size = UDim2.new(1, -64, 0, 22)
	text.TextTruncate = Enum.TextTruncate.AtEnd
	row.Activated:Connect(function()
		openPicker(project, socket)
	end)
	if ready > 0 and not part then
		Juice.Pulse(row, 0.025)
	end
end

local function renderBuildPanel(state: Types.ClientState)
	keepSelection(buildPanel, function()
		clear(buildPanel)
		local order = 0
		for _, project in state.Projects do
			local vehicle = Vehicles.ById[project.VehicleId]
			order += 1
			local header = Kit.new("Frame", {
				Name = `Header_{project.Lift}`,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, 0, 0, 30),
				LayoutOrder = order,
			}, buildPanel)
			local title = Kit.Label(`Lift {project.Lift} · {vehicle and vehicle.DisplayName or project.VehicleId}`, 20, header, {
				Heading = true,
			})
			title.Size = UDim2.new(1, -110, 1, 0)
			local priceChip = Kit.Chip(header, money(project.Price.Total), C.Accent)
			priceChip.AnchorPoint = Vector2.new(1, 0.5)
			priceChip.Position = UDim2.new(1, 0, 0.5, 0)
			priceChip.Size = UDim2.fromOffset(0, 26)

			local sockets: { string } = if vehicle then vehicle.Sockets else {}
			local filled = 0
			for _, socket in sockets do
				if project.Sockets[socket] then
					filled += 1
				end
			end
			order += 1
			local progressRow = Kit.new("Frame", {
				Name = `Progress_{project.Lift}`,
				BackgroundTransparency = 1,
				Size = UDim2.new(1, 0, 0, 20),
				LayoutOrder = order,
			}, buildPanel)
			local bar = Kit.Bar(progressRow, if #sockets > 0 then filled / #sockets else 0, C.Positive, 10)
			bar.Position = UDim2.fromOffset(0, 5)
			bar.Size = UDim2.new(1, -70, 0, 10)
			local count = Kit.Label(`{filled}/{#sockets} parts`, 14, progressRow, { Bold = true, Align = Enum.TextXAlignment.Right })
			count.Size = UDim2.new(0, 66, 1, 0)
			count.Position = UDim2.new(1, -66, 0, 0)

			for _, socket in sockets do
				order += 1
				socketRow(state, project, socket, order)
			end

			local p = project.Price
			order += 1
			local breakdown = Kit.Label(
				string.format(
					"Base %s × parts %.2f%s%s = %s",
					money(p.Base),
					p.PartScore,
					if p.SetBonus ~= 1 then string.format(" × set %.1f", p.SetBonus) else "",
					if p.CrewBoost ~= 1 then string.format(" × crew %.1f", p.CrewBoost) else "",
					money(p.Total)
				),
				14,
				buildPanel,
				{ Color = C.TextDim, Wrap = true, Order = order, Name = `Breakdown_{project.Lift}` }
			)
			breakdown.AutomaticSize = Enum.AutomaticSize.Y

			if state.CanPaint then
				order += 1
				Kit.Button(buildPanel, {
					Name = `PaintButton_{project.Lift}`,
					Icon = Theme.Icon.Paint,
					Text = `Paint  {money(Tools.PAINT_JOB_COST)}`,
					Color = C.Rust,
					Order = order,
					TextSize = 17,
				}).Activated:Connect(function()
					openPaintPicker(project)
				end)
			end
			if p.Complete then
				order += 1
				local sell = Kit.Button(buildPanel, {
					Name = `SellButton_{project.Lift}`,
					Icon = Theme.Icon.Sell,
					Text = `SELL  {money(p.Total)}`,
					Color = C.Positive,
					Size = UDim2.new(1, 0, 0, 56),
					TextSize = 24,
					Order = order,
					Sound = "",
				})
				Juice.Pulse(sell, 0.04)
				local vehicleName = if vehicle then vehicle.DisplayName else "Car"
				sell.Activated:Connect(function()
					local snapshot = table.clone(p)
					local firstSale = state.Onboarding ~= nil
					call(Remotes.Functions.Vehicle_Sell, { project.Lift }, function()
						showSellCard(vehicleName, snapshot, firstSale)
					end)
				end)
			end
			order += 1
			Kit.new("Frame", { Name = "Spacer", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 8), LayoutOrder = order }, buildPanel)
		end
	end)
	if pendingPunch then
		local row = buildPanel:FindFirstChild(pendingPunch)
		pendingPunch = nil
		if row and row:IsA("GuiObject") then
			Juice.Punch(row, 0.08)
		end
	end
end

local function setGarageTab(tab: string)
	garageTab = tab
	buildPanel.Visible = tab == "Parts"
	drivePage.Visible = tab == "Drive"
	for name, button in tabButtons do
		local face = if name == tab then C.Accent else C.Header
		button:SetAttribute("Face", face)
		Kit.SetButtonColor(button, face)
	end
end
UIController.SetGarageTab = setGarageTab

-- ===== Storage sheet =====

local function scrapButton(parent: Instance, part: Types.ClientPart): TextButton
	local button = Kit.Button(parent, {
		Name = `ScrapButton_{part.Uid}`,
		Text = `{Theme.Icon.Scrap} {money(part.ScrapValue or 0)}`,
		Color = C.Header,
		Size = UDim2.fromOffset(92, 40),
		TextSize = 15,
	})
	-- Scrapping can't be undone: the first tap arms, the second (within 2.5 s) scraps.
	local armedUntil = 0
	button.Activated:Connect(function()
		if os.clock() < armedUntil then
			armedUntil = 0
			call(Remotes.Functions.Inventory_ScrapPart, { part.Uid }, function()
				SoundController.Play("Scrap")
			end)
			return
		end
		armedUntil = os.clock() + SCRAP_CONFIRM_SECONDS
		button.Text = "Sure?"
		Kit.SetButtonColor(button, C.Danger)
		task.delay(SCRAP_CONFIRM_SECONDS, function()
			if button.Parent and os.clock() >= armedUntil then
				button.Text = `{Theme.Icon.Scrap} {money(part.ScrapValue or 0)}`
				Kit.SetButtonColor(button, C.Header)
			end
		end)
	end)
	return button
end

local renderStoragePanel: (Types.ClientState) -> ()

local function renderStorageFilters(state: Types.ClientState, sockets: { string })
	clear(storageHeader)
	for index, name in { "All", table.unpack(sockets) } do
		local active = storageFilter == name
		local chip = Kit.Button(storageHeader, {
			Name = `Filter_{name}`,
			Text = name,
			Color = if active then C.Accent else C.Header,
			Size = UDim2.fromOffset(0, 36),
			TextSize = 15,
			Order = index,
		})
		chip.AutomaticSize = Enum.AutomaticSize.X
		Kit.Padding(chip, 12, 12, 0, 4)
		chip.Activated:Connect(function()
			storageFilter = name
			renderStoragePanel(state)
		end)
	end
end

renderStoragePanel = function(state: Types.ClientState)
	keepSelection(storagePanel, function()
		local loose: { Types.ClientPart } = {}
		local socketSet: { [string]: boolean } = {}
		for _, part in state.Parts do
			if not part.FittedTo then
				table.insert(loose, part)
				local item = Items.ById[part.ItemId]
				if item then
					socketSet[item.Socket] = true
				end
			end
		end
		local sockets = {}
		for socket in socketSet do
			table.insert(sockets, socket)
		end
		table.sort(sockets)
		if storageFilter ~= "All" and not socketSet[storageFilter] then
			storageFilter = "All"
		end
		renderStorageFilters(state, sockets)

		clear(storageList)
		local capacity = storagePanel:FindFirstChild("Capacity")
		if capacity then
			local text = capacity:FindFirstChild("CapacityText") :: TextLabel?
			local barInstance = capacity:FindFirstChild("Bar")
			local fill = if barInstance then barInstance:FindFirstChild("Fill") :: Frame? else nil
			local used = state.StorageUsed / math.max(state.StorageCap, 1)
			if text then
				text.Text = `Storage {state.StorageUsed}/{state.StorageCap}`
			end
			if fill then
				fill.Size = UDim2.fromScale(math.clamp(used, 0, 1), 1)
				fill.BackgroundColor3 = if used >= 1 then C.Danger elseif used >= 0.8 then C.Rust else C.Positive
			end
		end

		-- Sorted by value, best first
		table.sort(loose, function(a, b)
			return PriceFormula.PartScore(a) > PriceFormula.PartScore(b)
		end)
		local shown = 0
		for _, part in loose do
			local item = Items.ById[part.ItemId]
			if storageFilter ~= "All" and (not item or item.Socket ~= storageFilter) then
				continue
			end
			shown += 1
			local row = Kit.Row(storageList, `Part_{part.Uid}`, 68, shown)
			Kit.RarityBadge(row, part.Rarity, 36).Position = UDim2.fromOffset(10, 16)
			local name = Kit.Label(partName(part), 16, row, { Heading = true, Color = rarityColor(part) })
			name.Position = UDim2.fromOffset(54, 6)
			name.Size = UDim2.new(1, -160, 0, 22)
			name.TextTruncate = Enum.TextTruncate.AtEnd
			local sub = Kit.Label(`{item and item.Socket or "?"} · {rarityName(part)} · {percent(part.Condition)}`, 14, row, {
				Color = C.TextDim,
			})
			sub.Position = UDim2.fromOffset(54, 28)
			sub.Size = UDim2.new(1, -160, 0, 18)
			local bar = Kit.Bar(row, part.Condition, rarityColor(part), 6)
			bar.Position = UDim2.fromOffset(54, 50)
			bar.Size = UDim2.new(1, -160, 0, 6)
			local buttons = Kit.new("Frame", {
				Name = "Buttons",
				BackgroundTransparency = 1,
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -8, 0.5, 0),
				Size = UDim2.fromOffset(92, 60),
			}, row)
			Kit.List(buttons, 4, false, Enum.HorizontalAlignment.Right)
			if part.RepairCost then
				buttons.Size = UDim2.fromOffset(92, 60)
				local repair = Kit.Button(buttons, {
					Name = `RepairButton_{part.Uid}`,
					Text = `{Theme.Icon.Repair} {money(part.RepairCost)}`,
					Color = C.Rust,
					Size = UDim2.fromOffset(92, 28),
					TextSize = 14,
					Order = 1,
				})
				repair.Activated:Connect(function()
					call(Remotes.Functions.Repair_Part, { part.Uid }, function()
						SoundController.Play("Repair")
					end)
				end)
				local scrap = scrapButton(buttons, part)
				scrap.Size = UDim2.fromOffset(92, 28)
				scrap.LayoutOrder = 2
			else
				local scrap = scrapButton(buttons, part)
				scrap.Position = UDim2.fromOffset(0, 10)
				buttons.Size = UDim2.fromOffset(92, 40)
			end
		end
		if shown == 0 then
			Kit.Label("Empty. Search scrap piles and wrecks for parts.", 16, storageList, {
				Wrap = true,
				Height = 48,
				Color = C.TextDim,
			})
		end
	end)
end

-- ===== Upgrades sheet =====

local OFFER_SECTIONS = {
	{ Kind = "Garage", Title = "Garage levels" },
	{ Kind = "TowTruck", Title = "Tow trucks" },
	{ Kind = "Tool", Title = "Work pieces" },
}

local function buyOffer(offer: Types.ShopOffer)
	local onOk = function()
		SoundController.Play("Upgrade")
		Juice.Confetti(root, UDim2.fromOffset(130, 60), 30)
		Juice.Punch(cashPanel, 0.08)
	end
	if offer.Kind == "Garage" then
		call(Remotes.Functions.Garage_Upgrade, {}, onOk)
	elseif offer.Kind == "TowTruck" then
		for _, truck in Economy.TowTrucks do
			if truck.Id == offer.Id then
				call(Remotes.Functions.Upgrade_BuyTowTruck, { truck.Tier }, onOk)
			end
		end
	elseif offer.Kind == "Tool" then
		call(Remotes.Functions.Upgrade_BuyTool, { offer.Id }, onOk)
	end
end

local function renderUpgradesPanel(state: Types.ClientState)
	keepSelection(upgradesPanel, function()
		clear(upgradesPanel)
		local order = 0
		for _, section in OFFER_SECTIONS do
			order += 1
			Kit.Label(section.Title, 20, upgradesPanel, { Heading = true, Color = C.Accent, Order = order })
			for _, offer in state.Offers do
				if offer.Kind ~= section.Kind then
					continue
				end
				order += 1
				local row = Kit.Row(upgradesPanel, `Row_{offer.Id}`, nil, order)
				Kit.Padding(row, 12, 12, 8, 10)
				local title = Kit.Label(offer.Name, 18, row, { Heading = true, Name = "Name" })
				title.Size = UDim2.new(1, -120, 0, 24)
				local unlocks = Kit.Label(offer.Unlocks, 14, row, { Color = C.TextDim, Wrap = true, Name = "Unlocks" })
				unlocks.Position = UDim2.fromOffset(0, 26)
				unlocks.Size = UDim2.new(1, -120, 0, 18)
				unlocks.AutomaticSize = Enum.AutomaticSize.Y
				if offer.Status == "Owned" then
					local chip = Kit.Chip(row, `{Theme.Icon.Check} Owned`, C.PositiveDeep)
					chip.AnchorPoint = Vector2.new(1, 0)
					chip.Position = UDim2.new(1, 0, 0, 4)
					chip.Size = UDim2.fromOffset(0, 28)
				elseif offer.Status == "Available" then
					local affordable = state.Cash >= offer.Cost
					local buy = Kit.Button(row, {
						Name = `Offer_{offer.Id}`,
						Text = money(offer.Cost),
						Color = if affordable then C.Positive else C.Disabled,
						Size = UDim2.fromOffset(108, 44),
						TextSize = 17,
						Sound = "",
					})
					buy.AnchorPoint = Vector2.new(1, 0)
					buy.Position = UDim2.new(1, 0, 0, 0)
					buy.Activated:Connect(function()
						if affordable then
							SoundController.Play("UiClick")
						end
						buyOffer(offer)
					end)
				else
					local chip = Kit.Chip(row, `{Theme.Icon.Lock} {money(offer.Cost)}`, C.Disabled)
					chip.AnchorPoint = Vector2.new(1, 0)
					chip.Position = UDim2.new(1, 0, 0, 4)
					chip.Size = UDim2.fromOffset(0, 28)
					local reason = Kit.Label(offer.LockedReason or "Locked", 14, row, { Color = C.Rust, Wrap = true, Name = "Locked" })
					reason.Position = UDim2.fromOffset(0, 48)
					reason.AutomaticSize = Enum.AutomaticSize.Y
					reason.Size = UDim2.new(1, -120, 0, 18)
				end
			end
		end
	end)
end

-- ===== Reveal card =====

local revealToken = 0
local function showReveal(part: Types.ClientPart)
	if typeof(part) ~= "table" then
		return
	end
	revealToken += 1
	local token = revealToken
	clear(revealCard)
	local color = rarityColor(part)
	local rarity = Rarities.ById[part.Rarity]
	local stroke = revealCard:FindFirstChildOfClass("UIStroke") :: UIStroke
	stroke.Color = color
	for _, old in stroke:GetChildren() do
		old:Destroy()
	end
	local badge = Kit.RarityBadge(revealCard, part.Rarity, 54)
	badge.Position = UDim2.fromOffset(14, 16)
	local item = Items.ById[part.ItemId]
	local top = Kit.Label(`FOUND · {string.upper(rarityName(part))}`, 15, revealCard, { Bold = true, Color = color })
	top.Position = UDim2.fromOffset(80, 8)
	top.Size = UDim2.new(1, -92, 0, 18)
	local name = Kit.Label(partName(part), 22, revealCard, { Heading = true, Stroke = true })
	name.Position = UDim2.fromOffset(80, 26)
	name.Size = UDim2.new(1, -92, 0, 28)
	name.TextTruncate = Enum.TextTruncate.AtEnd
	local sub = Kit.Label(`{item and item.Socket or ""} part · condition {percent(part.Condition)}`, 14, revealCard, {
		Color = C.TextDim,
	})
	sub.Position = UDim2.fromOffset(80, 56)
	sub.Size = UDim2.new(1, -92, 0, 18)
	local bar = Kit.Bar(revealCard, 0, color, 8)
	bar.Position = UDim2.fromOffset(80, 78)
	bar.Size = UDim2.new(1, -96, 0, 8)
	local fill = bar:FindFirstChild("Fill") :: Frame
	TweenService:Create(fill, TweenInfo.new(0.5, Enum.EasingStyle.Quad), { Size = UDim2.fromScale(part.Condition, 1) }):Play()

	-- Mint and Legendary: a shimmer runs around the outline
	if part.Rarity >= 4 then
		local gradient = Kit.new("UIGradient", {
			Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, color),
				ColorSequenceKeypoint.new(0.5, Color3.new(1, 1, 1)),
				ColorSequenceKeypoint.new(1, color),
			}),
		}, stroke)
		TweenService:Create(gradient, TweenInfo.new(1.2, Enum.EasingStyle.Linear, Enum.EasingDirection.In, -1), {
			Rotation = 360,
		}):Play()
	end

	-- Slides up, stays, tap to dismiss; never blocks movement (section 10.3)
	revealCard.Visible = true
	revealCard.Position = UDim2.new(0.5, 0, 1, 140)
	TweenService:Create(revealCard, TweenInfo.new(0.3, Enum.EasingStyle.Back, Enum.EasingDirection.Out), {
		Position = UDim2.new(0.5, 0, 1, -18),
	}):Play()
	local stay = REVEAL_SECONDS + (if rarity then rarity.RevealSeconds else 0)
	task.delay(stay, function()
		if token == revealToken and revealCard.Visible then
			local out = TweenService:Create(revealCard, TweenInfo.new(0.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In), {
				Position = UDim2.new(0.5, 0, 1, 140),
			})
			out.Completed:Once(function()
				if token == revealToken then
					revealCard.Visible = false
				end
			end)
			out:Play()
		end
	end)
end

local function onCashEarned(amount: number, source: string)
	if typeof(amount) ~= "number" or amount <= 0 then
		return
	end
	Juice.Float(cashPanel, `+{money(amount)}`, UDim2.new(1, 10, 0, 28), C.Cash, 28)
	Juice.Punch(cashPanel, 0.06)
	if typeof(source) == "string" and string.sub(source, 1, 12) == "VehicleSale_" then
		Juice.Confetti(root, UDim2.fromOffset(120, 40), 18)
	end
end

-- ===== Settings sheet =====

local function volumeRow(parent: Instance, label: string, group: string, order: number)
	local row = Kit.Row(parent, `Volume_{group}`, 56, order)
	local name = Kit.Label(label, 17, row, { Heading = true })
	name.Position = UDim2.fromOffset(12, 0)
	name.Size = UDim2.new(0.4, 0, 1, 0)
	local barBack = Kit.Bar(row, SoundController.GetVolume(group), C.Accent, 12)
	barBack.AnchorPoint = Vector2.new(0, 0.5)
	barBack.Position = UDim2.new(0.4, 46, 0.5, 0)
	barBack.Size = UDim2.new(0.6, -104, 0, 12)
	local fill = barBack:FindFirstChild("Fill") :: Frame
	local function set(delta: number)
		local volume = math.clamp(math.floor((SoundController.GetVolume(group) + delta) * 10 + 0.5) / 10, 0, 1)
		SoundController.SetVolume(group, volume)
		fill.Size = UDim2.fromScale(volume, 1)
	end
	local minus = Kit.Button(row, { Name = "Down", Text = "−", Color = C.Header, Size = UDim2.fromOffset(40, 40), TextSize = 22 })
	minus.AnchorPoint = Vector2.new(0, 0.5)
	minus.Position = UDim2.new(0.4, 0, 0.5, 0)
	minus.Activated:Connect(function()
		set(-0.1)
	end)
	local plus = Kit.Button(row, { Name = "Up", Text = "+", Color = C.Header, Size = UDim2.fromOffset(40, 40), TextSize = 22 })
	plus.AnchorPoint = Vector2.new(1, 0.5)
	plus.Position = UDim2.new(1, -8, 0.5, 0)
	plus.Activated:Connect(function()
		set(0.1)
	end)
end

local function buildSettings(sheet: Sheet)
	local list = Kit.ScrollList(sheet.Panel.Body, "SettingsList")
	volumeRow(list, "Music", "Music", 1)
	volumeRow(list, "Sounds", "Sfx", 2)
	volumeRow(list, "Ambience", "Ambience", 3)
	local reduce = false
	local toggle = Kit.Button(list, {
		Name = "ReduceEffects",
		Text = "Reduce effects: Off",
		Color = C.Header,
		Order = 4,
		TextSize = 17,
	})
	toggle.Activated:Connect(function()
		reduce = not reduce
		Juice.SetReduced(reduce)
		toggle.Text = `Reduce effects: {if reduce then "On" else "Off"}`
		toggle:SetAttribute("Face", if reduce then C.Positive else C.Header)
		Kit.SetButtonColor(toggle, if reduce then C.Positive else C.Header)
	end)
	Kit.Label("Lowers particles and camera shake. Low graphics quality does this automatically.", 14, list, {
		Color = C.TextDim,
		Wrap = true,
		Height = 40,
		Order = 5,
	})
	versionLabel = Kit.Label("", 14, list, { Color = C.TextDim, Order = 10, Name = "VersionLabel" })
end

-- ===== Invite (Crew) =====

local function openInvite()
	local ok, CrewController = pcall(function()
		return require(script.Parent:FindFirstChild("CrewController") :: ModuleScript) :: any
	end)
	if ok and CrewController and CrewController.OpenInvite then
		CrewController.OpenInvite()
		return
	end
	-- Same steps as the Crew badge: analytics ping, then Roblox's invite prompt
	task.spawn(function()
		local canOk, canInvite = pcall(function()
			return SocialService:CanSendGameInviteAsync(player)
		end)
		if canOk and canInvite then
			Remotes.GetFunction(Remotes.Functions.Crew_InviteOpened):InvokeServer()
			pcall(function()
				SocialService:PromptGameInvite(player)
			end)
		end
	end)
end

-- ===== Adopting other controllers' elements =====

local function find(path: { string }, timeout: number?): Instance?
	local current: Instance? = player:WaitForChild("PlayerGui")
	for _, name in path do
		if not current then
			return nil
		end
		current = current:WaitForChild(name, timeout or 15)
	end
	return current
end

local function adopt(path: { string }, onFound: (any) -> ())
	task.spawn(function()
		local found = find(path)
		if found then
			onFound(found)
		end
	end)
end

local function adoptForeign()
	-- Crew badge: next to the cash panel
	adopt({ "CrewHUD", "CrewBadge" }, function(badge: TextButton)
		badge.LayoutOrder = 2
		badge.Size = UDim2.fromOffset(200, 76)
		badge.Parent = topRow
	end)
	-- Invite button: becomes a rail button (keeps its own click handler)
	adopt({ "CrewHUD", "InviteButton" }, function(invite: TextButton)
		invite.Visible = false
	end)
	-- Golden Pile ticket: right column, above the next goal
	adopt({ "CrewHUD", "GoldenPileButton" }, function(golden: TextButton)
		golden.LayoutOrder = 0
		golden.Size = UDim2.new(1, 0, 0, 52)
		golden.Parent = rightColumn
	end)
	-- Top centre stack: banners and status cards never overlap
	adopt({ "CrewHUD", "HeavyHaulCard" }, function(card: TextLabel)
		card.LayoutOrder = 2
		card.Parent = topCenter
	end)
	adopt({ "ShopGui", "CashRushBanner" }, function(banner: GuiObject)
		banner.LayoutOrder = 3
		banner.Parent = topCenter
	end)
	adopt({ "DriveHUD", "DragPanel" }, function(panel: Frame)
		panel.LayoutOrder = 4
		panel.Parent = topCenter
	end)
	-- Drive tab of the Garage sheet: the vehicle cards with stats and Drive buttons
	adopt({ "DriveHUD", "VehicleCards" }, function(cards: ScrollingFrame)
		cards.Position = UDim2.new()
		cards.Size = UDim2.fromScale(1, 1)
		cards.ScrollBarImageColor3 = C.Accent
		if not cards:FindFirstChildOfClass("UIPadding") then
			Kit.Padding(cards, 10, 14, 10, 10)
		end
		cards.Parent = drivePage
	end)
	-- Driving HUD: speed bottom centre (clear of the thumbstick and jump), actions on the right
	adopt({ "DriveHUD", "Speedo" }, function(speedo: Frame)
		speedo.AnchorPoint = Vector2.new(0.5, 1)
		speedo.Position = UDim2.new(0.5, 0, 1, -12)
		speedo.Size = UDim2.fromOffset(230, 0)
		type ActionInfo = { Name: string, Text: string, Key: string?, Order: number }
		local actions: { ActionInfo } = {
			{ Name = "FlipButton", Text = Theme.Icon.Flip .. " Flip", Key = "R", Order = 1 },
			{ Name = "HitchButton", Text = Theme.Icon.Hitch .. " Hitch", Key = "H", Order = 2 },
			{ Name = "ReturnButton", Text = Theme.Icon.Park .. " Put away", Key = nil, Order = 3 },
		}
		for _, info in actions do
			local button = speedo:WaitForChild(info.Name, 5) :: TextButton?
			if button then
				button.Text = info.Text
				button.LayoutOrder = info.Order
				button.Size = UDim2.new(1, 0, 0, 52)
				button:SetAttribute("HintKey", info.Key)
				button.Parent = driveActions
			end
		end
		local function sync()
			driveActions.Visible = speedo.Visible
			rail.Visible = not speedo.Visible
		end
		speedo:GetPropertyChangedSignal("Visible"):Connect(sync)
		sync()
		refreshHints()
	end)
	adopt({ "DriveHUD", "DriveToast" }, function(toast: TextLabel)
		toast:GetPropertyChangedSignal("Visible"):Connect(function()
			if toast.Visible then
				toast.Visible = false
				showToast(toast.Text, true)
			end
		end)
	end)
	-- Build: the rail button replaces BuildGui's own button
	adopt({ "BuildGui", "BuildButton" }, function(button: TextButton)
		button.Visible = false
	end)
	-- Minimap: top right on touch screens (bottom right is the jump button)
	adopt({ "MapHUD", "Minimap" }, function(minimap: GuiObject)
		local function place()
			if Platform.IsTouch() then
				minimap.AnchorPoint = Vector2.new(1, 0)
				minimap.Position = UDim2.new(1, -10, 0, 8)
			else
				minimap.AnchorPoint = Vector2.new(1, 1)
				minimap.Position = UDim2.new(1, -10, 1, -10)
			end
		end
		place()
		Platform.OnChanged(place)
	end)
end

-- ===== Build =====

local function buildGui()
	local playerGui = player:WaitForChild("PlayerGui")
	gui = Kit.new("ScreenGui", {
		Name = "HUD",
		ResetOnSpawn = false,
		IgnoreGuiInset = false,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 1,
	}, playerGui)
	root = Kit.new("Frame", { Name = "Root", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, gui)
	root:SetAttribute("SkinDone", true)
	-- UIScale grows the canvas inversely so scaled content still fills the screen
	rootScale = Kit.new("UIScale", { Name = "PlatformScale" }, root)
	rootScale:GetPropertyChangedSignal("Scale"):Connect(function()
		root.Size = UDim2.fromScale(1 / rootScale.Scale, 1 / rootScale.Scale)
	end)

	-- Top row: cash panel + crew badge (section 10.2: top left, under the top bar)
	topRow = Kit.new("Frame", {
		Name = "TopRow",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(10, 8),
		Size = UDim2.fromOffset(0, 76),
		AutomaticSize = Enum.AutomaticSize.XY,
	}, root)
	Kit.List(topRow, 8, true)
	local panel = Kit.Panel(topRow, { Name = "CashPanel", Size = UDim2.fromOffset(236, 76) })
	cashPanel = panel.Frame
	cashPanel.LayoutOrder = 1
	local face = panel.Body
	cashLabel = Kit.Label("$0", 32, face, { Heading = true, Name = "CashLabel", Color = C.Cash, Stroke = true, Height = 38 })
	cashLabel.Position = UDim2.fromOffset(12, 4)
	cashLabel.Size = UDim2.new(1, -24, 0, 38)
	levelChip = Kit.Chip(face, "Lv 1", C.Accent)
	levelChip.Name = "LevelChip"
	levelChip.AnchorPoint = Vector2.new(1, 0)
	levelChip.Position = UDim2.new(1, -10, 0, 10)
	storageText = Kit.Label("", 14, face, { Bold = true, Name = "StorageLabel", Color = C.TextDim })
	storageText.Position = UDim2.fromOffset(12, 44)
	storageText.Size = UDim2.fromOffset(80, 22)
	local storageBar, fill = Kit.Bar(face, 0, C.Positive, 8)
	storageBar.Position = UDim2.fromOffset(90, 51)
	storageBar.Size = UDim2.new(1, -102, 0, 8)
	storageFill = fill
	upgradeButton = Kit.Button(root, {
		Name = "UpgradeButton",
		Text = "",
		Color = C.Disabled,
		Size = UDim2.fromOffset(236, 40),
		TextSize = 16,
		Sound = "",
	})
	upgradeButton.Visible = false
	upgradeButton.Activated:Connect(function()
		call(Remotes.Functions.Garage_Upgrade, {}, function()
			SoundController.Play("Upgrade")
			Juice.Confetti(root, UDim2.fromOffset(130, 60), 30)
		end)
	end)
	-- Upgrade button tucks under the cash panel, inside the top row's first column
	local cashColumn = Kit.new("Frame", {
		Name = "CashColumn",
		BackgroundTransparency = 1,
		AutomaticSize = Enum.AutomaticSize.XY,
		Size = UDim2.new(),
		LayoutOrder = 1,
	}, topRow)
	Kit.List(cashColumn, 6)
	cashPanel.Parent = cashColumn
	upgradeButton.LayoutOrder = 2
	upgradeButton.Parent = cashColumn

	-- Left rail (section 10.2: left edge, vertical)
	rail = Kit.new("Frame", {
		Name = "Rail",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(10, 140),
		Size = UDim2.fromOffset(0, 0),
		AutomaticSize = Enum.AutomaticSize.XY,
	}, root)
	railGrid = Kit.new("UIGridLayout", {
		CellPadding = UDim2.fromOffset(8, 8),
		CellSize = UDim2.fromOffset(Theme.Size.RailCell, Theme.Size.RailCell),
		FillDirection = Enum.FillDirection.Vertical,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, rail)

	-- Right column: golden pile ticket, next goal, driving actions
	rightColumn = Kit.new("Frame", {
		Name = "RightColumn",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.45, 0),
		Size = UDim2.fromOffset(230, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
	}, root)
	Kit.List(rightColumn, 8)
	goalCard = Kit.Button(rightColumn, { Name = "NextGoal", Text = "", Color = C.Panel, Size = UDim2.new(1, 0, 0, 0), Order = 5 })
	goalCard.AutomaticSize = Enum.AutomaticSize.Y
	goalCard.Visible = false
	Kit.Padding(goalCard, 12, 12, 8, 12)
	Kit.List(goalCard, 4)
	goalTitle = Kit.Label("", 14, goalCard, { Bold = true, Color = C.Accent, Order = 1, Height = 18 })
	goalText = Kit.Label("", 16, goalCard, { Heading = true, Wrap = true, Order = 2 })
	goalText.AutomaticSize = Enum.AutomaticSize.Y
	local goalBarFrame, goalBarFill = Kit.Bar(goalCard, 0, C.Accent, 8)
	goalBarFrame.LayoutOrder = 3
	goalBar = goalBarFrame
	goalFill = goalBarFill
	goalCard.Activated:Connect(function()
		if goalAction then
			goalAction()
		end
	end)
	driveActions = Kit.new("Frame", {
		Name = "DriveActions",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 10,
		Visible = false,
	}, rightColumn)
	Kit.List(driveActions, 8)

	-- Top centre: toasts, then banners and status cards
	topCenter = Kit.new("Frame", {
		Name = "TopCenter",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 8),
		Size = UDim2.fromOffset(440, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		ZIndex = 20,
	}, root)
	Kit.List(topCenter, 8, false, Enum.HorizontalAlignment.Center)
	toastStack = Kit.new("Frame", {
		Name = "Toast",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(360, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 1,
	}, topCenter)
	Kit.List(toastStack, 6, false, Enum.HorizontalAlignment.Center)

	-- Sheets
	local garage = makeSheet("Garage", "Garage", Theme.Icon.Garage)
	local tabs = Kit.new("Frame", {
		Name = "Tabs",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(10, 8),
		Size = UDim2.new(1, -20, 0, 44),
	}, garage.Panel.Body)
	Kit.List(tabs, 8, true)
	for index, tab in { { "Parts", Theme.Icon.Repair }, { "Drive", Theme.Icon.Drive } } do
		local button = Kit.Button(tabs, {
			Name = `Tab{tab[1]}`,
			Icon = tab[2],
			Text = tab[1],
			Color = C.Header,
			Size = UDim2.new(0.5, -4, 1, 0),
			TextSize = 17,
			Order = index,
		})
		tabButtons[tab[1]] = button
		button.Activated:Connect(function()
			setGarageTab(tab[1])
			selectFirstIn(if tab[1] == "Parts" then buildPanel else drivePage)
		end)
	end
	local pages = Kit.new("Frame", {
		Name = "Pages",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, 58),
		Size = UDim2.new(1, 0, 1, -58),
	}, garage.Panel.Body)
	buildPanel = Kit.ScrollList(pages, "BuildPanel")
	drivePage = Kit.new("Frame", { Name = "DrivePage", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, pages)
	setGarageTab("Parts")

	local storage = makeSheet("Storage", "Storage", Theme.Icon.Storage)
	storagePanel = Kit.ScrollList(storage.Panel.Body, "StoragePanel")
	local capacity = Kit.new("Frame", { Name = "Capacity", BackgroundTransparency = 1, Size = UDim2.new(1, 0, 0, 40), LayoutOrder = 1 }, storagePanel)
	Kit.Label("", 16, capacity, { Heading = true, Name = "CapacityText", Height = 22 })
	local capBar = Kit.Bar(capacity, 0, C.Positive, 10)
	capBar.Position = UDim2.fromOffset(0, 26)
	storageHeader = Kit.new("Frame", {
		Name = "Filters",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 40),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 2,
	}, storagePanel)
	Kit.List(storageHeader, 6, true).Wraps = true
	storageList = Kit.new("Frame", {
		Name = "Parts",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		LayoutOrder = 3,
	}, storagePanel)
	Kit.List(storageList, 6)

	local upgrades = makeSheet("Upgrades", "Upgrades", Theme.Icon.Upgrades)
	upgradesPanel = Kit.ScrollList(upgrades.Panel.Body, "UpgradesPanel")

	local settings = makeSheet("Settings", "Settings", Theme.Icon.Settings)
	buildSettings(settings)

	-- Part picker: opens beside the Garage sheet
	picker = Kit.Panel(root, {
		Name = "PartPicker",
		Title = "",
		Accent = C.Header,
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -(Theme.Size.SheetWidth + 22), 0, 8),
		Size = UDim2.new(0, 340, 0.7, 0),
	})
	picker.Frame.Visible = false
	picker.Frame.ZIndex = 6
	if picker.CloseButton then
		picker.CloseButton.Activated:Connect(closePicker)
	end
	pickerList = Kit.ScrollList(picker.Body, "OptionList")

	-- Reveal card: bottom centre, tap to dismiss (section 10.3)
	revealCard = Kit.new("TextButton", {
		Name = "RevealCard",
		Text = "",
		AutoButtonColor = false,
		Selectable = false,
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, 140),
		Size = UDim2.fromOffset(380, 96),
		BackgroundColor3 = C.Panel,
		BackgroundTransparency = 0.04,
		Visible = false,
		ZIndex = 10,
	})
	revealCard:SetAttribute("SkinDone", true)
	Kit.Corner(revealCard)
	Kit.Stroke(revealCard, C.Accent, 3.5)
	revealCard.Parent = root
	revealCard.Activated:Connect(function()
		revealToken += 1
		revealCard.Visible = false
	end)

	-- Sell breakdown: centre, tap to close
	sellCard = Kit.new("TextButton", {
		Name = "SellCard",
		Text = "",
		AutoButtonColor = false,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.45),
		Size = UDim2.fromOffset(320, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = C.Panel,
		BackgroundTransparency = 0.02,
		Visible = false,
		ZIndex = 30,
	})
	sellCard:SetAttribute("SkinDone", true)
	Kit.Corner(sellCard, 18)
	Kit.Stroke(sellCard, C.Accent, 4)
	Kit.Padding(sellCard, 18, 18, 14, 14)
	Kit.List(sellCard, 4, false, Enum.HorizontalAlignment.Center)
	sellCard.Parent = root
	sellCard.Activated:Connect(function()
		sellToken += 1
		Juice.Close(sellCard)
	end)
end

local function render(state: Types.ClientState)
	renderCash(state)
	renderGoal(state)
	renderBuildPanel(state)
	renderStoragePanel(state)
	renderUpgradesPanel(state)
end

local function bindInputs()
	-- Keyboard shortcuts (B for Build and M for Map are handled by their controllers)
	UserInputService.InputBegan:Connect(function(input, processed)
		if processed or UserInputService:GetFocusedTextBox() or not gui.Enabled then
			return -- gui is disabled in build mode, where G is the fine grid
		end
		local key = input.KeyCode
		if key == Enum.KeyCode.G then
			toggleSheet("Garage")
		elseif key == Enum.KeyCode.I then
			toggleSheet("Storage")
		elseif key == Enum.KeyCode.U then
			toggleSheet("Upgrades")
		end
	end)
	-- Gamepad: D-pad left jumps into the rail; B closes sheets (bound while one is open)
	GuiService.AutoSelectGuiEnabled = false
	ContextActionService:BindAction(FOCUS_ACTION, function(_, inputState)
		if inputState ~= Enum.UserInputState.Begin then
			return Enum.ContextActionResult.Pass
		end
		if GuiService.SelectedObject then
			return Enum.ContextActionResult.Pass -- already navigating: let the D-pad move
		end
		local first: RailEntry? = nil
		for _, entry in railEntries do
			if entry.Button.Visible and (not first or entry.Button.LayoutOrder < first.Button.LayoutOrder) then
				first = entry
			end
		end
		if first and rail.Visible then
			GuiService.SelectedObject = first.Button
			return Enum.ContextActionResult.Sink
		end
		return Enum.ContextActionResult.Pass
	end, false, Enum.KeyCode.DPadLeft)
	-- B with nothing open leaves UI navigation, and closes the full map
	UserInputService.InputBegan:Connect(function(input)
		if input.KeyCode ~= Enum.KeyCode.ButtonB or openSheetId then
			return
		end
		local mapHud = gui.Parent and gui.Parent:FindFirstChild("MapHUD")
		local fullMap = mapHud and mapHud:FindFirstChild("FullMap") :: GuiObject?
		local shopGui = gui.Parent and gui.Parent:FindFirstChild("ShopGui")
		local shopPanel = shopGui and shopGui:FindFirstChild("ShopPanel") :: GuiObject?
		if shopPanel and shopPanel.Visible then
			local ok, ShopController = pcall(function()
				return require(script.Parent:FindFirstChild("ShopController") :: ModuleScript) :: any
			end)
			if ok and ShopController and ShopController.Close then
				ShopController.Close()
			else
				shopPanel.Visible = false
			end
		elseif fullMap and fullMap.Visible then
			fullMap.Visible = false
		elseif GuiService.SelectedObject and GuiService.SelectedObject:IsDescendantOf(gui) then
			GuiService.SelectedObject = nil
		end
	end)
end

function UIController.Init()
	Platform.Start()
	Skin.Start()
	buildGui()

	UIController.AddRailButton("Garage", "Garage", Theme.Icon.Garage, 10, function()
		toggleSheet("Garage")
	end, nil, Enum.KeyCode.G)
	UIController.AddRailButton("Storage", "Storage", Theme.Icon.Storage, 20, function()
		toggleSheet("Storage")
	end, nil, Enum.KeyCode.I)
	UIController.AddRailButton("Upgrades", "Upgrades", Theme.Icon.Upgrades, 30, function()
		toggleSheet("Upgrades")
	end, nil, Enum.KeyCode.U)
	UIController.AddRailButton("Build", "Build", Theme.Icon.Build, 40, function()
		closeSheet()
		local ok, BuildController = pcall(function()
			return require(script.Parent:FindFirstChild("BuildController") :: ModuleScript) :: any
		end)
		if ok and BuildController and BuildController.Enter then
			BuildController.Enter()
		end
	end, C.Rust, Enum.KeyCode.B)
	UIController.AddRailButton("Invite", "Invite", Theme.Icon.Invite, 60, openInvite, C.Positive)
	UIController.AddRailButton("Settings", "Settings", Theme.Icon.Settings, 90, function()
		toggleSheet("Settings")
	end)
	for id, sheet in sheets do
		local entry = railEntries[id]
		sheet.Button = if entry then entry.Button else nil
	end
end

function UIController.Start()
	StateController.OnChanged(render)
	Remotes.GetEvent(Remotes.Events.Scavenge_PartRevealed).OnClientEvent:Connect(showReveal)
	Remotes.GetEvent(Remotes.Events.UI_Toast).OnClientEvent:Connect(function(message)
		showToast(message)
	end)
	Remotes.GetEvent(Remotes.Events.Economy_CashEarned).OnClientEvent:Connect(onCashEarned)
	adoptForeign()
	bindInputs()

	layout()
	local camera = Workspace.CurrentCamera
	if camera then
		camera:GetPropertyChangedSignal("ViewportSize"):Connect(layout)
	end
	topRow:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout)
	Platform.OnChanged(function()
		layout()
	end)
end

-- For onboarding: the on-screen element a hint should point at, if it's showing.
function UIController.GetTarget(kind: string): GuiObject?
	local state = StateController.Get()
	if kind == "GarageButton" then
		return UIController.GetRailButton("Garage")
	elseif kind == "Socket" and state then
		for _, project in state.Projects do
			local vehicle = Vehicles.ById[project.VehicleId]
			for _, socket in (if vehicle then vehicle.Sockets else {}) :: { string } do
				if not project.Sockets[socket] and readyCount(state, project, socket) > 0 then
					return buildPanel:FindFirstChild(`Socket_{project.Lift}_{socket}`) :: GuiObject?
				end
			end
		end
	elseif kind == "PickerOption" then
		for _, child in pickerList:GetChildren() do
			if child:IsA("GuiButton") and string.sub(child.Name, 1, 7) == "Option_" then
				return child
			end
		end
	elseif kind == "Sell" then
		for _, child in buildPanel:GetChildren() do
			if child:IsA("GuiButton") and string.sub(child.Name, 1, 11) == "SellButton_" then
				return child
			end
		end
	elseif kind == "DriveTab" then
		return tabButtons.Drive
	elseif kind == "TowTruck" then
		return drivePage:FindFirstChild("TowTruckButton", true) :: GuiObject?
	end
	return nil
end

function UIController.IsPickerOpen(): boolean
	return picker.Frame.Visible
end

function UIController.GetGarageTab(): string
	return garageTab
end

function UIController.Root(): Frame
	return root
end

return UIController
