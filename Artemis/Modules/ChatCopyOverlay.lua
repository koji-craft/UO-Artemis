----------------------------------------------------------------
-- Artemis Chat Copy Overlay (Plan B: Multiline EditBox Copy Mode)
-- File: Modules/ChatCopyOverlay.lua
--
-- Features:
-- 1. Injects a compact [Copy] button cleanly next to ChatWindow's
--    timestamp button (BtnTS) on both ChatWindow & ChatWindow2 without
--    modifying UO_ChatWindow/Source/ originals (Rule 6 compliant).
-- 2. Clicking [Copy] opens a themed multiline EditBox overlay right
--    over the active chat window with the current tab's filtered log,
--    enabling exact character-level drag selection + Ctrl+C to copy
--    directly to the Windows clipboard (100% standalone, zero launcher).
-- 3. Right-clicking [Copy] opens the overlay with all text pre-selected
--    for instant 1-press Ctrl+C.
-- 4. Zero idle overhead (0.00ms): lazy-built on first open, pure event-
--    driven, and releases keyboard focus immediately on ESC / Close.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.ChatCopy = Artemis.ChatCopy or {}

local CC = Artemis.ChatCopy
ArtemisChatCopy = CC -- 1-dot global alias for XML OnKeyEscape callback

CC.WIN_NAME     = "ArtemisChatCopyWindow"
CC.MAX_CHARS    = 8000
CC.Initialized  = false
CC.Built        = false
CC.TargetWndNum = 1
CC.Ctrls        = {}
CC.HeaderBtns   = {}
CC.LastWinW     = 460
CC.LastWinH     = 290

local function IsEn()
	return (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
end

local function W(str)
	if type(str) == "wstring" then return str end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(str or ""))
	end
	return StringToWString(tostring(str or ""))
end

local function FormatEntryTimestampW(ts)
	if not ts or ts == L"" then return L"" end
	if type(ts) ~= "wstring" then
		ts = W(ts)
	end
	if ts == L"" then return L"" end
	if wstring and wstring.sub and wstring.sub(ts, 1, 1) == L"[" then
		return ts
	end
	return L"[" .. ts .. L"]"
end

-- BUG-522 / BUG-523: Estimate visual wrapped rows for a single log line inside UO_Chat_UMEGOTHIC_13pt EditBox
-- Calibrated against actual screenshots (pitch=13.0px/row, full-width~12.6px, ASCII~6.8px).
local function EstimateLineVisualRows(lineW, innerW)
	local usableW = math.max(120, (tonumber(innerW) or 360) - 8)
	local s = nil
	if Artemis and Artemis.S then
		local okS, resS = pcall(Artemis.S, lineW)
		if okS and type(resS) == "string" then
			s = resS
		end
	end
	if not s then
		local n = (wstring and wstring.len and wstring.len(lineW)) or 1
		return math.max(1, math.ceil((n * 10.5) / usableW))
	end

	local totalRows = 0
	local segStart = 1
	local sLen = #s
	while true do
		local nlPos = string.find(s, "\n", segStart, true)
		local segEnd = nlPos and (nlPos - 1) or sLen
		local pxW = 0
		local i = segStart
		while i <= segEnd do
			local b = string.byte(s, i)
			if b < 128 then
				pxW = pxW + 7.0
				i = i + 1
			elseif b < 224 then
				pxW = pxW + 13.0
				i = i + 2
			elseif b < 240 then
				pxW = pxW + 13.0
				i = i + 3
			else
				pxW = pxW + 13.0
				i = i + 4
			end
		end
		totalRows = totalRows + math.max(1, math.ceil(math.max(1, pxW) / usableW))
		if not nlPos then break end
		segStart = nlPos + 1
	end
	return math.max(1, totalRows)
end

