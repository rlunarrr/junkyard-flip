--!strict
--[[
  UIController
  Purpose:  Graybox HUD: cash, storage, garage upgrade, the Upgrades panel (garage levels, tow
            trucks, tools), the build panel (sockets, fit panel with price preview, repair, paint,
            Sell), part reveal cards and toasts. Plain and functional on purpose;
            the styled UI kit comes after the prototype passes (section 10).
  Doc:      Development guideline, section 4.2 (Building vehicles), 4.3 (Repair), 4.4 (Selling),
            5.2 (Garage levels), 5.4 (Tow trucks), 10.2 (HUD layout)
  Uses:     StateController, Remotes, PriceFormula, Config/Items, Config/Rarities, Config/Vehicles,
            Config/Economy, Config/Tools, Config/Driving, VehicleStats
  Used by:  Client bootstrap
  UI:       PlayerGui/HUD/{CashPanel, GarageButton, StorageButton, UpgradesButton, BuildPanel,
            StoragePanel, UpgradesPanel,
            PartPicker, RevealCard, Toast, CashEarnedFloat}
]]

local Debris = game:GetService("Debris")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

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

local PANEL_COLOR = Color3.fromRGB(25, 30, 50)
local GREEN = Color3.fromRGB(60, 170, 80)
local BLUE = Color3.fromRGB(60, 110, 200)
local RED = Color3.fromRGB(190, 60, 60)
local GREY = Color3.fromRGB(90, 90, 90)
local ORANGE = Color3.fromRGB(210, 130, 40)
local FIT_READY = Color3.fromRGB(40, 120, 60)
local CASH_COUNT_SECONDS = 0.6
local FLOAT_SECONDS = 1.2
local REVEAL_SECONDS = 2
local TOAST_SECONDS = 2

local UIController = {}

local gui: ScreenGui
local cashLabel: TextLabel
local storageLabel: TextLabel
local upgradeButton: TextButton
local versionLabel: TextLabel
local buildPanel: ScrollingFrame
local storagePanel: ScrollingFrame
local upgradesPanel: ScrollingFrame
local cashValue: NumberValue
local picker: Frame
local pickerList: ScrollingFrame
local pickerTitle: TextLabel
local revealCard: TextLabel
local toastLabel: TextLabel

local function create(className: string, props: { [string]: any }, parent: Instance?): any
	local instance = Instance.new(className)
	for key, value in props do
		(instance :: any)[key] = value
	end
	if
		className == "Frame"
		or className == "TextButton"
		or className == "TextLabel"
		or className == "ScrollingFrame"
	then
		create("UICorner", { CornerRadius = UDim.new(0, 12) }, instance)
	end
	instance.Parent = parent
	return instance
end

local function textProps(text: string, size: number): { [string]: any }
	return {
		Text = text,
		TextSize = size,
		Font = Enum.Font.FredokaOne,
		TextColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
	}
end

local function button(name: string, text: string, color: Color3, parent: Instance): TextButton
	local props = textProps(text, 16)
	props.Name = name
	props.BackgroundTransparency = 0
	props.BackgroundColor3 = color
	props.TextXAlignment = Enum.TextXAlignment.Center
	props.Size = UDim2.new(1, 0, 0, 44) -- 44 px touch target (section 10.1)
	props.AutoButtonColor = true
	return create("TextButton", props, parent)
end

local function partText(part: Types.PartInstance): string
	local item = Items.ById[part.ItemId]
	local rarity = Rarities.ById[part.Rarity]
	return string.format(
		"%s %s %s %s  %d%%",
		rarity and rarity.Badge or "?",
		rarity and rarity.Name or "?",
		item and item.Brand or "?",
		item and item.DisplayName or part.ItemId,
		math.floor(part.Condition * 100 + 0.5)
	)
end

local function rarityColor(part: Types.PartInstance): Color3
	local rarity = Rarities.ById[part.Rarity]
	return if rarity then rarity.Color else GREY
end

