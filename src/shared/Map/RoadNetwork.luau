--!strict
--!native
--[[
  Map/RoadNetwork
  Purpose:  Turns the road control points in Config/Map into smooth polylines (rounded corners),
            short segments, and a spatial index so "how far is the nearest road edge from here?"
            is fast. Pure maths: no Instances, so it runs on the server, the client and offline.
  Doc:      Development guideline, section 5.5 (Open world map), 9.5 (Roads, trails)
  Uses:     Config/Map
  Used by:  Map/MapHeight, World/TerrainBuilder, World/RoadDressing, MapController, Tests/MapTests
]]

local MapConfig = require(script.Parent.Parent.Config.Map)

type Point = MapConfig.Point

export type Segment = {
	ax: number,
	az: number,
	bx: number,
	bz: number,
	len: number,
	ux: number, -- unit direction a -> b
	uz: number,
	road: number, -- index into RoadNetwork.Roads
	halfWidth: number, -- half the road surface width
	followA: number, -- how much of the hills the road follows at a and b (0 = graded flat);
	followB: number, -- trails fade to 0 where they meet another road, so junctions line up
}

export type BuiltRoad = {
	Name: string,
	KindName: string,
	Kind: MapConfig.RoadKind,
	Label: string?,
	Polyline: { Point }, -- smoothed and resampled; closed roads repeat the first point at the end
	Length: number,
}

export type Nearest = {
	Edge: number, -- distance from the road surface edge (negative = on the road)
	X: number, -- closest point on the road centre line
	Z: number,
	Road: number, -- index into RoadNetwork.Roads
	Follow: number, -- share of the hills the road surface follows here (0 for graded roads)
}

local RoadNetwork = {}

local ARC_STEP = 12 -- studs between points on curves
local MAX_SEGMENT = 48 -- longest straight segment (so heights and line parts follow the land)
local BUCKET = 128

local function v(x: number, z: number): Point
	return { x = x, z = z }
end

local function filletCorner(a: Point, b: Point, c: Point, radius: number, out: { Point })
	local d1x, d1z = b.x - a.x, b.z - a.z
	local d2x, d2z = c.x - b.x, c.z - b.z
	local l1 = math.sqrt(d1x * d1x + d1z * d1z)
	local l2 = math.sqrt(d2x * d2x + d2z * d2z)
	if l1 < 1e-6 or l2 < 1e-6 or radius <= 0 then
		table.insert(out, b)
		return
	end
	d1x, d1z, d2x, d2z = d1x / l1, d1z / l1, d2x / l2, d2z / l2
	local dot = math.clamp(d1x * d2x + d1z * d2z, -1, 1)
	local theta = math.acos(dot)
	if theta < 1e-3 then
		table.insert(out, b)
		return
	end
	local tanHalf = math.tan(theta / 2)
	local t = math.min(radius * tanHalf, l1 / 2, l2 / 2)
	local r = t / tanHalf
	local cross = d1x * d2z - d1z * d2x
	local side = if cross > 0 then 1 else -1
	-- Centre is on the inside of the turn, perpendicular to the incoming direction at T1
	local t1x, t1z = b.x - d1x * t, b.z - d1z * t
	local nx, nz = -d1z * side, d1x * side
	local cx, cz = t1x + nx * r, t1z + nz * r
	local rx, rz = t1x - cx, t1z - cz
	local steps = math.max(2, math.ceil(theta * r / ARC_STEP))
	for i = 0, steps do
		local phi = side * theta * i / steps
		local cs, sn = math.cos(phi), math.sin(phi)
		table.insert(out, v(cx + rx * cs - rz * sn, cz + rx * sn + rz * cs))
	end
end

local function smooth(points: { Point }, closed: boolean, radius: number): { Point }
	local out: { Point } = {}
	local n = #points
	if closed then
		for i = 1, n do
			local a = points[((i - 2) % n) + 1]
			local c = points[(i % n) + 1]
			filletCorner(a, points[i], c, radius, out)
		end
		table.insert(out, out[1]) -- close the loop
	else
		table.insert(out, points[1])
		for i = 2, n - 1 do
			filletCorner(points[i - 1], points[i], points[i + 1], radius, out)
		end
		table.insert(out, points[n])
	end
	return out
end

local function resample(points: { Point }): { Point }
	local out: { Point } = { points[1] }
	for i = 2, #points do
		local a, b = points[i - 1], points[i]
		local dx, dz = b.x - a.x, b.z - a.z
		local len = math.sqrt(dx * dx + dz * dz)
		if len < 0.01 then
			continue
		end
		local pieces = math.max(1, math.ceil(len / MAX_SEGMENT))
		for k = 1, pieces do
			table.insert(out, v(a.x + dx * k / pieces, a.z + dz * k / pieces))
		end
	end
	return out
end

-- Built once, on first require
RoadNetwork.Roads = {} :: { BuiltRoad }
RoadNetwork.Segments = {} :: { Segment }
local buckets: { [number]: { Segment } } = {}
local maxHalfWidth = 0

