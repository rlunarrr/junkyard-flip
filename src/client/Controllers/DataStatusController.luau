--!strict
--[[
  DataStatusController
  Purpose:  Full-screen "Loading your garage..." cover while the server loads this player's saved
            data, and a "couldn't load" message if loading fails (the server then kicks with the
            same advice; nothing is lost). Reads the DataStatus player attribute set by DataService.
  Doc:      Development guideline, section 3 (Saving), 10.3 (Every screen)
  Uses:     Players.LocalPlayer attribute DataStatus ("Loading" | "Ready" | "Failed")
  Used by:  Client bootstrap
  UI:       PlayerGui/DataStatus/{Cover, Title, Detail}
]]

local Players = game:GetService("Players")

local STATUS_ATTRIBUTE = "DataStatus"
local SLOW_LOAD_SECONDS = 8

local DataStatusController = {}

local player = Players.LocalPlayer
local gui: ScreenGui
local title: TextLabel
local detail: TextLabel

local function build()
	gui = Instance.new("ScreenGui")
	gui.Name = "DataStatus"
	gui.ResetOnSpawn = false
	gui.IgnoreGuiInset = true
	gui.DisplayOrder = 1000
	gui.ZIndexBehavior = Enum.ZIndexBehavior.Sibling

	local cover = Instance.new("Frame")
	cover.Name = "Cover"
	cover.Size = UDim2.fromScale(1, 1)
	cover.BackgroundColor3 = Color3.fromRGB(24, 22, 20)
	cover.BorderSizePixel = 0
	cover.Active = true -- swallow input underneath
	cover.Parent = gui

	title = Instance.new("TextLabel")
	title.Name = "Title"
	title.AnchorPoint = Vector2.new(0.5, 0.5)
	title.Position = UDim2.fromScale(0.5, 0.45)
	title.Size = UDim2.new(0.9, 0, 0, 48)
	title.BackgroundTransparency = 1
	title.Font = Enum.Font.GothamBold
	title.TextScaled = true
	title.TextColor3 = Color3.fromRGB(245, 200, 60)
	title.Text = "Loading your garage..."
	title.Parent = cover

	detail = Instance.new("TextLabel")
	detail.Name = "Detail"
	detail.AnchorPoint = Vector2.new(0.5, 0)
	detail.Position = UDim2.fromScale(0.5, 0.52)
	detail.Size = UDim2.new(0.8, 0, 0, 60)
	detail.BackgroundTransparency = 1
	detail.Font = Enum.Font.Gotham
	detail.TextSize = 20
	detail.TextWrapped = true
	detail.TextColor3 = Color3.fromRGB(220, 220, 220)
	detail.Text = ""
	detail.Parent = cover

	gui.Parent = player:WaitForChild("PlayerGui")
end

local function update()
	local status = player:GetAttribute(STATUS_ATTRIBUTE)
	if status == "Ready" then
		gui.Enabled = false
	elseif status == "Failed" then
		gui.Enabled = true
		title.Text = "Couldn't load your garage"
		detail.Text = "Roblox saving is busy right now. Your progress is safe. Please rejoin in a minute."
	else
		gui.Enabled = true
		title.Text = "Loading your garage..."
	end
end

function DataStatusController.Init()
	build()
end

function DataStatusController.Start()
	update()
	player:GetAttributeChangedSignal(STATUS_ATTRIBUTE):Connect(update)
	task.delay(SLOW_LOAD_SECONDS, function()
		if player:GetAttribute(STATUS_ATTRIBUTE) ~= "Ready" and player:GetAttribute(STATUS_ATTRIBUTE) ~= "Failed" then
			detail.Text =
				"Still loading. Your garage may still be closing on another server; this can take up to a minute."
		end
	end)
end

return DataStatusController
