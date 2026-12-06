--!strict
--[[
  ShopController
  Purpose:  The Shop screen (tabs Passes, Boosts, Cosmetics, Codes; big product cards with icon,
            name, one-line benefit, price), the one Starter Pack offer card, the Cash Rush banner
            and chat line, the [VIP] chat tag, and the Auto-Search Drone that hovers by its owner.
            Display only: the server prompts purchases and ProcessReceipt grants them.
  Doc:      Development guideline, section 10.3 (Shop), 12 (Monetization), 12.3 (Kids: the shop
            opens only when the player taps it, plus the one Starter Pack offer)
  Uses:     StateController, UIController (AddRailButton, when the UI polish branch has it),
            Remotes (Shop_*), Config/Shop, ShopRules, TextChatService, ProximityPromptService
  Used by:  Client bootstrap
  UI:       PlayerGui/ShopGui/{ShopButton (fallback), ShopPanel/{Header, Tabs, Content, Codes},
            StarterOffer, CashRushBanner}
  Studio:   Workspace/ClientEffects/Drone_<UserId> (client-only)
]]

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Shop = require(Shared.Config.Shop)
local ShopRules = require(Shared.ShopRules)
local Remotes = require(Shared.Remotes)
local Types = require(Shared.Types)
local StateController = require(script.Parent.StateController)
local SoundController = require(script.Parent.SoundController)
local Theme = require(script.Parent.Parent.UI.Theme)

local PANEL = Color3.fromRGB(25, 30, 50)
local CARD = Color3.fromRGB(40, 46, 70)
local GOLD = Color3.fromRGB(230, 170, 30) -- yellow = Robux and shop (section 10.1)
local GREEN = Color3.fromRGB(60, 170, 80)
local BLUE = Color3.fromRGB(60, 110, 200)
local RED = Color3.fromRGB(190, 60, 60)
local GREY = Color3.fromRGB(90, 90, 90)
local WHITE = Color3.new(1, 1, 1)
local TABS = { "Passes", "Boosts", "Cosmetics", "Codes" }

local ShopController = {}

local player = Players.LocalPlayer
local gui: ScreenGui
local panel: Frame
local content: ScrollingFrame
local codesPage: Frame
local codeResult: TextLabel
local tabButtons: { [string]: TextButton } = {}
local currentTab = "Passes"
local viewedTabs: { [string]: boolean } = {}
local offerShown = false
local busy = false

local function create(className: string, props: { [string]: any }, parent: Instance?): any
	local instance = Instance.new(className)
	for key, value in props do
		(instance :: any)[key] = value
	end
	if className == "Frame" or className == "TextButton" or className == "TextBox" then
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, 12)
		corner.Parent = instance
	end
	instance.Parent = parent
	return instance
end

local function label(name: string, text: string, size: number, props: { [string]: any }?, parent: Instance?): TextLabel
	local base: { [string]: any } = {
		Name = name,
		Text = text,
		TextSize = size,
		Font = Enum.Font.FredokaOne,
		TextColor3 = WHITE,
		BackgroundTransparency = 1,
		TextWrapped = true,
	}
	local extra: { [string]: any } = props or {}
	for key, value in extra do
		base[key] = value
	end
	return create("TextLabel", base, parent)
end

local function button(name: string, text: string, color: Color3, size: UDim2, parent: Instance?): TextButton
	return create("TextButton", {
		Name = name,
		Text = text,
		TextSize = 16,
		Font = Enum.Font.FredokaOne,
		TextColor3 = WHITE,
		BackgroundColor3 = color,
		Size = size,
		AutoButtonColor = true,
	}, parent)
end

local function toastLocal(message: string)
	-- Shown as a HUD toast; falls back to a system chat line so it's never lost.
	local ok, UIController = pcall(function()
		return require(script.Parent.UIController) :: any
	end)
	if ok and UIController and typeof(UIController.ShowToast) == "function" then
		UIController.ShowToast(message)
		return
	end
	local channels = TextChatService:FindFirstChild("TextChannels")
	local system = channels and channels:FindFirstChild("RBXSystem")
	if system and system:IsA("TextChannel") then
		system:DisplaySystemMessage(`<font color="#FFC83C">{message}</font>`)
	end
end

local function request(name: string, ...: any): (boolean, string?)
	if busy then
		return false, nil
	end
	busy = true
	local ok, success, message = pcall(Remotes.GetFunction(name).InvokeServer, Remotes.GetFunction(name), ...)
	busy = false
	if not ok then
		return false, "Couldn't reach the server"
	end
	return success == true, message
