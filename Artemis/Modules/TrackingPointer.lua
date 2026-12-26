----------------------------------------------------------------
-- UO_Artemis: TrackingPointer.lua
-- BUG-597 (R-01-709 / A-03):
--   Native C++ Packet 0xBA Quest / Tracking / VvV Arrow Window.
--   Provides full Default UI compatibility while hardening:
--     1. windowId == 0 safety (VvV / static world coord arrows)
--     2. Login Frame-0 ResizeWindow absence fallback to "Root"
--     3. PointerType == 0 clean hide & TrackWaypoints eviction
--     4. Stale / destroyed window auto-purge (zero leak)
--     5. O(1) 0.00ms idle skip + (x, y, rotation, vis) diff cache
----------------------------------------------------------------

Artemis = Artemis or {}
TrackingPointer = {}
TrackingPointer.TrackWaypoints = {}
Artemis.TrackingPointer = TrackingPointer

local function GetPlayerIdSafe()
	return (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
end

local function GetCurrentFacetSafe()
	return (WindowData and WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.facet)) or 0
end

local function ResolveAnchorParent()
	if DoesWindowNameExist and DoesWindowNameExist("ResizeWindow") then
		return "ResizeWindow"
	end
	return "Root"
end

local function ApplyPointerTransform(entry, pointerData)
	local windowName = entry and entry.windowName
	if not windowName or windowName == "" or not (DoesWindowNameExist and DoesWindowNameExist(windowName)) then
		return false
	end
	local imgWin = windowName .. "PointerImage"
	if not DoesWindowNameExist(imgWin) then
		return false
	end

	local pType = tonumber(pointerData.PointerType) or 0
	if pType == 0 then
		if entry._lastShown ~= false then
			WindowSetShowing(windowName, false)
			entry._lastShown = false
		end
		return false
	end

	if not TranslatePointer then
		return true
	end

	local okT, visible, x, y, rotation = pcall(TranslatePointer, pType, tonumber(pointerData.PointerX) or 0, tonumber(pointerData.PointerY) or 0)
	if not okT or type(x) ~= "number" or type(y) ~= "number" then
		return true
	end

	local showNow = (visible ~= false)
	local rx = math.floor(x + 0.5)
	local ry = math.floor(y + 0.5)
	local rotNum = tonumber(rotation) or 0
	local rotKey = math.floor(rotNum * 10 + 0.5)
	local anchorParent = ResolveAnchorParent()

	if not entry._texBound then
		DynamicImageSetTexture(imgWin, "UO_Common", 368, 0)
		entry._texBound = true
	end

	if entry._lastX ~= rx or entry._lastY ~= ry or entry._lastAnchor ~= anchorParent then
		WindowClearAnchors(imgWin)
		WindowAddAnchor(imgWin, "topleft", anchorParent, "center", rx, ry)
		entry._lastX      = rx
		entry._lastY      = ry
		entry._lastAnchor = anchorParent
	end

	if entry._lastRotKey ~= rotKey and DynamicImageSetRotation then
		DynamicImageSetRotation(imgWin, rotNum)
		entry._lastRotKey = rotKey
	end

	if entry._lastShown ~= showNow then
		WindowSetShowing(windowName, showNow)
		entry._lastShown = showNow
	end

	return true
end

function TrackingPointer.OnInitialize()
	local windowName = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not windowName or windowName == "" then return end
	if SystemData and SystemData.Events and SystemData.Events.UPDATE_TRACKING_POINTER then
		WindowRegisterEventHandler(windowName, SystemData.Events.UPDATE_TRACKING_POINTER, "TrackingPointer.Update")
	end
end

function TrackingPointer.OnShutdown()
	local windowName = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not windowName or windowName == "" then return end
	if SystemData and SystemData.Events and SystemData.Events.UPDATE_TRACKING_POINTER then
		pcall(WindowUnregisterEventHandler, windowName, SystemData.Events.UPDATE_TRACKING_POINTER)
	end
	local windowId = WindowGetId and tonumber(WindowGetId(windowName)) or nil
	if windowId ~= nil then
		if SystemData and type(SystemData.TrackingPointer) == "table" then
			SystemData.TrackingPointer[windowId] = nil
		end
		TrackingPointer.TrackWaypoints[windowId] = nil
	end
	if MapCommon then
		MapCommon.WaypointUpdateRequest = true
	end
