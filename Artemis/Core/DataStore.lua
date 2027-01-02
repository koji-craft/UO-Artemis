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
	MobileStatus = {}, -- [mobileId] = { lastUsed = t, pinned = false, ownedRef = false, extraRefs = 0, awaitingAsync = false, registeredAt = 0, recoveredOnce = false }
	MobileName   = {}, -- [mobileId] = { lastUsed = t, pinned = false, ownedRef = false, extraRefs = 0 }
	ObjectInfo   = {}, -- [objectId] = { lastUsed = t, pinned = false }
}
DS.KnownMobileMeta = DS.KnownMobileMeta or {} -- [mobileId] = { mobName = wstring, notoriety = number, updatedAt = t }
DS.PlayerStatusRegistered   = false
DS.PlayerLocationRegistered = false

----------------------------------------------------------------
-- 1. Initialize Core Player Subscriptions
----------------------------------------------------------------
function DS.Initialize()
	DS.IsShuttingDown = false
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

	-- Pre-warm MobileStatus (Packet 0x34 -> 0x11) for nearby stationary mobiles (e.g. right after /reloadui)
	pcall(DS.WarmOnScreenMobiles, 16)
	pcall(DS.EnsureVisualStateSync)
end

function DS.Shutdown()
	DS.IsShuttingDown = true
	-- During PlayState::Shutdown (Interface.IsShuttingDown), C++ tears down all WindowData registries wholesale;
	-- calling UnregisterWindowData here risks reference-count underflow or double-free with C++ Root destroy.
	if not (Interface and Interface.IsShuttingDown) then
		for id, meta in pairs(DS.Managed.MobileStatus) do
			if WindowData and WindowData.MobileStatus then
				local totalRefs = (meta and meta.ownedRef and 1 or 0) + (meta and tonumber(meta.extraRefs) or 0)
				if totalRefs > 0 then
					for _ = 1, totalRefs do
						pcall(UnregisterWindowData, WindowData.MobileStatus.Type, id)
					end
				end
			end
		end
		for id, meta in pairs(DS.Managed.MobileName) do
			if WindowData and WindowData.MobileName then
				local totalRefs = (meta and meta.ownedRef and 1 or 0) + (meta and tonumber(meta.extraRefs) or 0)
				if totalRefs > 0 then
					for _ = 1, totalRefs do
						pcall(UnregisterWindowData, WindowData.MobileName.Type, id)
					end
				end
			end
		end
		for id, _ in pairs(DS.Managed.ObjectInfo) do
			if WindowData and WindowData.ObjectInfo then
				pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, id)
			end
		end
	end
	DS.Managed.MobileStatus = {}
	DS.Managed.MobileName   = {}
	DS.Managed.ObjectInfo   = {}
	DS.KnownMobileMeta      = {}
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

-- BUG-414: Unified self/mobile VisualStateId resolver with BuffDebuff (1038/1027)
-- & system-text unstick latch (compensates UOSA.exe leaving [statusComp+0x78] stuck at 1
-- when Packet 0x16/0x17 is dropped while Packet 0xDF removes Buff 1038).
DS.StalePoisonSuppressed = DS.StalePoisonSuppressed or false
DS.StaleMortalSuppressed = DS.StaleMortalSuppressed or false
DS.BuffDebuffObserved    = DS.BuffDebuffObserved or false
DS._VisualStateSyncBound = DS._VisualStateSyncBound or false
DS._NotifyingVisualState = DS._NotifyingVisualState or false
DS._LastSelfHpPid        = DS._LastSelfHpPid or 0
DS._LastSelfCurHp        = DS._LastSelfCurHp or 0
DS._LastSelfMaxHp        = DS._LastSelfMaxHp or 0

local function IsSelfBuffActive(buffId)
	if not BuffDebuff or not BuffDebuff.BuffWindowId or not BuffDebuff.BuffData then
		return false
	end
	if BuffDebuff.BuffWindowId[buffId] ~= true then
		return false
	end
	local bd = BuffDebuff.BuffData[buffId]
	if not bd or bd.IsBeingRemoved == true then
		return false
	end
	return true
end

local function GetRawPlayerVisualState(pid, ps)
	if ps and ps.VisualStateId ~= nil then
		return tonumber(ps.VisualStateId) or 0
	end
	if pid > 0 and WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor[pid] then
		return tonumber(WindowData.HealthBarColor[pid].VisualStateId) or 0
	end
	return 0
end

local function NotifyPlayerVisualStateChanged(pid)
	if DS._NotifyingVisualState then return end
	DS._NotifyingVisualState = true
	if Artemis and Artemis.PlayerHUD and Artemis.PlayerHUD.Update then
		pcall(Artemis.PlayerHUD.Update)
	end
	if pid and pid > 0 then
		if OverheadText and OverheadText.UpdateStatusBars then
			pcall(OverheadText.UpdateStatusBars, pid)
		end
		if TargetWindow and tonumber(TargetWindow.TargetId) == pid and TargetWindow.UpdateMobile then
			pcall(TargetWindow.UpdateMobile)
		end
		if MobileHealthBar and MobileHealthBar.hasWindow and MobileHealthBar.hasWindow[pid] and MobileHealthBar.UpdateStatus then
			pcall(MobileHealthBar.UpdateStatus, pid)
		end
		if PartyWindow and PartyWindow.RefreshAll then
			pcall(PartyWindow.RefreshAll)
		end
	end
	-- BUG-493: Push VisualState unstick updates immediately to CombatVignetteAndCompass
	if Artemis and Artemis.CombatVignetteAndCompass and Artemis.CombatVignetteAndCompass.Initialized and Artemis.CombatVignetteAndCompass.EvaluateNow then
		pcall(Artemis.CombatVignetteAndCompass.EvaluateNow)
	end
	DS._NotifyingVisualState = false
end

function DS.EnsureVisualStateSync()
	if DS._VisualStateSyncBound then return true end
	if BuffDebuff and BuffDebuff.RegisterListener then
		BuffDebuff.RegisterListener("DataStore_VisualStateSync", function(buffId, isRemoved)
			DS.BuffDebuffObserved = true
			local bId = tonumber(buffId) or 0
			if bId == 1038 then -- Poison
				DS.StalePoisonSuppressed = (isRemoved == true)
				NotifyPlayerVisualStateChanged(DS.GetPlayerId())
			elseif bId == 1027 then -- Mortal Strike
				DS.StaleMortalSuppressed = (isRemoved == true)
				NotifyPlayerVisualStateChanged(DS.GetPlayerId())
			end
		end)
		DS._VisualStateSyncBound = true
		return true
	end
	return false
end

function DS.GetPlayerVisualState()
	if not DS._VisualStateSyncBound then
		DS.EnsureVisualStateSync()
	end
	local ps        = (WindowData and WindowData.PlayerStatus) or nil
	local pid       = (ps and tonumber(ps.PlayerId)) or 0
	local curHp     = (ps and tonumber(ps.CurrentHealth)) or 0
	local maxHp     = (ps and tonumber(ps.MaxHealth)) or 0
	local prevPid   = tonumber(DS._LastSelfHpPid) or 0
	local prevCurHp = tonumber(DS._LastSelfCurHp) or 0
	local prevMaxHp = tonumber(DS._LastSelfMaxHp) or 0
	if pid > 0 and maxHp > 0 then
		DS._LastSelfHpPid = pid
		DS._LastSelfCurHp = curHp
		DS._LastSelfMaxHp = maxHp
	end
	if IsSelfBuffActive(1038) then
		DS.StalePoisonSuppressed = false
		return 1
	end
	if IsSelfBuffActive(1027) then
		DS.StaleMortalSuppressed = false
		return 2
	end
	local rawVis = GetRawPlayerVisualState(pid, ps)
	if rawVis ~= 1 then DS.StalePoisonSuppressed = false end
	if rawVis ~= 2 then DS.StaleMortalSuppressed = false end
	if ps and ps.IsDead == true then
		return 0
	end
	if rawVis == 1 and DS.StalePoisonSuppressed then
		return 0
	end
	if rawVis == 2 then
		-- BUG-493: Safe HP-increase self-healing fallback when both Packet 0x16/0x17 and heal text were missed.
		-- Mortal Strike blocks all HP regeneration/healing; curHp rising with unchanged maxHp proves non-mortal.
		if not DS.StaleMortalSuppressed
			and pid > 0 and prevPid == pid
			and prevCurHp > 0 and maxHp > 0
			and maxHp == prevMaxHp and curHp > prevCurHp
		then
			DS.StaleMortalSuppressed = true
		end
		if DS.StaleMortalSuppressed then
			return 0
		end
	end
	return rawVis
end

