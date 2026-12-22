----------------------------------------------------------------
-- Artemis Reserve Gate (RG) & Unified Item-Action Queue Engine
-- File: Core/ActionGateEngine.lua
--
-- Provides two coordinated kernel services:
-- 1. Combat Reserve Gate (C++ MacroAction TYPE_DELAY 60.0s -> 0.01s)
-- 2. Unified Server-Safe Item-Action Queue (Organizer, Restock,
--    LootAll, Dress/Undress, Scavenger) with O(1) deduplication,
--    combat/cursor Auto-Yield, and live ACT GATE tachometer telemetry.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.ActionGate = Artemis.ActionGate or {}
ArtemisActionGate = Artemis.ActionGate

local Gate = Artemis.ActionGate
Gate.ActiveState      = Gate.ActiveState or nil
Gate.Queue            = Gate.Queue or {}
Gate.PendingKeys      = Gate.PendingKeys or {}
Gate.InFlight         = Gate.InFlight or {} -- [typeKey] = reservedQty for Restock delta tracking
Gate.NextActionTime   = Gate.NextActionTime or 0
Gate.BatchTotal       = Gate.BatchTotal or 0
Gate.BatchCompleted   = Gate.BatchCompleted or 0
Gate.ActiveJobLabel   = Gate.ActiveJobLabel or ""
Gate.LastPauseReason   = nil
Gate.LastDispatchedJob = nil
Gate.LastDelayNotifyAt = 0
Gate.LastObjectUseAt   = Gate.LastObjectUseAt or 0
Gate.EvtWinName        = "ArtemisActionGateEvtWin"
Gate.Listeners         = Gate.Listeners or {}
Gate.EventsRegistered  = Gate.EventsRegistered or false

local MAX_QUEUE_SIZE = 250

local function NowSec()
	if Interface and type(Interface.TimeSinceLogin) == "number" then
		return Interface.TimeSinceLogin
	end
	if Artemis.Scheduler and type(Artemis.Scheduler.TotalTime) == "number" then
		return Artemis.Scheduler.TotalTime
	end
	return 0
end

----------------------------------------------------------------
-- 0. Module Settings Schema ("ActionGate")
----------------------------------------------------------------
function Gate.GetMoveIntervalSec()
	local ms = 1100
	if Artemis.Settings and Artemis.Settings.Get then
		ms = tonumber(Artemis.Settings.Get("ActionGate", "MoveIntervalMs", 1100)) or 1100
	end
	if ms < 700 then ms = 700 end
	if ms > 2000 then ms = 2000 end
	return ms / 1000.0
end

