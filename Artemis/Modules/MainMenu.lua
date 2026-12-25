----------------------------------------------------------------
-- Artemis Main Menu Window (ESC Key & ControlBar [Menu])
-- File: Modules/MainMenu.lua
--
-- Built 100% in Lua via Artemis.UI (Zero XML!).
-- Provides the unified "MainMenuWindow" toggled by the Escape key
-- (Actions.ToggleMainMenu) or the ControlBar [Menu] button.
-- Shares the same functional structure as the ControlBar while
-- serving as the clean entry point to Settings & Tools.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.MainMenu = Artemis.MainMenu or {}

local MM = Artemis.MainMenu
MM.WindowName = "MainMenuWindow"
MM.ExitConfirmPending = false
MM.ExitConfirmExpireTime = 0

-- Global MainMenuWindow table for C++ & Default UI compatibility
MainMenuWindow = MainMenuWindow or {}
MainMenuWindow.TID = {
	MAIN_MENU     = 1049755, -- Main Menu
	LOG_OUT       = 3000128, -- Log Out
	EXIT_GAME     = 1077859, -- Exit Game
	USER_SETTINGS = 1077814, -- User Settings
	BUG_REPORT    = 1077790, -- Bug Report
	HELP          = 1061037, -- Help
	MACROS        = 3000172, -- Macros
	ACTIONS       = 1079812, -- Actions
	AGENTS        = 1154762, -- Agents
	UOSTORE       = 1157353, -- Ultima Store
}

----------------------------------------------------------------
-- 0. Credits & About Configuration (Single-Point Editable Config)
--    ※ 連絡先URLや謝辞 (Special Thanks) はこのテーブル1箇所を書き換えるだけで
--       クレジット窓・メインメニュー下部・チャット出力のすべてに即時反映されます。
----------------------------------------------------------------
MainMenuWindow.CreditsConfig = {
	packageName    = "UO_Artemis",
	subtitleJp     = "Ultima Online Enhanced Client Custom UI Package",
	subtitleEn     = "Ultima Online Enhanced Client Custom UI Package",
	version        = "v" .. tostring((Artemis and Artemis.Version) or "1.0.0"),
	build          = tostring((Artemis and Artemis.Build) or "2026.12.24"),
	author         = "koji",
	roleJp         = "企画・設計・UIデザイン・開発",
	roleEn         = "Planning, UI Design & Development",

	-- Discord コミュニティ案内（後から招待URLへ1行で差し替え可能）
	discordTitleJp = "■ Discord（公式コミュニティ・バグ報告・質問）",
	discordTitleEn = "■ Discord (Community, Bug Reports & Q&A)",
	discordServer  = "UO_Artemis Official Discord",
	discordUrl     = "https://discord.gg/9eWT9d6BaD",
	discordDescJp  = "アップデート情報・不具合報告・使い方の相談はこちら",
	discordDescEn  = "Release updates, bug reports, and community support",

	-- note ＆ 開発支援案内（後から実際の note / OFUSE / Ko-fi URL へ1行で差し替え可能）
	noteTitleJp    = "■ note / 開発支援（導入ガイド・応援サポート）",
	noteTitleEn    = "■ note / Support (Guides & Creator Support)",
	noteAccount    = "こーじのUOノート",
	noteUrl        = "https://note.com/koji_uo",
	supportUrl     = "https://ofuse.me/kojikmrk",
	supportUrlEn   = "https://ko-fi.com/kojikmrk",
	noteDescJp     = "導入手順・更新解説・開発応援（サポート/お布施）はこちら",
	noteDescEn     = "Setup guides, release notes, and voluntary creator support",

	-- Twitter / X 案内
	twitterTitleJp = "■ Twitter / X（お知らせ・ご要望）",
	twitterTitleEn = "■ Twitter / X (Announcements & Feedback)",
	twitterHandle  = "@uo_koji",
	twitterUrl     = "https://x.com/uo_koji",
	twitterDescJp  = "更新告知やフィードバック・ご要望の受付はこちら",
	twitterDescEn  = "Updates, feedback, and community communication",

	-- Special Thanks / 謝辞（配列に行を追加・編集するだけで自動反映されます）
	specialThanksJp = {
		"・Pinco's UI / Default Enhanced Client UI 開発陣および先駆者様",
		"・ブリタニアで共に冒険し、テスト・助言をくださった全てのプレイヤーの皆様",
	},
	specialThanksEn = {
		"- Pinco's UI & Default Enhanced Client UI pioneers and contributors",
		"- All Britannia adventurers who tested and shared valuable feedback",
	},

	-- 権利表記・免責事項
	copyrightJp = "Ultima Online (C) Electronic Arts Inc. / Broadsword Online Games.\nUO_Artemis はファン制作の非公式カスタムUIであり、公式とは一切関係ありません。現状有姿（AS-IS）での提供となります。",
	copyrightEn = "Ultima Online (C) Electronic Arts Inc. / Broadsword Online Games.\nUO_Artemis is an unofficial fan-made Custom UI and is not affiliated with EA/Broadsword. Provided AS-IS without warranty.",
}
MM.CreditsConfig = MainMenuWindow.CreditsConfig
MM.AboutWindowName = "ArtemisAboutWindow"

----------------------------------------------------------------
-- 1. Menu Action Handlers (Compatible with Default UI)
----------------------------------------------------------------
function MainMenuWindow.HideMenu()
	MM.ResetExitConfirm()
	if DoesWindowNameExist(MM.WindowName) then
		WindowSetShowing(MM.WindowName, false)
	end
end

function MainMenuWindow.OnOpenUserSettings()
	MainMenuWindow.HideMenu()
	if Artemis.SettingsMenu and Artemis.SettingsMenu.Toggle then
		Artemis.SettingsMenu.Toggle()
	elseif DoesWindowNameExist("SettingsWindow") then
		WindowSetShowing("SettingsWindow", not WindowGetShowing("SettingsWindow"))
	end
end

