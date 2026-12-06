__defs = {}
local cache = {}
local nodes = {}
function __node(path)
	if nodes[path] then return nodes[path] end
	local name = string.match(path, "([^%.]+)$")
	local parentPath = string.match(path, "^(.*)%.[^%.]+$")
	local node = setmetatable({ Name = name, __path = path }, {
		__index = function(t, k)
			if k == "Parent" then return parentPath and __node(parentPath) or nil end
			if k == "FindFirstChild" or k == "WaitForChild" then
				return function(self, n) return __node(self.__path .. "." .. n) end
			end
			if k == "GetChildren" then return function() return {} end end
			return __node(path .. "." .. k)
		end,
	})
	nodes[path] = node
	return node
end
function __require(node)
	local p = node.__path
	if cache[p] == nil then
		local def = __defs[p]
		assert(def, "no module " .. p)
		cache[p] = def(node)
	end
	return cache[p]
end
require = __require
local signal = { Connect = function() return { Disconnect = function() end } end }
game = { GetService = function(_, name)
	if name == "Players" then return { PlayerRemoving = signal, PlayerAdded = signal, GetPlayers = function() return {} end } end
	if name == "RunService" then return { IsServer = function() return true end, IsStudio = function() return true end } end
	return __node(name)
end }
Color3 = { fromRGB = function(r, g, b) return { R = r / 255, G = g / 255, B = b / 255 } end, new = function(r, g, b) return { R = r, G = g, B = b } end }
Vector3 = { new = function(x, y, z) return { X = x or 0, Y = y or 0, Z = z or 0 } end }
Enum = setmetatable({}, { __index = function(_, a) return setmetatable({}, { __index = function(_, b) return a .. "." .. b end }) end })
task = { spawn = function(f, ...) f(...) end, defer = function(f, ...) f(...) end, wait = function() end }
warn = function(...) print("WARN", ...) end
local R = {}
R.__index = R
function R:NextNumber(a, b) a = a or 0; b = b or 1; return a + math.random() * (b - a) end
function R:NextInteger(a, b) return math.random(a, b) end
Random = { new = function(seed) if seed then math.randomseed(seed) end return setmetatable({}, R) end }
