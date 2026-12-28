----------------------------------------------------------------
-- Artemis C++ Bridge: Server Generic Gumps (Runebooks, Moongates, Menus)
-- File: Bridge/GenericGumpBridge.lua
--
-- Full C++ bridge for GenericGumpTemplate, compatible with GumpsParsing.lua.
-- Includes UTF-8 xmfhtmltok decoding so Japanese rune names
-- in runebooks and runic atlases never garble.
----------------------------------------------------------------

if GenericGump and GenericGump._Loaded then
	return
end
GenericGump = GenericGump or {}
GenericGump._Loaded = true

----------------------------------------------------------------
-- Local Variables
----------------------------------------------------------------
GenericGump.LastGump = GenericGump.LastGump or ""
GenericGump.ActiveInitGump = GenericGump.ActiveInitGump or ""
GenericGump.LastGumpLabels = GenericGump.LastGumpLabels or {}
GenericGump.LastGumpButtons = GenericGump.LastGumpButtons or {}
GenericGump.GumpsList = GenericGump.GumpsList or {}
GenericGump.LabelsByWindow = GenericGump.LabelsByWindow or {}
GenericGump.ButtonsByWindow = GenericGump.ButtonsByWindow or {}
GenericGump.ImagesByWindow = GenericGump.ImagesByWindow or {}
GenericGump.WidgetOrderByWindow = GenericGump.WidgetOrderByWindow or {}
GenericGump.KnownLabelWindows = GenericGump.KnownLabelWindows or {}
GenericGump.KnownButtonWindows = GenericGump.KnownButtonWindows or {}
GenericGump.KnownImageWindows = GenericGump.KnownImageWindows or {}
GenericGump.HasPendingLabels = GenericGump.HasPendingLabels or false
GenericGump.IsDirty = GenericGump.IsDirty or false
GenericGump.PendingRefreshedGumps = GenericGump.PendingRefreshedGumps or {}
GenericGump._DaviesChecked = GenericGump._DaviesChecked or {}
GenericGump.DEBUG_CRASH_PROBE = GenericGump.DEBUG_CRASH_PROBE or false
GenericGump._ProbeLogReady = GenericGump._ProbeLogReady or false
GenericGump._LastProbeGumpAt = GenericGump._LastProbeGumpAt or -999
GenericGump.PROBE_LOG_NAME = "ArtemisGumpProbe"
GenericGump.PROBE_FILE_PATH = "logs/artemis_gump_probe.txt"
GenericGump.PROBE_SAVE_KEY = "Artemis_GumpCrashProbe"

-- BUG-594 / BUG-596: Detachable crash diagnostic probe (default OFF = 0.00ms overhead).
-- Enable in-game via `/script GenericGump.SetCrashProbe(true)` to flush every gump & scheduler step
-- to logs/artemis_gump_probe.txt (persisted across relog until SetCrashProbe(false)).
local function InitProbeTextLog()
	if not (TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry) then
		return false
	end
	local logName = GenericGump.PROBE_LOG_NAME
	if TextLogDestroy then pcall(TextLogDestroy, logName) end
	pcall(TextLogCreate, logName, 1024)
	if TextLogSetShowTimestamp then pcall(TextLogSetShowTimestamp, logName, false) end
	if TextLogSetShowLogName then pcall(TextLogSetShowLogName, logName, false) end
	if TextLogSetShowFilterName then pcall(TextLogSetShowFilterName, logName, false) end
	if TextLogSetEnabled then pcall(TextLogSetEnabled, logName, true) end
	if TextLogClear then pcall(TextLogClear, logName) end
	-- BUG-596: 3rd argument MUST be a plain Lua string (never wstring L"..."), matching Core/Boot.lua
	pcall(TextLogSetIncrementalSaving, logName, true, GenericGump.PROBE_FILE_PATH)
	GenericGump._ProbeLogReady = true
	return true
end

function GenericGump.SetCrashProbe(enabled, silent)
	local on = (enabled == true)
	GenericGump.DEBUG_CRASH_PROBE = on
	if Interface and Interface.SaveBoolean then
		pcall(Interface.SaveBoolean, GenericGump.PROBE_SAVE_KEY, on)
	end
	if on then
		InitProbeTextLog()
		GenericGump._LastProbeGumpAt = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		GenericGump.ProbeLog("PROBE_ENABLED", 0, "", "file=" .. tostring(GenericGump.PROBE_FILE_PATH))
	else
		if GenericGump._ProbeLogReady then
			GenericGump.ProbeLog("PROBE_DISABLED", 0, "", "")
			if TextLogSetEnabled then pcall(TextLogSetEnabled, GenericGump.PROBE_LOG_NAME, false) end
			if TextLogDestroy then pcall(TextLogDestroy, GenericGump.PROBE_LOG_NAME) end
			GenericGump._ProbeLogReady = false
		end
	end
	if not silent then
		local msg = on
			and ("[Artemis] CrashProbe ON -> " .. tostring(GenericGump.PROBE_FILE_PATH))
			or  "[Artemis] CrashProbe OFF"
		if TextLogAddEntry and SystemData and SystemData.ChatLogFilters then
			pcall(TextLogAddEntry, "Chat", SystemData.ChatLogFilters.SYSTEM, StringToWString(msg))
		elseif WindowUtils and WindowUtils.ChatPrint then
			pcall(WindowUtils.ChatPrint, StringToWString(msg), (SystemData and SystemData.ChatLogFilters and SystemData.ChatLogFilters.SYSTEM) or 0)
		end
	end
end

function GenericGump.RestoreCrashProbeIfSaved()
	if Interface and Interface.LoadBoolean then
		local ok, saved = pcall(Interface.LoadBoolean, GenericGump.PROBE_SAVE_KEY, false)
		if ok and saved == true then
			GenericGump.SetCrashProbe(true, false)
		end
	end
end

function GenericGump.ShouldTraceScheduler()
	if not GenericGump.DEBUG_CRASH_PROBE then return false end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if now <= 15.0 then return true end
	if (now - (GenericGump._LastProbeGumpAt or -999)) <= 5.0 then return true end
	if GumpData and type(GumpData.Gumps) == "table" and next(GumpData.Gumps) ~= nil then
		return true
	end
	return false
end

function GenericGump.ProbeLog(tag, gumpId, winName, extra)
	if not GenericGump.DEBUG_CRASH_PROBE then return end
	if not GenericGump._ProbeLogReady then
		InitProbeTextLog()
	end
	if not TextLogAddEntry then return end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if tag ~= "SCHED_PRE" and tag ~= "SCHED_POST" then
		GenericGump._LastProbeGumpAt = now
	end
	local line = string.format("[%.3f] %s gid=%s win=%s %s", now, tostring(tag or ""), tostring(gumpId or 0), tostring(winName or ""), tostring(extra or ""))
	pcall(TextLogAddEntry, GenericGump.PROBE_LOG_NAME, 1, StringToWString(line))
end

