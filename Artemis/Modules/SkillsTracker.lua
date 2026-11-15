----------------------------------------------------------------
-- UO_Artemis: SkillsTracker.lua
-- High-Performance Flat-Dark Floating Skill Tracker HUD
-- * Object Pooling (SkillsTracker.RowPool) - Zero Destroy/Create churn
-- * O(1) Single-Row Dirty Update on skill tick
-- * Direct Skill Use / Hotbar Drag & UP/DN/LOCK Toggle from Tracker
----------------------------------------------------------------

SkillsTracker = {}
SkillsTracker.Created = false
SkillsTracker.Init = false
SkillsTracker.ShowAllMySkills = true
SkillsTracker.RowPool = {}
SkillsTracker.ActiveSlotByServerId = {}
SkillsTracker.SlotMeta = {}
SkillsTracker.ActiveCount = 0

local POS_LOCK_KEY  = "SkillsTracker_PosLocked"
local FRAMELESS_KEY = "SkillsTracker_Frameless"

local function W(text)
	if Artemis and Artemis.W then
		return Artemis.W(text)
	end
	if type(text) == "wstring" then
		return text
	end
	return StringToWString(tostring(text or ""))
end

local function LoadBool(key, defaultVal)
	if Artemis and Artemis.DataStore then
		return Artemis.DataStore.LoadBoolean(key, defaultVal)
	end
	if Interface and Interface.LoadBoolean then
		return Interface.LoadBoolean(key, defaultVal)
	end
	return defaultVal
end

local function SaveBool(key, val)
	if Artemis and Artemis.DataStore then
		Artemis.DataStore.SaveBoolean(key, val == true)
	elseif Interface and Interface.SaveBoolean then
		Interface.SaveBoolean(key, val == true)
	end
end

function SkillsTracker.IsPosLocked()
	return LoadBool(POS_LOCK_KEY, false)
end

function SkillsTracker.IsFrameless()
	return LoadBool(FRAMELESS_KEY, false)
end

