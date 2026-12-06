--!strict
--[[
  ShopService
  Purpose:  Everything bought with Robux. Game passes (checked on join with
            UserOwnsGamePassAsync, applied at once when bought mid-session), the ONE
            ProcessReceipt handler for developer products (Starter Pack, Cash Rush, premium paints),
            server-wide Cash Rush, pass perks (Bigger Garage lift, Auto-Search Drone, VIP Lot
            display + tag + sell bonus), applying owned premium paints, and shop codes.
  Doc:      Development guideline, section 12 (Monetization implementation), 10.3 (Shop),
            15.1 (Shop funnel); business plan "Monetization"
  Uses:     DataService (WaitForProfile, ProcessPurchase, IsDataSafe), EconomyService, VehicleService,
            ScavengeService (DroneSearch), DriveService (horns), GarageService, ClientStateService, AnalyticsService,
            ShopRules, Config/Shop, Graybox/ShopWorld, Models/Assembler, Models/PaintFinish
  Used by:  nothing (remotes, MarketplaceService callbacks)
  Remotes:  Shop_Prompt, Shop_RedeemCode, Shop_ApplyPaint, Shop_EquipHorn, Drive_Horn, Shop_Track, Shop_CashRushStarted (to all)
  Studio:   Workspace attributes CashRushEndsAt (server time), CashRushBuyer;
            player attributes Pass_<Key> = true for every pass the player has (bundle included);
            Workspace/Zones/Town/VipLot/Pad_N/VipCar
  Receipts: plan 12.2. DataService.ProcessPurchase skips a PurchaseId it has seen, grants inside a
            pcall, records the id and returns PurchaseGranted only once the id is SAVED. Anything
            that can fail (unknown product, profile not loaded, player gone) returns
            NotProcessedYet, and Roblox retries on the player's next join or purchase.
            Grants do their checks first and write data last (a grant that errors is not recorded).
]]

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local HttpService = game:GetService("HttpService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Shop = require(Shared.Config.Shop)
local Vehicles = require(Shared.Config.Vehicles)
local Tools = require(Shared.Config.Tools)
local Audio = require(Shared.Config.Audio)
local ShopRules = require(Shared.ShopRules)
local Remotes = require(Shared.Remotes)
local Types = require(Shared.Types)
local Assembler = require(Shared.Models.Assembler)
local VehicleLayouts = require(Shared.Models.VehicleLayouts)
local PaintFinish = require(Shared.Models.PaintFinish)
local Kit = require(Shared.Models.Kit)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)
local ShopWorld = require(script.Parent.Parent.Graybox.ShopWorld)

local DataService = require(script.Parent.DataService)
local EconomyService = require(script.Parent.EconomyService)
local VehicleService = require(script.Parent.VehicleService)
local ScavengeService = require(script.Parent.ScavengeService)
local DriveService = require(script.Parent.DriveService)
local GarageService = require(script.Parent.GarageService)
local ClientStateService = require(script.Parent.ClientStateService)
local AnalyticsService = require(script.Parent.AnalyticsService)

local ShopService = {}

local IS_STUDIO = RunService:IsStudio()
local DRONE_FULL_TOAST_EVERY = 300 -- seconds between "storage full" drone toasts

local droneNextAt: { [Player]: number } = {}
local droneToastAt: { [Player]: number } = {}
local vipPads: { [BasePart]: { UserId: number, Until: number } } = {}

-- Passes ---------------------------------------------------------------------------------------

local function fakePurchasesOn(): boolean
	return IS_STUDIO and Shop.STUDIO_FAKE_PURCHASES
end

-- Mirrors the player's passes into attributes the client can read (drone, chat tag, shop cards).
local function applyPerks(player: Player, data: Types.PlayerData)
	for _, pass in Shop.Passes do
		player:SetAttribute(`Pass_{pass.Key}`, if ShopRules.HasPass(data.Passes, pass.Key) then true else nil)
	end
	if data.Passes.GarageBundle then
		data.Cosmetics[Shop.BUNDLE_PAINT] = true -- the bundle's exclusive paint
	end
	if ShopRules.HasPass(data.Passes, "AutoSearchDrone") then
		droneNextAt[player] = droneNextAt[player] or (os.clock() + Shop.DRONE_INTERVAL)
	else
		droneNextAt[player] = nil
	end
	VehicleService.EnsureProjects(player) -- Bigger Garage: a lift above the old cap gets a project
	task.spawn(GarageService.Refresh, player)
	DataService.MarkChanged(player)
