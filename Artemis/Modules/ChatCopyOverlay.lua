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

CC.WIN_NAME       = "ArtemisChatCopyWindow"
CC.MAX_UTF8_BYTES = 3500
CC.MAX_CHARS      = 3500
CC.Initialized    = false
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

-- BUG-545 / BUG-546: Repair UTF-8 mojibake (if available) and strip C0/C1 control chars
-- (U+0000..0008, U+000B..001F, U+007F..009F) that cause UOSA <EditBox> to truncate text mid-string.
function CC.SanitizeLogLineW(lineW)
	if not lineW or lineW == L"" then return L"" end
	if type(lineW) ~= "wstring" then
		lineW = W(lineW)
	end
	if Artemis and Artemis.RepairUtf8MojibakeW then
		local okR, rep = pcall(Artemis.RepairUtf8MojibakeW, lineW)
		if okR and type(rep) == "wstring" and rep ~= L"" then
			lineW = rep
		end
	end
	if not (wstring and wstring.len and wstring.byte and wstring.sub) then
		return lineW
	end
	local n = wstring.len(lineW)
	if n <= 0 then return L"" end

	-- Fast zero-allocation scan: return immediately if no control chars exist
	local hasBad = false
	for i = 1, n do
		local cp = wstring.byte(lineW, i) or 0
		if (cp <= 0x08) or (cp >= 0x0B and cp <= 0x1F) or (cp >= 0x7F and cp <= 0x9F) then
			hasBad = true
			break
		end
	end
	if not hasBad then
		return lineW
	end

	local out = L""
	local segStart = 1
	for i = 1, n do
		local cp = wstring.byte(lineW, i) or 0
		if (cp <= 0x08) or (cp >= 0x0B and cp <= 0x1F) or (cp >= 0x7F and cp <= 0x9F) then
			if i > segStart then
				out = out .. wstring.sub(lineW, segStart, i - 1)
			end
			segStart = i + 1
		end
	end
	if segStart <= n then
		out = out .. wstring.sub(lineW, segStart, n)
	end
	return out
end

function CC.EstimateUtf8ByteLen(lineW)
	if not lineW or lineW == L"" then return 0 end
	if Artemis and Artemis.S then
		local okS, resS = pcall(Artemis.S, lineW)
		if okS and type(resS) == "string" then
			return #resS
		end
	end
	local n = (wstring and wstring.len and wstring.len(lineW)) or 0
	return n * 3
end

local function JoinLinesAndRows(accLines, editW)
	if not accLines or #accLines == 0 then
		return L"", 1
	end
	local nlW = L"\n"
	local out = accLines[1] or L""
	local totalRows = EstimateLineVisualRows(out, editW)
	for i = 2, #accLines do
		local ln = accLines[i] or L""
		out = out .. nlW .. ln
		totalRows = totalRows + EstimateLineVisualRows(ln, editW)
	end
	return out, math.max(1, totalRows)
end

-- BUG-525 / BUG-545: Trim lines from newest -> oldest to stay within BOTH MAX_UTF8_BYTES & MAX_CHARS
function CC.PrepareScrollableLogText(lines, editW, maxBytes, maxChars)
	if not lines or #lines == 0 then
		local emptyW = W(IsEn() and "(No log lines in the active tab)" or "（現在のタブに表示中のログがありません）")
		return emptyW, 1, { emptyW }
	end

	local limBytes = tonumber(maxBytes) or CC.MAX_UTF8_BYTES or 3500
	local limChars = tonumber(maxChars) or CC.MAX_CHARS or 3500
	local acc = {}
	local totalBytes = 0
	local totalChars = 0

	for i = #lines, 1, -1 do
		local ln = CC.SanitizeLogLineW(lines[i])
		if ln ~= L"" then
			local bLen = CC.EstimateUtf8ByteLen(ln)
			local cLen = (wstring and wstring.len and wstring.len(ln)) or 0
			if #acc > 0 and ((totalBytes + bLen + 1 > limBytes) or (totalChars + cLen + 1 > limChars)) then
				break
			end
			table.insert(acc, 1, ln)
			totalBytes = totalBytes + bLen + 1
			totalChars = totalChars + cLen + 1
		end
	end

	if #acc == 0 then
		local emptyW = W(IsEn() and "(No log lines in the active tab)" or "（現在のタブに表示中のログがありません）")
		return emptyW, 1, { emptyW }
	end

	local outW, totalRows = JoinLinesAndRows(acc, editW)
	return outW, totalRows, acc
end