function SkillsTracker.ApplyChromeVisuals()
	local win = "SkillsTrackerWindow"
	if not DoesWindowNameExist(win) then return end

	local isLocked  = SkillsTracker.IsPosLocked()
	local frameless = SkillsTracker.IsFrameless()

	WindowSetMovable(win, (not isLocked) and not (Artemis and Artemis.UILock))

	local T       = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local wBg     = T.WindowBG        or { r = 11, g = 15, b = 25, a = 0.88 }
	local wBdr    = T.WindowBorder    or { r = 58, g = 78, b = 108, a = 0.94 }
	local hBg     = T.HeaderBG        or { r = 18, g = 25, b = 38, a = 0.95 }
	local wAcc    = T.WindowAccent    or { r = 56, g = 189, b = 248, a = 0.95 }
	local btnBg   = T.BtnNormalBG     or { r = 24, g = 34, b = 48 }
	local btnBdr  = T.BtnNormalBorder or { r = 70, g = 92, b = 120 }
	local hovBg   = T.BtnHoverBG      or { r = 42, g = 64, b = 96 }

	if DoesWindowNameExist(win .. "Border") then
		WindowSetTintColor(win .. "Border", wBdr.r, wBdr.g, wBdr.b)
		WindowSetAlpha(win .. "Border", frameless and 0.0 or (wBdr.a or 0.94))
	end
	if DoesWindowNameExist(win .. "BG") then
		if frameless and T.IsLightTheme then
			WindowSetTintColor(win .. "BG", 14, 18, 26)
			WindowSetAlpha(win .. "BG", 0.42)
		else
			WindowSetTintColor(win .. "BG", wBg.r, wBg.g, wBg.b)
			WindowSetAlpha(win .. "BG", frameless and 0.35 or math.min(0.95, wBg.a or 0.88))
		end
		if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
			Artemis.Theme.ApplyStripe(win .. "BG", frameless and 0.0 or 1.0, frameless and 0.0 or math.min(0.95, wBg.a or 0.88))
		end
	end
	if DoesWindowNameExist(win .. "HeaderBG") then
		WindowSetTintColor(win .. "HeaderBG", hBg.r, hBg.g, hBg.b)
		WindowSetAlpha(win .. "HeaderBG", hBg.a or 0.95)
		if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
			Artemis.Theme.ApplyStripe(win .. "HeaderBG", frameless and 0.0 or 1.0, frameless and 0.0 or (hBg.a or 0.95))
		end
	end
	if DoesWindowNameExist(win .. "Accent") then
		WindowSetTintColor(win .. "Accent", wAcc.r, wAcc.g, wAcc.b)
		WindowSetAlpha(win .. "Accent", wAcc.a or 0.95)
	end
	if DoesWindowNameExist(win .. "InfoText") then
		if T.IsLightTheme and not frameless then
			local sec = T.TextSecondary or { r = 68, g = 38, b = 12 }
			LabelSetTextColor(win .. "InfoText", sec.r, sec.g, sec.b)
		else
			LabelSetTextColor(win .. "InfoText", 190, 205, 225)
		end
	end

	-- Mode Toggle Button ([習得済] <=> [★カスタム])
	local modeBtn = win .. "ModeBtn"
	if DoesWindowNameExist(modeBtn) and Artemis and Artemis.UI then
		local modeLabel = SkillsTracker.ShowAllMySkills and "習得済" or "★カスタム"
		local modeStyle = SkillsTracker.ShowAllMySkills and "default" or "primary"
		local sc = 0.72
		WindowSetDimensions(modeBtn, 58, 18)
		if DoesWindowNameExist(modeBtn .. "Label") then
			WindowClearAnchors(modeBtn .. "Label")
			WindowAddAnchor(modeBtn .. "Label", "center", modeBtn, "center", 0, 1)
			WindowSetDimensions(modeBtn .. "Label", math.floor(54 / sc + 0.5), math.floor(16 / sc + 0.5))
			WindowSetScale(modeBtn .. "Label", sc)
		end
		if DoesWindowNameExist(modeBtn .. "Strike") then
			WindowSetShowing(modeBtn .. "Strike", false)
		end
		Artemis.UI.Buttons[modeBtn] = {
			name          = modeBtn,
			style         = modeStyle,
			fontScale     = sc,
			width         = 58,
			height        = 18,
			strikethrough = false,
			tooltip       = "トラッカー表示モード切替\n・左クリック: [習得済スキルすべて] ⇔ [★カスタム登録スキルのみ]\n・右クリック: トラッカー設定メニュー",
			onClick       = function() SkillsTracker.ToggleTrackMode() end,
			onRClick      = function() SkillsTracker.Context() end,
		}
		Artemis.UI.SetButtonStyle(modeBtn, modeStyle, modeLabel)
		if Artemis.UI.SetButtonStrikethrough then
			Artemis.UI.SetButtonStrikethrough(modeBtn, false)
		end
	end

	-- 3D Position Lock Button
	local lockBtn = win .. "PosLockBtn"
	if DoesWindowNameExist(lockBtn) then
		local lockTex = isLocked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked"
		local bgCol   = isLocked and { r = 96, g = 68, b = 16, a = 0.92 } or { r = btnBg.r, g = btnBg.g, b = btnBg.b, a = 0.92 }
		local bdrCol  = isLocked and { r = 245, g = 196, b = 72, a = 0.96 } or { r = btnBdr.r, g = btnBdr.g, b = btnBdr.b, a = 0.95 }
		if DoesWindowNameExist(lockBtn .. "Label") then
			LabelSetText(lockBtn .. "Label", L"")
			WindowSetShowing(lockBtn .. "Label", false)
		end
		if DoesWindowNameExist(lockBtn .. "Icon") then
			DynamicImageSetTexture(lockBtn .. "Icon", lockTex, 0, 0)
			DynamicImageSetTextureDimensions(lockBtn .. "Icon", 64, 64)
			DynamicImageSetTextureScale(lockBtn .. "Icon", 1.0)
			WindowSetDimensions(lockBtn .. "Icon", 15, 15)
			WindowSetShowing(lockBtn .. "Icon", true)
		end
		if DoesWindowNameExist(lockBtn .. "BG") then
			WindowSetTintColor(lockBtn .. "BG", bgCol.r, bgCol.g, bgCol.b)
			WindowSetAlpha(lockBtn .. "BG", bgCol.a)
		end
		if DoesWindowNameExist(lockBtn .. "Border") then
			WindowSetTintColor(lockBtn .. "Border", bdrCol.r, bdrCol.g, bdrCol.b)
			WindowSetAlpha(lockBtn .. "Border", bdrCol.a)
		end
		if Artemis and Artemis.UI and Artemis.UI.Buttons then
			Artemis.UI.Buttons[lockBtn] = {
				name           = lockBtn,
				icon           = lockTex,
				iconSize       = 15,
				iconSourceSize = 64,
				style          = "default",
				hasCustomBg    = true,
				bg             = bgCol,
				border         = bdrCol,
				hoverBg        = { r = hovBg.r, g = hovBg.g, b = hovBg.b, a = 0.98 },
				hoverBorder    = { r = 255, g = 255, b = 255, a = 1.0 },
				tooltip        = isLocked
					and "スキルトラッカーの位置固定 [ピン留め中 (LOCK)]\n・左クリックで移動ロックを解除"
					or "スキルトラッカーの位置固定 [移動可 (FREE)]\n・左クリックで現在位置にピン留め固定",
				onClick        = function()
					SaveBool(POS_LOCK_KEY, not SkillsTracker.IsPosLocked())
					SkillsTracker.ApplyChromeVisuals()
				end,
				onRClick       = function() SkillsTracker.Context() end,
			}
		end
	end

	-- 3D Close Button
	local closeBtn = win .. "CloseBtn"
	if DoesWindowNameExist(closeBtn) then
		if DoesWindowNameExist(closeBtn .. "Label") then
			LabelSetText(closeBtn .. "Label", L"")
			WindowSetShowing(closeBtn .. "Label", false)
		end
		if DoesWindowNameExist(closeBtn .. "Icon") then
			DynamicImageSetTexture(closeBtn .. "Icon", "ui_icon_sysmon_close", 0, 0)
			DynamicImageSetTextureDimensions(closeBtn .. "Icon", 64, 64)
			DynamicImageSetTextureScale(closeBtn .. "Icon", 1.0)
			WindowSetDimensions(closeBtn .. "Icon", 15, 15)
			WindowSetShowing(closeBtn .. "Icon", true)
		end
		if DoesWindowNameExist(closeBtn .. "BG") then
			WindowSetTintColor(closeBtn .. "BG", 52, 20, 24)
			WindowSetAlpha(closeBtn .. "BG", 0.92)
		end
		if DoesWindowNameExist(closeBtn .. "Border") then
			WindowSetTintColor(closeBtn .. "Border", 175, 68, 76)
			WindowSetAlpha(closeBtn .. "Border", 0.95)
		end
		if Artemis and Artemis.UI and Artemis.UI.Buttons then
			Artemis.UI.Buttons[closeBtn] = {
				name           = closeBtn,
				icon           = "ui_icon_sysmon_close",
				iconSize       = 15,
				iconSourceSize = 64,
				style          = "danger",
				bg             = { r = 52, g = 20, b = 24, a = 0.92 },
				border         = { r = 175, g = 68, b = 76, a = 0.95 },
				hoverBg        = { r = 90, g = 28, b = 34, a = 0.98 },
				hoverBorder    = { r = 255, g = 110, b = 120, a = 1.0 },
				tooltip        = "スキルトラッカーを閉じます\n(スキル管理画面の [トラッカー] ボタンで再表示できます)",
				onClick        = function()
					if SkillsWindow and SkillsWindow.SkillsTrackerToggleLButtonUp then
						SkillsWindow.SkillsTrackerMode = 1
						SkillsWindow.SkillsTrackerToggleLButtonUp()
					else
						WindowSetShowing(win, false)
					end
				end,
			}
		end
	end