end

-- Plan 12.1 step 1: check every pass on join; never trust the saved copy alone. If Roblox can't
-- answer, the saved copy is kept so an outage doesn't take perks away.
local function refreshPasses(player: Player, data: Types.PlayerData)
	for _, pass in Shop.Passes do
		if pass.Id ~= 0 then
			local ok, owned = pcall(function()
				return MarketplaceService:UserOwnsGamePassAsync(player.UserId, pass.Id)
			end)
			if ok then
				data.Passes[pass.Key] = owned == true
			else
				warn(`[ShopService] Pass check for {pass.Key} failed, keeping the saved value: {owned}`)
			end
		elseif not fakePurchasesOn() then
			data.Passes[pass.Key] = nil -- not created on the dashboard yet: nobody owns it
		end
	end
	if IS_STUDIO then
		for _, key in Shop.STUDIO_OWNED_PASSES do
			data.Passes[key] = true
		end
	end
	if player.Parent == Players then
		applyPerks(player, data)
	end
end

local function grantPass(player: Player, pass: Shop.Pass)
	local data = DataService.Get(player)
	if not data then
		return
	end
	data.Passes[pass.Key] = true
	applyPerks(player, data)
	AnalyticsService.Shop(player, "PurchaseGranted", pass.Key) -- passes skip ProcessPurchase, so log here
	ClientStateService.Toast(player, `{pass.Name} unlocked! {pass.Benefit}`)
end

-- Cash Rush --------------------------------------------------------------------------------------

local function startCashRush(buyer: Player, seconds: number)
	local now = Workspace:GetServerTimeNow()
	local endsAt = ShopRules.ExtendCashRush(Workspace:GetAttribute("CashRushEndsAt") :: number?, now, seconds)
	Workspace:SetAttribute("CashRushEndsAt", endsAt)
	Workspace:SetAttribute("CashRushBuyer", buyer.DisplayName)
	-- Fixed template, no player-written text (same rule as the legendary announcement)
	Remotes.GetEvent(Remotes.Events.Shop_CashRushStarted):FireAllClients(buyer.DisplayName, math.floor(endsAt - now))
	for _, player in Players:GetPlayers() do
		DataService.MarkChanged(player) -- project prices in every client state double now
	end
end

-- Developer products -----------------------------------------------------------------------------

-- Grants `product` to `data`. Checks first, writes last (see header). Must not yield.
local function grantProduct(player: Player, product: Shop.Product): (Types.PlayerData) -> ()
	return function(data: Types.PlayerData)
		local grant = ShopRules.PlanGrant(product.Key, data.Cosmetics)
		assert(grant, `No grant for product {product.Key}`)
		if grant.Cash > 0 then
			EconomyService.AddCash(player, grant.Cash, `Shop_{product.Key}`) -- "Shop_" = logged as IAP
		end
		if grant.GoldenPile > 0 then
			data.Tickets.GoldenPile += grant.GoldenPile
		end
		if grant.Paint then
			data.Cosmetics[grant.Paint] = true
		end
		if grant.Horn then
			data.Cosmetics[grant.Horn] = true
			data.EquippedHorn = grant.Horn -- a new horn is the one you want to hear
		end
		if grant.StarterPack then
			data.StarterPackBought = true
		end
		if grant.CashRushSeconds > 0 then
			startCashRush(player, grant.CashRushSeconds)
		end
		DataService.MarkChanged(player)
		ClientStateService.Toast(player, grant.Message)
	end
end

local function processProduct(player: Player, product: Shop.Product, purchaseId: string, robux: number): Enum.ProductPurchaseDecision
	if not DataService.WaitForProfile(player) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	return DataService.ProcessPurchase(player, purchaseId, product.Key, robux, grantProduct(player, product))
end

