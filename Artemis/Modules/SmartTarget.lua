----------------------------------------------------------------
-- Artemis Shortcut Target Actions Module (SmartTarget)
-- File: Modules/SmartTarget.lua
--
-- Implements the 9 Consolidated Shortcut Targeting Actions:
--  1. Near Target + Filter                           (ID: 5202) [Filterable]
--  2. Next Target + Filter                           (ID: 5201) [Filterable]
--  3. 負傷モバイル Target + Filter                   (ID: 5204) [Filterable]
--  4. Previous Target                                (ID: 5200) [No Filter]
--  5. 現在のターゲット解除 (Clear Current Target)    (ID: 5208) [No Filter]
--  6. 負傷パーティ (単独アイコン)                    (ID: 5205) [No Filter]
--  7. 自ペット (単独アイコン)                        (ID: 5203) [No Filter]
--  8. 数量指定ターゲットを攻撃 + Filter (戦闘フラグ) (ID: 5209) [Filterable + Quantity]
--  9. All Kill Near Target + Filter                  (ID: 5211) [Filterable]
--
-- Uses Artemis.TargetFilter (Modules/TargetFilter.lua) for all filter
-- evaluation and filter configuration UI.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.SmartTarget = Artemis.SmartTarget or {}
SmartTarget = Artemis.SmartTarget

local SmartTarget = Artemis.SmartTarget

SmartTarget.CLEAR_TARGET_ACTION_ID = 5208
SmartTarget.CLEAR_TARGET_ICON      = 890001
SmartTarget.ATTACK_ALL_ACTION_ID   = 5209
SmartTarget.ATTACK_ALL_ICON        = 890002
SmartTarget.RUNNER_MACRO_NAME      = L"AttackAll_Auto"
SmartTarget.FLAGGED_EXPIRE_SECONDS = 60.0

SmartTarget.NextTargetIndex              = 0
SmartTarget.PrevHistoryCursor            = 0
SmartTarget.IsClearingTarget             = false
SmartTarget.PendingPostCursorBounce      = false
SmartTarget.PendingAllKillTargetId       = nil
SmartTarget.PendingAllKillExpire         = 0
SmartTarget.IsPopulatingMacro            = false
SmartTarget.SuppressIntermediateTargetId = nil
SmartTarget.SuppressIntermediateExpire   = 0
SmartTarget.PendingCriminalAccept        = false
SmartTarget.PostAttackCleanupMacroId     = nil
SmartTarget.PostAttackCleanupAt          = 0
SmartTarget.PostAttackRefreshId          = nil
SmartTarget.PostAttackRefreshAt          = 0
SmartTarget.FlaggedMobiles               = SmartTarget.FlaggedMobiles or {}
SmartTarget.MigrationPassesDone          = 0
SmartTarget.NextMigrationAt              = 0
SmartTarget.LastObjectTargetId           = 0
SmartTarget._LastNoObjectNoticeAt        = -999

----------------------------------------------------------------
-- 1. Action Metadata Table (8 Consolidated Actions)
----------------------------------------------------------------
SmartTarget.ACTION_DEFS = {
	[5202] = {
		id          = 5202,
		iconId      = 865008,
		name        = "近い対象をターゲット (Filter)",
		title       = "近い対象をターゲット (最近接 + フィルター)",
		subtitle    = "条件に一致する最も近い対象をターゲットします（右クリックでフィルター編集）",
		keywords    = "near nearest target filter 近い対象 最近接 ターゲット フィルター",
		hasFilter        = true,
		showCount        = false,
		showParagonAvoid = true,
		funcName         = "Actions.NearTarget",
		defaultNoto      = "0001111000110000000011100",
	},
	[5201] = {
		id          = 5201,
		iconId      = 865007,
		name        = "次の対象をターゲット (Filter)",
		title       = "次の対象をターゲット (順送り + フィルター)",
		subtitle    = "条件に一致する画面内の対象を順番にターゲットします（右クリックでフィルター編集）",
		keywords    = "next target cycle filter 次の対象 次ターゲット 順送り フィルター",
		hasFilter   = true,
		showCount   = false,
		funcName    = "Actions.NextTarget",
		defaultNoto = "0001111000110000000011100",
	},
	[5204] = {
		id          = 5204,
		iconId      = 865002,
		name        = "瀕死の対象をターゲット (Filter)",
		title       = "瀕死の対象をターゲット (最低HP率 + フィルター)",
		subtitle    = "条件に一致する対象のうち最もHP割合が低い対象をターゲットします",
		keywords    = "injured mobile target heal 瀕死 負傷 モバイル 最低HP ターゲット フィルター",
		hasFilter   = true,
		showCount   = false,
		funcName    = "Actions.InjuredMobile",
		defaultNoto = "0110000000000010000100000",
	},
	[5200] = {
		id          = 5200,
		iconId      = 865006,
		name        = "前のターゲットに戻る",
		title       = "前のターゲットに戻る (Previous Target)",
		subtitle    = "フィルター不要・直前に選択していたターゲットへ履歴を逆順に辿って戻ります",
		keywords    = "previous prev target history 前のターゲット 直前 履歴 戻る",
		hasFilter   = false,
		showCount   = false,
		funcName    = "Actions.PrevTarget",
	},
	[5208] = {
		id          = 5208,
		iconId      = 890001,
		name        = "現在のターゲットを解除",
		title       = "現在のターゲットを解除 (Clear Current Target)",
		subtitle    = "現在選択しているターゲット（対象HUD・足元の3Dリング・強調枠）を即座に解除します",
		keywords    = "clear current target cancel deselect 現在のターゲットを解除 ターゲット解除 ターゲットキャンセル 選択解除 タゲ消し",
		hasFilter   = false,
		showCount   = false,
		funcName    = "Actions.ClearTarget",
	},
	[5205] = {
		id          = 5205,
		iconId      = 865003,
		name        = "負傷パーティをターゲット",
		title       = "負傷パーティをターゲット (最低HPパーティメンバー)",
		subtitle    = "フィルター不要・最もHP割合が低いパーティメンバーをターゲットします",
		keywords    = "injured party member heal 負傷パーティ パーティ 回復 ターゲット",
		hasFilter   = false,
		showCount   = false,
		funcName    = "Actions.InjuredParty",
	},
	[5203] = {
		id          = 5203,
		iconId      = 865001,
		name        = "自ペットをターゲット",
		title       = "自ペットをターゲット (配下ペット優先選択)",
		subtitle    = "フィルター不要・負傷中または最も近い自分のペットをターゲットします",
		keywords    = "own pet follower injured 自ペット ペット 負傷 回復 ターゲット",
		hasFilter   = false,
		showCount   = false,
		funcName    = "Actions.InjuredFollower",
	},
	[5209] = {
		id           = 5209,
		iconId       = 890002,
		name         = "複数ターゲット一括攻撃 (Filter)",
		title        = "複数ターゲット一括攻撃 (戦闘移行 + 数量指定)",
		subtitle     = "戦闘モードへ移行し、条件に一致する対象を指定数量まで一斉攻撃します",
		keywords     = "attack all multi target sweep 複数ターゲット 一括攻撃 数量指定 アタック",
		hasFilter    = true,
		showCount    = true,
		defaultCount = 20,
		funcName     = "Actions.AttackAll",
		defaultNoto  = "0001111000110000000011100",
	},
	[5211] = {
		id          = 5211,
		iconId      = 890045,
		name        = "All Kill ＋ 近い敵タゲ (Filter)",
		title       = "All Kill ＋ 近い敵タゲ (ペット総攻撃 + 最近接照準)",
		subtitle    = "「all kill」を発言し、条件に一致する最も近い敵へ自動でターゲットカーソルを当てます",
		keywords    = "all kill near target pet attack オールキル 近い敵 ペット攻撃",
		hasFilter   = true,
		showCount   = false,
		funcName    = "Actions.AllKillNearTarget",
		defaultNoto = "0001111000110000000011100",
	},
	[5212] = {
		id          = 5212,
		iconId      = 890095,
		name        = "近い宝箱・オブジェクトをターゲット",
		title       = "近い宝箱・オブジェクトをターゲット (非モバイル・宝箱優先)",
		subtitle    = "モバイルや死体を除外し、近くの宝箱・コンテナを最優先でターゲットします（Ctrl+Shift / 固定ハンドルで周囲を認識）",
		keywords    = "near nearest object chest container box target 近い 宝箱 チェスト コンテナ 箱 オブジェクト 非モバイル ターゲット 罠解除 開錠",
		hasFilter   = false,
		showCount   = false,
		funcName    = "Actions.NearObject",
	},
	[5213] = {
		id          = 5213,
		iconId      = 890096,
		name        = "次の宝箱・オブジェクトをターゲット",
		title       = "次の宝箱・オブジェクトをターゲット (非モバイル順送り)",
		subtitle    = "周囲の宝箱・地上オブジェクト（モバイル・死体除外）を近い順に切り替えてターゲットします",
		keywords    = "next cycle object chest container box target 次の 宝箱 チェスト コンテナ 箱 オブジェクト 順送り 非モバイル ターゲット",
		hasFilter   = false,
		showCount   = false,
		funcName    = "Actions.NextObject",
	},
}

function SmartTarget.MatchActionIdFromSpeech(speechText)
	if not speechText or speechText == "" then return nil end
	local s = tostring(speechText)
	for id, def in pairs(SmartTarget.ACTION_DEFS) do
		if def.funcName and string.find(s, def.funcName, 1, true) then
			return id
		end
	end
	if string.find(s, "SmartTarget.ExecuteClearTarget", 1, true) then
		return 5208
	elseif string.find(s, "SmartTarget.ExecuteAttackAll", 1, true) then
		return 5209
	elseif string.find(s, "SmartTarget.ExecuteAllKillNear", 1, true) then
		return 5211
	end
	return nil
end

local function NormalizeNoto25(noto, fallback)
	if Artemis.TargetFilter and Artemis.TargetFilter.NormalizeNotoString then
		return Artemis.TargetFilter.NormalizeNotoString(noto, fallback)
	end
	local s = tostring(noto or fallback or "0001111000110000000011100")
	if string.len(s) < 25 then
		s = s .. string.rep("0", 25 - string.len(s))
	elseif string.len(s) > 25 then
		s = string.sub(s, 1, 25)
	end
	return s
end

local function ReadSlotSpeechText(hotbarId, itemIndex, subIndex)
	if UserActionSpeechGetText then
		local ok, txt = pcall(UserActionSpeechGetText, hotbarId, itemIndex, subIndex)
		if ok and txt then return txt end
	end
	if UserActionGetSpeechText then
		local ok, txt = pcall(UserActionGetSpeechText, hotbarId, itemIndex, subIndex)
		if ok and txt then return txt end
	end
	return nil
end

local function ResolveMaxDistance(maxDistance)
	local d = tonumber(maxDistance)
	if not d or d <= 0 then
		return 22
	end
	if d > 24 then d = 24 end
	return d
end

local function SafeEvaluateTarget(mobId, noto, maxDist, allowTownNpc, allowInvul)
	local TF = Artemis.TargetFilter
	if not TF or not TF.Evaluate then return false end
	local ok, allowed = pcall(TF.Evaluate, mobId, noto, maxDist, allowTownNpc, allowInvul)
	if not ok and Artemis and Artemis.Log then
		pcall(Artemis.Log, "WARN", "SmartTarget.SafeEvaluateTarget error: " .. tostring(allowed))
	end
	return (ok and allowed == true) or false
end

----------------------------------------------------------------
-- 2. Selecting / Applying Current Target & AttackAll Flag State
----------------------------------------------------------------
function SmartTarget.IsMobileFlagged(mobileId)
	local id = tonumber(mobileId) or 0
	if id <= 0 then return false end
	local exp = SmartTarget.FlaggedMobiles and SmartTarget.FlaggedMobiles[id]
	if not exp then return false end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if now > 0 and now > exp then
		SmartTarget.FlaggedMobiles[id] = nil
		return false
	end
	return true
end

function SmartTarget.MarkMobileFlagged(mobileId)
	local id = tonumber(mobileId) or 0
	if id <= 0 then return end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	SmartTarget.FlaggedMobiles[id] = now + (SmartTarget.FLAGGED_EXPIRE_SECONDS or 60.0)
	if MobileHealthBar and MobileHealthBar.RefreshNameColor then
		pcall(MobileHealthBar.RefreshNameColor, id)
	elseif MobileHealthBar and MobileHealthBar.UpdateName then
		pcall(MobileHealthBar.UpdateName, id)
	end
end

function SmartTarget.ClearAllFlaggedMobiles()
	if type(SmartTarget.FlaggedMobiles) ~= "table" then
		SmartTarget.FlaggedMobiles = {}
		return
	end
	local prevIds = {}
	for id, _ in pairs(SmartTarget.FlaggedMobiles) do
		prevIds[#prevIds + 1] = id
	end
	SmartTarget.FlaggedMobiles = {}
	if MobileHealthBar and MobileHealthBar.RefreshNameColor then
		for i = 1, #prevIds do
			pcall(MobileHealthBar.RefreshNameColor, prevIds[i])
		end
	end
end

function SmartTarget.ForceSelectTarget(mobileId, bounceIfSame, recordHistory)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return false end
	if IsMobile and not IsMobile(mobileId) then return false end

	if Artemis and Artemis.DataStore then
		if Artemis.DataStore.GetMobileStatus then
			Artemis.DataStore.GetMobileStatus(mobileId, false)
		end
		if Artemis.DataStore.GetMobileName then
			Artemis.DataStore.GetMobileName(mobileId, false)
		end
		if WindowData and WindowData.MobileName and WindowData.MobileName[mobileId] == nil
			and Artemis.DataStore.EnsureMobileNamePopulated then
			Artemis.DataStore.EnsureMobileNamePopulated(mobileId)
		end
	else
		pcall(RegisterWindowData, WindowData.MobileStatus.Type, mobileId)
		pcall(RegisterWindowData, WindowData.MobileName.Type, mobileId)
	end

	local cursorActive = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true)
	if cursorActive then
		if recordHistory and WindowData and WindowData.CurrentTarget then
			local prevId = tonumber(WindowData.CurrentTarget.TargetId) or 0
			if prevId > 0 and prevId ~= mobileId and TargetWindow and TargetWindow.PreviousTargets then
				local pt = TargetWindow.PreviousTargets
				if pt[#pt] ~= prevId then
					table.insert(pt, prevId)
					while #pt > 50 do
						table.remove(pt, 1)
					end
				end
			end
		end
		if recordHistory then
			-- BUG-264: Respect AutoTarget protection guards when a spell cursor is open
			local AT = Artemis and Artemis.AutoTarget
			local pendingSpellId = 0
			local shouldConsumeCursor = true
			if AT and AT.IsEnabled and AT.IsEnabled() then
				if AT.GetActivePendingSpellId then
					pendingSpellId = tonumber(AT.GetActivePendingSpellId()) or 0
				elseif AT.PendingCast and (tonumber(AT.PendingCast.spellId) or 0) > 0 then
					pendingSpellId = tonumber(AT.PendingCast.spellId) or 0
				end
				if pendingSpellId > 0 and AT.CheckTarget and not AT.CheckTarget(mobileId, pendingSpellId) then
					shouldConsumeCursor = false
				end
			end

			if shouldConsumeCursor and HandleSingleLeftClkTarget then
				HandleSingleLeftClkTarget(mobileId)
				if AT and AT.OnCursorConsumed then
					pcall(AT.OnCursorConsumed, mobileId)
				end
				if pendingSpellId > 0 and Artemis and Artemis.FieldEffect and Artemis.FieldEffect.OnZoltraakTargetDispatched then
					pcall(Artemis.FieldEffect.OnZoltraakTargetDispatched, mobileId, pendingSpellId)
				end
			end

			-- BUG-181 / BUG-264: Schedule 1-shot C++ CurrentTarget & 3D Target Ring sync on the very first frame after cursor closes.
			-- Use pure relative dt accumulation (elapsed / maxWait) instead of mixing Scheduler.TotalTime and Interface.TimeSinceLogin.
			SmartTarget.PendingCursorTargetSync = {
				id      = mobileId,
				elapsed = 0.0,
				maxWait = shouldConsumeCursor and 1.20 or 12.50,
			}
		end
		-- BUG-181: Immediately update WindowData.CurrentTarget so TargetWindow HUD switches in 0ms
		if WindowData and WindowData.CurrentTarget then
			WindowData.CurrentTarget.TargetId   = mobileId
			WindowData.CurrentTarget.TargetType = (TargetWindow and TargetWindow.MOBILE_TYPE) or (TargetWindow and TargetWindow.MobileType) or 2
			WindowData.CurrentTarget.HasTarget  = true
		end
		return true
	end

	-- BUG-264: Clear any stale deferred cursor sync once a direct non-cursor selection runs
	SmartTarget.PendingCursorTargetSync = nil

	if recordHistory and WindowData and WindowData.CurrentTarget then
		local prevId = tonumber(WindowData.CurrentTarget.TargetId) or 0
		if prevId > 0 and prevId ~= mobileId and TargetWindow and TargetWindow.PreviousTargets then
			table.insert(TargetWindow.PreviousTargets, prevId)
		end
	end

	-- In UOSA.exe SetCurrentTarget (0x005D1ED0), if C++ [0x00E38150] already equals mobileId,
	-- C++ returns early without recreating the 3D Target Ring [0x00E3A3D8].
	-- Bounce via PlayerId ONLY when re-selecting the same target (or when HasTarget is false so [0x00E38150] may be stale),
	-- plus a post-check fallback if C++ did not update TargetId to mobileId.
	local clickFn = SmartTarget._rawLeftClkTarget or (Interface and Interface.org_HandleSingleLeftClkTarget) or HandleSingleLeftClkTarget
	if clickFn then
		local playerId  = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
		local curId     = (WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId)) or 0
		local hasTarget = (WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.HasTarget == true) or false
		if bounceIfSame and playerId > 0 and mobileId ~= playerId and (curId == mobileId or not hasTarget) then
			SmartTarget.IsClearingTarget = true
			pcall(clickFn, playerId)
			SmartTarget.IsClearingTarget = false
		end
		clickFn(mobileId)
		if bounceIfSame and playerId > 0 and mobileId ~= playerId
			and WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId) ~= mobileId then
			SmartTarget.IsClearingTarget = true
			pcall(clickFn, playerId)
			SmartTarget.IsClearingTarget = false
			clickFn(mobileId)
		end
	end

	if WindowData and WindowData.CurrentTarget then
		WindowData.CurrentTarget.TargetId   = mobileId
		WindowData.CurrentTarget.TargetType = (TargetWindow and TargetWindow.MOBILE_TYPE) or (TargetWindow and TargetWindow.MobileType) or 2
		WindowData.CurrentTarget.HasTarget  = true
	end
	return true
