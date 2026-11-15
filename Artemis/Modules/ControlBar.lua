----------------------------------------------------------------
-- Artemis Top Control & Instant UI Hot-Swap Bar
-- File: Modules/ControlBar.lua
--
-- Built 100% in Lua via Artemis.UI (Zero XML!).
-- Provides:
-- 1. Real-time FPS / Frame-Time & WindowData Memory Health
-- 2. [🐞 Console] toggle (auto-highlights on any Lua error)
-- 3. [⚡ Reload] 1-second hot-reload button
-- 4. [🔄 Cepaへ切替] & [🔄 Onionへ切替] 1-click UI hot-swap!
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.ControlBar = Artemis.ControlBar or {}

local Bar = Artemis.ControlBar
Bar.WindowName = "ArtemisControlBar"

function Bar.Initialize()
	local UI = Artemis.UI
	local theme = Artemis.Config.Theme
	local win = Bar.WindowName

	UI.CreateWindow({
		name      = win,
		width     = 996,
		height    = 38,
		point     = "top",
		x         = 0,
		y         = 8,
		visible   = true,
		movable   = true,
		savePos   = false,
	})
	WindowSetDimensions(win, 996, 38)
	if DoesWindowNameExist(win .. "BtnAFK") then
		DestroyWindow(win .. "BtnAFK")
	end
	if DoesWindowNameExist(win .. "BtnLang") then
		DestroyWindow(win .. "BtnLang")
	end

	-- 1. Brand Badge
	UI.CreateLabel(win, win .. "Brand", {
		text  = "[ARTEMIS]",
		x     = 10,
		y     = 9,
		width = 84,
		color = theme.TextAccent,
	})

	-- 2. Live FPS & Memory Diagnostics Label + 3D Tachometer Toggle Button
	local tachoBtn = win .. "BtnTachoIcon"
	if not DoesWindowNameExist(tachoBtn) then
		CreateWindowFromTemplate(tachoBtn, "ArtemisHeaderIconButtonTemplate", win)
	end
	WindowSetDimensions(tachoBtn, 24, 24)
	WindowClearAnchors(tachoBtn)
	WindowAddAnchor(tachoBtn, "topleft", win, "topleft", 94, 7)
	if DoesWindowNameExist(tachoBtn .. "Label") then
		LabelSetText(tachoBtn .. "Label", L"")
		WindowSetShowing(tachoBtn .. "Label", false)
	end
	if DoesWindowNameExist(tachoBtn .. "Icon") then
		DynamicImageSetTexture(tachoBtn .. "Icon", "ui_icon_sysmon_tacho", 0, 0)
		DynamicImageSetTextureDimensions(tachoBtn .. "Icon", 64, 64)
		DynamicImageSetTextureScale(tachoBtn .. "Icon", 1.0)
		WindowSetDimensions(tachoBtn .. "Icon", 20, 20)
		WindowSetShowing(tachoBtn .. "Icon", true)
	end
	local tBg     = theme.BtnNormalBG      or { r = 20, g = 28, b = 40 }
	local tBdr    = theme.BtnPrimaryBorder or { r = 64, g = 155, b = 220 }
	local tHovBg  = theme.BtnHoverBG       or { r = 34, g = 52, b = 78 }
	local tHovBdr = theme.BtnHoverBorder   or { r = 100, g = 210, b = 255 }
	if DoesWindowNameExist(tachoBtn .. "BG") then
		WindowSetTintColor(tachoBtn .. "BG", tBg.r, tBg.g, tBg.b)
		WindowSetAlpha(tachoBtn .. "BG", 0.90)
	end
	if DoesWindowNameExist(tachoBtn .. "Border") then
		WindowSetTintColor(tachoBtn .. "Border", tBdr.r, tBdr.g, tBdr.b)
		WindowSetAlpha(tachoBtn .. "Border", 0.92)
	end
	if UI and UI.Buttons then
		UI.Buttons[tachoBtn] = {
			name           = tachoBtn,
			icon           = "ui_icon_sysmon_tacho",
			iconSize       = 20,
			iconSourceSize = 64,
			style          = "default",
			hasCustomBg    = true,
			bg             = { r = tBg.r, g = tBg.g, b = tBg.b, a = 0.90 },
			border         = { r = tBdr.r, g = tBdr.g, b = tBdr.b, a = 0.92 },
			hoverBg        = { r = tHovBg.r, g = tHovBg.g, b = tHovBg.b, a = 0.98 },
			hoverBorder    = { r = tHovBdr.r, g = tHovBdr.g, b = tHovBdr.b, a = 1.0 },
			onClick        = function() Artemis.ControlBar.OnTachoToggleClick() end,
			onRClick       = function() Artemis.ControlBar.OnTachoMenuClick() end,
			onHover        = function() Artemis.ControlBar.OnTachoMouseOver() end,
			onHoverEnd     = function() Artemis.ControlBar.OnTachoMouseOverEnd() end,
		}
	end

	UI.CreateLabel(win, win .. "Metrics", {
		text  = "FPS: -- | WD: --",
		x     = 122,
		y     = 9,
		width = 156,
		color = theme.TextSecondary,
	})

	-- 2b. [Bag] Main Backpack Toggle Button (Right-Click: Container & Loot Filter Settings)
	UI.CreateButton(win, win .. "BtnBag", {
		text     = "Bag",
		x        = 280,
		y        = 6,
		width    = 46,
		height   = 26,
		style    = "default",
		tooltip  = "左クリック: メインバックパック開閉 (Alt+I) | 右クリック: コンテナ・戦利品フィルター設定",
		onClick  = function()
			if Actions and Actions.ToggleInventoryWindow then
				Actions.ToggleInventoryWindow()
			end
		end,
		onRClick = function()
			if Artemis and Artemis.ContainerFilter and Artemis.ContainerFilter.ToggleWindow then
				Artemis.ContainerFilter.ToggleWindow()
			end
		end,
	})

	-- 2c. [PD] Paperdoll Toggle Button
	UI.CreateButton(win, win .. "BtnPD", {
		text    = "PD",
		x       = 330,
		y       = 6,
		width   = 44,
		height  = 26,
		style   = "default",
		tooltip = "ペーパードールを開閉します (Alt+P)",
		onClick = function()
			if Actions and Actions.TogglePaperdollWindow then
				Actions.TogglePaperdollWindow()
			end
		end,
	})

	-- 2c-2. [Map] World Map & Dual-Map Toggle Button
	UI.CreateButton(win, win .. "BtnMap", {
		text    = "Map",
		x       = 378,
		y       = 6,
		width   = 46,
		height  = 26,
		style   = "default",
		tooltip = "ワールドマップ・2窓マップ・目的地ナビを開閉します (Alt+R)",
		onClick = function()
			if Actions and Actions.ToggleMapWindow then
				Actions.ToggleMapWindow()
			end
		end,
	})

	-- 2c-3. [PT] Party Dock & Target Sharing Quick Button
	UI.CreateButton(win, win .. "BtnParty", {
		text        = "PT",
		x           = 428,
		y           = 6,
		width       = 44,
		height      = 26,
		style       = "default",
		tooltip     = "パーティドック＆ターゲット共有・勧誘フィルター\n・左クリック: パーティドックを開閉 (ソロ中も事前勧誘・設定可)\n・右クリック: パーティ・ターゲット共有・矢印設定を開く\n・ドラッグ: ホットバーへ登録",
		onMouseDown = function()
			if PartySync and PartySync.BeginDragFocusAction then
				PartySync.BeginDragFocusAction(5749)
			end
		end,
		onClick     = function()
			if Actions and Actions.TogglePartyWindow then
				Actions.TogglePartyWindow()
			elseif PartyWindow and PartyWindow.ToggleDock then
				PartyWindow.ToggleDock()
			end
		end,
		onRClick    = function()
			if Artemis.SettingsMenu and Artemis.SettingsMenu.OpenCategory then
				Artemis.SettingsMenu.OpenCategory("PartySync")
			end
		end,
	})

	-- 2d. [Hotbar/呪文] Hotbar & Spell Quick-Palette Button
	UI.CreateButton(win, win .. "BtnHotbar", {
		text    = "Bar/呪文",
		x       = 476,
		y       = 6,
		width   = 80,
		height  = 26,
		style   = "primary",
		tooltip = "ホットバー管理・呪文クイックパレット・スキル/マクロ/アクションを開閉します",
		onClick = function()
			if Artemis.HotbarManager and Artemis.HotbarManager.TogglePanel then
				Artemis.HotbarManager.TogglePanel()
			end
		end,
	})

	-- 2e. [画面/枠] Viewport & Window Frame Lock Preset Button
	UI.CreateButton(win, win .. "BtnViewport", {
		text    = "画面/枠",
		x       = 560,
		y       = 6,
		width   = 68,
		height  = 26,
		style   = "primary",
		tooltip = "ウィンドウ枠ロック＆フィールド画面サイズ（ワイド/正方形プリセット）設定を開閉します",
		onClick = function()
			Bar.ToggleViewportPanel()
		end,
	})

	-- 2f. [★ 遊] Entertainment & Adventure Hub Quick Toggle / Drag / Menu Button
	local initEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	UI.CreateButton(win, win .. "BtnFun", {
		text        = initEn and "★Fun" or "★ 遊",
		x           = 632,
		y           = 6,
		width       = 56,
		height      = 26,
		style       = "primary",
		tooltip     = "エンタメ＆冒険ハブ (リザルト・タロット・酒場ダイス・名所スタンプ・撮影)\n・左クリック: エンタメ＆冒険ハブを開閉\n・右クリック: クイック起動＆演出ON/OFFメニュー\n・ドラッグ: ホットバーへ登録",
		onMouseDown = function()
			if Artemis.Entertainment and Artemis.Entertainment.BeginDragAction then
				Artemis.Entertainment.BeginDragAction()
			end
		end,
		onClick     = function()
			if Artemis.Entertainment and Artemis.Entertainment.ToggleHub then
				Artemis.Entertainment.ToggleHub()
			end
		end,
		onRClick    = function()
			if Artemis.Entertainment and Artemis.Entertainment.OpenContextMenu then
				Artemis.Entertainment.OpenContextMenu()
			end
		end,
	})

	-- 2g. [Agent] Unified Agent Suite & ActionGate Quick Menu Button
	UI.CreateButton(win, win .. "BtnAgent", {
		text        = "Agent",
		x           = 692,
		y           = 6,
		width       = 60,
		height      = 26,
		style       = "primary",
		tooltip     = "エージェント統合管理 (整理・補充・自動売買・装備セット・地面回収)\n・左クリック: エージェント管理ウィンドウを開閉\n・右クリック: クイック実行＆プロファイル切替・緊急停止メニュー\n・ドラッグ: 現在選択中のエージェントをホットバーへ登録",
		onMouseDown = function()
			if Artemis.Agents and Artemis.Agents.BeginDragAction then
				Artemis.Agents.BeginDragAction(5706)
			end
		end,
		onClick     = function()
			if Artemis.Agents and Artemis.Agents.ToggleWindow then
				Artemis.Agents.ToggleWindow()
			end
		end,
		onRClick    = function()
			if Artemis.Agents and Artemis.Agents.OpenControlBarContextMenu then
				Artemis.Agents.OpenControlBarContextMenu()
			end
		end,
	})

	-- 3. [Console] Button
	UI.CreateButton(win, win .. "BtnConsole", {
		text    = "Console (0)",
		x       = 756,
		y       = 6,
		width   = 94,
		height  = 26,
		style   = "default",
		tooltip = "インゲーム・デバッグコンソール＆Lua実行画面を開閉します",
		onClick = function()
			if Artemis.Debug and Artemis.Debug.ToggleConsole then
				Artemis.Debug.ToggleConsole()
			end
		end,
	})

	-- 4. [Reload] Button
	UI.CreateButton(win, win .. "BtnReload", {
		text    = "Reload",
		x       = 854,
		y       = 6,
		width   = 66,
		height  = 26,
		style   = "primary",
		tooltip = "UIを即時リロードします (/reloadui)",
		onClick = function()
			Artemis.ReloadUI()
		end,
	})

	-- 5. [LogOut] Smart Logout Destination Selector Button (UI switching is unified in UOUILauncher)
	UI.CreateButton(win, win .. "BtnLogOut", {
		text     = "LogOut",
		x        = 924,
		y        = 6,
		width    = 64,
		height   = 26,
		style    = "danger",
		tooltip  = "スマートログアウト（キャラ変更 / シャード変更 / アカウント切替を選択）",
		onClick  = function()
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
		end,
		onRClick = function()
			if Artemis.SmartLogout and Artemis.SmartLogout.CancelAutoLogout then
				Artemis.SmartLogout.CancelAutoLogout()
			end
		end,
	})

	-- Initialize Viewport Panel & Restore Saved Viewport Preset
	Bar.InitViewportPanel()

	-- Register 500ms SlowTick for live FPS & Memory display
	if Artemis.Scheduler then
		Artemis.Scheduler.Register("ControlBarMetrics", "slow", Bar.UpdateMetrics)
	end

	Bar.UpdateMetrics()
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
		end
	elseif Artemis.ClampToScreen then
		Bar.ClampAllWindowsToScreen()
	end

	local fps = (Artemis.Scheduler and Artemis.Scheduler.CurrentFPS) or 60
	local diag = (Artemis.DataStore and Artemis.DataStore.GetDiagnostics()) or {}
	local cacheObj = (diag.transientObjectInfo ~= nil) and diag.transientObjectInfo or (diag.objectInfo or 0)
	local totalWD = (diag.mobileStatus or 0) + (diag.mobileNames or 0) + cacheObj

	local theme = Artemis.Config.Theme
	local col = theme.TextSecondary
	if totalWD > 125 then
		col = theme.TextWarning
	end
	Artemis.UI.SetText(
		win .. "Metrics",
		string.format("FPS:%3d | WD:%d", fps, totalWD),
		col
	)
