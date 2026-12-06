--!strict
--[[
  UI/Platform
  Purpose:  Which device the player is on right now (touch, gamepad, keyboard and mouse, console
            TV) and how big the UI should be. Tells listeners when the player switches, so button
            hints change from "G" to the gamepad glyph the moment a controller is touched.
  Doc:      Development guideline, section 10.4 (Input and devices)
  Uses:     UserInputService, GuiService, Workspace.CurrentCamera
  Used by:  UI/Kit, UI/Skin, UIController, OnboardingController
]]

local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

export type InputKind = "Touch" | "Gamepad" | "KeyboardMouse"

local Platform = {}

local changed = Instance.new("BindableEvent")
local current: InputKind = "KeyboardMouse"

local GAMEPAD_INPUTS = {
	[Enum.UserInputType.Gamepad1] = true,
	[Enum.UserInputType.Gamepad2] = true,
	[Enum.UserInputType.Gamepad3] = true,
	[Enum.UserInputType.Gamepad4] = true,
}

local function kindFor(inputType: Enum.UserInputType): InputKind?
	if inputType == Enum.UserInputType.Touch then
		return "Touch"
	elseif GAMEPAD_INPUTS[inputType] then
		return "Gamepad"
	elseif
		inputType == Enum.UserInputType.Keyboard
		or inputType == Enum.UserInputType.MouseButton1
		or inputType == Enum.UserInputType.MouseButton2
		or inputType == Enum.UserInputType.MouseMovement
		or inputType == Enum.UserInputType.MouseWheel
	then
		return "KeyboardMouse"
	end
	return nil
end

local function set(kind: InputKind?)
	if kind and kind ~= current then
		current = kind
		changed:Fire(kind)
	end
end

function Platform.Input(): InputKind
	return current
end

function Platform.IsConsole(): boolean
	return GuiService:IsTenFootInterface()
end

function Platform.IsTouch(): boolean
	return current == "Touch"
end

function Platform.IsGamepad(): boolean
	return current == "Gamepad"
end

-- Small screens (phones) get compact layouts.
function Platform.IsCompact(): boolean
	local camera = Workspace.CurrentCamera
	if not camera then
		return false
	end
	local size = camera.ViewportSize
	return math.min(size.X, size.Y) < 500
end

-- UI scale for our own roots: phones stay at >= 0.85 so 44 px targets stay thumb-sized,
-- TVs get bigger text for 10-foot viewing.
function Platform.Scale(): number
	local camera = Workspace.CurrentCamera
	if not camera then
		return 1
	end
	local size = camera.ViewportSize
	if Platform.IsConsole() then
		return math.clamp(size.Y / 720, 1.2, 1.6)
	end
	local scale = math.min(size.X / 1280, size.Y / 720)
	return math.clamp(scale, 0.85, 1.25)
end

-- Button hint text for an action on the current device, or nil to hide the hint (touch).
local GAMEPAD_GLYPHS: { [Enum.KeyCode]: string } = {
	[Enum.KeyCode.ButtonA] = "Ⓐ",
	[Enum.KeyCode.ButtonB] = "Ⓑ",
	[Enum.KeyCode.ButtonX] = "Ⓧ",
	[Enum.KeyCode.ButtonY] = "Ⓨ",
	[Enum.KeyCode.ButtonL1] = "LB",
	[Enum.KeyCode.ButtonR1] = "RB",
	[Enum.KeyCode.ButtonSelect] = "View",
	[Enum.KeyCode.DPadLeft] = "◀",
	[Enum.KeyCode.DPadRight] = "▶",
	[Enum.KeyCode.DPadUp] = "▲",
	[Enum.KeyCode.DPadDown] = "▼",
}
function Platform.Hint(key: Enum.KeyCode?, pad: Enum.KeyCode?): string?
	if current == "Touch" then
		return nil
	elseif current == "Gamepad" then
		return if pad then GAMEPAD_GLYPHS[pad] or pad.Name else nil
	end
	if not key then
		return nil
	end
	local name = key.Name
	if name == "Escape" then
		return "Esc"
	end
	return name
end

function Platform.OnChanged(listener: (InputKind) -> ()): RBXScriptConnection
	return changed.Event:Connect(listener)
end

function Platform.Start()
	set(kindFor(UserInputService:GetLastInputType()))
	if current ~= "Gamepad" and UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled then
		set("Touch")
	end
	if Platform.IsConsole() then
		set("Gamepad")
	end
	UserInputService.LastInputTypeChanged:Connect(function(inputType)
		set(kindFor(inputType))
	end)
end

return Platform