function MainMenuWindow.ToggleSettingsWindow()
	if Artemis.SettingsMenu and Artemis.SettingsMenu.Toggle then
		Artemis.SettingsMenu.Toggle()
	elseif DoesWindowNameExist("SettingsWindow") then
		WindowSetShowing("SettingsWindow", not WindowGetShowing("SettingsWindow"))
	end
end

function MainMenuWindow.OnOpenMacros()
	MainMenuWindow.HideMenu()
	if Actions and Actions.ToggleMacrosWindow then
		Actions.ToggleMacrosWindow()
	else
		ToggleWindowByName("MacroWindow", "", nil)
	end
end

function MainMenuWindow.OnOpenActions()
	MainMenuWindow.HideMenu()
	if Actions and Actions.ToggleActionsWindow then
		Actions.ToggleActionsWindow()
	else
		ToggleWindowByName("ActionsWindow", "", nil)
	end
end

function MainMenuWindow.OnToggleAgentsSettings()
	MainMenuWindow.HideMenu()
	if Artemis and Artemis.Agents and Artemis.Agents.ToggleWindow then
		Artemis.Agents.ToggleWindow()
	elseif DoesWindowNameExist("OrganizerWindow") then
		WindowSetShowing("OrganizerWindow", not WindowGetShowing("OrganizerWindow"))
	elseif LootFilter and LootFilter.ToggleWindow then
		LootFilter.ToggleWindow()
	end
end

function MainMenuWindow.OnOpenUOStore()
	MainMenuWindow.HideMenu()
	if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.UO_STORE_REQUEST then
		BroadcastEvent(SystemData.Events.UO_STORE_REQUEST)
	end
end

function MainMenuWindow.OnOpenHelp()
	MainMenuWindow.HideMenu()
	if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.REQUEST_OPEN_HELP_MENU then
		BroadcastEvent(SystemData.Events.REQUEST_OPEN_HELP_MENU)
	end
end

function MainMenuWindow.OnOpenBugReportItem()
	MainMenuWindow.HideMenu()
	if DoesWindowNameExist("BugReportWindow") then
		WindowSetShowing("BugReportWindow", not WindowGetShowing("BugReportWindow"))
	elseif BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.REQUEST_OPEN_HELP_MENU then
		BroadcastEvent(SystemData.Events.REQUEST_OPEN_HELP_MENU)
	end
end

function MainMenuWindow.ToggleBugReportWindow()
	if DoesWindowNameExist("BugReportWindow") then
		WindowSetShowing("BugReportWindow", not WindowGetShowing("BugReportWindow"))
	end
end

function MainMenuWindow.OnLogOut()
	MainMenuWindow.HideMenu()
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
end

-- [BUG-467] 1-click instant logout to character select (matches SmartLogout "即ログアウト")
function MainMenuWindow.OnInstantLogOut()
	MainMenuWindow.HideMenu()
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

function MainMenuWindow.OnExitGame()
	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local now  = (Interface and Interface.TimeSinceLogin) or 0
	if not MM.ExitConfirmPending or now > MM.ExitConfirmExpireTime then
		MM.ExitConfirmPending = true
		MM.ExitConfirmExpireTime = now + 4.0
		local btnExit = MM.WindowName .. "BtnExitGame"
		if DoesWindowNameExist(btnExit) and Artemis.UI and Artemis.UI.SetButtonStyle then
			Artemis.UI.SetButtonStyle(btnExit, "warning", isEn and "Confirm?" or "終了確定？")
		end
		return
	end
	MainMenuWindow.HideMenu()
	if Artemis.SmartLogout and Artemis.SmartLogout.RequestSafeExitGame then
		Artemis.SmartLogout.RequestSafeExitGame()
		return
	end
	if Artemis.SmartLogout and Artemis.SmartLogout.ClearCurrentSessionOnExit then
		pcall(Artemis.SmartLogout.ClearCurrentSessionOnExit)
	end
	if BuffDebuff and BuffDebuff.ClearSavedState then
		BuffDebuff.IsShuttingDown = true
		pcall(BuffDebuff.ClearSavedState)
	end
	if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.EXIT_GAME then
		BroadcastEvent(SystemData.Events.EXIT_GAME)
	end
end

function MM.ResetExitConfirm()
	if not MM.ExitConfirmPending then
		return
	end
	MM.ExitConfirmPending = false
	MM.ExitConfirmExpireTime = 0
	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local btnExit = MM.WindowName .. "BtnExitGame"
	if DoesWindowNameExist(btnExit) and Artemis.UI and Artemis.UI.SetButtonStyle then
		Artemis.UI.SetButtonStyle(btnExit, "danger", isEn and "Exit Game" or "ゲーム終了")
	end
end

----------------------------------------------------------------
-- 2. Window Construction & Toggle
----------------------------------------------------------------
function MM.RefreshMenuStates()
	local win = MM.WindowName
	if not DoesWindowNameExist(win) or not MM.MenuItems or not Artemis.UI or not Artemis.UI.SetButtonStrikethrough then
		return
	end
	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	Artemis.UI.SetText(win .. "Title", isEn and "Main Menu" or "メインメニュー")
	if DoesWindowNameExist(win .. "VerFooter") then
		local cfg = MM.CreditsConfig or MainMenuWindow.CreditsConfig or {}
		local verStr = string.format(
			"%s %s (Build %s)",
			cfg.packageName or "UO_Artemis",
			(Artemis and Artemis.Version) and ("v" .. tostring(Artemis.Version)) or (cfg.version or "v1.0.0"),
			(Artemis and Artemis.Build) or cfg.build or "2026.12.25.1120"
		)
		Artemis.UI.SetText(win .. "VerFooter", verStr)
	end
	if DoesWindowNameExist(MM.AboutWindowName) and MM.RefreshAboutWindow then
		MM.RefreshAboutWindow()
	end
	for _, item in ipairs(MM.MenuItems) do
		if item.sectionId and DoesWindowNameExist(win .. item.sectionId) then
			Artemis.UI.SetText(win .. item.sectionId, (isEn and item.enLabel) or item.label)
		elseif item.id then
			local impl = true
			if type(item.isImplemented) == "function" then
				impl = (item.isImplemented() == true)
			elseif item.isImplemented ~= nil then
				impl = (item.isImplemented == true)
			elseif item.strikethrough == true or item.unimplemented == true then
				impl = false
			end
			local dispText = (isEn and item.enText) or item.text
			Artemis.UI.SetButtonStyle(win .. item.id, item.style or "default", dispText)
			if item.textColor and Artemis.UI.SetButtonText then
				Artemis.UI.SetButtonText(win .. item.id, dispText, item.textColor)
			end
			Artemis.UI.SetButtonStrikethrough(win .. item.id, not impl)
		end
	end
