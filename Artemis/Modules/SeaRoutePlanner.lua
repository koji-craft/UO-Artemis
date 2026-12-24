----------------------------------------------------------------
-- Artemis Toroidal A* Sea Route Planner
-- File: Modules/SeaRoutePlanner.lua
--
-- Features:
--   - Uses precomputed galleon-safe ocean bitmaps from Data/SeaNavGrid.lua
--     (Felucca 0, Trammel 1, Tokuno 4; connected-ocean filtered).
--   - Toroidal outer-sea wrap-around (East<->West & North<->South).
--   - Flat-array binary min-heap weighted A* (zero per-node table GC churn).
--   - 2-ring coastal clearance penalty so ships naturally give capes wide berth.
--   - Direct Line-of-Sight shortcut & post-A* toroidal string-pulling smoothing.
--   - Toroidal edge-wrap segment splitter for clean map route rendering.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.SeaRoutePlanner = Artemis.SeaRoutePlanner or {}

local SRP = Artemis.SeaRoutePlanner

SRP.HEUR_WEIGHT   = 1.15
SRP.MAX_EXPAND    = 24000
SRP.SNAP_RADIUS   = 10   -- cells (160 tiles on Britannia, 80 tiles on Tokuno)
SRP.NEAR_SEA_RAD  = 2    -- cells around player to auto-show sea route preview on map

SRP._PreviewCache      = {}
SRP._PreviewCacheOrder = {}
SRP.MAX_PREVIEW_CACHE  = 4

-- 8-directional neighbor offsets: dx, dy, baseStepCost, isDiag
local DIRS_DX   = {  0,  1,  0, -1,  1,  1, -1, -1 }
local DIRS_DY   = { -1,  0,  1,  0, -1,  1,  1, -1 }
local DIRS_COST = { 1.0, 1.0, 1.0, 1.0, 1.41421356, 1.41421356, 1.41421356, 1.41421356 }
local DIRS_DIAG = { false, false, false, false, true, true, true, true }

----------------------------------------------------------------
-- 1. Pure Toroidal Geometry Helpers
----------------------------------------------------------------
function SRP.WrapDelta(fromVal, toVal, bound)
	local d = (tonumber(toVal) or 0) - (tonumber(fromVal) or 0)
	local wrapped = false
	if bound and bound > 0 then
		local half = bound * 0.5
		if d > half then
			d = d - bound
			wrapped = true
		elseif d < -half then
			d = d + bound
			wrapped = true
		end
	end
	return d, wrapped
end

function SRP.GetGridForFacet(facet)
	if not (Artemis and Artemis.SeaNavGrid and Artemis.SeaNavGrid.GetFacetGrid) then
		return nil
	end
	return Artemis.SeaNavGrid.GetFacetGrid(facet)
end

function SRP.IsInSeaBounds(grid, wx, wy)
	if not grid then return false end
	wx = tonumber(wx)
	wy = tonumber(wy)
	if not wx or not wy then return false end
	return wx >= 0 and wx < grid.worldW and wy >= 0 and wy < grid.worldH
end

function SRP.WorldToCell(grid, wx, wy)
	local gx = math.floor((tonumber(wx) or 0) / grid.cell) % grid.gw
	local gy = math.floor((tonumber(wy) or 0) / grid.cell) % grid.gh
	return gx, gy
end

function SRP.CellToWorld(grid, gx, gy)
	local wx = ((gx % grid.gw) * grid.cell) + math.floor(grid.cell * 0.5)
	local wy = ((gy % grid.gh) * grid.cell) + math.floor(grid.cell * 0.5)
	return wx, wy
end

function SRP.ToroidalVector(x1, y1, x2, y2, grid)
	local wW = grid and grid.worldW or nil
	local wH = grid and grid.worldH or nil
	local dx, wx = SRP.WrapDelta(x1, x2, wW)
	local dy, wy = SRP.WrapDelta(y1, y2, wH)
	return dx, dy, math.sqrt(dx * dx + dy * dy), (wx or wy)
