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
SkillsTracker.WIN_WIDTH     = 406
SkillsTracker.ROW_WIDTH     = 398
SkillsTracker.SCALE_CHOICES     = { 1.00, 0.85, 0.70 }
SkillsTracker.DEFAULT_SCALE     = 1.00
SkillsTracker.CurrentScale      = nil
SkillsTracker.HEADER_FONT_SCALE = 0.71

local POS_LOCK_KEY  = "SkillsTracker_PosLocked"
local FRAMELESS_KEY = "SkillsTracker_Frameless"
local SCALE_KEY     = "SkillsTracker_Scale"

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
	local b = (val == true)
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveBoolean then
		Artemis.DataStore.SaveBoolean(key, b)
	end
	if Interface and Interface.SaveBoolean and (not Artemis or not Artemis.DataStore or Interface.SaveBoolean ~= Artemis.DataStore.SaveBoolean) then
		Interface.SaveBoolean(key, b)
	end
end

local function LoadNum(key, defaultVal)
	if Artemis and Artemis.DataStore and Artemis.DataStore.LoadNumber then
		return Artemis.DataStore.LoadNumber(key, defaultVal)
	end
	if Interface and Interface.LoadNumber then
		return Interface.LoadNumber(key, defaultVal)
	end
	return defaultVal
end

local function SaveNum(key, val)
	local n = tonumber(val)
	if not n then return end
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
		Artemis.DataStore.SaveNumber(key, n)
	elseif Interface and Interface.SaveNumber then
		Interface.SaveNumber(key, n)
	end
end

local function NormalizeWindowScale(val)
	local n = tonumber(val)
	if not n or n <= 0 then
		return SkillsTracker.DEFAULT_SCALE
	end
	local best = SkillsTracker.SCALE_CHOICES[1]
	local bestDiff = math.abs(n - best)
	for i = 2, #SkillsTracker.SCALE_CHOICES do
		local c = SkillsTracker.SCALE_CHOICES[i]
		local d = math.abs(n - c)
		if d < bestDiff then
			best = c
			bestDiff = d
		end
	end
	return best
end

function SkillsTracker.GetWindowScale()
	if SkillsTracker.CurrentScale == nil then
		SkillsTracker.CurrentScale = NormalizeWindowScale(LoadNum(SCALE_KEY, SkillsTracker.DEFAULT_SCALE))
	end
	return SkillsTracker.CurrentScale
end

function SkillsTracker.ApplyWindowScale()
	local win = "SkillsTrackerWindow"
	if not DoesWindowNameExist(win) then return end
	local winScale = SkillsTracker.GetWindowScale()
	local uiScale  = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local hdrScale = SkillsTracker.HEADER_FONT_SCALE or 0.71
	WindowSetScale(win, winScale)
	if DoesWindowNameExist(win .. "InfoText") then
		WindowSetScale(win .. "InfoText", 0.78 * uiScale * winScale)
	end
	if DoesWindowNameExist(win .. "Title") then
		WindowClearAnchors(win .. "Title")
		WindowAddAnchor(win .. "Title", "topleft", win, "topleft", 6, 5)
		WindowSetDimensions(win .. "Title", 350, 24)
		WindowSetScale(win .. "Title", hdrScale * uiScale * winScale)
	end
	if DoesWindowNameExist(win .. "ModeBtnLabel") then
		WindowSetScale(win .. "ModeBtnLabel", hdrScale * uiScale * winScale)
	end
end

function SkillsTracker.SetWindowScale(newScale)
	local s = NormalizeWindowScale(newScale)
	SkillsTracker.CurrentScale = s
	SaveNum(SCALE_KEY, s)
	if DoesWindowNameExist("SkillsTrackerWindow") then
		SkillsTracker.ApplyWindowScale()
		SkillsTracker.ApplyChromeVisuals()
		SkillsTracker.Update()
	end
end

function SkillsTracker.OnMouseWheel(x, y, delta, flags)
	-- BUG-351: Unified Ctrl+MouseWheel guard & global lock linkage
	local UI = Artemis and Artemis.UI
	local isCtrl = false
	if UI and UI.IsCtrlWheel then
		isCtrl = UI.IsCtrlWheel(flags)
	else
		local ctrlFlag = (SystemData and SystemData.ButtonFlags and SystemData.ButtonFlags.CONTROL) or 8
		if flags and ctrlFlag and ctrlFlag > 0 then
			isCtrl = (math.floor((tonumber(flags) or 0) / ctrlFlag) % 2) == 1
		end
	end
	if not isCtrl then return end
	if UI and UI.IsGlobalFrameLocked and UI.IsGlobalFrameLocked() then return end

	local cur = SkillsTracker.GetWindowScale()
	local nextScale = (UI and UI.StepChoiceValue) and UI.StepChoiceValue(cur, SkillsTracker.SCALE_CHOICES, delta) or nil
	if nextScale then
		SkillsTracker.SetWindowScale(nextScale)
	end
