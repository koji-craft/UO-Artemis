----------------------------------------------------------------
-- Artemis Client-Driven Text & Number Input Dialog
-- File: Modules/RenameWindow.lua
--
-- Priority override for Source/RenameWindow.lua.
-- Used across SkillsWindow, ActionsWindow, ActionEditWindow,
-- MapManager (coordinate jump / custom pin), and Hotbar labels.
--
-- Key Improvements over Default UI:
-- 1. Compact 460x178 flat dark slate UI (Core/Primitives.xml).
-- 2. Resets id/min/max/maxChars cleanly on every Create() call
--    (fixes Default UI state leakage across different callers).
-- 3. Fixes Default UI's broken wstring.sub(text, 1, overflow * -1)
--    truncation bug with exact wstring.sub(text, 1, maxChars).
-- 4. Live character counter / numeric range indicator & tooltips.
----------------------------------------------------------------

RenameWindow = {}
RenameWindow.TextEntered  = nil
RenameWindow.id           = nil
RenameWindow.max          = nil
RenameWindow.min          = nil
RenameWindow.maxChars     = 200
RenameWindow.Callfunction = nil
RenameWindow.DEFAULT_MAX_CHARS = 200

local function W(str)
	if Artemis and Artemis.W then
		return Artemis.W(str)
	end
	if CustomMod and CustomMod.W then
		return CustomMod.W(str)
	end
	return StringToWString(tostring(str or ""))
end

local function ToWStringSafe(val)
	if type(val) == "wstring" then
		return val
	elseif type(val) == "string" then
		return W(val)
	elseif val ~= nil then
		return W(tostring(val))
	end
	return L""
end

local function StyleFlatButton(btnName, width, height, labelText, bgR, bgG, bgB, bdR, bdG, bdB, txR, txG, txB)
	if not btnName or not DoesWindowNameExist(btnName) then
		return
	end
	WindowSetDimensions(btnName, width, height)
	if DoesWindowNameExist(btnName .. "Border") then
		WindowSetTintColor(btnName .. "Border", bdR, bdG, bdB)
		WindowSetAlpha(btnName .. "Border", 0.98)
	end
	if DoesWindowNameExist(btnName .. "BG") then
		WindowSetTintColor(btnName .. "BG", bgR, bgG, bgB)
		WindowSetAlpha(btnName .. "BG", 0.95)
		if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
			Artemis.Theme.ApplyStripe(btnName .. "BG", 0.85, 0.95)
		end
	end
	if DoesWindowNameExist(btnName .. "Strike") then
		WindowSetShowing(btnName .. "Strike", false)
	end
	if DoesWindowNameExist(btnName .. "Label") then
		WindowSetDimensions(btnName .. "Label", math.max(10, width - 4), math.max(10, height - 4))
		LabelSetText(btnName .. "Label", W(labelText))
		LabelSetTextColor(btnName .. "Label", txR, txG, txB)
	end
end

