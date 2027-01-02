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
SM.WIN_W = 924
SM.WIN_H = 564
SM.SCALE_CHOICES = { 0.60, 0.70, 0.80, 0.90, 1.00 }
SM.DEFAULT_SCALE = 1.00
SM._CachedScale  = nil
SM.ActiveRailId     = "ui"
SM.ActiveCategoryId = "Appearance"
SM.ActiveSubTabs = {
	Appearance      = "theme",
	BarBagRestore   = "controlbar",
	Party           = "pt_sync",
	OverheadFxView  = "overhead",
	ScreenOverlayFX = "vignette",
	UOKeybindings   = "combat",
}
SM.OverheadTargetGroup = "self"
SM.MAX_SUBTABS       = 5
SM.MAX_ROWS          = 10
SM.MAX_CHOICES       = 10
SM.MAX_PAGE_PILLS    = 5
SM.MAX_SIDE_CATS     = 14
SM.MAX_ADDON_CATS    = 4
SM.SIDE_CATS_PER_PAGE = 12
SM.RailSidePages     = SM.RailSidePages or {}
SM._SkillRegSeq      = SM._SkillRegSeq or 0
SM.ActivePages = SM.ActivePages or {}
SM._CurrentPageKey = "Appearance:theme"
SM._CurrentPage = 1
SM._CurrentTotalPages = 1

SM.Rails = {
	{
		id      = "ui",
		icon    = "ui_icon_rail_ui",
		label   = "UI",
		enLabel = "UI",
		title   = "Artemis UI",
		enTitle = "Artemis UI",
		footer  = "UI設定 (6カテゴリ)",
		enFooter= "UI Core (6 Cats)",
		accent  = { r = 56, g = 189, b = 248 },
		tooltip = "【UI (厳選6カテゴリ)】\n外観・バー/バッグ/表示復元・パーティ・頭上/エフェクト/視点・画面演出/ビネット・ツールチップを設定します。",
		enTip   = "[UI (6 Categories)]\nThemes/Layout, Bar/Bag/Restore, Party, Overhead/FX/Camera, Screen FX/Weather, and Tooltips.",
	},
	{
		id      = "skills",
		icon    = "ui_icon_rail_skill",
		label   = "スキル",
		enLabel = "Skills",
		title   = "スキル別設定",
		enTitle = "Skill Settings",
		footer  = "スキル別設定",
		enFooter= "Skill Settings",
		accent  = { r = 52, g = 211, b = 153 },
		tooltip = "【スキル別設定】\n動物学(ロア・育成)・探知(DH)・武士道(Bushido)・地図/発掘(掘り印)など、UOスキル単位の専用設定を管理します。",
		enTip   = "[Skill Settings]\nManage per-skill settings: Animal Lore, Detecting Hidden, Bushido, Cartography/Digging, and future skills.",
	},
	{
		id      = "uo",
		icon    = "ui_icon_rail_uo",
		label   = "UO",
		enLabel = "UO",
		title   = "UO 本体設定",
		enTitle = "UO Engine",
		footer  = "UO標準設定 (5カテゴリ)",
		enFooter= "UO Standard (5 Cats)",
		accent  = { r = 148, g = 163, b = 184 },
		tooltip = "【UO 本体設定】\nグラフィック・サウンド・操作／安全／再接続・UO本体キー割り当て・言語（UO本体）を設定します。",
		enTip   = "[UO Engine Settings]\nConfigure Graphics, Sound, Controls/Safety/Reconnect, UO System Keybindings, and Client Language.",
	},
	{
		id             = "back_menu",
		icon           = "ui_icon_rail_tools",
		label          = "←メニュー",
		enLabel        = "Menu",
		title          = "メインメニューへ戻る",
		enTitle        = "Return to Main Menu",
		footer         = "1クリックでESCメニューへ",
		enFooter       = "1-Click to ESC Menu",
		accent         = { r = 45, g = 212, b = 191 },
		bottom         = true,
		isDirectAction = true,
		tooltip        = "【← メインメニューへ戻る】\n設定画面を閉じて ESC メインメニュー（各種ツール起動ランチャー）へ1クリックで戻ります。",
		enTip          = "[<- Return to Main Menu]\nClose User Settings and return to the ESC Main Menu launcher in 1 click.",
	},
}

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
	if (Artemis and Artemis.ClampToScreen == true) and SystemData and SystemData.screenResolution then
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

-- BUG-339: Official Default UI 57-entry System Keybindings table & live UpdateKeyBindings()
-- Enables SettingsMenu UOKeybindings UI AND fixes HotbarSystem BINDTYPE_SETTINGS conflict display/unbind.
SettingsWindow.Keybindings = {
	[1]  = { name = "MoveUp",                tid = 1077791, type = "FORWARD" },
	[2]  = { name = "MoveDown",              tid = 1077792, type = "BACKWARD" },
	[3]  = { name = "MoveLeft",              tid = 1077793, type = "LEFT" },
	[4]  = { name = "MoveRight",             tid = 1077794, type = "RIGHT" },

	[5]  = { name = "AttackMode",            tid = 1077813, type = "MELEE_ATTACK" },
	[6]  = { name = "PrimaryAttack",         tid = 1079153, type = "USE_PRIMARY_ATTACK" },
	[7]  = { name = "SecondaryAttack",       tid = 1079154, type = "USE_SECONDARY_ATTACK" },

	[8]  = { name = "NextGroupTarget",       tid = 1079155, type = "NEXT_GROUP_TARGET" },
	[9]  = { name = "NextEnemy",             tid = 1077807, type = "NEXT_ENEMY_TARGET" },
	[10] = { name = "NextFriend",            tid = 1077809, type = "NEXT_FRIENDLY_TARGET" },
	[11] = { name = "NextFollower",          tid = 1112417, type = "NEXT_FOLLOWER_TARGET" },
	[12] = { name = "NextObject",            tid = 1112424, type = "NEXT_OBJECT_TARGET" },
	[13] = { name = "NextTarget",            tid = 1094822, type = "NEXT_TARGET" },

	[14] = { name = "PreviousGroupTarget",   tid = 1112425, type = "PREVIOUS_GROUP_TARGET" },
	[15] = { name = "PreviousEnemy",         tid = 1112426, type = "PREVIOUS_ENEMY_TARGET" },
	[16] = { name = "PreviousFriend",        tid = 1112427, type = "PREVIOUS_FRIENDLY_TARGET" },
	[17] = { name = "PreviousFollower",      tid = 1112428, type = "PREVIOUS_FOLLOWER_TARGET" },
	[18] = { name = "PreviousObject",        tid = 1112429, type = "PREVIOUS_OBJECT_TARGET" },
	[19] = { name = "PreviousTarget",        tid = 1112430, type = "PREVIOUS_TARGET" },

	[20] = { name = "NearestGroup",          tid = 1112418, type = "NEAREST_GROUP_TARGET" },
	[21] = { name = "NearestEnemy",          tid = 1077811, type = "NEAREST_ENEMY_TARGET" },
	[22] = { name = "NearestFriend",         tid = 1077812, type = "NEAREST_FRIENDLY_TARGET" },
	[23] = { name = "NearestFollower",       tid = 1112419, type = "NEAREST_FOLLOWER_TARGET" },
	[24] = { name = "NearestObject",         tid = 1112423, type = "NEAREST_OBJECT_TARGET" },
	[25] = { name = "NearestTarget",         tid = 1094823, type = "NEAREST_TARGET" },

	[26] = { name = "TargetSelf",            tid = 1077801, type = "TARGET_SELF" },
	[27] = { name = "TargetG1",              tid = 1077802, type = "TARGET_GROUP_MEMBER_1" },
	[28] = { name = "TargetG2",              tid = 1077803, type = "TARGET_GROUP_MEMBER_2" },
	[29] = { name = "TargetG3",              tid = 1077804, type = "TARGET_GROUP_MEMBER_3" },
	[30] = { name = "TargetG4",              tid = 1077805, type = "TARGET_GROUP_MEMBER_4" },
	[31] = { name = "TargetG5",              tid = 1077806, type = "TARGET_GROUP_MEMBER_5" },
	[32] = { name = "TargetG6",              tid = 1079147, type = "TARGET_GROUP_MEMBER_6" },
	[33] = { name = "TargetG7",              tid = 1079148, type = "TARGET_GROUP_MEMBER_7" },
	[34] = { name = "TargetG8",              tid = 1079149, type = "TARGET_GROUP_MEMBER_8" },
	[35] = { name = "TargetG9",              tid = 1079150, type = "TARGET_GROUP_MEMBER_9" },

	[36] = { name = "CursorTargetCurrent",   tid = 1115345, type = "CURSOR_TARGET_CURRENT" },
	[37] = { name = "CursorTargetLast",      tid = 1115346, type = "CURSOR_TARGET_LAST" },
	[38] = { name = "CursorTargetSelf",      tid = 1115347, type = "CURSOR_TARGET_SELF" },
	[39] = { name = "CycleLastCursorTarget", tid = 1115348, type = "CYCLE_LAST_CURSOR_TARGET" },
	[40] = { name = "ClearTargetQueue",      tid = 1115349, type = "CLEAR_TARGET_QUEUE" },

	[41] = { name = "CharacterWin",          tid = 1077795, type = "PAPERDOLL_CHARACTER_WINDOW" },
	[42] = { name = "BackpackWin",           tid = 1077796, type = "BACKPACK_WINDOW" },
	[43] = { name = "SkillsWin",             tid = 1078992, type = "SKILLS_WINDOW" },
	[44] = { name = "ToggleMap",             tid = 1078993, type = "WORLD_MAP_WINDOW" },
	[45] = { name = "QuestLogWin",           tid = 1077799, type = "QUEST_LOG_WINDOW" },

	[46] = { name = "ToggleAlwaysRun",       tid = 1113150, type = "TOGGLE_ALWAYS_RUN" },

	[47] = { name = "ZoomIn",                tid = 1079288, type = "ZOOM_IN" },
	[48] = { name = "ZoomOut",               tid = 1079289, type = "ZOOM_OUT" },
	[49] = { name = "ZoomReset",             tid = 1079290, type = "ZOOM_RESET" },

	[50] = { name = "Screenshot",            tid = 1079819, type = "SCREENSHOT" },
	[51] = { name = "ToggleInterface",       tid = 1079817, type = "TOGGLE_UI" },
	[52] = { name = "ReloadInterface",       tid = 1079820, type = "RELOAD_UI" },
	[53] = { name = "ToggleCoT",             tid = 1079818, type = "TOGGLE_CIRCLE_OF_TRANSPARENCY" },
	[54] = { name = "CycleChatForward",      tid = 1115574, type = "CYCLE_CHAT_FORWARD" },
	[55] = { name = "CycleChatBackward",     tid = 1115575, type = "CYCLE_CHAT_BACKWARD" },

	[56] = { name = "QuitGame",              tid = 1114308, type = "QUIT_GAME" },
	[57] = { name = "LogOut",                tid = 1115334, type = "LOG_OUT" },
}
SettingsWindow.NON_LEGACY_BINDING_MIN = 8
SettingsWindow.NON_LEGACY_BINDING_MAX = 36

function SettingsWindow.UpdateKeyBindings()
	local kb = SystemData and SystemData.Settings and SystemData.Settings.Keybindings
	if type(kb) == "table" and type(SettingsWindow.Keybindings) == "table" then
		for idx = 1, #SettingsWindow.Keybindings do
			local entry = SettingsWindow.Keybindings[idx]
			if entry and entry.type ~= nil and entry.newValue ~= nil then
				kb[entry.type] = entry.newValue
				entry.newValue = nil
			end
		end
	end
	if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.KEYBINDINGS_UPDATED then
		pcall(BroadcastEvent, SystemData.Events.KEYBINDINGS_UPDATED)
	end
	if DoesWindowNameExist(SM.WindowName) and WindowGetShowing(SM.WindowName) and SM.RefreshUI then
		SM.RefreshUI()
	end
end

-- BUG-339: UO System Keybindings Editor Helpers
SM._RecordingKeyIndex = nil
SM._PendingKeyConflict = nil
SM.UO_KEYBIND_SUBTAB_INDICES = {
	combat       = { 5, 6, 7, 46, 1, 2, 3, 4 },
	windows      = { 41, 42, 43, 44, 45, 50, 51, 52, 53, 47, 48, 49, 54, 55, 56, 57 },
	target_cycle = { 9, 10, 8, 11, 12, 13, 21, 22, 20, 23, 24, 25, 15, 16, 14, 17, 18, 19 },
	target_party = { 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40 },
}
SM.UO_KEYBIND_EXTRA_CLEAR_TYPES = {
	"FORWARD_TURN",
	"BACKWARD_TURN",
	"LEFT_TURN",
	"RIGHT_TURN",
}

local function KeyWToUtf8(wstr)
	if not wstr or wstr == L"" then return "" end
	if type(wstr) == "string" then return wstr end
	if Artemis and Artemis.S then
		return Artemis.S(wstr)
	end
	if WStringToString then
		return WStringToString(wstr) or ""
	end
	return ""
end

local function KeyUtf8ToW(str)
	if Artemis and Artemis.W then
		return Artemis.W(str)
	end
	return StringToWString(tostring(str or ""))
end

local function IsSettingsEn()
	return (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
end

local function NotifyKeybindSystem(msgUtf8)
	if WindowUtils and WindowUtils.ChatPrint and SystemData and SystemData.ChatLogFilters then
		pcall(WindowUtils.ChatPrint, KeyUtf8ToW("[Artemis] " .. tostring(msgUtf8 or "")), SystemData.ChatLogFilters.SYSTEM)
	end
end

function SM.GetSystemKeybindLabel(keyIndex)
	local entry = SettingsWindow.Keybindings and SettingsWindow.Keybindings[keyIndex]
	if not entry then return "" end
	if entry.tid and GetStringFromTid then
		local okT, ws = pcall(GetStringFromTid, entry.tid)
		if okT and ws and ws ~= L"" then
			local s = KeyWToUtf8(ws)
			s = string.gsub(s, "[\r\n]+", " ")
			s = string.gsub(s, "^%s*(.-)%s*$", "%1")
			if s ~= "" then
				return s
			end
		end
	end
	return tostring(entry.name or ("Key #" .. tostring(keyIndex)))
end

function SM.CountAssignedSystemKeybindings()
	local kb = SystemData and SystemData.Settings and SystemData.Settings.Keybindings
	local total = #(SettingsWindow.Keybindings or {})
	local assigned = 0
	if type(kb) == "table" then
		for idx = 1, total do
			local entry = SettingsWindow.Keybindings[idx]
			local val = entry and entry.type and kb[entry.type]
			if val and val ~= L"" then
				assigned = assigned + 1
			end
		end
	end
	return assigned, total
end

function SM.CancelSystemKeybindRecord(silent)
	local wasRecording = (SM._RecordingKeyIndex ~= nil)
	SM._RecordingKeyIndex = nil
	local win = SM.WindowName
	if DoesWindowNameExist(win) and SystemData and SystemData.Events then
		pcall(WindowUnregisterEventHandler, win, SystemData.Events.INTERFACE_KEY_RECORDED)
		pcall(WindowUnregisterEventHandler, win, SystemData.Events.INTERFACE_KEY_CANCEL_RECORD)
	end
	if SystemData then
		SystemData.IsRecordingSettings = false
	end
	if wasRecording and silent and BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.INTERFACE_KEY_CANCEL_RECORD then
		pcall(BroadcastEvent, SystemData.Events.INTERFACE_KEY_CANCEL_RECORD)
	end
	if wasRecording and not silent then
		NotifyKeybindSystem(IsSettingsEn() and "Keybinding change cancelled." or "キー割り当ての変更をキャンセルしました。")
	end
end

function SM.StartSystemKeybindRecord(keyIndex)
	if not keyIndex or not SettingsWindow.Keybindings[keyIndex] then
		return
	end
	if SM._RecordingKeyIndex == keyIndex then
		SM.CancelSystemKeybindRecord(false)
		SM.RefreshUI()
		return
	end
	if SM._RecordingKeyIndex ~= nil then
		SM.CancelSystemKeybindRecord(true)
	end
	local win = SM.WindowName
	if not DoesWindowNameExist(win) or not SystemData or not SystemData.Events then
		return
	end
	SM._RecordingKeyIndex = keyIndex
	pcall(WindowUnregisterEventHandler, win, SystemData.Events.INTERFACE_KEY_RECORDED)
	pcall(WindowUnregisterEventHandler, win, SystemData.Events.INTERFACE_KEY_CANCEL_RECORD)
	WindowRegisterEventHandler(win, SystemData.Events.INTERFACE_KEY_RECORDED, "Artemis.SettingsMenu.OnSystemKeyRecorded")
	WindowRegisterEventHandler(win, SystemData.Events.INTERFACE_KEY_CANCEL_RECORD, "Artemis.SettingsMenu.OnSystemKeyCancelRecord")
	SystemData.IsRecordingSettings = true
	BroadcastEvent(SystemData.Events.INTERFACE_RECORD_KEY)
	local lbl = SM.GetSystemKeybindLabel(keyIndex)
	NotifyKeybindSystem(
		IsSettingsEn()
			and string.format("Press a new key for [%s] (ESC to cancel).", lbl)
			or string.format("『%s』に割り当てるキーを押してください（ESCでキャンセル）。", lbl)
	)
	SM.RefreshUI()
end

local function FindSystemKeyConflict(targetKeyIndex, recKeyW)
	if not recKeyW or recKeyW == L"" then
		return nil, nil, nil
	end
	local bindTypes = (SystemData and SystemData.BindType) or {}
	local cType = SystemData and SystemData.BindingConflictType
	if cType ~= nil and bindTypes.BINDTYPE_NONE ~= nil and cType ~= bindTypes.BINDTYPE_NONE then
		local cBar  = SystemData.BindingConflictHotbarId or 0
		local cSlot = SystemData.BindingConflictItemIndex or 0
		if not (cType == bindTypes.BINDTYPE_SETTINGS and cSlot == targetKeyIndex) then
			return cBar, cSlot, cType
		end
	end
	-- Fallback Lua scan across UO System Keybindings, Hotbars, and Macros
	local kb = SystemData and SystemData.Settings and SystemData.Settings.Keybindings
	if type(kb) == "table" and bindTypes.BINDTYPE_SETTINGS ~= nil then
		for idx = 1, #SettingsWindow.Keybindings do
			if idx ~= targetKeyIndex then
				local e = SettingsWindow.Keybindings[idx]
				if e and e.type and kb[e.type] == recKeyW then
					return 0, idx, bindTypes.BINDTYPE_SETTINGS
				end
			end
		end
	end
	if SystemData and SystemData.Hotbar and type(SystemData.Hotbar.HotbarIds) == "table" and bindTypes.BINDTYPE_HOTBAR ~= nil then
		for _, hbId in ipairs(SystemData.Hotbar.HotbarIds) do
			local hb = SystemData.Hotbar[hbId]
			if hb and type(hb.Bindings) == "table" then
				for slot = 1, 12 do
					if hb.Bindings[slot] == recKeyW then
						return hbId, slot, bindTypes.BINDTYPE_HOTBAR
					end
				end
			end
		end
	end
	local mBarId = SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID
	if mBarId and MacroSystemGetNumMacros and UserActionMacroGetBinding and bindTypes.BINDTYPE_MACRO ~= nil then
		local numM = tonumber(MacroSystemGetNumMacros()) or 0
		for mIdx = 1, numM do
			local okB, mKey = pcall(UserActionMacroGetBinding, mBarId, mIdx)
			if okB and mKey == recKeyW then
				return mBarId, mIdx, bindTypes.BINDTYPE_MACRO
			end
		end
	end
	return nil, nil, nil
end

function SM.OnSystemKeyCancelRecord()
	SM.CancelSystemKeybindRecord(false)
	SM.RefreshUI()
end

function SM.OnSystemKeyRecorded()
	local keyIndex = SM._RecordingKeyIndex
	SM.CancelSystemKeybindRecord(true)
	if not keyIndex or not SettingsWindow.Keybindings[keyIndex] then
		SM.RefreshUI()
		return
	end
	local entry    = SettingsWindow.Keybindings[keyIndex]
	local recKey   = (SystemData and SystemData.RecordedKey) or L""
	local shortKey = (SystemData and SystemData.RecordedKeySmallDisplay) or recKey
	if recKey == L"" then
		SM.RefreshUI()
		return
	end

	local keyDisp = KeyWToUtf8(recKey)
	local actLbl  = SM.GetSystemKeybindLabel(keyIndex)
	local cBar, cSlot, cType = FindSystemKeyConflict(keyIndex, recKey)

	if cType ~= nil and HotbarSystem and HotbarSystem.ReplaceKey then
		local conflictOwner = ""
		if HotbarSystem.GetKeyName then
			local okN, owW = pcall(HotbarSystem.GetKeyName, cBar, cSlot, cType)
			if okN and owW and owW ~= L"" then
				conflictOwner = KeyWToUtf8(owW)
			end
		end
		if conflictOwner == "" then
			conflictOwner = IsSettingsEn() and "Another binding" or "別のキー割り当て"
		end
		SM._PendingKeyConflict = {
			cBar     = cBar,
			cSlot    = cSlot,
			cType    = cType,
			keyIndex = keyIndex,
			key      = recKey,
			shortKey = shortKey,
			keyDisp  = keyDisp,
			actLbl   = actLbl,
		}
		local doReplace = function()
			local pc = SM._PendingKeyConflict
			SM._PendingKeyConflict = nil
			if pc then
				HotbarSystem.ReplaceKey(
					pc.cBar, pc.cSlot, pc.cType,
					0, pc.keyIndex, SystemData.BindType.BINDTYPE_SETTINGS,
					pc.key, pc.shortKey
				)
				NotifyKeybindSystem(
					IsSettingsEn()
						and string.format("Bound [%s] to [%s] (previous binding cleared).", pc.keyDisp, pc.actLbl)
						or string.format("『%s』へキー［%s］を上書き割り当てしました。", pc.actLbl, pc.keyDisp)
				)
				SM.RefreshUI()
			end
		end
		if DialogManager and DialogManager.MakeTwoButtonDialog then
			local isEn = IsSettingsEn()
			local bodyStr = isEn
				and string.format("Key [%s] is already bound to:\n\n%s\n\nOverwrite and assign it to [%s]?", keyDisp, conflictOwner, actLbl)
				or string.format("キー［%s］はすでに以下に割り当てられています:\n\n%s\n\n既存の割り当てを解除して『%s』へ上書きしますか？", keyDisp, conflictOwner, actLbl)
			local yesW = KeyUtf8ToW(isEn and "Overwrite" or "上書きする")
			local noW  = KeyUtf8ToW(isEn and "Cancel" or "キャンセル")
			local okDlg = pcall(
				DialogManager.MakeTwoButtonDialog,
				KeyUtf8ToW(bodyStr),
				yesW, doReplace,
				noW, function() SM._PendingKeyConflict = nil end,
				nil, nil, false, nil, DialogManager.TYPE_MODAL
			)
			if not okDlg then
				doReplace()
			end
		else
			doReplace()
		end
		return
	end

	if SystemData and SystemData.Settings and SystemData.Settings.Keybindings and entry.type then
		SystemData.Settings.Keybindings[entry.type] = recKey
		if BroadcastEvent and SystemData.Events and SystemData.Events.KEYBINDINGS_UPDATED then
			pcall(BroadcastEvent, SystemData.Events.KEYBINDINGS_UPDATED)
		end
		NotifyKeybindSystem(
			IsSettingsEn()
				and string.format("Bound [%s] to [%s].", keyDisp, actLbl)
				or string.format("『%s』にキー［%s］を割り当てました。", actLbl, keyDisp)
		)
	end
	SM.RefreshUI()
end

function SM.ClearSingleSystemKeybind(keyIndex)
	SM.CancelSystemKeybindRecord(true)
	local entry = SettingsWindow.Keybindings and SettingsWindow.Keybindings[keyIndex]
	local kb = SystemData and SystemData.Settings and SystemData.Settings.Keybindings
	if not entry or not entry.type or type(kb) ~= "table" then
		return
	end
	if not kb[entry.type] or kb[entry.type] == L"" then
		return
	end
	kb[entry.type] = L""
	if BroadcastEvent and SystemData.Events and SystemData.Events.KEYBINDINGS_UPDATED then
		pcall(BroadcastEvent, SystemData.Events.KEYBINDINGS_UPDATED)
	end
	local lbl = SM.GetSystemKeybindLabel(keyIndex)
	NotifyKeybindSystem(
		IsSettingsEn()
			and string.format("Cleared keybinding for [%s].", lbl)
			or string.format("『%s』のキー割り当てを解除しました。", lbl)
	)
	SM.RefreshUI()
end

function SM.ClearAllSystemKeybindings()
	SM.CancelSystemKeybindRecord(true)
	local kb = SystemData and SystemData.Settings and SystemData.Settings.Keybindings
	if type(kb) ~= "table" then return end
	for idx = 1, #SettingsWindow.Keybindings do
		local entry = SettingsWindow.Keybindings[idx]
		if entry and entry.type then
			kb[entry.type] = L""
			entry.newValue = nil
		end
	end
	for _, extraType in ipairs(SM.UO_KEYBIND_EXTRA_CLEAR_TYPES) do
		if kb[extraType] ~= nil then
			kb[extraType] = L""
		end
	end
	if BroadcastEvent and SystemData.Events and SystemData.Events.KEYBINDINGS_UPDATED then
		pcall(BroadcastEvent, SystemData.Events.KEYBINDINGS_UPDATED)
	end
	NotifyKeybindSystem(
		IsSettingsEn()
			and "Cleared all UO system keybindings (Hotbar & Macro bindings preserved)."
			or "UO本体のキー割り当て（57項目＋方向転換）をすべて解除しました（ホットバー・マクロのキー設定は維持）。"
	)
	SM.RefreshUI()
end

function SM.ConfirmClearAllSystemKeybindings()
	SM.CancelSystemKeybindRecord(true)
	if DialogManager and DialogManager.MakeTwoButtonDialog then
		local isEn = IsSettingsEn()
		local bodyStr = isEn
			and "Clear all UO system keybindings (57 actions + turn keys)?\n* Your Hotbar and Macro keybindings will be preserved."
			or "UO 本体のキー割り当て（57項目＋方向転換）をすべて解除しますか？\n※ホットバーやマクロのキー設定は維持されます。"
		local okDlg = pcall(
			DialogManager.MakeTwoButtonDialog,
			KeyUtf8ToW(bodyStr),
			KeyUtf8ToW(isEn and "Clear All" or "一括クリア"),
			function() SM.ClearAllSystemKeybindings() end,
			KeyUtf8ToW(isEn and "Cancel" or "キャンセル"),
			nil, nil, nil, false, nil, DialogManager.TYPE_MODAL
		)
		if not okDlg then
			SM.ClearAllSystemKeybindings()
		end
	else
		SM.ClearAllSystemKeybindings()
	end
end

function SM.ResetSystemKeybindings(mode)
	SM.CancelSystemKeybindRecord(true)
	if mode == "legacy" then
		if ResetLegacyKeyBinding then pcall(ResetLegacyKeyBinding) end
	else
		if ResetMMOKeyBinding then pcall(ResetMMOKeyBinding) end
	end
	local kb  = SystemData and SystemData.Settings and SystemData.Settings.Keybindings
	local def = SystemData and SystemData.Settings and SystemData.Settings.DefaultKeybindings
	if type(kb) == "table" and type(def) == "table" then
		for idx = 1, #SettingsWindow.Keybindings do
			local entry = SettingsWindow.Keybindings[idx]
			if entry and entry.type and def[entry.type] ~= nil then
				kb[entry.type] = def[entry.type]
				entry.newValue = nil
			end
		end
		for _, extraType in ipairs(SM.UO_KEYBIND_EXTRA_CLEAR_TYPES) do
			if def[extraType] ~= nil then
				kb[extraType] = def[extraType]
			end
		end
	end
	if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.KEYBINDINGS_UPDATED then
		pcall(BroadcastEvent, SystemData.Events.KEYBINDINGS_UPDATED)
	end
	local isEn = IsSettingsEn()
	if mode == "legacy" then
		NotifyKeybindSystem(isEn and "Restored Classic default UO keybindings." or "UO本体のキー割り当てをクラシック既定へ戻しました。")
	else
		NotifyKeybindSystem(isEn and "Restored MMO default UO keybindings." or "UO本体のキー割り当てをMMO既定へ戻しました。")
	end
	SM.RefreshUI()
end

function SM.ConfirmResetSystemKeybindings(mode)
	SM.CancelSystemKeybindRecord(true)
	local isEn = IsSettingsEn()
	if DialogManager and DialogManager.MakeTwoButtonDialog then
		local bodyStr
		if mode == "legacy" then
			bodyStr = isEn
				and "Restore UO system keybindings to Classic defaults?\n* Hotbar and Macro bindings are not cleared."
				or "UO 本体のキー割り当てを『クラシック既定』へ戻しますか？\n※ホットバーやマクロのキー設定は消去されません。"
		else
			bodyStr = isEn
				and "Restore UO system keybindings to MMO defaults?\n* Hotbar and Macro bindings are not cleared."
				or "UO 本体のキー割り当てを『MMO既定』へ戻しますか？\n※ホットバーやマクロのキー設定は消去されません。"
		end
		local okDlg = pcall(
			DialogManager.MakeTwoButtonDialog,
			KeyUtf8ToW(bodyStr),
			KeyUtf8ToW(isEn and "Restore" or "既定へ戻す"),
			function() SM.ResetSystemKeybindings(mode) end,
			KeyUtf8ToW(isEn and "Cancel" or "キャンセル"),
			nil, nil, nil, false, nil, DialogManager.TYPE_MODAL
		)
		if not okDlg then
			SM.ResetSystemKeybindings(mode)
		end
	else
		SM.ResetSystemKeybindings(mode)
	end
end

local function ApplyEngineSettingsChange()
	-- R-01-89: Bypass Login.lua guard wrapper when in-game so volume & settings always flush to UOSA.exe + UserSettings.xml
	if Login and type(Login.org_UserSettingsChanged) == "function" then
		pcall(Login.org_UserSettingsChanged)
	elseif type(UserSettingsChanged) == "function" then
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

-- BUG-613: Official UOSA mouseScrollUpAction / mouseScrollDownAction behaviors (14 standard / 7 legacy targeting)
SM.SCROLL_WHEEL_BEHAVIORS = {
	-- Common 7 (SA Standard & Legacy Targeting)
	{ enumName = "MOUSESCROLL_ZOOM_IN_CAMERA",        fallback = 1,  legacy = true,  ja = "カメラズームイン",       en = "Zoom In Camera" },
	{ enumName = "MOUSESCROLL_ZOOM_OUT_CAMERA",       fallback = 2,  legacy = true,  ja = "カメラズームアウト",     en = "Zoom Out Camera" },
	{ enumName = "MOUSESCROLL_CURSOR_TARGET_LAST",    fallback = 9,  legacy = true,  ja = "ラストターゲット",       en = "Cursor Target Last" },
	{ enumName = "MOUSESCROLL_CURSOR_TARGET_SELF",    fallback = 10, legacy = true,  ja = "自身をターゲット",       en = "Cursor Target Self" },
	{ enumName = "MOUSESCROLL_CYCLE_CURSOR_TARGET",   fallback = 12, legacy = true,  ja = "カーソルターゲット切替", en = "Cycle Cursor Target" },
	{ enumName = "MOUSESCROLL_CLEAR_TARGET_QUEUE",    fallback = 13, legacy = true,  ja = "ターゲットキュー消去",   en = "Clear Target Queue" },
	{ enumName = "MOUSESCROLL_NONE",                  fallback = 14, legacy = true,  ja = "なし（視点固定）",       en = "None (Lock Camera)" },
	-- SA Standard Targeting only (+7)
	{ enumName = "MOUSESCROLL_TARGET_NEXT_FRIENDLY",  fallback = 3,  legacy = false, ja = "次の味方をターゲット",   en = "Target Next Friendly" },
	{ enumName = "MOUSESCROLL_TARGET_LAST_FRIENDLY",  fallback = 4,  legacy = false, ja = "前の味方をターゲット",   en = "Target Last Friendly" },
	{ enumName = "MOUSESCROLL_TARGET_NEXT_ENEMY",     fallback = 5,  legacy = false, ja = "次の敵をターゲット",     en = "Target Next Enemy" },
	{ enumName = "MOUSESCROLL_TARGET_LAST_ENEMY",     fallback = 6,  legacy = false, ja = "前の敵をターゲット",     en = "Target Last Enemy" },
	{ enumName = "MOUSESCROLL_TARGET_NEXT_ANY",       fallback = 7,  legacy = false, ja = "次の対象をターゲット",   en = "Target Next Any" },
	{ enumName = "MOUSESCROLL_TARGET_LAST_ANY",       fallback = 8,  legacy = false, ja = "前の対象をターゲット",   en = "Target Last Any" },
	{ enumName = "MOUSESCROLL_CURSOR_TARGET_CURRENT", fallback = 11, legacy = false, ja = "現在ターゲット指定",     en = "Cursor Target Current" },
}

function SM.GetAvailableScrollWheelBehaviors()
	local go = SystemData and SystemData.Settings and SystemData.Settings.GameOptions
	local isLegacy = (go and go.legacyTargeting == true)
	local out = {}
	for i = 1, #SM.SCROLL_WHEEL_BEHAVIORS do
		local b = SM.SCROLL_WHEEL_BEHAVIORS[i]
		if (not isLegacy) or b.legacy then
			out[#out + 1] = {
				enumVal  = GetScrollEnum(go, b.enumName, b.fallback),
				enumName = b.enumName,
				ja       = b.ja,
				en       = b.en,
			}
		end
	end
	return out
end

function SM.GetScrollWheelBehaviorLabel(enumVal)
	local go = SystemData and SystemData.Settings and SystemData.Settings.GameOptions
	local val = tonumber(enumVal)
	local enMode = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	for i = 1, #SM.SCROLL_WHEEL_BEHAVIORS do
		local b = SM.SCROLL_WHEEL_BEHAVIORS[i]
		if GetScrollEnum(go, b.enumName, b.fallback) == val then
			return enMode and b.en or b.ja
		end
	end
	return enMode and ("Custom (" .. tostring(enumVal or "-") .. ")") or ("カスタム (" .. tostring(enumVal or "-") .. ")")
end

function SM.IsMouseWheelZoomEnabled()
	local go = SystemData and SystemData.Settings and SystemData.Settings.GameOptions
	if not go then return true end
	local msZoomIn  = GetScrollEnum(go, "MOUSESCROLL_ZOOM_IN_CAMERA", 1)
	local msZoomOut = GetScrollEnum(go, "MOUSESCROLL_ZOOM_OUT_CAMERA", 2)
	local up   = go.mouseScrollUpAction
	local down = go.mouseScrollDownAction
	return (up == msZoomIn or up == msZoomOut or down == msZoomIn or down == msZoomOut)
end

function SM.GetMouseWheelDirectionAction(dir)
	local go = SystemData and SystemData.Settings and SystemData.Settings.GameOptions
	local msNone = GetScrollEnum(go, "MOUSESCROLL_NONE", 14)
	if not go then return msNone end
	if dir == "up" then
		return (go.mouseScrollUpAction ~= nil) and go.mouseScrollUpAction or msNone
	end
	return (go.mouseScrollDownAction ~= nil) and go.mouseScrollDownAction or msNone
end

function SM.SetMouseWheelDirectionAction(dir, enumVal)
	local go = SystemData and SystemData.Settings and SystemData.Settings.GameOptions
	if not go or enumVal == nil then return end
	local val = tonumber(enumVal)
	if not val then return end

	local changed = false
	if dir == "up" then
		changed = (go.mouseScrollUpAction ~= val)
		go.mouseScrollUpAction = val
	else
		changed = (go.mouseScrollDownAction ~= val)
		go.mouseScrollDownAction = val
	end

	if Interface and Interface.SaveString then
		Interface.SaveString("Artemis_MouseWheelMode", "custom")
	end
	if changed then
		ApplyEngineSettingsChange()
	end
	if Artemis and Artemis.ControlBar and Artemis.ControlBar.RefreshViewportPanelUI then
		Artemis.ControlBar.RefreshViewportPanelUI()
	end
	if SM.RefreshUI then
		SM.RefreshUI()
	end
end

function SM.OpenMouseWheelActionMenu(dir)
	if not ContextMenu or not ContextMenu.CleanUp or not ContextMenu.CreateLuaContextMenuItemWithString then
		return
	end
	local curVal = SM.GetMouseWheelDirectionAction(dir)
	local items  = SM.GetAvailableScrollWheelBehaviors()
	local enMode = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true

	ContextMenu.CleanUp()
	for i = 1, #items do
		local it    = items[i]
		local isCur = (tonumber(curVal) == tonumber(it.enumVal))
		local lbl   = (isCur and "✓ " or "   ") .. (enMode and it.en or it.ja)
		ContextMenu.CreateLuaContextMenuItemWithString(Artemis.W(lbl), 0, "mw_act_" .. tostring(dir), it.enumVal, isCur)
	end
	local targetDir = (dir == "up") and "up" or "down"
	ContextMenu.ActivateLuaContextMenu(function(_, param)
		local picked = tonumber(param)
		if picked then
			SM.SetMouseWheelDirectionAction(targetDir, picked)
		end
	end)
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
	local msLastTgt  = GetScrollEnum(go, "MOUSESCROLL_CURSOR_TARGET_LAST", 9)
	local msSelfTgt  = GetScrollEnum(go, "MOUSESCROLL_CURSOR_TARGET_SELF", 10)
	local msNone     = GetScrollEnum(go, "MOUSESCROLL_NONE", 14)

	if up == msNone and down == msNone then
		return "lock"
	end
	if (up == msZoomIn and down == msZoomOut) or (up == msZoomOut and down == msZoomIn) then
		return "zoom"
	end
	if up == msSelfTgt and down == msLastTgt then
		return "selflast"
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
	local msLastTgt = GetScrollEnum(go, "MOUSESCROLL_CURSOR_TARGET_LAST", 9)
	local msSelfTgt = GetScrollEnum(go, "MOUSESCROLL_CURSOR_TARGET_SELF", 10)
	local msNone    = GetScrollEnum(go, "MOUSESCROLL_NONE", 14)

	local nextUp   = go.mouseScrollUpAction
	local nextDown = go.mouseScrollDownAction
	if mode == "lock" then
		nextUp   = msNone
		nextDown = msNone
	elseif mode == "zoom" then
		nextUp   = msZoomIn
		nextDown = msZoomOut
	elseif mode == "selflast" then
		nextUp   = msSelfTgt
		nextDown = msLastTgt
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
		key               = "MouseWheelMode",
		keepTogetherGroup = "mouse_wheel",
		label             = numStr .. " マウスホイール動作（視点ロック）",
		shortDesc         = "誤ホイールでのカメラ拡縮・頭上ズレ防止",
		desc              = "フィールド上でのマウスホイール回転動作を一括切替します。『視点固定』でカメラ倍率と頭上HUDのズレを防ぎ、『自/ラス』で元CC定番の自身/ラストターゲットを即適用できます。\n※ 下の『マウスホイール上／下（個別設定）』からUO公式14種（レガシー時7種）を自由に組み合わせ可能です。なお、UOクライアント（UOSA）の仕様上、任意のマクロ・魔法・スキル等はホイールへ割り当てできません。",
		type              = "choice",
		choices           = { "lock", "zoom", "selflast", "enemy", "friend" },
		choiceBtnWidth    = 60,
		choiceBtnGap      = 3,
		choiceFontScale   = 0.76,
		getValue          = function()
			return SM.GetMouseWheelMode()
		end,
		setValue          = function(val)
			SM.SetMouseWheelMode(tostring(val or "lock"), false)
		end,
		formatChoice      = function(c)
			if c == "lock"     then return "視点固定" end
			if c == "zoom"     then return "ズーム" end
			if c == "selflast" then return "自/ラス" end
			if c == "enemy"    then return "敵タゲ" end
			if c == "friend"   then return "味方タゲ" end
			return tostring(c)
		end,
		formatChoiceTooltip = function(c)
			if c == "lock" then
				return "【視点固定（推奨）】\nフィールドでのマウスホイール回転を無効化し、カメラ倍率（ズーム状態）と頭上HPバー・名前の位置を完全に固定します。"
			elseif c == "zoom" then
				return "【カメラ拡縮（標準）】\nマウスホイール上下でフィールドカメラをズームイン・ズームアウトします。好みの引き具合に調整したあと『視点固定』に切り替える使い方がおすすめです。"
			elseif c == "selflast" then
				return "【自/ラス（元CC定番）】\nカメラズームを固定したまま、ホイール上で『自身をターゲット』、ホイール下で『ラストターゲット』を実行します。"
			elseif c == "enemy" then
				return "【敵タゲ送り】\nカメラズームを固定したまま、マウスホイール上下で次・前の敵対ターゲットを切り替えます。"
			elseif c == "friend" then
				return "【味方タゲ送り】\nカメラズームを固定したまま、マウスホイール上下で次・前の味方ターゲットを切り替えます。"
			end
			return ""
		end,
	}
end

-- BUG-613 / BUG-614: Individual official mouseScrollUpAction / mouseScrollDownAction dropdown selector
function SM.MakeMouseWheelDirectionOption(dir)
	local isUp     = (dir == "up")
	local go       = SystemData and SystemData.Settings and SystemData.Settings.GameOptions
	local isLegacy = (go and go.legacyTargeting == true)
	local msNone   = GetScrollEnum(go, "MOUSESCROLL_NONE", 14)
	local curVal   = SM.GetMouseWheelDirectionAction(isUp and "up" or "down")
	local curLbl   = SM.GetScrollWheelBehaviorLabel(curVal)
	return {
		key               = isUp and "MouseWheelUpAction" or "MouseWheelDownAction",
		keepTogetherGroup = "mouse_wheel",
		label             = isUp and "マウスホイール上（個別設定）" or "マウスホイール下（個別設定）",
		shortDesc         = isLegacy
			and "公式7種から選択（任意マクロ・魔法等は仕様上不可）"
			or  "公式14種から選択（任意マクロ・魔法等は仕様上不可）",
		desc              = isUp
			and "3Dフィールド上でマウスホイールを上に回したときの動作を、UOクライアント公式の14種類（レガシーターゲット時は7種類）から個別に設定します。元CC定番の「自身をターゲット／ラストターゲット」にも対応しています。\n※ UOクライアント（UOSA）の仕様上、一覧以外の任意アクション（魔法・スキル・マクロ・ホットバー等）をマウスホイールへ割り当てることはできません。"
			or  "3Dフィールド上でマウスホイールを下に回したときの動作を、UOクライアント公式の14種類（レガシーターゲット時は7種類）から個別に設定します。元CC定番の「自身をターゲット／ラストターゲット」にも対応しています。\n※ UOクライアント（UOSA）の仕様上、一覧以外の任意アクション（魔法・スキル・マクロ・ホットバー等）をマウスホイールへ割り当てることはできません。",
		type              = "action",
		actionText        = curLbl .. " ▼",
		actionBtnWidth    = 176,
		actionFontScale   = 0.76,
		actionStyle       = (curVal == msNone) and "default" or "primary",
		onAction          = function()
			SM.OpenMouseWheelActionMenu(isUp and "up" or "down")
		end,
	}
end

function SM.InitSafetySettingsAndEvents()
	local go = SystemData and SystemData.Settings and SystemData.Settings.GameOptions
	if go and Interface and Interface.LoadBoolean then
		go.noWarOnPets     = Interface.LoadBoolean("noWarOnPets", true)
		go.noWarOnParty    = Interface.LoadBoolean("noWarOnParty", true)
		go.noWarOnFriendly = Interface.LoadBoolean("noWarOnFriendly", true)
		-- BUG-262: Default Always Attack to OFF on first launch; persist per-character via Artemis_AlwaysAttack
		local wantAlwaysAttack = (Interface.LoadBoolean("Artemis_AlwaysAttack", false) == true)
		if (go.alwaysAttack == true) ~= wantAlwaysAttack then
			go.alwaysAttack = wantAlwaysAttack
			ApplyEngineSettingsChange()
		end
	end
	if go and Interface and Interface.LoadString then
		local savedWheel = Interface.LoadString("Artemis_MouseWheelMode", "")
		-- BUG-613: Preserve engine UserSettings.xml when savedWheel is "custom" or empty
		if savedWheel == "lock" or savedWheel == "zoom" or savedWheel == "selflast" or savedWheel == "enemy" or savedWheel == "friend" then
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
-- 1. Category Definitions & Dynamic Addon/Skill Registration
----------------------------------------------------------------
SM.Categories = {
	-- Rail 1: UI (Core 6 Categories)
	{
		id            = "Appearance",
		rail          = "ui",
		group         = "artemis",
		title         = "外観・画面・テンプレ",
		enTitle       = "Theme & Screen",
		headerTitle   = "外観テーマ・画面ロック・フィールド枠・共有テンプレート",
		enHeaderTitle = "Theme, Window Lock, Viewport & Shared Templates",
		isImplemented = true,
		subTabs       = {
			{ id = "theme",     title = "配色テーマ",       tooltip = "ガンプ配色プリセット（全7種）・背景不透明度・スロット光彩・枠コントラストを設定します。" },
			{ id = "lock",      title = "窓ロック・サイズ", tooltip = "全ガンプ位置固定ロック、スナップ吸着、画面外はみ出し防止、ガンプ位置復元、設定画面サイズを設定します。" },
			{ id = "viewport",  title = "フィールド枠",     tooltip = "クライアント領域内で3Dフィールドを描画するサイズ（全画面 / 16:9 / 1:1）とUI余白の方向を設定します。" },
			{ id = "templates", title = "共有テンプレ",     tooltip = "マップ・PD・バックパック・画面サイズ・ホットバー・共有マクロ・エージェントルールを最大5枠の全アカウント共有テンプレートに保存・復元します。" },
		},
	},
	{
		id            = "BarBagRestore",
		rail          = "ui",
		group         = "artemis",
		title         = "バー・PD・復元",
		enTitle       = "Bar, PD & Restore",
		headerTitle   = "上部バー・PD外観・非表示ウィンドウの一括表示復元",
		enHeaderTitle = "Top ControlBar, PD Look & Restore Hidden Windows",
		isImplemented = true,
		subTabs       = {
			{ id = "controlbar", title = "上部バー",           tooltip = "上部コントロールバーの表示スタイルと常設ボタン（全22項目）の個別ON/OFFを設定します。" },
			{ id = "paperdoll",  title = "PD外観",             tooltip = "ペーパードール背景・装備枠の背面ソフトグロー（色・濃度）を調整し、黒系装備の視認性を高めます。" },
			{ id = "restore",    title = "ウィンドウ表示復元", tooltip = "右クリック等で非表示にした上部バー・各ドック・ホットバー・ハンドルバーを1クリックで再表示します（3Dメーターは『ツール ➔ 3Dシステムメーター』へ統合）。" },
		},
	},
	{
		id            = "Container",
		rail          = "ui",
		group         = "artemis",
		title         = "コンテナ",
		enTitle       = "Containers",
		headerTitle   = "コンテナ外観・バックパック保護マーク・高速ルート・自動読込",
		enHeaderTitle = "Container Look, Backpack Badges, Quick Loot & Auto-Scan",
		isImplemented = true,
	},
	{
		id            = "Party",
		rail          = "ui",
		group         = "artemis",
		title         = "パーティ",
		headerTitle   = "パーティ招待・タゲ共有・フィールド追跡矢印",
		isImplemented = true,
		subTabs       = {
			{ id = "pt_sync", title = "PT招待・タゲ共有",   tooltip = "迷惑招待ブロック・Focus HUD・サイレント同期・攻撃自動コール・オートアシストを設定します（ドック外観はドック右クリックで完結）。" },
			{ id = "arrow",   title = "フィールド追跡矢印", tooltip = "頭上ロックオン・足元360度リング・画面外追跡の3レイヤー矢印表示とサイズを設定します。" },
		},
	},
	{
		id            = "OverheadFxView",
		rail          = "ui",
		group         = "artemis",
		title         = "頭上・エフェクト・視点",
		headerTitle   = "頭上表示・戦闘エフェクト/警告・視点基準校正",
		isImplemented = true,
		subTabs       = {
			{ id = "overhead", title = "頭上表示",      enTitle = "Overhead",    tooltip = "対象別（自分 / 他PC / NPC・敵 / 頭上共通）の頭上表示・HPバー・死体名を設定します。" },
			{ id = "handle",   title = "ハンドル",      enTitle = "Handles",     tooltip = "Ctrl+Shift オブジェクトハンドルの対象フィルタ・透過度・サイズ・最大件数・開封済み死体表示・3スロットキーワードフィルタを設定します。" },
			{ id = "combatfx", title = "戦闘FX・警告",  enTitle = "Combat FX",   tooltip = "WWA斬撃・AFK/ベンダー安全圏リング・画面中央2D警告を設定します（武士道Evasion・探知DH・魔法EQ・霊媒Witherは左端『スキル』レールへ集約）。" },
			{ id = "camera",   title = "視点・基準校正", enTitle = "Camera",     tooltip = "足元1マス＆3マス基準グリッド、3Dカメラズーム自動追従、掘る動作/騎乗揺れ防止ロック、高さ微調整を設定します。" },
			{ id = "spotter",  title = "視界通知",      enTitle = "Sight Alert", tooltip = "視界に入った他プレイヤー（PC）を悪名5色分け＆8方向の方角付きでチャット欄へ自動通知します（既定OFF）。" },
		},
	},
	{
		id            = "ScreenOverlayFX",
		rail          = "ui",
		group         = "artemis",
		title         = "画面演出・ビネット",
		enTitle       = "Screen FX & Weather",
		headerTitle   = "画面端ビネット警告・方向コンパス・動的天候エフェクト",
		enHeaderTitle = "Screen-Edge Vignette, Radial Compass & Dynamic Weather",
		isImplemented = true,
		subTabs       = {
			{ id = "vignette", title = "ビネット警告", enTitle = "Vignette Alerts", tooltip = "中央75%を完全透過に保ちつつ、四辺〜四隅の脈動・光彩でモータル(黄)・HP危機(深紅)・毒(緑)・麻痺(氷結)・ハイド(蒼銀)を体感通知します。" },
			{ id = "compass",  title = "方向コンパス", enTitle = "Radial Compass",  tooltip = "自キャラ中心の極薄透過リングでトレハン宝・自分の死体・画面外PTメンバー・任意マップピンの方角を45°方位補正付きで表示します。" },
			{ id = "weather",  title = "天候・環境",   enTitle = "Weather & Atmos", tooltip = "氷雪パララックス・木漏れ日＆時間帯トーン(天体時計連動)・雨天パララックスの多重視差GPU環境演出を設定します。" },
		},
	},
	{
		id            = "Tooltip",
		rail          = "ui",
		group         = "artemis",
		title         = "ツールチップ",
		enTitle       = "Tooltips",
		headerTitle   = "ツールチップ表示設定（対象別 ON / OFF）",
		enHeaderTitle = "Tooltip Display Settings (Per-Target ON / OFF)",
		isImplemented = true,
	},

	-- Rail 2: UO Standard Engine Settings (3 Categories)
	{
		id            = "UOGraphics",
		rail          = "uo",
		group         = "uo",
		title         = "グラフィック（UO本体）",
		headerTitle   = "グラフィック・表示設定（※透過円以外はPC全UO共通）",
		isImplemented = true,
	},
	{
		id            = "UOSound",
		rail          = "uo",
		group         = "uo",
		title         = "サウンド（UO本体）",
		headerTitle   = "サウンド・音量設定（※全項目 PC内の全UOアカウント・全キャラ共通）",
		isImplemented = true,
	},
	{
		id            = "UOGameOptions",
		rail          = "uo",
		group         = "uo",
		title         = "操作・安全・再接続",
		headerTitle   = "ゲーム操作・マウスホイール視点固定・誤攻撃防止・再接続（キャラ個別）",
		isImplemented = true,
	},
	{
		id            = "UOKeybindings",
		rail          = "uo",
		group         = "uo",
		title         = "キー割り当て（UO本体）",
		enTitle       = "Keybindings (UO)",
		headerTitle   = "UO本体キー割り当て（キャラ個別・一括クリア／変更／個別解除）",
		enHeaderTitle = "UO System Keybindings (Per-Char: Clear All / Change / Clear)",
		isImplemented = true,
		subTabs       = {
			{ id = "combat",       title = "基本・戦闘",   tooltip = "戦闘モード切替(W)・SPM(E/R)・常時走る・移動4方向など" },
			{ id = "windows",      title = "窓・システム", tooltip = "PD・バッグ・スキル・マップ・クエスト・ズーム・スクショ・終了など" },
			{ id = "target_cycle", title = "タゲ切替",     tooltip = "次・前・最寄りの敵／味方／ペット／オブジェクト切替" },
			{ id = "target_party", title = "タゲ指定・PT", tooltip = "自分・PT1〜9選択およびカーソルターゲット操作" },
		},
	},
	{
		id            = "UOLanguage",
		rail          = "uo",
		group         = "uo",
		title         = "言語（UO本体）",
		enTitle       = "Language (UO Client)",
		headerTitle   = "言語・アイテム名英語表記（※PC内の全UOアカウント・全キャラ共通）",
		enHeaderTitle = "Client Language & English Item Names (Global across all UO accounts/chars)",
		isImplemented = true,
	},
}

-- Dynamic category registration API for optional addons / extensions
SM.CustomOptionProviders = SM.CustomOptionProviders or {}

function SM.RegisterCategory(catDef, optionProviderFn)
	if type(catDef) ~= "table" or type(catDef.id) ~= "string" or catDef.id == "" then return end
	if type(optionProviderFn) == "function" then
		SM.CustomOptionProviders[catDef.id] = optionProviderFn
	end
	catDef.isImplemented = (catDef.isImplemented ~= false)
	catDef.isPreviewOnly = false
	if not catDef.rail then
		if catDef.group == "uo" then
			catDef.rail = "uo"
		elseif catDef.group == "skills" then
			catDef.rail = "skills"
		else
			catDef.rail = "ui"
		end
	end
	catDef.group = catDef.group or (catDef.rail == "uo" and "uo" or (catDef.rail == "skills" and "skills" or "artemis"))
	if type(catDef.subTabs) == "table" and #catDef.subTabs > 0 then
		SM.ActiveSubTabs = SM.ActiveSubTabs or {}
		if not SM.ActiveSubTabs[catDef.id] then
			SM.ActiveSubTabs[catDef.id] = catDef.subTabs[1].id
		end
	end

	for i, existing in ipairs(SM.Categories) do
		if existing.id == catDef.id then
			SM.Categories[i] = catDef
			return
		end
	end
	table.insert(SM.Categories, catDef)
end

-- Dynamic registration API for Labs addons (rendered in dedicated section under UI Core)
function SM.RegisterAddonCategory(catDef, optionProviderFn)
	if type(catDef) ~= "table" or type(catDef.id) ~= "string" or catDef.id == "" then return end
	catDef.rail    = "ui"
	catDef.group   = "addon"
	catDef.isAddon = true
	SM.RegisterCategory(catDef, optionProviderFn)
end

-- BUG-071: Infinite per-skill registration API for the dedicated "Skills" rail
function SM.RegisterSkill(skillDef, optionProviderFn)
	if type(skillDef) ~= "table" or type(skillDef.id) ~= "string" or skillDef.id == "" then return end
	skillDef.rail  = "skills"
	skillDef.group = "skills"
	skillDef.order = tonumber(skillDef.order) or 100
	local existingSeq = nil
	for _, c in ipairs(SM.Categories) do
		if c.id == skillDef.id then
			existingSeq = c._regSeq
			break
		end
	end
	if existingSeq then
		skillDef._regSeq = existingSeq
	else
		SM._SkillRegSeq = (SM._SkillRegSeq or 0) + 1
		skillDef._regSeq = SM._SkillRegSeq
	end
	SM.RegisterCategory(skillDef, optionProviderFn)
end

-- Register built-in 4 skills under the "Skills" rail (order 10..40)
SM.RegisterSkill({
	id            = "Skill_AnimalLore",
	order         = 10,
	title         = "動物学 (ロア・育成)",
	enTitle       = "Animal Lore & Pets",
	headerTitle   = "動物学（アニマルロア）・ペット強化・育成ゲージ",
	enHeaderTitle = "Animal Lore, Pet Training & Progress Gauge",
	tooltip       = "動物学（ロア厳選ダッシュボード・ピン比較・UO-CAH併記）・ペット強化プランナー・HPバー育成ゲージを設定します。",
	enTooltip     = "Configure Animal Lore Dashboard, Pet Training Planner, Pet HP Bar Training Gauge, and UO-CAH reference display.",
}, function()
	local list = {}
	local AL = Artemis and Artemis.AnimalLore
	local pinnedName = (AL and AL.PinnedLore and AL.PinnedLore.name and AL.PinnedLore.name ~= "") and AL.PinnedLore.name or nil

	table.insert(list, {
		key            = "LoreDisplayMode",
		label          = "動物学（アニマルロア）の表示方式",
		shortDesc      = "1画面ロア厳選ダッシュボードと標準ガンプを即時切替",
		desc           = "【Artemis (推奨)】全5ページの情報をページ送り不要の1画面に集約し、3Dポートレート・色番号(Hue)/RGBカラーチップ・5属性抵抗合計(/365)・ピン留め差分比較を表示します（画面上のボタンからいつでも0msで標準ガンプへ切替可能）。\n【オリジナル】UO標準のページ送り式動物学ガンプ（Gump 475）をそのまま表示します。",
		type           = "choice",
		choices        = { "artemis", "standard" },
		choiceBtnWidth = 108,
		choiceBtnGap   = 6,
		getValue       = function()
			return (AL and AL.GetLoreDisplayMode and AL.GetLoreDisplayMode()) or "artemis"
		end,
		setValue       = function(val)
			if AL and AL.SetLoreDisplayMode then AL.SetLoreDisplayMode(val) end
		end,
		formatChoice   = function(c)
			return (c == "standard") and "オリジナル" or "Artemis"
		end,
	})
	table.insert(list, {
		key            = "TrainingDisplayMode",
		label          = "ペット強化メニューの表示方式",
		shortDesc      = "2ペイン強化プランナーと標準訓練ガンプを即時切替",
		desc           = "【Artemis (推奨)】残り訓練ポイント・スロット変化・5属性抵抗合計(/365)と自キャラの Animal Taming / Animal Lore スキル充足度安全判定を1画面で確認できる強化プランナーを表示します（最終確定時は必ずサーバー純正Yes/No確認画面を通過）。\n【オリジナル】サーバー純正の訓練オプションガンプをそのまま表示します。",
		type           = "choice",
		choices        = { "artemis", "standard" },
		choiceBtnWidth = 108,
		choiceBtnGap   = 6,
		getValue       = function()
			return (AL and AL.GetTrainingDisplayMode and AL.GetTrainingDisplayMode()) or "artemis"
		end,
		setValue       = function(val)
			if AL and AL.SetTrainingDisplayMode then AL.SetTrainingDisplayMode(val) end
		end,
		formatChoice   = function(c)
			return (c == "standard") and "オリジナル" or "Artemis"
		end,
	})
	table.insert(list, {
		key       = "ShowPetBarGauge",
		label     = "ペットHPバーに育成ゲージを統合表示",
		shortDesc = "配下ペットHPバー下部に育成進捗・上昇演出・上限警告を一体表示",
		desc      = "ON（推奨）にすると、訓練データがある配下ペットのHPバー下部に育成進捗（XX.X%）・経験値獲得ランク（▲〜▲▲▲）・同種モンス上限警告（アンバー色）・100%完了ハイライトを一体統合し、独立進捗小窓の画面散乱を防ぎます。",
		type      = "boolean",
		getValue  = function()
			return not (AL and AL.GetShowPetBarGauge and AL.GetShowPetBarGauge() == false)
		end,
		setValue  = function(val)
			if AL and AL.SetShowPetBarGauge then AL.SetShowPetBarGauge(val == true) end
		end,
	})
	table.insert(list, {
		key       = "ShowCAHData",
		label     = "UO-CAH 参考データをロア画面に併記（出典・取得時点）",
		shortDesc = "※非公式ファンサイト UO-CAH (uo-cah.com) 出典データに基づく\n2026年12月 (Publish 124) 時点のレア色・個体値強度を同時表示",
		desc      = "※非公式ファンサイト UO-CAH (uo-cah.com) の 2026年12月（Publish 124）時点取得データに基づくレア色・個体値強度を同時表示します。\nON（推奨）にすると、ロア画面に模様/体型解説・カラー通称・出現レア度・野生スポーン最小〜最大バー・CAH Intensity(%)を出典バッジ [参照: UO-CAH 2026-12時点] 付きで同時表示します（外部通信は一切行わず、クライアント内静的辞書から O(1) で高速参照）。",
		descLines = 2,
		type      = "boolean",
		getValue  = function()
			return not (AL and AL.GetShowCAHData and AL.GetShowCAHData() == false)
		end,
		setValue  = function(val)
			if AL and AL.SetShowCAHData then AL.SetShowCAHData(val == true) end
		end,
	})
	table.insert(list, {
		key         = "ReopenLoreAction",
		label       = "直近の動物学（ロア）画面を再表示",
		shortDesc   = (AL and AL.CurrentLore and AL.CurrentLore.name ~= "")
			and ("直近の調査個体: " .. tostring(AL.CurrentLore.name))
			or  "動物学スキルで調査した最新のロア画面を再度開きます",
		desc        = "右クリックや [X] で閉じた直近の動物学ダッシュボード（または標準ガンプ）を即座に再表示します。",
		type        = "action",
		actionText  = "ロア画面を開く",
		actionStyle = (AL and AL.CurrentLore) and "primary" or "default",
		onAction    = function()
			if AL and AL.ReopenLastLoreWindow then AL.ReopenLastLoreWindow() end
		end,
	})
	table.insert(list, {
		key         = "ClearLorePinAction",
		label       = "個体厳選のピン留め比較基準をクリア",
		shortDesc   = pinnedName
			and ("比較基準個体: ★ " .. pinnedName .. " （クリックで解除）")
			or  "現在ピン留めされている比較基準個体はありません",
		desc        = "ロア画面の『◆ ピン留め』で保持している比較基準スナップショットを解除します。",
		type        = "action",
		actionText  = pinnedName and "ピン留め解除" or "未設定",
		actionStyle = pinnedName and "warning" or "default",
		onAction    = function()
			if AL and AL.ClearPinnedLore then AL.ClearPinnedLore() end
		end,
	})
	return list
end)

SM.RegisterSkill({
	id            = "Skill_DetectHidden",
	order         = 20,
	title         = "探知 (DH)",
	enTitle       = "Detecting Hidden (DH)",
	headerTitle   = "探知 (Detecting Hidden) — 『円』大半球＆薄透過タイル (Ghost Veil)",
	enHeaderTitle = "Detecting Hidden (DH) - En Dome & Ghost Veil Tiles",
	tooltip       = "探知(DH)スキル使用時の『円』大半球アニメ＆薄透過すりガラスタイル（Ghost Veil）のON/OFF・不透明度・自動消滅時間(30〜600秒)・一括消去を設定します。",
	enTooltip     = "Configure Detecting Hidden (DH) expanding En aura dome, Ghost Veil translucent tiles, opacity (15-100%), auto-expire TTL (30-600s), and batch clear.",
}, function()
	local FE = Artemis and (Artemis.FieldEffect or Artemis.FieldEffects)
	local S  = (FE and FE.Settings) or {}
	local totalCnt, visCnt, castCnt = 0, 0, 0
	if FE and FE.GetDetectHiddenMarkCount then
		totalCnt, visCnt, castCnt = FE.GetDetectHiddenMarkCount()
	end
	local function saveFE()
		if FE and FE.SaveSettings then FE.SaveSettings() end
		if FE and FE.ApplySettings then FE.ApplySettings() end
	end
	return {
		{
			key       = "FESkillDetectHidden",
			label     = "探知(DH) 『円』大半球＆薄透過タイル (Ghost Veil)",
			shortDesc = "発動時に『円』オーラ半球が広がり、見やすい薄透過すりガラスタイル(7×7)を固定表示",
			desc      = "探知（Detecting Hidden）スキル使用時に、クリック（ターゲット）地点を中心に3D『円』オーラ半球が展開し、霧散と同時に周囲3ブロック（7×7・内側シアン薄透過／外周ゴールド細枠／中心シアンリング）へ地形や敵を遮らない薄透過すりガラスタイル（Ghost Veil）を静的固定表示します。マークは設定時間（既定180秒・30〜600秒で変更可）で自動消去（残り10秒フェードアウト・再探知で延長／手動全消去も可）されます。",
			type      = "boolean",
			getValue  = function() return S.detectHiddenEnabled ~= false end,
			setValue  = function(val)
				S.detectHiddenEnabled = (val == true)
				if not S.detectHiddenEnabled and FE and FE.DH and DoesWindowNameExist(FE.DH_OVERLAY_WIN) then
					WindowSetShowing(FE.DH_OVERLAY_WIN, false)
					FE.DH.visible = false
				end
				saveFE()
			end,
		},
		{
			key             = "FESkillDetectHiddenOpacity",
			label           = "探知(DH) タイルの濃さ（不透明度）",
			shortDesc       = "薄透過すりガラスタイルの不透明度を調整（15〜100%・既定50%）",
			desc            = "探知(DH)で地面に表示される薄透過すりガラス面（Ghost Veil）の濃さを調整します。周囲の地形や敵をより優先したい場合は 15%〜30%、明るい地面ではっきり確認したい場合は 70%〜100% に設定できます（変更は表示中のタイルへ即反映）。",
			type            = "number",
			choices         = { 0.15, 0.30, 0.50, 0.70, 0.85, 1.00 },
			choiceBtnWidth  = 48,
			choiceBtnGap    = 4,
			choiceFontScale = 0.78,
			getValue        = function()
				local cur = tonumber(S.dhTileOpacity) or 0.50
				local best, bestDiff = 0.50, 999
				for _, c in ipairs({ 0.15, 0.30, 0.50, 0.70, 0.85, 1.00 }) do
					local d = math.abs(cur - c)
					if d < bestDiff then
						bestDiff = d
						best = c
					end
				end
				return best
			end,
			setValue        = function(val)
				S.dhTileOpacity = math.max(0.15, math.min(1.00, tonumber(val) or 0.50))
				saveFE()
			end,
			formatChoice    = function(c)
				return string.format("%d%%", math.floor((tonumber(c) or 0.50) * 100 + 0.5))
			end,
		},
		{
			key             = "FESkillDetectHiddenTtl",
			label           = "探知(DH) 格子の自動消滅時間",
			shortDesc       = "地面に残る探知(DH)タイルが自動消去されるまでの時間（30〜600秒・既定180秒）",
			desc            = "探知(DH)で地面に表示される薄透過すりガラスタイル（Ghost Veil）が自然消滅するまでの秒数を設定します（30秒／60秒／120秒／180秒／300秒／600秒・既定180秒）。消滅の残り10秒前から滑らかにフェードアウトし、同じ場所を再探知すると期限が延長されます。設定変更は現在表示中のタイルにも即反映されます（消し忘れ防止のため無制限は設けていません）。",
			type            = "number",
			choices         = { 30, 60, 120, 180, 300, 600 },
			choiceBtnWidth  = 50,
			choiceBtnGap    = 4,
			choiceFontScale = 0.76,
			getValue        = function()
				if FE and FE.GetDetectHiddenMarkTtlSec then
					return FE.GetDetectHiddenMarkTtlSec()
				end
				return tonumber(S.dhMarkTtlSec) or 180
			end,
			setValue        = function(val)
				if FE and FE.ApplyDetectHiddenMarkTtl then
					FE.ApplyDetectHiddenMarkTtl(val)
				else
					S.dhMarkTtlSec = tonumber(val) or 180
				end
				saveFE()
			end,
			formatChoice    = function(c)
				local n = math.floor((tonumber(c) or 180) + 0.5)
				local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
				return isEn and string.format("%ds", n) or string.format("%d秒", n)
			end,
		},
		{
			key       = "FESkillDetectHiddenChestSpotlight",
			label     = "探知(DH) 発見宝箱のスポットライト発光演出",
			shortDesc = "探知後に Ctrl+Shift で検知した暗い宝箱（複数同時）を鮮烈マゼンタ閃光＋頭上『★ 宝箱』タグで 5 秒強調",
			desc      = "探知（Detecting Hidden）スキル使用後 12 秒以内に Ctrl+Shift（オブジェクトハンドル）で検知した新規・未開放の宝箱・コンテナ（最大 8 個同時）へ、鮮烈マゼンタの閃光オーラリング＋キラキラ 4 点スター＋高コントラスト頭上『★ 宝箱』タグを 5 秒間表示します。Ctrl+Shift を離した後も宝箱の上で光り続けるため、暗いダンジョン床や Ghost Veil 格子の上でも複数宝箱の位置を一目で把握できます（宝箱を開封すると自動消灯）。",
			type      = "boolean",
			getValue  = function() return S.dhChestSpotlightEnabled ~= false end,
			setValue  = function(val)
				S.dhChestSpotlightEnabled = (val == true)
				if not S.dhChestSpotlightEnabled and FE and FE.HideAllDetectHiddenChestSpotlights then
					FE.HideAllDetectHiddenChestSpotlights()
				end
				saveFE()
			end,
		},
		{
			key             = "FESkillDetectHiddenClear",
			label           = string.format("現在の探知(DH) 格子数: %d 個（画面内 %d / %d 回）", totalCnt, visCnt, castCnt),
			shortDesc       = "ホットバーの探知スキル右クリックからも一括消去できます",
			desc            = "現在フィールドに保持・表示している探知(DH)薄透過タイルマークの数です。右のボタン（またはホットバーに設置した探知スキルの右クリックメニュー）からすべてのタイルマークを一括消去できます。",
			type            = "action",
			actionText      = "格子マーク全消去",
			actionStyle     = "danger",
			actionBtnWidth  = 156,
			actionFontScale = 0.78,
			onAction        = function()
				if FE and FE.ClearDetectHiddenMarks then FE.ClearDetectHiddenMarks(false) end
			end,
		},
	}
end)

SM.RegisterSkill({
	id            = "Skill_Bushido",
	order         = 30,
	title         = "武士道 (Bushido)",
	enTitle       = "Bushido",
	headerTitle   = "武士道 (Bushido) — Evasion 3D巴ジャイロ受け流し環＆配色",
	enHeaderTitle = "Bushido - Evasion 3D Tomoe Gyro Barrier & Color Theme",
	tooltip       = "武士道 Evasion 発動中の3D巴ジャイロ受け流し環（EVA-3）のON/OFF・試写・配色テーマ（5色）を設定します。",
	enTooltip     = "Configure Bushido Evasion 3D Tomoe gyro barrier (EVA-3), preview, and 5 color themes.",
}, function()
	local FE = Artemis and (Artemis.FieldEffect or Artemis.FieldEffects)
	local S  = (FE and FE.Settings) or {}
	local function saveFE()
		if FE and FE.SaveSettings then FE.SaveSettings() end
		if FE and FE.ApplySettings then FE.ApplySettings() end
	end
	return {
		{
			key             = "FEEvasionDome",
			label           = "武士道 Evasion 3D巴ジャイロ受け流し環",
			shortDesc       = "2軸回転『巴』受け流しオーラ（EVA-3・点滅なし）",
			desc            = "武士道 Evasion 発動中に、キャラクターの視認性を邪魔しない2軸回転の3D『巴（ともえ）』受け流しリング（EVA-3）を表示します（点滅演出なし・滑らかなフェードイン/アウト）。右の［▶ 試写］で即確認できます。",
			type            = "choice_action",
			choices         = { "on", "off" },
			choiceBtnWidth  = 78,
			choiceBtnGap    = 6,
			choiceFontScale = 0.80,
			getValue        = function() return (S.evasionEnabled == true) and "on" or "off" end,
			setValue        = function(val)
				if val == "on" then
					S.perfMode         = "FULL"
					S.evasionEnabled   = true
					S.evasionBlinkWarn = false
					S.evasionScale     = 1.00
				else
					S.evasionEnabled   = false
					if FE and FE.HideEvadeCastDome then FE.HideEvadeCastDome() end
				end
				saveFE()
			end,
			formatChoice    = function(c)
				if c == "on" then return "有効" end
				return "OFF"
			end,
			actionText      = "▶ 試写",
			actionBtnWidth  = 86,
			actionStyle     = "primary",
			onAction        = function()
				if FE and FE.TriggerShield then FE.TriggerShield("EVASION", 4.5, true) end
			end,
		},
		{
			key             = "FEEvasionCastDomeMode",
			label           = "Evasion 発動時の半球シールド演出",
			shortDesc       = "発動瞬間の大ドーム演出を選択（クリックで自動試写）",
			desc            = "武士道 Evasion 発動瞬間に 1 回だけ展開する 3D 透過オーラ半球の動きを切り替えます。「収束」は大きく展開後にジャイロリングへ凝縮定着、「発散」は外へ広がりながら薄く霧散します。クリックするとその場で試写再生されます。",
			type            = "string",
			choices         = { "CONVERGE", "EXPAND", "OFF" },
			choiceBtnWidth  = 78,
			choiceBtnGap    = 6,
			choiceFontScale = 0.80,
			getValue        = function() return tostring(S.evasionCastDomeMode or "CONVERGE") end,
			setValue        = function(val)
				S.evasionCastDomeMode = tostring(val or "CONVERGE")
				saveFE()
				if S.evasionCastDomeMode ~= "OFF" and FE and FE.TriggerShield then
					FE.TriggerShield("EVASION", 3.5, true)
				elseif S.evasionCastDomeMode == "OFF" and FE and FE.HideEvadeCastDome then
					FE.HideEvadeCastDome()
				end
			end,
			formatChoice    = function(c)
				if c == "CONVERGE" then return "収束" end
				if c == "EXPAND"   then return "発散" end
				return "OFF"
			end,
		},
		{
			key             = "FEEvasionDeflectVfx",
			label           = "Evasion ダメージカット閃光演出（*evades*）",
			shortDesc       = "回避成功時に太刀受け流し一閃＆黄金火花＋ジャイロ金白フラッシュ",
			desc            = "武士道 Evasion 稼働中に敵の攻撃をダメージカット（*evades*）した瞬間、既存ジャイロリング外周に沿って銀白の太刀受け流し一閃が薙ぎ払い、鮮やかな黄金・琥珀の金属火花が外向きに飛び散ります（ジャイロ金白パルス連動・連続回避対応）。",
			type            = "choice_action",
			choices         = { "on", "off" },
			choiceBtnWidth  = 78,
			choiceBtnGap    = 6,
			choiceFontScale = 0.80,
			getValue        = function() return (S.evasionDeflectVfxEnabled ~= false) and "on" or "off" end,
			setValue        = function(val)
				local b = (val == "on")
				S.evasionDeflectVfxEnabled = b
				if not b and FE and FE.HideAllEvadeParryEffects then
					FE.HideAllEvadeParryEffects()
				end
				saveFE()
			end,
			formatChoice    = function(c)
				if c == "on" then return "有効" end
				return "OFF"
			end,
			actionText      = "▶ 回避試写",
			actionBtnWidth  = 92,
			actionStyle     = "primary",
			onAction        = function()
				if FE and FE.PreviewEvasionDeflect then FE.PreviewEvasionDeflect() end
			end,
		},
		{
			key             = "FEEvasionShowEvadesText",
			label           = "頭上「*evades*」テキスト表示",
			shortDesc       = "回避成功時の頭上 *evades* 文字を ON/OFF（OFF でも回避エフェクトは発動）",
			desc            = "武士道 Evasion 回避成功時に自キャラ頭上へ表示される「*evades*」テキストの表示／非表示を切り替えます。OFF にしても太刀受け流し一閃＆黄金火花エフェクトはそのまま発動します（他 PC の *evades* は対象外）。",
			type            = "choice",
			choices         = { "on", "off" },
			choiceBtnWidth  = 78,
			choiceBtnGap    = 6,
			choiceFontScale = 0.80,
			getValue        = function() return (S.evasionShowEvadesText ~= false) and "on" or "off" end,
			setValue        = function(val)
				S.evasionShowEvadesText = (val == "on")
				saveFE()
			end,
			formatChoice    = function(c)
				if c == "on" then return "有効" end
				return "OFF"
			end,
		},
		{
			key             = "FEEvasionTheme",
			label           = "Evasion バリアの配色テーマ",
			shortDesc       = "全5色から選択（クリックで自動試写）",
			desc            = "Evasion 3D六角バリアの配色テーマを切り替えます。ボタンをクリックするとその場で試写再生して色味を確認できます。",
			type            = "string",
			choices         = { "COSMIC", "ARCANE", "GOLD", "EMERALD", "CRIMSON" },
			choiceBtnWidth  = 64,
			choiceBtnGap    = 4,
			choiceFontScale = 0.78,
			getValue        = function() return S.evasionTheme or "COSMIC" end,
			setValue        = function(val)
				S.evasionTheme = tostring(val or "COSMIC")
				saveFE()
				if FE and FE.TriggerShield then FE.TriggerShield("EVASION", 3.5, true) end
			end,
			formatChoice    = function(c)
				if c == "ARCANE"  then return "蒼星青" end
				if c == "GOLD"    then return "金剛金" end
				if c == "EMERALD" then return "翠風緑" end
				if c == "CRIMSON" then return "紅蓮赤" end
				return "星雲紫"
			end,
		},
	}
end)

SM.RegisterSkill({
	id            = "Skill_CartographyDig",
	order         = 40,
	title         = "地図・発掘 (掘り印)",
	enTitle       = "Cartography & Digging",
	headerTitle   = "地図・発掘（トレハン 9マス掘りマーク・方向ガイド）",
	enHeaderTitle = "Cartography & Digging - 3x3 Dig Marks & Runway Guide",
	tooltip       = "トレハン発掘の9マス(3×3)地面マーク・方向ガイド（滑走路ガイド）・トレハン地図ナビ連携を設定します。",
	enTooltip     = "Configure Treasure Hunt 3x3 ground dig marks, runway direction guide, and Treasure Hunt Navi.",
}, function()
	local THN = Artemis and Artemis.TreasureHuntNavi
	local digTotal, digVis, digCasts = 0, 0, 0
	if THN and THN.GetGroundMarkerCount then
		digTotal, digVis, digCasts = THN.GetGroundMarkerCount()
	end
	return {
		{
			key       = "THNSkillDigMarker",
			label     = "トレハン発掘 9マス(3×3)地面マーク表示（DIG-4）",
			shortDesc = "掘った地点の周囲3×3に軽量枠＋ドット＆黄金中心マークを静的表示（重複掘り防止）",
			desc      = "ツルハシやシャベルで宝を発掘した際、掘った地点の周囲9マス（3×3）へ視界を邪魔しない軽量枠＋ドット＆黄金中心マーク（DIG-4・アニメーションなし）を静的表示します。マークは180秒で自動消去（残り10秒フェードアウト・再採掘で延長／手動全消去も可）され、宝箱発見やログアウト時にもリセットされます。",
			type      = "boolean",
			getValue  = function()
				return (THN and THN.GetMarkerEnabled and THN.GetMarkerEnabled()) == true
			end,
			setValue  = function(val)
				if THN and THN.SetMarkerEnabled then THN.SetMarkerEnabled(val == true) end
			end,
		},
		{
			key             = "THNSkillDigMarkerClear",
			label           = string.format("現在の掘りマーク数: %d 個（画面内 %d / %d 回）", digTotal, digVis, digCasts),
			shortDesc       = "フィールド上に残っている9マス掘りマークを一括消去します",
			desc            = "現在フィールドに保持・表示しているトレハン掘りマークの数です。右のボタン（またはトレハン地図ナビ内）から一括消去できます。",
			type            = "action",
			actionText      = "掘りマーク全消去",
			actionStyle     = "danger",
			actionBtnWidth  = 156,
			actionFontScale = 0.78,
			onAction        = function()
				if THN and THN.ClearGroundMarkers then THN.ClearGroundMarkers(false) end
			end,
		},
		{
			key       = "THNSkillRunwayGuide",
			label     = "宝地点への方向ガイド（滑走路ガイド）表示",
			shortDesc = "選択中の宝の地図の方角へフィールド上の誘導ドットガイドを表示",
			desc      = "トレハン地図ナビ稼働中、自キャラから宝地点の方角へ誘導するネオンドット滑走路ガイドを表示します。",
			type      = "boolean",
			getValue  = function()
				return not (THN and THN.Settings and THN.Settings.RunwayGuideEnabled == false)
			end,
			setValue  = function(val)
				if THN and THN.Settings then
					THN.Settings.RunwayGuideEnabled = (val == true)
					if not THN.Settings.RunwayGuideEnabled and THN.HideRunwayGuide then
						THN.HideRunwayGuide()
					end
					if THN.SaveSettings then THN.SaveSettings() end
				end
			end,
		},
		{
			key         = "THNSkillOpenNavi",
			label       = "トレハン地図ナビを開く",
			shortDesc   = "宝の地図一覧・最寄りルーン転送・発掘ガイドの専用ウィンドウを起動",
			desc        = "トレハン地図ナビウィンドウを開きます（ホットバーの Action 5750 からも起動・右クリック操作できます）。",
			type        = "action",
			actionText  = "ナビを開く",
			actionStyle = "primary",
			onAction    = function()
				if THN and THN.ToggleWindow then THN.ToggleWindow() end
			end,
		},
	}
end)

-- BUG-079 / BUG-153: Magery (Earthquake 6-Tile Shockwave & EB/FS/EX 3D Casting Magic Circles)
SM.RegisterSkill({
	id            = "Skill_Magery",
	order         = 50,
	title         = "魔法 (Magery)",
	enTitle       = "Magery",
	headerTitle   = "魔法 (Magery) — 詠唱 3D 魔法陣 ＆ Earthquake (EQ)",
	enHeaderTitle = "Magery - 3D Casting Circles & Earthquake (EQ)",
	tooltip       = "魔法スキル Earthquake (EQ) 衝撃波および Energy Bolt / Flame Strike / Explosion 詠唱時の 3D 魔法陣エフェクトのON/OFF・試写を設定します。",
	enTooltip     = "Configure Magery Earthquake 6-tile shockwave and 3D casting magic circles (EB / FS / EX) with live preview.",
}, function()
	local FE = Artemis and Artemis.FieldEffect
	local S = (FE and FE.Settings) or {}
	local function saveFE()
		if FE and FE.SaveSettings then FE.SaveSettings() end
		if FE and FE.RefreshVisuals then FE.RefreshVisuals() end
	end
	return {
		{
			key             = "FEEarthquake",
			label           = "Earthquake (EQ) 魔法陣 ＆ 衝撃波",
			shortDesc       = "詠唱中チャージ魔法陣 ＋ 実射程(6〜9マス)衝撃波を表示",
			desc            = "Earthquake 詠唱中は足元にフリーレン風の大地チャージ魔法陣を展開し、詠唱完了の瞬間に Magery スキル連動の実射程（1+floor(Magery/15)：6〜9マス）へ 3D 地割れ衝撃波を発火します。被弾中断（Fizzle）時は即消滅し衝撃波は出ません。",
			type            = "choice_action",
			choices         = { "on", "off" },
			choiceBtnWidth  = 74,
			choiceBtnGap    = 4,
			getValue        = function()
				return (S.earthquakeEnabled == true) and "on" or "off"
			end,
			setValue        = function(val)
				local b = (val == "on")
				S.earthquakeEnabled = b
				if b then
					S.enabled         = true
					S.aoeSpellEnabled = true
				end
				saveFE()
			end,
			formatChoice    = function(c)
				if c == "on" then return "有効" end
				return "OFF"
			end,
			actionText      = "▶ EQ試写",
			actionBtnWidth  = 90,
			actionStyle     = "primary",
			onAction        = function()
				if FE and FE.PreviewEarthquakeSequence then
					FE.PreviewEarthquakeSequence()
				elseif FE and FE.TriggerAoE then
					local r = (FE.GetEarthquakeRadiusTiles and FE.GetEarthquakeRadiusTiles()) or 7
					FE.TriggerAoE(r, "PHYSICAL", string.format("EARTHQUAKE (%dマス)", r), true, true)
				end
			end,
		},
		{
			key             = "FEMageryCastCircle",
			label           = "詠唱＆発動 3D 魔法陣演出（EB / FS / EX）",
			shortDesc       = "【任意演出・既定OFF】EB・FS・EX の独自 3D 魔法陣＆発動演出",
			desc            = "Energy Bolt (EB)・Flame Strike (FS)・Explosion (EX) の独自 3D 魔法陣＆発動演出（EB 光線演出：エフェクト 1／2 / FS 紅蓮業火柱 / EX 時限起爆➔大爆炎）を有効にします。既定は OFF（UO オリジナル優先・好みで有効化するオプトイン演出／NPC 詠唱は対象外）。",
			type            = "choice",
			choices         = { "on", "off" },
			choiceBtnWidth  = 74,
			choiceBtnGap    = 4,
			getValue        = function()
				return (S.mageryCastCircleEnabled == true) and "on" or "off"
			end,
			setValue        = function(val)
				local b = (val == "on")
				S.mageryCastCircleEnabled = b
				S.mageryZoltraakEnabled   = b
				if not b and FE then
					if FE.HideAllMageryCastCircles then FE.HideAllMageryCastCircles() end
					if FE.HideAllZoltraakEffects then FE.HideAllZoltraakEffects() end
				end
				saveFE()
			end,
			formatChoice    = function(c)
				if c == "on" then return "有効" end
				return "OFF"
			end,
		},
		{
			key             = "FEEbBeamStyle",
			label           = "Energy Bolt (EB) 発射エフェクト選択",
			shortDesc       = "EB の発射演出を「エフェクト 1」または「エフェクト 2」から選択（陣は共通・クリック即試写）",
			desc            = "Energy Bolt (EB) の詠唱 3D 魔法陣は共通のまま、発射〜着弾の演出スタイルを切り替えます。\n・エフェクト 1: 極細の蒼白貫通光線＆星紋ゲート\n・エフェクト 2: 極太純白コア＋蒼電撃＆二重螺旋＋5連衝撃リング\n※選択ボタンを押すと即座にテスト試写を再生します（パーティクル「なし」でも 60fps 動作）。",
			type            = "choice",
			choices         = { "zoltraak", "wave_cannon" },
			choiceBtnWidth  = 104,
			choiceBtnGap    = 6,
			getValue        = function()
				return (S.ebBeamStyle == "wave_cannon") and "wave_cannon" or "zoltraak"
			end,
			setValue        = function(val)
				S.ebBeamStyle = (val == "wave_cannon") and "wave_cannon" or "zoltraak"
				saveFE()
				if FE and FE.PreviewMageryCastCircle then
					FE.PreviewMageryCastCircle("EB")
				end
			end,
			formatChoice    = function(c)
				if c == "wave_cannon" then return "エフェクト 2" end
				return "エフェクト 1"
			end,
			formatChoiceTooltip = function(c)
				if c == "wave_cannon" then
					return "エフェクト 2：極太純白コア＋蒼電撃＆二重螺旋＋5連圧縮衝撃リング＋衝撃波着弾（クリックで即試写）"
				end
				return "エフェクト 1：極細純白コア＋蒼・淡金の二重螺旋リボン＋星紋ゲート貫通光線（クリックで即試写）"
			end,
		},
		{
			key             = "FEMageryCastPreview",
			label           = "詠唱 3D 魔法陣 テスト試写",
			shortDesc       = "詠唱 ➔ タゲ待機コア ➔ 属性別発動を一連テスト試写",
			desc            = "各ボタンを押すと、現在の進行方向へ「詠唱 3D 魔法陣（約 1.0 秒）➔ 圧縮臨界コア待機（約 0.6 秒）➔ 属性別発動演出（EB 光線演出：エフェクト 1／2 / FS 紅蓮業火柱 / EX 時限起爆➔2秒後大爆炎）」を一連で即時テスト試写します。",
			type            = "choice",
			choices         = { "EB", "FS", "EX" },
			choiceBtnWidth  = 82,
			choiceBtnGap    = 6,
			getValue        = function()
				return ""
			end,
			setValue        = function(val)
				if FE and FE.PreviewMageryCastCircle then
					FE.PreviewMageryCastCircle(val)
				end
			end,
			formatChoice    = function(c)
				if c == "EB" then return "▶ EB 試写" end
				if c == "FS" then return "▶ FS 試写" end
				return "▶ EX 試写"
			end,
		},
		{
			key             = "FEMageryLowAttackVfx",
			label           = "低〜中サークル攻撃演出（MA / Harm / FB / LT）",
			shortDesc       = "【任意演出・既定OFF】MA・Harm・FB・LT の独自発動＆着弾閃光",
			desc            = "Magic Arrow (MA)・Harm・Fireball (FB)・Lightning (LT) の発動および着弾時に独自の属性閃光演出を追加表示します。既定は OFF（パーティクル「自分」で UO オリジナル魔法を表示・好みで有効化するオプトイン演出）。",
			type            = "choice",
			choices         = { "on", "off" },
			choiceBtnWidth  = 74,
			choiceBtnGap    = 4,
			getValue        = function()
				return (S.mageryLowAttackVfxEnabled == true) and "on" or "off"
			end,
			setValue        = function(val)
				local b = (val == "on")
				S.mageryLowAttackVfxEnabled = b
				if not b and FE and FE.HideAllLowAttackEffects then
					FE.HideAllLowAttackEffects()
				end
				saveFE()
			end,
			formatChoice    = function(c)
				if c == "on" then return "有効" end
				return "OFF"
			end,
		},
		{
			key             = "FEMageryLowAttackPreview",
			label           = "低〜中サークル攻撃演出 テスト試写",
			shortDesc       = "MA・Harm・FB・LT の発動＆着弾演出をその場でテスト試写",
			desc            = "各ボタンを押すと、現在の進行方向前方へ低〜中サークル攻撃魔法 4 種（MA 鋭利魔矢 / Harm 氷結クラック / FB 火球＋集中爆炎 / LT 垂直分岐落雷）の発動・着弾演出を即時テスト試写します。",
			type            = "choice",
			choices         = { "MA", "Harm", "FB", "LT" },
			choiceBtnWidth  = 66,
			choiceBtnGap    = 4,
			getValue        = function()
				return ""
			end,
			setValue        = function(val)
				if FE and FE.PreviewLowAttackVfx then
					FE.PreviewLowAttackVfx(val)
				end
			end,
			formatChoice    = function(c)
				if c == "MA" then return "▶ MA" end
				if c == "Harm" then return "▶ Harm" end
				if c == "FB" then return "▶ FB" end
				return "▶ LT"
			end,
		},
		{
			key             = "FERecallPortalVfx",
			label           = "リコール（Recall）転移ポータル陣",
			shortDesc       = "【任意演出・既定OFF】Recall 詠唱＆到着時の独自転移ルーン陣",
			desc            = "魔法 Recall（リコール）の詠唱時およびワープ到着時に、足元の 3D 転移ルーン陣と上昇光柱を追加表示します（ルーンブック・ルニックアトラス対応）。既定は OFF（UO オリジナル優先・好みで有効化するオプトイン演出）。",
			type            = "choice",
			choices         = { "on", "off" },
			choiceBtnWidth  = 74,
			choiceBtnGap    = 4,
			getValue        = function()
				return (S.recallPortalVfxEnabled == true) and "on" or "off"
			end,
			setValue        = function(val)
				local b = (val == "on")
				S.recallPortalVfxEnabled = b
				saveFE()
				if FE then
					if b and FE.PreviewRecallPortalVfx then
						FE.PreviewRecallPortalVfx("RECALL")
					elseif not b and FE.HideRecallPortalVfx then
						FE.HideRecallPortalVfx()
					end
				end
			end,
			formatChoice    = function(c)
				if c == "on" then return "有効" end
				return "OFF"
			end,
			formatChoiceTooltip = function(c)
				if c == "on" then
					return "リコール（Recall）の転移ポータル陣を有効化（クリックで即試写）"
				end
				return "リコール（Recall）の転移ポータル陣を無効化（完全非表示）"
			end,
		},
		{
			key             = "FERecallPortalPreview",
			label           = "リコール（Recall）テスト試写",
			shortDesc       = "Recall の転移ポータル陣をその場でテスト試写",
			desc            = "ボタンを押すと、自キャラ足元へ Recall（蒼銀シアン×シャンパンゴールド）の転移ルーン陣と上昇光柱を即時テスト試写します。",
			type            = "choice",
			choices         = { "RECALL" },
			choiceBtnWidth  = 112,
			choiceBtnGap    = 6,
			getValue        = function()
				return ""
			end,
			setValue        = function()
				if FE and FE.PreviewRecallPortalVfx then
					FE.PreviewRecallPortalVfx("RECALL")
				end
			end,
			formatChoice    = function()
				return "▶ Recall 試写"
			end,
			formatChoiceTooltip = function()
				return "Recall（蒼銀シアン×シャンパンゴールド）の転移ポータル陣を試写"
			end,
		},
		{
			key             = "FEMeteorSwarmVfx",
			label           = "メテオスウォーム 隕石流星群（Meteor Swarm）",
			shortDesc       = "【任意演出・既定OFF】Meteor Swarm の独自 5 連流星群＆衝撃波",
			desc            = "8 サークル大魔法 Meteor Swarm 発動時に、指定エリアへ 5 発の紅蓮・白熱の流星とマグマ衝撃波が連鎖降下する独自演出を追加表示します。既定は OFF（UO オリジナル優先・好みで有効化するオプトイン演出）。",
			type            = "choice",
			choices         = { "on", "off" },
			choiceBtnWidth  = 74,
			choiceBtnGap    = 4,
			getValue        = function()
				return (S.meteorSwarmVfxEnabled == true) and "on" or "off"
			end,
			setValue        = function(val)
				local b = (val == "on")
				S.meteorSwarmVfxEnabled = b
				saveFE()
				if FE then
					if b and FE.PreviewMeteorSwarmVfx then
						FE.PreviewMeteorSwarmVfx()
					elseif not b and FE.HideMeteorSwarmVfx then
						FE.HideMeteorSwarmVfx()
					end
				end
			end,
			formatChoice    = function(c)
				if c == "on" then return "有効" end
				return "OFF"
			end,
			formatChoiceTooltip = function(c)
				if c == "on" then
					return "Meteor Swarm 発動時の紅蓮隕石流星群＆連鎖マグマ衝撃波を有効化（クリックで即試写）"
				end
				return "Meteor Swarm の専用隕石流星群エフェクトを無効化（完全非表示）"
			end,
		},
		{
			key             = "FEMeteorSwarmPreview",
			label           = "メテオスウォーム テスト試写",
			shortDesc       = "自キャラ前方へ 5 発の紅蓮流星群＆連鎖マグマ衝撃波を即時テスト試写",
			desc            = "ボタンを押すと、現在の進行方向前方へ 5 発の紅蓮・白熱流星と連鎖マグマ衝撃波を即時テスト試写します。",
			type            = "choice",
			choices         = { "METEOR" },
			choiceBtnWidth  = 118,
			choiceBtnGap    = 6,
			getValue        = function()
				return ""
			end,
			setValue        = function()
				if FE and FE.PreviewMeteorSwarmVfx then
					FE.PreviewMeteorSwarmVfx()
				end
			end,
			formatChoice    = function()
				return "▶ メテオ試写"
			end,
			formatChoiceTooltip = function()
				return "自キャラ進行方向の前方へ 5 発の紅蓮隕石流星群と連鎖マグマ衝撃波をテスト試写"
			end,
		},
	}
end)

-- BUG-079: Necromancy (Wither 4-Tile Frost Shockwave) moved from CombatFX to Skills Rail
SM.RegisterSkill({
	id            = "Skill_Necromancy",
	order         = 60,
	title         = "霊媒 (Necromancy)",
	enTitle       = "Necromancy",
	headerTitle   = "霊媒 (Necromancy) — Wither（ウィザー）衝撃波（4マス）",
	enHeaderTitle = "Necromancy - Wither Shockwave (4-Tile)",
	tooltip       = "霊媒スキル Wither（ウィザー）詠唱時の半径4マス3D冷気放射衝撃波エフェクトのON/OFF・試写を設定します。",
	enTooltip     = "Configure Necromancy Wither 4-tile 3D frost shockwave effect and preview.",
}, function()
	local FE = Artemis and Artemis.FieldEffect
	local S = (FE and FE.Settings) or {}
	local function saveFE()
		if FE and FE.SaveSettings then FE.SaveSettings() end
		if FE and FE.RefreshVisuals then FE.RefreshVisuals() end
	end
	return {
		{
			key             = "FEWither",
			label           = "Wither（ウィザー）衝撃波（4マス）",
			shortDesc       = "詠唱時に半径4マス3D氷結陣を表示",
			desc            = "Wither 詠唱時に、現在のカメラズーム値から算出した正確な半径4マス範囲へ3D霊媒・死霊の氷結陣（氷シアン×霊媒パープル六芒星＆魂ウィスプ・枠なし）を表示します。",
			type            = "choice_action",
			choices         = { "on", "off" },
			choiceBtnWidth  = 74,
			choiceBtnGap    = 4,
			getValue        = function()
				return (S.witherEnabled == true) and "on" or "off"
			end,
			setValue        = function(val)
				local b = (val == "on")
				S.witherEnabled = b
				if b then
					S.enabled         = true
					S.aoeSpellEnabled = true
				end
				saveFE()
			end,
			formatChoice    = function(c)
				if c == "on" then return "有効" end
				return "OFF"
			end,
			actionText      = "▶ Wither試写",
			actionBtnWidth  = 104,
			actionStyle     = "primary",
			onAction        = function()
				if FE and FE.TriggerAoE then
					FE.TriggerAoE(4, "COLD", "WITHER (4マス)", false, true)
				end
			end,
		},
	}
end)

-- BUG-647 (R-01-759): Healing & Veterinary Bandage Re-Apply Guard (Belt-aware Actions 5760 / 5761)
SM.RegisterSkill({
	id            = "Skill_Bandage",
	order         = 70,
	title         = "治療・獣医学 (包帯)",
	enTitle       = "Healing & Veterinary",
	headerTitle   = "治療・獣医学 — 包帯巻き直し防止ガード",
	enHeaderTitle = "Healing & Veterinary - Bandage Re-Apply Guard",
	tooltip       = "ベルト対応版包帯アクション（5760/5761）における治療（Buff 1069）・獣医学（Buff 1101）の巻き直し防止ガードを個別にON/OFF設定します。",
	enTooltip     = "Configure Healing (Buff 1069) and Veterinary (Buff 1101) bandage re-apply prevention guards for belt-aware bandage actions (5760/5761).",
}, function()
	return {
		{
			key            = "BandageGuardHealing",
			label          = "治療（Healing）包帯の巻き直し防止ガード",
			shortDesc      = "治療の包帯巻き中（Buff 1069）の誤連打による巻き直しをブロック",
			desc           = "治療（Healing）で自分・味方へ包帯を巻いている最中にベルト対応版包帯アクション（5760/5761）を押しても巻き直しをブロックし、回復の中断を防ぎます（既定：ブロックあり）。※公式の通常包帯（86/87）はオリジナル動作のまま影響しません。",
			type           = "choice",
			choices        = { "on", "off" },
			choiceBtnWidth = 136,
			choiceBtnGap   = 6,
			getValue       = function()
				local enabled = (not HotbarSystem or not HotbarSystem.IsBandageGuardEnabled)
					and true
					or (HotbarSystem.IsBandageGuardEnabled("healing") == true)
				return enabled and "on" or "off"
			end,
			setValue       = function(val)
				if HotbarSystem and HotbarSystem.SetBandageGuardEnabled then
					HotbarSystem.SetBandageGuardEnabled("healing", val == "on")
				end
			end,
			formatChoice   = function(c)
				if c == "on" then return "ON（ブロックあり）" end
				return "OFF（巻き直し許可）"
			end,
		},
		{
			key            = "BandageGuardVeterinary",
			label          = "獣医学（Veterinary）包帯の巻き直し防止ガード",
			shortDesc      = "獣医学のペット包帯巻き中（Buff 1101）の誤連打による巻き直しをブロック",
			desc           = "獣医学（Veterinary）でペットへ包帯を巻いている最中にベルト対応版包帯アクション（5760/5761）を押しても巻き直しをブロックし、ペット回復の中断を防ぎます（既定：ブロックあり）。※公式の通常包帯（86/87）はオリジナル動作のまま影響しません。",
			type           = "choice",
			choices        = { "on", "off" },
			choiceBtnWidth = 136,
			choiceBtnGap   = 6,
			getValue       = function()
				local enabled = (not HotbarSystem or not HotbarSystem.IsBandageGuardEnabled)
					and true
					or (HotbarSystem.IsBandageGuardEnabled("veterinary") == true)
				return enabled and "on" or "off"
			end,
			setValue       = function(val)
				if HotbarSystem and HotbarSystem.SetBandageGuardEnabled then
					HotbarSystem.SetBandageGuardEnabled("veterinary", val == "on")
				end
			end,
			formatChoice   = function(c)
				if c == "on" then return "ON（ブロックあり）" end
				return "OFF（巻き直し許可）"
			end,
		},
	}
end)

function SM.GetOptionsForCategory(catId)
	local customProvider = SM.CustomOptionProviders and SM.CustomOptionProviders[catId]
	if type(customProvider) == "function" then
		local ok, res = pcall(customProvider, SM.ActiveSubTabs and SM.ActiveSubTabs[catId])
		if ok and type(res) == "table" then
			return res
		end
		return {}
	end
	local list = {}

	if catId == "BarBagRestore" and ((SM.ActiveSubTabs and SM.ActiveSubTabs.BarBagRestore) == "restore") then
		local Bar = Artemis.ControlBar
		local CH  = Artemis.CombatHUD
		local PW  = Artemis.PartyWindow
		local PS  = Artemis.PartySync
		local cfg = (PS and PS.Config) or {}
		local HM  = Artemis.HotbarManager

		table.insert(list, {
			key       = "RestoreControlBar",
			label     = "上部コントロールバーを表示",
			shortDesc = "右クリック等で非表示にした上部バーを再表示します",
			desc      = "画面上部のコントロールバーを表示／非表示にします。",
			type      = "boolean",
			getValue  = function()
				return (Bar and Bar.WindowName and DoesWindowNameExist(Bar.WindowName) and WindowGetShowing(Bar.WindowName)) == true
			end,
			setValue  = function(val)
				if Bar and Bar.SetBarVisible then
					Bar.SetBarVisible(val == true, true)
				elseif Bar and Bar.WindowName and DoesWindowNameExist(Bar.WindowName) then
					WindowSetShowing(Bar.WindowName, val == true)
				end
			end,
		})
		-- BUG-080: RestoreSysMonitor moved to ARTEMIS Tools -> 3D System Meter
		table.insert(list, {
			key       = "RestoreMoS",
			label     = "移動ターゲットドック (MobilesOnScreen) を表示",
			shortDesc = "非表示にした移動ターゲットドックを復元（フィルター・倍率はドック右クリック）",
			desc      = "周囲のモンスター・NPC・PCのHPバーを一覧表示する移動ターゲットドックを表示します。",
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
			key       = "RestorePartyDock",
			label     = "パーティ専用ドック を表示",
			shortDesc = "非表示にしたパーティ専用ドックを復元（列数・倍率はドック右クリック）",
			desc      = "パーティメンバーの2階建てカプセルバーを整理表示する専用ドックを復元します。",
			type      = "boolean",
			getValue  = function() return cfg.DockVisible ~= false end,
			setValue  = function(val)
				cfg.DockVisible = (val == true)
				if PW and PW.SaveSettings then PW.SaveSettings() end
				if PW and PW.ApplyDockVisualState then PW.ApplyDockVisualState() end
				if PW and PW.ReflowDock then PW.ReflowDock() end
			end,
		})
		table.insert(list, {
			key         = "RestoreAllHotbars",
			label       = "ホットバー全表示（隠れたバーを復帰）",
			shortDesc   = "非表示・画面外に隠れたホットバーを一括で画面内へ表示復帰",
			desc        = "登録されているすべてのホットバーを表示状態へ戻します。",
			type        = "action",
			actionText  = "一括表示",
			actionStyle = "primary",
			onAction    = function()
				if HM and HM.ShowAllHotbars then
					HM.ShowAllHotbars()
				elseif SystemData and SystemData.Hotbar and SystemData.Hotbar.HotbarIds then
					for _, hbId in ipairs(SystemData.Hotbar.HotbarIds) do
						local hbWin = "Hotbar" .. tostring(hbId)
						if DoesWindowNameExist(hbWin) then WindowSetShowing(hbWin, true) end
					end
				end
			end,
		})
		table.insert(list, {
			key            = "RestoreHandleQuickBar",
			label          = "オブジェクトハンドル クイックバーを表示",
			shortDesc      = "Ctrl+Shiftハンドル用ミニバーの表示を復元",
			desc           = "オブジェクトハンドル用クイックバーの表示モード（連動 / 常時 / OFF）を切り替えます。",
			type           = "string",
			choices        = { "auto", "always", "off" },
			choiceBtnWidth = 84,
			choiceBtnGap   = 4,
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

	if catId == "Theme" or (catId == "Appearance" and ((SM.ActiveSubTabs and SM.ActiveSubTabs.Appearance) or "theme") == "theme") then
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
			shortDesc      = "チャット・ホットバー・設定画面等の背景色を即時切替",
			desc           = "各ガンプ（チャット・ホットバー・ステータス・設定画面等）の配色テーマを一括で切り替えます（※ペーパードールは石造アーチ固定、コンテナは透過ブラック固定のため対象外）。頂点カラー乗算方式のため描画性能（FPS）やメモリ負荷への影響は一切ありません。",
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
			shortDesc      = "背景パネルの不透明度を調整（50〜100%）",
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
			shortDesc      = "ホットバー枠の中央スポットライト強度",
			desc           = "ホットバースロット背面の丸い光彩グラデーションの強さを調整します。『オフ』にすると完全フラットなスロット背景になります。",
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

	-- BUG-076 & BUG-085: Dedicated Paperdoll Appearance sub-tab under BarBagRestore (BG Glow + Equipment Slot Glow)
	if catId == "BarBagRestore" and ((SM.ActiveSubTabs and SM.ActiveSubTabs.BarBagRestore) == "paperdoll") then
		local formatPdGlowColor = function(c)
			local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
			local s = tostring(c)
			if s == "gold"    then return isEn and "Warm Gold"     or "ウォームゴールド" end
			if s == "blue"    then return isEn and "Ice Blue"      or "アイスブルー" end
			if s == "purple"  then return isEn and "Mist Purple"   or "ミストパープル" end
			if s == "emerald" then return isEn and "Emerald Mist"  or "エメラルドミスト" end
			return isEn and "Moonlight Silver" or "月光シルバー"
		end
		local formatPdGlowColorTip = function(c)
			local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
			local s = tostring(c)
			if s == "gold" then
				return isEn and "Warm Gold: Harmonizes with the carved gold stone-arch frame."
					or "ウォームゴールド: 石造アーチの金装飾と調和する柔らかな暖色グロー。"
			elseif s == "blue" then
				return isEn and "Ice Blue: Strong cool contrast behind black or dark-brown robes."
					or "アイスブルー: 黒〜焦げ茶のローブ・防具との対比が強い寒色グロー。"
			elseif s == "purple" then
				return isEn and "Mist Purple: Subtle arcane back-glow suited for dark mage attire."
					or "ミストパープル: 暗色装備・メイジ系装束に馴染む幻想的な紫グロー。"
			elseif s == "emerald" then
				return isEn and "Emerald Mist: Vividly separates dark silhouettes from the frame."
					or "エメラルドミスト: 暗いシルエットを鮮やかに分離する翡翠系グロー。"
			end
			return isEn and "Moonlight Silver (Default): Versatile neutral glow matching container back-glow."
				or "月光シルバー（既定）: 黒・茶・紺すべてに万能でコンテナ背面グローと統一感ある銀色グロー。"
		end
		local formatPdGlowAlpha = function(c)
			local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
			local s = tostring(c)
			if s == "0"  then return "OFF (0%)" end
			if s == "15" then return isEn and "Subtle 15%" or "極薄 15%" end
			if s == "25" then return isEn and "Soft 25%"   or "弱 25%" end
			if s == "55" then return isEn and "Strong 55%" or "強 55%" end
			if s == "75" then return isEn and "Max 75%"    or "最大 75%" end
			return isEn and "Normal 40%" or "標準 40%"
		end

		table.insert(list, {
			key            = "PdBgGlowColor",
			label          = "① ペーパードール背面グロー（色）",
			shortDesc      = "黒系装備の輪郭が際立つ背景グローの色を選択（全7テーマ独立）",
			desc           = "ペーパードール（3D／2D共通）のキャラクター背面に敷くソフトグローの色を5種類から選択します。黒いローブや暗色防具の輪郭が見やすくなり、全7テーマの切替からも独立して維持されます。",
			type           = "string",
			choices        = { "silver", "gold", "blue", "purple", "emerald" },
			choiceRows     = 2,
			choicePerRow   = 3,
			choiceBtnWidth = 176,
			choiceBtnGap   = 8,
			getValue       = function()
				return (PaperdollWindow and PaperdollWindow.GetBgGlowColor and PaperdollWindow.GetBgGlowColor()) or "silver"
			end,
			setValue       = function(val)
				if PaperdollWindow and PaperdollWindow.SetBgGlowColor then
					PaperdollWindow.SetBgGlowColor(val)
				end
			end,
			formatChoice        = formatPdGlowColor,
			formatChoiceTooltip = formatPdGlowColorTip,
		})
		table.insert(list, {
			key            = "PdBgGlowAlpha",
			label          = "② ペーパードール背面グロー（濃度・明るさ）",
			shortDesc      = "背面グローの濃さ（OFF〜75%）をリアルタイム調整",
			desc           = "ペーパードール背面グローの濃度（明るさ）を OFF（0%）〜最大（75%）の6段階で調整します。変更すると開いているペーパードールへ即座に反映され、キャラクター別に保存されます。",
			type           = "string",
			choices        = { "0", "15", "25", "40", "55", "75" },
			choiceRows     = 2,
			choicePerRow   = 3,
			choiceBtnWidth = 176,
			choiceBtnGap   = 8,
			getValue       = function()
				return (PaperdollWindow and PaperdollWindow.GetBgGlowAlpha and PaperdollWindow.GetBgGlowAlpha()) or "40"
			end,
			setValue       = function(val)
				if PaperdollWindow and PaperdollWindow.SetBgGlowAlpha then
					PaperdollWindow.SetBgGlowAlpha(val)
				end
			end,
			formatChoice        = formatPdGlowAlpha,
			formatChoiceTooltip = function(c)
				local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
				local s = tostring(c)
				if s == "0" then
					return isEn and "OFF (0%): Disable interior back-glow and show pure dark stone-arch backdrop."
						or "OFF (0%): 背面グローを完全に非表示にし、素の漆黒背景で表示します。"
				end
				return isEn and ("Set Paperdoll interior back-glow opacity to " .. s .. "%.")
					or ("ペーパードール背面グローの濃度を " .. s .. "% に設定します（即時反映）。")
			end,
		})

		local slotSyncBg = (PaperdollWindow and PaperdollWindow.IsSlotGlowSyncBg and PaperdollWindow.IsSlotGlowSyncBg()) ~= false
		local syncOpt = {
			key       = "PdSlotGlowSyncBg",
			label     = "③ 装備枠グロー：PD背景に合わせる",
			shortDesc = slotSyncBg
				and "ONで装備19枠の背面グローをPD背景（色・濃度）へ常時連動"
				or  "OFF（個別設定中）— 次ページで色・濃度を独立調整可能",
			desc      = "ONにするとペーパードール左右19装備枠の背面ソフトグローが、上のPD背景グロー（色・濃度）とリアルタイム連動します。OFFにすると次ページで装備枠だけの色・明るさを個別に調整できます（未装備枠は常に消灯）。",
			type      = "boolean",
			descLines = 2,
			getValue  = function()
				return (PaperdollWindow and PaperdollWindow.IsSlotGlowSyncBg and PaperdollWindow.IsSlotGlowSyncBg()) ~= false
			end,
			setValue  = function(val)
				if PaperdollWindow and PaperdollWindow.SetSlotGlowSyncBg then
					PaperdollWindow.SetSlotGlowSyncBg(val == true)
				end
			end,
		}
		if not slotSyncBg then
			syncOpt.actionText      = "PD背景に合わせる"
			syncOpt.actionBtnWidth  = 138
			syncOpt.actionFontScale = 0.74
			syncOpt.actionStyle     = "primary"
			syncOpt.onAction        = function()
				if PaperdollWindow and PaperdollWindow.SyncSlotGlowToBg then
					PaperdollWindow.SyncSlotGlowToBg()
				end
			end
		end
		table.insert(list, syncOpt)

		if not slotSyncBg then
			table.insert(list, {
				key            = "PdSlotGlowColor",
				label          = "④ 装備枠グロー（色）",
				shortDesc      = "装備中スロット背面に敷くグローの色を5種から個別選択",
				desc           = "ペーパードール左右19装備枠（装備ありスロットのみ）の背面ソフトグロー色を5種類から個別に選択します（3D／2D共通・全7テーマ独立）。",
				type           = "string",
				choices        = { "silver", "gold", "blue", "purple", "emerald" },
				choiceRows     = 2,
				choicePerRow   = 3,
				choiceBtnWidth = 176,
				choiceBtnGap   = 8,
				getValue       = function()
					return (PaperdollWindow and PaperdollWindow.GetSlotGlowColor and PaperdollWindow.GetSlotGlowColor()) or "silver"
				end,
				setValue       = function(val)
					if PaperdollWindow and PaperdollWindow.SetSlotGlowColor then
						PaperdollWindow.SetSlotGlowColor(val)
					end
				end,
				formatChoice        = formatPdGlowColor,
				formatChoiceTooltip = formatPdGlowColorTip,
			})
			table.insert(list, {
				key            = "PdSlotGlowAlpha",
				label          = "⑤ 装備枠グロー（濃度・明るさ）",
				shortDesc      = "装備枠グローの濃さ（OFF〜75%）をリアルタイム個別調整",
				desc           = "装備枠背面ソフトグローの濃度（明るさ）を OFF（0%）〜最大（75%）の6段階で個別調整します。空スロットは常に消灯し、耐久バー・保険盾の視認性を保ちます。",
				type           = "string",
				choices        = { "0", "15", "25", "40", "55", "75" },
				choiceRows     = 2,
				choicePerRow   = 3,
				choiceBtnWidth = 176,
				choiceBtnGap   = 8,
				getValue       = function()
					return (PaperdollWindow and PaperdollWindow.GetSlotGlowAlpha and PaperdollWindow.GetSlotGlowAlpha()) or "40"
				end,
				setValue       = function(val)
					if PaperdollWindow and PaperdollWindow.SetSlotGlowAlpha then
						PaperdollWindow.SetSlotGlowAlpha(val)
					end
				end,
				formatChoice        = formatPdGlowAlpha,
				formatChoiceTooltip = function(c)
					local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
					local s = tostring(c)
					if s == "0" then
						return isEn and "OFF (0%): Disable equipment slot back-glow."
							or "OFF (0%): 装備枠の背面グローを完全に消灯します。"
					end
					return isEn and ("Set equipment slot back-glow opacity to " .. s .. "%.")
						or ("装備枠背面グローの濃度を " .. s .. "% に設定します（即時反映）。")
				end,
			})
		end
		return list
	end

	if catId == "ContainerPD" or catId == "Container" or catId == "Paperdoll"
		or (catId == "BarBagRestore" and ((SM.ActiveSubTabs and SM.ActiveSubTabs.BarBagRestore) == "container"))
	then
		local subTab = (catId == "BarBagRestore") and "container" or ((SM.ActiveSubTabs and SM.ActiveSubTabs.ContainerPD) or "container")
		local schemaKey = (catId == "Paperdoll" or subTab == "paperdoll") and "Paperdoll" or "Container"

		local schema = Artemis.Settings and Artemis.Settings.GetModuleSchema and Artemis.Settings.GetModuleSchema(schemaKey)
		if schema and type(schema.options) == "table" then
			for _, opt in ipairs(schema.options) do
				-- BUG-066 / BUG-496: Exclude right-click-duplicated 2-row backpack split toggles from container settings category
				local skipOpt = ((catId == "Container" or catId == "BarBagRestore") and schemaKey == "Container"
					and (opt.key == "BackpackSplitEnabled" or opt.key == "BackpackSplitTopRows"))
				if not skipOpt then
					local isPdWindowScale = (schemaKey == "Paperdoll" and opt.key == "WindowScale")
					table.insert(list, {
						key            = opt.key,
						label          = opt.label,
						shortDesc      = opt.shortDesc,
						desc           = opt.desc,
						type           = opt.type,
						choices        = opt.choices,
						choiceRows     = isPdWindowScale and 2 or nil,
						choicePerRow   = isPdWindowScale and 5 or nil,
						choiceBtnWidth = isPdWindowScale and 114 or nil,
						choiceBtnGap   = isPdWindowScale and 8 or nil,
						getValue       = function()
							return Artemis.Settings.Get(schemaKey, opt.key, opt.default)
						end,
						setValue   = function(val)
							Artemis.Settings.Set(schemaKey, opt.key, val)
						end,
						formatChoice = function(c)
							local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
							if schemaKey == "Container" and opt.key == "BackpackSplitTopRows" then
								return tostring(c) .. (isEn and " Rows" or "行")
							elseif schemaKey == "Container" and opt.key == "ContainerBgOpacity" then
								local s = tostring(c)
								if s == "55" then return isEn and "Light 55%" or "透過強 55%" end
								if s == "88" then return isEn and "Dark 88%" or "濃め 88%" end
								return isEn and "Normal 72%" or "標準 72%"
							elseif schemaKey == "Container" and opt.key == "ContainerItemGlow" then
								local s = tostring(c)
								if s == "off" then return isEn and "Off" or "オフ" end
								if s == "soft" then return isEn and "Soft" or "ソフト" end
								if s == "strong" then return isEn and "Strong" or "強" end
								return isEn and "Normal" or "標準"
							elseif schemaKey == "Container" and opt.key == "LootBagHighlightColor" then
								local s = tostring(c)
								if s == "blue" then return isEn and "Blue" or "青" end
								if s == "ruby" then return isEn and "Ruby" or "赤" end
								return isEn and "Purple" or "紫"
							elseif schemaKey == "Container" and opt.key == "LoginSubBagScanDepth" then
								local s = tostring(c)
								if s == "1" then return isEn and "1 Level" or "1階層" end
								if s == "2" then return isEn and "2 Levels" or "2階層" end
								if s == "3" then return isEn and "3 Levels" or "3階層" end
								return "OFF"
							elseif schemaKey == "Paperdoll" and opt.key == "WindowScale" then
								return string.format("%d%%", math.floor((tonumber(c) or 1.0) * 100 + 0.5))
							elseif schemaKey == "Paperdoll" and opt.key == "AvatarScale" then
								return string.format("%.1f", tonumber(c) or 0.8)
							end
							return tostring(c)
						end,
					})
				end
			end
		end
		if schemaKey == "Container" then
			table.insert(list, {
				key             = "LoginSubBagScanNow",
				label           = "今すぐサブバッグ再読込",
				shortDesc       = "設定中の階層（OFF時は1階層）でサブコンテナを裏で再読込し残数を同期",
				desc            = "プレイ中にバッグ構成や応急処置ベルトの中身を変えたあと、ワンクリックで現在設定の階層（OFF時は1階層）までサブコンテナをサイレント読込し、ホットバー残数を即時同期します。",
				type            = "action",
				actionText      = "今すぐ再読込",
				actionStyle     = "primary",
				actionBtnWidth  = 140,
				actionFontScale = 0.78,
				onAction        = function()
					if ContainerWindow and ContainerWindow.StartLoginSubBagScan then
						ContainerWindow.StartLoginSubBagScan(nil, true)
					end
				end,
			})
		end
		if schemaKey == "Paperdoll" then
			table.insert(list, {
				key        = "OpenPropWin",
				label      = "④ ステータス画面",
				shortDesc  = "ステータス・抵抗・戦闘能力一覧",
				desc       = "ステータス・5属性抵抗・命中/回避・速度・FC/FCR等の詳細な戦闘ステータス一覧ウィンドウを開閉します。",
				type       = "action",
				actionText = "ステータス開閉",
				onAction   = function()
					if PaperdollWindow and PaperdollWindow.ToggleCharacterSheet then
						PaperdollWindow.ToggleCharacterSheet()
					end
				end,
			})
			table.insert(list, {
				key        = "OpenSkillsWin",
				label      = "⑤ スキル一覧画面",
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

	if catId == "Screen" or catId == "Appearance" then
		local subTab = (catId == "Appearance")
			and ((SM.ActiveSubTabs and SM.ActiveSubTabs.Appearance) or "lock")
			or  ((SM.ActiveSubTabs and SM.ActiveSubTabs.Screen) or "lock")
		local Bar = Artemis.ControlBar

		if subTab == "templates" and Artemis.LayoutTemplates and Artemis.LayoutTemplates.GetSettingsOptions then
			return Artemis.LayoutTemplates.GetSettingsOptions()
		end

		if subTab == "viewport" then
			local sw, sh = (Bar and Bar.GetScreenResolution and Bar.GetScreenResolution()) or 1920, 1080
			local curPresetId = (Bar and Bar.CurrentPresetId) or "full"
			local curAnchorId = (Bar and Bar.CurrentAnchorId) or "topleft"
			local fw, fh = sw, sh
			if Bar and Bar.GetCurrentViewportPixels then
				local _, _, curW, curH = Bar.GetCurrentViewportPixels()
				fw, fh = curW or sw, curH or sh
			else
				local presetObj = Bar and Bar.FindPresetById and Bar.FindPresetById(curPresetId)
				local topMargin = (Bar and Bar.TopBarOffsetEnabled and presetObj and presetObj.id ~= "full") and 50 or 0
				local availH    = math.max(200, sh - topMargin)
				fw = (presetObj and presetObj.w and presetObj.w > 0) and math.min(sw, presetObj.w) or sw
				fh = (presetObj and presetObj.h and presetObj.h > 0) and math.min(availH, presetObj.h) or sh
			end
			local marginW = math.max(0, sw - fw)
			local marginH = math.max(0, sh - fh)

			local isEnVp = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
			local anchorLabelMap = isEnVp and {
				topleft    = "Top-Left",
				leftcenter = "Left-Center",
				center     = "Center",
				topcenter  = "Top-Center",
				topright   = "Top-Right",
			} or {
				topleft    = "左上寄せ",
				leftcenter = "左中央",
				center     = "中央寄せ",
				topcenter  = "上中央",
				topright   = "右上寄せ",
			}
			local posModeLabel = (curPresetId == "custom")
				and (isEnVp and "Custom" or "手動調整")
				or (anchorLabelMap[curAnchorId] or (isEnVp and "Top-Left" or "左上寄せ"))

			local overviewDesc = (Bar and Bar.GetViewportOverviewTooltip and Bar.GetViewportOverviewTooltip())
				or (
					"■ 画面全体（クライアント領域）は、Windowsのタイトルバーとウィンドウ枠を除いた「内側の描画領域」です（UserSettings.xml の <Windowed> 指定値であり、OBSのウィンドウキャプチャ［✓ クライアント領域］で映る全体範囲です）。\n"
					.. "■ フィールド領域は、その画面全体の内側で地面やキャラクター（3Dワールド）が描画される範囲です。『全画面 (Full)』では画面全体（100%）と一致し、縮小サイズを選ぶと周囲にガンプ配置用の黒いUI余白ができます。"
				)

			table.insert(list, {
				key         = "ViewportCurrentStatus",
				label       = isEnVp and "1. Current Field Viewport & Fullscreen Reset" or "① 現在のフィールド描画サイズ ＆ 全画面リセット",
				shortDesc   = isEnVp
					and string.format("Client: %dx%d px | 3D Field: %dx%d px (%s / Margin: +%d, +%d px)", sw, sh, fw, fh, posModeLabel, marginW, marginH)
					or  string.format("画面全体(枠除く内側): %dx%d px ｜ フィールド: %dx%d px (%s / 余白: 横+%d・縦+%d px)", sw, sh, fw, fh, posModeLabel, marginW, marginH),
				desc        = overviewDesc,
				type        = "action",
				actionText  = isEnVp
					and ((curPresetId == "full") and "Full (Active)" or "Reset Full")
					or  ((curPresetId == "full") and "全画面 (適用中)" or "全画面に戻す"),
				actionStyle = (curPresetId == "full") and "success" or "primary",
				onAction    = function()
					if Bar and Bar.ApplyViewportPreset then
						Bar.ApplyViewportPreset("full", curAnchorId, true)
					end
				end,
			})

			table.insert(list, {
				key             = "ViewportWidePreset",
				label           = isEnVp and "2. Widescreen Field Presets (16:9 / 4:3)" or "② 定番・ワイド画面プリセット (16:9 / 4:3)",
				shortDesc       = isEnVp and "Render 3D world inside client window and keep outer area for UI gumps" or "タイトルバー・枠を除いた画面全体の内側に3Dフィールドを描画し、残りをUI余白にする",
				desc            = "タイトルバーとウィンドウ枠を除いた「画面全体（クライアント領域）」の内側で、3Dフィールドを描画するサイズを切り替えます。\n"
					.. "・『全画面 (Full)』：画面全体（100%）とフィールド領域が完全一致します。\n"
					.. "・縮小プリセット：画面全体の内側に指定サイズのフィールドを描画し、外側にできた黒いUI余白にバックパック・PD・HPバー等を重ならずに配置できます（※OBS［✓クライアント領域］では黒いUI余白とガンプも含めた画面全体がキャプチャされます）。",
				type            = "string",
				choices         = { "full", "2240x1260", "1920x1080", "1600x900", "1440x810", "1366x768", "1280x720", "1024x768" },
				choiceRows      = 2,
				choicePerRow    = 4,
				choiceBtnWidth  = 138,
				choiceBtnGap    = 8,
				choiceFontScale = 0.80,
				getValue        = function()
					return (Bar and Bar.CurrentPresetId) or "full"
				end,
				setValue        = function(val)
					if Bar and Bar.ApplyViewportPreset then
						Bar.ApplyViewportPreset(tostring(val or "full"), Bar.CurrentAnchorId or "topleft", true)
					end
				end,
				formatChoice    = function(c)
					if c == "full" then return "全画面 (Full)" end
					return tostring(c):gsub("x", " x ")
				end,
				formatChoiceTooltip = function(c)
					if Bar and Bar.GetPresetDetailedTooltip then
						return Bar.GetPresetDetailedTooltip(c)
					end
					return ""
				end,
			})

			table.insert(list, {
				key             = "ViewportSquarePreset",
				label           = isEnVp and "3. Square Field Presets (1:1 Equal Sight Range)" or "③ 正方形フィールドプリセット (1:1 東西南北の視界均等)",
				shortDesc       = isEnVp and "Equalize N/S/E/W sight distance and create wide side margin for UI gumps" or "東西南北の視界距離を均等にし、画面横側に広いガンプ配置用余白を作る正方形サイズ",
				desc            = "タイトルバーとウィンドウ枠を除いた「画面全体（クライアント領域）」の内側に、1:1 正方形の3Dフィールドを描画します。\n"
					.. "UOの斜め45度視点で東西南北の視界距離が均等になり、画面の横側にバックパック・ペーパードール・移動ターゲットドック・チャット窓を並べる広い黒いUI余白を確保できます。",
				type            = "string",
				choices         = { "1440x1440", "1200x1200", "1080x1080", "1000x1000", "960x960", "900x900", "800x800", "720x720" },
				choiceRows      = 2,
				choicePerRow    = 4,
				choiceBtnWidth  = 138,
				choiceBtnGap    = 8,
				choiceFontScale = 0.80,
				getValue        = function()
					return (Bar and Bar.CurrentPresetId) or "full"
				end,
				setValue        = function(val)
					if Bar and Bar.ApplyViewportPreset then
						Bar.ApplyViewportPreset(tostring(val), Bar.CurrentAnchorId or "topleft", true)
					end
				end,
				formatChoice    = function(c)
					return tostring(c):gsub("x", " x ")
				end,
				formatChoiceTooltip = function(c)
					if Bar and Bar.GetPresetDetailedTooltip then
						return Bar.GetPresetDetailedTooltip(c)
					end
					return ""
				end,
			})

			table.insert(list, {
				key             = "ViewportAnchorMode",
				label           = isEnVp and "4. Field Alignment Anchor" or "④ フィールド配置位置（余白方向）",
				shortDesc       = isEnVp and "Anchor reduced 3D viewport inside client window" or "縮小フィールドを画面内のどこに寄せるか選択",
				desc            = "画面全体（タイトルバー・枠を除くクライアント領域）より小さいフィールドサイズを選んだ際、3Dフィールドをどの位置に寄せるかを選択します（例：『左上寄せ』にすると右側と下側にガンプ配置用の黒いUI余白ができます）。",
				type            = "string",
				choices         = { "topleft", "leftcenter", "center", "topcenter", "topright" },
				choiceBtnWidth  = 78,
				choiceBtnGap    = 4,
				choiceFontScale = 0.78,
				getValue        = function()
					return (Bar and Bar.CurrentAnchorId) or "topleft"
				end,
				setValue        = function(val)
					if Bar and Bar.ApplyViewportPreset then
						Bar.ApplyViewportPreset(Bar.CurrentPresetId or "full", tostring(val or "topleft"), true)
					end
				end,
				formatChoice    = function(c)
					return anchorLabelMap[c] or tostring(c)
				end,
				formatChoiceTooltip = function(c)
					if Bar and Bar.GetAnchorDetailedTooltip then
						return Bar.GetAnchorDetailedTooltip(c)
					end
					return ""
				end,
			})

			table.insert(list, {
				key       = "TopBarOffset",
				label     = isEnVp and "5. Reserve Top ControlBar Margin (50px)" or "⑤ フィールド上部のバー余白確保 (50px)",
				shortDesc = isEnVp and "Leave 50px top margin so ControlBar won't overlap" or "縮小フィールド時に上端50pxを空けて上部バーとの重なりを防止",
				desc      = "縮小フィールド表示時に、画面全体の上端（タイトルバー直下）に50pxの黒いUI余白を空け、上部コントロールバーと3Dフィールドが重ならないようにします（『全画面 (Full)』選択時は余白を作らず100%描画します）。",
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
				key       = "ViewportBorderFrame",
				label     = isEnVp and "6. Show Field Viewport Border Frame" or "⑥ フィールド境界枠を表示（枠線・リサイズ＆ロック）",
				shortDesc = isEnVp and "Show field border frame, lock icon & resize corner on reduced viewport (OFF for borderless)" or "縮小フィールド周囲の境界枠・鍵アイコン・リサイズ角を表示（OFFで境界なしに統一）",
				desc      = "初期ログイン時・プリセット変更時の双方で、縮小フィールド周囲の境界枠（UO標準 ResizeWindow の枠線・右下鍵アイコン・リサイズ角）を表示するか切り替えられます。\n"
					.. "・ON（有効／既定）：縮小フィールド時に初期ログイン時から常に境界枠を表示（端ドラッグ微調整・鍵ロック可）\n"
					.. "・OFF（無効）：初期ログイン時もサイズ変更時も境界枠を非表示（境界なし）に統一します（※全画面時は自動非表示）。",
				type      = "boolean",
				getValue  = function()
					return (not Bar) or (Bar.ShowViewportBorder ~= false)
				end,
				setValue  = function(val)
					if Bar then
						Bar.ShowViewportBorder = (val == true)
						if Interface and Interface.SaveBoolean then
							Interface.SaveBoolean("ArtemisViewportBorderFrame", Bar.ShowViewportBorder)
						end
						if Bar.InstallResizeWindowHook then
							Bar.InstallResizeWindowHook()
						end
						if Bar.SyncResizeWindowVisibility then
							Bar.SyncResizeWindowVisibility()
						end
					end
				end,
			})

			table.insert(list, {
				key       = "ViewportGuideLine",
				label     = isEnVp and "7. Show Cyan Viewport Snap Guide" or "⑦ 水色スナップガイド枠を表示（ガンプ吸着）",
				shortDesc = isEnVp and "Display cyan border line around 3D field and enable gump edge snapping" or "3Dフィールドと黒いUI余白の境界線（水色ガイド枠）を表示しスナップ吸着を有効化",
				desc      = "ONにすると、縮小された3Dフィールド領域と周囲の黒いUI余白の境界に水色のガイドラインを表示します。ガンプをドラッグ移動した際にフィールド境界線へピタッとスナップ吸着させて綺麗に整列できます。",
				type      = "boolean",
				getValue  = function()
					return (Bar and Bar.ShowViewportGuide) == true
				end,
				setValue  = function(val)
					if Bar then
						Bar.ShowViewportGuide = (val == true)
						if Interface and Interface.SaveBoolean then
							Interface.SaveBoolean("ArtemisViewportGuide", Bar.ShowViewportGuide)
						end
						if Bar.ApplyViewportPreset then
							Bar.ApplyViewportPreset(Bar.CurrentPresetId, Bar.CurrentAnchorId, true)
						end
					end
				end,
			})

			return list
		end

		-- subTab == "lock" ("画面ロック・吸着")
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
			label     = "③ ガンプの画面外はみ出しを禁止（初期値: OFF＝画面外への移動を許可）",
			shortDesc = "OFF(初期値): 画面外へ半分移動可 / ON: 常時画面内へ制限",
			desc      = "初期値（OFF）ではフィールド画面を広く使えるよう、カバンやガンプを画面端・半分画面外へ自由に移動することを許可します。ONにすると移動時や画面リサイズ時に全ガンプを画面内へ自動制限します。",
			type      = "boolean",
			getValue  = function()
				return Artemis.ClampToScreen == true
			end,
			setValue  = function(val)
				Artemis.ClampToScreen = (val == true)
				if Interface and Interface.SaveBoolean then
					Interface.SaveBoolean("ArtemisClampToScreenV2", Artemis.ClampToScreen)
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
			key            = "ForceClampAllWindowsNow",
			label          = "④ 画面内にガンプを移動（画面外ガンプの一括救出）",
			shortDesc      = "設定OFFのままでも、今すぐ画面外にはみ出ている全ガンプを画面内へ収める",
			desc           = "『ガンプの画面外はみ出しを禁止』をOFF（画面外への移動を許可）にしたままでも、画面外へ出しすぎたガンプや解像度変更ではみ出た全ガンプをワンクリックで画面内へ綺麗に引き戻します。",
			type           = "action",
			actionText     = "画面内にガンプを移動",
			actionBtnWidth = 142,
			actionStyle    = "primary",
			onAction       = function()
				if Bar and Bar.ForceClampAllWindowsNow then
					Bar.ForceClampAllWindowsNow()
				end
			end,
		})
		table.insert(list, {
			key         = "RestoreAllGumpPositions",
			label       = "⑤ 記憶したガンプ座標の一括復元",
			shortDesc   = "ウィンドウリサイズ等でズレた全ガンプを記憶位置へ戻す",
			desc        = "クライアントウィンドウのサイズ変更などでズレてしまったガンプ（PD・バッグ・ホットバー・HUD等）を、記憶されている元の座標へ一括で復元します。",
			type        = "action",
			actionText  = "ガンプ位置復元",
			actionStyle = "primary",
			onAction    = function()
				if Bar and Bar.RestoreAllWindowPositions then
					Bar.RestoreAllWindowPositions()
				end
			end,
		})
		table.insert(list, {
			key            = "SettingsWindowScale",
			label          = "⑥ ユーザー設定画面の表示サイズ（縮小）",
			shortDesc      = "画面確認の邪魔にならないよう縮小（60〜100%）",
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

	if catId == "BarMonitor" or (catId == "BarBagRestore" and (((SM.ActiveSubTabs and SM.ActiveSubTabs.BarBagRestore) or "controlbar") == "controlbar")) then
		local subTab = (catId == "BarBagRestore") and "controlbar" or ((SM.ActiveSubTabs and SM.ActiveSubTabs.BarMonitor) or "controlbar")
		local Bar = Artemis.ControlBar
		local Mon = Artemis.SystemMonitor
		local MC  = Artemis.MessageConsole

		if subTab == "monitor" then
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

		if subTab == "console" then
			table.insert(list, {
				key         = "OpenMessageConsole",
				label       = "① 通知受信箱 (GM・取引) を開く",
				shortDesc   = "戦闘ログで流れて消えないGM通知・オークション・売上専用受信箱",
				desc        = "GMコール応答・運営アナウンス、およびオークション金庫（入札/落札）・バザー・ベンダー売上通知をカテゴリ別に一覧・全文確認できる通知受信箱を開きます。",
				type        = "action",
				actionText  = "受信箱を開く",
				actionStyle = "primary",
				onAction    = function()
					if MC and MC.OpenWindow then
						MC.OpenWindow("all")
					end
				end,
			})
			table.insert(list, {
				key       = "MsgConsoleCaptureGM",
				label     = "② GMコール応答・運営アナウンスの自動受信",
				shortDesc = "GM専用チャンネル発言＆ヘルプ要求・キュー応答を自動保存",
				desc      = "ONにするとGM専用チャンネルの発言やシステムログに流れるGMコール・カウンセラー応答を自動で通知受信箱へ記録し、上部バーの [通知] ボタンを赤くハイライトしてお知らせします。",
				type      = "boolean",
				getValue  = function()
					return (not MC) or (MC.CaptureGM ~= false)
				end,
				setValue  = function(val)
					if MC and MC.SetCaptureGM then
						MC.SetCaptureGM(val == true)
					end
				end,
			})
			table.insert(list, {
				key       = "MsgConsoleCaptureAuction",
				label     = "③ オークション金庫・ベンダー売上通知の自動受信",
				shortDesc = "オークション入札/落札・バザー・ベンダー売上報告を自動保存",
				desc      = "ONにするとログイン直後や狩りの最中に一瞬で流れてしまいがちな『オークション金庫（入札更新・落札・終了）』『バザー』『プレイヤーベンダーの売上報告』を自動で通知受信箱へ保護・記録します。",
				type      = "boolean",
				getValue  = function()
					return (not MC) or (MC.CaptureAuction ~= false)
				end,
				setValue  = function(val)
					if MC and MC.SetCaptureAuction then
						MC.SetCaptureAuction(val == true)
					end
				end,
			})
			table.insert(list, {
				key         = "OpenSysInfoFromConsole",
				label       = "④ PC情報・2GBメモリ診断を開く（GPU / 2GB上限監視）",
				shortDesc   = "Vulkan稼働判定・GPUスペック・OSプロセスメモリ(対2GB上限)＆多窓比較",
				desc        = "PC情報・2GBメモリ診断ガンプを開閉します（3Dタコメーターの『FPS・動作メーター』とは別ツール）。",
				type        = "action",
				actionText  = "診断を開く",
				actionStyle = "primary",
				onAction    = function()
					if Artemis.SystemInfo and Artemis.SystemInfo.ToggleWindow then
						Artemis.SystemInfo.ToggleWindow()
					end
				end,
			})
			table.insert(list, {
				key         = "OpenDebugConsole",
				label       = "⑤ デバッグコンソールを開く（状態診断・Lua実行）",
				shortDesc   = "エラー確認・メモリ/WindowData診断・ライブコマンド実行",
				desc        = "インゲーム・デバッグコンソールを開きます。コントロールバーを非表示にしている場合でもここからいつでも開けます。",
				type        = "action",
				actionText  = "Debugを開く",
				actionStyle = "default",
				onAction    = function()
					if Artemis.Debug and Artemis.Debug.ToggleConsole then
						Artemis.Debug.ToggleConsole()
					end
				end,
			})
			return list
		end

		-- subTab == "controlbar" ("上部コントロールバー")
		local curBarW = (Bar and Bar.GetCurrentBarWidth and Bar.GetCurrentBarWidth()) or 568
		local maxBarW = (Bar and Bar.GetEffectiveMaxBarWidth and Bar.GetEffectiveMaxBarWidth()) or (Bar and Bar.MAX_BAR_WIDTH) or 1000
		local barBtnLabels = {
			bag      = "Bag",
			pd       = "PD",
			props    = "ステータス",
			skills   = "スキル",
			map      = "Map",
			party    = "PT",
			guild    = "ギルド",
			hotbar   = "パレット",
			objhandle = "ハンドル",
			crest    = "Menu",
			tacho    = "FPS",
			va       = "VA",
			clock    = "時計",
			sysinfo  = "SysInfo",
			viewport = "画面枠",
			fun      = "手帳",
			agent    = "Agent",
			inbox    = "通知",
			debug    = "Debug",
			reload   = "Reload",
			settings = "設定",
			logout         = "ログアウト",
			instant_logout = "即時ログアウト",
		}
		local function makeBarPinGroupOption(optKey, titleStr, shortStr, itemIds, btnWidth, extraOpts)
			local opt = {
				key              = optKey,
				label            = titleStr,
				shortDesc        = shortStr,
				desc             = "ボタンをクリックすると、上部コントロールバーへの常設表示（ON: 緑 / OFF: 標準）を1クリックで切り替えられます。",
				type             = "string",
				choices          = itemIds,
				choiceBtnWidth   = tonumber(btnWidth) or 88,
				choiceBtnGap     = 4,
				choiceFontScale  = 0.78,
				getValue         = function() return "" end,
				isChoiceSelected = function(id)
					return (Bar and Bar.IsItemShown and Bar.IsItemShown(id)) == true
				end,
				getChoiceStyle   = function(_, isSelected)
					return isSelected and "success" or "default"
				end,
				setValue         = function(id)
					if Bar and Bar.SetItemShown and Bar.IsItemShown then
						Bar.SetItemShown(id, not Bar.IsItemShown(id), true)
					end
				end,
				formatChoice     = function(id, isSelected)
					local base = barBtnLabels[id] or tostring(id)
					return (isSelected and "✓ " or "□ ") .. base
				end,
			}
			if type(extraOpts) == "table" then
				for k, v in pairs(extraOpts) do
					opt[k] = v
				end
			end
			return opt
		end

		local barVisible = (not Bar) or (Bar.GetBarVisible and Bar.GetBarVisible() ~= false)
		local dockMode = (Bar and Bar.GetDockMode and Bar.GetDockMode()) or "top"
		local posLabel = "非表示"
		if barVisible then
			if dockMode == "top" then
				posLabel = "上中央"
			elseif dockMode == "bottom" then
				posLabel = "下中央"
			else
				posLabel = "自由配置"
			end
		end
		table.insert(list, {
			key             = "ControlBarPosition",
			label           = "① コントロールバーの表示 ＆ 配置",
			shortDesc       = string.format("現在横幅: %d / %d px  ｜  配置: %s（OFF時 0.00ms）", curBarW, maxBarW, posLabel),
			desc            = "コントロールバーを現在の画面枠（Viewport）の上中央／下中央へ自動センタリング配置するか、非表示にします。バーを直接ドラッグすると自由配置へ切り替わり、ボタン再押下でいつでも中央揃えへ復帰できます。",
			type            = "string",
			choices         = { "top", "bottom", "off" },
			choiceBtnWidth  = 84,
			choiceBtnGap    = 4,
			choiceFontScale = 0.80,
			getValue        = function()
				local vis = (not Bar) or (Bar.GetBarVisible and Bar.GetBarVisible() ~= false)
				if not vis then return "off" end
				return (Bar and Bar.GetDockMode and Bar.GetDockMode()) or "top"
			end,
			setValue        = function(val)
				if not Bar then return end
				if val == "off" then
					if Bar.SetBarVisible then
						Bar.SetBarVisible(false, true)
					end
				elseif Bar.SetDockMode then
					Bar.SetDockMode(val, true)
				end
			end,
			formatChoice    = function(c)
				if c == "top" then return "上に表示" end
				if c == "bottom" then return "下に表示" end
				return "非表示"
			end,
			getChoiceStyle  = function(c, isSelected)
				if isSelected then
					return (c == "off") and "danger" or "primary"
				end
				return "default"
			end,
		})
		table.insert(list, {
			key             = "ControlBarStyleAndReset",
			label           = "② 表示スタイル ＆ 初期構成復元",
			shortDesc       = "アイコンのみ切替・標準11項目へ戻す",
			desc            = "コントロールバーのボタン表示モード（文字＋3Dアイコン ／ 3Dアイコンのみ）を切り替えます。右の［標準11項目に戻す］で初期おすすめ構成（メニュー / PD / ステータス / スキル / マップ / ギルド / パレット / ハンドル / VA / 通知 / ログアウト）へ戻せます。",
			type            = "choice_action",
			choices         = { "text_icon", "icon_only" },
			choiceBtnWidth  = 114,
			choiceBtnGap    = 4,
			choiceFontScale = 0.78,
			getValue        = function()
				return (Bar and Bar.GetIconOnlyMode and Bar.GetIconOnlyMode()) and "icon_only" or "text_icon"
			end,
			setValue        = function(val)
				if Bar and Bar.SetIconOnlyMode then
					Bar.SetIconOnlyMode(val == "icon_only", true)
				end
			end,
			formatChoice    = function(c)
				if c == "icon_only" then return "アイコンのみ" end
				return "文字＋アイコン"
			end,
			actionText      = "標準11項目に戻す",
			actionBtnWidth  = 124,
			actionFontScale = 0.78,
			actionStyle     = "default",
			onAction        = function()
				if Bar and Bar.ResetItemsToDefault then
					Bar.ResetItemsToDefault()
				end
			end,
		})
		table.insert(list, makeBarPinGroupOption(
			"BarPinGroup1",
			"③ 日常ウィンドウ (9項目)",
			"PD・ステータス・スキル・マップ・ギルド・パレット・ハンドル・カバン・PT",
			{ "pd", "props", "skills", "map", "guild", "hotbar", "objhandle", "bag", "party" },
			116,
			{ choiceRows = 2, choicePerRow = 5, choiceBtnGap = 6 }
		))
		table.insert(list, makeBarPinGroupOption(
			"BarPinGroup2",
			"④ メニュー・監視・時計 (5項目)",
			"メニュー・FPS・VA監視・天体時計・PC情報",
			{ "crest", "tacho", "va", "clock", "sysinfo" },
			72
		))
		table.insert(list, makeBarPinGroupOption(
			"BarPinGroup3",
			"⑤ 画面・手帳・機能 (4項目)",
			"フィールド枠・ツール・エージェント・通知",
			{ "viewport", "fun", "agent", "inbox" },
			88
		))
		table.insert(list, makeBarPinGroupOption(
			"BarPinGroup4",
			"⑥ システム操作 (5項目)",
			"デバッグ・リロード・設定・ログアウト・即時ログアウト",
			{ "debug", "reload", "settings", "logout", "instant_logout" },
			116,
			{ choiceRows = 2, choicePerRow = 3, choiceBtnGap = 6 }
		))
		return list
	end

	if catId == "Status" or catId == "BagEquipHotbar" or (catId == "HpPartyPet" and ((SM.ActiveSubTabs and SM.ActiveSubTabs.HpPartyPet) or "hud") == "hud") then
		local subTab
		if catId == "BagEquipHotbar" then
			subTab = (SM.ActiveSubTabs and SM.ActiveSubTabs.BagEquipHotbar) or "hotbar"
		elseif catId == "HpPartyPet" then
			subTab = "hud"
		else
			subTab = (SM.ActiveSubTabs and SM.ActiveSubTabs.Status) or "hud"
		end
		local CH = Artemis.CombatHUD
		local HM = Artemis.HotbarManager

		if subTab == "autotarget" then
			local AT = Artemis and Artemis.AutoTarget
			table.insert(list, {
				key       = "AutoTargetEnabled",
				label     = "① 呪文オート発動を有効にする（Action 5702）",
				shortDesc = "射程外でも詠唱開始し、射程内に入った瞬間に自動発動",
				desc      = "魔法スロット（Current / Cursor / ObjectID 指定）を射程外でも詠唱待機できるようにし、対象が射程内に入った瞬間に自動発動します（地面指定・対象不要呪文は除外）。ホットバーの『呪文オート発動切替』アイコンからも即時ON/OFFできます（※Pro対人の『対人・優先敵オート切替』とは別機能）。",
				type      = "boolean",
				getValue  = function() return (AT and AT.Enabled == true) end,
				setValue  = function(val)
					if AT then
						if val == true then AT.Enable(false) else AT.Disable(false) end
					end
				end,
			})
			table.insert(list, {
				key       = "AutoTargetRangeProt",
				label     = "② 射程外保護（射程内に入るまで自動発動を待機）",
				shortDesc = "全8魔法系統の正確な射程テーブルに基づき射程外での空撃ちを防止",
				desc      = "対象が呪文の最大射程外にいる間はカーソルを自動発動せず待機し、射程内に入った瞬間に発動します。",
				type      = "boolean",
				getValue  = function() return not (AT and AT.EnableRangeProtection == false) end,
				setValue  = function(val)
					if AT then AT.EnableRangeProtection = (val == true); AT.SaveSettings() end
				end,
			})
			table.insert(list, {
				key       = "AutoTargetReduceRange1",
				label     = "③ 射程 -1 マス安全マージン",
				shortDesc = "移動中のラグによる射程外不発を防ぐため射程を1タイル手前に調整",
				desc      = "相手が走り去る際の回線遅延による射程外ミスを防ぐため、自動発動の判定距離を最大射程より1マス短く設定します。",
				type      = "boolean",
				getValue  = function() return not (AT and AT.ReduceRangeByOne == false) end,
				setValue  = function(val)
					if AT then AT.ReduceRangeByOne = (val == true); AT.SaveSettings() end
				end,
			})
			table.insert(list, {
				key       = "AutoTargetDeadProt",
				label     = "④ 死亡・無敵ターゲット保護（蘇生魔法は自動許可）",
				shortDesc = "死亡済み対象や無敵NPCへの無駄撃ちを防止（Resurrectionのみ死亡対象を許可）",
				desc      = "対象が死亡している場合や無敵属性（黄色）の相手への攻撃魔法の自動発動を防止します。Resurrection は逆に死亡対象のみ自動許可します。",
				type      = "boolean",
				getValue  = function() return not (AT and AT.EnableDeadProtection == false) end,
				setValue  = function(val)
					if AT then AT.EnableDeadProtection = (val == true); AT.SaveSettings() end
				end,
			})
			table.insert(list, {
				key       = "AutoTargetNotoProt",
				label     = "⑤ 青・緑・PT・自ペットへの攻撃魔法誤爆保護",
				shortDesc = "青ネーム・ギルド緑・パーティメンバー・自ペットへの有害魔法自動発動をブロック",
				desc      = "攻撃魔法のカーソル待機中に、青ネーム（Innocent）・緑ネーム（Friend）・パーティメンバー・自分のペットへ誤って自動発動する事故を防止します。",
				type      = "boolean",
				getValue  = function() return not (AT and AT.EnableNotoProtection == false) end,
				setValue  = function(val)
					if AT then AT.EnableNotoProtection = (val == true); AT.SaveSettings() end
				end,
			})
			table.insert(list, {
				key       = "AutoTargetReEngager",
				label     = "⑥ 射程外ロスト後のターゲット自動再捕捉（18マス復帰）",
				shortDesc = "画面外へ逃げたターゲットが18タイル内へ戻った瞬間に自動で再選択",
				desc      = "現在のターゲットが18タイル外へ離れて見失った場合でも、再び18タイル内へ戻った瞬間に自動でターゲットを再捕捉します（手動『現在タゲ解除』時は再捕捉しません）。",
				type      = "boolean",
				getValue  = function() return not (AT and AT.EnableReEngager == false) end,
				setValue  = function(val)
					if AT then AT.EnableReEngager = (val == true); AT.SaveSettings() end
				end,
			})
			return list
		end

		if subTab == "hotbar" then
			table.insert(list, {
				key       = "ShowAllHotbars",
				label     = "① ホットバーを画面に表示する（OFFでログイン時も非表示）",
				shortDesc = "全ホットバーの画面表示ON/OFF（非表示でもキー割当・RG動作は有効）",
				desc      = "OFFにするとすべてのホットバーを画面上から非表示にし、次回ログイン時や /reloadui 時も非表示のまま維持します。非表示中でも割り当てたショートカットキーおよび予備ゲート(RG)の内部実行は100%機能します。",
				type      = "boolean",
				getValue  = function()
					return not (HotbarSystem and HotbarSystem.AreHotbarsHidden and HotbarSystem.AreHotbarsHidden())
				end,
				setValue  = function(val)
					if HotbarSystem and HotbarSystem.SetAllHotbarsHidden then
						HotbarSystem.SetAllHotbarsHidden(val ~= true)
					end
				end,
			})
			table.insert(list, {
				key        = "ToggleAllHotbarsLock",
				label      = "② 全ホットバーの一括ロック切替",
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
				label     = "③ 全ホットバーの表示サイズ倍率",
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
				label      = "④ クイックパレット",
				shortDesc  = "ホットバー管理・スキル/マクロ・全8系統呪文一覧",
				desc       = "クイックパレット（ホットバー作成・削除・一括管理、スキル・アクション・マクロ・全8系統の呪文一覧）を開閉します。",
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

		-- Sub-tab "hud": MobilesOnScreen, MobileHealthBar, TargetWindow (PetWindow moved to petlore)
		table.insert(list, {
			key       = "ShowMobilesOnScreen",
			label     = "① 移動ターゲットドック（MobilesOnScreen）全体の表示",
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
		table.insert(list, {
			key         = "MonsterNameReplacerMaster",
			label       = "⑩ モンスター名の日本語置換・辞書管理",
			shortDesc   = "英語のモンスター名・死体名を辞書で日本語名のみへシンプル置換",
			desc        = "Config/monster_names.txt およびゲーム内右クリック登録（monster_names_ingame.txt）を用いて、移動ターゲットドック・頭上表示・オブジェクトハンドル・ターゲットHUD・単体HPバーのモンスター名を日本語名へ置換します。※ON/OFF自体はキャラ個別、辞書登録内容はPC内の全UOアカウント・全キャラ共通です。",
			type        = "boolean",
			getValue    = function()
				return (Artemis.MonsterNameReplacer ~= nil) and (Artemis.MonsterNameReplacer.IsEnabled() == true)
			end,
			setValue    = function(val)
				if Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.SetEnabled then
					Artemis.MonsterNameReplacer.SetEnabled(val == true)
				end
			end,
			actionText  = "辞書管理を開く",
			actionStyle = "primary",
			onAction    = function()
				if Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.OpenWindow then
					Artemis.MonsterNameReplacer.OpenWindow()
				end
			end,
		})
		return list
	end

	if catId == "ChatLog"
		or (catId == "ViewEffects" and ((SM.ActiveSubTabs and SM.ActiveSubTabs.ViewEffects) == "overhead"))
		or (catId == "OverheadFxView" and ((((SM.ActiveSubTabs and SM.ActiveSubTabs.OverheadFxView) or "overhead") == "overhead")
			or ((SM.ActiveSubTabs and SM.ActiveSubTabs.OverheadFxView) == "handle")))
	then
		local uiSet  = (SystemData and SystemData.Settings and SystemData.Settings.Interface) or {}
		local go     = (SystemData and SystemData.Settings and SystemData.Settings.GameOptions) or {}
		local flt    = (SystemData and SystemData.Settings and SystemData.Settings.ObjectHandleFilter) or {}
		local isHandleSubTab = (catId == "OverheadFxView" and (SM.ActiveSubTabs and SM.ActiveSubTabs.OverheadFxView) == "handle")
		local subTab = isHandleSubTab and "handle" or (SM.OverheadTargetGroup or (SM.ActiveSubTabs and SM.ActiveSubTabs.ChatLog) or "self")
		if not isHandleSubTab and subTab == "handle" then
			subTab = "self"
			SM.OverheadTargetGroup = "self"
		end

		if not isHandleSubTab then
			table.insert(list, {
				key             = "OverheadTargetGroupSelector",
				label           = "★ 設定対象の切り替え（頭上表示）",
				shortDesc       = "対象別カテゴリを切替（4種）",
				desc            = "設定したい対象グループ（自分・他プレイヤー・モンスター/NPC・頭上共通）を切り替えます。※Ctrl+Shiftオブジェクトハンドルは『ハンドル』タブまたはミニバー右クリックから設定できます。",
				type            = "string",
				noAutoNum       = true,
				choices         = { "self", "player", "npc", "common" },
				choiceBtnWidth  = 80,
				choiceBtnGap    = 5,
				choiceFontScale = 0.78,
				getValue        = function()
					return SM.OverheadTargetGroup or "self"
				end,
				setValue        = function(val)
					local g = tostring(val or "self")
					SM.OverheadTargetGroup = g
					if SM.ActiveSubTabs then
						SM.ActiveSubTabs.ChatLog = g
					end
					SM.ActivePages = SM.ActivePages or {}
					SM.ActivePages["OverheadFxView:overhead:" .. g] = 1
				end,
				formatChoice    = function(c)
					if c == "player" then return "他PC" end
					if c == "npc"    then return "NPC・敵" end
					if c == "common" then return "頭上共通" end
					return "自分"
				end,
			})
		end

		local fDynamic = (flt.eDynamicFilter ~= nil)   and flt.eDynamicFilter   or 0
		local fCorpse  = (flt.eCorpseFilter ~= nil)    and flt.eCorpseFilter    or 1
		local fNPC     = (flt.eNPCFilter ~= nil)       and flt.eNPCFilter       or 2
		local fMobile  = (flt.eMobileFilter ~= nil)    and flt.eMobileFilter    or 4
		local fItems   = (flt.eItemsOnlyFilter ~= nil) and flt.eItemsOnlyFilter or 5

		local formatSpellMode = function(c)
			local v = tonumber(c) or 2
			if v <= 0 then return "非表示" end
			if v == 1 then return "呪文を表示" end
			if v == 3 then return "呪文名を表示" end
			return "両方併記"
		end
		local formatNameMode = function(c)
			local v = tonumber(c) or 1
			if v <= 0 then return "非表示" end
			if v >= 2 then return "常時" end
			return "接近時"
		end
		local formatBaseOffsetY = function(c)
			local v = math.floor((tonumber(c) or 0) + 0.5)
			if v == 0 then
				return "頭上 (0)"
			elseif v > 0 then
				return string.format("頭の上 (+%d)", v)
			elseif v >= -28 then
				return string.format("頭付近 (%d)", v)
			elseif v >= -58 then
				return string.format("胴体 (%d)", v)
			end
			return string.format("足元 (%d)", v)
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
				key             = "SelfSpellMode",
				label           = "② 呪文詠唱の頭上表示（自分）",
				shortDesc       = "非表示 / 呪文を表示 / 呪文名を表示 / 両方併記（常に詠唱時間連動）",
				desc            = "自分が呪文を唱えた際の頭上表記を『非表示 / 呪文を表示 (例: Obsu Vulni) / 呪文名を表示 (例: Close Wounds・括弧なし) / 両方併記 (例: Obsu Vulni [Close Wounds])』の4択から選択します。表示時間は常に詠唱時間に連動します。",
				type            = "number",
				choices         = { 0, 1, 3, 2 },
				choiceBtnWidth  = 94,
				choiceBtnGap    = 4,
				choiceFontScale = 0.75,
				getValue        = function()
					local v = OverheadText and OverheadText.GetGroupSetting and OverheadText.GetGroupSetting("self", "spellMode")
					return (v ~= nil) and tonumber(v) or 2
				end,
				setValue        = function(val)
					if OverheadText and OverheadText.SetGroupSetting then
						OverheadText.SetGroupSetting("self", "spellMode", tonumber(val) or 0)
					end
				end,
				formatChoice    = formatSpellMode,
			})
			table.insert(list, {
				key            = "SelfNameMode",
				label          = "③ 自分の名前を頭上表示",
				shortDesc      = "自キャラへのキャラクター名常時表示",
				desc           = "UO標準では非表示になっている自分自身のキャラクター名を、自キャラの頭上に常時表示します。",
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
			table.insert(list, {
				key       = "SelfHPBar",
				label     = "④ 頭上HPバーの表示（自分）",
				shortDesc = "自キャラ頭上にスリムな1段HPバー（7px）を追従表示",
				desc      = "自キャラの頭上にコンパクトな1段HPバー（高さ7px）を追従表示します。毒（緑）・モータル（黄）状態でもHP色が即時変化します。※表示位置は『頭上共通』タブで一括調整できます。",
				type      = "boolean",
				getValue  = function()
					local v = OverheadText and OverheadText.GetGroupSetting and OverheadText.GetGroupSetting("self", "statusMode")
					return (tonumber(v) or 0) > 0
				end,
				setValue  = function(val)
					if OverheadText and OverheadText.SetGroupSetting then
						OverheadText.SetGroupSetting("self", "statusMode", (val == true) and 1 or 0)
					end
				end,
			})
			local selfSpellMode  = (OverheadText and OverheadText.GetGroupSetting and tonumber(OverheadText.GetGroupSetting("self", "spellMode"))) or 2
			local selfCastLocked = (selfSpellMode ~= 2 and selfSpellMode ~= 3)
			table.insert(list, {
				key           = "SelfCastBar",
				label         = "⑤ 頭上「詠唱中ゲージ」の表示（自分）",
				shortDesc     = selfCastLocked and "※『呪文名を表示』または『両方併記』のとき有効" or "呪文詠唱の進捗バーと残り秒数を自キャラ頭上に表示",
				desc          = "呪文詠唱開始（武士道・忍術の詠唱技を含む）から完了までの進捗ゲージと残り秒数を自キャラのFC値を反映して頭上に表示します。詠唱妨害（Fizzle）時は赤フラッシュで通知します（※②が『呪文名を表示』または『両方併記』のときのみ有効。非表示・呪文のみ選択時も内部トラッキングは維持されます）。",
				locked        = selfCastLocked,
				lockedText    = "無効 (連動)",
				strikethrough = selfCastLocked,
				type          = "boolean",
				getValue      = function()
					return not (OverheadText and OverheadText.GetGroupSetting and OverheadText.GetGroupSetting("self", "castBar") == false)
				end,
				setValue      = function(val)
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
				label     = "① 頭上チャットの表示（他PC）",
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
				key             = "PlayerSpellMode",
				label           = "② 呪文詠唱の頭上表示（他PC）",
				shortDesc       = "非表示 / 呪文を表示 / 呪文名を表示 / 両方併記（常に詠唱時間連動）",
				desc            = "自分以外のプレイヤーが唱えた呪文の頭上表記を『非表示 / 呪文を表示 / 呪文名を表示（括弧なし） / 両方併記』の4択から選択します。表示時間は常に詠唱時間に連動します。",
				type            = "number",
				choices         = { 0, 1, 3, 2 },
				choiceBtnWidth  = 94,
				choiceBtnGap    = 4,
				choiceFontScale = 0.75,
				getValue        = function()
					local v = OverheadText and OverheadText.GetGroupSetting and OverheadText.GetGroupSetting("player", "spellMode")
					return (v ~= nil) and tonumber(v) or 2
				end,
				setValue        = function(val)
					if OverheadText and OverheadText.SetGroupSetting then
						OverheadText.SetGroupSetting("player", "spellMode", tonumber(val) or 0)
					end
				end,
				formatChoice    = formatSpellMode,
			})
			table.insert(list, {
				key            = "PlayerNameMode",
				label          = "③ 他プレイヤー名の頭上表示",
				shortDesc      = "他プレイヤー＆他人のペット名表示（非表示 / 接近時 / 常時）",
				desc           = "自分以外のプレイヤーおよび他プレイヤーのペット・召喚生物の名前表示モード（非表示 / 接近時のみフェード表示 / 常時表示）を切り替えます。自分のペット・モンスター・街NPCの名前は影響を受けません。",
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
			table.insert(list, {
				key       = "PlayerHPBar",
				label     = "④ 頭上HPバーの表示（他PC）",
				shortDesc = "他プレイヤー頭上にスリムな1段HPバー（7px）を追従表示",
				desc      = "周囲のプレイヤー（パーティ・味方・敵対プレイヤー）にリアルタイムHPゲージ（7px）を追従表示します。毒（緑）・モータル（黄）状態にも連動します。※表示位置は『頭上共通』タブで一括調整できます。",
				type      = "boolean",
				getValue  = function()
					return (OverheadText and OverheadText.GetGroupSetting and OverheadText.GetGroupSetting("player", "hpBar")) == true
				end,
				setValue  = function(val)
					if OverheadText and OverheadText.SetGroupSetting then
						OverheadText.SetGroupSetting("player", "hpBar", val == true)
					end
				end,
			})
			local playerSpellMode  = (OverheadText and OverheadText.GetGroupSetting and tonumber(OverheadText.GetGroupSetting("player", "spellMode"))) or 2
			local playerCastLocked = (playerSpellMode ~= 2 and playerSpellMode ~= 3)
			table.insert(list, {
				key           = "PlayerCastBar",
				label         = "⑤ 頭上「詠唱中ゲージ」の表示（他PC）",
				shortDesc     = playerCastLocked and "※『呪文名を表示』または『両方併記』のとき有効" or "他プレイヤーの呪文詠唱進捗バーを頭上に表示",
				desc          = "自分以外のプレイヤーがパワーワードを詠唱した際、呪文名と標準FC速度に基づく詠唱進捗ゲージを頭上に表示します（※②が『呪文名を表示』または『両方併記』のときのみ有効。非表示・呪文のみ選択時も Pro 妨害検知等の内部トラッキングは維持されます）。",
				locked        = playerCastLocked,
				lockedText    = "無効 (連動)",
				strikethrough = playerCastLocked,
				type          = "boolean",
				getValue      = function()
					return not (OverheadText and OverheadText.GetGroupSetting and OverheadText.GetGroupSetting("player", "castBar") == false)
				end,
				setValue      = function(val)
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
				label     = "① 頭上チャットの表示（NPC・敵）",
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
				key             = "NpcSpellMode",
				label           = "② 呪文詠唱の頭上表示（NPC・敵）",
				shortDesc       = "非表示 / 呪文を表示 / 呪文名を表示 / 両方併記（常に詠唱時間連動）",
				desc            = "魔法を使うモンスターやNPCが唱えた呪文の頭上表記を『非表示 / 呪文を表示 / 呪文名を表示（括弧なし） / 両方併記』の4択から選択します。",
				type            = "number",
				choices         = { 0, 1, 3, 2 },
				choiceBtnWidth  = 94,
				choiceBtnGap    = 4,
				choiceFontScale = 0.75,
				getValue        = function()
					local v = OverheadText and OverheadText.GetGroupSetting and OverheadText.GetGroupSetting("npc", "spellMode")
					return (v ~= nil) and tonumber(v) or 2
				end,
				setValue        = function(val)
					if OverheadText and OverheadText.SetGroupSetting then
						OverheadText.SetGroupSetting("npc", "spellMode", tonumber(val) or 0)
					end
				end,
				formatChoice    = formatSpellMode,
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
			table.insert(list, {
				key       = "NpcHPBar",
				label     = "④ 頭上HPバーの表示（NPC・敵）",
				shortDesc = "モンスター・ペット頭上にスリムな1段HPバー（7px）を追従表示",
				desc      = "モンスターやペット・戦闘NPCにリアルタイムHPゲージ（7px）を追従表示します（街の黄色ネーム無敵NPCは視界を邪魔しないよう自動除外されます）。※表示位置は『頭上共通』タブで一括調整できます。",
				type      = "boolean",
				getValue  = function()
					return (OverheadText and OverheadText.GetGroupSetting and OverheadText.GetGroupSetting("npc", "hpBar")) == true
				end,
				setValue  = function(val)
					if OverheadText and OverheadText.SetGroupSetting then
						OverheadText.SetGroupSetting("npc", "hpBar", val == true)
					end
				end,
			})
			table.insert(list, {
				key       = "NpcShowCorpseNames",
				label     = "⑤ 死体名の自動表示",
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
				shortDesc  = "15%（クリア半透明）〜 95%（ほぼ不透明） ※標準75%",
				desc       = "オブジェクトハンドルプレート背景の不透明度を 15% 〜 95%（標準 75%＝25%透過）で調整します。密集地でハンドル同士が重なっても背後の文字を遮蔽し、手前の名前をくっきり判読できます。",
				type       = "slider",
				min        = 15,
				max        = 95,
				step       = 5,
				defaultVal = 75,
				minHint    = "◀ 15% 薄め",
				maxHint    = "95% 濃色 ▶",
				resetText  = "標準",
				getValue   = function()
					return (ObjectHandleWindow and ObjectHandleWindow.GetBgAlphaPct and ObjectHandleWindow.GetBgAlphaPct()) or 75
				end,
				setValue   = function(val)
					if ObjectHandleWindow and ObjectHandleWindow.SetBgAlphaPct then
						ObjectHandleWindow.SetBgAlphaPct(val)
					end
				end,
				formatValue = function(val)
					return string.format("%d%%", math.floor((tonumber(val) or 75) + 0.5))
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
				choiceBtnWidth = 64,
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
			table.insert(list, {
				key         = "ObjectHandleKeywordFilter",
				label       = "⑨ キーワードフィルタ（カスタム 3 スロット）",
				shortDesc   = (ObjectHandleWindow and ObjectHandleWindow.GetKeywordSummaryText and ObjectHandleWindow.GetKeywordSummaryText())
					or "3スロットに複数キーワード（OR / -除外）を登録して抽出",
				desc        = "任意のキーワード（カンマ・読点・改行区切りで複数 OR 指定、先頭『-』で除外 NOT 指定）を最大 3 スロットまで登録し、死体・モバイル・アイテム・箱を横断して一致するオブジェクトハンドルだけを抽出表示します。クイックバーの［指定1〜3］ボタン（左クリックで ON / スロット切替・右クリックで編集）からも即時操作できます。",
				type        = "action",
				actionText  = "キーワード編集...",
				actionStyle = (ObjectHandleWindow and ObjectHandleWindow.KeywordFilterOnly == true) and "primary" or "default",
				onAction    = function()
					if ObjectHandleWindow and ObjectHandleWindow.OpenKeywordEditor then
						ObjectHandleWindow.OpenKeywordEditor()
					end
				end,
			})
			return list
		end

		-- subTab == "common" ("頭上共通" — BUG-125 / BUG-126 unified baseline & single scale)
		table.insert(list, {
			key         = "OverheadBaseOffsetY",
			label       = "① 頭上表示の上下基準位置（全対象共通）",
			shortDesc   = "足元(-80)〜頭の上(+40)で一括調整",
			desc        = "HPバー・名前・詠唱中ゲージ・呪文/発言のすべてを1か所の基準位置（-80〜+40・標準 0）から下→上へ自動で綺麗に積み上げます。表示ONの要素だけを隙間なく自動整列し、右の『標準』ボタンで即リセットできます。",
			type        = "slider",
			min         = -80,
			max         = 40,
			step        = 2,
			defaultVal  = 0,
			minHint     = "◀ 足元",
			maxHint     = "頭の上 ▶",
			resetText   = "標準",
			getValue    = function()
				return (OverheadText and OverheadText.GetBaseOffsetY and OverheadText.GetBaseOffsetY()) or 0
			end,
			setValue    = function(val)
				if OverheadText and OverheadText.SetBaseOffsetY then
					OverheadText.SetBaseOffsetY(val)
				end
			end,
			formatValue = formatBaseOffsetY,
		})
		table.insert(list, {
			key            = "OverheadScalePct",
			label          = "② 頭上表示のサイズ倍率（全要素共通）",
			shortDesc      = "名前・HPバー・詠唱ゲージ・発言・ダメージを一括拡縮",
			desc           = "頭上のキャラクター名・HPバー・詠唱中ゲージ・呪文/通常発言・ダメージ数字のすべてを同じ倍率（80% 〜 130%）で一括調整します。名前とバーの比率・間隔が常に一定に保たれます。",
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
		table.insert(list, {
			key       = "OverheadChatFadeDelay",
			label     = "③ 頭上チャット（通常発言）の表示時間",
			shortDesc = "通常発言・エモートのみに適用（呪文は常に詠唱時間連動）",
			desc      = "キャラクター頭上に表示された通常発言（Say）・エモートが自動的に消えるまでの秒数（5秒 / 10秒 / 30秒 / 60秒）を切り替えます。※通常発言のみに適用され、呪文詠唱の表示時間には影響しません。",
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
			key       = "OverheadClickableNames",
			label     = "⑥ 頭上の名前をクリックで選択する",
			shortDesc = "OFF にすると頭上の名前文字がクリック透過になり、背後の石・宝箱・NPC を誤クリックしません",
			desc      = "キャラクター・NPC の頭上に表示される名前テキストをクリックしてターゲット選択／ダブルクリック／HPバー引き出しができるようにします。OFF にすると名前テキストは完全にクリック透過となり、市政ストーンや宝箱・ドア等に名前が重なっても背後のオブジェクトをそのままクリックできます（ON 時でも背後にアイテムのツールチップが出ている場合は背後オブジェクトを優先します）。",
			type      = "boolean",
			getValue  = function()
				return (OverheadText and OverheadText.clickableNames) ~= false
			end,
			setValue  = function(val)
				if OverheadText and OverheadText.SetClickableNames then
					OverheadText.SetClickableNames(val == true)
				end
			end,
		})
		local MA = Artemis and Artemis.MobileArrow
		table.insert(list, {
			key               = "EnableMobileArrow",
			keepTogetherGroup = "MobileArrowGroup",
			label             = "⑦ HPバーホバー時の頭上矢印（MobileArrow）",
			shortDesc         = "バーへマウスを合わせると対象の頭上に悪名色の矢印を表示（既定 OFF）",
			desc              = "【既定: OFF】個別HPバー・ペットウィンドウ・移動ターゲットドック・パーティHPバーにマウスカーソルを合わせている間、フィールド上の対象キャラクターの頭上に悪名色のアニメーション矢印を表示します（クリック不要・公式 Default UI の MobileArrow 相当）。混戦時のペットやボス位置確認に便利です。OFF にすると表示中の矢印も即座に非表示になります。",
			type              = "boolean",
			getValue          = function()
				return (MA and MA.IsEnabled and MA.IsEnabled()) == true
			end,
			setValue          = function(val)
				if MA and MA.SetEnabled then
					MA.SetEnabled(val == true)
				end
			end,
		})
		table.insert(list, {
			key               = "MobileArrowStyle",
			keepTogetherGroup = "MobileArrowGroup",
			label             = "⑧ 頭上矢印のスタイル（全 5 種類）",
			shortDesc         = "公式 Default + 高視認 4 種（結晶 / V字 / 槍 / 照準）から選択",
			desc              = "頭上矢印の見た目を 5 種類からリアルタイムに切り替えます。全スタイルとも白銀ベース＋黒枠の 32bit 無圧縮 BGRA テクスチャで、悪名色（青・緑・灰・橙・赤・黄）へ鮮やかに着色されます。",
			type              = "choice",
			choices           = { "default", "crystal", "chevron", "spear", "beacon" },
			choiceBtnWidth    = 64,
			choiceBtnGap      = 3,
			choiceFontScale   = 0.72,
			getValue          = function()
				return (MA and MA.GetStyle and MA.GetStyle()) or "default"
			end,
			setValue          = function(val)
				if MA and MA.SetStyle then
					MA.SetStyle(val)
				end
			end,
			formatChoice      = function(c)
				if c == "crystal" then return "②結晶" end
				if c == "chevron" then return "③V字" end
				if c == "spear"   then return "④槍" end
				if c == "beacon"  then return "⑤照準" end
				return "①公式"
			end,
			formatChoiceTooltip = function(c)
				if c == "default" then
					return "【① Default（公式・既定）】\n公式 Default UI 準拠の 36 コマ回転矢印（2 の累乗 32bit BGRA リパック版）。細身で控えめな定番スタイル。"
				elseif c == "crystal" then
					return "【② クリスタル（結晶）】\n縦コンパクトな宝石カット形状で頭上文字を邪魔せず、暗所・明所ともにくっきり映えます。"
				elseif c == "chevron" then
					return "【③ ダブルシェブロン（V字）】\n太めの 2 段 V 字＋脈動強調で、混戦・EV・範囲魔法の中でも最速で視認できます。"
				elseif c == "spear" then
					return "【④ アルテミス・スピア（槍）】\n三日月クレスト＋槍先のクラシック意匠。UO の世界観に馴染みつつ高い視認性を両立します。"
				elseif c == "beacon" then
					return "【⑤ ビーコンピン（照準）】\n照準リング＋矢印＋ロックオンパルスで、密集したペットやボスをピンポイントで指し示します。"
				end
				return ""
			end,
		})
		table.insert(list, {
			key               = "MobileArrowScale",
			keepTogetherGroup = "MobileArrowGroup",
			label             = "⑨ 頭上矢印のサイズ倍率",
			shortDesc         = "解像度や視認性の好みに合わせて 4 段階で拡縮",
			desc              = "頭上矢印の表示サイズを 4 段階（小 0.28x / 標準 0.40x / 大 0.55x / 特大 0.70x）で調整します。変更すると表示中の矢印へ即座に反映されます。",
			type              = "choice",
			choices           = { "small", "normal", "large", "xlarge" },
			choiceBtnWidth    = 62,
			choiceBtnGap      = 4,
			choiceFontScale   = 0.76,
			getValue          = function()
				return (MA and MA.GetScalePreset and MA.GetScalePreset()) or "normal"
			end,
			setValue          = function(val)
				if MA and MA.SetScalePreset then
					MA.SetScalePreset(val)
				end
			end,
			formatChoice      = function(c)
				if c == "small"  then return "小" end
				if c == "large"  then return "大" end
				if c == "xlarge" then return "特大" end
				return "標準"
			end,
			formatChoiceTooltip = function(c)
				if c == "small"  then return "小サイズ（0.28x）：頭上文字や周囲を邪魔しにくい控えめサイズ" end
				if c == "normal" then return "標準サイズ（0.40x・既定）：公式 Default UI と同等のバランスサイズ" end
				if c == "large"  then return "大サイズ（0.55x）：混戦や高解像度ディスプレイで見つけやすいサイズ" end
				if c == "xlarge" then return "特大サイズ（0.70x）：ボス湧きや密集地でも瞬時に見失わない最大サイズ" end
				return ""
			end,
		})
		table.insert(list, {
			key               = "MobileArrowHoldSec",
			keepTogetherGroup = "MobileArrowGroup",
			label             = "⑩ ホバー解除後の余韻ホールド時間",
			shortDesc         = "カーソルを外した後も指定秒数だけ残像フェード表示",
			desc              = "HP バーからマウスカーソルを離した後、頭上矢印をすぐ消さずに指定秒数（0〜3 秒・既定 1 秒）だけ保持し、後半 40% で滑らかにフェードアウトします。バーから戦場へ視線を移す際に対象を見失いにくくなります（終了後は完全 0.00ms/F）。",
			type              = "number",
			choices           = { 0, 1, 2, 3 },
			choiceBtnWidth    = 56,
			choiceBtnGap      = 4,
			choiceFontScale   = 0.76,
			getValue          = function()
				return (MA and MA.GetHoldSec and MA.GetHoldSec()) or 1
			end,
			setValue          = function(val)
				if MA and MA.SetHoldSec then
					MA.SetHoldSec(tonumber(val) or 0)
				end
			end,
			formatChoice      = function(c)
				return string.format("%d秒", tonumber(c) or 0)
			end,
		})
		table.insert(list, {
			key               = "MobileArrowFarGuide",
			keepTogetherGroup = "MobileArrowGroup",
			label             = "⑪ 遠距離・画面外の方向ガイド（距離閾値）",
			shortDesc         = "一定距離以上・画面外の対象のみ自キャラ周囲に方向矢印を表示",
			desc              = "ホバー（または余韻ホールド）中の対象が指定マス数以上離れているか画面外にいる場合のみ、自キャラ周囲に 360 度方向矢印と方角・距離（例：北東 14マス）を表示します。近距離＆画面内では一切表示されないため画面を邪魔しません（PT 追跡矢印とも完全別枠で非競合）。",
			type              = "number",
			choices           = { 0, -1, 8, 10, 12 },
			choiceBtnWidth    = 58,
			choiceBtnGap      = 3,
			choiceFontScale   = 0.72,
			getValue          = function()
				return (MA and MA.GetFarGuideThreshold and MA.GetFarGuideThreshold()) or 10
			end,
			setValue          = function(val)
				if MA and MA.SetFarGuideThreshold then
					MA.SetFarGuideThreshold(tonumber(val) or 0)
				end
			end,
			formatChoice      = function(c)
				local n = tonumber(c) or 0
				if n == 0  then return "OFF" end
				if n == -1 then return "画面外" end
				if n == 10 then return "10マス+" end
				return string.format("%d+", n)
			end,
			formatChoiceTooltip = function(c)
				local n = tonumber(c) or 0
				if n == 0  then return "OFF：遠距離・画面外の方向ガイドを表示しません（頭上矢印のみ）" end
				if n == -1 then return "画面外のみ：対象が画面外に出ているときだけ自キャラ周囲に方向ガイドを表示" end
				return string.format("%dマス以上または画面外：近距離では非表示にし、%dマス以上離れた対象や画面外の対象のみ方向ガイドを表示", n, n)
			end,
		})
		table.insert(list, {
			key               = "MobileArrowCurrentTarget",
			keepTogetherGroup = "MobileArrowGroup",
			label             = "⑫ 現在ターゲット中にも頭上矢印を常時表示",
			shortDesc         = "ホバーしていない間も現在ターゲット対象の頭上へ矢印を表示（既定 OFF）",
			desc              = "【既定: OFF】ON にすると、HP バーをホバーしていない間も現在のターゲット対象（自キャラ除外）の頭上に矢印を常時表示します。バーホバー時はホバー先が最優先され、解除後に現在ターゲットへ自動復帰します（※現在ターゲット常時表示では方向ガイドは出しません）。",
			type              = "boolean",
			getValue          = function()
				return (MA and MA.IsCurrentTargetEnabled and MA.IsCurrentTargetEnabled()) == true
			end,
			setValue          = function(val)
				if MA and MA.SetCurrentTargetEnabled then
					MA.SetCurrentTargetEnabled(val == true)
				end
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
			shortDesc = "【PC全UO共通】FPS上限（30〜200）",
			desc      = "クライアントの最大描画フレームレート（30 〜 200 FPS）を設定します。高リフレッシュレート環境にも対応します。\n※【影響範囲】PC共通の UserSettings.xml に保存され、このPC上の全UOアカウント・全キャラ・多重起動クライアントへ連動します（他Windowsアプリには非影響）。",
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
			shortDesc = "【キャラ個別】自キャラ周囲の壁や屋根を半透明に透過",
			desc      = "キャラクター周囲の壁や屋根を半透明にし、建物の裏側に隠れたモンスターやアイテムを見やすくします。\n※【影響範囲】この設定はキャラ個別に保存されます。",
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
			shortDesc = "【PC全UO共通】OFFで樹木の葉を隠し視認性向上",
			desc      = "OFFにすると森や樹木の葉を非表示にし、フィールド上のモンスターや通路の視認性を大幅に向上させます。\n※【影響範囲】PC共通の UserSettings.xml に保存され、このPC上の全UOアカウント・全キャラ・多重起動クライアントへ連動します（他Windowsアプリには非影響）。",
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
			shortDesc = "【PC全UO共通】建物・樹木・キャラクターの影描画切替",
			desc      = "フィールド上の建物・樹木・キャラクターの影描画の ON / OFF を切り替えます。\n※【影響範囲】PC共通の UserSettings.xml に保存され、このPC上の全UOアカウント・全キャラ・多重起動クライアントへ連動します（他Windowsアプリには非影響）。",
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
			label     = "⑤ 垂直同期 (VSync)",
			shortDesc = "【PC全UO共通】モニターHz同期で横ズレ抑止（全アカ・多重起動連動）",
			desc      = "VSync（垂直同期）の ON / OFF を切り替えます。ONにするとモニターのリフレッシュレート（例：60Hzなら最大60fps）に同期して画面の横ズレ（ティアリング）を抑えます（高FPS計測時はOFF推奨）。\n※【影響範囲】この設定はキャラ単位ではなく PC共通の UserSettings.xml に保存され、このPC上の全UOアカウント・全キャラ・多重起動クライアント全体へ連動します（Chrome等の他WindowsアプリやOS全体には影響しません）。※DXVK／ドライバ環境によっては完全反映にクライアント再起動が必要な場合があります。",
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
			shortDesc = "【PC全UO共通】ハウス内の全内装・コンテナ類を描画",
			desc      = "カスタマイズハウス内のすべての内装・装飾品・コンテナ類を省略せず描画します。\n※【影響範囲】PC共通の UserSettings.xml に保存され、このPC上の全UOアカウント・全キャラ・多重起動クライアントへ連動します（他Windowsアプリには非影響）。",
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
		table.insert(list, {
			key       = "UseLegacyPaperdolls",
			label     = "⑦ 2D ペーパードール（クラシック立ち絵）を使用",
			shortDesc = "【要クライアント再起動・既定OFF】SA枠のまま中央立ち絵を2Dドット絵で表示",
			desc      = "ONにするとペーパードール中央の立ち絵をクラシック 2D アート（UO公式 LegacyPaperdolls）で表示します（石造アーチ枠・サイズ・左右19装備スロットは現在のSA版のまま維持）。\n※【要クライアント再起動】UOSA本体の描画キャッシュ仕様により、/reloadui や再ログインでは切り替わりません。設定を変更した後は UO クライアントを完全に再起動してください。",
			type      = "boolean",
			getValue  = function()
				return (PaperdollWindow and PaperdollWindow.IsLegacy2DEnabled and PaperdollWindow.IsLegacy2DEnabled()) == true
			end,
			setValue  = function(val)
				if PaperdollWindow and PaperdollWindow.SetLegacy2DEnabled then
					PaperdollWindow.SetLegacy2DEnabled(val == true)
				end
			end,
		})
		table.insert(list, {
			key            = "ParticleFilter",
			label          = "⑧ パーティクルフィルタ（地震・魔法演出）",
			shortDesc      = "【全UO共通】推奨「自分」で他人EQ揺れ停止＋DH罠表示",
			desc           = "UO公式のパーティクルフィルタ（なし / 自分 / PT / 位置除外 / すべて）を設定します。Artemis 推奨の「自分（1）」では、他人の地震（EQ・PT内外とも）の画面揺れを完全停止しつつ、探知（DH）で発見した宝箱の罠パーティクルと自分の UO 標準魔法を表示し、他人の大量魔法負荷も軽減します。大規模イベント等で極限まで軽量化したい場合のみ「なし（0）」をご利用ください。\n※【影響範囲】PC共通の UserSettings.xml に保存され、このPC上の全UOアカウント・全キャラ・多重起動クライアントへ連動します（他Windowsアプリには非影響）。",
			type           = "number",
			choices        = { 0, 1, 2, 4, 3 },
			choiceBtnWidth = 62,
			choiceBtnGap   = 3,
			getValue       = function()
				local v = tonumber(res.particleFilter)
				if v == 0 or v == 1 or v == 2 or v == 3 or v == 4 then
					return v
				end
				return 3
			end,
			setValue       = function(val)
				local v = tonumber(val)
				if v ~= 0 and v ~= 1 and v ~= 2 and v ~= 3 and v ~= 4 then
					v = 1
				end
				if SystemData and SystemData.Settings and SystemData.Settings.Resolution then
					SystemData.Settings.Resolution.particleFilter = v
					ApplyEngineSettingsChange()
				end
				if Artemis and Artemis.DataStore and Artemis.DataStore.SaveBoolean then
					Artemis.DataStore.SaveBoolean("Artemis_ParticleFilterMigratedV1", true)
					Artemis.DataStore.SaveBoolean("Artemis_ParticleFilterMigratedV2", true)
				end
			end,
			formatChoice   = function(c)
				local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
				local v = tonumber(c)
				if v == 0 then return isEn and "None"   or "なし" end
				if v == 1 then return isEn and "Self"   or "自分" end
				if v == 2 then return isEn and "Party"  or "PT" end
				if v == 4 then return isEn and "No Loc" or "位置除外" end
				return isEn and "All" or "すべて"
			end,
			formatChoiceTooltip = function(c)
				local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
				local v = tonumber(c)
				if v == 0 then
					return isEn and "None (0 / Event Ultra-Light): Disables all UO particles (for massive events; hides DH chest traps & your own UO spells)."
						or "なし (0 / イベント超軽量): 全UOパーティクルを停止します（大規模イベント向け。DH宝箱罠や自分の魔法も非表示）。"
				elseif v == 1 then
					return isEn and "Self (1 / Recommended): Stops other players' EQ screen shake (in & out of party) while showing DH chest traps & your own UO spells (Artemis default)."
						or "自分 (1 / 推奨): 他人のEQ揺れを完全停止しつつ、DH発見宝箱の罠と自分のUO魔法演出を表示します（Artemis推奨既定値）。"
				elseif v == 2 then
					return isEn and "Party (2): Shows effects for you and party members (party members' EQ will shake your screen)."
						or "PT (2): 自分とPTメンバーの演出を表示します（PTメンバーのEQでは画面が揺れます）。"
				elseif v == 4 then
					return isEn and "No Loc (4): Excludes fixed ground effects (hides DH chest traps, while other players' EQ still shakes)."
						or "位置除外 (4): 地面固定エフェクトを除外します（DH罠が表示されず、他人のEQは揺れます）。"
				end
				return isEn and "All (3): Shows all UO particles including other players' EQ screen shake (UO factory default)."
					or "すべて (3): 全UOパーティクルを表示します（UO工場出荷既定値・他人のEQで揺れます）。"
			end,
		})
		return list
	end

	if catId == "UOSound" then
		local snd = (SystemData and SystemData.Settings and SystemData.Settings.Sound) or {}
		local function ReadVolPct(v, fallback)
			local pct = math.floor((tonumber(v) or (fallback or 0.5)) * 100 + 0.5)
			if pct < 0 then pct = 0 elseif pct > 100 then pct = 100 end
			return pct
		end
		local function FormatVolPct(c)
			return string.format("%d%%", math.max(0, math.min(100, math.floor((tonumber(c) or 0) + 0.5))))
		end

		table.insert(list, {
			key       = "MasterEnabled",
			label     = "① マスター音量の有効化",
			shortDesc = "【PC全UO共通】ゲーム全体のサウンド出力 ON / OFF",
			desc      = "ゲーム全体のサウンド出力（効果音・BGM・足音すべて）の ON / OFF を一括で切り替えます。\n※【影響範囲】PC共通の UserSettings.xml に保存され、このPC上の全UOアカウント・全キャラ・多重起動クライアントへ連動します（Windows音量ミキサーや他アプリには非影響）。",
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
			key         = "MasterVolume",
			label       = "② マスター音量レベル",
			shortDesc   = "【PC全UO共通】全体音量（0〜100%）",
			desc        = "ゲーム全体の基本音量レベルを 0% 〜 100% の 1% 単位で調整し、UserSettings.xml へ即時保存します（ログイン画面へ戻った際も維持）。\n※【影響範囲】このPC上の全UOアカウント・全キャラ・多重起動クライアント共通で連動します（Windows音量ミキサーや他アプリには非影響）。",
			type        = "slider",
			min         = 0,
			max         = 100,
			step        = 1,
			defaultVal  = 55,
			minHint     = "0%",
			maxHint     = "100%",
			resetText   = "標準",
			getValue    = function()
				return ReadVolPct(snd.master and snd.master.volume, 0.55)
			end,
			setValue    = function(val)
				if snd.master then
					local clamped = math.max(0, math.min(100, math.floor((tonumber(val) or 55) + 0.5)))
					snd.master.volume = clamped / 100.0
					ApplyEngineSettingsChange()
				end
			end,
			formatValue = FormatVolPct,
		})
		table.insert(list, {
			key       = "EffectsEnabled",
			label     = "③ 効果音の有効化",
			shortDesc = "【PC全UO共通】呪文・打撃・環境音などの効果音切替",
			desc      = "呪文詠唱・武器打撃音・環境音などの効果音（SE）の ON / OFF を切り替えます。\n※【影響範囲】PC共通の UserSettings.xml に保存され、このPC上の全UOアカウント・全キャラ・多重起動クライアントへ連動します（Windows音量ミキサーや他アプリには非影響）。",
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
			key         = "EffectsVolume",
			label       = "④ 効果音レベル",
			shortDesc   = "【PC全UO共通】効果音（0〜100%）",
			desc        = "効果音（SE）の音量レベルを 0% 〜 100% の 1% 単位で調整し、UserSettings.xml へ即時保存します。\n※【影響範囲】このPC上の全UOアカウント・全キャラ・多重起動クライアント共通で連動します（Windows音量ミキサーや他アプリには非影響）。",
			type        = "slider",
			min         = 0,
			max         = 100,
			step        = 1,
			defaultVal  = 65,
			minHint     = "0%",
			maxHint     = "100%",
			resetText   = "標準",
			getValue    = function()
				return ReadVolPct(snd.effects and snd.effects.volume, 0.65)
			end,
			setValue    = function(val)
				if snd.effects then
					local clamped = math.max(0, math.min(100, math.floor((tonumber(val) or 65) + 0.5)))
					snd.effects.volume = clamped / 100.0
					ApplyEngineSettingsChange()
				end
			end,
			formatValue = FormatVolPct,
		})
		table.insert(list, {
			key       = "MusicEnabled",
			label     = "⑤ BGMの有効化",
			shortDesc = "【PC全UO共通】街・フィールド・戦闘BGMの再生切替",
			desc      = "街・フィールド・戦闘BGM（音楽）の再生 ON / OFF を切り替えます。\n※【影響範囲】PC共通の UserSettings.xml に保存され、このPC上の全UOアカウント・全キャラ・多重起動クライアントへ連動します（Windows音量ミキサーや他アプリには非影響）。",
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
			key         = "MusicVolume",
			label       = "⑥ BGM音量レベル",
			shortDesc   = "【PC全UO共通】BGM音量（0〜100%）",
			desc        = "街・フィールド・戦闘およびログイン画面テーマBGMの音量レベルを 0% 〜 100% の 1% 単位で調整し、UserSettings.xml へ即時保存します。\n※【影響範囲】このPC上の全UOアカウント・全キャラ・多重起動クライアント共通で連動します（Windows音量ミキサーや他アプリには非影響）。",
			type        = "slider",
			min         = 0,
			max         = 100,
			step        = 1,
			defaultVal  = 15,
			minHint     = "0%",
			maxHint     = "100%",
			resetText   = "標準",
			getValue    = function()
				return ReadVolPct(snd.music and snd.music.volume, 0.15)
			end,
			setValue    = function(val)
				if snd.music then
					local clamped = math.max(0, math.min(100, math.floor((tonumber(val) or 15) + 0.5)))
					snd.music.volume = clamped / 100.0
					ApplyEngineSettingsChange()
				end
			end,
			formatValue = FormatVolPct,
		})
		table.insert(list, {
			key       = "FootstepsEnabled",
			label     = "⑦ 足音の再生",
			shortDesc = "【PC全UO共通】歩行・騎乗移動時の足音効果音切替",
			desc      = "キャラクターの歩行時や騎乗移動時の足音効果音の ON / OFF を切り替えます。\n※【影響範囲】PC共通の UserSettings.xml に保存され、このPC上の全UOアカウント・全キャラ・多重起動クライアントへ連動します（Windows音量ミキサーや他アプリには非影響）。",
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
				local want = (val == true)
				if (go.alwaysRun == true) ~= want and UserActionToggleAlwaysRun then
					pcall(UserActionToggleAlwaysRun)
				else
					go.alwaysRun = want
					ApplyEngineSettingsChange()
				end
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
			key       = "HoldShiftUnstack",
			label     = "⑥ Shift＋ドラッグで個数分割",
			shortDesc = "通常ドラッグで全数移動、Shift＋ドラッグで個数指定",
			desc      = "ONにするとスタック品は通常ドラッグで全数移動し、Shift＋ドラッグ時のみ個数指定ダイアログ（1個/10個/半分/全部）を開きます。OFFでは通常ドラッグで個数指定ダイアログが開きます。※Ctrl＋ドラッグの1個即取り出しはON/OFF問わず利用可能です。",
			type      = "boolean",
			getValue  = function() return go.holdShiftToUnstack == true end,
			setValue  = function(val)
				go.holdShiftToUnstack = (val == true)
				ApplyEngineSettingsChange()
			end,
		})
		table.insert(list, SM.MakeMouseWheelOption("⑦"))
		table.insert(list, SM.MakeMouseWheelDirectionOption("up"))
		table.insert(list, SM.MakeMouseWheelDirectionOption("down"))
		table.insert(list, {
			key       = "AlwaysAttack",
			label     = "⑧ 戦闘モード中の自動攻撃 (Always Attack)",
			shortDesc = "War移行時やタゲ切替時に現在ターゲットへ自動攻撃（初期値: OFF）",
			desc      = "ONにすると、Warモード（戦闘モード）へ切り替えた瞬間や、Warモード中にターゲットを別の敵へ切り替えた瞬間に、UOSAエンジンが自動で現在ターゲットへ攻撃を開始します（戦士・弓向け）。OFF（初期値）ではターゲットを合わせただけでは攻撃せず、誤攻撃を防げます（メイジ・テイマー向け）。※SA標準ターゲット方式（LegacyTargeting=OFF）時のみ有効。",
			type      = "boolean",
			getValue  = function() return go.alwaysAttack == true end,
			setValue  = function(val)
				local b = (val == true)
				go.alwaysAttack = b
				if Interface and Interface.SaveBoolean then
					Interface.SaveBoolean("Artemis_AlwaysAttack", b)
				end
				ApplyEngineSettingsChange()
			end,
		})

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

		-- BUG-600: Official UOSA LegacyChat toggle (type directly into chat without pressing Enter)
		table.insert(list, {
			key       = "LegacyChat",
			label     = "レガシーチャット（Enter なしで直接発言）",
			shortDesc = "ON時はEnterを押さず文字キー入力で即チャット開始（2D/CC風・初期値: OFF）",
			desc      = "ONにすると、クラシック(2D)クライアントと同様に Enter キーを押さなくても文字キーを打ち始めるだけで自動的にチャット入力欄（SAY等）へフォーカスが移り、そのまま発言できます。OFF（SA標準）では Enter キーまたは / キーで発言開始します。※ONにした場合、単体文字キー（W/A/S/D等）のシステムキー割り当てと競合することがあるため、必要に応じて『UO → キー割り当て』から『クラシック既定』へ切り替えてください。",
			type      = "boolean",
			getValue  = function()
				return (SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.LegacyChat == true)
			end,
			setValue  = function(val)
				local want = (val == true)
				local prev = (SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.LegacyChat == true)
				if SystemData and SystemData.Settings and SystemData.Settings.Interface then
					SystemData.Settings.Interface.LegacyChat = want
				end
				ApplyEngineSettingsChange()
				if want and not prev then
					local hasSingleLetterBind = false
					local kb = SystemData and SystemData.Settings and SystemData.Settings.Keybindings
					if type(kb) == "table" and type(SettingsWindow.Keybindings) == "table" then
						for idx = 1, #SettingsWindow.Keybindings do
							local entry = SettingsWindow.Keybindings[idx]
							local v = entry and entry.type and kb[entry.type]
							if v and v ~= L"" then
								local s = (Artemis and Artemis.S and Artemis.S(v)) or (WStringToString and WStringToString(v)) or ""
								if string.match(s, "^[A-Za-z]$") then
									hasSingleLetterBind = true
									break
								end
							end
						end
					end
					if hasSingleLetterBind then
						NotifyKeybindSystem(
							IsSettingsEn()
								and "Legacy Chat enabled. If single-letter keybindings (e.g. W/A/S/D) conflict with typing, switch to 'Classic Defaults' under UO > Keybindings."
								or "レガシーチャットをONにしました。単体文字キー（W/A/S/D等）の割り当てと競合する場合は『UO → キー割り当て』から『クラシック既定』へ変更してください。"
						)
					end
				end
			end,
		})

		-- BUG-616: Mouse Hover Target (Pinco-style, 3-row group kept together on same page)
		local HT = Artemis and Artemis.HoverTarget
		table.insert(list, {
			key               = "HoverTargetMode",
			keepTogetherGroup = "hover_target",
			label             = "マウスホバーターゲット（Pinco 風）",
			shortDesc         = "カーソルを合わせるだけでタゲ切替（既定OFF・Action 5214で切替可）",
			desc              = "マウスカーソルを 3D フィールド上のキャラクターやターゲットドック・HPバーへ合わせるだけで自動ターゲット切替を行います（既定 OFF・キャラ個別保存）。ホットバーへ Action 5214（マウスホバーターゲット切替）を配置すれば、1 クリックで直前の有効モードと OFF を切り替えられます。",
			type              = "choice",
			choices           = { "off", "shift", "always" },
			choiceBtnWidth    = 84,
			choiceBtnGap      = 4,
			choiceFontScale   = 0.76,
			getValue          = function()
				return (HT and HT.GetMode and HT.GetMode()) or "off"
			end,
			setValue          = function(val)
				if HT and HT.SetSetting then
					HT.SetSetting("Mode", val)
				end
			end,
			formatChoice      = function(c)
				if c == "shift"  then return "Shift+ホバー" end
				if c == "always" then return "常にホバー" end
				return "OFF"
			end,
			formatChoiceTooltip = function(c)
				if c == "off" then
					return "【OFF（既定）】\nマウスホバーターゲットを無効化します（スケジューラ未登録・常駐負荷ゼロ）。"
				elseif c == "shift" then
					return "【Shift+ホバー（誤爆ゼロ・推奨）】\nShift キーを押しながら 3D キャラクターやターゲットドック・HPバーへカーソルを撫でた時だけ自動でターゲット切替を行います。Shift を離している間は一切反応しないため普段の操作を邪魔しません。"
				elseif c == "always" then
					return "【常にホバー】\nShift キーなしでカーソルを乗せた対象へ自動ターゲット切替を行います。\n※ 街中や荷物整理時はホットバーの Action 5214 で 1 クリック OFF にする運用がおすすめです。"
				end
				return ""
			end,
		})
		table.insert(list, {
			key               = "HoverTargetActionMode",
			keepTogetherGroup = "hover_target",
			label             = "ホバーターゲットの動作モード",
			shortDesc         = "魔法ターゲットカーソル表示中にホバーでそのまま発動するか選択",
			desc              = "魔法やスキルを詠唱してターゲットカーソルが出ている状態（プレキャスト中）に、マウスホバーでそのまま対象へ発動するか、現在ターゲット切替のみに留めるかを選択します。",
			type              = "choice",
			choices           = { "switch_only", "switch_and_cast" },
			choiceBtnWidth    = 116,
			choiceBtnGap      = 6,
			choiceFontScale   = 0.76,
			getValue          = function()
				return (HT and HT.GetActionMode and HT.GetActionMode()) or "switch_only"
			end,
			setValue          = function(val)
				if HT and HT.SetSetting then
					HT.SetSetting("ActionMode", val)
				end
			end,
			formatChoice      = function(c)
				if c == "switch_and_cast" then return "プレキャスト解放" end
				return "タゲ切替のみ"
			end,
			formatChoiceTooltip = function(c)
				if c == "switch_only" then
					return "【タゲ切替のみ（既定・安全）】\nターゲットカーソルが出ていない時の現在ターゲット切替のみを行います。魔法プレキャスト中は反応しないため、意図しない相手への暴発を完全に防ぎます。"
				elseif c == "switch_and_cast" then
					return "【プレキャスト解放（Pinco 互換）】\n魔法を詠唱してターゲットカーソルが出ている状態で、当てたい相手へカーソルが触れた瞬間にそのまま魔法を発動します（連続誤爆防止ガード付き）。"
				end
				return ""
			end,
		})
		table.insert(list, {
			key               = "HoverTargetScope",
			keepTogetherGroup = "hover_target",
			label             = "ホバーターゲットの対象範囲",
			shortDesc         = "ホバー反応する対象を制限（自キャラ・死亡・無敵NPCは常時除外）",
			desc              = "マウスホバーで反応する対象の範囲を絞り込みます（自キャラ・死亡済み・無敵NPC［黄］・ドラッグ中・文字入力中は全設定で常時除外）。\n・【全て】：敵対対象（赤・灰・橙）と味方対象（青・緑・PT・ペット）のどちらも対象。\n・【敵対のみ】：攻撃可グレー／犯罪者グレー／敵対ギルド(橙)／赤ネーム(PK・赤モブ)のみ対象。青・緑・PT・自ペット・他プレイヤーのペット・街NPC/ガードは除外。\n・【味方のみ】：PTメンバー／自ペット(召喚含む)／青ネーム(PC・ペット)／ギルド・同盟(緑)のみ対象。赤・灰・橙の敵対対象と街NPC/ガード/ベンダーは除外。",
			type              = "choice",
			choices           = { "all", "hostile", "friendly" },
			choiceBtnWidth    = 84,
			choiceBtnGap      = 4,
			choiceFontScale   = 0.76,
			getValue          = function()
				return (HT and HT.GetTargetScope and HT.GetTargetScope()) or "all"
			end,
			setValue          = function(val)
				if HT and HT.SetSetting then
					HT.SetSetting("TargetScope", val)
				end
			end,
			formatChoice      = function(c)
				if c == "hostile"  then return "敵対のみ" end
				if c == "friendly" then return "味方のみ" end
				return "全て"
			end,
			formatChoiceTooltip = function(c)
				if c == "all" then
					return "【全て（既定）】\n敵対対象（赤・灰・橙）と味方対象（青・緑・PTメンバー・ペット）の両方に反応します。\n※ 自キャラ本人・死亡済み対象・無敵NPC（黄）は常に除外されます。"
				elseif c == "hostile" then
					return "【敵対のみ（攻撃・狩り・対人向け）】\n■ 対象：赤ネーム（PK・赤モブ）／敵対ギルド（橙）／攻撃可グレー（一般モブ・野生動物）／犯罪者グレー\n■ 除外：青ネーム／ギルド・同盟（緑）／PTメンバー／自ペット・自召喚／他プレイヤーのテイム・親愛化ペット／街NPC・ガード・クエストギバー／無敵NPC（黄）／死亡済み／自キャラ"
				elseif c == "friendly" then
					return "【味方のみ（ヒーラー・テイマー・支援向け）】\n■ 対象：PTメンバー／自分のペット（親愛化・召喚含む）／青ネームのPC・ペット／ギルド・同盟（緑）\n■ 除外：赤ネーム／攻撃可・犯罪者グレー／敵対ギルド（橙）／街NPC・ガード・ベンダー・クエストギバー／無敵NPC（黄）／死亡済み／自キャラ"
				end
				return ""
			end,
		})

		-- BUG-621 (R-01-733): Status & Skill Auto-Lock master switches (default OFF, safety-first)
		table.insert(list, {
			key               = "EnableStatAutoLock",
			keepTogetherGroup = "auto_lock",
			label             = "ステータス自動ロック（素ステ基準・5重保護）",
			shortDesc         = "STR/DEX/INTの素ステが目標到達時に自動ロック（既定OFF）",
			desc              = "【既定: OFF（安全優先）】\n[Prop] ウィンドウで目標値を設定した STR / DEX / INT が、素ステ基準（現在値 − 装備補正）で目標値に到達した瞬間に自動ロック（🔒）＆目標解除します。\n・現在方向を尊重：▲上昇中は『目標以上』、▼下降中は『目標以下』到達時にロックします。\n・5重の誤発動防止ガード：ログイン直後6秒猶予・テレポ/ゾーン移動3秒凍結・ステ増減バフ/デバフ1.5秒除外・自然変化(|Δ|=1)のみ対象・0.6秒確定待ちにより、装備脱着やバフ切れでの誤ロックを防ぎます。\n※ 目標未設定のステータスには一切干渉しません。",
			type              = "boolean",
			getValue          = function()
				return (SkillsWindow and SkillsWindow.IsStatAutoLockEnabled and SkillsWindow.IsStatAutoLockEnabled()) == true
			end,
			setValue          = function(val)
				if SkillsWindow and SkillsWindow.SetStatAutoLockEnabled then
					SkillsWindow.SetStatAutoLockEnabled(val == true)
				end
			end,
		})
		table.insert(list, {
			key               = "EnableSkillAutoLock",
			keepTogetherGroup = "auto_lock",
			label             = "スキル自動ロック（目標到達ロック）",
			shortDesc         = "設定した目標スキル値（リアル値）に到達したら自動ロック（既定OFF）",
			desc              = "【既定: OFF（安全優先）】\nスキル管理またはスキルトラッカーの右クリックメニューから設定した目標値（リアル値基準）に到達した瞬間に、そのスキルを自動ロック（🔒）して目標設定を自動解除します。\n・現在方向を尊重：▲上昇中は『目標ちょうど到達』、▼下降中は『目標ちょうど到達』時にロックします。\n・ログイン/キャラ切替直後の6秒間は初期同期保護のため自動ロックをスキップします。\n⚠ 注意：超絶のスクロール（Scroll of Transcendence）・促進のスクロール（Scroll of Alacrity）・ソウルストーン等の使用自体はブロックできないため、目標を超過／下回った場合や1回で1.0%以上急変した場合は、ロック状態を変更せずチャット通知のうえ目標設定を自動解除します。",
			type              = "boolean",
			getValue          = function()
				return (SkillsWindow and SkillsWindow.IsSkillAutoLockEnabled and SkillsWindow.IsSkillAutoLockEnabled()) == true
			end,
			setValue          = function(val)
				if SkillsWindow and SkillsWindow.SetSkillAutoLockEnabled then
					SkillsWindow.SetSkillAutoLockEnabled(val == true)
				end
			end,
		})

		-- BUG-066: Relocated Reconnect & Idle Warning Preview from retired SessionAgent tab
		local SL = Artemis.SmartLogout
		table.insert(list, {
			key             = "DisconnectStyle",
			label           = "通信切断時のダイアログ表示方式",
			shortDesc       = "PW再入力不要のスマート再接続と標準を切替",
			desc            = "サーバーから切断された際（無操作タイムアウト・回線瞬断・サーバー再起動等）のダイアログ表示を選択します。",
			type            = "choice",
			choices         = { "artemis", "standard" },
			choiceBtnWidth  = 120,
			choiceBtnGap    = 6,
			choiceFontScale = 0.80,
			getValue        = function()
				return (SL and SL.GetDisconnectStyle and SL.GetDisconnectStyle()) or "artemis"
			end,
			setValue        = function(val)
				if SL and SL.SetDisconnectStyle then SL.SetDisconnectStyle(val) end
			end,
			formatChoice    = function(c)
				return (c == "standard") and "オリジナル" or "スマート再接続"
			end,
		})
		table.insert(list, {
			key         = "PreviewIdleWarn",
			label       = "無操作警告ダイアログのプレビュー確認",
			shortDesc   = "19分待たずに60秒カウントダウン警告窓をその場で確認",
			desc        = "実際に19分間無操作で待たなくても、刷新された『無操作による自動切断の警告』モーダルを今すぐプレビュー表示できます。",
			type        = "action",
			actionText  = "プレビュー表示",
			actionStyle = "primary",
			onAction    = function()
				if SL and SL.OpenIdleWarning then SL.OpenIdleWarning(true) end
			end,
		})
		return list
	end

	if catId == "UOKeybindings" then
		local subTab = (SM.ActiveSubTabs and SM.ActiveSubTabs.UOKeybindings) or "combat"
		local isEn   = IsSettingsEn()
		local kb     = (SystemData and SystemData.Settings and SystemData.Settings.Keybindings) or {}
		local defKb  = (SystemData and SystemData.Settings and SystemData.Settings.DefaultKeybindings) or {}
		local assignedCnt, totalCnt = SM.CountAssignedSystemKeybindings()

		-- Row 1 (Common across all 4 sub-tabs): Bulk Clear + Restore MMO / Classic Defaults
		table.insert(list, {
			key             = "UOKeybindBulkOps",
			noAutoNum       = true,
			label           = isEn and "★ Bulk UO Keybinding Actions" or "★ UO本体キー割り当て 一括管理",
			shortDesc       = isEn
				and string.format("Assigned: %d / %d  (Hotbar & Macro keys preserved)", assignedCnt, totalCnt)
				or string.format("現在 %d / %d 項目に割り当てあり（ホットバー・マクロは保護）", assignedCnt, totalCnt),
			desc            = isEn
				and "Bulk-clear all UO system keybindings (57 actions + turn keys) or restore MMO / Classic defaults. Your Hotbar (F1-F12) and Macro keybindings are preserved."
				or "UO本体の標準キー割り当て（W戦闘モード・E/R SPM・各種ウィンドウ等 全57項目＋方向転換）を一括解除、またはMMO/クラシック既定へ戻します。※ホットバー（F1〜F12）やマクロのキー設定は維持されます。",
			type            = "choice_action",
			choices         = { "mmo", "legacy" },
			choiceBtnWidth  = 118,
			choiceBtnGap    = 6,
			choiceFontScale = 0.76,
			getValue        = function() return "" end,
			setValue        = function(val)
				SM.ConfirmResetSystemKeybindings(val)
			end,
			formatChoice    = function(c)
				if c == "mmo" then
					return isEn and "MMO Default" or "MMO既定へ戻す"
				end
				return isEn and "Classic Default" or "クラシック既定"
			end,
			formatChoiceTooltip = function(c)
				if c == "mmo" then
					return isEn
						and "Restore UO system keybindings to MMO defaults (confirmation required)."
						or "UO本体のキー割り当てを MMO 既定へ復元します（確認ダイアログあり）。"
				end
				return isEn
					and "Restore UO system keybindings to Classic defaults (confirmation required)."
					or "UO本体のキー割り当てをクラシック既定へ復元します（確認ダイアログあり）。"
			end,
			getChoiceStyle  = function() return "default" end,
			actionText      = isEn and "Clear All" or "一括クリア",
			actionBtnWidth  = 96,
			actionStyle     = "danger",
			actionTooltip   = isEn
				and "Clear all UO system keybindings (57 actions + turn keys) with confirmation. Hotbar and Macro bindings are kept."
				or "UO本体のキー割り当て（57項目＋方向転換）をすべて解除します（確認ダイアログあり／ホットバー・マクロは維持）。",
			onAction        = function()
				SM.ConfirmClearAllSystemKeybindings()
			end,
		})

		local indices = SM.UO_KEYBIND_SUBTAB_INDICES[subTab] or SM.UO_KEYBIND_SUBTAB_INDICES.combat
		local isLegacyTgt = (SystemData and SystemData.Settings and SystemData.Settings.GameOptions and SystemData.Settings.GameOptions.legacyTargeting == true)
		for _, kIdx in ipairs(indices) do
			local entry = SettingsWindow.Keybindings[kIdx]
			if entry and entry.type then
				local keyIdxCopy = kIdx
				local curW       = kb[entry.type]
				local defW       = defKb[entry.type]
				local curStr     = KeyWToUtf8(curW)
				local defStr     = KeyWToUtf8(defW)
				local isBound    = (curStr ~= "")
				local isRec      = (SM._RecordingKeyIndex == keyIdxCopy)
				local lblName    = SM.GetSystemKeybindLabel(keyIdxCopy)
				local nonLegacyNote = (isLegacyTgt and keyIdxCopy >= SettingsWindow.NON_LEGACY_BINDING_MIN and keyIdxCopy <= SettingsWindow.NON_LEGACY_BINDING_MAX)
				local shortText
				if isEn then
					local curDisp = isBound and curStr or "Unbound"
					shortText = (defStr ~= "")
						and string.format("Current: %s | Default: %s", curDisp, defStr)
						or string.format("Current: %s", curDisp)
					if nonLegacyNote then
						shortText = shortText .. " (SA Target only)"
					end
				else
					local curDisp = isBound and curStr or "未設定"
					shortText = (defStr ~= "")
						and string.format("現在: %s ｜ 既定: %s", curDisp, defStr)
						or string.format("現在: %s", curDisp)
					if nonLegacyNote then
						shortText = shortText .. "（SAタゲ時有効）"
					end
				end
				table.insert(list, {
					key             = "UOKey_" .. tostring(entry.name or keyIdxCopy),
					label           = lblName,
					shortDesc       = shortText,
					desc            = isEn
						and string.format("[%s] (%s)\nClick the key button to assign a new key (ESC to cancel). Click [Clear] to unbind.", lblName, tostring(entry.type))
						or string.format("【%s】（%s）\n左のキーボタンをクリックして新しいキーを押すと変更できます（ESCでキャンセル）。右の［解除］で未設定にできます。", lblName, tostring(entry.type)),
					type            = "choice_action",
					choices         = { "record" },
					choiceBtnWidth  = 152,
					choiceBtnGap    = 6,
					choiceFontScale = 0.78,
					getValue        = function() return "" end,
					setValue        = function()
						SM.StartSystemKeybindRecord(keyIdxCopy)
					end,
					formatChoice    = function()
						if SM._RecordingKeyIndex == keyIdxCopy then
							return isEn and "Press Key... (ESC)" or "入力待ち... (ESC取消)"
						end
						if isBound then
							return "[ " .. curStr .. " ]"
						end
						return isEn and "[ Unbound ]" or "[ 未設定 ]"
					end,
					formatChoiceTooltip = function()
						if SM._RecordingKeyIndex == keyIdxCopy then
							return isEn
								and "Press any key to assign, or press ESC / click again to cancel."
								or "割り当てたいキーを押してください（ESC または再クリックでキャンセル）。"
						end
						return isEn
							and string.format("Click to change keybinding for [%s] (Current: %s).", lblName, isBound and curStr or "Unbound")
							or string.format("クリックして『%s』のキーを変更します（現在: %s）。", lblName, isBound and curStr or "未設定")
					end,
					getChoiceStyle  = function()
						if SM._RecordingKeyIndex == keyIdxCopy then
							return "warning"
						end
						return isBound and "primary" or "default"
					end,
					actionText      = isEn and "Clear" or "解除",
					actionBtnWidth  = 64,
					actionStyle     = isBound and "danger" or "default",
					actionTooltip   = isBound
						and (isEn and string.format("Unbind key [%s] from [%s].", curStr, lblName) or string.format("『%s』のキー割り当て（%s）を解除します。", lblName, curStr))
						or (isEn and "Currently unbound." or "現在キーは割り当てられていません。"),
					onAction        = function()
						SM.ClearSingleSystemKeybind(keyIdxCopy)
					end,
				})
			end
		end
		return list
	end

	if catId == "UOLanguage" then
		local langTbl = SystemData and SystemData.Settings and SystemData.Settings.Language
		local jpnId   = (langTbl and langTbl.LANGUAGE_JPN) or 2
		local enuId   = (langTbl and langTbl.LANGUAGE_ENU) or 1
		local langChoices = { jpnId, enuId }
		local langLabels  = {
			[jpnId] = "日本語",
			[enuId] = "English",
		}
		if langTbl and langTbl.LANGUAGE_CHINESE_TRADITIONAL ~= nil then
			table.insert(langChoices, langTbl.LANGUAGE_CHINESE_TRADITIONAL)
			langLabels[langTbl.LANGUAGE_CHINESE_TRADITIONAL] = "繁體中文"
		end
		if langTbl and langTbl.LANGUAGE_KOR ~= nil then
			table.insert(langChoices, langTbl.LANGUAGE_KOR)
			langLabels[langTbl.LANGUAGE_KOR] = "한국어"
		end
		local btnW = (#langChoices <= 2) and 112 or 84
		return {
			{
				key             = "UOLanguageType",
				label           = "① クライアント言語（UO本体＋Artemis UI 一括同期）",
				shortDesc       = "変更すると自動リロードで UO システム文・Cliloc・Artemis UI を一括切替（全UO共通）",
				desc            = "UOSA 本体の言語設定（SystemData.Settings.Language.type）を切り替え、UserSettings.xml へ保存して自動リロード（ReloadUI）を実行します。チャット欄の UO 公式メッセージ・スキル名・標準ガンプ・Artemis UI がすべて一括で同期されます（※PC内の全UOアカウント・全キャラ共通）。なお、English のままクライアントを再起動すると英語フォント（FontsENU.xml）へ切り替わり、日本語チャットが表示できなくなる点にご注意ください。",
				type            = "choice",
				choices         = langChoices,
				choiceBtnWidth  = btnW,
				choiceBtnGap    = 5,
				choiceFontScale = 0.78,
				getValue        = function()
					if Artemis and Artemis.Locale and Artemis.Locale.GetClientLanguageType then
						local cur = Artemis.Locale.GetClientLanguageType()
						if cur ~= nil then return cur end
					end
					return jpnId
				end,
				setValue        = function(val)
					if Artemis and Artemis.Locale and Artemis.Locale.SetClientLanguage then
						Artemis.Locale.SetClientLanguage(val)
					end
				end,
				formatChoice    = function(c)
					return langLabels[c] or tostring(c)
				end,
			},
			{
				key       = "UOLanguageEnglishItemNames",
				label     = "② アイテム名のみ英語表記（English Item Names）",
				shortDesc = "日本語フォント・日本語チャットを維持したまま、アイテム名やオブジェクトハンドルだけを英語表示",
				desc      = "UOSA 標準の English Item Names（SystemData.Settings.Language.englishNames）を切り替えます。日本語環境のままアイテム名・装備プロパティ・オブジェクトハンドルだけを英語にしたい場合に便利です（変更時に自動リロードが実行されます）。",
				type      = "boolean",
				getValue  = function()
					return (Artemis and Artemis.Locale and Artemis.Locale.IsEnglishItemNamesEnabled and Artemis.Locale.IsEnglishItemNamesEnabled()) == true
				end,
				setValue  = function(val)
					if Artemis and Artemis.Locale and Artemis.Locale.SetEnglishItemNames then
						Artemis.Locale.SetEnglishItemNames(val == true)
					end
				end,
			},
		}
	end

	if catId == "ScreenOverlayFX" then
		local subTab = (SM.ActiveSubTabs and SM.ActiveSubTabs.ScreenOverlayFX) or "vignette"
		local CVC = Artemis and Artemis.CombatVignetteAndCompass
		local S = (CVC and CVC.Settings) or {}

		local function saveAndEvalVignette()
			if CVC then
				if CVC.SaveSettings then CVC.SaveSettings() end
				if CVC.EvaluateNow then CVC.EvaluateNow() end
			end
		end

		if subTab == "vignette" then
			return {
				{
					key       = "CVCVignetteMaster",
					label     = "① 画面端ビネット警告（マスター ON / OFF）",
					shortDesc = "中央75%完全透過のまま四隅の光彩・脈動で危機とステルスを体感通知（初期ON）",
					desc      = "戦闘中にHPバーやバフ欄へ視線を移さなくても、周辺視野だけでモータルストライク(黄)・HP危機(深紅)・毒(緑)・麻痺(氷結)・ハイド(蒼銀)に気づけるGPU全画面オーバーレイです。死亡中は自動消灯し、非発動時はアイドル0.00msで待機します。",
					type      = "boolean",
					getValue  = function() return S.vignetteEnabled ~= false end,
					setValue  = function(val)
						S.vignetteEnabled = (val == true)
						saveAndEvalVignette()
					end,
				},
				{
					key             = "CVCVignetteFrameStrength",
					label           = "② 枠の強さ（太さ・控えめ度）",
					shortDesc       = "ビネット枠の太さと主張を 弱 / 中(既定) / 強(現行) の3段階で調整",
					desc            = "画面端ビネット枠の画面内への迫り出し幅（太さ）と濃さを3段階で切り替えます。現行のしっかりした枠は『強』、視界を広く保ちつつ気づきやすい『中（既定）』、四隅のみ極薄で添える『弱』から選べます。",
					type            = "choice",
					choices         = { "weak", "medium", "strong" },
					choiceBtnWidth  = 96,
					choiceBtnGap    = 5,
					choiceFontScale = 0.76,
					getValue        = function()
						local v = S.vignetteFrameStrength or "medium"
						return (v == "weak" or v == "strong") and v or "medium"
					end,
					setValue        = function(val)
						local k = tostring(val or "medium")
						if CVC and CVC.SetVignetteFrameStrength then
							CVC.SetVignetteFrameStrength(k)
						else
							S.vignetteFrameStrength = k
							saveAndEvalVignette()
						end
						if CVC and CVC.PreviewVignette then
							CVC.PreviewVignette(CVC.PreviewState or "lowhp", 2.0)
						end
					end,
					formatChoice    = function(c)
						if c == "weak"   then return "弱 (控えめ)" end
						if c == "strong" then return "強 (現行)" end
						return "中 (標準)"
					end,
					formatChoiceTooltip = function(c)
						if c == "weak"   then return "【弱（控えめ・極薄）】\n中央約 88〜90% を完全クリアに保ち、四隅ごく端のみ淡く縁取ります（迫り出し最小・濃さ 48%）。" end
						if c == "strong" then return "【強（現行）】\n画面四辺へしっかり迫り出す現行基準の強調ビネット（迫り出し 100%・濃さ 100%）。" end
						return "【中（標準・推奨）】\n枠の迫り出しを約 35〜40% スリム化し、視界の広さと危機の気づきやすさを両立します（濃さ 72%）。"
					end,
				},
				{
					key             = "CVCVignetteIntensity",
					label           = "③ ビネット表示強度（不透明度上限）",
					shortDesc       = "画面端の濃さを調整（既定: 55% 控えめ・視界妨害ゼロ）",
					desc            = "画面端ビネット全体の明るさ・濃さの上限を調整します。さりげなく気づきたい場合は 25%〜40%、乱戦でも確実に見逃したくない場合は 75%〜100% がおすすめです。",
					type            = "number",
					choices         = { 0.25, 0.40, 0.55, 0.75, 1.00 },
					choiceBtnWidth  = 56,
					choiceBtnGap    = 5,
					choiceFontScale = 0.78,
					getValue        = function()
						local cur = tonumber(S.vignetteIntensity) or 0.55
						local best, bestDiff = 0.55, 999
						for _, c in ipairs({ 0.25, 0.40, 0.55, 0.75, 1.00 }) do
							local d = math.abs(cur - c)
							if d < bestDiff then bestDiff = d; best = c end
						end
						return best
					end,
					setValue        = function(val)
						S.vignetteIntensity = tonumber(val) or 0.55
						saveAndEvalVignette()
					end,
					formatChoice    = function(c)
						return string.format("%d%%", math.floor((tonumber(c) or 0.55) * 100 + 0.5))
					end,
				},
				{
					key             = "CVCLowHpThreshold",
					label           = "④ HP 危機ビネットの発動閾値",
					shortDesc       = "残りHP割合がこの値以下になると深紅の心拍パルスを発動（既定: 35%）",
					desc            = "HP 危機ビネット（深紅パルス）が点灯し始める HP 割合を設定します。残 HP がさらに下がるほど心拍パルスの速度と濃さが段階的に強まります。",
					type            = "number",
					choices         = { 0.20, 0.30, 0.35, 0.40, 0.50 },
					choiceBtnWidth  = 56,
					choiceBtnGap    = 5,
					choiceFontScale = 0.78,
					getValue        = function()
						local cur = tonumber(S.lowHpThreshold) or 0.35
						local best, bestDiff = 0.35, 999
						for _, c in ipairs({ 0.20, 0.30, 0.35, 0.40, 0.50 }) do
							local d = math.abs(cur - c)
							if d < bestDiff then bestDiff = d; best = c end
						end
						return best
					end,
					setValue        = function(val)
						S.lowHpThreshold = tonumber(val) or 0.35
						saveAndEvalVignette()
					end,
					formatChoice    = function(c)
						return string.format("%d%%", math.floor((tonumber(c) or 0.35) * 100 + 0.5))
					end,
				},
				{
					key       = "CVCEnableMortal",
					label     = "⑤ モータルストライク警告（黄色・最優先）",
					shortDesc = "回復不可状態を最優先で黄色パルス表示（UOモータルHPバー色統一）",
					desc      = "モータルストライク（回復不可）中は HP 低下や毒よりも最優先で画面端が黄色に鋭く脈動します。回復魔法の空振りを防ぎ、リンゴ使用や撤退判断を瞬時に行えます。",
					type      = "boolean",
					getValue  = function() return S.enableMortal ~= false end,
					setValue  = function(val)
						S.enableMortal = (val == true)
						saveAndEvalVignette()
					end,
				},
				{
					key       = "CVCEnableLowHp",
					label     = "⑥ HP 危機警告（深紅・心拍パルス）",
					shortDesc = "HPが閾値以下になった際に深紅の心拍ビネットを表示",
					desc      = "設定した閾値（既定 35%）以下に HP が低下すると画面四辺が深紅に脈動します。死亡（ゴースト）時は自動で消灯します。",
					type      = "boolean",
					getValue  = function() return S.enableLowHp ~= false end,
					setValue  = function(val)
						S.enableLowHp = (val == true)
						saveAndEvalVignette()
					end,
				},
				{
					key       = "CVCEnablePoison",
					label     = "⑦ 毒警告（毒緑・呼吸パルス）",
					shortDesc = "毒を受けた際に四隅へ毒緑の滲みビネットを表示",
					desc      = "毒状態（Poison）の間、画面端が毒緑に緩やかに脈動します。乱戦中に毒を見落として回復連打してしまう事故を防ぎます。",
					type      = "boolean",
					getValue  = function() return S.enablePoison ~= false end,
					setValue  = function(val)
						S.enablePoison = (val == true)
						saveAndEvalVignette()
					end,
				},
				{
					key       = "CVCEnableParalyze",
					label     = "⑧ 麻痺 / 凍結警告（青白・氷結コーナー）",
					shortDesc = "パラライズ・拘束中に四隅へ青白い氷結エッジを表示",
					desc      = "麻痺（Paralyze）や拘束状態の間、専用氷結テクスチャで画面四隅に青白い結晶エッジを点灯し、即時解除（トラップポーチ等）を促します。",
					type      = "boolean",
					getValue  = function() return S.enableParalyze ~= false end,
					setValue  = function(val)
						S.enableParalyze = (val == true)
						saveAndEvalVignette()
					end,
				},
				{
					key       = "CVCEnableStealth",
					label     = "⑨ ハイド / インビジ枠（蒼銀・解除時即消灯）",
					shortDesc = "隠密中のみ四隅に静かな蒼銀フレームを表示し、露見時に即消灯",
					desc      = "ハイド（Hidden）やインビジビリティ（Invisibility）の間、四隅を静かな蒼銀で縁取ります。探知や歩数切れで姿が現れた瞬間に素早く消灯するため、意図しない露見にすぐ気づけます。",
					type      = "boolean",
					getValue  = function() return S.enableStealth ~= false end,
					setValue  = function(val)
						S.enableStealth = (val == true)
						saveAndEvalVignette()
					end,
				},
				{
					key             = "CVCVignettePreview",
					label           = "⑩ 3秒間ライブプレビュー確認",
					shortDesc       = "各色の見え方・強度を街中でもその場で3秒間テスト表示",
					desc            = "クリックした状態のビネットを現在の強度設定で 3 秒間テスト点灯します（戦闘中でなくても濃さ・色味・中央視界のクリアさを確認できます）。",
					type            = "choice",
					choices         = { "mortal", "lowhp", "poison", "paralyze", "stealth" },
					choiceBtnWidth  = 66,
					choiceBtnGap    = 4,
					choiceFontScale = 0.76,
					getValue        = function()
						return (CVC and CVC.PreviewState) or ""
					end,
					setValue        = function(val)
						if CVC and CVC.PreviewVignette then
							CVC.PreviewVignette(tostring(val or ""), 3.0)
						end
					end,
					formatChoice    = function(c)
						if c == "mortal"   then return "モータル" end
						if c == "lowhp"    then return "HP危機" end
						if c == "poison"   then return "毒" end
						if c == "paralyze" then return "麻痺" end
						if c == "stealth"  then return "ハイド" end
						return tostring(c)
					end,
					formatChoiceTooltip = function(c)
						if c == "mortal"   then return "モータルストライク警告（黄色・最優先）を3秒間プレビュー表示します。" end
						if c == "lowhp"    then return "HP 危機警告（深紅・心拍パルス）を3秒間プレビュー表示します。" end
						if c == "poison"   then return "毒警告（毒緑・呼吸パルス）を3秒間プレビュー表示します。" end
						if c == "paralyze" then return "麻痺 / 凍結警告（青白・氷結コーナー）を3秒間プレビュー表示します。" end
						if c == "stealth"  then return "ハイド / インビジ枠（蒼銀）を3秒間プレビュー表示します。" end
						return ""
					end,
				},
			}
		elseif subTab == "compass" then
			local function saveAndEvalCompass()
				if CVC then
					if CVC.SaveSettings then CVC.SaveSettings() end
					if CVC.EvaluateCompassNow then CVC.EvaluateCompassNow() end
				end
			end
			return {
				{
					key       = "CVCCompassMaster",
					label     = "① ラジアル方向コンパスリング（マスター ON / OFF）",
					shortDesc = "自キャラ中心の極薄透過リングで宝・死体・画面外PT・ピンの方角を指示（初期ON）",
					desc      = "自キャラを中心にクリック透過の極薄コンパスリングを配置し、UOの45°アイソメトリック北（右上45°）へ厳密補正した円弧ポインターで目的地の方角を示します。対象が0件のときは自動で非表示・0.00ms待機します。",
					type      = "boolean",
					getValue  = function() return S.compassEnabled ~= false end,
					setValue  = function(val)
						S.compassEnabled = (val == true)
						saveAndEvalCompass()
					end,
				},
				{
					key             = "CVCCompassRadius",
					label           = "② リング半径サイズ（ズーム自動連動）",
					shortDesc       = "自キャラ周囲のリング半径を調整（既定: 標準 135px）",
					desc            = "コンパスリングの基準半径を選択します。3D カメラのズーム倍率に応じて 0.75x〜1.25x の範囲で自然に追従スケーリングします。",
					type            = "number",
					choices         = { 110, 135, 165 },
					choiceBtnWidth  = 86,
					choiceBtnGap    = 6,
					choiceFontScale = 0.78,
					getValue        = function()
						local cur = tonumber(S.compassRadius) or 135
						local best, bestDiff = 135, 999
						for _, c in ipairs({ 110, 135, 165 }) do
							local d = math.abs(cur - c)
							if d < bestDiff then bestDiff = d; best = c end
						end
						return best
					end,
					setValue        = function(val)
						S.compassRadius = tonumber(val) or 135
						saveAndEvalCompass()
					end,
					formatChoice    = function(c)
						if c == 110 then return "小 110px" end
						if c == 165 then return "大 165px" end
						return "標準 135px"
					end,
				},
				{
					key             = "CVCCompassOpacity",
					label           = "③ リング・ポインター透明度",
					shortDesc       = "リングの濃さを調整（既定: 24% 極薄・視界優先）",
					desc            = "ベースリングおよび円弧ポインターの不透明度を調整します。地形や敵の視認性を最優先する場合は 15%〜24%、くっきり視認したい場合は 38%〜55% を選択してください。",
					type            = "number",
					choices         = { 0.15, 0.24, 0.38, 0.55 },
					choiceBtnWidth  = 64,
					choiceBtnGap    = 5,
					choiceFontScale = 0.78,
					getValue        = function()
						local cur = tonumber(S.compassOpacity) or 0.24
						local best, bestDiff = 0.24, 999
						for _, c in ipairs({ 0.15, 0.24, 0.38, 0.55 }) do
							local d = math.abs(cur - c)
							if d < bestDiff then bestDiff = d; best = c end
						end
						return best
					end,
					setValue        = function(val)
						S.compassOpacity = tonumber(val) or 0.24
						saveAndEvalCompass()
					end,
					formatChoice    = function(c)
						return string.format("%d%%", math.floor((tonumber(c) or 0.24) * 100 + 0.5))
					end,
				},
				{
					key       = "CVCCompassShowDist",
					label     = "④ 距離テキスト表示（例: 42m）",
					shortDesc = "ポインター外周に目的地までの残りマス数をコンパクト表示",
					desc      = "各円弧ポインターの外周に目的地までの距離（マス数）を表示します。リングと矢じりだけのシンプルな見た目にしたい場合は OFF にしてください。",
					type      = "boolean",
					getValue  = function() return S.compassShowDist ~= false end,
					setValue  = function(val)
						S.compassShowDist = (val == true)
						saveAndEvalCompass()
					end,
				},
				{
					key       = "CVCCompassTreasure",
					label     = "⑤ トレハン宝地点ポインター（金色）",
					shortDesc = "トレハン地図ナビで選択中の宝地点の方角を金色で表示（到着時自動消灯）",
					desc      = "トレハン地図ナビ（TreasureHuntNavi）で選択中の同ファセット宝地点を指します。距離 3 マス以内（到着）または掘出済になると自動で消灯します。",
					type      = "boolean",
					getValue  = function() return S.compassTreasure ~= false end,
					setValue  = function(val)
						S.compassTreasure = (val == true)
						saveAndEvalCompass()
					end,
				},
				{
					key       = "CVCCompassCorpse",
					label     = "⑥ 自分の死体ポインター（シアン色）",
					shortDesc = "死亡〜回収まで自分の死体方向をシアン色で案内",
					desc      = "死亡した位置（MapWindow.DeathLocation およびエンジン死体ウェイポイント）の方向をシアン色のポインターで案内し、死体回収をスムーズにします。",
					type      = "boolean",
					getValue  = function() return S.compassCorpse ~= false end,
					setValue  = function(val)
						S.compassCorpse = (val == true)
						saveAndEvalCompass()
					end,
				},
				{
					key       = "CVCCompassParty",
					label     = "⑦ 画面外 PT メンバー（緑色・12マス超・最大3名）",
					shortDesc = "距離12マス超へ離れた味方の方角を近い順に最大3名まで表示",
					desc      = "同ファセット内で距離 12 マス以上離れたパーティメンバーの方向をエメラルド色のポインターで最大 3 名まで表示します（画面内の至近距離にいる味方は自動非表示）。",
					type      = "boolean",
					getValue  = function() return S.compassParty ~= false end,
					setValue  = function(val)
						S.compassParty = (val == true)
						saveAndEvalCompass()
					end,
				},
				{
					key       = "CVCCompassPin",
					label     = "⑧ マップナビ目的地（紫色）",
					shortDesc = "マップ上でナビ設定した目的地の方角を紫色で案内",
					desc      = "ワールドマップ上でナビゲーション目的地（NavTarget）を設定しているときのみ、その方角をラベンダー色のポインターで表示します（置きっぱなしの通常カスタムピンでは反応しません）。",
					type      = "boolean",
					getValue  = function() return S.compassPin ~= false end,
					setValue  = function(val)
						S.compassPin = (val == true)
						saveAndEvalCompass()
					end,
				},
				{
					key         = "CVCCompassPreview",
					label       = "⑨ 4秒間回転プレビュー確認",
					shortDesc   = "4色すべてのダミー方位ポインターを4秒間回転表示してサイズ・濃さを確認",
					desc        = "トレハン(金)・死体(シアン)・PT(緑)・ピン(紫)の4色ダミーポインターを自キャラ周囲で4秒間滑らかに回転させ、リング半径・透明度・距離ラベルの見え方をその場で確認できます。",
					type        = "action",
					actionText  = "4秒プレビュー",
					actionStyle = "primary",
					onAction    = function()
						if CVC and CVC.PreviewCompass then
							CVC.PreviewCompass(4.0)
						end
					end,
				},
			}
		else
			local WA = Artemis and Artemis.WorldAtmosphere
			local WS = (WA and WA.Settings) or {}
			local function saveAndEvalWA()
				if WA then
					if WA.SaveSettings then WA.SaveSettings() end
					if WA.EvaluateNow then WA.EvaluateNow() end
				end
			end
			local statusTxt = (WA and WA.GetStatusSummaryText and WA.GetStatusSummaryText()) or "現在地: 待機中"
			return {
				{
					key             = "WAMode",
					label           = "① 動的天候・環境エフェクト（動作モード）",
					shortDesc       = "自動(エリア＆天体時計) / ①氷雪 / ③木漏れ日 / ④雨天 / OFF を切替（初期: 自動）",
					desc            = "多重視差GPU環境演出の動作モードを選択します。『自動』では氷雪エリアで雪が舞い、地上では天体時計の朝/昼/夕/夜に応じた木漏れ日＆色温度トーンが連動します（ダンジョン内は自動消灯・0.00ms待機）。",
					type            = "choice",
					choices         = { "auto", "snow", "sunbeam", "rain", "off" },
					choiceBtnWidth  = 70,
					choiceBtnGap    = 4,
					choiceFontScale = 0.74,
					getValue        = function() return WS.mode or "auto" end,
					setValue        = function(val)
						local nextMode = tostring(val or "auto")
						if WA and WA.RememberNonOffMode then
							if nextMode ~= "off" then
								WA.RememberNonOffMode(nextMode)
							elseif WS.mode and WS.mode ~= "off" then
								WA.RememberNonOffMode(WS.mode)
							end
						end
						WS.mode = nextMode
						saveAndEvalWA()
					end,
					formatChoice    = function(c)
						if c == "auto"    then return "自動" end
						if c == "snow"    then return "①氷雪" end
						if c == "sunbeam" then return "③木漏れ日" end
						if c == "rain"    then return "④雨天" end
						return "OFF"
					end,
					formatChoiceTooltip = function(c)
						if c == "auto"    then return "【自動連動（既定）】\n氷雪エリアでは雪、地上では天体時計の朝/昼/夕/夜に合わせた木漏れ日＆色温度を自動演出します（ダンジョン内は自動消灯）。" end
						if c == "snow"    then return "【① 氷雪・吹雪パララックス固定】\n場所にかかわらず遠近2層の舞い雪＋冷気ビネットを常時表示します。" end
						if c == "sunbeam" then return "【③ 木漏れ日・夕暮れ固定】\n場所・時間にかかわらず黄金の木漏れ日ゴッドレイ＆暖色トーンを常時表示します。" end
						if c == "rain"    then return "【④ 雨天パララックス固定】\n遠近2層の斜め雨筋＋しっとり暗調トーンを常時表示します。" end
						return "【OFF】\nすべての天候・環境エフェクトを停止します（アイドル 0.00ms）。"
					end,
				},
				{
					key             = "WADensity",
					label           = "② エフェクトの濃さ（不透明度）",
					shortDesc       = "天候・光条の濃さを調整（既定: 45% 控えめ）",
					desc            = "雪・雨・木漏れ日・時間帯トーン全体の濃さを調整します。通常プレイでは 35%〜45% が視界と見栄えのバランスに優れ、記念撮影時は 65%〜100% で映えます。",
					type            = "number",
					choices         = { 0.20, 0.35, 0.45, 0.65, 0.85, 1.00 },
					choiceBtnWidth  = 50,
					choiceBtnGap    = 4,
					choiceFontScale = 0.76,
					getValue        = function()
						local cur = tonumber(WS.density) or 0.45
						local best, bestDiff = 0.45, 999
						for _, c in ipairs({ 0.20, 0.35, 0.45, 0.65, 0.85, 1.00 }) do
							local d = math.abs(cur - c)
							if d < bestDiff then bestDiff = d; best = c end
						end
						return best
					end,
					setValue        = function(val)
						WS.density = tonumber(val) or 0.45
						saveAndEvalWA()
					end,
					formatChoice    = function(c)
						return string.format("%d%%", math.floor((tonumber(c) or 0.45) * 100 + 0.5))
					end,
				},
				{
					key             = "WAWarFade",
					label           = "③ 戦闘モード（War）突入時の自動減衰",
					shortDesc       = "戦闘中は自動で薄くして視認性を最優先保護（既定: 30%へ減衰）",
					desc            = "戦闘モード（War Mode）に入った際の環境エフェクト挙動を設定します。『30%へ減衰』にすると雰囲気を残しつつ敵やエフェクトの見やすさを守れます。",
					type            = "choice",
					choices         = { "30", "0", "100" },
					choiceBtnWidth  = 96,
					choiceBtnGap    = 5,
					choiceFontScale = 0.76,
					getValue        = function() return WS.warFadeMode or "30" end,
					setValue        = function(val)
						WS.warFadeMode = tostring(val or "30")
						saveAndEvalWA()
					end,
					formatChoice    = function(c)
						if c == "0"   then return "一時停止" end
						if c == "100" then return "維持" end
						return "30%へ減衰"
					end,
					formatChoiceTooltip = function(c)
						if c == "0"   then return "戦闘モード（War）中は環境エフェクトを完全に一時停止します。" end
						if c == "100" then return "戦闘モード（War）中も濃さを変えずそのまま維持します。" end
						return "戦闘モード（War）中は環境エフェクトの濃さを滑らかに 30% へ落とします（推奨）。"
					end,
				},
				{
					key       = "WATimeToneSync",
					label     = "④ 木漏れ日・時間帯トーン自動連動（朝 / 昼 / 夕 / 夜）",
					shortDesc = "自動モード時、天体時計と連動し木漏れ日・朝焼け・夕陽・月光を表示（OFFで木漏れ日消灯）",
					desc      = "自動モード時、既存の天体時計（ChronoClock）の現在時刻に応じて夜明け（黄金薔薇）・昼（爽快白金）・夕暮れ（琥珀茜）・深夜（蒼銀月光）の木漏れ日と色温度を自動演出します。OFF にすると自動モード時の木漏れ日・時間帯トーンを消灯し、⑤氷雪エリア自動切替のみを活かす運用ができます。",
					type      = "boolean",
					getValue  = function() return WS.timeToneSync ~= false end,
					setValue  = function(val)
						WS.timeToneSync = (val == true)
						saveAndEvalWA()
					end,
				},
				{
					key       = "WAAutoSnow",
					label     = "⑤ 氷雪エリア自動切替（ダガー島 / 氷原）",
					shortDesc = "自動モード時、氷雪エリアへ入ると自動で雪パララックスへ切替",
					desc      = "自動モード時、ダガー島（アイス島）やロストランド北部・イルシェナー北部などの氷雪エリアに滞在すると自動で①氷雪パララックスへ切り替わります。",
					type      = "boolean",
					getValue  = function() return WS.autoSnow ~= false end,
					setValue  = function(val)
						WS.autoSnow = (val == true)
						saveAndEvalWA()
					end,
				},
				{
					key       = "WAStatusInfo",
					noAutoNum = true,
					label     = statusTxt,
					shortDesc = "現在のエリア・時間帯判定と適用中の環境演出（右ボタンでON/OFF即時切替可）",
					desc      = "現在のファセット・UO時間帯および適用中の天候演出を表示します。右のボタンで環境演出の ON / OFF をワンクリック切替でき、上段①の動作モードとも連動します。",
					type      = "boolean",
					getValue  = function()
						local eff = (WA and WA.GetEffectiveMode and WA.GetEffectiveMode()) or (WS.mode or "auto")
						return eff ~= "off"
					end,
					setValue  = function(val)
						if WA and WA.ToggleEnabled then
							WA.ToggleEnabled(val == true)
						else
							if val == true then
								local restore = (WA and WA._LastNonOffMode) or "auto"
								if restore == "" or restore == "off" then restore = "auto" end
								WS.mode = restore
							else
								if WA and WS.mode and WS.mode ~= "off" then
									WA._LastNonOffMode = WS.mode
								end
								WS.mode = "off"
							end
							saveAndEvalWA()
						end
					end,
				},
			}
		end
	end

	if catId == "Tooltip" then
		return {
			{
				key       = "TooltipShowSelf",
				label     = "① 自分へのツールチップ",
				shortDesc = "3Dフィールド上などで自キャラにマウスを合わせた際に出る名前ツールチップを表示（既定: ON）",
				desc      = "3Dフィールド中央の自キャラへマウスカーソルを合わせたときに表示される自キャラ名ツールチップの有効 / 無効を切り替えます。OFF にすると移動やターゲット操作中に画面中央をマウスが通過した際の誤表示を防げます（装備・バッグ内アイテム・ペット・他PC・敵・UIボタンのツールチップには一切影響しません）。",
				type      = "boolean",
				getValue  = function()
					return (ItemProperties and ItemProperties.IsSelfTooltipEnabled and ItemProperties.IsSelfTooltipEnabled()) ~= false
				end,
				setValue  = function(val)
					if ItemProperties and ItemProperties.SetSelfTooltipEnabled then
						ItemProperties.SetSelfTooltipEnabled(val == true)
					end
				end,
			},
		}
	end

	if catId == "ViewEffects" or catId == "Effects" or catId == "FieldEffects" or catId == "OverheadFxView" then
		local FE  = Artemis and Artemis.FieldEffect
		local S   = (FE and FE.Settings) or {}
		local Cam = Artemis and Artemis.Camera
		local subTab
		if catId == "OverheadFxView" then
			subTab = (SM.ActiveSubTabs and SM.ActiveSubTabs.OverheadFxView) or "combatfx"
		elseif catId == "Effects" then
			subTab = (SM.ActiveSubTabs and SM.ActiveSubTabs.Effects) or "combatfx"
		else
			subTab = (SM.ActiveSubTabs and SM.ActiveSubTabs.ViewEffects) or "camera"
		end

		local function saveAndRefreshFE()
			if FE then
				if FE.SaveSettings then FE.SaveSettings() end
				if FE.RefreshStudioUI then FE.RefreshStudioUI() end
			end
		end

		if subTab == "spotter" then
			local PS = Artemis and Artemis.PlayerSpotter
			return {
				{
					key       = "PlayerSpotterEnabled",
					label     = "① 視界プレイヤーをチャット欄へ通知",
					shortDesc = "視界に入った他プレイヤーを悪名5色分け＆8方向の方角付きでチャット出力（既定OFF）",
					desc      = "キャラクターの視界に入った他プレイヤー（PC）を、悪名に応じた5色分け（青=無罪 / 緑=同盟 / 橙=敵対 / 灰=犯罪 / 赤=PK）と8方向の方角付きでチャット欄へ自動出力します。NPC・ガード・ベンダー・モンスター・自ペットは自動除外され、機能OFF時は負荷完全0.00msです。",
					type      = "boolean",
					getValue  = function()
						return (PS and PS.GetSetting and PS.GetSetting("Enabled")) == true
					end,
					setValue  = function(val)
						if PS and PS.SetSetting then
							PS.SetSetting("Enabled", val == true)
						end
					end,
				},
				{
					key             = "PlayerSpotterFilter",
					label           = "② 通知対象フィルタ",
					shortDesc       = "チャット通知する他プレイヤーの悪名範囲を選択",
					desc            = "視界プレイヤー通知の対象を『全プレイヤー』『警戒対象のみ(赤・橙・灰)』『青以外(緑・橙・灰・赤)』の3モードから選択します。フェルッカやチャンピオン湧きで警戒対象だけを通知したい場合に便利です。",
					type            = "string",
					choices         = { "all", "hostile", "nonblue" },
					choiceBtnWidth  = 118,
					choiceBtnGap    = 5,
					choiceFontScale = 0.72,
					getValue        = function()
						return (PS and PS.GetSetting and PS.GetSetting("Filter")) or "all"
					end,
					setValue        = function(val)
						if PS and PS.SetSetting then
							PS.SetSetting("Filter", tostring(val or "all"))
						end
					end,
					formatChoice    = function(c)
						local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
						if c == "hostile" then return isEn and "Hostile Only" or "警戒対象のみ" end
						if c == "nonblue" then return isEn and "Non-Blue" or "青以外" end
						return isEn and "All Players" or "全プレイヤー"
					end,
				},
				{
					key       = "PlayerSpotterExcludeParty",
					label     = "③ パーティメンバーを除外",
					shortDesc = "同じパーティのメンバーは視界通知から除外（既定ON）",
					desc      = "ON（既定）にすると、現在パーティを組んでいる味方メンバーが視界に入り直してもチャット通知を行いません。",
					type      = "boolean",
					getValue  = function()
						return (PS and PS.GetSetting and PS.GetSetting("ExcludeParty")) ~= false
					end,
					setValue  = function(val)
						if PS and PS.SetSetting then
							PS.SetSetting("ExcludeParty", val == true)
						end
					end,
				},
				{
					key             = "PlayerSpotterCooldown",
					label           = "④ 再通知クールダウン",
					shortDesc       = "一度視界外へ出た同一プレイヤーを再通知するまでの待機時間（既定60秒）",
					desc            = "視界内に滞在中は1回のみ通知し、一度視界外へ出たプレイヤーが再び視界へ入った際に再通知を抑止するクールダウン時間（30秒 / 60秒 / 180秒）を設定します。",
					type            = "number",
					choices         = { 30, 60, 180 },
					choiceBtnWidth  = 78,
					choiceBtnGap    = 6,
					choiceFontScale = 0.76,
					getValue        = function()
						return (PS and PS.GetSetting and PS.GetSetting("Cooldown")) or 60
					end,
					setValue        = function(val)
						if PS and PS.SetSetting then
							PS.SetSetting("Cooldown", tonumber(val) or 60)
						end
					end,
					formatChoice    = function(c)
						local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
						local n = tonumber(c) or 60
						return isEn and (tostring(n) .. "s") or (tostring(n) .. "秒")
					end,
				},
			}
		end

		if subTab == "skillfx" then
			local totalCnt, visCnt, castCnt = 0, 0, 0
			if FE and FE.GetDetectHiddenMarkCount then
				totalCnt, visCnt, castCnt = FE.GetDetectHiddenMarkCount()
			end
			local THN = Artemis and Artemis.TreasureHuntNavi
			local digTotal, digVis, digCasts = 0, 0, 0
			if THN and THN.GetGroundMarkerCount then
				digTotal, digVis, digCasts = THN.GetGroundMarkerCount()
			end
			return {
				{
					key       = "FESkillDetectHidden",
					label     = "① 探知(DH) 『円』大半球＆薄透過タイル (Ghost Veil)",
					shortDesc = "発動時に『円』オーラ半球が広がり、見やすい薄透過すりガラスタイル(7×7)を固定表示",
					desc      = "探知（Detecting Hidden）スキル使用時に、クリック（ターゲット）地点を中心に3D『円』オーラ半球が展開し、霧散と同時に周囲3ブロック（7×7・内側シアン薄透過／外周ゴールド細枠／中心シアンリング）へ地形や敵を遮らない薄透過すりガラスタイル（Ghost Veil）を静的固定表示します。マークは設定時間（既定180秒・30〜600秒で変更可）で自動消去（残り10秒フェードアウト・再探知で延長／手動全消去も可）されます。",
					type      = "boolean",
					getValue  = function()
						return S.detectHiddenEnabled ~= false
					end,
					setValue  = function(val)
						S.detectHiddenEnabled = (val == true)
						if not S.detectHiddenEnabled and FE and FE.DH and DoesWindowNameExist(FE.DH_OVERLAY_WIN) then
							WindowSetShowing(FE.DH_OVERLAY_WIN, false)
							FE.DH.visible = false
						end
						saveAndRefreshFE()
					end,
				},
				{
					key             = "FESkillDetectHiddenOpacity",
					label           = "② 探知(DH) タイルの濃さ（不透明度）",
					shortDesc       = "薄透過すりガラスタイルの不透明度を調整（15〜100%・既定50%）",
					desc            = "探知(DH)で地面に表示される薄透過すりガラス面（Ghost Veil）の濃さを調整します。周囲の地形や敵をより優先したい場合は 15%〜30%、明るい地面ではっきり確認したい場合は 70%〜100% に設定できます（変更は表示中のタイルへ即反映）。",
					type            = "number",
					choices         = { 0.15, 0.30, 0.50, 0.70, 0.85, 1.00 },
					choiceBtnWidth  = 48,
					choiceBtnGap    = 4,
					choiceFontScale = 0.78,
					getValue        = function()
						local cur = tonumber(S.dhTileOpacity) or 0.50
						local best, bestDiff = 0.50, 999
						for _, c in ipairs({ 0.15, 0.30, 0.50, 0.70, 0.85, 1.00 }) do
							local d = math.abs(cur - c)
							if d < bestDiff then
								bestDiff = d
								best = c
							end
						end
						return best
					end,
					setValue        = function(val)
						S.dhTileOpacity = math.max(0.15, math.min(1.00, tonumber(val) or 0.50))
						saveAndRefreshFE()
					end,
					formatChoice    = function(c)
						return string.format("%d%%", math.floor((tonumber(c) or 0.50) * 100 + 0.5))
					end,
				},
				{
					key             = "FESkillDetectHiddenTtl",
					label           = "③ 探知(DH) 格子の自動消滅時間",
					shortDesc       = "地面に残る探知(DH)タイルが自動消去されるまでの時間（30〜600秒・既定180秒）",
					desc            = "探知(DH)で地面に表示される薄透過すりガラスタイル（Ghost Veil）が自然消滅するまでの秒数を設定します（30秒／60秒／120秒／180秒／300秒／600秒・既定180秒）。消滅の残り10秒前から滑らかにフェードアウトし、同じ場所を再探知すると期限が延長されます。設定変更は現在表示中のタイルにも即反映されます（消し忘れ防止のため無制限は設けていません）。",
					type            = "number",
					choices         = { 30, 60, 120, 180, 300, 600 },
					choiceBtnWidth  = 50,
					choiceBtnGap    = 4,
					choiceFontScale = 0.76,
					getValue        = function()
						if FE and FE.GetDetectHiddenMarkTtlSec then
							return FE.GetDetectHiddenMarkTtlSec()
						end
						return tonumber(S.dhMarkTtlSec) or 180
					end,
					setValue        = function(val)
						if FE and FE.ApplyDetectHiddenMarkTtl then
							FE.ApplyDetectHiddenMarkTtl(val)
						else
							S.dhMarkTtlSec = tonumber(val) or 180
						end
						saveAndRefreshFE()
					end,
					formatChoice    = function(c)
						local n = math.floor((tonumber(c) or 180) + 0.5)
						local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
						return isEn and string.format("%ds", n) or string.format("%d秒", n)
					end,
				},
				{
					key             = "FESkillDetectHiddenClear",
					label           = string.format("④ 現在の探知(DH) 格子数: %d 個（画面内 %d / %d 回）", totalCnt, visCnt, castCnt),
					shortDesc       = "ホットバーの探知スキル右クリックからも一括消去できます",
					desc            = "現在フィールドに保持・表示している探知(DH)薄透過タイルマークの数です。右のボタン（またはホットバーに設置した探知スキルの右クリックメニュー）からすべてのタイルマークを一括消去できます。",
					type            = "action",
					actionText      = "格子マーク全消去",
					actionStyle     = "danger",
					actionBtnWidth  = 156,
					actionFontScale = 0.78,
					onAction        = function()
						if FE and FE.ClearDetectHiddenMarks then
							FE.ClearDetectHiddenMarks(false)
						end
					end,
				},
			}
		end

		if subTab == "combatfx" then
			-- Extensible Combat Effect Menu Registry:
			-- Set visible = true or append a new entry to expose additional effects with automatic numbering.
			local numBadges = { "①", "②", "③", "④", "⑤", "⑥", "⑦", "⑧", "⑨", "⑩" }
			local combatFxRegistry = {
				{
					id      = "master_toggle",
					visible = true,
					build   = function(badge)
						return {
							key       = "FEGlobalEnable",
							label     = badge .. " フィールドエフェクト全体 ON / OFF",
							shortDesc = "ONで戦闘エフェクトを有効化（描画品質・サイズは最適値に自動固定）",
							desc      = "フィールドエフェクト全体のマスタースイッチです。描画負荷モードやサイズ倍率は最適値（2層シャープ描画・100%）に固定されているため、ON/OFFだけで迷わず利用できます。",
							type      = "boolean",
							getValue  = function()
								return S.enabled == true
							end,
							setValue  = function(val)
								S.enabled      = (val == true)
								S.perfMode     = "FULL"
								S.evasionScale = 1.00
								saveAndRefreshFE()
							end,
						}
					end,
				},
				{
					id      = "wwa_slash",
					visible = true,
					build   = function(badge)
						return {
							key             = "FEWwaConfig",
							label           = badge .. " WWA（回転斬撃）演出",
							shortDesc       = "武器属性色で周囲1キャラ分を薙ぎ払う3D斬撃",
							desc            = "Whirlwind Attack 発動時に、現在装備している武器の最大ダメージ属性（物理・炎・冷気・毒・エネルギー）を自動選択し、カメラのズーム倍率に連動した周囲1キャラクター分の範囲で3D回転斬撃を描画します。",
							type            = "choice_action",
							choices         = { "on", "off" },
							choiceBtnWidth  = 78,
							choiceBtnGap    = 6,
							choiceFontScale = 0.80,
							getValue        = function()
								return (S.wwaEnabled == true) and "on" or "off"
							end,
							setValue        = function(val)
								if val == "on" then
									S.enabled      = true
									S.wwaEnabled   = true
									S.wwaColorMode = "AUTO"
								else
									S.wwaEnabled   = false
								end
								saveAndRefreshFE()
							end,
							formatChoice    = function(c)
								if c == "on" then return "有効" end
								return "OFF"
							end,
							actionText      = "▶ 試写",
							actionBtnWidth  = 86,
							actionStyle     = "primary",
							onAction        = function()
								if FE and FE.TriggerWWA then
									FE.TriggerWWA(1, nil, true)
								end
							end,
						}
					end,
				},
				{
					id      = "bard_mastery_aura",
					visible = true,
					build   = function(badge)
						return {
							key             = "FEBardMasteryAura",
							label           = badge .. " バードマスタリー独自オーラ（既定 OFF）",
							shortDesc       = "【任意演出・既定OFF】バードマスタリー演奏中の独自3Dオーラ（pf>=1時は自動半透明）",
							desc            = "バードマスタリー（沈静化・扇動・不調和）の演奏バフ維持中に、自キャラ周囲へ独自の 3D 音符・波動オーラを表示します。既定は OFF（UO オリジナル優先・オプトイン）。パーティクル設定が「自分（1）」以上のときは UO オリジナル演出と重なりすぎないよう自動で半透明（45%）へ調和されます。",
							type            = "choice",
							choices         = { "on", "off" },
							choiceBtnWidth  = 74,
							choiceBtnGap    = 4,
							getValue        = function()
								return (S.bardMasteryAuraEnabled == true) and "on" or "off"
							end,
							setValue        = function(val)
								local b = (val == "on")
								S.bardMasteryAuraEnabled = b
								saveAndRefreshFE()
								if FE then
									if b and FE.RefreshBardMasteryState then
										pcall(FE.RefreshBardMasteryState)
									elseif not b and FE.HideBardMasteryAura then
										pcall(FE.HideBardMasteryAura)
									end
								end
							end,
							formatChoice    = function(c)
								if c == "on" then return "有効" end
								return "OFF"
							end,
							formatChoiceTooltip = function(c)
								if c == "on" then
									return "バードマスタリー演奏中の独自3Dオーラを有効化（パーティクル「自分」以上では半透明 45% に自動調和）"
								end
								return "バードマスタリー独自オーラを無効化（既定 OFF・UO オリジナル演出のみ）"
							end,
						}
					end,
				},
				-- Optional future effect slots (set visible = true to re-enable or add new entries below):
				{
					id      = "sub_shields",
					visible = false,
					build   = function(badge)
						return {
							key       = "FESubShields",
							label     = badge .. " 防御バフ（自信・反撃・ギフト・フェイント）可視化",
							shortDesc = "Confidence / Counter Attack / Attunement / Feint の効果中シールド表示",
							desc      = "ONにすると武士道 Confidence / Counter Attack、織成呪文 Attunement、武器特技 Feint の効果時間中にも属性色シールドを表示します。",
							type      = "boolean",
							getValue  = function() return S.subShieldEnabled == true end,
							setValue  = function(val)
								local b = (val == true)
								S.subShieldEnabled   = b
								S.confidenceEnabled  = b
								S.counterEnabled     = b
								S.attuneEnabled      = b
								S.feintShieldEnabled = b
								if b then S.enabled = true end
								saveAndRefreshFE()
							end,
						}
					end,
				},
				{
					id      = "spm_armed",
					visible = false,
					build   = function(badge)
						return {
							key       = "FESpmArmed",
							label     = badge .. " SPM 待機中（Armed）の足元リング表示",
							shortDesc = "Primary(黄金) / Secondary(シアン) セット中に足元リングを常時点灯",
							desc      = "武器スペシャルムーブをセットしている間、足元に待機リングを表示します。",
							type      = "boolean",
							getValue  = function() return S.spmArmedEnabled == true end,
							setValue  = function(val)
								local b = (val == true)
								S.spmArmedEnabled = b
								if b then S.enabled = true end
								saveAndRefreshFE()
							end,
						}
					end,
				},
				{
					id      = "spm_impact",
					visible = false,
					build   = function(badge)
						return {
							key             = "FESpmImpactConfig",
							label           = badge .. " 単体SPM ヒット閃光（DS / AI等）",
							shortDesc       = "単体SPM命中時にクロス斬撃・貫通閃光を表示",
							desc            = "Double Strike・Armor Ignore・Mortal Strike 等の単体SPM命中時にクロス閃光を表示します。",
							type            = "choice_action",
							choices         = { "AUTO", "GOLD", "CRIMSON", "CYAN", "OFF" },
							choiceBtnWidth  = 50,
							choiceBtnGap    = 3,
							choiceFontScale = 0.76,
							getValue        = function()
								if S.spmImpactEnabled ~= true then return "OFF" end
								return S.spmImpactColorMode or "AUTO"
							end,
							setValue        = function(val)
								if val == "OFF" then
									S.spmImpactEnabled = false
								else
									S.enabled            = true
									S.spmImpactEnabled   = true
									S.spmImpactColorMode = tostring(val or "AUTO")
								end
								saveAndRefreshFE()
							end,
							formatChoice    = function(c)
								if c == "GOLD"    then return "黄金" end
								if c == "CRIMSON" then return "紅蓮" end
								if c == "CYAN"    then return "閃光青" end
								if c == "OFF"     then return "OFF" end
								return "自動色"
							end,
							actionText      = "▶ 試写",
							actionBtnWidth  = 80,
							actionStyle     = "primary",
							onAction        = function()
								if FE and FE.TriggerSPMImpact then
									FE.TriggerSPMImpact(7, 0, true)
								end
							end,
						}
					end,
				},
			}

			local displayIdx = 0
			for i = 1, #combatFxRegistry do
				local reg = combatFxRegistry[i]
				if reg and reg.visible and type(reg.build) == "function" then
					displayIdx = displayIdx + 1
					local badge = numBadges[displayIdx] or (tostring(displayIdx) .. ".")
					table.insert(list, reg.build(badge))
				end
			end

			local CE = Artemis and Artemis.CombatEffects
			table.insert(list, {
				key            = "FE2DCombatWarnings",
				label          = "③ 画面中央2D警告（HP低下・武装解除等）",
				shortDesc      = "HP危機・武装解除・破片・CS警告 (初期OFF)",
				desc           = "画面中央に表示される2D戦闘警告オーバーレイ（HP危機・スタミナ枯渇・武装解除・武器破片残留・コープスキン警告）の有効化とテスト再生を行います。",
				type           = "choice_action",
				choices        = { "on", "off" },
				choiceBtnWidth = 74,
				choiceBtnGap   = 4,
				getValue       = function()
					local on = (CE and CE.IsGroupEnabled and CE.IsGroupEnabled("status"))
						or (S.centerScreenMaster == true and S.centerScreenStatus == true)
					return on and "on" or "off"
				end,
				setValue       = function(val)
					local b = (val == "on")
					S.centerScreenMaster = b
					S.centerScreenStatus = b
					S.centerScreenCombat = b
					if b then S.enabled = true end
					if CE and CE.SetGroupEnabled then
						CE.SetGroupEnabled("status", b)
						CE.SetGroupEnabled("shatter", b)
						CE.SetGroupEnabled("corpse", b)
					else
						saveAndRefreshFE()
					end
				end,
				formatChoice   = function(c)
					if c == "on" then return "有効" end
					return "OFF"
				end,
				actionText     = "▶ 警告試写",
				actionBtnWidth = 90,
				actionStyle    = "primary",
				onAction       = function()
					if CenterScreenText and CenterScreenText.PreviewBanner then
						CenterScreenText.PreviewBanner("bloodoath")
					elseif CE and CE.PreviewEffect then
						CE.PreviewEffect("SHATTER_HOLD")
					elseif FE and FE.TriggerCenterScreenAlert then
						FE.TriggerCenterScreenAlert("splintering", true)
					end
				end,
			})

			table.insert(list, {
				key            = "FECenterScreenPos",
				label          = "④ センターアナウンス表示位置",
				shortDesc      = "バナー表示位置を4箇所から選択（初期:中央上）",
				desc           = "画面中央アナウンス・2D警告バナーの表示位置を「中央上（標準）」「中央」「右上」「左上」から選択します。選択時にプレビューを表示します。",
				type           = "choice",
				choices        = { "topcenter", "center", "topright", "topleft" },
				choiceBtnWidth = 88,
				choiceBtnGap   = 4,
				getValue       = function()
					if CenterScreenText and CenterScreenText.GetPosition then
						return CenterScreenText.GetPosition()
					end
					return S.centerScreenPos or "topcenter"
				end,
				setValue       = function(val)
					S.centerScreenPos = val
					if CenterScreenText and CenterScreenText.SetPosition then
						CenterScreenText.SetPosition(val)
						CenterScreenText.PreviewBanner("serverdown")
					end
					saveAndRefreshFE()
				end,
				formatChoice   = function(c)
					if c == "topcenter" then return "中央上(標準)" end
					if c == "center" then return "中央" end
					if c == "topright" then return "右上" end
					if c == "topleft" then return "左上" end
					return tostring(c)
				end,
			})

			table.insert(list, {
				key            = "FECenterScreenScale",
				label          = "⑤ センターアナウンス表示サイズ",
				shortDesc      = "バナー表示倍率を6段階から選択（初期:100%）",
				desc           = "画面中央アナウンス・2D警告バナーの表示サイズを 50% / 60% / 70% / 80% / 90% / 100%（標準）から選択します。選択時にプレビューを表示します。",
				type           = "choice",
				choices        = { 50, 60, 70, 80, 90, 100 },
				choiceBtnWidth = 56,
				choiceBtnGap   = 4,
				getValue       = function()
					if CenterScreenText and CenterScreenText.GetScalePct then
						return CenterScreenText.GetScalePct()
					end
					return tonumber(S.centerScreenScale) or 100
				end,
				setValue       = function(val)
					local sc = tonumber(val) or 100
					S.centerScreenScale = sc
					if CenterScreenText and CenterScreenText.SetScalePct then
						CenterScreenText.SetScalePct(sc)
						CenterScreenText.PreviewBanner("artifact")
					end
					saveAndRefreshFE()
				end,
				formatChoice   = function(c)
					if tonumber(c) == 100 then return "100%(標)" end
					return tostring(c) .. "%"
				end,
			})
		end

		if subTab == "combatfx" or subTab == "aoeafk" then
			local vs = Artemis and Artemis.VendorSearch
			-- BUG-079: FEEarthquake (Magery) & FEWither (Necromancy) moved to Skills rail
			-- BUG-426: Removed FEWeaponHitArea (unreliable 2-target damage heuristic)

			table.insert(list, {
				key             = "FEAoEColorMode",
				label           = "④ 範囲衝撃波の属性カラーモード",
				shortDesc       = "呪文別の自動色分け または 5属性カラー固定",
				desc            = "範囲エフェクトの色を呪文ごとに自動切り替えするか、特定の属性色（物理・炎・冷気・毒・エネルギー）に統一するかを選択します。",
				type            = "string",
				choices         = { "AUTO", "PHYSICAL", "FIRE", "COLD", "POISON", "ENERGY" },
				choiceBtnWidth  = 52,
				choiceBtnGap    = 4,
				choiceFontScale = 0.78,
				getValue        = function()
					return S.areaElementMode or S.aoeElementMode or "AUTO"
				end,
				setValue        = function(val)
					local m = tostring(val or "AUTO")
					S.areaElementMode = m
					S.aoeElementMode  = m
					saveAndRefreshFE()
				end,
				formatChoice    = function(c)
					if c == "PHYSICAL" then return "物理" end
					if c == "FIRE"     then return "炎" end
					if c == "COLD"     then return "冷気" end
					if c == "POISON"   then return "毒" end
					if c == "ENERGY"   then return "エネ" end
					return "自動"
				end,
			})

			table.insert(list, {
				key             = "FEAfkAuraConfig",
				label           = "⑤ AFK 切断防止中の保護オーラ演出",
				shortDesc       = "AFK稼働・ハイド保護中に足元魔法陣を表示",
				desc            = "AFK切断防止モード稼働中に足元へ保護魔法陣オーラを表示します。右の［▶ 試写］で見た目を確認できます。",
				type            = "choice_action",
				choices         = { "ARCANE", "EMERALD", "GOLD", "OFF" },
				choiceBtnWidth  = 58,
				choiceBtnGap    = 4,
				choiceFontScale = 0.78,
				getValue        = function()
					if S.afkEffectEnabled ~= true then return "OFF" end
					return S.afkEffectTheme or "ARCANE"
				end,
				setValue        = function(val)
					if val == "OFF" then
						S.afkEffectEnabled = false
					else
						S.enabled          = true
						S.afkEffectEnabled = true
						S.afkEffectTheme   = tostring(val or "ARCANE")
					end
					saveAndRefreshFE()
				end,
				formatChoice    = function(c)
					if c == "EMERALD" then return "翠風緑" end
					if c == "GOLD"    then return "金剛金" end
					if c == "OFF"     then return "OFF" end
					return "蒼星青"
				end,
				actionText      = "▶ 試写",
				actionBtnWidth  = 80,
				actionStyle     = "primary",
				onAction        = function()
					if FE and FE.TriggerStatusPreview then
						FE.TriggerStatusPreview("AFK", 4.5)
					end
				end,
			})

			table.insert(list, {
				key             = "FEVendorReadyRing",
				label           = "⑥ ベンダー検索エリア（安全圏）リング",
				shortDesc       = "検索/メンテ時のみ / 安全圏常時 / OFF(初期)",
				desc            = "非戦闘時かつベンダー検索可能エリア（家・街・宿屋等）にいる際のエメラルドリング表示条件を選択します（初期値: OFF）。『検索/メンテ』ではベンダー検索窓を開いた時またはDBメンテ待機中のみ表示します。",
				type            = "choice_action",
				choices         = { "WINDOW_ONLY", "ALWAYS", "OFF" },
				choiceBtnWidth  = 80,
				choiceBtnGap    = 4,
				choiceFontScale = 0.76,
				getValue        = function()
					if S.vendorReadyEffectEnabled ~= true then return "OFF" end
					return S.vendorReadyDisplayMode or "WINDOW_ONLY"
				end,
				setValue        = function(val)
					if val == "OFF" then
						S.vendorReadyEffectEnabled = false
					else
						S.enabled                  = true
						S.vendorReadyEffectEnabled = true
						S.vendorReadyDisplayMode   = tostring(val or "WINDOW_ONLY")
					end
					saveAndRefreshFE()
				end,
				formatChoice    = function(c)
					if c == "ALWAYS" then return "安全圏常時" end
					if c == "OFF"    then return "OFF" end
					return "検索/メンテ"
				end,
				actionText      = "▶ 試写",
				actionBtnWidth  = 76,
				actionStyle     = "primary",
				onAction        = function()
					if FE and FE.TriggerStatusPreview then
						FE.TriggerStatusPreview("VENDOR_READY", 4.5)
					end
				end,
			})

			return list
		end

		-- subTab == "camera" ("視点・カメラ・基準")
		local curZoom = (Cam and tonumber(Cam.CurrentZoom)) or 16.0
		local refZoom = tonumber(S.referenceZoom) or 16.0
		local zoomPct = math.floor((refZoom / math.max(1.0, curZoom)) * 100 + 0.5)
		local tilePx  = math.floor(((Cam and tonumber(Cam.TileHalfUI)) or 24.0) * 2.0 + 0.5)
		local mountSt = (Cam and Cam.IsMounted) and "騎乗中" or "徒歩"
		if Cam and Cam.IsZoomLocked and Cam.IsZoomLocked() then
			mountSt = mountSt .. "・揺れロック中"
		end

		table.insert(list, {
			key            = "FECalibGrid",
			label          = "① 足元1マス＆3マス基準グリッド",
			shortDesc      = string.format("現在Zoom: %d%% (%.1f) ｜ 1マス幅: %d px ｜ 状態: %s", zoomPct, curZoom, tilePx, mountSt),
			desc           = "ONにすると自キャラの足元に正確な1マスひし形枠（金）と3マス範囲枠（水色）を表示します。トレハンの地面掘りマークや範囲エフェクト・頭上HPバーの位置をカメラ視点に合わせて目視調整できます。",
			type           = "choice_action",
			choices        = { "on", "off" },
			choiceBtnWidth = 76,
			choiceBtnGap   = 4,
			getValue       = function()
				return (S.calibGridEnabled == true) and "on" or "off"
			end,
			setValue       = function(val)
				S.calibGridEnabled = (val == "on")
				if S.calibGridEnabled and FE and FE.UpdateCameraAndTileMetrics then
					FE.UpdateCameraAndTileMetrics(0.05)
				end
				saveAndRefreshFE()
			end,
			formatChoice   = function(c, isSelected)
				if c == "on" then return isSelected and "✓ 表示中" or "□ 表示" end
				return isSelected and "✓ 非表示" or "□ 非表示"
			end,
			actionText     = "▶ 試写",
			actionBtnWidth = 84,
			actionStyle    = "primary",
			onAction       = function()
				if FE and FE.TriggerCalibPreview then
					FE.TriggerCalibPreview(8.0)
				end
			end,
		})

		table.insert(list, {
			key             = "FEAutoZoomCalib",
			label           = "② 3Dカメラズーム追従 ＆ 視点基準校正",
			shortDesc       = string.format("基準Zoom: %.1f ｜ マウスホイール拡大縮小に合わせて1マス幅を自動伸縮", refZoom),
			desc            = "『自動追従』にするとマウスホイールによるカメラのズームイン・アウト（CameraZoom 9.0〜26.0）をリアルタイム計測し、地面の掘りマークや範囲エフェクトを正確なタイル寸法に連動させます。右の［現在視点で校正］を押すと今のカメラの引き具合を100%基準として記録します。",
			type            = "choice_action",
			choices         = { "auto", "fixed" },
			choiceBtnWidth  = 74,
			choiceBtnGap    = 4,
			choiceFontScale = 0.78,
			getValue        = function()
				return (S.autoZoomSync ~= false) and "auto" or "fixed"
			end,
			setValue        = function(val)
				S.autoZoomSync = (val == "auto")
				if FE and FE.State then
					FE.State.activeCalibK       = nil
					FE.State.needBaselineXfer   = false
					FE.State.zoomCalibratedOnce = false
				end
				if FE and FE.UpdateCameraAndTileMetrics then
					FE.UpdateCameraAndTileMetrics(0.05)
				end
				saveAndRefreshFE()
			end,
			formatChoice    = function(c)
				if c == "fixed" then return "固定倍率" end
				return "自動追従"
			end,
			actionText      = "現在視点で校正",
			actionBtnWidth  = 104,
			actionStyle     = "primary",
			onAction        = function()
				if FE and FE.CalibrateCurrentZoomAsReference then
					FE.CalibrateCurrentZoomAsReference()
				end
			end,
		})

		table.insert(list, {
			key       = "FEMotionLockAndTreasure",
			label     = "③ 掘る動作・歩行・騎乗揺れ防止ロック ＆ 宝掘り枠連動",
			shortDesc = "シャベルで掘る前傾動作や騎乗切替時のズーム揺れを止め、宝掘り枠も実寸連動",
			desc      = "ONにするとシャベルやツルハシで地面を掘る前傾アニメーション中や歩行ステップ・騎乗生物の乗り降り時に3Dバウンディングボックス変化によるズーム誤検知をロックし、トレハンの地面掘りグリッド枠も同じ1マス基準座標へ連動させます。",
			type      = "boolean",
			getValue  = function()
				return (S.motionLockEnabled ~= false) and (S.syncTreasureMarker ~= false)
			end,
			setValue  = function(val)
				local b = (val == true)
				S.motionLockEnabled  = b
				S.syncTreasureMarker = b
				saveAndRefreshFE()
			end,
		})

		table.insert(list, {
			key         = "FETileScaleBias",
			label       = "⑤ 1マス基準サイズの全体微調整",
			shortDesc   = "80〜120%｜石畳1マスに合うよう幅を微調整",
			desc        = "足元1マス＆3マス基準グリッド、トレハン地面掘りマーク、および範囲衝撃波の1タイル基準幅を 80% 〜 120% の範囲で微調整します。",
			type        = "slider",
			min         = 80,
			max         = 120,
			step        = 2,
			defaultVal  = 100,
			minHint     = "◀ 80%",
			maxHint     = "120% ▶",
			resetText   = "標準",
			getValue    = function()
				return math.floor(((tonumber(S.tileScaleBias) or 1.0) * 100) + 0.5)
			end,
			setValue    = function(val)
				S.tileScaleBias = (tonumber(val) or 100) / 100.0
				if FE and FE.UpdateCameraAndTileMetrics then
					FE.UpdateCameraAndTileMetrics(0.05)
				end
				saveAndRefreshFE()
			end,
			formatValue = function(c)
				return string.format("%d%%", math.floor((tonumber(c) or 100) + 0.5))
			end,
		})

		table.insert(list, {
			key         = "FEFootCenterOffsetY",
			label       = "⑥ 足元タイル中心の上下微調整",
			shortDesc   = "-40〜+40px｜掘りマーク・衝撃波の中心高さ",
			desc        = "自キャラ足元のタイル中心座標（地面掘りマーク・足元リング・範囲衝撃波の基準点）を上下（-40px 〜 +40px）に微調整します。［標準］でX/Yとも0に戻ります。",
			type        = "slider",
			min         = -40,
			max         = 40,
			step        = 2,
			defaultVal  = 0,
			minHint     = "◀ 上へ",
			maxHint     = "下へ ▶",
			resetText   = "標準",
			getValue    = function()
				return math.floor((tonumber(S.footCenterOffsetY) or 0) + 0.5)
			end,
			setValue    = function(val)
				local v = math.floor((tonumber(val) or 0) + 0.5)
				S.footCenterOffsetY = v
				if v == 0 then
					S.footCenterOffsetX = 0
				end
				saveAndRefreshFE()
			end,
			formatValue = function(c)
				return string.format("%+d px", math.floor((tonumber(c) or 0) + 0.5))
			end,
		})

		table.insert(list, {
			key         = "FEDomeBodyOffsetY",
			label       = "⑦ 防御ドーム・WWAの高さ微調整",
			shortDesc   = "-60〜+60px｜Evasion・WWA・SPM閃光の高さ",
			desc        = "Evasion防御ドーム・WWA回転斬撃・単体SPMクロス閃光の表示高さを -60px 〜 +60px の範囲で微調整します。",
			type        = "slider",
			min         = -60,
			max         = 60,
			step        = 2,
			defaultVal  = 0,
			minHint     = "◀ 上へ",
			maxHint     = "下へ ▶",
			resetText   = "標準",
			getValue    = function()
				return math.floor((tonumber(S.domeOffsetY) or 0) + 0.5)
			end,
			setValue    = function(val)
				local v = math.floor((tonumber(val) or 0) + 0.5)
				S.domeOffsetY = v
				S.aoeOffsetY  = v
				saveAndRefreshFE()
			end,
			formatValue = function(c)
				return string.format("%+d px", math.floor((tonumber(c) or 0) + 0.5))
			end,
		})

		return list
	end

	if catId == "SessionAgent" or catId == "Entertainment" or catId == "ActionGate" then
		local subTab = (SM.ActiveSubTabs and SM.ActiveSubTabs.SessionAgent) or "session"
		if catId == "Entertainment" then subTab = "fun" end
		if catId == "ActionGate"    then subTab = "agent" end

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
				choiceBtnWidth  = 114,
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
			})

			table.insert(list, {
				key             = "DisconnectStyle",
				label           = "② 通信切断時のダイアログ表示方式",
				shortDesc       = "PW再入力不要のスマート再接続（キャラ選択直行）と標準画面を切替",
				desc            = "サーバーから切断された際（無操作タイムアウト・回線瞬断・サーバー再起動等）のダイアログ表示を選択します。",
				type            = "choice",
				choices         = { "artemis", "standard" },
				choiceBtnWidth  = 120,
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
				desc      = "ONにするとハイド（Hiding / Stealth）を一切解除しない無音プロフィール通信（Packet 0xB8）を定期送信し、長時間の離席でも自動切断を防ぎます。",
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
				label     = "⑤ AFK開始時の自動ハイド (Hiding)",
				shortDesc = "AFK開始時に自動で Hiding スキルを実行（ハイド維持は0xB8で継続）",
				desc      = "ONにすると、AFKモードを開始した瞬間に自動で戦闘モードを解除して Hiding スキルを実行します（Hidingスキル所持時・未ハイド時のみ）。稼働中はハイドを解除しない0xB8通信で切断防止を継続します。",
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
				choiceBtnWidth  = 78,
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

		if subTab == "fun" then
			local Ent = Artemis and Artemis.Entertainment
			table.insert(list, {
				key        = "OpenEntHub",
				label      = "① 冒険手帳＆便利ツールを開く",
				shortDesc  = "アイテム鑑定・タロット占い・日本語辞書・天体時計を起動",
				desc       = "上部コントロールバーの [手帳] ボタンと同じ『冒険手帳＆便利ツール』ウィンドウを開きます。",
				type       = "action",
				actionText = "★ 手帳を開く",
				onAction   = function()
					if Ent and Ent.OpenTab then
						Ent.OpenTab(Ent.ActiveTab or "appraise")
					end
				end,
			})
			table.insert(list, {
				key       = "CombatMute",
				label     = "② 戦時・戦闘中の自動退避＆視界保護",
				shortDesc = "Warモード突入時や戦闘中はハブ画面を自動で一時退避し通知を保留",
				desc      = "PvPやボス戦で邪魔にならないよう、戦闘開始時にハブ画面を自動で隠し、戦闘終了後に元へ戻します。",
				type      = "boolean",
				getValue  = function() return Ent and Ent.CombatMuteEnabled == true end,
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
				label     = "③ 実物タロットカード連動起動",
				shortDesc = "カバン内の『タロット』使用時にタロットタブを自動表示",
				desc      = "UO内の実物タロットカードをダブルクリックした際、タロット占い画面を連動して開きます（戦闘中は無効）。",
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
			return list
		end

		-- subTab == "agent"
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
			choiceBtnWidth = 86,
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
	elseif catId == "Party" or catId == "PartyPet" or catId == "PartySync" or catId == "PetLore" or catId == "HpPartyPet" then
		local PW  = Artemis.PartyWindow
		local PS  = Artemis.PartySync
		local TFH = Artemis.TacticalFocusHUD
		local cfg = (PS and PS.Config) or {}
		local subTab = (SM.ActiveSubTabs and (SM.ActiveSubTabs.Party or SM.ActiveSubTabs.PartyPet or SM.ActiveSubTabs.HpPartyPet)) or "pt_sync"
		if catId == "PetLore" then subTab = "petlore" end

		if subTab ~= "petlore" then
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
					label     = "② ソロ時もパーティドックのヘッダーを常時表示",
					shortDesc = "OFF（既定）でパーティ編成中のみ自動表示（ソロ中は [PT] ボタンで一時開閉可）",
					desc      = "OFF（既定）にすると、普段のソロ時はドックを隠し、パーティを組んだ瞬間だけ自動出現・解散時に自動収納されます。ONにするとソロ時も常時表示します。",
					type      = "boolean",
					getValue  = function() return cfg.ShowSoloDock == true end,
					setValue  = function(val)
						cfg.ShowSoloDock = (val == true)
						if not cfg.ShowSoloDock and PW then PW.SoloTempOpen = false end
						saveAndRefreshParty()
					end,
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
					choiceBtnWidth = 124,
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
					key         = "PartyResetDetachedAndBlocks",
					label       = "⑧ 引き抜きバーの一括回収",
					shortDesc   = "散らばった引き抜きPTバーをすべてドックへ戻します",
					desc        = "画面上に引き抜いているパーティメンバーバーをすべて専用ドック内に整列回収します。",
					type        = "action",
					actionText  = "ドックへ一括回収",
					actionStyle = "primary",
					onAction    = function()
						if PW and PW.ReturnAllMembersToDock then PW.ReturnAllMembersToDock() end
					end,
				})
			end
			if subTab == "sync" or subTab == "pt_sync" then
				table.insert(list, {
					key            = "PartyInviteMode",
					label          = "パーティ招待・勧誘ブロック",
					shortDesc      = "通常 / 戦闘中拒否 / 完全ブロック",
					desc           = "【通常】キー入力を奪わない小型トーストで [参加][拒否][今後ブロック] を表示。\n【戦闘中拒否】Warモード・交戦中は自動で0ms拒否。\n【完全拒否】すべてのPT招待を画面に一切出さず0msで自動拒否し、スパム勧誘を完封します。",
					type           = "number",
					choices        = { 1, 2, 3 },
					choiceBtnWidth = 98,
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
					label     = "チャットIgnore＆個別ブロック対象からの招待を自動破棄",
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
				if blockedCount > 0 then
					table.insert(list, {
						key         = "PartyClearInviteBlocks",
						label       = "個別招待ブロックリストをクリア",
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
				table.insert(list, {
					key       = "PartyShowFocusHUD",
					label     = "① 戦術フォーカスHUD (Focus HUD) を有効化",
					shortDesc = "[自分 Focus（固定ピン対応）] と [PT共有目標（SYNC判定）] の2段HUD",
					desc      = "自分の交戦ターゲット（ピン留め固定可）とパーティ共有目標を並べて表示し、ワンクリックでコール送信やアシスト同期ができる戦術HUDを有効化します。",
					type      = "boolean",
					getValue  = function() return cfg.ShowFocusHUD ~= false end,
					setValue  = function(val) cfg.ShowFocusHUD = (val == true); saveAndRefreshParty() end,
				})
				table.insert(list, {
					key       = "PartyFocusHUDPartyOnly",
					label     = "パーティ編成中のみ Focus HUD を自動表示（ソロ時は非表示）",
					shortDesc = "ON（既定）でパーティ参加時に自動出現・解散時に自動収納",
					desc      = "ON（既定）にすると、普段のソロ時は Focus HUD を隠し、パーティを組んだ時だけ自動で表示します。ソロ時にも [自分 Focus 固定] 用として常時出したい場合はOFFにしてください。",
					type      = "boolean",
					getValue  = function() return cfg.FocusHUDPartyOnly ~= false end,
					setValue  = function(val)
						cfg.FocusHUDPartyOnly = (val == true)
						if cfg.FocusHUDPartyOnly and TFH then TFH.SoloTempOpen = false end
						saveAndRefreshParty()
					end,
				})
				table.insert(list, {
					key       = "PartySyncPeerMode",
					label     = "Artemis パーティ同期通信（@ART: 送信）",
					shortDesc = "Artemis同士のターゲット・HP/MP/ST自動同期を送信（既定OFF・非Artemis混在PTはOFF推奨）",
					desc      = "ONにするとパーティメンバーへ @ART: 通信を送信し、UO_Artemis同士でターゲットやHP/MP/STを自動同期します。OFF（既定）ではパーティチャットへの @ART: 送信を一切行わないため、Default UI・CC・他UIの相手チャットへ緑色の @ART: メッセージが出なくなります（自分のチャット欄の @ART: 非表示フィルタは常時有効です）。",
					type      = "boolean",
					getValue  = function() return (tonumber(cfg.SyncPeerMode) or 0) ~= 0 end,
					setValue  = function(val)
						if val == true then
							cfg.SyncPeerMode = 1
							if PartySync and PartySync.SchedulePeerHandshake then
								PartySync.SchedulePeerHandshake(true)
							end
						else
							cfg.SyncPeerMode = 0
							if PartySync then
								PartySync.PendingHandshakeAt = 0
								PartySync.VerifiedPeers      = {}
								PartySync.PingedPeers        = {}
								PartySync.PingRetriedPeers   = {}
							end
						end
						saveAndRefreshParty()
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
					label          = "攻撃トリガー：デバフ・攻撃呪文",
					shortDesc      = "Curse / CS 等の詠唱対象を自動コール",
					desc           = "メイジ・ネクロマンサーが敵にデバフ呪文（または主要攻撃呪文を含む）を詠唱した際、その対象を共有目標として自動コールします。",
					type           = "number",
					choices        = { 0, 1, 2 },
					choiceBtnWidth = 98,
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
					label          = "オートアシスト自動追従（誤爆防止付）",
					shortDesc      = "注視者・リーダーの標的に自動追従",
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
			elseif subTab == "arrow" then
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
					shortDesc      = "70% 〜 150% で視認性を調整",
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
					shortDesc   = "65px(足元)〜130px(外側)で調整",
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
		end

		local AL = Artemis.AnimalLore
		local pinnedName = (AL and AL.PinnedLore and AL.PinnedLore.name and AL.PinnedLore.name ~= "") and AL.PinnedLore.name or nil

		table.insert(list, {
			key            = "LoreDisplayMode",
			label          = "動物学（アニマルロア）の表示方式",
			shortDesc      = "1画面ロア厳選ダッシュボードと標準ガンプを即時切替",
			desc           = "【Artemis (推奨)】全5ページの情報をページ送り不要の1画面に集約し、3Dポートレート・色番号(Hue)/RGBカラーチップ・5属性抵抗合計(/365)・ピン留め差分比較を表示します（画面上のボタンからいつでも0msで標準ガンプへ切替可能）。\n【オリジナル】UO標準のページ送り式動物学ガンプ（Gump 475）をそのまま表示します。",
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
				return (c == "standard") and "オリジナル" or "Artemis"
			end,
		})

		table.insert(list, {
			key            = "TrainingDisplayMode",
			label          = "② ペット強化メニューの表示方式",
			shortDesc      = "2ペイン強化プランナーと標準訓練ガンプを即時切替",
			desc           = "【Artemis (推奨)】残り訓練ポイント・スロット変化・5属性抵抗合計(/365)と自キャラの Animal Taming / Animal Lore スキル充足度安全判定を1画面で確認できる強化プランナーを表示します（最終確定時は必ずサーバー純正Yes/No確認画面を通過）。\n【オリジナル】サーバー純正の訓練オプションガンプをそのまま表示します。",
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
				return (c == "standard") and "オリジナル" or "Artemis"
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
			shortDesc = "※非公式ファンサイト UO-CAH (uo-cah.com) 出典データに基づく\n2026年12月 (Publish 124) 時点のレア色・個体値強度を同時表示",
			desc      = "※非公式ファンサイト UO-CAH (uo-cah.com) の 2026年12月（Publish 124）時点取得データに基づくレア色・個体値強度を同時表示します。\nON（推奨）にすると、ロア画面に模様/体型解説・カラー通称・出現レア度・野生スポーン最小〜最大バー・CAH Intensity(%)を出典バッジ [参照: UO-CAH 2026-12時点] 付きで同時表示します（外部通信は一切行わず、クライアント内静的辞書から O(1) で高速参照）。",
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
		if (cat.id == "OverheadFxView" or cat.id == "ViewEffects") and activeSub == "overhead" then
			return tostring(cat.id) .. ":" .. tostring(activeSub) .. ":" .. tostring(SM.OverheadTargetGroup or "self")
		end
		return tostring(cat.id) .. ":" .. tostring(activeSub)
	end
	return tostring(cat.id)
end

local function CalcOptionCardHeight(opt)
	local isTwoRowChoices = (type(opt.choices) == "table" and #opt.choices > 0 and (tonumber(opt.choiceRows) or 1) >= 2)
	local descLines  = math.max(1, tonumber(opt.descLines) or 1)
	local extraDescH = (descLines > 1) and ((descLines - 1) * 26) or 0
	return isTwoRowChoices and (104 + extraDescH) or (48 + extraDescH)
end

function SM.BuildOptionPages(options, startY, maxBottomY)
	local pages = {}
	local curPageList = {}
	local curPageStartIdx = 1
	local curY = startY
	local rowGap = 6
	local list = options or {}
	local total = #list

	for idx = 1, total do
		local opt     = list[idx]
		local cardH   = CalcOptionCardHeight(opt)
		local neededH = cardH

		-- BUG-614: Keep contiguous items with the same keepTogetherGroup on the same page
		local grp = opt and opt.keepTogetherGroup
		if grp and grp ~= "" then
			local prevOpt = (idx > 1) and list[idx - 1] or nil
			if not (prevOpt and prevOpt.keepTogetherGroup == grp) then
				local grpH = cardH
				local j = idx + 1
				while j <= total and list[j] and list[j].keepTogetherGroup == grp do
					grpH = grpH + rowGap + CalcOptionCardHeight(list[j])
					j = j + 1
				end
				neededH = grpH
			end
		end

		if #curPageList > 0 and (curY + neededH > maxBottomY) then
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
			endIdx   = (#curPageList > 0) and total or 0,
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

function SM.GetCategoriesForRail(railId)
	local targetRail = tostring(railId or SM.ActiveRailId or "ui")
	local out = {}
	for _, cat in ipairs(SM.Categories) do
		if not cat.isAddon then
			local cRail = cat.rail or (cat.group == "uo" and "uo" or (cat.group == "skills" and "skills" or "ui"))
			if cRail == targetRail then
				table.insert(out, cat)
			end
		end
	end
	if targetRail == "skills" and #out > 1 then
		table.sort(out, function(a, b)
			local oa = tonumber(a.order) or 100
			local ob = tonumber(b.order) or 100
			if oa ~= ob then return oa < ob end
			return (tonumber(a._regSeq) or 0) < (tonumber(b._regSeq) or 0)
		end)
	end
	return out
end

function SM.GetAddonCategories()
	local out = {}
	for _, cat in ipairs(SM.Categories) do
		if cat.isAddon == true then
			table.insert(out, cat)
		end
	end
	return out
end

function SM.ResolveCategoryAndSubTab(catId, subTabId)
	local cId = tostring(catId or "Appearance")
	local sId = subTabId and tostring(subTabId) or nil

	-- Legacy deep-link backward compatibility aliases (BUG-066 / BUG-071)
	if cId == "Theme" then
		return "Appearance", "theme"
	elseif cId == "Screen" then
		return "Appearance", sId or "lock"
	elseif cId == "BarMonitor" then
		if sId == "monitor" or sId == "console" then
			return "BarBagRestore", "restore"
		end
		return "BarBagRestore", "controlbar"
	elseif cId == "Paperdoll" then
		return "BarBagRestore", "paperdoll"
	elseif cId == "BarBagRestore" and sId == "container" then
		return "Container", nil
	elseif cId == "Container" or cId == "ContainerPD" or cId == "BagEquipHotbar" then
		if sId == "hotbar" or sId == "autotarget" then
			return "BarBagRestore", "restore"
		elseif sId == "paperdoll" then
			return "BarBagRestore", "paperdoll"
		end
		return "Container", nil
	elseif cId == "Status" or cId == "HpPartyPet" then
		if sId == "petlore" then
			return "Skill_AnimalLore", nil
		elseif sId == "arrow" or sId == "pt_sync" or sId == "dock" or sId == "sync" then
			return "Party", (sId == "arrow") and "arrow" or "pt_sync"
		end
		return "BarBagRestore", "restore"
	elseif cId == "PetLore" then
		return "Skill_AnimalLore", nil
	elseif cId == "PartySync" or cId == "PartyPet" or cId == "Party" then
		if sId == "petlore" then
			return "Skill_AnimalLore", nil
		end
		return "Party", (sId == "arrow") and "arrow" or "pt_sync"
	elseif cId == "ChatLog" then
		local legacyChatSub = sId or (SM.ActiveSubTabs and SM.ActiveSubTabs.ChatLog) or "self"
		if legacyChatSub == "handle" then
			return "OverheadFxView", "handle"
		end
		if legacyChatSub == "self" or legacyChatSub == "player" or legacyChatSub == "npc" or legacyChatSub == "common" then
			SM.OverheadTargetGroup = legacyChatSub
		end
		return "OverheadFxView", "overhead"
	elseif cId == "ViewEffects" then
		return "OverheadFxView", (sId == "overhead") and "overhead" or "camera"
	elseif cId == "Effects" then
		if sId == "skillfx" then
			return "Skill_DetectHidden", nil
		end
		return "OverheadFxView", "combatfx"
	elseif cId == "FieldEffects" then
		if sId == "skillfx" then
			return "Skill_DetectHidden", nil
		elseif sId == "combatfx" or sId == "aoeafk" then
			return "OverheadFxView", "combatfx"
		end
		return "OverheadFxView", "camera"
	elseif cId == "OverheadFxView" and sId == "skillfx" then
		return "Skill_DetectHidden", nil
	elseif cId == "SessionAgent" or cId == "ActionGate" or cId == "Entertainment" then
		return "UOGameOptions", nil
	elseif cId == "System" then
		local legacySysSub = sId or (SM.ActiveSubTabs and SM.ActiveSubTabs.System) or "lock"
		if legacySysSub == "controlbar" then
			return "BarBagRestore", "controlbar"
		elseif legacySysSub == "monitor" or legacySysSub == "console" then
			return "BarBagRestore", "restore"
		elseif legacySysSub == "session" then
			return "UOGameOptions", nil
		elseif legacySysSub == "templates" or legacySysSub == "viewport" then
			return "Appearance", legacySysSub
		else
			return "Appearance", "lock"
		end
	end

	return cId, sId
end

function SM.SelectRail(railId)
	SM.CancelSystemKeybindRecord(true)
	local targetRail = tostring(railId or "ui")
	if targetRail == "back_menu" then
		local win = SM.WindowName
		if DoesWindowNameExist(win) then
			if Artemis.UI and Artemis.UI.SaveWindowPos then
				Artemis.UI.SaveWindowPos(win)
			end
			WindowSetShowing(win, false)
		end
		if Artemis.MainMenu and Artemis.MainMenu.Toggle then
			if not DoesWindowNameExist("MainMenuWindow") or not WindowGetShowing("MainMenuWindow") then
				Artemis.MainMenu.Toggle()
			end
		end
		return
	end
	SM.ActiveRailId = targetRail
	local railCats = SM.GetCategoriesForRail(targetRail)
	local curBelongs = false
	for _, c in ipairs(railCats) do
		if c.id == SM.ActiveCategoryId then
			curBelongs = true
			break
		end
	end
	if not curBelongs and railCats[1] then
		SM.SelectCategory(railCats[1].id)
		return
	end
	if Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
	end
	SM.RefreshUI()
end

function SM.OpenCategory(catId, subTabId)
	SM.EnsureWindowBuilt()
	local win = SM.WindowName
	if DoesWindowNameExist(win) then
		WindowSetShowing(win, true)
	end
	SM.SelectCategory(catId, subTabId)
end

function SM.SelectCategory(catId, subTabId)
	SM.CancelSystemKeybindRecord(true)
	local resolvedCatId, resolvedSubId = SM.ResolveCategoryAndSubTab(catId, subTabId)
	if resolvedCatId == "ToolsBackMain" then
		local win = SM.WindowName
		if DoesWindowNameExist(win) then
			if Artemis.UI and Artemis.UI.SaveWindowPos then
				Artemis.UI.SaveWindowPos(win)
			end
			WindowSetShowing(win, false)
		end
		if Artemis.MainMenu and Artemis.MainMenu.Toggle then
			if not DoesWindowNameExist("MainMenuWindow") or not WindowGetShowing("MainMenuWindow") then
				Artemis.MainMenu.Toggle()
			end
		end
		return
	end
	for _, c in ipairs(SM.Categories) do
		if c.id == resolvedCatId then
			if not c.isImplemented then
				return
			end
			SM.ActiveRailId = c.rail or SM.ActiveRailId or "ui"
			SM.ActiveSubTabs = SM.ActiveSubTabs or {}
			if resolvedSubId then
				SM.ActiveSubTabs[resolvedCatId] = resolvedSubId
			elseif type(c.subTabs) == "table" and #c.subTabs > 0 and not SM.ActiveSubTabs[resolvedCatId] then
				SM.ActiveSubTabs[resolvedCatId] = c.subTabs[1].id
			end
			SM.ActiveCategoryId = resolvedCatId
			SM.ActivePages = SM.ActivePages or {}
			SM.ActivePages[SM.GetPageKey(c)] = 1
			-- BUG-071: Auto-jump middle sidebar page if category is on page 2+
			local rCats = SM.GetCategoriesForRail(SM.ActiveRailId)
			local perP = SM.SIDE_CATS_PER_PAGE or 12
			for idx, rc in ipairs(rCats) do
				if rc.id == resolvedCatId then
					SM.RailSidePages = SM.RailSidePages or {}
					SM.RailSidePages[SM.ActiveRailId] = math.floor((idx - 1) / perP) + 1
					break
				end
			end
			break
		end
	end
	SM.ActiveCategory = SM.ActiveCategoryId
	if Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
	end
	SM.RefreshUI()
end

function SM.SetRowLabelWidth(rowPrefix, pixelWidth, descPixelHeight, wrapDesc)
	local titleName = rowPrefix .. "Title"
	local descName  = rowPrefix .. "Desc"
	local safeW     = math.max(120, math.floor(tonumber(pixelWidth) or 456))
	local uiLabels  = Artemis and Artemis.UI and Artemis.UI.Labels
	if DoesWindowNameExist(titleName) then
		local tMeta = uiLabels and uiLabels[titleName]
		local effectiveW = safeW
		if tMeta then
			tMeta.width = safeW
			if tMeta._autoLeadSym ~= nil then
				effectiveW = math.max(16, safeW - (tMeta._autoLeadShiftX or 15))
			end
		end
		local tSc = (tMeta and tonumber(tMeta.fontScale)) or 0.78
		WindowSetDimensions(titleName, math.floor(effectiveW / tSc + 0.5), math.floor(20 / tSc + 0.5))
		if LabelSetWordWrap then LabelSetWordWrap(titleName, false) end
	end
	if DoesWindowNameExist(descName) then
		local dH = tonumber(descPixelHeight) or 18
		local dMeta = uiLabels and uiLabels[descName]
		local dEffW = safeW
		if dMeta then
			dMeta.width  = safeW
			dMeta.height = dH
			if dMeta._autoLeadSym ~= nil then
				dEffW = math.max(16, safeW - (dMeta._autoLeadShiftX or 15))
			end
		end
		local dSc = (dMeta and tonumber(dMeta.fontScale)) or 0.72
		WindowSetDimensions(descName, math.floor(dEffW / dSc + 0.5), math.floor(dH / dSc + 0.5))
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
				and "Switch UO Client & Artemis UI to Japanese (auto ReloadUI)"
				or "UO本体＋Artemis UI の言語を英語 (EN) へ一括切替（自動リロード実行）"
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

	-- 1A. Update Left Fixed Icon Rail
	local activeRailObj = SM.Rails[1]
	for _, r in ipairs(SM.Rails) do
		local isCurRail = (r.id == SM.ActiveRailId)
		if isCurRail then activeRailObj = r end
		local rBtn = win .. "RailBtn_" .. r.id
		if DoesWindowNameExist(rBtn) then
			UI.SetButtonStyle(rBtn, isCurRail and "primary" or "default", "")
			if UI.Buttons and UI.Buttons[rBtn] then
				UI.Buttons[rBtn].tooltip = isEn and (r.enTip or r.tooltip) or r.tooltip
			end
		end
		local rLbl = win .. "RailLbl_" .. r.id
		if DoesWindowNameExist(rLbl) then
			UI.SetText(rLbl, isEn and (r.enLabel or r.label) or r.label, isCurRail and r.accent or theme.TextSecondary)
		end
	end

	-- 1B. Update Middle Category List (Dynamic per active Rail)
	if DoesWindowNameExist(win .. "RailHeaderLbl") and activeRailObj then
		UI.SetText(win .. "RailHeaderLbl", isEn and (activeRailObj.enTitle or activeRailObj.title) or activeRailObj.title, activeRailObj.accent or theme.TextAccent)
	end
	if DoesWindowNameExist(win .. "RailBadgeLbl") and activeRailObj then
		local badgeTxt, badgeCol
		if activeRailObj.id == "ui" then
			badgeTxt, badgeCol = "UI", { r = 96, g = 188, b = 250 }
		elseif activeRailObj.id == "skills" then
			badgeTxt, badgeCol = (isEn and "Skills" or "スキル"), { r = 52, g = 211, b = 153 }
		elseif activeRailObj.id == "uo" then
			badgeTxt, badgeCol = "UO", theme.TextSecondary or { r = 148, g = 163, b = 184 }
		else
			badgeTxt, badgeCol = isEn and "Direct" or "直結", { r = 45, g = 212, b = 191 }
		end
		UI.SetText(win .. "RailBadgeLbl", badgeTxt, badgeCol)
	end

	local railCats  = SM.GetCategoriesForRail(SM.ActiveRailId)
	local addonCats = (SM.ActiveRailId == "ui") and SM.GetAddonCategories() or {}
	local hasAddons = (#addonCats > 0)
	if DoesWindowNameExist(win .. "SidebarFooterLbl") and activeRailObj then
		local footerTxt
		if activeRailObj.id == "skills" then
			footerTxt = isEn and string.format("Skills (%d)", #railCats) or string.format("スキル別 (%d件)", #railCats)
		else
			footerTxt = isEn and (activeRailObj.enFooter or activeRailObj.footer) or activeRailObj.footer
		end
		UI.SetText(win .. "SidebarFooterLbl", footerTxt, theme.TextSecondary)
		local footerY = hasAddons and (78 + #railCats * 30 + 10) or 526
		UI.Anchor(win .. "SidebarFooterLbl", "topleft", win, "topleft", 84, footerY)
	end

	-- BUG-071: Middle sidebar automatic pagination (12 per page)
	local perSidePage    = SM.SIDE_CATS_PER_PAGE or 12
	local totalSidePages = math.max(1, math.ceil(#railCats / perSidePage))
	SM.RailSidePages     = SM.RailSidePages or {}
	local curSidePage    = math.max(1, math.min(totalSidePages, tonumber(SM.RailSidePages[SM.ActiveRailId]) or 1))
	SM.RailSidePages[SM.ActiveRailId] = curSidePage
	local sideOffset     = (curSidePage - 1) * perSidePage

	local activeCat = railCats[1] or SM.Categories[1]
	for _, rc in ipairs(railCats) do
		if rc.id == SM.ActiveCategoryId then
			activeCat = rc
			break
		end
	end
	if hasAddons then
		for _, ac in ipairs(addonCats) do
			if ac.id == SM.ActiveCategoryId then
				activeCat = ac
				break
			end
		end
	end
	for i = 1, SM.MAX_SIDE_CATS do
		local btnName = win .. "SideCat" .. i
		local cat = (i <= perSidePage) and railCats[sideOffset + i] or nil
		if DoesWindowNameExist(btnName) then
			if cat then
				local catIdCopy = cat.id
				local dispCatTitle = isEn and (cat.enTitle or cat.title) or cat.title
				dispCatTitle = string.gsub(tostring(dispCatTitle or ""), "^%s+", "")
				if UI.Buttons and UI.Buttons[btnName] then
					UI.Buttons[btnName].tooltip = isEn
						and (cat.enTooltip or cat.enHeaderTitle or cat.tooltip or cat.headerTitle or dispCatTitle)
						or  (cat.tooltip or cat.headerTitle or cat.title)
					UI.Buttons[btnName].onClick = function()
						SM.SelectCategory(catIdCopy)
					end
				end
				WindowSetShowing(btnName, true)
				UI.SetButtonStrikethrough(btnName, not cat.isImplemented)
				if cat.id == SM.ActiveCategoryId then
					UI.SetButtonStyle(btnName, "primary", dispCatTitle)
				else
					UI.SetButtonStyle(btnName, "default", dispCatTitle)
				end
			else
				WindowSetShowing(btnName, false)
			end
		end
	end

	-- Optional Labs Addon Section (rendered below "UI設定 (6カテゴリ)" only when addons are installed)
	local addonBaseY = 78 + #railCats * 30 + 34
	if DoesWindowNameExist(win .. "SidebarAddonDiv") then
		WindowSetShowing(win .. "SidebarAddonDiv", hasAddons)
		if hasAddons then
			UI.Anchor(win .. "SidebarAddonDiv", "topleft", win, "topleft", 84, addonBaseY)
		end
	end
	if DoesWindowNameExist(win .. "SidebarAddonHeaderLbl") then
		WindowSetShowing(win .. "SidebarAddonHeaderLbl", hasAddons)
		if hasAddons then
			local hdrTxt = isEn and string.format("Labs (%d)", #addonCats) or string.format("ラボ (%d)", #addonCats)
			UI.SetText(win .. "SidebarAddonHeaderLbl", hdrTxt, theme.TextAccent or { r = 56, g = 189, b = 248 })
			UI.Anchor(win .. "SidebarAddonHeaderLbl", "topleft", win, "topleft", 84, addonBaseY + 8)
		end
	end
	for j = 1, (SM.MAX_ADDON_CATS or 4) do
		local aBtn = win .. "SideAddonCat" .. j
		local aCat = hasAddons and addonCats[j] or nil
		if DoesWindowNameExist(aBtn) then
			if aCat then
				local aIdCopy = aCat.id
				local dispTitle = isEn and (aCat.enTitle or aCat.title) or aCat.title
				dispTitle = string.gsub(tostring(dispTitle or ""), "^%s+", "")
				if UI.Buttons and UI.Buttons[aBtn] then
					UI.Buttons[aBtn].tooltip = isEn
						and (aCat.enTooltip or aCat.enHeaderTitle or aCat.tooltip or aCat.headerTitle or dispTitle)
						or  (aCat.tooltip or aCat.headerTitle or aCat.title)
					UI.Buttons[aBtn].onClick = function()
						SM.SelectCategory(aIdCopy)
					end
				end
				UI.Anchor(aBtn, "topleft", win, "topleft", 80, addonBaseY + 30 + (j - 1) * 30)
				WindowSetShowing(aBtn, true)
				UI.SetButtonStrikethrough(aBtn, not aCat.isImplemented)
				if aCat.id == SM.ActiveCategoryId then
					UI.SetButtonStyle(aBtn, "primary", dispTitle)
				else
					UI.SetButtonStyle(aBtn, "default", dispTitle)
				end
			else
				WindowSetShowing(aBtn, false)
			end
		end
	end

	local showSidePager = (totalSidePages > 1)
	if DoesWindowNameExist(win .. "SidePagePrev") then
		WindowSetShowing(win .. "SidePagePrev", showSidePager)
		if showSidePager then
			UI.SetButtonStyle(win .. "SidePagePrev", (curSidePage > 1) and "default" or "default", "◀")
		end
	end
	if DoesWindowNameExist(win .. "SidePageLbl") then
		WindowSetShowing(win .. "SidePageLbl", showSidePager)
		if showSidePager then
			UI.SetText(win .. "SidePageLbl", string.format("%d / %d", curSidePage, totalSidePages), theme.TextSecondary)
		end
	end
	if DoesWindowNameExist(win .. "SidePageNext") then
		WindowSetShowing(win .. "SidePageNext", showSidePager)
		if showSidePager then
			UI.SetButtonStyle(win .. "SidePageNext", (curSidePage < totalSidePages) and "default" or "default", "▶")
		end
	end

	-- 2. Update Right Pane Header & Optional Sub-Tab Bar (Width 638px, +36px wider!)
	SM.ActiveCategory = activeCat and activeCat.id or SM.ActiveCategoryId
	local rawHeader = (activeCat and (isEn and (activeCat.enHeaderTitle or activeCat.headerTitle) or activeCat.headerTitle)) or "設定項目"
	if isEn and Artemis.Locale and Artemis.Locale.Translate then
		rawHeader = Artemis.Locale.Translate(rawHeader)
	end
	if UI.FitTextToWidth then
		rawHeader = UI.FitTextToWidth(rawHeader, "UO_DefaultText", 0.84, 624, "..")
	end
	UI.SetText(win .. "PaneHeader", rawHeader, (activeRailObj and activeRailObj.accent) or theme.TextAccent)

	local startRowY = 80
	local subTabs = activeCat and activeCat.subTabs
	if type(subTabs) == "table" and #subTabs > 0 then
		local numSub    = math.min(SM.MAX_SUBTABS, #subTabs)
		local subGap    = 6
		local subBtnW   = math.floor((638 - (numSub - 1) * subGap) / numSub)
		local subBtnH   = 28
		local subScale  = (numSub >= 4) and 0.80 or 0.84
		local activeSub = (SM.ActiveSubTabs and SM.ActiveSubTabs[activeCat.id]) or subTabs[1].id

		for sIdx = 1, SM.MAX_SUBTABS do
			local sBtn = win .. "SubTab" .. sIdx
			if DoesWindowNameExist(sBtn) then
				if sIdx <= numSub then
					local stDef  = subTabs[sIdx]
					local isSel  = (stDef.id == activeSub)
					local subX   = 264 + (sIdx - 1) * (subBtnW + subGap)

					if UI.Buttons[sBtn] then
						local catIdCopy = activeCat.id
						local subIdCopy = stDef.id
						UI.Buttons[sBtn].width     = subBtnW
						UI.Buttons[sBtn].height    = subBtnH
						UI.Buttons[sBtn].fontScale = subScale
						UI.Buttons[sBtn].tooltip   = stDef.tooltip or stDef.title
						UI.Buttons[sBtn].onClick   = function()
							SM.CancelSystemKeybindRecord(true)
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
	local allOptions = SM.GetOptionsForCategory(SM.ActiveCategory)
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

			WindowSetDimensions(rowPrefix .. "Card", 638, cardH)
			UI.Anchor(rowPrefix .. "Card", "topleft", win, "topleft", 264, rowY)
			UI.Anchor(rowPrefix .. "Title", "topleft", win, "topleft", 274, rowY + 6)
			UI.Anchor(rowPrefix .. "Desc", "topleft", win, "topleft", 274, rowY + (isTwoRowChoices and 25 or 26))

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

			local rowLabelW = 492

			if opt.type == "boolean" then
				local hasExtraAction = (type(opt.onAction) == "function" and opt.actionText and opt.actionText ~= "")
				local curVal = (opt.getValue and opt.getValue() == true) or false
				if hasExtraAction then
					-- Boolean + Action button combo (fixes MonsterNameReplacer "辞書管理を開く"!)
					local actW  = tonumber(opt.actionBtnWidth) or 116
					local togW  = 98
					local actX  = 894 - actW
					local togX  = actX - 6 - togW
					local tBtnH = 28
					local tBtnY = rowY + math.floor((cardH - tBtnH) * 0.5)
					rowLabelW = math.max(180, togX - 282)
					SM.SetRowLabelWidth(rowPrefix, rowLabelW, descPixelH, wrapDesc)

					local btnAction = rowPrefix .. "ToggleBtn"
					if UI.Buttons[btnAction] then
						UI.Buttons[btnAction].width     = actW
						UI.Buttons[btnAction].height    = tBtnH
						UI.Buttons[btnAction].fontScale = tonumber(opt.actionFontScale) or 0.80
						UI.Buttons[btnAction].tooltip   = fullTooltip
						UI.Buttons[btnAction].onClick   = function()
							opt.onAction()
							SM.RefreshUI()
						end
					end
					WindowSetDimensions(btnAction, actW, tBtnH)
					UI.Anchor(btnAction, "topleft", win, "topleft", actX, tBtnY)
					WindowSetShowing(btnAction, true)
					UI.SetButtonStyle(btnAction, opt.actionStyle or "primary", opt.actionText)
					UI.SetButtonStrikethrough(btnAction, isRowStrike)

					local cBtn = rowPrefix .. "Choice1"
					if UI.Buttons[cBtn] then
						UI.Buttons[cBtn].width     = togW
						UI.Buttons[cBtn].height    = tBtnH
						UI.Buttons[cBtn].fontScale = 0.80
						UI.Buttons[cBtn].tooltip   = fullTooltip
						UI.Buttons[cBtn].onClick   = function()
							if opt.setValue then opt.setValue(not curVal) end
							SM.RefreshUI()
						end
					end
					WindowSetDimensions(cBtn, togW, tBtnH)
					UI.Anchor(cBtn, "topleft", win, "topleft", togX, tBtnY)
					WindowSetShowing(cBtn, true)
					UI.SetButtonStyle(cBtn, curVal and "success" or "default", curVal and "ON (有効)" or "OFF (無効)")
					UI.SetButtonStrikethrough(cBtn, isRowStrike)
					for cIdx = 2, SM.MAX_CHOICES do
						WindowSetShowing(rowPrefix .. "Choice" .. cIdx, false)
					end
				else
					rowLabelW = 492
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
					UI.Anchor(btnToggle, "topleft", win, "topleft", 776, rowY + math.floor((cardH - tBtnH) * 0.5))
					WindowSetShowing(btnToggle, true)
					if opt.readOnly then
						if curVal then
							UI.SetButtonStyle(btnToggle, "success", "ON (有効)")
						else
							UI.SetButtonStyle(btnToggle, "default", "未導入")
						end
					elseif opt.locked then
						UI.SetButtonStyle(btnToggle, "default", opt.lockedText or "無効 (連動)")
					elseif curVal then
						UI.SetButtonStyle(btnToggle, "success", "ON (有効)")
					else
						UI.SetButtonStyle(btnToggle, "default", "OFF (無効)")
					end
					UI.SetButtonStrikethrough(btnToggle, isRowStrike or (opt.locked == true))
					if UI.Buttons[btnToggle] then
						UI.Buttons[btnToggle].tooltip = fullTooltip
						UI.Buttons[btnToggle].onClick = function()
							if opt.readOnly or opt.locked then
								return
							end
							if opt.setValue then
								opt.setValue(not curVal)
							end
							SM.RefreshUI()
						end
					end
				end
			elseif opt.type == "action" then
				local btnToggle = rowPrefix .. "ToggleBtn"
				local actW      = tonumber(opt.actionBtnWidth) or tonumber(opt.actionWidth) or 118
				local actX      = 894 - actW
				local tBtnH     = 28
				rowLabelW       = math.max(200, actX - 284)
				SM.SetRowLabelWidth(rowPrefix, rowLabelW, descPixelH, wrapDesc)
				for cIdx = 1, SM.MAX_CHOICES do
					WindowSetShowing(rowPrefix .. "Choice" .. cIdx, false)
				end
				if UI.Buttons[btnToggle] then
					UI.Buttons[btnToggle].width     = actW
					UI.Buttons[btnToggle].height    = tBtnH
					UI.Buttons[btnToggle].fontScale = tonumber(opt.actionFontScale) or (UI.DEFAULT_BUTTON_SCALE or 0.85)
				end
				WindowSetDimensions(btnToggle, actW, tBtnH)
				UI.Anchor(btnToggle, "topleft", win, "topleft", actX, rowY + math.floor((cardH - tBtnH) * 0.5))
				WindowSetShowing(btnToggle, true)
				UI.SetButtonStyle(btnToggle, opt.actionStyle or "primary", opt.actionText or "開く")
				UI.SetButtonStrikethrough(btnToggle, isRowStrike)
				if UI.Buttons[btnToggle] then
					UI.Buttons[btnToggle].tooltip = opt.actionTooltip or fullTooltip
					UI.Buttons[btnToggle].onClick = function()
						if opt.onAction then
							opt.onAction()
						end
						SM.RefreshUI()
					end
				end
			elseif opt.type == "choice_action" then
				local btnToggle = rowPrefix .. "ToggleBtn"
				local actW      = tonumber(opt.actionBtnWidth) or tonumber(opt.actionWidth) or 118
				local actH      = 28
				local actX      = 894 - actW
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
					UI.Buttons[btnToggle].tooltip = opt.actionTooltip or fullTooltip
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
				rowLabelW = math.max(150, startX - 280)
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
					local btnW   = tonumber(opt.choiceBtnWidth) or 146
					local btnH   = 24
					local gapX   = tonumber(opt.choiceBtnGap) or 8
					local gapY   = 4
					local startX = 277
					rowLabelW = 616
					SM.SetRowLabelWidth(rowPrefix, rowLabelW, descPixelH, wrapDesc)

					for cIdx = 1, SM.MAX_CHOICES do
						local cBtn = rowPrefix .. "Choice" .. cIdx
						if cIdx <= numC then
							local choiceVal = opt.choices[cIdx]
							local isSelected = false
							if opt.isChoiceSelected then
								isSelected = (opt.isChoiceSelected(choiceVal) == true)
							elseif type(choiceVal) == "number" and type(curVal) == "number" then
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
							local cStyle = (opt.getChoiceStyle and opt.getChoiceStyle(choiceVal, isSelected)) or (isSelected and "primary" or "default")
							UI.SetButtonStyle(cBtn, cStyle, cText)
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
					local startX = 894 - totalW
					rowLabelW = math.max(150, startX - 282)
					SM.SetRowLabelWidth(rowPrefix, rowLabelW, descPixelH, wrapDesc)

					for cIdx = 1, SM.MAX_CHOICES do
						local cBtn = rowPrefix .. "Choice" .. cIdx
						if cIdx <= numC then
							local choiceVal = opt.choices[cIdx]
							local isSelected = false
							if opt.isChoiceSelected then
								isSelected = (opt.isChoiceSelected(choiceVal) == true)
							elseif type(choiceVal) == "number" and type(curVal) == "number" then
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
							local cStyle = (opt.getChoiceStyle and opt.getChoiceStyle(choiceVal, isSelected)) or (isSelected and "primary" or "default")
							UI.SetButtonStyle(cBtn, cStyle, cText)
							UI.SetButtonStrikethrough(cBtn, isRowStrike)
						else
							WindowSetShowing(cBtn, false)
						end
					end
				end
			elseif opt.type == "slider" then
				rowLabelW = 286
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

				UI.Anchor(lblVal,     "topleft", win, "topleft", 568, rowY + 14)
				UI.Anchor(sliderName, "topleft", win, "topleft", 676, rowY + 9)
				UI.Anchor(lblMin,     "topleft", win, "topleft", 676, rowY + 28)
				UI.Anchor(lblMax,     "topleft", win, "topleft", 764, rowY + 28)
				UI.Anchor(btnReset,   "topleft", win, "topleft", 838, rowY + 11)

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

			-- Apply label texts AFTER SM.SetRowLabelWidth and auto-number sequentially (BUG-066)
			local dispTitle = tostring(opt.label or "")
			local dispDesc  = tostring(opt.shortDesc or opt.desc or "")
			if isEn and Artemis.Locale and Artemis.Locale.Translate then
				dispTitle = Artemis.Locale.Translate(dispTitle)
				dispDesc  = Artemis.Locale.Translate(dispDesc)
			end
			if not opt.noAutoNum then
				local skipLead = (string.find(dispTitle, "^★") ~= nil)
					or (string.find(dispTitle, "^◆") ~= nil)
					or (string.find(dispTitle, "^%[PRO") ~= nil)
					or (string.find(dispTitle, "^%[PREMIER") ~= nil)
				if not skipLead then
					local autoBadges = {
						"①", "②", "③", "④", "⑤", "⑥", "⑦", "⑧", "⑨", "⑩",
						"⑪", "⑫", "⑬", "⑭", "⑮", "⑯", "⑰", "⑱", "⑲", "⑳",
					}
					-- Strip any hardcoded leading circled number or "N. " / "N-b. " prefix (BUG-101)
					for _, bdg in ipairs(autoBadges) do
						if string.sub(dispTitle, 1, #bdg) == bdg then
							dispTitle = string.gsub(string.sub(dispTitle, #bdg + 1), "^%s+", "")
							dispTitle = string.gsub(dispTitle, "^[-–—][a-zA-Z0-9]+%.?%s*", "")
							break
						end
					end
					dispTitle = string.gsub(dispTitle, "^%d+%-[a-zA-Z0-9]+%.?%s*", "")
					dispTitle = string.gsub(dispTitle, "^%d+%.%s*", "")
					local seqIdx = (tonumber(pageData.startIdx) or 1) + i - 1
					-- Adjust if the first item on page 1 is a non-numbered selector header
					if allOptions[1] and allOptions[1].noAutoNum then
						seqIdx = math.max(1, seqIdx - 1)
					end
					if isEn then
						dispTitle = tostring(seqIdx) .. ". " .. dispTitle
					else
						dispTitle = (autoBadges[seqIdx] or (tostring(seqIdx) .. ".")) .. " " .. dispTitle
					end
				end
			end
			if UI.FitTextToWidth then
				dispTitle = UI.FitTextToWidth(dispTitle, "UO_DefaultText", 0.78, rowLabelW - 6, "..")
				if not wrapDesc then
					dispDesc = UI.FitTextToWidth(dispDesc, "UO_DefaultText", 0.72, rowLabelW - 6, "..")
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
	local nextX    = 898 - navBtnW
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
		local infoW = math.max(180, prevX - 274)
		WindowSetDimensions(infoLbl, math.floor(infoW / 0.74 + 0.5), math.floor(20 / 0.74 + 0.5))
		if UI.FitTextToWidth then
			infoText = UI.FitTextToWidth(infoText, "UO_DefaultText", 0.74, infoW - 4, "..")
		end
		UI.SetText(infoLbl, infoText, (totalPages > 1) and (theme.TextAccent or { r = 56, g = 189, b = 248 }) or theme.TextSecondary)
		WindowSetShowing(infoLbl, true)
	end
end
SM.RefreshCurrentCategory = SM.RefreshUI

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
		SM.CancelSystemKeybindRecord(true)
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
		onHidden     = function()
			SM.CancelSystemKeybindRecord(true)
		end,
		onCtrlWheel  = function(_, _, _, delta)
			local nextScale = UI.StepChoiceValue(SM.GetMenuScale(), SM.SCALE_CHOICES, delta)
			if nextScale then
				SM.SetMenuScale(nextScale)
			end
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
			SM.CancelSystemKeybindRecord(true)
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
		x         = 526,
		y         = 11,
		width     = 50,
		height    = 20,
		fontScale = 0.73,
		align     = "right",
		wordWrap  = false,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})

	local curMenuScale = SM.GetMenuScale()
	local scaleBtnX = 580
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
				"【設定画面サイズ: %d%% (%d×%d px)】\nユーザー設定画面全体を縮小表示します。ウィンドウ画面やフィールドが狭い環境でも周囲を確認しながら設定できます。（ウィンドウ上で Ctrl+ホイール でも倍率変更可）",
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
		x         = 801,
		y         = 7,
		width     = 79,
		height    = 22,
		fontScale = 0.80,
		style     = isEn and "warning" or "success",
		tooltip   = isEn
			and "Switch UO Client & Artemis UI to Japanese (auto ReloadUI)"
			or "UO本体＋Artemis UI の言語を英語 (EN) へ一括切替（自動リロード実行）",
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
			SM.CancelSystemKeybindRecord(true)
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

	-- Pane 1: Left Fixed Icon Rail (56px wide, 5 buttons: UI / UO | Pro / PRM | Tools)
	UI.CreateCard(win, win .. "RailCard", {
		x      = 12,
		y      = 42,
		width  = 56,
		height = winH - 54,
	})

	local railY = 50
	for rIdx, r in ipairs(SM.Rails) do
		local rId = r.id
		local btnY = railY
		if r.bottom then
			UI.CreateDivider(win, win .. "RailDivBot", {
				x      = 20,
				y      = winH - 76,
				width  = 40,
				height = 1,
			})
			btnY = winH - 68
		end

		local rBtn = win .. "RailBtn_" .. rId
		UI.CreateButton(win, rBtn, {
			text     = "",
			x        = 16,
			y        = btnY,
			width    = 48,
			height   = 52,
			noStripe = true,
			style    = (rId == SM.ActiveRailId) and "primary" or "default",
			tooltip  = isEn and (r.enTip or r.tooltip) or r.tooltip,
			onClick  = function()
				SM.SelectRail(rId)
			end,
		})

		-- BUG-068: 24x24 3D Icon (64x64 DDS single-image fit via TextureDimensions + Scale 1.0)
		local icoName = win .. "RailIco_" .. rId
		if not DoesWindowNameExist(icoName) then
			CreateWindowFromTemplate(icoName, "ArtemisSmoothSpriteTemplate", win)
		end
		if DoesWindowNameExist(icoName) then
			WindowSetHandleInput(icoName, false)
			WindowSetDimensions(icoName, 24, 24)
			DynamicImageSetTextureDimensions(icoName, 64, 64)
			DynamicImageSetTextureScale(icoName, 1.0)
			DynamicImageSetTexture(icoName, r.icon, 0, 0)
			UI.Anchor(icoName, "topleft", win, "topleft", 28, btnY + 5)
		end

		UI.CreateLabel(win, win .. "RailLbl_" .. rId, {
			text      = isEn and (r.enLabel or r.label) or r.label,
			x         = 17,
			y         = btnY + 31,
			width     = 46,
			height    = 18,
			fontScale = 0.68,
			align     = "center",
			wordWrap  = false,
			color     = (rId == SM.ActiveRailId) and r.accent or theme.TextSecondary,
		})

		if not r.bottom then
			railY = btnY + 58
		end
	end

	-- Pane 2: Middle Category List (174px wide, dynamic per rail)
	UI.CreateCard(win, win .. "SidebarCard", {
		x      = 74,
		y      = 42,
		width  = 174,
		height = winH - 54,
	})

	UI.CreateLabel(win, win .. "RailHeaderLbl", {
		text      = "Artemis UI",
		x         = 84,
		y         = 50,
		width     = 112,
		height    = 20,
		fontScale = 0.78,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	UI.CreateLabel(win, win .. "RailBadgeLbl", {
		text      = "UI",
		x         = 192,
		y         = 51,
		width     = 48,
		height    = 18,
		fontScale = 0.70,
		align     = "right",
		wordWrap  = false,
		color     = { r = 96, g = 188, b = 250 },
	})

	UI.CreateDivider(win, win .. "SidebarHeaderDiv", {
		x      = 84,
		y      = 72,
		width  = 154,
		height = 1,
	})

	for i = 1, SM.MAX_SIDE_CATS do
		UI.CreateButton(win, win .. "SideCat" .. i, {
			text      = "",
			x         = 80,
			y         = 78 + (i - 1) * 30,
			width     = 162,
			height    = 28,
			fontScale = 0.78,
			align     = "left",
			labelX    = 10,
			labelY    = 4,
			flatNav   = true,
			style     = "default",
		})
		WindowSetShowing(win .. "SideCat" .. i, false)
	end

	-- BUG-071: Middle sidebar automatic pager (visible only when rail has > 12 items)
	UI.CreateButton(win, win .. "SidePagePrev", {
		text      = "◀",
		x         = 82,
		y         = 496,
		width     = 36,
		height    = 22,
		fontScale = 0.74,
		noStripe  = true,
		style     = "default",
		tooltip   = "前のスキル一覧ページを表示します",
		onClick   = function()
			SM.RailSidePages = SM.RailSidePages or {}
			local p = tonumber(SM.RailSidePages[SM.ActiveRailId]) or 1
			if p > 1 then
				SM.RailSidePages[SM.ActiveRailId] = p - 1
				SM.RefreshUI()
			end
		end,
	})
	WindowSetShowing(win .. "SidePagePrev", false)

	UI.CreateLabel(win, win .. "SidePageLbl", {
		text      = "1 / 1",
		x         = 120,
		y         = 499,
		width     = 82,
		height    = 18,
		fontScale = 0.72,
		align     = "center",
		wordWrap  = false,
		color     = theme.TextSecondary,
	})
	WindowSetShowing(win .. "SidePageLbl", false)

	UI.CreateButton(win, win .. "SidePageNext", {
		text      = "▶",
		x         = 204,
		y         = 496,
		width     = 36,
		height    = 22,
		fontScale = 0.74,
		noStripe  = true,
		style     = "default",
		tooltip   = "次のスキル一覧ページを表示します",
		onClick   = function()
			local rCats = SM.GetCategoriesForRail(SM.ActiveRailId)
			local maxP = math.max(1, math.ceil(#rCats / (SM.SIDE_CATS_PER_PAGE or 12)))
			SM.RailSidePages = SM.RailSidePages or {}
			local p = tonumber(SM.RailSidePages[SM.ActiveRailId]) or 1
			if p < maxP then
				SM.RailSidePages[SM.ActiveRailId] = p + 1
				SM.RefreshUI()
			end
		end,
	})
	WindowSetShowing(win .. "SidePageNext", false)

	UI.CreateLabel(win, win .. "SidebarFooterLbl", {
		text      = "UI設定 (6カテゴリ)",
		x         = 84,
		y         = 526,
		width     = 154,
		height    = 18,
		fontScale = 0.68,
		wordWrap  = false,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})

	-- Optional Labs Addon Section (hidden unless addons are dynamically registered)
	UI.CreateDivider(win, win .. "SidebarAddonDiv", {
		x      = 84,
		y      = 292,
		width  = 154,
		height = 1,
	})
	WindowSetShowing(win .. "SidebarAddonDiv", false)

	UI.CreateLabel(win, win .. "SidebarAddonHeaderLbl", {
		text      = "ラボ",
		x         = 84,
		y         = 300,
		width     = 154,
		height    = 18,
		fontScale = 0.72,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})
	WindowSetShowing(win .. "SidebarAddonHeaderLbl", false)

	for j = 1, (SM.MAX_ADDON_CATS or 4) do
		UI.CreateButton(win, win .. "SideAddonCat" .. j, {
			text      = "",
			x         = 80,
			y         = 322 + (j - 1) * 30,
			width     = 162,
			height    = 28,
			fontScale = 0.78,
			align     = "left",
			labelX    = 10,
			labelY    = 4,
			flatNav   = true,
			style     = "default",
		})
		WindowSetShowing(win .. "SideAddonCat" .. j, false)
	end

	-- Pane 3: Right Main Settings Pane (658px wide, +36px wider!)
	UI.CreateCard(win, win .. "MainPaneCard", {
		x      = 254,
		y      = 42,
		width  = 658,
		height = winH - 54,
	})

	UI.CreateLabel(win, win .. "PaneHeader", {
		text      = "",
		x         = 268,
		y         = 50,
		width     = 628,
		height    = 22,
		fontScale = 0.84,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	UI.CreateDivider(win, win .. "PaneHeaderDiv", {
		x      = 266,
		y      = 74,
		width  = 634,
		height = 1,
	})

	-- Pre-create Reusable Sub-Tab Buttons for Multi-Target Categories
	for sIdx = 1, SM.MAX_SUBTABS do
		local sBtn = win .. "SubTab" .. sIdx
		UI.CreateButton(win, sBtn, {
			text   = "Tab" .. tostring(sIdx),
			x      = 264 + (sIdx - 1) * 158,
			y      = 80,
			width  = 152,
			height = 28,
			style  = "default",
		})
		WindowSetShowing(sBtn, false)
	end

	-- Footer Pagination Bar inside Right Main Pane
	UI.CreateDivider(win, win .. "PaneFooterDiv", {
		x      = 266,
		y      = 514,
		width  = 634,
		height = 1,
	})

	UI.CreateLabel(win, win .. "PaneFooterInfo", {
		text      = "",
		x         = 268,
		y         = 523,
		width     = 360,
		height    = 20,
		fontScale = 0.74,
		wordWrap  = false,
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})

	UI.CreateButton(win, win .. "PanePagePrevBtn", {
		text      = "◀ 前へ",
		x         = 710,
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
			x         = 782 + (pIdx - 1) * 32,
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
		x         = 832,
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

	-- Pre-create Reusable Option Row Slots in Right Pane (638px wide!)
	for i = 1, SM.MAX_ROWS do
		local rowPrefix = win .. "Row" .. i
		local rowY = 82 + (i - 1) * 54

		UI.CreateCard(win, rowPrefix .. "Card", {
			x      = 264,
			y      = rowY,
			width  = 638,
			height = 48,
			bg     = { r = 18, g = 24, b = 34, a = 0.90 },
			border = { r = 42, g = 56, b = 78, a = 0.85 },
		})

		UI.CreateLabel(win, rowPrefix .. "Title", {
			text      = "",
			x         = 274,
			y         = rowY + 6,
			width     = 492,
			height    = 20,
			fontScale = 0.78,
			wordWrap  = false,
			color     = theme.TextPrimary,
		})

		UI.CreateLabel(win, rowPrefix .. "Desc", {
			text      = "",
			x         = 274,
			y         = rowY + 26,
			width     = 492,
			height    = 18,
			fontScale = 0.72,
			wordWrap  = false,
			color     = theme.TextSecondary,
		})

		UI.CreateButton(win, rowPrefix .. "ToggleBtn", {
			text     = "ON",
			x        = 776,
			y        = rowY + 10,
			width    = 118,
			height   = 28,
			noStripe = true,
			style    = "default",
		})

		for cIdx = 1, SM.MAX_CHOICES do
			local cBtn = rowPrefix .. "Choice" .. cIdx
			UI.CreateButton(win, cBtn, {
				text     = tostring(cIdx),
				x        = 277 + ((cIdx - 1) % 5) * 40,
				y        = rowY + 11,
				width    = 36,
				height   = 26,
				noStripe = true,
				style    = "default",
			})
			WindowSetShowing(cBtn, false)
		end

		UI.CreateLabel(win, rowPrefix .. "SliderVal", {
			text      = "",
			x         = 568,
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
			x      = 676,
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
			x         = 676,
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
			x         = 764,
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
			x      = 838,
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

-- BUG-613 Regression Self-Test (14/7 scroll behaviors, custom persistence protection, selflast preset sync)
function SM.RunBug613SelfTest()
	local res = { passed = 0, failed = 0, checks = {} }
	local function chk(cond, name)
		if cond then
			res.passed = res.passed + 1
			res.checks[#res.checks + 1] = { name = name, ok = true }
		else
			res.failed = res.failed + 1
			res.checks[#res.checks + 1] = { name = name, ok = false }
		end
	end

	local go = SystemData and SystemData.Settings and SystemData.Settings.GameOptions
	if not go then
		chk(false, "GAME_OPTIONS_AVAILABLE")
		return res
	end

	local origUp      = go.mouseScrollUpAction
	local origDown    = go.mouseScrollDownAction
	local origLegacy  = go.legacyTargeting
	local origSaveStr = Interface and Interface.SaveString
	local origLoadStr = Interface and Interface.LoadString
	local origLoadB   = Interface and Interface.LoadBoolean
	local origRefresh = SM.RefreshUI

	local savedMap = {}
	local okRun, errRun = pcall(function()
		SM.RefreshUI = function() end
		if Interface then
			Interface.SaveString = function(k, v) savedMap[k] = v end
			Interface.LoadString = function(k, def) return (savedMap[k] ~= nil) and savedMap[k] or def end
			Interface.LoadBoolean = function(_, def) return def end
		end

		local msSelf  = GetScrollEnum(go, "MOUSESCROLL_CURSOR_TARGET_SELF", 10)
		local msLast  = GetScrollEnum(go, "MOUSESCROLL_CURSOR_TARGET_LAST", 9)
		local msNone  = GetScrollEnum(go, "MOUSESCROLL_NONE", 14)
		local msClear = GetScrollEnum(go, "MOUSESCROLL_CLEAR_TARGET_QUEUE", 13)
		local msZIn   = GetScrollEnum(go, "MOUSESCROLL_ZOOM_IN_CAMERA", 1)
		local msZOut  = GetScrollEnum(go, "MOUSESCROLL_ZOOM_OUT_CAMERA", 2)

		-- Case 1: Individual up=SELF, down=LAST sets engine fields, saves "custom", and GetMouseWheelMode() == "selflast"
		SM.SetMouseWheelDirectionAction("up", msSelf)
		SM.SetMouseWheelDirectionAction("down", msLast)
		chk(go.mouseScrollUpAction == msSelf and go.mouseScrollDownAction == msLast
			and savedMap["Artemis_MouseWheelMode"] == "custom"
			and SM.GetMouseWheelMode() == "selflast", "CASE1_BUG613_INDIVIDUAL_SELF_LAST")

		-- Case 2: Custom combination (up=NONE, down=CLEAR_TARGET_QUEUE) preserved across InitSafetySettingsAndEvents
		SM.SetMouseWheelDirectionAction("up", msNone)
		SM.SetMouseWheelDirectionAction("down", msClear)
		SM.InitSafetySettingsAndEvents()
		chk(go.mouseScrollUpAction == msNone and go.mouseScrollDownAction == msClear
			and SM.GetMouseWheelMode() == "other" and not SM.IsMouseWheelZoomEnabled(), "CASE2_BUG613_CUSTOM_PRESERVED_ON_INIT")

		-- Case 3: Available behaviors count = 14 when legacyTargeting==false, 7 when legacyTargeting==true
		go.legacyTargeting = false
		local cntStd = #SM.GetAvailableScrollWheelBehaviors()
		go.legacyTargeting = true
		local cntLeg = #SM.GetAvailableScrollWheelBehaviors()
		chk(cntStd == 14 and cntLeg == 7, "CASE3_BUG613_BEHAVIOR_COUNT_14_AND_7")

		-- Case 4: SetMouseWheelMode("lock" / "zoom" / "selflast") syncs up/down accurately
		SM.SetMouseWheelMode("lock", true)
		local okLock = (go.mouseScrollUpAction == msNone and go.mouseScrollDownAction == msNone)
		SM.SetMouseWheelMode("zoom", true)
		local okZoom = (go.mouseScrollUpAction == msZIn and go.mouseScrollDownAction == msZOut and SM.IsMouseWheelZoomEnabled())
		SM.SetMouseWheelMode("selflast", true)
		local okSL = (go.mouseScrollUpAction == msSelf and go.mouseScrollDownAction == msLast and not SM.IsMouseWheelZoomEnabled())
		chk(okLock and okZoom and okSL, "CASE4_BUG613_PRESET_SYNC")

		-- Case 5 (BUG-614): 3 mouse_wheel rows stay together on the same page & no "定番プリセット" text & crisp button labels
		local optMw   = SM.MakeMouseWheelOption("⑦")
		local optUp   = SM.MakeMouseWheelDirectionOption("up")
		local optDown = SM.MakeMouseWheelDirectionOption("down")
		local mockOpts = {}
		for k = 1, 6 do mockOpts[k] = { key = "Dummy" .. tostring(k), type = "boolean" } end
		mockOpts[7] = optMw
		mockOpts[8] = optUp
		mockOpts[9] = optDown
		local pg = SM.BuildOptionPages(mockOpts, 80, 508)
		local samePageOk = (#pg == 2 and #pg[1].items == 6 and #pg[2].items == 3
			and pg[2].items[1].key == "MouseWheelMode"
			and pg[2].items[2].key == "MouseWheelUpAction"
			and pg[2].items[3].key == "MouseWheelDownAction")
		local noPresetWord = (string.find(optMw.shortDesc or "", "定番プリセット", 1, true) == nil)
			and (string.find(optMw.desc or "", "定番プリセット", 1, true) == nil)
		local shortBtnOk = (optMw.formatChoice("zoom") == "ズーム") and (optMw.formatChoice("enemy") == "敵タゲ")
		chk(samePageOk and noPresetWord and shortBtnOk, "CASE5_BUG614_KEEP_TOGETHER_AND_LABELS")
	end)

	go.mouseScrollUpAction   = origUp
	go.mouseScrollDownAction = origDown
	go.legacyTargeting       = origLegacy
	SM.RefreshUI             = origRefresh
	if Interface then
		Interface.SaveString  = origSaveStr
		Interface.LoadString  = origLoadStr
		Interface.LoadBoolean = origLoadB
	end
	if not okRun then
		res.failed = res.failed + 1
		res.checks[#res.checks + 1] = { name = "RUNTIME_ERROR: " .. tostring(errRun), ok = false }
	end
	return res
end

SettingsWindow.Initialize           = SM.Initialize
SettingsWindow.ToggleSettingsWindow = SM.Toggle
