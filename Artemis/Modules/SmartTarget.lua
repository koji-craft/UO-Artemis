----------------------------------------------------------------
-- Artemis Shortcut Target Actions Module (SmartTarget)
-- File: Modules/SmartTarget.lua
--
-- Implements the 8 Consolidated Shortcut Targeting Actions:
--  1. Near Target + Filter                           (ID: 5202) [Filterable]
--  2. Next Target + Filter                           (ID: 5201) [Filterable]
--  3. 負傷モバイル Target + Filter                   (ID: 5204) [Filterable]
--  4. Previous Target                                (ID: 5200) [No Filter]
--  5. 負傷パーティ (単独アイコン)                    (ID: 5205) [No Filter]
--  6. 自ペット (単独アイコン)                        (ID: 5203) [No Filter]
--  7. 数量指定ターゲットを攻撃 + Filter (戦闘フラグ) (ID: 5209) [Filterable + Quantity]
--  8. All Kill Near Target + Filter                  (ID: 5211) [Filterable]
--
-- Uses Artemis.TargetFilter (Modules/TargetFilter.lua) for all filter
-- evaluation and filter configuration UI.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.SmartTarget = Artemis.SmartTarget or {}
SmartTarget = Artemis.SmartTarget

local SmartTarget = Artemis.SmartTarget

SmartTarget.ATTACK_ALL_ACTION_ID   = 5209
SmartTarget.ATTACK_ALL_ICON        = 890002
SmartTarget.RUNNER_MACRO_NAME      = L"AttackAll_Auto"
SmartTarget.FLAGGED_EXPIRE_SECONDS = 60.0

SmartTarget.NextTargetIndex              = 0
SmartTarget.PrevHistoryCursor            = 0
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

----------------------------------------------------------------
-- 1. Action Metadata Table (8 Consolidated Actions)
----------------------------------------------------------------
SmartTarget.ACTION_DEFS = {
	[5202] = {
		id          = 5202,
		iconId      = 865008,
		name        = "Near Target + Filter",
		title       = "Near Target (最近接ターゲット + フィルター)",
		subtitle    = "条件に一致する最も近い対象をターゲットします",
		hasFilter   = true,
		showCount   = false,
		funcName    = "Actions.NearTarget",
		defaultNoto = "0001111000110000000011100",
	},
	[5201] = {
		id          = 5201,
		iconId      = 865007,
		name        = "Next Target + Filter",
		title       = "Next Target (次ターゲット順送り + フィルター)",
		subtitle    = "条件に一致する画面内の対象を順番にターゲットします",
		hasFilter   = true,
		showCount   = false,
		funcName    = "Actions.NextTarget",
		defaultNoto = "0001111000110000000011100",
	},
	[5204] = {
		id          = 5204,
		iconId      = 865002,
		name        = "負傷モバイル Target + Filter",
		title       = "負傷モバイル Target (最低HP率 + フィルター)",
		subtitle    = "条件に一致する対象のうち最もHP割合が低い対象をターゲットします",
		hasFilter   = true,
		showCount   = false,
		funcName    = "Actions.InjuredMobile",
		defaultNoto = "0110000000000010000100000",
	},
	[5200] = {
		id          = 5200,
		iconId      = 865006,
		name        = "Previous Target",
		title       = "Previous Target (直前のターゲットに戻る)",
		subtitle    = "フィルター不要・ターゲット履歴を逆順に辿ります",
		hasFilter   = false,
		showCount   = false,
		funcName    = "Actions.PrevTarget",
	},
	[5205] = {
		id          = 5205,
		iconId      = 865003,
		name        = "負傷パーティ",
		title       = "負傷パーティ (最低HPパーティメンバー)",
		subtitle    = "フィルター不要・最もHP割合が低いパーティメンバーをターゲットします",
		hasFilter   = false,
		showCount   = false,
		funcName    = "Actions.InjuredParty",
	},
	[5203] = {
		id          = 5203,
		iconId      = 865001,
		name        = "自ペット",
		title       = "自ペット (配下ペットをターゲット)",
		subtitle    = "フィルター不要・負傷中または最も近い自分のペットをターゲットします",
		hasFilter   = false,
		showCount   = false,
		funcName    = "Actions.InjuredFollower",
	},
	[5209] = {
		id           = 5209,
		iconId       = 890002,
		name         = "数量指定ターゲットを攻撃 + Filter",
		title        = "数量指定ターゲットを攻撃 + Filter (戦闘フラグつき)",
		subtitle     = "戦闘モードへ移行し、条件に一致する対象を指定数量まで一斉攻撃します",
		hasFilter    = true,
		showCount    = true,
		defaultCount = 20,
		funcName     = "Actions.AttackAll",
		defaultNoto  = "0001111000110000000011100",
	},
	[5211] = {
		id          = 5211,
		iconId      = 890045,
		name        = "All Kill Near Target + Filter",
		title       = "All Kill Near Target + Filter",
		subtitle    = "「all kill」を発言し、条件に一致する最も近い対象へ自動でターゲットカーソルを当てます",
		hasFilter   = true,
		showCount   = false,
		funcName    = "Actions.AllKillNearTarget",
		defaultNoto = "0001111000110000000011100",
	},
}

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

