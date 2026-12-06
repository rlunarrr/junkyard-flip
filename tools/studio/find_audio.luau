--[[
  find_audio.luau  (Studio command bar tool, not part of the game)
  Purpose:  Fills Config/Audio with sounds from Roblox's free Creator Store audio library.
            For every slot it searches the library with the slot's Search words, prefers
            verified creators and Roblox-endorsed audio, and prints:
              - the top 3 candidates per slot (title, creator, length, id) to audition, and
              - a paste-ready line: <Slot> = "rbxassetid://<id>"
  How:      1. Open the place in Studio (Rojo synced), View > Command Bar.
            2. Paste this whole file into the command bar and press Enter.
            3. Audition ids in the Toolbox or with a Sound in Workspace, then put the chosen
               ids into the Id field of each slot in src/shared/Config/Audio.luau.
            Only slots with no Id are searched. Set SEARCH_ALL = true to search every slot.
  Uses:     AssetService:SearchAudioAsync (Studio, AssetRead)
]]

local SEARCH_ALL = false
local CANDIDATES = 3

local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Audio = require(ReplicatedStorage.Shared.Config.Audio)

local names = {}
for name in Audio.Slots do
	table.insert(names, name)
end
table.sort(names)

local pasteLines = {}
for _, name in names do
	local slot = Audio.Slots[name]
	if slot.Id and not SEARCH_ALL then
		continue
	end
	local params = Instance.new("AudioSearchParams")
	params.SearchKeyword = slot.Search
	-- Optional filters; skipped if this Studio version names them differently
	pcall(function()
		(params :: any).AudioSubType = if slot.Group == "Music" then Enum.AudioSubType.Music else Enum.AudioSubType.SoundEffect
	end)
	pcall(function()
		if slot.Group ~= "Music" then
			(params :: any).MaxDuration = if slot.Looped then 120 else 8
		end
	end)
	local ok, pages = pcall(function()
		return AssetService:SearchAudioAsync(params)
	end)
	if not ok then
		warn(`[find_audio] {name}: search failed: {pages}`)
		continue
	end
	local results = pages:GetCurrentPage()
	table.sort(results, function(a, b)
		local scoreA = (if a.IsEndorsed then 2 else 0) + (if a.Creator and a.Creator.IsVerifiedCreator then 1 else 0)
		local scoreB = (if b.IsEndorsed then 2 else 0) + (if b.Creator and b.Creator.IsVerifiedCreator then 1 else 0)
		return scoreA > scoreB
	end)
	print(`\n[find_audio] {name}  ("{slot.Search}")`)
	for index = 1, math.min(CANDIDATES, #results) do
		local result = results[index]
		print(string.format(
			"   %d. %s  by %s  %.1fs  rbxassetid://%d%s",
			index,
			tostring(result.Title),
			result.Creator and tostring(result.Creator.Name) or "?",
			tonumber(result.Duration) or 0,
			result.Id,
			if result.IsEndorsed then "  (endorsed)" else ""
		))
	end
	if results[1] then
		table.insert(pasteLines, `{name} = "rbxassetid://{results[1].Id}"  -- {results[1].Title}`)
	end
	task.wait(0.5) -- be gentle with the search API
end

print("\n[find_audio] Top pick per slot (audition before pasting into Config/Audio Id fields):")
for _, line in pasteLines do
	print("   " .. line)
end
