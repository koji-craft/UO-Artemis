----------------------------------------------------------------
-- Artemis Boat Autopilot to Map Pin (Pattern 1: Direct Single-Pin Sail)
-- File: Modules/BoatAutopilot.lua
--
-- BUG-541 (R-01-651):
--   Sails the player's ship automatically toward MapWindow.NavTarget.
--   - Toroidal outer-sea world wrap (Britannia 5120x4096, Tokuno 1448x1448)
--   - Server-line lag recovery (4.0s stuck -> 1x command resend + 2.5s grace)
--   - Lightweight lateral slide obstacle avoidance (max 2 attempts -> safe stop)
--   - Zero-cost idle (Scheduler registered ONLY while sailing; HUD lazy-built)
--   - Full 7-theme support & JP/EN localization via Artemis.W(...)
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.BoatAutopilot = Artemis.BoatAutopilot or {}

local BA = Artemis.BoatAutopilot

BA.WIN_NAME          = "ArtemisBoatAutopilotHUD"
BA.ACTION_ID         = 5157
BA.ICON_ID           = 890099

-- Tuning constants
BA.ARRIVE_DIST       = 4       -- tiles: send "stop" and complete at final destination
BA.WAYPOINT_ARRIVE_DIST = 14   -- tiles: advance to next intermediate sea route waypoint at full speed
BA.SLOW_DIST         = 12      -- tiles: switch to slow forward / slow diag near final destination
BA.TELEPORT_JUMP     = 24      -- tiles (after toroidal wrap): abort as recall/gate
BA.MIN_CMD_INTERVAL  = 1.2     -- seconds between speech commands (anti-spam)
BA.TURN_COOLDOWN     = 1.5     -- seconds to wait after turn/turn around before forward (BUG-543)
BA.CALIB_TIMEOUT     = 2.8     -- seconds to wait for 1-tile calibration step (BUG-543: lag resilience)
BA.CALIB_SETTLE_SEC  = 0.6     -- seconds to wait after stop before back one (BUG-543: prevent 180-deg cross)
BA.NO_TURN_DURATION  = 20.0    -- seconds for 8-way direct sail fallback when turns fail twice (BUG-543)
BA.STUCK_THRESHOLD   = 4.0     -- seconds without movement before server-line retry
BA.RETRY_GRACE       = 2.5     -- seconds to wait after server-line resend
BA.SLIDE_DURATION    = 2.5     -- seconds max for lateral slide attempt
BA.SLIDE_TILES       = 3       -- tiles lateral displacement to resume forward early
BA.POST_AVOID_WATCH  = 2.5     -- seconds after slide to detect immediate re-stall
BA.MAX_AVOID_TRIES   = 2       -- max lateral slide attempts before safe stop

-- Bow-relative movement command offset degrees (0=bow, +90=starboard, 180=stern, -90=port)
BA.CMD_OFFSET_DEG = {
	["forward"]            = 0,
	["slow forward"]       = 0,
	["forward right"]      = 45,
	["slow forward right"] = 45,
	["right"]              = 90,
	["slow right"]         = 90,
	["back right"]         = 135,
	["slow back right"]    = 135,
	["back"]               = 180,
	["slow back"]          = 180,
	["back left"]          = -135,
	["slow back left"]     = -135,
	["left"]               = -90,
	["slow left"]          = -90,
	["forward left"]       = -45,
	["slow forward left"]  = -45,
}

local OFFSET_TO_BASE_CMD = {
	[0]    = "forward",
	[45]   = "forward right",
	[90]   = "right",
	[135]  = "back right",
	[180]  = "back",
	[-135] = "back left",
	[-90]  = "left",
	[-45]  = "forward left",
}

-- Runtime state
BA.Active            = false
BA.Mode              = "IDLE"  -- "IDLE" | "CALIB_FWD" | "CALIB_SETTLE" | "CALIB_BACK" | "CRUISING" | "SERVER_RETRY" | "AVOID_SLIDE"
BA.Heading           = nil     -- 0=N, 1=E, 2=S, 3=W
BA.TargetFacet       = nil
BA.LastX             = nil
BA.LastY             = nil
BA.LastMoveAt        = 0
BA.ModeEnteredAt     = 0
BA.LastCmdSentAt     = -99
BA.LastCmdStr        = ""
BA.TurnWaitUntil     = 0
BA.LastOwnStopAt     = -99
BA.LastChatIdx       = 0
BA.AvoidCount        = 0
BA.AvoidDir          = nil     -- "right" | "left"
BA.SlideStartX       = 0
BA.SlideStartY       = 0
BA.PostAvoidUntil    = 0
BA.MoveTrackStartX   = nil
BA.MoveTrackStartY   = nil
BA.MoveTrackStartDist = nil
BA.MoveTrackCmd      = ""
BA.PendingTurnPrevHeading     = nil
BA.PendingTurnExpectedHeading = nil
BA.PendingTurnCmd             = nil
BA.TurnFailStreak    = 0
BA.NoTurnUntil       = 0
BA.RouteWaypoints    = nil     -- A* smoothed waypoints: { {x,y}, ..., {x,y} }
BA.RouteIndex        = 2       -- active leg destination index in RouteWaypoints
BA.RouteUsedDetour   = false
BA.RouteHasWrap      = false
BA.RouteGoalX        = nil
BA.RouteGoalY        = nil
BA.HudBuilt          = false
BA.HudCtrls          = nil
BA._LastHudKey       = ""
BA._SimClock         = nil     -- optional mock clock for RunSelfTestSuite

local HEADING_LABELS_JP = {
	[0] = "北(N)",
	[1] = "東(E)",
	[2] = "南(S)",
	[3] = "西(W)",
}

local MODE_LABELS_JP = {
	IDLE         = "停止",
	CALIB_FWD    = "方位測定",
	CALIB_SETTLE = "方位再測定準備",
	CALIB_BACK   = "方位測定(後退)",
	CRUISING     = "航行中",
	SERVER_RETRY = "再始動中",
	AVOID_SLIDE  = "横スライド回避",
}

local function W(str)
	if Artemis and Artemis.W then
		return Artemis.W(str)
	end
	return StringToWString(tostring(str or ""))
end

local function S(wstr)
	if Artemis and Artemis.ToUTF8 then
		return Artemis.ToUTF8(wstr)
	end
	if type(wstr) == "string" then return wstr end
	if type(wstr) == "wstring" then return WStringToString(wstr) end
	return tostring(wstr or "")
end

local function Now()
	if BA._SimClock ~= nil then
		return BA._SimClock
	end
	if Artemis and Artemis.Scheduler and tonumber(Artemis.Scheduler.TotalTime) then
		return tonumber(Artemis.Scheduler.TotalTime)
	end
	if Interface and tonumber(Interface.TimeSinceLogin) then
		return tonumber(Interface.TimeSinceLogin)
	end
	return 0
end

local function Notify(msg, isOverhead)
	local text = tostring(msg or "")
	if text == "" then return end
	if isOverhead and WindowUtils and WindowUtils.SendOverheadText then
		pcall(WindowUtils.SendOverheadText, W(text), 1152, false)
	end
	local fullW = W("[自動航行] " .. text)
	local sysFilter = (SystemData and SystemData.ChatLogFilters and SystemData.ChatLogFilters.SYSTEM) or 1
	if PrintWStringToChatWindow then
		pcall(PrintWStringToChatWindow, fullW, sysFilter)
	elseif WindowUtils and WindowUtils.ChatPrint then
		pcall(WindowUtils.ChatPrint, fullW, sysFilter)
	elseif TextLogAddEntry then
		pcall(TextLogAddEntry, "Chat", sysFilter, fullW)
	end
end

local function IsPlayerDead()
	local ps = WindowData and WindowData.PlayerStatus
	if not ps then return false end
	if ps.IsDead == true then return true end
	local maxHp = tonumber(ps.MaxHealth) or 0
	local curHp = tonumber(ps.CurrentHealth) or 0
	if maxHp > 0 and curHp <= 0 then return true end
	return false
end

local function GetPlayerPos()
	local pl = WindowData and WindowData.PlayerLocation
	if not pl then return nil, nil, nil end
	local x = tonumber(pl.x)
	local y = tonumber(pl.y)
	local f = tonumber(pl.facet)
	if x == nil or y == nil or f == nil then return nil, nil, nil end
	return math.floor(x + 0.5), math.floor(y + 0.5), math.floor(f + 0.5)
end

----------------------------------------------------------------
-- 1. Pure Toroidal Geometry & Steering Logic (Unit-Testable)
----------------------------------------------------------------
function BA.GetSeaWrapBounds(facet, x1, y1, x2, y2)
	if MapWindow and MapWindow.GetSeaWrapBounds then
		return MapWindow.GetSeaWrapBounds(facet, x1, y1, x2, y2)
	end
	local f = tonumber(facet)
	if f == 0 or f == 1 then
		if x1 >= 0 and x1 < 5120 and y1 >= 0 and y1 < 4096
			and x2 >= 0 and x2 < 5120 and y2 >= 0 and y2 < 4096 then
			return 5120, 4096
		end
	elseif f == 4 then
		if x1 >= 0 and x1 < 1448 and y1 >= 0 and y1 < 1448
			and x2 >= 0 and x2 < 1448 and y2 >= 0 and y2 < 1448 then
			return 1448, 1448
		end
	end
	return nil, nil
