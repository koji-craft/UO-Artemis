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

local oldSkillValues     = {}
local hasSkillValues     = false
local serverToCsvIndex   = {}
local titleCacheByTier   = {}
local titleCacheLangType = nil
local initialized        = false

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

local function NotifyChatSkillChange(tid, skillServerId, csvIdx, diffTenths, newTenths)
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
	if PrintWStringToChatWindow and SystemData and SystemData.ChatLogFilters then
		PrintWStringToChatWindow(text, SystemData.ChatLogFilters.SYSTEM)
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
function SkillsWindow.LoadSavedSettings()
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

	-- Restore SkillsTracker open state
	local showTrk = false
	if Artemis and Artemis.DataStore and Artemis.DataStore.LoadBoolean then
		showTrk = Artemis.DataStore.LoadBoolean("ShowTracker", false)
	elseif Interface and Interface.LoadBoolean then
		showTrk = Interface.LoadBoolean("ShowTracker", false)
	end
	SkillsWindow.SkillsTrackerMode = showTrk and 1 or 0
	if showTrk and not DoesWindowNameExist("SkillsTrackerWindow") then
		pcall(CreateWindow, "SkillsTrackerWindow", true)
	end
end

function SkillsWindow.Initialize()
	if initialized then return end
	initialized = true

	AcquireSkillData()
	SkillsWindow.SaveCurrentSkillValues()
	SkillsWindow.LoadSavedSettings()

	if SystemData and SystemData.Events and SystemData.Events.TOGGLE_SKILLS_TRACKER_WINDOW then
		WindowRegisterEventHandler("Root", SystemData.Events.TOGGLE_SKILLS_TRACKER_WINDOW, "SkillsWindow.SkillsTrackerToggleLButtonUp")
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
	if not hasSkillValues then
		SkillsWindow.SaveCurrentSkillValues()
	end
	SkillsWindow.LoadSavedSettings()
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

	SkillsWindow.SessionGains[serverId] = (SkillsWindow.SessionGains[serverId] or 0) + (newVal - oldVal)
	if newVal < oldVal then
		NotifyChatSkillChange(TID_SKILLDECREASE_TOK, serverId, csvIdx, oldVal - newVal, newVal)
	else
		NotifyChatSkillChange(TID_SKILLINCREASE_TOK, serverId, csvIdx, newVal - oldVal, newVal)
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

function SkillsWindow.SkillsTrackerToggleLButtonUp()
	if SkillsWindow.SkillsTrackerMode == 0 and not DoesWindowNameExist("SkillsTrackerWindow") then
		SkillsWindow.SkillsTrackerMode = 1
		CreateWindow("SkillsTrackerWindow", true)
	else
		SkillsWindow.SkillsTrackerMode = 0
		if DoesWindowNameExist("SkillsTrackerWindow") then
			DestroyWindow("SkillsTrackerWindow")
		end
	end
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean("ShowTracker", SkillsWindow.SkillsTrackerMode == 1)
	end
	if PaperdollWindow and PaperdollWindow.RefreshSkillsWindow then
		PaperdollWindow.RefreshSkillsWindow()
	end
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
