----------------------------------------------------------------
-- Artemis Unified Settings Menu ("SettingsWindow")
-- File: Modules/SettingsMenu.lua
--
-- Built 100% in Lua via Artemis.UI (Zero XML!).
-- Provides the 2-pane Unified Settings Window opened from the
-- Escape Main Menu ("ユーザー設定") or Actions.ToggleUserSettings().
-- Integrates Artemis.Settings module schemas with UO standard
-- Graphics, Sound, and Game Options for instant 1-click changes.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.SettingsMenu = Artemis.SettingsMenu or {}

local SM = Artemis.SettingsMenu
SM.WindowName = "SettingsWindow"
SM.WIN_W = 864
SM.WIN_H = 564
SM.SCALE_CHOICES = { 0.60, 0.70, 0.80, 0.90, 1.00 }
SM.DEFAULT_SCALE = 1.00
SM._CachedScale  = nil
SM.ActiveCategoryId = "Theme"
SM.ActiveSubTabs = {
	ChatLog = "self",
	Status  = "hud",
	System  = "control",
}
SM.MAX_SUBTABS = 5
SM.MAX_ROWS = 10
SM.MAX_CHOICES = 8
SM.MAX_PAGE_PILLS = 5
SM.ActivePages = SM.ActivePages or {}
SM._CurrentPageKey = "Theme"
SM._CurrentPage = 1
SM._CurrentTotalPages = 1

local function NormalizeMenuScale(raw)
	local v = tonumber(raw)
	if not v or v <= 0 then
		return SM.DEFAULT_SCALE
	end
	if v > 2.0 then
		v = v / 100.0
	end
	v = math.max(0.60, math.min(1.00, v))
	local best = SM.DEFAULT_SCALE
	local bestDiff = 999
	for _, c in ipairs(SM.SCALE_CHOICES) do
		local d = math.abs(v - c)
		if d < bestDiff then
			bestDiff = d
			best = c
		end
	end
	return best
end

function SM.GetMenuScale()
	if type(SM._CachedScale) == "number" and SM._CachedScale > 0 then
		return SM._CachedScale
	end
	local loaded = nil
	if Artemis and Artemis.DataStore and Artemis.DataStore.LoadNumber then
		loaded = Artemis.DataStore.LoadNumber("SettingsMenu_WindowScale", nil)
	end
	if loaded == nil and Interface and Interface.LoadNumber then
		loaded = Interface.LoadNumber("Artemis_SettingsWindowScalePct", nil)
	end
	SM._CachedScale = NormalizeMenuScale(loaded)
	return SM._CachedScale
end

function SM.GetEffectiveWindowScale(userScale)
	local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local desired = (tonumber(userScale) or SM.GetMenuScale()) * uiScale
	if (not Artemis or Artemis.ClampToScreen ~= false) and SystemData and SystemData.screenResolution then
		local sw = tonumber(SystemData.screenResolution.x) or 0
		local sh = tonumber(SystemData.screenResolution.y) or 0
		if sw > 240 and sh > 200 then
			local fitW = (sw - 8) / SM.WIN_W
			local fitH = (sh - 8) / SM.WIN_H
			desired = math.max(0.45, math.min(desired, fitW, fitH))
		end
	end
	return desired
end

function SM.ApplyScale(repositionIfNeeded, forceRefresh)
	local win = SM.WindowName
	if not DoesWindowNameExist(win) then
		return
	end
	local UI = Artemis.UI
	local effScale = SM.GetEffectiveWindowScale(SM.GetMenuScale())
	local uiScale  = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local sw = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 0
	local sh = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 0
	if sw <= 100 then sw = math.floor(1920 * uiScale + 0.5) end
	if sh <= 100 then sh = math.floor(1080 * uiScale + 0.5) end

	local savedX = Interface and Interface.LoadNumber and Interface.LoadNumber("ArtemisPosV3_" .. win .. "_X", nil) or nil
	local savedY = Interface and Interface.LoadNumber and Interface.LoadNumber("ArtemisPosV3_" .. win .. "_Y", nil) or nil
	local curSX, curSY = nil, nil
	if WindowGetShowing(win) then
		curSX, curSY = WindowGetScreenPosition(win)
	end

	if UI and UI.SetWindowScale then
		UI.SetWindowScale(win, effScale, forceRefresh == true)
	else
		WindowSetScale(win, effScale)
	end

	if repositionIfNeeded and UI and UI.Anchor then
		local pixelW = SM.WIN_W * effScale
		local pixelH = SM.WIN_H * effScale
		local targetSX, targetSY
		if curSX ~= nil and curSY ~= nil then
			targetSX = tonumber(curSX) or 0
			targetSY = tonumber(curSY) or 0
		elseif savedX ~= nil and savedY ~= nil and savedX >= 0 and savedY >= 0 and savedX < 3000 and savedY < 2000 then
			targetSX = savedX * uiScale
			targetSY = savedY * uiScale
		else
			targetSX = math.floor((sw - pixelW) * 0.5 + 0.5)
			targetSY = math.floor((sh - pixelH) * 0.5 + 0.5)
		end

		if not (Artemis and Artemis.UILock) then
			targetSX = math.max(0, math.min(targetSX, math.max(0, sw - pixelW)))
			targetSY = math.max(0, math.min(targetSY, math.max(0, sh - pixelH)))
		end

		local ux = math.floor((targetSX / uiScale) + 0.5)
		local uy = math.floor((targetSY / uiScale) + 0.5)
		UI.Anchor(win, "topleft", "Root", "topleft", ux, uy)
	end
end

function SM.SetMenuScale(val)
	local clean = NormalizeMenuScale(val)
	SM._CachedScale = clean
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
		Artemis.DataStore.SaveNumber("SettingsMenu_WindowScale", clean)
	end
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("Artemis_SettingsWindowScalePct", math.floor(clean * 100 + 0.5))
	end
	if Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
	end
	SM.ApplyScale(true, true)
	SM.RefreshUI()
end

-- Global SettingsWindow table for C++ & Default UI compatibility
SettingsWindow = SettingsWindow or {}
SettingsWindow.IGNORE_LIST_ALL  = 1
SettingsWindow.IGNORE_LIST_CONF = 2
local objFilterEnum = (SystemData and SystemData.Settings and SystemData.Settings.ObjectHandleFilter) or {}
SettingsWindow.ObjectHandles = {
	[1] = { tid = 1079457, id = (objFilterEnum.eDynamicFilter ~= nil)       and objFilterEnum.eDynamicFilter       or 0 },
	[2] = { tid = 1078368, id = (objFilterEnum.eCorpseFilter ~= nil)        and objFilterEnum.eCorpseFilter        or 1 },
	[3] = { tid = 1079458, id = (objFilterEnum.eNPCFilter ~= nil)           and objFilterEnum.eNPCFilter           or 2 },
	[4] = { tid = 1079459, id = (objFilterEnum.eNPCVendorFilter ~= nil)     and objFilterEnum.eNPCVendorFilter     or 3 },
	[5] = { tid = 1075672, id = (objFilterEnum.eMobileFilter ~= nil)        and objFilterEnum.eMobileFilter        or 4 },
	[6] = { tid = 1154804, id = (objFilterEnum.eItemsOnlyFilter ~= nil)     and objFilterEnum.eItemsOnlyFilter     or 5 },
	[7] = { tid = 1154805, id = (objFilterEnum.eLostItemsOnlyFilter ~= nil) and objFilterEnum.eLostItemsOnlyFilter or 6 },
}
SettingsWindow.NUM_OBJHANDLE_FILTERS = #SettingsWindow.ObjectHandles

local function ApplyEngineSettingsChange()
	if UserSettingsChanged then
		pcall(UserSettingsChanged)
	end
end

----------------------------------------------------------------
-- 0. Lua-Side Safety Features (War-Block Persistence, Wheel Lock & Criminal Dialog)
----------------------------------------------------------------
local function GetScrollEnum(go, name, fallback)
	if go and go[name] ~= nil then
		return go[name]
	end
	local s = SystemData and SystemData.Settings
	if s and s[name] ~= nil then
		return s[name]
	end
	return fallback
end

function SM.GetMouseWheelMode()
	local go = SystemData and SystemData.Settings and SystemData.Settings.GameOptions
	if not go then
		return "zoom"
	end

	local up         = go.mouseScrollUpAction
	local down       = go.mouseScrollDownAction
	local msZoomIn   = GetScrollEnum(go, "MOUSESCROLL_ZOOM_IN_CAMERA", 1)
	local msZoomOut  = GetScrollEnum(go, "MOUSESCROLL_ZOOM_OUT_CAMERA", 2)
	local msNextFrd  = GetScrollEnum(go, "MOUSESCROLL_TARGET_NEXT_FRIENDLY", 3)
	local msLastFrd  = GetScrollEnum(go, "MOUSESCROLL_TARGET_LAST_FRIENDLY", 4)
	local msNextEnm  = GetScrollEnum(go, "MOUSESCROLL_TARGET_NEXT_ENEMY", 5)
	local msLastEnm  = GetScrollEnum(go, "MOUSESCROLL_TARGET_LAST_ENEMY", 6)
	local msNone     = GetScrollEnum(go, "MOUSESCROLL_NONE", 14)

	if up == msNone and down == msNone then
		return "lock"
	end
	if (up == msZoomIn and down == msZoomOut) or (up == msZoomOut and down == msZoomIn) then
		return "zoom"
	end
	if (up == msLastEnm and down == msNextEnm) or (up == msNextEnm and down == msLastEnm) then
		return "enemy"
	end
	if (up == msLastFrd and down == msNextFrd) or (up == msNextFrd and down == msLastFrd) then
		return "friend"
	end
	return "other"
end

function SM.SetMouseWheelMode(mode, skipSave)
	local go = SystemData and SystemData.Settings and SystemData.Settings.GameOptions
	if not go then return end

	local msZoomIn  = GetScrollEnum(go, "MOUSESCROLL_ZOOM_IN_CAMERA", 1)
	local msZoomOut = GetScrollEnum(go, "MOUSESCROLL_ZOOM_OUT_CAMERA", 2)
	local msNextFrd = GetScrollEnum(go, "MOUSESCROLL_TARGET_NEXT_FRIENDLY", 3)
	local msLastFrd = GetScrollEnum(go, "MOUSESCROLL_TARGET_LAST_FRIENDLY", 4)
	local msNextEnm = GetScrollEnum(go, "MOUSESCROLL_TARGET_NEXT_ENEMY", 5)
	local msLastEnm = GetScrollEnum(go, "MOUSESCROLL_TARGET_LAST_ENEMY", 6)
	local msNone    = GetScrollEnum(go, "MOUSESCROLL_NONE", 14)

	local nextUp   = go.mouseScrollUpAction
	local nextDown = go.mouseScrollDownAction
	if mode == "lock" then
		nextUp   = msNone
		nextDown = msNone
	elseif mode == "zoom" then
		nextUp   = msZoomIn
		nextDown = msZoomOut
	elseif mode == "enemy" then
		nextUp   = msLastEnm
		nextDown = msNextEnm
	elseif mode == "friend" then
		nextUp   = msLastFrd
		nextDown = msNextFrd
	else
		return
	end

	local changed = (go.mouseScrollUpAction ~= nextUp) or (go.mouseScrollDownAction ~= nextDown)
	go.mouseScrollUpAction   = nextUp
	go.mouseScrollDownAction = nextDown

	if not skipSave and Interface and Interface.SaveString then
		Interface.SaveString("Artemis_MouseWheelMode", tostring(mode))
	end
	if changed then
		ApplyEngineSettingsChange()
	end
	if Artemis and Artemis.ControlBar and Artemis.ControlBar.RefreshViewportPanelUI then
		Artemis.ControlBar.RefreshViewportPanelUI()
	end
end

function SM.MakeMouseWheelOption(numStr)
	return {
		key             = "MouseWheelMode",
		label           = numStr .. " マウスホイール動作（視点ロック）",
		shortDesc       = "誤ホイールでのカメラ拡縮・頭上ズレ防止",
		desc            = "フィールド上でのマウスホイール回転動作を切り替えます。『視点固定』を選ぶとホイール回転によるカメラのズームイン・アウトが無効になり、最大ズームアウト等に合わせた視点と頭上HPバー・名前の位置ズレを完全に防げます。",
		type            = "choice",
		choices         = { "lock", "zoom", "enemy", "friend" },
		choiceBtnWidth  = 78,
		choiceBtnGap    = 4,
		choiceFontScale = 0.78,
		getValue       = function()
			return SM.GetMouseWheelMode()
		end,
		setValue       = function(val)
			SM.SetMouseWheelMode(tostring(val or "lock"), false)
		end,
		formatChoice   = function(c)
			if c == "lock"   then return "視点固定" end
			if c == "zoom"   then return "カメラ拡縮" end
			if c == "enemy"  then return "敵タゲ送り" end
			if c == "friend" then return "味方タゲ" end
			return tostring(c)
		end,
		formatChoiceTooltip = function(c)
			if c == "lock" then
				return "【視点固定（推奨）】\nフィールドでのマウスホイール回転を無効化し、カメラ倍率（ズーム状態）と頭上HPバー・名前の位置を完全に固定します。"
			elseif c == "zoom" then
				return "【カメラ拡縮（標準）】\nマウスホイール上下でフィールドカメラをズームイン・ズームアウトします。好みの引き具合に調整したあと『視点固定』に切り替える使い方がおすすめです。"
			elseif c == "enemy" then
				return "【敵タゲ送り】\nカメラズームを固定したまま、マウスホイール上下で次・前の敵対ターゲットを切り替えます。"
			elseif c == "friend" then
				return "【味方タゲ送り】\nカメラズームを固定したまま、マウスホイール上下で次・前の味方ターゲットを切り替えます。"
			end
			return ""
		end,
	}
end

function SM.InitSafetySettingsAndEvents()
	local go = SystemData and SystemData.Settings and SystemData.Settings.GameOptions
	if go and Interface and Interface.LoadBoolean then
		go.noWarOnPets     = Interface.LoadBoolean("noWarOnPets", true)
		go.noWarOnParty    = Interface.LoadBoolean("noWarOnParty", true)
		go.noWarOnFriendly = Interface.LoadBoolean("noWarOnFriendly", true)
	end
	if go and Interface and Interface.LoadString then
		local savedWheel = Interface.LoadString("Artemis_MouseWheelMode", "")
		if savedWheel == "lock" or savedWheel == "zoom" or savedWheel == "enemy" or savedWheel == "friend" then
			SM.SetMouseWheelMode(savedWheel, true)
		end
	end

	if SystemData and SystemData.Events and SystemData.Events.OPEN_CRIMINAL_NOTIFICATION_GUMP then
		Interface = Interface or {}
		Interface.ShowCriminalNotificationGump = SM.ShowCriminalConfirmDialog
		WindowRegisterEventHandler("Root", SystemData.Events.OPEN_CRIMINAL_NOTIFICATION_GUMP, "Interface.ShowCriminalNotificationGump")
	end
end

function SM.ShowCriminalConfirmDialog()
	local win = "ArtemisCriminalConfirmWindow"
	local UI = Artemis.UI
	if not UI then
		if AcceptCriminalNotification then
			pcall(AcceptCriminalNotification)
		end
		return
	end

	if not DoesWindowNameExist(win) then
		local theme = (Artemis.Config and Artemis.Config.Theme) or {}
		UI.CreateWindow({
			name     = win,
			width    = 360,
			height   = 134,
			point    = "center",
			x        = 0,
			y        = 0,
			visible  = false,
			movable  = true,
			savePos  = false,
			onRClick = function()
				WindowSetShowing(win, false)
			end,
		})

		UI.CreateLabel(win, win .. "Title", {
			text      = "警告：犯罪行為の確認",
			x         = 16,
			y         = 10,
			width     = 320,
			height    = 22,
			fontScale = 0.86,
			wordWrap  = false,
			color     = theme.TextWarning or { r = 251, g = 191, b = 36 },
		})

		UI.CreateDivider(win, win .. "Div", {
			x      = 14,
			y      = 34,
			width  = 332,
			height = 1,
		})

		UI.CreateLabel(win, win .. "Body", {
			text      = "この行動をとると犯罪者（灰色）フラグが付く可能性があります。実行しますか？",
			x         = 16,
			y         = 46,
			width     = 328,
			height    = 36,
			fontScale = 0.78,
			wordWrap  = true,
			color     = theme.TextPrimary,
		})

		UI.CreateButton(win, win .. "BtnOK", {
			text    = "実行する (OK)",
			x       = 44,
			y       = 92,
			width   = 128,
			height  = 28,
			style   = "danger",
			onClick = function()
				WindowSetShowing(win, false)
				if AcceptCriminalNotification then
					pcall(AcceptCriminalNotification)
				end
			end,
		})

		UI.CreateButton(win, win .. "BtnCancel", {
			text    = "キャンセル",
			x       = 188,
			y       = 92,
			width   = 128,
			height  = 28,
			style   = "default",
			onClick = function()
				WindowSetShowing(win, false)
			end,
		})
	end

	WindowSetShowing(win, true)
end

----------------------------------------------------------------
-- 1. Category Definitions & Dynamic Option Providers
----------------------------------------------------------------
SM.Categories = {
	-- Group A: Artemis UI Modules
	{
		id            = "Theme",
		group         = "artemis",
		title         = "外観テーマ・配色",
		headerTitle   = "外観テーマ・ガンプ配色設定（全ウィンドウ一括・即時反映）",
		isImplemented = true,
	},
	{
		id            = "Container",
		group         = "artemis",
		title         = "コンテナ / バックパック",
		headerTitle   = "コンテナ / バックパック設定（全バッグ共通・即時反映）",
		isImplemented = true,
	},
	{
		id            = "Paperdoll",
		group         = "artemis",
		title         = "ペーパードール",
		headerTitle   = "ペーパードール設定（立ち絵サイズ・関連ウィンドウ）",
		isImplemented = true,
	},
	{
		id            = "System",
		group         = "artemis",
		title         = "画面・ウィンドウ制御",
		headerTitle   = "画面・ウィンドウ制御（位置ロック・システム監視・共有テンプレ・切断防止＆再接続）",
		isImplemented = true,
		subTabs       = {
			{
				id      = "control",
				title   = "画面・ロック制御",
				tooltip = "ウィンドウ位置固定ロック、スナップ吸着、フィールド描画領域（Viewport）、設定画面サイズを設定します。",
			},
			{
				id      = "monitor",
				title   = "システム監視 (FPS)",
				tooltip = "FPS・WD(メモリ)・応答時間・通信キュー監視ガジェットの表示、不透明度（透過設定）、表示倍率（50〜110%）、枠なし・配置方向を設定します。",
			},
			{
				id      = "templates",
				title   = "画面テンプレ (共有)",
				tooltip = "マップ・PD・バックパック・画面サイズ・各ガジェットの座標と倍率を最大3枠の共有テンプレートに保存し、別アカウントや別キャラでもワンクリックで同じ配置を再現します。",
			},
			{
				id      = "session",
				title   = "切断防止・再接続",
				tooltip = "無操作警告（約19分）受信時の動作（モダン警告窓／自動通信維持／自動AFK）、通信切断画面からのスマート再接続、AFK切断防止の詳細を設定します。",
			},
		},
	},
	{
		id            = "Status",
		group         = "artemis",
		title         = "ステータス / ホットバー",
		headerTitle   = "ペットHPバー・移動型ターゲット・カレントターゲットHUD・ホットバー管理",
		isImplemented = true,
		subTabs       = {
			{ id = "hud",    title = "ペット・移動ターゲット・HPバー", tooltip = "ペットHPバードック・移動型ターゲット・引き抜きHPバー・カレントターゲットHUDの表示とフィルター設定" },
			{ id = "hotbar", title = "ホットバー管理",                 tooltip = "全ホットバーの一括ロック・表示サイズ倍率・呪文パレットの管理" },
		},
	},
	{
		id            = "PartySync",
		group         = "artemis",
		title         = "パーティ / ターゲット共有",
		headerTitle   = "パーティ専用ドック・招待ブロック・ターゲット共有・3レイヤー矢印設定",
		isImplemented = true,
		subTabs       = {
			{ id = "dock",  title = "ドック・招待ブロック", tooltip = "パーティドックの列数・拡大率・2階建て下段帯・4モード迷惑招待ブロック設定" },
			{ id = "sync",  title = "ターゲット共有・追従", tooltip = "Focus HUD・特定攻撃トリガー自動コール・オートアシスト（誤爆防止ガード付き）設定" },
			{ id = "arrow", title = "フィールド矢印",       tooltip = "頭上ロックオン・足元360度リング・画面外追跡の3レイヤー矢印表示とサイズ設定" },
		},
	},
	{
		id            = "PetLore",
		group         = "artemis",
		title         = "ペット / 動物学・育成",
		headerTitle   = "動物学（ロア厳選・ピン比較・UO-CAH併記）・育成ゲージ・強化プランナー設定",
		isImplemented = true,
	},
	{
		id            = "ChatLog",
		group         = "artemis",
		title         = "頭上表示 / ハンドル",
		headerTitle   = "対象別（自分 / 他プレイヤー / モンスター・NPC）の頭上表示・ゲージ・ハンドル設定",
		isImplemented = true,
		subTabs       = {
			{ id = "self",   title = "自分",         tooltip = "自キャラの発言・詠唱・名前・ステータスバー（上下位置）・詠唱ゲージ設定" },
			{ id = "player", title = "他プレイヤー", tooltip = "他プレイヤーの発言・詠唱・名前・ステータスバー（上下位置）・詠唱ゲージ設定" },
			{ id = "npc",    title = "NPC・モンス",  tooltip = "モンスター・NPC・ペットの発言・詠唱・名前・ステータスバー・死体名設定" },
			{ id = "common", title = "頭上共通",     tooltip = "頭上チャット秒数・呪文詠唱表示時間・ダメージ数字・全体倍率設定" },
			{ id = "handle", title = "ハンドル",     tooltip = "Ctrl+Shift オブジェクトハンドルの透明度・最大表示数・重なり整列・開封死体チェック・ピン留め設定" },
		},
	},
	{
		id            = "Entertainment",
		group         = "artemis",
		title         = "エンタメ / 遊び",
		headerTitle   = "エンタメ＆冒険ハブ設定（コンボ演出・実績＆名所スタンプ・酒場ダイス・撮影）",
		isImplemented = true,
	},
	{
		id            = "ActionGate",
		group         = "artemis",
		title         = "エージェント / 回収",
		headerTitle   = "統合エージェント＆ActionGate設定（整理・補充・自動売買・装備・地面回収）",
		isImplemented = true,
	},

	-- Group B: UO Standard Engine Settings
	{
		id            = "UOGraphics",
		group         = "uo",
		title         = "グラフィック・表示",
		headerTitle   = "グラフィック・フィールド表示設定（UOクライアント標準設定）",
		isImplemented = true,
	},
	{
		id            = "UOSound",
		group         = "uo",
		title         = "サウンド・音量",
		headerTitle   = "サウンド・音量設定（マスター / 効果音 / BGM / 足音）",
		isImplemented = true,
	},
	{
		id            = "UOGameOptions",
		group         = "uo",
		title         = "ゲーム操作・安全設定",
		headerTitle   = "ゲーム操作・ターゲット・誤攻撃防止設定",
		isImplemented = true,
	},
	{
		id            = "UOKeybindings",
		group         = "uo",
		title         = "キー割り当て",
		headerTitle   = "キーボードショートカット・マウスホイール割り当て",
		isImplemented = false,
	},
}

