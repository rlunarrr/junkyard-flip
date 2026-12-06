--!strict
--[[
  ShopRules
  Purpose:  Pure shop rules shared by server and client: which passes a player has (bundle
            included), extra lifts, the paid sell multiplier (Cash Rush x VIP, capped at 2x),
            Cash Rush time left, Starter Pack visibility, what a product grants, and code checks.
  Doc:      Development guideline, section 12 (Monetization implementation), business plan
            "Monetization"
  Uses:     Config/Shop, Config/Audio (horn sounds)
  Used by:  ShopService (grants), VehicleService (sell multiplier), BuildRules callers (lift cap),
            ClientStateService, ShopController, Tests/ShopTests
  Notes:    No Instances and no yields except the two *Now helpers, which read Workspace
            attributes set by ShopService (CashRushEndsAt in server time, CashRushBuyer).
]]

local Shop = require(script.Parent.Config.Shop)
local Audio = require(script.Parent.Config.Audio)

local ShopRules = {}

export type Grant = {
	Cash: number,
	GoldenPile: number,
	Paint: string?, -- cosmetic to add
	Horn: string?, -- horn to add (also a PlayerData.Cosmetics key)
	CashRushSeconds: number,
	StarterPack: boolean, -- set StarterPackBought
	Message: string,
}

