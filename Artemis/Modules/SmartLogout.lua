----------------------------------------------------------------
-- Artemis Smart Logout & Session Lifecycle Controller
-- File: Modules/SmartLogout.lua
--
-- Built 100% in Lua via Artemis.UI (Zero XML!).
-- Features:
--   1. Smart Logout destination popup ([Character Select] /
--      [Shard Select] / [Account Select]) integrated with
--      ControlBar [LogOut] and MainMenu [LogOut].
--   2. Post-combat 120s logout cooldown integration
--      (Interface.CanLogout > Interface.TimeSinceLogin) with
--      live countdown gauge, 0s auto-logout reservation,
--      immediate cross-shard switch, and forced logout options.
--   3. Per-account persistent encrypted session bridge
--      (UserInterface/Artemis/artemis_session.dat + logs/ fallback,
--      UAC VirtualStore-safe & 2-window safe).
--   4. Idle Warning (0x53 statusCode == 7) modern popup with live
--      60s countdown gauge, 0xB8 silent keep-alive on [Continue]/[X],
--      1-click [Enable AFK Mode], and optional auto-response modes.
--   5. Network Disconnect / Error (GAMESERVER_CONNECT_LOST,
--      GAMESERVER_CONNECT_FAILED, statusCode == 9) modern modal with
--      automatic stale-popup cleanup and 1-click Smart Reconnect
--      ([Character Select] / [Shard Select] / [Account Select]).
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.SmartLogout = Artemis.SmartLogout or {}
Artemis.SessionGuard = Artemis.SmartLogout

local SL = Artemis.SmartLogout

SL.WindowName            = "ArtemisSmartLogoutWindow"
SL.IdleWarnWindowName    = "ArtemisIdleWarnWindow"
SL.DisconnectWindowName  = "ArtemisDisconnectWindow"
SL.SESSION_FILE           = "UserInterface/Artemis/artemis_session.dat"
SL.SESSION_FILE_FALLBACK  = "logs/artemis_session.dat"
SL.STREAMER_FILE          = "UserInterface/Artemis/artemis_streamer.dat"
SL.STREAMER_FILE_FALLBACK = "logs/StreamerLogin.dat"
SL.EXIT_REQ_FILE          = "UserInterface/Artemis/artemis_exit_req.dat"
SL.EXIT_REQ_FILE_FALLBACK = "logs/artemis_exit_req.dat"
SL.IDLE_WARN_MODE_KEY    = "Artemis_IdleWarnMode"
SL.DISCONNECT_STYLE_KEY  = "Artemis_DisconnectStyle"

SL.AutoLogoutTarget      = nil
SL.IsExitingGame         = false
SL._ExitSessionCleared   = false
SL._SafeExitPending      = false
SL._SafeExitDeadline     = 0
SL.OwnAccountKey         = ""
SL.OwnShardId            = -1
SL.OwnSession            = nil
SL.KnownDiskSessionsByKey = SL.KnownDiskSessionsByKey or {}
SL._LastBarKey           = nil
SL._LastPopupSec         = nil
SL._LastPopupMode        = nil

-- Idle Warning & Network Disconnect Runtime State
SL.IdleWarnMode          = "dialog" -- "dialog" | "auto_keepalive" | "auto_afk"
SL.DisconnectStyle       = "artemis" -- "artemis" | "standard"
SL.IdleWarnActive        = false
SL.IdleWarnIsPreview     = false
SL.IdleWarnExpireTime    = 0
SL._LastIdleGaugeSec     = nil
SL.LastIdleWarnTime      = -9999
SL.LastIdleWarnClock     = ""
SL.DisconnectReasonKind  = "lost"
SL.DisconnectClockStr    = ""
SL.DisconnectServerText  = ""

-- Shared 16-bit XOR cipher key (paired with Login/Modules/SmartRelogin.lua)
local SESSION_CIPHER_KEY = { 0x9B, 0x4E, 0xD7, 0x63, 0xA5, 0x2F, 0xC8, 0x81 }

----------------------------------------------------------------
-- 1. Bitwise XOR & ASCII Hex Encoding Helpers (2-Window Safe)
----------------------------------------------------------------
function SL.BitXor16(a, b)
	local res = 0
	local bitVal = 1
	for _ = 1, 16 do
		local ba = a % 2
		local bb = b % 2
		if ba ~= bb then
			res = res + bitVal
		end
		a = math.floor(a / 2)
		b = math.floor(b / 2)
		bitVal = bitVal * 2
		if a == 0 and b == 0 then
			break
		end
	end
	return res
end

function SL.NormalizeString(val)
	if val == nil then
		return ""
	end
	local s = ""
	if type(val) == "wstring" then
		if val == L"" then return "" end
		local ok, conv = pcall(WStringToString, val)
		s = (ok and type(conv) == "string") and conv or ""
	elseif type(val) == "string" then
		s = val
	else
		s = tostring(val)
	end
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	return s
end

