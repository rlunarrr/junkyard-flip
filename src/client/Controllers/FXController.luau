--!strict
--[[
  FXController
  Purpose:  Graybox reveal effects: a rarity-coloured burst at the pile (bigger for better parts),
            sparkles from Mint, a gold light beam for Legendary, and the server-wide Legendary
            chat announcement. Sounds come later (section 11.2).
  Doc:      Development guideline, section 11.1 (Rarity reveals), section 6.5 (Legendary find)
  Uses:     Remotes (Scavenge_PartRevealed, Scavenge_LegendaryAnnounced), Config/Rarities, Config/Items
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

local MINT_ID = 4
local LEGENDARY_ID = 5
local BEAM_HEIGHT = 300

local FXController = {}

local effectsFolder: Folder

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
	end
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
end

function FXController.Start()
	Remotes.GetEvent(Remotes.Events.Scavenge_PartRevealed).OnClientEvent:Connect(FXController.PlayReveal)
	Remotes.GetEvent(Remotes.Events.Scavenge_LegendaryAnnounced).OnClientEvent:Connect(announceLegendary)
end

return FXController
