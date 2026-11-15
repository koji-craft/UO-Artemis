----------------------------------------------------------------
-- Artemis Server-Driven Single-Line Text Entry Dialog
-- File: Source/Generic/SingleLineTextEntry.lua
--
-- Replaces the legacy Default UI SingleLineTextEntry (GumpID 686)
-- used for Runebook/Runic Atlas renaming, Rune marking, Pet/Vendor
-- renaming, House signs, Engraving tools, etc.
--
-- Key Improvements over Default UI:
-- 1. Compact 460x178 flat dark slate UI (Core/Primitives.xml).
-- 2. Fixes Default UI's Shutdown nil-crash (theText:len() on nil)
--    and OnCancel string/wstring type mismatch.
-- 3. Non-destructive ASCII check (does not wipe typed text on error).
-- 4. Live character counter ("0 / 200 文字") & button tooltips.
-- 5. Keeps Runebook / Runic Atlas open while typing and refreshes
--    immediately on submit/cancel.
----------------------------------------------------------------

SingleLineTextEntry = SingleLineTextEntry or {}
SingleLineTextEntry_GumpData = SingleLineTextEntry_GumpData or {}
SingleLineTextEntry.Instances = SingleLineTextEntry.Instances or {}
SingleLineTextEntry.ActiveWindowName = SingleLineTextEntry.ActiveWindowName or nil
SingleLineTextEntry.DEFAULT_MAX_CHARS = 200

local function W(str)
	if Artemis and Artemis.W then
		return Artemis.W(str)
	end
	if CustomMod and CustomMod.W then
		return CustomMod.W(str)
	end
	return StringToWString(tostring(str or ""))
end

local function DecodePromptWString(wstr)
	if not wstr or type(wstr) ~= "wstring" then
		return L""
	end
	if GenericGump and GenericGump.DecodeUtf8WString then
		local fixed = GenericGump.DecodeUtf8WString(wstr)
		if fixed then
			return fixed
		end
	end
	return wstr
end

local function SafeToNumber(val, defaultVal)
	if type(val) == "number" then
		return val
	end
	local n = tonumber(val)
	if n ~= nil then
		return n
	end
	if type(val) == "wstring" and WStringToString then
		n = tonumber(WStringToString(val))
		if n ~= nil then
			return n
		end
	end
	return defaultVal
end

local function ExtendRunebookRefreshTimer(extraSec)
	if not Artemis or not Artemis.RunebookManager then
		return
	end
	local now = (Interface and Interface.TimeSinceLogin) or 0
	local targetTime = now + (tonumber(extraSec) or 3.0)
	local rb = Artemis.RunebookManager.RunebookState
	if rb and DoesWindowNameExist(rb.winName) and WindowGetShowing(rb.winName) then
		rb.expectRefreshUntil = math.max(rb.expectRefreshUntil or 0, targetTime)
	end
	local at = Artemis.RunebookManager.AtlasState
	if at and DoesWindowNameExist(at.winName) and WindowGetShowing(at.winName) then
		at.expectRefreshUntil = math.max(at.expectRefreshUntil or 0, targetTime)
	end
end

local function NotifyRunebookTextEntryOpened(senderObjId, gumpObjId)
	ExtendRunebookRefreshTimer(20.0)
	if Artemis and Artemis.RunebookManager and Artemis.RunebookManager.OnTextEntryOpened then
		pcall(Artemis.RunebookManager.OnTextEntryOpened, senderObjId, gumpObjId)
	end
end

local function NotifyRunebookTextEntryClosed(senderObjId, gumpObjId, wasSubmitted)
	ExtendRunebookRefreshTimer(5.0)
	if Artemis and Artemis.RunebookManager and Artemis.RunebookManager.OnTextEntryClosed then
		pcall(Artemis.RunebookManager.OnTextEntryClosed, senderObjId, gumpObjId, wasSubmitted)
	end
end