function DS.GetMobileVisualState(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return 0 end
	if mobileId == DS.GetPlayerId() then
		return DS.GetPlayerVisualState()
	end
	if WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor[mobileId] then
		return tonumber(WindowData.HealthBarColor[mobileId].VisualStateId) or 0
	end
	return 0
end

function DS.OnSystemTextArrived(tid, textW, sourceId)
	if not DS._VisualStateSyncBound then
		DS.EnsureVisualStateSync()
	end
	local ps  = (WindowData and WindowData.PlayerStatus) or nil
	local pid = (ps and tonumber(ps.PlayerId)) or 0
	if pid <= 0 then return end
	local rawVis = GetRawPlayerVisualState(pid, ps)
	if rawVis ~= 1 then DS.StalePoisonSuppressed = false end
	if rawVis ~= 2 then DS.StaleMortalSuppressed = false end
	if rawVis ~= 1 and rawVis ~= 2 then
		return
	end
	local src = tonumber(sourceId)
	if src ~= nil and src ~= -1 and src ~= 0 and src ~= pid then
		return
	end
	local tidNum = tonumber(tid) or 0

	local function decodeText()
		if textW == nil then return "" end
		if Artemis and Artemis.UTF8 and Artemis.UTF8.FromWString then
			return Artemis.UTF8.FromWString(textW) or ""
		elseif WStringToString then
			return WStringToString(textW) or ""
		end
		return ""
	end

	if rawVis == 1 then
		if IsSelfBuffActive(1038) then return end
		local curedOrHealed = (tidNum == 1010059 or tidNum == 1060203)
		local notPoisoned   = (tidNum == 1060179)

		if not curedOrHealed and not notPoisoned and textW ~= nil then
			local s = decodeText()
			if s ~= "" then
				local sLow = string.lower(s)
				if string.find(sLow, "cured of all poisons", 1, true)
					or string.find(s, "毒が治", 1, true)
					or string.find(s, "ヒットポイントが回復しました", 1, true)
					or string.find(sLow, "healed for", 1, true)
				then
					curedOrHealed = true
				elseif string.find(s, "毒に侵されていません", 1, true)
					or string.find(sLow, "not poisoned", 1, true)
				then
					notPoisoned = true
				end
			end
		end

		local shouldSuppress = false
		if curedOrHealed then
			shouldSuppress = true
		elseif notPoisoned then
			local curTgt = (TargetWindow and tonumber(TargetWindow.TargetId)) or 0
			if DS.BuffDebuffObserved == true or curTgt <= 0 or curTgt == pid then
				shouldSuppress = true
			end
		end
		if shouldSuppress and not DS.StalePoisonSuppressed then
			DS.StalePoisonSuppressed = true
			NotifyPlayerVisualStateChanged(pid)
		end
		return
	end

	-- BUG-493: rawVis == 2 (Mortal Strike) unstick guard when Packet 0x16/0x17 is dropped
	if rawVis == 2 then
		if IsSelfBuffActive(1027) then return end
		local mortalCleared = (tidNum == 1060203) -- You have been healed for ~1_AMT~ hit points.
		if not mortalCleared and textW ~= nil then
			local s = decodeText()
			if s ~= "" then
				local sLow = string.lower(s)
				if string.find(s, "ヒットポイントが回復しました", 1, true)
					or string.find(sLow, "healed for", 1, true)
					or string.find(sLow, "no longer mortally wounded", 1, true)
				then
					mortalCleared = true
				elseif string.find(s, "致命傷", 1, true)
					and (string.find(s, "治", 1, true)
						or string.find(s, "回復", 1, true)
						or string.find(s, "癒", 1, true)
						or string.find(s, "消え", 1, true)
						or string.find(s, "解け", 1, true))
				then
					mortalCleared = true
				end
			end
		end
		if mortalCleared and not DS.StaleMortalSuppressed then
			DS.StaleMortalSuppressed = true
			NotifyPlayerVisualStateChanged(pid)
		end
	end
end

function DS.GetPlayerStatus()
	local ps = (WindowData and WindowData.PlayerStatus) or {}
	return {
		playerId      = tonumber(ps.PlayerId) or 0,
		curHealth     = tonumber(ps.CurrentHealth) or 0,
		maxHealth     = math.max(1, tonumber(ps.MaxHealth) or 1),
		curMana       = tonumber(ps.CurrentMana) or 0,
		maxMana       = math.max(1, tonumber(ps.MaxMana) or 1),
		curStamina    = tonumber(ps.CurrentStamina) or 0,
		maxStamina    = math.max(1, tonumber(ps.MaxStamina) or 1),
		inWarMode     = (ps.InWarMode == true),
		weight        = tonumber(ps.Weight) or 0,
		maxWeight     = math.max(1, tonumber(ps.MaxWeight) or 1),
		gold          = tonumber(ps.Gold) or 0,
		followers     = tonumber(ps.Followers) or 0,
		maxFollowers  = tonumber(ps.MaxFollowers) or 5,
		statCap       = tonumber(ps.StatCap) or 0,
		luck          = tonumber(ps.Luck) or 0,
		tithing       = tonumber(ps.TithingPoints) or 0,
		visualRange   = tonumber(ps.VisualRange) or 18,
		visualStateId = DS.GetPlayerVisualState(),
	}
end

-- In UOSA.exe:
-- * MobileStatus::OnRegister (0x0057AF50 -> 0x00635C50) sends Packet 0x34 (GetMobileStatus) asynchronously,
--   and MobileStatus::Populate (0x0057AA50 -> 0x0057ACAE) creates a non-nil placeholder table
--   { CurrentHealth = 0, MaxHealth = 0, MobName = L"", Notoriety = 0, Race = 1, Gender = 0 }
--   until Server Packet 0x11 arrives and creates StatusComponent (0x005BAF20).
-- * MobileStatus::OnUnregister (0x0057AFE0 -> 0x0050ADA0 + 0x00635D80) DESTROYS StatusComponent (MobName + Notoriety)
--   and sends Packet 0xBF Sub 0x0C (CloseStatusGump)!
-- Therefore NEVER treat a raw non-nil table as populated without checking DS.IsMobileStatusPopulated(st).
function DS.HasValidMobileHealth(st)
	return type(st) == "table" and (tonumber(st.MaxHealth) or 0) > 0
end

function DS.IsMobileStatusPopulated(st)
	if type(st) ~= "table" then
		return false
	end
	if (tonumber(st.MaxHealth) or 0) > 0 then
		return true
	end
	if (tonumber(st.Notoriety) or 0) > 0 then
		return true
	end
	if st.MobName ~= nil and st.MobName ~= L"" and st.MobName ~= "" then
		return true
	end
	return false
end

function DS.RecoverStaleMobileStatusRef(mobileId, entry)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 or not WindowData or not WindowData.MobileStatus or not RegisterWindowData then
		return nil
	end
	-- [BUG-641] NEVER fabricate MobName/Notoriety into an empty MobileStatus placeholder
	-- ({ CurrentHealth=0, MaxHealth=0 }), because doing so marks the stale placeholder as
	-- populated and permanently prevents Packet 0x34 retry while leaving HP stuck at fake 100%.
	-- Name/notoriety fallbacks already come from DS.KnownMobileMeta and WindowData.MobileName.
	local didReg = false
	if WindowData.MobileStatus[mobileId] == nil then
		pcall(RegisterWindowData, WindowData.MobileStatus.Type, mobileId)
		didReg = true
	end
	local st = WindowData.MobileStatus[mobileId]
	if DS.IsMobileStatusPopulated(st) then
		DS.RecordMobileMeta(mobileId, st)
	end
	local hasHealth = DS.HasValidMobileHealth(st)
	if type(entry) == "table" then
		if didReg and not entry.ownedRef then
			entry.ownedRef = true
		end
		entry.awaitingAsync = not hasHealth
		entry.registeredAt  = DS.Now()
		entry.recoverCount  = (tonumber(entry.recoverCount) or 0) + 1
	end
	return st
end

-- [BUG-641] Rate-limited Packet 0x34 (GetMobileStatus) re-subscription helper.
-- Forces C++ MobileStatus refCount 0 -> 1 cleanly when a visible mobile's HP stream stalls
-- (MaxHealth == 0, post-damage freeze, or re-entry after out-of-range/mount) while preserving
-- KnownMobileMeta to avoid name/notoriety flicker and capping rate (3.0s/mobile, max 2/s global).
DS._LastStatusRefreshAt      = DS._LastStatusRefreshAt      or {}
DS._StatusRefreshGlobalTimes = DS._StatusRefreshGlobalTimes or {}

function DS.RefreshMobileStatusSubscription(mobileId, reason)
	if DS.IsShuttingDown or (Interface and Interface.IsShuttingDown) then
		return false
	end
	mobileId = tonumber(mobileId) or 0
	local playerId = DS.GetPlayerId()
	if mobileId <= 0 or mobileId == playerId then
		return false
	end
	if not WindowData or not WindowData.MobileStatus or not RegisterWindowData then
		return false
	end
	if IsMobile and not IsMobile(mobileId) then
		return false
	end
	if GetDistanceFromPlayer then
		local dist = tonumber(GetDistanceFromPlayer(mobileId))
		if not dist or dist < 0 or dist >= 18 then
			return false
		end
	end

	local now = DS.Now()
	local lastMobAt = DS._LastStatusRefreshAt[mobileId]
	if lastMobAt and (now - lastMobAt) < 3.0 then
		return false
	end

	-- Global cap: max 2 re-subscriptions per 1.0s window across all mobiles
	local gTimes = DS._StatusRefreshGlobalTimes
	local writeIdx = 1
	for i = 1, #gTimes do
		if (now - gTimes[i]) < 1.0 then
			gTimes[writeIdx] = gTimes[i]
			writeIdx = writeIdx + 1
		end
	end
	for i = writeIdx, #gTimes do
		gTimes[i] = nil
	end
	if #gTimes >= 2 then
		return false
	end

	-- Preserve name/notoriety metadata before resetting C++ MobileStatus refCount
	local curSt = WindowData.MobileStatus[mobileId]
	if type(curSt) == "table" then
		DS.RecordMobileMeta(mobileId, curSt)
	end
	local curNm = WindowData.MobileName and WindowData.MobileName[mobileId]
	if type(curNm) == "table" then
		DS.RecordMobileMeta(mobileId, curNm)
	end

	DS._LastStatusRefreshAt[mobileId] = now
	gTimes[#gTimes + 1] = now
	-- Keep _LastStatusRefreshAt bounded
	local mapCount = 0
	for _ in pairs(DS._LastStatusRefreshAt) do mapCount = mapCount + 1 end
	if mapCount > 256 then
		for k, ts in pairs(DS._LastStatusRefreshAt) do
			if (now - ts) > 15.0 then
				DS._LastStatusRefreshAt[k] = nil
			end
		end
	end

	-- Drop C++ refCount cleanly to 0 (stops immediately once WindowData.MobileStatus[mobileId] == nil)
	if UnregisterWindowData and WindowData.MobileStatus.Type then
		for _ = 1, 6 do
			if WindowData.MobileStatus[mobileId] == nil then
				break
			end
			pcall(UnregisterWindowData, WindowData.MobileStatus.Type, mobileId)
		end
	end

	-- Re-register immediately: C++ 0 -> 1 transition dispatches Packet 0x34 (GetMobileStatus)
	pcall(RegisterWindowData, WindowData.MobileStatus.Type, mobileId)

	local hasExternalSub = (MobileHealthBar and MobileHealthBar.hasWindow and MobileHealthBar.hasWindow[mobileId] == true)
		or (TargetWindow and TargetWindow.HasTarget and tonumber(TargetWindow.TargetId) == mobileId)
		or (PartyHealthBar and ((PartyHealthBar.hasWindow and PartyHealthBar.hasWindow[mobileId]) or (PartyHealthBar.HasWindow and PartyHealthBar.HasWindow(mobileId))))
		or (OverheadText and OverheadText.RegisteredStatusIds and OverheadText.RegisteredStatusIds[mobileId] ~= nil)

	local newSt = WindowData.MobileStatus[mobileId]
	local entry = DS.Managed.MobileStatus[mobileId]
	if entry then
		entry.lastUsed      = now
		entry.ownedRef      = not hasExternalSub
		entry.extraRefs     = 0
		entry.awaitingAsync = not DS.HasValidMobileHealth(newSt)
		entry.registeredAt  = now
	else
		DS.Managed.MobileStatus[mobileId] = {
			lastUsed      = now,
			pinned        = false,
			ownedRef      = not hasExternalSub,
			extraRefs     = 0,
			awaitingAsync = not DS.HasValidMobileHealth(newSt),
			registeredAt  = now,
			recoveredOnce = false,
			recoverCount  = 0,
		}
	end

	if MobileHealthBar and MobileHealthBar._StatusCache then
		MobileHealthBar._StatusCache[mobileId] = nil
	end
	if TargetWindow and tonumber(TargetWindow.TargetId) == mobileId then
		TargetWindow._SyncHpCur = nil
	end
	return true
end

function DS.EnsureMobileStatusPopulated(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 or not WindowData or not WindowData.MobileStatus or not RegisterWindowData then
		return nil, false
	end
	local existing = WindowData.MobileStatus[mobileId]
	if DS.IsMobileStatusPopulated(existing) then
		DS.RecordMobileMeta(mobileId, existing)
		return existing, false
	end
	if IsMobile and not IsMobile(mobileId) then
		return nil, false
	end
	if existing == nil then
		pcall(RegisterWindowData, WindowData.MobileStatus.Type, mobileId)
		existing = WindowData.MobileStatus[mobileId]
		if DS.IsMobileStatusPopulated(existing) then
			DS.RecordMobileMeta(mobileId, existing)
		end
		return existing, true
	end
	return existing, false
end

function DS.GetMobileStatus(mobileId, pin)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 or not WindowData or not WindowData.MobileStatus then
		return nil
	end
	local now = DS.Now()
	local entry = DS.Managed.MobileStatus[mobileId]
	if not entry then
		local st, didReg = DS.EnsureMobileStatusPopulated(mobileId)
		local hasHealth = DS.HasValidMobileHealth(st)
		entry = {
			lastUsed      = now,
			pinned        = (pin == true),
			ownedRef      = (didReg == true),
			extraRefs     = 0,
			awaitingAsync = not hasHealth,
			registeredAt  = now,
			recoveredOnce = false,
			recoverCount  = 0,
		}
		DS.Managed.MobileStatus[mobileId] = entry
	else
		entry.lastUsed = now
		if pin ~= nil then entry.pinned = (pin == true) end
		local st = WindowData.MobileStatus[mobileId]
		if DS.HasValidMobileHealth(st) then
			entry.awaitingAsync = false
			DS.RecordMobileMeta(mobileId, st)
		else
			if DS.IsMobileStatusPopulated(st) then
				DS.RecordMobileMeta(mobileId, st)
			end
			local retryInterval = 1.2 + (mobileId % 7) * 0.25
			if st == nil and not entry.ownedRef and (tonumber(entry.extraRefs) or 0) <= 0 then
				local newSt, didReg = DS.EnsureMobileStatusPopulated(mobileId)
				if didReg then
					entry.ownedRef      = true
					entry.awaitingAsync = not DS.HasValidMobileHealth(newSt)
					entry.registeredAt  = now
				end
			elseif not entry.awaitingAsync then
				-- Was already populated in Lua earlier, then wiped or reset to placeholder:
				-- recover immediately so C++ repopulates WindowData.MobileStatus[mobileId].
				DS.RecoverStaleMobileStatusRef(mobileId, entry)
			elseif (tonumber(entry.recoverCount) or 0) < 4 and (now - (entry.registeredAt or 0)) >= retryInterval then
				-- Staggered per-mobile retry (1.2s .. 2.7s jitter) if Packet 0x34 was dropped by server burst limiting
				-- or C++ refCount > 0 prevented initial 0x0057AF50 -> 0x00635C50 dispatch.
				entry.recoveredOnce = true
				DS.RecoverStaleMobileStatusRef(mobileId, entry)
			end
		end
	end
	return WindowData.MobileStatus[mobileId]
end

-- Safely transfers an on-screen window's MobileStatus C++ reference to DataStore's TTL GC
-- instead of calling UnregisterWindowData(MobileStatus) while the mobile is still on screen
-- (which would trigger 0x0057AFE0 -> 0x0050ADA0 + 0x00635D80 and destroy StatusComponent's MobName + Notoriety).
function DS.HandOffMobileStatusToGC(mobileId, callerOwnedRef)
	if DS.IsShuttingDown or (Interface and Interface.IsShuttingDown) then
		return
	end
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 or not WindowData or not WindowData.MobileStatus then
		return
	end
	local live = WindowData.MobileStatus[mobileId]
	local populated = DS.IsMobileStatusPopulated(live)
	if populated then
		DS.RecordMobileMeta(mobileId, live)
	end
	local now      = DS.Now()
	local onScreen = DS.IsMobileOnScreen(mobileId)
	local entry    = DS.Managed.MobileStatus[mobileId]
	if not entry then
		DS.Managed.MobileStatus[mobileId] = {
			lastUsed      = now,
			pinned        = false,
			ownedRef      = (callerOwnedRef ~= false),
			extraRefs     = 0,
			awaitingAsync = not populated,
			registeredAt  = now,
			recoveredOnce = false,
			recoverCount  = 0,
		}
	else
		if onScreen then
			entry.lastUsed = now
		end
		entry.pinned = false
		if populated then
			entry.awaitingAsync = false
		end
		if callerOwnedRef ~= false then
			if not entry.ownedRef then
				entry.ownedRef = true
			else
				entry.extraRefs = (tonumber(entry.extraRefs) or 0) + 1
			end
		end
	end
end

function DS.IsMobileOnScreen(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then
		return false
	end
	if IsMobile and not IsMobile(mobileId) then
		return false
	end
	if GetDistanceFromPlayer then
		local dist = tonumber(GetDistanceFromPlayer(mobileId))
		if dist == nil or dist < 0 or dist > 26 then
			return false
		end
	end
	return true
end

function DS.RecordMobileMeta(mobileId, nameDataOrNameW, rawNoto)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then
		return
	end
	local nameW = nil
	local noto  = rawNoto
	if type(nameDataOrNameW) == "table" then
		nameW = nameDataOrNameW.MobName
		if noto == nil then
			noto = nameDataOrNameW.Notoriety
		end
	else
		nameW = nameDataOrNameW
	end
	local hasValidName = (nameW ~= nil and nameW ~= L"" and nameW ~= "")
	local numNoto      = tonumber(noto) or 0
	if not hasValidName and numNoto <= 0 then
		return
	end
	local meta = DS.KnownMobileMeta[mobileId]
	if not meta then
		meta = {}
		DS.KnownMobileMeta[mobileId] = meta
	end
	if hasValidName then
		meta.mobName = nameW
	end
	if numNoto > 0 then
		meta.notoriety = numNoto
	end
	meta.updatedAt = DS.Now()
end

-- Safely transfers an on-screen window's MobileName C++ reference to DataStore's TTL GC
-- instead of calling UnregisterWindowData immediately while the mobile is still on screen.
-- In UOSA.exe, MobileName::OnUnregister (0x0057AFE0 -> 0x00635D80) purges C++ OverheadName + Notoriety,
-- and UnregisterWindowData (0x00528DD9) wipes WindowData.MobileName[id] in Lua even when refCount > 1.
function DS.HandOffMobileNameToGC(mobileId, callerOwnedRef)
	if DS.IsShuttingDown or (Interface and Interface.IsShuttingDown) then
		return
	end
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 or not WindowData or not WindowData.MobileName then
		return
	end
	local live = WindowData.MobileName[mobileId]
	if live then
		DS.RecordMobileMeta(mobileId, live)
	end
	local now      = DS.Now()
	local onScreen = DS.IsMobileOnScreen(mobileId)
	local entry    = DS.Managed.MobileName[mobileId]
	if not entry then
		DS.Managed.MobileName[mobileId] = {
			lastUsed  = now,
			pinned    = false,
			ownedRef  = (callerOwnedRef ~= false),
			extraRefs = 0,
		}
	else
		if onScreen then
			entry.lastUsed = now
		end
		if callerOwnedRef ~= false then
			if not entry.ownedRef then
				entry.ownedRef = true
			else
				entry.extraRefs = (tonumber(entry.extraRefs) or 0) + 1
			end
		end
	end
end

function DS.EnsureMobileNamePopulated(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 or not WindowData or not WindowData.MobileName or not RegisterWindowData then
		return nil, false
	end
	local existing = WindowData.MobileName[mobileId]
	if existing ~= nil then
		DS.RecordMobileMeta(mobileId, existing)
		return existing, false
	end
	if IsMobile and not IsMobile(mobileId) then
		return nil, false
	end

	pcall(RegisterWindowData, WindowData.MobileName.Type, mobileId)
	existing = WindowData.MobileName[mobileId]
	if existing ~= nil then
		DS.RecordMobileMeta(mobileId, existing)
		return existing, true
	end

	-- NEVER call UnregisterWindowData while the mobile is on screen (IsMobile(mobileId) == true),
	-- because unwinding C++ refCounts cancels pending 0x00635C50 async name requests and can reset metadata.
	if not (IsMobile and IsMobile(mobileId)) and UnregisterWindowData then
		for _ = 1, 4 do
			pcall(UnregisterWindowData, WindowData.MobileName.Type, mobileId)
		end
		pcall(RegisterWindowData, WindowData.MobileName.Type, mobileId)
	end
	existing = WindowData.MobileName[mobileId]
	if existing ~= nil then
		DS.RecordMobileMeta(mobileId, existing)
		local entry = DS.Managed.MobileName[mobileId]
		if entry then
			entry.extraRefs = 0
		end
	end
	return existing, (existing ~= nil)
end

function DS.GetMobileName(mobileId, pin)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 or not WindowData or not WindowData.MobileName then
		return nil
	end
	local now = DS.Now()
	local entry = DS.Managed.MobileName[mobileId]
	if not entry then
		local _, didReg = DS.EnsureMobileNamePopulated(mobileId)
		entry = { lastUsed = now, pinned = (pin == true), ownedRef = (didReg == true), extraRefs = 0 }
		DS.Managed.MobileName[mobileId] = entry
	else
		entry.lastUsed = now
		if pin ~= nil then entry.pinned = (pin == true) end
		if WindowData.MobileName[mobileId] == nil then
			local _, didReg = DS.EnsureMobileNamePopulated(mobileId)
			if didReg then
				entry.ownedRef  = true
				entry.extraRefs = 0
			end
		else
			DS.RecordMobileMeta(mobileId, WindowData.MobileName[mobileId])
		end
	end
	return WindowData.MobileName[mobileId]
end

-- Resolves (mobNameW, rawNoto, isAsyncPending) across all live & cached client sources:
-- 1. WindowData.MobileName (live C++ OverheadName)
-- 2. ObjectHandleWindow.HandleMeta / LastSnapshot / WindowData.ObjectHandle (live C++ entity notoriety)
-- 3. DS.KnownMobileMeta (last valid name/notoriety observed before OverheadText faded)
-- 4. WindowData.MobileStatus (status packet MobName)
function DS.ResolveMobileNameAndNoto(mobileId, statusData)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then
		return nil, 0, false
	end

	local nameData = DS.GetMobileName(mobileId, false)
		or (WindowData and WindowData.MobileName and WindowData.MobileName[mobileId])
	if not nameData then
		nameData = DS.EnsureMobileNamePopulated(mobileId)
	end

	local mobNameW = (nameData and nameData.MobName and nameData.MobName ~= L"" and nameData.MobName ~= "") and nameData.MobName or nil
	local rawNoto  = (nameData and tonumber(nameData.Notoriety)) or 0

	if mobNameW or rawNoto > 0 then
		DS.RecordMobileMeta(mobileId, mobNameW, rawNoto)
	end

	-- 2. Consult ObjectHandleWindow (Ctrl+Shift handles read C++ entity Notoriety directly without 0x005BAF20)
	if (not mobNameW or rawNoto <= 0) and ObjectHandleWindow then
		local slot = ObjectHandleWindow.HandleMeta and ObjectHandleWindow.HandleMeta[mobileId]
		if slot then
			if not mobNameW and slot.rawNameW and slot.rawNameW ~= L"" and slot.rawNameW ~= "" then
				mobNameW = slot.rawNameW
			end
			local ohNoto = (tonumber(slot.notoIdx) or 1) - 1
			if rawNoto <= 0 and ohNoto > 0 then
				rawNoto = ohNoto
			end
		end
		if (not mobNameW or rawNoto <= 0) and ObjectHandleWindow.LastSnapshot and type(ObjectHandleWindow.LastSnapshot.ObjectId) == "table" then
			local snap = ObjectHandleWindow.LastSnapshot
			local cnt  = tonumber(snap.count) or #snap.ObjectId
			for i = 1, cnt do
				if snap.ObjectId[i] == mobileId then
					if not mobNameW and snap.Names and snap.Names[i] and snap.Names[i] ~= L"" and snap.Names[i] ~= "" then
						mobNameW = snap.Names[i]
					end
					local snNoto = snap.Notoriety and tonumber(snap.Notoriety[i]) or 0
					if rawNoto <= 0 and snNoto > 0 then
						rawNoto = snNoto
					end
					break
				end
			end
		end
	end
	if (not mobNameW or rawNoto <= 0) and WindowData and WindowData.ObjectHandle and type(WindowData.ObjectHandle.ObjectId) == "table" then
		local oh = WindowData.ObjectHandle
		for i = 1, #oh.ObjectId do
			if oh.ObjectId[i] == mobileId then
				if not mobNameW and oh.Names and oh.Names[i] and oh.Names[i] ~= L"" and oh.Names[i] ~= "" then
					mobNameW = oh.Names[i]
				end
				local ohNoto = oh.Notoriety and tonumber(oh.Notoriety[i]) or 0
				if rawNoto <= 0 and ohNoto > 0 then
					rawNoto = ohNoto
				end
				break
			end
		end
	end

	-- 3. Consult DS.KnownMobileMeta (cached from earlier OverheadText / MobileName / ObjectHandle / MobileStatus updates)
	if not mobNameW or rawNoto <= 0 then
		local known = DS.KnownMobileMeta[mobileId]
		if known then
			if not mobNameW and known.mobName and known.mobName ~= L"" and known.mobName ~= "" then
				mobNameW = known.mobName
			end
			if rawNoto <= 0 and (tonumber(known.notoriety) or 0) > 0 then
				rawNoto = tonumber(known.notoriety)
			end
		end
	end

	-- 4. Consult MobileStatus (in UOSA.exe, MobileStatus::OnRegister 0x0057AF50 -> 0x00635C50 is what sends Packet 0x34
	--    to populate StatusComponent's MobName + Notoriety when OverheadText is absent/faded)
	local st = statusData or (WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId])
	if not DS.IsMobileStatusPopulated(st) and (not mobNameW or rawNoto <= 0) then
		st = DS.GetMobileStatus(mobileId, false)
	end
	if st then
		local stHasName = (st.MobName ~= nil and st.MobName ~= L"" and st.MobName ~= "")
		local stNoto    = (st.Notoriety ~= nil and tonumber(st.Notoriety)) or 0
		if not mobNameW and stHasName then
			mobNameW = st.MobName
		end
		if rawNoto <= 0 and stNoto > 0 then
			rawNoto = stNoto
		end
		-- Refresh stale Frame-0 MobileName Lua snapshot in-place once StatusComponent has arrived
		-- (without calling UnregisterWindowData while on screen)
		if (stHasName or stNoto > 0) and type(nameData) == "table" then
			if stHasName and (not nameData.MobName or nameData.MobName == L"" or nameData.MobName == "") then
				nameData.MobName = st.MobName
			end
			if stNoto > 0 and (tonumber(nameData.Notoriety) or 0) <= 0 then
				nameData.Notoriety = stNoto
			end
		end
	end

	if mobNameW or rawNoto > 0 then
		DS.RecordMobileMeta(mobileId, mobNameW, rawNoto)
	end

	local isAsyncPending = (mobNameW == nil and rawNoto <= 0)

	return mobNameW, rawNoto, isAsyncPending
end

-- [BUG-641] Combat-critical-only MobileStatus pre-warmer.
-- Never floods OSI server Packet 0x34 rate limits by pre-registering unrelated crowd mobiles
-- (which also created empty {MaxHealth=0} placeholders before healthbars opened).
-- Only pre-warms: own pets, current target, open MobileHealthBar windows, and party members.
function DS.IsCombatCriticalMobile(mobId, curTargetId)
	if not mobId or mobId <= 0 then return false end
	if curTargetId and curTargetId > 0 and mobId == curTargetId then return true end
	if MobileHealthBar and MobileHealthBar.hasWindow and MobileHealthBar.hasWindow[mobId] then return true end
	if PetWindow and ((PetWindow.ReversePet and PetWindow.ReversePet[mobId])
		or (PetWindow.KnownPetLookup and PetWindow.KnownPetLookup[mobId])
		or (PetWindow._UserExtractedPets and PetWindow._UserExtractedPets[mobId]))
	then
		return true
	end
	if MobilesOnScreen and MobilesOnScreen.IsPet and MobilesOnScreen.IsPet(mobId) then return true end
	if PartyWindow and PartyWindow.MobileSlotIdx and PartyWindow.MobileSlotIdx[mobId] then return true end
	if PartyHealthBar and ((PartyHealthBar.hasWindow and PartyHealthBar.hasWindow[mobId])
		or (PartyHealthBar.HasWindow and PartyHealthBar.HasWindow(mobId)))
	then
		return true
	end
	return false
end

function DS.WarmOnScreenMobiles(budget)
	if type(GetAllMobileTargets) ~= "function" or not WindowData or not WindowData.MobileStatus then
		return
	end
	local ok, list = pcall(GetAllMobileTargets)
	if not ok or type(list) ~= "table" then
		return
	end
	local maxNew = math.min(2, math.max(1, tonumber(budget) or 2))
	local sent   = 0
	local playerId = DS.GetPlayerId()
	local curTargetId = (TargetWindow and TargetWindow.HasTarget and tonumber(TargetWindow.TargetId))
		or (WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.HasTarget and tonumber(WindowData.CurrentTarget.TargetId))
		or 0
	for i = 1, #list do
		if sent >= maxNew then break end
		local mobId = tonumber(list[i]) or 0
		if mobId > 0 and mobId ~= playerId and DS.IsMobileOnScreen(mobId)
			and DS.IsCombatCriticalMobile(mobId, curTargetId)
		then
			local st = WindowData.MobileStatus[mobId]
			if not DS.HasValidMobileHealth(st) then
				local entry = DS.Managed.MobileStatus[mobId]
				local beforeAt = entry and entry.registeredAt or 0
				DS.GetMobileStatus(mobId, false)
				local afterEntry = DS.Managed.MobileStatus[mobId]
				if not entry or (afterEntry and afterEntry.registeredAt ~= beforeAt) then
					sent = sent + 1
				end
			else
				DS.RecordMobileMeta(mobId, st)
			end
		end
	end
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
		if WindowData.ObjectInfo[objectId] == nil then
			pcall(RegisterWindowData, WindowData.ObjectInfo.Type, objectId)
		end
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

DS.OrphanStatusSeenAt    = DS.OrphanStatusSeenAt    or {}
DS.OrphanNameSeenAt      = DS.OrphanNameSeenAt      or {}
DS.OrphanPropsSeenAt     = DS.OrphanPropsSeenAt     or {}
DS.OrphanContainerSeenAt = DS.OrphanContainerSeenAt or {}
DS.OrphanPaperdollSeenAt = DS.OrphanPaperdollSeenAt or {}
DS.OrphanHbColorSeenAt   = DS.OrphanHbColorSeenAt   or {}
DS.OrphanSpellbookSeenAt = DS.OrphanSpellbookSeenAt or {}

function DS.IsMobileProtected(id)
	id = tonumber(id) or 0
	if id <= 0 then return false end
	local playerId = DS.GetPlayerId()
	if id == playerId then return true end
	if DS.IsMobileOnScreen(id) then return true end
	local curTargetId = (TargetWindow and TargetWindow.HasTarget and tonumber(TargetWindow.TargetId))
		or (WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.HasTarget and tonumber(WindowData.CurrentTarget.TargetId))
		or 0
	if id == curTargetId then return true end
	if MobileHealthBar and MobileHealthBar.hasWindow and MobileHealthBar.hasWindow[id] then return true end
	-- [BUG-641] Protect live healthbar windows and all own/extracted pet tables unconditionally
	if DoesWindowNameExist and DoesWindowNameExist("MobileHealthBar_" .. tostring(id)) then return true end
	if PetWindow and ((PetWindow.ReversePet and PetWindow.ReversePet[id])
		or (PetWindow.KnownPetLookup and PetWindow.KnownPetLookup[id])
		or (PetWindow._UserExtractedPets and PetWindow._UserExtractedPets[id]))
	then
		return true
	end
	if PartyHealthBar and ((PartyHealthBar.hasWindow and PartyHealthBar.hasWindow[id]) or (PartyHealthBar.HasWindow and PartyHealthBar.HasWindow(id))) then return true end
	if OverheadText and OverheadText.ActiveIdList and OverheadText.ActiveIdList[id] then return true end
	if MobilesOnScreen and MobilesOnScreen.IsPet and MobilesOnScreen.IsPet(id) then return true end
	return false
end

local function ForceReleaseMobileStatus(id, totalRefs)
	if not WindowData or not WindowData.MobileStatus then return false end
	-- [BUG-641] Absolute protection guard + abolish count+2 over-unregister (prevents dropping
	-- another live window's C++ refCount to 0 and sending Packet 0xBF 0x0C CloseStatusGump)
	if DS.IsMobileProtected(id) then return false end
	local count = math.max(1, tonumber(totalRefs) or 1)
	if UnregisterWindowData and WindowData.MobileStatus.Type then
		for _ = 1, count do
			if WindowData.MobileStatus[id] == nil then
				break
			end
			pcall(UnregisterWindowData, WindowData.MobileStatus.Type, id)
		end
	end
	if WindowData.MobileStatus[id] == nil and WindowData.HealthBarColor then
		if UnregisterWindowData and WindowData.HealthBarColor.Type then
			pcall(UnregisterWindowData, WindowData.HealthBarColor.Type, id)
		end
		WindowData.HealthBarColor[id] = nil
	end
	return true
end
DS._ForceReleaseMobileStatus = ForceReleaseMobileStatus

local function ForceReleaseMobileName(id, totalRefs)
	if not WindowData or not WindowData.MobileName then return end
	local count = math.max(1, tonumber(totalRefs) or 1)
	if UnregisterWindowData and WindowData.MobileName.Type then
		for _ = 1, count + 2 do
			pcall(UnregisterWindowData, WindowData.MobileName.Type, id)
		end
	end
	WindowData.MobileName[id] = nil
end

local function ForceReleaseWindowDataEntry(tbl, id, maxTries)
	if type(tbl) ~= "table" then return end
	if UnregisterWindowData and tbl.Type ~= nil then
		local tries = tonumber(maxTries) or 4
		for _ = 1, tries do
			if tbl[id] == nil then
				break
			end
			pcall(UnregisterWindowData, tbl.Type, id)
		end
	end
	tbl[id] = nil
end

local function BuildActiveItemPropsSet(playerId)
	local active = {}
	if WindowData and WindowData.ItemProperties then
		local hov = tonumber(WindowData.ItemProperties.CurrentHover) or 0
		if hov > 0 then active[hov] = true end
	end
	if ItemProperties then
		if ItemProperties.PinnedHotbarProps then
			for _, pid in pairs(ItemProperties.PinnedHotbarProps) do
				local np = tonumber(pid) or 0
				if np > 0 then active[np] = true end
			end
		end
		if ItemProperties.PendingRegisteredProps then
			for pid, _ in pairs(ItemProperties.PendingRegisteredProps) do
				local np = tonumber(pid) or 0
				if np > 0 then active[np] = true end
			end
		end
	end
	local thn = Artemis and Artemis.TreasureHuntNavi
	if thn then
		if thn.PinnedOplMapIds then
			for mid, v in pairs(thn.PinnedOplMapIds) do
				local nm = tonumber(mid) or 0
				if v and nm > 0 then active[nm] = true end
			end
		end
		if thn.StandaloneDigWatch and thn.StandaloneDigWatch.mapId then
			local nm = tonumber(thn.StandaloneDigWatch.mapId) or 0
			if nm > 0 then active[nm] = true end
		end
	end
	if ContainerWindow then
		if ContainerWindow.OpenContainers then
			for cid, _ in pairs(ContainerWindow.OpenContainers) do
				local nc = tonumber(cid) or 0
				if nc > 0 then
					active[nc] = true
					if ContainerWindow.ResolveParentContainerId then
						local pId = tonumber(ContainerWindow.ResolveParentContainerId(nc)) or 0
						if pId > 0 then active[pId] = true end
					end
				end
			end
		end
		if ContainerWindow.LiveContainerOplRegs then
			for cid, _ in pairs(ContainerWindow.LiveContainerOplRegs) do
				local nc = tonumber(cid) or 0
				if nc > 0 and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[nc] then
					active[nc] = true
				end
			end
		end
		if ContainerWindow.ChargeInFlight then
			for oid, _ in pairs(ContainerWindow.ChargeInFlight) do
				local no = tonumber(oid) or 0
				if no > 0 then active[no] = true end
			end
		end
		if ContainerWindow.PendingSubContProps then
			for oid, _ in pairs(ContainerWindow.PendingSubContProps) do
				local no = tonumber(oid) or 0
				if no > 0 then active[no] = true end
			end
		end
		if ContainerWindow.PendingMaxItemsProps then
			for oid, _ in pairs(ContainerWindow.PendingMaxItemsProps) do
				local no = tonumber(oid) or 0
				if no > 0 then active[no] = true end
			end
		end
	end
	local ps = Artemis and Artemis.PlayerSpotter
	if ps and ps.OplProbes then
		for mid, _ in pairs(ps.OplProbes) do
			local nm = tonumber(mid) or 0
			if nm > 0 then active[nm] = true end
		end
	end
	if Shopkeeper and Shopkeeper.OpenWindows then
		for _, st in pairs(Shopkeeper.OpenWindows) do
			if type(st) == "table" and type(st.registeredProps) == "table" then
				for oid, _ in pairs(st.registeredProps) do
					local no = tonumber(oid) or 0
					if no > 0 then active[no] = true end
				end
			end
		end
	end
	local curTargetId = (TargetWindow and TargetWindow.HasTarget and tonumber(TargetWindow.TargetId))
		or (WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.HasTarget and tonumber(WindowData.CurrentTarget.TargetId))
		or 0
	if curTargetId > 0 then
		active[curTargetId] = true
	end
	local oor = (Artemis and Artemis.OneOnReferee) or OneOnReferee
	if oor and oor.RegisteredItemProp then
		for oid, _ in pairs(oor.RegisteredItemProp) do
			local no = tonumber(oid) or 0
			if no > 0 then active[no] = true end
		end
	end
	local epc = Artemis and Artemis.EquipPropCopy
	if epc and epc.ActiveJob and type(epc.ActiveJob.tempItemProps) == "table" then
		for oid, _ in pairs(epc.ActiveJob.tempItemProps) do
			local no = tonumber(oid) or 0
			if no > 0 then active[no] = true end
		end
	end
	if playerId and playerId > 0 then
		active[playerId] = true
	end
	return active
end

local function BuildActiveContainerSet()
	local active = {}
	if ContainerWindow then
		local bpId = tonumber(ContainerWindow.PlayerBackpack) or 0
		if bpId > 0 then active[bpId] = true end
		local bankId = tonumber(ContainerWindow.PlayerBank) or 0
		if bankId > 0 and DoesWindowNameExist and DoesWindowNameExist("ContainerWindow_" .. tostring(bankId)) then
			active[bankId] = true
		end
		if ContainerWindow.OpenContainers then
			for cid, _ in pairs(ContainerWindow.OpenContainers) do
				local nc = tonumber(cid) or 0
				if nc > 0 then active[nc] = true end
			end
		end
	end
	if WindowData and WindowData.PlayerEquipmentSlot then
		local bpSlotIdx = (EquipmentData and EquipmentData.EQPOS_BACKPACK) or 21
		local bpSlot = WindowData.PlayerEquipmentSlot[bpSlotIdx]
		local slotBpId = bpSlot and tonumber(bpSlot.objectId) or 0
		if slotBpId > 0 then active[slotBpId] = true end
	end
	if TradeWindow then
		if TradeWindow.TradeInfo then
			for _, info in pairs(TradeWindow.TradeInfo) do
				if type(info) == "table" then
					local c1 = tonumber(info.containerId) or 0
					local c2 = tonumber(info.containerId2) or 0
					if c1 > 0 then active[c1] = true end
					if c2 > 0 then active[c2] = true end
				end
			end
		end
		if TradeWindow.RegisteredItems then
			for cid, _ in pairs(TradeWindow.RegisteredItems) do
				local nc = tonumber(cid) or 0
				if nc > 0 then active[nc] = true end
			end
		end
	end
	if Shopkeeper and Shopkeeper.OpenWindows then
		for _, st in pairs(Shopkeeper.OpenWindows) do
			if type(st) == "table" then
				local sc = tonumber(st.registeredContainerId) or 0
				if sc > 0 then active[sc] = true end
			end
		end
	end
	return active
end

local function IsPaperdollActive(mobId, playerId)
	if mobId == playerId then return true end
	if DoesWindowNameExist and DoesWindowNameExist("PaperdollWindow" .. tostring(mobId)) then
		return true
	end
	if PaperdollWindow and PaperdollWindow.PendingReopen and PaperdollWindow.PendingReopen[mobId] then
		return true
	end
	local curTargetId = (TargetWindow and TargetWindow.HasTarget and tonumber(TargetWindow.TargetId))
		or (WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.HasTarget and tonumber(WindowData.CurrentTarget.TargetId))
		or 0
	if curTargetId > 0 and mobId == curTargetId then
		return true
	end
	if IsPartyMember and IsPartyMember(mobId) then
		return true
	end
	if PartyHealthBar and ((PartyHealthBar.hasWindow and PartyHealthBar.hasWindow[mobId]) or (PartyHealthBar.HasWindow and PartyHealthBar.HasWindow(mobId))) then
		return true
	end
	if WindowData and WindowData.PartyMember then
		local pCnt = tonumber(WindowData.PartyMember.NUM_PARTY_MEMBERS) or 0
		for i = 1, pCnt do
			local ent = WindowData.PartyMember[i]
			if ent and tonumber(ent.memberId) == mobId then
				return true
			end
		end
	end
	local epc = Artemis and Artemis.EquipPropCopy
	if epc and epc.ActiveJob then
		local job = epc.ActiveJob
		if job.mobId == mobId or job.silentPdMobId == mobId or (job.tempPaperdoll and job.tempPaperdoll[mobId]) then
			return true
		end
	end
	local ccpd = Artemis and Artemis.ClassicPaperdoll
	if ccpd and ccpd.State then
		if (ccpd.State.PcVisible == true and tonumber(ccpd.State.PickedPcId) == mobId)
			or tonumber(ccpd.State.SilentPdMobId) == mobId
		then
			return true
		end
	end
	local oor = (Artemis and Artemis.OneOnReferee) or OneOnReferee
	if oor then
		if oor.RegisteredMobiles and oor.RegisteredMobiles[mobId] then
			return true
		end
		if oor.Fighters and ((oor.Fighters[1] and oor.Fighters[1].mobId == mobId) or (oor.Fighters[2] and oor.Fighters[2].mobId == mobId)) then
			return true
		end
	end
	return false
end

function DS.RunGarbageCollection(forceSweepOrphans)
	if DS.IsShuttingDown or (Interface and Interface.IsShuttingDown) then
		return
	end
	local forceSweep = (forceSweepOrphans == true)
	local cfg = (Artemis.Config and Artemis.Config.Memory) or {}
	if cfg.EnableAutoGC == false and not forceSweep then
		return
	end
	local now = DS.Now()
	local playerId  = DS.GetPlayerId()
	-- [BUG-090] Auto-shorten off-screen TTLs in high-density crowds (>= 40 mobiles) to defend 32-bit 2GB VA
	local managedMobCount = 0
	for _ in pairs(DS.Managed.MobileStatus) do managedMobCount = managedMobCount + 1 end
	local managedNameCount = 0
	for _ in pairs(DS.Managed.MobileName) do managedNameCount = managedNameCount + 1 end
	if managedNameCount > managedMobCount then managedMobCount = managedNameCount end
	local isCrowd   = (managedMobCount >= 40)
	local statusTTL = isCrowd and math.min(cfg.MobileStatusTTL or 30.0, 8.0)  or (cfg.MobileStatusTTL or 30.0)
	local nameTTL   = isCrowd and math.min(cfg.MobileNameTTL   or 45.0, 12.0) or (cfg.MobileNameTTL   or 45.0)
	local objTTL    = cfg.ObjectInfoTTL or 25.0
	local orphanGrace = 10.0

	-- 0. First sweep any off-screen zombie OverheadTextWindow_<id> instances so their IDs are released
	if OverheadText and OverheadText.SweepOffScreenMobiles then
		pcall(OverheadText.SweepOffScreenMobiles)
	end

	if not forceSweep then
		pcall(DS.WarmOnScreenMobiles, 8)
	end

	-- 1. Sweep stale MobileStatus (never unregister while mobile is still on screen/protected!)
	for id, meta in pairs(DS.Managed.MobileStatus) do
		if id ~= playerId and not meta.pinned and (forceSweep or (now - (meta.lastUsed or 0)) > statusTTL) then
			if not DS.IsMobileProtected(id)
				and not (OverheadText and OverheadText.NeedsMobileStatus and OverheadText.NeedsMobileStatus(id)) then
				local totalRefs = (meta.ownedRef == false and 0 or 1) + (tonumber(meta.extraRefs) or 0)
				ForceReleaseMobileStatus(id, totalRefs)
				DS.Managed.MobileStatus[id] = nil
				DS.OrphanStatusSeenAt[id]   = nil
				DS.OrphanHbColorSeenAt[id]  = nil
			end
		end
	end

	-- 2. Sweep stale MobileName (never unregister while mobile is still on screen/protected!)
	for id, meta in pairs(DS.Managed.MobileName) do
		if id ~= playerId and not meta.pinned and (forceSweep or (now - (meta.lastUsed or 0)) > nameTTL) then
			if not DS.IsMobileProtected(id)
				and not DoesWindowNameExist("OverheadTextWindow_" .. tostring(id)) then
				local totalRefs = (meta.ownedRef and 1 or 0) + (tonumber(meta.extraRefs) or 0)
				ForceReleaseMobileName(id, totalRefs)
				DS.Managed.MobileName[id] = nil
				DS.OrphanNameSeenAt[id]   = nil
			end
		end
	end

	-- 2b. Sweep stale KnownMobileMeta for off-screen mobiles (60s normal, 20s in crowds)
	local metaTTL = isCrowd and math.min(cfg.KnownMobileMetaTTL or 60.0, 20.0) or (cfg.KnownMobileMetaTTL or 60.0)
	for id, kmeta in pairs(DS.KnownMobileMeta) do
		if id ~= playerId and (forceSweep or (now - (kmeta.updatedAt or 0)) > metaTTL) then
			if not DS.IsMobileProtected(id) then
				DS.KnownMobileMeta[id] = nil
			end
		end
	end

	-- 3. Sweep stale Managed ObjectInfo + Orphan WindowData entries
	-- [BUG-572] Lazily build activeSet ONLY when at least one Managed.ObjectInfo entry is expired or needOrphanScan is true
	local needOrphanScan = forceSweep or ((now - (DS.LastOrphanScanAt or 0)) >= 10.0)
	local activeSet = nil
	if needOrphanScan then
		activeSet = DS.BuildActiveObjectInfoSet()
	end

	for id, meta in pairs(DS.Managed.ObjectInfo) do
		if not meta.pinned and (forceSweep or (now - (meta.lastUsed or 0)) > objTTL) then
			if not activeSet then
				activeSet = DS.BuildActiveObjectInfoSet()
			end
			if not activeSet[id] then
				DS.ForceReleaseObjectInfo(id)
			end
			DS.Managed.ObjectInfo[id] = nil
			DS.OrphanSeenAt[id] = nil
		end
	end

	if needOrphanScan then
		DS.LastOrphanScanAt = now

		-- 3a. Orphan ObjectInfo scan
		if WindowData and type(WindowData.ObjectInfo) == "table" then
			local toRelease = {}
			for k, _ in pairs(WindowData.ObjectInfo) do
				if type(k) == "number" and k > 0 then
					if (activeSet and activeSet[k]) or DS.Managed.ObjectInfo[k] then
						DS.OrphanSeenAt[k] = nil
					elseif forceSweep then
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

		-- 3b. Orphan MobileStatus scan
		if WindowData and type(WindowData.MobileStatus) == "table" then
			local toRelStatus = {}
			for k, _ in pairs(WindowData.MobileStatus) do
				if type(k) == "number" and k > 0 then
					if DS.IsMobileProtected(k) or DS.Managed.MobileStatus[k] then
						DS.OrphanStatusSeenAt[k] = nil
					elseif forceSweep then
						toRelStatus[#toRelStatus + 1] = k
					else
						local firstSeen = DS.OrphanStatusSeenAt[k]
						if not firstSeen then
							DS.OrphanStatusSeenAt[k] = now
						elseif (now - firstSeen) >= statusTTL then
							toRelStatus[#toRelStatus + 1] = k
						end
					end
				end
			end
			for i = 1, #toRelStatus do
				local mid = toRelStatus[i]
				DS.OrphanStatusSeenAt[mid] = nil
				ForceReleaseMobileStatus(mid, 2)
			end
			for k, _ in pairs(DS.OrphanStatusSeenAt) do
				if WindowData.MobileStatus[k] == nil then
					DS.OrphanStatusSeenAt[k] = nil
				end
			end
		end

		-- 3c. Orphan MobileName scan
		if WindowData and type(WindowData.MobileName) == "table" then
			local toRelName = {}
			for k, _ in pairs(WindowData.MobileName) do
				if type(k) == "number" and k > 0 then
					if DS.IsMobileProtected(k) or DS.Managed.MobileName[k] then
						DS.OrphanNameSeenAt[k] = nil
					elseif forceSweep then
						toRelName[#toRelName + 1] = k
					else
						local firstSeen = DS.OrphanNameSeenAt[k]
						if not firstSeen then
							DS.OrphanNameSeenAt[k] = now
						elseif (now - firstSeen) >= nameTTL then
							toRelName[#toRelName + 1] = k
						end
					end
				end
			end
			for i = 1, #toRelName do
				local mid = toRelName[i]
				DS.OrphanNameSeenAt[mid] = nil
				ForceReleaseMobileName(mid, 2)
			end
			for k, _ in pairs(DS.OrphanNameSeenAt) do
				if WindowData.MobileName[k] == nil then
					DS.OrphanNameSeenAt[k] = nil
				end
			end
		end

		-- 3d. [BUG-572] Orphan ItemProperties scan (10s grace)
		if WindowData and type(WindowData.ItemProperties) == "table" then
			local activeProps = nil
			local toRelProps = {}
			for k, _ in pairs(WindowData.ItemProperties) do
				if type(k) == "number" and k > 0 then
					if not activeProps then
						activeProps = BuildActiveItemPropsSet(playerId)
					end
					if activeProps[k] then
						DS.OrphanPropsSeenAt[k] = nil
					elseif forceSweep then
						toRelProps[#toRelProps + 1] = k
					else
						local firstSeen = DS.OrphanPropsSeenAt[k]
						if not firstSeen then
							DS.OrphanPropsSeenAt[k] = now
						elseif (now - firstSeen) >= orphanGrace then
							toRelProps[#toRelProps + 1] = k
						end
					end
				end
			end
			for i = 1, #toRelProps do
				local oid = toRelProps[i]
				DS.OrphanPropsSeenAt[oid] = nil
				ForceReleaseWindowDataEntry(WindowData.ItemProperties, oid, 4)
				if ItemProperties then
					if ItemProperties.PendingRegisteredProps then ItemProperties.PendingRegisteredProps[oid] = nil end
					if ItemProperties.BridgeOwnedProps then ItemProperties.BridgeOwnedProps[oid] = nil end
					if ItemProperties.PendingPropsRetries then ItemProperties.PendingPropsRetries[oid] = nil end
				end
			end
			for k, _ in pairs(DS.OrphanPropsSeenAt) do
				if WindowData.ItemProperties[k] == nil then
					DS.OrphanPropsSeenAt[k] = nil
				end
			end
		end

		-- 3e. [BUG-572] Orphan ContainerWindow scan (10s grace)
		if WindowData and type(WindowData.ContainerWindow) == "table" then
			local activeConts = nil
			local toRelConts = {}
			for k, _ in pairs(WindowData.ContainerWindow) do
				if type(k) == "number" and k > 0 then
					if not activeConts then
						activeConts = BuildActiveContainerSet()
					end
					local isOpenWin = DoesWindowNameExist and DoesWindowNameExist("ContainerWindow_" .. tostring(k))
					if activeConts[k] or isOpenWin then
						DS.OrphanContainerSeenAt[k] = nil
					elseif forceSweep then
						toRelConts[#toRelConts + 1] = k
					else
						local firstSeen = DS.OrphanContainerSeenAt[k]
						if not firstSeen then
							DS.OrphanContainerSeenAt[k] = now
						elseif (now - firstSeen) >= orphanGrace then
							toRelConts[#toRelConts + 1] = k
						end
					end
				end
			end
			for i = 1, #toRelConts do
				local cid = toRelConts[i]
				DS.OrphanContainerSeenAt[cid] = nil
				ForceReleaseWindowDataEntry(WindowData.ContainerWindow, cid, 4)
			end
			for k, _ in pairs(DS.OrphanContainerSeenAt) do
				if WindowData.ContainerWindow[k] == nil then
					DS.OrphanContainerSeenAt[k] = nil
				end
			end
		end

		-- 3f. [BUG-572] Orphan Paperdoll scan (10s grace)
		if WindowData and type(WindowData.Paperdoll) == "table" then
			local toRelPd = {}
			for k, _ in pairs(WindowData.Paperdoll) do
				if type(k) == "number" and k > 0 then
					if IsPaperdollActive(k, playerId) then
						DS.OrphanPaperdollSeenAt[k] = nil
					elseif forceSweep then
						toRelPd[#toRelPd + 1] = k
					else
						local firstSeen = DS.OrphanPaperdollSeenAt[k]
						if not firstSeen then
							DS.OrphanPaperdollSeenAt[k] = now
						elseif (now - firstSeen) >= orphanGrace then
							toRelPd[#toRelPd + 1] = k
						end
					end
				end
			end
			for i = 1, #toRelPd do
				local mid = toRelPd[i]
				DS.OrphanPaperdollSeenAt[mid] = nil
				ForceReleaseWindowDataEntry(WindowData.Paperdoll, mid, 4)
			end
			for k, _ in pairs(DS.OrphanPaperdollSeenAt) do
				if WindowData.Paperdoll[k] == nil then
					DS.OrphanPaperdollSeenAt[k] = nil
				end
			end
		end

		-- 3g. [BUG-572] Orphan HealthBarColor scan (10s grace; never touch protected/on-screen mobiles)
		if WindowData and type(WindowData.HealthBarColor) == "table" then
			local toRelHbc = {}
			for k, _ in pairs(WindowData.HealthBarColor) do
				if type(k) == "number" and k > 0 then
					if DS.IsMobileProtected(k) or DS.Managed.MobileStatus[k] then
						DS.OrphanHbColorSeenAt[k] = nil
					elseif forceSweep then
						toRelHbc[#toRelHbc + 1] = k
					else
						local firstSeen = DS.OrphanHbColorSeenAt[k]
						if not firstSeen then
							DS.OrphanHbColorSeenAt[k] = now
						elseif (now - firstSeen) >= orphanGrace then
							toRelHbc[#toRelHbc + 1] = k
						end
					end
				end
			end
			for i = 1, #toRelHbc do
				local mid = toRelHbc[i]
				DS.OrphanHbColorSeenAt[mid] = nil
				ForceReleaseWindowDataEntry(WindowData.HealthBarColor, mid, 4)
			end
			for k, _ in pairs(DS.OrphanHbColorSeenAt) do
				if WindowData.HealthBarColor[k] == nil then
					DS.OrphanHbColorSeenAt[k] = nil
				end
			end
		end

		-- 3h. [BUG-572] Orphan Spellbook scan (10s grace; excludes existing Spellbook_<k> windows)
		if WindowData and type(WindowData.Spellbook) == "table" then
			local toRelSb = {}
			for k, _ in pairs(WindowData.Spellbook) do
				if type(k) == "number" and k > 0 then
					if DoesWindowNameExist and DoesWindowNameExist("Spellbook_" .. tostring(k)) then
						DS.OrphanSpellbookSeenAt[k] = nil
					elseif forceSweep then
						toRelSb[#toRelSb + 1] = k
					else
						local firstSeen = DS.OrphanSpellbookSeenAt[k]
						if not firstSeen then
							DS.OrphanSpellbookSeenAt[k] = now
						elseif (now - firstSeen) >= orphanGrace then
							toRelSb[#toRelSb + 1] = k
						end
					end
				end
			end
			for i = 1, #toRelSb do
				local sbId = toRelSb[i]
				DS.OrphanSpellbookSeenAt[sbId] = nil
				ForceReleaseWindowDataEntry(WindowData.Spellbook, sbId, 4)
			end
			for k, _ in pairs(DS.OrphanSpellbookSeenAt) do
				if WindowData.Spellbook[k] == nil then
					DS.OrphanSpellbookSeenAt[k] = nil
				end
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

function DS.GetDiagnostics(forceRefresh)
	local nowClk = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if not forceRefresh and DS._DiagCache and (nowClk - (DS._DiagCacheAt or -99)) < 0.50 then
		return DS._DiagCache
	end
	local managedCount = 0
	for _ in pairs(DS.Managed.MobileStatus) do managedCount = managedCount + 1 end
	for _ in pairs(DS.Managed.MobileName)   do managedCount = managedCount + 1 end
	for _ in pairs(DS.Managed.ObjectInfo)   do managedCount = managedCount + 1 end

	local totalMStatus = 0
	local activeMStatus = 0
	if WindowData and type(WindowData.MobileStatus) == "table" then
		for k, _ in pairs(WindowData.MobileStatus) do
			if type(k) == "number" and k > 0 then
				totalMStatus = totalMStatus + 1
				if DS.IsMobileProtected(k) then
					activeMStatus = activeMStatus + 1
				end
			end
		end
	end

	local totalMNames = 0
	local activeMNames = 0
	if WindowData and type(WindowData.MobileName) == "table" then
		for k, _ in pairs(WindowData.MobileName) do
			if type(k) == "number" and k > 0 then
				totalMNames = totalMNames + 1
				if DS.IsMobileProtected(k) then
					activeMNames = activeMNames + 1
				end
			end
		end
	end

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

	local res = {
		mobileStatus          = totalMStatus,
		activeMobileStatus    = activeMStatus,
		transientMobileStatus = math.max(0, totalMStatus - activeMStatus),
		mobileNames           = totalMNames,
		activeMobileNames     = activeMNames,
		transientMobileNames  = math.max(0, totalMNames - activeMNames),
		objectInfo            = totalObj,
		activeObjectInfo      = activeObj,
		bagObjectInfo         = bagObj,
		equipObjectInfo       = equipObj,
		otherActiveObjectInfo = otherObj,
		transientObjectInfo   = math.max(0, totalObj - activeObj),
		itemProps             = CountTableEntries(WindowData and WindowData.ItemProperties),
		managedCount          = managedCount,
	}
	DS._DiagCache   = res
	DS._DiagCacheAt = nowClk
	return res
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
	if string.len(strVal) > 512 then
		strVal = string.sub(strVal, 1, 512)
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
	if Artemis and Artemis.SanitizeWStringForXml then
		return Artemis.SanitizeWStringForXml(wstr, maxLen)
	end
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
-- Note: In Default UI, the 2nd parameter of Interface.GetMobileData(mobileId, doNotRelease) means
-- "do not immediately call UnregisterWindowData on the same line" (NOT permanent pin).
-- DS.GetMobileStatus(mobileId, false) already keeps the subscription alive while on-screen + TTL,
-- and cleanly GCs it once the mobile leaves the screen.
Interface.GetMobileData         = function(mobileId, _doNotRelease)
	return DS.GetMobileStatus(mobileId, false)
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
	-- BUG-498: Never use `cond and a or b` when `a` can be boolean `false` (Lua evaluates `false` as falsy and falls through to `b`)
	local defVal   = fallbackDefault
	if optDef and optDef.default ~= nil then
		defVal = optDef.default
	end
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

----------------------------------------------------------------
-- 7. BUG-572 Phase 1-A Regression Self-Test (Non-destructive)
----------------------------------------------------------------
function DS.RunBug572Phase1ASelfTest()
	local res = { passed = 0, failed = 0, checks = {} }
	local function assertCheck(cond, name)
		if cond then
			res.passed = res.passed + 1
			res.checks[#res.checks + 1] = { name = name, ok = true }
		else
			res.failed = res.failed + 1
			res.checks[#res.checks + 1] = { name = name, ok = false }
		end
	end

	local origRegWd      = RegisterWindowData
	local origUnregWd    = UnregisterWindowData
	local origUpdId      = WindowData and WindowData.UpdateInstanceId
	local origLangType   = SystemData and SystemData.Settings and SystemData.Settings.Language and SystemData.Settings.Language.type
	local origPresetId   = Artemis.Theme and Artemis.Theme.CurrentPresetId
	local origIsLight    = Artemis.Config and Artemis.Config.Theme and Artemis.Config.Theme.IsLightTheme
	local TEST_OID       = 99957201
	local TEST_SB_ID     = 99957202
	local TEST_WIN       = "ArtemisBug572SelfTestWin"
	local TEST_BTN       = "ArtemisBug572SelfTestBtn"
	local TEST_LBL       = "ArtemisBug572SelfTestLbl"
	local TEST_GAUGE     = "ArtemisBug572SelfTestGauge"

	local okRun, runErr = pcall(function()
		-- 1. Login UserSettingsChanged relogin guard (no self-recursion across multiple Login = {} reloads)
		do
			local origCalls = 0
			local mockCppUsc = function()
				origCalls = origCalls + 1
				return true
			end
			local simUsc = mockCppUsc
			local simOrig = nil
			local simWrapper = nil
			local simGuarded = false
			local simConnected = false
			for _ = 1, 3 do
				local simLogin = {}
				if not simOrig or simUsc ~= simWrapper then
					simOrig = simUsc
				end
				simLogin.org_UserSettingsChanged = simOrig
				if not simGuarded or simUsc ~= simWrapper then
					simWrapper = simWrapper or function(...)
						if simConnected then
							return simOrig(...)
						end
						return false
					end
					simGuarded = true
					simUsc = simWrapper
				end
			end
			local rOff = simUsc()
			simConnected = true
			local rOn = simUsc()
			assertCheck(rOff == false and rOn == true and origCalls == 1, "CASE1_LOGIN_USERSETTINGS_NO_SELF_RECURSION")
		end

		-- 2. One-shot async OPL snapshot + UnregisterWindowData + DataStore orphan sweep
		if ItemProperties and WindowData and WindowData.ItemProperties then
			local regCalls, unregCalls, sbUnregCalls = 0, 0, 0
			RegisterWindowData = function(wType, id)
				if id == TEST_OID and wType == WindowData.ItemProperties.Type then
					regCalls = regCalls + 1
					WindowData.ItemProperties[TEST_OID] = {}
					return
				end
				if origRegWd then return origRegWd(wType, id) end
			end
			UnregisterWindowData = function(wType, id)
				if id == TEST_OID and wType == WindowData.ItemProperties.Type then
					unregCalls = unregCalls + 1
					WindowData.ItemProperties[TEST_OID] = nil
					return
				elseif WindowData.Spellbook and id == TEST_SB_ID and wType == WindowData.Spellbook.Type then
					sbUnregCalls = sbUnregCalls + 1
					WindowData.Spellbook[TEST_SB_ID] = nil
					return
				end
				if origUnregWd then return origUnregWd(wType, id) end
			end

			ItemProperties.InvalidateObjectPropsCache(TEST_OID, false)
			WindowData.ItemProperties[TEST_OID] = nil
			local missLine = ItemProperties.GetObjectProperties(TEST_OID, 1, "bug572_test")
			local wasPending = (ItemProperties.PendingRegisteredProps[TEST_OID] ~= nil)
				and (ItemProperties.BridgeOwnedProps[TEST_OID] == true)
			WindowData.ItemProperties[TEST_OID] = {
				PropertiesTids = { 1041000 },
				PropertiesList = { Artemis.W_Raw("Test Blade") },
			}
			WindowData.UpdateInstanceId = TEST_OID
			ItemProperties.OnUpdateItemPropertiesEvent()
			local cachedSnap = ItemProperties.CachedObjectProps[TEST_OID]
			local hitLine    = ItemProperties.GetObjectProperties(TEST_OID, 1, "bug572_test")
			assertCheck(
				missLine == nil
					and wasPending
					and regCalls == 1
					and unregCalls == 1
					and cachedSnap ~= nil
					and hitLine ~= nil
					and ItemProperties.PendingRegisteredProps[TEST_OID] == nil
					and ItemProperties.BridgeOwnedProps[TEST_OID] == nil,
				"CASE2A_ASYNC_ONESHOT_OPL_SNAPSHOT_AND_UNREGISTER"
			)
			ItemProperties.InvalidateObjectPropsCache(TEST_OID, false)

			if WindowData.Spellbook then
				WindowData.Spellbook[TEST_SB_ID] = { firstSpellNum = 1 }
				DS.RunGarbageCollection(true)
				assertCheck(
					sbUnregCalls >= 1 and WindowData.Spellbook[TEST_SB_ID] == nil,
					"CASE2B_DATASTORE_ORPHAN_SPELLBOOK_SWEEP"
				)
			end
		end

		-- 3. UI.CreateWindow + child Button / Label / Gauge -> UI.DestroyWindow leaves 0 metadata entries
		local UI = Artemis.UI
		if UI and UI.CreateWindow and UI.DestroyWindow and CreateWindowFromTemplate and DoesWindowNameExist then
			UI.CreateWindow(TEST_WIN, { width = 160, height = 80, visible = false, savePos = false })
			UI.CreateButton(TEST_WIN, TEST_BTN, { width = 60, height = 22, text = "OK" })
			UI.CreateLabel(TEST_WIN, TEST_LBL, { width = 80, height = 18, text = "120/120" })
			UI.CreateGauge(TEST_WIN, TEST_GAUGE, { width = 100, height = 16, rightText = "100%" })
			UI.SetText(TEST_LBL, "120/120", { r = 240, g = 245, b = 250 })
			UI.UpdateGauge(TEST_GAUGE, 50, 100, "50%", { r = 34, g = 197, b = 94, a = 0.95 })
			local hadAllBefore = (UI.Windows[TEST_WIN] ~= nil)
				and (UI.Buttons[TEST_BTN] ~= nil)
				and (UI.Labels[TEST_LBL] ~= nil)
				and (UI.Gauges[TEST_GAUGE] ~= nil)
				and (UI._LabelColorKey[TEST_LBL] ~= nil)
			UI.DestroyWindow(TEST_WIN)
			assertCheck(
				hadAllBefore
					and UI.Windows[TEST_WIN] == nil
					and UI.Buttons[TEST_BTN] == nil
					and UI.Labels[TEST_LBL] == nil
					and UI.Gauges[TEST_GAUGE] == nil
					and UI._LabelColorKey[TEST_LBL] == nil
					and UI._LabelColorKey[TEST_BTN .. "Label"] == nil
					and UI._LabelColorKey[TEST_GAUGE .. "LeftText"] == nil
					and UI._LabelColorKey[TEST_GAUGE .. "RightText"] == nil
					and UI._WindowChildren[TEST_WIN] == nil,
				"CASE3_UI_DESTROY_WINDOW_ZERO_LEAK"
			)
		end

		-- 4. Artemis.W JP/EN W_LOC_CACHE + pure ASCII fast path + LeadSymbol preservation + TM.AdaptColor 0-alloc
		local Loc = Artemis.Locale
		if Loc and Artemis.W then
			local langTbl = SystemData and SystemData.Settings and SystemData.Settings.Language
			local jpnId = (langTbl and langTbl.LANGUAGE_JPN) or 2
			local enuId = (langTbl and langTbl.LANGUAGE_ENU) or 1
			if langTbl then langTbl.type = jpnId end
			local jaDiag = Artemis.S(Artemis.W("状態診断"))
			local jaSymW = Artemis.W("★ 表示する監視メーターの追加・選択")
			local symHit1 = Loc.LookupWStringLeadSymbol(jaSymW)
			Loc._WLeadSymCache = {}
			Loc._WLeadSymCacheCount = 0
			local jaSymW2 = Artemis.W("★ 表示する監視メーターの追加・選択")
			local symHit2 = Loc.LookupWStringLeadSymbol(jaSymW2)

			if langTbl then langTbl.type = enuId end
			local enDiag = Artemis.S(Artemis.W("状態診断"))
			local enAsc  = Loc.TranslateSingle("120/120")
			local enRep  = Loc.TranslateSingle("Repeat 3 | Heal")

			local sampleCol = { r = 240, g = 245, b = 250, a = 1.0 }
			if Artemis.Config and Artemis.Config.Theme then
				Artemis.Config.Theme.IsLightTheme = false
			end
			local darkOut = Artemis.Theme and Artemis.Theme.AdaptColor(sampleCol, { r = 18, g = 24, b = 34 }) or sampleCol

			assertCheck(
				jaDiag == "状態診断"
					and enDiag == "Diagnostics"
					and enAsc == "120/120"
					and enRep == "Rep 3 | Heal"
					and symHit1 ~= nil
					and symHit2 ~= nil
					and darkOut == sampleCol,
				"CASE4_ARTEMIS_W_CACHE_ASCII_LEADSYM_AND_ADAPTCOLOR"
			)
		end
	end)

	RegisterWindowData   = origRegWd
	UnregisterWindowData = origUnregWd
	if WindowData then WindowData.UpdateInstanceId = origUpdId end
	if SystemData and SystemData.Settings and SystemData.Settings.Language and origLangType ~= nil then
		SystemData.Settings.Language.type = origLangType
	end
	if Artemis.Config and Artemis.Config.Theme and origIsLight ~= nil then
		Artemis.Config.Theme.IsLightTheme = origIsLight
	end
	if Artemis.Theme and origPresetId then
		Artemis.Theme.CurrentPresetId = origPresetId
	end
	if Artemis.UI and DoesWindowNameExist and DoesWindowNameExist(TEST_WIN) then
		pcall(Artemis.UI.DestroyWindow, TEST_WIN)
	end

	if not okRun then
		res.failed = res.failed + 1
		res.checks[#res.checks + 1] = { name = "RUNTIME_ERROR: " .. tostring(runErr), ok = false }
	end
	return res
end



