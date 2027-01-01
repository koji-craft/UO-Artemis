----------------------------------------------------------------
-- Artemis Important Message Reception Console (GM & Auction Inbox)
-- File: Modules/MessageConsole.lua
--
-- Captures and preserves high-priority in-game notifications that
-- easily scroll away in the standard journal:
--   1. GM Calls, Counselor Replies & Staff Broadcasts (GM channel + Help queue)
--   2. Auction Safe, New Magincia Bazaar & Player Vendor Sales/Alerts
--
-- Features:
--   - Incremental O(delta) Chat TextLog scanner (0.00ms when idle)
--   - Login-burst capture + reload-safe signature deduplication
--   - Persistent dual-path ring buffer (max 100 entries, UAC-safe)
--   - Category filter tabs ([All] / [GM] / [Auction & Vendor])
--   - Full-text bottom detail viewer + 1-click [Test Notice]
--   - Live unread badge & priority color sync with ControlBar
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.MessageConsole = Artemis.MessageConsole or {}

local MC = Artemis.MessageConsole

MC.WindowName          = "ArtemisMessageConsole"
MC.STORE_PRIMARY       = "UserInterface/Artemis/artemis_msg_inbox.dat"
MC.STORE_FALLBACK      = "logs/artemis_msg_inbox.dat"
MC.CURSOR_PRIMARY           = "UserInterface/Artemis/artemis_msg_chat_cursor.dat"
MC.CURSOR_FALLBACK          = "logs/artemis_msg_chat_cursor.dat"
MC.CURSOR_MAX_SIGS          = 32
MC.LOGIN_BOUNDARY_MAX_AGE_SEC = 15
MC.SAVE_KEY_GM              = "ArtemisMsgConsole_CaptureGM"
MC.SAVE_KEY_AUCTION    = "ArtemisMsgConsole_CaptureAuction"

MC.MAX_ENTRIES         = 100
MC.VISIBLE_ROWS        = 7

MC.Entries             = MC.Entries or {} -- Newest last; displayed newest-first
MC._SeenSigs           = MC._SeenSigs or {}
MC._SeenOrder          = MC._SeenOrder or {}
MC._LastChatCount      = 0
MC._LastTailSig        = ""
MC._CursorSigs         = MC._CursorSigs or {}
MC._LastSavedCursorSig = ""
MC._LoadedPlayerId     = 0
MC._LastProcessedGump  = ""
MC._ProcessedGumpSig   = MC._ProcessedGumpSig or {} -- BUG-122: procKey -> content signature (re-evaluates whenever labels expand/change)
MC._WinToGumpSigs      = MC._WinToGumpSigs or {}    -- BUG-123: procKey -> { [gumpSig]=true } so closing a gump releases dedup for same-price 2nd trades
MC._TestStep           = 0

MC.CaptureGM           = true
MC.CaptureAuction      = true
MC.ActiveFilter        = "all" -- "all" | "gm" | "auction"
MC.ScrollOffset        = 0
MC.SelectedEntryId     = nil
MC._NextId             = 1
MC._FilteredBuf        = {}

----------------------------------------------------------------
-- 1. String, Encoding & Clock Helpers (UTF-8 Safe)
----------------------------------------------------------------
local function NormalizeUtf8(val)
	if val == nil then return "" end
	local s = ""
	if type(val) == "wstring" then
		if val == L"" then return "" end
		s = Artemis.S(val)
	elseif type(val) == "string" then
		s = val
	else
		s = tostring(val)
	end
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	return s
end

local function EncodeHex(str)
	if type(str) ~= "string" or str == "" then
		return "-"
	end
	local out = {}
	for i = 1, string.len(str) do
		out[i] = string.format("%02X", string.byte(str, i) or 0)
	end
	return table.concat(out, "")
end

local function DecodeHex(hexStr)
	if type(hexStr) ~= "string" or hexStr == "" or hexStr == "-" then
		return ""
	end
	local n = string.len(hexStr)
	if n < 2 or (n % 2) ~= 0 then
		return ""
	end
	local out = {}
	local k = 0
	for i = 1, n, 2 do
		local b = tonumber(string.sub(hexStr, i, i + 1), 16)
		if not b then return "" end
		k = k + 1
		out[k] = string.char(b)
	end
	return table.concat(out, "")
end

local function FormatClockNow(rawTsW)
	if rawTsW and type(rawTsW) == "wstring" and rawTsW ~= L"" then
		local ts = NormalizeUtf8(rawTsW)
		ts = string.gsub(ts, "^%[", "")
		ts = string.gsub(ts, "%]$", "")
		if ts ~= "" then
			return ts
		end
	end
	if Interface and Interface.Clock and Interface.Clock.h then
		return string.format(
			"%02d:%02d:%02d",
			tonumber(Interface.Clock.h) or 0,
			tonumber(Interface.Clock.m) or 0,
			tonumber(Interface.Clock.s) or 0
		)
	end
	return "--:--:--"
end

-- BUG-544: Clock seconds parser & midnight-wrap-safe age calculator for strict login-boundary guard
function MC.GetCurrentClockSeconds()
	if Interface and Interface.Clock and Interface.Clock.h ~= nil then
		local h = tonumber(Interface.Clock.h)
		local m = tonumber(Interface.Clock.m)
		local s = tonumber(Interface.Clock.s)
		if h and m and s then
			return math.floor(h) * 3600 + math.floor(m) * 60 + math.floor(s)
		end
	end
	return nil
end

function MC.ParseClockSeconds(rawTsW)
	local ts = NormalizeUtf8(rawTsW)
	if ts == "" then return nil end
	local hStr, mStr, sStr = string.match(ts, "(%d+):(%d+):(%d+)")
	if not hStr then return nil end
	local h = tonumber(hStr)
	local m = tonumber(mStr)
	local s = tonumber(sStr)
	if not h or not m or not s then return nil end
	if h < 0 or h > 23 or m < 0 or m > 59 or s < 0 or s > 59 then
		return nil
	end
	return h * 3600 + m * 60 + s
end

function MC.GetClockAgeSeconds(entrySec, nowSec)
	if type(entrySec) ~= "number" or type(nowSec) ~= "number" then
		return nil
	end
	local diff = nowSec - entrySec
	if diff < -43200 then
		diff = diff + 86400
	elseif diff > 43200 then
		diff = diff - 86400
	end
	return diff
end

function MC.IsChatEntryFresh(tsW, nowClockSec, maxAgeSec)
	local nowSec = (type(nowClockSec) == "number") and nowClockSec or MC.GetCurrentClockSeconds()
	if nowSec == nil then return false end
	local entrySec = MC.ParseClockSeconds(tsW)
	if entrySec == nil then return false end
	local age = MC.GetClockAgeSeconds(entrySec, nowSec)
	local limit = tonumber(maxAgeSec) or MC.LOGIN_BOUNDARY_MAX_AGE_SEC or 15
	return (age ~= nil and age >= 0 and age <= limit)
end

----------------------------------------------------------------
-- 2. Dual-Path Persistent Store (Max 100 Entries, Per-Character)
----------------------------------------------------------------
function MC.GetStorePaths()
	local pid = WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)
	if pid and pid > 0 then
		local idStr = tostring(math.floor(pid))
		return "UserInterface/Artemis/artemis_msg_inbox_" .. idStr .. ".dat",
			"logs/artemis_msg_inbox_" .. idStr .. ".dat"
	end
	-- BUG-531: Never read/write shared artemis_msg_inbox.dat before PlayerId settles
	return nil, nil
end