-- The ONE ProcessReceipt handler for the whole game (plan 12.2 step 1).
local function processReceipt(receipt: any): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(receipt.PlayerId)
	if not player then
		return Enum.ProductPurchaseDecision.NotProcessedYet -- retried on their next join
	end
	local product = Shop.ProductById[receipt.ProductId]
	if not product then
		warn(`[ShopService] Receipt for unknown product id {receipt.ProductId}; add it to Config/Shop`)
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	return processProduct(player, product, tostring(receipt.PurchaseId), receipt.CurrencySpent or product.Price)
end

-- Prompts ------------------------------------------------------------------------------------------

function ShopService.Prompt(player: Player, kind: string, key: string): (boolean, string?)
	local data = DataService.Get(player)
	if not data then
		return false, "Still loading"
	end
	if not DataService.IsDataSafe(player) then
		return false, "Saving is down right now, so the shop is closed. Try again later"
	end

	if kind == "Pass" then
		local pass = Shop.PassByKey[key]
		if not pass then
			return false, "Unknown pass"
		end
		if ShopRules.HasPass(data.Passes, pass.Key) then -- owned, or included in the bundle
			return false, "You already have this"
		end
		AnalyticsService.Shop(player, "PurchasePrompted", pass.Key)
		if pass.Id == 0 then
			if fakePurchasesOn() then
				grantPass(player, pass) -- Studio stand-in for PromptGamePassPurchaseFinished
				return true, "Studio test purchase"
			end
			return false, "Coming soon"
		end
		MarketplaceService:PromptGamePassPurchase(player, pass.Id)
		return true
	elseif kind == "Product" then
		local product = Shop.ProductByKey[key]
		if not product then
			return false, "Unknown product"
		end
		if product.Kind == "StarterPack" then
			local firstJoin = data.Stats.FirstJoinAt
			if not ShopRules.StarterPackVisible(data.StarterPackBought, firstJoin, os.time()) then
				return false, if data.StarterPackBought then "You already have the Starter Pack" else "The Starter Pack offer has ended"
			end
		elseif product.Kind == "Paint" and product.PaintId and data.Cosmetics[product.PaintId] then
			return false, "You already own this paint"
		elseif product.Kind == "Horn" and product.HornId then
			if data.Cosmetics[product.HornId] then
				return false, "You already own this horn"
			elseif not ShopRules.HornHasSound(product.HornId) then
				return false, "Coming soon" -- no sound picked yet (Config/Audio)
			end
		end
		AnalyticsService.Shop(player, "PurchasePrompted", product.Key)
		if product.Id == 0 then
			if fakePurchasesOn() then
				-- Studio stand-in for a receipt: same handler path, fake PurchaseId
				task.spawn(processProduct, player, product, `studio-{HttpService:GenerateGUID(false)}`, product.Price)
				return true, "Studio test purchase"
			end
			return false, "Coming soon"
		end
		MarketplaceService:PromptProductPurchase(player, product.Id)
		return true
	end
	return false, "Bad request"
end

-- Premium paints -----------------------------------------------------------------------------------

function ShopService.ApplyPaint(player: Player, lift: string, paintId: string): (boolean, string?)
	local data = DataService.Get(player)
	if not data then
		return false, "Still loading"
	end
	local project = data.Projects[lift]
	if not project or not VehicleService.IsLiftActive(data, lift) then
		return false, "No vehicle on that lift"
	end
	local reason = ShopRules.CanUsePaint(data.Cosmetics, paintId)
	if reason then
		return false, reason
	end
	if project.Paint == paintId then
		return false, "It's already that colour"
	end
	project.Paint = paintId
	DataService.MarkChanged(player)
	task.spawn(GarageService.Refresh, player)
	return true, `Painted {Tools.PaintById[paintId].Name}`
end

-- Horns ------------------------------------------------------------------------------------------

function ShopService.EquipHorn(player: Player, hornId: string): (boolean, string?)
	local data = DataService.Get(player)
	if not data then
		return false, "Still loading"
	end
	local reason = ShopRules.CanEquipHorn(data.Cosmetics, hornId)
	if reason then
		return false, reason
	end
	data.EquippedHorn = hornId
	DataService.MarkChanged(player)
	return true, `{Shop.HornById[hornId].Name} equipped. Honk with J while driving`
end

local lastHonk: { [Player]: number } = {}