end

local function BuildScaleSubmenu()
	local curScale = SkillsTracker.GetWindowScale()
	local curPct   = math.floor(curScale * 100 + 0.5)
	local sub = {
		{ str = W("100% (標準)"), flags = 0, returnCode = "scale_100", param = 1.00, pressed = (curPct == 100) },
		{ str = W("85% (縮小1)"), flags = 0, returnCode = "scale_85",  param = 0.85, pressed = (curPct == 85)  },
		{ str = W("70% (縮小2)"), flags = 0, returnCode = "scale_70",  param = 0.70, pressed = (curPct == 70)  },
	}
	return sub, curPct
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
		WindowSetTintColor(win .. "BG", wBg.r, wBg.g, wBg.b)
		WindowSetAlpha(win .. "BG", frameless and 0.0 or math.min(0.95, wBg.a or 0.88))
		if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
			Artemis.Theme.ApplyStripe(win .. "BG", frameless and 0.0 or 1.0, frameless and 0.0 or math.min(0.95, wBg.a or 0.88))
		end
	end
	if DoesWindowNameExist(win .. "HeaderBG") then
		WindowSetTintColor(win .. "HeaderBG", hBg.r, hBg.g, hBg.b)
		WindowSetAlpha(win .. "HeaderBG", frameless and 0.0 or (hBg.a or 0.95))
		if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
			Artemis.Theme.ApplyStripe(win .. "HeaderBG", frameless and 0.0 or 1.0, frameless and 0.0 or (hBg.a or 0.95))
		end
	end
	if DoesWindowNameExist(win .. "Accent") then
		WindowSetTintColor(win .. "Accent", wAcc.r, wAcc.g, wAcc.b)
		WindowSetAlpha(win .. "Accent", frameless and 0.0 or (wAcc.a or 0.95))
	end
	if DoesWindowNameExist(win .. "InfoText") then
		if T.IsLightTheme and not frameless then
			local sec = T.TextSecondary or { r = 68, g = 38, b = 12 }
			LabelSetTextColor(win .. "InfoText", sec.r, sec.g, sec.b)
		else
			LabelSetTextColor(win .. "InfoText", 190, 205, 225)
		end
	end

	-- Mode Toggle Button ([習得済] <=> [★カスタム] / EN: [Learned] <=> [★Custom]) — BUG-383: Unified 0.71x baseline + BUG-364 ui_sym_star icon
	local modeBtn = win .. "ModeBtn"
	if DoesWindowNameExist(modeBtn) and Artemis and Artemis.UI then
		local loc          = Artemis and Artemis.Locale
		local isEn         = (loc and loc.IsEnglish and loc.IsEnglish()) == true
		local isCustom     = (not SkillsTracker.ShowAllMySkills)
		local rawModeLabel = isCustom and "★カスタム" or "習得済"
		local symInfo, cleanBody = nil, rawModeLabel
		if loc and loc.PrepareWidgetText then
			symInfo, cleanBody = loc.PrepareWidgetText(rawModeLabel, false)
		end
		if not cleanBody or cleanBody == "" then
			cleanBody = isEn and (isCustom and "Custom" or "Learned") or (isCustom and "カスタム" or "習得済")
		end
		local modeTip = isEn
			and "Switch Tracker Mode\n- Left-Click: [All Learned Skills] <-> [*Custom Tracked Skills]\n- Right-Click: Tracker Options & Display Size\n- Ctrl+Wheel: Switch Size (100% / 85% / 70%)"
			or  "トラッカー表示モード切替\n・左クリック: [習得済スキルすべて] ⇔ [★カスタム登録スキルのみ]\n・右クリック: トラッカー設定・表示サイズメニュー\n・Ctrl+ホイール: 表示サイズ切替 (100% / 85% / 70%)"

		local sc       = SkillsTracker.HEADER_FONT_SCALE or 0.71
		local uiScale  = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
		local winScale = SkillsTracker.GetWindowScale()
		local useLight = (T.IsLightTheme == true) and (not frameless)
		local btnW     = 80
		local btnH     = 18

		local mBg, mBdr, mTxt
		if isCustom then
			if useLight then
				local nb = T.BtnNormalBG or btnBg
				mBg  = { r = nb.r, g = nb.g, b = nb.b, a = 0.94 }
				mBdr = { r = wAcc.r, g = wAcc.g, b = wAcc.b, a = 0.95 }
				mTxt = T.TextAccent or { r = 128, g = 76, b = 14 }
			else
				mBg  = frameless and { r = 14, g = 24, b = 36, a = 0.62 } or { r = 20, g = 32, b = 46, a = 0.90 }
				mBdr = { r = wAcc.r, g = wAcc.g, b = wAcc.b, a = frameless and 0.78 or 0.88 }
				mTxt = { r = 248, g = 224, b = 132 }
			end
		else
			if useLight then
				local nb  = T.BtnNormalBG or btnBg
				local nbr = T.BtnNormalBorder or btnBdr
				mBg  = { r = nb.r, g = nb.g, b = nb.b, a = 0.90 }
				mBdr = { r = nbr.r, g = nbr.g, b = nbr.b, a = 0.92 }
				mTxt = T.TextPrimary or { r = 46, g = 30, b = 14 }
			else
				mBg  = { r = btnBg.r, g = btnBg.g, b = btnBg.b, a = frameless and 0.52 or 0.90 }
				mBdr = { r = btnBdr.r, g = btnBdr.g, b = btnBdr.b, a = frameless and 0.68 or 0.90 }
				mTxt = { r = 210, g = 222, b = 238 }
			end
		end
		local mHovBg  = { r = hovBg.r, g = hovBg.g, b = hovBg.b, a = frameless and 0.84 or 0.96 }
		local mHovBdr = { r = 255, g = 255, b = 255, a = 0.95 }

		WindowSetDimensions(modeBtn, btnW, btnH)
		if DoesWindowNameExist(modeBtn .. "BGStripe") then
			WindowSetShowing(modeBtn .. "BGStripe", false)
		end
		if DoesWindowNameExist(modeBtn .. "BG") then
			WindowSetTintColor(modeBtn .. "BG", mBg.r, mBg.g, mBg.b)
			WindowSetAlpha(modeBtn .. "BG", mBg.a)
		end
		if DoesWindowNameExist(modeBtn .. "Border") then
			WindowSetTintColor(modeBtn .. "Border", mBdr.r, mBdr.g, mBdr.b)
			WindowSetAlpha(modeBtn .. "Border", mBdr.a)
		end

		local lbl      = modeBtn .. "Label"
		local iconElem = modeBtn .. "Icon"
		local hasIcon  = (symInfo ~= nil and symInfo.tex ~= nil and DoesWindowNameExist(iconElem))
		local wBody    = (Artemis and Artemis.W_Raw) and Artemis.W_Raw(cleanBody) or W(cleanBody)

		if DoesWindowNameExist(lbl) then
			if LabelSetTextAlign then
				LabelSetTextAlign(lbl, "left")
			end
			WindowSetDimensions(lbl, 480, 24)
			WindowSetScale(lbl, sc * uiScale * winScale)
			LabelSetTextColor(lbl, mTxt.r, mTxt.g, mTxt.b)
			LabelSetText(lbl, wBody)

			local rawW = LabelGetTextDimensions and tonumber((LabelGetTextDimensions(lbl))) or 0
			local textPxW = 0
			if rawW and rawW > 1 then
				textPxW = math.ceil(rawW * sc)
			elseif wBody and wstring and wstring.len then
				local n = wstring.len(wBody) or 0
				local units = 0
				for i = 1, n do
					local cp = wstring.byte(wBody, i) or 0
					units = units + ((cp >= 0x20 and cp <= 0x7E) and 1.0 or 1.9)
				end
				textPxW = math.ceil(units * 8.8 * sc)
			end

			local lx = 4
			if hasIcon then
				local iconSz  = 10
				local iconGap = 3
				local totalW  = iconSz + iconGap + textPxW
				local iconX   = math.max(4, math.floor((btnW - totalW) * 0.5 + 0.5))
				lx = iconX + iconSz + iconGap
				DynamicImageSetTexture(iconElem, symInfo.tex, 0, 0)
				if DynamicImageSetTextureDimensions then
					DynamicImageSetTextureDimensions(iconElem, 32, 32)
				end
				if DynamicImageSetTextureScale then
					DynamicImageSetTextureScale(iconElem, 1.0)
				end
				WindowSetDimensions(iconElem, iconSz, iconSz)
				WindowClearAnchors(iconElem)
				WindowAddAnchor(iconElem, "left", modeBtn, "left", iconX, 0)
				local tc = (loc and loc.ResolveSymbolTint) and loc.ResolveSymbolTint(symInfo, useLight, T) or mTxt
				WindowSetTintColor(iconElem, tc.r or mTxt.r, tc.g or mTxt.g, tc.b or mTxt.b)
				WindowSetAlpha(iconElem, 1.0)
				WindowSetShowing(iconElem, true)
			else
				if DoesWindowNameExist(iconElem) then
					WindowSetShowing(iconElem, false)
				end
				lx = math.max(4, math.floor((btnW - textPxW) * 0.5 + 0.5))
			end

			local availW = math.max(12, btnW - lx - 3)
			WindowClearAnchors(lbl)
			WindowAddAnchor(lbl, "topleft", modeBtn, "topleft", lx, 2)
			WindowSetDimensions(lbl, math.ceil((availW + 2) / sc), 24)
			WindowSetScale(lbl, sc * uiScale * winScale)
			if Artemis.UI.ForceLabelColor then
				Artemis.UI.ForceLabelColor(lbl, mTxt.r, mTxt.g, mTxt.b, false)
			end
			WindowSetShowing(lbl, true)
		elseif DoesWindowNameExist(iconElem) then
			WindowSetShowing(iconElem, false)
		end

		if DoesWindowNameExist(modeBtn .. "Strike") then
			WindowSetShowing(modeBtn .. "Strike", false)
		end
		Artemis.UI.Buttons[modeBtn] = {
			name            = modeBtn,
			parentWindow    = win,
			rootWindow      = win,
			style           = "default",
			align           = "left",
			fontScale       = sc,
			_autoLeadSym    = hasIcon and symInfo or nil,
			width           = btnW,
			height          = btnH,
			noStripe        = true,
			strikethrough   = false,
			hasCustomBg     = true,
			hasCustomBorder = true,
			bg              = mBg,
			border          = mBdr,
			hoverBg         = mHovBg,
			hoverBorder     = mHovBdr,
			textColor       = mTxt,
			tooltip         = modeTip,
			onClick         = function() SkillsTracker.ToggleTrackMode() end,
			onRClick        = function() SkillsTracker.Context() end,
		}
		if Artemis.UI.SetButtonStrikethrough then
			Artemis.UI.SetButtonStrikethrough(modeBtn, false)
		end
	end

	-- 3D Ghost / Text+Icon-Only Transparent Mode Toggle Button
	local ghostBtn = win .. "GhostBtn"
	if DoesWindowNameExist(ghostBtn) then
		local gBg  = frameless and { r = 20, g = 74, b = 104, a = 0.65 } or { r = btnBg.r, g = btnBg.g, b = btnBg.b, a = 0.92 }
		local gBdr = frameless and { r = 82, g = 210, b = 255, a = 0.92 } or { r = btnBdr.r, g = btnBdr.g, b = btnBdr.b, a = 0.95 }
		if DoesWindowNameExist(ghostBtn .. "Label") then
			LabelSetText(ghostBtn .. "Label", L"")
			WindowSetShowing(ghostBtn .. "Label", false)
		end
		if DoesWindowNameExist(ghostBtn .. "Icon") then
			DynamicImageSetTexture(ghostBtn .. "Icon", "ui_icon_chat_alpha", 0, 0)
			DynamicImageSetTextureDimensions(ghostBtn .. "Icon", 64, 64)
			DynamicImageSetTextureScale(ghostBtn .. "Icon", 1.0)
			WindowSetDimensions(ghostBtn .. "Icon", 15, 15)
			WindowSetShowing(ghostBtn .. "Icon", true)
		end
		if DoesWindowNameExist(ghostBtn .. "BG") then
			WindowSetTintColor(ghostBtn .. "BG", gBg.r, gBg.g, gBg.b)
			WindowSetAlpha(ghostBtn .. "BG", gBg.a)
		end
		if DoesWindowNameExist(ghostBtn .. "Border") then
			WindowSetTintColor(ghostBtn .. "Border", gBdr.r, gBdr.g, gBdr.b)
			WindowSetAlpha(ghostBtn .. "Border", gBdr.a)
		end
		if Artemis and Artemis.UI and Artemis.UI.Buttons then
			Artemis.UI.Buttons[ghostBtn] = {
				name           = ghostBtn,
				icon           = "ui_icon_chat_alpha",
				iconSize       = 15,
				iconSourceSize = 64,
				style          = "default",
				hasCustomBg    = true,
				bg             = gBg,
				border         = gBdr,
				hoverBg        = { r = hovBg.r, g = hovBg.g, b = hovBg.b, a = 0.98 },
				hoverBorder    = { r = 255, g = 255, b = 255, a = 1.0 },
				tooltip        = frameless
					and "文字＆アイコンのみ透過モード [ON]\n・左クリックで通常の背景・枠表示に戻す"
					or  "文字＆アイコンのみ透過モード [OFF]\n・左クリックで背景・枠を完全透過し、文字とアイコンのみ表示",
				onClick        = function()
					SkillsTracker.ToggleFrameless()
				end,
				onRClick       = function() SkillsTracker.Context() end,
			}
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
					if SkillsWindow then
						SkillsWindow._UserToggledTracker = true
					end
					if SkillsWindow and SkillsWindow.SkillsTrackerToggleLButtonUp then
						SkillsWindow.SkillsTrackerMode = 1
						SkillsWindow.SkillsTrackerToggleLButtonUp()
					else
						WindowSetShowing(win, false)
						if SkillsWindow and SkillsWindow.MarkTrackerOpenState then
							SkillsWindow.MarkTrackerOpenState(false, true)
						else
							SaveBool("ShowTracker", false)
						end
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

