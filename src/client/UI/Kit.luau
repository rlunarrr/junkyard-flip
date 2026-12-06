--!strict
--[[
  UI/Kit
  Purpose:  Building blocks for every screen, already in the house style: panels with a header
            strip and drop shadow, toy buttons (icon + label, darker lip, press/hover motion,
            click sound, gamepad selection ring), labels in the two fonts, chips, progress bars
            and rarity badges (colour + shape, for colour-blind players).
  Doc:      Development guideline, section 10.1 (Style guide), 10.3 (Every screen)
  Uses:     UI/Theme, UI/Skin (button behaviour), Config/Rarities
  Used by:  UIController, OnboardingController; other threads may use it for new screens
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Rarities = require(ReplicatedStorage.Shared.Config.Rarities)
local Theme = require(script.Parent.Theme)
local Skin = require(script.Parent.Skin)

local C = Theme.Color

local Kit = {}

function Kit.new(className: string, props: { [string]: any }?, parent: Instance?): any
	local instance = Instance.new(className)
	if props then
		for key, value in props do
			(instance :: any)[key] = value
		end
	end
	if parent then
		instance.Parent = parent
	end
	return instance
end
local new = Kit.new

function Kit.Corner(parent: Instance, radius: number?): UICorner
	return new("UICorner", { CornerRadius = UDim.new(0, radius or Theme.Size.Corner) }, parent)
end

function Kit.Stroke(parent: Instance, color: Color3?, thickness: number?): UIStroke
	return new("UIStroke", {
		Color = color or C.Ink,
		Thickness = thickness or Theme.Size.Stroke,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	}, parent)
end

function Kit.Padding(parent: Instance, left: number, right: number?, top: number?, bottom: number?): UIPadding
	return new("UIPadding", {
		PaddingLeft = UDim.new(0, left),
		PaddingRight = UDim.new(0, right or left),
		PaddingTop = UDim.new(0, top or left),
		PaddingBottom = UDim.new(0, bottom or top or left),
	}, parent)
end

function Kit.List(
	parent: Instance,
	gap: number?,
	horizontal: boolean?,
	align: Enum.HorizontalAlignment?
): UIListLayout
	return new("UIListLayout", {
		Padding = UDim.new(0, gap or Theme.Size.Gap),
		FillDirection = if horizontal then Enum.FillDirection.Horizontal else Enum.FillDirection.Vertical,
		HorizontalAlignment = align or Enum.HorizontalAlignment.Left,
		VerticalAlignment = if horizontal then Enum.VerticalAlignment.Center else Enum.VerticalAlignment.Top,
		SortOrder = Enum.SortOrder.LayoutOrder,
	}, parent)
end

export type LabelOptions = {
	Heading: boolean?,
	Bold: boolean?,
	Color: Color3?,
	Align: Enum.TextXAlignment?,
	Wrap: boolean?,
	Name: string?,
	Order: number?,
	Height: number?,
	Stroke: boolean?,
}

function Kit.Label(text: string, size: number, parent: Instance?, options: LabelOptions?): TextLabel
	local o: LabelOptions = options or {}
	local label = new("TextLabel", {
		Name = o.Name or "Label",
		Text = text,
		TextSize = math.max(size, Theme.Size.MinText),
		FontFace = if o.Heading then Theme.Font.Heading elseif o.Bold then Theme.Font.BodyBold else Theme.Font.Body,
		TextColor3 = o.Color or C.Text,
		BackgroundTransparency = 1,
		TextXAlignment = o.Align or Enum.TextXAlignment.Left,
		TextWrapped = o.Wrap == true,
		RichText = true,
		Size = UDim2.new(1, 0, 0, o.Height or math.max(size, Theme.Size.MinText) + 6),
		LayoutOrder = o.Order or 0,
	}, parent)
	if o.Stroke then
		new("UIStroke", { Color = C.Ink, Thickness = 2, Transparency = 0.2 }, label)
	end
	return label
end

export type ButtonOptions = {
	Name: string?,
	Text: string?,
	Icon: string?,
	Color: Color3?,
	TextColor: Color3?,
	Size: UDim2?,
	TextSize: number?,
	Order: number?,
	Align: Enum.TextXAlignment?,
	Sound: string?, -- click sound slot, default UiClick; "" for none
}

-- Toy button: face colour + darker lip, chunky label, optional emoji icon on the left.
function Kit.Button(parent: Instance?, options: ButtonOptions): TextButton
	local color = options.Color or C.Info
	local text = options.Text or ""
	local label = if options.Icon and text ~= "" then `{options.Icon}  {text}` elseif options.Icon then options.Icon else text
	local button = new("TextButton", {
		Name = options.Name or "Button",
		Text = label,
		TextSize = options.TextSize or 18,
		FontFace = Theme.Font.Heading,
		TextColor3 = options.TextColor or (if color == C.Accent then C.TextDark else C.Text),
		TextXAlignment = options.Align or Enum.TextXAlignment.Center,
		TextTruncate = Enum.TextTruncate.AtEnd,
		BackgroundColor3 = color,
		AutoButtonColor = false,
		Size = options.Size or UDim2.new(1, 0, 0, Theme.Size.Touch + 4),
		LayoutOrder = options.Order or 0,
	}, parent)
	if options.Sound then
		button:SetAttribute("ClickSound", options.Sound)
	end
	Skin.DecorateButton(button)
	return button
end

-- Recolour a Kit/Skin button (keeps the lip look; the gradient is a multiplier).
function Kit.SetButtonColor(button: GuiButton, color: Color3)
	button.BackgroundColor3 = color
	if button:IsA("TextButton") then
		button.TextColor3 = if color == C.Accent then C.TextDark else C.Text
	end
end

export type PanelOptions = {
	Name: string,
	Title: string?,
	Icon: string?,
	Accent: Color3?, -- header strip colour (one accent per screen)
	Size: UDim2,
	Position: UDim2?,
	AnchorPoint: Vector2?,
	Close: boolean?,
	Shadow: boolean?,
}

export type Panel = {
	Frame: Frame, -- holder: show/hide and animate this
	Face: Frame,
	Header: Frame?,
	Title: TextLabel?,
	CloseButton: TextButton?,
	Body: Frame,
}

-- Dark navy panel, slightly transparent, light header strip, outline and soft drop shadow.
-- Frame is a transparent holder (so open/close motion moves the shadow too); Face is the panel.
function Kit.Panel(parent: Instance, options: PanelOptions): Panel
	local holder: Frame = new("Frame", {
		Name = options.Name,
		Size = options.Size,
		Position = options.Position or UDim2.new(),
		AnchorPoint = options.AnchorPoint or Vector2.zero,
		BackgroundTransparency = 1,
	}, parent)
	holder:SetAttribute("SkinDone", true)
	if options.Shadow ~= false then
		local shadow = new("Frame", {
			Name = "Shadow",
			BackgroundColor3 = C.Ink,
			BackgroundTransparency = 0.55,
			Position = UDim2.fromOffset(0, 5),
			Size = UDim2.fromScale(1, 1),
			ZIndex = 0,
		}, holder)
		shadow:SetAttribute("SkinDone", true)
		Kit.Corner(shadow)
	end
	local frame: Frame = new("Frame", {
		Name = "Face",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = C.Panel,
		BackgroundTransparency = 0.04,
		ZIndex = 1,
	}, holder)
	frame:SetAttribute("SkinDone", true)
	Kit.Corner(frame)
	Kit.Stroke(frame)
	new("UIGradient", {
		Rotation = 90,
		Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(200, 205, 215)),
	}, frame)

	local headerHeight = 0
	local header: Frame? = nil
	local title: TextLabel? = nil
	local closeButton: TextButton? = nil
	if options.Title then
		headerHeight = 48
		local strip: Frame = new("Frame", {
			Name = "Header",
			BackgroundColor3 = options.Accent or C.Header,
			Size = UDim2.new(1, 0, 0, headerHeight),
			ZIndex = 2,
		}, frame)
		strip:SetAttribute("SkinDone", true)
		Kit.Corner(strip)
		-- square off the strip's bottom corners
		local fill = new("Frame", {
			Name = "Fill",
			BorderSizePixel = 0,
			BackgroundColor3 = options.Accent or C.Header,
			Position = UDim2.new(0, 0, 1, -Theme.Size.Corner),
			Size = UDim2.new(1, 0, 0, Theme.Size.Corner),
			ZIndex = 2,
		}, strip)
		fill:SetAttribute("SkinDone", true)
		local onAccent = options.Accent == C.Accent
		title = Kit.Label(
			if options.Icon then `{options.Icon}  {options.Title}` else options.Title,
			22,
			strip,
			{ Heading = true, Name = "Title", Color = if onAccent then C.TextDark else C.Text, Height = headerHeight }
		)
		local t = title :: TextLabel
		t.Position = UDim2.fromOffset(14, 0)
		t.Size = UDim2.new(1, -70, 1, 0)
		t.ZIndex = 3
		header = strip
		if options.Close ~= false then
			closeButton = Kit.Button(strip, {
				Name = "CloseButton",
				Text = Theme.Icon.Close,
				Color = C.Danger,
				Size = UDim2.fromOffset(40, 40),
				TextSize = 20,
				Sound = "",
			})
			local close = closeButton :: TextButton
			close.AnchorPoint = Vector2.new(1, 0.5)
			close.Position = UDim2.new(1, -6, 0.5, 0)
			close.ZIndex = 3
		end
	end

	local body: Frame = new("Frame", {
		Name = "Body",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, headerHeight),
		Size = UDim2.new(1, 0, 1, -headerHeight),
		ZIndex = 2,
	}, frame)
	return { Frame = holder, Face = frame, Header = header, Title = title, CloseButton = closeButton, Body = body }