function SingleLineTextEntry.IsAnyOpen()
	if not SingleLineTextEntry.Instances then
		return false
	end
	for winName, _ in pairs(SingleLineTextEntry.Instances) do
		if winName and DoesWindowNameExist(winName) and WindowGetShowing(winName) then
			return true
		end
	end
	return false
end

local function ResolveDialogWindow()
	local active = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name or nil
	if active and active ~= "" then
		if SingleLineTextEntry.Instances[active] then
			return active
		end
		for winName, _ in pairs(SingleLineTextEntry.Instances) do
			if string.find(active, winName, 1, true) == 1 then
				return winName
			end
		end
		if WindowUtils and WindowUtils.GetActiveDialog then
			local dlg = WindowUtils.GetActiveDialog()
			if dlg and SingleLineTextEntry.Instances[dlg] then
				return dlg
			end
		end
	end
	if SingleLineTextEntry.ActiveWindowName and DoesWindowNameExist(SingleLineTextEntry.ActiveWindowName) then
		return SingleLineTextEntry.ActiveWindowName
	end
	for winName, _ in pairs(SingleLineTextEntry.Instances) do
		if DoesWindowNameExist(winName) then
			return winName
		end
	end
	return nil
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
	StyleFlatButton(winName .. "SubmitButton", 154, 26, "決定 (Enter)",    priBg.r, priBg.g, priBg.b, priBdr.r, priBdr.g, priBdr.b, priTxt.r, priTxt.g, priTxt.b)
	StyleFlatButton(winName .. "ClearButton",  112, 26, "クリア",          btnBg.r, btnBg.g, btnBg.b, btnBdr.r, btnBdr.g, btnBdr.b, clrTxt.r, clrTxt.g, clrTxt.b)
	StyleFlatButton(winName .. "CancelButton", 146, 26, "キャンセル (Esc)", 124, 30, 38,  235, 96, 102,  255, 238, 240)
end

function SingleLineTextEntry.ApplyModernStyle()
	if SingleLineTextEntry.Instances then
		for winName, _ in pairs(SingleLineTextEntry.Instances) do
			ApplyWindowTheme(winName)
		end
	end
	if DoesWindowNameExist("SingleLineTextEntry") then
		ApplyWindowTheme("SingleLineTextEntry")
	end
end

local function UpdateCharCountLabel(winName, currentWText, maxChars)
	if not winName or not DoesWindowNameExist(winName .. "CharCount") then
		return
	end
	local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local isLight = (T.IsLightTheme == true)
	local secCol  = T.TextSecondary or (isLight and { r = 92, g = 58, b = 22 } or { r = 148, g = 163, b = 184 })
	local maxCol  = isLight and { r = 156, g = 64, b = 0 } or { r = 251, g = 191, b = 36 }
	maxChars = tonumber(maxChars) or SingleLineTextEntry.DEFAULT_MAX_CHARS
	local len = (type(currentWText) == "wstring" and wstring.len(currentWText)) or 0
	LabelSetText(winName .. "CharCount", W(string.format("%d / %d 文字", len, maxChars)))
	if len >= maxChars then
		LabelSetTextColor(winName .. "CharCount", maxCol.r, maxCol.g, maxCol.b)
	else
		LabelSetTextColor(winName .. "CharCount", secCol.r, secCol.g, secCol.b)
	end
end