-- BUG-545: Verify actual TextEditBox acceptance via TextEditBoxGetText readback;
-- if UOSA.exe silently truncates below our byte estimate, drop oldest lines until 100% fits intact.
function CC.SetEditBoxWithAutoFit(inp, accLines, editW)
	local count = (type(accLines) == "table") and #accLines or 0
	if count == 0 then
		local emptyW = L""
		TextEditBoxSetText(inp, emptyW)
		return emptyW, 1, {}
	end

	local function sliceFrom(startIdx)
		local sub = {}
		for i = startIdx, count do
			sub[#sub + 1] = accLines[i]
		end
		return sub
	end

	local function isTruncated(expectedW, gotW)
		if type(gotW) ~= "wstring" or not (wstring and wstring.len) then
			return false
		end
		local expLen = wstring.len(expectedW)
		local gotLen = wstring.len(gotW)
		if gotLen < expLen then
			return true
		end
		if expLen >= 4 and wstring.sub then
			if wstring.sub(gotW, gotLen - 3, gotLen) ~= wstring.sub(expectedW, expLen - 3, expLen) then
				return true
			end
		end
		return false
	end

	local curAcc = accLines
	local logW, totalRows = JoinLinesAndRows(curAcc, editW)
	TextEditBoxSetText(inp, logW)

	local gotW = (TextEditBoxGetText and TextEditBoxGetText(inp)) or nil
	if not isTruncated(logW, gotW) then
		return logW, totalRows, curAcc
	end

	-- Binary search smallest startIdx in [2..count] that fits without truncation (max 8 iterations, <1ms)
	if count > 1 then
		local lo = 2
		local hi = count
		local bestStart = count
		for _ = 1, 8 do
			if lo > hi then break end
			local mid = math.floor((lo + hi) * 0.5)
			local candAcc = sliceFrom(mid)
			local candW = JoinLinesAndRows(candAcc, editW)
			TextEditBoxSetText(inp, candW)
			local candGot = (TextEditBoxGetText and TextEditBoxGetText(inp)) or nil
			if not isTruncated(candW, candGot) then
				bestStart = mid
				hi = mid - 1
			else
				lo = mid + 1
			end
		end
		curAcc = sliceFrom(bestStart)
		logW, totalRows = JoinLinesAndRows(curAcc, editW)
		TextEditBoxSetText(inp, logW)
		gotW = (TextEditBoxGetText and TextEditBoxGetText(inp)) or nil
	end

	-- Edge guard: even the single newest line alone exceeded EditBox limit -> keep its newest tail safely
	if #curAcc == 1 and isTruncated(logW, gotW) and type(gotW) == "wstring" and wstring and wstring.len and wstring.sub then
		local expLen = wstring.len(logW)
		local gotLen = wstring.len(gotW)
		if gotLen > 0 and gotLen < expLen then
			local trimmed = wstring.sub(logW, expLen - gotLen + 1, expLen)
			curAcc = { trimmed }
			logW, totalRows = JoinLinesAndRows(curAcc, editW)
			TextEditBoxSetText(inp, logW)
		end
	end

	return logW, totalRows, curAcc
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
	local _, _, accLines = CC.PrepareScrollableLogText(lines, editW)

	-- BUG-545: Set text with readback auto-fit FIRST so contentH matches 100% of accepted lines (never blank bottom)
	local _, totalRows = CC.SetEditBoxWithAutoFit(inp, accLines, editW)

	-- BUG-525: Size both EditBox & ScrollChild to finalized content height so ScrollWindow scrolls seamlessly
	local contentH = math.max(scrollH, totalRows * 13 + 20)
	WindowSetDimensions(inp, editW, contentH)
	if c.editScrollChild and DoesWindowNameExist(c.editScrollChild) then
		WindowSetDimensions(c.editScrollChild, childW, contentH)
	end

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

-- BUG-546: Non-destructive Rule-6 wrapper on ChatWindow.SyncLogEntries to auto-repair
-- UTF-8 Latin-1-widened rune/system mojibake lines (e.g. "ã. ¹ã. «...") right in ChatWindow.LogEntries.
function CC.RepairChatLogEntries(entries)
	if type(entries) ~= "table" or #entries == 0 then return false end
	local repairFn = Artemis and Artemis.RepairUtf8MojibakeW
	if type(repairFn) ~= "function" then return false end
	local changed = false
	for i = #entries, 1, -1 do
		local entry = entries[i]
		if not entry or entry._artemisUtf8Repaired then
			break
		end
		entry._artemisUtf8Repaired = true
		if entry.text and entry.text ~= L"" then
			local okR, fixed = pcall(repairFn, entry.text)
			if okR and type(fixed) == "wstring" and fixed ~= entry.text then
				entry.text   = fixed
				entry._hCache = nil
				changed = true
			end
		end
	end
	return changed
end

-- BUG-595 (Rule 6): Collapse repetitive login Holiday Gift system messages (even when interleaved
-- with a few other system lines like Global Chat / Guild Status) into a single line with (×N) / (xN).
local function IsSystemChannelFilter(filterId)
	local f = tonumber(filterId)
	if f == nil then return false end
	local clf = SystemData and SystemData.ChatLogFilters
	if clf then
		if clf.SYSTEM ~= nil and f == tonumber(clf.SYSTEM) then
			return true
		end
		if (clf.SAY ~= nil and f == tonumber(clf.SAY))
			or (clf.SHOUT ~= nil and f == tonumber(clf.SHOUT))
			or (clf.YELL ~= nil and f == tonumber(clf.YELL))
			or (clf.WHISPER ~= nil and f == tonumber(clf.WHISPER))
			or (clf.EMOTE ~= nil and f == tonumber(clf.EMOTE))
			or (clf.GESTURE ~= nil and f == tonumber(clf.GESTURE))
			or (clf.PARTY ~= nil and f == tonumber(clf.PARTY))
			or (clf.GUILD ~= nil and f == tonumber(clf.GUILD))
			or (clf.ALLIANCE ~= nil and f == tonumber(clf.ALLIANCE))
			or (clf.PRIVATE ~= nil and f == tonumber(clf.PRIVATE))
			or (clf.CUSTOM ~= nil and f == tonumber(clf.CUSTOM))
			or (clf.GLOBAL_CHAT ~= nil and f == tonumber(clf.GLOBAL_CHAT))
			or (clf.TELL_SEND ~= nil and f == tonumber(clf.TELL_SEND))
			or (clf.GM ~= nil and f == tonumber(clf.GM))
		then
			return false
		end
		if clf.SYSTEM ~= nil then
			return false
		end
	end
	return (f == 0 or f == 1)
end

local function ClassifyHolidayGiftLine(textW, filterId)
	if not textW or textW == L"" then return nil end
	if not IsSystemChannelFilter(filterId) then return nil end

	local s = ""
	if type(textW) == "wstring" then
		if Artemis and Artemis.S then
			local okS, resS = pcall(Artemis.S, textW)
			if okS and type(resS) == "string" then s = resS end
		elseif WStringToString then
			local okS, resS = pcall(WStringToString, textW)
			if okS and type(resS) == "string" then s = resS end
		end
	elseif type(textW) == "string" then
		s = textW
	end
	if s == "" then return nil end
	if string.find(s, "^%[.-%]:") then return nil end

	if string.find(s, "ホリデーギフト", 1, true) then
		if string.find(s, "受け取りました", 1, true)
			or string.find(s, "バックパックに入れ", 1, true)
			or string.find(s, "入れられました", 1, true)
			or string.find(s, "置かれました", 1, true)
		then
			return "holiday_gift_ok"
		end
		if string.find(s, "受け取れませんでした", 1, true)
			or string.find(s, "再度ログイン", 1, true)
			or string.find(s, "バックパック", 1, true)
		then
			return "holiday_gift_fail"
		end
	end

	local low = string.lower(s)
	if string.find(low, "holiday gift", 1, true) then
		if string.find(low, "could not", 1, true)
			or string.find(low, "unable", 1, true)
			or string.find(low, "not be placed", 1, true)
			or string.find(low, "log back in", 1, true)
			or string.find(low, "enough room", 1, true)
		then
			return "holiday_gift_fail"
		end
		if string.find(low, "has been placed", 1, true)
			or string.find(low, "placed in your", 1, true)
			or string.find(low, "received", 1, true)
		then
			return "holiday_gift_ok"
		end
	end

	return nil
end

local function ParseTimestampToSec(ts)
	if not ts or ts == L"" or ts == "" then return nil end
	local s = (type(ts) == "wstring")
		and ((Artemis and Artemis.S and Artemis.S(ts)) or (WStringToString and WStringToString(ts)) or "")
		or tostring(ts)
	local hh, mm, ss = string.match(s, "(%d+):(%d+):(%d+)")
	if not hh then return nil end
	return (tonumber(hh) or 0) * 3600 + (tonumber(mm) or 0) * 60 + (tonumber(ss) or 0)
end

local function IsWithinHolidayBurstWindow(tsA, tsB)
	local a = ParseTimestampToSec(tsA)
	local b = ParseTimestampToSec(tsB)
	if not a or not b then return true end
	local diff = math.abs(b - a)
	if diff > 43200 then
		diff = 86400 - diff
	end
	return diff <= 60
end

local function GetMaxClearAfterSeq()
	local maxSeq = 0
	if ChatWindow and type(ChatWindow.Windows) == "table" then
		for _, wnd in pairs(ChatWindow.Windows) do
			if wnd and type(wnd.Tabs) == "table" then
				for _, tab in ipairs(wnd.Tabs) do
					local c = tab and tonumber(tab.clearAfterSeq) or 0
					if c > maxSeq then
						maxSeq = c
					end
				end
			end
		end
	end
	return maxSeq
end

local function InvalidateChatLineCacheForSeq(targetSeq)
	if not targetSeq or not (ChatWindow and type(ChatWindow.Windows) == "table") then return end
	for _, wnd in pairs(ChatWindow.Windows) do
		if wnd and type(wnd.lineCache) == "table" then
			for slotIdx, cache in pairs(wnd.lineCache) do
				if type(cache) == "table" and cache.seq == targetSeq then
					wnd.lineCache[slotIdx] = nil
				end
			end
		end
	end
end

function CC.CollapseHolidayGiftEntries(entries)
	if type(entries) ~= "table" or #entries == 0 then return false end

	-- Find earliest unchecked entry near tail (O(k) where k = newly appended lines)
	local firstUnchecked = #entries + 1
	for i = #entries, 1, -1 do
		local e = entries[i]
		if e and e._artemisHolidayChecked then
			break
		end
		firstUnchecked = i
	end
	if firstUnchecked > #entries then
		return false
	end

	local maxClearSeq = GetMaxClearAfterSeq()
	local changed = false
	local idx = firstUnchecked

	while idx <= #entries do
		local entry = entries[idx]
		if type(entry) ~= "table" then
			idx = idx + 1
		else
			local key = ClassifyHolidayGiftLine(entry.text, entry.filterId)
			if not key then
				entry._artemisHolidayChecked = true
				idx = idx + 1
			else
				local base = nil
				local minLookback = math.max(1, idx - 30)
				for j = idx - 1, minLookback, -1 do
					local cand = entries[j]
					if cand
						and cand._artemisHolidayKey == key
						and cand.filterId == entry.filterId
						and (tonumber(cand.seq) or 0) > maxClearSeq
						and IsWithinHolidayBurstWindow(cand.ts, entry.ts)
					then
						base = cand
						break
					end
				end

				if base then
					base._artemisHolidayBaseText = base._artemisHolidayBaseText or base.text
					base._artemisHolidayCount    = (base._artemisHolidayCount or 1) + 1
					local suffix = IsEn()
						and (" (x" .. tostring(base._artemisHolidayCount) .. ")")
						or  (" (×" .. tostring(base._artemisHolidayCount) .. ")")
					base.text    = base._artemisHolidayBaseText .. W(suffix)
					base._hCache = {}
					InvalidateChatLineCacheForSeq(base.seq)
					table.remove(entries, idx)
					changed = true
				else
					entry._artemisHolidayKey      = key
					entry._artemisHolidayBaseText = entry.text
					entry._artemisHolidayCount    = 1
					entry._artemisHolidayChecked  = true
					idx = idx + 1
				end
			end
		end
	end

	return changed
end

-- BUG-612: Notify ContainerWindow when a newly arrived chat line signals bank box opening
local function ScanNewEntriesForBankSignal(entries, emitSignal)
	if type(entries) ~= "table" or #entries == 0 then return end
	for i = #entries, 1, -1 do
		local entry = entries[i]
		if not entry or entry._artemisBankSigChecked then
			break
		end
		entry._artemisBankSigChecked = true
		if emitSignal and entry.text and entry.text ~= L"" and ContainerWindow and ContainerWindow.NotifyBankOpenedSignal then
			local s = (Artemis and Artemis.S and Artemis.S(entry.text)) or (WStringToString and WStringToString(entry.text)) or ""
			if s ~= "" then
				if string.find(s, "Bank container has ", 1, true) ~= nil
					or string.find(s, "銀行の貸金庫には", 1, true) ~= nil
				then
					ContainerWindow.NotifyBankOpenedSignal(2.5)
				end
			end
		end
	end
end

function CC.InstallChatUtf8RepairHook()
	if not ChatWindow or type(ChatWindow.SyncLogEntries) ~= "function" or ChatWindow._ArtemisUtf8RepairWrapped then
		return
	end
	ChatWindow._ArtemisUtf8RepairWrapped = true
	local origSync = ChatWindow.SyncLogEntries
	ChatWindow.SyncLogEntries = function(...)
		-- BUG-573: Fast-exit before origSync when "Chat" TextLog count is unchanged and below ring rotation cap
		if not ChatWindow._DirtyLog and TextLogGetNumEntries then
			local curCnt  = tonumber(TextLogGetNumEntries("Chat")) or 0
			local lastCnt = tonumber(ChatWindow.LastTextLogCount) or 0
			if curCnt > 0 and curCnt == lastCnt and curCnt < 300 then
				return false
			end
		end
		local changed = origSync(...)
		if CC.RepairChatLogEntries(ChatWindow.LogEntries) then
			changed = true
		end
		ScanNewEntriesForBankSignal(ChatWindow.LogEntries, true)
		if CC.CollapseHolidayGiftEntries(ChatWindow.LogEntries) then
			changed = true
		end
		return changed
	end
	-- Repair mojibake & collapse holiday gift bursts already in ChatWindow.LogEntries (e.g. after /reloadui)
	local initChanged = CC.RepairChatLogEntries(ChatWindow.LogEntries)
	ScanNewEntriesForBankSignal(ChatWindow.LogEntries, false)
	if CC.CollapseHolidayGiftEntries(ChatWindow.LogEntries) then
		initChanged = true
	end
	if initChanged and type(ChatWindow.RefreshAllWindows) == "function" then
		pcall(ChatWindow.RefreshAllWindows)
	end
end

-- BUG-602 / BUG-603 (Rule 6):
-- 1) Guard ChatWindow.OnEnterChatText against UOSA.exe LegacyChat=ON per-keystroke
--    CHAT_ENTER_START re-fire + unfocus (0x52ff30..0x5300a4).
-- 2) Guard ChatWindow.OnKeyEscape against double-toggling MainMenuWindow under LegacyChat=ON
--    (UOSA.exe fires EditBox OnKeyEscape followed immediately by native ESC handler).
function CC.InstallLegacyChatEnterGuard()
	if not ChatWindow then return end
	if type(ChatWindow.OnEnterChatText) == "function" and not ChatWindow._ArtemisLegacyChatGuardWrapped then
		ChatWindow._ArtemisLegacyChatGuardWrapped = true
		local origOnEnterChatText = ChatWindow.OnEnterChatText
		ChatWindow.OnEnterChatText = function(...)
			if DoesWindowNameExist("ChatWindowContainerTextInput")
				and WindowHasFocus and WindowHasFocus("ChatWindowContainerTextInput") == true
			then
				return
			end
			local curText = L""
			if DoesWindowNameExist("ChatWindowContainerTextInput") then
				if TextEditBoxGetText then
					local okT, liveTxt = pcall(TextEditBoxGetText, "ChatWindowContainerTextInput")
					if okT and liveTxt and liveTxt ~= L"" then
						curText = liveTxt
					end
				end
				if (curText == nil or curText == L"") and ChatWindowContainerTextInput and ChatWindowContainerTextInput.Text then
					curText = ChatWindowContainerTextInput.Text
				end
			end
			if curText ~= nil and curText ~= L"" then
				if DoesWindowNameExist("ChatWindow") and not WindowGetShowing("ChatWindow") then
					WindowSetShowing("ChatWindow", true)
					if ChatWindow.Windows then
						for _, w in pairs(ChatWindow.Windows) do
							if w and w.wndName and DoesWindowNameExist(w.wndName) then
								WindowSetShowing(w.wndName, true)
							end
						end
					end
				end
				if DoesWindowNameExist("ChatWindowContainer") then
					WindowSetShowing("ChatWindowContainer", true)
				end
				if DoesWindowNameExist("ChatWindowContainerTextInput") then
					WindowSetShowing("ChatWindowContainerTextInput", true)
					WindowAssignFocus("ChatWindowContainerTextInput", true)
				end
				ChatWindow._LastInputFocus = true
				if ChatWindow.IsGlassMode and ChatWindow.IsGlassMode() and ChatWindow.UpdateWindowChrome then
					ChatWindow.UpdateWindowChrome(1)
				end
				if ChatWindow.RefreshInputBarStyle then
					ChatWindow.RefreshInputBarStyle()
				end
				return
			end
			return origOnEnterChatText(...)
		end
	end

	-- BUG-603 (Rule 6): Suppress duplicate Actions.ToggleMainMenu() from ChatWindow.OnKeyEscape when LegacyChat=ON
	if type(ChatWindow.OnKeyEscape) == "function" and not ChatWindow._ArtemisLegacyChatEscapeGuardWrapped then
		ChatWindow._ArtemisLegacyChatEscapeGuardWrapped = true
		local origOnKeyEscape = ChatWindow.OnKeyEscape
		ChatWindow.OnKeyEscape = function(...)
			local isLegacy = (SystemData and SystemData.Settings and SystemData.Settings.Interface
				and SystemData.Settings.Interface.LegacyChat == true)
			if not isLegacy then
				return origOnKeyEscape(...)
			end
			if ChatWindow._TabDrag then
				if ChatWindow.CancelTabDrag then
					ChatWindow.CancelTabDrag()
				end
				return
			end
			if ChatWindow.ResetTextBox then
				ChatWindow.ResetTextBox()
			end
			if DoesWindowNameExist("ChatWindowContainerTextInput") then
				WindowAssignFocus("ChatWindowContainerTextInput", false)
			end
			ChatWindow._LastInputFocus = false
			if ChatWindow.IsGlassMode and ChatWindow.IsGlassMode() then
				if ChatWindow.UpdateWindowChrome then
					ChatWindow.UpdateWindowChrome(1)
				end
			elseif ChatWindow.autohide then
				if ChatWindow.ApplyWindowOpacity then
					ChatWindow.ApplyWindowOpacity(1)
				end
			end
			if ChatWindow.RefreshInputBarStyle then
				ChatWindow.RefreshInputBarStyle()
			end
			-- Do NOT call Actions.ToggleMainMenu(): UOSA.exe native ESC handler runs immediately after (0x53016e)
		end
	end