end

function SmartTarget.ApplyTarget(mobileId)
	SmartTarget.PendingAsyncTarget = nil
	local prevTargetId = (TargetWindow and tonumber(TargetWindow.TargetId)) or 0
	if not SmartTarget.ForceSelectTarget(mobileId, true, true) then
		return false
	end
	if TargetWindow and TargetWindow.UpdateTarget then
		pcall(TargetWindow.UpdateTarget)
	end
	if TargetWindow then
		TargetWindow.TargetId  = mobileId
		TargetWindow.HasTarget = true
	end
	if MobileHealthBar and MobileHealthBar.RefreshTargetHighlight then
		if prevTargetId > 0 and prevTargetId ~= mobileId then
			pcall(MobileHealthBar.RefreshTargetHighlight, prevTargetId)
		end
		pcall(MobileHealthBar.RefreshTargetHighlight, mobileId)
	end
	if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.TARGET_SEND_ID_CLIENT then
		pcall(BroadcastEvent, SystemData.Events.TARGET_SEND_ID_CLIENT)
	end
	return true
end

-- BUG-300: Non-mobile ground object target selection (Chest / Container priority)
function SmartTarget.ForceSelectObject(objectId, bounceIfSame, recordHistory)
	objectId = tonumber(objectId) or 0
	if objectId <= 0 then return false end
	if IsMobile and IsMobile(objectId) then return false end
	if IsValidObject and not IsValidObject(objectId) then return false end

	if WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[objectId] == nil and RegisterWindowData and WindowData.ObjectInfo.Type then
		pcall(RegisterWindowData, WindowData.ObjectInfo.Type, objectId)
	end

	local objTargetType = (TargetWindow and TargetWindow.OBJECT_TYPE) or 3
	local cursorActive = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true)
	if cursorActive then
		if recordHistory and WindowData and WindowData.CurrentTarget then
			local prevId = tonumber(WindowData.CurrentTarget.TargetId) or 0
			if prevId > 0 and prevId ~= objectId and TargetWindow and TargetWindow.PreviousTargets then
				table.insert(TargetWindow.PreviousTargets, prevId)
			end
		end
		if recordHistory then
			if HandleSingleLeftClkTarget then
				HandleSingleLeftClkTarget(objectId)
			end
			SmartTarget.PendingCursorTargetSync = {
				id       = objectId,
				isObject = true,
				elapsed  = 0.0,
				maxWait  = 1.20,
			}
		end
		if WindowData and WindowData.CurrentTarget then
			WindowData.CurrentTarget.TargetId   = objectId
			WindowData.CurrentTarget.TargetType = objTargetType
			WindowData.CurrentTarget.HasTarget  = true
		end
		return true
	end

	SmartTarget.PendingCursorTargetSync = nil

	if recordHistory and WindowData and WindowData.CurrentTarget then
		local prevId = tonumber(WindowData.CurrentTarget.TargetId) or 0
		if prevId > 0 and prevId ~= objectId and TargetWindow and TargetWindow.PreviousTargets then
			table.insert(TargetWindow.PreviousTargets, prevId)
		end
	end

	local clickFn = SmartTarget._rawLeftClkTarget or (Interface and Interface.org_HandleSingleLeftClkTarget) or HandleSingleLeftClkTarget
	if clickFn then
		local playerId  = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
		local curId     = (WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId)) or 0
		local hasTarget = (WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.HasTarget == true) or false
		if bounceIfSame and playerId > 0 and objectId ~= playerId and (curId == objectId or not hasTarget) then
			SmartTarget.IsClearingTarget = true
			pcall(clickFn, playerId)
			SmartTarget.IsClearingTarget = false
		end
		clickFn(objectId)
		if bounceIfSame and playerId > 0 and objectId ~= playerId
			and WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId) ~= objectId then
			SmartTarget.IsClearingTarget = true
			pcall(clickFn, playerId)
			SmartTarget.IsClearingTarget = false
			clickFn(objectId)
		end
	end

	if WindowData and WindowData.CurrentTarget then
		WindowData.CurrentTarget.TargetId   = objectId
		WindowData.CurrentTarget.TargetType = objTargetType
		WindowData.CurrentTarget.HasTarget  = true
	end
	return true
end

function SmartTarget.ApplyObjectTarget(objectId)
	SmartTarget.PendingAsyncTarget = nil
	local prevTargetId = (TargetWindow and tonumber(TargetWindow.TargetId)) or 0
	if not SmartTarget.ForceSelectObject(objectId, true, true) then
		return false
	end
	SmartTarget.LastObjectTargetId = objectId
	if TargetWindow and TargetWindow.UpdateTarget then
		pcall(TargetWindow.UpdateTarget)
	end
	if TargetWindow then
		TargetWindow.TargetId  = objectId
		TargetWindow.HasTarget = true
	end
	if MobileHealthBar and MobileHealthBar.RefreshTargetHighlight and prevTargetId > 0 and prevTargetId ~= objectId then
		pcall(MobileHealthBar.RefreshTargetHighlight, prevTargetId)
	end
	if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.TARGET_SEND_ID_CLIENT then
		pcall(BroadcastEvent, SystemData.Events.TARGET_SEND_ID_CLIENT)
	end
	return true
end

-- Temporarily suspend UOSA.exe C++ attack guards (0x005457ec noWarOnFriendly [0x00e39943] and
-- 0x005cf238 queryBeforeCriminalAction [0x00e39941]) during an AttackAll sweep on targets that
-- have already passed Lua TargetFilter.Evaluate, then restore them immediately on finish/timeout.
function SmartTarget.SuspendEngineAttackGuards()
	if not SystemData or not SystemData.Settings or not SystemData.Settings.GameOptions then
		return
	end
	local opts = SystemData.Settings.GameOptions
	if not SmartTarget._savedEngineAttackGuards then
		SmartTarget._savedEngineAttackGuards = {
			noWarOnFriendly           = opts.noWarOnFriendly,
			queryBeforeCriminalAction = opts.queryBeforeCriminalAction,
		}
	end
	opts.noWarOnFriendly           = false
	opts.queryBeforeCriminalAction = false
	SmartTarget._engineGuardsExpireAt = ((Interface and tonumber(Interface.TimeSinceLogin)) or 0) + 1.50
end

function SmartTarget.RestoreEngineAttackGuards()
	local saved = SmartTarget._savedEngineAttackGuards
	if not saved then
		return
	end
	SmartTarget._savedEngineAttackGuards = nil
	SmartTarget._engineGuardsExpireAt    = 0
	if SystemData and SystemData.Settings and SystemData.Settings.GameOptions then
		local opts = SystemData.Settings.GameOptions
		if saved.noWarOnFriendly ~= nil then
			opts.noWarOnFriendly = saved.noWarOnFriendly
		end
		if saved.queryBeforeCriminalAction ~= nil then
			opts.queryBeforeCriminalAction = saved.queryBeforeCriminalAction
		end
	end
end

-- Lightweight C++ CurrentTarget switcher executed immediately before each TYPE_ATTACK_CURRENT_TARGET (67) macro step
-- Matches Cepa\Mods\SmartTarget.lua (no playerId bounce), plus C++ 0x005457ec / 0x005cf238 guard bypass.
function SmartTarget.SelectTargetStep(mobId, fallbackId)
	local reqId = tonumber(mobId) or 0
	local id = reqId
	if id <= 0 or (IsMobile and not IsMobile(id)) then
		id = tonumber(fallbackId) or 0
	end
	if id <= 0 or (IsMobile and not IsMobile(id)) then
		return
	end
	SmartTarget.MarkMobileFlagged(id)
	SmartTarget.SuspendEngineAttackGuards()
	if AcceptCriminalNotification then
		pcall(AcceptCriminalNotification)
	end
	if WindowData and WindowData.Cursor and WindowData.Cursor.target == true then
		return
	end
	local clickFn = SmartTarget._rawLeftClkTarget
		or (Interface and Interface.org_HandleSingleLeftClkTarget)
		or HandleSingleLeftClkTarget
	if clickFn then
		clickFn(id)
	end
	if WindowData and WindowData.CurrentTarget then
		WindowData.CurrentTarget.TargetId   = id
		WindowData.CurrentTarget.TargetType = (TargetWindow and TargetWindow.MOBILE_TYPE) or (TargetWindow and TargetWindow.MobileType) or 2
		WindowData.CurrentTarget.HasTarget  = true
	end
end

----------------------------------------------------------------
-- 3. Implementation of the 8 Shortcut Target Actions
----------------------------------------------------------------
Actions = Actions or {}

local function HasPendingAsyncOnScreenMobile(distLimit)
	local TF = Artemis.TargetFilter
	if not TF or not TF.GetAllOnScreenMobiles or not TF.IsMobilePendingAsyncData then
		return false
	end
	local mobiles = TF.GetAllOnScreenMobiles()
	for i = 1, #mobiles do
		if TF.IsMobilePendingAsyncData(mobiles[i], distLimit or 22) then
			return true
		end
	end
	return false
end

local function CheckAndArmAsyncRetry(mobiles, mode, noto, distLimit)
	local TF = Artemis.TargetFilter
	if not TF or not TF.IsMobilePendingAsyncData then return end
	for i = 1, #mobiles do
		if TF.IsMobilePendingAsyncData(mobiles[i], distLimit) then
			local now = (Interface and tonumber(Interface.TimeSinceLogin))
				or (Artemis.Scheduler and tonumber(Artemis.Scheduler.TotalTime))
				or 0
			SmartTarget.PendingAsyncTarget = {
				mode     = mode,
				noto     = noto,
				maxDist  = distLimit,
				expireAt = now + 0.35,
			}
			return
		end
	end
end

-- [Action 1] 5202: Near Target + Filter
function Actions.NearTarget(notoString, maxDistance, _fromAsyncRetry)
	local TF = Artemis.TargetFilter
	if not TF then return end
	local noto = NormalizeNoto25(notoString, TF.DEFAULT_ATTACK_NOTO)
	local distLimit = ResolveMaxDistance(maxDistance)
	local mobiles = TF.GetAllOnScreenMobiles()

	-- BUG-470: Flag 24 soft tie-break (same distance -> prefer non-Paragon; still target Paragon if solely closest)
	local notoFlags = TF.GetParsedNoto and TF.GetParsedNoto(noto)
	local avoidParagonOnTie = (notoFlags and notoFlags[24] == 1) == true

	local bestId = nil
	local bestDist = 9999
	local bestAvoidRank = 2

	for i = 1, #mobiles do
		local mobId = mobiles[i]
		if SafeEvaluateTarget(mobId, noto, distLimit, false, false) then
			local dist = (GetDistanceFromPlayer and GetDistanceFromPlayer(mobId)) or 99
			if dist < 0 then dist = 99 end
			local avoidRank = (avoidParagonOnTie and TF.IsParagonMobile and TF.IsParagonMobile(mobId)) and 1 or 0
			if dist < bestDist
				or (dist == bestDist and avoidRank < bestAvoidRank)
				or (dist == bestDist and avoidRank == bestAvoidRank and (not bestId or mobId < bestId))
			then
				bestDist = dist
				bestAvoidRank = avoidRank
				bestId = mobId
			end
		end
	end

	if bestId then
		SmartTarget.ApplyTarget(bestId)
	elseif not _fromAsyncRetry then
		CheckAndArmAsyncRetry(mobiles, "near", noto, distLimit)
	end
end

