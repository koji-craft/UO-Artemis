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

local function GatherActiveChatLogWString(wndNum)
	local cw = ChatWindow
	if not cw or not cw.Windows then return L"" end
	local wnd = cw.Windows[wndNum] or cw.Windows[1]
	if not wnd then return L"" end

	-- Sync any brand-new log entries before collecting
	if type(cw.SyncLogEntries) == "function" then
		pcall(cw.SyncLogEntries)
	end

	local lines = {}
	local showTS = (wnd.showTimestamp == true)
	local tab = (type(wnd.Tabs) == "table") and (wnd.Tabs[wnd.activeTab or 1] or wnd.Tabs[1]) or nil
	local canFilter = (tab ~= nil and tab.tabWindow ~= nil and type(LogDisplayGetFilterState) == "function")
	local maxCollect = 150

	-- Primary path: collect from ChatWindow.LogEntries using the active tab's channel filter (chronological)
	local entries = cw.LogEntries
	if type(entries) == "table" and #entries > 0 then
		local matched = {}
		for i = #entries, 1, -1 do
			local e = entries[i]
			if e and e.text and e.text ~= L"" then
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

	-- Fallback path: read live visible row labels sorted by y position
	if #lines == 0 and type(wnd.visibleSlots) == "table" then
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

	if #lines == 0 then
		return W(IsEn() and "(No log lines in the active tab)" or "（現在のタブに表示中のログがありません）")
	end

	-- Keep the most recent lines within MAX_CHARS so the latest messages are never truncated
	local nlW = L"\n"
	local acc = {}
	local totalLen = 0
	local limit = CC.MAX_CHARS or 8000
	for i = #lines, 1, -1 do
		local ln = lines[i]
		local lnLen = (wstring and wstring.len and wstring.len(ln)) or 0
		if totalLen + lnLen + 1 > limit and #acc > 0 then
			break
		end
		table.insert(acc, 1, ln)
		totalLen = totalLen + lnLen + 1
	end

	local out = acc[1] or L""
	for i = 2, #acc do
		out = out .. nlW .. acc[i]
	end
	return out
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
			if DoesWindowNameExist(eb .. "Input") then
				TextEditBoxSetTextColor(eb .. "Input", txtCol.r, txtCol.g, txtCol.b)
			end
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
	c.editWrap = ebName
	c.editInput = ebName .. "Input"

	c.lblHint = UI.CreateLabel(win, win .. "Hint", {
		x         = 10,
		y         = 268,
		width     = 440,
		height    = 18,
		text      = en
			and "Drag any text with mouse -> press Ctrl+C to copy -> ESC to close"
			or "マウスで文字をドラッグ選択 ➔ Ctrl+C でコピー ➔ ESC で閉じる",
		fontScale = 0.78,
		color     = { r = 175, g = 200, b = 224 },
	})

	CC.Built = true
	CC.ApplyTheme()
	return true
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
		WindowSetDimensions(c.lblHint, math.max(200, w - 20), 18)
		WindowClearAnchors(c.lblHint)
		WindowAddAnchor(c.lblHint, "bottomleft", win, "bottomleft", 10, -4)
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
	local inp = CC.Ctrls and CC.Ctrls.editInput
	if not inp or not DoesWindowNameExist(inp) then return end
	local logW = GatherActiveChatLogWString(CC.TargetWndNum or 1)
	TextEditBoxSetText(inp, logW)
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
