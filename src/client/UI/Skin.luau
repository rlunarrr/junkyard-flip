--!strict
--[[
  UI/Skin
  Purpose:  Gives every ScreenGui in the game the house style without touching each controller:
            - maps the graybox palette (Theme.Legacy) to the theme, also when code recolours later
            - buttons: dark outline, darker lip, press shrink to 95% / hover grow, click sound,
              gamepad selection ring, chunky font
            - panels (old navy colour): outline and soft top-light gradient
            - text: Fredoka One for headings and numbers, Builder Sans for small body text,
              never below 14 px
            - scroll bars in the accent colour
            Anything made with UI/Kit is already styled and marked SkinDone. Set the attribute
            SkinIgnore = true on a ScreenGui or GuiObject to keep the skin off it (map drawings).
  Doc:      Development guideline, section 10.1 (Style guide), 10.4 (gamepad), 11.3 (button feel)
  Uses:     UI/Theme, UI/Juice, SoundController
  Used by:  UIController (starts it first), UI/Kit
]]

local Players = game:GetService("Players")
local TweenService = game:GetService("TweenService")

local Theme = require(script.Parent.Theme)
local Juice = require(script.Parent.Juice)

local C = Theme.Color

local Skin = {}

local SoundController: any = nil
local function playClick(button: GuiButton)
	if not SoundController then
		local ok, module = pcall(function()
			return require(script.Parent.Parent.Controllers.SoundController) :: any
		end)
		SoundController = if ok then module else false
	end
	local slot = button:GetAttribute("ClickSound")
	if SoundController and slot ~= "" then
		SoundController.Play(if typeof(slot) == "string" then slot else "UiClick")
	end
end

-- Gamepad selection ring, shared by every button
local selectionRing = Instance.new("Frame")
selectionRing.Name = "SelectionRing"
selectionRing.BackgroundTransparency = 1
selectionRing.Size = UDim2.new(1, 10, 1, 10)
selectionRing.Position = UDim2.fromOffset(-5, -5)
do
	local corner = Instance.new("UICorner")
	corner.CornerRadius = UDim.new(0, Theme.Size.Corner + 4)
	corner.Parent = selectionRing
	local stroke = Instance.new("UIStroke")
	stroke.Color = C.Accent
	stroke.Thickness = 3.5
	stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
	stroke.Parent = selectionRing
end
Skin.SelectionRing = selectionRing

local function legacy(color: Color3): Color3?
	return Theme.Legacy[color:ToHex()]
end

-- Roblox's own guis that live in PlayerGui: never restyle these.
local FOREIGN_GUIS = {
	TouchGui = true,
	Freecam = true,
	BubbleChat = true,
	ProximityPrompts = true,
}

local function ignored(object: Instance): boolean
	local current: Instance? = object
	while current do
		if current:GetAttribute("SkinIgnore") == true then
			return true
		end
		-- Map drawings (minimap clip, full map world) keep their own colours
		if current ~= object and (current:IsA("CanvasGroup") or current.Name == "World") then
			return true
		end
		if current:IsA("ScreenGui") and FOREIGN_GUIS[current.Name] then
			return true
		end
		if current:IsA("PlayerGui") then
			return false
		end
		current = current.Parent
	end
	return false
end

-- Keep legacy colours mapped when code sets them again later (e.g. GREEN/GREY on refresh)
local function watchColor(object: GuiObject)
	local mapped = legacy(object.BackgroundColor3)
	if mapped then
		object.BackgroundColor3 = mapped
	end
	object:GetPropertyChangedSignal("BackgroundColor3"):Connect(function()
		local again = legacy(object.BackgroundColor3)
		if again then
			object.BackgroundColor3 = again
		end
	end)
end

local function hasChild(object: Instance, className: string): boolean
	return object:FindFirstChildOfClass(className) ~= nil
end

local function fixFont(object: TextLabel | TextButton | TextBox)
	-- Old code sets Font = FredokaOne everywhere; body-size text reads better in Builder Sans
	if object.Font == Enum.Font.FredokaOne or object.Font == Enum.Font.GothamBold then
		if object.TextSize < 16 and not object:IsA("TextButton") then
			object.FontFace = Theme.Font.BodyBold
		end
	end
	if not object.TextScaled and object.TextSize < Theme.Size.MinText then
		object.TextSize = Theme.Size.MinText
	end
end