function Gate.RegisterSettingsSchema()
	if not Artemis.Settings or not Artemis.Settings.RegisterModule then
		return
	end
	Artemis.Settings.RegisterModule("ActionGate", {
		title = "エージェント / 自動回収",
		order = 35,
	}, {
		{
			key       = "MoveIntervalMs",
			label     = "① アイテム連続移動の送信間隔",
			shortDesc = "サーバー制限（お待ちください）を防ぐ安全間隔（標準: 1100ms）",
			desc      = "整理・一括回収・補充・早着替え・地面回収でアイテムを1個ずつ移動する際のパケット送信間隔です。OSIサーバーの1.0秒アクション遅延に合わせて標準 1100ms で安全に連続移動します。回線遅延が大きい環境では 1250ms〜1500ms を推奨します。",
			type      = "number",
			default   = 1100,
			choices   = { 900, 1100, 1250, 1500 },
		},
		{
			key       = "PauseOnTargetCursor",
			label     = "② ターゲットカーソル出現中は自動一時停止",
			shortDesc = "回復・攻撃呪文のターゲット指定を邪魔しない安全保護",
			desc      = "呪文やスキルのターゲットカーソルが出ている間、および手動でアイテムを掴んでいる間はキューの送出を自動的に一時停止し、操作完了後に再開します。",
			type      = "boolean",
			default   = true,
		},
		{
			key       = "PauseInWarMode",
			label     = "③ 戦闘態勢（WARモード）中は自動一時停止",
			shortDesc = "ONにすると戦闘中の意図しないアイテム移動を完全抑止",
			desc      = "ON にすると、プレイヤーが WAR（戦闘）モードの間は自動回収・整理キューを一時停止し、PEACE モードに戻った時点で再開します。",
			type      = "boolean",
			default   = false,
		},
		{
			key       = "AutoOrganizeCorpse",
			label     = "④ 棺桶（死体）を開いた時に自動で整理・回収を実行",
			shortDesc = "アクティブな『整理・回収』リストの一致品を自動で拾う",
			desc      = "ON にすると、モンスター等の死体（棺桶）を開いた瞬間に現在選択中の『整理・回収 (Organizer)』プロファイルを実行し、登録済みアイテムや条件一致装備を自動でキューへ積みます。",
			type      = "boolean",
			default   = false,
		},
		{
			key       = "AutoVendorAgent",
			label     = "⑤ NPCベンダー売買画面を開いた時にリストを自動入力",
			shortDesc = "購入・売却画面を開いた瞬間に登録リスト数を買い物かごへ反映",
			desc      = "ON にすると、NPCベンダーの購入（Buy）または売却（Sell）ガンプを開いた際、選択中の自動売買プロファイルの数量を即座に入力します（最終確定ボタンを押すまでは決済されません）。",
			type      = "boolean",
			default   = false,
		},
		{
			key       = "ScavengerEnabled",
			label     = "⑥ 地面自動回収（スカベンジャー）を有効にする",
			shortDesc = "足元（2マス以内）にある登録済みアイテムを自動回収",
			desc      = "ON にすると、Ctrl+Shift ハンドル検知時やカーソル通過時に足元2マス以内の登録アイテムを検知して自動で回収キューへ追加します。",
			type      = "boolean",
			default   = false,
			onChange  = function()
				if Artemis.Agents and Artemis.Agents.OnSettingsChanged then
					pcall(Artemis.Agents.OnSettingsChanged)
				end
			end,
		},
	})
end

----------------------------------------------------------------
-- 1. Initialize Gate Engine on 0ms FrameTick
----------------------------------------------------------------
function Gate.Initialize()
	Gate.RegisterSettingsSchema()

	-- BUG-082: One-time safe migration from legacy 600ms..850ms to OSI-safe 1100ms default
	local DS = Artemis and Artemis.DataStore
	if DS and DS.LoadBoolean and DS.SaveBoolean and Artemis.Settings and Artemis.Settings.Get and Artemis.Settings.Set then
		if DS.LoadBoolean("ActionGate_MoveIntV2", false) ~= true then
			local curMs = tonumber(Artemis.Settings.Get("ActionGate", "MoveIntervalMs", 1100)) or 1100
			if curMs <= 850 then
				Artemis.Settings.Set("ActionGate", "MoveIntervalMs", 1100)
			end
			DS.SaveBoolean("ActionGate_MoveIntV2", true)
		end
	end

	if not Gate.EventsRegistered and SystemData and SystemData.Events then
		ArtemisActionGate = Gate
		local eWin = Gate.EvtWinName
		if eWin and not DoesWindowNameExist(eWin) then
			pcall(CreateWindowFromTemplate, eWin, "ArtemisCardTemplate", "Root")
		end
		if eWin and DoesWindowNameExist(eWin) then
			WindowSetDimensions(eWin, 1, 1)
			WindowSetAlpha(eWin, 0.0)
			if WindowSetHandleInput then WindowSetHandleInput(eWin, false) end
			WindowSetShowing(eWin, false)
			if SystemData.Events.OBJECT_DELAY_TIME then
				pcall(WindowRegisterEventHandler, eWin, SystemData.Events.OBJECT_DELAY_TIME, "ArtemisActionGate.OnObjectDelayEvent")
			end
			if SystemData.Events.TEXT_ARRIVED then
				pcall(WindowRegisterEventHandler, eWin, SystemData.Events.TEXT_ARRIVED, "ArtemisActionGate.OnTextArrived")
			end
		elseif SystemData.Events.OBJECT_DELAY_TIME then
			WindowRegisterEventHandler("Root", SystemData.Events.OBJECT_DELAY_TIME, "ArtemisActionGate.OnObjectDelayEvent")
		end
		Gate.EventsRegistered = true
	end

	if Artemis.Scheduler then
		Artemis.Scheduler.Register("ActionGateEngine", "frame", Gate.OnFrameTick)
	end
end