end

-- Shop funnel analytics; never blocks a buy click
local function track(step: string, key: string?)
	task.spawn(pcall, function()
		Remotes.GetFunction(Remotes.Functions.Shop_Track):InvokeServer(step, key)
	end)
end

local function prompt(kind: string, key: string)
	local ok, message = request(Remotes.Functions.Shop_Prompt, kind, key)
	if message and (not ok or message ~= "") then
		toastLocal(message)
	end
end

-- Cards --------------------------------------------------------------------------------------

local function card(order: number, icon: string, name: string, benefit: string): Frame
	local frame = create("Frame", {
		Name = `Card_{name}`,
		BackgroundColor3 = CARD,
		LayoutOrder = order,
	}, content)
	create("UIStroke", { Color = Color3.fromRGB(15, 18, 30), Thickness = 2 }, frame)
	label("Icon", icon, 34, { Size = UDim2.new(1, 0, 0, 42), Position = UDim2.fromOffset(0, 6) }, frame)
	label("Name", name, 18, { Size = UDim2.new(1, -12, 0, 22), Position = UDim2.fromOffset(6, 50) }, frame)
	label("Benefit", benefit, 13, {
		Size = UDim2.new(1, -12, 0, 54),
		Position = UDim2.fromOffset(6, 72),
		Font = Enum.Font.BuilderSans,
		TextColor3 = Color3.fromRGB(210, 215, 230),
		TextYAlignment = Enum.TextYAlignment.Top,
	}, frame)
	return frame
end

local function priceButton(frame: Frame, text: string, color: Color3, onClick: (() -> ())?): TextButton
	local b = button("BuyButton", text, color, UDim2.new(1, -16, 0, 44), frame)
	b.AnchorPoint = Vector2.new(0.5, 1)
	b.Position = UDim2.new(0.5, 0, 1, -8)
	if onClick then
		b.Activated:Connect(onClick)
	else
		b.AutoButtonColor = false
	end
	return b
end

local function clearContent()
	for _, child in content:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

local function renderPasses(state: Types.ClientState)
	for _, pass in Shop.Passes do
		local frame = card(pass.Order, pass.Icon, pass.Name, pass.Benefit)
		frame.Name = `Pass_{pass.Key}`
		if state.Shop.Passes[pass.Key] then
			priceButton(frame, "Owned", GREY)
		else
			priceButton(frame, `R$ {pass.Price}`, GOLD, function()
				prompt("Pass", pass.Key)
			end).Name = `BuyButton_{pass.Key}`
		end
	end
end

local function renderBoosts(state: Types.ClientState)
	for _, product in Shop.Products do
		if product.Tab ~= "Boosts" then
			continue
		end
		local frame = card(product.Order, product.Icon, product.Name, product.Benefit)
		frame.Name = `Product_{product.Key}`
		if product.Kind == "StarterPack" and not state.Shop.StarterPackVisible then
			frame:Destroy() -- only shown in the first 24 hours, until bought
		else
			priceButton(frame, `R$ {product.Price}`, GOLD, function()
				prompt("Product", product.Key)
			end).Name = `BuyButton_{product.Key}`
		end
	end
end

local function renderCosmetics(state: Types.ClientState)
	for index, paint in Shop.PremiumPaints do
		local owned = state.Shop.OwnedPaints[paint.Id] == true
		if not owned and not paint.Price then
			-- Exclusive paints show where they come from
			local frame = card(100 + index, "🎨", paint.Name, `Comes with the {paint.Source}`)
			frame.BackgroundColor3 = CARD:Lerp(paint.Color, 0.35)
			priceButton(frame, "Exclusive", GREY)
			continue
		end
		local frame = card(index, "🎨", paint.Name, if owned then "Tap a lift below to paint it" else "Premium paint for any project car. Yours forever")
		frame.BackgroundColor3 = CARD:Lerp(paint.Color, 0.35)
		frame.Name = `Paint_{paint.Id}`
		if owned then
			-- one small button per active lift
			local row = create("Frame", {
				Name = "Lifts",
				BackgroundTransparency = 1,
				Size = UDim2.new(1, -16, 0, 44),
				AnchorPoint = Vector2.new(0.5, 1),
				Position = UDim2.new(0.5, 0, 1, -8),
			}, frame)
			create("UIListLayout", {
				FillDirection = Enum.FillDirection.Horizontal,
				Padding = UDim.new(0, 4),
				HorizontalAlignment = Enum.HorizontalAlignment.Center,
			}, row)
			if #state.Projects == 0 then
				label("None", "No cars on lifts", 13, { Size = UDim2.fromScale(1, 1) }, row)
			end
			for _, project in state.Projects do
				local current = project.Paint == paint.Id
				local b = button(
					`Lift_{project.Lift}`,
					if current then "✓" else `L{project.Lift}`,
					if current then GREY else GREEN,
					UDim2.fromOffset(44, 44),
					row
				)
				if not current then
					b.Activated:Connect(function()
						local _, message = request(Remotes.Functions.Shop_ApplyPaint, project.Lift, paint.Id)
						if message then
							toastLocal(message)
						end
					end)
				end
			end
		else
			local product = Shop.ProductByKey[`Paint_{paint.Id}`]
			if product then
				priceButton(frame, `R$ {product.Price}`, GOLD, function()
					prompt("Product", product.Key)
				end).Name = `BuyButton_{product.Key}`
			end
		end
	end