end

function SkillsTracker.ToggleTrackMode()
	SkillsTracker.ShowAllMySkills = not SkillsTracker.ShowAllMySkills
	SaveBool("TrackerShowAllMySkills", SkillsTracker.ShowAllMySkills)
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean("TrackerShowAllMySkills", SkillsTracker.ShowAllMySkills)
	end
	SkillsTracker.ApplyChromeVisuals()
	SkillsTracker.Update()
end

function SkillsTracker.Initialize()
	if PaperdollWindow and PaperdollWindow.EnsureSkillsRegistered then
		PaperdollWindow.EnsureSkillsRegistered()
	end
	SkillsTracker.ShowAllMySkills = LoadBool("TrackerShowAllMySkills", SkillsTracker.ShowAllMySkills)
	WindowRegisterEventHandler("SkillsTrackerWindow", WindowData.SkillDynamicData.Event, "SkillsTracker.UpdateSkill")

	if SnapUtils and SnapUtils.SnappableWindows then
		SnapUtils.SnappableWindows["SkillsTrackerWindow"] = true
	end

	WindowUtils.RestoreWindowPosition("SkillsTrackerWindow")

	if DoesWindowNameExist("SkillsTrackerWindowInfoText") then
		LabelSetText("SkillsTrackerWindowInfoText", W("★カスタム登録されたスキルがありません。\nスキル管理画面の『★』ボタンを押すか、右クリックで『習得済すべて表示』に切り替えてください。"))
		WindowSetScale("SkillsTrackerWindowInfoText", 0.78 * ((InterfaceCore and InterfaceCore.scale) or 1.0))
	end

	SkillsTracker.ApplyChromeVisuals()
	SkillsTracker.Update()

	if SkillsWindow and SkillsWindow.UpdateSkillsTrackerToggleButtonText then
		SkillsWindow.SkillsTrackerMode = 1
		SkillsWindow.UpdateSkillsTrackerToggleButtonText()
	end
	if PaperdollWindow and PaperdollWindow.RefreshSkillsWindow then
		PaperdollWindow.RefreshSkillsWindow()
	end
end

function SkillsTracker.Shutdown()
	SkillsTracker.RowPool = {}
	SkillsTracker.ActiveSlotByServerId = {}
	SkillsTracker.SlotMeta = {}
	SkillsTracker.ActiveCount = 0

	WindowUnregisterEventHandler("SkillsTrackerWindow", WindowData.SkillDynamicData.Event)
	WindowUtils.SaveWindowPosition("SkillsTrackerWindow")
end

function SkillsTracker.Context()
	if not ContextMenu then return end
	ContextMenu.CleanUp()

	if SkillsTracker.ShowAllMySkills then
		ContextMenu.CreateLuaContextMenuItemWithString(W("★ カスタム登録スキルのみ表示に切替"), 0, "custom", 2, false)
	else
		ContextMenu.CreateLuaContextMenuItemWithString(W("習得済スキルすべて表示に切替"), 0, "all", 2, false)
	end

	local showMod = (SkillsWindow and SkillsWindow.SkillDataMode == 1)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(showMod and "基本値 (Real) 表示に切替 [現在: 実質値]" or "実質値 (Mod) 表示に切替 [現在: 基本値]"),
		0, "toggle_mod", 2, false
	)

	local showCap = (SkillsWindow and SkillsWindow.SkillCapMode == 1)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(showCap and "上限値 (Cap) を隠す [現在: ON]" or "上限値 (Cap) を表示 [現在: OFF]"),
		0, "toggle_cap", 2, false
	)

	local frameless = SkillsTracker.IsFrameless()
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(frameless and "背景パネル枠を濃く表示 [現在: 透過]" or "背景パネル枠を半透明化 [現在: 標準]"),
		0, "toggle_frame", 2, false
	)

	local isLocked = SkillsTracker.IsPosLocked()
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(isLocked and "位置ロックを解除 (FREE)" or "現在位置にピン留め固定 (LOCK)"),
		0, "toggle_lock", 2, false
	)

	ContextMenu.CreateLuaContextMenuItemWithString(W("セッション上昇量 (+0.0) をリセット"), 0, "reset_gains", 2, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("スキル管理ウィンドウを開く"), 0, "open_skills", 2, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("表示を最新に更新"), 0, "refresh", 2, false)

	ContextMenu.ActivateLuaContextMenu(SkillsTracker.ContextMenuCallback)
end