-- BUG-082 / BUG-302 / BUG-461: Server-rejection backoff + auto-retry strictly from real TEXT_ARRIVED rejections.
-- Manual single-item loot / itemMove uses tiered short backoff (0.35s -> 0.50s -> 0.65s, up to 3x); batch agents keep safe 1.25s (up to 2x).
function Gate.NotifyServerActionDelay(sourceTag)
	local now = NowSec()
	local isTextReject = (sourceTag == "text_arrived")
	local throttled = (now - (tonumber(Gate.LastDelayNotifyAt) or 0)) < 0.15

	local last = Gate.LastDispatchedJob
	local lastRecent = (last and last.job and (now - (tonumber(last.dispatchedAt) or 0)) <= 1.10) == true
	if last and not lastRecent then
		-- BUG-461: Purge stale LastDispatchedJob so unrelated later "wait" messages never falsely lock the gate
		Gate.LastDispatchedJob = nil
		last = nil
	end
	if not lastRecent and #Gate.Queue == 0 then
		return false
	end

	local backoffSec = 1.25
	if not lastRecent and #Gate.Queue > 0 then
		local headCat = Gate.Queue[1] and Gate.Queue[1].category
		if headCat == "manualLoot" then
			backoffSec = 0.35
		end
	end

	local retried = false
	local lastCat = (lastRecent and last.job.category) or nil
	local isFastManualCat = (lastCat == "manualLoot" or lastCat == "itemMove")

	if not throttled then
		Gate.LastDelayNotifyAt = now
		if isTextReject and lastRecent then
			local job = last.job
			local cat = job.category
			local retryableCat = (cat == "manualLoot" or cat == "restock" or cat == "organizer" or cat == "itemMove")
			local maxRetries = isFastManualCat and 3 or 2
			if retryableCat and (tonumber(job.retryCount) or 0) < maxRetries then
				job.retryCount = (tonumber(job.retryCount) or 0) + 1
				if isFastManualCat then
					if job.retryCount == 1 then
						backoffSec = 0.35
					elseif job.retryCount == 2 then
						backoffSec = 0.50
					else
						backoffSec = 0.65
					end
				end
				Gate.LastDispatchedJob = nil
				if job.key and job.key ~= "" then
					Gate.PendingKeys[job.key] = true
				end
				if job.inFlightKey and job.inFlightQty then
					Gate.AddInFlight(job.inFlightKey, job.inFlightQty)
				end
				if Gate.BatchCompleted > 0 then
					Gate.BatchCompleted = Gate.BatchCompleted - 1
				end
				table.insert(Gate.Queue, 1, job)
				retried = true
			elseif isFastManualCat then
				backoffSec = 0.65
			end
		elseif isFastManualCat then
			backoffSec = 0.35
		end
	elseif isFastManualCat then
		backoffSec = 0.35
	end

	local minNext = now + backoffSec
	if retried and isFastManualCat then
		-- BUG-462: Cancel the failed dispatch cooldown so short retry (0.35/0.50/0.65s) actually takes effect
		Gate.NextActionTime = minNext
	elseif Gate.NextActionTime < minNext then
		Gate.NextActionTime = minNext
	end
	if retried then
		Gate.NotifyListeners()
		return true
	end
	return false
end

-- BUG-302: OBJECT_DELAY_TIME fires routinely on chest double-click / lockpick use; NEVER lock the gate for 1.25s
-- or falsely retry LastDispatchedJob. Record timestamp only as a light cushion for automated batch agents.
function Gate.OnObjectDelayEvent()
	Gate.LastObjectUseAt = NowSec()
end

