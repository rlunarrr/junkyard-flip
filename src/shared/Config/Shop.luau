--!strict
--[[
  Config/Shop
  Purpose:  Every Robux item: game passes, developer products, premium paints, the Starter Pack,
            Cash Rush, pass perks and shop codes. Prices are the plan's (Monetization section).
  Doc:      Business plan "Monetization"; Development guideline, section 12 (Monetization
            implementation), 10.3 (Shop screen)
  Uses:     nothing
  Used by:  ShopRules, ShopService, ShopController, Config/Tools (premium paints), Tests/ShopTests
  Notes:    IDS ARE PLACEHOLDERS (0). Create each pass and product on the Creator Dashboard
            (see SHOP_SETUP in src/docs/SYSTEM_MAP.txt, "SHOP"), then paste its id here. While an
            id is 0 the item still shows in the shop; in Studio, STUDIO_FAKE_PURCHASES runs the
            purchase through the real receipt code with a fake receipt, and in a live server
            the buy button says "Coming soon".
            Rules (plan 12.3): nothing random is sold, and paid sell bonuses never go above 2x
            in total (PAID_SELL_MULTIPLIER_CAP).
]]

export type Pass = {
	Key: string, -- saved in PlayerData.Passes[Key]; never rename
	Id: number, -- game pass id from the Creator Dashboard (0 = not created yet)
	Name: string,
	Price: number, -- Robux, set on the dashboard; shown here only for the shop card and checks
	Benefit: string, -- one line for the shop card
	Icon: string, -- emoji placeholder until the icon set exists
	Includes: { string }?, -- other pass keys this pass also gives (Garage Bundle)
	Order: number,
}

export type Product = {
	Key: string, -- product key used in receipts, analytics and PlayerData.Purchases.ByProduct
	Id: number, -- developer product id (0 = not created yet)
	Name: string,
	Price: number,
	Benefit: string,
	Icon: string,
	Kind: string, -- "StarterPack" | "CashRush" | "Paint" | "Horn"
	Tab: string, -- "Boosts" | "Cosmetics"
	PaintId: string?, -- Kind "Paint"
	HornId: string?, -- Kind "Horn"
	Order: number,
}

export type PremiumPaint = {
	Id: string, -- PlayerData.Cosmetics key and Project.Paint value; never rename
	Name: string,
	Color: Color3,
	Material: Enum.Material?, -- finish applied to body panels (Role = "Paint")
	Reflectance: number?,
	Price: number?, -- Robux; nil = not sold on its own (Starter Pack / Garage Bundle exclusive)
	ProductId: number, -- developer product id (0 = not created yet; unused when Price is nil)
	Source: string?, -- shown when not for sale: where it comes from
}

-- ===== Game passes (plan: Monetization table) =====
-- stylua: ignore
local Passes: { Pass } = {
	{ Key = "BiggerGarage",    Id = 0, Name = "Bigger Garage",    Price = 149,  Order = 1, Icon = "🏗",
	  Benefit = "+1 lift above your garage level's cap: one more car at once" },
	{ Key = "AutoSearchDrone", Id = 0, Name = "Auto-Search Drone", Price = 299, Order = 2, Icon = "🛸",
	  Benefit = "A drone searches a scrap pile for you every 90 s, wherever you are" },
	{ Key = "VipLot",          Id = 0, Name = "VIP Lot",          Price = 499,  Order = 3, Icon = "⭐",
	  Benefit = "Your sold cars shown on the VIP Lot by spawn, [VIP] chat tag, +10% sell price" },
	{ Key = "GarageBundle",    Id = 0, Name = "Garage Bundle",    Price = 1299, Order = 4, Icon = "🎁",
	  Benefit = "All three passes above + the exclusive Black Gold paint",
	  Includes = { "BiggerGarage", "AutoSearchDrone", "VipLot" } },
}

