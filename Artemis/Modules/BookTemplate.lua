----------------------------------------------------------------
-- Artemis Plan A-1 Native 1:1 Antique BookTemplate (BUG-279, 452x312 @ 1.00, 10 Fixed Lines / Page)
-- Overrides Default UI Source/BookTemplate.lua cleanly (Source/ untouched)
-- Features:
--   - Dedicated Plan A-1 Warm Antique Parchment & Embossed Leather DDS (452x312 Native 1:1, 1.449:1)
--   - Exact 1px-flush 24x24 dynamic curled page-turn corners (zero overlap with Line 1, zero sticker floating)
--   - Exact 10 fixed lines per page matching UO Classic Client (New Book Layout, 22px pitch, symmetric vertical margin)
--   - Crisp shadowless monospace UMEGOTHIC 15pt font (UO_Chat_UMEGOTHIC_15pt_Clean, preloaded atlas, 1:1 native)
--   - Clean unlined parchment in both read & edit mode (subtle highlight strictly inside 184px on active edit line only)
--   - Classic book cover gravity (no form chrome; subtle bottom-left Out / Paste / Save links)
--   - Multi-book safe (no WindowUtils.GetActiveDialog() dependency)
--   - Preview test helper: BookTemplate.OpenPreview(true|false [, numPages])
----------------------------------------------------------------

Artemis = Artemis or {}
BookTemplate = {}

BookTemplate.LINES_PER_PAGE = 10
BookTemplate.LINE_HEIGHT    = 22
BookTemplate.LINE_GAP       = 0
BookTemplate.BOOK_SCALE     = 1.00
BookTemplate.CC_MAX_LINE_PX = 156 -- Matches CC unifont1.mul 155px line width (21 digits / ~10-11 JP chars)
BookTemplate.SA_MAX_LINE_PX = 188 -- Matches SA 190px parchment line box (~12-13 JP chars / ~25-26 ASCII)
BookTemplate.IMPORT_WIN     = "ArtemisBookImportWindow"
BookTemplate._clampingLine  = false
BookTemplate._populating    = false

BookTemplate.OpenBooks      = {} -- [bookId] -> state
BookTemplate.ByWindow       = {} -- [windowName] -> bookId
BookTemplate.bDebug         = 0

local W = function(s)
	if Artemis and Artemis.W then return Artemis.W(s) end
	return StringToWString(tostring(s or ""))
end

local function IsEN()
	return Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()
end

local INK_BODY         = { 115, 29, 21 }
local INK_TITLE        = { 20, 14, 9 }
local INK_BY           = { 44, 31, 20 }
local INK_PAGE         = { 28, 20, 12 }
local INK_COPY         = { 110, 82, 50 }
local COPY_ALPHA_IDLE  = 0.52
local COPY_ALPHA_HOVER = 0.96
local CURL_ALPHA_IDLE  = 1.00
local CURL_ALPHA_HOVER = 1.00

----------------------------------------------------------------
-- UTF-16 Safe Line Splitting (Preserves Japanese & Empty Lines)
----------------------------------------------------------------
local function SplitWStringLines(wstr)
	local out = {}
	if not wstr or wstr == L"" then
		return out
	end
	local cur = wstr
	local nl = L"\n"
	local cr = L"\r"
	local pos = 1
	local len = wstring.len(cur)
	while pos <= len and #out < BookTemplate.LINES_PER_PAGE do
		local found = wstring.find(cur, nl, pos, true)
		local seg
		if found then
			seg = wstring.sub(cur, pos, found - 1)
			pos = found + 1
		else
			seg = wstring.sub(cur, pos, len)
			pos = len + 1
		end
		-- Strip trailing \r if CRLF
		local slen = wstring.len(seg)
		if slen > 0 and wstring.sub(seg, slen, slen) == cr then
			seg = wstring.sub(seg, 1, slen - 1)
		end
		table.insert(out, seg)
	end
	return out
end

local function ResolveBookWindow(winName)
	local cur = winName
	for _ = 1, 8 do
		if not cur or cur == "" or cur == "Root" then break end
		if BookTemplate.ByWindow[cur] ~= nil then
			return cur, BookTemplate.ByWindow[cur]
		end
		cur = WindowGetParent(cur)
	end
	return nil, nil
end

local function SetColorForced(win, col, isEdit)
	if not DoesWindowNameExist(win) or not col then return end
	local r, g, b = col[1], col[2], col[3]
	if isEdit then
		TextEditBoxSetTextColor(win, r, g, b)
	else
		LabelSetTextColor(win, (r == 255) and 254 or (r + 1), g, b)
		LabelSetTextColor(win, r, g, b)
	end
end

----------------------------------------------------------------
-- Build 10 Fixed Lines Pool (Created Once Per Book Window)
----------------------------------------------------------------
local function BuildPageLines(bookWin, pageSlot, canEdit)
	local pageWin = bookWin .. "Page" .. pageSlot
	local container = pageWin .. "Lines"
	if not DoesWindowNameExist(container) then return end
	if DoesWindowNameExist(pageWin) then
		WindowSetHandleInput(pageWin, true)
	end
	if canEdit then
		WindowSetHandleInput(container, true)
	end
	local stepY = BookTemplate.LINE_HEIGHT + BookTemplate.LINE_GAP

	for lineIdx = 1, BookTemplate.LINES_PER_PAGE do
		local rowName = container .. "Row" .. lineIdx
		if not DoesWindowNameExist(rowName) then
			local tmpl = canEdit and "ArtemisBookEditLineTemplate" or "ArtemisBookReadLineTemplate"
			CreateWindowFromTemplate(rowName, tmpl, container)
			WindowClearAnchors(rowName)
			WindowAddAnchor(rowName, "topleft", container, "topleft", 0, (lineIdx - 1) * stepY)
		end

		-- Encode slot (1 or 2) and lineIdx (1..10) into window ID: slot*100 + lineIdx
		local encodedId = pageSlot * 100 + lineIdx
		WindowSetId(rowName, encodedId)

		if DoesWindowNameExist(rowName .. "BG") then
			WindowSetTintColor(rowName .. "BG", 255, 246, 224)
			WindowSetAlpha(rowName .. "BG", 0.26)
			WindowSetShowing(rowName .. "BG", false)
		end
		if DoesWindowNameExist(rowName .. "Rule") then
			WindowSetTintColor(rowName .. "Rule", 136, 98, 58)
			WindowSetAlpha(rowName .. "Rule", 0.30)
			WindowSetShowing(rowName .. "Rule", false)
		end

		if canEdit and DoesWindowNameExist(rowName .. "Edit") then
			WindowSetHandleInput(rowName, true)
			WindowSetHandleInput(rowName .. "Edit", true)
			WindowSetId(rowName .. "Edit", encodedId)
			TextEditBoxSetHandleKeyDown(rowName .. "Edit", true)
			SetColorForced(rowName .. "Edit", INK_BODY, true)
		elseif DoesWindowNameExist(rowName .. "Label") then
			SetColorForced(rowName .. "Label", INK_BODY, false)
		end
	end
end

-- BUG-278: Keep editable parchment clean; illuminate ONLY the currently focused line
local function SetActiveEditLine(bookWin, pageSlot, lineIdx)
	local bookId = bookWin and BookTemplate.ByWindow[bookWin]
	local st = bookId and BookTemplate.OpenBooks[bookId]
	if not st then return end

	if st.activeEditSlot and st.activeEditLine then
		local prevRow = bookWin .. "Page" .. st.activeEditSlot .. "LinesRow" .. st.activeEditLine
		if DoesWindowNameExist(prevRow .. "BG") then WindowSetShowing(prevRow .. "BG", false) end
		if DoesWindowNameExist(prevRow .. "Rule") then WindowSetShowing(prevRow .. "Rule", false) end
	end

	if st.canEdit and (pageSlot == 1 or pageSlot == 2) and lineIdx and lineIdx >= 1 and lineIdx <= BookTemplate.LINES_PER_PAGE then
		local rowName = bookWin .. "Page" .. pageSlot .. "LinesRow" .. lineIdx
		if DoesWindowNameExist(rowName .. "BG") then WindowSetShowing(rowName .. "BG", true) end
		if DoesWindowNameExist(rowName .. "Rule") then WindowSetShowing(rowName .. "Rule", true) end
		st.activeEditSlot = pageSlot
		st.activeEditLine = lineIdx
	else
		st.activeEditSlot = nil
		st.activeEditLine = nil
	end
end

local function ClearActiveEditLine(bookWin)
	SetActiveEditLine(bookWin, nil, nil)
end

local function SetPageLinesVisible(bookWin, pageSlot, visible)
	local container = bookWin .. "Page" .. pageSlot .. "Lines"
	if DoesWindowNameExist(container) then
		WindowSetShowing(container, visible == true)
	end
end

local function LinesEqual(a, b)
	if a == b then return true end
	if not a or not b then return false end
	local na, nb = #a, #b
	if na ~= nb then return false end
	for i = 1, na do
		if (a[i] or L"") ~= (b[i] or L"") then
			return false
		end
	end
	return true
end

local function PopulatePageLines(bookWin, pageSlot, canEdit, rawWStr)
	local container = bookWin .. "Page" .. pageSlot .. "Lines"
	if not DoesWindowNameExist(container) then return end
	local lines = SplitWStringLines(rawWStr)

	-- Build trailing-trimmed snapshot matching CollectPageLines() normalization (BUG-283)
	local lastNonEmpty = 0
	for lineIdx = 1, BookTemplate.LINES_PER_PAGE do
		if (lines[lineIdx] or L"") ~= L"" then
			lastNonEmpty = lineIdx
		end
	end
	local snap = {}
	for i = 1, lastNonEmpty do
		snap[i] = lines[i] or L""
	end

	local prevPop = BookTemplate._populating
	BookTemplate._populating = true
	for lineIdx = 1, BookTemplate.LINES_PER_PAGE do
		local rowName = container .. "Row" .. lineIdx
		local txt = lines[lineIdx] or L""
		if canEdit and DoesWindowNameExist(rowName .. "Edit") then
			TextEditBoxSetText(rowName .. "Edit", txt)
		elseif DoesWindowNameExist(rowName .. "Label") then
			LabelSetText(rowName .. "Label", txt)
		end
	end
	BookTemplate._populating = prevPop

	local bookId = BookTemplate.ByWindow[bookWin]
	local st = bookId and BookTemplate.OpenBooks[bookId]
	if st then
		st.slotLoaded[pageSlot]      = true
		st.slotDirty[pageSlot]       = false
		st.loadedSlotLines[pageSlot] = snap
		st.dirty = (st.metaDirty == true) or (st.slotDirty[1] == true) or (st.slotDirty[2] == true)
	end
end

local function CollectPageLines(bookWin, pageSlot, canEdit)
	local container = bookWin .. "Page" .. pageSlot .. "Lines"
	local rawLines = {}
	local lastNonEmpty = 0
	for lineIdx = 1, BookTemplate.LINES_PER_PAGE do
		local rowName = container .. "Row" .. lineIdx
		local txt = L""
		if canEdit and DoesWindowNameExist(rowName .. "Edit") then
			txt = TextEditBoxGetText(rowName .. "Edit") or L""
		elseif DoesWindowNameExist(rowName .. "Label") then
			txt = LabelGetText(rowName .. "Label") or L""
		end
		rawLines[lineIdx] = txt
		if txt ~= L"" then
			lastNonEmpty = lineIdx
		end
	end
	local out = {}
	for i = 1, lastNonEmpty do
		out[i] = rawLines[i]
	end
	return out
end

----------------------------------------------------------------
-- Styling & Labels
----------------------------------------------------------------
local function RefreshTitlePlaceholder(bookWin, st)
	if not bookWin or not st then return end
	local tp = bookWin .. "Page1TitlePage"
	local cap = tp .. "TitleCap"
	if not DoesWindowNameExist(cap) then return end
	if not st.canEdit then
		WindowSetShowing(cap, false)
		return
	end
	local curTitle = L""
	if DoesWindowNameExist(tp .. "EditTitle") then
		curTitle = TextEditBoxGetText(tp .. "EditTitle") or L""
	else
		curTitle = st.title or L""
	end
	local isEmpty = (curTitle == L"")
	WindowSetShowing(cap, isEmpty)
	if isEmpty then
		local en = IsEN()
		LabelSetText(cap, W(en and "Title (click to edit)" or "タイトル（クリックで編集）"))
		WindowSetAlpha(cap, 0.58)
	end
end

local function ApplyBookVisuals(bookWin, st)
	local en = IsEN()

	-- Subtle borderless footer links: Out / Paste / Save (consolidated bottom-left, clean gap before page number)
	local copyBtn = bookWin .. "Page1CopyBtn"
	if DoesWindowNameExist(copyBtn) then
		WindowSetShowing(copyBtn, true)
		WindowSetAlpha(copyBtn, COPY_ALPHA_IDLE)
		if DoesWindowNameExist(copyBtn .. "Label") then
			LabelSetText(copyBtn .. "Label", W(en and "Out" or "出力"))
			SetColorForced(copyBtn .. "Label", INK_COPY, false)
		end
	end

	-- BUG-275: Subtle borderless bulk paste link (Editable books ONLY)
	local pasteBtn = bookWin .. "Page1PasteBtn"
	if DoesWindowNameExist(pasteBtn) then
		WindowSetShowing(pasteBtn, st.canEdit == true)
		WindowSetAlpha(pasteBtn, COPY_ALPHA_IDLE)
		if DoesWindowNameExist(pasteBtn .. "Label") then
			LabelSetText(pasteBtn .. "Label", W(en and "Paste" or "貼付"))
			SetColorForced(pasteBtn .. "Label", INK_COPY, false)
		end
	end

	-- BUG-279: Subtle borderless Save link (Editable books ONLY; consolidated next to Paste)
	local saveBtn = bookWin .. "Page1SaveBtn"
	if DoesWindowNameExist(saveBtn) then
		WindowSetShowing(saveBtn, st.canEdit == true)
		WindowSetAlpha(saveBtn, COPY_ALPHA_IDLE)
		WindowClearAnchors(saveBtn)
		WindowAddAnchor(saveBtn, "bottomleft", bookWin .. "Page1", "bottomleft", en and 62 or 54, -7)
		if DoesWindowNameExist(saveBtn .. "Label") then
			LabelSetText(saveBtn .. "Label", W(en and "Save" or "保存"))
			SetColorForced(saveBtn .. "Label", INK_COPY, false)
		end
	end

	-- BUG-430: Subtle borderless Export All Pages link (Shown on BOTH read-only & editable books)
	local exportBtn = bookWin .. "Page2ExportAllBtn"
	if DoesWindowNameExist(exportBtn) then
		WindowSetShowing(exportBtn, true)
		WindowSetAlpha(exportBtn, COPY_ALPHA_IDLE)
		if DoesWindowNameExist(exportBtn .. "Label") then
			LabelSetText(exportBtn .. "Label", W(en and "All" or "全出力"))
			SetColorForced(exportBtn .. "Label", INK_COPY, false)
		end
	end

	-- Page number ink color
	SetColorForced(bookWin .. "Page1Number", INK_PAGE, false)
	SetColorForced(bookWin .. "Page2Number", INK_PAGE, false)

	-- Title Page styling (clean classic book parchment; edit highlight shown only on hover/focus)
	local tp = bookWin .. "Page1TitlePage"
	if DoesWindowNameExist(tp) then
		if DoesWindowNameExist(tp .. "ByLabel") then
			LabelSetText(tp .. "ByLabel", W("by"))
			SetColorForced(tp .. "ByLabel", INK_BY, false)
		end

		if DoesWindowNameExist(tp .. "TitleEditBG") then
			WindowSetTintColor(tp .. "TitleEditBG", 255, 246, 224)
			WindowSetAlpha(tp .. "TitleEditBG", 0.22)
			WindowSetShowing(tp .. "TitleEditBG", false)
		end
		if DoesWindowNameExist(tp .. "AuthorEditBG") then
			WindowSetTintColor(tp .. "AuthorEditBG", 255, 246, 224)
			WindowSetAlpha(tp .. "AuthorEditBG", 0.22)
			WindowSetShowing(tp .. "AuthorEditBG", false)
		end
		RefreshTitlePlaceholder(bookWin, st)
	end
end

function BookTemplate.UpdatePageNumbersFor(bookWin)
	local bookId = BookTemplate.ByWindow[bookWin]
	local st = bookId and BookTemplate.OpenBooks[bookId]
	if not st then return end

	local p1 = st.pageNums[1] or 0
	local p2 = st.pageNums[2] or 1
	local total = st.numPages or 0

	if DoesWindowNameExist(bookWin .. "Page1Number") then
		if p1 <= 0 then
			LabelSetText(bookWin .. "Page1Number", L"")
		else
			LabelSetText(bookWin .. "Page1Number", W(tostring(p1)))
		end
	end
	if DoesWindowNameExist(bookWin .. "Page2Number") then
		if p2 <= total then
			LabelSetText(bookWin .. "Page2Number", W(tostring(p2)))
		else
			LabelSetText(bookWin .. "Page2Number", L"")
		end
	end

	-- Keep clean CC parchment look (total pages shown via page-number tooltip)
	if DoesWindowNameExist(bookWin .. "Page1TotalInfo") then
		LabelSetText(bookWin .. "Page1TotalInfo", L"")
	end
	if DoesWindowNameExist(bookWin .. "Page2TotalInfo") then
		LabelSetText(bookWin .. "Page2TotalInfo", L"")
	end

	-- Toggle Title Page vs Left Page Lines
	local isCover = (p1 == 0)
	if DoesWindowNameExist(bookWin .. "Page1TitlePage") then
		WindowSetShowing(bookWin .. "Page1TitlePage", isCover)
	end
	SetPageLinesVisible(bookWin, 1, not isCover)
	SetPageLinesVisible(bookWin, 2, p2 <= total)

	-- Dynamic curled corner buttons (flat on cover / last spread)
	WindowSetShowing(bookWin .. "PageDownButton", p1 >= 2)
	WindowSetShowing(bookWin .. "PageUpButton", (p1 + 2) <= total)
