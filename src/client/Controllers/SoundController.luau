--!strict
--[[
  SoundController
  Purpose:  All game audio on the client: one-shot effects by slot name, the pile rummage loop
            while a Search prompt is held, rarity reveal stingers, sale / cash / toast / drag strip
            / Heavy Haul cues, the engine loop while driving, zone ambience (scrapyard wind, crows
            and crane; garage hum) and the music loop, which ducks under big moments.
            Volumes per group (Sfx, Music, Ambience) for the Settings panel.
  Doc:      Development guideline, section 11.1, 11.2, 11.3 (game feel)
  Uses:     Config/Audio, Map/MapLayout, Remotes (Scavenge_PartRevealed, Economy_CashEarned, UI_Toast,
            Drive_DragUpdate, HeavyHaul_Announced), ProximityPromptService
  Used by:  Client bootstrap, UI/Skin (click), UIController, FXController, OnboardingController
  Studio:   SoundService/JF_Sfx, JF_Music, JF_Ambience (SoundGroups, made at runtime)
  Notes:    Slots with no id and no fallback stay silent. In Studio, a slot that fails to load is
            printed once so you can swap it in Config/Audio.
]]

local CollectionService = game:GetService("CollectionService")
local ContentProvider = game:GetService("ContentProvider")
local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Audio = require(Shared.Config.Audio)
local MapLayout = require(Shared.Map.MapLayout)
local Remotes = require(Shared.Remotes)
local Types = require(Shared.Types)

