--!strict
--[[
  OnboardingController
  Purpose:  The first minute, from joining to the first sale and the first drive, with no text
            walls and no forced screens (section 10.3):
            - Search: a glowing guide line and bouncing marker lead to the nearest scrap pile
            - Fit: an arrow points at the Garage button, then the glowing socket, then the part
            - Sell: an arrow points at the Garage button, then the SELL button
            - Drive (right after the first sale, this session): Garage -> Drive tab -> tow truck,
              done when the player sits in the driver's seat
            One short hint card (bottom centre) says what to do, worded for the player's device.
            The server decides the Search/Fit/Sell step; this only shows the way.
  Doc:      Development guideline, section 4.1 step 6 (First 60 seconds), 10.3 (Onboarding)
  Uses:     StateController, UIController (GetTarget, IsSheetOpen, IsPickerOpen, GetGarageTab),
            SoundController, UI/Theme, UI/Kit, UI/Juice, UI/Platform, CollectionService tag ScavengeSource
  Used by:  Client bootstrap
  UI:       PlayerGui/Onboarding/{HintCard, Pointer, Ring}, PlayerGui/OnboardingMarker (world)
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Types = require(ReplicatedStorage.Shared.Types)
local Remotes = require(ReplicatedStorage.Shared.Remotes)
local StateController = require(script.Parent.StateController)
local UIController = require(script.Parent.UIController)
local SoundController = require(script.Parent.SoundController)

local UI = script.Parent.Parent.UI
local Theme = require(UI.Theme)
local Kit = require(UI.Kit)
local Juice = require(UI.Juice)
local Platform = require(UI.Platform)

local C = Theme.Color
local GUIDE_COLOR = C.Accent
local RETARGET_SECONDS = 1
local SKIP_SEARCHED_SECONDS = 90
local DONE_SECONDS = 4

local OnboardingController = {}

local player = Players.LocalPlayer
local gui: ScreenGui
local hintCard: Frame
local hintIcon: TextLabel
local hintText: TextLabel
local stepDots: TextLabel
local pointer: TextLabel
local pointerNudge: UIScale
local ring: Frame

local serverStep: string? = nil -- "Search" | "Fit" | "Sell" from the server, nil after the first sale
local driveStep = false -- client-only: first drive, right after the first sale
local sawServerSteps = false
local lastHint = ""

-- ===== World guide (Search step) =====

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

local function onRevealed(_part: any, sourcePosition: Vector3)
	if typeof(sourcePosition) ~= "Vector3" then
		return
	end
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
		if not instance:IsA("BasePart") or instance:GetAttribute("SourceType") ~= "Pile" then
			continue
		end
		local recently = searchedAt[instance]
		if recently and now - recently < SKIP_SEARCHED_SECONDS then
			continue
		end
		local distance = (instance.Position - from).Magnitude
		if distance < bestDistance then
			best, bestDistance = instance, distance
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
	if targetAttachment and targetAttachment.Parent == pile and playerAttachment and playerAttachment.Parent == root then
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

	-- Animated chevrons flowing toward the pile
	local beam = Instance.new("Beam")
	beam.Name = "OnboardingGuide"
	beam.Attachment0 = a0
	beam.Attachment1 = a1
	beam.Color = ColorSequence.new(GUIDE_COLOR)
	beam.Width0 = 0.8
	beam.Width1 = 0.8
	beam.FaceCamera = true
	beam.LightEmission = 1
	beam.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	beam.TextureMode = Enum.TextureMode.Wrap
	beam.TextureLength = 3
	beam.TextureSpeed = 2
	beam.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.7),
		NumberSequenceKeypoint.new(0.15, 0.25),
		NumberSequenceKeypoint.new(1, 0.1),
	})
	beam.Parent = root

	local marker = Instance.new("BillboardGui")
	marker.Name = "OnboardingMarker"
	marker.Size = UDim2.fromOffset(170, 80)
	marker.StudsOffset = Vector3.new(0, pile.Size.Y / 2 + 4, 0)
	marker.AlwaysOnTop = true
	marker.Adornee = pile
	marker.ResetOnSpawn = false
	local holder = Kit.new("Frame", { Name = "Bounce", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) }, marker)
	local label = Kit.Label("SEARCH HERE", 22, holder, {
		Heading = true,
		Align = Enum.TextXAlignment.Center,
		Color = GUIDE_COLOR,
		Stroke = true,
		Height = 30,
	})
	label.Position = UDim2.fromOffset(0, 4)
	local arrow = Kit.Label("▼", 34, holder, {
		Heading = true,
		Align = Enum.TextXAlignment.Center,
		Color = GUIDE_COLOR,
		Stroke = true,
		Height = 40,
	})
	arrow.Position = UDim2.fromOffset(0, 32)
	TweenService:Create(holder, TweenInfo.new(0.5, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
		Position = UDim2.fromOffset(0, -10),
	}):Play()
	marker.Parent = player:WaitForChild("PlayerGui")

	playerAttachment, targetAttachment, guideBeam, guideMarker = a0, a1, beam, marker