end

function CC.InstallHooks()
	if CC._HooksInstalled then return true end
	if not (ChatWindow and type(ChatWindow.RefreshAllWindows) == "function") then
		return false
	end
	CC._HooksInstalled = true

	-- BUG-546: Auto-repair UTF-8 mojibake in ChatWindow.LogEntries without touching Source/ChatWindow.lua
	CC.InstallChatUtf8RepairHook()
	-- BUG-602: Guard LegacyChat=ON per-keystroke CHAT_ENTER_START from wiping existing input text
	CC.InstallLegacyChatEnterGuard()

	-- BUG-573 (Rule 6): Throttle ChatWindow.OnUpdate unlocked-position C++ polling to 4Hz (0.25s) when idle
	if type(ChatWindow.OnUpdate) == "function" and not ChatWindow._ArtemisOnUpdateThrottled then
		ChatWindow._ArtemisOnUpdateThrottled = true
		local origOnUpdate = ChatWindow.OnUpdate
		ChatWindow.OnUpdate = function(elapsedTime, ...)
			local dt = tonumber(elapsedTime) or 0.016
			local canThrottle = (ChatWindow._AnchorsReady == true)
				and (ChatWindow.windowLocked ~= true)
				and not (SnapUtils and (SnapUtils.CurWindow == "ChatWindow" or SnapUtils.CurWindow == "ChatWindow2"
					or (SnapUtils.MovingWindows and (SnapUtils.MovingWindows["ChatWindow"] or SnapUtils.MovingWindows["ChatWindow2"]))))
			if canThrottle then
				ChatWindow._PosPollAccum = (ChatWindow._PosPollAccum or 0) + dt
				if ChatWindow._PosPollAccum < 0.25 then
					ChatWindow._AnchorsReady = false
					local ok, r1 = pcall(origOnUpdate, elapsedTime, ...)
					ChatWindow._AnchorsReady = true
					if not ok then error(r1) end
					return r1
				else
					ChatWindow._PosPollAccum = 0
				end
			else
				ChatWindow._PosPollAccum = 0
			end
			return origOnUpdate(elapsedTime, ...)
		end
	end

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

