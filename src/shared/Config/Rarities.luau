--!strict
--[[
  Config/Rarities
  Purpose:  Rarity tiers: drop weights, value multipliers, colours and badges.
  Doc:      Development guideline, section 3 (Rarity and drop rates), section 1 (Colour palette), 10.1 (badges)
  Uses:     nothing
  Used by:  LootRoll, PriceFormula, UIController, GarageService
  Notes:    Starting values. Tune with analytics; never hard-code these numbers elsewhere.
]]

export type Rarity = {
	Id: number,
	Name: string,
	Weight: number, -- relative drop weight (percent in v1)
	ValueMultiplier: number,
	Color: Color3,
	Badge: string, -- shape badge for colour-blind players
	RevealSeconds: number, -- section 11.1 reveal length
}

-- stylua: ignore
local List: { Rarity } = {
	{ Id = 1, Name = "Rusty",     Weight = 50, ValueMultiplier = 0.5, Color = Color3.fromRGB(150, 150, 150), Badge = "○", RevealSeconds = 0.3 },
	{ Id = 2, Name = "Used",      Weight = 30, ValueMultiplier = 1.0, Color = Color3.fromRGB(90, 200, 90),   Badge = "△", RevealSeconds = 0.4 },
	{ Id = 3, Name = "Good",      Weight = 14, ValueMultiplier = 1.6, Color = Color3.fromRGB(70, 140, 255),  Badge = "◇", RevealSeconds = 0.6 },
	{ Id = 4, Name = "Mint",      Weight = 5,  ValueMultiplier = 2.5, Color = Color3.fromRGB(170, 90, 255),  Badge = "☆", RevealSeconds = 1.0 },
	{ Id = 5, Name = "Legendary", Weight = 1,  ValueMultiplier = 5.0, Color = Color3.fromRGB(255, 200, 40),  Badge = "★", RevealSeconds = 2.5 },
}

local ById: { [number]: Rarity } = {}
for _, rarity in List do
	ById[rarity.Id] = rarity
end

return {
	List = List,
	ById = ById,
	USED = 2, -- id used for starter parts and onboarding guarantees
}
