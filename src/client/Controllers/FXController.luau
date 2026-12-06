--!strict
--[[
  FXController
  Purpose:  Reveal effects (section 11.1): a dust puff for every find, a rarity-coloured burst
            (bigger for better parts), a ring for Good, sparkles from Mint, and for Legendary a gold
            light beam, a screen flash, confetti and a small camera shake, plus the server-wide
            Legendary chat announcement. A small shake when you hook onto a Heavy Haul.
            Particles are cut down on low graphics quality or "Reduce effects" (section 11.3).
            Sounds are played by SoundController.
  Doc:      Development guideline, section 11.1 (Rarity reveals), 11.3 (Game feel), 6.5 (Legendary find)
  Uses:     Remotes (Scavenge_PartRevealed, Scavenge_LegendaryAnnounced, HeavyHaul_Status),
            Config/Rarities, Config/Items, UI/Juice, UI/Theme
  Used by:  Client bootstrap
]]

local Debris = game:GetService("Debris")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TextChatService = game:GetService("TextChatService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = ReplicatedStorage.Shared
local Rarities = require(Shared.Config.Rarities)
local Items = require(Shared.Config.Items)
local Remotes = require(Shared.Remotes)
local Types = require(Shared.Types)
local Players = game:GetService("Players")
local Juice = require(script.Parent.Parent.UI.Juice)
local Theme = require(script.Parent.Parent.UI.Theme)

local MINT_ID = 4
local LEGENDARY_ID = 5
local BEAM_HEIGHT = 300

local FXController = {}

local effectsFolder: Folder
local flashGui: ScreenGui
local flashFrame: Frame

local SMOKE = "rbxasset://textures/particles/smoke_main.dds"
local SPARKLE = "rbxasset://textures/particles/sparkles_main.dds"

-- One-off particle burst at a point; counts drop on low graphics or "Reduce effects".
local function burst(origin: Vector3, color: Color3, texture: string, count: number, speed: number, size: number, life: number)
	if Juice.IsReduced() then
		count = math.max(1, math.floor(count / 3))
	end
	local anchor = Instance.new("Attachment")
	anchor.Name = "FxBurst"
	anchor.WorldPosition = origin
	anchor.Parent = Workspace.Terrain
	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = texture
	emitter.Color = ColorSequence.new(color)
	emitter.LightEmission = if texture == SPARKLE then 1 else 0.2
	emitter.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, size), NumberSequenceKeypoint.new(1, size * 1.8) })
	emitter.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.2), NumberSequenceKeypoint.new(1, 1) })
	emitter.Lifetime = NumberRange.new(life * 0.6, life)
	emitter.Speed = NumberRange.new(speed * 0.5, speed)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Drag = 3
	emitter.Acceleration = Vector3.new(0, if texture == SMOKE then 2 else -6, 0)
	emitter.Rate = 0
	emitter.Parent = anchor
	emitter:Emit(count)
	Debris:AddItem(anchor, life + 0.5)
end

local function screenFlash(color: Color3, strength: number)
	flashFrame.BackgroundColor3 = color
	flashFrame.BackgroundTransparency = 1 - strength
	flashFrame.Visible = true
	local tween = TweenService:Create(flashFrame, TweenInfo.new(0.6, Enum.EasingStyle.Quad), { BackgroundTransparency = 1 })
	tween.Completed:Once(function()
		flashFrame.Visible = false
	end)
	tween:Play()
end

local function effectPart(name: string, shape: Enum.PartType, color: Color3): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Shape = shape
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Material = Enum.Material.Neon
	part.Color = color
	return part
end