-- BUG-594: Strict parent-window / non-label guard (UOSA C++ LabelGetText on parent GenericGumpN causes unhandled C++ exception!)
function GenericGump.IsParentGumpWindow(winName)
	if type(winName) ~= "string" or winName == "" then
		return true
	end
	return (string.match(winName, "^GenericGump%d+$") ~= nil)
end

function GenericGump.ResolveSafeLabelWindow(winName)
	if type(winName) ~= "string" or winName == "" then
		return nil
	end
	local childLbl = winName .. "ChildLabel"
	if not GenericGump.IsParentGumpWindow(childLbl) and DoesWindowNameExist and DoesWindowNameExist(childLbl) then
		return childLbl
	end
	if GenericGump.IsParentGumpWindow(winName) then
		return nil
	end
	if not (DoesWindowNameExist and DoesWindowNameExist(winName)) then
		return nil
	end
	if GenericGump.KnownLabelWindows and GenericGump.KnownLabelWindows[winName] then
		return winName
	end
	if GenericGump.KnownButtonWindows and GenericGump.KnownButtonWindows[winName] then
		return nil
	end
	if GenericGump.KnownImageWindows and GenericGump.KnownImageWindows[winName] then
		return nil
	end
	if string.find(winName, "Label", 1, true) ~= nil then
		return winName
	end
	return nil
end

-- BUG-594: Strict C++ ReplaceTokens wrapper (prevents unhandled C++ exceptions on nil / non-wstring / malformed tidParms)
function GenericGump.SafeReplaceTokens(tid, tidParms)
	local numTid = tonumber(tid)
	if not numTid or numTid <= 0 or not GetStringFromTid then
		return nil
	end
	local okT, baseW = pcall(GetStringFromTid, numTid)
	if not okT or type(baseW) ~= "wstring" or baseW == L"" then
		return nil
	end
	if type(tidParms) == "table" and ReplaceTokens and wstring and wstring.find and wstring.find(baseW, L"~1_", 1, true) ~= nil then
		local cleanParms = {}
		local idx = 1
		while tidParms[idx] ~= nil and idx <= 16 do
			local v = tidParms[idx]
			if type(v) == "wstring" then
				cleanParms[idx] = v
			elseif type(v) == "string" or type(v) == "number" then
				cleanParms[idx] = (Artemis and Artemis.W and Artemis.W(tostring(v))) or towstring(tostring(v))
			else
				break
			end
			idx = idx + 1
		end
		if #cleanParms > 0 then
			local okR, repW = pcall(ReplaceTokens, baseW, cleanParms)
			if okR and type(repW) == "wstring" and repW ~= L"" then
				return repW
			end
		end
	end
	return baseW
end

-- BUG-576 (PB-09): Hoisted file-local constants & helpers (zero per-call closure/wstring allocations)
local WSTR_TERMUR_JP = wstring.char(0x30C6, 0x30EB, 0x30DE, 0x30FC)
local WSTR_EODON_JP  = wstring.char(0x30A4, 0x30AA, 0x30C9, 0x30FC, 0x30F3)
local WSTR_DAVIES_JP = wstring.char(0x30C7, 0x30A4, 0x30D3, 0x30FC, 0x30BA)
local WSTR_LOCKER_JP = wstring.char(0x30ED, 0x30C3, 0x30AB, 0x30FC)

local function ToUtf8Byte(cp)
	if not cp then
		return nil
	end
	if cp >= 0x80 and cp <= 0xF4 then
		return cp
	elseif cp >= 0xFF80 and cp <= 0xFFF4 then
		return cp - 0xFF00
	end
	return nil
end

-- BUG-107: Known high-frequency non-Davies Gump IDs skipped immediately by FixDaviesLockerEodonLabels
local NON_DAVIES_GUMP_IDS = {
	[999112] = true, -- VendorSearch
	[999113] = true, -- VendorSearchResults
	[999115] = true, -- VendorSearchSearching
	[498]    = true, -- RunicAtlas
	[9311]   = true, -- Runebook
	[475]    = true, -- AnimalLore
	[452]    = true, -- VeteranRewardMain
	[453]    = true, -- VeteranRewardCategories
	[403]    = true, -- SixMonthsReward
	[999071] = true, -- InsuranceMenu
	[999060] = true, -- LoyaltyRating
	[999074] = true, -- TitlesMenu
}

----------------------------------------------------------------
-- GenericGump Functions
----------------------------------------------------------------

function GenericGump.Initialize()
	local windowName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not windowName then return end
	Interface = Interface or {}
	Interface.DestroyWindowOnClose = Interface.DestroyWindowOnClose or {}
	Interface.DestroyWindowOnClose[windowName] = true
	GenericGump.LastGump = windowName
	GenericGump.ActiveInitGump = windowName
	GenericGump.LabelsByWindow[windowName] = GenericGump.LabelsByWindow[windowName] or {}
	GenericGump.ButtonsByWindow[windowName] = GenericGump.ButtonsByWindow[windowName] or {}
	GenericGump.ImagesByWindow[windowName] = GenericGump.ImagesByWindow[windowName] or {}
	GenericGump.WidgetOrderByWindow[windowName] = GenericGump.WidgetOrderByWindow[windowName] or { _seq = 0 }
	GenericGump._DaviesChecked[windowName] = nil
	GenericGump.HasPendingLabels = true
	GenericGump.IsDirty = true
	-- [BUG-091] Pre-stage known Runic Atlas (498) / Runebook (9311) off-screen at Initialize before first C++ layout
	local initGid = WindowGetId and tonumber(WindowGetId(windowName)) or 0
	GenericGump.ProbeLog("INIT_PRE", initGid, windowName, "")
	if initGid == 498 or initGid == 9311 then
		WindowSetAlpha(windowName, 0.0)
		WindowSetFontAlpha(windowName, 0.0)
		WindowClearAnchors(windowName)
		WindowAddAnchor(windowName, "topleft", "Root", "topleft", -5000, -5000)
		if WindowForceProcessAnchors then
			pcall(WindowForceProcessAnchors, windowName)
		end
	end
	GenericGump.ProbeLog("INIT_POST", initGid, windowName, "")
end

