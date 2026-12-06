--!strict
--[[
  PaintFinish
  Purpose:  Gives a built vehicle its premium paint finish (Neon, Foil/chrome, pearl gloss): sets
            Material and Reflectance on every body panel (parts with attribute Role = "Paint").
            Colour is already set by the builders; plain cash colours have no finish.
  Doc:      Business plan "Monetization" (paints, neon), Development guideline section 12
  Uses:     Config/Tools (PaintById, which includes Config/Shop premium paints)
  Used by:  Garage/ProjectCarView, DriveService, ShopService (VIP Lot)
]]

local Tools = require(script.Parent.Parent.Config.Tools)

local PaintFinish = {}

function PaintFinish.Apply(model: Instance, paintId: string?)
	local paint = paintId and Tools.PaintById[paintId]
	if not paint or not paint.Material then
		return
	end
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") and descendant:GetAttribute("Role") == "Paint" then
			descendant.Material = paint.Material :: Enum.Material
			descendant.Reflectance = paint.Reflectance or 0
		end
	end
end

return PaintFinish
