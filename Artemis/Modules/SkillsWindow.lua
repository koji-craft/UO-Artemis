----------------------------------------------------------------
-- UO_Artemis: SkillsWindow.lua
-- Event-Driven Skill State, Session Gain, Auto-Lock & Tracker Controller
--
-- Replaces Default UI Source/SkillsWindow.lua + Source/SkillsWindow.xml:
-- * Eliminates hidden Default UI "SkillsWindow" widget tree & 60Hz OnUpdate
-- * O(1) cached skill title lookup & serverId -> csvIndex reverse map
-- * Event-driven session gain (+0.1 / -0.1) & Auto-Lock target enforcement
-- * Throttled batch Lock-All / Down-All via Scheduler (zero idle CPU)
----------------------------------------------------------------

SkillsWindow = {}

local TID_SKILLS            = 3000084
local TID_SKILLINCREASE_TOK = 3000260
local TID_SKILLDECREASE_TOK = 3000261
local MAX_SKILL_SERVER_ID   = 57
local TOTAL_CSV_SKILLS      = 58

SkillsWindow.CUSTOM_TAB_NUM = 8
SkillsWindow.ContextReturnCodes = {
	ADD_TO_CUSTOM = 1,
	REMOVE_CUSTOM = 2,
}
SkillsWindow.TID_ADD_TO_CUSTOM = 1078498
SkillsWindow.TID_REMOVE_CUSTOM = 1078499
SkillsWindow.TID_CUSTOM_HELP   = 1078500
SkillsWindow.NUM_SKILLS_PER_TAB = 12

SkillsWindow.SessionGains      = {}
SkillsWindow.SkillDataMode     = 0
SkillsWindow.SkillCapMode      = 0
SkillsWindow.SkillsTrackerMode = 0
SkillsWindow.SkillTargetVals   = {}
SkillsWindow.LockAll           = false
SkillsWindow.DownAll           = false
SkillsWindow.CurrentIndex      = -1
SkillsWindow.EnableChatSkillNotifications = true
SkillsWindow.EnableChatStatNotifications  = true

local oldSkillValues     = {}
local hasSkillValues     = false
local serverToCsvIndex   = {}
local titleCacheByTier   = {}
local titleCacheLangType = nil
local initialized        = false
local initTimestamp      = nil
local charSettingsSynced = false
local INIT_SYNC_GRACE_SEC = 5.0

-- [BUG-395 / BUG-587] Event-driven STR/DEX/INT change chat notification (1-line aggregation + adaptive debounce, 0.00ms/frame idle)
local STAT_LISTENER_WIN        = "ArtemisStatChangeListener"
local STAT_INIT_GRACE_SEC      = 6.0   -- Login initial sync grace window (absorbs delayed equipment bonuses)
local STAT_BATCH_NORMAL_SEC    = 0.10  -- Normal combat/buff/debuff immediate aggregation (100ms)
local STAT_BATCH_TELEPORT_SEC  = 2.0   -- Recall / gate / server-cross burst absorption window
local STAT_TELEPORT_WINDOW_SEC = 2.5   -- Treat stat packets within 2.5s of teleport as server-cross burst
local STAT_TELEPORT_DIST_TILES = 24    -- Manhattan tile jump threshold for teleport detection
local STAT_WATCH_LIST          = {
	{ field = "Strength",     code = "STR" },
	{ field = "Dexterity",    code = "DEX" },
	{ field = "Intelligence", code = "INT" },
}
local oldStatValues          = {}
local hasStatValues          = false
local statLastPlayerId       = nil
local statInitTimestamp      = nil
local pendingStatBatch       = {}
local statBatchGen           = 0
local statBatchTimerId       = nil
local lastStatLoc            = { facet = nil, x = nil, y = nil }
local lastTeleportDetectedAt = -999

local function W(text)
	if Artemis and Artemis.W then
		return Artemis.W(text)
	end
	if type(text) == "wstring" then
		return text
	end
	return StringToWString(tostring(text or ""))
end

local TITLE_TIDS = {
	[3]  = 1077474, -- Neophyte
	[4]  = 1077475, -- Novice
	[5]  = 1077476, -- Apprentice
	[6]  = 1077477, -- Journeyman
	[7]  = 1077478, -- Expert
	[8]  = 1077479, -- Adept
	[9]  = 1077480, -- Master
	[10] = 1079309, -- Grandmaster
	[11] = 1079272, -- Elder
	[12] = 1079273, -- Legendary
}

local function AcquireSkillData()
	if not WindowData then return end
	if not WindowData.SkillsCSV or not WindowData.SkillsCSV[1] then
		pcall(UOBuildTableFromCSV, "data/gamedata/skilldata.csv", "SkillsCSV")
	end
	if Artemis and Artemis.DataStore and Artemis.DataStore.Acquire then
		for i = 0, MAX_SKILL_SERVER_ID do
			Artemis.DataStore:Acquire("SkillDynamicData", i, "SkillsWindow")
		end
		Artemis.DataStore:Acquire("SkillList", 0, "SkillsWindow")
	else
		for i = 0, MAX_SKILL_SERVER_ID do
			if not (WindowData.SkillDynamicData and WindowData.SkillDynamicData[i]) then
				pcall(RegisterWindowData, WindowData.SkillDynamicData.Type, i)
			end
		end
		pcall(RegisterWindowData, WindowData.SkillList.Type, 0)
	end

	serverToCsvIndex = {}
	if WindowData.SkillsCSV then
		for csvIdx = 1, TOTAL_CSV_SKILLS do
			local row = WindowData.SkillsCSV[csvIdx]
			if row and row.ServerId ~= nil then
				serverToCsvIndex[row.ServerId] = csvIdx
			end
		end
	end
end