local function SafeEvaluateTarget(mobId, noto, maxDist, allowTownNpc, allowInvul)
	local TF = Artemis.TargetFilter
	if not TF or not TF.Evaluate then return false end
	local ok, allowed = pcall(TF.Evaluate, mobId, noto, maxDist, allowTownNpc, allowInvul)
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

	pcall(RegisterWindowData, WindowData.MobileStatus.Type, mobileId)
	pcall(RegisterWindowData, WindowData.MobileName.Type, mobileId)

	local cursorActive = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true)
	if cursorActive then
		if recordHistory and HandleSingleLeftClkTarget then
			HandleSingleLeftClkTarget(mobileId)
			return true
		end
		if WindowData and WindowData.CurrentTarget then
			WindowData.CurrentTarget.TargetId   = mobileId
			WindowData.CurrentTarget.TargetType = (TargetWindow and TargetWindow.MOBILE_TYPE) or (TargetWindow and TargetWindow.MobileType) or 2
			WindowData.CurrentTarget.HasTarget  = true
		end
		return true
	end

	if recordHistory and WindowData and WindowData.CurrentTarget then
		local prevId = tonumber(WindowData.CurrentTarget.TargetId) or 0
		if prevId > 0 and prevId ~= mobileId and TargetWindow and TargetWindow.PreviousTargets then
			table.insert(TargetWindow.PreviousTargets, prevId)
		end
	end

	-- In UOSA.exe SetCurrentTarget (0x005D1ED0), if C++ [0x00E38150] already equals mobileId,
	-- C++ returns early without recreating the 3D Target Ring [0x00E3A3D8].
	-- Bouncing via PlayerId first guarantees [0x00E38150] != mobileId so the 3D Target Ring always moves/appears.
	local clickFn = (Interface and Interface.org_HandleSingleLeftClkTarget) or HandleSingleLeftClkTarget
	if clickFn then
		if bounceIfSame then
			local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
			if playerId > 0 and mobileId ~= playerId then
				clickFn(playerId)
			end
		end
		clickFn(mobileId)
	end

	if WindowData and WindowData.CurrentTarget then
		WindowData.CurrentTarget.TargetId   = mobileId
		WindowData.CurrentTarget.TargetType = (TargetWindow and TargetWindow.MOBILE_TYPE) or (TargetWindow and TargetWindow.MobileType) or 2
		WindowData.CurrentTarget.HasTarget  = true
	end
	if TargetWindow then
		TargetWindow.TargetId  = mobileId
		TargetWindow.HasTarget = true
	end
	return true
end