end

-- Snap (gx, gy) to nearest passable sea cell within maxRadius cells (toroidally)
function SRP.SnapToSea(grid, gx, gy, maxRadius)
	local gw, gh = grid.gw, grid.gh
	local sea    = grid.sea
	gx = gx % gw
	gy = gy % gh
	if sea[gy * gw + gx + 1] then
		return gx, gy, false
	end
	local maxR = maxRadius or SRP.SNAP_RADIUS
	for r = 1, maxR do
		local bestX, bestY, bestD2 = nil, nil, 1e18
		for dy = -r, r do
			local ny = (gy + dy) % gh
			local rowBase = ny * gw
			for dx = -r, r do
				if math.abs(dx) == r or math.abs(dy) == r then
					local nx = (gx + dx) % gw
					if sea[rowBase + nx + 1] then
						local d2 = dx * dx + dy * dy
						if d2 < bestD2 then
							bestD2 = d2
							bestX  = nx
							bestY  = ny
						end
					end
				end
			end
		end
		if bestX ~= nil then
			return bestX, bestY, true
		end
	end
	return nil, nil, false
end

-- Fast O(r^2) check: is world coordinate (wx, wy) on or right next to navigable sea?
function SRP.IsNearSea(wx, wy, facet, maxCellRadius)
	local grid = SRP.GetGridForFacet(facet)
	if not grid or not SRP.IsInSeaBounds(grid, wx, wy) then
		return false
	end
	local gx, gy = SRP.WorldToCell(grid, wx, wy)
	local sx = SRP.SnapToSea(grid, gx, gy, maxCellRadius or SRP.NEAR_SEA_RAD)
	return sx ~= nil
end

----------------------------------------------------------------
-- 2. Toroidal Line-of-Sight (Supercover, No Land Corner Cutting)
----------------------------------------------------------------
function SRP.HasSeaLineOfSight(grid, gx1, gy1, gx2, gy2, avoidCoast)
	local gw, gh = grid.gw, grid.gh
	local sea      = grid.sea
	local coastPen = grid.coastPen
	local dx = SRP.WrapDelta(gx1, gx2, gw)
	local dy = SRP.WrapDelta(gy1, gy2, gh)
	local steps = math.max(math.abs(dx), math.abs(dy))
	if steps <= 0 then
		return sea[(gy1 % gh) * gw + (gx1 % gw) + 1] == true
	end

	local prevX = gx1 % gw
	local prevY = gy1 % gh
	for i = 1, steps do
		local t  = i / steps
		local cx = math.floor(gx1 + dx * t + 0.5) % gw
		local cy = math.floor(gy1 + dy * t + 0.5) % gh
		local idx = cy * gw + cx + 1
		if not sea[idx] then
			return false
		end
		-- Optional coastal safety during string-pulling (skip endpoints i==steps)
		if avoidCoast and i < steps and coastPen[idx] >= 1.5 then
			return false
		end
		-- Supercover diagonal corner check: prevent squeezing between two land corners
		if cx ~= prevX and cy ~= prevY then
			local idxA = prevY * gw + cx + 1
			local idxB = cy * gw + prevX + 1
			if (not sea[idxA]) or (not sea[idxB]) then
				return false
			end
			if avoidCoast and (coastPen[idxA] >= 1.5 or coastPen[idxB] >= 1.5) then
				return false
			end
		end
		prevX = cx
		prevY = cy
	end
	return true
end

----------------------------------------------------------------
-- 3. Flat-Array Binary-Heap Weighted Toroidal A* + String-Pulling
----------------------------------------------------------------
local function ComputeRouteMetrics(waypoints, grid)
	local totalDist = 0
	local hasWrap   = false
	for i = 1, #waypoints - 1 do
		local a, b = waypoints[i], waypoints[i + 1]
		local _, _, d, w = SRP.ToroidalVector(a.x, a.y, b.x, b.y, grid)
		totalDist = totalDist + d
		if w then hasWrap = true end
	end
	return totalDist, hasWrap
