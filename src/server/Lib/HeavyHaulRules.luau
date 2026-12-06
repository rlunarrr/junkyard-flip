--!strict
--[[
  HeavyHaulRules
  Purpose:  Pure Heavy Haul rules: hooking tow trucks, the two-player "Secure chains" check,
            escort checks and the loot roll. No Instances, so Tests/CrewTests can drive it.
            HeavyHaulService owns the bus model, prompts and timers.
  Doc:      Development guideline, section 6.2 (Heavy Hauls), 4.1 (Scavenging table)
  Uses:     Config/HeavyHauls, Config/Rarities, LootRoll, Types
  Used by:  HeavyHaulService, Tests/CrewTests
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local HeavyHauls = require(ReplicatedStorage.Shared.Config.HeavyHauls)
local Rarities = require(ReplicatedStorage.Shared.Config.Rarities)
local Types = require(ReplicatedStorage.Shared.Types)
local LootRoll = require(script.Parent.LootRoll)

-- "Waiting" (hooking + securing) -> "Towing" -> "Delivered"
export type Haul = {
	TypeId: string,
	Phase: string,
	Hooks: { number }, -- user ids in hook order; Hooks[1] gets the haul delivered to their garage
	Holding: { [number]: boolean }, -- hooked players holding "Secure chains" right now
	Finished: { [number]: number }, -- when each hooked player last completed the hold (os.clock)
}

local HeavyHaulRules = {}

function HeavyHaulRules.New(typeId: string): Haul
	assert(HeavyHauls.Types[typeId], `Unknown haul type {typeId}`)
	return { TypeId = typeId, Phase = "Waiting", Hooks = {}, Holding = {}, Finished = {} }
end

function HeavyHaulRules.IsHooked(haul: Haul, userId: number): boolean
	return table.find(haul.Hooks, userId) ~= nil
end

function HeavyHaulRules.HooksNeeded(haul: Haul): number
	return HeavyHauls.Types[haul.TypeId].HooksNeeded
end

function HeavyHaulRules.TryHook(haul: Haul, userId: number, towTruckTier: number): (boolean, string?)
	local haulType = HeavyHauls.Types[haul.TypeId]
	if haul.Phase ~= "Waiting" then
		return false, "This haul is already on its way"
	end
	if HeavyHaulRules.IsHooked(haul, userId) then
		return false, "Your tow truck is already hooked up"
	end
	if towTruckTier < haulType.RequiredTowTruckTier then
		return false, "You need a bigger tow truck for this one"
	end
	if #haul.Hooks >= haulType.HooksNeeded then
		return false, "Both tow points are taken"
	end
	table.insert(haul.Hooks, userId)
	return true, nil
end

function HeavyHaulRules.Unhook(haul: Haul, userId: number)
	local index = table.find(haul.Hooks, userId)
	if index then
		table.remove(haul.Hooks, index)
	end
	haul.Holding[userId] = nil
	haul.Finished[userId] = nil
end

function HeavyHaulRules.HoldBegan(haul: Haul, userId: number)
	if HeavyHaulRules.IsHooked(haul, userId) then
		haul.Holding[userId] = true
	end
end

function HeavyHaulRules.HoldEnded(haul: Haul, userId: number)
	haul.Holding[userId] = nil
end

-- Called when `userId` completes the "Secure chains" hold. `distanceToPartner` is the distance in
-- studs to the other hooked player (nil if they have no character). Section 6.2 step 2: both
-- hooked players hold at the same time, within 20 studs. Returns true when the chains lock.
function HeavyHaulRules.TrySecure(
	haul: Haul,
	userId: number,
	now: number,
	distanceToPartner: number?
): (boolean, string?)
	if haul.Phase ~= "Waiting" then
		return false, nil
	end
	if not HeavyHaulRules.IsHooked(haul, userId) then
		return false, "Hook up your tow truck first"
	end
	haul.Finished[userId] = now
	if #haul.Hooks < HeavyHaulRules.HooksNeeded(haul) then
		return false, "Needs 2 players: a friend has to hook up a second tow truck"
	end
	local partner: number? = nil
	for _, other in haul.Hooks do
		if other ~= userId then
			partner = other
		end
	end
	if partner == nil then
		return false, "Needs 2 players"
	end
	local partnerFinished = haul.Finished[partner]
	local together = haul.Holding[partner] == true
		or (partnerFinished ~= nil and now - partnerFinished <= HeavyHauls.SECURE_GRACE_SECONDS)
	if not together then
		return false, "Hold Secure chains at the same time as your partner"
	end
	if distanceToPartner == nil or distanceToPartner > HeavyHauls.SECURE_MAX_DISTANCE then
		return false, `Stand within {HeavyHauls.SECURE_MAX_DISTANCE} studs of your partner`
	end
	haul.Phase = "Towing"
	haul.Holding = {}
	return true, nil
end

-- The player whose garage gets the haul (the first to hook up)
function HeavyHaulRules.Destination(haul: Haul): number?
	return haul.Hooks[1]
end

-- Towing goes on only while every hooked player's truck is still hitched (TowService.GetHitched).
function HeavyHaulRules.AllHitched(haul: Haul, hitched: { number }): boolean
	if #haul.Hooks < HeavyHaulRules.HooksNeeded(haul) then
		return false
	end
	for _, userId in haul.Hooks do
		if not table.find(hitched, userId) then
			return false
		end
	end
	return true
end

-- A tow that lost a truck goes back to hooking up, where the bus stands now.
function HeavyHaulRules.BackToWaiting(haul: Haul)
	haul.Phase = "Waiting"
	haul.Hooks = {}
	haul.Holding = {}
	haul.Finished = {}
end

function HeavyHaulRules.BumpRarity(rarity: number, steps: number): number
	return math.clamp(rarity + steps, Rarities.List[1].Id, Rarities.List[#Rarities.List].Id)
end

-- One player's full loot roll: 5-8 parts with rarity odds one step better (section 6.2 step 3).
-- GUESS: v1 has no bus project, so the parts are for the classes the player has unlocked.
function HeavyHaulRules.RollLoot(rng: Random, allowedVehicles: { [string]: boolean }): { Types.PartInstance }
	local parts = {}
	local count = rng:NextInteger(HeavyHauls.LOOT_PARTS_MIN, HeavyHauls.LOOT_PARTS_MAX)
	for _ = 1, count do
		table.insert(parts, {
			ItemId = LootRoll.AnyItem(rng, allowedVehicles),
			Rarity = HeavyHaulRules.BumpRarity(LootRoll.Rarity(rng), HeavyHauls.RARITY_STEPS_BETTER),
			Condition = LootRoll.Condition(rng),
			HiddenFault = false,
		})
	end
	return parts
end

return HeavyHaulRules