function SM.GetOptionsForCategory(catId)
	local list = {}

	if catId == "Theme" then
		local TM = Artemis.Theme
		local presetShortMap = {
			blue     = "ブルー",
			obsidian = "ブラック",
			beige    = "ベージュ",
			umber    = "ブラウン",
			crimson  = "レッド",
			jade     = "グリーン",
			amethyst = "パープル",
		}
		table.insert(list, {
			key            = "PresetId",
			label          = "① ガンプ配色テーマプリセット",
			shortDesc      = "チャット・ペーパードール・カバン・ホットバー等の背景色を即時切替",
			desc           = "全ガンプ（チャット・ペーパードール・バックパック・ホットバー・ステータス・設定画面等）の配色テーマを一括で切り替えます。頂点カラー乗算方式のため描画性能（FPS）やメモリ負荷への影響は一切ありません。",
			type           = "string",
			choices        = { "blue", "obsidian", "beige", "umber", "crimson", "jade", "amethyst" },
			choiceRows     = 2,
			choicePerRow   = 4,
			choiceBtnWidth = 138,
			choiceBtnGap   = 8,
			getValue       = function()
				return (TM and TM.CurrentPresetId) or "blue"
			end,
			setValue       = function(val)
				if TM and TM.SetPreset then
					TM.SetPreset(val)
				end
			end,
			formatChoice   = function(c)
				return presetShortMap[c] or tostring(c)
			end,
			formatChoiceTooltip = function(c)
				local p = TM and TM.Presets and TM.Presets[c]
				if p then
					return "【" .. p.name .. "】\n" .. p.desc
				end
				return nil
			end,
		})
		table.insert(list, {
			key            = "BgOpacity",
			label          = "② ガンプ背景の濃さ（不透明度）",
			shortDesc      = "ウィンドウ・ガジェット背景の不透明度を調整（50%〜100%）",
			desc           = "ガンプ背景パネルの不透明度（濃さ）を一括調整します。フィールドの視界をしっかり透かしたい場合は 50%〜78%、文字やアイコンをくっきり見せたい場合は 86%〜100% がおすすめです（FPSシステム監視ガジェットの自動透過にも連動します）。",
			type           = "number",
			choices        = { 0.50, 0.65, 0.78, 0.86, 0.92, 1.00 },
			choiceBtnWidth = 48,
			choiceBtnGap   = 4,
			getValue       = function()
				local cur = (TM and tonumber(TM.BgOpacity)) or 0.92
				local best, bestDiff = 0.92, 999
				for _, c in ipairs({ 0.50, 0.65, 0.78, 0.86, 0.92, 1.00 }) do
					local d = math.abs(cur - c)
					if d < bestDiff then
						bestDiff = d
						best = c
					end
				end
				return best
			end,
			setValue       = function(val)
				if TM and TM.SetBgOpacity then
					TM.SetBgOpacity(tonumber(val) or 0.92)
				end
			end,
			formatChoice   = function(c)
				return string.format("%d%%", math.floor((tonumber(c) or 0.92) * 100 + 0.5))
			end,
		})
		table.insert(list, {
			key            = "SlotGlow",
			label          = "③ スロット背面のスポットライト",
			shortDesc      = "ホットバー・装備枠の中央スポットライト強度",
			desc           = "ホットバーやペーパードール装備スロット背面の丸い光彩グラデーションの強さを調整します。『オフ』にすると完全フラットなスロット背景になります。",
			type           = "number",
			choices        = { 0.00, 0.45, 0.95, 1.00 },
			choiceBtnWidth = 68,
			choiceBtnGap   = 5,
			getValue       = function()
				return (TM and TM.SlotGlow) or 0.95
			end,
			setValue       = function(val)
				if TM and TM.SetSlotGlow then
					TM.SetSlotGlow(tonumber(val) or 0.95)
				end
			end,
			formatChoice   = function(c)
				local v = tonumber(c) or 0
				if v <= 0.01 then return "オフ" end
				if v < 0.70 then return "ソフト" end
				if v < 0.98 then return "ノーマル" end
				return "ハイ"
			end,
		})
		table.insert(list, {
			key            = "BorderTone",
			label          = "④ ウィンドウ・スロット枠線のコントラスト",
			shortDesc      = "外枠・カード枠・スロット枠線の明るさ調整",
			desc           = "全ウィンドウの外枠・カード境界線・スロット枠線のコントラスト（明るさ）を3段階で調整します。",
			type           = "number",
			choices        = { 0.78, 1.00, 1.28 },
			choiceBtnWidth = 74,
			choiceBtnGap   = 6,
			getValue       = function()
				return (TM and TM.BorderTone) or 1.00
			end,
			setValue       = function(val)
				if TM and TM.SetBorderTone then
					TM.SetBorderTone(tonumber(val) or 1.00)
				end
			end,
			formatChoice   = function(c)
				local v = tonumber(c) or 1.0
				if v < 0.90 then return "ソフト" end
				if v > 1.12 then return "シャープ" end
				return "ノーマル"
			end,
		})
		table.insert(list, {
			key        = "ResetTheme",
			label      = "⑤ テーマ・カラー設定のリセット",
			shortDesc  = "ブルー（標準設定）へ一括リセット",
			desc       = "テーマプリセット・背景の濃さ・スポットライト・枠線コントラストをすべて初期状態（ブルー）に戻します。",
			type       = "action",
			actionText = "リセット",
			onAction   = function()
				if TM and TM.ResetToDefault then
					TM.ResetToDefault()
				end
			end,
		})
		return list
	end

	if catId == "Container" or catId == "Paperdoll" then
		local schema = Artemis.Settings and Artemis.Settings.GetModuleSchema and Artemis.Settings.GetModuleSchema(catId)
		if schema and type(schema.options) == "table" then
			for _, opt in ipairs(schema.options) do
				table.insert(list, {
					key        = opt.key,
					label      = opt.label,
					shortDesc  = opt.shortDesc,
					desc       = opt.desc,
					type       = opt.type,
					choices    = opt.choices,
					getValue   = function()
						return Artemis.Settings.Get(catId, opt.key, opt.default)
					end,
					setValue   = function(val)
						Artemis.Settings.Set(catId, opt.key, val)
					end,
					formatChoice = function(c)
						if catId == "Container" and opt.key == "BackpackSplitTopRows" then
							return tostring(c) .. "行"
						elseif catId == "Paperdoll" and opt.key == "WindowScale" then
							return string.format("%d%%", math.floor((tonumber(c) or 1.0) * 100 + 0.5))
						elseif catId == "Paperdoll" and opt.key == "AvatarScale" then
							return string.format("%.1f", tonumber(c) or 0.8)
						end
						return tostring(c)
					end,
				})
			end
		end
		if catId == "Paperdoll" then
			table.insert(list, {
				key        = "OpenPropWin",
				label      = "③ キャラクタープロパティ画面",
				shortDesc  = "ステータス・抵抗・戦闘プロパティ一覧",
				desc       = "ステータス・5属性抵抗・命中/回避・速度・FC/FCR等の詳細な戦闘プロパティ一覧ウィンドウを開閉します。",
				type       = "action",
				actionText = "プロパティ開閉",
				onAction   = function()
					if PaperdollWindow and PaperdollWindow.ToggleCharacterSheet then
						PaperdollWindow.ToggleCharacterSheet()
					end
				end,
			})
			table.insert(list, {
				key        = "OpenSkillsWin",
				label      = "④ スキル一覧画面",
				shortDesc  = "スキルの確認・使用・ロック切替画面",
				desc       = "全スキルの現在値/上限値確認・スキル使用・ホットバー登録・上昇/下降/ロック設定ウィンドウを開閉します。",
				type       = "action",
				actionText = "スキル一覧開閉",
				onAction   = function()
					if PaperdollWindow and PaperdollWindow.ToggleSkillsWindow then
						PaperdollWindow.ToggleSkillsWindow()
					end
				end,
			})
		end
		return list
	end

	if catId == "System" then
		local subTab = (SM.ActiveSubTabs and SM.ActiveSubTabs.System) or "control"
		if subTab == "session" then
			local SL  = Artemis.SmartLogout
			local AFK = Artemis.AFK

			table.insert(list, {
				key             = "IdleWarnMode",
				label           = "① 無操作警告（約19分）受信時の動作",
				shortDesc       = "残り60秒カウント警告窓 / ポップアップなし自動維持 / 自動AFK移行",
				desc            = "約19分間操作がない際にサーバーから届く無操作警告（Packet 0x53 Reason 7）への応答方式を選択します。\n"
					.. "・【警告窓を表示（推奨）】：残り60秒カウントダウン付きのモダン警告窓を表示します。［プレイ継続］だけでなく［X］や右クリックで閉じた際も自動で無音応答パケット(0xB8)を送信するため、『OKを押したのに1分後に切断される』標準UIの罠を完全に解消します。\n"
					.. "・【自動通信維持】：警告を受信した瞬間にポップアップを出さず、裏でハイド維持・無音Keep-Alive(0xB8)を自動送信して接続を維持します。\n"
					.. "・【自動AFK移行】：警告を受信した瞬間に自動的にAFKモードをONへ切り替えます。",
				type            = "choice",
				choices         = { "dialog", "auto_keepalive", "auto_afk" },
				choiceBtnWidth  = 92,
				choiceBtnGap    = 4,
				choiceFontScale = 0.80,
				getValue        = function()
					return (SL and SL.GetIdleWarnMode and SL.GetIdleWarnMode()) or "dialog"
				end,
				setValue        = function(val)
					if SL and SL.SetIdleWarnMode then
						SL.SetIdleWarnMode(val)
					end
					if AFK and AFK.RegisterActionData then
						AFK.RegisterActionData()
					end
				end,
				formatChoice    = function(c)
					if c == "auto_keepalive" then return "自動通信維持" end
					if c == "auto_afk"       then return "自動AFK移行" end
					return "警告窓を表示"
				end,
				formatChoiceTooltip = function(c)
					if c == "auto_keepalive" then
						return "【自動通信維持（ポップアップなし）】\nサーバーから無操作警告が届いた瞬間、画面を塞ぐダイアログを出さずに無音・ハイド維持のまま応答パケット(0xB8)を自動送信し、タイマーをリセットします。"
					elseif c == "auto_afk" then
						return "【自動AFK移行】\nサーバーから無操作警告が届いた瞬間、自動的にハイド維持AFKモードをONにして継続的な自動切断防止へ移行します。"
					end
					return "【警告窓を表示（初期値・推奨）】\n残り60秒のライブカウントダウンゲージ付き警告ダイアログを表示します。\n［プレイ継続］［AFKモードON］［スマートログアウト］を1クリックで選択でき、［X］や右クリックで閉じた際も必ず切断回避通信を送信します。"
				end,
			})

			table.insert(list, {
				key             = "DisconnectStyle",
				label           = "② 通信切断時のダイアログ表示方式",
				shortDesc       = "PW再入力不要のスマート再接続（キャラ選択直行）と標準画面を切替",
				desc            = "サーバーから切断された際（無操作タイムアウト・回線瞬断・サーバー再起動等）のダイアログ表示を選択します。\n"
					.. "・【スマート再接続（推奨）】：開いたまま残っていた無操作警告窓を自動消去して重複を防ぎ、検知時刻・切断理由とともに［同シャードのキャラ選択へ再接続（PW入力不要）］［シャード選択へ移動］［アカウントID選択へ戻る］をワンクリック実行できます。\n"
					.. "・【オリジナル】：UO標準の『ネットワークエラー / 接続が切断されました。』ダイアログを表示します（警告窓の重複残存は自動で整理されます）。",
				type            = "choice",
				choices         = { "artemis", "standard" },
				choiceBtnWidth  = 108,
				choiceBtnGap    = 6,
				choiceFontScale = 0.80,
				getValue        = function()
					return (SL and SL.GetDisconnectStyle and SL.GetDisconnectStyle()) or "artemis"
				end,
				setValue        = function(val)
					if SL and SL.SetDisconnectStyle then
						SL.SetDisconnectStyle(val)
					end
				end,
				formatChoice    = function(c)
					return (c == "standard") and "オリジナル" or "スマート再接続"
				end,
			})

			table.insert(list, {
				key       = "AFKEnabledNow",
				label     = "③ ハイド維持AFKモード（自動切断防止）",
				shortDesc = "無音通信(0xB8)でハイド・ステルスを破らず自動切断を常時防止",
				desc      = "ONにするとハイド（Hiding / Stealth）を一切解除しない無音プロフィール通信（Packet 0xB8）を定期送信し、長時間の離席でも自動切断を防ぎます（上部コントロールバーの［AFK］ボタンや行動アイコン 5704 からも切替可能）。",
				type      = "boolean",
				getValue  = function()
					return (AFK and AFK.Enabled) == true
				end,
				setValue  = function(val)
					if AFK and AFK.SetEnabled then
						AFK.SetEnabled(val == true)
					end
				end,
			})

			table.insert(list, {
				key            = "AFKIntervalSec",
				label          = "④ AFK中の Keep-Alive 自動送信間隔",
				shortDesc      = "60秒 〜 240秒間隔（サーバー無操作閾値19分より十分短い3分が推奨）",
				desc           = "AFKモード稼働中に無音Keep-Aliveパケット(0xB8)を自動送信する間隔を設定します。標準の180秒（3分間隔）で負荷ゼロかつ確実に切断を防止できます。",
				type           = "number",
				choices        = { 60, 120, 180, 240 },
				choiceBtnWidth = 54,
				choiceBtnGap   = 5,
				getValue       = function()
					local cur = tonumber(AFK and AFK.KeepAliveInterval) or 180
					local best, bestDiff = 180, 999
					for _, c in ipairs({ 60, 120, 180, 240 }) do
						local d = math.abs(cur - c)
						if d < bestDiff then
							bestDiff = d
							best = c
						end
					end
					return best
				end,
				setValue       = function(val)
					if AFK then
						AFK.KeepAliveInterval = tonumber(val) or 180
						AFK.KeepAliveDelta    = 0
						if AFK.SaveSettings then AFK.SaveSettings() end
						if AFK.RegisterActionData then AFK.RegisterActionData() end
						if AFK.UpdateBannerUI then AFK.UpdateBannerUI() end
					end
				end,
				formatChoice   = function(c)
					return string.format("%d秒", tonumber(c) or 180)
				end,
			})

			table.insert(list, {
				key       = "AFKAutoHide",
				label     = "⑤ AFK開始時の自動ハイド (Hiding) ＆ 再ハイド",
				shortDesc = "AFK開始時および姿が現れた際に自動で Hiding スキルを実行",
				desc      = "ONにすると、AFKモードを開始した瞬間に自動で戦闘モードを解除して Hiding スキルを実行し、万一ハイドが解けた際も定期的に再ハイドを試みます。",
				type      = "boolean",
				getValue  = function()
					return (not AFK) or (AFK.AutoHide ~= false)
				end,
				setValue  = function(val)
					if AFK then
						AFK.AutoHide = (val == true)
						if AFK.SaveSettings then AFK.SaveSettings() end
						if AFK.RegisterActionData then AFK.RegisterActionData() end
					end
				end,
			})

			table.insert(list, {
				key             = "AFKVisualMode",
				label           = "⑥ AFK稼働バナー ＆ 自キャラ頭上タイマー表示",
				shortDesc       = "画面上部バナーと自分だけに見える頭上 [AFK MM:SS] 表示の切替",
				desc            = "AFKモード稼働中の視覚インジケーター（画面上部の稼働ステータスバナー、およびクライアントローカル専用の頭上経過時間表示※ハイド解除なし）の表示方法を選択します。",
				type            = "choice",
				choices         = { "both", "banner", "overhead", "none" },
				choiceBtnWidth  = 66,
				choiceBtnGap    = 4,
				choiceFontScale = 0.80,
				getValue        = function()
					local b = (not AFK) or (AFK.ShowBanner ~= false)
					local o = (not AFK) or (AFK.ShowOverhead ~= false)
					if b and o then return "both" end
					if b then return "banner" end
					if o then return "overhead" end
					return "none"
				end,
				setValue        = function(val)
					if AFK then
						AFK.ShowBanner   = (val == "both" or val == "banner")
						AFK.ShowOverhead = (val == "both" or val == "overhead")
						if AFK.SaveSettings then AFK.SaveSettings() end
						if AFK.RegisterActionData then AFK.RegisterActionData() end
						if AFK.UpdateBannerUI then AFK.UpdateBannerUI() end
					end
				end,
				formatChoice    = function(c)
					if c == "banner"   then return "バナーのみ" end
					if c == "overhead" then return "頭上のみ" end
					if c == "none"     then return "非表示" end
					return "両方表示"
				end,
			})

			table.insert(list, {
				key         = "PreviewIdleWarn",
				label       = "⑦ 無操作警告ダイアログのプレビュー確認",
				shortDesc   = "19分待たずに刷新後の60秒カウントダウン警告窓をその場で確認",
				desc        = "実際に19分間無操作で待たなくても、刷新された『無操作による自動切断の警告』モーダル（ライブ60秒カウントダウン・継続通信・AFK移行ボタン）を今すぐ画面上にプレビュー表示して動作確認できます。",
				type        = "action",
				actionText  = "プレビュー表示",
				actionStyle = "primary",
				onAction    = function()
					if SL and SL.OpenIdleWarning then
						SL.OpenIdleWarning(true)
					end
				end,
			})

			return list
		end

		if subTab == "templates" then
			local LT = Artemis.LayoutTemplates
			local numIcons = { "①", "②", "③" }
			for sIdx = 1, 3 do
				local slotIdxCopy = sIdx
				local slot = (LT and LT.GetSlot and LT.GetSlot(slotIdxCopy)) or {
					name    = "テンプレート " .. tostring(slotIdxCopy),
					hasData = false,
					summary = "未保存（現在配置・サイズ・倍率を記録可能）",
					savedAt = "",
				}
				local isArmed  = (LT and LT.IsSaveConfirmArmed and LT.IsSaveConfirmArmed(slotIdxCopy)) == true
				local hasData  = (slot.hasData == true)
				local dispDesc = (hasData and slot.summary and slot.summary ~= "")
					and slot.summary
					or "未保存（［現在配置で更新］で全配置・倍率を保存）"
				local savedLine = (hasData and slot.savedAt and slot.savedAt ~= "")
					and ("最終更新: " .. tostring(slot.savedAt) .. "\n")
					or ""

				table.insert(list, {
					key             = "TplSlot" .. tostring(slotIdxCopy),
					label           = string.format("%s %s", numIcons[slotIdxCopy] or "", tostring(slot.name or ("テンプレート " .. slotIdxCopy))),
					shortDesc       = dispDesc,
					desc            = savedLine
						.. "マップ・PD・バックパック・画面領域（Viewport）・プレイヤーHUD・ターゲットHUD・バフバー・頭上バー・ペット窓・移動ターゲット・パーティ窓・チャット窓・ホットバーの【座標・開閉・ロック・サイズ・表示倍率】と【ホットバー全スロットのキー割当】を一括で全アカウント共有保存／復元します。\n"
						.. "※保存時はホットバーの登録アイコン（呪文・アイテム等）は保存せず破棄し、読み込み時はキー割当（競合解除含む）をすべて再マップします。",
					type            = "choice_action",
					choices         = { "save" },
					choiceBtnWidth  = 124,
					choiceFontScale = 0.80,
					actionBtnWidth  = 92,
					actionFontScale = 0.82,
					getValue        = function()
						return "save"
					end,
					formatChoice    = function()
						if LT and LT.IsSaveConfirmArmed and LT.IsSaveConfirmArmed(slotIdxCopy) then
							return "もう一度で保存"
						end
						return "現在配置で更新"
					end,
					getChoiceStyle  = function()
						if LT and LT.IsSaveConfirmArmed and LT.IsSaveConfirmArmed(slotIdxCopy) then
							return "warning"
						end
						return "primary"
					end,
					formatChoiceTooltip = function()
						return string.format(
							"【%s を現在の画面配置・倍率・キー割当で更新】\n現在開いているキャラクターの画面サイズ・各ガジェットの座標・サイズ・倍率、およびホットバーのキー割当を保存します（スロット内のアイコンは保存せず破棄します）。\n（保存済みの枠は誤上書き防止のため2回クリックで確定します）",
							tostring(slot.name or ("テンプレート " .. slotIdxCopy))
						)
					end,
					setValue        = function()
						if LT and LT.SaveTemplate then
							LT.SaveTemplate(slotIdxCopy, false)
						end
					end,
					actionText      = hasData and "読み込み" or "未保存",
					actionStyle     = hasData and "success" or "default",
					onAction        = function()
						if LT and LT.ApplyTemplate then
							LT.ApplyTemplate(slotIdxCopy)
						end
					end,
				})
			end

			table.insert(list, {
				key             = "TplRename",
				label           = "④ テンプレート名の変更",
				shortDesc       = "用途に合わせて各スロットの表示名を変更",
				desc            = "「1920戦闘用」「生産・採掘用」「サブ窓コンパクト」など、判別しやすい名前に変更します（全アカウント共有）。",
				type            = "choices",
				choices         = { 1, 2, 3 },
				choiceBtnWidth  = 86,
				choiceBtnGap    = 6,
				choiceFontScale = 0.80,
				getValue        = function()
					return 0
				end,
				formatChoice    = function(val)
					return string.format("枠%d 変更", tonumber(val) or 1)
				end,
				setValue        = function(val)
					if LT and LT.PromptRenameSlot then
						LT.PromptRenameSlot(val, function()
							SM.RefreshUI()
						end)
					end
				end,
			})

			table.insert(list, {
				key       = "TplSyncHotbars",
				label     = "⑤ ホットバーの配置・倍率・キー割当も同期",
				shortDesc = "枠配置・倍率と全キー割当を再マップ（アイコンは保存対象外）",
				desc      = "ONにするとテンプレート保存時にホットバーの本数・座標・縦横向き・スロット数・ロック・表示倍率・各スロットのキー割当を保存します（登録アイコンは破棄）。\n読み込み時は既存ホットバーキーと競合システムキー（初期WASD等）を自動解除した上で、キー割当をすべて再マップします（配置済みのアイコン自体は消えません）。",
				type      = "boolean",
				getValue  = function()
					return (not LT) or (LT.SyncHotbars ~= false)
				end,
				setValue  = function(val)
					if LT and LT.SetSyncHotbars then
						LT.SetSyncHotbars(val == true)
					end
				end,
			})

			table.insert(list, {
				key       = "TplSyncTheme",
				label     = "⑥ ガンプ配色テーマもテンプレートに含める",
				shortDesc = "配色プリセット・背景不透明度・枠コントラストも同期",
				desc      = "ONにするとテンプレート読み込み時、ガンプの配色プリセットや背景不透明度も合わせて適用します。キャラごとに色分けしたい場合はOFFにしてください。",
				type      = "boolean",
				getValue  = function()
					return (not LT) or (LT.SyncTheme ~= false)
				end,
				setValue  = function(val)
					if LT and LT.SetSyncTheme then
						LT.SetSyncTheme(val == true)
					end
				end,
			})

			table.insert(list, {
				key         = "TplReload",
				label       = "⑦ 共有テンプレートの再読込",
				shortDesc   = "多重起動の別クライアントで保存した最新状態を反映",
				desc        = "2アカウント同時起動中など、別ウィンドウ側で更新した共有テンプレートファイルをディスクから再読込して最新状態を表示します。",
				type        = "action",
				actionText  = "再読込",
				actionStyle = "default",
				onAction    = function()
					if LT and LT.LoadAll then
						LT.LoadAll(true)
						if WindowUtils and WindowUtils.SendOverheadText then
							pcall(WindowUtils.SendOverheadText, Artemis.W("共有画面テンプレートを最新状態に再読込しました。"), 1152, true)
						end
					end
				end,
			})

			return list
		end

		if subTab == "monitor" then
			local Mon = Artemis.SystemMonitor
			table.insert(list, {
				key       = "SysMonVisible",
				label     = "① システム監視ガジェット（FPS / WD）の表示",
				shortDesc = "FPS・WD(メモリ)・応答時間等の3Dメーターを表示",
				desc      = "FPS・WindowDataメモリ保持数・フレーム時間・ActionGateキュー・Luaコンソール状態を3Dアナログ＆デジタル計器でリアルタイム監視するガジェットを表示します。",
				type      = "boolean",
				getValue  = function()
					if Mon and Mon.WindowName and DoesWindowNameExist(Mon.WindowName) then
						return WindowGetShowing(Mon.WindowName) == true
					end
					return (Mon and Mon.LoadBool and Mon.LoadBool(Mon.VISIBLE_KEY, true)) ~= false
				end,
				setValue  = function(val)
					if Mon and Mon.SetVisible then
						Mon.SetVisible(val == true)
					end
				end,
			})
			table.insert(list, {
				key       = "SysMonFrameless",
				label     = "② 枠なし・背景透明モード",
				shortDesc = "メーター本体はそのままで、外枠と文字盤の背景だけ透明化",
				desc      = "ONにすると四角い外枠パネルと丸型メーター内部の黒背景だけを透明にし、3Dベゼル・目盛り・針・デジタル数値は100%くっきりしたままフィールド上に浮かべて表示します。",
				type      = "boolean",
				getValue  = function()
					return (Mon and Mon.LoadBool and Mon.LoadBool(Mon.FRAMELESS_KEY, false)) == true
				end,
				setValue  = function(val)
					if Mon then
						local nextVal = (val == true)
						Mon.SaveBool(Mon.FRAMELESS_KEY, nextVal)
						if nextVal and Mon.GetSavedOpacityPct and Mon.GetSavedOpacityPct() >= 95 then
							Mon.SaveNum(Mon.OPACITY_KEY, -1)
						end
						if Mon.RebuildClusterLayout then
							Mon.RebuildClusterLayout()
						end
					end
				end,
			})
			table.insert(list, {
				key            = "SysMonOpacity",
				label          = "③ ガジェット背景の不透明度（透過設定）",
				shortDesc      = "メーターはそのままで背景の濃さだけ調整（自動 / 0〜100%）",
				desc           = "メーター本体（リング・目盛り・針・数値）は100%くっきり保ったまま、背景部分の不透明度だけを調整します。『自動』では枠なし時に0%（完全透明）・枠あり時にテーマ背景の濃さと連動します。",
				type           = "number",
				choices        = { -1, 0, 25, 50, 75, 100 },
				choiceBtnWidth = 46,
				choiceBtnGap   = 4,
				getValue       = function()
					local cur = (Mon and Mon.GetSavedOpacityPct and Mon.GetSavedOpacityPct())
					if cur == nil or cur < 0 then return -1 end
					local best, bestDiff = 50, 999
					for _, c in ipairs({ 0, 25, 50, 75, 100 }) do
						local d = math.abs(cur - c)
						if d < bestDiff then
							bestDiff = d
							best = c
						end
					end
					return best
				end,
				setValue       = function(val)
					if Mon and Mon.SetOpacityPct then
						local n = tonumber(val)
						if n == nil then n = -1 end
						Mon.SetOpacityPct(n)
					end
				end,
				formatChoice   = function(c)
					local v = tonumber(c)
					if v == nil or v < 0 then return "自動" end
					return string.format("%d%%", v)
				end,
			})
			table.insert(list, {
				key            = "SysMonScalePct",
				label          = "④ ガジェットの表示倍率（拡大・縮小）",
				shortDesc      = "50%（超小型コンパクト）〜 110% の範囲でサイズ変更",
				desc           = "システム監視ガジェット全体の表示サイズを 50% 〜 110% の範囲で拡大・縮小します。50%まで小さくしても針やデジタル数値が潰れず鮮明に表示されます。",
				type           = "number",
				choices        = { 50, 60, 70, 80, 90, 95, 100, 110 },
				choiceBtnWidth = 38,
				choiceBtnGap   = 3,
				getValue       = function()
					local cur = (Mon and Mon.GetSavedScalePct and Mon.GetSavedScalePct()) or 95
					local best, bestDiff = 95, 999
					for _, c in ipairs({ 50, 60, 70, 80, 90, 95, 100, 110 }) do
						local d = math.abs(cur - c)
						if d < bestDiff then
							bestDiff = d
							best = c
						end
					end
					return best
				end,
				setValue       = function(val)
					if Mon and Mon.ApplyScale then
						Mon.ApplyScale(tonumber(val) or 95)
					end
				end,
				formatChoice   = function(c)
					return string.format("%d%%", tonumber(c) or 95)
				end,
			})
			table.insert(list, {
				key            = "SysMonLayout",
				label          = "⑤ メーターの並び方向",
				shortDesc      = "横並び配置 ⇔ 縦並び配置を切り替え",
				desc           = "有効な監視メーター（FPS / WD / FRAME ms / ACT GATE / CONSOLE）を横に並べるか縦に積むかを切り替えます。",
				type           = "string",
				choices        = { "horiz", "vert" },
				choiceBtnWidth = 86,
				choiceBtnGap   = 6,
				getValue       = function()
					return (Mon and Mon.LoadStr and Mon.LoadStr(Mon.LAYOUT_KEY, "horiz")) or "horiz"
				end,
				setValue       = function(val)
					if Mon then
						Mon.SaveStr(Mon.LAYOUT_KEY, (val == "vert") and "vert" or "horiz")
						if Mon.RebuildClusterLayout then
							Mon.RebuildClusterLayout()
						end
					end
				end,
				formatChoice   = function(c)
					return (c == "vert") and "縦並び" or "横並び"
				end,
			})
			table.insert(list, {
				key       = "SysMonPosLock",
				label     = "⑥ 位置固定ロック（ピン留め）",
				shortDesc = "ガジェットの誤ドラッグ移動を防止",
				desc      = "ONにするとシステム監視ガジェットの現在位置をピン留め固定し、戦闘中の誤ドラッグによる移動を防ぎます。",
				type      = "boolean",
				getValue  = function()
					return (Mon and Mon.LoadBool and Mon.LoadBool(Mon.POS_LOCK_KEY, false)) == true
				end,
				setValue  = function(val)
					if Mon then
						local nextLock = (val == true)
						Mon.SaveBool(Mon.POS_LOCK_KEY, nextLock)
						if Mon.UpdatePosLockVisual then
							Mon.UpdatePosLockVisual(nextLock)
						end
					end
				end,
			})
			table.insert(list, {
				key        = "SysMonSelectGauges",
				label      = "⑦ 表示する監視メーターの追加・選択",
				shortDesc  = "FPS / WD / FRAME ms / ACT GATE / CONSOLE の個別ON/OFF",
				desc       = "ガジェット内に並べる監視メーターの種類（FPS / WD / FRAME ms / ACT GATE / CONSOLE）を選択するメニューを開きます。",
				type       = "action",
				actionText = "メーター選択",
				onAction   = function()
					if Mon and Mon.OpenContextMenu then
						Mon.OpenContextMenu()
					end
				end,
			})
			return list
		end

		local Bar = Artemis.ControlBar
		table.insert(list, {
			key       = "UILock",
			label     = "① 全ガンプ位置固定ロック",
			shortDesc = "全ウィンドウの座標を記憶し誤移動を防止",
			desc      = "ONにすると現在の全ウィンドウ座標を記憶し、戦闘中の誤ドラッグによる位置ズレを防止します。",
			type      = "boolean",
			getValue  = function()
				return Artemis.UILock == true
			end,
			setValue  = function()
				if Bar and Bar.ToggleWindowFrameLock then
					Bar.ToggleWindowFrameLock()
				end
			end,
		})
		table.insert(list, {
			key       = "SnapEnabled",
			label     = "② ウィンドウ移動時のスナップ吸着",
			shortDesc = "ドラッグ移動時に他ウィンドウの端へ吸着",
			desc      = "ウィンドウをドラッグ移動する際、他のウィンドウの端や角へ自動的にピタッと吸着させます。",
			type      = "boolean",
			getValue  = function()
				return (Interface and Interface.EnableSnapping) ~= false
			end,
			setValue  = function(val)
				if Interface then
					Interface.EnableSnapping = (val == true)
					if Interface.SaveBoolean then
						Interface.SaveBoolean("ArtemisSnapEnabled", Interface.EnableSnapping)
					end
				end
				if Bar and Bar.RefreshViewportPanelUI then
					Bar.RefreshViewportPanelUI()
				end
			end,
		})
		table.insert(list, {
			key       = "ClampToScreen",
			label     = "③ 画面外はみ出し自動クランプ補正",
			shortDesc = "ウィンドウが画面外へ消えるのを自動防止",
			desc      = "クライアント画面サイズ変更時や移動時に、ガンプが画面外へ飛び出さないよう自動で画面内へ引き戻します。",
			type      = "boolean",
			getValue  = function()
				return Artemis.ClampToScreen ~= false
			end,
			setValue  = function(val)
				Artemis.ClampToScreen = (val == true)
				if Interface and Interface.SaveBoolean then
					Interface.SaveBoolean("ArtemisClampToScreen", Artemis.ClampToScreen)
				end
				if Artemis.ClampToScreen and Bar and Bar.ClampAllWindowsToScreen then
					Bar.ClampAllWindowsToScreen()
				end
				if Bar and Bar.RefreshViewportPanelUI then
					Bar.RefreshViewportPanelUI()
				end
			end,
		})
		table.insert(list, {
			key       = "TopBarOffset",
			label     = "④ フィールド上部のバー余白確保",
			shortDesc = "上端50pxを空けて上部バーとの重なり防止",
			desc      = "縮小フィールド表示時に、画面上端50pxを空けて上部コントロールバーと描画領域が重ならないようにします。",
			type      = "boolean",
			getValue  = function()
				return (Bar and Bar.TopBarOffsetEnabled) == true
			end,
			setValue  = function(val)
				if Bar then
					Bar.TopBarOffsetEnabled = (val == true)
					if Interface and Interface.SaveBoolean then
						Interface.SaveBoolean("ArtemisViewportTopOffset", Bar.TopBarOffsetEnabled)
					end
					if Bar.ApplyViewportPreset then
						Bar.ApplyViewportPreset(Bar.CurrentPresetId, Bar.CurrentAnchorId, true)
					end
				end
			end,
		})
		table.insert(list, {
			key        = "OpenViewportPanel",
			label      = "⑤ フィールド描画サイズ詳細設定",
			shortDesc  = "ワイド・正方形プリセットと配置位置の選択",
			desc       = "16:9 ワイド画面や正方形フィールドサイズ・配置アンカー（左上/中央など）の詳細設定パネルを開きます。",
			type       = "action",
			actionText = "画面設定を開く",
			onAction   = function()
				if Bar and Bar.ToggleViewportPanel then
					Bar.ToggleViewportPanel()
				end
			end,
		})
		table.insert(list, SM.MakeMouseWheelOption("⑥"))
		local isOverheadDefault = true
		if OverheadText then
			local nOff = (OverheadText.GetNameOffsetY and OverheadText.GetNameOffsetY()) or 0
			local sOff = (OverheadText.GetBarOffsetY and OverheadText.GetBarOffsetY("self")) or 0
			local pOff = (OverheadText.GetBarOffsetY and OverheadText.GetBarOffsetY("player")) or 0
			isOverheadDefault = (nOff == 0 and sOff == 0 and pOff == 0)
		end
		table.insert(list, {
			key        = "ResetOverheadOffsets",
			label      = "⑦ 頭上バー・名前の位置を標準へ初期化",
			shortDesc  = "最大ズームアウト視点の頭上標準位置（0）へ一括リセット",
			desc       = "自キャラ・他プレイヤーの頭上ステータスバーおよび全対象共通の名前の上下位置オフセットを、最大ズームアウト視点で頭上に綺麗に整列する標準位置（0）へ一括リセットします。",
			type       = "action",
			actionText = isOverheadDefault and "標準位置 (済)" or "標準位置へ戻す",
			onAction   = function()
				if OverheadText and OverheadText.ResetAllOffsets then
					OverheadText.ResetAllOffsets()
				end
			end,
		})
		table.insert(list, {
			key            = "SettingsWindowScale",
			label          = "⑧ ユーザー設定画面の表示サイズ（縮小）",
			shortDesc      = "狭い画面やフィールド確認中でも邪魔にならないよう縮小（60〜100%）",
			desc           = "この『ユーザー設定』画面自体の表示サイズを 60% 〜 100% の範囲で縮小します（ウィンドウ右上のヘッダーボタンからも全タブ共通でいつでも1クリック切替可能）。フィールド上の自キャラを見ながら設定したい場合や、ウィンドウモードで画面が狭い場合に便利です。",
			type           = "number",
			choices        = SM.SCALE_CHOICES,
			choiceBtnWidth = 46,
			choiceBtnGap   = 4,
			getValue       = function()
				return SM.GetMenuScale()
			end,
			setValue       = function(val)
				SM.SetMenuScale(val)
			end,
			formatChoice   = function(c)
				return string.format("%d%%", math.floor((tonumber(c) or 1.0) * 100 + 0.5))
			end,
			formatChoiceTooltip = function(c)
				local sc  = tonumber(c) or 1.0
				local pct = math.floor(sc * 100 + 0.5)
				local pw  = math.floor(SM.WIN_W * sc + 0.5)
				local ph  = math.floor(SM.WIN_H * sc + 0.5)
				return string.format(
					"【設定画面サイズ: %d%% (%d×%d px)】\nユーザー設定ウィンドウ全体を %d%% に縮小表示します。",
					pct, pw, ph, pct
				)
			end,
		})
		return list
	end

	if catId == "Status" then
		local subTab = (SM.ActiveSubTabs and SM.ActiveSubTabs.Status) or "hud"
		local CH = Artemis.CombatHUD
		local HM = Artemis.HotbarManager

		if subTab == "hotbar" then
			table.insert(list, {
				key        = "ToggleAllHotbarsLock",
				label      = "① 全ホットバーの一括ロック切替",
				shortDesc  = "全ホットバーのアイコン固定を一括切替",
				desc       = "現在開いているすべてのホットバーのアイコン固定（誤ドラッグ防止ロック）を一括で切り替えます。",
				type       = "action",
				actionText = "一括ロック切替",
				onAction   = function()
					if HM and HM.ToggleAllHotbarsLock then
						HM.ToggleAllHotbarsLock()
					end
				end,
			})
			table.insert(list, {
				key       = "AllHotbarsScale",
				label     = "② 全ホットバーの表示サイズ倍率",
				shortDesc = "全ホットバーのサイズ（80〜110%）を統一",
				desc      = "現在開いているすべてのホットバーの表示サイズ倍率（80% 〜 110%）を一括で揃えます。",
				type      = "number",
				choices   = { 0.80, 0.90, 0.95, 1.00, 1.05, 1.10 },
				getValue  = function()
					local sc = (HM and HM.GetHotbarScale and HM.GetHotbarScale(1)) or 1.00
					return math.floor(sc * 100 + 0.5) / 100
				end,
				setValue  = function(val)
					if HM and HM.SetAllHotbarsScale then
						HM.SetAllHotbarsScale(tonumber(val) or 1.0)
					end
				end,
				formatChoice = function(c)
					return string.format("%d%%", math.floor((tonumber(c) or 1.0) * 100 + 0.5))
				end,
			})
			table.insert(list, {
				key        = "OpenHotbarPalette",
				label      = "③ ホットバー管理・呪文パレット",
				shortDesc  = "バーの追加・2x6配置・全8系統呪文一覧",
				desc       = "ホットバーの新規追加・削除・2x6塊配置・全8系統の呪文クイックパレット画面を開閉します。",
				type       = "action",
				actionText = "パレットを開く",
				onAction   = function()
					if HM and HM.TogglePanel then
						HM.TogglePanel()
					end
				end,
			})
			return list
		end

		-- Sub-tab "hud": PetWindow, MobilesOnScreen, MobileHealthBar, TargetWindow
		table.insert(list, {
			key       = "ShowPetWindow",
			label     = "① ペット専用ドック（ペット [1/5]）の表示",
			shortDesc = "Default UI 準拠の配下ペット専用ドック＋フォロワー数常時表示",
			desc      = "WindowData.Pets と PlayerStatus.Followers を使ったペット専用ドック『ペット [現在/最大]』を表示します。騎乗中や視界外でHPバーが非表示の時も現在のフォロワー使用数が表示され、位置ロック・表示トグル・連動リサイズが可能です。",
			type      = "boolean",
			getValue  = function()
				if PetWindow and PetWindow.IsShowing then
					return PetWindow.IsShowing()
				end
				return (CH and CH.GetSetting and CH.GetSetting("ShowPetWindow")) ~= false
			end,
			setValue  = function(val)
				if PetWindow and PetWindow.SetShowing then
					PetWindow.SetShowing(val == true)
				elseif CH and CH.SetSetting then
					CH.SetSetting("ShowPetWindow", val == true)
				end
			end,
		})
		table.insert(list, {
			key       = "ShowMobilesOnScreen",
			label     = "② 移動ターゲットドック（MobilesOnScreen）全体の表示",
			shortDesc = "複数作成可能な移動ターゲットドックを表示（ネームカラー枠連動）",
			desc      = "画面内のモンスター・動物・NPC・プレイヤーのHPバーをネームカラー外枠つきで一覧表示する『移動ターゲットドック』を表示します。ドックは複数作成でき、個別に名前変更・フィルター適用・位置ロック・表示トグル・ドラッグリサイズが可能です。",
			type      = "boolean",
			getValue  = function()
				return (CH and CH.GetSetting and CH.GetSetting("ShowMobilesOnScreen")) ~= false
			end,
			setValue  = function(val)
				if MobilesOnScreen and MobilesOnScreen.SetShowing then
					MobilesOnScreen.SetShowing(val == true)
				elseif CH and CH.SetSetting then
					CH.SetSetting("ShowMobilesOnScreen", val == true)
				end
			end,
		})
		table.insert(list, {
			key        = "OpenMoSFilter",
			label     = "③ メインドックのターゲットフィルター設定",
			shortDesc = "ドックに自動表示する対象（赤・オレンジ・青NPC・PC等）を設定",
			desc      = "移動ターゲットドックに自動表示する対象カテゴリ（25フラグ対応・数量や距離制限なし）を設定します。各ドックヘッダーのフィルターアイコンや右クリックメニューからはドック別に設定できます。",
			type       = "action",
			actionText = "フィルター設定",
			onAction   = function()
				if MobilesOnScreen and MobilesOnScreen.Docks and MobilesOnScreen.Docks[1] and MobilesOnScreen.OpenDockFilterWindow then
					MobilesOnScreen.OpenDockFilterWindow(MobilesOnScreen.Docks[1].id)
				elseif Artemis.SmartTarget and Artemis.SmartTarget.OpenMobilesOnScreenFilter then
					Artemis.SmartTarget.OpenMobilesOnScreenFilter()
				end
			end,
		})
		table.insert(list, {
			key        = "AddMoSDock",
			label      = "④ 新しい移動ターゲットドックを追加",
			shortDesc  = "別フィルター（例：赤・オレンジ専用）のドックを追加作成",
			desc       = "『赤・オレンジ』など独立したフィルターとサイズ・位置を持つ新しい移動ターゲットドックを追加し、フィルター設定画面を開きます（ドックヘッダーの右クリックメニューからも追加・名前変更・削除できます）。",
			type       = "action",
			actionText = "＋ ドック追加",
			onAction   = function()
				if MobilesOnScreen and MobilesOnScreen.CreateNewDock then
					MobilesOnScreen.CreateNewDock("赤・オレンジ", "0000011000000000011011100")
				end
			end,
		})
		table.insert(list, {
			key       = "MoSSortByDistance",
			label     = "⑤ 移動型ターゲットの距離順ソート（近い順）",
			shortDesc = "ON: プレイヤーから近い順にHPバーを自動整列",
			desc      = "ONにすると、移動ターゲットドックにドッキング表示されているHPバーをプレイヤーからの距離が近い順（昇順）に自動整列します（ドック右クリックメニューからドック別にも切替可能）。",
			type      = "boolean",
			getValue  = function()
				if MobilesOnScreen and MobilesOnScreen.GetPrimarySortByDistance then
					return MobilesOnScreen.GetPrimarySortByDistance()
				end
				return (CH and CH.GetSetting and CH.GetSetting("MoSSortByDistance")) == true
			end,
			setValue  = function(val)
				if MobilesOnScreen and MobilesOnScreen.SetAllDocksSortByDistance then
					MobilesOnScreen.SetAllDocksSortByDistance(val == true)
				else
					if CH and CH.SetSetting then
						CH.SetSetting("MoSSortByDistance", val == true)
					end
					if MobilesOnScreen and MobilesOnScreen.ScanAndDockMobiles then
						MobilesOnScreen.ScanAndDockMobiles(true)
					end
				end
			end,
		})
		table.insert(list, {
			key       = "ShowTargetHUD",
			label     = "⑥ カレントターゲットHUDの表示",
			shortDesc = "選択中ターゲットの肖像・HPバー・距離を表示",
			desc      = "現在ターゲット中の対象（モンスター・プレイヤー・死体）の肖像・HPバー・距離を画面上部に表示します。",
			type      = "boolean",
			getValue  = function()
				return (CH and CH.GetSetting and CH.GetSetting("ShowTargetHUD")) ~= false
			end,
			setValue  = function(val)
				if CH and CH.SetSetting then
					CH.SetSetting("ShowTargetHUD", val == true)
				end
				if TargetWindow and TargetWindow.UpdateTarget then
					TargetWindow.UpdateTarget()
				end
			end,
		})
		table.insert(list, {
			key            = "MobileBarScalePct",
			label          = "⑦ 移動ターゲットドック・HPバーの一括サイズ倍率",
			shortDesc      = "ドックとモバイルHPバー全体のサイズ倍率（70〜145%）",
			desc           = "すべての移動ターゲットドックおよび引き抜きHPバーの表示サイズ倍率（70% 〜 145%）を一括設定します（各ドック右下のドラッグハンドルでドック個別にも65%〜150%まで無段階リサイズ可能）。",
			type           = "number",
			choices        = { 70, 80, 90, 100, 115, 130, 145 },
			choiceBtnWidth = 42,
			choiceBtnGap   = 4,
			getValue       = function()
				return (MobileHealthBar and MobileHealthBar.GetScalePct and MobileHealthBar.GetScalePct()) or 100
			end,
			setValue  = function(val)
				local pct = tonumber(val) or 100
				if MobileHealthBar and MobileHealthBar.SetAllScalePct then
					MobileHealthBar.SetAllScalePct(pct)
				end
				if PetWindow and PetWindow.ApplyScale then
					PetWindow.ApplyScale(pct, true)
				end
				if MobilesOnScreen and MobilesOnScreen.SetAllDocksScalePct then
					MobilesOnScreen.SetAllDocksScalePct(pct)
				end
			end,
			formatChoice = function(c)
				return string.format("%d%%", tonumber(c) or 100)
			end,
		})
		table.insert(list, {
			key       = "RightClickCloseBar",
			label     = "⑧ 引き抜きHPバーを右クリックで即座に閉じる",
			shortDesc = "ON: 引き抜きバーを右クリックで即クローズ / Shift+右でメニュー",
			desc      = "ONにすると個別引き抜きしたHPバーを右クリックで即座に閉じます（Shift+右クリックまたはドック内バーの右クリックではメニューを開きます）。",
			type      = "boolean",
			getValue  = function()
				return (CH and CH.GetSetting and CH.GetSetting("RightClickCloseBar")) ~= false
			end,
			setValue  = function(val)
				if CH and CH.SetSetting then
					CH.SetSetting("RightClickCloseBar", val == true)
				end
			end,
		})
		table.insert(list, {
			key        = "CleanDisabledBars",
			label      = "⑨ 画面外・死亡のHPバーを一括整理",
			shortDesc  = "視界外（グレーアウト）や死亡済みのHPバーを消去",
			desc       = "現在視界外に出てグレーアウトしているHPバーや、すでに討伐済みのモンスターのHPバーを一括で閉じます。",
			type       = "action",
			actionText = "一括クローズ",
			onAction   = function()
				if MobileHealthBar and MobileHealthBar.CloseAllHealthbars then
					MobileHealthBar.CloseAllHealthbars(true)
				end
			end,
		})
		return list
	end

	if catId == "ChatLog" then
		local uiSet  = (SystemData and SystemData.Settings and SystemData.Settings.Interface) or {}
		local go     = (SystemData and SystemData.Settings and SystemData.Settings.GameOptions) or {}
		local flt    = (SystemData and SystemData.Settings and SystemData.Settings.ObjectHandleFilter) or {}
		local subTab = (SM.ActiveSubTabs and SM.ActiveSubTabs.ChatLog) or "self"

		local fDynamic = (flt.eDynamicFilter ~= nil)   and flt.eDynamicFilter   or 0
		local fCorpse  = (flt.eCorpseFilter ~= nil)    and flt.eCorpseFilter    or 1
		local fNPC     = (flt.eNPCFilter ~= nil)       and flt.eNPCFilter       or 2
		local fMobile  = (flt.eMobileFilter ~= nil)    and flt.eMobileFilter    or 4
		local fItems   = (flt.eItemsOnlyFilter ~= nil) and flt.eItemsOnlyFilter or 5

		local formatSpellMode = function(c)
			local v = tonumber(c) or 2
			if v <= 0 then return "非表示" end
			if v == 1 then return "詠唱のみ" end
			return "呪文名併記"
		end
		local formatNameMode = function(c)
			local v = tonumber(c) or 1
			if v <= 0 then return "非表示" end
			if v >= 2 then return "常時" end
			return "接近時"
		end
		local formatBarOffsetY = function(c)
			local v = math.floor((tonumber(c) or 0) + 0.5)
			if v == 0 then
				return "頭上 (0)"
			elseif v > 0 then
				return string.format("頭の上 (+%d)", v)
			elseif v >= -30 then
				return string.format("頭付近 (%d)", v)
			elseif v >= -74 then
				return string.format("胴体 (%d)", v)
			end
			return string.format("足元 (%d)", v)
		end

		local function makeSharedNameOffsetOption(numStr)
			return {
				key         = "SharedNameOffsetY",
				label       = numStr .. " 名前の上下位置（全対象共通）",
				shortDesc   = "足元（-100）〜頭の上（+40）で高さを共通調整",
				desc        = "キャラクター名（自分・他プレイヤー・モンスター・NPCすべて共通）の表示位置を、足元（-100）〜胴体〜頭上（標準 0）〜頭の上（+40）の範囲でスライダー調整します。足元に下げても名前のクリック・HPバー引き抜きはそのまま機能します。",
				type        = "slider",
				min         = -100,
				max         = 40,
				step        = 2,
				defaultVal  = 0,
				minHint     = "◀ 足元",
				maxHint     = "頭の上 ▶",
				resetText   = "標準",
				getValue    = function()
					return (OverheadText and OverheadText.GetNameOffsetY and OverheadText.GetNameOffsetY()) or 0
				end,
				setValue    = function(val)
					if OverheadText and OverheadText.SetNameOffsetY then
						OverheadText.SetNameOffsetY(val)
					end
				end,
				formatValue = formatBarOffsetY,
			}
		end

		local function makeSharedNameScaleOption(numStr)
			return {
				key            = "SharedNameScalePct",
				label          = numStr .. " 名前の文字サイズ（全対象共通）",
				shortDesc      = "名前のフォントサイズ倍率（全対象共通）",
				desc           = "キャラクター名（自分・他プレイヤー・モンスター・NPCすべて共通）のフォントサイズ倍率（80% 〜 130%）を選択します。",
				type           = "number",
				choices        = { 80, 90, 100, 115, 130 },
				choiceBtnWidth = 46,
				choiceBtnGap   = 4,
				getValue       = function()
					return (OverheadText and OverheadText.GetNameScalePct and OverheadText.GetNameScalePct()) or 100
				end,
				setValue       = function(val)
					if OverheadText and OverheadText.SetNameScalePct then
						OverheadText.SetNameScalePct(tonumber(val) or 100)
					end
				end,
				formatChoice   = function(c)
					return string.format("%d%%", tonumber(c) or 100)
				end,
			}
		end

		if subTab == "self" then
			table.insert(list, {
				key       = "SelfChat",
				label     = "① 頭上チャットの表示（自分）",
				shortDesc = "自分の通常発言・エモートを自キャラ頭上に表示",
				desc      = "自分が発言した通常チャットやエモート（*...*）をフィールド上の自キャラ頭上に吹き出し表示します。",
				type      = "boolean",
				getValue  = function()
					return not (OverheadText and OverheadText.GetGroupSetting and OverheadText.GetGroupSetting("self", "chat") == false)
				end,
				setValue  = function(val)
					if OverheadText and OverheadText.SetGroupSetting then
						OverheadText.SetGroupSetting("self", "chat", val == true)
					end
				end,
			})
			table.insert(list, {
				key            = "SelfSpellMode",
				label          = "② 呪文詠唱の頭上表示（自分）",
				shortDesc      = "自分のパワーワード表示と [呪文名] の併記切替",
				desc           = "自分が呪文を唱えた際の頭上テキストを『非表示 / 詠唱ワードのみ / パワーワード＋[呪文名] 併記』の3段階から選択します（非表示にしても⑧詠唱中ゲージは単独で表示可能です）。",
				type           = "number",
				choices        = { 0, 1, 2 },
				choiceBtnWidth = 88,
				choiceBtnGap   = 5,
				getValue       = function()
					return (OverheadText and OverheadText.GetGroupSetting and OverheadText.GetGroupSetting("self", "spellMode")) or 2
				end,
				setValue       = function(val)
					if OverheadText and OverheadText.SetGroupSetting then
						OverheadText.SetGroupSetting("self", "spellMode", tonumber(val) or 2)
					end
				end,
				formatChoice   = formatSpellMode,
			})
			table.insert(list, {
				key            = "SelfNameMode",
				label          = "③ 自分の名前を頭上表示",
				shortDesc      = "自キャラへのキャラクター名常時表示",
				desc           = "UO標準では非表示になっている自分自身のキャラクター名を、自キャラに常時表示します。",
				type           = "number",
				choices        = { 0, 2 },
				choiceBtnWidth = 74,
				choiceBtnGap   = 6,
				getValue       = function()
					local v = (OverheadText and OverheadText.GetGroupSetting and OverheadText.GetGroupSetting("self", "nameMode")) or 0
					return (v >= 2) and 2 or 0
				end,
				setValue       = function(val)
					if OverheadText and OverheadText.SetGroupSetting then
						OverheadText.SetGroupSetting("self", "nameMode", tonumber(val) or 0)
					end
				end,
				formatChoice   = formatNameMode,
			})
			table.insert(list, makeSharedNameOffsetOption("④"))
			table.insert(list, makeSharedNameScaleOption("⑤"))
			table.insert(list, {
				key            = "SelfStatusBars",
				label          = "⑥ ステータスバー（HP / マナ / スタミナ）",
				shortDesc      = "自キャラに HP・マナ・スタミナゲージを追従表示",
				desc           = "自キャラにコンパクトなリアルタイムゲージ（OFF / HPのみ / HP＋マナ＋スタミナ3段）を追従表示します。毒・モータル状態でもHP色が即時変化します。",
				type           = "number",
				choices        = { 0, 1, 2 },
				choiceBtnWidth = 88,
				choiceBtnGap   = 5,
				getValue       = function()
					return (OverheadText and OverheadText.GetGroupSetting and OverheadText.GetGroupSetting("self", "statusMode")) or 2
				end,
				setValue       = function(val)
					if OverheadText and OverheadText.SetGroupSetting then
						OverheadText.SetGroupSetting("self", "statusMode", tonumber(val) or 0)
					end
				end,
				formatChoice   = function(c)
					local v = tonumber(c) or 0
					if v <= 0 then return "OFF" end
					if v == 1 then return "HPのみ" end
					return "HP+MP+ST"
				end,
			})
			table.insert(list, {
				key         = "SelfBarOffsetY",
				label       = "⑦ ステータスバーの上下位置（自分）",
				shortDesc   = "足元（-100）〜頭の上（+40）の範囲で高さを調整",
				desc        = "自キャラのステータスバーの表示位置を、足元（-100）〜胴体〜頭上（標準 0）〜頭の上（+40）の範囲でスライダー調整します。クリック透過のため足元や胴体に置いても操作を邪魔しません。",
				type        = "slider",
				min         = -100,
				max         = 40,
				step        = 2,
				defaultVal  = 0,
				minHint     = "◀ 足元",
				maxHint     = "頭の上 ▶",
				resetText   = "標準",
				getValue    = function()
					return (OverheadText and OverheadText.GetBarOffsetY and OverheadText.GetBarOffsetY("self")) or 0
				end,
				setValue    = function(val)
					if OverheadText and OverheadText.SetBarOffsetY then
						OverheadText.SetBarOffsetY("self", val)
					end
				end,
				formatValue = formatBarOffsetY,
			})
			table.insert(list, {
				key       = "SelfCastBar",
				label     = "⑧ 頭上「詠唱中ゲージ」の表示（自分）",
				shortDesc = "呪文詠唱の進捗バーと残り秒数を自キャラ頭上に表示",
				desc      = "呪文詠唱開始（武士道・忍術の詠唱技を含む）から完了までの進捗ゲージと残り秒数を自キャラのFC値を反映して頭上に表示します。詠唱妨害（Fizzle）時は赤フラッシュで通知します。",
				type      = "boolean",
				getValue  = function()
					return not (OverheadText and OverheadText.GetGroupSetting and OverheadText.GetGroupSetting("self", "castBar") == false)
				end,
				setValue  = function(val)
					if OverheadText and OverheadText.SetGroupSetting then
						OverheadText.SetGroupSetting("self", "castBar", val == true)
					end
				end,
			})
			return list
		end

		if subTab == "player" then
			table.insert(list, {
				key       = "PlayerChat",
				label     = "① 頭上チャットの表示（他プレイヤー）",
				shortDesc = "自分以外のプレイヤーの発言・エモートを頭上に表示",
				desc      = "周囲の他プレイヤーが発言した通常チャットやエモートを頭上に吹き出し表示します。",
				type      = "boolean",
				getValue  = function()
					return not (OverheadText and OverheadText.GetGroupSetting and OverheadText.GetGroupSetting("player", "chat") == false)
				end,
				setValue  = function(val)
					if OverheadText and OverheadText.SetGroupSetting then
						OverheadText.SetGroupSetting("player", "chat", val == true)
					end
				end,
			})
			table.insert(list, {
				key            = "PlayerSpellMode",
				label          = "② 呪文詠唱の頭上表示（他プレイヤー）",
				shortDesc      = "他プレイヤーのパワーワードと [呪文名] の併記切替",
				desc           = "自分以外のプレイヤーが唱えた呪文詠唱テキストを『非表示 / 詠唱ワードのみ / パワーワード＋[呪文名] 併記』から選択します。",
				type           = "number",
				choices        = { 0, 1, 2 },
				choiceBtnWidth = 88,
				choiceBtnGap   = 5,
				getValue       = function()
					return (OverheadText and OverheadText.GetGroupSetting and OverheadText.GetGroupSetting("player", "spellMode")) or 2
				end,
				setValue       = function(val)
					if OverheadText and OverheadText.SetGroupSetting then
						OverheadText.SetGroupSetting("player", "spellMode", tonumber(val) or 2)
					end
				end,
				formatChoice   = formatSpellMode,
			})
			table.insert(list, {
				key            = "PlayerNameMode",
				label          = "③ 他プレイヤー名の頭上表示",
				shortDesc      = "他プレイヤーの名前表示（非表示 / 接近時 / 常時）",
				desc           = "自分以外のプレイヤーのキャラクター名表示モード（非表示 / 接近時のみフェード表示 / 常時表示）を切り替えます。",
				type           = "number",
				choices        = { 0, 1, 2 },
				choiceBtnWidth = 66,
				choiceBtnGap   = 5,
				getValue       = function()
					return (OverheadText and OverheadText.GetGroupSetting and OverheadText.GetGroupSetting("player", "nameMode")) or 1
				end,
				setValue       = function(val)
					if OverheadText and OverheadText.SetGroupSetting then
						OverheadText.SetGroupSetting("player", "nameMode", tonumber(val) or 1)
					end
				end,
				formatChoice   = formatNameMode,
			})
			table.insert(list, makeSharedNameOffsetOption("④"))
			table.insert(list, makeSharedNameScaleOption("⑤"))
			table.insert(list, {
				key       = "PlayerHPBar",
				label     = "⑥ ステータスバー（HPのみ）",
				shortDesc = "他プレイヤーにリアルタイムHPバーを追従表示",
				desc      = "周囲のプレイヤー（パーティ・味方・敵対プレイヤー）にリアルタイムHPゲージを追従表示します。毒（緑）・モータル（黄）状態にも連動します。",
				type      = "boolean",
				getValue  = function()
					return not (OverheadText and OverheadText.GetGroupSetting and OverheadText.GetGroupSetting("player", "hpBar") == false)
				end,
				setValue  = function(val)
					if OverheadText and OverheadText.SetGroupSetting then
						OverheadText.SetGroupSetting("player", "hpBar", val == true)
					end
				end,
			})
			table.insert(list, {
				key         = "PlayerBarOffsetY",
				label       = "⑦ ステータスバーの上下位置（他プレイヤー）",
				shortDesc   = "足元（-100）〜頭の上（+40）の範囲で高さを調整",
				desc        = "他プレイヤーのHPステータスバーの表示位置を、足元（-100）〜胴体〜頭上（標準 0）〜頭の上（+40）の範囲でスライダー調整します。",
				type        = "slider",
				min         = -100,
				max         = 40,
				step        = 2,
				defaultVal  = 0,
				minHint     = "◀ 足元",
				maxHint     = "頭の上 ▶",
				resetText   = "標準",
				getValue    = function()
					return (OverheadText and OverheadText.GetBarOffsetY and OverheadText.GetBarOffsetY("player")) or 0
				end,
				setValue    = function(val)
					if OverheadText and OverheadText.SetBarOffsetY then
						OverheadText.SetBarOffsetY("player", val)
					end
				end,
				formatValue = formatBarOffsetY,
			})
			table.insert(list, {
				key       = "PlayerCastBar",
				label     = "⑧ 頭上「詠唱中ゲージ」の表示（他プレイヤー）",
				shortDesc = "他プレイヤーの呪文詠唱進捗バーを頭上に表示",
				desc      = "自分以外のプレイヤーがパワーワードを詠唱した際、呪文名と標準FC速度に基づく詠唱進捗ゲージを頭上に表示します。",
				type      = "boolean",
				getValue  = function()
					return not (OverheadText and OverheadText.GetGroupSetting and OverheadText.GetGroupSetting("player", "castBar") == false)
				end,
				setValue  = function(val)
					if OverheadText and OverheadText.SetGroupSetting then
						OverheadText.SetGroupSetting("player", "castBar", val == true)
					end
				end,
			})
			return list
		end

		if subTab == "npc" then
			table.insert(list, {
				key       = "NpcChat",
				label     = "① 頭上チャットの表示（モンスター・NPC）",
				shortDesc = "モンスター・NPC・ペットのセリフやエモートを表示",
				desc      = "モンスター・街のNPC・ペットの発言やエモートを頭上に表示します。",
				type      = "boolean",
				getValue  = function()
					return not (OverheadText and OverheadText.GetGroupSetting and OverheadText.GetGroupSetting("npc", "chat") == false)
				end,
				setValue  = function(val)
					if OverheadText and OverheadText.SetGroupSetting then
						OverheadText.SetGroupSetting("npc", "chat", val == true)
					end
				end,
			})
			table.insert(list, {
				key            = "NpcSpellMode",
				label          = "② 呪文詠唱の頭上表示（モンスター・NPC）",
				shortDesc      = "パワーワード表示と [呪文名] の併記切替",
				desc           = "魔法を使うモンスターやNPCが唱えた呪文詠唱テキストを『非表示 / 詠唱ワードのみ / パワーワード＋[呪文名] 併記』から選択します。",
				type           = "number",
				choices        = { 0, 1, 2 },
				choiceBtnWidth = 88,
				choiceBtnGap   = 5,
				getValue       = function()
					return (OverheadText and OverheadText.GetGroupSetting and OverheadText.GetGroupSetting("npc", "spellMode")) or 2
				end,
				setValue       = function(val)
					if OverheadText and OverheadText.SetGroupSetting then
						OverheadText.SetGroupSetting("npc", "spellMode", tonumber(val) or 2)
					end
				end,
				formatChoice   = formatSpellMode,
			})
			table.insert(list, {
				key            = "NpcNameMode",
				label          = "③ モンスター・NPC名の自動表示",
				shortDesc      = "モンスター・NPCの名前表示（非表示 / 接近時 / 常時）",
				desc           = "モンスター・NPC・ペットの名前表示モード（非表示 / 接近時のみフェード表示 / 常時表示）を切り替えます。",
				type           = "number",
				choices        = { 0, 1, 2 },
				choiceBtnWidth = 66,
				choiceBtnGap   = 5,
				getValue       = function()
					return (OverheadText and OverheadText.GetGroupSetting and OverheadText.GetGroupSetting("npc", "nameMode")) or 1
				end,
				setValue       = function(val)
					if OverheadText and OverheadText.SetGroupSetting then
						OverheadText.SetGroupSetting("npc", "nameMode", tonumber(val) or 1)
					end
				end,
				formatChoice   = formatNameMode,
			})
			table.insert(list, makeSharedNameOffsetOption("④"))
			table.insert(list, makeSharedNameScaleOption("⑤"))
			table.insert(list, {
				key       = "NpcHPBar",
				label     = "⑥ ステータスバー（HPのみ）",
				shortDesc = "モンスター・ペットにリアルタイムHPバーを追従表示",
				desc      = "モンスターやペット・戦闘NPCにリアルタイムHPゲージを追従表示します（街の黄色ネーム無敵NPCは視界を邪魔しないよう自動除外されます）。",
				type      = "boolean",
				getValue  = function()
					return not (OverheadText and OverheadText.GetGroupSetting and OverheadText.GetGroupSetting("npc", "hpBar") == false)
				end,
				setValue  = function(val)
					if OverheadText and OverheadText.SetGroupSetting then
						OverheadText.SetGroupSetting("npc", "hpBar", val == true)
					end
				end,
			})
			table.insert(list, {
				key       = "NpcShowCorpseNames",
				label     = "⑦ 死体名の自動表示",
				shortDesc = "討伐時のモンスター・キャラクター死体名を自動表示",
				desc      = "モンスターやキャラクターの死体が生成された際、自動的に死体名を頭上に表示します。",
				type      = "boolean",
				getValue  = function()
					return go.showCorpseNames == true
				end,
				setValue  = function(val)
					if SystemData and SystemData.Settings and SystemData.Settings.GameOptions then
						SystemData.Settings.GameOptions.showCorpseNames = (val == true)
						ApplyEngineSettingsChange()
					end
				end,
			})
			return list
		end

		if subTab == "handle" then
			table.insert(list, {
				key            = "ObjectHandleFilter",
				label          = "① Ctrl+Shift ハンドル対象",
				shortDesc      = "一括表示する対象のフィルタ切替",
				desc           = "Ctrl+Shift 押下時に一括表示するオブジェクトハンドルの対象（すべて / 死体のみ / モバイル / アイテムのみ / NPC）を選択します。",
				type           = "number",
				choices        = { fDynamic, fCorpse, fMobile, fItems, fNPC },
				choiceBtnWidth = 66,
				choiceBtnGap   = 4,
				getValue       = function()
					return tonumber(go.objectHandleFilter) or fDynamic
				end,
				setValue       = function(val)
					if ObjectHandleWindow and ObjectHandleWindow.SetFilterPreset then
						ObjectHandleWindow.SetFilterPreset(tonumber(val) or fDynamic)
					elseif SystemData and SystemData.Settings and SystemData.Settings.GameOptions then
						SystemData.Settings.GameOptions.objectHandleFilter = tonumber(val) or fDynamic
						ApplyEngineSettingsChange()
					end
				end,
				formatChoice   = function(c)
					if c == fCorpse then return "死体" end
					if c == fMobile then return "モバイル" end
					if c == fItems  then return "アイテム" end
					if c == fNPC    then return "NPC" end
					return "すべて"
				end,
			})
			table.insert(list, {
				key        = "ObjectHandleBgAlpha",
				label      = "② ハンドル背景の不透明度（半透明調整）",
				shortDesc  = "8%（極薄クリア）〜 90%（濃色） ※文字は縁取り付きで常に鮮明",
				desc       = "オブジェクトハンドルプレート背景の不透明度を 8% 〜 90%（標準 30%＝70%透過）で調整します。中抜き1px枠＋単層ガラス構造により2重透過の暗転を防ぎ、地面や金貨の山がくっきり透けて見えます。",
				type       = "slider",
				min        = 8,
				max        = 90,
				step       = 2,
				defaultVal = 30,
				minHint    = "◀ 8% 極薄",
				maxHint    = "90% 濃色 ▶",
				resetText  = "標準",
				getValue   = function()
					return (ObjectHandleWindow and ObjectHandleWindow.GetBgAlphaPct and ObjectHandleWindow.GetBgAlphaPct()) or 30
				end,
				setValue   = function(val)
					if ObjectHandleWindow and ObjectHandleWindow.SetBgAlphaPct then
						ObjectHandleWindow.SetBgAlphaPct(val)
					end
				end,
				formatValue = function(val)
					return string.format("%d%%", math.floor((tonumber(val) or 30) + 0.5))
				end,
			})
			table.insert(list, {
				key            = "ObjectHandleScalePct",
				label          = "③ ハンドルの表示倍率",
				shortDesc      = "ハンドルプレートの表示サイズ（75〜115%）",
				desc           = "Ctrl+Shift で表示されるオブジェクトハンドルプレート全体の表示サイズ倍率（75% 〜 115%）を調整します。",
				type           = "number",
				choices        = { 75, 85, 95, 100, 115 },
				choiceBtnWidth = 46,
				choiceBtnGap   = 4,
				getValue       = function()
					return (ObjectHandleWindow and ObjectHandleWindow.GetScalePct and ObjectHandleWindow.GetScalePct()) or 85
				end,
				setValue       = function(val)
					if ObjectHandleWindow and ObjectHandleWindow.SetScalePct then
						ObjectHandleWindow.SetScalePct(tonumber(val) or 85)
					end
				end,
				formatChoice   = function(c)
					return string.format("%d%%", tonumber(c) or 85)
				end,
			})
			table.insert(list, {
				key            = "ObjectHandleMaxCount",
				label          = "④ 最大同時表示数（負荷上限）",
				shortDesc      = "未開封死体・足元に近い順で優先抽出（32〜150件）",
				desc           = "湧き場（Champ）等で大量のアイテムや死体がある場面でもフレーム落ちを防ぐため、同時表示上限を設定します。上限を超える場合は『未開封の死体・モバイル・足元に近い順』に優先表示されます。",
				type           = "number",
				choices        = { 32, 64, 100, 150 },
				choiceBtnWidth = 52,
				choiceBtnGap   = 5,
				getValue       = function()
					return (ObjectHandleWindow and ObjectHandleWindow.GetMaxHandles and ObjectHandleWindow.GetMaxHandles()) or 64
				end,
				setValue       = function(val)
					if ObjectHandleWindow and ObjectHandleWindow.SetMaxHandles then
						ObjectHandleWindow.SetMaxHandles(tonumber(val) or 64)
					end
				end,
				formatChoice   = function(c)
					return string.format("%d件", tonumber(c) or 64)
				end,
			})
			table.insert(list, {
				key       = "ObjectHandleCascade",
				label     = "⑤ 重なり防止の自動縦ずらし展開",
				shortDesc = "同一マスや横並びで重なるハンドルを自動で段違いに整列",
				desc      = "同じ座標に積み重なった死体・ゴールドや、隣接タイルで横方向に重なるハンドルプレートを自動検知し、段違いに縦ずらし展開して1つずつクリックできるようにします。",
				type      = "boolean",
				getValue  = function()
					return (ObjectHandleWindow and ObjectHandleWindow.GetCascadeEnabled and ObjectHandleWindow.GetCascadeEnabled()) ~= false
				end,
				setValue  = function(val)
					if ObjectHandleWindow and ObjectHandleWindow.SetCascadeEnabled then
						ObjectHandleWindow.SetCascadeEnabled(val == true)
					end
				end,
			})
			table.insert(list, {
				key            = "ObjectHandleCorpseMode",
				label          = "⑥ 開封済み死体の表示方法",
				shortDesc      = "一度開けた死体に ✓ チェック表示 / 自動非表示 / 通常",
				desc           = "一度開いた死体のハンドル表示方法を選択します。『✓チェック』を選ぶと開封済み死体の先頭に ✓ マークと落ち着いた緑アクセントが付き、未開封の金色の死体と一目で区別できます。",
				type           = "string",
				choices        = { "check", "hide", "normal" },
				choiceBtnWidth = 86,
				choiceBtnGap   = 5,
				getValue       = function()
					return (ObjectHandleWindow and ObjectHandleWindow.GetCorpseOpenedMode and ObjectHandleWindow.GetCorpseOpenedMode()) or "check"
				end,
				setValue       = function(val)
					if ObjectHandleWindow and ObjectHandleWindow.SetCorpseOpenedMode then
						ObjectHandleWindow.SetCorpseOpenedMode(tostring(val or "check"))
					end
				end,
				formatChoice   = function(c)
					if c == "hide"   then return "自動非表示" end
					if c == "normal" then return "通常表示" end
					return "✓チェック"
				end,
			})
			table.insert(list, {
				key       = "ObjectHandleRightClickIgnore",
				label     = "⑦ 右クリックで一時除外（イグノア記憶）",
				shortDesc = "右クリックで閉じた死体・不要品を押し直し時も再表示しない",
				desc      = "ON にすると、右クリックで閉じたオブジェクトハンドルを一時除外リストに記憶し、Ctrl+Shift を押し直しても再表示しません（クイックバーの［除N］ボタンからワンクリックで全解除可能）。",
				type      = "boolean",
				getValue  = function()
					return (ObjectHandleWindow and ObjectHandleWindow.GetRightClickIgnore and ObjectHandleWindow.GetRightClickIgnore()) ~= false
				end,
				setValue  = function(val)
					if ObjectHandleWindow and ObjectHandleWindow.SetRightClickIgnore then
						ObjectHandleWindow.SetRightClickIgnore(val == true)
					end
				end,
			})
			table.insert(list, {
				key            = "ObjectHandleQuickBarMode",
				label          = "⑧ クイック切替・ピン留めバーの表示",
				shortDesc      = "固定(Pin)・対象切替・除外解除を行う小型ミニバー",
				desc           = "ピン留め固定［固定］・対象ワンタッチ切替［全/死体/モバ/物/NPC］・整列切替・除外解除を行えるテーマ非依存ミニバーの表示方法（ハンドル表示連動 / 常時表示 / 非表示）を切り替えます。",
				type           = "string",
				choices        = { "auto", "always", "off" },
				choiceBtnWidth = 82,
				choiceBtnGap   = 5,
				getValue       = function()
					return (ObjectHandleWindow and ObjectHandleWindow.GetQuickBarMode and ObjectHandleWindow.GetQuickBarMode()) or "auto"
				end,
				setValue       = function(val)
					if ObjectHandleWindow and ObjectHandleWindow.SetQuickBarMode then
						ObjectHandleWindow.SetQuickBarMode(tostring(val or "auto"))
					end
				end,
				formatChoice   = function(c)
					if c == "always" then return "常時表示" end
					if c == "off"    then return "非表示" end
					return "連動表示"
				end,
			})
			return list
		end

		-- subTab == "common" ("頭上共通")
		table.insert(list, {
			key       = "OverheadChatFadeDelay",
			label     = "① 頭上チャットの表示時間",
			shortDesc = "通常発言・エモートの吹き出しが消えるまでの秒数",
			desc      = "キャラクター頭上に表示された通常発言・エモートが自動的に消えるまでの秒数（5秒 / 10秒 / 30秒 / 60秒）を切り替えます（②で『発言と共通』を選択時は呪文詠唱にも適用）。",
			type      = "number",
			choices   = { 1, 2, 3, 4 },
			getValue  = function()
				local v = tonumber(uiSet.OverheadChatFadeDelay) or 2
				if v < 1 or v > 4 then v = 2 end
				return v
			end,
			setValue  = function(val)
				local v = tonumber(val) or 2
				if SystemData and SystemData.Settings and SystemData.Settings.Interface then
					SystemData.Settings.Interface.OverheadChatFadeDelay = v
					ApplyEngineSettingsChange()
				end
				if OverheadText and OverheadText.UpdateSettings then
					OverheadText.UpdateSettings()
				end
			end,
			formatChoice = function(c)
				local map = { [1] = "5秒", [2] = "10秒", [3] = "30秒", [4] = "60秒" }
				return map[tonumber(c) or 2] or "10秒"
			end,
		})
		table.insert(list, {
			key            = "OverheadSpellAliveMode",
			label          = "② 呪文詠唱の頭上表示時間",
			shortDesc      = "詠唱バー連動 / スライダー秒数指定 / 発言と共通 から選択",
			desc           = "呪文詠唱（パワーワード）の頭上表示時間を『詠唱バー連動（呪文ごとの詠唱完了・ターゲット出現・妨害と同時に消去）』『スライダー（③の0.20〜4.00秒指定）』『発言と共通（①と同じ秒数）』の3種類から選択します。",
			type           = "number",
			choices        = { 0, 1, 2 },
			choiceBtnWidth = 94,
			choiceBtnGap   = 5,
			getValue       = function()
				if OverheadText and OverheadText.GetSpellAliveMode then
					return OverheadText.GetSpellAliveMode()
				end
				return 0
			end,
			setValue       = function(val)
				if OverheadText and OverheadText.SetSpellAliveMode then
					OverheadText.SetSpellAliveMode(tonumber(val) or 0)
				end
			end,
			formatChoice   = function(c)
				local v = tonumber(c) or 0
				if v <= 0 then return "詠唱バー連動" end
				if v == 1 then return "スライダー" end
				return "発言と共通"
			end,
		})
		table.insert(list, {
			key          = "OverheadSpellAliveSec",
			label        = "③ 呪文詠唱の表示秒数（スライダー）",
			shortDesc    = "0.20秒 〜 4.00秒（操作すると『スライダー』選択へ自動切替）",
			desc         = "呪文詠唱テキストの表示時間を 0.20秒 〜 4.00秒（0.05秒刻み・標準 1.50秒）の範囲で調整します。『詠唱バー連動』や『発言と共通』を選択中にスライダーを動かした場合も、自動的に『スライダー』へ切り替わります。",
			type         = "slider",
			min          = 0.20,
			max          = 4.00,
			step         = 0.05,
			defaultVal   = 1.50,
			minHint      = "◀ 0.20秒",
			maxHint      = "4.00秒 ▶",
			resetText    = "標準",
			getValue     = function()
				if OverheadText and OverheadText.GetSpellAliveSec then
					return OverheadText.GetSpellAliveSec()
				end
				return 1.50
			end,
			setValue     = function(val)
				if OverheadText and OverheadText.SetSpellAliveSec then
					OverheadText.SetSpellAliveSec(val, true)
				end
			end,
			formatValue  = function(val)
				local v = tonumber(val) or 1.50
				local mode = (OverheadText and OverheadText.GetSpellAliveMode and OverheadText.GetSpellAliveMode()) or 0
				if mode == 0 then
					return string.format("連動 (%.2f秒)", v)
				elseif mode == 2 then
					return string.format("共通 (%.2f秒)", v)
				end
				return string.format("%.2f秒", v)
			end,
			onSlideExtra = function()
				local UI = Artemis and Artemis.UI
				local win = SM.WindowName
				if UI and DoesWindowNameExist(win .. "Row2Choice2") then
					UI.SetButtonStyle(win .. "Row2Choice1", "default", "詠唱バー連動")
					UI.SetButtonStyle(win .. "Row2Choice2", "primary", "スライダー")
					UI.SetButtonStyle(win .. "Row2Choice3", "default", "発言と共通")
				end
			end,
		})
		table.insert(list, {
			key       = "ShowDamageNumbers",
			label     = "④ 与ダメ・被ダメ数字の表示",
			shortDesc = "戦闘中のダメージ数字を頭上にポップアップ",
			desc      = "戦闘時に与えたダメージ（黄／50以上の強打は橙拡大）や受けたダメージ（自キャラ赤 -N／ペット紫 -N）を頭上に滑らかに表示します。",
			type      = "boolean",
			getValue  = function()
				return (DamageWindow and DamageWindow.Enabled) ~= false
			end,
			setValue  = function(val)
				if DamageWindow and DamageWindow.SetEnabled then
					DamageWindow.SetEnabled(val == true)
				end
			end,
		})
		table.insert(list, {
			key       = "FilterPoisonSpam",
			label     = "⑤ 毒スリップエモートの非表示",
			shortDesc = "* looks ill * 等の毒エモート頭上表示を抑制",
			desc      = "毒状態による周期エモート（* looks ill * 等）の頭上吹き出しを非表示にし、詠唱や重要な発言が押し流されるのを防ぎます。",
			type      = "boolean",
			getValue  = function()
				return (OverheadText and OverheadText.FilterPoisonSpam) == true
			end,
			setValue  = function(val)
				if OverheadText and OverheadText.SetFilterPoisonSpam then
					OverheadText.SetFilterPoisonSpam(val == true)
				end
			end,
		})
		table.insert(list, {
			key            = "OverheadScalePct",
			label          = "⑥ 頭上文字・ゲージの表示倍率",
			shortDesc      = "頭上ネーム・HPバー・詠唱・ダメージ数字の倍率",
			desc           = "キャラクター名・ステータスバー・詠唱中ゲージ・頭上チャット・ダメージ数字の表示サイズ倍率（80% 〜 130%）を調整します。",
			type           = "number",
			choices        = { 80, 90, 100, 115, 130 },
			choiceBtnWidth = 45,
			choiceBtnGap   = 4,
			getValue       = function()
				return (OverheadText and OverheadText.GetScalePct and OverheadText.GetScalePct()) or 100
			end,
			setValue       = function(val)
				if OverheadText and OverheadText.SetScalePct then
					OverheadText.SetScalePct(tonumber(val) or 100)
				end
			end,
			formatChoice   = function(c)
				return string.format("%d%%", tonumber(c) or 100)
			end,
		})
		return list
	end

	if catId == "UOGraphics" then
		local res = (SystemData and SystemData.Settings and SystemData.Settings.Resolution) or {}
		local go  = (SystemData and SystemData.Settings and SystemData.Settings.GameOptions) or {}
		local opt = (SystemData and SystemData.Settings and SystemData.Settings.Optimization) or {}

		table.insert(list, {
			key       = "FramerateMax",
			label     = "① 最大フレームレート（FPS上限）",
			shortDesc = "描画フレームレートの上限（30〜200）",
			desc      = "クライアントの最大描画フレームレート（30 〜 200 FPS）を設定します。高リフレッシュレート環境にも対応します。",
			type      = "number",
			choices   = { 30, 60, 100, 120, 140, 200 },
			getValue  = function()
				return tonumber(res.framerateMax) or 60
			end,
			setValue  = function(val)
				if SystemData and SystemData.Settings and SystemData.Settings.Resolution then
					SystemData.Settings.Resolution.framerateMax = tonumber(val) or 60
					ApplyEngineSettingsChange()
				end
			end,
			formatChoice = function(c)
				return tostring(c)
			end,
		})
		table.insert(list, {
			key       = "CircleOfTrans",
			label     = "② 透過円（壁・屋根の半透明化）",
			shortDesc = "自キャラ周囲の壁や屋根を半透明に透過",
			desc      = "キャラクター周囲の壁や屋根を半透明にし、建物の裏側に隠れたモンスターやアイテムを見やすくします。",
			type      = "boolean",
			getValue  = function()
				return go.circleOfTransEnabled == true
			end,
			setValue  = function(val)
				if SystemData and SystemData.Settings and SystemData.Settings.GameOptions then
					SystemData.Settings.GameOptions.circleOfTransEnabled = (val == true)
					ApplyEngineSettingsChange()
				end
			end,
		})
		table.insert(list, {
			key       = "DisplayFoliage",
			label     = "③ 木の葉の表示",
			shortDesc = "OFFで樹木の葉を隠しフィールド視認性向上",
			desc      = "OFFにすると森や樹木の葉を非表示にし、フィールド上のモンスターや通路の視認性を大幅に向上させます。",
			type      = "boolean",
			getValue  = function()
				return res.displayFoliage == true
			end,
			setValue  = function(val)
				if SystemData and SystemData.Settings and SystemData.Settings.Resolution then
					SystemData.Settings.Resolution.displayFoliage = (val == true)
					ApplyEngineSettingsChange()
				end
			end,
		})
		table.insert(list, {
			key       = "ShowShadows",
			label     = "④ 影の表示",
			shortDesc = "建物・樹木・キャラクターの影描画切替",
			desc      = "フィールド上の建物・樹木・キャラクターの影描画の ON / OFF を切り替えます。",
			type      = "boolean",
			getValue  = function()
				return res.showShadows == true
			end,
			setValue  = function(val)
				if SystemData and SystemData.Settings and SystemData.Settings.Resolution then
					SystemData.Settings.Resolution.showShadows = (val == true)
					ApplyEngineSettingsChange()
				end
			end,
		})
		table.insert(list, {
			key       = "EnableVSync",
			label     = "⑤ 垂直同期",
			shortDesc = "画面の横ズレ（ティアリング）を抑止",
			desc      = "モニターのリフレッシュレートと描画タイミングを同期させ、画面のチラつきやティアリングを抑えます。",
			type      = "boolean",
			getValue  = function()
				return res.enableVSync == true
			end,
			setValue  = function(val)
				if SystemData and SystemData.Settings and SystemData.Settings.Resolution then
					SystemData.Settings.Resolution.enableVSync = (val == true)
					ApplyEngineSettingsChange()
				end
			end,
		})
		table.insert(list, {
			key       = "DisplayAllHouseContents",
			label     = "⑥ 家の中の全アイテム表示",
			shortDesc = "ハウス内の全内装・コンテナ類を描画",
			desc      = "カスタマイズハウス内のすべての内装・装飾品・コンテナ類を省略せず描画します。",
			type      = "boolean",
			getValue  = function()
				return opt.bDisplayAllHouseContents == true
			end,
			setValue  = function(val)
				if SystemData and SystemData.Settings and SystemData.Settings.Optimization then
					SystemData.Settings.Optimization.bDisplayAllHouseContents = (val == true)
					ApplyEngineSettingsChange()
				end
			end,
		})
		return list
	end

	if catId == "UOSound" then
		local snd = (SystemData and SystemData.Settings and SystemData.Settings.Sound) or {}
		local function QuantizeVol(v)
			local pct = math.floor((tonumber(v) or 0.5) * 100 + 0.5)
			local best = 50
			local bestDiff = 999
			for _, c in ipairs({ 0, 20, 40, 60, 80, 100 }) do
				local d = math.abs(pct - c)
				if d < bestDiff then
					bestDiff = d
					best = c
				end
			end
			return best
		end

		table.insert(list, {
			key       = "MasterEnabled",
			label     = "① マスター音量の有効化",
			shortDesc = "ゲーム全体のサウンド出力 ON / OFF",
			desc      = "ゲーム全体のサウンド出力（効果音・BGM・足音すべて）の ON / OFF を一括で切り替えます。",
			type      = "boolean",
			getValue  = function()
				return (snd.master and snd.master.enabled) ~= false
			end,
			setValue  = function(val)
				if snd.master then
					snd.master.enabled = (val == true)
					ApplyEngineSettingsChange()
				end
			end,
		})
		table.insert(list, {
			key       = "MasterVolume",
			label     = "② マスター音量レベル",
			shortDesc = "ゲーム全体の基本音量（0%〜100%）",
			desc      = "ゲーム全体の基本音量レベルを 0% 〜 100% の範囲で調整します。",
			type      = "number",
			choices   = { 0, 20, 40, 60, 80, 100 },
			getValue  = function()
				return QuantizeVol(snd.master and snd.master.volume)
			end,
			setValue  = function(val)
				if snd.master then
					snd.master.volume = (tonumber(val) or 50) / 100.0
					ApplyEngineSettingsChange()
				end
			end,
			formatChoice = function(c) return tostring(c) .. "%" end,
		})
		table.insert(list, {
			key       = "EffectsEnabled",
			label     = "③ 効果音の有効化",
			shortDesc = "呪文・打撃・環境音などの効果音切替",
			desc      = "呪文詠唱・武器打撃音・環境音などの効果音（SE）の ON / OFF を切り替えます。",
			type      = "boolean",
			getValue  = function()
				return (snd.effects and snd.effects.enabled) ~= false
			end,
			setValue  = function(val)
				if snd.effects then
					snd.effects.enabled = (val == true)
					ApplyEngineSettingsChange()
				end
			end,
		})
		table.insert(list, {
			key       = "EffectsVolume",
			label     = "④ 効果音レベル",
			shortDesc = "効果音の音量バランス（0%〜100%）",
			desc      = "効果音（SE）の音量レベルを 0% 〜 100% の範囲で調整します。",
			type      = "number",
			choices   = { 0, 20, 40, 60, 80, 100 },
			getValue  = function()
				return QuantizeVol(snd.effects and snd.effects.volume)
			end,
			setValue  = function(val)
				if snd.effects then
					snd.effects.volume = (tonumber(val) or 50) / 100.0
					ApplyEngineSettingsChange()
				end
			end,
			formatChoice = function(c) return tostring(c) .. "%" end,
		})
		table.insert(list, {
			key       = "MusicEnabled",
			label     = "⑤ BGMの有効化",
			shortDesc = "街・フィールド・戦闘BGMの再生切替",
			desc      = "街・フィールド・戦闘BGM（音楽）の再生 ON / OFF を切り替えます。",
			type      = "boolean",
			getValue  = function()
				return (snd.music and snd.music.enabled) ~= false
			end,
			setValue  = function(val)
				if snd.music then
					snd.music.enabled = (val == true)
					ApplyEngineSettingsChange()
				end
			end,
		})
		table.insert(list, {
			key       = "MusicVolume",
			label     = "⑥ BGM音量レベル",
			shortDesc = "BGMの音量バランス（0%〜100%）",
			desc      = "BGM（音楽）の音量レベルを 0% 〜 100% の範囲で調整します。",
			type      = "number",
			choices   = { 0, 20, 40, 60, 80, 100 },
			getValue  = function()
				return QuantizeVol(snd.music and snd.music.volume)
			end,
			setValue  = function(val)
				if snd.music then
					snd.music.volume = (tonumber(val) or 50) / 100.0
					ApplyEngineSettingsChange()
				end
			end,
			formatChoice = function(c) return tostring(c) .. "%" end,
		})
		table.insert(list, {
			key       = "FootstepsEnabled",
			label     = "⑦ 足音の再生",
			shortDesc = "歩行・騎乗移動時の足音効果音切替",
			desc      = "キャラクターの歩行時や騎乗移動時の足音効果音の ON / OFF を切り替えます。",
			type      = "boolean",
			getValue  = function()
				return (snd.footsteps and snd.footsteps.enabled) ~= false
			end,
			setValue  = function(val)
				if snd.footsteps then
					snd.footsteps.enabled = (val == true)
					ApplyEngineSettingsChange()
				end
			end,
		})
		return list
	end

	if catId == "UOGameOptions" then
		local go = (SystemData and SystemData.Settings and SystemData.Settings.GameOptions) or {}

		table.insert(list, {
			key       = "AlwaysRun",
			label     = "① 常時走る",
			shortDesc = "カーソルが近くても常に走り状態で移動",
			desc      = "ONにすると、マウス移動時にカーソルをキャラクターの近くに置いても常に走り状態で移動します。",
			type      = "boolean",
			getValue  = function() return go.alwaysRun == true end,
			setValue  = function(val)
				go.alwaysRun = (val == true)
				ApplyEngineSettingsChange()
			end,
		})
		table.insert(list, {
			key       = "QueryCriminal",
			label     = "② 犯罪行為の確認警告",
			shortDesc = "犯罪になる行動の前に警告画面を表示",
			desc      = "青ネームや灰ネームへの犯罪行動になる操作を行う前に、確認ダイアログを表示して誤操作を防ぎます。",
			type      = "boolean",
			getValue  = function() return go.queryBeforeCriminalAction == true end,
			setValue  = function(val)
				go.queryBeforeCriminalAction = (val == true)
				ApplyEngineSettingsChange()
			end,
		})
		table.insert(list, {
			key       = "NoWarOnPets",
			label     = "③ ペットへの誤攻撃防止",
			shortDesc = "戦闘中の自ペット・味方ペット誤攻撃抑止",
			desc      = "戦闘モード中に自分のペットや味方ペットを誤ってダブルクリック攻撃してしまうのを防ぎます。",
			type      = "boolean",
			getValue  = function() return go.noWarOnPets == true end,
			setValue  = function(val)
				local b = (val == true)
				go.noWarOnPets = b
				if Interface and Interface.SaveBoolean then
					Interface.SaveBoolean("noWarOnPets", b)
				end
				ApplyEngineSettingsChange()
			end,
		})
		table.insert(list, {
			key       = "NoWarOnParty",
			label     = "④ パーティメンバーへの誤攻撃防止",
			shortDesc = "戦闘中のパーティメンバー誤攻撃抑止",
			desc      = "戦闘モード中にパーティメンバーを誤ってダブルクリック攻撃してしまうのを防ぎます。",
			type      = "boolean",
			getValue  = function() return go.noWarOnParty == true end,
			setValue  = function(val)
				local b = (val == true)
				go.noWarOnParty = b
				if Interface and Interface.SaveBoolean then
					Interface.SaveBoolean("noWarOnParty", b)
				end
				ApplyEngineSettingsChange()
			end,
		})
		table.insert(list, {
			key       = "NoWarOnFriendly",
			label     = "⑤ 味方ギルドへの誤攻撃防止",
			shortDesc = "戦闘中の自ギルド・同盟メンバー誤攻撃抑止",
			desc      = "戦闘モード中に自ギルドおよび同盟ギルドメンバーを誤ってダブルクリック攻撃するのを防ぎます。",
			type      = "boolean",
			getValue  = function() return go.noWarOnFriendly == true end,
			setValue  = function(val)
				local b = (val == true)
				go.noWarOnFriendly = b
				if Interface and Interface.SaveBoolean then
					Interface.SaveBoolean("noWarOnFriendly", b)
				end
				ApplyEngineSettingsChange()
			end,
		})
		table.insert(list, {
			key           = "HoldShiftUnstack",
			label         = "⑥ Shift＋ドラッグで個数分割",
			shortDesc     = "個数指定ウィンドウ実装後に有効化",
			desc          = "ONにすると通常ドラッグで全数移動し、Shift＋ドラッグで個数指定ダイアログを開きます（現在未実装）。",
			type          = "boolean",
			strikethrough = not DoesWindowNameExist("GenericQuantity"),
			getValue      = function() return go.holdShiftToUnstack == true end,
			setValue      = function(val)
				go.holdShiftToUnstack = (val == true)
				ApplyEngineSettingsChange()
			end,
		})
		table.insert(list, {
			key           = "ShowCorpseNames",
			label         = "⑦ 死体名の自動表示",
			shortDesc     = "死体生成時に死体名を自動で頭上表示",
			desc          = "モンスターやプレイヤーの死体が生成された際、自動的に死体名を頭上に表示します。",
			type          = "boolean",
			strikethrough = false,
			getValue      = function() return go.showCorpseNames == true end,
			setValue      = function(val)
				go.showCorpseNames = (val == true)
				ApplyEngineSettingsChange()
			end,
		})
		table.insert(list, SM.MakeMouseWheelOption("⑧"))

		local VRM = Artemis and Artemis.VeteranReward
		local hasParkedVet = (VRM and VRM.HasActiveParkedGump and VRM.HasActiveParkedGump()) == true
		local curVetStyle  = (VRM and VRM.GetDisplayStyle and VRM.GetDisplayStyle()) or "original"
		table.insert(list, {
			key       = "VetRewardAutoShow",
			label     = "⑨ ログイン時に年次褒賞画面を自動表示する",
			shortDesc = (curVetStyle == "original")
				and "ON時はログイン時点でオリジナルの取得確認(Yes/No)を表示"
				or "OFF時は画面に出さず裏で保持（いつでも下のボタンから呼出可）",
			desc      = "キャラクター作成時の初期値は『ON（有効）』です。未受取の年次褒賞がある際、下の⑩で『✓ オリジナル（初期値）』選択時はログインした時点でUOオリジナルの褒賞取得確認画面（取得しますか？ OK/Cancel）を表示し、『✓ Artemis用』選択時は検索対応セレクターを開きます。OFF時は裏で保持するため、［褒賞画面を開く］からいつでも呼び出せます。",
			type      = "boolean",
			getValue  = function()
				if VRM and VRM.GetAutoShowOnLogin then
					return VRM.GetAutoShowOnLogin() == true
				end
				return Interface and Interface.LoadBoolean and Interface.LoadBoolean("Artemis_VetRewardAutoShow", true) ~= false
			end,
			setValue  = function(val)
				if VRM and VRM.SetAutoShowOnLogin then
					VRM.SetAutoShowOnLogin(val == true)
				elseif Interface and Interface.SaveBoolean then
					Interface.SaveBoolean("Artemis_VetRewardAutoShow", val == true)
				end
			end,
		})
		table.insert(list, {
			key             = "OpenVetRewardBrowser",
			label           = hasParkedVet and "⑩ 年次褒賞画面 （未受取あり）" or "⑩ 年次褒賞（長期報奨）画面",
			shortDesc       = (curVetStyle == "original")
				and (hasParkedVet and "★未受取あり｜標準の確認・選択画面で表示" or "ログイン時に標準の取得確認(Yes/No)を表示")
				or (hasParkedVet and "★未受取あり｜Artemis検索セレクターで表示" or "検索対応のArtemis専用セレクターで表示"),
			desc            = "キャラクター作成時の初期値は『✓ オリジナル』です。褒賞画面の表示方式を『✓ Artemis用（検索・アイコン付きセレクター）』と『✓ オリジナル（ログイン時点でUO標準の取得確認 Yes/No 画面を表示）』のチェックで切り替えられます。右端の［褒賞画面を開く］から選択中の方式でいつでも呼び出せます。",
			type            = "choice_action",
			choices         = { "artemis", "original" },
			choiceBtnWidth  = 100,
			choiceBtnGap    = 4,
			choiceFontScale = 0.80,
			getValue        = function()
				if VRM and VRM.GetDisplayStyle then
					return VRM.GetDisplayStyle()
				end
				return "original"
			end,
			setValue        = function(val)
				if VRM and VRM.SetDisplayStyle then
					VRM.SetDisplayStyle(val)
				end
			end,
			formatChoice    = function(c, isSelected)
				if c == "original" then
					return isSelected and "✓ オリジナル" or "□ オリジナル"
				end
				return isSelected and "✓ Artemis用" or "□ Artemis用"
			end,
			formatChoiceTooltip = function(c)
				if c == "original" then
					return "【✓ オリジナル（UO標準ガンプ表示・初期値）】\nチェックを入れると、ログインした時点でUOオリジナルの褒賞取得確認画面（取得しますか？ OK/Cancel）をそのまま表示します。\n・OK を押すとオリジナルの褒賞選択ガンプが開きます。\n・右クリックや Cancel で閉じても破棄されず、右隣の［褒賞画面を開く］から再度開けます。"
				end
				return "【✓ Artemis用（検索・カテゴリ対応セレクター）】\nチェックを入れると、大きな文字・UOアイテムアイコン・日英キーワード検索に対応した Artemis 専用の年次褒賞セレクターで表示します。\n・セレクター内右上のボタンからオリジナル標準ガンプへ1クリックで切り替えることも可能です。"
			end,
			actionText      = "褒賞画面を開く",
			actionBtnWidth  = 118,
			actionStyle     = hasParkedVet and "warning" or "primary",
			onAction        = function()
				if VRM and VRM.OpenRewardBrowser then
					VRM.OpenRewardBrowser()
				end
			end,
		})
		return list
	end

	if catId == "Entertainment" then
		local Ent = Artemis and Artemis.Entertainment
		table.insert(list, {
			key        = "OpenEntHub",
			label      = "① エンタメ＆冒険ハブを開く",
			shortDesc  = "冒険リザルト・タロット運勢・酒場ダイス・名所スタンプ帳・撮影を起動",
			desc       = "上部コントロールバーの [★ 遊] ボタンと同じ『エンタメ＆冒険ハブ』ウィンドウを開きます。",
			type       = "action",
			actionText = "★ ハブを開く",
			onAction   = function()
				if Ent and Ent.OpenTab then
					Ent.OpenTab(Ent.ActiveTab or "summary")
				end
			end,
		})
		table.insert(list, {
			key       = "ComboFX",
			label     = "② 戦闘コンボ＆ダメージランク演出",
			shortDesc = "連続攻撃ヒット時にコンボ数・累計ダメージ・ランク評価バナーを表示",
			desc      = "連続ヒット時に画面脇へコンボカウンターを表示します。非戦闘時のフレーム負荷は完全にゼロ（0.00ms）です。",
			type      = "boolean",
			getValue  = function() return not (Ent and Ent.ComboFXEnabled == false) end,
			setValue  = function(val)
				if Ent then
					Ent.ComboFXEnabled = (val == true)
					if not Ent.ComboFXEnabled and DoesWindowNameExist(Ent.ComboBannerName) then
						WindowSetShowing(Ent.ComboBannerName, false)
					end
					Ent.SaveSettings()
					Ent.RefreshHubUI()
				end
			end,
		})
		table.insert(list, {
			key       = "ToastFX",
			label     = "③ 名所踏破スタンプ・実績解除ポップアップ",
			shortDesc = "八徳の神殿・名所到達時やプレイ実績達成時に黄金トースト通知を表示",
			desc      = "ブリタニアの名所を訪れた際やプレイ実績を達成した瞬間に、画面上部へ通知バナーをスライド表示します。",
			type      = "boolean",
			getValue  = function() return not (Ent and Ent.ToastFXEnabled == false) end,
			setValue  = function(val)
				if Ent then
					Ent.ToastFXEnabled = (val == true)
					Ent.SaveSettings()
					Ent.RefreshHubUI()
				end
			end,
		})
		table.insert(list, {
			key       = "CombatMute",
			label     = "④ 戦時・戦闘中の自動退避＆視界保護",
			shortDesc = "Warモード突入時や戦闘中はハブ画面を自動で一時退避し通知を保留",
			desc      = "PvPやボス戦で邪魔にならないよう、戦闘開始時にハブ画面を自動で隠し、戦闘終了後に元へ戻します。",
			type      = "boolean",
			getValue  = function() return not (Ent and Ent.CombatMuteEnabled == false) end,
			setValue  = function(val)
				if Ent then
					Ent.CombatMuteEnabled = (val == true)
					Ent.SaveSettings()
					Ent.RefreshHubUI()
				end
			end,
		})
		table.insert(list, {
			key       = "ItemTrigger",
			label     = "⑤ 実物アイテム（サイコロ・タロット）連動起動",
			shortDesc = "カバン内の『サイコロとカップ』『タロット』使用時に対応タブを自動表示",
			desc      = "UO内の実物小道具アイテムをダブルクリックした際、対応する酒場ダイス盤やタロット画面を連動して開きます（戦闘中は無効）。",
			type      = "boolean",
			getValue  = function() return not (Ent and Ent.ItemTriggerEnabled == false) end,
			setValue  = function(val)
				if Ent then
					Ent.ItemTriggerEnabled = (val == true)
					Ent.SaveSettings()
					Ent.RefreshHubUI()
				end
			end,
		})
		table.insert(list, {
			key       = "DiceHook",
			label     = "⑥ 酒場ダイス出目ログの自動集計",
			shortDesc = "周囲のプレイヤーが振ったUO公式ダイスロールの出目を自動で集計",
			desc      = "酒場イベント等で周囲のプレイヤーが振ったサイコロ発言を自動検出し、ランキングボードにリアルタイム集計します。",
			type      = "boolean",
			getValue  = function() return not (Ent and Ent.DiceHookEnabled == false) end,
			setValue  = function(val)
				if Ent then
					Ent.DiceHookEnabled = (val == true)
					Ent.SaveSettings()
					Ent.RefreshHubUI()
				end
			end,
		})
		table.insert(list, {
			key       = "BestiaryLootHook",
			label     = "⑦ モンスター図鑑自動記録 ＆ 神引き戦利品スポットライト",
			shortDesc = "ターゲット・交戦・討伐時の図鑑自動記録と、伝説級アイテム鑑定時の金枠演出",
			desc      = "モンスターをターゲット・交戦・討伐した際に『ブリタニア・モンスター図鑑』を自動更新し、さらに高スコア装備やアーティファクトをツールチップ鑑定した瞬間にスポットライト通知を表示します。",
			type      = "boolean",
			getValue  = function() return not (Ent and Ent.BestiaryEnabled == false and Ent.LegendaryLootEnabled == false) end,
			setValue  = function(val)
				if Ent then
					local b = (val == true)
					Ent.BestiaryEnabled      = b
					Ent.LegendaryLootEnabled = b
					Ent.SaveSettings()
					Ent.RefreshHubUI()
				end
			end,
		})
		table.insert(list, {
			key       = "CompanionHUD",
			label     = "⑧ デスクトップ相棒マスコット常駐 ＆ 愛馬・ペット頭上トーク",
			shortDesc = "画面上の相棒マスコット常駐（HP低下・毒・重量警告）と実ペットの頭上セリフ",
			desc      = "画面上に小さな相棒マスコット（ウィスプ・チビ竜・スライム・ユニコーン）を常駐させ、HP低下や毒・重量超過時にリアクションさせます。また実ペットとの絆トークも連動します。",
			type      = "boolean",
			getValue  = function() return (Ent and Ent.CompanionEnabled == true) end,
			setValue  = function(val)
				if Ent then
					local b = (val == true)
					Ent.PetTalkEnabled = b
					if Ent.SetCompanionEnabled then
						Ent.SetCompanionEnabled(b)
					else
						Ent.CompanionEnabled = b
						if Ent.UpdateCompanionVisibility then Ent.UpdateCompanionVisibility() end
						Ent.SaveSettings()
						Ent.RefreshHubUI()
					end
				end
			end,
		})
		return list
	end

	if catId == "ActionGate" then
		local S  = Artemis.Settings
		local Ag = Artemis.Agents
		table.insert(list, {
			key          = "OpenAgentHub",
			label        = "① エージェント統合管理画面を開く",
			shortDesc    = "①整理・回収 / ②補充 / ③自動売買 / ④装備着脱 / ⑤地面回収 を一括管理",
			desc         = "整理・回収（Organizer）、ワンクリック補充（Restock）、NPC自動購入・売却（Buy/Sell）、全身装備セット着脱（Dress/Undress）、地面自動回収（Scavenger）を一元管理する『エージェント統合管理画面』を開きます。",
			type         = "action",
			actionText   = "管理画面を開く",
			onAction     = function()
				local ag = Artemis and Artemis.Agents
				if ag and ag.OpenTab then
					ag.OpenTab(ag.ActiveTab or "organizer")
				elseif ag and ag.ToggleWindow then
					ag.ToggleWindow()
				end
			end,
		})
		table.insert(list, {
			key            = "MoveIntervalMs",
			label          = "② ActionGate アイテム移動間隔",
			shortDesc      = "サーバー制限に抵触しない安全な間隔（標準 0.60秒）",
			desc           = "整理・回収・補充・着せ替え・地面回収を連続実行する際の送信間隔を設定します。『動作が完了するまでお待ちください』やアイテム掴みっぱなし事故を防ぐため、通常は 0.60秒（標準）がおすすめです。",
			type           = "number",
			choices        = { 500, 600, 700, 850 },
			choiceBtnWidth = 78,
			choiceBtnGap   = 4,
			getValue       = function()
				return (S and S.Get and tonumber(S.Get("ActionGate", "MoveIntervalMs"))) or 600
			end,
			setValue       = function(val)
				if S and S.Set then
					S.Set("ActionGate", "MoveIntervalMs", tonumber(val) or 600)
				end
			end,
			formatChoice   = function(c)
				local v = tonumber(c) or 600
				if v <= 520 then return "0.50s(速)" end
				if v <= 620 then return "0.60s(標準)" end
				if v <= 720 then return "0.70s(安定)" end
				return "0.85s(低速)"
			end,
		})
		table.insert(list, {
			key       = "PauseOnTargetCursor",
			label     = "③ ターゲットカーソル出現中は移動を一時待機",
			shortDesc = "回復・攻撃呪文のターゲット指定を邪魔しない安全保護（推奨: ON）",
			desc      = "呪文やスキル・包帯などのターゲットカーソルが出ている最中は ActionGate のアイテム移動を自動的に一時待機し、ターゲット完了後に自動で再開します。",
			type      = "boolean",
			getValue  = function()
				if S and S.Get then return S.Get("ActionGate", "PauseOnTargetCursor") ~= false end
				return true
			end,
			setValue  = function(val)
				if S and S.Set then S.Set("ActionGate", "PauseOnTargetCursor", val == true) end
			end,
		})
		table.insert(list, {
			key       = "PauseInWarMode",
			label     = "④ 戦闘モード (WarMode) 中は自動整理・地面回収を一時停止",
			shortDesc = "交戦中の操作競合・行動ディレイ競合を防止",
			desc      = "ON にすると、自キャラが戦闘態勢（WarMode）に入っている間は自動整理や地面自動回収を一時待機します（装備セット着脱などの手動実行は優先動作します）。",
			type      = "boolean",
			getValue  = function()
				return (S and S.Get and S.Get("ActionGate", "PauseInWarMode") == true) or false
			end,
			setValue  = function(val)
				if S and S.Set then S.Set("ActionGate", "PauseInWarMode", val == true) end
			end,
		})
		table.insert(list, {
			key       = "AutoOrganizeCorpse",
			label     = "⑤ モンスターの死体を開いた時に登録戦利品を自動回収",
			shortDesc = "死体コンテナを開いた瞬間、整理プロファイルの一致品を自動で拾う",
			desc      = "ON にすると、モンスター等の死体を開いた瞬間に現在選択中の『① 整理・回収』プロファイルと照合し、ゴールド・宝石・秘薬・高鑑定マジック装備などを自動で回収します。",
			type      = "boolean",
			getValue  = function()
				return (S and S.Get and S.Get("ActionGate", "AutoOrganizeCorpse") == true) or false
			end,
			setValue  = function(val)
				if S and S.Set then S.Set("ActionGate", "AutoOrganizeCorpse", val == true) end
				if Ag and Ag.RefreshUI and DoesWindowNameExist(Ag.WindowName) and WindowGetShowing(Ag.WindowName) then
					Ag.RefreshUI()
				end
			end,
		})
		table.insert(list, {
			key       = "AutoVendorAgent",
			label     = "⑥ NPCベンダー売買画面を開いた時に自動購入・売却リストを反映",
			shortDesc = "NPCの Buy / Sell 画面を開いた瞬間に登録数量をカートへ自動セット",
			desc      = "ON にすると、NPCベンダーの購入／売却ウィンドウを開いた瞬間に『③ 自動売買』の登録リストをカート数量へ自動反映します（内容を確認して［取引確定］を押す安全設計）。",
			type      = "boolean",
			getValue  = function()
				return (S and S.Get and S.Get("ActionGate", "AutoVendorAgent") == true) or false
			end,
			setValue  = function(val)
				if S and S.Set then S.Set("ActionGate", "AutoVendorAgent", val == true) end
				if Ag and Ag.RefreshUI and DoesWindowNameExist(Ag.WindowName) and WindowGetShowing(Ag.WindowName) then
					Ag.RefreshUI()
				end
			end,
		})
		table.insert(list, {
			key       = "ScavengerEnabled",
			label     = "⑦ 地面自動回収 (Scavenger) の有効化",
			shortDesc = "足元（半径2タイル以内）の登録アイテムを自動でバックパックへ拾得",
			desc      = "ON にすると、自キャラ足元（2タイル以内）に落ちている『⑤ 地面回収』登録アイテム（矢・ボルト・ゴールド・包帯等）を検知して安全に自動拾得します。",
			type      = "boolean",
			getValue  = function()
				return (Ag and Ag.IsScavengerEnabled and Ag.IsScavengerEnabled()) or false
			end,
			setValue  = function(val)
				if Ag and Ag.SetScavengerEnabled then
					Ag.SetScavengerEnabled(val == true)
				elseif S and S.Set then
					S.Set("ActionGate", "ScavengerEnabled", val == true)
				end
			end,
		})
		return list
	elseif catId == "PartySync" then
		local PW  = Artemis.PartyWindow
		local PS  = Artemis.PartySync
		local TFH = Artemis.TacticalFocusHUD
		local cfg = (PS and PS.Config) or {}
		local subTab = (SM.ActiveSubTabs and SM.ActiveSubTabs.PartySync) or "dock"

		local function saveAndRefreshParty()
			if PW and PW.SaveSettings then PW.SaveSettings() end
			if PW and PW.ApplyDockVisualState then PW.ApplyDockVisualState() end
			if PW and PW.ReflowDock then PW.ReflowDock() end
			if TFH and TFH.Refresh then TFH.Refresh() end
			if PS and PS.UpdateFieldArrows then PS.UpdateFieldArrows() end
		end

		if subTab == "dock" then
			table.insert(list, {
				key       = "PartyDockVisible",
				label     = "① パーティ専用ドックを表示",
				shortDesc = "2階建てカプセルバー（HP/MP/SP＋固定高ターゲット帯）を整理収納",
				desc      = "パーティメンバーのバーを自動整列する専用ドックを表示します。各バーはドラッグまたは右上ジェムでいつでも独立フローティング引き抜き＆1クリック回収が可能です。",
				type      = "boolean",
				getValue  = function() return cfg.DockVisible ~= false end,
				setValue  = function(val) cfg.DockVisible = (val == true); saveAndRefreshParty() end,
			})
			table.insert(list, {
				key       = "PartyShowSoloDock",
				label     = "② ソロ時もパーティドックのヘッダーを表示",
				shortDesc = "OFFにするとパーティ編成中のみドックが自動出現",
				desc      = "ONにするとソロ時もコンパクトなヘッダー（[＋]招待・受付設定切替）を表示します。OFFにするとパーティ参加時のみ自動表示されます。",
				type      = "boolean",
				getValue  = function() return cfg.ShowSoloDock ~= false end,
				setValue  = function(val) cfg.ShowSoloDock = (val == true); saveAndRefreshParty() end,
			})
			table.insert(list, {
				key            = "PartyDockColumns",
				label          = "③ ドック内の並びレイアウト",
				shortDesc      = "1列縦並び / 2列折り返し（最大5人×2列）を切替",
				desc           = "フルパーティ（最大10人）でも画面縦幅を圧迫しないよう、1列縦並びと2列折り返し（5人×2列）を即座に切り替えられます。",
				type           = "number",
				choices        = { 1, 2 },
				choiceBtnWidth = 96,
				choiceBtnGap   = 6,
				getValue       = function() return (tonumber(cfg.DockColumns) == 2) and 2 or 1 end,
				setValue       = function(val) cfg.DockColumns = (tonumber(val) == 2) and 2 or 1; saveAndRefreshParty() end,
				formatChoice   = function(c) return (tonumber(c) == 2) and "2列 (5×2)" or "1列縦並び" end,
			})
			table.insert(list, {
				key            = "PartyLowerStripMode",
				label          = "④ 2階建て下段『敵ターゲット帯』の表示範囲",
				shortDesc      = "敵ターゲット未保持時も高さ不変（クリック座標ズレゼロ）",
				desc           = "【全員常時表示】全メンバーのバーを62pxの2階建てで統一表示します（未保持時は『— (ターゲットなし)』となり高さは一切変動しません）。\n【注視＆引き抜きのみ】注視リーダー・PTリーダー・引き抜きバーのみ2階建てにし、他メンバーを42pxに圧縮します。",
				type           = "number",
				choices        = { 0, 1 },
				choiceBtnWidth = 112,
				choiceBtnGap   = 6,
				getValue       = function() return tonumber(cfg.LowerStripMode) or 0 end,
				setValue       = function(val) cfg.LowerStripMode = tonumber(val) or 0; saveAndRefreshParty() end,
				formatChoice   = function(c) return (tonumber(c) == 1) and "注視＆引抜のみ" or "全員常時表示" end,
			})
			table.insert(list, {
				key            = "PartyDockScale",
				label          = "⑤ パーティドック＆収納バーの拡大率",
				shortDesc      = "65% 〜 150%（右下グリップやホイールでも調整可）",
				desc           = "ドック本体とドック内に収納されているパーティバーのサイズを一括調整します（引き抜いたバーは個別にホイール拡大縮小可能）。",
				type           = "number",
				choices        = { 65, 80, 100, 115, 130, 150 },
				choiceBtnWidth = 44,
				choiceBtnGap   = 4,
				getValue       = function() return math.floor(((tonumber(cfg.DockScale) or 1.0) * 100) + 0.5) end,
				setValue       = function(val) cfg.DockScale = (tonumber(val) or 100) / 100.0; saveAndRefreshParty() end,
				formatChoice   = function(c) return string.format("%d%%", tonumber(c) or 100) end,
			})
			table.insert(list, {
				key            = "PartyInviteMode",
				label          = "⑥ パーティ招待受付・迷惑勧誘ブロックモード",
				shortDesc      = "小型トースト受付 / 戦闘中自動拒否 / 完全0msブロック",
				desc           = "【通常】キー入力を奪わない小型トーストで [参加][拒否][今後ブロック] を表示。\n【戦闘中拒否】Warモード・交戦中は自動で0ms拒否。\n【完全拒否】すべてのPT招待を画面に一切出さず0msで自動拒否し、スパム勧誘を完封します。",
				type           = "number",
				choices        = { 1, 2, 3 },
				choiceBtnWidth = 84,
				choiceBtnGap   = 5,
				getValue       = function() return tonumber(cfg.InviteMode) or 1 end,
				setValue       = function(val) cfg.InviteMode = tonumber(val) or 1; saveAndRefreshParty() end,
				formatChoice   = function(c)
					local v = tonumber(c) or 1
					if v == 3 then return "完全拒否" end
					if v == 2 then return "戦闘中拒否" end
					return "通常トースト"
				end,
			})
			table.insert(list, {
				key       = "PartyBlockIgnoredChat",
				label     = "⑦ チャットIgnoreリスト＆個別ブロック対象からの招待を自動破棄",
				shortDesc = "不快な相手からのPT招待を通常モード中でも0ms無表示で自動拒否",
				desc      = "ON（推奨）にすると、UO本体のチャットIgnoreリスト登録者および招待トーストの『今後ブロック』で登録したプレイヤーからの招待を一切表示せず即時拒否します。",
				type      = "boolean",
				getValue  = function() return cfg.BlockIgnoredChat ~= false end,
				setValue  = function(val) cfg.BlockIgnoredChat = (val == true); saveAndRefreshParty() end,
			})
			local blockedCount = 0
			if type(cfg.InviteBlockList) == "table" then
				for _ in pairs(cfg.InviteBlockList) do blockedCount = blockedCount + 1 end
			end
			table.insert(list, {
				key         = "PartyResetDetachedAndBlocks",
				label       = string.format("⑧ 引き抜きバーの一括回収 ／ 個別招待ブロック解除（現在 %d名）", blockedCount),
				shortDesc   = "散らばった引き抜きPTバーをすべてドックへ戻します",
				desc        = "画面上に引き抜いているパーティメンバーバーをすべて専用ドック内に整列回収します。",
				type        = "action",
				actionText  = "ドックへ一括回収",
				actionStyle = "primary",
				onAction    = function()
					if PW and PW.ReturnAllMembersToDock then PW.ReturnAllMembersToDock() end
				end,
			})
			if blockedCount > 0 then
				table.insert(list, {
					key         = "PartyClearInviteBlocks",
					label       = "⑨ 個別招待ブロックリストをクリア",
					shortDesc   = string.format("『今後ブロック』で登録した %d名の招待拒否リストを初期化", blockedCount),
					desc        = "招待トーストの『今後ブロック』ボタンで追加した個別ブロックリストをすべて解除します。",
					type        = "action",
					actionText  = "ブロック全解除",
					actionStyle = "warning",
					onAction    = function()
						cfg.InviteBlockList = {}
						saveAndRefreshParty()
					end,
				})
			end
		elseif subTab == "sync" then
			table.insert(list, {
				key       = "PartyShowFocusHUD",
				label     = "① 戦術フォーカスHUD (Focus HUD) を表示",
				shortDesc = "[自分 Focus（固定ピン対応）] と [PT共有目標（SYNC判定）] の2段HUD",
				desc      = "自分の交戦ターゲット（ピン留め固定可）とパーティ共有目標を並べて表示し、ワンクリックでコール送信やアシスト同期ができる戦術HUDを表示します。",
				type      = "boolean",
				getValue  = function() return cfg.ShowFocusHUD ~= false end,
				setValue  = function(val) cfg.ShowFocusHUD = (val == true); saveAndRefreshParty() end,
			})
			table.insert(list, {
				key            = "PartySyncPeerMode",
				label          = "② Artemis サイレント同期モード（他UIメンバー保護）",
				shortDesc      = "応答確認済みのArtemis同士にのみ個別 /t 同期パケットを送信",
				desc           = "【自動検出】PT参加時に1回だけ確認し、UO_Artemis導入者同士のみ裏でターゲット同期します（Default UI / Cepa / Onion 等の他UIメンバーに暗号文字列を送り続けることはありません）。\n【指定のみ】右クリックメニューで指定した相手にのみ送信します。",
				type           = "number",
				choices        = { 1, 2, 0 },
				choiceBtnWidth = 82,
				choiceBtnGap   = 5,
				getValue       = function() return tonumber(cfg.SyncPeerMode) or 1 end,
				setValue       = function(val) cfg.SyncPeerMode = tonumber(val) or 0; saveAndRefreshParty() end,
				formatChoice   = function(c)
					local v = tonumber(c) or 0
					if v == 1 then return "自動検出" end
					if v == 2 then return "指定のみ" end
					return "送信OFF"
				end,
			})
			table.insert(list, {
				key       = "PartyPublicCall",
				label     = "③ コール時に通常のパーティチャット (/p) へも敵名を通知",
				shortDesc = "他UIのPTメンバーにも見える『[Target] 敵名 (HP%)』を同時発言",
				desc      = "ONにすると、手動コールや特定攻撃トリガー発動時に通常のパーティチャット（/p）へも読みやすいターゲット通知を出力します（野良PTではOFF推奨）。",
				type      = "boolean",
				getValue  = function() return cfg.PublicPartyCall == true end,
				setValue  = function(val) cfg.PublicPartyCall = (val == true); saveAndRefreshParty() end,
			})
			table.insert(list, {
				key       = "PartyTrigHonor",
				label     = "④ 特定攻撃トリガー：『名誉の徳 (Honor)』発動で自動コール",
				shortDesc = "敵に名誉の徳を入れた瞬間にPT共有目標として自動コール送信",
				desc      = "戦士の開幕ルーチンである『名誉の徳（Honor）』を敵モンスターに入れた瞬間、ボタン操作なしでパーティ共有目標として自動コールします。",
				type      = "boolean",
				getValue  = function() return cfg.TrigHonor ~= false end,
				setValue  = function(val) cfg.TrigHonor = (val == true); saveAndRefreshParty() end,
			})
			table.insert(list, {
				key       = "PartyTrigDiscordance",
				label     = "⑤ 特定攻撃トリガー：『不調和 (Discordance)』使用で自動コール",
				shortDesc = "バードが不調和を入れた敵をPT共有目標として自動コール送信",
				desc      = "不調和スキルを敵ターゲットに使用した際、自動的にパーティ共有目標としてコール送信します。",
				type      = "boolean",
				getValue  = function() return cfg.TrigDiscordance ~= false end,
				setValue  = function(val) cfg.TrigDiscordance = (val == true); saveAndRefreshParty() end,
			})
			table.insert(list, {
				key       = "PartyTrigSpecialMove",
				label     = "⑥ 特定攻撃トリガー：『武器スペシャルムーブ (SPM)』命中時に自動コール",
				shortDesc = "SPM点灯状態で敵にダメージを与えた瞬間に自動コール送信",
				desc      = "プライマリ／セカンダリSPMを構えて敵に命中させた際、その敵をパーティ共有目標として自動コールします。",
				type      = "boolean",
				getValue  = function() return cfg.TrigSpecialMove ~= false end,
				setValue  = function(val) cfg.TrigSpecialMove = (val == true); saveAndRefreshParty() end,
			})
			table.insert(list, {
				key            = "PartyTrigSpellMode",
				label          = "⑦ 特定攻撃トリガー：指定デバフ・攻撃呪文詠唱時の自動コール",
				shortDesc      = "Corpse Skin / Curse / Evil Omen 等の詠唱対象を自動コール",
				desc           = "メイジ・ネクロマンサーが敵にデバフ呪文（または主要攻撃呪文を含む）を詠唱した際、その対象を共有目標として自動コールします。",
				type           = "number",
				choices        = { 0, 1, 2 },
				choiceBtnWidth = 84,
				choiceBtnGap   = 5,
				getValue       = function()
					if not cfg.TrigDebuffSpell then return 0 end
					return (tonumber(cfg.SpellTriggerScope) == 2) and 2 or 1
				end,
				setValue       = function(val)
					local v = tonumber(val) or 0
					cfg.TrigDebuffSpell = (v > 0)
					if v > 0 then cfg.SpellTriggerScope = v end
					saveAndRefreshParty()
				end,
				formatChoice   = function(c)
					local v = tonumber(c) or 0
					if v == 2 then return "デバフ+攻撃" end
					if v == 1 then return "デバフのみ" end
					return "OFF"
				end,
			})
			table.insert(list, {
				key            = "PartyAutoAssistMode",
				label          = "⑧ オートアシスト自動追従（ヒールカーソル誤爆防止ガード搭載）",
				shortDesc      = "注視マーク指定者やリーダーの標的に自ターゲットを自動追従",
				desc           = "味方への回復呪文・包帯などのターゲットカーソル出現中は自動切替を保留キューに入れ、カーソル解消後に安全に適用するためヒール誤爆が起きません。",
				type           = "number",
				choices        = { 0, 1, 2, 3 },
				choiceBtnWidth = 66,
				choiceBtnGap   = 4,
				getValue       = function() return tonumber(cfg.AutoAssistMode) or 0 end,
				setValue       = function(val) cfg.AutoAssistMode = tonumber(val) or 0; saveAndRefreshParty() end,
				formatChoice   = function(c)
					local v = tonumber(c) or 0
					if v == 1 then return "注視者" end
					if v == 2 then return "リーダー" end
					if v == 3 then return "全員" end
					return "OFF"
				end,
			})
			table.insert(list, {
				key       = "PartyAutoAssistCallOnly",
				label     = "⑨ オートアシストは『コール発動時のみ』追従する",
				shortDesc = "ON: 明示コール・特定攻撃時のみ追従 / OFF: 通常の標的変更にも追従",
				desc      = "ONにすると、注視リーダーが手動コールまたは特定攻撃トリガーを発動した時のみターゲットを自動追従します。",
				type      = "boolean",
				getValue  = function() return cfg.AutoAssistOnCallOnly == true end,
				setValue  = function(val) cfg.AutoAssistOnCallOnly = (val == true); saveAndRefreshParty() end,
			})
		else
			table.insert(list, {
				key       = "PartyFieldArrowEnabled",
				label     = "① フィールド画面ターゲット矢印オーバーレイを有効化",
				shortDesc = "共有目標（赤金／SYNC時ゴールド）＆自Focus（シアン）をフィールド表示",
				desc      = "フィールド画面上にターゲット位置を示す立体矢印を表示します。自分のターゲットがPT共有目標と一致するとゴールドの『★ SYNC!』へ変化します。",
				type      = "boolean",
				getValue  = function() return cfg.FieldArrowEnabled ~= false end,
				setValue  = function(val) cfg.FieldArrowEnabled = (val == true); saveAndRefreshParty() end,
			})
			table.insert(list, {
				key       = "PartyOverheadArrowOn",
				label     = "② レイヤー1：画面内の敵キャラクター頭上ロックオン矢印",
				shortDesc = "C++エンジン直結追従でフレーム遅延ゼロの頭上ロックオンマーカー",
				desc      = "視界内にいる共有目標・Focus対象の頭上に下向きロックオン矢印（AttachWindowToWorldObject）を表示します。",
				type      = "boolean",
				getValue  = function() return cfg.OverheadArrowOn ~= false end,
				setValue  = function(val) cfg.OverheadArrowOn = (val == true); saveAndRefreshParty() end,
			})
			table.insert(list, {
				key       = "PartyRingArrowOn",
				label     = "③ レイヤー2：自キャラ周囲360度リング方向矢印＋距離(m)",
				shortDesc = "乱戦中でも自キャラ足元周囲から標的の方角とタイル距離が即座に判明",
				desc      = "画面中央（自キャラ周囲）の指定半径リング上に、標的の方向を指す回転矢印と現在距離（m）を表示します。",
				type      = "boolean",
				getValue  = function() return cfg.RingArrowOn ~= false end,
				setValue  = function(val) cfg.RingArrowOn = (val == true); saveAndRefreshParty() end,
			})
			table.insert(list, {
				key       = "PartyOffscreenArrowOn",
				label     = "④ レイヤー3：画面外・長距離ターゲット追跡ポインター",
				shortDesc = "視界外の先行リーダー／共有目標の方角と距離を示し、視界内で頭上へ自動遷移",
				desc      = "共有目標がまだ画面外にいる場合、コール発信者の現在座標（Waypoint連動）へ向かう追跡矢印を表示し、敵が視界に入った瞬間にレイヤー1頭上ロックオンへシームレスに切り替わります。",
				type      = "boolean",
				getValue  = function() return cfg.OffscreenArrowOn ~= false end,
				setValue  = function(val) cfg.OffscreenArrowOn = (val == true); saveAndRefreshParty() end,
			})
			table.insert(list, {
				key       = "PartyShowSelfFocusArrow",
				label     = "⑤ 自分のFocusターゲットにもシアン色の識別矢印を表示",
				shortDesc = "PT共有目標とは別個体を狙っている際、自分の標的をシアン矢印で区別",
				desc      = "ONにすると、PT共有目標と別の敵を自分が狙っている（またはピン留め固定している）際にシアン色の矢印も同時表示します。",
				type      = "boolean",
				getValue  = function() return cfg.ShowSelfFocusArrow ~= false end,
				setValue  = function(val) cfg.ShowSelfFocusArrow = (val == true); saveAndRefreshParty() end,
			})
			table.insert(list, {
				key            = "PartyArrowScale",
				label          = "⑥ フィールド矢印の表示サイズ倍率",
				shortDesc      = "65% 〜 150% で視認性を調整",
				desc           = "頭上ロックオン矢印・足元リング矢印・画面外追跡矢印全体のサイズ倍率を設定します。",
				type           = "number",
				choices        = { 70, 85, 100, 115, 130, 150 },
				choiceBtnWidth = 44,
				choiceBtnGap   = 4,
				getValue       = function() return math.floor(((tonumber(cfg.ArrowScale) or 1.0) * 100) + 0.5) end,
				setValue       = function(val) cfg.ArrowScale = (tonumber(val) or 100) / 100.0; saveAndRefreshParty() end,
				formatChoice   = function(c) return string.format("%d%%", tonumber(c) or 100) end,
			})
			table.insert(list, {
				key         = "PartyRingRadiusPx",
				label       = "⑦ 自キャラ周囲リング矢印の半径 (px)",
				shortDesc   = "65px（足元寄り）〜 130px（外側リング）で調整",
				desc        = "レイヤー2（360度方向リング矢印）が自キャラ中心からどのくらいの半径を回るかをスライダーで調整します。",
				type        = "slider",
				min         = 65,
				max         = 130,
				step        = 5,
				defaultVal  = 88,
				minHint     = "◀ 内側",
				maxHint     = "外側 ▶",
				resetText   = "標準",
				getValue    = function() return tonumber(cfg.RingRadiusPx) or 88 end,
				setValue    = function(val) cfg.RingRadiusPx = math.floor((tonumber(val) or 88) + 0.5); saveAndRefreshParty() end,
				formatValue = function(c) return string.format("%dpx", math.floor((tonumber(c) or 88) + 0.5)) end,
			})
		end
		return list
	elseif catId == "PetLore" then
		local AL = Artemis.AnimalLore
		local pinnedName = (AL and AL.PinnedLore and AL.PinnedLore.name and AL.PinnedLore.name ~= "") and AL.PinnedLore.name or nil

		table.insert(list, {
			key            = "LoreDisplayMode",
			label          = "① 動物学（アニマルロア）の表示方式",
			shortDesc      = "1画面ロア厳選ダッシュボードと標準ガンプを即時切替",
			desc           = "【Artemis 新規 (推奨)】全5ページの情報をページ送り不要の1画面に集約し、3Dポートレート・色番号(Hue)/RGBカラーチップ・5属性抵抗合計(/365)・ピン留め差分比較を表示します（画面上のボタンからいつでも0msで標準ガンプへ切替可能）。\n【オリジナル】UO標準のページ送り式動物学ガンプ（Gump 475）をそのまま表示します。",
			type           = "choice",
			choices        = { "artemis", "standard" },
			choiceBtnWidth = 108,
			choiceBtnGap   = 6,
			getValue       = function()
				return (AL and AL.GetLoreDisplayMode and AL.GetLoreDisplayMode()) or "artemis"
			end,
			setValue       = function(val)
				if AL and AL.SetLoreDisplayMode then
					AL.SetLoreDisplayMode(val)
				end
			end,
			formatChoice   = function(c)
				return (c == "standard") and "オリジナル" or "Artemis 新規"
			end,
		})

		table.insert(list, {
			key            = "TrainingDisplayMode",
			label          = "② ペット強化メニューの表示方式",
			shortDesc      = "2ペイン強化プランナーと標準訓練ガンプを即時切替",
			desc           = "【Artemis 新規 (推奨)】残り訓練ポイント・スロット変化・5属性抵抗合計(/365)と自キャラの Animal Taming / Animal Lore スキル充足度安全判定を1画面で確認できる強化プランナーを表示します（最終確定時は必ずサーバー純正Yes/No確認画面を通過）。\n【オリジナル】サーバー純正の訓練オプションガンプをそのまま表示します。",
			type           = "choice",
			choices        = { "artemis", "standard" },
			choiceBtnWidth = 108,
			choiceBtnGap   = 6,
			getValue       = function()
				return (AL and AL.GetTrainingDisplayMode and AL.GetTrainingDisplayMode()) or "artemis"
			end,
			setValue       = function(val)
				if AL and AL.SetTrainingDisplayMode then
					AL.SetTrainingDisplayMode(val)
				end
			end,
			formatChoice   = function(c)
				return (c == "standard") and "オリジナル" or "Artemis 新規"
			end,
		})

		table.insert(list, {
			key       = "ShowPetBarGauge",
			label     = "③ ペットHPバーに育成ゲージを統合表示",
			shortDesc = "配下ペットHPバー下部に育成進捗・上昇演出・上限警告を一体表示",
			desc      = "ON（推奨）にすると、訓練データがある配下ペットのHPバー下部に育成進捗（XX.X%）・経験値獲得ランク（▲〜▲▲▲）・同種モンス上限警告（アンバー色）・100%完了ハイライトを一体統合し、独立進捗小窓の画面散乱を防ぎます。",
			type      = "boolean",
			getValue  = function()
				return not (AL and AL.GetShowPetBarGauge and AL.GetShowPetBarGauge() == false)
			end,
			setValue  = function(val)
				if AL and AL.SetShowPetBarGauge then
					AL.SetShowPetBarGauge(val == true)
				end
			end,
		})

		table.insert(list, {
			key       = "ShowCAHData",
			label     = "④ UO-CAH 参考データをロア画面に併記（出典・取得時点）",
			shortDesc = "※非公式ファンサイト UO-CAH (uo-cah.com) 出典データに基づく\n2026年11月 (Publish 118.1) 時点のレア色・個体値強度を同時表示",
			desc      = "※非公式ファンサイト UO-CAH (uo-cah.com) の 2026年11月（Publish 118.1）時点取得データに基づくレア色・個体値強度を同時表示します。\nON（推奨）にすると、ロア画面に模様/体型解説・カラー通称・出現レア度・野生スポーン最小〜最大バー・CAH Intensity(%)を出典バッジ [参照: UO-CAH 2026-11時点] 付きで同時表示します（外部通信は一切行わず、クライアント内静的辞書から O(1) で高速参照）。",
			descLines = 2,
			type      = "boolean",
			getValue  = function()
				return not (AL and AL.GetShowCAHData and AL.GetShowCAHData() == false)
			end,
			setValue  = function(val)
				if AL and AL.SetShowCAHData then
					AL.SetShowCAHData(val == true)
				end
			end,
		})

		table.insert(list, {
			key         = "ReopenLoreAction",
			label       = "⑤ 直近の動物学（ロア）画面を再表示",
			shortDesc   = (AL and AL.CurrentLore and AL.CurrentLore.name ~= "")
				and ("直近の調査個体: " .. tostring(AL.CurrentLore.name))
				or  "動物学スキルで調査した最新のロア画面を再度開きます",
			desc        = "右クリックや [X] で閉じた直近の動物学ダッシュボード（または標準ガンプ）を即座に再表示します。",
			type        = "action",
			actionText  = "ロア画面を開く",
			actionStyle = (AL and AL.CurrentLore) and "primary" or "default",
			onAction    = function()
				if AL and AL.ReopenLastLoreWindow then
					AL.ReopenLastLoreWindow()
				end
			end,
		})

		table.insert(list, {
			key         = "ClearLorePinAction",
			label       = "⑥ 個体厳選のピン留め比較基準をクリア",
			shortDesc   = pinnedName
				and ("比較基準個体: ★ " .. pinnedName .. " （クリックで解除）")
				or  "現在ピン留めされている比較基準個体はありません",
			desc        = "ロア画面の『◆ ピン留め』で保持している比較基準スナップショットを解除します。",
			type        = "action",
			actionText  = pinnedName and "ピン留め解除" or "未設定",
			actionStyle = pinnedName and "warning" or "default",
			onAction    = function()
				if AL and AL.ClearPinnedLore then
					AL.ClearPinnedLore()
				end
			end,
		})

		return list
	end

	return list