local function ApplyWindowTheme(winName)
	if not winName or not DoesWindowNameExist(winName) then
		return
	end
	local T      = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local wBg    = T.WindowBG         or { r = 12, g = 16, b = 24, a = 0.96 }
	local wBdr   = T.WindowBorder     or { r = 64, g = 92, b = 128, a = 0.98 }
	local hBg    = T.HeaderBG         or { r = 18, g = 26, b = 40, a = 0.98 }
	local wAcc   = T.WindowAccent     or { r = 56, g = 189, b = 248 }
	local hDiv   = T.HeaderLine       or { r = 44, g = 62, b = 88 }
	local inpBg  = T.InputBG          or { r = 6,  g = 9,  b = 15 }
	local fDiv   = T.Divider          or { r = 36, g = 48, b = 68 }
	local priBg  = T.BtnPrimaryBG     or { r = 18, g = 68, b = 98 }
	local priBdr = T.BtnPrimaryBorder or { r = 56, g = 189, b = 248 }
	local btnBg  = T.BtnNormalBG      or { r = 26, g = 36, b = 52 }
	local btnBdr = T.BtnNormalBorder  or { r = 68, g = 92, b = 126 }

	if DoesWindowNameExist(winName .. "Border") then
		WindowSetTintColor(winName .. "Border", wBdr.r, wBdr.g, wBdr.b)
		WindowSetAlpha(winName .. "Border", wBdr.a or 0.98)
	end
	if DoesWindowNameExist(winName .. "BG") then
		local bgAlpha = math.max(0.90, wBg.a or 0.96)
		WindowSetTintColor(winName .. "BG", wBg.r, wBg.g, wBg.b)
		WindowSetAlpha(winName .. "BG", bgAlpha)
		if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
			Artemis.Theme.ApplyStripe(winName .. "BG", 1.0, bgAlpha)
		end
	end
	if DoesWindowNameExist(winName .. "HeaderBG") then
		WindowSetTintColor(winName .. "HeaderBG", hBg.r, hBg.g, hBg.b)
		WindowSetAlpha(winName .. "HeaderBG", 0.98)
		if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
			Artemis.Theme.ApplyStripe(winName .. "HeaderBG", 1.0, 0.98)
		end
	end
	if DoesWindowNameExist(winName .. "Accent") then
		WindowSetTintColor(winName .. "Accent", wAcc.r, wAcc.g, wAcc.b)
		WindowSetAlpha(winName .. "Accent", 1.0)
	end
	if DoesWindowNameExist(winName .. "HeaderDiv") then
		WindowSetTintColor(winName .. "HeaderDiv", hDiv.r, hDiv.g, hDiv.b)
		WindowSetAlpha(winName .. "HeaderDiv", 0.95)
	end
	if DoesWindowNameExist(winName .. "InputBorder") then
		WindowSetTintColor(winName .. "InputBorder", priBdr.r, priBdr.g, priBdr.b)
		WindowSetAlpha(winName .. "InputBorder", 0.95)
	end
	if DoesWindowNameExist(winName .. "InputBG") then
		WindowSetTintColor(winName .. "InputBG", inpBg.r, inpBg.g, inpBg.b)
		WindowSetAlpha(winName .. "InputBG", 0.98)
	end
	if DoesWindowNameExist(winName .. "FooterDiv") then
		WindowSetTintColor(winName .. "FooterDiv", fDiv.r, fDiv.g, fDiv.b)
		WindowSetAlpha(winName .. "FooterDiv", 0.90)
	end

	local isLight = (T.IsLightTheme == true)
	local priTxt  = isLight and (T.BtnTextPrimary or { r = 28, g = 10, b = 0 }) or { r = 255, g = 255, b = 255 }
	local clrTxt  = isLight and (T.BtnTextNormal  or { r = 38, g = 18, b = 4 }) or { r = 226, g = 232, b = 240 }
	local txAcc   = T.TextAccent    or (isLight and { r = 136, g = 64, b = 6 }  or { r = 125, g = 215, b = 255 })
	local txPri   = T.TextPrimary   or (isLight and { r = 38,  g = 18, b = 4 }  or { r = 230, g = 238, b = 250 })
	local txSec   = T.TextSecondary or (isLight and { r = 92,  g = 58, b = 22 } or { r = 148, g = 163, b = 184 })

	if DoesWindowNameExist(winName .. "Title") then
		LabelSetTextColor(winName .. "Title", txAcc.r, txAcc.g, txAcc.b)
	end
	if DoesWindowNameExist(winName .. "Subtitle1") then
		LabelSetTextColor(winName .. "Subtitle1", txPri.r, txPri.g, txPri.b)
	end
	if DoesWindowNameExist(winName .. "CharCount") then
		LabelSetTextColor(winName .. "CharCount", txSec.r, txSec.g, txSec.b)
	end
	if DoesWindowNameExist(winName .. "TextEntryBox") then
		if isLight then
			TextEditBoxSetTextColor(winName .. "TextEntryBox", txPri.r, txPri.g, txPri.b)
		else
			TextEditBoxSetTextColor(winName .. "TextEntryBox", 255, 255, 255)
		end
	end

	StyleFlatButton(winName .. "CloseButton",   24, 22, "X",               118, 28, 36,  235, 92, 98,   255, 235, 238)
	if Artemis and Artemis.UI and Artemis.UI.ApplyCloseButtonIcon then
		Artemis.UI.ApplyCloseButtonIcon(winName .. "CloseButton", 24, 22, "ui_icon_sysmon_close")
	end
	StyleFlatButton(winName .. "SubmitButton", 154, 26, "決定 (Enter)",    priBg.r, priBg.g, priBg.b, priBdr.r, priBdr.g, priBdr.b, priTxt.r, priTxt.g, priTxt.b)
	StyleFlatButton(winName .. "ClearButton",  112, 26, "クリア",          btnBg.r, btnBg.g, btnBg.b, btnBdr.r, btnBdr.g, btnBdr.b, clrTxt.r, clrTxt.g, clrTxt.b)
	StyleFlatButton(winName .. "CancelButton", 146, 26, "キャンセル (Esc)", 124, 30, 38,  235, 96, 102,  255, 238, 240)