-- passes: PlayerData.Passes (or the client's copy). A pass also counts when a bundle includes it.
function ShopRules.HasPass(passes: { [string]: boolean }?, key: string): boolean
	if not passes then
		return false
	end
	if passes[key] then
		return true
	end
	for _, pass in Shop.Passes do
		if passes[pass.Key] and pass.Includes and table.find(pass.Includes, key) then
			return true
		end
	end
	return false
end

function ShopRules.ExtraLifts(passes: { [string]: boolean }?): number
	return if ShopRules.HasPass(passes, "BiggerGarage") then Shop.BIGGER_GARAGE_EXTRA_LIFTS else 0
end

-- Paid sell bonus: Cash Rush (server-wide) times VIP, never above PAID_SELL_MULTIPLIER_CAP.
function ShopRules.PaidSellMultiplier(passes: { [string]: boolean }?, cashRushActive: boolean): number
	local multiplier = 1
	if cashRushActive then
		multiplier *= Shop.CASH_RUSH_MULTIPLIER
	end
	if ShopRules.HasPass(passes, "VipLot") then
		multiplier *= Shop.VIP_SELL_BONUS
	end
	return math.min(multiplier, Shop.PAID_SELL_MULTIPLIER_CAP)
end

function ShopRules.CashRushSecondsLeft(endsAt: number?, now: number): number
	if typeof(endsAt) ~= "number" then
		return 0
	end
	return math.max(0, endsAt - now)
end

-- New end time when a Cash Rush is bought: adds to the running one, up to CASH_RUSH_MAX_SECONDS.
function ShopRules.ExtendCashRush(endsAt: number?, now: number, seconds: number): number
	local from = math.max(now, if typeof(endsAt) == "number" then endsAt else now)
	return math.min(from + seconds, now + Shop.CASH_RUSH_MAX_SECONDS)
end

-- Reads the Workspace attributes ShopService keeps (works on server and client).
function ShopRules.CashRushSecondsLeftNow(): number
	local ws = game:GetService("Workspace")
	return ShopRules.CashRushSecondsLeft(ws:GetAttribute("CashRushEndsAt") :: number?, ws:GetServerTimeNow())
end

function ShopRules.CashRushActiveNow(): boolean
	return ShopRules.CashRushSecondsLeftNow() > 0
end

-- firstJoinAt: os.time() of the first join (nil = unknown: treated as new).
function ShopRules.StarterPackVisible(bought: boolean, firstJoinAt: number?, now: number): boolean
	if bought then
		return false
	end
	if typeof(firstJoinAt) ~= "number" or firstJoinAt <= 0 then
		return true
	end
	return now - firstJoinAt < Shop.STARTER_PACK_WINDOW_SECONDS
end

-- What a developer product gives. ownedPaints: PlayerData.Cosmetics. nil = unknown product.
function ShopRules.PlanGrant(productKey: string, ownedPaints: { [string]: boolean }): Grant?
	local product = Shop.ProductByKey[productKey]
	if not product then
		return nil
	end
	local grant: Grant = {
		Cash = 0,
		GoldenPile = 0,
		Paint = nil,
		Horn = nil,
		CashRushSeconds = 0,
		StarterPack = false,
		Message = "",
	}
	if product.Kind == "StarterPack" then
		grant.Cash = Shop.STARTER_PACK_CASH
		grant.GoldenPile = Shop.STARTER_PACK_GOLDEN_TICKETS
		grant.StarterPack = true
		if not ownedPaints[Shop.STARTER_PACK_PAINT] then
			grant.Paint = Shop.STARTER_PACK_PAINT
		end
		grant.Message = `Starter Pack: +${Shop.STARTER_PACK_CASH} and {Shop.STARTER_PACK_GOLDEN_TICKETS} Golden Pile tickets!`
	elseif product.Kind == "CashRush" then
		grant.CashRushSeconds = Shop.CASH_RUSH_SECONDS
		grant.Message = "Cash Rush! 2x sell prices for everyone"
	elseif product.Kind == "Horn" then
		local hornId = product.HornId :: string
		if ownedPaints[hornId] then
			grant.GoldenPile = Shop.DUPLICATE_PAINT_GOLDEN_TICKETS
			grant.Message = `You already own {product.Name}: here's a Golden Pile ticket instead`
		else
			grant.Horn = hornId
			grant.Message = `Unlocked {product.Name}! Equip it in the Shop, honk with H`
		end
	elseif product.Kind == "Paint" then
		local paintId = product.PaintId :: string
		if ownedPaints[paintId] then
			-- Never grant nothing (plan 12.2 rule 4): a duplicate paint becomes a ticket.
			grant.GoldenPile = Shop.DUPLICATE_PAINT_GOLDEN_TICKETS
			grant.Message = `You already own {product.Name}: here's a Golden Pile ticket instead`
		else
			grant.Paint = paintId
			grant.Message = `Unlocked {product.Name}! Paint any project car from the Shop`
		end
	else
		return nil
	end
	return grant
end

-- nil when the code can be redeemed, otherwise the reason. code must already be upper case.
function ShopRules.CheckCode(code: string, redeemed: { [string]: boolean }, now: number): string?
	local entry = Shop.Codes[code]
	if not entry then
		return "That code doesn't exist"
	end
	if redeemed[code] then
		return "You already used that code"
	end
	if entry.ExpiresAt and now > entry.ExpiresAt then
		return "That code has expired"
	end
	return nil
end

-- Normalises what a player typed: trims spaces, upper case, max 20 characters.
function ShopRules.NormaliseCode(raw: string): string
	local trimmed = string.gsub(raw, "%s", "")
	return string.upper(string.sub(trimmed, 1, 20))
end

-- Paints the player may put on a car from the shop: premium paints they own.
function ShopRules.CanUsePaint(ownedPaints: { [string]: boolean }, paintId: string): string?
	if not Shop.PaintById[paintId] then
		return "Unknown paint"
	end
	if not ownedPaints[paintId] then
		return "Unlock this paint in the Shop first"
	end
	return nil
end

-- Horns ------------------------------------------------------------------------------------------

-- True when the horn's Config/Audio slot has a sound (otherwise the shop hides it).
function ShopRules.HornHasSound(hornId: string): boolean
	local horn = Shop.HornById[hornId]
	local slot = horn and Audio.Slots[horn.Slot]
	return slot ~= nil and slot.Id ~= nil
end

function ShopRules.OwnsHorn(owned: { [string]: boolean }, hornId: string): boolean
	local horn = Shop.HornById[hornId]
	return horn ~= nil and (horn.Price == nil or owned[hornId] == true)
end

-- nil when the player may equip the horn, otherwise the reason.
function ShopRules.CanEquipHorn(owned: { [string]: boolean }, hornId: string): string?
	if not Shop.HornById[hornId] then
		return "Unknown horn"
	end
	if not ShopRules.OwnsHorn(owned, hornId) then
		return "Unlock this horn in the Shop first"
	end
	if not ShopRules.HornHasSound(hornId) then
		return "That horn has no sound yet"
	end
	return nil
end

-- The horn that actually plays: the equipped one if it's owned and has a sound, else the free
-- default, else nil (no horn sounds filled in yet).
function ShopRules.ResolveHorn(equipped: string?, owned: { [string]: boolean }): string?
	if equipped and ShopRules.CanEquipHorn(owned, equipped) == nil then
		return equipped
	end
	if ShopRules.CanEquipHorn(owned, Shop.DEFAULT_HORN) == nil then
		return Shop.DEFAULT_HORN
	end
	return nil
end

return ShopRules