function SmartTarget.ApplyTarget(mobileId)
	if not SmartTarget.ForceSelectTarget(mobileId, true, true) then
		return false
	end
	if TargetWindow and TargetWindow.UpdateTarget then
		pcall(TargetWindow.UpdateTarget)
	end
	if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.TARGET_SEND_ID_CLIENT then
		pcall(BroadcastEvent, SystemData.Events.TARGET_SEND_ID_CLIENT)
	end
	return true
end

-- Lightweight C++ CurrentTarget switcher executed immediately before each TYPE_ATTACK_CURRENT_TARGET (67) macro step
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
	if WindowData and WindowData.Cursor and WindowData.Cursor.target == true then
		return
	end
	SmartTarget.ForceSelectTarget(id, true, false)
end

----------------------------------------------------------------
-- 3. Implementation of the 8 Shortcut Target Actions
----------------------------------------------------------------
Actions = Actions or {}

-- [Action 1] 5202: Near Target + Filter
function Actions.NearTarget(notoString)
	local TF = Artemis.TargetFilter
	if not TF then return end
	local noto = NormalizeNoto25(notoString, TF.DEFAULT_ATTACK_NOTO)
	local mobiles = TF.GetAllOnScreenMobiles()

	local bestId = nil
	local bestDist = 9999

	for i = 1, #mobiles do
		local mobId = mobiles[i]
		if SafeEvaluateTarget(mobId, noto, 22, false, false) then
			local dist = (GetDistanceFromPlayer and GetDistanceFromPlayer(mobId)) or 99
			if dist < 0 then dist = 99 end
			if dist < bestDist or (dist == bestDist and (not bestId or mobId < bestId)) then
				bestDist = dist
				bestId = mobId
			end
		end
	end

	if bestId then
		SmartTarget.ApplyTarget(bestId)
	end
end

-- [Action 2] 5201: Next Target + Filter
function Actions.NextTarget(notoString)
	local TF = Artemis.TargetFilter
	if not TF then return end
	local noto = NormalizeNoto25(notoString, TF.DEFAULT_ATTACK_NOTO)
	local mobiles = TF.GetAllOnScreenMobiles()

	local valid = {}
	for i = 1, #mobiles do
		local mobId = mobiles[i]
		if SafeEvaluateTarget(mobId, noto, 22, false, false) then
			table.insert(valid, mobId)
		end
	end
	if #valid == 0 then return end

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

-- [Action 3] 5204: 負傷モバイル Target + Filter
function Actions.InjuredMobile(notoString)
	local TF = Artemis.TargetFilter
	if not TF then return end
	local noto = NormalizeNoto25(notoString, TF.DEFAULT_INJURED_NOTO)
	local mobiles = TF.GetAllOnScreenMobiles()

	local bestId = nil
	local bestRatio = 999.0
	local bestDist = 9999

	for i = 1, #mobiles do
		local mobId = mobiles[i]
		if SafeEvaluateTarget(mobId, noto, 22, false, false) then
			pcall(RegisterWindowData, WindowData.MobileStatus.Type, mobId)
			local mData = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobId]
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

function SmartTarget.ResolveRunnerMacroIndex(macroId)
	macroId = tonumber(macroId) or 0
	if macroId > 0 and MacroSystemGetMacroIndexById then
		local idx = tonumber(MacroSystemGetMacroIndexById(macroId)) or 0
		if idx > 0 and SmartTarget.IsAttackAllRunnerMacroIndex(idx) then
			return idx
		end
	end
	if MacroSystemGetNumMacros and SystemData and SystemData.MacroSystem then
		local macroBarId = SystemData.MacroSystem.STATIC_MACRO_ID
		local numMacros = tonumber(MacroSystemGetNumMacros()) or 0
		if macroId > 0 and UserActionGetId then
			for i = 1, numMacros do
				if (tonumber(UserActionGetId(macroBarId, i, 0)) or 0) == macroId then
					return i
				end
			end
		end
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
	return string.format('script SmartTarget.OnAttackAllMacroStart(%d, "%s", %d)', tonumber(macroId) or 0, noto, count)
