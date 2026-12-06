--!strict
--[[
  Types
  Purpose:  Shared Luau types for saved data, client state and price breakdowns.
  Doc:      Development guideline, section 3 (Player data shape)
  Uses:     nothing
  Used by:  Most services and controllers
]]

export type PartInstance = {
	ItemId: string,
	Rarity: number,
	Condition: number, -- 0.30 - 1.00
	HiddenFault: boolean,
}

export type Project = {
	VehicleId: string,
	Sockets: { [string]: string }, -- [socket] = part uid
	Paint: string?, -- Config/Tools paint colour id; cosmetic only
}

-- Set on the INVITEE's data (section 6.3). ReferredBy = 0 means not invited.
export type Referral = {
	ReferredBy: number,
	PlaySeconds: number,
	Done: boolean,
}

-- Robux purchase counters (DataSchema.CountPurchase), for the "share of players who buy" metric
export type PurchaseStats = {
	Count: number,
	RobuxSpent: number,
	FirstAt: number, -- os.time(), 0 = never bought
	LastAt: number,
	ByProduct: { [string]: number }, -- [product key] = times bought
}

-- Lifetime counters (DataService and AnalyticsService keep them)
export type PlayerStats = {
	FirstJoinAt: number, -- os.time() of the first session
	LastJoinAt: number,
	Sessions: number,
	PlaySeconds: number,
	VehiclesSold: number,
	InvitesSent: number,
	HaulsDelivered: number,
	LegendariesFound: number,
}

export type PlayerData = {
	DataVersion: number,
	Cash: number,
	LifetimeEarned: number,
	GarageLevel: number,
	TowTruckTier: number,
	ZonesUnlocked: { string },
	Plot: { ActiveLayout: number, Layouts: { any } },
	BuildInventory: { [string]: number },
	Inventory: { [string]: PartInstance }, -- [uid] = part (fitted parts stay here too)
	Projects: { [string]: Project }, -- [lift number as string] = project
	KeptVehicles: { [string]: any },
	Repairs: { [string]: number },
	Collection: { [string]: boolean },
	Passes: { [string]: boolean }, -- cache of owned game passes; ShopService re-checks on join
	PurchaseIds: { string }, -- newest processed receipt ids (DataSchema.MAX_PURCHASE_IDS)
	StarterPackBought: boolean,
	Cosmetics: { [string]: boolean }, -- [cosmetic id] = owned (Robux paints, wraps, horns)
	EquippedHorn: string, -- Config/Shop.Horns id (ShopRules.ResolveHorn picks a playable one)
	RedeemedCodes: { [string]: boolean }, -- [CODE] = used (shop Codes tab)
	Purchases: PurchaseStats,
	Tickets: { GoldenPile: number, BarnFindKey: number },
	ReferralRewardsThisWeek: number, -- inviter rewards given this week (section 6.3 cap)
	ReferralWeekStart: number, -- week index (Lib/Referral.WeekIndex) the count above belongs to
	Referral: Referral, -- this player's own invite, if they were invited
	Vouchers: { [string]: number }, -- [voucher id] = uses left (invitee: Flatbed 50% off)
	RebirthCount: number,
	Settings: { Music: number, Sfx: number },
	Onboarding: { GuaranteedSearchesLeft: number, FunnelDone: { [string]: boolean } }, -- Onboarding funnel steps already logged
	Stats: PlayerStats,
}

export type PriceBreakdown = {
	Base: number,
	PartScore: number, -- average over all sockets (empty = 0)
	SetBonus: number,
	Demand: number,
	CrewBoost: number,
	Paid: number, -- Robux sell bonus: Cash Rush x VIP Lot, 1 - 2 (ShopRules.PaidSellMultiplier)
	Total: number,
	Complete: boolean,
	MissingSockets: { string },
}

-- What the server sends to ONE client about that client only (section 13: no private data of others)
export type ClientPart = PartInstance & {
	Uid: string,
	FittedTo: string?,
	ScrapValue: number?,
	RepairCost: number?, -- set only when the player can repair this part right now (bench owned, under 60%)
}

export type ClientProject = {
	Lift: string,
	VehicleId: string,
	Sockets: { [string]: string },
	Price: PriceBreakdown,
	Paint: string?,
}

-- One row in the Upgrades panel: garage level, tow truck or tool.
export type ShopOffer = {
	Kind: string, -- "Garage" | "TowTruck" | "Tool"
	Id: string, -- "garage_lv3", tow truck id or tool id
	Name: string,
	Cost: number,
	Unlocks: string,
	Status: string, -- "Owned" | "Available" | "Locked"
	LockedReason: string?,
}

export type ClientState = {
	Cash: number,
	GarageLevel: number,
	NextUpgradeCost: number?, -- nil when at MAX_GARAGE_LEVEL
	TowTruckTier: number,
	CanPaint: boolean, -- owns the paint booth
	Offers: { ShopOffer },
	StorageUsed: number,
	StorageCap: number,
	Parts: { ClientPart },
	Projects: { ClientProject },
	Onboarding: string?, -- "Search" | "Fit" | "Sell" until the first sale, then nil
	GameVersion: string,
	Crew: ClientCrew,
	GoldenPileTickets: number,
	GoldenPileArmed: boolean, -- the next pile search uses a ticket
	FlatbedVoucher: boolean, -- invitee reward still unused
	Shop: ClientShop,
}

-- Shop screen state (section 12). Cash Rush is server-wide: Workspace attributes, not here.
export type ClientShop = {
	Passes: { [string]: boolean }, -- every pass the player has, bundle contents included
	OwnedPaints: { [string]: boolean }, -- premium paints (Config/Shop.PremiumPaints)
	StarterPackVisible: boolean, -- not bought and inside the first 24 hours
	FirstSaleDone: boolean, -- the Starter Pack card never pops up before the first sale
	DataSafe: boolean, -- false: profile is in read-only fallback, purchases are blocked
	EquippedHorn: string?, -- the horn that plays (nil until horn sounds are filled in)
}

-- Crew Boost for the HUD badge and crew panel (section 6.1, 10.3)
export type ClientCrew = {
	Boost: number, -- 1.0 - 1.4
	NextFriendAdds: number, -- 0.1, or 0 at the cap
	Friends: { { UserId: number, Name: string } }, -- Roblox friends in this server
}

-- Heavy Haul status, sent to every player (section 6.2: solo players see it too)
export type HaulStatus = {
	Active: boolean,
	TypeName: string?,
	Phase: string?, -- "Waiting" | "Towing"
	Position: Vector3?,
	Hooked: { string }, -- display names in hook order
	HooksNeeded: number,
	Destination: string?, -- display name of the garage owner
}

-- Drag strip messages to the racer (DragStripService -> DriveController)
export type DragUpdate = {
	State: string, -- "Staging" | "Countdown" | "Racing" | "Finished" | "Fouled" | "Aborted" | "Left"
	Lane: number,
	Amber: number, -- lit amber lights (0-3)
	Time: number?, -- seconds, Finished only
	TrapSpeed: number?, -- studs/s at the finish line
	Best: number?, -- this player's best for this vehicle model this session
	Counted: boolean?, -- false if the server rejected the time (section 13)
	Message: string?,
}

return {}
