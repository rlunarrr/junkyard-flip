--!strict
--[[
  CrewService
  Purpose:  Crew Boost (section 6.1). Checks which players in the server are Roblox friends with
            Player:IsFriendsWithAsync() (the plan's IsFriendsWith, renamed by Roblox), once per pair
            when someone joins (it is a web call), caches it, and keeps each player's boost:
            1 + 0.1 per friend in the server, max 1.4.
            The boost is only APPLIED inside EconomyService (GetCrewBoost -> PriceFormula).
  Doc:      Development guideline, section 6.1 (Crew Boost), 10.2 (HUD crew badge), 10.3 (crew panel)
  Uses:     DataService, CrewBoost, Config/Crew, Remotes (UI_Toast)
  Used by:  EconomyService (GetCrewBoost), ClientStateService (badge data)
  Notes:    Crew Garage (shared plot, roles) is a month 2 system (section 6.4), not this service yet.
            In Studio, Config/Crew.STUDIO_TREAT_ALL_AS_FRIENDS makes test players count as friends.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Shared = ReplicatedStorage.Shared
local Crew = require(Shared.Config.Crew)
local Remotes = require(Shared.Remotes)
local CrewBoost = require(script.Parent.Parent.Lib.CrewBoost)

local DataService = require(script.Parent.DataService)

local CrewService = {}

local friendPairs: { [string]: boolean } = {} -- CrewBoost.PairKey -> are friends
local friendsOf: { [Player]: { number } } = {} -- current friends in this server
local boosts: { [Player]: number } = {}

local function inServerIds(): { number }
	local ids = {}
	for _, player in Players:GetPlayers() do
		table.insert(ids, player.UserId)
	end
	return ids
end

local function checkPair(a: Player, b: Player): boolean
	if RunService:IsStudio() and Crew.STUDIO_TREAT_ALL_AS_FRIENDS then
		return true
	end
	local ok, result = pcall(function()
		return a:IsFriendsWithAsync(b.UserId)
	end)
	if not ok then
		warn(`[CrewService] IsFriendsWith failed for {a.Name}/{b.Name}: {result}`)
		return false
	end
	return result == true
end

local function recalculate(player: Player)
	if player.Parent ~= Players then
		return
	end
	local friends = CrewBoost.CountFriends(player.UserId, inServerIds(), friendPairs)
	local before = boosts[player] or 1
	local after = CrewBoost.FromFriendCount(#friends)
	friendsOf[player] = friends
	boosts[player] = after
	if after ~= before then
		if after > before then
			Remotes.GetEvent(Remotes.Events.UI_Toast):FireClient(player, string.format("Crew x%.1f!", after))
		end
		DataService.MarkChanged(player) -- refreshes the badge and every sale price preview
	end
end

local function onPlayerAdded(player: Player)
	boosts[player] = boosts[player] or 1
	friendsOf[player] = friendsOf[player] or {}
	for _, other in Players:GetPlayers() do
		if other ~= player then
			local key = CrewBoost.PairKey(player.UserId, other.UserId)
			if friendPairs[key] == nil then
				-- Each check is its own thread, so one slow web call doesn't delay the others
				task.spawn(function()
					friendPairs[key] = checkPair(player, other)
					recalculate(player)
					recalculate(other)
				end)
			end
		end
	end
	recalculate(player)
end

local function onPlayerRemoving(player: Player)
	boosts[player] = nil
	friendsOf[player] = nil
	for key in friendPairs do
		local a, b = string.match(key, "^(-?%d+):(-?%d+)$")
		if tonumber(a) == player.UserId or tonumber(b) == player.UserId then
			friendPairs[key] = nil
		end
	end
	-- Recalculate once they are actually gone from Players
	task.defer(function()
		for _, other in Players:GetPlayers() do
			recalculate(other)
		end
	end)
end

function CrewService.GetBoost(player: Player): number
	return boosts[player] or 1
end

function CrewService.GetFriends(player: Player): { { UserId: number, Name: string } }
	local list = {}
	local ids: { number } = friendsOf[player] or {}
	for _, userId in ids do
		local friend = Players:GetPlayerByUserId(userId)
		if friend then
			table.insert(list, { UserId = userId, Name = friend.DisplayName })
		end
	end
	return list
end

function CrewService.Init() end

function CrewService.Start()
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
end

return CrewService