function SkillsTracker.ContextMenuCallback(returnCode, param)
	if returnCode == "custom" then
		SaveBool("TrackerShowAllMySkills", false)
		SkillsTracker.ShowAllMySkills = false
		SkillsTracker.ApplyChromeVisuals()
	elseif returnCode == "all" then
		SaveBool("TrackerShowAllMySkills", true)
		SkillsTracker.ShowAllMySkills = true
		SkillsTracker.ApplyChromeVisuals()
	elseif returnCode == "toggle_mod" then
		if SkillsWindow and SkillsWindow.SkillValueTypeToggleLButtonUp then
			SkillsWindow.SkillValueTypeToggleLButtonUp()
			return
		end
	elseif returnCode == "toggle_cap" then
		if SkillsWindow and SkillsWindow.SkillCapToggleLButtonUp then
			SkillsWindow.SkillCapToggleLButtonUp()
			return
		end
	elseif returnCode == "toggle_frame" then
		SaveBool(FRAMELESS_KEY, not SkillsTracker.IsFrameless())
		SkillsTracker.ApplyChromeVisuals()
	elseif returnCode == "toggle_lock" then
		SaveBool(POS_LOCK_KEY, not SkillsTracker.IsPosLocked())
		SkillsTracker.ApplyChromeVisuals()
		return
	elseif returnCode == "reset_gains" then
		if SkillsWindow then
			SkillsWindow.SessionGains = {}
		end
		if PaperdollWindow and PaperdollWindow.RefreshSkillsWindow then
			PaperdollWindow.RefreshSkillsWindow()
		end
	elseif returnCode == "open_skills" then
		if PaperdollWindow and PaperdollWindow.ToggleSkillsWindow then
			PaperdollWindow.ToggleSkillsWindow()
		end
		return
	elseif returnCode == "row_use" and type(param) == "table" and param.serverId then
		if UserActionUseSkill then
			UserActionUseSkill(param.serverId)
		end
		return
	elseif returnCode == "row_autolock" and type(param) == "table" and param.csvIndex then
		if SkillsWindow and SkillsWindow.ContextMenuCallback then
			SkillsWindow.ContextMenuCallback("SetAutolock", param.csvIndex)
		end
		return
	elseif returnCode == "row_clear_autolock" and type(param) == "table" and param.csvIndex then
		if SkillsWindow and SkillsWindow.ContextMenuCallback then
			SkillsWindow.ContextMenuCallback("ClearAutolock", param.csvIndex)
		end
		return
	elseif returnCode == "row_remove_custom" and type(param) == "table" and param.csvIndex then
		if PaperdollWindow and PaperdollWindow.ToggleCustomSkillPin then
			PaperdollWindow.ToggleCustomSkillPin(param.csvIndex)
		elseif SkillsWindow and SkillsWindow.ContextMenuCallback then
			SkillsWindow.ContextMenuCallback(SkillsWindow.ContextReturnCodes.REMOVE_CUSTOM, param.csvIndex)
		end
		return
	elseif returnCode == "row_info" and type(param) == "table" and param.csvIndex then
		if SkillsInfo and SkillsInfo.UpdateGump then
			SkillsInfo.UpdateGump(param.csvIndex)
		end
		return
	end
	SkillsTracker.Update()
end

function SkillsTracker.EnsureRow(slotIdx)
	local rowName = "SkillsTrackerRow" .. tostring(slotIdx)
	if DoesWindowNameExist(rowName) and (not DoesWindowNameExist(rowName .. "ValReal") or not DoesWindowNameExist(rowName .. "StateBtnIcon")) then
		DestroyWindow(rowName)
	end
	if not DoesWindowNameExist(rowName) then
		CreateWindowFromTemplate(rowName, "SkillsTrackerSkillTemplate", "SkillsTrackerWindow")
	end
	local uiScale = (InterfaceCore and InterfaceCore.scale) or 1.0
	WindowSetDimensions(rowName, 438, 20)
	if DoesWindowNameExist(rowName .. "Name") then
		WindowClearAnchors(rowName .. "Name")
		WindowAddAnchor(rowName .. "Name", "topleft", rowName, "topleft", 22, 3)
		WindowSetDimensions(rowName .. "Name", 210, 22)
		WindowSetScale(rowName .. "Name", 0.76 * uiScale)
	end
	if DoesWindowNameExist(rowName .. "Gain") then
		WindowClearAnchors(rowName .. "Gain")
		WindowAddAnchor(rowName .. "Gain", "topleft", rowName, "topleft", 152, 3)
		WindowSetDimensions(rowName .. "Gain", 44, 22)
		WindowSetScale(rowName .. "Gain", 0.72 * uiScale)
	end
	if DoesWindowNameExist(rowName .. "Value") then
		LabelSetText(rowName .. "Value", L"")
		WindowSetShowing(rowName .. "Value", false)
	end
	if DoesWindowNameExist(rowName .. "StateBtn") then
		WindowClearAnchors(rowName .. "StateBtn")
		WindowAddAnchor(rowName .. "StateBtn", "topleft", rowName, "topleft", 410, 2)
		WindowSetDimensions(rowName .. "StateBtn", 24, 16)
	end
	if DoesWindowNameExist(rowName .. "StateBtnLabel") then
		WindowClearAnchors(rowName .. "StateBtnLabel")
		WindowAddAnchor(rowName .. "StateBtnLabel", "center", rowName .. "StateBtn", "center", 0, 1)
		WindowSetDimensions(rowName .. "StateBtnLabel", 32, 21)
		WindowSetScale(rowName .. "StateBtnLabel", 0.72 * uiScale)
	end
	SkillsTracker.RowPool[slotIdx] = rowName
	WindowClearAnchors(rowName)
	local yOff = 26 + (slotIdx - 1) * 20
	WindowAddAnchor(rowName, "topleft", "SkillsTrackerWindow", "topleft", 4, yOff)
	return rowName
end

function SkillsTracker.UpdateHeaderSummary()
	local win = "SkillsTrackerWindow"
	if not DoesWindowNameExist(win .. "Title") then return end

	local usedRealTenths = 0
	local usedModTenths  = 0
	if WindowData and WindowData.SkillDynamicData then
		for i = 0, 57 do
			local dyn = WindowData.SkillDynamicData[i]
			if dyn then
				usedRealTenths = usedRealTenths + (tonumber(dyn.RealSkillValue) or 0)
				usedModTenths  = usedModTenths + (tonumber(dyn.TempSkillValue) or 0)
			end
		end
	end
	local realPts  = usedRealTenths / 10.0
	local modPts   = usedModTenths / 10.0
	local bonusPts = modPts - realPts
	local bonusStr
	if math.abs(bonusPts) < 0.05 then
		bonusStr = " 00.0"
	elseif bonusPts > 0 then
		bonusStr = string.format("+%04.1f", bonusPts)
	else
		bonusStr = string.format("-%04.1f", math.abs(bonusPts))
	end
	local T        = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local titleCol = T.IsLightTheme and (T.TextAccent or { r = 112, g = 48, b = 4 }) or { r = 225, g = 235, b = 248 }
	local titleStr = string.format("SKILLS %5.1f / %s / %5.1f / 720.0", realPts, bonusStr, modPts)
	local uiScale  = (InterfaceCore and InterfaceCore.scale) or 1.0
	WindowSetDimensions(win .. "Title", 420, 24)
	WindowSetScale(win .. "Title", 0.74 * uiScale)
	LabelSetText(win .. "Title", W(titleStr))
	LabelSetTextColor(win .. "Title", titleCol.r, titleCol.g, titleCol.b)