local function bucketKey(cx: number, cz: number): number
	return (cx + 1000) * 4096 + (cz + 1000)
end

for roadIndex, road in MapConfig.Roads do
	local kind = MapConfig.RoadKinds[road.Kind]
	assert(kind, `Config/Map: road {road.Name} has unknown kind {road.Kind}`)
	local radius = road.CornerRadius or MapConfig.ROAD_CORNER_RADIUS
	local polyline = resample(smooth(road.Points, road.Closed == true, radius))
	local length = 0
	local half = kind.Width / 2
	maxHalfWidth = math.max(maxHalfWidth, half)
	for i = 2, #polyline do
		local a, b = polyline[i - 1], polyline[i]
		local dx, dz = b.x - a.x, b.z - a.z
		local len = math.sqrt(dx * dx + dz * dz)
		if len < 0.01 then
			continue
		end
		length += len
		local seg: Segment = {
			ax = a.x,
			az = a.z,
			bx = b.x,
			bz = b.z,
			len = len,
			ux = dx / len,
			uz = dz / len,
			road = roadIndex,
			halfWidth = half,
			followA = kind.HillFollow,
			followB = kind.HillFollow,
		}
		table.insert(RoadNetwork.Segments, seg)
		local minCX = math.floor((math.min(a.x, b.x) - half) / BUCKET)
		local maxCX = math.floor((math.max(a.x, b.x) + half) / BUCKET)
		local minCZ = math.floor((math.min(a.z, b.z) - half) / BUCKET)
		local maxCZ = math.floor((math.max(a.z, b.z) + half) / BUCKET)
		for cx = minCX, maxCX do
			for cz = minCZ, maxCZ do
				local key = bucketKey(cx, cz)
				local list = buckets[key]
				if not list then
					list = {}
					buckets[key] = list
				end
				table.insert(list, seg)
			end
		end
	end
	table.insert(RoadNetwork.Roads, {
		Name = road.Name,
		KindName = road.Kind,
		Kind = kind,
		Label = road.Label,
		Polyline = polyline,
		Length = length,
	})
end

RoadNetwork.MAX_HALF_WIDTH = maxHalfWidth

-- Closest point on one segment to (x, z): returns distance, closest x, closest z, t (0..len).
local function segmentDistance(seg: Segment, x: number, z: number): (number, number, number, number)
	local t = (x - seg.ax) * seg.ux + (z - seg.az) * seg.uz
	t = math.clamp(t, 0, seg.len)
	local px, pz = seg.ax + seg.ux * t, seg.az + seg.uz * t
	local dx, dz = x - px, z - pz
	return math.sqrt(dx * dx + dz * dz), px, pz, t
end

-- Nearest road EDGE within `radius` studs of the edge (nil if none). "Nearest" compares edge
-- distances, so a wide highway wins over a trail whose centre line is slightly closer.
function RoadNetwork.Nearest(x: number, z: number, radius: number): Nearest?
	local reach = radius + maxHalfWidth
	local minCX = math.floor((x - reach) / BUCKET)
	local maxCX = math.floor((x + reach) / BUCKET)
	local minCZ = math.floor((z - reach) / BUCKET)
	local maxCZ = math.floor((z + reach) / BUCKET)
	local bestEdge = radius
	local bestX, bestZ, bestRoad, bestFollow = 0, 0, 0, 0
	for cx = minCX, maxCX do
		for cz = minCZ, maxCZ do
			local list = buckets[bucketKey(cx, cz)]
			if not list then
				continue
			end
			for _, seg in list do
				if seg.road == exclude then
					continue
				end
				local d, px, pz, t = segmentDistance(seg, x, z)
				local edge = d - seg.halfWidth
				if edge < bestEdge then
					bestEdge, bestX, bestZ, bestRoad = edge, px, pz, seg.road
					bestFollow = seg.followA + (seg.followB - seg.followA) * t / seg.len
				end
			end
		end
	end
	if bestRoad == 0 then
		return nil
	end
	return { Edge = bestEdge, X = bestX, Z = bestZ, Road = bestRoad, Follow = bestFollow }
end

-- Bumpy roads (trails) flatten out over FOLLOW_FADE studs where they meet another road.
local FOLLOW_FADE_START, FOLLOW_FADE_END = 10, 120
for _, seg in RoadNetwork.Segments do
	if seg.followA <= 0 then
		continue
	end
	local function fade(x: number, z: number): number
		local other = RoadNetwork.Nearest(x, z, FOLLOW_FADE_END, seg.road)
		if not other then
			return 1
		end
		local t = math.clamp((other.Edge - FOLLOW_FADE_START) / (FOLLOW_FADE_END - FOLLOW_FADE_START), 0, 1)
		return t * t * (3 - 2 * t)
	end
	seg.followA *= fade(seg.ax, seg.az)
	seg.followB *= fade(seg.bx, seg.bz)
end

function RoadNetwork.FindRoad(name: string): BuiltRoad?
	for _, road in RoadNetwork.Roads do
		if road.Name == name then
			return road
		end
	end
	return nil
end

return RoadNetwork