-- Button feel: lip, outline, press/hover motion, click sound, selection ring.
function Skin.DecorateButton(button: GuiButton)
	if button:GetAttribute("SkinButton") then
		return
	end
	button:SetAttribute("SkinButton", true)
	button.AutoButtonColor = false
	button.SelectionImageObject = selectionRing
	local solid = button.BackgroundTransparency < 0.9
	if solid then
		if not hasChild(button, "UICorner") then
			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0, Theme.Size.SmallCorner + 2)
			corner.Parent = button
		end
		if not hasChild(button, "UIStroke") then
			local stroke = Instance.new("UIStroke")
			stroke.Color = C.Ink
			stroke.Thickness = Theme.Size.Stroke
			stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
			stroke.Parent = button
		end
		if not hasChild(button, "UIGradient") then
			-- Multiplier gradient: bright face, a darker lip at the bottom (works with any colour)
			local gradient = Instance.new("UIGradient")
			gradient.Name = "Lip"
			gradient.Rotation = 90
			gradient.Color = ColorSequence.new({
				ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1)),
				ColorSequenceKeypoint.new(0.8, Color3.fromRGB(228, 228, 228)),
				ColorSequenceKeypoint.new(0.83, Color3.fromRGB(150, 150, 150)),
				ColorSequenceKeypoint.new(1, Color3.fromRGB(140, 140, 140)),
			})
			gradient.Parent = button
		end
	end
	if button:IsA("TextButton") then
		if button.Font == Enum.Font.FredokaOne or button.Font == Enum.Font.Legacy or button.Font == Enum.Font.SourceSans then
			button.FontFace = Theme.Font.Heading
		end
		if not button.TextScaled and button.TextSize < Theme.Size.MinText then
			button.TextSize = Theme.Size.MinText
		end
		if button.TextStrokeTransparency >= 1 and solid then
			button.TextStrokeColor3 = C.Ink
			button.TextStrokeTransparency = 0.75
		end
	end

	local scale = Juice.ScaleOf(button, "PressScale")
	local hovered = false
	local pressed = false
	local function settle()
		local target = if pressed then Theme.Motion.PressScale elseif hovered then Theme.Motion.HoverScale else 1
		TweenService:Create(scale, if pressed then Theme.Motion.Press else Theme.Motion.Release, { Scale = target }):Play()
	end
	button.InputBegan:Connect(function(input)
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
			or input.KeyCode == Enum.KeyCode.ButtonA
		then
			pressed = true
			settle()
		end
	end)
	button.InputEnded:Connect(function(input)
		if
			input.UserInputType == Enum.UserInputType.MouseButton1
			or input.UserInputType == Enum.UserInputType.Touch
			or input.KeyCode == Enum.KeyCode.ButtonA
		then
			pressed = false
			settle()
		end
	end)
	button.MouseEnter:Connect(function()
		hovered = true
		settle()
	end)
	button.MouseLeave:Connect(function()
		hovered, pressed = false, false
		settle()
	end)
	button.SelectionGained:Connect(function()
		hovered = true
		settle()
	end)
	button.SelectionLost:Connect(function()
		hovered = false
		settle()
	end)
	button.Activated:Connect(function()
		playClick(button)
	end)
end

local function decorate(object: Instance)
	if not object:IsA("GuiObject") then
		if object:IsA("ScreenGui") and not object:GetAttribute("SkinIgnore") and not FOREIGN_GUIS[object.Name] then
			object.ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets
		end
		return
	end
	if object:GetAttribute("SkinDone") then
		return
	end
	if ignored(object) then
		return
	end
	object:SetAttribute("SkinDone", true)

	if object:IsA("GuiButton") then
		watchColor(object)
		Skin.DecorateButton(object)
		return
	end
	if object:IsA("TextLabel") or object:IsA("TextBox") then
		fixFont(object)
	end
	if object:IsA("ScrollingFrame") then
		object.ScrollBarImageColor3 = C.Accent
		object.ScrollBarImageTransparency = 0.1
	end
	if object.BackgroundTransparency < 1 then
		local wasPanel = object.BackgroundColor3:ToHex() == "191e32"
		if legacy(object.BackgroundColor3) then
			watchColor(object)
		end
		if wasPanel and (object:IsA("Frame") or object:IsA("ScrollingFrame") or object:IsA("TextLabel")) then
			if not hasChild(object, "UIStroke") then
				local stroke = Instance.new("UIStroke")
				stroke.Color = C.Ink
				stroke.Thickness = Theme.Size.Stroke
				stroke.ApplyStrokeMode = Enum.ApplyStrokeMode.Border
				stroke.Parent = object
			end
			if not hasChild(object, "UIGradient") then
				local gradient = Instance.new("UIGradient")
				gradient.Rotation = 90
				gradient.Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(200, 205, 215))
				gradient.Parent = object
			end
		end
	end
end

-- Children of a UICorner-less legacy object may arrive before attributes are set; deferring one
-- frame lets the creating code finish setting properties first.
local function decorateDeferred(object: Instance)
	task.defer(function()
		if object.Parent then
			decorate(object)
		end
	end)
end

function Skin.Start()
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	for _, object in playerGui:GetDescendants() do
		decorate(object)
	end
	playerGui.DescendantAdded:Connect(decorateDeferred)
end

return Skin