end

-- Horns: shown only once their Config/Audio slot has a sound (ShopRules.HornHasSound)
local function renderHorns(state: Types.ClientState)
	for index, horn in Shop.Horns do
		if not ShopRules.HornHasSound(horn.Id) then
			continue
		end
		local owned = ShopRules.OwnsHorn(state.Shop.OwnedPaints, horn.Id)
		local equipped = state.Shop.EquippedHorn == horn.Id
		local frame = card(200 + index, "📯", horn.Name, if horn.Price then "Honk with J (or the horn button) while driving. Everyone nearby hears it" else "Free horn. Honk with J while driving")
		frame.Name = `Horn_{horn.Id}`
		local preview = button("Preview", "▶", BLUE, UDim2.fromOffset(36, 36), frame)
		preview.Position = UDim2.fromOffset(6, 6)
		preview.Activated:Connect(function()
			SoundController.Play(horn.Slot)
		end)
		if equipped then
			priceButton(frame, "Equipped", GREY)
		elseif owned then
			priceButton(frame, "Equip", GREEN, function()
				local _, message = request(Remotes.Functions.Shop_EquipHorn, horn.Id)
				if message then
					toastLocal(message)
				end
			end).Name = `EquipButton_{horn.Id}`
		else
			local product = Shop.ProductByKey[`Horn_{horn.Id}`]
			if product then
				priceButton(frame, `R$ {product.Price}`, GOLD, function()
					prompt("Product", product.Key)
				end).Name = `BuyButton_{product.Key}`
			end
		end
	end
end

local function render()
	if not panel or not panel.Visible then
		return
	end
	local state = StateController.Get()
	for name, b in tabButtons do
		b.BackgroundColor3 = if name == currentTab then GOLD else BLUE
	end
	codesPage.Visible = currentTab == "Codes"
	content.Visible = currentTab ~= "Codes"
	clearContent()
	if not state or currentTab == "Codes" then
		return
	end
	if not state.Shop.DataSafe then
		label("Closed", "Saving is down right now, so the shop is closed. Try again later.", 16, {
			Size = UDim2.new(1, 0, 0, 60),
		}, content)
		return
	end
	if currentTab == "Passes" then
		renderPasses(state)
	elseif currentTab == "Boosts" then
		renderBoosts(state)
	elseif currentTab == "Cosmetics" then
		renderCosmetics(state)
		renderHorns(state)
	end
end

local function selectTab(name: string)
	currentTab = name
	if not viewedTabs[name] then
		viewedTabs[name] = true
		track("ViewedProduct", name)
	end
	render()
end

function ShopController.Open(tab: string?)
	if not panel then
		return
	end
	if not panel.Visible then
		SoundController.Play("UiOpen")
	end
	panel.Visible = true
	local scale = panel:FindFirstChildOfClass("UIScale")
	if scale then
		scale.Scale = 0.9
		TweenService:Create(scale, TweenInfo.new(0.2, Enum.EasingStyle.Back), { Scale = 1 }):Play()
	end
	track("OpenedShop")
	selectTab(tab or currentTab)
end

function ShopController.Close()
	if panel then
		if panel.Visible then
			SoundController.Play("UiClose")
		end
		panel.Visible = false
	end
end

function ShopController.Toggle()
	if panel and panel.Visible then
		ShopController.Close()
	else
		ShopController.Open()
	end
end

-- Build ------------------------------------------------------------------------------------------

