--!strict
--[[
  UI/Theme
  Purpose:  The one place for the look of every screen: colours, fonts, sizes, corner radii,
            motion timings and icons. Matches the locked model style (chunky toy look, soft
            bevels, flat colours): dark navy panels, thick dark outlines, hazard-yellow accent,
            buttons with a darker "lip" so they look pressable.
  Doc:      Development guideline, section 10.1 (Style guide)
  Uses:     nothing
  Used by:  UI/Kit, UI/Skin, UIController, OnboardingController, FXController
  Notes:    New UI code should use these tokens directly. Older controllers still use their own
            colour constants; UI/Skin maps those (Theme.Legacy) to these tokens at runtime.
]]

local Theme = {}

local rgb = Color3.fromRGB

Theme.Color = {
	Ink = rgb(18, 20, 30), -- outlines and shadows
	Panel = rgb(34, 40, 60), -- dark navy panel
	PanelDeep = rgb(24, 28, 44), -- rows and wells inside panels
	Header = rgb(48, 56, 84), -- light header strip
	Track = rgb(16, 18, 28), -- bar backgrounds

	Accent = rgb(255, 197, 49), -- hazard yellow: brand, Robux and shop, highlights
	AccentLip = rgb(178, 122, 14),
	Positive = rgb(76, 199, 96), -- Sell, Confirm, cash
	PositiveLip = rgb(36, 118, 54),
	PositiveDeep = rgb(48, 132, 70), -- "a part is ready to fit here"
	Info = rgb(64, 140, 230), -- navigation and info
	InfoLip = rgb(30, 78, 150),
	Danger = rgb(232, 72, 72), -- close and destructive
	DangerLip = rgb(140, 34, 40),
	Rust = rgb(236, 138, 46), -- repair, paint, tow trucks (junkyard orange)
	RustLip = rgb(150, 78, 18),
	Disabled = rgb(104, 110, 128),
	DisabledLip = rgb(62, 66, 78),

	Text = rgb(255, 255, 255),
	TextDim = rgb(186, 194, 214),
	TextDark = rgb(28, 24, 16), -- text on yellow
	Cash = rgb(126, 240, 136),
	Loss = rgb(255, 120, 120),
}

-- Lip (bottom edge) colour for a button face colour; falls back to a darker face.
local LIPS: { [string]: Color3 } = {}
for face, lip in {
	Accent = "AccentLip",
	Positive = "PositiveLip",
	PositiveDeep = "PositiveLip",
	Info = "InfoLip",
	Danger = "DangerLip",
	Rust = "RustLip",
	Disabled = "DisabledLip",
} do
	LIPS[(Theme.Color :: any)[face]:ToHex()] = (Theme.Color :: any)[lip]
end
function Theme.LipFor(face: Color3): Color3
	return LIPS[face:ToHex()] or face:Lerp(Theme.Color.Ink, 0.45)
end

-- Colours the graybox controllers used, mapped to the theme (UI/Skin applies this).
-- Keys are hex strings so look-ups don't depend on float equality.
Theme.Legacy = {
	["191e32"] = Theme.Color.Panel, -- PANEL_COLOR 25,30,50
	["3caa50"] = Theme.Color.Positive, -- GREEN 60,170,80
	["3c6ec8"] = Theme.Color.Info, -- BLUE 60,110,200
	["be3c3c"] = Theme.Color.Danger, -- RED 190,60,60
	["5a5a5a"] = Theme.Color.Disabled, -- GREY 90,90,90
	["d28228"] = Theme.Color.Rust, -- ORANGE 210,130,40
	["c8781e"] = Theme.Color.Rust, -- tow truck orange 200,120,30
	["e6aa1e"] = Theme.Color.Accent, -- GOLD 230,170,30
	["28783c"] = Theme.Color.PositiveDeep, -- FIT_READY 40,120,60
	["373c50"] = Theme.Color.Track, -- BAR_BACK 55,60,80
	["e6be28"] = Theme.Color.Accent, -- BAR_FILL 230,190,40
	["282e46"] = Theme.Color.Header, -- shop CARD 40,46,70
}

Theme.Font = {
	-- Chunky rounded font for headings, numbers and buttons; Builder Sans for body (max two fonts)
	Heading = Font.fromEnum(Enum.Font.FredokaOne),
	Body = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Medium),
	BodyBold = Font.new("rbxasset://fonts/families/BuilderSans.json", Enum.FontWeight.Bold),
}

Theme.Size = {
	Corner = 14,
	SmallCorner = 10,
	Stroke = 2.5,
	Lip = 4, -- px of darker edge under buttons
	Touch = 44, -- minimum touch target (section 10.1)
	MinText = 14, -- minimum text size after scaling
	Pad = 10,
	Gap = 6,
	SheetWidth = 360,
	RailCell = 62,
}

Theme.Motion = {
	Open = TweenInfo.new(0.2, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
	Close = TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.In),
	Press = TweenInfo.new(0.06, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	Release = TweenInfo.new(0.16, Enum.EasingStyle.Back, Enum.EasingDirection.Out),
	Fade = TweenInfo.new(0.25, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	CountUp = TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out),
	PressScale = 0.95,
	HoverScale = 1.04,
	OpenFromScale = 0.9,
}

-- One icon set for menus (emoji render the same on every platform; swap for an image sheet later
-- by changing only this table).
Theme.Icon = {
	Garage = "🔧",
	Storage = "📦",
	Upgrades = "⬆️",
	Build = "🏗️",
	Shop = "🛒",
	Invite = "👥",
	Settings = "⚙️",
	Map = "🗺️",
	Drive = "🚗",
	Cash = "💵",
	Lock = "🔒",
	Check = "✅",
	Close = "✕",
	Sell = "💰",
	Paint = "🎨",
	Repair = "🛠️",
	Scrap = "♻️",
	Goal = "🎯",
	Tow = "🛻",
	Flip = "🔄",
	Hitch = "🪝",
	Park = "🅿️",
}

return Theme