-- Plays the player's horn from their car's driver seat, so everyone nearby hears it.
function ShopService.Honk(player: Player): boolean
	local data = DataService.Get(player)
	local car = DriveService.GetCar(player)
	if not data or not car then
		return false
	end
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid or car.Seat.Occupant ~= humanoid then
		return false
	end
	local now = os.clock()
	if now - (lastHonk[player] or 0) < Shop.HORN_COOLDOWN then
		return false
	end
	local hornId = ShopRules.ResolveHorn(data.EquippedHorn, data.Cosmetics)
	local horn = hornId and Shop.HornById[hornId]
	local slot = horn and Audio.Slots[horn.Slot]
	if not slot or not slot.Id then
		return false
	end
	lastHonk[player] = now
	local sound = car.Seat:FindFirstChild("Horn") :: Sound?
	if not sound then
		local made = Instance.new("Sound")
		made.Name = "Horn"
		made.RollOffMode = Enum.RollOffMode.InverseTapered
		made.RollOffMaxDistance = Shop.HORN_MAX_DISTANCE
		made.Parent = car.Seat
		sound = made
	end
	local s = sound :: Sound
	s.SoundId = slot.Id :: string
	s.Volume = slot.Volume or 0.6
	s.PlaybackSpeed = slot.Pitch or 1
	s.TimePosition = 0
	s:Play()
	return true
end

-- Codes ------------------------------------------------------------------------------------------

function ShopService.RedeemCode(player: Player, raw: string): (boolean, string?)
	local data = DataService.Get(player)
	if not data then
		return false, "Still loading"
	end
	local code = ShopRules.NormaliseCode(raw)
	local reason = ShopRules.CheckCode(code, data.RedeemedCodes, os.time())
	if reason then
		return false, reason
	end
	local entry = Shop.Codes[code]
	data.RedeemedCodes[code] = true
	EconomyService.AddCash(player, entry.Cash, `Code_{code}`)
	DataService.MarkChanged(player)
	return true, entry.Message
end

-- Auto-Search Drone --------------------------------------------------------------------------------

local function droneTick()
	local now = os.clock()
	for player, nextAt in droneNextAt do
		if now >= nextAt then
			droneNextAt[player] = now + Shop.DRONE_INTERVAL
			if not ScavengeService.DroneSearch(player) and now >= (droneToastAt[player] or 0) then
				droneToastAt[player] = now + DRONE_FULL_TOAST_EVERY
				ClientStateService.Toast(player, "Drone: storage full. Sell, scrap or build more shelves")
			end
		end
	end
end

-- VIP Lot ----------------------------------------------------------------------------------------

local function clearPad(pad: BasePart)
	vipPads[pad] = nil
	local old = pad:FindFirstChild("VipCar")
	if old then
		old:Destroy()
	end
end

-- Picks this player's pad, else an empty one, else the one shown longest.
local function pickPad(userId: number): BasePart?
	local pads = ShopWorld.Pads()
	local empty: BasePart? = nil
	local oldest: BasePart? = nil
	local oldestUntil = math.huge
	for _, pad in pads do
		local entry = vipPads[pad]
		if entry and entry.UserId == userId then
			return pad
		elseif not entry then
			empty = empty or pad
		elseif entry.Until < oldestUntil then
			oldest, oldestUntil = pad, entry.Until
		end
	end
	return empty or oldest
end

