--!strict
--[[
  DataSchema
  Purpose:  The saved player data shape: the template for new profiles, versioned migrations for
            old profiles, a repair pass that fixes impossible values before any service sees them,
            and the capped purchase id log used for developer product receipts. Pure: no
            ProfileStore, no players, so Tests/DataTests can run it offline.
  Doc:      Development guideline, section 3 (Saving, Player data shape), 12.2 (receipts)
  Uses:     Config/Economy, Config/Rarities, Types
  Used by:  DataService, Tests/DataTests
  Notes:    Changing the data shape? 1) add the field to Template, 2) bump VERSION, 3) add
            MIGRATIONS[old version] that upgrades an old table in place, 4) add a case to
            Tests/DataTests. Never rename or delete a field without a migration. Never store
            Instances (section 3 rule 4).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Economy = require(ReplicatedStorage.Shared.Config.Economy)
local Rarities = require(ReplicatedStorage.Shared.Config.Rarities)
local Types = require(ReplicatedStorage.Shared.Types)

local DataSchema = {}

-- Version 1: the plan's section 3 shape (graybox, Mock store only).
-- Version 2: live saving. Adds Stats, Purchases, Cosmetics, RedeemedCodes,
--            Onboarding.FunnelDone, caps PurchaseIds at MAX_PURCHASE_IDS and stores them as strings.
DataSchema.VERSION = 2

-- ProfileStore's devproducts pattern keeps the newest 100 processed receipts.
DataSchema.MAX_PURCHASE_IDS = 100

function DataSchema.Template(): Types.PlayerData
	return {
		DataVersion = DataSchema.VERSION,
		Cash = Economy.STARTING_CASH,
		LifetimeEarned = 0,
		GarageLevel = 1,
		TowTruckTier = 1,
		ZonesUnlocked = { "Scrapyard" },
		Plot = { ActiveLayout = 1, Layouts = {} },
		BuildInventory = {},
		Inventory = {},
		Projects = {},
		KeptVehicles = {},
		Repairs = {},
		Collection = {},
		-- Purchases (section 12). Passes is a cache: ShopService re-checks MarketplaceService on join.
		Passes = {},
		PurchaseIds = {},
		StarterPackBought = false,
		Cosmetics = {},
		EquippedHorn = "horn_classic", -- Config/Shop.Horns id; Reconcile adds it to older profiles
		RedeemedCodes = {},
		Purchases = { Count = 0, RobuxSpent = 0, FirstAt = 0, LastAt = 0, ByProduct = {} },
		-- Crew and invite rewards (section 6.3)
		Tickets = { GoldenPile = 0, BarnFindKey = 0 },
		ReferralRewardsThisWeek = 0,
		ReferralWeekStart = 0,
		Referral = { ReferredBy = 0, PlaySeconds = 0, Done = false },
		Vouchers = {},
		RebirthCount = 0,
		Settings = { Music = 0.6, Sfx = 0.8 },
		Onboarding = { GuaranteedSearchesLeft = Economy.GUARANTEED_FIRST_SEARCHES, FunnelDone = {} },
		-- Lifetime counters for analytics and support (section 15.1)
		Stats = {
			FirstJoinAt = 0, -- os.time() of the first session; Starter Pack 24 h window
			LastJoinAt = 0,
			Sessions = 0,
			PlaySeconds = 0,
			VehiclesSold = 0,
			InvitesSent = 0,
			HaulsDelivered = 0,
			LegendariesFound = 0,
		},
	}
end

-- [fromVersion] = function(data) that upgrades data from fromVersion to fromVersion + 1, in place.
-- Missing fields are filled from the template afterwards (Reconcile), so a migration only has to
-- move, convert or clean up existing values.
local MIGRATIONS: { [number]: (any) -> () } = {
	[1] = function(data: any)
		-- PurchaseIds was an unbounded list that may hold numbers; keep the newest 100 as strings.
		local ids = {}
		if typeof(data.PurchaseIds) == "table" then
			for _, id in data.PurchaseIds do
				if typeof(id) == "string" or typeof(id) == "number" then
					table.insert(ids, tostring(id))
				end
			end
		end
		while #ids > DataSchema.MAX_PURCHASE_IDS do
			table.remove(ids, 1)
		end
		data.PurchaseIds = ids
		-- Version 1 players already went through onboarding as far as their first sale shows.
		data.Onboarding = if typeof(data.Onboarding) == "table" then data.Onboarding else {}
		-- so the Onboarding funnel (new players only) isn't polluted by them.
		if data.Onboarding.FunnelDone == nil then
			local done = { Joined = true }
			if typeof(data.LifetimeEarned) == "number" and data.LifetimeEarned > 0 then
				done.FirstPileSearched = true
				done.FirstPartFitted = true
				done.FirstVehicleSold = true
			end
			data.Onboarding.FunnelDone = done
		end
	end,
}

