--!strict
--[[
  HeavyHaulController
  Purpose:  Heavy Haul on the client: the chat announcement (fixed template, no player text),
            and a small HUD card with the haul's state and distance, so solo players see the
            "needs 2 players" tag from anywhere. The bus itself carries a world marker
            (BillboardGui made by HeavyHaulService). Display only.
  Doc:      Development guideline, section 6.2 (Heavy Hauls), 6.5 (fixed chat templates)
  Uses:     Remotes (HeavyHaul_Status, HeavyHaul_Announced, HeavyHaul_RequestStatus), TextChatService
  Used by:  Client bootstrap
  UI:       PlayerGui/CrewHUD/HeavyHaulCard
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TextChatService = game:GetService("TextChatService")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)

local HeavyHaulController = {}

local player = Players.LocalPlayer
local card: TextLabel
local status: Types.HaulStatus? = nil

local function systemMessage(text: string)
	local channels = TextChatService:FindFirstChild("TextChannels")
	local general = channels and channels:FindFirstChild("RBXGeneral") :: TextChannel?
	if general then
		general:DisplaySystemMessage(`<font color="#FFC83C">{text}</font>`)
	end
end

local function render()
	local current = status
	if not current or not current.Active then
		card.Visible = false
		return
	end
	card.Visible = true
	local distanceText = ""
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root and current.Position then
		distanceText = ` · {math.floor((root.Position - current.Position).Magnitude)} studs`
	end
	local hooked = #current.Hooked
	if current.Phase == "Towing" then
		card.Text = if current.Paused
			then `Heavy Haul: waiting for both escorts{distanceText}`
			else `Heavy Haul on its way to {current.Destination}'s garage{distanceText}`
	else
		local names = if hooked > 0 then " (" .. table.concat(current.Hooked, ", ") .. ")" else ""
		card.Text =
			`HEAVY HAUL {current.TypeName}: needs {current.HooksNeeded} players · tow trucks {hooked}/{current.HooksNeeded}{names}{distanceText}`
	end
end

local function onStatus(newStatus: Types.HaulStatus?)
	if newStatus then
		status = newStatus
		render()
	end
end

function HeavyHaulController.Init() end

function HeavyHaulController.Start()
	local gui = player:WaitForChild("PlayerGui"):WaitForChild("CrewHUD") :: ScreenGui -- made by CrewController
	card = Instance.new("TextLabel")
	card.Name = "HeavyHaulCard"
	card.AnchorPoint = Vector2.new(0.5, 0)
	card.Position = UDim2.new(0.5, 0, 0, 56) -- under the toasts, top centre
	card.Size = UDim2.fromOffset(440, 40)
	card.BackgroundColor3 = Color3.fromRGB(25, 30, 50)
	card.BackgroundTransparency = 0.15
	card.TextColor3 = Color3.fromRGB(255, 210, 60)
	card.Font = Enum.Font.FredokaOne
	card.TextSize = 15
	card.TextWrapped = true
	card.Visible = false
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, 12)
	corner.Parent = card
	card.Parent = gui

	Remotes.GetEvent(Remotes.Events.HeavyHaul_Status).OnClientEvent:Connect(onStatus)
	Remotes.GetEvent(Remotes.Events.HeavyHaul_Announced).OnClientEvent
		:Connect(function(typeName: string, zoneName: string)
			if typeof(typeName) == "string" and typeof(zoneName) == "string" then
				systemMessage(`A Heavy Haul {typeName} wreck appeared in {zoneName}! Needs 2 players with tow trucks.`)
			end
		end)
	task.spawn(function()
		onStatus(Remotes.GetFunction(Remotes.Functions.HeavyHaul_RequestStatus):InvokeServer())
	end)

	-- Distance text, a few times a second
	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt)
		elapsed += dt
		if elapsed >= 0.25 then
			elapsed = 0
			if status and status.Active then
				render()
			end
		end
	end)
end

return HeavyHaulController
