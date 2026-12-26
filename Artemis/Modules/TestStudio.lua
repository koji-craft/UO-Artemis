----------------------------------------------------------------
-- Artemis In-Game Test Studio & Scenario Injector
-- File: Modules/TestStudio.lua
--
-- Provides 1-click in-game simulation & diagnostic tools so
-- multi-player / rare-item features can be tested solo in seconds:
--   1. Party (PT) 6-Member Full Simulator (1-col / 5x2-col,
--      Poison/Mortal/Dead/Out-of-Range, Shared Target Call,
--      TacticalFocusHUD, and PartyInviteToast).
--   2. TreasureHuntNavi All-Facet Map & Runebook Scan Injector.
--   3. TradeWindow Solo Mock Session (Items, Gold/Plat, Check).
--   4. Live WindowData Snapshot Dumper (to logs/artemis_test_dump.txt).
--
-- Open anytime via:
--   /script TestStudio.Toggle()   or   ActionsWindow ("🧪 テストスタジオ")
----------------------------------------------------------------

Artemis = Artemis or {}
TestStudio = {}
Artemis.TestStudio = TestStudio

local TS = TestStudio

TS.WIN_NAME        = "ArtemisTestStudioWindow"
TS.ACTION_ID       = 5765
TS.ICON_ID         = 890074
TS.DUMP_LOG_NAME   = "ArtemisTestDumpLog"
TS.DUMP_FILE_PATH  = "logs/artemis_test_dump.txt"

TS.PartyMockActive = false
TS.PartyMockStep   = 0
TS.TradeMockActive = false
TS.StatusMessage   = "待機中 — ボタンを押すとソロ状態で各機能を即座に実機テストできます"

local MOCK_PARTY_BASE_ID = 990100
local MOCK_ENEMY_ID_1    = 990201
local MOCK_ENEMY_ID_2    = 990202
local MOCK_MAP_BASE_ID   = 990300

local function W(str)
	if type(str) == "wstring" then return str end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(str or ""))
	end
	return StringToWString(tostring(str or ""))
end

local function S(wstr)
	if type(wstr) == "string" then return wstr end
	if not wstr then return "" end
	if Artemis and Artemis.S then
		local ok, res = pcall(Artemis.S, wstr)
		if ok and type(res) == "string" then return res end
	end
	if WStringToString then
		local ok, res = pcall(WStringToString, wstr)
		if ok and type(res) == "string" then return res end
	end
	return tostring(wstr)
end

