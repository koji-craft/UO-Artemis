----------------------------------------------------------------
-- Artemis Centralized WindowData Manager & Auto-GC
-- File: Core/DataStore.lua
--
-- Solves UOSA.exe's 32-bit 2GB memory leak problem at the root:
-- 1. Centralizes all RegisterWindowData / UnregisterWindowData calls
-- 2. Tracks last-access timestamps (TTL) and pinned references
-- 3. Automatically garbage-collects stale MobileStatus, MobileName,
--    and ObjectInfo entries every 500ms
-- 4. Provides nil-safe, patch-resilient data getters
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.DataStore = Artemis.DataStore or {}

local DS = Artemis.DataStore
DS.Managed = DS.Managed or {
	MobileStatus = {}, -- [mobileId] = { lastUsed = t, pinned = false }
	MobileName   = {}, -- [mobileId] = { lastUsed = t, pinned = false }
	ObjectInfo   = {}, -- [objectId] = { lastUsed = t, pinned = false }
}
DS.PlayerStatusRegistered   = false
DS.PlayerLocationRegistered = false

----------------------------------------------------------------
-- 1. Initialize Core Player Subscriptions
----------------------------------------------------------------
function DS.Initialize()
	if not WindowData then return end

	if WindowData.PlayerStatus and not DS.PlayerStatusRegistered then
		RegisterWindowData(WindowData.PlayerStatus.Type, 0)
		DS.PlayerStatusRegistered = true
	end

	if WindowData.PlayerLocation and not DS.PlayerLocationRegistered then
		RegisterWindowData(WindowData.PlayerLocation.Type, 0)
		DS.PlayerLocationRegistered = true
	end

	-- Register automatic GC on the 500ms SlowTick
	if Artemis.Scheduler then
		Artemis.Scheduler.Register("DataStoreGC", "slow", DS.RunGarbageCollection)
	end
end

function DS.Shutdown()
	-- Cleanly unregister all managed dynamic entries on UI reload/shutdown
	for id, _ in pairs(DS.Managed.MobileStatus) do
		if WindowData and WindowData.MobileStatus then
			pcall(UnregisterWindowData, WindowData.MobileStatus.Type, id)
		end
	end
	for id, _ in pairs(DS.Managed.MobileName) do
		if WindowData and WindowData.MobileName then
			pcall(UnregisterWindowData, WindowData.MobileName.Type, id)
		end
	end
	for id, _ in pairs(DS.Managed.ObjectInfo) do
		if WindowData and WindowData.ObjectInfo then
			pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, id)
		end
	end
	DS.Managed.MobileStatus = {}
	DS.Managed.MobileName   = {}
	DS.Managed.ObjectInfo   = {}
end

----------------------------------------------------------------
-- 2. Nil-Safe Data Accessors (Patch-Resilient)
----------------------------------------------------------------
function DS.Now()
	return (Artemis.Scheduler and Artemis.Scheduler.TotalTime) or 0
end

function DS.GetPlayerId()
	if WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId then
		return tonumber(WindowData.PlayerStatus.PlayerId) or 0
	end
	return 0
end

function DS.GetPlayerStatus()
	local ps = (WindowData and WindowData.PlayerStatus) or {}
	return {
		playerId     = tonumber(ps.PlayerId) or 0,
		curHealth    = tonumber(ps.CurrentHealth) or 0,
		maxHealth    = math.max(1, tonumber(ps.MaxHealth) or 1),
		curMana      = tonumber(ps.CurrentMana) or 0,
		maxMana      = math.max(1, tonumber(ps.MaxMana) or 1),
		curStamina   = tonumber(ps.CurrentStamina) or 0,
		maxStamina   = math.max(1, tonumber(ps.MaxStamina) or 1),
		inWarMode    = (ps.InWarMode == true),
		weight       = tonumber(ps.Weight) or 0,
		maxWeight    = math.max(1, tonumber(ps.MaxWeight) or 1),
		gold         = tonumber(ps.Gold) or 0,
		followers    = tonumber(ps.Followers) or 0,
		maxFollowers = tonumber(ps.MaxFollowers) or 5,
		statCap      = tonumber(ps.StatCap) or 0,
		luck         = tonumber(ps.Luck) or 0,
		tithing      = tonumber(ps.TithingPoints) or 0,
		visualRange  = tonumber(ps.VisualRange) or 18,
	}
