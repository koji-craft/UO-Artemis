----------------------------------------------------------------
-- Artemis Ornate Dark-Fantasy ControlBar & Viewport Controller
-- File: Modules/ControlBar.lua
--
-- Features:
--   1. Dark-Fantasy Glass-Metal 3-Part Dock Frame (ArtemisCard motif)
--   2. Embedded 3D Icon + Crisp Text Pill Buttons (or Icon-Only mode)
--   3. Curated 11-Item Default Layout + 22-Item Per-Button Customizer
--   4. Strict <= 1000px Max Width Cap (1024px small-screen safe)
--   5. Default Visible + Hideable via Settings / Menu (0.00ms when hidden)
--   6. Dedicated [通知] (GM & Auction Message Console) + [Debug] Console
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.ControlBar = Artemis.ControlBar or {}

local Bar = Artemis.ControlBar
Bar.WindowName          = "ArtemisControlBar"
Bar.CustomPanelName     = "ArtemisControlBarCustomPanel"
Bar.MAX_BAR_WIDTH       = 1000
Bar.BAR_HEIGHT          = 32
Bar.CAP_PAD_X           = 7
Bar.BTN_GAP             = 5
Bar.BTN_Y               = 3
Bar.BTN_H               = 26
Bar.ICON_SIZE           = 20

-- BUG-144 Plan A: Fixed Modern Dark Palette unified with PlayerHUD / Target / Map / Chat / Party
Bar.DARK_CHROME = {
	border     = { r = 78,  g = 88,  b = 104, a = 0.96 }, -- #4E5868 1px outer frame
	bg         = { r = 12,  g = 16,  b = 23,  a = 0.93 }, -- #0C1017 dark bar background
	sep        = { r = 78,  g = 88,  b = 104, a = 0.55 }, -- #4E5868 1x16px slate divider
	hoverBg    = { r = 56,  g = 78,  b = 108, a = 0.42 }, -- subtle slate hover
	hoverBdr   = { r = 92,  g = 118, b = 152, a = 0.65 },
	logoutBg   = { r = 120, g = 34,  b = 46,  a = 0.48 }, -- subtle crimson logout hover
	logoutBdr  = { r = 212, g = 92,  b = 108, a = 0.72 },
	fpsNormal  = { r = 52,  g = 211, b = 153 },           -- #34D399 crisp emerald FPS
	fpsWarn    = { r = 250, g = 204, b = 21  },           -- #FACC15 warning amber FPS
	vaNormal   = { r = 52,  g = 211, b = 153 },           -- #34D399 safe VA (<1700MB)
	vaWarn     = { r = 250, g = 204, b = 21  },           -- #FACC15 caution VA (1700..1900MB)
	vaCrit     = { r = 255, g = 112, b = 120 },           -- #FF7078 critical VA (>1900MB)
	vaOffline  = { r = 156, g = 172, b = 194 },           -- #9CACC2 offline/launcher not linked
}

Bar.VA_CAUTION_THRESHOLD_MB     = 1800 -- Unified with SystemMonitor / SystemInfoWindow
Bar.VA_WARN_THRESHOLD_MB        = 1850 -- BUG-397 Stage 1: Slow red blink (1.40s) + red chat warning
Bar.VA_CRIT_THRESHOLD_MB        = 1900 -- BUG-397 Stage 2: Strong fast red blink (0.50s) + urgent red chat alert
Bar.VA_WARN_RESET_MB            = 1820 -- 30MB hysteresis reset for Stage 1
Bar.VA_CRIT_RESET_MB            = 1870 -- 30MB hysteresis reset for Stage 2
Bar.VA_WARN_COOLDOWN_SEC        = 300  -- 5-min remind cooldown while staying in Stage 1
Bar.VA_CRIT_COOLDOWN_SEC        = 120  -- 2-min remind cooldown while staying in Stage 2
Bar.VA_ALERT_THRESHOLD_MB       = 1900 -- Legacy alias
Bar.VA_POLL_INTERVAL_SEC        = 2.5
Bar.VA_HIDDEN_POLL_INTERVAL_SEC = 5.0

Bar.SAVE_KEY_VISIBLE    = "ArtemisControlBar_Visible"
Bar.SAVE_KEY_COMPACT    = "ArtemisControlBar_IconOnly"
Bar.SAVE_KEY_DOCK_MODE  = "ArtemisControlBar_DockMode"
Bar.SAVE_PREFIX_ITEM    = "ArtemisControlBar_Show_"

Bar.IsBarVisible        = true
Bar.IconOnlyMode        = false
Bar.DockMode            = "top" -- "top" | "bottom" | "custom"
Bar._LastViewportPhysRect = nil
Bar.ItemEnabled         = Bar.ItemEnabled or {}
Bar._LastMetricsKey     = nil
Bar._LastVaKey          = nil
Bar._LastVaPollTime     = -999
Bar._LastLayoutSig      = nil
Bar._VaAlertStage       = 0     -- 0: Safe/Caution, 1: Warning (>=1850MB), 2: Critical (>=1900MB)
Bar._VaBlinkActive      = false
Bar._VaBlinkStartAt     = 0
Bar._VaBlinkLastDrawAt  = -999
Bar._VaBlinkBg          = { r = 0, g = 0, b = 0, a = 0 } -- Reused in-place (0 bytes GC per tick)
Bar._VaBlinkBdr         = { r = 0, g = 0, b = 0, a = 0 } -- Reused in-place (0 bytes GC per tick)
Bar._VaStage1Notified   = false
Bar._VaStage2Notified   = false
Bar._LastVaChatWarnAt   = -999
Bar._LastVaChatCritAt   = -999

----------------------------------------------------------------
-- 1. Customizable Button Registry (11 Default ON + 11 Optional = 22 Items)
----------------------------------------------------------------
Bar.ItemDefs = {
	{
		id          = "crest",
		btnSuffix   = "BtnCrest",
		icon        = "ui_icon_cb_crest",
		label       = "メニュー",
		enLabel     = "Menu",
		width       = 92,
		enWidth     = 70,
		compactW    = 34,
		style       = "default",
		defaultShow = true,
		title       = "メインメニュー (ESC)",
		desc        = "設定・呪文・エージェント・マクロ等の統合メインメニューを開閉します（右クリック: バー表示設定）",
	},
	{
		id          = "pd",
		btnSuffix   = "BtnPD",
		icon        = "ui_icon_cb_pd",
		label       = "PD",
		enLabel     = "PD",
		width       = 58,
		enWidth     = 58,
		compactW    = 32,
		style       = "default",
		defaultShow = true,
		title       = "ペーパードール (Alt+P)",
		desc        = "自キャラクターのペーパードールを開閉します",
	},
	{
		id          = "props",
		btnSuffix   = "BtnProps",
		icon        = "ui_icon_pd_stats",
		label       = "ステータス",
		enLabel     = "Stats",
		width       = 108,
		enWidth     = 76,
		compactW    = 32,
		style       = "default",
		defaultShow = true,
		title       = "ステータス (Status)",
		desc        = "ステータス・5属性抵抗・命中/回避・速度・FC/FCR・マナコスト等の全戦闘ステータス一覧を開閉します。",
	},
	{
		id          = "skills",
		btnSuffix   = "BtnSkills",
		icon        = "ui_icon_pd_skills",
		label       = "スキル",
		enLabel     = "Skills",
		width       = 80,
		enWidth     = 80,
		compactW    = 32,
		style       = "default",
		defaultShow = true,
		title       = "スキル一覧 (Skills)",
		desc        = "キャラクターのスキル一覧・上昇/下降/ロック設定・能動スキル使用ウィンドウを開閉します。",
	},
	{
		id          = "map",
		btnSuffix   = "BtnMap",
		icon        = "ui_icon_map_tilt_0",
		label       = "マップ",
		enLabel     = "Map",
		width       = 78,
		enWidth     = 64,
		compactW    = 32,
		style       = "default",
		defaultShow = true,
		title       = "ワールドマップ (Alt+R)",
		desc        = "ワールドマップ・2窓マップ・目的地ナビを開閉します",
	},
	{
		id          = "guild",
		btnSuffix   = "BtnGuild",
		icon        = "ui_icon_cb_guild",
		label       = "ギルド",
		enLabel     = "Guild",
		width       = 80,
		enWidth     = 76,
		compactW    = 32,
		style       = "default",
		defaultShow = true,
		title       = "ギルド (Guild)",
		desc        = "所属ギルドの管理・メンバー一覧・外交・戦争画面を開閉します（未所属時はギルド作成画面を表示）",
	},
	{
		id          = "hotbar",
		btnSuffix   = "BtnHotbar",
		icon        = "ui_icon_cb_spellbar",
		label       = "パレット",
		enLabel     = "Palette",
		width       = 92,
		enWidth     = 90,
		compactW    = 34,
		style       = "default",
		defaultShow = true,
		title       = "クイックパレット",
		desc        = "クイックパレット（ホットバー作成・一括管理、スキル・アクション・マクロ・全8系統の呪文一覧）を開閉します",
	},
	{
		id          = "objhandle",
		btnSuffix   = "BtnObjHandle",
		icon        = "ui_icon_cb_objhandle",
		label       = "ハンドル",
		enLabel     = "Handles",
		width       = 96,
		enWidth     = 92,
		compactW    = 34,
		style       = "default",
		defaultShow = true,
		title       = "オブジェクトハンドル (固定トグル)",
		desc        = "左クリック: オブジェクトハンドルの固定表示を ON / OFF 切替（初回未取得時は Ctrl+Shift を1回押して取得） | 右クリック: 対象フィルタ・詳細設定メニュー",
	},
	{
		id          = "bag",
		btnSuffix   = "BtnBag",
		icon        = "ui_icon_bag_unlocked",
		label       = "バックパック",
		enLabel     = "Bag",
		width       = 118,
		enWidth     = 62,
		compactW    = 32,
		style       = "default",
		defaultShow = false,
		title       = "バックパック (Alt+I)",
		desc        = "左クリック: メインバックパック開閉 | 右クリック: コンテナ・戦利品フィルター設定",
	},
	{
		id          = "party",
		btnSuffix   = "BtnParty",
		icon        = "party_caller_mark",
		label       = "PT",
		enLabel     = "PT",
		width       = 58,
		enWidth     = 58,
		compactW    = 32,
		style       = "default",
		defaultShow = false,
		title       = "パーティドック",
		desc        = "左クリック: パーティドック開閉 | 右クリック: ターゲット共有設定",
	},
	{
		id          = "viewport",
		btnSuffix   = "BtnViewport",
		icon        = "ui_icon_sysmon_frame",
		label       = "画面枠",
		enLabel     = "View",
		width       = 80,
		enWidth     = 70,
		compactW    = 32,
		style       = "default",
		defaultShow = false,
		title       = "画面ロック・フィールド枠設定",
		desc        = "全ガンプ位置ロック・スナップ吸着・フィールド描画サイズ（ワイド/正方形）設定を開閉します",
	},
	{
		id          = "fun",
		btnSuffix   = "BtnFun",
		icon        = "ui_icon_cb_fun",
		label       = "ツール",
		enLabel     = "Tools",
		width       = 94,
		enWidth     = 90,
		compactW    = 32,
		style       = "primary",
		defaultShow = false,
		title       = "ARTEMIS ツール",
		desc        = "左クリック: ARTEMIS ツール開閉 | 右クリック: クイックメニュー",
	},
	{
		id          = "agent",
		btnSuffix   = "BtnAgent",
		icon        = "ui_icon_cb_agent",
		label       = "エージェント",
		enLabel     = "Agent",
		width       = 124,
		enWidth     = 92,
		compactW    = 34,
		style       = "default",
		defaultShow = false,
		title       = "エージェント統合管理",
		desc        = "左クリック: エージェント管理画面を開閉 | 右クリック: 即時実行・ホットバー登録メニュー",
	},
	{
		id          = "va",
		btnSuffix   = "BtnVA",
		icon        = "ui_icon_cb_sysinfo",
		label       = "VA:--",
		enLabel     = "VA:--",
		width       = 96,
		enWidth     = 96,
		compactW    = 34,
		style       = "default",
		defaultShow = true,
		title       = "VA 使用量 (2GB監視)",
		desc        = "32bit 仮想アドレス(VA)使用量を常時表示し、1850 MB 以上で赤点滅＋チャット警告、1900 MB 以上で強点滅＋緊急警告します（左クリック: PC情報・2GB監視 / 右クリック: メモリ診断・GCメニュー）",
	},
	{
		id          = "tacho",
		btnSuffix   = "BtnTachoIcon",
		icon        = "ui_icon_sysmon_tacho",
		label       = "60fps",
		enLabel     = "60fps",
		width       = 84,
		enWidth     = 84,
		compactW    = 34,
		style       = "default",
		defaultShow = false,
		title       = "FPS・動作メーター (3Dゲージ)",
		desc        = "リアルタイムFPS表示＆3Dタコメーター監視ガンプを開閉します（右クリック: 計器追加・配置設定）",
	},
	{
		id          = "sysinfo",
		btnSuffix   = "BtnSysInfo",
		icon        = "ui_icon_cb_sysinfo",
		label       = "SysInfo",
		enLabel     = "SysInfo",
		width       = 90,
		enWidth     = 90,
		compactW    = 32,
		style       = "default",
		defaultShow = false,
		title       = "PC情報・2GBメモリ診断",
		desc        = "左クリック: Vulkan判定・GPU・自窓プロセスメモリ(対2GB上限)監視ガンプ開閉 | 右クリック: 実動テスト/GCメニュー",
	},
	{
		id          = "clock",
		btnSuffix   = "BtnClock",
		icon        = "ui_icon_cb_clock",
		label       = "時計",
		enLabel     = "Clock",
		width       = 66,
		enWidth     = 76,
		compactW    = 32,
		style       = "default",
		defaultShow = false,
		title       = "天体時計・月齢 (Clock)",
		desc        = "左クリック: ブリタニア時間・現地時間・Trammel/Felucca月齢ガンプ開閉 | 右クリック: 時計オプション",
	},
	{
		id          = "inbox",
		btnSuffix   = "BtnInbox",
		icon        = "ui_icon_cb_inbox",
		label       = "通知",
		enLabel     = "Inbox",
		width       = 94,
		enWidth     = 88,
		compactW    = 34,
		style       = "default",
		defaultShow = true,
		title       = "通知受信箱 (GM・取引)",
		desc        = "GMコール応答・運営放送・オークション金庫（入札/落札）・ベンダー売上通知の一覧コンソールを開閉します（右クリック: クイックメニュー）",
	},
	{
		id          = "debug",
		btnSuffix   = "BtnConsole",
		icon        = "ui_icon_cb_debug",
		label       = "デバッグ",
		enLabel     = "Debug",
		width       = 94,
		enWidth     = 94,
		compactW    = 34,
		style       = "default",
		defaultShow = false,
		title       = "デバッグコンソール",
		desc        = "インゲーム・デバッグコンソール＆Luaライブ実行・メモリ診断画面を開閉します（エラー発生時に赤点灯）",
	},
	{
		id          = "reload",
		btnSuffix   = "BtnReload",
		icon        = "ui_icon_cb_reload",
		label       = "リロード",
		enLabel     = "Reload",
		width       = 94,
		enWidth     = 82,
		compactW    = 32,
		style       = "default",
		defaultShow = false,
		title       = "UI即時リロード",
		desc        = "UIをその場で即時再読込します (/reloadui)",
	},
	{
		id          = "settings",
		btnSuffix   = "BtnSettings",
		icon        = "ui_icon_chat_settings",
		label       = "設定",
		enLabel     = "Config",
		width       = 66,
		enWidth     = 82,
		compactW    = 32,
		style       = "default",
		defaultShow = false,
		title       = "ユーザー設定",
		desc        = "Artemis 統合設定ウィンドウを開閉します",
	},
	{
		id          = "logout",
		btnSuffix   = "BtnLogOut",
		icon        = "ui_icon_cb_logout",
		label       = "ログアウト",
		enLabel     = "LogOut",
		width       = 108,
		enWidth     = 86,
		compactW    = 34,
		style       = "default",
		defaultShow = true,
		title       = "スマートログアウト",
		desc        = "キャラ変更・シャード変更・アカウント切替を選択してログアウトします（右クリック: 自動ログアウト予約解除）",
	},
	{
		id          = "instant_logout",
		btnSuffix   = "BtnInstantLogOut",
		icon        = "ui_icon_cb_logout",
		label       = "即時ログアウト",
		enLabel     = "InstOut",
		width       = 132,
		enWidth     = 90,
		compactW    = 34,
		style       = "default",
		defaultShow = false,
		title       = "即時ログアウト",
		desc        = "ダイアログを開かず、今すぐキャラ選択画面へログアウトします（※戦闘直後の生存時は5分間ワールドに残留します）",
	},
}

----------------------------------------------------------------
-- 2. Persistent Preferences (Visibility, Custom Items, Mode)
----------------------------------------------------------------
local function LoadBoolPref(key, defaultVal)
	if Artemis.DataStore and Artemis.DataStore.LoadBoolean then
		local v = Artemis.DataStore.LoadBoolean(key, defaultVal)
		if v ~= nil then return v == true end
	end
	if Interface and Interface.LoadBoolean then
		local v = Interface.LoadBoolean(key, defaultVal)
		if v ~= nil then return v == true end
	end
	return defaultVal == true
end

local function SaveBoolPref(key, val)
	local b = (val == true)
	if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
		Artemis.DataStore.SaveBoolean(key, b)
	elseif Interface and Interface.SaveBoolean then
		Interface.SaveBoolean(key, b)
	end
end

local function LoadStrPref(key, defaultVal)
	if Artemis.DataStore and Artemis.DataStore.LoadString then
		local v = Artemis.DataStore.LoadString(key, defaultVal)
		if v ~= nil and v ~= "" then return tostring(v) end
	end
	if Interface and Interface.LoadString then
		local v = Interface.LoadString(key, defaultVal)
		if v ~= nil and v ~= "" then return tostring(v) end
	end
	return defaultVal
end

local function SaveStrPref(key, val)
	local s = tostring(val or "")
	if Artemis.DataStore and Artemis.DataStore.SaveString then
		Artemis.DataStore.SaveString(key, s)
	elseif Interface and Interface.SaveString then
		Interface.SaveString(key, s)
	end
end

function Bar.LoadBarPreferences()
	Bar.IsBarVisible = LoadBoolPref(Bar.SAVE_KEY_VISIBLE, true)
	Bar.IconOnlyMode = LoadBoolPref(Bar.SAVE_KEY_COMPACT, false)
	local savedDock = LoadStrPref(Bar.SAVE_KEY_DOCK_MODE, "")
	if savedDock == "top" or savedDock == "bottom" or savedDock == "custom" then
		Bar.DockMode = savedDock
	else
		-- Preserve existing users' custom manual placement unless near top edge
		local sy = (Interface and Interface.LoadNumber) and Interface.LoadNumber("ArtemisPosV3_" .. Bar.WindowName .. "_Y", nil) or nil
		if sy ~= nil and sy > 24 then
			Bar.DockMode = "custom"
		else
			Bar.DockMode = "top"
		end
	end
	for _, def in ipairs(Bar.ItemDefs) do
		Bar.ItemEnabled[def.id] = LoadBoolPref(Bar.SAVE_PREFIX_ITEM .. def.id, def.defaultShow)
	end
end

function Bar.GetDockMode()
	if Bar.DockMode == "bottom" or Bar.DockMode == "custom" then
		return Bar.DockMode
	end
	return "top"
end

function Bar.SetDockMode(mode, savePref)
	if mode == "off" then
		Bar.SetBarVisible(false, savePref)
		return
	end
	if mode ~= "top" and mode ~= "bottom" and mode ~= "custom" then
		mode = "top"
	end
	Bar.DockMode = mode
	if savePref ~= false then
		SaveStrPref(Bar.SAVE_KEY_DOCK_MODE, mode)
	end
	if not Bar.IsBarVisible then
		Bar.IsBarVisible = true
		if savePref ~= false then
			SaveBoolPref(Bar.SAVE_KEY_VISIBLE, true)
		end
		if DoesWindowNameExist(Bar.WindowName) then
			WindowSetShowing(Bar.WindowName, true)
		end
	end
	Bar._LastMetricsKey   = nil
	Bar._LastVaKey        = nil
	Bar._LastObjHandleKey = nil
	Bar.LayoutButtons()
	if mode == "top" or mode == "bottom" then
		Bar.ApplyDockPosition(savePref ~= false)
	end
	Bar.UpdateMetrics()
	Bar.UpdateVaMetric(true)
	Bar.UpdateObjHandleVisual()
	Bar.RefreshCustomPanel()
	if Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI then
		pcall(Artemis.SettingsMenu.RefreshUI)
	end