end

function BA.WrapDelta(fromVal, toVal, bound)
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

function BA.ComputeToroidalVector(x1, y1, x2, y2, facet)
	local nx1 = tonumber(x1) or 0
	local ny1 = tonumber(y1) or 0
	local nx2 = tonumber(x2) or 0
	local ny2 = tonumber(y2) or 0
	local wrapW, wrapH = BA.GetSeaWrapBounds(facet, nx1, ny1, nx2, ny2)
	local dx, wx = BA.WrapDelta(nx1, nx2, wrapW)
	local dy, wy = BA.WrapDelta(ny1, ny2, wrapH)
	local dist = math.sqrt(dx * dx + dy * dy)
	return dx, dy, dist, (wx or wy)
end

-- Heading index: 0=N (dy<0), 1=E (dx>0), 2=S (dy>0), 3=W (dx<0)
function BA.HeadingFromDelta(dx, dy)
	dx = tonumber(dx) or 0
	dy = tonumber(dy) or 0
	if dx == 0 and dy == 0 then return nil end
	if math.abs(dy) >= math.abs(dx) then
		return (dy < 0) and 0 or 2
	else
		return (dx > 0) and 1 or 3
	end
end

-- Infer true bow heading (0=N, 1=E, 2=S, 3=W) from ANY 8-way movement command & observed displacement (BUG-543)
function BA.InferHeadingFromMove(cmd, obsDx, obsDy)
	local offset = BA.CMD_OFFSET_DEG[cmd]
	if offset == nil then return nil end
	obsDx = tonumber(obsDx) or 0
	obsDy = tonumber(obsDy) or 0
	if obsDx == 0 and obsDy == 0 then return nil end
	local obsDeg = math.deg(math.atan2(obsDx, -obsDy)) -- 0=N, +90=E, +-180=S, -90=W
	local bowDeg = (obsDeg - offset) % 360
	return math.floor(((bowDeg + 45) % 360) / 90) % 4
end

-- Returns signed angle diff in [-180, +180]: positive = target is to the right (CW) of bow
function BA.ComputeHeadingDiffDeg(dx, dy, headingIdx)
	local targetDeg  = math.deg(math.atan2(dx, -dy)) -- 0=N, +90=E, +-180=S, -90=W
	local headingDeg = ((tonumber(headingIdx) or 0) % 4) * 90.0
	local diff = ((targetDeg - headingDeg + 540.0) % 360.0) - 180.0
	return diff
end

-- Steering command selection with +-15 deg hysteresis deadband and optional noTurnMode (8-way direct sail)
function BA.SelectSteeringCommand(diffDeg, dist, prevCmd, noTurnMode)
	dist = tonumber(dist) or 0
	if dist <= BA.ARRIVE_DIST then
		return "stop", "arrived"
	end

	local diff    = tonumber(diffDeg) or 0
	local absDiff = math.abs(diff)
	local isSlow  = (dist <= BA.SLOW_DIST)

	-- BUG-543: No-turn 8-way direct sailing fallback (when turn commands fail repeatedly)
	if noTurnMode then
		local baseCmd = nil
		local prevOff = BA.CMD_OFFSET_DEG[prevCmd]
		if prevOff ~= nil then
			local deltaFromPrev = math.abs(((diff - prevOff + 540.0) % 360.0) - 180.0)
			if deltaFromPrev <= 29.5 then
				baseCmd = OFFSET_TO_BASE_CMD[prevOff]
			end
		end
		if not baseCmd then
			if absDiff <= 22.5 then
				baseCmd = "forward"
			elseif diff > 22.5 and diff <= 67.5 then
				baseCmd = "forward right"
			elseif diff > 67.5 and diff <= 112.5 then
				baseCmd = "right"
			elseif diff > 112.5 and diff <= 157.5 then
				baseCmd = "back right"
			elseif absDiff > 157.5 then
				baseCmd = "back"
			elseif diff < -112.5 and diff >= -157.5 then
				baseCmd = "back left"
			elseif diff < -67.5 and diff >= -112.5 then
				baseCmd = "left"
			else
				baseCmd = "forward left"
			end
		end
		return isSlow and ("slow " .. baseCmd) or baseCmd, isSlow and "slow" or "move"
	end

	if absDiff >= 150.0 then
		return "turn around", "turn"
	end
	if absDiff >= 68.0 then
		return (diff >= 0) and "turn right" or "turn left", "turn"
	end

	local wasStraight  = (prevCmd == "forward" or prevCmd == "slow forward")
	local wasDiagRight = (prevCmd == "forward right" or prevCmd == "slow forward right")
	local wasDiagLeft  = (prevCmd == "forward left" or prevCmd == "slow forward left")

	local steerKind = "straight" -- "straight" | "diag_right" | "diag_left"
	if wasStraight then
		if absDiff >= 29.5 then
			steerKind = (diff >= 0) and "diag_right" or "diag_left"
		else
			steerKind = "straight"
		end
	elseif wasDiagRight then
		if diff >= 14.5 then
			steerKind = "diag_right"
		elseif diff <= -22.0 then
			steerKind = "diag_left"
		else
			steerKind = "straight"
		end
	elseif wasDiagLeft then
		if diff <= -14.5 then
			steerKind = "diag_left"
		elseif diff >= 22.0 then
			steerKind = "diag_right"
		else
			steerKind = "straight"
		end
	else
		if absDiff >= 22.0 then
			steerKind = (diff >= 0) and "diag_right" or "diag_left"
		else
			steerKind = "straight"
		end
	end

	if steerKind == "diag_right" then
		return isSlow and "slow forward right" or "forward right", isSlow and "slow" or "move"
	elseif steerKind == "diag_left" then
		return isSlow and "slow forward left" or "forward left", isSlow and "slow" or "move"
	end
	return isSlow and "slow forward" or "forward", isSlow and "slow" or "move"
end

function BA.ApplyTurnToHeading(headingIdx, cmd)
	if headingIdx == nil then return nil end
	local h = tonumber(headingIdx) or 0
	if cmd == "turn right" then
		return (h + 1) % 4
	elseif cmd == "turn left" then
		return (h + 3) % 4
	elseif cmd == "turn around" or cmd == "come about" then
		return (h + 2) % 4
	end
	return h
end

function BA.ChooseAvoidDirection(diffDeg, avoidAttempt, prevDir)
	if avoidAttempt == 1 or not prevDir then
		return ((diffDeg or 0) >= 0) and "right" or "left"
	end
	return (prevDir == "right") and "left" or "right"
end

----------------------------------------------------------------
-- 2. Speech Dispatch (Exact Same SendChat Signature as ChatWindow.OnKeyEnter)
----------------------------------------------------------------
function BA.SendBoatSpeech(cmdStr)
	cmdStr = string.gsub(tostring(cmdStr or ""), "^%s*(.-)%s*$", "%1")
	if cmdStr == "" then return false end
	local t = Now()
	BA.LastCmdSentAt = t
	BA.LastCmdStr    = cmdStr
	if cmdStr == "stop" then
		BA.LastOwnStopAt = t
	end
	-- BUG-542: Never prepend a leading space to SendChat's 2nd argument (breaks speech.mul tillerman matching!)
	if SendChat then
		local sayId  = (SystemData and SystemData.ChatLogFilters and SystemData.ChatLogFilters.SAY) or 1
		local chInfo = ChatSettings and ChatSettings.Channels and ChatSettings.Channels[sayId]
		local slash  = (chInfo and chInfo.serverCmd) or L"/say"
		pcall(SendChat, slash, W(cmdStr))
		return true
	end
	if GameData and GameData.ChatData then
		GameData.ChatData.text = W(cmdStr)
		if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.SEND_CHAT_TEXT then
			pcall(BroadcastEvent, SystemData.Events.SEND_CHAT_TEXT)
			return true
		end
	end
	return false
end

local function CaptureChatCursor()
	if TextLogGetNumEntries then
		local ok, cnt = pcall(TextLogGetNumEntries, "Chat")
		if ok and type(cnt) == "number" and cnt >= 0 then
			BA.LastChatIdx = cnt
			return
		end
	end
	BA.LastChatIdx = 0
end