end

function DS.GetMobileStatus(mobileId, pin)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 or not WindowData or not WindowData.MobileStatus then
		return nil
	end
	local now = DS.Now()
	local entry = DS.Managed.MobileStatus[mobileId]
	if not entry then
		if not WindowData.MobileStatus[mobileId] then
			RegisterWindowData(WindowData.MobileStatus.Type, mobileId)
		end
		entry = { lastUsed = now, pinned = (pin == true) }
		DS.Managed.MobileStatus[mobileId] = entry
	else
		entry.lastUsed = now
		if pin ~= nil then entry.pinned = (pin == true) end
	end
	return WindowData.MobileStatus[mobileId]
end

function DS.GetMobileName(mobileId, pin)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 or not WindowData or not WindowData.MobileName then
		return nil
	end
	local now = DS.Now()
	local entry = DS.Managed.MobileName[mobileId]
	if not entry then
		if not WindowData.MobileName[mobileId] then
			RegisterWindowData(WindowData.MobileName.Type, mobileId)
		end
		entry = { lastUsed = now, pinned = (pin == true) }
		DS.Managed.MobileName[mobileId] = entry
	else
		entry.lastUsed = now
		if pin ~= nil then entry.pinned = (pin == true) end
	end
	return WindowData.MobileName[mobileId]
end

function DS.GetObjectInfo(objectId, pin)
	objectId = tonumber(objectId) or 0
	if objectId <= 0 or not WindowData or not WindowData.ObjectInfo then
		return nil
	end
	local now = DS.Now()
	local entry = DS.Managed.ObjectInfo[objectId]
	if not entry then
		if not WindowData.ObjectInfo[objectId] then
			RegisterWindowData(WindowData.ObjectInfo.Type, objectId)
		end
		entry = { lastUsed = now, pinned = (pin == true) }
		DS.Managed.ObjectInfo[objectId] = entry
	else
		entry.lastUsed = now
		if pin ~= nil then entry.pinned = (pin == true) end
	end
	return WindowData.ObjectInfo[objectId]
end

----------------------------------------------------------------
-- 3. Automatic TTL & Orphan Garbage Collection (Runs every 500ms)
----------------------------------------------------------------
DS.OrphanSeenAt     = DS.OrphanSeenAt     or {}
DS.LastOrphanScanAt = DS.LastOrphanScanAt or 0

function DS.BuildActiveObjectInfoCategories()
	local bagSet   = {}
	local equipSet = {}
	local otherSet = {}

	if ContainerWindow then
		if ContainerWindow.OpenContainers then
			for cid, _ in pairs(ContainerWindow.OpenContainers) do
				local ncid = tonumber(cid) or 0
				if ncid > 0 then bagSet[ncid] = true end
			end
		end
		if ContainerWindow.RegisteredItems then
			for cid, items in pairs(ContainerWindow.RegisteredItems) do
				if (not ContainerWindow.OpenContainers or ContainerWindow.OpenContainers[cid]) and type(items) == "table" then
					for oid, _ in pairs(items) do
						local noid = tonumber(oid) or 0
						if noid > 0 then bagSet[noid] = true end
					end
				end
			end
		end
	end

	if PaperdollWindow and PaperdollWindow.RegisteredSlotObjects then
		for _, slots in pairs(PaperdollWindow.RegisteredSlotObjects) do
			if type(slots) == "table" then
				for _, eqId in pairs(slots) do
					local neq = tonumber(eqId) or 0
					if neq > 0 then equipSet[neq] = true end
				end
			else
				local neq = tonumber(slots) or 0
				if neq > 0 then equipSet[neq] = true end
			end
		end
	end

	if DragWindow and DragWindow.CurrentItem and DragWindow.CurrentItem.itemId then
		local did = tonumber(DragWindow.CurrentItem.itemId) or 0
		if did > 0 then otherSet[did] = true end
	end
	if TargetWindow and TargetWindow.HasTarget and TargetWindow.TargetId then
		local tid = tonumber(TargetWindow.TargetId) or 0
		if tid > 0 then otherSet[tid] = true end
	end
	if HotbarSystem then
		if HotbarSystem.ObjectSlots then
			for oid, _ in pairs(HotbarSystem.ObjectSlots) do
				local noid = tonumber(oid) or 0
				if noid > 0 then otherSet[noid] = true end
			end
		end
		if HotbarSystem.RegisteredObjects then
			for _, oid in pairs(HotbarSystem.RegisteredObjects) do
				local noid = tonumber(oid) or 0
				if noid > 0 then otherSet[noid] = true end
			end
		end
	end
	if ActionEditWindow then
		local resId = tonumber(ActionEditWindow.ResourceRegisteredObject) or 0
		if resId > 0 then otherSet[resId] = true end
		if ActionEditWindow.Equip and type(ActionEditWindow.Equip.RegisteredObjects) == "table" then
			for _, oid in pairs(ActionEditWindow.Equip.RegisteredObjects) do
				local noid = tonumber(oid) or 0
				if noid > 0 then otherSet[noid] = true end
			end
		end
	end

	return bagSet, equipSet, otherSet
