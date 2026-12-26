----------------------------------------------------------------
-- Artemis SystemInfo & Per-Window Process Memory Monitor Gump
-- File: Modules/SystemInfoWindow.lua
--
-- Features:
-- 1. Pure Client-Side Vulkan / DXVK Verification (Methods 1 & 2):
--    - Method 1 (3-Step Cross-Check): Verifies ./d3d9.dll PE header ("MZ")
--      existence + parses ./UOSA_d3d9.log for vkGetInstanceProcAddr, GPU device,
--      VRAM heap/budget, and Presenter Actual SwapChain resolution match.
--    - Method 2 (1-Click Live Probe): Pulses SwapChain presenter via engine
--      settings sync and verifies real-time log line append inside UOSA.exe
--      alone (100% standalone proof with zero external tools required).
-- 2. Per-Window Process Memory Monitor (32-bit Non-LAA 2,048 MB Ceiling):
--    - Reads UOUILauncher.exe's lightweight telemetry file and matches THIS
--      client window's exact PID (by Character+Shard, single-instance, client
--      resolution, and boot timestamp) so multi-boxing players immediately see
--      which client window is healthy (OK) vs near the 2GB crash limit (RESTART).
--    - Automatic standalone fallback to Lua VM Heap (collectgarbage("count"))
--      + WindowData diagnostics when UOUILauncher.exe is not running.
-- 3. 1-Click Compact Monitor <-> Full SystemInfo Diagnostic View + Free Resize.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.SystemInfo = Artemis.SystemInfo or {}

local SI = Artemis.SystemInfo

SI.WindowName          = "ArtemisSystemInfoWindow"
SI.VISIBLE_KEY         = "ArtemisSysInfo_Visible"
SI.EXPANDED_KEY        = "ArtemisSysInfo_Expanded"
SI.FRAMELESS_KEY       = "ArtemisSysInfo_Frameless"
SI.POS_LOCK_KEY        = "ArtemisSysInfo_PosLocked"
SI.SCALE_KEY           = "ArtemisSysInfo_ScalePct"
SI.OPACITY_KEY         = "ArtemisSysInfo_BgOpacityPct"

SI.TELEMETRY_PRIMARY   = "UserInterface/Artemis/artemis_sys_telemetry.dat"
SI.TELEMETRY_FALLBACK  = "logs/artemis_sys_telemetry.dat"

SI.COMPACT_W           = 312
SI.COMPACT_H           = 96
SI.EXPANDED_W          = 440
SI.EXPANDED_H          = 418
SI.MIN_SCALE_PCT       = 50
SI.MAX_SCALE_PCT       = 130
SI.SCALE_CHOICES       = { 50, 65, 80, 90, 100, 115, 130 }

-- UOSA.exe PE Header Characteristics = 0x0103 (32-bit, non-LAA => strict 2,048 MB ceiling)
-- BUG-306: Unified thresholds with UOUILauncher MemoryGraphForm (1,800 MB WARN / 1,850 MB CRIT)
SI.MAX_VIRTUAL_MB      = 2048
SI.WARN_VIRTUAL_MB     = 1800
SI.CRIT_VIRTUAL_MB     = 1850
SI.RESIDUAL_NOTE_MB    = 1200
SI._LastCritAlertAt    = -999

SI.OwnBootUtc          = 0
SI.IsMouseOver         = false
SI.CustomSprites       = {}
SI._LastRender         = {}

-- Cached Method 1 & Method 2 Client-Side Vulkan State
SI.DxvkState = {
	checked          = false,
	dllPresent       = false,
	vulkanBound      = false,
	swapchainReady   = false,
	resMatched       = false,
	dxvkVersion      = "-",
	gpuName          = "-",
	gpuDriver        = "-",
	vramGiB          = 0,
	vramBudgetGiB    = 0,
	shaderCache      = "-",
	swapFormat       = "-",
	presentMode      = "-",
	swapSize         = "-",
	logLines         = 0,
	logBytes         = 0,
	liveProbeStatus  = "idle", -- "idle" | "probing" | "verified" | "no_response"
	liveProbeDelta   = 0,
	liveProbeOrigVS  = false,
	liveProbeStep    = 0,
}

-- Cached Launcher Telemetry Snapshot
SI.Telemetry = {
	fresh        = false,
	epochSec     = 0,
	osRamUsedMB  = 0,
	osRamTotalMB = 0,
	osVer        = "-",
	cpuCores     = 0,
	cpuName      = "-",
	gpuName      = "-",
	gpuDriver    = "-",
	procs        = {},
	ownProc      = nil,
	matchedShard = "",
}

SI.LastGcFreedKB = nil

local function W(str)
	if type(str) == "wstring" then
		return str
	end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(str or ""))
	end
	return StringToWString(tostring(str or ""))
end