end

----------------------------------------------------------------
-- 2. Window Construction & Rendering
----------------------------------------------------------------
function SM.GetPageKey(cat)
	if not cat then
		return tostring(SM.ActiveCategoryId or "Theme")
	end
	local subTabs = cat.subTabs
	if type(subTabs) == "table" and #subTabs > 0 then
		local activeSub = (SM.ActiveSubTabs and SM.ActiveSubTabs[cat.id]) or subTabs[1].id
		return tostring(cat.id) .. ":" .. tostring(activeSub)
	end
	return tostring(cat.id)
end

function SM.BuildOptionPages(options, startY, maxBottomY)
	local pages = {}
	local curPageList = {}
	local curPageStartIdx = 1
	local curY = startY

	for idx, opt in ipairs(options or {}) do
		local isTwoRowChoices = (type(opt.choices) == "table" and #opt.choices > 0 and (tonumber(opt.choiceRows) or 1) >= 2)
		local descLines  = math.max(1, tonumber(opt.descLines) or 1)
		local extraDescH = (descLines > 1) and ((descLines - 1) * 26) or 0
		local cardH      = isTwoRowChoices and (104 + extraDescH) or (48 + extraDescH)
		local rowGap     = 6

		if #curPageList > 0 and (curY + cardH > maxBottomY) then
			table.insert(pages, {
				items    = curPageList,
				startIdx = curPageStartIdx,
				endIdx   = idx - 1,
			})
			curPageList = {}
			curPageStartIdx = idx
			curY = startY
		end

		table.insert(curPageList, opt)
		curY = curY + cardH + rowGap
	end

	if #curPageList > 0 or #pages == 0 then
		table.insert(pages, {
			items    = curPageList,
			startIdx = (#curPageList > 0) and curPageStartIdx or 0,
			endIdx   = (#curPageList > 0) and #(options or {}) or 0,
		})
	end

	return pages
end

function SM.SetPage(pageNum)
	local total = math.max(1, tonumber(SM._CurrentTotalPages) or 1)
	local target = math.max(1, math.min(total, math.floor(tonumber(pageNum) or 1)))
	local key = SM._CurrentPageKey or tostring(SM.ActiveCategoryId or "Theme")
	SM.ActivePages = SM.ActivePages or {}
	if SM.ActivePages[key] == target and SM._CurrentPage == target then
		return
	end
	SM.ActivePages[key] = target
	SM._CurrentPage = target
	if Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
	end
	SM.RefreshUI()
end

function SM.StepPage(delta)
	local total = tonumber(SM._CurrentTotalPages) or 1
	if total <= 1 then
		return
	end
	local cur = tonumber(SM._CurrentPage) or 1
	local step = (tonumber(delta) or 0)
	if step == 0 then
		return
	end
	SM.SetPage(cur + step)
end

function SM.OpenCategory(catId)
	SM.EnsureWindowBuilt()
	local win = SM.WindowName
	if DoesWindowNameExist(win) then
		WindowSetShowing(win, true)
	end
	SM.SelectCategory(catId)
end

function SM.SelectCategory(catId)
	for _, c in ipairs(SM.Categories) do
		if c.id == catId then
			if not c.isImplemented then
				return
			end
			if SM.ActiveCategoryId == catId then
				SM.ActivePages = SM.ActivePages or {}
				SM.ActivePages[SM.GetPageKey(c)] = 1
			else
				SM.ActiveCategoryId = catId
			end
			break
		end
	end
	if Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
	end
	SM.RefreshUI()
end

function SM.SetRowLabelWidth(rowPrefix, pixelWidth, descPixelHeight, wrapDesc)
	local titleName = rowPrefix .. "Title"
	local descName  = rowPrefix .. "Desc"
	local safeW     = math.max(120, math.floor(tonumber(pixelWidth) or 456))
	if DoesWindowNameExist(titleName) then
		WindowSetDimensions(titleName, math.floor(safeW / 0.78 + 0.5), math.floor(20 / 0.78 + 0.5))
		if LabelSetWordWrap then LabelSetWordWrap(titleName, false) end
	end
	if DoesWindowNameExist(descName) then
		local dH = tonumber(descPixelHeight) or 18
		WindowSetDimensions(descName, math.floor(safeW / 0.72 + 0.5), math.floor(dH / 0.72 + 0.5))
		if LabelSetWordWrap then LabelSetWordWrap(descName, wrapDesc == true) end
	end
end

function SM.RefreshUI()
	local win = SM.WindowName
	if not DoesWindowNameExist(win) then
		return
	end
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	-- 1. Update Sidebar Button Styles & Strikethrough
	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	if DoesWindowNameExist(win .. "BtnLang") then
		UI.SetButtonStyle(win .. "BtnLang", isEn and "warning" or "success", isEn and "Lang: EN" or "言語: JP")
		if UI.Buttons and UI.Buttons[win .. "BtnLang"] then
			UI.Buttons[win .. "BtnLang"].tooltip = isEn
				and "表示言語を日本語 (JP) に切り替えます / Switch to Japanese"
				or "表示言語を英語 (EN) に切り替えます / Switch to English"
		end
	end
	local curMenuScale = SM.GetMenuScale()
	if DoesWindowNameExist(win .. "ScaleLbl") then
		UI.SetText(win .. "ScaleLbl", "サイズ:", theme.TextSecondary)
	end
	for idx, scVal in ipairs(SM.SCALE_CHOICES) do
		local sBtn = win .. "BtnScale" .. idx
		if DoesWindowNameExist(sBtn) then
			local pct = math.floor(scVal * 100 + 0.5)
			local isSel = (math.abs(curMenuScale - scVal) < 0.01)
			UI.SetButtonStyle(sBtn, isSel and "primary" or "default", string.format("%d%%", pct))
		end
	end
	UI.SetText(win .. "Title", "ユーザー設定", theme.TextAccent)
	UI.SetText(win .. "SubTitle", "クリックで即時反映・保存（項目ホバーで詳細表示）", theme.TextSecondary)
	UI.SetText(win .. "GroupArtemisLbl", "■ Artemis UI 設定", theme.TextAccent)
	UI.SetText(win .. "GroupUOLbl", "■ UO 本体設定", theme.TextAccent)

	local activeCat = SM.Categories[1]
	for _, cat in ipairs(SM.Categories) do
		local btnName = win .. "Cat_" .. cat.id
		if DoesWindowNameExist(btnName) then
			if not cat.isImplemented then
				UI.SetButtonStyle(btnName, "default", cat.title)
				UI.SetButtonStrikethrough(btnName, true)
			else
				UI.SetButtonStrikethrough(btnName, false)
				if cat.id == SM.ActiveCategoryId then
					activeCat = cat
					UI.SetButtonStyle(btnName, "primary", cat.title)
				else
					UI.SetButtonStyle(btnName, "default", cat.title)
				end
			end
		end
	end

	-- 2. Update Right Pane Header & Optional Sub-Tab Bar
	UI.SetText(win .. "PaneHeader", (activeCat and activeCat.headerTitle) or "設定項目", theme.TextAccent)

	local startRowY = 80
	local subTabs = activeCat and activeCat.subTabs
	if type(subTabs) == "table" and #subTabs > 0 then
		local numSub    = math.min(SM.MAX_SUBTABS, #subTabs)
		local subGap    = 6
		local subBtnW   = math.floor((602 - (numSub - 1) * subGap) / numSub)
		local subBtnH   = 28
		local activeSub = (SM.ActiveSubTabs and SM.ActiveSubTabs[activeCat.id]) or subTabs[1].id

		for sIdx = 1, SM.MAX_SUBTABS do
			local sBtn = win .. "SubTab" .. sIdx
			if DoesWindowNameExist(sBtn) then
				if sIdx <= numSub then
					local stDef  = subTabs[sIdx]
					local isSel  = (stDef.id == activeSub)
					local subX   = 238 + (sIdx - 1) * (subBtnW + subGap)

					if UI.Buttons[sBtn] then
						local catIdCopy = activeCat.id
						local subIdCopy = stDef.id
						UI.Buttons[sBtn].width   = subBtnW
						UI.Buttons[sBtn].height  = subBtnH
						UI.Buttons[sBtn].tooltip = stDef.tooltip or stDef.title
						UI.Buttons[sBtn].onClick = function()
							if SM.ActiveSubTabs[catIdCopy] == subIdCopy then
								SM.ActivePages = SM.ActivePages or {}
								SM.ActivePages[tostring(catIdCopy) .. ":" .. tostring(subIdCopy)] = 1
							else
								SM.ActiveSubTabs[catIdCopy] = subIdCopy
							end
							if Tooltips and Tooltips.ClearTooltip then
								Tooltips.ClearTooltip()
							end
							SM.RefreshUI()
						end
					end
					WindowSetDimensions(sBtn, subBtnW, subBtnH)
					UI.Anchor(sBtn, "topleft", win, "topleft", subX, 80)
					WindowSetShowing(sBtn, true)
					UI.SetButtonStyle(sBtn, isSel and "primary" or "default", stDef.title)
				else
					WindowSetShowing(sBtn, false)
				end
			end
		end
		startRowY = 114
	else
		for sIdx = 1, SM.MAX_SUBTABS do
			local sBtn = win .. "SubTab" .. sIdx
			if DoesWindowNameExist(sBtn) then
				WindowSetShowing(sBtn, false)
			end
		end
	end

	-- 3. Build Height-Aware Option Pages & Slice Current Page (Zero Bottom Overflow!)
	local allOptions = SM.GetOptionsForCategory(SM.ActiveCategoryId)
	local maxBottomY = 508
	local pages      = SM.BuildOptionPages(allOptions, startRowY, maxBottomY)
	local totalPages = math.max(1, #pages)
	local pageKey    = SM.GetPageKey(activeCat)
	SM.ActivePages   = SM.ActivePages or {}
	local curPage    = math.max(1, math.min(totalPages, math.floor(tonumber(SM.ActivePages[pageKey]) or 1)))
	SM.ActivePages[pageKey] = curPage
	SM._CurrentPageKey      = pageKey
	SM._CurrentPage         = curPage
	SM._CurrentTotalPages   = totalPages

	local pageData    = pages[curPage] or { items = {}, startIdx = 0, endIdx = 0 }
	local pageOptions = pageData.items or {}
	local curRowY     = startRowY

	local function HideRowSliderWidgets(rowPrefix)
		if DoesWindowNameExist(rowPrefix .. "SliderVal") then
			WindowSetShowing(rowPrefix .. "SliderVal", false)
		end
		if DoesWindowNameExist(rowPrefix .. "Slider") then
			WindowSetShowing(rowPrefix .. "Slider", false)
		end
		if DoesWindowNameExist(rowPrefix .. "SliderMinHint") then
			WindowSetShowing(rowPrefix .. "SliderMinHint", false)
		end
		if DoesWindowNameExist(rowPrefix .. "SliderMaxHint") then
			WindowSetShowing(rowPrefix .. "SliderMaxHint", false)
		end
		if DoesWindowNameExist(rowPrefix .. "SliderResetBtn") then
			WindowSetShowing(rowPrefix .. "SliderResetBtn", false)
		end
	end

	for i = 1, SM.MAX_ROWS do
		local rowPrefix = win .. "Row" .. i
		local opt = pageOptions[i]
		if not opt then
			if UI.SetCardTooltip then
				UI.SetCardTooltip(rowPrefix .. "Card", nil)
			end
			WindowSetShowing(rowPrefix .. "Card", false)
			WindowSetShowing(rowPrefix .. "Title", false)
			WindowSetShowing(rowPrefix .. "Desc", false)
			WindowSetShowing(rowPrefix .. "ToggleBtn", false)
			HideRowSliderWidgets(rowPrefix)
			for cIdx = 1, SM.MAX_CHOICES do
				WindowSetShowing(rowPrefix .. "Choice" .. cIdx, false)
			end
		else
			local isTwoRowChoices = (type(opt.choices) == "table" and #opt.choices > 0 and (tonumber(opt.choiceRows) or 1) >= 2)
			local descLines  = math.max(1, tonumber(opt.descLines) or 1)
			local extraDescH = (descLines > 1) and ((descLines - 1) * 26) or 0
			local descPixelH = 18 + extraDescH
			local wrapDesc   = (descLines > 1)
			local cardH      = isTwoRowChoices and (104 + extraDescH) or (48 + extraDescH)
			local rowGap     = 6
			local rowY       = curRowY
			curRowY = curRowY + cardH + rowGap

			local isRowStrike = (opt.strikethrough == true)
			local fullTooltip = ""
			if opt.desc and opt.desc ~= "" then
				fullTooltip = "【" .. (opt.label or "") .. "】\n" .. opt.desc
			elseif opt.shortDesc and opt.shortDesc ~= "" then
				fullTooltip = "【" .. (opt.label or "") .. "】\n" .. opt.shortDesc
			end

			WindowSetDimensions(rowPrefix .. "Card", 602, cardH)
			UI.Anchor(rowPrefix .. "Card", "topleft", win, "topleft", 238, rowY)
			UI.Anchor(rowPrefix .. "Title", "topleft", win, "topleft", 248, rowY + 6)
			UI.Anchor(rowPrefix .. "Desc", "topleft", win, "topleft", 248, rowY + (isTwoRowChoices and 25 or 26))

			WindowSetShowing(rowPrefix .. "Card", true)
			WindowSetShowing(rowPrefix .. "Title", true)
			WindowSetShowing(rowPrefix .. "Desc", true)
			local rowBgCol  = theme.RowOddBG   or { r = 18, g = 24, b = 34 }
			local rowBdrCol = theme.CardBorder or { r = 42, g = 56, b = 78 }
			UI.ApplyStyle(rowPrefix .. "CardBG", { r = rowBgCol.r, g = rowBgCol.g, b = rowBgCol.b, a = 0.90 })
			UI.ApplyStyle(rowPrefix .. "CardBorder", { r = rowBdrCol.r, g = rowBdrCol.g, b = rowBdrCol.b, a = 0.88 })
			if UI.Cards and UI.Cards[rowPrefix .. "Card"] then
				UI.Cards[rowPrefix .. "Card"].bg     = { r = rowBgCol.r, g = rowBgCol.g, b = rowBgCol.b, a = 0.90 }
				UI.Cards[rowPrefix .. "Card"].border = { r = rowBdrCol.r, g = rowBdrCol.g, b = rowBdrCol.b, a = 0.88 }
			end
			if UI.SetCardTooltip then
				UI.SetCardTooltip(rowPrefix .. "Card", fullTooltip)
			end

			if opt.type ~= "slider" then
				HideRowSliderWidgets(rowPrefix)
			end

			local rowLabelW = 456

			if opt.type == "boolean" then
				rowLabelW = 456
				SM.SetRowLabelWidth(rowPrefix, rowLabelW, descPixelH, wrapDesc)
				for cIdx = 1, SM.MAX_CHOICES do
					WindowSetShowing(rowPrefix .. "Choice" .. cIdx, false)
				end
				local btnToggle = rowPrefix .. "ToggleBtn"
				local tBtnH     = 28
				if UI.Buttons[btnToggle] then
					UI.Buttons[btnToggle].width     = 118
					UI.Buttons[btnToggle].height    = tBtnH
					UI.Buttons[btnToggle].fontScale = UI.DEFAULT_BUTTON_SCALE or 0.85
				end
				WindowSetDimensions(btnToggle, 118, tBtnH)
				UI.Anchor(btnToggle, "topleft", win, "topleft", 714, rowY + math.floor((cardH - tBtnH) * 0.5))
				WindowSetShowing(btnToggle, true)
				local curVal = (opt.getValue and opt.getValue() == true) or false
				if curVal then
					UI.SetButtonStyle(btnToggle, "success", "ON (有効)")
				else
					UI.SetButtonStyle(btnToggle, "default", "OFF (無効)")
				end
				UI.SetButtonStrikethrough(btnToggle, isRowStrike)
				if UI.Buttons[btnToggle] then
					UI.Buttons[btnToggle].tooltip = fullTooltip
					UI.Buttons[btnToggle].onClick = function()
						if opt.setValue then
							opt.setValue(not curVal)
						end
						SM.RefreshUI()
					end
				end
			elseif opt.type == "action" then
				rowLabelW = 456
				SM.SetRowLabelWidth(rowPrefix, rowLabelW, descPixelH, wrapDesc)
				for cIdx = 1, SM.MAX_CHOICES do
					WindowSetShowing(rowPrefix .. "Choice" .. cIdx, false)
				end
				local btnToggle = rowPrefix .. "ToggleBtn"
				local tBtnH     = 28
				if UI.Buttons[btnToggle] then
					UI.Buttons[btnToggle].width     = 118
					UI.Buttons[btnToggle].height    = tBtnH
					UI.Buttons[btnToggle].fontScale = UI.DEFAULT_BUTTON_SCALE or 0.85
				end
				WindowSetDimensions(btnToggle, 118, tBtnH)
				UI.Anchor(btnToggle, "topleft", win, "topleft", 714, rowY + math.floor((cardH - tBtnH) * 0.5))
				WindowSetShowing(btnToggle, true)
				UI.SetButtonStyle(btnToggle, opt.actionStyle or "primary", opt.actionText or "開く")
				UI.SetButtonStrikethrough(btnToggle, isRowStrike)
				if UI.Buttons[btnToggle] then
					UI.Buttons[btnToggle].tooltip = fullTooltip
					UI.Buttons[btnToggle].onClick = function()
						if opt.onAction then
							opt.onAction()
						end
						SM.RefreshUI()
					end
				end
			elseif opt.type == "choice_action" then
				local btnToggle = rowPrefix .. "ToggleBtn"
				local actW      = tonumber(opt.actionBtnWidth) or 118
				local actH      = 28
				local actX      = 832 - actW
				local actY      = rowY + math.floor((cardH - actH) * 0.5)
				if UI.Buttons[btnToggle] then
					UI.Buttons[btnToggle].width     = actW
					UI.Buttons[btnToggle].height    = actH
					UI.Buttons[btnToggle].fontScale = tonumber(opt.actionFontScale) or (UI.DEFAULT_BUTTON_SCALE or 0.85)
				end
				WindowSetDimensions(btnToggle, actW, actH)
				UI.Anchor(btnToggle, "topleft", win, "topleft", actX, actY)
				WindowSetShowing(btnToggle, true)
				UI.SetButtonStyle(btnToggle, opt.actionStyle or "primary", opt.actionText or "開く")
				UI.SetButtonStrikethrough(btnToggle, isRowStrike)
				if UI.Buttons[btnToggle] then
					UI.Buttons[btnToggle].tooltip = fullTooltip
					UI.Buttons[btnToggle].onClick = function()
						if opt.onAction then
							opt.onAction()
						end
						SM.RefreshUI()
					end
				end

				local curVal = opt.getValue and opt.getValue()
				local numC   = (type(opt.choices) == "table") and math.min(SM.MAX_CHOICES, #opt.choices) or 0
				local btnW   = tonumber(opt.choiceBtnWidth) or 100
				local gap    = tonumber(opt.choiceBtnGap) or 4
				local cScale = tonumber(opt.choiceFontScale) or 0.80
				local totalW = (numC > 0) and ((numC * btnW) + ((numC - 1) * gap)) or 0
				local startX = actX - 8 - totalW
				rowLabelW = math.max(150, startX - 254)
				SM.SetRowLabelWidth(rowPrefix, rowLabelW, descPixelH, wrapDesc)

				for cIdx = 1, SM.MAX_CHOICES do
					local cBtn = rowPrefix .. "Choice" .. cIdx
					if cIdx <= numC then
						local choiceVal  = opt.choices[cIdx]
						local isSelected = false
						if type(choiceVal) == "number" and type(curVal) == "number" then
							isSelected = (math.abs(choiceVal - curVal) < 0.01)
						else
							isSelected = (choiceVal == curVal)
						end
						local cText = opt.formatChoice and opt.formatChoice(choiceVal, isSelected) or tostring(choiceVal)
						if UI.Buttons[cBtn] then
							local choiceTip = (opt.formatChoiceTooltip and opt.formatChoiceTooltip(choiceVal)) or fullTooltip
							UI.Buttons[cBtn].width     = btnW
							UI.Buttons[cBtn].height    = actH
							UI.Buttons[cBtn].fontScale = cScale
							UI.Buttons[cBtn].tooltip   = choiceTip
							UI.Buttons[cBtn].onClick   = function()
								if opt.setValue then
									opt.setValue(choiceVal)
								end
								SM.RefreshUI()
							end
						end
						WindowSetDimensions(cBtn, btnW, actH)
						UI.Anchor(cBtn, "topleft", win, "topleft", startX + (cIdx - 1) * (btnW + gap), actY)
						WindowSetShowing(cBtn, true)
						local cStyle = (opt.getChoiceStyle and opt.getChoiceStyle(choiceVal, isSelected)) or (isSelected and "primary" or "default")
						UI.SetButtonStyle(cBtn, cStyle, cText)
						UI.SetButtonStrikethrough(cBtn, isRowStrike)
					else
						WindowSetShowing(cBtn, false)
					end
				end
			elseif type(opt.choices) == "table" and #opt.choices > 0 then
				WindowSetShowing(rowPrefix .. "ToggleBtn", false)
				local curVal = opt.getValue and opt.getValue()
				local numC = math.min(SM.MAX_CHOICES, #opt.choices)
				local cScale = tonumber(opt.choiceFontScale) or (UI.DEFAULT_BUTTON_SCALE or 0.85)

				if isTwoRowChoices then
					local perRow = tonumber(opt.choicePerRow) or 4
					local btnW   = tonumber(opt.choiceBtnWidth) or 138
					local btnH   = 24
					local gapX   = tonumber(opt.choiceBtnGap) or 8
					local gapY   = 4
					local startX = 251
					rowLabelW = 580
					SM.SetRowLabelWidth(rowPrefix, rowLabelW, descPixelH, wrapDesc)

					for cIdx = 1, SM.MAX_CHOICES do
						local cBtn = rowPrefix .. "Choice" .. cIdx
						if cIdx <= numC then
							local choiceVal = opt.choices[cIdx]
							local isSelected = false
							if type(choiceVal) == "number" and type(curVal) == "number" then
								isSelected = (math.abs(choiceVal - curVal) < 0.01)
							else
								isSelected = (choiceVal == curVal)
							end
							local cText = opt.formatChoice and opt.formatChoice(choiceVal, isSelected) or tostring(choiceVal)

							local rIdx = math.floor((cIdx - 1) / perRow)
							local colIdx = (cIdx - 1) % perRow
							local bx = startX + colIdx * (btnW + gapX)
							local by = rowY + 46 + extraDescH + rIdx * (btnH + gapY)

							if UI.Buttons[cBtn] then
								local choiceTip = (opt.formatChoiceTooltip and opt.formatChoiceTooltip(choiceVal)) or fullTooltip
								UI.Buttons[cBtn].width     = btnW
								UI.Buttons[cBtn].height    = btnH
								UI.Buttons[cBtn].fontScale = cScale
								UI.Buttons[cBtn].tooltip   = choiceTip
								UI.Buttons[cBtn].onClick   = function()
									if opt.setValue then
										opt.setValue(choiceVal)
									end
									SM.RefreshUI()
								end
							end
							WindowSetDimensions(cBtn, btnW, btnH)
							UI.Anchor(cBtn, "topleft", win, "topleft", bx, by)
							WindowSetShowing(cBtn, true)
							UI.SetButtonStyle(cBtn, isSelected and "primary" or "default", cText)
							UI.SetButtonStrikethrough(cBtn, isRowStrike)
						else
							WindowSetShowing(cBtn, false)
						end
					end
				else
					local btnW = opt.choiceBtnWidth or 38
					local gap  = opt.choiceBtnGap or 4
					if not opt.choiceBtnWidth then
						if numC <= 3 then
							btnW = 58
							gap = 6
						elseif numC == 4 then
							btnW = 48
							gap = 5
						elseif numC == 5 then
							btnW = 44
							gap = 4
						elseif numC == 6 then
							btnW = 42
							gap = 4
						else
							btnW = 40
							gap = 4
						end
						-- Auto-expand button width when choice labels contain full-width Japanese / long strings
						local maxVisualW = 0
						for k = 1, numC do
							local cv = opt.choices[k]
							local ct = tostring((opt.formatChoice and opt.formatChoice(cv, false)) or cv or "")
							local vw = 0
							local pos = 1
							local slen = string.len(ct)
							while pos <= slen do
								local b = string.byte(ct, pos)
								if b < 128 then
									vw = vw + 8.5
									pos = pos + 1
								elseif b < 224 then
									vw = vw + 14.5
									pos = pos + 2
								elseif b < 240 then
									vw = vw + 14.5
									pos = pos + 3
								else
									vw = vw + 14.5
									pos = pos + 4
								end
							end
							if vw > maxVisualW then
								maxVisualW = vw
							end
						end
						local neededW = math.ceil(maxVisualW + 12)
						if neededW > btnW then
							btnW = math.min(96, neededW)
						end
					end
					local totalW = (numC * btnW) + ((numC - 1) * gap)
					local startX = 834 - totalW
					rowLabelW = math.max(150, startX - 256)
					SM.SetRowLabelWidth(rowPrefix, rowLabelW, descPixelH, wrapDesc)

					for cIdx = 1, SM.MAX_CHOICES do
						local cBtn = rowPrefix .. "Choice" .. cIdx
						if cIdx <= numC then
							local choiceVal = opt.choices[cIdx]
							local isSelected = false
							if type(choiceVal) == "number" and type(curVal) == "number" then
								isSelected = (math.abs(choiceVal - curVal) < 0.01)
							else
								isSelected = (choiceVal == curVal)
							end
							local cText = opt.formatChoice and opt.formatChoice(choiceVal, isSelected) or tostring(choiceVal)

							local cBtnH = 26
							if UI.Buttons[cBtn] then
								local choiceTip = (opt.formatChoiceTooltip and opt.formatChoiceTooltip(choiceVal)) or fullTooltip
								UI.Buttons[cBtn].width     = btnW
								UI.Buttons[cBtn].height    = cBtnH
								UI.Buttons[cBtn].fontScale = cScale
								UI.Buttons[cBtn].tooltip   = choiceTip
								UI.Buttons[cBtn].onClick   = function()
									if opt.setValue then
										opt.setValue(choiceVal)
									end
									SM.RefreshUI()
								end
							end
							WindowSetDimensions(cBtn, btnW, cBtnH)
							UI.Anchor(cBtn, "topleft", win, "topleft", startX + (cIdx - 1) * (btnW + gap), rowY + math.floor((cardH - cBtnH) * 0.5))
							WindowSetShowing(cBtn, true)
							UI.SetButtonStyle(cBtn, isSelected and "primary" or "default", cText)
							UI.SetButtonStrikethrough(cBtn, isRowStrike)
						else
							WindowSetShowing(cBtn, false)
						end
					end
				end
			elseif opt.type == "slider" then
				rowLabelW = 254
				SM.SetRowLabelWidth(rowPrefix, rowLabelW, descPixelH, wrapDesc)
				WindowSetShowing(rowPrefix .. "ToggleBtn", false)
				for cIdx = 1, SM.MAX_CHOICES do
					WindowSetShowing(rowPrefix .. "Choice" .. cIdx, false)
				end

				local lblVal     = rowPrefix .. "SliderVal"
				local sliderName = rowPrefix .. "Slider"
				local lblMin     = rowPrefix .. "SliderMinHint"
				local lblMax     = rowPrefix .. "SliderMaxHint"
				local btnReset   = rowPrefix .. "SliderResetBtn"

				local minV   = tonumber(opt.min) or 0
				local maxV   = tonumber(opt.max) or 100
				local stepV  = tonumber(opt.step) or 1
				local defV   = (opt.defaultVal ~= nil) and tonumber(opt.defaultVal) or 0
				local curVal = (opt.getValue and tonumber(opt.getValue())) or defV
				local rstTxt = opt.resetText or "標準"

				UI.Anchor(lblVal,     "topleft", win, "topleft", 508, rowY + 14)
				UI.Anchor(sliderName, "topleft", win, "topleft", 616, rowY + 9)
				UI.Anchor(lblMin,     "topleft", win, "topleft", 616, rowY + 28)
				UI.Anchor(lblMax,     "topleft", win, "topleft", 704, rowY + 28)
				UI.Anchor(btnReset,   "topleft", win, "topleft", 778, rowY + 11)

				local valText = (opt.formatValue and opt.formatValue(curVal)) or tostring(curVal)
				UI.SetText(lblVal, valText, theme.TextAccent or { r = 56, g = 189, b = 248 })
				UI.SetText(lblMin, opt.minHint or tostring(minV), theme.TextSecondary)
				UI.SetText(lblMax, opt.maxHint or tostring(maxV), theme.TextSecondary)

				if UI.Sliders and UI.Sliders[sliderName] then
					local sMeta   = UI.Sliders[sliderName]
					sMeta.min     = minV
					sMeta.max     = maxV
					sMeta.step    = stepV
					sMeta.tooltip = fullTooltip
					sMeta.onSlide = function(newVal)
						if opt.setValue then
							opt.setValue(newVal)
						end
						if type(opt.onSlideExtra) == "function" then
							opt.onSlideExtra(newVal)
						end
						local nextText = (opt.formatValue and opt.formatValue(newVal)) or tostring(newVal)
						UI.SetText(lblVal, nextText, theme.TextAccent or { r = 56, g = 189, b = 248 })
						UI.SetButtonStyle(btnReset, (math.abs(newVal - defV) < 0.01) and "primary" or "default", rstTxt)
					end
				end
				UI.SetSliderValue(sliderName, curVal)

				if UI.Buttons[btnReset] then
					UI.Buttons[btnReset].width   = 54
					UI.Buttons[btnReset].height  = 26
					UI.Buttons[btnReset].tooltip = fullTooltip
					UI.Buttons[btnReset].onClick = function()
						if opt.setValue then
							opt.setValue(defV)
						end
						UI.SetSliderValue(sliderName, defV)
						SM.RefreshUI()
					end
				end
				WindowSetDimensions(btnReset, 54, 26)
				UI.SetButtonStyle(btnReset, (math.abs(curVal - defV) < 0.01) and "primary" or "default", rstTxt)
				UI.SetButtonStrikethrough(btnReset, isRowStrike)

				WindowSetShowing(lblVal,     true)
				WindowSetShowing(sliderName, true)
				WindowSetShowing(lblMin,     true)
				WindowSetShowing(lblMax,     true)
				WindowSetShowing(btnReset,   true)
			else
				rowLabelW = 582
				SM.SetRowLabelWidth(rowPrefix, rowLabelW, descPixelH, wrapDesc)
				WindowSetShowing(rowPrefix .. "ToggleBtn", false)
				for cIdx = 1, SM.MAX_CHOICES do
					WindowSetShowing(rowPrefix .. "Choice" .. cIdx, false)
				end
			end

			-- Apply label texts AFTER SM.SetRowLabelWidth and fit single-line strings
			-- so long titles/descriptions never overlap right-hand choice buttons or sliders!
			local dispTitle = tostring(opt.label or "")
			local dispDesc  = tostring(opt.shortDesc or opt.desc or "")
			if isEn and Artemis.Locale and Artemis.Locale.Translate then
				dispTitle = Artemis.Locale.Translate(dispTitle)
				dispDesc  = Artemis.Locale.Translate(dispDesc)
			end
			if UI.FitTextToWidth then
				dispTitle = UI.FitTextToWidth(dispTitle, nil, 0.78, rowLabelW - 6, "..")
				if not wrapDesc then
					dispDesc = UI.FitTextToWidth(dispDesc, nil, 0.72, rowLabelW - 6, "..")
				end
			end
			UI.SetText(
				rowPrefix .. "Title",
				dispTitle,
				isRowStrike and { r = 120, g = 130, b = 148 } or theme.TextPrimary
			)
			UI.SetText(
				rowPrefix .. "Desc",
				dispDesc,
				isRowStrike and { r = 96, g = 106, b = 122 } or theme.TextSecondary
			)
		end
	end

	-- 4. Update Footer Pagination Bar (Prev / Page Pills / Next + Item Range Hint)
	local prevBtn  = win .. "PanePagePrevBtn"
	local nextBtn  = win .. "PanePageNextBtn"
	local infoLbl  = win .. "PaneFooterInfo"
	local numPills = math.min(SM.MAX_PAGE_PILLS, totalPages)
	local startP   = math.max(1, math.min(curPage - math.floor(numPills / 2), totalPages - numPills + 1))

	local footerY  = 520
	local navBtnW  = 66
	local navBtnH  = 25
	local pillW    = 28
	local pillGap  = 4
	local nextX    = 838 - navBtnW
	local pillsW   = (numPills * pillW) + ((numPills - 1) * pillGap)
	local pillsX   = nextX - 6 - pillsW
	local prevX    = pillsX - 6 - navBtnW

	if DoesWindowNameExist(prevBtn) then
		local canPrev = (curPage > 1)
		if UI.Buttons[prevBtn] then
			UI.Buttons[prevBtn].width   = navBtnW
			UI.Buttons[prevBtn].height  = navBtnH
			UI.Buttons[prevBtn].tooltip = canPrev
				and (isEn and "Previous page (Mouse wheel up)" or "前のページへ切り替え（マウスホイール上回転でも移動）")
				or  (isEn and "Already on the first page" or "最初のページです")
		end
		WindowSetDimensions(prevBtn, navBtnW, navBtnH)
		UI.Anchor(prevBtn, "topleft", win, "topleft", prevX, footerY)
		UI.SetButtonStyle(prevBtn, "default", isEn and "◀ Prev" or "◀ 前へ")
		if not canPrev and DoesWindowNameExist(prevBtn .. "Label") then
			LabelSetTextColor(prevBtn .. "Label", 98, 110, 128)
		end
		WindowSetShowing(prevBtn, true)
	end

	for pIdx = 1, SM.MAX_PAGE_PILLS do
		local pBtn = win .. "PanePagePill" .. pIdx
		if DoesWindowNameExist(pBtn) then
			if pIdx <= numPills then
				local pageNum = startP + pIdx - 1
				local isCur   = (pageNum == curPage)
				local px      = pillsX + (pIdx - 1) * (pillW + pillGap)
				if UI.Buttons[pBtn] then
					UI.Buttons[pBtn].width   = pillW
					UI.Buttons[pBtn].height  = navBtnH
					UI.Buttons[pBtn].tooltip = isEn
						and string.format("Switch to Page %d / %d", pageNum, totalPages)
						or  string.format("ページ %d / %d を表示", pageNum, totalPages)
					UI.Buttons[pBtn].onClick = function()
						SM.SetPage(pageNum)
					end
				end
				WindowSetDimensions(pBtn, pillW, navBtnH)
				UI.Anchor(pBtn, "topleft", win, "topleft", px, footerY)
				UI.SetButtonStyle(pBtn, isCur and "primary" or "default", tostring(pageNum))
				WindowSetShowing(pBtn, true)
			else
				WindowSetShowing(pBtn, false)
			end
		end
	end

	if DoesWindowNameExist(nextBtn) then
		local canNext = (curPage < totalPages)
		if UI.Buttons[nextBtn] then
			UI.Buttons[nextBtn].width   = navBtnW
			UI.Buttons[nextBtn].height  = navBtnH
			UI.Buttons[nextBtn].tooltip = canNext
				and (isEn and "Next page (Mouse wheel down)" or "次のページへ切り替え（マウスホイール下回転でも移動）")
				or  (isEn and "Already on the last page" or "最後のページです")
		end
		WindowSetDimensions(nextBtn, navBtnW, navBtnH)
		UI.Anchor(nextBtn, "topleft", win, "topleft", nextX, footerY)
		UI.SetButtonStyle(nextBtn, "default", isEn and "Next ▶" or "次へ ▶")
		if not canNext and DoesWindowNameExist(nextBtn .. "Label") then
			LabelSetTextColor(nextBtn .. "Label", 98, 110, 128)
		end
		WindowSetShowing(nextBtn, true)
	end

	if DoesWindowNameExist(infoLbl) then
		local totalCount = #allOptions
		local infoText
		if totalPages > 1 then
			infoText = isEn
				and string.format("Page %d / %d  (%d-%d of %d  |  Wheel to flip)", curPage, totalPages, pageData.startIdx, pageData.endIdx, totalCount)
				or  string.format("ページ %d / %d  （%d〜%d / 全%d項目・ホイール切替）", curPage, totalPages, pageData.startIdx, pageData.endIdx, totalCount)
		else
			infoText = isEn
				and string.format("Page 1 / 1  (%d items)", totalCount)
				or  string.format("ページ 1 / 1  （全%d項目）", totalCount)
		end
		local infoW = math.max(180, prevX - 248)
		WindowSetDimensions(infoLbl, math.floor(infoW / 0.74 + 0.5), math.floor(20 / 0.74 + 0.5))
		if UI.FitTextToWidth then
			infoText = UI.FitTextToWidth(infoText, nil, 0.74, infoW - 4, "..")
		end
		UI.SetText(infoLbl, infoText, (totalPages > 1) and (theme.TextAccent or { r = 56, g = 189, b = 248 }) or theme.TextSecondary)
		WindowSetShowing(infoLbl, true)
	end
end

function SM.Toggle()
	local win = SM.WindowName
	if not DoesWindowNameExist(win) then
		SM.EnsureWindowBuilt()
	end
	if not DoesWindowNameExist(win) then
		return
	end
	local nextShow = not WindowGetShowing(win)
	if nextShow then
		WindowSetShowing(win, true)
		SM.ApplyScale(true, true)
		SM.RefreshUI()
	else
		if Artemis.UI and Artemis.UI.SaveWindowPos then
			Artemis.UI.SaveWindowPos(win)
		end
		WindowSetShowing(win, false)
	end
end

function SM.Initialize()
	SM.InitSafetySettingsAndEvents()
end

function SM.EnsureWindowBuilt()
	local win = SM.WindowName
	if DoesWindowNameExist(win) then
		return true
	end
	SM.InitSafetySettingsAndEvents()

	local UI = Artemis.UI
	if not UI then return false end

	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local winW = SM.WIN_W
	local winH = SM.WIN_H

	-- Construct root window unscaled (1.0) first so all child cards, buttons, sliders, and labels
	-- are built with consistent unscaled metrics, then SM.ApplyScale(true, true) scales the entire tree!
	UI.CreateWindow({
		name         = win,
		width        = winW,
		height       = winH,
		point        = "center",
		x            = 0,
		y            = 0,
		visible      = false,
		movable      = true,
		savePos      = true,
		onShown      = function()
			SM.ApplyScale(true, true)
			SM.RefreshUI()
		end,
		onMouseWheel = function(_, _, _, delta)
			local d = tonumber(delta) or 0
			if d > 0 then
				SM.StepPage(-1)
			elseif d < 0 then
				SM.StepPage(1)
			end
		end,
		onRClick     = function()
			if UI.SaveWindowPos then
				UI.SaveWindowPos(win)
			end
			WindowSetShowing(win, false)
		end,
	})

	-- Header Title, Subtitle, Compact Scale Presets (60%..100%), Language Toggle & Close Button
	UI.CreateLabel(win, win .. "Title", {
		text      = "ユーザー設定",
		x         = 16,
		y         = 10,
		width     = 124,
		height    = 22,
		fontScale = 0.88,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	UI.CreateLabel(win, win .. "SubTitle", {
		text      = "クリックで即時反映・保存（項目ホバーで詳細表示）",
		x         = 142,
		y         = 11,
		width     = 322,
		height    = 20,
		fontScale = 0.73,
		wordWrap  = false,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})

	UI.CreateLabel(win, win .. "ScaleLbl", {
		text      = "サイズ:",
		x         = 466,
		y         = 11,
		width     = 50,
		height    = 20,
		fontScale = 0.73,
		align     = "right",
		wordWrap  = false,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})

	local curMenuScale = SM.GetMenuScale()
	local scaleBtnX = 520
	for idx, scVal in ipairs(SM.SCALE_CHOICES) do
		local pct  = math.floor(scVal * 100 + 0.5)
		local btnW = (pct >= 100) and 45 or 39
		local pw   = math.floor(winW * scVal + 0.5)
		local ph   = math.floor(winH * scVal + 0.5)
		local scCopy = scVal
		UI.CreateButton(win, win .. "BtnScale" .. idx, {
			text      = string.format("%d%%", pct),
			x         = scaleBtnX,
			y         = 7,
			width     = btnW,
			height    = 22,
			fontScale = 0.78,
			style     = (math.abs(curMenuScale - scVal) < 0.01) and "primary" or "default",
			tooltip   = string.format(
				"【設定画面サイズ: %d%% (%d×%d px)】\nユーザー設定画面全体を縮小表示します。ウィンドウ画面やフィールドが狭い環境でも周囲を確認しながら設定できます。",
				pct, pw, ph
			),
			onClick   = function()
				SM.SetMenuScale(scCopy)
			end,
		})
		scaleBtnX = scaleBtnX + btnW + 3
	end

	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	UI.CreateButton(win, win .. "BtnLang", {
		text      = isEn and "Lang: EN" or "言語: JP",
		x         = 741,
		y         = 7,
		width     = 79,
		height    = 22,
		fontScale = 0.80,
		style     = isEn and "warning" or "success",
		tooltip   = isEn and "表示言語を日本語 (JP) に切り替えます / Switch to Japanese" or "表示言語を英語 (EN) に切り替えます / Switch to English",
		onClick   = function()
			if Artemis.Locale and Artemis.Locale.Toggle then
				Artemis.Locale.Toggle()
				if Artemis.UI and Artemis.UI.OnButtonMouseOver then
					pcall(Artemis.UI.OnButtonMouseOver)
				end
			end
		end,
	})

	UI.CreateButton(win, win .. "BtnClose", {
		text    = "X",
		x       = winW - 38,
		y       = 7,
		width   = 26,
		height  = 22,
		style   = "danger",
		tooltip = "設定画面を閉じます",
		onClick = function()
			if UI.SaveWindowPos then
				UI.SaveWindowPos(win)
			end
			WindowSetShowing(win, false)
		end,
	})

	UI.CreateDivider(win, win .. "HeaderDiv", {
		x      = 14,
		y      = 35,
		width  = winW - 28,
		height = 1,
	})

	-- Left Sidebar Card
	UI.CreateCard(win, win .. "SidebarCard", {
		x      = 14,
		y      = 42,
		width  = 206,
		height = winH - 54,
	})

	UI.CreateLabel(win, win .. "GroupArtemisLbl", {
		text      = "■ Artemis UI 設定",
		x         = 24,
		y         = 48,
		width     = 186,
		height    = 20,
		fontScale = 0.78,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	local sideY = 70
	local printedUOHeader = false

	for _, cat in ipairs(SM.Categories) do
		if cat.group == "uo" and not printedUOHeader then
			printedUOHeader = true
			sideY = sideY + 6
			UI.CreateDivider(win, win .. "SidebarGroupDiv", {
				x      = 24,
				y      = sideY,
				width  = 186,
				height = 1,
			})
			sideY = sideY + 6
			UI.CreateLabel(win, win .. "GroupUOLbl", {
				text      = "■ UO 本体設定",
				x         = 24,
				y         = sideY,
				width     = 186,
				height    = 20,
				fontScale = 0.78,
				wordWrap  = false,
				color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
			})
			sideY = sideY + 22
		end

		local catId = cat.id
		UI.CreateButton(win, win .. "Cat_" .. catId, {
			text          = cat.title,
			x             = 24,
			y             = sideY,
			width         = 186,
			height        = 24,
			fontScale     = 0.78,
			style         = (catId == SM.ActiveCategoryId) and "primary" or "default",
			strikethrough = not cat.isImplemented,
			tooltip       = cat.headerTitle,
			onClick       = function()
				SM.SelectCategory(catId)
			end,
		})
		sideY = sideY + 28
	end

	-- Right Main Pane Card
	UI.CreateCard(win, win .. "MainPaneCard", {
		x      = 228,
		y      = 42,
		width  = 622,
		height = winH - 54,
	})

	UI.CreateLabel(win, win .. "PaneHeader", {
		text      = "",
		x         = 242,
		y         = 50,
		width     = 590,
		height    = 22,
		fontScale = 0.84,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	UI.CreateDivider(win, win .. "PaneHeaderDiv", {
		x      = 240,
		y      = 74,
		width  = 598,
		height = 1,
	})

	-- Pre-create Reusable Sub-Tab Buttons for Multi-Target Categories (e.g., Overhead Self / Player / NPC / Common)
	for sIdx = 1, SM.MAX_SUBTABS do
		local sBtn = win .. "SubTab" .. sIdx
		UI.CreateButton(win, sBtn, {
			text   = "Tab" .. tostring(sIdx),
			x      = 238 + (sIdx - 1) * 152,
			y      = 80,
			width  = 146,
			height = 28,
			style  = "default",
		})
		WindowSetShowing(sBtn, false)
	end

	-- Footer Pagination Bar inside Right Main Pane
	UI.CreateDivider(win, win .. "PaneFooterDiv", {
		x      = 240,
		y      = 514,
		width  = 598,
		height = 1,
	})

	UI.CreateLabel(win, win .. "PaneFooterInfo", {
		text      = "",
		x         = 242,
		y         = 523,
		width     = 340,
		height    = 20,
		fontScale = 0.74,
		wordWrap  = false,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})

	UI.CreateButton(win, win .. "PanePagePrevBtn", {
		text      = "◀ 前へ",
		x         = 650,
		y         = 520,
		width     = 66,
		height    = 25,
		fontScale = 0.80,
		style     = "default",
		tooltip   = "前のページへ切り替え（マウスホイール上回転でも移動）",
		onClick   = function()
			SM.StepPage(-1)
		end,
	})

	for pIdx = 1, SM.MAX_PAGE_PILLS do
		local pCopy = pIdx
		local pBtn  = win .. "PanePagePill" .. pIdx
		UI.CreateButton(win, pBtn, {
			text      = tostring(pIdx),
			x         = 722 + (pIdx - 1) * 32,
			y         = 520,
			width     = 28,
			height    = 25,
			fontScale = 0.82,
			style     = "default",
			onClick   = function()
				SM.SetPage(pCopy)
			end,
		})
		WindowSetShowing(pBtn, false)
	end

	UI.CreateButton(win, win .. "PanePageNextBtn", {
		text      = "次へ ▶",
		x         = 772,
		y         = 520,
		width     = 66,
		height    = 25,
		fontScale = 0.80,
		style     = "default",
		tooltip   = "次のページへ切り替え（マウスホイール下回転でも移動）",
		onClick   = function()
			SM.StepPage(1)
		end,
	})

	-- Pre-create Reusable Option Row Slots in Right Pane
	for i = 1, SM.MAX_ROWS do
		local rowPrefix = win .. "Row" .. i
		local rowY = 82 + (i - 1) * 54

		UI.CreateCard(win, rowPrefix .. "Card", {
			x      = 238,
			y      = rowY,
			width  = 602,
			height = 48,
			bg     = { r = 18, g = 24, b = 34, a = 0.90 },
			border = { r = 42, g = 56, b = 78, a = 0.85 },
		})

		UI.CreateLabel(win, rowPrefix .. "Title", {
			text      = "",
			x         = 248,
			y         = rowY + 6,
			width     = 456,
			height    = 20,
			fontScale = 0.78,
			wordWrap  = false,
			color     = theme.TextPrimary,
		})

		UI.CreateLabel(win, rowPrefix .. "Desc", {
			text      = "",
			x         = 248,
			y         = rowY + 26,
			width     = 456,
			height    = 18,
			fontScale = 0.72,
			wordWrap  = false,
			color     = theme.TextSecondary,
		})

		UI.CreateButton(win, rowPrefix .. "ToggleBtn", {
			text    = "ON",
			x       = 714,
			y       = rowY + 10,
			width   = 118,
			height  = 28,
			style   = "default",
		})

		for cIdx = 1, SM.MAX_CHOICES do
			local cBtn = rowPrefix .. "Choice" .. cIdx
			UI.CreateButton(win, cBtn, {
				text   = tostring(cIdx),
				x      = 594 + (cIdx - 1) * 40,
				y      = rowY + 11,
				width  = 36,
				height = 26,
				style  = "default",
			})
			WindowSetShowing(cBtn, false)
		end

		UI.CreateLabel(win, rowPrefix .. "SliderVal", {
			text      = "",
			x         = 508,
			y         = rowY + 14,
			width     = 102,
			height    = 20,
			fontScale = 0.76,
			align     = "right",
			wordWrap  = false,
			color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
		})
		WindowSetShowing(rowPrefix .. "SliderVal", false)

		UI.CreateSlider(win, rowPrefix .. "Slider", {
			x      = 616,
			y      = rowY + 9,
			width  = 156,
			height = 18,
			min    = -180,
			max    = 40,
			step   = 2,
			value  = 0,
		})
		WindowSetShowing(rowPrefix .. "Slider", false)

		UI.CreateLabel(win, rowPrefix .. "SliderMinHint", {
			text      = "",
			x         = 616,
			y         = rowY + 28,
			width     = 68,
			height    = 16,
			fontScale = 0.65,
			align     = "left",
			wordWrap  = false,
			color     = theme.TextSecondary,
		})
		WindowSetShowing(rowPrefix .. "SliderMinHint", false)

		UI.CreateLabel(win, rowPrefix .. "SliderMaxHint", {
			text      = "",
			x         = 704,
			y         = rowY + 28,
			width     = 68,
			height    = 16,
			fontScale = 0.65,
			align     = "right",
			wordWrap  = false,
			color     = theme.TextSecondary,
		})
		WindowSetShowing(rowPrefix .. "SliderMaxHint", false)

		UI.CreateButton(win, rowPrefix .. "SliderResetBtn", {
			text   = "標準",
			x      = 778,
			y      = rowY + 11,
			width  = 54,
			height = 26,
			style  = "default",
		})
		WindowSetShowing(rowPrefix .. "SliderResetBtn", false)
	end

	SM.ApplyScale(true, true)
	SM.RefreshUI()
end

SettingsWindow.Initialize           = SM.Initialize
SettingsWindow.ToggleSettingsWindow = SM.Toggle
