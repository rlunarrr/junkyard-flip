--!strict
--[[
  ShopWorld
  Purpose:  The shop in the world: turns the map's ShopStand into a working shop booth (sign says
            SHOP, a prompt opens the shop UI on the client) and builds the VIP Lot next to it:
            display pads where VIP Lot owners' sold cars are shown off (ShopService fills them).
  Doc:      Development guideline, section 9.4 (spawn: the shop stand), business plan
            "Monetization" (VIP Lot: showroom spot by spawn)
  Uses:     World/WorldParts, Config/Map (SHOP_STAND_CENTER), Config/Shop (VIP_LOT_PADS)
  Used by:  Server bootstrap (after the map), ShopService (Pads)
  Studio:   Workspace/Zones/Town/ShopStand/Booth/ShopPrompt (ProximityPrompt; the client opens the
            shop on PromptTriggered), Workspace/Zones/Town/VipLot/{Sign, Pad_1..N}
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local MapConfig = require(ReplicatedStorage.Shared.Config.Map)
local Shop = require(ReplicatedStorage.Shared.Config.Shop)
local WorldParts = require(script.Parent.Parent.World.WorldParts)

local GOLD = Color3.fromRGB(230, 170, 30)
local PAD_SIZE = Vector3.new(12, 0.3, 20)
local PAD_SPACING = 15
local LOT_OFFSET = Vector3.new(20, 0, -20) -- first pad, from the shop stand centre
local GROUND_Y = 0.2 -- top of the town plaza (World/ZoneBuilder)

local ShopWorld = {}

local function town(): Instance?
	local zones = Workspace:FindFirstChild("Zones")
	return zones and zones:FindFirstChild("Town")
end

function ShopWorld.Build()
	local townFolder = town()
	if not townFolder then
		warn("[ShopWorld] Workspace/Zones/Town is missing; no shop booth or VIP Lot")
		return
	end

	-- Shop booth: real sign and an "Open shop" prompt (the prompt only opens UI on the client)
	local stand = townFolder:FindFirstChild("ShopStand")
	local booth = stand and stand:FindFirstChild("Booth") :: BasePart?
	if booth then
		booth.Color = GOLD
		local label = booth:FindFirstChild("Text", true)
		if label and label:IsA("TextLabel") then
			label.Text = "SHOP"
		end
		if not booth:FindFirstChild("ShopPrompt") then
			local prompt = Instance.new("ProximityPrompt")
			prompt.Name = "ShopPrompt"
			prompt.ActionText = "Open shop"
			prompt.ObjectText = "Shop"
			prompt.HoldDuration = 0
			prompt.MaxActivationDistance = 14
			prompt.RequiresLineOfSight = false
			prompt.Parent = booth
		end
	end

	-- VIP Lot pads beside the shop stand
	if townFolder:FindFirstChild("VipLot") then
		return
	end
	local lot = WorldParts.Model("VipLot", townFolder, true)
	local centre = MapConfig.SHOP_STAND_CENTER
	local origin = Vector3.new(centre.x, GROUND_Y, centre.z) + LOT_OFFSET
	for index = 1, Shop.VIP_LOT_PADS do
		local position = origin + Vector3.new((index - 1) * PAD_SPACING, PAD_SIZE.Y / 2, 0)
		local pad = WorldParts.Block(`Pad_{index}`, PAD_SIZE, CFrame.new(position), Color3.fromRGB(40, 40, 48), lot, Enum.Material.SmoothPlastic)
		pad:SetAttribute("VipPad", index)
		WorldParts.Marker(
			"Trim",
			Vector3.new(PAD_SIZE.X + 0.6, 0.1, PAD_SIZE.Z + 0.6),
			CFrame.new(position - Vector3.new(0, 0.12, 0)),
			GOLD,
			pad
		).Material = Enum.Material.Neon
	end
	local signPos = origin + Vector3.new((Shop.VIP_LOT_PADS - 1) * PAD_SPACING / 2, 0, -PAD_SIZE.Z / 2 - 3)
	local post = WorldParts.Block("Sign", Vector3.new(1, 8, 1), CFrame.new(signPos + Vector3.new(0, 4, 0)), GOLD, lot)
	WorldParts.Billboard(post, "⭐ VIP LOT ⭐", UDim2.fromOffset(200, 50), Vector3.new(0, 6, 0), 500)
end

-- Pad parts, index order (empty when the town is missing).
function ShopWorld.Pads(): { BasePart }
	local townFolder = town()
	local lot = townFolder and townFolder:FindFirstChild("VipLot")
	local pads = {}
	if lot then
		for index = 1, Shop.VIP_LOT_PADS do
			local pad = lot:FindFirstChild(`Pad_{index}`)
			if pad and pad:IsA("BasePart") then
				table.insert(pads, pad)
			end
		end
	end
	return pads
end

return ShopWorld
