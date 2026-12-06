-- Offline check of DataService with a fake ProfileStore: load, migration, repair, stats, newer-data
-- refusal, load timeout, and exactly-once developer product receipts.
-- python3 tools/offline/bundle.py . ServerScriptService.Server.Tests.DataTests /tmp/run.luau --extra tools/offline/DataServiceOffline.luau && luau /tmp/run.luau
local fails = 0
local function check(c, m) if not c then fails += 1 print("FAIL", m) end end

local function deepCopy(t)
	if type(t) ~= "table" then return t end
	local c = {}
	for k, v in t do c[k] = deepCopy(v) end
	return c
end
local function newSignal()
	local s = { handlers = {} }
	function s:Connect(f) table.insert(self.handlers, f) return { Disconnect = function() end } end
	function s:Fire(...) for _, f in self.handlers do f(...) end end
	function s:Wait() end
	return s
end

-- Fake Players / game
local Players = { PlayerAdded = newSignal(), PlayerRemoving = newSignal(), list = {} }
function Players:GetPlayers() return self.list end
local realGame = game
game = { GetService = function(self, name)
	if name == "Players" then return Players end
	if name == "RunService" then return { IsStudio = function() return true end, IsServer = function() return true end } end
	return realGame:GetService(name)
end }
task.delay = function() end -- kicks after a failure: checked through the attribute instead

-- Fake ProfileStore
local saved = {} -- [key] = data in the "DataStore"
local refuse = {} -- [key] = true: StartSessionAsync gives up (lock held / DataStores down)
local saveWorks = true
local function newProfile(key, data)
	local p = { Data = data, LastSavedData = deepCopy(data), SessionLoadCount = 1, active = true,
		OnSessionEnd = newSignal(), OnSave = newSignal(), OnAfterSave = newSignal() }
	function p:IsActive() return self.active end
	function p:AddUserId() end
	function p:MessageHandler() end
	function p:Save()
		self.OnSave:Fire()
		if saveWorks then
			saved[key] = deepCopy(self.Data)
			self.LastSavedData = deepCopy(self.Data)
		else
			self.active = false -- simulate the session being lost while saving
		end
	end
	function p:EndSession() self:Save() self.active = false end
	return p
end
local store = {}
store.Mock = store
function store:StartSessionAsync(key, opts)
	if refuse[key] then return nil end
	local data = saved[key] and deepCopy(saved[key]) or deepCopy(self.template)
	return newProfile(key, data)
end
__defs["ServerStorage.ServerPackages"] = nil
local fakeProfileStore = { New = function(_, template) store.template = template return store end }
__defs["ServerStorage.ServerPackages.ProfileStore"] = function() return fakeProfileStore end

local P = "ServerScriptService.Server.Services."
local DS = __require(__node(P .. "DataService"))
local Schema = __require(__node("ServerScriptService.Server.Lib.DataSchema"))

local function newPlayer(userId)
	local attrs = {}
	return { Name = "P" .. userId, UserId = userId, Parent = Players,
		SetAttribute = function(_, k, v) attrs[k] = v end,
		GetAttribute = function(_, k) return attrs[k] end,
		Kick = function(self) self.kicked = true end }
end

local events = {}
DS.OnDataEvent(function(_, name, info) table.insert(events, { name, info }) end)
DS.Init()
DS.Start()

