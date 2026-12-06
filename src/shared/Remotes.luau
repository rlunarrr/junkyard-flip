--!strict
--[[
  Remotes
  Purpose:  Every RemoteEvent and RemoteFunction, in one place. The server creates them;
            the client waits for them. Names follow <System>_<Action>.
  Doc:      Development guideline, section 2 (Naming), section 13 (Security)
  Uses:     nothing
  Used by:  Every service that talks to clients, StateController, UIController
  Studio:   ReplicatedStorage/Remotes (created at runtime)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local FOLDER_NAME = "Remotes"

-- Server -> client
local EVENTS = {
	Data_StateChanged = "Data_StateChanged", -- (state: ClientState)
	Scavenge_PartRevealed = "Scavenge_PartRevealed", -- (part: ClientPart, sourcePosition: Vector3)
	Scavenge_LegendaryAnnounced = "Scavenge_LegendaryAnnounced", -- (finderName: string, itemId: string) to ALL
	Economy_CashEarned = "Economy_CashEarned", -- (amount: number, reason: string)
	UI_Toast = "UI_Toast", -- (message: string)
	Drive_DragUpdate = "Drive_DragUpdate", -- (update: DragUpdate) drag strip lights, time, result
	HeavyHaul_Status = "HeavyHaul_Status", -- (status: HaulStatus) to ALL, whenever the haul changes
	HeavyHaul_Announced = "HeavyHaul_Announced", -- (typeName: string, zoneName: string) to ALL, fixed chat template
	Build_StateChanged = "Build_StateChanged", -- (state: BuildRules.BuildState) to the plot owner only
	Shop_CashRushStarted = "Shop_CashRushStarted", -- (buyerName: string, secondsLeft: number) to ALL, fixed chat template
}

-- Client -> server requests. Every handler validates its arguments (section 13).
local FUNCTIONS = {
	Data_RequestState = "Data_RequestState", -- () -> ClientState?
	Vehicle_FitPart = "Vehicle_FitPart", -- (lift: string, socket: string, uid: string) -> (ok, message?)
	Vehicle_RemovePart = "Vehicle_RemovePart", -- (lift: string, socket: string) -> (ok, message?)
	Vehicle_Sell = "Vehicle_Sell", -- (lift: string) -> (ok, message?)
	Garage_Upgrade = "Garage_Upgrade", -- () -> (ok, message?)
	Inventory_ScrapPart = "Inventory_ScrapPart", -- (uid: string) -> (ok, message?)
	Upgrade_BuyTowTruck = "Upgrade_BuyTowTruck", -- (tier: number) -> (ok, message?)
	Upgrade_BuyTool = "Upgrade_BuyTool", -- (toolId: string) -> (ok, message?)
	Upgrade_PaintProject = "Upgrade_PaintProject", -- (lift: string, colourId: string) -> (ok, message?)
	Repair_Part = "Repair_Part", -- (uid: string) -> (ok, message?)
	Drive_Spawn = "Drive_Spawn", -- (lift: string) -> (ok, message?) test drive a finished project
	Drive_SpawnTruck = "Drive_SpawnTruck", -- () -> (ok, message?) drive your best tow truck
	Tow_Hitch = "Tow_Hitch", -- () -> (ok, message?) hitch the nearest towable, or unhitch
	Drive_Return = "Drive_Return", -- () -> (ok, message?)
	Drive_Flip = "Drive_Flip", -- () -> (ok, message?) put the car back on its wheels
	Crew_InviteOpened = "Crew_InviteOpened", -- () -> (ok) analytics only: the invite prompt was opened
	Scavenge_ArmGoldenPile = "Scavenge_ArmGoldenPile", -- (on: boolean) -> (ok, message?) use a ticket on the next pile
	HeavyHaul_RequestStatus = "HeavyHaul_RequestStatus", -- () -> HaulStatus, for players who join mid-haul
	-- Build mode (section 5.3). Positions are plot-local studs; the server re-checks every rule.
	Build_RequestState = "Build_RequestState", -- () -> BuildState?
	Build_Place = "Build_Place", -- (pieceId, x, y, z, r) -> (ok, message?)
	Build_Move = "Build_Move", -- (uid, x, y, z, r) -> (ok, message?) move and/or rotate
	Build_Paint = "Build_Paint", -- (uid, colourId?, materialId?) -> (ok, message?)
	Build_Delete = "Build_Delete", -- (uid) -> (ok, message?) refunds 100% within 60 s, then 50%
	Build_Fill = "Build_Fill", -- (pieceId, x1, z1, x2, z2) -> (ok, message?) floor fill
	Build_Undo = "Build_Undo", -- () -> (ok, message?)
	Build_Redo = "Build_Redo", -- () -> (ok, message?)
	-- Shop (section 12). The server prompts the purchase; only ProcessReceipt grants products.
	Shop_Prompt = "Shop_Prompt", -- (kind: "Pass" | "Product", key: string) -> (ok, message?)
	Shop_RedeemCode = "Shop_RedeemCode", -- (code: string) -> (ok, message?)
	Shop_ApplyPaint = "Shop_ApplyPaint", -- (lift: string, paintId: string) -> (ok, message?) owned premium paint
	Shop_EquipHorn = "Shop_EquipHorn", -- (hornId: string) -> (ok, message?)
	Drive_Horn = "Drive_Horn", -- () -> (ok) honk your equipped horn while driving your own car
	Shop_Track = "Shop_Track", -- (step: "OpenedShop" | "ViewedProduct", key: string?) -> (ok) Shop funnel analytics
}

local Remotes = {
	Events = EVENTS,
	Functions = FUNCTIONS,
}

local function getFolder(): Folder
	if RunService:IsServer() then
		local folder = ReplicatedStorage:FindFirstChild(FOLDER_NAME)
		if not folder then
			folder = Instance.new("Folder")
			folder.Name = FOLDER_NAME
			for name in EVENTS do
				local remote = Instance.new("RemoteEvent")
				remote.Name = name
				remote.Parent = folder
			end
			for name in FUNCTIONS do
				local remote = Instance.new("RemoteFunction")
				remote.Name = name
				remote.Parent = folder
			end
			folder.Parent = ReplicatedStorage
		end
		return folder :: Folder
	end
	return ReplicatedStorage:WaitForChild(FOLDER_NAME) :: Folder
end

function Remotes.GetEvent(name: string): RemoteEvent
	assert(EVENTS[name], `Unknown RemoteEvent {name}`)
	return getFolder():WaitForChild(name) :: RemoteEvent
end

function Remotes.GetFunction(name: string): RemoteFunction
	assert(FUNCTIONS[name], `Unknown RemoteFunction {name}`)
	return getFolder():WaitForChild(name) :: RemoteFunction
end

return Remotes