end

function Bar.OnTachoToggleClick()
	if Artemis.SystemMonitor and Artemis.SystemMonitor.ToggleWindow then
		Artemis.SystemMonitor.ToggleWindow()
	end
end

function Bar.OnTachoMenuClick()
	if Artemis.SystemMonitor and Artemis.SystemMonitor.OpenContextMenu then
		Artemis.SystemMonitor.OpenContextMenu()
	end
end

function Bar.OnTachoMouseOver()
	local btn = Bar.WindowName .. "BtnTachoIcon"
	if DoesWindowNameExist(btn .. "Border") then
		WindowSetTintColor(btn .. "Border", 255, 255, 255)
	end
	if Tooltips and Tooltips.CreateTextOnlyTooltip then
		Tooltips.CreateTextOnlyTooltip(
			btn,
			Artemis.W("システム監視ガンプを開閉します\n・左クリック: システム監視ガンプの表示 / 非表示\n・右クリック: 監視メーターの追加・レイアウト設定メニュー")
		)
		if Tooltips.Finalize then Tooltips.Finalize() end
		if Tooltips.AnchorTooltip then Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP) end
	end
end

function Bar.OnTachoMouseOverEnd()
	local btn = Bar.WindowName .. "BtnTachoIcon"
	if DoesWindowNameExist(btn .. "Border") then
		WindowSetTintColor(btn .. "Border", 64, 155, 220)
	end
	if Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
	end