local function buildPanel()
	panel = create("Frame", {
		Name = "ShopPanel",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.86, 0.8),
		BackgroundColor3 = PANEL,
		BackgroundTransparency = 0.05,
		Visible = false,
	}, gui)
	create("UISizeConstraint", { MaxSize = Vector2.new(760, 520) }, panel)
	create("UIStroke", { Color = Color3.fromRGB(10, 12, 20), Thickness = 3 }, panel)
	create("UIScale", { Scale = 1 }, panel)

	local header = create("Frame", {
		Name = "Header",
		BackgroundColor3 = GOLD,
		Size = UDim2.new(1, 0, 0, 48),
	}, panel)
	label("Title", "🛒 Shop", 24, { Size = UDim2.new(1, -60, 1, 0), Position = UDim2.fromOffset(14, 0), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Theme.Color.TextDark }, header)
	local close = button("CloseButton", "X", RED, UDim2.fromOffset(44, 44), header)
	close.AnchorPoint = Vector2.new(1, 0.5)
	close.Position = UDim2.new(1, -2, 0.5, 0)
	close.Activated:Connect(ShopController.Close)

	local tabs = create("Frame", {
		Name = "Tabs",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(8, 56),
		Size = UDim2.new(1, -16, 0, 44),
	}, panel)
	create("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6) }, tabs)
	for index, name in TABS do
		local b = button(`Tab_{name}`, name, BLUE, UDim2.new(0.25, -5, 1, 0), tabs)
		b.LayoutOrder = index
		b.Activated:Connect(function()
			selectTab(name)
		end)
		tabButtons[name] = b
	end

	content = create("ScrollingFrame", {
		Name = "Content",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(8, 108),
		Size = UDim2.new(1, -16, 1, -116),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollBarThickness = 6,
	}, panel)
	create("UIGridLayout", {
		CellSize = UDim2.fromOffset(170, 190),
		CellPadding = UDim2.fromOffset(10, 10),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
	}, content)
	create("UIPadding", { PaddingTop = UDim.new(0, 4), PaddingBottom = UDim.new(0, 8) }, content)

	-- Codes tab (plan 10.3: a code box, like Restaurant Tycoon 3's shop)
	codesPage = create("Frame", {
		Name = "Codes",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(8, 108),
		Size = UDim2.new(1, -16, 1, -116),
		Visible = false,
	}, panel)
	label("Hint", "Codes are posted in the group and on Discord.", 15, {
		Size = UDim2.new(1, 0, 0, 30),
		Font = Enum.Font.BuilderSans,
	}, codesPage)
	local box = create("TextBox", {
		Name = "CodeBox",
		PlaceholderText = "Enter code",
		Text = "",
		ClearTextOnFocus = false,
		TextSize = 20,
		Font = Enum.Font.FredokaOne,
		TextColor3 = Color3.fromRGB(20, 20, 20),
		BackgroundColor3 = WHITE,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, -60, 0, 40),
		Size = UDim2.fromOffset(240, 44),
	}, codesPage)
	local redeem = button("RedeemButton", "Redeem", GREEN, UDim2.fromOffset(110, 44), codesPage)
	redeem.AnchorPoint = Vector2.new(0.5, 0)
	redeem.Position = UDim2.new(0.5, 125, 0, 40)
	codeResult = label("Result", "", 16, { Size = UDim2.new(1, 0, 0, 40), Position = UDim2.fromOffset(0, 94) }, codesPage)
	redeem.Activated:Connect(function()
		local ok, message = request(Remotes.Functions.Shop_RedeemCode, box.Text)
		codeResult.TextColor3 = if ok then GREEN else Color3.fromRGB(255, 120, 120)
		codeResult.Text = message or ""
		if ok then
			box.Text = ""
		end
	end)
end

-- Starter Pack offer: once per session, never before the first sale (plan 12.3)
local function buildOffer(): Frame
	local offer = create("Frame", {
		Name = "StarterOffer",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -120),
		Size = UDim2.fromOffset(340, 150),
		BackgroundColor3 = PANEL,
		Visible = false,
	}, gui)
	create("UIStroke", { Color = GOLD, Thickness = 3 }, offer)
	local pack = Shop.ProductByKey.StarterPack
	label("Title", `{pack.Icon} Starter Pack`, 22, { Size = UDim2.new(1, 0, 0, 34), Position = UDim2.fromOffset(0, 6) }, offer)
	label("Benefit", pack.Benefit, 14, {
		Size = UDim2.new(1, -20, 0, 46),
		Position = UDim2.fromOffset(10, 40),
		Font = Enum.Font.BuilderSans,
	}, offer)
	local buy = button("BuyButton_StarterPack", `R$ {pack.Price}`, GOLD, UDim2.fromOffset(150, 44), offer)
	buy.Position = UDim2.new(0, 14, 1, -54)
	local no = button("NoThanks", "No thanks", GREY, UDim2.fromOffset(150, 44), offer)
	no.AnchorPoint = Vector2.new(1, 0)
	no.Position = UDim2.new(1, -14, 1, -54)
	buy.Activated:Connect(function()
		offer.Visible = false
		prompt("Product", pack.Key)
	end)
	no.Activated:Connect(function()
		offer.Visible = false
	end)
	return offer