local function CheckManualStopInChat(nowT)
	if not (TextLogGetNumEntries and TextLogGetEntry) then return false end
	local okN, cnt = pcall(TextLogGetNumEntries, "Chat")
	if not okN or type(cnt) ~= "number" or cnt <= BA.LastChatIdx then
		if okN and type(cnt) == "number" and cnt < BA.LastChatIdx then
			BA.LastChatIdx = cnt
		end
		return false
	end
	local startIdx = math.max(BA.LastChatIdx, cnt - 12)
	local foundManualStop = false
	local ownGrace = ((nowT - (BA.LastOwnStopAt or -99)) < 1.2)
	for i = startIdx, cnt - 1 do
		local okE, _, _, txtW = pcall(TextLogGetEntry, "Chat", i)
		if okE and txtW and txtW ~= L"" then
			local low = string.lower(string.gsub(S(txtW), "^%s*(.-)%s*$", "%1"))
			-- Strip speaker prefix "Name: " if present
			local body = string.match(low, "^[^:]+:%s*(.+)$") or low
			if (body == "stop" or body == "furl sail") and not ownGrace then
				foundManualStop = true
			end
		end
	end
	BA.LastChatIdx = cnt
	return foundManualStop
end

----------------------------------------------------------------
-- 3. Compact Mini HUD (Lazy Built, All 7 Themes, Drag-Savable)
----------------------------------------------------------------
function BA.SaveHudPos()
	if not DoesWindowNameExist(BA.WIN_NAME) then return end
	if not (Artemis and Artemis.DataStore) then return end
	local sx, sy = WindowGetScreenPosition(BA.WIN_NAME)
	local sc = (InterfaceCore and tonumber(InterfaceCore.scale)) or 1.0
	if sc <= 0 then sc = 1.0 end
	if sx and sy then
		Artemis.DataStore.SaveNumber("BoatAutopilot_PosX", math.floor(sx / sc + 0.5))
		Artemis.DataStore.SaveNumber("BoatAutopilot_PosY", math.floor(sy / sc + 0.5))
	end
end

function BA.EnsureHudCreated()
	if BA.HudBuilt and DoesWindowNameExist(BA.WIN_NAME) then
		return true
	end
	if not (Artemis and Artemis.UI and Artemis.UI.CreateWindow) then
		return false
	end
	local UI = Artemis.UI
	local win = BA.WIN_NAME

	local px = (Artemis.DataStore and tonumber(Artemis.DataStore.LoadNumber("BoatAutopilot_PosX", -1))) or -1
	local py = (Artemis.DataStore and tonumber(Artemis.DataStore.LoadNumber("BoatAutopilot_PosY", -1))) or -1
	if px < 0 or py < 0 then
		px, py = 360, 110
	end

	UI.CreateWindow(win, {
		x            = px,
		y            = py,
		width        = 340,
		height       = 58,
		layer        = "secondary",
		movable      = true,
		popable      = false,
		closeBtn     = false,
		headerHeight = 0,
		noTitle      = true,
	})
	if not DoesWindowNameExist(win) then return false end

	local c = {}
	BA.HudCtrls = c
	c.lblTarget = UI.CreateLabel(win, win .. "TargetLbl", {
		x         = 10,
		y         = 6,
		width     = 320,
		height    = 18,
		text      = "自動航行中...",
		fontScale = 0.82,
		wordWrap  = false,
		color     = { r = 250, g = 216, b = 112 },
	})
	c.lblStatus = UI.CreateLabel(win, win .. "StatusLbl", {
		x         = 10,
		y         = 31,
		width     = 250,
		height    = 18,
		text      = "船首: 測定中",
		fontScale = 0.78,
		wordWrap  = false,
		color     = { r = 200, g = 224, b = 248 },
	})
	c.btnStop = UI.CreateButton(win, win .. "StopBtn", {
		x         = 264,
		y         = 28,
		width     = 68,
		height    = 22,
		labelY    = 3,
		noStripe  = true,
		style     = "danger",
		fontScale = 0.78,
		text      = "■ 停止",
		tooltip   = "船へ stop を送信して自動航行を即座に停止します。",
		onClick   = function()
			BA.Stop(true, "手動で自動航行を停止しました。")
		end,
	})

	BA.HudBuilt = true
	if UI.ApplyThemeToAll then
		pcall(UI.ApplyThemeToAll)
	end
	return true
end