end

function Bar.GetViewportRectLogical()
	local sw, sh = Bar.GetScreenResolution()
	local uiScale = (InterfaceCore and tonumber(InterfaceCore.scale)) or 1.0
	if uiScale <= 0.1 then uiScale = 1.0 end
	local logicalSW = math.floor(sw / uiScale)
	local logicalSH = math.floor(sh / uiScale)
	local r = Bar._LastViewportPhysRect
	if r and Bar.CurrentPresetId and Bar.CurrentPresetId ~= "full" and (tonumber(r.w) or 0) > 0 and (tonumber(r.h) or 0) > 0 then
		local vpX = math.floor((tonumber(r.x) or 0) / uiScale + 0.5)
		local vpY = math.floor((tonumber(r.y) or 0) / uiScale + 0.5)
		local vpW = math.floor((tonumber(r.w) or sw) / uiScale + 0.5)
		local vpH = math.floor((tonumber(r.h) or sh) / uiScale + 0.5)
		return vpX, vpY, vpW, vpH, logicalSW, logicalSH
	end
	return 0, 0, logicalSW, logicalSH, logicalSW, logicalSH
end

function Bar.ApplyDockPosition(savePos)
	local mode = Bar.GetDockMode()
	if mode ~= "top" and mode ~= "bottom" then
		return
	end
	local win = Bar.WindowName
	if not DoesWindowNameExist(win) or not Artemis.UI then
		return
	end
	local vpX, vpY, vpW, vpH, logicalSW, logicalSH = Bar.GetViewportRectLogical()
	local barW = Bar.GetCurrentBarWidth()
	local barH = Bar.BAR_HEIGHT or 32

	-- BUG-380 confirmed spec: center on Viewport X (or left-align x=4 when bar exceeds client window width)
	local targetX
	if barW > (logicalSW - 8) then
		targetX = 4
	else
		targetX = math.floor(vpX + (vpW - barW) * 0.5 + 0.5)
		targetX = math.max(4, math.min(math.max(4, logicalSW - barW - 4), targetX))
	end

	-- BUG-554: Flush 0px against top/bottom edge of Viewport (no 6px/4px gap)
	local targetY
	if mode == "top" then
		targetY = vpY
	else
		targetY = vpY + vpH - barH
	end
	targetY = math.max(0, math.min(math.max(0, logicalSH - barH), targetY))

	Artemis.UI.Anchor(win, "topleft", "Root", "topleft", targetX, targetY)
	if savePos == true and Interface and Interface.SaveNumber then
		pcall(Interface.SaveNumber, "ArtemisPosV3_" .. win .. "_X", targetX)
		pcall(Interface.SaveNumber, "ArtemisPosV3_" .. win .. "_Y", targetY)
	end
end

function Bar.GetBarVisible()
	return Bar.IsBarVisible ~= false
end

function Bar.SetBarVisible(visible, savePref)
	Bar.IsBarVisible = (visible == true)
	if savePref ~= false then
		SaveBoolPref(Bar.SAVE_KEY_VISIBLE, Bar.IsBarVisible)
	end
	local win = Bar.WindowName
	if DoesWindowNameExist(win) then
		WindowSetShowing(win, Bar.IsBarVisible)
	end
	if not Bar.IsBarVisible and Bar.StopVaBlink then
		Bar.StopVaBlink()
	end
	if Bar.IsBarVisible then
		Bar._LastMetricsKey   = nil
		Bar._LastVaKey        = nil
		Bar._LastObjHandleKey = nil
		Bar.LayoutButtons()
		Bar.UpdateMetrics()
		Bar.UpdateVaMetric(true)
		Bar.UpdateObjHandleVisual()
	end
	Bar.RefreshCustomPanel()
	if Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI then
		pcall(Artemis.SettingsMenu.RefreshUI)
	end
end

function Bar.GetIconOnlyMode()
	return Bar.IconOnlyMode == true
end

function Bar.SetIconOnlyMode(iconOnly, savePref)
	Bar.IconOnlyMode = (iconOnly == true)
	if savePref ~= false then
		SaveBoolPref(Bar.SAVE_KEY_COMPACT, Bar.IconOnlyMode)
	end
	Bar.LayoutButtons()
	Bar.RefreshLanguageUI()
	Bar.RefreshCustomPanel()
	if Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI then
		pcall(Artemis.SettingsMenu.RefreshUI)
	end
end

function Bar.IsItemShown(itemId)
	return Bar.ItemEnabled[itemId] == true
end

function Bar.SetItemShown(itemId, shown, savePref)
	if not itemId then return end
	Bar.ItemEnabled[itemId] = (shown == true)
	-- Guarantee at least 1 button remains visible on the bar so the bar never becomes a 0-button ghost
	local anyOn = false
	for _, def in ipairs(Bar.ItemDefs) do
		if Bar.ItemEnabled[def.id] then
			anyOn = true
			break
		end
	end
	if not anyOn then
		Bar.ItemEnabled["crest"] = true
		if savePref ~= false then
			SaveBoolPref(Bar.SAVE_PREFIX_ITEM .. "crest", true)
		end
	end
	if savePref ~= false then
		SaveBoolPref(Bar.SAVE_PREFIX_ITEM .. itemId, Bar.ItemEnabled[itemId] == true)
	end
	Bar.LayoutButtons()
	if itemId == "va" then
		if Bar.ItemEnabled["va"] then
			Bar._LastVaKey = nil
			Bar.UpdateVaMetric(true)
		elseif Bar.StopVaBlink then
			Bar.StopVaBlink()
		end
	elseif itemId == "objhandle" and Bar.ItemEnabled["objhandle"] then
		Bar._LastObjHandleKey = nil
		Bar.UpdateObjHandleVisual()
	end
	Bar.RefreshCustomPanel()
	if Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI then
		pcall(Artemis.SettingsMenu.RefreshUI)
	end
end

function Bar.ApplyConfigSnapshot(cfg, savePref)
	if type(cfg) ~= "table" then return end
	local doSave = (savePref ~= false)
	if cfg.dockMode == "top" or cfg.dockMode == "bottom" or cfg.dockMode == "custom" then
		Bar.DockMode = cfg.dockMode
		if doSave then SaveStrPref(Bar.SAVE_KEY_DOCK_MODE, cfg.dockMode) end
	end
	if cfg.visible ~= nil then
		Bar.IsBarVisible = (cfg.visible == true)
		if doSave then SaveBoolPref(Bar.SAVE_KEY_VISIBLE, Bar.IsBarVisible) end
		if DoesWindowNameExist(Bar.WindowName) then
			WindowSetShowing(Bar.WindowName, Bar.IsBarVisible)
		end
	end
	if cfg.iconOnly ~= nil then
		Bar.IconOnlyMode = (cfg.iconOnly == true)
		if doSave then SaveBoolPref(Bar.SAVE_KEY_COMPACT, Bar.IconOnlyMode) end
	end
	if type(cfg.items) == "table" then
		local anyOn = false
		for _, def in ipairs(Bar.ItemDefs) do
			if cfg.items[def.id] ~= nil then
				Bar.ItemEnabled[def.id] = (cfg.items[def.id] == true)
				if doSave then
					SaveBoolPref(Bar.SAVE_PREFIX_ITEM .. def.id, Bar.ItemEnabled[def.id])
				end
			end
			if Bar.ItemEnabled[def.id] then
				anyOn = true
			end
		end
		if not anyOn then
			Bar.ItemEnabled["crest"] = true
			if doSave then SaveBoolPref(Bar.SAVE_PREFIX_ITEM .. "crest", true) end
		end
	end
	Bar._LastMetricsKey   = nil
	Bar._LastVaKey        = nil
	Bar._LastObjHandleKey = nil
	Bar.LayoutButtons()
	Bar.RefreshLanguageUI()
	if Bar.IsBarVisible then
		if Bar.DockMode == "top" or Bar.DockMode == "bottom" then
			Bar.ApplyDockPosition(doSave)
		end
		Bar.UpdateMetrics()
		Bar.UpdateVaMetric(true)
		Bar.UpdateObjHandleVisual()
	end
	Bar.RefreshCustomPanel()
	if Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI then
		pcall(Artemis.SettingsMenu.RefreshUI)
	end
end

function Bar.ResetItemsToDefault()
	Bar.IsBarVisible = true
	Bar.IconOnlyMode = false
	SaveBoolPref(Bar.SAVE_KEY_VISIBLE, true)
	SaveBoolPref(Bar.SAVE_KEY_COMPACT, false)
	for _, def in ipairs(Bar.ItemDefs) do
		Bar.ItemEnabled[def.id] = (def.defaultShow == true)
		SaveBoolPref(Bar.SAVE_PREFIX_ITEM .. def.id, Bar.ItemEnabled[def.id])
	end
	if DoesWindowNameExist(Bar.WindowName) then
		WindowSetShowing(Bar.WindowName, true)
	end
	Bar._LastMetricsKey   = nil
	Bar._LastVaKey        = nil
	Bar._LastObjHandleKey = nil
	Bar.LayoutButtons()
	Bar.RefreshLanguageUI()
	Bar.UpdateMetrics()
	Bar.UpdateVaMetric(true)
	Bar.UpdateObjHandleVisual()
	Bar.RefreshCustomPanel()
	if Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI then
		pcall(Artemis.SettingsMenu.RefreshUI)
	end
end

----------------------------------------------------------------
-- 3. Per-Item Action Dispatchers (Shared by Bar & Quick-Menu)
----------------------------------------------------------------
function Bar.ExecuteItemClick(itemId)
	if itemId == "crest" then
		if Artemis.MainMenu and Artemis.MainMenu.Toggle then
			Artemis.MainMenu.Toggle()
		elseif WindowGetShowing and WindowSetShowing and DoesWindowNameExist("MainMenuWindow") then
			WindowSetShowing("MainMenuWindow", not WindowGetShowing("MainMenuWindow"))
		else
			Bar.OpenCustomPanel()
		end
	elseif itemId == "tacho" then
		Bar.OnTachoToggleClick()
	elseif itemId == "va" then
		if Artemis.SystemInfo and Artemis.SystemInfo.ToggleWindow then
			Artemis.SystemInfo.ToggleWindow()
		end
	elseif itemId == "clock" then
		if Artemis.ChronoClock and Artemis.ChronoClock.ToggleWindow then
			Artemis.ChronoClock.ToggleWindow()
		end
	elseif itemId == "sysinfo" then
		if Artemis.SystemInfo and Artemis.SystemInfo.ToggleWindow then
			Artemis.SystemInfo.ToggleWindow()
		end
	elseif itemId == "bag" then
		if Actions and Actions.ToggleInventoryWindow then
			Actions.ToggleInventoryWindow()
		end
	elseif itemId == "pd" then
		if Actions and Actions.TogglePaperdollWindow then
			Actions.TogglePaperdollWindow()
		end
	elseif itemId == "props" then
		if PaperdollWindow and PaperdollWindow.ToggleCharacterSheet then
			PaperdollWindow.ToggleCharacterSheet()
		end
	elseif itemId == "skills" then
		if PaperdollWindow and PaperdollWindow.ToggleSkillsWindow then
			PaperdollWindow.ToggleSkillsWindow()
		elseif Actions and Actions.ToggleSkillsWindow then
			Actions.ToggleSkillsWindow()
		end
	elseif itemId == "map" then
		if Actions and Actions.ToggleMapWindow then
			Actions.ToggleMapWindow()
		end
	elseif itemId == "party" then
		if Actions and Actions.TogglePartyWindow then
			Actions.TogglePartyWindow()
		elseif PartyWindow and PartyWindow.ToggleDock then
			PartyWindow.ToggleDock()
		end
	elseif itemId == "guild" then
		if Actions and Actions.ToggleGuildWindow then
			Actions.ToggleGuildWindow()
		elseif BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.REQUEST_OPEN_GUILD_WINDOW then
			BroadcastEvent(SystemData.Events.REQUEST_OPEN_GUILD_WINDOW)
		end
	elseif itemId == "hotbar" then
		if Artemis.HotbarManager and Artemis.HotbarManager.TogglePanel then
			Artemis.HotbarManager.TogglePanel()
		end
	elseif itemId == "objhandle" then
		if ObjectHandleWindow and ObjectHandleWindow.TogglePin then
			ObjectHandleWindow.TogglePin()
		end
		Bar._LastObjHandleKey = nil
		Bar.UpdateObjHandleVisual()
	elseif itemId == "objhandle" then
		if ObjectHandleWindow and ObjectHandleWindow.OpenQuickContextMenu then
			ObjectHandleWindow.OpenQuickContextMenu()
		end
	elseif itemId == "viewport" then
		Bar.ToggleViewportPanel()
	elseif itemId == "fun" then
		if Artemis.Entertainment and Artemis.Entertainment.ToggleHub then
			Artemis.Entertainment.ToggleHub()
		end
	elseif itemId == "agent" then
		if Artemis.Agents and Artemis.Agents.ToggleWindow then
			Artemis.Agents.ToggleWindow()
		end
	elseif itemId == "inbox" then
		if Artemis.MessageConsole and Artemis.MessageConsole.ToggleWindow then
			Artemis.MessageConsole.ToggleWindow()
		end
	elseif itemId == "debug" then
		if Artemis.Debug and Artemis.Debug.ToggleConsole then
			Artemis.Debug.ToggleConsole()
		end
	elseif itemId == "reload" then
		Artemis.ReloadUI()
	elseif itemId == "settings" then
		if Artemis.SettingsMenu and Artemis.SettingsMenu.Toggle then
			Artemis.SettingsMenu.Toggle()
		end
	elseif itemId == "logout" then
		if Artemis.SmartLogout and Artemis.SmartLogout.OpenDialog then
			Artemis.SmartLogout.OpenDialog()
			return
		end
		if BuffDebuff and BuffDebuff.ClearSavedState then
			BuffDebuff.IsShuttingDown = true
			pcall(BuffDebuff.ClearSavedState)
		end
		if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.LOG_OUT then
			BroadcastEvent(SystemData.Events.LOG_OUT)
		end
	elseif itemId == "instant_logout" then
		if Artemis.SmartLogout and Artemis.SmartLogout.TriggerLogout then
			Artemis.SmartLogout.TriggerLogout("CHAR_SELECT")
			return
		end
		if BuffDebuff and BuffDebuff.ClearSavedState then
			BuffDebuff.IsShuttingDown = true
			pcall(BuffDebuff.ClearSavedState)
		end
		if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.LOG_OUT then
			BroadcastEvent(SystemData.Events.LOG_OUT)
		end
	end
end

function Bar.ExecuteItemRightClick(itemId)
	if itemId == "crest" then
		Bar.OpenBarContextMenu()
	elseif itemId == "tacho" then
		Bar.OnTachoMenuClick()
	elseif itemId == "va" then
		if Artemis.SystemInfo and Artemis.SystemInfo.OpenContextMenu then
			Artemis.SystemInfo.OpenContextMenu()
		else
			Bar.OpenBarContextMenu()
		end
	elseif itemId == "clock" then
		if Artemis.ChronoClock and Artemis.ChronoClock.OpenContextMenu then
			Artemis.ChronoClock.OpenContextMenu()
		end
	elseif itemId == "sysinfo" then
		if Artemis.SystemInfo and Artemis.SystemInfo.OpenContextMenu then
			Artemis.SystemInfo.OpenContextMenu()
		end
	elseif itemId == "bag" then
		if Artemis.ContainerFilter and Artemis.ContainerFilter.ToggleWindow then
			Artemis.ContainerFilter.ToggleWindow()
		end
	elseif itemId == "party" then
		if Artemis.SettingsMenu and Artemis.SettingsMenu.OpenCategory then
			Artemis.SettingsMenu.OpenCategory("PartyPet", "sync")
		end
	elseif itemId == "hotbar" then
		if ContextMenu and ContextMenu.CreateLuaContextMenuItemWithString and ContextMenu.ActivateLuaContextMenu then
			local hidden = (HotbarSystem and HotbarSystem.AreHotbarsHidden and HotbarSystem.AreHotbarsHidden()) == true
			ContextMenu.CleanUp()
			ContextMenu.CreateLuaContextMenuItemWithString(Artemis.W("クイックパレットを開く"), 0, "HB_OPEN_PANEL", 0, false)
			ContextMenu.CreateLuaContextMenuItemWithString(
				Artemis.W(hidden and "★ 全ホットバーを画面に表示する" or "★ 全ホットバーを非表示にする (ログイン時も維持)"),
				0, "HB_TOGGLE_HIDE", 0, hidden
			)
			ContextMenu.ActivateLuaContextMenu(function(code)
				if code == "HB_OPEN_PANEL" and Artemis.HotbarManager and Artemis.HotbarManager.TogglePanel then
					Artemis.HotbarManager.TogglePanel()
				elseif code == "HB_TOGGLE_HIDE" and HotbarSystem and HotbarSystem.SetAllHotbarsHidden then
					HotbarSystem.SetAllHotbarsHidden(not hidden)
				end
			end)
		elseif Artemis.HotbarManager and Artemis.HotbarManager.TogglePanel then
			Artemis.HotbarManager.TogglePanel()
		end
	elseif itemId == "objhandle" then
		if ObjectHandleWindow and ObjectHandleWindow.OpenQuickContextMenu then
			ObjectHandleWindow.OpenQuickContextMenu()
		end
	elseif itemId == "viewport" then
		if Artemis.SettingsMenu and Artemis.SettingsMenu.OpenCategory then
			Artemis.SettingsMenu.OpenCategory("Screen", "lock")
		end
	elseif itemId == "fun" then
		if Artemis.Entertainment and Artemis.Entertainment.OpenContextMenu then
			Artemis.Entertainment.OpenContextMenu()
		end
	elseif itemId == "agent" then
		if Artemis.Agents and Artemis.Agents.OpenControlBarContextMenu then
			Artemis.Agents.OpenControlBarContextMenu()
		end
	elseif itemId == "inbox" then
		Bar.OpenInboxContextMenu()
	elseif itemId == "logout" then
		if Artemis.SmartLogout and Artemis.SmartLogout.CancelAutoLogout then
			Artemis.SmartLogout.CancelAutoLogout()
		end
	else
		Bar.OpenBarContextMenu()
	end
end

function Bar.OpenBarContextMenu()
	if not (ContextMenu and ContextMenu.CreateLuaContextMenuItemWithString and ContextMenu.ActivateLuaContextMenu) then
		Bar.OpenCustomPanel()
		return
	end
	ContextMenu.CleanUp()
	ContextMenu.CreateLuaContextMenuItemWithString(
		Artemis.W("メインメニューを開く (ESC)..."),
		0, "OPEN_MAINMENU", 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		Artemis.W("上部バーの表示ボタン設定を開く..."),
		0, "OPEN_SETTINGS", 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		Artemis.W("配置: 画面枠の上に中央揃え"),
		0, "DOCK_TOP", 0, (Bar.GetDockMode() == "top")
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		Artemis.W("配置: 画面枠の下に中央揃え"),
		0, "DOCK_BOTTOM", 0, (Bar.GetDockMode() == "bottom")
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		Artemis.W(Bar.IconOnlyMode and "ボタンスタイル: 文字＋アイコンに戻す" or "ボタンスタイル: アイコンのみ（超省スペース）"),
		0, "TOGGLE_COMPACT", 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		Artemis.W("標準11項目レイアウトに戻す"),
		0, "RESET_DEFAULT", 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		Artemis.W("コントロールバーを非表示にする (ESC設定から再表示可)"),
		0, "HIDE_BAR", 0, false
	)
	ContextMenu.ActivateLuaContextMenu(Bar.OnBarContextMenuPicked)
end