end

MM.RefreshLanguageUI = MM.RefreshMenuStates

-- Keep tooltips and context menus above MainMenuWindow in the OVERLAY layer
local TOPMOST_SYSTEM_WINDOWS = {
	"DefaultTooltip",
	"ItemProperties",
	"ContextMenu",
	"ContextMenuSubMenu",
}

function MM.BringToFront()
	local win = MM.WindowName
	if not DoesWindowNameExist(win) then
		return
	end
	if WindowSetLayer and Window and Window.Layers then
		pcall(WindowSetLayer, win, Window.Layers.POPUP)
		pcall(WindowSetLayer, win, Window.Layers.OVERLAY)

		for i = 1, #TOPMOST_SYSTEM_WINDOWS do
			local sysWin = TOPMOST_SYSTEM_WINDOWS[i]
			if DoesWindowNameExist(sysWin) then
				pcall(WindowSetLayer, sysWin, Window.Layers.POPUP)
				pcall(WindowSetLayer, sysWin, Window.Layers.OVERLAY)
			end
		end
	end
end

function MM.Toggle()
	local win = MM.WindowName
	if not DoesWindowNameExist(win) then
		MM.EnsureWindowBuilt()
	end
	if not DoesWindowNameExist(win) then
		return
	end
	local nextShow = not WindowGetShowing(win)
	if nextShow then
		MM.RefreshMenuStates()
		WindowSetShowing(win, true)
		MM.BringToFront()
	else
		MM.ResetExitConfirm()
		WindowSetShowing(win, false)
	end
end

MM.ToggleWindow = MM.Toggle

if Actions then
	Actions.ToggleMainMenu = MM.Toggle
end

function MM.CreateDivider(parent, name, yPos, width)
	if Artemis.UI and Artemis.UI.CreateDivider then
		return Artemis.UI.CreateDivider(parent, name, {
			x      = 18,
			y      = yPos,
			width  = width - 36,
			height = 1,
			color  = { r = 74, g = 94, b = 128, a = 0.65 },
		})
	end
end

function MM.Initialize()
	if Actions then
		Actions.ToggleMainMenu = MM.Toggle
	end
	-- IMPORTANT: MainMenuWindow MUST exist in C++ at startup (hidden) so UOSA.exe's native
	-- Escape key handler (ToggleWindowByName / WindowSetShowing("MainMenuWindow", ...)) always finds it!
	MM.EnsureWindowBuilt()
	if Artemis.Scheduler and not MM._ExitTickRegistered then
		MM._ExitTickRegistered = true
		Artemis.Scheduler.Register("MainMenuExitConfirmTick", "slow", function()
			if MM.ExitConfirmPending then
				local now = (Interface and Interface.TimeSinceLogin) or 0
				if now > MM.ExitConfirmExpireTime then
					MM.ResetExitConfirm()
				end
			end
		end)
	end
end

