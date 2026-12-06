--!strict
--[[
  ClientStateService
  Purpose:  Sends each player a snapshot of THEIR OWN state whenever it changes, plus toasts.
            The client only displays this; it never decides anything.
  Doc:      Development guideline, section 2 (Rules: server decides everything), section 13
  Uses:     DataService, InventoryService, VehicleService, CrewService, CrewBoost, Progression, ShopRules,
            Config/Tools, Config/Game, Config/Shop
  Used by:  ScavengeService, GarageService (toasts); StateController (client)
  Remotes:  Data_StateChanged, Data_RequestState, UI_Toast
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Items = require(Shared.Config.Items)
local GameConfig = require(Shared.Config.Game)
local Tools = require(Shared.Config.Tools)
local Remotes = require(Shared.Remotes)
local Types = require(Shared.Types)
local RateLimiter = require(script.Parent.Parent.Lib.RateLimiter)
local Progression = require(script.Parent.Parent.Lib.Progression)
local CrewBoost = require(script.Parent.Parent.Lib.CrewBoost)
local Crew = require(Shared.Config.Crew)
local Shop = require(Shared.Config.Shop)
local ShopRules = require(Shared.ShopRules)

local DataService = require(script.Parent.DataService)
local InventoryService = require(script.Parent.InventoryService)
local VehicleService = require(script.Parent.VehicleService)
local CrewService = require(script.Parent.CrewService)

local ClientStateService = {}

local function shopState(player: Player, data: Types.PlayerData): Types.ClientShop
	local passes = {}
	for _, pass in Shop.Passes do
		if ShopRules.HasPass(data.Passes, pass.Key) then
			passes[pass.Key] = true
		end
	end
	return {
		Passes = passes,
		OwnedPaints = table.clone(data.Cosmetics),
		StarterPackVisible = ShopRules.StarterPackVisible(data.StarterPackBought, data.Stats.FirstJoinAt, os.time()),
		FirstSaleDone = data.LifetimeEarned > 0,
		DataSafe = DataService.IsDataSafe(player),
		EquippedHorn = ShopRules.ResolveHorn(data.EquippedHorn, data.Cosmetics),
	}
end

function ClientStateService.Build(player: Player): Types.ClientState?
	local data = DataService.Get(player)
	if not data then
		return nil
	end
	local fitted = InventoryService.GetFittedMap(data)

	local parts: { Types.ClientPart } = {}
	for uid, part in data.Inventory do
		table.insert(parts, {
			Uid = uid,
			ItemId = part.ItemId,
			Rarity = part.Rarity,
			Condition = part.Condition,
			HiddenFault = false, -- never reveal hidden faults to the client
			FittedTo = fitted[uid],
			ScrapValue = InventoryService.GetScrapValue(part),
			RepairCost = (Progression.CheckRepair(data, part)),
		})
	end

	local projects: { Types.ClientProject } = {}
	for _, lift in VehicleService.ActiveLifts(data) do -- projects on picked-up lifts stay hidden
		local project = data.Projects[lift]
		local price = project and VehicleService.GetPrice(player, lift)
		if project and price then
			table.insert(projects, {
				Lift = lift,
				VehicleId = project.VehicleId,
				Sockets = table.clone(project.Sockets),
				Price = price,
				Paint = project.Paint,
			})
		end
	end
	table.sort(projects, function(a, b)
		return (tonumber(a.Lift) or 0) < (tonumber(b.Lift) or 0)
	end)

	-- First-60-seconds guide (section 4.1 step 6): Search -> Fit -> Sell, until the first sale
	local onboarding: string? = nil
	local first = projects[1]
	if data.LifetimeEarned == 0 and first then
		if first.Price.Complete then
			onboarding = "Sell"
		else
			onboarding = "Search"
			for _, socket in first.Price.MissingSockets do
				for _, part in parts do
					local item = Items.ById[part.ItemId]
					if not part.FittedTo and item and item.VehicleId == first.VehicleId and item.Socket == socket then
						onboarding = "Fit"
					end
				end
			end
		end
	end

	local nextLevel = Progression.CheckGarageUpgrade(data)

	return {
		Cash = data.Cash,
		GarageLevel = data.GarageLevel,
		NextUpgradeCost = if nextLevel then nextLevel.Cost else nil,
		TowTruckTier = data.TowTruckTier,
		CanPaint = Progression.HasPlacedTool(data, Tools.PAINT_BOOTH_ID), -- placed, not just bought
		Offers = Progression.Offers(data),
		StorageUsed = InventoryService.GetUsed(player),
		StorageCap = InventoryService.GetCapacity(player),
		Parts = parts,
		Projects = projects,
		Onboarding = onboarding,
		GameVersion = GameConfig.GAME_VERSION,
		Crew = {
			Boost = CrewService.GetBoost(player),
			NextFriendAdds = CrewBoost.NextFriendAdds(#CrewService.GetFriends(player)),
			Friends = CrewService.GetFriends(player),
		},
		GoldenPileTickets = data.Tickets.GoldenPile,
		GoldenPileArmed = player:GetAttribute("GoldenPileArmed") == true,
		FlatbedVoucher = (data.Vouchers[Crew.INVITEE_VOUCHER_ID] or 0) > 0,
		Shop = shopState(player, data),
	}
end

function ClientStateService.Toast(player: Player, message: string)
	Remotes.GetEvent(Remotes.Events.UI_Toast):FireClient(player, message)
end

function ClientStateService.Init() end

function ClientStateService.Start()
	local stateChanged = Remotes.GetEvent(Remotes.Events.Data_StateChanged)
	DataService.OnChanged(function(player)
		local state = ClientStateService.Build(player)
		if state then
			stateChanged:FireClient(player, state)
		end
	end)

	Remotes.GetFunction(Remotes.Functions.Data_RequestState).OnServerInvoke = function(player)
		if not RateLimiter.Allow(player, "Data_RequestState") then
			return nil
		end
		return ClientStateService.Build(player)
	end
end

return ClientStateService
