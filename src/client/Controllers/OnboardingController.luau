--!strict
--[[
  OnboardingController
  Purpose:  The first-60-seconds guide: a hint for the next action and, while the step is "Search",
            a yellow guide line from the player to the nearest scrap pile with a marker above it.
            Only shows until the first sale. No text walls, no forced screens.
  Doc:      Development guideline, section 4.1 step 6 (First 60 seconds), section 10.3 (Onboarding)
  Uses:     StateController, CollectionService tag ScavengeSource
  Used by:  Client bootstrap
  UI:       PlayerGui/OnboardingHint
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Types = require(ReplicatedStorage.Shared.Types)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local StateController = require(script.Parent.StateController)

local HINTS = {
	Search = "Find parts: hold Search on the marked scrap pile",
	Fit = "Got one! Tap Garage, then the empty socket, then your part",
	Sell = "Your car is complete. Tap SELL!",
}
local GUIDE_COLOR = Color3.fromRGB(255, 220, 60)
local RETARGET_SECONDS = 1

local OnboardingController = {}

local player = Players.LocalPlayer
local hintLabel: TextLabel
local currentStep: string? = nil
local guideBeam: Beam? = nil
local guideMarker: BillboardGui? = nil
local playerAttachment: Attachment? = nil
local targetAttachment: Attachment? = nil

local function clearGuide()
	for _, instance in { guideBeam, guideMarker, playerAttachment, targetAttachment } :: { Instance? } do
		if instance then
			instance:Destroy()
		end
	end
	guideBeam, guideMarker, playerAttachment, targetAttachment = nil, nil, nil, nil
end

-- Piles this player searched recently (on cooldown), so the guide points somewhere useful.
local searchedAt: { [BasePart]: number } = {}
local SKIP_SEARCHED_SECONDS = 90

local function onRevealed(_part: any, sourcePosition: Vector3)
	for _, instance in CollectionService:GetTagged("ScavengeSource") do
		if instance:IsA("BasePart") and (instance.Position - sourcePosition).Magnitude < 0.5 then
			searchedAt[instance] = os.clock()
		end
	end
end

local function nearestPile(from: Vector3): BasePart?
	local best: BasePart? = nil
	local bestDistance = math.huge
	local now = os.clock()
	for _, instance in CollectionService:GetTagged("ScavengeSource") do
		local recently = instance:IsA("BasePart") and searchedAt[instance]
		if recently and now - recently < SKIP_SEARCHED_SECONDS then
			continue
		end
		if instance:IsA("BasePart") and instance:GetAttribute("SourceType") == "Pile" then
			local distance = (instance.Position - from).Magnitude
			if distance < bestDistance then
				best, bestDistance = instance, distance
			end
		end
	end
	return best
end

local function updateGuide()
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		clearGuide()
		return
	end
	local pile = nearestPile(root.Position)
	if not pile then
		clearGuide()
		return
	end
	if
		targetAttachment
		and targetAttachment.Parent == pile
		and playerAttachment
		and playerAttachment.Parent == root
	then
		return -- already pointing at the right pile
	end
	clearGuide()

	local a0 = Instance.new("Attachment")
	a0.Name = "OnboardingGuideFrom"
	a0.Parent = root
	local a1 = Instance.new("Attachment")
	a1.Name = "OnboardingGuideTo"
	a1.Position = Vector3.new(0, pile.Size.Y / 2, 0)
	a1.Parent = pile

	local beam = Instance.new("Beam")
	beam.Name = "OnboardingGuide"
	beam.Attachment0 = a0
	beam.Attachment1 = a1
	beam.Color = ColorSequence.new(GUIDE_COLOR)
	beam.Width0 = 0.6
	beam.Width1 = 0.6
	beam.FaceCamera = true
	beam.LightEmission = 1
	beam.Transparency = NumberSequence.new(0.3)
	beam.Parent = root

	local marker = Instance.new("BillboardGui")
	marker.Name = "OnboardingMarker"
	marker.Size = UDim2.fromOffset(160, 50)
	marker.StudsOffset = Vector3.new(0, pile.Size.Y / 2 + 3, 0)
	marker.AlwaysOnTop = true
	marker.Adornee = pile
	local text = Instance.new("TextLabel")
	text.Size = UDim2.fromScale(1, 1)
	text.BackgroundTransparency = 1
	text.Font = Enum.Font.FredokaOne
	text.TextScaled = true
	text.TextColor3 = GUIDE_COLOR
	text.TextStrokeTransparency = 0.2
	text.Text = "SEARCH HERE ▼"
	text.Parent = marker
	marker.Parent = player:WaitForChild("PlayerGui")

	playerAttachment, targetAttachment, guideBeam, guideMarker = a0, a1, beam, marker
end

local function onState(state: Types.ClientState)
	currentStep = state.Onboarding
	if currentStep then
		hintLabel.Text = HINTS[currentStep] or ""
		hintLabel.Visible = true
	else
		hintLabel.Visible = false
	end
	if currentStep ~= "Search" then
		clearGuide()
	end
end

function OnboardingController.Init()
	local gui = Instance.new("ScreenGui")
	gui.Name = "OnboardingHint"
	gui.ResetOnSpawn = false
	gui.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
	hintLabel = Instance.new("TextLabel")
	hintLabel.Name = "HintLabel"
	hintLabel.AnchorPoint = Vector2.new(0.5, 0)
	hintLabel.Position = UDim2.new(0.5, 0, 0, 56)
	hintLabel.Size = UDim2.fromOffset(420, 40)
	hintLabel.BackgroundColor3 = Color3.fromRGB(25, 30, 50)
	hintLabel.BackgroundTransparency = 0.2
	hintLabel.Font = Enum.Font.FredokaOne
	hintLabel.TextSize = 18
	hintLabel.TextColor3 = GUIDE_COLOR
	hintLabel.TextWrapped = true
	hintLabel.Visible = false
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = hintLabel
	hintLabel.Parent = gui
	gui.Parent = player:WaitForChild("PlayerGui")
end

function OnboardingController.Start()
	StateController.OnChanged(onState)
	Remotes.GetEvent(Remotes.Events.Scavenge_PartRevealed).OnClientEvent:Connect(onRevealed)
	task.spawn(function()
		while true do
			if currentStep == "Search" then
				updateGuide()
			end
			task.wait(RETARGET_SECONDS)
		end
	end)
end

return OnboardingController