function MM.EnsureWindowBuilt()
	local win = MM.WindowName
	if DoesWindowNameExist(win) then
		return true
	end
	local UI = Artemis.UI
	if not UI then return false end

	if Actions then
		Actions.ToggleMainMenu = MM.Toggle
	end

	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local winW = 280
	local winH = 490

	UI.CreateWindow({
		name     = win,
		width    = winW,
		height   = winH,
		point    = "center",
		x        = 0,
		y        = 0,
		layer    = "overlay",
		visible  = false,
		movable  = true,
		savePos  = true,
		onShown  = function(winName)
			local meta = UI.Windows and UI.Windows[winName]
			if meta and meta.scale and meta.scale > 0 then
				UI.SetWindowScale(winName, meta.scale, true)
			end
			MM.RefreshMenuStates()
			MM.BringToFront()
		end,
		onHidden = function()
			MM.ResetExitConfirm()
		end,
		onRClick = function()
			MainMenuWindow.HideMenu()
		end,
	})

	-- Header Title & Close Button
	UI.CreateLabel(win, win .. "Title", {
		text      = "メインメニュー",
		x         = 18,
		y         = 11,
		width     = 196,
		height    = 22,
		fontScale = 0.86,
		color     = theme.TextAccent or { r = 128, g = 204, b = 248 },
	})

	UI.CreateButton(win, win .. "BtnClose", {
		text    = "X",
		x       = winW - 38,
		y       = 8,
		width   = 24,
		height  = 22,
		style   = "danger",
		tooltip = "メニューを閉じます (Esc / 右クリック)",
		onClick = function()
			MainMenuWindow.HideMenu()
		end,
	})

	MM.CreateDivider(win, win .. "HeaderDiv", 37, winW)

	local padX = 16
	local btnW = winW - (padX * 2)
	local btnH = 26
	local curY = 44
	local gapY = 27

	MM.MenuItems = {
		-- Hero Primary Action: User Settings
		{
			id            = "BtnUserSettings",
			text          = "⚙ ユーザー設定",
			enText        = "⚙ User Settings",
			style         = "primary",
			heroBtn       = true,
			tooltip       = "全体設定・ウィンドウ表示復元・UO本体設定を開閉します",
			isImplemented = function()
				return (Artemis.SettingsMenu ~= nil) or DoesWindowNameExist("SettingsWindow")
			end,
			onClick       = MainMenuWindow.OnOpenUserSettings,
		},

		-- Group 1: Play & Tools Launcher (BUG-066 Compact Layout)
		{ sectionId = "SecPlay", label = "プレイ・ツール", enLabel = "Play & Tools", noDivider = true },
		{
			id            = "BtnHotbarPalette",
			text          = "クイックパレット",
			enText        = "Quick Palette",
			style         = "default",
			tooltip       = "クイックパレット（ホットバー作成・一括管理、スキル・アクション・マクロ・全8系統の呪文一覧）を開閉します",
			isImplemented = function()
				return Artemis.HotbarManager ~= nil
			end,
			onClick       = function()
				MainMenuWindow.HideMenu()
				if Artemis.HotbarManager and Artemis.HotbarManager.TogglePanel then
					Artemis.HotbarManager.TogglePanel()
				end
			end,
		},
		{
			id            = "BtnAgents",
			text          = "エージェント統合管理",
			enText        = "Agents Manager",
			style         = "default",
			tooltip       = "整理・補充・自動売買・装備セット・地面回収・ActionGate動作設定を開閉します",
			isImplemented = function()
				return (Artemis and Artemis.Agents ~= nil) or DoesWindowNameExist("OrganizerWindow")
			end,
			onClick       = MainMenuWindow.OnToggleAgentsSettings,
		},
		{
			id            = "BtnNinjaBelt",
			text          = "毒ベルト / 毒吹き矢作成",
			enText        = "Belt & Fukiya Crafter",
			style         = "default",
			tooltip       = "素材コンテナから素材を取り出し、毒手裏剣ベルト・毒吹き矢（Fukiya）の作成・毒-激調合・毒塗り・装填をまとめて行います",
			isImplemented = function()
				return (Artemis and Artemis.NinjaBeltCrafter ~= nil)
			end,
			onClick       = function()
				MainMenuWindow.HideMenu()
				if Artemis and Artemis.NinjaBeltCrafter and Artemis.NinjaBeltCrafter.ToggleWindow then
					Artemis.NinjaBeltCrafter.ToggleWindow()
				end
			end,
		},
		{
			id            = "BtnMacros",
			text          = "マクロ",
			enText        = "Macros",
			style         = "default",
			grid2Col      = 1,
			tooltip       = "マクロ一覧・編集画面を開閉します",
			isImplemented = true,
			onClick       = MainMenuWindow.OnOpenMacros,
		},
		{
			id            = "BtnActions",
			text          = "アクション",
			enText        = "Actions",
			style         = "default",
			grid2Col      = 2,
			tooltip       = "アクション一覧画面を開閉します",
			isImplemented = true,
			onClick       = MainMenuWindow.OnOpenActions,
		},
		{
			id            = "BtnFunHub",
			text          = "ツール",
			enText        = "Tools",
			style         = "default",
			tooltip       = "アイテム鑑定・日本語辞書・天体時計・タロット・PC監視・3Dメーター・描画測定をまとめたツール画面を開閉します",
			isImplemented = function()
				return Artemis.Entertainment ~= nil
			end,
			onClick       = function()
				MainMenuWindow.HideMenu()
				if Artemis.Entertainment and Artemis.Entertainment.ToggleHub then
					Artemis.Entertainment.ToggleHub()
				end
			end,
		},
		{
			id            = "BtnMsgConsole",
			text          = "通知受信箱 (GM・取引)",
			enText        = "Notification Inbox (GM/Trade)",
			style         = "default",
			tooltip       = "GMコール通知・オークション金庫・ベンダー売上の通知受信箱を開閉します",
			isImplemented = function()
				return Artemis and Artemis.MessageConsole ~= nil
			end,
			onClick       = function()
				MainMenuWindow.HideMenu()
				if Artemis.MessageConsole and Artemis.MessageConsole.ToggleWindow then
					Artemis.MessageConsole.ToggleWindow()
				end
			end,
		},

		-- Group 2: Support & Info (2x2 Compact Grid)
		{ sectionId = "SecSupport", divider = "DivStore", label = "サポート・情報", enLabel = "Support & Info" },
		{
			id            = "BtnUOStore",
			text          = "UO ストア",
			enText        = "UO Store",
			style         = "default",
			grid2Col      = 1,
			tooltip       = "ウルティマ ストアを開きます",
			isImplemented = true,
			onClick       = MainMenuWindow.OnOpenUOStore,
		},
		{
			id            = "BtnHelp",
			text          = "ヘルプ",
			enText        = "Help",
			style         = "default",
			grid2Col      = 2,
			tooltip       = "ゲーム内ヘルプメニューを開きます",
			isImplemented = true,
			onClick       = MainMenuWindow.OnOpenHelp,
		},
		{
			id            = "BtnDebugConsole",
			text          = "デバッグ",
			enText        = "Debug",
			style         = "default",
			grid2Col      = 1,
			tooltip       = "インゲーム・デバッグコンソール＆状態診断を開閉します",
			isImplemented = function()
				return Artemis.Debug ~= nil
			end,
			onClick       = function()
				MainMenuWindow.HideMenu()
				if Artemis.Debug and Artemis.Debug.ToggleConsole then
					Artemis.Debug.ToggleConsole()
				end
			end,
		},
		{
			id            = "BtnAbout",
			text          = "クレジット",
			enText        = "Credits",
			style         = "default",
			grid2Col      = 2,
			tooltip       = "制作者・連絡先 (note / X)・謝辞 (Special Thanks)・権利表記を表示します",
			isImplemented = true,
			onClick       = function()
				MainMenuWindow.HideMenu()
				MM.ToggleAboutWindow()
			end,
		},
		{ sectionId = "SecSystem", divider = "DivSystem", label = "システム", enLabel = "System" },

		-- Group 3: Compact 3-Column Horizontal System Footer Bar
		{
			id            = "BtnReloadUI",
			text          = "リロード",
			enText        = "Reload",
			style         = "default",
			footerCol     = 1,
			tooltip       = "UIを即時リロードします (/reloadui)",
			isImplemented = true,
			onClick       = function()
				MainMenuWindow.HideMenu()
				if Artemis.ReloadUI then
					Artemis.ReloadUI()
				end
			end,
		},
		{
			id            = "BtnLogOut",
			text          = "ログアウト",
			enText        = "Log Out",
			style         = "default",
			footerCol     = 2,
			tooltip       = "スマートログアウト（キャラ変更 / シャード変更 / アカウント切替を選択）",
			isImplemented = true,
			onClick       = MainMenuWindow.OnLogOut,
		},
		{
			id            = "BtnExitGame",
			text          = "ゲーム終了",
			enText        = "Exit",
			style         = "danger",
			footerCol     = 3,
			tooltip       = "クライアントを終了します（誤操作防止のため2回クリックで確定）",
			isImplemented = true,
			onClick       = MainMenuWindow.OnExitGame,
		},
		{
			id              = "BtnInstantLogOut",
			text            = "即時ログアウト",
			enText          = "Instant Logout",
			style           = "success",
			footerFull      = true,
			acceptDragClick = true,
			tooltip         = "ダイアログを開かず、今すぐキャラ選択画面へログアウトします（※戦闘直後の生存時は5分間ワールドに残留します）",
			isImplemented   = true,
			onClick         = MainMenuWindow.OnInstantLogOut,
		},
	}

	for _, item in ipairs(MM.MenuItems) do
		if item.sectionId then
			if item.divider and not item.noDivider then
				curY = curY + 4
				MM.CreateDivider(win, win .. item.divider, curY, winW)
				curY = curY + 8
			end
			UI.CreateLabel(win, win .. item.sectionId, {
				text      = item.label or "",
				x         = padX + 2,
				y         = curY,
				width     = btnW - 4,
				height    = 16,
				align     = "left",
				fontScale = 0.66,
				wordWrap  = false,
				color     = { r = 148, g = 172, b = 204 },
			})
			curY = curY + 18
		elseif item.divider then
			MM.CreateDivider(win, win .. item.divider, curY + 3, winW)
			curY = curY + 12
		else
			local impl = true
			if type(item.isImplemented) == "function" then
				impl = (item.isImplemented() == true)
			elseif item.isImplemented ~= nil then
				impl = (item.isImplemented == true)
			end
			if item.footerCol then
				local colW = math.floor((btnW - 8) / 3)
				local colX = padX + (item.footerCol - 1) * (colW + 4)
				UI.CreateButton(win, win .. item.id, {
					text          = item.text,
					x             = colX,
					y             = curY + 2,
					width         = colW,
					height        = 28,
					fontScale     = 0.72,
					labelY        = 5,
					noStripe      = true,
					style         = item.style or "default",
					textColor     = item.textColor,
					tooltip       = item.tooltip,
					strikethrough = not impl,
					onClick       = item.onClick,
				})
				if item.footerCol == 3 then
					curY = curY + 34
				end
			elseif item.footerFull then
				UI.CreateButton(win, win .. item.id, {
					text            = item.text,
					x               = padX,
					y               = curY,
					width           = btnW,
					height          = 28,
					fontScale       = 0.72,
					align           = "center",
					labelY          = 5,
					noStripe        = true,
					style           = item.style or "default",
					textColor       = item.textColor,
					acceptDragClick = item.acceptDragClick == true,
					tooltip         = item.tooltip,
					strikethrough   = not impl,
					onClick         = item.onClick,
				})
				curY = curY + 32
			elseif item.grid2Col then
				local colW = math.floor((btnW - 6) / 2)
				local colX = padX + (item.grid2Col - 1) * (colW + 6)
				UI.CreateButton(win, win .. item.id, {
					text          = item.text,
					x             = colX,
					y             = curY,
					width         = colW,
					height        = 24,
					fontScale     = 0.74,
					labelY        = 3,
					noStripe      = true,
					style         = item.style or "default",
					textColor     = item.textColor,
					tooltip       = item.tooltip,
					strikethrough = not impl,
					onClick       = item.onClick,
				})
				if item.grid2Col == 2 then
					curY = curY + 27
				end
			else
				local itemH = item.heroBtn and 30 or btnH
				UI.CreateButton(win, win .. item.id, {
					text          = item.text,
					x             = padX,
					y             = curY,
					width         = btnW,
					height        = itemH,
					fontScale     = item.heroBtn and 0.80 or 0.76,
					align         = "left",
					labelX        = 12,
					labelY        = item.heroBtn and 5 or 4,
					flatNav       = not item.heroBtn,
					noStripe      = item.heroBtn == true,
					rightArrow    = true,
					style         = item.style or "default",
					textColor     = item.textColor,
					tooltip       = item.tooltip,
					strikethrough = not impl,
					onClick       = item.onClick,
				})
				curY = curY + (item.heroBtn and 35 or gapY)
			end
		end
	end

	-- Version & Creator Footer Stamp
	curY = curY + 4
	local cfg = MM.CreditsConfig or MainMenuWindow.CreditsConfig or {}
	UI.CreateLabel(win, win .. "VerFooter", {
		text      = string.format(
			"%s %s (Build %s)",
			cfg.packageName or "UO_Artemis",
			(Artemis and Artemis.Version) and ("v" .. tostring(Artemis.Version)) or (cfg.version or "v1.0.0"),
			(Artemis and Artemis.Build) or cfg.build or "2026.12.25.1120"
		),
		x         = 6,
		y         = curY,
		width     = winW - 12,
		height    = 18,
		align     = "center",
		fontScale = 0.64,
		wordWrap  = false,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})
	curY = curY + 20

	-- Adjust window height with clean bottom breathing space
	winH = curY + 8
	WindowSetDimensions(win, winW, winH)
	if UI.Windows and UI.Windows[win] then
		UI.Windows[win].height = winH
	end
	MM.RefreshMenuStates()
	return true