-- [Action 2] 5201: Next Target + Filter
function Actions.NextTarget(notoString, maxDistance, _fromAsyncRetry)
	local TF = Artemis.TargetFilter
	if not TF then return end
	local noto = NormalizeNoto25(notoString, TF.DEFAULT_ATTACK_NOTO)
	local distLimit = ResolveMaxDistance(maxDistance)
	local mobiles = TF.GetAllOnScreenMobiles()

	local valid = {}
	for i = 1, #mobiles do
		local mobId = mobiles[i]
		if SafeEvaluateTarget(mobId, noto, distLimit, false, false) then
			table.insert(valid, mobId)
		end
	end
	if #valid == 0 then
		if not _fromAsyncRetry then
			CheckAndArmAsyncRetry(mobiles, "next", noto, distLimit)
		end
		return
	end

	table.sort(valid, function(a, b)
		local da = (GetDistanceFromPlayer and GetDistanceFromPlayer(a)) or 99
		local db = (GetDistanceFromPlayer and GetDistanceFromPlayer(b)) or 99
		if da < 0 then da = 99 end
		if db < 0 then db = 99 end
		if da == db then return a < b end
		return da < db
	end)

	local curTargetId = (WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId)) or 0
	local nextIdx = 1
	local foundCur = false
	for i = 1, #valid do
		if valid[i] == curTargetId then
			nextIdx = (i % #valid) + 1
			foundCur = true
			break
		end
	end
	if not foundCur then
		SmartTarget.NextTargetIndex = (SmartTarget.NextTargetIndex % #valid) + 1
		nextIdx = SmartTarget.NextTargetIndex
	else
		SmartTarget.NextTargetIndex = nextIdx
	end

	local chosenId = valid[nextIdx]
	if chosenId then
		SmartTarget.ApplyTarget(chosenId)
	end
end

-- BUG-300: Non-mobile ground object collector (strict mobile/corpse/inventory exclusion + 4-tier chest priority)
function SmartTarget.CollectNearbyObjects(maxDistance)
	local maxDist = tonumber(maxDistance)
	if not maxDist or maxDist <= 0 then maxDist = 14 end
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local oh = ObjectHandleWindow
	local nowSec = (Interface and tonumber(Interface.TimeSinceLogin))
		or (Artemis and Artemis.Scheduler and tonumber(Artemis.Scheduler.TotalTime))
		or 0

	local seen = {}
	local nameMap = {}
	local mobHint = {}

	local function addCand(id, nameW, isMob)
		id = tonumber(id) or 0
		if id <= 0 or id == playerId then return end
		if isMob == true then
			mobHint[id] = true
			return
		end
		seen[id] = true
		if nameW and nameW ~= L"" and (nameMap[id] == nil or nameMap[id] == L"") then
			nameMap[id] = nameW
		end
	end

	-- Source 1: ObjectHandleWindow.HandleMeta (currently visible handles)
	if oh and type(oh.HandleMeta) == "table" then
		for id, meta in pairs(oh.HandleMeta) do
			if type(meta) == "table" then
				addCand(id, meta.nameW, meta.isMob == true)
			end
		end
	end

	-- Source 2: ObjectHandleWindow.LastSnapshot
	if oh and type(oh.LastSnapshot) == "table" and type(oh.LastSnapshot.ObjectId) == "table" then
		local snap = oh.LastSnapshot
		local cnt = snap.count or #snap.ObjectId
		for i = 1, cnt do
			local id = snap.ObjectId[i]
			local nw = snap.Names and snap.Names[i] or nil
			local im = snap.IsMobile and snap.IsMobile[i] == true
			addCand(id, nw, im)
		end
	end

	-- Source 3: Live WindowData.ObjectHandle
	if WindowData and type(WindowData.ObjectHandle) == "table" and type(WindowData.ObjectHandle.ObjectId) == "table" then
		local woh = WindowData.ObjectHandle
		for i = 1, #woh.ObjectId do
			local id = woh.ObjectId[i]
			local nw = woh.Names and woh.Names[i] or nil
			local im = woh.IsMobile and woh.IsMobile[i] == true
			addCand(id, nw, im)
		end
	end

	-- Source 4: ObjectHandleWindow.RecentGroundObjects (180s TTL ground non-mobile cache)
	if oh and type(oh.RecentGroundObjects) == "table" then
		local ttl = oh.RECENT_GROUND_TTL or 180.0
		for id, entry in pairs(oh.RecentGroundObjects) do
			if type(entry) == "table" then
				local seenAt = tonumber(entry.seenAt) or 0
				if (nowSec - seenAt) <= ttl then
					addCand(id, entry.nameW, false)
				end
			end
		end
	end

	-- Source 5: WindowData.ObjectInfo (numeric object IDs currently cached by client)
	if WindowData and type(WindowData.ObjectInfo) == "table" then
		for id, info in pairs(WindowData.ObjectInfo) do
			if type(id) == "number" and type(info) == "table" then
				addCand(id, info.name, false)
			end
		end
	end

	-- Source 6: CurrentHover & current TargetWindow.TargetId
	if WindowData and WindowData.ItemProperties then
		local hovId = tonumber(WindowData.ItemProperties.CurrentHover) or 0
		if hovId > 0 then
			local info = WindowData.ObjectInfo and WindowData.ObjectInfo[hovId]
			addCand(hovId, info and info.name or nil, false)
		end
	end
	if TargetWindow and tonumber(TargetWindow.TargetId) and tonumber(TargetWindow.TargetId) > 0 then
		local tid = tonumber(TargetWindow.TargetId)
		local info = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[tid]
		addCand(tid, info and info.name or nil, false)
	end

	-- Source 7: TreasureHuntNavi observed chest IDs if any
	local thn = Artemis and Artemis.TreasureHuntNavi
	if type(thn) == "table" then
		if tonumber(thn.ActiveChestId) and tonumber(thn.ActiveChestId) > 0 then
			addCand(thn.ActiveChestId, nil, false)
		end
		if tonumber(thn.LastChestId) and tonumber(thn.LastChestId) > 0 then
			addCand(thn.LastChestId, nil, false)
		end
		if type(thn.ObservedChests) == "table" then
			for cid, entry in pairs(thn.ObservedChests) do
				if type(cid) == "number" then
					addCand(cid, type(entry) == "table" and entry.nameW or nil, false)
				end
			end
		end
	end

	local results = {}
	for id, _ in pairs(seen) do
		local excluded = false
		if mobHint[id] == true then
			excluded = true
		elseif IsMobile and IsMobile(id) then
			excluded = true
		elseif IsValidObject and not IsValidObject(id) then
			excluded = true
		elseif DoesPlayerHaveItem and DoesPlayerHaveItem(id) then
			excluded = true
		end

		local dist = nil
		if not excluded then
			dist = GetDistanceFromPlayer and tonumber(GetDistanceFromPlayer(id)) or nil
			if not dist or dist < 0 or dist > maxDist then
				excluded = true
			end
		end

		-- Ignore list check
		if not excluded and oh and type(oh.IgnoredIds) == "table" then
			local expAt = oh.IgnoredIds[id]
			if expAt and nowSec <= (tonumber(expAt) or 0) then
				excluded = true
			end
		end

		if not excluded then
			local nameW = nameMap[id]
			if (not nameW or nameW == L"") and WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[id] then
				nameW = WindowData.ObjectInfo[id].name
			end
			local nameS = (nameW and nameW ~= L"") and ((Artemis and Artemis.S and Artemis.S(nameW)) or WStringToString(nameW) or "") or ""
			local lowS = string.lower(nameS)

			-- Exclude Treasure Sand
			if lowS == "treasure sand" then
				excluded = true
			end

			if not excluded then
				-- Evaluate ClassifyWorldContainer FIRST to protect special_chest (e.g. Dragon's Nest Creature Bones)
				local contKind = (oh and oh.ClassifyWorldContainer) and oh.ClassifyWorldContainer(id, nameW) or nil
				if not contKind and oh and type(oh.RecentGroundObjects) == "table" and oh.RecentGroundObjects[id] then
					contKind = oh.RecentGroundObjects[id].contKind
				end

				-- Exclude corpses & non-special bones
				if contKind ~= "special_chest" and oh and oh.IsCorpseObject and oh.IsCorpseObject(id, nameW) then
					excluded = true
				end

				if not excluded then
					local tier = 4
					local isOpened = (oh and type(oh.OpenedContainers) == "table" and oh.OpenedContainers[id] == true)
					if contKind == "special_chest" then
						tier = isOpened and 3 or 1
					elseif contKind == "world_container" then
						local opl = oh and type(oh.ContainerOplCache) == "table" and oh.ContainerOplCache[id] or nil
						local isConfirmedEmptyUnlocked = (opl ~= nil and opl.count == 0 and opl.locked ~= true)
						tier = isConfirmedEmptyUnlocked and 3 or 2
					end
					results[#results + 1] = {
						id       = id,
						tier     = tier,
						dist     = dist,
						contKind = contKind,
					}
				end
			end
		end
	end

	table.sort(results, function(a, b)
		if a.tier ~= b.tier then return a.tier < b.tier end
		if a.dist ~= b.dist then return a.dist < b.dist end
		return a.id < b.id
	end)
	return results
end

local function PrintNoNearbyObjectNotice()
	local now = (Interface and tonumber(Interface.TimeSinceLogin))
		or (Artemis and Artemis.Scheduler and tonumber(Artemis.Scheduler.TotalTime))
		or 0
	if (now - (SmartTarget._LastNoObjectNoticeAt or -999)) < 1.5 then
		return
	end
	SmartTarget._LastNoObjectNoticeAt = now
	local W = (Artemis and Artemis.W) or StringToWString
	local msg = W("近くに認識済みの宝箱・オブジェクトがありません（Ctrl+Shift またはハンドル固定で周囲を認識します）")
	if WindowUtils and WindowUtils.ChatPrint then
		pcall(WindowUtils.ChatPrint, msg, SystemData.ChatLogFilters.SYSTEM)
	elseif PrintWStringToChatWindow then
		pcall(PrintWStringToChatWindow, msg, SystemData.ChatLogFilters.SYSTEM)
	end
end

-- [Action 10] 5212: Near Chest / Non-Mobile Object Target
function Actions.NearObject(maxDistance)
	local cands = SmartTarget.CollectNearbyObjects(maxDistance)
	if #cands == 0 then
		PrintNoNearbyObjectNotice()
		return false
	end
	return SmartTarget.ApplyObjectTarget(cands[1].id)
end

-- [Action 11] 5213: Next Chest / Non-Mobile Object Target (Cycle)
function Actions.NextObject(maxDistance)
	local cands = SmartTarget.CollectNearbyObjects(maxDistance)
	if #cands == 0 then
		PrintNoNearbyObjectNotice()
		return false
	end
	local curId = (WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.HasTarget == true and tonumber(WindowData.CurrentTarget.TargetId))
		or (TargetWindow and tonumber(TargetWindow.TargetId))
		or (tonumber(SmartTarget.LastObjectTargetId) or 0)
	local nextIdx = 1
	for i = 1, #cands do
		if cands[i].id == curId then
			nextIdx = (i % #cands) + 1
			break
		end
	end
	return SmartTarget.ApplyObjectTarget(cands[nextIdx].id)
end

-- [Action 3] 5204: 負傷モバイル Target + Filter
function Actions.InjuredMobile(notoString, maxDistance)
	local TF = Artemis.TargetFilter
	if not TF then return end
	local noto = NormalizeNoto25(notoString, TF.DEFAULT_INJURED_NOTO)
	local distLimit = ResolveMaxDistance(maxDistance)
	local mobiles = TF.GetAllOnScreenMobiles()

	local bestId = nil
	local bestRatio = 999.0
	local bestDist = 9999

	for i = 1, #mobiles do
		local mobId = mobiles[i]
		if SafeEvaluateTarget(mobId, noto, distLimit, false, false) then
			local mData = (Artemis.DataStore and Artemis.DataStore.GetMobileStatus and Artemis.DataStore.GetMobileStatus(mobId, false))
				or (WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobId])
			local curHP = (mData and tonumber(mData.CurrentHealth)) or 100
			local maxHP = (mData and tonumber(mData.MaxHealth)) or 100
			if maxHP <= 0 then maxHP = 100 end
			local ratio = curHP / maxHP
			local dist = (GetDistanceFromPlayer and GetDistanceFromPlayer(mobId)) or 99
			if dist < 0 then dist = 99 end

			if ratio < bestRatio or (math.abs(ratio - bestRatio) < 0.001 and dist < bestDist) then
				bestRatio = ratio
				bestDist = dist
				bestId = mobId
			end
		end
	end

	if bestId then
		SmartTarget.ApplyTarget(bestId)
	end
end

-- [Action 4] 5200: Previous Target (Filter NOT needed)
function Actions.PrevTarget()
	local curTargetId = (WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId)) or 0
	local history = (TargetWindow and TargetWindow.PreviousTargets) or {}

	if #history > 0 then
		for i = #history, 1, -1 do
			local candId = tonumber(history[i]) or 0
			if candId > 0 and candId ~= curTargetId then
				local validMob = (IsMobile == nil) or (IsMobile(candId) == true)
				local dist = (GetDistanceFromPlayer and GetDistanceFromPlayer(candId)) or -1
				if validMob and dist >= 0 and dist <= 24 then
					table.remove(history, i)
					SmartTarget.ApplyTarget(candId)
					return
				end
			end
		end
	end

	-- Fallback if history is empty: step backward through on-screen mobiles
	local TF = Artemis.TargetFilter
	if not TF then return end
	local mobiles = TF.GetAllOnScreenMobiles()
	local valid = {}
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	for i = 1, #mobiles do
		local mobId = mobiles[i]
		if mobId ~= playerId then
			local dist = (GetDistanceFromPlayer and GetDistanceFromPlayer(mobId)) or -1
			if dist >= 0 and dist <= 22 then
				table.insert(valid, mobId)
			end
		end
	end
	if #valid == 0 then return end
	table.sort(valid)
	for i = 1, #valid do
		if valid[i] == curTargetId then
			local prevIdx = ((i - 2 + #valid) % #valid) + 1
			SmartTarget.ApplyTarget(valid[prevIdx])
			return
		end
	end
	SmartTarget.ApplyTarget(valid[#valid])
end

-- [Action 5] 5205: 負傷パーティ (単独アイコン / Filter NOT needed)
function Actions.InjuredParty()
	local bestId = nil
	local bestRatio = 999.0

	local function checkPartyCandidate(mobId)
		mobId = tonumber(mobId) or 0
		if mobId <= 0 then return end
		pcall(RegisterWindowData, WindowData.MobileStatus.Type, mobId)
		local mData = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobId]
		if mData and mData.IsDead == true then
			return
		end
		local dist = (GetDistanceFromPlayer and GetDistanceFromPlayer(mobId)) or 0
		if dist < 0 or dist > 24 then return end
		local curHP = (mData and tonumber(mData.CurrentHealth)) or 100
		local maxHP = (mData and tonumber(mData.MaxHealth)) or 100
		if maxHP <= 0 then maxHP = 100 end
		local ratio = curHP / maxHP
		if ratio < bestRatio then
			bestRatio = ratio
			bestId = mobId
		end
	end

	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if playerId > 0 and WindowData and WindowData.PlayerStatus then
		local pCur = tonumber(WindowData.PlayerStatus.CurrentHealth) or 100
		local pMax = math.max(1, tonumber(WindowData.PlayerStatus.MaxHealth) or 100)
		bestRatio = pCur / pMax
		bestId = playerId
	end

	if WindowData and WindowData.PartyMember then
		local count = tonumber(WindowData.PartyMember.NUM_PARTY_MEMBERS) or 0
		for i = 1, count do
			local entry = WindowData.PartyMember[i]
			if entry and entry.memberId then
				checkPartyCandidate(entry.memberId)
			end
		end
	end

	if bestId then
		SmartTarget.ApplyTarget(bestId)
	end
end

-- [Action 6] 5203: 自ペット (単独アイコン / Filter NOT needed)
function Actions.InjuredFollower()
	local candidates = {}
	local seen = {}
	local mountedId = (PetWindow and PetWindow.GetMountedMobileId and PetWindow.GetMountedMobileId()) or 0

	if WindowData and WindowData.Pets and type(WindowData.Pets.PetId) == "table" then
		for i = 1, #WindowData.Pets.PetId do
			local petId = tonumber(WindowData.Pets.PetId[i]) or 0
			if petId > 0 and petId ~= mountedId and not seen[petId] then
				seen[petId] = true
				table.insert(candidates, petId)
			end
		end
	end

	if Artemis.TargetFilter and Artemis.TargetFilter.GetAllOnScreenMobiles then
		local allMobs = Artemis.TargetFilter.GetAllOnScreenMobiles()
		for i = 1, #allMobs do
			local mobId = allMobs[i]
			if mobId > 0 and mobId ~= mountedId and not seen[mobId] and Artemis.TargetFilter.IsOwnPet(mobId) then
				seen[mobId] = true
				table.insert(candidates, mobId)
			end
		end
	end

	local bestId = nil
	local bestRatio = 999.0
	local bestDist = 9999

	for i = 1, #candidates do
		local petId = candidates[i]
		local dist = (GetDistanceFromPlayer and GetDistanceFromPlayer(petId)) or 0
		if dist >= 0 and dist <= 24 then
			pcall(RegisterWindowData, WindowData.MobileStatus.Type, petId)
			local mData = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[petId]
			if not (mData and mData.IsDead == true) then
				local curHP = (mData and tonumber(mData.CurrentHealth)) or 100
				local maxHP = (mData and tonumber(mData.MaxHealth)) or 100
				if maxHP <= 0 then maxHP = 100 end
				local ratio = curHP / maxHP
				if ratio < bestRatio or (math.abs(ratio - bestRatio) < 0.001 and dist < bestDist) then
					bestRatio = ratio
					bestDist = dist
					bestId = petId
				end
			end
		end
	end

	if bestId then
		SmartTarget.ApplyTarget(bestId)
	end
end

-- [Action 7] 5209: 数量指定ターゲットを攻撃 + Filter (戦闘フラグつき)
-- Uses a hidden C++ Runner Macro ("AttackAll_Auto") because UOSA.exe blocks Lua UserActionUseItem()
-- during OnUpdate ([0x00E3D540]+0x5C2 == 0) and only holds 1 immediate queued action at a time.
-- Inside MacroAction::Update, Step 2 (TYPE_WAR_MODE = 27) natively turns ON War Mode even with 0 targets,
-- and paired SelectTargetStep + TYPE_ATTACK_CURRENT_TARGET (67) natively sends Packet 0x05 (Attack Request)
-- to every matching target up to maxCount, restoring CurrentTarget & 3D cursor to the nearest enemy.

function SmartTarget.IsAttackAllRunnerMacroIndex(macroIndex)
	macroIndex = tonumber(macroIndex) or 0
	if macroIndex <= 0 or not SystemData or not SystemData.MacroSystem then
		return false
	end
	local macroBarId = SystemData.MacroSystem.STATIC_MACRO_ID
	local name = UserActionMacroGetName and UserActionMacroGetName(macroBarId, macroIndex) or L""
	if name == SmartTarget.RUNNER_MACRO_NAME then
		return true
	end
	local step1 = ReadSlotSpeechText(macroBarId, macroIndex, 1)
	if step1 then
		local s = (type(step1) == "wstring") and WStringToString(step1) or tostring(step1)
		if s and string.find(s, "SmartTarget.OnAttackAllMacroStart", 1, true) then
			return true
		end
	end
	return false
end

function SmartTarget.ResolveMacroIndexById(macroId)
	macroId = tonumber(macroId) or 0
	if macroId <= 0 then return 0 end
	if MacroSystemGetMacroIndexById then
		local idx = tonumber(MacroSystemGetMacroIndexById(macroId)) or 0
		if idx > 0 then
			return idx
		end
	end
	if MacroSystemGetNumMacros and SystemData and SystemData.MacroSystem and UserActionGetId then
		local macroBarId = SystemData.MacroSystem.STATIC_MACRO_ID
		local numMacros = tonumber(MacroSystemGetNumMacros()) or 0
		for i = 1, numMacros do
			if (tonumber((UserActionGetId(macroBarId, i, 0))) or 0) == macroId then
				return i
			end
		end
	end
	return 0
end

function SmartTarget.ResolveRunnerMacroIndex(macroId)
	macroId = tonumber(macroId) or 0
	if macroId > 0 then
		local idx = SmartTarget.ResolveMacroIndexById(macroId)
		if idx > 0 and SmartTarget.IsAttackAllRunnerMacroIndex(idx) then
			return idx
		end
		return 0
	end
	if MacroSystemGetNumMacros and SystemData and SystemData.MacroSystem then
		local numMacros = tonumber(MacroSystemGetNumMacros()) or 0
		for i = 1, numMacros do
			if SmartTarget.IsAttackAllRunnerMacroIndex(i) then
				return i
			end
		end
	end
	return 0
end

function SmartTarget.BuildRunnerStartCommand(macroId, notoString, maxCount)
	local def = SmartTarget.ACTION_DEFS[5209]
	local noto = NormalizeNoto25(notoString, def and def.defaultNoto)
	local count = math.max(1, math.min(40, math.floor((tonumber(maxCount) or (def and def.defaultCount) or 20) + 0.5)))
	-- BUG-475: Use single quotes (0x27) so SanitizeWStringForXml / TinyXML never strip quotes
	return string.format("script SmartTarget.OnAttackAllMacroStart(%d, '%s', %d)", tonumber(macroId) or 0, noto, count)
end

function SmartTarget.BuildUserMacroStepCommand(macroId, stepIndex, notoString, maxCount)
	local def = SmartTarget.ACTION_DEFS[5209]
	local noto = NormalizeNoto25(notoString, def and def.defaultNoto)
	local count = math.max(1, math.min(40, math.floor((tonumber(maxCount) or (def and def.defaultCount) or 20) + 0.5)))
	return string.format("script SmartTarget.OnAttackAllUserMacroStep(%d, %d, '%s', %d)", tonumber(macroId) or 0, tonumber(stepIndex) or 1, noto, count)
end

function SmartTarget.PopulateRunnerMacro(macroIndex, notoString, maxCount)
	macroIndex = tonumber(macroIndex) or 0
	if macroIndex <= 0 or not SystemData or not SystemData.MacroSystem or not UserActionMacroAddNewAction then
		return 0
	end
	SmartTarget.IsPopulatingMacro = true

	local macroBarId = SystemData.MacroSystem.STATIC_MACRO_ID
	local macroId = (UserActionGetId and tonumber((UserActionGetId(macroBarId, macroIndex, 0)))) or 0
	local numActions = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(macroBarId, macroIndex))) or 0

	if UserActionMacroRemoveAction and numActions >= 1 then
		for i = numActions, 1, -1 do
			pcall(UserActionMacroRemoveAction, macroBarId, macroIndex, i)
		end
	end

	-- Step 1: Dynamic target scan & step builder
	pcall(UserActionMacroAddNewAction, macroBarId, macroIndex, SystemData.UserAction.TYPE_SPEECH_USER_COMMAND, SmartTarget.ATTACK_ALL_ACTION_ID, 0)
	local startCmd = SmartTarget.BuildRunnerStartCommand(macroId, notoString, maxCount)
	if UserActionSpeechSetText then
		pcall(UserActionSpeechSetText, macroBarId, macroIndex, 1, StringToWString(startCmd))
	end

	-- Step 2: Native C++ War Mode ON (Action 27 / TYPE_WAR_MODE) so C++ MacroAction sees numActions >= 2
	-- and turns ON War Mode reliably even when 0 targets are on screen
	pcall(UserActionMacroAddNewAction, macroBarId, macroIndex, SystemData.UserAction.TYPE_WAR_MODE, 27, 0)

	if UserActionMacroSetRepeatEnabled then
		pcall(UserActionMacroSetRepeatEnabled, macroBarId, macroIndex, false)
	end
	if UserActionSetIconId then
		pcall(UserActionSetIconId, macroBarId, macroIndex, 0, SmartTarget.ATTACK_ALL_ICON)
	end

	SmartTarget.IsPopulatingMacro = false
	return macroId
end

function SmartTarget.AppendMacroDelayAndCommand(macroIndex, delaySec, cmdStr)
	if not SystemData or not SystemData.MacroSystem or not UserActionMacroAddNewAction then
		return
	end
	local macroBarId = SystemData.MacroSystem.STATIC_MACRO_ID
	pcall(UserActionMacroAddNewAction, macroBarId, macroIndex, SystemData.UserAction.TYPE_DELAY, 16, 0)
	local delayIdx = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(macroBarId, macroIndex))) or 0
	if delayIdx > 0 and UserActionDelaySetDelay then
		pcall(UserActionDelaySetDelay, macroBarId, macroIndex, delayIdx, tonumber(delaySec) or 0.08)
	end
	pcall(UserActionMacroAddNewAction, macroBarId, macroIndex, SystemData.UserAction.TYPE_SPEECH_USER_COMMAND, 57, 0)
	local cmdIdx = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(macroBarId, macroIndex))) or 0
	if cmdIdx > 0 and UserActionSpeechSetText then
		pcall(UserActionSpeechSetText, macroBarId, macroIndex, cmdIdx, StringToWString(cmdStr))
	end