end

function SmartTarget.PopulateRunnerMacro(macroIndex, notoString, maxCount)
	macroIndex = tonumber(macroIndex) or 0
	if macroIndex <= 0 or not SystemData or not SystemData.MacroSystem or not UserActionMacroAddNewAction then
		return 0
	end
	SmartTarget.IsPopulatingMacro = true

	local macroBarId = SystemData.MacroSystem.STATIC_MACRO_ID
	local macroId = (UserActionGetId and tonumber(UserActionGetId(macroBarId, macroIndex, 0))) or 0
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

function SmartTarget.RebuildRunnerSteps2ToEnd(macroIndex, targetIds, macroId)
	macroIndex = tonumber(macroIndex) or 0
	if macroIndex <= 0 or not SystemData or not SystemData.MacroSystem or not UserActionMacroAddNewAction then
		return
	end
	SmartTarget.IsPopulatingMacro = true

	local macroBarId = SystemData.MacroSystem.STATIC_MACRO_ID
	local mId = tonumber(macroId) or (UserActionGetId and tonumber(UserActionGetId(macroBarId, macroIndex, 0))) or 0
	local numActions = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(macroBarId, macroIndex))) or 0

	-- Remove Steps numActions down to 2 (NEVER remove Step 1 while Step 1 is currently executing!)
	if UserActionMacroRemoveAction and numActions >= 2 then
		for i = numActions, 2, -1 do
			pcall(UserActionMacroRemoveAction, macroBarId, macroIndex, i)
		end
	end

	-- Step 2: Always force War Mode ON natively via C++ TYPE_WAR_MODE (Action 27)
	pcall(UserActionMacroAddNewAction, macroBarId, macroIndex, SystemData.UserAction.TYPE_WAR_MODE, 27, 0)

	local count = (type(targetIds) == "table") and #targetIds or 0
	local nearestId = (count > 0) and targetIds[count] or nil

	if count > 0 then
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
				local finCmd = string.format("script SmartTarget.OnAttackAllMacroFinish(%d, %d)", nearestId, mId)
				pcall(UserActionSpeechSetText, macroBarId, macroIndex, finIdx, StringToWString(finCmd))
			end
		end
	end

	SmartTarget.IsPopulatingMacro = false
end

function SmartTarget.OnAttackAllMacroFinish(nearestId, macroId)
	SmartTarget.SuppressIntermediateTargetId = nil
	SmartTarget.SuppressIntermediateExpire   = 0

	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local id = tonumber(nearestId) or 0
	if id > 0 and (not IsMobile or IsMobile(id)) then
		SmartTarget.ForceSelectTarget(id, true, false)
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

	if tonumber(macroId) and tonumber(macroId) > 0 then
		SmartTarget.PostAttackCleanupMacroId = tonumber(macroId)
		SmartTarget.PostAttackCleanupAt      = now + 0.35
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

function SmartTarget.OnAttackAllMacroStart(macroId, notoString, maxCount)
	SmartTarget.PostAttackCleanupMacroId = nil
	SmartTarget.PostAttackCleanupAt      = 0
	SmartTarget.PostAttackRefreshId      = nil
	SmartTarget.PostAttackRefreshAt      = 0

	-- Reset previous test highlight flags so each AttackAll press clearly highlights the newly flagged targets
	SmartTarget.ClearAllFlaggedMobiles()

	local mIdx = SmartTarget.ResolveRunnerMacroIndex(macroId)
	local validTargets = SmartTarget.CollectSortedAttackTargets(notoString, maxCount)

	if #validTargets == 0 then
		if mIdx > 0 then
			SmartTarget.RebuildRunnerSteps2ToEnd(mIdx, nil, macroId)
		elseif UserActionWarMode then
			pcall(UserActionWarMode)
		end
		return
	end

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

	SmartTarget.ForceSelectTarget(nearestId, true, false)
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

	if mIdx > 0 then
		SmartTarget.RebuildRunnerSteps2ToEnd(mIdx, orderedIds, macroId)
	end
	SmartTarget.PendingCriminalAccept = true