end

----------------------------------------------------------------
-- 3. Credits & About Window ("ArtemisAboutWindow")
----------------------------------------------------------------
function MM.OutputContactInfo(kind)
	local cfg = MM.CreditsConfig or MainMenuWindow.CreditsConfig or {}
	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local labelStr, acctStr, urlStr, copyUrl
	if kind == "discord" then
		labelStr = "Discord"
		acctStr  = tostring(cfg.discordServer or "UO_Artemis Official Discord")
		urlStr   = tostring(cfg.discordUrl or "https://discord.gg/9eWT9d6BaD")
	elseif kind == "support" then
		labelStr = isEn and "Support" or "開発支援"
		acctStr  = isEn and "OFUSE / Ko-fi / note" or "OFUSE / Ko-fi / note"
		local ofuseUrl = tostring(cfg.supportUrl or "https://ofuse.me/kojikmrk")
		local kofiUrl  = tostring(cfg.supportUrlEn or "https://ko-fi.com/kojikmrk")
		local noteUrl  = tostring(cfg.noteUrl or "https://note.com/koji_uo")
		urlStr   = string.format("OFUSE: %s  |  Ko-fi: %s  |  note: %s", ofuseUrl, kofiUrl, noteUrl)
		copyUrl  = isEn and kofiUrl or ofuseUrl
	elseif kind == "twitter" then
		labelStr = "Twitter / X"
		acctStr  = tostring(cfg.twitterHandle or "@uo_koji")
		urlStr   = tostring(cfg.twitterUrl or "https://x.com/uo_koji")
	else
		labelStr = "note"
		acctStr  = tostring(cfg.noteAccount or "こーじのUOノート")
		urlStr   = tostring(cfg.noteUrl or "https://note.com/koji_uo")
	end

	local msg = isEn
		and string.format("[UO_Artemis %s] %s  |  %s", labelStr, acctStr, urlStr)
		or string.format("【UO_Artemis %s】 %s  |  %s （チャット入力欄からも Ctrl+C でコピーできます）", labelStr, acctStr, urlStr)

	if TextLogAddEntry then
		pcall(TextLogAddEntry, "Chat", 100, Artemis.W(msg))
	end
	if DoesWindowNameExist("ChatWindowContainerTextInput") and TextEditBoxSetText then
		pcall(TextEditBoxSetText, "ChatWindowContainerTextInput", Artemis.W(copyUrl or urlStr))
	end
	if DoesWindowNameExist(MM.AboutWindowName .. "StatusLbl") and Artemis.UI then
		local stMsg = isEn
			and string.format("Printed %s info to chat log (%s)", labelStr, acctStr)
			or string.format("● %s 案内をチャットログへ出力しました: %s", labelStr, acctStr)
		Artemis.UI.SetText(MM.AboutWindowName .. "StatusLbl", stMsg, { r = 110, g = 231, b = 183 })
	end