end

function SmartTarget.AppendAttackTargetSteps(macroIndex, targetIds, macroId, userBaseStepCount)
	macroIndex = tonumber(macroIndex) or 0
	if macroIndex <= 0 or not SystemData or not SystemData.MacroSystem or not UserActionMacroAddNewAction then
		return
	end
	local macroBarId = SystemData.MacroSystem.STATIC_MACRO_ID
	local mId = tonumber(macroId) or (UserActionGetId and tonumber((UserActionGetId(macroBarId, macroIndex, 0)))) or 0
	local count = (type(targetIds) == "table") and #targetIds or 0
	local nearestId = (count > 0) and targetIds[count] or nil
	if count <= 0 then
		return
	end

	local legacyTargeting = (SystemData.Settings and SystemData.Settings.GameOptions and SystemData.Settings.GameOptions.legacyTargeting == true)
	if legacyTargeting then
		-- Legacy Targeting fallback: wait briefly for War Mode confirmation, then UseItem each enemy
		pcall(UserActionMacroAddNewAction, macroBarId, macroIndex, SystemData.UserAction.TYPE_DELAY, 16, 0)
		local delayIdx = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(macroBarId, macroIndex))) or 0
		if delayIdx > 0 and UserActionDelaySetDelay then
			pcall(UserActionDelaySetDelay, macroBarId, macroIndex, delayIdx, 0.15)
		end
		for i = 1, count do
			local mobId = tonumber(targetIds[i]) or 0
			if mobId > 0 then
				SmartTarget.MarkMobileFlagged(mobId)
				pcall(UserActionMacroAddNewAction, macroBarId, macroIndex, SystemData.UserAction.TYPE_USE_ITEM, mobId, 0)
			end
		end
	else
		-- Standard Enhanced Client Targeting: pair SelectTargetStep(mobId) + C++ TYPE_ATTACK_CURRENT_TARGET (67)
		for i = 1, count do
			local mobId = tonumber(targetIds[i]) or 0
			if mobId > 0 then
				pcall(UserActionMacroAddNewAction, macroBarId, macroIndex, SystemData.UserAction.TYPE_SPEECH_USER_COMMAND, 57, 0)
				local selIdx = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(macroBarId, macroIndex))) or 0
				if selIdx > 0 and UserActionSpeechSetText then
					local selCmd = string.format("script SmartTarget.SelectTargetStep(%d, %d)", mobId, nearestId or mobId)
					pcall(UserActionSpeechSetText, macroBarId, macroIndex, selIdx, StringToWString(selCmd))
				end
				pcall(UserActionMacroAddNewAction, macroBarId, macroIndex, SystemData.UserAction.TYPE_ATTACK_CURRENT_TARGET, 67, 0)
			end
		end
	end

	if nearestId and nearestId > 0 then
		pcall(UserActionMacroAddNewAction, macroBarId, macroIndex, SystemData.UserAction.TYPE_SPEECH_USER_COMMAND, 57, 0)
		local finIdx = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(macroBarId, macroIndex))) or 0
		if finIdx > 0 and UserActionSpeechSetText then
			local finCmd
			if tonumber(userBaseStepCount) and tonumber(userBaseStepCount) > 0 then
				finCmd = string.format("script SmartTarget.OnAttackAllUserMacroFinish(%d, %d, %d)", nearestId, mId, tonumber(userBaseStepCount))
			else
				finCmd = string.format("script SmartTarget.OnAttackAllMacroFinish(%d, %d)", nearestId, mId)
			end
			pcall(UserActionSpeechSetText, macroBarId, macroIndex, finIdx, StringToWString(finCmd))
		end
	end
end

function SmartTarget.RebuildRunnerSteps2ToEnd(macroIndex, targetIds, macroId)
	macroIndex = tonumber(macroIndex) or 0
	if macroIndex <= 0 or not SystemData or not SystemData.MacroSystem or not UserActionMacroAddNewAction then
		return
	end
	SmartTarget.IsPopulatingMacro = true

	local macroBarId = SystemData.MacroSystem.STATIC_MACRO_ID
	local numActions = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(macroBarId, macroIndex))) or 0

	-- Remove Steps numActions down to 2 (NEVER remove Step 1 while Step 1 is currently executing!)
	if UserActionMacroRemoveAction and numActions >= 2 then
		for i = numActions, 2, -1 do
			pcall(UserActionMacroRemoveAction, macroBarId, macroIndex, i)
		end
	end

	-- UOSA.exe TYPE_ATTACK_CURRENT_TARGET (67, 0x005457a0) internally calls WarModeAction at 0x00545826,
	-- so only insert a standalone TYPE_WAR_MODE (27) step when there are 0 targets (same as Cepa).
	if type(targetIds) == "table" and #targetIds > 0 then
		SmartTarget.AppendAttackTargetSteps(macroIndex, targetIds, macroId, nil)
	else
		pcall(UserActionMacroAddNewAction, macroBarId, macroIndex, SystemData.UserAction.TYPE_WAR_MODE, 27, 0)
	end

	SmartTarget.IsPopulatingMacro = false
end

function SmartTarget.OnAttackAllMacroFinish(nearestId, macroId)
	SmartTarget.SuppressIntermediateTargetId = nil
	SmartTarget.SuppressIntermediateExpire   = 0
	if AcceptCriminalNotification then
		pcall(AcceptCriminalNotification)
	end
	SmartTarget.RestoreEngineAttackGuards()

	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local id = tonumber(nearestId) or 0
	if id > 0 and (not IsMobile or IsMobile(id)) then
		local clickFn = SmartTarget._rawLeftClkTarget
			or (Interface and Interface.org_HandleSingleLeftClkTarget)
			or HandleSingleLeftClkTarget
		if clickFn and not (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) then
			clickFn(id)
		end
		if WindowData and WindowData.CurrentTarget then
			WindowData.CurrentTarget.TargetId   = id
			WindowData.CurrentTarget.TargetType = (TargetWindow and TargetWindow.MOBILE_TYPE) or (TargetWindow and TargetWindow.MobileType) or 2
			WindowData.CurrentTarget.HasTarget  = true
		end
		if TargetWindow and TargetWindow.UpdateTarget then
			pcall(TargetWindow.UpdateTarget)
		end
		if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.TARGET_SEND_ID_CLIENT then
			pcall(BroadcastEvent, SystemData.Events.TARGET_SEND_ID_CLIENT)
		end
		-- Re-apply 3D Target Ring 80ms later so server Packet 0xAA (Combatant Change) cannot displace nearestId
		SmartTarget.PostAttackRefreshId = id
		SmartTarget.PostAttackRefreshAt = now + 0.08
	end
end

function SmartTarget.OnAttackAllUserMacroFinish(nearestId, macroId, baseStepCount)
	SmartTarget.OnAttackAllMacroFinish(nearestId, macroId)
	local mId  = tonumber(macroId) or 0
	local base = tonumber(baseStepCount) or 0
	if mId > 0 and base > 0 then
		SmartTarget.PendingUserMacroRestore = {
			macroId       = mId,
			baseStepCount = base,
		}
	end
end

function SmartTarget.CollectSortedAttackTargets(notoString, maxCount)
	local TF = Artemis.TargetFilter
	local noto = NormalizeNoto25(notoString, (TF and TF.DEFAULT_ATTACK_NOTO) or "0001111000110000000011100")
	local count = math.max(1, math.min(40, math.floor((tonumber(maxCount) or 20) + 0.5)))

	local mobiles = (TF and TF.GetAllOnScreenMobiles and TF.GetAllOnScreenMobiles()) or {}
	local validTargets = {}
	for i = 1, #mobiles do
		local mobId = mobiles[i]
		if SafeEvaluateTarget(mobId, noto, 22, false, false) then
			local dist = (GetDistanceFromPlayer and GetDistanceFromPlayer(mobId)) or 99
			if dist < 0 then dist = 99 end
			local mData = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobId]
			local curHP = (mData and tonumber(mData.CurrentHealth)) or 100
			local maxHP = math.max(1, (mData and tonumber(mData.MaxHealth)) or 100)
			table.insert(validTargets, { id = mobId, dist = dist, hpRatio = curHP / maxHP })
		end
	end

	table.sort(validTargets, function(a, b)
		if a.dist ~= b.dist then return a.dist < b.dist end
		if math.abs(a.hpRatio - b.hpRatio) > 0.001 then return a.hpRatio < b.hpRatio end
		return a.id < b.id
	end)

	while #validTargets > count do
		table.remove(validTargets)
	end

	return validTargets, noto, count
end

function SmartTarget.BeginAttackTargetSweep(validTargets)
	local nearestId = validTargets[1].id
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0

	-- Record previous target once in history before sweeping intermediate enemies
	if WindowData and WindowData.CurrentTarget then
		local prevId = tonumber(WindowData.CurrentTarget.TargetId) or 0
		if prevId > 0 and prevId ~= nearestId and TargetWindow and TargetWindow.PreviousTargets then
			table.insert(TargetWindow.PreviousTargets, prevId)
		end
	end

	-- Suppress intermediate target HUD flicker until OnAttackAllMacroFinish runs
	SmartTarget.SuppressIntermediateTargetId = nearestId
	SmartTarget.SuppressIntermediateExpire   = now + 1.50
	SmartTarget.SuspendEngineAttackGuards()

	local clickFn = SmartTarget._rawLeftClkTarget
		or (Interface and Interface.org_HandleSingleLeftClkTarget)
		or HandleSingleLeftClkTarget
	if clickFn and not (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) then
		clickFn(nearestId)
	end
	if WindowData and WindowData.CurrentTarget then
		WindowData.CurrentTarget.TargetId   = nearestId
		WindowData.CurrentTarget.TargetType = (TargetWindow and TargetWindow.MOBILE_TYPE) or (TargetWindow and TargetWindow.MobileType) or 2
		WindowData.CurrentTarget.HasTarget  = true
	end
	if TargetWindow and TargetWindow.UpdateTarget then
		pcall(TargetWindow.UpdateTarget)
	end
	if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.TARGET_SEND_ID_CLIENT then
		pcall(BroadcastEvent, SystemData.Events.TARGET_SEND_ID_CLIENT)
	end

	-- Attack from farthest down to 2nd closest, and attack nearestId LAST
	local orderedIds = {}
	for i = #validTargets, 2, -1 do
		table.insert(orderedIds, validTargets[i].id)
	end
	table.insert(orderedIds, nearestId)

	SmartTarget.PendingCriminalAccept = true
	if AcceptCriminalNotification then
		pcall(AcceptCriminalNotification)
	end
	return orderedIds, nearestId
end

function SmartTarget.OnAttackAllMacroStart(macroId, notoString, maxCount)
	SmartTarget.PostAttackCleanupMacroId = nil
	SmartTarget.PostAttackCleanupAt      = 0
	SmartTarget.PostAttackRefreshId      = nil
	SmartTarget.PostAttackRefreshAt      = 0

	-- Reset previous test highlight flags so each AttackAll press clearly highlights the newly flagged targets
	SmartTarget.ClearAllFlaggedMobiles()

	local mIdx = SmartTarget.ResolveRunnerMacroIndex(macroId)
	local validTargets, normNoto, normCount = SmartTarget.CollectSortedAttackTargets(notoString, maxCount)

	if #validTargets == 0 then
		if mIdx > 0 then
			SmartTarget.RebuildRunnerSteps2ToEnd(mIdx, nil, macroId)
			-- If nearby on-screen mobiles are awaiting async MobileStatus (0x34 -> 0x11) or OPL (0xD6 -> 0xDC),
			-- append a native 80ms delay + OnAttackAllAsyncCheck step inside C++ Macro::Execute so all targets are
			-- attacked automatically as soon as their server packet arrives!
			if HasPendingAsyncOnScreenMobile(22) then
				SmartTarget.IsPopulatingMacro = true
				local mId = tonumber(macroId) or (UserActionGetId and SystemData and SystemData.MacroSystem and tonumber((UserActionGetId(SystemData.MacroSystem.STATIC_MACRO_ID, mIdx, 0)))) or 0
				local retryCmd = string.format("script SmartTarget.OnAttackAllAsyncCheck(%d, '%s', %d, 1)", mId, normNoto, normCount)
				SmartTarget.AppendMacroDelayAndCommand(mIdx, 0.08, retryCmd)
				SmartTarget.IsPopulatingMacro = false
			end
		elseif UserActionWarMode then
			pcall(UserActionWarMode)
		end
		return
	end

	local orderedIds = SmartTarget.BeginAttackTargetSweep(validTargets)
	if mIdx > 0 then
		SmartTarget.RebuildRunnerSteps2ToEnd(mIdx, orderedIds, macroId)
	end