end

function Actions.AttackAll(notoString, maxCount, macroId)
	if tonumber(macroId) and tonumber(macroId) > 0 then
		SmartTarget.OnAttackAllMacroStart(tonumber(macroId), notoString, maxCount)
		return
	end

	-- Standalone fallback if invoked manually via /script Actions.AttackAll(...)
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
function Actions.AllKillNearTarget(notoString)
	local TF = Artemis.TargetFilter
	if not TF then return end
	local noto = NormalizeNoto25(notoString, TF.DEFAULT_ATTACK_NOTO)
	local mobiles = TF.GetAllOnScreenMobiles()

	local bestId = nil
	local bestDist = 9999

	for i = 1, #mobiles do
		local mobId = mobiles[i]
		if SafeEvaluateTarget(mobId, noto, 22, false, false) then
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

		if SendChat and ChatSettings and ChatSettings.Channels and SystemData and SystemData.ChatLogFilters then
			local sayChan = ChatSettings.Channels[SystemData.ChatLogFilters.SAY]
			if sayChan and sayChan.serverCmd then
				SendChat(sayChan.serverCmd, L"/say all kill")
				return
			end
		end
		if SendChat then
			pcall(SendChat, L"/say all kill")
		end
	end
end

----------------------------------------------------------------
-- 4. Parsing & Saving Hotbar / Macro Slot Command Strings
----------------------------------------------------------------
function SmartTarget.ParseCommandText(cmdText)
	if not cmdText then return nil end
	local str = (type(cmdText) == "wstring") and WStringToString(cmdText) or tostring(cmdText)
	if not str or str == "" then return nil end

	-- Match SmartTarget.OnAttackAllMacroStart(macroId, "noto", count)
	local notoRun, cntRun = string.match(str, 'OnAttackAllMacroStart%s*%(%s*%d+%s*,%s*"([01]+)"%s*,%s*(%d+)')
	if notoRun then
		return 5209, NormalizeNoto25(notoRun), tonumber(cntRun) or 20
	end
	-- Legacy Onion 5-arg OnAttackAllMacroStart(macroIndex, "noto", dist, "mode", count)
	local notoLeg, _, _, cntLeg = string.match(str, 'OnAttackAllMacroStart%s*%(%s*%d+%s*,%s*"([01]+)"%s*,%s*(%d+)%s*,%s*"(%a+)"%s*,%s*(%d+)')
	if notoLeg then
		return 5209, NormalizeNoto25(notoLeg), tonumber(cntLeg) or 20
	end
	if string.find(str, "OnAttackAllMacroStart", 1, true) then
		return 5209, nil, 20
	end

	-- Match Actions.AttackAll("noto", count)
	local notoAtk, cntAtk = string.match(str, 'Actions%.AttackAll%s*%(%s*"([01]+)"%s*,%s*(%d+)')
	if notoAtk then
		return 5209, NormalizeNoto25(notoAtk), tonumber(cntAtk) or 20
	end
	local notoAtkOnly = string.match(str, 'Actions%.AttackAll%s*%(%s*"([01]+)"')
	if notoAtkOnly then
		return 5209, NormalizeNoto25(notoAtkOnly), 20
	end
	if string.find(str, "Actions.AttackAll", 1, true) then
		return 5209, nil, 20
	end

	-- Match Actions.AllKillNearTarget("noto")
	local notoAK = string.match(str, 'Actions%.AllKillNearTarget%s*%(%s*"([01]+)"')
	if notoAK then
		return 5211, NormalizeNoto25(notoAK), nil
	end
	if string.find(str, "Actions.AllKillNearTarget", 1, true) then
		return 5211, nil, nil
	end

	-- Match Actions.NearTarget("noto")
	local notoNear = string.match(str, 'Actions%.NearTarget%s*%(%s*"([01]+)"')
	if notoNear then
		return 5202, NormalizeNoto25(notoNear), nil
	end
	if string.find(str, "Actions.NearTarget", 1, true) then
		return 5202, nil, nil
	end

	-- Match Actions.NextTarget("noto")
	local notoNext = string.match(str, 'Actions%.NextTarget%s*%(%s*"([01]+)"')
	if notoNext then
		return 5201, NormalizeNoto25(notoNext), nil
	end
	if string.find(str, "Actions.NextTarget", 1, true) then
		return 5201, nil, nil
	end

	-- Match Actions.InjuredMobile("noto")
	local notoInj = string.match(str, 'Actions%.InjuredMobile%s*%(%s*"([01]+)"')
	if notoInj then
		return 5204, NormalizeNoto25(notoInj), nil
	end
	if string.find(str, "Actions.InjuredMobile", 1, true) then
		return 5204, nil, nil
	end

	-- Match standalone actions
	if string.find(str, "Actions.PrevTarget", 1, true) then
		return 5200, nil, nil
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

	-- Case A: Inspecting a Macro directly (e.g. Hotbar.ItemMouseOver converted TYPE_MACRO_REFERENCE -> STATIC_MACRO_ID)
	if hotbarId == staticMacroId and subIndex == 0 then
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

	-- Case B: Slot is a Macro Reference pointing to a legacy AttackAll_Auto macro
	if SystemData and SystemData.UserAction and actionType == SystemData.UserAction.TYPE_MACRO_REFERENCE then
		local macroIndex = actionId
		if MacroSystemGetMacroIndexById then
			local resolvedIdx = tonumber(MacroSystemGetMacroIndexById(actionId)) or 0
			if resolvedIdx > 0 then
				macroIndex = resolvedIdx
			end
		end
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
						local mId = tonumber(UserActionGetId(hbId, slot, 0)) or 0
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
			local mId = (UserActionGetId and tonumber(UserActionGetId(macroBarId, mIdx, 0))) or 0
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
	local curActId = UserActionGetId and tonumber(UserActionGetId(hotbarId, itemIndex, 0)) or 0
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
								and (tonumber(UserActionGetId(hbId, s, 0)) or 0) == curActId then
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