end

function RenameWindow.ApplyModernStyle()
	ApplyWindowTheme("RenameWindow")
end

local function UpdateCounterLabel(currentWText)
	local winName = "RenameWindow"
	if not DoesWindowNameExist(winName .. "CharCount") then
		return
	end
	local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local isLight = (T.IsLightTheme == true)
	local secCol  = T.TextSecondary or (isLight and { r = 92, g = 58, b = 22 } or { r = 148, g = 163, b = 184 })
	local maxCol  = isLight and { r = 156, g = 64, b = 0 } or { r = 251, g = 191, b = 36 }
	local maxChars = tonumber(RenameWindow.maxChars) or RenameWindow.DEFAULT_MAX_CHARS
	local len = (type(currentWText) == "wstring" and wstring.len(currentWText)) or 0
	if RenameWindow.min ~= nil and RenameWindow.max ~= nil then
		LabelSetText(winName .. "CharCount", W(string.format("範囲: %s - %s", tostring(RenameWindow.min), tostring(RenameWindow.max))))
		LabelSetTextColor(winName .. "CharCount", secCol.r, secCol.g, secCol.b)
	else
		LabelSetText(winName .. "CharCount", W(string.format("%d / %d 文字", len, maxChars)))
		if len >= maxChars then
			LabelSetTextColor(winName .. "CharCount", maxCol.r, maxCol.g, maxCol.b)
		else
			LabelSetTextColor(winName .. "CharCount", secCol.r, secCol.g, secCol.b)
		end
	end
end

local function ShowButtonTooltip(btnName, titleStr, line1Str, line2Str)
	if not btnName or not DoesWindowNameExist(btnName) then
		return
	end
	if ItemProperties and ItemProperties.SetActiveItem and WindowData and WindowData.ItemProperties and WindowData.ItemProperties.TYPE_WSTRINGDATA then
		local itemData = {
			windowName = btnName,
			itemId     = 9913,
			itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
			binding    = L"",
			detail     = ItemProperties.DETAIL_LONG,
			title      = W(titleStr or ""),
			body       = W(line1Str or ""),
			myTarget   = W(line2Str or ""),
		}
		ItemProperties.SetActiveItem(itemData)
	end
end

local function HideButtonTooltip()
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	elseif Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
	end
end

----------------------------------------------------------------
-- Functions
----------------------------------------------------------------

function RenameWindow.Initialize()
	local winName = "RenameWindow"
	ApplyWindowTheme(winName)
	if DoesWindowNameExist(winName .. "Title") then
		LabelSetText(winName .. "Title", W("テキスト入力"))
	end
	if DoesWindowNameExist(winName .. "Subtitle1") then
		LabelSetText(winName .. "Subtitle1", L"")
	end
	if DoesWindowNameExist(winName .. "Subtitle2") then
		LabelSetText(winName .. "Subtitle2", L"")
	end
	UpdateCounterLabel(L"")
end