end

function SmartTarget.OnAttackAllAsyncCheck(macroId, notoString, maxCount, attempt)
	local mIdx = SmartTarget.ResolveRunnerMacroIndex(macroId)
	if mIdx <= 0 then
		return
	end
	local validTargets, normNoto, normCount = SmartTarget.CollectSortedAttackTargets(notoString, maxCount)
	if #validTargets > 0 then
		local orderedIds = SmartTarget.BeginAttackTargetSweep(validTargets)
		SmartTarget.IsPopulatingMacro = true
		SmartTarget.AppendAttackTargetSteps(mIdx, orderedIds, macroId, nil)
		SmartTarget.IsPopulatingMacro = false
		return
	end

	local curAttempt = tonumber(attempt) or 1
	if curAttempt < 4 and HasPendingAsyncOnScreenMobile(22) then
		SmartTarget.IsPopulatingMacro = true
		local retryCmd = string.format("script SmartTarget.OnAttackAllAsyncCheck(%d, '%s', %d, %d)", tonumber(macroId) or 0, normNoto, normCount, curAttempt + 1)
		SmartTarget.AppendMacroDelayAndCommand(mIdx, 0.08, retryCmd)
		SmartTarget.IsPopulatingMacro = false
	end
end

SmartTarget.UserMacroBaseSteps = SmartTarget.UserMacroBaseSteps or {}

function SmartTarget.OnAttackAllUserMacroStep(macroId, stepIndex, notoString, maxCount, attempt)
	local mId  = tonumber(macroId) or 0
	local mIdx = SmartTarget.ResolveMacroIndexById(mId)
	if mIdx <= 0 or not SystemData or not SystemData.MacroSystem or not UserActionMacroAddNewAction then
		Actions.AttackAll(notoString, maxCount)
		return
	end

	local macroBarId = SystemData.MacroSystem.STATIC_MACRO_ID
	local curAttempt = tonumber(attempt) or 0
	local baseSteps  = SmartTarget.UserMacroBaseSteps[mId]

	if curAttempt == 0 then
		SmartTarget.PendingUserMacroRestore = nil
		SmartTarget.PostAttackRefreshId = nil
		SmartTarget.PostAttackRefreshAt = 0
		SmartTarget.ClearAllFlaggedMobiles()

		local numActions = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(macroBarId, mIdx))) or 0
		if baseSteps and numActions > baseSteps and (tonumber(stepIndex) or 1) <= baseSteps and UserActionMacroRemoveAction then
			SmartTarget.IsPopulatingMacro = true
			for i = numActions, baseSteps + 1, -1 do
				pcall(UserActionMacroRemoveAction, macroBarId, mIdx, i)
			end
			SmartTarget.IsPopulatingMacro = false
			numActions = baseSteps
		else
			baseSteps = math.max(tonumber(stepIndex) or 1, numActions)
			SmartTarget.UserMacroBaseSteps[mId] = baseSteps
		end
	else
		baseSteps = baseSteps or tonumber(stepIndex) or 1
	end

	local validTargets, normNoto, normCount = SmartTarget.CollectSortedAttackTargets(notoString, maxCount)
	if #validTargets > 0 then
		local orderedIds = SmartTarget.BeginAttackTargetSweep(validTargets)
		SmartTarget.IsPopulatingMacro = true
		SmartTarget.AppendAttackTargetSteps(mIdx, orderedIds, mId, baseSteps)
		SmartTarget.IsPopulatingMacro = false
		return
	end

	if curAttempt == 0 then
		SmartTarget.IsPopulatingMacro = true
		pcall(UserActionMacroAddNewAction, macroBarId, mIdx, SystemData.UserAction.TYPE_WAR_MODE, 27, 0)
		SmartTarget.IsPopulatingMacro = false
	end

	if curAttempt < 4 and HasPendingAsyncOnScreenMobile(22) then
		SmartTarget.IsPopulatingMacro = true
		local retryCmd = string.format("script SmartTarget.OnAttackAllUserMacroStep(%d, %d, '%s', %d, %d)", mId, baseSteps, normNoto, normCount, curAttempt + 1)
		SmartTarget.AppendMacroDelayAndCommand(mIdx, 0.08, retryCmd)
		SmartTarget.IsPopulatingMacro = false
	elseif baseSteps and baseSteps > 0 then
		SmartTarget.PendingUserMacroRestore = {
			macroId       = mId,
			baseStepCount = baseSteps,
		}
	end
end

function SmartTarget.EnsureSharedRunnerMacro(notoString, maxCount)
	if not SystemData or not SystemData.MacroSystem or not MacroSystemGetNumMacros or not MacroSystemAddMacroItem then
		return 0
	end
	local macroBarId = SystemData.MacroSystem.STATIC_MACRO_ID
	local sharedName = L"AttackAll_Shared"
	local numMacros  = tonumber(MacroSystemGetNumMacros()) or 0
	local sharedIdx  = 0
	for i = 1, numMacros do
		if UserActionMacroGetName and UserActionMacroGetName(macroBarId, i) == sharedName then
			sharedIdx = i
			break
		end
	end
	if sharedIdx <= 0 then
		sharedIdx = tonumber(MacroSystemAddMacroItem()) or 0
		if sharedIdx <= 0 then return 0 end
		if UserActionMacroSetName then
			pcall(UserActionMacroSetName, macroBarId, sharedIdx, sharedName)
		end
	end
	SmartTarget.PopulateRunnerMacro(sharedIdx, notoString, maxCount)
	return sharedIdx
end

function Actions.AttackAll(notoString, maxCount, macroId, stepIndex)
	if tonumber(macroId) and tonumber(macroId) > 0 then
		if tonumber(stepIndex) and tonumber(stepIndex) > 0 and not SmartTarget.IsAttackAllRunnerMacroIndex(SmartTarget.ResolveMacroIndexById(macroId)) then
			SmartTarget.OnAttackAllUserMacroStep(tonumber(macroId), tonumber(stepIndex), notoString, maxCount, 0)
		else
			SmartTarget.OnAttackAllMacroStart(tonumber(macroId), notoString, maxCount)
		end
		return
	end

	-- Standalone invocation (e.g. /script Actions.AttackAll(...) or direct command slot):
	-- Execute via shared native C++ runner macro when HotbarExecuteItem is available on direct user input
	if HotbarExecuteItem and SystemData and SystemData.MacroSystem then
		local sharedIdx = SmartTarget.EnsureSharedRunnerMacro(notoString, maxCount)
		if sharedIdx > 0 then
			pcall(HotbarExecuteItem, SystemData.MacroSystem.STATIC_MACRO_ID, sharedIdx)
			return
		end
	end

	if UserActionWarMode then
		pcall(UserActionWarMode)
	elseif not (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.InWarMode == true) and UserActionToggleWarMode then
		pcall(UserActionToggleWarMode)
	end

	local validTargets = SmartTarget.CollectSortedAttackTargets(notoString, maxCount)
	if #validTargets > 0 then
		SmartTarget.ApplyTarget(validTargets[1].id)
	end
end

-- [Action 8] 5211: All Kill Near Target + Filter
-- Ported from Onion UI: says "all kill" and automatically targets the nearest matching mobile
function Actions.AllKillNearTarget(notoString, maxDistance, _fromAsyncRetry)
	local TF = Artemis.TargetFilter
	if not TF then return end
	local noto = NormalizeNoto25(notoString, TF.DEFAULT_ATTACK_NOTO)
	local distLimit = ResolveMaxDistance(maxDistance)
	local mobiles = TF.GetAllOnScreenMobiles()

	local bestId = nil
	local bestDist = 9999

	for i = 1, #mobiles do
		local mobId = mobiles[i]
		if SafeEvaluateTarget(mobId, noto, distLimit, false, false) then
			local dist = (GetDistanceFromPlayer and GetDistanceFromPlayer(mobId)) or 99
			if dist < 0 then dist = 99 end
			if dist < bestDist or (dist == bestDist and (not bestId or mobId < bestId)) then
				bestDist = dist
				bestId = mobId
			end
		end
	end

	if bestId then
		local now = (Interface and Interface.TimeSinceLogin) or 0
		SmartTarget.PendingAllKillTargetId = bestId
		SmartTarget.PendingAllKillExpire = now + 2.5
		SmartTarget.ApplyTarget(bestId)

		if SendChat then
			local slash = L"/say"
			if ChatSettings and ChatSettings.Channels and SystemData and SystemData.ChatLogFilters then
				local sayChan = ChatSettings.Channels[SystemData.ChatLogFilters.SAY]
				if sayChan and sayChan.serverCmd and sayChan.serverCmd ~= L"" then
					slash = sayChan.serverCmd
				end
			end
			pcall(SendChat, slash, L"all kill")
		end
	elseif not _fromAsyncRetry then
		CheckAndArmAsyncRetry(mobiles, "allkill", noto, distLimit)
	end
end

-- [Action 9] 5208: 現在のターゲット解除 (Clear Current Target / Filter NOT needed)
function SmartTarget.ClearTarget()
	local prevTargetId = (TargetWindow and tonumber(TargetWindow.TargetId) and tonumber(TargetWindow.TargetId) > 0 and tonumber(TargetWindow.TargetId))
		or (WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId))
		or 0

	-- 1. Cancel any pending SmartTarget auto-reselection or AllKill cursor timers (and AutoTarget Re-Engager)
	if Artemis and Artemis.AutoTarget and Artemis.AutoTarget.OnManualClearTarget then
		pcall(Artemis.AutoTarget.OnManualClearTarget)
	end
	SmartTarget.PendingAsyncTarget            = nil
	SmartTarget.PendingCursorTargetSync       = nil
	SmartTarget.PendingAllKillTargetId       = nil
	SmartTarget.PendingAllKillExpire         = 0
	SmartTarget.PostAttackRefreshId          = nil
	SmartTarget.PostAttackRefreshAt          = 0
	SmartTarget.SuppressIntermediateTargetId = nil
	SmartTarget.SuppressIntermediateExpire   = 0
	SmartTarget.NextTargetIndex              = 0

	-- 2. Clear C++ current target [0x00E38150] & destroy 3D ground ring [0x00E3A3D8]
	--    ONLY when no spell/item target cursor is open (never self-cast an active cursor!).
	local cursorActive = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) or false
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if not cursorActive then
		local clickFn = SmartTarget._rawLeftClkTarget
			or (Interface and Interface.org_HandleSingleLeftClkTarget)
			or HandleSingleLeftClkTarget
		if clickFn then
			SmartTarget.IsClearingTarget = true
			if playerId > 0 and prevTargetId ~= 0 and prevTargetId ~= playerId then
				pcall(clickFn, playerId)
			end
			pcall(clickFn, 0)
			SmartTarget.IsClearingTarget = false
		end
		SmartTarget.PendingPostCursorBounce = false
	elseif prevTargetId ~= 0 and prevTargetId ~= playerId then
		-- Defer C++ [0x00E38150] bounce until the waiting spell/item cursor closes
		SmartTarget.PendingPostCursorBounce = true
	end

	-- 3. Reset Lua WindowData.CurrentTarget state
	if WindowData and WindowData.CurrentTarget then
		WindowData.CurrentTarget.TargetId     = 0
		WindowData.CurrentTarget.TargetType   = 0
		WindowData.CurrentTarget.HasTarget    = false
		WindowData.CurrentTarget.HasPaperdoll = false
	end

	-- 4. Release TargetWindow subscriptions cleanly & hide CombatHUD TargetWindow
	if TargetWindow then
		if TargetWindow.ClearPreviousTarget then
			pcall(TargetWindow.ClearPreviousTarget)
		end
		TargetWindow.TargetId           = 0
		TargetWindow.TargetType         = 0
		TargetWindow.HasTarget          = false
		TargetWindow.LastPolledTargetId = 0
		local tWin = TargetWindow.WindowName or "TargetWindow"
		if DoesWindowNameExist and DoesWindowNameExist(tWin) then
			WindowSetShowing(tWin, false)
		end
	end

	-- 5. Refresh target highlight on any pulled or docked MobileHealthBar
	if prevTargetId > 0 and MobileHealthBar and MobileHealthBar.RefreshTargetHighlight then
		pcall(MobileHealthBar.RefreshTargetHighlight, prevTargetId)
	end

	return true
end

Actions.ClearTarget = SmartTarget.ClearTarget

----------------------------------------------------------------
-- 3b. In-Game Target Diagnostic Tool (SmartTarget.Diagnose)
----------------------------------------------------------------
local NOTO_LABEL_MAP = {
	[1] = "1:NONE(未定)",
	[2] = "2:Blue(青)",
	[3] = "3:Green(緑)",
	[4] = "4:Grey(灰)",
	[5] = "5:Crim(犯)",
	[6] = "6:Orange(橙)",
	[7] = "7:Red(赤)",
	[8] = "8:Yellow(黄)",
}

local function EmitDiagLine(textStr)
	local W = (Artemis and Artemis.W) or StringToWString
	local wMsg = W(textStr)
	local sysFilter = (SystemData and SystemData.ChatLogFilters and SystemData.ChatLogFilters.SYSTEM) or 1
	if Debug and Debug.Print then
		pcall(Debug.Print, wMsg)
	end
	if WindowUtils and WindowUtils.ChatPrint then
		pcall(WindowUtils.ChatPrint, wMsg, sysFilter)
	elseif TextLogAddEntry then
		pcall(TextLogAddEntry, "Chat", sysFilter, wMsg)
	end
end

