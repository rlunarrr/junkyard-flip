--!strict
--!native
--[[
  Map/MapNoise
  Purpose:  Seeded 2D gradient (Perlin) noise in plain Luau, roughly -1..1. Used instead of
            math.noise so the map is identical everywhere (server, client, offline tests) and can
            be re-seeded.
  Doc:      Development guideline, section 5.5 (Open world map), 9.5 (terrain for hills)
  Uses:     nothing
  Used by:  Map/MapHeight
]]

local MapNoise = {}
MapNoise.__index = MapNoise

export type Noise = typeof(setmetatable({} :: { perm: { number } }, MapNoise))

-- 8 gradient directions
local GX = { 1, -1, 1, -1, 1.4142, -1.4142, 0, 0 }
local GZ = { 1, 1, -1, -1, 0, 0, 1.4142, -1.4142 }

function MapNoise.new(seed: number): Noise
	-- Park-Miller LCG: deterministic shuffle of 0..255
	local state = (math.floor(seed) % 2147483646) + 1
	local function nextInt(n: number): number
		state = (state * 16807) % 2147483647
		return state % n
	end
	local p = table.create(256, 0)
	for i = 1, 256 do
		p[i] = i - 1
	end
	for i = 256, 2, -1 do
		local j = nextInt(i) + 1
		p[i], p[j] = p[j], p[i]
	end
	local perm = table.create(512, 0)
	for i = 1, 512 do
		perm[i] = p[((i - 1) % 256) + 1]
	end
	return setmetatable({ perm = perm }, MapNoise)
end

local function fade(t: number): number
	return t * t * t * (t * (t * 6 - 15) + 10)
end

-- Noise at (x, z) in "noise units" (divide world studs by a wavelength first). About -1..1.
function MapNoise.At(self: Noise, x: number, z: number): number
	local perm = self.perm
	local xf = math.floor(x)
	local zf = math.floor(z)
	local xi = xf % 256
	local zi = zf % 256
	local dx = x - xf
	local dz = z - zf

	local a = perm[xi + 1] + zi
	local b = perm[xi + 2] + zi
	local gAA = perm[a + 1] % 8 + 1
	local gBA = perm[b + 1] % 8 + 1
	local gAB = perm[a + 2] % 8 + 1
	local gBB = perm[b + 2] % 8 + 1

	local nAA = GX[gAA] * dx + GZ[gAA] * dz
	local nBA = GX[gBA] * (dx - 1) + GZ[gBA] * dz
	local nAB = GX[gAB] * dx + GZ[gAB] * (dz - 1)
	local nBB = GX[gBB] * (dx - 1) + GZ[gBB] * (dz - 1)

	local u = fade(dx)
	local v = fade(dz)
	local x1 = nAA + u * (nBA - nAA)
	local x2 = nAB + u * (nBB - nAB)
	return (x1 + v * (x2 - x1)) * 0.75
end

return MapNoise