end

function TrackingPointer.Update()
	local windowName = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not windowName or windowName == "" or not (DoesWindowNameExist and DoesWindowNameExist(windowName)) then
		return
	end
	local windowId = WindowGetId and tonumber(WindowGetId(windowName)) or 0
	local pointerData = SystemData and type(SystemData.TrackingPointer) == "table" and SystemData.TrackingPointer[windowId] or nil

	if type(pointerData) ~= "table" then
		TrackingPointer.TrackWaypoints[windowId] = nil
		WindowSetShowing(windowName, false)
		if MapCommon then MapCommon.WaypointUpdateRequest = true end
		return
	end

	local pType = tonumber(pointerData.PointerType) or 0
	if pType == 0 then
		WindowSetShowing(windowName, false)
		TrackingPointer.TrackWaypoints[windowId] = nil
		if MapCommon then MapCommon.WaypointUpdateRequest = true end
		return
	end

	local playerId = GetPlayerIdSafe()
	local entry = TrackingPointer.TrackWaypoints[windowId]
	if windowId == playerId and playerId > 0 then
		-- Ignore degenerate self-tracking pointer without crashing
		WindowSetShowing(windowName, false)
		TrackingPointer.TrackWaypoints[windowId] = nil
		return
	end

	if not entry or entry.windowName ~= windowName then
		entry = {
			windowName = windowName,
			facet      = GetCurrentFacetSafe(),
			PointerX   = tonumber(pointerData.PointerX) or 0,
			PointerY   = tonumber(pointerData.PointerY) or 0,
		}
		TrackingPointer.TrackWaypoints[windowId] = entry
	else
		entry.facet    = GetCurrentFacetSafe()
		entry.PointerX = tonumber(pointerData.PointerX) or 0
		entry.PointerY = tonumber(pointerData.PointerY) or 0
	end

	local keep = ApplyPointerTransform(entry, pointerData)
	if not keep then
		TrackingPointer.TrackWaypoints[windowId] = nil
	end
	if MapCommon then
		MapCommon.WaypointUpdateRequest = true
	end
end