function SmartTarget.ScanAndMigrateAttackAllSlots()
	if SmartTarget.IsPopulatingMacro or not SystemData or not SystemData.MacroSystem or not SystemData.UserAction then
		return
	end

	local def5209 = SmartTarget.ACTION_DEFS[5209]
	local macroBarId = SystemData.MacroSystem.STATIC_MACRO_ID

	-- 1. Migrate any raw Action 5209 / Actions.AttackAll hotbar slot into a dedicated AttackAll_Auto runner macro
	if HotbarHasItem and UserActionGetType and UserActionGetId then
		for _, hbId in ipairs(CollectActiveHotbarIds()) do
			for slot = 1, 12 do
				if HotbarHasItem(hbId, slot) then
					local aType = UserActionGetType(hbId, slot, 0)
					local aId   = tonumber(UserActionGetId(hbId, slot, 0)) or 0
					if aType ~= SystemData.UserAction.TYPE_MACRO_REFERENCE then
						local spTxt = ReadSlotSpeechText(hbId, slot, 0)
						local parsedId, parsedNoto, parsedCount = SmartTarget.ParseCommandText(spTxt)
						if aId == 5209 or parsedId == 5209 then
							local noto = parsedNoto or (def5209 and def5209.defaultNoto)
							local cnt  = parsedCount or (def5209 and def5209.defaultCount) or 20
							SmartTarget.EnsureSlotRunnerMacro(hbId, slot, noto, cnt)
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

	-- 2. Migrate any user-created macro whose Step 1 was a raw Action 5209 / Actions.AttackAll command
	if MacroSystemGetNumMacros and UserActionMacroGetNumActions then
		local numMacros = tonumber(MacroSystemGetNumMacros()) or 0
		for mIdx = 1, numMacros do
			local numSteps = tonumber(UserActionMacroGetNumActions(macroBarId, mIdx)) or 0
			if numSteps >= 1 then
				local step1 = ReadSlotSpeechText(macroBarId, mIdx, 1)
				if step1 then
					local s = (type(step1) == "wstring") and WStringToString(step1) or tostring(step1)
					if s and string.find(s, "Actions.AttackAll", 1, true) and not string.find(s, "OnAttackAllMacroStart", 1, true) then
						local _, pNoto, pCnt = SmartTarget.ParseCommandText(s)
						SmartTarget.PopulateRunnerMacro(mIdx, pNoto or (def5209 and def5209.defaultNoto), pCnt or 20)
					end
				end
			end
		end
	end

	SmartTarget.CleanupOrphanedRunnerMacros()