end

-- A scrolling list body with padding and a vertical list layout.
function Kit.ScrollList(parent: Instance, name: string, gap: number?): ScrollingFrame
	local list: ScrollingFrame = new("ScrollingFrame", {
		Name = name,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		Size = UDim2.fromScale(1, 1),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollBarThickness = 6,
		ScrollBarImageColor3 = C.Accent,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		Selectable = false,
	}, parent)
	list:SetAttribute("SkinDone", true)
	Kit.Padding(list, 10, 14, 10, 10)
	Kit.List(list, gap)
	return list
end

-- Rounded inset row (wells inside panels).
function Kit.Row(parent: Instance, name: string, height: number?, order: number?): Frame
	local row: Frame = new("Frame", {
		Name = name,
		BackgroundColor3 = C.PanelDeep,
		BackgroundTransparency = 0.1,
		Size = UDim2.new(1, 0, 0, height or 52),
		AutomaticSize = if height then Enum.AutomaticSize.None else Enum.AutomaticSize.Y,
		LayoutOrder = order or 0,
	}, parent)
	row:SetAttribute("SkinDone", true)
	Kit.Corner(row, Theme.Size.SmallCorner)
	return row
end

-- Small rounded chip ("+$40", "LB", "Lv 2")
function Kit.Chip(parent: Instance?, text: string, color: Color3, textColor: Color3?): TextLabel
	local chip = new("TextLabel", {
		Name = "Chip",
		Text = text,
		TextSize = 14,
		FontFace = Theme.Font.Heading,
		TextColor3 = textColor or (if color == C.Accent then C.TextDark else C.Text),
		BackgroundColor3 = color,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 22),
	}, parent)
	chip:SetAttribute("SkinDone", true)
	Kit.Corner(chip, 11)
	Kit.Padding(chip, 8, 8, 0, 0)
	new("UIStroke", { Color = C.Ink, Thickness = 1.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, chip)
	return chip
end

-- Progress bar; returns the frame and its fill.
function Kit.Bar(parent: Instance?, value: number, color: Color3?, height: number?): (Frame, Frame)
	local back: Frame = new("Frame", {
		Name = "Bar",
		BackgroundColor3 = C.Track,
		Size = UDim2.new(1, 0, 0, height or 10),
	}, parent)
	back:SetAttribute("SkinDone", true)
	Kit.Corner(back, 6)
	local fill: Frame = new("Frame", {
		Name = "Fill",
		BackgroundColor3 = color or C.Accent,
		Size = UDim2.fromScale(math.clamp(value, 0, 1), 1),
	}, back)
	fill:SetAttribute("SkinDone", true)
	Kit.Corner(fill, 6)
	return back, fill
end

-- Rarity badge: coloured circle with the rarity's shape (○ △ ◇ ☆ ★).
function Kit.RarityBadge(parent: Instance?, rarityId: number, size: number?): TextLabel
	local rarity = Rarities.ById[rarityId]
	local px = size or 34
	local badge = new("TextLabel", {
		Name = "RarityBadge",
		Text = if rarity then rarity.Badge else "?",
		TextSize = math.floor(px * 0.6),
		FontFace = Theme.Font.Heading,
		TextColor3 = C.Ink,
		BackgroundColor3 = if rarity then rarity.Color else C.Disabled,
		Size = UDim2.fromOffset(px, px),
	}, parent)
	badge:SetAttribute("SkinDone", true)
	Kit.Corner(badge, math.floor(px / 2))
	new("UIStroke", { Color = C.Ink, Thickness = 2, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }, badge)
	return badge
end

-- Small key/glyph hint in the corner of a button ("G", "Ⓑ"); hidden when text is nil.
function Kit.Hint(parent: GuiObject, text: string?): TextLabel
	local hint = parent:FindFirstChild("KeyHint") :: TextLabel?
	if not hint then
		local made = new("TextLabel", {
			Name = "KeyHint",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, 4, 0, -6),
			Size = UDim2.fromOffset(22, 18),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundColor3 = C.Ink,
			TextColor3 = C.Accent,
			FontFace = Theme.Font.Heading,
			TextSize = 14,
			ZIndex = parent.ZIndex + 2,
		}, parent)
		made:SetAttribute("SkinDone", true)
		Kit.Corner(made, 6)
		Kit.Padding(made, 4, 4, 0, 0)
		hint = made
	end
	local h = hint :: TextLabel
	h.Text = text or ""
	h.Visible = text ~= nil
	return h
end

return Kit