end

-- ===== Screen pointer =====

local function searchHint(): string
	local input = Platform.Input()
	if input == "Touch" then
		return "Follow the yellow line, then hold the SEARCH button on the pile"
	elseif input == "Gamepad" then
		return "Follow the yellow line, then hold Ⓧ on the pile"
	end
	return "Follow the yellow line, then hold E on the pile"
end

-- What to point at and say right now.
local function currentTarget(): (string?, string?, GuiObject?)
	if serverStep == "Search" then
		return "1/3", searchHint(), nil
	elseif serverStep == "Fit" then
		if not UIController.IsSheetOpen("Garage") then
			return "2/3", "You found a part! Open your Garage", UIController.GetTarget("GarageButton")
		elseif UIController.GetGarageTab() ~= "Parts" then
			return "2/3", "Open the Parts tab", UIController.GetTarget("GarageButton")
		elseif UIController.IsPickerOpen() then
			return "2/3", "Pick the part to fit it", UIController.GetTarget("PickerOption")
		end
		return "2/3", "Tap the glowing socket", UIController.GetTarget("Socket")
	elseif serverStep == "Sell" then
		if not UIController.IsSheetOpen("Garage") then
			return "3/3", "Your car is complete! Open your Garage", UIController.GetTarget("GarageButton")
		end
		return "3/3", "Sell it!", UIController.GetTarget("Sell")
	elseif driveStep then
		if not UIController.IsSheetOpen("Garage") then
			return "Bonus", "Take your tow truck for a spin: open the Garage", UIController.GetTarget("GarageButton")
		elseif UIController.GetGarageTab() ~= "Drive" then
			return "Bonus", "Open the Drive tab", UIController.GetTarget("DriveTab")
		end
		return "Bonus", "Drive your tow truck", UIController.GetTarget("TowTruck")
	end
	return nil, nil, nil
end

local function placePointer(target: GuiObject?)
	if not target or not target.Visible or target.AbsoluteSize.X < 1 or not target:IsDescendantOf(gui.Parent :: Instance) then
		pointer.Visible = false
		ring.Visible = false
		return
	end
	local position = target.AbsolutePosition
	local size = target.AbsoluteSize
	ring.Visible = true
	ring.Position = UDim2.fromOffset(position.X - 6, position.Y - 6)
	ring.Size = UDim2.fromOffset(size.X + 12, size.Y + 12)
	pointer.Visible = true
	if position.X + size.X < 260 then
		-- Left-edge targets (the rail): point from the right
		pointer.Text = "◀"
		pointer.AnchorPoint = Vector2.new(0, 0.5)
		pointer.Position = UDim2.fromOffset(position.X + size.X + 10, position.Y + size.Y / 2)
	else
		pointer.Text = "▼"
		pointer.AnchorPoint = Vector2.new(0.5, 1)
		pointer.Position = UDim2.fromOffset(position.X + size.X / 2, position.Y - 8)
	end
end

local function update()
	local dots, text, target = currentTarget()
	if not text then
		hintCard.Visible = false
		pointer.Visible = false
		ring.Visible = false
		return
	end
	if text ~= lastHint then
		lastHint = text
		hintText.Text = text
		stepDots.Text = dots or ""
		if not hintCard.Visible then
			Juice.Open(hintCard)
		else
			Juice.Punch(hintCard, 0.05)
		end
	end
	hintCard.Visible = true
	placePointer(target)
end

-- ===== Steps =====

local function finishDrive()
	if not driveStep then
		return
	end
	driveStep = false
	SoundController.Play("Jingle")
	UIController.ShowToast("You're all set! Find rarer parts and build faster cars.")
end

