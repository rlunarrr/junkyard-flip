--!strict
--[[
  CrewController
  Purpose:  Crew Boost badge next to the cash counter ("Crew x1.2" with friend avatars, or
            "Invite a friend: +10%" that opens the invite prompt), the Invite button on the left
            edge, and the Golden Pile ticket button. Display only: the server decides the boost.
  Doc:      Development guideline, section 6.1 (Crew Boost), 6.3 (Invite rewards), 10.2 (HUD layout)
  Uses:     StateController, Remotes (Crew_InviteOpened, Scavenge_ArmGoldenPile), SocialService
  Used by:  Client bootstrap
  UI:       PlayerGui/CrewHUD/{CrewBadge, InviteButton, GoldenPileButton}
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local SocialService = game:GetService("SocialService")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)
local StateController = require(script.Parent.StateController)

local GOLD = Color3.fromRGB(230, 170, 30)
local GREEN = Color3.fromRGB(60, 170, 80)
local BLUE = Color3.fromRGB(60, 110, 200)
local AVATAR_SIZE = 28
local MAX_AVATARS = 4

local CrewController = {}

local player = Players.LocalPlayer
local badge: TextButton
local badgeText: TextLabel
local avatars: Frame
local goldenButton: TextButton
local shownFriends = ""
local thumbnails: { [number]: string } = {}

local function create(className: string, props: { [string]: any }, parent: Instance?): any
	local instance = Instance.new(className)
	for key, value in props do
		(instance :: any)[key] = value
	end
	if className == "Frame" or className == "TextButton" or className == "ImageLabel" then
		local corner = Instance.new("UICorner")
		corner.CornerRadius = UDim.new(0, if className == "ImageLabel" then AVATAR_SIZE else 12)
		corner.Parent = instance
	end
	instance.Parent = parent
	return instance
end

local function textButton(
	name: string,
	text: string,
	color: Color3,
	position: UDim2,
	size: UDim2,
	parent: Instance
): TextButton
	return create("TextButton", {
		Name = name,
		Text = text,
		TextSize = 16,
		Font = Enum.Font.FredokaOne,
		TextColor3 = Color3.new(1, 1, 1),
		BackgroundColor3 = color,
		Position = position,
		Size = size, -- 44 px tall touch targets (section 10.1)
		AutoButtonColor = true,
	}, parent)
end

local function openInvite()
	task.spawn(function()
		local ok, canInvite = pcall(function()
			return SocialService:CanSendGameInviteAsync(player)
		end)
		if ok and canInvite then
			Remotes.GetFunction(Remotes.Functions.Crew_InviteOpened):InvokeServer()
			pcall(function()
				SocialService:PromptGameInvite(player)
			end)
		end
	end)
end

local function thumbnail(userId: number): string?
	if thumbnails[userId] then
		return thumbnails[userId]
	end
	local ok, image = pcall(function()
		return Players:GetUserThumbnailAsync(userId, Enum.ThumbnailType.HeadShot, Enum.ThumbnailSize.Size48x48)
	end)
	if ok then
		thumbnails[userId] = image
		return image
	end
	return nil
end

local function refreshAvatars(friends: { { UserId: number, Name: string } })
	local key = ""
	for _, friend in friends do
		key ..= `{friend.UserId},`
	end
	if key == shownFriends then
		return
	end
	shownFriends = key
	for _, child in avatars:GetChildren() do
		if child:IsA("ImageLabel") then
			child:Destroy()
		end
	end
	for index, friend in friends do
		if index > MAX_AVATARS then
			break
		end
		local image = create("ImageLabel", {
			Name = `Friend_{friend.UserId}`,
			Size = UDim2.fromOffset(AVATAR_SIZE, AVATAR_SIZE),
			BackgroundColor3 = BLUE,
			LayoutOrder = index,
		}, avatars)
		task.spawn(function()
			local content = thumbnail(friend.UserId)
			if content and image.Parent then
				image.Image = content
			end
		end)
	end
end

local function onState(state: Types.ClientState)
	local crew = state.Crew
	if not crew then
		return
	end
	if #crew.Friends == 0 then
		badgeText.Text = string.format("Invite a friend: +%d%%", math.floor(crew.NextFriendAdds * 100 + 0.5))
		badge.BackgroundColor3 = BLUE
	else
		local nextText = if crew.NextFriendAdds > 0
			then string.format("  (+%d%% next)", math.floor(crew.NextFriendAdds * 100 + 0.5))
			else "  (max)"
		badgeText.Text = string.format("Crew x%.1f", crew.Boost) .. nextText
		badge.BackgroundColor3 = GREEN
	end
	refreshAvatars(crew.Friends)

	goldenButton.Visible = state.GoldenPileTickets > 0
	goldenButton.Text = if state.GoldenPileArmed
		then `Golden Pile ready ({state.GoldenPileTickets}): search a pile`
		else `Golden Pile ticket x{state.GoldenPileTickets}: tap to use`
	goldenButton.BackgroundColor3 = if state.GoldenPileArmed then GREEN else GOLD
end

function CrewController.Init() end

function CrewController.Start()
	local gui = create("ScreenGui", {
		Name = "CrewHUD",
		ResetOnSpawn = false,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
	}, player:WaitForChild("PlayerGui"))

	-- Top left, next to the cash panel (UIController CashPanel is 260 px wide at x = 8)
	badge = textButton("CrewBadge", "", BLUE, UDim2.fromOffset(276, 8), UDim2.fromOffset(210, 76), gui)
	badge.Text = ""
	badgeText = create("TextLabel", {
		Name = "BadgeText",
		Text = "",
		TextSize = 18,
		Font = Enum.Font.FredokaOne,
		TextColor3 = Color3.new(1, 1, 1),
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(10, 4),
		Size = UDim2.new(1, -20, 0, 30),
		TextXAlignment = Enum.TextXAlignment.Left,
	}, badge)
	avatars = create("Frame", {
		Name = "Avatars",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(10, 38),
		Size = UDim2.new(1, -20, 0, AVATAR_SIZE),
	}, badge)
	create("UIListLayout", {
		FillDirection = Enum.FillDirection.Horizontal,
		Padding = UDim.new(0, 4),
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, avatars)
	badge.Activated:Connect(openInvite)

	-- Left edge, under Garage / Storage / Upgrades (section 10.2: "... Shop, Invite")
	local invite = textButton("InviteButton", "Invite", GREEN, UDim2.fromOffset(8, 316), UDim2.fromOffset(120, 44), gui)
	invite.Activated:Connect(openInvite)

	goldenButton = textButton("GoldenPileButton", "", GOLD, UDim2.fromOffset(8, 366), UDim2.fromOffset(250, 44), gui)
	goldenButton.TextWrapped = true
	goldenButton.TextSize = 14
	goldenButton.Visible = false
	goldenButton.Activated:Connect(function()
		local state = StateController.Get()
		local arm = not (state and state.GoldenPileArmed)
		task.spawn(function()
			Remotes.GetFunction(Remotes.Functions.Scavenge_ArmGoldenPile):InvokeServer(arm) -- server toasts the result
		end)
	end)

	StateController.OnChanged(onState)
end

return CrewController
