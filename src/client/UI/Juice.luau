--!strict
--[[
  UI/Juice
  Purpose:  Small motion helpers that make the UI feel alive: panel pop-in with overshoot,
            punches, pulses, number count-ups with a green flash, floating "+$" text, confetti,
            and a tiny camera shake (Heavy Haul hook-up and legendary reveals only).
            Turned down automatically when the player picks "Reduce effects" or graphics are low.
  Doc:      Development guideline, section 10.1 (Motion), 11.3 (Game feel checklist)
  Uses:     UI/Theme, TweenService, UserGameSettings (graphics quality)
  Used by:  UI/Skin, UI/Kit, UIController, OnboardingController, FXController
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Theme = require(script.Parent.Theme)

local Juice = {}

local reduced = false

function Juice.SetReduced(on: boolean)
	reduced = on
end

-- True when particles and shakes should be turned down (setting or low graphics quality).
function Juice.IsReduced(): boolean
	if reduced then
		return true
	end
	local ok, level = pcall(function()
		return UserSettings():GetService("UserGameSettings").SavedQualityLevel
	end)
	if ok and level ~= Enum.SavedQualitySetting.Automatic then
		return level.Value <= 3
	end
	return false
end

-- Roblox honours only one UIScale per object, so every effect shares it (the newest tween wins).
local function scaleOf(object: GuiObject, _purpose: string?): UIScale
	local scale = object:FindFirstChildOfClass("UIScale")
	if scale then
		return scale
	end
	local made = Instance.new("UIScale")
	made.Name = "JuiceScale"
	made.Parent = object
	return made
end
Juice.ScaleOf = scaleOf

-- Panels open in 0.2 s from 90% with a slight overshoot (section 10.1)
function Juice.Open(object: GuiObject)
	local scale = scaleOf(object, "OpenScale")
	scale.Scale = Theme.Motion.OpenFromScale
	object.Visible = true
	TweenService:Create(scale, Theme.Motion.Open, { Scale = 1 }):Play()
end

function Juice.Close(object: GuiObject, onClosed: (() -> ())?)
	local scale = scaleOf(object, "OpenScale")
	local tween = TweenService:Create(scale, Theme.Motion.Close, { Scale = Theme.Motion.OpenFromScale })
	tween.Completed:Once(function(state)
		if state == Enum.PlaybackState.Completed then
			object.Visible = false
			scale.Scale = 1
			if onClosed then
				onClosed()
			end
		end
	end)
	tween:Play()
end

-- Quick scale bump, e.g. the cash counter when money arrives.
function Juice.Punch(object: GuiObject, amount: number?)
	local scale = scaleOf(object, "PunchScale")
	scale.Scale = 1 + (amount or 0.12)
	TweenService:Create(scale, Theme.Motion.Release, { Scale = 1 }):Play()
end

-- Gentle breathing pulse to draw the eye (Sell button, onboarding target). Returns a stop function.
function Juice.Pulse(object: GuiObject, amount: number?): () -> ()
	local scale = scaleOf(object, "PulseScale")
	local tween = TweenService:Create(
		scale,
		TweenInfo.new(0.55, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
		{ Scale = 1 + (amount or 0.06) }
	)
	tween:Play()
	return function()
		tween:Cancel()
		scale.Scale = 1
	end
end

-- Numbers count up rather than jump, and flash green when they grow (section 11.3)
function Juice.CountUp(
	label: TextLabel | TextButton,
	from: number,
	to: number,
	format: (number) -> string,
	info: TweenInfo?
): NumberValue
	local target = label :: any -- TextLabel or TextButton: both have Text and TextColor3
	local value = label:FindFirstChild("CountValue") :: NumberValue?
	if not value then
		local made = Instance.new("NumberValue")
		made.Name = "CountValue"
		made.Value = from
		made.Parent = label
		made.Changed:Connect(function()
			target.Text = format(made.Value)
		end)
		value = made
	end
	local counter = value :: NumberValue
	TweenService:Create(counter, info or Theme.Motion.CountUp, { Value = to }):Play()
	if to > from then
		if label:GetAttribute("FlashBase") == nil then
			label:SetAttribute("FlashBase", target.TextColor3)
		end
		local original = label:GetAttribute("FlashBase") :: Color3
		target.TextColor3 = Theme.Color.Cash
		TweenService:Create(label, TweenInfo.new(0.8, Enum.EasingStyle.Quad), { TextColor3 = original }):Play()
	end
	return counter
end

-- Text that floats up and fades, e.g. "+$120" next to the cash counter.
function Juice.Float(parent: GuiObject | LayerCollector, text: string, position: UDim2, color: Color3, size: number?)
	local label = Instance.new("TextLabel")
	label.Name = "CashEarnedFloat"
	label.BackgroundTransparency = 1
	label.AnchorPoint = Vector2.new(0, 0.5)
	label.Position = position
	label.Size = UDim2.fromOffset(200, 40)
	label.FontFace = Theme.Font.Heading
	label.TextSize = size or 28
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextColor3 = color
	label.Text = text
	label.ZIndex = 50
	local stroke = Instance.new("UIStroke")
	stroke.Color = Theme.Color.Ink
	stroke.Thickness = 2.5
	stroke.Parent = label
	label.Parent = parent
	local scale = scaleOf(label, "PunchScale")
	scale.Scale = 0.6
	TweenService:Create(scale, Theme.Motion.Release, { Scale = 1 }):Play()
	local info = TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
	TweenService:Create(label, info, {
		Position = position - UDim2.fromOffset(0, 46),
		TextTransparency = 1,
	}):Play()
	TweenService:Create(stroke, info, { Transparency = 1 }):Play()
	task.delay(1.3, function()
		label:Destroy()
	end)
end

-- Confetti burst from a point (sales records, level ups). Frames only, cleaned up after 2 s.
local CONFETTI_COLORS = {
	Theme.Color.Accent,
	Theme.Color.Positive,
	Theme.Color.Info,
	Theme.Color.Danger,
	Theme.Color.Rust,
	Color3.fromRGB(190, 110, 255),
}
function Juice.Confetti(parent: GuiObject | LayerCollector, origin: UDim2, count: number?)
	local random = Random.new()
	local amount = count or 40
	if Juice.IsReduced() then
		amount = math.floor(amount / 3)
	end
	for _ = 1, amount do
		local bit = Instance.new("Frame")
		bit.Name = "Confetti"
		bit.BorderSizePixel = 0
		bit.AnchorPoint = Vector2.new(0.5, 0.5)
		bit.Size = UDim2.fromOffset(random:NextInteger(6, 11), random:NextInteger(10, 16))
		bit.Position = origin
		bit.Rotation = random:NextNumber(0, 360)
		bit.BackgroundColor3 = CONFETTI_COLORS[random:NextInteger(1, #CONFETTI_COLORS)]
		bit.ZIndex = 60
		bit.Parent = parent
		local angle = random:NextNumber(-math.pi, 0)
		local power = random:NextNumber(120, 300)
		local peak = origin + UDim2.fromOffset(math.cos(angle) * power, math.sin(angle) * power)
		local fall = peak + UDim2.fromOffset(random:NextNumber(-40, 40), random:NextNumber(140, 260))
		local up = TweenService:Create(
			bit,
			TweenInfo.new(0.45, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
			{ Position = peak, Rotation = bit.Rotation + random:NextNumber(-180, 180) }
		)
		up.Completed:Once(function()
			TweenService:Create(
				bit,
				TweenInfo.new(1.2, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
				{ Position = fall, BackgroundTransparency = 1, Rotation = bit.Rotation + random:NextNumber(-360, 360) }
			):Play()
		end)
		up:Play()
		task.delay(1.8, function()
			bit:Destroy()
		end)
	end
end

-- Small camera shake through Humanoid.CameraOffset, so it works with the default camera.
-- Only for Heavy Haul hook-up and legendary reveals (section 11.3).
local shakeToken = 0
function Juice.Shake(magnitude: number, seconds: number)
	if Juice.IsReduced() then
		magnitude *= 0.3
	end
	local character = Players.LocalPlayer.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	shakeToken += 1
	local token = shakeToken
	local started = os.clock()
	local random = Random.new()
	local connection: RBXScriptConnection
	connection = RunService.RenderStepped:Connect(function()
		local t = os.clock() - started
		if token ~= shakeToken or t >= seconds or not humanoid.Parent then
			connection:Disconnect()
			if token == shakeToken then
				humanoid.CameraOffset = Vector3.zero
			end
			return
		end
		local falloff = 1 - t / seconds
		humanoid.CameraOffset = Vector3.new(
			random:NextNumber(-1, 1),
			random:NextNumber(-1, 1),
			random:NextNumber(-1, 1)
		) * magnitude * falloff
	end)
end

return Juice