function SmartTarget.Diagnose(notoString)
	local TF = Artemis and Artemis.TargetFilter
	if not TF then
		EmitDiagLine("[TargetDiag] TargetFilter module is not loaded.")
		return {}
	end
	local noto = NormalizeNoto25(notoString, (TF.GetSavedDefaultNoto and TF.GetSavedDefaultNoto()) or TF.DEFAULT_ATTACK_NOTO)
	local mobiles = (TF.GetAllOnScreenMobiles and TF.GetAllOnScreenMobiles()) or {}
	local notoFlags = TF.GetParsedNoto and TF.GetParsedNoto(noto)
	local avoidParagonOnTie = (notoFlags and notoFlags[24] == 1) == true

	if avoidParagonOnTie then
		EmitDiagLine(string.format("=== [TargetDiag] 画面内モブ診断 (全%d体 / Filter=%s) [同距離パラゴン後回し: ON] ===", #mobiles, tostring(noto)))
	else
		EmitDiagLine(string.format("=== [TargetDiag] 画面内モブ診断 (全%d体 / Filter=%s) ===", #mobiles, tostring(noto)))
	end
	local results = {}
	local passCount = 0

	for i = 1, #mobiles do
		local mobId = mobiles[i]
		local allowed, reason, info
		if TF.ExplainEvaluation then
			local okExp, a, r, inf = pcall(TF.ExplainEvaluation, mobId, noto, 22, false, false)
			if okExp and type(inf) == "table" then
				allowed, reason, info = a, r, inf
			else
				allowed = SafeEvaluateTarget(mobId, noto, 22, false, false)
				reason  = allowed and "OK" or ("診断エラー: " .. tostring(a))
				info    = { id = mobId, name = "", noto = 1, dist = -1, statusPop = false, category = "?" }
			end
		else
			allowed = SafeEvaluateTarget(mobId, noto, 22, false, false)
			reason  = allowed and "OK" or "除外"
			info    = { id = mobId, name = "", noto = 1, dist = -1, statusPop = false, category = "?" }
		end
		if allowed then
			passCount = passCount + 1
		end
		local stState = info.statusPop and "Status:OK" or "Status:未着(0x57acae)"
		local notoLbl = NOTO_LABEL_MAP[info.noto or 1] or tostring(info.noto or 1)
		local dispName = (info.name and info.name ~= "") and info.name or "(名前未取得)"
		local paragonTag = (avoidParagonOnTie and TF.IsParagonMobile and TF.IsParagonMobile(mobId)) and " [Paragon:同距離後回し]" or ""
		local line = string.format(
			"[%02d] ID:%d | %s | %s | %s | %s | dist:%d -> [%s] %s%s",
			i,
			mobId,
			dispName,
			notoLbl,
			stState,
			tostring(info.category or "?"),
			tonumber(info.dist) or -1,
			allowed and "PASS(対象)" or "SKIP(除外)",
			tostring(reason or ""),
			paragonTag
		)
		EmitDiagLine(line)
		table.insert(results, {
			id       = mobId,
			name     = dispName,
			noto     = info.noto,
			statusOk = info.statusPop,
			category = info.category,
			allowed  = allowed,
			reason   = reason,
		})
	end

	EmitDiagLine(string.format("=== [TargetDiag] 完了: 対象 %d体 / 全 %d体 ===", passCount, #mobiles))
	return results, passCount
end

----------------------------------------------------------------
-- 4. Parsing & Saving Hotbar / Macro Slot Command Strings
----------------------------------------------------------------
function SmartTarget.ParseCommandText(cmdText)
	if not cmdText then return nil end
	local str = (type(cmdText) == "wstring") and WStringToString(cmdText) or tostring(cmdText)
	if not str or str == "" then return nil end

	-- Match SmartTarget.OnAttackAllMacroStart(macroId, 'noto'/"noto"/noto, count) [BUG-475: 3-form quote tolerant]
	local notoRun, cntRun = string.match(str, "OnAttackAllMacroStart%s*%(%s*%d+%s*,%s*[\"']?([01]+)[\"']?%s*,%s*(%d+)")
	if notoRun then
		return 5209, NormalizeNoto25(notoRun), tonumber(cntRun) or 20
	end
	-- Match SmartTarget.OnAttackAllUserMacroStep(macroId, stepIndex, 'noto'/"noto"/noto, count)
	local notoUM, cntUM = string.match(str, "OnAttackAllUserMacroStep%s*%(%s*%d+%s*,%s*%d+%s*,%s*[\"']?([01]+)[\"']?%s*,%s*(%d+)")
	if notoUM then
		return 5209, NormalizeNoto25(notoUM), tonumber(cntUM) or 20
	end
	-- Legacy Onion 5-arg OnAttackAllMacroStart(macroIndex, 'noto'/"noto"/noto, dist, 'mode', count)
	local notoLeg, _, _, cntLeg = string.match(str, "OnAttackAllMacroStart%s*%(%s*%d+%s*,%s*[\"']?([01]+)[\"']?%s*,%s*(%d+)%s*,%s*[\"']?(%a+)[\"']?%s*,%s*(%d+)")
	if notoLeg then
		return 5209, NormalizeNoto25(notoLeg), tonumber(cntLeg) or 20
	end
	if string.find(str, "OnAttackAllMacroStart", 1, true) or string.find(str, "OnAttackAllUserMacroStep", 1, true) then
		return 5209, nil, 20
	end

	-- Match Actions.AttackAll('noto'/"noto"/noto, count)
	local notoAtk, cntAtk = string.match(str, "Actions%.AttackAll%s*%(%s*[\"']?([01]+)[\"']?%s*,%s*(%d+)")
	if notoAtk then
		return 5209, NormalizeNoto25(notoAtk), tonumber(cntAtk) or 20
	end
	local notoAtkOnly = string.match(str, "Actions%.AttackAll%s*%(%s*[\"']?([01]+)[\"']?")
	if notoAtkOnly then
		return 5209, NormalizeNoto25(notoAtkOnly), 20
	end
	if string.find(str, "Actions.AttackAll", 1, true) then
		return 5209, nil, 20
	end

	-- Match Actions.AllKillNearTarget('noto'/"noto"/noto)
	local notoAK = string.match(str, "Actions%.AllKillNearTarget%s*%(%s*[\"']?([01]+)[\"']?")
	if notoAK then
		return 5211, NormalizeNoto25(notoAK), nil
	end
	if string.find(str, "Actions.AllKillNearTarget", 1, true) then
		return 5211, nil, nil
	end

	-- Match Actions.NearTarget('noto'/"noto"/noto)
	local notoNear = string.match(str, "Actions%.NearTarget%s*%(%s*[\"']?([01]+)[\"']?")
	if notoNear then
		return 5202, NormalizeNoto25(notoNear), nil
	end
	if string.find(str, "Actions.NearTarget", 1, true) then
		return 5202, nil, nil
	end

	-- Match Actions.NextTarget('noto'/"noto"/noto)
	local notoNext = string.match(str, "Actions%.NextTarget%s*%(%s*[\"']?([01]+)[\"']?")
	if notoNext then
		return 5201, NormalizeNoto25(notoNext), nil
	end
	if string.find(str, "Actions.NextTarget", 1, true) then
		return 5201, nil, nil
	end

	-- Match Actions.InjuredMobile('noto'/"noto"/noto)
	local notoInj = string.match(str, "Actions%.InjuredMobile%s*%(%s*[\"']?([01]+)[\"']?")
	if notoInj then
		return 5204, NormalizeNoto25(notoInj), nil
	end
	if string.find(str, "Actions.InjuredMobile", 1, true) then
		return 5204, nil, nil
	end

	-- Match standalone actions
	if string.find(str, "Actions.PrevTarget", 1, true) then
		return 5200, nil, nil
	elseif string.find(str, "Actions.ClearTarget", 1, true) or string.find(str, "SmartTarget.ClearTarget", 1, true) then
		return 5208, nil, nil
	elseif string.find(str, "Actions.InjuredParty", 1, true) then
		return 5205, nil, nil
	elseif string.find(str, "Actions.InjuredFollower", 1, true) then
		return 5203, nil, nil
	end

	return nil
end

function SmartTarget.InspectSlot(hotbarId, itemIndex, subIndex)
	hotbarId  = tonumber(hotbarId) or 0
	itemIndex = tonumber(itemIndex) or 0
	subIndex  = tonumber(subIndex) or 0
	if hotbarId <= 0 or itemIndex <= 0 then return nil end

	local staticMacroId = (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or -1

	-- Case A: Inspecting an AttackAll_Auto Runner Macro directly (e.g. Hotbar.ItemMouseOver converted TYPE_MACRO_REFERENCE -> STATIC_MACRO_ID)
	if hotbarId == staticMacroId and subIndex == 0 and SmartTarget.IsAttackAllRunnerMacroIndex(itemIndex) then
		local step1Text = ReadSlotSpeechText(staticMacroId, itemIndex, 1)
		local parsedId, parsedNoto, parsedCount = SmartTarget.ParseCommandText(step1Text)
		if parsedId and SmartTarget.ACTION_DEFS[parsedId] then
			local def = SmartTarget.ACTION_DEFS[parsedId]
			return {
				actionId   = def.id,
				noto       = parsedNoto or def.defaultNoto,
				count      = parsedCount or def.defaultCount or 20,
				macroIndex = itemIndex,
				isRunner   = true,
			}
		end
	end

	local actionType = UserActionGetType and UserActionGetType(hotbarId, itemIndex, subIndex) or 0
	local actionId   = UserActionGetId and UserActionGetId(hotbarId, itemIndex, subIndex) or 0

	-- Case B: Slot is a Macro Reference pointing to an AttackAll_Auto runner macro
	if SystemData and SystemData.UserAction and actionType == SystemData.UserAction.TYPE_MACRO_REFERENCE then
		local macroIndex = SmartTarget.ResolveRunnerMacroIndex(actionId)
		if macroIndex and macroIndex > 0 then
			local step1Text = ReadSlotSpeechText(staticMacroId, macroIndex, 1)
			local parsedId, parsedNoto, parsedCount = SmartTarget.ParseCommandText(step1Text)
			if parsedId and SmartTarget.ACTION_DEFS[parsedId] then
				local def = SmartTarget.ACTION_DEFS[parsedId]
				return {
					actionId   = def.id,
					noto       = parsedNoto or def.defaultNoto,
					count      = parsedCount or def.defaultCount or 20,
					macroIndex = macroIndex,
					isRunner   = true,
				}
			end
		end
		return nil
	end

	-- Case C: Standard Command Slot (5200..5211)
	local speechText = ReadSlotSpeechText(hotbarId, itemIndex, subIndex)
	local parsedId, parsedNoto, parsedCount = SmartTarget.ParseCommandText(speechText)
	local resolvedId = parsedId or actionId
	local def = SmartTarget.ACTION_DEFS[resolvedId]
	if not def then
		return nil
	end

	return {
		actionId = def.id,
		noto     = parsedNoto or def.defaultNoto,
		count    = parsedCount or def.defaultCount or 20,
		isRunner = false,
	}
end

function SmartTarget.IsFilterableActionId(actionId)
	local def = SmartTarget.ACTION_DEFS[tonumber(actionId) or 0]
	return (def and def.hasFilter == true) or false
end

function SmartTarget.IsFilterableSlot(hotbarId, itemIndex, subIndex)
	local info = SmartTarget.InspectSlot(hotbarId, itemIndex, subIndex)
	if not info then return false end
	local def = SmartTarget.ACTION_DEFS[info.actionId]
	return (def and def.hasFilter == true) or false
end

function SmartTarget.IsRunnerSlot(hotbarId, itemIndex, subIndex)
	local info = SmartTarget.InspectSlot(hotbarId, itemIndex, subIndex)
	return (info and info.isRunner == true and info.actionId == 5209) or false
end

local function CollectActiveHotbarIds()
	local ids = {}
	local seen = {}
	if SystemData and SystemData.Hotbar and type(SystemData.Hotbar.HotbarIds) == "table" then
		for _, id in pairs(SystemData.Hotbar.HotbarIds) do
			local n = tonumber(id) or 0
			if n > 0 and not seen[n] then
				seen[n] = true
				table.insert(ids, n)
			end
		end
	end
	local maxHb = (HotbarSystem and tonumber(HotbarSystem.MAX_HOTBAR_ID)) or 50
	for id = 1, maxHb do
		if not seen[id] and DoesWindowNameExist and DoesWindowNameExist("Hotbar" .. tostring(id)) then
			seen[id] = true
			table.insert(ids, id)
		end
	end
	return ids
end

function SmartTarget.CleanupOrphanedRunnerMacros()
	if SmartTarget.IsPopulatingMacro or not MacroSystemGetNumMacros or not MacroSystemDeleteMacroItem or not SystemData or not SystemData.MacroSystem then
		return
	end

	local referencedMacroIds = {}
	if HotbarHasItem and UserActionGetType and UserActionGetId and SystemData.UserAction then
		local hbIds = CollectActiveHotbarIds()
		for _, hbId in ipairs(hbIds) do
			for slot = 1, 12 do
				if HotbarHasItem(hbId, slot) then
					local aType = UserActionGetType(hbId, slot, 0)
					if aType == SystemData.UserAction.TYPE_MACRO_REFERENCE then
						local mId = tonumber((UserActionGetId(hbId, slot, 0))) or 0
						if mId > 0 then
							referencedMacroIds[mId] = (referencedMacroIds[mId] or 0) + 1
						end
					end
				end
			end
		end
	end

	local macroBarId = SystemData.MacroSystem.STATIC_MACRO_ID
	local numMacros = tonumber(MacroSystemGetNumMacros()) or 0
	local deletedAny = false
	for mIdx = numMacros, 1, -1 do
		local mName = UserActionMacroGetName and UserActionMacroGetName(macroBarId, mIdx) or L""
		if mName == SmartTarget.RUNNER_MACRO_NAME then
			local mId = (UserActionGetId and tonumber((UserActionGetId(macroBarId, mIdx, 0)))) or 0
			if mId <= 0 or not referencedMacroIds[mId] then
				pcall(MacroSystemDeleteMacroItem, mIdx)
				deletedAny = true
			end
		end
	end

	if deletedAny and MacroWindow and MacroWindow.DisplayMacroList and DoesWindowNameExist and DoesWindowNameExist("MacroWindow") and WindowGetShowing("MacroWindow") then
		pcall(MacroWindow.DisplayMacroList)
	end
end

function SmartTarget.EnsureSlotRunnerMacro(hotbarId, itemIndex, notoString, maxCount)
	hotbarId  = tonumber(hotbarId) or 0
	itemIndex = tonumber(itemIndex) or 0
	if hotbarId <= 0 or itemIndex <= 0 or not SystemData or not SystemData.MacroSystem or not SystemData.UserAction then
		return false
	end
	if not MacroSystemAddMacroItem or not HotbarCreateNewAction then
		return false
	end

	local macroBarId = SystemData.MacroSystem.STATIC_MACRO_ID
	local curType = UserActionGetType and UserActionGetType(hotbarId, itemIndex, 0) or 0
	local curActId = UserActionGetId and tonumber((UserActionGetId(hotbarId, itemIndex, 0))) or 0
	local reuseMacroIdx = 0

	-- Reuse existing AttackAll_Auto macro on this slot ONLY if no other hotbar slot shares the same macroId
	if curType == SystemData.UserAction.TYPE_MACRO_REFERENCE and curActId > 0 and MacroSystemGetMacroIndexById then
		local candIdx = tonumber(MacroSystemGetMacroIndexById(curActId)) or 0
		if candIdx > 0 and SmartTarget.IsAttackAllRunnerMacroIndex(candIdx) then
			local sharedElsewhere = false
			if HotbarHasItem then
				for _, hbId in ipairs(CollectActiveHotbarIds()) do
					for s = 1, 12 do
						if not (hbId == hotbarId and s == itemIndex) and HotbarHasItem(hbId, s) then
							if UserActionGetType(hbId, s, 0) == SystemData.UserAction.TYPE_MACRO_REFERENCE
								and (tonumber((UserActionGetId(hbId, s, 0))) or 0) == curActId then
								sharedElsewhere = true
								break
							end
						end
					end
					if sharedElsewhere then break end
				end
			end
			if not sharedElsewhere then
				reuseMacroIdx = candIdx
			end
		end
	end

	local macroIdx = reuseMacroIdx
	if macroIdx <= 0 then
		macroIdx = tonumber(MacroSystemAddMacroItem()) or 0
		if macroIdx <= 0 then
			return false
		end
		if UserActionMacroSetName then
			pcall(UserActionMacroSetName, macroBarId, macroIdx, SmartTarget.RUNNER_MACRO_NAME)
		end
	end

	local macroId = SmartTarget.PopulateRunnerMacro(macroIdx, notoString, maxCount)
	if not macroId or macroId <= 0 then
		return false
	end

	if reuseMacroIdx <= 0 then
		pcall(
			HotbarCreateNewAction,
			SystemData.UserAction.TYPE_MACRO_REFERENCE,
			macroId,
			SmartTarget.ATTACK_ALL_ICON,
			hotbarId,
			itemIndex
		)
	end

	local element = "Hotbar" .. tostring(hotbarId) .. "Button" .. tostring(itemIndex)
	if DoesWindowNameExist and DoesWindowNameExist(element) then
		if Hotbar and Hotbar.SetHotbarItem then
			pcall(Hotbar.SetHotbarItem, hotbarId, itemIndex)
		elseif HotbarSystem and HotbarSystem.RegisterAction then
			pcall(HotbarSystem.RegisterAction, element, hotbarId, itemIndex, 0)
		end
		if HotbarSystem and HotbarSystem.SetHotbarIcon then
			pcall(HotbarSystem.SetHotbarIcon, element, SmartTarget.ATTACK_ALL_ICON)
		end
	end

	if MacroWindow and MacroWindow.DisplayMacroList and DoesWindowNameExist and DoesWindowNameExist("MacroWindow") and WindowGetShowing("MacroWindow") then
		pcall(MacroWindow.DisplayMacroList)
	end

	SmartTarget.CleanupOrphanedRunnerMacros()
	return true
end

-- [BUG-475] Auto-repair unquoted 20..25-bit noto strings damaged by prior SanitizeWStringForXml quote stripping
local function RepairUnquotedNotoInScript(s)
	if type(s) ~= "string" or s == "" then return nil end
	local isTargetCmd = string.find(s, "Actions.NearTarget", 1, true)
		or string.find(s, "Actions.NextTarget", 1, true)
		or string.find(s, "Actions.InjuredMobile", 1, true)
		or string.find(s, "Actions.AllKillNearTarget", 1, true)
		or string.find(s, "Actions.AttackAll", 1, true)
		or string.find(s, "OnAttackAllMacroStart", 1, true)
		or string.find(s, "OnAttackAllUserMacroStep", 1, true)
		or string.find(s, "OnAttackAllAsyncCheck", 1, true)
	if not isTargetCmd then return nil end
	local repaired = string.gsub(s, "([%(,]%s*)([01]+)(%s*[,%)])", function(pre, bits, post)
		if #bits >= 20 and #bits <= 25 then
			return pre .. "'" .. NormalizeNoto25(bits) .. "'" .. post
		end
		return pre .. bits .. post
	end)
	if repaired ~= s then
		return repaired
	end
	return nil
end

function SmartTarget.ScanAndMigrateAttackAllSlots()
	if SmartTarget.IsPopulatingMacro or not SystemData or not SystemData.MacroSystem or not SystemData.UserAction then
		return
	end

	local def5209 = SmartTarget.ACTION_DEFS[5209]
	local macroBarId = SystemData.MacroSystem.STATIC_MACRO_ID
	local repairedCount = 0

	-- 1. Migrate any raw Action 5209 / Actions.AttackAll hotbar slot into a dedicated AttackAll_Auto runner macro,
	--    and repair any unquoted noto strings on hotbar slots (BUG-475)
	if HotbarHasItem and UserActionGetType and UserActionGetId then
		for _, hbId in ipairs(CollectActiveHotbarIds()) do
			for slot = 1, 12 do
				if HotbarHasItem(hbId, slot) then
					local aType = UserActionGetType(hbId, slot, 0)
					local aId   = tonumber((UserActionGetId(hbId, slot, 0))) or 0
					if aType ~= SystemData.UserAction.TYPE_MACRO_REFERENCE then
						local spTxt = ReadSlotSpeechText(hbId, slot, 0)
						local parsedId, parsedNoto, parsedCount = SmartTarget.ParseCommandText(spTxt)
						if aId == 5209 or parsedId == 5209 then
							local noto = parsedNoto or (def5209 and def5209.defaultNoto)
							local cnt  = parsedCount or (def5209 and def5209.defaultCount) or 20
							SmartTarget.EnsureSlotRunnerMacro(hbId, slot, noto, cnt)
						elseif spTxt and UserActionSpeechSetText then
							local sStr = (type(spTxt) == "wstring") and WStringToString(spTxt) or tostring(spTxt)
							local fixed = RepairUnquotedNotoInScript(sStr)
							if fixed then
								pcall(UserActionSpeechSetText, hbId, slot, 0, StringToWString(fixed))
								repairedCount = repairedCount + 1
							end
						end
					else
						local mIdx = MacroSystemGetMacroIndexById and tonumber(MacroSystemGetMacroIndexById(aId)) or 0
						if mIdx > 0 and SmartTarget.IsAttackAllRunnerMacroIndex(mIdx) then
							local step1 = ReadSlotSpeechText(macroBarId, mIdx, 1)
							local _, pNoto, pCnt = SmartTarget.ParseCommandText(step1)
							local numSteps = UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(macroBarId, mIdx)) or 0
							if numSteps < 2 or not (step1 and string.find(WStringToString(step1) or "", "SmartTarget.OnAttackAllMacroStart", 1, true)) then
								SmartTarget.PopulateRunnerMacro(mIdx, pNoto or (def5209 and def5209.defaultNoto), pCnt or 20)
							end
						end
					end
				end
			end
		end
	end

	-- 2. Migrate any AttackAll_Auto runner macro whose Step 1 was still a raw Actions.AttackAll command,
	--    and auto-repair unquoted 20..25-bit noto strings across ALL native macro steps (BUG-475)
	if MacroSystemGetNumMacros and UserActionMacroGetNumActions then
		local numMacros = tonumber(MacroSystemGetNumMacros()) or 0
		for mIdx = 1, numMacros do
			local mName = UserActionMacroGetName and UserActionMacroGetName(macroBarId, mIdx) or L""
			local numSteps = tonumber(UserActionMacroGetNumActions(macroBarId, mIdx)) or 0
			if mName == SmartTarget.RUNNER_MACRO_NAME and numSteps >= 1 then
				local step1 = ReadSlotSpeechText(macroBarId, mIdx, 1)
				if step1 then
					local s = (type(step1) == "wstring") and WStringToString(step1) or tostring(step1)
					if s and string.find(s, "Actions.AttackAll", 1, true) and not string.find(s, "OnAttackAllMacroStart", 1, true) then
						local _, pNoto, pCnt = SmartTarget.ParseCommandText(s)
						SmartTarget.PopulateRunnerMacro(mIdx, pNoto or (def5209 and def5209.defaultNoto), pCnt or 20)
						numSteps = tonumber(UserActionMacroGetNumActions(macroBarId, mIdx)) or numSteps
					end
				end
			end
			if UserActionSpeechSetText and numSteps >= 1 then
				for step = 1, numSteps do
					local stepTxt = ReadSlotSpeechText(macroBarId, mIdx, step)
					if stepTxt and stepTxt ~= L"" and stepTxt ~= "" then
						local s = (type(stepTxt) == "wstring") and WStringToString(stepTxt) or tostring(stepTxt)
						local fixed = RepairUnquotedNotoInScript(s)
						if fixed then
							pcall(UserActionSpeechSetText, macroBarId, mIdx, step, StringToWString(fixed))
							repairedCount = repairedCount + 1
						end
					end
				end
			end
		end
	end

	if repairedCount > 0 then
		if Login and type(Login.org_UserSettingsChanged) == "function" then
			pcall(Login.org_UserSettingsChanged)
		elseif type(UserSettingsChanged) == "function" then
			pcall(UserSettingsChanged)
		end
	end

	SmartTarget.CleanupOrphanedRunnerMacros()
end

function SmartTarget.BuildCommandCallback(def, notoString, maxCount)
	if not def then return "" end
	if def.id == 5209 then
		local noto = NormalizeNoto25(notoString, def.defaultNoto)
		local count = math.max(1, math.min(40, math.floor((tonumber(maxCount) or def.defaultCount or 20) + 0.5)))
		-- BUG-475: Single quotes survive SanitizeWStringForXml / TinyXML intact
		return string.format("script %s('%s', %d)", def.funcName, noto, count)
	elseif def.hasFilter then
		local noto = NormalizeNoto25(notoString, def.defaultNoto)
		return string.format("script %s('%s')", def.funcName, noto)
	else
		return string.format("script %s()", def.funcName)
	end
end

function SmartTarget.ApplySlotAction(hotbarId, itemIndex, subIndex, actionId, notoString, maxCount)
	local def = SmartTarget.ACTION_DEFS[tonumber(actionId) or 0]
	if not def then return end

	hotbarId  = tonumber(hotbarId) or 0
	itemIndex = tonumber(itemIndex) or 0
	subIndex  = tonumber(subIndex) or 0

	local staticMacroId = (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or -1

	-- Action 5209 uses a native C++ Runner Macro ("AttackAll_Auto") on Hotbar slots,
	-- and OnAttackAllUserMacroStep when embedded inside a multi-step MacroStudio user macro
	if def.id == 5209 then
		if hotbarId == staticMacroId then
			if subIndex == 0 or SmartTarget.IsAttackAllRunnerMacroIndex(itemIndex) then
				SmartTarget.PopulateRunnerMacro(itemIndex, notoString, maxCount)
				if MacroEditWindow and MacroEditWindow.UpdateMacroActionList and DoesWindowNameExist and DoesWindowNameExist("ActionEditMacro") and WindowGetShowing("ActionEditMacro") then
					pcall(MacroEditWindow.UpdateMacroActionList, "ActionEditMacro", staticMacroId, itemIndex)
				end
				return
			else
				local mId = (UserActionGetId and tonumber((UserActionGetId(staticMacroId, itemIndex, 0)))) or 0
				local stepCmd = SmartTarget.BuildUserMacroStepCommand(mId, subIndex, notoString, maxCount)
				if UserActionSpeechSetText and stepCmd ~= "" then
					pcall(UserActionSpeechSetText, staticMacroId, itemIndex, subIndex, StringToWString(stepCmd))
				end
				if Artemis and Artemis.MacroStudio and Artemis.MacroStudio.GetOrLoadDoc then
					local okDoc, doc = pcall(Artemis.MacroStudio.GetOrLoadDoc, itemIndex)
					if okDoc and doc and doc.nodes and doc.nodes[subIndex] then
						doc.nodes[subIndex].speech = SmartTarget.BuildCommandCallback(def, notoString, maxCount)
						if Artemis.MacroStudio.RefreshUI then
							pcall(Artemis.MacroStudio.RefreshUI)
						end
					end
				end
				if UserSettingsChanged then
					pcall(UserSettingsChanged)
				end
				return
			end
		elseif subIndex == 0 then
			if SmartTarget.EnsureSlotRunnerMacro(hotbarId, itemIndex, notoString, maxCount) then
				return
			end
		end
	end

	-- Standard non-runner actions (5200..5205, 5211): if slot was previously a TYPE_MACRO_REFERENCE runner, convert back to TYPE_SPEECH_USER_COMMAND
	local curType = UserActionGetType and UserActionGetType(hotbarId, itemIndex, subIndex) or 0
	if subIndex == 0 and SystemData and SystemData.UserAction and curType == SystemData.UserAction.TYPE_MACRO_REFERENCE then
		if HotbarCreateNewAction then
			pcall(HotbarCreateNewAction, SystemData.UserAction.TYPE_SPEECH_USER_COMMAND, def.id, def.iconId, hotbarId, itemIndex)
		end
		SmartTarget.CleanupOrphanedRunnerMacros()
	end

	local cmd = SmartTarget.BuildCommandCallback(def, notoString, maxCount)
	if UserActionSpeechSetText and cmd ~= "" then
		pcall(UserActionSpeechSetText, hotbarId, itemIndex, subIndex, StringToWString(cmd))
	end

	if subIndex > 0 and hotbarId == staticMacroId and Artemis and Artemis.MacroStudio and Artemis.MacroStudio.GetOrLoadDoc then
		local okDoc, doc = pcall(Artemis.MacroStudio.GetOrLoadDoc, itemIndex)
		if okDoc and doc and doc.nodes and doc.nodes[subIndex] then
			doc.nodes[subIndex].speech = cmd
			if Artemis.MacroStudio.RefreshUI then
				pcall(Artemis.MacroStudio.RefreshUI)
			end
		end
	end

	if subIndex == 0 and Hotbar and Hotbar.SetHotbarItem and DoesWindowNameExist and DoesWindowNameExist("Hotbar" .. tostring(hotbarId)) then
		pcall(Hotbar.SetHotbarItem, hotbarId, itemIndex)
	end
	if UserSettingsChanged then
		pcall(UserSettingsChanged)
	end
end

----------------------------------------------------------------
-- 5. Hotbar Context Menu, Drag-Drop Handler & Rich Tooltip
----------------------------------------------------------------
function SmartTarget.AppendSlotContextMenu(param)
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString or type(param) ~= "table" then
		return
	end
	local info = SmartTarget.InspectSlot(param.HotbarId, param.ItemIndex, param.SubIndex or 0)
	if not info then return end
	local def = SmartTarget.ACTION_DEFS[info.actionId]
	if not def or not def.hasFilter then return end

	local W = (Artemis and Artemis.W) or StringToWString
	local TF = Artemis.TargetFilter
	local filterDesc = (TF and TF.DescribeNoto and TF.DescribeNoto(info.noto)) or "カスタム"

	if def.showCount then
		ContextMenu.CreateLuaContextMenuItemWithString(
			W("★ ターゲットフィルター＆攻撃数量設定を開く (" .. tostring(info.count or 20) .. "体)"),
			0,
			"artemis_st_open_filter",
			param,
			false
		)
	else
		ContextMenu.CreateLuaContextMenuItemWithString(
			W("★ ターゲットフィルター設定を開く (" .. filterDesc .. ")"),
			0,
			"artemis_st_open_filter",
			param,
			false
		)
	end
end

function SmartTarget.HandleContextMenuReturnCode(returnCode, param)
	if returnCode == "artemis_st_open_filter" and type(param) == "table" then
		SmartTarget.OpenHotbarSlotFilter(param.HotbarId, param.ItemIndex, param.SubIndex or 0)
		return true
	end
	return false
end

function SmartTarget.OnActionDroppedToSlot(hotbarId, itemIndex, subIndex, actionId)
	local aid = tonumber(actionId) or 0
	local def = SmartTarget.ACTION_DEFS[aid]
	if not def then return end
	SmartTarget.OpenHotbarSlotFilter(hotbarId, itemIndex, subIndex or 0, aid)
end

function SmartTarget.OnMacroActionDropped(hotbarId, macroIndex, stepIndex, actionId)
	local aid = tonumber(actionId) or 0
	local def = SmartTarget.ACTION_DEFS[aid]
	if not def then return end
	SmartTarget.OpenHotbarSlotFilter(hotbarId, macroIndex, stepIndex or 1, aid)
end

function SmartTarget.OpenConfigForSlot(hotbarId, macroIndex, stepIndex, actionId)
	SmartTarget.OpenHotbarSlotFilter(hotbarId, macroIndex, stepIndex or 1, actionId)
end

function SmartTarget.OpenHotbarSlotFilter(hotbarId, itemIndex, subIndex, defaultActionId)
	hotbarId  = tonumber(hotbarId) or 0
	itemIndex = tonumber(itemIndex) or 0
	subIndex  = tonumber(subIndex) or 0

	local info = SmartTarget.InspectSlot(hotbarId, itemIndex, subIndex)
	local actionId = (info and info.actionId) or tonumber(defaultActionId) or 0
	local def = SmartTarget.ACTION_DEFS[actionId]
	if not def then
		return
	end

	-- Standalone actions (5200, 5208, 5205, 5203) do NOT use filters: apply their command immediately and return
	if not def.hasFilter then
		if hotbarId > 0 and itemIndex > 0 then
			SmartTarget.ApplySlotAction(hotbarId, itemIndex, subIndex, def.id, nil, nil)
		end
		return
	end

	local isGlobalCatalogEdit = (hotbarId <= 0 or itemIndex <= 0)
	local initialNoto  = info and info.noto
	local initialCount = info and info.count

	if not initialNoto then
		if ActionsWindow and ActionsWindow.ActionData and ActionsWindow.ActionData[def.id] and ActionsWindow.ActionData[def.id].callback then
			local _, cbNoto, cbCnt = SmartTarget.ParseCommandText(ActionsWindow.ActionData[def.id].callback)
			initialNoto  = cbNoto
			initialCount = initialCount or cbCnt
		end
	end
	if not initialNoto and def.id ~= 5204 and Artemis.TargetFilter and Artemis.TargetFilter.GetSavedDefaultNoto then
		initialNoto = Artemis.TargetFilter.GetSavedDefaultNoto()
	end
	initialNoto  = initialNoto or def.defaultNoto
	initialCount = initialCount or (Artemis.TargetFilter and Artemis.TargetFilter.GetSavedDefaultCount and Artemis.TargetFilter.GetSavedDefaultCount()) or def.defaultCount or 20

	-- Write default command right away when editing an actual Hotbar/Macro slot
	if not isGlobalCatalogEdit then
		SmartTarget.ApplySlotAction(hotbarId, itemIndex, subIndex, def.id, initialNoto, initialCount)
	end

	if Artemis.TargetFilter and Artemis.TargetFilter.Open then
		Artemis.TargetFilter.Open({
			title            = def.title,
			subtitle         = def.subtitle,
			notoString       = initialNoto,
			showCount        = (def.showCount == true),
			showParagonAvoid = (def.showParagonAvoid == true),
			count            = initialCount,
			onSave     = function(newNoto, newCount)
				if isGlobalCatalogEdit then
					local newCmd = SmartTarget.BuildCommandCallback(def, newNoto, newCount)
					if ActionsWindow and ActionsWindow.ActionData and ActionsWindow.ActionData[def.id] and newCmd ~= "" then
						ActionsWindow.ActionData[def.id].callback = StringToWString(newCmd)
					end
					if HotbarHasItem then
						for _, hbId in ipairs(CollectActiveHotbarIds()) do
							for s = 1, 12 do
								if HotbarHasItem(hbId, s) then
									local slotInfo = SmartTarget.InspectSlot(hbId, s, 0)
									if slotInfo and slotInfo.actionId == def.id then
										SmartTarget.ApplySlotAction(hbId, s, 0, def.id, newNoto, newCount)
									end
								end
							end
						end
					end
					if UserSettingsChanged then
						pcall(UserSettingsChanged)
					end
				else
					SmartTarget.ApplySlotAction(hotbarId, itemIndex, subIndex, def.id, newNoto, newCount)
				end
			end,
		})
	end
end

-- Supports both Hotbar.lua's 5-arg signature:
--   ShowSlotTooltip(windowName, slotWin, hotbarId, itemIndex, bindingText)
-- and legacy 4-arg signature:
--   ShowSlotTooltip(hotbarId, itemIndex, subIndex, slotWindowName)
function SmartTarget.ShowSlotTooltip(arg1, arg2, arg3, arg4, arg5)
	local windowName, slotWin, hotbarId, itemIndex, subIndex, bindingText
	if type(arg1) == "string" then
		windowName  = arg1
		slotWin     = arg2
		hotbarId    = tonumber(arg3) or 0
		itemIndex   = tonumber(arg4) or 0
		subIndex    = 0
		bindingText = arg5 or L""
	else
		hotbarId    = tonumber(arg1) or 0
		itemIndex   = tonumber(arg2) or 0
		subIndex    = tonumber(arg3) or 0
		slotWin     = arg4
		windowName  = arg4
		bindingText = L""
	end

	local info = SmartTarget.InspectSlot(hotbarId, itemIndex, subIndex)
	if not info then return false end
	local def = SmartTarget.ACTION_DEFS[info.actionId]
	if not def then return false end

	local W = (Artemis and Artemis.W) or StringToWString
	local TF = Artemis.TargetFilter
	local bodyLines = { def.subtitle }

	if def.hasFilter then
		local filterDesc = (TF and TF.DescribeNoto and TF.DescribeNoto(info.noto)) or "カスタム"
		table.insert(bodyLines, "")
		table.insert(bodyLines, "適用フィルター: " .. filterDesc)
		if def.showCount then
			table.insert(bodyLines, "攻撃対象の上限数量: 最大 " .. tostring(info.count or 20) .. " 体 (戦闘フラグ自動ON)")
		end
		table.insert(bodyLines, "")
		table.insert(bodyLines, "[右クリック] ターゲットフィルター設定を変更")
	else
		table.insert(bodyLines, "")
		table.insert(bodyLines, "※ このアクションはフィルター不要で単独動作します")
	end

	if ItemProperties and ItemProperties.SetActiveItem then
		ItemProperties.SetActiveItem({
			windowName = windowName or slotWin or "ActionsWindow",
			itemId     = def.id,
			detail     = ItemProperties.DETAIL_LONG,
			itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
			binding    = bindingText or L"",
			title      = W(def.title),
			body       = W(table.concat(bodyLines, "\n")),
		})
		return true
	end
	return false
end

-- Legacy alias for opening MobilesOnScreen filter
function SmartTarget.OpenMobilesOnScreenFilter(dockspotWinName)
	if MobilesOnScreen and MobilesOnScreen.OpenDockFilterWindow then
		local dockId = 1
		if type(dockspotWinName) == "string" then
			local m = string.match(dockspotWinName, "^MoSDock_(%d+)$")
			if m then dockId = tonumber(m) or 1 end
		end
		MobilesOnScreen.OpenDockFilterWindow(dockId)
	end
end

----------------------------------------------------------------
-- 6. Hook HotbarSystem.SetActionOnHotbar & ActionEditWindow
----------------------------------------------------------------
function SmartTarget.InstallHooks()
	if not SmartTarget._leftClkHookInstalled and type(HandleSingleLeftClkTarget) == "function" then
		SmartTarget._rawLeftClkTarget = HandleSingleLeftClkTarget
		local origLeftClk = HandleSingleLeftClkTarget
		HandleSingleLeftClkTarget = function(targetId, ...)
			local cursorBefore = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) or false
			local res = origLeftClk(targetId, ...)
			if not SmartTarget.IsClearingTarget and not cursorBefore and not (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) then
				local tid = tonumber(targetId) or 0
				if tid > 0 and SmartTarget.PendingCursorTargetSync and (tonumber(SmartTarget.PendingCursorTargetSync.id) or 0) ~= tid then
					SmartTarget.PendingCursorTargetSync = nil
				end
				if tid > 0 and WindowData and WindowData.CurrentTarget then
					if not WindowData.CurrentTarget.HasTarget or tonumber(WindowData.CurrentTarget.TargetId) ~= tid then
						local pid = (WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
						if tid ~= pid and pid > 0 and SmartTarget._rawLeftClkTarget then
							SmartTarget.IsClearingTarget = true
							pcall(SmartTarget._rawLeftClkTarget, pid)
							SmartTarget.IsClearingTarget = false
							res = origLeftClk(tid, ...)
						end
						if not WindowData.CurrentTarget.HasTarget or tonumber(WindowData.CurrentTarget.TargetId) ~= tid then
							local isMob = (IsMobile and IsMobile(tid)) or (tid == pid)
							WindowData.CurrentTarget.TargetId   = tid
							WindowData.CurrentTarget.TargetType = isMob and ((TargetWindow and TargetWindow.MOBILE_TYPE) or 2) or ((TargetWindow and TargetWindow.OBJECT_TYPE) or 3)
							WindowData.CurrentTarget.HasTarget  = true
							if TargetWindow and TargetWindow.UpdateTarget then
								pcall(TargetWindow.UpdateTarget)
							end
						end
					end
				end
			end
			return res
		end
		SmartTarget._leftClkHookInstalled = true
	end

	if not SmartTarget._hooksInstalled and HotbarSystem and HotbarSystem.SetActionOnHotbar then
		SmartTarget._origSetActionOnHotbar = HotbarSystem.SetActionOnHotbar
		HotbarSystem.SetActionOnHotbar = function(actionType, actionId, iconId, hotbarId, itemIndex)
			local res = SmartTarget._origSetActionOnHotbar(actionType, actionId, iconId, hotbarId, itemIndex)
			local aid = tonumber(actionId) or 0
			if SmartTarget.ACTION_DEFS[aid] then
				SmartTarget.OpenHotbarSlotFilter(hotbarId, itemIndex, 0, aid)
			end
			return res
		end
		SmartTarget._hooksInstalled = true
	end

	if not SmartTarget._actionEditHookInstalled and ActionEditWindow and ActionEditWindow.OpenEditWindow then
		SmartTarget._origActionEditOpen = ActionEditWindow.OpenEditWindow
		ActionEditWindow.OpenEditWindow = function(actionType, anchorWindow, hotbarId, itemIndex, subIndex, actionId)
			local sIdx = tonumber(subIndex) or 0
			if SmartTarget.IsRunnerSlot(hotbarId, itemIndex, sIdx) then
				if DoesWindowNameExist and DoesWindowNameExist("ActionEditMacro") and WindowGetShowing("ActionEditMacro") then
					WindowSetShowing("ActionEditMacro", false)
				end
				SmartTarget.OpenHotbarSlotFilter(hotbarId, itemIndex, sIdx, 5209)
				return
			end
			return SmartTarget._origActionEditOpen(actionType, anchorWindow, hotbarId, itemIndex, subIndex, actionId)
		end
		SmartTarget._actionEditHookInstalled = true
	end
end

----------------------------------------------------------------
-- 7. FastTick (Runner Cleanup, Criminal Confirm, Migration & All Kill Cursor)
----------------------------------------------------------------
function SmartTarget.FastTick(dt)
	local now = (Interface and Interface.TimeSinceLogin) or 0

	-- Run post-login migration twice (on first tick & +1.2s) so all restored Hotbars are converted automatically
	if SmartTarget.MigrationPassesDone < 2 and now >= (SmartTarget.NextMigrationAt or 0) then
		SmartTarget.MigrationPassesDone = SmartTarget.MigrationPassesDone + 1
		SmartTarget.NextMigrationAt     = now + 1.20
		pcall(SmartTarget.ScanAndMigrateAttackAllSlots)
	end

	-- Complete deferred C++ [0x00E38150] bounce if ClearTarget ran while a spell cursor was open
	if SmartTarget.PendingPostCursorBounce and not (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) then
		SmartTarget.PendingPostCursorBounce = false
		if not (WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.HasTarget == true) then
			local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
			local clickFn = SmartTarget._rawLeftClkTarget or (Interface and Interface.org_HandleSingleLeftClkTarget)
			if pid > 0 and clickFn then
				SmartTarget.IsClearingTarget = true
				pcall(clickFn, pid)
				pcall(clickFn, 0)
				SmartTarget.IsClearingTarget = false
				if WindowData and WindowData.CurrentTarget then
					WindowData.CurrentTarget.TargetId     = 0
					WindowData.CurrentTarget.TargetType   = 0
					WindowData.CurrentTarget.HasTarget    = false
					WindowData.CurrentTarget.HasPaperdoll = false
				end
			end
		end
	end

	-- Complete 1-shot async target selection if Frame 0 awaited C++ 0x00635C50 MobileName response
	if SmartTarget.PendingAsyncTarget then
		local pend = SmartTarget.PendingAsyncTarget
		local tickNow = (now > 0 and now) or (Artemis.Scheduler and tonumber(Artemis.Scheduler.TotalTime)) or 0
		if tickNow > (pend.expireAt or 0) then
			SmartTarget.PendingAsyncTarget = nil
		else
			if pend.mode == "near" then
				Actions.NearTarget(pend.noto, pend.maxDist, true)
			elseif pend.mode == "next" then
				Actions.NextTarget(pend.noto, pend.maxDist, true)
			elseif pend.mode == "allkill" then
				Actions.AllKillNearTarget(pend.noto, pend.maxDist, true)
			else
				SmartTarget.PendingAsyncTarget = nil
			end
		end
	end

	-- Safety timeout for intermediate target HUD suppression
	if SmartTarget.SuppressIntermediateTargetId and now > (SmartTarget.SuppressIntermediateExpire or 0) then
		SmartTarget.SuppressIntermediateTargetId = nil
		SmartTarget.SuppressIntermediateExpire   = 0
	end

	-- Auto-accept criminal notification when attacking gray/criminal targets via AttackAll
	if SmartTarget.PendingCriminalAccept or SmartTarget._savedEngineAttackGuards ~= nil then
		SmartTarget.PendingCriminalAccept = false
		if AcceptCriminalNotification then
			pcall(AcceptCriminalNotification)
		end
	end

	-- Safety timeout for temporary C++ attack guard suspension
	if SmartTarget._savedEngineAttackGuards ~= nil and now >= (SmartTarget._engineGuardsExpireAt or 0) then
		SmartTarget.RestoreEngineAttackGuards()
	end

	-- BUG-181 / BUG-264: Sync C++ CurrentTarget & 3D foot Target Ring on the very first frame after a SmartTarget cursor closes
	if SmartTarget.PendingCursorTargetSync then
		local sync = SmartTarget.PendingCursorTargetSync
		local sId = tonumber(sync.id) or 0
		local stepDt = tonumber(dt) or 0.05
		if stepDt < 0 then stepDt = 0 end
		if stepDt > 0.25 then stepDt = 0.25 end
		sync.elapsed = (tonumber(sync.elapsed) or 0) + stepDt
		local maxWait = tonumber(sync.maxWait) or 1.20
		local curUp = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) or false
		local curTargetNow = (WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.HasTarget == true and tonumber(WindowData.CurrentTarget.TargetId)) or 0
		local isObjSync = (sync.isObject == true)
		local targetInvalid = (sId <= 0 or sync.elapsed > maxWait)
			or (isObjSync and (IsValidObject and not IsValidObject(sId)))
			or ((not isObjSync) and (IsMobile and not IsMobile(sId)))
		if targetInvalid then
			SmartTarget.PendingCursorTargetSync = nil
		elseif curTargetNow > 0 and curTargetNow ~= sId then
			-- Target already switched to another valid target; never roll back
			SmartTarget.PendingCursorTargetSync = nil
		elseif not curUp then
			SmartTarget.PendingCursorTargetSync = nil
			if isObjSync then
				SmartTarget.ForceSelectObject(sId, true, false)
			else
				SmartTarget.ForceSelectTarget(sId, true, false)
			end
			if TargetWindow and TargetWindow.UpdateTarget then
				pcall(TargetWindow.UpdateTarget)
			end
			if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.TARGET_SEND_ID_CLIENT then
				pcall(BroadcastEvent, SystemData.Events.TARGET_SEND_ID_CLIENT)
			end
		end
	end

	-- Post-attack 80ms 3D Target Ring refresh (locks nearestId after server Packet 0xAA combatant responses)
	if SmartTarget.PostAttackRefreshId and now >= (SmartTarget.PostAttackRefreshAt or 0) then
		local refreshId = SmartTarget.PostAttackRefreshId
		SmartTarget.PostAttackRefreshId = nil
		SmartTarget.PostAttackRefreshAt = 0
		if refreshId > 0 and (not IsMobile or IsMobile(refreshId)) and not (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) then
			SmartTarget.ForceSelectTarget(refreshId, true, false)
			if TargetWindow and TargetWindow.UpdateTarget then
				pcall(TargetWindow.UpdateTarget)
			end
			if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.TARGET_SEND_ID_CLIENT then
				pcall(BroadcastEvent, SystemData.Events.TARGET_SEND_ID_CLIENT)
			end
		end
	end

	-- Expire stale or dead AttackAll flagged mobile highlights
	if SmartTarget.FlaggedMobiles then
		local TF = Artemis and Artemis.TargetFilter
		for fId, expAt in pairs(SmartTarget.FlaggedMobiles) do
			local mData = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[fId]
			local isDead
			if TF and TF.IsMobileTrulyDead then
				isDead = TF.IsMobileTrulyDead(fId, mData)
			else
				isDead = (mData and mData.IsDead == true) or false
			end
			local gone = (IsMobile and not IsMobile(fId)) or false
			if (now > 0 and now > expAt) or isDead or gone then
				SmartTarget.FlaggedMobiles[fId] = nil
				if MobileHealthBar and MobileHealthBar.RefreshNameColor then
					pcall(MobileHealthBar.RefreshNameColor, fId)
				end
			end
		end
	end

	-- Restore temporary attack steps appended to a user-authored MacroStudio macro after finish
	if SmartTarget.PendingUserMacroRestore then
		local req = SmartTarget.PendingUserMacroRestore
		SmartTarget.PendingUserMacroRestore = nil
		local mIdx = SmartTarget.ResolveMacroIndexById(req.macroId)
		if mIdx > 0 and SystemData and SystemData.MacroSystem and UserActionMacroGetNumActions and UserActionMacroRemoveAction then
			local macroBarId = SystemData.MacroSystem.STATIC_MACRO_ID
			local numSteps = tonumber(UserActionMacroGetNumActions(macroBarId, mIdx)) or 0
			if numSteps > req.baseStepCount then
				SmartTarget.IsPopulatingMacro = true
				for i = numSteps, req.baseStepCount + 1, -1 do
					pcall(UserActionMacroRemoveAction, macroBarId, mIdx, i)
				end
				SmartTarget.IsPopulatingMacro = false
			end
		end
	end

	if SmartTarget.PendingAllKillTargetId then
		if now > (SmartTarget.PendingAllKillExpire or 0) then
			SmartTarget.PendingAllKillTargetId = nil
			return
		end
		if WindowData and WindowData.Cursor and WindowData.Cursor.target == true then
			local mobId = SmartTarget.PendingAllKillTargetId
			SmartTarget.PendingAllKillTargetId = nil
			if HandleSingleLeftClkTarget then
				HandleSingleLeftClkTarget(mobId)
			end
		end
	end
end

function SmartTarget.RegisterActionData()
	if not ActionsWindow or not ActionsWindow.ActionData then
		return
	end
	local W = (Artemis and Artemis.W) or StringToWString
	local cmdType = (SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_USER_COMMAND) or 57

	local orderedIds = { 5202, 5201, 5212, 5213, 5200, 5209, 5211, 5204, 5205, 5203, 5208 }

	for i = 1, #orderedIds do
		local id = orderedIds[i]
		local def = SmartTarget.ACTION_DEFS[id]
		if def then
			local initNoto = def.defaultNoto
			if def.hasFilter and id ~= 5204 and Artemis.TargetFilter and Artemis.TargetFilter.GetSavedDefaultNoto then
				initNoto = Artemis.TargetFilter.GetSavedDefaultNoto()
			end
			local initCnt = (Artemis.TargetFilter and Artemis.TargetFilter.GetSavedDefaultCount and Artemis.TargetFilter.GetSavedDefaultCount()) or def.defaultCount or 20
			local defaultCmd = SmartTarget.BuildCommandCallback(def, initNoto, initCnt)
			local kwStr = def.keywords or ""
			local searchBlob = string.lower(table.concat({ tostring(id), def.name or "", def.title or "", def.subtitle or "", defaultCmd, kwStr }, " "))
			ActionsWindow.ActionData[id] = {
				type           = cmdType,
				inActionWindow = true,
				iconId         = def.iconId,
				nameTid        = nil,
				detailTid      = nil,
				nameString     = W(def.name),
				detailString   = W(def.subtitle),
				callback       = StringToWString(defaultCmd),
				searchKeywords = kwStr ~= "" and kwStr or nil,
				_searchBlob    = searchBlob,
			}
		end
	end

	-- Remove any retired 52xx targeting action IDs from Group 6 and place the 9 actions in exact order
	if ActionsWindow.Groups and ActionsWindow.Groups[6] and type(ActionsWindow.Groups[6].index) == "table" then
		local idxList = ActionsWindow.Groups[6].index
		for i = #idxList, 1, -1 do
			local aId = tonumber(idxList[i]) or 0
			if aId >= 5200 and aId < 5300 and aId ~= 5206 and aId ~= 5207 then
				table.remove(idxList, i)
			end
		end
		for i = #orderedIds, 1, -1 do
			table.insert(idxList, 1, orderedIds[i])
		end
	end

	if ActionsWindow.DataInitialized and ActionsWindow.RebuildLookupCache then
		pcall(ActionsWindow.RebuildLookupCache)
	end
end

function SmartTarget.ApplyTheme()
	if Artemis.TargetFilter and Artemis.TargetFilter.ApplyTheme then
		Artemis.TargetFilter.ApplyTheme()
	end
end

function SmartTarget.Initialize()
	SmartTarget.MigrationPassesDone = 0
	SmartTarget.NextMigrationAt     = 0
	SmartTarget.RegisterActionData()
	SmartTarget.InstallHooks()
	pcall(SmartTarget.ScanAndMigrateAttackAllSlots)
	if Artemis.Scheduler then
		Artemis.Scheduler.Register("SmartTargetFast", "fast", SmartTarget.FastTick)
	end
end

function SmartTarget.Shutdown()
	SmartTarget.RestoreEngineAttackGuards()
	SmartTarget.PendingAsyncTarget            = nil
	SmartTarget.PendingCursorTargetSync       = nil
	SmartTarget.PendingPostCursorBounce       = false
	SmartTarget.PendingAllKillTargetId       = nil
	SmartTarget.SuppressIntermediateTargetId = nil
	SmartTarget.SuppressIntermediateExpire   = 0
	SmartTarget.PendingCriminalAccept        = false
	SmartTarget.PostAttackCleanupMacroId     = nil
	SmartTarget.PostAttackCleanupAt          = 0
	SmartTarget.PostAttackRefreshId          = nil
	SmartTarget.PostAttackRefreshAt          = 0
	SmartTarget.FlaggedMobiles               = {}
end