end

-- Cash Rush ------------------------------------------------------------------------------------

local function buildBanner(): TextLabel
	local banner = label("CashRushBanner", "", 18, {
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 56),
		Size = UDim2.fromOffset(380, 36),
		BackgroundTransparency = 0.1,
		BackgroundColor3 = GOLD,
		TextColor3 = Color3.fromRGB(30, 25, 10),
		Visible = false,
	}, gui)
	create("UICorner", { CornerRadius = UDim.new(0, 12) }, banner)
	return banner
end

local function updateBanner(banner: TextLabel)
	local left = ShopRules.CashRushSecondsLeftNow()
	banner.Visible = left > 0
	if left > 0 then
		local buyer = Workspace:GetAttribute("CashRushBuyer")
		banner.Text = string.format(
			"💸 CASH RUSH 2x  %d:%02d%s",
			math.floor(left / 60),
			math.floor(left % 60),
			if typeof(buyer) == "string" then `  thanks {buyer}!` else ""
		)
	end
end

-- VIP chat tag and drones -----------------------------------------------------------------------

local function setupChatTag()
	TextChatService.OnIncomingMessage = function(message: TextChatMessage)
		local properties = Instance.new("TextChatMessageProperties")
		local source = message.TextSource
		local speaker = source and Players:GetPlayerByUserId(source.UserId)
		if speaker and speaker:GetAttribute("Pass_VipLot") then
			properties.PrefixText = `<font color="#FFC83C">{Shop.VIP_CHAT_TAG}</font> {message.PrefixText}`
		end
		return properties
	end
end

local drones: { [Player]: Model } = {}

local function effectsFolder(): Instance
	local folder = Workspace:FindFirstChild("ClientEffects")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "ClientEffects"
		folder.Parent = Workspace
	end
	return folder :: Instance
end

local function makeDrone(owner: Player): Model
	local model = Instance.new("Model")
	model.Name = `Drone_{owner.UserId}`
	local body = Instance.new("Part")
	body.Name = "Body"
	body.Size = Vector3.new(1.6, 0.4, 1.6)
	body.Color = Color3.fromRGB(240, 190, 40)
	body.Material = Enum.Material.SmoothPlastic
	body.Anchored = true
	body.CanCollide = false
	body.CanQuery = false
	body.CanTouch = false
	body.CastShadow = false
	for index, offset in { Vector3.new(1, 0.25, 1), Vector3.new(-1, 0.25, 1), Vector3.new(1, 0.25, -1), Vector3.new(-1, 0.25, -1) } do
		local rotor = Instance.new("Part")
		rotor.Name = `Rotor_{index}`
		rotor.Shape = Enum.PartType.Cylinder
		rotor.Size = Vector3.new(0.1, 1, 1)
		rotor.Color = Color3.fromRGB(40, 40, 45)
		rotor.Transparency = 0.3
		rotor.CanCollide = false
		rotor.CanQuery = false
		rotor.CanTouch = false
		rotor.Anchored = true
		rotor.CFrame = CFrame.new(offset) * CFrame.Angles(0, 0, math.pi / 2)
		rotor.Parent = model
	end
	local light = Instance.new("PointLight")
	light.Color = Color3.fromRGB(255, 220, 120)
	light.Range = 6
	light.Brightness = 1
	light.Parent = body
	body.Parent = model
	model.PrimaryPart = body
	model.Parent = effectsFolder()
	return model
end