local AMBIENT_CHECK_SECONDS = 1
local AMBIENT_ONESHOT_MIN, AMBIENT_ONESHOT_MAX = 7, 18
local FADE = TweenInfo.new(1.2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
local ENGINE_IDLE_PITCH, ENGINE_MAX_PITCH = 0.8, 1.9

local SoundController = {}

local player = Players.LocalPlayer
local groups: { [string]: SoundGroup } = {}
local templates: { [string]: Sound } = {}
local loops: { [string]: Sound } = {}
local music: Sound? = nil
local musicBase = 1
local duckUntil = 0
local random = Random.new()

local function contentFor(slot: Audio.Slot): string?
	return slot.Id or slot.Fallback
end

local function makeSound(name: string, slot: Audio.Slot, parent: Instance): Sound?
	local content = contentFor(slot)
	if not content then
		return nil
	end
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.SoundId = content
	sound.Volume = slot.Volume
	sound.PlaybackSpeed = slot.Pitch or 1
	sound.Looped = slot.Looped == true
	sound.SoundGroup = groups[slot.Group]
	sound.Parent = parent
	return sound
end

local function template(name: string): (Sound?, Audio.Slot?)
	local slot = Audio.Slots[name]
	if not slot then
		return nil, nil
	end
	local existing = templates[name]
	if existing then
		return existing, slot
	end
	local made = makeSound(name, slot, SoundService)
	if not made then
		return nil, slot
	end
	templates[name] = made
	local sound: Sound = made
	return sound, slot
end

local function jittered(slot: Audio.Slot, pitch: number?): number
	local base = (slot.Pitch or 1) * (pitch or 1)
	if slot.Jitter then
		base += random:NextNumber(-slot.Jitter, slot.Jitter)
	end
	return base
end

export type PlayOptions = { Pitch: number?, Volume: number?, Position: Vector3? }

-- Plays a one-shot slot. Pitch and Volume multiply the slot's own values.
function SoundController.Play(name: string, options: PlayOptions?)
	local sound, slot = template(name)
	if not sound or not slot then
		return
	end
	local opts: PlayOptions = options or {} :: PlayOptions
	local copy = sound:Clone()
	copy.Looped = false
	copy.PlaybackSpeed = jittered(slot, opts.Pitch)
	copy.Volume = slot.Volume * (opts.Volume or 1)
	if opts.Position then
		local attachment = Instance.new("Attachment")
		attachment.Name = `Sfx_{name}`
		attachment.WorldPosition = opts.Position
		attachment.Parent = Workspace.Terrain
		copy.RollOffMaxDistance = 250
		copy.Parent = attachment
		copy.Ended:Once(function()
			attachment:Destroy()
		end)
		task.delay(15, function()
			if attachment.Parent then
				attachment:Destroy()
			end
		end)
	else
		copy.Parent = SoundService
		copy.Ended:Once(function()
			copy:Destroy()
		end)
		task.delay(15, function()
			if copy.Parent then
				copy:Destroy()
			end
		end)
	end
	copy:Play()
end

-- Starts or stops a looped slot (2D).
function SoundController.Loop(name: string, on: boolean)
	local existing = loops[name]
	if on then
		if existing then
			return
		end
		local _, slot = template(name)
		if not slot then
			return
		end
		local sound = makeSound(name, slot, SoundService)
		if not sound then
			return
		end
		sound.Looped = true
		sound.PlaybackSpeed = jittered(slot)
		sound.Volume = 0
		sound:Play()
		TweenService:Create(sound, TweenInfo.new(0.25), { Volume = slot.Volume }):Play()
		loops[name] = sound
	elseif existing then
		loops[name] = nil
		local fade = TweenService:Create(existing, TweenInfo.new(0.2), { Volume = 0 })
		fade.Completed:Once(function()
			existing:Destroy()
		end)
		fade:Play()
	end
end

-- Lowers the music under a big moment (legendary find, record sale).
function SoundController.Duck(seconds: number?)
	duckUntil = os.clock() + (seconds or Audio.DUCK_SECONDS)
	if music then
		TweenService:Create(music, TweenInfo.new(0.3), { Volume = musicBase * Audio.DUCK_VOLUME }):Play()
	end
end

function SoundController.SetVolume(group: string, volume: number)
	local soundGroup = groups[group]
	if soundGroup then
		soundGroup.Volume = math.clamp(volume, 0, 1)
	end
end

function SoundController.GetVolume(group: string): number
	local soundGroup = groups[group]
	return if soundGroup then soundGroup.Volume else 0
end

-- Rarity reveal stingers (section 11.1): Used and up layer a small clank under the chime.
local function onReveal(part: Types.ClientPart, position: Vector3)
	if typeof(part) ~= "table" then
		return
	end
	local rarity = math.clamp(math.floor(tonumber(part.Rarity) or 1), 1, 5)
	if rarity >= 2 then
		SoundController.Play("Reveal1", { Volume = 0.6, Position = if typeof(position) == "Vector3" then position else nil })
	end
	SoundController.Play(`Reveal{rarity}`)
	if rarity >= 5 then
		SoundController.Duck(4)
	end
end

local function onCashEarned(amount: number, source: string)
	if typeof(amount) ~= "number" then
		return
	end
	if typeof(source) == "string" and string.sub(source, 1, 12) == "VehicleSale_" then
		-- Pitch rises with higher prices (section 11.2)
		local pitch = 0.9 + math.clamp(math.log10(math.max(amount, 1)) - 2, 0, 3) * 0.1
		SoundController.Play("Sell", { Pitch = pitch })
	else
		SoundController.Play("CashTick")
	end
end

local lastAmber = -1
local function onDrag(update: Types.DragUpdate)
	if typeof(update) ~= "table" then
		return
	end
	if update.State == "Countdown" and update.Amber ~= lastAmber and update.Amber > 0 then
		SoundController.Play("DragBeep")
	elseif update.State == "Racing" and lastAmber ~= 99 then
		SoundController.Play("DragGo")
		lastAmber = 99
		return
	end
	if update.State ~= "Racing" then
		lastAmber = update.Amber
	end
end

-- Rummage loop while the player holds Search on a pile or wreck (section 11.2)
local function isScavengePrompt(prompt: ProximityPrompt): boolean
	local parent = prompt.Parent
	while parent and parent ~= Workspace do
		if CollectionService:HasTag(parent, "ScavengeSource") then
			return true
		end
		parent = parent.Parent
	end
	return false
end

-- ===== Engine loop while driving =====

local engine: Sound? = nil
local engineSeat: VehicleSeat? = nil

local function stopEngine()
	if engine then
		engine:Destroy()
	end
	engine, engineSeat = nil, nil
end

local function startEngine(seat: VehicleSeat)
	stopEngine()
	local slot = Audio.Slots.Engine
	if not slot then
		return
	end
	local sound = makeSound("EngineLoop", slot, seat)
	if not sound then
		return
	end
	sound.Looped = true
	sound.RollOffMaxDistance = 200
	sound:Play()
	engine, engineSeat = sound, seat
end

local function watchCharacter(character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if not humanoid then
		return
	end
	humanoid.Seated:Connect(function(seated, seatPart)
		if seated and seatPart and seatPart:IsA("VehicleSeat") then
			startEngine(seatPart)
		else
			stopEngine()
		end
	end)
	humanoid.Died:Connect(stopEngine)
end

-- ===== Ambience =====

local ambientLoops: { [string]: Sound } = {}
local currentZone = ""

local function setAmbientLoop(name: string, on: boolean)
	local sound = ambientLoops[name]
	local slot = Audio.Slots[name]
	if not slot then
		return
	end
	if on and not sound then
		local made = makeSound(name, slot, SoundService)
		if not made then
			return
		end
		made.Volume = 0
		made.Looped = true
		made:Play()
		TweenService:Create(made, FADE, { Volume = slot.Volume }):Play()
		ambientLoops[name] = made
	elseif not on and sound then
		ambientLoops[name] = nil
		local fade = TweenService:Create(sound, FADE, { Volume = 0 })
		fade.Completed:Once(function()
			sound:Destroy()
		end)
		fade:Play()
	end
end

local function inGarage(position: Vector3): boolean
	for _, plot in CollectionService:GetTagged("GaragePlot") do
		if plot:IsA("BasePart") then
			local localPos = plot.CFrame:PointToObjectSpace(position)
			if math.abs(localPos.X) <= plot.Size.X / 2 and math.abs(localPos.Z) <= plot.Size.Z / 2 then
				return true
			end
		end
	end
	return false
end

local function zoneFor(position: Vector3): string
	if inGarage(position) then
		return "Garage"
	end
	local zone = MapLayout.ZoneAt(position.X, position.Z)
	if zone and zone.Id == "Scrapyard" then
		return "Scrapyard"
	end
	return "Open"
end

local function updateAmbience()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return
	end
	local zone = zoneFor(root.Position)
	if zone == currentZone then
		return
	end
	currentZone = zone
	setAmbientLoop("Wind", zone ~= "Garage")
	setAmbientLoop("GarageHum", zone == "Garage")
end

local function ambientOneShots()
	while true do
		task.wait(random:NextNumber(AMBIENT_ONESHOT_MIN, AMBIENT_ONESHOT_MAX))
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
		if root and currentZone == "Scrapyard" then
			-- Somewhere around the player, so it reads as distant
			local angle = random:NextNumber(0, math.pi * 2)
			local offset = Vector3.new(math.cos(angle), 0.3, math.sin(angle)) * random:NextNumber(60, 140)
			SoundController.Play(if random:NextNumber() < 0.6 then "Crows" else "Crane", {
				Position = root.Position + offset,
			})
		end
	end
end

-- ===== Lifecycle =====

local function preload()
	if not RunService:IsStudio() then
		return
	end
	-- Studio only: report slots whose sound can't load, once
	local sounds: { Instance } = {}
	local names: { [string]: string } = {}
	for name, slot in Audio.Slots do
		local content = contentFor(slot)
		if content then
			local sound = Instance.new("Sound")
			sound.SoundId = content
			table.insert(sounds, sound)
			names[content] = (names[content] and names[content] .. ", " or "") .. name
		end
	end
	task.spawn(function()
		ContentProvider:PreloadAsync(sounds, function(contentId, status)
			if status ~= Enum.AssetFetchStatus.Success then
				warn(`[Audio] {names[contentId] or "?"} could not load {contentId} ({status.Name}). Swap it in Config/Audio.`)
			end
		end)
		for _, sound in sounds do
			sound:Destroy()
		end
	end)
end

function SoundController.Init()
	local defaults: { [string]: number } = Audio.GroupVolume :: any
	for group, volume in defaults do
		local soundGroup = Instance.new("SoundGroup")
		soundGroup.Name = `JF_{group}`
		soundGroup.Volume = volume
		soundGroup.Parent = SoundService
		groups[group] = soundGroup
	end
end

function SoundController.Start()
	preload()

	-- Music loop
	local musicSlot = Audio.Slots.MusicMain
	if musicSlot then
		music = makeSound("MusicMain", musicSlot, SoundService)
		if music then
			musicBase = musicSlot.Volume
			music:Play()
		end
	end
	RunService.Heartbeat:Connect(function()
		if music and duckUntil > 0 and os.clock() > duckUntil then
			duckUntil = 0
			TweenService:Create(music, TweenInfo.new(1), { Volume = musicBase }):Play()
		end
		-- Engine pitch follows speed
		if engine and engineSeat then
			local speed = engineSeat.AssemblyLinearVelocity.Magnitude
			local top = math.max(engineSeat.MaxSpeed, 1)
			local t = math.clamp(speed / top, 0, 1)
			local throttle = math.abs(engineSeat.ThrottleFloat)
			engine.PlaybackSpeed = ENGINE_IDLE_PITCH + (ENGINE_MAX_PITCH - ENGINE_IDLE_PITCH) * t + throttle * 0.08
		end
	end)

	Remotes.GetEvent(Remotes.Events.Scavenge_PartRevealed).OnClientEvent:Connect(onReveal)
	Remotes.GetEvent(Remotes.Events.Economy_CashEarned).OnClientEvent:Connect(onCashEarned)
	Remotes.GetEvent(Remotes.Events.Drive_DragUpdate).OnClientEvent:Connect(onDrag)
	Remotes.GetEvent(Remotes.Events.HeavyHaul_Announced).OnClientEvent:Connect(function()
		SoundController.Play("HaulAlert")
	end)

	ProximityPromptService.PromptButtonHoldBegan:Connect(function(prompt)
		if isScavengePrompt(prompt) then
			SoundController.Loop("Rummage", true)
		end
	end)
	ProximityPromptService.PromptButtonHoldEnded:Connect(function()
		SoundController.Loop("Rummage", false)
	end)
	ProximityPromptService.PromptTriggered:Connect(function()
		SoundController.Loop("Rummage", false)
	end)
	ProximityPromptService.PromptHidden:Connect(function()
		SoundController.Loop("Rummage", false)
	end)

	if player.Character then
		task.spawn(watchCharacter, player.Character)
	end
	player.CharacterAdded:Connect(watchCharacter)

	task.spawn(function()
		while true do
			updateAmbience()
			task.wait(AMBIENT_CHECK_SECONDS)
		end
	end)
	task.spawn(ambientOneShots)
end

return SoundController