function Gate.OnTextArrived()
	-- BUG-461: Purge stale LastDispatchedJob (> 1.10s) and fast early-exit when idle
	if Gate.LastDispatchedJob then
		local now = NowSec()
		if (not Gate.LastDispatchedJob.job) or (now - (tonumber(Gate.LastDispatchedJob.dispatchedAt) or 0)) > 1.10 then
			Gate.LastDispatchedJob = nil
		end
	end
	if not Gate.LastDispatchedJob and #Gate.Queue == 0 then
		return
	end
	-- BUG-461: Inspect system-origin messages only (ignore player/NPC chat channels)
	local f = SystemData and SystemData.ChatLogFilters
	local sysChan = f and tonumber(f.SYSTEM)
	local chanId  = SystemData and tonumber(SystemData.TextChannelID)
	local srcId   = (SystemData and tonumber(SystemData.TextSourceID)) or 0
	local isSysChan = (sysChan ~= nil and chanId == sysChan)
	if not isSysChan then
		if srcId ~= 0 then
			return
		end
		if f and chanId ~= nil and (
			chanId == f.SAY or chanId == f.WHISPER or chanId == f.YELL or chanId == f.EMOTE
			or chanId == f.PARTY or chanId == f.GUILD or chanId == f.ALLIANCE
			or chanId == f.GLOBAL_CHAT or chanId == f.CUSTOM or chanId == f.TELL_SEND
		) then
			return
		end
	end
	local rawW = SystemData and SystemData.Text
	if not rawW or rawW == L"" then
		return
	end
	local txt = ""
	if Artemis and Artemis.S then
		txt = Artemis.S(rawW) or ""
	elseif WStringToString then
		txt = WStringToString(rawW) or ""
	end
	if txt == "" then return end
	local low = string.lower(txt)
	if string.find(txt, "動作が完了するまでお待ちください", 1, true)
		or string.find(txt, "少しお待ちください", 1, true)
		or string.find(low, "you must wait to perform another action", 1, true) then
		Gate.NotifyServerActionDelay("text_arrived")
	end
end

----------------------------------------------------------------
-- 2. Listener & Status Helpers (Event-Driven UI Updates)
----------------------------------------------------------------
function Gate.RegisterListener(listenerId, callbackFn)
	if type(listenerId) == "string" and type(callbackFn) == "function" then
		Gate.Listeners[listenerId] = callbackFn
	end
end

function Gate.UnregisterListener(listenerId)
	if type(listenerId) == "string" then
		Gate.Listeners[listenerId] = nil
	end
end

function Gate.NotifyListeners()
	for id, fn in pairs(Gate.Listeners) do
		Artemis.SafeCall("GateListener:" .. tostring(id), fn)
	end
end

