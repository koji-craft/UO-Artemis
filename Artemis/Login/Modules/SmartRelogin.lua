----------------------------------------------------------------
-- UO_Artemis Smart Relogin, Account Selector & Auto-Retry Engine
-- File: Login/Modules/SmartRelogin.lua
--
-- Keeps Login/Source/* 100% untouched via post-load hooks in
-- Login/InterfaceLogin.xml.
-- Features:
--   1. Registered Account Dropdown on STAGE_ACCOUNTPASSWORD
--      (UserInterface/Artemis/artemis_accounts.dat + logs/ mirror).
--   2. Persistent Encrypted Account / Password / Memo Store
--      (UserInterface/Artemis/artemis_session.dat + logs/ mirror —
--       dynamic seed + 16-bit XOR + Hex, retained across restarts).
--   3. Post-Logout Auto-Skip to Character Select / Shard Select /
--      Account Select + 1-click Back Navigation buttons.
--   4. Same-Shard Alt-Character Auto-Retry Polling (4.5s x 13 ≒ 60s)
--      when statusCode == 5 or 2 (suppressing ID/PW forced reset).
----------------------------------------------------------------

SmartRelogin = SmartRelogin or {}
local SR = SmartRelogin

SR.BUILD_VERSION          = "SR-v2.7"
SR.ACCOUNTS_FILE          = "UserInterface/Artemis/artemis_accounts.dat"
SR.ACCOUNTS_FILE_FALLBACK = "logs/artemis_accounts.dat"
SR.SESSION_FILE           = "UserInterface/Artemis/artemis_session.dat"
SR.SESSION_FILE_FALLBACK  = "logs/artemis_session.dat"
SR.STREAMER_FILE          = "UserInterface/Artemis/artemis_streamer.dat"
SR.DIAG_FILE              = "UserInterface/Artemis/artemis_relogin_diag.dat"
SR.DROPDOWN_PAGE_SIZE     = 6
SR.RETRY_INTERVAL         = 4.5
SR.RETRY_MAX_ATTEMPTS     = 13
SR.RETRY_MAX_SECONDS      = 60.0
SR.STEP_TIMEOUT           = 16.0

SR.RegisteredAccounts        = SR.RegisteredAccounts or {}
SR.LastSelectedAccountId     = SR.LastSelectedAccountId or ""
SR.LastSelectedShardId       = SR.LastSelectedShardId or -1
SR.MemorySessions            = SR.MemorySessions or {}
SR.AuthenticatedKeysInWindow = SR.AuthenticatedKeysInWindow or {}
SR.DeletedAccountIds         = SR.DeletedAccountIds or {}
SR.InvalidatedPassIds        = SR.InvalidatedPassIds or {}
SR.KnownDiskAccountsById     = SR.KnownDiskAccountsById or {}
SR.KnownDiskSessionsByKey    = SR.KnownDiskSessionsByKey or {}
SR.KnownDiskAccountsOrder    = SR.KnownDiskAccountsOrder or {}
SR.DiagLogLines              = SR.DiagLogLines or {}
SR.DiagStats                 = SR.DiagStats or {
	acctPLines = 0,
	acctFLines = 0,
	sessPLines = 0,
	sessFLines = 0,
	acctCount  = 0,
	pwCount    = 0,
	lastErr    = "",
}
SR.DropdownOpen              = false
SR.DropdownPage              = 1
SR.FramedButtons             = {}
SR.PendingAuth               = nil
SR.ActiveMaskedAccount       = nil
SR.PendingCharBannerText     = nil
SR.AwaitingCharEntry         = false
SR.LastAttemptShardId        = nil
SR.LastAttemptCharSlot       = nil
SR._ManualBlankRequested     = false
SR._UserClearedMaskedPassFor = nil
SR._StageAcctEnteredElapsed  = 0

SR.AutoNav = {
	active      = false,
	phase       = "IDLE",
	target      = "NONE",
	timer       = 0,
	stepTimeout = 0,
	uiKey       = "",
	account     = "",
	password    = "",
	shardId     = -1,
	bannerAfter = nil,
}

SR.RetryState = {
	active        = false,
	phase         = "IDLE",
	attempt       = 0,
	maxAttempts   = 13,
	timer         = 0,
	elapsedTotal  = 0,
	stepTimeout   = 0,
	uiKey         = "",
	account       = "",
	password      = "",
	shardId       = -1,
	charSlot      = 0,
	_lastRemSec   = -1,
	_lastPhaseTag = "",
}

-- Paired 16-bit XOR cipher key with Modules/SmartLogout.lua
local SESSION_CIPHER_KEY = { 0x9B, 0x4E, 0xD7, 0x63, 0xA5, 0x2F, 0xC8, 0x81 }

----------------------------------------------------------------
-- 1. UTF-8 / WString / Hex / Dynamic Seed XOR Utilities
----------------------------------------------------------------
function SR.W(str)
	if type(str) == "wstring" then return str end
	if Login and Login.W then
		return Login.W(tostring(str or ""))
	end
	return StringToWString(tostring(str or ""))
end

function SR.ToWString(val)
	if val == nil then return L"" end
	if type(val) == "wstring" then return val end
	return StringToWString(tostring(val))
end

function SR.NormalizeString(val)
	if val == nil then return "" end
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

function SR.SetEditBoxTextSync(editName, wVal)
	wVal = SR.ToWString(wVal)
	if DoesWindowNameExist and DoesWindowNameExist(editName) and TextEditBoxSetText then
		pcall(TextEditBoxSetText, editName, wVal)
	end
	if _G and type(_G[editName]) == "table" then
		_G[editName].Text = wVal
	end
end

function SR.SetLastUserNameSetting(idStr)
	if not (UserData and UserData.Settings and UserData.Settings.Login) then
		return
	end
	local s = tostring(idStr or "")
	pcall(function()
		if type(UserData.Settings.Login.lastUserName) == "wstring" then
			UserData.Settings.Login.lastUserName = SR.ToWString(s)
		else
			UserData.Settings.Login.lastUserName = s
		end
	end)
end

function SR.GetLiveEditBoxWString(editName)
	-- Always trust C++ TextEditBoxGetText (including L""!) when the EditBox window exists,
	-- because C++ TextEditBoxSetText(name, L"") clears the visual EditBox without clearing _G[name].Text.
	if DoesWindowNameExist and DoesWindowNameExist(editName) and TextEditBoxGetText then
		local ok, res = pcall(TextEditBoxGetText, editName)
		if ok and type(res) == "wstring" then
			if _G and type(_G[editName]) == "table" then
				_G[editName].Text = res
			end
			return res
		end
	end
	if _G and type(_G[editName]) == "table" and type(_G[editName].Text) == "wstring" then
		return _G[editName].Text
	end
	return L""
end

function SR.BitXor16(a, b)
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
		if a == 0 and b == 0 then break end
	end
	return res
end

function SR.SplitByPipe(str)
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

function SR.EncodePlainHex(str)
	if type(str) ~= "string" or str == "" then return "-" end
	local parts = {}
	for i = 1, string.len(str) do
		parts[i] = string.format("%02X", string.byte(str, i) or 0)
	end
	return table.concat(parts, "")
end

function SR.DecodePlainHex(hexStr)
	if type(hexStr) ~= "string" or hexStr == "" or hexStr == "-" then return "" end
	local len = string.len(hexStr)
	if len < 2 or (len % 2) ~= 0 then return "" end
	local chars = {}
	local idx = 0
	for pos = 1, len, 2 do
		local b = tonumber(string.sub(hexStr, pos, pos + 1), 16)
		if not b then return "" end
		idx = idx + 1
		chars[idx] = string.char(b)
	end
	return table.concat(chars, "")
end

function SR.EncodeWStringUTF16Hex(wstr)
	if not wstr or wstr == L"" then return "-" end
	if type(wstr) == "string" then
		wstr = SR.W(wstr)
	end
	local len = wstring.len(wstr)
	if not len or len <= 0 then return "-" end
	local parts = {}
	for i = 1, len do
		parts[i] = string.format("%04X", wstring.byte(wstr, i) or 0)
	end
	return table.concat(parts, "")
end

function SR.DecodeWStringUTF16Hex(hexStr)
	if type(hexStr) ~= "string" or hexStr == "" or hexStr == "-" then return L"" end
	local len = string.len(hexStr)
	if len < 4 or (len % 4) ~= 0 then return L"" end
	local out = L""
	for pos = 1, len, 4 do
		local code = tonumber(string.sub(hexStr, pos, pos + 3), 16)
		if not code then return L"" end
		out = out .. wstring.char(code)
	end
	return out
end

function SR.EncryptWithSeed(plainStr, seed)
	if type(plainStr) ~= "string" or plainStr == "" then return "-" end
	local s = tonumber(seed) or 13579
	local parts = {}
	local len = string.len(plainStr)
	for i = 1, len do
		local code = string.byte(plainStr, i) or 0
		local k1 = SESSION_CIPHER_KEY[((i + s - 1) % #SESSION_CIPHER_KEY) + 1]
		local k2 = SESSION_CIPHER_KEY[((i * 5 + s) % #SESSION_CIPHER_KEY) + 1]
		local mask = ((k1 * 256) + k2 + (i * 43) + (s * 131)) % 65536
		local enc = SR.BitXor16(code, mask)
		parts[i] = string.format("%04X", enc)
	end
	return table.concat(parts, "")
end

function SR.DecryptWithSeed(hexStr, seed)
	if type(hexStr) ~= "string" or hexStr == "" or hexStr == "-" then return "" end
	local len = string.len(hexStr)
	if len < 4 or (len % 4) ~= 0 then return "" end
	local s = tonumber(seed) or 13579
	local chars = {}
	local charIdx = 0
	for pos = 1, len, 4 do
		charIdx = charIdx + 1
		local enc = tonumber(string.sub(hexStr, pos, pos + 3), 16)
		if not enc then return "" end
		local k1 = SESSION_CIPHER_KEY[((charIdx + s - 1) % #SESSION_CIPHER_KEY) + 1]
		local k2 = SESSION_CIPHER_KEY[((charIdx * 5 + s) % #SESSION_CIPHER_KEY) + 1]
		local mask = ((k1 * 256) + k2 + (charIdx * 43) + (s * 131)) % 65536
		local code = SR.BitXor16(enc, mask)
		if code <= 0 or code > 255 then return "" end
		chars[charIdx] = string.char(code)
	end
	return table.concat(chars, "")
end

function SR.GetNowTimestamp()
	if GetCurrentDateTime then
		local ok, ts = pcall(GetCurrentDateTime)
		if ok and type(ts) == "number" and ts > 0 then
			return math.floor(ts)
		end
	end
	return 0
end

function SR.GenerateDynamicSeed(saltStr)
	local now = SR.GetNowTimestamp()
	local h = 21661
	local s = tostring(saltStr or "")
	for i = 1, string.len(s) do
		h = ((h * 31) + (string.byte(s, i) or 0)) % 50000
	end
	local rnd = math.random(101, 9999)
	local seed = ((now % 30000) + h + rnd) % 60000
	if seed < 1001 then
		seed = seed + 1001
	end
	return seed
end

----------------------------------------------------------------
-- 2. Dual-Path UAC-Safe Persistent Account & Memo Store
--    Primary:  UserInterface/Artemis/artemis_accounts.dat
--    Fallback: logs/artemis_accounts.dat
----------------------------------------------------------------
function SR.ReadLinesFromSingleFile(logName, filePath)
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

function SR.WriteLinesToSingleFile(logName, filePath, lines)
	if not filePath or filePath == "" or type(lines) ~= "table" then return false end
	if not (TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry and TextLogDestroy) then
		return false
	end
	pcall(TextLogDestroy, logName)
	pcall(TextLogCreate, logName, 512)
	if TextLogSetShowTimestamp then pcall(TextLogSetShowTimestamp, logName, false) end
	if TextLogSetShowLogName then pcall(TextLogSetShowLogName, logName, false) end
	if TextLogSetShowFilterName then pcall(TextLogSetShowFilterName, logName, false) end
	pcall(TextLogSetEnabled, logName, true)
	pcall(TextLogClear, logName)
	pcall(TextLogSetIncrementalSaving, logName, true, filePath)
	for _, line in ipairs(lines) do
		pcall(TextLogAddEntry, logName, 1, StringToWString(line))
	end
	pcall(TextLogDestroy, logName)
	return true
end

function SR.ReadRawLinesFromStore(logName, primaryPath, fallbackPath)
	local lines = SR.ReadLinesFromSingleFile(logName .. "P", primaryPath)
	if #lines > 0 then
		return lines, false
	end
	local fbLines = SR.ReadLinesFromSingleFile(logName .. "F", fallbackPath)
	return fbLines, (#fbLines > 0)
end

function SR.WriteRawLinesToStore(logName, primaryPath, fallbackPath, lines)
	if not (TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry and TextLogDestroy) then
		return false
	end
	SR.WriteLinesToSingleFile(logName .. "P", primaryPath, lines)
	SR.WriteLinesToSingleFile(logName .. "F", fallbackPath, lines)
	return true
end

function SR.LogDiag(tag, detail)
	local line = string.format("DIAG|%s|%s|%s", tostring(SR.BUILD_VERSION), tostring(tag or "EVT"), tostring(detail or ""))
	SR.DiagLogLines[#SR.DiagLogLines + 1] = line
	if #SR.DiagLogLines > 60 then
		table.remove(SR.DiagLogLines, 1)
	end
	if TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry and TextLogDestroy then
		local ln = "ArtemisReloginDiag"
		pcall(TextLogDestroy, ln)
		pcall(TextLogCreate, ln, 128)
		if TextLogSetShowTimestamp then pcall(TextLogSetShowTimestamp, ln, true) end
		if TextLogSetShowLogName then pcall(TextLogSetShowLogName, ln, false) end
		if TextLogSetShowFilterName then pcall(TextLogSetShowFilterName, ln, false) end
		pcall(TextLogSetEnabled, ln, true)
		pcall(TextLogClear, ln)
		pcall(TextLogSetIncrementalSaving, ln, true, SR.DIAG_FILE)
		for _, dl in ipairs(SR.DiagLogLines) do
			pcall(TextLogAddEntry, ln, 1, SR.ToWString(dl))
		end
		pcall(TextLogDestroy, ln)
	end
end

function SR.RecordDiagError(whereTag, errObj)
	local msg = tostring(errObj or "unknown")
	SR.DiagStats.lastErr = string.format("%s: %s", tostring(whereTag or "ERR"), msg)
	SR.LogDiag("ERROR", SR.DiagStats.lastErr)
	if SR.UpdateBuildVersionStamp then
		pcall(SR.UpdateBuildVersionStamp)
	end
end

function SR.ExtractCleanSlmLines(rawLines)
	local clean = {}
	for _, rawLine in ipairs(rawLines or {}) do
		local pos = string.find(rawLine, "SLM|", 1, true)
		if pos then
			local slm = string.gsub(string.sub(rawLine, pos), "[\r\n%s]+$", "")
			if slm ~= "" then
				clean[#clean + 1] = slm
			end
		end
	end
	return clean
end

function SR.SyncStreamerWaypointFlag()
	if UOSetWaypointTypeDisplayInfo and Login and Login.STREAMER_MAGIC_OFFSET then
		local slot = tonumber(Login.StreamerActiveAcctSlot) or 1
		if slot < 1 then slot = 1 end
		local modeBit = (Login.StreamerMode == true) and 1 or 0
		local val = Login.STREAMER_MAGIC_OFFSET + (slot * 2) + modeBit
		pcall(UOSetWaypointTypeDisplayInfo, 14, "ATLAS", val, true)
	end
end

function SR.ApplyStreamerLinesToLogin(rawLines)
	if not Login or type(rawLines) ~= "table" or #rawLines == 0 then
		return false
	end
	local appliedState = false
	for _, rawLine in ipairs(rawLines) do
		local markerPos = string.find(rawLine, "SLM|", 1, true)
		if markerPos then
			local payload = string.gsub(string.sub(rawLine, markerPos + 4), "[\r\n%s]+$", "")
			local fields = SR.SplitByPipe(payload)
			local recType = fields[1]
			if recType == "RESET" and Login.InitEmptyStreamerTable then
				Login.InitEmptyStreamerTable()
			elseif recType == "STATE" then
				Login.StreamerMode = (tonumber(fields[2]) == 1)
				appliedState = true
				local actSlot = tonumber(fields[3]) or 1
				if actSlot >= 1 and actSlot <= (Login.MAX_STREAMER_ACCOUNTS or 8) then
					Login.StreamerActiveAcctSlot = actSlot
				end
				local shId = tonumber(fields[4])
				if shId and shId >= 0 then
					Login.StreamerCfgEditShardId = shId
				end
				local charSlot = tonumber(fields[5])
				if charSlot and charSlot >= 1 and charSlot <= 7 then
					Login.StreamerActiveCharSlot = charSlot
				end
			elseif recType == "SHARD" then
				local shId = tonumber(fields[2])
				local shName = fields[3]
				if shId and shId >= 0 and shName and shName ~= "" and Login.LearnedShards then
					Login.LearnedShards[shId] = shName
				end
			elseif recType == "ACCT" then
				local slot = tonumber(fields[2])
				if slot and slot >= 1 and slot <= (Login.MAX_STREAMER_ACCOUNTS or 8) and Login.StreamerAccounts and Login.StreamerAccounts[slot] then
					local acct = Login.StreamerAccounts[slot]
					if Login.DecodeWStringHex then acct.alias = Login.DecodeWStringHex(fields[3], slot * 11 + 1) end
					if Login.DecodeStringHex then acct.realId = Login.DecodeStringHex(fields[4], slot * 11 + 2) end
					if Login.DecodeStringHex then acct.password = Login.DecodeStringHex(fields[5], slot * 11 + 3) end
				end
			elseif recType == "CHAR" then
				local slot = tonumber(fields[2])
				local shardId = tonumber(fields[3])
				local charSlotNum = tonumber(fields[4])
				if slot and slot >= 1 and slot <= (Login.MAX_STREAMER_ACCOUNTS or 8)
					and shardId and shardId >= 0
					and charSlotNum and charSlotNum >= 1 and charSlotNum <= (Login.MAX_STREAMER_CHARS or 7)
					and Login.GetCharacterSlotRecord then
					local saltBase = slot * 100 + (shardId % 50) * 10 + charSlotNum
					local rec = Login.GetCharacterSlotRecord(slot, shardId, charSlotNum, true)
					if rec then
						if Login.DecodeWStringHex then rec.alias = Login.DecodeWStringHex(fields[5], saltBase + 1) end
						if Login.DecodeWStringHex then rec.realName = Login.DecodeWStringHex(fields[6], saltBase + 2) end
					end
				end
			end
		end
	end

	if Login.MigrateOrphanCharacterAliases and Login.StreamerAccounts then
		for s = 1, (Login.MAX_STREAMER_ACCOUNTS or 8) do
			local acct = Login.StreamerAccounts[s]
			if acct and acct.shards then
				for shId, shardSlots in pairs(acct.shards) do
					local hasReal = false
					for c = 1, (Login.MAX_STREAMER_CHARS or 7) do
						if shardSlots[c] and shardSlots[c].realName and shardSlots[c].realName ~= L"" then
							hasReal = true
							break
						end
					end
					if hasReal then
						pcall(Login.MigrateOrphanCharacterAliases, s, shId)
					end
				end
			end
		end
	end
	return appliedState
end

function SR.BuildStreamerSlmLinesFromMemory()
	local lines = {
		"SLM|RESET|1",
		string.format(
			"SLM|STATE|%d|%d|%d|%d",
			(Login and Login.StreamerMode == true) and 1 or 0,
			tonumber(Login and Login.StreamerActiveAcctSlot) or 1,
			tonumber(Login and Login.StreamerCfgEditShardId) or 16,
			tonumber(Login and Login.StreamerActiveCharSlot) or 0
		),
	}
	if not Login then return lines end

	if Login.LearnedShards then
		for shId, shName in pairs(Login.LearnedShards) do
			if shId and shName and shName ~= "" then
				lines[#lines + 1] = string.format("SLM|SHARD|%d|%s", shId, shName)
			end
		end
	end

	local maxAccts = Login.MAX_STREAMER_ACCOUNTS or 8
	local maxChars = Login.MAX_STREAMER_CHARS or 7
	if Login.StreamerAccounts and Login.EncodeWStringHex and Login.EncodeStringHex then
		for s = 1, maxAccts do
			local acct = Login.StreamerAccounts[s]
			if acct then
				if (acct.alias and acct.alias ~= L"") or (acct.realId and acct.realId ~= "") or (acct.password and acct.password ~= "") then
					local encAlias = Login.EncodeWStringHex(acct.alias, s * 11 + 1)
					local encId    = Login.EncodeStringHex(acct.realId, s * 11 + 2)
					local encPass  = Login.EncodeStringHex(acct.password, s * 11 + 3)
					lines[#lines + 1] = string.format("SLM|ACCT|%d|%s|%s|%s", s, encAlias, encId, encPass)
				end
				if acct.shards then
					for shardId, shardSlots in pairs(acct.shards) do
						for cSlot = 1, maxChars do
							local rec = shardSlots[cSlot]
							if rec and ((rec.alias and rec.alias ~= L"") or (rec.realName and rec.realName ~= L"")) then
								local saltBase = s * 100 + (shardId % 50) * 10 + cSlot
								local encCAlias = Login.EncodeWStringHex(rec.alias, saltBase + 1)
								local encCReal  = Login.EncodeWStringHex(rec.realName, saltBase + 2)
								lines[#lines + 1] = string.format("SLM|CHAR|%d|%d|%d|%s|%s", s, shardId, cSlot, encCAlias, encCReal)
							end
						end
					end
				end
			end
		end
	end
	return lines
end

function SR.MirrorStreamerDataToPrimary()
	if not Login then return end
	local memLines = SR.BuildStreamerSlmLinesFromMemory()
	local srcPath = Login.STREAMER_DATA_FILE or "logs/StreamerLogin.dat"
	local fileLines = SR.ExtractCleanSlmLines(SR.ReadLinesFromSingleFile("ArtemisSlmMirrorSrc", srcPath))
	local cleanLines = (#memLines >= #fileLines) and memLines or fileLines
	SR.WriteLinesToSingleFile("ArtemisSlmMirrorDst", SR.STREAMER_FILE, cleanLines)
	SR.SyncStreamerWaypointFlag()
end

function SR.IsStreamerSlotPlaceholder(idStr)
	return type(idStr) == "string" and string.find(idStr, "^Account %d+$") ~= nil
end

function SR.ParseAccountLines(rawLines)
	local itemsById = {}
	local order = {}
	local tombstones = {}
	local stateAcctId = ""
	local stateShardId = -1
	local latestTs = 0

	for _, rawLine in ipairs(rawLines or {}) do
		local markerPos = string.find(rawLine, "AAC|", 1, true)
		if markerPos then
			local payload = string.sub(rawLine, markerPos + 4)
			payload = string.gsub(payload, "[\r\n%s]+$", "")
			local fields = SR.SplitByPipe(payload)
			local recType = fields[1]
			if recType == "RESET" then
				itemsById = {}
				order = {}
				tombstones = {}
				stateAcctId = ""
				stateShardId = -1
				latestTs = 0
			elseif recType == "STATE" then
				stateAcctId = SR.DecodePlainHex(fields[2])
				stateShardId = tonumber(fields[3]) or -1
			elseif recType == "DEL" then
				local delId = SR.DecodePlainHex(fields[2])
				local delTs = tonumber(fields[3]) or 1
				if delId ~= "" then
					tombstones[delId] = math.max(tombstones[delId] or 0, delTs)
					if delTs > latestTs then latestTs = delTs end
				end
			elseif recType == "ITEM" then
				local idStr = SR.DecodePlainHex(fields[3])
				local memoW = SR.DecodeWStringUTF16Hex(fields[4])
				local lastUsed = tonumber(fields[5]) or 0
				local lastShardId = tonumber(fields[6]) or -1
				local encSeed = tonumber(fields[7]) or 0
				local encPassHex = fields[8] or "-"
				if idStr ~= "" and not SR.IsStreamerSlotPlaceholder(idStr) and not SR.DeletedAccountIds[idStr] then
					if not itemsById[idStr] then
						order[#order + 1] = idStr
					end
					itemsById[idStr] = {
						id          = idStr,
						memoW       = memoW or L"",
						lastUsed    = lastUsed,
						lastShardId = lastShardId,
						encSeed     = encSeed,
						encPassHex  = encPassHex,
					}
					if lastUsed > latestTs then
						latestTs = lastUsed
					end
				end
			end
		end
	end

	return itemsById, order, stateAcctId, stateShardId, latestTs, tombstones
end

function SR.MergeAccountRecords(preferred, secondary)
	if not preferred then return secondary end
	if not secondary then return preferred end

	local idStr = preferred.id or secondary.id
	local pTs = tonumber(preferred.lastUsed) or 0
	local sTs = tonumber(secondary.lastUsed) or 0
	local newer = (pTs >= sTs) and preferred or secondary
	local older = (newer == preferred) and secondary or preferred

	local finalMemo = L""
	if preferred._memoExplicit then
		finalMemo = preferred.memoW or L""
	elseif secondary._memoExplicit then
		finalMemo = secondary.memoW or L""
	elseif newer.memoW and newer.memoW ~= L"" then
		finalMemo = newer.memoW
	elseif older.memoW and older.memoW ~= L"" then
		finalMemo = older.memoW
	end

	local nShard = tonumber(newer.lastShardId) or -1
	local oShard = tonumber(older.lastShardId) or -1
	local finalShard = (nShard >= 0) and nShard or oShard

	local finalSeed = 0
	local finalPassHex = "-"
	if not SR.InvalidatedPassIds[idStr] then
		local nSeed = tonumber(newer.encSeed) or 0
		local nPass = tostring(newer.encPassHex or "-")
		local oSeed = tonumber(older.encSeed) or 0
		local oPass = tostring(older.encPassHex or "-")
		if nSeed > 0 and nPass ~= "-" then
			finalSeed = nSeed
			finalPassHex = nPass
		elseif oSeed > 0 and oPass ~= "-" then
			finalSeed = oSeed
			finalPassHex = oPass
		end
	end

	return {
		id            = idStr,
		memoW         = finalMemo,
		lastUsed      = math.max(pTs, sTs),
		lastShardId   = finalShard,
		encSeed       = finalSeed,
		encPassHex    = finalPassHex,
		_memoExplicit = (preferred._memoExplicit or secondary._memoExplicit) or nil,
	}
end

function SR.ReadMergedAccountsFromDisk()
	local pLines = SR.ReadLinesFromSingleFile("ArtemisAcctLoadP", SR.ACCOUNTS_FILE)
	local fLines = SR.ReadLinesFromSingleFile("ArtemisAcctLoadF", SR.ACCOUNTS_FILE_FALLBACK)
	SR.DiagStats.acctPLines = #pLines
	SR.DiagStats.acctFLines = #fLines

	local pMap, pOrder, pStateId, pStateShard, pTs, pTombs = SR.ParseAccountLines(pLines)
	local fMap, fOrder, fStateId, fStateShard, fTs, fTombs = SR.ParseAccountLines(fLines)

	local tombs = {}
	for k, ts in pairs(pTombs) do tombs[k] = math.max(tombs[k] or 0, ts) end
	for k, ts in pairs(fTombs) do tombs[k] = math.max(tombs[k] or 0, ts) end
	for k, v in pairs(SR.DeletedAccountIds) do
		if v then
			tombs[k] = math.max(tombs[k] or 0, tonumber(v) or SR.GetNowTimestamp())
		end
	end

	local function isTombstoned(idStr, item)
		local delTs = tombs[idStr]
		if not delTs then return false end
		if SR.DeletedAccountIds[idStr] then return true end
		return delTs >= (tonumber(item and item.lastUsed) or 0)
	end

	local mergedList = {}
	local mergedMap = {}
	local differed = ((#pLines == 0 and #fLines > 0) or (#fLines == 0 and #pLines > 0))

	for _, idStr in ipairs(pOrder) do
		if not isTombstoned(idStr, pMap[idStr]) then
			local fItem = (fMap[idStr] and not isTombstoned(idStr, fMap[idStr])) and fMap[idStr] or nil
			local rec = SR.MergeAccountRecords(pMap[idStr], fItem)
			if fItem then
				if (pMap[idStr].memoW or L"") ~= (rec.memoW or L"")
					or tostring(pMap[idStr].encPassHex or "-") ~= tostring(rec.encPassHex or "-") then
					differed = true
				end
			elseif #fLines > 0 then
				differed = true
			end
			mergedMap[idStr] = rec
			mergedList[#mergedList + 1] = rec
		else
			differed = true
		end
	end

	for _, idStr in ipairs(fOrder) do
		if not mergedMap[idStr] and not isTombstoned(idStr, fMap[idStr]) then
			local rec = SR.MergeAccountRecords(fMap[idStr], nil)
			mergedMap[idStr] = rec
			mergedList[#mergedList + 1] = rec
			differed = true
		end
	end

	-- Merge monotonic in-RAM disk union cache so transient 2-window file sharing locks
	-- can never drop an account, memo, or encrypted password already seen in this VM.
	for _, idStr in ipairs(SR.KnownDiskAccountsOrder) do
		local kRec = SR.KnownDiskAccountsById[idStr]
		if kRec and not isTombstoned(idStr, kRec) then
			if mergedMap[idStr] then
				local prev = mergedMap[idStr]
				local combined = SR.MergeAccountRecords(prev, kRec)
				if (prev.memoW or L"") ~= (combined.memoW or L"")
					or tostring(prev.encPassHex or "-") ~= tostring(combined.encPassHex or "-") then
					differed = true
				end
				mergedMap[idStr] = combined
				for idx, item in ipairs(mergedList) do
					if item.id == idStr then
						mergedList[idx] = combined
						break
					end
				end
			else
				local copyRec = SR.MergeAccountRecords(kRec, nil)
				mergedMap[idStr] = copyRec
				mergedList[#mergedList + 1] = copyRec
				differed = true
			end
		end
	end

	for delId, _ in pairs(tombs) do
		SR.KnownDiskAccountsById[delId] = nil
		SR.KnownDiskSessionsByKey[delId] = nil
	end
	for _, item in ipairs(mergedList) do
		if item and item.id and item.id ~= "" then
			if not SR.KnownDiskAccountsById[item.id] then
				SR.KnownDiskAccountsOrder[#SR.KnownDiskAccountsOrder + 1] = item.id
			end
			SR.KnownDiskAccountsById[item.id] = SR.MergeAccountRecords(item, SR.KnownDiskAccountsById[item.id])
		end
	end

	for idStr, _ in pairs(mergedMap) do
		tombs[idStr] = nil
	end

	local stateAcctId = ""
	local stateShardId = -1
	if fTs > pTs and fStateId ~= "" and not tombs[fStateId] then
		stateAcctId = fStateId
		stateShardId = fStateShard
	elseif pStateId ~= "" and not tombs[pStateId] then
		stateAcctId = pStateId
		stateShardId = pStateShard
	elseif fStateId ~= "" and not tombs[fStateId] then
		stateAcctId = fStateId
		stateShardId = fStateShard
	end

	return mergedList, mergedMap, stateAcctId, stateShardId, differed, tombs
end

function SR.LoadRegisteredAccounts()
	local mergedList, mergedMap, stateAcctId, stateShardId, differed, tombs = SR.ReadMergedAccountsFromDisk()
	SR.RegisteredAccounts = mergedList
	SR.LastSelectedAccountId = stateAcctId
	SR.LastSelectedShardId = stateShardId

	-- Cross-hydrate from session store so accounts authenticated earlier are never lost
	-- even if one .dat file was missing or older across Admin / Non-Admin launches.
	local hydrated = false
	local sessEntries, sessLastMeta = SR.ReadMergedSessionFromDisk()
	for acctKey, sRec in pairs(sessEntries) do
		local realId, plainPass = SR.DecodeSessionRecord(sRec)
		local targetId = SR.NormalizeString((realId and realId ~= "") and realId or acctKey)
		local delTs = tombs and tombs[targetId]
		local sTs = tonumber(sRec.updatedAt) or 0
		if targetId ~= "" and plainPass and plainPass ~= ""
			and not SR.IsStreamerSlotPlaceholder(targetId)
			and not SR.DeletedAccountIds[targetId]
			and (not delTs or sTs > delTs) then
			local existing = mergedMap[targetId]
			if not existing then
				local seed = SR.GenerateDynamicSeed(targetId)
				local newItem = {
					id          = targetId,
					memoW       = L"",
					lastUsed    = sTs,
					lastShardId = tonumber(sRec.targetShardId) or -1,
					encSeed     = seed,
					encPassHex  = SR.EncryptWithSeed(plainPass, seed),
				}
				mergedMap[targetId] = newItem
				SR.RegisteredAccounts[#SR.RegisteredAccounts + 1] = newItem
				hydrated = true
			elseif not SR.InvalidatedPassIds[targetId]
				and ((tonumber(existing.encSeed) or 0) <= 0 or not existing.encPassHex or existing.encPassHex == "-") then
				local seed = SR.GenerateDynamicSeed(targetId)
				existing.encSeed = seed
				existing.encPassHex = SR.EncryptWithSeed(plainPass, seed)
				if (tonumber(existing.lastShardId) or -1) < 0 and (tonumber(sRec.targetShardId) or -1) >= 0 then
					existing.lastShardId = tonumber(sRec.targetShardId) or -1
				end
				hydrated = true
			end
		end
	end

	-- Sync LastSelectedAccountId with session store LAST metadata when session store was updated
	-- more recently (e.g. after logging out from a second account in-game via SmartLogout.lua).
	if sessLastMeta and sessLastMeta.key ~= ""
		and not SR.IsStreamerSlotPlaceholder(sessLastMeta.key)
		and not SR.DeletedAccountIds[sessLastMeta.key]
		and not (tombs and tombs[sessLastMeta.key]) then
		local curSelItem = (SR.LastSelectedAccountId ~= "") and mergedMap[SR.LastSelectedAccountId] or nil
		local curSelTs = curSelItem and (tonumber(curSelItem.lastUsed) or 0) or 0
		local sessKeyRec = sessEntries and sessEntries[sessLastMeta.key] or nil
		local sessKeyTs = sessKeyRec and (tonumber(sessKeyRec.updatedAt) or 0) or 0
		if SR.LastSelectedAccountId == "" or sessKeyTs > curSelTs then
			if SR.LastSelectedAccountId ~= sessLastMeta.key then
				SR.LastSelectedAccountId = sessLastMeta.key
				hydrated = true
			end
			local sh = tonumber(sessLastMeta.shardId) or -1
			if sh >= 0 and SR.LastSelectedShardId ~= sh then
				SR.LastSelectedShardId = sh
				hydrated = true
			end
		end
	end

	SR.DiagStats.acctCount = #SR.RegisteredAccounts
	if (differed or hydrated) and #SR.RegisteredAccounts > 0 then
		SR.SaveRegisteredAccounts()
	end
	local pwLoaded = SR.CountSavedPasswords and SR.CountSavedPasswords() or 0
	SR.LogDiag(
		"LOAD_ACCT",
		string.format(
			"pLines=%d fLines=%d accts=%d pw=%d sel=%s shard=%d",
			SR.DiagStats.acctPLines or 0,
			SR.DiagStats.acctFLines or 0,
			#SR.RegisteredAccounts,
			pwLoaded,
			tostring(SR.LastSelectedAccountId or ""),
			tonumber(SR.LastSelectedShardId) or -1
		)
	)
end

function SR.SaveRegisteredAccounts()
	-- Merge with any existing on-disk accounts (not explicitly deleted) before writing
	-- so partial/2-window saves can never wipe other registered accounts or memos.
	local diskList, _, diskStateId, diskStateShard, _, tombs = SR.ReadMergedAccountsFromDisk()
	local ramById = {}
	local mergedOrder = {}

	for _, item in ipairs(SR.RegisteredAccounts) do
		if item and type(item.id) == "string" and item.id ~= ""
			and not SR.IsStreamerSlotPlaceholder(item.id)
			and not SR.DeletedAccountIds[item.id] then
			tombs[item.id] = nil
			if not ramById[item.id] then
				mergedOrder[#mergedOrder + 1] = item.id
			end
			ramById[item.id] = item
		end
	end

	for _, dItem in ipairs(diskList) do
		if dItem and dItem.id ~= "" and not SR.DeletedAccountIds[dItem.id] and not tombs[dItem.id] then
			if ramById[dItem.id] then
				local rItem = ramById[dItem.id]
				if (tonumber(rItem.lastUsed) or 0) == 0 then
					rItem.lastUsed = tonumber(dItem.lastUsed) or 0
				end
				ramById[dItem.id] = SR.MergeAccountRecords(rItem, dItem)
			else
				ramById[dItem.id] = dItem
				mergedOrder[#mergedOrder + 1] = dItem.id
			end
		end
	end

	SR.RegisteredAccounts = {}
	for _, idStr in ipairs(mergedOrder) do
		SR.RegisteredAccounts[#SR.RegisteredAccounts + 1] = ramById[idStr]
	end

	if (not SR.LastSelectedAccountId or SR.LastSelectedAccountId == "")
		and diskStateId ~= "" and not SR.DeletedAccountIds[diskStateId] and not tombs[diskStateId]
		and #SR.RegisteredAccounts > 0 then
		SR.LastSelectedAccountId = diskStateId
		if (tonumber(SR.LastSelectedShardId) or -1) < 0 then
			SR.LastSelectedShardId = diskStateShard
		end
	end

	local lines = { "AAC|RESET|1" }

	if SR.LastSelectedAccountId and SR.LastSelectedAccountId ~= "" and not SR.DeletedAccountIds[SR.LastSelectedAccountId] then
		lines[#lines + 1] = string.format(
			"AAC|STATE|%s|%d",
			SR.EncodePlainHex(SR.LastSelectedAccountId),
			tonumber(SR.LastSelectedShardId) or -1
		)
	end

	for delId, delTs in pairs(tombs) do
		if type(delId) == "string" and delId ~= "" then
			lines[#lines + 1] = string.format("AAC|DEL|%s|%d", SR.EncodePlainHex(delId), tonumber(delTs) or 1)
		end
	end

	for idx, item in ipairs(SR.RegisteredAccounts) do
		if item and type(item.id) == "string" and item.id ~= "" then
			lines[#lines + 1] = string.format(
				"AAC|ITEM|%d|%s|%s|%d|%d|%d|%s",
				idx,
				SR.EncodePlainHex(item.id),
				SR.EncodeWStringUTF16Hex(item.memoW or L""),
				tonumber(item.lastUsed) or 0,
				tonumber(item.lastShardId) or -1,
				tonumber(item.encSeed) or 0,
				tostring(item.encPassHex or "-")
			)
		end
	end
	lines[#lines + 1] = "AAC|END|1"

	SR.DiagStats.acctCount = #SR.RegisteredAccounts
	local wrote = SR.WriteRawLinesToStore(
		"ArtemisAcctSaver",
		SR.ACCOUNTS_FILE,
		SR.ACCOUNTS_FILE_FALLBACK,
		lines
	)
	SR.LogDiag(
		"SAVE_ACCT",
		string.format("accts=%d sel=%s lines=%d", #SR.RegisteredAccounts, tostring(SR.LastSelectedAccountId or ""), #lines)
	)
	if SR.UpdateBuildVersionStamp then
		pcall(SR.UpdateBuildVersionStamp)
	end
	return wrote
end

function SR.FindRegisteredAccount(accountId)
	local target = SR.NormalizeString(accountId)
	if target == "" then return nil, nil end
	for idx, item in ipairs(SR.RegisteredAccounts) do
		if item.id == target then
			return item, idx
		end
	end
	return nil, nil
end

function SR.UpsertRegisteredAccount(accountId, memoW, shardId, plainPassword, explicitMemo)
	local idStr = SR.NormalizeString(accountId)
	if idStr == "" or SR.IsStreamerSlotPlaceholder(idStr) then return false end

	SR.DeletedAccountIds[idStr] = nil
	if plainPassword ~= nil and plainPassword ~= "" then
		SR.InvalidatedPassIds[idStr] = nil
	end

	local existing = SR.FindRegisteredAccount(idStr)
	local encSeed = existing and tonumber(existing.encSeed) or 0
	local encPassHex = existing and tostring(existing.encPassHex or "-") or "-"

	if plainPassword ~= nil then
		if plainPassword == "" then
			encSeed = 0
			encPassHex = "-"
		else
			encSeed = SR.GenerateDynamicSeed(idStr)
			encPassHex = SR.EncryptWithSeed(plainPassword, encSeed)
		end
	end

	local nowTs = math.max(SR.GetNowTimestamp(), (existing and tonumber(existing.lastUsed) or 0) + 1)

	if existing then
		if memoW ~= nil then
			existing.memoW = memoW
			if explicitMemo then
				existing._memoExplicit = true
			end
		end
		if shardId ~= nil and tonumber(shardId) and tonumber(shardId) >= 0 then
			existing.lastShardId = tonumber(shardId)
		end
		existing.encSeed = encSeed
		existing.encPassHex = encPassHex
		existing.lastUsed = nowTs
	else
		table.insert(SR.RegisteredAccounts, {
			id            = idStr,
			memoW         = memoW or L"",
			lastUsed      = nowTs,
			lastShardId   = (shardId and tonumber(shardId) and tonumber(shardId) >= 0) and tonumber(shardId) or -1,
			encSeed       = encSeed,
			encPassHex    = encPassHex,
			_memoExplicit = explicitMemo and true or nil,
		})
	end

	SR.LastSelectedAccountId = idStr
	if shardId ~= nil and tonumber(shardId) and tonumber(shardId) >= 0 then
		SR.LastSelectedShardId = tonumber(shardId)
	end
	local savedItem = SR.FindRegisteredAccount(idStr)
	if savedItem then
		if not SR.KnownDiskAccountsById[idStr] then
			SR.KnownDiskAccountsOrder[#SR.KnownDiskAccountsOrder + 1] = idStr
		end
		SR.KnownDiskAccountsById[idStr] = SR.MergeAccountRecords(savedItem, SR.KnownDiskAccountsById[idStr])
	end
	SR.SaveRegisteredAccounts()
	return true
end

function SR.TouchRegisteredAccountUsage(accountId, shardId)
	local idStr = SR.NormalizeString(accountId)
	if idStr == "" or SR.IsStreamerSlotPlaceholder(idStr) then return end
	SR.UpsertRegisteredAccount(idStr, nil, shardId, nil, false)
end

----------------------------------------------------------------
-- 3. Persistent Encrypted Credential & Relogin Target Store
--    Primary:  UserInterface/Artemis/artemis_session.dat
--    Fallback: logs/artemis_session.dat
----------------------------------------------------------------
function SR.ParseSessionLines(rawLines)
	local entries = {}
	local lastMeta = { key = "", shardId = -1 }
	local latestTs = 0

	for _, rawLine in ipairs(rawLines or {}) do
		local markerPos = string.find(rawLine, "ASS|", 1, true)
		if markerPos then
			local payload = string.sub(rawLine, markerPos + 4)
			payload = string.gsub(payload, "[\r\n%s]+$", "")
			local fields = SR.SplitByPipe(payload)
			local recType = fields[1]
			if recType == "RESET" then
				entries = {}
				lastMeta = { key = "", shardId = -1 }
				latestTs = 0
			elseif recType == "LAST" then
				lastMeta.key = SR.DecodePlainHex(fields[2])
				lastMeta.shardId = tonumber(fields[3]) or -1
			elseif recType == "SESS" then
				local acctKey = SR.DecodePlainHex(fields[2])
				local seed = tonumber(fields[3]) or 0
				local cipherHex = fields[4] or "-"
				local realIdHex = fields[5] or "-"
				local nextTarget = fields[6] or "NONE"
				local targetShardId = tonumber(fields[7]) or -1
				local updatedAt = tonumber(fields[8]) or 0
				if acctKey ~= "" and seed > 0 and cipherHex ~= "-"
					and not SR.DeletedAccountIds[acctKey]
					and not SR.InvalidatedPassIds[acctKey] then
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

function SR.ReadMergedSessionFromDisk()
	local pLines = SR.ReadLinesFromSingleFile("ArtemisSessLoadP", SR.SESSION_FILE)
	local fLines = SR.ReadLinesFromSingleFile("ArtemisSessLoadF", SR.SESSION_FILE_FALLBACK)
	SR.DiagStats.sessPLines = #pLines
	SR.DiagStats.sessFLines = #fLines

	local pEntries, pMeta, pTs = SR.ParseSessionLines(pLines)
	local fEntries, fMeta, fTs = SR.ParseSessionLines(fLines)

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

	-- Merge monotonic in-RAM session union cache so transient 2-window file locks never drop sessions
	for k, kRec in pairs(SR.KnownDiskSessionsByKey) do
		if k ~= "" and not SR.DeletedAccountIds[k] and not SR.InvalidatedPassIds[k] then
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
	for k, _ in pairs(SR.DeletedAccountIds) do
		SR.KnownDiskSessionsByKey[k] = nil
	end
	for k, _ in pairs(SR.InvalidatedPassIds) do
		SR.KnownDiskSessionsByKey[k] = nil
	end
	for k, rec in pairs(entries) do
		if k ~= "" and type(rec) == "table" and rec.cipherHex and rec.cipherHex ~= "-" then
			SR.KnownDiskSessionsByKey[k] = rec
		end
	end

	local lastMeta = { key = "", shardId = -1 }
	if fTs > pTs and fMeta.key ~= "" and not SR.DeletedAccountIds[fMeta.key] then
		lastMeta = fMeta
	elseif pMeta.key ~= "" and not SR.DeletedAccountIds[pMeta.key] then
		lastMeta = pMeta
	elseif fMeta.key ~= "" and not SR.DeletedAccountIds[fMeta.key] then
		lastMeta = fMeta
	end

	return entries, lastMeta, differed
end

function SR.LoadSessionStore()
	local entries, lastMeta, differed = SR.ReadMergedSessionFromDisk()

	-- Also hydrate from in-RAM RegisteredAccounts if any saved encrypted password is missing here
	for _, item in ipairs(SR.RegisteredAccounts or {}) do
		if item and item.id ~= "" and not entries[item.id]
			and not SR.DeletedAccountIds[item.id]
			and not SR.InvalidatedPassIds[item.id]
			and (tonumber(item.encSeed) or 0) > 0
			and item.encPassHex and item.encPassHex ~= "-" then
			local plainPass = SR.DecryptWithSeed(item.encPassHex, tonumber(item.encSeed))
			if plainPass and plainPass ~= "" then
				entries[item.id] = SR.BuildEncryptedRecord(item.id, item.id, plainPass, "NONE", item.lastShardId)
				differed = true
			end
		end
	end

	if differed and (lastMeta.key ~= "" or next(entries) ~= nil) then
		SR.SaveSessionStore(entries, lastMeta)
	end

	return entries, lastMeta
end

function SR.SaveSessionStore(entries, lastMeta)
	local diskEntries, diskMeta = SR.ReadMergedSessionFromDisk()
	local mergedEntries = {}

	for k, dRec in pairs(diskEntries) do
		if k ~= "" and not SR.DeletedAccountIds[k] and not SR.InvalidatedPassIds[k] then
			mergedEntries[k] = dRec
		end
	end
	if type(entries) == "table" then
		for k, rec in pairs(entries) do
			if type(k) == "string" and k ~= "" and not SR.DeletedAccountIds[k] and not SR.InvalidatedPassIds[k] then
				if type(rec) == "table" and rec.cipherHex and rec.cipherHex ~= "-" then
					mergedEntries[k] = rec
				end
			end
		end
	end

	local finalMeta = lastMeta
	if (not finalMeta or not finalMeta.key or finalMeta.key == "")
		and diskMeta and diskMeta.key ~= "" and not SR.DeletedAccountIds[diskMeta.key]
		and next(mergedEntries) ~= nil then
		finalMeta = diskMeta
	end

	local lines = { "ASS|RESET|1" }

	if finalMeta and type(finalMeta.key) == "string" and finalMeta.key ~= "" and not SR.DeletedAccountIds[finalMeta.key] then
		lines[#lines + 1] = string.format(
			"ASS|LAST|%s|%d",
			SR.EncodePlainHex(finalMeta.key),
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
		SR.KnownDiskSessionsByKey[k] = rec
		lines[#lines + 1] = string.format(
			"ASS|SESS|%s|%d|%s|%s|%s|%d|%d",
			SR.EncodePlainHex(k),
			tonumber(rec.seed) or 13579,
			tostring(rec.cipherHex or "-"),
			tostring(rec.realIdHex or "-"),
			tostring(rec.nextTarget or "NONE"),
			tonumber(rec.targetShardId) or -1,
			tonumber(rec.updatedAt) or 0
		)
	end
	lines[#lines + 1] = "ASS|END|1"

	SR.DiagStats.pwCount = #keys
	local wrote = SR.WriteRawLinesToStore(
		"ArtemisSessWriterLG",
		SR.SESSION_FILE,
		SR.SESSION_FILE_FALLBACK,
		lines
	)
	SR.LogDiag(
		"SAVE_SESS",
		string.format("keys=%d last=%s lines=%d", #keys, tostring(finalMeta and finalMeta.key or ""), #lines)
	)
	if SR.UpdateBuildVersionStamp then
		pcall(SR.UpdateBuildVersionStamp)
	end
	return wrote
end

function SR.BuildEncryptedRecord(uiKey, realAccount, password, nextTarget, shardId)
	local key = SR.NormalizeString(uiKey)
	local realId = SR.NormalizeString(realAccount)
	if key == "" then key = realId end
	if realId == "" then realId = key end
	local seed = SR.GenerateDynamicSeed(key)
	return {
		key           = key,
		seed          = seed,
		cipherHex     = SR.EncryptWithSeed(password, seed),
		realIdHex     = SR.EncryptWithSeed(realId, seed + 17),
		nextTarget    = nextTarget or "NONE",
		targetShardId = tonumber(shardId) or -1,
		updatedAt     = SR.GetNowTimestamp(),
	}
end

function SR.DecodeSessionRecord(rec)
	if type(rec) ~= "table" or not rec.seed or not rec.cipherHex or rec.cipherHex == "-" then
		return nil, nil
	end
	local pass = SR.DecryptWithSeed(rec.cipherHex, rec.seed)
	local realId = ""
	if rec.realIdHex and rec.realIdHex ~= "-" then
		realId = SR.DecryptWithSeed(rec.realIdHex, (tonumber(rec.seed) or 0) + 17)
	end
	if realId == "" then
		realId = rec.key or ""
	end
	if pass == "" or realId == "" then
		return nil, nil
	end
	return realId, pass
end

function SR.CommitAuthenticatedSession(uiKey, realAccount, password, shardId)
	local k = SR.NormalizeString(uiKey)
	local r = SR.NormalizeString(realAccount)
	local p = tostring(password or "")
	if r == "" or p == "" then return end
	if k == "" then k = r end

	SR.DeletedAccountIds[k] = nil
	SR.DeletedAccountIds[r] = nil
	SR.InvalidatedPassIds[k] = nil
	SR.InvalidatedPassIds[r] = nil

	local curShard = tonumber(shardId)
	if not curShard or curShard < 0 then
		if UserData and UserData.Settings and UserData.Settings.Login and UserData.Settings.Login.lastShardSelected ~= nil then
			curShard = tonumber(UserData.Settings.Login.lastShardSelected) or -1
		else
			curShard = -1
		end
	end

	SR.MemorySessions[k] = { realAccount = r, password = p, shardId = curShard }
	SR.MemorySessions[r] = { realAccount = r, password = p, shardId = curShard }
	SR.AuthenticatedKeysInWindow[k] = true
	SR.AuthenticatedKeysInWindow[r] = true
	SR.LastVerifiedAuth = { uiKey = k, realAccount = r, password = p, shardId = curShard }

	local entries = SR.LoadSessionStore()
	entries[k] = SR.BuildEncryptedRecord(k, r, p, "NONE", curShard)
	if r ~= k then
		entries[r] = SR.BuildEncryptedRecord(r, r, p, "NONE", curShard)
	end
	SR.SaveSessionStore(entries, { key = k, shardId = curShard })

	-- Also persist encrypted password + last selected ID in artemis_accounts.dat
	if not SR.IsStreamerSlotPlaceholder(r) then
		SR.UpsertRegisteredAccount(r, nil, curShard, p, false)
	end
end

function SR.InvalidateAccountSession(uiKey, realAccount)
	local k = SR.NormalizeString(uiKey)
	local r = SR.NormalizeString(realAccount)
	if k ~= "" then
		SR.MemorySessions[k] = nil
		SR.InvalidatedPassIds[k] = true
		SR.KnownDiskSessionsByKey[k] = nil
	end
	if r ~= "" then
		SR.MemorySessions[r] = nil
		SR.InvalidatedPassIds[r] = true
		SR.KnownDiskSessionsByKey[r] = nil
	end
	if SR.LastVerifiedAuth and (SR.LastVerifiedAuth.uiKey == k or SR.LastVerifiedAuth.realAccount == r) then
		SR.LastVerifiedAuth = nil
	end

	local entries, lastMeta = SR.LoadSessionStore()
	if k ~= "" then entries[k] = nil end
	if r ~= "" then entries[r] = nil end
	SR.SaveSessionStore(entries, lastMeta)

	local regItem = SR.FindRegisteredAccount(r ~= "" and r or k)
	if regItem then
		regItem.encSeed = 0
		regItem.encPassHex = "-"
		regItem.lastUsed = math.max(SR.GetNowTimestamp(), (tonumber(regItem.lastUsed) or 0) + 1)
		SR.SaveRegisteredAccounts()
	end
end

function SR.ClearExitSignalFiles()
	SR.WriteRawLinesToStore(
		"ArtemisLoginExitSig",
		"UserInterface/Artemis/artemis_exit_req.dat",
		"logs/artemis_exit_req.dat",
		{ "ASS_IDLE" }
	)
end

function SR.CheckSafeExitAcked()
	local pLines = SR.ReadLinesFromSingleFile("ArtemisLoginExitChkP", "UserInterface/Artemis/artemis_exit_req.dat")
	for _, line in ipairs(pLines) do
		if string.find(line, "ASS_ACK", 1, true) or string.find(line, "ASS_IDLE", 1, true) then
			return true
		end
	end
	local fLines = SR.ReadLinesFromSingleFile("ArtemisLoginExitChkF", "logs/artemis_exit_req.dat")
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

function SR.RequestSafeExitGame()
	if SR._SafeExitPending then
		return true
	end
	SR._SafeExitPending = true
	pcall(SR.PersistDraftOnExitGame)

	local ts = SR.GetNowTimestamp()
	local sw = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 0
	local sh = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 0
	SR._SafeExitNonce = (tonumber(SR._SafeExitNonce) or 0) + 1
	local payload = string.format("ASS_EXIT|%d|%d|%d|-|L%d", ts, sw, sh, SR._SafeExitNonce)

	local wrote = SR.WriteRawLinesToStore(
		"ArtemisLoginExitSig",
		"UserInterface/Artemis/artemis_exit_req.dat",
		"logs/artemis_exit_req.dat",
		{ payload }
	)
	if not wrote then
		SR._SafeExitPending = false
		if SR._OrigBroadcastEvent and SystemData and SystemData.Events and SystemData.Events.EXIT_GAME then
			SR._OrigBroadcastEvent(SystemData.Events.EXIT_GAME)
		end
		return false
	end

	SR._SafeExitTimer = 1.50
	return true
end

function SR.SanitizeColdBootSessionTargets()
	pcall(SR.ClearExitSignalFiles)
	local entries, lastMeta = SR.LoadSessionStore()
	local changed = false
	for _, rec in pairs(entries) do
		if type(rec) == "table" and rec.nextTarget and rec.nextTarget ~= "NONE" then
			rec.nextTarget = "NONE"
			changed = true
		end
	end
	if changed then
		SR.SaveSessionStore(entries, lastMeta)
	end
end

function SR.PersistDraftOnExitGame()
	-- Preserve saved accounts, encrypted passwords, and memos across client restarts!
	-- If both a valid ID and a real password were typed, save them; otherwise only update
	-- selection for already-registered accounts so unauthenticated typos aren't auto-added.
	if Login and Login.CurLoginStage == Login.STAGE_ACCOUNTPASSWORD and not Login.StreamerMode then
		local curId = SR.GetTypedUsername()
		if curId ~= "" and not SR.IsStreamerSlotPlaceholder(curId) then
			local rawPass = SR.NormalizeString(SR.GetLiveEditBoxWString("Password"))
			if rawPass ~= "" and rawPass ~= Login.STREAMER_DUMMY_PASS then
				SR.CommitAuthenticatedSession(curId, curId, rawPass, nil)
			elseif SR.FindRegisteredAccount(curId) ~= nil and SR.LastSelectedAccountId ~= curId then
				SR.LastSelectedAccountId = curId
				SR.SaveRegisteredAccounts()
			end
		end
	end
	SR.SanitizeColdBootSessionTargets()
end

function SR.GetSessionCredentialsForKey(acctKey)
	local k = SR.NormalizeString(acctKey)
	if k == "" then return nil, nil, nil end

	-- 1. Check in-RAM cache for this Login VM
	local mem = SR.MemorySessions[k]
	if mem and mem.realAccount ~= "" and mem.password ~= "" then
		return mem.realAccount, mem.password, mem.shardId
	end

	-- 2. Check persistent encrypted session store (works on BOTH cold start & warm relogin)
	local entries = SR.LoadSessionStore()
	local rec = entries[k]
	if rec then
		local realId, pass = SR.DecodeSessionRecord(rec)
		if realId and pass then
			SR.MemorySessions[k] = {
				realAccount = realId,
				password    = pass,
				shardId     = rec.targetShardId,
			}
			SR.AuthenticatedKeysInWindow[k] = true
			return realId, pass, rec.targetShardId
		end
	end

	-- 3. Fallback: check encrypted password stored alongside registered account record
	local regItem = SR.FindRegisteredAccount(k)
	if regItem and tonumber(regItem.encSeed) and tonumber(regItem.encSeed) > 0 and regItem.encPassHex and regItem.encPassHex ~= "-" then
		local pass = SR.DecryptWithSeed(regItem.encPassHex, tonumber(regItem.encSeed))
		if pass and pass ~= "" then
			SR.MemorySessions[k] = {
				realAccount = regItem.id,
				password    = pass,
				shardId     = regItem.lastShardId,
			}
			SR.AuthenticatedKeysInWindow[k] = true
			return regItem.id, pass, regItem.lastShardId
		end
	end

	return nil, nil, nil
end

function SR.GetActiveCredentials()
	local stageAcct = Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD] and Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD].Account or ""
	local stagePass = Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD] and Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD].Password or ""
	if stageAcct ~= "" and stagePass ~= "" and stagePass ~= Login.STREAMER_DUMMY_PASS then
		return stageAcct, stagePass, stageAcct
	end

	if SR.LastVerifiedAuth and SR.LastVerifiedAuth.realAccount ~= "" and SR.LastVerifiedAuth.password ~= "" then
		return SR.LastVerifiedAuth.realAccount, SR.LastVerifiedAuth.password, SR.LastVerifiedAuth.uiKey
	end

	local lastUser = ""
	if UserData and UserData.Settings and UserData.Settings.Login then
		lastUser = SR.NormalizeString(UserData.Settings.Login.lastUserName)
	end
	if lastUser ~= "" then
		local r, p = SR.GetSessionCredentialsForKey(lastUser)
		if r and p then
			return r, p, lastUser
		end
	end

	if SR.PendingAuth and SR.PendingAuth.realAccount ~= "" and SR.PendingAuth.password ~= "" then
		return SR.PendingAuth.realAccount, SR.PendingAuth.password, SR.PendingAuth.uiKey
	end

	return nil, nil, nil
end

----------------------------------------------------------------
-- 4. 9-Slice Framed Button Widget Controller & Text Helpers
----------------------------------------------------------------
function SR.TruncateAscii(str, maxLen)
	local s = tostring(str or "")
	maxLen = tonumber(maxLen) or 16
	if string.len(s) <= maxLen then
		return s
	end
	return string.sub(s, 1, math.max(1, maxLen - 2)) .. ".."
end

function SR.TruncateWString(wstr, maxChars)
	if not wstr or wstr == L"" then return L"" end
	if type(wstr) == "string" then
		wstr = SR.W(wstr)
	end
	maxChars = tonumber(maxChars) or 8
	local len = wstring.len(wstr) or 0
	if len <= maxChars then
		return wstr
	end
	local take = math.max(1, maxChars - 1)
	if wstring.sub then
		return wstring.sub(wstr, 1, take) .. SR.W("…")
	end
	local out = L""
	for i = 1, take do
		out = out .. wstring.char(wstring.byte(wstr, i) or 32)
	end
	return out .. SR.W("…")
end

function SR.SetupFramedButton(btnName, labelText, opts)
	if not DoesWindowNameExist(btnName) then return end
	opts = opts or {}

	local bw, bh = WindowGetDimensions(btnName)
	local lblScale = tonumber(opts.labelScale) or 1.0
	if bw and bh and bw > 0 and bh > 0 and DoesWindowNameExist(btnName .. "Label") then
		WindowSetScale(btnName .. "Label", lblScale)
		local inv = (lblScale > 0) and (1.0 / lblScale) or 1.0
		WindowSetDimensions(btnName .. "Label", math.max(16, math.floor((bw - 6) * inv)), math.max(16, math.floor((bh - 4) * inv)))
		WindowClearAnchors(btnName .. "Label")
		WindowAddAnchor(btnName .. "Label", "center", btnName, "center", 0, -1)
	end

	local normalColor = opts.color or { r = 235, g = 242, b = 255 }
	local hoverColor  = opts.hoverColor or { r = 255, g = 232, b = 105 }

	SR.FramedButtons[btnName] = {
		normalColor = normalColor,
		hoverColor  = hoverColor,
		tooltip     = opts.tooltip,
		onClick     = opts.onClick,
		disabled    = (opts.disabled == true),
		iconOnly    = (opts.iconTex ~= nil),
	}

	if DoesWindowNameExist(btnName .. "BG") then
		WindowSetAlpha(btnName .. "BG", opts.bgAlpha or 0.92)
	end

	if DoesWindowNameExist(btnName .. "Icon") then
		if opts.iconTex then
			WindowSetShowing(btnName .. "Icon", true)
			DynamicImageSetTexture(btnName .. "Icon", opts.iconTex, 0, 0)
			DynamicImageSetTextureDimensions(btnName .. "Icon", 32, 32)
			WindowSetTintColor(btnName .. "Icon", normalColor.r, normalColor.g, normalColor.b)
		else
			WindowSetShowing(btnName .. "Icon", false)
		end
	end

	if DoesWindowNameExist(btnName .. "Label") then
		if opts.iconTex then
			LabelSetText(btnName .. "Label", L"")
			WindowSetShowing(btnName .. "Label", false)
		else
			WindowSetShowing(btnName .. "Label", true)
			LabelSetText(btnName .. "Label", SR.W(labelText or ""))
			if opts.disabled then
				LabelSetTextColor(btnName .. "Label", 115, 122, 135)
			else
				LabelSetTextColor(btnName .. "Label", normalColor.r, normalColor.g, normalColor.b)
			end
		end
	end
end

function SR.SetFramedButtonLabel(btnName, labelText, colorOverride, disabledFlag)
	SR.SetFramedButtonWLabel(btnName, SR.W(labelText or ""), colorOverride, disabledFlag)
end

function SR.SetFramedButtonWLabel(btnName, wText, colorOverride, disabledFlag)
	local meta = SR.FramedButtons[btnName]
	if not meta or not DoesWindowNameExist(btnName) then return end
	if colorOverride then
		meta.normalColor = colorOverride
	end
	if disabledFlag ~= nil then
		meta.disabled = (disabledFlag == true)
	end
	if DoesWindowNameExist(btnName .. "Label") then
		LabelSetText(btnName .. "Label", wText or L"")
		if meta.disabled then
			LabelSetTextColor(btnName .. "Label", 115, 122, 135)
		else
			local c = meta.normalColor
			LabelSetTextColor(btnName .. "Label", c.r, c.g, c.b)
		end
	end
end

function SR.GetRenderedLabelWidth(labelWin)
	if not LabelGetTextDimensions or not DoesWindowNameExist(labelWin) then
		return nil
	end
	local ok, tw = pcall(LabelGetTextDimensions, labelWin)
	if ok and type(tw) == "number" and tw > 0 then
		return tw
	end
	return nil
end

function SR.ApplyFittedIdWithMemoLabel(labelWin, prefixW, idStr, memoW, maxWidthPx)
	if not DoesWindowNameExist(labelWin) then
		return false
	end
	prefixW = prefixW or L""
	idStr = tostring(idStr or "")
	maxWidthPx = tonumber(maxWidthPx) or 184

	local hasMemo = (memoW ~= nil and memoW ~= L"")
	if not hasMemo then
		local idLimit = string.len(idStr)
		local cand = prefixW .. StringToWString(idStr)
		LabelSetText(labelWin, cand)
		local tw = SR.GetRenderedLabelWidth(labelWin)
		if tw then
			while tw > maxWidthPx and idLimit > 6 do
				idLimit = idLimit - 1
				cand = prefixW .. StringToWString(SR.TruncateAscii(idStr, idLimit))
				LabelSetText(labelWin, cand)
				tw = SR.GetRenderedLabelWidth(labelWin) or 0
			end
		elseif idLimit > 18 then
			LabelSetText(labelWin, prefixW .. StringToWString(SR.TruncateAscii(idStr, 18)))
		end
		return false
	end

	local origMemoLen = wstring.len(memoW) or 0
	local memoLimit = origMemoLen
	local idLimit = string.len(idStr)

	local function buildW(iLim, mLim)
		local iPart = (iLim < string.len(idStr)) and SR.TruncateAscii(idStr, iLim) or idStr
		local mPart = (mLim < origMemoLen) and SR.TruncateWString(memoW, mLim) or memoW
		return prefixW .. StringToWString(iPart) .. SR.W(" (") .. mPart .. SR.W(")")
	end

	LabelSetText(labelWin, buildW(idLimit, memoLimit))
	local tw = SR.GetRenderedLabelWidth(labelWin)
	if tw then
		local guard = 0
		while tw > maxWidthPx and guard < 40 do
			guard = guard + 1
			if idLimit > 12 then
				idLimit = idLimit - 1
			elseif memoLimit > 3 then
				memoLimit = memoLimit - 1
			elseif idLimit > 7 then
				idLimit = idLimit - 1
			else
				break
			end
			LabelSetText(labelWin, buildW(idLimit, memoLimit))
			tw = SR.GetRenderedLabelWidth(labelWin) or 0
		end
	else
		memoLimit = math.min(origMemoLen, 5)
		idLimit = math.min(string.len(idStr), 11)
		LabelSetText(labelWin, buildW(idLimit, memoLimit))
	end

	return (memoLimit < origMemoLen)
end

function SR.ApplyFittedSubHintMemo(memoW, maxWidthPx)
	local labelWin = "SmartReloginInlineMemoText"
	if not DoesWindowNameExist(labelWin) then return end
	if not memoW or memoW == L"" then
		LabelSetText(labelWin, L"")
		return
	end
	maxWidthPx = tonumber(maxWidthPx) or 196
	local prefixW = SR.W("メモ: ")
	local origLen = wstring.len(memoW) or 0
	local limit = origLen

	LabelSetText(labelWin, prefixW .. memoW)
	local tw = SR.GetRenderedLabelWidth(labelWin)
	if tw then
		while tw > maxWidthPx and limit > 3 do
			limit = limit - 1
			LabelSetText(labelWin, prefixW .. SR.TruncateWString(memoW, limit))
			tw = SR.GetRenderedLabelWidth(labelWin) or 0
		end
	elseif origLen > 10 then
		LabelSetText(labelWin, prefixW .. SR.TruncateWString(memoW, 10))
	end
end

function SR.OnInlineMemoHover()
	if not Tooltips or not Tooltips.CreateTextOnlyTooltip then return end
	local curId = SR.GetTypedUsername()
	local regItem = (curId ~= "" and SR.FindRegisteredAccount(curId)) or nil
	local tip
	if regItem and regItem.memoW and regItem.memoW ~= L"" then
		tip = SR.W("登録メモ: ") .. regItem.memoW
	elseif regItem then
		tip = SR.W("メモ未設定（右の [メモ編集] から用途メモを登録できます）")
	else
		tip = SR.W("ログイン成功時、または [＋登録] ボタンでアカウントとメモを保存します")
	end
	Tooltips.CreateTextOnlyTooltip("SmartReloginInlineMemo", tip)
	Tooltips.Finalize()
	Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
end

function SR.ResolveFramedButtonRoot(winName)
	if not winName then return nil end
	if SR.FramedButtons[winName] then return winName end
	if WindowGetParent and DoesWindowNameExist(winName) then
		local p = WindowGetParent(winName)
		if p and SR.FramedButtons[p] then
			return p
		end
	end
	return nil
end

function SR.OnFramedBtnClick()
	local raw = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local btnName = SR.ResolveFramedButtonRoot(raw)
	if not btnName then return end
	local meta = SR.FramedButtons[btnName]
	if not meta or meta.disabled then return end
	if type(meta.onClick) == "function" then
		meta.onClick(btnName)
	end
end

function SR.OnFramedBtnHover()
	local raw = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local btnName = SR.ResolveFramedButtonRoot(raw)
	if not btnName then return end
	local meta = SR.FramedButtons[btnName]
	if not meta then return end

	if not meta.disabled then
		local hc = meta.hoverColor
		if meta.iconOnly and DoesWindowNameExist(btnName .. "Icon") then
			WindowSetTintColor(btnName .. "Icon", hc.r, hc.g, hc.b)
		elseif DoesWindowNameExist(btnName .. "Label") then
			LabelSetTextColor(btnName .. "Label", hc.r, hc.g, hc.b)
		end
	end

	if meta.tooltip and meta.tooltip ~= "" and Tooltips and Tooltips.CreateTextOnlyTooltip then
		Tooltips.CreateTextOnlyTooltip(btnName, SR.W(meta.tooltip))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function SR.OnFramedBtnHoverEnd()
	local raw = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local btnName = SR.ResolveFramedButtonRoot(raw)
	if not btnName then return end
	local meta = SR.FramedButtons[btnName]
	if not meta then return end

	if meta.iconOnly and DoesWindowNameExist(btnName .. "Icon") then
		if meta.disabled then
			WindowSetTintColor(btnName .. "Icon", 115, 122, 135)
		else
			local nc = meta.normalColor
			WindowSetTintColor(btnName .. "Icon", nc.r, nc.g, nc.b)
		end
	elseif DoesWindowNameExist(btnName .. "Label") then
		if meta.disabled then
			LabelSetTextColor(btnName .. "Label", 115, 122, 135)
		else
			local nc = meta.normalColor
			LabelSetTextColor(btnName .. "Label", nc.r, nc.g, nc.b)
		end
	end
end

----------------------------------------------------------------
-- 5. Account Dropdown & Registration UI (STAGE_ACCOUNTPASSWORD)
----------------------------------------------------------------
function SR.GetTypedUsername()
	return SR.NormalizeString(SR.GetLiveEditBoxWString("Username"))
end

function SR.SetTransientSubHint(msgStr, r, g, b)
	SR.TransientSubHint = {
		text = SR.W(msgStr or ""),
		r    = r or 120,
		g    = g or 255,
		b    = b or 170,
	}
end

function SR.CountSavedPasswords()
	local pwIds = {}
	for _, item in ipairs(SR.RegisteredAccounts or {}) do
		if item and item.id and item.id ~= "" and not SR.DeletedAccountIds[item.id] and not SR.InvalidatedPassIds[item.id] then
			if (tonumber(item.encSeed) or 0) > 0 and item.encPassHex and item.encPassHex ~= "-" then
				local p = SR.DecryptWithSeed(item.encPassHex, tonumber(item.encSeed))
				if p and p ~= "" then
					pwIds[item.id] = true
				end
			end
		end
	end
	for k, rec in pairs(SR.KnownDiskSessionsByKey or {}) do
		if k ~= "" and not SR.DeletedAccountIds[k] and not SR.InvalidatedPassIds[k] and not SR.IsStreamerSlotPlaceholder(k) then
			local realId, p = SR.DecodeSessionRecord(rec)
			if realId and p and p ~= "" then
				pwIds[realId] = true
			end
		end
	end
	for k, mem in pairs(SR.MemorySessions or {}) do
		if k ~= "" and mem and mem.realAccount and mem.realAccount ~= "" and mem.password and mem.password ~= "" and not SR.IsStreamerSlotPlaceholder(mem.realAccount) then
			pwIds[mem.realAccount] = true
		end
	end
	local n = 0
	for _ in pairs(pwIds) do
		n = n + 1
	end
	SR.DiagStats.pwCount = n
	SR.DiagStats.acctCount = #(SR.RegisteredAccounts or {})
	return n
end

function SR.BuildComboDiagTooltip()
	local pwCnt = SR.CountSavedPasswords()
	local acctCnt = #(SR.RegisteredAccounts or {})
	local curId = SR.GetTypedUsername()
	local regItem = (curId ~= "" and SR.FindRegisteredAccount(curId)) or nil
	local hasMemo = (regItem and regItem.memoW and regItem.memoW ~= L"") and "あり" or "なし"
	local statusLine = (SR.DiagStats.lastErr and SR.DiagStats.lastErr ~= "")
		and ("ERR: " .. SR.DiagStats.lastErr)
		or "読込OK"
	return string.format(
		"登録済みアカウント一覧（プルダウン）を開閉します\n[Artemis %s | %s]\n・登録アカウント: %d件 / PW保持: %d件 (現在IDメモ: %s)\n・accounts.dat: Primary %d行 / Fallback %d行\n・session.dat: Primary %d行 / Fallback %d行\n・診断ログ: %s",
		tostring(SR.BUILD_VERSION),
		statusLine,
		acctCnt,
		pwCnt,
		hasMemo,
		tonumber(SR.DiagStats.acctPLines) or 0,
		tonumber(SR.DiagStats.acctFLines) or 0,
		tonumber(SR.DiagStats.sessPLines) or 0,
		tonumber(SR.DiagStats.sessFLines) or 0,
		tostring(SR.DIAG_FILE)
	)
end

function SR.UpdateBuildVersionStamp()
	if DoesWindowNameExist and DoesWindowNameExist("LoginBuildVersion") then
		if SR.DiagStats and SR.DiagStats.lastErr and SR.DiagStats.lastErr ~= "" then
			local shortErr = SR.TruncateAscii(SR.DiagStats.lastErr, 42)
			LabelSetText("LoginBuildVersion", SR.W(string.format("[%s ERR] %s", SR.BUILD_VERSION, shortErr)))
			LabelSetTextColor("LoginBuildVersion", 255, 115, 115)
		end
	end

	if SR.FramedButtons and SR.FramedButtons["SmartReloginComboBtn"] then
		SR.FramedButtons["SmartReloginComboBtn"].tooltip = SR.BuildComboDiagTooltip()
	end
end

function SR.ResolvePreferredStartupAccountId()
	local entries, lastMeta = SR.LoadSessionStore()
	local selId = (SR.LastSelectedAccountId and not SR.IsStreamerSlotPlaceholder(SR.LastSelectedAccountId) and not SR.DeletedAccountIds[SR.LastSelectedAccountId])
		and SR.LastSelectedAccountId or ""
	local metaId = (lastMeta and type(lastMeta.key) == "string" and lastMeta.key ~= "" and not SR.IsStreamerSlotPlaceholder(lastMeta.key) and not SR.DeletedAccountIds[lastMeta.key])
		and lastMeta.key or ""

	if selId ~= "" and metaId ~= "" and selId ~= metaId then
		local selItem = SR.FindRegisteredAccount(selId)
		local selTs = selItem and (tonumber(selItem.lastUsed) or 0) or 0
		local metaRec = entries and entries[metaId] or nil
		local metaTs = metaRec and (tonumber(metaRec.updatedAt) or 0) or 0
		if metaTs > selTs then
			return metaId
		end
		return selId
	end
	if selId ~= "" then return selId end
	if metaId ~= "" then return metaId end

	if UserData and UserData.Settings and UserData.Settings.Login then
		local lastUser = SR.NormalizeString(UserData.Settings.Login.lastUserName)
		if lastUser ~= "" and not SR.IsStreamerSlotPlaceholder(lastUser)
			and not SR.DeletedAccountIds[lastUser] then
			if #SR.RegisteredAccounts == 0 or SR.FindRegisteredAccount(lastUser) ~= nil or (entries and entries[lastUser] ~= nil) then
				return lastUser
			end
		end
	end

	if #SR.RegisteredAccounts > 0 and SR.RegisteredAccounts[1].id and SR.RegisteredAccounts[1].id ~= "" then
		return SR.RegisteredAccounts[1].id
	end

	local typed = SR.GetTypedUsername()
	if typed ~= "" and not SR.IsStreamerSlotPlaceholder(typed) then
		return typed
	end

	return ""
end

function SR.ApplyAccountToLoginFields(accountId, focusTarget, persistSelection)
	local idStr = SR.NormalizeString(accountId)
	if idStr == "" or Login.StreamerMode then return end

	SR._ManualBlankRequested = false
	SR._UserClearedMaskedPassFor = nil
	SR.TransientSubHint = nil
	SR._LastObservedTypedUser = idStr
	SR.SetEditBoxTextSync("Username", StringToWString(idStr))
	SR.SetLastUserNameSetting(idStr)

	if persistSelection then
		SR.LastSelectedAccountId = idStr
		SR.SaveRegisteredAccounts()
		local entries, lastMeta = SR.LoadSessionStore()
		local keepShard = (lastMeta and tonumber(lastMeta.shardId)) or -1
		local regItem = SR.FindRegisteredAccount(idStr)
		if regItem and tonumber(regItem.lastShardId) and tonumber(regItem.lastShardId) >= 0 then
			keepShard = tonumber(regItem.lastShardId)
		end
		SR.SaveSessionStore(entries, { key = idStr, shardId = keepShard })
	end

	local _, sessPass = SR.GetSessionCredentialsForKey(idStr)
	if sessPass and sessPass ~= "" then
		SR.ActiveMaskedAccount = idStr
		SR._LastObservedPassText = Login.STREAMER_DUMMY_PASS
		SR.SetEditBoxTextSync("Password", StringToWString(Login.STREAMER_DUMMY_PASS))
		if focusTarget ~= false and DoesWindowNameExist("LoginWindow") then
			if SR.BlurLoginEditBoxes then SR.BlurLoginEditBoxes() end
			WindowAssignFocus("LoginWindow", true)
		end
	else
		SR.ActiveMaskedAccount = nil
		SR._LastObservedPassText = ""
		SR.SetEditBoxTextSync("Password", L"")
		if focusTarget ~= false and DoesWindowNameExist("Password") then
			WindowAssignFocus("Password", true)
		end
	end

	SR.RefreshAccountStageUI()
	SR.UpdateBuildVersionStamp()
	local regNow = (idStr ~= "" and SR.FindRegisteredAccount(idStr)) or nil
	local memoLen = (regNow and regNow.memoW and wstring.len(regNow.memoW)) or 0
	SR.LogDiag(
		"APPLY_ACCT",
		string.format(
			"user=%s passLen=%d memoLen=%d",
			tostring(idStr),
			string.len(tostring(SR._LastObservedPassText or "")),
			memoLen
		)
	)
end

function SR.RestoreSavedCredentialsToLoginUI(assignFocus, forcePreferredAccount)
	if not Login or Login.StreamerMode or SR.AutoNav.active or SR.RetryState.active then
		return
	end
	if not SR._AccountsLoadedOnce or #SR.RegisteredAccounts == 0 then
		SR.LoadRegisteredAccounts()
		SR._AccountsLoadedOnce = true
	end

	local curId = SR.GetTypedUsername()
	if not SR._ManualBlankRequested then
		if forcePreferredAccount or curId == "" or SR.IsStreamerSlotPlaceholder(curId) then
			local prefId = SR.ResolvePreferredStartupAccountId()
			if prefId ~= "" then
				curId = prefId
				SR.SetEditBoxTextSync("Username", StringToWString(curId))
				SR.SetLastUserNameSetting(curId)
			end
		end
	end

	SR._LastObservedTypedUser = curId
	if curId ~= "" then
		local _, sessPass = SR.GetSessionCredentialsForKey(curId)
		local curPass = SR.NormalizeString(SR.GetLiveEditBoxWString("Password"))
		if sessPass and sessPass ~= "" then
			if (curPass == "" and SR._UserClearedMaskedPassFor ~= curId) or curPass == Login.STREAMER_DUMMY_PASS then
				SR.ActiveMaskedAccount = curId
				SR._LastObservedPassText = Login.STREAMER_DUMMY_PASS
				SR.SetEditBoxTextSync("Password", StringToWString(Login.STREAMER_DUMMY_PASS))
			else
				SR._LastObservedPassText = curPass
			end
			if assignFocus and Login.CurLoginStage == Login.STAGE_ACCOUNTPASSWORD and DoesWindowNameExist("LoginWindow") then
				if SR.BlurLoginEditBoxes then SR.BlurLoginEditBoxes() end
				WindowAssignFocus("LoginWindow", true)
			end
		else
			if curPass == Login.STREAMER_DUMMY_PASS then
				SR.ActiveMaskedAccount = nil
				SR._LastObservedPassText = ""
				SR.SetEditBoxTextSync("Password", L"")
			else
				SR._LastObservedPassText = curPass
			end
			if assignFocus and Login.CurLoginStage == Login.STAGE_ACCOUNTPASSWORD and DoesWindowNameExist("Password") then
				WindowAssignFocus("Password", true)
			end
		end
	else
		SR._LastObservedPassText = ""
		if assignFocus and Login.CurLoginStage == Login.STAGE_ACCOUNTPASSWORD and DoesWindowNameExist("Username") then
			WindowAssignFocus("Username", true)
		end
	end

	SR.RefreshAccountStageUI()
	SR.UpdateBuildVersionStamp()
	local regNow = (curId ~= "" and SR.FindRegisteredAccount(curId)) or nil
	local memoLen = (regNow and regNow.memoW and wstring.len(regNow.memoW)) or 0
	SR.LogDiag(
		"RESTORE_UI",
		string.format(
			"stage=%s user=%s passLen=%d memoLen=%d accts=%d",
			tostring(Login.CurLoginStage),
			tostring(curId),
			string.len(tostring(SR._LastObservedPassText or "")),
			memoLen,
			#SR.RegisteredAccounts
		)
	)
end

SR.INLINE_COMBO_WIDGETS = {
	"SmartReloginSessionHint",
	"SmartReloginComboBtn",
	"SmartReloginInlineMemo",
	"SmartReloginBtnAddAcct",
	"SmartReloginBtnDelAcct",
}

function SR.SetInlineComboWidgetsShowing(showFlag)
	local vis = (showFlag == true)
	for _, wName in ipairs(SR.INLINE_COMBO_WIDGETS) do
		if DoesWindowNameExist(wName) then
			WindowSetShowing(wName, vis)
		end
	end
end

function SR.EnsureInlineComboWidgets()
	if not CreateWindowFromTemplate or not DoesWindowNameExist("LoginWindow") then
		return false
	end

	-- 1. Right-aligned Saved Credential / Count Badge on the パスワード prompt row (flush right x=370)
	if not DoesWindowNameExist("SmartReloginSessionHint") then
		pcall(CreateWindowFromTemplate, "SmartReloginSessionHint", "SmartReloginRightBadgeTemplate", "LoginWindow")
		if DoesWindowNameExist("SmartReloginSessionHint") then
			WindowSetDimensions("SmartReloginSessionHint", 134, 20)
			WindowClearAnchors("SmartReloginSessionHint")
			WindowAddAnchor("SmartReloginSessionHint", "topleft", "LoginWindow", "topleft", 236, 285)
			if DoesWindowNameExist("SmartReloginSessionHintText") then
				WindowSetDimensions("SmartReloginSessionHintText", 148, 20)
				WindowSetScale("SmartReloginSessionHintText", 0.88)
			end
		end
	end

	-- 2. Editable ComboBox [▼] Trigger Button flush to the right of UsernameBG (238 + 2 + 34 = 274px, right=370)
	if not DoesWindowNameExist("SmartReloginComboBtn") then
		pcall(CreateWindowFromTemplate, "SmartReloginComboBtn", "SmartReloginFramedBtnTemplate", "LoginWindow")
		if DoesWindowNameExist("SmartReloginComboBtn") then
			WindowSetDimensions("SmartReloginComboBtn", 34, 30)
			WindowClearAnchors("SmartReloginComboBtn")
			WindowAddAnchor("SmartReloginComboBtn", "topleft", "LoginWindow", "topleft", 336, 212)
			SR.SetupFramedButton("SmartReloginComboBtn", "", {
				iconTex = "login_sym_arrow_down",
				color   = { r = 218, g = 186, b = 112 },
				tooltip = "登録済みアカウント一覧（プルダウン）を開閉します",
				onClick = function() SR.ToggleDropdown() end,
			})
		end
	end

	-- 3. Inline Memo / Status Display directly below the Account ComboBox (subtle smaller scale)
	if not DoesWindowNameExist("SmartReloginInlineMemo") then
		pcall(CreateWindowFromTemplate, "SmartReloginInlineMemo", "SmartReloginInlineMemoTemplate", "LoginWindow")
		if DoesWindowNameExist("SmartReloginInlineMemo") then
			WindowSetDimensions("SmartReloginInlineMemo", 132, 20)
			WindowClearAnchors("SmartReloginInlineMemo")
			WindowAddAnchor("SmartReloginInlineMemo", "topleft", "LoginWindow", "topleft", 98, 249)
			if DoesWindowNameExist("SmartReloginInlineMemoText") then
				WindowSetDimensions("SmartReloginInlineMemoText", 154, 20)
				WindowSetScale("SmartReloginInlineMemoText", 0.84)
			end
		end
	end

	-- 4. Inline [メモ編集] / [＋登録] & [削除] Buttons next to the inline memo (compact 24px height, right=370)
	if not DoesWindowNameExist("SmartReloginBtnAddAcct") then
		pcall(CreateWindowFromTemplate, "SmartReloginBtnAddAcct", "SmartReloginFramedBtnTemplate", "LoginWindow")
		if DoesWindowNameExist("SmartReloginBtnAddAcct") then
			WindowSetDimensions("SmartReloginBtnAddAcct", 78, 24)
			WindowClearAnchors("SmartReloginBtnAddAcct")
			WindowAddAnchor("SmartReloginBtnAddAcct", "topleft", "LoginWindow", "topleft", 236, 247)
			SR.SetupFramedButton("SmartReloginBtnAddAcct", "＋登録", {
				labelScale = 0.84,
				color      = { r = 135, g = 255, b = 175 },
				tooltip    = "現在入力中のアカウントID・パスワード・表示メモを保存します",
				onClick    = function() SR.OpenAddOrEditMemoModal() end,
			})
		end
	end

	if not DoesWindowNameExist("SmartReloginBtnDelAcct") then
		pcall(CreateWindowFromTemplate, "SmartReloginBtnDelAcct", "SmartReloginFramedBtnTemplate", "LoginWindow")
		if DoesWindowNameExist("SmartReloginBtnDelAcct") then
			WindowSetDimensions("SmartReloginBtnDelAcct", 52, 24)
			WindowClearAnchors("SmartReloginBtnDelAcct")
			WindowAddAnchor("SmartReloginBtnDelAcct", "topleft", "LoginWindow", "topleft", 318, 247)
			SR.SetupFramedButton("SmartReloginBtnDelAcct", "削除", {
				labelScale = 0.84,
				color      = { r = 255, g = 148, b = 148 },
				tooltip    = "現在選択中のアカウントID・メモ・保存パスワードを削除して切り替えます",
				onClick    = function() SR.DeleteCurrentAccountFromList() end,
			})
		end
	end

	return true
end

function SR.ApplyLoginWindowLayout(isStreamerMode)
	if not DoesWindowNameExist("LoginWindow") then
		return
	end

	local targetMode = isStreamerMode and "STREAMER" or "COMBO"
	if targetMode == "COMBO" then
		SR.EnsureInlineComboWidgets()
	end

	if SR._AppliedLoginLayoutMode == targetMode then
		return
	end
	SR._AppliedLoginLayoutMode = targetMode

	if isStreamerMode then
		-- Compact Left-Aligned Modern Form geometry for StreamerMode (306x150 inner card, 274px uniform fields)
		if DoesWindowNameExist("LoginWindowInnerBG") then
			WindowClearAnchors("LoginWindowInnerBG")
			WindowAddAnchor("LoginWindowInnerBG", "topleft", "LoginWindow", "topleft", 80, 180)
			WindowAddAnchor("LoginWindowInnerBG", "bottomright", "LoginWindow", "bottomright", -80, -220)
		end
		if DoesWindowNameExist("LoginWindowInnerFrame") then
			WindowClearAnchors("LoginWindowInnerFrame")
			WindowAddAnchor("LoginWindowInnerFrame", "topleft", "LoginWindow", "topleft", 80, 180)
			WindowAddAnchor("LoginWindowInnerFrame", "bottomright", "LoginWindow", "bottomright", -80, -220)
		end
		if DoesWindowNameExist("LoginWindowUsernamePrompt") then
			WindowSetDimensions("LoginWindowUsernamePrompt", 180, 22)
			WindowClearAnchors("LoginWindowUsernamePrompt")
			WindowAddAnchor("LoginWindowUsernamePrompt", "topleft", "LoginWindow", "topleft", 96, 195)
			LabelSetTextAlign("LoginWindowUsernamePrompt", "left")
		end
		if DoesWindowNameExist("LoginWindowStreamerAccountBar") then
			WindowSetDimensions("LoginWindowStreamerAccountBar", 274, 30)
			WindowClearAnchors("LoginWindowStreamerAccountBar")
			WindowAddAnchor("LoginWindowStreamerAccountBar", "topleft", "LoginWindow", "topleft", 96, 220)
		end
		if DoesWindowNameExist("LoginWindowStreamerSlotLabel") then
			WindowSetDimensions("LoginWindowStreamerSlotLabel", 202, 20)
			WindowClearAnchors("LoginWindowStreamerSlotLabel")
			WindowAddAnchor("LoginWindowStreamerSlotLabel", "center", "LoginWindowStreamerAccountBar", "center", 0, -1)
		end
		if DoesWindowNameExist("LoginWindowStreamerNextBtn") then
			WindowClearAnchors("LoginWindowStreamerNextBtn")
			WindowAddAnchor("LoginWindowStreamerNextBtn", "topright", "LoginWindowStreamerAccountBar", "topright", -4, 3)
		end
		if DoesWindowNameExist("UsernameBG") then
			WindowSetDimensions("UsernameBG", 274, 30)
			WindowClearAnchors("UsernameBG")
			WindowAddAnchor("UsernameBG", "topleft", "LoginWindow", "topleft", 96, 220)
		end
		if DoesWindowNameExist("Username") then
			WindowSetDimensions("Username", 254, 20)
			WindowClearAnchors("Username")
			WindowAddAnchor("Username", "topleft", "UsernameBG", "topleft", 10, 5)
		end
		if DoesWindowNameExist("LoginWindowPasswordPrompt") then
			WindowSetDimensions("LoginWindowPasswordPrompt", 180, 22)
			WindowClearAnchors("LoginWindowPasswordPrompt")
			WindowAddAnchor("LoginWindowPasswordPrompt", "topleft", "LoginWindow", "topleft", 96, 264)
			LabelSetTextAlign("LoginWindowPasswordPrompt", "left")
		end
		if DoesWindowNameExist("PasswordBG") then
			WindowSetDimensions("PasswordBG", 274, 30)
			WindowClearAnchors("PasswordBG")
			WindowAddAnchor("PasswordBG", "topleft", "LoginWindow", "topleft", 96, 289)
		end
		if DoesWindowNameExist("Password") then
			WindowSetDimensions("Password", 254, 20)
			WindowClearAnchors("Password")
			WindowAddAnchor("Password", "topleft", "PasswordBG", "topleft", 10, 5)
		end
		if DoesWindowNameExist("LoginWindowLoginButton") then
			WindowClearAnchors("LoginWindowLoginButton")
			WindowAddAnchor("LoginWindowLoginButton", "bottom", "LoginWindow", "bottom", 0, -160)
		end
		if DoesWindowNameExist("LoginWindowPreviousButton") then
			WindowClearAnchors("LoginWindowPreviousButton")
			WindowAddAnchor("LoginWindowPreviousButton", "bottomleft", "LoginWindow", "bottomleft", 10, -175)
		end
		SR.SetInlineComboWidgetsShowing(false)
	else
		-- Compact Left-Aligned Modern Form geometry (306x178 inner card, 274px wide fields for ~15-20 chars)
		if DoesWindowNameExist("LoginWindowInnerBG") then
			WindowClearAnchors("LoginWindowInnerBG")
			WindowAddAnchor("LoginWindowInnerBG", "topleft", "LoginWindow", "topleft", 80, 172)
			WindowAddAnchor("LoginWindowInnerBG", "bottomright", "LoginWindow", "bottomright", -80, -200)
		end
		if DoesWindowNameExist("LoginWindowInnerFrame") then
			WindowClearAnchors("LoginWindowInnerFrame")
			WindowAddAnchor("LoginWindowInnerFrame", "topleft", "LoginWindow", "topleft", 80, 172)
			WindowAddAnchor("LoginWindowInnerFrame", "bottomright", "LoginWindow", "bottomright", -80, -200)
		end
		if DoesWindowNameExist("LoginWindowUsernamePrompt") then
			WindowSetDimensions("LoginWindowUsernamePrompt", 180, 22)
			WindowClearAnchors("LoginWindowUsernamePrompt")
			WindowAddAnchor("LoginWindowUsernamePrompt", "topleft", "LoginWindow", "topleft", 96, 187)
			LabelSetTextAlign("LoginWindowUsernamePrompt", "left")
		end
		if DoesWindowNameExist("UsernameBG") then
			WindowSetDimensions("UsernameBG", 238, 30)
			WindowClearAnchors("UsernameBG")
			WindowAddAnchor("UsernameBG", "topleft", "LoginWindow", "topleft", 96, 212)
		end
		if DoesWindowNameExist("Username") then
			WindowSetDimensions("Username", 218, 20)
			WindowClearAnchors("Username")
			WindowAddAnchor("Username", "topleft", "UsernameBG", "topleft", 10, 5)
		end
		if DoesWindowNameExist("LoginWindowPasswordPrompt") then
			WindowSetDimensions("LoginWindowPasswordPrompt", 140, 22)
			WindowClearAnchors("LoginWindowPasswordPrompt")
			WindowAddAnchor("LoginWindowPasswordPrompt", "topleft", "LoginWindow", "topleft", 96, 283)
			LabelSetTextAlign("LoginWindowPasswordPrompt", "left")
		end
		if DoesWindowNameExist("PasswordBG") then
			WindowSetDimensions("PasswordBG", 274, 30)
			WindowClearAnchors("PasswordBG")
			WindowAddAnchor("PasswordBG", "topleft", "LoginWindow", "topleft", 96, 308)
		end
		if DoesWindowNameExist("Password") then
			WindowSetDimensions("Password", 254, 20)
			WindowClearAnchors("Password")
			WindowAddAnchor("Password", "topleft", "PasswordBG", "topleft", 10, 5)
		end
		if DoesWindowNameExist("LoginWindowLoginButton") then
			WindowClearAnchors("LoginWindowLoginButton")
			WindowAddAnchor("LoginWindowLoginButton", "bottom", "LoginWindow", "bottom", 0, -148)
		end
		if DoesWindowNameExist("LoginWindowPreviousButton") then
			WindowClearAnchors("LoginWindowPreviousButton")
			WindowAddAnchor("LoginWindowPreviousButton", "bottomleft", "LoginWindow", "bottomleft", 8, -162)
		end
	end

	if WindowForceProcessAnchors then
		pcall(WindowForceProcessAnchors, "LoginWindow")
	end
	if DoesWindowNameExist("SmartReloginAccountDropdown") and DoesWindowNameExist("UsernameBG") then
		WindowClearAnchors("SmartReloginAccountDropdown")
		WindowAddAnchor("SmartReloginAccountDropdown", "bottomleft", "UsernameBG", "topleft", 0, 1)
		if WindowForceProcessAnchors then
			pcall(WindowForceProcessAnchors, "SmartReloginAccountDropdown")
		end
	end
end

function SR.SyncComboArrowUI()
	if not DoesWindowNameExist("SmartReloginComboBtn") then return end
	local meta = SR.FramedButtons["SmartReloginComboBtn"]
	local col = SR.DropdownOpen and { r = 255, g = 232, b = 120 } or { r = 218, g = 186, b = 112 }
	if meta then
		meta.normalColor = col
	end
	if DoesWindowNameExist("SmartReloginComboBtnIcon") then
		WindowSetShowing("SmartReloginComboBtnIcon", true)
		DynamicImageSetTexture("SmartReloginComboBtnIcon", SR.DropdownOpen and "login_sym_arrow_up" or "login_sym_arrow_down", 0, 0)
		DynamicImageSetTextureDimensions("SmartReloginComboBtnIcon", 32, 32)
		WindowSetTintColor("SmartReloginComboBtnIcon", col.r, col.g, col.b)
		if DoesWindowNameExist("SmartReloginComboBtnLabel") then
			LabelSetText("SmartReloginComboBtnLabel", L"")
			WindowSetShowing("SmartReloginComboBtnLabel", false)
		end
	else
		SR.SetFramedButtonLabel("SmartReloginComboBtn", SR.DropdownOpen and "▲" or "▼", col, false)
	end
end

function SR.RefreshAccountStageUI()
	SR.ApplyLoginWindowLayout(Login.StreamerMode == true)

	local showInline = (Login.CurLoginStage == Login.STAGE_ACCOUNTPASSWORD)
		and (not Login.StreamerMode)
		and (not SR.AutoNav.active)
		and (not SR.RetryState.active)

	SR.SetInlineComboWidgetsShowing(showInline)
	if not showInline then
		SR.CloseDropdown()
		SR.CloseMemoModal()
		return
	end

	local curId = SR.GetTypedUsername()
	local regItem = SR.FindRegisteredAccount(curId)
	local count = #SR.RegisteredAccounts
	local sessAcct, sessPass = nil, nil
	if curId ~= "" then
		sessAcct, sessPass = SR.GetSessionCredentialsForKey(curId)
	end
	local isAuthed = (sessAcct ~= nil and sessPass ~= nil and sessPass ~= "")

	-- Row 1 Right Badge: Saved Credential / Registered Count
	if DoesWindowNameExist("SmartReloginSessionHintText") then
		if isAuthed then
			LabelSetText("SmartReloginSessionHintText", SR.W("● PW保存済"))
			LabelSetTextColor("SmartReloginSessionHintText", 115, 255, 170)
		elseif count > 0 then
			LabelSetText("SmartReloginSessionHintText", SR.W(string.format("登録 %d件", count)))
			LabelSetTextColor("SmartReloginSessionHintText", 255, 222, 125)
		else
			LabelSetText("SmartReloginSessionHintText", L"")
		end
	end

	-- Row 2 Right Arrow Button
	SR.SyncComboArrowUI()

	-- Row 3 Left: Inline Memo / Status Sub-Hint (pixel-fitted to 196px)
	if DoesWindowNameExist("SmartReloginInlineMemoText") then
		if SR.TransientSubHint and SR.TransientSubHint.text then
			LabelSetText("SmartReloginInlineMemoText", SR.TransientSubHint.text)
			LabelSetTextColor(
				"SmartReloginInlineMemoText",
				SR.TransientSubHint.r,
				SR.TransientSubHint.g,
				SR.TransientSubHint.b
			)
		elseif regItem and regItem.memoW and regItem.memoW ~= L"" then
			SR.ApplyFittedSubHintMemo(regItem.memoW, 146)
			LabelSetTextColor("SmartReloginInlineMemoText", 195, 228, 255)
		elseif regItem then
			LabelSetText("SmartReloginInlineMemoText", SR.W("メモ未設定"))
			LabelSetTextColor("SmartReloginInlineMemoText", 160, 185, 212)
		elseif curId ~= "" then
			LabelSetText("SmartReloginInlineMemoText", SR.W("ログインで自動保存"))
			LabelSetTextColor("SmartReloginInlineMemoText", 175, 215, 190)
		elseif count > 0 then
			LabelSetText("SmartReloginInlineMemoText", SR.W("[▼]選択 / 新規ID入力"))
			LabelSetTextColor("SmartReloginInlineMemoText", 168, 190, 215)
		else
			LabelSetText("SmartReloginInlineMemoText", SR.W("ID・PW入力で自動保存"))
			LabelSetTextColor("SmartReloginInlineMemoText", 168, 190, 215)
		end
	end

	-- Row 3 Right: [メモ編集] / [＋登録] + [削除]
	if regItem then
		SR.SetFramedButtonLabel("SmartReloginBtnAddAcct", "メモ編集", { r = 135, g = 230, b = 255 }, false)
	else
		SR.SetFramedButtonLabel("SmartReloginBtnAddAcct", "＋登録", { r = 135, g = 255, b = 175 }, false)
	end

	SR.SetFramedButtonLabel(
		"SmartReloginBtnDelAcct",
		"削除",
		{ r = 255, g = 148, b = 148 },
		(regItem == nil and not isAuthed)
	)

	if SR.DropdownOpen then
		SR.RefreshDropdownRows()
	end
end

function SR.ToggleDropdown()
	if SR.DropdownOpen then
		SR.CloseDropdown()
	else
		SR.LoadRegisteredAccounts()
		SR._AccountsLoadedOnce = true
		SR.DropdownOpen = true
		SR.DropdownPage = 1
		SR.SyncComboArrowUI()
		SR.RefreshDropdownRows()
		if DoesWindowNameExist("SmartReloginAccountDropdown") then
			WindowSetShowing("SmartReloginAccountDropdown", true)
		end
	end
end

function SR.CloseDropdown()
	SR.DropdownOpen = false
	SR.SyncComboArrowUI()
	if DoesWindowNameExist("SmartReloginAccountDropdown") then
		WindowSetShowing("SmartReloginAccountDropdown", false)
	end
end

function SR.OnStartNewAccountInput()
	SR.CloseDropdown()
	SR._ManualBlankRequested = true
	SR._UserClearedMaskedPassFor = nil
	SR.TransientSubHint = nil
	SR.ActiveMaskedAccount = nil
	SR._LastObservedTypedUser = ""
	SR._LastObservedPassText = ""
	SR.SetEditBoxTextSync("Username", L"")
	SR.SetEditBoxTextSync("Password", L"")
	SR.RefreshAccountStageUI()
	if DoesWindowNameExist("Username") then
		WindowAssignFocus("Username", true)
	end
end

function SR.RefreshDropdownRows()
	if not DoesWindowNameExist("SmartReloginAccountDropdown") then return end

	if DoesWindowNameExist("UsernameBG") then
		WindowClearAnchors("SmartReloginAccountDropdown")
		WindowAddAnchor("SmartReloginAccountDropdown", "bottomleft", "UsernameBG", "topleft", 0, 1)
	end

	local total = #SR.RegisteredAccounts
	local totalPages = math.max(1, math.ceil(total / SR.DROPDOWN_PAGE_SIZE))
	if SR.DropdownPage > totalPages then SR.DropdownPage = totalPages end
	if SR.DropdownPage < 1 then SR.DropdownPage = 1 end

	if total == 0 then
		WindowSetShowing("SmartReloginDropdownEmpty", true)
		LabelSetText(
			"SmartReloginDropdownEmpty",
			SR.W("登録されたアカウントはありません。\nIDとPWを入力してログインすると自動保存されます。")
		)
		for r = 1, SR.DROPDOWN_PAGE_SIZE do
			WindowSetShowing("SmartReloginAcctRow" .. r, false)
		end
		if DoesWindowNameExist("SmartReloginDropdownNewBtn") then
			WindowClearAnchors("SmartReloginDropdownNewBtn")
			WindowAddAnchor("SmartReloginDropdownNewBtn", "topleft", "SmartReloginAccountDropdown", "topleft", 6, 58)
			WindowSetShowing("SmartReloginDropdownNewBtn", true)
		end
		WindowSetShowing("SmartReloginDropdownPrevBtn", false)
		WindowSetShowing("SmartReloginDropdownNextBtn", false)
		WindowSetShowing("SmartReloginDropdownPageLabel", false)
		WindowSetDimensions("SmartReloginAccountDropdown", 274, 90)
		if WindowForceProcessAnchors then
			pcall(WindowForceProcessAnchors, "SmartReloginAccountDropdown")
		end
		return
	end

	WindowSetShowing("SmartReloginDropdownEmpty", false)

	local curTyped = SR.GetTypedUsername()
	local startIdx = (SR.DropdownPage - 1) * SR.DROPDOWN_PAGE_SIZE + 1
	local visibleRows = 0

	for r = 1, SR.DROPDOWN_PAGE_SIZE do
		local rowWin = "SmartReloginAcctRow" .. r
		local item = SR.RegisteredAccounts[startIdx + r - 1]
		if item then
			visibleRows = visibleRows + 1
			WindowSetShowing(rowWin, true)
			WindowSetId(rowWin, startIdx + r - 1)

			local isCurrent = (item.id == curTyped)
			local prefix = isCurrent and SR.W("▶ ") or SR.W("  ")
			SR.ApplyFittedIdWithMemoLabel(rowWin .. "Name", prefix, item.id, item.memoW, 232)
			if isCurrent then
				LabelSetTextColor(rowWin .. "Name", 255, 232, 105)
			else
				LabelSetTextColor(rowWin .. "Name", 240, 245, 255)
			end

			local _, sessPass = SR.GetSessionCredentialsForKey(item.id)
			if sessPass and sessPass ~= "" then
				LabelSetText(rowWin .. "Badge", SR.W("●PW済"))
				LabelSetTextColor(rowWin .. "Badge", 120, 255, 165)
			elseif item.lastShardId and item.lastShardId >= 0 and Login.GetShardNameById then
				local shStr = SR.TruncateAscii(Login.GetShardNameById(item.lastShardId), 9)
				LabelSetText(rowWin .. "Badge", StringToWString(shStr))
				LabelSetTextColor(rowWin .. "Badge", 160, 195, 230)
			else
				LabelSetText(rowWin .. "Badge", L"")
			end
		else
			WindowSetShowing(rowWin, false)
		end
	end

	local newBtnY = 6 + (visibleRows * 29)
	if DoesWindowNameExist("SmartReloginDropdownNewBtn") then
		WindowClearAnchors("SmartReloginDropdownNewBtn")
		WindowAddAnchor("SmartReloginDropdownNewBtn", "topleft", "SmartReloginAccountDropdown", "topleft", 6, newBtnY)
		WindowSetShowing("SmartReloginDropdownNewBtn", true)
	end

	local showPaging = (totalPages > 1)
	WindowSetShowing("SmartReloginDropdownPrevBtn", showPaging)
	WindowSetShowing("SmartReloginDropdownNextBtn", showPaging)
	WindowSetShowing("SmartReloginDropdownPageLabel", showPaging)

	if showPaging then
		LabelSetText(
			"SmartReloginDropdownPageLabel",
			SR.W(string.format("%d / %d ページ", SR.DropdownPage, totalPages))
		)
		SR.SetFramedButtonLabel("SmartReloginDropdownPrevBtn", "◀ 前へ", nil, SR.DropdownPage <= 1)
		SR.SetFramedButtonLabel("SmartReloginDropdownNextBtn", "次へ ▶", nil, SR.DropdownPage >= totalPages)
	end

	local panelH = newBtnY + 26 + (showPaging and 34 or 6)
	WindowSetDimensions("SmartReloginAccountDropdown", 274, panelH)
	if WindowForceProcessAnchors then
		pcall(WindowForceProcessAnchors, "SmartReloginAccountDropdown")
	end
end

function SR.ResolveDropdownRowRoot(winName)
	if not winName then return nil end
	if string.find(winName, "^SmartReloginAcctRow%d+$") then
		return winName
	end
	if WindowGetParent and DoesWindowNameExist(winName) then
		local p = WindowGetParent(winName)
		if p and string.find(p, "^SmartReloginAcctRow%d+$") then
			return p
		end
	end
	return nil
end

function SR.OnSelectDropdownRow()
	local raw = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local rowWin = SR.ResolveDropdownRowRoot(raw)
	if not rowWin then return end
	local idx = WindowGetId(rowWin)
	local item = idx and SR.RegisteredAccounts[idx]
	if not item then return end

	SR.CloseDropdown()
	SR.ApplyAccountToLoginFields(item.id, true, true)
end

function SR.OnDropdownRowHover()
	local raw = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local rowWin = SR.ResolveDropdownRowRoot(raw)
	if not rowWin then return end
	if DoesWindowNameExist(rowWin .. "Name") then
		LabelSetTextColor(rowWin .. "Name", 255, 235, 115)
	end
	local idx = WindowGetId(rowWin)
	local item = idx and SR.RegisteredAccounts[idx]
	if item and Tooltips and Tooltips.CreateTextOnlyTooltip then
		local _, sessPass = SR.GetSessionCredentialsForKey(item.id)
		local tip
		if sessPass and sessPass ~= "" then
			tip = SR.W("クリックして選択（PW保存済み: そのままログイン可能）")
		else
			tip = SR.W("クリックしてIDを自動入力し、パスワード欄へフォーカスします")
		end
		Tooltips.CreateTextOnlyTooltip(rowWin, tip)
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_RIGHT)
	end
end

function SR.OnDropdownRowHoverEnd()
	local raw = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local rowWin = SR.ResolveDropdownRowRoot(raw)
	if not rowWin or not DoesWindowNameExist(rowWin .. "Name") then return end
	local idx = WindowGetId(rowWin)
	local item = idx and SR.RegisteredAccounts[idx]
	if item and item.id == SR.GetTypedUsername() then
		LabelSetTextColor(rowWin .. "Name", 255, 232, 105)
	else
		LabelSetTextColor(rowWin .. "Name", 240, 245, 255)
	end
end

function SR.OpenAddOrEditMemoModal()
	SR.CloseDropdown()
	local curId = SR.GetTypedUsername()
	if curId == "" then
		SR.SetTransientSubHint("先にID欄を入力", 255, 210, 110)
		SR.RefreshAccountStageUI()
		WindowAssignFocus("Username", true)
		return
	end

	if not DoesWindowNameExist("SmartReloginMemoModal") then return end

	local existing = SR.FindRegisteredAccount(curId)
	SR._EditingAccountId = curId

	LabelSetText(
		"SmartReloginMemoTitle",
		existing and SR.W("登録アカウントのメモ編集") or SR.W("現在のIDをリストに登録")
	)
	LabelSetText("SmartReloginMemoAcctValue", SR.W("対象ID: ") .. StringToWString(curId))
	LabelSetText("SmartReloginMemoInputPrompt", SR.W("表示メモ（任意: Main / Vendor / 生産用 など）:"))
	LabelSetText("SmartReloginMemoSecurityNote", SR.W("※ID・パスワード・メモは暗号化して次回起動時も保持されます"))

	SR.SetEditBoxTextSync("SmartReloginMemoEdit", (existing and existing.memoW) or L"")
	WindowSetShowing("SmartReloginMemoModal", true)
	WindowAssignFocus("SmartReloginMemoEdit", true)
end

-- BUG-354: Explicitly blur login EditBoxes so CEditBox::OnSetFocus(false) triggers DisableIME
-- before hiding modals, moving masked focus to LoginWindow, or leaving STAGE_ACCOUNTPASSWORD.
function SR.BlurLoginEditBoxes()
	if not WindowAssignFocus then
		return
	end
	local edits = { "Username", "Password", "SmartReloginMemoEdit" }
	for i = 1, #edits do
		local eb = edits[i]
		if DoesWindowNameExist(eb) then
			pcall(WindowAssignFocus, eb, false)
		end
	end
end

function SR.CloseMemoModal()
	SR._EditingAccountId = nil
	SR.BlurLoginEditBoxes()
	if DoesWindowNameExist("SmartReloginMemoModal") then
		WindowSetShowing("SmartReloginMemoModal", false)
	end
end

function SR.OnMemoSaveConfirm()
	local targetId = SR._EditingAccountId or SR.GetTypedUsername()
	if targetId == "" then
		SR.CloseMemoModal()
		return
	end
	SR._ManualBlankRequested = false
	local memoW = SR.GetLiveEditBoxWString("SmartReloginMemoEdit")
	if Login and Login.TrimWString then
		memoW = Login.TrimWString(memoW)
	end

	local curShard = nil
	if UserData and UserData.Settings and UserData.Settings.Login then
		curShard = tonumber(UserData.Settings.Login.lastShardSelected)
	end

	local rawPass = SR.NormalizeString(SR.GetLiveEditBoxWString("Password"))
	if rawPass ~= "" and rawPass ~= Login.STREAMER_DUMMY_PASS then
		SR.CommitAuthenticatedSession(targetId, targetId, rawPass, curShard)
		SR.ActiveMaskedAccount = targetId
		SR._UserClearedMaskedPassFor = nil
		SR._LastObservedPassText = Login.STREAMER_DUMMY_PASS
		SR.SetEditBoxTextSync("Password", StringToWString(Login.STREAMER_DUMMY_PASS))
	end

	SR.UpsertRegisteredAccount(targetId, memoW, curShard, nil, true)
	SR.CloseMemoModal()
	if memoW and memoW ~= L"" then
		SR.SetTransientSubHint("✓ メモを保存しました", 120, 255, 170)
	else
		SR.SetTransientSubHint("✓ IDを保存しました", 120, 255, 170)
	end
	SR.RefreshAccountStageUI()
	SR.UpdateBuildVersionStamp()
	SR.LogDiag(
		"SAVE_MEMO",
		string.format("user=%s memoLen=%d", tostring(targetId), (memoW and wstring.len(memoW)) or 0)
	)
end

function SR.DeleteCurrentAccountFromList()
	SR.CloseDropdown()
	local curId = SR.GetTypedUsername()
	if curId == "" then return end
	local _, idx = SR.FindRegisteredAccount(curId)
	local _, sessPass = SR.GetSessionCredentialsForKey(curId)
	if not idx and (not sessPass or sessPass == "") then
		return
	end

	SR.DeletedAccountIds[curId] = math.max(SR.GetNowTimestamp(), 1)
	SR.InvalidatedPassIds[curId] = math.max(SR.GetNowTimestamp(), 1)
	SR.KnownDiskAccountsById[curId] = nil
	SR.KnownDiskSessionsByKey[curId] = nil

	if idx then
		table.remove(SR.RegisteredAccounts, idx)
	end
	SR.InvalidateAccountSession(curId, curId)
	SR.ActiveMaskedAccount = nil

	if #SR.RegisteredAccounts > 0 then
		local nextId = SR.RegisteredAccounts[1].id
		SR.ApplyAccountToLoginFields(nextId, true, true)
		SR.SetTransientSubHint("✓ 削除して別IDへ切替済", 255, 210, 135)
		SR.RefreshAccountStageUI()
	else
		SR.LastSelectedAccountId = ""
		SR._LastObservedTypedUser = ""
		SR.SetEditBoxTextSync("Username", L"")
		SR.SetEditBoxTextSync("Password", L"")
		SR.SetLastUserNameSetting("")
		SR.SaveRegisteredAccounts()
		local entries = SR.LoadSessionStore()
		SR.SaveSessionStore(entries, { key = "", shardId = -1 })
		SR.SetTransientSubHint("✓ アカウントを削除しました", 255, 210, 135)
		SR.RefreshAccountStageUI()
		if DoesWindowNameExist("Username") then
			WindowAssignFocus("Username", true)
		end
	end
end

----------------------------------------------------------------
-- 6. Auto-Skip Navigation & Back Navigation Controller
----------------------------------------------------------------
function SR.ShardExistsInServerList(shardId)
	shardId = tonumber(shardId)
	if not shardId or shardId < 0 then return false end
	if not SystemData or not SystemData.Login or not SystemData.Login.shardList then
		return false
	end
	for _, shard in pairs(SystemData.Login.shardList) do
		if shard.shardNum == shardId and shard.shardName and shard.shardName ~= "" then
			return true
		end
	end
	return false
end

function SR.ShowStatusOverlay(titleStr, subStr)
	if not DoesWindowNameExist("SmartReloginStatusOverlay") then return end
	LabelSetText("SmartReloginStatusTitle", SR.W(titleStr or ""))
	LabelSetText("SmartReloginStatusSub", SR.W(subStr or ""))
	WindowSetShowing("SmartReloginStatusOverlay", true)
end

function SR.HideStatusOverlay()
	if DoesWindowNameExist("SmartReloginStatusOverlay") then
		WindowSetShowing("SmartReloginStatusOverlay", false)
	end
end

function SR.CancelAllAutomatedFlows(returnToAccountStage)
	SR.AutoNav.active = false
	SR.AutoNav.phase = "IDLE"
	SR.AutoNav.bannerAfter = nil

	SR.RetryState.active = false
	SR.RetryState.phase = "IDLE"
	SR.AwaitingCharEntry = false

	SR.HideStatusOverlay()
	if DoesWindowNameExist("SmartReloginRetryOverlay") then
		WindowSetShowing("SmartReloginRetryOverlay", false)
	end

	if returnToAccountStage then
		UndoLogin()
		ButtonSetDisabledFlag("LoginWindowLoginButton", false)
		Login.ShowCommonBackground()
		Login.SetStage(Login.STAGE_ACCOUNTPASSWORD)
		SR.RefreshAccountStageUI()
	end
end

function SR.HideAllStageAuxWidgets()
	SR.SetInlineComboWidgetsShowing(false)
	if DoesWindowNameExist("SmartReloginServerBackBtn") then
		WindowSetShowing("SmartReloginServerBackBtn", false)
	end
	if DoesWindowNameExist("SmartReloginCharToShardBtn") then
		WindowSetShowing("SmartReloginCharToShardBtn", false)
	end
	if DoesWindowNameExist("SmartReloginCharToAcctBtn") then
		WindowSetShowing("SmartReloginCharToAcctBtn", false)
	end
	SR.HideCharNoticeBanner()
	SR.CloseDropdown()
	SR.CloseMemoModal()
	SR.BlurLoginEditBoxes()
end

function SR.StartAutoNavigation(targetMode, realAccount, password, uiKey, shardId, bannerAfter)
	SR.RetryState.active = false
	if DoesWindowNameExist("SmartReloginRetryOverlay") then
		WindowSetShowing("SmartReloginRetryOverlay", false)
	end

	SR.AutoNav.active      = true
	SR.AutoNav.phase       = "START_LOGIN"
	SR.AutoNav.target      = targetMode
	SR.AutoNav.timer       = 0.05
	SR.AutoNav.stepTimeout = SR.STEP_TIMEOUT
	SR.AutoNav.uiKey       = uiKey or realAccount
	SR.AutoNav.account     = realAccount
	SR.AutoNav.password    = password
	SR.AutoNav.shardId     = tonumber(shardId) or -1
	SR.AutoNav.bannerAfter = bannerAfter

	Login.ShowCommonBackground()
	WindowSetShowing("Splash", false)
	WindowSetShowing("Login", true)
	WindowSetShowing("LoginWindow", false)
	WindowSetShowing("ServerSelectWindow", false)
	WindowSetShowing("CharacterSelectWindow", false)
	SR.HideAllStageAuxWidgets()

	if targetMode == "CHAR_SELECT" then
		local shName = (SR.AutoNav.shardId >= 0 and Login.GetShardNameById and Login.GetShardNameById(SR.AutoNav.shardId)) or ""
		local sub = (shName ~= "") and ("対象シャード: " .. shName .. " へ自動接続しています...") or "認証情報を自動照合しています..."
		SR.ShowStatusOverlay("キャラクター選択画面へ移動中...", sub)
	else
		SR.ShowStatusOverlay("シャード選択画面へ移動中...", "ログインサーバーへ自動接続しています...")
	end
end

function SR.NavigateBackToShardSelect()
	SR.HideCharNoticeBanner()
	local realAcct, realPass, uiKey = SR.GetActiveCredentials()
	if realAcct and realPass and realAcct ~= "" and realPass ~= "" then
		UndoLogin()
		SR.StartAutoNavigation("SHARD_SELECT", realAcct, realPass, uiKey, -1, nil)
	else
		UndoLogin()
		Login.SetStage(Login.STAGE_ACCOUNTPASSWORD)
	end
end

function SR.NavigateBackToAccountSelect()
	SR.HideCharNoticeBanner()
	SR.CancelAllAutomatedFlows(false)
	UndoLogin()
	ButtonSetDisabledFlag("LoginWindowLoginButton", false)
	Login.SetStage(Login.STAGE_ACCOUNTPASSWORD)
end

function SR.ShowCharNoticeBanner(msgStr)
	if not msgStr or msgStr == "" then
		SR.HideCharNoticeBanner()
		return
	end
	if DoesWindowNameExist("SmartReloginCharNoticeBanner") then
		LabelSetText("SmartReloginCharNoticeText", SR.W(msgStr))
		WindowSetShowing("SmartReloginCharNoticeBanner", true)
	end
end

function SR.HideCharNoticeBanner()
	SR.PendingCharBannerText = nil
	if DoesWindowNameExist("SmartReloginCharNoticeBanner") then
		WindowSetShowing("SmartReloginCharNoticeBanner", false)
	end
end

----------------------------------------------------------------
-- 7. Same-Shard Alt-Character Auto-Retry Polling (statusCode 5/2)
----------------------------------------------------------------
function SR.UpdateRetryOverlayVisuals(force)
	if not SR.RetryState.active or not DoesWindowNameExist("SmartReloginRetryOverlay") then
		return
	end

	local remWait = math.max(0, math.ceil(SR.RetryState.timer))
	local totalRem = math.max(0, math.ceil(SR.RETRY_MAX_SECONDS - SR.RetryState.elapsedTotal))
	local phaseTag = SR.RetryState.phase .. ":" .. tostring(SR.RetryState.attempt) .. ":" .. tostring(remWait) .. ":" .. tostring(totalRem)

	if not force and SR.RetryState._lastPhaseTag == phaseTag then
		return
	end
	SR.RetryState._lastPhaseTag = phaseTag

	LabelSetText("SmartReloginRetryTitle", SR.W("前のキャラクターの退避完了を待機中..."))

	if SR.RetryState.phase == "WAIT_TIMER" then
		LabelSetText(
			"SmartReloginRetryStatus",
			SR.W(string.format(
				"自動再試行 %d / %d 回目 （次回確認まで %d 秒）",
				SR.RetryState.attempt,
				SR.RetryState.maxAttempts,
				remWait
			))
		)
	else
		LabelSetText(
			"SmartReloginRetryStatus",
			SR.W(string.format(
				"自動再試行 %d / %d 回目 （サーバーへ接続確認中...）",
				SR.RetryState.attempt,
				SR.RetryState.maxAttempts
			))
		)
	end

	local shardLabel = (SR.RetryState.shardId >= 0 and Login.GetShardNameById and Login.GetShardNameById(SR.RetryState.shardId)) or "Shard"
	LabelSetText(
		"SmartReloginRetryDetail",
		SR.W(string.format("対象シャード: %s ／ 最大待機残り 約 %d 秒", shardLabel, totalRem))
	)

	-- Update progress bar width (8..516 px inside 520x16 track)
	if DoesWindowNameExist("SmartReloginRetryBarFill") then
		local ratio
		if SR.RetryState.phase == "WAIT_TIMER" then
			ratio = 1.0 - math.max(0, math.min(1.0, SR.RetryState.timer / SR.RETRY_INTERVAL))
		else
			ratio = 1.0
		end
		local fillW = math.max(8, math.floor(516 * ratio + 0.5))
		WindowSetDimensions("SmartReloginRetryBarFill", fillW, 12)
		WindowSetTintColor("SmartReloginRetryBarFill", 56, 189, 248)
	end
end

function SR.BeginOrContinueAutoRetry()
	local realAcct, realPass, uiKey = SR.GetActiveCredentials()
	local shardId = SR.RetryState.active and SR.RetryState.shardId or SR.LastAttemptShardId
	if shardId == nil or shardId < 0 then
		shardId = Login.LoginStages[Login.STAGE_SERVERSELECT] and Login.LoginStages[Login.STAGE_SERVERSELECT].CurShardNum
	end
	if (shardId == nil or shardId < 0) and UserData and UserData.Settings and UserData.Settings.Login then
		shardId = tonumber(UserData.Settings.Login.lastShardSelected)
	end

	local charSlot = SR.RetryState.active and SR.RetryState.charSlot or SR.LastAttemptCharSlot
	if charSlot == nil and Login.LoginStages[Login.STAGE_CHARACTERSELECT] then
		charSlot = Login.LoginStages[Login.STAGE_CHARACTERSELECT].CurCharNum
	end
	if charSlot == nil and UserData and UserData.Settings and UserData.Settings.Login then
		charSlot = tonumber(UserData.Settings.Login.lastCharacterSelected)
	end

	if not realAcct or not realPass or shardId == nil or shardId < 0 or charSlot == nil then
		return false
	end

	if not SR.RetryState.active then
		SR.AutoNav.active = false
		SR.HideStatusOverlay()

		SR.RetryState.active        = true
		SR.RetryState.phase         = "WAIT_TIMER"
		SR.RetryState.attempt       = 1
		SR.RetryState.maxAttempts   = SR.RETRY_MAX_ATTEMPTS
		SR.RetryState.timer         = SR.RETRY_INTERVAL
		SR.RetryState.elapsedTotal  = 0
		SR.RetryState.stepTimeout   = SR.STEP_TIMEOUT
		SR.RetryState.uiKey         = uiKey or realAcct
		SR.RetryState.account       = realAcct
		SR.RetryState.password      = realPass
		SR.RetryState.shardId       = shardId
		SR.RetryState.charSlot      = charSlot
		SR.RetryState._lastPhaseTag = ""
	else
		if SR.RetryState.attempt >= SR.RetryState.maxAttempts or SR.RetryState.elapsedTotal >= SR.RETRY_MAX_SECONDS then
			SR.AbortRetryToCharacterSelect("timeout")
			return true
		end
		SR.RetryState.attempt     = SR.RetryState.attempt + 1
		SR.RetryState.phase       = "WAIT_TIMER"
		SR.RetryState.timer       = SR.RETRY_INTERVAL
		SR.RetryState.stepTimeout = SR.STEP_TIMEOUT
	end

	Login.ShowCommonBackground()
	WindowSetShowing("Splash", false)
	WindowSetShowing("Login", true)
	WindowSetShowing("LoginWindow", false)
	WindowSetShowing("ServerSelectWindow", false)
	WindowSetShowing("CharacterSelectWindow", false)
	SR.HideAllStageAuxWidgets()

	if DoesWindowNameExist("SmartReloginRetryOverlay") then
		WindowSetShowing("SmartReloginRetryOverlay", true)
	end
	SR.UpdateRetryOverlayVisuals(true)
	return true
end

function SR.AbortRetryToCharacterSelect(reason)
	local acct = SR.RetryState.account
	local pass = SR.RetryState.password
	local uiKey = SR.RetryState.uiKey
	local shardId = SR.RetryState.shardId

	SR.RetryState.active = false
	SR.RetryState.phase = "IDLE"
	SR.AwaitingCharEntry = false

	if DoesWindowNameExist("SmartReloginRetryOverlay") then
		WindowSetShowing("SmartReloginRetryOverlay", false)
	end

	UndoLogin()

	local bannerMsg
	if reason == "timeout" then
		bannerMsg = "前のキャラクターがまだワールドに残留しています（野外ログアウト時は最大5分）。元のキャラで入り直すか、しばらく待ってから選択してください。"
	else
		bannerMsg = "自動入場待機を中止しました。元のキャラで入り直すか、しばらく待ってから選択してください。"
	end

	if acct ~= "" and pass ~= "" and shardId and shardId >= 0 then
		SR.StartAutoNavigation("CHAR_SELECT", acct, pass, uiKey, shardId, bannerMsg)
	else
		Login.SetStage(Login.STAGE_ACCOUNTPASSWORD)
	end
end

----------------------------------------------------------------
-- 8. Frame Tick State Machine (Auto-Skip & Auto-Retry)
----------------------------------------------------------------
function SR.Update(timePassed)
	if not SR._FirstTickSynced then
		SR._FirstTickSynced = true
		SR.ForceSyncAnchors()
		if not SR.AutoNav.active and not SR.RetryState.active then
			SR.SyncStageAuxiliaryWidgets(Login.CurLoginStage)
		end
	end

	local dt = tonumber(timePassed) or 0
	if dt <= 0 then return end

	if SR.UpdateLiveE2ETest and SR.UpdateLiveE2ETest(dt) then
		return
	end

	if SR._SafeExitPending then
		if SR.CheckSafeExitAcked() then
			SR._SafeExitPending = false
			SR._SafeExitTimer = nil
			return
		end
		local stepDt = dt
		if stepDt < 0.01 then stepDt = 0.01 end
		if stepDt > 0.10 then stepDt = 0.10 end
		SR._SafeExitTimer = (tonumber(SR._SafeExitTimer) or 1.50) - stepDt
		if SR._SafeExitTimer <= 0 then
			SR._SafeExitPending = false
			SR._SafeExitTimer = nil
			if not SR.CheckSafeExitAcked() then
				pcall(SR.ClearExitSignalFiles)
				if SR._OrigBroadcastEvent and SystemData and SystemData.Events and SystemData.Events.EXIT_GAME then
					SR._OrigBroadcastEvent(SystemData.Events.EXIT_GAME)
				end
			end
		end
		return
	end

	-- A. Auto-Skip Navigation State Machine
	if SR.AutoNav.active then
		if SR.AutoNav.phase == "START_LOGIN" then
			SR.AutoNav.timer = SR.AutoNav.timer - dt
			if SR.AutoNav.timer <= 0 then
				SR.AutoNav.phase = "WAIT_SHARDLIST"
				SR.AutoNav.stepTimeout = SR.STEP_TIMEOUT
				UndoLogin()
				Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD].Account = SR.AutoNav.account
				Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD].Password = SR.AutoNav.password
				SR.PendingAuth = {
					uiKey       = SR.AutoNav.uiKey,
					realAccount = SR.AutoNav.account,
					password    = SR.AutoNav.password,
				}
				TryLogin(SR.AutoNav.account, SR.AutoNav.password)
			end
		else
			SR.AutoNav.stepTimeout = SR.AutoNav.stepTimeout - dt
			if SR.AutoNav.stepTimeout <= 0 then
				SR.CancelAllAutomatedFlows(true)
			end
		end
		return
	end

	-- B. Same-Shard Alt-Character Auto-Retry Polling State Machine
	if SR.RetryState.active then
		SR.RetryState.elapsedTotal = SR.RetryState.elapsedTotal + dt

		if SR.RetryState.phase == "WAIT_TIMER" then
			if SR.RetryState.elapsedTotal >= SR.RETRY_MAX_SECONDS then
				SR.AbortRetryToCharacterSelect("timeout")
				return
			end
			SR.RetryState.timer = SR.RetryState.timer - dt
			if SR.RetryState.timer <= 0 then
				SR.RetryState.phase = "WAIT_SHARDLIST"
				SR.RetryState.stepTimeout = SR.STEP_TIMEOUT
				UndoLogin()
				Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD].Account = SR.RetryState.account
				Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD].Password = SR.RetryState.password
				SR.PendingAuth = {
					uiKey       = SR.RetryState.uiKey,
					realAccount = SR.RetryState.account,
					password    = SR.RetryState.password,
				}
				SR.UpdateRetryOverlayVisuals(true)
				TryLogin(SR.RetryState.account, SR.RetryState.password)
				return
			end
			SR.UpdateRetryOverlayVisuals(false)
		else
			SR.RetryState.stepTimeout = SR.RetryState.stepTimeout - dt
			if SR.RetryState.stepTimeout <= 0 then
				SR.AbortRetryToCharacterSelect("timeout")
				return
			end
			SR.UpdateRetryOverlayVisuals(false)
		end
		return
	end

	-- C. Stage-Entry Sync (e.g. cold-boot STAGE_SPLASH -> STAGE_ACCOUNTPASSWORD) & 5Hz Dirty Check
	if SR._LastSyncedStage ~= Login.CurLoginStage then
		SR._LastSyncedStage = Login.CurLoginStage
		if Login.CurLoginStage == Login.STAGE_ACCOUNTPASSWORD then
			SR._StageAcctEnteredElapsed = 0
			if not Login.StreamerMode then
				SR.RestoreSavedCredentialsToLoginUI(true, false)
			end
		end
		SR.UpdateBuildVersionStamp()
	end

	if Login.CurLoginStage == Login.STAGE_ACCOUNTPASSWORD and not Login.StreamerMode then
		SR._StageAcctEnteredElapsed = (SR._StageAcctEnteredElapsed or 0) + dt
		SR._AcctWatchAccum = (SR._AcctWatchAccum or 0) + dt
		if SR._AcctWatchAccum >= 0.20 then
			SR._AcctWatchAccum = 0
			local curTyped = SR.GetTypedUsername()
			local curPassText = SR.NormalizeString(SR.GetLiveEditBoxWString("Password"))
			local inEarlySettling = (SR._StageAcctEnteredElapsed < 0.80)

			-- Self-heal if C++ EditBox reset Username or Password during stage/window show transition
			if inEarlySettling and not SR._ManualBlankRequested then
				if curTyped == "" then
					local prefId = SR.ResolvePreferredStartupAccountId()
					if prefId ~= "" then
						SR.LogDiag("HEAL_USER", prefId)
						SR.RestoreSavedCredentialsToLoginUI(false, true)
						return
					end
				else
					local _, sPass = SR.GetSessionCredentialsForKey(curTyped)
					if sPass and sPass ~= "" and curPassText == "" and SR._UserClearedMaskedPassFor ~= curTyped then
						SR.LogDiag("HEAL_PASS", curTyped)
						SR.RestoreSavedCredentialsToLoginUI(false, false)
						return
					end
				end
			end

			if curTyped ~= "" then
				SR._ManualBlankRequested = false
			end
			if curTyped ~= SR._LastObservedTypedUser then
				SR._LastObservedTypedUser = curTyped
				SR._UserClearedMaskedPassFor = nil
				SR.TransientSubHint = nil
				if SR.DropdownOpen then
					SR.CloseDropdown()
				end
				local _, sessPass = SR.GetSessionCredentialsForKey(curTyped)
				if sessPass and sessPass ~= "" then
					if curPassText == "" or curPassText == Login.STREAMER_DUMMY_PASS then
						SR.ActiveMaskedAccount = curTyped
						curPassText = Login.STREAMER_DUMMY_PASS
						SR.SetEditBoxTextSync("Password", StringToWString(Login.STREAMER_DUMMY_PASS))
					end
				elseif curPassText == Login.STREAMER_DUMMY_PASS then
					SR.ActiveMaskedAccount = nil
					curPassText = ""
					SR.SetEditBoxTextSync("Password", L"")
				end
				SR._LastObservedPassText = curPassText
				SR.RefreshAccountStageUI()
				SR.UpdateBuildVersionStamp()
			elseif curPassText ~= SR._LastObservedPassText then
				if SR._LastObservedPassText == Login.STREAMER_DUMMY_PASS and curPassText == "" then
					local passFocused = true
					if WindowHasFocus then
						local okF, fVal = pcall(WindowHasFocus, "Password")
						if okF then passFocused = (fVal == true) end
					end
					if (not inEarlySettling) and passFocused then
						SR._UserClearedMaskedPassFor = curTyped
						SR.ActiveMaskedAccount = nil
						SR._LastObservedPassText = curPassText
					else
						local _, sPass = SR.GetSessionCredentialsForKey(curTyped)
						if sPass and sPass ~= "" and not SR._ManualBlankRequested then
							SR.ActiveMaskedAccount = curTyped
							SR._LastObservedPassText = Login.STREAMER_DUMMY_PASS
							SR.SetEditBoxTextSync("Password", StringToWString(Login.STREAMER_DUMMY_PASS))
						else
							SR._LastObservedPassText = curPassText
						end
					end
				elseif curPassText ~= "" and curPassText ~= Login.STREAMER_DUMMY_PASS then
					SR._UserClearedMaskedPassFor = curTyped
					SR.ActiveMaskedAccount = nil
					SR._LastObservedPassText = curPassText
				else
					SR._LastObservedPassText = curPassText
				end
			end
		end
	end
end

----------------------------------------------------------------
-- 9. Create UI Windows, Runtime Streamer Bar Polish & Hooks
----------------------------------------------------------------
SR.DYNAMIC_WINDOWS = {
	"SmartReloginAccountDropdown",
	"SmartReloginMemoModal",
	"SmartReloginServerBackBtn",
	"SmartReloginCharToShardBtn",
	"SmartReloginCharToAcctBtn",
	"SmartReloginCharNoticeBanner",
	"SmartReloginStatusOverlay",
	"SmartReloginRetryOverlay",
	"SmartReloginErrorModal",
}

function SR.SweepLegacyLoginDialogs()
	if UO_Login_StandardDialog and UO_Login_StandardDialog.DialogData then
		for dlgName in pairs(UO_Login_StandardDialog.DialogData) do
			UO_Login_StandardDialog.DialogData[dlgName] = nil
			if DoesWindowNameExist(dlgName) then
				pcall(DestroyWindow, dlgName)
			end
		end
	end
	if DoesWindowNameExist("LoginDialog") then
		pcall(DestroyWindow, "LoginDialog")
	end
	for i = 0, 16 do
		local rDlg = "Root" .. tostring(i) .. "Dialog"
		if DoesWindowNameExist(rDlg) then
			pcall(DestroyWindow, rDlg)
		end
		if UO_StandardDialog and UO_StandardDialog.DialogData then
			UO_StandardDialog.DialogData[rDlg] = nil
		end
	end
end

function SR.ResetToAccountStageCleanly(preserveMaskedPass)
	if UndoLogin then
		pcall(UndoLogin)
	end
	if DoesWindowNameExist("LoginWindowLoginButton") then
		ButtonSetDisabledFlag("LoginWindowLoginButton", false)
	end
	SR.CancelAllAutomatedFlows(false)
	SR.SweepLegacyLoginDialogs()
	if Login and Login.SetStage and Login.CurLoginStage ~= Login.STAGE_ACCOUNTPASSWORD then
		Login.SetStage(Login.STAGE_ACCOUNTPASSWORD)
	end
	if DoesWindowNameExist("ServerSelectWindow") then
		WindowSetShowing("ServerSelectWindow", false)
	end
	if DoesWindowNameExist("CharacterSelectWindow") then
		WindowSetShowing("CharacterSelectWindow", false)
	end
	if DoesWindowNameExist("Login") then
		WindowSetShowing("Login", true)
	end
	if DoesWindowNameExist("LoginWindow") then
		WindowSetShowing("LoginWindow", true)
	end
	if preserveMaskedPass ~= false and Login and not Login.StreamerMode then
		local curId = SR.GetTypedUsername()
		if curId == "" then
			curId = SR.ResolvePreferredStartupAccountId()
			if curId ~= "" then
				SR.SetEditBoxTextSync("Username", SR.ToWString(curId))
			end
		end
		if curId ~= "" then
			local _, sessPass = SR.GetSessionCredentialsForKey(curId)
			if sessPass and sessPass ~= "" then
				SR._UserClearedMaskedPassFor = nil
				SR.ActiveMaskedAccount = curId
				SR._LastObservedPassText = Login.STREAMER_DUMMY_PASS
				SR.SetEditBoxTextSync("Password", StringToWString(Login.STREAMER_DUMMY_PASS))
			end
		end
		SR.RefreshAccountStageUI()
	end
end

function SR.CloseErrorModal()
	if DoesWindowNameExist("SmartReloginErrorModal") then
		WindowSetShowing("SmartReloginErrorModal", false)
	end
	SR.SweepLegacyLoginDialogs()
end

function SR.OnErrorModalConfirm()
	local cb = SR._ErrorModalCallback
	local focusTarget = SR._ErrorModalFocusTarget
	SR._ErrorModalCallback = nil
	SR._ErrorModalFocusTarget = nil
	SR.CloseErrorModal()
	if type(cb) == "function" then
		pcall(cb)
	end
	SR.SweepLegacyLoginDialogs()
	if focusTarget and DoesWindowNameExist(focusTarget) and WindowGetShowing(focusTarget) then
		WindowAssignFocus(focusTarget, true)
	elseif DoesWindowNameExist("LoginWindow") and WindowGetShowing("LoginWindow") then
		WindowAssignFocus("LoginWindow", true)
	end
end

function SR.ShowLoginErrorModal(titleUtf8, bodyWOrUtf8, subUtf8, onConfirm, btnLabelUtf8, focusOnClose)
	SR.SweepLegacyLoginDialogs()
	if not DoesWindowNameExist("SmartReloginErrorModal") and CreateWindow then
		pcall(CreateWindow, "SmartReloginErrorModal", false)
	end
	if not DoesWindowNameExist("SmartReloginErrorModal") then
		if type(onConfirm) == "function" then
			pcall(onConfirm)
		end
		return
	end
	if DoesWindowNameExist("SmartReloginErrorModalBackground") then
		WindowSetAlpha("SmartReloginErrorModalBackground", 0.96)
	end
	if DoesWindowNameExist("SmartReloginErrorModalTitle") then
		local titleW = (type(titleUtf8) == "wstring") and titleUtf8 or SR.W(titleUtf8 or "⚠ ネットワーク・接続エラー")
		LabelSetText("SmartReloginErrorModalTitle", titleW)
	end
	if DoesWindowNameExist("SmartReloginErrorModalBody") then
		local bodyW = (type(bodyWOrUtf8) == "wstring") and bodyWOrUtf8 or SR.W(tostring(bodyWOrUtf8 or ""))
		LabelSetText("SmartReloginErrorModalBody", bodyW)
	end
	if DoesWindowNameExist("SmartReloginErrorModalSub") then
		LabelSetText("SmartReloginErrorModalSub", SR.W(subUtf8 or "［OK］を押すと最初のID入力画面へ戻ります。"))
	end
	SR.SetupFramedButton("SmartReloginErrorModalOkBtn", btnLabelUtf8 or "OK （ID入力画面へ戻る）", {
		color   = { r = 255, g = 225, b = 130 },
		tooltip = "ダイアログを閉じて続行します（Enter / Esc でも確定）",
		onClick = function() SR.OnErrorModalConfirm() end,
	})
	SR._ErrorModalCallback = onConfirm
	SR._ErrorModalFocusTarget = focusOnClose or "LoginWindow"
	if WindowSetLayer and Window and Window.Layers and Window.Layers.POPUP then
		pcall(WindowSetLayer, "SmartReloginErrorModal", Window.Layers.POPUP)
	end
	WindowSetShowing("SmartReloginErrorModal", true)
	WindowAssignFocus("SmartReloginErrorModal", true)
end

function SR.ForceSyncAnchors()
	if ForceProcessAllWindowAnchors then
		pcall(ForceProcessAllWindowAnchors)
	end
	if WindowForceProcessAnchors then
		for _, wName in ipairs(SR.DYNAMIC_WINDOWS) do
			if DoesWindowNameExist(wName) then
				pcall(WindowForceProcessAnchors, wName)
			end
		end
		if DoesWindowNameExist("StreamerLoginBar") then
			pcall(WindowForceProcessAnchors, "StreamerLoginBar")
		end
	end
end

function SR.ReplaceLegacyStreamerButton(oldBtn, newBtn, parentWin, w, h, anchorPt, relPt, ox, oy, labelText, opts)
	if not CreateWindowFromTemplate or not DoesWindowNameExist(parentWin) then
		return
	end
	if DoesWindowNameExist(oldBtn) then
		WindowSetShowing(oldBtn, false)
	end
	if not DoesWindowNameExist(newBtn) then
		pcall(CreateWindowFromTemplate, newBtn, "SmartReloginFramedBtnTemplate", parentWin)
	end
	if not DoesWindowNameExist(newBtn) then
		return
	end
	WindowSetDimensions(newBtn, w, h)
	WindowClearAnchors(newBtn)
	WindowAddAnchor(newBtn, anchorPt, parentWin, relPt, ox, oy)
	WindowSetShowing(newBtn, true)
	SR.SetupFramedButton(newBtn, labelText, opts)
end

function SR.SyncStreamerBarUI()
	if not DoesWindowNameExist("SmartReloginStreamerToggleBtn") then
		return
	end
	if DoesWindowNameExist("StreamerLoginBarBG") then
		WindowSetShowing("StreamerLoginBarBG", false)
	end
	if DoesWindowNameExist("StreamerLoginBarFrame") then
		WindowSetShowing("StreamerLoginBarFrame", false)
	end
	if DoesWindowNameExist("StreamerLoginBarToggleBtn") then
		WindowSetShowing("StreamerLoginBarToggleBtn", false)
	end
	if DoesWindowNameExist("StreamerLoginBarConfigBtn") then
		WindowSetShowing("StreamerLoginBarConfigBtn", false)
	end

	if Login and Login.StreamerMode then
		SR.SetFramedButtonLabel(
			"SmartReloginStreamerToggleBtn",
			"● 配信モード: ON",
			{ r = 115, g = 255, b = 170 },
			false
		)
	else
		SR.SetFramedButtonLabel(
			"SmartReloginStreamerToggleBtn",
			"配信モード: OFF",
			{ r = 230, g = 238, b = 252 },
			false
		)
	end
	SR.SetFramedButtonLabel(
		"SmartReloginStreamerConfigBtn",
		"配信ログイン設定",
		{ r = 255, g = 228, b = 148 },
		false
	)
end

function SR.SyncStreamerMapRevealBtn()
	if not DoesWindowNameExist("SmartReloginStreamerMapRevealBtn") then
		return
	end
	if DoesWindowNameExist("StreamerMapRevealBtn") then
		WindowSetShowing("StreamerMapRevealBtn", false)
	end
	if Login and Login.StreamerMapRevealReal then
		SR.SetFramedButtonLabel(
			"SmartReloginStreamerMapRevealBtn",
			"● 実名表示: 全表示中",
			{ r = 255, g = 185, b = 120 },
			false
		)
	else
		SR.SetFramedButtonLabel(
			"SmartReloginStreamerMapRevealBtn",
			"実名表示: マスク中",
			{ r = 135, g = 235, b = 255 },
			false
		)
	end
end

function SR.SyncStreamerSlotQuickTabs()
	if not Login or not Login.StreamerAccounts then return end
	local curSlot = tonumber(Login.StreamerCfgEditAcctSlot) or 1
	local maxSlots = Login.MAX_STREAMER_ACCOUNTS or 8
	local regCount = 0
	for s = 1, maxSlots do
		local acct = Login.StreamerAccounts[s]
		local hasId = (acct and acct.realId and acct.realId ~= "")
		if hasId then regCount = regCount + 1 end
		local btnName = "SmartReloginStreamerSlotTab" .. tostring(s)
		if DoesWindowNameExist(btnName) then
			local lbl = hasId and (tostring(s) .. "●") or tostring(s)
			local col
			if s == curSlot then
				col = { r = 120, g = 255, b = 175 }
				if DoesWindowNameExist(btnName .. "BG") then
					WindowSetTintColor(btnName .. "BG", 26, 68, 52)
					WindowSetAlpha(btnName .. "BG", 0.96)
				end
			elseif hasId then
				col = { r = 255, g = 225, b = 130 }
				if DoesWindowNameExist(btnName .. "BG") then
					WindowSetTintColor(btnName .. "BG", 24, 32, 48)
					WindowSetAlpha(btnName .. "BG", 0.92)
				end
			else
				col = { r = 145, g = 155, b = 172 }
				if DoesWindowNameExist(btnName .. "BG") then
					WindowSetTintColor(btnName .. "BG", 14, 18, 26)
					WindowSetAlpha(btnName .. "BG", 0.85)
				end
			end
			SR.SetFramedButtonLabel(btnName, lbl, col, false)
		end
	end
	if DoesWindowNameExist("StreamerCfgAcctSlotTitle") then
		LabelSetText("StreamerCfgAcctSlotTitle", SR.W(string.format("アカウント枠 (%d/%d登録):", regCount, maxSlots)))
	end
end

function SR.OnSelectStreamerSlotTab(slotIndex)
	if not Login then return end
	local s = tonumber(slotIndex) or 1
	local maxSlots = Login.MAX_STREAMER_ACCOUNTS or 8
	if s < 1 or s > maxSlots then return end
	Login.StreamerCfgEditAcctSlot = s
	if DoesWindowNameExist("StreamerCfgFeedbackLabel") then
		LabelSetText("StreamerCfgFeedbackLabel", L"")
	end
	if Login.RefreshStreamerConfigWindowUI then
		Login.RefreshStreamerConfigWindowUI()
	end
	if Login.RefreshStreamerMappingWindowUI then
		Login.RefreshStreamerMappingWindowUI()
	end
	SR.SyncStreamerSlotQuickTabs()
end

function SR.ImportNormalAccountsToStreamerSlots()
	if not Login or not Login.StreamerAccounts then return 0 end
	if not SR._AccountsLoadedOnce then
		pcall(SR.LoadRegisteredAccounts)
		SR._AccountsLoadedOnce = true
	end
	local regList = SR.RegisteredAccounts or {}
	local maxSlots = Login.MAX_STREAMER_ACCOUNTS or 8
	local importedCount = 0
	local firstTargetSlot = nil

	for _, item in ipairs(regList) do
		local idStr = SR.NormalizeString(item and item.id)
		if idStr ~= "" and not SR.IsStreamerSlotPlaceholder(idStr) then
			local resolvedPw = (item.password and item.password ~= "") and item.password or ""
			if resolvedPw == "" then
				local _, sessPw = SR.GetSessionCredentialsForKey(idStr)
				if sessPw and sessPw ~= "" then
					resolvedPw = sessPw
				end
			end
			local rawMemo = item.memoW or item.memo
			local memoW = (rawMemo and type(rawMemo) == "wstring" and rawMemo ~= L"") and rawMemo or L""

			-- 1. Check if this account ID is already in a streamer slot
			local matchedSlot = nil
			for s = 1, maxSlots do
				local a = Login.StreamerAccounts[s]
				if a and a.realId and string.lower(a.realId) == string.lower(idStr) then
					matchedSlot = s
					break
				end
			end

			-- 2. Otherwise find the first empty streamer slot
			if not matchedSlot then
				for s = 1, maxSlots do
					local a = Login.StreamerAccounts[s]
					if a and (not a.realId or a.realId == "") then
						matchedSlot = s
						break
					end
				end
			end

			if matchedSlot then
				local targetAcct = Login.StreamerAccounts[matchedSlot]
				targetAcct.realId = idStr
				if resolvedPw ~= "" then
					targetAcct.password = resolvedPw
				end
				if (not targetAcct.alias or targetAcct.alias == L"") and memoW ~= L"" then
					targetAcct.alias = memoW
				end
				importedCount = importedCount + 1
				if not firstTargetSlot then
					firstTargetSlot = matchedSlot
				end
			end
		end
	end

	if importedCount > 0 then
		if firstTargetSlot then
			Login.StreamerCfgEditAcctSlot = firstTargetSlot
			Login.StreamerActiveAcctSlot  = firstTargetSlot
		end
		Login.StreamerMode = true
		if Login.SaveStreamerData then Login.SaveStreamerData() end
		if Login.UpdateStreamerBarUI then Login.UpdateStreamerBarUI() end
		if Login.RefreshStreamerConfigWindowUI then Login.RefreshStreamerConfigWindowUI() end
		if Login.RefreshStreamerMappingWindowUI then Login.RefreshStreamerMappingWindowUI() end
		SR.SyncStreamerSlotQuickTabs()
		if Login.CurLoginStage == Login.STAGE_ACCOUNTPASSWORD and Login.ApplyStreamerAccountStageUI then
			Login.ApplyStreamerAccountStageUI()
		elseif Login.CurLoginStage == Login.STAGE_CHARACTERSELECT and Login.RefreshCharacterSelectStreamerLabels then
			Login.RefreshCharacterSelectStreamerLabels()
		end
		if DoesWindowNameExist("StreamerCfgFeedbackLabel") then
			LabelSetText(
				"StreamerCfgFeedbackLabel",
				SR.W(string.format("通常登録アカウント %d 件を配信枠へ取り込み、配信モード(ON)に反映しました。", importedCount))
			)
		end
	else
		if DoesWindowNameExist("StreamerCfgFeedbackLabel") then
			LabelSetText(
				"StreamerCfgFeedbackLabel",
				SR.W("取り込み可能な通常登録アカウントが見つかりません（先に通常画面で＋登録してください）。")
			)
		end
	end
	return importedCount
end

function SR.UpgradeStreamerUI()
	if not CreateWindowFromTemplate then
		return
	end

	-- 1. Top-right StreamerLoginBar: eliminate 9-slice 90px min-height black overhang
	--    and dark-bronze unreadable text without touching Login/Source/*
	if DoesWindowNameExist("StreamerLoginBar") then
		if DoesWindowNameExist("StreamerLoginBarBG") then
			WindowSetShowing("StreamerLoginBarBG", false)
		end
		if DoesWindowNameExist("StreamerLoginBarFrame") then
			WindowSetShowing("StreamerLoginBarFrame", false)
		end
		if DoesWindowNameExist("StreamerLoginBarToggleBtn") then
			WindowSetShowing("StreamerLoginBarToggleBtn", false)
		end
		if DoesWindowNameExist("StreamerLoginBarConfigBtn") then
			WindowSetShowing("StreamerLoginBarConfigBtn", false)
		end

		WindowSetDimensions("StreamerLoginBar", 376, 44)

		if not DoesWindowNameExist("SmartReloginStreamerSkin") then
			pcall(CreateWindowFromTemplate, "SmartReloginStreamerSkin", "SmartReloginDarkCardTemplate", "StreamerLoginBar")
			if DoesWindowNameExist("SmartReloginStreamerSkin") then
				WindowClearAnchors("SmartReloginStreamerSkin")
				WindowAddAnchor("SmartReloginStreamerSkin", "topleft", "StreamerLoginBar", "topleft", 0, 0)
				WindowAddAnchor("SmartReloginStreamerSkin", "bottomright", "StreamerLoginBar", "bottomright", 0, 0)
				WindowSetShowing("SmartReloginStreamerSkin", true)
				if DoesWindowNameExist("SmartReloginStreamerSkinBG") then
					WindowSetAlpha("SmartReloginStreamerSkinBG", 0.88)
				end
			end
		end

		SR.ReplaceLegacyStreamerButton(
			"StreamerLoginBarToggleBtn",
			"SmartReloginStreamerToggleBtn",
			"StreamerLoginBar",
			178, 30,
			"left", "left", 8, 0,
			"配信モード: OFF",
			{
				color   = { r = 230, g = 238, b = 252 },
				tooltip = "配信ログインモード（ID・キャラ名のエイリアス保護）の ON / OFF を切り替えます",
				onClick = function()
					if Login and Login.OnToggleStreamerMode then
						Login.OnToggleStreamerMode()
					end
				end,
			}
		)

		SR.ReplaceLegacyStreamerButton(
			"StreamerLoginBarConfigBtn",
			"SmartReloginStreamerConfigBtn",
			"StreamerLoginBar",
			174, 30,
			"right", "right", -8, 0,
			"配信ログイン設定",
			{
				color   = { r = 255, g = 228, b = 148 },
				tooltip = "配信ログイン用のエイリアス・アカウント枠設定を開閉します",
				onClick = function()
					if Login and Login.ToggleStreamerConfigWindow then
						Login.ToggleStreamerConfigWindow()
					end
				end,
			}
		)

		SR.SyncStreamerBarUI()
	end

	-- 2. StreamerLoginConfigWindow bottom buttons, 1-click Import & Quick Slot Tabs (1..8)
	if DoesWindowNameExist("StreamerLoginConfigWindow") then
		if Login then
			Login.OnStreamerCfgSelectSlot = SR.OnSelectStreamerSlotTab
		end

		-- Top-right 1-Click Import from SmartRelogin normal accounts
		SR.ReplaceLegacyStreamerButton(
			"SmartReloginStreamerCfgImportBtn_Dummy",
			"SmartReloginStreamerCfgImportBtn",
			"StreamerLoginConfigWindow",
			214, 28,
			"topleft", "topleft", 464, 8,
			"通常登録から一括取込",
			{
				color   = { r = 135, g = 235, b = 255 },
				tooltip = "通常モード（SmartRelogin）に登録済みのID・PW・メモを配信枠1〜8へ一括で取り込みます",
				onClick = function()
					SR.ImportNormalAccountsToStreamerSlots()
				end,
			}
		)

		-- Direct Quick Slot Selector Tabs (1..8) with registration status dot (●)
		if DoesWindowNameExist("StreamerCfgSlotPrevBtn") then
			WindowSetShowing("StreamerCfgSlotPrevBtn", false)
		end
		if DoesWindowNameExist("StreamerCfgSlotValue") then
			WindowSetShowing("StreamerCfgSlotValue", false)
		end
		if DoesWindowNameExist("StreamerCfgSlotNextBtn") then
			WindowSetShowing("StreamerCfgSlotNextBtn", false)
		end

		for s = 1, (Login and Login.MAX_STREAMER_ACCOUNTS or 8) do
			local slotIdx = s
			local tabBtn = "SmartReloginStreamerSlotTab" .. tostring(slotIdx)
			local tabX = 190 + (slotIdx - 1) * 29
			SR.ReplaceLegacyStreamerButton(
				tabBtn .. "_Dummy",
				tabBtn,
				"StreamerLoginConfigWindow",
				27, 24,
				"topleft", "topleft", tabX, 60,
				tostring(slotIdx),
				{
					color   = { r = 200, g = 210, b = 225 },
					tooltip = string.format("アカウント枠 %d を直接開きます（●＝ID登録済）", slotIdx),
					onClick = function()
						SR.OnSelectStreamerSlotTab(slotIdx)
					end,
				}
			)
		end
		SR.SyncStreamerSlotQuickTabs()

		SR.ReplaceLegacyStreamerButton(
			"StreamerCfgSaveBtn",
			"SmartReloginStreamerCfgSaveBtn",
			"StreamerLoginConfigWindow",
			174, 34,
			"topleft", "topleft", 26, 495,
			"保存・適用",
			{
				color   = { r = 135, g = 255, b = 175 },
				tooltip = "現在の枠の設定を暗号化保存し、配信モード(ON)として即時反映します",
				onClick = function()
					if Login and Login.OnStreamerCfgSave then Login.OnStreamerCfgSave() end
				end,
			}
		)
		SR.ReplaceLegacyStreamerButton(
			"StreamerCfgMapBtn",
			"SmartReloginStreamerCfgMapBtn",
			"StreamerLoginConfigWindow",
			174, 34,
			"topleft", "topleft", 212, 495,
			"マッピング確認",
			{
				color   = { r = 145, g = 228, b = 255 },
				tooltip = "エイリアスと実名・実IDの対応一覧を確認します",
				onClick = function()
					if Login and Login.ToggleStreamerMappingWindow then Login.ToggleStreamerMappingWindow() end
				end,
			}
		)
		SR.ReplaceLegacyStreamerButton(
			"StreamerCfgClearBtn",
			"SmartReloginStreamerCfgClearBtn",
			"StreamerLoginConfigWindow",
			132, 34,
			"topleft", "topleft", 398, 495,
			"枠消去",
			{
				color   = { r = 255, g = 150, b = 150 },
				tooltip = "選択中のアカウント枠の登録内容を消去します",
				onClick = function()
					if Login and Login.OnStreamerCfgClearSlot then Login.OnStreamerCfgClearSlot() end
				end,
			}
		)
		SR.ReplaceLegacyStreamerButton(
			"StreamerCfgCloseBtn",
			"SmartReloginStreamerCfgCloseBtn",
			"StreamerLoginConfigWindow",
			132, 34,
			"topleft", "topleft", 542, 495,
			"閉じる",
			{
				color   = { r = 230, g = 238, b = 252 },
				tooltip = "設定ウィンドウを閉じます",
				onClick = function()
					if Login and Login.CloseStreamerConfigWindow then Login.CloseStreamerConfigWindow() end
				end,
			}
		)
	end

	-- 3. StreamerLoginMappingWindow buttons: crisp gold-framed dark theme
	if DoesWindowNameExist("StreamerLoginMappingWindow") then
		SR.ReplaceLegacyStreamerButton(
			"StreamerMapRevealBtn",
			"SmartReloginStreamerMapRevealBtn",
			"StreamerLoginMappingWindow",
			184, 30,
			"topleft", "topleft", 432, 54,
			"実名表示: マスク中",
			{
				color   = { r = 135, g = 235, b = 255 },
				tooltip = "実アカウントID・実キャラ名のマスク表示／全表示を切り替えます",
				onClick = function()
					if Login and Login.OnToggleStreamerMapReveal then Login.OnToggleStreamerMapReveal() end
				end,
			}
		)
		SR.ReplaceLegacyStreamerButton(
			"StreamerMapCloseBtn",
			"SmartReloginStreamerMapCloseBtn",
			"StreamerLoginMappingWindow",
			160, 34,
			"topleft", "topleft", 240, 504,
			"閉じる",
			{
				color   = { r = 230, g = 238, b = 252 },
				tooltip = "マッピング確認ウィンドウを閉じます",
				onClick = function()
					if Login and Login.CloseStreamerMappingWindow then Login.CloseStreamerMappingWindow() end
				end,
			}
		)
		SR.SyncStreamerMapRevealBtn()
	end
end

function SR.InitWindowsAndButtons()
	for _, wName in ipairs(SR.DYNAMIC_WINDOWS) do
		if not DoesWindowNameExist(wName) then
			pcall(CreateWindow, wName, false)
		else
			WindowSetShowing(wName, false)
		end
	end
	SR._WindowsInitialized = true
	SR._AppliedLoginLayoutMode = nil

	-- Match LoginWindow semi-translucent dark obsidian card feel
	if DoesWindowNameExist("SmartReloginAccountDropdownBackground") then
		WindowSetAlpha("SmartReloginAccountDropdownBackground", 0.97)
	end
	local cardBGs = {
		"SmartReloginMemoModalBackground",
		"SmartReloginCharNoticeBannerBackground",
		"SmartReloginStatusOverlayBackground",
		"SmartReloginRetryOverlayBackground",
	}
	for _, bgWin in ipairs(cardBGs) do
		if DoesWindowNameExist(bgWin) then
			WindowSetAlpha(bgWin, 0.88)
		end
	end

	-- Integrated LoginWindow Editable Account ComboBox & Inline Controls
	SR.EnsureInlineComboWidgets()
	SR.ApplyLoginWindowLayout(Login and Login.StreamerMode == true)

	-- ComboBox Dropdown Controls
	SR.SetupFramedButton("SmartReloginDropdownNewBtn", "＋ 新しいアカウントを手入力...", {
		color   = { r = 145, g = 255, b = 180 },
		tooltip = "入力欄をクリアして新しいアカウントIDを直接手入力します",
		onClick = function() SR.OnStartNewAccountInput() end,
	})
	SR.SetupFramedButton("SmartReloginDropdownPrevBtn", "◀ 前へ", {
		onClick = function()
			if SR.DropdownPage > 1 then
				SR.DropdownPage = SR.DropdownPage - 1
				SR.RefreshDropdownRows()
			end
		end,
	})
	SR.SetupFramedButton("SmartReloginDropdownNextBtn", "次へ ▶", {
		onClick = function()
			SR.DropdownPage = SR.DropdownPage + 1
			SR.RefreshDropdownRows()
		end,
	})

	-- Memo Modal Buttons
	SR.SetupFramedButton("SmartReloginMemoSaveBtn", "登録・保存", {
		color   = { r = 135, g = 255, b = 175 },
		tooltip = "アカウントIDと表示メモを保存します（Enterキーでも確定）",
		onClick = function() SR.OnMemoSaveConfirm() end,
	})
	SR.SetupFramedButton("SmartReloginMemoCancelBtn", "キャンセル", {
		tooltip = "登録せずに閉じます",
		onClick = function() SR.CloseMemoModal() end,
	})

	-- Explicit Back Navigation Buttons
	SR.SetupFramedButton("SmartReloginServerBackBtn", "◀ ID選択へ戻る", {
		color   = { r = 215, g = 235, b = 255 },
		tooltip = "アカウントID選択画面へ戻ります",
		onClick = function() SR.NavigateBackToAccountSelect() end,
	})
	SR.SetupFramedButton("SmartReloginCharToShardBtn", "◀ シャード選択", {
		color   = { r = 135, g = 235, b = 255 },
		tooltip = "ID・PWの再入力なしでシャード（サーバー）選択画面へ戻ります",
		onClick = function() SR.NavigateBackToShardSelect() end,
	})
	SR.SetupFramedButton("SmartReloginCharToAcctBtn", "◀ ID切替", {
		color   = { r = 215, g = 225, b = 240 },
		tooltip = "アカウントID選択画面へ戻ります",
		onClick = function() SR.NavigateBackToAccountSelect() end,
	})

	-- Notice Banner & Overlay Cancel Buttons
	SR.SetupFramedButton("SmartReloginCharNoticeCloseBtn", "閉じる", {
		tooltip = "この案内メッセージを閉じます",
		onClick = function() SR.HideCharNoticeBanner() end,
	})
	SR.SetupFramedButton("SmartReloginStatusCancelBtn", "中止してID選択へ戻る", {
		color   = { r = 255, g = 205, b = 130 },
		tooltip = "自動遷移を中止してアカウントID選択画面へ戻ります",
		onClick = function() SR.CancelAllAutomatedFlows(true) end,
	})
	SR.SetupFramedButton("SmartReloginRetryCancelBtn", "待機を中止してキャラ選択へ戻る", {
		color   = { r = 255, g = 215, b = 120 },
		tooltip = "自動再試行を中止し、ID・PW再入力なしでキャラ選択画面へ戻ります",
		onClick = function() SR.AbortRetryToCharacterSelect("cancel") end,
	})
	if DoesWindowNameExist("SmartReloginErrorModalBackground") then
		WindowSetAlpha("SmartReloginErrorModalBackground", 0.96)
	end
	SR.SetupFramedButton("SmartReloginErrorModalOkBtn", "OK （ID入力画面へ戻る）", {
		color   = { r = 255, g = 225, b = 130 },
		tooltip = "ダイアログを閉じてID入力画面へ戻ります（Enter / Esc でも確定）",
		onClick = function() SR.OnErrorModalConfirm() end,
	})

	-- Runtime Streamer Login Bar & Modal Button Visual Upgrade
	SR.UpgradeStreamerUI()

	SR.ForceSyncAnchors()
end

function SR.PostCreateWindowSetSync()
	if not SR._WindowsInitialized then
		SR.InitWindowsAndButtons()
	end
	-- BUG-429: Re-bind "Root" and "Login" network handlers after Login.Initialize() completes
	if SR.RebindLoginNetworkEventHandlers then
		SR.RebindLoginNetworkEventHandlers()
	end
	SR.ForceSyncAnchors()
	if SR.AutoNav.active then
		WindowSetShowing("Splash", false)
		WindowSetShowing("Login", true)
		WindowSetShowing("LoginWindow", false)
		WindowSetShowing("ServerSelectWindow", false)
		WindowSetShowing("CharacterSelectWindow", false)
	elseif not SR.RetryState.active then
		SR.SyncStageAuxiliaryWidgets(Login.CurLoginStage)
	end
end

function SR.SyncStageAuxiliaryWidgets(curStage)
	local isAcctStage  = (curStage == Login.STAGE_ACCOUNTPASSWORD)
	local isShardStage = (curStage == Login.STAGE_SERVERSELECT)
	local isCharStage  = (curStage == Login.STAGE_CHARACTERSELECT)

	if DoesWindowNameExist("SmartReloginServerBackBtn") then
		WindowSetShowing("SmartReloginServerBackBtn", isShardStage)
	end
	if DoesWindowNameExist("SmartReloginCharToShardBtn") then
		WindowSetShowing("SmartReloginCharToShardBtn", isCharStage)
	end
	if DoesWindowNameExist("SmartReloginCharToAcctBtn") then
		WindowSetShowing("SmartReloginCharToAcctBtn", isCharStage)
	end
	if isCharStage and DoesWindowNameExist("CharacterSelectWindowPreviousButton") then
		-- Hide tiny unlabeled 30x24 button in favor of explicit [◀ シャード選択] / [◀ ID切替]
		WindowSetShowing("CharacterSelectWindowPreviousButton", false)
	end
	if not isCharStage then
		SR.HideCharNoticeBanner()
	elseif SR.PendingCharBannerText then
		local msg = SR.PendingCharBannerText
		SR.PendingCharBannerText = nil
		SR.ShowCharNoticeBanner(msg)
	end

	if isAcctStage then
		SR.RefreshAccountStageUI()
	else
		SR.SetInlineComboWidgetsShowing(false)
		SR.CloseDropdown()
		SR.CloseMemoModal()
		SR.BlurLoginEditBoxes()
	end
end

function SR.CheckPostLogoutAutoNavigation()
	if not (IsLoginBefore and IsLoginBefore()) then
		return false
	end

	local entries, lastMeta = SR.LoadSessionStore()
	local curKey = ""
	if UserData and UserData.Settings and UserData.Settings.Login then
		curKey = SR.NormalizeString(UserData.Settings.Login.lastUserName)
	end
	if (curKey == "" or not entries[curKey]) and lastMeta and lastMeta.key ~= "" and entries[lastMeta.key] then
		curKey = lastMeta.key
	end
	if curKey == "" or not entries[curKey] then
		return false
	end

	local rec = entries[curKey]
	local realId, pass = SR.DecodeSessionRecord(rec)
	if not realId or not pass then
		return false
	end

	-- Cache in Login VM RAM & consume nextTarget so it never double-fires
	local targetMode = rec.nextTarget or "NONE"
	local targetShard = tonumber(rec.targetShardId) or -1
	if targetShard < 0 and UserData and UserData.Settings and UserData.Settings.Login then
		targetShard = tonumber(UserData.Settings.Login.lastShardSelected) or -1
	end

	SR.MemorySessions[curKey] = { realAccount = realId, password = pass, shardId = targetShard }
	SR.MemorySessions[realId] = { realAccount = realId, password = pass, shardId = targetShard }
	SR.AuthenticatedKeysInWindow[curKey] = true
	SR.AuthenticatedKeysInWindow[realId] = true

	if targetMode ~= "NONE" then
		rec.nextTarget = "NONE"
		entries[curKey] = rec
		SR.SaveSessionStore(entries, lastMeta)
	end

	if targetMode == "CHAR_SELECT" then
		SR.StartAutoNavigation("CHAR_SELECT", realId, pass, curKey, targetShard, nil)
		return true
	elseif targetMode == "SHARD_SELECT" then
		SR.StartAutoNavigation("SHARD_SELECT", realId, pass, curKey, targetShard, nil)
		return true
	end

	-- "ACCOUNT_SELECT" or "NONE": stay on STAGE_ACCOUNTPASSWORD with session masked ready
	if not Login.StreamerMode then
		SR.ApplyAccountToLoginFields(curKey, true, false)
	end
	return false
end

function SR.InstallHooks()
	if not Login or not Login.LoginStages then
		return false
	end
	if Login._ArtemisSmartReloginHooked then
		return true
	end
	Login._ArtemisSmartReloginHooked = true

	-- 1. Hook BroadcastEvent to persist any draft ID/PW and reset stale auto-skip targets on Quit
	if BroadcastEvent and not SR._OrigBroadcastEvent then
		SR._OrigBroadcastEvent = BroadcastEvent
		BroadcastEvent = function(eventId, ...)
			if SystemData and SystemData.Events and eventId == SystemData.Events.EXIT_GAME then
				if SR.RequestSafeExitGame then
					SR.RequestSafeExitGame()
					return
				end
				pcall(SR.PersistDraftOnExitGame)
			end
			return SR._OrigBroadcastEvent(eventId, ...)
		end
	end

	-- 2. Fix Login.GetEditBoxWString so cleared C++ EditBoxes (L"") never read stale _G[name].Text,
	--    and mirror StreamerLogin.dat to UserInterface/Artemis/artemis_streamer.dat (UAC-safe!)
	if Login.GetEditBoxWString then
		Login.GetEditBoxWString = function(editName)
			local rawW = SR.GetLiveEditBoxWString(editName)
			if Login.TrimWString then
				return Login.TrimWString(rawW)
			end
			return rawW
		end
	end

	if Login.LoadStreamerData then
		local origLoadStreamerData = Login.LoadStreamerData
		Login.LoadStreamerData = function(...)
			origLoadStreamerData(...)
			local fbPath = Login.STREAMER_DATA_FILE or "logs/StreamerLogin.dat"
			local fLines = SR.ReadLinesFromSingleFile("ArtemisSlmChkF", fbPath)
			local pLines = SR.ReadLinesFromSingleFile("ArtemisSlmChkP", SR.STREAMER_FILE)
			local cleanF = SR.ExtractCleanSlmLines(fLines)
			local cleanP = SR.ExtractCleanSlmLines(pLines)

			if #cleanP > 0 and #cleanP >= #cleanF then
				SR.ApplyStreamerLinesToLogin(pLines)
				if #cleanF < #cleanP then
					SR.WriteLinesToSingleFile("ArtemisSlmSyncF", fbPath, cleanP)
				end
				SR.SyncStreamerWaypointFlag()
			elseif #cleanF > 0 then
				-- Apply via SR.SplitByPipe because Login.lua:2186 string.gmatch yields 0 tokens in UOSA LuaPlus
				SR.ApplyStreamerLinesToLogin(fLines)
				SR.MirrorStreamerDataToPrimary()
			elseif #cleanF == 0 and #cleanP == 0 then
				-- Prevent stale UserSettings.xml Waypoint 14 (icon="2001") from forcing StreamerMode=true
				-- into an empty "Account 1" state when no StreamerLogin.dat exists!
				local hasConfiguredSlot = false
				for s = 1, (Login.MAX_STREAMER_ACCOUNTS or 8) do
					local a = Login.StreamerAccounts and Login.StreamerAccounts[s]
					if a and a.realId and a.realId ~= "" then
						hasConfiguredSlot = true
						break
					end
				end
				if Login.StreamerMode and not hasConfiguredSlot then
					Login.StreamerMode = false
				end
				SR.MirrorStreamerDataToPrimary()
			end
		end
	end

	if Login.SaveStreamerData then
		local origSaveStreamerData = Login.SaveStreamerData
		Login.SaveStreamerData = function(...)
			origSaveStreamerData(...)
			SR.MirrorStreamerDataToPrimary()
		end
	end

	-- 2b. Hook InterfaceLogin.Update
	local origInterfaceLoginUpdate = InterfaceLogin.Update
	InterfaceLogin.Update = function(timePassed)
		if origInterfaceLoginUpdate then
			origInterfaceLoginUpdate(timePassed)
		end
		SR.Update(timePassed)
	end

	-- 3. Hook Login.Initialize
	local function AppendLogoutTraceFromLogin(tag)
		local existing = SR.ReadLinesFromSingleFile("ArtemisLogoutTraceRead", "logs/artemis_logout_trace.txt")
		if #existing == 0 then
			existing = SR.ReadLinesFromSingleFile("ArtemisLogoutTraceReadU", "UserInterface/Artemis/artemis_logout_trace.txt")
		end
		existing[#existing + 1] = "[" .. tostring(tag) .. "]"
		SR.WriteLinesToSingleFile("ArtemisLogoutTraceWriteL", "logs/artemis_logout_trace.txt", existing)
		SR.WriteLinesToSingleFile("ArtemisLogoutTraceWriteU", "UserInterface/Artemis/artemis_logout_trace.txt", existing)
	end

	local origLoginInitialize = Login.Initialize
	Login.Initialize = function(...)
		local isAfterLogout = (IsLoginBefore and IsLoginBefore()) == true
		SR.LogDiag("INIT_BEGIN", "isLoginBefore=" .. tostring(isAfterLogout))
		if isAfterLogout then
			pcall(AppendLogoutTraceFromLogin, "LOGIN_INIT_BEGIN|CPP_ROOT_DESTROY_SUCCEEDED")
		end
		-- Load registered accounts FIRST so SR.RegisteredAccounts is populated in RAM
		-- before SanitizeColdBootSessionTargets / LoadSessionStore runs.
		local okLoad, errLoad = pcall(SR.LoadRegisteredAccounts)
		if not okLoad then
			SR.RecordDiagError("LoadRegisteredAccounts", errLoad)
		end
		SR._AccountsLoadedOnce = true

		-- Cold-start: keep saved accounts, memos & encrypted PWs intact; reset only stale auto-nav targets
		if not (IsLoginBefore and IsLoginBefore()) and not SR._ColdBootSanitized then
			SR._ColdBootSanitized = true
			SR.MemorySessions = {}
			SR.AuthenticatedKeysInWindow = {}
			local okSan, errSan = pcall(SR.SanitizeColdBootSessionTargets)
			if not okSan then
				SR.RecordDiagError("SanitizeColdBoot", errSan)
			end
		end

		local prefStartupId = ""
		if not (IsLoginBefore and IsLoginBefore()) then
			local okPref, resPref = pcall(SR.ResolvePreferredStartupAccountId)
			if okPref and type(resPref) == "string" then
				prefStartupId = resPref
			elseif not okPref then
				SR.RecordDiagError("ResolvePreferredStartup", resPref)
			end
			if prefStartupId ~= "" then
				SR.SetLastUserNameSetting(prefStartupId)
			end
		end

		origLoginInitialize(...)
		SR._PrevStreamerMode = (Login.StreamerMode == true)
		SR.InitWindowsAndButtons()

		-- Login.lua:316 calls StringToWString(UserData.Settings.Login.lastUserName) on a wstring,
		-- which returns nil in UOSA.exe; explicitly populate Username EditBox right here!
		if not Login.StreamerMode and prefStartupId ~= "" then
			SR.SetEditBoxTextSync("Username", SR.ToWString(prefStartupId))
		end

		local startedAuto = SR.CheckPostLogoutAutoNavigation()
		if not startedAuto then
			if not Login.StreamerMode and Login.CurLoginStage == Login.STAGE_ACCOUNTPASSWORD then
				local okRest, errRest = pcall(SR.RestoreSavedCredentialsToLoginUI, true, true)
				if not okRest then
					SR.RecordDiagError("InitRestoreUI", errRest)
				end
			end
			SR.SyncStageAuxiliaryWidgets(Login.CurLoginStage)
		end
		SR.UpdateBuildVersionStamp()
		SR.LogDiag("INIT_DONE", "stage=" .. tostring(Login.CurLoginStage) .. " pref=" .. tostring(prefStartupId))
		if isAfterLogout then
			pcall(AppendLogoutTraceFromLogin, "LOGIN_INIT_DONE|stage=" .. tostring(Login.CurLoginStage))
		end
	end

	-- 4. Hook Login.SetStage
	local origSetStage = Login.SetStage
	Login.SetStage = function(curStage, ...)
		origSetStage(curStage, ...)
		SR.SyncStageAuxiliaryWidgets(curStage)
		SR.UpdateBuildVersionStamp()
	end

	-- 5. Hook STAGE_ACCOUNTPASSWORD.Initialize & StreamerMode toggle
	local origAcctStageInit = Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD].Initialize
	Login.LoginStages[Login.STAGE_ACCOUNTPASSWORD].Initialize = function(...)
		SR._StageAcctEnteredElapsed = 0
		local okLoad, errLoad = pcall(SR.LoadRegisteredAccounts)
		if not okLoad then
			SR.RecordDiagError("StageLoadAcct", errLoad)
		end
		SR._AccountsLoadedOnce = true
		origAcctStageInit(...)
		SR._PrevStreamerMode = (Login.StreamerMode == true)
		SR._ManualBlankRequested = false
		SR._UserClearedMaskedPassFor = nil
		local forcePref = (not SR._InitialAccountStageApplied) or (Login.LastLoginStage == Login.STAGE_SPLASH)
		SR._InitialAccountStageApplied = true
		if not Login.StreamerMode then
			local okRest, errRest = pcall(SR.RestoreSavedCredentialsToLoginUI, true, forcePref)
			if not okRest then
				SR.RecordDiagError("StageRestoreUI", errRest)
			end
		else
			SR.RefreshAccountStageUI()
		end
		SR.SyncStreamerBarUI()
		SR.UpdateBuildVersionStamp()
	end

	local origApplyStreamerAcctUI = Login.ApplyStreamerAccountStageUI
	Login.ApplyStreamerAccountStageUI = function(...)
		local wasStreamer = (SR._PrevStreamerMode == true)
		origApplyStreamerAcctUI(...)
		SR._PrevStreamerMode = (Login.StreamerMode == true)
		if not Login.StreamerMode then
			if wasStreamer then
				SR._ManualBlankRequested = false
				SR._UserClearedMaskedPassFor = nil
			end
			SR.RestoreSavedCredentialsToLoginUI(false, wasStreamer)
			if wasStreamer and SR.GetTypedUsername() == "" then
				SR.SetEditBoxTextSync("Username", L"")
			end
		else
			SR.RefreshAccountStageUI()
		end
		SR.SyncStreamerBarUI()
	end

	if Login.UpdateStreamerBarUI then
		local origUpdateStreamerBarUI = Login.UpdateStreamerBarUI
		Login.UpdateStreamerBarUI = function(...)
			origUpdateStreamerBarUI(...)
			SR.SyncStreamerBarUI()
		end
	end

	if Login.RefreshStreamerMappingWindowUI then
		local origRefreshStreamerMapUI = Login.RefreshStreamerMappingWindowUI
		Login.RefreshStreamerMappingWindowUI = function(...)
			origRefreshStreamerMapUI(...)
			SR.SyncStreamerMapRevealBtn()
		end
	end

	if Login.RefreshStreamerConfigWindowUI then
		local origRefreshStreamerCfgUI = Login.RefreshStreamerConfigWindowUI
		Login.RefreshStreamerConfigWindowUI = function(...)
			origRefreshStreamerCfgUI(...)
			SR.SyncStreamerSlotQuickTabs()
		end
	end

	if Login.OnStreamerCfgSave then
		local origOnStreamerCfgSave = Login.OnStreamerCfgSave
		Login.OnStreamerCfgSave = function(...)
			origOnStreamerCfgSave(...)
			local slot = tonumber(Login.StreamerCfgEditAcctSlot) or 1
			local acct = Login.StreamerAccounts and Login.StreamerAccounts[slot]
			local hasValidSlot = acct and ((acct.realId and acct.realId ~= "") or (acct.alias and acct.alias ~= L""))
			if hasValidSlot and not Login.StreamerMode then
				Login.StreamerMode = true
				if Login.SaveStreamerData then Login.SaveStreamerData() end
				if Login.UpdateStreamerBarUI then Login.UpdateStreamerBarUI() end
				if Login.CurLoginStage == Login.STAGE_ACCOUNTPASSWORD and Login.ApplyStreamerAccountStageUI then
					Login.ApplyStreamerAccountStageUI()
				elseif Login.CurLoginStage == Login.STAGE_CHARACTERSELECT and Login.RefreshCharacterSelectStreamerLabels then
					Login.RefreshCharacterSelectStreamerLabels()
				end
				if DoesWindowNameExist("StreamerCfgFeedbackLabel") then
					LabelSetText(
						"StreamerCfgFeedbackLabel",
						SR.W(string.format("枠 %d の設定を暗号化保存し、配信モード(ON)として即時反映しました。", slot))
					)
				end
			end
			SR.SyncStreamerSlotQuickTabs()
		end
	end

	if Login.OnStreamerCfgClearSlot then
		local origOnStreamerCfgClear = Login.OnStreamerCfgClearSlot
		Login.OnStreamerCfgClearSlot = function(...)
			origOnStreamerCfgClear(...)
			SR.SyncStreamerSlotQuickTabs()
		end
	end

	-- 6. Hook Login.ToggleLogin & Login.ResolveLoginCredentials
	if Login.ToggleLogin then
		local origToggleLogin = Login.ToggleLogin
		Login.ToggleLogin = function(...)
			SR.CloseDropdown()
			return origToggleLogin(...)
		end
	end

	local origResolveCredentials = Login.ResolveLoginCredentials
	Login.ResolveLoginCredentials = function(userW, passW)
		local liveUserW = SR.GetLiveEditBoxWString("Username")
		local livePassW = SR.GetLiveEditBoxWString("Password")
		if Login.TrimWString then
			liveUserW = Login.TrimWString(liveUserW)
			livePassW = Login.TrimWString(livePassW)
		end
		if SR.NormalizeString(liveUserW) ~= "" then
			userW = liveUserW
		end
		if SR.NormalizeString(livePassW) ~= "" then
			passW = livePassW
		end

		local trimmedUiUser = SR.NormalizeString(userW)
		local rawPass = SR.NormalizeString(passW)

		if Login.StreamerMode then
			local finalId, finalPass = origResolveCredentials(userW, passW)
			local slotKey = "Account " .. tostring(Login.StreamerActiveAcctSlot or 1)
			SR.PendingAuth = {
				uiKey       = slotKey,
				realAccount = SR.NormalizeString(finalId),
				password    = tostring(finalPass or ""),
			}
			return finalId, finalPass
		end

		local finalId, finalPass = origResolveCredentials(userW, passW)
		finalId = SR.NormalizeString(finalId)
		if finalId == "" then
			finalId = SR.GetTypedUsername()
		end

		if rawPass == Login.STREAMER_DUMMY_PASS or rawPass == "" then
			local _, sessPass = SR.GetSessionCredentialsForKey(finalId)
			if sessPass and sessPass ~= "" then
				finalPass = sessPass
				SR.ActiveMaskedAccount = finalId
				SR._LastObservedPassText = Login.STREAMER_DUMMY_PASS
				SR.SetEditBoxTextSync("Password", StringToWString(Login.STREAMER_DUMMY_PASS))
			elseif rawPass == Login.STREAMER_DUMMY_PASS then
				-- Account changed manually while dummy bullets remained: clear & prevent wrong PW submission
				finalPass = ""
				SR.ActiveMaskedAccount = nil
				SR._LastObservedPassText = ""
				SR.SetEditBoxTextSync("Password", L"")
			end
		end

		SR.PendingAuth = {
			uiKey       = (trimmedUiUser ~= "" and trimmedUiUser or finalId),
			realAccount = finalId,
			password    = tostring(finalPass or ""),
		}
		return finalId, finalPass
	end

	-- 7. Hook Login.HandleUpdateShardList & ToggleEULAAgree
	local origHandleUpdateShardList = Login.HandleUpdateShardList
	Login.HandleUpdateShardList = function(...)
		if SR.PendingAuth and SR.PendingAuth.realAccount ~= "" and SR.PendingAuth.password ~= "" then
			SR.CommitAuthenticatedSession(
				SR.PendingAuth.uiKey,
				SR.PendingAuth.realAccount,
				SR.PendingAuth.password,
				nil
			)
		end
		if Login.LearnShardListFromServer then
			pcall(Login.LearnShardListFromServer)
		end

		-- Auto-Retry flow: jump directly to SelectShard without flashing ServerSelectWindow
		if SR.RetryState.active and SR.RetryState.phase == "WAIT_SHARDLIST" then
			if SystemData.Login.accepted == true and SR.ShardExistsInServerList(SR.RetryState.shardId) then
				SR.RetryState.phase = "WAIT_CHARLIST"
				SR.RetryState.stepTimeout = SR.STEP_TIMEOUT
				Login.LoginStages[Login.STAGE_SERVERSELECT].CurShardNum = SR.RetryState.shardId
				if UserData and UserData.Settings and UserData.Settings.Login then
					UserData.Settings.Login.lastShardSelected = SR.RetryState.shardId
				end
				SelectShard(SR.RetryState.shardId)
				return
			else
				SR.RetryState.active = false
				if DoesWindowNameExist("SmartReloginRetryOverlay") then
					WindowSetShowing("SmartReloginRetryOverlay", false)
				end
			end
		end

		-- Auto-Skip Navigation flow
		if SR.AutoNav.active then
			if SystemData.Login.accepted ~= true then
				SR.AutoNav.active = false
				SR.HideStatusOverlay()
				origHandleUpdateShardList(...)
				return
			end

			if SR.AutoNav.target == "CHAR_SELECT" and SR.ShardExistsInServerList(SR.AutoNav.shardId) then
				SR.AutoNav.phase = "WAIT_CHARLIST"
				SR.AutoNav.stepTimeout = SR.STEP_TIMEOUT
				Login.LoginStages[Login.STAGE_SERVERSELECT].CurShardNum = SR.AutoNav.shardId
				if UserData and UserData.Settings and UserData.Settings.Login then
					UserData.Settings.Login.lastShardSelected = SR.AutoNav.shardId
				end
				SelectShard(SR.AutoNav.shardId)
				return
			else
				-- SHARD_SELECT target (or fallback if target shard is offline)
				SR.AutoNav.active = false
				SR.AutoNav.phase = "IDLE"
				SR.HideStatusOverlay()
				origHandleUpdateShardList(...)
				return
			end
		end

		origHandleUpdateShardList(...)
	end

	-- 8. Hook Login.HandleUpdateCharList
	local origHandleUpdateCharList = Login.HandleUpdateCharList
	Login.HandleUpdateCharList = function(...)
		-- Auto-Retry flow: immediately attempt SelectCharacter without flashing CharacterSelectWindow
		if SR.RetryState.active and SR.RetryState.phase == "WAIT_CHARLIST" then
			SR.RetryState.phase = "SELECTING_CHAR"
			SR.RetryState.stepTimeout = SR.STEP_TIMEOUT
			SR.AwaitingCharEntry = true
			SR.CommitAuthenticatedSession(
				SR.RetryState.uiKey,
				SR.RetryState.account,
				SR.RetryState.password,
				SR.RetryState.shardId
			)
			SelectCharacter(SR.RetryState.charSlot)
			return
		end

		-- Persist shard selection immediately upon reaching Character Select as well
		local arrivedShardId = Login.LoginStages[Login.STAGE_SERVERSELECT] and Login.LoginStages[Login.STAGE_SERVERSELECT].CurShardNum
		if (arrivedShardId == nil or arrivedShardId < 0) and UserData and UserData.Settings and UserData.Settings.Login then
			arrivedShardId = tonumber(UserData.Settings.Login.lastShardSelected)
		end
		local realAcct, realPass, uiKey = SR.GetActiveCredentials()
		if realAcct and realPass and arrivedShardId and arrivedShardId >= 0 then
			SR.CommitAuthenticatedSession(uiKey or realAcct, realAcct, realPass, arrivedShardId)
		end

		-- Auto-Skip CHAR_SELECT arrival
		if SR.AutoNav.active then
			local banner = SR.AutoNav.bannerAfter
			SR.AutoNav.active = false
			SR.AutoNav.phase = "IDLE"
			SR.AutoNav.bannerAfter = nil
			SR.HideStatusOverlay()
			SR.PendingCharBannerText = banner
		end

		origHandleUpdateCharList(...)
	end

	-- 9. Hook Login.StartGameWithSelectedCharacter
	local origStartGame = Login.StartGameWithSelectedCharacter
	Login.StartGameWithSelectedCharacter = function(...)
		if Login.CurStageData and Login.CurStageData.CurCharNum ~= nil then
			SR.HideCharNoticeBanner()
			if DoesWindowNameExist("SmartReloginCharToShardBtn") then
				WindowSetShowing("SmartReloginCharToShardBtn", false)
			end
			if DoesWindowNameExist("SmartReloginCharToAcctBtn") then
				WindowSetShowing("SmartReloginCharToAcctBtn", false)
			end
			local shardId = Login.LoginStages[Login.STAGE_SERVERSELECT].CurShardNum
			if (shardId == nil or shardId < 0) and UserData and UserData.Settings and UserData.Settings.Login then
				shardId = tonumber(UserData.Settings.Login.lastShardSelected)
			end
			SR.LastAttemptCharSlot = Login.CurStageData.CurCharNum
			SR.LastAttemptShardId  = shardId
			SR.AwaitingCharEntry   = true

			local realAcct, realPass, uiKey = SR.GetActiveCredentials()
			if realAcct and realPass then
				SR.CommitAuthenticatedSession(uiKey or realAcct, realAcct, realPass, shardId)
			end
		end
		return origStartGame(...)
	end

	-- 10. Hook Login.HandleLoginRejected (Intercept statusCode == 5 / 2 lingering character!)
	local origHandleLoginRejected = Login.HandleLoginRejected
	Login.HandleLoginRejected = function(...)
		local code = SystemData and SystemData.Login and SystemData.Login.statusCode
		if (code == 5 or code == 2) and (SR.AwaitingCharEntry or SR.RetryState.active or Login.CurLoginStage == Login.STAGE_CHARACTERSELECT) then
			UndoLogin()
			ButtonSetDisabledFlag("LoginWindowLoginButton", false)
			if SR.BeginOrContinueAutoRetry() then
				return
			end
		end

		-- Idle timeout on Shard Select or Character Select (statusCode == 7):
		-- Prevent Root0Dialog + LoginDialog ("wrong password") double-overlap and return cleanly to ID stage!
		if code == 7 then
			SR.ResetToAccountStageCleanly(true)
			SR.ShowLoginErrorModal(
				"⚠ 接続タイムアウト（自動切断）",
				"一定時間操作がなかったため、サーバーとの接続がタイムアウト（切断）しました。",
				"［OK］を押すと最初のID入力画面からすぐに再ログインできます。",
				function()
					SR.ResetToAccountStageCleanly(true)
				end,
				"OK （ID入力画面へ戻る）",
				"LoginWindow"
			)
			return
		end

		SR.CancelAllAutomatedFlows(false)
		return origHandleLoginRejected(...)
	end

	-- BUG-429: Login-screen active guard, InterfaceCore network hooks, "Root"/"Login" event rebinding, and clean shutdown restore
	function SR.IsLoginUiActive()
		if SystemData and SystemData.PlayState and SystemData.PlayState.isConnected then
			return false
		end
		if not DoesWindowNameExist then return false end
		return DoesWindowNameExist("Login")
			or DoesWindowNameExist("LoginWindow")
			or DoesWindowNameExist("CharacterSelectWindow")
			or DoesWindowNameExist("ServerSelectWindow")
	end

	function SR.RebindLoginNetworkEventHandlers()
		if not (DoesWindowNameExist and SystemData and SystemData.Events) then
			return
		end
		if DoesWindowNameExist("Root") then
			local rootBindings = {
				{ ev = SystemData.Events.GAMESERVER_CONNECT_LOST,   fn = "InterfaceCore.HandleGameserverConnectLost" },
				{ ev = SystemData.Events.GAMESERVER_CONNECT_FAILED, fn = "InterfaceCore.HandleGameserverConnectFailed" },
				{ ev = SystemData.Events.LOGIN_REJECT,              fn = "InterfaceCore.HandleLoginRejected" },
			}
			for i = 1, #rootBindings do
				local b = rootBindings[i]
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
		if DoesWindowNameExist("Login") then
			local loginBindings = {
				{ ev = SystemData.Events.LOGIN_REJECT,         fn = "Login.HandleLoginRejected" },
				{ ev = SystemData.Events.LOGIN_FAILED,         fn = "Login.HandleLoginFailed" },
				{ ev = SystemData.Events.LOGIN_CONNECT_FAILED, fn = "Login.HandleLoginConnectFailed" },
				{ ev = SystemData.Events.LOGIN_CONNECT_LOST,   fn = "Login.HandleLoginConnectLost" },
			}
			for i = 1, #loginBindings do
				local b = loginBindings[i]
				if b.ev then
					if WindowUnregisterEventHandler then
						pcall(WindowUnregisterEventHandler, "Login", b.ev)
					end
					if WindowRegisterEventHandler then
						pcall(WindowRegisterEventHandler, "Login", b.ev, b.fn)
					end
				end
			end
		end
	end

	function SR.RestoreCoreHooks()
		if not InterfaceCore then return end
		if SR._OrigCoreLoginReject then
			InterfaceCore.HandleLoginRejected = SR._OrigCoreLoginReject
			SR._OrigCoreLoginReject = nil
			InterfaceCore._ArtemisLoginRejectWrapped = nil
		end
		if SR._OrigCoreConnectLost then
			InterfaceCore.HandleGameserverConnectLost = SR._OrigCoreConnectLost
			SR._OrigCoreConnectLost = nil
			InterfaceCore._ArtemisConnectLostWrapped = nil
		end
		if SR._OrigCoreConnectFailed then
			InterfaceCore.HandleGameserverConnectFailed = SR._OrigCoreConnectFailed
			SR._OrigCoreConnectFailed = nil
			InterfaceCore._ArtemisConnectFailedWrapped = nil
		end
		if SR._OrigCoreShowPopupMessage then
			InterfaceCore.ShowPopupMessage = SR._OrigCoreShowPopupMessage
			SR._OrigCoreShowPopupMessage = nil
			InterfaceCore._ArtemisShowPopupWrapped = nil
		end
		if SR._OrigCoreIdleWarn then
			InterfaceCore.HandleIdleWarning = SR._OrigCoreIdleWarn
			SR._OrigCoreIdleWarn = nil
			InterfaceCore._ArtemisIdleWarnWrapped = nil
		end
		if DoesWindowNameExist and DoesWindowNameExist("Root") and SystemData and SystemData.Events then
			local rootBindings = {
				{ ev = SystemData.Events.GAMESERVER_CONNECT_LOST,   fn = "InterfaceCore.HandleGameserverConnectLost" },
				{ ev = SystemData.Events.GAMESERVER_CONNECT_FAILED, fn = "InterfaceCore.HandleGameserverConnectFailed" },
				{ ev = SystemData.Events.LOGIN_REJECT,              fn = "InterfaceCore.HandleLoginRejected" },
			}
			for i = 1, #rootBindings do
				local b = rootBindings[i]
				if b.ev then
					if WindowUnregisterEventHandler then pcall(WindowUnregisterEventHandler, "Root", b.ev) end
					if WindowRegisterEventHandler then pcall(WindowRegisterEventHandler, "Root", b.ev, b.fn) end
				end
			end
		end
	end

	function SR.Shutdown()
		SR.RestoreCoreHooks()
	end

	-- Intercept InterfaceCore Root-level login/gameserver error dialogs while in the Login UI
	-- so default blue "Root0Dialog" (UO_StandardDialog) never appears on shard/character select disconnect.
	if InterfaceCore then
		if InterfaceCore.HandleLoginRejected and not InterfaceCore._ArtemisLoginRejectWrapped then
			InterfaceCore._ArtemisLoginRejectWrapped = true
			SR._OrigCoreLoginReject = InterfaceCore.HandleLoginRejected
			InterfaceCore.HandleLoginRejected = function(...)
				if SR.IsLoginUiActive() then
					SR.SweepLegacyLoginDialogs()
					return
				end
				if SR._OrigCoreLoginReject then
					return SR._OrigCoreLoginReject(...)
				end
			end
		end
		if InterfaceCore.HandleGameserverConnectLost and not InterfaceCore._ArtemisConnectLostWrapped then
			InterfaceCore._ArtemisConnectLostWrapped = true
			SR._OrigCoreConnectLost = InterfaceCore.HandleGameserverConnectLost
			InterfaceCore.HandleGameserverConnectLost = function(...)
				if SR.IsLoginUiActive() then
					if UndoLogin then pcall(UndoLogin) end
					if DoesWindowNameExist("LoginWindowLoginButton") then
						pcall(ButtonSetDisabledFlag, "LoginWindowLoginButton", false)
					end
					if SR.RetryState.active and SR.BeginOrContinueAutoRetry() then
						return
					end
					SR.CancelAllAutomatedFlows(false)
					SR.SweepLegacyLoginDialogs()
					local tidLost = (InterfaceCore.TID and InterfaceCore.TID.LABEL_CONNECTION_LOST) or 3000004
					local bodyW = (GetStringFromTid and GetStringFromTid(tidLost)) or L""
					if bodyW == nil or bodyW == L"" then
						bodyW = "Connection lost."
					end
					SR.ShowLoginErrorModal(
						"⚠ ネットワーク・接続エラー",
						bodyW,
						"［OK］を押すと最初のID入力画面からすぐに再ログインできます。",
						function() SR.ResetToAccountStageCleanly(true) end,
						"OK （ID入力画面へ戻る）",
						"LoginWindow"
					)
					return
				end
				if SR._OrigCoreConnectLost then
					return SR._OrigCoreConnectLost(...)
				end
			end
		end
		if InterfaceCore.HandleGameserverConnectFailed and not InterfaceCore._ArtemisConnectFailedWrapped then
			InterfaceCore._ArtemisConnectFailedWrapped = true
			SR._OrigCoreConnectFailed = InterfaceCore.HandleGameserverConnectFailed
			InterfaceCore.HandleGameserverConnectFailed = function(...)
				if SR.IsLoginUiActive() then
					if UndoLogin then pcall(UndoLogin) end
					if DoesWindowNameExist("LoginWindowLoginButton") then
						pcall(ButtonSetDisabledFlag, "LoginWindowLoginButton", false)
					end
					if SR.RetryState.active and SR.BeginOrContinueAutoRetry() then
						return
					end
					SR.CancelAllAutomatedFlows(false)
					SR.SweepLegacyLoginDialogs()
					local tidFail = (InterfaceCore.TID and InterfaceCore.TID.LABEL_CONNECTION_FAILED) or 3000016
					local bodyW = (GetStringFromTid and GetStringFromTid(tidFail)) or L""
					if bodyW == nil or bodyW == L"" then
						bodyW = "Connection failed."
					end
					SR.ShowLoginErrorModal(
						"⚠ ネットワーク・接続エラー",
						bodyW,
						"［OK］を押すと最初のID入力画面からすぐに再ログインできます。",
						function() SR.ResetToAccountStageCleanly(true) end,
						"OK （ID入力画面へ戻る）",
						"LoginWindow"
					)
					return
				end
				if SR._OrigCoreConnectFailed then
					return SR._OrigCoreConnectFailed(...)
				end
			end
		end
		if InterfaceCore.ShowPopupMessage and not InterfaceCore._ArtemisShowPopupWrapped then
			InterfaceCore._ArtemisShowPopupWrapped = true
			SR._OrigCoreShowPopupMessage = InterfaceCore.ShowPopupMessage
			InterfaceCore.ShowPopupMessage = function(titleTextTid, bodyText, focusOnClose, callback)
				if SR.IsLoginUiActive() then
					SR.SweepLegacyLoginDialogs()
					local titleVal = nil
					if titleTextTid and GetStringFromTid then
						local okT, tW = pcall(GetStringFromTid, titleTextTid)
						if okT and tW and tW ~= L"" then
							titleVal = tW
						end
					end
					SR.ShowLoginErrorModal(
						titleVal or "⚠ ネットワーク・接続エラー",
						bodyText,
						"［OK］を押すと最初のID入力画面から再試行できます。",
						function()
							if type(callback) == "function" then
								pcall(callback)
							end
						end,
						"OK （閉じる）",
						focusOnClose or "LoginWindow"
					)
					return
				end
				if SR._OrigCoreShowPopupMessage then
					return SR._OrigCoreShowPopupMessage(titleTextTid, bodyText, focusOnClose, callback)
				end
			end
		end
		if InterfaceCore.HandleIdleWarning and not InterfaceCore._ArtemisIdleWarnWrapped then
			InterfaceCore._ArtemisIdleWarnWrapped = true
			SR._OrigCoreIdleWarn = InterfaceCore.HandleIdleWarning
			InterfaceCore.HandleIdleWarning = function(...)
				if SR.IsLoginUiActive() then
					SR.SweepLegacyLoginDialogs()
					SR.ShowLoginErrorModal(
						"⚠ アイドルタイムアウト予告",
						"一定時間操作がない状態が続いています。このまま放置すると約1分後にサーバーとの接続が切断されます。",
						"［OK］を押して操作を続けてください。",
						nil,
						"OK （閉じる）",
						nil
					)
					return
				end
				if SR._OrigCoreIdleWarn then
					return SR._OrigCoreIdleWarn(...)
				end
			end
		end
		if InterfaceCore.ShutdownLoginInterface and not InterfaceCore._ArtemisShutdownLoginWrapped then
			InterfaceCore._ArtemisShutdownLoginWrapped = true
			local origShutdownLogin = InterfaceCore.ShutdownLoginInterface
			InterfaceCore.ShutdownLoginInterface = function(...)
				SR.RestoreCoreHooks()
				return origShutdownLogin(...)
			end
		end
	end

	-- Replace legacy UO_Login_StandardDialog error popup with opaque Artemis SmartReloginErrorModal
	if Login.ShowErrorMessage and not Login._ArtemisShowErrorWrapped then
		Login._ArtemisShowErrorWrapped = true
		Login.ShowErrorMessage = function(bodyText, focusOnClose, callback)
			local isBadCreds = (focusOnClose == "Password")
			SR.ResetToAccountStageCleanly(not isBadCreds)
			local titleStr = isBadCreds and "⚠ ログイン認証エラー" or "⚠ ネットワーク・接続エラー"
			local subStr   = isBadCreds
				and "アカウントIDまたはパスワードをご確認の上、もう一度ログインしてください。"
				or "［OK］を押すと最初のID入力画面から再試行できます。"
			SR.ShowLoginErrorModal(
				titleStr,
				bodyText,
				subStr,
				function()
					if type(callback) == "function" then
						pcall(callback)
					end
					SR.ResetToAccountStageCleanly(not isBadCreds)
				end,
				"OK （ID入力画面へ戻る）",
				focusOnClose or "LoginWindow"
			)
		end
	end

	-- 11. Hook Login.HandleLoginFailed / ResetLoginStateAfterError / ConnectFailed / ConnectLost
	if Login.ResetLoginStateAfterError then
		local origResetAfterErr = Login.ResetLoginStateAfterError
		Login.ResetLoginStateAfterError = function(...)
			local res = origResetAfterErr(...)
			if not Login.StreamerMode and Login.CurLoginStage == Login.STAGE_ACCOUNTPASSWORD then
				local curId = SR.GetTypedUsername()
				if curId ~= "" then
					local _, sessPass = SR.GetSessionCredentialsForKey(curId)
					if sessPass and sessPass ~= "" and SR._UserClearedMaskedPassFor ~= curId then
						SR.ActiveMaskedAccount = curId
						SR._LastObservedPassText = Login.STREAMER_DUMMY_PASS
						SR.SetEditBoxTextSync("Password", StringToWString(Login.STREAMER_DUMMY_PASS))
						if DoesWindowNameExist("LoginWindow") then
							WindowAssignFocus("LoginWindow", true)
						end
					end
				end
				SR.RefreshAccountStageUI()
			end
			return res
		end
	end

	local origHandleLoginFailed = Login.HandleLoginFailed
	Login.HandleLoginFailed = function(...)
		local code = SystemData and SystemData.Login and SystemData.Login.statusCode
		-- If transient timeout during Auto-Retry, count as retry step instead of aborting to PW screen
		if SR.RetryState.active and (code == 254 or code == 255) then
			UndoLogin()
			ButtonSetDisabledFlag("LoginWindowLoginButton", false)
			if SR.BeginOrContinueAutoRetry() then
				return
			end
		end

		-- Never auto-delete saved disk credentials on LOGIN_FAILED!
		-- Unauthenticated typos were never written to disk in the first place
		-- (CommitAuthenticatedSession only runs after HandleUpdateShardList succeeds),
		-- whereas 2-window online collisions / rapid relogin / transient auth rejections
		-- would otherwise destroy previously authenticated passwords!
		-- Explicit deletion is exclusively via [削除] (DeleteCurrentAccountFromList).
		if code == 0 or code == 3 then
			SR.ActiveMaskedAccount = nil
			local failedId = SR.GetTypedUsername()
			if failedId ~= "" then
				SR._UserClearedMaskedPassFor = failedId
			end
		end

		SR.CancelAllAutomatedFlows(false)
		local res = origHandleLoginFailed(...)
		if not Login.StreamerMode then
			if code ~= 0 and code ~= 3 then
				local curId = SR.GetTypedUsername()
				if curId ~= "" then
					local _, sessPass = SR.GetSessionCredentialsForKey(curId)
					if sessPass and sessPass ~= "" then
						SR.ActiveMaskedAccount = curId
						SR._LastObservedPassText = Login.STREAMER_DUMMY_PASS
						SR.SetEditBoxTextSync("Password", StringToWString(Login.STREAMER_DUMMY_PASS))
					end
				end
			else
				SR._LastObservedPassText = ""
				SR.SetEditBoxTextSync("Password", L"")
			end
			SR.RefreshAccountStageUI()
		end
		return res
	end

	local origConnectFailed = Login.HandleLoginConnectFailed
	Login.HandleLoginConnectFailed = function(...)
		if SR.RetryState.active then
			UndoLogin()
			ButtonSetDisabledFlag("LoginWindowLoginButton", false)
			if SR.BeginOrContinueAutoRetry() then
				return
			end
		end
		SR.CancelAllAutomatedFlows(false)
		return origConnectFailed(...)
	end

	local origConnectLost = Login.HandleLoginConnectLost
	Login.HandleLoginConnectLost = function(...)
		if SR.RetryState.active then
			UndoLogin()
			ButtonSetDisabledFlag("LoginWindowLoginButton", false)
			if SR.BeginOrContinueAutoRetry() then
				return
			end
		end
		SR.CancelAllAutomatedFlows(false)
		return origConnectLost(...)
	end

	-- 12. Hook Back Navigation Functions
	Login.GoBackToServerSelect = function()
		SR.NavigateBackToShardSelect()
	end

	Login.GoBackToLogin = function()
		SR.NavigateBackToAccountSelect()
	end

	-- BUG-429: Re-bind "Root" and "Login" network event handlers AFTER all InterfaceCore.* and Login.* wraps are installed
	SR.RebindLoginNetworkEventHandlers()

	return true
end

----------------------------------------------------------------
-- 13. Live UOSA.exe In-Engine E2E Automated Test Runner
--     (Only activates when UserInterface/Artemis/artemis_e2e_test_cmd.txt exists)
----------------------------------------------------------------
SR.E2E_CMD_FILE    = "UserInterface/Artemis/artemis_e2e_test_cmd.txt"
SR.E2E_RES_FILE    = "UserInterface/Artemis/artemis_e2e_result.txt"
SR.E2E_RES_FILE_FB = "logs/artemis_e2e_result.txt"

function SR.WriteE2EResultLines(lines)
	for _, ln in ipairs(lines or {}) do
		SR.LogDiag("E2E", ln)
	end
	SR.WriteLinesToSingleFile("ArtemisE2EResP", SR.E2E_RES_FILE, lines)
	SR.WriteLinesToSingleFile("ArtemisE2EResF", SR.E2E_RES_FILE_FB, lines)
end

function SR.UpdateLiveE2ETest(dt)
	if not SR._E2ECheckedOnce then
		SR._E2ECheckedOnce = true
		local cmdLines = SR.ReadLinesFromSingleFile("ArtemisE2ECmd", SR.E2E_CMD_FILE)
		local isTrigger = false
		for _, ln in ipairs(cmdLines or {}) do
			if string.find(ln, "RUN_STREAMER_E2E", 1, true) then
				isTrigger = true
				break
			end
		end
		if isTrigger then
			SR.E2EState = {
				active = true,
				step   = 1,
				timer  = 0.65,
				data   = {},
			}
			SR.LogDiag("E2E", "E2E_TRIGGERED")
		end
	end

	local st = SR.E2EState
	if not st or not st.active then return false end

	st.timer = st.timer - dt
	if st.timer > 0 then return true end

	local okStep, errStep = pcall(function()
		if st.step == 1 then
			-- Step 1: Enter STAGE_ACCOUNTPASSWORD in Normal Mode ("COMBO" layout)
			if Login.CurLoginStage ~= Login.STAGE_ACCOUNTPASSWORD then
				Login.SetStage(Login.STAGE_ACCOUNTPASSWORD)
			end
			SR._LastSyncedStage = Login.STAGE_ACCOUNTPASSWORD
			Login.StreamerMode = false
			Login.ApplyStreamerAccountStageUI()

			SR._AccountsLoadedOnce = true
			SR.RegisteredAccounts = {
				{ id = "koji_main_acct01", memoW = SR.W("配信メイン枠"), password = "MainPass#2026", sortOrder = 1, updatedAt = 100 },
				{ id = "koji_bards_02",    memoW = SR.W("バード専用枠"), password = "BardSong#777",  sortOrder = 2, updatedAt = 90 },
			}
			SR.AccountsById = {
				["koji_main_acct01"] = SR.RegisteredAccounts[1],
				["koji_bards_02"]    = SR.RegisteredAccounts[2],
			}
			SR.MemorySessions["koji_main_acct01"] = { realAccount = "koji_main_acct01", password = "MainPass#2026", shardId = 16 }
			SR.MemorySessions["koji_bards_02"]    = { realAccount = "koji_bards_02",    password = "BardSong#777",  shardId = 16 }
			SR.ApplyAccountToLoginFields("koji_main_acct01", true, false)

			st.data.step1Layout   = tostring(SR._AppliedLoginLayoutMode or "")
			st.data.step1ComboVis = tostring(DoesWindowNameExist("SmartReloginComboBtn") and WindowGetShowing("SmartReloginComboBtn") or false)
			st.data.step1User     = SR.NormalizeString(SR.GetLiveEditBoxWString("Username"))

			SR.WriteE2EResultLines({
				"E2E_STATUS|STEP1_READY",
				"STEP1_LAYOUT|" .. st.data.step1Layout,
				"STEP1_COMBO_VIS|" .. st.data.step1ComboVis,
				"STEP1_USER|" .. st.data.step1User,
			})
			st.step  = 2
			st.timer = 1.60
			return
		end

		if st.step == 2 then
			-- Step 2: Open StreamerLoginConfigWindow, run 1-Click Import (Improvement 1),
			--         jump to Slot 3 via Quick Tab (Improvement 4), input Slot 3 & Save (Improvement 2)
			Login.InitEmptyStreamerTable()
			WindowSetShowing("StreamerLoginConfigWindow", true)
			Login.RefreshStreamerConfigWindowUI()

			local impCount = SR.ImportNormalAccountsToStreamerSlots()
			st.data.importedCount = tonumber(impCount) or 0

			SR.OnSelectStreamerSlotTab(3)
			SR.SetEditBoxTextSync("StreamerCfgAcctAliasFieldEdit",  SR.W("トレハン調査枠"))
			SR.SetEditBoxTextSync("StreamerCfgAcctRealIdFieldEdit", StringToWString("koji_thunt_acct03"))
			SR.SetEditBoxTextSync("StreamerCfgAcctPassFieldEdit",   StringToWString("Treasure$999"))
			SR.SetEditBoxTextSync("StreamerCfgCharSlot1FieldEdit",  SR.W("トレハン調査員"))
			SR.SetEditBoxTextSync("StreamerCfgCharSlot2FieldEdit",  SR.W("開錠メイジ"))

			-- Simulate StreamerMode=false right before Save to prove Improvement 2 auto-enables StreamerMode!
			Login.StreamerMode = false
			Login.OnStreamerCfgSave()

			-- Also open Mapping Window (StreamerLoginMappingWindow) & sync Character Select labels inside UOSA.exe
			SystemData.Login = SystemData.Login or {}
			SystemData.Login.charList = {
				[1] = { charSlot = 0, charName = "Lord Artorias" },
				[2] = { charSlot = 1, charName = "Lady Luna" },
				[3] = { charSlot = 2, charName = "Secret Crafter" },
			}
			if Login.SyncCharacterListWithStreamerData then
				Login.SyncCharacterListWithStreamerData(3, 16)
			end
			if Login.ToggleStreamerMappingWindow then
				Login.ToggleStreamerMappingWindow()
			end
			st.data.mapAcctRow3Masked = DoesWindowNameExist("StreamerMapAcctRow3") and SR.NormalizeString(LabelGetText("StreamerMapAcctRow3")) or ""
			st.data.mapCharRow1Masked = DoesWindowNameExist("StreamerMapCharRow1") and SR.NormalizeString(LabelGetText("StreamerMapCharRow1")) or ""
			if Login.CloseStreamerMappingWindow then
				Login.CloseStreamerMappingWindow()
			end

			st.data.char1DispAlias = SR.EncodeWStringUTF16Hex(Login.GetCharacterDisplayAlias(3, 16, 1))
			st.data.char2DispAlias = SR.EncodeWStringUTF16Hex(Login.GetCharacterDisplayAlias(3, 16, 2))
			st.data.char3DispAlias = SR.EncodeWStringUTF16Hex(Login.GetCharacterDisplayAlias(3, 16, 3))

			st.data.autoModeOnAfterSave = (Login.StreamerMode == true)
			st.data.cfgWinVis           = (DoesWindowNameExist("StreamerLoginConfigWindow") and WindowGetShowing("StreamerLoginConfigWindow") == true)
			st.data.slot1Id             = tostring(Login.StreamerAccounts[1] and Login.StreamerAccounts[1].realId or "")
			st.data.slot2Id             = tostring(Login.StreamerAccounts[2] and Login.StreamerAccounts[2].realId or "")
			st.data.slot3Id             = tostring(Login.StreamerAccounts[3] and Login.StreamerAccounts[3].realId or "")

			SR.WriteE2EResultLines({
				"E2E_STATUS|STEP2_READY",
				"STEP2_IMPORTED|" .. tostring(st.data.importedCount),
				"STEP2_AUTO_ON|" .. tostring(st.data.autoModeOnAfterSave),
				"STEP2_SLOTS|" .. st.data.slot1Id .. "," .. st.data.slot2Id .. "," .. st.data.slot3Id,
				"STEP2_CHAR_ALIASES|" .. st.data.char1DispAlias .. "," .. st.data.char2DispAlias .. "," .. st.data.char3DispAlias,
			})
			st.step  = 3
			st.timer = 1.60
			return
		end

		if st.step == 3 then
			-- Step 3: Close Config Window -> Verify Streamer Mode ON UI on LoginWindow,
			--         test StepActiveAccountSlot skipping empty slots 4..8, and test ResolveLoginCredentials!
			Login.CloseStreamerConfigWindow()
			Login.ApplyStreamerAccountStageUI()

			local startSlot = Login.StreamerActiveAcctSlot -- 3
			Login.StepActiveAccountSlot(1)
			local next1 = Login.StreamerActiveAcctSlot     -- 1
			Login.StepActiveAccountSlot(1)
			local next2 = Login.StreamerActiveAcctSlot     -- 2
			Login.StepActiveAccountSlot(1)
			local next3 = Login.StreamerActiveAcctSlot     -- 3 (skips 4..8!)

			st.data.cyclePath = string.format("%d->%d->%d->%d", startSlot, next1, next2, next3)
			st.data.streamerBarVis = (DoesWindowNameExist("LoginWindowStreamerAccountBar") and WindowGetShowing("LoginWindowStreamerAccountBar") == true)
			st.data.streamerLayout = tostring(SR._AppliedLoginLayoutMode or "")

			local uiUserBefore = SR.GetLiveEditBoxWString("Username")
			local uiPassBefore = SR.GetLiveEditBoxWString("Password")
			local resId, resPw = Login.ResolveLoginCredentials(uiUserBefore, uiPassBefore)
			local uiUserAfter  = SR.GetLiveEditBoxWString("Username")

			st.data.resolvedId     = SR.NormalizeString(resId)
			st.data.resolvedPw     = tostring(resPw or "")
			st.data.uiRemainsAlias = (uiUserAfter == SR.W("トレハン調査枠"))

			SR.WriteE2EResultLines({
				"E2E_STATUS|STEP3_READY",
				"STEP3_LAYOUT|" .. st.data.streamerLayout,
				"STEP3_CYCLE|" .. st.data.cyclePath,
				"STEP3_RESOLVED_ID|" .. st.data.resolvedId,
				"STEP3_UI_MASKED|" .. tostring(st.data.uiRemainsAlias),
			})
			st.step  = 4
			st.timer = 1.60
			return
		end

		if st.step == 4 then
			-- Step 4: Toggle StreamerMode OFF via Login.OnToggleStreamerMode() and verify return to COMBO layout
			SR.RegisteredAccounts = {
				{ id = "koji_main_acct01", memoW = SR.W("配信メイン枠"), password = "MainPass#2026", sortOrder = 1, updatedAt = 100 },
				{ id = "koji_bards_02",    memoW = SR.W("バード専用枠"), password = "BardSong#777",  sortOrder = 2, updatedAt = 90 },
			}
			SR.LastSelectedAccountId = "koji_main_acct01"
			Login.OnToggleStreamerMode()
			SR.ApplyAccountToLoginFields("koji_main_acct01", true, false)

			st.data.afterOffMode   = (Login.StreamerMode == false)
			st.data.afterOffLayout = tostring(SR._AppliedLoginLayoutMode or "")
			st.data.afterOffUser   = SR.NormalizeString(SR.GetLiveEditBoxWString("Username"))

			-- Run In-Engine VendorSearchManager & PartyWindow Self-Test Suites inside UOSA.exe C++ Lua VM
			local vsRes = { passed = false, checks = 0, clickedBtns = 0, overflowCount = -1, batchSteps = 0, auctionPrice = 0, bestUnitPrice = 0, failures = { "NOT_RUN" } }
			local okVsLoad, errVsLoad = pcall(function()
				if LoadResources then
					LoadResources("Data/Interface/Default", "UserInterface/Artemis", "Core/VendorSearchE2ELoader.xml")
				end
				if Artemis and Artemis.VendorSearch and Artemis.VendorSearch.RunSelfTestSuite then
					vsRes = Artemis.VendorSearch.RunSelfTestSuite()
				end
			end)
			if not okVsLoad then
				vsRes.failures = { "LOAD_ERR:" .. tostring(errVsLoad) }
			end

			local ptRes = { passed = false, checks = 0, overflowCount = -1, failures = { "NOT_RUN" } }
			local okPtLoad, errPtLoad = pcall(function()
				if LoadResources then
					LoadResources("Data/Interface/Default", "UserInterface/Artemis", "Core/PartyE2ELoader.xml")
				end
				if PartyWindow and PartyWindow.RunSelfTestSuite then
					ptRes = PartyWindow.RunSelfTestSuite()
				end
			end)
			if not okPtLoad then
				ptRes.failures = { "LOAD_ERR:" .. tostring(errPtLoad) }
			end

			local csRes = { passed = false, checks = 0, overflowCount = -1, dxvkVer = "-", gpuName = "-", luaHeapKB = 0, failures = { "NOT_RUN" } }
			local mnRes = { passed = false, checks = 0, buttons = 0, overflows = -1, failures = { "NOT_RUN" } }
			local okCsLoad, errCsLoad = pcall(function()
				if LoadResources then
					LoadResources("Data/Interface/Default", "UserInterface/Artemis", "Core/ChronoSysInfoE2ELoader.xml")
				end
				if Artemis and Artemis.SystemInfo and Artemis.SystemInfo.RunSelfTestSuite then
					csRes = Artemis.SystemInfo.RunSelfTestSuite()
				end
				if Artemis and Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.RunSelfTestSuite then
					mnRes = Artemis.MonsterNameReplacer.RunSelfTestSuite()
				end
			end)
			if not okCsLoad then
				csRes.failures = { "LOAD_ERR:" .. tostring(errCsLoad) }
				mnRes.failures = { "LOAD_ERR:" .. tostring(errCsLoad) }
			end

			local allOk = (st.data.step1Layout == "COMBO")
				and (st.data.importedCount == 2)
				and (st.data.autoModeOnAfterSave == true)
				and (st.data.slot1Id == "koji_main_acct01")
				and (st.data.slot2Id == "koji_bards_02")
				and (st.data.slot3Id == "koji_thunt_acct03")
				and (st.data.streamerLayout == "STREAMER")
				and (st.data.streamerBarVis == true)
				and (st.data.cyclePath == "3->1->2->3")
				and (st.data.resolvedId == "koji_thunt_acct03")
				and (st.data.resolvedPw == "Treasure$999")
				and (st.data.uiRemainsAlias == true)
				and (st.data.afterOffMode == true)
				and (st.data.afterOffLayout == "COMBO")
				and (st.data.afterOffUser == "koji_main_acct01")

			SR.WriteE2EResultLines({
				"E2E_ALL_PASSED|" .. (allOk and "1" or "0"),
				"STEP1_LAYOUT|" .. st.data.step1Layout,
				"STEP1_USER|" .. st.data.step1User,
				"STEP2_IMPORTED|" .. tostring(st.data.importedCount),
				"STEP2_AUTO_ON|" .. tostring(st.data.autoModeOnAfterSave),
				"STEP2_SLOTS|" .. st.data.slot1Id .. "," .. st.data.slot2Id .. "," .. st.data.slot3Id,
				"STEP2_CHAR_ALIASES|" .. tostring(st.data.char1DispAlias or "") .. "," .. tostring(st.data.char2DispAlias or "") .. "," .. tostring(st.data.char3DispAlias or ""),
				"STEP3_LAYOUT|" .. st.data.streamerLayout,
				"STEP3_BAR_VIS|" .. tostring(st.data.streamerBarVis),
				"STEP3_CYCLE|" .. st.data.cyclePath,
				"STEP3_RESOLVED_ID|" .. st.data.resolvedId,
				"STEP3_RESOLVED_PW_OK|" .. ((st.data.resolvedPw == "Treasure$999") and "1" or "0"),
				"STEP3_UI_MASKED|" .. tostring(st.data.uiRemainsAlias),
				"STEP4_OFF_LAYOUT|" .. st.data.afterOffLayout,
				"STEP4_OFF_USER|" .. st.data.afterOffUser,
				"VS_E2E_PASSED|" .. ((vsRes.passed and vsRes.overflowCount == 0 and (vsRes.untranslatedEN or 0) == 0) and "1" or "0"),
				"VS_CHECKS|" .. tostring(vsRes.checks or 0),
				"VS_BTNS|" .. tostring(vsRes.clickedBtns or 0),
				"VS_OVERFLOWS|" .. tostring(vsRes.overflowCount or 0),
				"VS_UNTRANSLATED_EN|" .. tostring(vsRes.untranslatedEN or 0),
				"VS_BATCH_STEPS|" .. tostring(vsRes.batchSteps or 0),
				"VS_AUCTION_PRICE|" .. tostring(vsRes.auctionPrice or 0),
				"VS_BEST_UNIT|" .. tostring(vsRes.bestUnitPrice or 0),
				"VS_FAILURES|" .. table.concat(vsRes.failures or {}, ";"),
				"PT_E2E_PASSED|" .. (ptRes.passed and "1" or "0"),
				"PT_CHECKS|" .. tostring(ptRes.checks or 0),
				"PT_OVERFLOWS|" .. tostring(ptRes.overflowCount or 0),
				"PT_FAILURES|" .. table.concat(ptRes.failures or {}, ";"),
				"CS_E2E_PASSED|" .. ((csRes.passed and csRes.overflowCount == 0) and "1" or "0"),
				"CS_CHECKS|" .. tostring(csRes.checks or 0),
				"CS_OVERFLOWS|" .. tostring(csRes.overflowCount or 0),
				"CS_DXVK_VER|" .. tostring(csRes.dxvkVer or "-"),
				"CS_GPU_NAME|" .. tostring(csRes.gpuName or "-"),
				"CS_LUA_HEAP_KB|" .. tostring(csRes.luaHeapKB or 0),
				"CS_FAILURES|" .. table.concat(csRes.failures or {}, ";"),
				"MN_E2E_PASSED|" .. ((mnRes.passed and mnRes.overflows == 0) and "1" or "0"),
				"MN_CHECKS|" .. tostring(mnRes.checks or 0),
				"MN_BTNS|" .. tostring(mnRes.buttons or 0),
				"MN_OVERFLOWS|" .. tostring(mnRes.overflows or 0),
				"MN_FAILURES|" .. table.concat(mnRes.failures or {}, ";"),
				"E2E_STATUS|COMPLETED",
			})
			st.active = false
			return
		end
	end)
	if not okStep then
		SR.LogDiag("E2E_ERR", tostring(errStep))
		st.active = false
	end
	return true
end

function SR.Bootstrap()
	-- NOTE: UOSA.exe MythUi::LoadResources (0x0090527F -> 0x00906C5C) executes <Scripts>
	-- across <Include> XML files in ascending 32-bit Jenkins path-hash order (0x009A448E):
	--   0x022F1C01: Modules/SmartRelogin.xml  (1st — runs BEFORE InterfaceLogin.lua & Login.lua!)
	--   0x83D00DB8: InterfaceLogin.xml        (5th — sets InterfaceLogin = {})
	--   0xCE0BBD23: Source/Login.xml          (7th — sets Login = {})
	-- Wrapping global CreateWindow intercepts CreateWindow("Login", true) inside
	-- InterfaceLogin.CreateLoginWindowSet() right AFTER all scripts & XML window defs finish
	-- and right BEFORE C++ fires Login.Initialize().
	if CreateWindow and not SR._CreateWindowWrapped then
		SR._CreateWindowWrapped = true
		SR._OrigCreateWindow = CreateWindow
		CreateWindow = function(windowName, show, ...)
			if windowName == "Login" then
				SR.InstallHooks()
			end
			local res = SR._OrigCreateWindow(windowName, show, ...)
			if windowName == "Login" then
				SR.PostCreateWindowSetSync()
			end
			return res
		end
	end

	-- Belt-and-suspenders fallback via InterfaceCore.Update (already loaded before Login UI)
	if InterfaceCore and InterfaceCore.Update and not SR._InterfaceCoreUpdateWrapped then
		SR._InterfaceCoreUpdateWrapped = true
		local origCoreUpdate = InterfaceCore.Update
		InterfaceCore.Update = function(timePassed, ...)
			if Login and Login.LoginStages and not Login._ArtemisSmartReloginHooked then
				SR.InstallHooks()
				SR.PostCreateWindowSetSync()
			end
			return origCoreUpdate(timePassed, ...)
		end
	end

	if InterfaceLogin and InterfaceLogin.CreateLoginWindowSet and not InterfaceLogin._ArtemisCreateSetHooked then
		InterfaceLogin._ArtemisCreateSetHooked = true
		local origCreateLoginWindowSet = InterfaceLogin.CreateLoginWindowSet
		InterfaceLogin.CreateLoginWindowSet = function(...)
			SR.InstallHooks()
			local res = origCreateLoginWindowSet(...)
			SR.PostCreateWindowSetSync()
			return res
		end
	end

	SR.InstallHooks()
end

SR.Bootstrap()