end

-- Legacy compatibility signature
function BookTemplate.UpdatePageNumbers()
	local win = ResolveBookWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	if win then
		BookTemplate.UpdatePageNumbersFor(win)
	end
end

----------------------------------------------------------------
-- Lifecycle: Initialize / Shutdown / CloseBook
----------------------------------------------------------------
function BookTemplate.Initialize()
	local bookWin = SystemData.ActiveWindow.name
	local isPreview = (BookTemplate._nextPreview ~= nil)
	local previewCfg = BookTemplate._nextPreview
	BookTemplate._nextPreview = nil

	local bookId, canEdit, numPages, authorW, titleW
	if isPreview then
		bookId   = -9001
		canEdit  = (previewCfg.canEdit == true)
		numPages = tonumber(previewCfg.numPages) or 20
		authorW  = W("   libra")
		titleW   = W("  The Searching Troop")
	else
		if not WindowData or not WindowData.Book then return end
		bookId   = WindowData.Book.ObjectId or 0
		canEdit  = (WindowData.Book.CanEdit == true or WindowData.Book.CanEdit == 1)
		numPages = tonumber(WindowData.Book.NumPages) or 0
		authorW  = WindowData.Book.Author or L""
		titleW   = WindowData.Book.Title or L""
		if Artemis and Artemis.RepairUtf8MojibakeW then
			authorW = Artemis.RepairUtf8MojibakeW(authorW)
			titleW  = Artemis.RepairUtf8MojibakeW(titleW)
		end
	end

	local st = {
		windowName      = bookWin,
		bookId          = bookId,
		pageNums        = { 0, 1 },
		canEdit         = canEdit,
		numPages        = numPages,
		author          = authorW,
		title           = titleW,
		savedAuthor     = authorW,
		savedTitle      = titleW,
		metaDirty       = false,
		slotDirty       = { [1] = false, [2] = false },
		slotLoaded      = { [1] = false, [2] = false },
		loadedSlotLines = { [1] = nil,   [2] = nil   },
		dirty           = false,
		isPreview       = isPreview,
		pageCache       = {},
		activeEditSlot  = nil,
		activeEditLine  = nil,
	}

	BookTemplate.OpenBooks[bookId] = st
	BookTemplate.ByWindow[bookWin] = bookId

	Interface = Interface or {}
	Interface.DestroyWindowOnClose = Interface.DestroyWindowOnClose or {}
	Interface.DestroyWindowOnClose[bookWin] = true
	WindowSetId(bookWin, bookId)
	WindowSetScale(bookWin, BookTemplate.BOOK_SCALE or 1.00)

	-- BUG-279: Bind 1:1 Plan A-1 Native 452x312 Antique Open Book & 1px-Flush 24x24 Curl Textures
	if DoesWindowNameExist(bookWin .. "LegacyBook") then
		DynamicImageSetTexture(bookWin .. "LegacyBook", "artemis_book_classic", 0, 0)
		DynamicImageSetTextureDimensions(bookWin .. "LegacyBook", 452, 312)
		DynamicImageSetTextureScale(bookWin .. "LegacyBook", 1.0)
	end
	if DoesWindowNameExist(bookWin .. "PageDownButtonImg") then
		DynamicImageSetTexture(bookWin .. "PageDownButtonImg", "artemis_book_curl_l", 0, 0)
		DynamicImageSetTextureDimensions(bookWin .. "PageDownButtonImg", 24, 24)
		DynamicImageSetTextureScale(bookWin .. "PageDownButtonImg", 1.0)
	end
	if DoesWindowNameExist(bookWin .. "PageUpButtonImg") then
		DynamicImageSetTexture(bookWin .. "PageUpButtonImg", "artemis_book_curl_r", 0, 0)
		DynamicImageSetTextureDimensions(bookWin .. "PageUpButtonImg", 24, 24)
		DynamicImageSetTextureScale(bookWin .. "PageUpButtonImg", 1.0)
	end
	if DoesWindowNameExist(bookWin .. "PageDownButton") then
		WindowSetAlpha(bookWin .. "PageDownButton", CURL_ALPHA_IDLE)
	end
	if DoesWindowNameExist(bookWin .. "PageUpButton") then
		WindowSetAlpha(bookWin .. "PageUpButton", CURL_ALPHA_IDLE)
	end

	if not isPreview and SystemData and SystemData.Events and SystemData.Events.BOOK_PAGE_DATA_RECIEVED then
		WindowRegisterEventHandler(bookWin, SystemData.Events.BOOK_PAGE_DATA_RECIEVED, "BookTemplate.UpdatePageText")
	end

	BuildPageLines(bookWin, 1, canEdit)
	BuildPageLines(bookWin, 2, canEdit)
	ApplyBookVisuals(bookWin, st)

	-- Populate Cover Page
	local tp = bookWin .. "Page1TitlePage"
	if canEdit then
		WindowSetHandleInput(tp, true)
		WindowSetShowing(tp .. "TitleLabel", false)
		WindowSetShowing(tp .. "TitleLabelBold", false)
		WindowSetShowing(tp .. "AuthorLabel", false)
		WindowSetShowing(tp .. "AuthorLabelBold", false)
		WindowSetShowing(tp .. "EditTitle", true)
		WindowSetShowing(tp .. "EditAuthor", true)
		WindowSetHandleInput(tp .. "EditTitle", true)
		WindowSetHandleInput(tp .. "EditAuthor", true)
		TextEditBoxSetHandleKeyDown(tp .. "EditTitle", true)
		TextEditBoxSetHandleKeyDown(tp .. "EditAuthor", true)
		local prevPop = BookTemplate._populating
		BookTemplate._populating = true
		TextEditBoxSetText(tp .. "EditTitle", titleW)
		TextEditBoxSetText(tp .. "EditAuthor", authorW)
		BookTemplate._populating = prevPop
		st.savedTitle = titleW
		st.savedAuthor = authorW
		st.metaDirty = false
		SetColorForced(tp .. "EditTitle", INK_TITLE, true)
		SetColorForced(tp .. "EditAuthor", INK_TITLE, true)
		RefreshTitlePlaceholder(bookWin, st)
	else
		WindowSetShowing(tp .. "EditTitle", false)
		WindowSetShowing(tp .. "EditAuthor", false)
		WindowSetShowing(tp .. "TitleLabel", true)
		WindowSetShowing(tp .. "TitleLabelBold", true)
		WindowSetShowing(tp .. "AuthorLabel", true)
		WindowSetShowing(tp .. "AuthorLabelBold", true)
		LabelSetText(tp .. "TitleLabel", titleW)
		LabelSetText(tp .. "TitleLabelBold", titleW)
		LabelSetText(tp .. "AuthorLabel", authorW)
		LabelSetText(tp .. "AuthorLabelBold", authorW)
		SetColorForced(tp .. "TitleLabel", INK_TITLE, false)
		SetColorForced(tp .. "TitleLabelBold", INK_TITLE, false)
		SetColorForced(tp .. "AuthorLabel", INK_TITLE, false)
		SetColorForced(tp .. "AuthorLabelBold", INK_TITLE, false)
	end

	BookTemplate.UpdatePageNumbersFor(bookWin)

	if isPreview then
		local sampleP1 = L"---------------------\n123456789012345678901\n The Searching Troop\n---------------------\nLine 5: 15pt Clean\nLine 6: Classic Book\nLine 7\nLine 8\nLine 9\nLine 10"
		st.pageCache[1] = sampleP1
		st.pageCache[2] = W("【CC互換10行テスト】\n2行目あいうえおかきく\n3行目：等幅で字揃え一致\n4行目：無罫線・濃赤茶\n5行目：黄金比クラシック\n6行目：15pt視認性強化\n7行目\n8行目\n9行目\n10行目（最終行）")
		st.pageCache[3] = L"The quick brown fox\njumps over the lazy\ndog 1234567890.\n\nLine 5\nLine 6\nLine 7\nLine 8\nLine 9\nLine 10"
		if numPages >= 4 then
			st.pageCache[numPages] = W("【最終ページ " .. tostring(numPages) .. " 頁】\n偶数・奇数ページ数とも\n最終見開きまで到達OK。\n4行目\n5行目\n6行目\n7行目\n8行目\n9行目\n10行目")
		end
		PopulatePageLines(bookWin, 2, canEdit, sampleP1)
	else
		if type(GumpManagerRequestBookPages) == "function" then
			GumpManagerRequestBookPages(bookId, { 1 })
		end
	end
end

function BookTemplate.Shutdown()
	local bookWin = SystemData.ActiveWindow.name
	local bookId = BookTemplate.ByWindow[bookWin] or WindowGetId(bookWin)
	local st = bookId and BookTemplate.OpenBooks[bookId]
	if st then
		if BookTemplate.CancelExportAllForBook then
			BookTemplate.CancelExportAllForBook(bookId, false)
		end
		if BookTemplate.CancelBulkWriteForBook then
			BookTemplate.CancelBulkWriteForBook(bookId)
		end
		if BookTemplate.CloseJumpWindowForBook then
			BookTemplate.CloseJumpWindowForBook(bookId)
		end
		if st.canEdit and not st.isPreview then
			BookTemplate.SaveCoverMeta(bookWin, false)
			BookTemplate.StoreText(bookWin, false)
		end
		BookTemplate.OpenBooks[bookId] = nil
	end
	BookTemplate.ByWindow[bookWin] = nil
end

function BookTemplate.CloseBook()
	local win = ResolveBookWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	if win and DoesWindowNameExist(win) then
		DestroyWindow(win)
	elseif UO_DefaultWindow and UO_DefaultWindow.CloseDialog then
		UO_DefaultWindow.CloseDialog()
	end
end

----------------------------------------------------------------
-- Save Title / Author & Page Lines to Server
----------------------------------------------------------------
function BookTemplate.SaveCoverMeta(bookWin, forceSend)
	local bookId = BookTemplate.ByWindow[bookWin]
	local st = bookId and BookTemplate.OpenBooks[bookId]
	if not st or not st.canEdit then return end

	local tp = bookWin .. "Page1TitlePage"
	local curTitle = st.title or L""
	local curAuthor = st.author or L""
	if DoesWindowNameExist(tp .. "EditTitle") then
		curTitle = TextEditBoxGetText(tp .. "EditTitle") or L""
	end
	if DoesWindowNameExist(tp .. "EditAuthor") then
		curAuthor = TextEditBoxGetText(tp .. "EditAuthor") or L""
	end

	local changed = (curTitle ~= (st.savedTitle or L"")) or (curAuthor ~= (st.savedAuthor or L""))
	if forceSend ~= true then
		if not st.metaDirty or not changed then
			st.metaDirty = false
			st.dirty = (st.slotDirty[1] == true) or (st.slotDirty[2] == true)
			return
		end
	end

	st.title = curTitle
	st.author = curAuthor

	if not st.isPreview and type(GumpManagerSendAuthorTitle) == "function" then
		pcall(GumpManagerSendAuthorTitle, bookId, st.title, st.author)
	end
	st.savedTitle = curTitle
	st.savedAuthor = curAuthor
	st.metaDirty = false
	st.dirty = (st.slotDirty[1] == true) or (st.slotDirty[2] == true)
end

function BookTemplate.EnterTitle()
	local win = ResolveBookWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	if not win then return end
	ClearActiveEditLine(win)
	BookTemplate.SaveCoverMeta(win, true)
	local tp = win .. "Page1TitlePage"
	if DoesWindowNameExist(tp .. "EditTitle") then
		WindowAssignFocus(tp .. "EditTitle", false)
	end
	if DoesWindowNameExist(tp .. "EditAuthor") then
		WindowAssignFocus(tp .. "EditAuthor", false)
	end
	if DoesWindowNameExist(tp .. "TitleEditBG") then WindowSetShowing(tp .. "TitleEditBG", false) end
	if DoesWindowNameExist(tp .. "AuthorEditBG") then WindowSetShowing(tp .. "AuthorEditBG", false) end
end

function BookTemplate.OnCoverMetaChanged()
	if BookTemplate._populating then return end
	local field = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local bookWin, bookId = ResolveBookWindow(field)
	local st = bookId and BookTemplate.OpenBooks[bookId]
	if bookWin and st then
		st.metaDirty = true
		st.dirty = true
		RefreshTitlePlaceholder(bookWin, st)
	end
end

function BookTemplate.OnCoverFieldFocus()
	local field = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local bookWin = ResolveBookWindow(field)
	if not bookWin or not field then return end
	ClearActiveEditLine(bookWin)
	local tp = bookWin .. "Page1TitlePage"
	if string.find(field, "EditTitle", 1, true) then
		if DoesWindowNameExist(tp .. "TitleEditBG") then WindowSetShowing(tp .. "TitleEditBG", true) end
		if DoesWindowNameExist(tp .. "AuthorEditBG") then WindowSetShowing(tp .. "AuthorEditBG", false) end
	elseif string.find(field, "EditAuthor", 1, true) then
		if DoesWindowNameExist(tp .. "AuthorEditBG") then WindowSetShowing(tp .. "AuthorEditBG", true) end
		if DoesWindowNameExist(tp .. "TitleEditBG") then WindowSetShowing(tp .. "TitleEditBG", false) end
	end
end

function BookTemplate.OnCoverFieldMouseOver()
	local field = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local bookWin = ResolveBookWindow(field)
	if not bookWin or not field then return end
	local tp = bookWin .. "Page1TitlePage"
	local en = IsEN()
	local tip = nil
	if string.find(field, "EditTitle", 1, true) then
		if DoesWindowNameExist(tp .. "TitleEditBG") then WindowSetShowing(tp .. "TitleEditBG", true) end
		tip = en and "Click to edit book title (Enter to save)." or "クリックして本のタイトルを編集できます（Enter で確定）。"
	elseif string.find(field, "EditAuthor", 1, true) then
		if DoesWindowNameExist(tp .. "AuthorEditBG") then WindowSetShowing(tp .. "AuthorEditBG", true) end
		tip = en and "Click to edit author name (Enter to save)." or "クリックして著者名を編集できます（Enter で確定）。"
	end
	if tip and Tooltips and Tooltips.CreateTextOnlyTooltip then
		pcall(Tooltips.CreateTextOnlyTooltip, field, W(tip))
	end
end

function BookTemplate.OnCoverFieldMouseOverEnd()
	local field = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local bookWin = ResolveBookWindow(field)
	if not bookWin or not field then return end
	local tp = bookWin .. "Page1TitlePage"
	if string.find(field, "EditTitle", 1, true) then
		if DoesWindowNameExist(tp .. "TitleEditBG") then WindowSetShowing(tp .. "TitleEditBG", false) end
	elseif string.find(field, "EditAuthor", 1, true) then
		if DoesWindowNameExist(tp .. "AuthorEditBG") then WindowSetShowing(tp .. "AuthorEditBG", false) end
	end
end