-- 1. New player
local a = newPlayer(1)
Players.PlayerAdded:Fire(a)
local data = DS.Get(a)
check(data ~= nil and a:GetAttribute("DataStatus") == "Ready", "new profile loads")
check(data.DataVersion == Schema.VERSION and data.Stats.Sessions == 1 and data.Stats.FirstJoinAt > 0, "stats on first join")
check(#data.Plot.Layouts == 1, "starter layout")
check(DS.IsDataSafe(a), "data safe")

-- 2. Purchases: exactly once, saved before granted
local grants = 0
local function grant(d) grants += 1 d.Cash += 100 end
local r1 = DS.ProcessPurchase(a, "receipt-1", "CashPack", 49, grant)
check(r1 == "ProductPurchaseDecision.PurchaseGranted" and grants == 1, "first receipt granted")
check(saved.Player_1 and table.find(saved.Player_1.PurchaseIds, "receipt-1"), "receipt saved before PurchaseGranted")
local r2 = DS.ProcessPurchase(a, "receipt-1", "CashPack", 49, grant)
check(r2 == "ProductPurchaseDecision.PurchaseGranted" and grants == 1, "repeat receipt not granted twice")
local r3 = DS.ProcessPurchase(a, "receipt-2", "CashPack", 49, function() error("boom") end)
check(r3 == "ProductPurchaseDecision.NotProcessedYet" and not Schema.HasPurchaseId(data, "receipt-2"), "failed grant retried later")
check(data.Purchases.Count == 1 and data.Purchases.RobuxSpent == 49, "purchase stats")
local purchaseEvents = 0
for _, e in events do if e[1] == "Purchase" then purchaseEvents += 1 end end
check(purchaseEvents == 1, "one Purchase event")

-- 3. Leave and rejoin: data persists, sessions count up
data.Cash = 777
a.Parent = nil
Players.PlayerRemoving:Fire(a)
check(DS.Get(a) == nil and saved.Player_1.Cash == 777, "saved on leave")
local a2 = newPlayer(1)
Players.PlayerAdded:Fire(a2)
check(DS.Get(a2).Cash == 777 and DS.Get(a2).Stats.Sessions == 2, "rejoin keeps data")
check(DS.ProcessPurchase(a2, "receipt-1", "CashPack", 49, grant) == "ProductPurchaseDecision.PurchaseGranted" and grants == 1,
	"receipt re-sent on rejoin not granted twice")

-- 4. Version 1 data migrates and is repaired
saved.Player_2 = { DataVersion = 1, Cash = -50, LifetimeEarned = 10, GarageLevel = 1, TowTruckTier = 1,
	ZonesUnlocked = { "Scrapyard" }, Plot = { ActiveLayout = 1, Layouts = {} }, BuildInventory = {}, Inventory = {},
	Projects = {}, KeptVehicles = {}, Repairs = {}, Collection = {}, Passes = {}, PurchaseIds = { 5, 6 },
	StarterPackBought = false, Tickets = { GoldenPile = 0, BarnFindKey = 0 }, ReferralRewardsThisWeek = 0,
	ReferralWeekStart = 0, Referral = { ReferredBy = 0, PlaySeconds = 0, Done = false }, Vouchers = {},
	RebirthCount = 0, Settings = { Music = 0.6, Sfx = 0.8 }, Onboarding = { GuaranteedSearchesLeft = 0 } }
local b = newPlayer(2)
Players.PlayerAdded:Fire(b)
local bd = DS.Get(b)
check(bd and bd.DataVersion == Schema.VERSION and bd.Cash == 0 and bd.PurchaseIds[1] == "5", "v1 migrated + repaired")
local repaired = false
for _, e in events do if e[1] == "Repaired" then repaired = true end end
check(repaired, "Repaired event")

-- 5. Newer data is refused, not overwritten
saved.Player_3 = Schema.Template()
saved.Player_3.DataVersion = Schema.VERSION + 1
saved.Player_3.Cash = 999
local c = newPlayer(3)
Players.PlayerAdded:Fire(c)
check(DS.Get(c) == nil and c:GetAttribute("DataStatus") == "Failed", "newer data refused")
check(saved.Player_3.DataVersion == Schema.VERSION + 1 and saved.Player_3.Cash == 999, "newer data left as it was")

-- 6. Load failure (timeout / lock): Failed status, no profile, purchases wait
refuse.Player_4 = true
local d = newPlayer(4)
Players.PlayerAdded:Fire(d)
check(DS.Get(d) == nil and d:GetAttribute("DataStatus") == "Failed", "load failure marks Failed")
check(DS.ProcessPurchase(d, "r", "CashPack", 49, grant) == "ProductPurchaseDecision.NotProcessedYet", "no grant without a profile")

-- 7. Session lost before the receipt save lands -> NotProcessedYet
saveWorks = false
local before = grants
check(DS.ProcessPurchase(a2, "receipt-9", "CashPack", 49, grant) == "ProductPurchaseDecision.NotProcessedYet", "unsaved receipt not confirmed")
check(grants == before + 1, "granted in memory (lost with the session, so Roblox re-sends it)")
saveWorks = true

if fails == 0 then print("[Offline] DataService checks passed") end
return function() return fails == 0 end