function SL.SplitByPipe(str)
	local fields = {}
	if type(str) ~= "string" or str == "" then
		return fields
	end
	local len = string.len(str)
	local startPos = 1
	while startPos <= len + 1 do
		local sepPos = string.find(str, "|", startPos, true)
		if sepPos then
			fields[#fields + 1] = string.sub(str, startPos, sepPos - 1)
			startPos = sepPos + 1
		else
			fields[#fields + 1] = string.sub(str, startPos, len)
			break
		end
	end
	return fields
end

function SL.EncodePlainHex(str)
	if type(str) ~= "string" or str == "" then
		return "-"
	end
	local parts = {}
	for i = 1, string.len(str) do
		parts[i] = string.format("%02X", string.byte(str, i) or 0)
	end
	return table.concat(parts, "")
end

function SL.DecodePlainHex(hexStr)
	if type(hexStr) ~= "string" or hexStr == "" or hexStr == "-" then
		return ""
	end
	local len = string.len(hexStr)
	if len < 2 or (len % 2) ~= 0 then
		return ""
	end
	local chars = {}
	local idx = 0
	for pos = 1, len, 2 do
		local b = tonumber(string.sub(hexStr, pos, pos + 1), 16)
		if not b then
			return ""
		end
		idx = idx + 1
		chars[idx] = string.char(b)
	end
	return table.concat(chars, "")
end

function SL.EncryptWithSeed(plainStr, seed)
	if type(plainStr) ~= "string" or plainStr == "" then
		return "-"
	end
	local s = tonumber(seed) or 13579
	local parts = {}
	local len = string.len(plainStr)
	for i = 1, len do
		local code = string.byte(plainStr, i) or 0
		local k1 = SESSION_CIPHER_KEY[((i + s - 1) % #SESSION_CIPHER_KEY) + 1]
		local k2 = SESSION_CIPHER_KEY[((i * 5 + s) % #SESSION_CIPHER_KEY) + 1]
		local mask = ((k1 * 256) + k2 + (i * 43) + (s * 131)) % 65536
		local enc = SL.BitXor16(code, mask)
		parts[i] = string.format("%04X", enc)
	end
	return table.concat(parts, "")
end

function SL.GetNowTimestamp()
	if GetCurrentDateTime then
		local ok, ts = pcall(GetCurrentDateTime)
		if ok and type(ts) == "number" and ts > 0 then
			return math.floor(ts)
		end
	end
	return 0
end

----------------------------------------------------------------
-- 2. Session Store I/O (UserInterface/Artemis/artemis_session.dat + logs/ fallback)
----------------------------------------------------------------
function SL.ReadLinesFromSingleFile(logName, filePath)
	if not filePath or filePath == "" then return {} end
	if not (TextLogCreate and TextLogLoadFromFile and TextLogGetNumEntries and TextLogGetEntry and TextLogDestroy) then
		return {}
	end
	local out = {}
	pcall(TextLogDestroy, logName)
	pcall(TextLogCreate, logName, 512)
	pcall(TextLogSetEnabled, logName, true)
	pcall(TextLogLoadFromFile, logName, filePath)
	local okNum, count = pcall(TextLogGetNumEntries, logName)
	if okNum and type(count) == "number" and count > 0 then
		for i = 0, count - 1 do
			local okEntry, _, _, textW = pcall(TextLogGetEntry, logName, i)
			if okEntry and textW and textW ~= L"" then
				local lineStr = string.gsub(WStringToString(textW), "[\r\n]+$", "")
				if lineStr ~= "" then
					out[#out + 1] = lineStr
				end
			end
		end
	end
	pcall(TextLogDestroy, logName)
	return out
end

function SL.ReadRawLinesFromStore(logName, primaryPath, fallbackPath)
	local lines = SL.ReadLinesFromSingleFile(logName .. "P", primaryPath)
	if #lines > 0 then
		return lines, false
	end
	local fbLines = SL.ReadLinesFromSingleFile(logName .. "F", fallbackPath)
	return fbLines, (#fbLines > 0)
end

function SL.WriteRawLinesToStore(logName, primaryPath, fallbackPath, lines)
	if not (TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry and TextLogDestroy) then
		return false
	end

	local function writeOne(suffix, filePath)
		if not filePath or filePath == "" then return end
		local ln = logName .. suffix
		pcall(TextLogDestroy, ln)
		pcall(TextLogCreate, ln, 512)
		if TextLogSetShowTimestamp then pcall(TextLogSetShowTimestamp, ln, false) end
		if TextLogSetShowLogName then pcall(TextLogSetShowLogName, ln, false) end
		if TextLogSetShowFilterName then pcall(TextLogSetShowFilterName, ln, false) end
		pcall(TextLogSetEnabled, ln, true)
		pcall(TextLogClear, ln)
		pcall(TextLogSetIncrementalSaving, ln, true, filePath)
		for _, line in ipairs(lines) do
			pcall(TextLogAddEntry, ln, 1, StringToWString(line))
		end
		pcall(TextLogDestroy, ln)
	end

	writeOne("P", primaryPath)
	writeOne("F", fallbackPath)
	return true
end

function SL.ParseSessionLines(rawLines)
	local entries = {}
	local lastMeta = { key = "", shardId = -1 }
	local latestTs = 0

	for _, rawLine in ipairs(rawLines or {}) do
		local markerPos = string.find(rawLine, "ASS|", 1, true)
		if markerPos then
			local payload = string.sub(rawLine, markerPos + 4)
			payload = string.gsub(payload, "[\r\n%s]+$", "")
			local fields = SL.SplitByPipe(payload)
			local recType = fields[1]
			if recType == "RESET" then
				entries = {}
				lastMeta = { key = "", shardId = -1 }
				latestTs = 0
			elseif recType == "LAST" then
				lastMeta.key = SL.DecodePlainHex(fields[2])
				lastMeta.shardId = tonumber(fields[3]) or -1
			elseif recType == "SESS" then
				local acctKey = SL.DecodePlainHex(fields[2])
				local seed = tonumber(fields[3]) or 0
				local cipherHex = fields[4] or "-"
				local realIdHex = fields[5] or "-"
				local nextTarget = fields[6] or "NONE"
				local targetShardId = tonumber(fields[7]) or -1
				local updatedAt = tonumber(fields[8]) or 0
				if acctKey ~= "" and seed > 0 and cipherHex ~= "-" then
					entries[acctKey] = {
						key           = acctKey,
						seed          = seed,
						cipherHex     = cipherHex,
						realIdHex     = realIdHex,
						nextTarget    = nextTarget,
						targetShardId = targetShardId,
						updatedAt     = updatedAt,
					}
					if updatedAt > latestTs then
						latestTs = updatedAt
					end
				end
			end
		end
	end

	return entries, lastMeta, latestTs
end

function SL.ReadMergedSessionFromDisk()
	local pLines = SL.ReadLinesFromSingleFile("ArtemisSessIGLoadP", SL.SESSION_FILE)
	local fLines = SL.ReadLinesFromSingleFile("ArtemisSessIGLoadF", SL.SESSION_FILE_FALLBACK)

	local pEntries, pMeta, pTs = SL.ParseSessionLines(pLines)
	local fEntries, fMeta, fTs = SL.ParseSessionLines(fLines)

	local entries = {}
	local differed = ((#pLines == 0 and #fLines > 0) or (#fLines == 0 and #pLines > 0))

	for k, pRec in pairs(pEntries) do
		local fRec = fEntries[k]
		if fRec and (tonumber(fRec.updatedAt) or 0) > (tonumber(pRec.updatedAt) or 0) then
			entries[k] = fRec
			differed = true
		else
			entries[k] = pRec
		end
	end
	for k, fRec in pairs(fEntries) do
		if not entries[k] then
			entries[k] = fRec
			differed = true
		end
	end

	-- Merge in-RAM session cache if primary file was temporarily locked (#pLines == 0)
	-- or for this window's own authenticated account, while respecting explicit deletions on Login UI.
	for k, kRec in pairs(SL.KnownDiskSessionsByKey) do
		if k ~= "" and (#pLines == 0 or k == SL.OwnAccountKey) then
			local cur = entries[k]
			if not cur then
				entries[k] = kRec
				differed = true
			elseif (tonumber(kRec.updatedAt) or 0) > (tonumber(cur.updatedAt) or 0) then
				entries[k] = kRec
				differed = true
			end
		end
	end
	if #pLines > 0 then
		SL.KnownDiskSessionsByKey = {}
	end
	for k, rec in pairs(entries) do
		if k ~= "" and type(rec) == "table" and rec.cipherHex and rec.cipherHex ~= "-" then
			SL.KnownDiskSessionsByKey[k] = rec
		end
	end

	local lastMeta = { key = "", shardId = -1 }
	if fTs > pTs and fMeta.key ~= "" then
		lastMeta = fMeta
	elseif pMeta.key ~= "" then
		lastMeta = pMeta
	elseif fMeta.key ~= "" then
		lastMeta = fMeta
	end

	return entries, lastMeta, differed
end

function SL.LoadSessionStore()
	local entries, lastMeta, differed = SL.ReadMergedSessionFromDisk()

	if differed and (lastMeta.key ~= "" or next(entries) ~= nil) then
		SL.SaveSessionStore(entries, lastMeta)
	end

	return entries, lastMeta
end

function SL.SaveSessionStore(entries, lastMeta)
	local diskEntries, diskMeta = SL.ReadMergedSessionFromDisk()
	local mergedEntries = {}

	for k, dRec in pairs(diskEntries) do
		if k ~= "" then
			mergedEntries[k] = dRec
		end
	end
	if type(entries) == "table" then
		for k, rec in pairs(entries) do
			if type(k) == "string" and k ~= "" and type(rec) == "table" and rec.cipherHex and rec.cipherHex ~= "-" then
				mergedEntries[k] = rec
			end
		end
	end

	local finalMeta = lastMeta
	if (not finalMeta or not finalMeta.key or finalMeta.key == "")
		and diskMeta and diskMeta.key ~= "" and next(mergedEntries) ~= nil then
		finalMeta = diskMeta
	end

	local lines = { "ASS|RESET|1" }

	if finalMeta and type(finalMeta.key) == "string" and finalMeta.key ~= "" then
		lines[#lines + 1] = string.format(
			"ASS|LAST|%s|%d",
			SL.EncodePlainHex(finalMeta.key),
			tonumber(finalMeta.shardId) or -1
		)
	end

	local keys = {}
	for k, rec in pairs(mergedEntries) do
		if type(k) == "string" and k ~= "" and type(rec) == "table" and rec.cipherHex and rec.cipherHex ~= "-" then
			table.insert(keys, k)
		end
	end
	table.sort(keys)
	for _, k in ipairs(keys) do
		local rec = mergedEntries[k]
		SL.KnownDiskSessionsByKey[k] = rec
		lines[#lines + 1] = string.format(
			"ASS|SESS|%s|%d|%s|%s|%s|%d|%d",
			SL.EncodePlainHex(k),
			tonumber(rec.seed) or 13579,
			tostring(rec.cipherHex or "-"),
			tostring(rec.realIdHex or "-"),
			tostring(rec.nextTarget or "NONE"),
			tonumber(rec.targetShardId) or -1,
			tonumber(rec.updatedAt) or 0
		)
	end
	lines[#lines + 1] = "ASS|END|1"

	return SL.WriteRawLinesToStore(
		"ArtemisSessWriterIG",
		SL.SESSION_FILE,
		SL.SESSION_FILE_FALLBACK,
		lines
	)
end

function SL.ResolveCurrentWindowIdentity()
	local userKey = ""
	local shardId = -1

	if UserData and UserData.Settings and UserData.Settings.Login then
		userKey = SL.NormalizeString(UserData.Settings.Login.lastUserName)
		if UserData.Settings.Login.lastShardSelected ~= nil then
			shardId = tonumber(UserData.Settings.Login.lastShardSelected) or -1
		end
	end

	return userKey, shardId
end

function SL.CopyRecord(rec)
	if type(rec) ~= "table" then return nil end
	return {
		key           = rec.key,
		seed          = rec.seed,
		cipherHex     = rec.cipherHex,
		realIdHex     = rec.realIdHex,
		nextTarget    = rec.nextTarget or "NONE",
		targetShardId = tonumber(rec.targetShardId) or -1,
		updatedAt     = tonumber(rec.updatedAt) or 0,
	}
end

function SL.PersistOwnSessionTarget(nextTarget)
	local entries, lastMeta = SL.LoadSessionStore()
	local curKey, curShard = SL.ResolveCurrentWindowIdentity()
	if curKey == "" then
		curKey = SL.OwnAccountKey ~= "" and SL.OwnAccountKey or (lastMeta and lastMeta.key or "")
	end
	if curShard < 0 then
		curShard = (SL.OwnShardId >= 0) and SL.OwnShardId or (lastMeta and lastMeta.shardId or -1)
	end

	if curKey ~= "" then
		SL.OwnAccountKey = curKey
		if curShard >= 0 then
			SL.OwnShardId = curShard
		end
		local rec = SL.CopyRecord(SL.OwnSession) or SL.CopyRecord(entries[curKey])
		if rec then
			rec.key = curKey
			rec.nextTarget = nextTarget or "NONE"
			if curShard >= 0 then
				rec.targetShardId = curShard
			end
			rec.updatedAt = SL.GetNowTimestamp()
			SL.OwnSession = SL.CopyRecord(rec)
			entries[curKey] = rec
			lastMeta = { key = curKey, shardId = rec.targetShardId }
			SL.SaveSessionStore(entries, lastMeta)
			return true
		end
	end
	return false
end

function SL.ClearCurrentSessionOnExit()
	SL.IsExitingGame = true
	SL.AutoLogoutTarget = nil
	if SL._ExitSessionCleared then
		return
	end
	SL._ExitSessionCleared = true

	-- Preserve saved accounts & encrypted passwords across client restarts;
	-- only clear pending auto-skip targets (nextTarget -> "NONE").
	local entries, lastMeta = SL.LoadSessionStore()
	local curKey, curShard = SL.ResolveCurrentWindowIdentity()
	if curKey == "" then
		curKey = SL.OwnAccountKey
	end
	if curShard < 0 then
		curShard = SL.OwnShardId
	end

	local changed = false
	for _, k in ipairs({ curKey, SL.OwnAccountKey }) do
		if k and k ~= "" and entries[k] and entries[k].nextTarget ~= "NONE" then
			entries[k].nextTarget = "NONE"
			changed = true
		end
	end
	if curKey ~= "" and (not lastMeta or lastMeta.key ~= curKey) then
		lastMeta = { key = curKey, shardId = curShard }
		changed = true
	end

	SL.OwnSession = nil
	if changed then
		SL.SaveSessionStore(entries, lastMeta)
	end
end

function SL.ClearExitSignalFiles()
	SL.WriteRawLinesToStore("ArtemisExitSig", SL.EXIT_REQ_FILE, SL.EXIT_REQ_FILE_FALLBACK, { "ASS_IDLE" })
end

function SL.CheckSafeExitAcked()
	local pLines = SL.ReadLinesFromSingleFile("ArtemisExitChkP", SL.EXIT_REQ_FILE)
	for _, line in ipairs(pLines) do
		if string.find(line, "ASS_ACK", 1, true) or string.find(line, "ASS_IDLE", 1, true) then
			return true
		end
	end
	local fLines = SL.ReadLinesFromSingleFile("ArtemisExitChkF", SL.EXIT_REQ_FILE_FALLBACK)
	for _, line in ipairs(fLines) do
		if string.find(line, "ASS_ACK", 1, true) or string.find(line, "ASS_IDLE", 1, true) then
			return true
		end
	end
	if #pLines == 0 and #fLines == 0 then
		return true
	end
	return false
end

function SL.FlushAllSettingsToDiskNow()
	local prevAllow = Artemis and Artemis._AllowPositionSaveDuringLock
	if Artemis then
		Artemis._AllowPositionSaveDuringLock = true
	end
	if Artemis and Artemis.ControlBar and Artemis.ControlBar.SnapshotAllWindowPositions then
		pcall(Artemis.ControlBar.SnapshotAllWindowPositions)
	end
	if Hotbar and Hotbar.SaveAllHotbarPositions then
		pcall(Hotbar.SaveAllHotbarPositions)
	end
	if ChatWindow and ChatWindow.SaveSettings then
		pcall(ChatWindow.SaveSettings)
	end
	if PetWindow and PetWindow.SaveConfig then
		pcall(PetWindow.SaveConfig)
	end
	if PartyWindow and PartyWindow.SaveAllPositionsIfVisible then
		pcall(PartyWindow.SaveAllPositionsIfVisible)
	end
	if PartyWindow and PartyWindow.SaveSettings then
		pcall(PartyWindow.SaveSettings)
	end
	if MobilesOnScreen and MobilesOnScreen.SaveDocksConfig then
		pcall(MobilesOnScreen.SaveDocksConfig)
	end
	if WindowUtils and WindowUtils.SendWindowSettings then
		pcall(WindowUtils.SendWindowSettings)
	end
	if Interface and Interface.UpdateWindowsSettings then
		pcall(Interface.UpdateWindowsSettings)
	end
	if Artemis and Artemis.PreSaveSanitize then
		pcall(Artemis.PreSaveSanitize)
	end
	if Interface and Interface.SanitizeUIVariablesInMemory then
		pcall(Interface.SanitizeUIVariablesInMemory)
	end
	if Artemis then
		Artemis._AllowPositionSaveDuringLock = prevAllow
	end
	-- R-01-86: Sanitize all macro/hotbar C++ targetType values (0..4) before UserSettingsChanged() -> UserAction::SaveXml
	if Artemis and Artemis.SanitizeAllMacroAndHotbarTargetTypes then
		pcall(Artemis.SanitizeAllMacroAndHotbarTargetTypes)
	end
	-- Directly invoke C++ UserSettingsChanged() (0x0052f70b -> 0x00497440 -> 0x00494270 SaveCharacterSettings)
	-- BEFORE BroadcastEvent(LOG_OUT) sets the C++ skip flag [0x00e3d52c + 0x1b4] = 1 on disconnected sockets.
	-- BUG-552: Restore original LegacyContainers value for the XML flush (keep restored when exiting, re-enable in memory if still playing).
	local okUsc, errUsc = false, "no_fn"
	local isExiting = (SL._PendingLogoutCommitted == true) or (Interface and Interface.IsShuttingDown == true)
	if Artemis and Artemis.FlushUserSettingsWithCleanLegacy then
		okUsc, errUsc = Artemis.FlushUserSettingsWithCleanLegacy(isExiting)
	elseif Login and type(Login.org_UserSettingsChanged) == "function" then
		okUsc, errUsc = pcall(Login.org_UserSettingsChanged)
	elseif type(UserSettingsChanged) == "function" then
		okUsc, errUsc = pcall(UserSettingsChanged)
	end
	if Artemis and Artemis.WriteLogoutTrace then
		local tplApplied = (Artemis.LayoutTemplates and Artemis.LayoutTemplates._LastAppliedSlot) or 0
		local hbCnt = (SystemData and SystemData.Hotbar and SystemData.Hotbar.HotbarIds and #SystemData.Hotbar.HotbarIds) or 0
		local wpCnt = (SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.WindowPositions and SystemData.Settings.Interface.WindowPositions.Names and #SystemData.Settings.Interface.WindowPositions.Names) or 0
		Artemis.WriteLogoutTrace(string.format("LOGOUT_USC|ok=%s|err=%s|tplApplied=%s|hbCnt=%d|wpCnt=%d", tostring(okUsc), tostring(errUsc or ""), tostring(tplApplied), hbCnt, wpCnt))
	end
end
Artemis.FlushAllSettingsToDiskNow = SL.FlushAllSettingsToDiskNow

function SL.PreparePreExitState()
	SL._PendingLogoutCommitted = true
	pcall(SL.ClearCurrentSessionOnExit)
	if BuffDebuff and BuffDebuff.ClearSavedState then
		BuffDebuff.IsShuttingDown = true
		pcall(BuffDebuff.ClearSavedState)
	end
	if Artemis and Artemis.WriteLogoutTrace then
		Artemis.WriteLogoutTrace("PREPARE_PRE_EXIT_BEGIN", true)
	end
	SL.FlushAllSettingsToDiskNow()
end

function SL.IsDxvkActive()
	if Artemis and Artemis.SystemInfo and Artemis.SystemInfo.DxvkState and Artemis.SystemInfo.DxvkState.dllPresent == true then
		return true
	end
	if type(LoadTextFile) == "function" then
		local ok, raw = pcall(LoadTextFile, "./d3d9.dll")
		if ok and type(raw) == "string" and #raw >= 2 then
			return true
		end
	end
	return false
end

function SL.CloseSafeExitNoticeDialog()
	if DoesWindowNameExist("ArtemisSafeExitNotice") then
		WindowSetShowing("ArtemisSafeExitNotice", false)
	end
end

function SL.OnSafeExitForceNative()
	SL.CloseSafeExitNoticeDialog()
	SL._SafeExitPending = false
	SL._SafeExitRemaining = nil
	if Artemis and Artemis.WriteLogoutTrace then
		Artemis.WriteLogoutTrace("SAFE_EXIT_USER_FORCE_NATIVE")
	end
	if SL._OrigBroadcastEvent and SystemData and SystemData.Events and SystemData.Events.EXIT_GAME then
		SL._OrigBroadcastEvent(SystemData.Events.EXIT_GAME)
	end
end

function SL.OnSafeExitCancel()
	SL.CloseSafeExitNoticeDialog()
	SL._SafeExitPending = false
	SL._SafeExitRemaining = nil
	SL._PendingExitGame = false
	SL._PendingLogoutCommitted = false
	if BuffDebuff then
		BuffDebuff.IsShuttingDown = false
	end
	if Artemis and Artemis.WriteLogoutTrace then
		Artemis.WriteLogoutTrace("SAFE_EXIT_USER_CANCELLED")
	end
end

function SL.ShowSafeExitFallbackDialog()
	local win = "ArtemisSafeExitNotice"
	local UI = Artemis and Artemis.UI
	if not UI or not UI.CreateWindow then
		SL.OnSafeExitForceNative()
		return
	end
	if not DoesWindowNameExist(win) then
		local w, h = 440, 184
		UI.CreateWindow(win, {
			w = w,
			h = h,
			title = Artemis.W("安全終了ガイド (DXVK環境)"),
			closeCallback = "Artemis.SmartLogout.OnSafeExitCancel",
			layer = "overlay",
		})
		UI.CreateLabel(win .. "Msg", win, {
			x = 18, y = 46, w = w - 36, h = 76,
			font = "font_clear_medium",
			align = "left",
			wordwrap = true,
			text = Artemis.W("設定の保存は完了しました。\nランチャーが起動していないため、このままゲーム内終了するとDXVK環境で白画面フリーズする場合があります。\nウィンドウ右上の [×] ボタンで安全に終了してください。"),
		})
		UI.CreateButton(win .. "BtnForce", win, {
			x = 18, y = h - 42, w = 196, h = 28,
			text = Artemis.W("このまま標準終了"),
			style = "danger",
			noStripe = true,
			onClick = "Artemis.SmartLogout.OnSafeExitForceNative",
		})
		UI.CreateButton(win .. "BtnCancel", win, {
			x = w - 18 - 196, y = h - 42, w = 196, h = 28,
			text = Artemis.W("キャンセルして戻る"),
			style = "primary",
			noStripe = true,
			onClick = "Artemis.SmartLogout.OnSafeExitCancel",
		})
		if UI.ApplyThemeToAll then
			pcall(UI.ApplyThemeToAll)
		end
	end
	WindowClearAnchors(win)
	WindowAddAnchor(win, "center", "Root", "center", 0, 0)
	WindowSetShowing(win, true)
end

function SL.RequestSafeExitGame()
	if SL._SafeExitPending then
		return true
	end
	SL._SafeExitPending = true
	SL.PreparePreExitState()

	local ts = SL.GetNowTimestamp()
	local sw = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 0
	local sh = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 0
	local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local charName = ""
	if pid > 0 and WindowData and WindowData.MobileName and WindowData.MobileName[pid] and WindowData.MobileName[pid].MobName then
		charName = SL.NormalizeString(WindowData.MobileName[pid].MobName)
		-- Strip optional title/prefix to get clean core token if needed, or pass full title-inclusive string
	end
	local charHex = SL.EncodePlainHex(charName)
	local nonce = math.floor(((Interface and tonumber(Interface.TimeSinceLogin)) or 0) * 1000)
	local payload = string.format("ASS_EXIT|%d|%d|%d|%s|%d", ts, sw, sh, charHex, nonce)

	local wrote = SL.WriteRawLinesToStore("ArtemisExitSig", SL.EXIT_REQ_FILE, SL.EXIT_REQ_FILE_FALLBACK, { payload })
	if not wrote then
		SL._SafeExitPending = false
		if SL._OrigBroadcastEvent and SystemData and SystemData.Events and SystemData.Events.EXIT_GAME then
			SL._OrigBroadcastEvent(SystemData.Events.EXIT_GAME)
		end
		return false
	end

	SL._SafeExitRemaining = 1.50
	if Artemis and Artemis.WriteLogoutTrace then
		Artemis.WriteLogoutTrace("SAFE_EXIT_REQ_WRITTEN")
	end
	return true
end

----------------------------------------------------------------
-- 3. Cooldown Calculation & Logout Execution
----------------------------------------------------------------
function SL.GetRemainingCombatSeconds()
	local canLogout = tonumber(Interface and Interface.CanLogout) or 0
	local now = tonumber(Interface and Interface.TimeSinceLogin) or 0
	local diff = canLogout - now
	if diff > 0.05 then
		return math.ceil(diff), diff
	end
	return 0, 0
end

function SL.TriggerLogout(targetMode)
	SL.AutoLogoutTarget = nil
	SL.CloseDialog(true)

	if Artemis and Artemis.WriteLogoutTrace then
		local tplApplied = (Artemis.LayoutTemplates and Artemis.LayoutTemplates._LastAppliedSlot) or 0
		local resetLog = (tonumber(tplApplied) or 0) <= 0
		pcall(Artemis.WriteLogoutTrace, "LOGOUT_BEGIN|target=" .. tostring(targetMode or "CHAR_SELECT") .. "|tplApplied=" .. tostring(tplApplied), resetLog)
	end

	SL.PersistOwnSessionTarget(targetMode or "CHAR_SELECT")
	SL._PendingLogoutCommitted = true

	-- BUG-581: Clear C++ g_currentTargetId & Lua CurrentTarget BEFORE LOG_OUT (while still safely in-world)
	_G._ArtemisTargetKeepOnReload = nil
	if Actions and Actions.ClearTarget then
		pcall(Actions.ClearTarget)
	elseif SmartTarget and SmartTarget.ClearTarget then
		pcall(SmartTarget.ClearTarget)
	end

	if BuffDebuff and BuffDebuff.ClearSavedState then
		BuffDebuff.IsShuttingDown = true
		pcall(BuffDebuff.ClearSavedState)
	end
	SL.FlushAllSettingsToDiskNow()
	if Artemis and Artemis.WriteLogoutTrace then
		pcall(Artemis.WriteLogoutTrace, "LOGOUT_SETTINGS_FLUSHED|DISPATCHING_LOG_OUT", false)
	end

	if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.LOG_OUT then
		BroadcastEvent(SystemData.Events.LOG_OUT)
	end
end

function SL.CancelAutoLogout()
	if SL.AutoLogoutTarget ~= nil then
		SL.AutoLogoutTarget = nil
		SL._LastPopupSec = nil
		SL.UpdateControlBarButton()
		if DoesWindowNameExist(SL.WindowName) and WindowGetShowing(SL.WindowName) then
			SL.RefreshDialog()
		end
	end
end

----------------------------------------------------------------
-- 4. ControlBar [LogOut] Button Live Indicator (Dirty-Checked)
----------------------------------------------------------------
function SL.UpdateControlBarButton()
	local Bar = Artemis.ControlBar
	local UI = Artemis.UI
	if not Bar or not UI then return end

	local btn = (Bar.WindowName or "ArtemisControlBar") .. "BtnLogOut"
	if not DoesWindowNameExist(btn) then return end

	local remSec = SL.GetRemainingCombatSeconds()
	local stateKey
	if SL.AutoLogoutTarget ~= nil and remSec > 0 then
		stateKey = "ARMED:" .. tostring(remSec)
	elseif remSec > 0 then
		stateKey = "CD:" .. tostring(remSec)
	else
		stateKey = "READY"
	end

	if SL._LastBarKey == stateKey then
		return
	end
	SL._LastBarKey = stateKey

	local meta = UI.Buttons and UI.Buttons[btn]
	if SL.AutoLogoutTarget ~= nil and remSec > 0 then
		UI.SetButtonStyle(btn, "active", string.format("待機%ds", remSec))
		if meta then
			meta.tooltip = string.format("自動キャラ変更を予約中（あと %d 秒で自動ログアウト / 右クリックで予約解除）", remSec)
		end
	elseif remSec > 0 then
		UI.SetButtonStyle(btn, "warning", string.format("残%ds", remSec))
		if meta then
			meta.tooltip = string.format("戦闘後クールダウン中（あと %d 秒）— クリックでスマートログアウト選択を開きます", remSec)
		end
	else
		local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
		UI.SetButtonStyle(btn, "default", isEn and "LogOut" or "ログアウト")
		if meta then
			meta.tooltip = "スマートログアウト（キャラ変更 / シャード変更 / アカウント切替を選択）"
		end
	end
end

----------------------------------------------------------------
-- 5. Smart Logout Popup Window Construction & Refresh
----------------------------------------------------------------
function SL.EnsureDialogCreated()
	local UI = Artemis.UI
	if not UI then return false end
	local win = SL.WindowName
	if DoesWindowNameExist(win) then
		return true
	end

	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local winW = 388
	local winH = 342

	UI.CreateWindow({
		name       = win,
		width      = winW,
		height     = winH,
		point      = "center",
		x          = 0,
		y          = -16,
		layer      = "overlay",
		visible    = false,
		movable    = true,
		savePos    = false,
		ignoreLock = true,
		onRClick   = function()
			SL.CloseDialog(false)
		end,
	})

	-- Header
	UI.CreateLabel(win, win .. "Title", {
		text      = "ログアウト先の選択",
		x         = 14,
		y         = 10,
		width     = winW - 56,
		height    = 22,
		fontScale = 0.86,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	UI.CreateButton(win, win .. "BtnClose", {
		text            = "X",
		x               = winW - 36,
		y               = 7,
		width           = 24,
		height          = 22,
		style           = "danger",
		acceptDragClick = true,
		tooltip         = "ウィンドウを閉じます（予約中の待機は継続します）",
		onClick         = function()
			SL.CloseDialog(true)
		end,
	})

	UI.CreateDivider(win, win .. "HeaderDiv", {
		x      = 14,
		y      = 34,
		width  = winW - 28,
		height = 1,
		color  = { r = 64, g = 84, b = 116, a = 0.85 },
	})

	-- Normal Mode Container Elements
	UI.CreateLabel(win, win .. "NormalDesc", {
		text      = "戻り先の画面を選択してください（PW再入力不要）",
		x         = 16,
		y         = 44,
		width     = winW - 32,
		height    = 20,
		fontScale = 0.78,
		color     = { r = 205, g = 218, b = 235 },
	})

	UI.CreateButton(win, win .. "BtnCharSelect", {
		text            = "キャラクター変更（同シャード）",
		x               = 16,
		y               = 70,
		width           = winW - 32,
		height          = 36,
		style           = "primary",
		acceptDragClick = true,
		tooltip         = "同じシャードのキャラクター選択画面へ直接移動します",
		onClick         = function()
			SL.TriggerLogout("CHAR_SELECT")
		end,
	})

	UI.CreateButton(win, win .. "BtnShardSelect", {
		text            = "シャード変更（別シャードへ）",
		x               = 16,
		y               = 114,
		width           = winW - 32,
		height          = 34,
		style           = "default",
		acceptDragClick = true,
		tooltip         = "シャード（サーバー）選択画面へ直接移動します",
		onClick         = function()
			SL.TriggerLogout("SHARD_SELECT")
		end,
	})

	UI.CreateButton(win, win .. "BtnAccountSelect", {
		text            = "アカウント切替（ID選択画面へ）",
		x               = 16,
		y               = 156,
		width           = winW - 32,
		height          = 34,
		style           = "default",
		acceptDragClick = true,
		tooltip         = "アカウントID選択プルダウン画面へ戻ります",
		onClick         = function()
			SL.TriggerLogout("ACCOUNT_SELECT")
		end,
	})

	-- Combat Cooldown Warning Card & Controls
	local warnCard = UI.CreateCard(win, win .. "WarnCard", {
		x      = 14,
		y      = 42,
		width  = winW - 28,
		height = 84,
		bg     = { r = 52, g = 22, b = 14, a = 0.95 },
		border = { r = 235, g = 145, b = 42, a = 0.96 },
	})

	UI.CreateLabel(warnCard, warnCard .. "WarnText", {
		text      = "[注意] 戦闘直後のため、あと 120 秒間は即時ログアウトできません（今すぐ抜けると5分間ワールドに残留します）",
		x         = 10,
		y         = 8,
		width     = winW - 48,
		height    = 42,
		wordWrap  = true,
		fontScale = 0.78,
		color     = { r = 255, g = 220, b = 135 },
	})

	if UI.CreateGauge then
		UI.CreateGauge(warnCard, warnCard .. "Gauge", {
			x         = 10,
			y         = 54,
			width     = winW - 48,
			height    = 20,
			fill      = { r = 235, g = 145, b = 42, a = 0.92 },
			bg        = { r = 22, g = 12, b = 10, a = 0.92 },
			border    = { r = 145, g = 88, b = 36, a = 0.92 },
			leftText  = "安全退避クールダウン",
			rightText = "残り 120 秒",
		})
	end

	-- Top Full-Width Green Main Button (BUG-065): Instant Logout (On Death) -> Character Select
	UI.CreateButton(win, win .. "BtnForceChar", {
		text            = "即ログアウト",
		x               = 16,
		y               = 136,
		width           = winW - 32,
		height          = 38,
		style           = "success",
		acceptDragClick = true,
		tooltip         = "死亡時にペットを保護して同じキャラで再入場するため、今すぐキャラ選択画面へログアウトします（※生存時は5分間ワールドに残留します）",
		onClick         = function()
			SL.TriggerLogout("CHAR_SELECT")
		end,
	})

	UI.CreateButton(win, win .. "BtnNowShard", {
		text            = "今すぐシャード変更（別シャードは即入場可）",
		x               = 16,
		y               = 182,
		width           = winW - 32,
		height          = 34,
		style           = "primary",
		acceptDragClick = true,
		tooltip         = "自宅内などキャラが5分間残留しても安全な場所から、別シャード選択画面へ今すぐ移動します",
		onClick         = function()
			SL.TriggerLogout("SHARD_SELECT")
		end,
	})

	local halfW = math.floor((winW - 32 - 8) / 2)
	-- Bottom-Left Half-Width Button (BUG-065): Wait until 0s (Auto)
	UI.CreateButton(win, win .. "BtnAutoChar", {
		text            = "0秒まで待つ（自動）",
		x               = 16,
		y               = 224,
		width           = halfW,
		height          = 32,
		fontScale       = 0.78,
		style           = "default",
		acceptDragClick = true,
		tooltip         = "戦闘クールダウンが0秒になった瞬間に自動でキャラ選択画面へログアウトします（クリックで待機予約／解除）",
		onClick         = function()
			if SL.AutoLogoutTarget == "CHAR_SELECT" then
				SL.AutoLogoutTarget = nil
			else
				local rem = SL.GetRemainingCombatSeconds()
				if rem <= 0 then
					SL.TriggerLogout("CHAR_SELECT")
					return
				end
				SL.AutoLogoutTarget = "CHAR_SELECT"
			end
			SL._LastPopupSec = nil
			SL.UpdateControlBarButton()
			SL.RefreshDialog()
		end,
	})

	UI.CreateButton(win, win .. "BtnForceAcct", {
		text            = "今すぐ強制（ID切替）",
		x               = 16 + halfW + 8,
		y               = 224,
		width           = halfW,
		height          = 32,
		fontScale       = 0.78,
		style           = "danger",
		acceptDragClick = true,
		tooltip         = "5分間のワールド残留を承知の上で、今すぐアカウント切替画面へログアウトします",
		onClick         = function()
			SL.TriggerLogout("ACCOUNT_SELECT")
		end,
	})

	-- Shared Cancel Button (re-anchored per mode)
	UI.CreateButton(win, win .. "BtnCancel", {
		text            = "キャンセル",
		x               = 16,
		y               = 200,
		width           = winW - 32,
		height          = 30,
		style           = "ghost",
		acceptDragClick = true,
		tooltip         = "キャンセルして閉じます（自動ログアウト予約がある場合は解除します）",
		onClick         = function()
			SL.CloseDialog(false)
		end,
	})

	return true
end

function SL.RefreshDialog()
	local UI = Artemis.UI
	local win = SL.WindowName
	if not UI or not DoesWindowNameExist(win) then return end

	local remSec, exactDiff = SL.GetRemainingCombatSeconds()
	local isCombat = (remSec > 0)
	local modeKey = isCombat and ("CD:" .. tostring(SL.AutoLogoutTarget or "NONE")) or "NORMAL"

	if SL._LastPopupMode ~= modeKey then
		SL._LastPopupMode = modeKey

		local showNormal = not isCombat
		WindowSetShowing(win .. "NormalDesc", showNormal)
		WindowSetShowing(win .. "BtnCharSelect", showNormal)
		WindowSetShowing(win .. "BtnShardSelect", showNormal)
		WindowSetShowing(win .. "BtnAccountSelect", showNormal)

		WindowSetShowing(win .. "WarnCard", isCombat)
		WindowSetShowing(win .. "BtnAutoChar", isCombat)
		WindowSetShowing(win .. "BtnNowShard", isCombat)
		WindowSetShowing(win .. "BtnForceChar", isCombat)
		WindowSetShowing(win .. "BtnForceAcct", isCombat)

		local winW = 388
		if isCombat then
			local winH = 304
			WindowSetDimensions(win, winW, winH)
			if UI.Windows[win] then
				UI.Windows[win].width = winW
				UI.Windows[win].height = winH
			end
			UI.SetText(win .. "Title", "スマートログアウト（戦闘クールダウン）")
			UI.Anchor(win .. "BtnCancel", "topleft", win, "topleft", 16, 264)
		else
			local winH = 240
			WindowSetDimensions(win, winW, winH)
			if UI.Windows[win] then
				UI.Windows[win].width = winW
				UI.Windows[win].height = winH
			end
			UI.SetText(win .. "Title", "ログアウト先の選択")
			UI.Anchor(win .. "BtnCancel", "topleft", win, "topleft", 16, 198)
		end

		if SL.AutoLogoutTarget ~= nil and isCombat then
			UI.SetButtonStyle(win .. "BtnCancel", "warning", "待機予約をキャンセルして閉じる")
		else
			UI.SetButtonStyle(win .. "BtnCancel", "ghost", "キャンセル")
		end
	end

	if isCombat then
		if SL._LastPopupSec ~= remSec then
			SL._LastPopupSec = remSec
			local warnCard = win .. "WarnCard"
			UI.SetText(
				warnCard .. "WarnText",
				string.format("[注意] 戦闘直後のため、あと %d 秒間は即時ログアウトできません（今すぐ抜けると5分間ワールドに残留します）", remSec)
			)
			if UI.SetGauge and DoesWindowNameExist(warnCard .. "Gauge") then
				local pct = math.max(0, math.min(1.0, (exactDiff or remSec) / 120.0))
				local leftLbl = (SL.AutoLogoutTarget ~= nil) and "自動キャラ変更 予約待機中" or "安全退避クールダウン"
				UI.SetGauge(warnCard .. "Gauge", pct, leftLbl, string.format("残り %d 秒", remSec))
			end
			if SL.AutoLogoutTarget == "CHAR_SELECT" then
				UI.SetButtonStyle(
					win .. "BtnAutoChar",
					"active",
					string.format("待機中（残 %ds・解除）", remSec)
				)
			else
				UI.SetButtonStyle(
					win .. "BtnAutoChar",
					"default",
					"0秒まで待つ（自動）"
				)
			end
		end
	end
end

function SL.OpenDialog(forceOpen)
	if not SL.EnsureDialogCreated() then
		-- Safe fallback if UIBuilder is unavailable
		_G._ArtemisTargetKeepOnReload = nil
		if Actions and Actions.ClearTarget then
			pcall(Actions.ClearTarget)
		elseif SmartTarget and SmartTarget.ClearTarget then
			pcall(SmartTarget.ClearTarget)
		end
		if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.LOG_OUT then
			BroadcastEvent(SystemData.Events.LOG_OUT)
		end
		return
	end

	local win = SL.WindowName
	if WindowGetShowing(win) and not forceOpen then
		SL.CloseDialog(true)
		return
	end

	SL._LastPopupMode = nil
	SL._LastPopupSec  = nil
	SL.RefreshDialog()
	WindowSetShowing(win, true)
	SL.BringModalToFront(win)
end

function SL.CloseDialog(keepArmedStandby)
	if not keepArmedStandby then
		SL.AutoLogoutTarget = nil
		SL.UpdateControlBarButton()
	end
	local win = SL.WindowName
	if DoesWindowNameExist(win) then
		WindowSetShowing(win, false)
	end
end

----------------------------------------------------------------
-- 6b. Idle Warning (statusCode == 7) & Network Disconnect Modals
----------------------------------------------------------------
-- Keep non-interactive hover tooltips (handleinput="false") above OVERLAY modals
-- without touching C++-locked windows such as ContextMenu.
local TOPMOST_TOOLTIP_WINDOWS = {
	"DefaultTooltip",
	"ItemProperties",
}

function SL.BringModalToFront(winName)
	if not winName or not DoesWindowNameExist(winName) then
		return
	end
	if Tooltips and Tooltips.ClearTooltip then
		pcall(Tooltips.ClearTooltip)
	end
	if WindowSetLayer and Window and Window.Layers then
		pcall(WindowSetLayer, winName, Window.Layers.OVERLAY)
		for i = 1, #TOPMOST_TOOLTIP_WINDOWS do
			local tipWin = TOPMOST_TOOLTIP_WINDOWS[i]
			if DoesWindowNameExist(tipWin) then
				pcall(WindowSetLayer, tipWin, Window.Layers.OVERLAY)
			end
		end
	end
end

function SL.GetClockHMS()
	if Interface and Interface.Clock and Interface.Clock.h then
		return string.format(
			"%02d:%02d:%02d",
			tonumber(Interface.Clock.h) or 0,
			tonumber(Interface.Clock.m) or 0,
			tonumber(Interface.Clock.s) or 0
		)
	end
	if GetClockString then
		local ok, cs = pcall(GetClockString)
		if ok and cs then
			local s = (Artemis.S and Artemis.S(cs)) or tostring(cs)
			local h, m, sec = string.match(s, "(%d+):(%d+):(%d+)")
			if h and m and sec then
				return string.format("%02d:%02d:%02d", tonumber(h) or 0, tonumber(m) or 0, tonumber(sec) or 0)
			end
		end
	end
	local t = math.max(0, math.floor(tonumber(Interface and Interface.TimeSinceLogin) or 0))
	return string.format("%02d:%02d:%02d", math.floor(t / 3600) % 24, math.floor(t / 60) % 60, t % 60)
end

function SL.LoadGuardSettings()
	if Interface and Interface.LoadString then
		local iw = Interface.LoadString(SL.IDLE_WARN_MODE_KEY, "dialog")
		if iw == "dialog" or iw == "auto_keepalive" or iw == "auto_afk" then
			SL.IdleWarnMode = iw
		else
			SL.IdleWarnMode = "dialog"
		end
		local dc = Interface.LoadString(SL.DISCONNECT_STYLE_KEY, "artemis")
		if dc == "artemis" or dc == "standard" then
			SL.DisconnectStyle = dc
		else
			SL.DisconnectStyle = "artemis"
		end
	end
end

function SL.GetIdleWarnMode()
	if SL.IdleWarnMode ~= "dialog" and SL.IdleWarnMode ~= "auto_keepalive" and SL.IdleWarnMode ~= "auto_afk" then
		SL.LoadGuardSettings()
	end
	return SL.IdleWarnMode or "dialog"
end

function SL.SetIdleWarnMode(mode)
	local clean = (mode == "auto_keepalive" or mode == "auto_afk") and mode or "dialog"
	SL.IdleWarnMode = clean
	if Interface and Interface.SaveString then
		Interface.SaveString(SL.IDLE_WARN_MODE_KEY, clean)
	end
end

function SL.GetDisconnectStyle()
	if SL.DisconnectStyle ~= "artemis" and SL.DisconnectStyle ~= "standard" then
		SL.LoadGuardSettings()
	end
	return SL.DisconnectStyle or "artemis"
end

function SL.SetDisconnectStyle(style)
	local clean = (style == "standard") and "standard" or "artemis"
	SL.DisconnectStyle = clean
	if Interface and Interface.SaveString then
		Interface.SaveString(SL.DISCONNECT_STYLE_KEY, clean)
	end
end

function SL.HasSavedSession()
	if SL.OwnSession and SL.OwnSession.cipherHex and SL.OwnSession.cipherHex ~= "-" then
		return true
	end
	local entries, lastMeta = SL.LoadSessionStore()
	local curKey = SL.ResolveCurrentWindowIdentity()
	if curKey == "" then
		curKey = (SL.OwnAccountKey ~= "" and SL.OwnAccountKey) or (lastMeta and lastMeta.key or "")
	end
	if curKey ~= "" and entries[curKey] and entries[curKey].cipherHex and entries[curKey].cipherHex ~= "-" then
		SL.OwnSession = SL.CopyRecord(entries[curKey])
		return true
	end
	return false
end

function SL.CleanupLegacyRootDialogs()
	local maxIdx = math.max(12, tonumber(InterfaceCore and InterfaceCore.diagNum) or 0)
	for i = 0, maxIdx do
		local dlgName = "Root" .. tostring(i) .. "Dialog"
		if DoesWindowNameExist(dlgName) then
			if Interface and Interface.OnCloseCallBack then
				Interface.OnCloseCallBack[dlgName] = nil
			end
			if Interface and Interface.DestroyWindowOnClose then
				Interface.DestroyWindowOnClose[dlgName] = nil
			end
			pcall(DestroyWindow, dlgName)
		end
	end
end

function SL.SendKeepAlivePing(reasonTag)
	-- Uses unguarded 0xB8 Character Profile Request (+ safe Profile Update)
	-- which resets the server's idle disconnect timer with zero sound and without breaking Hiding!
	local sent = false
	if Artemis.AFK and Artemis.AFK.SendSilentKeepAlive then
		pcall(Artemis.AFK.SendSilentKeepAlive, false)
		sent = true
	else
		local playerId = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
		if playerId ~= 0 and SystemData and SystemData.ActiveObject and SystemData.Events and SystemData.Events.REQUEST_OPEN_CHAR_PROFILE then
			local prevActiveId = SystemData.ActiveObject.Id
			SystemData.ActiveObject.Id = playerId
			BroadcastEvent(SystemData.Events.REQUEST_OPEN_CHAR_PROFILE)
			SystemData.ActiveObject.Id = prevActiveId
			sent = true
		end
	end

	if sent and WindowUtils then
		if WindowUtils.ChatPrint and SystemData and SystemData.ChatLogFilters then
			if reasonTag == "auto" then
				WindowUtils.ChatPrint(
					Artemis.W("[切断防止] サーバー無操作警告を検知 ➔ 無音Keep-Alive(0xB8)を自動送信して接続を維持しました。"),
					SystemData.ChatLogFilters.SYSTEM
				)
			else
				WindowUtils.ChatPrint(
					Artemis.W("[切断防止] 継続応答パケット(0xB8)をサーバーへ送信し、自動切断タイマーをリセットしました。"),
					SystemData.ChatLogFilters.SYSTEM
				)
			end
		end
		if WindowUtils.SendOverheadText and reasonTag ~= "silent" then
			pcall(WindowUtils.SendOverheadText, Artemis.W("[切断回避 通信送信完了]"), 68, true)
		end
	end
	return sent
end

function SL.EnsureIdleWarnWindowCreated()
	local UI = Artemis.UI
	if not UI then return false end
	local win = SL.IdleWarnWindowName
	if DoesWindowNameExist(win) then
		return true
	end

	local winW = 424
	local winH = 286

	UI.CreateWindow({
		name       = win,
		width      = winW,
		height     = winH,
		point      = "center",
		x          = 0,
		y          = -18,
		layer      = "overlay",
		visible    = false,
		movable    = true,
		savePos    = false,
		ignoreLock = true,
		accent     = { r = 245, g = 158, b = 11, a = 1.0 },
		border     = { r = 217, g = 119, b = 6, a = 0.96 },
		onRClick   = function()
			SL.DismissIdleWarningByUser()
		end,
	})

	UI.CreateLabel(win, win .. "Title", {
		text      = "⚠ 無操作による自動切断の警告",
		x         = 14,
		y         = 10,
		width     = winW - 56,
		height    = 22,
		fontScale = 0.86,
		wordWrap  = false,
		color     = { r = 251, g = 191, b = 36 },
	})

	UI.CreateButton(win, win .. "BtnClose", {
		text            = "X",
		x               = winW - 36,
		y               = 7,
		width           = 24,
		height          = 22,
		style           = "danger",
		acceptDragClick = true,
		tooltip         = "警告を閉じて切断回避通信(0xB8)を送信します",
		onClick         = function()
			SL.DismissIdleWarningByUser()
		end,
	})

	UI.CreateDivider(win, win .. "HeaderDiv", {
		x      = 14,
		y      = 34,
		width  = winW - 28,
		height = 1,
		color  = { r = 146, g = 88, b = 28, a = 0.88 },
	})

	local warnCard = UI.CreateCard(win, win .. "WarnCard", {
		x      = 14,
		y      = 42,
		width  = winW - 28,
		height = 94,
		bg     = { r = 48, g = 24, b = 12, a = 0.95 },
		border = { r = 235, g = 145, b = 42, a = 0.95 },
	})

	UI.CreateLabel(warnCard, warnCard .. "WarnText", {
		text      = "長時間操作がないため、このまま何もしないと約1分後にサーバーから自動切断されます。\n（下のボタンまたは [X] で閉じると通信を送信して継続します）",
		x         = 12,
		y         = 8,
		width     = winW - 52,
		height    = 48,
		wordWrap  = true,
		fontScale = 0.78,
		color     = { r = 255, g = 228, b = 158 },
	})

	if UI.CreateGauge then
		UI.CreateGauge(warnCard, warnCard .. "Gauge", {
			x         = 12,
			y         = 62,
			width     = winW - 52,
			height    = 22,
			fillColor = { r = 245, g = 158, b = 11, a = 0.94 },
			bg        = { r = 22, g = 12, b = 10, a = 0.92 },
			border    = { r = 160, g = 96, b = 32, a = 0.94 },
			leftText  = "自動切断までの猶予目安",
			rightText = "残り 60 秒",
		})
	end

	UI.CreateButton(win, win .. "BtnContinue", {
		text            = "プレイを継続する（切断回避通信を送信）",
		x               = 16,
		y               = 146,
		width           = winW - 32,
		height          = 38,
		style           = "success",
		acceptDragClick = true,
		tooltip         = "無音・ハイド維持のままサーバーへ応答パケット(0xB8)を即時送信し、自動切断タイマーをリセットします",
		onClick         = function()
			SL.CloseIdleWarning(false)
			SL.SendKeepAlivePing("manual")
		end,
	})

	UI.CreateButton(win, win .. "BtnEnableAFK", {
		text            = "このままAFKモードをON（自動切断防止）",
		x               = 16,
		y               = 192,
		width           = winW - 32,
		height          = 36,
		style           = "primary",
		acceptDragClick = true,
		tooltip         = "ハイド維持AFKモードを有効化し、今後も定期的にKeep-Alive通信を自動送信して切断を防ぎます",
		onClick         = function()
			SL.CloseIdleWarning(false)
			if Artemis.AFK and Artemis.AFK.SetEnabled then
				Artemis.AFK.SetEnabled(true)
			else
				SL.SendKeepAlivePing("manual")
			end
		end,
	})

	UI.CreateButton(win, win .. "BtnOpenLogout", {
		text            = "スマートログアウト選択を開く...",
		x               = 16,
		y               = 236,
		width           = winW - 32,
		height          = 34,
		style           = "default",
		acceptDragClick = true,
		tooltip         = "一度切断回避通信を送信した上で、キャラ変更・シャード変更・アカウント切替の選択画面を開きます",
		onClick         = function()
			local wasPreview = SL.IdleWarnIsPreview
			SL.CloseIdleWarning(false)
			if not wasPreview then
				SL.SendKeepAlivePing("silent")
			end
			SL.OpenDialog(true)
		end,
	})

	return true
end

function SL.RefreshIdleWarnDialog(force)
	local UI = Artemis.UI
	local win = SL.IdleWarnWindowName
	if not UI or not DoesWindowNameExist(win) then return end

	local now = tonumber(Interface and Interface.TimeSinceLogin) or 0
	local remExact = math.max(0, (SL.IdleWarnExpireTime or now) - now)
	local remSec = math.max(0, math.ceil(remExact))

	if force then
		local titleText = SL.IdleWarnIsPreview
			and "⚠ 無操作による自動切断の警告 [プレビュー]"
			or  "⚠ 無操作による自動切断の警告"
		UI.SetText(win .. "Title", titleText, { r = 251, g = 191, b = 36 })
		UI.SetText(
			win .. "WarnCardWarnText",
			"長時間操作がないため、このまま何もしないと約1分後にサーバーから自動切断されます。\n（下のボタンまたは [X] で閉じると通信を送信して継続します）",
			{ r = 255, g = 228, b = 158 }
		)
		UI.SetButtonStyle(win .. "BtnContinue", "success", "プレイを継続する（切断回避通信を送信）")
		UI.SetButtonStyle(win .. "BtnEnableAFK", "primary", "このままAFKモードをON（自動切断防止）")
		UI.SetButtonStyle(win .. "BtnOpenLogout", "default", "スマートログアウト選択を開く...")
	end

	if force or SL._LastIdleGaugeSec ~= remSec then
		SL._LastIdleGaugeSec = remSec
		local gName = win .. "WarnCardGauge"
		if UI.SetGauge and DoesWindowNameExist(gName) then
			local ratio = math.max(0.0, math.min(1.0, remExact / 60.0))
			local fillCol = (remSec <= 20)
				and { r = 239, g = 68, b = 68, a = 0.95 }
				or  { r = 245, g = 158, b = 11, a = 0.94 }
			local rightTxt = (remSec > 0)
				and string.format("残り %d 秒", remSec)
				or  "まもなく自動切断"
			UI.SetGauge(gName, ratio, "自動切断までの猶予目安", rightTxt, fillCol)
		end
	end
end

function SL.OpenIdleWarning(isPreview)
	SL.CleanupLegacyRootDialogs()
	if not SL.EnsureIdleWarnWindowCreated() then
		SL.SendKeepAlivePing("auto")
		return
	end

	local now = tonumber(Interface and Interface.TimeSinceLogin) or 0
	SL.IdleWarnActive     = true
	SL.IdleWarnIsPreview  = (isPreview == true)
	SL.IdleWarnExpireTime = now + 60.0
	SL._LastIdleGaugeSec  = nil
	if not SL.IdleWarnIsPreview then
		SL.LastIdleWarnTime  = now
		SL.LastIdleWarnClock = SL.GetClockHMS()
	end

	local win = SL.IdleWarnWindowName
	SL.RefreshIdleWarnDialog(true)
	WindowSetShowing(win, true)
	SL.BringModalToFront(win)
end

function SL.CloseIdleWarning(sendPing)
	local wasActive = SL.IdleWarnActive
	local wasPreview = SL.IdleWarnIsPreview
	SL.IdleWarnActive    = false
	SL.IdleWarnIsPreview = false
	SL._LastIdleGaugeSec = nil

	local win = SL.IdleWarnWindowName
	if DoesWindowNameExist(win) then
		WindowSetShowing(win, false)
	end

	if sendPing and wasActive and not wasPreview then
		SL.SendKeepAlivePing("manual")
	end
end

function SL.DismissIdleWarningByUser()
	-- Fixing Default UI's nil-callback trap: closing via [X] or right-click
	-- also sends 0xB8 Keep-Alive so the player is NOT silently kicked 60s later!
	local sendPing = (not SL.IdleWarnIsPreview)
	SL.CloseIdleWarning(sendPing)
end

function SL.EnsureDisconnectWindowCreated()
	local UI = Artemis.UI
	if not UI then return false end
	local win = SL.DisconnectWindowName
	if DoesWindowNameExist(win) then
		return true
	end

	local winW = 424
	local winH = 276

	UI.CreateWindow({
		name       = win,
		width      = winW,
		height     = winH,
		point      = "center",
		x          = 0,
		y          = -16,
		layer      = "overlay",
		visible    = false,
		movable    = true,
		savePos    = false,
		ignoreLock = true,
		accent     = { r = 239, g = 68, b = 68, a = 1.0 },
		border     = { r = 190, g = 52, b = 62, a = 0.96 },
		onRClick   = function()
			SL.ExecuteDisconnectLogout(SL.HasSavedSession() and "ACCOUNT_SELECT" or "NONE")
		end,
	})

	UI.CreateLabel(win, win .. "Title", {
		text      = "ネットワーク切断（接続が終了しました）",
		x         = 14,
		y         = 10,
		width     = winW - 56,
		height    = 22,
		fontScale = 0.86,
		wordWrap  = false,
		color     = { r = 248, g = 113, b = 113 },
	})

	UI.CreateButton(win, win .. "BtnClose", {
		text            = "X",
		x               = winW - 36,
		y               = 7,
		width           = 24,
		height          = 22,
		style           = "danger",
		acceptDragClick = true,
		tooltip         = "ログイン（アカウントID選択）画面へ戻ります",
		onClick         = function()
			SL.ExecuteDisconnectLogout(SL.HasSavedSession() and "ACCOUNT_SELECT" or "NONE")
		end,
	})

	UI.CreateDivider(win, win .. "HeaderDiv", {
		x      = 14,
		y      = 34,
		width  = winW - 28,
		height = 1,
		color  = { r = 136, g = 46, b = 56, a = 0.88 },
	})

	local infoCard = UI.CreateCard(win, win .. "InfoCard", {
		x      = 14,
		y      = 42,
		width  = winW - 28,
		height = 84,
		bg     = { r = 42, g = 16, b = 20, a = 0.95 },
		border = { r = 190, g = 58, b = 68, a = 0.94 },
	})

	UI.CreateLabel(infoCard, infoCard .. "ReasonText", {
		text      = "サーバーとの接続が切断されました。",
		x         = 12,
		y         = 10,
		width     = winW - 52,
		height    = 42,
		wordWrap  = true,
		fontScale = 0.80,
		color     = { r = 254, g = 226, b = 226 },
	})

	UI.CreateLabel(infoCard, infoCard .. "MetaText", {
		text      = "下のボタンからPW入力不要で目的の画面へ再接続できます",
		x         = 12,
		y         = 56,
		width     = winW - 52,
		height    = 20,
		wordWrap  = false,
		fontScale = 0.75,
		color     = { r = 252, g = 165, b = 165 },
	})

	UI.CreateButton(win, win .. "BtnRecChar", {
		text            = "同シャードのキャラ選択へ再接続（PW入力不要）",
		x               = 16,
		y               = 138,
		width           = winW - 32,
		height          = 38,
		style           = "primary",
		acceptDragClick = true,
		tooltip         = "パスワード入力とシャード選択を自動スキップし、同じシャードのキャラクター選択画面へ直行します（前キャラ残留時も自動リトライ対応）",
		onClick         = function()
			if SL.HasSavedSession() then
				SL.ExecuteDisconnectLogout("CHAR_SELECT")
			else
				SL.ExecuteDisconnectLogout("NONE")
			end
		end,
	})

	UI.CreateButton(win, win .. "BtnRecShard", {
		text            = "シャード選択画面へ移動",
		x               = 16,
		y               = 184,
		width           = winW - 32,
		height          = 34,
		style           = "default",
		acceptDragClick = true,
		tooltip         = "パスワード入力を自動スキップし、シャード（サーバー）選択画面へ移動します",
		onClick         = function()
			SL.ExecuteDisconnectLogout("SHARD_SELECT")
		end,
	})

	UI.CreateButton(win, win .. "BtnRecAcct", {
		text            = "アカウントID選択画面へ戻る",
		x               = 16,
		y               = 226,
		width           = winW - 32,
		height          = 34,
		style           = "default",
		acceptDragClick = true,
		tooltip         = "最初のアカウントID選択プルダウン画面へ戻ります",
		onClick         = function()
			SL.ExecuteDisconnectLogout("ACCOUNT_SELECT")
		end,
	})

	return true
end

function SL.ExecuteDisconnectLogout(targetMode)
	local win = SL.DisconnectWindowName
	if DoesWindowNameExist(win) then
		WindowSetShowing(win, false)
	end
	SL.CloseIdleWarning(false)
	SL.FlushAllSettingsToDiskNow()
	SL.TriggerLogout(targetMode or "CHAR_SELECT")
end

function SL.RefreshDisconnectDialog()
	local UI = Artemis.UI
	local win = SL.DisconnectWindowName
	if not UI or not DoesWindowNameExist(win) then return end

	local hasSess = SL.HasSavedSession()
	local kind = SL.DisconnectReasonKind or "lost"
	local hms  = (SL.DisconnectClockStr ~= "" and SL.DisconnectClockStr) or SL.GetClockHMS()

	local titleStr = "ネットワーク切断（接続が終了しました）"
	local reasonStr = "サーバーとの接続が切断されました。"
	if kind == "idle_lost" then
		titleStr  = "ネットワーク切断（無操作タイムアウト）"
		reasonStr = "無操作状態が続いたため、サーバーから自動切断されました。"
	elseif kind == "failed" then
		titleStr  = "ネットワークエラー（接続失敗）"
		reasonStr = "ゲームサーバーへ接続できませんでした。しばらく待ってから再試行してください。"
	elseif kind == "chartransfer" then
		titleStr  = "ログアウト通知（キャラクター転送）"
		reasonStr = "キャラクター転送プロセスの完了のため、サーバーからログアウトされました。"
	end

	UI.SetText(win .. "Title", titleStr, { r = 248, g = 113, b = 113 })
	UI.SetText(win .. "InfoCardReasonText", reasonStr, { r = 254, g = 226, b = 226 })

	local winW = 424
	if hasSess then
		local metaStr = string.format("検知時刻: %s  |  PW再入力不要で目的の画面へ直行できます", hms)
		UI.SetText(win .. "InfoCardMetaText", metaStr, { r = 252, g = 165, b = 165 })

		WindowSetShowing(win .. "BtnRecShard", true)
		WindowSetShowing(win .. "BtnRecAcct", true)
		UI.SetButtonStyle(win .. "BtnRecChar", "primary", "同シャードのキャラ選択へ再接続（PW入力不要）")
		UI.SetButtonStyle(win .. "BtnRecShard", "default", "シャード選択画面へ移動")
		UI.SetButtonStyle(win .. "BtnRecAcct", "default", "アカウントID選択画面へ戻る")
		if UI.Buttons and UI.Buttons[win .. "BtnRecChar"] then
			UI.Buttons[win .. "BtnRecChar"].tooltip = "パスワード入力とシャード選択を自動スキップし、同じシャードのキャラクター選択画面へ直行します（前キャラ残留時も自動リトライ対応）"
		end

		local winH = 276
		WindowSetDimensions(win, winW, winH)
		if UI.Windows[win] then
			UI.Windows[win].width  = winW
			UI.Windows[win].height = winH
		end
	else
		local metaStr = string.format("検知時刻: %s  |  ログイン画面へ戻って再接続してください", hms)
		UI.SetText(win .. "InfoCardMetaText", metaStr, { r = 252, g = 165, b = 165 })

		WindowSetShowing(win .. "BtnRecShard", false)
		WindowSetShowing(win .. "BtnRecAcct", false)
		UI.SetButtonStyle(win .. "BtnRecChar", "primary", "ログイン画面へ戻る (OK)")
		if UI.Buttons and UI.Buttons[win .. "BtnRecChar"] then
			UI.Buttons[win .. "BtnRecChar"].tooltip = "ログイン画面（アカウント名・パスワード入力画面）へ戻ります"
		end

		local winH = 192
		WindowSetDimensions(win, winW, winH)
		if UI.Windows[win] then
			UI.Windows[win].width  = winW
			UI.Windows[win].height = winH
		end
	end
end

function SL.OpenDisconnectModal(kind)
	-- Immediately flush all current window positions & settings to disk on disconnect
	-- before any LOG_OUT event can set the C++ skip flag [0x00e3d52c + 0x1b4] = 1.
	SL.FlushAllSettingsToDiskNow()

	-- 1. Always sweep stale Idle Warning / SmartLogout / legacy Root*Dialog popups so windows never stack!
	local hadRecentIdleWarn = false
	local now = tonumber(Interface and Interface.TimeSinceLogin) or 0
	if SL.IdleWarnActive and not SL.IdleWarnIsPreview then
		hadRecentIdleWarn = true
	elseif SL.LastIdleWarnTime and (now - SL.LastIdleWarnTime) >= 0 and (now - SL.LastIdleWarnTime) <= 180 then
		hadRecentIdleWarn = true
	end

	SL.CloseIdleWarning(false)
	SL.CloseDialog(false)
	SL.CleanupLegacyRootDialogs()

	-- Stop AFK timer cleanly if it was active when connection dropped
	if Artemis.AFK and Artemis.AFK.Enabled then
		Artemis.AFK.Enabled = false
		if Artemis.AFK.UpdateAllVisuals then
			pcall(Artemis.AFK.UpdateAllVisuals)
		end
	end

	-- 2. Respect user preference if explicitly set to "standard"
	if SL.GetDisconnectStyle() == "standard" then
		if kind == "failed" and SL._OrigHandleConnectFailed then
			return SL._OrigHandleConnectFailed()
		elseif kind == "chartransfer" and SL._OrigHandleLoginRejected then
			return SL._OrigHandleLoginRejected()
		elseif SL._OrigHandleConnectLost then
			return SL._OrigHandleConnectLost()
		end
	end

	-- 3. Show Artemis Modern Disconnect & Smart Reconnect Modal
	if not SL.EnsureDisconnectWindowCreated() then
		if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.LOG_OUT then
			BroadcastEvent(SystemData.Events.LOG_OUT)
		end
		return
	end

	if kind == "lost" and hadRecentIdleWarn then
		SL.DisconnectReasonKind = "idle_lost"
	else
		SL.DisconnectReasonKind = kind or "lost"
	end
	SL.DisconnectClockStr = SL.GetClockHMS()

	local win = SL.DisconnectWindowName
	SL.RefreshDisconnectDialog()
	WindowSetShowing(win, true)
	SL.BringModalToFront(win)
end

function SL.OnInGameLoginRejected()
	local code = SystemData and SystemData.Login and tonumber(SystemData.Login.statusCode)
	if code == 7 then
		SL.FlushAllSettingsToDiskNow()
		SL.CleanupLegacyRootDialogs()
		local now = tonumber(Interface and Interface.TimeSinceLogin) or 0
		SL.LastIdleWarnTime  = now
		SL.LastIdleWarnClock = SL.GetClockHMS()

		local mode = SL.GetIdleWarnMode()
		if (Artemis.AFK and Artemis.AFK.Enabled) or mode == "auto_keepalive" then
			SL.CloseIdleWarning(false)
			SL.SendKeepAlivePing("auto")
			return
		elseif mode == "auto_afk" then
			SL.CloseIdleWarning(false)
			if Artemis.AFK and Artemis.AFK.SetEnabled then
				Artemis.AFK.SetEnabled(true)
			else
				SL.SendKeepAlivePing("auto")
			end
			if WindowUtils and WindowUtils.ChatPrint and SystemData and SystemData.ChatLogFilters then
				WindowUtils.ChatPrint(
					Artemis.W("[切断防止] サーバー無操作警告を検知 ➔ 自動でAFKモード(自動切断防止)を有効化しました。"),
					SystemData.ChatLogFilters.SYSTEM
				)
			end
			return
		end

		SL.OpenIdleWarning(false)
		return
	elseif code == 9 then
		SL.FlushAllSettingsToDiskNow()
		if InterfaceCore and InterfaceCore.IsInGame == true then
			SL.OpenDisconnectModal("chartransfer")
			return
		end
	end

	if SL._OrigHandleLoginRejected then
		return SL._OrigHandleLoginRejected()
	end
end

function SL.OnInGameConnectLost()
	SL.FlushAllSettingsToDiskNow()
	if InterfaceCore and InterfaceCore.IsInGame == true then
		SL.OpenDisconnectModal("lost")
		return
	end
	if SL._OrigHandleConnectLost then
		return SL._OrigHandleConnectLost()
	end
end

function SL.OnInGameConnectFailed()
	if InterfaceCore and InterfaceCore.IsInGame == true then
		SL.OpenDisconnectModal("failed")
		return
	end
	if SL._OrigHandleConnectFailed then
		return SL._OrigHandleConnectFailed()
	end
end

function SL.InstallNetworkHooks()
	if not InterfaceCore or SL._NetworkHooksInstalled then
		return
	end
	SL._NetworkHooksInstalled = true
	SL._OrigHandleLoginRejected = InterfaceCore.HandleLoginRejected
	SL._OrigHandleConnectLost   = InterfaceCore.HandleGameserverConnectLost
	SL._OrigHandleConnectFailed = InterfaceCore.HandleGameserverConnectFailed

	InterfaceCore.HandleLoginRejected           = SL.OnInGameLoginRejected
	InterfaceCore.HandleGameserverConnectLost   = SL.OnInGameConnectLost
	InterfaceCore.HandleGameserverConnectFailed = SL.OnInGameConnectFailed
end

function SL.BindRootNetworkEventHandlers()
	-- UOSA.exe caches the resolved Lua function object at WindowRegisterEventHandler("Root", ...)
	-- registration time (before Interface.xml loads). Unregister & re-register on "Root" so C++
	-- points directly to our hooked InterfaceCore.Handle* functions.
	SL.InstallNetworkHooks()
	if not (DoesWindowNameExist and DoesWindowNameExist("Root") and SystemData and SystemData.Events) then
		return
	end
	local bindings = {
		{ ev = SystemData.Events.LOGIN_REJECT,              fn = "InterfaceCore.HandleLoginRejected" },
		{ ev = SystemData.Events.GAMESERVER_CONNECT_LOST,   fn = "InterfaceCore.HandleGameserverConnectLost" },
		{ ev = SystemData.Events.GAMESERVER_CONNECT_FAILED, fn = "InterfaceCore.HandleGameserverConnectFailed" },
	}
	for i = 1, #bindings do
		local b = bindings[i]
		if b.ev then
			if WindowUnregisterEventHandler then
				pcall(WindowUnregisterEventHandler, "Root", b.ev)
			end
			if WindowRegisterEventHandler then
				pcall(WindowRegisterEventHandler, "Root", b.ev, b.fn)
			end
		end
	end
end

function SL.RestoreNetworkHooks()
	if not InterfaceCore or not SL._NetworkHooksInstalled then
		return
	end
	if SL._OrigHandleLoginRejected then
		InterfaceCore.HandleLoginRejected = SL._OrigHandleLoginRejected
	end
	if SL._OrigHandleConnectLost then
		InterfaceCore.HandleGameserverConnectLost = SL._OrigHandleConnectLost
	end
	if SL._OrigHandleConnectFailed then
		InterfaceCore.HandleGameserverConnectFailed = SL._OrigHandleConnectFailed
	end
	SL._NetworkHooksInstalled = false
end

function SL.RefreshLanguageUI()
	if DoesWindowNameExist(SL.WindowName) and WindowGetShowing(SL.WindowName) then
		SL._LastPopupMode = nil
		SL._LastPopupSec  = nil
		SL.RefreshDialog()
	end
	if DoesWindowNameExist(SL.IdleWarnWindowName) and WindowGetShowing(SL.IdleWarnWindowName) then
		SL.RefreshIdleWarnDialog(true)
	end
	if DoesWindowNameExist(SL.DisconnectWindowName) and WindowGetShowing(SL.DisconnectWindowName) then
		SL.RefreshDisconnectDialog()
	end
	SL._LastBarKey = nil
	SL.UpdateControlBarButton()
end

----------------------------------------------------------------
-- 6. Periodic Tick (0.00ms Idle When Ready & Closed)
----------------------------------------------------------------
function SL.OnTick(dt)
	-- Safe Exit countdown watcher (clamped dt <= 0.10s per tick so post-save frame spikes cannot expire it early):
	-- checks ASS_ACK every tick; if UOUILauncher.exe is not running, shows DXVK safe-exit guidance (A1)
	-- or falls back to native EXIT_GAME on non-DXVK environments.
	if SL._SafeExitPending then
		if SL.CheckSafeExitAcked() then
			SL._SafeExitPending = false
			SL._SafeExitRemaining = nil
			SL._SafeExitLastClock = nil
			if Artemis and Artemis.WriteLogoutTrace then
				Artemis.WriteLogoutTrace("SAFE_EXIT_ACKED_BY_LAUNCHER")
			end
			return
		end
		local now = tonumber(Interface and Interface.TimeSinceLogin) or 0
		local rawDt = tonumber(dt)
		if not rawDt then
			if SL._SafeExitLastClock then
				rawDt = now - SL._SafeExitLastClock
			else
				rawDt = 0.05
			end
		end
		SL._SafeExitLastClock = now
		if rawDt < 0.01 then rawDt = 0.01 end
		if rawDt > 0.10 then rawDt = 0.10 end
		SL._SafeExitRemaining = (tonumber(SL._SafeExitRemaining) or 1.50) - rawDt
		if SL._SafeExitRemaining <= 0 then
			SL._SafeExitPending = false
			SL._SafeExitRemaining = nil
			SL._SafeExitLastClock = nil
			pcall(SL.ClearExitSignalFiles)
			if SL.IsDxvkActive() then
				if Artemis and Artemis.WriteLogoutTrace then
					Artemis.WriteLogoutTrace("SAFE_EXIT_NO_LAUNCHER_DXVK_NOTICE")
				end
				SL.ShowSafeExitFallbackDialog()
			else
				if Artemis and Artemis.WriteLogoutTrace then
					Artemis.WriteLogoutTrace("SAFE_EXIT_FALLBACK_NATIVE")
				end
				if SL._OrigBroadcastEvent and SystemData and SystemData.Events and SystemData.Events.EXIT_GAME then
					SL._OrigBroadcastEvent(SystemData.Events.EXIT_GAME)
				end
			end
		end
		return
	end

	-- Live countdown update for Idle Warning modal ONLY when open (0.00ms when closed)
	if SL.IdleWarnActive then
		if DoesWindowNameExist(SL.IdleWarnWindowName) and WindowGetShowing(SL.IdleWarnWindowName) then
			SL.RefreshIdleWarnDialog(false)
		else
			SL.IdleWarnActive = false
		end
	end

	local remSec = SL.GetRemainingCombatSeconds()

	-- Auto-fire reserved logout the instant combat cooldown reaches 0s
	if SL.AutoLogoutTarget ~= nil and remSec <= 0 then
		local target = SL.AutoLogoutTarget
		SL.AutoLogoutTarget = nil
		SL.TriggerLogout(target)
		return
	end

	local popupOpen = DoesWindowNameExist(SL.WindowName) and WindowGetShowing(SL.WindowName)

	-- Fast idle exit when no cooldown, no reservation, and popup is closed
	if remSec <= 0 and SL.AutoLogoutTarget == nil and not popupOpen and SL._LastBarKey == "READY" then
		return
	end

	SL.UpdateControlBarButton()
	if popupOpen then
		SL.RefreshDialog()
	end
end

----------------------------------------------------------------
-- 7. Lifecycle Initialization & Shutdown
----------------------------------------------------------------
function SL.InstallExitGameHook()
	if SL._BroadcastHookInstalled or not BroadcastEvent then
		return
	end
	SL._BroadcastHookInstalled = true
	SL._OrigBroadcastEvent = BroadcastEvent
	BroadcastEvent = function(eventId, ...)
		if SystemData and SystemData.Events and eventId == SystemData.Events.EXIT_GAME then
			if SL.RequestSafeExitGame then
				SL.RequestSafeExitGame()
				return
			end
			pcall(SL.ClearCurrentSessionOnExit)
		end
		return SL._OrigBroadcastEvent(eventId, ...)
	end
end

-- Install network hooks & rebind Root event handlers immediately at script load time so even early
-- InterfaceCore.CreatePlayInterface disconnect checks are intercepted cleanly.
SL.BindRootNetworkEventHandlers()

-- Paired 16-bit XOR cipher key & salt multipliers (MUST match Login/Source/Login.lua STREAMER_CIPHER_KEY!)
local SL_SLM_CIPHER_KEY = { 0xA7, 0x5C, 0xE3, 0x91, 0x3D, 0x7A, 0xC4, 0x6E }

function SL.DecodeSlmWStringHex(hexStr, salt)
	if type(hexStr) ~= "string" or hexStr == "" or hexStr == "-" then return L"" end
	local len = string.len(hexStr)
	if len < 4 or (len % 4) ~= 0 then return L"" end
	local s = tonumber(salt) or 1
	local out = L""
	local charIdx = 0
	for pos = 1, len, 4 do
		charIdx = charIdx + 1
		local enc = tonumber(string.sub(hexStr, pos, pos + 3), 16)
		if not enc then return L"" end
		local k1 = SL_SLM_CIPHER_KEY[((charIdx + s - 1) % #SL_SLM_CIPHER_KEY) + 1]
		local k2 = SL_SLM_CIPHER_KEY[((charIdx * 3 + s) % #SL_SLM_CIPHER_KEY) + 1]
		local mask = ((k1 * 256) + k2 + (charIdx * 37) + (s * 97)) % 65536
		local code = SL.BitXor16(enc, mask)
		if code <= 0 then return L"" end
		out = out .. wstring.char(code)
	end
	return out
end

function SL.DecodeSlmStringHex(hexStr, salt)
	local w = SL.DecodeSlmWStringHex(hexStr, salt)
	if not w or w == L"" then return "" end
	local ok, s = pcall(WStringToString, w)
	return (ok and type(s) == "string") and s or ""
end

SL.StreamerModeActive     = false
SL.StreamerActiveSlot     = 1
SL.StreamerEditShard      = 16
SL.StreamerActiveCharSlot = 0
SL.StreamerAccts          = {}
SL.StreamerChars          = {}
SL._CachedPlayerAliasByRaw = {}
SL._InGameReady           = false

-- BUG-619 / BUG-620: Official Default UI Waypoint Display defaults for Self-Heal of legacy Artemis contamination
SL.FAV_SHARDS_FILE          = "logs/ArtemisFavShards.dat"
SL.FAV_SHARDS_FILE_FALLBACK = "UserInterface/Artemis/artemis_fav_shards.dat"
SL.DEFAULT_ATLAS_PLAYER_ICON = 22
SL.DEFAULT_RADAR_WAYPOINT_DEFS = {
	[4]  = { icon = 23, toggle = true  },
	[5]  = { icon = 32, toggle = true  },
	[6]  = { icon = 14, toggle = true  },
	[7]  = { icon = 2,  toggle = false },
	[8]  = { icon = 2,  toggle = false },
	[9]  = { icon = 5,  toggle = false },
	[10] = { icon = 11, toggle = false },
	[11] = { icon = 29, toggle = true  },
	[12] = { icon = 17, toggle = true  },
	[13] = { icon = 26, toggle = false },
}

-- BUG-620: UOSA C++ stores XML icon = displayIndex - 1 (displayIndex = xml_icon + 1).
function SL.ResolveWaypointDisplayOffset(dt)
	if type(dt) == "table" and type(dt.RADAR) == "table" and dt.RADAR[14] and type(dt.RADAR[14].displayIndex) == "number" then
		local r14 = dt.RADAR[14].displayIndex
		if r14 == 23 then return 1 end
		if r14 == 22 then return 0 end
	end
	return 1
end

function SL.CountSavedFavShardsInFile(filePath)
	if not filePath or filePath == "" then return 0 end
	local lines = SL.ReadRawLinesFromStore("ArtemisIGFavChk", filePath, nil)
	local count = 0
	for _, rawLine in ipairs(lines or {}) do
		local mp = string.find(rawLine, "FAV|", 1, true)
		if mp then
			count = 0
			local payload = string.gsub(string.sub(rawLine, mp + 4), "[\r\n%s]+$", "")
			if payload ~= "" and payload ~= "NONE" then
				local pos = 1
				while true do
					local sIdx, eIdx = string.find(payload, "%d+", pos)
					if not sIdx then break end
					count = count + 1
					pos = eIdx + 1
				end
			end
		end
	end
	return count
end

function SL.WriteFavShardsLineToFile(filePath, lineStr)
	if not filePath or filePath == "" then return false end
	if not (TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry and TextLogDestroy) then
		return false
	end
	local logName = "ArtemisIGFavMigrate"
	pcall(TextLogDestroy, logName)
	pcall(TextLogCreate, logName, 64)
	if TextLogSetShowTimestamp then pcall(TextLogSetShowTimestamp, logName, false) end
	if TextLogSetShowLogName then pcall(TextLogSetShowLogName, logName, false) end
	if TextLogSetShowFilterName then pcall(TextLogSetShowFilterName, logName, false) end
	if TextLogSetEnabled then pcall(TextLogSetEnabled, logName, true) end
	if TextLogClear then pcall(TextLogClear, logName) end
	pcall(TextLogSetIncrementalSaving, logName, true, filePath)
	pcall(TextLogAddEntry, logName, 1, StringToWString(lineStr))
	pcall(TextLogDestroy, logName)
	return true
end

-- BUG-619 / BUG-620: Detect and restore legacy contaminated WaypointDisplay values (ATLAS[14] >= 2000, RADAR[4..13] >= 1000).
-- Migrates any legacy favorite shards to .dat BEFORE clearing RADAR[4..13] so in-game reload never loses favorites.
-- Uses displayIndex = xml_icon + offset (+1 on live UOSA) and never modifies normal/custom values (< 1000 / < 2000).
function SL.HealContaminatedWaypoints(skipFlush)
	if not (WindowData and WindowData.WaypointDisplay and UOSetWaypointTypeDisplayInfo) then
		return 0
	end
	local registeredByUs = false
	if WindowData.WaypointDisplay.displayTypes == nil and WindowData.WaypointDisplay.Type ~= nil and RegisterWindowData then
		pcall(RegisterWindowData, WindowData.WaypointDisplay.Type, 0)
		registeredByUs = true
	end

	local healed = 0
	local dt = WindowData.WaypointDisplay.displayTypes
	if type(dt) == "table" then
		local wpOffset = SL.ResolveWaypointDisplayOffset(dt)
		if type(dt.ATLAS) == "table" then
			local a14 = dt.ATLAS[14]
			if a14 and type(a14.displayIndex) == "number" and a14.displayIndex >= 2000 then
				pcall(UOSetWaypointTypeDisplayInfo, 14, "ATLAS", SL.DEFAULT_ATLAS_PLAYER_ICON + wpOffset, true)
				healed = healed + 1
			end
		end
		if type(dt.RADAR) == "table" then
			-- BUG-620: Extract legacy favorite shards from RADAR[4..13] BEFORE restoring official defaults
			local legacyIds = {}
			local legacySeen = {}
			local contaminatedTypes = {}
			for chunkIdx = 1, 10 do
				local wtype = 3 + chunkIdx
				local entry = dt.RADAR[wtype]
				if entry and type(entry.displayIndex) == "number" and entry.displayIndex >= 1000 then
					contaminatedTypes[#contaminatedTypes + 1] = wtype
					local mask = math.floor(entry.displayIndex - 1000)
					local baseShardId = (chunkIdx - 1) * 20
					for bit = 0, 19 do
						if (mask % 2) == 1 then
							local sid = baseShardId + bit
							if not legacySeen[sid] then
								legacySeen[sid] = true
								legacyIds[#legacyIds + 1] = sid
							end
						end
						mask = math.floor(mask / 2)
					end
				end
			end

			if #legacyIds > 0 then
				local existingPri = SL.CountSavedFavShardsInFile(SL.FAV_SHARDS_FILE)
				local existingFb  = SL.CountSavedFavShardsInFile(SL.FAV_SHARDS_FILE_FALLBACK)
				if existingPri == 0 and existingFb == 0 then
					table.sort(legacyIds)
					local parts = {}
					for i = 1, #legacyIds do
						parts[i] = tostring(legacyIds[i])
					end
					local lineStr = "FAV|" .. table.concat(parts, ",")
					SL.WriteFavShardsLineToFile(SL.FAV_SHARDS_FILE, lineStr)
					SL.WriteFavShardsLineToFile(SL.FAV_SHARDS_FILE_FALLBACK, lineStr)
				end
			end

			for i = 1, #contaminatedTypes do
				local wtype = contaminatedTypes[i]
				local def = SL.DEFAULT_RADAR_WAYPOINT_DEFS[wtype]
				if def then
					pcall(UOSetWaypointTypeDisplayInfo, wtype, "RADAR", def.icon + wpOffset, def.toggle)
					healed = healed + 1
				end
			end
		end
	end

	if registeredByUs and UnregisterWindowData and WindowData.WaypointDisplay.Type ~= nil then
		pcall(UnregisterWindowData, WindowData.WaypointDisplay.Type, 0)
	end

	if healed > 0 and skipFlush ~= true and UserSettingsChanged then
		pcall(UserSettingsChanged)
	end
	return healed
end

function SL.SyncStreamerWaypointFromDisk(curKey)
	local lines = SL.ReadRawLinesFromStore("ArtemisIGSlm", SL.STREAMER_FILE, SL.STREAMER_FILE_FALLBACK)
	local foundState = false
	local isStreamerOn = false
	local activeSlot = 1
	local editShard = 16
	local activeCharSlot = 0
	SL.StreamerAccts = {}
	SL.StreamerChars = {}
	SL._CachedPlayerAliasByRaw = {}

	for _, rawLine in ipairs(lines or {}) do
		local markerPos = string.find(rawLine, "SLM|", 1, true)
		if markerPos then
			local payload = string.gsub(string.sub(rawLine, markerPos + 4), "[\r\n%s]+$", "")
			local fields = SL.SplitByPipe(payload)
			local recType = fields[1]
			if recType == "RESET" then
				SL.StreamerAccts = {}
				SL.StreamerChars = {}
			elseif recType == "STATE" then
				foundState = true
				isStreamerOn = (tonumber(fields[2]) == 1)
				local sl = tonumber(fields[3]) or 1
				if sl >= 1 and sl <= 8 then activeSlot = sl end
				local sh = tonumber(fields[4])
				if sh and sh >= 0 then editShard = sh end
				local csl = tonumber(fields[5])
				if csl and csl >= 1 and csl <= 7 then activeCharSlot = csl end
			elseif recType == "ACCT" then
				local sl = tonumber(fields[2])
				if sl and sl >= 1 and sl <= 8 then
					SL.StreamerAccts[sl] = {
						alias  = SL.DecodeSlmWStringHex(fields[3], sl * 11 + 1),
						realId = SL.DecodeSlmStringHex(fields[4],  sl * 11 + 2),
					}
				end
			elseif recType == "CHAR" then
				local sl = tonumber(fields[2])
				local sh = tonumber(fields[3])
				local cs = tonumber(fields[4])
				if sl and sl >= 1 and sl <= 8 and sh and sh >= 0 and cs and cs >= 1 and cs <= 7 then
					local saltBase = sl * 100 + (sh % 50) * 10 + cs
					SL.StreamerChars[sl] = SL.StreamerChars[sl] or {}
					SL.StreamerChars[sl][sh] = SL.StreamerChars[sl][sh] or {}
					SL.StreamerChars[sl][sh][cs] = {
						alias    = SL.DecodeSlmWStringHex(fields[5], saltBase + 1),
						realName = SL.DecodeSlmWStringHex(fields[6], saltBase + 2),
					}
				end
			end
		end
	end

	if not foundState then
		-- If logged in with a real account ID (not "Account N"), StreamerMode is definitely OFF
		if type(curKey) == "string" and curKey ~= "" and not string.find(curKey, "^Account %d+$") then
			foundState = true
			isStreamerOn = false
		end
	end

	SL.StreamerModeActive     = (isStreamerOn == true)
	SL.StreamerActiveSlot     = activeSlot
	SL.StreamerEditShard      = editShard
	SL.StreamerActiveCharSlot = activeCharSlot

	-- BUG-619: Never write 2000+ into UserSettings.xml Waypoints; instead Self-Heal any legacy contaminated entries.
	pcall(SL.HealContaminatedWaypoints, not SL._InGameReady)
end

function SL.WStringKey(wstr)
	if type(wstr) ~= "wstring" or wstr == L"" then return "" end
	local len = wstring.len(wstr) or 0
	if len <= 0 then return "" end
	local parts = {}
	for i = 1, len do
		parts[i] = string.format("%04X", wstring.byte(wstr, i) or 0)
	end
	return table.concat(parts, "")
end

-- BUG-207: Unicode-safe trim + ASCII-lowercase normalizer for exact & 2-pass matching
local function NormalizeWForMatch(wstr)
	if type(wstr) ~= "wstring" then return L"" end
	local len = wstring.len(wstr) or 0
	if len <= 0 then return L"" end
	local sIdx, eIdx = 1, len
	while sIdx <= eIdx do
		local c = wstring.byte(wstr, sIdx) or 0
		if c == 32 or c == 9 or c == 10 or c == 13 or c == 12288 then
			sIdx = sIdx + 1
		else
			break
		end
	end
	while eIdx >= sIdx do
		local c = wstring.byte(wstr, eIdx) or 0
		if c == 32 or c == 9 or c == 10 or c == 13 or c == 12288 then
			eIdx = eIdx - 1
		else
			break
		end
	end
	if sIdx > eIdx then return L"" end
	local trimmed = (sIdx == 1 and eIdx == len) and wstr or wstring.sub(wstr, sIdx, eIdx)
	if wstring.lower then
		local ok, low = pcall(wstring.lower, trimmed)
		if ok and type(low) == "wstring" then
			return low
		end
	end
	return trimmed
end

local function IsAlreadyKnownStreamerAlias(normRawW)
	if not normRawW or normRawW == L"" then return false end
	-- Preset names: "Character 1" .. "Character 7"
	for cSlot = 1, 7 do
		local pW = NormalizeWForMatch(StringToWString("Character " .. tostring(cSlot)))
		if normRawW == pW then
			return true
		end
	end
	-- Configured account aliases
	for s = 1, 8 do
		local acct = SL.StreamerAccts[s]
		if acct and acct.alias and acct.alias ~= L"" then
			if normRawW == NormalizeWForMatch(acct.alias) then
				return true
			end
		end
	end
	-- Configured character aliases across all slots & shards
	for s = 1, 8 do
		local byShard = SL.StreamerChars[s]
		if byShard then
			for _, shTable in pairs(byShard) do
				if type(shTable) == "table" then
					for cSlot = 1, 7 do
						local rec = shTable[cSlot]
						if rec and rec.alias and rec.alias ~= L"" then
							if normRawW == NormalizeWForMatch(rec.alias) then
								return true
							end
						end
					end
				end
			end
		end
	end
	return false
end

function SL.ResolvePlayerStreamerAlias(rawName, mobileId)
	if not SL.StreamerModeActive or rawName == nil then
		return rawName
	end
	if mobileId ~= nil then
		local mid = tonumber(mobileId) or 0
		local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
		if mid > 0 and pid > 0 and mid ~= pid then
			return rawName
		end
	end

	local isWStr = (type(rawName) == "wstring")
	local rawW = isWStr and rawName or ((Artemis and Artemis.W and Artemis.W(tostring(rawName))) or StringToWString(tostring(rawName)))
	if not rawW or rawW == L"" then
		return rawName
	end

	local cacheKey = SL.WStringKey(rawW)
	local cached = (cacheKey ~= "") and SL._CachedPlayerAliasByRaw[cacheKey] or nil
	if cached then
		return isWStr and cached.w or cached.s
	end

	-- BUG-207 Step 0: Idempotency guard — if rawW is already a configured/preset alias, return unchanged!
	local normRawW = NormalizeWForMatch(rawW)
	if IsAlreadyKnownStreamerAlias(normRawW) then
		local sameS = SL.NormalizeString(rawW)
		if cacheKey ~= "" then
			SL._CachedPlayerAliasByRaw[cacheKey] = { w = rawW, s = sameS }
		end
		return isWStr and rawW or sameS
	end

	local activeSlot = tonumber(SL.StreamerActiveSlot) or 1
	local curShard   = (tonumber(SL.OwnShardId) and SL.OwnShardId >= 0) and SL.OwnShardId or (tonumber(SL.StreamerEditShard) or 16)
	local resolvedW  = nil

	-- BUG-207: 2-pass matching (Pass 1: exact trimmed case-insensitive match; Pass 2: longest substring match)
	local function SearchSlotTable(slotIdx, shardIdx)
		local shTable = SL.StreamerChars[slotIdx] and SL.StreamerChars[slotIdx][shardIdx]
		if not shTable then return nil end

		-- Pass 1: Exact match priority
		for cSlot = 1, 7 do
			local rec = shTable[cSlot]
			if rec and rec.realName and rec.realName ~= L"" then
				local normRealW = NormalizeWForMatch(rec.realName)
				if normRealW ~= L"" and normRawW == normRealW then
					if rec.alias and rec.alias ~= L"" then
						return rec.alias
					end
					return (Artemis and Artemis.W and Artemis.W("Character " .. tostring(cSlot))) or StringToWString("Character " .. tostring(cSlot))
				end
			end
		end

		-- Pass 2: Longest substring match (for Paperdoll titles like "The Glorious Tetra")
		local bestLen = 0
		local bestW   = nil
		for cSlot = 1, 7 do
			local rec = shTable[cSlot]
			if rec and rec.realName and rec.realName ~= L"" then
				local normRealW = NormalizeWForMatch(rec.realName)
				local rLen = (normRealW ~= L"") and (wstring.len(normRealW) or 0) or 0
				if rLen > bestLen and wstring.find and wstring.find(normRawW, normRealW, 1, true) then
					bestLen = rLen
					if rec.alias and rec.alias ~= L"" then
						bestW = rec.alias
					else
						bestW = (Artemis and Artemis.W and Artemis.W("Character " .. tostring(cSlot))) or StringToWString("Character " .. tostring(cSlot))
					end
				end
			end
		end
		return bestW
	end

	-- 1. Check active slot & current shard
	resolvedW = SearchSlotTable(activeSlot, curShard)

	-- 2. Check active slot across any shard
	if not resolvedW and SL.StreamerChars[activeSlot] then
		for shId, _ in pairs(SL.StreamerChars[activeSlot]) do
			resolvedW = SearchSlotTable(activeSlot, shId)
			if resolvedW then break end
		end
	end

	-- 3. Check all slots across any shard
	if not resolvedW then
		for s = 1, 8 do
			if SL.StreamerChars[s] then
				for shId, _ in pairs(SL.StreamerChars[s]) do
					resolvedW = SearchSlotTable(s, shId)
					if resolvedW then break end
				end
			end
			if resolvedW then break end
		end
	end

	-- 4. BUG-207 Fallback: Prefer actually selected character slot over hardcoded Slot 1
	if not resolvedW then
		local selCharSlot = tonumber(SL.StreamerActiveCharSlot) or 0
		if selCharSlot < 1 or selCharSlot > 7 then
			local lastSel = UserData and UserData.Settings and UserData.Settings.Login and tonumber(UserData.Settings.Login.lastCharacterSelected)
			if lastSel ~= nil and lastSel >= 0 and lastSel <= 6 then
				selCharSlot = lastSel + 1
			end
		end
		local shTable = SL.StreamerChars[activeSlot] and SL.StreamerChars[activeSlot][curShard]
		if selCharSlot >= 1 and selCharSlot <= 7 then
			if shTable and shTable[selCharSlot] and shTable[selCharSlot].alias and shTable[selCharSlot].alias ~= L"" then
				resolvedW = shTable[selCharSlot].alias
			else
				resolvedW = (Artemis and Artemis.W and Artemis.W("Character " .. tostring(selCharSlot))) or StringToWString("Character " .. tostring(selCharSlot))
			end
		elseif shTable and shTable[1] and shTable[1].alias and shTable[1].alias ~= L"" then
			resolvedW = shTable[1].alias
		elseif SL.StreamerAccts[activeSlot] and SL.StreamerAccts[activeSlot].alias and SL.StreamerAccts[activeSlot].alias ~= L"" then
			resolvedW = SL.StreamerAccts[activeSlot].alias
		else
			resolvedW = (Artemis and Artemis.W and Artemis.W("Character 1")) or StringToWString("Character 1")
		end
	end

	local resolvedS = SL.NormalizeString(resolvedW)
	if resolvedS == "" then
		resolvedS = "Character 1"
	end
	if cacheKey ~= "" then
		SL._CachedPlayerAliasByRaw[cacheKey] = { w = resolvedW, s = resolvedS }
	end
	local resKey = SL.WStringKey(resolvedW)
	if resKey ~= "" and resKey ~= cacheKey then
		SL._CachedPlayerAliasByRaw[resKey] = { w = resolvedW, s = resolvedS }
	end
	return isWStr and resolvedW or resolvedS
end

Artemis.ResolvePlayerStreamerAlias = SL.ResolvePlayerStreamerAlias
pcall(SL.SyncStreamerWaypointFromDisk, "")

function SL.RefreshInGameStreamerNameDisplays()
	if not SL.StreamerModeActive then return end
	local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if pid > 0 and OverheadText and OverheadText.UpdateName then
		pcall(OverheadText.UpdateName, pid)
	end
	if PaperdollWindow and PaperdollWindow.RefreshAllOpenPaperdolls then
		pcall(PaperdollWindow.RefreshAllOpenPaperdolls)
	end
	if pid > 0 and MobileHealthBar and MobileHealthBar.UpdateName then
		pcall(MobileHealthBar.UpdateName, pid)
	end
	if PartyWindow and PartyWindow.ReflowDock then
		pcall(PartyWindow.ReflowDock)
	end
	if TargetWindow and TargetWindow.UpdateMobile and TargetWindow.TargetId == pid then
		pcall(TargetWindow.UpdateMobile)
	end
end

function SL.Initialize()
	SL.IsExitingGame = false
	SL._ExitSessionCleared = false
	SL._SafeExitPending = false
	SL._SafeExitDeadline = 0
	SL._PendingLogoutCommitted = false
	SL.AutoLogoutTarget = nil
	SL._LastBarKey = nil
	SL.IdleWarnActive = false
	SL.IdleWarnIsPreview = false

	pcall(SL.ClearExitSignalFiles)
	SL.LoadGuardSettings()
	SL.InstallExitGameHook()
	SL.BindRootNetworkEventHandlers()

	-- Cache this window's session record in In-Game Lua RAM (protects 2-window isolation)
	local entries, lastMeta = SL.LoadSessionStore()
	local curKey, curShard = SL.ResolveCurrentWindowIdentity()
	if curKey == "" and lastMeta and lastMeta.key ~= "" then
		curKey = lastMeta.key
	end
	if curShard < 0 and lastMeta and lastMeta.shardId and lastMeta.shardId >= 0 then
		curShard = lastMeta.shardId
	end

	SL.OwnAccountKey = curKey
	SL.OwnShardId = curShard

	-- Defer non-critical StreamerMode disk read & session writeback 1 tick after Frame 0
	if Artemis.Scheduler and Artemis.Scheduler.Register then
		Artemis.Scheduler.Register("SmartLogoutDeferredInit", "fast", function()
			if Artemis.Scheduler and Artemis.Scheduler.Unregister then
				pcall(Artemis.Scheduler.Unregister, "SmartLogoutDeferredInit")
			end
			SL._InGameReady = true
			pcall(SL.SyncStreamerWaypointFromDisk, curKey)
			pcall(SL.RefreshInGameStreamerNameDisplays)
			if curKey ~= "" and entries and entries[curKey] then
				local rec = SL.CopyRecord(entries[curKey])
				rec.nextTarget = "NONE"
				if curShard >= 0 then
					rec.targetShardId = curShard
				end
				rec.updatedAt = SL.GetNowTimestamp()
				SL.OwnSession = SL.CopyRecord(rec)
				entries[curKey] = rec
				SL.SaveSessionStore(entries, { key = curKey, shardId = rec.targetShardId })
			end
		end)
		Artemis.Scheduler.Register("SmartLogoutTick", "fast", SL.OnTick)
	else
		SL._InGameReady = true
		pcall(SL.SyncStreamerWaypointFromDisk, curKey)
		pcall(SL.RefreshInGameStreamerNameDisplays)
		if curKey ~= "" and entries[curKey] then
			local rec = SL.CopyRecord(entries[curKey])
			rec.nextTarget = "NONE"
			if curShard >= 0 then
				rec.targetShardId = curShard
			end
			rec.updatedAt = SL.GetNowTimestamp()
			SL.OwnSession = SL.CopyRecord(rec)
			entries[curKey] = rec
			SL.SaveSessionStore(entries, { key = curKey, shardId = rec.targetShardId })
		end
	end

	SL.UpdateControlBarButton()
end

function SL.Shutdown()
	SL.IdleWarnActive = false
	SL.IdleWarnIsPreview = false
	if DoesWindowNameExist and WindowSetShowing then
		if DoesWindowNameExist(SL.IdleWarnWindowName) then
			WindowSetShowing(SL.IdleWarnWindowName, false)
		end
		if DoesWindowNameExist(SL.DisconnectWindowName) then
			WindowSetShowing(SL.DisconnectWindowName, false)
		end
	end
	if Artemis.Scheduler and Artemis.Scheduler.Unregister then
		pcall(Artemis.Scheduler.Unregister, "SmartLogoutTick")
	end

	-- Restore InterfaceCore.Handle* before C++ resets Root for Pre-Game Login UI
	SL.RestoreNetworkHooks()

	-- If logging out via macro/disconnect (not Exit Game and not already committed by TriggerLogout),
	-- keep this window's session cached on disk with nextTarget="NONE" so 2-window state stays intact.
	if not SL.IsExitingGame and not SL._PendingLogoutCommitted and SL.OwnSession then
		pcall(SL.PersistOwnSessionTarget, "NONE")
	end
end

-- BUG-619 / BUG-620: Regression Self-Test for In-Game Waypoint Self-Heal, pre-heal fav migration & +1 offset
function SL.RunBug619SelfTest()
	local failures = {}
	local function check(cond, msg)
		if not cond then
			failures[#failures + 1] = msg
		end
	end

	local origWP       = WindowData and WindowData.WaypointDisplay
	local origSetWp    = UOSetWaypointTypeDisplayInfo
	local origFlush    = UserSettingsChanged
	local origRead     = SL.ReadRawLinesFromStore
	local origCountFav = SL.CountSavedFavShardsInFile
	local origWriteFav = SL.WriteFavShardsLineToFile

	local calls = {}
	local favWrites = {}
	local flushCount = 0

	local okRun, runErr = pcall(function()
		WindowData = WindowData or {}
		UOSetWaypointTypeDisplayInfo = function(wtype, mode, icon, toggle)
			calls[#calls + 1] = { wtype = wtype, mode = mode, icon = icon, toggle = toggle }
		end
		UserSettingsChanged = function()
			flushCount = flushCount + 1
		end
		SL.ReadRawLinesFromStore = function()
			return { "SLM|STATE|1|2|16|1" }
		end
		SL.CountSavedFavShardsInFile = function() return 0 end
		SL.WriteFavShardsLineToFile = function(path, lineStr)
			favWrites[#favWrites + 1] = { path = path, line = lineStr }
			return true
		end

		-- Case 1: Live UOSA +1 offset (RADAR[14]=23): ATLAS[14]=2001 & RADAR[4]=1001 migrate fav shard 0 BEFORE healing to 23 & 24
		calls = {}
		favWrites = {}
		flushCount = 0
		WindowData.WaypointDisplay = {
			displayTypes = {
				ATLAS = { [14] = { displayIndex = 2001 } },
				RADAR = { [4] = { displayIndex = 1001 }, [5] = { displayIndex = 33 }, [14] = { displayIndex = 23 } },
			},
		}
		local h1 = SL.HealContaminatedWaypoints(false)
		check(h1 == 2 and #calls == 2 and flushCount == 1, "Case 1a: Healed 2 contaminated entries and flushed once")
		check(#favWrites >= 1 and favWrites[1].line == "FAV|0", "Case 1b: Migrated shard 0 to .dat BEFORE clearing RADAR[4]")
		check(calls[1].wtype == 14 and calls[1].mode == "ATLAS" and calls[1].icon == 23 and calls[1].toggle == true,
			"Case 1c: ATLAS[14] restored to displayIndex=23 (XML icon=22)")
		check(calls[2].wtype == 4 and calls[2].mode == "RADAR" and calls[2].icon == 24 and calls[2].toggle == true,
			"Case 1d: RADAR[4] restored to displayIndex=24 (XML icon=23)")

		-- Case 2: Clean / custom values (< 1000 / < 2000) untouched and no flush
		calls = {}
		flushCount = 0
		WindowData.WaypointDisplay = {
			displayTypes = {
				ATLAS = { [14] = { displayIndex = 35 } },
				RADAR = { [4] = { displayIndex = 24 }, [13] = { displayIndex = 27 }, [14] = { displayIndex = 23 } },
			},
		}
		local h2 = SL.HealContaminatedWaypoints(false)
		check(h2 == 0 and #calls == 0 and flushCount == 0, "Case 2: Normal/custom values untouched")

		-- Case 3: SyncStreamerWaypointFromDisk never writes >= 1000
		calls = {}
		SL.SyncStreamerWaypointFromDisk("Account 2")
		for i = 1, #calls do
			check((tonumber(calls[i].icon) or 0) < 1000, "Case 3: SyncStreamerWaypointFromDisk never writes >= 1000")
		end
	end)

	if WindowData then WindowData.WaypointDisplay = origWP end
	UOSetWaypointTypeDisplayInfo = origSetWp
	UserSettingsChanged = origFlush
	SL.ReadRawLinesFromStore = origRead
	SL.CountSavedFavShardsInFile = origCountFav
	SL.WriteFavShardsLineToFile = origWriteFav

	if not okRun then
		failures[#failures + 1] = "RUNTIME_ERROR: " .. tostring(runErr)
	end
	return (#failures == 0), failures
end