function SkillsTracker.ToggleFrameless()
	SaveBool(FRAMELESS_KEY, not SkillsTracker.IsFrameless())
	SkillsTracker.ApplyChromeVisuals()
	SkillsTracker.Update()
end

function SkillsTracker.Initialize()
	if PaperdollWindow and PaperdollWindow.EnsureSkillsRegistered then
		PaperdollWindow.EnsureSkillsRegistered()
	end
	SkillsTracker.ShowAllMySkills = LoadBool("TrackerShowAllMySkills", SkillsTracker.ShowAllMySkills)
	SkillsTracker.CurrentScale    = NormalizeWindowScale(LoadNum(SCALE_KEY, SkillsTracker.DEFAULT_SCALE))
	WindowRegisterEventHandler("SkillsTrackerWindow", WindowData.SkillDynamicData.Event, "SkillsTracker.UpdateSkill")

	if SnapUtils and SnapUtils.SnappableWindows then
		SnapUtils.SnappableWindows["SkillsTrackerWindow"] = true
	end

	WindowUtils.RestoreWindowPosition("SkillsTrackerWindow")

	if DoesWindowNameExist("SkillsTrackerWindowInfoText") then
		LabelSetText("SkillsTrackerWindowInfoText", W("★カスタム登録されたスキルがありません。\nスキル管理画面の『★』ボタンを押すか、右クリックで『習得済すべて表示』に切り替えてください。"))
		WindowSetDimensions("SkillsTrackerWindowInfoText", 360, 54)
	end

	SkillsTracker.ApplyWindowScale()
	SkillsTracker.ApplyChromeVisuals()
	SkillsTracker.Update()

	if SkillsWindow then
		SkillsWindow.SkillsTrackerMode = 1
		if SkillsWindow.UpdateSkillsTrackerToggleButtonText then
			SkillsWindow.UpdateSkillsTrackerToggleButtonText()
		end
	end
	-- Persist open state whenever SkillsTrackerWindow is created (flush only if not already saved true)
	local wasSavedOpen = (LoadBool("ShowTracker", false) == true)
	if SkillsWindow and SkillsWindow.MarkTrackerOpenState then
		SkillsWindow.MarkTrackerOpenState(true, not wasSavedOpen)
	else
		SaveBool("ShowTracker", true)
	end
	if PaperdollWindow and PaperdollWindow.RefreshSkillsWindow then
		PaperdollWindow.RefreshSkillsWindow()
	end