function RenameWindow.Create(rdata)
	if type(rdata) ~= "table" then
		return
	end
	local winName = "RenameWindow"
	if not DoesWindowNameExist(winName) then
		pcall(CreateWindow, winName, false)
	end
	if not DoesWindowNameExist(winName) then
		return
	end

	ApplyWindowTheme(winName)

	-- Reset state cleanly for this invocation (prevents cross-caller parameter leakage)
	RenameWindow.TextEntered  = nil
	RenameWindow.id           = rdata.id
	RenameWindow.max          = rdata.max
	RenameWindow.min          = rdata.min
	RenameWindow.Callfunction = rdata.callfunction

	if rdata.maxChars ~= nil and tonumber(rdata.maxChars) and tonumber(rdata.maxChars) > 0 then
		RenameWindow.maxChars = tonumber(rdata.maxChars)
	else
		RenameWindow.maxChars = RenameWindow.DEFAULT_MAX_CHARS
	end

	local titleW = ToWStringSafe(rdata.title)
	if titleW == L"" then
		titleW = GetStringFromTid(1079164)
		if not titleW or titleW == L"" then
			titleW = W("テキスト入力")
		end
	end
	if DoesWindowNameExist(winName .. "Title") then
		LabelSetText(winName .. "Title", titleW)
	end

	local T_dlg   = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local isLight = (T_dlg.IsLightTheme == true)
	local subCol  = T_dlg.TextPrimary or (isLight and { r = 38, g = 18, b = 4 } or { r = 230, g = 238, b = 250 })
	local inpBdr  = T_dlg.BtnPrimaryBorder or { r = 56, g = 189, b = 248 }

	local subW = ToWStringSafe(rdata.subtitle)
	if DoesWindowNameExist(winName .. "Subtitle1") then
		LabelSetText(winName .. "Subtitle1", subW)
		LabelSetTextColor(winName .. "Subtitle1", subCol.r, subCol.g, subCol.b)
	end

	if DoesWindowNameExist(winName .. "Subtitle2") then
		LabelSetText(winName .. "Subtitle2", L"")
	end
	if DoesWindowNameExist(winName .. "InputBorder") then
		WindowSetTintColor(winName .. "InputBorder", inpBdr.r, inpBdr.g, inpBdr.b)
	end

	local initTextW = ToWStringSafe(rdata.text)
	if wstring.len(initTextW) > RenameWindow.maxChars then
		initTextW = wstring.sub(initTextW, 1, RenameWindow.maxChars)
	end

	WindowSetShowing(winName, true)

	local editBox = winName .. "TextEntryBox"
	if DoesWindowNameExist(editBox) then
		TextEditBoxSetText(editBox, initTextW)
		if isLight then
			TextEditBoxSetTextColor(editBox, subCol.r, subCol.g, subCol.b)
		else
			TextEditBoxSetTextColor(editBox, 255, 255, 255)
		end
		WindowAssignFocus(editBox, true)
		if initTextW ~= L"" and TextEditBoxSelectAll then
			pcall(TextEditBoxSelectAll, editBox)
		end
	end

	UpdateCounterLabel(initTextW)
end

function RenameWindow.OnClear()
	local winName = "RenameWindow"
	local editBox = winName .. "TextEntryBox"
	if DoesWindowNameExist(editBox) then
		TextEditBoxSetText(editBox, L"")
		WindowAssignFocus(editBox, true)
	end
	if DoesWindowNameExist(winName .. "Subtitle2") then
		LabelSetText(winName .. "Subtitle2", L"")
	end
	if DoesWindowNameExist(winName .. "InputBorder") then
		WindowSetTintColor(winName .. "InputBorder", 56, 189, 248)
	end
	UpdateCounterLabel(L"")
end

function RenameWindow.OnKeyCancel()
	if MainMenuWindow then
		MainMenuWindow.notnow = true
	end
	RenameWindow.OnCancel()
end

function RenameWindow.OnCancel()
	HideButtonTooltip()
	if DoesWindowNameExist("RenameWindowTextEntryBox") then
		WindowAssignFocus("RenameWindowTextEntryBox", false)
	end
	if DoesWindowNameExist("RenameWindow") then
		WindowSetShowing("RenameWindow", false)
	end
end

function RenameWindow.OnSubmit()
	HideButtonTooltip()
	local winName = "RenameWindow"
	local editBox = winName .. "TextEntryBox"
	local text_entered = DoesWindowNameExist(editBox) and TextEditBoxGetText(editBox) or L""

	if text_entered ~= nil and Interface and Interface.SanitizeWStringForXml then
		text_entered = Interface.SanitizeWStringForXml(text_entered)
	end

	if text_entered ~= nil and text_entered ~= L"" then
		RenameWindow.TextEntered = text_entered
		local fn  = RenameWindow.Callfunction
		local id  = RenameWindow.id
		local max = RenameWindow.max
		local min = RenameWindow.min
		RenameWindow.OnCancel()
		if type(fn) == "function" then
			fn(id, text_entered, max, min)
		end
	else
		if DoesWindowNameExist(winName .. "InputBorder") then
			WindowSetTintColor(winName .. "InputBorder", 248, 113, 113)
		end
		if DoesWindowNameExist(winName .. "Subtitle2") then
			local errMsg = GetStringFromTid(1079165)
			if not errMsg or errMsg == L"" then
				errMsg = W("文字または数値を入力してください")
			end
			LabelSetText(winName .. "Subtitle2", errMsg)
		end
		if DoesWindowNameExist(editBox) then
			WindowAssignFocus(editBox, true)
		end
	end
