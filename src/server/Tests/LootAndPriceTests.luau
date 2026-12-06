--!strict
--[[
  LootAndPriceTests
  Purpose:  Automated checks from section 15.2: 100,000 rarity rolls match the config weights
            within 0.5 percentage points, and the price formula matches known answers.
            Runs in Studio on Play when Config/Game.RUN_TESTS_IN_STUDIO is true. Output: Output window.
  Doc:      Development guideline, section 15.2 (Testing)
  Uses:     LootRoll, PriceFormula, Config/Rarities
  Used by:  Server bootstrap
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Rarities = require(ReplicatedStorage.Shared.Config.Rarities)
local PriceFormula = require(ReplicatedStorage.Shared.PriceFormula)
local Types = require(ReplicatedStorage.Shared.Types)
local LootRoll = require(script.Parent.Parent.Lib.LootRoll)

local ROLLS = 100000
local TOLERANCE_POINTS = 0.5

local function testRarityWeights(): boolean
	local rng = Random.new(12345)
	local counts: { [number]: number } = {}
	for _ = 1, ROLLS do
		local id = LootRoll.Rarity(rng)
		counts[id] = (counts[id] or 0) + 1
	end
	local total = 0
	for _, rarity in Rarities.List do
		total += rarity.Weight
	end
	local ok = true
	for _, rarity in Rarities.List do
		local expected = rarity.Weight / total * 100
		local actual = (counts[rarity.Id] or 0) / ROLLS * 100
		if math.abs(actual - expected) > TOLERANCE_POINTS then
			warn(string.format("[Tests] FAIL rarity %s: expected %.2f%%, got %.2f%%", rarity.Name, expected, actual))
			ok = false
		end
	end
	return ok
end

local SOCKETS = { "Engine", "Gearbox", "Wheels", "Suspension", "Exhaust", "Radiator" }

local function makeProject(
	rarity: number,
	condition: number,
	filled: number
): (Types.Project, (string) -> Types.PartInstance?)
	local parts: { [string]: Types.PartInstance } = {}
	local project: Types.Project = { VehicleId = "car_hatch", Sockets = {} }
	for index = 1, filled do
		local uid = `p{index}`
		parts[uid] = { ItemId = "hatch_engine_i3", Rarity = rarity, Condition = condition, HiddenFault = false }
		project.Sockets[SOCKETS[index]] = uid
	end
	return project, function(uid)
		return parts[uid]
	end
end

local function testPriceFormula(): boolean
	-- { rarity, condition, filled sockets, crew boost, expected total, expected complete }
	local cases = {
		{ 2, 1.0, 6, 1.0, 700, true }, -- all Used at 100% = base value
		{ 5, 1.0, 6, 1.0, 3500, true }, -- all Legendary = 5x
		{ 2, 0.6, 4, 1.0, 280, false }, -- starter: 4 Used at 60%, 2 empty
		{ 2, 1.0, 6, 1.2, 840, true }, -- two friends = Crew x1.2
		{ 1, 0.3, 6, 1.0, 105, true }, -- worst possible: all Rusty at 30%
	}
	local ok = true
	for index, case in cases do
		local project, getPart = makeProject(case[1] :: number, case[2] :: number, case[3] :: number)
		local result = PriceFormula.Calculate(project, getPart, case[4] :: number)
		if result.Total ~= case[5] or result.Complete ~= case[6] then
			warn(
				`[Tests] FAIL price case {index}: expected {case[5]} complete={case[6]}, got {result.Total} complete={result.Complete}`
			)
			ok = false
		end
	end
	return ok
end

return function()
	local rarityOk = testRarityWeights()
	local priceOk = testPriceFormula()
	if rarityOk and priceOk then
		print("[Tests] Loot and price tests passed")
	else
		warn("[Tests] Some loot/price tests FAILED (see above)")
	end
end