local function NotifyChatSkillChange(tid, skillServerId, csvIdx, diffTenths, newTenths, isIncrease)
	if SkillsWindow.EnableChatSkillNotifications == false then return end
	if not GetStringFromTid or not ReplaceTokens then return end
	local skillName = nil
	if WindowData and WindowData.SkillList and WindowData.SkillList[skillServerId] then
		skillName = WindowData.SkillList[skillServerId].skillName
	end
	if (not skillName or skillName == L"") and csvIdx and WindowData and WindowData.SkillsCSV and WindowData.SkillsCSV[csvIdx] then
		local nameTid = WindowData.SkillsCSV[csvIdx].NameTid
		if nameTid then skillName = GetStringFromTid(nameTid) end
	end
	if not skillName or skillName == L"" then return end

	local diffStr = SkillsWindow.FormatSkillValue(diffTenths) .. L"%"
	local newStr  = SkillsWindow.FormatSkillValue(newTenths) .. L"%"
	local text    = ReplaceTokens(GetStringFromTid(tid), { skillName, diffStr, newStr })
	local prefix  = isIncrease and W("▲ ") or W("▼ ")
	local msgW    = prefix .. text
	if ChatWindow and ChatWindow.AddSkillChangeMessage then
		ChatWindow.AddSkillChangeMessage(msgW, isIncrease == true)
	elseif PrintWStringToChatWindow and SystemData and SystemData.ChatLogFilters then
		PrintWStringToChatWindow(msgW, SystemData.ChatLogFilters.SYSTEM)
	end
end

