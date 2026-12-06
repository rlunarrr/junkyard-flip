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
	Passes: { [string]: boolean },
	PurchaseIds: { string },
	StarterPackBought: boolean,
	Tickets: { GoldenPile: number, BarnFindKey: number },
	ReferralRewardsThisWeek: number,
	ReferralWeekStart: number,
	RebirthCount: number,
	Settings: { Music: number, Sfx: number },
	Onboarding: { GuaranteedSearchesLeft: number },
}

export type PriceBreakdown = {
	Base: number,
	PartScore: number, -- average over all sockets (empty = 0)
	SetBonus: number,
	Demand: number,
	CrewBoost: number,
	Total: number,
	Complete: boolean,
	MissingSockets: { string },
}

-- What the server sends to ONE client about that client only (section 13: no private data of others)
export type ClientPart = PartInstance & { Uid: string, FittedTo: string? }

export type ClientProject = {
	Lift: string,
	VehicleId: string,
	Sockets: { [string]: string },
	Price: PriceBreakdown,
}

export type ClientState = {
	Cash: number,
	GarageLevel: number,
	NextUpgradeCost: number?, -- nil when at the graybox max
	StorageUsed: number,
	StorageCap: number,
	Parts: { ClientPart },
	Projects: { ClientProject },
	GameVersion: string,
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