end

function SRP.PlanRoute(startX, startY, goalX, goalY, facet, opts)
	local grid = SRP.GetGridForFacet(facet)
	if not grid then
		return nil, "unsupported_facet"
	end
	startX = math.floor((tonumber(startX) or 0) + 0.5)
	startY = math.floor((tonumber(startY) or 0) + 0.5)
	goalX  = math.floor((tonumber(goalX) or 0) + 0.5)
	goalY  = math.floor((tonumber(goalY) or 0) + 0.5)

	if not SRP.IsInSeaBounds(grid, startX, startY) or not SRP.IsInSeaBounds(grid, goalX, goalY) then
		return nil, "out_of_bounds"
	end

	local rawSx, rawSy = SRP.WorldToCell(grid, startX, startY)
	local rawEx, rawEy = SRP.WorldToCell(grid, goalX, goalY)
	local sx, sy, snappedStart = SRP.SnapToSea(grid, rawSx, rawSy, SRP.SNAP_RADIUS)
	if sx == nil then
		return nil, "start_inland"
	end
	local ex, ey, snappedGoal = SRP.SnapToSea(grid, rawEx, rawEy, SRP.SNAP_RADIUS)
	if ex == nil then
		return nil, "goal_inland"
	end

	local gw, gh   = grid.gw, grid.gh
	local sea      = grid.sea
	local coastPen = grid.coastPen

	-- Fast path: same cell or clean direct sea line-of-sight
	if (sx == ex and sy == ey) or SRP.HasSeaLineOfSight(grid, sx, sy, ex, ey, true) then
		local wps = {
			{ x = startX, y = startY, isStart = true },
			{ x = goalX,  y = goalY,  isGoal  = true },
		}
		local totDist, hasWrap = ComputeRouteMetrics(wps, grid)
		return {
			facet        = grid.facet,
			waypoints    = wps,
			totalDist    = totDist,
			hasWrap      = hasWrap,
			usedDetour   = false,
			snappedStart = snappedStart,
			snappedGoal  = snappedGoal,
			expanded     = 0,
		}, "direct"
	end

	-- Flat-array binary min-heap A* (zero per-node table allocations)
	local startIdx = sy * gw + sx + 1
	local goalIdx  = ey * gw + ex + 1
	local hw       = SRP.HEUR_WEIGHT
	local maxExp   = (opts and tonumber(opts.maxExpand)) or SRP.MAX_EXPAND

	local heapIdx  = {}
	local heapF    = {}
	local heapLen  = 0
	local bestG    = {}
	local parent   = {}
	local closed   = {}

	local function HeapPush(nodeIdx, fVal)
		heapLen = heapLen + 1
		local i = heapLen
		heapIdx[i] = nodeIdx
		heapF[i]   = fVal
		while i > 1 do
			local p = math.floor(i * 0.5)
			if heapF[p] <= heapF[i] then break end
			heapIdx[p], heapIdx[i] = heapIdx[i], heapIdx[p]
			heapF[p],   heapF[i]   = heapF[i],   heapF[p]
			i = p
		end
	end

	local function HeapPop()
		local topIdx = heapIdx[1]
		local lastIdx = heapIdx[heapLen]
		local lastF   = heapF[heapLen]
		heapIdx[heapLen] = nil
		heapF[heapLen]   = nil
		heapLen = heapLen - 1
		if heapLen > 0 then
			local i = 1
			heapIdx[1] = lastIdx
			heapF[1]   = lastF
			while true do
				local l = i * 2
				local r = l + 1
				local smallest = i
				if l <= heapLen and heapF[l] < heapF[smallest] then smallest = l end
				if r <= heapLen and heapF[r] < heapF[smallest] then smallest = r end
				if smallest == i then break end
				heapIdx[i], heapIdx[smallest] = heapIdx[smallest], heapIdx[i]
				heapF[i],   heapF[smallest]   = heapF[smallest],   heapF[i]
				i = smallest
			end
		end
		return topIdx
	end

	local function Heuristic(cx, cy)
		local dx = math.abs(ex - cx)
		local altX = gw - dx
		if altX < dx then dx = altX end
		local dy = math.abs(ey - cy)
		local altY = gh - dy
		if altY < dy then dy = altY end
		if dx < dy then
			return (dy + 0.41421356 * dx) * hw
		else
			return (dx + 0.41421356 * dy) * hw
		end
	end

	bestG[startIdx] = 0.0
	HeapPush(startIdx, Heuristic(sx, sy))

	local found    = false
	local expanded = 0

	while heapLen > 0 do
		local curIdx = HeapPop()
		if not closed[curIdx] then
			closed[curIdx] = true
			if curIdx == goalIdx then
				found = true
				break
			end
			expanded = expanded + 1
			if expanded > maxExp then
				break
			end

			local curG  = bestG[curIdx]
			local zIdx  = curIdx - 1
			local curY  = math.floor(zIdx / gw)
			local curX  = zIdx - curY * gw
			local curRowBase = curY * gw

			for d = 1, 8 do
				local nx = curX + DIRS_DX[d]
				if nx < 0 then nx = gw - 1 elseif nx >= gw then nx = 0 end
				local ny = curY + DIRS_DY[d]
				if ny < 0 then ny = gh - 1 elseif ny >= gh then ny = 0 end
				local nRowBase = ny * gw
				local nIdx = nRowBase + nx + 1

				if sea[nIdx] and not closed[nIdx] then
					local cornerOk = true
					if DIRS_DIAG[d] then
						if (not sea[curRowBase + nx + 1]) or (not sea[nRowBase + curX + 1]) then
							cornerOk = false
						end
					end
					if cornerOk then
						local ng = curG + DIRS_COST[d] + (coastPen[nIdx] or 0.0)
						local prevBest = bestG[nIdx]
						if prevBest == nil or ng < prevBest then
							bestG[nIdx]  = ng
							parent[nIdx] = curIdx
							HeapPush(nIdx, ng + Heuristic(nx, ny))
						end
					end
				end
			end
		end
	end

	if not found then
		return nil, "no_sea_path"
	end

	-- Reconstruct reversed cell chain -> forward cell chain
	local revCells = {}
	local walk = goalIdx
	while walk ~= nil do
		revCells[#revCells + 1] = walk
		if walk == startIdx then break end
		walk = parent[walk]
	end
	local cellX, cellY = {}, {}
	local nCells = #revCells
	for i = 1, nCells do
		local z = revCells[nCells - i + 1] - 1
		local cy = math.floor(z / gw)
		cellX[i] = z - cy * gw
		cellY[i] = cy
	end

	-- Greedy toroidal string-pulling (collapses staircase grid cells into clean turning waypoints)
	local smoothX, smoothY = { cellX[1] }, { cellY[1] }
	local anchor = 1
	while anchor < nCells do
		local farthest = anchor + 1
		-- Binary or backward scan from nCells down to anchor + 2 for maximum skip
		for probe = nCells, anchor + 2, -1 do
			-- Use safe coastal avoidance for intermediate segments so turns stay offshore
			local avoidCoast = (probe < nCells and anchor > 1) or (coastPen[cellY[anchor] * gw + cellX[anchor] + 1] < 1.5 and coastPen[cellY[probe] * gw + cellX[probe] + 1] < 1.5)
			if SRP.HasSeaLineOfSight(grid, cellX[anchor], cellY[anchor], cellX[probe], cellY[probe], avoidCoast) then
				farthest = probe
				break
			end
		end
		smoothX[#smoothX + 1] = cellX[farthest]
		smoothY[#smoothY + 1] = cellY[farthest]
		anchor = farthest
	end

	-- Convert smoothed cells to world coordinates, anchoring exact start & goal
	local waypoints = {}
	waypoints[1] = { x = startX, y = startY, isStart = true }
	-- Include snapped sea exit point if start was snapped from shore/dock
	if snappedStart and #smoothX >= 1 then
		local wx0, wy0 = SRP.CellToWorld(grid, smoothX[1], smoothY[1])
		local _, _, ds = SRP.ToroidalVector(startX, startY, wx0, wy0, grid)
		if ds >= 10 then
			waypoints[#waypoints + 1] = { x = wx0, y = wy0 }
		end
	end
	for i = 2, #smoothX - 1 do
		local wx, wy = SRP.CellToWorld(grid, smoothX[i], smoothY[i])
		waypoints[#waypoints + 1] = { x = wx, y = wy }
	end
	-- Include snapped sea approach point if goal was snapped from shore/harbor
	if snappedGoal and #smoothX >= 1 then
		local wxE, wyE = SRP.CellToWorld(grid, smoothX[#smoothX], smoothY[#smoothX])
		local _, _, de = SRP.ToroidalVector(wxE, wyE, goalX, goalY, grid)
		if de >= 10 then
			waypoints[#waypoints + 1] = { x = wxE, y = wyE }
		end
	end
	waypoints[#waypoints + 1] = { x = goalX, y = goalY, isGoal = true }

	local totDist, hasWrap = ComputeRouteMetrics(waypoints, grid)
	return {
		facet        = grid.facet,
		waypoints    = waypoints,
		totalDist    = totDist,
		hasWrap      = hasWrap,
		usedDetour   = (#waypoints > 2),
		snappedStart = snappedStart,
		snappedGoal  = snappedGoal,
		expanded     = expanded,
	}, "astar"
end

----------------------------------------------------------------
-- 4. Multi-Slot Cached Preview Route & Unified Nav Vector Resolver
----------------------------------------------------------------
function SRP.ClearCache()
	SRP._PreviewCache      = {}
	SRP._PreviewCacheOrder = {}
end

function SRP.GetPreviewRoute(px, py, gx, gy, facet)
	local grid = SRP.GetGridForFacet(facet)
	if not grid then return nil end
	if not SRP.IsInSeaBounds(grid, px, py) or not SRP.IsInSeaBounds(grid, gx, gy) then
		return nil
	end
	-- Only auto-preview sea routes when player is on or adjacent to ocean water
	if not SRP.IsNearSea(px, py, facet, SRP.NEAR_SEA_RAD) then
		return nil
	end
	local pcx, pcy = SRP.WorldToCell(grid, px, py)
	local igx = math.floor((tonumber(gx) or 0) + 0.5)
	local igy = math.floor((tonumber(gy) or 0) + 0.5)
	local key = string.format("%d:%d,%d->%d,%d", grid.facet, pcx, pcy, igx, igy)
	local cached = SRP._PreviewCache[key]
	if cached ~= nil then
		return (cached ~= false) and cached or nil
	end
	local route = SRP.PlanRoute(px, py, igx, igy, facet)
	SRP._PreviewCache[key] = route or false
	SRP._PreviewCacheOrder[#SRP._PreviewCacheOrder + 1] = key
	if #SRP._PreviewCacheOrder > SRP.MAX_PREVIEW_CACHE then
		local oldest = table.remove(SRP._PreviewCacheOrder, 1)
		if oldest then
			SRP._PreviewCache[oldest] = nil
		end
	end
	return route
end

-- Unified Navigation Vector Resolver (Single Source of Truth for Compass Ring, THN Runway, and Map)
-- Returns: dirDx, dirDy, displayDist, isWrapped, isSeaRoute
--   1) Active BoatAutopilot matching target -> active A* waypoint direction & remaining route distance
--   2) Player on/near sea -> cached A* sea route next waypoint (or toroidal fallback if goal is inland)
--   3) Player inland / non-sea facet -> exact planar vector (zero impact on land Treasure Hunts)
function SRP.ResolveNavVector(px, py, tx, ty, facet, opts)
	local npx = tonumber(px) or 0
	local npy = tonumber(py) or 0
	local ntx = tonumber(tx) or 0
	local nty = tonumber(ty) or 0
	local pf  = tonumber(facet)
	local grid = (pf ~= nil) and SRP.GetGridForFacet(pf) or nil

	-- 1. Active BoatAutopilot matching this target
	local preferAP = not (opts and opts.preferAutopilot == false)
	local ba = preferAP and Artemis and Artemis.BoatAutopilot or nil
	if ba and ba.Active and ba.TargetFacet == pf and ba.RouteWaypoints and #ba.RouteWaypoints >= 2 then
		local rgx = tonumber(ba.RouteGoalX)
		local rgy = tonumber(ba.RouteGoalY)
		if rgx and rgy and math.abs(ntx - rgx) <= 6 and math.abs(nty - rgy) <= 6 then
			local wps = ba.RouteWaypoints
			local idx = math.min(#wps, math.max(1, tonumber(ba.RouteIndex) or 2))
			local wp  = wps[idx]
			local dirDx, dirDy = SRP.ToroidalVector(npx, npy, wp.x, wp.y, grid)
			local remDist, anyWrap = ba.ComputeRemainingRouteDist(npx, npy, pf)
			return dirDx, dirDy, remDist, (anyWrap == true), true
		end
	end

	-- 2. Player on/near navigable sea -> cached A* route (land avoidance + world wrap)
	if grid and SRP.IsInSeaBounds(grid, npx, npy) and SRP.IsInSeaBounds(grid, ntx, nty)
		and SRP.IsNearSea(npx, npy, pf, SRP.NEAR_SEA_RAD) then
		local route = SRP.GetPreviewRoute(npx, npy, ntx, nty, pf)
		if route and route.waypoints and #route.waypoints >= 2 then
			local wps = route.waypoints
			local nextIdx = 2
			-- Skip an immediate corner if player is already within 14 tiles of it
			if #wps >= 3 then
				local _, _, d2 = SRP.ToroidalVector(npx, npy, wps[2].x, wps[2].y, grid)
				if d2 <= 14 then
					nextIdx = 3
				end
			end
			local wp = wps[nextIdx]
			local dirDx, dirDy, remDist, segWrap = SRP.ToroidalVector(npx, npy, wp.x, wp.y, grid)
			local anyWrap = (segWrap == true) or (route.hasWrap == true)
			for i = nextIdx, #wps - 1 do
				local _, _, legD, legW = SRP.ToroidalVector(wps[i].x, wps[i].y, wps[i + 1].x, wps[i + 1].y, grid)
				remDist = remDist + legD
				if legW then anyWrap = true end
			end
			return dirDx, dirDy, remDist, anyWrap, true
		end
		-- Destination inland while player is at sea -> toroidal shortest direction fallback
		local dx, dy, dist, wrapped = SRP.ToroidalVector(npx, npy, ntx, nty, grid)
		return dx, dy, dist, (wrapped == true), false
	end

	-- 3. Player inland or unsupported facet -> exact planar vector (100% unchanged for land THN)
	local dx = ntx - npx
	local dy = nty - npy
	return dx, dy, math.sqrt(dx * dx + dy * dy), false, false
end

----------------------------------------------------------------
-- 5. Toroidal Segment Splitter for Clean Map Rendering
----------------------------------------------------------------
-- Splits a potentially world-wrapping segment (x1,y1)->(x2,y2) into 1..3 non-wrapping
-- world-coordinate sub-segments so the map never draws a line backwards across the continent.
function SRP.SplitSegmentForMap(x1, y1, x2, y2, facet)
	local grid = SRP.GetGridForFacet(facet)
	if not grid then
		return { { x1 = x1, y1 = y1, x2 = x2, y2 = y2, wrapped = false } }
	end
	local wW, wH = grid.worldW, grid.worldH
	local dx, wx = SRP.WrapDelta(x1, x2, wW)
	local dy, wy = SRP.WrapDelta(y1, y2, wH)
	if (not wx) and (not wy) then
		return { { x1 = x1, y1 = y1, x2 = x2, y2 = y2, wrapped = false } }
	end

	-- Collect fractional crossing times t in (0, 1) where the unwrapped ray crosses x=0|wW or y=0|wH
	local cuts = {}
	if wx and dx ~= 0 then
		local boundX = (dx > 0) and wW or 0
		local tx = (boundX - x1) / dx
		if tx > 0.0001 and tx < 0.9999 then
			cuts[#cuts + 1] = tx
		end
	end
	if wy and dy ~= 0 then
		local boundY = (dy > 0) and wH or 0
		local ty = (boundY - y1) / dy
		if ty > 0.0001 and ty < 0.9999 then
			cuts[#cuts + 1] = ty
		end
	end
	table.sort(cuts)

	local segs = {}
	local tPrev = 0.0
	local eps = 0.0005
	local allT = {}
	for i = 1, #cuts do allT[#allT + 1] = cuts[i] end
	allT[#allT + 1] = 1.0

	for i = 1, #allT do
		local tNext = allT[i]
		if (tNext - tPrev) > 0.001 then
			-- Sample midpoint to determine which wrapped copy (tile shift) this sub-segment lives in
			local tMid = (tPrev + tNext) * 0.5
			local mx = x1 + dx * tMid
			local my = y1 + dy * tMid
			local shiftX = math.floor(mx / wW) * wW
			local shiftY = math.floor(my / wH) * wH

			local sx1 = (x1 + dx * (tPrev + eps)) - shiftX
			local sy1 = (y1 + dy * (tPrev + eps)) - shiftY
			local sx2 = (x1 + dx * (tNext - eps)) - shiftX
			local sy2 = (y1 + dy * (tNext - eps)) - shiftY
			if i == 1 then sx1, sy1 = x1, y1 end
			if i == #allT then sx2, sy2 = x2, y2 end

			-- Clamp cleanly to [0, wW-1] x [0, wH-1]
			sx1 = math.max(0, math.min(wW - 1, sx1))
			sy1 = math.max(0, math.min(wH - 1, sy1))
			sx2 = math.max(0, math.min(wW - 1, sx2))
			sy2 = math.max(0, math.min(wH - 1, sy2))

			segs[#segs + 1] = { x1 = sx1, y1 = sy1, x2 = sx2, y2 = sy2, wrapped = true }
		end
		tPrev = tNext
	end
	return segs
end

----------------------------------------------------------------
-- 6. Unit Self-Test Suite (/script Artemis.SeaRoutePlanner.RunSelfTestSuite())
----------------------------------------------------------------
function SRP.RunSelfTestSuite()
	local passCnt, failCnt = 0, 0
	local fails = {}
	local function Check(cond, name)
		if cond then
			passCnt = passCnt + 1
		else
			failCnt = failCnt + 1
			fails[#fails + 1] = name
		end
	end

	-- 1. Lazy decode of Felucca(0), Trammel(1), Tokuno(4)
	local g0 = SRP.GetGridForFacet(0)
	local g1 = SRP.GetGridForFacet(1)
	local g4 = SRP.GetGridForFacet(4)
	Check(g0 ~= nil and g0.gw == 320 and g0.gh == 256, "SRP_Decode_Felucca_320x256")
	Check(g1 ~= nil and g1.gw == 320 and g1.gh == 256, "SRP_Decode_Trammel_320x256")
	Check(g4 ~= nil and g4.gw == 181 and g4.gh == 181, "SRP_Decode_Tokuno_181x181")

	-- 2. Open ocean direct LOS shortcut (0 nodes expanded)
	local rDir, modeDir = SRP.PlanRoute(200, 200, 400, 200, 1)
	Check(rDir ~= nil and modeDir == "direct" and #rDir.waypoints == 2 and rDir.usedDetour == false, "SRP_DirectOpenSea_FastPath")

	-- 3. East-West toroidal wrap route (Trammel 200,2000 -> 4900,2000 wraps across x=0|5120, dist ~ 420 tiles)
	local rWrapE = SRP.PlanRoute(200, 2000, 4900, 2000, 1)
	Check(rWrapE ~= nil and rWrapE.hasWrap == true and rWrapE.totalDist < 600, "SRP_Trammel_EastWestWrap_Shortest")

	-- 4. North-South toroidal wrap route (Trammel 2600,120 -> 2600,3960 wraps across y=0|4096)
	local rWrapN = SRP.PlanRoute(2600, 120, 2600, 3960, 1)
	Check(rWrapN ~= nil and rWrapN.hasWrap == true and rWrapN.totalDist < 400, "SRP_Trammel_NorthSouthWrap_Shortest")

	-- 5. Continent / island detour (Britain Bay 1490,1820 -> Moonglow East 4550,1150)
	local rDetour = SRP.PlanRoute(1490, 1820, 4550, 1150, 1)
	local allInterSea = true
	if rDetour and rDetour.waypoints then
		for i = 2, #rDetour.waypoints - 1 do
			local wp = rDetour.waypoints[i]
			local cx, cy = SRP.WorldToCell(g1, wp.x, wp.y)
			if not g1.sea[cy * g1.gw + cx + 1] then
				allInterSea = false
			end
		end
	else
		allInterSea = false
	end
	Check(rDetour ~= nil and rDetour.usedDetour == true and #rDetour.waypoints >= 3 and allInterSea, "SRP_Trammel_BritainToMoonglow_LandAvoidance")

	-- 6. Tokuno wrap & island avoidance
	local rTok = SRP.PlanRoute(80, 720, 1380, 720, 4)
	Check(rTok ~= nil and rTok.hasWrap == true and rTok.totalDist < 220, "SRP_Tokuno_EastWestWrap")

	-- 7. Deep inland rejection (Yew / Britain interior far from water)
	local rInland, whyInland = SRP.PlanRoute(200, 200, 1450, 1200, 1)
	Check(rInland == nil and whyInland == "goal_inland", "SRP_DeepInland_RejectedCleanly")

	-- 8. Toroidal segment splitter produces 2 clean edge-clipped sub-segments without crossing continent
	local segs = SRP.SplitSegmentForMap(5050, 2000, 80, 2000, 1)
	Check(#segs == 2 and segs[1].x1 == 5050 and segs[1].x2 >= 5110 and segs[2].x1 <= 10 and segs[2].x2 == 80, "SRP_SplitSegment_WrapEdgeClip")

	-- 9. Unified ResolveNavVector: inland player gets exact planar vector (zero THN impact), sea player gets wrapped A* vector
	local ldx, ldy, ldist, lwrap, lsea = SRP.ResolveNavVector(1450, 1200, 4900, 1200, 1, { preferAutopilot = false })
	Check(ldx == 3450 and ldy == 0 and math.floor(ldist + 0.5) == 3450 and lwrap == false and lsea == false, "SRP_ResolveNav_InlandPlanar")
	local sdx, _, sdist, swrap, ssea = SRP.ResolveNavVector(200, 2000, 4900, 2000, 1, { preferAutopilot = false })
	Check(sdx < 0 and sdist < 600 and swrap == true and ssea == true, "SRP_ResolveNav_SeaWrapAndAStar")

	local summary = string.format("[SeaRoutePlanner SelfTest] PASS=%d FAIL=%d%s",
		passCnt, failCnt, (failCnt > 0) and (" (" .. table.concat(fails, ", ") .. ")") or "")
	if Debug and Debug.Print then Debug.Print(summary) end
	if Artemis and Artemis.Log then pcall(Artemis.Log, summary) end
	return failCnt == 0, passCnt, failCnt, fails
end
