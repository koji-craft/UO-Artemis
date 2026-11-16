----------------------------------------------------------------
-- Artemis Main Menu Window (ESC Key Menu)
-- File: Modules/MainMenu.lua
--
-- Built 100% in Lua via Artemis.UI (Zero XML!).
-- Provides the "MainMenuWindow" toggled by the Escape key
-- (Actions.ToggleMainMenu), matching all 9 original Default UI
-- menu functions in a modern dark-themed layout with safe
-- 2-step Exit Game confirmation.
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
	elseif Artemis.ControlBar and Artemis.ControlBar.ToggleViewportPanel then
		Artemis.ControlBar.ToggleViewportPanel()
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

function MainMenuWindow.OnExitGame()
	local now = (Interface and Interface.TimeSinceLogin) or 0
	if not MM.ExitConfirmPending or now > MM.ExitConfirmExpireTime then
		MM.ExitConfirmPending = true
		MM.ExitConfirmExpireTime = now + 4.0
		local btnExit = MM.WindowName .. "BtnExitGame"
		if DoesWindowNameExist(btnExit) and Artemis.UI and Artemis.UI.SetButtonStyle then
			Artemis.UI.SetButtonStyle(btnExit, "warning", "本当に終了しますか？")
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
	local btnExit = MM.WindowName .. "BtnExitGame"
	if DoesWindowNameExist(btnExit) and Artemis.UI and Artemis.UI.SetButtonStyle then
		Artemis.UI.SetButtonStyle(btnExit, "danger", "ゲーム終了")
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
	Artemis.UI.SetText(win .. "Title", "メインメニュー")
	for _, item in ipairs(MM.MenuItems) do
		if item.id then
			local impl = true
			if type(item.isImplemented) == "function" then
				impl = (item.isImplemented() == true)
			elseif item.isImplemented ~= nil then
				impl = (item.isImplemented == true)
			elseif item.strikethrough == true or item.unimplemented == true then
				impl = false
			end
			Artemis.UI.SetButtonStyle(win .. item.id, item.style or "default", item.text)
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
		-- Re-attaching POPUP -> OVERLAY moves MainMenuWindow to the end (frontmost Z-order)
		-- of OVERLAY, guaranteeing it renders above all default/secondary/popup/overlay gumps.
		pcall(WindowSetLayer, win, Window.Layers.POPUP)
		pcall(WindowSetLayer, win, Window.Layers.OVERLAY)

		-- Keep hover tooltips & context menus above MainMenuWindow itself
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
			x      = 14,
			y      = yPos,
			width  = width - 28,
			height = 1,
			color  = { r = 64, g = 84, b = 116, a = 0.85 },
		})
	end
end

function MM.Initialize()
	if Actions then
		Actions.ToggleMainMenu = MM.Toggle
	end
	-- UOSA.exe C++ toggles "MainMenuWindow" directly by window name on ESC key press,
	-- so MainMenuWindow must exist in C++ WindowManager at startup (hidden until ESC).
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
	local winW = 224
	local winH = 426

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
		x         = 14,
		y         = 10,
		width     = 160,
		height    = 22,
		fontScale = 0.86,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	UI.CreateButton(win, win .. "BtnClose", {
		text    = "X",
		x       = winW - 36,
		y       = 7,
		width   = 24,
		height  = 22,
		style   = "danger",
		tooltip = "メニューを閉じます (Esc / 右クリック)",
		onClick = function()
			MainMenuWindow.HideMenu()
		end,
	})

	MM.CreateDivider(win, win .. "HeaderDiv", 34, winW)

	local btnW = winW - 28
	local btnH = 30
	local curY = 44
	local gapY = 36

	MM.MenuItems = {
		-- Section 1: Settings & Customization
		{
			id            = "BtnUserSettings",
			text          = "ユーザー設定",
			style         = "primary",
			tooltip       = "統合設定メニューを開閉します",
			isImplemented = function()
				return (Artemis.SettingsMenu ~= nil) or DoesWindowNameExist("SettingsWindow")
			end,
			onClick       = MainMenuWindow.OnOpenUserSettings,
		},
		{
			id            = "BtnMacros",
			text          = "マクロ",
			style         = "default",
			tooltip       = "マクロ一覧・編集画面を開閉します",
			isImplemented = true,
			onClick       = MainMenuWindow.OnOpenMacros,
		},
		{
			id            = "BtnActions",
			text          = "アクション",
			style         = "default",
			tooltip       = "アクション一覧画面を開閉します",
			isImplemented = true,
			onClick       = MainMenuWindow.OnOpenActions,
		},
		{
			id            = "BtnAgents",
			text          = "エージェント",
			style         = "primary",
			tooltip       = "整理・補充・自動売買・装備セット・地面回収の統合エージェント管理画面を開閉します",
			isImplemented = function()
				return (Artemis and Artemis.Agents ~= nil) or DoesWindowNameExist("OrganizerWindow")
			end,
			onClick       = MainMenuWindow.OnToggleAgentsSettings,
		},
		{ divider = "DivStore" },

		-- Section 2: Store & Help
		{
			id            = "BtnUOStore",
			text          = "ウルティマ ストア",
			style         = "default",
			tooltip       = "ウルティマ ストアを開きます",
			isImplemented = true,
			onClick       = MainMenuWindow.OnOpenUOStore,
		},
		{
			id            = "BtnHelp",
			text          = "ヘルプ",
			style         = "default",
			tooltip       = "ゲーム内ヘルプメニューを開きます",
			isImplemented = true,
			onClick       = MainMenuWindow.OnOpenHelp,
		},
		{
			id            = "BtnBugReport",
			text          = "バグレポート",
			style         = "default",
			tooltip       = "バグ報告・サポート画面を開きます",
			isImplemented = function()
				return DoesWindowNameExist("BugReportWindow")
			end,
			onClick       = MainMenuWindow.OnOpenBugReportItem,
		},
		{ divider = "DivSystem" },

		-- Section 3: System & Session
		{
			id            = "BtnReloadUI",
			text          = "UIリロード",
			style         = "warning",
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
			style         = "danger",
			tooltip       = "スマートログアウト（キャラ変更 / シャード変更 / アカウント切替を選択）",
			isImplemented = true,
			onClick       = MainMenuWindow.OnLogOut,
		},
		{
			id            = "BtnExitGame",
			text          = "ゲーム終了",
			style         = "danger",
			tooltip       = "クライアントを終了します（誤操作防止のため2回クリックで確定）",
			isImplemented = true,
			onClick       = MainMenuWindow.OnExitGame,
		},
	}

	for _, item in ipairs(MM.MenuItems) do
		if item.divider then
			MM.CreateDivider(win, win .. item.divider, curY + 2, winW)
			curY = curY + 12
		else
			local impl = true
			if type(item.isImplemented) == "function" then
				impl = (item.isImplemented() == true)
			elseif item.isImplemented ~= nil then
				impl = (item.isImplemented == true)
			end
			UI.CreateButton(win, win .. item.id, {
				text          = item.text,
				x             = 14,
				y             = curY,
				width         = btnW,
				height        = btnH,
				style         = item.style or "default",
				tooltip       = item.tooltip,
				strikethrough = not impl,
				onClick       = item.onClick,
			})
			curY = curY + gapY
		end
	end

	-- Adjust window height tightly to content
	winH = curY + 8
	WindowSetDimensions(win, winW, winH)
	MM.RefreshMenuStates()
	return true
end

MainMenuWindow.Initialize = MM.Initialize
MainMenuWindow.Shutdown   = function() end