end

function MM.RefreshAboutWindow()
	local win = MM.AboutWindowName
	if not DoesWindowNameExist(win) or not Artemis.UI then return end
	local UI = Artemis.UI
	local cfg = MM.CreditsConfig or MainMenuWindow.CreditsConfig or {}
	local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true

	UI.SetText(win .. "Title", isEn and "✦ UO_Artemis — Credits & About" or "✦ UO_Artemis — クレジット・権利表記")
	UI.SetText(
		win .. "PkgTitle",
		string.format(
			"%s  %s  (Build %s)",
			cfg.packageName or "UO_Artemis",
			(Artemis and Artemis.Version) and ("v" .. tostring(Artemis.Version)) or (cfg.version or "v1.0.0"),
			(Artemis and Artemis.Build) or cfg.build or "2026.12.25.1120"
		)
	)
	UI.SetText(win .. "PkgSub", isEn and (cfg.subtitleEn or "") or (cfg.subtitleJp or ""))
	UI.SetText(
		win .. "AuthorLine",
		isEn
			and string.format("Created & Designed by :  %s   (%s)", cfg.author or "koji", cfg.roleEn or "Planning, UI Design & Dev")
			or string.format("制作・デザイン・開発 :  %s   （%s）", cfg.author or "koji", cfg.roleJp or "企画・設計・UIデザイン・開発")
	)

	UI.SetText(win .. "DiscHdr", isEn and (cfg.discordTitleEn or "■ Discord") or (cfg.discordTitleJp or "■ Discord"))
	UI.SetText(
		win .. "DiscVal",
		string.format("%s   |   %s", cfg.discordServer or "UO_Artemis Official Discord", cfg.discordUrl or "https://discord.gg/")
	)
	UI.SetText(win .. "DiscDesc", isEn and (cfg.discordDescEn or "") or (cfg.discordDescJp or ""))
	UI.SetButtonStyle(win .. "BtnDiscChat", "primary", isEn and "Print to Chat" or "案内をチャット出力")

	UI.SetText(win .. "NoteHdr", isEn and (cfg.noteTitleEn or "■ note") or (cfg.noteTitleJp or "■ note"))
	UI.SetText(
		win .. "NoteVal",
		string.format("%s   |   %s", cfg.noteAccount or "koji", cfg.noteUrl or "https://note.com/")
	)
	UI.SetText(win .. "NoteDesc", isEn and (cfg.noteDescEn or "") or (cfg.noteDescJp or ""))
	UI.SetButtonStyle(win .. "BtnNoteChat", "default", isEn and "Print to Chat" or "案内をチャット出力")

	UI.SetText(win .. "TwHdr", isEn and (cfg.twitterTitleEn or "■ Twitter / X") or (cfg.twitterTitleJp or "■ Twitter / X"))
	UI.SetText(
		win .. "TwVal",
		string.format("%s   |   %s", cfg.twitterHandle or "@uo_koji", cfg.twitterUrl or "https://x.com/uo_koji")
	)
	UI.SetText(win .. "TwDesc", isEn and (cfg.twitterDescEn or "") or (cfg.twitterDescJp or ""))
	UI.SetButtonStyle(win .. "BtnTwChat", "default", isEn and "Print to Chat" or "案内をチャット出力")

	UI.SetText(win .. "ThanksHdr", isEn and "■ Special Thanks" or "■ Special Thanks （謝辞）")
	local thanksList = isEn and (cfg.specialThanksEn or {}) or (cfg.specialThanksJp or {})
	UI.SetText(win .. "ThanksBody", table.concat(thanksList, "\n"))

	UI.SetText(win .. "CopyHdr", isEn and "■ Copyright & Disclaimer" or "■ 権利表記・免責事項")
	UI.SetText(win .. "CopyBody", isEn and (cfg.copyrightEn or "") or (cfg.copyrightJp or ""))
	UI.SetButtonStyle(win .. "BtnSupport", "primary", isEn and "Support Dev" or "開発を応援する")
	UI.SetButtonStyle(win .. "BtnOkClose", "default", isEn and "Close" or "閉じる")