end

function RenameWindow.OnTextChanged(text)
	local winName = "RenameWindow"
	local editBox = winName .. "TextEntryBox"
	local maxChars = tonumber(RenameWindow.maxChars) or RenameWindow.DEFAULT_MAX_CHARS

	if type(text) ~= "wstring" and DoesWindowNameExist(editBox) then
		text = TextEditBoxGetText(editBox) or L""
	end
	if type(text) == "wstring" and wstring.len(text) > maxChars then
		text = wstring.sub(text, 1, maxChars)
		if DoesWindowNameExist(editBox) then
			TextEditBoxSetText(editBox, text)
		end
	end

	if DoesWindowNameExist(winName .. "Subtitle2") then
		LabelSetText(winName .. "Subtitle2", L"")
	end
	if DoesWindowNameExist(winName .. "InputBorder") then
		WindowSetTintColor(winName .. "InputBorder", 56, 189, 248)
	end

	UpdateCounterLabel(text)
end

function RenameWindow.Shutdown()
	if Interface and Interface.IsShuttingDown then return end
	HideButtonTooltip()
	if DoesWindowNameExist("RenameWindow") then
		WindowSetShowing("RenameWindow", false)
	end
end

function RenameWindow.OnButtonMouseOver()
	local btn = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btn or not DoesWindowNameExist(btn) then
		return
	end
	local id = WindowGetId(btn)
	if id == 1 then
		if DoesWindowNameExist(btn .. "Border") then WindowSetTintColor(btn .. "Border", 125, 218, 255) end
		if DoesWindowNameExist(btn .. "BG") then WindowSetTintColor(btn .. "BG", 28, 96, 138) end
		ShowButtonTooltip(btn, "決定 (Enter)", "入力した内容を確定して反映します。", "[ショートカット: Enter キー]")
	elseif id == 2 then
		if DoesWindowNameExist(btn .. "Border") then WindowSetTintColor(btn .. "Border", 110, 148, 198) end
		if DoesWindowNameExist(btn .. "BG") then WindowSetTintColor(btn .. "BG", 42, 58, 84) end
		ShowButtonTooltip(btn, "入力欄をクリア", "現在入力されている文字をすべて消去します。", "[左クリックで消去]")
	elseif id == 3 or id == 4 then
		if DoesWindowNameExist(btn .. "Border") then WindowSetTintColor(btn .. "Border", 248, 113, 113) end
		if DoesWindowNameExist(btn .. "BG") then WindowSetTintColor(btn .. "BG", 88, 34, 46) end
		ShowButtonTooltip(btn, "キャンセル (Esc)", "入力を中止してウィンドウを閉じます。", "[ショートカット: Esc キー / 右クリック]")
	end
end

function RenameWindow.OnButtonMouseOverEnd()
	HideButtonTooltip()
	local btn = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btn or not DoesWindowNameExist(btn) then
		return
	end
	local id = WindowGetId(btn)
	if id == 1 then
		if DoesWindowNameExist(btn .. "Border") then WindowSetTintColor(btn .. "Border", 56, 189, 248) end
		if DoesWindowNameExist(btn .. "BG") then WindowSetTintColor(btn .. "BG", 18, 68, 98) end
	elseif id == 2 then
		if DoesWindowNameExist(btn .. "Border") then WindowSetTintColor(btn .. "Border", 68, 92, 126) end
		if DoesWindowNameExist(btn .. "BG") then WindowSetTintColor(btn .. "BG", 26, 36, 52) end
	elseif id == 3 then
		if DoesWindowNameExist(btn .. "Border") then WindowSetTintColor(btn .. "Border", 136, 68, 78) end
		if DoesWindowNameExist(btn .. "BG") then WindowSetTintColor(btn .. "BG", 54, 24, 32) end
	elseif id == 4 then
		if DoesWindowNameExist(btn .. "Border") then WindowSetTintColor(btn .. "Border", 118, 56, 68) end
		if DoesWindowNameExist(btn .. "BG") then WindowSetTintColor(btn .. "BG", 46, 22, 30) end
	end
end