local function GetPlayerId()
	return (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
end

local function NotifyChatLine(textStr)
	local wMsg = W(textStr)
	local sysFilter = (SystemData and SystemData.ChatLogFilters and SystemData.ChatLogFilters.SYSTEM) or 1
	if WindowUtils and WindowUtils.ChatPrint then
		pcall(WindowUtils.ChatPrint, wMsg, sysFilter)
	elseif TextLogAddEntry then
		pcall(TextLogAddEntry, "Chat", sysFilter, wMsg)
	end
end

local function SetStatus(msg, detailLines)
	TS.StatusMessage = tostring(msg or "")
	if DoesWindowNameExist(TS.WIN_NAME .. "StatusLbl") and Artemis.UI then
		Artemis.UI.SetText(TS.WIN_NAME .. "StatusLbl", "▶ " .. TS.StatusMessage)
	end
	NotifyChatLine("[TestStudio] " .. TS.StatusMessage)
	if type(detailLines) == "table" and DoesWindowNameExist(TS.WIN_NAME .. "ResultBoxLbl") and Artemis.UI then
		Artemis.UI.SetText(TS.WIN_NAME .. "ResultBoxLbl", table.concat(detailLines, "\n"))
	end
end

----------------------------------------------------------------
-- 1. Party (PT) 6-Member Simulator (Solo Test Mode)
----------------------------------------------------------------
local MOCK_PARTY_ROSTER = {
	{ offset = 1, name = "Sir Roland [Leader]", curHp = 118, maxHp = 125, curMp = 45,  maxMp = 50,  curSt = 140, maxSt = 150, noto = 2, visState = 0, dead = false, caller = true,  enemy = MOCK_ENEMY_ID_1 },
	{ offset = 2, name = "Lady Aria [Poison]",  curHp = 48,  maxHp = 110, curMp = 120, maxMp = 145, curSt = 80,  maxSt = 95,  noto = 2, visState = 1, dead = false, caller = false, enemy = MOCK_ENEMY_ID_2 },
	{ offset = 3, name = "Valkyrie [Mortal]",   curHp = 26,  maxHp = 130, curMp = 60,  maxMp = 80,  curSt = 110, maxSt = 135, noto = 2, visState = 2, dead = false, caller = false, enemy = MOCK_ENEMY_ID_1 },
	{ offset = 4, name = "ShadowBlade [Dead]",  curHp = 0,   maxHp = 115, curMp = 0,   maxMp = 90,  curSt = 0,   maxSt = 120, noto = 2, visState = 0, dead = true,  caller = false, enemy = 0 },
	{ offset = 5, name = "Kaito [Bushi]",       curHp = 122, maxHp = 122, curMp = 72,  maxMp = 75,  curSt = 148, maxSt = 150, noto = 2, visState = 0, dead = false, caller = false, enemy = MOCK_ENEMY_ID_1 },
	{ offset = 6, name = "ElvenBard [Support]", curHp = 88,  maxHp = 105, curMp = 135, maxMp = 140, curSt = 92,  maxSt = 100, noto = 2, visState = 0, dead = false, caller = false, enemy = 0 },
}

function TS.StartPartyMock(memberCount)
	if not WindowData then return end
	memberCount = math.max(2, math.min(10, tonumber(memberCount) or 6))

	WindowData.PartyMember    = WindowData.PartyMember    or {}
	WindowData.MobileStatus   = WindowData.MobileStatus   or {}
	WindowData.MobileName     = WindowData.MobileName     or {}
	WindowData.HealthBarColor = WindowData.HealthBarColor or {}

	-- Save original party count once before mocking
	if not TS.PartyMockActive then
		TS._SavedRealPartyCount  = tonumber(WindowData.PartyMember.NUM_PARTY_MEMBERS) or 0
		TS._SavedRealPartyLeader = tonumber(WindowData.PartyMember.partyLeaderId) or 0
	end
	TS.PartyMockActive = true

	-- Populate mock enemy targets
	WindowData.MobileName[MOCK_ENEMY_ID_1]   = { MobName = W("Ancient Wyrm [Boss]"), Notoriety = 6 }
	WindowData.MobileStatus[MOCK_ENEMY_ID_1] = { MobName = W("Ancient Wyrm [Boss]"), CurrentHealth = 640, MaxHealth = 1000, Notoriety = 6, IsDead = false }
	WindowData.MobileName[MOCK_ENEMY_ID_2]   = { MobName = W("Lich Lord"), Notoriety = 6 }
	WindowData.MobileStatus[MOCK_ENEMY_ID_2] = { MobName = W("Lich Lord"), CurrentHealth = 280, MaxHealth = 500, Notoriety = 6, IsDead = false }

	local playerId = GetPlayerId()
	local leaderId = MOCK_PARTY_BASE_ID + 1

	WindowData.PartyMember.NUM_PARTY_MEMBERS = memberCount
	WindowData.PartyMember.partyLeaderId     = leaderId
	WindowData.PartyMember.amLootable        = true

	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0

	for i = 1, 10 do
		if i <= memberCount then
			local tpl = MOCK_PARTY_ROSTER[((i - 1) % #MOCK_PARTY_ROSTER) + 1]
			local mid = (i == 1 and playerId > 0) and playerId or (MOCK_PARTY_BASE_ID + i)
			local mName = (i == 1 and playerId > 0) and "Self (自分)" or ((i > #MOCK_PARTY_ROSTER) and (tpl.name .. " #" .. tostring(i)) or tpl.name)

			WindowData.PartyMember[i] = { memberId = mid }
			if mid ~= playerId then
				WindowData.MobileName[mid] = {
					MobName   = W(mName),
					Notoriety = tpl.noto,
				}
				WindowData.MobileStatus[mid] = {
					MobName        = W(mName),
					CurrentHealth  = tpl.curHp,
					MaxHealth      = tpl.maxHp,
					CurrentMana    = tpl.curMp,
					MaxMana        = tpl.maxMp,
					CurrentStamina = tpl.curSt,
					MaxStamina     = tpl.maxSt,
					Notoriety      = tpl.noto,
					IsDead         = tpl.dead,
					Race           = 1,
				}
				WindowData.HealthBarColor[mid] = {
					VisualStateId = tpl.visState,
				}
			end

			if PartySync then
				if tpl.caller then
					PartySync.Config.CallerMarks[mid] = true
				end
				if tpl.enemy and tpl.enemy > 0 then
					local eName = (tpl.enemy == MOCK_ENEMY_ID_1) and "Ancient Wyrm [Boss]" or "Lich Lord"
					local ePct  = (tpl.enemy == MOCK_ENEMY_ID_1) and 64 or 56
					PartySync.MemberTargets[mid] = {
						enemyId   = tpl.enemy,
						name      = eName,
						hpPct     = ePct,
						wx        = 1450,
						wy        = 1620,
						updatedAt = now,
						isCall    = tpl.caller,
						reason    = tpl.caller and "Call" or "Target",
					}
				else
					PartySync.MemberTargets[mid] = nil
				end
			end
		else
			WindowData.PartyMember[i] = { memberId = 0 }
		end
	end

	if PartySync then
		PartySync.Config.DockVisible = true
		PartySync.Config.DockCollapsed = false
	end
	if PartyWindow and PartyWindow.SyncRosterAndLayout then
		PartyWindow.SyncRosterAndLayout()
	end
	if TacticalFocusHUD and TacticalFocusHUD.Refresh then
		TacticalFocusHUD.Refresh()
	end

	SetStatus(string.format("PTモック開始: %d人編成 (青/毒/モータル/死亡/敵ターゲット表示中)", memberCount))
end

function TS.SimulatePartyTargetCall()
	if not TS.PartyMockActive then
		TS.StartPartyMock(6)
	end
	if not PartySync then return end

	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local callerId = MOCK_PARTY_BASE_ID + 2
	PartySync.Config.CallerMarks[callerId] = true
	PartySync.SharedFocus = {
		enemyId    = MOCK_ENEMY_ID_1,
		name       = "Ancient Wyrm [Boss]",
		hpPct      = 42,
		wx         = 1460,
		wy         = 1630,
		callerId   = callerId,
		callerName = "Sir Roland",
		updatedAt  = now,
		reason     = "Honor",
	}
	if WindowData and WindowData.MobileStatus and WindowData.MobileStatus[MOCK_ENEMY_ID_1] then
		WindowData.MobileStatus[MOCK_ENEMY_ID_1].CurrentHealth = 420
	end
	for i = 1, 6 do
		local mid = (PartyWindow and PartyWindow.SlotMobileId and PartyWindow.SlotMobileId[i]) or 0
		if mid > 0 and PartySync.MemberTargets[mid] and PartySync.MemberTargets[mid].enemyId == MOCK_ENEMY_ID_1 then
			PartySync.MemberTargets[mid].hpPct = 42
		end
	end

	if PartyWindow and PartyWindow.ReflowDock then
		PartyWindow.ReflowDock()
	end
	if TacticalFocusHUD then
		PartySync.Config.ShowFocusHUD = true
		TacticalFocusHUD.Refresh()
	end
	if PartySync.UpdateFieldArrows then
		PartySync.UpdateFieldArrows()
	end
	SetStatus("PT共有目標コール受信をシミュレート: Ancient Wyrm [Boss] (HP 42%)")
end

function TS.CyclePartyStates()
	if not TS.PartyMockActive then
		TS.StartPartyMock(6)
	end
	TS.PartyMockStep = (TS.PartyMockStep + 1) % 3

	if PartySync and PartySync.Config then
		-- Toggle between 1-column and 2-column (5x2) on step 1
		PartySync.Config.DockColumns = (TS.PartyMockStep == 1) and 2 or 1
	end

	for i = 2, 6 do
		local mid = MOCK_PARTY_BASE_ID + i
		local st  = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mid]
		local hc  = WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor[mid]
		if st and hc then
			if TS.PartyMockStep == 0 then
				st.IsDead        = (i == 4)
				st.CurrentHealth = st.IsDead and 0 or math.floor(st.MaxHealth * 0.85)
				hc.VisualStateId = (i == 2) and 1 or ((i == 3) and 2 or 0)
			elseif TS.PartyMockStep == 1 then
				st.IsDead        = false
				st.CurrentHealth = math.floor(st.MaxHealth * ((i % 3 == 0) and 0.18 or 0.65))
				hc.VisualStateId = (i % 2 == 0) and 1 or 0
			else
				st.IsDead        = false
				st.CurrentHealth = st.MaxHealth
				hc.VisualStateId = 0
			end
		end
	end

	if PartyWindow and PartyWindow.ReflowDock then
		PartyWindow.ReflowDock()
	end
	SetStatus(string.format("PT状態切替 (パターン #%d / %d列レイアウト)", TS.PartyMockStep + 1, (PartySync and PartySync.Config and PartySync.Config.DockColumns) or 1))
end

function TS.SimulatePartyInviteToast()
	if not WindowData or not PartyInviteToast then return end
	WindowData.PartyInviteName = W("Lord British [TestInvite]")
	if PartySync and PartySync.Config then
		PartySync.Config.InviteMode = 1
	end
	PartyInviteToast.OnShowPartyInvite()
	SetStatus("PT招待トーストを表示しました (Lord British からの15秒カウントダウン招待)")
end

function TS.StopPartyMock()
	if not WindowData then return end
	TS.PartyMockActive = false

	if WindowData.PartyMember then
		WindowData.PartyMember.NUM_PARTY_MEMBERS = TS._SavedRealPartyCount or 0
		WindowData.PartyMember.partyLeaderId     = TS._SavedRealPartyLeader or 0
		for i = 1, 10 do
			WindowData.PartyMember[i] = { memberId = 0 }
		end
	end
	for i = 1, 10 do
		local mid = MOCK_PARTY_BASE_ID + i
		if WindowData.MobileName then WindowData.MobileName[mid] = nil end
		if WindowData.MobileStatus then WindowData.MobileStatus[mid] = nil end
		if WindowData.HealthBarColor then WindowData.HealthBarColor[mid] = nil end
		if PartySync then
			PartySync.MemberTargets[mid] = nil
			PartySync.Config.CallerMarks[mid] = nil
		end
	end
	if PartySync then
		PartySync.SharedFocus = nil
	end
	if PartyWindow and PartyWindow.SyncRosterAndLayout then
		PartyWindow.SyncRosterAndLayout()
	end
	if TacticalFocusHUD and TacticalFocusHUD.Refresh then
		TacticalFocusHUD.Refresh()
	end
	SetStatus("PTモックを解除し、実際のパーティ状態へ戻しました")
end

----------------------------------------------------------------
-- 2. TreasureHuntNavi All-Facet Map & Runebook Scan Simulator
----------------------------------------------------------------
function TS.InjectTreasureHuntMocks()
	if not TreasureHuntNavi then
		SetStatus("TreasureHuntNavi モジュールが未ロードです")
		return
	end
	local THN = TreasureHuntNavi
	WindowData.ObjectInfo     = WindowData.ObjectInfo     or {}
	WindowData.ItemProperties = WindowData.ItemProperties or {}

	local samples = {
		{ id = MOCK_MAP_BASE_ID + 1, objType = 5356, name = "宝の地図 (Lv4 秘蔵品)", line2 = "解読完了: Player", line3 = "フェルッカ用", line4 = "位置: (1492, 1628)", facet = 0, lv = 4 },
		{ id = MOCK_MAP_BASE_ID + 2, objType = 5356, name = "宝の地図 (Lv3 埋蔵品)", line2 = "解読完了: Player", line3 = "トランメル用", line4 = "位置: (2120, 840)",  facet = 1, lv = 3 },
		{ id = MOCK_MAP_BASE_ID + 3, objType = 5356, name = "宝の地図 (Lv5 隠し財宝)", line2 = "解読完了: Player", line3 = "イルシェナー用", line4 = "位置: (1240, 620)", facet = 2, lv = 5 },
		{ id = MOCK_MAP_BASE_ID + 4, objType = 5356, name = "宝の地図 (Lv4 秘蔵品)", line2 = "解読完了: Player", line3 = "マラス用",     line4 = "位置: (1850, 1120)", facet = 3, lv = 4 },
		{ id = MOCK_MAP_BASE_ID + 5, objType = 5356, name = "宝の地図 (Lv3 埋蔵品)", line2 = "解読完了: Player", line3 = "徳之諸島用",   line4 = "位置: (740, 1180)",  facet = 4, lv = 3 },
		{ id = MOCK_MAP_BASE_ID + 6, objType = 5356, name = "宝の地図 (Lv5 隠し財宝)", line2 = "解読完了: Player", line3 = "テルマー用",   line4 = "位置: (820, 3420)",  facet = 5, lv = 5 },
		{ id = MOCK_MAP_BASE_ID + 7, objType = 5356, name = "ぼろぼろの宝の地図 (イオドーン)", line2 = "解読完了: Player", line3 = "イオドーンの谷", line4 = "位置: (712, 1860)", facet = 5, lv = 5 },
	}

	for _, s in ipairs(samples) do
		WindowData.ObjectInfo[s.id] = {
			objectType = s.objType,
			name       = W(s.name),
		}
		WindowData.ItemProperties[s.id] = {
			PropertiesTids = { 1041506 },
			PropertiesList = {
				W(s.name),
				W(s.line2),
				W(s.line3),
				W(s.line4),
			},
		}
		THN.InspectAndUpsertMapItem(s.id, s.objType, true)
	end

	if not DoesWindowNameExist(THN.WIN_NAME) or not WindowGetShowing(THN.WIN_NAME) then
		THN.ToggleWindow()
	else
		THN.RefreshUI()
	end
	SetStatus("トレハン全6ファセット＋イオドーンの模擬地図7枚を注入・表示しました")
end

function TS.SimulateRunebookScan()
	if not TreasureHuntNavi then return end
	local THN = TreasureHuntNavi
	THN.RuneScanMode = true

	local mockSlots = {
		{ index = 1, nameW = W("自宅 Home"),          isEmpty = false, hue = 10,   coordsW = W("12o 30'N 15o 20'E") },
		{ index = 2, nameW = W("ブリテイン銀行"),     isEmpty = false, hue = 10,   coordsW = W("1o 20'N 10o 15'E") },
		{ index = 3, nameW = W("デシート入口 Fel"),   isEmpty = false, hue = 81,   coordsW = W("78o 15'N 132o 40'E") },
		{ index = 4, nameW = W("ルナ北門 Malas"),     isEmpty = false, hue = 1102, coordsW = W("42o 10'N 25o 30'W") },
		{ index = 5, nameW = W("禅都銀行 Tokuno"),    isEmpty = false, hue = 1154, coordsW = W("15o 40'S 18o 10'W") },
		{ index = 6, nameW = W("ロイヤルシティ Ter"), isEmpty = false, hue = 1645, coordsW = W("35o 10'S 44o 20'W") },
	}
	for i = 7, 16 do
		mockSlots[i] = { index = i, nameW = L"Empty", isEmpty = true, hue = 10, coordsW = L"" }
	end

	local fakeState = {
		isAtlas       = false,
		rawWindowName = "MockRunebook_TestStudio",
		bookObjectId  = 990401,
		bookTitleW    = W("テスト拠点ルーン帳"),
		slots         = mockSlots,
	}

	THN.OnRunebookStateUpdated(fakeState, false, false)
	if THN.OpenSettingsWindow then
		THN.OpenSettingsWindow()
	end
	SetStatus("模擬ルーンブック読取を実行しました (6箇所のルーン座標と読取ログを確認可能)")
end

----------------------------------------------------------------
-- 3. TradeWindow Solo Mock Session
----------------------------------------------------------------
function TS.OpenMockTradeWindow()
	if not TradeWindow or not WindowData then
		SetStatus("TradeWindow モジュールが未ロードです")
		return
	end

	local myContId   = 990501
	local peerContId = 990502

	WindowData.TradeInfo = {
		containerId         = myContId,
		containerId2        = peerContId,
		playerName          = W("Mimi"),
		tradeName           = W("Lady Silver"),
		containerIdAccept   = false,
		containerId2Accept  = true,
		myTradeGold         = 250000,
		myTradePlat         = 1,
		theirTradeGold      = 1500000,
		theirTradePlat      = 3,
		myGoldBalance       = 594598135,
		myPlatBalance       = 12,
	}

	WindowData.ContainerWindow = WindowData.ContainerWindow or {}
	WindowData.ContainerWindow[myContId] = {
		numItems        = 0,
		maxSlots        = 125,
		containerName   = W("Offer"),
		ContainedItems  = {},
	}
	WindowData.ContainerWindow[peerContId] = {
		numItems        = 0,
		maxSlots        = 125,
		containerName   = W("Partner Offer"),
		ContainedItems  = {},
	}

	TS.TradeMockActive = true
	if DoesWindowNameExist("TradeWindow") then
		pcall(DestroyWindow, "TradeWindow")
	end
	pcall(CreateWindow, "TradeWindow", true)
	if DoesWindowNameExist("TradeWindow") then
		WindowSetShowing("TradeWindow", true)
	end
	SetStatus("模擬トレードウィンドウを開きました (相手承認済・1.5M Gold + 3 Plat 提示状態)")
end

----------------------------------------------------------------
-- 4. Live WindowData Snapshot Dumper (to logs/artemis_test_dump.txt)
----------------------------------------------------------------
function TS.DumpCurrentTargetData()
	local targetId = (TargetWindow and tonumber(TargetWindow.TargetId))
		or (WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId))
		or (WindowData and WindowData.ItemProperties and tonumber(WindowData.ItemProperties.CurrentHover))
		or GetPlayerId()

	if not targetId or targetId <= 0 then
		SetStatus("ダンプ対象が選択されていません（ターゲットまたはマウスオーバーしてから押してください）")
		return
	end

	local lines = {}
	lines[#lines + 1] = string.format("=== Artemis WindowData Snapshot Dump (ID: %d) ===", targetId)

	local mName = WindowData and WindowData.MobileName and WindowData.MobileName[targetId]
	if mName then
		lines[#lines + 1] = string.format("[MobileName] MobName='%s', Notoriety=%s", S(mName.MobName), tostring(mName.Notoriety))
	end

	local mStat = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[targetId]
	if mStat then
		lines[#lines + 1] = string.format(
			"[MobileStatus] MobName='%s', HP=%s/%s, MP=%s/%s, ST=%s/%s, Noto=%s, Race=%s, IsDead=%s",
			S(mStat.MobName),
			tostring(mStat.CurrentHealth), tostring(mStat.MaxHealth),
			tostring(mStat.CurrentMana),   tostring(mStat.MaxMana),
			tostring(mStat.CurrentStamina), tostring(mStat.MaxStamina),
			tostring(mStat.Notoriety),     tostring(mStat.Race),
			tostring(mStat.IsDead)
		)
	end

	local objInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[targetId]
	if objInfo then
		lines[#lines + 1] = string.format(
			"[ObjectInfo] name='%s', objectType=%s, hueId=%s, quantity=%s",
			S(objInfo.name), tostring(objInfo.objectType), tostring(objInfo.hueId), tostring(objInfo.quantity)
		)
	end

	if ItemProperties and ItemProperties.GetObjectPropertiesArray then
		local ok, pData = pcall(ItemProperties.GetObjectPropertiesArray, targetId, "TestStudio.Dump")
		if ok and pData then
			if type(pData.PropertiesTids) == "table" then
				local tids = {}
				for i = 1, #pData.PropertiesTids do
					tids[#tids + 1] = tostring(pData.PropertiesTids[i])
				end
				lines[#lines + 1] = "[PropertiesTids] " .. table.concat(tids, ", ")
			end
			if type(pData.PropertiesList) == "table" then
				for i = 1, #pData.PropertiesList do
					lines[#lines + 1] = string.format("  Prop[%d]: %s", i, S(pData.PropertiesList[i]))
				end
			end
		end
	end

	if TextLogCreate and TextLogAddEntry then
		pcall(TextLogDestroy, TS.DUMP_LOG_NAME)
		pcall(TextLogCreate, TS.DUMP_LOG_NAME, 200)
		pcall(TextLogSetIncrementalSaving, TS.DUMP_LOG_NAME, true, TS.DUMP_FILE_PATH)
		pcall(TextLogSetEnabled, TS.DUMP_LOG_NAME, true)
		for _, ln in ipairs(lines) do
			pcall(TextLogAddEntry, TS.DUMP_LOG_NAME, 1, W(ln))
		end
		-- BUG-578 (ML-17): Close incremental saving and destroy temporary dump TextLog after flush
		pcall(TextLogSetIncrementalSaving, TS.DUMP_LOG_NAME, false, TS.DUMP_FILE_PATH)
		pcall(TextLogDestroy, TS.DUMP_LOG_NAME)
	end

	for _, ln in ipairs(lines) do
		Artemis.Log(ln)
	end
	SetStatus(string.format("ID:%d の WindowData を %s にダンプ出力しました (%d行)", targetId, TS.DUMP_FILE_PATH, #lines))
end

----------------------------------------------------------------
-- 4b. Vendor Search Studio & Results Mock Simulator
----------------------------------------------------------------
function TS.SimulateVendorSearchMocks()
	if not (Artemis and Artemis.VendorSearch) then
		SetStatus("VendorSearchManager が読み込まれていません")
		return
	end
	local VS = Artemis.VendorSearch
	VS.State.resultsPage = 1
	VS.State.resultsItems = {
		{
			rowIdx       = 1,
			itemName     = "商品引換証 [ブラックパール]",
			vendorName   = "出品者: Atlantic Bulk Reagents",
			quantity     = 60000,
			warnings     = {},
			specs        = {
				{ text = "ブラックパール: 60,000", highlight = true },
				{ text = "★ブレス", highlight = false },
			},
			isAuction    = false,
			priceNum     = 720000,
			priceDisplay = "720,000 gp",
			unitPrice    = 12.0,
			isBestUnit   = true,
			facetInfo    = { name = "トランメル", short = "トラメル", color = { r = 34, g = 211, b = 238 }, isFel = false },
			rawTooltip   = "商品引換証\nブラックパール: 60000\nブレス属性\n価格: 720,000",
			page         = 1,
		},
		{
			rowIdx       = 2,
			itemName     = "Bracelet Of The Magus",
			vendorName   = "出品者: Luna East Market",
			quantity     = 1,
			warnings     = {},
			specs        = {
				{ text = "魔法 +15", highlight = true },
				{ text = "知性評価 +15", highlight = true },
				{ text = "FC 1", highlight = true },
				{ text = "FCR 3", highlight = true },
				{ text = "LMC 8%", highlight = true },
				{ text = "呪文ダメ 18%", highlight = true },
			},
			isAuction    = false,
			priceNum     = 45000000,
			priceDisplay = "45,000,000 gp",
			unitPrice    = 45000000,
			isBestUnit   = false,
			facetInfo    = { name = "マラス", short = "マラス", color = { r = 129, g = 140, b = 248 }, isFel = false },
			rawTooltip   = "Bracelet Of The Magus\n魔法 +15\n知性評価 +15\nファストキャスト 1\nキャストリカバリ 3\nマナコスト -8%\n魔法ダメージ +18%",
			page         = 1,
		},
		{
			rowIdx       = 3,
			itemName     = "Eye Of The Reaping Gale",
			vendorName   = "出品者: Auction Safe #14",
			quantity     = 1,
			warnings     = {},
			specs        = {
				{ text = "★ブレス", highlight = false },
				{ text = "呪文ダメ 20%", highlight = true },
				{ text = "マナ回復 4", highlight = true },
			},
			isAuction    = true,
			priceNum     = 300000000,
			priceDisplay = "300,000,000 gp",
			unitPrice    = 300000000,
			isBestUnit   = false,
			facetInfo    = { name = "トランメル", short = "トラメル", color = { r = 34, g = 211, b = 238 }, isFel = false },
			rawTooltip   = "Eye Of The Reaping Gale\nブレス属性\n魔法ダメージ +20%\nマナ回復 4\nオークション対象",
			page         = 1,
		},
		{
			rowIdx       = 4,
			itemName     = "Ring Of The Vile",
			vendorName   = "出品者: Trap Vendor",
			quantity     = 1,
			warnings     = {
				{ text = "⚠ カース", isDanger = true },
				{ text = "⚠ 短命(アンティ)", isDanger = true },
			},
			specs        = {
				{ text = "命中 +15%", highlight = true },
				{ text = "回避 +15%", highlight = true },
				{ text = "武ダメ +25%", highlight = true },
				{ text = "速度 10%", highlight = true },
			},
			isAuction    = false,
			priceNum     = 2500000,
			priceDisplay = "2,500,000 gp",
			unitPrice    = 2500000,
			isBestUnit   = false,
			facetInfo    = { name = "フェルッカ", short = "フェルッカ", color = { r = 239, g = 68, b = 68 }, isFel = true },
			rawTooltip   = "Ring Of The Vile\nカース\nアンティーク\n命中増加 +15%\n回避増加 +15%\n武器ダメージ +25%\n速度増加 10%",
			page         = 1,
		},
	}
	VS.RebuildSearchWindow()
	VS.RebuildResultsWindow(true)
	SetStatus("スマート・ベンダー検索スタジオ＆結果ビューア（模擬データ4件）を展開しました")
end

----------------------------------------------------------------
-- 4c. Action 5208 (Clear Current Target) End-to-End Self-Test
----------------------------------------------------------------
function TS.InjectMockTarget()
	if not WindowData or not TargetWindow then return false end
	WindowData.MobileName     = WindowData.MobileName     or {}
	WindowData.MobileStatus   = WindowData.MobileStatus   or {}
	WindowData.HealthBarColor = WindowData.HealthBarColor or {}
	WindowData.CurrentTarget  = WindowData.CurrentTarget  or {}

	WindowData.MobileName[MOCK_ENEMY_ID_1]   = { MobName = W("Ancient Wyrm [MockTarget]"), Notoriety = 6 }
	WindowData.MobileStatus[MOCK_ENEMY_ID_1] = { MobName = W("Ancient Wyrm [MockTarget]"), CurrentHealth = 780, MaxHealth = 1000, Notoriety = 6, IsDead = false }
	WindowData.HealthBarColor[MOCK_ENEMY_ID_1] = { VisualStateId = 0 }

	WindowData.CurrentTarget.TargetId     = MOCK_ENEMY_ID_1
	WindowData.CurrentTarget.TargetType   = TargetWindow.MOBILE_TYPE or 2
	WindowData.CurrentTarget.HasTarget    = true
	WindowData.CurrentTarget.HasPaperdoll = false

	if TargetWindow.UpdateTarget then
		pcall(TargetWindow.UpdateTarget)
	end
	SetStatus("模擬ターゲット『Ancient Wyrm [MockTarget]』を対象HUDにセットしました")
	return true
end

function TS.RunClearTargetSelfTest()
	local checks = {}
	local allPass = true
	local function check(label, cond)
		checks[#checks + 1] = (cond and "[PASS] " or "[FAIL] ") .. label
		if not cond then allPass = false end
	end

	-- 1. Verify ActionData[5208] registration & ResolveActionData
	if ActionsWindow and ActionsWindow.EnsureActionDataInitialized then
		ActionsWindow.EnsureActionDataInitialized()
	end
	local ad5208 = ActionsWindow and ActionsWindow.ActionData and ActionsWindow.ActionData[5208]
	check("ActionData[5208] registered (icon=890001)", ad5208 ~= nil and tonumber(ad5208.iconId) == 890001 and ad5208.inActionWindow == true)

	if ActionsWindow and ActionsWindow.ResolveActionData and ad5208 then
		local resolved, rId = ActionsWindow.ResolveActionData(ad5208.type, 5208, "script Actions.ClearTarget()")
		check("ResolveActionData(5208) exact match", resolved == ad5208 and rId == 5208)
		local resolvedByCb, rIdByCb = ActionsWindow.ResolveActionData(ad5208.type, 0, "script Actions.ClearTarget()")
		check("ResolveActionData(callback) O(1) match", resolvedByCb == ad5208 and rIdByCb == 5208)
	end

	if Artemis and Artemis.SmartTarget and Artemis.SmartTarget.ParseCommandText then
		local pId = Artemis.SmartTarget.ParseCommandText("script Actions.ClearTarget()")
		check("SmartTarget.ParseCommandText -> 5208", pId == 5208)
		check("IsFilterableActionId(5208) == false", Artemis.SmartTarget.IsFilterableActionId(5208) == false)
	end

	-- 2. Inject mock target, verify TargetWindow opens, then run Actions.ClearTarget()
	TS.InjectMockTarget()
	local tWin = (TargetWindow and TargetWindow.WindowName) or "TargetWindow"
	local shownBefore = DoesWindowNameExist(tWin) and WindowGetShowing(tWin)
	check("Mock target active before ClearTarget", TargetWindow ~= nil and TargetWindow.TargetId == MOCK_ENEMY_ID_1 and shownBefore == true)

	local clearOk = (Actions and Actions.ClearTarget and Actions.ClearTarget()) or false
	local shownAfter = DoesWindowNameExist(tWin) and WindowGetShowing(tWin)
	local ctCleared = WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.HasTarget == false and tonumber(WindowData.CurrentTarget.TargetId) == 0
	local twCleared = TargetWindow and tonumber(TargetWindow.TargetId) == 0 and TargetWindow.HasTarget == false and shownAfter == false
	local histKept  = TargetWindow and TargetWindow.PreviousTargets and TargetWindow.PreviousTargets[#TargetWindow.PreviousTargets] == MOCK_ENEMY_ID_1

	check("Actions.ClearTarget() returned true", clearOk == true)
	check("WindowData.CurrentTarget cleared", ctCleared == true)
	check("TargetWindow hidden & state zeroed", twCleared == true)
	check("PreviousTargets preserved cleared ID", histKept == true)

	-- Clean up mock mobile tables
	if WindowData and WindowData.MobileName then WindowData.MobileName[MOCK_ENEMY_ID_1] = nil end
	if WindowData and WindowData.MobileStatus then WindowData.MobileStatus[MOCK_ENEMY_ID_1] = nil end
	if WindowData and WindowData.HealthBarColor then WindowData.HealthBarColor[MOCK_ENEMY_ID_1] = nil end

	for i = 1, #checks do
		Artemis.Log("[5208 SelfTest] " .. checks[i])
		NotifyChatLine("  " .. checks[i])
	end

	local summary = (allPass and "✅ 全項目 PASS (" or "❌ FAILあり (") .. tostring(#checks) .. "項目): Action 5208 現在のターゲット解除 検証完了"
	SetStatus(summary, checks)
	return allPass, checks
end

----------------------------------------------------------------
-- 4d. R-01-18 TargetFilter & AttackAll 7-Target (with 0x0057acae placeholders) Automated Self-Test
----------------------------------------------------------------
function TS.RunTargetAndAttackAllSelfTest()
	local TF = Artemis and Artemis.TargetFilter
	local ST = Artemis and Artemis.SmartTarget
	if not TF or not ST or not WindowData then
		SetStatus("TargetFilter / SmartTarget モジュールが未ロードです")
		return false, {}
	end

	local checks  = {}
	local allPass = true
	local function check(label, cond)
		checks[#checks + 1] = (cond and "[PASS] " or "[FAIL] ") .. label
		if not cond then allPass = false end
	end

	WindowData.MobileName   = WindowData.MobileName   or {}
	WindowData.MobileStatus = WindowData.MobileStatus or {}

	local baseId = 992000
	local mockDefs = {
		-- 1..3: Normal populated red/grey monsters & wild animals
		{ id = baseId + 1, name = "a greater dragon", noto = 6, dist = 3, placeholder = false, expectPass = true  },
		{ id = baseId + 2, name = "an ogre lord",     noto = 6, dist = 5, placeholder = false, expectPass = true  },
		{ id = baseId + 3, name = "a grizzly bear",   noto = 3, dist = 6, placeholder = false, expectPass = true  },
		-- 4..5: C++ 0x0057acae empty MobileStatus placeholder state (MobName=L"", Notoriety=0, MaxHealth=0 in MobileStatus, real name/noto in MobileName)
		{ id = baseId + 4, name = "ヒグマ",           noto = 3, dist = 4, placeholder = true,  expectPass = true  },
		{ id = baseId + 5, name = "リッチロード",     noto = 6, dist = 7, placeholder = true,  expectPass = true  },
		-- 6..7: Should be excluded (Yellow Invulnerable Vendor & Innocent Blue Town Healer)
		{ id = baseId + 6, name = "Barnaby the banker",        noto = 7, dist = 2, placeholder = false, expectPass = false },
		{ id = baseId + 7, name = "Alden the wandering healer", noto = 1, dist = 4, placeholder = true,  expectPass = false },
	}

	local mockLookup = {}
	local mockIdList = {}
	for i = 1, #mockDefs do
		local m = mockDefs[i]
		mockLookup[m.id] = m
		mockIdList[#mockIdList + 1] = m.id
		WindowData.MobileName[m.id] = {
			MobName   = W(m.name),
			Notoriety = m.noto,
		}
		if m.placeholder then
			-- Simulate C++ 0x0057acae empty placeholder table
			WindowData.MobileStatus[m.id] = {
				MobName       = L"",
				Notoriety     = 0,
				CurrentHealth = 0,
				MaxHealth     = 0,
				Race          = 1,
				IsDead        = false,
			}
		else
			WindowData.MobileStatus[m.id] = {
				MobName       = W(m.name),
				Notoriety     = m.noto,
				CurrentHealth = 100,
				MaxHealth     = 100,
				Race          = 1,
				IsDead        = false,
			}
		end
	end

	local origIsMobile  = _G.IsMobile
	local origGetDist   = _G.GetDistanceFromPlayer
	local origGetAllMob = TF.GetAllOnScreenMobiles

	_G.IsMobile = function(id)
		if mockLookup[id] then return true end
		return origIsMobile and origIsMobile(id) or false
	end
	_G.GetDistanceFromPlayer = function(id)
		if mockLookup[id] then return mockLookup[id].dist end
		return origGetDist and origGetDist(id) or 5
	end
	TF.GetAllOnScreenMobiles = function()
		return mockIdList
	end

	local testNoto = TF.DEFAULT_ATTACK_NOTO or "0001111000110000000011100"

	-- 1. Evaluate & ExplainEvaluation across all 7 mobiles (including 0x0057acae placeholders)
	for i = 1, #mockDefs do
		local m = mockDefs[i]
		local evalRes = TF.Evaluate(m.id, testNoto, 22, false, false)
		local expRes, expReason = TF.ExplainEvaluation(m.id, testNoto, 22, false, false)
		check(string.format("Evaluate #%d (%s) == %s [%s]", i, m.name, tostring(m.expectPass), tostring(expReason)),
			evalRes == m.expectPass and expRes == m.expectPass)
	end

	-- 2. Verify CollectSortedAttackTargets & BeginAttackTargetSweep + SelectTargetStep on all 5 passing targets
	local validTargets = ST.CollectSortedAttackTargets(testNoto, 20)
	check("CollectSortedAttackTargets found 5/7 valid targets", #validTargets == 5)

	if #validTargets == 5 then
		local orderedIds, nearestId = ST.BeginAttackTargetSweep(validTargets)
		check("Nearest target is id=" .. tostring(baseId + 1) .. " (dist=3)", nearestId == (baseId + 1))
		check("Ordered sweep has 5 targets ending with nearestId", #orderedIds == 5 and orderedIds[5] == nearestId)

		for idx = 1, #orderedIds do
			local tid = orderedIds[idx]
			ST.SelectTargetStep(tid, nearestId)
			local curTargetId = WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId) or 0
			local flagged     = ST.FlaggedMobiles and ST.FlaggedMobiles[tid] ~= nil
			check(string.format("SelectTargetStep[%d] id=%d set CurrentTarget & Flagged", idx, tid),
				curTargetId == tid and flagged == true)
		end
		ST.OnAttackAllMacroFinish(nearestId, 0)
		check("EngineAttackGuards restored on finish", ST._savedEngineAttackGuards == nil)
	end

	-- 3. Verify SmartTarget.Diagnose outputs all 7 entries and counts 5 passing
	local diagList, diagPass = ST.Diagnose(testNoto)
	check("SmartTarget.Diagnose returned 7 entries / 5 pass", type(diagList) == "table" and #diagList == 7 and diagPass == 5)

	-- Restore hooks & clean up mock mobile tables
	_G.IsMobile              = origIsMobile
	_G.GetDistanceFromPlayer = origGetDist
	TF.GetAllOnScreenMobiles = origGetAllMob
	for i = 1, #mockDefs do
		local mid = mockDefs[i].id
		WindowData.MobileName[mid]   = nil
		WindowData.MobileStatus[mid] = nil
		if Artemis.DataStore and Artemis.DataStore.KnownMobileMeta then
			Artemis.DataStore.KnownMobileMeta[mid] = nil
		end
		if TF.MobileClassCache then
			TF.MobileClassCache[mid] = nil
		end
	end
	ST.ClearAllFlaggedMobiles()

	for i = 1, #checks do
		Artemis.Log("[R-01-18 SelfTest] " .. checks[i])
		NotifyChatLine("  " .. checks[i])
	end

	local summary = (allPass and "✅ 全項目 PASS (" or "❌ FAILあり (") .. tostring(#checks) .. "項目): ターゲット＆AttackAll 7体同時検証完了"
	SetStatus(summary, checks)
	return allPass, checks
end

function TS.RunShopkeeperSelfTest()
	if not Shopkeeper or not Shopkeeper.Initialize then
		SetStatus("Shopkeeper モジュールが見つかりません")
		return false
	end

	local checks = {}
	local allPass = true
	local function check(label, cond)
		if cond then
			checks[#checks + 1] = "✅ " .. label
		else
			checks[#checks + 1] = "❌ " .. label
			allPass = false
		end
	end

	-- 1. Verify Shopkeeper.stripFirstNumber
	local stripped1 = WStringToString(Shopkeeper.stripFirstNumber(W("999 Nightshade")))
	local stripped2 = WStringToString(Shopkeeper.stripFirstNumber(W("20\tGreater Heal Potion")))
	local stripped3 = WStringToString(Shopkeeper.stripFirstNumber(W("Katana")))
	check("stripFirstNumber ('999 Nightshade' -> 'Nightshade')", stripped1 == "Nightshade" and stripped2 == "Greater Heal Potion" and stripped3 == "Katana")

	-- Save original state & hooks
	WindowData = WindowData or {}
	WindowData.ShopData = WindowData.ShopData or {}
	WindowData.ObjectInfo = WindowData.ObjectInfo or {}
	WindowData.ContainerWindow = WindowData.ContainerWindow or {}
	WindowData.ItemProperties = WindowData.ItemProperties or {}
	SystemData = SystemData or {}
	SystemData.Events = SystemData.Events or { SHOP_OFFER_ACCEPT = 9901, SHOP_CANCEL_OFFER = 9902 }

	local origShopData = WindowData.ShopData
	local origBroadcast = _G.BroadcastEvent
	local firedEvents = {}
	_G.BroadcastEvent = function(ev)
		firedEvents[#firedEvents + 1] = ev
	end

	local merchId = 889900
	local sellContId = 889901
	local item1Id = 889911
	local item2Id = 889912
	local testWin = "Shopkeeper_SelfTest"

	-- 2. Test BUY Mode (C++ contract: ObjectInfo[merchId].sellContainerId -> ContainerWindow[sellContId] -> ObjectInfo/ItemProperties)
	WindowData.ShopData = {
		IsSelling = false,
		OfferIds = {},
		OfferQuantities = {},
	}
	WindowData.ObjectInfo[merchId] = {
		sellContainerId = sellContId,
	}
	WindowData.ContainerWindow[sellContId] = {
		numItems = 2,
		ContainedItems = {
			[1] = { objectId = item1Id },
			[2] = { objectId = item2Id },
		},
	}
	WindowData.ObjectInfo[item1Id] = {
		objectType = 3976,
		hueId = 0,
		shopValue = 3,
		shopQuantity = 500,
	}
	WindowData.ItemProperties[item1Id] = {
		PropertiesList = { [1] = W("500 Nightshade") },
	}
	WindowData.ObjectInfo[item2Id] = {
		objectType = 3852,
		hueId = 0,
		shopValue = 15,
		shopQuantity = 40,
	}
	WindowData.ItemProperties[item2Id] = {
		PropertiesList = { [1] = W("40 Greater Heal Potion") },
	}

	if DoesWindowNameExist(testWin) then
		DestroyWindow(testWin)
	end
	CreateWindowFromTemplate(testWin, "Shopkeeper", "Root")
	SystemData.DynamicWindowId = merchId
	SystemData.ActiveWindow = { name = testWin }
	Shopkeeper.Initialize()

	local stBuy = Shopkeeper.OpenWindows[testWin]
	check("Buy Mode loaded 2 items from sellContainerId", stBuy ~= nil and #stBuy.items == 2)
	if stBuy and #stBuy.items == 2 then
		check("Buy Item #1 name='Nightshade', price=3, stock=500",
			stBuy.items[1].name == "Nightshade" and stBuy.items[1].price == 3 and stBuy.items[1].totalQuantity == 500)
		check("Buy Item #2 name='Greater Heal Potion', price=15, stock=40",
			stBuy.items[2].name == "Greater Heal Potion" and stBuy.items[2].price == 15 and stBuy.items[2].totalQuantity == 40)

		-- Test real button click callbacks via SystemData.ActiveWindow.name (Row1BtnP1, Row1BtnP10, Row1BtnM1, Row2BtnMax, Row2BtnZero)
		SystemData.ActiveWindow = { name = testWin .. "Row1BtnP10" }
		Shopkeeper.OnRowPlus10()
		Shopkeeper.OnRowPlus10()
		SystemData.ActiveWindow = { name = testWin .. "Row1BtnP1" }
		Shopkeeper.OnRowPlus1()
		SystemData.ActiveWindow = { name = testWin .. "Row1BtnM1" }
		Shopkeeper.OnRowMinus1()
		check("Row1 Button Clicks (+10, +10, +1, -1 -> 20)", stBuy.cart[1] == 20)

		SystemData.ActiveWindow = { name = testWin .. "Row2BtnMax" }
		Shopkeeper.OnRowMax()
		check("Row2 [全] Button Click (-> 40)", stBuy.cart[2] == 40)
		SystemData.ActiveWindow = { name = testWin .. "Row2BtnZero" }
		Shopkeeper.OnRowZero()
		check("Row2 [0] Button Click (-> 0)", stBuy.cart[2] == 0)
		for _ = 1, 5 do
			SystemData.ActiveWindow = { name = testWin .. "Row2BtnP1" }
			Shopkeeper.OnRowPlus1()
		end
		check("Row2 [+1] x5 Button Click (-> 5)", stBuy.cart[2] == 5)

		SystemData.ActiveWindow = { name = testWin .. "AcceptBtn" }
		Shopkeeper.OnAcceptOffer()

		check("Buy Accept populated OfferIds[1..2] & OfferQuantities[1..2]",
			WindowData.ShopData.OfferIds[1] == item1Id and WindowData.ShopData.OfferQuantities[1] == 20
			and WindowData.ShopData.OfferIds[2] == item2Id and WindowData.ShopData.OfferQuantities[2] == 5)
		check("Buy Accept fired SHOP_OFFER_ACCEPT", firedEvents[#firedEvents] == SystemData.Events.SHOP_OFFER_ACCEPT)
	end

	-- 3. Test SELL Mode (C++ contract: WindowData.ShopData.Sell parallel arrays + cancel event on close)
	firedEvents = {}
	WindowData.ShopData = {
		IsSelling = true,
		Sell = {
			Ids        = { 889921, 889922 },
			Names      = { W("Katana"), W("12 Gold Ring") },
			Quantities = { 1, 12 },
			Prices     = { 16, 45 },
			Types      = { 5118, 4234 },
			Hues       = { 0, 1153 },
		},
		OfferIds = {},
		OfferQuantities = {},
	}
	CreateWindowFromTemplate(testWin, "Shopkeeper", "Root")
	SystemData.DynamicWindowId = merchId
	SystemData.ActiveWindow = { name = testWin }
	Shopkeeper.Initialize()

	local stSell = Shopkeeper.OpenWindows[testWin]
	check("Sell Mode loaded 2 items from ShopData.Sell parallel arrays", stSell ~= nil and stSell.isSelling == true and #stSell.items == 2)
	if stSell and #stSell.items == 2 then
		check("Sell Item #2 stripped name='Gold Ring', qty=12, price=45",
			stSell.items[2].name == "Gold Ring" and stSell.items[2].totalQuantity == 12 and stSell.items[2].price == 45)
	end

	-- Close without accepting -> verify SHOP_CANCEL_OFFER is broadcast
	SystemData.ActiveWindow = { name = testWin }
	DestroyWindow(testWin)
	if Shopkeeper.OpenWindows[testWin] then
		Shopkeeper.Shutdown()
	end
	check("Closing without accept fired SHOP_CANCEL_OFFER", firedEvents[#firedEvents] == SystemData.Events.SHOP_CANCEL_OFFER)

	-- Cleanup mock data
	_G.BroadcastEvent = origBroadcast
	WindowData.ShopData = origShopData
	WindowData.ObjectInfo[merchId] = nil
	WindowData.ContainerWindow[sellContId] = nil
	WindowData.ObjectInfo[item1Id] = nil
	WindowData.ObjectInfo[item2Id] = nil
	WindowData.ItemProperties[item1Id] = nil
	WindowData.ItemProperties[item2Id] = nil

	local summary = (allPass and "✅ 全項目 PASS (" or "❌ FAILあり (") .. tostring(#checks) .. "項目): Shopkeeper (Buy/Sell C++契約) 自動検証完了"
	SetStatus(summary, checks)
	return allPass, checks
end

----------------------------------------------------------------
-- 5. Test Studio Window UI Construction
----------------------------------------------------------------
function TS.BuildWindow()
	local UI = Artemis.UI
	if not UI or DoesWindowNameExist(TS.WIN_NAME) then return end

	local win = TS.WIN_NAME
	UI.CreateWindow({
		name       = win,
		width      = 560,
		height     = 520,
		x          = 180,
		y          = 80,
		savePos    = false,
		ignoreLock = true,
		visible    = false,
		movable    = true,
	})

	-- Header Title & [X] Close Button
	UI.CreateLabel(win, win .. "TitleLbl", {
		text      = "🧪 Artemis Test Studio  /  ソロ実機検証＆診断スタジオ",
		x         = 14,
		y         = 8,
		width     = 480,
		height    = 22,
		fontScale = 0.80,
		color     = { r = 240, g = 246, b = 252 },
	})
	UI.CreateButton(win, win .. "CloseBtn", {
		text      = "✕",
		x         = 526,
		y         = 5,
		width     = 26,
		height    = 22,
		style     = "ghost",
		fontScale = 0.72,
		onClick   = function()
			WindowSetShowing(win, false)
		end,
	})
	UI.CreateDivider(win, win .. "HdrDiv", { x = 12, y = 32, width = 536 })

	-- Section 1: Party (PT) Simulator
	UI.CreateLabel(win, win .. "Sec1Lbl", {
		text      = "■ 1. パーティ (PT) 新規機能シミュレータ (1人で6人PT・目標共有・招待を検証)",
		x         = 14,
		y         = 40,
		width     = 490,
		height    = 20,
		fontScale = 0.72,
		color     = { r = 110, g = 231, b = 183 },
	})

	UI.CreateButton(win, win .. "BtnPtStart", {
		text      = "👥 6人PT編成モック開始",
		x         = 14,
		y         = 64,
		width     = 158,
		height    = 28,
		fontScale = 0.68,
		style     = "primary",
		onClick   = function() TS.StartPartyMock(6) end,
	})
	UI.CreateButton(win, win .. "BtnPtCall", {
		text      = "🎯 共有目標コール受信",
		x         = 178,
		y         = 64,
		width     = 162,
		height    = 28,
		fontScale = 0.68,
		style     = "warning",
		onClick   = function() TS.SimulatePartyTargetCall() end,
	})
	UI.CreateButton(win, win .. "BtnPtCycle", {
		text      = "🔄 状態/2列切替",
		x         = 346,
		y         = 64,
		width     = 158,
		height    = 28,
		fontScale = 0.68,
		style     = "default",
		onClick   = function() TS.CyclePartyStates() end,
	})

	UI.CreateButton(win, win .. "BtnPtInvite", {
		text      = "📩 PT招待トースト表示テスト",
		x         = 14,
		y         = 96,
		width     = 240,
		height    = 26,
		fontScale = 0.66,
		style     = "default",
		onClick   = function() TS.SimulatePartyInviteToast() end,
	})
	UI.CreateButton(win, win .. "BtnPtStop", {
		text      = "⏹ PTモック解除 (実データへ復帰)",
		x         = 262,
		y         = 96,
		width     = 242,
		height    = 26,
		fontScale = 0.66,
		style     = "danger",
		onClick   = function() TS.StopPartyMock() end,
	})

	-- Section 2: TreasureHuntNavi Simulator
	UI.CreateLabel(win, win .. "Sec2Lbl", {
		text      = "■ 2. トレハンナビ (TreasureHuntNavi) 全ファセット地図＆ルーン読取シミュレータ",
		x         = 14,
		y         = 134,
		width     = 490,
		height    = 20,
		fontScale = 0.72,
		color     = { r = 250, g = 204, b = 21 },
	})

	UI.CreateButton(win, win .. "BtnThnMaps", {
		text      = "🗺 全6ファセット＋イオドーン模擬地図7枚を注入",
		x         = 14,
		y         = 158,
		width     = 268,
		height    = 28,
		fontScale = 0.68,
		style     = "primary",
		onClick   = function() TS.InjectTreasureHuntMocks() end,
	})
	UI.CreateButton(win, win .. "BtnThnRunes", {
		text      = "📘 模擬ルーンブック読取テスト",
		x         = 288,
		y         = 158,
		width     = 216,
		height    = 28,
		fontScale = 0.68,
		style     = "default",
		onClick   = function() TS.SimulateRunebookScan() end,
	})

	-- Section 3: TradeWindow & OneOnReferee & WindowData Dumper
	UI.CreateLabel(win, win .. "Sec3Lbl", {
		text      = "■ 3. トレード窓・1onレフリー模擬再生 ＆ 実機 WindowData スナップショット保存",
		x         = 14,
		y         = 198,
		width     = 490,
		height    = 20,
		fontScale = 0.72,
		color     = { r = 96, g = 165, b = 250 },
	})

	UI.CreateButton(win, win .. "BtnTradeMock", {
		text      = "🤝 模擬トレード窓を開く",
		x         = 14,
		y         = 222,
		width     = 168,
		height    = 28,
		fontScale = 0.68,
		style     = "primary",
		onClick   = function() TS.OpenMockTradeWindow() end,
	})
	UI.CreateButton(win, win .. "BtnOneOnOpen", {
		text      = "⚔ 1onレフリー開閉",
		x         = 188,
		y         = 222,
		width     = 144,
		height    = 28,
		fontScale = 0.68,
		style     = "default",
		onClick   = function()
			if OneOnReferee and OneOnReferee.ToggleWindow then
				OneOnReferee.ToggleWindow()
				SetStatus("1onレフリーウィンドウを開閉しました")
			end
		end,
	})
	UI.CreateButton(win, win .. "BtnDumpTarget", {
		text      = "📸 ターゲットDataダンプ",
		x         = 338,
		y         = 222,
		width     = 166,
		height    = 28,
		fontScale = 0.68,
		style     = "warning",
		onClick   = function() TS.DumpCurrentTargetData() end,
	})

	UI.CreateButton(win, win .. "BtnVendorSearchMock", {
		text      = "◆ スマート・ベンダー検索＆相場ビューア模擬起動 (単価・オークション・地雷警告)",
		x         = 14,
		y         = 256,
		width     = 490,
		height    = 28,
		fontScale = 0.68,
		style     = "primary",
		onClick   = function() TS.SimulateVendorSearchMocks() end,
	})

	UI.CreateButton(win, win .. "BtnMockTargetSet", {
		text      = "🎯 模擬ターゲットを表示",
		x         = 14,
		y         = 290,
		width     = 200,
		height    = 28,
		fontScale = 0.68,
		style     = "default",
		onClick   = function() TS.InjectMockTarget() end,
	})
	UI.CreateButton(win, win .. "BtnClearTargetTest", {
		text      = "✖ 現在タゲ解除 (5208) 自動テスト実行",
		x         = 220,
		y         = 290,
		width     = 284,
		height    = 28,
		fontScale = 0.68,
		style     = "danger",
		onClick   = function() TS.RunClearTargetSelfTest() end,
	})

	UI.CreateButton(win, win .. "BtnAttackAllSelfTest", {
		text        = "⚔ AttackAll 7体検証",
		x           = 14,
		y           = 324,
		width       = 176,
		height      = 28,
		fontScale   = 0.66,
		style       = "primary",
		onMouseDown = function() TS.RunTargetAndAttackAllSelfTest() end,
		onClick     = function() end,
	})
	UI.CreateButton(win, win .. "BtnShopkeeperSelfTest", {
		text        = "🛒 ベンダー売買検証",
		x           = 196,
		y           = 324,
		width       = 172,
		height      = 28,
		fontScale   = 0.66,
		style       = "success",
		onMouseDown = function() TS.RunShopkeeperSelfTest() end,
		onClick     = function() end,
	})
	UI.CreateButton(win, win .. "BtnLiveScreenDiag", {
		text        = "🔍 周囲のモブ診断",
		x           = 374,
		y           = 324,
		width       = 170,
		height      = 28,
		fontScale   = 0.66,
		style       = "warning",
		onMouseDown = function() TS.RunLiveScreenDiagnose() end,
		onClick     = function() end,
	})

	-- Bottom Status Bar & Detailed Result Viewer Card
	UI.CreateLabel(win, win .. "StatusLbl", {
		text      = "▶ " .. TS.StatusMessage,
		x         = 14,
		y         = 358,
		width     = 532,
		height    = 22,
		wordWrap  = false,
		fontScale = 0.70,
		color     = { r = 110, g = 231, b = 183 },
	})

	UI.CreateCard(win, win .. "ResultCard", {
		x      = 14,
		y      = 382,
		width  = 532,
		height = 126,
	})
	UI.CreateLabel(win, win .. "ResultBoxLbl", {
		text      = "ここにテスト結果・周囲のモブ診断の内訳が表示されます。\n・[⚔ ターゲット＆AttackAll 7体同時検証テスト] ➔ プログラム自動検証\n・[🔍 今いる周囲のモブ診断] ➔ 今画面内にいる動物・モンスターの合否一覧",
		x         = 22,
		y         = 388,
		width     = 516,
		height    = 114,
		wordWrap  = true,
		fontScale = 0.62,
		color     = { r = 226, g = 232, b = 240 },
	})
end

function TS.RunLiveScreenDiagnose()
	local ST = (Artemis and Artemis.SmartTarget) or SmartTarget
	if not ST or not ST.Diagnose then
		SetStatus("SmartTarget.Diagnose が見つかりません")
		return
	end
	local diagList, passCnt = ST.Diagnose()
	local lines = {}
	lines[#lines + 1] = string.format("【画面内モブ診断】 攻撃対象 %d体 / 画面内全 %d体", tonumber(passCnt) or 0, type(diagList) == "table" and #diagList or 0)
	if type(diagList) == "table" then
		if #diagList == 0 then
			lines[#lines + 1] = "  ※ 現在画面内にモブ（動物・モンスター・NPC）がいません。"
		else
			for i = 1, math.min(6, #diagList) do
				local d = diagList[i]
				lines[#lines + 1] = string.format("  [%02d] %s (ID:%d) -> %s (%s)", i, tostring(d.name), tonumber(d.id) or 0, d.allowed and "✅対象" or "⏭除外", tostring(d.reason))
			end
		end
	end
	SetStatus(string.format("周囲のモブ診断完了: 攻撃対象 %d体 / 全 %d体 (チャット欄にも全件出力)", tonumber(passCnt) or 0, type(diagList) == "table" and #diagList or 0), lines)
end

function TS.Toggle()
	TS.BuildWindow()
	if not DoesWindowNameExist(TS.WIN_NAME) then return end
	if DoesWindowNameExist("ChatWindowContainerTextInput") and WindowAssignFocus then
		pcall(WindowAssignFocus, "ChatWindowContainerTextInput", false)
	end
	local nextVis = not WindowGetShowing(TS.WIN_NAME)
	WindowSetShowing(TS.WIN_NAME, nextVis)
	if nextVis then
		-- Automatically run live screen diagnosis upon opening so the result box is immediately populated!
		pcall(TS.RunLiveScreenDiagnose)
	end
end

function TS.RegisterActionData()
	if not ActionsWindow or type(ActionsWindow.ActionData) ~= "table" then
		return
	end
	local uType = (SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_USER_COMMAND) or 56
	local nameStr   = "テスト＆診断スタジオ (TestStudio)"
	local detailStr = "画面内モブのターゲット合否診断、AttackAll 7体同時検証、6人PT編成、トレハン地図、ベンダー検索、トレード窓、WindowDataダンプをワンクリックでテスト・診断します。"
	local kwStr     = "teststudio test studio diagnose diag debug target テストスタジオ テスト 診断 モブ診断 ターゲット診断 検証 デバッグ 5765"

	-- BUG-512: Hide developer-only TestStudio (5765) from user action catalog (/script TestStudio.Toggle() still works)
	ActionsWindow.ActionData[TS.ACTION_ID] = {
		type           = uType,
		inActionWindow = false,
		iconId         = TS.ICON_ID,
		nameTid        = nil,
		detailTid      = nil,
		nameString     = W(nameStr),
		detailString   = W(detailStr),
		searchKeywords = kwStr,
		callback       = L"script TestStudio.Toggle()",
	}
end

function TS.Initialize()
	TS.RegisterActionData()
	if ActionsWindow and ActionsWindow.DataInitialized and ActionsWindow.RebuildLookupCache then
		pcall(ActionsWindow.RebuildLookupCache)
	end
end

function TS.Shutdown()
	if TextLogDestroy and TS.DUMP_LOG_NAME then
		pcall(TextLogDestroy, TS.DUMP_LOG_NAME)
	end
end