function BA.UpdateHud(dist, isWrapped)
	if not BA.Active then
		if DoesWindowNameExist(BA.WIN_NAME) and WindowGetShowing(BA.WIN_NAME) then
			BA.SaveHudPos()
			WindowSetShowing(BA.WIN_NAME, false)
		end
		return
	end
	if not BA.EnsureHudCreated() then return end
	if not WindowGetShowing(BA.WIN_NAME) then
		WindowSetShowing(BA.WIN_NAME, true)
	end

	local nav = MapWindow and MapWindow.NavTarget
	local navName = (nav and tostring(nav.name or "目的地"):gsub("^★%s*", "")) or "目的地"
	if #navName > 22 then
		navName = string.sub(navName, 1, 22) .. ".."
	end
	local dInt = math.floor((tonumber(dist) or 0) + 0.5)
	local hLbl = (BA.Heading ~= nil and HEADING_LABELS_JP[BA.Heading]) or "測定中"
	local mLbl = MODE_LABELS_JP[BA.Mode] or "航行中"
	if BA.Mode == "CRUISING" then
		if dInt <= BA.SLOW_DIST then
			mLbl = "減速接近"
		elseif Now() < (BA.NoTurnUntil or 0) then
			mLbl = "無旋回航行"
		end
	end

	local line1
	local totalLegs = (BA.RouteWaypoints and #BA.RouteWaypoints > 2) and (#BA.RouteWaypoints - 1) or 0
	if totalLegs > 1 then
		local curLeg = math.min(totalLegs, math.max(1, (BA.RouteIndex or 2) - 1))
		if isWrapped then
			line1 = string.format("★%s  %d マス [迂回 %d/%d・端越え]", navName, dInt, curLeg, totalLegs)
		else
			line1 = string.format("★%s  %d マス [迂回 %d/%d]", navName, dInt, curLeg, totalLegs)
		end
	else
		line1 = isWrapped
			and string.format("★%s  %d マス [端越え]", navName, dInt)
			or  string.format("★%s  %d マス", navName, dInt)
	end
	local line2 = (BA.LastCmdStr and BA.LastCmdStr ~= "")
		and string.format("船首: %s ｜ %s (%s)", hLbl, mLbl, BA.LastCmdStr)
		or  string.format("船首: %s ｜ %s", hLbl, mLbl)
	local key = line1 .. "|" .. line2
	if key == BA._LastHudKey then return end
	BA._LastHudKey = key

	local UI = Artemis and Artemis.UI
	local c  = BA.HudCtrls
	if UI and c then
		if c.lblTarget then UI.SetText(c.lblTarget, line1) end
		if c.lblStatus then UI.SetText(c.lblStatus, line2) end
	end
end

----------------------------------------------------------------
-- 4. Autopilot Lifecycle & Tick State Machine
----------------------------------------------------------------
function BA.IsActive()
	return BA.Active == true
end

local function ResetMoveTrack()
	BA.MoveTrackStartX    = nil
	BA.MoveTrackStartY    = nil
	BA.MoveTrackStartDist = nil
	BA.MoveTrackCmd       = ""
end

local function ClearPendingTurn()
	BA.PendingTurnPrevHeading     = nil
	BA.PendingTurnExpectedHeading = nil
	BA.PendingTurnCmd             = nil
end

local function IssueSteeringCmd(cmd, kind, px, py, dist, nowT)
	if kind == "turn" then
		local prevH = BA.Heading
		local nextH = BA.ApplyTurnToHeading(prevH, cmd)
		BA.PendingTurnPrevHeading     = prevH
		BA.PendingTurnExpectedHeading = nextH
		BA.PendingTurnCmd             = cmd
		BA.Heading       = nextH
		BA.TurnWaitUntil = nowT + BA.TURN_COOLDOWN
		ResetMoveTrack()
	elseif BA.CMD_OFFSET_DEG[cmd] ~= nil then
		BA.MoveTrackStartX    = px
		BA.MoveTrackStartY    = py
		BA.MoveTrackStartDist = dist
		BA.MoveTrackCmd       = cmd
	else
		ResetMoveTrack()
	end
	BA.SendBoatSpeech(cmd)
end

local function RefreshMapRouteOverlay()
	if MapCommon then
		MapCommon.WaypointsDirty = true
	end
	if MapWindow and MapWindow.UpdateSeaRouteOverlay and DoesWindowNameExist("MapWindow") and WindowGetShowing("MapWindow") then
		local f = (UOGetRadarFacet and UOGetRadarFacet()) or BA.TargetFacet or 0
		pcall(MapWindow.UpdateSeaRouteOverlay, f)
		if DoesWindowNameExist("ArtemisSubMapWindow") and WindowGetShowing("ArtemisSubMapWindow") and MapWindow.UpdateSubMapSeaRouteOverlay then
			pcall(MapWindow.UpdateSubMapSeaRouteOverlay, f, (MapWindow.SubMapMode == "Atlas"))
		end
	end
end

function BA.BuildRoute(px, py, gx, gy, pf)
	local igx = math.floor((tonumber(gx) or 0) + 0.5)
	local igy = math.floor((tonumber(gy) or 0) + 0.5)
	local srp = Artemis and Artemis.SeaRoutePlanner
	if srp and srp.PlanRoute then
		local route, reason = srp.PlanRoute(px, py, igx, igy, pf)
		if route and route.waypoints and #route.waypoints >= 2 then
			BA.RouteWaypoints  = route.waypoints
			BA.RouteIndex      = math.min(2, #route.waypoints)
			BA.RouteUsedDetour = (route.usedDetour == true)
			BA.RouteHasWrap    = (route.hasWrap == true)
			BA.RouteGoalX      = igx
			BA.RouteGoalY      = igy
			return true, route, reason
		end
		if reason == "goal_inland" or reason == "no_sea_path" then
			return false, nil, reason
		end
	end
	-- Fallback for non-sea facets (e.g. Ilshenar/Malas/Ter Mur) or isolated unit tests
	local _, _, _, w = BA.ComputeToroidalVector(px, py, igx, igy, pf)
	BA.RouteWaypoints  = { { x = px, y = py, isStart = true }, { x = igx, y = igy, isGoal = true } }
	BA.RouteIndex      = 2
	BA.RouteUsedDetour = false
	BA.RouteHasWrap    = (w == true)
	BA.RouteGoalX      = igx
	BA.RouteGoalY      = igy
	return true, nil, "fallback_direct"
end

function BA.ComputeRemainingRouteDist(px, py, pf)
	local wps = BA.RouteWaypoints
	if not wps or #wps < 2 then
		return 0, false
	end
	local idx = math.min(#wps, math.max(1, tonumber(BA.RouteIndex) or 2))
	local _, _, rem, anyWrap = BA.ComputeToroidalVector(px, py, wps[idx].x, wps[idx].y, pf)
	for i = idx, #wps - 1 do
		local _, _, legD, legW = BA.ComputeToroidalVector(wps[i].x, wps[i].y, wps[i + 1].x, wps[i + 1].y, pf)
		rem = rem + legD
		if legW then anyWrap = true end
	end
	return rem, anyWrap
end

function BA.Stop(sendStopCmd, reasonMsg)
	local wasActive = BA.Active
	BA.Active         = false
	BA.Mode           = "IDLE"
	BA.Heading        = nil
	BA.TargetFacet    = nil
	BA.LastCmdStr     = ""
	BA.AvoidCount     = 0
	BA.AvoidDir       = nil
	BA.PostAvoidUntil = 0
	BA.TurnFailStreak = 0
	BA.NoTurnUntil    = 0
	BA.RouteWaypoints = nil
	BA.RouteIndex     = 2
	BA.RouteUsedDetour = false
	BA.RouteHasWrap   = false
	BA.RouteGoalX     = nil
	BA.RouteGoalY     = nil
	ResetMoveTrack()
	ClearPendingTurn()
	BA._LastHudKey    = ""

	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister then
		pcall(Artemis.Scheduler.Unregister, "BoatAutopilot")
	end
	if sendStopCmd and wasActive then
		BA.SendBoatSpeech("stop")
	end
	BA.UpdateHud(0, false)
	RefreshMapRouteOverlay()
	if reasonMsg and reasonMsg ~= "" then
		Notify(reasonMsg, true)
	end
end

function BA.Start()
	if BA.Active then
		BA.Stop(true, "自動航行を停止しました。")
		return false
	end

	if IsPlayerDead() then
		Notify("死亡中は自動航行を開始できません。", true)
		return false
	end

	local nav = MapWindow and MapWindow.NavTarget
	local px, py, pf = GetPlayerPos()
	if not nav or nav.x == nil or nav.y == nil or nav.facet == nil then
		Notify("同じファセットの目的地ピンを設定してから実行してください。", true)
		return false
	end
	if px == nil or py == nil or pf == nil then
		Notify("現在座標を取得できないため自動航行を開始できません。", true)
		return false
	end
	if math.floor(tonumber(nav.facet) or -1) ~= pf then
		Notify("同じファセットの目的地ピンを設定してから実行してください。", true)
		return false
	end

	local _, _, directDist = BA.ComputeToroidalVector(px, py, nav.x, nav.y, pf)
	if directDist <= BA.ARRIVE_DIST then
		Notify("すでに目的地ピン付近に到着しています。", true)
		return false
	end

	-- Plan land-avoiding toroidal sea route via SeaRoutePlanner
	local okRoute, _, routeReason = BA.BuildRoute(px, py, nav.x, nav.y, pf)
	if not okRoute then
		if routeReason == "goal_inland" then
			Notify("目的地が内陸のため海路を生成できません。沿岸または海上にピンを置いてください。", true)
		else
			Notify("目的地への航行可能な海路が見つかりませんでした。", true)
		end
		return false
	end

	local initDist, initWrap = BA.ComputeRemainingRouteDist(px, py, pf)

	local nowT = Now()
	BA.Active         = true
	BA.Mode           = "CALIB_FWD"
	BA.Heading        = nil
	BA.TargetFacet    = pf
	BA.LastX          = px
	BA.LastY          = py
	BA.LastMoveAt     = nowT
	BA.ModeEnteredAt  = nowT
	BA.LastCmdSentAt  = -99
	BA.LastCmdStr     = ""
	BA.TurnWaitUntil  = 0
	BA.AvoidCount     = 0
	BA.AvoidDir       = nil
	BA.PostAvoidUntil = 0
	BA.TurnFailStreak = 0
	BA.NoTurnUntil    = 0
	ResetMoveTrack()
	ClearPendingTurn()
	BA._LastHudKey    = ""
	CaptureChatCursor()

	if BA.RouteUsedDetour and BA.RouteWaypoints and #BA.RouteWaypoints > 2 then
		Notify(string.format("船の自動航行を開始します（陸地回避 %d 中継点・方位測定中...）", #BA.RouteWaypoints - 2), true)
	else
		Notify("船の自動航行を開始します（船首方位を測定中...）", true)
	end
	BA.SendBoatSpeech("forward one")
	BA.UpdateHud(initDist, initWrap)
	RefreshMapRouteOverlay()

	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Register then
		Artemis.Scheduler.Register("BoatAutopilot", "fast", BA.Tick)
	end
	return true
end

function BA.Toggle()
	if BA.Active then
		BA.Stop(true, "自動航行を停止しました。")
		return false
	end
	return BA.Start()
end

function BA.Tick()
	if not BA.Active then
		if Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister then
			pcall(Artemis.Scheduler.Unregister, "BoatAutopilot")
		end
		return
	end

	local nowT = Now()

	-- Safety guard 1: Player died
	if IsPlayerDead() then
		BA.Stop(false, "死亡を検知したため自動航行を停止しました。")
		return
	end

	-- Safety guard 2: NavTarget cleared
	local nav = MapWindow and MapWindow.NavTarget
	if not nav or nav.x == nil or nav.y == nil then
		BA.Stop(true, "目的地ピンが解除されたため自動航行を停止しました。")
		return
	end

	-- Safety guard 3: Manual stop/furl sail spoken by user
	if CheckManualStopInChat(nowT) then
		BA.Stop(false, "手動停止コマンドを検知したため自動航行を終了しました。")
		return
	end

	-- Safety guard 4: Facet changed
	local px, py, pf = GetPlayerPos()
	if px == nil or py == nil or pf == nil then return end
	if pf ~= BA.TargetFacet or math.floor(tonumber(nav.facet) or -1) ~= pf then
		BA.Stop(false, "ファセットが切り替わったため自動航行を停止しました。")
		return
	end

	-- Safety guard 5: Teleport / recall jump check (using toroidal delta so world wrap is +1, NOT 5119!)
	local stepDx, stepDy, stepDist = 0, 0, 0
	if BA.LastX ~= nil and BA.LastY ~= nil then
		stepDx, stepDy, stepDist = BA.ComputeToroidalVector(BA.LastX, BA.LastY, px, py, pf)
		if stepDist > BA.TELEPORT_JUMP then
			BA.Stop(false, "瞬間移動を検知したため自動航行を停止しました。")
			return
		end
	end

	local moved = (stepDx ~= 0 or stepDy ~= 0)
	if moved then
		BA.LastX      = px
		BA.LastY      = py
		BA.LastMoveAt = nowT
	end

	-- Re-plan route automatically if destination pin changed mid-voyage or route missing
	local navIx = math.floor((tonumber(nav.x) or 0) + 0.5)
	local navIy = math.floor((tonumber(nav.y) or 0) + 0.5)
	if (not BA.RouteWaypoints) or #BA.RouteWaypoints < 2 or BA.RouteGoalX ~= navIx or BA.RouteGoalY ~= navIy then
		local okR = BA.BuildRoute(px, py, navIx, navIy, pf)
		if not okR then
			BA.Stop(true, "目的地が内陸に変更されたため自動航行を停止しました。")
			return
		end
		ResetMoveTrack()
		RefreshMapRouteOverlay()
	end

	-- Advance through reached intermediate ocean waypoints at full speed (no slow-down at turning corners)
	while BA.RouteIndex < #BA.RouteWaypoints do
		local wp = BA.RouteWaypoints[BA.RouteIndex]
		local _, _, wpDist = BA.ComputeToroidalVector(px, py, wp.x, wp.y, pf)
		if wpDist <= BA.WAYPOINT_ARRIVE_DIST then
			BA.RouteIndex    = BA.RouteIndex + 1
			BA.LastCmdSentAt = -99
			ResetMoveTrack()
			RefreshMapRouteOverlay()
		else
			break
		end
	end

	local curWp      = BA.RouteWaypoints[math.min(#BA.RouteWaypoints, math.max(1, BA.RouteIndex or 2))]
	local isFinalLeg = (BA.RouteIndex >= #BA.RouteWaypoints)
	local dx, dy, dist = BA.ComputeToroidalVector(px, py, curWp.x, curWp.y, pf)
	local hudDist, isWrapped = BA.ComputeRemainingRouteDist(px, py, pf)
	local steerDist = isFinalLeg and dist or math.max(dist, BA.SLOW_DIST + 10)

	-- Final arrival check (only on final leg, or direct close proximity to NavTarget)
	local _, _, finalPinDist = BA.ComputeToroidalVector(px, py, navIx, navIy, pf)
	if (isFinalLeg and dist <= BA.ARRIVE_DIST) or finalPinDist <= BA.ARRIVE_DIST then
		BA.Stop(true, "目的地に到着しました。")
		return
	end

	-- Mode A: Calibration forward one
	if BA.Mode == "CALIB_FWD" then
		if moved then
			local h = BA.HeadingFromDelta(stepDx, stepDy)
			if h ~= nil then
				BA.Heading        = h
				BA.Mode           = "CRUISING"
				BA.ModeEnteredAt  = nowT
				BA.LastCmdStr     = ""
				BA.LastCmdSentAt  = -99
				ResetMoveTrack()
				BA.UpdateHud(hudDist, isWrapped)
				return
			end
		elseif (nowT - BA.ModeEnteredAt) >= BA.CALIB_TIMEOUT then
			-- BUG-543: Insert CALIB_SETTLE (stop + 0.6s) before back one so late forward one step cannot invert heading 180 deg
			BA.Mode          = "CALIB_SETTLE"
			BA.ModeEnteredAt = nowT
			BA.SendBoatSpeech("stop")
		end
		BA.UpdateHud(hudDist, isWrapped)
		return
	end

	-- Mode A2: Calibration settle (absorb any late forward one movement & re-anchor LastX/LastY)
	if BA.Mode == "CALIB_SETTLE" then
		if (nowT - BA.ModeEnteredAt) >= BA.CALIB_SETTLE_SEC then
			BA.LastX         = px
			BA.LastY         = py
			BA.Mode          = "CALIB_BACK"
			BA.ModeEnteredAt = nowT
			BA.SendBoatSpeech("back one")
		end
		BA.UpdateHud(hudDist, isWrapped)
		return
	end

	-- Mode B: Calibration fallback back one
	if BA.Mode == "CALIB_BACK" then
		if moved then
			local revH = BA.HeadingFromDelta(-stepDx, -stepDy)
			if revH ~= nil then
				BA.Heading        = revH
				BA.Mode           = "CRUISING"
				BA.ModeEnteredAt  = nowT
				BA.LastCmdStr     = ""
				BA.LastCmdSentAt  = -99
				ResetMoveTrack()
				BA.UpdateHud(hudDist, isWrapped)
				return
			end
		elseif (nowT - BA.ModeEnteredAt) >= BA.CALIB_TIMEOUT then
			BA.Stop(false, "船が動きませんでした。船の上（舵付近）で実行してください。")
			return
		end
		BA.UpdateHud(hudDist, isWrapped)
		return
	end

	local noTurnMode = (nowT < (BA.NoTurnUntil or 0))

	-- Mode C: Phase 1 Server-line lag retry
	if BA.Mode == "SERVER_RETRY" then
		if moved then
			BA.Mode          = "CRUISING"
			BA.ModeEnteredAt = nowT
			BA.UpdateHud(hudDist, isWrapped)
			return
		end
		if (nowT - BA.ModeEnteredAt) >= BA.RETRY_GRACE then
			-- Still stuck -> Enter Phase 2: Lightweight lateral slide avoidance (max 2 tries)
			if BA.AvoidCount >= BA.MAX_AVOID_TRIES then
				BA.Stop(true, "障害物を回避できませんでした。手動で迂回してください。")
				return
			end
			BA.AvoidCount    = BA.AvoidCount + 1
			local diffDeg    = BA.ComputeHeadingDiffDeg(dx, dy, BA.Heading)
			BA.AvoidDir      = BA.ChooseAvoidDirection(diffDeg, BA.AvoidCount, BA.AvoidDir)
			BA.Mode          = "AVOID_SLIDE"
			BA.ModeEnteredAt = nowT
			BA.SlideStartX   = px
			BA.SlideStartY   = py
			ResetMoveTrack()
			BA.SendBoatSpeech(BA.AvoidDir)
		end
		BA.UpdateHud(hudDist, isWrapped)
		return
	end

	-- Mode D: Phase 2 Lightweight lateral slide avoidance
	if BA.Mode == "AVOID_SLIDE" then
		local _, _, slideDist = BA.ComputeToroidalVector(BA.SlideStartX, BA.SlideStartY, px, py, pf)
		if slideDist >= BA.SLIDE_TILES or (nowT - BA.ModeEnteredAt) >= BA.SLIDE_DURATION then
			BA.Mode           = "CRUISING"
			BA.ModeEnteredAt  = nowT
			BA.LastCmdStr     = ""
			BA.LastMoveAt     = nowT
			BA.PostAvoidUntil = nowT + BA.POST_AVOID_WATCH
			ResetMoveTrack()
			-- Re-plan route from post-slide position so any displaced path stays land-clear
			BA.BuildRoute(px, py, navIx, navIy, pf)
			RefreshMapRouteOverlay()
			curWp      = BA.RouteWaypoints[math.min(#BA.RouteWaypoints, math.max(1, BA.RouteIndex or 2))]
			isFinalLeg = (BA.RouteIndex >= #BA.RouteWaypoints)
			dx, dy, dist = BA.ComputeToroidalVector(px, py, curWp.x, curWp.y, pf)
			steerDist  = isFinalLeg and dist or math.max(dist, BA.SLOW_DIST + 10)
			-- Immediately issue forward/steering command to test clearance
			local diffDeg = BA.ComputeHeadingDiffDeg(dx, dy, BA.Heading)
			local cmd, kind = BA.SelectSteeringCommand(diffDeg, steerDist, "", noTurnMode)
			IssueSteeringCmd(cmd, kind, px, py, dist, nowT)
		end
		BA.UpdateHud(hudDist, isWrapped)
		return
	end

	-- Mode E: Normal Cruising
	-- BUG-543: Continuous real-movement bow heading inverse check across ALL 8 directional commands + distance-increase guard
	if moved and BA.CMD_OFFSET_DEG[BA.LastCmdStr] ~= nil then
		if BA.MoveTrackStartX == nil or BA.MoveTrackStartY == nil or BA.MoveTrackCmd ~= BA.LastCmdStr then
			BA.MoveTrackStartX    = px
			BA.MoveTrackStartY    = py
			BA.MoveTrackStartDist = dist
			BA.MoveTrackCmd       = BA.LastCmdStr
		else
			local mDx, mDy, mDist = BA.ComputeToroidalVector(BA.MoveTrackStartX, BA.MoveTrackStartY, px, py, pf)
			if mDist >= 3 then
				local obsH = BA.InferHeadingFromMove(BA.LastCmdStr, mDx, mDy)
				local needResync = false

				-- Verify pending turn command outcome
				if BA.PendingTurnPrevHeading ~= nil and obsH ~= nil then
					if obsH == BA.PendingTurnPrevHeading and obsH ~= BA.PendingTurnExpectedHeading then
						BA.TurnFailStreak = (BA.TurnFailStreak or 0) + 1
						if BA.TurnFailStreak >= 2 then
							BA.NoTurnUntil    = nowT + BA.NO_TURN_DURATION
							BA.TurnFailStreak = 0
							noTurnMode        = true
							Notify("旋回が反応しないため、一時的に 8 方向直接移動へ切り替えます。", true)
						end
					elseif obsH == BA.PendingTurnExpectedHeading then
						BA.TurnFailStreak = 0
					end
					ClearPendingTurn()
				end

				-- Heading mismatch detected -> immediately correct & re-steer
				if obsH ~= nil and obsH ~= BA.Heading then
					BA.Heading = obsH
					needResync = true
				end

				-- Distance-increase safety check (>= 4 tiles traveled & leg distance grew by >= 2 tiles)
				if mDist >= 4 and BA.MoveTrackStartDist ~= nil and (dist - BA.MoveTrackStartDist) >= 2.0 then
					if obsH ~= nil then
						BA.Heading = obsH
					end
					needResync = true
				end

				if needResync then
					BA.LastCmdStr    = ""
					BA.LastCmdSentAt = -99
					BA.TurnWaitUntil = 0
					ResetMoveTrack()
				elseif mDist >= 4 then
					-- Clean progress >= 4 tiles -> reset avoidance counter & start next 4-tile segment
					if BA.AvoidCount > 0 and (BA.MoveTrackStartDist == nil or dist < BA.MoveTrackStartDist) then
						BA.AvoidCount = 0
						BA.AvoidDir   = nil
					end
					BA.MoveTrackStartX    = px
					BA.MoveTrackStartY    = py
					BA.MoveTrackStartDist = dist
				end
			end
		end
	end

	-- Stuck detection -> Phase 1 (Server-line resend) or direct Phase 2 if right after slide
	local idleSec = nowT - (BA.LastMoveAt or nowT)
	local stuckLimit = (nowT <= (BA.PostAvoidUntil or 0)) and BA.POST_AVOID_WATCH or BA.STUCK_THRESHOLD
	if idleSec >= stuckLimit and nowT >= (BA.TurnWaitUntil or 0) then
		if nowT <= (BA.PostAvoidUntil or 0) then
			-- Failed immediately after a slide attempt -> go to next slide attempt or safe stop
			if BA.AvoidCount >= BA.MAX_AVOID_TRIES then
				BA.Stop(true, "障害物を回避できませんでした。手動で迂回してください。")
				return
			end
			BA.AvoidCount    = BA.AvoidCount + 1
			local diffDeg    = BA.ComputeHeadingDiffDeg(dx, dy, BA.Heading)
			BA.AvoidDir      = BA.ChooseAvoidDirection(diffDeg, BA.AvoidCount, BA.AvoidDir)
			BA.Mode          = "AVOID_SLIDE"
			BA.ModeEnteredAt = nowT
			BA.SlideStartX   = px
			BA.SlideStartY   = py
			ResetMoveTrack()
			BA.SendBoatSpeech(BA.AvoidDir)
			BA.UpdateHud(hudDist, isWrapped)
			return
		end
		-- Phase 1: Server-line recovery resend
		BA.Mode          = "SERVER_RETRY"
		BA.ModeEnteredAt = nowT
		local diffDeg    = BA.ComputeHeadingDiffDeg(dx, dy, BA.Heading)
		local cmd, kind  = BA.SelectSteeringCommand(diffDeg, steerDist, "", noTurnMode)
		IssueSteeringCmd(cmd, kind, px, py, dist, nowT)
		BA.UpdateHud(hudDist, isWrapped)
		return
	end

	-- Steering decision (only send when state changes and min interval elapsed)
	if nowT < (BA.TurnWaitUntil or 0) then
		BA.UpdateHud(hudDist, isWrapped)
		return
	end
	if (nowT - (BA.LastCmdSentAt or -99)) < BA.MIN_CMD_INTERVAL then
		BA.UpdateHud(hudDist, isWrapped)
		return
	end

	local diffDeg = BA.ComputeHeadingDiffDeg(dx, dy, BA.Heading)
	local cmd, kind = BA.SelectSteeringCommand(diffDeg, steerDist, BA.LastCmdStr, noTurnMode)
	if cmd == "stop" then
		BA.Stop(true, "目的地に到着しました。")
		return
	end
	if cmd ~= BA.LastCmdStr then
		IssueSteeringCmd(cmd, kind, px, py, dist, nowT)
	end

	BA.UpdateHud(hudDist, isWrapped)
end

function BA.Initialize()
	-- Lazy: no windows created and no Scheduler tick registered until user starts autopilot
	BA.Active = false
	BA.Mode   = "IDLE"
end

function BA.Shutdown()
	if BA.Active then
		BA.Stop(false, nil)
	elseif DoesWindowNameExist(BA.WIN_NAME) then
		BA.SaveHudPos()
	end
end

----------------------------------------------------------------
-- 5. Unit Regression Self-Test Suite (/script Artemis.BoatAutopilot.RunSelfTestSuite())
----------------------------------------------------------------
function BA.RunSelfTestSuite()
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

	-- 1. Toroidal Britannia wrap (5120x4096): 5118 -> 2 is +4 (NOT -5116), 2 -> 5118 is -4, North/South wrap
	local dx1, dy1, dist1, w1 = BA.ComputeToroidalVector(5118, 2000, 2, 2000, 1)
	Check(dx1 == 4 and dy1 == 0 and math.floor(dist1 + 0.5) == 4 and w1 == true, "BUG541_BritanniaEastWrap_Plus4")
	local dx2, dy2, dist2, w2 = BA.ComputeToroidalVector(2, 2000, 5118, 2000, 1)
	Check(dx2 == -4 and dy2 == 0 and math.floor(dist2 + 0.5) == 4 and w2 == true, "BUG541_BritanniaWestWrap_Minus4")
	local dx3, dy3, dist3, w3 = BA.ComputeToroidalVector(1000, 10, 1000, 4090, 0)
	Check(dx3 == 0 and dy3 == -16 and math.floor(dist3 + 0.5) == 16 and w3 == true, "BUG541_BritanniaNorthWrap_Minus16")
	-- Lost Lands (x >= 5120) must NOT wrap
	local dxLL, _, _, wLL = BA.ComputeToroidalVector(5200, 3000, 6100, 3000, 1)
	Check(dxLL == 900 and wLL == false, "BUG541_LostLands_NoWrap")
	-- Tokuno (1448x1448) wrap
	local dxT, dyT, distT, wT = BA.ComputeToroidalVector(1445, 5, 3, 1443, 4)
	Check(dxT == 6 and dyT == -10 and wT == true and distT < 15, "BUG541_TokunoWrap_Shortest")

	-- 2. Heading inference from calibration delta
	Check(BA.HeadingFromDelta(0, -1) == 0, "BUG541_Heading_North")
	Check(BA.HeadingFromDelta(1, 0)  == 1, "BUG541_Heading_East")
	Check(BA.HeadingFromDelta(0, 1)  == 2, "BUG541_Heading_South")
	Check(BA.HeadingFromDelta(-1, 0) == 3, "BUG541_Heading_West")

	-- 3. Steering command mapping & hysteresis deadband
	local cStraight = BA.SelectSteeringCommand(10, 50, "")
	local cDiagR    = BA.SelectSteeringCommand(40, 50, "")
	local cDiagL    = BA.SelectSteeringCommand(-40, 50, "")
	local cTurnR    = BA.SelectSteeringCommand(90, 50, "")
	local cTurnL    = BA.SelectSteeringCommand(-90, 50, "")
	local cAbout    = BA.SelectSteeringCommand(175, 50, "")
	local cSlow     = BA.SelectSteeringCommand(5, 10, "")
	local cArrive   = BA.SelectSteeringCommand(5, 4, "")
	local cHystStay = BA.SelectSteeringCommand(25, 50, "forward")       -- inside deadband (<29.5) -> stays forward
	local cHystDiag = BA.SelectSteeringCommand(18, 50, "forward right") -- inside deadband (>=14.5) -> stays forward right
	Check(cStraight == "forward" and cDiagR == "forward right" and cDiagL == "forward left", "BUG541_Steering_ForwardAndDiag")
	Check(cTurnR == "turn right" and cTurnL == "turn left" and cAbout == "turn around", "BUG541_Steering_TurnsAndAbout")
	Check(cSlow == "slow forward" and cArrive == "stop", "BUG541_Steering_SlowAndArrive")
	Check(cHystStay == "forward" and cHystDiag == "forward right", "BUG541_Steering_HysteresisDeadband")

	-- 4. Lateral avoidance direction alternation & max 2 attempts -> safe stop
	local d1 = BA.ChooseAvoidDirection(25, 1, nil)
	local d2 = BA.ChooseAvoidDirection(25, 2, d1)
	Check(d1 == "right" and d2 == "left", "BUG541_AvoidSlide_AlternatesSide")

	-- 4b. BUG-542: SendBoatSpeech passes exact trimmed command to SendChat with ZERO leading space
	do
		local origSendChat = SendChat
		local capSlash, capText = nil, nil
		SendChat = function(sl, txtW)
			capSlash = sl
			capText  = txtW
		end
		local okSent = BA.SendBoatSpeech("  forward one  ")
		SendChat = origSendChat
		Check(okSent == true and capSlash ~= nil and S(capText) == "forward one", "BUG542_SendBoatSpeech_NoLeadingSpace")
	end

	-- 4c. BUG-543 Test 1: InferHeadingFromMove across all 8 directions + multi-heading cross checks
	Check(
		BA.InferHeadingFromMove("forward", 0, -3) == 0
		and BA.InferHeadingFromMove("forward right", 3, -3) == 0
		and BA.InferHeadingFromMove("slow forward right", 3, -3) == 0
		and BA.InferHeadingFromMove("right", 3, 0) == 0
		and BA.InferHeadingFromMove("back right", 3, 3) == 0
		and BA.InferHeadingFromMove("back", 0, 3) == 0
		and BA.InferHeadingFromMove("back left", -3, 3) == 0
		and BA.InferHeadingFromMove("left", -3, 0) == 0
		and BA.InferHeadingFromMove("forward left", -3, -3) == 0
		and BA.InferHeadingFromMove("forward right", -3, 3) == 2
		and BA.InferHeadingFromMove("back left", -3, -3) == 1
		and BA.InferHeadingFromMove("forward left", -3, 3) == 3,
		"BUG543_InferHeading_All8Dirs"
	)

	-- 4d. BUG-543 No-Turn 8-way direct steering mapping check
	Check(
		BA.SelectSteeringCommand(0, 50, "", true) == "forward"
		and BA.SelectSteeringCommand(45, 50, "", true) == "forward right"
		and BA.SelectSteeringCommand(90, 50, "", true) == "right"
		and BA.SelectSteeringCommand(135, 50, "", true) == "back right"
		and BA.SelectSteeringCommand(180, 50, "", true) == "back"
		and BA.SelectSteeringCommand(-135, 50, "", true) == "back left"
		and BA.SelectSteeringCommand(-90, 50, "", true) == "left"
		and BA.SelectSteeringCommand(-45, 50, "", true) == "forward left"
		and BA.SelectSteeringCommand(-135, 10, "", true) == "slow back left",
		"BUG543_NoTurn_8WayDirectCommands"
	)

	-- 5. End-to-end mocked Tick tests (BUG-541 & BUG-543)
	local origSend    = BA.SendBoatSpeech
	local origActive  = BA.Active
	local origMode    = BA.Mode
	local origHead    = BA.Heading
	local origFacet   = BA.TargetFacet
	local origLastX   = BA.LastX
	local origLastY   = BA.LastY
	local origLastMv  = BA.LastMoveAt
	local origModeAt  = BA.ModeEnteredAt
	local origCmdAt   = BA.LastCmdSentAt
	local origCmdStr  = BA.LastCmdStr
	local origTurnW   = BA.TurnWaitUntil
	local origAvoidC  = BA.AvoidCount
	local origAvoidD  = BA.AvoidDir
	local origPostAv  = BA.PostAvoidUntil
	local origNoTurn  = BA.NoTurnUntil
	local origFailSt  = BA.TurnFailStreak
	local origRWps    = BA.RouteWaypoints
	local origRIdx    = BA.RouteIndex
	local origRDet    = BA.RouteUsedDetour
	local origRWrap   = BA.RouteHasWrap
	local origRGX     = BA.RouteGoalX
	local origRGY     = BA.RouteGoalY
	local origNav     = MapWindow and MapWindow.NavTarget
	local origPL      = WindowData and WindowData.PlayerLocation
	local origSim     = BA._SimClock
	local sentCmds    = {}

	BA.SendBoatSpeech = function(cmd)
		sentCmds[#sentCmds + 1] = cmd
		BA.LastCmdSentAt = Now()
		BA.LastCmdStr    = cmd
		if cmd == "stop" then BA.LastOwnStopAt = Now() end
		return true
	end
	if MapWindow then MapWindow.NavTarget = { x = 200, y = 1900, facet = 1, name = "TestPin" } end
	if WindowData then WindowData.PlayerLocation = { x = 200, y = 2000, facet = 1 } end
	BA.Active         = true
	BA.Mode           = "CRUISING"
	BA.Heading        = 0
	BA.TargetFacet    = 1
	BA.LastX          = 200
	BA.LastY          = 2000
	BA.LastMoveAt     = 0
	BA.ModeEnteredAt  = 0
	BA.LastCmdSentAt  = 0
	BA.LastCmdStr     = "forward"
	BA.TurnWaitUntil  = 0
	BA.AvoidCount     = 0
	BA.AvoidDir       = nil
	BA.PostAvoidUntil = 0
	BA.NoTurnUntil    = 0
	BA.TurnFailStreak = 0
	BA.RouteWaypoints = { { x = 200, y = 2000 }, { x = 200, y = 1900 } }
	BA.RouteIndex     = 2
	BA.RouteGoalX     = 200
	BA.RouteGoalY     = 1900
	ResetMoveTrack()
	ClearPendingTurn()

	BA._SimClock = 4.1; BA.Tick() -- -> SERVER_RETRY
	Check(BA.Mode == "SERVER_RETRY", "BUG541_Stuck4s_EntersServerRetry")
	BA._SimClock = 6.7; BA.Tick() -- -> AVOID_SLIDE #1
	Check(BA.Mode == "AVOID_SLIDE" and BA.AvoidCount == 1, "BUG541_RetryFailed_EntersSlide1")
	BA._SimClock = 9.3; BA.Tick() -- slide 1 ends -> CRUISING (PostAvoidUntil=11.8)
	Check(BA.Mode == "CRUISING", "BUG541_Slide1Ends_ResumesCruising")
	BA._SimClock = 11.8; BA.Tick() -- still stuck -> AVOID_SLIDE #2
	Check(BA.Mode == "AVOID_SLIDE" and BA.AvoidCount == 2, "BUG541_StillStuck_EntersSlide2")
	BA._SimClock = 14.4; BA.Tick() -- slide 2 ends -> CRUISING
	BA._SimClock = 16.9; BA.Tick() -- still stuck after 2 slides -> safe stop!
	Check(BA.Active == false and sentCmds[#sentCmds] == "stop", "BUG541_After2Slides_SafeStop")

	-- 5b. BUG-543 Test 1b (Screenshot repro): North ship inverted as South(2) runs forward right -> moves NE (+3,-3) -> auto-corrects to North(0) and re-steers!
	sentCmds = {}
	if MapWindow then MapWindow.NavTarget = { x = 900, y = 1100, facet = 1, name = "SerpentPillar" } end
	if WindowData then WindowData.PlayerLocation = { x = 1000, y = 1000, facet = 1 } end
	BA.Active             = true
	BA.Mode               = "CRUISING"
	BA.Heading            = 2 -- wrongly inverted as South
	BA.TargetFacet        = 1
	BA.LastX              = 1000
	BA.LastY              = 1000
	BA.LastMoveAt         = 0
	BA.ModeEnteredAt      = 0
	BA.LastCmdSentAt      = 0
	BA.LastCmdStr         = "forward right"
	BA.TurnWaitUntil      = 0
	BA.NoTurnUntil        = 0
	BA.TurnFailStreak     = 0
	BA.MoveTrackStartX    = 1000
	BA.MoveTrackStartY    = 1000
	BA.MoveTrackStartDist = math.sqrt(100 * 100 + 100 * 100)
	BA.MoveTrackCmd       = "forward right"
	BA.RouteWaypoints     = { { x = 1000, y = 1000 }, { x = 900, y = 1100 } }
	BA.RouteIndex         = 2
	BA.RouteGoalX         = 900
	BA.RouteGoalY         = 1100
	ClearPendingTurn()
	if WindowData then WindowData.PlayerLocation = { x = 1003, y = 997, facet = 1 } end
	BA._SimClock = 1.0; BA.Tick()
	-- Corrected to North(0), target is SW (-135 deg) -> immediately issued "turn left" (so BA.Heading updates to 3)
	Check(sentCmds[#sentCmds] == "turn left" and BA.PendingTurnPrevHeading == 0, "BUG543_DiagMove_AutoCorrects180Invert")

	-- 5c. BUG-543 Test 2: CALIB_FWD timeout -> CALIB_SETTLE absorbs late forward one -> CALIB_BACK gets true North(0), NOT South(2)
	sentCmds = {}
	if MapWindow then MapWindow.NavTarget = { x = 900, y = 1100, facet = 1, name = "SerpentPillar" } end
	if WindowData then WindowData.PlayerLocation = { x = 1000, y = 1000, facet = 1 } end
	BA.Active         = true
	BA.Mode           = "CALIB_FWD"
	BA.Heading        = nil
	BA.TargetFacet    = 1
	BA.LastX          = 1000
	BA.LastY          = 1000
	BA.LastMoveAt     = 0
	BA.ModeEnteredAt  = 0
	BA.LastCmdSentAt  = 0
	BA.LastCmdStr     = "forward one"
	BA.NoTurnUntil    = 0
	BA.TurnFailStreak = 0
	BA.RouteWaypoints = { { x = 1000, y = 1000 }, { x = 900, y = 1100 } }
	BA.RouteIndex     = 2
	BA.RouteGoalX     = 900
	BA.RouteGoalY     = 1100
	ResetMoveTrack()
	ClearPendingTurn()
	BA._SimClock = 2.85; BA.Tick() -- timeout >= 2.8 -> CALIB_SETTLE + stop
	local enteredSettle = (BA.Mode == "CALIB_SETTLE" and sentCmds[#sentCmds] == "stop")
	if WindowData then WindowData.PlayerLocation = { x = 1000, y = 999, facet = 1 } end -- late forward one step!
	BA._SimClock = 3.05; BA.Tick() -- absorbed in CALIB_SETTLE without 180-deg inversion
	local absorbedLate = (BA.Mode == "CALIB_SETTLE" and BA.Heading == nil and BA.LastY == 999)
	BA._SimClock = 3.50; BA.Tick() -- settle >= 0.6s -> CALIB_BACK + back one
	local enteredBack = (BA.Mode == "CALIB_BACK" and sentCmds[#sentCmds] == "back one")
	if WindowData then WindowData.PlayerLocation = { x = 1000, y = 1000, facet = 1 } end -- back one moves South (+1)
	BA._SimClock = 3.90; BA.Tick() -- revH = HeadingFromDelta(0, -1) = 0 (North!)
	Check(enteredSettle and absorbedLate and enteredBack and BA.Mode == "CRUISING" and BA.Heading == 0, "BUG543_CalibSettle_NoHeadingInvert")

	-- 5d. BUG-543 Test 3: Turn fails 2x consecutively -> activates NoTurnUntil & switches to 8-way direct "back left"
	sentCmds = {}
	if MapWindow then MapWindow.NavTarget = { x = 900, y = 1100, facet = 1, name = "SerpentPillar" } end
	if WindowData then WindowData.PlayerLocation = { x = 1000, y = 1000, facet = 1 } end
	BA.Active         = true
	BA.Mode           = "CRUISING"
	BA.Heading        = 0
	BA.TargetFacet    = 1
	BA.LastX          = 1000
	BA.LastY          = 1000
	BA.LastMoveAt     = 10.0
	BA.ModeEnteredAt  = 10.0
	BA.LastCmdSentAt  = -99
	BA.LastCmdStr     = ""
	BA.TurnWaitUntil  = 0
	BA.NoTurnUntil    = 0
	BA.TurnFailStreak = 0
	BA.RouteWaypoints = { { x = 1000, y = 1000 }, { x = 900, y = 1100 } }
	BA.RouteIndex     = 2
	BA.RouteGoalX     = 900
	BA.RouteGoalY     = 1100
	ResetMoveTrack()
	ClearPendingTurn()
	BA._SimClock = 10.0; BA.Tick() -- sends "turn left" (prev=0, expected=3)
	BA._SimClock = 11.6; BA.Tick() -- cooldown elapsed -> sends "forward left"
	if WindowData then WindowData.PlayerLocation = { x = 997, y = 997, facet = 1 } end -- turn #1 failed (still North -> moved NW)
	BA._SimClock = 13.0; BA.Tick() -- detects TurnFailStreak=1, re-sends "turn left"
	local fail1Detected = (BA.TurnFailStreak == 1 and sentCmds[#sentCmds] == "turn left")
	BA._SimClock = 14.6; BA.Tick() -- cooldown elapsed -> sends "forward left"
	if WindowData then WindowData.PlayerLocation = { x = 994, y = 994, facet = 1 } end -- turn #2 failed (still North -> moved NW)
	BA._SimClock = 16.0; BA.Tick() -- detects TurnFailStreak=2 -> NoTurnUntil=36.0 -> immediately sends "back left"!
	Check(fail1Detected and BA.NoTurnUntil > 16.0 and sentCmds[#sentCmds] == "back left", "BUG543_TurnFail2x_NoTurn8WayFallback")

	-- 5e. BUG-543 Test 4: Distance increase (+2 tiles over >= 4 tiles moved) triggers immediate re-steer even inside MIN_CMD_INTERVAL
	sentCmds = {}
	if MapWindow then MapWindow.NavTarget = { x = 1000, y = 1100, facet = 1, name = "SouthPin" } end
	if WindowData then WindowData.PlayerLocation = { x = 1000, y = 1000, facet = 1 } end
	BA.Active             = true
	BA.Mode               = "CRUISING"
	BA.Heading            = 0
	BA.TargetFacet        = 1
	BA.LastX              = 1000
	BA.LastY              = 1000
	BA.LastMoveAt         = 20.0
	BA.ModeEnteredAt      = 20.0
	BA.LastCmdSentAt      = 20.0 -- only 0.5s before tick (normally blocked by MIN_CMD_INTERVAL=1.2)
	BA.LastCmdStr         = "forward"
	BA.TurnWaitUntil      = 0
	BA.NoTurnUntil        = 0
	BA.TurnFailStreak     = 0
	BA.MoveTrackStartX    = 1000
	BA.MoveTrackStartY    = 1000
	BA.MoveTrackStartDist = 100.0
	BA.MoveTrackCmd       = "forward"
	BA.RouteWaypoints     = { { x = 1000, y = 1000 }, { x = 1000, y = 1100 } }
	BA.RouteIndex         = 2
	BA.RouteGoalX         = 1000
	BA.RouteGoalY         = 1100
	ClearPendingTurn()
	if WindowData then WindowData.PlayerLocation = { x = 1000, y = 996, facet = 1 } end -- moved 4 tiles North, dist grew 100 -> 104 (+4)
	BA._SimClock = 20.5; BA.Tick()
	Check(sentCmds[#sentCmds] == "turn around", "BUG543_DistanceIncrease_ImmediateResync")

	-- 5f. Multi-waypoint A* route progression: stays full speed near intermediate WP & advances smoothly to next leg
	sentCmds = {}
	if MapWindow then MapWindow.NavTarget = { x = 1200, y = 900, facet = 1, name = "EastPin" } end
	if WindowData then WindowData.PlayerLocation = { x = 1000, y = 918, facet = 1 } end -- 18 tiles south of intermediate WP (1000,900)
	BA.Active         = true
	BA.Mode           = "CRUISING"
	BA.Heading        = 0
	BA.TargetFacet    = 1
	BA.LastX          = 1000
	BA.LastY          = 918
	BA.LastMoveAt     = 30.0
	BA.ModeEnteredAt  = 30.0
	BA.LastCmdSentAt  = -99
	BA.LastCmdStr     = ""
	BA.TurnWaitUntil  = 0
	BA.NoTurnUntil    = 0
	BA.TurnFailStreak = 0
	BA.RouteWaypoints = { { x = 1000, y = 1000 }, { x = 1000, y = 900 }, { x = 1200, y = 900 } }
	BA.RouteIndex     = 2
	BA.RouteGoalX     = 1200
	BA.RouteGoalY     = 900
	ResetMoveTrack()
	ClearPendingTurn()
	BA._SimClock = 30.0; BA.Tick() -- 18 tiles from inter WP -> full speed "forward" (not slow!)
	local fullSpeedNearInter = (sentCmds[#sentCmds] == "forward" and BA.RouteIndex == 2)
	if WindowData then WindowData.PlayerLocation = { x = 1000, y = 910, facet = 1 } end -- 10 tiles (<= 14) from inter WP -> advances to leg 3 (1200,900 East) -> "turn right"!
	BA._SimClock = 30.5; BA.Tick()
	Check(fullSpeedNearInter and BA.RouteIndex == 3 and sentCmds[#sentCmds] == "turn right", "SeaRoute_MultiWaypoint_AdvancesAtFullSpeed")

	-- Restore state cleanly
	BA.SendBoatSpeech = origSend
	BA.Active         = origActive
	BA.Mode           = origMode
	BA.Heading        = origHead
	BA.TargetFacet    = origFacet
	BA.LastX          = origLastX
	BA.LastY          = origLastY
	BA.LastMoveAt     = origLastMv
	BA.ModeEnteredAt  = origModeAt
	BA.LastCmdSentAt  = origCmdAt
	BA.LastCmdStr     = origCmdStr
	BA.TurnWaitUntil  = origTurnW
	BA.AvoidCount     = origAvoidC
	BA.AvoidDir       = origAvoidD
	BA.PostAvoidUntil = origPostAv
	BA.NoTurnUntil    = origNoTurn
	BA.TurnFailStreak = origFailSt
	BA.RouteWaypoints = origRWps
	BA.RouteIndex     = origRIdx
	BA.RouteUsedDetour = origRDet
	BA.RouteHasWrap   = origRWrap
	BA.RouteGoalX     = origRGX
	BA.RouteGoalY     = origRGY
	ResetMoveTrack()
	ClearPendingTurn()
	BA._SimClock      = origSim
	if MapWindow then MapWindow.NavTarget = origNav end
	if WindowData then WindowData.PlayerLocation = origPL end
	BA.UpdateHud(0, false)

	local summary = string.format("[BoatAutopilot SelfTest] PASS=%d FAIL=%d%s",
		passCnt, failCnt, (failCnt > 0) and (" (" .. table.concat(fails, ", ") .. ")") or "")
	if Debug and Debug.Print then Debug.Print(summary) end
	if Artemis and Artemis.Log then pcall(Artemis.Log, summary) end
	return failCnt == 0, passCnt, failCnt, fails
end
