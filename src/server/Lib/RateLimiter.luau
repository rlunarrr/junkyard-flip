--!strict
--[[
  RateLimiter
  Purpose:  Token bucket per player per remote. Drops requests above the limit.
  Doc:      Development guideline, section 13 (rate-limit every remote)
  Uses:     Config/Economy
  Used by:  Every service that handles client requests
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Economy = require(ReplicatedStorage.Shared.Config.Economy)

type Bucket = { Tokens: number, Updated: number }

local buckets: { [Player]: { [string]: Bucket } } = {}

Players.PlayerRemoving:Connect(function(player)
	buckets[player] = nil
end)

local RateLimiter = {}

function RateLimiter.Allow(player: Player, key: string): boolean
	local rate = Economy.REMOTE_RATE_LIMIT_PER_SECOND
	local now = os.clock()
	local perPlayer = buckets[player]
	if not perPlayer then
		perPlayer = {}
		buckets[player] = perPlayer
	end
	local bucket = perPlayer[key]
	if not bucket then
		bucket = { Tokens = rate, Updated = now }
		perPlayer[key] = bucket
	end
	bucket.Tokens = math.min(rate, bucket.Tokens + (now - bucket.Updated) * rate)
	bucket.Updated = now
	if bucket.Tokens < 1 then
		warn(`[RateLimiter] {player.Name} exceeded {key}`)
		return false
	end
	bucket.Tokens -= 1
	return true
end

return RateLimiter