-- BUG-522: Collect filtered log lines (respecting BUG-438 tab.clearAfterSeq) in chronological order (oldest -> newest)
local function GatherActiveChatLogLines(wndNum)
	local cw = ChatWindow
	if not cw or not cw.Windows then return {} end
	local wnd = cw.Windows[wndNum] or cw.Windows[1]
	if not wnd then return {} end

	-- Sync any brand-new log entries before collecting
	if type(cw.SyncLogEntries) == "function" then
		pcall(cw.SyncLogEntries)
	end

	local lines = {}
	local showTS = (wnd.showTimestamp == true)
	local tab = (type(wnd.Tabs) == "table") and (wnd.Tabs[wnd.activeTab or 1] or wnd.Tabs[1]) or nil
	local canFilter = (tab ~= nil and tab.tabWindow ~= nil and type(LogDisplayGetFilterState) == "function")
	local clearAfterSeq = (tab and tonumber(tab.clearAfterSeq)) or 0
	local maxCollect = 200

	-- Primary path: collect from ChatWindow.LogEntries using the active tab's channel filter & clearAfterSeq cutoff
	local entries = cw.LogEntries
	if type(entries) == "table" and #entries > 0 then
		local matched = {}
		for i = #entries, 1, -1 do
			local e = entries[i]
			if e then
				if clearAfterSeq > 0 and (tonumber(e.seq) or 0) <= clearAfterSeq then
					break
				end
				if e.text and e.text ~= L"" then
					local match = true
					if canFilter then
						local ok, visible = pcall(LogDisplayGetFilterState, tab.tabWindow, "Chat", e.filterId)
						match = (ok and visible == true)
					end
					if match then
						table.insert(matched, 1, e)
						if #matched >= maxCollect then
							break
						end
					end
				end
			end
		end
		for i = 1, #matched do
			local e = matched[i]
			local txt = e.text
			if showTS then
				local tsW = FormatEntryTimestampW(e.ts)
				if tsW ~= L"" then
					txt = tsW .. L" " .. txt
				end
			end
			lines[#lines + 1] = txt
		end
	end

	-- Fallback path: read live visible row labels sorted by y position (only when not explicitly cleared to empty)
	if #lines == 0 and clearAfterSeq <= 0 and type(wnd.visibleSlots) == "table" then
		local slots = {}
		local lc = (type(wnd.lineCache) == "table") and wnd.lineCache or {}
		for slotIdx, isVis in pairs(wnd.visibleSlots) do
			if isVis then
				local c = lc[slotIdx]
				slots[#slots + 1] = {
					idx = slotIdx,
					y   = (c and tonumber(c.y)) or 0,
				}
			end
		end
		table.sort(slots, function(a, b)
			if a.y ~= b.y then return a.y < b.y end
			return a.idx < b.idx
		end)
		local wndPrefix = wnd.wndName or ((wndNum == 2) and "ChatWindow2" or "ChatWindow")
		for i = 1, #slots do
			local rowName = wndPrefix .. "Row" .. tostring(slots[i].idx)
			local bodyLbl = rowName .. "Text"
			if DoesWindowNameExist(bodyLbl) then
				local bodyW = LabelGetText(bodyLbl) or L""
				if bodyW ~= L"" then
					local outW = bodyW
					if showTS then
						local tsLbl = rowName .. "TS"
						if DoesWindowNameExist(tsLbl) and WindowGetShowing(tsLbl) then
							local tsW = LabelGetText(tsLbl) or L""
							if tsW ~= L"" then
								outW = tsW .. L" " .. bodyW
							end
						end
					end
					lines[#lines + 1] = outW
				end
			end
		end
	end

	return lines
end

-- BUG-525: Trim lines from newest -> oldest to stay within MAX_CHARS and compute exact total visual rows for ScrollWindow
local function PrepareScrollableLogText(lines, editW)
	if not lines or #lines == 0 then
		local emptyW = W(IsEn() and "(No log lines in the active tab)" or "（現在のタブに表示中のログがありません）")
		return emptyW, 1
	end

	local maxChars = CC.MAX_CHARS or 8000
	local acc = {}
	local totalChars = 0
	local totalRows  = 0

	for i = #lines, 1, -1 do
		local ln = lines[i]
		local ch = (wstring and wstring.len and wstring.len(ln)) or 0
		if #acc > 0 and (totalChars + ch + 1 > maxChars) then
			break
		end
		table.insert(acc, 1, ln)
		totalChars = totalChars + ch + 1
		totalRows  = totalRows + EstimateLineVisualRows(ln, editW)
	end

	local nlW = L"\n"
	local out = acc[1] or L""
	for i = 2, #acc do
		out = out .. nlW .. acc[i]
	end
	return out, math.max(1, totalRows)
end

function CC.ApplyTheme()
	local T = (Artemis and Artemis.Theme and Artemis.Theme.Colors) or {}
	local bgCol   = T.InputBG      or { r = 12, g = 16, b = 24 }
	local bdrCol  = T.WindowBorder or { r = 64, g = 88, b = 120 }
	local txtCol  = T.TextPrimary  or { r = 235, g = 242, b = 250 }
	local subCol  = T.TextSecondary or { r = 168, g = 192, b = 216 }

	if CC.Built and DoesWindowNameExist(CC.WIN_NAME) then
		local eb = CC.Ctrls.editWrap
		if eb and DoesWindowNameExist(eb) then
			if DoesWindowNameExist(eb .. "Border") then
				WindowSetTintColor(eb .. "Border", bdrCol.r, bdrCol.g, bdrCol.b)
				WindowSetAlpha(eb .. "Border", 0.95)
			end
			if DoesWindowNameExist(eb .. "BG") then
				WindowSetTintColor(eb .. "BG", bgCol.r, bgCol.g, bgCol.b)
				WindowSetAlpha(eb .. "BG", 0.96)
			end
		end
		local inp = CC.Ctrls.editInput
		if inp and DoesWindowNameExist(inp) then
			TextEditBoxSetTextColor(inp, txtCol.r, txtCol.g, txtCol.b)
		end
		if CC.Ctrls.lblHint and DoesWindowNameExist(CC.Ctrls.lblHint) then
			LabelSetTextColor(CC.Ctrls.lblHint, subCol.r, subCol.g, subCol.b)
		end
	end
	if CC.StyleHeaderCopyButtons then
		CC.StyleHeaderCopyButtons()
	end
end

function CC.BuildWindow()
	if CC.Built and DoesWindowNameExist(CC.WIN_NAME) then return true end
	local UI = Artemis and Artemis.UI
	if not UI then return false end

	if DoesWindowNameExist(CC.WIN_NAME) then
		DestroyWindow(CC.WIN_NAME)
	end

	local win = CC.WIN_NAME
	UI.CreateWindow(win, {
		width      = 460,
		height     = 290,
		x          = 80,
		y          = 420,
		layer      = "overlay",
		movable    = true,
		ignoreLock = true,
		savePos    = false,
		showAccent = true,
		visible    = false,
	})

	local c = {}
	CC.Ctrls = c
	local en = IsEn()

	c.lblTitle = UI.CreateLabel(win, win .. "Title", {
		x         = 10,
		y         = 7,
		width     = 220,
		height    = 18,
		text      = en and "Chat Copy (Drag + Ctrl+C)" or "ログコピー (ドラッグ ➔ Ctrl+C)",
		fontScale = 0.84,
		color     = { r = 250, g = 216, b = 112 },
	})

	c.btnSelectAll = UI.CreateButton(win, win .. "SelectAllBtn", {
		x         = 236,
		y         = 5,
		width     = 64,
		height    = 22,
		labelY    = 3,
		noStripe  = true,
		text      = en and "All" or "全選択",
		style     = "ghost",
		fontScale = 0.80,
		tooltip   = en and "Select all text in the copy box (then press Ctrl+C)." or "表示中のログをすべて選択します（続けて Ctrl+C でコピー）。",
		onClick   = function()
			CC.SelectAllText()
		end,
	})

	c.btnRefresh = UI.CreateButton(win, win .. "RefreshBtn", {
		x         = 304,
		y         = 5,
		width     = 58,
		height    = 22,
		labelY    = 3,
		noStripe  = true,
		text      = en and "Reload" or "更新",
		style     = "ghost",
		fontScale = 0.80,
		tooltip   = en and "Reload the latest log lines from the active chat tab." or "現在のチャットタブから最新ログを再読込します。",
		onClick   = function()
			CC.ReloadLogText(false)
		end,
	})

	c.btnClose = UI.CreateButton(win, win .. "CloseBtn", {
		x         = 366,
		y         = 5,
		width     = 84,
		height    = 22,
		labelY    = 3,
		noStripe  = true,
		text      = en and "Close(ESC)" or "閉じる(ESC)",
		style     = "danger",
		fontScale = 0.80,
		tooltip   = en and "Close copy mode and release keyboard focus." or "コピーモードを閉じて通常の操作へ戻ります（ESCキーでも閉じます）。",
		onClick   = function()
			CC.Close()
		end,
	})

	local ebName = win .. "EditWrap"
	CreateWindowFromTemplate(ebName, "ArtemisChatCopyEditBoxTemplate", win)
	if DoesWindowNameExist(ebName) then
		WindowClearAnchors(ebName)
		WindowAddAnchor(ebName, "topleft", win, "topleft", 8, 32)
		WindowAddAnchor(ebName, "bottomright", win, "bottomright", -8, -24)
	end
	c.editWrap        = ebName
	c.editScroll      = ebName .. "Scroll"
	c.editScrollbar   = ebName .. "ScrollScrollbar"
	c.editScrollChild = ebName .. "ScrollScrollChild"
	c.editInput       = ebName .. "ScrollScrollChildInput"

	c.lblHint = UI.CreateLabel(win, win .. "Hint", {
		x         = 10,
		y         = 268,
		width     = 440,
		height    = 18,
		text      = en
			and "Drag any text with mouse -> press Ctrl+C to copy -> ESC to close"
			or "マウスで文字をドラッグ選択 ➔ Ctrl+C でコピー ➔ ESC で閉じる",
		fontScale = 0.78,
		wordWrap  = false,
		color     = { r = 175, g = 200, b = 224 },
	})

	CC.Built = true
	CC.ApplyTheme()
	return true
end

function CC.GetScrollMetrics()
	local w = math.max(380, tonumber(CC.LastWinW) or 460)
	local h = math.max(240, tonumber(CC.LastWinH) or 290)
	-- EditWrap: x=8..w-8 (w-16), y=32..h-24 (h-56); ScrollWindow inset 4px each side
	local scrollW = math.max(180, w - 16 - 8)
	local scrollH = math.max(100, h - 56 - 8)
	-- Reserve 12px on the right for the slim vertical scrollbar + breathing gap
	local childW  = math.max(160, scrollW - 12)
	local editW   = math.max(152, childW - 8)
	return scrollW, scrollH, childW, editW
end

function CC.LayoutToMatchChatWindow(wndNum)
	if not CC.Built or not DoesWindowNameExist(CC.WIN_NAME) then return end
	local win = CC.WIN_NAME
	local cwName = (wndNum == 2) and "ChatWindow2" or "ChatWindow"
	local w, h = 460, 290
	local ux, uy = 80, 420

	if DoesWindowNameExist(cwName) then
		local uiScale = (InterfaceCore and tonumber(InterfaceCore.scale)) or 1.0
		if uiScale <= 0 then uiScale = 1.0 end
		local sx, sy = WindowGetScreenPosition(cwName)
		local cwW, cwH = WindowGetDimensions(cwName)
		if cwW and cwH and cwW > 100 and cwH > 100 then
			w = math.max(380, math.floor(cwW + 0.5))
			h = math.max(240, math.floor(cwH + 0.5))
		end
		if sx and sy then
			ux = math.max(4, math.floor(sx / uiScale + 0.5))
			uy = math.max(4, math.floor(sy / uiScale + 0.5))
		end
	end

	CC.LastWinW = w
	CC.LastWinH = h
	WindowSetDimensions(win, w, h)
	WindowClearAnchors(win)
	WindowAddAnchor(win, "topleft", "Root", "topleft", ux, uy)

	local c = CC.Ctrls
	if c.btnClose and DoesWindowNameExist(c.btnClose) then
		WindowClearAnchors(c.btnClose)
		WindowAddAnchor(c.btnClose, "topright", win, "topright", -8, 5)
	end
	if c.btnRefresh and DoesWindowNameExist(c.btnRefresh) then
		WindowClearAnchors(c.btnRefresh)
		WindowAddAnchor(c.btnRefresh, "topright", win, "topright", -96, 5)
	end
	if c.btnSelectAll and DoesWindowNameExist(c.btnSelectAll) then
		WindowClearAnchors(c.btnSelectAll)
		WindowAddAnchor(c.btnSelectAll, "topright", win, "topright", -158, 5)
	end
	if c.lblTitle and DoesWindowNameExist(c.lblTitle) then
		WindowSetDimensions(c.lblTitle, math.max(120, w - 236), 18)
	end
	if c.lblHint and DoesWindowNameExist(c.lblHint) then
		local hintW = math.max(200, w - 20)
		WindowSetDimensions(c.lblHint, math.floor(hintW / 0.78 + 0.5), math.floor(18 / 0.78 + 0.5))
		WindowClearAnchors(c.lblHint)
		WindowAddAnchor(c.lblHint, "bottomleft", win, "bottomleft", 10, -4)
	end

	local _, scrollH, childW, editW = CC.GetScrollMetrics()
	if c.editScrollChild and DoesWindowNameExist(c.editScrollChild) then
		WindowSetDimensions(c.editScrollChild, childW, scrollH)
	end
	if c.editInput and DoesWindowNameExist(c.editInput) then
		WindowSetDimensions(c.editInput, editW, scrollH)
	end
	if c.editScroll and DoesWindowNameExist(c.editScroll) and ScrollWindowUpdateScrollRect then
		pcall(ScrollWindowUpdateScrollRect, c.editScroll)
	end
end

function CC.RefreshLocalizedChrome()
	if not CC.Built or not Artemis or not Artemis.UI then return end
	local UI = Artemis.UI
	local c  = CC.Ctrls
	local en = IsEn()
	if c.lblTitle then
		UI.SetText(c.lblTitle, en and "Chat Copy (Drag + Ctrl+C)" or "ログコピー (ドラッグ ➔ Ctrl+C)")
	end
	if c.btnSelectAll then
		UI.SetButtonStyle(c.btnSelectAll, "ghost", en and "All" or "全選択")
	end
	if c.btnRefresh then
		UI.SetButtonStyle(c.btnRefresh, "ghost", en and "Reload" or "更新")
	end
	if c.btnClose then
		UI.SetButtonStyle(c.btnClose, "danger", en and "Close(ESC)" or "閉じる(ESC)")
	end
	if c.lblHint then
		UI.SetText(c.lblHint, en
			and "Drag any text with mouse -> press Ctrl+C to copy -> ESC to close"
			or "マウスで文字をドラッグ選択 ➔ Ctrl+C でコピー ➔ ESC で閉じる")
	end
end

function CC.SelectAllText()
	local inp = CC.Ctrls and CC.Ctrls.editInput
	if inp and DoesWindowNameExist(inp) then
		WindowAssignFocus(inp, true)
		if TextEditBoxSelectAll then
			pcall(TextEditBoxSelectAll, inp)
		end
	end
end

function CC.ReloadLogText(selectAll)
	local c = CC.Ctrls
	local inp = c and c.editInput
	if not inp or not DoesWindowNameExist(inp) then return end

	local _, scrollH, childW, editW = CC.GetScrollMetrics()
	local lines = GatherActiveChatLogLines(CC.TargetWndNum or 1)
	local logW, totalRows = PrepareScrollableLogText(lines, editW)

	-- BUG-525: Size both EditBox & ScrollChild to full content height so ScrollWindow scrolls seamlessly (ProfileWindow pattern)
	local contentH = math.max(scrollH, totalRows * 13 + 20)
	WindowSetDimensions(inp, editW, contentH)
	if c.editScrollChild and DoesWindowNameExist(c.editScrollChild) then
		WindowSetDimensions(c.editScrollChild, childW, contentH)
	end

	TextEditBoxSetText(inp, logW)

	local scrollWin = c.editScroll
	local scrollbar = c.editScrollbar
	if scrollWin and DoesWindowNameExist(scrollWin) and ScrollWindowUpdateScrollRect then
		pcall(ScrollWindowUpdateScrollRect, scrollWin)
		local totalMax = (scrollbar and DoesWindowNameExist(scrollbar) and VerticalScrollbarGetMaxScrollPosition and VerticalScrollbarGetMaxScrollPosition(scrollbar)) or 0
		local pageSize = (scrollbar and DoesWindowNameExist(scrollbar) and VerticalScrollbarGetPageSize and VerticalScrollbarGetPageSize(scrollbar)) or scrollH
		local maxOff   = math.max(0, totalMax - pageSize)
		if ScrollWindowSetOffset then
			pcall(ScrollWindowSetOffset, scrollWin, maxOff)
		end
	end

	WindowAssignFocus(inp, true)
	if selectAll and TextEditBoxSelectAll then
		pcall(TextEditBoxSelectAll, inp)
	end
end

function CC.OpenForWindow(wndNum, selectAll)
	CC.TargetWndNum = tonumber(wndNum) or 1
	if not CC.BuildWindow() then return end

	-- Toggle off if already open for the same window (unless explicitly reloading with selectAll)
	if not selectAll and DoesWindowNameExist(CC.WIN_NAME) and WindowGetShowing(CC.WIN_NAME) then
		CC.Close()
		return
	end

	CC.LayoutToMatchChatWindow(CC.TargetWndNum)
	CC.RefreshLocalizedChrome()
	WindowSetShowing(CC.WIN_NAME, true)
	CC.ApplyTheme()
	CC.ReloadLogText(selectAll == true)
end

function CC.Close()
	local inp = CC.Ctrls and CC.Ctrls.editInput
	if inp and DoesWindowNameExist(inp) then
		WindowAssignFocus(inp, false)
	end
	if DoesWindowNameExist(CC.WIN_NAME) then
		WindowSetShowing(CC.WIN_NAME, false)
	end
	if CC.StyleHeaderCopyButtons then
		CC.StyleHeaderCopyButtons()
	end
end

function CC.StyleHeaderCopyButton(wndNum)
	local cwName = (wndNum == 2) and "ChatWindow2" or "ChatWindow"
	local btnName = cwName .. "ArtemisCopyBtn"
	if not DoesWindowNameExist(btnName) then return end

	local chromeVis = true
	if ChatWindow and ChatWindow.IsChromeVisible then
		chromeVis = ChatWindow.IsChromeVisible(wndNum)
	end
	WindowSetShowing(btnName, chromeVis)

	local btnBg  = { r = 22, g = 29, b = 43 }
	local btnBdr = { r = 60, g = 74, b = 98 }
	local priBg  = { r = 20, g = 40, b = 58 }
	local priBdr = { r = 56, g = 189, b = 248 }

	local isOpenForThis = DoesWindowNameExist(CC.WIN_NAME) and WindowGetShowing(CC.WIN_NAME) and (CC.TargetWndNum == wndNum)
	local bg  = isOpenForThis and priBg  or btnBg
	local bdr = isOpenForThis and priBdr or btnBdr

	WindowSetDimensions(btnName, 18, 18)
	if DoesWindowNameExist(btnName .. "Border") then
		WindowSetTintColor(btnName .. "Border", bdr.r, bdr.g, bdr.b)
		WindowSetAlpha(btnName .. "Border", isOpenForThis and 0.98 or 0.92)
	end
	if DoesWindowNameExist(btnName .. "BG") then
		WindowSetTintColor(btnName .. "BG", bg.r, bg.g, bg.b)
		WindowSetAlpha(btnName .. "BG", isOpenForThis and 0.95 or 0.92)
	end
	if DoesWindowNameExist(btnName .. "BGStripe") then
		WindowSetShowing(btnName .. "BGStripe", false)
	end
	if DoesWindowNameExist(btnName .. "Icon") then
		DynamicImageSetTexture(btnName .. "Icon", "ui_icon_chat_copy", 0, 0)
		DynamicImageSetTextureScale(btnName .. "Icon", 14 / 64.0)
		WindowSetDimensions(btnName .. "Icon", 14, 14)
		WindowSetTintColor(btnName .. "Icon", isOpenForThis and 56 or 226, isOpenForThis and 189 or 234, isOpenForThis and 248 or 246)
		WindowSetAlpha(btnName .. "Icon", isOpenForThis and 1.0 or 0.96)
		WindowSetShowing(btnName .. "Icon", true)
	end
	if DoesWindowNameExist(btnName .. "Label") then
		WindowSetShowing(btnName .. "Label", false)
	end
end

function CC.StyleHeaderCopyButtons()
	CC.StyleHeaderCopyButton(1)
	CC.StyleHeaderCopyButton(2)
end

local function GetCopyBtnWndNum(btnName)
	if type(btnName) == "string" and string.find(btnName, "ChatWindow2", 1, true) then
		return 2
	end
	return 1
end

function CC.OnCopyBtnLClick()
	local btnName = (SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name) or ""
	CC.OpenForWindow(GetCopyBtnWndNum(btnName), false)
end

function CC.OnCopyBtnRClick()
	local btnName = (SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name) or ""
	CC.OpenForWindow(GetCopyBtnWndNum(btnName), true)
end

function CC.OnCopyBtnMouseOver()
	if ChatWindow and ChatWindow.OnMouseOver then
		pcall(ChatWindow.OnMouseOver)
	end
	local btnName = (SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	             or (SystemData and SystemData.MouseOverWindow and SystemData.MouseOverWindow.name)
	if not btnName or not DoesWindowNameExist(btnName) then return end

	if ChatWindow and ChatWindow.ShowTooltip then
		ChatWindow.ShowTooltip(
			btnName,
			"ログをコピー",
			"左クリック: コピー画面を開閉（ドラッグ選択 ➔ Ctrl+C）",
			"右クリック: 全選択状態で開く（すぐ Ctrl+C でコピー可能）"
		)
	elseif Artemis and Artemis.UI and Artemis.UI.ShowTooltip then
		Artemis.UI.ShowTooltip(btnName, "ログをコピー（左クリック: 開閉 / 右クリック: 全選択で開く）")
	end
end

function CC.OnCopyBtnMouseOverEnd()
	if ChatWindow and ChatWindow.HideTooltip then
		ChatWindow.HideTooltip()
	elseif Artemis and Artemis.UI and Artemis.UI.HideTooltip then
		Artemis.UI.HideTooltip()
	end
end

function CC.EnsureHeaderButtonForWindow(wndNum)
	local cwName = (wndNum == 2) and "ChatWindow2" or "ChatWindow"
	local anchorBtn = cwName .. "BtnLock"
	if not DoesWindowNameExist(cwName) or not DoesWindowNameExist(anchorBtn) then return end

	local btnName = cwName .. "ArtemisCopyBtn"
	if not DoesWindowNameExist(btnName) then
		CreateWindowFromTemplate(btnName, "ArtemisChatHeaderBtnTemplate", cwName)
		if DoesWindowNameExist(btnName) then
			WindowSetId(btnName, 18)
			WindowRegisterCoreEventHandler(btnName, "OnLButtonUp",    "ArtemisChatCopy.OnCopyBtnLClick")
			WindowRegisterCoreEventHandler(btnName, "OnRButtonUp",    "ArtemisChatCopy.OnCopyBtnRClick")
			WindowRegisterCoreEventHandler(btnName, "OnMouseOver",    "ArtemisChatCopy.OnCopyBtnMouseOver")
			WindowRegisterCoreEventHandler(btnName, "OnMouseOverEnd", "ArtemisChatCopy.OnCopyBtnMouseOverEnd")
		end
		CC.HeaderBtns[wndNum] = btnName
	end

	if DoesWindowNameExist(btnName) then
		WindowClearAnchors(btnName)
		WindowAddAnchor(btnName, "topleft", anchorBtn, "topright", -2, 0)
		WindowSetShowing(btnName, true)
		CC.StyleHeaderCopyButton(wndNum)
	end
end

function CC.EnsureHeaderButtons()
	CC.EnsureHeaderButtonForWindow(1)
	CC.EnsureHeaderButtonForWindow(2)
end

function CC.InstallHooks()
	if CC._HooksInstalled then return true end
	if not (ChatWindow and type(ChatWindow.RefreshAllWindows) == "function") then
		return false
	end
	CC._HooksInstalled = true

	local origRefresh = ChatWindow.RefreshAllWindows
	ChatWindow.RefreshAllWindows = function(...)
		local res = origRefresh(...)
		pcall(CC.EnsureHeaderButtons)
		return res
	end

	-- BUG-521: XML template ArtemisChatHeaderBtnTemplate binds ChatWindow.OnHeaderBtnMouseOver,
	-- which takes precedence over WindowRegisterCoreEventHandler. Hook it cleanly (Rule 6 compliant).
	if type(ChatWindow.OnHeaderBtnMouseOver) == "function" then
		local origHeaderMouseOver = ChatWindow.OnHeaderBtnMouseOver
		ChatWindow.OnHeaderBtnMouseOver = function(...)
			local btnName = (SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name)
			             or (SystemData and SystemData.MouseOverWindow and SystemData.MouseOverWindow.name)
			if btnName and DoesWindowNameExist(btnName) then
				local isCopyBtn = (string.find(btnName, "ArtemisCopyBtn", 1, true) ~= nil)
				               or (WindowGetId and WindowGetId(btnName) == 18)
				if isCopyBtn then
					CC.OnCopyBtnMouseOver()
					return
				end
			end
			return origHeaderMouseOver(...)
		end
	end

	-- BUG-521: Inject "ログをコピー..." into ChatWindow right-click context menu without touching ChatWindow.lua
	if type(ChatWindow.OnOpenChatMenu) == "function" then
		local origOpenMenu = ChatWindow.OnOpenChatMenu
		ChatWindow.OnOpenChatMenu = function(...)
			if not (ContextMenu and type(ContextMenu.CreateLuaContextMenuItemWithString) == "function") then
				return origOpenMenu(...)
			end
			local origCreateItem = ContextMenu.CreateLuaContextMenuItemWithString
			local origActivate   = ContextMenu.ActivateLuaContextMenu
			local inserted       = false
			local fallbackWnd    = ChatWindow.activeWindow or 1

			ContextMenu.CreateLuaContextMenuItemWithString = function(str, flags, retCode, param, pressed, subMenu)
				if not inserted and retCode == "clear_tab_log" then
					inserted = true
					local wndIdx = tonumber(param) or ChatWindow.activeWindow or fallbackWnd
					origCreateItem(W("ログをコピー..."), 0, "artemis_copy_log", wndIdx, false)
				end
				return origCreateItem(str, flags, retCode, param, pressed, subMenu)
			end

			if type(origActivate) == "function" then
				ContextMenu.ActivateLuaContextMenu = function(cb, ...)
					if not inserted then
						inserted = true
						origCreateItem(W("ログをコピー..."), 0, "artemis_copy_log", ChatWindow.activeWindow or fallbackWnd, false)
					end
					return origActivate(cb, ...)
				end
			end

			local ok, res = pcall(origOpenMenu, ...)
			ContextMenu.CreateLuaContextMenuItemWithString = origCreateItem
			if type(origActivate) == "function" then
				ContextMenu.ActivateLuaContextMenu = origActivate
			end
			if not ok then
				error(res)
			end
			return res
		end
	end

	if type(ChatWindow.ContextMenuCallback) == "function" then
		local origMenuCb = ChatWindow.ContextMenuCallback
		ChatWindow.ContextMenuCallback = function(returnCode, param, ...)
			if returnCode == "artemis_copy_log" then
				local wndNum = tonumber(param) or ChatWindow.activeWindow or 1
				CC.OpenForWindow(wndNum, false)
				return
			end
			return origMenuCb(returnCode, param, ...)
		end
	end

	return true
end

function CC.PollUntilChatReady()
	local hooked = CC.InstallHooks()
	CC.EnsureHeaderButtons()
	if hooked and DoesWindowNameExist("ChatWindowArtemisCopyBtn") then
		if Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister then
			Artemis.Scheduler.Unregister("ChatCopyInit")
		end
	end
end

function CC.Initialize()
	if CC.Initialized then return end
	CC.Initialized = true
	if Artemis and Artemis.Theme and Artemis.Theme.RegisterListener then
		Artemis.Theme.RegisterListener("ChatCopyOverlay", CC.ApplyTheme)
	end
	CC.PollUntilChatReady()
	if not (CC._HooksInstalled and DoesWindowNameExist("ChatWindowArtemisCopyBtn")) then
		if Artemis and Artemis.Scheduler and Artemis.Scheduler.Register then
			Artemis.Scheduler.Register("ChatCopyInit", "slow", CC.PollUntilChatReady)
		end
	end
end

function CC.Shutdown()
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister then
		Artemis.Scheduler.Unregister("ChatCopyInit")
	end
	CC.Close()
end