end

function SkillsTracker.Shutdown()
	if Interface and Interface.IsShuttingDown then return end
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

	local scaleSub, curPct = BuildScaleSubmenu()
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("★ 表示サイズ (" .. tostring(curPct) .. "%)"),
		0, 0, 2, false, scaleSub
	)

	local skillAutoOn = (SkillsWindow and SkillsWindow.IsSkillAutoLockEnabled and SkillsWindow.IsSkillAutoLockEnabled()) == true
	local activeAutoCnt = 0
	if SkillsWindow and SkillsWindow.SkillTargetVals then
		for _, v in pairs(SkillsWindow.SkillTargetVals) do
			if v then activeAutoCnt = activeAutoCnt + 1 end
		end
	end
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(skillAutoOn and "スキル自動ロック: ON ➔ OFF に切替" or "スキル自動ロック: OFF ➔ ON に切替"),
		0, "toggle_skill_autolock", 2, false
	)
	if activeAutoCnt > 0 then
		ContextMenu.CreateLuaContextMenuItemWithString(
			W(string.format("設定済みの自動ロック目標をすべて解除 (%d件)", activeAutoCnt)),
			0, "clear_all_autolocks", 2, false
		)
	end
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
		SkillsTracker.ToggleFrameless()
	elseif returnCode == "toggle_lock" then
		SaveBool(POS_LOCK_KEY, not SkillsTracker.IsPosLocked())
		SkillsTracker.ApplyChromeVisuals()
		return
	elseif returnCode == "scale_100" or returnCode == "scale_85" or returnCode == "scale_70" then
		local targetScale = tonumber(param)
		if not targetScale then
			targetScale = (returnCode == "scale_70") and 0.70 or ((returnCode == "scale_85") and 0.85 or 1.00)
		end
		SkillsTracker.SetWindowScale(targetScale)
		return
	elseif returnCode == "toggle_skill_autolock" then
		if SkillsWindow and SkillsWindow.SetSkillAutoLockEnabled then
			local cur = (SkillsWindow.IsSkillAutoLockEnabled and SkillsWindow.IsSkillAutoLockEnabled()) == true
			SkillsWindow.SetSkillAutoLockEnabled(not cur)
		end
		return
	elseif returnCode == "clear_all_autolocks" then
		if SkillsWindow and SkillsWindow.ClearAllSkillAutoLocks then
			SkillsWindow.ClearAllSkillAutoLocks()
		end
		return
	elseif returnCode == "reset_gains" then
		if SkillsWindow and SkillsWindow.ResetSessionGains then
			SkillsWindow.ResetSessionGains(true, false)
			return
		elseif SkillsWindow then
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
	local uiScale  = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local winScale = SkillsTracker.GetWindowScale()
	local lblScale = uiScale * winScale
	WindowSetDimensions(rowName, SkillsTracker.ROW_WIDTH, 20)
	if DoesWindowNameExist(rowName .. "Name") then
		WindowClearAnchors(rowName .. "Name")
		WindowAddAnchor(rowName .. "Name", "topleft", rowName, "topleft", 22, 3)
		WindowSetDimensions(rowName .. "Name", 196, 22)
		WindowSetScale(rowName .. "Name", 0.76 * lblScale)
	end
	if DoesWindowNameExist(rowName .. "Gain") then
		WindowClearAnchors(rowName .. "Gain")
		WindowAddAnchor(rowName .. "Gain", "topleft", rowName, "topleft", 146, 3)
		WindowSetDimensions(rowName .. "Gain", 64, 22)
		WindowSetScale(rowName .. "Gain", 0.72 * lblScale)
	end
	if DoesWindowNameExist(rowName .. "Value") then
		LabelSetText(rowName .. "Value", L"")
		WindowSetShowing(rowName .. "Value", false)
	end
	if DoesWindowNameExist(rowName .. "StateBtn") then
		WindowClearAnchors(rowName .. "StateBtn")
		WindowAddAnchor(rowName .. "StateBtn", "topleft", rowName, "topleft", 370, 2)
		WindowSetDimensions(rowName .. "StateBtn", 24, 16)
	end
	if DoesWindowNameExist(rowName .. "StateBtnLabel") then
		WindowClearAnchors(rowName .. "StateBtnLabel")
		WindowAddAnchor(rowName .. "StateBtnLabel", "center", rowName .. "StateBtn", "center", 0, 1)
		WindowSetDimensions(rowName .. "StateBtnLabel", 32, 21)
		WindowSetScale(rowName .. "StateBtnLabel", 0.72 * lblScale)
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
	local T         = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local frameless = SkillsTracker.IsFrameless()
	local useLight  = (T.IsLightTheme == true) and (not frameless)
	local titleCol  = useLight and (T.TextAccent or { r = 112, g = 48, b = 4 }) or { r = 255, g = 215, b = 90 }
	local titleStr  = string.format("SKILLS %5.1f / %s / %5.1f / 720.0", realPts, bonusStr, modPts)
	local uiScale   = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local winScale  = SkillsTracker.GetWindowScale()
	local hdrScale  = SkillsTracker.HEADER_FONT_SCALE or 0.71
	local titleWin  = win .. "Title"
	WindowClearAnchors(titleWin)
	WindowAddAnchor(titleWin, "topleft", win, "topleft", 6, 5)
	WindowSetDimensions(titleWin, 350, 24)
	WindowSetScale(titleWin, hdrScale * uiScale * winScale)
	LabelSetTextColor(titleWin, titleCol.r, titleCol.g, titleCol.b)
	LabelSetText(titleWin, W(titleStr))
	if Artemis and Artemis.UI and Artemis.UI.ForceLabelColor then
		Artemis.UI.ForceLabelColor(titleWin, titleCol.r, titleCol.g, titleCol.b, false)
	end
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

	local isGhost = SkillsTracker.IsFrameless()
	if DoesWindowNameExist(btn .. "BG") then
		WindowSetTintColor(btn .. "BG", bgR, bgG, bgB)
		WindowSetAlpha(btn .. "BG", isGhost and 0.0 or 0.92)
	end
	if DoesWindowNameExist(btn .. "Border") then
		WindowSetTintColor(btn .. "Border", bdR, bdG, bdB)
		WindowSetAlpha(btn .. "Border", isGhost and 0.0 or 0.95)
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

	-- Alternating Row Tint (0.0 completely transparent in Text+Icon-Only Ghost mode)
	if DoesWindowNameExist(rowName .. "RowBg") then
		if frameless then
			WindowSetAlpha(rowName .. "RowBg", 0.0)
		elseif slotIdx % 2 == 1 then
			WindowSetTintColor(rowName .. "RowBg", oddBg.r, oddBg.g, oddBg.b)
			WindowSetAlpha(rowName .. "RowBg", useLight and 0.88 or 0.62)
		else
			WindowSetTintColor(rowName .. "RowBg", evenBg.r, evenBg.g, evenBg.b)
			WindowSetAlpha(rowName .. "RowBg", useLight and 0.82 or 0.42)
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

	-- Session Gain (BUG-361: dynamic x/width per showCap so +100.0 and long skill names never truncate)
	local uiScale  = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local winScale = SkillsTracker.GetWindowScale()
	local lblScale = uiScale * winScale
	local showCap  = (SkillsWindow and SkillsWindow.SkillCapMode == 1)
	local gainTenths = (SkillsWindow and SkillsWindow.SessionGains and SkillsWindow.SessionGains[serverId]) or 0
	local hasGainText = (gainTenths ~= 0)
	if DoesWindowNameExist(rowName .. "Gain") then
		local gainX = showCap and 146 or 186
		WindowClearAnchors(rowName .. "Gain")
		WindowAddAnchor(rowName .. "Gain", "topleft", rowName, "topleft", gainX, 3)
		WindowSetDimensions(rowName .. "Gain", 64, 22)
		WindowSetScale(rowName .. "Gain", 0.72 * lblScale)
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

	-- Name (expands to full available width when Gain is empty and/or SkillCap is hidden)
	local skillAutoOn = (SkillsWindow and SkillsWindow.IsSkillAutoLockEnabled and SkillsWindow.IsSkillAutoLockEnabled()) == true
	if DoesWindowNameExist(rowName .. "Name") then
		local nameW = showCap and (hasGainText and 160 or 224) or (hasGainText and 212 or 260)
		WindowSetDimensions(rowName .. "Name", nameW, 22)
		WindowSetScale(rowName .. "Name", 0.76 * lblScale)
		local displayName = GetStringFromTid(csv.NameTid)
		if autoTarget then
			if skillAutoOn then
				displayName = displayName .. W(string.format(" [->%.1f]", autoTarget / 10.0))
			else
				displayName = displayName .. W(string.format(" [OFF %.1f]", autoTarget / 10.0))
			end
		end
		LabelSetText(rowName .. "Name", displayName)
		local nr, ng, nb = 228, 238, 252
		if autoTarget then
			if skillAutoOn then
				nr, ng, nb = 115, 230, 255
			else
				nr, ng, nb = 225, 195, 125
			end
		elseif realVal >= 1000 then
			nr, ng, nb = 255, 222, 110
		end
		if useLight and Artemis and Artemis.Theme and Artemis.Theme.AdaptRGB then
			nr, ng, nb = Artemis.Theme.AdaptRGB(nr, ng, nb)
		end
		LabelSetTextColor(rowName .. "Name", nr, ng, nb)
	end

	-- Value (4 Fixed Monospace Columns + 3 Fixed Slashes: リアル値 / 補正値 / 合計値 / 上限値)
	if DoesWindowNameExist(rowName .. "ValReal") then
		local xShift  = showCap and 0 or 44
		local colElems = {
			{ name = rowName .. "ValReal",  x = 196 + xShift, w = 50, show = true    },
			{ name = rowName .. "Slash1",   x = 229 + xShift, w = 20, show = true    },
			{ name = rowName .. "ValBonus", x = 240 + xShift, w = 50, show = true    },
			{ name = rowName .. "Slash2",   x = 273 + xShift, w = 20, show = true    },
			{ name = rowName .. "ValTotal", x = 284 + xShift, w = 50, show = true    },
			{ name = rowName .. "Slash3",   x = 317,          w = 20, show = showCap },
			{ name = rowName .. "ValCap",   x = 328,          w = 50, show = showCap },
		}
		for _, ce in ipairs(colElems) do
			if DoesWindowNameExist(ce.name) then
				WindowClearAnchors(ce.name)
				WindowAddAnchor(ce.name, "topleft", rowName, "topleft", ce.x, 3)
				WindowSetDimensions(ce.name, ce.w, 22)
				WindowSetScale(ce.name, 0.76 * lblScale)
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
	WindowSetDimensions(win, SkillsTracker.WIN_WIDTH, totalH)
	SkillsTracker.ApplyWindowScale()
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
	if DoesWindowNameExist("SkillsTrackerWindow") then
		WindowSetMoving("SkillsTrackerWindow", false)
	end
	if SystemData.DragItem.DragType == SystemData.DragItem.TYPE_NONE and DragSlotSetActionMouseClickData then
		DragSlotSetActionMouseClickData(SystemData.UserAction.TYPE_SKILL, meta.serverId, meta.iconId)
	end