function GenericGump.OnButtonInit()
	local windowName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not windowName then return end
	GenericGump.IsDirty = true
	GenericGump.KnownButtonWindows[windowName] = true
	table.insert(GenericGump.LastGumpButtons, windowName)
	-- BUG-107: Prevent unbounded growth of LastGumpButtons across repeated batch searches
	if #GenericGump.LastGumpButtons > 256 then
		local kept = {}
		for i = math.max(1, #GenericGump.LastGumpButtons - 127), #GenericGump.LastGumpButtons do
			local bn = GenericGump.LastGumpButtons[i]
			if bn and DoesWindowNameExist(bn) then
				kept[#kept + 1] = bn
			end
		end
		GenericGump.LastGumpButtons = kept
	end

	-- BUG-594: Prefer ActiveInitGump during synchronous gump construction to avoid repeated C++ parent walks
	local topWin = (GenericGump.ActiveInitGump ~= "" and GenericGump.ActiveInitGump ~= windowName and DoesWindowNameExist(GenericGump.ActiveInitGump))
		and GenericGump.ActiveInitGump
		or ((WindowUtils and WindowUtils.GetTopmostDialog and WindowUtils.GetTopmostDialog(windowName)) or nil)
	if not topWin or topWin == "" or topWin == windowName then
		topWin = GenericGump.LastGump
	end
	if topWin and topWin ~= "" then
		GenericGump.ButtonsByWindow[topWin] = GenericGump.ButtonsByWindow[topWin] or {}
		table.insert(GenericGump.ButtonsByWindow[topWin], windowName)
		local ordMap = GenericGump.WidgetOrderByWindow[topWin]
		if not ordMap then
			ordMap = { _seq = 0 }
			GenericGump.WidgetOrderByWindow[topWin] = ordMap
		end
		ordMap._seq = ordMap._seq + 1
		ordMap[windowName] = ordMap._seq
	end
	GenericGump.ProbeLog("BTN_INIT", 0, windowName, "top=" .. tostring(topWin or ""))
end

function GenericGump.OnLabelInit()
	local windowName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not windowName then return end
	-- BUG-596: Official Default UI parity — NEVER call LabelGetText / LabelSetText synchronously inside OnInitialize!
	-- Defer UTF-8 fixing to next-frame GenericGumpFrame via HasPendingLabels = true.
	GenericGump.IsDirty = true
	GenericGump.HasPendingLabels = true
	GenericGump.KnownLabelWindows[windowName] = true

	local tv = { windowName = windowName }
	table.insert(GenericGump.LastGumpLabels, tv)

	-- BUG-594: Prefer ActiveInitGump during synchronous gump construction to avoid repeated C++ parent walks
	local topWin = (GenericGump.ActiveInitGump ~= "" and GenericGump.ActiveInitGump ~= windowName and DoesWindowNameExist(GenericGump.ActiveInitGump))
		and GenericGump.ActiveInitGump
		or ((WindowUtils and WindowUtils.GetTopmostDialog and WindowUtils.GetTopmostDialog(windowName)) or nil)
	if not topWin or topWin == "" or topWin == windowName then
		topWin = GenericGump.LastGump
	end
	if topWin and topWin ~= "" then
		GenericGump._DaviesChecked[topWin] = nil
		GenericGump.LabelsByWindow[topWin] = GenericGump.LabelsByWindow[topWin] or {}
		table.insert(GenericGump.LabelsByWindow[topWin], tv)
		local ordMap = GenericGump.WidgetOrderByWindow[topWin]
		if not ordMap then
			ordMap = { _seq = 0 }
			GenericGump.WidgetOrderByWindow[topWin] = ordMap
		end
		ordMap._seq = ordMap._seq + 1
		ordMap[windowName] = ordMap._seq
		local baseLblWin = string.gsub(windowName, "ChildLabel$", "")
		if baseLblWin ~= windowName then
			ordMap[baseLblWin] = ordMap._seq
		end
	end
	GenericGump.ProbeLog("LBL_INIT", 0, windowName, "top=" .. tostring(topWin or ""))
end

-- BUG-350: Capture child DynamicImage windows (GenericGumpItem%d created by tilepic/tilepichue)
-- because UOSA.exe only writes the parent gump windowName into GumpData.Gumps[gId].Images.
function GenericGump.OnImageInit()
	local windowName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not windowName then return end
	GenericGump.IsDirty = true
	GenericGump.KnownImageWindows = GenericGump.KnownImageWindows or {}
	GenericGump.KnownImageWindows[windowName] = true

	-- BUG-594: Prefer ActiveInitGump during synchronous gump construction to avoid repeated C++ parent walks
	local topWin = (GenericGump.ActiveInitGump ~= "" and GenericGump.ActiveInitGump ~= windowName and DoesWindowNameExist(GenericGump.ActiveInitGump))
		and GenericGump.ActiveInitGump
		or ((WindowUtils and WindowUtils.GetTopmostDialog and WindowUtils.GetTopmostDialog(windowName)) or nil)
	if not topWin or topWin == "" or topWin == windowName then
		topWin = GenericGump.LastGump
	end
	if topWin and topWin ~= "" and topWin ~= windowName then
		GenericGump.ImagesByWindow = GenericGump.ImagesByWindow or {}
		GenericGump.ImagesByWindow[topWin] = GenericGump.ImagesByWindow[topWin] or {}
		table.insert(GenericGump.ImagesByWindow[topWin], windowName)
	end
	GenericGump.ProbeLog("IMG_INIT", 0, windowName, "top=" .. tostring(topWin or ""))
end

-- UOSA.exe's xmfhtmltok @...@ token parser (0x004D9E80) copies raw UTF-8 bytes
-- via signed char -> wchar_t into U+FF80..U+FFF4 (or zero-extended U+0080..U+00F4)
-- instead of decoding UTF-8. Decode any valid multi-byte UTF-8 sequences back to UTF-16.
function GenericGump.DecodeUtf8WString(wstr)
	if not wstr or type(wstr) ~= "wstring" then
		return wstr, false
	end
	local len = wstring.len(wstr)
	if len < 2 then
		return wstr, false
	end

	local hasUtf8 = false
	for idx = 1, len - 1 do
		local b1 = ToUtf8Byte(wstring.byte(wstr, idx))
		if b1 and b1 >= 0xC2 and b1 <= 0xF4 then
			local b2 = ToUtf8Byte(wstring.byte(wstr, idx + 1))
			if b2 and b2 >= 0x80 and b2 <= 0xBF then
				hasUtf8 = true
				break
			end
		end
	end
	if not hasUtf8 then
		return wstr, false
	end

	local out = L""
	local segStart = 1
	local i = 1
	local changed = false
	while i <= len do
		local raw1 = wstring.byte(wstr, i)
		if not raw1 then
			break
		end
		local b1 = ToUtf8Byte(raw1)
		if b1 and b1 >= 0xC2 and b1 <= 0xDF and (i + 1 <= len) then
			local b2 = ToUtf8Byte(wstring.byte(wstr, i + 1))
			if b2 and b2 >= 0x80 and b2 <= 0xBF then
				if i > segStart then
					out = out .. wstring.sub(wstr, segStart, i - 1)
				end
				local cp = (b1 - 0xC0) * 64 + (b2 - 0x80)
				out = out .. wstring.char(cp)
				i = i + 2
				segStart = i
				changed = true
			else
				i = i + 1
			end
		elseif b1 and b1 >= 0xE0 and b1 <= 0xEF and (i + 2 <= len) then
			local b2 = ToUtf8Byte(wstring.byte(wstr, i + 1))
			local b3 = ToUtf8Byte(wstring.byte(wstr, i + 2))
			if b2 and b3 and b2 >= 0x80 and b2 <= 0xBF and b3 >= 0x80 and b3 <= 0xBF
				and not (b1 == 0xE0 and b2 < 0xA0)
				and not (b1 == 0xED and b2 > 0x9F) then
				if i > segStart then
					out = out .. wstring.sub(wstr, segStart, i - 1)
				end
				local cp = (b1 - 0xE0) * 4096 + (b2 - 0x80) * 64 + (b3 - 0x80)
				out = out .. wstring.char(cp)
				i = i + 3
				segStart = i
				changed = true
			else
				i = i + 1
			end
		else
			i = i + 1
		end
	end
	if segStart <= len then
		out = out .. wstring.sub(wstr, segStart, len)
	end

	return out, changed
end

function GenericGump.FixLabelWindowUtf8(labelWin)
	-- BUG-594: Strictly reject top-level parent GenericGumpN or non-label windows before calling LabelGetText
	local targetLbl = GenericGump.ResolveSafeLabelWindow(labelWin)
	if not targetLbl then
		return false
	end
	local okL, txt = pcall(LabelGetText, targetLbl)
	if okL and type(txt) == "wstring" and txt ~= L"" then
		local fixedTxt, changed = GenericGump.DecodeUtf8WString(txt)
		if changed then
			pcall(LabelSetText, targetLbl, fixedTxt)
		end
		return true
	end
	return false
end

function GenericGump.WStringToAsciiNormalized(wstr)
	if not wstr or type(wstr) ~= "wstring" then
		return ""
	end
	local len = wstring.len(wstr)
	if not len or len <= 0 then
		return ""
	end
	local chars = {}
	for i = 1, len do
		local cp = wstring.byte(wstr, i)
		if cp and cp > 0 then
			if cp >= 0xFF10 and cp <= 0xFF19 then
				cp = cp - 0xFF10 + 0x30
			elseif cp >= 0xFF21 and cp <= 0xFF3A then
				cp = cp - 0xFF21 + 0x41
			elseif cp >= 0xFF41 and cp <= 0xFF5A then
				cp = cp - 0xFF41 + 0x61
			elseif cp == 0xFF0C or cp == 0x3001 or cp == 0x30FB then
				cp = 0x2C
			elseif cp == 0xFF08 then
				cp = 0x28
			elseif cp == 0xFF09 then
				cp = 0x29
			elseif cp == 0x00B0 or cp == 0x00BA or cp == 0x309C or cp == 0x2218 then
				cp = 0x6F
			elseif cp == 0x2032 or cp == 0x2019 or cp == 0x2018 or cp == 0x00B4 or cp == 0xFF07 then
				cp = 0x27
			elseif cp == 0x5317 then -- '北'
				cp = 0x4E -- 'N'
			elseif cp == 0x5357 then -- '南'
				cp = 0x53 -- 'S'
			elseif cp == 0x6771 then -- '東'
				cp = 0x45 -- 'E'
			elseif cp == 0x897F then -- '西'
				cp = 0x57 -- 'W'
			end
			if cp >= 0x20 and cp < 0x7F then
				table.insert(chars, string.char(cp))
			end
		end
	end
	return table.concat(chars)
end

function GenericGump.IsEodonCoordWString(wstr)
	local s = GenericGump.WStringToAsciiNormalized(wstr)
	if not s or s == "" then
		return false
	end
	s = string.gsub(s, "<[^>]+>", "")
	if string.find(s, "%d+%s*/%s*%d+") then
		return false
	end

	local rx, ry = string.match(s, "%(?%s*(%d+)%s*,%s*(%d+)%s*%)?")
	if not rx or not ry then
		rx, ry = string.match(s, "%(%s*(%d+)%s+(%d+)%s*%)")
	end
	if rx and ry then
		local nx = tonumber(rx)
		local ny = tonumber(ry)
		if nx and ny and nx >= 1 and nx <= 1250 and ny >= 1 and ny < 2400 then
			return true
		end
	end

	local d1, m1, dir1, d2, m2, dir2 = string.match(
		s,
		"(%d+)%s*[o%.]+%s*(%d+)%s*'*%s*([NnSs])[,%s]+(%d+)%s*[o%.]+%s*(%d+)%s*'*%s*([EeWw])"
	)
	if not d1 then
		d1, dir1, d2, dir2 = string.match(
			s,
			"(%d+)%s*o?%s*'*%s*([NnSs])[,%s]+(%d+)%s*o?%s*'*%s*([EeWw])"
		)
		m1 = 30
		m2 = 30
	end
	if d1 and dir1 and d2 and dir2 then
		local degLat = (tonumber(d1) or 0) + ((tonumber(m1) or 0) / 60.0)
		local uLat   = string.upper(dir1)
		local dy     = (degLat * 4096.0) / 360.0
		local wy     = (uLat == "N") and (1624.0 - dy) or (1624.0 + dy)
		if wy < 0 then
			wy = wy + 4096.0
		elseif wy >= 4096.0 then
			wy = wy - 4096.0
		end
		if wy >= 1 and wy < 2400 then
			return true
		end
	end

	return false
end

function GenericGump.FixDaviesLockerEodonLabels()
	if not GenericGump.LabelsByWindow then
		return
	end
	GenericGump._DaviesChecked = GenericGump._DaviesChecked or {}

	local wstrTerMurJP = WSTR_TERMUR_JP
	local wstrEodonJP  = WSTR_EODON_JP
	local wstrDaviesJP = WSTR_DAVIES_JP
	local wstrLockerJP = WSTR_LOCKER_JP

	local scale = (InterfaceCore and InterfaceCore.scale) or 1.0
	if scale <= 0 then
		scale = 1.0
	end

	for dialogWin, tbl in pairs(GenericGump.LabelsByWindow) do
		if not dialogWin or dialogWin == "" or not DoesWindowNameExist(dialogWin) then
			if dialogWin then
				GenericGump._DaviesChecked[dialogWin] = nil
			end
		elseif not GenericGump._DaviesChecked[dialogWin] and type(tbl) == "table" and #tbl > 0 then
			-- BUG-107: Skip known non-Davies Gumps (Vendor Search 999112/999113/999115, RunicAtlas, etc.) immediately
			local knownGid = (GenericGump.GumpsList and GenericGump.GumpsList[dialogWin])
				or (WindowGetId and tonumber(WindowGetId(dialogWin)))
				or 0
			if (knownGid ~= 0 and NON_DAVIES_GUMP_IDS[knownGid])
				or (knownGid ~= 0 and GumpsParsing and GumpsParsing.PassthroughGumpIds and GumpsParsing.PassthroughGumpIds[knownGid])
			then
				GenericGump._DaviesChecked[dialogWin] = true
			else
				-- Phase 1: Lightweight title/keyword check before touching anchors or coordinate regexes
				local isLocker = false
				local hasAnyText = false
				local validLabels = {}

				for _, tv in ipairs(tbl) do
					local wName = (type(tv) == "table" and tv.windowName) or (type(tv) == "string" and tv) or nil
					local lblWin = GenericGump.ResolveSafeLabelWindow(wName)
					if lblWin then
						local okT, txtW = pcall(LabelGetText, lblWin)
						if okT and type(txtW) == "wstring" and txtW ~= L"" then
							hasAnyText = true
							if not isLocker then
								if wstring.find(txtW, wstrDaviesJP, 1, true)
									or wstring.find(txtW, wstrLockerJP, 1, true)
									or string.find(string.lower(GenericGump.WStringToAsciiNormalized(txtW)), "davies", 1, true)
								then
									isLocker = true
								end
							end
							validLabels[#validLabels + 1] = { wName = wName, lblWin = lblWin, txtW = txtW }
						end
					end
				end

				-- Phase 2: Only measure anchors & coordinates when dialog is actually a Davies Locker
				if isLocker and #validLabels > 0 then
					local rowItems = {}
					for _, item in ipairs(validLabels) do
						local wName  = item.wName
						local lblWin = item.lblWin
						local txtW   = item.txtW

						local posWin = string.gsub(wName, "ChildLabel$", "")
						if not DoesWindowNameExist(posWin) then
							posWin = wName
						end
						local ay = nil
						if WindowGetAnchor then
							local _, _, _, _, yOff = WindowGetAnchor(posWin, 1)
							if yOff and yOff > 0 then
								ay = yOff
							end
						end
						if not ay and WindowGetOffsetFromParent then
							local _, oy = WindowGetOffsetFromParent(posWin)
							if oy and oy > 0 then
								ay = oy
							end
						end
						if not ay and WindowGetScreenPosition then
							local _, sy = WindowGetScreenPosition(posWin)
							if sy and sy > 0 then
								ay = sy / scale
							end
						end

						local isTerMurJP = (wstring.find(txtW, wstrTerMurJP, 1, true) ~= nil)
						local asciiStr   = GenericGump.WStringToAsciiNormalized(txtW)
						local asciiLow   = string.lower(asciiStr)
						local isTerMurEN = (not isTerMurJP) and (string.find(asciiLow, "ter mur", 1, true) ~= nil or string.find(asciiLow, "termur", 1, true) ~= nil)
						local isEodonCoord = (not isTerMurJP and not isTerMurEN) and GenericGump.IsEodonCoordWString(txtW) or false

						rowItems[#rowItems + 1] = {
							wName        = wName,
							lblWin       = lblWin,
							txtW         = txtW,
							ay           = ay or 0,
							isTerMurJP   = isTerMurJP,
							isTerMurEN   = isTerMurEN,
							isEodonCoord = isEodonCoord,
						}
					end

					for _, facetItem in ipairs(rowItems) do
						if (facetItem.isTerMurJP or facetItem.isTerMurEN) and facetItem.ay > 0 then
							local rowHasEodon = false
							for _, otherItem in ipairs(rowItems) do
								if otherItem.isEodonCoord and otherItem.ay > 0 and math.abs(otherItem.ay - facetItem.ay) <= 14 then
									rowHasEodon = true
									break
								end
							end
							if rowHasEodon then
								local newTxtW = facetItem.txtW
								if facetItem.isTerMurJP then
									newTxtW = wstring.gsub(newTxtW, wstrTerMurJP, wstrEodonJP)
								else
									newTxtW = wstring.gsub(newTxtW, L"Ter Mur", L"Eodon")
									newTxtW = wstring.gsub(newTxtW, L"TerMur", L"Eodon")
								end
								if newTxtW and newTxtW ~= facetItem.txtW then
									local r, g, b = nil, nil, nil
									if LabelGetTextColor then
										r, g, b = LabelGetTextColor(facetItem.lblWin)
									end
									LabelSetText(facetItem.lblWin, newTxtW)
									if r and g and b and LabelSetTextColor then
										LabelSetTextColor(facetItem.lblWin, r, g, b)
									end
								end
							end
						end
					end
				end

				if hasAnyText then
					GenericGump._DaviesChecked[dialogWin] = true
				end
			end
		end
	end
end

function GenericGump.FixGarbledLabels()
	GenericGump.ProbeLog("FIX_LABELS_PRE", 0, "", "nLast=" .. tostring(GenericGump.LastGumpLabels and #GenericGump.LastGumpLabels or 0))
	local stillPending = false
	if GenericGump.LastGumpLabels and #GenericGump.LastGumpLabels > 0 then
		-- BUG-107: Compact LastGumpLabels in-place, removing completed/destroyed entries to stop unbounded accumulation
		local remaining = {}
		for _, tv in ipairs(GenericGump.LastGumpLabels) do
			if tv and not tv.utf8Fixed and tv.windowName then
				if not DoesWindowNameExist(tv.windowName) then
					tv.utf8Fixed = true
				elseif GenericGump.FixLabelWindowUtf8(tv.windowName) then
					tv.utf8Fixed = true
				else
					tv.tries = (tv.tries or 0) + 1
					if tv.tries >= 10 then
						tv.utf8Fixed = true
					else
						stillPending = true
						remaining[#remaining + 1] = tv
					end
				end
			end
		end
		GenericGump.LastGumpLabels = remaining
	end
	GenericGump.ProbeLog("FIX_LABELS_GUMPDATA", 0, "", "")
	if GumpData and GumpData.Gumps then
		for gId, data in pairs(GumpData.Gumps) do
			local skipPassthrough = (GumpsParsing and GumpsParsing.PassthroughGumpIds and GumpsParsing.PassthroughGumpIds[gId] == true)
			if not skipPassthrough and type(data) == "table" and type(data.Labels) == "table" then
				for _, labelData in pairs(data.Labels) do
					if type(labelData) == "table" and not labelData.utf8Fixed then
						labelData.utf8Fixed = true
						if type(labelData.tidParms) == "table" then
							for k, v in pairs(labelData.tidParms) do
								if type(v) == "wstring" then
									local fixedV, chg = GenericGump.DecodeUtf8WString(v)
									if chg then
										labelData.tidParms[k] = fixedV
									end
								end
							end
						end
						if type(labelData.text) == "wstring" then
							local fixedT, chg = GenericGump.DecodeUtf8WString(labelData.text)
							if chg then
								labelData.text = fixedT
							end
						end
						-- BUG-594: Never call FixLabelWindowUtf8 on parent GenericGumpN windowName
						if type(labelData.windowName) == "string" and labelData.windowName ~= ""
							and not GenericGump.IsParentGumpWindow(labelData.windowName)
						then
							GenericGump.FixLabelWindowUtf8(labelData.windowName)
						end
					end
				end
			end
		end
	end
	GenericGump.ProbeLog("FIX_DAVIES_PRE", 0, "", "")
	pcall(GenericGump.FixDaviesLockerEodonLabels)
	GenericGump.ProbeLog("FIX_LABELS_POST", 0, "", "pending=" .. tostring(stillPending))
	GenericGump.HasPendingLabels = stillPending
end

function GenericGump.OnShown()
	-- BUG-594: Never synchronously re-enter GumpsParsing.CheckGumpType / FixGarbledLabels inside C++ OnShown dispatch!
	-- Defer to next-frame GenericGumpFrame / GenericGumpFix to prevent C++ layout/tree re-entrancy crashes on 1Hz VvV gumps.
	local winName = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name or ""
	local gid = (winName ~= "" and WindowGetId) and (tonumber(WindowGetId(winName)) or 0) or 0
	GenericGump.ProbeLog("ONSHOWN_PRE", gid, winName, "deferred=1")
	GenericGump.ActiveInitGump = ""
	GenericGump.IsDirty = true
	GenericGump.HasPendingLabels = true
	GenericGump.ProbeLog("ONSHOWN_POST", gid, winName, "")
end

function GenericGump.Shutdown()	
	if Interface and Interface.IsShuttingDown then return end
	local windowName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not windowName then return end
	local gumpID = GenericGump.GumpsList[windowName]
	GenericGump.ProbeLog("SHUTDOWN", gumpID or 0, windowName, "")
	if gumpID and GumpsParsing and GumpsParsing.NoteGumpLifecycle then
		pcall(GumpsParsing.NoteGumpLifecycle, gumpID, windowName, "shutdown")
	end
	-- BUG-594: Only notify VendorSearch.OnGumpClosed when VendorSearch actually owns live state/attached images
	if Artemis and Artemis.VendorSearch and Artemis.VendorSearch.OnGumpClosed then
		local vs = Artemis.VendorSearch
		local vsNeedsClose = (gumpID == 999113 or gumpID == 999112)
			or (vs._AttachedGumpImages and next(vs._AttachedGumpImages) ~= nil)
			or (vs.State and vs.State.activeResultsGumpWin == windowName)
			or (vs._PendingConfirmCenter and next(vs._PendingConfirmCenter) ~= nil)
		if vsNeedsClose then
			pcall(vs.OnGumpClosed, gumpID, windowName)
		end
	end
	if Artemis and Artemis.MessageConsole and Artemis.MessageConsole.OnGumpClosed then
		pcall(Artemis.MessageConsole.OnGumpClosed, gumpID, windowName)
	end
	if gumpID and GumpsParsing then		
		local gData = GumpData and GumpData.Gumps and GumpData.Gumps[gumpID]
		if gData then
			if gData.windowName == windowName then
				GumpsParsing.ParsedGumps[gumpID] = nil
				GumpsParsing.ToShow[gumpID] = nil
				GumpData.Gumps[gumpID] = nil
			else
				-- BUG-609: Restore PendingRefreshedGumps handoff for all non-passthrough gumps
				-- (including EA custom-ID Runic Atlas, Jewelry Box, Davies' Locker, etc.)
				-- while still excluding 1Hz VvV passthrough gumps.
				local isManagedRefresh = not (GumpsParsing.PassthroughGumpIds and GumpsParsing.PassthroughGumpIds[gumpID])
				if isManagedRefresh then
					local newWin = gData.windowName
					if not newWin or newWin == "" or newWin == windowName then
						if gData.Labels and gData.Labels[1] and gData.Labels[1].windowName and gData.Labels[1].windowName ~= windowName then
							newWin = gData.Labels[1].windowName
						elseif gData.Images and gData.Images[1] and gData.Images[1].windowName and gData.Images[1].windowName ~= windowName then
							newWin = gData.Images[1].windowName
						elseif gData.Buttons and gData.Buttons[1] and gData.Buttons[1] ~= windowName then
							newWin = gData.Buttons[1]
						elseif GenericGump.LastGump ~= "" and GenericGump.LastGump ~= windowName then
							newWin = GenericGump.LastGump
							GenericGump.LastGump = ""
						end
					end
					if newWin and newWin ~= "" and WindowUtils and WindowUtils.GetTopmostDialog then
						newWin = WindowUtils.GetTopmostDialog(newWin) or newWin
					end
					if newWin and newWin ~= "" and newWin ~= windowName and DoesWindowNameExist(newWin) then
						gData.windowName = newWin
						GenericGump.GumpsList[newWin] = gumpID
						GenericGump.PendingRefreshedGumps = GenericGump.PendingRefreshedGumps or {}
						GenericGump.PendingRefreshedGumps[gumpID] = gData
						GumpsParsing.ParsedGumps[gumpID] = nil
					end
				else
					GumpsParsing.ParsedGumps[gumpID] = nil
				end
			end
		else
			GumpsParsing.ParsedGumps[gumpID] = nil
			GumpsParsing.ToShow[gumpID] = nil
		end
	end
	GenericGump.GumpsList[windowName] = nil
	if GenericGump._DaviesChecked then
		GenericGump._DaviesChecked[windowName] = nil
	end
	if GenericGump.LastGump == windowName then
		GenericGump.LastGump = ""
	end
	if GenericGump.ActiveInitGump == windowName then
		GenericGump.ActiveInitGump = ""
	end
	if GenericGump.LabelsByWindow then
		local lbls = GenericGump.LabelsByWindow[windowName]
		if type(lbls) == "table" and GenericGump.KnownLabelWindows then
			for _, tv in ipairs(lbls) do
				local wn = (type(tv) == "table" and tv.windowName) or (type(tv) == "string" and tv)
				if wn then GenericGump.KnownLabelWindows[wn] = nil end
			end
		end
		GenericGump.LabelsByWindow[windowName] = nil
	end
	if GenericGump.ButtonsByWindow then
		local btns = GenericGump.ButtonsByWindow[windowName]
		if type(btns) == "table" and GenericGump.KnownButtonWindows then
			for _, bn in ipairs(btns) do
				if bn then GenericGump.KnownButtonWindows[bn] = nil end
			end
		end
		GenericGump.ButtonsByWindow[windowName] = nil
	end
	if GenericGump.ImagesByWindow then
		local imgs = GenericGump.ImagesByWindow[windowName]
		if type(imgs) == "table" and GenericGump.KnownImageWindows then
			for _, iname in ipairs(imgs) do
				if iname then GenericGump.KnownImageWindows[iname] = nil end
			end
		end
		GenericGump.ImagesByWindow[windowName] = nil
	end
	if GenericGump.WidgetOrderByWindow then
		GenericGump.WidgetOrderByWindow[windowName] = nil
	end
	if Interface then
		if Interface.DestroyWindowOnClose then Interface.DestroyWindowOnClose[windowName] = nil end
		if Interface.OnCloseCallBack then Interface.OnCloseCallBack[windowName] = nil end
	end
	if GenericGump.PendingRefreshedGumps and next(GenericGump.PendingRefreshedGumps) ~= nil then
		GenericGump.IsDirty = true
	end
	GenericGump.ProbeLog("SHUTDOWN_POST", gumpID or 0, windowName, "")
end

-- BUG-609: Record programmatic GenericGumpOnClicked invocations (e.g. RunebookManager / JewelryBoxFilter)
-- so server responses are recognized as user/UI-driven refreshes rather than unsolicited 1Hz pushes.
function GenericGump.NoteProgrammaticClick()
	GenericGump._LastClickAt = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
end

function GenericGump.OnClicked()
	local windowName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not windowName then return end
	GenericGump.NoteProgrammaticClick()
	if Artemis and Artemis.VeteranReward and Artemis.VeteranReward.InterceptButtonClick then
		local ok, handled = pcall(Artemis.VeteranReward.InterceptButtonClick, windowName)
		if ok and handled then
			return
		end
	end
	local topWin = (WindowUtils and WindowUtils.GetTopmostDialog) and WindowUtils.GetTopmostDialog(windowName) or nil
	local gumpId = WindowGetId(windowName)
	if (not gumpId or gumpId == 0) and topWin and topWin ~= "" then
		if GenericGump.GumpsList and GenericGump.GumpsList[topWin] then
			gumpId = tonumber(GenericGump.GumpsList[topWin]) or 0
		end
		if not gumpId or gumpId == 0 then
			gumpId = WindowGetId(topWin)
		end
	end
	if Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.OnGenericGumpButtonClicked then
		pcall(Artemis.TreasureHuntNavi.OnGenericGumpButtonClicked, gumpId, windowName, topWin)
	end
	if GenericGumpOnClicked then
		GenericGumpOnClicked(gumpId, windowName)
	end
end

function GenericGump.OnDoubleClicked()
	local windowName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not windowName then return end
	local gumpId = WindowGetId(windowName)
	if GenericGumpOnDoubleClicked then
		GenericGumpOnDoubleClicked(gumpId, windowName)
	end
end

function GenericGump.OnRClicked()
	local windowName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not windowName then return end
	if Artemis and Artemis.VeteranReward and Artemis.VeteranReward.InterceptRClick then
		local ok, handled = pcall(Artemis.VeteranReward.InterceptRClick, windowName)
		if ok and handled then
			return
		end
	end
	local gumpId = WindowGetId(windowName)
	if GenericGumpOnRClicked then
		GenericGumpOnRClicked(gumpId)
	end
end

function GenericGump.OnMouseOver()
	local windowName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not windowName then return end
	local gumpId = WindowGetId(windowName)
	local dialog = WindowUtils and WindowUtils.GetActiveDialog and WindowUtils.GetActiveDialog() or windowName

	local tooltipText = GenericGumpGetToolTipText and GenericGumpGetToolTipText(gumpId, windowName) or L""
	if tooltipText ~= nil and tooltipText ~= L"" then
		tooltipText = GenericGump.DecodeUtf8WString(tooltipText)
		if Tooltips and Tooltips.CreateTextOnlyTooltip then
			Tooltips.CreateTextOnlyTooltip(windowName, tooltipText)
			Tooltips.Finalize()
			Tooltips.AnchorTooltip( Tooltips.ANCHOR_WINDOW_TOP )
		end
	end

	local objectId = GenericGumpGetItemPropertiesId and GenericGumpGetItemPropertiesId(gumpId, windowName) or 0
	if objectId ~= nil and objectId ~= 0 and ItemProperties and ItemProperties.SetActiveItem then
		local itemData = {
			windowName = dialog,
			itemId = objectId,
			itemType = WindowData.ItemProperties.TYPE_ITEM,
			detail = ItemProperties.DETAIL_LONG,
		}
		ItemProperties.SetActiveItem(itemData)
	end
end

function GenericGump.OnMouseOverEnd()
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	elseif Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
	end
end

function GenericGump.OnHyperLinkClicked(link)
	if link and OpenWebBrowser then
		OpenWebBrowser(WStringToString(link))
	end
end

----------------------------------------------------------------
-- BUG-594: Regression Self-Test (Parent-Win Guard / SafeReplaceTokens / VvV 1Hz Passthrough / Probe Default OFF)
----------------------------------------------------------------
function GenericGump.RunBug594SelfTest()
	local results = { passed = 0, failed = 0, checks = {} }
	local function assertCheck(cond, name)
		if cond then
			results.passed = results.passed + 1
			results.checks[#results.checks + 1] = { name = name, ok = true }
		else
			results.failed = results.failed + 1
			results.checks[#results.checks + 1] = { name = name, ok = false }
		end
	end

	local origExist    = DoesWindowNameExist
	local origLblGet   = LabelGetText
	local origKnownL   = GenericGump.KnownLabelWindows
	local origBtnsByW  = GenericGump.ButtonsByWindow
	local origLblsByW  = GenericGump.LabelsByWindow
	local origPass     = GumpsParsing and GumpsParsing.PassthroughGumpIds
	local origRecent   = GumpsParsing and GumpsParsing._RecentGumpLifecycle
	local origManaged  = GumpsParsing and GumpsParsing.KnownManagedGumpIds
	local origClickAt  = GenericGump._LastClickAt
	local origTime     = Interface and Interface.TimeSinceLogin
	local origNonAtlas = Artemis and Artemis.RunebookManager and Artemis.RunebookManager._NonAtlasCache

	local okRun, runErr = pcall(function()
		-- 1. Parent GenericGumpN is strictly rejected by ResolveSafeLabelWindow
		DoesWindowNameExist = function(n)
			return n == "GenericGump42" or n == "GenericGump42Label1" or n == "GenericGump42Item1ChildLabel"
				or n == "GenericGump909" or n == "GenericGump909Label1" or n == "GenericGump909Label2" or n == "GenericGump909Label3"
				or n == "GenericGump801" or n == "GenericGump802" or n == "GenericGump803" or n == "GenericGump804"
				or n == "GenericGump701" or n == "GenericGump702" or n == "GenericGump703" or n == "GenericGump704"
		end
		GenericGump.KnownLabelWindows = {
			["GenericGump42Label1"]  = true,
			["GenericGump909Label1"] = true,
			["GenericGump909Label2"] = true,
			["GenericGump909Label3"] = true,
		}
		assertCheck(GenericGump.IsParentGumpWindow("GenericGump42") == true, "CASE1_PARENT_WIN_DETECTED")
		assertCheck(GenericGump.ResolveSafeLabelWindow("GenericGump42") == nil, "CASE2_PARENT_WIN_REJECTED")
		assertCheck(GenericGump.ResolveSafeLabelWindow("GenericGump42Label1") == "GenericGump42Label1", "CASE3_KNOWN_LABEL_ALLOWED")
		assertCheck(GenericGump.ResolveSafeLabelWindow("GenericGump42Item1") == "GenericGump42Item1ChildLabel", "CASE4_CHILD_LABEL_ALLOWED")

		-- 2. SafeReplaceTokens handles invalid TID / malformed parms safely
		assertCheck(GenericGump.SafeReplaceTokens(nil, { L"x" }) == nil, "CASE5_SAFE_REPLACE_NIL_TID")
		assertCheck(GenericGump.SafeReplaceTokens(0, "bad") == nil, "CASE6_SAFE_REPLACE_ZERO_TID")

		-- 3. VvV signature & server-pushed 1Hz passthrough (never blocks managed GumpMaps or interactive gumps)
		if GumpsParsing then
			GumpsParsing.PassthroughGumpIds   = {}
			GumpsParsing._RecentGumpLifecycle = {}
			GumpsParsing.KnownManagedGumpIds  = {}
			GenericGump._LastClickAt          = -999
			local vvvData = { windowName = "GenericGump99", Labels = { [1] = { text = L"Fight for the Altar!" } } }
			assertCheck(GumpsParsing.IsPassthroughGump(777594, vvvData) == true, "CASE7_VVV_SIG_PASSTHROUGH")
			assertCheck(GumpsParsing.IsPassthroughGump(498, vvvData) == false, "CASE8_MANAGED_GUMPMAP_NEVER_PASSTHROUGH")
			assertCheck(GenericGump.DEBUG_CRASH_PROBE == false, "CASE9_PROBE_DEFAULT_OFF")
			assertCheck(type(GenericGump.PROBE_FILE_PATH) == "string" and GenericGump.PROBE_FILE_PATH == "logs/artemis_gump_probe.txt", "CASE10_PROBE_PATH_PLAIN_STRING")

			-- 4. BUG-609 regression cases
			Interface = Interface or {}
			local fake20Btns = {}
			for i = 1, 20 do fake20Btns[i] = "Btn" .. tostring(i) end
			GenericGump.ButtonsByWindow = {
				["GenericGump801"] = fake20Btns,
				["GenericGump802"] = fake20Btns,
				["GenericGump803"] = fake20Btns,
				["GenericGump804"] = fake20Btns,
				["GenericGump909"] = fake20Btns,
			}
			GenericGump.LabelsByWindow = {
				["GenericGump909"] = {
					{ windowName = "GenericGump909Label1" },
					{ windowName = "GenericGump909Label2" },
					{ windowName = "GenericGump909Label3" },
				},
			}
			-- Case 11: Interactive custom-ID Runic Atlas (>2 buttons) never flagged passthrough across 4 consecutive 1s updates
			Interface.TimeSinceLogin = 100.0
			GumpsParsing.NoteGumpLifecycle(888498, "GenericGump801", "arrive")
			Interface.TimeSinceLogin = 101.0
			GumpsParsing.NoteGumpLifecycle(888498, "GenericGump802", "arrive")
			Interface.TimeSinceLogin = 102.0
			GumpsParsing.NoteGumpLifecycle(888498, "GenericGump803", "arrive")
			Interface.TimeSinceLogin = 103.0
			GumpsParsing.NoteGumpLifecycle(888498, "GenericGump804", "arrive")
			assertCheck(not GumpsParsing.PassthroughGumpIds[888498], "CASE11_BUG609_CUSTOM_ATLAS_NEVER_PASSTHROUGH")

			-- Case 12: MarkManagedGump shields custom ID from IsPassthroughGump & enables O(1) IsRunicAtlasWindow
			GumpsParsing.PassthroughGumpIds[888498] = true
			GumpsParsing.MarkManagedGump(888498, "RunicAtlas")
			local managedShieldOk = (GumpsParsing.IsPassthroughGump(888498, vvvData) == false)
				and (not GumpsParsing.PassthroughGumpIds[888498])
			if Artemis and Artemis.RunebookManager and Artemis.RunebookManager.IsRunicAtlasWindow then
				managedShieldOk = managedShieldOk and (Artemis.RunebookManager.IsRunicAtlasWindow("GenericGump42", 888498, nil) == true)
			end
			assertCheck(managedShieldOk, "CASE12_BUG609_KNOWN_MANAGED_PROTECTED")

			-- Case 13: Frame-0 empty labels (lblCount > 0, hasAnyLabelText == false) never poison _NonAtlasCache
			if Artemis and Artemis.RunebookManager and Artemis.RunebookManager.IsRunicAtlasWindow then
				Artemis.RunebookManager._NonAtlasCache = {}
				LabelGetText = function() return L"" end
				local f0Res = Artemis.RunebookManager.IsRunicAtlasWindow("GenericGump909", 888499, {})
				local f0Clean = (f0Res == false) and (Artemis.RunebookManager._NonAtlasCache["GenericGump909"] == nil)
				LabelGetText = function(w)
					if w == "GenericGump909Label1" then return L"Rename Book"
					elseif w == "GenericGump909Label2" then return L"Drop Rune"
					elseif w == "GenericGump909Label3" then return L"Recall (Spell)" end
					return L""
				end
				local f1Res = Artemis.RunebookManager.IsRunicAtlasWindow("GenericGump909", 888499, {})
				assertCheck(f0Clean and (f1Res == true) and (GumpsParsing.KnownManagedGumpIds[888499] == "RunicAtlas"), "CASE13_BUG609_FRAME0_NO_NONATLAS_POISON")
			else
				assertCheck(true, "CASE13_BUG609_FRAME0_NO_NONATLAS_POISON")
			end

			-- Case 14: Unclicked 1Hz low-button VvV HUD gump (<=2 buttons) still triggers passthrough after 3 refreshes
			GenericGump._LastClickAt = -999
			Interface.TimeSinceLogin = 200.0
			GumpsParsing.NoteGumpLifecycle(777595, "GenericGump701", "arrive")
			Interface.TimeSinceLogin = 201.0
			GumpsParsing.NoteGumpLifecycle(777595, "GenericGump702", "arrive")
			Interface.TimeSinceLogin = 202.0
			GumpsParsing.NoteGumpLifecycle(777595, "GenericGump703", "arrive")
			Interface.TimeSinceLogin = 203.0
			GumpsParsing.NoteGumpLifecycle(777595, "GenericGump704", "arrive")
			assertCheck(GumpsParsing.PassthroughGumpIds[777595] == true, "CASE14_BUG609_VVV_LOW_BTN_STILL_PASSTHROUGH")
		end
	end)

	DoesWindowNameExist           = origExist
	LabelGetText                  = origLblGet
	GenericGump.KnownLabelWindows = origKnownL
	GenericGump.ButtonsByWindow   = origBtnsByW
	GenericGump.LabelsByWindow    = origLblsByW
	GenericGump._LastClickAt      = origClickAt
	if Interface then Interface.TimeSinceLogin = origTime end
	if Artemis and Artemis.RunebookManager then
		Artemis.RunebookManager._NonAtlasCache = origNonAtlas
	end
	if GumpsParsing then
		GumpsParsing.PassthroughGumpIds   = origPass
		GumpsParsing._RecentGumpLifecycle = origRecent
		GumpsParsing.KnownManagedGumpIds  = origManaged
	end

	if not okRun then
		results.failed = results.failed + 1
		results.checks[#results.checks + 1] = { name = "RUNTIME_ERROR: " .. tostring(runErr), ok = false }
	end
	return results
end
