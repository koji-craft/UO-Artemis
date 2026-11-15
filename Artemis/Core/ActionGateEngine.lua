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
Gate.LastPauseReason  = nil
Gate.Listeners        = Gate.Listeners or {}
Gate.EventsRegistered = Gate.EventsRegistered or false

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
	local ms = 600
	if Artemis.Settings and Artemis.Settings.Get then
		ms = tonumber(Artemis.Settings.Get("ActionGate", "MoveIntervalMs", 600)) or 600
	end
	if ms < 450 then ms = 450 end
	if ms > 1500 then ms = 1500 end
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
			shortDesc = "サーバー制限（You must wait...）を防ぐ安全間隔（標準: 600ms）",
			desc      = "整理・一括回収・補充・早着替え・地面回収でアイテムを1個ずつ移動する際のパケット送信間隔です。標準の 600ms で回線負荷と行動制限警告を安全に回避します。回線遅延が大きい環境では 700ms〜850ms を推奨します。",
			type      = "number",
			default   = 600,
			choices   = { 500, 600, 700, 850 },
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

	if not Gate.EventsRegistered and SystemData and SystemData.Events and SystemData.Events.OBJECT_DELAY_TIME then
		ArtemisActionGate = Gate
		WindowRegisterEventHandler("Root", SystemData.Events.OBJECT_DELAY_TIME, "ArtemisActionGate.OnObjectDelayEvent")
		Gate.EventsRegistered = true
	end

	if Artemis.Scheduler then
		Artemis.Scheduler.Register("ActionGateEngine", "frame", Gate.OnFrameTick)
	end
end

function Gate.OnObjectDelayEvent()
	local now = NowSec()
	local minNext = now + 0.40
	if Gate.NextActionTime < minNext then
		Gate.NextActionTime = minNext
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

function Gate.GetPauseReason()
	if Gate.ActiveState ~= nil then
		return "コンボ待機中"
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
		inFlightKey    = o.inFlightKey,
		inFlightQty    = o.inFlightQty,
		inFlightMeta   = o.inFlightMeta,
		ignoreWarPause = (o.ignoreWarPause == true) or (cat == "dress" or cat == "undress"),
		enqueuedAt     = NowSec(),
	}

	if o.priority == "high" then
		table.insert(Gate.Queue, 1, job)
	else
		table.insert(Gate.Queue, job)
	end
	Gate.BatchTotal = Gate.BatchTotal + 1
	if o.label and o.label ~= "" then
		Gate.ActiveJobLabel = o.label
	end

	Gate.NotifyListeners()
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
	Gate.ActiveJobLabel = ""
	Gate.LastPauseReason = nil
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
		Gate.BatchCompleted = Gate.BatchCompleted + 1

		if #Gate.Queue == 0 then
			Gate.ActiveJobLabel = ""
			Gate.LastPauseReason = nil
		end

		if ok and sentPacket ~= false then
			Gate.NextActionTime = now + Gate.GetMoveIntervalSec()
			Gate.NotifyListeners()
			return
		end
	end

	Gate.NotifyListeners()
end