end

function MM.EnsureAboutWindowBuilt()
	local win = MM.AboutWindowName
	if DoesWindowNameExist(win) then
		return true
	end
	local UI = Artemis.UI
	if not UI then return false end

	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local winW = 468
	local winH = 548

	UI.CreateWindow({
		name     = win,
		width    = winW,
		height   = winH,
		point    = "center",
		x        = 0,
		y        = 0,
		layer    = "overlay",
		visible  = false,
		movable  = true,
		savePos  = true,
		onShown  = function()
			MM.RefreshAboutWindow()
		end,
		onRClick = function()
			WindowSetShowing(win, false)
		end,
	})

	UI.CreateLabel(win, win .. "Title", {
		text      = "✦ UO_Artemis — クレジット・権利表記",
		x         = 14,
		y         = 9,
		width     = winW - 56,
		height    = 22,
		fontScale = 0.88,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	UI.CreateButton(win, win .. "BtnClose", {
		text    = "X",
		x       = winW - 34,
		y       = 7,
		width   = 24,
		height  = 22,
		style   = "danger",
		tooltip = "閉じます（右クリックでも閉じられます）",
		onClick = function()
			WindowSetShowing(win, false)
		end,
	})

	MM.CreateDivider(win, win .. "HdrDiv", 34, winW)

	local padX = 12
	local cardW = winW - padX * 2

	-- 1. Package & Author Card (y=42..120)
	UI.CreateCard(win, win .. "AuthorCard", {
		x      = padX,
		y      = 42,
		width  = cardW,
		height = 78,
	})
	local aboutCfg = MM.CreditsConfig or MainMenuWindow.CreditsConfig or {}
	UI.CreateLabel(win, win .. "PkgTitle", {
		text      = string.format(
			"%s  %s  (Build %s)",
			aboutCfg.packageName or "UO_Artemis",
			(Artemis and Artemis.Version) and ("v" .. tostring(Artemis.Version)) or (aboutCfg.version or "v1.0.0"),
			(Artemis and Artemis.Build) or aboutCfg.build or "2026.12.25.1120"
		),
		x         = padX + 12,
		y         = 49,
		width     = cardW - 24,
		height    = 22,
		fontScale = 0.96,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})
	UI.CreateLabel(win, win .. "PkgSub", {
		text      = "Ultima Online Enhanced Client Custom UI Package",
		x         = padX + 12,
		y         = 71,
		width     = cardW - 24,
		height    = 18,
		fontScale = 0.76,
		wordWrap  = false,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})
	UI.CreateLabel(win, win .. "AuthorLine", {
		text      = "制作・デザイン・開発 :  koji   （企画・設計・UIデザイン・開発）",
		x         = padX + 12,
		y         = 93,
		width     = cardW - 24,
		height    = 20,
		fontScale = 0.84,
		wordWrap  = false,
		color     = theme.TextPrimary or { r = 241, g = 245, b = 249 },
	})

	-- 2. Discord / note / Twitter (X) Contact Card (y=126..336)
	UI.CreateCard(win, win .. "ContactCard", {
		x      = padX,
		y      = 126,
		width  = cardW,
		height = 210,
	})
	-- 2a. Discord
	UI.CreateLabel(win, win .. "DiscHdr", {
		text      = "■ Discord（公式コミュニティ・バグ報告・質問）",
		x         = padX + 12,
		y         = 133,
		width     = cardW - 148,
		height    = 19,
		fontScale = 0.80,
		wordWrap  = false,
		color     = { r = 138, g = 164, b = 255 },
	})
	UI.CreateButton(win, win .. "BtnDiscChat", {
		text      = "案内をチャット出力",
		x         = padX + cardW - 128,
		y         = 132,
		width     = 118,
		height    = 22,
		fontScale = 0.74,
		style     = "primary",
		noStripe  = true,
		tooltip   = "Discord コミュニティの招待URL案内をチャットログへ出力します（入力欄からも Ctrl+C でコピー可能）",
		onClick   = function() MM.OutputContactInfo("discord") end,
	})
	UI.CreateLabel(win, win .. "DiscVal", {
		text      = "UO_Artemis Official Discord   |   https://discord.gg/9eWT9d6BaD",
		x         = padX + 16,
		y         = 154,
		width     = cardW - 28,
		height    = 18,
		fontScale = 0.78,
		wordWrap  = false,
		color     = theme.TextPrimary or { r = 241, g = 245, b = 249 },
	})
	UI.CreateLabel(win, win .. "DiscDesc", {
		text      = "アップデート情報・不具合報告・使い方の相談はこちら",
		x         = padX + 16,
		y         = 173,
		width     = cardW - 28,
		height    = 18,
		fontScale = 0.73,
		wordWrap  = false,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})

	UI.CreateDivider(win, win .. "ContactDiv0", {
		x      = padX + 10,
		y      = 196,
		width  = cardW - 20,
		height = 1,
	})

	-- 2b. note / Support
	UI.CreateLabel(win, win .. "NoteHdr", {
		text      = "■ note / 開発支援（導入ガイド・応援サポート）",
		x         = padX + 12,
		y         = 202,
		width     = cardW - 148,
		height    = 19,
		fontScale = 0.80,
		wordWrap  = false,
		color     = { r = 125, g = 211, b = 252 },
	})
	UI.CreateButton(win, win .. "BtnNoteChat", {
		text      = "案内をチャット出力",
		x         = padX + cardW - 128,
		y         = 201,
		width     = 118,
		height    = 22,
		fontScale = 0.74,
		style     = "default",
		noStripe  = true,
		tooltip   = "note のアカウント・URL案内をチャットログへ出力します（チャット入力欄にもURLが入るため Ctrl+C でコピー可能）",
		onClick   = function() MM.OutputContactInfo("note") end,
	})
	UI.CreateLabel(win, win .. "NoteVal", {
		text      = "こーじのUOノート   |   https://note.com/koji_uo",
		x         = padX + 16,
		y         = 223,
		width     = cardW - 28,
		height    = 18,
		fontScale = 0.78,
		wordWrap  = false,
		color     = theme.TextPrimary or { r = 241, g = 245, b = 249 },
	})
	UI.CreateLabel(win, win .. "NoteDesc", {
		text      = "導入手順・更新解説・開発応援（サポート/お布施）はこちら",
		x         = padX + 16,
		y         = 242,
		width     = cardW - 28,
		height    = 18,
		fontScale = 0.73,
		wordWrap  = false,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})

	UI.CreateDivider(win, win .. "ContactDiv", {
		x      = padX + 10,
		y      = 265,
		width  = cardW - 20,
		height = 1,
	})

	-- 2c. Twitter / X
	UI.CreateLabel(win, win .. "TwHdr", {
		text      = "■ Twitter / X（お知らせ・ご要望）",
		x         = padX + 12,
		y         = 271,
		width     = cardW - 148,
		height    = 19,
		fontScale = 0.80,
		wordWrap  = false,
		color     = { r = 125, g = 211, b = 252 },
	})
	UI.CreateButton(win, win .. "BtnTwChat", {
		text      = "案内をチャット出力",
		x         = padX + cardW - 128,
		y         = 270,
		width     = 118,
		height    = 22,
		fontScale = 0.74,
		style     = "default",
		noStripe  = true,
		tooltip   = "Twitter / X のアカウント・URL案内をチャットログへ出力します（チャット入力欄にもURLが入るため Ctrl+C でコピー可能）",
		onClick   = function() MM.OutputContactInfo("twitter") end,
	})
	UI.CreateLabel(win, win .. "TwVal", {
		text      = "@uo_koji   |   https://x.com/uo_koji",
		x         = padX + 16,
		y         = 292,
		width     = cardW - 28,
		height    = 18,
		fontScale = 0.78,
		wordWrap  = false,
		color     = theme.TextPrimary or { r = 241, g = 245, b = 249 },
	})
	UI.CreateLabel(win, win .. "TwDesc", {
		text      = "更新告知やフィードバック・ご要望の受付はこちら",
		x         = padX + 16,
		y         = 311,
		width     = cardW - 28,
		height    = 18,
		fontScale = 0.73,
		wordWrap  = false,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})

	-- 3. Special Thanks Card (y=342..422)
	UI.CreateCard(win, win .. "ThanksCard", {
		x      = padX,
		y      = 342,
		width  = cardW,
		height = 80,
	})
	UI.CreateLabel(win, win .. "ThanksHdr", {
		text      = "■ Special Thanks （謝辞）",
		x         = padX + 12,
		y         = 348,
		width     = cardW - 24,
		height    = 19,
		fontScale = 0.80,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})
	UI.CreateLabel(win, win .. "ThanksBody", {
		text      = "",
		x         = padX + 14,
		y         = 369,
		width     = cardW - 28,
		height    = 48,
		fontScale = 0.74,
		wordWrap  = true,
		color     = theme.TextPrimary or { r = 241, g = 245, b = 249 },
	})

	-- 4. Copyright & Disclaimer Card (y=428..498)
	UI.CreateCard(win, win .. "CopyCard", {
		x      = padX,
		y      = 428,
		width  = cardW,
		height = 70,
	})
	UI.CreateLabel(win, win .. "CopyHdr", {
		text      = "■ 権利表記・免責事項",
		x         = padX + 12,
		y         = 433,
		width     = cardW - 24,
		height    = 18,
		fontScale = 0.76,
		wordWrap  = false,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})
	UI.CreateLabel(win, win .. "CopyBody", {
		text      = "",
		x         = padX + 12,
		y         = 452,
		width     = cardW - 24,
		height    = 42,
		fontScale = 0.71,
		wordWrap  = true,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})

	-- Bottom Status, Support & Close Buttons (y=504..542)
	UI.CreateLabel(win, win .. "StatusLbl", {
		text      = "※ ボタン押下でチャット欄へURLを出力（入力欄からコピー可）",
		x         = padX + 2,
		y         = 505,
		width     = cardW - 224,
		height    = 32,
		fontScale = 0.70,
		wordWrap  = true,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})
	UI.CreateButton(win, win .. "BtnSupport", {
		text      = "開発を応援する",
		x         = winW - padX - 216,
		y         = 511,
		width     = 118,
		height    = 26,
		fontScale = 0.78,
		style     = "primary",
		noStripe  = true,
		tooltip   = "開発支援（OFUSE / Ko-fi / note）のURLをチャット欄へ出力します",
		onClick   = function()
			MM.OutputContactInfo("support")
		end,
	})
	UI.CreateButton(win, win .. "BtnOkClose", {
		text      = "閉じる",
		x         = winW - padX - 92,
		y         = 511,
		width     = 92,
		height    = 26,
		fontScale = 0.80,
		style     = "default",
		noStripe  = true,
		tooltip   = "クレジット画面を閉じます",
		onClick   = function()
			WindowSetShowing(win, false)
		end,
	})

	MM.RefreshAboutWindow()
	return true
end

function MM.ToggleAboutWindow()
	local win = MM.AboutWindowName
	if not DoesWindowNameExist(win) then
		MM.EnsureAboutWindowBuilt()
	end
	if not DoesWindowNameExist(win) then return end
	local nextShow = not WindowGetShowing(win)
	if nextShow then
		MM.RefreshAboutWindow()
		WindowSetShowing(win, true)
		if WindowSetLayer and Window and Window.Layers then
			pcall(WindowSetLayer, win, Window.Layers.POPUP)
			pcall(WindowSetLayer, win, Window.Layers.OVERLAY)
		end
	else
		WindowSetShowing(win, false)
	end
end

MainMenuWindow.OnOpenAbout = MM.ToggleAboutWindow

MainMenuWindow.Initialize = MM.Initialize
MainMenuWindow.Shutdown   = function() end