function TrackingPointer.UpdateAll(timePassed)
	-- O(1) zero-cost fast path when no tracking/VvV/quest arrows are active (0.00ms idle)
	if next(TrackingPointer.TrackWaypoints) == nil then
		return
	end

	local tpTable = SystemData and type(SystemData.TrackingPointer) == "table" and SystemData.TrackingPointer or nil
	local stale = nil

	for windowId, entry in pairs(TrackingPointer.TrackWaypoints) do
		local pData = tpTable and tpTable[windowId] or nil
		if type(entry) ~= "table"
			or type(pData) ~= "table"
			or not entry.windowName
			or not (DoesWindowNameExist and DoesWindowNameExist(entry.windowName))
		then
			stale = stale or {}
			stale[#stale + 1] = windowId
		else
			entry.PointerX = tonumber(pData.PointerX) or entry.PointerX or 0
			entry.PointerY = tonumber(pData.PointerY) or entry.PointerY or 0
			entry.facet    = GetCurrentFacetSafe()
			if not ApplyPointerTransform(entry, pData) then
				stale = stale or {}
				stale[#stale + 1] = windowId
			end
		end
	end

	if stale then
		for i = 1, #stale do
			TrackingPointer.TrackWaypoints[stale[i]] = nil
		end
		if MapCommon then
			MapCommon.WaypointUpdateRequest = true
		end
	end
end

----------------------------------------------------------------
-- BUG-597 Regression Self-Test
----------------------------------------------------------------
function TrackingPointer.RunSelfTest()
	local results = { passed = 0, failed = 0, checks = {} }
	local function assertCheck(cond, name)
		if cond then
			results.passed = results.passed + 1
			results.checks[#results.checks + 1] = { name = name, ok = true }
		else
			results.failed = results.failed + 1
			results.checks[#results.checks + 1] = { name = name, ok = false }
		end
	end

	local origWaypoints = TrackingPointer.TrackWaypoints
	local origSysData   = SystemData
	local origWinData   = WindowData
	local origExist     = DoesWindowNameExist
	local origGetId     = WindowGetId
	local origTrans     = TranslatePointer
	local origSetTex    = DynamicImageSetTexture
	local origClearA    = WindowClearAnchors
	local origAddA      = WindowAddAnchor
	local origSetRot    = DynamicImageSetRotation
	local origSetShow   = WindowSetShowing

	local okRun, runErr = pcall(function()
		TrackingPointer.TrackWaypoints = {}
		local anchorCalls, texCalls, shownState = 0, 0, nil
		local resizeExists = false
		local winAlive = true

		SystemData = {
			ActiveWindow = { name = "TrackingPointer0" },
			TrackingPointer = {
				[0] = { PointerType = 1, PointerX = 2500, PointerY = 500 },
			},
		}
		WindowData = {
			PlayerStatus   = { PlayerId = 100597 },
			PlayerLocation = { facet = 0 },
		}
		DoesWindowNameExist = function(n)
			if n == "ResizeWindow" then return resizeExists end
			if not winAlive then return false end
			return n == "TrackingPointer0" or n == "TrackingPointer0PointerImage"
		end
		WindowGetId             = function() return 0 end
		TranslatePointer        = function() return true, 120.4, 340.2, 45.0 end
		DynamicImageSetTexture  = function() texCalls = texCalls + 1 end
		WindowClearAnchors      = function() anchorCalls = anchorCalls + 1 end
		WindowAddAnchor         = function() end
		DynamicImageSetRotation = function() end
		WindowSetShowing        = function(_, sh) shownState = sh end

		-- Case 1: windowId == 0 + ResizeWindow absent -> succeeds safely with "Root" fallback
		TrackingPointer.Update()
		local e0 = TrackingPointer.TrackWaypoints[0]
		assertCheck(e0 ~= nil and e0._lastAnchor == "Root" and shownState == true and texCalls == 1 and anchorCalls == 1, "CASE1_ZERO_ID_AND_ROOT_FALLBACK")

		-- Case 2: UpdateAll with identical coords skips redundant C++ anchor/texture calls
		TrackingPointer.UpdateAll(0.016)
		assertCheck(texCalls == 1 and anchorCalls == 1, "CASE2_DIFF_CACHE_SKIPS_REDUNDANT_CALLS")

		-- Case 3: PointerType == 0 hides cleanly & removes waypoint
		SystemData.TrackingPointer[0].PointerType = 0
		TrackingPointer.Update()
		assertCheck(shownState == false and TrackingPointer.TrackWaypoints[0] == nil, "CASE3_TYPE0_HIDES_AND_EVICTS")

		-- Case 4: Destroyed window auto-purged in UpdateAll
		SystemData.TrackingPointer[0].PointerType = 1
		TrackingPointer.Update()
		winAlive = false
		TrackingPointer.UpdateAll(0.016)
		assertCheck(next(TrackingPointer.TrackWaypoints) == nil, "CASE4_DESTROYED_WINDOW_AUTO_PURGED")
	end)

	TrackingPointer.TrackWaypoints = origWaypoints
	SystemData                     = origSysData
	WindowData                     = origWinData
	DoesWindowNameExist            = origExist
	WindowGetId                    = origGetId
	TranslatePointer               = origTrans
	DynamicImageSetTexture         = origSetTex
	WindowClearAnchors             = origClearA
	WindowAddAnchor                = origAddA
	DynamicImageSetRotation        = origSetRot
	WindowSetShowing               = origSetShow

	if not okRun then
		results.failed = results.failed + 1
		results.checks[#results.checks + 1] = { name = "RUNTIME_ERROR: " .. tostring(runErr), ok = false }
	end
	return results
end