local function onState(state: Types.ClientState)
	local before = serverStep
	serverStep = state.Onboarding
	if serverStep then
		sawServerSteps = true
	end
	if before and before ~= serverStep then
		SoundController.Play("Jingle", { Volume = 0.6 })
	end
	-- The first sale just happened in this session: offer the first drive
	if before == "Sell" and serverStep == nil and sawServerSteps then
		task.delay(DONE_SECONDS, function()
			driveStep = true
		end)
	end
	if serverStep ~= "Search" then
		clearGuide()
	end
end

local function watchCharacter(character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10) :: Humanoid?
	if not humanoid then
		return
	end
	humanoid.Seated:Connect(function(seated, seatPart)
		if seated and seatPart and seatPart:IsA("VehicleSeat") then
			finishDrive()
		end
	end)
end

function OnboardingController.Init()
	gui = Kit.new("ScreenGui", {
		Name = "Onboarding",
		ResetOnSpawn = false,
		IgnoreGuiInset = false,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		DisplayOrder = 20,
	}, player:WaitForChild("PlayerGui"))

	-- Hint card: bottom centre, above the reveal card, clear of thumbstick and jump
	hintCard = Kit.new("Frame", {
		Name = "HintCard",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -128),
		Size = UDim2.fromOffset(400, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = C.Panel,
		BackgroundTransparency = 0.04,
		Visible = false,
	}, gui)
	hintCard:SetAttribute("SkinDone", true)
	Kit.Corner(hintCard, 18)
	Kit.Stroke(hintCard, C.Accent, 3)
	Kit.Padding(hintCard, 56, 14, 10, 10)
	hintIcon = Kit.Label("👉", 26, hintCard, { Heading = true, Align = Enum.TextXAlignment.Center, Name = "Icon" })
	hintIcon.AnchorPoint = Vector2.new(0, 0.5)
	hintIcon.Position = UDim2.new(0, -46, 0.5, 0)
	hintIcon.Size = UDim2.fromOffset(36, 36)
	hintText = Kit.Label("", 19, hintCard, { Heading = true, Wrap = true, Name = "HintLabel" })
	hintText.AutomaticSize = Enum.AutomaticSize.Y
	hintText.Size = UDim2.new(1, -50, 0, 24)
	stepDots = Kit.Chip(hintCard, "", C.Accent)
	stepDots.Name = "Step"
	stepDots.AnchorPoint = Vector2.new(1, 0.5)
	stepDots.Position = UDim2.new(1, 4, 0.5, 0)

	-- Pointer arrow and a ring around the target
	pointer = Kit.Label("▼", 40, gui, {
		Heading = true,
		Align = Enum.TextXAlignment.Center,
		Color = C.Accent,
		Stroke = true,
		Name = "Pointer",
		Height = 44,
	})
	pointer.Size = UDim2.fromOffset(44, 44)
	pointer.Visible = false
	pointer.ZIndex = 50
	pointerNudge = Juice.ScaleOf(pointer, "Nudge")
	TweenService:Create(pointerNudge, TweenInfo.new(0.45, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
		Scale = 1.25,
	}):Play()
	ring = Kit.new("Frame", { Name = "Ring", BackgroundTransparency = 1, Visible = false, ZIndex = 49 }, gui)
	ring:SetAttribute("SkinDone", true)
	Kit.Corner(ring, Theme.Size.Corner + 4)
	local ringStroke = Kit.Stroke(ring, C.Accent, 4)
	TweenService:Create(ringStroke, TweenInfo.new(0.5, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true), {
		Transparency = 0.6,
	}):Play()
end

function OnboardingController.Start()
	StateController.OnChanged(onState)
	Remotes.GetEvent(Remotes.Events.Scavenge_PartRevealed).OnClientEvent:Connect(onRevealed)
	if player.Character then
		task.spawn(watchCharacter, player.Character)
	end
	player.CharacterAdded:Connect(watchCharacter)
	Platform.OnChanged(function()
		lastHint = "" -- re-word the hint for the new device
	end)

	task.spawn(function()
		while true do
			if serverStep == "Search" then
				updateGuide()
			end
			task.wait(RETARGET_SECONDS)
		end
	end)
	RunService.Heartbeat:Connect(function()
		local hud = (gui.Parent :: Instance):FindFirstChild("HUD") :: ScreenGui?
		gui.Enabled = hud == nil or hud.Enabled -- hidden in build mode
		if gui.Enabled then
			update()
		end
	end)
end

return OnboardingController