end

function Bar.OnErrorLogged(errCount)
	local win = Bar.WindowName
	if not DoesWindowNameExist(win) then
		return
	end
	if errCount and errCount > 0 then
		Artemis.UI.SetButtonStyle(win .. "BtnConsole", "danger", string.format("Err (%d)", errCount))
	else
		Artemis.UI.SetButtonStyle(win .. "BtnConsole", "default", "Console (0)")
	end
end

function Bar.RefreshLanguageUI()
	local win = Bar.WindowName
	if not DoesWindowNameExist(win) or not Artemis.UI then
		return
	end
	Artemis.UI.SetButtonStyle(win .. "BtnHotbar", "primary", "Bar/呪文")
	Artemis.UI.SetButtonStyle(win .. "BtnViewport", "primary", "画面/枠")
	if Artemis.Entertainment and Artemis.Entertainment.UpdateControlBarVisual then
		Artemis.Entertainment.UpdateControlBarVisual()
	end
	if Artemis.Agents and Artemis.Agents.UpdateControlBarVisual then
		Artemis.Agents.UpdateControlBarVisual()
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
Bar.TopBarOffsetEnabled = false
Bar.ViewportLocked = true
Bar.ShowViewportGuide = false

function Bar.GetScreenResolution()
	local sw = (SystemData and SystemData.screenResolution and SystemData.screenResolution.x) or 1920
	local sh = (SystemData and SystemData.screenResolution and SystemData.screenResolution.y) or 1080
	if sw < 300 then sw = 1920 end
	if sh < 200 then sh = 1080 end
	return sw, sh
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