end

function SkillsTracker.StyleRowStateBtn(rowName, state)
	local btn = rowName .. "StateBtn"
	if not DoesWindowNameExist(btn) then return end

	local T      = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local btnBg  = T.BtnNormalBG     or { r = 26, g = 34, b = 48 }
	local btnBdr = T.BtnNormalBorder or { r = 64, g = 82, b = 108 }

	local bgR, bgG, bgB = btnBg.r, btnBg.g, btnBg.b
	local bdR, bdG, bdB = btnBdr.r, btnBdr.g, btnBdr.b
	local iconTex = "ui_icon_skill_lock"

	if state == 0 then
		bgR, bgG, bgB = 16, 56, 38
		bdR, bdG, bdB = 52, 195, 120
		iconTex = "ui_icon_skill_up"
	elseif state == 1 then
		bgR, bgG, bgB = 68, 38, 14
		bdR, bdG, bdB = 225, 140, 48
		iconTex = "ui_icon_skill_down"
	end

	if DoesWindowNameExist(btn .. "BG") then
		WindowSetTintColor(btn .. "BG", bgR, bgG, bgB)
		WindowSetAlpha(btn .. "BG", 0.92)
	end
	if DoesWindowNameExist(btn .. "Border") then
		WindowSetTintColor(btn .. "Border", bdR, bdG, bdB)
		WindowSetAlpha(btn .. "Border", 0.95)
	end
	if DoesWindowNameExist(btn .. "Label") then
		LabelSetText(btn .. "Label", L"")
		WindowSetShowing(btn .. "Label", false)
	end
	if DoesWindowNameExist(btn .. "Icon") then
		DynamicImageSetTexture(btn .. "Icon", iconTex, 0, 0)
		DynamicImageSetTextureDimensions(btn .. "Icon", 64, 64)
		DynamicImageSetTextureScale(btn .. "Icon", 1.0)
		WindowSetDimensions(btn .. "Icon", 14, 14)
		WindowSetShowing(btn .. "Icon", true)
	end
end