local function showOnVipLot(player: Player, sold: VehicleService.SoldVehicle, price: Types.PriceBreakdown)
	local data = DataService.Get(player)
	if not data or not ShopRules.HasPass(data.Passes, "VipLot") then
		return
	end
	local pad = pickPad(player.UserId)
	local vehicle = Vehicles.ById[sold.VehicleId]
	local layout = VehicleLayouts[sold.VehicleId]
	if not pad or not vehicle or not layout then
		return
	end
	clearPad(pad)
	local paint = sold.Paint and Tools.PaintById[sold.Paint]
	local ok, built = pcall(Assembler.build, sold.VehicleId, sold.Fitted, vehicle.Sockets, {
		Color = if paint then paint.Color else nil,
	})
	if not ok then
		warn(`[ShopService] VIP Lot could not build {sold.VehicleId}: {built}`)
		return
	end
	local car = built :: Model
	car.Name = "VipCar"
	PaintFinish.Apply(car, sold.Paint)
	Kit.forEachPart(car, function(part)
		part.Anchored = true
		part.CanCollide = false
	end)
	car:PivotTo(pad.CFrame * CFrame.new(0, pad.Size.Y / 2 + layout.WheelRadius, 0))
	local label = Instance.new("BillboardGui")
	label.Name = "Owner"
	label.Size = UDim2.fromOffset(220, 50)
	label.StudsOffset = Vector3.new(0, 7, 0)
	label.MaxDistance = 250
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 0.25
	text.BackgroundColor3 = Color3.fromRGB(25, 30, 50)
	text.TextColor3 = Color3.fromRGB(255, 210, 80)
	text.TextScaled = true
	text.Font = Enum.Font.FredokaOne
	text.Text = `⭐ {player.DisplayName}'s {vehicle.DisplayName}\nSold for ${price.Total}`
	text.Parent = label
	label.Adornee = pad
	label.Parent = car
	car.Parent = pad
	local entry = { UserId = player.UserId, Until = os.clock() + Shop.VIP_LOT_SHOW_SECONDS }
	vipPads[pad] = entry
	task.delay(Shop.VIP_LOT_SHOW_SECONDS, function()
		if vipPads[pad] == entry then
			clearPad(pad)
		end
	end)
end

-- Remotes ----------------------------------------------------------------------------------------

local function bindRemote(name: string, handler: (Player, ...any) -> (boolean, string?))
	Remotes.GetFunction(name).OnServerInvoke = function(player: Player, ...)
		if not RateLimiter.Allow(player, name) then
			return false, "Slow down"
		end
		return handler(player, ...)
	end
end

local TRACK_STEPS = { OpenedShop = true, ViewedProduct = true }

function ShopService.Init() end

function ShopService.Start()
	ShopWorld.Build()
	MarketplaceService.ProcessReceipt = processReceipt

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
		local pass = Shop.PassById[passId]
		if purchased and pass then
			grantPass(player, pass)
		end
	end)

	DataService.OnLoaded(refreshPasses)
	VehicleService.OnSold(showOnVipLot)
	Players.PlayerRemoving:Connect(function(player)
		droneNextAt[player] = nil
		droneToastAt[player] = nil
		lastHonk[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(1)
			droneTick()
			local endsAt = Workspace:GetAttribute("CashRushEndsAt")
			if typeof(endsAt) == "number" and Workspace:GetServerTimeNow() >= endsAt then
				Workspace:SetAttribute("CashRushEndsAt", nil)
				Workspace:SetAttribute("CashRushBuyer", nil)
				for _, player in Players:GetPlayers() do
					DataService.MarkChanged(player) -- prices back to normal in client states
				end
			end
		end
	end)

	bindRemote(Remotes.Functions.Shop_Prompt, function(player, kind, key)
		if typeof(kind) ~= "string" or typeof(key) ~= "string" then
			return false, "Bad request"
		end
		return ShopService.Prompt(player, kind, key)
	end)
	bindRemote(Remotes.Functions.Shop_RedeemCode, function(player, code)
		if typeof(code) ~= "string" or #code > 40 then
			return false, "Bad request"
		end
		return ShopService.RedeemCode(player, code)
	end)
	bindRemote(Remotes.Functions.Shop_ApplyPaint, function(player, lift, paintId)
		if typeof(lift) ~= "string" or typeof(paintId) ~= "string" then
			return false, "Bad request"
		end
		return ShopService.ApplyPaint(player, lift, paintId)
	end)
	bindRemote(Remotes.Functions.Shop_EquipHorn, function(player, hornId)
		if typeof(hornId) ~= "string" then
			return false, "Bad request"
		end
		return ShopService.EquipHorn(player, hornId)
	end)
	-- Not through bindRemote: honking has its own cooldown and shouldn't eat the shared rate limit
	Remotes.GetFunction(Remotes.Functions.Drive_Horn).OnServerInvoke = function(player)
		return ShopService.Honk(player)
	end
	bindRemote(Remotes.Functions.Shop_Track, function(player, step, key)
		if typeof(step) ~= "string" or not TRACK_STEPS[step] or (key ~= nil and (typeof(key) ~= "string" or #key > 40)) then
			return false, "Bad request"
		end
		AnalyticsService.Shop(player, step, key)
		return true
	end)
end

return ShopService