end

function SmartTarget.BuildCommandCallback(def, notoString, maxCount)
	if not def then return "" end
	if def.id == 5209 then
		local noto = NormalizeNoto25(notoString, def.defaultNoto)
		local count = math.max(1, math.min(40, math.floor((tonumber(maxCount) or def.defaultCount or 20) + 0.5)))
		return string.format('script %s("%s", %d)', def.funcName, noto, count)
	elseif def.hasFilter then
		local noto = NormalizeNoto25(notoString, def.defaultNoto)
		return string.format('script %s("%s")', def.funcName, noto)
	else
		return string.format('script %s()', def.funcName)
	end
end

function SmartTarget.ApplySlotAction(hotbarId, itemIndex, subIndex, actionId, notoString, maxCount)
	local def = SmartTarget.ACTION_DEFS[tonumber(actionId) or 0]
	if not def then return end

	hotbarId  = tonumber(hotbarId) or 0
	itemIndex = tonumber(itemIndex) or 0
	subIndex  = tonumber(subIndex) or 0

	local staticMacroId = (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or -1

	-- Action 5209 uses a native C++ Runner Macro ("AttackAll_Auto") so War Mode & multi-target Attack Request packets fire reliably
	if def.id == 5209 then
		if hotbarId == staticMacroId then
			SmartTarget.PopulateRunnerMacro(itemIndex, notoString, maxCount)
			if MacroEditWindow and MacroEditWindow.UpdateMacroActionList and DoesWindowNameExist and DoesWindowNameExist("ActionEditMacro") and WindowGetShowing("ActionEditMacro") then
				pcall(MacroEditWindow.UpdateMacroActionList, "ActionEditMacro", staticMacroId, itemIndex)
			end
			return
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

	if subIndex == 0 and Hotbar and Hotbar.DoesHotbarExist and Hotbar.DoesHotbarExist(hotbarId) and Hotbar.SetHotbarItem then
		pcall(Hotbar.SetHotbarItem, hotbarId, itemIndex)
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

	-- Standalone actions (5200, 5205, 5203) do NOT use filters: apply their command immediately and return
	if not def.hasFilter then
		SmartTarget.ApplySlotAction(hotbarId, itemIndex, subIndex, def.id, nil, nil)
		return
	end

	local initialNoto  = (info and info.noto) or def.defaultNoto
	local initialCount = (info and info.count) or def.defaultCount or 20

	-- Write default command right away so even if the user closes the window, the slot works immediately
	SmartTarget.ApplySlotAction(hotbarId, itemIndex, subIndex, def.id, initialNoto, initialCount)

	if Artemis.TargetFilter and Artemis.TargetFilter.Open then
		Artemis.TargetFilter.Open({
			title      = def.title,
			subtitle   = def.subtitle,
			notoString = initialNoto,
			showCount  = (def.showCount == true),
			count      = initialCount,
			onSave     = function(newNoto, newCount)
				SmartTarget.ApplySlotAction(hotbarId, itemIndex, subIndex, def.id, newNoto, newCount)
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
function SmartTarget.FastTick()
	local now = (Interface and Interface.TimeSinceLogin) or 0

	-- Run post-login migration twice (on first tick & +1.2s) so all restored Hotbars are converted automatically
	if SmartTarget.MigrationPassesDone < 2 and now >= (SmartTarget.NextMigrationAt or 0) then
		SmartTarget.MigrationPassesDone = SmartTarget.MigrationPassesDone + 1
		SmartTarget.NextMigrationAt     = now + 1.20
		pcall(SmartTarget.ScanAndMigrateAttackAllSlots)
	end

	-- Safety timeout for intermediate target HUD suppression
	if SmartTarget.SuppressIntermediateTargetId and now > (SmartTarget.SuppressIntermediateExpire or 0) then
		SmartTarget.SuppressIntermediateTargetId = nil
		SmartTarget.SuppressIntermediateExpire   = 0
	end

	-- Auto-accept criminal notification when attacking gray/criminal targets via AttackAll
	if SmartTarget.PendingCriminalAccept then
		SmartTarget.PendingCriminalAccept = false
		if AcceptCriminalNotification then
			pcall(AcceptCriminalNotification)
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
		for fId, expAt in pairs(SmartTarget.FlaggedMobiles) do
			local mData = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[fId]
			local isDead = (mData and mData.IsDead == true) or false
			local gone = (IsMobile and not IsMobile(fId)) or false
			if (now > 0 and now > expAt) or isDead or gone then
				SmartTarget.FlaggedMobiles[fId] = nil
				if MobileHealthBar and MobileHealthBar.RefreshNameColor then
					pcall(MobileHealthBar.RefreshNameColor, fId)
				end
			end
		end
	end

	-- Trim completed runner macro back to lightweight 2-step idle state (Step 1 + Step 2: TYPE_WAR_MODE)
	if SmartTarget.PostAttackCleanupMacroId and now >= (SmartTarget.PostAttackCleanupAt or 0) then
		local cleanupId = SmartTarget.PostAttackCleanupMacroId
		SmartTarget.PostAttackCleanupMacroId = nil
		SmartTarget.PostAttackCleanupAt      = 0
		local mIdx = SmartTarget.ResolveRunnerMacroIndex(cleanupId)
		if mIdx > 0 and SystemData and SystemData.MacroSystem and UserActionMacroGetNumActions then
			local macroBarId = SystemData.MacroSystem.STATIC_MACRO_ID
			local numSteps = tonumber(UserActionMacroGetNumActions(macroBarId, mIdx)) or 0
			if numSteps > 2 then
				local step1 = ReadSlotSpeechText(macroBarId, mIdx, 1)
				local _, pNoto, pCnt = SmartTarget.ParseCommandText(step1)
				SmartTarget.PopulateRunnerMacro(mIdx, pNoto, pCnt)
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

	local orderedIds = { 5202, 5201, 5204, 5200, 5205, 5203, 5209, 5211 }

	for i = 1, #orderedIds do
		local id = orderedIds[i]
		local def = SmartTarget.ACTION_DEFS[id]
		if def then
			local defaultCmd = SmartTarget.BuildCommandCallback(def, def.defaultNoto, def.defaultCount or 20)
			ActionsWindow.ActionData[id] = {
				type           = cmdType,
				inActionWindow = true,
				iconId         = def.iconId,
				nameTid        = nil,
				detailTid      = nil,
				nameString     = W(def.name),
				detailString   = W(def.subtitle),
				callback       = StringToWString(defaultCmd),
			}
		end
	end

	-- Remove any retired 52xx targeting action IDs from Group 6 and place the 8 actions in exact order
	if ActionsWindow.Groups and ActionsWindow.Groups[6] and type(ActionsWindow.Groups[6].index) == "table" then
		local idxList = ActionsWindow.Groups[6].index
		for i = #idxList, 1, -1 do
			local aId = tonumber(idxList[i]) or 0
			if aId >= 5200 and aId < 5300 then
				table.remove(idxList, i)
			end
		end
		for i = #orderedIds, 1, -1 do
			table.insert(idxList, 1, orderedIds[i])
		end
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