function SkillsTracker.RenderSlot(slotIdx, serverId, csvIndex)
	local rowName = SkillsTracker.RowPool[slotIdx]
	if not rowName or not DoesWindowNameExist(rowName) then return end

	local csv = WindowData and WindowData.SkillsCSV and WindowData.SkillsCSV[csvIndex]
	local dyn = WindowData and WindowData.SkillDynamicData and WindowData.SkillDynamicData[serverId]
	if not csv or not dyn then return end

	local canUse   = (csv.DragIcon == 1) and (UserActionIsSkillAvalible and UserActionIsSkillAvalible(serverId)) == true
	local iconId   = tonumber(csv.IconId) or 0
	local realVal  = tonumber(dyn.RealSkillValue) or 0
	local tempVal  = tonumber(dyn.TempSkillValue) or 0
	local skillLvl = (SkillsWindow and SkillsWindow.SkillDataMode == 0) and realVal or tempVal
	local skillCap = tonumber(dyn.SkillCap) or 1000
	local autoTarget = (SkillsWindow and SkillsWindow.SkillTargetVals and SkillsWindow.SkillTargetVals[csvIndex]) or nil
	if autoTarget then
		skillCap = autoTarget
	end
	local state = tonumber(dyn.SkillState) or 0

	SkillsTracker.SlotMeta[slotIdx] = {
		slotIdx  = slotIdx,
		serverId = serverId,
		csvIndex = csvIndex,
		canUse   = canUse,
		iconId   = iconId,
	}

	WindowSetId(rowName, slotIdx)
	if DoesWindowNameExist(rowName .. "UseBtn") then
		WindowSetId(rowName .. "UseBtn", slotIdx)
	end
	if DoesWindowNameExist(rowName .. "StateBtn") then
		WindowSetId(rowName .. "StateBtn", slotIdx)
	end

	local T        = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local frameless = SkillsTracker.IsFrameless()
	local useLight = (T.IsLightTheme == true) and (not frameless)
	local oddBg    = useLight and (T.RowOddBG  or { r = 248, g = 239, b = 220 }) or (frameless and { r = 18, g = 26, b = 40 } or (T.RowOddBG  or { r = 18, g = 26, b = 40 }))
	local evenBg   = useLight and (T.RowEvenBG or { r = 232, g = 219, b = 191 }) or (frameless and { r = 12, g = 18, b = 28 } or (T.RowEvenBG or { r = 12, g = 18, b = 28 }))
	local priBdr   = T.BtnPrimaryBorder or { r = 56, g = 189, b = 248 }
	local empBdr   = T.SlotEmptyBorder  or { r = 52, g = 64, b = 82 }

	-- Alternating Row Tint
	if DoesWindowNameExist(rowName .. "RowBg") then
		if slotIdx % 2 == 1 then
			WindowSetTintColor(rowName .. "RowBg", oddBg.r, oddBg.g, oddBg.b)
			WindowSetAlpha(rowName .. "RowBg", useLight and 0.88 or (frameless and 0.42 or 0.62))
		else
			WindowSetTintColor(rowName .. "RowBg", evenBg.r, evenBg.g, evenBg.b)
			WindowSetAlpha(rowName .. "RowBg", useLight and 0.82 or (frameless and 0.28 or 0.42))
		end
	end

	-- Skill Mini Icon & Active Border
	local useBtn = rowName .. "UseBtn"
	if DoesWindowNameExist(useBtn) then
		if DoesWindowNameExist(useBtn .. "Border") then
			if canUse then
				WindowSetTintColor(useBtn .. "Border", priBdr.r, priBdr.g, priBdr.b)
				WindowSetAlpha(useBtn .. "Border", 0.95)
			else
				WindowSetTintColor(useBtn .. "Border", empBdr.r, empBdr.g, empBdr.b)
				WindowSetAlpha(useBtn .. "Border", 0.65)
			end
		end
		if DoesWindowNameExist(useBtn .. "Icon") and iconId > 0 and GetIconData then
			local tex, tx, ty = GetIconData(iconId)
			if tex then
				local iw, ih = 64, 64
				if UOGetTextureSize then
					local tw, th = UOGetTextureSize("icon" .. tostring(iconId))
					if tw and tw > 0 then iw = tw end
					if th and th > 0 then ih = th end
				end
				DynamicImageSetTextureDimensions(useBtn .. "Icon", iw, ih)
				DynamicImageSetTextureScale(useBtn .. "Icon", 1.0)
				DynamicImageSetTexture(useBtn .. "Icon", tex, tx or 0, ty or 0)
				WindowSetDimensions(useBtn .. "Icon", 14, 14)
				WindowSetAlpha(useBtn .. "Icon", canUse and 1.0 or 0.55)
			end
		end
	end

	-- Session Gain
	local gainTenths = (SkillsWindow and SkillsWindow.SessionGains and SkillsWindow.SessionGains[serverId]) or 0
	local hasGainText = (gainTenths ~= 0)
	if DoesWindowNameExist(rowName .. "Gain") then
		if gainTenths > 0 then
			local gr, gg, gb = 85, 245, 145
			if useLight and Artemis and Artemis.Theme and Artemis.Theme.AdaptRGB then
				gr, gg, gb = Artemis.Theme.AdaptRGB(gr, gg, gb)
			end
			LabelSetText(rowName .. "Gain", W(string.format("+%.1f", gainTenths / 10.0)))
			LabelSetTextColor(rowName .. "Gain", gr, gg, gb)
		elseif gainTenths < 0 then
			local gr, gg, gb = 255, 110, 110
			if useLight and Artemis and Artemis.Theme and Artemis.Theme.AdaptRGB then
				gr, gg, gb = Artemis.Theme.AdaptRGB(gr, gg, gb)
			end
			LabelSetText(rowName .. "Gain", W(string.format("%.1f", gainTenths / 10.0)))
			LabelSetTextColor(rowName .. "Gain", gr, gg, gb)
		else
			LabelSetText(rowName .. "Gain", L"")
		end
	end

	-- Name (expands to full available width when Gain is empty)
	if DoesWindowNameExist(rowName .. "Name") then
		WindowSetDimensions(rowName .. "Name", hasGainText and 170 or 210, 22)
		local displayName = GetStringFromTid(csv.NameTid)
		LabelSetText(rowName .. "Name", displayName)
		local nr, ng, nb = 228, 238, 252
		if realVal >= 1000 then
			nr, ng, nb = 255, 222, 110
		end
		if useLight and Artemis and Artemis.Theme and Artemis.Theme.AdaptRGB then
			nr, ng, nb = Artemis.Theme.AdaptRGB(nr, ng, nb)
		end
		LabelSetTextColor(rowName .. "Name", nr, ng, nb)
	end

	-- Value (4 Fixed Monospace Columns + 3 Fixed Slashes: リアル値 / 補正値 / 合計値 / 上限値)
	if DoesWindowNameExist(rowName .. "ValReal") then
		local uiScale = (InterfaceCore and InterfaceCore.scale) or 1.0
		local showCap = (SkillsWindow and SkillsWindow.SkillCapMode == 1)
		local xShift  = showCap and 0 or 44
		local colElems = {
			{ name = rowName .. "ValReal",  x = 236 + xShift, w = 50, show = true    },
			{ name = rowName .. "Slash1",   x = 269 + xShift, w = 20, show = true    },
			{ name = rowName .. "ValBonus", x = 280 + xShift, w = 50, show = true    },
			{ name = rowName .. "Slash2",   x = 313 + xShift, w = 20, show = true    },
			{ name = rowName .. "ValTotal", x = 324 + xShift, w = 50, show = true    },
			{ name = rowName .. "Slash3",   x = 357,          w = 20, show = showCap },
			{ name = rowName .. "ValCap",   x = 368,          w = 50, show = showCap },
		}
		for _, ce in ipairs(colElems) do
			if DoesWindowNameExist(ce.name) then
				WindowClearAnchors(ce.name)
				WindowAddAnchor(ce.name, "topleft", rowName, "topleft", ce.x, 3)
				WindowSetDimensions(ce.name, ce.w, 22)
				WindowSetScale(ce.name, 0.76 * uiScale)
				WindowSetShowing(ce.name, ce.show)
			end
		end

		local realV  = realVal / 10.0
		local tempV  = tempVal / 10.0
		local bonusV = tempV - realV
		local capV   = (tonumber(dyn.SkillCap) or 1000) / 10.0
		local bonusStr
		if math.abs(bonusV) < 0.05 then
			bonusStr = "00.0"
		elseif bonusV > 0 then
			bonusStr = string.format("+%04.1f", bonusV)
		else
			bonusStr = string.format("-%04.1f", math.abs(bonusV))
		end

		LabelSetText(rowName .. "ValReal",  W(string.format("%.1f", realV)))
		LabelSetText(rowName .. "Slash1",   W("/"))
		LabelSetText(rowName .. "ValBonus", W(bonusStr))
		LabelSetText(rowName .. "Slash2",   W("/"))
		LabelSetText(rowName .. "ValTotal", W(string.format("%.1f", tempV)))
		LabelSetText(rowName .. "Slash3",   W("/"))
		LabelSetText(rowName .. "ValCap",   W(string.format("%.1f", capV)))

		local vr, vg, vb = 235, 242, 255
		if realVal >= (tonumber(dyn.SkillCap) or 1000) and skillCap > 0 then
			vr, vg, vb = 255, 215, 85
		elseif tempVal > realVal then
			vr, vg, vb = 120, 225, 255
		end
		local sr, sg, sb = 140, 165, 200
		if useLight and Artemis and Artemis.Theme and Artemis.Theme.AdaptRGB then
			vr, vg, vb = Artemis.Theme.AdaptRGB(vr, vg, vb)
			local sec = T.TextSecondary or { r = 124, g = 92, b = 52 }
			sr, sg, sb = sec.r, sec.g, sec.b
		end
		LabelSetTextColor(rowName .. "ValReal",  vr, vg, vb)
		LabelSetTextColor(rowName .. "ValBonus", vr, vg, vb)
		LabelSetTextColor(rowName .. "ValTotal", vr, vg, vb)
		LabelSetTextColor(rowName .. "ValCap",   vr, vg, vb)
		LabelSetTextColor(rowName .. "Slash1",   sr, sg, sb)
		LabelSetTextColor(rowName .. "Slash2",   sr, sg, sb)
		LabelSetTextColor(rowName .. "Slash3",   sr, sg, sb)
	end

	-- UP / DN / LOCK State Button
	SkillsTracker.StyleRowStateBtn(rowName, state)