function BookTemplate.StoreText(bookWin, forceSend)
	if not bookWin or not DoesWindowNameExist(bookWin) then return end
	local bookId = BookTemplate.ByWindow[bookWin]
	local st = bookId and BookTemplate.OpenBooks[bookId]
	if not st or not st.canEdit then return end

	local p1 = st.pageNums[1] or 0
	local p2 = st.pageNums[2] or 1
	local total = st.numPages or 0
	if total <= 0 then
		st.slotDirty[1] = false
		st.slotDirty[2] = false
		st.dirty = (st.metaDirty == true)
		return
	end

	-- BUG-283: Collect ONLY loaded pages that were actually modified (or explicitly force-saved)
	local candidates = {}
	if p1 == 0 then
		if p2 >= 1 and p2 <= total then
			candidates[#candidates + 1] = { slot = 2, pageNum = p2 }
		end
	else
		if p1 >= 1 and p1 <= total then
			candidates[#candidates + 1] = { slot = 1, pageNum = p1 }
		end
		if p2 >= 1 and p2 <= total then
			candidates[#candidates + 1] = { slot = 2, pageNum = p2 }
		end
	end

	local toSend = {}
	for i = 1, #candidates do
		local c = candidates[i]
		local slot = c.slot
		-- Hard guard: NEVER overwrite an unloaded page (even under forceSend)
		if st.slotLoaded[slot] == true then
			local curLines = CollectPageLines(bookWin, slot, true)
			local actuallyChanged = not LinesEqual(curLines, st.loadedSlotLines[slot])
			if (forceSend == true) or (st.slotDirty[slot] == true and actuallyChanged) then
				toSend[#toSend + 1] = { slot = slot, pageNum = c.pageNum, lines = curLines }
			else
				st.slotDirty[slot] = false
			end
		end
	end

	if #toSend == 0 then
		st.dirty = (st.metaDirty == true) or (st.slotDirty[1] == true) or (st.slotDirty[2] == true)
		return
	end

	local pageNums  = {}
	local pageText1 = {}
	local pageText2 = {}

	pageNums[1] = toSend[1].pageNum
	pageText1   = toSend[1].lines
	if toSend[2] then
		pageNums[2] = toSend[2].pageNum
		pageText2   = toSend[2].lines
	end

	for i = 1, #toSend do
		local s = toSend[i]
		local joined = L""
		for ln = 1, #s.lines do
			if ln > 1 then joined = joined .. L"\n" end
			joined = joined .. (s.lines[ln] or L"")
		end
		st.pageCache[s.pageNum]      = joined
		st.loadedSlotLines[s.slot]   = s.lines
		st.slotDirty[s.slot]         = false
	end

	if not st.isPreview and type(GumpManagerSendBookPages) == "function" then
		pcall(GumpManagerSendBookPages, bookId, pageNums, pageText1, pageText2)
	end
	st.dirty = (st.metaDirty == true) or (st.slotDirty[1] == true) or (st.slotDirty[2] == true)
end

----------------------------------------------------------------
-- Page Navigation (Multi-Book Safe)
----------------------------------------------------------------
-- Page Navigation (Single-Click Spread Turn + BUG-436 Double-Click Jump)
----------------------------------------------------------------
local function GetCornerNavNow()
	return (Interface and tonumber(Interface.TimeSinceLogin)) or 0
end

local function ShouldAbsorbCornerUp(st)
	if not st or not st._lastCornerDblClkTime then return false end
	local dt = GetCornerNavNow() - st._lastCornerDblClkTime
	return dt >= 0 and dt < 0.25
end

local function JumpToSpread(bookWin, bookId, st, targetLeft)
	if not st or targetLeft == nil or targetLeft < 0 then return end
	if st.pageNums[1] == targetLeft then return end

	if st.canEdit then
		if st.pageNums[1] == 0 then
			BookTemplate.SaveCoverMeta(bookWin, false)
		end
		BookTemplate.StoreText(bookWin, false)
	end
	ClearActiveEditLine(bookWin)

	st.pageNums[1] = targetLeft
	st.pageNums[2] = targetLeft + 1
	st.slotLoaded[1] = false
	st.slotLoaded[2] = false
	st.slotDirty[1]  = false
	st.slotDirty[2]  = false
	st.loadedSlotLines[1] = nil
	st.loadedSlotLines[2] = nil
	BookTemplate.UpdatePageNumbersFor(bookWin)

	if st.isPreview then
		if st.pageNums[1] > 0 then
			PopulatePageLines(bookWin, 1, st.canEdit, st.pageCache[st.pageNums[1]] or L"")
		end
		if st.pageNums[2] <= st.numPages then
			PopulatePageLines(bookWin, 2, st.canEdit, st.pageCache[st.pageNums[2]] or L"")
		end
		return
	end

	local req = {}
	if st.pageNums[1] > 0 then
		req[#req + 1] = st.pageNums[1]
	end
	if st.pageNums[2] <= st.numPages then
		req[#req + 1] = st.pageNums[2]
	end
	if #req > 0 and type(GumpManagerRequestBookPages) == "function" then
		GumpManagerRequestBookPages(bookId, req)
	end
end

function BookTemplate.PageUp()
	local bookWin, bookId = ResolveBookWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	if not bookWin or not bookId then return end
	local st = BookTemplate.OpenBooks[bookId]
	if not st then return end
	if ShouldAbsorbCornerUp(st) then return end

	if (st.pageNums[1] + 2) > st.numPages then return end
	JumpToSpread(bookWin, bookId, st, st.pageNums[1] + 2)
end

function BookTemplate.PageDown()
	local bookWin, bookId = ResolveBookWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	if not bookWin or not bookId then return end
	local st = BookTemplate.OpenBooks[bookId]
	if not st then return end
	if ShouldAbsorbCornerUp(st) then return end

	if (st.pageNums[1] - 2) < 0 then return end
	JumpToSpread(bookWin, bookId, st, st.pageNums[1] - 2)
end

function BookTemplate.JumpToFirstPage()
	local bookWin, bookId = ResolveBookWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	if not bookWin or not bookId then return end
	local st = BookTemplate.OpenBooks[bookId]
	if not st then return end
	st._lastCornerDblClkTime = GetCornerNavNow()
	JumpToSpread(bookWin, bookId, st, 0)
end

function BookTemplate.JumpToLastPage()
	local bookWin, bookId = ResolveBookWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	if not bookWin or not bookId then return end
	local st = BookTemplate.OpenBooks[bookId]
	if not st then return end
	st._lastCornerDblClkTime = GetCornerNavNow()
	local total = tonumber(st.numPages) or 0
	if total <= 0 then return end
	local lastLeft = math.floor(total / 2) * 2
	JumpToSpread(bookWin, bookId, st, lastLeft)
end

----------------------------------------------------------------
-- Server Page Data Receiver
----------------------------------------------------------------
function BookTemplate.UpdatePageText()
	local bookWin, bookId = ResolveBookWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	if not bookWin or not bookId then return end
	local st = BookTemplate.OpenBooks[bookId]
	if not st or not WindowData or not WindowData.Book then return end
	if WindowData.Book.ObjectId ~= bookId or not WindowData.Book.PageNums then return end

	for index, pageNum in ipairs(WindowData.Book.PageNums) do
		local pageStr = (WindowData.Book.Pages and WindowData.Book.Pages[index]) or L""
		st.pageCache[pageNum] = pageStr
		if st.pageNums[1] > 0 and st.pageNums[1] == pageNum then
			if not (st.canEdit and st.slotDirty[1] == true) then
				PopulatePageLines(bookWin, 1, st.canEdit, pageStr)
			end
		elseif st.pageNums[2] == pageNum then
			if not (st.canEdit and st.slotDirty[2] == true) then
				PopulatePageLines(bookWin, 2, st.canEdit, pageStr)
			end
		end
	end

	BookTemplate.UpdatePageNumbersFor(bookWin)
	if BookTemplate.OnExportAllPagesReceived then
		BookTemplate.OnExportAllPagesReceived(bookId, WindowData.Book.PageNums)
	end
	if BookTemplate.OnJumpScanPagesReceived then
		BookTemplate.OnJumpScanPagesReceived(bookId, WindowData.Book.PageNums)
	end
end

----------------------------------------------------------------
-- Line Keyboard Navigation (Enter / Tab -> Next Line)
----------------------------------------------------------------
local function FocusNextLine(editName)
	local bookWin, bookId = ResolveBookWindow(editName)
	if not bookWin or not bookId then return end
	local st = BookTemplate.OpenBooks[bookId]
	if not st or not st.canEdit then return end

	local encoded = WindowGetId(editName) or 0
	local slot = math.floor(encoded / 100)
	local lineIdx = encoded % 100
	if slot < 1 or slot > 2 or lineIdx < 1 then return end

	if lineIdx < BookTemplate.LINES_PER_PAGE then
		local nextEdit = bookWin .. "Page" .. slot .. "LinesRow" .. (lineIdx + 1) .. "Edit"
		if DoesWindowNameExist(nextEdit) then
			SetActiveEditLine(bookWin, slot, lineIdx + 1)
			WindowAssignFocus(nextEdit, true)
		end
	elseif slot == 1 and (st.pageNums[2] <= st.numPages) then
		local rightFirst = bookWin .. "Page2LinesRow1Edit"
		if DoesWindowNameExist(rightFirst) then
			SetActiveEditLine(bookWin, 2, 1)
			WindowAssignFocus(rightFirst, true)
		end
	end
end

function BookTemplate.OnLineRowClick()
	local rowName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not rowName then return end
	local bookWin = ResolveBookWindow(rowName)
	local encoded = WindowGetId(rowName) or 0
	local slot = math.floor(encoded / 100)
	local lineIdx = encoded % 100
	if bookWin and (slot == 1 or slot == 2) and lineIdx >= 1 then
		SetActiveEditLine(bookWin, slot, lineIdx)
	end
	local editName = rowName .. "Edit"
	if DoesWindowNameExist(editName) then
		WindowAssignFocus(editName, true)
	end
end

function BookTemplate.OnLineEditClick()
	local editName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not editName then return end
	local bookWin = ResolveBookWindow(editName)
	local encoded = WindowGetId(editName) or 0
	local slot = math.floor(encoded / 100)
	local lineIdx = encoded % 100
	if bookWin and (slot == 1 or slot == 2) and lineIdx >= 1 then
		SetActiveEditLine(bookWin, slot, lineIdx)
	end
end

function BookTemplate.OnLineEnter()
	FocusNextLine(SystemData.ActiveWindow.name)
end

function BookTemplate.OnLineTab()
	FocusNextLine(SystemData.ActiveWindow.name)
end

-- BUG-435: Calibrated to real rendered widths of UO_Chat_UMEGOTHIC_15pt_Clean + CC unifont1.mul
-- Prevents single-line EditBox horizontal right-scroll (which hid leading digits/uppercase like "12" / "ABCD")
local NARROW_ASCII = {
	[32] = 5.0, [33] = 4.0, [39] = 4.0, [40] = 5.0, [41] = 5.0, [44] = 4.0, [45] = 7.0, [46] = 4.0, [47] = 6.0,
	[58] = 4.0, [59] = 4.0, [73] = 4.5, [74] = 6.5, [91] = 5.0, [93] = 5.0, [102] = 5.0, [105] = 4.0,
	[106] = 4.5, [108] = 4.0, [114] = 6.0, [116] = 5.0, [124] = 4.0,
}
local WIDE_ASCII = {
	[64] = 13.0, [77] = 12.5, [87] = 13.0, [109] = 12.0, [119] = 11.5,
}

-- BUG-434: Always unify on CC-compatible 156px width so books render identically on CC & SA
function BookTemplate.GetWidthMode()
	BookTemplate._widthMode = "cc"
	return "cc"
end

function BookTemplate.SetWidthMode(_)
	BookTemplate._widthMode = "cc"
	if Interface and Interface.SaveString then
		pcall(Interface.SaveString, "Artemis_BookWidthMode", "cc")
	end
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveString then
		pcall(Artemis.DataStore.SaveString, "Artemis_BookWidthMode", "cc")
	end
end

function BookTemplate.GetActiveMaxLinePx()
	return BookTemplate.CC_MAX_LINE_PX
end

function BookTemplate.GetImportLinesPerPage()
	if BookTemplate._importLpp then
		return BookTemplate._importLpp
	end
	local saved = 10
	if Interface and Interface.LoadNumber then
		local ok, v = pcall(Interface.LoadNumber, "Artemis_BookImportLinesPerPage", 10)
		if ok and (tonumber(v) == 8 or tonumber(v) == 10) then
			saved = tonumber(v)
		end
	end
	BookTemplate._importLpp = saved
	return saved
end

function BookTemplate.SetImportLinesPerPage(lpp)
	local clean = (tonumber(lpp) == 8) and 8 or 10
	BookTemplate._importLpp = clean
	if Interface and Interface.SaveNumber then
		pcall(Interface.SaveNumber, "Artemis_BookImportLinesPerPage", clean)
	end
end

-- BUG-275: Accurate UTF-8 character width measurement (fixes WStringToString low-byte truncation bug on hiragana like に/あ)
local function MeasureWCharPx(chW)
	if not chW or chW == L"" then return 0 end
	local utf8s = nil
	if Artemis and Artemis.S then
		utf8s = Artemis.S(chW)
	else
		local ok, s = pcall(WStringToString, chW)
		if ok and type(s) == "string" then utf8s = s end
	end
	if type(utf8s) == "string" and string.len(utf8s) == 1 then
		local b = string.byte(utf8s, 1)
		if b and b < 128 then
			local special = NARROW_ASCII[b] or WIDE_ASCII[b]
			if special then return special end
			if b >= 48 and b <= 57 then return 8.8 end  -- 0-9 (measured 8.70px @ 15pt)
			if b >= 65 and b <= 90 then return 10.0 end -- A-Z (measured 9.84px @ 15pt)
			return 8.5                                  -- a-z and other ASCII symbols
		end
	end
	-- Multi-byte UTF-8 (hiragana, katakana, kanji, full-width symbols) => 15px (exact 10 CJK chars <= 156px)
	return 15.0
end

-- Measure UTF-16 wstring in pixel units and clamp to specified maxPx (defaults to active CC/SA mode)
local function ClampWStringToCCWidth(wstr, maxPxOverride)
	if not wstr or wstr == L"" then return wstr, false end
	local len = wstring.len(wstr)
	local acc = 0
	local maxPx = tonumber(maxPxOverride) or BookTemplate.GetActiveMaxLinePx()
	for i = 1, len do
		local ch = wstring.sub(wstr, i, i)
		local w = MeasureWCharPx(ch)
		if (acc + w) > maxPx then
			return wstring.sub(wstr, 1, i - 1), true
		end
		acc = acc + w
	end
	return wstr, false
end

function BookTemplate.OnLineChanged()
	if BookTemplate._populating or BookTemplate._clampingLine then return end
	local editName = SystemData.ActiveWindow.name
	local bookWin, bookId = ResolveBookWindow(editName)
	if not bookWin or not bookId then return end
	local st = BookTemplate.OpenBooks[bookId]
	if not st then return end

	if DoesWindowNameExist(editName) then
		local curW = TextEditBoxGetText(editName) or L""
		local clamped, wasTrimmed = ClampWStringToCCWidth(curW)
		if wasTrimmed then
			BookTemplate._clampingLine = true
			TextEditBoxSetText(editName, clamped)
			BookTemplate._clampingLine = false
		end
	end

	local encoded = WindowGetId(editName) or 0
	local slot = math.floor(encoded / 100)
	local lineIdx = encoded % 100
	if (slot == 1 or slot == 2) then
		if st.slotLoaded[slot] == true then
			st.slotDirty[slot] = true
			st.dirty = true
		end
		if lineIdx >= 1 then
			SetActiveEditLine(bookWin, slot, lineIdx)
		end
	end
end

----------------------------------------------------------------
-- Explicit Save & Copy Buttons + Tooltips
----------------------------------------------------------------
function BookTemplate.OnSaveClick()
	local bookWin, bookId = ResolveBookWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	if not bookWin or not bookId then return end
	local st = BookTemplate.OpenBooks[bookId]
	if not st or not st.canEdit then return end

	ClearActiveEditLine(bookWin)
	BookTemplate.SaveCoverMeta(bookWin, true)
	BookTemplate.StoreText(bookWin, true)

	if WindowUtils and WindowUtils.ChatPrint then
		local msg = IsEN() and "[Book] Saved title, author, and current pages." or "[本] タイトル・著者・現在のページ内容を保存しました。"
		pcall(WindowUtils.ChatPrint, W(msg), SystemData.ChatLogFilters.SYSTEM)
	end
end

----------------------------------------------------------------
-- Reusable Lua -> UOUILauncher Clipboard IPC (Pure ASCII Hex UTF-8)
-- Zero mojibake regardless of OS codepage; safe no-op if launcher is closed.
----------------------------------------------------------------
local CLIP_REQ_PRIMARY  = "UserInterface/Artemis/artemis_clip_req.dat"
local CLIP_REQ_FALLBACK = "logs/artemis_clip_req.dat"
local _clipSeq = 0

local function EncodeUtf8ToHex(utf8Str)
	if not utf8Str or utf8Str == "" then return "" end
	local hex = {}
	local n = string.len(utf8Str)
	for i = 1, n do
		hex[i] = string.format("%02x", string.byte(utf8Str, i))
	end
	return table.concat(hex)
end

local function ToUtf8Line(val)
	if val == nil then return "" end
	if type(val) == "wstring" then
		if Artemis and Artemis.S then
			return Artemis.S(val)
		end
		local ok, s = pcall(WStringToString, val)
		return (ok and type(s) == "string") and s or ""
	end
	return tostring(val)
end

local function WriteClipLinesToFile(logName, filePath, outLines)
	if not filePath or filePath == "" then return false end
	if not (TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry and TextLogDestroy) then
		return false
	end
	-- BUG-431: Cap in-memory TextLog buffer at 4096 (proven safe on UOSA) with fallback;
	-- TextLogSetIncrementalSaving appends every line + END directly to disk even for 200-page books.
	local cap = math.min(math.max(512, #outLines + 16), 4096)
	pcall(TextLogDestroy, logName)
	local okC = pcall(TextLogCreate, logName, cap)
	if not okC then
		okC = pcall(TextLogCreate, logName, math.min(cap, 2048))
		if not okC then
			okC = pcall(TextLogCreate, logName, 512)
		end
	end
	if not okC then return false end
	if TextLogSetShowTimestamp then pcall(TextLogSetShowTimestamp, logName, false) end
	if TextLogSetShowLogName then pcall(TextLogSetShowLogName, logName, false) end
	if TextLogSetShowFilterName then pcall(TextLogSetShowFilterName, logName, false) end
	if TextLogSetEnabled then pcall(TextLogSetEnabled, logName, true) end
	if TextLogClear then pcall(TextLogClear, logName) end
	pcall(TextLogSetIncrementalSaving, logName, true, filePath)
	for i = 1, #outLines do
		pcall(TextLogAddEntry, logName, 1, StringToWString(outLines[i]))
	end
	pcall(TextLogDestroy, logName)
	return true
end

function Artemis.RequestClipboardCopy(linesWOrWStr)
	if not (TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry and TextLogDestroy) then
		return false
	end

	local rawLines = {}
	if type(linesWOrWStr) == "table" then
		for i = 1, #linesWOrWStr do
			rawLines[i] = ToUtf8Line(linesWOrWStr[i])
		end
	elseif linesWOrWStr ~= nil then
		local s = ToUtf8Line(linesWOrWStr)
		s = string.gsub(s, "\r\n", "\n")
		s = string.gsub(s, "\r", "\n")
		local pos = 1
		local slen = string.len(s)
		while true do
			local nl = string.find(s, "\n", pos, true)
			if nl then
				rawLines[#rawLines + 1] = string.sub(s, pos, nl - 1)
				pos = nl + 1
			else
				rawLines[#rawLines + 1] = string.sub(s, pos, slen)
				break
			end
		end
	end

	_clipSeq = _clipSeq + 1
	local tsMs = math.floor(((Interface and tonumber(Interface.TimeSinceLogin)) or 0) * 1000)
	local outLines = {
		"CLIP_V1|" .. tostring(_clipSeq) .. "|" .. tostring(tsMs)
	}

	local CHUNK_HEX = 240 -- 120 UTF-8 bytes per line (safe under TextLog entry length limit)
	for i = 1, #rawLines do
		local lineUtf8 = string.gsub(rawLines[i] or "", "[\r\n]+$", "")
		local hex = EncodeUtf8ToHex(lineUtf8)
		if hex == "" then
			outLines[#outLines + 1] = "LINE|"
		else
			local hexLen = string.len(hex)
			local offset = 1
			local first = true
			while offset <= hexLen do
				local seg = string.sub(hex, offset, math.min(hexLen, offset + CHUNK_HEX - 1))
				if first then
					outLines[#outLines + 1] = "LINE|" .. seg
					first = false
				else
					outLines[#outLines + 1] = "CONT|" .. seg
				end
				offset = offset + CHUNK_HEX
			end
		end
	end
	outLines[#outLines + 1] = "END"

	WriteClipLinesToFile("ArtemisClipP", CLIP_REQ_PRIMARY, outLines)
	WriteClipLinesToFile("ArtemisClipF", CLIP_REQ_FALLBACK, outLines)
	return true
end

----------------------------------------------------------------
-- BUG-275: Reusable UOUILauncher -> Lua Clipboard Read IPC
-- Pure ASCII hex UTF-8 response read via TextLogLoadFromFile (0ms idle).
----------------------------------------------------------------
local CLIP_GET_REQ_PRIMARY  = "UserInterface/Artemis/artemis_clip_get_req.dat"
local CLIP_GET_REQ_FALLBACK = "logs/artemis_clip_get_req.dat"
local CLIP_GET_RES_PRIMARY  = "UserInterface/Artemis/artemis_clip_get_res.dat"
local CLIP_GET_RES_FALLBACK = "logs/artemis_clip_get_res.dat"
local CLIP_GET_TICK_NAME    = "ArtemisClipGetPoller"
local _clipGetSeq           = 0
local _clipGetPending       = nil -- { reqId, elapsed, pollAccum, callback }

local function DecodeHexToUtf8(hexStr)
	if type(hexStr) ~= "string" or hexStr == "" then return "" end
	local clean = string.gsub(hexStr, "%s+", "")
	local len = string.len(clean)
	if len < 2 then return "" end
	local out = {}
	local idx = 1
	for i = 1, len - 1, 2 do
		local n = tonumber(string.sub(clean, i, i + 1), 16)
		if n then
			out[idx] = string.char(n)
			idx = idx + 1
		end
	end
	return table.concat(out)
end

local function TryReadClipGetResponse(filePath, expectReqId)
	if not (TextLogCreate and TextLogLoadFromFile and TextLogGetNumEntries and TextLogGetEntry and TextLogDestroy) then
		return nil
	end
	local logName = "ArtemisClipGetReader"
	pcall(TextLogDestroy, logName)
	-- BUG-432: Expand reader ring buffer to 4096 (200-page books) with 2048 fallback
	local okC = pcall(TextLogCreate, logName, 4096)
	if not okC then
		okC = pcall(TextLogCreate, logName, 2048)
	end
	if not okC then return nil end
	if TextLogSetEnabled then pcall(TextLogSetEnabled, logName, true) end
	pcall(TextLogLoadFromFile, logName, filePath)
	local okN, count = pcall(TextLogGetNumEntries, logName)
	if not okN or type(count) ~= "number" or count <= 0 then
		pcall(TextLogDestroy, logName)
		return nil
	end

	local rawEntries = {}
	for i = 0, count - 1 do
		local okE, _, _, textW = pcall(TextLogGetEntry, logName, i)
		if okE and textW and textW ~= L"" then
			local ln = (Artemis and Artemis.S and Artemis.S(textW)) or WStringToString(textW)
			rawEntries[#rawEntries + 1] = string.gsub(ln or "", "[\r\n]+$", "")
		end
	end
	pcall(TextLogDestroy, logName)

	local hdrPrefix = "CLIP_RES_V1|" .. tostring(expectReqId) .. "|"
	local startIdx = nil
	local statusTok = nil
	for i = #rawEntries, 1, -1 do
		local p = string.find(rawEntries[i], hdrPrefix, 1, true)
		if p then
			startIdx = i
			statusTok = string.gsub(string.sub(rawEntries[i], p + string.len(hdrPrefix)), "^%s*(.-)%s*$", "%1")
			break
		end
	end
	if not startIdx then return nil end

	local hexLines = {}
	local hasEnd = false
	for i = startIdx + 1, #rawEntries do
		local cur = string.gsub(rawEntries[i], "^%s*(.-)%s*$", "%1")
		if cur == "END" or string.sub(cur, -4) == " END" or string.sub(cur, -5) == "] END" then
			hasEnd = true
			break
		end
		local lPos = string.find(cur, "LINE|", 1, true)
		if lPos then
			hexLines[#hexLines + 1] = string.sub(cur, lPos + 5)
		else
			local cPos = string.find(cur, "CONT|", 1, true)
			if cPos and #hexLines > 0 then
				hexLines[#hexLines] = hexLines[#hexLines] .. string.sub(cur, cPos + 5)
			end
		end
	end
	if not hasEnd then return nil end

	if statusTok == "EMPTY" then
		return { status = "EMPTY", linesW = {}, fullTextW = L"", previewTruncated = false }
	end

	-- BUG-432: Keep lossless full linesW while bounding preview string assembly to 3,950 chars (eliminates O(N^2) spike on 200P books)
	local linesW = {}
	local previewParts = {}
	local previewLen = 0
	local previewTruncated = false
	local PREVIEW_LIMIT = 3950
	for i = 1, #hexLines do
		local utf8Line = DecodeHexToUtf8(hexLines[i])
		local wLine = W(utf8Line)
		linesW[i] = wLine
		if not previewTruncated then
			local lineLen = wstring.len(wLine)
			local addSep = (i > 1) and 1 or 0
			if previewLen + addSep + lineLen <= PREVIEW_LIMIT then
				if addSep == 1 then
					previewParts[#previewParts + 1] = L"\n"
				end
				previewParts[#previewParts + 1] = wLine
				previewLen = previewLen + addSep + lineLen
			else
				local remain = PREVIEW_LIMIT - previewLen - addSep
				if remain > 0 then
					if addSep == 1 then
						previewParts[#previewParts + 1] = L"\n"
					end
					previewParts[#previewParts + 1] = wstring.sub(wLine, 1, remain)
				end
				previewTruncated = true
			end
		end
	end
	local previewW = L""
	for i = 1, #previewParts do
		previewW = previewW .. previewParts[i]
	end
	return { status = "OK", linesW = linesW, fullTextW = previewW, previewTruncated = previewTruncated }
end

local function StopClipGetPoller()
	_clipGetPending = nil
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister then
		Artemis.Scheduler.Unregister(CLIP_GET_TICK_NAME)
	end
end

local function OnClipGetPollTick(dt)
	local pend = _clipGetPending
	if not pend then
		StopClipGetPoller()
		return
	end
	local d = tonumber(dt) or 0.016
	if d <= 0 or d > 0.25 then d = 0.016 end
	pend.elapsed   = pend.elapsed + d
	pend.pollAccum = pend.pollAccum + d

	if pend.pollAccum >= 0.10 then
		pend.pollAccum = 0.0
		local res = TryReadClipGetResponse(CLIP_GET_RES_PRIMARY, pend.reqId)
		if not res then
			res = TryReadClipGetResponse(CLIP_GET_RES_FALLBACK, pend.reqId)
		end
		if res then
			local cb = pend.callback
			StopClipGetPoller()
			if type(cb) == "function" then
				pcall(cb, true, res.status, res.linesW, res.fullTextW, res.previewTruncated)
			end
			return
		end
	end

	if pend.elapsed >= 2.0 then
		local cb = pend.callback
		StopClipGetPoller()
		if type(cb) == "function" then
			pcall(cb, false, "TIMEOUT", nil, nil)
		end
	end
end

function Artemis.RequestClipboardRead(callback)
	if not (TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry and TextLogDestroy and TextLogLoadFromFile) then
		if type(callback) == "function" then pcall(callback, false, "UNSUPPORTED", nil, nil) end
		return false
	end

	_clipGetSeq = _clipGetSeq + 1
	local tsMs = math.floor(((Interface and tonumber(Interface.TimeSinceLogin)) or 0) * 1000)
	local reqId = tostring(_clipGetSeq) .. "_" .. tostring(tsMs)
	local reqLines = {
		"CLIP_GET_V1|" .. reqId .. "|" .. tostring(tsMs)
	}

	WriteClipLinesToFile("ArtemisClipGetP", CLIP_GET_REQ_PRIMARY, reqLines)
	WriteClipLinesToFile("ArtemisClipGetF", CLIP_GET_REQ_FALLBACK, reqLines)

	_clipGetPending = {
		reqId     = reqId,
		elapsed   = 0.0,
		pollAccum = 0.0,
		callback  = callback,
	}
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Register then
		Artemis.Scheduler.Register(CLIP_GET_TICK_NAME, "frame", OnClipGetPollTick)
	end
	return true
end

function BookTemplate.OnCopyClick()
	local bookWin, bookId = ResolveBookWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	if not bookWin or not bookId then return end
	local st = BookTemplate.OpenBooks[bookId]
	if not st then return end

	local en = IsEN()
	local linesOut = {}
	local p1 = st.pageNums[1] or 0
	local p2 = st.pageNums[2] or 1

	if p1 == 0 then
		table.insert(linesOut, W(en and "[Cover] " or "[表紙] ") .. (st.title or L"") .. W(" / by ") .. (st.author or L""))
	else
		local l1 = CollectPageLines(bookWin, 1, st.canEdit)
		for i = 1, #l1 do table.insert(linesOut, l1[i]) end
	end
	if p2 <= st.numPages then
		local l2 = CollectPageLines(bookWin, 2, st.canEdit)
		for i = 1, #l2 do table.insert(linesOut, l2[i]) end
	end

	pcall(Artemis.RequestClipboardCopy, linesOut)

	if WindowUtils and WindowUtils.ChatPrint then
		local rangeStr = (p1 == 0) and tostring(p2) or (tostring(p1) .. (p2 <= st.numPages and ("-" .. tostring(p2)) or ""))
		local header = en
			and ("=== Book Content (Page " .. rangeStr .. ") (Copied to clipboard if Launcher is running) ===")
			or ("=== 本の内容 (Page " .. rangeStr .. ")（ランチャー連携：クリップボードへコピー） ===")
		pcall(WindowUtils.ChatPrint, W(header), SystemData.ChatLogFilters.SYSTEM)
		for i = 1, #linesOut do
			pcall(WindowUtils.ChatPrint, linesOut[i], SystemData.ChatLogFilters.SYSTEM)
		end
	end
end

function BookTemplate.OnCopyMouseOver()
	local btn = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btn or not DoesWindowNameExist(btn) then return end
	WindowSetAlpha(btn, COPY_ALPHA_HOVER)
	if Tooltips and Tooltips.CreateTextOnlyTooltip then
		local tip = IsEN()
			and "Output the open spread text to chat and copy to the clipboard when the Launcher is running."
			or "現在開いている見開きページの文章をチャット欄へ出力し、ランチャー起動時はクリップボードへ自動コピーします。"
		pcall(Tooltips.CreateTextOnlyTooltip, btn, W(tip))
	end
end

function BookTemplate.OnCopyMouseOverEnd()
	local btn = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if btn and DoesWindowNameExist(btn) then
		WindowSetAlpha(btn, COPY_ALPHA_IDLE)
	end
end

function BookTemplate.OnPasteBtnClick()
	local bookWin, bookId = ResolveBookWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	if not bookWin or not bookId then return end
	local st = BookTemplate.OpenBooks[bookId]
	if not st or not st.canEdit then return end
	BookTemplate.OpenImportWindow(bookId, bookWin)
end

function BookTemplate.OnPasteMouseOver()
	local btn = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btn or not DoesWindowNameExist(btn) then return end
	WindowSetAlpha(btn, COPY_ALPHA_HOVER)
	if Tooltips and Tooltips.CreateTextOnlyTooltip then
		local tip = IsEN()
			and "Open Bulk Paste window: import Notepad text (via Launcher clipboard or Ctrl+V), auto-wrap & paginate across pages."
			or "一括貼付ウィンドウを開きます。メモ帳の長文を1クリック読込（またはCtrl+V）して自動折り返し・複数ページへ一括書き込みできます。"
		pcall(Tooltips.CreateTextOnlyTooltip, btn, W(tip))
	end
end

function BookTemplate.OnPasteMouseOverEnd()
	local btn = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if btn and DoesWindowNameExist(btn) then
		WindowSetAlpha(btn, COPY_ALPHA_IDLE)
	end
end

function BookTemplate.OnSaveMouseOver()
	local btn = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btn or not DoesWindowNameExist(btn) then return end
	WindowSetAlpha(btn, COPY_ALPHA_HOVER)
	if Tooltips and Tooltips.CreateTextOnlyTooltip then
		local tip = IsEN()
			and "Save title, author, and current spread pages to the server now."
			or "タイトル・著者名・表示中ページの文章をサーバーへ今すぐ保存します。"
		pcall(Tooltips.CreateTextOnlyTooltip, btn, W(tip))
	end
end

function BookTemplate.OnSaveMouseOverEnd()
	local btn = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if btn and DoesWindowNameExist(btn) then
		WindowSetAlpha(btn, COPY_ALPHA_IDLE)
	end
end

----------------------------------------------------------------
-- BUG-430: Export All Pages (Async 2-Page Batch Reader -> Clipboard)
-- Strictly read-only (NEVER calls GumpManagerSendBookPages; BUG-283 safe).
----------------------------------------------------------------
BookTemplate.ExportStates     = BookTemplate.ExportStates or {}
BookTemplate.EXPORT_TICK_NAME = "ArtemisBookExportAll"

local EXPORT_BATCH_COOLDOWN = 0.08
local EXPORT_BATCH_TIMEOUT  = 1.50
local EXPORT_MAX_RETRIES    = 1

local UpdateExportBtnVisual
local SyncExportScheduler
local FinishExportAll
local DispatchNextExportBatch
local OnExportAllTick

local function IsWLineBlank(wline)
	if not wline or wline == L"" then return true end
	local s = ToUtf8Line(wline)
	if s == "" then return true end
	s = string.gsub(s, "\227\128\128", "") -- full-width space U+3000
	s = string.gsub(s, "[%s\r\n]+", "")
	return s == ""
end

local function GetNormalizedPageLinesForExport(bookWin, st, pageNum)
	if st.canEdit and pageNum > 0 then
		if st.pageNums[1] == pageNum and st.slotLoaded[1] == true then
			return CollectPageLines(bookWin, 1, true)
		end
		if st.pageNums[2] == pageNum and st.slotLoaded[2] == true then
			return CollectPageLines(bookWin, 2, true)
		end
	end
	local rawW = st.pageCache and st.pageCache[pageNum]
	local split = SplitWStringLines(rawW)
	local lastNonEmpty = 0
	for i = 1, #split do
		if not IsWLineBlank(split[i]) then
			lastNonEmpty = i
		end
	end
	local out = {}
	for i = 1, lastNonEmpty do
		out[i] = split[i] or L""
	end
	return out
end

UpdateExportBtnVisual = function(bookWin, exp)
	if not bookWin then return end
	local btn = bookWin .. "Page2ExportAllBtn"
	if not DoesWindowNameExist(btn) then return end
	local en = IsEN()
	if exp then
		WindowSetAlpha(btn, COPY_ALPHA_HOVER)
		if DoesWindowNameExist(btn .. "Label") then
			local done = math.min(exp.doneCount or 0, exp.totalPages or 0)
			local total = exp.totalPages or 0
			local txt
			if total >= 100 then
				-- BUG-431: Compact 3-digit progress so 100/200-page books never clip inside 72px
				txt = en and string.format("%d/%d", done, total) or string.format("読%d/%d", done, total)
			else
				txt = en and string.format("Read %d/%d", done, total) or string.format("読取 %d/%d", done, total)
			end
			LabelSetText(btn .. "Label", W(txt))
		end
	else
		WindowSetAlpha(btn, COPY_ALPHA_IDLE)
		if DoesWindowNameExist(btn .. "Label") then
			LabelSetText(btn .. "Label", W(en and "All" or "全出力"))
		end
	end
end

SyncExportScheduler = function()
	if not (Artemis and Artemis.Scheduler) then return end
	if next(BookTemplate.ExportStates) ~= nil then
		if Artemis.Scheduler.Register then
			Artemis.Scheduler.Register(BookTemplate.EXPORT_TICK_NAME, "frame", OnExportAllTick)
		end
	else
		if Artemis.Scheduler.Unregister then
			Artemis.Scheduler.Unregister(BookTemplate.EXPORT_TICK_NAME)
		end
	end
end

function BookTemplate.CancelExportAllForBook(bookId, notifyUser)
	local exp = bookId and BookTemplate.ExportStates[bookId]
	if not exp then return false end
	BookTemplate.ExportStates[bookId] = nil
	UpdateExportBtnVisual(exp.bookWin, nil)
	SyncExportScheduler()
	if notifyUser and WindowUtils and WindowUtils.ChatPrint then
		local msg = IsEN()
			and "[Book] Cancelled full-book export."
			or "[本] 全ページ一括出力をキャンセルしました。"
		pcall(WindowUtils.ChatPrint, W(msg), SystemData.ChatLogFilters.SYSTEM)
	end
	return true
end

FinishExportAll = function(bookId)
	local exp = bookId and BookTemplate.ExportStates[bookId]
	local st = bookId and BookTemplate.OpenBooks[bookId]
	if not exp or not st then
		if bookId then BookTemplate.ExportStates[bookId] = nil end
		SyncExportScheduler()
		return
	end

	local bookWin = exp.bookWin
	local en = IsEN()
	local totalPages = tonumber(exp.totalPages) or tonumber(st.numPages) or 0

	-- Latest cover metadata (prioritize unsaved EditTitle / EditAuthor if editable)
	local titleW = st.title or L""
	local authorW = st.author or L""
	if st.canEdit and bookWin then
		local tp = bookWin .. "Page1TitlePage"
		if DoesWindowNameExist(tp .. "EditTitle") then
			titleW = TextEditBoxGetText(tp .. "EditTitle") or L""
		end
		if DoesWindowNameExist(tp .. "EditAuthor") then
			authorW = TextEditBoxGetText(tp .. "EditAuthor") or L""
		end
	end
	if Artemis and Artemis.RepairUtf8MojibakeW then
		titleW  = Artemis.RepairUtf8MojibakeW(titleW)
		authorW = Artemis.RepairUtf8MojibakeW(authorW)
	end

	local failedSet = {}
	local failedList = exp.failedPages or {}
	for i = 1, #failedList do
		failedSet[failedList[i]] = true
	end

	local pageLinesMap = {}
	local lastContentPage = 0
	local nonEmptyPageCount = 0
	for p = 1, totalPages do
		local lines = GetNormalizedPageLinesForExport(bookWin, st, p)
		pageLinesMap[p] = lines
		if #lines > 0 then
			nonEmptyPageCount = nonEmptyPageCount + 1
			lastContentPage = p
		elseif failedSet[p] then
			lastContentPage = p
		end
	end

	local linesOut = {}
	if exp.plainMode then
		-- Shift+Click: Plain body text only (for Bulk Paste / copying to another book)
		for p = 1, lastContentPage do
			local lines = pageLinesMap[p]
			if #lines > 0 then
				for i = 1, #lines do
					linesOut[#linesOut + 1] = lines[i]
				end
			else
				linesOut[#linesOut + 1] = L""
			end
		end
	else
		-- Normal Click: Structured archive output (Cover + --- Page N ---)
		linesOut[#linesOut + 1] = W(en and "[Cover] " or "[表紙] ") .. titleW .. W(" / by ") .. authorW
		for p = 1, lastContentPage do
			linesOut[#linesOut + 1] = L""
			linesOut[#linesOut + 1] = W("--- Page " .. tostring(p) .. " ---")
			if failedSet[p] then
				linesOut[#linesOut + 1] = W(en and "(failed to read)" or "（読取失敗）")
			else
				local lines = pageLinesMap[p]
				for i = 1, #lines do
					linesOut[#linesOut + 1] = lines[i]
				end
			end
		end
	end

	pcall(Artemis.RequestClipboardCopy, linesOut)

	BookTemplate.ExportStates[bookId] = nil
	UpdateExportBtnVisual(bookWin, nil)
	SyncExportScheduler()

	if WindowUtils and WindowUtils.ChatPrint then
		local summary
		if exp.plainMode then
			summary = en
				and string.format("[Book] Exported plain body: %d non-empty of %d pages (last page %d, %d lines) sent to clipboard (requires UOUILauncher running).", nonEmptyPageCount, totalPages, lastContentPage, #linesOut)
				or string.format("[本] 全ページ出力完了（プレーン本文）：全 %d頁中 内容あり %d頁（最終記載 %d頁・計 %d行）をクリップボードへ送信しました（※コピーには UOUILauncher 起動が必要）。", totalPages, nonEmptyPageCount, lastContentPage, #linesOut)
		else
			summary = en
				and string.format("[Book] Exported all pages: %d non-empty of %d pages (last page %d, %d lines) sent to clipboard (requires UOUILauncher running).", nonEmptyPageCount, totalPages, lastContentPage, #linesOut)
				or string.format("[本] 全ページ出力完了：全 %d頁中 内容あり %d頁（最終記載 %d頁・計 %d行）をクリップボードへ送信しました（※コピーには UOUILauncher 起動が必要）。", totalPages, nonEmptyPageCount, lastContentPage, #linesOut)
		end
		if #failedList > 0 then
			local pStrs = {}
			local maxShow = math.min(#failedList, 10)
			for i = 1, maxShow do pStrs[i] = tostring(failedList[i]) end
			local pageListStr = table.concat(pStrs, ", ")
			if #failedList > maxShow then
				pageListStr = pageListStr .. ", ..."
			end
			local warnSuffix = en
				and string.format(" (Failed %d page(s): Page %s)", #failedList, pageListStr)
				or string.format(" ※未取得 %d頁（Page %s）", #failedList, pageListStr)
			summary = summary .. warnSuffix
		end
		pcall(WindowUtils.ChatPrint, W(summary), SystemData.ChatLogFilters.SYSTEM)
	end
end

DispatchNextExportBatch = function(exp)
	if not exp then return end
	local st = BookTemplate.OpenBooks[exp.bookId]
	if not st or not DoesWindowNameExist(exp.bookWin) then
		BookTemplate.CancelExportAllForBook(exp.bookId, false)
		return
	end
	if not exp.pendingQueue or #exp.pendingQueue == 0 then
		FinishExportAll(exp.bookId)
		return
	end

	local req = {}
	local recv = {}
	for _ = 1, 2 do
		if #exp.pendingQueue == 0 then break end
		local p = table.remove(exp.pendingQueue, 1)
		req[#req + 1] = p
		recv[p] = false
	end

	exp.inFlight = {
		pages    = req,
		received = recv,
		elapsed  = 0.0,
		retries  = 0,
	}
	UpdateExportBtnVisual(exp.bookWin, exp)

	if type(GumpManagerRequestBookPages) == "function" then
		pcall(GumpManagerRequestBookPages, exp.bookId, req)
	else
		-- No request API available: mark batch as failed to avoid infinite wait
		for i = 1, #req do
			exp.failedPages[#exp.failedPages + 1] = req[i]
			exp.doneCount = (exp.doneCount or 0) + 1
		end
		exp.inFlight = nil
		exp.cooldown = 0.0
	end
end

OnExportAllTick = function(dt)
	local delta = tonumber(dt) or 0.03
	if delta <= 0 then delta = 0.016 end
	local ids = {}
	for bId, _ in pairs(BookTemplate.ExportStates) do
		ids[#ids + 1] = bId
	end
	for i = 1, #ids do
		local bookId = ids[i]
		local exp = BookTemplate.ExportStates[bookId]
		if exp then
			local st = BookTemplate.OpenBooks[bookId]
			if not st or not DoesWindowNameExist(exp.bookWin) then
				BookTemplate.CancelExportAllForBook(bookId, false)
			elseif exp.inFlight then
				exp.inFlight.elapsed = (exp.inFlight.elapsed or 0.0) + delta
				if exp.inFlight.elapsed >= EXPORT_BATCH_TIMEOUT then
					local missing = {}
					for j = 1, #exp.inFlight.pages do
						local p = exp.inFlight.pages[j]
						if not exp.inFlight.received[p] then
							missing[#missing + 1] = p
						end
					end
					if #missing == 0 then
						exp.inFlight = nil
						exp.cooldown = EXPORT_BATCH_COOLDOWN
					elseif (exp.inFlight.retries or 0) < EXPORT_MAX_RETRIES then
						exp.inFlight.retries = (exp.inFlight.retries or 0) + 1
						exp.inFlight.elapsed = 0.0
						if type(GumpManagerRequestBookPages) == "function" then
							pcall(GumpManagerRequestBookPages, bookId, missing)
						end
					else
						for j = 1, #missing do
							exp.failedPages[#exp.failedPages + 1] = missing[j]
							exp.doneCount = (exp.doneCount or 0) + 1
						end
						exp.inFlight = nil
						exp.cooldown = EXPORT_BATCH_COOLDOWN
						UpdateExportBtnVisual(exp.bookWin, exp)
					end
				end
			else
				exp.cooldown = (exp.cooldown or 0.0) - delta
				if exp.cooldown <= 0.0 then
					DispatchNextExportBatch(exp)
				end
			end
		end
	end
end

function BookTemplate.OnExportAllPagesReceived(bookId, pageNums)
	local exp = bookId and BookTemplate.ExportStates[bookId]
	if not exp or not exp.inFlight or type(pageNums) ~= "table" then return end

	local changed = false
	for _, p in ipairs(pageNums) do
		if exp.inFlight.received[p] == false then
			exp.inFlight.received[p] = true
			exp.doneCount = (exp.doneCount or 0) + 1
			changed = true
		end
	end
	if not changed then return end

	local allReceived = true
	for i = 1, #exp.inFlight.pages do
		if not exp.inFlight.received[exp.inFlight.pages[i]] then
			allReceived = false
			break
		end
	end

	UpdateExportBtnVisual(exp.bookWin, exp)
	if allReceived then
		exp.inFlight = nil
		if not exp.pendingQueue or #exp.pendingQueue == 0 then
			FinishExportAll(bookId)
		else
			exp.cooldown = EXPORT_BATCH_COOLDOWN
		end
	end
end

function BookTemplate.OnExportAllClick(flags, x, y)
	local bookWin, bookId = ResolveBookWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	if not bookWin or not bookId then return end
	local st = BookTemplate.OpenBooks[bookId]
	if not st then return end

	-- Re-click while exporting -> cancel safely
	if BookTemplate.ExportStates[bookId] then
		BookTemplate.CancelExportAllForBook(bookId, true)
		return
	end

	local shiftMask = (SystemData and SystemData.ButtonFlags and SystemData.ButtonFlags.SHIFT) or 4
	local plainMode = (math.floor((tonumber(flags) or 0) / shiftMask) % 2 == 1)
	local totalPages = math.max(0, tonumber(st.numPages) or 0)

	local pendingQueue = {}
	local doneCount = 0
	for p = 1, totalPages do
		local isLoadedVisible = (st.pageNums[1] == p and st.slotLoaded[1] == true)
			or (st.pageNums[2] == p and st.slotLoaded[2] == true)
		if st.isPreview or isLoadedVisible or (st.pageCache and st.pageCache[p] ~= nil) then
			doneCount = doneCount + 1
		else
			pendingQueue[#pendingQueue + 1] = p
		end
	end

	local exp = {
		bookId       = bookId,
		bookWin      = bookWin,
		plainMode    = plainMode,
		totalPages   = totalPages,
		pendingQueue = pendingQueue,
		inFlight     = nil,
		cooldown     = 0.0,
		failedPages  = {},
		doneCount    = doneCount,
	}
	BookTemplate.ExportStates[bookId] = exp

	if st.isPreview or #pendingQueue == 0 then
		FinishExportAll(bookId)
		return
	end

	if WindowUtils and WindowUtils.ChatPrint then
		local startMsg = IsEN()
			and string.format("[Book] Started reading all pages (%d total / %d to fetch; click again to cancel).", totalPages, #pendingQueue)
			or string.format("[本] 全ページ読取を開始しました（全 %d頁 / 未取得 %d頁・再クリックでキャンセル可能）。", totalPages, #pendingQueue)
		pcall(WindowUtils.ChatPrint, W(startMsg), SystemData.ChatLogFilters.SYSTEM)
	end

	UpdateExportBtnVisual(bookWin, exp)
	SyncExportScheduler()
	DispatchNextExportBatch(exp)
end

function BookTemplate.OnExportAllMouseOver()
	local btn = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btn or not DoesWindowNameExist(btn) then return end
	WindowSetAlpha(btn, COPY_ALPHA_HOVER)
	local _, bookId = ResolveBookWindow(btn)
	local isExporting = (bookId ~= nil and BookTemplate.ExportStates[bookId] ~= nil)
	if Tooltips and Tooltips.CreateTextOnlyTooltip then
		local en = IsEN()
		local tip
		if isExporting then
			tip = en
				and "Reading all pages... Click again to cancel safely."
				or "全ページを読み取り中です。もう一度クリックすると安全にキャンセルします。"
		else
			tip = en
				and "Export all pages (cover + pages 1..N, trimming trailing blank pages) to the clipboard.\n[Shift+Click] Plain body text only without page separators (for Bulk Paste copying)."
				or "本の全ページ（表紙＋本文1〜最終頁）を一括読取し、末尾の空白ページを省いてクリップボードへコピーします。\n[Shift+クリック] ページ区切りなしのプレーン本文のみ出力（別本への一括貼付・写本向け）"
		end
		pcall(Tooltips.CreateTextOnlyTooltip, btn, W(tip))
	end
end

function BookTemplate.OnExportAllMouseOverEnd()
	local btn = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btn or not DoesWindowNameExist(btn) then return end
	local _, bookId = ResolveBookWindow(btn)
	if bookId ~= nil and BookTemplate.ExportStates[bookId] ~= nil then
		WindowSetAlpha(btn, COPY_ALPHA_HOVER)
	else
		WindowSetAlpha(btn, COPY_ALPHA_IDLE)
	end
end

----------------------------------------------------------------
-- BUG-275: Hybrid Bulk Paste / Import Window & Async Page Writer
----------------------------------------------------------------
BookTemplate.ImportState = {
	bookId        = nil,
	bookWin       = nil,
	wrapMode      = "cc",    -- "cc" (156px) | "sa" (188px) | "raw" (no wrap)
	linesPerPage  = 10,      -- 8 | 10
	startMode     = "first", -- "first" (Page 1) | "current"
	clearTail     = false,   -- default OFF (safety against accidental wipe)
	rawLinesW       = {},      -- Lossless authoritative UTF-16 lines buffer (>4000 chars safe)
	lastSetPreviewW = nil,     -- BUG-432: Guard against async OnTextChanged clobbering lossless rawLinesW
	previewPages    = {},      -- Computed array of page line tables { {line1..lineN}, ... }
	totalOutLines = 0,
	overflowLines = 0,
	startPage     = 1,
	statusMsg     = "",
	statusKind    = "info",  -- "info" | "ok" | "warn"
	writing       = false,
	writeQueue    = nil,     -- { { p1, p2, lines1, lines2 }, ... }
	writeIdx      = 0,
	writeTotalPgs = 0,
	writeDonePgs  = 0,
	writeTotalLn  = 0,
	writeAccum    = 0.0,
	writtenMap    = nil,     -- [pageNum] -> joined wstring (for live refresh of visible spread)
}
BookTemplate._suppressImportEditSync = false

local BULK_WRITE_TICK_NAME = "ArtemisBookBulkWriteTick"

local function SplitAllWStringLines(wstr)
	local out = {}
	if not wstr or wstr == L"" then return out end
	local nl = L"\n"
	local cr = L"\r"
	local pos = 1
	local len = wstring.len(wstr)
	while true do
		local found = wstring.find(wstr, nl, pos, true)
		local seg
		if found then
			seg = wstring.sub(wstr, pos, found - 1)
			pos = found + 1
		else
			seg = wstring.sub(wstr, pos, len)
		end
		local slen = wstring.len(seg)
		if slen > 0 and wstring.sub(seg, slen, slen) == cr then
			seg = wstring.sub(seg, 1, slen - 1)
		end
		out[#out + 1] = seg
		if not found then break end
	end
	return out
end

local function WrapSingleWLine(wline, maxPx)
	if not wline or wline == L"" then
		return { L"" }
	end
	local len = wstring.len(wline)
	local out = {}
	local segStart = 1
	local acc = 0
	for i = 1, len do
		local ch = wstring.sub(wline, i, i)
		local w = MeasureWCharPx(ch)
		if i > segStart and (acc + w) > maxPx then
			out[#out + 1] = wstring.sub(wline, segStart, i - 1)
			segStart = i
			acc = w
		else
			acc = acc + w
		end
	end
	out[#out + 1] = wstring.sub(wline, segStart, len)
	return out
end

local function JoinWLines(linesTbl)
	local res = L""
	if not linesTbl then return res end
	for i = 1, #linesTbl do
		if i > 1 then res = res .. L"\n" end
		res = res .. (linesTbl[i] or L"")
	end
	return res
end

function BookTemplate.RecomputeImportPreview()
	local IS = BookTemplate.ImportState
	local st = IS.bookId and BookTemplate.OpenBooks[IS.bookId]
	local maxPages = (st and tonumber(st.numPages)) or 20

	local startPage = 1
	if IS.startMode == "current" and st and st.pageNums then
		local p1 = tonumber(st.pageNums[1]) or 0
		startPage = (p1 <= 0) and 1 or p1
	end
	if startPage > maxPages then startPage = maxPages end
	IS.startPage = startPage

	local wrapped = {}
	local raw = IS.rawLinesW or {}
	local wm = (IS.wrapMode == "raw") and "raw" or "cc"
	local maxPx = BookTemplate.CC_MAX_LINE_PX

	for i = 1, #raw do
		local lineW = raw[i] or L""
		if wm == "raw" then
			wrapped[#wrapped + 1] = lineW
		else
			local subs = WrapSingleWLine(lineW, maxPx)
			for j = 1, #subs do
				wrapped[#wrapped + 1] = subs[j]
			end
		end
	end

	-- Trim trailing completely empty lines
	while #wrapped > 0 and wrapped[#wrapped] == L"" do
		table.remove(wrapped)
	end

	local lpp = (IS.linesPerPage == 8) and 8 or 10
	local availPages = math.max(0, maxPages - startPage + 1)
	local maxLinesCap = availPages * lpp
	local totalLines = #wrapped
	local overflow = math.max(0, totalLines - maxLinesCap)

	local pages = {}
	local useLines = math.min(totalLines, maxLinesCap)
	local idx = 1
	while idx <= useLines do
		local pg = {}
		local lastIdx = math.min(useLines, idx + lpp - 1)
		for k = idx, lastIdx do
			pg[#pg + 1] = wrapped[k]
		end
		pages[#pages + 1] = pg
		idx = lastIdx + 1
	end

	IS.previewPages  = pages
	IS.totalOutLines = totalLines
	IS.overflowLines = overflow
end

local function StopBulkWriteTick()
	local IS = BookTemplate.ImportState
	IS.writing    = false
	IS.writeQueue = nil
	IS.writeIdx   = 0
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister then
		Artemis.Scheduler.Unregister(BULK_WRITE_TICK_NAME)
	end
end

function BookTemplate.CancelBulkWriteForBook(bookId)
	local IS = BookTemplate.ImportState
	if IS.writing and (not bookId or IS.bookId == bookId) then
		StopBulkWriteTick()
		IS.statusMsg  = IsEN() and "Bulk write canceled." or "一括書き込みを中止しました。"
		IS.statusKind = "warn"
		BookTemplate.RefreshImportWindowUI()
	end
	if bookId and IS.bookId == bookId and DoesWindowNameExist(BookTemplate.IMPORT_WIN) then
		WindowSetShowing(BookTemplate.IMPORT_WIN, false)
	end
end

local function OnBulkWriteTick(dt)
	local IS = BookTemplate.ImportState
	if not IS.writing or not IS.writeQueue then
		StopBulkWriteTick()
		return
	end
	local st = IS.bookId and BookTemplate.OpenBooks[IS.bookId]
	if not st or not st.canEdit or not (IS.bookWin and DoesWindowNameExist(IS.bookWin)) then
		StopBulkWriteTick()
		IS.statusMsg  = IsEN() and "Stopped: target book was closed." or "対象の本が閉じられたため書き込みを停止しました。"
		IS.statusKind = "warn"
		BookTemplate.RefreshImportWindowUI()
		return
	end

	local d = tonumber(dt) or 0.016
	if d <= 0 or d > 0.25 then d = 0.016 end
	IS.writeAccum = IS.writeAccum + d
	if IS.writeAccum < 0.20 then
		return
	end
	IS.writeAccum = 0.0

	IS.writeIdx = IS.writeIdx + 1
	local batch = IS.writeQueue[IS.writeIdx]
	if not batch then
		-- Finished all batches!
		local donePgs = IS.writeDonePgs
		local doneLns = IS.writeTotalLn
		local writtenMap = IS.writtenMap or {}
		StopBulkWriteTick()

		-- Immediately refresh currently visible spread in the open book
		local curP1 = st.pageNums and st.pageNums[1] or 0
		local curP2 = st.pageNums and st.pageNums[2] or 1
		if curP1 == 0 then
			if writtenMap[curP2] ~= nil then
				PopulatePageLines(IS.bookWin, 2, true, writtenMap[curP2])
			end
		else
			if writtenMap[curP1] ~= nil then
				PopulatePageLines(IS.bookWin, 1, true, writtenMap[curP1])
			end
			if curP2 <= (st.numPages or 0) and writtenMap[curP2] ~= nil then
				PopulatePageLines(IS.bookWin, 2, true, writtenMap[curP2])
			end
		end
		st.dirty = (st.metaDirty == true) or (st.slotDirty[1] == true) or (st.slotDirty[2] == true)

		local doneMsg = IsEN()
			and string.format("[Book] Bulk wrote %d page(s) (%d line(s)).", donePgs, doneLns)
			or string.format("[本] %dページ（%d行）を一括書き込みしました。", donePgs, doneLns)
		IS.statusMsg  = doneMsg
		IS.statusKind = "ok"
		if WindowUtils and WindowUtils.ChatPrint then
			pcall(WindowUtils.ChatPrint, W(doneMsg), SystemData.ChatLogFilters.SYSTEM)
		end
		BookTemplate.RefreshImportWindowUI()
		return
	end

	local pageNums = { batch.p1 }
	local t1 = batch.lines1 or {}
	local t2 = {}
	IS.writtenMap[batch.p1] = JoinWLines(t1)
	st.pageCache[batch.p1] = IS.writtenMap[batch.p1]
	IS.writeDonePgs = IS.writeDonePgs + 1

	if batch.p2 then
		pageNums[2] = batch.p2
		t2 = batch.lines2 or {}
		IS.writtenMap[batch.p2] = JoinWLines(t2)
		st.pageCache[batch.p2] = IS.writtenMap[batch.p2]
		IS.writeDonePgs = IS.writeDonePgs + 1
	end

	if not st.isPreview and type(GumpManagerSendBookPages) == "function" then
		pcall(GumpManagerSendBookPages, IS.bookId, pageNums, t1, t2)
	end

	IS.statusMsg = IsEN()
		and string.format("Writing... %d / %d page(s)", IS.writeDonePgs, IS.writeTotalPgs)
		or string.format("書き込み中... %d / %d ページ", IS.writeDonePgs, IS.writeTotalPgs)
	IS.statusKind = "info"
	BookTemplate.RefreshImportWindowUI()
end

function BookTemplate.StartBulkWrite()
	local IS = BookTemplate.ImportState
	if IS.writing then return end
	local st = IS.bookId and BookTemplate.OpenBooks[IS.bookId]
	if not st or not st.canEdit or not (IS.bookWin and DoesWindowNameExist(IS.bookWin)) then
		IS.statusMsg  = IsEN() and "Target book is closed or read-only." or "対象の本が閉じているか編集不可です。"
		IS.statusKind = "warn"
		BookTemplate.RefreshImportWindowUI()
		return
	end

	BookTemplate.RecomputeImportPreview()
	local pages = IS.previewPages or {}
	if #pages == 0 and not IS.clearTail then
		IS.statusMsg  = IsEN() and "No text to write. Load from clipboard or paste text first." or "書き込む文章がありません。先にクリップボード読込または貼り付けを行ってください。"
		IS.statusKind = "warn"
		BookTemplate.RefreshImportWindowUI()
		return
	end

	local maxPages = tonumber(st.numPages) or 20
	local startPg  = IS.startPage or 1
	local pageList = {}
	for i = 1, #pages do
		local pNum = startPg + i - 1
		if pNum <= maxPages then
			pageList[#pageList + 1] = { pageNum = pNum, lines = pages[i] }
		end
	end
	if IS.clearTail then
		local nextPg = startPg + #pages
		for pNum = nextPg, maxPages do
			pageList[#pageList + 1] = { pageNum = pNum, lines = {} }
		end
	end

	if #pageList == 0 then return end

	-- Pack into 2-page spread batches sent at 0.20s interval
	local queue = {}
	local idx = 1
	while idx <= #pageList do
		local a = pageList[idx]
		local b = pageList[idx + 1]
		queue[#queue + 1] = {
			p1     = a.pageNum,
			lines1 = a.lines,
			p2     = b and b.pageNum or nil,
			lines2 = b and b.lines or nil,
		}
		idx = idx + 2
	end

	IS.writing       = true
	IS.writeQueue    = queue
	IS.writeIdx      = 0
	IS.writeTotalPgs = #pageList
	IS.writeDonePgs  = 0
	IS.writeTotalLn  = math.max(0, IS.totalOutLines - IS.overflowLines)
	IS.writeAccum    = 0.20 -- send first batch on next frame immediately
	IS.writtenMap    = {}
	IS.statusMsg     = IsEN()
		and string.format("Writing... 0 / %d page(s)", IS.writeTotalPgs)
		or string.format("書き込み中... 0 / %d ページ", IS.writeTotalPgs)
	IS.statusKind    = "info"

	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Register then
		Artemis.Scheduler.Register(BULK_WRITE_TICK_NAME, "frame", OnBulkWriteTick)
	end
	BookTemplate.RefreshImportWindowUI()
end

function BookTemplate.OnImportEditChanged()
	if BookTemplate._suppressImportEditSync then return end
	local inputName = BookTemplate.IMPORT_WIN .. "EditBoxInput"
	if not DoesWindowNameExist(inputName) then return end
	local IS = BookTemplate.ImportState
	local txtW = TextEditBoxGetText(inputName) or L""
	-- BUG-432: Ignore async OnTextChanged fired by UOSA right after programmatic TextEditBoxSetText
	if IS.lastSetPreviewW ~= nil and txtW == IS.lastSetPreviewW then
		return
	end
	IS.lastSetPreviewW = nil
	local rawLinesW = SplitAllWStringLines(txtW)
	IS.rawLinesW = rawLinesW
	-- BUG-432: Warn immediately if direct Ctrl+V likely hit UOSA.exe native 1,023 UTF-16 char hard cap
	local txtLen = wstring.len(txtW)
	local estCrlfLen = txtLen + math.max(0, #rawLinesW - 1)
	if estCrlfLen >= 1020 or txtLen >= 1000 then
		IS.statusMsg = IsEN()
			and "Warning: UOSA native Ctrl+V truncates at ~1023 chars.\nUse the 'Load from Clipboard' button above for long text."
			or "※UOSA仕様により直接 Ctrl+V は約1023字で途中切れします。\n長文は上の「クリップボードから読込」ボタンをご使用ください。"
		IS.statusKind = "warn"
	elseif IS.statusKind == "warn" then
		IS.statusMsg = ""
		IS.statusKind = "info"
	end
	BookTemplate.RecomputeImportPreview()
	BookTemplate.RefreshImportWindowUI()
end

function BookTemplate.OnImportLoadClipboardClick()
	local IS = BookTemplate.ImportState
	if IS.writing then return end
	IS.statusMsg  = IsEN() and "Reading clipboard via Launcher..." or "ランチャー経由でクリップボードを読込中..."
	IS.statusKind = "info"
	BookTemplate.RefreshImportWindowUI()

	Artemis.RequestClipboardRead(function(ok, status, linesW, fullTextW, previewTruncated)
		if not ok then
			IS.statusMsg = IsEN()
				and "Launcher not running: start UOUILauncher for long text,\nor click the box below and press Ctrl+V (up to ~1000 chars)."
				or "ランチャー未起動のため読込できません。\nUOUILauncherを起動するか、下の枠へ Ctrl+V（約1000字迄）してください。"
			IS.statusKind = "warn"
			BookTemplate.RefreshImportWindowUI()
			return
		end
		if status == "EMPTY" or not linesW or #linesW == 0 then
			IS.statusMsg = IsEN()
				and "Clipboard is empty (or contains no text).\nCopy text in Notepad first."
				or "クリップボードが空（またはテキスト以外）です。\nメモ帳等でコピーしてからお試しください。"
			IS.statusKind = "warn"
			BookTemplate.RefreshImportWindowUI()
			return
		end

		IS.rawLinesW = linesW
		local inputName = BookTemplate.IMPORT_WIN .. "EditBoxInput"
		if DoesWindowNameExist(inputName) then
			-- EditBox maxchars is 4000; keep lossless full linesW in IS.rawLinesW even when >3900 chars!
			local previewW = fullTextW or L""
			local truncated = (previewTruncated == true)
			if truncated or wstring.len(previewW) > 3900 then
				if wstring.len(previewW) > 3900 then
					previewW = wstring.sub(previewW, 1, 3900)
				end
				local suffix = IsEN()
					and "... (Preview truncated / Full text preserved)"
					or "... (以下プレビュー省略 / 全文保持済み)"
				previewW = previewW .. L"\n" .. W(suffix)
				truncated = true
			end
			IS.lastSetPreviewW = previewW
			BookTemplate._suppressImportEditSync = true
			TextEditBoxSetText(inputName, previewW)
			BookTemplate._suppressImportEditSync = false
			if truncated then
				IS.statusMsg = IsEN()
					and string.format("Loaded %d lines from clipboard\n(full text preserved in buffer beyond 4000-char preview).", #linesW)
					or string.format("クリップボードから %d 行を読込（4000字超も欠落ゼロで内部保持中）", #linesW)
			else
				IS.statusMsg = IsEN()
					and string.format("Loaded %d line(s) from clipboard (newlines & Japanese preserved).", #linesW)
					or string.format("クリップボードから %d 行を読み込みました（改行・日本語完全保持）", #linesW)
			end
		end
		IS.statusKind = "ok"
		BookTemplate.RecomputeImportPreview()
		BookTemplate.RefreshImportWindowUI()
	end)
end

function BookTemplate.OnImportClearClick()
	local IS = BookTemplate.ImportState
	if IS.writing then return end
	IS.rawLinesW       = {}
	IS.lastSetPreviewW = nil
	IS.statusMsg       = ""
	IS.statusKind      = "info"
	local inputName = BookTemplate.IMPORT_WIN .. "EditBoxInput"
	if DoesWindowNameExist(inputName) then
		BookTemplate._suppressImportEditSync = true
		TextEditBoxSetText(inputName, L"")
		BookTemplate._suppressImportEditSync = false
	end
	BookTemplate.RecomputeImportPreview()
	BookTemplate.RefreshImportWindowUI()
end

function BookTemplate.CloseImportWindow()
	local IS = BookTemplate.ImportState
	if IS.writing then
		StopBulkWriteTick()
	end
	IS.lastSetPreviewW = nil
	local win = BookTemplate.IMPORT_WIN
	if DoesWindowNameExist(win) then
		local inputName = win .. "EditBoxInput"
		if DoesWindowNameExist(inputName) then
			pcall(WindowAssignFocus, inputName, false)
		end
		WindowSetShowing(win, false)
	end
end

function BookTemplate.EnsureImportWindow()
	local win = BookTemplate.IMPORT_WIN
	if DoesWindowNameExist(win) then return true end
	local UI = Artemis and Artemis.UI
	if not UI then return false end

	local W_W, W_H = 540, 488
	UI.CreateWindow({
		name        = win,
		width       = W_W,
		height      = W_H,
		point       = "center",
		x           = 0,
		y           = 0,
		layer       = "popup",
		visible     = false,
		movable     = true,
		savePos     = true,
		handleInput = true,
	})

	-- Header title & close button
	UI.CreateLabel(win, win .. "Title", {
		text      = "本へ一括貼付（メモ帳コピー＆ペースト）",
		x         = 14,
		y         = 10,
		width     = 470,
		height    = 22,
		fontScale = 0.86,
		wordWrap  = false,
	})
	UI.CreateButton(win, win .. "BtnClose", {
		text      = "×",
		x         = W_W - 34,
		y         = 8,
		width     = 24,
		height    = 24,
		style     = "danger",
		noStripe  = true,
		tooltip   = "一括貼付ウィンドウを閉じます",
		onClick   = function() BookTemplate.CloseImportWindow() end,
	})

	UI.CreateLabel(win, win .. "TargetInfo", {
		text      = "対象: -",
		x         = 14,
		y         = 34,
		width     = W_W - 28,
		height    = 18,
		fontScale = 0.74,
		wordWrap  = false,
	})

	-- Action Bar: Load Clipboard + Clear
	UI.CreateButton(win, win .. "BtnLoadClip", {
		text      = "クリップボードから読込",
		x         = 14,
		y         = 58,
		width     = 224,
		height    = 28,
		style     = "primary",
		noStripe  = true,
		tooltip   = "UOUILauncher.exe 経由でメモ帳からコピーした長文を日本語・改行そのまま1クリック読込します（4000字超も欠落ゼロ）",
		onClick   = function() BookTemplate.OnImportLoadClipboardClick() end,
	})
	UI.CreateButton(win, win .. "BtnClear", {
		text      = "クリア",
		x         = 246,
		y         = 58,
		width     = 76,
		height    = 28,
		style     = "default",
		noStripe  = true,
		tooltip   = "入力欄と読込済みバッファを空にします",
		onClick   = function() BookTemplate.OnImportClearClick() end,
	})
	UI.CreateLabel(win, win .. "PasteHint", {
		text      = "※ 直接Ctrl+Vは約1000字迄\n（長文は左ボタン推奨）",
		x         = 330,
		y         = 56,
		width     = 198,
		height    = 32,
		fontScale = 0.68,
		wordWrap  = true,
	})

	-- Multiline EditBox (Hybrid direct Ctrl+V + preview)
	local eb = win .. "EditBox"
	CreateWindowFromTemplate(eb, "ArtemisBookImportEditBoxTemplate", win)
	if DoesWindowNameExist(eb) then
		WindowSetDimensions(eb, W_W - 28, 174)
		WindowClearAnchors(eb)
		WindowAddAnchor(eb, "topleft", win, "topleft", 14, 94)
		if DoesWindowNameExist(eb .. "BG") then
			WindowSetTintColor(eb .. "BG", 16, 22, 34)
			WindowSetAlpha(eb .. "BG", 0.94)
		end
		if DoesWindowNameExist(eb .. "Border") then
			WindowSetTintColor(eb .. "Border", 84, 118, 168)
			WindowSetAlpha(eb .. "Border", 0.85)
		end
		if DoesWindowNameExist(eb .. "Input") then
			TextEditBoxSetTextColor(eb .. "Input", 235, 242, 252)
		end
	end

	-- Option Row 1: Line Wrap Mode (BUG-434: CC-compatible auto-wrap or Keep Line Breaks)
	UI.CreateLabel(win, win .. "LblWidth", {
		text      = "行幅:",
		x         = 14,
		y         = 278,
		width     = 64,
		height    = 22,
		fontScale = 0.74,
		wordWrap  = false,
	})
	local wOpts = {
		{ key = "cc",  lbl = "自動折り返し (CC互換)", w = 220, tip = "CC・SAどちらでも崩れない互換幅（156px・全角約10字/半角21字）で自動折り返しします" },
		{ key = "raw", lbl = "改行そのまま",           w = 218, tip = "自動折り返しを行わず、元の改行位置をそのまま1行として流し込みます（整形済み文・写本向け）" },
	}
	local ox = 82
	for _, opt in ipairs(wOpts) do
		local k = opt.key
		UI.CreateButton(win, win .. "BtnW_" .. k, {
			text      = opt.lbl,
			x         = ox,
			y         = 276,
			width     = opt.w,
			height    = 24,
			fontScale = 0.72,
			style     = "default",
			noStripe  = true,
			tooltip   = opt.tip,
			onClick   = function()
				BookTemplate.ImportState.wrapMode = k
				BookTemplate.RecomputeImportPreview()
				BookTemplate.RefreshImportWindowUI()
			end,
		})
		ox = ox + opt.w + 6
	end

	-- Option Row 2: Lines per Page (CC & SA shared 10-line standard / 8-line spacious) + Start Page
	UI.CreateLabel(win, win .. "LblLpp", {
		text      = "行数/頁:",
		x         = 14,
		y         = 309,
		width     = 64,
		height    = 22,
		fontScale = 0.74,
		wordWrap  = false,
	})
	UI.CreateButton(win, win .. "BtnLpp10", {
		text      = "10行/頁 (標準)",
		x         = 82,
		y         = 307,
		width     = 114,
		height    = 24,
		fontScale = 0.72,
		style     = "default",
		noStripe  = true,
		tooltip   = "CC・SA共通の標準レイアウト（1ページ10行）で分割します",
		onClick   = function()
			BookTemplate.ImportState.linesPerPage = 10
			BookTemplate.SetImportLinesPerPage(10)
			BookTemplate.RecomputeImportPreview()
			BookTemplate.RefreshImportWindowUI()
		end,
	})
	UI.CreateButton(win, win .. "BtnLpp8", {
		text      = "8行/頁 (余白広め)",
		x         = 202,
		y         = 307,
		width     = 120,
		height    = 24,
		fontScale = 0.72,
		style     = "default",
		noStripe  = true,
		tooltip   = "1ページ8行で分割します（下に2行余白を残す余裕レイアウト）",
		onClick   = function()
			BookTemplate.ImportState.linesPerPage = 8
			BookTemplate.SetImportLinesPerPage(8)
			BookTemplate.RecomputeImportPreview()
			BookTemplate.RefreshImportWindowUI()
		end,
	})

	UI.CreateButton(win, win .. "BtnStartFirst", {
		text      = "1頁目から",
		x         = 328,
		y         = 307,
		width     = 94,
		height    = 24,
		fontScale = 0.72,
		style     = "default",
		noStripe  = true,
		tooltip   = "本の1ページ目から順番に上書き流し込みします",
		onClick   = function()
			BookTemplate.ImportState.startMode = "first"
			BookTemplate.RecomputeImportPreview()
			BookTemplate.RefreshImportWindowUI()
		end,
	})
	UI.CreateButton(win, win .. "BtnStartCur", {
		text      = "現在頁から",
		x         = 428,
		y         = 307,
		width     = 98,
		height    = 24,
		fontScale = 0.72,
		style     = "default",
		noStripe  = true,
		tooltip   = "現在本で開いている左ページから続きとして流し込みます（表紙表示時は自動で1頁目）",
		onClick   = function()
			BookTemplate.ImportState.startMode = "current"
			BookTemplate.RecomputeImportPreview()
			BookTemplate.RefreshImportWindowUI()
		end,
	})

	-- Option Row 3: Optional Clear Tail Toggle
	UI.CreateButton(win, win .. "BtnClearTail", {
		text      = "余剰ページを空白クリア: OFF",
		x         = 14,
		y         = 338,
		width     = 240,
		height    = 24,
		fontScale = 0.72,
		style     = "default",
		noStripe  = true,
		tooltip   = "ONにすると書き込み末尾より後ろの既存ページを空白で上書き消去します（誤消去防止のため既定OFF）",
		onClick   = function()
			BookTemplate.ImportState.clearTail = not BookTemplate.ImportState.clearTail
			BookTemplate.RefreshImportWindowUI()
		end,
	})

	-- Real-time Estimation & Status Summary
	UI.CreateLabel(win, win .. "EstimateLbl", {
		text      = "試算: 0 行 ➔ 0 ページ使用",
		x         = 14,
		y         = 370,
		width     = W_W - 28,
		height    = 20,
		fontScale = 0.72,
		wordWrap  = false,
	})
	UI.CreateLabel(win, win .. "StatusLbl", {
		text      = "",
		x         = 14,
		y         = 394,
		width     = W_W - 28,
		height    = 38,
		fontScale = 0.72,
		wordWrap  = true,
	})

	-- Footer Action Buttons: Write & Cancel
	UI.CreateButton(win, win .. "BtnWrite", {
		text      = "本へ一括書き込み (0.20s間隔)",
		x         = 14,
		y         = 442,
		width     = 346,
		height    = 32,
		style     = "primary",
		noStripe  = true,
		tooltip   = "見開き2ページずつ0.20秒間隔で安全にサーバーへ順次送信します（パケット制限・取りこぼし防止）",
		onClick   = function() BookTemplate.StartBulkWrite() end,
	})
	UI.CreateButton(win, win .. "BtnAbort", {
		text      = "中止 / 閉じる",
		x         = 368,
		y         = 442,
		width     = 158,
		height    = 32,
		style     = "default",
		noStripe  = true,
		tooltip   = "書き込み中は送信を途中中止し、待機中はウィンドウを閉じます",
		onClick   = function()
			if BookTemplate.ImportState.writing then
				BookTemplate.CancelBulkWriteForBook(nil)
			else
				BookTemplate.CloseImportWindow()
			end
		end,
	})

	return true
end

function BookTemplate.RefreshImportWindowUI()
	local win = BookTemplate.IMPORT_WIN
	if not DoesWindowNameExist(win) then return end
	local UI = Artemis and Artemis.UI
	if not UI then return end
	local IS = BookTemplate.ImportState
	local en = IsEN()
	local st = IS.bookId and BookTemplate.OpenBooks[IS.bookId]
	local maxPages = (st and tonumber(st.numPages)) or 20
	local titleStr = (st and st.title and st.title ~= L"") and ((Artemis.S and Artemis.S(st.title)) or WStringToString(st.title)) or (en and "(Untitled)" or "(無題の本)")

	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local textPri = theme.TextPrimary or { r = 235, g = 242, b = 252 }
	local textSec = theme.TextSecondary or { r = 175, g = 192, b = 215 }

	UI.SetText(win .. "TargetInfo", en
		and string.format("Target: %s (%d pages total)", titleStr, maxPages)
		or string.format("対象: %s (全%d頁)", titleStr, maxPages), textSec)
	UI.SetText(win .. "PasteHint", en
		and "Direct Ctrl+V <= ~1000 chars\n(Use button for long text)"
		or "※ 直接Ctrl+Vは約1000字迄\n（長文は左ボタン推奨）", textSec)

	-- Button active highlights
	local curWrap = (IS.wrapMode == "raw") and "raw" or "cc"
	for _, k in ipairs({ "cc", "raw" }) do
		UI.SetButtonStyle(win .. "BtnW_" .. k, (curWrap == k) and "primary" or "default")
	end
	UI.SetButtonStyle(win .. "BtnLpp10",      (IS.linesPerPage ~= 8) and "primary" or "default")
	UI.SetButtonStyle(win .. "BtnLpp8",       (IS.linesPerPage == 8) and "primary" or "default")
	UI.SetButtonStyle(win .. "BtnStartFirst", (IS.startMode == "first") and "primary" or "default")
	UI.SetButtonStyle(win .. "BtnStartCur",   (IS.startMode == "current") and "primary" or "default")
	UI.SetButtonStyle(win .. "BtnClearTail",  IS.clearTail and "warning" or "default",
		IS.clearTail
			and (en and "Clear Trailing Pages: ON" or "余剰ページを空白クリア: ON")
			or  (en and "Clear Trailing Pages: OFF" or "余剰ページを空白クリア: OFF"))

	-- Estimation summary
	local usedPages = #(IS.previewPages or {})
	local endPg = (usedPages > 0) and (IS.startPage + usedPages - 1) or IS.startPage
	local estTxt, estCol
	if IS.overflowLines > 0 then
		estTxt = en
			and string.format("Est: %d lines -> %d pgs (P%d-P%d / Max %d) [! %d lines truncated]", IS.totalOutLines, usedPages, IS.startPage, endPg, maxPages, IS.overflowLines)
			or string.format("試算: 全%d行 ➔ %d頁使用 (P%d〜P%d / 上限%d頁) ※超過%d行切捨", IS.totalOutLines, usedPages, IS.startPage, endPg, maxPages, IS.overflowLines)
		estCol = { r = 248, g = 113, b = 113 }
	else
		estTxt = en
			and string.format("Est: %d line(s) -> %d page(s) (P%d-P%d / Book Max: %d)", IS.totalOutLines, usedPages, IS.startPage, endPg, maxPages)
			or string.format("試算: 全 %d 行 ➔ %d ページ使用（P%d〜P%d / 本の上限: %d頁）", IS.totalOutLines, usedPages, IS.startPage, endPg, maxPages)
		estCol = textPri
	end
	UI.SetText(win .. "EstimateLbl", estTxt, estCol)

	-- Status line
	local stCol = textSec
	if IS.statusKind == "ok" then
		stCol = { r = 74, g = 222, b = 128 }
	elseif IS.statusKind == "warn" then
		stCol = { r = 251, g = 191, b = 36 }
	end
	UI.SetText(win .. "StatusLbl", IS.statusMsg or "", stCol)

	if IS.writing then
		UI.SetButtonStyle(win .. "BtnWrite", "default", en and "Writing..." or "書き込み中...")
		UI.SetButtonStyle(win .. "BtnAbort", "danger", en and "Stop Write" or "送信を中止")
	else
		UI.SetButtonStyle(win .. "BtnWrite", "primary", en and "Bulk Write to Book (0.20s/spread)" or "本へ一括書き込み (0.20s間隔)")
		UI.SetButtonStyle(win .. "BtnAbort", "default", en and "Close" or "閉じる")
	end

	-- Theme sync on EditBox container
	local eb = win .. "EditBox"
	if DoesWindowNameExist(eb .. "BG") and DoesWindowNameExist(eb .. "Input") then
		local isLight = (theme.IsLightTheme == true)
		if isLight then
			WindowSetTintColor(eb .. "BG", 248, 243, 232)
			TextEditBoxSetTextColor(eb .. "Input", 28, 22, 16)
		else
			WindowSetTintColor(eb .. "BG", 16, 22, 34)
			TextEditBoxSetTextColor(eb .. "Input", 235, 242, 252)
		end
	end
end

function BookTemplate.OpenImportWindow(bookId, bookWin)
	if not BookTemplate.EnsureImportWindow() then return end
	local IS = BookTemplate.ImportState
	IS.bookId       = bookId
	IS.bookWin      = bookWin
	IS.wrapMode     = (IS.wrapMode == "raw") and "raw" or "cc"
	IS.linesPerPage = BookTemplate.GetImportLinesPerPage()
	IS.statusMsg    = ""
	IS.statusKind   = "info"
	BookTemplate.RecomputeImportPreview()
	if Artemis.UI and Artemis.UI.ApplyThemeToAll then
		pcall(Artemis.UI.ApplyThemeToAll)
	end
	BookTemplate.RefreshImportWindowUI()
	WindowSetShowing(BookTemplate.IMPORT_WIN, true)
end

----------------------------------------------------------------
-- BUG-437: Quick Page Jump Dialog & Reverse Last-Written Scanner
-- Strictly read-only scan (NEVER calls GumpManagerSendBookPages; BUG-283 safe).
----------------------------------------------------------------
BookTemplate.JUMP_WIN            = "ArtemisBookJumpWindow"
BookTemplate.JUMP_SCAN_TICK_NAME = "ArtemisBookJumpScan"
BookTemplate.JumpState = BookTemplate.JumpState or {
	bookId      = nil,
	bookWin     = nil,
	clickedPage = nil,
	scan        = nil,
	statusMsg   = nil,
	statusKind  = "info", -- "info" | "warn"
}

local JUMP_SCAN_COOLDOWN = 0.08
local JUMP_SCAN_TIMEOUT  = 1.50
local JUMP_SCAN_RETRIES  = 1

local StepJumpScan
local OnJumpScanTick

local function NormalizeFullWidthDigits(s)
	if type(s) ~= "string" then return "" end
	local map = {
		["\239\188\144"] = "0", ["\239\188\145"] = "1", ["\239\188\146"] = "2",
		["\239\188\147"] = "3", ["\239\188\148"] = "4", ["\239\188\149"] = "5",
		["\239\188\150"] = "6", ["\239\188\151"] = "7", ["\239\188\152"] = "8",
		["\239\188\153"] = "9",
	}
	local out = string.gsub(s, "\239\188[\144-\153]", map)
	out = string.gsub(out, "\227\128\128", "")
	out = string.gsub(out, "^%s*(.-)%s*$", "%1")
	return out
end

local function JumpToPageNumber(bookWin, bookId, st, pageNum)
	if not st then return end
	local n = tonumber(pageNum) or 0
	local total = math.max(0, tonumber(st.numPages) or 0)
	if n < 0 then n = 0 end
	if n > total then n = total end
	local targetLeft = (n <= 1) and 0 or (math.floor(n / 2) * 2)
	JumpToSpread(bookWin, bookId, st, targetLeft)
end

local function SyncJumpScanScheduler()
	if not (Artemis and Artemis.Scheduler) then return end
	if BookTemplate.JumpState and BookTemplate.JumpState.scan then
		if Artemis.Scheduler.Register then
			Artemis.Scheduler.Register(BookTemplate.JUMP_SCAN_TICK_NAME, "frame", OnJumpScanTick)
		end
	else
		if Artemis.Scheduler.Unregister then
			Artemis.Scheduler.Unregister(BookTemplate.JUMP_SCAN_TICK_NAME)
		end
	end
end

function BookTemplate.CancelJumpScan(notifyStatus)
	local JS = BookTemplate.JumpState
	if not JS or not JS.scan then return false end
	JS.scan = nil
	SyncJumpScanScheduler()
	if notifyStatus then
		JS.statusMsg  = IsEN() and "Cancelled scanning for last written page." or "最終頁の探索を中止しました。"
		JS.statusKind = "info"
	end
	BookTemplate.RefreshJumpWindowUI()
	return true
end

function BookTemplate.CloseJumpWindow()
	local JS = BookTemplate.JumpState
	if JS then
		BookTemplate.CancelJumpScan(false)
		JS.statusMsg  = nil
		JS.statusKind = "info"
	end
	local win = BookTemplate.JUMP_WIN
	if DoesWindowNameExist(win) then
		local inputName = win .. "InputBoxInput"
		if DoesWindowNameExist(inputName) then
			pcall(WindowAssignFocus, inputName, false)
		end
		WindowSetShowing(win, false)
	end
end

function BookTemplate.CloseJumpWindowForBook(bookId)
	local JS = BookTemplate.JumpState
	if JS and bookId and JS.bookId == bookId then
		BookTemplate.CloseJumpWindow()
		JS.bookId  = nil
		JS.bookWin = nil
	end
end

local function IsPageCachedForJumpScan(st, pageNum)
	if not st or pageNum <= 0 then return true end
	if st.isPreview then return true end
	if (st.pageNums[1] == pageNum and st.slotLoaded[1] == true)
		or (st.pageNums[2] == pageNum and st.slotLoaded[2] == true) then
		return true
	end
	return (st.pageCache ~= nil and st.pageCache[pageNum] ~= nil)
end

local function CompleteJumpScanFound(bookWin, bookId, st, foundPage)
	BookTemplate.CancelJumpScan(false)
	JumpToPageNumber(bookWin, bookId, st, foundPage)
	BookTemplate.CloseJumpWindow()
end

local function CompleteJumpScanBlank(bookWin, bookId, st)
	local JS = BookTemplate.JumpState
	BookTemplate.CancelJumpScan(false)
	JumpToSpread(bookWin, bookId, st, 0)
	local en = IsEN()
	JS.statusMsg  = en and "No written pages found (blank book)." or "文章が書かれたページがありません（白紙の本）"
	JS.statusKind = "warn"
	BookTemplate.RefreshJumpWindowUI()
	if WindowUtils and WindowUtils.ChatPrint then
		local msg = en and "[Book] No written pages found (blank book)." or "[本] 文章が書かれたページがありません（白紙の本）。"
		pcall(WindowUtils.ChatPrint, W(msg), SystemData.ChatLogFilters.SYSTEM)
	end
end

StepJumpScan = function()
	local JS = BookTemplate.JumpState
	local scan = JS and JS.scan
	if not scan then return end
	local st = scan.bookId and BookTemplate.OpenBooks[scan.bookId]
	if not st or not (scan.bookWin and DoesWindowNameExist(scan.bookWin)) then
		BookTemplate.CloseJumpWindow()
		return
	end

	while scan.cursor >= 1 do
		local p = scan.cursor
		if IsPageCachedForJumpScan(st, p) then
			local lines = GetNormalizedPageLinesForExport(scan.bookWin, st, p)
			if #lines > 0 then
				CompleteJumpScanFound(scan.bookWin, scan.bookId, st, p)
				return
			end
			scan.cursor = p - 1
		else
			local req = { p }
			local recv = { [p] = false }
			local nextCur = p - 1
			if nextCur >= 1 and not IsPageCachedForJumpScan(st, nextCur) then
				req[2] = nextCur
				recv[nextCur] = false
				nextCur = nextCur - 1
			end
			scan.cursor = nextCur
			scan.inFlight = {
				pages    = req,
				received = recv,
				elapsed  = 0.0,
				retries  = 0,
			}
			JS.statusMsg = IsEN()
				and string.format("Scanning last text page... P%d", p)
				or string.format("文章の最終頁を探索中... P%d", p)
			JS.statusKind = "info"
			BookTemplate.RefreshJumpWindowUI()
			if type(GumpManagerRequestBookPages) == "function" then
				pcall(GumpManagerRequestBookPages, scan.bookId, req)
				return
			else
				scan.inFlight = nil
			end
		end
	end

	CompleteJumpScanBlank(scan.bookWin, scan.bookId, st)
end

OnJumpScanTick = function(dt)
	local JS = BookTemplate.JumpState
	local scan = JS and JS.scan
	if not scan then
		SyncJumpScanScheduler()
		return
	end
	local st = scan.bookId and BookTemplate.OpenBooks[scan.bookId]
	if not st or not (scan.bookWin and DoesWindowNameExist(scan.bookWin)) then
		BookTemplate.CloseJumpWindow()
		return
	end

	local delta = tonumber(dt) or 0.03
	if delta <= 0 then delta = 0.016 end

	if scan.inFlight then
		scan.inFlight.elapsed = (scan.inFlight.elapsed or 0.0) + delta
		if scan.inFlight.elapsed >= JUMP_SCAN_TIMEOUT then
			local missing = {}
			for i = 1, #scan.inFlight.pages do
				local p = scan.inFlight.pages[i]
				if not scan.inFlight.received[p] then
					missing[#missing + 1] = p
				end
			end
			if #missing == 0 then
				scan.inFlight = nil
				scan.cooldown = JUMP_SCAN_COOLDOWN
			elseif (scan.inFlight.retries or 0) < JUMP_SCAN_RETRIES then
				scan.inFlight.retries = (scan.inFlight.retries or 0) + 1
				scan.inFlight.elapsed = 0.0
				if type(GumpManagerRequestBookPages) == "function" then
					pcall(GumpManagerRequestBookPages, scan.bookId, missing)
				end
			else
				-- Check any page in this batch that DID arrive before skipping timed-out page(s)
				local pages = scan.inFlight.pages
				local recv = scan.inFlight.received
				scan.inFlight = nil
				for i = 1, #pages do
					local p = pages[i]
					if recv[p] then
						local lines = GetNormalizedPageLinesForExport(scan.bookWin, st, p)
						if #lines > 0 then
							CompleteJumpScanFound(scan.bookWin, scan.bookId, st, p)
							return
						end
					end
				end
				scan.cooldown = JUMP_SCAN_COOLDOWN
			end
		end
	else
		scan.cooldown = (scan.cooldown or 0.0) - delta
		if scan.cooldown <= 0.0 then
			StepJumpScan()
		end
	end
end

function BookTemplate.OnJumpScanPagesReceived(bookId, pageNums)
	local JS = BookTemplate.JumpState
	local scan = JS and JS.scan
	if not scan or scan.bookId ~= bookId or not scan.inFlight or type(pageNums) ~= "table" then
		return
	end
	local changed = false
	for _, p in ipairs(pageNums) do
		if scan.inFlight.received[p] == false then
			scan.inFlight.received[p] = true
			changed = true
		end
	end
	if not changed then return end

	for i = 1, #scan.inFlight.pages do
		if not scan.inFlight.received[scan.inFlight.pages[i]] then
			return
		end
	end

	local st = BookTemplate.OpenBooks[bookId]
	if not st or not DoesWindowNameExist(scan.bookWin) then
		BookTemplate.CloseJumpWindow()
		return
	end

	local pages = scan.inFlight.pages
	scan.inFlight = nil
	-- pages is strictly descending (pages[1] > pages[2]); jump immediately on highest non-empty hit
	for i = 1, #pages do
		local p = pages[i]
		local lines = GetNormalizedPageLinesForExport(scan.bookWin, st, p)
		if #lines > 0 then
			CompleteJumpScanFound(scan.bookWin, bookId, st, p)
			return
		end
	end

	if scan.cursor < 1 then
		CompleteJumpScanBlank(scan.bookWin, bookId, st)
	else
		scan.cooldown = JUMP_SCAN_COOLDOWN
	end
end

function BookTemplate.StartFindLastWrittenPage()
	local JS = BookTemplate.JumpState
	if not JS or not JS.bookId then return end
	if JS.scan then
		BookTemplate.CancelJumpScan(true)
		return
	end
	local st = BookTemplate.OpenBooks[JS.bookId]
	if not st or not (JS.bookWin and DoesWindowNameExist(JS.bookWin)) then
		BookTemplate.CloseJumpWindow()
		return
	end
	local total = tonumber(st.numPages) or 0
	if total <= 0 then return end

	JS.scan = {
		bookId   = JS.bookId,
		bookWin  = JS.bookWin,
		cursor   = total,
		inFlight = nil,
		cooldown = 0.0,
	}
	SyncJumpScanScheduler()
	StepJumpScan()
end

function BookTemplate.ConfirmJumpPage()
	local JS = BookTemplate.JumpState
	if not JS or not JS.bookId then return end
	local st = BookTemplate.OpenBooks[JS.bookId]
	if not st or not (JS.bookWin and DoesWindowNameExist(JS.bookWin)) then
		BookTemplate.CloseJumpWindow()
		return
	end

	local win = BookTemplate.JUMP_WIN
	local inputName = win .. "InputBoxInput"
	if not DoesWindowNameExist(inputName) then return end
	local txtW = TextEditBoxGetText(inputName) or L""
	local rawStr = NormalizeFullWidthDigits(ToUtf8Line(txtW))
	local total = math.max(0, tonumber(st.numPages) or 0)
	local n = (string.match(rawStr, "^%d+$") ~= nil) and tonumber(rawStr) or nil

	if n == nil or n < 0 or n > total then
		JS.statusMsg = IsEN()
			and string.format("Enter a number (0-%d).", total)
			or string.format("0〜%d の数字を入力してください", total)
		JS.statusKind = "warn"
		BookTemplate.RefreshJumpWindowUI()
		pcall(WindowAssignFocus, inputName, true)
		return
	end

	BookTemplate.CancelJumpScan(false)
	JumpToPageNumber(JS.bookWin, JS.bookId, st, n)
	BookTemplate.CloseJumpWindow()
end

function BookTemplate.QuickJumpPreset(mode)
	local JS = BookTemplate.JumpState
	if not JS or not JS.bookId then return end
	local st = BookTemplate.OpenBooks[JS.bookId]
	if not st or not (JS.bookWin and DoesWindowNameExist(JS.bookWin)) then
		BookTemplate.CloseJumpWindow()
		return
	end
	BookTemplate.CancelJumpScan(false)
	local total = math.max(0, tonumber(st.numPages) or 0)
	if mode == "cover" then
		JumpToPageNumber(JS.bookWin, JS.bookId, st, 0)
	elseif mode == "mid" then
		local mid = math.max(1, math.floor(total / 2))
		JumpToPageNumber(JS.bookWin, JS.bookId, st, mid)
	elseif mode == "end" then
		JumpToPageNumber(JS.bookWin, JS.bookId, st, total)
	end
	BookTemplate.CloseJumpWindow()
end

function BookTemplate.EnsureJumpWindow()
	local win = BookTemplate.JUMP_WIN
	if DoesWindowNameExist(win) then return true end
	local UI = Artemis and Artemis.UI
	if not UI then return false end

	local W_W, W_H = 288, 154
	UI.CreateWindow({
		name        = win,
		width       = W_W,
		height      = W_H,
		point       = "center",
		x           = 0,
		y           = 0,
		layer       = "popup",
		visible     = false,
		movable     = true,
		savePos     = false,
		handleInput = true,
	})

	-- Header
	UI.CreateLabel(win, win .. "Title", {
		text      = "ページ移動",
		x         = 12,
		y         = 9,
		width     = 236,
		height    = 20,
		fontScale = 0.80,
		wordWrap  = false,
	})
	UI.CreateButton(win, win .. "BtnClose", {
		text      = "×",
		x         = 256,
		y         = 7,
		width     = 22,
		height    = 22,
		style     = "danger",
		noStripe  = true,
		tooltip   = "ページ移動ダイアログを閉じます",
		onClick   = function() BookTemplate.CloseJumpWindow() end,
	})

	-- Row 1: Direct Page Number Input + Go Button
	UI.CreateEditBox(win, win .. "InputBox", {
		x        = 12,
		y        = 36,
		width    = 174,
		height   = 26,
		text     = "",
		onEnter  = function() BookTemplate.ConfirmJumpPage() end,
		onEscape = function() BookTemplate.CloseJumpWindow() end,
	})
	UI.CreateButton(win, win .. "BtnGo", {
		text      = "移動",
		x         = 192,
		y         = 36,
		width     = 84,
		height    = 26,
		style     = "primary",
		noStripe  = true,
		tooltip   = "入力したページ番号へ移動します（Enterキーでも実行可）",
		onClick   = function() BookTemplate.ConfirmJumpPage() end,
	})

	-- Row 2: Hint / Validation / Scan Progress
	UI.CreateLabel(win, win .. "HintLbl", {
		text      = "",
		x         = 12,
		y         = 67,
		width     = 264,
		height    = 18,
		fontScale = 0.68,
		wordWrap  = false,
	})

	-- Row 3: Quick Jump Row 1 (Last Written / Book End)
	UI.CreateButton(win, win .. "BtnLastWritten", {
		text      = "文章の最後",
		x         = 12,
		y         = 92,
		width     = 129,
		height    = 24,
		fontScale = 0.72,
		style     = "default",
		noStripe  = true,
		tooltip   = "文章が記載されている最後のページを探して移動します（探索中再クリックで中止）。",
		onClick   = function() BookTemplate.StartFindLastWrittenPage() end,
	})
	UI.CreateButton(win, win .. "BtnBookEnd", {
		text      = "本の最終 (20)",
		x         = 147,
		y         = 92,
		width     = 129,
		height    = 24,
		fontScale = 0.72,
		style     = "default",
		noStripe  = true,
		tooltip   = "この本の物理的な最終ページ（表紙を除く最終頁）へ移動します。",
		onClick   = function() BookTemplate.QuickJumpPreset("end") end,
	})

	-- Row 4: Quick Jump Row 2 (Cover / Middle)
	UI.CreateButton(win, win .. "BtnCover", {
		text      = "表紙 (0)",
		x         = 12,
		y         = 120,
		width     = 129,
		height    = 22,
		fontScale = 0.70,
		style     = "default",
		noStripe  = true,
		tooltip   = "表紙（先頭見開き 0-1頁）へ移動します。",
		onClick   = function() BookTemplate.QuickJumpPreset("cover") end,
	})
	UI.CreateButton(win, win .. "BtnMid", {
		text      = "中央 (10)",
		x         = 147,
		y         = 120,
		width     = 129,
		height    = 22,
		fontScale = 0.70,
		style     = "default",
		noStripe  = true,
		tooltip   = "この本の中央付近のページへ移動します。",
		onClick   = function() BookTemplate.QuickJumpPreset("mid") end,
	})

	return true
end

function BookTemplate.RefreshJumpWindowUI()
	local win = BookTemplate.JUMP_WIN
	if not DoesWindowNameExist(win) then return end
	local UI = Artemis and Artemis.UI
	if not UI then return end
	local JS = BookTemplate.JumpState
	local st = JS and JS.bookId and BookTemplate.OpenBooks[JS.bookId]
	local total = (st and math.max(0, tonumber(st.numPages) or 0)) or 20
	local mid = math.max(1, math.floor(total / 2))
	local curP = (JS and tonumber(JS.clickedPage)) or ((st and st.pageNums and ((st.pageNums[1] > 0 and st.pageNums[1]) or st.pageNums[2])) or 1)
	local en = IsEN()

	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local textPri = theme.TextPrimary or { r = 235, g = 242, b = 252 }
	local textSec = theme.TextSecondary or { r = 175, g = 192, b = 215 }

	UI.SetText(win .. "Title", en and "Go to Page" or "ページ移動", textPri)
	UI.SetButtonStyle(win .. "BtnGo", "primary", en and "Go" or "移動")

	if JS and JS.scan then
		UI.SetButtonStyle(win .. "BtnLastWritten", "warning", en and "Stop Scan" or "探索中止")
	else
		UI.SetButtonStyle(win .. "BtnLastWritten", "default", en and "Last Written" or "文章の最後")
	end
	UI.SetButtonStyle(win .. "BtnBookEnd", "default", en and string.format("Book End (%d)", total) or string.format("本の最終 (%d)", total))
	UI.SetButtonStyle(win .. "BtnCover",   "default", en and "Cover (0)" or "表紙 (0)")
	UI.SetButtonStyle(win .. "BtnMid",     "default", en and string.format("Mid (%d)", mid) or string.format("中央 (%d)", mid))

	local hintText = JS and JS.statusMsg
	local hintCol = textSec
	if hintText and hintText ~= "" then
		if JS.statusKind == "warn" then
			hintCol = { r = 251, g = 191, b = 36 }
		end
	else
		hintText = en
			and string.format("Current: P%d / 0=Cover, 1-%d", curP, total)
			or string.format("現在: P%d / 0=表紙・1〜%d", curP, total)
	end
	UI.SetText(win .. "HintLbl", hintText, hintCol)
end

function BookTemplate.OpenJumpWindow(bookId, bookWin, clickedPage)
	if not BookTemplate.EnsureJumpWindow() then return end
	local JS = BookTemplate.JumpState
	BookTemplate.CancelJumpScan(false)
	JS.bookId      = bookId
	JS.bookWin     = bookWin
	JS.clickedPage = clickedPage
	JS.statusMsg   = nil
	JS.statusKind  = "info"

	local win = BookTemplate.JUMP_WIN
	if bookWin and DoesWindowNameExist(bookWin) then
		WindowClearAnchors(win)
		WindowAddAnchor(win, "center", bookWin, "center", 0, 18)
	end
	local inputName = win .. "InputBoxInput"
	if DoesWindowNameExist(inputName) then
		TextEditBoxSetText(inputName, L"")
	end
	if Artemis.UI and Artemis.UI.ApplyThemeToAll then
		pcall(Artemis.UI.ApplyThemeToAll)
	end
	BookTemplate.RefreshJumpWindowUI()
	WindowSetShowing(win, true)
	if DoesWindowNameExist(inputName) then
		pcall(WindowAssignFocus, inputName, true)
	end
end

function BookTemplate.OnPageNumberClick()
	local lbl = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not lbl then return end
	local bookWin, bookId = ResolveBookWindow(lbl)
	local st = bookId and BookTemplate.OpenBooks[bookId]
	if not st then return end
	local p = string.find(lbl, "Page1Number", 1, true) and (st.pageNums[1] or 0) or (st.pageNums[2] or 1)
	local total = tonumber(st.numPages) or 0
	if p <= 0 or total <= 0 or p > total then return end
	BookTemplate.OpenJumpWindow(bookId, bookWin, p)
end

function BookTemplate.OnPageNumberTooltip()
	local lbl = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not lbl then return end
	local bookWin, bookId = ResolveBookWindow(lbl)
	local st = bookId and BookTemplate.OpenBooks[bookId]
	if not st then return end
	local p = string.find(lbl, "Page1Number", 1, true) and (st.pageNums[1] or 0) or (st.pageNums[2] or 1)
	local total = st.numPages or 0
	if p <= 0 or total <= 0 or p > total then return end
	SetColorForced(lbl, INK_BODY, false)
	if Tooltips and Tooltips.CreateTextOnlyTooltip then
		local tip = IsEN()
			and string.format("Page %d / %d\nClick: Jump to page / Right-click: Close", p, total)
			or string.format("ページ %d / %d\nクリック: 指定ページへ移動 / 右クリック: 閉じる", p, total)
		pcall(Tooltips.CreateTextOnlyTooltip, lbl, W(tip))
	end
end

function BookTemplate.OnPageNumberMouseOverEnd()
	local lbl = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if lbl and DoesWindowNameExist(lbl) then
		SetColorForced(lbl, INK_PAGE, false)
	end
end

function BookTemplate.OnCurlMouseOver()
	local btn = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if btn and DoesWindowNameExist(btn) then
		WindowSetAlpha(btn, CURL_ALPHA_HOVER)
	end
	BookTemplate.OnButtonTooltip()
end

function BookTemplate.OnCurlMouseOverEnd()
	local btn = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if btn and DoesWindowNameExist(btn) then
		WindowSetAlpha(btn, CURL_ALPHA_IDLE)
	end
end

function BookTemplate.OnButtonTooltip()
	local btn = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btn or not Tooltips or not Tooltips.CreateTextOnlyTooltip then return end
	local en = IsEN()
	local tip = nil
	if string.find(btn, "PageDownButton", 1, true) then
		tip = en
			and "Previous spread (auto-saves edits).\n[Double-click] Jump to cover (first page)."
			or "前の見開きページへ戻ります（編集内容は自動保存）。\n[ダブルクリック] 表紙（先頭ページ）へ戻る"
	elseif string.find(btn, "PageUpButton", 1, true) then
		tip = en
			and "Next spread (auto-saves edits).\n[Double-click] Jump to last page."
			or "次の見開きページへ進みます（編集内容は自動保存）。\n[ダブルクリック] 最終ページへ移動"
	elseif string.find(btn, "SaveBtn", 1, true) then
		tip = en and "Save title, author, and current pages to the server now." or "タイトル・著者名・表示中ページの文章をサーバーへ今すぐ保存します。"
	elseif string.find(btn, "CopyBtn", 1, true) then
		tip = en and "Output the open spread text to chat and copy to the clipboard when the Launcher is running." or "現在開いている見開きページの文章をチャット欄へ出力し、ランチャー起動時はクリップボードへ自動コピーします。"
	end
	if tip then
		pcall(Tooltips.CreateTextOnlyTooltip, btn, W(tip))
	end
end

----------------------------------------------------------------
-- Preview Helper (Test Without Holding a Physical Book)
----------------------------------------------------------------
function BookTemplate.OpenPreview(canEdit, numPages)
	local win = "BookTemplate"
	if DoesWindowNameExist(win) then
		DestroyWindow(win)
	end
	BookTemplate._nextPreview = {
		canEdit  = (canEdit ~= false),
		numPages = tonumber(numPages) or 20,
	}
	CreateWindow(win, true)
end

Artemis.BookTemplate = BookTemplate