function FXController.PlayReveal(part: Types.ClientPart, position: Vector3)
	local rarity = Rarities.ById[part.Rarity]
	if not rarity then
		return
	end
	local duration = rarity.RevealSeconds
	local origin = position + Vector3.new(0, 3, 0)

	-- Every find kicks up dust; better parts add coloured sparks
	burst(position + Vector3.new(0, 1, 0), Color3.fromRGB(170, 150, 120), SMOKE, 6 + rarity.Id * 2, 6, 2.5, 1.2)
	if rarity.Id >= 2 then
		burst(origin, rarity.Color, SPARKLE, 6 + rarity.Id * 6, 10 + rarity.Id * 3, 0.6, 0.6 + rarity.Id * 0.15)
	end
	if rarity.Id == 3 then
		-- Good: a flat ring that expands along the ground
		local ring = effectPart("RevealRing", Enum.PartType.Cylinder, rarity.Color)
		ring.Size = Vector3.new(0.2, 2, 2)
		ring.CFrame = CFrame.new(position + Vector3.new(0, 0.3, 0)) * CFrame.Angles(0, 0, math.rad(90))
		ring.Transparency = 0.3
		ring.Parent = effectsFolder
		TweenService:Create(ring, TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
			Size = Vector3.new(0.2, 16, 16),
			Transparency = 1,
		}):Play()
		Debris:AddItem(ring, 0.7)
	end

	local burst = effectPart("RevealBurst", Enum.PartType.Ball, rarity.Color)
	burst.Size = Vector3.one
	burst.Position = origin
	burst.Transparency = 0.2
	burst.Parent = effectsFolder
	TweenService:Create(burst, TweenInfo.new(duration, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), {
		Size = Vector3.one * (3 + rarity.Id * 2),
		Transparency = 1,
	}):Play()
	Debris:AddItem(burst, duration + 0.1)

	if rarity.Id >= MINT_ID then
		local anchor = effectPart("RevealSparkleAnchor", Enum.PartType.Block, rarity.Color)
		anchor.Size = Vector3.one * 0.2
		anchor.Transparency = 1
		anchor.Position = origin
		anchor.Parent = effectsFolder
		local sparkles = Instance.new("Sparkles")
		sparkles.SparkleColor = rarity.Color
		sparkles.Parent = anchor
		Debris:AddItem(anchor, duration + 1)
	end

	if rarity.Id >= LEGENDARY_ID then
		local beam = effectPart("LegendaryBeam", Enum.PartType.Cylinder, rarity.Color)
		beam.Size = Vector3.new(BEAM_HEIGHT, 4, 4)
		beam.CFrame = CFrame.new(position + Vector3.new(0, BEAM_HEIGHT / 2, 0)) * CFrame.Angles(0, 0, math.rad(90))
		beam.Transparency = 0.1
		beam.Parent = effectsFolder
		TweenService:Create(beam, TweenInfo.new(duration, Enum.EasingStyle.Sine, Enum.EasingDirection.In), {
			Transparency = 1,
		}):Play()
		Debris:AddItem(beam, duration + 0.1)
		-- Screen flash, confetti and a small camera shake (legendary only, section 11.3)
		screenFlash(rarity.Color, 0.55)
		Juice.Shake(0.35, 0.6)
		Juice.Confetti(flashGui, UDim2.fromScale(0.5, 0.6), 70)
	end
end

-- A small shake when the local player hooks onto a Heavy Haul (section 11.3)
local hookedBefore = false
local function onHaulStatus(status: Types.HaulStatus?)
	if typeof(status) ~= "table" then
		return
	end
	local hooked = false
	local names: { string } = status.Hooked or {}
	for _, name in names do
		if name == Players.LocalPlayer.DisplayName or name == Players.LocalPlayer.Name then
			hooked = true
		end
	end
	if hooked and not hookedBefore then
		Juice.Shake(0.25, 0.4)
	end
	hookedBefore = hooked
end

local function announceLegendary(finderName: string, itemId: string)
	local item = Items.ById[itemId]
	if not item then
		return
	end
	local rarity = Rarities.ById[LEGENDARY_ID]
	local hex = rarity.Color:ToHex()
	local channels = TextChatService:FindFirstChild("TextChannels")
	local general = channels and channels:FindFirstChild("RBXGeneral") :: TextChannel?
	if general then
		general:DisplaySystemMessage(
			`<font color="#{hex}">★ {finderName} found a LEGENDARY {item.Brand} {item.DisplayName}!</font>`
		)
	end
end

function FXController.Init()
	effectsFolder = Instance.new("Folder")
	effectsFolder.Name = "ClientEffects"
	effectsFolder.Parent = Workspace

	flashGui = Instance.new("ScreenGui")
	flashGui.Name = "ScreenFlash"
	flashGui.IgnoreGuiInset = true
	flashGui.ResetOnSpawn = false
	flashGui.DisplayOrder = 30
	flashGui:SetAttribute("SkinIgnore", true)
	flashFrame = Instance.new("Frame")
	flashFrame.Name = "Flash"
	flashFrame.Size = UDim2.fromScale(1, 1)
	flashFrame.BackgroundColor3 = Theme.Color.Accent
	flashFrame.BackgroundTransparency = 1
	flashFrame.BorderSizePixel = 0
	flashFrame.Visible = false
	flashFrame.Parent = flashGui
	flashGui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
end

function FXController.Start()
	Remotes.GetEvent(Remotes.Events.Scavenge_PartRevealed).OnClientEvent:Connect(FXController.PlayReveal)
	Remotes.GetEvent(Remotes.Events.Scavenge_LegendaryAnnounced).OnClientEvent:Connect(announceLegendary)
	Remotes.GetEvent(Remotes.Events.HeavyHaul_Status).OnClientEvent:Connect(onHaulStatus)
end

return FXController
