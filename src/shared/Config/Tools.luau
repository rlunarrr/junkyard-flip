--!strict
--[[
  Config/Tools
  Purpose:  Work pieces bought with cash (repair bench, paint booth), repair numbers and paint jobs.
            These are the extra cash sinks for garage levels 2-5 on top of upgrades and tow trucks.
  Doc:      Development guideline, section 3 (Economy rules: "sinks must match sources"),
            4.3 (Repair), 5.2 (repair bench Lv 2, paint booth Lv 4), 5.3 (Work pieces)
  Uses:     Config/Shop (premium paints)
  Used by:  Progression, UpgradeService, RepairService, GarageService, UIController
  Notes:    These are build pieces too (Config/Build, same id, price and level; BuildTests checks).
            Buying one here adds it to PlayerData.BuildInventory; it works once placed in build mode.
            Numbers marked GUESS are not in the plan or the sim. Tune them in playtests.
]]

local Shop = require(script.Parent.Shop)

export type Tool = {
	Id: string, -- also the BuildInventory key
	Name: string,
	Cost: number,
	RequiresGarageLevel: number,
	Unlocks: string,
}

export type PaintColour = {
	Id: string,
	Name: string,
	Color: Color3,
	Material: Enum.Material?, -- premium finishes only
	Reflectance: number?,
	Premium: boolean?, -- Robux paint (Config/Shop): applied from the shop, never at the booth for cash
}

-- stylua: ignore
local List: { Tool } = {
	-- Plan 4.3: "Repair bench (from garage level 2)". Cost is a GUESS.
	{ Id = "work_repair_bench", Name = "Repair bench", Cost = 500,  RequiresGarageLevel = 2, Unlocks = "Repair parts under 60% condition" },
	-- Plan 5.2: paint booth unlocks at Lv 4. Cost is a GUESS sized to sit between Lv 4 and the wrecker.
	{ Id = "work_paint_booth", Name = "Paint booth",  Cost = 6000, RequiresGarageLevel = 4, Unlocks = "Paint project cars" },
}

local ById: { [string]: Tool } = {}
for _, tool in List do
	ById[tool.Id] = tool
end

-- Cash paint colours for the paint booth. GUESS: the plan sells paints, wraps and neon for Robux
-- (section 12); these plain colours are the in-game-cash tier so the booth has something to sell.
-- Keep premium finishes Robux-only so the two don't compete.
-- stylua: ignore
local PaintColours: { PaintColour } = {
	{ Id = "red",    Name = "Fire Red",     Color = Color3.fromRGB(200, 45, 45) },
	{ Id = "blue",   Name = "Fjord Blue",   Color = Color3.fromRGB(40, 90, 190) },
	{ Id = "green",  Name = "Moss Green",   Color = Color3.fromRGB(60, 140, 70) },
	{ Id = "yellow", Name = "Taxi Yellow",  Color = Color3.fromRGB(240, 200, 40) },
	{ Id = "black",  Name = "Gloss Black",  Color = Color3.fromRGB(25, 25, 30) },
	{ Id = "white",  Name = "Snow White",   Color = Color3.fromRGB(240, 240, 240) },
}

-- Every paint a project can carry: cash colours plus premium (Robux) paints from Config/Shop,
-- so the garage, drive and VIP Lot views can look any of them up by Project.Paint.
local PaintById: { [string]: PaintColour } = {}
for _, colour in PaintColours do
	PaintById[colour.Id] = colour
end
for _, paint in Shop.PremiumPaints do
	PaintById[paint.Id] = {
		Id = paint.Id,
		Name = paint.Name,
		Color = paint.Color,
		Material = paint.Material,
		Reflectance = paint.Reflectance,
		Premium = true,
	}
end

return {
	List = List,
	ById = ById,
	PaintColours = PaintColours,
	PaintById = PaintById,

	REPAIR_BENCH_ID = "work_repair_bench",
	PAINT_BOOTH_ID = "work_paint_booth",

	-- Repair (section 4.3): parts under 60% can be repaired; 3 hits, each +5-10% condition.
	REPAIR_BELOW_CONDITION = 0.60,
	REPAIR_HITS = 3,
	REPAIR_GAIN_MIN = 0.05,
	REPAIR_GAIN_MAX = 0.10,
	-- GUESS: the graybox has no timing mini-game yet, so each hit lands with this chance.
	-- The mini-game replaces this roll in version 1.
	REPAIR_HIT_CHANCE = 0.7,
	-- GUESS for "costs a small amount of cash": vehicle base x rarity multiplier x this.
	-- Hatchback Used part = $7, Legendary = $35. An average repair adds about 2.5x its cost to the sale.
	REPAIR_COST_SHARE = 0.01,
	REPAIR_COST_MIN = 5,

	-- GUESS: price of one paint job on a project car at the paint booth. Cosmetic only; no price bonus.
	PAINT_JOB_COST = 200,
}
