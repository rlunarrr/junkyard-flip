--!strict
--[[
  CrewBoost
  Purpose:  Pure Crew Boost maths and the friend-pair cache logic, so they can be tested without
            players. CrewService does the web calls and keeps the live cache.
  Doc:      Development guideline, section 6.1 (Crew Boost), section 3 (CrewBoost in the price formula)
  Uses:     Config/Economy (CREW_BOOST_PER_FRIEND, CREW_BOOST_MAX)
  Used by:  CrewService, Tests/CrewTests
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Economy = require(ReplicatedStorage.Shared.Config.Economy)

local CrewBoost = {}

-- 1 + 0.1 per friend in the server, capped at 1.4. Rounded to 2 decimals so 0.1 steps stay exact.
function CrewBoost.FromFriendCount(friends: number): number
	local raw = 1 + Economy.CREW_BOOST_PER_FRIEND * math.max(0, friends)
	return math.floor(math.min(raw, Economy.CREW_BOOST_MAX) * 100 + 0.5) / 100
end

-- Friends needed to hit the cap (4 with the plan's numbers)
function CrewBoost.MaxFriends(): number
	return math.floor((Economy.CREW_BOOST_MAX - 1) / Economy.CREW_BOOST_PER_FRIEND + 0.5)
end

-- What one more friend would add, or 0 at the cap (crew panel: "what the next friend adds")
function CrewBoost.NextFriendAdds(friends: number): number
	return CrewBoost.FromFriendCount(friends + 1) - CrewBoost.FromFriendCount(friends)
end

-- Friendship is symmetric, so one cache entry per pair, keyed by the smaller id first.
function CrewBoost.PairKey(a: number, b: number): string
	if a > b then
		a, b = b, a
	end
	return `{a}:{b}`
end

-- Counts userId's friends among inServer, using the pair cache. Unchecked pairs count as not friends.
function CrewBoost.CountFriends(userId: number, inServer: { number }, pairs: { [string]: boolean }): { number }
	local friends = {}
	for _, other in inServer do
		if other ~= userId and pairs[CrewBoost.PairKey(userId, other)] == true then
			table.insert(friends, other)
		end
	end
	return friends
end

return CrewBoost