-- ===== Premium paints (plan: "Paint, wraps, neon, horns", 25-150 Robux) =====
-- Wraps and horns need art and sounds; they come with the art pass. Cash colours (no Robux) are
-- in Config/Tools.PaintColours and need the paint booth; premium paints are applied from the shop
-- to any project car, booth or not, and stay owned forever.
-- stylua: ignore
local PremiumPaints: { PremiumPaint } = {
	{ Id = "paint_candy_red",     Name = "Candy Apple",     Color = Color3.fromRGB(190, 15, 35),   Material = Enum.Material.SmoothPlastic, Reflectance = 0.15, Price = 25,  ProductId = 0 },
	{ Id = "paint_midnight",      Name = "Midnight Purple", Color = Color3.fromRGB(60, 25, 95),    Material = Enum.Material.SmoothPlastic, Reflectance = 0.2,  Price = 49,  ProductId = 0 },
	{ Id = "paint_pearl",         Name = "Pearl White",     Color = Color3.fromRGB(245, 240, 230), Material = Enum.Material.SmoothPlastic, Reflectance = 0.25, Price = 49,  ProductId = 0 },
	{ Id = "paint_chrome",        Name = "Chrome",          Color = Color3.fromRGB(200, 205, 215), Material = Enum.Material.Foil,          Reflectance = 0.4,  Price = 99,  ProductId = 0 },
	{ Id = "paint_neon_lime",     Name = "Neon Lime",       Color = Color3.fromRGB(150, 255, 40),  Material = Enum.Material.Neon,                              Price = 149, ProductId = 0 },
	{ Id = "paint_neon_pink",     Name = "Neon Pink",       Color = Color3.fromRGB(255, 60, 180),  Material = Enum.Material.Neon,                              Price = 149, ProductId = 0 },
	-- Not sold on their own:
	{ Id = "paint_rust_orange",   Name = "Rust Orange",     Color = Color3.fromRGB(205, 95, 30),   Material = Enum.Material.SmoothPlastic, Reflectance = 0.1,  ProductId = 0, Source = "Starter Pack" },
	{ Id = "paint_black_gold",    Name = "Black Gold",      Color = Color3.fromRGB(30, 26, 18),    Material = Enum.Material.Foil,          Reflectance = 0.3,  ProductId = 0, Source = "Garage Bundle" },
}

-- ===== Horns (plan: "Paint, wraps, neon, horns") =====
-- Sounds come from Config/Audio slots (the owner fills their ids with tools/studio/find_audio.luau).
-- A horn whose slot has no Id is hidden in the shop and can't be bought or honked.
-- The Classic horn is free for everyone; the others are developer products.
export type Horn = {
	Id: string, -- PlayerData.Cosmetics key and PlayerData.EquippedHorn value; never rename
	Slot: string, -- Config/Audio.Slots key
	Name: string,
	Price: number?, -- Robux; nil = free
	ProductId: number, -- developer product id (0 = not created yet)
}

-- stylua: ignore
local Horns: { Horn } = {
	{ Id = "horn_classic", Slot = "HornClassic", Name = "Classic Horn",                ProductId = 0 },
	{ Id = "horn_toy",     Slot = "HornToy",     Name = "Clown Horn",   Price = 25,   ProductId = 0 },
	{ Id = "horn_truck",   Slot = "HornTruck",   Name = "Air Horn",     Price = 49,   ProductId = 0 },
	{ Id = "horn_retro",   Slot = "HornRetro",   Name = "Ahooga Horn",  Price = 75,   ProductId = 0 },
}
local HornById: { [string]: Horn } = {}
for _, horn in Horns do
	HornById[horn.Id] = horn
end

local PaintById: { [string]: PremiumPaint } = {}
for _, paint in PremiumPaints do
	PaintById[paint.Id] = paint
end

-- ===== Developer products =====
-- stylua: ignore
local Products: { Product } = {
	{ Key = "StarterPack", Id = 0, Name = "Starter Pack", Price = 99, Kind = "StarterPack", Tab = "Boosts", Order = 1, Icon = "📦",
	  Benefit = "$1,000 cash, 2 Golden Pile tickets and the Rust Orange paint. Once per player" },
	{ Key = "CashRush",    Id = 0, Name = "Cash Rush",    Price = 79, Kind = "CashRush",    Tab = "Boosts", Order = 2, Icon = "💸",
	  Benefit = "2x sell prices for EVERYONE in the server for 15 min. Your name is announced" },
}
for index, paint in PremiumPaints do
	if paint.Price then
		table.insert(Products, {
			Key = `Paint_{paint.Id}`,
			Id = paint.ProductId,
			Name = paint.Name,
			Price = paint.Price,
			Kind = "Paint",
			Tab = "Cosmetics",
			PaintId = paint.Id,
			Order = 10 + index,
			Icon = "🎨",
			Benefit = "Premium paint for any project car. Yours forever",
		})
	end
end

