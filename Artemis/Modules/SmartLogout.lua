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
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.SmartLogout = Artemis.SmartLogout or {}

local SL = Artemis.SmartLogout

SL.WindowName            = "ArtemisSmartLogoutWindow"
SL.SESSION_FILE          = "UserInterface/Artemis/artemis_session.dat"
SL.SESSION_FILE_FALLBACK = "logs/artemis_session.dat"
SL.AutoLogoutTarget      = nil
SL.IsExitingGame   = false
SL.OwnAccountKey   = ""
SL.OwnShardId      = -1
SL.OwnSession      = nil
SL._LastBarKey     = nil
SL._LastPopupSec   = nil
SL._LastPopupMode  = nil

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
function SL.ReadRawLinesFromStore(logName, primaryPath, fallbackPath)
	if not (TextLogCreate and TextLogLoadFromFile and TextLogGetNumEntries and TextLogGetEntry and TextLogDestroy) then
		return {}, false
	end

	local function tryLoad(filePath)
		if not filePath or filePath == "" then return {} end
		local out = {}
		pcall(TextLogDestroy, logName)
		pcall(TextLogCreate, logName, 256)
		pcall(TextLogSetEnabled, logName, true)
		pcall(TextLogLoadFromFile, logName, filePath)
		local okNum, count = pcall(TextLogGetNumEntries, logName)
		if okNum and type(count) == "number" and count > 0 then
			for i = 0, count - 1 do
				local okEntry, _, _, textW = pcall(TextLogGetEntry, logName, i)
				if okEntry and textW and textW ~= L"" then
					out[#out + 1] = WStringToString(textW)
				end
			end
		end
		pcall(TextLogDestroy, logName)
		return out
	end

	local lines = tryLoad(primaryPath)
	if #lines > 0 then
		return lines, false
	end
	local fbLines = tryLoad(fallbackPath)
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
		pcall(TextLogCreate, ln, 256)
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

function SL.LoadSessionStore()
	local entries = {}
	local lastMeta = { key = "", shardId = -1 }

	local rawLines, fromFallback = SL.ReadRawLinesFromStore(
		"ArtemisSessReaderIG",
		SL.SESSION_FILE,
		SL.SESSION_FILE_FALLBACK
	)

	if #rawLines > 0 then
		for _, rawLine in ipairs(rawLines) do
			local markerPos = string.find(rawLine, "ASS|", 1, true)
			if markerPos then
				local payload = string.sub(rawLine, markerPos + 4)
				payload = string.gsub(payload, "[\r\n%s]+$", "")
				local fields = {}
				for token in string.gmatch(payload, "([^|]+)") do
					table.insert(fields, token)
				end
				local recType = fields[1]
				if recType == "RESET" then
					entries = {}
					lastMeta = { key = "", shardId = -1 }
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
					end
				end
			end
		end
	end

	if fromFallback and (lastMeta.key ~= "" or next(entries) ~= nil) then
		SL.SaveSessionStore(entries, lastMeta)
	end

	return entries, lastMeta
end

function SL.SaveSessionStore(entries, lastMeta)
	local lines = { "ASS|RESET|1" }

	if lastMeta and type(lastMeta.key) == "string" and lastMeta.key ~= "" then
		lines[#lines + 1] = string.format(
			"ASS|LAST|%s|%d",
			SL.EncodePlainHex(lastMeta.key),
			tonumber(lastMeta.shardId) or -1
		)
	end

	if type(entries) == "table" then
		local keys = {}
		for k, rec in pairs(entries) do
			if type(k) == "string" and k ~= "" and type(rec) == "table" and rec.cipherHex and rec.cipherHex ~= "-" then
				table.insert(keys, k)
			end
		end
		table.sort(keys)
		for _, k in ipairs(keys) do
			local rec = entries[k]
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
	end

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

	SL.PersistOwnSessionTarget(targetMode or "CHAR_SELECT")
	SL._PendingLogoutCommitted = true

	if BuffDebuff and BuffDebuff.ClearSavedState then
		BuffDebuff.IsShuttingDown = true
		pcall(BuffDebuff.ClearSavedState)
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
		UI.SetButtonStyle(btn, "danger", "LogOut")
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
		text    = "X",
		x       = winW - 36,
		y       = 7,
		width   = 24,
		height  = 22,
		style   = "danger",
		tooltip = "ウィンドウを閉じます（予約中の待機は継続します）",
		onClick = function()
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
		text    = "キャラクター変更（同シャード）",
		x       = 16,
		y       = 70,
		width   = winW - 32,
		height  = 36,
		style   = "primary",
		tooltip = "同じシャードのキャラクター選択画面へ直接移動します",
		onClick = function()
			SL.TriggerLogout("CHAR_SELECT")
		end,
	})

	UI.CreateButton(win, win .. "BtnShardSelect", {
		text    = "シャード変更（別シャードへ）",
		x       = 16,
		y       = 114,
		width   = winW - 32,
		height  = 34,
		style   = "default",
		tooltip = "シャード（サーバー）選択画面へ直接移動します",
		onClick = function()
			SL.TriggerLogout("SHARD_SELECT")
		end,
	})

	UI.CreateButton(win, win .. "BtnAccountSelect", {
		text    = "アカウント切替（ID選択画面へ）",
		x       = 16,
		y       = 156,
		width   = winW - 32,
		height  = 34,
		style   = "default",
		tooltip = "アカウントID選択プルダウン画面へ戻ります",
		onClick = function()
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
		text      = "⚠ 戦闘直後のため、あと 120 秒間は即時ログアウトできません（今すぐ抜けると5分間ワールドに残留します）",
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

	UI.CreateButton(win, win .. "BtnAutoChar", {
		text    = "0秒になったら自動でキャラ変更（推奨）",
		x       = 16,
		y       = 136,
		width   = winW - 32,
		height  = 38,
		style   = "success",
		tooltip = "クールダウンが0秒になった瞬間に自動で同シャードのキャラ選択画面へ移動します（いつでも解除可）",
		onClick = function()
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

	UI.CreateButton(win, win .. "BtnNowShard", {
		text    = "今すぐシャード変更（別シャードは即入場可）",
		x       = 16,
		y       = 182,
		width   = winW - 32,
		height  = 34,
		style   = "primary",
		tooltip = "自宅内などキャラが5分間残留しても安全な場所から、別シャード選択画面へ今すぐ移動します",
		onClick = function()
			SL.TriggerLogout("SHARD_SELECT")
		end,
	})

	local halfW = math.floor((winW - 32 - 8) / 2)
	UI.CreateButton(win, win .. "BtnForceChar", {
		text      = "今すぐ強制（キャラ変更）",
		x         = 16,
		y         = 224,
		width     = halfW,
		height    = 32,
		fontScale = 0.78,
		style     = "danger",
		tooltip   = "5分間のワールド残留を承知の上で、今すぐキャラ選択画面へログアウトします",
		onClick   = function()
			SL.TriggerLogout("CHAR_SELECT")
		end,
	})

	UI.CreateButton(win, win .. "BtnForceAcct", {
		text      = "今すぐ強制（ID切替）",
		x         = 16 + halfW + 8,
		y         = 224,
		width     = halfW,
		height    = 32,
		fontScale = 0.78,
		style     = "danger",
		tooltip   = "5分間のワールド残留を承知の上で、今すぐアカウント切替画面へログアウトします",
		onClick   = function()
			SL.TriggerLogout("ACCOUNT_SELECT")
		end,
	})

	-- Shared Cancel Button (re-anchored per mode)
	UI.CreateButton(win, win .. "BtnCancel", {
		text    = "キャンセル",
		x       = 16,
		y       = 200,
		width   = winW - 32,
		height  = 30,
		style   = "ghost",
		tooltip = "キャンセルして閉じます（自動ログアウト予約がある場合は解除します）",
		onClick = function()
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
				string.format("⚠ 戦闘直後のため、あと %d 秒間は即時ログアウトできません（今すぐ抜けると5分間ワールドに残留します）", remSec)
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
					string.format("● 自動キャラ変更を待機中（あと %d 秒 / クリックで解除）", remSec)
				)
			else
				UI.SetButtonStyle(
					win .. "BtnAutoChar",
					"success",
					"0秒になったら自動でキャラ変更（推奨）"
				)
			end
		end
	end
end

function SL.OpenDialog()
	if not SL.EnsureDialogCreated() then
		-- Safe fallback if UIBuilder is unavailable
		if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.LOG_OUT then
			BroadcastEvent(SystemData.Events.LOG_OUT)
		end
		return
	end

	local win = SL.WindowName
	if WindowGetShowing(win) then
		SL.CloseDialog(true)
		return
	end

	SL._LastPopupMode = nil
	SL._LastPopupSec  = nil
	SL.RefreshDialog()
	WindowSetShowing(win, true)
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
-- 6. Periodic Tick (0.00ms Idle When Ready & Closed)
----------------------------------------------------------------
function SL.OnTick()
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
			pcall(SL.ClearCurrentSessionOnExit)
		end
		return SL._OrigBroadcastEvent(eventId, ...)
	end
end

function SL.Initialize()
	SL.IsExitingGame = false
	SL._PendingLogoutCommitted = false
	SL.AutoLogoutTarget = nil
	SL._LastBarKey = nil

	SL.InstallExitGameHook()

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

	if Artemis.Scheduler then
		Artemis.Scheduler.Register("SmartLogoutTick", "fast", SL.OnTick)
	end

	SL.UpdateControlBarButton()
end

function SL.Shutdown()
	if Artemis.Scheduler and Artemis.Scheduler.Unregister then
		pcall(Artemis.Scheduler.Unregister, "SmartLogoutTick")
	end

	-- If logging out via macro/disconnect (not Exit Game and not already committed by TriggerLogout),
	-- keep this window's session cached on disk with nextTarget="NONE" so 2-window state stays intact.
	if not SL.IsExitingGame and not SL._PendingLogoutCommitted and SL.OwnSession then
		pcall(SL.PersistOwnSessionTarget, "NONE")
	end
end