local function IsStatLogEnglish()
	return (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
end

local function ClearPendingStatBatch()
	statBatchGen = statBatchGen + 1
	pendingStatBatch = {}
	if statBatchTimerId ~= nil then
		if Artemis and Artemis.Scheduler and Artemis.Scheduler.CancelAfter then
			pcall(Artemis.Scheduler.CancelAfter, statBatchTimerId)
		end
		statBatchTimerId = nil
	end
end

local function EmitChatStatLine(msg, isIncrease)
	if not msg or msg == "" then return end
	local msgW = W(msg)
	if ChatWindow and ChatWindow.AddStatChangeMessage then
		ChatWindow.AddStatChangeMessage(msgW, isIncrease == true)
	elseif ChatWindow and ChatWindow.AddSkillChangeMessage then
		ChatWindow.AddSkillChangeMessage(msgW, isIncrease == true)
	elseif PrintWStringToChatWindow and SystemData and SystemData.ChatLogFilters then
		PrintWStringToChatWindow(msgW, SystemData.ChatLogFilters.SYSTEM)
	end
end

local function FlushPendingStatBatch()
	local batch = pendingStatBatch
	pendingStatBatch = {}
	statBatchTimerId = nil
	if SkillsWindow.EnableChatStatNotifications == false then return end
	if not next(batch) then return end

	local en = IsStatLogEnglish()
	local incParts = {}
	local decParts = {}
	for i = 1, #STAT_WATCH_LIST do
		local entry = STAT_WATCH_LIST[i]
		local rec = batch[entry.field]
		if rec and rec.startVal and rec.curVal and rec.curVal ~= rec.startVal then
			local s = rec.startVal
			local c = rec.curVal
			local delta = c - s
			if delta > 0 then
				if delta >= 2 and s > 0 then
					local pct = (delta / s) * 100.0
					incParts[#incParts + 1] = en
						and string.format("%s %d->%d (+%d / +%.1f%%)", entry.code, s, c, delta, pct)
						or  string.format("%s %d→%d (+%d / +%.1f%%)", entry.code, s, c, delta, pct)
				else
					incParts[#incParts + 1] = en
						and string.format("%s %d->%d (+%d)", entry.code, s, c, delta)
						or  string.format("%s %d→%d (+%d)", entry.code, s, c, delta)
				end
			elseif delta < 0 then
				if delta <= -2 and s > 0 then
					local pct = (delta / s) * 100.0
					decParts[#decParts + 1] = en
						and string.format("%s %d->%d (%d / %.1f%%)", entry.code, s, c, delta, pct)
						or  string.format("%s %d→%d (%d / %.1f%%)", entry.code, s, c, delta, pct)
				else
					decParts[#decParts + 1] = en
						and string.format("%s %d->%d (%d)", entry.code, s, c, delta)
						or  string.format("%s %d→%d (%d)", entry.code, s, c, delta)
				end
			end
		end
	end

	if #incParts > 0 then
		local prefix = en and "^ Stat Increased: " or "▲ ステータス上昇: "
		EmitChatStatLine(prefix .. table.concat(incParts, " / "), true)
	end
	if #decParts > 0 then
		local prefix = en and "v Stat Decreased: " or "▼ ステータス下降: "
		EmitChatStatLine(prefix .. table.concat(decParts, " / "), false)
	end
end

local function ScheduleStatBatchFlush(delaySec)
	if statBatchTimerId ~= nil then
		if Artemis and Artemis.Scheduler and Artemis.Scheduler.CancelAfter then
			pcall(Artemis.Scheduler.CancelAfter, statBatchTimerId)
		end
		statBatchTimerId = nil
	end
	statBatchGen = statBatchGen + 1
	local myGen = statBatchGen
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.After then
		statBatchTimerId = Artemis.Scheduler.After(delaySec, function()
			if myGen ~= statBatchGen or not initialized then return end
			FlushPendingStatBatch()
		end)
	else
		FlushPendingStatBatch()
	end
end

local function SampleCurrentStatLocation()
	local loc = WindowData and WindowData.PlayerLocation
	if not loc then return end
	local f = tonumber(loc.facet)
	local x = tonumber(loc.xCoord)
	local y = tonumber(loc.yCoord)
	if f ~= nil and x ~= nil and y ~= nil and (x ~= 0 or y ~= 0) then
		lastStatLoc.facet = f
		lastStatLoc.x     = x
		lastStatLoc.y     = y
	end
end

local function CheckStatTeleport(nowT)
	local detected = false
	local ohTp = OverheadText and tonumber(OverheadText.LastTeleportAt)
	if ohTp and ohTp > 0 and (nowT - ohTp) <= STAT_TELEPORT_WINDOW_SEC and ohTp > lastTeleportDetectedAt then
		lastTeleportDetectedAt = ohTp
		detected = true
	end

	local loc = WindowData and WindowData.PlayerLocation
	if loc then
		local f = tonumber(loc.facet)
		local x = tonumber(loc.xCoord)
		local y = tonumber(loc.yCoord)
		if f ~= nil and x ~= nil and y ~= nil and (x ~= 0 or y ~= 0) then
			if lastStatLoc.facet ~= nil and lastStatLoc.x ~= nil and lastStatLoc.y ~= nil then
				local facetChanged = (f ~= lastStatLoc.facet)
				local dist = math.abs(x - lastStatLoc.x) + math.abs(y - lastStatLoc.y)
				if facetChanged or dist >= STAT_TELEPORT_DIST_TILES then
					lastTeleportDetectedAt = nowT
					detected = true
				end
			end
			lastStatLoc.facet = f
			lastStatLoc.x     = x
			lastStatLoc.y     = y
		end
	end

	local inTeleport = (lastTeleportDetectedAt > -100) and ((nowT - lastTeleportDetectedAt) <= STAT_TELEPORT_WINDOW_SEC)
	return inTeleport, detected
end

local function SampleCurrentStatBaselines()
	local ps = WindowData and WindowData.PlayerStatus
	if not ps then return false end
	local pid = tonumber(ps.PlayerId) or 0
	if pid <= 0 then return false end
	local recordedAny = false
	for i = 1, #STAT_WATCH_LIST do
		local field = STAT_WATCH_LIST[i].field
		local val = tonumber(ps[field]) or 0
		if val > 0 then
			oldStatValues[field] = val
			recordedAny = true
		end
	end
	if recordedAny then
		statLastPlayerId = pid
		hasStatValues = true
		SampleCurrentStatLocation()
	end
	return recordedAny
end

local function EnsureStatChangeListener()
	if not (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.Event) then
		return
	end
	if not DoesWindowNameExist(STAT_LISTENER_WIN) then
		pcall(CreateWindowFromTemplate, STAT_LISTENER_WIN, "ArtemisSolidRectTemplate", "Root")
	end
	if DoesWindowNameExist(STAT_LISTENER_WIN) then
		WindowSetDimensions(STAT_LISTENER_WIN, 1, 1)
		WindowSetShowing(STAT_LISTENER_WIN, false)
		WindowSetHandleInput(STAT_LISTENER_WIN, false)
		pcall(WindowUnregisterEventHandler, STAT_LISTENER_WIN, WindowData.PlayerStatus.Event)
		pcall(WindowRegisterEventHandler, STAT_LISTENER_WIN, WindowData.PlayerStatus.Event, "SkillsWindow.UpdatePlayerStats")
		if WindowData.PlayerLocation and WindowData.PlayerLocation.Event then
			pcall(WindowUnregisterEventHandler, STAT_LISTENER_WIN, WindowData.PlayerLocation.Event)
			pcall(WindowRegisterEventHandler, STAT_LISTENER_WIN, WindowData.PlayerLocation.Event, "SkillsWindow.OnPlayerLocationChangedForStats")
		end
	end
end

local function ResetStatTracker(destroyWin)
	ClearPendingStatBatch()
	oldStatValues          = {}
	hasStatValues          = false
	statLastPlayerId       = nil
	statInitTimestamp      = nil
	lastStatLoc            = { facet = nil, x = nil, y = nil }
	lastTeleportDetectedAt = -999
	if DoesWindowNameExist(STAT_LISTENER_WIN) then
		if WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.Event then
			pcall(WindowUnregisterEventHandler, STAT_LISTENER_WIN, WindowData.PlayerStatus.Event)
		end
		if WindowData and WindowData.PlayerLocation and WindowData.PlayerLocation.Event then
			pcall(WindowUnregisterEventHandler, STAT_LISTENER_WIN, WindowData.PlayerLocation.Event)
		end
		if destroyWin then
			pcall(DestroyWindow, STAT_LISTENER_WIN)
		end
	end
end

function SkillsWindow.OnPlayerLocationChangedForStats()
	if not initialized then return end
	local nowT = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local _, newlyDetected = CheckStatTeleport(nowT)
	-- If a stat packet arrived right before the teleport location event, promote its timer to 2.0s absorption window
	if newlyDetected and next(pendingStatBatch) ~= nil then
		ScheduleStatBatchFlush(STAT_BATCH_TELEPORT_SEC)
	end
end

function SkillsWindow.UpdatePlayerStats()
	if not initialized then return end
	local ps = WindowData and WindowData.PlayerStatus
	if not ps then return end
	local pid = tonumber(ps.PlayerId) or 0
	if pid <= 0 then return end

	local nowT = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	-- Layer 3: Detect character switch and re-baseline cleanly
	if statLastPlayerId ~= nil and statLastPlayerId ~= pid then
		ClearPendingStatBatch()
		oldStatValues          = {}
		hasStatValues          = false
		statLastPlayerId       = pid
		statInitTimestamp      = nowT
		lastStatLoc            = { facet = nil, x = nil, y = nil }
		lastTeleportDetectedAt = -999
		SampleCurrentStatBaselines()
		return
	end

	-- Layer 2: First valid reading only records baseline (no notification)
	if not hasStatValues then
		SampleCurrentStatBaselines()
		return
	end

	local inTeleport = CheckStatTeleport(nowT)

	-- Layer 4: Grace window after Initialize / first OnCharacterSettingsUpdated absorbs delayed equipment bonuses
	local inGrace = (statInitTimestamp ~= nil) and ((nowT - statInitTimestamp) <= STAT_INIT_GRACE_SEC)
	local anyChanged = false
	for i = 1, #STAT_WATCH_LIST do
		local entry = STAT_WATCH_LIST[i]
		local field = entry.field
		local curVal = tonumber(ps[field]) or 0
		if curVal > 0 then
			local prevVal = oldStatValues[field]
			if prevVal == nil or prevVal <= 0 or inGrace then
				oldStatValues[field] = curVal
			elseif curVal ~= prevVal then
				oldStatValues[field] = curVal
				if SkillsWindow.EnableChatStatNotifications ~= false then
					local rec = pendingStatBatch[field]
					if not rec then
						pendingStatBatch[field] = { startVal = prevVal, curVal = curVal }
					else
						rec.curVal = curVal
					end
					anyChanged = true
				end
			end
		end
	end

	if anyChanged then
		local delay = inTeleport and STAT_BATCH_TELEPORT_SEC or STAT_BATCH_NORMAL_SEC
		ScheduleStatBatchFlush(delay)
	end
end

local function ApplySkillButtonState(serverId, newState)
	if not (WindowData and WindowData.SkillDynamicData and WindowData.SkillDynamicData[serverId]) then
		return
	end
	WindowData.SkillDynamicData[serverId].SkillState = newState
	if ReturnWindowData and ReturnWindowData.SkillSystem and SystemData and SystemData.Events then
		ReturnWindowData.SkillSystem.SkillId = serverId
		ReturnWindowData.SkillSystem.SkillButtonState = newState
		BroadcastEvent(SystemData.Events.SKILLS_ACTION_SKILL_STATE_CHANGE)
	end
end

----------------------------------------------------------------
-- Formatting & Title Lookup (O(1) Cached)
----------------------------------------------------------------
function SkillsWindow.FormatSkillValue(skillLevel)
	local val = math.max(0, math.floor(tonumber(skillLevel) or 0))
	local whole = math.floor(val / 10)
	local frac  = val % 10
	return StringToWString(string.format("%d.%d", whole, frac))
end

function SkillsWindow.GetSkillTitle(skillLevel)
	local tier = math.floor((tonumber(skillLevel) or 0) / 100)
	if tier < 3 then
		return L""
	end
	if tier > 12 then
		tier = 12
	end
	local curLang = SystemData and SystemData.Settings and SystemData.Settings.Language and SystemData.Settings.Language.type or 0
	if titleCacheLangType ~= curLang then
		titleCacheByTier   = {}
		titleCacheLangType = curLang
	end
	local cached = titleCacheByTier[tier]
	if cached then
		return cached
	end
	local tid = TITLE_TIDS[tier]
	local built = (tid and GetStringFromTid) and (L"(" .. GetStringFromTid(tid) .. L")") or L""
	titleCacheByTier[tier] = built
	return built
end

----------------------------------------------------------------
-- Initialization & Saved Settings Restoration
----------------------------------------------------------------
function SkillsWindow.LoadSavedSettings(skipTrackerRestore)
	if SystemData and SystemData.Settings and SystemData.Settings.Interface then
		SkillsWindow.SkillCapMode  = SystemData.Settings.Interface.SkillsWindowShowCaps and 1 or 0
		SkillsWindow.SkillDataMode = SystemData.Settings.Interface.SkillsWindowShowModified and 1 or 0
	end

	-- Restore per-skill Auto-Lock target values
	for csvIdx = 1, TOTAL_CSV_SKILLS do
		local saved = Interface and Interface.LoadNumber and Interface.LoadNumber("SkillTargetVals_" .. tostring(csvIdx), -1) or -1
		if saved and saved >= 0 then
			SkillsWindow.SkillTargetVals[csvIdx] = saved
		end
	end

	-- Restore SkillsTracker open state (delegated to playerId-gated, idempotent TryRestoreTracker)
	if not skipTrackerRestore and not SkillsWindow._UserToggledTracker and SkillsWindow.TryRestoreTracker then
		SkillsWindow.TryRestoreTracker("load_saved")
	end
end

local function GetUptimeSec()
	return (Artemis and Artemis.Scheduler and tonumber(Artemis.Scheduler.TotalTime))
		or (Interface and tonumber(Interface.TimeSinceLogin))
		or 0
end

local function WriteTrackerTrace(line)
	if Artemis and Artemis.WriteLogoutTrace then
		pcall(Artemis.WriteLogoutTrace, line)
	elseif Artemis and Artemis.Log then
		pcall(Artemis.Log, line)
	end
end

-- [BUG-466 / BUG-473] Idempotent, playerId-gated tracker restore (unified with PaperdollManager BUG-388)
function SkillsWindow.TryRestoreTracker(reason)
	if Interface and Interface.IsShuttingDown then return false end
	if SkillsWindow._UserToggledTracker then return true end
	local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if pid <= 0 then return false end

	local showTrk = false
	if Artemis and Artemis.DataStore and Artemis.DataStore.LoadBoolean then
		showTrk = Artemis.DataStore.LoadBoolean("ShowTracker", false)
	elseif Interface and Interface.LoadBoolean then
		showTrk = Interface.LoadBoolean("ShowTracker", false)
	end
	SkillsWindow.SkillsTrackerMode = showTrk and 1 or 0

	local alreadyVis = DoesWindowNameExist("SkillsTrackerWindow") and (WindowGetShowing("SkillsTrackerWindow") == true)
	if showTrk == true and not alreadyVis then
		local ok, err = true, nil
		if not DoesWindowNameExist("SkillsTrackerWindow") then
			ok, err = pcall(CreateWindow, "SkillsTrackerWindow", true)
		else
			WindowSetShowing("SkillsTrackerWindow", true)
			if SkillsTracker and SkillsTracker.Update then
				pcall(SkillsTracker.Update)
			end
		end
		local nowVis = DoesWindowNameExist("SkillsTrackerWindow") and (WindowGetShowing("SkillsTrackerWindow") == true)
		if nowVis then
			SkillsWindow._AutoRestoredAt = GetUptimeSec()
		end
		if (not SkillsWindow._TrkRestoreLoggedOk and nowVis) or (not ok) or (not nowVis) then
			if nowVis then SkillsWindow._TrkRestoreLoggedOk = true end
			local line = string.format("TRK_RESTORE|reason=%s|pid=%d|show=true|ok=%s|vis=%s|err=%s",
				tostring(reason or "unknown"), pid, tostring(ok), tostring(nowVis), tostring(err or ""))
			WriteTrackerTrace(line)
		end
		return nowVis
	end
	return (showTrk ~= true) or alreadyVis
end

function SkillsWindow.ResetSessionGains(refreshUi, resampleBaselines)
	SkillsWindow.SessionGains = {}
	if resampleBaselines then
		oldSkillValues = {}
		hasSkillValues = false
		SkillsWindow.SaveCurrentSkillValues()
	end
	if refreshUi then
		if DoesWindowNameExist("SkillsTrackerWindow") and SkillsTracker and SkillsTracker.Update then
			pcall(SkillsTracker.Update)
		end
		if PaperdollWindow and PaperdollWindow.RefreshSkillsWindow then
			pcall(PaperdollWindow.RefreshSkillsWindow)
		end
	end
end

function SkillsWindow.Initialize()
	if initialized then return end
	initialized                      = true
	charSettingsSynced               = false
	SkillsWindow._CharSettingsSynced = false
	SkillsWindow._UserToggledTracker = false
	SkillsWindow._FlushTrackerSeq       = nil
	SkillsWindow._FlushTrackerTimerId   = nil
	SkillsWindow._RestoreTrackerTimerId = nil
	SkillsWindow._TrkRestoreLoggedOk    = false
	SkillsWindow._AutoRestoredAt        = nil
	SkillsWindow.SessionGains = {}
	oldSkillValues     = {}
	hasSkillValues     = false
	initTimestamp          = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	ClearPendingStatBatch()
	oldStatValues          = {}
	hasStatValues          = false
	statLastPlayerId       = nil
	statInitTimestamp      = initTimestamp
	lastStatLoc            = { facet = nil, x = nil, y = nil }
	lastTeleportDetectedAt = -999

	AcquireSkillData()
	SkillsWindow.SaveCurrentSkillValues()
	SkillsWindow.LoadSavedSettings()
	-- [BUG-466] Wait for playerId > 0 and run lightweight fallback retries (0.5s interval, up to 10x / >=1.2s after pid)
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.After then
		local attempts = 0
		local pidSeenAt = nil
		local function PollRestoreTracker()
			SkillsWindow._RestoreTrackerTimerId = nil
			if not initialized or (Interface and Interface.IsShuttingDown) or SkillsWindow._UserToggledTracker then
				return
			end
			if DoesWindowNameExist("SkillsTrackerWindow") and (WindowGetShowing("SkillsTrackerWindow") == true) then
				return
			end
			attempts = attempts + 1
			local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
			local nowT = (Artemis.Scheduler and tonumber(Artemis.Scheduler.TotalTime)) or (Interface and tonumber(Interface.TimeSinceLogin)) or 0
			if pid > 0 then
				pidSeenAt = pidSeenAt or nowT
				SkillsWindow.TryRestoreTracker("fallback")
				if DoesWindowNameExist("SkillsTrackerWindow") and (WindowGetShowing("SkillsTrackerWindow") == true) then
					return
				end
				if (nowT - pidSeenAt) >= 1.2 then
					return
				end
			end
			if attempts < 10 and Artemis and Artemis.Scheduler and Artemis.Scheduler.After then
				SkillsWindow._RestoreTrackerTimerId = Artemis.Scheduler.After(0.5, PollRestoreTracker)
			end
		end
		SkillsWindow._RestoreTrackerTimerId = Artemis.Scheduler.After(0.5, PollRestoreTracker)
	end
	SampleCurrentStatBaselines()
	EnsureStatChangeListener()

	if SystemData and SystemData.Events and SystemData.Events.TOGGLE_SKILLS_TRACKER_WINDOW then
		WindowRegisterEventHandler("Root", SystemData.Events.TOGGLE_SKILLS_TRACKER_WINDOW, "SkillsWindow.OnToggleSkillsTrackerEvent")
	end
	if WindowData and WindowData.SkillDynamicData and WindowData.SkillDynamicData.Event then
		WindowRegisterEventHandler("Root", WindowData.SkillDynamicData.Event, "SkillsWindow.UpdateSkill")
	end

	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Register then
		Artemis.Scheduler.Register("SkillsBulkStateTask", "fast", function()
			if not SkillsWindow.LockAll and not SkillsWindow.DownAll then
				return
			end
			-- Step up to 4 skills per 50ms tick (~0.7s total, avoids packet flood)
			for _ = 1, 4 do
				if SkillsWindow.LockAll then
					SkillsWindow.LockSkills()
				elseif SkillsWindow.DownAll then
					SkillsWindow.DownSkills()
				else
					break
				end
			end
		end)
	end
end

function SkillsWindow.OnCharacterSettingsUpdated()
	AcquireSkillData()
	local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if pid > 0 then
		if not charSettingsSynced then
			-- [BUG-361 / BUG-466] First character-settings sync after playerId is confirmed:
			-- guarantee clean session gains (0.0) and refresh baselines from this character's live values.
			charSettingsSynced               = true
			SkillsWindow._CharSettingsSynced = true
			initTimestamp = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
			ClearPendingStatBatch()
			statInitTimestamp      = initTimestamp
			oldStatValues          = {}
			hasStatValues          = false
			lastStatLoc            = { facet = nil, x = nil, y = nil }
			lastTeleportDetectedAt = -999
			SampleCurrentStatBaselines()
			EnsureStatChangeListener()
			SkillsWindow.ResetSessionGains(true, true)
		elseif not hasSkillValues then
			SkillsWindow.SaveCurrentSkillValues()
		end
	end
	SkillsWindow.LoadSavedSettings(true)
	-- [BUG-466] Always attempt tracker restore on every CHARACTER_SETTINGS_UPDATED (guarded by _UserToggledTracker & pid > 0)
	SkillsWindow.TryRestoreTracker("char_settings")
end

----------------------------------------------------------------
-- Event-Driven Skill Update, Auto-Lock & Session Gain Tracking
----------------------------------------------------------------
function SkillsWindow.SaveCurrentSkillValue(serverId)
	if WindowData and WindowData.SkillDynamicData and WindowData.SkillDynamicData[serverId] then
		oldSkillValues[serverId] = tonumber(WindowData.SkillDynamicData[serverId].RealSkillValue) or 0
	end
end

function SkillsWindow.SaveCurrentSkillValues()
	if not (WindowData and WindowData.SkillsCSV and WindowData.SkillDynamicData) then
		return
	end
	for csvIdx = 1, TOTAL_CSV_SKILLS do
		local row = WindowData.SkillsCSV[csvIdx]
		if row and row.ServerId ~= nil and WindowData.SkillDynamicData[row.ServerId] then
			SkillsWindow.SaveCurrentSkillValue(row.ServerId)
			hasSkillValues = true
		end
	end
end

function SkillsWindow.CheckSkillForUpdate(serverId)
	if serverId == nil or not (WindowData and WindowData.SkillDynamicData and WindowData.SkillDynamicData[serverId]) then
		return 0
	end
	local dyn = WindowData.SkillDynamicData[serverId]
	local newVal = tonumber(dyn.RealSkillValue) or 0
	local oldVal = oldSkillValues[serverId]
	if oldVal == nil then
		oldSkillValues[serverId] = newVal
		return 0
	end

	local csvIdx = serverToCsvIndex[serverId]
	if not csvIdx and WindowData.SkillList and WindowData.SkillList[serverId] then
		csvIdx = WindowData.SkillList[serverId].CSVId
	end

	if not SkillsWindow.SessionGains[serverId] then
		SkillsWindow.SessionGains[serverId] = 0
	end

	-- Enforce Auto-Lock target if configured
	local targetTenths = csvIdx and SkillsWindow.SkillTargetVals[csvIdx] or nil
	if targetTenths ~= nil then
		local curState = tonumber(dyn.SkillState) or 0
		if newVal > targetTenths and curState ~= 1 then
			ApplySkillButtonState(serverId, 1)
		elseif newVal == targetTenths and curState ~= 2 then
			ApplySkillButtonState(serverId, 2)
		end
	end

	if newVal == oldVal then
		return 0
	end

	-- [BUG-342 / BUG-361] Suppress false gain notifications during initial login / character switch / /reloadui sync
	-- (within 5.0s grace: any 0 -> >0 late arrival OR >=1.0% jump from stale previous-character C++ cache).
	local nowT = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local inInitGrace = (initTimestamp ~= nil) and ((nowT - initTimestamp) <= INIT_SYNC_GRACE_SEC)
	if inInitGrace and ((oldVal == 0 and newVal > 0) or math.abs(newVal - oldVal) >= 10) then
		oldSkillValues[serverId] = newVal
		return 0
	end

	SkillsWindow.SessionGains[serverId] = (SkillsWindow.SessionGains[serverId] or 0) + (newVal - oldVal)
	if newVal < oldVal then
		NotifyChatSkillChange(TID_SKILLDECREASE_TOK, serverId, csvIdx, oldVal - newVal, newVal, false)
	else
		NotifyChatSkillChange(TID_SKILLINCREASE_TOK, serverId, csvIdx, newVal - oldVal, newVal, true)
	end

	if DoesWindowNameExist("SkillsTrackerWindow") and SkillsTracker then
		if SkillsTracker.UpdateSkill then
			SkillsTracker.UpdateSkill(serverId, csvIdx)
		elseif SkillsTracker.Update then
			SkillsTracker.Update()
		end
	end
	if PaperdollWindow and PaperdollWindow.RefreshSkillsWindow then
		PaperdollWindow.RefreshSkillsWindow()
	end
	return 1
end

function SkillsWindow.UpdateSkill()
	local skillId = WindowData and WindowData.UpdateInstanceId
	if skillId == nil then return end
	-- [BUG-342] Dispatch Magery/Chivalry updates to HealthBarManager so Root SkillDynamicData handler does not collide
	if HealthBarManager and HealthBarManager.SkillUpdate then
		local magId = (HealthBarManager.SpellSchools and HealthBarManager.SpellSchools.MAGERY) or 25
		local chvId = (HealthBarManager.SpellSchools and HealthBarManager.SpellSchools.CHIVALRY) or 51
		if skillId == magId or skillId == chvId then
			pcall(HealthBarManager.SkillUpdate)
		end
	end
	if SkillsWindow.CheckSkillForUpdate(skillId) == 1 then
		SkillsWindow.SaveCurrentSkillValue(skillId)
	end
end

function SkillsWindow.UpdateAllSkills()
	if not (WindowData and WindowData.SkillsCSV) then return end
	for csvIdx = 1, TOTAL_CSV_SKILLS do
		local row = WindowData.SkillsCSV[csvIdx]
		if row and row.ServerId ~= nil then
			local sid = row.ServerId
			SkillsWindow.CheckSkillForUpdate(sid)
			SkillsWindow.SaveCurrentSkillValue(sid)
		end
	end
end

----------------------------------------------------------------
-- Window Toggles, Bulk Lock/Down & Auto-Lock Dialog
----------------------------------------------------------------
function SkillsWindow.ToggleSkillsWindow()
	if PaperdollWindow and PaperdollWindow.ToggleSkillsWindow then
		PaperdollWindow.ToggleSkillsWindow()
	end
end

function SkillsWindow.ShowTab() end
function SkillsWindow.OnUpdate() end
function SkillsWindow.UpdateSkillValueTypeToggleButtonText() end
function SkillsWindow.UpdateSkillCapToggleButtonText() end
function SkillsWindow.UpdateSkillsTrackerToggleButtonText() end

function SkillsWindow.SkillValueTypeToggleLButtonUp()
	SkillsWindow.SkillDataMode = (SkillsWindow.SkillDataMode == 0) and 1 or 0
	if SystemData and SystemData.Settings and SystemData.Settings.Interface then
		SystemData.Settings.Interface.SkillsWindowShowModified = (SkillsWindow.SkillDataMode == 1)
	end
	if DoesWindowNameExist("SkillsTrackerWindow") and SkillsTracker and SkillsTracker.Update then
		SkillsTracker.Update()
	end
	if PaperdollWindow and PaperdollWindow.RefreshSkillsWindow then
		PaperdollWindow.RefreshSkillsWindow()
	end
end

function SkillsWindow.SkillCapToggleLButtonUp()
	SkillsWindow.SkillCapMode = (SkillsWindow.SkillCapMode == 0) and 1 or 0
	if SystemData and SystemData.Settings and SystemData.Settings.Interface then
		SystemData.Settings.Interface.SkillsWindowShowCaps = (SkillsWindow.SkillCapMode == 1)
	end
	if DoesWindowNameExist("SkillsTrackerWindow") and SkillsTracker and SkillsTracker.Update then
		SkillsTracker.Update()
	end
	if PaperdollWindow and PaperdollWindow.RefreshSkillsWindow then
		PaperdollWindow.RefreshSkillsWindow()
	end
end

-- [BUG-460 / BUG-463] Persist ShowTracker open state with optional 1.0s debounced UserSettingsChanged() flush (unified with BUG-388)
function SkillsWindow.MarkTrackerOpenState(isOpen, scheduleFlush)
	local bVal = (isOpen == true)
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveBoolean then
		Artemis.DataStore.SaveBoolean("ShowTracker", bVal)
	end
	if Interface and Interface.SaveBoolean and (not Artemis or not Artemis.DataStore or Interface.SaveBoolean ~= Artemis.DataStore.SaveBoolean) then
		Interface.SaveBoolean("ShowTracker", bVal)
	end
	if scheduleFlush == true and not (Interface and Interface.IsShuttingDown) then
		local now = GetUptimeSec()
		local delay = math.max(1.0, 3.1 - now)
		local seq = (tonumber(SkillsWindow._FlushTrackerSeq) or 0) + 1
		SkillsWindow._FlushTrackerSeq = seq
		if SkillsWindow._FlushTrackerTimerId and Artemis and Artemis.Scheduler and Artemis.Scheduler.CancelAfter then
			Artemis.Scheduler.CancelAfter(SkillsWindow._FlushTrackerTimerId)
			SkillsWindow._FlushTrackerTimerId = nil
		end
		if Artemis and Artemis.Scheduler and Artemis.Scheduler.After then
			local retries = 0
			local function TryFlush()
				if SkillsWindow._FlushTrackerSeq ~= seq then return end
				SkillsWindow._FlushTrackerTimerId = nil
				if Interface and Interface.IsShuttingDown then
					SkillsWindow._FlushTrackerSeq = nil
					return
				end
				local now2 = GetUptimeSec()
				if now2 < 3.0 and retries < 20 then
					retries = retries + 1
					SkillsWindow._FlushTrackerTimerId = Artemis.Scheduler.After(math.max(0.2, 3.1 - now2), TryFlush)
					return
				end
				SkillsWindow._FlushTrackerSeq = nil
				if now2 < 3.0 then return end
				local pidFlush = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
				if pidFlush > 0 then
					if Login and type(Login.org_UserSettingsChanged) == "function" then
						pcall(Login.org_UserSettingsChanged)
					elseif type(UserSettingsChanged) == "function" then
						pcall(UserSettingsChanged)
					end
				end
			end
			SkillsWindow._FlushTrackerTimerId = Artemis.Scheduler.After(delay, TryFlush)
		end
	end
end

function SkillsWindow.SkillsTrackerToggleLButtonUp()
	SkillsWindow._UserToggledTracker = true
	local exists = DoesWindowNameExist("SkillsTrackerWindow") == true
	local isCurrentlyOpen = exists and (WindowGetShowing("SkillsTrackerWindow") == true)
	if not isCurrentlyOpen then
		SkillsWindow.SkillsTrackerMode = 1
		if not exists then
			CreateWindow("SkillsTrackerWindow", true)
		else
			WindowSetShowing("SkillsTrackerWindow", true)
			if SkillsTracker and SkillsTracker.Update then
				pcall(SkillsTracker.Update)
			end
		end
	else
		SkillsWindow.SkillsTrackerMode = 0
		DestroyWindow("SkillsTrackerWindow")
	end
	SkillsWindow.MarkTrackerOpenState(SkillsWindow.SkillsTrackerMode == 1, true)
	local nowUptime = GetUptimeSec()
	if nowUptime < 15.0 then
		WriteTrackerTrace(string.format("TRK_USER_TOGGLE|open=%s|uptime=%.2f", tostring(SkillsWindow.SkillsTrackerMode == 1), nowUptime))
	end
	if PaperdollWindow and PaperdollWindow.RefreshSkillsWindow then
		PaperdollWindow.RefreshSkillsWindow()
	end
end

-- [BUG-473] Dedicated handler for SystemData.Events.TOGGLE_SKILLS_TRACKER_WINDOW:
-- Prevents UOSA.exe's <OpenWindows> restore toggle (fired 2-3s after login) from closing
-- an already-restored SkillsTrackerWindow and overwriting ShowTracker=false.
function SkillsWindow.OnToggleSkillsTrackerEvent()
	if Interface and Interface.IsShuttingDown then return end
	local now = GetUptimeSec()
	local inBootGuard = (now < 6.0)
		or (not charSettingsSynced)
		or (SkillsWindow._AutoRestoredAt ~= nil and (now - SkillsWindow._AutoRestoredAt) < 6.0)

	if inBootGuard then
		local isVis = DoesWindowNameExist("SkillsTrackerWindow") and (WindowGetShowing("SkillsTrackerWindow") == true)
		if isVis then
			WriteTrackerTrace(string.format("TRK_TOGGLE_IGNORED|reason=boot_dup|uptime=%.2f", now))
			return
		end
		local showTrk = false
		if Artemis and Artemis.DataStore and Artemis.DataStore.LoadBoolean then
			showTrk = Artemis.DataStore.LoadBoolean("ShowTracker", false)
		elseif Interface and Interface.LoadBoolean then
			showTrk = Interface.LoadBoolean("ShowTracker", false)
		end
		if showTrk == true and not SkillsWindow._UserToggledTracker then
			SkillsWindow.TryRestoreTracker("engine_toggle")
		else
			WriteTrackerTrace(string.format("TRK_TOGGLE_IGNORED|reason=boot_saved_false|uptime=%.2f", now))
		end
		return
	end

	SkillsWindow.SkillsTrackerToggleLButtonUp()
end

function SkillsWindow.SkillsLockLButtonUp()
	if not SkillsWindow.LockAll and not SkillsWindow.DownAll then
		AcquireSkillData()
		SkillsWindow.CurrentIndex = 1
		SkillsWindow.LockAll = true
	end
end

function SkillsWindow.SkillsDownLButtonUp()
	if not SkillsWindow.LockAll and not SkillsWindow.DownAll then
		AcquireSkillData()
		SkillsWindow.CurrentIndex = 1
		SkillsWindow.DownAll = true
	end
end

function SkillsWindow.LockSkills()
	if not SkillsWindow.LockAll then return end
	if SkillsWindow.CurrentIndex > 0 and SkillsWindow.CurrentIndex <= TOTAL_CSV_SKILLS then
		local row = WindowData and WindowData.SkillsCSV and WindowData.SkillsCSV[SkillsWindow.CurrentIndex]
		if row and row.ServerId ~= nil then
			ApplySkillButtonState(row.ServerId, 2)
		end
		SkillsWindow.CurrentIndex = SkillsWindow.CurrentIndex + 1
	else
		SkillsWindow.CurrentIndex = -1
		SkillsWindow.LockAll = false
		if PaperdollWindow and PaperdollWindow.RefreshSkillsWindow then
			PaperdollWindow.RefreshSkillsWindow()
		end
		if DoesWindowNameExist("SkillsTrackerWindow") and SkillsTracker and SkillsTracker.Update then
			SkillsTracker.Update()
		end
	end
end

function SkillsWindow.DownSkills()
	if not SkillsWindow.DownAll then return end
	if SkillsWindow.CurrentIndex > 0 and SkillsWindow.CurrentIndex <= TOTAL_CSV_SKILLS then
		local row = WindowData and WindowData.SkillsCSV and WindowData.SkillsCSV[SkillsWindow.CurrentIndex]
		if row and row.ServerId ~= nil then
			ApplySkillButtonState(row.ServerId, 1)
		end
		SkillsWindow.CurrentIndex = SkillsWindow.CurrentIndex + 1
	else
		SkillsWindow.CurrentIndex = -1
		SkillsWindow.DownAll = false
		if PaperdollWindow and PaperdollWindow.RefreshSkillsWindow then
			PaperdollWindow.RefreshSkillsWindow()
		end
		if DoesWindowNameExist("SkillsTrackerWindow") and SkillsTracker and SkillsTracker.Update then
			SkillsTracker.Update()
		end
	end
end

function SkillsWindow.ContextMenuCallback(returnCode, param)
	if param == nil then return end
	local custom = (SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.CustomSkills) or {}

	if returnCode == SkillsWindow.ContextReturnCodes.REMOVE_CUSTOM then
		local newList = {}
		for _, item in ipairs(custom) do
			if item ~= param then
				table.insert(newList, item)
			end
		end
		SystemData.Settings.Interface.CustomSkills = newList
		if DoesWindowNameExist("SkillsTrackerWindow") and SkillsTracker and SkillsTracker.Update then
			SkillsTracker.Update()
		end
		if PaperdollWindow and PaperdollWindow.RefreshSkillsWindow then
			PaperdollWindow.RefreshSkillsWindow()
		end

	elseif returnCode == SkillsWindow.ContextReturnCodes.ADD_TO_CUSTOM then
		local found = false
		for _, item in ipairs(custom) do
			if item == param then
				found = true
				break
			end
		end
		if not found then
			table.insert(custom, param)
			SystemData.Settings.Interface.CustomSkills = custom
		end
		if DoesWindowNameExist("SkillsTrackerWindow") and SkillsTracker and SkillsTracker.Update then
			SkillsTracker.Update()
		end
		if PaperdollWindow and PaperdollWindow.RefreshSkillsWindow then
			PaperdollWindow.RefreshSkillsWindow()
		end

	elseif returnCode == "ClearAutolock" then
		SkillsWindow.SkillTargetVals[param] = nil
		if Interface and Interface.DeleteSetting then
			Interface.DeleteSetting("SkillTargetVals_" .. tostring(param))
		end
		if DoesWindowNameExist("SkillsTrackerWindow") and SkillsTracker and SkillsTracker.Update then
			SkillsTracker.Update()
		end
		if PaperdollWindow and PaperdollWindow.RefreshSkillsWindow then
			PaperdollWindow.RefreshSkillsWindow()
		end

	elseif returnCode == "SetAutolock" then
		AcquireSkillData()
		local row = WindowData and WindowData.SkillsCSV and WindowData.SkillsCSV[param]
		if not row then return end
		local sid = row.ServerId
		local maxCap = ((WindowData.SkillDynamicData and WindowData.SkillDynamicData[sid] and tonumber(WindowData.SkillDynamicData[sid].SkillCap)) or 1000) / 10
		local rdata = {
			title        = GetStringFromTid(row.NameTid),
			subtitle     = ReplaceTokens(GetStringFromTid(1154798), { towstring(0), towstring(maxCap) }),
			callfunction = SkillsWindow.SetAutoLock,
			min          = 0,
			max          = maxCap,
			id           = param,
		}
		if RenameWindow and RenameWindow.Create then
			RenameWindow.Create(rdata)
		end
	end
end

function SkillsWindow.SetAutoLock(id, value, max, min)
	local num = tonumber(value)
	if num == nil then return end
	if min and num < min then num = min end
	if max and num > max then num = max end

	local tenths = math.floor(num * 10 + 0.5)
	SkillsWindow.SkillTargetVals[id] = tenths
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("SkillTargetVals_" .. tostring(id), tenths)
	end

	local row = WindowData and WindowData.SkillsCSV and WindowData.SkillsCSV[id]
	if row and row.ServerId ~= nil and WindowData.SkillDynamicData and WindowData.SkillDynamicData[row.ServerId] then
		local realTenths = tonumber(WindowData.SkillDynamicData[row.ServerId].RealSkillValue) or 0
		if realTenths > tenths then
			ApplySkillButtonState(row.ServerId, 1)
		elseif realTenths == tenths then
			ApplySkillButtonState(row.ServerId, 2)
		else
			ApplySkillButtonState(row.ServerId, 0)
		end
	end

	if DoesWindowNameExist("SkillsTrackerWindow") and SkillsTracker and SkillsTracker.Update then
		SkillsTracker.Update()
	end
	if PaperdollWindow and PaperdollWindow.RefreshSkillsWindow then
		PaperdollWindow.RefreshSkillsWindow()
	end
end

function SkillsWindow.Shutdown()
	SkillsWindow.LockAll = false
	SkillsWindow.DownAll = false
	SkillsWindow.CurrentIndex = -1
	SkillsWindow.SessionGains = {}
	oldSkillValues     = {}
	hasSkillValues     = false
	initialized        = false
	initTimestamp                    = nil
	charSettingsSynced               = false
	SkillsWindow._CharSettingsSynced = false
	SkillsWindow._UserToggledTracker = false
	if SkillsWindow._FlushTrackerTimerId and Artemis and Artemis.Scheduler and Artemis.Scheduler.CancelAfter then
		Artemis.Scheduler.CancelAfter(SkillsWindow._FlushTrackerTimerId)
	end
	if SkillsWindow._RestoreTrackerTimerId and Artemis and Artemis.Scheduler and Artemis.Scheduler.CancelAfter then
		Artemis.Scheduler.CancelAfter(SkillsWindow._RestoreTrackerTimerId)
	end
	SkillsWindow._FlushTrackerSeq       = nil
	SkillsWindow._FlushTrackerTimerId   = nil
	SkillsWindow._RestoreTrackerTimerId = nil
	SkillsWindow._TrkRestoreLoggedOk    = false
	SkillsWindow._AutoRestoredAt        = nil
	ResetStatTracker(true)
	if SystemData and SystemData.Events and SystemData.Events.TOGGLE_SKILLS_TRACKER_WINDOW then
		pcall(WindowUnregisterEventHandler, "Root", SystemData.Events.TOGGLE_SKILLS_TRACKER_WINDOW)
	end
	if WindowData and WindowData.SkillDynamicData and WindowData.SkillDynamicData.Event then
		pcall(WindowUnregisterEventHandler, "Root", WindowData.SkillDynamicData.Event)
	end
	if Artemis and Artemis.DataStore and Artemis.DataStore.ReleaseOwner then
		Artemis.DataStore:ReleaseOwner("SkillsWindow")
	end
end