end

function SkillsTracker.Update()
	local win = "SkillsTrackerWindow"
	if not DoesWindowNameExist(win) then return end

	if PaperdollWindow and PaperdollWindow.EnsureSkillsRegistered then
		PaperdollWindow.EnsureSkillsRegistered()
	end

	SkillsTracker.Init = true
	SkillsTracker.ActiveSlotByServerId = {}
	SkillsTracker.SlotMeta = {}

	local entries = {}
	if WindowData and WindowData.SkillsCSV and WindowData.SkillDynamicData then
		if SkillsTracker.ShowAllMySkills then
			for i = 1, 58 do
				local csv = WindowData.SkillsCSV[i]
				if csv and csv.ServerId ~= nil then
					local sid = csv.ServerId
					local dyn = WindowData.SkillDynamicData[sid]
					if dyn then
						local lvl = (SkillsWindow and SkillsWindow.SkillDataMode == 0) and (tonumber(dyn.RealSkillValue) or 0) or (tonumber(dyn.TempSkillValue) or 0)
						if lvl > 0 or (tonumber(dyn.RealSkillValue) or 0) > 0 then
							table.insert(entries, { csvIndex = i, serverId = sid, val = lvl })
						end
					end
				end
			end
			table.sort(entries, function(a, b)
				if a.val ~= b.val then return a.val > b.val end
				return a.serverId < b.serverId
			end)
		else
			local customSkills = (SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.CustomSkills) or {}
			for i = 1, #customSkills do
				local csvIdx = customSkills[i]
				local csv = csvIdx and WindowData.SkillsCSV[csvIdx]
				if csv and csv.ServerId ~= nil then
					table.insert(entries, { csvIndex = csvIdx, serverId = csv.ServerId, val = 0 })
				end
			end
		end
	end

	local count = #entries
	SkillsTracker.ActiveCount = count

	for slotIdx = 1, count do
		local e = entries[slotIdx]
		local rowName = SkillsTracker.EnsureRow(slotIdx)
		WindowSetShowing(rowName, true)
		SkillsTracker.ActiveSlotByServerId[e.serverId] = slotIdx
		SkillsTracker.RenderSlot(slotIdx, e.serverId, e.csvIndex)
	end

	-- Hide unused pooled rows (no DestroyWindow overhead!)
	for slotIdx = count + 1, #SkillsTracker.RowPool do
		local rowName = SkillsTracker.RowPool[slotIdx]
		if rowName and DoesWindowNameExist(rowName) then
			WindowSetShowing(rowName, false)
		end
	end

	SkillsTracker.UpdateHeaderSummary()
	SkillsTracker.ApplyChromeVisuals()

	if DoesWindowNameExist(win .. "InfoText") then
		WindowSetShowing(win .. "InfoText", count == 0)
	end

	local totalH = (count == 0) and 74 or (26 + count * 20 + 5)
	WindowSetDimensions(win, 446, totalH)
	SkillsTracker.Created = true
end

function SkillsTracker.UpdateSkill(index, skillId)
	local serverId = index
	if serverId == nil then
		serverId = WindowData and WindowData.UpdateInstanceId
	end
	if serverId == nil or serverId == 15000 or serverId == 15001 then
		return
	end
	if not DoesWindowNameExist("SkillsTrackerWindow") then
		return
	end

	local slotIdx = SkillsTracker.ActiveSlotByServerId[serverId]
	if slotIdx then
		local meta = SkillsTracker.SlotMeta[slotIdx]
		if meta then
			SkillsTracker.RenderSlot(slotIdx, serverId, meta.csvIndex)
			SkillsTracker.UpdateHeaderSummary()
			return
		end
	end

	-- If a newly learned skill (> 0) appeared while in ShowAllMySkills mode, rebuild once
	if SkillsTracker.ShowAllMySkills and WindowData and WindowData.SkillDynamicData and WindowData.SkillDynamicData[serverId] then
		local dyn = WindowData.SkillDynamicData[serverId]
		if (tonumber(dyn.RealSkillValue) or 0) > 0 or (tonumber(dyn.TempSkillValue) or 0) > 0 then
			SkillsTracker.Update()
			return
		end
	end
	SkillsTracker.UpdateHeaderSummary()