function Bar.ApplyViewportPreset(presetId, anchorId, saveSettings)
	if presetId then
		Bar.CurrentPresetId = presetId
	end
	if anchorId then
		Bar.CurrentAnchorId = anchorId
	end

	local sw, sh = Bar.GetScreenResolution()
	local preset = Bar.FindPresetById(Bar.CurrentPresetId)

	local targetW = sw
	local targetH = sh
	if preset and preset.w > 0 and preset.h > 0 then
		targetW = math.min(sw, preset.w)
		targetH = math.min(sh, preset.h)
	end

	local topMargin = (Bar.TopBarOffsetEnabled and preset.id ~= "full") and 50 or 0
	if targetH > (sh - topMargin) then
		targetH = math.max(200, sh - topMargin)
	end

	local pxPixels = 0
	local pyPixels = topMargin
	local mode = Bar.CurrentAnchorId

	if preset.id == "full" then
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

	if saveSettings ~= false and Interface then
		if Interface.SaveString then
			Interface.SaveString("ArtemisViewportPresetId", tostring(Bar.CurrentPresetId))
			Interface.SaveString("ArtemisViewportAnchorId", tostring(Bar.CurrentAnchorId))
		end
		if Interface.SaveBoolean then
			Interface.SaveBoolean("ArtemisViewportTopOffset", Bar.TopBarOffsetEnabled == true)
			Interface.SaveBoolean("ArtemisViewportLocked", Bar.ViewportLocked == true)
			Interface.SaveBoolean("ArtemisViewportGuide", Bar.ShowViewportGuide == true)
		end
	end

	Bar.UpdateViewportGuide(pxPixels, pyPixels, targetW, targetH)
	Bar.RefreshViewportPanelUI()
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
		Interface.SaveBoolean("ArtemisClampToScreen", Artemis.ClampToScreen == true)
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

