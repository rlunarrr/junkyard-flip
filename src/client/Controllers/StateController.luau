--!strict
--[[
  StateController
  Purpose:  Holds the latest state the server sent about this player and tells listeners when it
            changes. Read-only mirror: the client never edits it.
  Doc:      Development guideline, section 2 (Rules)
  Uses:     Remotes (Data_StateChanged, Data_RequestState)
  Used by:  UIController
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Remotes = require(ReplicatedStorage.Shared.Remotes)
local Types = require(ReplicatedStorage.Shared.Types)

local StateController = {}

local current: Types.ClientState? = nil
local listeners: { (Types.ClientState) -> () } = {}

local function set(state: Types.ClientState?)
	if not state then
		return
	end
	current = state
	for _, listener in listeners do
		task.spawn(listener, state)
	end
end

function StateController.Get(): Types.ClientState?
	return current
end

function StateController.OnChanged(listener: (Types.ClientState) -> ())
	table.insert(listeners, listener)
	if current then
		task.spawn(listener, current)
	end
end

function StateController.Init() end

function StateController.Start()
	Remotes.GetEvent(Remotes.Events.Data_StateChanged).OnClientEvent:Connect(set)
	task.spawn(function()
		set(Remotes.GetFunction(Remotes.Functions.Data_RequestState):InvokeServer())
	end)
end

return StateController