local function IsEnglishUI()
	return (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
end

local function FormatPendingGumpText(countNum, subjectPreview)
	local cnt = math.max(1, math.floor(tonumber(countNum) or 1))
	local subj = (type(subjectPreview) == "string" and subjectPreview ~= "") and subjectPreview or nil
	if IsEnglishUI() then
		local base = string.format("[Unread Message (%d)] Click \"%d message(s)\" at top-left to open and archive the full text.", cnt, cnt)
		if subj then
			return base .. " (Subject: " .. subj .. ")"
		end
		return base
	else
		local base = string.format("【未開封メッセージ %d件】左上の「%d メッセージ」をクリックして本文を開くと内容が自動保存されます", cnt, cnt)
		if subj then
			return base .. "（件名: " .. subj .. "）"
		end
		return base
	end
end

local function ReadStoreLines(logName, path)
	if not path or path == "" then return {} end
	if not (TextLogCreate and TextLogLoadFromFile and TextLogGetNumEntries and TextLogGetEntry and TextLogDestroy) then
		return {}
	end
	local out = {}
	pcall(TextLogDestroy, logName)
	pcall(TextLogCreate, logName, 256)
	pcall(TextLogSetEnabled, logName, true)
	pcall(TextLogLoadFromFile, logName, path)
	local okN, cnt = pcall(TextLogGetNumEntries, logName)
	if okN and type(cnt) == "number" and cnt > 0 then
		for i = 0, cnt - 1 do
			local okE, _, _, wTxt = pcall(TextLogGetEntry, logName, i)
			if okE and wTxt and wTxt ~= L"" then
				out[#out + 1] = WStringToString(wTxt)
			end
		end
	end
	pcall(TextLogDestroy, logName)
	return out
end

local function WriteLinesToPaths(lines, primaryPath, fallbackPath, tagP, tagF)
	if not (TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry and TextLogDestroy) then
		return false
	end
	local function writeOne(ln, path)
		if not path or path == "" then return end
		pcall(TextLogDestroy, ln)
		pcall(TextLogCreate, ln, 256)
		if TextLogSetShowTimestamp then pcall(TextLogSetShowTimestamp, ln, false) end
		if TextLogSetShowLogName then pcall(TextLogSetShowLogName, ln, false) end
		if TextLogSetShowFilterName then pcall(TextLogSetShowFilterName, ln, false) end
		pcall(TextLogSetEnabled, ln, true)
		pcall(TextLogClear, ln)
		pcall(TextLogSetIncrementalSaving, ln, true, path)
		for i = 1, #lines do
			pcall(TextLogAddEntry, ln, 1, StringToWString(lines[i]))
		end
		pcall(TextLogDestroy, ln)
	end
	writeOne(tagP or "ArtemisMsgInboxSaveP", primaryPath)
	writeOne(tagF or "ArtemisMsgInboxSaveF", fallbackPath)
	return true
end

local function WriteStoreLines(lines)
	local primaryPath, fallbackPath = MC.GetStorePaths()
	if not primaryPath or primaryPath == "" then
		return false
	end
	return WriteLinesToPaths(lines, primaryPath, fallbackPath, "ArtemisMsgInboxSaveP", "ArtemisMsgInboxSaveF")
end

-- BUG-365: Process-shared C++ "Chat" TextLog watermark persistence (ring buffer of up to 8 tail signatures)
local function MakeChatEntrySig(tsW, filterId, textW)
	return tostring(filterId or 0) .. ":" .. WStringToString(tsW or L"") .. ":" .. WStringToString(textW or L"")
end

function MC.LoadChatCursorSigs()
	local raw = ReadStoreLines("ArtemisMsgCurLoadP", MC.CURSOR_PRIMARY)
	if #raw == 0 then
		raw = ReadStoreLines("ArtemisMsgCurLoadF", MC.CURSOR_FALLBACK)
	end
	local sigs = {}
	local seen = {}
	for _, line in ipairs(raw) do
		local pos = string.find(line, "AMC|CUR|", 1, true)
		if pos then
			local hexBody = string.gsub(string.sub(line, pos + 8), "[\r\n%s]+$", "")
			local sig = DecodeHex(hexBody)
			if sig ~= "" and not seen[sig] then
				seen[sig] = true
				sigs[#sigs + 1] = sig
			end
		end
	end
	while #sigs > MC.CURSOR_MAX_SIGS do
		table.remove(sigs, 1)
	end
	MC._CursorSigs = sigs
	return sigs
end

MC._CursorDirty       = false
MC._LastCursorFlushAt = 0
MC._PendingCursorSig  = ""
MC.CURSOR_FLUSH_INTERVAL_SEC = 60

function MC.FlushChatCursorSigsToDisk(force)
	if not force and not MC._CursorDirty then
		return false
	end
	local sigs = MC._CursorSigs
	if type(sigs) ~= "table" or #sigs == 0 then
		MC._CursorDirty = false
		return false
	end
	local lines = { "AMC|CURHDR|1" }
	for i = 1, #sigs do
		lines[#lines + 1] = "AMC|CUR|" .. EncodeHex(sigs[i])
	end
	local ok = WriteLinesToPaths(lines, MC.CURSOR_PRIMARY, MC.CURSOR_FALLBACK, "ArtemisMsgCurSaveP", "ArtemisMsgCurSaveF")
	MC._CursorDirty = false
	MC._LastCursorFlushAt = (Artemis and Artemis.Scheduler and tonumber(Artemis.Scheduler.TotalTime))
		or (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if MC._PendingCursorSig and MC._PendingCursorSig ~= "" then
		MC._LastSavedCursorSig = MC._PendingCursorSig
	end
	return ok
end

function MC.SaveChatCursorSig(tailSig, force)
	if type(tailSig) ~= "string" or tailSig == "" then
		return false
	end
	if not force and tailSig == MC._PendingCursorSig and not MC._CursorDirty then
		return false
	end
	-- BUG-573: Keep ring buffer in RAM (loaded once by RestoreChatWatermark) instead of re-reading disk every 500ms
	local sigs = MC._CursorSigs
	if type(sigs) ~= "table" then
		sigs = MC.LoadChatCursorSigs()
	end
	for i = #sigs, 1, -1 do
		if sigs[i] == tailSig then
			table.remove(sigs, i)
		end
	end
	sigs[#sigs + 1] = tailSig
	while #sigs > MC.CURSOR_MAX_SIGS do
		table.remove(sigs, 1)
	end
	MC._CursorSigs       = sigs
	MC._PendingCursorSig = tailSig
	MC._CursorDirty      = true

	if force then
		return MC.FlushChatCursorSigsToDisk(true)
	end
	local nowT = (Artemis and Artemis.Scheduler and tonumber(Artemis.Scheduler.TotalTime))
		or (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if (nowT - (MC._LastCursorFlushAt or 0)) >= (MC.CURSOR_FLUSH_INTERVAL_SEC or 60) then
		return MC.FlushChatCursorSigsToDisk(false)
	end
	return true
end

function MC.FindWatermarkIndex(numEntries, getEntryFn, cursorSigs)
	if type(numEntries) ~= "number" or numEntries <= 0 or type(getEntryFn) ~= "function" then
		return nil, ""
	end
	if type(cursorSigs) ~= "table" or #cursorSigs == 0 then
		return nil, ""
	end
	local sigSet = {}
	for i = 1, #cursorSigs do
		local s = cursorSigs[i]
		if type(s) == "string" and s ~= "" then
			sigSet[s] = true
		end
	end
	local minIdx = math.max(0, numEntries - 200)
	for idx = numEntries - 1, minIdx, -1 do
		local okE, tsW, fId, txtW = pcall(getEntryFn, idx)
		if okE and fId ~= nil then
			local sig = MakeChatEntrySig(tsW, fId, txtW)
			if sigSet[sig] then
				return idx, sig
			end
		end
	end
	return nil, ""
end

-- BUG-531: Find the latest login welcome banner in C++ "Chat" TextLog so a new character/account
-- NEVER ingests pre-login history belonging to a previous character or account.
function MC.FindLatestLoginBoundaryIndex(numEntries, getEntryFn)
	if type(numEntries) ~= "number" or numEntries <= 0 or type(getEntryFn) ~= "function" then
		return nil
	end
	for idx = numEntries - 1, 0, -1 do
		local okE, _, _, txtW = pcall(getEntryFn, idx)
		if okE and txtW and txtW ~= L"" then
			local msgUtf8 = NormalizeUtf8(txtW)
			if msgUtf8 ~= "" then
				if string.find(msgUtf8, "ウルティマ オンラインへようこそ", 1, true)
					or string.find(msgUtf8, "ウルティマオンラインへようこそ", 1, true)
					or string.find(string.lower(msgUtf8), "welcome to ultima online", 1, true) then
					return idx
				end
			end
		end
	end
	return nil
end

function MC.ResolveInitialChatCursor(numEntries, getEntryFn, cursorSigs, nowClockSec)
	if type(numEntries) ~= "number" or numEntries <= 0 or type(getEntryFn) ~= "function" then
		return 0, ""
	end
	local nowSec = (type(nowClockSec) == "number") and nowClockSec or MC.GetCurrentClockSeconds()
	local maxAge = MC.LOGIN_BOUNDARY_MAX_AGE_SEC or 15

	local function makeTailResult()
		local okT, tsT, fT, txtT = pcall(getEntryFn, numEntries - 1)
		local tailSig = okT and MakeChatEntrySig(tsT, fT, txtT) or ""
		return numEntries, tailSig
	end

	local function isIdxFresh(idx)
		local okE, tsW = pcall(getEntryFn, idx)
		if not okE then return false end
		return MC.IsChatEntryFresh(tsW, nowSec, maxAge)
	end

	local matchedIdx, matchedSig = MC.FindWatermarkIndex(numEntries, getEntryFn, cursorSigs)
	local loginIdx = MC.FindLatestLoginBoundaryIndex(numEntries, getEntryFn)

	-- BUG-544: Only accept a login welcome banner if its timestamp is within 0..15s of nowClockSec!
	-- Stale welcome banners (> 15s old) belong to a previous account/character and must NEVER be replayed.
	local freshLoginIdx = (loginIdx ~= nil and isIdxFresh(loginIdx)) and loginIdx or nil

	if freshLoginIdx ~= nil then
		if matchedIdx ~= nil and matchedIdx >= freshLoginIdx then
			return matchedIdx + 1, matchedSig
		end
		local okL, tsL, fL, txtL = pcall(getEntryFn, freshLoginIdx)
		local loginSig = okL and MakeChatEntrySig(tsL, fL, txtL) or ""
		return freshLoginIdx + 1, loginSig
	end

	if matchedIdx ~= nil then
		if matchedIdx + 1 >= numEntries then
			return numEntries, matchedSig
		end
		-- BUG-544: Even when watermark matched, skip any post-watermark entries older than 15s (previous session logs)
		local scanStart = matchedIdx + 1
		while scanStart < numEntries and not isIdxFresh(scanStart) do
			scanStart = scanStart + 1
		end
		if scanStart >= numEntries then
			return makeTailResult()
		end
		local okP, tsP, fP, txtP = pcall(getEntryFn, scanStart - 1)
		local prevSig = okP and MakeChatEntrySig(tsP, fP, txtP) or matchedSig
		return scanStart, prevSig
	end

	-- Neither fresh login boundary nor watermark found -> NEVER replay old history; watch only new entries from tail
	return makeTailResult()
end

function MC.RestoreChatWatermark()
	if not (TextLogGetNumEntries and TextLogGetEntry) then
		return false
	end
	local okN, numEntries = pcall(TextLogGetNumEntries, "Chat")
	if not okN or type(numEntries) ~= "number" or numEntries <= 0 then
		MC._LastChatCount = 0
		MC._LastTailSig   = ""
		return false
	end
	local sigs = MC.LoadChatCursorSigs()
	local startCount, tailSig = MC.ResolveInitialChatCursor(numEntries, function(idx)
		return TextLogGetEntry("Chat", idx)
	end, sigs)
	MC._LastChatCount = startCount
	MC._LastTailSig   = tailSig
	if tailSig ~= "" then
		MC._LastSavedCursorSig = tailSig
	end
	return true
end

function MC.CaptureCurrentChatTailSig()
	if not (TextLogGetNumEntries and TextLogGetEntry) then
		return MC._LastTailSig or ""
	end
	local okN, numEntries = pcall(TextLogGetNumEntries, "Chat")
	if not okN or type(numEntries) ~= "number" or numEntries <= 0 then
		return MC._LastTailSig or ""
	end
	local okT, tsLast, fLast, txtLast = pcall(TextLogGetEntry, "Chat", numEntries - 1)
	if not okT then
		return MC._LastTailSig or ""
	end
	local sig = MakeChatEntrySig(tsLast, fLast, txtLast)
	MC._LastChatCount = numEntries
	MC._LastTailSig   = sig
	return sig
end

function MC.RememberSeenSig(sig)
	if not sig or sig == "" or MC._SeenSigs[sig] then
		return
	end
	MC._SeenSigs[sig] = true
	MC._SeenOrder[#MC._SeenOrder + 1] = sig
	if #MC._SeenOrder > 240 then
		local oldest = table.remove(MC._SeenOrder, 1)
		if oldest then
			MC._SeenSigs[oldest] = nil
		end
	end
end

function MC.BuildPersistLines()
	local lines = { "AMC|HEADER|1" }
	local persistable = {}
	for i = 1, #MC.Entries do
		local e = MC.Entries[i]
		-- BUG-123: Never persist temporary PENDING_GUMP entries to disk
		if e and e.text and e.text ~= "" and e.subKind ~= "PENDING_GUMP" and not e.isPendingGump then
			persistable[#persistable + 1] = e
		end
	end
	local startIdx = math.max(1, #persistable - MC.MAX_ENTRIES + 1)
	for i = startIdx, #persistable do
		local e = persistable[i]
		lines[#lines + 1] = string.format(
			"AMC|MSG|%s|%s|%s|%d|%s",
			tostring(e.category or "auction"),
			tostring(e.subKind or "AUCTION"),
			EncodeHex(e.timeStr or "--:--:--"),
			e.unread and 1 or 0,
			EncodeHex(e.text)
		)
	end
	return lines
end

function MC.SaveEntriesToDisk()
	WriteStoreLines(MC.BuildPersistLines())
end

-- BUG-626 (R-01-738): Pure string.find pipe splitter (UOSA LuaPlus string.gmatch returns 0 tokens!)
local function SplitByPipe(str)
	local parts = {}
	if type(str) ~= "string" or str == "" then return parts end
	local startPos = 1
	local len = string.len(str)
	while startPos <= len do
		local sep = string.find(str, "|", startPos, true)
		if sep then
			parts[#parts + 1] = string.sub(str, startPos, sep - 1)
			startPos = sep + 1
		else
			parts[#parts + 1] = string.sub(str, startPos)
			break
		end
	end
	return parts
end

function MC.ParsePersistLines(rawLines)
	local parsed = {}
	local rawMsgLineCount = 0
	local purgedExcluded = false
	local nextId = 1
	if type(rawLines) ~= "table" then
		return parsed, 0, false, 1
	end
	for _, line in ipairs(rawLines) do
		local pos = string.find(line, "AMC|MSG|", 1, true)
		if pos then
			rawMsgLineCount = rawMsgLineCount + 1
			local body = string.gsub(string.sub(line, pos + 8), "[\r\n%s]+$", "")
			local parts = SplitByPipe(body)
			if #parts >= 5 then
				local cat     = (parts[1] == "gm") and "gm" or "auction"
				local subKind = parts[2] or (cat == "gm" and "GM" or "AUCTION")
				local timeStr = DecodeHex(parts[3])
				local unread  = (tonumber(parts[4]) == 1)
				local msgText = DecodeHex(parts[5])
				if msgText ~= "" and subKind ~= "PENDING_GUMP" then
					if (MC.IsInternalArtemisNotice and MC.IsInternalArtemisNotice(msgText))
						or (cat == "auction" and MC.IsExcludedVendorMapNotice and MC.IsExcludedVendorMapNotice(msgText))
						or (cat == "gm" and MC.IsExcludedGMNotice and MC.IsExcludedGMNotice(msgText)) then
						purgedExcluded = true
					else
						local id = nextId
						nextId = id + 1
						parsed[#parsed + 1] = {
							id       = id,
							category = cat,
							subKind  = subKind,
							timeStr  = (timeStr ~= "" and timeStr) or "--:--:--",
							unread   = unread,
							text     = msgText,
						}
					end
				end
			end
		end
	end
	while #parsed > MC.MAX_ENTRIES do
		table.remove(parsed, 1)
	end
	return parsed, rawMsgLineCount, purgedExcluded, nextId
end

function MC.LoadEntriesFromDisk()
	local primaryPath, fallbackPath = MC.GetStorePaths()
	local pid = WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId) or 0
	-- BUG-531: Strictly per-character store only; never migrate or fall back to shared artemis_msg_inbox.dat
	if not primaryPath or primaryPath == "" or pid <= 0 then
		MC.Entries = {}
		MC._NextId = 1
		MC._LoadedPlayerId = 0
		return false
	end
	MC._LoadedPlayerId = math.floor(pid)

	local raw = ReadStoreLines("ArtemisMsgInboxLoadP", primaryPath)
	if #raw == 0 then
		raw = ReadStoreLines("ArtemisMsgInboxLoadF", fallbackPath)
	end
	local parsed, rawMsgLineCount, purgedExcluded, nextId = MC.ParsePersistLines(raw)
	MC.Entries = parsed
	MC._NextId = nextId
	for i = 1, #MC.Entries do
		local e = MC.Entries[i]
		MC.RememberSeenSig(e.category .. "|" .. (e.timeStr or "--:--:--") .. "|" .. e.text)
		if type(e.subKind) == "string" and string.sub(e.subKind, -5) == "_GUMP" then
			MC.RememberSeenSig("GUMP|" .. e.category .. "|" .. e.text)
		end
	end
	if rawMsgLineCount > 0 and #MC.Entries == 0 and not purgedExcluded then
		if Artemis and Artemis.Log then
			pcall(Artemis.Log, string.format("[MessageConsole] LoadEntriesFromDisk guard: %d raw AMC|MSG lines parsed 0 entries; skipping empty overwrite.", rawMsgLineCount))
		end
		return false
	end
	if purgedExcluded then
		if MC.SaveEntriesToDisk then
			pcall(MC.SaveEntriesToDisk)
		end
	end
	return true
end

----------------------------------------------------------------
-- 3. Classification Rules (GM Call / Staff vs Auction / Vendor)
----------------------------------------------------------------
local GM_JP_PATTERNS = {
	"ゲームマスター",
	"カウンセラー",
	"ヘルプ要求",
	"GMコール",
	"GMから",
	"スタッフ",
	"運営から",
	"ヘルプキュー",
	"順番待ちキュー",
	"GMキュー",
	"現在のキュー",
}

-- BUG-531 / BUG-544: Exclude internal Artemis / Agent / ActionGate / EquipCopy chat notices from BOTH GM and Auction capture
local PATTERNS_INTERNAL_PREFIX = {
	"^%[Agent%]",
	"^%[Artemis%]",
	"^%[ActionGate%]",
	"^%[AutoTarget%]",
	"^%[VFX%]",
	"^%[Loot%]",
	"^%[通知テスト%]",
	"^%[表示設定%]",
	"^%[AFK設定%]",
	"^%[フィールドエフェクト%]",
	"^%[マップ%]",
	"^［マップ］",
	"^%[装備コピー%]",
	"^%[Equip Copy%]",
	"^%[EquipCopy%]",
}

local PATTERNS_INTERNAL_SUBSTR = {
	"整理・回収キュー",
	"補充キュー",
	"動作キューを停止",
	"整理・回収を開始",
	"カバンから指定コンテナへ収納を開始",
	"ActionGate",
}

function MC.IsInternalArtemisNotice(msgUtf8)
	if not msgUtf8 or msgUtf8 == "" then return false end
	for i = 1, #PATTERNS_INTERNAL_PREFIX do
		if string.find(msgUtf8, PATTERNS_INTERNAL_PREFIX[i], 1) then
			return true
		end
	end
	for i = 1, #PATTERNS_INTERNAL_SUBSTR do
		if string.find(msgUtf8, PATTERNS_INTERNAL_SUBSTR[i], 1, true) then
			return true
		end
	end
	return false
end

local GM_EN_PATTERNS = {
	"game master",
	"counselor",
	"help request",
	"your page",
	"petitions in the queue",
	"next available",
	"staff member",
	"%[gm%]",
}

-- BUG-365: Exclude normal Help menu cancel/abort system notices from GM inbox capture
local GM_EXCLUDE_JP_PATTERNS = {
	"ヘルプ要求を中止",
	"ヘルプ要求は中止",
	"ヘルプ要求をキャンセル",
	"ヘルプ要求はキャンセル",
	"ヘルプ要求を行っていません",
	"ヘルプ要求を取り消",
}

local GM_EXCLUDE_EN_PATTERNS = {
	"help request aborted",
	"help request cancelled",
	"help request canceled",
	"help request has been cancelled",
	"help request has been canceled",
	"you have not made a help request",
	"unable to complete your help request",
}

function MC.IsExcludedGMNotice(msgUtf8)
	if not msgUtf8 or msgUtf8 == "" then return false end
	if MC.IsInternalArtemisNotice and MC.IsInternalArtemisNotice(msgUtf8) then
		return true
	end
	for i = 1, #GM_EXCLUDE_JP_PATTERNS do
		if string.find(msgUtf8, GM_EXCLUDE_JP_PATTERNS[i], 1, true) then
			return true
		end
	end
	local lower = string.lower(msgUtf8)
	for i = 1, #GM_EXCLUDE_EN_PATTERNS do
		if string.find(lower, GM_EXCLUDE_EN_PATTERNS[i], 1, true) then
			return true
		end
	end
	return false
end

local AUCTION_JP_PATTERNS = {
	"オークション",
	"落札",
	"最高入札",
	"入札額",
	"入札者",
	"入札され",
	"出品した",
	"バザー",
}

local AUCTION_EN_PATTERNS = {
	"auction",
	"outbid",
	"highest bidder",
	"winning bid",
	"new magincia bazaar",
	"bazaar stall",
}

local VENDOR_JP_PATTERNS = {
	"ベンダー",
	"販売代金",
	"売上金",
	"雇用費",
	"維持費",
	"バンクボックスに預け",
	"口座に振り込",
}

local VENDOR_EN_PATTERNS = {
	"your vendor",
	"vendor ",
	"shopkeeper",
	"commission",
	"has been deposited into your",
}

-- BUG-019 / BUG-106 / BUG-544: Exclude noisy Vendor Search / Auction Search map notices, private/access & cooldown/edit errors
local VENDOR_EXCLUDE_JP_PATTERNS = {
	"ベンダーへの地図",
	"オークションへの地図",
	"地図がバックパックに入りました",
	"ベンダー検索",
	"ベンダーサーチ",
	"このオークションはプライベートです",
	"プライベートなオークション",
	"オークションは現在行われていません",
	"現在オークションは行われていません",
	"オークションにアクセス",
	"オークション金庫に近づ",
	"オークションを開始できません",
	"このオークションには入札できません",
	"新たにオークションを開催できるようになるまで",
	"オークション開催中にそれを変更することはできません",
}

local VENDOR_EXCLUDE_EN_PATTERNS = {
	"map to the vendor",
	"map to the auction",
	"vendor search",
	"this auction is private",
	"auction is private",
	"no auction is currently",
	"cannot access this auction",
	"too far from the auction",
	"cannot start an auction",
	"cannot bid on this auction",
	"before you can start another auction",
	"start another auction",
	"cannot change that while an auction",
	"while an auction is active",
	"while an auction is in progress",
}

function MC.IsExcludedVendorMapNotice(msgUtf8)
	if not msgUtf8 or msgUtf8 == "" then return false end
	for i = 1, #VENDOR_EXCLUDE_JP_PATTERNS do
		if string.find(msgUtf8, VENDOR_EXCLUDE_JP_PATTERNS[i], 1, true) then
			return true
		end
	end
	local lower = string.lower(msgUtf8)
	for i = 1, #VENDOR_EXCLUDE_EN_PATTERNS do
		if string.find(lower, VENDOR_EXCLUDE_EN_PATTERNS[i], 1, true) then
			return true
		end
	end
	if string.find(lower, "map", 1, true) and string.find(lower, "placed in your backpack", 1, true) then
		return true
	end
	return false
end

function MC.ClassifyChatEntry(filterId, msgUtf8)
	if not msgUtf8 or msgUtf8 == "" then
		return nil, nil
	end
	-- BUG-531: Ignore internal Artemis / Agent / ActionGate system notices (both GM and Auction)
	if MC.IsInternalArtemisNotice and MC.IsInternalArtemisNotice(msgUtf8) then
		return nil, nil
	end

	local filters = SystemData and SystemData.ChatLogFilters
	local gmId    = filters and filters.GM
	local sysId   = filters and filters.SYSTEM

	-- 1. Direct GM Channel (SystemData.ChatLogFilters.GM == 13)
	if gmId and filterId == gmId then
		if not MC.CaptureGM then return nil, nil end
		return "gm", "GM"
	end

	-- Only inspect SYSTEM messages for GM page queue / Auction Safe / Vendor sales
	-- (Prevents false positives when players chat casually about "auction" or "GM" in SAY/GUILD/GChat!)
	if sysId and filterId ~= sysId then
		return nil, nil
	end

	local lower = string.lower(msgUtf8)

	-- 2. GM Help Page / Queue / Staff Notice in SYSTEM channel
	if MC.CaptureGM then
		if MC.IsExcludedGMNotice(msgUtf8) then
			return nil, nil
		end
		for i = 1, #GM_JP_PATTERNS do
			if string.find(msgUtf8, GM_JP_PATTERNS[i], 1, true) then
				return "gm", "GM"
			end
		end
		for i = 1, #GM_EN_PATTERNS do
			if string.find(lower, GM_EN_PATTERNS[i]) then
				return "gm", "GM"
			end
		end
	end

	-- 3. Auction Safe / Bazaar / Player Vendor Sales in SYSTEM channel
	if MC.CaptureAuction then
		if MC.IsExcludedVendorMapNotice(msgUtf8) then
			return nil, nil
		end
		for i = 1, #AUCTION_JP_PATTERNS do
			if string.find(msgUtf8, AUCTION_JP_PATTERNS[i], 1, true) then
				return "auction", "AUCTION"
			end
		end
		for i = 1, #AUCTION_EN_PATTERNS do
			if string.find(lower, AUCTION_EN_PATTERNS[i], 1, true) then
				return "auction", "AUCTION"
			end
		end
		for i = 1, #VENDOR_JP_PATTERNS do
			if string.find(msgUtf8, VENDOR_JP_PATTERNS[i], 1, true) then
				return "auction", "VENDOR"
			end
		end
		for i = 1, #VENDOR_EN_PATTERNS do
			if string.find(lower, VENDOR_EN_PATTERNS[i], 1, true) then
				return "auction", "VENDOR"
			end
		end
	end

	return nil, nil
end

----------------------------------------------------------------
-- 4. Push / Count / Settings API
----------------------------------------------------------------
function MC.LoadSettings()
	local DS = Artemis.DataStore
	if DS and DS.LoadBoolean then
		local gm = DS.LoadBoolean(MC.SAVE_KEY_GM, true)
		local au = DS.LoadBoolean(MC.SAVE_KEY_AUCTION, true)
		MC.CaptureGM      = (gm ~= false)
		MC.CaptureAuction = (au ~= false)
	elseif Interface and Interface.LoadBoolean then
		MC.CaptureGM      = (Interface.LoadBoolean(MC.SAVE_KEY_GM, true) ~= false)
		MC.CaptureAuction = (Interface.LoadBoolean(MC.SAVE_KEY_AUCTION, true) ~= false)
	end
end

function MC.SetCaptureGM(enabled)
	MC.CaptureGM = (enabled == true)
	if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
		Artemis.DataStore.SaveBoolean(MC.SAVE_KEY_GM, MC.CaptureGM)
	elseif Interface and Interface.SaveBoolean then
		Interface.SaveBoolean(MC.SAVE_KEY_GM, MC.CaptureGM)
	end
	MC.RefreshWindow()
end

function MC.SetCaptureAuction(enabled)
	MC.CaptureAuction = (enabled == true)
	if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
		Artemis.DataStore.SaveBoolean(MC.SAVE_KEY_AUCTION, MC.CaptureAuction)
	elseif Interface and Interface.SaveBoolean then
		Interface.SaveBoolean(MC.SAVE_KEY_AUCTION, MC.CaptureAuction)
	end
	MC.RefreshWindow()
end

function MC.GetCounts()
	local total, gmCount, aucCount, unreadTotal, unreadGM = 0, 0, 0, 0, 0
	for i = 1, #MC.Entries do
		local e = MC.Entries[i]
		total = total + 1
		if e.category == "gm" then
			gmCount = gmCount + 1
			if e.unread then
				unreadTotal = unreadTotal + 1
				unreadGM = unreadGM + 1
			end
		else
			aucCount = aucCount + 1
			if e.unread then
				unreadTotal = unreadTotal + 1
			end
		end
	end
	return total, gmCount, aucCount, unreadTotal, unreadGM
end

function MC.NotifyControlBar()
	if Artemis.ControlBar and Artemis.ControlBar.UpdateInboxVisual then
		pcall(Artemis.ControlBar.UpdateInboxVisual)
	end
end

function MC.RemovePendingGump(winKey)
	local removedAny = false
	for i = #MC.Entries, 1, -1 do
		local e = MC.Entries[i]
		if e and (e.subKind == "PENDING_GUMP" or e.isPendingGump) then
			if (winKey == nil) or (e.pendingWin == winKey) or (e.pendingWin == nil) then
				if MC.SelectedEntryId == e.id then
					MC.SelectedEntryId = nil
				end
				table.remove(MC.Entries, i)
				removedAny = true
			end
		end
	end
	return removedAny
end

function MC.UpsertPendingGump(procKey, countNum, subjectPreview)
	if not MC.CaptureAuction and not MC.CaptureGM then
		return false
	end
	local cat = MC.CaptureAuction and "auction" or "gm"
	local cnt = math.max(1, math.floor(tonumber(countNum) or 1))
	local text = FormatPendingGumpText(cnt, subjectPreview)
	local nowStr = FormatClockNow(nil)
	local isWindowOpen = DoesWindowNameExist(MC.WindowName) and WindowGetShowing(MC.WindowName)

	local existing = nil
	for i = #MC.Entries, 1, -1 do
		local e = MC.Entries[i]
		if e and (e.subKind == "PENDING_GUMP" or e.isPendingGump) then
			if e.pendingWin == procKey or not existing then
				existing = e
				if e.pendingWin == procKey then break end
			end
		end
	end

	if existing then
		existing.category       = cat
		existing.subKind        = "PENDING_GUMP"
		existing.isPendingGump  = true
		existing.pendingWin     = procKey
		existing.pendingCount   = cnt
		existing.pendingSubject = subjectPreview
		existing.timeStr        = nowStr
		existing.text           = text
		existing.unread         = not isWindowOpen
		MC.SelectedEntryId      = existing.id
	else
		local id = MC._NextId
		MC._NextId = id + 1
		MC.Entries[#MC.Entries + 1] = {
			id             = id,
			category       = cat,
			subKind        = "PENDING_GUMP",
			isPendingGump  = true,
			pendingWin     = procKey,
			pendingCount   = cnt,
			pendingSubject = subjectPreview,
			timeStr        = nowStr,
			unread         = not isWindowOpen,
			text           = text,
		}
		while #MC.Entries > MC.MAX_ENTRIES do
			local removed = table.remove(MC.Entries, 1)
			if removed and MC.SelectedEntryId == removed.id then
				MC.SelectedEntryId = nil
			end
		end
		MC.SelectedEntryId = id
	end

	-- Note: Do NOT persist PENDING_GUMP to disk; only update live ControlBar badge & open window
	MC.NotifyControlBar()
	if isWindowOpen then
		MC.ScrollOffset = 0
		MC.RefreshWindow()
	end
	return true
end

function MC.PushMessage(category, subKind, textUtf8, timeStr, isTest, dedupeByBody, sourceGumpKey)
	local cleanText = NormalizeUtf8(textUtf8)
	if cleanText == "" then return false end

	local cat = (category == "gm") and "gm" or "auction"
	local tStr = (timeStr and timeStr ~= "") and timeStr or FormatClockNow(nil)
	local sig = dedupeByBody and ("GUMP|" .. cat .. "|" .. cleanText) or (cat .. "|" .. tStr .. "|" .. cleanText)
	if not isTest and MC._SeenSigs[sig] then
		return false
	end
	MC.RememberSeenSig(sig)
	if dedupeByBody then
		MC.RememberSeenSig(cat .. "|" .. tStr .. "|" .. cleanText)
		if type(sourceGumpKey) == "string" and sourceGumpKey ~= "" then
			MC._WinToGumpSigs[sourceGumpKey] = MC._WinToGumpSigs[sourceGumpKey] or {}
			MC._WinToGumpSigs[sourceGumpKey][sig] = true
		end
	end

	-- BUG-123: When formal Player Message body arrives, auto-replace any temporary PENDING_GUMP entry
	if type(subKind) == "string" and string.sub(subKind, -5) == "_GUMP" then
		MC.RemovePendingGump(nil)
	end

	local isWindowOpen = DoesWindowNameExist(MC.WindowName) and WindowGetShowing(MC.WindowName)
	local id = MC._NextId
	MC._NextId = id + 1

	local entry = {
		id       = id,
		category = cat,
		subKind  = subKind or (cat == "gm" and "GM" or "AUCTION"),
		timeStr  = tStr,
		unread   = not isWindowOpen,
		text     = cleanText,
	}
	MC.Entries[#MC.Entries + 1] = entry
	while #MC.Entries > MC.MAX_ENTRIES do
		local removed = table.remove(MC.Entries, 1)
		if removed and MC.SelectedEntryId == removed.id then
			MC.SelectedEntryId = nil
		end
	end
	MC.SelectedEntryId = id

	MC.SaveEntriesToDisk()
	if not isTest and MC._CursorDirty then
		pcall(MC.FlushChatCursorSigsToDisk, true)
	end
	MC.NotifyControlBar()
	if isWindowOpen then
		MC.ScrollOffset = 0
		MC.RefreshWindow()
	end
	return true
end

function MC.MarkAllRead()
	local changed = false
	for i = 1, #MC.Entries do
		if MC.Entries[i].unread then
			MC.Entries[i].unread = false
			changed = true
		end
	end
	if changed then
		MC.SaveEntriesToDisk()
		MC.NotifyControlBar()
		MC.RefreshWindow()
	end
end

function MC.DeleteEntry(entryId)
	local targetId = tonumber(entryId)
	if not targetId then return false end

	-- Record current filtered index before deletion so selection smoothly moves to adjacent entry
	local prevFilteredIdx = nil
	local curFiltered = MC.RebuildFilteredList()
	for i = 1, #curFiltered do
		if curFiltered[i].id == targetId then
			prevFilteredIdx = i
			break
		end
	end

	local removed = nil
	for i = #MC.Entries, 1, -1 do
		local e = MC.Entries[i]
		if e and e.id == targetId then
			if e.subKind == "PENDING_GUMP" or e.isPendingGump then
				return false
			end
			removed = table.remove(MC.Entries, i)
			break
		end
	end
	if not removed then
		return false
	end

	local newFiltered = MC.RebuildFilteredList()
	if MC.SelectedEntryId == targetId then
		if #newFiltered == 0 then
			MC.SelectedEntryId = nil
		else
			local pickIdx = prevFilteredIdx or 1
			if pickIdx > #newFiltered then pickIdx = #newFiltered end
			MC.SelectedEntryId = newFiltered[pickIdx].id
		end
	end

	local maxOff = math.max(0, #newFiltered - MC.VISIBLE_ROWS)
	if MC.ScrollOffset > maxOff then
		MC.ScrollOffset = maxOff
	end

	MC.SaveEntriesToDisk()
	MC.NotifyControlBar()
	MC.RefreshWindow()
	return true
end

function MC.ClearAll()
	MC.Entries = {}
	-- BUG-123: Reset dedup caches so subsequent identical-price transactions or test notices are never silently dropped
	-- (Keep _LastChatCount / _LastTailSig so old chat log history is not re-imported!)
	MC._SeenSigs = {}
	MC._SeenOrder = {}
	MC._WinToGumpSigs = {}
	for k, _ in pairs(MC._ProcessedGumpSig) do
		if not (type(k) == "string" and DoesWindowNameExist(k)) then
			MC._ProcessedGumpSig[k] = nil
		end
	end
	MC.SelectedEntryId = nil
	MC.ScrollOffset = 0
	MC.SaveEntriesToDisk()
	-- BUG-365: Persist current Chat TextLog tail watermark so /reloadui or char switch never resurrects cleared notices
	local curTail = MC.CaptureCurrentChatTailSig()
	if curTail ~= "" then
		pcall(MC.SaveChatCursorSig, curTail, true)
	end
	MC.NotifyControlBar()
	MC.RefreshWindow()
end

function MC.PushTestSample()
	MC._TestStep = (MC._TestStep % 3) + 1
	local nowStr = FormatClockNow(nil)
	if MC._TestStep == 1 then
		MC.PushMessage(
			"gm",
			"GM",
			"[テスト] Game Master Solaris: ご報告いただいたヘルプ要求を確認しました。現在お困りの場所へ移動いたします。",
			nowStr,
			true
		)
	elseif MC._TestStep == 2 then
		MC.PushMessage(
			"auction",
			"AUCTION",
			"[テスト] オークション金庫: 出品していた『伝説級 魔道武器 (アーティファクト)』が 12,500,000 gp で落札されました！代金がバンクボックスへ振り込まれました。",
			nowStr,
			true
		)
	else
		MC.PushMessage(
			"auction",
			"VENDOR",
			"[テスト] ベンダー売上通知: あなたのベンダー『Luna』が『ルニック裁縫キット』を 450,000 gp で販売しました（現在の保有売上: 2,840,000 gp）。",
			nowStr,
			true
		)
	end
	-- Keep test notification highlighted on ControlBar if console is closed, or refresh immediately if open
	if not (DoesWindowNameExist(MC.WindowName) and WindowGetShowing(MC.WindowName)) then
		MC.NotifyControlBar()
	end
end

----------------------------------------------------------------
-- 5. Incremental Chat TextLog & GM Gump Scanner (0.00ms Idle)
----------------------------------------------------------------
function MC.ScanChatLogIncremental()
	if not (TextLogGetNumEntries and TextLogGetEntry) then
		return
	end
	if not MC.CaptureGM and not MC.CaptureAuction then
		return
	end

	local okN, numEntries = pcall(TextLogGetNumEntries, "Chat")
	if not okN or type(numEntries) ~= "number" or numEntries <= 0 then
		MC._LastChatCount = 0
		MC._LastTailSig = ""
		return
	end

	local okT, tsLast, fLast, txtLast = pcall(TextLogGetEntry, "Chat", numEntries - 1)
	if not okT then return end
	local tailSig = MakeChatEntrySig(tsLast, fLast, txtLast)

	if numEntries == MC._LastChatCount and tailSig == MC._LastTailSig then
		return
	end

	local startIdx = MC._LastChatCount
	if startIdx < 0 or startIdx >= numEntries then
		local foundPrev = nil
		if MC._LastTailSig ~= "" then
			local scanMin = math.max(0, numEntries - 40)
			for backIdx = numEntries - 1, scanMin, -1 do
				local okB, bTs, bF, bTxt = pcall(TextLogGetEntry, "Chat", backIdx)
				if okB and MakeChatEntrySig(bTs, bF, bTxt) == MC._LastTailSig then
					foundPrev = backIdx
					break
				end
			end
		end
		if foundPrev then
			startIdx = foundPrev + 1
		else
			local loginIdx = MC.FindLatestLoginBoundaryIndex(numEntries, function(i)
				return TextLogGetEntry("Chat", i)
			end)
			local freshLogin = false
			if loginIdx ~= nil then
				local okL, tsL = pcall(TextLogGetEntry, "Chat", loginIdx)
				if okL and MC.IsChatEntryFresh(tsL, MC.GetCurrentClockSeconds(), MC.LOGIN_BOUNDARY_MAX_AGE_SEC) then
					freshLogin = true
				end
			end
			startIdx = freshLogin and (loginIdx + 1) or numEntries
		end
	end

	local capturedAny = false
	for idx = startIdx, numEntries - 1 do
		local okE, tsW, filterId, textW = pcall(TextLogGetEntry, "Chat", idx)
		if okE and filterId ~= nil and textW ~= nil and textW ~= L"" then
			local msgUtf8 = NormalizeUtf8(textW)
			local cat, subKind = MC.ClassifyChatEntry(filterId, msgUtf8)
			if cat then
				if MC.PushMessage(cat, subKind, msgUtf8, FormatClockNow(tsW), false) then
					capturedAny = true
				end
			end
		end
	end

	MC._LastChatCount = numEntries
	MC._LastTailSig   = tailSig
	pcall(MC.SaveChatCursorSig, tailSig, capturedAny)
end

-- BUG-121 / BUG-122: Event-driven & content-signature-cached GenericGump capture for OSI Player Message Gumps & GM Replies
local SKIP_DEDICATED_GUMP_IDS = {
	[999112] = true,
	[999113] = true,
	[999115] = true,
	[498]    = true,
	[475]    = true,
	[452]    = true,
	[453]    = true,
	[403]    = true,
	[999071] = true,
	[999060] = true,
}

local HELP_MENU_GUMP_IDS = {
	[666]  = true,
	[672]  = true,
	[296]  = true,
	[9019] = true,
	[9020] = true,
	[9021] = true,
}

local PLAYER_MSG_CHROME_EXACT = {
	["今すぐ削除"]     = true,
	["削除"]           = true,
	["前へ"]           = true,
	["次へ"]           = true,
	["閉じる"]         = true,
	["キャンセル"]     = true,
	["ok"]             = true,
	["cancel"]         = true,
	["close"]          = true,
	["delete now"]     = true,
	["delete message"] = true,
	["delete"]         = true,
	["previous"]       = true,
	["next"]           = true,
	["prev"]           = true,
	["back"]           = true,
}

local function CleanGumpText(val)
	if val == nil then return "" end
	local s = ""
	if type(val) == "wstring" then
		if val == L"" then return "" end
		local w = val
		if GenericGump and GenericGump.DecodeUtf8WString then
			local okD, dec = pcall(GenericGump.DecodeUtf8WString, w)
			if okD and dec and dec ~= L"" then
				w = dec
			end
		end
		s = Artemis.S(w)
	elseif type(val) == "string" then
		s = val
	else
		s = tostring(val)
	end
	s = string.gsub(s, "　", " ") -- Normalize full-width Japanese space (U+3000) to ASCII space
	s = string.gsub(s, "<[Bb][Rr][^>]*>", " ")
	s = string.gsub(s, "[\r\n]+", " ")
	s = string.gsub(s, "<[^>]+>", " ")
	s = string.gsub(s, "%s+", " ")
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	return s
end

local function ResolveGumpLabelText(labelData)
	if type(labelData) ~= "table" then return "" end
	local lw = labelData.windowName
	if type(lw) == "string" and lw ~= "" and LabelGetText then
		-- BUG-594: Strictly guard against calling LabelGetText on parent GenericGumpN or non-label windows
		local targetWin = nil
		if GenericGump and GenericGump.ResolveSafeLabelWindow then
			targetWin = GenericGump.ResolveSafeLabelWindow(lw)
		else
			local childWin = lw .. "ChildLabel"
			if DoesWindowNameExist(childWin) then
				targetWin = childWin
			elseif DoesWindowNameExist(lw) and string.match(lw, "^GenericGump%d+$") == nil then
				targetWin = lw
			end
		end
		if targetWin then
			local okL, wTxt = pcall(LabelGetText, targetWin)
			if okL and type(wTxt) == "wstring" and wTxt ~= L"" then
				local cleaned = CleanGumpText(wTxt)
				if cleaned ~= "" then return cleaned end
			end
		end
	end
	if labelData.text ~= nil and labelData.text ~= "" and labelData.text ~= L"" then
		local cleaned = CleanGumpText(labelData.text)
		if cleaned ~= "" then return cleaned end
	end
	local tid = tonumber(labelData.tid)
	if tid and tid > 0 and GetStringFromTid then
		local wTid = nil
		if GenericGump and GenericGump.SafeReplaceTokens then
			wTid = GenericGump.SafeReplaceTokens(tid, labelData.tidParms)
		else
			local okT, baseW = pcall(GetStringFromTid, tid)
			if okT and type(baseW) == "wstring" and baseW ~= L"" then
				wTid = baseW
			end
		end
		if wTid and wTid ~= L"" then
			local cleaned = CleanGumpText(wTid)
			if cleaned ~= "" then return cleaned end
		end
	end
	return ""
end

local function InferTopWindowFromLabelWin(lw)
	if type(lw) ~= "string" or lw == "" then return "" end
	if WindowUtils and WindowUtils.GetTopmostDialog and DoesWindowNameExist(lw) then
		local okT, top = pcall(WindowUtils.GetTopmostDialog, lw)
		if okT and type(top) == "string" and top ~= "" then
			return top
		end
	end
	local m = string.match(lw, "^(GenericGump%d+)")
	return m or ""
end

local function ExtractAllGumpLabelLines(gumpID, gData, forcedWinName)
	local lines = {}
	local seen  = {}
	local function addLine(txt)
		if txt and txt ~= "" and not seen[txt] then
			seen[txt] = true
			lines[#lines + 1] = txt
		end
	end

	local rawWin = (type(forcedWinName) == "string" and forcedWinName ~= "") and forcedWinName
		or ((type(gData) == "table" and type(gData.windowName) == "string" and gData.windowName ~= "") and gData.windowName or "")

	if type(gData) == "table" and type(gData.Labels) == "table" then
		local maxIdx = -1
		for k, _ in pairs(gData.Labels) do
			if type(k) == "number" and k > maxIdx then maxIdx = k end
		end
		-- BUG-122: Start at 0 to avoid missing 0-indexed gump labels
		for i = 0, maxIdx do
			local ld = gData.Labels[i]
			if ld then
				if rawWin == "" and type(ld.windowName) == "string" and ld.windowName ~= "" then
					rawWin = InferTopWindowFromLabelWin(ld.windowName)
				end
				addLine(ResolveGumpLabelText(ld))
			end
		end
		for k, ld in pairs(gData.Labels) do
			if type(k) ~= "number" and type(ld) == "table" then
				if rawWin == "" and type(ld.windowName) == "string" and ld.windowName ~= "" then
					rawWin = InferTopWindowFromLabelWin(ld.windowName)
				end
				addLine(ResolveGumpLabelText(ld))
			end
		end
	end

	if rawWin ~= "" and GenericGump and GenericGump.LabelsByWindow then
		local winLabels = GenericGump.LabelsByWindow[rawWin]
		if type(winLabels) == "table" then
			for i = 1, #winLabels do
				local ld = winLabels[i]
				if ld then
					addLine(ResolveGumpLabelText(ld))
				end
			end
		end
	end

	return lines, rawWin
end

local function IsPlayerMessageChromeLine(line, lower)
	if not line or line == "" then return true end
	if PLAYER_MSG_CHROME_EXACT[line] or PLAYER_MSG_CHROME_EXACT[lower] then
		return true
	end
	if string.find(line, "^%d+%s*メッセージ") or string.find(lower, "^%d+%s*messages?$") then
		return true
	end
	if string.find(line, "後に消滅します", 1, true)
		or string.find(line, "後に削除されます", 1, true)
		or line == "削除する"
		or string.find(lower, "will expire in", 1, true)
		or string.find(lower, "message will expire", 1, true) then
		return true
	end
	return false
end

local function MatchesAnyPlain(text, patterns)
	for i = 1, #patterns do
		if string.find(text, patterns[i], 1, true) then
			return true
		end
	end
	return false
end

local function MatchesAnyLuaPattern(text, patterns)
	for i = 1, #patterns do
		if string.find(text, patterns[i]) then
			return true
		end
	end
	return false
end

function MC.OnOtherGumpArrived(gumpID, gData, forcedWinName)
	local gidNum = tonumber(gumpID)
	if gidNum and SKIP_DEDICATED_GUMP_IDS[gidNum] then
		return false
	end
	if GumpsParsing and GumpsParsing.IsPassthroughGump and GumpsParsing.IsPassthroughGump(gidNum or gumpID, gData) then
		return false
	end
	if (not gData) and gumpID and GumpData and GumpData.Gumps then
		gData = GumpData.Gumps[gumpID]
	end
	if type(gData) ~= "table" and (type(forcedWinName) ~= "string" or forcedWinName == "") then
		return false
	end

	local lines, resolvedWin = ExtractAllGumpLabelLines(gumpID, gData, forcedWinName)
	if #lines == 0 then
		-- BUG-122: Never permanently lock when Frame-0 labels are not yet populated
		return false
	end

	local procKey = (resolvedWin ~= "") and resolvedWin or ("gump_" .. tostring(gumpID or "0"))
	local contentSig = tostring(#lines) .. "|" .. table.concat(lines, "\31")
	if MC._ProcessedGumpSig[procKey] == contentSig then
		return false
	end
	MC._ProcessedGumpSig[procKey] = contentSig

	-- Case 1: OSI Standard Player Message Gump (1 メッセージ / 後に消滅します / 今すぐ削除)
	local hasExpiry    = false
	local hasDeleteNow = false
	local hasMsgHeader = false
	local pendingCount = 1
	for i = 1, #lines do
		local ln  = lines[i]
		local low = string.lower(ln)
		if string.find(ln, "後に消滅します", 1, true)
			or string.find(ln, "後に削除されます", 1, true)
			or string.find(low, "will expire in", 1, true)
			or string.find(low, "message will expire", 1, true) then
			hasExpiry = true
		end
		if string.find(ln, "今すぐ削除", 1, true)
			or string.find(ln, "削除する", 1, true)
			or string.find(low, "delete now", 1, true)
			or string.find(low, "delete message", 1, true) then
			hasDeleteNow = true
		end
		if string.find(ln, "^%d+%s*メッセージ")
			or string.find(low, "^%d+%s*messages?$") then
			hasMsgHeader = true
			local nMatch = tonumber(string.match(ln, "^(%d+)"))
			if nMatch and nMatch > 0 then
				pendingCount = nMatch
			end
		end
	end

	local isPlayerMsgGump = (hasExpiry and hasDeleteNow) or ((hasExpiry or hasDeleteNow) and hasMsgHeader)
	if isPlayerMsgGump then
		local bodyChunks = {}
		for i = 1, #lines do
			local ln  = lines[i]
			local low = string.lower(ln)
			if not IsPlayerMessageChromeLine(ln, low) then
				bodyChunks[#bodyChunks + 1] = ln
			end
		end
		local bodyText = table.concat(bodyChunks, " ")
		if bodyText == "" then return false end

		local lowerBody = string.lower(bodyText)
		local pushed = false
		if MC.CaptureGM and (MatchesAnyPlain(bodyText, GM_JP_PATTERNS) or MatchesAnyLuaPattern(lowerBody, GM_EN_PATTERNS)) then
			pushed = MC.PushMessage("gm", "GM_GUMP", bodyText, nil, false, true, procKey)
		elseif MC.CaptureAuction then
			local isAuctionKw = MatchesAnyPlain(bodyText, AUCTION_JP_PATTERNS) or MatchesAnyPlain(lowerBody, AUCTION_EN_PATTERNS)
			local isVendorKw  = MatchesAnyPlain(bodyText, VENDOR_JP_PATTERNS) or MatchesAnyPlain(lowerBody, VENDOR_EN_PATTERNS)
			if isVendorKw and not isAuctionKw then
				pushed = MC.PushMessage("auction", "VENDOR_GUMP", bodyText, nil, false, true, procKey)
			else
				pushed = MC.PushMessage("auction", "AUCTION_GUMP", bodyText, nil, false, true, procKey)
			end
		end
		-- Even if body was already archived prior to relog, clear any pending placeholder for this expanded gump
		if not pushed and MC.RemovePendingGump(procKey) then
			MC.NotifyControlBar()
			MC.RefreshWindow()
		end
		return pushed
	end

	-- Case 1.5 (BUG-123): Step 1 (Minimized "1 メッセージ") / Step 2 (Subject list) -> Immediate unread pending alert
	if hasMsgHeader and (MC.CaptureAuction or MC.CaptureGM) then
		local subjChunks = {}
		for i = 1, #lines do
			local ln  = lines[i]
			local low = string.lower(ln)
			if not IsPlayerMessageChromeLine(ln, low) then
				subjChunks[#subjChunks + 1] = ln
			end
		end
		local subjectPreview = (#subjChunks > 0) and table.concat(subjChunks, " / ") or nil
		return MC.UpsertPendingGump(procKey, pendingCount, subjectPreview)
	end

	-- Case 2: Standalone GM / Counselor Reply Gump (excluding Help Menu gumps)
	if MC.CaptureGM and not HELP_MENU_GUMP_IDS[gidNum or 0] then
		local gmChunks = {}
		for i = 1, math.min(#lines, 12) do
			gmChunks[#gmChunks + 1] = lines[i]
		end
		local combined = table.concat(gmChunks, " / ")
		local lowerAll = string.lower(combined)
		if string.find(combined, "ゲームマスター", 1, true)
			or string.find(combined, "カウンセラー", 1, true)
			or string.find(lowerAll, "game master", 1, true)
			or string.find(lowerAll, "counselor", 1, true) then
			return MC.PushMessage("gm", "GM_GUMP", combined, nil, false, true, procKey)
		end
	end
	return false
end

function MC.ReleaseGumpWindowTracking(procKey)
	if type(procKey) ~= "string" or procKey == "" then return end
	MC._ProcessedGumpSig[procKey] = nil
	-- BUG-123: Release per-window GUMP dedup signatures so closing/deleting a message allows a 2nd identical-price trade
	local sigSet = MC._WinToGumpSigs[procKey]
	if type(sigSet) == "table" then
		for sig, _ in pairs(sigSet) do
			MC._SeenSigs[sig] = nil
		end
		MC._WinToGumpSigs[procKey] = nil
	end
	if MC.RemovePendingGump(procKey) then
		MC.NotifyControlBar()
		MC.RefreshWindow()
	end
end

function MC.OnGumpClosed(gumpID, windowName)
	-- BUG-626: Final pre-close capture pass so fast "Open -> Delete Now" before SlowTick (0.5s)
	-- still archives the full message body copy before releasing temporary PENDING_GUMP tracking!
	if gumpID ~= nil or (type(windowName) == "string" and windowName ~= "") then
		pcall(MC.OnOtherGumpArrived, gumpID, nil, windowName)
	end
	if type(windowName) == "string" and windowName ~= "" then
		MC.ReleaseGumpWindowTracking(windowName)
	end
	if gumpID ~= nil then
		MC.ReleaseGumpWindowTracking("gump_" .. tostring(gumpID))
	end
end

function MC.ScanOpenGumps()
	local scannedWins = {}
	if GumpData and type(GumpData.Gumps) == "table" then
		for gid, gd in pairs(GumpData.Gumps) do
			local gidNum = tonumber(gid)
			local isPass = (GumpsParsing and GumpsParsing.IsPassthroughGump and GumpsParsing.IsPassthroughGump(gidNum or gid, gd)) == true
			if type(gd) == "table" and not isPass and not (gidNum and SKIP_DEDICATED_GUMP_IDS[gidNum]) then
				local rw = (type(gd.windowName) == "string") and gd.windowName or ""
				if rw ~= "" then scannedWins[rw] = true end
				pcall(MC.OnOtherGumpArrived, gid, gd, rw)
			end
		end
	end
	if GenericGump and type(GenericGump.LabelsByWindow) == "table" then
		for topWin, _ in pairs(GenericGump.LabelsByWindow) do
			if type(topWin) == "string" and topWin ~= "" and not scannedWins[topWin] and DoesWindowNameExist(topWin) then
				local gid = GenericGump.GumpsList and GenericGump.GumpsList[topWin]
				local gidNum = tonumber(gid)
				local gd = (gid and GumpData and GumpData.Gumps) and GumpData.Gumps[gid] or nil
				local isPass = (GumpsParsing and GumpsParsing.IsPassthroughGump and GumpsParsing.IsPassthroughGump(gidNum or gid, gd)) == true
				if not isPass and not (gidNum and SKIP_DEDICATED_GUMP_IDS[gidNum]) then
					pcall(MC.OnOtherGumpArrived, gid, gd, topWin)
				end
			end
		end
	end
	-- Reclaim stale signature & dedup tracking entries for closed GenericGump* & gump_<id> entries (ML-17)
	local deadKeys = {}
	local function isStaleGumpKey(procKey)
		if type(procKey) ~= "string" then return false end
		if string.sub(procKey, 1, 11) == "GenericGump" then
			return not DoesWindowNameExist(procKey)
		end
		if string.sub(procKey, 1, 5) == "gump_" then
			local rawId = string.sub(procKey, 6)
			local numId = tonumber(rawId)
			local gMap = GumpData and GumpData.Gumps
			if type(gMap) ~= "table" then return true end
			if (numId and gMap[numId] ~= nil) or gMap[rawId] ~= nil then
				return false
			end
			return true
		end
		return false
	end
	for procKey, _ in pairs(MC._ProcessedGumpSig) do
		if isStaleGumpKey(procKey) then
			deadKeys[procKey] = true
		end
	end
	for procKey, _ in pairs(MC._WinToGumpSigs) do
		if isStaleGumpKey(procKey) then
			deadKeys[procKey] = true
		end
	end
	for i = 1, #MC.Entries do
		local e = MC.Entries[i]
		if e and (e.subKind == "PENDING_GUMP" or e.isPendingGump) and isStaleGumpKey(e.pendingWin) then
			deadKeys[e.pendingWin] = true
		end
	end
	for procKey, _ in pairs(deadKeys) do
		MC.ReleaseGumpWindowTracking(procKey)
	end
end

function MC.OnSlowTick()
	-- BUG-531: Deferred per-character load once PlayerId settles (preserves any messages captured right after login)
	local pidNow = WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId) or 0
	if pidNow > 0 and (MC._LoadedPlayerId or 0) <= 0 then
		local earlyEntries = {}
		for i = 1, #MC.Entries do
			earlyEntries[i] = MC.Entries[i]
		end
		MC.LoadEntriesFromDisk()
		local mergedAny = false
		for i = 1, #earlyEntries do
			local e = earlyEntries[i]
			if e and e.text and e.text ~= "" and e.subKind ~= "PENDING_GUMP" then
				local sig = tostring(e.category or "auction") .. "|" .. tostring(e.timeStr or "--:--:--") .. "|" .. e.text
				if not MC._SeenSigs[sig] then
					MC.RememberSeenSig(sig)
					local id = MC._NextId
					MC._NextId = id + 1
					MC.Entries[#MC.Entries + 1] = {
						id       = id,
						category = e.category,
						subKind  = e.subKind,
						timeStr  = e.timeStr,
						unread   = e.unread,
						text     = e.text,
					}
					mergedAny = true
				end
			end
		end
		while #MC.Entries > MC.MAX_ENTRIES do
			table.remove(MC.Entries, 1)
		end
		if mergedAny then
			pcall(MC.SaveEntriesToDisk)
		end
		MC.NotifyControlBar()
		if DoesWindowNameExist(MC.WindowName) and WindowGetShowing(MC.WindowName) then
			MC.RefreshWindow()
		end
	end
	MC.ScanChatLogIncremental()
	if (GumpData and type(GumpData.Gumps) == "table" and next(GumpData.Gumps) ~= nil)
		or (GenericGump and type(GenericGump.LabelsByWindow) == "table" and next(GenericGump.LabelsByWindow) ~= nil) then
		MC.ScanOpenGumps()
	end
end

-- BUG-122: Live diagnostics helper (/script Artemis.MessageConsole.DumpOpenGumps())
function MC.DumpOpenGumps()
	local out = {}
	local function emit(s)
		out[#out + 1] = tostring(s or "")
	end
	emit("=== Artemis.MessageConsole.DumpOpenGumps (" .. FormatClockNow(nil) .. ") ===")

	emit("-- [1] GumpData.Gumps --")
	local gCount = 0
	if GumpData and type(GumpData.Gumps) == "table" then
		for gid, gd in pairs(GumpData.Gumps) do
			gCount = gCount + 1
			local inMap = (GumpsParsing and GumpsParsing.GumpMaps and GumpsParsing.GumpMaps[gid])
			local mapName = (type(inMap) == "table" and inMap.name) and tostring(inMap.name) or "nil"
			local wName = (type(gd) == "table" and type(gd.windowName) == "string") and gd.windowName or ""
			local ex = (wName ~= "" and DoesWindowNameExist(wName)) and "Y" or "N"
			local sh = (ex == "Y" and WindowGetShowing(wName)) and "Y" or "N"
			local lblCnt = 0
			if type(gd) == "table" and type(gd.Labels) == "table" then
				for _ in pairs(gd.Labels) do lblCnt = lblCnt + 1 end
			end
			local lines, resWin = ExtractAllGumpLabelLines(gid, gd, wName)
			emit(string.format("  gumpID=%s map=%s win=%s(resolved=%s) exist=%s show=%s rawLabels=%d extracted=%d",
				tostring(gid), mapName, wName, tostring(resWin), ex, sh, lblCnt, #lines))
			for idx = 1, #lines do
				emit(string.format("    line[%d]: %s", idx, lines[idx]))
			end
		end
	end
	if gCount == 0 then emit("  (none)") end

	emit("-- [2] GenericGump.LabelsByWindow --")
	local lbwCount = 0
	if GenericGump and type(GenericGump.LabelsByWindow) == "table" then
		for topWin, arr in pairs(GenericGump.LabelsByWindow) do
			lbwCount = lbwCount + 1
			local ex = (type(topWin) == "string" and DoesWindowNameExist(topWin)) and "Y" or "N"
			local sh = (ex == "Y" and WindowGetShowing(topWin)) and "Y" or "N"
			local gid = GenericGump.GumpsList and GenericGump.GumpsList[topWin]
			local lines = ExtractAllGumpLabelLines(gid, nil, topWin)
			emit(string.format("  topWin=%s gumpID=%s exist=%s show=%s entries=%d extracted=%d",
				tostring(topWin), tostring(gid), ex, sh, (type(arr) == "table" and #arr or 0), #lines))
			for idx = 1, #lines do
				emit(string.format("    line[%d]: %s", idx, lines[idx]))
			end
		end
	end
	if lbwCount == 0 then emit("  (none)") end

	emit("-- [3] GenericGump1..32 Window Probe --")
	local foundWin = 0
	for i = 1, 32 do
		local w = "GenericGump" .. tostring(i)
		if DoesWindowNameExist(w) then
			foundWin = foundWin + 1
			local gid = GenericGump and GenericGump.GumpsList and GenericGump.GumpsList[w]
			emit(string.format("  %s: show=%s gumpID=%s", w, WindowGetShowing(w) and "Y" or "N", tostring(gid)))
		end
	end
	if foundWin == 0 then emit("  (none)") end

	local logPath = "logs/artemis_msg_gump_diag.txt"
	pcall(function()
		local logName = "ArtemisMsgGumpDiag"
		TextLogCreate(logName, 2048)
		TextLogSetIncrementalSaving(logName, true, logPath)
		TextLogClear(logName)
		TextLogSetEnabled(logName, true)
		for i = 1, #out do
			TextLogAddEntry(logName, 1, Artemis.W(out[i]))
		end
		TextLogDestroy(logName)
	end)
	local summary = string.format("[MessageConsole] DumpOpenGumps done: Gumps=%d LabelsByWin=%d GenericGump1..32=%d -> %s",
		gCount, lbwCount, foundWin, logPath)
	if Debug and Debug.Print then Debug.Print(summary) end
	if Artemis and Artemis.Log then pcall(Artemis.Log, summary) end
	return summary
end

----------------------------------------------------------------
-- 6. Message Reception Console Window UI (Built via Artemis.UI)
----------------------------------------------------------------
function MC.RebuildFilteredList()
	local buf = MC._FilteredBuf
	for i = #buf, 1, -1 do
		buf[i] = nil
	end
	local flt = MC.ActiveFilter or "all"
	-- Newest first so latest GM / Auction notice is always at Row 1!
	for i = #MC.Entries, 1, -1 do
		local e = MC.Entries[i]
		if flt == "all" or e.category == flt then
			buf[#buf + 1] = e
		end
	end
	return buf
end

function MC.EnsureWindowCreated()
	local win = MC.WindowName
	if DoesWindowNameExist(win) then
		if not DoesWindowNameExist(win .. "Row1DelBtn") or not DoesWindowNameExist(win .. "BtnDeleteOne") then
			DestroyWindow(win)
		else
			return true
		end
	end
	local UI = Artemis.UI
	if not UI then return false end

	local winW = 660
	local winH = 446

	UI.CreateWindow({
		name         = win,
		width        = winW,
		height       = winH,
		point        = "center",
		x            = 0,
		y            = 24,
		visible      = false,
		movable      = true,
		savePos      = true,
		bg           = { r = 12, g = 16, b = 26, a = 0.96 },
		border       = { r = 196, g = 164, b = 94, a = 0.96 },
		accent       = { r = 236, g = 198, b = 108, a = 1.00 },
		onMouseWheel = function(_, _, _, delta)
			local d = tonumber(delta) or 0
			if d > 0 then
				MC.ScrollBy(-2)
			elseif d < 0 then
				MC.ScrollBy(2)
			end
		end,
		onHidden     = function()
			MC.NotifyControlBar()
		end,
	})

	-- Header Icon + Title
	UI.CreateIconTextButton(win, win .. "HeaderBadge", {
		icon        = "ui_icon_cb_inbox",
		text        = "受信箱",
		x           = 12,
		y           = 7,
		width       = 92,
		height      = 25,
		style       = "primary",
		tooltip     = "重要メッセージ受付コンソール（GMコール通知・オークション金庫・ベンダー売上）",
		onClick     = function() MC.MarkAllRead() end,
	})

	UI.CreateLabel(win, win .. "Title", {
		text      = "GMコール・運営応答 ＆ オークション・販売通知",
		x         = 112,
		y         = 11,
		width     = 294,
		height    = 20,
		font      = "UO_Chat_UMEGOTHIC_13pt",
		fontScale = 0.92,
		color     = { r = 246, g = 232, b = 192 },
	})

	UI.CreateButton(win, win .. "BtnTest", {
		text      = "＋テスト受信",
		x         = 412,
		y         = 7,
		width     = 84,
		height    = 24,
		font      = "UO_Chat_UMEGOTHIC_11pt",
		fontScale = 0.92,
		style     = "primary",
		tooltip   = "GM着信・オークション落札・ベンダー売上のサンプル通知を1件追加して表示を確認します",
		onClick   = function() MC.PushTestSample() end,
	})

	UI.CreateButton(win, win .. "BtnClear", {
		text      = "全消去",
		x         = 502,
		y         = 7,
		width     = 64,
		height    = 24,
		font      = "UO_Chat_UMEGOTHIC_11pt",
		fontScale = 0.92,
		style     = "default",
		tooltip   = "保存されている受信メッセージ履歴をすべてクリアします",
		onClick   = function() MC.ClearAll() end,
	})

	UI.CreateButton(win, win .. "BtnClose", {
		text      = "X",
		x         = 622,
		y         = 7,
		width     = 26,
		height    = 24,
		font      = "UO_Chat_UMEGOTHIC_11pt",
		fontScale = 0.92,
		style     = "danger",
		tooltip   = "メッセージ受付コンソールを閉じます",
		onClick   = function()
			WindowSetShowing(win, false)
			MC.NotifyControlBar()
		end,
	})

	-- Row 2: Filter Tabs + Per-Source Capture Toggles
	UI.CreateButton(win, win .. "TabAll", {
		text      = "すべて (0)",
		x         = 12,
		y         = 38,
		width     = 104,
		height    = 25,
		font      = "UO_Chat_UMEGOTHIC_11pt",
		fontScale = 0.92,
		style     = "active",
		onClick   = function()
			MC.ActiveFilter = "all"
			MC.ScrollOffset = 0
			MC.RefreshWindow()
		end,
	})

	UI.CreateButton(win, win .. "TabGM", {
		text      = "GM・運営 (0)",
		x         = 120,
		y         = 38,
		width     = 118,
		height    = 25,
		font      = "UO_Chat_UMEGOTHIC_11pt",
		fontScale = 0.92,
		style     = "default",
		onClick   = function()
			MC.ActiveFilter = "gm"
			MC.ScrollOffset = 0
			MC.RefreshWindow()
		end,
	})

	UI.CreateButton(win, win .. "TabAuction", {
		text      = "オークション・販売 (0)",
		x         = 242,
		y         = 38,
		width     = 154,
		height    = 25,
		font      = "UO_Chat_UMEGOTHIC_11pt",
		fontScale = 0.92,
		style     = "default",
		onClick   = function()
			MC.ActiveFilter = "auction"
			MC.ScrollOffset = 0
			MC.RefreshWindow()
		end,
	})

	UI.CreateButton(win, win .. "ChkGM", {
		text      = "GM監視: ON",
		x         = 412,
		y         = 38,
		width     = 106,
		height    = 25,
		font      = "UO_Chat_UMEGOTHIC_11pt",
		fontScale = 0.90,
		style     = "success",
		tooltip   = "GM専用チャンネル発言およびシステムログのGMコール・ヘルプ応答の自動取り込みをON/OFFします",
		onClick   = function() MC.SetCaptureGM(not MC.CaptureGM) end,
	})

	UI.CreateButton(win, win .. "ChkAuction", {
		text      = "取引監視: ON",
		x         = 522,
		y         = 38,
		width     = 126,
		height    = 25,
		font      = "UO_Chat_UMEGOTHIC_11pt",
		fontScale = 0.90,
		style     = "success",
		tooltip   = "オークション金庫（入札・落札・終了）・バザー・ベンダー売上通知の自動取り込みをON/OFFします",
		onClick   = function() MC.SetCaptureAuction(not MC.CaptureAuction) end,
	})

	-- Message List Container Card (7 Pooled Rows x 36px; BUG-626: room for 3-digit ScrollInfo 94-100/100)
	local listCard = UI.CreateCard(win, win .. "ListCard", {
		x      = 12,
		y      = 69,
		width  = 584,
		height = 266,
		bg     = { r = 8, g = 11, b = 18, a = 0.95 },
		border = { r = 68, g = 82, b = 108, a = 0.90 },
	})

	UI.CreateLabel(listCard, win .. "EmptyHint", {
		text      = "現在受信した重要通知はありません。\n（GMコール応答・運営放送・オークション金庫の入札/落札・ベンダー売上が届くと自動記録されます）",
		x         = 18,
		y         = 104,
		width     = 548,
		height    = 56,
		align     = "center",
		wordWrap  = true,
		font      = "UO_Chat_UMEGOTHIC_13pt",
		fontScale = 0.90,
		color     = { r = 148, g = 163, b = 186 },
	})

	for r = 1, MC.VISIBLE_ROWS do
		local rowIdx = r
		local rowName = win .. "Row" .. r
		local ry = 6 + (r - 1) * 36
		UI.CreateCard(listCard, rowName, {
			x           = 6,
			y           = ry,
			width       = 572,
			height      = 33,
			handleInput = true,
			bg          = { r = 16, g = 22, b = 34, a = 0.92 },
			border      = { r = 52, g = 66, b = 90, a = 0.88 },
			onClick     = function()
				local list = MC._FilteredBuf
				local entry = list[MC.ScrollOffset + rowIdx]
				if entry then
					MC.SelectedEntryId = entry.id
					if entry.unread then
						entry.unread = false
						MC.SaveEntriesToDisk()
						MC.NotifyControlBar()
					end
					MC.RefreshWindow()
				end
			end,
		})

		UI.CreateLabel(rowName, rowName .. "Tag", {
			text      = "[オークション]",
			x         = 8,
			y         = 8,
			width     = 96,
			height    = 18,
			font      = "UO_Chat_UMEGOTHIC_11pt",
			fontScale = 0.92,
			color     = { r = 255, g = 212, b = 96 },
		})

		UI.CreateLabel(rowName, rowName .. "Time", {
			text      = "00:00:00",
			x         = 106,
			y         = 8,
			width     = 64,
			height    = 18,
			font      = "UO_Chat_UMEGOTHIC_11pt",
			fontScale = 0.90,
			color     = { r = 158, g = 176, b = 202 },
		})

		UI.CreateLabel(rowName, rowName .. "Summary", {
			text      = "",
			x         = 174,
			y         = 7,
			width     = 364,
			height    = 20,
			font      = "UO_Chat_UMEGOTHIC_13pt",
			fontScale = 0.88,
			color     = { r = 236, g = 242, b = 250 },
		})

		UI.CreateButton(rowName, rowName .. "DelBtn", {
			text      = "×",
			x         = 544,
			y         = 6,
			width     = 22,
			height    = 21,
			noStripe  = true,
			font      = "UO_Chat_UMEGOTHIC_11pt",
			fontScale = 0.82,
			style     = "danger",
			tooltip   = "この通知を履歴から削除します",
			onClick   = function()
				local list = MC._FilteredBuf
				local entry = list[MC.ScrollOffset + rowIdx]
				if entry and not entry.isPendingGump and entry.subKind ~= "PENDING_GUMP" then
					MC.DeleteEntry(entry.id)
				end
			end,
		})
	end

	-- Right Scroll Strip ([▲] / Pos / [▼]; BUG-626: 60px wide ScrollInfo fits 94-100/100 cleanly)
	UI.CreateButton(win, win .. "BtnUp", {
		text    = "▲",
		x       = 618,
		y       = 69,
		width   = 30,
		height  = 80,
		style   = "default",
		tooltip = "上の履歴へスクロール（マウスホイール対応）",
		onClick = function() MC.ScrollBy(-3) end,
	})

	UI.CreateLabel(win, win .. "ScrollInfo", {
		text      = "0/0",
		x         = 598,
		y         = 192,
		width     = 60,
		height    = 20,
		align     = "center",
		font      = "UO_Chat_UMEGOTHIC_10pt",
		fontScale = 0.78,
		color     = { r = 176, g = 190, b = 212 },
	})

	UI.CreateButton(win, win .. "BtnDown", {
		text    = "▼",
		x       = 618,
		y       = 255,
		width   = 30,
		height  = 80,
		style   = "default",
		tooltip = "下の履歴へスクロール（マウスホイール対応）",
		onClick = function() MC.ScrollBy(3) end,
	})

	-- Bottom Full-Message Detail Card (Word-wrapped so long auction/GM notices are 100% readable)
	local detailCard = UI.CreateCard(win, win .. "DetailCard", {
		x      = 12,
		y      = 342,
		width  = 636,
		height = 92,
		bg     = { r = 14, g = 20, b = 32, a = 0.96 },
		border = { r = 156, g = 132, b = 78, a = 0.92 },
	})

	UI.CreateLabel(detailCard, win .. "DetailHeader", {
		text      = "▼ 選択メッセージ全文",
		x         = 10,
		y         = 6,
		width     = 548,
		height    = 18,
		font      = "UO_Chat_UMEGOTHIC_11pt",
		fontScale = 0.92,
		color     = { r = 236, g = 202, b = 122 },
	})

	UI.CreateButton(detailCard, win .. "BtnDeleteOne", {
		text      = "削除",
		x         = 564,
		y         = 4,
		width     = 62,
		height    = 20,
		noStripe  = true,
		font      = "UO_Chat_UMEGOTHIC_11pt",
		fontScale = 0.84,
		style     = "danger",
		tooltip   = "現在選択中の通知 1 件を履歴から削除します",
		onClick   = function()
			if MC.SelectedEntryId ~= nil then
				MC.DeleteEntry(MC.SelectedEntryId)
			end
		end,
	})

	UI.CreateLabel(detailCard, win .. "DetailBody", {
		text      = "上のリストから通知をクリックすると、ここに全文が折り返し表示されます。",
		x         = 10,
		y         = 27,
		width     = 616,
		height    = 60,
		wordWrap  = true,
		font      = "UO_Chat_UMEGOTHIC_13pt",
		fontScale = 0.90,
		color     = { r = 240, g = 244, b = 252 },
	})

	return true
end

function MC.ScrollBy(deltaRows)
	local list = MC.RebuildFilteredList()
	local maxOff = math.max(0, #list - MC.VISIBLE_ROWS)
	MC.ScrollOffset = math.max(0, math.min(maxOff, (tonumber(MC.ScrollOffset) or 0) + (tonumber(deltaRows) or 0)))
	MC.RefreshWindow()
end

function MC.RefreshWindow()
	local win = MC.WindowName
	if not DoesWindowNameExist(win) then
		return
	end
	local UI = Artemis.UI
	if not UI then return end

	local total, gmCount, aucCount = MC.GetCounts()
	UI.SetButtonStyle(win .. "TabAll",     (MC.ActiveFilter == "all")     and "active" or "default", string.format("すべて (%d)", total))
	UI.SetButtonStyle(win .. "TabGM",      (MC.ActiveFilter == "gm")      and "danger" or "default", string.format("GM・運営 (%d)", gmCount))
	UI.SetButtonStyle(win .. "TabAuction", (MC.ActiveFilter == "auction") and "warning" or "default", string.format("オークション・販売 (%d)", aucCount))

	UI.SetButtonStyle(win .. "ChkGM",      MC.CaptureGM      and "success" or "default", MC.CaptureGM      and "GM監視: ON"   or "GM監視: OFF")
	UI.SetButtonStyle(win .. "ChkAuction", MC.CaptureAuction and "success" or "default", MC.CaptureAuction and "取引監視: ON" or "取引監視: OFF")

	local list = MC.RebuildFilteredList()
	local maxOff = math.max(0, #list - MC.VISIBLE_ROWS)
	if MC.ScrollOffset > maxOff then
		MC.ScrollOffset = maxOff
	end

	if DoesWindowNameExist(win .. "EmptyHint") then
		WindowSetShowing(win .. "EmptyHint", #list == 0)
	end

	local selectedEntry = nil
	if #list > 0 then
		for i = 1, #list do
			if list[i].id == MC.SelectedEntryId then
				selectedEntry = list[i]
				break
			end
		end
		if not selectedEntry then
			selectedEntry = list[1]
			MC.SelectedEntryId = selectedEntry.id
		end
	end

	local isEn = IsEnglishUI()
	local isLight = (Artemis and Artemis.Config and Artemis.Config.Theme and Artemis.Config.Theme.IsLightTheme == true)

	for r = 1, MC.VISIBLE_ROWS do
		local rowName = win .. "Row" .. r
		local entry = list[MC.ScrollOffset + r]
		if entry then
			WindowSetShowing(rowName, true)
			if entry.subKind == "PENDING_GUMP" or entry.isPendingGump then
				entry.text = FormatPendingGumpText(entry.pendingCount, entry.pendingSubject)
			end
			local isSel     = (selectedEntry and selectedEntry.id == entry.id)
			local isGM      = (entry.category == "gm")
			local isPending = (entry.subKind == "PENDING_GUMP" or entry.isPendingGump == true)

			local bgCol, bdrCol
			if isPending then
				if isLight then
					bgCol  = isSel and { r = 198, g = 228, b = 242, a = 0.96 } or { r = 216, g = 236, b = 246, a = 0.94 }
					bdrCol = isSel and { r = 18, g = 112, b = 156, a = 1.00 } or { r = 48, g = 132, b = 172, a = 0.92 }
				else
					bgCol  = isSel and { r = 18, g = 46, b = 64, a = 0.96 } or { r = 12, g = 30, b = 46, a = 0.92 }
					bdrCol = isSel and { r = 96, g = 216, b = 255, a = 1.00 } or { r = 56, g = 152, b = 198, a = 0.90 }
				end
			elseif isSel then
				bgCol  = isGM and { r = 56, g = 20, b = 32, a = 0.96 } or { r = 46, g = 34, b = 16, a = 0.96 }
				bdrCol = isGM and { r = 255, g = 108, b = 138, a = 1.00 } or { r = 248, g = 206, b = 96, a = 1.00 }
			else
				bgCol  = isGM and { r = 34, g = 14, b = 22, a = 0.90 } or { r = 16, g = 22, b = 34, a = 0.90 }
				bdrCol = isGM and { r = 156, g = 58, b = 78, a = 0.88 } or { r = 58, g = 72, b = 98, a = 0.86 }
			end
			if not isPending and UI.ResolveSurfaceColor then
				bgCol  = UI.ResolveSurfaceColor(rowName .. "BG", bgCol, bgCol, false, "card")
				bdrCol = UI.ResolveSurfaceColor(rowName .. "Border", bdrCol, bdrCol, true)
			end
			UI.ApplyStyle(rowName .. "BG", bgCol)
			UI.ApplyStyle(rowName .. "Border", bdrCol)
			if UI.Cards and UI.Cards[rowName] then
				UI.Cards[rowName].bg     = bgCol
				UI.Cards[rowName].border = bdrCol
			end

			local tagText, tagCol
			if isPending then
				tagText = isEn and "[Unread]" or "[未開封]"
				tagCol  = isLight and { r = 14, g = 96, b = 142 } or { r = 96, g = 216, b = 255 }
			elseif isGM then
				tagText = isEn and "[GM/Staff]" or "[GM・運営]"
				tagCol  = { r = 255, g = 118, b = 148 }
			elseif entry.subKind == "VENDOR" or entry.subKind == "VENDOR_GUMP" then
				tagText = isEn and "[Vendor]" or "[ベンダー]"
				tagCol  = { r = 122, g = 236, b = 176 }
			else
				tagText = isEn and "[Auction]" or "[オークション]"
				tagCol  = { r = 255, g = 212, b = 92 }
			end
			UI.SetText(rowName .. "Tag", tagText, tagCol)
			UI.SetText(rowName .. "Time", entry.timeStr or "--:--:--", { r = 164, g = 182, b = 208 })

			local fitted = UI.FitTextToWidth(entry.text, "UO_Chat_UMEGOTHIC_13pt", 0.88, 356, "..")
			UI.SetText(rowName .. "Summary", fitted, { r = 240, g = 244, b = 252 })
			if DoesWindowNameExist(rowName .. "DelBtn") then
				WindowSetShowing(rowName .. "DelBtn", not isPending)
			end
		else
			WindowSetShowing(rowName, false)
		end
	end

	if #list == 0 then
		UI.SetText(win .. "ScrollInfo", "0/0", { r = 148, g = 163, b = 184 })
		UI.SetText(win .. "DetailHeader", "▼ 選択メッセージ全文", { r = 236, g = 202, b = 122 })
		UI.SetText(win .. "DetailBody", "受信したGMコール応答やオークション金庫・ベンダー通知がここに全文表示されます。", { r = 164, g = 178, b = 198 })
		if DoesWindowNameExist(win .. "BtnDeleteOne") then
			WindowSetShowing(win .. "BtnDeleteOne", false)
		end
	else
		local topNum = MC.ScrollOffset + 1
		local botNum = math.min(#list, MC.ScrollOffset + MC.VISIBLE_ROWS)
		UI.SetText(win .. "ScrollInfo", string.format("%d-%d/%d", topNum, botNum, #list), { r = 196, g = 210, b = 230 })
		if selectedEntry then
			local selPending = (selectedEntry.subKind == "PENDING_GUMP" or selectedEntry.isPendingGump == true)
			if DoesWindowNameExist(win .. "BtnDeleteOne") then
				WindowSetShowing(win .. "BtnDeleteOne", not selPending)
			end
			local hdrKind, hdrCol
			if selPending then
				hdrKind = isEn and "[Unread Player Message]" or "【未開封プレイヤーメッセージ】"
				hdrCol  = isLight and { r = 14, g = 96, b = 142 } or { r = 96, g = 216, b = 255 }
			elseif selectedEntry.category == "gm" then
				hdrKind = isEn and "[GM / Staff Notice]" or "【GM・運営通知】"
				hdrCol  = { r = 255, g = 128, b = 156 }
			elseif selectedEntry.subKind == "VENDOR" or selectedEntry.subKind == "VENDOR_GUMP" then
				hdrKind = isEn and "[Vendor Sales Notice]" or "【ベンダー売上・取引通知】"
				hdrCol  = { r = 122, g = 236, b = 176 }
			else
				hdrKind = isEn and "[Auction Safe / Bazaar Notice]" or "【オークション金庫・バザー通知】"
				hdrCol  = { r = 250, g = 214, b = 112 }
			end
			local timeLabel = isEn and "Received: " or "受信時刻: "
			UI.SetText(win .. "DetailHeader", string.format("%s  %s%s", hdrKind, timeLabel, selectedEntry.timeStr or "--:--:--"), hdrCol)
			UI.SetText(win .. "DetailBody", selectedEntry.text, { r = 244, g = 247, b = 255 })
		end
	end
end

function MC.ToggleWindow()
	if not MC.EnsureWindowCreated() then
		return
	end
	local win = MC.WindowName
	local show = not WindowGetShowing(win)
	WindowSetShowing(win, show)
	if show then
		MC.MarkAllRead()
		MC.RefreshWindow()
		if Artemis.ControlBar and Artemis.ControlBar.ClampWindowToScreen and Artemis.ClampToScreen then
			pcall(Artemis.ControlBar.ClampWindowToScreen, win)
		end
	end
	MC.NotifyControlBar()
end

function MC.OpenWindow(filterTab)
	if not MC.EnsureWindowCreated() then
		return
	end
	if filterTab == "gm" or filterTab == "auction" or filterTab == "all" then
		MC.ActiveFilter = filterTab
		MC.ScrollOffset = 0
	end
	WindowSetShowing(MC.WindowName, true)
	MC.MarkAllRead()
	MC.RefreshWindow()
	MC.NotifyControlBar()
end

function MC.Initialize()
	MC.LoadSettings()
	MC.LoadEntriesFromDisk()
	-- BUG-365: Restore persisted Chat TextLog watermark BEFORE initial scan to block cross-character contagion & post-ClearAll resurrection
	pcall(MC.RestoreChatWatermark)
	-- Immediate initial scan so login-burst Auction Safe / Vendor messages & open Player Message gumps are captured on frame 0
	pcall(MC.ScanChatLogIncremental)
	pcall(MC.ScanOpenGumps)
	if Artemis.Scheduler then
		Artemis.Scheduler.Register("MessageConsoleScan", "slow", MC.OnSlowTick)
	end
	MC.NotifyControlBar()
end

function MC.Shutdown()
	if Artemis.Scheduler and Artemis.Scheduler.Unregister then
		pcall(Artemis.Scheduler.Unregister, "MessageConsoleScan")
	end
	local tailSig = MC._LastTailSig
	if not tailSig or tailSig == "" then
		tailSig = MC.CaptureCurrentChatTailSig()
	end
	if tailSig and tailSig ~= "" then
		pcall(MC.SaveChatCursorSig, tailSig, true)
	elseif MC._CursorDirty then
		pcall(MC.FlushChatCursorSigsToDisk, true)
	end
	pcall(MC.SaveEntriesToDisk)
end

-- BUG-121 / BUG-122 / BUG-123: Non-destructive self-test suite (/script Artemis.MessageConsole.RunSelfTestSuite())
function MC.RunSelfTestSuite()
	local origEntries   = MC.Entries
	local origSigs      = MC._SeenSigs
	local origOrder     = MC._SeenOrder
	local origProcSig   = MC._ProcessedGumpSig
	local origWinSigs   = MC._WinToGumpSigs
	local origNextId    = MC._NextId
	local origSelId     = MC.SelectedEntryId
	local origSave      = MC.SaveEntriesToDisk
	local origSaveCur   = MC.SaveChatCursorSig
	local origLastCnt   = MC._LastChatCount
	local origLastTail  = MC._LastTailSig
	local origCapGM     = MC.CaptureGM
	local origCapAuc    = MC.CaptureAuction

	MC.Entries           = {}
	MC._SeenSigs         = {}
	MC._SeenOrder        = {}
	MC._ProcessedGumpSig = {}
	MC._WinToGumpSigs    = {}
	MC._NextId           = 1
	MC.CaptureGM         = true
	MC.CaptureAuction    = true
	MC.SaveEntriesToDisk = function() end
	MC.SaveChatCursorSig = function() return true end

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

	-- 1. Seller Auction Player Message Gump (JP)
	local sellerGump = {
		windowName = "MockPlayerMsg_Seller1",
		Labels = {
			[1] = { text = "1 メッセージ" },
			[2] = { text = "あなたが出品したAnon's Spellbookのオークションは0プラチナと2000000ゴールドで終了しました。落札金額はあなたの口座に振り込まれています。" },
			[3] = { text = "このメッセージは0日と23時間58分後に消滅します。" },
			[4] = { text = "今すぐ削除" },
		},
	}
	Check(MC.OnOtherGumpArrived(991001, sellerGump) == true, "BUG121_SellerJP_Captured")
	local e1 = MC.Entries[#MC.Entries]
	Check(e1 and e1.category == "auction" and e1.subKind == "AUCTION_GUMP"
		and string.find(e1.text, "Anon's Spellbook", 1, true) ~= nil
		and string.find(e1.text, "後に消滅します", 1, true) == nil
		and string.find(e1.text, "今すぐ削除", 1, true) == nil, "BUG121_SellerJP_CleanBodyNoChrome")

	-- 2. Re-arrival with changed expiry timer & message count (relog / reopen) => zero duplicate
	local sellerRelog = {
		windowName = "MockPlayerMsg_Seller2",
		Labels = {
			[1] = { text = "2 メッセージ" },
			[2] = { text = "あなたが出品したAnon's Spellbookのオークションは0プラチナと2000000ゴールドで終了しました。落札金額はあなたの口座に振り込まれています。" },
			[3] = { text = "このメッセージは0日と23時間50分後に消滅します。" },
			[4] = { text = "今すぐ削除" },
		},
	}
	Check(MC.OnOtherGumpArrived(991001, sellerRelog) == false and #MC.Entries == 1, "BUG121_TimerDriftRelog_Deduped")

	-- 3. Buyer Auction Player Message Gump (JP)
	local buyerGump = {
		windowName = "MockPlayerMsg_Buyer1",
		Labels = {
			[1] = { text = "1 メッセージ" },
			[2] = { text = "あなたはAnon's Spellbookを入札金額0プラチナと2000000ゴールドで落札しました！ オークション終了後3日以内にアイテムを引き取らない場合は取引は無効になります。" },
			[3] = { text = "このメッセージは0日と23時間58分後に消滅します。" },
			[4] = { text = "今すぐ削除" },
		},
	}
	Check(MC.OnOtherGumpArrived(991002, buyerGump) == true and #MC.Entries == 2, "BUG121_BuyerJP_Captured")

	-- 4. English Auction Player Message Gump
	local enGump = {
		windowName = "MockPlayerMsg_EN1",
		Labels = {
			[1] = { text = "1 Message" },
			[2] = { text = "You have won the auction for Anon's Spellbook with a bid of 2,000,000 gold!" },
			[3] = { text = "This message will expire in 0 days, 23 hours, 55 minutes." },
			[4] = { text = "Delete Now" },
		},
	}
	Check(MC.OnOtherGumpArrived(991003, enGump) == true and #MC.Entries == 3, "BUG121_BuyerEN_Captured")

	-- 5. Regular Auction Safe Bidding Gump => MUST NOT be captured
	local normalSafeGump = {
		windowName = "MockAuctionSafe_Normal",
		Labels = {
			[1] = { text = "オークション金庫" },
			[2] = { text = "現在の最高入札額: 2,000,000" },
			[3] = { text = "入札する" },
		},
	}
	Check(MC.OnOtherGumpArrived(991004, normalSafeGump) == false and #MC.Entries == 3, "BUG121_NormalAuctionSafe_Ignored")

	-- 6. Standalone GM Reply Gump => Captured as GM_GUMP; Help Menu (666) ignored
	local gmGump = {
		windowName = "MockGM_Reply1",
		Labels = {
			[1] = { text = "ゲームマスターからのメッセージ" },
			[2] = { text = "お問い合わせの件を確認いたしました。" },
		},
	}
	Check(MC.OnOtherGumpArrived(991005, gmGump) == true and MC.Entries[#MC.Entries].subKind == "GM_GUMP", "BUG121_StandaloneGMGump_Captured")
	local helpGump = {
		windowName = "MockHelpMenu_666",
		Labels = {
			[1] = { text = "ゲームマスターを呼ぶ" },
		},
	}
	Check(MC.OnOtherGumpArrived(666, helpGump) == false and #MC.Entries == 4, "BUG121_HelpMenu666_Ignored")

	-- 7. BUG-122: Frame-0 empty (0 labels) -> later populated in SAME window (no permanent lockout!)
	local f0Gump = { windowName = "MockPlayerMsg_Frame0", Labels = {} }
	Check(MC.OnOtherGumpArrived(991006, f0Gump) == false and #MC.Entries == 4, "BUG122_Frame0Empty_NotLocked")
	f0Gump.Labels = {
		[0] = { text = "1　メッセージ" }, -- Tests both 0-index and full-width space U+3000
		[1] = { text = "あなたが出品したFlame Bladeのオークションは終了しました。" },
		[2] = { text = "このメッセージは0日と23時間59分後に消滅します。" },
		[3] = { text = "今すぐ削除" },
	}
	Check(MC.OnOtherGumpArrived(991006, f0Gump) == true and #MC.Entries == 5, "BUG122_Frame0LaterPopulated_Captured")
	Check(MC.OnOtherGumpArrived(991006, f0Gump) == false and #MC.Entries == 5, "BUG122_SameContentSig_Skipped")

	-- 8. BUG-122 / BUG-123: Minimized ("1 メッセージ" only) -> immediate PENDING_GUMP -> Expanded in SAME window => auto-replaced by AUCTION_GUMP!
	local minGump = {
		windowName = "MockPlayerMsg_Minimized",
		Labels = {
			[1] = { text = "1 メッセージ" },
		},
	}
	Check(MC.OnOtherGumpArrived(991007, minGump) == true and #MC.Entries == 6
		and MC.Entries[6].subKind == "PENDING_GUMP" and MC.Entries[6].isPendingGump == true,
		"BUG123_Minimized_ImmediatePendingCreated")
	-- Pending entry must NOT be included in disk persist lines
	local persistWithPending = MC.BuildPersistLines()
	Check(#persistWithPending == (1 + 5), "BUG123_PendingExcludedFromDiskPersist")

	minGump.Labels = {
		[1] = { text = "1 メッセージ" },
		[2] = { text = "あなたはCrystal Shieldを落札しました！" },
		[3] = { text = "このメッセージは0日と23時間57分後に消滅します。" },
		[4] = { text = "今すぐ削除" },
	}
	Check(MC.OnOtherGumpArrived(991007, minGump) == true and #MC.Entries == 6
		and MC.Entries[6].subKind == "AUCTION_GUMP" and not MC.Entries[6].isPendingGump,
		"BUG123_ExpandedReplacesPendingCleanly")

	-- 9. BUG-122: Direct GenericGump.LabelsByWindow scan (gData == nil)
	local origLBW = GenericGump and GenericGump.LabelsByWindow
	if GenericGump then
		GenericGump.LabelsByWindow = GenericGump.LabelsByWindow or {}
		GenericGump.LabelsByWindow["MockLBW_OnlyWin"] = {
			{ text = "1 メッセージ" },
			{ text = "あなたが出品したRing of Luckのオークションは終了しました。" },
			{ text = "このメッセージは0日と23時間56分後に消滅します。" },
			{ text = "今すぐ削除" },
		}
		Check(MC.OnOtherGumpArrived(nil, nil, "MockLBW_OnlyWin") == true and #MC.Entries == 7, "BUG122_DirectLabelsByWindow_Captured")
		GenericGump.LabelsByWindow["MockLBW_OnlyWin"] = nil
		GenericGump.LabelsByWindow = origLBW
	end

	-- 10. BUG-123: Closing a minimized PENDING_GUMP removes the temporary placeholder cleanly
	local pendingOnly = {
		windowName = "MockPlayerMsg_PendingClose",
		Labels = { [1] = { text = "2 メッセージ" } },
	}
	local cntBeforeCloseTest = #MC.Entries
	Check(MC.OnOtherGumpArrived(991008, pendingOnly) == true and #MC.Entries == cntBeforeCloseTest + 1
		and MC.Entries[#MC.Entries].subKind == "PENDING_GUMP", "BUG123_Pending2Msg_Created")
	MC.OnGumpClosed(991008, "MockPlayerMsg_PendingClose")
	Check(#MC.Entries == cntBeforeCloseTest, "BUG123_PendingRemovedOnGumpClose")

	-- 11. BUG-123: ClearAll resets dedup caches so identical message is captured again
	MC.ClearAll()
	Check(#MC.Entries == 0, "BUG123_ClearAll_EmptiesEntries")
	Check(MC.OnOtherGumpArrived(991001, sellerGump) == true and #MC.Entries == 1, "BUG123_ClearAll_AllowsReCapture")

	-- 12. BUG-123: Closing first message gump allows 2nd identical-item/same-price trade to be captured
	MC.OnGumpClosed(991001, "MockPlayerMsg_Seller1")
	local seller2ndTrade = {
		windowName = "MockPlayerMsg_SellerTrade2",
		Labels = {
			[1] = { text = "1 メッセージ" },
			[2] = { text = "あなたが出品したAnon's Spellbookのオークションは0プラチナと2000000ゴールドで終了しました。落札金額はあなたの口座に振り込まれています。" },
			[3] = { text = "このメッセージは0日と23時間59分後に消滅します。" },
			[4] = { text = "今すぐ削除" },
		},
	}
	Check(MC.OnOtherGumpArrived(991009, seller2ndTrade) == true and #MC.Entries == 2, "BUG123_PostCloseSamePrice2ndTrade_Captured")

	-- 13. BUG-123: Character-ID scoped storage paths prevent multi-client overwrite
	local pPath, fPath = MC.GetStorePaths()
	local pidNow = WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)
	if pidNow and pidNow > 0 then
		local idStr = tostring(math.floor(pidNow))
		Check(string.find(pPath, "artemis_msg_inbox_" .. idStr .. ".dat", 1, true) ~= nil
			and string.find(fPath, "artemis_msg_inbox_" .. idStr .. ".dat", 1, true) ~= nil,
			"BUG123_PerCharacterStorePath")
	else
		Check(pPath == nil and fPath == nil, "BUG531_NoSharedFallbackWhenNoPid")
	end

	-- 14. BUG-365: Help request abort/cancel notices excluded from GM capture while real GM notices stay captured
	local sysFilter = (SystemData and SystemData.ChatLogFilters and SystemData.ChatLogFilters.SYSTEM) or 0
	local gmFilter  = (SystemData and SystemData.ChatLogFilters and SystemData.ChatLogFilters.GM) or 13
	local cEnAbort = MC.ClassifyChatEntry(sysFilter, "Help request aborted.")
	local cJpAbort = MC.ClassifyChatEntry(sysFilter, "ヘルプ要求を中止しました。")
	local cRealGmS = MC.ClassifyChatEntry(sysFilter, "Game Master Solaris: Reviewing your help request now.")
	local cRealGmC = MC.ClassifyChatEntry(gmFilter, "Hello adventurer, how can I help?")
	Check(cEnAbort == nil, "BUG365_HelpAbortEN_Excluded")
	Check(cJpAbort == nil, "BUG365_HelpAbortJP_Excluded")
	Check(MC.IsExcludedGMNotice("Help request aborted.") == true
		and MC.IsExcludedGMNotice("ヘルプ要求をキャンセルしました。") == true
		and MC.IsExcludedGMNotice("Game Master Solaris: hello") == false, "BUG365_IsExcludedGMNotice_Filter")
	Check(cRealGmS == "gm" and cRealGmC == "gm", "BUG365_RealGM_StillCaptured")

	-- 15. BUG-365: Chat TextLog watermark cursor skips already-processed previous-character log entries
	local mockChat = {
		[0] = { L"20:01:14", sysFilter, L"Help request aborted." },
		[1] = { L"20:05:00", sysFilter, L"Old char auction notice" },
		[2] = { L"20:20:00", sysFilter, L"New char login auction notice" },
	}
	local cursorSig = MakeChatEntrySig(mockChat[1][1], mockChat[1][2], mockChat[1][3])
	local matchedIdx = MC.FindWatermarkIndex(3, function(i)
		local row = mockChat[i]
		return row[1], row[2], row[3]
	end, { cursorSig })
	Check(matchedIdx == 1, "BUG365_WatermarkMatchesLastProcessedCharALog")

	-- 16. BUG-531: Agent/Artemis internal notices excluded from GM & Auction + Login boundary isolates cross-account/cross-char chat
	local cAg1 = MC.ClassifyChatEntry(sysFilter, "[Agent] 整理・回収キューに 5 件登録しました。")
	local cAg2 = MC.ClassifyChatEntry(sysFilter, "整理・回収キューに 5 件登録しました。")
	local cArt = MC.ClassifyChatEntry(sysFilter, "[Artemis] オークション検索テスト完了")
	local cGmQ = MC.ClassifyChatEntry(sysFilter, "あなたのヘルプ要求は現在ヘルプキューに登録されています。")
	Check(cAg1 == nil and cAg2 == nil and cArt == nil, "BUG531_AgentAndArtemisNotices_NeverCaptured")
	Check(MC.IsExcludedGMNotice("[Agent] 整理・回収キューに 5 件登録しました。") == true
		and MC.IsExcludedGMNotice("整理・回収キューに 5 件登録しました。") == true, "BUG531_AgentNotice_PurgedOnLoad")
	Check(cGmQ == "gm", "BUG531_RealGMHelpQueue_StillCaptured")

	local toW = (Artemis and Artemis.W) or StringToWString
	local mockCrossChar = {
		[0] = { L"21:30:00", sysFilter, toW("Game Master Solaris: Old account GM reply") },
		[1] = { L"21:31:00", sysFilter, toW("オークションで落札されました。") },
		[2] = { L"22:50:00", sysFilter, toW("ウルティマ オンラインへようこそ！") },
		[3] = { L"22:50:02", sysFilter, toW("あなたのオークションが終了しました。") },
	}
	local getMockCC = function(i)
		local row = mockCrossChar[i]
		return row[1], row[2], row[3]
	end
	local oldCharSig = MakeChatEntrySig(mockCrossChar[1][1], mockCrossChar[1][2], mockCrossChar[1][3])
	local freshNowSec = 22 * 3600 + 50 * 60 + 5 -- 22:50:05 (5s after login welcome at 22:50:00)
	local curStartNoWm  = MC.ResolveInitialChatCursor(4, getMockCC, {}, freshNowSec)
	local curStartOldWm = MC.ResolveInitialChatCursor(4, getMockCC, { oldCharSig }, freshNowSec)
	Check(curStartNoWm == 3 and curStartOldWm == 3, "BUG531_LoginBoundaryBlocksPrevCharHistory")

	local mockNoWelcome = {
		[0] = { L"21:30:00", sysFilter, toW("Game Master Solaris: Old account GM reply") },
		[1] = { L"21:31:00", sysFilter, toW("オークションで落札されました。") },
	}
	local curStartNoBound = MC.ResolveInitialChatCursor(2, function(i)
		local row = mockNoWelcome[i]
		return row[1], row[2], row[3]
	end, {}, freshNowSec)
	Check(curStartNoBound == 2, "BUG531_NoWatermarkNoBoundary_StartsAtTailNotZero")

	-- 17. BUG-544: Timestamped login boundary guard (15s max age) blocks stale prev-account welcome + supports midnight wrap
	local mockStaleAcc = {
		[0] = { L"18:50:00", sysFilter, toW("ウルティマ オンラインへようこそ！") },
		[1] = { L"18:52:36", sysFilter, toW("あなたのオークションが終了しました。") },
		[2] = { L"19:17:10", sysFilter, toW("オークションで落札されました。") },
	}
	local getStaleAcc = function(i)
		local row = mockStaleAcc[i]
		return row[1], row[2], row[3]
	end
	local nowLateSec = 20 * 3600 + 49 * 60 + 50 -- 20:49:50 (~2 hours later, cursor evicted)
	local staleCur = MC.ResolveInitialChatCursor(3, getStaleAcc, {}, nowLateSec)
	Check(staleCur == 3, "BUG544_StaleLoginBannerOver15s_RejectedToTail")

	local mockFreshLogin = {
		[0] = { L"18:50:00", sysFilter, toW("ウルティマ オンラインへようこそ！") },
		[1] = { L"18:52:36", sysFilter, toW("古いアカウントのオークション通知") },
		[2] = { L"20:49:47", sysFilter, toW("ウルティマ オンラインへようこそ！") },
		[3] = { L"20:49:49", sysFilter, toW("あなたのオークションが終了しました。") },
	}
	local freshCur = MC.ResolveInitialChatCursor(4, function(i)
		local row = mockFreshLogin[i]
		return row[1], row[2], row[3]
	end, {}, nowLateSec)
	Check(freshCur == 3, "BUG544_FreshLoginBannerWithin15s_CapturesPostLogin")

	local mockMidnight = {
		[0] = { L"23:59:55", sysFilter, toW("ウルティマ オンラインへようこそ！") },
		[1] = { L"23:59:58", sysFilter, toW("あなたのオークションが終了しました。") },
	}
	local midnightCur = MC.ResolveInitialChatCursor(2, function(i)
		local row = mockMidnight[i]
		return row[1], row[2], row[3]
	end, {}, 3) -- 00:00:03 (8s after 23:59:55)
	Check(midnightCur == 1, "BUG544_MidnightWrapLoginBanner_Within15sAccepted")

	-- 18. BUG-544: Auction cooldown/edit errors & [EquipCopy] excluded + purged on load while real auction/vendor sales stay captured
	local nCooldown = "新たにオークションを開催できるようになるまで、 51 秒待つ必要があります。"
	local nEditErr  = "オークション開催中にそれを変更することはできません。"
	local nEquipJp  = "[装備コピー] 『オークション金庫』のプロパティ (2行 / Type:39961) をクリップボードにコピーしました。"
	local nEquipEn  = "[EquipCopy] Copied 'Auction Safe' properties to clipboard."
	local nRealEnd  = "あなたのオークションが終了しました。"
	local nRealWon  = "出品していたアイテムが落札されました。"
	local nRealVen  = "ベンダー売上: 250,000 gp が口座に振り込まれました。"
	Check(MC.ClassifyChatEntry(sysFilter, nCooldown) == nil
		and MC.ClassifyChatEntry(sysFilter, nEditErr) == nil
		and MC.ClassifyChatEntry(sysFilter, nEquipJp) == nil
		and MC.ClassifyChatEntry(sysFilter, nEquipEn) == nil, "BUG544_AuctionNoiseAndEquipCopy_Excluded")
	Check(MC.IsExcludedVendorMapNotice(nCooldown) == true
		and MC.IsExcludedVendorMapNotice(nEditErr) == true
		and MC.IsInternalArtemisNotice(nEquipJp) == true
		and MC.IsInternalArtemisNotice(nEquipEn) == true, "BUG544_NoisePurgedOnLoad")
	Check(MC.ClassifyChatEntry(sysFilter, nRealEnd) == "auction"
		and MC.ClassifyChatEntry(sysFilter, nRealWon) == "auction"
		and MC.ClassifyChatEntry(sysFilter, nRealVen) == "auction", "BUG544_RealAuctionAndVendor_StillCaptured")

	-- 19. BUG-626: string.find SplitByPipe persistence round-trip (no string.gmatch), OnGumpClosed preserves AUCTION_GUMP,
	--     100-entry ring buffer cap, and MC.DeleteEntry single-item deletion
	MC.ClearAll()
	local uhGump = {
		windowName = "MockPlayerMsg_Unhallowed",
		Labels = {
			[1] = { text = "1 メッセージ" },
			[2] = { text = "あなたが出品したUnhallowed Dragonのオークションは0プラチナと690000000ゴールドで終了しました。" },
			[3] = { text = "このメッセージは0日と23時間59分後に消滅します。" },
			[4] = { text = "今すぐ削除" },
		},
	}
	Check(MC.OnOtherGumpArrived(991626, uhGump) == true and #MC.Entries == 1, "BUG626_AuctionGump_Captured")
	-- Original gump closed / deleted => archived AUCTION_GUMP copy MUST remain!
	MC.OnGumpClosed(991626, "MockPlayerMsg_Unhallowed")
	Check(#MC.Entries == 1 and MC.Entries[1].subKind == "AUCTION_GUMP", "BUG626_OnGumpClosed_PreservesArchivedCopy")

	-- Round-trip BuildPersistLines -> ParsePersistLines (pure string.find, zero string.gmatch)
	local pLines = MC.BuildPersistLines()
	local restored, rawCnt, purgedFlag = MC.ParsePersistLines(pLines)
	Check(rawCnt == 1 and #restored == 1 and not purgedFlag
		and restored[1].subKind == "AUCTION_GUMP"
		and string.find(restored[1].text, "Unhallowed Dragon", 1, true) ~= nil
		and string.find(restored[1].text, "690000000", 1, true) ~= nil, "BUG626_ParsePersistLines_RestoresWithoutGmatch")

	-- 100-entry ring buffer cap: push 105 distinct entries => keeps latest 100 (evicts oldest 5)
	MC.ClearAll()
	for i = 1, 105 do
		MC.PushMessage("auction", "AUCTION_GUMP", string.format("オークション落札記録 #%03d (1,000,000 gp)", i), string.format("19:00:%02d", i % 60), false, false)
	end
	Check(#MC.Entries == 100
		and string.find(MC.Entries[1].text, "#006", 1, true) ~= nil
		and string.find(MC.Entries[100].text, "#105", 1, true) ~= nil, "BUG626_MaxEntries100_KeepsLatest100")

	-- Single-item deletion: DeleteEntry removes ONLY the specified entry, leaving 99 intact
	local delTargetId = MC.Entries[50].id
	local delTargetText = MC.Entries[50].text
	MC.SelectedEntryId = delTargetId
	Check(MC.DeleteEntry(delTargetId) == true and #MC.Entries == 99 and MC.SelectedEntryId ~= delTargetId, "BUG626_DeleteEntry_RemovesOnlyOne")
	local stillFound = false
	for i = 1, #MC.Entries do
		if MC.Entries[i].id == delTargetId or MC.Entries[i].text == delTargetText then
			stillFound = true
			break
		end
	end
	Check(not stillFound, "BUG626_DeleteEntry_TargetTrulyGone")

	-- Restore state cleanly
	MC.Entries           = origEntries
	MC._SeenSigs         = origSigs
	MC._SeenOrder        = origOrder
	MC._ProcessedGumpSig = origProcSig
	MC._WinToGumpSigs    = origWinSigs
	MC._NextId           = origNextId
	MC.SelectedEntryId   = origSelId
	MC.SaveEntriesToDisk = origSave
	MC.SaveChatCursorSig = origSaveCur
	MC._LastChatCount    = origLastCnt
	MC._LastTailSig      = origLastTail
	MC.CaptureGM         = origCapGM
	MC.CaptureAuction    = origCapAuc
	MC.NotifyControlBar()

	local msg = string.format("[MessageConsole SelfTest] PASS=%d FAIL=%d%s", passCnt, failCnt, (failCnt > 0) and (" (" .. table.concat(fails, ", ") .. ")") or "")
	if Debug and Debug.Print then Debug.Print(msg) end
	if Artemis and Artemis.Log then pcall(Artemis.Log, msg) end
	return failCnt == 0, passCnt, failCnt, fails
end