function Bar.OnBarContextMenuPicked(returnCode)
	if returnCode == "OPEN_MAINMENU" then
		if Artemis.MainMenu and Artemis.MainMenu.Toggle then
			Artemis.MainMenu.Toggle()
		end
	elseif returnCode == "OPEN_CUSTOM" or returnCode == "OPEN_SETTINGS" then
		Bar.OpenCustomPanel()
	elseif returnCode == "DOCK_TOP" then
		Bar.SetDockMode("top", true)
	elseif returnCode == "DOCK_BOTTOM" then
		Bar.SetDockMode("bottom", true)
	elseif returnCode == "TOGGLE_COMPACT" then
		Bar.SetIconOnlyMode(not Bar.IconOnlyMode, true)
	elseif returnCode == "RESET_DEFAULT" then
		Bar.ResetItemsToDefault()
	elseif returnCode == "HIDE_BAR" then
		Bar.SetBarVisible(false, true)
	end
end

function Bar.OpenInboxContextMenu()
	if not (ContextMenu and ContextMenu.CreateLuaContextMenuItemWithString and ContextMenu.ActivateLuaContextMenu) then
		if Artemis.MessageConsole and Artemis.MessageConsole.ToggleWindow then
			Artemis.MessageConsole.ToggleWindow()
		end
		return
	end
	ContextMenu.CleanUp()
	ContextMenu.CreateLuaContextMenuItemWithString(Artemis.W("メッセージ受付コンソールを開く (すべて)"), 0, "OPEN_ALL", 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(Artemis.W("GM・運営通知タブを開く"), 0, "OPEN_GM", 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(Artemis.W("オークション・販売通知タブを開く"), 0, "OPEN_AUC", 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(Artemis.W("未読通知をすべて既読にする"), 0, "MARK_READ", 0, false)
	ContextMenu.CreateLuaContextMenuItemWithString(Artemis.W("テスト通知を1件受信してみる"), 0, "TEST_MSG", 0, false)
	ContextMenu.ActivateLuaContextMenu(function(code)
		local MC = Artemis.MessageConsole
		if not MC then return end
		if code == "OPEN_ALL" then MC.OpenWindow("all")
		elseif code == "OPEN_GM" then MC.OpenWindow("gm")
		elseif code == "OPEN_AUC" then MC.OpenWindow("auction")
		elseif code == "MARK_READ" then MC.MarkAllRead()
		elseif code == "TEST_MSG" then MC.PushTestSample()
		end
	end)
end

----------------------------------------------------------------
-- 4. Dock Window Construction & <= 1000px Auto-Fit Layout
----------------------------------------------------------------
function Bar.GetCurrentBarWidth()
	local win = Bar.WindowName
	if DoesWindowNameExist(win) then
		local w = WindowGetDimensions(win)
		return tonumber(w) or 1046
	end
	return 1046
end

function Bar.Initialize()
	Bar.LoadBarPreferences()
	Bar._LastMetricsKey    = nil
	Bar._LastVaKey         = nil
	Bar._VaAlertStage      = 0
	Bar._VaBlinkActive     = false
	Bar._VaBlinkStartAt    = 0
	Bar._VaBlinkLastDrawAt = -999
	Bar._VaStage1Notified  = false
	Bar._VaStage2Notified  = false
	Bar._LastVaChatWarnAt  = -999
	Bar._LastVaChatCritAt  = -999

	local UI = Artemis.UI
	local win = Bar.WindowName

	if not DoesWindowNameExist(win) then
		CreateWindowFromTemplate(win, "ArtemisControlBarDockTemplate", "Root")
	end

	-- Configure BUG-144 Plan A flat modern dark frame (#0C1017 BG + 1px #4E5868 Border)
	local C = Bar.DARK_CHROME
	if DoesWindowNameExist(win .. "Border") then
		WindowSetTintColor(win .. "Border", C.border.r, C.border.g, C.border.b)
		WindowSetAlpha(win .. "Border", C.border.a)
	end
	if DoesWindowNameExist(win .. "BG") then
		WindowSetTintColor(win .. "BG", C.bg.r, C.bg.g, C.bg.b)
		WindowSetAlpha(win .. "BG", C.bg.a)
	end
	-- Hide legacy gold 3-part frame elements if hot-reloading over an old XML instance
	for _, legacyFrame in ipairs({ "CapLeft", "BodyMid", "CapRight" }) do
		if DoesWindowNameExist(win .. legacyFrame) then
			WindowSetShowing(win .. legacyFrame, false)
		end
	end

	WindowSetMovable(win, true)
	UI.Windows[win] = {
		name      = win,
		movable   = true,
		savePos   = true,
		onLButtonDown = function(wName)
			if DoesWindowNameExist(wName) and WindowGetOffsetFromParent then
				local ox, oy = WindowGetOffsetFromParent(wName)
				Bar._DragStartX = tonumber(ox) or 0
				Bar._DragStartY = tonumber(oy) or 0
			end
		end,
		onLButtonUp = function(wName)
			if Bar._DragStartX ~= nil and DoesWindowNameExist(wName) and WindowGetOffsetFromParent then
				local nx, ny = WindowGetOffsetFromParent(wName)
				local dx = math.abs((tonumber(nx) or 0) - Bar._DragStartX)
				local dy = math.abs((tonumber(ny) or 0) - Bar._DragStartY)
				Bar._DragStartX = nil
				Bar._DragStartY = nil
				if (dx >= 4 or dy >= 4) and Bar.DockMode ~= "custom" then
					Bar.DockMode = "custom"
					SaveStrPref(Bar.SAVE_KEY_DOCK_MODE, "custom")
					if Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI then
						pcall(Artemis.SettingsMenu.RefreshUI)
					end
				end
			end
		end,
		onRClick  = function() Bar.OpenBarContextMenu() end,
	}

	-- Restore saved position or anchor at 1280x720-safe top position (non-overlapping with right-side Paperdoll)
	local restoredPos = false
	if Interface and Interface.LoadNumber then
		local sx = Interface.LoadNumber("ArtemisPosV3_" .. win .. "_X", nil)
		local sy = Interface.LoadNumber("ArtemisPosV3_" .. win .. "_Y", nil)
		if sx ~= nil and sy ~= nil and sx >= 0 and sy >= 0 then
			UI.Anchor(win, "topleft", "Root", "topleft", sx, sy)
			restoredPos = true
		end
	end
	if not restoredPos then
		local sw = Bar.GetScreenResolution()
		local defX = (sw >= 1600) and math.max(12, math.floor((sw - 1046) * 0.5)) or 12
		UI.Anchor(win, "topleft", "Root", "topleft", defX, 0)
	end

	-- Clean up any legacy flat widgets if hot-reloading from an older build
	for _, legacyChild in ipairs({ "Brand", "Metrics", "BtnAFK", "BtnLang" }) do
		if DoesWindowNameExist(win .. legacyChild) then
			DestroyWindow(win .. legacyChild)
		end
	end

	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true

	-- Create all 22 pooled Icon+Text Pill Buttons once (zero CreateWindow/DestroyWindow when toggling!)
	for _, def in ipairs(Bar.ItemDefs) do
		local btnName = win .. def.btnSuffix
		local itemId  = def.id

		if DoesWindowNameExist(btnName) then
			DestroyWindow(btnName)
		end
		local hovBg  = (itemId == "logout" or itemId == "instant_logout") and C.logoutBg  or C.hoverBg
		local hovBdr = (itemId == "logout" or itemId == "instant_logout") and C.logoutBdr or C.hoverBdr
		UI.CreateIconTextButton(win, btnName, {
			icon            = def.icon,
			text            = isEn and def.enLabel or def.label,
			x               = Bar.CAP_PAD_X,
			y               = Bar.BTN_Y,
			width           = isEn and (def.enWidth or def.width) or def.width,
			height          = Bar.BTN_H,
			iconSize        = Bar.ICON_SIZE,
			iconSourceSize  = 64,
			iconOnly        = Bar.IconOnlyMode,
			autoShrinkFont  = true,
			minFontScale    = 0.64,
			seamlessDock    = true,
			noStripe        = true,
			darkFantasyPill = false,
			hoverBg         = hovBg,
			hoverBorder     = hovBdr,
			style           = def.style,
			tooltip         = string.format("【%s】\n%s", def.title, def.desc),
			onClick         = function() Bar.ExecuteItemClick(itemId) end,
			onRClick        = function() Bar.ExecuteItemRightClick(itemId) end,
		})
	end

	-- Layout active buttons & enforce screen-responsive width cap (BUG-373)
	Bar.LayoutButtons()
	WindowSetShowing(win, Bar.IsBarVisible)

	-- Initialize Viewport Panel & Restore Saved Viewport Preset
	Bar.InitViewportPanel()

	-- Register 500ms SlowTick for live FPS / Memory & Screen-Clamp checks
	if Artemis.Scheduler then
		Artemis.Scheduler.Register("ControlBarMetrics", "slow", Bar.UpdateMetrics)
	end

	Bar.UpdateInboxVisual()
	Bar.UpdateObjHandleVisual()
	if Artemis.Debug then
		Bar.OnErrorLogged(Artemis.Debug.ErrorCount or 0)
	end
	Bar.UpdateMetrics()
end

function Bar.GetEffectiveMaxBarWidth()
	local _, _, _, _, logicalSW = Bar.GetViewportRectLogical()
	return math.max(960, math.min(1880, logicalSW - 40))
end

function Bar.LayoutButtons()
	local win = Bar.WindowName
	local UI  = Artemis.UI
	if not DoesWindowNameExist(win) or not UI then
		return
	end

	local activeDefs = {}
	for _, def in ipairs(Bar.ItemDefs) do
		local btnName = win .. def.btnSuffix
		if Bar.ItemEnabled[def.id] then
			activeDefs[#activeDefs + 1] = def
		elseif DoesWindowNameExist(btnName) then
			WindowSetShowing(btnName, false)
		end
	end
	if #activeDefs == 0 then
		activeDefs[1] = Bar.ItemDefs[1]
		Bar.ItemEnabled[activeDefs[1].id] = true
	end

	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local useIconOnly = (Bar.IconOnlyMode == true)
	local maxBarW = Bar.GetEffectiveMaxBarWidth()
	local nActive = #activeDefs
	local padX = Bar.CAP_PAD_X
	local gap  = Bar.BTN_GAP
	local iconSz = Bar.ICON_SIZE
	local iconGap = 5
	local iconPadLeft = 7
	local btnFontScale = 0.84
	local forceIconOnly = false
	local natWidths = {}

	local sumBtnW = 0
	for i = 1, nActive do
		local d = activeDefs[i]
		local nw = useIconOnly and d.compactW or (isEn and (d.enWidth or d.width) or d.width)
		natWidths[i] = nw
		sumBtnW = sumBtnW + nw
	end
	local naturalTotalW = padX * 2 + sumBtnW + math.max(0, nActive - 1) * gap

	-- BUG-373: 3-stage smart compression only when exceeding screen-responsive maxBarW
	local compWidths = nil
	if naturalTotalW > maxBarW then
		-- Stage 1: Compress outer padding & inter-button gap first (zero icon/font shrink)
		padX = 5
		gap  = 3
		iconGap = 3
		iconPadLeft = 4
		local stage1TotalW = padX * 2 + sumBtnW + math.max(0, nActive - 1) * gap
		if stage1TotalW > maxBarW then
			local availBtnBudget = math.max(nActive * 26, maxBarW - (padX * 2) - math.max(0, nActive - 1) * gap)
			if useIconOnly then
				local sc = availBtnBudget / math.max(1, sumBtnW)
				compWidths = {}
				for i = 1, nActive do
					compWidths[i] = math.max(26, math.floor(natWidths[i] * sc + 0.5))
				end
			else
				-- Stage 2: Shrink icon slightly & scale only text-net width proportionally, keeping fontScale synced
				local fixedStd = 4 + Bar.ICON_SIZE + 5 + 4 -- 33px standard non-text overhead
				local sumTextW = 0
				for i = 1, nActive do
					sumTextW = sumTextW + math.max(16, natWidths[i] - fixedStd)
				end
				iconSz = 18
				local fixedPerBtn = 4 + iconSz + iconGap + 4
				local availTextBudget = availBtnBudget - (fixedPerBtn * nActive)
				local textScale = availTextBudget / math.max(1, sumTextW)
				if textScale < 0.82 then
					iconSz = 16
					fixedPerBtn = 4 + iconSz + iconGap + 4
					availTextBudget = availBtnBudget - (fixedPerBtn * nActive)
					textScale = availTextBudget / math.max(1, sumTextW)
				end

				if textScale < 0.72 then
					-- Stage 3: Physical space limit -> clean fallback to icon-only pills
					forceIconOnly = true
					iconSz = Bar.ICON_SIZE
					local sumComp = 0
					for i = 1, nActive do
						sumComp = sumComp + activeDefs[i].compactW
					end
					local sc = (sumComp > availBtnBudget) and (availBtnBudget / math.max(1, sumComp)) or 1.0
					compWidths = {}
					for i = 1, nActive do
						compWidths[i] = math.max(26, math.floor(activeDefs[i].compactW * sc + 0.5))
					end
				else
					textScale = math.min(1.0, textScale)
					btnFontScale = math.max(0.66, math.min(0.84, math.floor(0.84 * textScale * 100) / 100))
					compWidths = {}
					for i = 1, nActive do
						local tw = math.max(16, natWidths[i] - fixedStd)
						compWidths[i] = math.max(40, math.floor(fixedPerBtn + tw * textScale + 0.5))
					end
				end
			end
		end
	end

	local curX = padX
	local sepCol = Bar.DARK_CHROME.sep
	for i = 1, nActive do
		local d = activeDefs[i]
		local btnName = win .. d.btnSuffix
		local bw = compWidths and compWidths[i] or natWidths[i]
		local effectiveIconOnly = useIconOnly or forceIconOnly or (bw < 40)

		if DoesWindowNameExist(btnName) then
			WindowSetShowing(btnName, true)
			WindowSetDimensions(btnName, bw, Bar.BTN_H)
			UI.Anchor(btnName, "topleft", win, "topleft", curX, Bar.BTN_Y)
			local meta = UI.Buttons and UI.Buttons[btnName]
			if meta then
				meta.width          = bw
				meta.height         = Bar.BTN_H
				meta.iconOnly       = effectiveIconOnly
				meta.iconSize       = effectiveIconOnly and Bar.ICON_SIZE or iconSz
				meta.iconPadLeft    = iconPadLeft
				meta.iconGap        = iconGap
				meta.fontScale      = btnFontScale
				meta.autoShrinkFont = true
				meta.minFontScale   = 0.64
				UI.PositionButtonLabel(btnName, meta)
			end
		end
		if i < nActive then
			local sepName = win .. "Sep" .. tostring(i)
			if not DoesWindowNameExist(sepName) then
				CreateWindowFromTemplate(sepName, "ArtemisSolidRectTemplate", win)
			end
			if DoesWindowNameExist(sepName) then
				WindowSetDimensions(sepName, 1, 16)
				UI.Anchor(sepName, "topleft", win, "topleft", curX + bw + math.floor(gap * 0.5), 8)
				WindowSetTintColor(sepName, sepCol.r, sepCol.g, sepCol.b)
				WindowSetAlpha(sepName, sepCol.a)
				WindowSetShowing(sepName, true)
			end
		end
		curX = curX + bw + ((i < nActive) and gap or 0)
	end
	for sepIdx = nActive, #Bar.ItemDefs do
		local sepName = win .. "Sep" .. tostring(sepIdx)
		if DoesWindowNameExist(sepName) then
			WindowSetShowing(sepName, false)
		end
	end

	local finalW = math.min(maxBarW, math.max(96, curX + padX))
	WindowSetDimensions(win, finalW, Bar.BAR_HEIGHT)

	local mode = Bar.GetDockMode()
	if mode == "top" or mode == "bottom" then
		Bar.ApplyDockPosition(false)
	elseif Artemis.ClampToScreen then
		Bar.ClampWindowToScreen(win)
	end
	Bar.UpdateInboxVisual()
end

----------------------------------------------------------------
-- 5. Live Metrics, Inbox Unread Badge & Debug Error Sync
----------------------------------------------------------------
function Bar.EnsureInboxBadge(btn)
	local borderName = btn .. "BadgeBorder"
	local bgName     = btn .. "BadgeBG"
	local txtName    = btn .. "BadgeText"
	local pScale     = (Artemis.UI and Artemis.UI.GetEffectiveParentScale and Artemis.UI.GetEffectiveParentScale(Bar.WindowName))
		or (InterfaceCore and InterfaceCore.scale) or 1.0
	local badgeScale = 0.72
	if not DoesWindowNameExist(borderName) then
		CreateWindowFromTemplate(borderName, "ArtemisLineTemplate", btn)
		WindowSetHandleInput(borderName, false)
		WindowSetLayer(borderName, Window.Layers.OVERLAY)
	end
	if not DoesWindowNameExist(bgName) then
		CreateWindowFromTemplate(bgName, "ArtemisLineTemplate", btn)
		WindowSetHandleInput(bgName, false)
		WindowSetLayer(bgName, Window.Layers.OVERLAY)
	end
	if not DoesWindowNameExist(txtName) then
		CreateWindowFromTemplate(txtName, "ArtemisLabelCenterTemplate", btn)
		WindowSetHandleInput(txtName, false)
		WindowSetLayer(txtName, Window.Layers.OVERLAY)
		-- BUG-366: Use existing 11pt font (10pt is undefined in Fonts.xml and fell back to oversized default font)
		LabelSetFont(txtName, "UO_Chat_UMEGOTHIC_11pt", WindowUtils.FONT_DEFAULT_TEXT_LINESPACING)
	end
	WindowSetScale(borderName, pScale)
	WindowSetScale(bgName, pScale)
	WindowSetScale(txtName, badgeScale * pScale)
	return borderName, bgName, txtName, badgeScale
end

function Bar.PulseInboxBadge()
	if not Bar.IsBarVisible or not Bar.ItemEnabled["inbox"] then
		return
	end
	if (Bar._InboxUnreadCount or 0) <= 0 then
		return
	end
	local btn = Bar.WindowName .. "BtnInbox"
	if not DoesWindowNameExist(btn) then
		return
	end
	Bar._InboxPulsePhase = not Bar._InboxPulsePhase
	local borderAlpha = Bar._InboxPulsePhase and 1.00 or 0.62
	local badgeBorder = btn .. "BadgeBorder"
	if DoesWindowNameExist(badgeBorder) and WindowGetShowing(badgeBorder) then
		WindowSetAlpha(badgeBorder, borderAlpha)
	end
	local btnBorder = btn .. "Border"
	if DoesWindowNameExist(btnBorder) then
		WindowSetAlpha(btnBorder, borderAlpha)
	end
end

-- [BUG-397] Red chat warning emitter, 2-stage VA state machine (30MB hysteresis) & zero-GC on-demand red blink
local VA_BLINK_HOVER_BG_S1  = { r = 175, g = 34,  b = 46,  a = 0.88 }
local VA_BLINK_HOVER_BDR_S1 = { r = 255, g = 132, b = 140, a = 0.98 }
local VA_BLINK_HOVER_BG_S2  = { r = 225, g = 26,  b = 44,  a = 0.95 }
local VA_BLINK_HOVER_BDR_S2 = { r = 255, g = 196, b = 200, a = 1.00 }
local VA_LABEL_S1           = { r = 255, g = 232, b = 236 }
local VA_LABEL_S2           = { r = 255, g = 255, b = 255 }

local function EmitVaRedChatWarning(msgText)
	local W = (Artemis and Artemis.W) or towstring
	local msgW = W(msgText)
	if ChatWindow and ChatWindow.AddWarningMessage then
		pcall(ChatWindow.AddWarningMessage, msgW)
	elseif ChatWindow and ChatWindow.AddSkillChangeMessage then
		pcall(ChatWindow.AddSkillChangeMessage, msgW, false)
	elseif PrintWStringToChatWindow and SystemData and SystemData.ChatLogFilters then
		pcall(PrintWStringToChatWindow, msgW, SystemData.ChatLogFilters.SYSTEM)
	elseif TextLogAddEntry then
		pcall(TextLogAddEntry, "Chat", 202, msgW)
	end
end

function Bar.PollVaTelemetry(forcePoll)
	local SI = Artemis and Artemis.SystemInfo
	local nowT = (Artemis.Scheduler and tonumber(Artemis.Scheduler.TotalTime)) or (os and os.clock and os.clock()) or 0
	local vaVisible = (Bar.IsBarVisible == true) and (Bar.ItemEnabled["va"] == true)
	local interval = vaVisible and (Bar.VA_POLL_INTERVAL_SEC or 2.5) or (Bar.VA_HIDDEN_POLL_INTERVAL_SEC or 5.0)

	if SI and SI.ReadTelemetryStore then
		local needPoll = (forcePoll == true) or ((nowT - (Bar._LastVaPollTime or -999)) >= interval)
		local siRecent = (SI._LastTeleReadTime ~= nil) and ((nowT - SI._LastTeleReadTime) < 2.0)
		if needPoll and not siRecent then
			Bar._LastVaPollTime  = nowT
			SI._LastTeleReadTime = nowT
			pcall(SI.ReadTelemetryStore)
		elseif needPoll then
			Bar._LastVaPollTime  = nowT
		end
	end

	local isFresh = (SI ~= nil and SI.Telemetry ~= nil and SI.Telemetry.fresh == true)
	local ownProc = isFresh and SI.Telemetry.ownProc or nil
	local virtMB  = isFresh and math.floor((tonumber(ownProc and ownProc.virtMB) or 0) + 0.5) or 0
	return virtMB, isFresh, nowT
end

function Bar.EvaluateVaAlertState(virtMB, isFresh, nowT)
	virtMB = tonumber(virtMB) or 0
	nowT   = tonumber(nowT) or (Artemis.Scheduler and tonumber(Artemis.Scheduler.TotalTime)) or 0
	local prevStage = Bar._VaAlertStage or 0

	-- Stale / offline telemetry: drop visual alert to 0 but preserve cooldown timers so brief reconnects never spam
	if not isFresh or virtMB <= 0 then
		Bar._VaAlertStage = 0
		return 0
	end

	local warnMb  = Bar.VA_WARN_THRESHOLD_MB or 1850
	local critMb  = Bar.VA_CRIT_THRESHOLD_MB or 1900
	local warnRst = Bar.VA_WARN_RESET_MB or 1820
	local critRst = Bar.VA_CRIT_RESET_MB or 1870
	local warnCd  = Bar.VA_WARN_COOLDOWN_SEC or 300
	local critCd  = Bar.VA_CRIT_COOLDOWN_SEC or 120

	local nextStage = prevStage
	if virtMB >= critMb then
		nextStage = 2
	elseif prevStage >= 2 then
		if virtMB < warnRst then
			nextStage = 0
		elseif virtMB < critRst then
			nextStage = 1
		else
			nextStage = 2
		end
	elseif virtMB >= warnMb then
		nextStage = 1
	elseif prevStage == 1 then
		if virtMB < warnRst then
			nextStage = 0
		else
			nextStage = 1
		end
	else
		nextStage = 0
	end

	Bar._VaAlertStage = nextStage

	-- Reset stage notification flags ONLY on clean hysteresis exit
	if nextStage == 0 then
		Bar._VaStage1Notified = false
		Bar._VaStage2Notified = false
		return 0
	elseif nextStage == 1 then
		Bar._VaStage2Notified = false
	end

	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local pctInt = math.floor((virtMB / 2048.0) * 100.0 + 0.5)

	if nextStage >= 2 then
		local shouldEmit = (not Bar._VaStage2Notified) or ((nowT - (Bar._LastVaChatCritAt or -999)) >= critCd)
		if shouldEmit then
			Bar._VaStage2Notified = true
			Bar._VaStage1Notified = true -- Prevents duplicate Stage 1 notice when dropping 1900 -> 1899
			Bar._LastVaChatCritAt = nowT
			Bar._LastVaChatWarnAt = nowT
			local msg = isEn
				and string.format("[VA CRITICAL] Virtual memory exceeded %d / 2048 MB (%d%%)! Crash imminent near the 32-bit 2GB limit. Move to safety and restart the client immediately!", virtMB, pctInt)
				or  string.format("[VA危険] 仮想メモリ使用量が %d / 2048 MB (%d%%) を超過しました！32bit上限(2GB)直前のため強制終了の危険があります。直ちに安全な場所でクライアントを再起動してください！", virtMB, pctInt)
			EmitVaRedChatWarning(msg)
		end
	elseif nextStage == 1 then
		local shouldEmit = (not Bar._VaStage1Notified) or ((nowT - (Bar._LastVaChatWarnAt or -999)) >= warnCd)
		if shouldEmit then
			Bar._VaStage1Notified = true
			Bar._LastVaChatWarnAt = nowT
			local msg = isEn
				and string.format("[VA Warning] Virtual memory reached %d / 2048 MB (%d%%), approaching the 32-bit 2GB limit. Please plan a client restart soon.", virtMB, pctInt)
				or  string.format("[VA警告] 仮想メモリ使用量が %d / 2048 MB (%d%%) に達しました。32bit上限(2GB)が近づいています。キリが良いタイミングでクライアント再起動をおすすめします。", virtMB, pctInt)
			EmitVaRedChatWarning(msg)
		end
	end

	return nextStage
end

function Bar.StopVaBlink()
	if Bar._VaBlinkActive then
		Bar._VaBlinkActive = false
		if Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister then
			Artemis.Scheduler.Unregister("ControlBarVaBlink")
		end
	end
end

function Bar.TickVaBlink(dt, overrideNowT)
	local stage = Bar._VaAlertStage or 0
	if stage <= 0 or not Bar.IsBarVisible or not Bar.ItemEnabled["va"] then
		Bar.StopVaBlink()
		return
	end
	local vaBtn = Bar.WindowName .. "BtnVA"
	if not DoesWindowNameExist(vaBtn) then
		Bar.StopVaBlink()
		return
	end

	local nowT = tonumber(overrideNowT) or (Artemis.Scheduler and tonumber(Artemis.Scheduler.TotalTime)) or (os and os.clock and os.clock()) or 0
	-- Stage 1: 10Hz throttled (0.10s) for smooth 1.40s slow pulse; Stage 2: 20Hz (0.05s) for urgent 0.50s pulse
	if overrideNowT == nil and stage == 1 and (nowT - (Bar._VaBlinkLastDrawAt or -999)) < 0.095 then
		return
	end
	Bar._VaBlinkLastDrawAt = nowT

	local period  = (stage >= 2) and 0.50 or 1.40
	local elapsed = math.max(0, nowT - (Bar._VaBlinkStartAt or nowT))
	local p       = 0.5 - 0.5 * math.cos((2.0 * math.pi * elapsed) / period)

	local bg  = Bar._VaBlinkBg
	local bdr = Bar._VaBlinkBdr
	local icoR, icoG, icoB

	if stage >= 2 then
		bg.r  = math.floor(108 + (232 - 108) * p + 0.5)
		bg.g  = math.floor(12  + (24  - 12)  * p + 0.5)
		bg.b  = math.floor(22  + (44  - 22)  * p + 0.5)
		bg.a  = 0.58 + (0.96 - 0.58) * p
		bdr.r = math.floor(200 + (255 - 200) * p + 0.5)
		bdr.g = math.floor(40  + (168 - 40)  * p + 0.5)
		bdr.b = math.floor(56  + (174 - 56)  * p + 0.5)
		bdr.a = 0.72 + (1.00 - 0.72) * p
		icoR  = 255
		icoG  = math.floor(120 + (255 - 120) * p + 0.5)
		icoB  = math.floor(128 + (255 - 128) * p + 0.5)
	else
		bg.r  = math.floor(72  + (178 - 72)  * p + 0.5)
		bg.g  = math.floor(14  + (28  - 14)  * p + 0.5)
		bg.b  = math.floor(22  + (42  - 22)  * p + 0.5)
		bg.a  = 0.36 + (0.84 - 0.36) * p
		bdr.r = math.floor(160 + (255 - 160) * p + 0.5)
		bdr.g = math.floor(44  + (92  - 44)  * p + 0.5)
		bdr.b = math.floor(56  + (104 - 56)  * p + 0.5)
		bdr.a = 0.55 + (0.96 - 0.55) * p
		icoR  = 255
		icoG  = math.floor(190 + (108 - 190) * p + 0.5)
		icoB  = math.floor(194 + (116 - 194) * p + 0.5)
	end

	-- Sync button metadata so mouse-leave restores exact live blink surface without flicker
	local meta = Artemis.UI and Artemis.UI.Buttons and Artemis.UI.Buttons[vaBtn]
	if meta then
		meta.bg     = bg
		meta.border = bdr
	end

	local isHovered = (SystemData and SystemData.MouseOverWindow and SystemData.MouseOverWindow.name == vaBtn)
	if not isHovered then
		if DoesWindowNameExist(vaBtn .. "BG") then
			WindowSetTintColor(vaBtn .. "BG", bg.r, bg.g, bg.b)
			WindowSetAlpha(vaBtn .. "BG", bg.a)
		end
		if DoesWindowNameExist(vaBtn .. "Border") then
			WindowSetTintColor(vaBtn .. "Border", bdr.r, bdr.g, bdr.b)
			WindowSetAlpha(vaBtn .. "Border", bdr.a)
		end
	end
	if DoesWindowNameExist(vaBtn .. "Icon") then
		WindowSetTintColor(vaBtn .. "Icon", icoR, icoG, icoB)
	end
end

function Bar.StartVaBlink(nowT)
	if Bar._VaBlinkActive then
		return
	end
	Bar._VaBlinkActive     = true
	Bar._VaBlinkStartAt    = tonumber(nowT) or (Artemis.Scheduler and tonumber(Artemis.Scheduler.TotalTime)) or 0
	Bar._VaBlinkLastDrawAt = -999
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Register then
		Artemis.Scheduler.Register("ControlBarVaBlink", "fast", Bar.TickVaBlink)
	end
end

function Bar.UpdateVaButtonVisual(virtMB, isFresh, nowT)
	local win = Bar.WindowName
	if not Bar.IsBarVisible or not Bar.ItemEnabled["va"] then
		Bar.StopVaBlink()
		return
	end
	local vaBtn = win .. "BtnVA"
	if not DoesWindowNameExist(vaBtn) then
		Bar.StopVaBlink()
		return
	end

	local stage = Bar._VaAlertStage or 0
	local isEn  = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local C     = Bar.DARK_CHROME
	local cautionMb = Bar.VA_CAUTION_THRESHOLD_MB or 1800

	local txt, style, col, iconTint, stateDesc, hovBg, hovBdr
	if not isFresh or virtMB <= 0 then
		txt       = "VA:--"
		style     = "default"
		col       = C.vaOffline
		iconTint  = { r = 255, g = 255, b = 255 }
		stateDesc = isEn and "Launcher Offline" or "ランチャー未連携"
		hovBg     = C.hoverBg
		hovBdr    = C.hoverBdr
	elseif stage >= 2 then
		txt       = string.format("VA:%d", virtMB)
		style     = "danger"
		col       = VA_LABEL_S2
		iconTint  = { r = 255, g = 120, b = 128 }
		stateDesc = isEn and "CRITICAL: >= 1900 MB - Restart Immediately!" or "危険: 1900 MB 以上 - 直ちに再起動推奨！"
		hovBg     = VA_BLINK_HOVER_BG_S2
		hovBdr    = VA_BLINK_HOVER_BDR_S2
	elseif stage == 1 then
		txt       = string.format("VA:%d", virtMB)
		style     = "danger"
		col       = VA_LABEL_S1
		iconTint  = { r = 255, g = 148, b = 154 }
		stateDesc = isEn and "WARNING: >= 1850 MB - Plan Restart Soon" or "警告: 1850 MB 以上 - 再起動をおすすめ"
		hovBg     = VA_BLINK_HOVER_BG_S1
		hovBdr    = VA_BLINK_HOVER_BDR_S1
	elseif virtMB >= cautionMb then
		txt       = string.format("VA:%d", virtMB)
		style     = "default"
		col       = C.vaWarn
		iconTint  = { r = 255, g = 255, b = 255 }
		stateDesc = isEn and "Caution (1800 MB+)" or "注意 (1800 MB 以上)"
		hovBg     = C.hoverBg
		hovBdr    = C.hoverBdr
	else
		txt       = string.format("VA:%d", virtMB)
		style     = "default"
		col       = C.vaNormal
		iconTint  = { r = 255, g = 255, b = 255 }
		stateDesc = isEn and "Safe" or "安全"
		hovBg     = C.hoverBg
		hovBdr    = C.hoverBdr
	end

	local vaKey = style .. "|" .. tostring(stage) .. "|" .. txt .. "|" .. (isEn and "1" or "0")
	local changed = (Bar._LastVaKey ~= vaKey)
	if changed then
		Bar._LastVaKey = vaKey
		Artemis.UI.SetButtonStyle(vaBtn, style, txt)
		local meta = Artemis.UI.Buttons and Artemis.UI.Buttons[vaBtn]
		if meta then
			meta.textColor   = col
			meta.hoverBg     = hovBg
			meta.hoverBorder = hovBdr
		end
		if DoesWindowNameExist(vaBtn .. "Label") then
			LabelSetTextColor(vaBtn .. "Label", col.r, col.g, col.b)
		end
		if DoesWindowNameExist(vaBtn .. "Icon") then
			WindowSetTintColor(vaBtn .. "Icon", iconTint.r, iconTint.g, iconTint.b)
		end
		if meta then
			local pct = (isFresh and virtMB > 0) and ((virtMB / 2048.0) * 100.0) or 0.0
			if isEn then
				meta.tooltip = string.format(
					"[32-bit VA Memory Monitor]\nCurrent VA: %s  |  Status: %s\n- Left-Click: Open System Info / 2GB Monitor\n- Right-Click: Memory Diagnostics / GC Menu",
					(isFresh and virtMB > 0) and string.format("%d / 2048 MB (%.1f%%)", virtMB, pct) or "-- / 2048 MB",
					stateDesc
				)
			else
				meta.tooltip = string.format(
					"【32bit 仮想アドレス(VA)監視】\n現在 VA: %s  |  状態: %s\n・左クリック: PC情報・2GB監視ガンプを開閉\n・右クリック: メモリ診断・GCメニュー",
					(isFresh and virtMB > 0) and string.format("%d / 2048 MB (%.1f%%)", virtMB, pct) or "-- / 2048 MB",
					stateDesc
				)
			end
		end
	end

	if stage >= 1 then
		Bar.StartVaBlink(nowT)
		if changed then
			Bar.TickVaBlink(0, nowT)
		end
	else
		Bar.StopVaBlink()
	end
end

function Bar.UpdateVaMetric(forcePoll)
	local virtMB, isFresh, nowT = Bar.PollVaTelemetry(forcePoll)
	Bar.EvaluateVaAlertState(virtMB, isFresh, nowT)
	Bar.UpdateVaButtonVisual(virtMB, isFresh, nowT)
end

function Bar.UpdateMetrics()
	local win = Bar.WindowName
	if not DoesWindowNameExist(win) then
		return
	end

	local sw, sh = Bar.GetScreenResolution()
	if Bar.LastScreenW ~= sw or Bar.LastScreenH ~= sh then
		Bar.LastScreenW = sw
		Bar.LastScreenH = sh
		Bar.LayoutButtons()
		if Bar.CurrentPresetId and Bar.CurrentPresetId ~= "full" then
			Bar.ApplyViewportPreset(Bar.CurrentPresetId, Bar.CurrentAnchorId, false)
		elseif DoesWindowNameExist(Bar.ViewportPanelName) and WindowGetShowing(Bar.ViewportPanelName) then
			Bar.RefreshViewportPanelUI()
		end
		if Artemis.UILock then
			Bar.RestoreAllWindowPositions()
		end
		if Artemis.ClampToScreen then
			Bar.ClampAllWindowsToScreen()
			Bar._ClampFallbackAccum = 0
		end
	elseif Artemis.ClampToScreen then
		-- BUG-573: Replace 500ms unconditional full-window scan with 10s low-frequency safety fallback
		-- (resolution changes, drag-end, and setting toggle still clamp immediately)
		Bar._ClampFallbackAccum = (Bar._ClampFallbackAccum or 0) + 0.5
		if Bar._ClampFallbackAccum >= 10.0 then
			Bar._ClampFallbackAccum = 0
			Bar.ClampAllWindowsToScreen()
		end
	end

	-- [BUG-051] Pulse unread inbox badge even when Tacho is disabled
	Bar.PulseInboxBadge()

	-- [BUG-222 / BUG-397] Independent 2.5s-throttled VA monitor & 2-stage red chat alert (runs even when bar or VA item is hidden)
	Bar.UpdateVaMetric(false)

	-- 0.00ms skip when ControlBar itself is hidden
	if not Bar.IsBarVisible then
		return
	end

	if not Bar.ItemEnabled["tacho"] then
		return
	end

	local tachoBtn = win .. "BtnTachoIcon"
	if not DoesWindowNameExist(tachoBtn) then
		return
	end

	local fps = (Artemis.Scheduler and Artemis.Scheduler.CurrentFPS) or 60
	local diag = (Artemis.DataStore and Artemis.DataStore.GetDiagnostics()) or {}
	local cacheObj = (diag.transientObjectInfo ~= nil) and diag.transientObjectInfo or (diag.objectInfo or 0)
	local totalWD = (diag.mobileStatus or 0) + (diag.mobileNames or 0) + cacheObj

	local highWD = (totalWD > 125)
	local st = "default"
	local txt = string.format("%dfps", fps)
	local stateKey = st .. "|" .. txt .. "|" .. tostring(totalWD)

	if Bar._LastMetricsKey == stateKey then
		return
	end
	Bar._LastMetricsKey = stateKey

	Artemis.UI.SetButtonStyle(tachoBtn, st, txt)
	local fpsCol = highWD and Bar.DARK_CHROME.fpsWarn or Bar.DARK_CHROME.fpsNormal
	if Artemis.UI.Buttons and Artemis.UI.Buttons[tachoBtn] then
		Artemis.UI.Buttons[tachoBtn].textColor = fpsCol
	end
	if DoesWindowNameExist(tachoBtn .. "Label") then
		LabelSetTextColor(tachoBtn .. "Label", fpsCol.r, fpsCol.g, fpsCol.b)
	end
	if Artemis.UI.Buttons and Artemis.UI.Buttons[tachoBtn] then
		Artemis.UI.Buttons[tachoBtn].tooltip = string.format(
			"【システム監視メーター】\n現在 FPS: %d  |  WindowData 登録数: %d%s\n・左クリック: 3Dタコメーター監視ガンプを開閉\n・右クリック: 監視計器の追加・配置設定メニュー",
			fps,
			totalWD,
			highWD and " (高負荷注意)" or " (健全)"
		)
	end
end

function Bar.UpdateInboxVisual()
	local win = Bar.WindowName
	local btn = win .. "BtnInbox"
	if not DoesWindowNameExist(btn) or not Artemis.UI then
		return
	end
	local MC = Artemis.MessageConsole
	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local W = (Artemis and Artemis.W) or StringToWString
	if not MC or not MC.GetCounts then
		Bar._InboxUnreadCount = 0
		Bar._InboxUnreadGM = 0
		Artemis.UI.SetButtonStyle(btn, "default", isEn and "Inbox" or "通知")
		return
	end

	local total, gmCount, aucCount, unreadTotal, unreadGM = MC.GetCounts()
	unreadTotal = tonumber(unreadTotal) or 0
	unreadGM    = tonumber(unreadGM) or 0
	Bar._InboxUnreadCount = unreadTotal
	Bar._InboxUnreadGM    = unreadGM
	local isOpen = DoesWindowNameExist(MC.WindowName) and WindowGetShowing(MC.WindowName)

	local st = "default"
	local labelStr = isEn and "Inbox" or "通知"
	local countStr = (unreadTotal > 99) and "99+" or tostring(unreadTotal)
	if unreadGM > 0 then
		local gmCountStr = (unreadGM > 99) and "99+" or tostring(unreadGM)
		st = "urgent"
		labelStr = "GM " .. gmCountStr
	elseif unreadTotal > 0 then
		st = "warning"
		labelStr = (isEn and "Inb " or "通知 ") .. countStr
	elseif isOpen then
		st = "active"
		labelStr = isEn and "Inbox" or "通知"
	end

	Artemis.UI.SetButtonStyle(btn, st, labelStr)

	-- [BUG-051 / BUG-366] Separate roles cleanly:
	--   * Text+Icon mode: count is shown directly inside button label (zero corner badge overlap)
	--   * Icon-only mode: compact crimson pill badge on top-right of icon with scale-compensated 11pt label
	local borderName, bgName, txtName, badgeScale = Bar.EnsureInboxBadge(btn)
	if Bar.IconOnlyMode and (unreadTotal > 0 or unreadGM > 0) then
		local badgeStr, bw
		if unreadGM > 0 then
			badgeStr = "GM"
			bw = 22
		elseif unreadTotal > 99 then
			badgeStr = "99+"
			bw = 25
		elseif unreadTotal >= 10 then
			badgeStr = tostring(unreadTotal)
			bw = 19
		else
			badgeStr = tostring(unreadTotal)
			bw = 14
		end
		local bh = 13
		local sc = tonumber(badgeScale) or 0.72
		local anchorTarget = DoesWindowNameExist(btn .. "Icon") and (btn .. "Icon") or btn
		local offX = (anchorTarget == btn) and -1 or 4
		local offY = (anchorTarget == btn) and 1 or -3

		WindowSetDimensions(borderName, bw, bh)
		WindowClearAnchors(borderName)
		WindowAddAnchor(borderName, "topright", anchorTarget, "topright", offX, offY)

		WindowSetDimensions(bgName, bw - 2, bh - 2)
		WindowClearAnchors(bgName)
		WindowAddAnchor(bgName, "center", borderName, "center", 0, 0)

		WindowSetDimensions(txtName, math.ceil((bw + 2) / sc), math.ceil((bh + 2) / sc))
		WindowClearAnchors(txtName)
		WindowAddAnchor(txtName, "center", borderName, "center", 0, 0)

		if unreadGM > 0 then
			WindowSetTintColor(borderName, 255, 216, 228)
			WindowSetTintColor(bgName, 226, 18, 68)
		else
			WindowSetTintColor(borderName, 255, 228, 188)
			WindowSetTintColor(bgName, 228, 42, 42)
		end
		WindowSetAlpha(borderName, 1.0)
		WindowSetAlpha(bgName, 0.98)
		LabelSetTextColor(txtName, 255, 255, 255)
		LabelSetText(txtName, W(badgeStr))

		WindowSetShowing(borderName, true)
		WindowSetShowing(bgName, true)
		WindowSetShowing(txtName, true)
	else
		WindowSetShowing(borderName, false)
		WindowSetShowing(bgName, false)
		WindowSetShowing(txtName, false)
	end

	if Artemis.UI.Buttons and Artemis.UI.Buttons[btn] then
		if isEn then
			Artemis.UI.Buttons[btn].tooltip = string.format(
				"[Message Inbox Console]\nUnread: %d  (History: %d total / GM %d / Auction & Sales %d)\n- Left-click: Toggle Inbox Console (marks read)\n- Right-click: Quick tab / Mark all read / Test notification",
				unreadTotal, total, gmCount, aucCount
			)
		else
			Artemis.UI.Buttons[btn].tooltip = string.format(
				"【メッセージ受付コンソール】\n未読: %d 件  (保存履歴: 全 %d 件 / GM %d 件 / オークション・販売 %d 件)\n・左クリック: 受信コンソールを開閉（開くと既読化）\n・右クリック: タブ直接表示・既読化・テスト受信メニュー",
				unreadTotal, total, gmCount, aucCount
			)
		end
	end
end

function Bar.OnTachoToggleClick()
	if Artemis.SystemMonitor and Artemis.SystemMonitor.ToggleWindow then
		Artemis.SystemMonitor.ToggleWindow()
		Bar._LastMetricsKey = nil
		Bar.UpdateMetrics()
	end
end

function Bar.OnTachoMenuClick()
	if Artemis.SystemMonitor and Artemis.SystemMonitor.OpenContextMenu then
		Artemis.SystemMonitor.OpenContextMenu()
	end
end

function Bar.OnErrorLogged(errCount)
	local win = Bar.WindowName
	local btn = win .. "BtnConsole"
	if not DoesWindowNameExist(btn) or not Artemis.UI then
		return
	end
	if errCount and errCount > 0 then
		Artemis.UI.SetButtonStyle(btn, "danger", string.format("Err(%d)", errCount))
	else
		local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
		Artemis.UI.SetButtonStyle(btn, "default", isEn and "Debug" or "デバッグ")
	end
end

function Bar.UpdateObjHandleVisual()
	local win = Bar.WindowName
	local btn = win .. "BtnObjHandle"
	if not DoesWindowNameExist(btn) or not Artemis.UI then
		return
	end
	local oh = ObjectHandleWindow
	local pinned = (oh and oh.Pinned == true) or false
	local active = (oh and oh.Active == true) or false
	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true

	local flt = (SystemData and SystemData.Settings and SystemData.Settings.ObjectHandleFilter) or {}
	local cur = (SystemData and SystemData.Settings and SystemData.Settings.GameOptions and tonumber(SystemData.Settings.GameOptions.objectHandleFilter)) or 0
	if oh and oh.ItemsOnly then
		cur = (flt.eItemsOnlyFilter ~= nil) and flt.eItemsOnlyFilter or 5
	end
	local fCorpse  = (flt.eCorpseFilter ~= nil)    and flt.eCorpseFilter    or 1
	local fNPC     = (flt.eNPCFilter ~= nil)       and flt.eNPCFilter       or 2
	local fVendor  = (flt.eNPCVendorFilter ~= nil) and flt.eNPCVendorFilter or 3
	local fMobile  = (flt.eMobileFilter ~= nil)    and flt.eMobileFilter    or 4
	local fItems   = (flt.eItemsOnlyFilter ~= nil) and flt.eItemsOnlyFilter or 5
	local isContOnly = (oh and oh.ContainersOnly == true) or false

	local filterKey, filterLabelJp, filterLabelEn
	if isContOnly then
		filterKey, filterLabelJp, filterLabelEn = "box", "箱のみ", "Containers Only"
	elseif cur == fCorpse then
		filterKey, filterLabelJp, filterLabelEn = "corpse", "死体", "Corpses"
	elseif cur == fNPC then
		filterKey, filterLabelJp, filterLabelEn = "npc", "NPC", "NPC"
	elseif cur == fVendor then
		filterKey, filterLabelJp, filterLabelEn = "vendor", "ベンダー", "Vendors"
	elseif cur == fMobile then
		filterKey, filterLabelJp, filterLabelEn = "mobile", "モバイル", "Mobiles"
	elseif cur == fItems then
		filterKey, filterLabelJp, filterLabelEn = "items", "アイテム", "Items"
	else
		filterKey, filterLabelJp, filterLabelEn = "all", "すべて", "All"
	end

	local key = (pinned and "1" or "0") .. "|" .. (active and "1" or "0") .. "|" .. filterKey .. "|" .. (isEn and "1" or "0")
	if Bar._LastObjHandleKey == key then
		return
	end
	Bar._LastObjHandleKey = key

	local style = pinned and "success" or (active and "active" or "default")
	local label = isEn and (pinned and "Handles*" or "Handles") or (pinned and "ハンドル●" or "ハンドル")
	Artemis.UI.SetButtonStyle(btn, style, label)

	if Artemis.UI.Buttons and Artemis.UI.Buttons[btn] then
		if isEn then
			local stStr = pinned and "PINNED (ON)" or (active and "ACTIVE (Holding Ctrl+Shift)" or "OFF")
			Artemis.UI.Buttons[btn].tooltip = string.format(
				"[Object Handles (Pin Toggle)]\nState: %s  |  Filter: %s\n- Left-click: Toggle pin ON/OFF (press Ctrl+Shift once if none cached)\n- Right-click: Filter & quick settings menu",
				stStr, filterLabelEn
			)
		else
			local stStr = pinned and "固定 ON" or (active and "表示中 (Ctrl+Shift 押下中)" or "OFF")
			Artemis.UI.Buttons[btn].tooltip = string.format(
				"【オブジェクトハンドル (固定トグル)】\n状態: %s  ｜  対象フィルタ: %s\n・左クリック: ハンドル固定表示を ON / OFF 切替（初回未取得時は Ctrl+Shift を1回押して取得）\n・右クリック: 対象フィルタ・透明度・詳細設定メニュー",
				stStr, filterLabelJp
			)
		end
	end
end

function Bar.RefreshLanguageUI()
	local win = Bar.WindowName
	if not DoesWindowNameExist(win) or not Artemis.UI then
		return
	end
	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	for _, def in ipairs(Bar.ItemDefs) do
		if def.id ~= "tacho" and def.id ~= "va" and def.id ~= "inbox" and def.id ~= "debug" and def.id ~= "logout" and def.id ~= "fun" and def.id ~= "agent" and def.id ~= "objhandle" then
			local btn = win .. def.btnSuffix
			if DoesWindowNameExist(btn) then
				Artemis.UI.SetButtonStyle(btn, def.style, isEn and def.enLabel or def.label)
			end
		end
	end
	Bar._LastVaKey = nil
	Bar._LastObjHandleKey = nil
	Bar.UpdateVaMetric(false)
	Bar.UpdateInboxVisual()
	Bar.UpdateObjHandleVisual()
	if Artemis.Entertainment and Artemis.Entertainment.UpdateControlBarVisual then
		Artemis.Entertainment.UpdateControlBarVisual()
	end
	if Artemis.Agents and Artemis.Agents.UpdateControlBarVisual then
		Artemis.Agents.UpdateControlBarVisual()
	end
	if Artemis.SmartLogout and Artemis.SmartLogout.UpdateControlBarButton then
		Artemis.SmartLogout._LastBarKey = nil
		Artemis.SmartLogout.UpdateControlBarButton()
	end
	Bar.LayoutButtons()
	Bar.RefreshCustomPanel()
end

----------------------------------------------------------------
-- 6. Quick-Launcher & Per-Button Customizer Popup Panel
----------------------------------------------------------------
function Bar.EnsureCustomPanelCreated()
	local cWin = Bar.CustomPanelName
	if DoesWindowNameExist(cWin) then
		return true
	end
	local UI = Artemis.UI
	if not UI then return false end

	local winW = 544
	local totalRows = math.ceil(#Bar.ItemDefs / 2)
	local winH = 92 + (totalRows * 38) + 12

	UI.CreateWindow({
		name    = cWin,
		width   = winW,
		height  = winH,
		point   = "top",
		x       = 0,
		y       = 54,
		visible = false,
		movable = true,
		savePos = true,
		bg      = { r = 12, g = 16, b = 26, a = 0.96 },
		border  = { r = 196, g = 164, b = 94, a = 0.96 },
		accent  = { r = 236, g = 198, b = 108, a = 1.00 },
	})

	UI.CreateLabel(cWin, cWin .. "Title", {
		text      = "アルテミス全機能ランチャー ＆ バー表示カスタマイズ",
		x         = 14,
		y         = 10,
		width     = 396,
		height    = 20,
		font      = "UO_Chat_UMEGOTHIC_13pt",
		fontScale = 0.92,
		color     = { r = 246, g = 232, b = 192 },
	})

	UI.CreateButton(cWin, cWin .. "BtnClose", {
		text      = "X",
		x         = 506,
		y         = 7,
		width     = 26,
		height    = 24,
		font      = "UO_Chat_UMEGOTHIC_11pt",
		fontScale = 0.92,
		style     = "danger",
		tooltip   = "ウィンドウを閉じます",
		onClick   = function() WindowSetShowing(cWin, false) end,
	})

	-- Top Controls Row: Bar Visibility, Style Mode, Reset Defaults, Width Meter
	UI.CreateButton(cWin, cWin .. "BtnVis", {
		text      = "バー表示: ON",
		x         = 14,
		y         = 38,
		width     = 118,
		height    = 25,
		font      = "UO_Chat_UMEGOTHIC_11pt",
		fontScale = 0.90,
		style     = "success",
		tooltip   = "上部コントロールバー全体の表示 / 非表示を切り替えます（非表示後もESCメインメニューやユーザー設定からいつでも再表示できます）",
		onClick   = function() Bar.SetBarVisible(not Bar.GetBarVisible(), true) end,
	})

	UI.CreateButton(cWin, cWin .. "BtnMode", {
		text      = "文字＋アイコン",
		x         = 138,
		y         = 38,
		width     = 126,
		height    = 25,
		font      = "UO_Chat_UMEGOTHIC_11pt",
		fontScale = 0.90,
		style     = "primary",
		tooltip   = "ボタンの見た目を『アイコン＋文字（標準）』と『アイコンのみ（超省スペース）』の間で切り替えます",
		onClick   = function() Bar.SetIconOnlyMode(not Bar.GetIconOnlyMode(), true) end,
	})

	UI.CreateButton(cWin, cWin .. "BtnReset", {
		text      = "標準11項目に戻す",
		x         = 270,
		y         = 38,
		width     = 120,
		height    = 25,
		font      = "UO_Chat_UMEGOTHIC_11pt",
		fontScale = 0.84,
		style     = "default",
		tooltip   = "初期おすすめの標準11項目（メニュー / PD / ステータス / スキル / マップ / ギルド / パレット / ハンドル / VA / 通知 / ログアウト）へ戻します",
		onClick   = function() Bar.ResetItemsToDefault() end,
	})

	UI.CreateLabel(cWin, cWin .. "WidthInfo", {
		text      = "横幅: --- / 1000 px",
		x         = 396,
		y         = 43,
		width     = 136,
		height    = 18,
		align     = "right",
		font      = "UO_Chat_UMEGOTHIC_11pt",
		fontScale = 0.90,
		color     = { r = 186, g = 212, b = 240 },
	})

	UI.CreateLabel(cWin, cWin .. "SubHint", {
		text      = "※左側のボタンで各機能を直接起動、右側の [ON/OFF] で上部バーへの常設表示を切り替えられます",
		x         = 14,
		y         = 69,
		width     = 516,
		height    = 18,
		font      = "UO_Chat_UMEGOTHIC_11pt",
		fontScale = 0.88,
		color     = { r = 160, g = 176, b = 200 },
	})

	-- 2-Column Grid of all 22 items (11 rows x 2 cols)
	for idx, def in ipairs(Bar.ItemDefs) do
		local col = (idx - 1) % 2
		local row = math.floor((idx - 1) / 2)
		local gx  = 14 + col * 262
		local gy  = 92 + row * 38
		local itemId = def.id

		-- Launch Pill Button (Icon + Title)
		UI.CreateIconTextButton(cWin, cWin .. "Launch_" .. itemId, {
			icon            = def.icon,
			text            = def.title,
			align           = "left",
			x               = gx,
			y               = gy,
			width           = 190,
			height          = 30,
			iconSize        = 18,
			darkFantasyPill = true,
			style           = "default",
			tooltip         = string.format("クリックで『%s』を今すぐ開きます\n%s", def.title, def.desc),
			onClick         = function()
				if itemId == "crest" then
					return
				end
				Bar.ExecuteItemClick(itemId)
			end,
		})

		-- Bar Show/Hide Toggle Button
		UI.CreateButton(cWin, cWin .. "Pin_" .. itemId, {
			text      = "表示: ON",
			x         = gx + 194,
			y         = gy + 2,
			width     = 60,
			height    = 26,
			font      = "UO_Chat_UMEGOTHIC_10pt",
			fontScale = 0.92,
			style     = "success",
			tooltip   = string.format("『%s』ボタンを上部コントロールバーに表示するかどうかを切り替えます", def.title),
			onClick   = function()
				Bar.SetItemShown(itemId, not Bar.IsItemShown(itemId), true)
			end,
		})
	end

	return true
end

function Bar.RefreshCustomPanel()
	local cWin = Bar.CustomPanelName
	if not DoesWindowNameExist(cWin) or not Artemis.UI then
		return
	end
	local UI = Artemis.UI

	if Bar.IsBarVisible then
		UI.SetButtonStyle(cWin .. "BtnVis", "success", "バー表示: ON")
	else
		UI.SetButtonStyle(cWin .. "BtnVis", "default", "バー表示: OFF")
	end

	if Bar.IconOnlyMode then
		UI.SetButtonStyle(cWin .. "BtnMode", "active", "アイコンのみ")
	else
		UI.SetButtonStyle(cWin .. "BtnMode", "primary", "文字＋アイコン")
	end

	UI.SetText(
		cWin .. "WidthInfo",
		string.format("横幅: %d / %d px", Bar.GetCurrentBarWidth(), Bar.GetEffectiveMaxBarWidth()),
		{ r = 216, g = 228, b = 248 }
	)

	for _, def in ipairs(Bar.ItemDefs) do
		local pinBtn = cWin .. "Pin_" .. def.id
		if DoesWindowNameExist(pinBtn) then
			local on = Bar.IsItemShown(def.id)
			UI.SetButtonStyle(pinBtn, on and "success" or "default", on and "表示:ON" or "OFF")
		end
	end
end

function Bar.OpenCustomPanel()
	if DoesWindowNameExist(Bar.CustomPanelName) then
		WindowSetShowing(Bar.CustomPanelName, false)
	end
	if Artemis.SettingsMenu and Artemis.SettingsMenu.OpenCategory then
		Artemis.SettingsMenu.OpenCategory("BarMonitor", "controlbar")
		return
	end
	if not Bar.EnsureCustomPanelCreated() then
		return
	end
	WindowSetShowing(Bar.CustomPanelName, true)
	Bar.RefreshCustomPanel()
	if Artemis.ClampToScreen then
		Bar.ClampWindowToScreen(Bar.CustomPanelName)
	end
end

function Bar.ToggleCustomPanel()
	if DoesWindowNameExist(Bar.CustomPanelName) then
		WindowSetShowing(Bar.CustomPanelName, false)
	end
	if Artemis.SettingsMenu and Artemis.SettingsMenu.OpenCategory then
		Artemis.SettingsMenu.OpenCategory("BarMonitor", "controlbar")
		return
	end
	if not Bar.EnsureCustomPanelCreated() then
		return
	end
	local show = not WindowGetShowing(Bar.CustomPanelName)
	WindowSetShowing(Bar.CustomPanelName, show)
	if show then
		Bar.RefreshCustomPanel()
		if Artemis.ClampToScreen then
			Bar.ClampWindowToScreen(Bar.CustomPanelName)
		end
	end
end

----------------------------------------------------------------
-- 8. Window Frame Lock & Field Viewport Preset Controller
----------------------------------------------------------------
Bar.ViewportPanelName = "ArtemisViewportPanel"
Bar.ViewportGuideName = "ArtemisViewportGuide"

Bar.WidePresets = {
	{ id = "full",      label = "全画面 (Full)", w = 0,    h = 0,    desc = "クライアント画面全体にフィールドを表示します (100%)" },
	{ id = "2240x1260", label = "2240 x 1260",   w = 2240, h = 1260, desc = "16:9 WQHD特大 (2560x1440時に右320px・下180pxのUI余白)" },
	{ id = "1920x1080", label = "1920 x 1080",   w = 1920, h = 1080, desc = "16:9 FullHD大 (WQHD/4K環境でのFHDフィールド固定に最適)" },
	{ id = "1600x900",  label = "1600 x 900",    w = 1600, h = 900,  desc = "16:9 ワイド大 (1920x1080時に右320px・下180pxのUI余白)" },
	{ id = "1440x810",  label = "1440 x 810",    w = 1440, h = 810,  desc = "16:9 ワイド中 (右480px・下270pxの広いUIドック領域)" },
	{ id = "1366x768",  label = "1366 x 768",    w = 1366, h = 768,  desc = "16:9 ノート・サブモニター定番サイズ" },
	{ id = "1280x720",  label = "1280 x 720",    w = 1280, h = 720,  desc = "16:9 HD定番サイズ (周囲に十分なUI配置スペースを確保)" },
	{ id = "1024x768",  label = "1024 x 768",    w = 1024, h = 768,  desc = "4:3 クラシック定番サイズ" },
}

Bar.SquarePresets = {
	{ id = "1440x1440", label = "1440 x 1440",   w = 1440, h = 1440, desc = "正方形・超特大 (WQHD縦100%使用・横に1120pxの広大なUI領域)" },
	{ id = "1200x1200", label = "1200 x 1200",   w = 1200, h = 1200, desc = "正方形・WUXGA/WQHD大 (高解像度モニター向けの大型正方形)" },
	{ id = "1080x1080", label = "1080 x 1080",   w = 1080, h = 1080, desc = "正方形・特大 (フルHD縦100%使用・横に840pxの広大なUI領域)" },
	{ id = "1000x1000", label = "1000 x 1000",   w = 1000, h = 1000, desc = "正方形・大 (上下に80pxのホットバー余白を残す大型正方形)" },
	{ id = "960x960",   label = "960 x 960",     w = 960,  h = 960,  desc = "正方形・準大 (フルHDの横幅ちょうど半分を使う正方形)" },
	{ id = "900x900",   label = "900 x 900",     w = 900,  h = 900,  desc = "正方形・中 (1600x900縦100% / フルHDでも扱いやすい万能サイズ)" },
	{ id = "800x800",   label = "800 x 800",     w = 800,  h = 800,  desc = "正方形・標準 (東西南北の視認性とUI配置のバランスに優れた定番)" },
	{ id = "720x720",   label = "720 x 720",     w = 720,  h = 720,  desc = "正方形・小 (多数のバッグやガンプを並べる生産・作業・戦闘向け)" },
}

Bar.AnchorModes = {
	{ id = "topleft",    label = "左上寄せ", desc = "フィールドを左上に配置し、右側と下側にUIスペースを作ります" },
	{ id = "leftcenter", label = "左中央",   desc = "フィールドを左端・上下中央に配置し、右側にUIスペースを作ります" },
	{ id = "center",     label = "中央寄せ", desc = "フィールドを画面中央に配置し、左右均等にUIスペースを作ります" },
	{ id = "topcenter",  label = "上中央",   desc = "フィールドを上端・左右中央に配置し、左右と下側にUIスペースを作ります" },
	{ id = "topright",   label = "右上寄せ", desc = "フィールドを右上に配置し、左側と下側にUIスペースを作ります" },
}

Bar.CurrentPresetId = "full"
Bar.CurrentAnchorId = "topleft"
Bar.CustomViewportX = 0.0
Bar.CustomViewportY = 0.0
Bar.CustomViewportW = 1.0
Bar.CustomViewportH = 1.0
Bar.TopBarOffsetEnabled = false
Bar.ViewportLocked = true
Bar.ShowViewportBorder = true -- BUG-394: Default ON (show ResizeWindow border on reduced viewport)
Bar.ShowViewportGuide = false

function Bar.GetScreenResolution()
	local sw = (SystemData and SystemData.screenResolution and SystemData.screenResolution.x) or 1920
	local sh = (SystemData and SystemData.screenResolution and SystemData.screenResolution.y) or 1080
	if sw < 300 then sw = 1920 end
	if sh < 200 then sh = 1080 end
	return sw, sh
end

function Bar.ClampCustomViewportRect(x, y, w, h, sw, sh)
	sw = tonumber(sw) or 1920
	sh = tonumber(sh) or 1080
	local minW = math.min(1.0, 300.0 / math.max(300.0, sw))
	local minH = math.min(1.0, 200.0 / math.max(200.0, sh))
	local cw = math.max(minW, math.min(1.0, tonumber(w) or 1.0))
	local ch = math.max(minH, math.min(1.0, tonumber(h) or 1.0))
	local cx = math.max(0.0, math.min(1.0 - cw, tonumber(x) or 0.0))
	local cy = math.max(0.0, math.min(1.0 - ch, tonumber(y) or 0.0))
	return cx, cy, cw, ch
end

function Bar.GetCurrentViewportPixels()
	local sw, sh = Bar.GetScreenResolution()
	if Bar.CurrentPresetId == "custom" then
		local cx, cy, cw, ch = Bar.ClampCustomViewportRect(
			Bar.CustomViewportX, Bar.CustomViewportY, Bar.CustomViewportW, Bar.CustomViewportH, sw, sh
		)
		local targetW = math.max(math.min(300, sw), math.min(sw, math.floor(cw * sw + 0.5)))
		local targetH = math.max(math.min(200, sh), math.min(sh, math.floor(ch * sh + 0.5)))
		local pxPixels = math.max(0, math.min(sw - targetW, math.floor(cx * sw + 0.5)))
		local pyPixels = math.max(0, math.min(sh - targetH, math.floor(cy * sh + 0.5)))
		return pxPixels, pyPixels, targetW, targetH
	end

	local preset = Bar.FindPresetById(Bar.CurrentPresetId)
	local targetW = sw
	local targetH = sh
	if preset and preset.w > 0 and preset.h > 0 then
		targetW = math.min(sw, preset.w)
		targetH = math.min(sh, preset.h)
	end
	local topMargin = (Bar.TopBarOffsetEnabled and preset and preset.id ~= "full") and 50 or 0
	if targetH > (sh - topMargin) then
		targetH = math.max(200, sh - topMargin)
	end
	local pxPixels = 0
	local pyPixels = topMargin
	local mode = Bar.CurrentAnchorId
	if not preset or preset.id == "full" then
		pxPixels = 0
		pyPixels = 0
	elseif mode == "topleft" then
		pxPixels = 0
		pyPixels = topMargin
	elseif mode == "leftcenter" then
		pxPixels = 0
		pyPixels = math.floor((sh - targetH) * 0.5)
	elseif mode == "center" then
		pxPixels = math.floor((sw - targetW) * 0.5)
		pyPixels = math.floor((sh - targetH) * 0.5)
	elseif mode == "topcenter" then
		pxPixels = math.floor((sw - targetW) * 0.5)
		pyPixels = topMargin
	elseif mode == "topright" then
		pxPixels = math.max(0, sw - targetW)
		pyPixels = topMargin
	end
	return pxPixels, pyPixels, targetW, targetH
end

function Bar.FindPresetById(presetId)
	for _, p in ipairs(Bar.WidePresets) do
		if p.id == presetId then return p end
	end
	for _, p in ipairs(Bar.SquarePresets) do
		if p.id == presetId then return p end
	end
	return Bar.WidePresets[1]
end

function Bar.GetViewportOverviewTooltip()
	local sw, sh = Bar.GetScreenResolution()
	local _, _, fw, fh = Bar.GetCurrentViewportPixels()
	local marginW = math.max(0, sw - fw)
	local marginH = math.max(0, sh - fh)

	return string.format(
		"【画面全体（クライアント領域）とフィールド領域の関係】\n"
		.. "■ 画面全体（現在: %d × %d px）\n"
		.. "  ・Windowsのタイトルバーとウィンドウ枠を除いた「内側の描画領域」です。\n"
		.. "  ・UserSettings.xml の <Windowed width=\"...\" height=\"...\" /> が指すサイズであり、\n"
		.. "    OBSのウィンドウキャプチャ（[✓] クライアント領域）で映る全体範囲です。\n\n"
		.. "■ フィールド領域（現在: %d × %d px  ｜  周囲のUI余白: 横 +%d px / 縦 +%d px）\n"
		.. "  ・画面全体の内側で、地面やキャラクター（3Dワールド）が描画される範囲です。\n"
		.. "  ・『全画面 (Full)』では画面全体（100%%）と一致します。\n"
		.. "  ・縮小サイズを選ぶと、画面全体の内側に3Dフィールドを描画し、残りの黒い余白を\n"
		.. "    バックパック・PD・HPバー等のガンプ置き場として使えます（※OBSには黒いUI余白とガンプも含めた画面全体が映ります）。\n\n"
		.. "※補足：Full HD(1920×1080)モニターでタイトルバーを表示していると、Windowsの高さ上限により縦幅が約31px縮みます。1920×1080等倍でOBS配信する場合はウィンドウ枠をOFF（ボーダレス）にするか、WQHD/4Kモニター上でWindowモードにするのが推奨です。",
		sw, sh, fw, fh, marginW, marginH
	)
end

function Bar.GetPresetDetailedTooltip(presetId)
	local sw, sh = Bar.GetScreenResolution()
	local p = Bar.FindPresetById(presetId)
	if not p then return "" end

	if p.id == "full" or (p.w or 0) <= 0 or (p.h or 0) <= 0 then
		return string.format(
			"【全画面 (Full)：%d × %d px（100%%）】\n"
			.. "%s\n\n"
			.. "・タイトルバーとウィンドウ枠を除いた画面全体（%d × %d px）いっぱいに3Dフィールドを描画します（周囲の黒いUI余白なし）。\n"
			.. "・OBS（[✓] クライアント領域）でも余白のない全画面フィールドとしてキャプチャされます。",
			sw, sh, tostring(p.desc or ""), sw, sh
		)
	end

	local topMargin = Bar.TopBarOffsetEnabled and 50 or 0
	local availH = math.max(200, sh - topMargin)
	local fw = math.min(sw, p.w)
	local fh = math.min(availH, p.h)
	local marginW = math.max(0, sw - fw)
	local marginH = math.max(0, sh - fh)
	local clampedNote = ""
	if p.w > sw or p.h > availH then
		clampedNote = string.format(
			"\n※現在の画面全体（%d × %d px）より大きいプリセットのため、現在の画面サイズ上限（%d × %d px）に自動調整されます。",
			sw, sh, fw, fh
		)
	end

	return string.format(
		"【フィールドサイズ：%s】\n"
		.. "%s\n\n"
		.. "・現在の画面全体（タイトルバー・枠を除く内側）: %d × %d px\n"
		.. "・適用後の3Dフィールド描画サイズ: %d × %d px\n"
		.. "・周囲にできるUI余白（ガンプ置き場）: 横 +%d px  /  縦 +%d px%s\n\n"
		.. "※黒いUI余白部分にはバックパック・ペーパードール・HPバー・チャット窓などをフィールドと重ならずに配置できます（OBSキャプチャ時はこの余白とガンプも含めた %d × %d px 全体が映ります）。",
		tostring(p.label or p.id),
		tostring(p.desc or ""),
		sw, sh,
		fw, fh,
		marginW, marginH,
		clampedNote,
		sw, sh
	)
end

function Bar.GetAnchorDetailedTooltip(anchorId)
	local sw, sh = Bar.GetScreenResolution()
	local _, _, curW, curH = Bar.GetCurrentViewportPixels()
	local isFullNow = (Bar.CurrentPresetId == "full")
	local topMargin = (Bar.TopBarOffsetEnabled and not isFullNow) and 50 or 0
	local availH = math.max(200, sh - topMargin)
	local fw = isFullNow and sw or math.min(sw, curW)
	local fh = isFullNow and sh or math.min(availH, curH)

	local aTitle = "左上寄せ"
	local aDesc  = "フィールドを左上に配置し、右側と下側にUIスペースを作ります"
	for _, a in ipairs(Bar.AnchorModes) do
		if a.id == anchorId then
			aTitle = a.label
			aDesc  = a.desc
			break
		end
	end

	local leftPx, topPx = 0, topMargin
	if isFullNow then
		leftPx, topPx = 0, 0
	elseif anchorId == "topleft" then
		leftPx, topPx = 0, topMargin
	elseif anchorId == "leftcenter" then
		leftPx, topPx = 0, math.floor((sh - fh) * 0.5)
	elseif anchorId == "center" then
		leftPx, topPx = math.floor((sw - fw) * 0.5), math.floor((sh - fh) * 0.5)
	elseif anchorId == "topcenter" then
		leftPx, topPx = math.floor((sw - fw) * 0.5), topMargin
	elseif anchorId == "topright" then
		leftPx, topPx = math.max(0, sw - fw), topMargin
	end
	local rightPx  = math.max(0, sw - leftPx - fw)
	local bottomPx = math.max(0, sh - topPx - fh)

	return string.format(
		"【フィールド配置位置：%s】\n"
		.. "%s\n\n"
		.. "・画面全体（タイトルバー・枠を除く内側 %d×%d px）に対する余白配分：\n"
		.. "  左余白: %d px  ｜  右余白: %d px\n"
		.. "  上余白: %d px  ｜  下余白: %d px\n"
		.. "※『全画面 (Full)』選択時は余白がないため、縮小プリセット選択時に有効になります。",
		aTitle, aDesc, sw, sh, leftPx, rightPx, topPx, bottomPx
	)
end

function Bar.SaveViewportSettingsToDisk()
	if not Interface then return end
	if Interface.SaveString then
		Interface.SaveString("ArtemisViewportPresetId", tostring(Bar.CurrentPresetId or "full"))
		Interface.SaveString("ArtemisViewportAnchorId", tostring(Bar.CurrentAnchorId or "topleft"))
	end
	if Interface.SaveNumber then
		Interface.SaveNumber("ArtemisViewportCustomX", tonumber(Bar.CustomViewportX) or 0.0)
		Interface.SaveNumber("ArtemisViewportCustomY", tonumber(Bar.CustomViewportY) or 0.0)
		Interface.SaveNumber("ArtemisViewportCustomW", tonumber(Bar.CustomViewportW) or 1.0)
		Interface.SaveNumber("ArtemisViewportCustomH", tonumber(Bar.CustomViewportH) or 1.0)
	end
	if Interface.SaveBoolean then
		Interface.SaveBoolean("ArtemisViewportTopOffset", Bar.TopBarOffsetEnabled == true)
		Interface.SaveBoolean("ArtemisViewportLocked", Bar.ViewportLocked == true)
		Interface.SaveBoolean("ArtemisViewportBorderFrame", Bar.ShowViewportBorder ~= false)
		Interface.SaveBoolean("ArtemisViewportGuide", Bar.ShowViewportGuide == true)
	end
end

function Bar.LoadSavedViewportSettings()
	if not Interface then return end
	if Interface.LoadString then
		local savedPreset = Interface.LoadString("ArtemisViewportPresetId", "full")
		local savedAnchor = Interface.LoadString("ArtemisViewportAnchorId", "topleft")
		if savedPreset and savedPreset ~= "" then
			Bar.CurrentPresetId = savedPreset
		end
		if savedAnchor and savedAnchor ~= "" then
			Bar.CurrentAnchorId = savedAnchor
		end
	end
	if Interface.LoadNumber then
		local sw, sh = Bar.GetScreenResolution()
		local cx = Interface.LoadNumber("ArtemisViewportCustomX", 0.0)
		local cy = Interface.LoadNumber("ArtemisViewportCustomY", 0.0)
		local cw = Interface.LoadNumber("ArtemisViewportCustomW", 1.0)
		local ch = Interface.LoadNumber("ArtemisViewportCustomH", 1.0)
		Bar.CustomViewportX, Bar.CustomViewportY, Bar.CustomViewportW, Bar.CustomViewportH =
			Bar.ClampCustomViewportRect(cx, cy, cw, ch, sw, sh)
	end
	if Interface.LoadBoolean then
		Bar.TopBarOffsetEnabled  = Interface.LoadBoolean("ArtemisViewportTopOffset", false)
		Bar.ViewportLocked       = Interface.LoadBoolean("ArtemisViewportLocked", false)
		Bar.ShowViewportBorder   = Interface.LoadBoolean("ArtemisViewportBorderFrame", true)
		Bar.ShowViewportGuide    = Interface.LoadBoolean("ArtemisViewportGuide", false)
		Interface.EnableSnapping = Interface.LoadBoolean("ArtemisSnapEnabled", true)
		Artemis.ClampToScreen    = Interface.LoadBoolean("ArtemisClampToScreenV2", false)
	end
end

function Bar.ApplyViewportPreset(presetId, anchorId, saveSettings)
	local prevAnchor = Bar.CurrentAnchorId
	if presetId then
		Bar.CurrentPresetId = presetId
	end
	if anchorId then
		Bar.CurrentAnchorId = anchorId
	end

	local sw, sh = Bar.GetScreenResolution()
	local pxPixels, pyPixels, targetW, targetH

	if Bar.CurrentPresetId == "custom" then
		-- BUG-551: Restore or anchor-reposition saved manual ResizeWindow viewport rect
		pxPixels, pyPixels, targetW, targetH = Bar.GetCurrentViewportPixels()
		if anchorId and anchorId ~= prevAnchor then
			local topMargin = Bar.TopBarOffsetEnabled and 50 or 0
			if targetH > (sh - topMargin) then
				targetH = math.max(200, sh - topMargin)
			end
			if anchorId == "topleft" then
				pxPixels, pyPixels = 0, topMargin
			elseif anchorId == "leftcenter" then
				pxPixels, pyPixels = 0, math.floor((sh - targetH) * 0.5)
			elseif anchorId == "center" then
				pxPixels, pyPixels = math.floor((sw - targetW) * 0.5), math.floor((sh - targetH) * 0.5)
			elseif anchorId == "topcenter" then
				pxPixels, pyPixels = math.floor((sw - targetW) * 0.5), topMargin
			elseif anchorId == "topright" then
				pxPixels, pyPixels = math.max(0, sw - targetW), topMargin
			end
			Bar.CustomViewportX, Bar.CustomViewportY, Bar.CustomViewportW, Bar.CustomViewportH =
				Bar.ClampCustomViewportRect(pxPixels / sw, pyPixels / sh, targetW / sw, targetH / sh, sw, sh)
		end
	else
		pxPixels, pyPixels, targetW, targetH = Bar.GetCurrentViewportPixels()
		if Bar.CurrentPresetId == "full" then
			Bar.CustomViewportX = 0.0
			Bar.CustomViewportY = 0.0
			Bar.CustomViewportW = 1.0
			Bar.CustomViewportH = 1.0
		end
	end

	local vx = targetW / sw
	local vy = targetH / sh
	local px = pxPixels / sw
	local py = pyPixels / sh

	if SystemData and SystemData.Settings and SystemData.Settings.Resolution then
		SystemData.Settings.Resolution.viewportEnabled = true
		if SystemData.Settings.Resolution.viewportSize then
			SystemData.Settings.Resolution.viewportSize.x = vx
			SystemData.Settings.Resolution.viewportSize.y = vy
		end
		if SystemData.Settings.Resolution.viewportPos then
			SystemData.Settings.Resolution.viewportPos.x = px
			SystemData.Settings.Resolution.viewportPos.y = py
		end
	end

	if UpdateViewport then
		pcall(UpdateViewport, vx, vy, px, py)
	end

	if saveSettings ~= false then
		Bar.SaveViewportSettingsToDisk()
	end

	Bar._LastViewportPhysRect = {
		x = pxPixels,
		y = pyPixels,
		w = targetW,
		h = targetH,
	}

	Bar.SyncResizeWindowVisibility()
	Bar.UpdateViewportGuide(pxPixels, pyPixels, targetW, targetH)
	Bar.RefreshViewportPanelUI()
	if Bar.DockMode == "top" or Bar.DockMode == "bottom" then
		Bar.LayoutButtons()
	end
end

-- BUG-551: Persist manual ResizeWindow drag/resize so relogging never reverts to old preset (e.g. 1280x720)
function Bar.CaptureManualViewportFromResizeWindow()
	local sw, sh = Bar.GetScreenResolution()
	local res = SystemData and SystemData.Settings and SystemData.Settings.Resolution
	local vx = res and res.viewportSize and tonumber(res.viewportSize.x) or nil
	local vy = res and res.viewportSize and tonumber(res.viewportSize.y) or nil
	local px = res and res.viewportPos  and tonumber(res.viewportPos.x)  or nil
	local py = res and res.viewportPos  and tonumber(res.viewportPos.y)  or nil

	if (not vx or not vy or vx <= 0 or vy <= 0) and DoesWindowNameExist("ResizeWindow") then
		local scale = (InterfaceCore and tonumber(InterfaceCore.scale) and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
		local rw, rh = WindowGetDimensions("ResizeWindow")
		local rx, ry = WindowGetOffsetFromParent("ResizeWindow")
		if rw and rh and rw > 0 and rh > 0 then
			vx = (rw * scale) / sw
			vy = (rh * scale) / sh
			px = ((rx or 0) * scale) / sw
			py = ((ry or 0) * scale) / sh
		end
	end
	if not vx or not vy then
		Bar.SyncResizeWindowVisibility()
		return
	end
	px = px or 0.0
	py = py or 0.0

	-- Snapped to effectively full screen -> persist cleanly as "full" (0, 0, 1, 1) and hide ResizeWindow border
	if vx >= 0.985 and vy >= 0.985 and px <= 0.015 and py <= 0.015 then
		Bar.ApplyViewportPreset("full", Bar.CurrentAnchorId, true)
		return
	end

	-- Otherwise persist exact manual custom rect across relogs
	local cx, cy, cw, ch = Bar.ClampCustomViewportRect(px, py, vx, vy, sw, sh)
	Bar.CurrentPresetId = "custom"
	Bar.CustomViewportX = cx
	Bar.CustomViewportY = cy
	Bar.CustomViewportW = cw
	Bar.CustomViewportH = ch

	local targetW = math.max(math.min(300, sw), math.min(sw, math.floor(cw * sw + 0.5)))
	local targetH = math.max(math.min(200, sh), math.min(sh, math.floor(ch * sh + 0.5)))
	local pxPixels = math.max(0, math.min(sw - targetW, math.floor(cx * sw + 0.5)))
	local pyPixels = math.max(0, math.min(sh - targetH, math.floor(cy * sh + 0.5)))

	Bar._LastViewportPhysRect = {
		x = pxPixels,
		y = pyPixels,
		w = targetW,
		h = targetH,
	}

	Bar.SaveViewportSettingsToDisk()
	Bar.SyncResizeWindowVisibility()
	Bar.UpdateViewportGuide(pxPixels, pyPixels, targetW, targetH)
	Bar.RefreshViewportPanelUI()
	if Bar.DockMode == "top" or Bar.DockMode == "bottom" then
		Bar.LayoutButtons()
	end
end

function Bar.OnCharacterSettingsReady()
	Bar.LoadSavedViewportSettings()
	if Interface and Interface.EnableSnapping == nil then
		Interface.EnableSnapping = true
	end
	if Artemis.ClampToScreen == nil then
		Artemis.ClampToScreen = false
	end
	Artemis.UILock = (Bar.ViewportLocked == true)
	Bar.SyncSnappableWindows()
	Bar.ApplyViewportPreset(Bar.CurrentPresetId, Bar.CurrentAnchorId, false)
end

function Bar.ShouldShowResizeWindowBorder()
	if Bar.ShowViewportBorder ~= true then
		return false
	end
	local res = SystemData and SystemData.Settings and SystemData.Settings.Resolution
	local vx = (res and res.viewportSize and tonumber(res.viewportSize.x)) or 1.0
	local vy = (res and res.viewportSize and tonumber(res.viewportSize.y)) or 1.0
	local px = (res and res.viewportPos and tonumber(res.viewportPos.x)) or 0.0
	local py = (res and res.viewportPos and tonumber(res.viewportPos.y)) or 0.0
	return (Bar.CurrentPresetId ~= nil and Bar.CurrentPresetId ~= "full")
		or (vx < 0.999) or (vy < 0.999) or (px > 0.001) or (py > 0.001)
end

function Bar.SyncResizeWindowVisibility()
	if not DoesWindowNameExist("ResizeWindow") then return end
	if Bar.ShouldShowResizeWindowBorder() then
		if Bar._OrigResizeWindowUpdateWindow then
			pcall(Bar._OrigResizeWindowUpdateWindow)
		elseif ResizeWindow and ResizeWindow.UpdateWindow then
			pcall(ResizeWindow.UpdateWindow)
		end
		WindowSetShowing("ResizeWindow", true)
	else
		WindowSetShowing("ResizeWindow", false)
	end
end

function Bar.InstallResizeWindowHook()
	if not ResizeWindow or Bar._ResizeWindowHooked then return end
	Bar._ResizeWindowHooked = true
	if ResizeWindow.UpdateWindow then
		Bar._OrigResizeWindowUpdateWindow = ResizeWindow.UpdateWindow
		ResizeWindow.UpdateWindow = function(...)
			if not DoesWindowNameExist("ResizeWindow") then return end
			if Bar.ShouldShowResizeWindowBorder() then
				return Bar._OrigResizeWindowUpdateWindow(...)
			else
				WindowSetShowing("ResizeWindow", false)
			end
		end
	end
	if ResizeWindow.OnResizeEnd then
		local origEnd = ResizeWindow.OnResizeEnd
		ResizeWindow.OnResizeEnd = function(...)
			origEnd(...)
			Bar.CaptureManualViewportFromResizeWindow()
		end
	end
	if ResizeWindow.StopMoving then
		local origStop = ResizeWindow.StopMoving
		ResizeWindow.StopMoving = function(...)
			origStop(...)
			Bar.CaptureManualViewportFromResizeWindow()
		end
	end
end

function Bar.UpdateViewportGuide(pxPixels, pyPixels, targetW, targetH)
	local gWin = Bar.ViewportGuideName
	if not Bar.ShowViewportGuide or Bar.CurrentPresetId == "full" then
		if DoesWindowNameExist(gWin) then
			WindowSetShowing(gWin, false)
		end
		return
	end

	local scale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local uiX = math.floor((pxPixels / scale) + 0.5)
	local uiY = math.floor((pyPixels / scale) + 0.5)
	local uiW = math.floor((targetW / scale) + 0.5)
	local uiH = math.floor((targetH / scale) + 0.5)

	if not DoesWindowNameExist(gWin) then
		Artemis.UI.CreateWindow({
			name       = gWin,
			width      = uiW,
			height     = uiH,
			x          = uiX,
			y          = uiY,
			point      = "topleft",
			visible    = true,
			movable    = false,
			savePos    = false,
			showAccent = false,
			bg         = { r = 0, g = 0, b = 0, a = 0.0 },
			border     = { r = 56, g = 189, b = 248, a = 0.65 },
		})
		WindowSetHandleInput(gWin, false)
	else
		WindowSetDimensions(gWin, uiW, uiH)
		Artemis.UI.Anchor(gWin, "topleft", "Root", "topleft", uiX, uiY)
		WindowSetShowing(gWin, true)
	end
end

function Bar.ToggleWindowFrameLock()
	Artemis.UILock = not (Artemis.UILock == true)
	Bar.ViewportLocked = Artemis.UILock
	if Artemis.UILock then
		Bar.SnapshotAllWindowPositions()
	end
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean("ArtemisViewportLocked", Artemis.UILock == true)
	end
	Bar.RefreshViewportPanelUI()
end

function Bar.ToggleSnapEnabled()
	Interface = Interface or {}
	Interface.EnableSnapping = not (Interface.EnableSnapping == true)
	if Interface.SaveBoolean then
		Interface.SaveBoolean("ArtemisSnapEnabled", Interface.EnableSnapping == true)
	end
	if Interface.EnableSnapping then
		Bar.SyncSnappableWindows()
	end
	Bar.RefreshViewportPanelUI()
end

function Bar.ToggleClampToScreen()
	Artemis.ClampToScreen = not (Artemis.ClampToScreen == true)
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean("ArtemisClampToScreenV2", Artemis.ClampToScreen == true)
	end
	if Artemis.ClampToScreen then
		Bar.ClampAllWindowsToScreen()
	else
		local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
		if DoesWindowNameExist(Bar.WindowName) then
			if Artemis.UI and Artemis.UI.SetWindowScale then
				Artemis.UI.SetWindowScale(Bar.WindowName, uiScale)
			else
				WindowSetScale(Bar.WindowName, uiScale)
			end
		end
		if DoesWindowNameExist(Bar.ViewportPanelName) then
			if Artemis.UI and Artemis.UI.SetWindowScale then
				Artemis.UI.SetWindowScale(Bar.ViewportPanelName, uiScale)
			else
				WindowSetScale(Bar.ViewportPanelName, uiScale)
			end
		end
		if DoesWindowNameExist("SettingsWindow") and Artemis.SettingsMenu and Artemis.SettingsMenu.ApplyScale then
			Artemis.SettingsMenu.ApplyScale(false, false)
		end
		if DoesWindowNameExist("ArtemisAgentWindow") and Artemis.Agents and Artemis.Agents.ApplyScale then
			Artemis.Agents.ApplyScale(false, false)
		end
		if DoesWindowNameExist("ArtemisMacroWindow") and Artemis.MacroStudio and Artemis.MacroStudio.ApplyScale then
			Artemis.MacroStudio.ApplyScale(false, false)
		end
	end
	Bar.RefreshViewportPanelUI()
end

function Bar.ForceClampAllWindowsNow()
	local prevClamp = Artemis.ClampToScreen
	local prevAllow = Artemis._AllowPositionSaveDuringLock
	Artemis.ClampToScreen = true
	Artemis._AllowPositionSaveDuringLock = true
	Bar.ClampAllWindowsToScreen()
	Artemis._AllowPositionSaveDuringLock = prevAllow
	Artemis.ClampToScreen = prevClamp
	Bar.RefreshViewportPanelUI()
end

function Bar.ClampWindowToScreen(winName)
	if not Artemis.ClampToScreen then return end
	if not winName or not DoesWindowNameExist(winName) or not WindowGetShowing(winName) then
		return
	end
	if winName == "SnapWindow" or winName == Bar.ViewportGuideName or string.find(winName, "^PartyHealthBar_") then
		return
	end
	local mhbId = tonumber(string.match(winName, "^MobileHealthBar_(%d+)$"))
	if mhbId and MobileHealthBar and MobileHealthBar.Handled and MobileHealthBar.Handled[mhbId] ~= true then
		return
	end
	if WindowGetMoving and WindowGetMoving(winName) then
		return
	end

	local sw, sh = Bar.GetScreenResolution()
	local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local w, h = WindowGetDimensions(winName)
	w = tonumber(w) or 0
	h = tonumber(h) or 0
	if w <= 10 or h <= 10 then return end

	if winName == "SettingsWindow" and Artemis.SettingsMenu and Artemis.SettingsMenu.ApplyScale then
		Artemis.SettingsMenu.ApplyScale(false, false)
	elseif winName == "ArtemisAgentWindow" and Artemis.Agents and Artemis.Agents.ApplyScale then
		Artemis.Agents.ApplyScale(false, false)
	elseif winName == "ArtemisMacroWindow" and Artemis.MacroStudio and Artemis.MacroStudio.ApplyScale then
		Artemis.MacroStudio.ApplyScale(false, false)
	elseif winName == Bar.WindowName or winName == Bar.ViewportPanelName or winName == Bar.CustomPanelName then
		local maxPixelW = sw - 8
		local naturalPixelW = w * uiScale
		local targetScale = uiScale
		if naturalPixelW > maxPixelW and maxPixelW > 200 then
			targetScale = math.max(0.45, maxPixelW / w)
		end
		if Artemis.UI and Artemis.UI.SetWindowScale then
			Artemis.UI.SetWindowScale(winName, targetScale)
		else
			WindowSetScale(winName, targetScale)
		end
		if winName == Bar.WindowName then
			local dockMode = Bar.GetDockMode()
			if dockMode == "top" or dockMode == "bottom" then
				Bar.ApplyDockPosition(false)
				return
			end
		end
	end

	local winScale = WindowGetScale(winName) or uiScale
	local pixelW = w * winScale
	local pixelH = h * winScale

	local sx, sy = WindowGetScreenPosition(winName)
	sx = tonumber(sx) or 0
	sy = tonumber(sy) or 0

	local maxSX = math.max(0, sw - pixelW)
	local maxSY = math.max(0, sh - pixelH)
	local clampedSX = math.max(0, math.min(sx, maxSX))
	local clampedSY = math.max(0, math.min(sy, maxSY))

	if math.abs(clampedSX - sx) >= 2 or math.abs(clampedSY - sy) >= 2 then
		WindowClearAnchors(winName)
		if string.find(winName, "^Hotbar%d+$") then
			local barScale = (winScale and winScale > 0) and winScale or 1.0
			local hbX = math.floor((clampedSX / barScale) + 0.5)
			local hbY = math.floor((clampedSY / barScale) + 0.5)
			WindowSetOffsetFromParent(winName, hbX, hbY)
			if Hotbar and Hotbar.SaveHotbarPosition and not Artemis.UILock then
				pcall(Hotbar.SaveHotbarPosition, winName, false, hbX, hbY)
			end
		else
			local uiX = math.floor((clampedSX / uiScale) + 0.5)
			local uiY = math.floor((clampedSY / uiScale) + 0.5)
			WindowAddAnchor(winName, "topleft", "Root", "topleft", uiX, uiY)
			if not Artemis.UILock then
				if winName == "ArtemisPartyDockWindow" or winName == "ArtemisTacticalFocusHUD" then
					if WindowUtils and WindowUtils.openWindows then
						WindowUtils.openWindows[winName] = nil
					end
					if PartyWindow and PartyWindow.SaveAllPositionsIfVisible then
						pcall(PartyWindow.SaveAllPositionsIfVisible)
					end
				elseif Artemis.UI and Artemis.UI.Windows and Artemis.UI.Windows[winName] and Artemis.UI.SaveWindowPos then
					pcall(Artemis.UI.SaveWindowPos, winName)
				elseif WindowUtils and WindowUtils.openWindows and WindowUtils.openWindows[winName] and WindowUtils.SaveWindowPosition then
					pcall(WindowUtils.SaveWindowPosition, winName, false, winName)
				end
				if (winName == "ChatWindow" or winName == "ChatWindow2") and ChatWindow and ChatWindow.SaveSettings then
					pcall(ChatWindow.SaveSettings)
				end
			end
		end
	end
end

function Bar.ClampAllWindowsToScreen()
	if not Artemis.ClampToScreen then return end
	Bar.SyncSnappableWindows()
	if DoesWindowNameExist(Bar.WindowName) and WindowGetShowing(Bar.WindowName) then
		Bar.ClampWindowToScreen(Bar.WindowName)
	end
	if DoesWindowNameExist(Bar.ViewportPanelName) and WindowGetShowing(Bar.ViewportPanelName) then
		Bar.ClampWindowToScreen(Bar.ViewportPanelName)
	end
	if DoesWindowNameExist(Bar.CustomPanelName) and WindowGetShowing(Bar.CustomPanelName) then
		Bar.ClampWindowToScreen(Bar.CustomPanelName)
	end
	if SnapUtils and SnapUtils.SnappableWindows then
		for wName, _ in pairs(SnapUtils.SnappableWindows) do
			if DoesWindowNameExist(wName) and WindowGetShowing(wName) then
				Bar.ClampWindowToScreen(wName)
			end
		end
	end
end

function Bar.SyncSnappableWindows()
	if not SnapUtils then return end
	SnapUtils.SnappableWindows = SnapUtils.SnappableWindows or {}

	-- BUG-573 (ML-13): Purge closed/destroyed window keys (e.g. ContainerWindow_<corpseId>) before syncing
	for wName, _ in pairs(SnapUtils.SnappableWindows) do
		if not DoesWindowNameExist(wName) then
			SnapUtils.SnappableWindows[wName] = nil
		end
	end

	local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
	if playerId ~= 0 then
		local pdWin = "PaperdollWindow" .. tostring(playerId)
		if DoesWindowNameExist(pdWin) then
			SnapUtils.SnappableWindows[pdWin] = true
		end
	end
	if ContainerWindow and ContainerWindow.OpenContainers then
		for cid, _ in pairs(ContainerWindow.OpenContainers) do
			local cWin = "ContainerWindow_" .. tostring(cid)
			if DoesWindowNameExist(cWin) then
				SnapUtils.SnappableWindows[cWin] = true
			end
		end
	end
	if WindowUtils and WindowUtils.openWindows then
		for alias, _ in pairs(WindowUtils.openWindows) do
			if DoesWindowNameExist(alias) and alias ~= "SnapWindow" then
				SnapUtils.SnappableWindows[alias] = true
			end
		end
	end
	if Artemis.UI and Artemis.UI.Windows then
		for wName, _ in pairs(Artemis.UI.Windows) do
			if DoesWindowNameExist(wName) and wName ~= "ArtemisConsoleWindow" and wName ~= "SnapWindow" and not string.find(wName, "^PartyHealthBar_") then
				local mhbId = tonumber(string.match(wName, "^MobileHealthBar_(%d+)$"))
				if mhbId and MobileHealthBar and MobileHealthBar.Handled and MobileHealthBar.Handled[mhbId] ~= true then
					SnapUtils.SnappableWindows[wName] = nil
				else
					SnapUtils.SnappableWindows[wName] = true
				end
			end
		end
	end
	if DoesWindowNameExist(Bar.ViewportGuideName) and WindowGetShowing(Bar.ViewportGuideName) then
		SnapUtils.SnappableWindows[Bar.ViewportGuideName] = true
	end
	local extraWins = {
		"CharacterSheet", "SkillsWindow", "ActionsWindow",
		"MapWindow", "PetWindow", "StatusWindow", "BuffDebuff"
	}
	for _, ew in ipairs(extraWins) do
		if DoesWindowNameExist(ew) then
			SnapUtils.SnappableWindows[ew] = true
		end
	end
	for i = 1, 20 do
		local hb = "Hotbar" .. tostring(i)
		if DoesWindowNameExist(hb) then
			SnapUtils.SnappableWindows[hb] = true
		end
	end
	if SystemData and SystemData.Hotbar and SystemData.Hotbar.HotbarIds then
		for _, hid in pairs(SystemData.Hotbar.HotbarIds) do
			local hb = "Hotbar" .. tostring(hid)
			if DoesWindowNameExist(hb) then
				SnapUtils.SnappableWindows[hb] = true
			end
		end
	end
end

function Bar.InstallGlobalUILockHook()
	if not Artemis._RawWindowSetMoving and WindowSetMoving then
		Artemis._RawWindowSetMoving = WindowSetMoving
		WindowSetMoving = function(winName, isMoving)
			if isMoving then
				if Artemis and Artemis.UILock then
					local wMeta = Artemis.UI and Artemis.UI.Windows and winName and Artemis.UI.Windows[winName]
					local allowWhenLocked = (wMeta and wMeta.ignoreLock == true)
						or winName == Bar.ViewportPanelName
						or winName == Bar.CustomPanelName
						or winName == "ArtemisMessageConsole"
						or winName == "ArtemisDebugConsole"
						or winName == "ArtemisConsoleWindow"
						or winName == "MainMenuWindow"
						or winName == "SettingsWindow"
					if not allowWhenLocked then
						return
					end
				end
				if SnapUtils then
					SnapUtils.MovingWindows = SnapUtils.MovingWindows or {}
					if winName then SnapUtils.MovingWindows[winName] = true end
				end
				if Interface and Interface.EnableSnapping and SnapUtils and not SnapUtils._InStartSnap then
					if winName and winName ~= "ArtemisConsoleWindow" and winName ~= "SnapWindow" then
						Bar.SyncSnappableWindows()
						SnapUtils.SnappableWindows[winName] = true
						SnapUtils.StartWindowSnap(winName)
						return
					end
				end
			else
				if SnapUtils and SnapUtils.MovingWindows and winName then
					SnapUtils.MovingWindows[winName] = nil
				end
				local res = Artemis._RawWindowSetMoving(winName, false)
				if SnapUtils and SnapUtils.CurWindow == winName then
					SnapUtils.EndWindowSnap(winName)
					SnapUtils.CurWindow = nil
				elseif Artemis and Artemis.ClampToScreen and winName then
					if not (Hotbar and Hotbar.GroupMoveState and Hotbar.GroupMoveState.leader == winName) then
						Bar.ClampWindowToScreen(winName)
					end
				end
				return res
			end
			return Artemis._RawWindowSetMoving(winName, isMoving)
		end
	end
end

function Bar.SnapshotAllWindowPositions()
	Artemis._AllowPositionSaveDuringLock = true
	if WindowUtils and WindowUtils.openWindows and WindowUtils.SaveWindowPosition then
		for alias, _ in pairs(WindowUtils.openWindows) do
			if DoesWindowNameExist(alias) then
				pcall(WindowUtils.SaveWindowPosition, alias, false, alias)
			end
		end
	end
	local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
	if playerId ~= 0 then
		local pdWin = "PaperdollWindow" .. tostring(playerId)
		if DoesWindowNameExist(pdWin) then
			if PaperdollWindow and PaperdollWindow.SavePlayerPaperdollPosition then
				pcall(PaperdollWindow.SavePlayerPaperdollPosition, pdWin)
			end
			if WindowUtils and WindowUtils.SaveWindowPosition then
				WindowUtils.openWindows[pdWin] = true
				pcall(WindowUtils.SaveWindowPosition, pdWin, false, pdWin)
			end
		end
	end
	if ContainerWindow and ContainerWindow.OpenContainers then
		for cid, _ in pairs(ContainerWindow.OpenContainers) do
			local cWin = "ContainerWindow_" .. tostring(cid)
			if DoesWindowNameExist(cWin) then
				if ContainerWindow.SaveContainerPosition then
					pcall(ContainerWindow.SaveContainerPosition, cid)
				end
				if WindowUtils and WindowUtils.SaveWindowPosition then
					WindowUtils.openWindows[cWin] = true
					pcall(WindowUtils.SaveWindowPosition, cWin, false, cWin)
				end
			end
		end
	end
	if Artemis.UI and Artemis.UI.Windows and Artemis.UI.SaveWindowPos then
		for wName, _ in pairs(Artemis.UI.Windows) do
			if DoesWindowNameExist(wName) then
				pcall(Artemis.UI.SaveWindowPos, wName)
			end
		end
	end
	if PetWindow and PetWindow.SaveConfig then
		pcall(PetWindow.SaveConfig)
	end
	if PartyWindow and PartyWindow.SaveAllPositionsIfVisible then
		pcall(PartyWindow.SaveAllPositionsIfVisible)
	end
	if MobilesOnScreen and MobilesOnScreen.SaveDocksConfig then
		pcall(MobilesOnScreen.SaveDocksConfig)
	end
	if Hotbar and Hotbar.SaveAllHotbarPositions then
		pcall(Hotbar.SaveAllHotbarPositions)
	end
	if ChatWindow and ChatWindow.SaveSettings then
		pcall(ChatWindow.SaveSettings)
	end
	Artemis._AllowPositionSaveDuringLock = false
end

function Bar.RestoreAllWindowPositions()
	if WindowUtils and WindowUtils.openWindows and WindowUtils.RestoreWindowPosition then
		for alias, _ in pairs(WindowUtils.openWindows) do
			if DoesWindowNameExist(alias) then
				local trackSize = (WindowUtils.trackSize and WindowUtils.trackSize[alias]) or false
				pcall(WindowUtils.RestoreWindowPosition, alias, trackSize, alias, true)
			end
		end
	end
	local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
	if playerId ~= 0 then
		local pdWin = "PaperdollWindow" .. tostring(playerId)
		if DoesWindowNameExist(pdWin) and WindowUtils and WindowUtils.RestoreWindowPosition then
			pcall(WindowUtils.RestoreWindowPosition, pdWin, false, pdWin, true)
		end
	end
	if ContainerWindow and ContainerWindow.OpenContainers and WindowUtils and WindowUtils.RestoreWindowPosition then
		for cid, _ in pairs(ContainerWindow.OpenContainers) do
			local cWin = "ContainerWindow_" .. tostring(cid)
			if DoesWindowNameExist(cWin) then
				pcall(WindowUtils.RestoreWindowPosition, cWin, true, cWin, true)
			end
		end
	end
	if Artemis.UI and Artemis.UI.Windows and Interface and Interface.LoadNumber then
		for wName, meta in pairs(Artemis.UI.Windows) do
			local skipDockedBar = (wName == Bar.WindowName and (Bar.DockMode == "top" or Bar.DockMode == "bottom"))
			if (not skipDockedBar) and meta and meta.savePos and DoesWindowNameExist(wName) and wName ~= Bar.ViewportPanelName then
				local sx = Interface.LoadNumber("ArtemisPosV3_" .. wName .. "_X", nil)
				local sy = Interface.LoadNumber("ArtemisPosV3_" .. wName .. "_Y", nil)
				if sx ~= nil and sy ~= nil and sx >= -2000 and sx < 4000 and sy >= -1500 and sy < 3000 then
					Artemis.UI.Anchor(wName, "topleft", "Root", "topleft", sx, sy)
				end
			end
		end
	end
	if Bar.DockMode == "top" or Bar.DockMode == "bottom" then
		Bar.ApplyDockPosition(false)
	end
	if PartyWindow and PartyWindow.RestoreSavedPositions then
		pcall(PartyWindow.RestoreSavedPositions)
	end
end

function Bar.InitViewportPanel()
	Bar.InstallGlobalUILockHook()
	Bar.InstallResizeWindowHook()

	if SystemData and SystemData.Settings and SystemData.Settings.Resolution then
		if SystemData.Settings.Resolution.showWindowFrame == false then
			SystemData.Settings.Resolution.showWindowFrame = true
			if UserSettingsChanged then
				pcall(UserSettingsChanged)
			end
		end
	end

	Bar.LoadSavedViewportSettings()
	if Interface and Interface.EnableSnapping == nil then
		Interface.EnableSnapping = true
	end
	if Artemis.ClampToScreen == nil then
		Artemis.ClampToScreen = false
	end
	Artemis.UILock = (Bar.ViewportLocked == true)
	Bar.SyncSnappableWindows()

	local UI = Artemis.UI
	local theme = Artemis.Config.Theme
	local pWin = Bar.ViewportPanelName

	UI.CreateWindow({
		name      = pWin,
		width     = 580,
		height    = 490,
		point     = "top",
		x         = 0,
		y         = 52,
		visible   = false,
		movable   = true,
		savePos   = true,
	})
	WindowSetDimensions(pWin, 580, 490)

	UI.CreateLabel(pWin, pWin .. "Title", {
		text   = "画面ロック・スナップ吸着 ＆ フィールドサイズ設定",
		x      = 16,
		y      = 10,
		width  = 500,
		height = 22,
		color  = theme.TextAccent,
	})

	UI.CreateButton(pWin, pWin .. "BtnClose", {
		text    = "X",
		x       = 536,
		y       = 7,
		width   = 28,
		height  = 24,
		style   = "danger",
		tooltip = "設定パネルを閉じます",
		onClick = function()
			WindowSetShowing(pWin, false)
		end,
	})

	UI.CreateCard(pWin, pWin .. "StatusCard", {
		x      = 16,
		y      = 36,
		width  = 548,
		height = 30,
	})

	UI.CreateLabel(pWin, pWin .. "StatusLabel", {
		text   = "画面全体: ---- x ----",
		x      = 26,
		y      = 42,
		width  = 260,
		height = 20,
		color  = theme.TextPrimary,
	})

	UI.CreateLabel(pWin, pWin .. "FieldStatusLabel", {
		text   = "フィールド: ---- x ----",
		x      = 296,
		y      = 42,
		width  = 260,
		height = 20,
		color  = theme.TextAccent,
	})

	UI.CreateButton(pWin, pWin .. "BtnFrameLock", {
		text    = "全ガンプ固定: OFF",
		x       = 16,
		y       = 74,
		width   = 132,
		height  = 28,
		style   = "default",
		tooltip = "ONにすると現在の全ガンプ（PD・バッグ・ホットバー・HUD等）の座標を記憶し、誤ドラッグ移動やウィンドウリサイズ時の位置ズレ・座標上書きを完全に防ぎます",
		onClick = function()
			Bar.ToggleWindowFrameLock()
		end,
	})

	UI.CreateButton(pWin, pWin .. "BtnSnap", {
		text    = "スナップ吸着: ON",
		x       = 154,
		y       = 74,
		width   = 132,
		height  = 28,
		style   = "primary",
		tooltip = "ONにするとPD・バックパック・コンテナ・HUD・ホットバー等をドラッグ移動した際、近くのウィンドウ端へピタッと吸着（スナップ）します",
		onClick = function()
			Bar.ToggleSnapEnabled()
		end,
	})

	UI.CreateButton(pWin, pWin .. "BtnForceClampNow", {
		text    = "画面内にガンプを移動",
		x       = 292,
		y       = 74,
		width   = 142,
		height  = 28,
		style   = "primary",
		tooltip = "はみ出し禁止がOFF（画面外への移動を許可）のままでも、今すぐ画面外にはみ出ている全ガンプを画面内へ一括で収めます",
		onClick = function()
			Bar.ForceClampAllWindowsNow()
		end,
	})

	UI.CreateButton(pWin, pWin .. "BtnRestorePos", {
		text    = "ガンプ位置復元",
		x       = 440,
		y       = 74,
		width   = 124,
		height  = 28,
		style   = "primary",
		tooltip = "万が一ウィンドウリサイズ等でPDやバッグの位置がズレた場合、記憶されている元の座標へ一括で戻します",
		onClick = function()
			Bar.RestoreAllWindowPositions()
		end,
	})

	UI.CreateButton(pWin, pWin .. "BtnClamp", {
		text    = "はみ出し禁止: OFF",
		x       = 16,
		y       = 108,
		width   = 186,
		height  = 28,
		style   = "default",
		tooltip = "OFF（初期値）ではガンプを画面外へ半分出して配置することを許可します。ONにするとガンプがクライアント画面の枠外へはみ出ないよう常時自動で画面内に収めます",
		onClick = function()
			Bar.ToggleClampToScreen()
		end,
	})

	UI.CreateButton(pWin, pWin .. "BtnTopOffset", {
		text    = "上バー余白: OFF",
		x       = 210,
		y       = 108,
		width   = 186,
		height  = 28,
		style   = "default",
		tooltip = "ONにするとフィールド上端に50pxの余白を作り、上部コントロールバーとフィールドが重ならないようにします",
		onClick = function()
			Bar.TopBarOffsetEnabled = not Bar.TopBarOffsetEnabled
			Bar.ApplyViewportPreset(Bar.CurrentPresetId, Bar.CurrentAnchorId, true)
		end,
	})

	UI.CreateButton(pWin, pWin .. "BtnGuide", {
		text    = "境界枠ガイド: OFF",
		x       = 404,
		y       = 108,
		width   = 160,
		height  = 28,
		style   = "default",
		tooltip = "フィールド画面と黒いUI余白の境界線（水色ガイドライン）を表示/非表示にします（ON時は境界枠にもガンプが吸着します）",
		onClick = function()
			Bar.ShowViewportGuide = not Bar.ShowViewportGuide
			Bar.ApplyViewportPreset(Bar.CurrentPresetId, Bar.CurrentAnchorId, true)
		end,
	})

	UI.CreateLabel(pWin, pWin .. "SecAnchor", {
		text   = "■ フィールド配置位置（余白を作る方向）",
		x      = 16,
		y      = 148,
		width  = 548,
		height = 20,
		color  = theme.TextSecondary,
	})

	for idx, a in ipairs(Bar.AnchorModes) do
		local bx = 16 + (idx - 1) * 111
		UI.CreateButton(pWin, pWin .. "Anchor_" .. a.id, {
			text    = a.label,
			x       = bx,
			y       = 172,
			width   = 104,
			height  = 28,
			style   = "default",
			tooltip = a.desc,
			onClick = function()
				Bar.ApplyViewportPreset(Bar.CurrentPresetId, a.id, true)
			end,
		})
	end

	UI.CreateLabel(pWin, pWin .. "SecWide", {
		text   = "■ 定番・ワイド画面（全画面 / WQHD / FullHD / 16:9 / 4:3）",
		x      = 16,
		y      = 214,
		width  = 548,
		height = 20,
		color  = theme.TextSecondary,
	})

	for idx, p in ipairs(Bar.WidePresets) do
		local col = (idx - 1) % 4
		local row = math.floor((idx - 1) / 4)
		local bx = 16 + col * 139
		local by = 238 + row * 34
		UI.CreateButton(pWin, pWin .. "Preset_" .. p.id, {
			text    = p.label,
			x       = bx,
			y       = by,
			width   = 131,
			height  = 28,
			style   = "default",
			tooltip = p.desc,
			onClick = function()
				Bar.ApplyViewportPreset(p.id, Bar.CurrentAnchorId, true)
			end,
		})
	end

	UI.CreateLabel(pWin, pWin .. "SecSquare", {
		text   = "■ 正方形パターン（1:1 東西南北の視界均等・UI配置用）",
		x      = 16,
		y      = 318,
		width  = 548,
		height = 20,
		color  = theme.TextSecondary,
	})

	for idx, p in ipairs(Bar.SquarePresets) do
		local col = (idx - 1) % 4
		local row = math.floor((idx - 1) / 4)
		local bx = 16 + col * 139
		local by = 342 + row * 34
		UI.CreateButton(pWin, pWin .. "Preset_" .. p.id, {
			text    = p.label,
			x       = bx,
			y       = by,
			width   = 131,
			height  = 28,
			style   = "default",
			tooltip = p.desc,
			onClick = function()
				Bar.ApplyViewportPreset(p.id, Bar.CurrentAnchorId, true)
			end,
		})
	end

	UI.CreateButton(pWin, pWin .. "BtnWheelLock", {
		text    = "ホイール視点固定: OFF (拡縮)",
		x       = 16,
		y       = 418,
		width   = 278,
		height  = 28,
		style   = "default",
		tooltip = "ONにするとフィールド上のマウスホイール回転によるカメラ拡縮（ズームイン・アウト）を無効化し、お好みの引き視点と頭上HPバー・名前の位置ズレを完全に防ぎます",
		onClick = function()
			local SM = Artemis and Artemis.SettingsMenu
			if SM and SM.GetMouseWheelMode and SM.SetMouseWheelMode then
				local cur = SM.GetMouseWheelMode()
				local nextMode = (cur == "zoom") and "lock" or "zoom"
				SM.SetMouseWheelMode(nextMode, false)
				if SM.RefreshUI then SM.RefreshUI() end
			end
			Bar.RefreshViewportPanelUI()
		end,
	})

	UI.CreateButton(pWin, pWin .. "BtnResetOverhead", {
		text    = "頭上表示を標準位置へ戻す",
		x       = 302,
		y       = 418,
		width   = 262,
		height  = 28,
		style   = "primary",
		tooltip = "全対象共通の頭上表示基準位置（HPバー・名前・詠唱ゲージ・発言の自動積み上げ基準）を標準位置（0）へリセットします",
		onClick = function()
			if OverheadText and OverheadText.ResetAllOffsets then
				OverheadText.ResetAllOffsets()
			end
			if Artemis and Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI then
				Artemis.SettingsMenu.RefreshUI()
			end
			Bar.RefreshViewportPanelUI()
		end,
	})

	UI.CreateLabel(pWin, pWin .. "HintLabel", {
		text   = "※最大ズームアウトに引いてから『ホイール視点固定: ON』にすると頭上バーがズレません",
		x      = 16,
		y      = 456,
		width  = 548,
		height = 20,
		color  = theme.TextSecondary,
	})

	Bar.ApplyViewportPreset(Bar.CurrentPresetId, Bar.CurrentAnchorId, false)
end

function Bar.ToggleViewportPanel()
	local pWin = Bar.ViewportPanelName
	if DoesWindowNameExist(pWin) then
		WindowSetShowing(pWin, false)
	end
	if Artemis.SettingsMenu and Artemis.SettingsMenu.OpenCategory then
		Artemis.SettingsMenu.OpenCategory("Screen", "viewport")
		return
	end
	if not DoesWindowNameExist(pWin) then
		Bar.InitViewportPanel()
	end
	local show = not WindowGetShowing(pWin)
	WindowSetShowing(pWin, show)
	if show then
		Bar.RefreshViewportPanelUI()
	end
end

function Bar.RefreshViewportPanelUI()
	if DoesWindowNameExist("SettingsWindow") and WindowGetShowing("SettingsWindow") and Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI then
		pcall(Artemis.SettingsMenu.RefreshUI)
	end
	local pWin = Bar.ViewportPanelName
	if not DoesWindowNameExist(pWin) then
		return
	end
	local UI = Artemis.UI
	local theme = Artemis.Config.Theme
	local sw, sh = Bar.GetScreenResolution()
	local _, _, fw, fh = Bar.GetCurrentViewportPixels()

	UI.SetText(
		pWin .. "StatusLabel",
		string.format("画面全体: %d x %d px", sw, sh),
		theme.TextPrimary
	)
	if DoesWindowNameExist(pWin .. "FieldStatusLabel") then
		UI.SetText(
			pWin .. "FieldStatusLabel",
			string.format("フィールド: %d x %d px", fw, fh),
			theme.TextAccent
		)
	end
	if UI.SetCardTooltip and DoesWindowNameExist(pWin .. "StatusCard") then
		UI.SetCardTooltip(pWin .. "StatusCard", Bar.GetViewportOverviewTooltip())
	end

	if Artemis.UILock then
		UI.SetButtonStyle(pWin .. "BtnFrameLock", "success", "全ガンプ固定: ON")
	else
		UI.SetButtonStyle(pWin .. "BtnFrameLock", "default", "全ガンプ固定: OFF")
	end

	if DoesWindowNameExist(pWin .. "BtnSnap") then
		if Interface and Interface.EnableSnapping then
			UI.SetButtonStyle(pWin .. "BtnSnap", "primary", "スナップ吸着: ON")
		else
			UI.SetButtonStyle(pWin .. "BtnSnap", "default", "スナップ吸着: OFF")
		end
	end

	if DoesWindowNameExist(pWin .. "BtnClamp") then
		if Artemis.ClampToScreen then
			UI.SetButtonStyle(pWin .. "BtnClamp", "success", "はみ出し禁止: ON")
		else
			UI.SetButtonStyle(pWin .. "BtnClamp", "default", "はみ出し禁止: OFF")
		end
	end

	if Bar.TopBarOffsetEnabled then
		UI.SetButtonStyle(pWin .. "BtnTopOffset", "success", "上バー余白: ON")
	else
		UI.SetButtonStyle(pWin .. "BtnTopOffset", "default", "上バー余白: OFF")
	end

	if Bar.ShowViewportGuide then
		UI.SetButtonStyle(pWin .. "BtnGuide", "primary", "境界枠ガイド: ON")
	else
		UI.SetButtonStyle(pWin .. "BtnGuide", "default", "境界枠ガイド: OFF")
	end

	for _, a in ipairs(Bar.AnchorModes) do
		local st = (a.id == Bar.CurrentAnchorId) and "primary" or "default"
		local aBtn = pWin .. "Anchor_" .. a.id
		UI.SetButtonStyle(aBtn, st, a.label)
		if UI.Buttons and UI.Buttons[aBtn] then
			UI.Buttons[aBtn].tooltip = Bar.GetAnchorDetailedTooltip(a.id)
		end
	end

	for _, p in ipairs(Bar.WidePresets) do
		local st = (p.id == Bar.CurrentPresetId) and "success" or "default"
		local pBtn = pWin .. "Preset_" .. p.id
		UI.SetButtonStyle(pBtn, st, p.label)
		if UI.Buttons and UI.Buttons[pBtn] then
			UI.Buttons[pBtn].tooltip = Bar.GetPresetDetailedTooltip(p.id)
		end
	end

	for _, p in ipairs(Bar.SquarePresets) do
		local st = (p.id == Bar.CurrentPresetId) and "success" or "default"
		local pBtn = pWin .. "Preset_" .. p.id
		UI.SetButtonStyle(pBtn, st, p.label)
		if UI.Buttons and UI.Buttons[pBtn] then
			UI.Buttons[pBtn].tooltip = Bar.GetPresetDetailedTooltip(p.id)
		end
	end

	if DoesWindowNameExist(pWin .. "BtnWheelLock") then
		local SM = Artemis and Artemis.SettingsMenu
		local wMode  = (SM and SM.GetMouseWheelMode and SM.GetMouseWheelMode()) or "zoom"
		local isZoom = (SM and SM.IsMouseWheelZoomEnabled and SM.IsMouseWheelZoomEnabled()) == true
		if wMode == "lock" then
			UI.SetButtonStyle(pWin .. "BtnWheelLock", "success", "ホイール視点固定: ON (固定中)")
		elseif wMode == "selflast" then
			UI.SetButtonStyle(pWin .. "BtnWheelLock", "primary", "ホイール視点固定: ON (自/ラス)")
		elseif wMode == "enemy" or wMode == "friend" then
			UI.SetButtonStyle(pWin .. "BtnWheelLock", "primary", "ホイール視点固定: ON (タゲ送り)")
		elseif not isZoom then
			UI.SetButtonStyle(pWin .. "BtnWheelLock", "primary", "ホイール視点固定: ON (カスタム)")
		else
			UI.SetButtonStyle(pWin .. "BtnWheelLock", "default", "ホイール視点固定: OFF (拡縮可)")
		end
	end
	if DoesWindowNameExist(pWin .. "BtnResetOverhead") then
		local isDef = true
		if OverheadText then
			local nOff = (OverheadText.GetNameOffsetY and OverheadText.GetNameOffsetY()) or 0
			local sOff = (OverheadText.GetBarOffsetY and OverheadText.GetBarOffsetY("self")) or 0
			local pOff = (OverheadText.GetBarOffsetY and OverheadText.GetBarOffsetY("player")) or 0
			isDef = (nOff == 0 and sOff == 0 and pOff == 0)
		end
		UI.SetButtonStyle(
			pWin .. "BtnResetOverhead",
			isDef and "default" or "primary",
			isDef and "頭上バー・名前: 標準位置 (済)" or "頭上バー・名前を標準位置へ戻す"
		)
	end
end

function Bar.ApplyTheme()
	Bar._LastMetricsKey = nil
	Bar._LastVaKey      = nil
	Bar.RefreshLanguageUI()
	Bar.UpdateMetrics()
	if Bar._VaBlinkActive and Bar.TickVaBlink then
		local nowT = (Artemis.Scheduler and tonumber(Artemis.Scheduler.TotalTime)) or 0
		Bar.TickVaBlink(0, nowT)
	end
end