-- Fills every missing key from the template, recursively, without touching existing values.
-- (ProfileStore's Reconcile does the same; this copy keeps migrations testable offline.)
function DataSchema.Reconcile(data: any, template: any)
	for key, value in template do
		if data[key] == nil then
			if typeof(value) == "table" then
				local copy = {} -- deep copy, so profiles never share a default table
				for k, v in value do
					copy[k] = v
				end
				for k, v in value do
					if typeof(v) == "table" then
						copy[k] = {}
						DataSchema.Reconcile(copy[k], v)
					end
				end
				data[key] = copy
			else
				data[key] = value
			end
		elseif typeof(value) == "table" and typeof(data[key]) == "table" and next(value) ~= nil then
			-- Only recurse into record-like tables (non-empty template), never into maps like Inventory
			local isArray = value[1] ~= nil
			if not isArray then
				DataSchema.Reconcile(data[key], value)
			end
		end
	end
end

-- Upgrades data to VERSION. Returns false and a reason when the data can't be used by this server:
-- a newer DataVersion (an updated server saved it; this old server must not write it back) or a
-- missing migration step.
function DataSchema.Migrate(data: any): (boolean, string?)
	local version = data.DataVersion
	if typeof(version) ~= "number" then
		version = 1
	end
	if version > DataSchema.VERSION then
		return false, `data version {version} is newer than this server ({DataSchema.VERSION})`
	end
	while version < DataSchema.VERSION do
		local step = MIGRATIONS[version]
		if not step then
			return false, `missing migration from version {version}`
		end
		step(data)
		version += 1
		data.DataVersion = version
	end
	return true, nil
end

local function isCount(value: any): boolean
	return typeof(value) == "number" and value == value and value >= 0 and value < math.huge
end

local function fixCount(holder: any, key: string, fixes: { string }, label: string, minimum: number?)
	local value = holder[key]
	local low = minimum or 0
	if not isCount(value) or value < low then
		holder[key] = low
		table.insert(fixes, label)
	elseif value ~= math.floor(value) then
		holder[key] = math.floor(value)
	end
end

-- Repairs impossible values so one bad save can't crash a service or brick a profile. Returns the
-- list of fixed fields (empty when the data was fine). Called on every load, after Migrate.
function DataSchema.Repair(data: Types.PlayerData): { string }
	local fixes: { string } = {}
	local d = data :: any
	fixCount(d, "Cash", fixes, "Cash")
	fixCount(d, "LifetimeEarned", fixes, "LifetimeEarned")
	fixCount(d, "GarageLevel", fixes, "GarageLevel", 1)
	if d.GarageLevel > Economy.MAX_GARAGE_LEVEL then
		d.GarageLevel = Economy.MAX_GARAGE_LEVEL
		table.insert(fixes, "GarageLevel")
	end
	fixCount(d, "TowTruckTier", fixes, "TowTruckTier", 1)
	fixCount(d, "RebirthCount", fixes, "RebirthCount")
	fixCount(d.Tickets, "GoldenPile", fixes, "Tickets.GoldenPile")
	fixCount(d.Tickets, "BarnFindKey", fixes, "Tickets.BarnFindKey")

	-- Parts: drop entries that aren't valid part tables
	local maxRarity = #Rarities.List
	for uid, part in d.Inventory do
		local ok = typeof(uid) == "string"
			and typeof(part) == "table"
			and typeof(part.ItemId) == "string"
			and typeof(part.Rarity) == "number"
			and part.Rarity >= 1
			and part.Rarity <= maxRarity
			and typeof(part.Condition) == "number"
			and part.Condition == part.Condition
		if not ok then
			d.Inventory[uid] = nil
			table.insert(fixes, `Inventory.{uid}`)
		else
			part.Condition = math.clamp(part.Condition, 0, 1)
			if typeof(part.HiddenFault) ~= "boolean" then
				part.HiddenFault = false
			end
		end
	end

	-- Projects: a socket must point at an owned part, and one part can't sit in two sockets
	local used: { [string]: boolean } = {}
	for lift, project in d.Projects do
		if typeof(project) ~= "table" or typeof(project.VehicleId) ~= "string" then
			d.Projects[lift] = nil
			table.insert(fixes, `Projects.{lift}`)
			continue
		end
		if typeof(project.Sockets) ~= "table" then
			project.Sockets = {}
		end
		for socket, uid in project.Sockets do
			if typeof(uid) ~= "string" or d.Inventory[uid] == nil or used[uid] then
				project.Sockets[socket] = nil
				table.insert(fixes, `Projects.{lift}.{socket}`)
			else
				used[uid] = true
			end
		end
	end

	-- Repair timers for parts that no longer exist
	for uid in d.Repairs do
		if d.Inventory[uid] == nil then
			d.Repairs[uid] = nil
		end
	end

	-- Build inventory counts
	for pieceId, count in d.BuildInventory do
		if not isCount(count) or count == 0 then
			d.BuildInventory[pieceId] = nil
			if count ~= 0 then
				table.insert(fixes, `BuildInventory.{pieceId}`)
			end
		end
	end

	if typeof(d.Plot.Layouts) ~= "table" then
		d.Plot.Layouts = {}
		table.insert(fixes, "Plot.Layouts")
	end
	if typeof(d.Plot.ActiveLayout) ~= "number" or d.Plot.Layouts[d.Plot.ActiveLayout] == nil then
		d.Plot.ActiveLayout = 1
	end
	return fixes
end

function DataSchema.HasPurchaseId(data: Types.PlayerData, purchaseId: string): boolean
	return table.find(data.PurchaseIds, purchaseId) ~= nil
end

-- Adds a processed receipt id, dropping the oldest so the log never passes MAX_PURCHASE_IDS.
function DataSchema.RecordPurchaseId(data: Types.PlayerData, purchaseId: string)
	local ids = data.PurchaseIds
	if table.find(ids, purchaseId) then
		return
	end
	while #ids >= DataSchema.MAX_PURCHASE_IDS do
		table.remove(ids, 1)
	end
	table.insert(ids, purchaseId)
end

-- Purchase counters for the "share of players who buy" metric. Returns true on a first purchase.
function DataSchema.CountPurchase(data: Types.PlayerData, productKey: string, robux: number, now: number): boolean
	local purchases = data.Purchases
	local first = purchases.Count == 0
	purchases.Count += 1
	purchases.RobuxSpent += if isCount(robux) then math.floor(robux) else 0
	if first then
		purchases.FirstAt = now
	end
	purchases.LastAt = now
	purchases.ByProduct[productKey] = (purchases.ByProduct[productKey] or 0) + 1
	return first
end

return DataSchema