function Bar.ClampWindowToScreen(winName)
	if not Artemis.ClampToScreen then return end
	if not winName or not DoesWindowNameExist(winName) or not WindowGetShowing(winName) then
		return
	end
	if winName == "SnapWindow" or winName == Bar.ViewportGuideName then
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

	-- Auto-scale wide control/setting bars if the client window is narrower than their base width
	if winName == "SettingsWindow" and Artemis.SettingsMenu and Artemis.SettingsMenu.ApplyScale then
		Artemis.SettingsMenu.ApplyScale(false, false)
	elseif winName == "ArtemisAgentWindow" and Artemis.Agents and Artemis.Agents.ApplyScale then
		Artemis.Agents.ApplyScale(false, false)
	elseif winName == "ArtemisMacroWindow" and Artemis.MacroStudio and Artemis.MacroStudio.ApplyScale then
		Artemis.MacroStudio.ApplyScale(false, false)
	elseif winName == Bar.WindowName or winName == Bar.ViewportPanelName then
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
		local uiX = math.floor((clampedSX / uiScale) + 0.5)
		local uiY = math.floor((clampedSY / uiScale) + 0.5)
		WindowClearAnchors(winName)
		if string.find(winName, "^Hotbar%d+$") then
			WindowSetOffsetFromParent(winName, uiX, uiY)
			if Hotbar and Hotbar.SaveHotbarPosition and not Artemis.UILock then
				pcall(Hotbar.SaveHotbarPosition, winName, false, uiX, uiY)
			end
		else
			WindowAddAnchor(winName, "topleft", "Root", "topleft", uiX, uiY)
			if not Artemis.UILock then
				if Artemis.UI and Artemis.UI.Windows and Artemis.UI.Windows[winName] and Artemis.UI.SaveWindowPos then
					pcall(Artemis.UI.SaveWindowPos, winName)
				elseif WindowUtils and WindowUtils.openWindows and WindowUtils.openWindows[winName] and WindowUtils.SaveWindowPosition then
					pcall(WindowUtils.SaveWindowPosition, winName, false, winName)
				end
			end
		end
	end
end