for index, horn in Horns do
	if horn.Price then
		table.insert(Products, {
			Key = `Horn_{horn.Id}`,
			Id = horn.ProductId,
			Name = horn.Name,
			Price = horn.Price,
			Kind = "Horn",
			Tab = "Cosmetics",
			HornId = horn.Id,
			Order = 50 + index,
			Icon = "📯",
			Benefit = "A horn everyone hears when you honk (H). Yours forever",
		})
	end
end

local PassByKey: { [string]: Pass } = {}
local PassById: { [number]: Pass } = {}
for _, pass in Passes do
	PassByKey[pass.Key] = pass
	if pass.Id ~= 0 then
		PassById[pass.Id] = pass
	end
end
local ProductByKey: { [string]: Product } = {}
local ProductById: { [number]: Product } = {}
for _, product in Products do
	ProductByKey[product.Key] = product
	if product.Id ~= 0 then
		ProductById[product.Id] = product
	end
end

return {
	Passes = Passes,
	PassByKey = PassByKey,
	PassById = PassById,
	Products = Products,
	ProductByKey = ProductByKey,
	ProductById = ProductById,
	PremiumPaints = PremiumPaints,
	PaintById = PaintById,
	Horns = Horns,
	HornById = HornById,
	DEFAULT_HORN = "horn_classic",
	HORN_COOLDOWN = 1, -- seconds between honks
	HORN_MAX_DISTANCE = 220, -- studs: how far other players hear it

	-- Starter Pack (shown in the first 24 hours, one per player). Contents are a GUESS: small
	-- enough not to skip the early game (Garage Lv 2 is $750, first sale ~$420).
	STARTER_PACK_WINDOW_SECONDS = 24 * 60 * 60,
	STARTER_PACK_CASH = 1000,
	STARTER_PACK_GOLDEN_TICKETS = 2,
	STARTER_PACK_PAINT = "paint_rust_orange",
	-- The offer card pops up once per session, this many seconds after the first sale (never
	-- before: the first 60 seconds are for the game). Plan 12.3: the only shop pop-up allowed.
	STARTER_PACK_POPUP_AFTER_FIRST_SALE = 20,

	-- Cash Rush: fixed 2x sell prices for the whole server (not luck: plan 12.3). A Cash Rush
	-- bought while one is running adds its time (multiplier never stacks).
	CASH_RUSH_SECONDS = 15 * 60,
	CASH_RUSH_MULTIPLIER = 2,
	CASH_RUSH_MAX_SECONDS = 60 * 60, -- most time that can be queued at once

	-- VIP Lot: small sell bonus (GUESS for "small"), display pads by the spawn
	VIP_SELL_BONUS = 1.10,
	VIP_LOT_PADS = 4,
	VIP_LOT_SHOW_SECONDS = 10 * 60, -- a sold car stays on the lot this long, or until replaced
	VIP_CHAT_TAG = "[VIP]",

	-- Plan "Avoid": pay-to-win cash multipliers above about 2x. Cash Rush x VIP is clamped here.
	PAID_SELL_MULTIPLIER_CAP = 2,

	-- Auto-Search Drone: one normal pile roll (no tickets) every DRONE_INTERVAL seconds while the
	-- owner is in the game and has free storage. GUESS: a player searching by hand finds a part
	-- every ~10-20 s, so the drone is a slow helper, not a replacement.
	DRONE_INTERVAL = 90,

	-- Garage Bundle exclusive paint (not sold on its own)
	BUNDLE_PAINT = "paint_black_gold",

	-- Bigger Garage: lifts above the garage level's cap
	BIGGER_GARAGE_EXTRA_LIFTS = 1,

	-- Bought a paint you already own (bought on the game page, or two prompts at once):
	-- you get this instead, so a receipt is never granted for nothing (plan 12.2 rule 4).
	DUPLICATE_PAINT_GOLDEN_TICKETS = 1,

	-- Shop "Codes" tab (plan 10.3). One use per player; upper case. Cash only, small amounts.
	-- stylua: ignore
	Codes = {
		JUNKYARD = { Cash = 250, Message = "Welcome to the junkyard! +$250" },
	} :: { [string]: { Cash: number, Message: string, ExpiresAt: number? } },

	-- Studio only: when an id is 0, buying runs a FAKE receipt through ProcessReceipt (same
	-- grant code, same duplicate check) so the shop can be tested without the dashboard.
	-- Never active in a live server.
	STUDIO_FAKE_PURCHASES = true,
	-- Studio only: pretend the local test player owns these passes (e.g. { "GarageBundle" }).
	STUDIO_OWNED_PASSES = {} :: { string },
}
