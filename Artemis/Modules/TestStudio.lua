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
TS.ICON_ID         = 855024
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

local function SetStatus(msg)
	TS.StatusMessage = tostring(msg or "")
	if DoesWindowNameExist(TS.WIN_NAME .. "StatusLbl") and Artemis.UI then
		Artemis.UI.SetText(TS.WIN_NAME .. "StatusLbl", "▶ " .. TS.StatusMessage)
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
		playerName          = W("Self (自分)"),
		tradePartnerName    = W("Lady Silver [取引相手]"),
		playerAccept        = false,
		tradePartnerAccept  = true,
		myGold              = 250000,
		myPlatinum          = 1,
		theirGold           = 1500000,
		theirPlatinum       = 3,
		playerGold          = 9850000,
		playerPlatinum      = 12,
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
	if not DoesWindowNameExist("UO_TradeWindow") then
		pcall(CreateWindow, "UO_TradeWindow", true)
	end
	if TradeWindow.UpdateContents then
		pcall(TradeWindow.UpdateContents)
	end
	if DoesWindowNameExist("UO_TradeWindow") then
		WindowSetShowing("UO_TradeWindow", true)
	end
	SetStatus("模擬トレードウィンドウを開きました (相手チェックON・1.5M Gold + 3 Plat 提示状態)")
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
	end

	for _, ln in ipairs(lines) do
		Artemis.Log(ln)
	end
	SetStatus(string.format("ID:%d の WindowData を %s にダンプ出力しました (%d行)", targetId, TS.DUMP_FILE_PATH, #lines))
end

----------------------------------------------------------------
-- 5. Test Studio Window UI Construction
----------------------------------------------------------------
function TS.BuildWindow()
	local UI = Artemis.UI
	if not UI or DoesWindowNameExist(TS.WIN_NAME) then return end

	local win = TS.WIN_NAME
	UI.CreateWindow({
		name    = win,
		title   = "🧪 Artemis Test Studio (ソロ実機検証＆モック注入)",
		width   = 520,
		height  = 356,
		x       = 260,
		y       = 160,
		visible = false,
		closable = true,
	})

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

	-- Bottom Status Bar
	UI.CreateLabel(win, win .. "StatusLbl", {
		text      = "▶ " .. TS.StatusMessage,
		x         = 14,
		y         = 268,
		width     = 490,
		height    = 44,
		wordWrap  = true,
		fontScale = 0.68,
		color     = { r = 215, g = 228, b = 245 },
	})
end

function TS.Toggle()
	TS.BuildWindow()
	if not DoesWindowNameExist(TS.WIN_NAME) then return end
	local nextVis = not WindowGetShowing(TS.WIN_NAME)
	WindowSetShowing(TS.WIN_NAME, nextVis)
end

function TS.Initialize()
	if ActionsWindow and type(ActionsWindow.ActionData) == "table" then
		local uType = SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_USER_COMMAND or 52
		ActionsWindow.ActionData[TS.ACTION_ID] = {
			type           = uType,
			inActionWindow = true,
			iconId         = TS.ICON_ID,
			nameString     = W("テストスタジオ (TestStudio)"),
			detailString   = W("ソロ状態で6人PT編成・目標共有・トレハン地図・トレード窓・WindowDataダンプを即座にテストします。"),
			callback       = L"script TestStudio.Toggle()",
		}
	end
end