local function updateDrones()
	local t = os.clock()
	for _, owner in Players:GetPlayers() do
		local has = owner:GetAttribute("Pass_AutoSearchDrone") == true
		local character = owner.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		local drone = drones[owner]
		if has and root then
			if not drone then
				drone = makeDrone(owner)
				drones[owner] = drone
			end
			local bob = math.sin(t * 2 + owner.UserId % 7) * 0.4
			local target = root.CFrame * CFrame.new(2.5, 4 + bob, 1.5)
			local model = drone :: Model
			model:PivotTo(model:GetPivot():Lerp(target, 0.15))
		elseif drone then
			drone:Destroy()
			drones[owner] = nil
		end
	end
	for owner, drone in drones do
		if owner.Parent ~= Players then
			drone:Destroy()
			drones[owner] = nil
		end
	end
end

-- Horn input: J (H is the tow hitch), gamepad L3 or a touch button, only while you sit in your own car ---------------

local function inOwnCar(): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local seat = humanoid and humanoid.SeatPart
	local car = seat and seat.Parent
	return seat ~= nil and seat:IsA("VehicleSeat") and car ~= nil and car.Name == `Car_{player.UserId}`
end

local function honk(_: string, inputState: Enum.UserInputState): Enum.ContextActionResult
	if inputState == Enum.UserInputState.Begin and inOwnCar() then
		task.spawn(pcall, function()
			Remotes.GetFunction(Remotes.Functions.Drive_Horn):InvokeServer()
		end)
		return Enum.ContextActionResult.Sink
	end
	return Enum.ContextActionResult.Pass
end

local function setupHorn()
	local bound = false
	local function refresh()
		local state = StateController.Get()
		local want = inOwnCar() and state ~= nil and state.Shop.EquippedHorn ~= nil
		if want and not bound then
			bound = true
			ContextActionService:BindAction("Horn", honk, true, Enum.KeyCode.J, Enum.KeyCode.ButtonL3)
			ContextActionService:SetTitle("Horn", "📯")
			ContextActionService:SetPosition("Horn", UDim2.new(1, -170, 1, -170))
		elseif not want and bound then
			bound = false
			ContextActionService:UnbindAction("Horn")
		end
	end
	local function watch(character: Model)
		local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
		if humanoid then
			humanoid.Seated:Connect(function()
				task.defer(refresh)
			end)
		end
		refresh()
	end
	if player.Character then
		task.spawn(watch, player.Character)
	end
	player.CharacterAdded:Connect(watch)
	StateController.OnChanged(function()
		refresh()
	end)
end

-- Lifecycle --------------------------------------------------------------------------------------

function ShopController.Init() end

function ShopController.Start()
	gui = create("ScreenGui", {
		Name = "ShopGui",
		ResetOnSpawn = false,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 5,
	}, player:WaitForChild("PlayerGui"))
	buildPanel()
	local offer = buildOffer()
	local banner = buildBanner()

	-- HUD button: the UI polish rail when it exists, otherwise our own (left edge, under Upgrades)
	local UIController = require(script.Parent.UIController) :: any
	if typeof(UIController.AddRailButton) == "function" then
		UIController.AddRailButton("Shop", "Shop", "🛒", 50, ShopController.Toggle)
	else
		local shopButton = button("ShopButton", "🛒 Shop", GOLD, UDim2.fromOffset(120, 44), gui)
		shopButton.Position = UDim2.fromOffset(8, 316)
		shopButton.Activated:Connect(ShopController.Toggle)
	end

	ProximityPromptService.PromptTriggered:Connect(function(promptObject)
		if promptObject.Name == "ShopPrompt" then
			ShopController.Open()
		end
	end)

	StateController.OnChanged(function(state)
		render()
		if not offerShown and state.Shop.StarterPackVisible and state.Shop.FirstSaleDone and state.Shop.DataSafe then
			offerShown = true
			task.delay(Shop.STARTER_PACK_POPUP_AFTER_FIRST_SALE, function()
				local latest = StateController.Get()
				if latest and latest.Shop.StarterPackVisible and not panel.Visible then
					offer.Visible = true
				end
			end)
		end
		if not state.Shop.StarterPackVisible then
			offer.Visible = false
		end
	end)

	Remotes.GetEvent(Remotes.Events.Shop_CashRushStarted).OnClientEvent:Connect(function(buyerName: string, seconds: number)
		local minutes = math.max(1, math.floor(seconds / 60 + 0.5))
		toastLocal(`💸 {buyerName} started a CASH RUSH! 2x sell prices for everyone for {minutes} min`)
		updateBanner(banner)
	end)

	setupChatTag()
	setupHorn()

	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt)
		updateDrones()
		elapsed += dt
		if elapsed >= 0.5 then
			elapsed = 0
			updateBanner(banner)
		end
	end)
end

return ShopController