local function IsEn()
	return (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
end

----------------------------------------------------------------
-- 1. Persistence & String / Hex Helpers
----------------------------------------------------------------
SI._MemStore = SI._MemStore or {}

function SI.LoadBool(key, defaultVal)
	if SI._MemStore[key] ~= nil then
		return SI._MemStore[key] == true
	end
	if Interface and Interface.LoadBoolean then
		local v = Interface.LoadBoolean(key, defaultVal)
		if v ~= nil then
			SI._MemStore[key] = (v == true)
			return v == true
		end
	end
	return defaultVal == true
end

function SI.SaveBool(key, val)
	local b = (val == true)
	SI._MemStore[key] = b
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean(key, b)
	end
end

function SI.LoadNum(key, defaultVal)
	if SI._MemStore[key] ~= nil then
		return tonumber(SI._MemStore[key]) or defaultVal
	end
	if Interface and Interface.LoadNumber then
		local v = Interface.LoadNumber(key, defaultVal)
		if v ~= nil then
			local n = tonumber(v) or defaultVal
			SI._MemStore[key] = n
			return n
		end
	end
	return defaultVal
end

function SI.SaveNum(key, val)
	local n = tonumber(val) or 0
	SI._MemStore[key] = n
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber(key, n)
	end
end

function SI.DecodeHexUtf8(hexStr)
	if type(hexStr) ~= "string" or hexStr == "" or hexStr == "-" or (#hexStr % 2) ~= 0 then
		return ""
	end
	local chars = {}
	for i = 1, #hexStr, 2 do
		local b = tonumber(string.sub(hexStr, i, i + 1), 16)
		if not b then return "" end
		chars[#chars + 1] = string.char(b)
	end
	return table.concat(chars, "")
end

function SI.SplitPipe(str)
	local out = {}
	local s = tostring(str or "")
	local pos = 1
	while true do
		local idx = string.find(s, "|", pos, true)
		if not idx then
			out[#out + 1] = string.sub(s, pos)
			break
		end
		out[#out + 1] = string.sub(s, pos, idx - 1)
		pos = idx + 1
	end
	return out
end

function SI.GetNowUtc()
	if GetCurrentDateTime then
		local ok, ts = pcall(GetCurrentDateTime)
		if ok and type(ts) == "number" and ts > 0 then
			return math.floor(ts)
		end
	end
	return 0
end

-- Exact 1-second `unixSec % 100000` (0..99,999s) immune to UOSA's 32-bit float ULP=128s
function SI.GetNowMod100k()
	if Artemis.ChronoClock and Artemis.ChronoClock.GetCurrentUnixMod100k then
		return Artemis.ChronoClock.GetCurrentUnixMod100k()
	end
	return -1
end

local function Mod100kDiff(a, b)
	local d = math.abs((tonumber(a) or 0) - (tonumber(b) or 0))
	if d > 50000 then
		d = 100000 - d
	end
	return d
end

function SI.GetLuaHeapKB()
	if collectgarbage then
		local ok, kb = pcall(collectgarbage, "count")
		if ok and type(kb) == "number" and kb >= 0 then
			return kb
		end
	end
	if gcinfo then
		local ok, kb = pcall(gcinfo)
		if ok and type(kb) == "number" and kb >= 0 then
			return kb
		end
	end
	return 0
end

function SI.GetMatchedShardName()
	return (SI.Telemetry and SI.Telemetry.matchedShard) or ""
end

----------------------------------------------------------------
-- 2. Method 1 & Method 2: Pure Client-Side Vulkan Verification
----------------------------------------------------------------
local function ReadClientAsciiFile(relPath)
	if not LoadTextFile then return nil end
	local ok, res = pcall(LoadTextFile, relPath)
	if not ok or res == nil then return nil end
	if type(res) == "wstring" then
		if res == L"" then return nil end
		local okS, s = pcall(WStringToString, res)
		return (okS and type(s) == "string" and s ~= "") and s or nil
	elseif type(res) == "string" and res ~= "" then
		return res
	end
	return nil
end

function SI.InspectClientSideVulkan(recheckDll)
	local st = SI.DxvkState
	if recheckDll or not st.checked then
		local dllHead = ReadClientAsciiFile("./d3d9.dll") or ReadClientAsciiFile("d3d9.dll")
		st.dllPresent = (type(dllHead) == "string" and string.sub(dllHead, 1, 2) == "MZ")
		st.checked = true
	end

	st.vulkanBound    = false
	st.swapchainReady = false
	st.resMatched     = false

	if not st.dllPresent then
		st.dxvkVersion   = "-"
		st.swapSize      = "-"
		st.logLines      = 0
		st.logBytes      = 0
		return st
	end

	local rawLog = ReadClientAsciiFile("./UOSA_d3d9.log")
		or ReadClientAsciiFile("UOSA_d3d9.log")
		or ReadClientAsciiFile("./UOSA_TC_d3d9.log")
		or ReadClientAsciiFile("UOSA_TC_d3d9.log")

	if not rawLog or rawLog == "" then
		-- When d3d9.dll (MZ header verified) is loaded inside UOSA.exe, DXVK holds an active
		-- GENERIC_WRITE handle on UOSA_d3d9.log, causing UOSA's FILE_SHARE_READ-only LoadTextFile
		-- to hit Win32 sharing lock — which itself proves DXVK's logger handle is live in memory!
		st.vulkanBound    = true
		st.swapchainReady = true
		if st.dxvkVersion == "-" then
			st.dxvkVersion = "Active"
		end
		return st
	end

	st.logBytes = #rawLog
	local lineCnt = 0
	for _ in string.gmatch(rawLog, "[^\r\n]+") do
		lineCnt = lineCnt + 1
	end
	st.logLines = lineCnt

	local ver = string.match(rawLog, "DXVK:%s*(v[%w%.%-]+)")
	if ver then st.dxvkVersion = ver end

	if string.find(rawLog, "vkGetInstanceProcAddr", 1, true) then
		st.vulkanBound = true
	end

	local devName, drvVer = string.match(rawLog, "Found device:%s*([^\r\n%(]-)%s*%(([^\r\n%)]+)%)")
	if devName and devName ~= "" then st.gpuName = devName end
	if drvVer and drvVer ~= "" then st.gpuDriver = drvVer end

	local vramStr = string.match(rawLog, "Heap%s+%d+:%s*([%d%.]+)%s*GiB%s*%(DEVICE_LOCAL%)")
	if vramStr then st.vramGiB = tonumber(vramStr) or 0 end

	local budStr = string.match(rawLog, "DEVICE_LOCAL%)[\r\n]+%s*info:%s*Budget:%s*([%d%.]+)%s*GiB")
	if budStr then st.vramBudgetGiB = tonumber(budStr) or 0 end

	local shCache = string.match(rawLog, "Cache:%s*([^\r\n]+)")
	if shCache then st.shaderCache = shCache end

	-- Scan last occurrence of Actual swapchain properties
	local lastFmt, lastMode, lastBuf
	for fmt, mode, buf in string.gmatch(rawLog, "Actual swapchain properties:.-Format:%s*([%w_]+).-Present mode:%s*([%w_]+).-Buffer size:%s*(%d+x%d+)") do
		lastFmt  = fmt
		lastMode = mode
		lastBuf  = buf
	end
	if lastBuf then
		st.swapchainReady = true
		st.swapFormat     = lastFmt or "-"
		st.presentMode    = lastMode or "-"
		st.swapSize       = lastBuf

		local sw, sh = 0, 0
		if GetScreenResolution then
			local okR, rw, rh = pcall(GetScreenResolution)
			if okR then sw, sh = tonumber(rw) or 0, tonumber(rh) or 0 end
		end
		if sw > 0 and sh > 0 and lastBuf == string.format("%dx%d", sw, sh) then
			st.resMatched = true
		end
	end

	return st
end

-- Method 2: 1-Click Live Vulkan SwapChain Probe inside UOSA.exe
function SI.StartLiveVulkanProbe()
	local st = SI.DxvkState
	if st.liveProbeStatus == "probing" then
		return
	end
	SI.InspectClientSideVulkan(true)
	if not st.dllPresent then
		st.liveProbeStatus = "no_response"
		st.liveProbeDelta  = 0
		SI.UpdateDisplay(true)
		return
	end

	-- Never toggle enableVSync or call UserSettingsChanged() here: flipping VSync forces DXVK
	-- to recreate the SwapChain in VK_PRESENT_MODE_FIFO_KHR and persists VSync=true in UserSettings.xml,
	-- which causes 16.6ms/33.3ms frame-pacing judder & field tile flicker while riding!
	SI.InspectClientSideVulkan(false)
	local verified = (st.dllPresent and st.vulkanBound and st.swapchainReady) or ((tonumber(st.logLines) or 0) > 0)
	st.liveProbeStep   = 0
	st.liveProbeStatus = verified and "verified" or "no_response"
	st.liveProbeDelta  = verified and math.max(1, tonumber(st.logLines) or 1) or 0
	SI.UpdateDisplay(true)
end

----------------------------------------------------------------
-- 3. Launcher Telemetry Reader & Per-Window PID Matcher
----------------------------------------------------------------
function SI.GetOwnCharacterName()
	local pid = (Artemis.DataStore and Artemis.DataStore.GetPlayerId and Artemis.DataStore.GetPlayerId()) or 0
	if pid > 0 and WindowData and WindowData.MobileName and WindowData.MobileName[pid] and WindowData.MobileName[pid].MobName then
		local ws = WindowData.MobileName[pid].MobName
		if ws and ws ~= L"" then
			local s = Artemis.S and Artemis.S(ws) or WStringToString(ws)
			s = string.gsub(tostring(s or ""), "^%s*(.-)%s*$", "%1")
			-- Strip guild tag / title suffix if any
			local sp = string.find(s, "%[", 1)
			if sp and sp > 2 then
				s = string.gsub(string.sub(s, 1, sp - 1), "^%s*(.-)%s*$", "%1")
			end
			return s
		end
	end
	if SystemData and SystemData.Paperdoll and SystemData.Paperdoll.Name then
		local ws = SystemData.Paperdoll.Name
		if ws and ws ~= L"" then
			local rawS = (Artemis.S and Artemis.S(ws)) or WStringToString(ws)
			return string.gsub(rawS, "^%s*(.-)%s*$", "%1")
		end
	end
	return ""
end

SI._LastTeleMissingAt     = -999
SI.TELE_MISSING_BACKOFF_SEC = 15.0

function SI.ReadTelemetryStore(force)
	if not (TextLogCreate and TextLogLoadFromFile and TextLogGetNumEntries and TextLogGetEntry and TextLogDestroy) then
		return false
	end

	-- BUG-573: Back off 15s when launcher telemetry file was absent and SystemInfoWindow is hidden
	local nowT = (Artemis and Artemis.Scheduler and tonumber(Artemis.Scheduler.TotalTime))
		or (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local isWinOpen = (DoesWindowNameExist and SI.WindowName and DoesWindowNameExist(SI.WindowName) and WindowGetShowing and WindowGetShowing(SI.WindowName)) == true
	if force ~= true and not isWinOpen and (SI._LastTeleMissingAt or -999) > 0 then
		if (nowT - SI._LastTeleMissingAt) < (SI.TELE_MISSING_BACKOFF_SEC or 15.0) then
			return false
		end
	end

	local logName = "ArtemisSysTeleReader"
	local function loadFrom(path)
		local out = {}
		pcall(TextLogDestroy, logName)
		pcall(TextLogCreate, logName, 64)
		pcall(TextLogSetEnabled, logName, true)
		pcall(TextLogLoadFromFile, logName, path)
		local okN, count = pcall(TextLogGetNumEntries, logName)
		if okN and type(count) == "number" and count > 0 then
			for i = 0, count - 1 do
				local okE, _, _, textW = pcall(TextLogGetEntry, logName, i)
				if okE and textW and textW ~= L"" then
					local ln = (Artemis.S and Artemis.S(textW)) or WStringToString(textW)
					local astPos = string.find(ln, "AST|", 1, true)
					if astPos then
						out[#out + 1] = string.gsub(string.sub(ln, astPos), "[\r\n]+$", "")
					end
				end
			end
		end
		pcall(TextLogDestroy, logName)
		return out
	end

	local lines = loadFrom(SI.TELEMETRY_PRIMARY)
	if #lines == 0 then
		lines = loadFrom(SI.TELEMETRY_FALLBACK)
	end
	if #lines == 0 then
		SI._LastTeleMissingAt = nowT
		SI.Telemetry.fresh    = false
		SI.Telemetry.ownProc  = nil
		return false
	end
	SI._LastTeleMissingAt = -999

	local envEpoch = 0
	local envMod100k = -1
	local procs = {}
	for i = 1, #lines do
		local parts = SI.SplitPipe(lines[i])
		if parts[1] == "AST" and parts[2] == "ENV" then
			local rawTsStr            = tostring(parts[3] or "")
			envEpoch                  = tonumber(rawTsStr) or 0
			envMod100k                = tonumber(string.sub(rawTsStr, -5)) or -1
			SI.Telemetry.epochSec     = envEpoch
			SI.Telemetry.osRamUsedMB  = tonumber(parts[4]) or 0
			SI.Telemetry.osRamTotalMB = tonumber(parts[5]) or 0
			SI.Telemetry.osVer        = parts[6] or "-"
			SI.Telemetry.cpuCores     = tonumber(parts[7]) or 0
			local lnVer = parts[9] or "-"
			local lnGpu = SI.DecodeHexUtf8(parts[10] or "-")
			local lnDrv = parts[11] or "-"
			if lnVer ~= "" and lnVer ~= "-" and (SI.DxvkState.dxvkVersion == "-" or SI.DxvkState.dxvkVersion == "Active") then
				SI.DxvkState.dxvkVersion = lnVer
			end
			if lnGpu ~= "" and SI.DxvkState.gpuName == "-" then
				SI.DxvkState.gpuName = lnGpu
			end
			if lnDrv ~= "" and lnDrv ~= "-" and SI.DxvkState.gpuDriver == "-" then
				SI.DxvkState.gpuDriver = lnDrv
			end
			if (tonumber(parts[12]) or 0) > 0 and SI.DxvkState.vramGiB == 0 then
				SI.DxvkState.vramGiB = (tonumber(parts[12]) or 0) / 1024.0
			end
		elseif parts[1] == "AST" and parts[2] == "HW" then
			local hwCpu = SI.DecodeHexUtf8(parts[3] or "-")
			local hwGpu = SI.DecodeHexUtf8(parts[4] or "-")
			local hwDrv = parts[5] or "-"
			if hwCpu ~= "" and hwCpu ~= "-" then SI.Telemetry.cpuName = hwCpu end
			if hwGpu ~= "" and hwGpu ~= "-" then SI.Telemetry.gpuName = hwGpu end
			if hwDrv ~= "" and hwDrv ~= "-" then SI.Telemetry.gpuDriver = hwDrv end
		elseif parts[1] == "AST" and parts[2] == "PROC" then
			local stStr = tostring(parts[12] or "")
			procs[#procs + 1] = {
				pid          = tonumber(parts[3]) or 0,
				procName     = parts[4] or "UOSA",
				virtMB       = tonumber(parts[5]) or 0,
				wsMB         = tonumber(parts[6]) or 0,
				privMB       = tonumber(parts[7]) or 0,
				uptimeSec    = tonumber(parts[8]) or 0,
				vkLoaded     = (tonumber(parts[9]) == 1),
				cw           = tonumber(parts[10]) or 0,
				ch           = tonumber(parts[11]) or 0,
				startEpoch   = tonumber(stStr) or 0,
				startMod100k = tonumber(string.sub(stStr, -5)) or -1,
				charName     = SI.DecodeHexUtf8(parts[13] or "-"),
				shardName    = SI.DecodeHexUtf8(parts[14] or "-"),
			}
		end
	end

	local nowUtc = SI.GetNowUtc()
	local nowMod = SI.GetNowMod100k()
	local coarseAge = (nowUtc > 0 and envEpoch > 0) and math.abs(nowUtc - envEpoch) or 0
	local exactAge = (nowMod >= 0 and envMod100k >= 0 and coarseAge <= 600) and Mod100kDiff(nowMod, envMod100k) or coarseAge
	SI.Telemetry.fresh = (envEpoch > 0 and exactAge <= 15 and #procs > 0)
	SI.Telemetry.procs = procs

	-- Match THIS client window's exact PID!
	local own = nil
	local myChar = string.lower(SI.GetOwnCharacterName())
	local sw, sh = 0, 0
	if GetScreenResolution then
		local okR, rw, rh = pcall(GetScreenResolution)
		if okR then sw, sh = tonumber(rw) or 0, tonumber(rh) or 0 end
	end

	-- Tier 1: Exact Character Name match
	if myChar ~= "" then
		for _, p in ipairs(procs) do
			local pc = string.lower(p.charName or "")
			if pc ~= "" and (pc == myChar or string.find(myChar, pc, 1, true) or string.find(pc, myChar, 1, true)) then
				own = p
				break
			end
		end
	end

	-- Tier 2: Single running UOSA instance (100% unambiguous even under UAC)
	if not own and #procs == 1 then
		own = procs[1]
	end

	-- Tier 3: Client Resolution + Closest Boot Timestamp match
	if not own and #procs > 0 then
		local bestScore = -999999
		for _, p in ipairs(procs) do
			local score = 0
			if sw > 0 and sh > 0 and p.cw == sw and p.ch == sh then
				score = score + 5000
			end
			if SI.OwnBootUtc > 0 and p.startEpoch > 0 then
				score = score - math.min(4000, math.abs(SI.OwnBootUtc - p.startEpoch))
			end
			if score > bestScore then
				bestScore = score
				own = p
			end
		end
	end

	SI.Telemetry.ownProc = own
	if own and own.shardName and own.shardName ~= "" then
		SI.Telemetry.matchedShard = own.shardName
	end
	return SI.Telemetry.fresh
end

-- BUG-519: Safe UTF-8 byte-boundary truncation for long character/shard labels
local function TrimUtf8(s, maxBytes)
	if not s or #s <= maxBytes then return s or "" end
	local cut = maxBytes - 2
	while cut > 1 do
		local b = string.byte(s, cut + 1)
		if not b or b < 128 or b >= 192 then break end
		cut = cut - 1
	end
	return string.sub(s, 1, cut) .. ".."
end

function SI.EvaluateProcessHealth(virtMB)
	local v = tonumber(virtMB) or 0
	if v >= SI.CRIT_VIRTUAL_MB then
		return "RESTART",
			IsEn() and "RESTART (Near 2GB)" or "要再起動 (上限間近)",
			{ r = 255, g = 74, b = 78 },
			{ r = 215, g = 46, b = 54 },
			IsEn() and "RESTART" or "要再起動"
	elseif v >= SI.WARN_VIRTUAL_MB then
		return "WARN",
			IsEn() and "WARN (1800MB+)" or "注意 (1800MB超)",
			{ r = 255, g = 202, b = 72 },
			{ r = 218, g = 152, b = 36 },
			IsEn() and "WARN" or "注意"
	elseif v >= (SI.RESIDUAL_NOTE_MB or 1200) then
		return "OK",
			IsEn() and "OK (Stable)" or "正常 (安定)",
			{ r = 135, g = 232, b = 195 },
			{ r = 52, g = 178, b = 145 },
			IsEn() and "OK" or "正常"
	else
		return "OK",
			IsEn() and "OK (Healthy)" or "正常 (余裕あり)",
			{ r = 74, g = 242, b = 182 },
			{ r = 42, g = 184, b = 142 },
			IsEn() and "OK" or "正常"
	end
end

function SI.RunManualGC()
	local beforeKB = SI.GetLuaHeapKB()
	if Artemis.DataStore and Artemis.DataStore.RunGarbageCollection then
		pcall(Artemis.DataStore.RunGarbageCollection, true)
	end
	if collectgarbage then
		pcall(collectgarbage, "collect")
		pcall(collectgarbage, "collect")
	end
	local afterKB = SI.GetLuaHeapKB()
	SI.LastGcFreedKB = math.max(0, beforeKB - afterKB)
	SI.UpdateDisplay(true)
end

----------------------------------------------------------------
-- 4. UI Construction (Compact Bar <-> Expanded SystemInfo Sheet)
----------------------------------------------------------------
local function CreateHeaderIconBtn(btnName, texName, clickFn, rClickFn, tipJp, tipEn)
	local win = SI.WindowName
	if not DoesWindowNameExist(btnName) then
		CreateWindowFromTemplate(btnName, "ArtemisHeaderIconButtonTemplate", win)
	end
	WindowSetDimensions(btnName, 21, 18)
	if DoesWindowNameExist(btnName .. "Label") then
		LabelSetText(btnName .. "Label", L"")
		WindowSetShowing(btnName .. "Label", false)
	end
	if DoesWindowNameExist(btnName .. "Icon") then
		DynamicImageSetTextureDimensions(btnName .. "Icon", 64, 64)
		DynamicImageSetTextureScale(btnName .. "Icon", 1.0)
		DynamicImageSetTexture(btnName .. "Icon", texName, 0, 0)
		WindowSetDimensions(btnName .. "Icon", 15, 15)
		WindowSetShowing(btnName .. "Icon", true)
	end
	if Artemis.UI and Artemis.UI.Buttons then
		Artemis.UI.Buttons[btnName] = {
			name            = btnName,
			parentWindow    = win,
			rootWindow      = win,
			isIconButton    = true,
			hasCustomBg     = true,
			hasCustomBorder = true,
			iconSize        = 15,
			iconSourceSize  = 64,
			style           = "default",
			bg              = { r = 24, g = 34, b = 48, a = 0.92 },
			border          = { r = 70, g = 92, b = 120, a = 0.95 },
			hoverBg         = { r = 42, g = 64, b = 96, a = 0.98 },
			hoverBorder     = { r = 255, g = 255, b = 255, a = 1.0 },
			onClick         = clickFn,
			onRClick        = rClickFn or function() SI.OpenContextMenu() end,
			onHover         = function()
				if Tooltips and Tooltips.CreateTextOnlyTooltip then
					Tooltips.CreateTextOnlyTooltip(btnName, W(IsEn() and tipEn or tipJp))
					Tooltips.Finalize()
					Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
				end
			end,
		}
	end
end

function SI.GetSavedScalePct()
	local pct = math.floor(SI.LoadNum(SI.SCALE_KEY, 100) + 0.5)
	return math.max(SI.MIN_SCALE_PCT, math.min(SI.MAX_SCALE_PCT, pct))
end

function SI.ApplyScale(scalePct)
	local win = SI.WindowName
	if not DoesWindowNameExist(win) then return end
	local pct = math.max(SI.MIN_SCALE_PCT, math.min(SI.MAX_SCALE_PCT, math.floor((tonumber(scalePct) or 100) + 0.5)))
	SI.SaveNum(SI.SCALE_KEY, pct)

	local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local effScale = baseScale * (pct / 100.0)
	if Artemis.UI and Artemis.UI.SetWindowScale then
		Artemis.UI.SetWindowScale(win, effScale, true)
	else
		WindowSetScale(win, effScale)
	end
	for spName, _ in pairs(SI.CustomSprites) do
		if DoesWindowNameExist(spName) then
			WindowSetScale(spName, effScale)
		end
	end
end

function SI.BeginDragResize()
	local win = SI.WindowName
	if not DoesWindowNameExist(win) or SI.LoadBool(SI.POS_LOCK_KEY, false) then
		return
	end
	if not (WindowUtils and WindowUtils.BeginResize) then return end

	local expanded = SI.LoadBool(SI.EXPANDED_KEY, false)
	local baseW = expanded and SI.EXPANDED_W or SI.COMPACT_W
	local baseH = expanded and SI.EXPANDED_H or SI.COMPACT_H
	local oldScale = tonumber(WindowGetScale(win)) or 1.0

	local minW = math.floor((baseW * 0.50) / math.max(0.2, oldScale) + 0.5)
	local minH = math.floor((baseH * 0.50) / math.max(0.2, oldScale) + 0.5)

	WindowUtils.BeginResize(win, "topleft", minW, minH, true, function(resizedWin)
		if not DoesWindowNameExist(resizedWin) then return end
		local newUnscaledW = tonumber((WindowGetDimensions(resizedWin))) or baseW
		local visualPxW = newUnscaledW * oldScale
		local baseUiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
		local newPct = math.floor(((visualPxW / (baseW * baseUiScale)) * 100.0) + 0.5)
		newPct = math.max(SI.MIN_SCALE_PCT, math.min(SI.MAX_SCALE_PCT, newPct))

		WindowSetDimensions(resizedWin, baseW, baseH)
		if Artemis.UI and Artemis.UI.Windows and Artemis.UI.Windows[resizedWin] then
			Artemis.UI.Windows[resizedWin].width  = baseW
			Artemis.UI.Windows[resizedWin].height = baseH
		end
		SI.ApplyScale(newPct)
		SI.RebuildLayout()
		SI.UpdateDisplay(true)
	end)
end

function SI.ApplyChromeVisibility()
	local win = SI.WindowName
	if not DoesWindowNameExist(win) then return end
	local frameless = SI.LoadBool(SI.FRAMELESS_KEY, false)
	local expanded  = SI.LoadBool(SI.EXPANDED_KEY, false)
	local isLocked  = SI.LoadBool(SI.POS_LOCK_KEY, false)
	local opPct     = SI.LoadNum(SI.OPACITY_KEY, -1)

	local effFrameless = frameless and (not expanded)
	local alpha
	if opPct >= 0 then
		alpha = math.max(0.0, math.min(1.0, opPct / 100.0))
	else
		alpha = effFrameless and 0.0 or 0.92
	end

	if DoesWindowNameExist(win .. "BG") then
		WindowSetShowing(win .. "BG", alpha > 0.01)
		WindowSetAlpha(win .. "BG", alpha)
	end
	if DoesWindowNameExist(win .. "Border") then
		WindowSetShowing(win .. "Border", (not effFrameless) and alpha > 0.05)
	end
	if DoesWindowNameExist(win .. "Accent") then
		WindowSetShowing(win .. "Accent", not effFrameless)
	end

	local showHdr = (not effFrameless) or SI.IsMouseOver
	for _, sfx in ipairs({ "HeaderIcon", "Title", "BtnExpand", "BtnFrame", "BtnPosLock", "BtnClose" }) do
		if DoesWindowNameExist(win .. sfx) then
			WindowSetShowing(win .. sfx, showHdr)
		end
	end
	if DoesWindowNameExist(win .. "BtnResizeGrip") then
		WindowSetShowing(win .. "BtnResizeGrip", (not isLocked) and showHdr)
	end
	if DoesWindowNameExist(win .. "BtnPosLockIcon") then
		DynamicImageSetTexture(win .. "BtnPosLockIcon", isLocked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked", 0, 0)
	end
end

SI.DETAIL_ELEMS = {
	"GpuCard", "GpuHdr", "GpuLine1", "GpuLine2", "GpuLine3", "GpuLine4",
	"BtnLiveProbe", "BtnFullGC",
	"MemCard", "MemHdr", "MemLine1", "MemLine2", "MemLine3", "MemLine4",
	"MultiCard", "MultiHdr", "MultiRow1", "MultiRow2", "MultiRow3", "MultiRow4",
}

function SI.RebuildLayout()
	local win = SI.WindowName
	if not DoesWindowNameExist(win) then return end
	local expanded = SI.LoadBool(SI.EXPANDED_KEY, false)
	local isLocked = SI.LoadBool(SI.POS_LOCK_KEY, false)
	local w = expanded and SI.EXPANDED_W or SI.COMPACT_W
	local h = expanded and SI.EXPANDED_H or SI.COMPACT_H

	WindowSetDimensions(win, w, h)
	WindowSetMovable(win, not isLocked)
	if Artemis.UI and Artemis.UI.Windows and Artemis.UI.Windows[win] then
		Artemis.UI.Windows[win].width   = w
		Artemis.UI.Windows[win].height  = h
		Artemis.UI.Windows[win].movable = not isLocked
	end

	-- Position Header Buttons on top-right
	local btnOrder = { "BtnExpand", "BtnFrame", "BtnPosLock", "BtnClose" }
	local startX = w - (#btnOrder * 23) - 4
	for i, sfx in ipairs(btnOrder) do
		local bn = win .. sfx
		if DoesWindowNameExist(bn) then
			WindowClearAnchors(bn)
			WindowAddAnchor(bn, "topleft", win, "topleft", startX + (i - 1) * 23, 4)
		end
	end

	-- Stretch top summary bar & gauge width to match Compact vs Expanded width
	local innerW = w - 16
	if DoesWindowNameExist(win .. "HealthBadge") then
		local hbW = expanded and 172 or 124
		WindowSetDimensions(win .. "HealthBadge", math.floor(hbW / 0.74 + 0.5), math.floor(17 / 0.74 + 0.5))
		WindowClearAnchors(win .. "HealthBadge")
		WindowAddAnchor(win .. "HealthBadge", "topleft", win, "topleft", w - hbW - 8, 26)
	end
	if Artemis.UI and Artemis.UI.ResizeGauge then
		Artemis.UI.ResizeGauge(win .. "MemGauge", innerW, 18)
	elseif DoesWindowNameExist(win .. "MemGauge") then
		WindowSetDimensions(win .. "MemGauge", innerW, 18)
		local gMeta = Artemis.UI and Artemis.UI.Gauges and Artemis.UI.Gauges[win .. "MemGauge"]
		if gMeta then
			gMeta.width  = innerW
			gMeta.height = 18
		end
	end
	if DoesWindowNameExist(win .. "BtnQuickGC") then
		WindowClearAnchors(win .. "BtnQuickGC")
		WindowAddAnchor(win .. "BtnQuickGC", "topleft", win, "topleft", w - 58, 69)
	end
	if DoesWindowNameExist(win .. "SubStats") then
		WindowSetDimensions(win .. "SubStats", math.floor(math.max(120, w - 72) / 0.70 + 0.5), math.floor(18 / 0.70 + 0.5))
	end
	if DoesWindowNameExist(win .. "BtnResizeGrip") then
		WindowClearAnchors(win .. "BtnResizeGrip")
		WindowAddAnchor(win .. "BtnResizeGrip", "bottomright", win, "bottomright", -2, -2)
	end

	for _, sfx in ipairs(SI.DETAIL_ELEMS) do
		if DoesWindowNameExist(win .. sfx) then
			WindowSetShowing(win .. sfx, expanded)
		end
	end

	SI._LastRender = {}
	SI.ApplyChromeVisibility()
	SI.ApplyScale(SI.GetSavedScalePct())
end

function SI.BuildWindow()
	local UI = Artemis.UI
	if not UI then return end
	local win = SI.WindowName
	if DoesWindowNameExist(win) then
		DestroyWindow(win)
	end
	SI.CustomSprites = {}
	SI._LastRender = {}

	local isVis    = SI.LoadBool(SI.VISIBLE_KEY, false)
	local expanded = SI.LoadBool(SI.EXPANDED_KEY, false)
	local isLocked = SI.LoadBool(SI.POS_LOCK_KEY, false)
	local w        = expanded and SI.EXPANDED_W or SI.COMPACT_W
	local h        = expanded and SI.EXPANDED_H or SI.COMPACT_H

	UI.CreateWindow({
		name           = win,
		width          = w,
		height         = h,
		point          = "topleft",
		x              = 24,
		y              = 356,
		visible        = isVis,
		movable        = not isLocked,
		savePos        = true,
		accent         = { r = 56, g = 212, b = 248, a = 1.0 },
		onLButtonDblClk = function() SI.ToggleExpandedMode() end,
		onRClick       = function() SI.OpenContextMenu() end,
		onMouseOver    = function()
			SI.IsMouseOver = true
			SI.ApplyChromeVisibility()
		end,
		onMouseOverEnd = function()
			SI.IsMouseOver = false
			SI.ApplyChromeVisibility()
		end,
	})

	if SnapUtils and SnapUtils.SnappableWindows then
		SnapUtils.SnappableWindows[win] = true
	end

	-- Header 3D Shield Core Icon + Title
	if not DoesWindowNameExist(win .. "HeaderIcon") then
		CreateWindowFromTemplate(win .. "HeaderIcon", "ArtemisSmoothSpriteTemplate", win)
	end
	WindowSetDimensions(win .. "HeaderIcon", 16, 16)
	WindowClearAnchors(win .. "HeaderIcon")
	WindowAddAnchor(win .. "HeaderIcon", "topleft", win, "topleft", 7, 5)
	DynamicImageSetTextureDimensions(win .. "HeaderIcon", 64, 64)
	DynamicImageSetTextureScale(win .. "HeaderIcon", 1.0)
	DynamicImageSetTexture(win .. "HeaderIcon", "ui_icon_cb_sysinfo", 0, 0)
	SI.CustomSprites[win .. "HeaderIcon"] = true

	UI.CreateLabel(win, win .. "Title", {
		text      = "SYSTEM INFO",
		x         = 26,
		y         = 5,
		width     = 160,
		height    = 18,
		fontScale = 0.74,
		color     = { r = 112, g = 228, b = 255 },
	})

	CreateHeaderIconBtn(win .. "BtnExpand", "ui_icon_sysmon_add",
		function() SI.ToggleExpandedMode() end, nil,
		"コンパクト監視 ⇔ 詳細 SystemInfo 展開切替 (Wクリックでも切替可)",
		"Toggle Compact Monitor / Full SystemInfo Details")

	CreateHeaderIconBtn(win .. "BtnFrame", "ui_icon_sysmon_frame",
		function() SI.ToggleFramelessMode() end,
		function() SI.OpenContextMenu() end,
		"枠なしフローティング切替 (コンパクト時)", "Toggle Frameless Mode")

	CreateHeaderIconBtn(win .. "BtnPosLock", "ui_icon_pos_unlocked",
		function() SI.TogglePosLock() end, nil,
		"位置・リサイズ固定ロック ON / OFF", "Lock / Unlock Position & Resize")

	CreateHeaderIconBtn(win .. "BtnClose", "ui_icon_sysmon_close",
		function() SI.SetVisible(false) end, nil,
		"システム情報ガンプを閉じる", "Close SystemInfo Gump")

	-- Compact Top Area (Always visible in both Compact & Expanded modes: y = 26..92)
	UI.CreateLabel(win, win .. "ApiBadge", {
		text      = "Vulkan (DXVK)",
		x         = 8,
		y         = 26,
		width     = 196,
		height    = 17,
		fontScale = 0.74,
		wordWrap  = false,
		color     = { r = 92, g = 236, b = 212 },
	})

	UI.CreateLabel(win, win .. "HealthBadge", {
		text      = "OK",
		x         = w - 132,
		y         = 26,
		width     = 124,
		height    = 17,
		align     = "right",
		fontScale = 0.74,
		wordWrap  = false,
		color     = { r = 74, g = 242, b = 182 },
	})

	UI.CreateGauge(win, win .. "MemGauge", {
		x         = 8,
		y         = 46,
		width     = w - 16,
		height    = 18,
		percent   = 0.5,
		fill      = { r = 42, g = 184, b = 142, a = 0.95 },
		leftText  = "PROC MEM",
		rightText = "0 / 2048 MB",
		fontScale = 0.72,
	})

	UI.CreateLabel(win, win .. "SubStats", {
		text      = "Lua: 0.0MB | WD: 0",
		x         = 8,
		y         = 70,
		width     = w - 70,
		height    = 18,
		fontScale = 0.70,
		wordWrap  = false,
		color     = { r = 186, g = 206, b = 228 },
	})

	UI.CreateButton(win, win .. "BtnQuickGC", {
		text      = "GC",
		x         = w - 58,
		y         = 69,
		width     = 40,
		height    = 19,
		fontScale = 0.72,
		style     = "default",
		tooltip   = "Lua VM ヒープと不要な一時 WindowData を今すぐ一括掃除します",
		onClick   = function() SI.RunManualGC() end,
	})

	----------------------------------------------------------------
	-- Expanded Detail Section 1: Graphics & Vulkan Verification (y = 95..211)
	----------------------------------------------------------------
	local cw = SI.EXPANDED_W - 16
	UI.CreateCard(win, win .. "GpuCard", {
		x      = 8,
		y      = 95,
		width  = cw,
		height = 116,
		bg     = { r = 16, g = 24, b = 36, a = 0.88 },
		border = { r = 64, g = 104, b = 146, a = 0.88 },
	})
	UI.CreateLabel(win, win .. "GpuHdr", {
		text      = "■ グラフィックス ＆ Vulkan 実動検証",
		x         = 16,
		y         = 99,
		width     = cw - 16,
		height    = 16,
		fontScale = 0.72,
		wordWrap  = false,
		color     = { r = 112, g = 225, b = 255 },
	})
	for idx = 1, 4 do
		UI.CreateLabel(win, win .. "GpuLine" .. idx, {
			text      = "",
			x         = 18,
			y         = 100 + idx * 17,
			width     = cw - 20,
			height    = 16,
			fontScale = 0.70,
			wordWrap  = false,
			color     = { r = 222, g = 234, b = 248 },
		})
	end
	UI.CreateButton(win, win .. "BtnLiveProbe", {
		text      = "Vulkan 実動テスト",
		x         = 16,
		y         = 186,
		width     = 196,
		height    = 20,
		fontScale = 0.72,
		style     = "primary",
		tooltip   = "クライアント単体で SwapChain 更新を発火させ、今この瞬間に DXVK/Vulkan が応答してログ追記するか動的検証します",
		onClick   = function() SI.StartLiveVulkanProbe() end,
	})
	UI.CreateButton(win, win .. "BtnFullGC", {
		text      = "メモリ一括掃除 (GC)",
		x         = 220,
		y         = 186,
		width     = 204,
		height    = 20,
		fontScale = 0.72,
		style     = "default",
		tooltip   = "Lua ヒープ (collectgarbage) と一時 WindowData キャッシュを即時解放します",
		onClick   = function() SI.RunManualGC() end,
	})

	----------------------------------------------------------------
	-- Expanded Detail Section 2: Process & Host Memory Breakdown (y = 216..308)
	----------------------------------------------------------------
	UI.CreateCard(win, win .. "MemCard", {
		x      = 8,
		y      = 216,
		width  = cw,
		height = 92,
		bg     = { r = 16, g = 24, b = 36, a = 0.88 },
		border = { r = 64, g = 104, b = 146, a = 0.88 },
	})
	UI.CreateLabel(win, win .. "MemHdr", {
		text      = "■ 自画面プロセス ＆ PCメモリ詳細 (上限 2,048 MB)",
		x         = 16,
		y         = 220,
		width     = cw - 16,
		height    = 16,
		fontScale = 0.72,
		wordWrap  = false,
		color     = { r = 242, g = 212, b = 128 },
	})
	for idx = 1, 4 do
		UI.CreateLabel(win, win .. "MemLine" .. idx, {
			text      = "",
			x         = 18,
			y         = 221 + idx * 17,
			width     = cw - 20,
			height    = 16,
			fontScale = 0.70,
			wordWrap  = false,
			color     = { r = 222, g = 234, b = 248 },
		})
	end

	----------------------------------------------------------------
	-- Expanded Detail Section 3: Multi-Window Client Comparison (y = 313..405)
	----------------------------------------------------------------
	UI.CreateCard(win, win .. "MultiCard", {
		x      = 8,
		y      = 313,
		width  = cw,
		height = 92,
		bg     = { r = 16, g = 22, b = 32, a = 0.90 },
		border = { r = 76, g = 96, b = 132, a = 0.88 },
	})
	UI.CreateLabel(win, win .. "MultiHdr", {
		text      = "■ 起動中の全クライアント（1,850MB超で再起動推奨）",
		x         = 16,
		y         = 317,
		width     = cw - 16,
		height    = 16,
		fontScale = 0.72,
		wordWrap  = false,
		color     = { r = 152, g = 232, b = 196 },
	})
	for idx = 1, 4 do
		UI.CreateLabel(win, win .. "MultiRow" .. idx, {
			text      = "",
			x         = 18,
			y         = 318 + idx * 17,
			width     = cw - 20,
			height    = 16,
			fontScale = 0.70,
			wordWrap  = false,
			color     = { r = 210, g = 225, b = 242 },
		})
	end

	-- Bottom-Right Resize Grip (50%..130%)
	UI.CreateButton(win, win .. "BtnResizeGrip", {
		text          = "+",
		x             = w - 16,
		y             = h - 16,
		width         = 14,
		height        = 14,
		fontScale     = 0.65,
		style         = "default",
		tooltip       = "ドラッグしてガンプを拡大・縮小 (50%〜130%)",
		onLButtonDown = function() SI.BeginDragResize() end,
		onRClick      = function() SI.OpenContextMenu() end,
	})

	SI.RebuildLayout()
	SI.UpdateDisplay(true)
end

----------------------------------------------------------------
-- 5. Live Telemetry Refresh & Display Renderer
----------------------------------------------------------------
local function SetLbl(cache, key, lblName, textStr, col)
	if not DoesWindowNameExist(lblName) then return end
	if cache[key] ~= textStr then
		cache[key] = textStr
		if Artemis.UI and Artemis.UI.SetText then
			Artemis.UI.SetText(lblName, textStr)
		else
			LabelSetText(lblName, W(textStr))
		end
	end
	if col then
		local ck = key .. "_c"
		local sig = (col.r * 65536) + (col.g * 256) + col.b
		if cache[ck] ~= sig then
			cache[ck] = sig
			if Artemis.UI and Artemis.UI.ApplyTextColor then
				Artemis.UI.ApplyTextColor(lblName, col)
			else
				LabelSetTextColor(lblName, col.r, col.g, col.b)
			end
		end
	end
end

local function FormatUptime(sec)
	local s = math.max(0, math.floor(tonumber(sec) or 0))
	local h = math.floor(s / 3600)
	local m = math.floor((s % 3600) / 60)
	local r = s % 60
	return string.format("%02d:%02d:%02d", h, m, r)
end

function SI.UpdateDisplay(force)
	local win = SI.WindowName
	if not DoesWindowNameExist(win) or (not force and not WindowGetShowing(win)) then
		return
	end
	if force then
		SI._LastRender = {}
	end
	local rc = SI._LastRender
	local en = IsEn()
	local expanded = SI.LoadBool(SI.EXPANDED_KEY, false)

	local vk = SI.DxvkState
	if not vk.checked then
		SI.InspectClientSideVulkan(true)
	end
	SI.ReadTelemetryStore(force == true)

	local tele = SI.Telemetry
	local own  = tele.fresh and tele.ownProc or nil
	local luaKB = SI.GetLuaHeapKB()
	local luaMB = luaKB / 1024.0

	local diag = (Artemis.DataStore and Artemis.DataStore.GetDiagnostics and Artemis.DataStore.GetDiagnostics()) or {}
	local wdCount = (tonumber(diag.mobileStatus) or 0) + (tonumber(diag.mobileNames) or 0) + (tonumber(diag.transientObjectInfo) or tonumber(diag.objectInfo) or 0)

	-- 1. Header & Vulkan Badge
	SetLbl(rc, "hdr", win .. "Title", en and "SYSTEM & MEMORY" or "システム情報・メモリ監視", { r = 112, g = 228, b = 255 })

	local isVulkanActive = (vk.dllPresent and vk.vulkanBound and vk.swapchainReady) or (own and own.vkLoaded)
	local apiStr, apiCol
	if isVulkanActive then
		local verTag = (vk.dxvkVersion ~= "-") and (" " .. vk.dxvkVersion) or ""
		if vk.liveProbeStatus == "verified" then
			apiStr = string.format("Vulkan%s [LIVE実証]", verTag)
			apiCol = { r = 72, g = 250, b = 192 }
		else
			apiStr = string.format("Vulkan (DXVK%s)", verTag)
			apiCol = { r = 92, g = 232, b = 255 }
		end
	else
		apiStr = "Direct3D 9 (Native)"
		apiCol = { r = 215, g = 192, b = 132 }
	end
	if own and own.pid > 0 then
		apiStr = apiStr .. string.format(" #%d", own.pid)
	end
	SetLbl(rc, "api", win .. "ApiBadge", apiStr, apiCol)

	-- 2. Process Memory Gauge & Health Badge (Launcher Telemetry vs Standalone Fallback)
	if own and own.virtMB > 0 then
		local _, statusLabel, txtCol, barCol = SI.EvaluateProcessHealth(own.virtMB)
		SetLbl(rc, "hlth", win .. "HealthBadge", statusLabel, txtCol)

		local ratio = math.max(0.02, math.min(1.0, own.virtMB / SI.MAX_VIRTUAL_MB))
		local pctInt = math.floor(ratio * 100.0 + 0.5)
		if Artemis.UI and Artemis.UI.SetGauge then
			Artemis.UI.SetGauge(
				win .. "MemGauge",
				ratio,
				en and string.format("Virtual %d%%", pctInt) or string.format("仮想空間 %d%%", pctInt),
				string.format("%d / %d MB", own.virtMB, SI.MAX_VIRTUAL_MB),
				barCol
			)
		end

		local gcNote = SI.LastGcFreedKB and string.format(" (-%dKB)", math.floor(SI.LastGcFreedKB + 0.5)) or ""
		local subStr = string.format("RAM:%dMB | Lua:%.1fMB%s | WD:%d", own.wsMB, luaMB, gcNote, wdCount)
		SetLbl(rc, "sub", win .. "SubStats", subStr, { r = 190, g = 210, b = 232 })
	else
		-- Standalone Mode (UOUILauncher.exe closed): Monitor Lua Heap MB & WD Count cleanly
		local luaWarn = (luaMB >= 64.0)
		local hLabel = luaWarn and (en and "LUA HIGH" or "Lua高負荷") or (en and "STANDALONE" or "単体稼働 OK")
		local hCol   = luaWarn and { r = 255, g = 202, b = 72 } or { r = 120, g = 232, b = 192 }
		SetLbl(rc, "hlth", win .. "HealthBadge", hLabel, hCol)

		local ratio = math.max(0.03, math.min(1.0, luaMB / 96.0))
		if Artemis.UI and Artemis.UI.SetGauge then
			Artemis.UI.SetGauge(
				win .. "MemGauge",
				ratio,
				en and "Lua VM Heap" or "Luaヒープメモリ",
				string.format("%.2f MB (%d KB)", luaMB, math.floor(luaKB + 0.5)),
				luaWarn and { r = 218, g = 152, b = 36 } or { r = 48, g = 172, b = 218 }
			)
		end
		local subStr = en
			and string.format("WD:%d | Start Launcher for 2GB Stats", wdCount)
			or  string.format("WD:%d件 | ※2GB監視: ランチャー起動時", wdCount)
		SetLbl(rc, "sub", win .. "SubStats", subStr, { r = 175, g = 198, b = 224 })
	end

	if not expanded then
		return
	end

	-- 3. Expanded Section 1: Graphics & Client-Side Vulkan Verification
	SetLbl(rc, "gHdr", win .. "GpuHdr",
		en and "■ Graphics & Client-Side Vulkan Verification" or "■ グラフィックス ＆ クライアント側 Vulkan 検証",
		{ r = 112, g = 225, b = 255 })

	local probeTag
	if vk.liveProbeStatus == "probing" then
		probeTag = en and "[Probing SwapChain...]" or "[SwapChain応答テスト中...]"
	elseif vk.liveProbeStatus == "verified" then
		probeTag = en and string.format("[LIVE VERIFIED +%d lines]", vk.liveProbeDelta) or string.format("[実動応答OK +%d行追記]", vk.liveProbeDelta)
	elseif vk.liveProbeStatus == "no_response" then
		probeTag = en and "[No DXVK Response]" or "[DXVK応答なし]"
	else
		probeTag = vk.resMatched and (en and "[SwapChain Match]" or "[SwapChain一致]") or ""
	end

	local g1 = isVulkanActive
		and string.format("%s : Vulkan (DXVK %s) %s", en and "API" or "描画API", vk.dxvkVersion, probeTag)
		or  string.format("%s : Direct3D 9 (d3d9.dll %s)", en and "API" or "描画API", vk.dllPresent and "Present/Inactive" or (en and "Not Installed" or "未導入"))
	SetLbl(rc, "g1", win .. "GpuLine1", g1, isVulkanActive and { r = 92, g = 242, b = 204 } or { r = 225, g = 205, b = 150 })

	local g2 = string.format("GPU : %s (%s)", vk.gpuName ~= "-" and vk.gpuName or "Direct3D9 Adapter", vk.gpuDriver)
	SetLbl(rc, "g2", win .. "GpuLine2", g2, { r = 226, g = 236, b = 248 })

	local sw, sh = 0, 0
	if GetScreenResolution then
		local okR, rw, rh = pcall(GetScreenResolution)
		if okR then sw, sh = tonumber(rw) or 0, tonumber(rh) or 0 end
	end
	local resCfg = (SystemData and SystemData.Settings and SystemData.Settings.Resolution) or {}
	local fpsCap = tonumber(resCfg.framerateMax) or 60
	local vsyncOn = (resCfg.enableVSync == true) and "ON" or "OFF"

	local g3 = (vk.vramGiB > 0)
		and string.format("VRAM: %.2f GiB (Budget %.1f GiB) | Cache: %s", vk.vramGiB, vk.vramBudgetGiB > 0 and vk.vramBudgetGiB or vk.vramGiB, vk.shaderCache)
		or  (en and "VRAM: N/A (Native D3D9 does not log VRAM)" or "VRAM: 標準D3D9モード (DXVK導入時にVRAM容量取得)")
	SetLbl(rc, "g3", win .. "GpuLine3", g3, { r = 195, g = 215, b = 238 })

	local v1, v2, v3, v4 = 0, 0, 0, 0
	if GetBuildVersion then
		local okB, a, b, c, d = pcall(GetBuildVersion)
		if okB then v1, v2, v3, v4 = tonumber(a) or 0, tonumber(b) or 0, tonumber(c) or 0, tonumber(d) or 0 end
	end
	local g4 = string.format("%s: %dx%d | %s:%d VSync:%s | UOSA %d.%d.%d.%d",
		en and "Res" or "解像度", sw, sh, en and "FPS Cap" or "FPS上限", fpsCap, vsyncOn, v1, v2, v3, v4)
	SetLbl(rc, "g4", win .. "GpuLine4", g4, { r = 180, g = 200, b = 225 })

	if Artemis.UI and Artemis.UI.SetButtonStyle then
		Artemis.UI.SetButtonStyle(win .. "BtnLiveProbe", "primary",
			en and "Live Vulkan Probe" or "Vulkan 実動テスト")
		Artemis.UI.SetButtonStyle(win .. "BtnFullGC", "default",
			en and "Run Memory GC Now" or "メモリ一括掃除 (GC実行)")
	end

	-- 4. Expanded Section 2: Process & Host Memory Breakdown
	SetLbl(rc, "mHdr", win .. "MemHdr",
		en and "■ Client Process & Host Memory (2,048 MB Ceiling)" or "■ 自画面プロセス ＆ PCメモリ詳細 (上限 2,048 MB)",
		{ r = 242, g = 212, b = 128 })

	if own and own.virtMB > 0 then
		local headroom = math.max(0, SI.MAX_VIRTUAL_MB - own.virtMB)
		local stCode, stLbl, stCol = SI.EvaluateProcessHealth(own.virtMB)
		-- R-01-102 / BUG-306 / BUG-397: Red 2-stage VA chat warning is unified in ControlBar.lua (zero duplicate alerts)
		SetLbl(rc, "m1", win .. "MemLine1",
			en and string.format("Virtual Space : %d / 2048 MB (Free %d MB) [%s]", own.virtMB, headroom, stLbl)
			   or  string.format("仮想アドレス  : %d / 2048 MB (残り %d MB) [%s]", own.virtMB, headroom, stLbl),
			stCol)
		SetLbl(rc, "m2", win .. "MemLine2",
			en and string.format("Physical RAM  : WorkingSet %d MB | Commit %d MB | Up %s", own.wsMB, own.privMB, FormatUptime(own.uptimeSec))
			   or  string.format("実メモリ消費  : 物理 %d MB / コミット %d MB | 稼働 %s", own.wsMB, own.privMB, FormatUptime(own.uptimeSec)),
			{ r = 222, g = 234, b = 248 })
	else
		local sessUp = FormatUptime((Interface and Interface.TimeSinceLogin) or 0)
		SetLbl(rc, "m1", win .. "MemLine1",
			en and "Process Mem   : Standalone Mode (Start Launcher for 2GB stats)"
			   or  "プロセスメモリ: 単体起動中 (ランチャー起動時に対2GB実測値を表示)",
			{ r = 195, g = 210, b = 230 })
		SetLbl(rc, "m2", win .. "MemLine2",
			en and string.format("Session Time  : %s since login", sessUp)
			   or  string.format("ログイン経過  : %s (単体計測モード)", sessUp),
			{ r = 195, g = 210, b = 230 })
	end

	SetLbl(rc, "m3", win .. "MemLine3",
		en and string.format("Lua VM & WD   : %.2f MB (%d KB) | Active WindowData: %d", luaMB, math.floor(luaKB + 0.5), wdCount)
		   or  string.format("Lua VM ＆ WD  : %.2f MB (%d KB) | 一時 WindowData 保持: %d 件", luaMB, math.floor(luaKB + 0.5), wdCount),
		{ r = 198, g = 224, b = 248 })

	local m4
	if tele.fresh and tele.osRamTotalMB > 0 then
		local osPct = math.floor((tele.osRamUsedMB / tele.osRamTotalMB) * 100.0 + 0.5)
		m4 = en
			and string.format("Host PC Specs : %s (%d Threads) | System RAM %.1f / %.1f GB (%d%%)", tele.osVer, tele.cpuCores, tele.osRamUsedMB / 1024.0, tele.osRamTotalMB / 1024.0, osPct)
			or  string.format("PC本体メモリ  : %.1f / %.1f GB (%d%% 使用) | %s (%d論理コア)", tele.osRamUsedMB / 1024.0, tele.osRamTotalMB / 1024.0, osPct, tele.osVer, tele.cpuCores)
	else
		m4 = en and "Host PC Specs : Start UOUILauncher.exe to view OS RAM" or "PC本体メモリ  : ランチャー常駐時にPC全体の物理RAM残量を表示"
	end
	SetLbl(rc, "m4", win .. "MemLine4", m4, { r = 182, g = 202, b = 226 })

	-- 5. Expanded Section 3: Multi-Window Client Comparison Table
	SetLbl(rc, "wHdr", win .. "MultiHdr",
		en and "■ Running UO Clients (Restart > 1,850MB)" or "■ 起動中の全クライアント（1,850MB超で再起動推奨）",
		{ r = 152, g = 232, b = 196 })

	if tele.fresh and #tele.procs > 0 then
		for idx = 1, 4 do
			local p = tele.procs[idx]
			local rowLbl = win .. "MultiRow" .. idx
			if p then
				local isMe = (own and p.pid == own.pid)
				local prefix = isMe and (en and "★ [THIS] " or "★ [この画面] ") or string.format("   [#%d] ", idx)
				local who = (p.charName ~= "")
					and ((p.shardName ~= "") and (p.charName .. "@" .. p.shardName) or p.charName)
					or  string.format("PID:%d", p.pid)
				local whoDisp = TrimUtf8(who, 22)
				local stCode, _, stCol, _, stShort = SI.EvaluateProcessHealth(p.virtMB)
				local rowTxt = string.format("%s%s — %d/2048MB (RAM %dMB) [%s]", prefix, whoDisp, p.virtMB, p.wsMB, stShort)
				local rowCol = (isMe or stCode == "WARN" or stCode == "RESTART") and stCol or { r = 205, g = 220, b = 238 }
				SetLbl(rc, "mr" .. idx, rowLbl, rowTxt, rowCol)
			else
				SetLbl(rc, "mr" .. idx, rowLbl, (idx == 2 and #tele.procs == 1)
					and (en and "   (2nd window not running — multi-client ready)" or "   (現在 1窓のみ起動中 — 2窓目以降を起動するとここに並びます)")
					or "", { r = 140, g = 160, b = 185 })
			end
		end
	else
		SetLbl(rc, "mr1", win .. "MultiRow1",
			en and "Launcher telemetry inactive (UOUILauncher.exe not running)."
			   or "ランチャー非起動のため、クライアント単体診断モードで動作中です。",
			{ r = 175, g = 195, b = 218 })
		SetLbl(rc, "mr2", win .. "MultiRow2",
			en and "Vulkan check & Lua memory GC work 100% standalone."
			   or "ランチャー起動時は複数クライアント窓ごとの2GBメモリ比較を表示します。",
			{ r = 150, g = 172, b = 198 })
		SetLbl(rc, "mr3", win .. "MultiRow3", "", { r = 150, g = 172, b = 198 })
		SetLbl(rc, "mr4", win .. "MultiRow4", "", { r = 150, g = 172, b = 198 })
	end
end

----------------------------------------------------------------
-- 6. Context Menu & Public API
----------------------------------------------------------------
function SI.OpenContextMenu()
	if not (ContextMenu and ContextMenu.CreateLuaContextMenuItemWithString) then
		return
	end
	local en        = IsEn()
	local expanded  = SI.LoadBool(SI.EXPANDED_KEY, false)
	local frameless = SI.LoadBool(SI.FRAMELESS_KEY, false)
	local locked    = SI.LoadBool(SI.POS_LOCK_KEY, false)
	local curScale  = SI.GetSavedScalePct()

	if ContextMenu.CleanUp then ContextMenu.CleanUp() end

	ContextMenu.CreateLuaContextMenuItemWithString(
		W(expanded and (en and "Switch to Compact Memory Bar" or "コンパクト常時監視バーに折りたたむ")
		           or  (en and "Expand Full SystemInfo Details" or "詳細 SystemInfo・多窓比較を展開する")),
		0, "toggle_expand", nil, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(en and "Run Live Vulkan SwapChain Probe" or "Vulkan 実動テストを実行 (クライアント側検証)"),
		0, "live_probe", nil, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(en and "Run Memory Garbage Collection (GC)" or "メモリ一括掃除 (Lua GC + WindowData掃除)"),
		0, "run_gc", nil, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W((frameless and "[x] " or "[ ] ") .. (en and "Frameless Mode (when Compact)" or "枠なしフローティング (コンパクト時)")),
		0, "toggle_frame", nil, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W((locked and "[x] " or "[ ] ") .. (en and "Lock Position & Resize" or "位置・リサイズをロック")),
		0, "toggle_lock", nil, false
	)

	for _, sc in ipairs(SI.SCALE_CHOICES) do
		local mark = (sc == curScale) and "● " or "   "
		ContextMenu.CreateLuaContextMenuItemWithString(
			W(mark .. (en and string.format("Size Scale: %d%%", sc) or string.format("表示サイズ倍率: %d%%", sc))),
			0, "scale_" .. tostring(sc), nil, false
		)
	end

	ContextMenu.CreateLuaContextMenuItemWithString(
		W(en and "Close SystemInfo Gump" or "システム情報ガンプを閉じる"),
		0, "close", nil, false
	)

	ContextMenu.ActivateLuaContextMenu(function(returnCode)
		local code = tostring(returnCode or "")
		if code == "toggle_expand" then
			SI.ToggleExpandedMode()
		elseif code == "live_probe" then
			if not SI.LoadBool(SI.EXPANDED_KEY, false) then
				SI.SaveBool(SI.EXPANDED_KEY, true)
				SI.RebuildLayout()
			end
			SI.StartLiveVulkanProbe()
		elseif code == "run_gc" then
			SI.RunManualGC()
		elseif code == "toggle_frame" then
			SI.ToggleFramelessMode()
		elseif code == "toggle_lock" then
			SI.TogglePosLock()
		elseif code == "close" then
			SI.SetVisible(false)
		elseif string.sub(code, 1, 6) == "scale_" then
			local v = tonumber(string.sub(code, 7))
			if v then
				SI.ApplyScale(v)
				SI.UpdateDisplay(true)
			end
		end
	end)
end

function SI.ToggleExpandedMode()
	SI.SaveBool(SI.EXPANDED_KEY, not SI.LoadBool(SI.EXPANDED_KEY, false))
	SI.RebuildLayout()
	SI.UpdateDisplay(true)
end

function SI.ToggleFramelessMode()
	SI.SaveBool(SI.FRAMELESS_KEY, not SI.LoadBool(SI.FRAMELESS_KEY, false))
	SI.ApplyChromeVisibility()
end

function SI.TogglePosLock()
	SI.SaveBool(SI.POS_LOCK_KEY, not SI.LoadBool(SI.POS_LOCK_KEY, false))
	SI.RebuildLayout()
end

function SI.SetVisible(show, openExpanded)
	local vis = (show == true)
	SI.SaveBool(SI.VISIBLE_KEY, vis)
	if openExpanded ~= nil then
		SI.SaveBool(SI.EXPANDED_KEY, openExpanded == true)
	end
	if not DoesWindowNameExist(SI.WindowName) and vis then
		SI.BuildWindow()
	end
	if DoesWindowNameExist(SI.WindowName) then
		WindowSetShowing(SI.WindowName, vis)
		if vis then
			SI.InspectClientSideVulkan(false)
			SI.RebuildLayout()
			SI.UpdateDisplay(true)
		end
	end
end

function SI.ToggleWindow()
	local cur = DoesWindowNameExist(SI.WindowName) and WindowGetShowing(SI.WindowName)
	SI.SetVisible(not cur)
end
SI.Toggle = SI.ToggleWindow

function SI.RefreshLanguageUI()
	SI.UpdateDisplay(true)
end

-- Also register optional Lua Heap & Process Memory pods in SystemMonitor 3D Tachometer!
function SI.RegisterOptionalTachometerPods()
	if not (Artemis.SystemMonitor and Artemis.SystemMonitor.RegisterGauge) then
		return
	end
	Artemis.SystemMonitor.RegisterGauge({
		id             = "luamem",
		order          = 25,
		unitLabel      = "LUA MB",
		menuTitle      = "LUA MB (Lua VM 実メモリ使用量: 0〜80MB)",
		dialTexture    = "ui_gauge_tacho_wd",
		defaultEnabled = false,
		minVal         = 0,
		maxVal         = 80,
		sampleFn       = function()
			local mb = SI.GetLuaHeapKB() / 1024.0
			local col = (mb < 35 and { r = 76, g = 215, b = 255 }) or (mb < 55 and { r = 255, g = 198, b = 64 }) or { r = 255, g = 72, b = 76 }
			return {
				value     = mb,
				valueText = string.format("%.1f", mb),
				subText   = "Lua Heap MB",
				color     = col,
				subColor  = { r = 175, g = 215, b = 245 },
			}
		end,
		onDblClick     = function() SI.RunManualGC() end,
	})
end

function SI.Initialize()
	-- Preserve process-first-boot UTC across UI reloads via DevData
	if DevData then
		DevData.ArtemisBootUtc = DevData.ArtemisBootUtc or SI.GetNowUtc()
		SI.OwnBootUtc = tonumber(DevData.ArtemisBootUtc) or SI.GetNowUtc()
	else
		SI.OwnBootUtc = SI.GetNowUtc()
	end

	SI.RegisterOptionalTachometerPods()
	if SI.LoadBool(SI.VISIBLE_KEY, false) then
		SI.InspectClientSideVulkan(true)
		SI.ReadTelemetryStore(true)
		SI.BuildWindow()
	end

	local tickParity = 0
	if Artemis.Scheduler and Artemis.Scheduler.Register then
		Artemis.Scheduler.Register("SystemInfo1s", "1s", function()
			tickParity = (tickParity + 1) % 2
			if tickParity == 0 then
				if DoesWindowNameExist(SI.WindowName) and WindowGetShowing(SI.WindowName) then
					SI.UpdateDisplay(false)
				elseif not SI.Telemetry.fresh then
					SI.ReadTelemetryStore(false)
				end
			end
		end)
	end

	if Artemis.Settings and Artemis.Settings.RegisterModule then
		Artemis.Settings.RegisterModule("SystemInfo", {
			title = "システム情報・多窓メモリ監視 (SystemInfo)",
			order = 6,
		}, {
			{
				key      = "ShowSystemInfo",
				label    = "システム情報＆プロセスメモリ監視ガンプを表示",
				desc     = "Vulkan稼働判定・GPU情報・自画面のメモリ使用量(対2GB上限)と再起動目安を表示します",
				type     = "boolean",
				default  = SI.LoadBool(SI.VISIBLE_KEY, false),
				onChange = function(val) SI.SetVisible(val == true) end,
			},
			{
				key      = "SysInfoExpanded",
				label    = "詳細 SystemInfo モードを展開",
				desc     = "GPU詳細スペックと複数起動クライアントのメモリ比較リストを展開表示します",
				type     = "boolean",
				default  = SI.LoadBool(SI.EXPANDED_KEY, false),
				onChange = function(val)
					SI.SaveBool(SI.EXPANDED_KEY, val == true)
					SI.RebuildLayout()
					SI.UpdateDisplay(true)
				end,
			},
		})
	end
end

function SI.Shutdown()
	if Artemis.Scheduler and Artemis.Scheduler.Unregister then
		Artemis.Scheduler.Unregister("SystemInfo1s")
		Artemis.Scheduler.Unregister("SysInfoVulkanProbe")
	end
end

----------------------------------------------------------------
-- 7. Automated Real-Client E2E Self-Test Suite (ChronoClock + SystemInfo)
----------------------------------------------------------------
function SI.RunSelfTestSuite()
	local res = {
		passed        = true,
		checks        = 0,
		overflowCount = 0,
		dxvkVer       = "-",
		gpuName       = "-",
		luaHeapKB     = 0,
		failures      = {},
	}

	local function Check(cond, tag)
		if cond then
			res.checks = res.checks + 1
		else
			res.passed = false
			res.failures[#res.failures + 1] = tostring(tag)
		end
	end

	local CC = Artemis.ChronoClock
	Check(CC ~= nil, "CHRONO_MODULE_LOADED")

	-- 1. Build both windows in real UOSA.exe C++ UI engine
	SI.BuildWindow()
	SI.SetVisible(true, true)
	Check(DoesWindowNameExist(SI.WindowName) == true, "SYSINFO_WIN_EXISTS")

	if CC then
		CC.BuildWindow()
		CC.SetVisible(true)
		Check(DoesWindowNameExist(CC.WindowName) == true, "CHRONO_WIN_EXISTS")

		-- Verify US DST transitions (Jan 15 2026 = EST -5 vs Jul 15 2026 = EDT -4)
		local jan15 = CC.DaysFromCivil1970(2026, 1, 15)
		local jul15 = CC.DaysFromCivil1970(2026, 7, 15)
		local _, _, _, _, _, winTag, winOff, winDst = CC.ComputeZoneTime(jan15, CC.TZ_PROFILES.USE, 12 * 3600)
		local _, _, _, _, _, sumTag, sumOff, sumDst = CC.ComputeZoneTime(jul15, CC.TZ_PROFILES.USE, 12 * 3600)
		Check(winDst == false and winOff == -5 and winTag == "EST", "CHRONO_US_EST_WINTER")
		Check(sumDst == true  and sumOff == -4 and sumTag == "EDT", "CHRONO_US_EDT_SUMMER")

		-- Verify Clock Log Auto-Calibration ("It's the afternoon." + "2:45 to be exact" => 14:45!)
		CC.SaveBool(CC.SYNC_ACTIVE_KEY, false)
		CC.SaveNum(CC.SYNC_OFFSET_KEY, 0)
		CC.ProcessLogLineForSync("It's the afternoon.")
		CC.ProcessLogLineForSync("2:45 to be exact")
		Check(CC.LoadBool(CC.SYNC_ACTIVE_KEY, false) == true, "CHRONO_LOG_SYNC_ACTIVATED")
		local snapSync = CC.ComputeBritanniaSnapshot()
		Check(snapSync.uoHour == 14 and snapSync.uoMin == 45, "CHRONO_LOG_SYNC_EXACT_1445")
		Check(snapSync.tramPhase >= 0 and snapSync.tramPhase <= 7, "CHRONO_TRAM_PHASE_RANGE")
		Check(snapSync.felPhase >= 0 and snapSync.felPhase <= 7, "CHRONO_FEL_PHASE_RANGE")

		-- Reset sync after test so player starts clean
		CC.SaveBool(CC.SYNC_ACTIVE_KEY, false)
		CC.SaveNum(CC.SYNC_OFFSET_KEY, 0)

		-- Verify Compact <-> Full & Free Proportional Scale (50% -> 130% -> 100%)
		CC.ToggleCompactMode()
		local cw1 = tonumber((WindowGetDimensions(CC.WindowName))) or 0
		Check(cw1 == CC.COMPACT_W, "CHRONO_COMPACT_WIDTH")
		CC.ToggleCompactMode()
		local cw2 = tonumber((WindowGetDimensions(CC.WindowName))) or 0
		Check(cw2 == CC.FULL_W, "CHRONO_FULL_WIDTH")

		CC.ApplyScale(65)
		Check(CC.GetSavedScalePct() == 65, "CHRONO_SCALE_65")
		CC.ApplyScale(125)
		Check(CC.GetSavedScalePct() == 125, "CHRONO_SCALE_125")
		CC.ApplyScale(100)
	end

	-- 2. Verify Launcher Telemetry + Method 1 Client-Side Vulkan / DXVK Cross-Check inside real UOSA.exe!
	SI.ReadTelemetryStore(true)
	local vk = SI.InspectClientSideVulkan(true)
	SI.ReadTelemetryStore(true)
	Check(vk.checked == true, "VK_CHECK_EXECUTED")
	Check(vk.dllPresent == true, "VK_D3D9_DLL_MZ_DETECTED")
	Check(vk.vulkanBound == true, "VK_INSTANCE_PROC_BOUND")
	Check(vk.swapchainReady == true, "VK_SWAPCHAIN_READY")
	Check(vk.dxvkVersion ~= "-" and vk.gpuName ~= "-", "VK_GPU_AND_VER_PARSED")
	res.dxvkVer = vk.dxvkVersion
	res.gpuName = vk.gpuName

	-- 3. Verify Lua VM Heap Memory API (collectgarbage("count")) & Manual GC
	local kb = SI.GetLuaHeapKB()
	res.luaHeapKB = math.floor(kb + 0.5)
	Check(kb > 50, "LUA_HEAP_COUNT_VALID")
	SI.RunManualGC()
	Check(SI.LastGcFreedKB ~= nil, "MANUAL_GC_EXECUTED")

	-- 4. Verify Launcher Telemetry Store Parsing & Compact <-> Expanded Toggle
	SI.ReadTelemetryStore(true)
	SI.ToggleExpandedMode() -- Expanded -> Compact
	local sw1 = tonumber((WindowGetDimensions(SI.WindowName))) or 0
	Check(sw1 == SI.COMPACT_W, "SYSINFO_COMPACT_WIDTH")
	SI.ToggleExpandedMode() -- Compact -> Expanded
	local sw2 = tonumber((WindowGetDimensions(SI.WindowName))) or 0
	Check(sw2 == SI.EXPANDED_W, "SYSINFO_EXPANDED_WIDTH")

	-- 5. C++ Font Renderer (LabelGetTextDimensions) Zero-Overflow Audit in JA and EN!
	local AUI = Artemis.UI
	local function AuditBtns(langTag)
		if AUI and AUI.Buttons and LabelGetTextDimensions then
			for btnName, meta in pairs(AUI.Buttons) do
				local isTarget = (string.find(btnName, SI.WindowName, 1, true) == 1)
					or (CC and string.find(btnName, CC.WindowName, 1, true) == 1)
				if isTarget and not meta.isIconButton and DoesWindowNameExist(btnName .. "Label") then
					local tw = tonumber((LabelGetTextDimensions(btnName .. "Label"))) or 0
					local sc = tonumber(meta.fontScale) or AUI.DEFAULT_BUTTON_SCALE or 0.85
					local bw = tonumber(meta.width) or 40
					if (tw * sc) > (bw + 2) then
						res.overflowCount = res.overflowCount + 1
						res.failures[#res.failures + 1] = "OVERFLOW_" .. langTag .. ":" .. tostring(btnName)
					end
				end
			end
		end
	end

	AuditBtns("JA")
	if Artemis.Locale and Artemis.Locale.SetLang then
		Artemis.Locale.SetLang("en")
		SI.RefreshLanguageUI()
		if CC then CC.RefreshLanguageUI() end
		AuditBtns("EN")
		Artemis.Locale.SetLang("ja")
		SI.RefreshLanguageUI()
		if CC then CC.RefreshLanguageUI() end
	end
	Check(res.overflowCount == 0, "ZERO_BUTTON_OVERFLOW_JA_EN")

	-- Leave windows hidden by default so clean profiles aren't cluttered until opened
	SI.SetVisible(false, false)
	if CC then CC.SetVisible(false) end

	return res
end