end

function DS.BuildActiveObjectInfoSet()
	local bagSet, equipSet, otherSet = DS.BuildActiveObjectInfoCategories()
	local active = {}
	for k, _ in pairs(bagSet)   do active[k] = true end
	for k, _ in pairs(equipSet) do active[k] = true end
	for k, _ in pairs(otherSet) do active[k] = true end
	return active
end

function DS.ForceReleaseObjectInfo(id)
	if not WindowData or not WindowData.ObjectInfo or not UnregisterWindowData then
		return
	end
	for _ = 1, 6 do
		if WindowData.ObjectInfo[id] == nil then
			break
		end
		pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, id)
	end
	WindowData.ObjectInfo[id] = nil
end

function DS.RunGarbageCollection(forceSweepOrphans)
	local cfg = (Artemis.Config and Artemis.Config.Memory) or {}
	if cfg.EnableAutoGC == false and not forceSweepOrphans then
		return
	end
	local now = DS.Now()
	local playerId  = DS.GetPlayerId()
	local statusTTL = cfg.MobileStatusTTL or 30.0
	local nameTTL   = cfg.MobileNameTTL   or 45.0
	local objTTL    = cfg.ObjectInfoTTL   or 25.0

	-- 1. Sweep stale MobileStatus
	for id, meta in pairs(DS.Managed.MobileStatus) do
		if id ~= playerId and not meta.pinned and (forceSweepOrphans or (now - meta.lastUsed) > statusTTL) then
			if not (TargetWindow and TargetWindow.HasTarget and TargetWindow.TargetId == id)
				and not (MobileHealthBar and MobileHealthBar.hasWindow and MobileHealthBar.hasWindow[id])
				and not (OverheadText and OverheadText.NeedsMobileStatus and OverheadText.NeedsMobileStatus(id)) then
				if WindowData and WindowData.MobileStatus then
					pcall(UnregisterWindowData, WindowData.MobileStatus.Type, id)
					WindowData.MobileStatus[id] = nil
				end
				DS.Managed.MobileStatus[id] = nil
			end
		end
	end

	-- 2. Sweep stale MobileName
	for id, meta in pairs(DS.Managed.MobileName) do
		if id ~= playerId and not meta.pinned and (forceSweepOrphans or (now - meta.lastUsed) > nameTTL) then
			if not (TargetWindow and TargetWindow.HasTarget and TargetWindow.TargetId == id)
				and not (MobileHealthBar and MobileHealthBar.hasWindow and MobileHealthBar.hasWindow[id])
				and not (OverheadText and OverheadText.ActiveIdList and OverheadText.ActiveIdList[id]) then
				if WindowData and WindowData.MobileName then
					pcall(UnregisterWindowData, WindowData.MobileName.Type, id)
					WindowData.MobileName[id] = nil
				end
				DS.Managed.MobileName[id] = nil
			end
		end
	end

	-- 3. Sweep stale Managed ObjectInfo + Orphan ObjectInfo
	local needOrphanScan = (forceSweepOrphans == true) or ((now - (DS.LastOrphanScanAt or 0)) >= 10.0)
	local activeSet = nil
	if next(DS.Managed.ObjectInfo) ~= nil or needOrphanScan then
		activeSet = DS.BuildActiveObjectInfoSet()
	end

	for id, meta in pairs(DS.Managed.ObjectInfo) do
		if not meta.pinned and (forceSweepOrphans or (now - meta.lastUsed) > objTTL) then
			if not (activeSet and activeSet[id]) then
				DS.ForceReleaseObjectInfo(id)
			end
			DS.Managed.ObjectInfo[id] = nil
			DS.OrphanSeenAt[id] = nil
		end
	end

	if needOrphanScan and WindowData and type(WindowData.ObjectInfo) == "table" then
		DS.LastOrphanScanAt = now
		local toRelease = {}
		for k, _ in pairs(WindowData.ObjectInfo) do
			if type(k) == "number" and k > 0 then
				if (activeSet and activeSet[k]) or DS.Managed.ObjectInfo[k] then
					DS.OrphanSeenAt[k] = nil
				elseif forceSweepOrphans then
					toRelease[#toRelease + 1] = k
				else
					local firstSeen = DS.OrphanSeenAt[k]
					if not firstSeen then
						DS.OrphanSeenAt[k] = now
					elseif (now - firstSeen) >= objTTL then
						toRelease[#toRelease + 1] = k
					end
				end
			end
		end
		for i = 1, #toRelease do
			local oid = toRelease[i]
			DS.OrphanSeenAt[oid] = nil
			DS.ForceReleaseObjectInfo(oid)
		end
		for k, _ in pairs(DS.OrphanSeenAt) do
			if WindowData.ObjectInfo[k] == nil then
				DS.OrphanSeenAt[k] = nil
			end
		end
	end
end

----------------------------------------------------------------
-- 4. Memory & WindowData Diagnostics
----------------------------------------------------------------
local function CountTableEntries(tbl)
	if type(tbl) ~= "table" then return 0 end
	local n = 0
	for k, _ in pairs(tbl) do
		if type(k) == "number" then
			n = n + 1
		end
	end
	return n
end

function DS.GetDiagnostics()
	local managedCount = 0
	for _ in pairs(DS.Managed.MobileStatus) do managedCount = managedCount + 1 end
	for _ in pairs(DS.Managed.MobileName)   do managedCount = managedCount + 1 end
	for _ in pairs(DS.Managed.ObjectInfo)   do managedCount = managedCount + 1 end

	local totalObj = 0
	local bagObj   = 0
	local equipObj = 0
	local otherObj = 0
	if WindowData and type(WindowData.ObjectInfo) == "table" then
		local bagSet, equipSet, otherSet = DS.BuildActiveObjectInfoCategories()
		for k, _ in pairs(WindowData.ObjectInfo) do
			if type(k) == "number" then
				totalObj = totalObj + 1
				if bagSet[k] then
					bagObj = bagObj + 1
				elseif equipSet[k] then
					equipObj = equipObj + 1
				elseif otherSet[k] then
					otherObj = otherObj + 1
				end
			end
		end
	end
	local activeObj = bagObj + equipObj + otherObj

	return {
		mobileStatus          = CountTableEntries(WindowData and WindowData.MobileStatus),
		mobileNames           = CountTableEntries(WindowData and WindowData.MobileName),
		objectInfo            = totalObj,
		activeObjectInfo      = activeObj,
		bagObjectInfo         = bagObj,
		equipObjectInfo       = equipObj,
		otherActiveObjectInfo = otherObj,
		transientObjectInfo   = math.max(0, totalObj - activeObj),
		itemProps             = CountTableEntries(WindowData and WindowData.ItemProperties),
		managedCount          = managedCount,
	}
end

----------------------------------------------------------------
-- 5. Persistent UIVariables Storage (Cross-UI Compatible, O(1) Indexed)
----------------------------------------------------------------
local function GetUIVars()
	if SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.UIVariables then
		return SystemData.Settings.Interface.UIVariables
	end
	return nil
end

DS._VarIndex = DS._VarIndex or { varsRef = nil }

function DS.InvalidateVarIndex(slotName)
	if not DS._VarIndex then
		DS._VarIndex = { varsRef = nil }
		return
	end
	if slotName then
		DS._VarIndex[slotName] = nil
	else
		DS._VarIndex = { varsRef = nil }
	end
end

local function RebuildSlotIndex(namesArr)
	local n = #namesArr
	local map = {}
	for i = 1, n do
		local k = namesArr[i]
		if k ~= nil and map[k] == nil then
			map[k] = i
		end
	end
	return {
		arr   = namesArr,
		len   = n,
		first = namesArr[1],
		last  = namesArr[n],
		map   = map,
	}
end

local function FindVarIndex(vars, slotName, namesArr, key)
	if not namesArr then return nil, nil end
	if DS._VarIndex.varsRef ~= vars then
		DS._VarIndex = { varsRef = vars }
	end
	local slot = DS._VarIndex[slotName]
	local n = #namesArr
	if not slot or slot.arr ~= namesArr or slot.len ~= n or slot.first ~= namesArr[1] or slot.last ~= namesArr[n] then
		slot = RebuildSlotIndex(namesArr)
		DS._VarIndex[slotName] = slot
	end
	local idx = slot.map[key]
	if idx ~= nil then
		if namesArr[idx] == key then
			return idx, slot
		end
		-- Self-heal if external code mutated the array in-place without changing length
		slot = RebuildSlotIndex(namesArr)
		DS._VarIndex[slotName] = slot
		return slot.map[key], slot
	end
	return nil, slot
end

local function RecordAppendedIndex(slot, key, newIdx)
	if not slot then return end
	if slot.map[key] == nil then
		slot.map[key] = newIdx
	end
	slot.len = newIdx
	if newIdx == 1 then
		slot.first = key
	end
	slot.last = key
end

function DS.SaveBoolean(name, value)
	local vars = GetUIVars()
	if not vars or type(name) ~= "string" then return false end
	vars.BoolNames  = vars.BoolNames  or {}
	vars.BoolValues = vars.BoolValues or {}
	local bVal = (value == true)
	local idx, slot = FindVarIndex(vars, "Bool", vars.BoolNames, name)
	if idx then
		vars.BoolValues[idx] = bVal
		return true
	end
	local newIdx = #vars.BoolNames + 1
	vars.BoolNames[newIdx]  = name
	vars.BoolValues[newIdx] = bVal
	RecordAppendedIndex(slot, name, newIdx)
	return true
end

function DS.LoadBoolean(name, defaultValue)
	local vars = GetUIVars()
	if not vars or not vars.BoolNames or type(name) ~= "string" then
		return defaultValue
	end
	local idx = FindVarIndex(vars, "Bool", vars.BoolNames, name)
	if idx then
		return vars.BoolValues[idx]
	end
	return defaultValue
end

function DS.SaveNumber(name, value)
	local vars = GetUIVars()
	local numVal = tonumber(value)
	if not vars or type(name) ~= "string" or not numVal then return false end
	vars.NumberNames  = vars.NumberNames  or {}
	vars.NumberValues = vars.NumberValues or {}
	local idx, slot = FindVarIndex(vars, "Number", vars.NumberNames, name)
	if idx then
		vars.NumberValues[idx] = numVal
		return true
	end
	local newIdx = #vars.NumberNames + 1
	vars.NumberNames[newIdx]  = name
	vars.NumberValues[newIdx] = numVal
	RecordAppendedIndex(slot, name, newIdx)
	return true
end

function DS.LoadNumber(name, defaultValue)
	local vars = GetUIVars()
	if not vars or not vars.NumberNames or type(name) ~= "string" then
		return defaultValue
	end
	local idx = FindVarIndex(vars, "Number", vars.NumberNames, name)
	if idx then
		return vars.NumberValues[idx]
	end
	return defaultValue
end

function DS.SaveString(name, value)
	local vars = GetUIVars()
	if not vars or type(name) ~= "string" then return false end
	local strVal = tostring(value or "")
	if strVal == "" or strVal == "__EMPTY__" then
		DS.DeleteSetting(name)
		return true
	end
	strVal = string.gsub(strVal, "[%z\1-\8\11\12\14-\31\127-\255]", "")
	if string.len(strVal) > 120 then
		strVal = string.sub(strVal, 1, 120)
	end
	if strVal == "" then
		DS.DeleteSetting(name)
		return true
	end
	vars.StringNames  = vars.StringNames  or {}
	vars.StringValues = vars.StringValues or {}
	local idx, slot = FindVarIndex(vars, "String", vars.StringNames, name)
	if idx then
		vars.StringValues[idx] = strVal
		return true
	end
	local newIdx = #vars.StringNames + 1
	vars.StringNames[newIdx]  = name
	vars.StringValues[newIdx] = strVal
	RecordAppendedIndex(slot, name, newIdx)
	return true
end

function DS.LoadString(name, defaultValue)
	local vars = GetUIVars()
	if not vars or not vars.StringNames or type(name) ~= "string" then
		return defaultValue
	end
	local idx = FindVarIndex(vars, "String", vars.StringNames, name)
	if idx then
		return vars.StringValues[idx]
	end
	return defaultValue
end

function DS.SanitizeWStringForXml(wstr, maxLen)
	if type(wstr) ~= "wstring" then
		if type(wstr) == "string" then
			wstr = Artemis.W(wstr)
		else
			return L""
		end
	end
	maxLen = maxLen or 64
	if wstring.len(wstr) > maxLen then
		wstr = wstring.sub(wstr, 1, maxLen)
	end
	return wstr
end

function DS.DeleteSetting(settingName)
	local vars = GetUIVars()
	if not vars or type(settingName) ~= "string" then return end

	if vars.BoolNames and vars.BoolValues and FindVarIndex(vars, "Bool", vars.BoolNames, settingName) ~= nil then
		for i = #vars.BoolNames, 1, -1 do
			if vars.BoolNames[i] == settingName then
				table.remove(vars.BoolNames, i)
				table.remove(vars.BoolValues, i)
			end
		end
		DS.InvalidateVarIndex("Bool")
	end
	if vars.NumberNames and vars.NumberValues and FindVarIndex(vars, "Number", vars.NumberNames, settingName) ~= nil then
		for i = #vars.NumberNames, 1, -1 do
			if vars.NumberNames[i] == settingName then
				table.remove(vars.NumberNames, i)
				table.remove(vars.NumberValues, i)
			end
		end
		DS.InvalidateVarIndex("Number")
	end
	if vars.ColorNames and vars.ColorRedValues and vars.ColorGreenValues and vars.ColorBlueValues and vars.ColorAlphaValues
		and FindVarIndex(vars, "Color", vars.ColorNames, settingName) ~= nil then
		for i = #vars.ColorNames, 1, -1 do
			if vars.ColorNames[i] == settingName then
				table.remove(vars.ColorNames, i)
				table.remove(vars.ColorRedValues, i)
				table.remove(vars.ColorGreenValues, i)
				table.remove(vars.ColorBlueValues, i)
				table.remove(vars.ColorAlphaValues, i)
			end
		end
		DS.InvalidateVarIndex("Color")
	end
	if vars.StringNames and vars.StringValues and FindVarIndex(vars, "String", vars.StringNames, settingName) ~= nil then
		for i = #vars.StringNames, 1, -1 do
			if vars.StringNames[i] == settingName then
				table.remove(vars.StringNames, i)
				table.remove(vars.StringValues, i)
			end
		end
		DS.InvalidateVarIndex("String")
	end
	if vars.WStringNames and vars.WStringValues and FindVarIndex(vars, "WString", vars.WStringNames, settingName) ~= nil then
		for i = #vars.WStringNames, 1, -1 do
			if vars.WStringNames[i] == settingName then
				table.remove(vars.WStringNames, i)
				table.remove(vars.WStringValues, i)
			end
		end
		DS.InvalidateVarIndex("WString")
	end
end

function DS.SaveWString(settingName, settingValue)
	local vars = GetUIVars()
	if not vars or type(settingName) ~= "string" then return false end
	local safeValue = DS.SanitizeWStringForXml(settingValue, 32)
	if safeValue == L"" or safeValue == L"__EMPTY__" then
		DS.DeleteSetting(settingName)
		return true
	end
	vars.WStringNames  = vars.WStringNames  or {}
	vars.WStringValues = vars.WStringValues or {}
	local idx, slot = FindVarIndex(vars, "WString", vars.WStringNames, settingName)
	if idx then
		vars.WStringValues[idx] = safeValue
		return true
	end
	local newIdx = #vars.WStringNames + 1
	vars.WStringNames[newIdx]  = settingName
	vars.WStringValues[newIdx] = safeValue
	RecordAppendedIndex(slot, settingName, newIdx)
	return true
end

function DS.LoadWString(settingName, defaultValue)
	local vars = GetUIVars()
	if not vars or not vars.WStringNames or type(settingName) ~= "string" then
		return defaultValue
	end
	local idx = FindVarIndex(vars, "WString", vars.WStringNames, settingName)
	if idx then
		local val = vars.WStringValues[idx]
		if val == L"__EMPTY__" then
			return L""
		end
		return val
	end
	return defaultValue
end

function DS.SaveColor(settingName, settingValue)
	local vars = GetUIVars()
	if not vars or type(settingName) ~= "string" or type(settingValue) ~= "table" then return false end
	local r = tonumber(settingValue.r) or 255
	local g = tonumber(settingValue.g) or 255
	local b = tonumber(settingValue.b) or 255
	local a = tonumber(settingValue.a) or 255
	vars.ColorNames       = vars.ColorNames       or {}
	vars.ColorRedValues   = vars.ColorRedValues   or {}
	vars.ColorGreenValues = vars.ColorGreenValues or {}
	vars.ColorBlueValues  = vars.ColorBlueValues  or {}
	vars.ColorAlphaValues = vars.ColorAlphaValues or {}
	local idx, slot = FindVarIndex(vars, "Color", vars.ColorNames, settingName)
	if idx then
		vars.ColorRedValues[idx]   = r
		vars.ColorGreenValues[idx] = g
		vars.ColorBlueValues[idx]  = b
		vars.ColorAlphaValues[idx] = a
		return true
	end
	local newIdx = #vars.ColorNames + 1
	vars.ColorNames[newIdx]       = settingName
	vars.ColorRedValues[newIdx]   = r
	vars.ColorGreenValues[newIdx] = g
	vars.ColorBlueValues[newIdx]  = b
	vars.ColorAlphaValues[newIdx] = a
	RecordAppendedIndex(slot, settingName, newIdx)
	return true
end

function DS.LoadColor(settingName, defaultValue)
	local vars = GetUIVars()
	if not vars or not vars.ColorNames or type(settingName) ~= "string" then
		return defaultValue
	end
	local idx = FindVarIndex(vars, "Color", vars.ColorNames, settingName)
	if idx then
		return {
			r = vars.ColorRedValues[idx],
			g = vars.ColorGreenValues[idx],
			b = vars.ColorBlueValues[idx],
			a = vars.ColorAlphaValues[idx],
		}
	end
	return defaultValue
end

Interface = Interface or {}
Interface.SaveBoolean           = DS.SaveBoolean
Interface.LoadBoolean           = DS.LoadBoolean
Interface.SaveNumber            = DS.SaveNumber
Interface.LoadNumber            = DS.LoadNumber
Interface.SaveString            = DS.SaveString
Interface.LoadString            = DS.LoadString
Interface.SaveWString           = DS.SaveWString
Interface.LoadWString           = DS.LoadWString
Interface.SaveColor             = DS.SaveColor
Interface.LoadColor             = DS.LoadColor
Interface.DeleteSetting         = DS.DeleteSetting
Interface.SanitizeWStringForXml = DS.SanitizeWStringForXml
Interface.GetMobileData         = function(mobileId, pin)
	return DS.GetMobileStatus(mobileId, pin)
end

----------------------------------------------------------------
-- 6. Module-Scoped Options & Settings Registry (Artemis.Settings)
--
-- Project Architecture Rule:
-- All user-configurable options in Artemis MUST be organized by Module ID
-- (e.g., "Container", "Paperdoll", "ChatLog", "Status", "Map", "ActionGate", "System")
-- so the unified Settings Menu and per-module context menus can inspect,
-- render, and toggle every option through a single standardized schema.
----------------------------------------------------------------
Artemis.Settings = Artemis.Settings or {}
local ST = Artemis.Settings

ST.Modules     = ST.Modules     or {} -- [moduleId] = { id, title, order, options = { ... }, byKey = { [key] = optDef } }
ST.ModuleOrder = ST.ModuleOrder or {} -- Ordered list of moduleIds
ST.Cache       = ST.Cache       or {} -- [moduleId] = { [key] = currentValue }

local function GetStorageKey(moduleId, key)
	return "Artemis_Opt_" .. tostring(moduleId) .. "_" .. tostring(key)
end

function ST.RegisterModule(moduleId, meta, optionsList)
	if type(moduleId) ~= "string" or moduleId == "" then return end
	meta = meta or {}

	local modEntry = ST.Modules[moduleId]
	if not modEntry then
		modEntry = {
			id      = moduleId,
			title   = meta.title or moduleId,
			order   = meta.order or (#ST.ModuleOrder + 1),
			options = {},
			byKey   = {},
		}
		ST.Modules[moduleId] = modEntry
		table.insert(ST.ModuleOrder, moduleId)
		table.sort(ST.ModuleOrder, function(a, b)
			local ma = ST.Modules[a]
			local mb = ST.Modules[b]
			return (ma and ma.order or 999) < (mb and mb.order or 999)
		end)
	else
		if meta.title then modEntry.title = meta.title end
		if meta.order then modEntry.order = meta.order end
	end

	ST.Cache[moduleId] = ST.Cache[moduleId] or {}

	if type(optionsList) == "table" then
		for _, opt in ipairs(optionsList) do
			if type(opt) == "table" and type(opt.key) == "string" then
				local def = {
					key       = opt.key,
					label     = opt.label or opt.key,
					shortDesc = opt.shortDesc,
					desc      = opt.desc or "",
					tooltip   = opt.tooltip,
					type      = opt.type or "boolean",
					default   = opt.default,
					choices   = opt.choices,
					onChange  = opt.onChange,
				}
				if not modEntry.byKey[opt.key] then
					table.insert(modEntry.options, def)
				else
					for idx, existing in ipairs(modEntry.options) do
						if existing.key == opt.key then
							modEntry.options[idx] = def
							break
						end
					end
				end
				modEntry.byKey[opt.key] = def
			end
		end
	end
end

function ST.Get(moduleId, key, fallbackDefault)
	if not moduleId or not key then return fallbackDefault end
	ST.Cache[moduleId] = ST.Cache[moduleId] or {}
	if ST.Cache[moduleId][key] ~= nil then
		return ST.Cache[moduleId][key]
	end

	local modEntry = ST.Modules[moduleId]
	local optDef   = modEntry and modEntry.byKey[key]
	local optType  = (optDef and optDef.type) or type(fallbackDefault)
	local defVal   = (optDef and optDef.default ~= nil) and optDef.default or fallbackDefault
	local sKey     = GetStorageKey(moduleId, key)

	local val
	if optType == "boolean" then
		val = DS.LoadBoolean(sKey, defVal == true)
	elseif optType == "number" then
		val = DS.LoadNumber(sKey, tonumber(defVal) or 0)
	else
		val = DS.LoadString(sKey, tostring(defVal or ""))
	end

	ST.Cache[moduleId][key] = val
	return val
end

function ST.Set(moduleId, key, value)
	if not moduleId or not key then return false end
	ST.Cache[moduleId] = ST.Cache[moduleId] or {}

	local modEntry = ST.Modules[moduleId]
	local optDef   = modEntry and modEntry.byKey[key]
	local optType  = (optDef and optDef.type) or type(value)
	local sKey     = GetStorageKey(moduleId, key)

	if optType == "boolean" then
		local bVal = (value == true)
		ST.Cache[moduleId][key] = bVal
		DS.SaveBoolean(sKey, bVal)
	elseif optType == "number" then
		local nVal = tonumber(value) or 0
		ST.Cache[moduleId][key] = nVal
		DS.SaveNumber(sKey, nVal)
	else
		local strVal = tostring(value or "")
		ST.Cache[moduleId][key] = strVal
		DS.SaveString(sKey, strVal)
	end

	if optDef and type(optDef.onChange) == "function" then
		pcall(optDef.onChange, ST.Cache[moduleId][key], key, moduleId)
	end
	return true
end

function ST.Toggle(moduleId, key)
	local cur = ST.Get(moduleId, key, true)
	local nextVal = not (cur == true)
	ST.Set(moduleId, key, nextVal)
	return nextVal
end

function ST.GetModuleSchema(moduleId)
	return ST.Modules[moduleId]
end

function ST.GetAllModules()
	local list = {}
	for _, modId in ipairs(ST.ModuleOrder) do
		if ST.Modules[modId] then
			table.insert(list, ST.Modules[modId])
		end
	end
	return list
end