end

----------------------------------------------------------------
-- Interactive Row Handlers (Use / Drag / State Cycle / Context)
----------------------------------------------------------------
function SkillsTracker.OnRowUseLButtonDown()
	local slotIdx = WindowGetId(SystemData.ActiveWindow.name)
	local meta = slotIdx and SkillsTracker.SlotMeta[slotIdx]
	if not meta or not meta.canUse then return end
	if SystemData.DragItem.DragType == SystemData.DragItem.TYPE_NONE and DragSlotSetActionMouseClickData then
		DragSlotSetActionMouseClickData(SystemData.UserAction.TYPE_SKILL, meta.serverId, meta.iconId)
	end
end

function SkillsTracker.OnRowUseLButtonUp()
	local slotIdx = WindowGetId(SystemData.ActiveWindow.name)
	local meta = slotIdx and SkillsTracker.SlotMeta[slotIdx]
	if not meta then return end
	if meta.canUse and UserActionUseSkill then
		UserActionUseSkill(meta.serverId)
	end
end

function SkillsTracker.OnRowUseMouseOver()
	local btnName = SystemData.ActiveWindow.name
	local slotIdx = WindowGetId(btnName)
	local meta = slotIdx and SkillsTracker.SlotMeta[slotIdx]
	if not meta then return end
	if ItemProperties and ItemProperties.SetActiveItem then
		ItemProperties.SetActiveItem({
			windowName = "SkillsTrackerWindow",
			itemId     = meta.serverId + 1,
			itemType   = WindowData.ItemProperties.TYPE_ACTION,
			actionType = SystemData.UserAction.TYPE_SKILL,
			detail     = ItemProperties.DETAIL_LONG,
		})
	end
end

function SkillsTracker.OnRowStateClick()
	local slotIdx = WindowGetId(SystemData.ActiveWindow.name)
	local meta = slotIdx and SkillsTracker.SlotMeta[slotIdx]
	if not meta or not WindowData or not WindowData.SkillDynamicData or not WindowData.SkillDynamicData[meta.serverId] then
		return
	end
	local state = (tonumber(WindowData.SkillDynamicData[meta.serverId].SkillState) or 0) + 1
	if state > 2 then state = 0 end

	WindowData.SkillDynamicData[meta.serverId].SkillState = state
	if ReturnWindowData and ReturnWindowData.SkillSystem then
		ReturnWindowData.SkillSystem.SkillId = meta.serverId
		ReturnWindowData.SkillSystem.SkillButtonState = state
		BroadcastEvent(SystemData.Events.SKILLS_ACTION_SKILL_STATE_CHANGE)
	end

	SkillsTracker.RenderSlot(slotIdx, meta.serverId, meta.csvIndex)
	if PaperdollWindow and PaperdollWindow.RefreshSkillsWindow then
		PaperdollWindow.RefreshSkillsWindow()
	end
end

function SkillsTracker.OnRowStateMouseOver()
	local btnName = SystemData.ActiveWindow.name
	if Tooltips and Tooltips.CreateTextOnlyTooltip then
		Tooltips.CreateTextOnlyTooltip(btnName, W("スキル増減ステータスの切替\n・左クリック: 上昇 (UP) ➔ 下降 (DN) ➔ ロック (LK) を切替"))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function SkillsTracker.OnRowStateMouseOverEnd()
	if Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
	end
end

function SkillsTracker.OnRowRButtonUp()
	local slotIdx = WindowGetId(SystemData.ActiveWindow.name)
	local meta = slotIdx and SkillsTracker.SlotMeta[slotIdx]
	if not meta or not ContextMenu then
		SkillsTracker.Context()
		return
	end

	ContextMenu.CleanUp()
	if meta.canUse then
		ContextMenu.CreateLuaContextMenuItemWithString(W("このスキルを使用"), 0, "row_use", meta, false)
	end
	if SkillsWindow and SkillsWindow.SkillTargetVals and SkillsWindow.SkillTargetVals[meta.csvIndex] then
		ContextMenu.CreateLuaContextMenuItemWithString(W("自動ロック目標値を解除"), 0, "row_clear_autolock", meta, false)
	else
		ContextMenu.CreateLuaContextMenuItemWithString(W("自動ロック目標値を設定..."), 0, "row_autolock", meta, false)
	end
	if not SkillsTracker.ShowAllMySkills then
		ContextMenu.CreateLuaContextMenuItemWithString(W("★ カスタム登録から外す"), 0, "row_remove_custom", meta, false)
	end
	ContextMenu.CreateLuaContextMenuItemWithString(W("スキル詳細・育成ガイドを表示"), 0, "row_info", meta, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("--- トラッカー全体設定 ---"), ContextMenu.GREYEDOUT, "none", nil, false)
	if SkillsTracker.ShowAllMySkills then
		ContextMenu.CreateLuaContextMenuItemWithString(W("★ カスタム登録スキルのみ表示に切替"), 0, "custom", 2, false)
	else
		ContextMenu.CreateLuaContextMenuItemWithString(W("習得済スキルすべて表示に切替"), 0, "all", 2, false)
	end
	ContextMenu.CreateLuaContextMenuItemWithString(W("スキル管理ウィンドウを開く"), 0, "open_skills", 2, false)
	ContextMenu.ActivateLuaContextMenu(SkillsTracker.ContextMenuCallback)
end

function SkillsTracker.ApplyTheme()
	if not DoesWindowNameExist("SkillsTrackerWindow") then return end
	SkillsTracker.ApplyChromeVisuals()
	SkillsTracker.Update()
end