local toastToken = 0
local function showToast(message: string)
	toastToken += 1
	local token = toastToken
	toastLabel.Text = message
	toastLabel.Visible = true
	task.delay(TOAST_SECONDS, function()
		if token == toastToken then
			toastLabel.Visible = false
		end
	end)
end

local function request(remoteName: string, ...: any)
	local args = table.pack(...)
	task.spawn(function()
		local ok, message = Remotes.GetFunction(remoteName):InvokeServer(table.unpack(args, 1, args.n))
		if message then
			showToast(message)
		elseif not ok then
			showToast("Couldn't do that")
		end
	end)
end

local function findPart(state: Types.ClientState, uid: string): Types.ClientPart?
	for _, part in state.Parts do
		if part.Uid == uid then
			return part
		end
	end
	return nil
end

local function closePicker()
	picker.Visible = false
end

local function openPicker(project: Types.ClientProject, socket: string)
	local state = StateController.Get()
	if not state then
		return
	end
	for _, child in pickerList:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	pickerTitle.Text = `Lift {project.Lift} · {socket}`

	local fittedUid = project.Sockets[socket]
	if fittedUid then
		local fittedPart = findPart(state, fittedUid)
		if fittedPart and fittedPart.RepairCost then
			button("RepairButton", `Repair fitted part  ${fittedPart.RepairCost}`, ORANGE, pickerList).Activated:Connect(
				function()
					request(Remotes.Functions.Repair_Part, fittedUid)
					closePicker()
				end
			)
		end
		button("RemoveButton", "Remove fitted part", RED, pickerList).Activated:Connect(function()
			request(Remotes.Functions.Vehicle_RemovePart, project.Lift, socket)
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
		create("TextLabel", textProps("No spare parts for this socket. Go search the scrapyard!", 14), pickerList).Size =
			UDim2.new(1, 0, 0, 44)
	end
	for _, part in options do
		local preview = table.clone(project.Sockets)
		preview[socket] = part.Uid
		local price = PriceFormula.Calculate({ VehicleId = project.VehicleId, Sockets = preview }, function(uid)
			return findPart(state, uid)
		end, project.Price.CrewBoost)
		local delta = price.Total - project.Price.Total
		-- Biggest driving stat change, e.g. "+12 Acceleration" (section 4.5)
		local statText = ""
		local statChanges = VehicleStats.Diff({ VehicleId = project.VehicleId, Sockets = project.Sockets }, function(uid)
			return findPart(state, uid)
		end, socket, part.Uid)
		if statChanges[1] then
			local change = statChanges[1]
			statText = `  {if change.Delta > 0 then "+" else ""}{change.Delta} {Driving.STAT_LABELS[change.Name]}`
		end
		local row = button(
			`Option_{part.Uid}`,
			`{partText(part)}   ({if delta >= 0 then "+" else ""}${delta}){statText}`,
			PANEL_COLOR,
			pickerList
		)
		row.TextColor3 = rarityColor(part)
		row.TextSize = 14
		row.Activated:Connect(function()
			request(Remotes.Functions.Vehicle_FitPart, project.Lift, socket, part.Uid)
			closePicker()
		end)
	end
	picker.Visible = true
end

local function clearPicker()
	for _, child in pickerList:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

-- Paint booth: one button per cash colour (section 5.2 Lv 4)
local function openPaintPicker(project: Types.ClientProject)
	clearPicker()
	pickerTitle.Text = `Lift {project.Lift} · Paint  ${Tools.PAINT_JOB_COST}`
	for _, colour in Tools.PaintColours do
		local current = project.Paint == colour.Id
		local row = button(
			`Paint_{colour.Id}`,
			if current then `{colour.Name} (current)` else colour.Name,
			colour.Color,
			pickerList
		)
		row.TextStrokeTransparency = 0.2
		row.Activated:Connect(function()
			request(Remotes.Functions.Upgrade_PaintProject, project.Lift, colour.Id)
			closePicker()
		end)
	end
	picker.Visible = true
end

local function renderBuildPanel(state: Types.ClientState)
	for _, child in buildPanel:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	for _, project in state.Projects do
		local vehicle = Vehicles.ById[project.VehicleId]
		local header = create("TextLabel", textProps(`Lift {project.Lift} · {vehicle.DisplayName}`, 20), buildPanel)
		header.Size = UDim2.new(1, 0, 0, 28)

		for _, socket in vehicle.Sockets do
			local uid = project.Sockets[socket]
			local part = uid and findPart(state, uid)
			local ready = 0
			if not part then
				for _, spare in state.Parts do
					local item = Items.ById[spare.ItemId]
					if
						not spare.FittedTo
						and item
						and item.VehicleId == project.VehicleId
						and item.Socket == socket
					then
						ready += 1
					end
				end
			end
			local text = if part
				then `{socket}: {partText(part)}`
				elseif ready > 0 then `{socket}:  + fit a part ({ready} ready)`
				else `{socket}:  + empty`
			local color = if part then PANEL_COLOR elseif ready > 0 then FIT_READY else GREY
			local row = button(`Socket_{project.Lift}_{socket}`, text, color, buildPanel)
			row.TextSize = 14
			row.TextXAlignment = Enum.TextXAlignment.Left
			if part then
				row.TextColor3 = rarityColor(part)
			end
			row.Activated:Connect(function()
				openPicker(project, socket)
			end)
		end

		local p = project.Price
		local breakdown = create(
			"TextLabel",
			textProps(
				string.format(
					"Base $%d × parts %.2f × set %.1f × crew %.1f = $%d",
					p.Base,
					p.PartScore,
					p.SetBonus,
					p.CrewBoost,
					p.Total
				),
				14
			),
			buildPanel
		)
		breakdown.Size = UDim2.new(1, 0, 0, 22)

		if state.CanPaint then
			button(`PaintButton_{project.Lift}`, `Paint  ${Tools.PAINT_JOB_COST}`, ORANGE, buildPanel).Activated:Connect(
				function()
					openPaintPicker(project)
				end
			)
		end

		if p.Complete then
			button(`SellButton_{project.Lift}`, `SELL  ${p.Total}`, GREEN, buildPanel).Activated:Connect(function()
				request(Remotes.Functions.Vehicle_Sell, project.Lift)
			end)
		end
	end
end

local function renderStoragePanel(state: Types.ClientState)
	for _, child in storagePanel:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	local header = create("TextLabel", textProps(`Storage {state.StorageUsed}/{state.StorageCap}`, 20), storagePanel)
	header.Size = UDim2.new(1, 0, 0, 28)

	local loose: { Types.ClientPart } = {}
	for _, part in state.Parts do
		if not part.FittedTo then
			table.insert(loose, part)
		end
	end
	table.sort(loose, function(a, b)
		local itemA, itemB = Items.ById[a.ItemId], Items.ById[b.ItemId]
		if itemA and itemB and itemA.Socket ~= itemB.Socket then
			return itemA.Socket < itemB.Socket
		end
		return PriceFormula.PartScore(a) > PriceFormula.PartScore(b)
	end)

	if #loose == 0 then
		create("TextLabel", textProps("Empty. Search scrap piles and wrecks for parts.", 14), storagePanel).Size =
			UDim2.new(1, 0, 0, 30)
	end
	for _, part in loose do
		local item = Items.ById[part.ItemId]
		local row = button(
			`ScrapButton_{part.Uid}`,
			`{item and item.Socket or "?"}: {partText(part)}   Scrap ${part.ScrapValue or 0}`,
			PANEL_COLOR,
			storagePanel
		)
		row.TextSize = 14
		row.TextXAlignment = Enum.TextXAlignment.Left
		row.TextColor3 = rarityColor(part)
		row.Activated:Connect(function()
			request(Remotes.Functions.Inventory_ScrapPart, part.Uid)
		end)
		if part.RepairCost then
			local repairButton =
				button(`RepairButton_{part.Uid}`, `  ↳ Repair this part  ${part.RepairCost}`, ORANGE, storagePanel)
			repairButton.TextSize = 14
			repairButton.Activated:Connect(function()
				request(Remotes.Functions.Repair_Part, part.Uid)
			end)
		end
	end
end

-- Upgrades panel: garage levels, tow trucks and tools, with what each unlocks (section 5.2, 5.4)
local OFFER_SECTIONS = {
	{ Kind = "Garage", Title = "Garage levels" },
	{ Kind = "TowTruck", Title = "Tow trucks" },
	{ Kind = "Tool", Title = "Work pieces" },
}

local function buyOffer(offer: Types.ShopOffer)
	if offer.Kind == "Garage" then
		request(Remotes.Functions.Garage_Upgrade)
	elseif offer.Kind == "TowTruck" then
		for _, truck in Economy.TowTrucks do
			if truck.Id == offer.Id then
				request(Remotes.Functions.Upgrade_BuyTowTruck, truck.Tier)
			end
		end
	elseif offer.Kind == "Tool" then
		request(Remotes.Functions.Upgrade_BuyTool, offer.Id)
	end
end

local function renderUpgradesPanel(state: Types.ClientState)
	for _, child in upgradesPanel:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	for _, section in OFFER_SECTIONS do
		local header = create("TextLabel", textProps(section.Title, 20), upgradesPanel)
		header.Size = UDim2.new(1, 0, 0, 28)
		for _, offer in state.Offers do
			if offer.Kind ~= section.Kind then
				continue
			end
			local affordable = state.Cash >= offer.Cost
			local text, color
			if offer.Status == "Owned" then
				text, color = `✓ {offer.Name}`, PANEL_COLOR
			elseif offer.Status == "Available" then
				text, color = `{offer.Name}  ${offer.Cost}`, if affordable then GREEN else GREY
			else
				text, color = `🔒 {offer.Name}  ${offer.Cost}  ({offer.LockedReason or "Locked"})`, PANEL_COLOR
			end
			local row = button(`Offer_{offer.Id}`, text, color, upgradesPanel)
			row.TextSize = 15
			row.TextXAlignment = Enum.TextXAlignment.Left
			if offer.Status ~= "Available" then
				row.TextTransparency = 0.35
			else
				row.Activated:Connect(function()
					buyOffer(offer)
				end)
			end
			local detail = create("TextLabel", textProps(`   {offer.Unlocks}`, 13), upgradesPanel)
			detail.Size = UDim2.new(1, 0, 0, 18)
			detail.TextTransparency = 0.3
		end
	end
end

local function showCashEarned(amount: number)
	local props = textProps(`+${amount}`, 28)
	props.Name = "CashEarnedFloat"
	props.TextColor3 = GREEN
	props.TextStrokeTransparency = 0.3
	props.Position = UDim2.fromOffset(150, 12)
	props.Size = UDim2.fromOffset(160, 36)
	local floatLabel: TextLabel = create("TextLabel", props, gui)
	TweenService:Create(floatLabel, TweenInfo.new(FLOAT_SECONDS, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Position = UDim2.fromOffset(150, -20),
		TextTransparency = 1,
		TextStrokeTransparency = 1,
	}):Play()
	Debris:AddItem(floatLabel, FLOAT_SECONDS + 0.1)
end

local function render(state: Types.ClientState)
	-- Numbers count up rather than jump (section 10.1 Motion)
	TweenService:Create(cashValue, TweenInfo.new(CASH_COUNT_SECONDS, Enum.EasingStyle.Quad), { Value = state.Cash })
		:Play()
	renderStoragePanel(state)
	renderUpgradesPanel(state)
	storageLabel.Text = `Garage Lv {state.GarageLevel} · Storage {state.StorageUsed}/{state.StorageCap}`
	if state.NextUpgradeCost then
		upgradeButton.Visible = true
		upgradeButton.Text = `Upgrade to Lv {state.GarageLevel + 1}: ${state.NextUpgradeCost}`
		upgradeButton.BackgroundColor3 = if state.Cash >= state.NextUpgradeCost then GREEN else GREY
	else
		upgradeButton.Visible = false
	end
	versionLabel.Text = `v{state.GameVersion}`
	renderBuildPanel(state)
end

local revealToken = 0
local function showReveal(part: Types.ClientPart)
	revealToken += 1
	local token = revealToken
	local item = Items.ById[part.ItemId]
	revealCard.Text = `Found: {partText(part)}\n{item and item.Socket or ""} part`
	revealCard.TextColor3 = rarityColor(part)
	local stroke = revealCard:FindFirstChildWhichIsA("UIStroke")
	if stroke then
		stroke.Color = rarityColor(part)
	end
	revealCard.Visible = true
	task.delay(REVEAL_SECONDS, function()
		if token == revealToken then
			revealCard.Visible = false
		end
	end)
end

local function buildGui()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	gui = create("ScreenGui", {
		Name = "HUD",
		ResetOnSpawn = false,
		IgnoreGuiInset = false,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, playerGui)

	-- Top left: cash, storage, upgrade (section 10.2)
	local cashPanel = create("Frame", {
		Name = "CashPanel",
		Position = UDim2.fromOffset(8, 8),
		Size = UDim2.fromOffset(260, 150),
		BackgroundColor3 = PANEL_COLOR,
		BackgroundTransparency = 0.15,
	}, gui)
	create("UIPadding", {
		PaddingLeft = UDim.new(0, 10),
		PaddingRight = UDim.new(0, 10),
		PaddingTop = UDim.new(0, 6),
		PaddingBottom = UDim.new(0, 6),
	}, cashPanel)
	create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, cashPanel)
	cashLabel = create("TextLabel", textProps("$0", 32), cashPanel)
	cashLabel.Name = "CashLabel"
	cashValue = Instance.new("NumberValue")
	cashValue.Name = "CashDisplayValue"
	cashValue.Changed:Connect(function(value)
		cashLabel.Text = `${math.floor(value + 0.5)}`
	end)
	cashValue.Parent = cashPanel
	cashLabel.Size = UDim2.new(1, 0, 0, 36)
	cashLabel.LayoutOrder = 1
	storageLabel = create("TextLabel", textProps("", 14), cashPanel)
	storageLabel.Name = "StorageLabel"
	storageLabel.Size = UDim2.new(1, 0, 0, 18)
	storageLabel.LayoutOrder = 2
	upgradeButton = button("UpgradeButton", "", GREY, cashPanel)
	upgradeButton.LayoutOrder = 3
	upgradeButton.Activated:Connect(function()
		request(Remotes.Functions.Garage_Upgrade)
	end)
	versionLabel = create("TextLabel", textProps("", 12), cashPanel)
	versionLabel.Name = "VersionLabel"
	versionLabel.Size = UDim2.new(1, 0, 0, 14)
	versionLabel.TextTransparency = 0.4
	versionLabel.LayoutOrder = 4

	-- Left edge: Garage toggle
	local garageButton = button("GarageButton", "Garage", BLUE, gui)
	garageButton.Position = UDim2.fromOffset(8, 166)
	garageButton.Size = UDim2.fromOffset(120, 44)

	-- Right edge: build panel (side panel so the car stays visible, section 10.3)
	buildPanel = create("ScrollingFrame", {
		Name = "BuildPanel",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -8, 0, 8),
		Size = UDim2.new(0, 340, 0.75, 0),
		BackgroundColor3 = PANEL_COLOR,
		BackgroundTransparency = 0.15,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollBarThickness = 6,
		Visible = true,
	}, gui)
	create("UIPadding", {
		PaddingLeft = UDim.new(0, 8),
		PaddingRight = UDim.new(0, 12),
		PaddingTop = UDim.new(0, 8),
		PaddingBottom = UDim.new(0, 8),
	}, buildPanel)
	create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, buildPanel)

	-- Storage panel: loose parts with Scrap buttons (section 10.3 Inventory, graybox version)
	local storageButton = button("StorageButton", "Storage", BLUE, gui)
	storageButton.Position = UDim2.fromOffset(8, 216)
	storageButton.Size = UDim2.fromOffset(120, 44)
	storagePanel = buildPanel:Clone()
	storagePanel.Name = "StoragePanel"
	storagePanel.Visible = false
	storagePanel.Parent = gui

	-- Upgrades panel: garage levels, tow trucks, work pieces
	local upgradesButton = button("UpgradesButton", "Upgrades", BLUE, gui)
	upgradesButton.Position = UDim2.fromOffset(8, 266)
	upgradesButton.Size = UDim2.fromOffset(120, 44)
	upgradesPanel = buildPanel:Clone()
	upgradesPanel.Name = "UpgradesPanel"
	upgradesPanel.Visible = false
	upgradesPanel.Parent = gui

	local panels = { buildPanel, storagePanel, upgradesPanel }
	local function toggle(panel: ScrollingFrame)
		local show = not panel.Visible
		for _, other in panels do
			other.Visible = false
		end
		panel.Visible = show
		closePicker()
	end
	garageButton.Activated:Connect(function()
		toggle(buildPanel)
	end)
	storageButton.Activated:Connect(function()
		toggle(storagePanel)
	end)
	upgradesButton.Activated:Connect(function()
		toggle(upgradesPanel)
	end)

	-- Fit panel: compatible parts with price preview
	picker = create("Frame", {
		Name = "PartPicker",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -356, 0, 8),
		Size = UDim2.new(0, 360, 0.6, 0),
		BackgroundColor3 = PANEL_COLOR,
		Visible = false,
	}, gui)
	pickerTitle = create("TextLabel", textProps("", 18), picker)
	pickerTitle.Position = UDim2.fromOffset(10, 4)
	pickerTitle.Size = UDim2.new(1, -60, 0, 30)
	local closeButton = button("CloseButton", "X", RED, picker)
	closeButton.AnchorPoint = Vector2.new(1, 0)
	closeButton.Position = UDim2.new(1, -4, 0, 4)
	closeButton.Size = UDim2.fromOffset(44, 44)
	closeButton.Activated:Connect(closePicker)
	pickerList = create("ScrollingFrame", {
		Name = "OptionList",
		Position = UDim2.fromOffset(8, 52),
		Size = UDim2.new(1, -16, 1, -60),
		BackgroundTransparency = 1,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollBarThickness = 6,
	}, picker)
	create("UIListLayout", { Padding = UDim.new(0, 4), SortOrder = Enum.SortOrder.LayoutOrder }, pickerList)

	-- Bottom centre: reveal card (section 4.1 step 4)
	local revealProps = textProps("", 18)
	revealProps.Name = "RevealCard"
	revealProps.AnchorPoint = Vector2.new(0.5, 1)
	revealProps.Position = UDim2.new(0.5, 0, 1, -16)
	revealProps.Size = UDim2.fromOffset(360, 64)
	revealProps.BackgroundTransparency = 0.1
	revealProps.BackgroundColor3 = PANEL_COLOR
	revealProps.TextXAlignment = Enum.TextXAlignment.Center
	revealProps.Visible = false
	revealCard = create("TextLabel", revealProps, gui)
	create("UIStroke", { Thickness = 3, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, revealCard)

	-- Top centre: toast (section 10.3)
	local toastProps = textProps("", 16)
	toastProps.Name = "Toast"
	toastProps.AnchorPoint = Vector2.new(0.5, 0)
	toastProps.Position = UDim2.new(0.5, 0, 0, 8)
	toastProps.Size = UDim2.fromOffset(320, 40)
	toastProps.BackgroundTransparency = 0.1
	toastProps.BackgroundColor3 = PANEL_COLOR
	toastProps.TextXAlignment = Enum.TextXAlignment.Center
	toastProps.Visible = false
	toastLabel = create("TextLabel", toastProps, gui)
end

function UIController.Init()
	buildGui()
end

function UIController.Start()
	StateController.OnChanged(render)
	Remotes.GetEvent(Remotes.Events.Scavenge_PartRevealed).OnClientEvent:Connect(showReveal)
	Remotes.GetEvent(Remotes.Events.UI_Toast).OnClientEvent:Connect(showToast)
	Remotes.GetEvent(Remotes.Events.Economy_CashEarned).OnClientEvent:Connect(showCashEarned)
end

return UIController