function Gate.IsBusy()
	return (#Gate.Queue > 0)
end

function Gate.IsWarModePauseActive()
	if not (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.InWarMode == true) then
		return false
	end
	if Artemis.Settings and Artemis.Settings.Get then
		return (Artemis.Settings.Get("ActionGate", "PauseInWarMode", false) == true)
	end
	return false
end

function Gate.HasWarExemptJob()
	for i = 1, #Gate.Queue do
		local j = Gate.Queue[i]
		if j and j.ignoreWarPause then
			return true
		end
	end
	return false
end

Gate.PausePredicates = Gate.PausePredicates or {}

function Gate.RegisterPausePredicate(id, fn)
	if type(id) == "string" and id ~= "" and type(fn) == "function" then
		Gate.PausePredicates[id] = fn
	end
end

function Gate.UnregisterPausePredicate(id)
	if type(id) == "string" then
		Gate.PausePredicates[id] = nil
	end
end

function Gate.GetPauseReason()
	if Gate.ActiveState ~= nil then
		return "コンボ待機中"
	end
	if Gate.PausePredicates then
		for _, fn in pairs(Gate.PausePredicates) do
			if type(fn) == "function" then
				local okP, reason = pcall(fn)
				if okP and reason then
					return (type(reason) == "string" and reason ~= "") and reason or "アクション待機中"
				end
			end
		end
	end
	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE then
		return "ドラッグ操作中"
	end
	local pauseCursor = true
	if Artemis.Settings and Artemis.Settings.Get then
		pauseCursor = (Artemis.Settings.Get("ActionGate", "PauseOnTargetCursor", true) == true)
	end
	if pauseCursor and WindowData and WindowData.Cursor and WindowData.Cursor.target == true then
		return "ターゲット指定中"
	end
	if Gate.IsWarModePauseActive() and not Gate.HasWarExemptJob() then
		return "戦闘中ポーズ"
	end
	return nil
end

function Gate.GetStatus()
	local qLen    = #Gate.Queue
	local now     = NowSec()
	local waitSec = math.max(0, (tonumber(Gate.NextActionTime) or 0) - now)
	local pReason = (qLen > 0) and Gate.GetPauseReason() or nil
	return {
		queued       = qLen,
		queueCount   = qLen,
		busy         = (qLen > 0),
		total        = Gate.BatchTotal,
		completed    = Gate.BatchCompleted,
		waitSec      = waitSec,
		label        = Gate.ActiveJobLabel or "",
		pauseReason  = pReason,
		pausedReason = pReason,
	}
end

----------------------------------------------------------------
-- 3. Unified Item-Action Queue API (Enqueue / Reserve / Stop)
----------------------------------------------------------------
function Gate.AddInFlight(resKey, qty)
	if not resKey or not qty or qty <= 0 then return end
	Gate.InFlight[resKey] = (Gate.InFlight[resKey] or 0) + qty
end

function Gate.ConsumeInFlight(resKey, qty)
	if not resKey or not qty or qty <= 0 then return end
	local cur = (Gate.InFlight[resKey] or 0) - qty
	if cur <= 0 then
		Gate.InFlight[resKey] = nil
	else
		Gate.InFlight[resKey] = cur
	end
end

function Gate.GetInFlight(destOrKey, objType, hueId)
	if objType == nil then
		return (destOrKey and Gate.InFlight[destOrKey]) or 0
	end
	local destId = tonumber(destOrKey) or 0
	local oType  = tonumber(objType) or 0
	local oHue   = (hueId ~= nil) and tonumber(hueId) or -1
	local sum    = 0
	for i = 1, #Gate.Queue do
		local m = Gate.Queue[i] and Gate.Queue[i].inFlightMeta
		if m and m.destId == destId and m.objType == oType and (oHue == -1 or m.hueId == oHue) then
			sum = sum + (tonumber(m.qty) or 0)
		end
	end
	return sum
end

-- Enqueue(category, dedupKey, actionFn, opts)
-- actionFn() should return false if skipped without sending a server packet,
-- or true/nil when a server action packet was dispatched.
function Gate.Enqueue(category, dedupKey, actionFn, opts)
	if type(actionFn) ~= "function" then
		return false
	end
	if #Gate.Queue >= MAX_QUEUE_SIZE then
		return false
	end

	local key = tostring(dedupKey or "")
	if key ~= "" and Gate.PendingKeys[key] then
		return false
	end

	if #Gate.Queue == 0 then
		Gate.BatchTotal     = 0
		Gate.BatchCompleted = 0
	end

	if key ~= "" then
		Gate.PendingKeys[key] = true
	end

	local o = (type(opts) == "table") and opts or {}
	if o.inFlightKey and o.inFlightQty and o.inFlightQty > 0 then
		Gate.AddInFlight(o.inFlightKey, o.inFlightQty)
	end

	local cat = category or "itemMove"
	local job = {
		category       = cat,
		key            = key,
		fn             = actionFn,
		label          = o.label or "",
		priority       = o.priority or "normal",
		inFlightKey    = o.inFlightKey,
		inFlightQty    = o.inFlightQty,
		inFlightMeta   = o.inFlightMeta,
		ignoreWarPause = (o.ignoreWarPause == true) or (cat == "dress" or cat == "undress" or cat == "manualLoot"),
		retryOnFalse   = (o.retryOnFalse == true),
		retryCount     = 0,
		enqueuedAt     = NowSec(),
	}

	if o.priority == "high" then
		-- Keep FIFO click order among high-priority manual jobs while staying ahead of normal batch jobs
		local insertIdx = 1
		while insertIdx <= #Gate.Queue and Gate.Queue[insertIdx] and Gate.Queue[insertIdx].priority == "high" do
			insertIdx = insertIdx + 1
		end
		table.insert(Gate.Queue, insertIdx, job)
	else
		table.insert(Gate.Queue, job)
	end
	Gate.BatchTotal = Gate.BatchTotal + 1
	if o.label and o.label ~= "" then
		Gate.ActiveJobLabel = o.label
	end

	Gate.NotifyListeners()

	-- BUG-302: 0ms immediate dispatch for manual single-item loot when idle and unpaused
	if (o.immediateIfIdle == true or cat == "manualLoot") and #Gate.Queue == 1 then
		local now = NowSec()
		if now >= (tonumber(Gate.NextActionTime) or 0) and Gate.GetPauseReason() == nil then
			Gate.OnFrameTick(0)
		end
	end
	return true
end

function Gate.ClearQueue()
	local count    = #Gate.Queue
	local hadItems = (count > 0)
	Gate.Queue          = {}
	Gate.PendingKeys    = {}
	Gate.InFlight       = {}
	Gate.BatchTotal     = 0
	Gate.BatchCompleted = 0
	Gate.ActiveJobLabel    = ""
	Gate.LastPauseReason   = nil
	Gate.LastDispatchedJob = nil
	if hadItems then
		Gate.NotifyListeners()
	end
	return count
end

Gate.StopAll = Gate.ClearQueue

----------------------------------------------------------------
-- 4. Combat Reserve Gate (C++ MacroAction TYPE_DELAY 60.0s -> 0.01s)
----------------------------------------------------------------
function Gate.OpenDelayGate(macroIndex, delayStepIndex, optionalNextStepIndex, optionalNewId)
	if not SystemData or not SystemData.MacroSystem then
		return false
	end
	local macroBarId = SystemData.MacroSystem.STATIC_MACRO_ID
	local releaseSec = (Artemis.Config and Artemis.Config.Combat and Artemis.Config.Combat.GateReleaseSeconds) or 0.01

	if optionalNextStepIndex and optionalNewId and UserActionSetId then
		pcall(UserActionSetId, macroBarId, macroIndex, optionalNextStepIndex, optionalNewId)
	end

	if UserActionDelaySetDelay then
		pcall(UserActionDelaySetDelay, macroBarId, macroIndex, delayStepIndex, releaseSec)
		return true
	end
	return false
end

function Gate.ResetDelayGate(macroIndex, delayStepIndex)
	if not SystemData or not SystemData.MacroSystem then
		return
	end
	local macroBarId = SystemData.MacroSystem.STATIC_MACRO_ID
	local holdSec = (Artemis.Config and Artemis.Config.Combat and Artemis.Config.Combat.GateHoldSeconds) or 60.0
	if UserActionDelaySetDelay then
		pcall(UserActionDelaySetDelay, macroBarId, macroIndex, delayStepIndex, holdSec)
	end
end

function Gate.StartSequence(sequenceOpts)
	if type(sequenceOpts) ~= "table" then
		return
	end
	local holdSec = (Artemis.Config and Artemis.Config.Combat and Artemis.Config.Combat.GateHoldSeconds) or 60.0
	if sequenceOpts.macroIndex and sequenceOpts.gateStep then
		Gate.ResetDelayGate(sequenceOpts.macroIndex, sequenceOpts.gateStep)
	end

	Gate.ActiveState = {
		macroIndex   = sequenceOpts.macroIndex,
		targetId     = sequenceOpts.targetId or 0,
		gateStep     = sequenceOpts.gateStep or 3,
		nextStep     = sequenceOpts.nextStep or 4,
		nextSpell    = sequenceOpts.nextSpell,
		delaySec     = tonumber(sequenceOpts.delaySec) or 1.95,
		phase        = "WAIT_FIRST_CURSOR",
		elapsed      = 0,
		holdSec      = holdSec,
	}
end

function Gate.CancelSequence()
	if Gate.ActiveState and Gate.ActiveState.macroIndex and Gate.ActiveState.gateStep then
		Gate.ResetDelayGate(Gate.ActiveState.macroIndex, Gate.ActiveState.gateStep)
	end
	Gate.ActiveState = nil
end

----------------------------------------------------------------
-- 5. 0ms Frame Tick: Reserve Gate + Server-Safe Item Queue
----------------------------------------------------------------
function Gate.OnFrameTick(dt)
	-- Part A: Combat Reserve Gate Sequence (Highest Priority)
	local st = Gate.ActiveState
	if st then
		st.elapsed = st.elapsed + (tonumber(dt) or 0)
		if st.elapsed > 8.0 then
			Gate.CancelSequence()
		elseif st.phase == "WAIT_FIRST_CURSOR" then
			if WindowData and WindowData.Cursor and WindowData.Cursor.target == true then
				if st.targetId and st.targetId > 0 and HandleSingleLeftClkTarget then
					HandleSingleLeftClkTarget(st.targetId)
				end
				st.phase   = "WAIT_GATE_DELAY"
				st.elapsed = 0
			end
		elseif st.phase == "WAIT_GATE_DELAY" then
			if st.elapsed >= st.delaySec then
				Gate.OpenDelayGate(st.macroIndex, st.gateStep, st.nextStep, st.nextSpell)
				st.phase   = "WAIT_SECOND_CURSOR"
				st.elapsed = 0
			end
		elseif st.phase == "WAIT_SECOND_CURSOR" then
			if WindowData and WindowData.Cursor and WindowData.Cursor.target == true then
				if st.targetId and st.targetId > 0 and HandleSingleLeftClkTarget then
					HandleSingleLeftClkTarget(st.targetId)
				end
				Gate.ResetDelayGate(st.macroIndex, st.gateStep)
				Gate.ActiveState = nil
			end
		end
		return
	end

	-- Part B: Fast early-exit when Item Queue is empty (0.00ms steady-state CPU!)
	local qLen = #Gate.Queue
	if qLen == 0 then
		return
	end

	-- Auto-Yield Check: Never interrupt manual drag, target cursor, or War Mode (if configured)
	local pauseReason = Gate.GetPauseReason()
	if pauseReason ~= Gate.LastPauseReason then
		Gate.LastPauseReason = pauseReason
		Gate.NotifyListeners()
	end
	if pauseReason ~= nil then
		return
	end

	local now = NowSec()
	if now < Gate.NextActionTime then
		return
	end

	-- Pop and execute up to 4 skipped/no-op jobs per tick, stopping as soon as 1 real packet is sent
	local warPaused  = Gate.IsWarModePauseActive()
	local stepBudget = 4
	while #Gate.Queue > 0 and stepBudget > 0 do
		stepBudget = stepBudget - 1
		local popIdx = 1
		if warPaused then
			popIdx = 0
			for i = 1, #Gate.Queue do
				if Gate.Queue[i] and Gate.Queue[i].ignoreWarPause then
					popIdx = i
					break
				end
			end
			if popIdx == 0 then
				break
			end
		end
		local peekJob = Gate.Queue[popIdx]
		-- BUG-302: Light 0.40s post-object-use cushion ONLY for automated batch categories (never blocks manualLoot)
		if peekJob and (peekJob.category == "organizer" or peekJob.category == "restock" or peekJob.category == "scavenger") then
			local cushionUntil = (tonumber(Gate.LastObjectUseAt) or 0) + 0.40
			if now < cushionUntil then
				break
			end
		end
		local job = table.remove(Gate.Queue, popIdx)
		if job.key and job.key ~= "" then
			Gate.PendingKeys[job.key] = nil
		end
		if job.inFlightKey and job.inFlightQty then
			Gate.ConsumeInFlight(job.inFlightKey, job.inFlightQty)
		end
		if job.label and job.label ~= "" then
			Gate.ActiveJobLabel = job.label
		end

		local ok, sentPacket = pcall(job.fn)
		if ok and sentPacket == false and job.retryOnFalse and (tonumber(job.retryCount) or 0) < 2 then
			job.retryCount = (tonumber(job.retryCount) or 0) + 1
			if job.key and job.key ~= "" then
				Gate.PendingKeys[job.key] = true
			end
			if job.inFlightKey and job.inFlightQty then
				Gate.AddInFlight(job.inFlightKey, job.inFlightQty)
			end
			table.insert(Gate.Queue, 1, job)
			Gate.NextActionTime = math.max(Gate.NextActionTime, now + 1.15)
			Gate.LastDispatchedJob = nil
			Gate.NotifyListeners()
			return
		end

		Gate.BatchCompleted = Gate.BatchCompleted + 1

		if #Gate.Queue == 0 then
			Gate.ActiveJobLabel = ""
			Gate.LastPauseReason = nil
		end

		if ok and sentPacket ~= false then
			Gate.LastDispatchedJob = {
				job          = job,
				dispatchedAt = now,
			}
			-- BUG-461 / BUG-462: Separate manual right-click loot interval (<= 1.00s for OSI 1s action delay) from automated batch interval (default 1100ms)
			local intervalSec = Gate.GetMoveIntervalSec()
			if job.category == "manualLoot" then
				intervalSec = math.min(intervalSec, 1.00)
			end
			Gate.NextActionTime = now + intervalSec
			Gate.NotifyListeners()
			return
		end
	end

	Gate.NotifyListeners()
end
