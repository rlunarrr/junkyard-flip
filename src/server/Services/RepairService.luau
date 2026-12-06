--!strict
--[[
  RepairService
  Purpose:  Quick repairs at the repair bench (bought in the Upgrades panel from Garage Lv 2).
            Parts under 60% condition can be repaired for a small cash cost; fitted or loose.
  Doc:      Development guideline, section 4.3 (Repair and diagnosis)
  Uses:     DataService, EconomyService, Progression, RateLimiter, Config/Tools
  Used by:  nothing
  Remotes:  Repair_Part
  Analytics: Sink: Repair
  Notes:    Graybox stand-in: the server rolls the 3 hits (Config/Tools.REPAIR_HIT_CHANCE) instead
            of the needle timing mini-game. Long repairs (5-30 min, PlayerData.Repairs) come later.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Shared = ReplicatedStorage.Shared
local Tools = require(Shared.Config.Tools)
local Remotes = require(Shared.Remotes)
local Lib = script.Parent.Parent.Lib
local Progression = require(Lib.Progression)
local RateLimiter = require(Lib.RateLimiter)

local DataService = require(script.Parent.DataService)
local EconomyService = require(script.Parent.EconomyService)

local rng = Random.new()

local RepairService = {}

-- No yields between the checks, the spend and the change.
function RepairService.Repair(player: Player, uid: string): (boolean, string?)
	local data = DataService.Get(player)
	local part = data and data.Inventory[uid]
	if not data or not part then
		return false, "You don't have that part"
	end
	local cost, reason = Progression.CheckRepair(data, part)
	if not cost then
		return false, reason
	end
	if not EconomyService.TrySpend(player, cost, "Repair") then
		return false, `Need ${cost}`
	end
	local before = part.Condition
	local after, hits = Progression.RollRepair(rng, before)
	part.Condition = after
	DataService.MarkChanged(player)
	local gained = math.floor((after - before) * 100 + 0.5)
	return true, `Repair: {hits}/{Tools.REPAIR_HITS} hits, +{gained}% condition`
end

function RepairService.Init() end

function RepairService.Start()
	Remotes.GetFunction(Remotes.Functions.Repair_Part).OnServerInvoke = function(player, uid)
		if not RateLimiter.Allow(player, "Repair_Part") then
			return false, "Slow down"
		end
		if typeof(uid) ~= "string" then
			return false, "Bad request"
		end
		return RepairService.Repair(player, uid)
	end
end

return RepairService