end

function SkillsTracker.OnRowUseLButtonUp()
	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE then
		return
	end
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
	local slotIdx = btnName and WindowGetId(btnName)
	local meta = slotIdx and SkillsTracker.SlotMeta[slotIdx]
	local autoTarget = (meta and SkillsWindow and SkillsWindow.SkillTargetVals and SkillsWindow.SkillTargetVals[meta.csvIndex]) or nil
	local skillAutoOn = (SkillsWindow and SkillsWindow.IsSkillAutoLockEnabled and SkillsWindow.IsSkillAutoLockEnabled()) == true
	if Tooltips and Tooltips.CreateTextOnlyTooltip then
		Tooltips.CreateTextOnlyTooltip(btnName, nil)
		Tooltips.SetTooltipText(1, 1, W("スキル増減ステータスの切替"))
		Tooltips.SetTooltipColor(1, 1, 255, 215, 90)
		Tooltips.SetTooltipText(2, 1, W("・左クリック: 上昇 (UP) ➔ 下降 (DN) ➔ ロック (LK) を切替"))
		Tooltips.SetTooltipColor(2, 1, 120, 215, 255)
		Tooltips.SetTooltipText(3, 1, W("・右クリック: 自動ロック目標設定 / トラッカー操作メニュー"))
		Tooltips.SetTooltipColor(3, 1, 205, 215, 230)
		if autoTarget then
			local st = skillAutoOn and "稼働中 (ON)" or "停止中 (マスターOFF)"
			Tooltips.SetTooltipText(4, 1, W(string.format("自動ロック目標(リアル値): %.1f  [%s]", autoTarget / 10.0, st)))
			Tooltips.SetTooltipColor(4, 1, skillAutoOn and 85 or 245, skillAutoOn and 235 or 195, skillAutoOn and 255 or 110)
			Tooltips.SetTooltipText(5, 1, W("⚠ 超絶・促進スクロール / ソウルストーンで超過・急変時はロック状態を変えず通知＋目標自動解除されます"))
			Tooltips.SetTooltipColor(5, 1, 255, 195, 105)
		end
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
	local scaleSub, curPct = BuildScaleSubmenu()
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("★ 表示サイズ (" .. tostring(curPct) .. "%)"),
		0, 0, 2, false, scaleSub
	)
	local skillAutoOn = (SkillsWindow and SkillsWindow.IsSkillAutoLockEnabled and SkillsWindow.IsSkillAutoLockEnabled()) == true
	local activeAutoCnt = 0
	if SkillsWindow and SkillsWindow.SkillTargetVals then
		for _, v in pairs(SkillsWindow.SkillTargetVals) do
			if v then activeAutoCnt = activeAutoCnt + 1 end
		end
	end
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(skillAutoOn and "スキル自動ロック: ON ➔ OFF に切替" or "スキル自動ロック: OFF ➔ ON に切替"),
		0, "toggle_skill_autolock", 2, false
	)
	if activeAutoCnt > 0 then
		ContextMenu.CreateLuaContextMenuItemWithString(
			W(string.format("設定済みの自動ロック目標をすべて解除 (%d件)", activeAutoCnt)),
			0, "clear_all_autolocks", 2, false
		)
	end
	ContextMenu.CreateLuaContextMenuItemWithString(W("セッション上昇量 (+0.0) をリセット"), 0, "reset_gains", 2, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("スキル管理ウィンドウを開く"), 0, "open_skills", 2, false)
	ContextMenu.ActivateLuaContextMenu(SkillsTracker.ContextMenuCallback)
end

function SkillsTracker.ApplyTheme()
	if not DoesWindowNameExist("SkillsTrackerWindow") then return end
	SkillsTracker.ApplyChromeVisuals()
	SkillsTracker.Update()
end
