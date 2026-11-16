----------------------------------------------------------------
-- Artemis Cross-Account Screen Layout Templates (3-Slot Engine)
-- File: Modules/LayoutTemplates.lua
--
-- Features:
-- 1. Cross-Account Persistence ("UserInterface/Artemis/artemis_layout_templates.dat"
--    + "logs/artemis_layout_templates.dat" fallback):
--    - Allows saving up to 3 named screen layout templates on any character/account
--      and loading them with 1 click on any other character or account without restarting.
-- 2. Full Major Gadget Position, Size, Mode, Open/Lock State & Scale Synchronization:
--    - Viewport size/anchor/offset & global UILock / Snap / ClampToScreen / MouseWheelMode
--    - Optional Gump Theme preset / opacity / spotlight / border contrast
--    - ControlBar & SystemMonitor (position, layout, frameless, lock, per-gauge flags, scale%)
--    - MapWindow & SubMapWindow (open, pos, Mini/Std/Wide size, zoom, tilt, flags, scale)
--    - Normalized Character Paperdoll ("PaperdollWindow<PlayerId>": open, pos, WindowScale, AvatarScale),
--      ArtemisPropWindow, SkillsWindow, CharacterAbilities, and SkillsTrackerWindow (pos, scale, flags)
--    - Normalized Primary Backpack ("ContainerWindow_<bpId>": open, pos, SA_Grid/2D_Freeform/List mode,
--      grid cols x rows, list W x H, split view, locks, freeform scale, global bag/corpse mode)
--    - PlayerHUD ("ArtemisPlayerHUD": open, pos, scale%, frame color mode)
--    - CombatHUD ("TargetWindow", "AdvancedBuffGood/Evil", "MobileHealthBar" scale%, "OverheadText"
--      scale% / name scale% / Y-offsets, DamageWindow)
--    - PetWindow (open, pos, scale%, lock, collapse, borderColor) & MobilesOnScreen (all docks:
--      name, 25-flag filter, pos, scale%, lock, collapse, sortByDist, maxLimit, borderColor)
--    - PartyWindow & TacticalFocusHUD (dock pos/cols/scale/solo/strip/lock + focus HUD pos/scale + arrow scale)
--    - Hotbars 1..N (optional, default ON: syncs bar count, X/Y, W/H, slots, orientation, scale, lock,
--      and remaps ALL 12-slot key assignments per bar; slot icons/actions are intentionally discarded on save!)
--    - ChatWindow 1 & 2 (positions, dimensions, lock, sizeLock, autoHide, font sizes, tab assignments)
--    - Major Hub/Utility windows (SettingsWindow, ArtemisMacroWindow, ArtemisAgentWindow, ActionsWindow,
--      ArtemisHotbarPanel, ArtemisEntertainmentHub, ArtemisCompanionHUD, ArtemisAnimalLoreWindow,
--      ArtemisPetTrainingWindow — saved positions & display scales)
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.LayoutTemplates = Artemis.LayoutTemplates or {}

local LT = Artemis.LayoutTemplates

LT.NUM_SLOTS          = 3
LT.FILE_PRIMARY       = "UserInterface/Artemis/artemis_layout_templates.dat"
LT.FILE_FALLBACK      = "logs/artemis_layout_templates.dat"
LT.SyncHotbars        = true
LT.SyncTheme          = true
LT.Slots              = nil
LT.ConfirmSaveSlot    = 0
LT.ConfirmSaveExpire  = 0
LT._ApplyPassSeq      = 0

LT.DEFAULT_NAMES = {
	[1] = "テンプレート 1",
	[2] = "テンプレート 2",
	[3] = "テンプレート 3",
}

----------------------------------------------------------------
-- 1. UTF-8 / WString & Pure-ASCII Serialization Helpers
----------------------------------------------------------------
local function W(str)
	if type(str) == "wstring" then
		return str
	end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(str or ""))
	end
	return StringToWString(tostring(str or ""))
end

-- Raw UTF-8 <-> UTF-16 wstring converters without Locale.Translate (for exact keybinding tokens)
local function RawUtf8ToW(str)
	if not str then return L"" end
	if type(str) == "wstring" then return str end
	str = tostring(str)
	if str == "" then return L"" end
	if not (wstring and wstring.char) then
		return StringToWString(str)
	end
	local out = L""
	local i = 1
	local len = string.len(str)
	while i <= len do
		local b1 = string.byte(str, i)
		local cp = nil
		if b1 < 0x80 then
			cp = b1
			i = i + 1
		elseif b1 >= 0xC0 and b1 < 0xE0 and (i + 1 <= len) then
			local b2 = string.byte(str, i + 1)
			cp = (b1 - 0xC0) * 64 + (b2 - 0x80)
			i = i + 2
		elseif b1 >= 0xE0 and b1 < 0xF0 and (i + 2 <= len) then
			local b2 = string.byte(str, i + 1)
			local b3 = string.byte(str, i + 2)
			cp = (b1 - 0xE0) * 4096 + (b2 - 0x80) * 64 + (b3 - 0x80)
			i = i + 3
		elseif b1 >= 0xF0 and (i + 3 <= len) then
			i = i + 4
		else
			cp = b1
			i = i + 1
		end
		if cp and cp > 0 then
			out = out .. wstring.char(cp)
		end
	end
	return out
end

local function RawWToUtf8(val)
	if val == nil then return "" end
	if type(val) == "string" then return val end
	if Artemis and Artemis.S then
		return Artemis.S(val) or ""
	end
	if WStringToString then
		return WStringToString(val) or ""
	end
	return tostring(val)
end

local function S(val)
	if val == nil then return "" end
	if type(val) == "wstring" then
		if Artemis and Artemis.S then
			return Artemis.S(val) or ""
		end
		return WStringToString(val) or ""
	end
	return tostring(val)
end

local function NotifyUser(msg, isWarn)
	local textW = W(msg)
	if WindowUtils and WindowUtils.SendOverheadText then
		pcall(WindowUtils.SendOverheadText, textW, isWarn and 33 or 1152, true)
	end
	if PrintWStringToChatWindow and SystemData and SystemData.ChatLogFilters then
		pcall(PrintWStringToChatWindow, W("[画面テンプレ] " .. tostring(msg)), SystemData.ChatLogFilters.SYSTEM)
	end
end

local function EscapeToken(str)
	str = tostring(str or "")
	return (string.gsub(str, "([^%w%-%._~])", function(c)
		return string.format("%%%02X", string.byte(c))
	end))
end

local function UnescapeToken(str)
	str = tostring(str or "")
	return (string.gsub(str, "%%(%x%x)", function(hex)
		local n = tonumber(hex, 16)
		return n and string.char(n) or ""
	end))
end