function Bar.ClampAllWindowsToScreen()
	if not Artemis.ClampToScreen then return end
	Bar.SyncSnappableWindows()
	if DoesWindowNameExist(Bar.WindowName) then
		Bar.ClampWindowToScreen(Bar.WindowName)
	end
	if DoesWindowNameExist(Bar.ViewportPanelName) and WindowGetShowing(Bar.ViewportPanelName) then
		Bar.ClampWindowToScreen(Bar.ViewportPanelName)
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
			if DoesWindowNameExist(wName) and wName ~= "ArtemisConsoleWindow" and wName ~= "SnapWindow" then
				SnapUtils.SnappableWindows[wName] = true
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
						or winName == "ArtemisConsoleWindow"
						or winName == "MainMenuWindow"
						or winName == "SettingsWindow"
					if not allowWhenLocked then
						return
					end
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
				local res = Artemis._RawWindowSetMoving(winName, false)
				if SnapUtils and SnapUtils.CurWindow == winName then
					SnapUtils.EndWindowSnap(winName)
					SnapUtils.CurWindow = nil
				elseif Artemis and Artemis.ClampToScreen and winName then
					Bar.ClampWindowToScreen(winName)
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
	if MobilesOnScreen and MobilesOnScreen.SaveDocksConfig then
		pcall(MobilesOnScreen.SaveDocksConfig)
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
			if meta and meta.savePos and DoesWindowNameExist(wName) and wName ~= Bar.ViewportPanelName then
				local sx = Interface.LoadNumber("ArtemisPosV3_" .. wName .. "_X", nil)
				local sy = Interface.LoadNumber("ArtemisPosV3_" .. wName .. "_Y", nil)
				if sx ~= nil and sy ~= nil and sx >= 0 and sy >= 0 then
					Artemis.UI.Anchor(wName, "topleft", "Root", "topleft", sx, sy)
				end
			end
		end
	end
end