local function ShowButtonTooltip(btnName, titleStr, line1Str, line2Str)
	if not btnName or not DoesWindowNameExist(btnName) then
		return
	end
	if ItemProperties and ItemProperties.SetActiveItem and WindowData and WindowData.ItemProperties and WindowData.ItemProperties.TYPE_WSTRINGDATA then
		local itemData = {
			windowName = btnName,
			itemId     = 9912,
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
-- Lifecycle & Event Handlers
----------------------------------------------------------------

function SingleLineTextEntry.Initialize()
	local gumpData = {}
	UO_GenericGump.retrieveWindowData(gumpData)
	local stringData = UO_GenericGump.retreiveWindowDataStrings(gumpData) or {}

	local winName = gumpData.windowName
	if not winName or winName == "" then
		return
	end

	-- Keep global reference updated for legacy callers
	SingleLineTextEntry_GumpData = gumpData

	-- Close any stale previous SingleLineTextEntry instance so dialogs never stack
	for prevWin, _ in pairs(SingleLineTextEntry.Instances) do
		if prevWin ~= winName then
			SingleLineTextEntry.Instances[prevWin] = nil
			if DoesWindowNameExist(prevWin) then
				WindowSetShowing(prevWin, false)
				pcall(GGManager.destroyWindow, prevWin)
			end
		end
	end

	local entryData = {
		SenderObjId = SafeToNumber(stringData[2], 0),
		UserObjId   = SafeToNumber(stringData[3], 0),
		TextEntryId = SafeToNumber(stringData[4], 0),
		MessageTid  = SafeToNumber(stringData[5], 0),
		IsUnicode   = SafeToNumber(stringData[6], 1),
	}

	SingleLineTextEntry.Instances[winName] = {
		windowName    = winName,
		gumpData      = gumpData,
		data          = entryData,
		broadcastSent = false,
		maxChars      = SingleLineTextEntry.DEFAULT_MAX_CHARS,
	}
	SingleLineTextEntry.ActiveWindowName = winName
	SingleLineTextEntry.broadcastHasBeenSent = false

	Interface = Interface or {}
	Interface.OnCloseCallBack = Interface.OnCloseCallBack or {}
	Interface.OnCloseCallBack[winName] = SingleLineTextEntry.UserClosedGump

	WindowSetShowing(winName, true)
	ApplyWindowTheme(winName)

	-- Header Title ("テキスト入力")
	local titleW = GetStringFromTid(1079164)
	if not titleW or titleW == L"" then
		titleW = W("テキスト入力")
	end
	if DoesWindowNameExist(winName .. "Title") then
		LabelSetText(winName .. "Title", DecodePromptWString(titleW))
	end

	-- Prompt Subtitle
	local promptW = L""
	if gumpData.localizedData and gumpData.localizedData[1] and gumpData.localizedData[1] ~= L"" then
		promptW = DecodePromptWString(gumpData.localizedData[1])
	elseif entryData.MessageTid and entryData.MessageTid > 0 then
		promptW = DecodePromptWString(GetStringFromTid(entryData.MessageTid))
	end
	if promptW == L"" then
		promptW = W("テキストを入力してください:")
	end
	local T_dlg   = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local isLight = (T_dlg.IsLightTheme == true)
	local subCol  = T_dlg.TextPrimary or (isLight and { r = 38, g = 18, b = 4 } or { r = 230, g = 238, b = 250 })
	if DoesWindowNameExist(winName .. "Subtitle1") then
		LabelSetText(winName .. "Subtitle1", promptW)
		LabelSetTextColor(winName .. "Subtitle1", subCol.r, subCol.g, subCol.b)
	end
	if DoesWindowNameExist(winName .. "Subtitle2") then
		LabelSetText(winName .. "Subtitle2", L"")
	end

	if DoesWindowNameExist(winName .. "TextEntryBox") then
		TextEditBoxSetText(winName .. "TextEntryBox", L"")
		if isLight then
			TextEditBoxSetTextColor(winName .. "TextEntryBox", subCol.r, subCol.g, subCol.b)
		else
			TextEditBoxSetTextColor(winName .. "TextEntryBox", 255, 255, 255)
		end
		WindowAssignFocus(winName .. "TextEntryBox", true)
	end

	UpdateCharCountLabel(winName, L"", SingleLineTextEntry.DEFAULT_MAX_CHARS)

	GGManager.registerWindow(winName, gumpData)
	NotifyRunebookTextEntryOpened(entryData.SenderObjId, gumpData and gumpData.objectID)
end

function SingleLineTextEntry.CheckForUnicodeChars(text_entered)
	if type(text_entered) ~= "wstring" then
		return true
	end
	local len = wstring.len(text_entered) or 0
	for i = 1, len do
		local cp = wstring.byte(text_entered, i)
		if cp and cp > 0x7F then
			return false
		end
	end
	return true
end

function SingleLineTextEntry.OnTextChanged(text)
	local winName = ResolveDialogWindow()
	if not winName then
		return
	end
	local inst = SingleLineTextEntry.Instances[winName]
	local maxChars = (inst and inst.maxChars) or SingleLineTextEntry.DEFAULT_MAX_CHARS
	local editBox = winName .. "TextEntryBox"

	if type(text) ~= "wstring" and DoesWindowNameExist(editBox) then
		text = TextEditBoxGetText(editBox) or L""
	end
	if type(text) == "wstring" and wstring.len(text) > maxChars then
		text = wstring.sub(text, 1, maxChars)
		if DoesWindowNameExist(editBox) then
			TextEditBoxSetText(editBox, text)
		end
	end

	-- Clear validation error border/message on edit
	if DoesWindowNameExist(winName .. "Subtitle2") then
		LabelSetText(winName .. "Subtitle2", L"")
	end
	if DoesWindowNameExist(winName .. "InputBorder") then
		WindowSetTintColor(winName .. "InputBorder", 56, 189, 248)
	end

	UpdateCharCountLabel(winName, text, maxChars)
	ExtendRunebookRefreshTimer(10.0)
end

function SingleLineTextEntry.OnSubmit()
	HideButtonTooltip()
	local winName = ResolveDialogWindow()
	if not winName then
		return
	end
	local inst = SingleLineTextEntry.Instances[winName]
	if not inst or inst.broadcastSent then
		return
	end

	local editBox = winName .. "TextEntryBox"
	local text_entered = DoesWindowNameExist(editBox) and TextEditBoxGetText(editBox) or L""
	if type(text_entered) ~= "wstring" then
		text_entered = L""
	end

	local entryData = inst.data or {}
	local gumpData  = inst.gumpData or SingleLineTextEntry_GumpData

	if entryData.IsUnicode == 1 then
		UO_GenericGump.broadcastTextEntryUReply(entryData.TextEntryId, text_entered, gumpData, 1)
		inst.broadcastSent = true
		SingleLineTextEntry.broadcastHasBeenSent = true
		NotifyRunebookTextEntryClosed(entryData.SenderObjId, gumpData and gumpData.objectID, true)
		SingleLineTextEntry.OnCloseWindow(winName)
	else
		local isValidAscii = SingleLineTextEntry.CheckForUnicodeChars(text_entered)
		if isValidAscii then
			UO_GenericGump.broadcastTextEntryReply(entryData.TextEntryId, text_entered, gumpData, 1)
			inst.broadcastSent = true
			SingleLineTextEntry.broadcastHasBeenSent = true
			NotifyRunebookTextEntryClosed(entryData.SenderObjId, gumpData and gumpData.objectID, true)
			SingleLineTextEntry.OnCloseWindow(winName)
		else
			-- Keep user's text intact so they can edit it, and show clear error highlight
			if DoesWindowNameExist(winName .. "InputBorder") then
				WindowSetTintColor(winName .. "InputBorder", 248, 113, 113)
			end
			if DoesWindowNameExist(winName .. "Subtitle2") then
				local errMsg = GetStringFromTid(1079165)
				if not errMsg or errMsg == L"" then
					errMsg = W("使用できない文字が含まれています（半角英数字のみ）")
				end
				LabelSetText(winName .. "Subtitle2", errMsg)
			end
			if DoesWindowNameExist(editBox) then
				WindowAssignFocus(editBox, true)
			end
		end
	end
end

function SingleLineTextEntry.OnClear()
	local winName = ResolveDialogWindow()
	if not winName then
		return
	end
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
	local inst = SingleLineTextEntry.Instances[winName]
	UpdateCharCountLabel(winName, L"", (inst and inst.maxChars) or SingleLineTextEntry.DEFAULT_MAX_CHARS)
end

function SingleLineTextEntry.OnCancel()
	HideButtonTooltip()
	local winName = ResolveDialogWindow()
	if not winName then
		return
	end
	local inst = SingleLineTextEntry.Instances[winName]
	if inst and not inst.broadcastSent then
		local entryData = inst.data or {}
		local gumpData  = inst.gumpData or SingleLineTextEntry_GumpData
		if entryData.IsUnicode == 1 then
			UO_GenericGump.broadcastTextEntryUReply(entryData.TextEntryId, L"", gumpData, 0)
		else
			UO_GenericGump.broadcastTextEntryReply(entryData.TextEntryId, L"", gumpData, 0)
		end
		inst.broadcastSent = true
		SingleLineTextEntry.broadcastHasBeenSent = true
		NotifyRunebookTextEntryClosed(entryData.SenderObjId, gumpData and gumpData.objectID, false)
	end
	SingleLineTextEntry.OnCloseWindow(winName)
end

function SingleLineTextEntry.UserClosedGump()
	SingleLineTextEntry.OnCancel()
end

function SingleLineTextEntry.Shutdown()
	HideButtonTooltip()
	local winName = (SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name) or SingleLineTextEntry.ActiveWindowName
	if not winName then
		return
	end
	local inst = SingleLineTextEntry.Instances[winName]
	if inst then
		if not inst.broadcastSent and inst.data and inst.data.TextEntryId ~= nil then
			local entryData = inst.data
			local gumpData  = inst.gumpData or SingleLineTextEntry_GumpData
			if entryData.IsUnicode == 1 then
				pcall(UO_GenericGump.broadcastTextEntryUReply, entryData.TextEntryId, L"", gumpData, 0)
			else
				pcall(UO_GenericGump.broadcastTextEntryReply, entryData.TextEntryId, L"", gumpData, 0)
			end
			inst.broadcastSent = true
			SingleLineTextEntry.broadcastHasBeenSent = true
			NotifyRunebookTextEntryClosed(entryData.SenderObjId, gumpData and gumpData.objectID, false)
		end
		SingleLineTextEntry.Instances[winName] = nil
	end
	if Interface and Interface.OnCloseCallBack then
		Interface.OnCloseCallBack[winName] = nil
	end
	if SingleLineTextEntry.ActiveWindowName == winName then
		SingleLineTextEntry.ActiveWindowName = nil
	end
end

function SingleLineTextEntry.OnCloseWindow(targetWin)
	local winName = targetWin or ResolveDialogWindow()
	if winName then
		SingleLineTextEntry.Instances[winName] = nil
		if SingleLineTextEntry.ActiveWindowName == winName then
			SingleLineTextEntry.ActiveWindowName = nil
		end
		if Interface and Interface.OnCloseCallBack then
			Interface.OnCloseCallBack[winName] = nil
		end
		if DoesWindowNameExist(winName) then
			WindowSetShowing(winName, false)
		end
		GGManager.destroyWindow(winName)
	end
end

function SingleLineTextEntry.OnButtonMouseOver()
	local btn = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btn or not DoesWindowNameExist(btn) then
		return
	end
	local id = WindowGetId(btn)
	if id == 1 then
		if DoesWindowNameExist(btn .. "Border") then WindowSetTintColor(btn .. "Border", 125, 218, 255) end
		if DoesWindowNameExist(btn .. "BG") then WindowSetTintColor(btn .. "BG", 28, 96, 138) end
		ShowButtonTooltip(btn, "決定 (Enter)", "入力したテキストを確定してサーバーへ送信します。", "[ショートカット: Enter キー]")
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

function SingleLineTextEntry.OnButtonMouseOverEnd()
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