----------------------------------------------------------------
-- Unit Self-Test Suite (/script Artemis.ChatCopy.RunSelfTestSuite())
----------------------------------------------------------------
function CC.RunSelfTestSuite()
	local passCnt, failCnt = 0, 0
	local fails = {}
	local function Check(cond, name)
		if cond then
			passCnt = passCnt + 1
		else
			failCnt = failCnt + 1
			fails[#fails + 1] = name
		end
	end

	-- 1. BUG-545: 200 Japanese lines (>12,000 UTF-8 bytes) trimmed newest-first within MAX_UTF8_BYTES
	local testJpW = wstring.char(0x30C6, 0x30B9, 0x30C8) -- "テスト"
	local jpBodyW = testJpW .. testJpW .. testJpW .. testJpW .. testJpW -- 15 JP chars = 45 UTF-8 bytes
	local manyLines = {}
	for i = 1, 200 do
		manyLines[i] = StringToWString(string.format("[21:%02d:%02d] ", math.floor(i / 60), i % 60))
			.. jpBodyW .. StringToWString(string.format(" #%03d latest-check", i))
	end
	local trimmedW, trimmedRows, trimmedAcc = CC.PrepareScrollableLogText(manyLines, 380)
	local trimmedBytes = CC.EstimateUtf8ByteLen(trimmedW)
	local lastLineText = trimmedAcc[#trimmedAcc]
	Check(trimmedBytes <= CC.MAX_UTF8_BYTES and #trimmedAcc < 200 and lastLineText == manyLines[200] and trimmedRows >= #trimmedAcc,
		"BUG545_NewestFirstByteCap_KeepsLatest")

	-- 2. BUG-545: Control character sanitizer removes C1 controls (U+0082..009F) without breaking normal Japanese
	local badCtrlW = L"[21:38:51] " .. StringToWString(string.char(0x82, 0x9F)) .. testJpW
	local cleanW = CC.SanitizeLogLineW(badCtrlW)
	Check(cleanW == (L"[21:38:51] " .. testJpW) and wstring.len(cleanW) < wstring.len(badCtrlW),
		"BUG545_ControlCharSanitize_StripsC1")

	-- 3. BUG-545: TextEditBoxGetText readback auto-fit recovers when engine hard-caps at 1,024 UTF-8 bytes
	local origSet = TextEditBoxSetText
	local origGet = TextEditBoxGetText
	local mockBuf = L""
	TextEditBoxSetText = function(_, txtW)
		local s = (Artemis and Artemis.S) and Artemis.S(txtW) or ""
		if #s > 1024 then
			-- Simulate C++ truncation at ~340 wchars
			local cut = math.max(1, math.floor(wstring.len(txtW) * (1024 / #s)))
			mockBuf = wstring.sub(txtW, 1, cut)
		else
			mockBuf = txtW
		end
	end
	TextEditBoxGetText = function(_)
		return mockBuf
	end

	local fitW, fitRows, fitAcc = CC.SetEditBoxWithAutoFit("MockCopyInput", trimmedAcc, 380)
	TextEditBoxSetText = origSet
	TextEditBoxGetText = origGet
	local fitBytes = CC.EstimateUtf8ByteLen(fitW)
	Check(fitBytes <= 1024 and #fitAcc >= 1 and fitAcc[#fitAcc] == manyLines[200] and fitRows < trimmedRows,
		"BUG545_EditBoxReadbackAutoFit_Recovers1024Cap")

	-- 4. BUG-546: Pure Latin-1 UTF-8 mojibake & mixed JP+mojibake repair + genuine Latin-1 preservation
	if Artemis and Artemis.RepairUtf8MojibakeW then
		-- "スカ" in raw UTF-8 bytes: E3 82 B9 E3 82 AB -> U+30B9, U+30AB
		local rawSuka  = StringToWString(string.char(0xE3, 0x82, 0xB9, 0xE3, 0x82, 0xAB))
		local expSuka  = wstring.char(0x30B9, 0x30AB)
		local runeJpW  = wstring.char(0x30EB, 0x30FC, 0x30F3) -- "ルーン"
		local repPure  = Artemis.RepairUtf8MojibakeW(rawSuka)
		Check(repPure == expSuka, "BUG546_PureMojibakeRune_Repaired")

		local mixedW   = runeJpW .. L": " .. rawSuka .. L" " .. testJpW
		local repMixed = Artemis.RepairUtf8MojibakeW(mixedW)
		Check(repMixed == (runeJpW .. L": " .. expSuka .. L" " .. testJpW), "BUG546_MixedJpAndMojibake_Repaired")

		local normalJp = runeJpW .. testJpW
		local asciiW   = L"Normal ASCII chat 123"
		local latinW   = StringToWString("Caf" .. string.char(0xE9) .. " " .. string.char(0xA9) .. " 2026")
		Check(Artemis.RepairUtf8MojibakeW(normalJp) == normalJp
			and Artemis.RepairUtf8MojibakeW(asciiW) == asciiW
			and Artemis.RepairUtf8MojibakeW(latinW) == latinW, "BUG546_ValidJpAsciiLatin1_Untouched")

		local mockEntries = {
			{ text = rawSuka, _hCache = 13 },
			{ text = normalJp, _hCache = 13 },
		}
		local didRep = CC.RepairChatLogEntries(mockEntries)
		Check(didRep == true and mockEntries[1].text == expSuka and mockEntries[1]._hCache == nil
			and mockEntries[1]._artemisUtf8Repaired == true and mockEntries[2].text == normalJp,
			"BUG546_RepairChatLogEntries_InPlace")
	end

	-- 5. BUG-595: Holiday Gift Login Spam Aggregation (JP interleaved 8+2+1 -> x9 / EN / SAY exclusion / clearAfterSeq / lineCache invalidation)
	do
		local origCW  = ChatWindow
		local sysF    = (SystemData and SystemData.ChatLogFilters and SystemData.ChatLogFilters.SYSTEM) or 1
		local sayF    = (SystemData and SystemData.ChatLogFilters and SystemData.ChatLogFilters.SAY) or 2
		local jpGiftW = W("ホリデーギフトを受け取れませんでした。生きている状態で、バックパックに十分余裕がある状態で再度ログインしてください。")
		local enGiftW = W("Your holiday gift could not be placed in your backpack. Please log back in with enough room.")
		local globalW = W("グローバルチャットはオンになっています。")
		local guildW  = W("upsilonのギルドステータスが更新されました。")

		local mockWnd1 = {
			Tabs = { { clearAfterSeq = 0 } },
			lineCache = {
				[1] = { seq = 101, y = 0 },
				[2] = { seq = 109, y = 14 },
			},
		}
		ChatWindow = { Windows = { [1] = mockWnd1 } }

		-- 5a. 8 consecutive + 2 interleaved + 1 trailing -> collapsed to 1 line (count=9) + 2 interleaved lines preserved + lineCache[1] invalidated
		local burst = {}
		local seq = 100
		for _ = 1, 8 do
			seq = seq + 1
			burst[#burst + 1] = { seq = seq, ts = L"05:30:01", filterId = sysF, text = jpGiftW, _hCache = { [300] = 28 } }
		end
		seq = seq + 1
		burst[#burst + 1] = { seq = seq, ts = L"05:30:01", filterId = sysF, text = globalW }
		seq = seq + 1
		burst[#burst + 1] = { seq = seq, ts = L"05:30:02", filterId = sysF, text = guildW }
		seq = seq + 1
		burst[#burst + 1] = { seq = seq, ts = L"05:30:02", filterId = sysF, text = jpGiftW }

		local c1 = CC.CollapseHolidayGiftEntries(burst)
		Check(c1 == true
			and #burst == 3
			and burst[1]._artemisHolidayCount == 9
			and burst[2].text == globalW
			and burst[3].text == guildW
			and mockWnd1.lineCache[1] == nil
			and mockWnd1.lineCache[2] ~= nil,
			"BUG595_JP_Interleaved_9x_And_LineCacheInvalidated")

		-- 5b. EN Holiday Gift burst collapses cleanly
		local enBurst = {
			{ seq = 201, ts = L"05:30:10", filterId = sysF, text = enGiftW },
			{ seq = 202, ts = L"05:30:10", filterId = sysF, text = enGiftW },
			{ seq = 203, ts = L"05:30:11", filterId = sysF, text = enGiftW },
		}
		local c2 = CC.CollapseHolidayGiftEntries(enBurst)
		Check(c2 == true and #enBurst == 1 and enBurst[1]._artemisHolidayCount == 3, "BUG595_EN_Collapse")

		-- 5c. Player SAY speech containing holiday gift wording is NEVER collapsed
		local sayEntries = {
			{ seq = 301, ts = L"05:30:20", filterId = sayF, text = jpGiftW },
			{ seq = 302, ts = L"05:30:21", filterId = sayF, text = jpGiftW },
		}
		local c3 = CC.CollapseHolidayGiftEntries(sayEntries)
		Check(c3 == false and #sayEntries == 2, "BUG595_PlayerSay_NeverCollapsed")

		-- 5d. clearAfterSeq boundary prevents merging into cleared older entries
		mockWnd1.Tabs[1].clearAfterSeq = 401
		local clearEntries = {
			{ seq = 401, ts = L"05:30:30", filterId = sysF, text = jpGiftW, _artemisHolidayChecked = true, _artemisHolidayKey = "holiday_gift_fail", _artemisHolidayBaseText = jpGiftW, _artemisHolidayCount = 1 },
			{ seq = 402, ts = L"05:30:31", filterId = sysF, text = jpGiftW },
		}
		local c4 = CC.CollapseHolidayGiftEntries(clearEntries)
		Check(c4 == false and #clearEntries == 2 and clearEntries[1]._artemisHolidayCount == 1 and clearEntries[2]._artemisHolidayCount == 1,
			"BUG595_ClearAfterSeqBoundary_Respected")

		ChatWindow = origCW
	end

	-- 6. BUG-602: LegacyChat=ON CHAT_ENTER_START guard preserves non-empty input text and restores focus
	do
		local origCW     = ChatWindow
		local origExist  = DoesWindowNameExist
		local origFocus  = WindowHasFocus
		local origAssign = WindowAssignFocus
		local origShow   = WindowSetShowing
		local origGetSh  = WindowGetShowing
		local origGetTxt = TextEditBoxGetText
		local origOrigCalls, focusAssigned, mockFocused = 0, 0, false
		local mockText = L""

		ChatWindow = {
			OnEnterChatText = function()
				origOrigCalls = origOrigCalls + 1
				mockText = L""
			end,
			Windows = {},
		}
		DoesWindowNameExist = function(_) return true end
		WindowHasFocus      = function(_) return mockFocused end
		WindowAssignFocus   = function(_, b) if b then focusAssigned = focusAssigned + 1 end end
		WindowSetShowing    = function(_, _) end
		WindowGetShowing    = function(_) return true end
		TextEditBoxGetText  = function(_) return mockText end

		CC.InstallLegacyChatEnterGuard()
		-- 6a. Empty input delegates to original OnEnterChatText (1st char / normal Enter)
		mockText = L""
		mockFocused = false
		ChatWindow.OnEnterChatText()
		Check(origOrigCalls == 1, "BUG602_EmptyInput_DelegatesToOrig")

		-- 6b. Non-empty input (2nd char / Enter submit under LegacyChat=ON) keeps text & restores focus without calling orig
		mockText = L"a"
		mockFocused = false
		ChatWindow.OnEnterChatText()
		Check(origOrigCalls == 1 and mockText == L"a" and focusAssigned == 1, "BUG602_NonEmptyInput_PreservesTextAndRestoresFocus")

		-- 6c. Already focused skips orig
		mockText = L""
		mockFocused = true
		ChatWindow.OnEnterChatText()
		Check(origOrigCalls == 1, "BUG602_AlreadyFocused_SkipsOrig")

		ChatWindow          = origCW
		DoesWindowNameExist = origExist
		WindowHasFocus      = origFocus
		WindowAssignFocus   = origAssign
		WindowSetShowing    = origShow
		WindowGetShowing    = origGetSh
		TextEditBoxGetText  = origGetTxt
	end

	-- 7. BUG-603: LegacyChat=ON OnKeyEscape resets input without double-toggling MainMenu
	do
		local origCW       = ChatWindow
		local origExist    = DoesWindowNameExist
		local origAssign   = WindowAssignFocus
		local origSysData  = SystemData
		local origEscCalls, resetCalls, unfocusCalls = 0, 0, 0

		ChatWindow = {
			OnKeyEscape = function()
				origEscCalls = origEscCalls + 1
			end,
			ResetTextBox = function()
				resetCalls = resetCalls + 1
			end,
			IsGlassMode = function() return false end,
			RefreshInputBarStyle = function() end,
		}
		DoesWindowNameExist = function(_) return true end
		WindowAssignFocus   = function(_, b) if b == false then unfocusCalls = unfocusCalls + 1 end end

		CC.InstallLegacyChatEnterGuard()
		-- 7a. LegacyChat=ON skips origOnKeyEscape (no ToggleMainMenu) and resets + unfocuses cleanly
		SystemData = { Settings = { Interface = { LegacyChat = true } } }
		ChatWindow.OnKeyEscape()
		Check(origEscCalls == 0 and resetCalls == 1 and unfocusCalls == 1, "BUG603_LegacyOn_NoDoubleToggle")

		-- 7b. LegacyChat=OFF delegates to original OnKeyEscape
		SystemData = { Settings = { Interface = { LegacyChat = false } } }
		ChatWindow.OnKeyEscape()
		Check(origEscCalls == 1, "BUG603_LegacyOff_DelegatesToOrig")

		ChatWindow          = origCW
		DoesWindowNameExist = origExist
		WindowAssignFocus   = origAssign
		SystemData          = origSysData
	end

	local summary = string.format("[ChatCopyOverlay SelfTest] PASS=%d FAIL=%d%s",
		passCnt, failCnt, (failCnt > 0) and (" (" .. table.concat(fails, ", ") .. ")") or "")
	if Debug and Debug.Print then Debug.Print(summary) end
	if Artemis and Artemis.Log then pcall(Artemis.Log, summary) end
	return failCnt == 0, passCnt, failCnt, fails
end

function CC.Shutdown()
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister then
		Artemis.Scheduler.Unregister("ChatCopyInit")
	end
	CC.Close()
end