local function SplitByPipe(line)
	local out = {}
	line = tostring(line or "")
	local startPos = 1
	local len = string.len(line)
	while true do
		local p = string.find(line, "|", startPos, true)
		if not p then
			out[#out + 1] = string.sub(line, startPos, len)
			break
		end
		out[#out + 1] = string.sub(line, startPos, p - 1)
		startPos = p + 1
	end
	return out
end

local function NowSec()
	return (Interface and tonumber(Interface.TimeSinceLogin)) or 0
end

local function FormatTimestampStr()
	if Interface and Interface.Clock and tonumber(Interface.Clock.YYYY) and tonumber(Interface.Clock.YYYY) > 2000 then
		local c = Interface.Clock
		return string.format(
			"%04d/%02d/%02d %02d:%02d",
			tonumber(c.YYYY) or 2026,
			tonumber(c.MM) or 1,
			tonumber(c.DD) or 1,
			tonumber(c.h) or 0,
			tonumber(c.m) or 0
		)
	end
	return "保存済"
end

local function BoolToStr(b)
	return (b == true) and "1" or "0"
end

local function StrToBool(v, def)
	if v == "1" or v == "true" or v == true then return true end
	if v == "0" or v == "false" or v == false then return false end
	return def == true
end

local function NumOrNil(v)
	local n = tonumber(v)
	return n
end

local function RoundInt(v, fallback)
	local n = tonumber(v)
	if not n then return fallback or 0 end
	return math.floor(n + 0.5)
end

local function FormatFloat(v, fallback)
	local n = tonumber(v)
	if not n then n = fallback or 1.0 end
	return string.format("%.4f", n)
end

----------------------------------------------------------------
-- 2. Character-Independent ID & Window Position Helpers
----------------------------------------------------------------
function LT.GetCurrentPlayerId()
	local pid = WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)
	return (pid and pid > 0) and pid or 0
end

function LT.GetCurrentBackpackId()
	if ContainerWindow and tonumber(ContainerWindow.PlayerBackpack) and tonumber(ContainerWindow.PlayerBackpack) > 0 then
		return tonumber(ContainerWindow.PlayerBackpack)
	end
	local eqPos = (EquipmentData and EquipmentData.EQPOS_BACKPACK) or 21
	if WindowData and WindowData.PlayerEquipmentSlot and WindowData.PlayerEquipmentSlot[eqPos] then
		local bid = tonumber(WindowData.PlayerEquipmentSlot[eqPos].objectId)
		if bid and bid > 0 then
			return bid
		end
	end
	return 0
end

local function GetUIScale()
	return (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
end

local function FindWindowPosIndex(alias)
	local wp = SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.WindowPositions
	if wp and wp.Names then
		for i, name in pairs(wp.Names) do
			if name == alias then
				return i, wp
			end
		end
	end
	return nil, wp
end

function LT.CaptureWindowGeometry(realWinName, fallbackScale)
	local exists  = (realWinName and realWinName ~= "" and DoesWindowNameExist(realWinName)) == true
	local showing = exists and (WindowGetShowing(realWinName) == true) or false
	local uiScale = GetUIScale()
	local hasPos  = false
	local x, y, w, h = 0, 0, 0, 0
	local sc = 0

	if exists then
		local dw, dh = WindowGetDimensions(realWinName)
		w = RoundInt(dw, 0)
		h = RoundInt(dh, 0)
		if WindowGetScale then
			local liveSc = tonumber(WindowGetScale(realWinName))
			if liveSc and liveSc > 0 then
				sc = liveSc
			end
		end
	end

	-- 1. Live screen position when window exists & is visible (or placed)
	if exists and showing and WindowGetScreenPosition then
		local sx, sy = WindowGetScreenPosition(realWinName)
		if sx ~= nil and sy ~= nil then
			x = RoundInt((tonumber(sx) or 0) / uiScale, 0)
			y = RoundInt((tonumber(sy) or 0) / uiScale, 0)
			hasPos = true
		end
	end

	-- 2. Saved ArtemisPosV3_<win>_X / Y
	if not hasPos and realWinName and realWinName ~= "" and Interface and Interface.LoadNumber then
		local ax = Interface.LoadNumber("ArtemisPosV3_" .. realWinName .. "_X", nil)
		local ay = Interface.LoadNumber("ArtemisPosV3_" .. realWinName .. "_Y", nil)
		if ax ~= nil and ay ~= nil then
			x = RoundInt(ax, 0)
			y = RoundInt(ay, 0)
			hasPos = true
		end
	end

	-- 3. Native SystemData.Settings.Interface.WindowPositions
	if realWinName and realWinName ~= "" then
		local idx, wp = FindWindowPosIndex(realWinName)
		if idx and wp then
			if not hasPos and wp.WindowPosX and wp.WindowPosY and wp.WindowPosX[idx] ~= nil and wp.WindowPosY[idx] ~= nil then
				x = RoundInt(wp.WindowPosX[idx], 0)
				y = RoundInt(wp.WindowPosY[idx], 0)
				hasPos = true
			end
			if (w <= 0 or h <= 0) and wp.WindowWidth and wp.WindowHeight then
				local ww = tonumber(wp.WindowWidth[idx]) or 0
				local wh = tonumber(wp.WindowHeight[idx]) or 0
				if ww > 0 and wh > 0 then
					w, h = RoundInt(ww, 0), RoundInt(wh, 0)
				end
			end
		end
	end

	if sc <= 0 then
		if realWinName and realWinName ~= "" and Interface and Interface.LoadNumber then
			sc = tonumber(Interface.LoadNumber(realWinName .. "SC", nil)) or 0
		end
	end
	if sc <= 0 then
		sc = tonumber(fallbackScale) or 1.0
	end

	return {
		x      = x,
		y      = y,
		w      = w,
		h      = h,
		scale  = sc,
		open   = showing,
		hasPos = hasPos,
	}
end

function LT.WriteWindowGeometry(realWinName, rec, opts)
	if not realWinName or realWinName == "" or not rec then return end
	opts = opts or {}
	local x = RoundInt(rec.x, 0)
	local y = RoundInt(rec.y, 0)
	local w = RoundInt(rec.w, 0)
	local h = RoundInt(rec.h, 0)
	local sc = tonumber(rec.scale) or 1.0

	if rec.hasPos then
		-- Write into ArtemisPosV3_ for Artemis.UI windows
		if opts.saveArtemisPos ~= false and Interface and Interface.SaveNumber then
			pcall(Interface.SaveNumber, "ArtemisPosV3_" .. realWinName .. "_X", x)
			pcall(Interface.SaveNumber, "ArtemisPosV3_" .. realWinName .. "_Y", y)
		end

		-- Write into C++ SystemData.Settings.Interface.WindowPositions for WindowUtils windows
		if opts.saveNativePos ~= false then
			local idx, wp = FindWindowPosIndex(realWinName)
			if wp and wp.Names and wp.WindowPosX and wp.WindowPosY then
				if idx == nil then
					idx = #wp.Names + 1
					wp.Names[idx] = realWinName
				end
				wp.WindowPosX[idx] = x
				wp.WindowPosY[idx] = y
				if opts.saveSize == true and w > 0 and h > 0 and wp.WindowWidth and wp.WindowHeight then
					wp.WindowWidth[idx]  = w
					wp.WindowHeight[idx] = h
				elseif wp.WindowWidth and wp.WindowHeight and wp.WindowWidth[idx] == nil then
					wp.WindowWidth[idx]  = 0
					wp.WindowHeight[idx] = 0
				end
			end
		end
	end

	if opts.saveScaleKey and sc > 0 and Interface and Interface.SaveNumber then
		pcall(Interface.SaveNumber, realWinName .. "SC", sc)
	end

	if DoesWindowNameExist(realWinName) then
		if opts.applySize == true and w > 0 and h > 0 then
			WindowSetDimensions(realWinName, w, h)
		end
		if opts.applyScale == true and sc > 0 then
			if Artemis.UI and Artemis.UI.Windows and Artemis.UI.Windows[realWinName] and Artemis.UI.SetWindowScale then
				Artemis.UI.SetWindowScale(realWinName, sc, true)
			else
				WindowSetScale(realWinName, sc)
			end
			if WindowUtils and WindowUtils.SaveScale then
				pcall(WindowUtils.SaveScale, realWinName)
			end
		end
		if rec.hasPos and opts.applyAnchor ~= false then
			WindowClearAnchors(realWinName)
			WindowAddAnchor(realWinName, "topleft", "Root", "topleft", x, y)
		end
		if opts.applyOpen == true then
			WindowSetShowing(realWinName, rec.open == true)
		end
	end
end

----------------------------------------------------------------
-- 3. Cross-Account TextLog File Store I/O
----------------------------------------------------------------
function LT.MakeEmptySlot(slotIdx)
	return {
		index   = slotIdx,
		hasData = false,
		name    = LT.DEFAULT_NAMES[slotIdx] or ("テンプレート " .. tostring(slotIdx)),
		summary = "未保存（『現在配置で更新』で現在の画面配置・倍率を記憶）",
		savedAt = "",
		kv      = {},
		wins    = {},
		mos     = {},
		hotbars = {},
	}
end

function LT.ReadStoreLines()
	if not (TextLogCreate and TextLogLoadFromFile and TextLogGetNumEntries and TextLogGetEntry and TextLogDestroy) then
		return {}
	end
	local logName = "ArtemisLayoutTplReader"
	local function tryLoad(filePath)
		if not filePath or filePath == "" then return {} end
		local out = {}
		pcall(TextLogDestroy, logName)
		pcall(TextLogCreate, logName, 4096)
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

	local primary = tryLoad(LT.FILE_PRIMARY)
	if #primary > 0 then
		return primary
	end
	return tryLoad(LT.FILE_FALLBACK)
end

function LT.WriteStoreLines(lines)
	if not (TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry and TextLogDestroy) then
		return false
	end
	local function writeOne(suffix, filePath)
		if not filePath or filePath == "" then return end
		local ln = "ArtemisLayoutTplWriter" .. suffix
		pcall(TextLogDestroy, ln)
		pcall(TextLogCreate, ln, 4096)
		if TextLogSetShowTimestamp then pcall(TextLogSetShowTimestamp, ln, false) end
		if TextLogSetShowLogName then pcall(TextLogSetShowLogName, ln, false) end
		if TextLogSetShowFilterName then pcall(TextLogSetShowFilterName, ln, false) end
		pcall(TextLogSetEnabled, ln, true)
		pcall(TextLogClear, ln)
		pcall(TextLogSetIncrementalSaving, ln, true, filePath)
		for i = 1, #lines do
			pcall(TextLogAddEntry, ln, 1, StringToWString(lines[i]))
		end
		pcall(TextLogDestroy, ln)
	end

	writeOne("P", LT.FILE_PRIMARY)
	writeOne("F", LT.FILE_FALLBACK)
	return true
end

function LT.LoadAll(forceReload)
	if LT.Slots ~= nil and not forceReload then
		return LT.Slots
	end

	local slots = {}
	for s = 1, LT.NUM_SLOTS do
		slots[s] = LT.MakeEmptySlot(s)
	end

	local rawLines = LT.ReadStoreLines()
	for i = 1, #rawLines do
		local raw = rawLines[i]
		local pos = string.find(raw, "ALT1|", 1, true)
		if pos then
			local payload = string.gsub(string.sub(raw, pos + 5), "[\r\n%s]+$", "")
			local f = SplitByPipe(payload)
			local kind = f[1]
			if kind == "RESET" then
				for s = 1, LT.NUM_SLOTS do
					slots[s] = LT.MakeEmptySlot(s)
				end
			elseif kind == "PREF" then
				local pk, pv = f[2], f[3]
				if pk == "SyncHotbars" then
					LT.SyncHotbars = StrToBool(pv, true)
				elseif pk == "SyncTheme" then
					LT.SyncTheme = StrToBool(pv, true)
				end
			elseif kind == "SLOT" then
				local sIdx = tonumber(f[2]) or 0
				local sub  = f[3]
				local slot = slots[sIdx]
				if slot then
					if sub == "META" then
						slot.hasData = StrToBool(f[4], false)
						local nm = UnescapeToken(f[5] or "")
						if nm ~= "" then slot.name = nm end
						local sm = UnescapeToken(f[6] or "")
						if sm ~= "" then slot.summary = sm end
						slot.savedAt = UnescapeToken(f[7] or "")
					elseif sub == "KV" then
						local k = f[4] or ""
						if k ~= "" then
							slot.kv[k] = UnescapeToken(f[5] or "")
						end
					elseif sub == "WIN" then
						local wk = f[4] or ""
						if wk ~= "" then
							slot.wins[wk] = {
								x      = tonumber(f[5]) or 0,
								y      = tonumber(f[6]) or 0,
								w      = tonumber(f[7]) or 0,
								h      = tonumber(f[8]) or 0,
								scale  = tonumber(f[9]) or 1.0,
								open   = StrToBool(f[10], false),
								hasPos = StrToBool(f[11], true),
							}
						end
					elseif sub == "MOS" then
						local mIdx = tonumber(f[4]) or 0
						if mIdx > 0 then
							slot.mos[mIdx] = {
								id            = tonumber(f[5]) or mIdx,
								name          = UnescapeToken(f[6] or "移動ターゲット"),
								noto          = tostring(f[7] or "1111111110000110011011100"),
								locked        = StrToBool(f[8], false),
								collapsed     = StrToBool(f[9], false),
								sortByDist    = StrToBool(f[10], false),
								maxLimit      = tonumber(f[11]) or 10,
								showFollowers = StrToBool(f[12], false),
								enabled       = StrToBool(f[13], true),
								x             = tonumber(f[14]) or 20,
								y             = tonumber(f[15]) or 320,
								scalePct      = tonumber(f[16]) or 100,
								borderColor   = tonumber(f[17]) or 1,
							}
						end
					elseif sub == "HB" then
						local hIdx = tonumber(f[4]) or 0
						if hIdx > 0 then
							local prevHb = slot.hotbars[hIdx]
							slot.hotbars[hIdx] = {
								origId         = tonumber(f[5]) or hIdx,
								x              = tonumber(f[6]) or 40,
								y              = tonumber(f[7]) or 900,
								w              = tonumber(f[8]) or 548,
								h              = tonumber(f[9]) or 44,
								slots          = tonumber(f[10]) or 12,
								isVertical     = StrToBool(f[11], false),
								scale          = tonumber(f[12]) or 1.0,
								locked         = StrToBool(f[13], false),
								lockWithHandle = StrToBool(f[14], false),
								isBlockbar     = StrToBool(f[15], false),
								closed         = StrToBool(f[16], false),
								keys           = (prevHb and prevHb.keys) or {},
								keyDisps       = (prevHb and prevHb.keyDisps) or {},
							}
						end
					elseif sub == "HBK" then
						local hIdx    = tonumber(f[4]) or 0
						local slotNum = tonumber(f[5]) or 0
						local keyStr  = UnescapeToken(f[6] or "")
						local dispStr = UnescapeToken(f[7] or "")
						if hIdx > 0 and slotNum >= 1 and slotNum <= 12 and keyStr ~= "" then
							if not slot.hotbars[hIdx] then
								slot.hotbars[hIdx] = {
									origId = hIdx, x = 40, y = 900, w = 548, h = 44,
									slots = 12, isVertical = false, scale = 1.0,
									locked = false, lockWithHandle = false, isBlockbar = false, closed = false,
									keys = {}, keyDisps = {},
								}
							end
							slot.hotbars[hIdx].keys     = slot.hotbars[hIdx].keys or {}
							slot.hotbars[hIdx].keyDisps = slot.hotbars[hIdx].keyDisps or {}
							slot.hotbars[hIdx].keys[slotNum]     = keyStr
							slot.hotbars[hIdx].keyDisps[slotNum] = (dispStr ~= "") and dispStr or keyStr
						end
					end
				end
			end
		end
	end

	LT.Slots = slots
	return LT.Slots
end

function LT.SaveAll()
	local slots = LT.LoadAll(false)
	local lines = {
		"ALT1|RESET",
		"ALT1|PREF|SyncHotbars|" .. BoolToStr(LT.SyncHotbars ~= false),
		"ALT1|PREF|SyncTheme|" .. BoolToStr(LT.SyncTheme ~= false),
	}

	for sIdx = 1, LT.NUM_SLOTS do
		local slot = slots[sIdx] or LT.MakeEmptySlot(sIdx)
		lines[#lines + 1] = string.format(
			"ALT1|SLOT|%d|META|%s|%s|%s|%s",
			sIdx,
			BoolToStr(slot.hasData),
			EscapeToken(slot.name or LT.DEFAULT_NAMES[sIdx]),
			EscapeToken(slot.summary or ""),
			EscapeToken(slot.savedAt or "")
		)

		if slot.hasData then
			local kvKeys = {}
			for k, _ in pairs(slot.kv or {}) do
				kvKeys[#kvKeys + 1] = k
			end
			table.sort(kvKeys)
			for _, k in ipairs(kvKeys) do
				lines[#lines + 1] = string.format(
					"ALT1|SLOT|%d|KV|%s|%s",
					sIdx,
					k,
					EscapeToken(tostring(slot.kv[k] or ""))
				)
			end

			local winKeys = {}
			for wk, _ in pairs(slot.wins or {}) do
				winKeys[#winKeys + 1] = wk
			end
			table.sort(winKeys)
			for _, wk in ipairs(winKeys) do
				local w = slot.wins[wk]
				lines[#lines + 1] = string.format(
					"ALT1|SLOT|%d|WIN|%s|%d|%d|%d|%d|%s|%s|%s",
					sIdx,
					wk,
					RoundInt(w.x, 0),
					RoundInt(w.y, 0),
					RoundInt(w.w, 0),
					RoundInt(w.h, 0),
					FormatFloat(w.scale, 1.0),
					BoolToStr(w.open),
					BoolToStr(w.hasPos ~= false)
				)
			end

			for mIdx = 1, #(slot.mos or {}) do
				local d = slot.mos[mIdx]
				if d then
					lines[#lines + 1] = string.format(
						"ALT1|SLOT|%d|MOS|%d|%d|%s|%s|%s|%s|%s|%d|%s|%s|%d|%d|%d|%d",
						sIdx,
						mIdx,
						RoundInt(d.id, mIdx),
						EscapeToken(d.name or "移動ターゲット"),
						tostring(d.noto or "1111111110000110011011100"),
						BoolToStr(d.locked),
						BoolToStr(d.collapsed),
						BoolToStr(d.sortByDist),
						RoundInt(d.maxLimit, 10),
						BoolToStr(d.showFollowers),
						BoolToStr(d.enabled ~= false),
						RoundInt(d.x, 20),
						RoundInt(d.y, 320),
						RoundInt(d.scalePct, 100),
						RoundInt(d.borderColor, 1)
					)
				end
			end

			for hIdx = 1, #(slot.hotbars or {}) do
				local hb = slot.hotbars[hIdx]
				if hb then
					lines[#lines + 1] = string.format(
						"ALT1|SLOT|%d|HB|%d|%d|%d|%d|%d|%d|%d|%s|%s|%s|%s|%s|%s",
						sIdx,
						hIdx,
						RoundInt(hb.origId, hIdx),
						RoundInt(hb.x, 40),
						RoundInt(hb.y, 900),
						RoundInt(hb.w, 548),
						RoundInt(hb.h, 44),
						RoundInt(hb.slots, 12),
						BoolToStr(hb.isVertical),
						FormatFloat(hb.scale, 1.0),
						BoolToStr(hb.locked),
						BoolToStr(hb.lockWithHandle),
						BoolToStr(hb.isBlockbar),
						BoolToStr(hb.closed)
					)
					if type(hb.keys) == "table" then
						for bSlot = 1, 12 do
							local kStr = hb.keys[bSlot]
							if kStr and kStr ~= "" then
								local dStr = (type(hb.keyDisps) == "table" and hb.keyDisps[bSlot] and hb.keyDisps[bSlot] ~= "")
									and hb.keyDisps[bSlot]
									or kStr
								lines[#lines + 1] = string.format(
									"ALT1|SLOT|%d|HBK|%d|%d|%s|%s",
									sIdx,
									hIdx,
									bSlot,
									EscapeToken(kStr),
									EscapeToken(dStr)
								)
							end
						end
					end
				end
			end
		end
	end

	return LT.WriteStoreLines(lines)
end

function LT.GetSlot(slotIdx)
	local slots = LT.LoadAll(false)
	return slots[tonumber(slotIdx) or 1] or LT.MakeEmptySlot(tonumber(slotIdx) or 1)
end

function LT.SetSyncHotbars(flag)
	LT.LoadAll(false)
	LT.SyncHotbars = (flag == true)
	LT.SaveAll()
end

function LT.SetSyncTheme(flag)
	LT.LoadAll(false)
	LT.SyncTheme = (flag == true)
	LT.SaveAll()
end

function LT.IsSaveConfirmArmed(slotIdx)
	if LT.ConfirmSaveSlot ~= slotIdx then
		return false
	end
	if LT.ConfirmSaveExpire > 0 and NowSec() > LT.ConfirmSaveExpire then
		LT.ConfirmSaveSlot = 0
		return false
	end
	return true
end

function LT.PromptRenameSlot(slotIdx, onDone)
	slotIdx = tonumber(slotIdx) or 1
	local slot = LT.GetSlot(slotIdx)
	if not RenameWindow or not RenameWindow.Create then
		NotifyUser("名前変更ダイアログを利用できません。", true)
		return
	end
	RenameWindow.Create({
		title        = W(string.format("テンプレート %d の名前変更", slotIdx)),
		subtitle     = W("用途が分かりやすい名前を入力してください（例: 1920戦闘用 / 生産用 / 2アカ窓用）:"),
		text         = W(slot.name or LT.DEFAULT_NAMES[slotIdx]),
		maxChars     = 24,
		id           = slotIdx,
		callfunction = function(_, enteredW)
			local clean = string.gsub(S(enteredW), "^%s*(.-)%s*$", "%1")
			if clean == "" then
				clean = LT.DEFAULT_NAMES[slotIdx]
			end
			LT.LoadAll(true)
			local target = LT.GetSlot(slotIdx)
			target.name = clean
			LT.SaveAll()
			NotifyUser(string.format("スロット %d の名前を『%s』に変更しました。", slotIdx, clean), false)
			if type(onDone) == "function" then
				pcall(onDone)
			end
		end,
	})
end

----------------------------------------------------------------
-- 4. Snapshot Current Screen Layout & Scales into Slot 1..3
----------------------------------------------------------------
function LT.CaptureSnapshotIntoSlot(slot)
	local kv      = {}
	local wins    = {}
	local mosList = {}
	local hbList  = {}

	-- Flush live positions first (temporarily allowing position save even if UILock is ON)
	local prevAllow = Artemis._AllowPositionSaveDuringLock
	Artemis._AllowPositionSaveDuringLock = true
	if Artemis.ControlBar and Artemis.ControlBar.SnapshotAllWindowPositions then
		pcall(Artemis.ControlBar.SnapshotAllWindowPositions)
	end
	if ChatWindow and ChatWindow.SaveSettings then
		pcall(ChatWindow.SaveSettings)
	end
	Artemis._AllowPositionSaveDuringLock = prevAllow

	-- 1. Viewport & Global Lock / Snap / Clamp / Wheel
	local Bar = Artemis.ControlBar
	local res = (SystemData and SystemData.Settings and SystemData.Settings.Resolution) or {}
	local sw  = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 1920
	local sh  = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 1080
	kv.ScreenResW        = tostring(sw)
	kv.ScreenResH        = tostring(sh)
	kv.ViewportPresetId  = tostring((Bar and Bar.CurrentPresetId) or "full")
	kv.ViewportAnchorId  = tostring((Bar and Bar.CurrentAnchorId) or "topleft")
	kv.TopBarOffset      = BoolToStr(Bar and Bar.TopBarOffsetEnabled)
	kv.ShowViewportGuide = BoolToStr(Bar and Bar.ShowViewportGuide)
	kv.ViewportEnabled   = BoolToStr(res.viewportEnabled ~= false)
	kv.ViewportSizeX     = FormatFloat(res.viewportSize and res.viewportSize.x, 1.0)
	kv.ViewportSizeY     = FormatFloat(res.viewportSize and res.viewportSize.y, 1.0)
	kv.ViewportPosX      = FormatFloat(res.viewportPos and res.viewportPos.x, 0.0)
	kv.ViewportPosY      = FormatFloat(res.viewportPos and res.viewportPos.y, 0.0)
	kv.UILock            = BoolToStr(Artemis.UILock == true)
	kv.SnapEnabled       = BoolToStr((Interface and Interface.EnableSnapping) ~= false)
	kv.ClampToScreen     = BoolToStr(Artemis.ClampToScreen ~= false)
	if Artemis.SettingsMenu and Artemis.SettingsMenu.GetMouseWheelMode then
		kv.MouseWheelMode = tostring(Artemis.SettingsMenu.GetMouseWheelMode() or "lock")
	end

	-- 2. Theme Settings
	local TM = Artemis.Theme
	if TM then
		kv.ThemePresetId       = tostring(TM.CurrentPresetId or "blue")
		kv.ThemeBgOpacity      = FormatFloat(TM.BgOpacity, 0.92)
		kv.ThemeSpotlight      = BoolToStr(TM.SpotlightEnabled ~= false)
		kv.ThemeBorderContrast = FormatFloat(TM.BorderContrast, 1.0)
	end

	-- 3. ControlBar & SystemMonitor
	wins.ControlBar = LT.CaptureWindowGeometry("ArtemisControlBar", 1.0)
	local Mon = Artemis.SystemMonitor
	if Mon then
		local monScalePct = (Mon.GetSavedScalePct and Mon.GetSavedScalePct()) or 95
		local monOpPct    = (Mon.GetSavedOpacityPct and Mon.GetSavedOpacityPct())
		if monOpPct == nil then monOpPct = -1 end
		wins.SystemMonitor = LT.CaptureWindowGeometry(Mon.WindowName or "ArtemisSystemMonitor", monScalePct / 100.0)
		kv.SysMon_ScalePct   = tostring(RoundInt(monScalePct, 95))
		kv.SysMon_OpacityPct = tostring(RoundInt(monOpPct, -1))
		kv.SysMon_Visible    = BoolToStr(DoesWindowNameExist(Mon.WindowName or "ArtemisSystemMonitor") and WindowGetShowing(Mon.WindowName or "ArtemisSystemMonitor"))
		kv.SysMon_Layout     = tostring((Mon.LoadStr and Mon.LoadStr(Mon.LAYOUT_KEY, "horiz")) or "horiz")
		kv.SysMon_Frameless  = BoolToStr(Mon.LoadBool and Mon.LoadBool(Mon.FRAMELESS_KEY, false))
		kv.SysMon_PosLocked  = BoolToStr(Mon.LoadBool and Mon.LoadBool(Mon.POS_LOCK_KEY, false))
		if type(Mon.Gauges) == "table" then
			for _, g in ipairs(Mon.Gauges) do
				if g and g.id then
					local gEn = (Mon.IsGaugeEnabled and Mon.IsGaugeEnabled(g.id))
					if gEn == nil then gEn = (g.defaultEnabled == true) end
					kv["SysMon_G_" .. tostring(g.id)] = BoolToStr(gEn)
				end
			end
		end
	end

	-- 4. MapWindow & SubMapWindow
	if MapWindow then
		wins.MapWindow = LT.CaptureWindowGeometry("MapWindow", 1.0)
		kv.Map_SizeMode       = tostring(MapWindow.SizeMode or (Artemis.DataStore and Artemis.DataStore.LoadString and Artemis.DataStore.LoadString("Map_SizeMode", "Std")) or "Std")
		kv.Map_Tilt           = BoolToStr(MapWindow.Tilt == true)
		kv.Map_CenterOnPlayer = BoolToStr(MapWindow.CenterOnPlayer ~= false)
		kv.Map_ClickThrough   = BoolToStr(MapWindow.ClickThrough == true)
		kv.Map_AutoWarShrink  = BoolToStr(MapWindow.AutoWarShrink == true)
		kv.Map_ShowPinLabels  = BoolToStr(MapWindow.ShowPinLabels ~= false)
		if MapWindow.ZoomLevel ~= nil then
			kv.Map_ZoomLevel = tostring(tonumber(MapWindow.ZoomLevel) or 0)
		end
		wins.SubMapWindow = LT.CaptureWindowGeometry("ArtemisSubMapWindow", 1.0)
		kv.SubMap_Mode    = tostring(MapWindow.SubMapMode or (Artemis.DataStore and Artemis.DataStore.LoadString and Artemis.DataStore.LoadString("SubMap_Mode", "world")) or "world")
	end

	-- 5. Paperdoll, Status Prop, Skills, SkillsTracker & CharacterAbilities
	local pid = LT.GetCurrentPlayerId()
	local pdWin = (pid > 0) and ("PaperdollWindow" .. tostring(pid)) or ""
	local pdScale = (PaperdollWindow and PaperdollWindow.GetWindowScale and PaperdollWindow.GetWindowScale()) or 1.0
	local pdAvScale = (PaperdollWindow and PaperdollWindow.GetAvatarScale and PaperdollWindow.GetAvatarScale()) or 0.75
	wins.CHAR_PD       = LT.CaptureWindowGeometry(pdWin, pdScale)
	if (not wins.CHAR_PD.hasPos) and Artemis.DataStore and Artemis.DataStore.LoadNumber then
		local sx = Artemis.DataStore.LoadNumber("Artemis_PaperdollPosX", -9999)
		local sy = Artemis.DataStore.LoadNumber("Artemis_PaperdollPosY", -9999)
		if sx >= 0 and sy >= 0 then
			wins.CHAR_PD.x      = RoundInt(sx, 0)
			wins.CHAR_PD.y      = RoundInt(sy, 0)
			wins.CHAR_PD.hasPos = true
			if wins.CHAR_PD.w <= 0 then wins.CHAR_PD.w = 336 end
			if wins.CHAR_PD.h <= 0 then wins.CHAR_PD.h = 500 end
		end
	end
	kv.PD_WindowScale  = FormatFloat(pdScale, 1.0)
	kv.PD_AvatarScale  = FormatFloat(pdAvScale, 0.75)

	wins.ArtemisPropWindow   = LT.CaptureWindowGeometry("ArtemisPropWindow", 1.0)
	wins.ArtemisSkillsWindow = LT.CaptureWindowGeometry("ArtemisSkillsWindow", 1.0)
	wins.SkillsWindow        = LT.CaptureWindowGeometry("SkillsWindow", 1.0)
	wins.CharacterAbilities  = LT.CaptureWindowGeometry("CharacterAbilities", 1.0)
	wins.SkillsTracker       = LT.CaptureWindowGeometry("SkillsTrackerWindow", 1.0)
	if SkillsTracker then
		kv.ST_ShowAll   = BoolToStr(SkillsTracker.ShowAllMySkills == true)
		kv.ST_PosLocked = BoolToStr(Interface and Interface.LoadBoolean and Interface.LoadBoolean("SkillsTracker_PosLocked", false))
		kv.ST_Frameless = BoolToStr(Interface and Interface.LoadBoolean and Interface.LoadBoolean("SkillsTracker_Frameless", false))
	end

	-- 6. Primary Character Backpack & Container Defaults
	local bpId    = LT.GetCurrentBackpackId()
	local bpWin   = (bpId > 0) and ("ContainerWindow_" .. tostring(bpId)) or ""
	local bpScale = (bpId > 0 and ContainerWindow and ContainerWindow.GetContainerScale and ContainerWindow.GetContainerScale(bpId)) or 1.0
	wins.CHAR_BP  = LT.CaptureWindowGeometry(bpWin, bpScale)
	if (not wins.CHAR_BP.hasPos) and bpId > 0 and Artemis.DataStore and Artemis.DataStore.LoadNumber then
		local bx = Artemis.DataStore.LoadNumber("Artemis_BagPosV2X_" .. tostring(bpId), -9999)
		local by = Artemis.DataStore.LoadNumber("Artemis_BagPosV2Y_" .. tostring(bpId), -9999)
		if bx >= 0 and by >= 0 then
			wins.CHAR_BP.x      = RoundInt(bx, 0)
			wins.CHAR_BP.y      = RoundInt(by, 0)
			wins.CHAR_BP.hasPos = true
		end
	end
	if Artemis.DataStore and Artemis.DataStore.LoadNumber then
		kv.Cnt_DefScale    = FormatFloat(Artemis.DataStore.LoadNumber("Artemis_DefaultBagScale", 1.0), 1.0)
		kv.Cnt_CorpseBaseX = tostring(RoundInt(Artemis.DataStore.LoadNumber("Artemis_CorpseBasePosX", 140), 140))
		kv.Cnt_CorpseBaseY = tostring(RoundInt(Artemis.DataStore.LoadNumber("Artemis_CorpseBasePosY", 120), 120))
	end
	if ContainerWindow then
		local bpMode = (bpId > 0 and ContainerWindow.HybridModes and ContainerWindow.HybridModes[bpId])
			or (bpId > 0 and Artemis.DataStore and Artemis.DataStore.LoadString and Artemis.DataStore.LoadString("Artemis_BagMode_" .. tostring(bpId), ""))
			or (ContainerWindow.GetDefaultMode and ContainerWindow.GetDefaultMode(false))
			or "SA_Grid"
		if bpMode == "" then
			bpMode = (ContainerWindow.GetDefaultMode and ContainerWindow.GetDefaultMode(false)) or "SA_Grid"
		end
		kv.BP_Mode      = tostring(bpMode)
		kv.Cnt_DefMode  = tostring((ContainerWindow.GetDefaultMode and ContainerWindow.GetDefaultMode(false)) or "SA_Grid")
		kv.Cnt_CrpMode  = tostring((ContainerWindow.GetDefaultMode and ContainerWindow.GetDefaultMode(true)) or "SA_Grid")
		if bpId > 0 then
			if ContainerWindow.GetSavedGridDimensions then
				local gc, gr = ContainerWindow.GetSavedGridDimensions(bpId)
				if gc and gr then
					kv.BP_GridCols = tostring(RoundInt(gc, 5))
					kv.BP_GridRows = tostring(RoundInt(gr, 5))
				end
			end
			if ContainerWindow.GetSavedListDimensions then
				local lw, lh = ContainerWindow.GetSavedListDimensions(bpId)
				if lw and lh then
					kv.BP_ListW = tostring(RoundInt(lw, 300))
					kv.BP_ListH = tostring(RoundInt(lh, 360))
				end
			end
			if ContainerWindow.IsSplitEnabled then
				kv.BP_SplitEnabled = BoolToStr(ContainerWindow.IsSplitEnabled(bpId))
			end
			if ContainerWindow.GetSplitTopRows then
				kv.BP_SplitTopRows = tostring(RoundInt(ContainerWindow.GetSplitTopRows(bpId), 2))
			end
			local szL = (ContainerWindow.SizeLocks and ContainerWindow.SizeLocks[bpId] ~= nil)
				and (ContainerWindow.SizeLocks[bpId] == true)
				or (Artemis.DataStore and Artemis.DataStore.LoadBoolean and Artemis.DataStore.LoadBoolean("Artemis_BagSizeLock_" .. tostring(bpId), false) == true)
			local psL = (ContainerWindow.PosLocks and ContainerWindow.PosLocks[bpId] ~= nil)
				and (ContainerWindow.PosLocks[bpId] == true)
				or (Artemis.DataStore and Artemis.DataStore.LoadBoolean and Artemis.DataStore.LoadBoolean("Artemis_BagPosLock_" .. tostring(bpId), false) == true)
			local arL = (ContainerWindow.ArtLocks and ContainerWindow.ArtLocks[bpId] ~= nil)
				and (ContainerWindow.ArtLocks[bpId] == true)
				or (Artemis.DataStore and Artemis.DataStore.LoadBoolean and Artemis.DataStore.LoadBoolean("Artemis_BagArtLock_" .. tostring(bpId), false) == true)
			kv.BP_SizeLock = BoolToStr(szL)
			kv.BP_PosLock  = BoolToStr(psL)
			kv.BP_ArtLock  = BoolToStr(arL)
		end
	end

	-- 7. PlayerHUD ("ArtemisPlayerHUD")
	local PHUD = Artemis.PlayerHUD
	local phudPct = (PHUD and PHUD.GetSavedScalePct and PHUD.GetSavedScalePct()) or 100
	wins.PlayerHUD        = LT.CaptureWindowGeometry("ArtemisPlayerHUD", phudPct / 100.0)
	kv.PlayerHUD_ScalePct = tostring(RoundInt(phudPct, 100))
	kv.PlayerHUD_FrameCol = tostring((PHUD and PHUD.GetFrameColorMode and PHUD.GetFrameColorMode()) or "both")

	-- 8. CombatHUD, TargetWindow, AdvancedBuff, MobileHealthBar & OverheadText
	local CH = Artemis.CombatHUD
	local tgtPct = (CH and CH.GetSetting and tonumber(CH.GetSetting("TargetHUDScalePct"))) or 100
	wins.TargetWindow     = LT.CaptureWindowGeometry("TargetWindow", tgtPct / 100.0)
	kv.ShowTargetHUD      = BoolToStr((CH and CH.GetSetting and CH.GetSetting("ShowTargetHUD")) ~= false)
	kv.TargetHUDScalePct  = tostring(RoundInt(tgtPct, 100))
	kv.TargetLocked       = BoolToStr(CH and CH.GetSetting and CH.GetSetting("TargetLocked") == true)
	kv.TargetFrameMode    = tostring((CH and CH.GetSetting and CH.GetSetting("TargetFrameMode")) or "notoriety")
	kv.ShowTargetButtons  = BoolToStr((CH and CH.GetSetting and CH.GetSetting("ShowTargetButtons")) ~= false)
	kv.ShowBuffBar        = BoolToStr((CH and CH.GetSetting and CH.GetSetting("ShowBuffBar")) ~= false)

	local goodWin = (AdvancedBuff and AdvancedBuff.WindowNameGood) or "AdvancedBuffGood"
	local evilWin = (AdvancedBuff and AdvancedBuff.WindowNameEvil) or "AdvancedBuffEvil"
	wins.BuffGood = LT.CaptureWindowGeometry(goodWin, 1.0)
	wins.BuffEvil = LT.CaptureWindowGeometry(evilWin, 1.0)
	if AdvancedBuff then
		kv.Buff_GoodLocked = BoolToStr(AdvancedBuff.GoodLocked == true)
		kv.Buff_EvilLocked = BoolToStr(AdvancedBuff.EvilLocked == true)
		kv.Buff_GoodDir    = tostring(tonumber(AdvancedBuff.GoodDirection) or 2)
		kv.Buff_EvilDir    = tostring(tonumber(AdvancedBuff.EvilDirection) or 1)
	end

	local mhbPct = (MobileHealthBar and MobileHealthBar.GetScalePct and MobileHealthBar.GetScalePct())
		or (CH and CH.GetSetting and tonumber(CH.GetSetting("MobileBarScalePct")))
		or 100
	kv.MobileBarScalePct = tostring(RoundInt(mhbPct, 100))

	if OverheadText then
		kv.Overhead_ScalePct     = tostring(RoundInt(OverheadText.GetScalePct and OverheadText.GetScalePct(), 100))
		kv.Overhead_NameScalePct = tostring(RoundInt(OverheadText.GetNameScalePct and OverheadText.GetNameScalePct(), 100))
		kv.Overhead_NameOffY     = tostring(RoundInt(OverheadText.GetNameOffsetY and OverheadText.GetNameOffsetY(), 0))
		kv.Overhead_BarOffSelf   = tostring(RoundInt(OverheadText.GetBarOffsetY and OverheadText.GetBarOffsetY("self"), 0))
		kv.Overhead_BarOffPlayer = tostring(RoundInt(OverheadText.GetBarOffsetY and OverheadText.GetBarOffsetY("player"), 0))
		kv.Overhead_BarOffNpc    = tostring(RoundInt(OverheadText.GetBarOffsetY and OverheadText.GetBarOffsetY("npc"), 0))
	end
	if DamageWindow then
		kv.ShowDamageNumbers = BoolToStr(DamageWindow.Enabled ~= false)
	end

	-- 9. PetWindow & MobilesOnScreen Docks
	if PetWindow then
		local petScale = tonumber(PetWindow.ScalePct) or 100
		wins.PetWindow     = LT.CaptureWindowGeometry("PetWindow", petScale / 100.0)
		kv.ShowPetWindow   = BoolToStr((PetWindow.IsShowing and PetWindow.IsShowing()) or ((CH and CH.GetSetting and CH.GetSetting("ShowPetWindow")) ~= false))
		kv.Pet_ScalePct    = tostring(RoundInt(petScale, 100))
		kv.Pet_PosX        = tostring(RoundInt(PetWindow.PosX or wins.PetWindow.x, 20))
		kv.Pet_PosY        = tostring(RoundInt(PetWindow.PosY or wins.PetWindow.y, 180))
		kv.Pet_Locked      = BoolToStr(PetWindow.Locked == true)
		kv.Pet_Collapsed   = BoolToStr(PetWindow.Collapsed == true)
		kv.Pet_BorderColor = tostring(RoundInt(PetWindow.BorderColor, 1))
	end

	kv.ShowMobilesOnScreen = BoolToStr((CH and CH.GetSetting and CH.GetSetting("ShowMobilesOnScreen")) ~= false)
	if MobilesOnScreen and type(MobilesOnScreen.Docks) == "table" then
		for i = 1, #MobilesOnScreen.Docks do
			local d = MobilesOnScreen.Docks[i]
			if d then
				local dWin = "MoSDock_" .. tostring(d.id)
				local dg   = LT.CaptureWindowGeometry(dWin, (tonumber(d.scalePct) or 100) / 100.0)
				mosList[#mosList + 1] = {
					id            = tonumber(d.id) or i,
					name          = tostring(d.name or "移動ターゲット"),
					noto          = tostring(d.noto or "1111111110000110011011100"),
					locked        = (d.locked == true),
					collapsed     = (d.collapsed == true),
					sortByDist    = (d.sortByDist == true),
					maxLimit      = tonumber(d.maxLimit) or 10,
					showFollowers = (d.showFollowers == true),
					enabled       = (d.enabled ~= false),
					x             = dg.hasPos and dg.x or (tonumber(d.x) or 20),
					y             = dg.hasPos and dg.y or (tonumber(d.y) or 320),
					scalePct      = tonumber(d.scalePct) or 100,
					borderColor   = tonumber(d.borderColor) or 1,
				}
			end
		end
	end

	-- 10. PartyWindow & TacticalFocusHUD
	if PartySync and type(PartySync.Config) == "table" then
		local pc = PartySync.Config
		local pdGeom = LT.CaptureWindowGeometry("ArtemisPartyDock", tonumber(pc.DockScale) or 1.0)
		local fhGeom = LT.CaptureWindowGeometry("ArtemisPartyFocusHUD", tonumber(pc.FocusHUDScale) or 1.0)
		kv.Party_DockVisible   = BoolToStr(pc.DockVisible ~= false)
		kv.Party_ShowSoloDock  = BoolToStr(pc.ShowSoloDock == true)
		kv.Party_DockLocked    = BoolToStr(pc.DockLocked == true)
		kv.Party_DockCollapsed = BoolToStr(pc.DockCollapsed == true)
		kv.Party_DockColumns   = tostring(RoundInt(pc.DockColumns, 1))
		kv.Party_DockScale     = FormatFloat(pc.DockScale, 1.0)
		kv.Party_BorderCol     = tostring(RoundInt(pc.DockBorderColorIdx, 1))
		kv.Party_DockX         = tostring(RoundInt(pdGeom.hasPos and pdGeom.x or pc.DockX, 24))
		kv.Party_DockY         = tostring(RoundInt(pdGeom.hasPos and pdGeom.y or pc.DockY, 140))
		kv.Party_LowerStrip    = tostring(pc.LowerStripMode or "buffs")
		kv.Party_ShowFocusHUD  = BoolToStr(pc.ShowFocusHUD ~= false)
		kv.Party_FocusLocked   = BoolToStr(pc.FocusHUDLocked == true)
		kv.Party_FocusScale    = FormatFloat(pc.FocusHUDScale, 1.0)
		kv.Party_FocusX        = tostring(RoundInt(fhGeom.hasPos and fhGeom.x or pc.FocusHUDX, 420))
		kv.Party_FocusY        = tostring(RoundInt(fhGeom.hasPos and fhGeom.y or pc.FocusHUDY, 64))
		kv.Party_ArrowScale    = FormatFloat(pc.ArrowScale, 1.0)
		kv.Party_RingRadius    = tostring(RoundInt(pc.RingRadiusPx, 68))
	end

	-- 11. Hotbar 1..N Shapes, Positions, Locks, Scales & Key Assignments (Slot icons intentionally discarded)
	local totalBoundKeys = 0
	kv.HB_HasKeyMap = "1"
	local HM = Artemis.HotbarManager
	if HM and HM.GetHotbarIds then
		local ids = HM.GetHotbarIds()
		for _, id in ipairs(ids) do
			local barName = "Hotbar" .. tostring(id)
			local w, h, slots, isVert = 548, 44, 12, false
			if Hotbar and Hotbar.ResolveSavedDimensions then
				w, h, slots, isVert = Hotbar.ResolveSavedDimensions(id)
			end
			if DoesWindowNameExist(barName) then
				local dw, dh = WindowGetDimensions(barName)
				if dw and dh and dw >= 20 and dh >= 20 and Hotbar and Hotbar.NormalizeDimensions then
					w, h, slots, isVert = Hotbar.NormalizeDimensions(id, dw, dh)
				end
			end
			local hx, hy = nil, nil
			if Interface and Interface.LoadNumber then
				hx = Interface.LoadNumber(barName .. "_ArtemisPosX", nil)
				hy = Interface.LoadNumber(barName .. "_ArtemisPosY", nil)
			end
			if (hx == nil or hy == nil) and DoesWindowNameExist(barName) and WindowGetScreenPosition then
				local sx, sy = WindowGetScreenPosition(barName)
				local uiScale = GetUIScale()
				hx = RoundInt((tonumber(sx) or 40) / uiScale, 40)
				hy = RoundInt((tonumber(sy) or 900) / uiScale, 900)
			end
			local sc = (DoesWindowNameExist(barName) and WindowGetScale and tonumber(WindowGetScale(barName)))
				or (Interface and Interface.LoadNumber and tonumber(Interface.LoadNumber(barName .. "SC", nil)))
				or 1.0
			local locked = (SystemData and SystemData.Hotbar and SystemData.Hotbar[id] and SystemData.Hotbar[id].Locked) == true
			local lockH  = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(barName .. "LockWithHandle", false)) == true
			local isBlk  = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(barName .. "_IsBlockbar", false)) == true
			local closed = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(barName .. "Closed", false)) == true

			local keys     = {}
			local keyDisps = {}
			local hbData   = SystemData and SystemData.Hotbar and SystemData.Hotbar[id]
			local hbBackup = HotbarSystem and HotbarSystem.BindingsBackup and HotbarSystem.BindingsBackup[id]
			for bSlot = 1, 12 do
				local rawKeyW = (hbData and hbData.Bindings and hbData.Bindings[bSlot])
					or (hbBackup and hbBackup[bSlot])
					or nil
				local rawDispW = (hbData and hbData.BindingDisplayStrings and hbData.BindingDisplayStrings[bSlot]) or nil
				local kStr = (rawKeyW ~= nil) and RawWToUtf8(rawKeyW) or ""
				local dStr = (rawDispW ~= nil) and RawWToUtf8(rawDispW) or ""
				if kStr ~= "" then
					keys[bSlot]     = kStr
					keyDisps[bSlot] = (dStr ~= "") and dStr or kStr
					totalBoundKeys  = totalBoundKeys + 1
				end
			end

			hbList[#hbList + 1] = {
				origId         = id,
				x              = RoundInt(hx, 40),
				y              = RoundInt(hy, 900),
				w              = RoundInt(w, 548),
				h              = RoundInt(h, 44),
				slots          = RoundInt(slots, 12),
				isVertical     = (isVert == true),
				scale          = sc,
				locked         = locked,
				lockWithHandle = lockH,
				isBlockbar     = isBlk,
				closed         = closed,
				keys           = keys,
				keyDisps       = keyDisps,
			}
		end
	end

	-- 12. ChatWindow 1 & 2 Settings
	if Interface and Interface.LoadNumber and Interface.LoadBoolean then
		kv.Chat_Locked      = BoolToStr(Interface.LoadBoolean("ArtemisChat_Locked", false))
		kv.Chat_SizeLocked  = BoolToStr(Interface.LoadBoolean("ArtemisChat_SizeLocked", false))
		kv.Chat_AutoHide    = BoolToStr(Interface.LoadBoolean("ArtemisChat_AutoHide", false))
		kv.Chat_DefaultFont = tostring(RoundInt(Interface.LoadNumber("ArtemisChat_DefaultFont", 2), 2))
		local tabCnt = RoundInt(Interface.LoadNumber("ArtemisChat_TabCount", 0), 0)
		kv.Chat_TabCount = tostring(tabCnt)
		for wIdx = 1, 2 do
			local pfx = "ArtemisChat_Wnd" .. tostring(wIdx) .. "_"
			local cx = Interface.LoadNumber(pfx .. "X", nil)
			local cy = Interface.LoadNumber(pfx .. "Y", nil)
			local cw = Interface.LoadNumber(pfx .. "W", nil)
			local ch = Interface.LoadNumber(pfx .. "H", nil)
			if cx ~= nil then kv["Chat_W" .. wIdx .. "_X"] = tostring(RoundInt(cx, 0)) end
			if cy ~= nil then kv["Chat_W" .. wIdx .. "_Y"] = tostring(RoundInt(cy, 0)) end
			if cw ~= nil then kv["Chat_W" .. wIdx .. "_W"] = tostring(RoundInt(cw, 420)) end
			if ch ~= nil then kv["Chat_W" .. wIdx .. "_H"] = tostring(RoundInt(ch, 220)) end
		end
		for t = 1, math.min(12, math.max(tabCnt, 6)) do
			local tf = Interface.LoadNumber("ArtemisChat_Tab" .. t .. "_Font", nil)
			local tw = Interface.LoadNumber("ArtemisChat_Tab" .. t .. "_Wnd", nil)
			if tf ~= nil then kv["Chat_T" .. t .. "_F"] = tostring(RoundInt(tf, 2)) end
			if tw ~= nil then kv["Chat_T" .. t .. "_W"] = tostring(RoundInt(tw, 1)) end
		end
	end

	-- 13. Hub & Utility Windows (Positions + Display Scales)
	local smScale = (Artemis.SettingsMenu and Artemis.SettingsMenu.GetMenuScale and Artemis.SettingsMenu.GetMenuScale()) or 1.0
	local msScale = (Artemis.MacroStudio and Artemis.MacroStudio.GetWindowScale and Artemis.MacroStudio.GetWindowScale()) or 1.0
	local agScale = (Artemis.Agents and Artemis.Agents.GetWindowScale and Artemis.Agents.GetWindowScale()) or 1.0
	local acScale = (ActionsWindow and tonumber(ActionsWindow.WindowScale)) or 0.85
	local alScale = (Artemis.AnimalLore and Artemis.AnimalLore.GetWindowScale and Artemis.AnimalLore.GetWindowScale()) or 1.0

	kv.Hub_SettingsScale = FormatFloat(smScale, 1.0)
	kv.Hub_MacroScale    = FormatFloat(msScale, 1.0)
	kv.Hub_AgentScale    = FormatFloat(agScale, 1.0)
	kv.Hub_ActionsScale  = FormatFloat(acScale, 0.85)
	kv.Hub_LoreScale     = FormatFloat(alScale, 1.0)

	wins.SettingsWindow          = LT.CaptureWindowGeometry("SettingsWindow", smScale)
	wins.ArtemisMacroWindow      = LT.CaptureWindowGeometry("ArtemisMacroWindow", msScale)
	wins.ArtemisAgentWindow      = LT.CaptureWindowGeometry("ArtemisAgentWindow", agScale)
	wins.ActionsWindow           = LT.CaptureWindowGeometry("ActionsWindow", acScale)
	wins.ArtemisHotbarPanel      = LT.CaptureWindowGeometry("ArtemisHotbarPanel", 1.0)
	wins.ArtemisEntertainmentHub = LT.CaptureWindowGeometry("ArtemisEntertainmentHub", 1.0)
	wins.ArtemisCompanionHUD     = LT.CaptureWindowGeometry("ArtemisCompanionHUD", 1.0)
	wins.ArtemisAnimalLoreWindow = LT.CaptureWindowGeometry("ArtemisAnimalLoreWindow", alScale)
	wins.ArtemisPetTrainingWindow = LT.CaptureWindowGeometry("ArtemisPetTrainingWindow", alScale)

	slot.hasData = true
	slot.kv      = kv
	slot.wins    = wins
	slot.mos     = mosList
	slot.hotbars = hbList
	slot.savedAt = FormatTimestampStr()

	local vpDisp = (kv.ViewportPresetId == "full") and "全画面" or kv.ViewportPresetId
	slot.summary = string.format(
		"保存済｜%s / PD%d%% / バー%d本(キー%d)",
		vpDisp,
		RoundInt((tonumber(kv.PD_WindowScale) or 1.0) * 100, 100),
		#hbList,
		totalBoundKeys
	)
end

function LT.SaveTemplate(slotIdx, bypassConfirm)
	slotIdx = tonumber(slotIdx) or 1
	if slotIdx < 1 or slotIdx > LT.NUM_SLOTS then return false end

	LT.LoadAll(true)
	local slot = LT.GetSlot(slotIdx)

	-- 2-step confirmation if the slot already contains a saved template
	if slot.hasData and not bypassConfirm and not LT.IsSaveConfirmArmed(slotIdx) then
		LT.ConfirmSaveSlot   = slotIdx
		LT.ConfirmSaveExpire = NowSec() + 8.0
		NotifyUser(
			string.format("『%s』を上書き更新します。もう一度［もう一度で保存］を押すと現在の画面配置・倍率・ホットバーのキー割当を保存します。", slot.name),
			true
		)
		return false
	end

	LT.ConfirmSaveSlot   = 0
	LT.ConfirmSaveExpire = 0
	LT.CaptureSnapshotIntoSlot(slot)
	LT.SaveAll()

	NotifyUser(
		string.format("『%s』に現在の全ガジェット配置・倍率・ホットバーキー割当を保存しました！（アイコン除外・全アカウント共有）", slot.name),
		false
	)
	return true
end

----------------------------------------------------------------
-- 5. Live Restoration of Slot 1..3 onto Any Character / Account
----------------------------------------------------------------
function LT.RemapHotbarKeybindings(slotHotbars, curIds)
	if type(slotHotbars) ~= "table" or type(curIds) ~= "table" then return 0 end

	-- 1. Build lookup set of all key tokens saved in the template
	local usedKeysLower = {}
	for k = 1, #slotHotbars do
		local hb = slotHotbars[k]
		if hb and type(hb.keys) == "table" then
			for bSlot = 1, 12 do
				local kStr = hb.keys[bSlot]
				if type(kStr) == "string" and kStr ~= "" then
					usedKeysLower[string.lower(kStr)] = true
				end
			end
		end
	end

	-- 2. Clear ALL existing Hotbar key assignments across ALL hotbars on the target character
	--    (Existing slot icons/spells/items on the target character are untouched)
	local bindTypeHotbar = SystemData and SystemData.BindType and SystemData.BindType.BINDTYPE_HOTBAR
	for idx = 1, #curIds do
		local tid = curIds[idx]
		local barName = "Hotbar" .. tostring(tid)
		for bSlot = 1, 12 do
			if HotbarSystem and HotbarSystem.UnbindKey and bindTypeHotbar ~= nil then
				pcall(HotbarSystem.UnbindKey, tid, bSlot, bindTypeHotbar)
			end
			if SystemData and SystemData.Hotbar and SystemData.Hotbar[tid] then
				if type(SystemData.Hotbar[tid].Bindings) == "table" then
					SystemData.Hotbar[tid].Bindings[bSlot] = L""
				end
				if type(SystemData.Hotbar[tid].BindingDisplayStrings) == "table" then
					SystemData.Hotbar[tid].BindingDisplayStrings[bSlot] = L""
				end
			end
			if HotbarSystem and HotbarSystem.BindingsBackup and type(HotbarSystem.BindingsBackup[tid]) == "table" then
				HotbarSystem.BindingsBackup[tid][bSlot] = L""
			end
			if HotbarUpdateBinding then
				pcall(HotbarUpdateBinding, tid, bSlot, L"")
			end
			if HotbarSystem and HotbarSystem.UpdateBinding then
				pcall(HotbarSystem.UpdateBinding, barName .. "Button" .. tostring(bSlot), L"", L"")
			end
		end
	end

	-- 3. Clear conflicting System/MMO keybindings (e.g. default W/A/S/D on brand-new characters)
	if next(usedKeysLower) ~= nil then
		if SystemData and SystemData.Settings and type(SystemData.Settings.Keybindings) == "table" then
			for actionName, boundW in pairs(SystemData.Settings.Keybindings) do
				if type(actionName) == "string" and boundW ~= nil then
					local bStr = RawWToUtf8(boundW)
					if bStr ~= "" and usedKeysLower[string.lower(bStr)] then
						SystemData.Settings.Keybindings[actionName] = L""
					end
				end
			end
		end
		if SettingsWindow and type(SettingsWindow.Keybindings) == "table" then
			for i = 1, #SettingsWindow.Keybindings do
				local entry = SettingsWindow.Keybindings[i]
				if type(entry) == "table" and type(entry.type) == "string" then
					local curW = entry.newValue or (SystemData and SystemData.Settings and SystemData.Settings.Keybindings and SystemData.Settings.Keybindings[entry.type])
					local bStr = curW and RawWToUtf8(curW) or ""
					if bStr ~= "" and usedKeysLower[string.lower(bStr)] then
						entry.newValue = L""
						if SystemData and SystemData.Settings and SystemData.Settings.Keybindings then
							SystemData.Settings.Keybindings[entry.type] = L""
						end
					end
				end
			end
		end

		-- 4. Clear conflicting Macro keybindings
		local macroBarId = (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
		local bindTypeMacro = SystemData and SystemData.BindType and SystemData.BindType.BINDTYPE_MACRO
		if MacroSystemGetNumMacros and UserActionMacroGetBinding and UserActionMacroUpdateBinding then
			local okCnt, rawCnt = pcall(MacroSystemGetNumMacros)
			local numMacros = (okCnt and tonumber(rawCnt)) or 0
			for mIdx = 1, numMacros do
				local okB, mKeyW = pcall(UserActionMacroGetBinding, macroBarId, mIdx)
				if okB and mKeyW ~= nil then
					local mKeyStr = RawWToUtf8(mKeyW)
					if mKeyStr ~= "" and usedKeysLower[string.lower(mKeyStr)] then
						if HotbarSystem and HotbarSystem.UnbindKey and bindTypeMacro ~= nil then
							pcall(HotbarSystem.UnbindKey, macroBarId, mIdx, bindTypeMacro)
						else
							pcall(UserActionMacroUpdateBinding, macroBarId, mIdx, L"")
						end
					end
				end
			end
		end
	end

	-- 5. Remap all saved Hotbar slot key assignments onto target Hotbars 1..N
	local remappedCount = 0
	local maxBars = math.min(#slotHotbars, #curIds)
	for k = 1, maxBars do
		local hb  = slotHotbars[k]
		local tid = curIds[k]
		local barName = "Hotbar" .. tostring(tid)
		if hb and type(hb.keys) == "table" then
			for bSlot = 1, 12 do
				local keyStr = hb.keys[bSlot]
				if type(keyStr) == "string" and keyStr ~= "" then
					local dispStr = (type(hb.keyDisps) == "table" and type(hb.keyDisps[bSlot]) == "string" and hb.keyDisps[bSlot] ~= "")
						and hb.keyDisps[bSlot]
						or keyStr
					local keyW   = RawUtf8ToW(keyStr)
					local shortW = RawUtf8ToW(dispStr)
					if HotbarSystem and HotbarSystem.BindKey and bindTypeHotbar ~= nil then
						pcall(HotbarSystem.BindKey, tid, bSlot, bindTypeHotbar, keyW, shortW)
					else
						if SystemData and SystemData.Hotbar and SystemData.Hotbar[tid] then
							if type(SystemData.Hotbar[tid].Bindings) == "table" then
								SystemData.Hotbar[tid].Bindings[bSlot] = keyW
							end
							if type(SystemData.Hotbar[tid].BindingDisplayStrings) == "table" then
								SystemData.Hotbar[tid].BindingDisplayStrings[bSlot] = shortW
							end
						end
						if HotbarUpdateBinding then
							pcall(HotbarUpdateBinding, tid, bSlot, keyW)
						end
						if HotbarSystem and HotbarSystem.UpdateBinding then
							pcall(HotbarSystem.UpdateBinding, barName .. "Button" .. tostring(bSlot), shortW, keyW)
						end
					end
					remappedCount = remappedCount + 1
				end
			end
		end
	end

	if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.KEYBINDINGS_UPDATED then
		pcall(BroadcastEvent, SystemData.Events.KEYBINDINGS_UPDATED)
	end
	return remappedCount
end

function LT.ReapplyAsyncCharWindows(slot)
	if not slot or type(slot.wins) ~= "table" then return end
	local kv   = slot.kv or {}
	local wins = slot.wins

	local prevAllow = Artemis._AllowPositionSaveDuringLock
	Artemis._AllowPositionSaveDuringLock = true

	-- Re-verify Paperdoll position & scale after async server gump creation
	local pid = LT.GetCurrentPlayerId()
	if pid > 0 and wins.CHAR_PD then
		local pdWin = "PaperdollWindow" .. tostring(pid)
		local pdScale = tonumber(kv.PD_WindowScale) or tonumber(wins.CHAR_PD.scale) or 1.0
		if wins.CHAR_PD.hasPos and Artemis.DataStore and Artemis.DataStore.SaveNumber then
			Artemis.DataStore.SaveNumber("Artemis_PaperdollPosX", RoundInt(wins.CHAR_PD.x, 0))
			Artemis.DataStore.SaveNumber("Artemis_PaperdollPosY", RoundInt(wins.CHAR_PD.y, 0))
		end
		LT.WriteWindowGeometry(pdWin, wins.CHAR_PD, { applyAnchor = false, applyScale = false })
		if wins.CHAR_PD.open and DoesWindowNameExist(pdWin) then
			WindowSetScale(pdWin, pdScale)
			if wins.CHAR_PD.hasPos then
				WindowClearAnchors(pdWin)
				WindowAddAnchor(pdWin, "topleft", "Root", "topleft", RoundInt(wins.CHAR_PD.x, 0), RoundInt(wins.CHAR_PD.y, 0))
			end
			WindowSetShowing(pdWin, true)
		end
	end

	-- Re-verify Primary Backpack position & scale after async server container creation
	local bpId = LT.GetCurrentBackpackId()
	if bpId > 0 and wins.CHAR_BP then
		local bpWin = "ContainerWindow_" .. tostring(bpId)
		local bpScale = tonumber(wins.CHAR_BP.scale) or 1.0
		if wins.CHAR_BP.hasPos and Artemis.DataStore and Artemis.DataStore.SaveNumber then
			Artemis.DataStore.SaveNumber("Artemis_BagPosV2X_" .. tostring(bpId), RoundInt(wins.CHAR_BP.x, 0))
			Artemis.DataStore.SaveNumber("Artemis_BagPosV2Y_" .. tostring(bpId), RoundInt(wins.CHAR_BP.y, 0))
		end
		if bpScale > 0 and Artemis.DataStore and Artemis.DataStore.SaveNumber then
			Artemis.DataStore.SaveNumber("Artemis_BagScale_" .. tostring(bpId), bpScale)
		end
		LT.WriteWindowGeometry(bpWin, wins.CHAR_BP, { saveSize = true, applyAnchor = false, applyScale = false })
		if wins.CHAR_BP.open and DoesWindowNameExist(bpWin) then
			if bpScale > 0 then
				WindowSetScale(bpWin, bpScale)
			end
			if ContainerWindow and ContainerWindow.ApplyLayoutForMode then
				pcall(ContainerWindow.ApplyLayoutForMode, bpId)
			end
			if wins.CHAR_BP.hasPos then
				WindowClearAnchors(bpWin)
				WindowAddAnchor(bpWin, "topleft", "Root", "topleft", RoundInt(wins.CHAR_BP.x, 0), RoundInt(wins.CHAR_BP.y, 0))
			end
			WindowSetShowing(bpWin, true)
		end
	end

	Artemis._AllowPositionSaveDuringLock = prevAllow
end

function LT.ApplyTemplate(slotIdx)
	slotIdx = tonumber(slotIdx) or 1
	LT.ConfirmSaveSlot = 0
	LT.LoadAll(true)
	local slot = LT.GetSlot(slotIdx)
	if not slot or not slot.hasData then
		NotifyUser(string.format("『%s』にはまだ配置が保存されていません。先に［現在配置で更新］を実行してください。", slot and slot.name or ("テンプレート " .. slotIdx)), true)
		return false
	end

	local kv   = slot.kv or {}
	local wins = slot.wins or {}

	-- Temporarily unlock UILock while repositioning/resizing every live window
	local prevAllow = Artemis._AllowPositionSaveDuringLock
	Artemis._AllowPositionSaveDuringLock = true
	Artemis.UILock = false

	-- 1. Snap, Clamp & MouseWheelMode
	if kv.SnapEnabled ~= nil and Interface then
		Interface.EnableSnapping = StrToBool(kv.SnapEnabled, true)
		if Interface.SaveBoolean then
			pcall(Interface.SaveBoolean, "ArtemisSnapEnabled", Interface.EnableSnapping)
		end
	end
	if kv.ClampToScreen ~= nil then
		Artemis.ClampToScreen = StrToBool(kv.ClampToScreen, true)
		if Interface and Interface.SaveBoolean then
			pcall(Interface.SaveBoolean, "ArtemisClampToScreen", Artemis.ClampToScreen)
		end
	end
	if kv.MouseWheelMode and Artemis.SettingsMenu and Artemis.SettingsMenu.SetMouseWheelMode then
		pcall(Artemis.SettingsMenu.SetMouseWheelMode, kv.MouseWheelMode, false)
	end

	-- 2. Viewport Preset / Anchor / TopOffset / Raw Viewport
	local Bar = Artemis.ControlBar
	if Bar then
		if kv.TopBarOffset ~= nil then
			Bar.TopBarOffsetEnabled = StrToBool(kv.TopBarOffset, false)
		end
		if kv.ShowViewportGuide ~= nil then
			Bar.ShowViewportGuide = StrToBool(kv.ShowViewportGuide, false)
		end
		if Bar.ApplyViewportPreset and kv.ViewportPresetId then
			pcall(Bar.ApplyViewportPreset, kv.ViewportPresetId, kv.ViewportAnchorId or "topleft", true)
		end
	end

	-- 3. Optional Gump Theme Sync
	if LT.SyncTheme ~= false and Artemis.Theme then
		local TM = Artemis.Theme
		if kv.ThemePresetId and TM.SetPreset then
			pcall(TM.SetPreset, kv.ThemePresetId)
		end
		if kv.ThemeBgOpacity and TM.SetBgOpacity then
			pcall(TM.SetBgOpacity, tonumber(kv.ThemeBgOpacity) or 0.92)
		end
		if kv.ThemeSpotlight ~= nil and TM.SetSpotlightEnabled then
			pcall(TM.SetSpotlightEnabled, StrToBool(kv.ThemeSpotlight, true))
		end
		if kv.ThemeBorderContrast and TM.SetBorderContrast then
			pcall(TM.SetBorderContrast, tonumber(kv.ThemeBorderContrast) or 1.0)
		end
	end

	-- 4. ControlBar & SystemMonitor
	if wins.ControlBar then
		LT.WriteWindowGeometry("ArtemisControlBar", wins.ControlBar, { applyAnchor = true, applyScale = false })
	end
	local Mon = Artemis.SystemMonitor
	if Mon then
		local mWin = Mon.WindowName or "ArtemisSystemMonitor"
		if kv.SysMon_Layout and Mon.SaveStr then
			Mon.SaveStr(Mon.LAYOUT_KEY, kv.SysMon_Layout)
		end
		if kv.SysMon_Frameless ~= nil and Mon.SaveBool then
			Mon.SaveBool(Mon.FRAMELESS_KEY, StrToBool(kv.SysMon_Frameless, false))
		end
		if kv.SysMon_PosLocked ~= nil and Mon.SaveBool then
			Mon.SaveBool(Mon.POS_LOCK_KEY, StrToBool(kv.SysMon_PosLocked, false))
		end
		if kv.SysMon_OpacityPct ~= nil and Mon.SaveNum then
			local opVal = tonumber(kv.SysMon_OpacityPct)
			if opVal == nil then opVal = -1 end
			Mon.SaveNum(Mon.OPACITY_KEY, opVal)
		end
		if type(Mon.Gauges) == "table" and Mon.SaveBool then
			for _, g in ipairs(Mon.Gauges) do
				local gk = g and g.id and kv["SysMon_G_" .. tostring(g.id)]
				if gk ~= nil then
					Mon.SaveBool("ArtemisSysMon_Gauge_" .. tostring(g.id), StrToBool(gk, g.defaultEnabled == true))
				end
			end
		end
		if wins.SystemMonitor then
			LT.WriteWindowGeometry(mWin, wins.SystemMonitor, { applyAnchor = true })
		end
		if kv.SysMon_ScalePct and Mon.ApplyScale then
			pcall(Mon.ApplyScale, tonumber(kv.SysMon_ScalePct) or 95)
		end
		if Mon.RebuildClusterLayout then
			pcall(Mon.RebuildClusterLayout)
		end
		if kv.SysMon_Visible ~= nil and Mon.SetVisible then
			pcall(Mon.SetVisible, StrToBool(kv.SysMon_Visible, true))
		end
		if Mon.UpdateNow then
			pcall(Mon.UpdateNow, true)
		end
	end

	-- 5. MapWindow & SubMapWindow
	if MapWindow then
		if kv.Map_Tilt ~= nil then
			MapWindow.Tilt = StrToBool(kv.Map_Tilt, false)
			if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
				Artemis.DataStore.SaveBoolean("Map_Tilt", MapWindow.Tilt)
			end
		end
		if kv.Map_CenterOnPlayer ~= nil then
			MapWindow.CenterOnPlayer = StrToBool(kv.Map_CenterOnPlayer, true)
			if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
				Artemis.DataStore.SaveBoolean("Map_CenterOnPlayer", MapWindow.CenterOnPlayer)
			end
		end
		if kv.Map_ClickThrough ~= nil then
			MapWindow.ClickThrough = StrToBool(kv.Map_ClickThrough, false)
			if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
				Artemis.DataStore.SaveBoolean("Map_ClickThrough", MapWindow.ClickThrough)
			end
		end
		if kv.Map_AutoWarShrink ~= nil then
			MapWindow.AutoWarShrink = StrToBool(kv.Map_AutoWarShrink, false)
			if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
				Artemis.DataStore.SaveBoolean("Map_AutoWarShrink", MapWindow.AutoWarShrink)
			end
		end
		if kv.Map_ShowPinLabels ~= nil then
			MapWindow.ShowPinLabels = StrToBool(kv.Map_ShowPinLabels, true)
			if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
				Artemis.DataStore.SaveBoolean("Map_ShowPinLabels", MapWindow.ShowPinLabels)
			end
		end
		if kv.Map_ZoomLevel ~= nil then
			MapWindow.ZoomLevel = tonumber(kv.Map_ZoomLevel) or MapWindow.ZoomLevel
		end
		if wins.MapWindow then
			LT.WriteWindowGeometry("MapWindow", wins.MapWindow, { saveSize = true, applySize = true, applyScale = true, saveScaleKey = true })
			if kv.Map_SizeMode and MapWindow.SetSizeMode then
				pcall(MapWindow.SetSizeMode, kv.Map_SizeMode, true)
			end
			if wins.MapWindow.w > 80 and wins.MapWindow.h > 80 and DoesWindowNameExist("MapWindow") then
				WindowSetDimensions("MapWindow", wins.MapWindow.w, wins.MapWindow.h)
			end
			if wins.MapWindow.hasPos and DoesWindowNameExist("MapWindow") then
				WindowClearAnchors("MapWindow")
				WindowAddAnchor("MapWindow", "topleft", "Root", "topleft", wins.MapWindow.x, wins.MapWindow.y)
			end
			if wins.MapWindow.open then
				if MapWindow.ActivateMap then pcall(MapWindow.ActivateMap) end
			else
				if MapWindow.CloseMap then pcall(MapWindow.CloseMap) end
			end
			if MapWindow.ApplyWindowChromeAndLayout then pcall(MapWindow.ApplyWindowChromeAndLayout) end
			if MapWindow.UpdateMap then pcall(MapWindow.UpdateMap, true) end
		end
		if wins.SubMapWindow then
			if kv.SubMap_Mode then
				MapWindow.SubMapMode = kv.SubMap_Mode
				if Artemis.DataStore and Artemis.DataStore.SaveString then
					Artemis.DataStore.SaveString("SubMap_Mode", kv.SubMap_Mode)
				end
			end
			if wins.SubMapWindow.open and MapWindow.CreateSubMapWindow then
				pcall(MapWindow.CreateSubMapWindow)
			end
			LT.WriteWindowGeometry("ArtemisSubMapWindow", wins.SubMapWindow, {
				saveSize   = true,
				applySize  = true,
				applyScale = true,
				applyOpen  = true,
			})
		end
	end

	-- 6. Paperdoll, Status Prop, Skills, SkillsTracker & CharacterAbilities
	local targetPdScale = tonumber(kv.PD_WindowScale) or (wins.CHAR_PD and tonumber(wins.CHAR_PD.scale)) or 1.0
	if PaperdollWindow then
		if PaperdollWindow.SetWindowScale then
			pcall(PaperdollWindow.SetWindowScale, targetPdScale)
		end
		if kv.PD_AvatarScale and PaperdollWindow.SetAvatarScale then
			pcall(PaperdollWindow.SetAvatarScale, tonumber(kv.PD_AvatarScale) or 0.75)
		end
	end
	if wins.CHAR_PD then
		if wins.CHAR_PD.hasPos and Artemis.DataStore and Artemis.DataStore.SaveNumber then
			Artemis.DataStore.SaveNumber("Artemis_PaperdollPosX", RoundInt(wins.CHAR_PD.x, 0))
			Artemis.DataStore.SaveNumber("Artemis_PaperdollPosY", RoundInt(wins.CHAR_PD.y, 0))
		end
		if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
			Artemis.DataStore.SaveBoolean("PaperdollOpen", wins.CHAR_PD.open == true)
		end
		if Interface and Interface.SaveBoolean then
			pcall(Interface.SaveBoolean, "PaperdollOpen", wins.CHAR_PD.open == true)
		end
	end
	local pid = LT.GetCurrentPlayerId()
	if pid > 0 and wins.CHAR_PD then
		local pdWin = "PaperdollWindow" .. tostring(pid)
		LT.WriteWindowGeometry(pdWin, wins.CHAR_PD, {
			applyAnchor = true,
			applyScale  = false, -- Handled by PaperdollWindow.SetWindowScale above
		})
		local pdExists = DoesWindowNameExist(pdWin)
		local isPdOpen = pdExists and WindowGetShowing(pdWin)
		if wins.CHAR_PD.open then
			if pdExists then
				WindowSetScale(pdWin, targetPdScale)
				if wins.CHAR_PD.hasPos then
					WindowClearAnchors(pdWin)
					WindowAddAnchor(pdWin, "topleft", "Root", "topleft", RoundInt(wins.CHAR_PD.x, 0), RoundInt(wins.CHAR_PD.y, 0))
				end
				WindowSetShowing(pdWin, true)
			else
				if Actions and Actions.TogglePaperdollWindow then
					pcall(Actions.TogglePaperdollWindow)
				end
				if DoesWindowNameExist(pdWin) then
					WindowSetScale(pdWin, targetPdScale)
					if wins.CHAR_PD.hasPos then
						WindowClearAnchors(pdWin)
						WindowAddAnchor(pdWin, "topleft", "Root", "topleft", RoundInt(wins.CHAR_PD.x, 0), RoundInt(wins.CHAR_PD.y, 0))
					end
					WindowSetShowing(pdWin, true)
				end
			end
		elseif pdExists then
			Artemis._SuppressTemplateCloseSave = true
			if DestroyWindow then
				pcall(DestroyWindow, pdWin)
			end
			if DoesWindowNameExist(pdWin) and isPdOpen then
				WindowSetShowing(pdWin, false)
			end
			Artemis._SuppressTemplateCloseSave = false
		end
	end

	if wins.ArtemisPropWindow then
		LT.WriteWindowGeometry("ArtemisPropWindow", wins.ArtemisPropWindow, { applyAnchor = true, applyScale = true, applyOpen = true })
	end
	local skillsGeom = (wins.ArtemisSkillsWindow and (wins.ArtemisSkillsWindow.hasPos or wins.ArtemisSkillsWindow.open))
		and wins.ArtemisSkillsWindow
		or wins.SkillsWindow
	if skillsGeom then
		if skillsGeom.open and (not DoesWindowNameExist("ArtemisSkillsWindow")) and PaperdollWindow and PaperdollWindow.ToggleSkillsWindow then
			pcall(PaperdollWindow.ToggleSkillsWindow)
		end
		LT.WriteWindowGeometry("ArtemisSkillsWindow", skillsGeom, { applyAnchor = true, applyScale = true, applyOpen = true })
	end
	if wins.SkillsWindow then
		LT.WriteWindowGeometry("SkillsWindow", wins.SkillsWindow, { applyAnchor = true, applyScale = true, applyOpen = true })
	end
	if wins.CharacterAbilities then
		LT.WriteWindowGeometry("CharacterAbilities", wins.CharacterAbilities, { applyAnchor = true, applyScale = true, applyOpen = true })
	end
	if wins.SkillsTracker then
		if SkillsTracker then
			if kv.ST_ShowAll ~= nil then
				SkillsTracker.ShowAllMySkills = StrToBool(kv.ST_ShowAll, false)
				if Interface and Interface.SaveBoolean then
					pcall(Interface.SaveBoolean, "SkillsTrackerShowAllMySkills", SkillsTracker.ShowAllMySkills)
				end
			end
			if kv.ST_PosLocked ~= nil and Interface and Interface.SaveBoolean then
				pcall(Interface.SaveBoolean, "SkillsTracker_PosLocked", StrToBool(kv.ST_PosLocked, false))
			end
			if kv.ST_Frameless ~= nil and Interface and Interface.SaveBoolean then
				pcall(Interface.SaveBoolean, "SkillsTracker_Frameless", StrToBool(kv.ST_Frameless, false))
			end
		end
		if wins.SkillsTracker.open and not DoesWindowNameExist("SkillsTrackerWindow") and CreateWindow then
			pcall(CreateWindow, "SkillsTrackerWindow", true)
		end
		LT.WriteWindowGeometry("SkillsTrackerWindow", wins.SkillsTracker, {
			applyAnchor  = true,
			applyScale   = true,
			saveScaleKey = true,
			applyOpen    = true,
		})
		if SkillsTracker then
			if SkillsTracker.ApplyChromeVisuals then pcall(SkillsTracker.ApplyChromeVisuals) end
			if SkillsTracker.Update then pcall(SkillsTracker.Update) end
		end
	end

	-- 7. Primary Backpack & Container Modes / Grid / Split / Locks / Scale
	if kv.Cnt_DefScale and Artemis.DataStore and Artemis.DataStore.SaveNumber then
		Artemis.DataStore.SaveNumber("Artemis_DefaultBagScale", tonumber(kv.Cnt_DefScale) or 1.0)
	end
	if kv.Cnt_CorpseBaseX and kv.Cnt_CorpseBaseY and Artemis.DataStore and Artemis.DataStore.SaveNumber then
		Artemis.DataStore.SaveNumber("Artemis_CorpseBasePosX", RoundInt(kv.Cnt_CorpseBaseX, 140))
		Artemis.DataStore.SaveNumber("Artemis_CorpseBasePosY", RoundInt(kv.Cnt_CorpseBaseY, 120))
	end
	if ContainerWindow then
		if kv.Cnt_DefMode and ContainerWindow.SetDefaultMode then
			pcall(ContainerWindow.SetDefaultMode, kv.Cnt_DefMode, false)
		end
		if kv.Cnt_CrpMode and ContainerWindow.SetDefaultMode then
			pcall(ContainerWindow.SetDefaultMode, kv.Cnt_CrpMode, true)
		end
		local bpId = LT.GetCurrentBackpackId()
		if bpId > 0 and wins.CHAR_BP then
			local bpWin   = "ContainerWindow_" .. tostring(bpId)
			local bpIdStr = tostring(bpId)
			local bpScale = (wins.CHAR_BP.scale and tonumber(wins.CHAR_BP.scale) and tonumber(wins.CHAR_BP.scale) > 0)
				and tonumber(wins.CHAR_BP.scale)
				or 1.0

			-- Pre-save dedicated DataStore keys BEFORE ToggleInventoryWindow (async server open)
			if wins.CHAR_BP.hasPos and Artemis.DataStore and Artemis.DataStore.SaveNumber then
				Artemis.DataStore.SaveNumber("Artemis_BagPosV2X_" .. bpIdStr, RoundInt(wins.CHAR_BP.x, 0))
				Artemis.DataStore.SaveNumber("Artemis_BagPosV2Y_" .. bpIdStr, RoundInt(wins.CHAR_BP.y, 0))
			end
			if Artemis.DataStore and Artemis.DataStore.SaveNumber then
				Artemis.DataStore.SaveNumber("Artemis_BagScale_" .. bpIdStr, bpScale)
			end

			LT.WriteWindowGeometry(bpWin, wins.CHAR_BP, { saveSize = true, applyAnchor = true })

			if kv.BP_GridCols and kv.BP_GridRows and ContainerWindow.SaveGridDimensions then
				pcall(ContainerWindow.SaveGridDimensions, bpId, tonumber(kv.BP_GridCols) or 5, tonumber(kv.BP_GridRows) or 5)
			end
			if kv.BP_ListW and kv.BP_ListH and ContainerWindow.SaveListDimensions then
				pcall(ContainerWindow.SaveListDimensions, bpId, tonumber(kv.BP_ListW) or 300, tonumber(kv.BP_ListH) or 360)
			end
			if kv.BP_SplitEnabled ~= nil and ContainerWindow.SetSplitConfig then
				pcall(ContainerWindow.SetSplitConfig, bpId, StrToBool(kv.BP_SplitEnabled, false), tonumber(kv.BP_SplitTopRows) or 2)
			end
			if kv.BP_SizeLock ~= nil then
				local szL = StrToBool(kv.BP_SizeLock, false)
				if ContainerWindow.SizeLocks then ContainerWindow.SizeLocks[bpId] = szL end
				if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
					Artemis.DataStore.SaveBoolean("Artemis_BagSizeLock_" .. bpIdStr, szL)
				end
			end
			if kv.BP_PosLock ~= nil then
				local psL = StrToBool(kv.BP_PosLock, false)
				if ContainerWindow.PosLocks then ContainerWindow.PosLocks[bpId] = psL end
				if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
					Artemis.DataStore.SaveBoolean("Artemis_BagPosLock_" .. bpIdStr, psL)
				end
			end
			if kv.BP_ArtLock ~= nil then
				local arL = StrToBool(kv.BP_ArtLock, false)
				if ContainerWindow.ArtLocks then ContainerWindow.ArtLocks[bpId] = arL end
				if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
					Artemis.DataStore.SaveBoolean("Artemis_BagArtLock_" .. bpIdStr, arL)
				end
			end
			if kv.BP_Mode then
				if ContainerWindow.HybridModes then
					ContainerWindow.HybridModes[bpId] = kv.BP_Mode
				end
				if Artemis.DataStore and Artemis.DataStore.SaveString then
					Artemis.DataStore.SaveString("Artemis_BagMode_" .. bpIdStr, kv.BP_Mode)
				end
			end

			local bpExists = DoesWindowNameExist(bpWin)
			local isBpOpen = bpExists and WindowGetShowing(bpWin)
			if wins.CHAR_BP.open then
				if not bpExists then
					if Actions and Actions.ToggleInventoryWindow then
						pcall(Actions.ToggleInventoryWindow)
					end
				elseif not isBpOpen then
					WindowSetShowing(bpWin, true)
				end
			elseif bpExists then
				Artemis._SuppressTemplateCloseSave = true
				if DestroyWindow then
					pcall(DestroyWindow, bpWin)
				end
				if DoesWindowNameExist(bpWin) and isBpOpen then
					WindowSetShowing(bpWin, false)
				end
				Artemis._SuppressTemplateCloseSave = false
			end

			if DoesWindowNameExist(bpWin) then
				WindowSetScale(bpWin, bpScale)
				if WindowUtils and WindowUtils.SaveScale then
					pcall(WindowUtils.SaveScale, bpWin)
				end
				if ContainerWindow.ApplyContainerScale then
					pcall(ContainerWindow.ApplyContainerScale, bpId)
				end
				if ContainerWindow.ApplyLayoutForMode then
					pcall(ContainerWindow.ApplyLayoutForMode, bpId)
				end
				if wins.CHAR_BP.hasPos then
					WindowClearAnchors(bpWin)
					WindowAddAnchor(bpWin, "topleft", "Root", "topleft", RoundInt(wins.CHAR_BP.x, 0), RoundInt(wins.CHAR_BP.y, 0))
				end
				if ContainerWindow.UpdateContents then
					pcall(ContainerWindow.UpdateContents, bpId, false)
				end
			end
		end
	end

	-- 8. PlayerHUD ("ArtemisPlayerHUD")
	local PHUD = Artemis.PlayerHUD
	if wins.PlayerHUD then
		LT.WriteWindowGeometry("ArtemisPlayerHUD", wins.PlayerHUD, { applyAnchor = true, applyOpen = true })
	end
	if PHUD then
		if kv.PlayerHUD_ScalePct and PHUD.SetWindowScalePct then
			pcall(PHUD.SetWindowScalePct, tonumber(kv.PlayerHUD_ScalePct) or 100)
		end
		if kv.PlayerHUD_FrameCol and PHUD.SetFrameColorMode then
			pcall(PHUD.SetFrameColorMode, kv.PlayerHUD_FrameCol)
		end
		if wins.PlayerHUD and wins.PlayerHUD.hasPos and DoesWindowNameExist("ArtemisPlayerHUD") then
			WindowClearAnchors("ArtemisPlayerHUD")
			WindowAddAnchor("ArtemisPlayerHUD", "topleft", "Root", "topleft", wins.PlayerHUD.x, wins.PlayerHUD.y)
			if Artemis.UI and Artemis.UI.SaveWindowPos then
				pcall(Artemis.UI.SaveWindowPos, "ArtemisPlayerHUD")
			end
		end
	end

	-- 9. CombatHUD, TargetWindow, AdvancedBuff, MobileHealthBar & OverheadText
	local CH = Artemis.CombatHUD
	if CH and CH.SetSetting then
		if kv.ShowTargetHUD ~= nil then pcall(CH.SetSetting, "ShowTargetHUD", StrToBool(kv.ShowTargetHUD, true)) end
		if kv.TargetLocked ~= nil then pcall(CH.SetSetting, "TargetLocked", StrToBool(kv.TargetLocked, false)) end
		if kv.TargetFrameMode then pcall(CH.SetSetting, "TargetFrameMode", kv.TargetFrameMode) end
		if kv.ShowTargetButtons ~= nil then pcall(CH.SetSetting, "ShowTargetButtons", StrToBool(kv.ShowTargetButtons, true)) end
		if kv.ShowBuffBar ~= nil then pcall(CH.SetSetting, "ShowBuffBar", StrToBool(kv.ShowBuffBar, true)) end
		if kv.TargetHUDScalePct then pcall(CH.SetSetting, "TargetHUDScalePct", tonumber(kv.TargetHUDScalePct) or 100) end
		if kv.MobileBarScalePct then pcall(CH.SetSetting, "MobileBarScalePct", tonumber(kv.MobileBarScalePct) or 100) end
	end
	if wins.TargetWindow then
		LT.WriteWindowGeometry("TargetWindow", wins.TargetWindow, { applyAnchor = true })
	end
	if TargetWindow then
		if kv.TargetHUDScalePct and TargetWindow.SetScalePct then
			pcall(TargetWindow.SetScalePct, tonumber(kv.TargetHUDScalePct) or 100)
		end
		if TargetWindow.ApplyLockState then pcall(TargetWindow.ApplyLockState) end
		if TargetWindow.ApplyFrameColors then pcall(TargetWindow.ApplyFrameColors) end
	end

	local goodWin = (AdvancedBuff and AdvancedBuff.WindowNameGood) or "AdvancedBuffGood"
	local evilWin = (AdvancedBuff and AdvancedBuff.WindowNameEvil) or "AdvancedBuffEvil"
	if wins.BuffGood then
		LT.WriteWindowGeometry(goodWin, wins.BuffGood, { applyAnchor = true, applyScale = true, saveScaleKey = true })
	end
	if wins.BuffEvil then
		LT.WriteWindowGeometry(evilWin, wins.BuffEvil, { applyAnchor = true, applyScale = true, saveScaleKey = true })
	end
	if AdvancedBuff then
		if kv.Buff_GoodLocked ~= nil then
			AdvancedBuff.GoodLocked = StrToBool(kv.Buff_GoodLocked, false)
			if Interface and Interface.SaveBoolean then pcall(Interface.SaveBoolean, "AdvancedBuffGoodLocked", AdvancedBuff.GoodLocked) end
		end
		if kv.Buff_EvilLocked ~= nil then
			AdvancedBuff.EvilLocked = StrToBool(kv.Buff_EvilLocked, false)
			if Interface and Interface.SaveBoolean then pcall(Interface.SaveBoolean, "AdvancedBuffEvilLocked", AdvancedBuff.EvilLocked) end
		end
		if kv.Buff_GoodDir then
			AdvancedBuff.GoodDirection = tonumber(kv.Buff_GoodDir) or 2
			if Interface and Interface.SaveNumber then pcall(Interface.SaveNumber, "AdvancedBuffGoodDirection", AdvancedBuff.GoodDirection) end
		end
		if kv.Buff_EvilDir then
			AdvancedBuff.EvilDirection = tonumber(kv.Buff_EvilDir) or 1
			if Interface and Interface.SaveNumber then pcall(Interface.SaveNumber, "AdvancedBuffEvilDirection", AdvancedBuff.EvilDirection) end
		end
		if AdvancedBuff.UpdateDirections then pcall(AdvancedBuff.UpdateDirections) end
		if AdvancedBuff.HandleReAnchorBuffGood then pcall(AdvancedBuff.HandleReAnchorBuffGood, 1) end
		if AdvancedBuff.HandleReAnchorBuffEvil then pcall(AdvancedBuff.HandleReAnchorBuffEvil, 1) end
	end

	if kv.MobileBarScalePct and MobileHealthBar and MobileHealthBar.SetAllScalePct then
		pcall(MobileHealthBar.SetAllScalePct, tonumber(kv.MobileBarScalePct) or 100)
	end
	if OverheadText then
		if kv.Overhead_ScalePct and OverheadText.SetScalePct then
			pcall(OverheadText.SetScalePct, tonumber(kv.Overhead_ScalePct) or 100)
		end
		if kv.Overhead_NameScalePct and OverheadText.SetNameScalePct then
			pcall(OverheadText.SetNameScalePct, tonumber(kv.Overhead_NameScalePct) or 100)
		end
		if kv.Overhead_NameOffY and OverheadText.SetNameOffsetY then
			pcall(OverheadText.SetNameOffsetY, tonumber(kv.Overhead_NameOffY) or 0)
		end
		if kv.Overhead_BarOffSelf and OverheadText.SetBarOffsetY then
			pcall(OverheadText.SetBarOffsetY, "self", tonumber(kv.Overhead_BarOffSelf) or 0)
		end
		if kv.Overhead_BarOffPlayer and OverheadText.SetBarOffsetY then
			pcall(OverheadText.SetBarOffsetY, "player", tonumber(kv.Overhead_BarOffPlayer) or 0)
		end
		if kv.Overhead_BarOffNpc and OverheadText.SetBarOffsetY then
			pcall(OverheadText.SetBarOffsetY, "npc", tonumber(kv.Overhead_BarOffNpc) or 0)
		end
	end
	if kv.ShowDamageNumbers ~= nil and DamageWindow and DamageWindow.SetEnabled then
		pcall(DamageWindow.SetEnabled, StrToBool(kv.ShowDamageNumbers, true))
	end

	-- 10. PetWindow & MobilesOnScreen Docks
	if PetWindow then
		if kv.Pet_Locked ~= nil then PetWindow.Locked = StrToBool(kv.Pet_Locked, false) end
		if kv.Pet_Collapsed ~= nil then PetWindow.Collapsed = StrToBool(kv.Pet_Collapsed, false) end
		if kv.Pet_BorderColor then PetWindow.BorderColor = tonumber(kv.Pet_BorderColor) or 1 end
		if kv.Pet_PosX and kv.Pet_PosY then
			PetWindow.PosX = tonumber(kv.Pet_PosX) or 20
			PetWindow.PosY = tonumber(kv.Pet_PosY) or 180
			if DoesWindowNameExist("PetWindow") then
				WindowClearAnchors("PetWindow")
				WindowAddAnchor("PetWindow", "topleft", "Root", "topleft", PetWindow.PosX, PetWindow.PosY)
			end
		end
		if wins.PetWindow then
			LT.WriteWindowGeometry("PetWindow", wins.PetWindow, { applyAnchor = true })
		end
		if kv.Pet_ScalePct and PetWindow.ApplyScale then
			pcall(PetWindow.ApplyScale, tonumber(kv.Pet_ScalePct) or 100, true)
		end
		if PetWindow.SaveConfig then pcall(PetWindow.SaveConfig) end
		if kv.ShowPetWindow ~= nil and PetWindow.SetShowing then
			pcall(PetWindow.SetShowing, StrToBool(kv.ShowPetWindow, true))
		end
		if PetWindow.RefreshVisuals then pcall(PetWindow.RefreshVisuals) end
	end

	if MobilesOnScreen and type(slot.mos) == "table" and #slot.mos > 0 then
		-- Destroy old dock windows before rebuilding from template
		if type(MobilesOnScreen.Docks) == "table" then
			for _, oldD in ipairs(MobilesOnScreen.Docks) do
				local oldWin = oldD and ("MoSDock_" .. tostring(oldD.id))
				if oldWin and DoesWindowNameExist(oldWin) then
					pcall(DestroyWindow, oldWin)
				end
			end
		end
		local newDocks = {}
		local maxId = 0
		for i = 1, #slot.mos do
			local src = slot.mos[i]
			local copy = {
				id            = tonumber(src.id) or i,
				name          = tostring(src.name or "移動ターゲット"),
				noto          = tostring(src.noto or "1111111110000110011011100"),
				locked        = (src.locked == true),
				collapsed     = (src.collapsed == true),
				sortByDist    = (src.sortByDist == true),
				maxLimit      = tonumber(src.maxLimit) or 10,
				showFollowers = (src.showFollowers == true),
				enabled       = (src.enabled ~= false),
				x             = tonumber(src.x) or 20,
				y             = tonumber(src.y) or 320,
				scalePct      = tonumber(src.scalePct) or 100,
				borderColor   = tonumber(src.borderColor) or 1,
			}
			if copy.id > maxId then maxId = copy.id end
			newDocks[#newDocks + 1] = copy
		end
		MobilesOnScreen.Docks = newDocks
		MobilesOnScreen.NextDockId = math.max(tonumber(MobilesOnScreen.NextDockId) or 1, maxId + 1)
		if MobilesOnScreen.SaveDocksConfig then pcall(MobilesOnScreen.SaveDocksConfig) end
		for _, d in ipairs(newDocks) do
			if MobilesOnScreen.CreateDockWindow then
				pcall(MobilesOnScreen.CreateDockWindow, d)
			end
			local dWin = "MoSDock_" .. tostring(d.id)
			if DoesWindowNameExist(dWin) then
				WindowClearAnchors(dWin)
				WindowAddAnchor(dWin, "topleft", "Root", "topleft", d.x, d.y)
			end
			if MobilesOnScreen.ApplyDockScale then
				pcall(MobilesOnScreen.ApplyDockScale, d.id, d.scalePct, true)
			end
		end
		if kv.ShowMobilesOnScreen ~= nil then
			local showMos = StrToBool(kv.ShowMobilesOnScreen, true)
			if CH and CH.SetSetting then pcall(CH.SetSetting, "ShowMobilesOnScreen", showMos) end
			if MobilesOnScreen.SetShowing then pcall(MobilesOnScreen.SetShowing, showMos) end
		end
		if MobilesOnScreen.RefreshLockAndCollapseVisuals then pcall(MobilesOnScreen.RefreshLockAndCollapseVisuals) end
		if MobilesOnScreen.ScanAndDockMobiles then pcall(MobilesOnScreen.ScanAndDockMobiles, true) end
	end

	-- 11. PartyWindow & TacticalFocusHUD
	if PartySync and type(PartySync.Config) == "table" then
		local pc = PartySync.Config
		if kv.Party_DockVisible ~= nil   then pc.DockVisible        = StrToBool(kv.Party_DockVisible, true) end
		if kv.Party_ShowSoloDock ~= nil  then pc.ShowSoloDock       = StrToBool(kv.Party_ShowSoloDock, false) end
		if kv.Party_DockLocked ~= nil    then pc.DockLocked         = StrToBool(kv.Party_DockLocked, false) end
		if kv.Party_DockCollapsed ~= nil then pc.DockCollapsed      = StrToBool(kv.Party_DockCollapsed, false) end
		if kv.Party_DockColumns          then pc.DockColumns        = tonumber(kv.Party_DockColumns) or 1 end
		if kv.Party_DockScale            then pc.DockScale          = tonumber(kv.Party_DockScale) or 1.0 end
		if kv.Party_BorderCol            then pc.DockBorderColorIdx = tonumber(kv.Party_BorderCol) or 1 end
		if kv.Party_DockX                then pc.DockX              = tonumber(kv.Party_DockX) or 24 end
		if kv.Party_DockY                then pc.DockY              = tonumber(kv.Party_DockY) or 140 end
		if kv.Party_LowerStrip           then pc.LowerStripMode     = kv.Party_LowerStrip end
		if kv.Party_ShowFocusHUD ~= nil  then pc.ShowFocusHUD       = StrToBool(kv.Party_ShowFocusHUD, true) end
		if kv.Party_FocusLocked ~= nil   then pc.FocusHUDLocked     = StrToBool(kv.Party_FocusLocked, true) end
		if kv.Party_FocusScale           then pc.FocusHUDScale      = tonumber(kv.Party_FocusScale) or 1.0 end
		if kv.Party_FocusX               then pc.FocusHUDX          = tonumber(kv.Party_FocusX) or 420 end
		if kv.Party_FocusY               then pc.FocusHUDY          = tonumber(kv.Party_FocusY) or 64 end
		if kv.Party_ArrowScale           then pc.ArrowScale         = tonumber(kv.Party_ArrowScale) or 1.0 end
		if kv.Party_RingRadius           then pc.RingRadiusPx       = tonumber(kv.Party_RingRadius) or 68 end

		if DoesWindowNameExist("ArtemisPartyDock") then
			WindowClearAnchors("ArtemisPartyDock")
			WindowAddAnchor("ArtemisPartyDock", "topleft", "Root", "topleft", pc.DockX, pc.DockY)
		end
		if DoesWindowNameExist("ArtemisPartyFocusHUD") then
			WindowClearAnchors("ArtemisPartyFocusHUD")
			WindowAddAnchor("ArtemisPartyFocusHUD", "topleft", "Root", "topleft", pc.FocusHUDX, pc.FocusHUDY)
			WindowSetScale("ArtemisPartyFocusHUD", pc.FocusHUDScale)
		end
		if PartyWindow then
			if PartyWindow.SetDockScale then pcall(PartyWindow.SetDockScale, pc.DockScale) end
			if PartyWindow.SaveSettings then pcall(PartyWindow.SaveSettings) end
			if PartyWindow.ApplyDockVisualState then pcall(PartyWindow.ApplyDockVisualState) end
			if PartyWindow.ReflowDock then pcall(PartyWindow.ReflowDock) end
		end
		if TacticalFocusHUD and TacticalFocusHUD.Refresh then
			pcall(TacticalFocusHUD.Refresh)
		end
	end

	-- 12. Hotbar 1..N Shapes, Positions, Locks, Scales & Full Key Assignment Remap
	local remappedKeys = 0
	local didRemapKeys = false
	local HM = Artemis.HotbarManager
	if LT.SyncHotbars ~= false and HM and HM.GetHotbarIds and type(slot.hotbars) == "table" and #slot.hotbars > 0 then
		local curIds = HM.GetHotbarIds()
		while #curIds < #slot.hotbars and HotbarSystem and HotbarSystem.SpawnNewHotbar do
			local nxtSpec = slot.hotbars[#curIds + 1]
			local spawned = HotbarSystem.SpawnNewHotbar(nil, (nxtSpec and nxtSpec.slots) or 12)
			if not spawned then break end
			curIds = HM.GetHotbarIds()
		end

		-- Trim trailing completely-empty hotbars if target character has extra empty bars
		if #curIds > #slot.hotbars and HotbarSystem and HotbarSystem.DestroyHotbar then
			local staticId = HotbarSystem.STATIC_HOTBAR_ID or 1
			local destroyedAny = false
			for k = #curIds, #slot.hotbars + 1, -1 do
				local tid = curIds[k]
				if tid and tid ~= staticId then
					local hasAnyIcon = false
					if HotbarHasItem then
						for s = 1, 12 do
							local okH, hasIt = pcall(HotbarHasItem, tid, s)
							if okH and hasIt == true then
								hasAnyIcon = true
								break
							end
						end
					end
					if not hasAnyIcon then
						pcall(HotbarSystem.DestroyHotbar, tid)
						destroyedAny = true
					end
				end
			end
			if destroyedAny then
				curIds = HM.GetHotbarIds()
			end
		end

		for k = 1, math.min(#slot.hotbars, #curIds) do
			local hb      = slot.hotbars[k]
			local tid     = curIds[k]
			local barName = "Hotbar" .. tostring(tid)
			if hb and DoesWindowNameExist(barName) then
				if Interface and Interface.SaveBoolean then
					pcall(Interface.SaveBoolean, barName .. "LockWithHandle", hb.lockWithHandle == true)
					pcall(Interface.SaveBoolean, barName .. "_IsBlockbar", hb.isBlockbar == true)
					pcall(Interface.SaveBoolean, barName .. "Closed", hb.closed == true)
				end
				if SystemData and SystemData.Hotbar and SystemData.Hotbar[tid] then
					SystemData.Hotbar[tid].Locked = (hb.locked == true)
				end
				if Hotbar and Hotbar.SetLocked then
					pcall(Hotbar.SetLocked, tid, hb.locked == true)
				end

				local hOff = ((not hb.locked) or hb.lockWithHandle) and ((Hotbar and Hotbar.HANDLE_OFFSET) or 20) or 0
				local btnSz = (Hotbar and Hotbar.BUTTON_SIZE) or 44
				local numSlots = math.max(1, math.min(12, RoundInt(hb.slots, 12)))
				local targetW = hb.isVertical and btnSz or ((numSlots * btnSz) + hOff)
				local targetH = hb.isVertical and ((numSlots * btnSz) + hOff) or btnSz

				WindowSetDimensions(barName, targetW, targetH)
				if Interface and Interface.SaveNumber then
					pcall(Interface.SaveNumber, barName .. "SizeW", targetW)
					pcall(Interface.SaveNumber, barName .. "SizeH", targetH)
				end
				if Hotbar and Hotbar.OnResizeEnd then
					pcall(Hotbar.OnResizeEnd, barName)
				end
				if HM.SetHotbarScale then
					pcall(HM.SetHotbarScale, tid, tonumber(hb.scale) or 1.0)
				end

				WindowClearAnchors(barName)
				WindowSetOffsetFromParent(barName, hb.x, hb.y)
				if Hotbar and Hotbar.SaveHotbarPosition then
					pcall(Hotbar.SaveHotbarPosition, barName, false, hb.x, hb.y)
				end
				WindowSetShowing(barName, hb.closed ~= true)
			end
		end
		if HM.StyleAllOpenHotbars then pcall(HM.StyleAllOpenHotbars) end

		-- Remap all Hotbar key assignments (wipes old hotbar keys + conflicts, preserves slot icons)
		local hasKeyMap = (kv.HB_HasKeyMap == "1")
		if not hasKeyMap then
			for k = 1, #slot.hotbars do
				local hb = slot.hotbars[k]
				if hb and type(hb.keys) == "table" and next(hb.keys) ~= nil then
					hasKeyMap = true
					break
				end
			end
		end
		if hasKeyMap then
			remappedKeys = LT.RemapHotbarKeybindings(slot.hotbars, curIds)
			didRemapKeys = true
		end

		if HM.RefreshPanelUI then pcall(HM.RefreshPanelUI) end
	end

	-- 13. ChatWindow 1 & 2 Settings
	if Interface and Interface.SaveBoolean and Interface.SaveNumber then
		if kv.Chat_Locked ~= nil     then pcall(Interface.SaveBoolean, "ArtemisChat_Locked", StrToBool(kv.Chat_Locked, false)) end
		if kv.Chat_SizeLocked ~= nil then pcall(Interface.SaveBoolean, "ArtemisChat_SizeLocked", StrToBool(kv.Chat_SizeLocked, false)) end
		if kv.Chat_AutoHide ~= nil   then pcall(Interface.SaveBoolean, "ArtemisChat_AutoHide", StrToBool(kv.Chat_AutoHide, false)) end
		if kv.Chat_DefaultFont       then pcall(Interface.SaveNumber,  "ArtemisChat_DefaultFont", tonumber(kv.Chat_DefaultFont) or 2) end
		if kv.Chat_TabCount          then pcall(Interface.SaveNumber,  "ArtemisChat_TabCount", tonumber(kv.Chat_TabCount) or 0) end
		for wIdx = 1, 2 do
			local pfx = "ArtemisChat_Wnd" .. tostring(wIdx) .. "_"
			if kv["Chat_W" .. wIdx .. "_X"] then pcall(Interface.SaveNumber, pfx .. "X", tonumber(kv["Chat_W" .. wIdx .. "_X"]) or 0) end
			if kv["Chat_W" .. wIdx .. "_Y"] then pcall(Interface.SaveNumber, pfx .. "Y", tonumber(kv["Chat_W" .. wIdx .. "_Y"]) or 0) end
			if kv["Chat_W" .. wIdx .. "_W"] then pcall(Interface.SaveNumber, pfx .. "W", tonumber(kv["Chat_W" .. wIdx .. "_W"]) or 420) end
			if kv["Chat_W" .. wIdx .. "_H"] then pcall(Interface.SaveNumber, pfx .. "H", tonumber(kv["Chat_W" .. wIdx .. "_H"]) or 220) end
		end
		for t = 1, 12 do
			if kv["Chat_T" .. t .. "_F"] then pcall(Interface.SaveNumber, "ArtemisChat_Tab" .. t .. "_Font", tonumber(kv["Chat_T" .. t .. "_F"]) or 2) end
			if kv["Chat_T" .. t .. "_W"] then pcall(Interface.SaveNumber, "ArtemisChat_Tab" .. t .. "_Wnd",  tonumber(kv["Chat_T" .. t .. "_W"]) or 1) end
		end
		if ChatWindow and ChatWindow.LoadSettings then
			pcall(ChatWindow.LoadSettings)
		end
	end

	-- 14. Hub & Utility Windows (Saved Positions + Display Scales)
	local hubNames = {
		"SettingsWindow",
		"ArtemisMacroWindow",
		"ArtemisAgentWindow",
		"ActionsWindow",
		"ArtemisHotbarPanel",
		"ArtemisEntertainmentHub",
		"ArtemisCompanionHUD",
		"ArtemisAnimalLoreWindow",
		"ArtemisPetTrainingWindow",
	}
	for _, hw in ipairs(hubNames) do
		if wins[hw] then
			-- Save positions (keep SettingsWindow open while user is clicking inside it!)
			LT.WriteWindowGeometry(hw, wins[hw], {
				applyAnchor = true,
				applyOpen   = (hw == "ArtemisCompanionHUD"),
			})
		end
	end
	if kv.Hub_MacroScale and Artemis.MacroStudio and Artemis.MacroStudio.SetWindowScale then
		pcall(Artemis.MacroStudio.SetWindowScale, tonumber(kv.Hub_MacroScale) or 1.0, true)
	end
	if kv.Hub_AgentScale and Artemis.Agents and Artemis.Agents.SetWindowScale then
		pcall(Artemis.Agents.SetWindowScale, tonumber(kv.Hub_AgentScale) or 1.0)
	end
	if kv.Hub_ActionsScale and ActionsWindow and ActionsWindow.SetScale then
		pcall(ActionsWindow.SetScale, tonumber(kv.Hub_ActionsScale) or 0.85)
	end
	if kv.Hub_LoreScale and Artemis.AnimalLore and Artemis.AnimalLore.SetWindowScale then
		pcall(Artemis.AnimalLore.SetWindowScale, tonumber(kv.Hub_LoreScale) or 1.0)
	end
	if kv.Hub_SettingsScale and Artemis.SettingsMenu and Artemis.SettingsMenu.SetMenuScale then
		pcall(Artemis.SettingsMenu.SetMenuScale, tonumber(kv.Hub_SettingsScale) or 1.0)
	end

	-- 15. Finalize Global UILock State & Deferred Post-Apply Position Verification
	-- NOTE: Do NOT call Bar.SnapshotAllWindowPositions() in the same frame!
	-- In UOSA C++, WindowGetScreenPosition returns pre-anchor stale coordinates until the next render pass,
	-- which would overwrite WindowPositions / Artemis_PaperdollPosX/Y with old coordinates.
	local finalLock = StrToBool(kv.UILock, false)
	Artemis.UILock = finalLock
	if Bar then
		Bar.ViewportLocked = finalLock
		if Interface and Interface.SaveBoolean then
			pcall(Interface.SaveBoolean, "ArtemisViewportLocked", finalLock)
		end
		if Bar.RefreshViewportPanelUI then
			pcall(Bar.RefreshViewportPanelUI)
		end
	end
	Artemis._AllowPositionSaveDuringLock = prevAllow

	LT._ApplyPassSeq = (LT._ApplyPassSeq or 0) + 1
	local applySeq = LT._ApplyPassSeq
	if Artemis.Scheduler and Artemis.Scheduler.After then
		Artemis.Scheduler.After(0.25, function()
			if LT._ApplyPassSeq ~= applySeq then return end
			pcall(LT.ReapplyAsyncCharWindows, slot)
		end)
		Artemis.Scheduler.After(0.65, function()
			if LT._ApplyPassSeq ~= applySeq then return end
			pcall(LT.ReapplyAsyncCharWindows, slot)
			if Bar and Bar.SnapshotAllWindowPositions then
				local pAllow = Artemis._AllowPositionSaveDuringLock
				Artemis._AllowPositionSaveDuringLock = true
				pcall(Bar.SnapshotAllWindowPositions)
				Artemis._AllowPositionSaveDuringLock = pAllow
			end
			if UserSettingsChanged then
				pcall(UserSettingsChanged)
			end
		end)
	end

	if UserSettingsChanged then
		pcall(UserSettingsChanged)
	end

	if didRemapKeys then
		NotifyUser(
			string.format("『%s』の画面配置・倍率とホットバーのキー割当（%d枠）を再マップしました！", slot.name, remappedKeys),
			false
		)
	else
		NotifyUser(
			string.format("『%s』の画面配置・サイズ・倍率を適用しました！", slot.name),
			false
		)
	end
	return true
end

function LT.Initialize()
	pcall(LT.LoadAll, true)
end

function LT.Shutdown()
	LT.ConfirmSaveSlot = 0
end