function Bar.InitViewportPanel()
	Bar.InstallGlobalUILockHook()

	-- Ensure top OS window frame (header bar) is always visible so the client window can be moved anytime
	if SystemData and SystemData.Settings and SystemData.Settings.Resolution then
		if SystemData.Settings.Resolution.showWindowFrame == false then
			SystemData.Settings.Resolution.showWindowFrame = true
			if UserSettingsChanged then
				pcall(UserSettingsChanged)
			end
		end
	end

	if Interface then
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
		if Interface.LoadBoolean then
			Bar.TopBarOffsetEnabled  = Interface.LoadBoolean("ArtemisViewportTopOffset", false)
			Bar.ViewportLocked       = Interface.LoadBoolean("ArtemisViewportLocked", false)
			Bar.ShowViewportGuide    = Interface.LoadBoolean("ArtemisViewportGuide", false)
			Interface.EnableSnapping = Interface.LoadBoolean("ArtemisSnapEnabled", true)
			Artemis.ClampToScreen    = Interface.LoadBoolean("ArtemisClampToScreen", true)
		end
	end
	if Interface and Interface.EnableSnapping == nil then
		Interface.EnableSnapping = true
	end
	if Artemis.ClampToScreen == nil then
		Artemis.ClampToScreen = true
	end
	Artemis.UILock = (Bar.ViewportLocked == true)
	Bar.SyncSnappableWindows()

	local UI = Artemis.UI
	local theme = Artemis.Config.Theme
	local pWin = Bar.ViewportPanelName

	-- Create or resize panel to 580x490 for spacious controls, preset grids & camera zoom lock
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

	-- Header Title & Close Button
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

	-- Status Card (Single-line side-by-side labels so it never wraps)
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

	-- Row 1: Global UI/Gump Lock, Snap ON/OFF, Position Restore (3 wide buttons across 548px)
	UI.CreateButton(pWin, pWin .. "BtnFrameLock", {
		text    = "全ガンプ固定: OFF",
		x       = 16,
		y       = 74,
		width   = 186,
		height  = 28,
		style   = "default",
		tooltip = "ONにすると現在の全ガンプ（PD・バッグ・ホットバー・HUD等）の座標を記憶し、誤ドラッグ移動やウィンドウリサイズ時の位置ズレ・座標上書きを完全に防ぎます",
		onClick = function()
			Bar.ToggleWindowFrameLock()
		end,
	})

	UI.CreateButton(pWin, pWin .. "BtnSnap", {
		text    = "スナップ吸着: ON",
		x       = 210,
		y       = 74,
		width   = 186,
		height  = 28,
		style   = "primary",
		tooltip = "ONにするとPD・バックパック・コンテナ・HUD・ホットバー等をドラッグ移動した際、近くのウィンドウ端へピタッと吸着（スナップ）します",
		onClick = function()
			Bar.ToggleSnapEnabled()
		end,
	})

	UI.CreateButton(pWin, pWin .. "BtnRestorePos", {
		text    = "ガンプ位置復元",
		x       = 404,
		y       = 74,
		width   = 160,
		height  = 28,
		style   = "primary",
		tooltip = "万が一ウィンドウリサイズ等でPDやバッグの位置がズレた場合、記憶されている元の座標へ一括で戻します",
		onClick = function()
			Bar.RestoreAllWindowPositions()
		end,
	})

	-- Row 2: Clamp To Screen (No Overflow), Top Bar Offset & Field Border Guide (3 aligned buttons across 548px)
	UI.CreateButton(pWin, pWin .. "BtnClamp", {
		text    = "はみ出し防止: ON",
		x       = 16,
		y       = 108,
		width   = 186,
		height  = 28,
		style   = "success",
		tooltip = "ONにするとPD・バックパック・ステータス・上部バー等がクライアント画面の枠外へはみ出ないよう自動で画面内に収めます",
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

	-- Section 2: Field Anchor Position (5 buttons across 548px)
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

	-- Section 3: Wide / Standard Presets (2 rows x 4 cols = 8 buttons)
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

	-- Section 4: Square Presets (2 rows x 4 cols = 8 buttons)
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

	-- Row 5: Camera Wheel Zoom Lock & Overhead Position Standard Reset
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
		text    = "頭上バー・名前を標準位置へ戻す",
		x       = 302,
		y       = 418,
		width   = 262,
		height  = 28,
		style   = "primary",
		tooltip = "自キャラ・他プレイヤーの頭上ステータスバーと全対象共通の名前の上下位置を、最大ズームアウト視点で頭上に綺麗に並ぶ標準位置（0）へ一括リセットします",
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

	-- Bottom Hint (Concise single-line)
	UI.CreateLabel(pWin, pWin .. "HintLabel", {
		text   = "※最大ズームアウトに引いてから『ホイール視点固定: ON』にすると頭上バーがズレません",
		x      = 16,
		y      = 456,
		width  = 548,
		height = 20,
		color  = theme.TextSecondary,
	})

	-- Apply saved preset on startup
	Bar.ApplyViewportPreset(Bar.CurrentPresetId, Bar.CurrentAnchorId, false)
end

function Bar.ToggleViewportPanel()
	local pWin = Bar.ViewportPanelName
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
	local pWin = Bar.ViewportPanelName
	if not DoesWindowNameExist(pWin) then
		return
	end
	local UI = Artemis.UI
	local theme = Artemis.Config.Theme
	local sw, sh = Bar.GetScreenResolution()
	local preset = Bar.FindPresetById(Bar.CurrentPresetId)
	local fw = (preset and preset.w > 0) and math.min(sw, preset.w) or sw
	local fh = (preset and preset.h > 0) and math.min(sh, preset.h) or sh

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

	-- Global UI & Gump Lock state
	if Artemis.UILock then
		UI.SetButtonStyle(pWin .. "BtnFrameLock", "success", "全ガンプ固定: ON")
	else
		UI.SetButtonStyle(pWin .. "BtnFrameLock", "default", "全ガンプ固定: OFF")
	end

	-- Snap state
	if DoesWindowNameExist(pWin .. "BtnSnap") then
		if Interface and Interface.EnableSnapping then
			UI.SetButtonStyle(pWin .. "BtnSnap", "primary", "スナップ吸着: ON")
		else
			UI.SetButtonStyle(pWin .. "BtnSnap", "default", "スナップ吸着: OFF")
		end
	end

	-- Clamp To Screen state
	if DoesWindowNameExist(pWin .. "BtnClamp") then
		if Artemis.ClampToScreen then
			UI.SetButtonStyle(pWin .. "BtnClamp", "success", "はみ出し防止: ON")
		else
			UI.SetButtonStyle(pWin .. "BtnClamp", "default", "はみ出し防止: OFF")
		end
	end

	-- Top Offset state
	if Bar.TopBarOffsetEnabled then
		UI.SetButtonStyle(pWin .. "BtnTopOffset", "success", "上バー余白: ON")
	else
		UI.SetButtonStyle(pWin .. "BtnTopOffset", "default", "上バー余白: OFF")
	end

	-- Guide state
	if Bar.ShowViewportGuide then
		UI.SetButtonStyle(pWin .. "BtnGuide", "primary", "境界枠ガイド: ON")
	else
		UI.SetButtonStyle(pWin .. "BtnGuide", "default", "境界枠ガイド: OFF")
	end

	-- Highlight active Anchor button
	for _, a in ipairs(Bar.AnchorModes) do
		local st = (a.id == Bar.CurrentAnchorId) and "primary" or "default"
		UI.SetButtonStyle(pWin .. "Anchor_" .. a.id, st, a.label)
	end

	-- Highlight active Wide Preset button
	for _, p in ipairs(Bar.WidePresets) do
		local st = (p.id == Bar.CurrentPresetId) and "success" or "default"
		UI.SetButtonStyle(pWin .. "Preset_" .. p.id, st, p.label)
	end

	-- Highlight active Square Preset button
	for _, p in ipairs(Bar.SquarePresets) do
		local st = (p.id == Bar.CurrentPresetId) and "success" or "default"
		UI.SetButtonStyle(pWin .. "Preset_" .. p.id, st, p.label)
	end

	-- Camera Wheel Zoom Lock & Overhead Reset states
	if DoesWindowNameExist(pWin .. "BtnWheelLock") then
		local SM = Artemis and Artemis.SettingsMenu
		local wMode = (SM and SM.GetMouseWheelMode and SM.GetMouseWheelMode()) or "zoom"
		if wMode == "lock" then
			UI.SetButtonStyle(pWin .. "BtnWheelLock", "success", "ホイール視点固定: ON (固定中)")
		elseif wMode == "enemy" or wMode == "friend" then
			UI.SetButtonStyle(pWin .. "BtnWheelLock", "primary", "ホイール視点固定: ON (タゲ送り)")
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
	local win   = Bar.WindowName
	local UI    = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	if not win or not DoesWindowNameExist(win) then return end

	if UI and UI.SetText and DoesWindowNameExist(win .. "Brand") then
		UI.SetText(win .. "Brand", "[ARTEMIS]", theme.TextAccent)
	end

	local tachoBtn = win .. "BtnTachoIcon"
	if DoesWindowNameExist(tachoBtn) then
		local tBg     = theme.BtnNormalBG      or { r = 20, g = 28, b = 40 }
		local tBdr    = theme.BtnPrimaryBorder or { r = 64, g = 155, b = 220 }
		local tHovBg  = theme.BtnHoverBG       or { r = 34, g = 52, b = 78 }
		local tHovBdr = theme.BtnHoverBorder   or { r = 100, g = 210, b = 255 }
		if DoesWindowNameExist(tachoBtn .. "BG") then
			WindowSetTintColor(tachoBtn .. "BG", tBg.r, tBg.g, tBg.b)
			WindowSetAlpha(tachoBtn .. "BG", 0.90)
		end
		if DoesWindowNameExist(tachoBtn .. "Border") then
			WindowSetTintColor(tachoBtn .. "Border", tBdr.r, tBdr.g, tBdr.b)
			WindowSetAlpha(tachoBtn .. "Border", 0.92)
		end
		if UI and UI.Buttons and UI.Buttons[tachoBtn] then
			UI.Buttons[tachoBtn].bg          = { r = tBg.r, g = tBg.g, b = tBg.b, a = 0.90 }
			UI.Buttons[tachoBtn].border      = { r = tBdr.r, g = tBdr.g, b = tBdr.b, a = 0.92 }
			UI.Buttons[tachoBtn].hoverBg     = { r = tHovBg.r, g = tHovBg.g, b = tHovBg.b, a = 0.98 }
			UI.Buttons[tachoBtn].hoverBorder = { r = tHovBdr.r, g = tHovBdr.g, b = tHovBdr.b, a = 1.0 }
		end
	end
end
