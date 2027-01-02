----------------------------------------------------------------
-- Artemis Multi-Dock Mobile Target UI Module
-- File: Modules/MobilesOnScreen.lua
--
-- Implements the Multi-Dock Mobile Target UI (移動ターゲットドックUI):
-- - Dedicated own-pet dock ("ペット [x/5]") is separated into Modules/PetWindow.lua
--   following Default UI's WindowData.Pets + PlayerStatus.Followers architecture.
-- - Multiple customizable target docks here, each with its own name, position,
--   icon-based position lock, icon-based target show/hide toggle,
--   synchronized drag-resize handle (scales dock + docked target bars),
--   sort-by-distance toggle, max bar limit, and independent TargetFilter
--   (25 flags, no range/count limit).
-- - Users can freely add docks (e.g. "赤・オレンジ"), rename docks,
--   configure filters via Artemis.TargetFilter, or delete/reset docks.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.MobilesOnScreen = Artemis.MobilesOnScreen or {}
Artemis.CombatHUD = Artemis.CombatHUD or {}

MobilesOnScreen = MobilesOnScreen or {}
Artemis.MobilesOnScreen = MobilesOnScreen

local CombatHUD = Artemis.CombatHUD

MobilesOnScreen.WindowName = "MoSDock_1"
MobilesOnScreen.HEADER_W = 180
MobilesOnScreen.HEADER_H = 24
MobilesOnScreen.BAR_GAP  = 0 -- BUG-417: 0px flush docking (WindowAddAnchor offsetY is unscaled Root px)
MobilesOnScreen.MIN_SCALE_PCT = 65
MobilesOnScreen.MAX_SCALE_PCT = 150
MobilesOnScreen.SCALE_PRESETS = { 70, 80, 90, 100, 115, 130, 145 }
MobilesOnScreen.SAVE_KEY = "ArtemisMoS_DocksV3"
MobilesOnScreen.RENAME_WIN = "MoSDockRenameDialog"
MobilesOnScreen.LISTENER_WIN = "MoSInteractionListener"

MobilesOnScreen.Docks = MobilesOnScreen.Docks or {}
MobilesOnScreen.DockMobileLists = MobilesOnScreen.DockMobileLists or {}
MobilesOnScreen.MobilesSort = MobilesOnScreen.MobilesSort or {}
MobilesOnScreen.ExplicitlyClosed = MobilesOnScreen.ExplicitlyClosed or {}
MobilesOnScreen.Dockspots = MobilesOnScreen.Dockspots or {}
MobilesOnScreen.ReversePet = MobilesOnScreen.ReversePet or {}
MobilesOnScreen.SavedFilter = MobilesOnScreen.SavedFilter or {}
MobilesOnScreen.STRFilter = ""
MobilesOnScreen.ScanAccum = 0
MobilesOnScreen.isDirty = false
MobilesOnScreen.Hidden = false
MobilesOnScreen._MovingDockId = nil
MobilesOnScreen._ResizeState = nil

-- BUG-147 Plan A: Fixed Modern Dark Palette twin of PetWindow (BUG-146 Plan A)
MobilesOnScreen.HEADER_STYLE = {
	BG             = { r = 12,  g = 16,  b = 23,  a = 0.94 }, -- #0C1017
	Border         = { r = 78,  g = 88,  b = 104, a = 0.96 }, -- #4E5868 fixed 1px outer frame
	Text           = { r = 232, g = 240, b = 252 },
	TextHidden     = { r = 148, g = 160, b = 178 },
	BtnBG          = { r = 20,  g = 28,  b = 41,  a = 0.94 }, -- #141C29
	BtnBorder      = { r = 58,  g = 71,  b = 92,  a = 0.92 }, -- #3A475C
	BtnHover       = { r = 37,  g = 51,  b = 73,  a = 0.98 }, -- #253349
	BtnHoverBdr    = { r = 96,  g = 165, b = 250, a = 1.00 }, -- #60A5FA
	LockActiveBG   = { r = 45,  g = 33,  b = 12,  a = 0.95 }, -- #2D210C
	LockActiveBdr  = { r = 217, g = 158, b = 38,  a = 0.98 }, -- #D99E26
	FilterBG       = { r = 20,  g = 28,  b = 41,  a = 0.94 }, -- #141C29 unified understated slate
	FilterBdr      = { r = 58,  g = 71,  b = 92,  a = 0.92 }, -- #3A475C
	ShowActiveBG   = { r = 20,  g = 28,  b = 41,  a = 0.94 }, -- #141C29 unified understated slate
	ShowActiveBdr  = { r = 58,  g = 71,  b = 92,  a = 0.92 }, -- #3A475C
	HideActiveBG   = { r = 46,  g = 20,  b = 22,  a = 0.95 }, -- #2E1416
	HideActiveBdr  = { r = 220, g = 88,  b = 82,  a = 0.96 }, -- #DC5852
	ResizeBG       = { r = 20,  g = 28,  b = 41,  a = 0.94 }, -- #141C29
	ResizeBdr      = { r = 58,  g = 71,  b = 92,  a = 0.92 }, -- #3A475C
}

MobilesOnScreen.MODERN_ACCENT_MAP = {
	slate  = { r = 100, g = 116, b = 139, a = 1.00 }, -- #64748B
	green  = { r = 34,  g = 197, b = 94,  a = 1.00 }, -- #22C55E
	blue   = { r = 0,   g = 130, b = 255, a = 1.00 }, -- #0082FF (BUG-149 Official Aura Blue)
	cyan   = { r = 34,  g = 211, b = 238, a = 1.00 }, -- #22D3EE
	orange = { r = 245, g = 158, b = 11,  a = 1.00 }, -- #F59E0B
	red    = { r = 239, g = 68,  b = 68,  a = 1.00 }, -- #EF4444
	grey   = { r = 156, g = 163, b = 175, a = 1.00 }, -- #9CA3AF
	yellow = { r = 250, g = 204, b = 21,  a = 1.00 }, -- #FACC15
}

function MobilesOnScreen.GetDockLeftAccentColor(dock)
	local raw = MobilesOnScreen.GetDockFrameColor(dock)
	local id = raw and string.lower(tostring(raw.id or "")) or ""
	if MobilesOnScreen.MODERN_ACCENT_MAP[id] then
		return MobilesOnScreen.MODERN_ACCENT_MAP[id]
	end
	return raw or MobilesOnScreen.MODERN_ACCENT_MAP.slate
end

-- Preset dock templates for quick creation / rename
MobilesOnScreen.DUP_DIALOG_WIN = "MoSDupFilterDialog"
MobilesOnScreen.DOCK_PRESETS = {
	{
		name          = "default",
		noto          = "0111111101110011111011000",
		showFollowers = false,
		borderColor   = "slate",
	},
	{
		name          = "赤・オレンジ",
		noto          = "0000011000000000011011100",
		showFollowers = false,
		borderColor   = "red",
	},
	{
		name          = "モンスター・敵対",
		noto          = "0001111000110001000011100",
		showFollowers = false,
		borderColor   = "orange",
	},
	{
		name          = "味方・青・緑",
		noto          = "0110000000000011000010000",
		showFollowers = false,
		borderColor   = "blue",
	},
	{
		name          = "プレイヤーのみ",
		noto          = "0110000000000000111010000",
		showFollowers = false,
		borderColor   = "cyan",
	},
}

function MobilesOnScreen.GetFramePalette()
	local TF = Artemis.TargetFilter
	if TF and type(TF.DOCK_FRAME_PALETTE) == "table" then
		return TF.DOCK_FRAME_PALETTE
	end
	return {
		{ id = "slate", name = "標準スレート (初期値)", r = 116, g = 130, b = 148, a = 0.98 },
	}
end

function MobilesOnScreen.NormalizeBorderColorId(colorId, fallbackId)
	local TF = Artemis.TargetFilter
	if TF and TF.NormalizeDockFrameColorId then
		return TF.NormalizeDockFrameColorId(colorId, fallbackId or "slate")
	end
	return tostring(colorId or fallbackId or "slate")
end

function MobilesOnScreen.GetDockFrameColor(dock)
	local cId = (type(dock) == "table" and dock.borderColor) or (type(dock) == "string" and dock) or "slate"
	local TF = Artemis.TargetFilter
	if TF and TF.GetDockFrameColor then
		return TF.GetDockFrameColor(cId, "slate")
	end
	return MobilesOnScreen.HEADER_STYLE.Border
end

local function GetHUDSetting(key, fallback)
	if CombatHUD and CombatHUD.GetSetting then
		local v = CombatHUD.GetSetting(key)
		if v ~= nil then return v end
	end
	return fallback
end

local function SetHUDSetting(key, val)
	if CombatHUD and CombatHUD.SetSetting then
		CombatHUD.SetSetting(key, val)
	end
end

local function ClampScalePct(pct)
	-- BUG-417: Snap to 5% increments so 180x40 bars always scale to exact integer pixels without sub-pixel gaps
	local raw = tonumber(pct) or 100
	local n = math.floor((raw / 5.0) + 0.5) * 5
	if n < MobilesOnScreen.MIN_SCALE_PCT then n = MobilesOnScreen.MIN_SCALE_PCT end
	if n > MobilesOnScreen.MAX_SCALE_PCT then n = MobilesOnScreen.MAX_SCALE_PCT end
	return n
end

function MobilesOnScreen.IsPet(mobileId)
	if Artemis.TargetFilter and Artemis.TargetFilter.IsOwnPet then
		return Artemis.TargetFilter.IsOwnPet(mobileId)
	end
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return false end
	if type(IsObjectIdPet) == "function" then
		local ok, res = pcall(IsObjectIdPet, mobileId)
		if ok and res == true then
			return true
		end
	end
	if PetWindow and PetWindow.IsActivePet and PetWindow.IsActivePet[mobileId] then
		return true
	end
	if WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId] and WindowData.MobileStatus[mobileId].MyPet == true then
		return true
	end
	if WindowData and WindowData.Pets and type(WindowData.Pets.PetId) == "table" then
		for i = 1, #WindowData.Pets.PetId do
			if tonumber(WindowData.Pets.PetId[i]) == mobileId then
				return true
			end
		end
	end
	return false
end

function MobilesOnScreen.GetDockWindowName(dockId)
	return "MoSDock_" .. tostring(dockId)
end

local function IsEnglishMode()
	return (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
end

local function NotifyMoS(msg, isOverhead)
	local W = (Artemis and Artemis.W) or StringToWString
	local textW = W(msg)
	if isOverhead and WindowUtils and WindowUtils.SendOverheadText then
		pcall(WindowUtils.SendOverheadText, textW, 1152, true)
	end
	if PrintWStringToChatWindow and SystemData and SystemData.ChatLogFilters then
		pcall(PrintWStringToChatWindow, W("[Mobiles] " .. tostring(msg)), SystemData.ChatLogFilters.SYSTEM)
	end
end

function MobilesOnScreen.GetDefaultDocks()
	local TF = Artemis.TargetFilter
	local allNoto = (TF and TF.DEFAULT_DOCK_ALL_NOTO) or "0111111101110011111011000"
	local defScale = (MobileHealthBar and MobileHealthBar.GetScalePct and MobileHealthBar.GetScalePct()) or 90
	return {
		{
			id            = 1,
			name          = "default",
			noto          = allNoto,
			locked        = false,
			collapsed     = false,
			sortByDist    = false,
			maxLimit      = 16,
			columns       = 2,
			showFollowers = false,
			enabled       = true,
			x             = 12,
			y             = 132,
			scalePct      = defScale,
			borderColor   = "slate",
			priority      = 0,
		},
	}
end

----------------------------------------------------------------
-- Per-Dock Scale Helpers (Synchronizes Dock + Docked Target Bars)
----------------------------------------------------------------
function MobilesOnScreen.GetDockScalePct(dock)
	if type(dock) == "number" then
		dock = MobilesOnScreen.GetDockById(dock)
	end
	local fallback = (MobileHealthBar and MobileHealthBar.GetScalePct and MobileHealthBar.GetScalePct()) or 100
	return ClampScalePct((dock and tonumber(dock.scalePct)) or fallback)
end

function MobilesOnScreen.GetDockEffectiveScale(dock)
	local pct = MobilesOnScreen.GetDockScalePct(dock)
	local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	return baseScale * (pct / 100.0)
end

function MobilesOnScreen.GetDockForMobile(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return nil, nil end
	for dockId, list in pairs(MobilesOnScreen.DockMobileLists) do
		for i = 1, #list do
			if list[i] == mobileId then
				return MobilesOnScreen.GetDockById(dockId), dockId
			end
		end
	end
	return nil, nil
end

function MobilesOnScreen.GetDockScalePctForMobile(mobileId)
	local dock = MobilesOnScreen.GetDockForMobile(mobileId)
	if dock then
		return MobilesOnScreen.GetDockScalePct(dock)
	end
	return nil
end

function MobilesOnScreen.GetDockScaleForMobile(mobileId)
	local dock = MobilesOnScreen.GetDockForMobile(mobileId)
	if dock then
		return MobilesOnScreen.GetDockEffectiveScale(dock)
	end
	return nil
end

function MobilesOnScreen.ApplyDockScale(dockId, scalePct, persist, skipScreenSync)
	local dock = MobilesOnScreen.GetDockById(dockId)
	if not dock then return end
	dock.scalePct = ClampScalePct(scalePct)
	local effScale = MobilesOnScreen.GetDockEffectiveScale(dock)
	local forceUpdate = (persist ~= false) or (skipScreenSync == true)

	local dockWin = MobilesOnScreen.GetDockWindowName(dock.id)
	if DoesWindowNameExist(dockWin) then
		if Artemis.UI and Artemis.UI.SetWindowScale then
			Artemis.UI.SetWindowScale(dockWin, effScale, forceUpdate)
		else
			WindowSetScale(dockWin, effScale)
		end
	end

	local list = MobilesOnScreen.DockMobileLists[dock.id] or {}
	for i = 1, #list do
		local mobId = list[i]
		local barWin = MobileHealthBar and MobileHealthBar.GetWindowName(mobId)
		if barWin and DoesWindowNameExist(barWin) and MobileHealthBar.Handled[mobId] == false then
			if Artemis.UI and Artemis.UI.SetWindowScale then
				Artemis.UI.SetWindowScale(barWin, effScale, forceUpdate)
			else
				WindowSetScale(barWin, effScale)
			end
		end
	end

	MobilesOnScreen.HandleAnchors(true)
	if persist ~= false then
		MobilesOnScreen.SaveDocksConfig(false, skipScreenSync == true)
	end
end

function MobilesOnScreen.SetDockScaleForMobile(mobileId, scalePct)
	local dock = MobilesOnScreen.GetDockForMobile(mobileId)
	if dock then
		MobilesOnScreen.ApplyDockScale(dock.id, scalePct, true)
	end
end

----------------------------------------------------------------
-- Serialization & Position Persistence of Multi-Dock Configuration
----------------------------------------------------------------
local function SanitizeDockName(rawName)
	if type(rawName) == "wstring" then
		rawName = (Artemis and Artemis.S and Artemis.S(rawName)) or WStringToString(rawName)
	end
	local s = tostring(rawName or "")
	s = string.gsub(s, "[|\r\n;]", " ")
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	if s == "" then s = "ターゲットドック" end
	return s
end

-- Encodes UTF-8 dock names containing non-ASCII bytes into pure ASCII hex ("~<HEX>")
-- so DataStore.SaveString's [\127-\255] XML-safety filter never strips Japanese dock names!
local function EncodeDockNameForSave(rawName)
	local clean = SanitizeDockName(rawName)
	if not string.find(clean, "[\127-\255~]") then
		return clean
	end
	local hex = {}
	for i = 1, string.len(clean) do
		hex[i] = string.format("%02X", string.byte(clean, i))
	end
	return "~" .. table.concat(hex)
end

local function DecodeDockNameFromSave(savedStr, noto, borderColor)
	local s = tostring(savedStr or "")
	if string.sub(s, 1, 1) == "~" and string.len(s) >= 3 and (string.len(s) % 2) == 1 then
		local out = {}
		local validHex = true
		for pos = 2, string.len(s) - 1, 2 do
			local b = tonumber(string.sub(s, pos, pos + 1), 16)
			if not b then
				validHex = false
				break
			end
			out[#out + 1] = string.char(b)
		end
		if validHex and #out > 0 then
			s = table.concat(out)
		end
	end
	s = string.gsub(s, "[|\r\n;]", " ")
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")

	-- Auto-recover preset dock names that were stripped to "" by earlier DataStore.SaveString
	if s == "" or s == "ターゲットドック" then
		local nStr = tostring(noto or "")
		for i = 1, #MobilesOnScreen.DOCK_PRESETS do
			local p = MobilesOnScreen.DOCK_PRESETS[i]
			if p.noto == nStr then
				return p.name
			end
		end
		if string.sub(nStr, 2, 8) == "1111111" then
			return "default"
		elseif borderColor == "red" or string.sub(nStr, 2, 7) == "000001" then
			return "赤・オレンジ"
		end
	end
	return SanitizeDockName(s)
end

local function NormalizeNoto25(noto)
	if Artemis.TargetFilter and Artemis.TargetFilter.NormalizeNotoString then
		return Artemis.TargetFilter.NormalizeNotoString(noto)
	end
	local s = tostring(noto or "")
	if string.len(s) < 25 then
		s = s .. string.rep("0", 25 - string.len(s))
	elseif string.len(s) > 25 then
		s = string.sub(s, 1, 25)
	end
	return s
end

-- BUG-204: Filter signature, duplicate detection, and priority ordering helpers
function MobilesOnScreen.GetDockFilterSignature(dockOrNoto, nameFilter)
	local noto = (type(dockOrNoto) == "table") and dockOrNoto.noto or dockOrNoto
	local nf   = (type(dockOrNoto) == "table" and nameFilter == nil) and dockOrNoto.nameFilter or nameFilter
	return NormalizeNoto25(noto) .. "|" .. string.lower(tostring(nf or ""))
end

function MobilesOnScreen.FindDuplicateFilterDock(noto, nameFilter, excludeDockId)
	local targetSig = MobilesOnScreen.GetDockFilterSignature(noto, nameFilter)
	local ordered = MobilesOnScreen.GetPriorityOrderedDocks and MobilesOnScreen.GetPriorityOrderedDocks(true) or nil
	if ordered then
		for i = 1, #ordered do
			local d = ordered[i].dock
			if d and d.id ~= excludeDockId and MobilesOnScreen.GetDockFilterSignature(d) == targetSig then
				return d
			end
		end
	else
		for i = 1, #MobilesOnScreen.Docks do
			local d = MobilesOnScreen.Docks[i]
			if d and d.id ~= excludeDockId and MobilesOnScreen.GetDockFilterSignature(d) == targetSig then
				return d
			end
		end
	end
	return nil
end

function MobilesOnScreen.GetDockPriorityInfo(dockId)
	local allOrdered = MobilesOnScreen.GetPriorityOrderedDocks and MobilesOnScreen.GetPriorityOrderedDocks(true) or {}
	local targetDock = MobilesOnScreen.GetDockById(dockId)
	if not targetDock then
		return 0, #allOrdered, nil, nil
	end
	local targetSig = MobilesOnScreen.GetDockFilterSignature(targetDock)
	local myRank = 0
	local higherDup = nil
	local anyDup = nil
	for i = 1, #allOrdered do
		local d = allOrdered[i].dock
		if d.id == dockId then
			myRank = i
		elseif MobilesOnScreen.GetDockFilterSignature(d) == targetSig then
			if not anyDup then
				anyDup = d
			end
			if myRank == 0 and not higherDup then
				higherDup = d
			end
		end
	end
	return myRank, #allOrdered, higherDup, anyDup
end

function MobilesOnScreen.FlashDockHeader(dockId)
	local dock = MobilesOnScreen.GetDockById(dockId)
	if not dock then return end
	MobilesOnScreen.BringDockGroupToFront(dock.id)
	local win = MobilesOnScreen.GetDockWindowName(dock.id)
	if DoesWindowNameExist(win) and Artemis.UI and Artemis.UI.ApplyStyle then
		Artemis.UI.ApplyStyle(win .. "Border", { r = 255, g = 232, b = 96, a = 1.0 })
		if DoesWindowNameExist(win .. "Accent") then
			Artemis.UI.ApplyStyle(win .. "Accent", { r = 255, g = 232, b = 96, a = 1.0 })
		end
		local now = (Interface and Interface.TimeSinceLogin) or 0
		MobilesOnScreen._FlashDockId = dock.id
		MobilesOnScreen._FlashDockUntil = now + 0.90
	end
end

function MobilesOnScreen.SyncDockPositionFromScreen(dock)
	if not dock then return end
	local winName = MobilesOnScreen.GetDockWindowName(dock.id)
	if DoesWindowNameExist(winName) and WindowGetScreenPosition then
		local sx, sy = WindowGetScreenPosition(winName)
		local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
		if sx and sy then
			local ux = math.floor((sx / baseScale) + 0.5)
			local uy = math.floor((sy / baseScale) + 0.5)
			if ux >= 0 and uy >= 0 and ux < 3000 and uy < 2000 then
				dock.x = ux
				dock.y = uy
				if Interface and Interface.SaveNumber then
					Interface.SaveNumber("ArtemisPosV3_" .. winName .. "_X", ux)
					Interface.SaveNumber("ArtemisPosV3_" .. winName .. "_Y", uy)
				end
			end
		end
	end
end

function MobilesOnScreen.SaveDocksConfig(isInternal, skipScreenSync)
	if isInternal ~= true then
		MobilesOnScreen._UserModifiedInSession = true
	end
	if not Interface or not Interface.SaveString then
		return
	end
	local parts = {}
	for i = 1, #MobilesOnScreen.Docks do
		local d = MobilesOnScreen.Docks[i]
		if d then
			-- BUG-292: When saving right after programmatic WindowAddAnchor (same frame), skip WindowGetScreenPosition reverse-read
			if skipScreenSync == true then
				local winName = MobilesOnScreen.GetDockWindowName(d.id)
				local dx = math.floor(tonumber(d.x) or (24 + (i - 1) * 190))
				local dy = math.floor(tonumber(d.y) or 150)
				d.x = dx
				d.y = dy
				if Interface.SaveNumber then
					Interface.SaveNumber("ArtemisPosV3_" .. winName .. "_X", dx)
					Interface.SaveNumber("ArtemisPosV3_" .. winName .. "_Y", dy)
				end
			else
				MobilesOnScreen.SyncDockPositionFromScreen(d)
			end
			local rec = table.concat({
				tostring(tonumber(d.id) or i),
				EncodeDockNameForSave(d.name),
				NormalizeNoto25(d.noto),
				d.locked and "1" or "0",
				d.collapsed and "1" or "0",
				d.sortByDist and "1" or "0",
				tostring(tonumber(d.maxLimit) or 8),
				d.showFollowers and "1" or "0",
				(d.enabled ~= false) and "1" or "0",
				tostring(math.floor(tonumber(d.x) or (24 + (i - 1) * 190))),
				tostring(math.floor(tonumber(d.y) or 150)),
				tostring(MobilesOnScreen.GetDockScalePct(d)),
				MobilesOnScreen.NormalizeBorderColorId(d.borderColor, "slate"),
				tostring(tonumber(d.priority) or 0),
				tostring((tonumber(d.columns) == 2) and 2 or 1),
			}, "|")
			table.insert(parts, rec)
		end
	end

	-- BUG-191: Per-dock split keys (ArtemisMoS_DockCount + ArtemisMoS_Dock_1..N) to eliminate 512-byte truncation
	local prevCount = (Interface.LoadNumber and tonumber(Interface.LoadNumber("ArtemisMoS_DockCount", 0))) or 0
	if Interface.SaveNumber then
		Interface.SaveNumber("ArtemisMoS_DockCount", #parts)
	end
	for i = 1, #parts do
		Interface.SaveString("ArtemisMoS_Dock_" .. i, parts[i])
	end
	if Interface.DeleteSetting then
		for idx = #parts + 1, prevCount do
			Interface.DeleteSetting("ArtemisMoS_Dock_" .. idx)
		end
	end

	-- Backward-compatible single key only if safely within 512 bytes
	local joined = table.concat(parts, ";")
	if string.len(joined) <= 500 then
		Interface.SaveString(MobilesOnScreen.SAVE_KEY, joined)
	end

	-- BUG-191: Per-character mirror in ChatWindow.Settings (survives x-close/crash, zero cross-character leakage)
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if playerId > 0 and ChatWindow and type(ChatWindow.Settings) == "table" then
		if type(ChatWindow.Settings.ArtemisMoSDocksByPlayer) ~= "table" then
			ChatWindow.Settings.ArtemisMoSDocksByPlayer = {}
		end
		ChatWindow.Settings.ArtemisMoSDocksByPlayer[tostring(playerId)] = {
			playerId = playerId,
			parts    = parts,
		}
	end
end

local function ParseSingleDockRecord(rec, loaded, defScale, migratingFromV2)
	if type(rec) ~= "string" or rec == "" then return end
	local f = {}
	local sRec = rec .. "|"
	local pos = 1
	local sLen = string.len(sRec)
	while pos <= sLen do
		local pipePos = string.find(sRec, "|", pos, true)
		if not pipePos then break end
		f[#f + 1] = string.sub(sRec, pos, pipePos - 1)
		pos = pipePos + 1
	end
	if #f < 9 then return end

	local id = tonumber(f[1]) or (#loaded + 1)
	local noto = NormalizeNoto25(f[3])
	-- Upgrade legacy "全部" dock that had Flag 10 (Wild Animals) unset before Flag 10 was added to DEFAULT_DOCK_ALL_NOTO
	if noto == "0111111100110011111011000" then
		noto = "0111111101110011111011000"
	end
	local rawBorder = f[13]
	local name = DecodeDockNameFromSave(f[2], noto, rawBorder)
	local locked = (f[4] == "1")
	local collapsed = (f[5] == "1")
	local sortByDist = (f[6] == "1")
	local maxLimit = math.max(1, math.min(30, tonumber(f[7]) or 8))
	local showFollowers = (f[8] == "1")
	local enabled = (f[9] ~= "0")
	local x = tonumber(f[10]) or (208 + #loaded * 188)
	local y = tonumber(f[11]) or 150
	local scalePct = ClampScalePct(tonumber(f[12]) or defScale)
	local fallbackColor = (name == "赤・オレンジ") and "red" or "slate"
	local borderColor = MobilesOnScreen.NormalizeBorderColorId(rawBorder, fallbackColor)
	local priority = math.max(0, math.floor(tonumber(f[14]) or 0))
	-- [BUG-633] Backward-compatible 15th field: preserve existing users' 1-column layout when f[15] is absent
	local columns = (f[15] ~= nil and f[15] ~= "" and tonumber(f[15]) == 2) and 2 or 1

	-- Skip legacy merged pet dock when migrating from V2 (now owned by dedicated PetWindow)
	if migratingFromV2 and (showFollowers or name == "自分のペットのみ") then
		return
	end

	local winName = MobilesOnScreen.GetDockWindowName(id)
	if Interface and Interface.LoadNumber then
		local vx = Interface.LoadNumber("ArtemisPosV3_" .. winName .. "_X", nil)
		local vy = Interface.LoadNumber("ArtemisPosV3_" .. winName .. "_Y", nil)
		if vx ~= nil and vy ~= nil and vx >= 0 and vy >= 0 and vx < 3000 and vy < 2000 then
			x = vx
			y = vy
		end
	end

	table.insert(loaded, {
		id            = id,
		name          = name,
		noto          = noto,
		locked        = locked,
		collapsed     = collapsed,
		sortByDist    = sortByDist,
		maxLimit      = maxLimit,
		showFollowers = false,
		enabled       = enabled,
		x             = x,
		y             = y,
		scalePct      = scalePct,
		borderColor   = borderColor,
		priority      = priority,
		columns       = columns,
	})
end

function MobilesOnScreen.LoadDocksConfig()
	local defScale = (MobileHealthBar and MobileHealthBar.GetScalePct and MobileHealthBar.GetScalePct()) or 100
	local loaded = {}
	local migratingToSplit = false
	local migratingFromV2 = false

	-- Priority 1: Per-dock split keys (ArtemisMoS_DockCount + ArtemisMoS_Dock_1..N)
	local splitCount = (Interface and Interface.LoadNumber and tonumber(Interface.LoadNumber("ArtemisMoS_DockCount", 0))) or 0
	if splitCount > 0 and Interface and Interface.LoadString then
		for i = 1, splitCount do
			local rec = Interface.LoadString("ArtemisMoS_Dock_" .. i, "")
			if type(rec) == "string" and rec ~= "" then
				ParseSingleDockRecord(rec, loaded, defScale, false)
			end
		end
	end

	-- Priority 2: Per-character mirror in ChatWindow.Settings (only when same playerId > 0)
	if #loaded == 0 then
		local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
		if playerId > 0 and ChatWindow and type(ChatWindow.Settings) == "table" and type(ChatWindow.Settings.ArtemisMoSDocksByPlayer) == "table" then
			local entry = ChatWindow.Settings.ArtemisMoSDocksByPlayer[tostring(playerId)]
			if type(entry) == "table" and tonumber(entry.playerId) == playerId and type(entry.parts) == "table" then
				for i = 1, #entry.parts do
					ParseSingleDockRecord(entry.parts[i], loaded, defScale, false)
				end
				if #loaded > 0 then
					migratingToSplit = true
				end
			end
		end
	end

	-- Priority 3: Legacy single keys (ArtemisMoS_DocksV3 -> ArtemisMoS_DocksV2 auto-migration)
	if #loaded == 0 and Interface and Interface.LoadString then
		local raw = Interface.LoadString(MobilesOnScreen.SAVE_KEY, "")
		if type(raw) ~= "string" or raw == "" then
			raw = Interface.LoadString("ArtemisMoS_DocksV2", "")
			if type(raw) == "string" and raw ~= "" then
				migratingFromV2 = true
			end
		end
		if type(raw) == "string" and raw ~= "" then
			for rec in string.gmatch(raw, "([^;]+)") do
				ParseSingleDockRecord(rec, loaded, defScale, migratingFromV2)
			end
			if #loaded > 0 then
				migratingToSplit = true
			end
		end
	end

	-- Priority 4: Defaults (mark _LoadedFromSaved = false so uninitialized defaults never overwrite saved config)
	if #loaded == 0 then
		loaded = MobilesOnScreen.GetDefaultDocks()
		MobilesOnScreen._LoadedFromSaved = false
	else
		MobilesOnScreen._LoadedFromSaved = true
	end

	MobilesOnScreen.Docks = loaded
	MobilesOnScreen.RebuildDockspotsAlias()
	if migratingToSplit or migratingFromV2 then
		MobilesOnScreen.SaveDocksConfig(true)
	end
end

function MobilesOnScreen.RebuildDockspotsAlias()
	MobilesOnScreen.Dockspots = {}
	for i = 1, #MobilesOnScreen.Docks do
		local d = MobilesOnScreen.Docks[i]
		local winName = MobilesOnScreen.GetDockWindowName(d.id)
		MobilesOnScreen.DockMobileLists[d.id] = MobilesOnScreen.DockMobileLists[d.id] or {}
		table.insert(MobilesOnScreen.Dockspots, {
			id      = d.id,
			winName = winName,
			label   = d.name,
			noto    = d.noto,
		})
	end
	if MobilesOnScreen.Docks[1] then
		MobilesOnScreen.WindowName = MobilesOnScreen.GetDockWindowName(MobilesOnScreen.Docks[1].id)
	end
end

function MobilesOnScreen.GetDockById(dockId)
	dockId = tonumber(dockId) or 0
	for i = 1, #MobilesOnScreen.Docks do
		if MobilesOnScreen.Docks[i].id == dockId then
			return MobilesOnScreen.Docks[i], i
		end
	end
	return nil, nil
end

function MobilesOnScreen.GetNextDockId()
	local maxId = 0
	for i = 1, #MobilesOnScreen.Docks do
		if (tonumber(MobilesOnScreen.Docks[i].id) or 0) > maxId then
			maxId = tonumber(MobilesOnScreen.Docks[i].id) or 0
		end
	end
	return maxId + 1
end

----------------------------------------------------------------
-- Dock Header Window Creation & Visual Refresh (3D Icon Buttons)
----------------------------------------------------------------
function MobilesOnScreen.CreateDockWindow(dock)
	if not dock then return end
	local win = MobilesOnScreen.GetDockWindowName(dock.id)
	local UI  = Artemis.UI
	local st  = MobilesOnScreen.HEADER_STYLE
	local dockScale = MobilesOnScreen.GetDockEffectiveScale(dock)

	-- Seed ArtemisPosV3 coordinates from dock.x / dock.y only if loaded from saved settings or user-modified (BUG-191)
	if (MobilesOnScreen._LoadedFromSaved == true or MobilesOnScreen._UserModifiedInSession == true) and Interface and Interface.LoadNumber and Interface.SaveNumber then
		local savedX = Interface.LoadNumber("ArtemisPosV3_" .. win .. "_X", nil)
		local savedY = Interface.LoadNumber("ArtemisPosV3_" .. win .. "_Y", nil)
		if savedX == nil or savedY == nil then
			Interface.SaveNumber("ArtemisPosV3_" .. win .. "_X", math.floor(tonumber(dock.x) or 208))
			Interface.SaveNumber("ArtemisPosV3_" .. win .. "_Y", math.floor(tonumber(dock.y) or 150))
		end
	end

	if not DoesWindowNameExist(win) then
		UI.CreateWindow({
			name       = win,
			width      = MobilesOnScreen.HEADER_W,
			height     = MobilesOnScreen.HEADER_H,
			scale      = dockScale,
			point      = "topleft",
			x          = tonumber(dock.x) or 208,
			y          = tonumber(dock.y) or 150,
			visible    = true,
			movable    = false,
			popable    = false,
			ignoreLock = true,
			savePos    = true,
			showAccent = false,
			bg         = st.BG,
			border     = st.Border,
			onLButtonDown = function(wnd, flags, x, y)
				MobilesOnScreen.OnDockHeaderLButtonDown(dock.id, wnd, flags, x, y)
			end,
			onLButtonUp = function(wnd, flags, x, y)
				MobilesOnScreen.OnDockHeaderLButtonUp(dock.id, wnd, flags, x, y)
			end,
			onRClick = function(wnd, flags, x, y)
				MobilesOnScreen.OpenDockContextMenu(dock.id)
			end,
			onMouseOver = function(wnd)
				MobilesOnScreen.OnDockHeaderMouseOver(dock.id, wnd)
			end,
			onMouseOverEnd = function(wnd)
				if MobileHealthBar and MobileHealthBar.OnMouseOverEnd then
					MobileHealthBar.OnMouseOverEnd()
				end
			end,
			-- [BUG-636] Support Ctrl+MouseWheel scale zoom directly on MobilesOnScreen dock headers (respects dock.locked)
			isScaleLocked = function()
				local curDock = MobilesOnScreen.GetDockById(dock.id)
				return (curDock and curDock.locked == true) or false
			end,
			onCtrlWheel = function(_, delta)
				local curDock = MobilesOnScreen.GetDockById(dock.id)
				if not curDock or curDock.locked == true then return end
				local steps = { 65, 70, 80, 90, 100, 110, 120, 130, 140, 150 }
				local nextPct = UI.StepChoiceValue(MobilesOnScreen.GetDockScalePct(curDock), steps, delta)
				if nextPct then
					MobilesOnScreen.ApplyDockScale(curDock.id, nextPct, true)
				end
			end,
		})

		-- BUG-147 Plan A: 1px slate outer border (#4E5868) + #0C1017 dark BG + left 2px dock-color accent line
		if DoesWindowNameExist(win .. "BG") then
			WindowClearAnchors(win .. "BG")
			WindowAddAnchor(win .. "BG", "topleft", win, "topleft", 1, 1)
			WindowAddAnchor(win .. "BG", "bottomright", win, "bottomright", -1, -1)
		end
		if DoesWindowNameExist(win .. "BGStripe") then
			WindowSetShowing(win .. "BGStripe", false)
		end
		if DoesWindowNameExist(win .. "Accent") then
			WindowSetShowing(win .. "Accent", false)
		end
		local accName = win .. "LeftAccent"
		if not DoesWindowNameExist(accName) then
			CreateWindowFromTemplate(accName, "ArtemisOverlayRectTemplate", win)
			if DoesWindowNameExist(accName) then
				WindowSetLayer(accName, Window.Layers.DEFAULT)
				WindowSetHandleInput(accName, false)
				WindowClearAnchors(accName)
				WindowAddAnchor(accName, "topleft", win, "topleft", 1, 1)
				WindowSetDimensions(accName, 2, MobilesOnScreen.HEADER_H - 2)
			end
		end

		-- 1. Left Position Lock Icon Button (x=5, y=3, w=18, h=18)
		UI.CreateIconButton(win, win .. "LockBtn", {
			icon        = dock.locked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked",
			x           = 5,
			y           = 3,
			width       = 18,
			height      = 18,
			iconSize    = 14,
			noStripe    = true,
			bg          = st.BtnBG,
			border      = st.BtnBorder,
			hoverBg     = st.BtnHover,
			hoverBorder = st.LockActiveBdr,
			tooltip     = "ドック位置・サイズをロック / 解除",
			onClick     = function()
				MobilesOnScreen.ToggleDockLock(dock.id)
			end,
			onRClick    = function()
				MobilesOnScreen.OpenDockContextMenu(dock.id)
			end,
		})

		-- 2. Target Filter Settings Icon Button (x=25, y=3, w=18, h=18)
		UI.CreateIconButton(win, win .. "FilterBtn", {
			icon        = "ui_icon_mos_filter",
			x           = 25,
			y           = 3,
			width       = 18,
			height      = 18,
			iconSize    = 14,
			noStripe    = true,
			bg          = st.FilterBG,
			border      = st.FilterBdr,
			hoverBg     = st.BtnHover,
			hoverBorder = st.BtnHoverBdr,
			tooltip     = "このドックのターゲットフィルター設定を開く",
			onClick     = function()
				MobilesOnScreen.OpenDockFilterWindow(dock.id)
			end,
			onRClick    = function()
				MobilesOnScreen.OpenDockContextMenu(dock.id)
			end,
		})

		-- 3. Centered Dock Name Label (x=45, y=3, w=93, h=18)
		UI.CreateLabel(win, win .. "Title", {
			text      = dock.name or "ターゲット",
			x         = 45,
			y         = 3,
			width     = 93,
			height    = 18,
			align     = "center",
			wordWrap  = false,
			color     = st.Text,
			fontScale = 0.70,
		})

		-- 4. Target Show / Hide Toggle Icon Button (x=140, y=3, w=18, h=18)
		UI.CreateIconButton(win, win .. "ShowToggleBtn", {
			icon        = dock.collapsed and "ui_icon_mos_hide" or "ui_icon_mos_show",
			x           = 140,
			y           = 3,
			width       = 18,
			height      = 18,
			iconSize    = 14,
			noStripe    = true,
			bg          = st.ShowActiveBG,
			border      = st.ShowActiveBdr,
			hoverBg     = st.BtnHover,
			hoverBorder = st.BtnHoverBdr,
			tooltip     = "ターゲット枠の表示 / 非表示を切り替え",
			onClick     = function()
				MobilesOnScreen.ToggleDockCollapse(dock.id)
			end,
			onRClick    = function()
				MobilesOnScreen.OpenDockContextMenu(dock.id)
			end,
		})

		-- 5. Right Drag-Resize Handle Icon Button (x=161, y=5, w=14, h=14)
		UI.CreateIconButton(win, win .. "ResizeBtn", {
			icon        = "ui_icon_size_unlocked",
			x           = MobilesOnScreen.HEADER_W - 19,
			y           = 5,
			width       = 14,
			height      = 14,
			iconSize    = 11,
			noStripe    = true,
			bg          = st.ResizeBG,
			border      = st.ResizeBdr,
			hoverBg     = st.BtnHover,
			hoverBorder = st.BtnHoverBdr,
			tooltip     = "ドラッグしてドックと移動ターゲット枠のサイズを変更",
			onMouseDown = function()
				MobilesOnScreen.BeginDockResize(dock.id)
			end,
			onRClick    = function()
				MobilesOnScreen.OpenDockContextMenu(dock.id)
			end,
		})

		if SnapUtils and SnapUtils.SnappableWindows then
			SnapUtils.SnappableWindows[win] = true
		end
	end

	if Artemis.UI and Artemis.UI.SetWindowScale then
		Artemis.UI.SetWindowScale(win, dockScale, true)
	end
	MobilesOnScreen.RefreshDockVisuals(dock.id)
end

function MobilesOnScreen.DestroyDockWindow(dockId)
	local win = MobilesOnScreen.GetDockWindowName(dockId)
	if SnapUtils and SnapUtils.SnappableWindows then
		SnapUtils.SnappableWindows[win] = nil
	end
	if Artemis.UI then
		if Artemis.UI.Windows then Artemis.UI.Windows[win] = nil end
		if Artemis.UI.Buttons then
			Artemis.UI.Buttons[win .. "LockBtn"] = nil
			Artemis.UI.Buttons[win .. "FilterBtn"] = nil
			Artemis.UI.Buttons[win .. "ShowToggleBtn"] = nil
			Artemis.UI.Buttons[win .. "ResizeBtn"] = nil
			Artemis.UI.Buttons[win .. "CollapseBtn"] = nil
		end
		if Artemis.UI.Labels then
			Artemis.UI.Labels[win .. "Title"] = nil
		end
	end
	if DoesWindowNameExist(win) then
		DestroyWindow(win)
	end
end

function MobilesOnScreen.RefreshDockTitle(dock)
	if not dock then return end
	local win = MobilesOnScreen.GetDockWindowName(dock.id)
	local titleLbl = win .. "Title"
	if not DoesWindowNameExist(titleLbl) then return end

	local st = MobilesOnScreen.HEADER_STYLE
	local displayStr = tostring(dock.name or "ターゲット")
	if dock.showFollowers then
		local curF = 0
		local maxF = 5
		if WindowData and WindowData.PlayerStatus then
			curF = tonumber(WindowData.PlayerStatus.Followers) or 0
			local mf = tonumber(WindowData.PlayerStatus.MaxFollowers) or 0
			if mf > 0 then maxF = mf end
		end
		displayStr = string.format("%s [%d/%d]", displayStr, curF, maxF)
	end
	if WindowUtils and WindowUtils.FitTextToLabel then
		WindowUtils.FitTextToLabel(titleLbl, Artemis.W(displayStr))
	else
		LabelSetText(titleLbl, Artemis.W(displayStr))
	end
	local titleCol = dock.collapsed and st.TextHidden or st.Text
	LabelSetTextColor(titleLbl, titleCol.r, titleCol.g, titleCol.b)
end

function MobilesOnScreen.RefreshDockVisuals(dockId)
	local dock = MobilesOnScreen.GetDockById(dockId)
	if not dock then return end
	local win = MobilesOnScreen.GetDockWindowName(dock.id)
	if not DoesWindowNameExist(win) then return end

	local UI = Artemis.UI
	local st = MobilesOnScreen.HEADER_STYLE
	local showAll = GetHUDSetting("ShowMobilesOnScreen", true) and not MobilesOnScreen.Hidden
	local visible = showAll and (dock.enabled ~= false)
	if WindowGetShowing(win) ~= visible then
		WindowSetShowing(win, visible)
	end

	-- BUG-147 Plan A: Fixed #0C1017 dark BG + 1px #4E5868 slate frame + left 2px dock-color accent line
	local accentCol = MobilesOnScreen.GetDockLeftAccentColor(dock)
	UI.ApplyStyle(win .. "BG", st.BG)
	UI.ApplyStyle(win .. "Border", st.Border)
	if DoesWindowNameExist(win .. "LeftAccent") then
		UI.ApplyStyle(win .. "LeftAccent", accentCol)
		WindowSetShowing(win .. "LeftAccent", true)
	end
	if DoesWindowNameExist(win .. "BGStripe") then
		WindowSetShowing(win .. "BGStripe", false)
	end
	if DoesWindowNameExist(win .. "Accent") then
		WindowSetShowing(win .. "Accent", false)
	end

	-- Update 3D Filter icon button (enforce fixed non-themed style)
	if UI.UpdateIconButton and DoesWindowNameExist(win .. "FilterBtn") then
		UI.UpdateIconButton(win .. "FilterBtn", {
			bg     = st.FilterBG,
			border = st.FilterBdr,
		})
	end

	-- Update 3D Lock icon button
	if UI.UpdateIconButton and DoesWindowNameExist(win .. "LockBtn") then
		UI.UpdateIconButton(win .. "LockBtn", {
			icon    = dock.locked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked",
			bg      = dock.locked and st.LockActiveBG or st.BtnBG,
			border  = dock.locked and st.LockActiveBdr or st.BtnBorder,
			tooltip = dock.locked
				and "位置ロック中（クリックで位置・サイズ変更を解除）"
				or  "位置ロック解除中（クリックで位置・サイズを固定）",
		})
	end

	-- Update 3D Target Show/Hide toggle icon button
	if UI.UpdateIconButton and DoesWindowNameExist(win .. "ShowToggleBtn") then
		UI.UpdateIconButton(win .. "ShowToggleBtn", {
			icon    = dock.collapsed and "ui_icon_mos_hide" or "ui_icon_mos_show",
			bg      = dock.collapsed and st.HideActiveBG or st.ShowActiveBG,
			border  = dock.collapsed and st.HideActiveBdr or st.ShowActiveBdr,
			tooltip = dock.collapsed
				and "ターゲット枠を非表示中（クリックで再表示する）"
				or  "ターゲット枠を表示中（クリックで非表示にする）",
		})
	end

	-- Hide resize handle while dock position is locked
	if DoesWindowNameExist(win .. "ResizeBtn") then
		if UI.UpdateIconButton then
			UI.UpdateIconButton(win .. "ResizeBtn", {
				bg     = st.ResizeBG,
				border = st.ResizeBdr,
			})
		end
		WindowSetShowing(win .. "ResizeBtn", visible and (not dock.locked))
	end

	MobilesOnScreen.RefreshDockTitle(dock)
end

function MobilesOnScreen.SetDockBorderColor(dockId, colorId)
	local dock = MobilesOnScreen.GetDockById(dockId)
	if not dock then return end
	dock.borderColor = MobilesOnScreen.NormalizeBorderColorId(colorId, "slate")
	MobilesOnScreen.RefreshDockVisuals(dock.id)
	MobilesOnScreen.SaveDocksConfig()
end

function MobilesOnScreen.ApplyTheme()
	-- Docks are 100% immune to UI Gump Themes; re-assert fixed dark interior & 16-color frame
	MobilesOnScreen.RefreshLockAndCollapseVisuals()
end

function MobilesOnScreen.RefreshLockAndCollapseVisuals()
	for i = 1, #MobilesOnScreen.Docks do
		MobilesOnScreen.RefreshDockVisuals(MobilesOnScreen.Docks[i].id)
	end
end

function MobilesOnScreen.ApplyScaleToDocks(targetScale)
	local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local pct = ClampScalePct(((tonumber(targetScale) or baseScale) / baseScale) * 100)
	MobilesOnScreen.SetAllDocksScalePct(pct)
end

function MobilesOnScreen.SetAllDocksScalePct(pct)
	local clamped = ClampScalePct(pct)
	for i = 1, #MobilesOnScreen.Docks do
		MobilesOnScreen.ApplyDockScale(MobilesOnScreen.Docks[i].id, clamped, false)
	end
	MobilesOnScreen.SaveDocksConfig()
end

function MobilesOnScreen.GetPrimarySortByDistance()
	if MobilesOnScreen.Docks and MobilesOnScreen.Docks[1] ~= nil then
		return MobilesOnScreen.Docks[1].sortByDist == true
	end
	return GetHUDSetting("MoSSortByDistance", false) == true
end

function MobilesOnScreen.SetAllDocksSortByDistance(sortOn)
	local flag = (sortOn == true)
	SetHUDSetting("MoSSortByDistance", flag)
	for i = 1, #MobilesOnScreen.Docks do
		MobilesOnScreen.Docks[i].sortByDist = flag
	end
	MobilesOnScreen.SaveDocksConfig()
	MobilesOnScreen.ScanAndDockMobiles(true)
end

----------------------------------------------------------------
-- Header Mouse Handlers: Move Drag, Synchronized Resize Drag & Lock
----------------------------------------------------------------
function MobilesOnScreen.EnsureInteractionListener()
	local lWin = MobilesOnScreen.LISTENER_WIN
	if not DoesWindowNameExist(lWin) then
		CreateWindowFromTemplate(lWin, "ArtemisCardTemplate", "Root")
		WindowSetDimensions(lWin, 1, 1)
		WindowSetAlpha(lWin, 0.0)
		if WindowSetHandleInput then
			WindowSetHandleInput(lWin, false)
		end
	end
	WindowSetShowing(lWin, true)
	return lWin
end

function MobilesOnScreen.RegisterGlobalMouseUp()
	local lWin = MobilesOnScreen.EnsureInteractionListener()
	if SystemData and SystemData.Events and SystemData.Events.L_BUTTON_UP_PROCESSED then
		WindowUnregisterEventHandler(lWin, SystemData.Events.L_BUTTON_UP_PROCESSED)
		WindowRegisterEventHandler(lWin, SystemData.Events.L_BUTTON_UP_PROCESSED, "MobilesOnScreen.OnInteractionMouseUp")
	end
end

function MobilesOnScreen.UnregisterGlobalMouseUp()
	local lWin = MobilesOnScreen.LISTENER_WIN
	if DoesWindowNameExist(lWin) and SystemData and SystemData.Events and SystemData.Events.L_BUTTON_UP_PROCESSED then
		WindowUnregisterEventHandler(lWin, SystemData.Events.L_BUTTON_UP_PROCESSED)
	end
end

-- [BUG-052] Raise a dock header and all its visible docked sibling bars together in DEFAULT layer
function MobilesOnScreen.BringDockGroupToFront(dockId)
	local UI = Artemis and Artemis.UI
	if not UI or not UI.RaiseWindowInDefaultLayer then
		return
	end
	local dockWin = MobilesOnScreen.GetDockWindowName(dockId)
	if DoesWindowNameExist(dockWin) and WindowGetShowing(dockWin) then
		UI.RaiseWindowInDefaultLayer(dockWin)
	end
	local list = MobilesOnScreen.DockMobileLists and MobilesOnScreen.DockMobileLists[dockId]
	if list and MobileHealthBar and MobileHealthBar.GetWindowName then
		for i = 1, #list do
			local mobId = list[i]
			if mobId and MobileHealthBar.Handled[mobId] == false then
				local barWin = MobileHealthBar.GetWindowName(mobId)
				if DoesWindowNameExist(barWin) and WindowGetShowing(barWin) then
					UI.RaiseWindowInDefaultLayer(barWin)
				end
			end
		end
	end
end

function MobilesOnScreen.BringDockForMobileToFront(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 or not MobilesOnScreen.DockMobileLists then
		return
	end
	for dockId, list in pairs(MobilesOnScreen.DockMobileLists) do
		if type(list) == "table" then
			for i = 1, #list do
				if list[i] == mobileId then
					MobilesOnScreen.BringDockGroupToFront(dockId)
					return
				end
			end
		end
	end
end

function MobilesOnScreen.OnDockHeaderLButtonDown(dockId, wnd, flags, x, y)
	local dock = MobilesOnScreen.GetDockById(dockId)
	if not dock then
		return
	end
	MobilesOnScreen.BringDockGroupToFront(dock.id)
	if dock.locked then
		return
	end
	local win = MobilesOnScreen.GetDockWindowName(dock.id)
	if not DoesWindowNameExist(win) then return end

	MobilesOnScreen._MovingDockId = dock.id
	WindowSetMoving(win, true)
	if SnapUtils and SnapUtils.StartWindowSnap and SnapUtils.CurWindow ~= win then
		pcall(SnapUtils.StartWindowSnap, win)
	end
	MobilesOnScreen.RegisterGlobalMouseUp()
end

function MobilesOnScreen.OnDockHeaderLButtonUp(dockId, wnd, flags, x, y)
	local dock = MobilesOnScreen.GetDockById(dockId)
	local win = MobilesOnScreen.GetDockWindowName(dockId)
	if DoesWindowNameExist(win) then
		WindowSetMoving(win, false)
		if Artemis.UI and Artemis.UI.SaveWindowPos then
			Artemis.UI.SaveWindowPos(win)
		end
	end
	if dock then
		MobilesOnScreen.SyncDockPositionFromScreen(dock)
	end
	MobilesOnScreen._MovingDockId = nil
	if not MobilesOnScreen._ResizeState then
		MobilesOnScreen.UnregisterGlobalMouseUp()
	end
	MobilesOnScreen.HandleAnchors(true)
	MobilesOnScreen.SaveDocksConfig()
end

function MobilesOnScreen.BeginDockResize(dockId)
	local dock = MobilesOnScreen.GetDockById(dockId)
	if not dock or dock.locked then
		return
	end
	local win = MobilesOnScreen.GetDockWindowName(dock.id)
	if not DoesWindowNameExist(win) or not WindowGetScreenPosition then
		return
	end

	WindowSetMoving(win, false)
	local sx, sy = WindowGetScreenPosition(win)
	if not sx or not sy then return end

	local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local ux = math.floor((sx / uiScale) + 0.5)
	local uy = math.floor((sy / uiScale) + 0.5)

	-- Pin dock top-left anchor so drag-resizing scales smoothly from its top-left corner
	WindowClearAnchors(win)
	WindowAddAnchor(win, "topleft", "Root", "topleft", ux, uy)
	dock.x = ux
	dock.y = uy

	local startPct = MobilesOnScreen.GetDockScalePct(dock)
	local effScale = MobilesOnScreen.GetDockEffectiveScale(dock)
	local mx = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.x))
		or (sx + MobilesOnScreen.HEADER_W * effScale)
	local my = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y))
		or (sy + MobilesOnScreen.HEADER_H * effScale)

	MobilesOnScreen._ResizeState = {
		dockId   = dock.id,
		winName  = win,
		startMX  = mx,
		startMY  = my,
		startPct = startPct,
		livePct  = startPct,
		uiScale  = uiScale,
	}

	MobilesOnScreen.RegisterGlobalMouseUp()
	if Artemis.Scheduler then
		Artemis.Scheduler.Register("MoSDockResizeDrag", "frame", MobilesOnScreen.OnResizeDragTick)
	end
end

function MobilesOnScreen.OnResizeDragTick()
	local rs = MobilesOnScreen._ResizeState
	if not rs then
		if Artemis.Scheduler then
			Artemis.Scheduler.Unregister("MoSDockResizeDrag")
		end
		return
	end
	local dock = MobilesOnScreen.GetDockById(rs.dockId)
	if not dock or not DoesWindowNameExist(rs.winName) or not WindowGetShowing(rs.winName) then
		MobilesOnScreen.OnInteractionMouseUp()
		return
	end

	local mx = SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.x)
	local my = SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y)
	if not mx or not my then return end

	local spanPx = math.max(140, MobilesOnScreen.HEADER_W * rs.uiScale)
	local dxPct = ((mx - rs.startMX) / spanPx) * 100.0
	local dyPct = ((my - rs.startMY) / spanPx) * 100.0
	local deltaPct = (math.abs(dxPct) >= math.abs(dyPct)) and dxPct or dyPct
	local nextPct = ClampScalePct(rs.startPct + deltaPct)

	if nextPct ~= rs.livePct then
		rs.livePct = nextPct
		MobilesOnScreen.ApplyDockScale(rs.dockId, nextPct, false)
	end
end

function MobilesOnScreen.OnInteractionMouseUp()
	MobilesOnScreen.UnregisterGlobalMouseUp()
	if Artemis.Scheduler then
		Artemis.Scheduler.Unregister("MoSDockResizeDrag")
	end

	local didChange = false
	if MobilesOnScreen._MovingDockId then
		local moveId = MobilesOnScreen._MovingDockId
		MobilesOnScreen._MovingDockId = nil
		local dock = MobilesOnScreen.GetDockById(moveId)
		local win = MobilesOnScreen.GetDockWindowName(moveId)
		if DoesWindowNameExist(win) then
			WindowSetMoving(win, false)
			if Artemis.UI and Artemis.UI.SaveWindowPos then
				Artemis.UI.SaveWindowPos(win)
			end
		end
		if dock then
			MobilesOnScreen.SyncDockPositionFromScreen(dock)
		end
		didChange = true
	end

	if MobilesOnScreen._ResizeState then
		local rs = MobilesOnScreen._ResizeState
		MobilesOnScreen._ResizeState = nil
		MobilesOnScreen.ApplyDockScale(rs.dockId, rs.livePct, true)
		if Artemis.UI and Artemis.UI.SaveWindowPos and DoesWindowNameExist(rs.winName) then
			Artemis.UI.SaveWindowPos(rs.winName)
		end
		didChange = false -- ApplyDockScale(..., true) already saved config
	end

	if didChange then
		MobilesOnScreen.SaveDocksConfig()
	end
end

function MobilesOnScreen.OnDockHeaderMouseOver(dockId, wnd)
	if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.Hide then
		Artemis.MobileArrow.Hide(nil, "mhb")
	end
	local dock = MobilesOnScreen.GetDockById(dockId)
	if not dock then return end
	local W = (Artemis and Artemis.W) or StringToWString
	local TF = Artemis.TargetFilter
	local isEn = IsEnglishMode()
	local filterSummary = (TF and TF.DescribeNoto and TF.DescribeNoto(dock.noto)) or (isEn and "Custom" or "カスタム")
	local scalePct = MobilesOnScreen.GetDockScalePct(dock)
	local frameColEntry = MobilesOnScreen.GetDockFrameColor(dock)
	local list = MobilesOnScreen.DockMobileLists[dock.id] or {}
	local maxLim = math.max(1, tonumber(dock.maxLimit) or 8)
	local shownCnt = 0
	if not dock.collapsed then
		for i = 1, #list do
			if MobileHealthBar and MobileHealthBar.Handled[list[i]] == false then
				shownCnt = shownCnt + 1
			end
		end
		if shownCnt > maxLim then shownCnt = maxLim end
	end
	local rank, totalDocks, higherDup, anyDup = MobilesOnScreen.GetDockPriorityInfo(dock.id)
	local dupPartner = higherDup or anyDup

	local titleStr, bodyStr
	if isEn then
		local lockStr = dock.locked and "Locked" or "Movable / Resizable"
		local visStr = dock.collapsed and "Collapsed (not claiming)" or string.format("Showing %d / %d", shownCnt, maxLim)
		local prioStr = dock.collapsed
			and string.format("Priority: #%d / %d (Collapsed - released to open docks)", rank, math.max(1, totalDocks))
			or  string.format("Priority: #%d / %d", rank, math.max(1, totalDocks))
		local dupWarn = ""
		if higherDup then
			dupWarn = string.format("\n⚠ Conflicts with '%s' (identical filter — edit or delete recommended)", tostring(higherDup.name))
		elseif dupPartner then
			dupWarn = string.format("\n⚠ Identical filter with lower dock '%s'", tostring(dupPartner.name))
		end
		titleStr = "Mobiles On Screen Dock: " .. tostring(dock.name)
		bodyStr = "Filter: " .. filterSummary
			.. "\n" .. prioStr
			.. dupWarn
			.. "\nFrame Color: " .. tostring(frameColEntry.name or "Slate")
			.. "\nTarget Bars: " .. visStr .. (dock.sortByDist and " (Nearest First)" or "")
			.. "\nScale: " .. tostring(scalePct) .. "% (" .. lockStr .. ")"
			.. "\n\n[Lock Icon] Toggle Position Lock  [Filter Icon] Edit Filter"
			.. "\n[Eye Icon] Show / Hide Bars  [Ctrl+Wheel / Handle] Resize"
			.. "\n[Left-Drag Bar] Pull Out ([X] to Redock)"
			.. "\n[Right-Click] Rename, Color, Layout, Add / Delete Dock, Priority"
	else
		local lockStr = dock.locked and "ロック中" or "移動・リサイズ可"
		local visStr = dock.collapsed and "折りたたみ中 (非占有)" or string.format("表示中: %d / %d 件", shownCnt, maxLim)
		local prioStr = dock.collapsed
			and string.format("優先度: #%d / %d (折りたたみ中は他ドックへ解放)", rank, math.max(1, totalDocks))
			or  string.format("優先度: #%d / %d", rank, math.max(1, totalDocks))
		local dupWarn = ""
		if higherDup then
			dupWarn = string.format("\n⚠『%s』と同一フィルターのため表示が競合しています（フィルター変更または削除を推奨）", tostring(higherDup.name))
		elseif dupPartner then
			dupWarn = string.format("\n⚠ 下位ドック『%s』とフィルターが重複しています", tostring(dupPartner.name))
		end
		titleStr = "移動ターゲットドック: " .. tostring(dock.name)
		bodyStr = "適用フィルター: " .. filterSummary
			.. "\n" .. prioStr
			.. dupWarn
			.. "\n枠の色: " .. tostring(frameColEntry.name or "標準スレート") .. " (テーマ非干渉)"
			.. "\nターゲット枠: " .. visStr .. (dock.sortByDist and " (距離順)" or "")
			.. "\n表示サイズ: " .. tostring(scalePct) .. "% (" .. lockStr .. ")"
			.. "\n\n[左アイコン] 位置ロック切替  [フィルターアイコン] 条件編集"
			.. "\n[目アイコン] ターゲット枠の表示/非表示  [Ctrl+ホイール / 右下] サイズ変更"
			.. "\n[バー左ドラッグ] 引き抜き配置（[X]で元ドックへ戻す）"
			.. "\n[右クリック] 枠色・名前・1列/2列・優先順位・追加・削除"
	end

	if ItemProperties and ItemProperties.SetActiveItem then
		ItemProperties.SetActiveItem({
			windowName = wnd,
			itemId     = 6200 + (tonumber(dock.id) or 1),
			itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
			title      = W(titleStr),
			body       = W(bodyStr),
		})
	end
end

function MobilesOnScreen.ToggleDockLock(dockId)
	local dock = MobilesOnScreen.GetDockById(dockId)
	if not dock then return end
	dock.locked = not dock.locked
	local win = MobilesOnScreen.GetDockWindowName(dock.id)
	if dock.locked and DoesWindowNameExist(win) then
		WindowSetMoving(win, false)
	end
	MobilesOnScreen.RefreshDockVisuals(dock.id)
	MobilesOnScreen.SaveDocksConfig()
end

function MobilesOnScreen.ToggleDockCollapse(dockId)
	local dock = MobilesOnScreen.GetDockById(dockId)
	if not dock then return end
	dock.collapsed = not dock.collapsed
	MobilesOnScreen.RefreshDockVisuals(dock.id)
	MobilesOnScreen.SaveDocksConfig()
	-- BUG-204 Rule 5: Immediately release/reclaim mobiles on collapse toggle so open docks receive freed targets
	MobilesOnScreen.ScanAndDockMobiles(true)
end

function MobilesOnScreen.ToggleLock()
	if MobilesOnScreen.Docks[1] then
		MobilesOnScreen.ToggleDockLock(MobilesOnScreen.Docks[1].id)
	end
end

function MobilesOnScreen.ToggleCollapse()
	if MobilesOnScreen.Docks[1] then
		MobilesOnScreen.ToggleDockCollapse(MobilesOnScreen.Docks[1].id)
	end
end

----------------------------------------------------------------
-- Filter Editor, Duplicate Guard & Rename Modal Dialog for Docks
----------------------------------------------------------------
function MobilesOnScreen.CloseDuplicateFilterDialog()
	local win = MobilesOnScreen.DUP_DIALOG_WIN
	local UI = Artemis.UI
	if UI then
		if UI.Windows then UI.Windows[win] = nil end
		if UI.Labels then
			UI.Labels[win .. "Title"] = nil
			UI.Labels[win .. "Body"] = nil
		end
		if UI.Dividers then
			UI.Dividers[win .. "Div"] = nil
		end
		if UI.Buttons then
			UI.Buttons[win .. "CloseBtn"] = nil
			UI.Buttons[win .. "ReviewBtn"] = nil
			UI.Buttons[win .. "MergeBtn"] = nil
			UI.Buttons[win .. "CancelBtn"] = nil
		end
	end
	if DoesWindowNameExist(win) then
		DestroyWindow(win)
	end
end

function MobilesOnScreen.OpenDuplicateFilterDialog(dockId, dupDock, pendingNoto)
	local dock = MobilesOnScreen.GetDockById(dockId)
	if not dock or not dupDock then return end
	local UI = Artemis.UI
	if not UI then return end
	local isEn = IsEnglishMode()
	local win = MobilesOnScreen.DUP_DIALOG_WIN
	local T = (Artemis.Config and Artemis.Config.Theme) or {}
	local colPrimary = T.TextPrimary or { r = 241, g = 245, b = 249 }
	local colSecondary = T.TextSecondary or { r = 180, g = 192, b = 210 }
	local canMerge = (#MobilesOnScreen.Docks > 1)

	MobilesOnScreen.CloseDuplicateFilterDialog()

	local W_W = 432
	local W_H = canMerge and 216 or 178

	UI.CreateWindow({
		name       = win,
		width      = W_W,
		height     = W_H,
		point      = "center",
		x          = 0,
		y          = 0,
		visible    = true,
		movable    = true,
		ignoreLock = true,
		savePos    = false,
		layer      = "overlay",
	})

	UI.CreateLabel(win, win .. "Title", {
		text      = isEn and "Duplicate Filter Detected" or "⚠ 同一フィルターのドックが既に存在します",
		x         = 16,
		y         = 10,
		width     = W_W - 52,
		height    = 22,
		color     = colPrimary,
		fontScale = 0.84,
	})

	UI.CreateButton(win, win .. "CloseBtn", {
		text      = "X",
		x         = W_W - 32,
		y         = 8,
		width     = 24,
		height    = 22,
		style     = "danger",
		noStripe  = true,
		fontScale = 0.75,
		tooltip   = isEn and "Close" or "閉じる",
		onClick   = function()
			MobilesOnScreen.CloseDuplicateFilterDialog()
		end,
	})

	UI.CreateDivider(win, win .. "Div", {
		x      = 12,
		y      = 36,
		width  = W_W - 24,
		height = 1,
	})

	local bodyText = isEn
		and string.format("The filter you tried to save is identical to existing dock '%s'.\nMobiles are routed exclusively to the higher-priority dock, so duplicate docks remain empty.", tostring(dupDock.name))
		or  string.format("保存しようとした条件は既存ドック『%s』と完全同一です。\n同一条件のドックを並べてもモブは上位側のみに表示されます。", tostring(dupDock.name))

	UI.CreateLabel(win, win .. "Body", {
		text      = bodyText,
		x         = 18,
		y         = 46,
		width     = W_W - 36,
		height    = 62,
		color     = colSecondary,
		fontScale = 0.76,
		wordWrap  = true,
	})

	local btnY = 116
	UI.CreateButton(win, win .. "ReviewBtn", {
		text      = isEn and "Review Filter Settings (Recommended)" or "フィルター設定を見直す（推奨）",
		x         = 18,
		y         = btnY,
		width     = W_W - 36,
		height    = 28,
		style     = "primary",
		noStripe  = true,
		fontScale = 0.78,
		tooltip   = isEn and "Re-open filter settings to adjust conditions" or "フィルター設定画面を開き直して条件を調整します",
		onClick   = function()
			MobilesOnScreen.CloseDuplicateFilterDialog()
			MobilesOnScreen.OpenDockFilterWindow(dock.id, pendingNoto)
		end,
	})

	if canMerge then
		btnY = btnY + 34
		UI.CreateButton(win, win .. "MergeBtn", {
			text      = isEn
				and string.format("Merge into '%s' (Delete This Dock)", tostring(dupDock.name))
				or  string.format("既存ドック『%s』へ統合（このドックを削除）", tostring(dupDock.name)),
			x         = 18,
			y         = btnY,
			width     = W_W - 36,
			height    = 28,
			style     = "danger",
			noStripe  = true,
			fontScale = 0.76,
			tooltip   = isEn and "Delete this duplicate dock and highlight the existing one" or "このドックを削除して既存ドック1本に統合します",
			onClick   = function()
				local targetDupId = dupDock.id
				MobilesOnScreen.CloseDuplicateFilterDialog()
				MobilesOnScreen.DeleteDock(dock.id)
				MobilesOnScreen.FlashDockHeader(targetDupId)
			end,
		})
	end

	UI.CreateButton(win, win .. "CancelBtn", {
		text      = isEn and "Cancel (Keep Previous Filter)" or "キャンセル（元の条件を維持）",
		x         = W_W - 196,
		y         = W_H - 34,
		width     = 178,
		height    = 24,
		style     = "ghost",
		noStripe  = true,
		fontScale = 0.74,
		tooltip   = isEn and "Cancel without saving changes" or "変更を保存せず閉じます",
		onClick   = function()
			MobilesOnScreen.CloseDuplicateFilterDialog()
		end,
	})
end

function MobilesOnScreen.OpenDockFilterWindow(dockId, initialNotoOverride)
	local dock = MobilesOnScreen.GetDockById(dockId)
	if not dock then return end
	if not Artemis.TargetFilter or not Artemis.TargetFilter.Open then
		return
	end
	local isEn = IsEnglishMode()
	local _, _, higherDup, anyDup = MobilesOnScreen.GetDockPriorityInfo(dock.id)
	local conflictDock = higherDup or anyDup
	local subStr
	if conflictDock then
		subStr = isEn
			and string.format("⚠ Identical filter to '%s' — edit or delete recommended", tostring(conflictDock.name))
			or  string.format("⚠ 『%s』と同一フィルターのため競合中（変更または削除を推奨）", tostring(conflictDock.name))
	else
		subStr = isEn
			and "Select targets to display in this dock (no count/distance limit)"
			or  "このドックに自動表示する対象を選択してください（数量・距離指定なし）"
	end

	Artemis.TargetFilter.Open({
		title      = isEn
			and ("Mobiles Dock [" .. tostring(dock.name) .. "] Filter Settings")
			or  ("移動ターゲットドック [" .. tostring(dock.name) .. "] フィルター設定"),
		subtitle   = subStr,
		notoString = initialNotoOverride or dock.noto,
		showCount  = false,
		onSave     = function(newNoto)
			local normNoto = NormalizeNoto25(newNoto)
			local dup = MobilesOnScreen.FindDuplicateFilterDock(normNoto, dock.nameFilter, dock.id)
			if dup then
				MobilesOnScreen.OpenDuplicateFilterDialog(dock.id, dup, normNoto)
				return
			end
			dock.noto = normNoto
			MobilesOnScreen.RebuildDockspotsAlias()
			MobilesOnScreen.RefreshDockVisuals(dock.id)
			MobilesOnScreen.SaveDocksConfig()
			MobilesOnScreen.ExplicitlyClosed = {}
			MobilesOnScreen.ScanAndDockMobiles(true)
		end,
	})
end

function MobilesOnScreen.CloseRenameDialog()
	local win = MobilesOnScreen.RENAME_WIN
	local UI = Artemis.UI
	if UI then
		if UI.Windows then UI.Windows[win] = nil end
		if UI.Labels then
			UI.Labels[win .. "HeaderTitle"] = nil
			UI.Labels[win .. "InputLbl"] = nil
			UI.Labels[win .. "PresetLbl"] = nil
			UI.Labels[win .. "ColorLbl"] = nil
		end
		if UI.Dividers then
			UI.Dividers[win .. "HeaderDiv"] = nil
		end
		if DoesWindowNameExist(win .. "EditBoxInput") then
			WindowAssignFocus(win .. "EditBoxInput", false)
		end
		if UI.Edits then
			UI.Edits[win .. "EditBoxInput"] = nil
		end
		if UI.Buttons then
			UI.Buttons[win .. "CloseBtn"] = nil
			UI.Buttons[win .. "CancelBtn"] = nil
			UI.Buttons[win .. "SaveBtn"] = nil
			for i = 1, 8 do
				UI.Buttons[win .. "Preset_" .. tostring(i)] = nil
			end
			for i = 1, 16 do
				UI.Buttons[win .. "ColorSw_" .. tostring(i)] = nil
			end
		end
	end
	if DoesWindowNameExist(win) then
		DestroyWindow(win)
	end
end

function MobilesOnScreen.OpenRenameDialog(dockId)
	local dock = MobilesOnScreen.GetDockById(dockId)
	if not dock then return end
	local UI = Artemis.UI
	local win = MobilesOnScreen.RENAME_WIN
	local T = (Artemis.Config and Artemis.Config.Theme) or {}
	local colPrimary = T.TextPrimary or { r = 241, g = 245, b = 249 }
	local colSecondary = T.TextSecondary or { r = 160, g = 174, b = 192 }

	MobilesOnScreen.CloseRenameDialog()

	local W_W = 384
	local W_H = 312
	local selectedColorId = MobilesOnScreen.NormalizeBorderColorId(dock.borderColor, "slate")

	UI.CreateWindow({
		name       = win,
		width      = W_W,
		height     = W_H,
		point      = "center",
		x          = 0,
		y          = 0,
		visible    = true,
		movable    = true,
		ignoreLock = true,
		savePos    = false,
	})

	UI.CreateLabel(win, win .. "HeaderTitle", {
		text      = "ドックの名前・枠色を変更",
		x         = 16,
		y         = 10,
		width     = W_W - 56,
		height    = 22,
		color     = colPrimary,
		fontScale = 0.84,
	})

	UI.CreateButton(win, win .. "CloseBtn", {
		text      = "X",
		x         = W_W - 32,
		y         = 8,
		width     = 24,
		height    = 22,
		style     = "danger",
		fontScale = 0.75,
		onClick   = function()
			MobilesOnScreen.CloseRenameDialog()
		end,
	})

	UI.CreateDivider(win, win .. "HeaderDiv", {
		x      = 12,
		y      = 36,
		width  = W_W - 24,
		height = 1,
	})

	local function commitRename()
		local rawW = UI.GetEditBoxText(win .. "EditBox")
		local utf8Str = (Artemis and Artemis.S and Artemis.S(rawW)) or tostring(rawW or "")
		dock.name = SanitizeDockName(utf8Str)
		dock.borderColor = MobilesOnScreen.NormalizeBorderColorId(selectedColorId, "slate")
		MobilesOnScreen.RebuildDockspotsAlias()
		MobilesOnScreen.RefreshDockVisuals(dock.id)
		MobilesOnScreen.SaveDocksConfig()
		MobilesOnScreen.CloseRenameDialog()
	end

	UI.CreateLabel(win, win .. "InputLbl", {
		text      = "ドック名:",
		x         = 18,
		y         = 52,
		width     = 70,
		height    = 22,
		color     = colPrimary,
		fontScale = 0.78,
	})

	UI.CreateEditBox(win, win .. "EditBox", {
		x         = 88,
		y         = 48,
		width     = W_W - 106,
		height    = 26,
		text      = tostring(dock.name or ""),
		template  = "ArtemisCrispEditBoxTemplate",
		font      = "UO_Chat_UMEGOTHIC_13pt",
		onEnter   = function()
			commitRename()
		end,
		onEscape  = function()
			MobilesOnScreen.CloseRenameDialog()
		end,
	})

	UI.CreateLabel(win, win .. "PresetLbl", {
		text      = "クイック名プリセット:",
		x         = 18,
		y         = 84,
		width     = 220,
		height    = 18,
		color     = colSecondary,
		fontScale = 0.72,
	})

	local presetNames = { "default", "赤・オレンジ", "モンスター・敵対", "味方・青・緑", "プレイヤーのみ" }
	local px = 18
	local py = 104
	for i = 1, #presetNames do
		local pName = presetNames[i]
		local btnW = (i == 3 or i == 5) and 112 or 90
		if px + btnW > W_W - 16 then
			px = 18
			py = py + 28
		end
		UI.CreateButton(win, win .. "Preset_" .. tostring(i), {
			text      = pName,
			x         = px,
			y         = py,
			width     = btnW,
			height    = 24,
			style     = "ghost",
			fontScale = 0.72,
			onClick   = function()
				UI.SetEditBoxText(win .. "EditBox", pName)
			end,
		})
		px = px + btnW + 6
	end

	local palette = MobilesOnScreen.GetFramePalette()
	local curPal = MobilesOnScreen.GetDockFrameColor(selectedColorId)
	UI.CreateLabel(win, win .. "ColorLbl", {
		text      = "ドックの枠色 (16色): " .. tostring(curPal.name or ""),
		x         = 18,
		y         = 168,
		width     = W_W - 36,
		height    = 18,
		color     = colPrimary,
		fontScale = 0.74,
	})

	local function refreshColorSwatches()
		local activeEntry = MobilesOnScreen.GetDockFrameColor(selectedColorId)
		UI.SetText(win .. "ColorLbl", "ドックの枠色 (16色): " .. tostring(activeEntry.name or ""))
		for i = 1, #palette do
			local p = palette[i]
			local swBtn = win .. "ColorSw_" .. tostring(i)
			if DoesWindowNameExist(swBtn) then
				local isSel = (p.id == selectedColorId)
				LabelSetText(swBtn .. "Label", Artemis.W(isSel and "★" or ""))
				LabelSetTextColor(swBtn .. "Label", 255, 255, 255)
				UI.ApplyStyle(swBtn .. "BG", { r = p.r, g = p.g, b = p.b, a = 0.96 })
				UI.ApplyStyle(swBtn .. "Border", isSel
					and { r = 255, g = 255, b = 255, a = 1.0 }
					or  { r = 20,  g = 24,  b = 32,  a = 0.95 })
				if UI.Buttons and UI.Buttons[swBtn] then
					UI.Buttons[swBtn].bg = { r = p.r, g = p.g, b = p.b, a = 0.96 }
					UI.Buttons[swBtn].border = isSel
						and { r = 255, g = 255, b = 255, a = 1.0 }
						or  { r = 20,  g = 24,  b = 32,  a = 0.95 }
				end
			end
		end
	end

	for i = 1, #palette do
		local p = palette[i]
		local colIdx = (i - 1) % 8
		local rowIdx = math.floor((i - 1) / 8)
		local swBtn = win .. "ColorSw_" .. tostring(i)
		UI.CreateButton(win, swBtn, {
			text        = (p.id == selectedColorId) and "★" or "",
			x           = 18 + colIdx * 44,
			y           = 190 + rowIdx * 32,
			width       = 38,
			height      = 26,
			bg          = { r = p.r, g = p.g, b = p.b, a = 0.96 },
			border      = (p.id == selectedColorId)
				and { r = 255, g = 255, b = 255, a = 1.0 }
				or  { r = 20,  g = 24,  b = 32,  a = 0.95 },
			hoverBg     = { r = math.min(255, p.r + 18), g = math.min(255, p.g + 18), b = math.min(255, p.b + 18), a = 1.0 },
			hoverBorder = { r = 255, g = 255, b = 255, a = 1.0 },
			textColor   = { r = 255, g = 255, b = 255 },
			fontScale   = 0.72,
			tooltip     = p.name,
			onClick     = function()
				selectedColorId = p.id
				refreshColorSwatches()
			end,
		})
	end

	UI.CreateButton(win, win .. "CancelBtn", {
		text      = "キャンセル",
		x         = W_W - 206,
		y         = W_H - 38,
		width     = 90,
		height    = 26,
		style     = "ghost",
		fontScale = 0.76,
		onClick   = function()
			MobilesOnScreen.CloseRenameDialog()
		end,
	})

	UI.CreateButton(win, win .. "SaveBtn", {
		text      = "変更を保存",
		x         = W_W - 108,
		y         = W_H - 38,
		width     = 92,
		height    = 26,
		style     = "primary",
		fontScale = 0.76,
		onClick   = commitRename,
	})

	if DoesWindowNameExist(win .. "EditBoxInput") then
		WindowAssignFocus(win .. "EditBoxInput", true)
	end
end

----------------------------------------------------------------
-- Add / Delete / Reset Docks
----------------------------------------------------------------
function MobilesOnScreen.CreateNewDock(customName, customNoto, sourceDockId, showFollowers, customBorderColor, opts)
	opts = opts or {}
	-- Default new dock is "赤・オレンジ" (Red & Orange) so creating a new dock immediately demonstrates filtering
	local defaultRedOrange = "0000011000000000011011100"
	local resolvedNoto = NormalizeNoto25(customNoto or defaultRedOrange)

	-- BUG-204 Rule 1: Prevent creating duplicate empty preset docks; highlight existing dock & notify
	if opts.skipDuplicateCheck ~= true then
		local dup = MobilesOnScreen.FindDuplicateFilterDock(resolvedNoto, nil, nil)
		if dup then
			MobilesOnScreen.FlashDockHeader(dup.id)
			local isEn = IsEnglishMode()
			NotifyMoS(
				isEn
					and string.format("A dock with the same filter ('%s') already exists.", tostring(dup.name))
					or  string.format("同じフィルターのドック『%s』が既に存在します。", tostring(dup.name)),
				true
			)
			return dup
		end
	end

	local newId = MobilesOnScreen.GetNextDockId()
	local baseX = 208 + (#MobilesOnScreen.Docks - 1) * 188
	local baseY = 150
	local inheritScale = (MobileHealthBar and MobileHealthBar.GetScalePct and MobileHealthBar.GetScalePct()) or 100
	if sourceDockId then
		local srcDock = MobilesOnScreen.GetDockById(sourceDockId)
		if srcDock then
			inheritScale = MobilesOnScreen.GetDockScalePct(srcDock)
			local srcWin = MobilesOnScreen.GetDockWindowName(srcDock.id)
			if DoesWindowNameExist(srcWin) and WindowGetScreenPosition then
				local sx, sy = WindowGetScreenPosition(srcWin)
				local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
				if sx and sy then
					baseX = math.floor((sx / baseScale) + 188 * (inheritScale / 100.0))
					baseY = math.floor(sy / baseScale)
				end
			else
				baseX = (tonumber(srcDock.x) or 208) + 188
				baseY = tonumber(srcDock.y) or 150
			end
		end
	end

	local resolvedName = SanitizeDockName(customName or "赤・オレンジ")
	local defaultColor = (resolvedName == "赤・オレンジ") and "red" or "slate"
	local clampedX = math.max(16, math.min(1650, baseX))
	local clampedY = math.max(16, math.min(920, baseY))
	local newWin = MobilesOnScreen.GetDockWindowName(newId)
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("ArtemisPosV3_" .. newWin .. "_X", clampedX)
		Interface.SaveNumber("ArtemisPosV3_" .. newWin .. "_Y", clampedY)
	end

	-- If user already established manual priorities, place new dock at the end cleanly
	local maxPrio = 0
	for i = 1, #MobilesOnScreen.Docks do
		local p = tonumber(MobilesOnScreen.Docks[i].priority) or 0
		if p > maxPrio then maxPrio = p end
	end

	local newDock = {
		id            = newId,
		name          = resolvedName,
		noto          = resolvedNoto,
		locked        = false,
		collapsed     = false,
		sortByDist    = false,
		maxLimit      = 16,
		columns       = 2,
		showFollowers = (showFollowers == true),
		enabled       = true,
		x             = clampedX,
		y             = clampedY,
		scalePct      = inheritScale,
		borderColor   = MobilesOnScreen.NormalizeBorderColorId(customBorderColor, defaultColor),
		priority      = (maxPrio > 0) and (maxPrio + 1) or 0,
	}

	table.insert(MobilesOnScreen.Docks, newDock)
	MobilesOnScreen.DockMobileLists[newDock.id] = {}
	MobilesOnScreen.RebuildDockspotsAlias()
	MobilesOnScreen.CreateDockWindow(newDock)
	MobilesOnScreen.SaveDocksConfig()
	MobilesOnScreen.ScanAndDockMobiles(true)

	-- Open the filter settings right away so the user can customize it
	if opts.openFilter ~= false then
		MobilesOnScreen.OpenDockFilterWindow(newDock.id)
	end
	return newDock
end

function MobilesOnScreen.CreateCustomDock(sourceDockId)
	local isEn = IsEnglishMode()
	-- Pick a non-conflicting initial filter so the new custom dock never collides immediately
	local candidateNotos = {
		"0000001000000000001011100", -- Murderers (Red) only
		"0000010000000000010011100", -- Enemies (Orange) only
		"0000100000000000000011100", -- Criminals (Grey) only
		"0001000000000000000011100", -- Attackable (Grey) only
		"0000000100000000000010000", -- Invulnerable (Yellow) only
		"0000000000000000000000000", -- Empty (configure in dialog)
	}
	local chosenNoto = candidateNotos[#candidateNotos]
	for i = 1, #candidateNotos do
		if not MobilesOnScreen.FindDuplicateFilterDock(candidateNotos[i], nil, nil) then
			chosenNoto = candidateNotos[i]
			break
		end
	end
	local baseName = isEn and "Custom" or "カスタム"
	local customNum = #MobilesOnScreen.Docks + 1
	return MobilesOnScreen.CreateNewDock(
		baseName .. " #" .. tostring(customNum),
		chosenNoto,
		sourceDockId,
		false,
		"purple",
		{ skipDuplicateCheck = true, openFilter = true }
	)
end

function MobilesOnScreen.MoveDockPriority(dockId, delta)
	if #MobilesOnScreen.Docks < 2 then return end
	local ordered = MobilesOnScreen.GetPriorityOrderedDocks and MobilesOnScreen.GetPriorityOrderedDocks(true) or nil
	if not ordered or #ordered < 2 then return end

	local curPos = nil
	for i = 1, #ordered do
		if ordered[i].dock.id == dockId then
			curPos = i
			break
		end
	end
	if not curPos then return end
	local targetPos = curPos + (tonumber(delta) or 0)
	if targetPos < 1 or targetPos > #ordered then
		return
	end

	-- Snapshot full priority order into explicit 1..N manual priorities and swap adjacent entries
	local newOrder = {}
	for i = 1, #ordered do
		newOrder[i] = ordered[i].dock
	end
	local tmp = newOrder[curPos]
	newOrder[curPos] = newOrder[targetPos]
	newOrder[targetPos] = tmp

	for i = 1, #newOrder do
		newOrder[i].priority = i
	end
	MobilesOnScreen.Docks = newOrder
	MobilesOnScreen.RebuildDockspotsAlias()
	MobilesOnScreen.SaveDocksConfig()
	MobilesOnScreen.ScanAndDockMobiles(true)
	MobilesOnScreen.FlashDockHeader(dockId)
end

function MobilesOnScreen.DeleteDock(dockId)
	-- BUG-205: When deleting the last remaining dock, hide Mobiles On Screen cleanly while preserving the default config
	if #MobilesOnScreen.Docks <= 1 then
		MobilesOnScreen.CloseDuplicateFilterDialog()
		MobilesOnScreen.ClearAllDockedBars()
		MobilesOnScreen.SetShowing(false)
		local isEn = IsEnglishMode()
		NotifyMoS(
			isEn
				and "Mobiles On Screen hidden (you can re-enable it anytime from Settings)."
				or  "移動ターゲットを非表示にしました（ユーザー設定からいつでも再表示できます）。",
			true
		)
		return
	end
	local dock, idx = MobilesOnScreen.GetDockById(dockId)
	if not dock or not idx then
		return
	end

	-- Close any non-extracted bars currently in this dock so they can re-dock into remaining docks
	local list = MobilesOnScreen.DockMobileLists[dock.id] or {}
	for i = #list, 1, -1 do
		local mobId = list[i]
		if MobileHealthBar and MobileHealthBar.Handled[mobId] == false then
			MobileHealthBar.CloseWindowByMobileId(mobId, true, true)
		end
	end
	MobilesOnScreen.DockMobileLists[dock.id] = nil
	MobilesOnScreen.DestroyDockWindow(dock.id)
	table.remove(MobilesOnScreen.Docks, idx)

	-- Compact manual priority indices if active
	local hasManual = false
	for i = 1, #MobilesOnScreen.Docks do
		if (tonumber(MobilesOnScreen.Docks[i].priority) or 0) > 0 then
			hasManual = true
			break
		end
	end
	if hasManual then
		local ordered = MobilesOnScreen.GetPriorityOrderedDocks and MobilesOnScreen.GetPriorityOrderedDocks(true) or {}
		for i = 1, #ordered do
			ordered[i].dock.priority = i
		end
	end

	MobilesOnScreen.RebuildDockspotsAlias()
	MobilesOnScreen.SaveDocksConfig()
	MobilesOnScreen.ScanAndDockMobiles(true)
end

function MobilesOnScreen.ResetToDefaultDocks()
	MobilesOnScreen.CloseDuplicateFilterDialog()
	MobilesOnScreen.ClearAllDockedBars()
	for i = #MobilesOnScreen.Docks, 1, -1 do
		MobilesOnScreen.DestroyDockWindow(MobilesOnScreen.Docks[i].id)
	end
	MobilesOnScreen.Docks = MobilesOnScreen.GetDefaultDocks()
	MobilesOnScreen.DockMobileLists = {}
	MobilesOnScreen.ExplicitlyClosed = {}
	MobilesOnScreen.RebuildDockspotsAlias()

	for i = 1, #MobilesOnScreen.Docks do
		local d = MobilesOnScreen.Docks[i]
		local win = MobilesOnScreen.GetDockWindowName(d.id)
		if Interface and Interface.SaveNumber then
			Interface.SaveNumber("ArtemisPosV3_" .. win .. "_X", d.x)
			Interface.SaveNumber("ArtemisPosV3_" .. win .. "_Y", d.y)
		end
		MobilesOnScreen.CreateDockWindow(d)
	end
	MobilesOnScreen.SaveDocksConfig()
	MobilesOnScreen.ScanAndDockMobiles(true)
end

----------------------------------------------------------------
-- Right-Click Context Menu on Any Dock Header
----------------------------------------------------------------
function MobilesOnScreen.OpenDockContextMenu(dockId)
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then
		return
	end
	local dock = MobilesOnScreen.GetDockById(dockId) or MobilesOnScreen.Docks[1]
	if not dock then return end

	ContextMenu.CleanUp()
	local W = (Artemis and Artemis.W) or StringToWString
	local isEn = IsEnglishMode()

	ContextMenu.CreateLuaContextMenuItemWithString(
		W(isEn
			and ("★ Edit Filter Settings (" .. tostring(dock.name) .. ")")
			or  ("★ フィルター設定を開く (" .. tostring(dock.name) .. ")")),
		0, 6201, dock.id, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(isEn and "✎ Rename Dock & Border Color..." or "✎ ドックの名前・枠色を変更..."),
		0, 6202, dock.id, false
	)

	-- 16-Color Frame Palette Submenu (includes all 7 UO NameColors + 9 Tactical Colors)
	local palette = MobilesOnScreen.GetFramePalette()
	local curColorId = MobilesOnScreen.NormalizeBorderColorId(dock.borderColor, "slate")
	local curColorEntry = MobilesOnScreen.GetDockFrameColor(curColorId)
	local colorSub = {}
	for i = 1, #palette do
		local pal = palette[i]
		local isCur = (pal.id == curColorId)
		table.insert(colorSub, {
			str         = W(pal.name),
			flags       = 0,
			returnCode  = 6700 + i,
			param       = dock.id,
			pressed     = isCur,
			swatchColor = pal,
		})
	end
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(isEn
			and ("Change Border Color (" .. tostring(curColorEntry.name or "Slate") .. ")")
			or  ("枠の色を変更 (" .. tostring(curColorEntry.name or "標準スレート") .. ")")),
		0, 0, "null", false, colorSub, nil, curColorEntry
	)

	-- Add new dock submenu (presets + custom)
	local addSub = {}
	for i = 1, #MobilesOnScreen.DOCK_PRESETS do
		local p = MobilesOnScreen.DOCK_PRESETS[i]
		local pCol = MobilesOnScreen.GetDockFrameColor(p.borderColor or "slate")
		local dupExisting = MobilesOnScreen.FindDuplicateFilterDock(p.noto, nil, nil)
		local pLabel
		if isEn then
			pLabel = dupExisting
				and ("• '" .. p.name .. "' (Exists: " .. tostring(dupExisting.name) .. ")")
				or  ("＋ Add '" .. p.name .. "' Dock")
		else
			pLabel = dupExisting
				and ("• 「" .. p.name .. "」 (既存: " .. tostring(dupExisting.name) .. ")")
				or  ("＋ 「" .. p.name .. "」ドックを追加")
		end
		table.insert(addSub, {
			str         = W(pLabel),
			flags       = 0,
			returnCode  = 6250 + i,
			param       = dock.id,
			swatchColor = pCol,
		})
	end
	table.insert(addSub, {
		str         = W(isEn and "＋ Add Custom Dock (Configure Filter)" or "＋ カスタムドックを追加（条件を設定）"),
		flags       = 0,
		returnCode  = 6299,
		param       = dock.id,
		swatchColor = MobilesOnScreen.GetDockFrameColor("purple"),
	})
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(isEn and "＋ Add New Mobiles Dock" or "＋ 新しい移動ターゲットドックを追加"),
		0, 0, "null", false, addSub
	)

	-- BUG-205: Always show Dock Delete directly under Add New Dock (+ Delete Other Dock submenu when >= 2 docks)
	if #MobilesOnScreen.Docks > 1 then
		ContextMenu.CreateLuaContextMenuItemWithString(
			W(isEn
				and ("✕ Delete This Dock (" .. tostring(dock.name) .. ")")
				or  ("✕ このドックを削除 (" .. tostring(dock.name) .. ")")),
			0, 6208, dock.id, false
		)
		local delOtherSub = {}
		for i = 1, #MobilesOnScreen.Docks do
			local other = MobilesOnScreen.Docks[i]
			if other and other.id ~= dock.id then
				local oCol = MobilesOnScreen.GetDockFrameColor(other)
				table.insert(delOtherSub, {
					str         = W(isEn
						and ("✕ Delete '" .. tostring(other.name) .. "'")
						or  ("✕ 「" .. tostring(other.name) .. "」を削除")),
					flags       = 0,
					returnCode  = 6800 + i,
					param       = other.id,
					swatchColor = oCol,
				})
			end
		end
		if #delOtherSub > 0 then
			ContextMenu.CreateLuaContextMenuItemWithString(
				W(isEn and "✕ Delete Other Dock" or "✕ 他のドックを削除"),
				0, 0, "null", false, delOtherSub
			)
		end

		-- BUG-204 Rule 4: Priority visibility & manual Up/Down reorder
		local rank, totalDocks = MobilesOnScreen.GetDockPriorityInfo(dock.id)
		local canRaise = (rank > 1)
		local canLower = (rank > 0 and rank < totalDocks)
		ContextMenu.CreateLuaContextMenuItemWithString(
			W(isEn
				and string.format("▲ Raise Priority (Now #%d / %d)", rank, totalDocks)
				or  string.format("▲ 優先順位を上げる (現在 #%d / %d)", rank, totalDocks)),
			canRaise and 0 or 1, 6211, dock.id, false
		)
		ContextMenu.CreateLuaContextMenuItemWithString(
			W(isEn
				and string.format("▼ Lower Priority (Now #%d / %d)", rank, totalDocks)
				or  string.format("▼ 優先順位を下げる (現在 #%d / %d)", rank, totalDocks)),
			canLower and 0 or 1, 6212, dock.id, false
		)
	else
		ContextMenu.CreateLuaContextMenuItemWithString(
			W(isEn
				and "✕ Close Dock (Hide Mobiles On Screen)"
				or  "✕ このドックを削除（移動ターゲットを非表示）"),
			0, 6208, dock.id, false
		)
	end

	-- Synchronized Dock + Target Frame Scale Submenu
	local curScalePct = MobilesOnScreen.GetDockScalePct(dock)
	local scaleSub = {}
	local sPresets = MobilesOnScreen.SCALE_PRESETS
	for i = 1, #sPresets do
		local pct = sPresets[i]
		local prefix = (pct == curScalePct) and "★ " or "    "
		table.insert(scaleSub, {
			str        = W(prefix .. tostring(pct) .. "%"),
			flags      = 0,
			returnCode = 6400 + pct,
			param      = dock.id,
		})
	end
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(isEn
			and ("Dock & Target Bar Scale (" .. tostring(curScalePct) .. "%)")
			or  ("ドック＆ターゲット枠のサイズ (" .. tostring(curScalePct) .. "%)")),
		0, 0, "null", false, scaleSub
	)

	ContextMenu.CreateLuaContextMenuItemWithString(
		W((dock.sortByDist and "★ " or "    ") .. (isEn and "Sort by Distance (Nearest First)" or "距離順ソート (近い順)")),
		0, 6203, dock.id, false
	)

	local limitSub = {}
	local limits = { 6, 8, 10, 12, 16 }
	local curLimit = tonumber(dock.maxLimit) or 16
	for i = 1, #limits do
		local lim = limits[i]
		local prefix = (lim == curLimit) and "★ " or "    "
		table.insert(limitSub, {
			str        = W(prefix .. tostring(lim) .. (isEn and " Bars" or " 件")),
			flags      = 0,
			returnCode = 6300 + lim,
			param      = dock.id,
		})
	end
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(isEn
			and ("Max Target Bars (" .. tostring(curLimit) .. ")")
			or  ("最大表示バー数 (" .. tostring(curLimit) .. " 件)")),
		0, 0, "null", false, limitSub
	)

	-- [BUG-633] 1-Column vs 2-Column (2-row stack, up to 16 bars) layout switcher
	local curCols = (tonumber(dock.columns) == 2) and 2 or 1
	local colSub = {
		{
			str        = W(((curCols == 1) and "★ " or "    ") .. (isEn and "1 Column (Vertical)" or "1列（縦積み）")),
			flags      = 0,
			returnCode = 6221,
			param      = dock.id,
		},
		{
			str        = W(((curCols == 2) and "★ " or "    ") .. (isEn and "2 Columns (2-Col Grid)" or "2列（2段組み）")),
			flags      = 0,
			returnCode = 6222,
			param      = dock.id,
		},
	}
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(isEn
			and ("Layout: " .. ((curCols == 2) and "2 Columns" or "1 Column"))
			or  ("表示レイアウト：" .. ((curCols == 2) and "2列（2段組み）" or "1列（縦積み）"))),
		0, 0, "null", false, colSub
	)

	ContextMenu.CreateLuaContextMenuItemWithString(
		W((dock.locked and "★ " or "    ") .. (isEn and "Lock Dock Position & Size" or "このドックの位置・サイズをロック")),
		0, 6205, dock.id, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(((not dock.collapsed) and "★ " or "    ") .. (isEn and "Show Target Bars" or "ターゲット枠を表示する")),
		0, 6206, dock.id, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(isEn and "Clear HP Bars in This Dock" or "このドック内のHPバーをクリア"),
		0, 6207, dock.id, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(isEn and "Reset to Default Mobiles Dock (default)" or "デフォルトの移動ターゲットドック（default）にリセット"),
		0, 6209, dock.id, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(isEn and "✎ Monster Name Dictionary..." or "✎ モンスター名 日本語辞書管理..."),
		0, 6210, dock.id, false
	)

	ContextMenu.ActivateLuaContextMenu(function(returnCode, param)
		local code = tonumber(returnCode) or 0
		local dId  = tonumber(param) or dock.id
		local targetDock = MobilesOnScreen.GetDockById(dId)
		if code == 6201 then
			MobilesOnScreen.OpenDockFilterWindow(dId)
		elseif code == 6202 then
			MobilesOnScreen.OpenRenameDialog(dId)
		elseif code > 6700 and code <= 6700 + #MobilesOnScreen.GetFramePalette() then
			local pal = MobilesOnScreen.GetFramePalette()[code - 6700]
			if pal then
				MobilesOnScreen.SetDockBorderColor(dId, pal.id)
			end
		elseif code == 6299 then
			MobilesOnScreen.CreateCustomDock(dId)
		elseif code > 6250 and code <= 6250 + #MobilesOnScreen.DOCK_PRESETS then
			local p = MobilesOnScreen.DOCK_PRESETS[code - 6250]
			if p then
				MobilesOnScreen.CreateNewDock(p.name, p.noto, dId, false, p.borderColor)
			end
		elseif code > 6800 and code <= 6900 then
			MobilesOnScreen.DeleteDock(dId)
		elseif code == 6211 then
			MobilesOnScreen.MoveDockPriority(dId, -1)
		elseif code == 6212 then
			MobilesOnScreen.MoveDockPriority(dId, 1)
		elseif code > 6400 and code <= 6600 and targetDock then
			MobilesOnScreen.ApplyDockScale(dId, code - 6400, true)
		elseif code == 6203 and targetDock then
			targetDock.sortByDist = not targetDock.sortByDist
			MobilesOnScreen.SaveDocksConfig()
			MobilesOnScreen.ScanAndDockMobiles(true)
		elseif code > 6300 and code <= 6350 and targetDock then
			targetDock.maxLimit = code - 6300
			MobilesOnScreen.SaveDocksConfig()
			MobilesOnScreen.ScanAndDockMobiles(true)
			MobilesOnScreen.HandleAnchors(true)
		elseif (code == 6221 or code == 6222) and targetDock then
			targetDock.columns = (code == 6222) and 2 or 1
			MobilesOnScreen.SaveDocksConfig()
			MobilesOnScreen.HandleAnchors(true)
		elseif code == 6205 then
			MobilesOnScreen.ToggleDockLock(dId)
		elseif code == 6206 then
			MobilesOnScreen.ToggleDockCollapse(dId)
		elseif code == 6207 then
			MobilesOnScreen.ClearDockBars(dId)
		elseif code == 6208 then
			MobilesOnScreen.DeleteDock(dId)
		elseif code == 6209 then
			MobilesOnScreen.ResetToDefaultDocks()
		elseif code == 6210 then
			if Artemis and Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.OpenWindow then
				Artemis.MonsterNameReplacer.OpenWindow()
			end
		end
	end)
end

----------------------------------------------------------------
-- Scanning, Filtering & Multi-Dock Anchoring Engine
----------------------------------------------------------------
local function IsPetPriorityDock(dock)
	if not dock then return false end
	if dock.showFollowers then return true end
	local n = tostring(dock.noto or "")
	-- Flag 20 (Own Pet) enabled while general non-pet flags (2..7) are disabled
	if string.sub(n, 20, 20) == "1" and string.sub(n, 2, 7) == "000000" then
		return true
	end
	return false
end

local function CountPositiveNotoFlags(notoStr)
	local s = tostring(notoStr or "")
	local count = 0
	local maxPos = math.min(20, string.len(s))
	for i = 2, maxPos do
		if string.byte(s, i) == 49 then
			count = count + 1
		end
	end
	return count
end

function MobilesOnScreen.GetPriorityOrderedDocks(includeCollapsed)
	local ordered = {}
	local hasManualPriority = false
	for i = 1, #MobilesOnScreen.Docks do
		local d = MobilesOnScreen.Docks[i]
		if d and (tonumber(d.priority) or 0) > 0 then
			hasManualPriority = true
		end
		if d and d.enabled ~= false and (includeCollapsed == true or d.collapsed ~= true) then
			ordered[#ordered + 1] = {
				dock      = d,
				orderIdx  = i,
				priority  = tonumber(d.priority) or 0,
				flagCount = CountPositiveNotoFlags(d.noto),
			}
		end
	end
	if #ordered > 1 then
		table.sort(ordered, function(a, b)
			if hasManualPriority then
				local pa = (a.priority > 0) and a.priority or (10000 + a.flagCount * 100 + a.orderIdx)
				local pb = (b.priority > 0) and b.priority or (10000 + b.flagCount * 100 + b.orderIdx)
				if pa ~= pb then
					return pa < pb
				end
			end
			if a.flagCount ~= b.flagCount then
				return a.flagCount < b.flagCount
			end
			return a.orderIdx < b.orderIdx
		end)
	end
	return ordered
end

local function GetPriorityOrderedDocks(includeCollapsed)
	return MobilesOnScreen.GetPriorityOrderedDocks(includeCollapsed)
end

function MobilesOnScreen.DoesMobileMatchDock(mobileId, dock)
	if not dock or dock.enabled == false then
		return false
	end
	if Artemis.TargetFilter and Artemis.TargetFilter.Evaluate then
		if not Artemis.TargetFilter.Evaluate(mobileId, dock.noto, 999, true, true) then
			return false
		end
	end
	local nameFlt = (dock.nameFilter and dock.nameFilter ~= "") and dock.nameFilter or MobilesOnScreen.STRFilter
	if (type(nameFlt) == "string" and nameFlt ~= "") or (type(nameFlt) == "wstring" and nameFlt ~= L"") then
		local rawW = (WindowData and WindowData.MobileName and WindowData.MobileName[mobileId] and WindowData.MobileName[mobileId].MobName)
			or (WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId] and WindowData.MobileStatus[mobileId].MobName)
			or L""
		if Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.DoesNameMatchFilter then
			if not Artemis.MonsterNameReplacer.DoesNameMatchFilter(rawW, nameFlt, mobileId, false) then
				return false
			end
		else
			local rawS = (Artemis and Artemis.S and Artemis.S(rawW)) or ""
			local fltS = (type(nameFlt) == "wstring") and ((Artemis and Artemis.S and Artemis.S(nameFlt)) or "") or tostring(nameFlt)
			if not string.find(string.lower(rawS), string.lower(fltS), 1, true) then
				return false
			end
		end
	end
	return true
end

function MobilesOnScreen.RemoveFromDockLists(mobileId, addToIgnore)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return end
	if addToIgnore and not MobilesOnScreen.IsPet(mobileId) then
		MobilesOnScreen.ExplicitlyClosed[mobileId] = ((Interface and Interface.TimeSinceLogin) or 0) + 15
	end
	for dockId, list in pairs(MobilesOnScreen.DockMobileLists) do
		for i = #list, 1, -1 do
			if list[i] == mobileId then
				table.remove(list, i)
			end
		end
	end
	for i = #MobilesOnScreen.MobilesSort, 1, -1 do
		if MobilesOnScreen.MobilesSort[i] == mobileId then
			table.remove(MobilesOnScreen.MobilesSort, i)
		end
	end
end

-- [BUG-633] Priority mobile protection (current target & recently extracted/redocked targets never evicted by EVs/crowds)
MobilesOnScreen.PriorityMobiles = MobilesOnScreen.PriorityMobiles or {}

function MobilesOnScreen.MarkPriorityMobile(mobileId, durationSec)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	MobilesOnScreen.PriorityMobiles = MobilesOnScreen.PriorityMobiles or {}
	MobilesOnScreen.PriorityMobiles[mobileId] = now + (tonumber(durationSec) or 30)
end

local function GetMobileDockPriorityTier(mobId, curTargetId, now)
	mobId = tonumber(mobId) or 0
	if mobId <= 0 then return 2 end
	if curTargetId and curTargetId > 0 and mobId == curTargetId then
		return 0
	end
	local exp = MobilesOnScreen.PriorityMobiles and MobilesOnScreen.PriorityMobiles[mobId]
	if exp and now < exp then
		return 0
	end
	if Artemis and Artemis.TargetFilter and Artemis.TargetFilter.IsSummonedCreature
		and Artemis.TargetFilter.IsSummonedCreature(mobId) == true
	then
		return 2
	end
	return 1
end

function MobilesOnScreen.CanRedockMobile(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return false end
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if mobileId == playerId then return false end
	if IsMobile and IsMobile(mobileId) ~= true then
		return false
	end
	local ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId]
	if ms and (ms.IsDead == true or (tonumber(ms.MaxHealth) and tonumber(ms.MaxHealth) > 0 and tonumber(ms.CurrentHealth) == 0)) then
		return false
	end
	local dist = (GetDistanceFromPlayer and GetDistanceFromPlayer(mobileId)) or -1
	if dist < 0 or dist > 22 then
		return false
	end
	local orderedDocks = MobilesOnScreen.GetPriorityOrderedDocks(false)
	for i = 1, #orderedDocks do
		local d = orderedDocks[i].dock
		if d and MobilesOnScreen.DoesMobileMatchDock(mobileId, d) then
			return true
		end
	end
	return false
end

function MobilesOnScreen.RedockMobile(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return end
	MobilesOnScreen.ExplicitlyClosed[mobileId] = nil
	MobilesOnScreen.MarkPriorityMobile(mobileId, 30)
	if MobileHealthBar then
		MobileHealthBar.Handled[mobileId] = false
		local barWin = MobileHealthBar.GetWindowName and MobileHealthBar.GetWindowName(mobileId)
		if barWin and DoesWindowNameExist(barWin) then
			WindowSetMoving(barWin, false)
			if WindowSetPopable then
				pcall(WindowSetPopable, barWin, false)
			end
		end
		MobileHealthBar.UpdateActionButtonVisual(mobileId)
		MobileHealthBar.UpdateName(mobileId)
	end
	MobilesOnScreen.ScanAndDockMobiles(true)
end

function MobilesOnScreen.ClearDockBars(dockId)
	local list = MobilesOnScreen.DockMobileLists[dockId]
	if not list then return end
	local toClose = {}
	for i = 1, #list do
		local mobId = list[i]
		if MobileHealthBar and MobileHealthBar.Handled[mobId] == false then
			table.insert(toClose, mobId)
		end
	end
	MobilesOnScreen.DockMobileLists[dockId] = {}
	for i = 1, #toClose do
		MobileHealthBar.CloseWindowByMobileId(toClose[i], true, true)
	end
	MobilesOnScreen.HandleAnchors()

	-- [BUG-052] Synchronize Z-order for docks that received newly created or moved bars
	if MobilesOnScreen._ZDirtyDocks then
		local dirty = MobilesOnScreen._ZDirtyDocks
		MobilesOnScreen._ZDirtyDocks = nil
		for dId, _ in pairs(dirty) do
			MobilesOnScreen.BringDockGroupToFront(dId)
		end
	end
end

function MobilesOnScreen.ClearAllDockedBars()
	local toClose = {}
	for dockId, list in pairs(MobilesOnScreen.DockMobileLists) do
		for i = 1, #list do
			local mobId = list[i]
			if MobileHealthBar and MobileHealthBar.Handled[mobId] == false then
				table.insert(toClose, mobId)
			end
		end
		MobilesOnScreen.DockMobileLists[dockId] = {}
	end
	MobilesOnScreen.MobilesSort = {}
	for i = 1, #toClose do
		MobileHealthBar.CloseWindowByMobileId(toClose[i], true, true)
	end
	MobilesOnScreen.HandleAnchors()

	-- [BUG-052] Synchronize Z-order for docks that received newly created or moved bars
	if MobilesOnScreen._ZDirtyDocks then
		local dirty = MobilesOnScreen._ZDirtyDocks
		MobilesOnScreen._ZDirtyDocks = nil
		for dId, _ in pairs(dirty) do
			MobilesOnScreen.BringDockGroupToFront(dId)
		end
	end
end

function MobilesOnScreen.CollectCandidateMobiles()
	local candidates = {}
	local seen = {}

	if Artemis.TargetFilter and Artemis.TargetFilter.GetAllOnScreenMobiles then
		local list = Artemis.TargetFilter.GetAllOnScreenMobiles()
		for i = 1, #list do
			local mobId = tonumber(list[i]) or 0
			if mobId > 0 and not seen[mobId] then
				seen[mobId] = true
				table.insert(candidates, mobId)
			end
		end
	end

	return candidates
end

function MobilesOnScreen.ScanAndDockMobiles(forceRescan, preCandidates)
	if not GetHUDSetting("ShowMobilesOnScreen", true) or MobilesOnScreen.Hidden then
		return
	end
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local mountedId = (PetWindow and PetWindow.GetMountedMobileId and PetWindow.GetMountedMobileId())
		or (WindowData and tonumber(WindowData.MountedObjId)) or 0
	local petDockActive = (PetWindow and PetWindow.IsShowing and PetWindow.IsShowing()) == true
	local now = (Interface and Interface.TimeSinceLogin) or 0

	-- 1. Expire old ignore entries
	for mobId, expTime in pairs(MobilesOnScreen.ExplicitlyClosed) do
		if now >= expTime then
			MobilesOnScreen.ExplicitlyClosed[mobId] = nil
		end
	end

	local orderedDocks = GetPriorityOrderedDocks()
	local dockPriorityRank = {}
	for rIdx = 1, #orderedDocks do
		dockPriorityRank[orderedDocks[rIdx].dock.id] = rIdx
	end

	-- 2. Validate existing docked mobiles across all docks (and transfer if a more specific dock matches)
	local currentlyDockedDock = {}
	local toRemove = {}
	for dockId, list in pairs(MobilesOnScreen.DockMobileLists) do
		local dock = MobilesOnScreen.GetDockById(dockId)
		local myRank = dockPriorityRank[dockId] or 999
		for i = #list, 1, -1 do
			local mobId = list[i]
			if not dock or dock.enabled == false then
				table.remove(list, i)
				if MobileHealthBar and MobileHealthBar.Handled[mobId] == false then
					table.insert(toRemove, mobId)
				end
			elseif not MobileHealthBar or not MobileHealthBar.hasWindow[mobId] or MobileHealthBar.Handled[mobId] == true
				or (PetWindow and PetWindow.IsDockedPet and PetWindow.IsDockedPet(mobId)) then
				table.remove(list, i)
			elseif dock.collapsed == true then
				-- BUG-204 Rule 5: Collapsed dock releases ownership immediately so open docks can claim matching mobiles
				table.remove(list, i)
				local movedFromCollapsed = false
				for rIdx = 1, #orderedDocks do
					local altDock = orderedDocks[rIdx].dock
					if altDock.id ~= dockId then
						local altList = MobilesOnScreen.DockMobileLists[altDock.id] or {}
						MobilesOnScreen.DockMobileLists[altDock.id] = altList
						local altLim = math.max(1, tonumber(altDock.maxLimit) or 8)
						if #altList < altLim and MobilesOnScreen.DoesMobileMatchDock(mobId, altDock) then
							table.insert(altList, mobId)
							currentlyDockedDock[mobId] = altDock.id
							MobilesOnScreen._ZDirtyDocks = MobilesOnScreen._ZDirtyDocks or {}
							MobilesOnScreen._ZDirtyDocks[altDock.id] = true
							movedFromCollapsed = true
							break
						end
					end
				end
				if not movedFromCollapsed and MobileHealthBar.Handled[mobId] == false then
					table.insert(toRemove, mobId)
				end
			else
				local isPet = MobilesOnScreen.IsPet(mobId)
				local claimedByPetDock = isPet and petDockActive
				if claimedByPetDock and PetWindow and (not PetWindow.IsDockedPet or not PetWindow.IsDockedPet(mobId))
					and (not MobileHealthBar or MobileHealthBar.Handled[mobId] ~= true)
					and not (PetWindow.IsInvulnerablePet and PetWindow.IsInvulnerablePet(mobId, false))
				then
					PetWindow._needSync = true
				end
				local dist = GetDistanceFromPlayer and GetDistanceFromPlayer(mobId) or -1
				local mData = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobId]
				local TF = Artemis and Artemis.TargetFilter
				local isDead
				if TF and TF.IsMobileTrulyDead then
					isDead = TF.IsMobileTrulyDead(mobId, mData)
				else
					isDead = (mData and mData.IsDead == true) or false
				end
				local validMob = (IsMobile == nil) or (IsMobile(mobId) == true)
				local outOfRange = (dist < 0 or dist > 26 or MobileHealthBar.windowDisabled[mobId] == true)
				if mobId == mountedId or claimedByPetDock or not validMob or (isDead and not isPet) or outOfRange then
					table.remove(list, i)
					if MobileHealthBar.Handled[mobId] == false and not claimedByPetDock then
						table.insert(toRemove, mobId)
					end
				elseif not MobilesOnScreen.DoesMobileMatchDock(mobId, dock) then
					table.remove(list, i)
					local movedToOther = false
					for rIdx = 1, #orderedDocks do
						local altDock = orderedDocks[rIdx].dock
						if altDock.id ~= dockId then
							local altList = MobilesOnScreen.DockMobileLists[altDock.id] or {}
							MobilesOnScreen.DockMobileLists[altDock.id] = altList
							local altLim = math.max(1, tonumber(altDock.maxLimit) or 8)
							if #altList < altLim and MobilesOnScreen.DoesMobileMatchDock(mobId, altDock) then
								table.insert(altList, mobId)
								currentlyDockedDock[mobId] = altDock.id
								MobilesOnScreen._ZDirtyDocks = MobilesOnScreen._ZDirtyDocks or {}
								MobilesOnScreen._ZDirtyDocks[altDock.id] = true
								movedToOther = true
								break
							end
						end
					end
					if not movedToOther and MobileHealthBar.Handled[mobId] == false and not claimedByPetDock then
						table.insert(toRemove, mobId)
					end
				else
					local promoted = false
					for rIdx = 1, myRank - 1 do
						local higherDock = orderedDocks[rIdx].dock
						local hList = MobilesOnScreen.DockMobileLists[higherDock.id] or {}
						MobilesOnScreen.DockMobileLists[higherDock.id] = hList
						local hLim = math.max(1, tonumber(higherDock.maxLimit) or 8)
						if #hList < hLim and MobilesOnScreen.DoesMobileMatchDock(mobId, higherDock) then
							table.remove(list, i)
							table.insert(hList, mobId)
							currentlyDockedDock[mobId] = higherDock.id
							MobilesOnScreen._ZDirtyDocks = MobilesOnScreen._ZDirtyDocks or {}
							MobilesOnScreen._ZDirtyDocks[higherDock.id] = true
							promoted = true
							break
						end
					end
					if not promoted then
						currentlyDockedDock[mobId] = dockId
					end
				end
			end
		end
	end

	for i = 1, #toRemove do
		if not currentlyDockedDock[toRemove[i]] then
			MobileHealthBar.CloseWindowByMobileId(toRemove[i], true, true)
		end
	end

	-- 3. Scan candidate mobiles and assign to matching docks by specificity priority
	-- [BUG-204 / BUG-633] Priority-tier-first (Tier 0: CurrentTarget/RecentBarOp -> Tier 1: Boss/Normal -> Tier 2: Summons/EV),
	-- then distance ascending, then mobId tie-break so bosses & active target are never pushed out by Energy Vortex crowds!
	local nowClock = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if MobilesOnScreen.PriorityMobiles then
		for pId, pExp in pairs(MobilesOnScreen.PriorityMobiles) do
			if not pExp or nowClock >= pExp then
				MobilesOnScreen.PriorityMobiles[pId] = nil
			end
		end
	end
	local curTargetId = (WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId)) or 0

	local rawCandidates = preCandidates or MobilesOnScreen.CollectCandidateMobiles()
	local candidates = {}
	local candDistCache = {}
	local candTierCache = {}
	for i = 1, #rawCandidates do
		local id = rawCandidates[i]
		candidates[i] = id
		local d = (GetDistanceFromPlayer and GetDistanceFromPlayer(id)) or 999
		if d < 0 then d = 999 end
		candDistCache[id] = d
		candTierCache[id] = GetMobileDockPriorityTier(id, curTargetId, nowClock)
	end
	if #candidates > 1 then
		table.sort(candidates, function(a, b)
			local ta = candTierCache[a] or 1
			local tb = candTierCache[b] or 1
			if ta ~= tb then return ta < tb end
			local da = candDistCache[a] or 999
			local db = candDistCache[b] or 999
			if da == db then return a < b end
			return da < db
		end)
	end

	for i = 1, #candidates do
		local mobId = candidates[i]
		local isPet = MobilesOnScreen.IsPet(mobId)
		if isPet and petDockActive and PetWindow
			and (not PetWindow.IsDockedPet or not PetWindow.IsDockedPet(mobId))
			and (not MobileHealthBar or MobileHealthBar.Handled[mobId] ~= true)
			and not (PetWindow.IsInvulnerablePet and PetWindow.IsInvulnerablePet(mobId, false))
		then
			PetWindow._needSync = true
		end
		if mobId > 0
			and mobId ~= playerId
			and mobId ~= mountedId
			and not (isPet and petDockActive)
			and not (PetWindow and PetWindow.IsDockedPet and PetWindow.IsDockedPet(mobId))
			and not currentlyDockedDock[mobId]
			and not MobilesOnScreen.ExplicitlyClosed[mobId]
			and (not MobileHealthBar or MobileHealthBar.Handled[mobId] ~= true)
		then
			local dist = GetDistanceFromPlayer and GetDistanceFromPlayer(mobId) or -1
			local candTier = candTierCache[mobId] or GetMobileDockPriorityTier(mobId, curTargetId, nowClock)
			if isPet or (dist >= 0 and dist <= 22) then
				for rIdx = 1, #orderedDocks do
					local dock = orderedDocks[rIdx].dock
					local list = MobilesOnScreen.DockMobileLists[dock.id] or {}
					MobilesOnScreen.DockMobileLists[dock.id] = list
					local maxLim = math.max(1, tonumber(dock.maxLimit) or 16)
					if MobilesOnScreen.DoesMobileMatchDock(mobId, dock) then
						if #list < maxLim then
							MobileHealthBar.CreateHealthBar(mobId, "docked")
							if MobileHealthBar.hasWindow[mobId] and MobileHealthBar.Handled[mobId] == false then
								table.insert(list, mobId)
								currentlyDockedDock[mobId] = dock.id
								MobilesOnScreen._ZDirtyDocks = MobilesOnScreen._ZDirtyDocks or {}
								MobilesOnScreen._ZDirtyDocks[dock.id] = true
							end
							break
						else
							-- [BUG-633] Full dock eviction: NEVER evict Tier 0 (CurrentTarget / RecentBarOp).
							-- Higher-priority tier (Tier 0 > Tier 1 > Tier 2 summons) always replaces lowest-priority victim;
							-- within equal tier (>0) when sortByDist is ON, require >= 2 tiles closer hysteresis.
							local victimIdx, victimMob, victimTier, victimDist = nil, nil, -1, -1
							for k = 1, #list do
								local existingId = list[k]
								local et = GetMobileDockPriorityTier(existingId, curTargetId, nowClock)
								if et > 0 then
									local ed = (GetDistanceFromPlayer and GetDistanceFromPlayer(existingId)) or 999
									if ed < 0 then ed = 999 end
									if et > victimTier or (et == victimTier and ed > victimDist) then
										victimTier = et
										victimDist = ed
										victimMob  = existingId
										victimIdx  = k
									end
								end
							end
							local canReplace = false
							if victimIdx and victimMob then
								if candTier < victimTier then
									canReplace = true
								elseif dock.sortByDist and candTier == victimTier and dist >= 0 and (dist + 2 <= victimDist) then
									canReplace = true
								end
							end
							if canReplace then
								MobileHealthBar.CreateHealthBar(mobId, "docked")
								if MobileHealthBar.hasWindow[mobId] and MobileHealthBar.Handled[mobId] == false then
									list[victimIdx] = mobId
									currentlyDockedDock[mobId] = dock.id
									currentlyDockedDock[victimMob] = nil
									MobilesOnScreen._ZDirtyDocks = MobilesOnScreen._ZDirtyDocks or {}
									MobilesOnScreen._ZDirtyDocks[dock.id] = true
									-- Spill displaced mob to the first lower open dock with space
									local spilled = false
									for nextR = rIdx + 1, #orderedDocks do
										local lowDock = orderedDocks[nextR].dock
										local lowList = MobilesOnScreen.DockMobileLists[lowDock.id] or {}
										MobilesOnScreen.DockMobileLists[lowDock.id] = lowList
										local lowLim = math.max(1, tonumber(lowDock.maxLimit) or 16)
										if #lowList < lowLim and MobilesOnScreen.DoesMobileMatchDock(victimMob, lowDock) then
											table.insert(lowList, victimMob)
											currentlyDockedDock[victimMob] = lowDock.id
											MobilesOnScreen._ZDirtyDocks[lowDock.id] = true
											spilled = true
											break
										end
									end
									if not spilled and MobileHealthBar.Handled[victimMob] == false then
										MobileHealthBar.CloseWindowByMobileId(victimMob, true, true)
									end
								end
								break
							end
						end
					end
				end
			end
		end
	end

	-- 4. Sort each dock that has sortByDist enabled & rebuild flat MobilesSort list
	MobilesOnScreen.MobilesSort = {}
	for i = 1, #MobilesOnScreen.Docks do
		local dock = MobilesOnScreen.Docks[i]
		local list = MobilesOnScreen.DockMobileLists[dock.id] or {}
		if dock.sortByDist and #list > 1 then
			table.sort(list, function(a, b)
				local ta = GetMobileDockPriorityTier(a, curTargetId, nowClock)
				local tb = GetMobileDockPriorityTier(b, curTargetId, nowClock)
				if ta ~= tb then return ta < tb end
				local da = (GetDistanceFromPlayer and GetDistanceFromPlayer(a)) or 999
				local db = (GetDistanceFromPlayer and GetDistanceFromPlayer(b)) or 999
				if da < 0 then da = 999 end
				if db < 0 then db = 999 end
				if da == db then return a < b end
				return da < db
			end)
		end
		for j = 1, #list do
			table.insert(MobilesOnScreen.MobilesSort, list[j])
		end
	end

	-- BUG-428 Layer 4: Sweep any orphaned docked bars (Handled == false) not belonging to any MoS dock or PetWindow
	if MobileHealthBar and MobileHealthBar.hasWindow then
		local orphanIds = nil
		for mobId, hasWin in pairs(MobileHealthBar.hasWindow) do
			if hasWin and MobileHealthBar.Handled[mobId] == false
				and not currentlyDockedDock[mobId]
				and not (PetWindow and PetWindow.IsDockedPet and PetWindow.IsDockedPet(mobId))
				and not (MobilesOnScreen.IsPet(mobId) and petDockActive and PetWindow and PetWindow._needSync)
			then
				orphanIds = orphanIds or {}
				orphanIds[#orphanIds + 1] = mobId
			end
		end
		if orphanIds then
			for k = 1, #orphanIds do
				MobileHealthBar.CloseWindowByMobileId(orphanIds[k], true, true)
			end
		end
	end

	MobilesOnScreen.HandleAnchors()

	-- [BUG-052] Synchronize Z-order for docks that received newly created or moved bars
	if MobilesOnScreen._ZDirtyDocks then
		local dirty = MobilesOnScreen._ZDirtyDocks
		MobilesOnScreen._ZDirtyDocks = nil
		for dId, _ in pairs(dirty) do
			MobilesOnScreen.BringDockGroupToFront(dId)
		end
	end
end

function MobilesOnScreen.HandleAnchors(forceReanchor)
	local globalShow = GetHUDSetting("ShowMobilesOnScreen", true) and not MobilesOnScreen.Hidden

	for i = 1, #MobilesOnScreen.Docks do
		local dock = MobilesOnScreen.Docks[i]
		local dockWin = MobilesOnScreen.GetDockWindowName(dock.id)
		local dockVisible = globalShow and (dock.enabled ~= false)
		local dockEffScale = MobilesOnScreen.GetDockEffectiveScale(dock)
		if DoesWindowNameExist(dockWin) then
			if WindowGetShowing(dockWin) ~= dockVisible then
				WindowSetShowing(dockWin, dockVisible)
			end
			if dock._lastAppliedScale ~= dockEffScale and Artemis.UI and Artemis.UI.SetWindowScale then
				dock._lastAppliedScale = dockEffScale
				Artemis.UI.SetWindowScale(dockWin, dockEffScale, false)
			end
		end

		local list = MobilesOnScreen.DockMobileLists[dock.id] or {}
		local maxLim = math.max(1, tonumber(dock.maxLimit) or 16)
		local cols   = (tonumber(dock.columns) == 2) and 2 or 1
		local perCol = (cols == 2) and math.max(1, math.ceil(maxLim / 2)) or maxLim

		-- [BUG-633] Auto left-expand 2nd column when 2-column width would overflow screen right edge
		local expandLeft = false
		if cols == 2 and DoesWindowNameExist(dockWin) and WindowGetScreenPosition then
			local sx = WindowGetScreenPosition(dockWin)
			local resX = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 0
			local barW = (MobileHealthBar and tonumber(MobileHealthBar.BAR_WIDTH)) or 180
			if sx and resX > 0 and (sx + (barW * 2 + 4) * dockEffScale) > resX then
				expandLeft = true
			end
		end

		-- [BUG-092 / BUG-633] Dirty-signature check per dock (includes columns & L/R expand direction)
		local sigParts = {
			dockVisible and "1" or "0",
			dock.collapsed and "1" or "0",
			string.format("%.3f", dockEffScale or 1.0),
			tostring(maxLim),
			tostring(cols),
			expandLeft and "L" or "R",
		}
		for j = 1, #list do
			local mobId = list[j]
			if MobileHealthBar and MobileHealthBar.Handled[mobId] == false then
				local gen = (MobileHealthBar._WindowGen and MobileHealthBar._WindowGen[mobId]) or 0
				sigParts[#sigParts + 1] = tostring(mobId) .. ":" .. tostring(gen)
			end
		end
		local sig = table.concat(sigParts, "|")
		local isZDirty = (MobilesOnScreen._ZDirtyDocks and MobilesOnScreen._ZDirtyDocks[dock.id]) == true
		if forceReanchor or isZDirty or dock._lastAnchorSig ~= sig then
			dock._lastAnchorSig = sig
			local prevAnchorWin    = dockWin
			local firstColFirstBar = nil
			local shownInDock      = 0

			for j = 1, #list do
				local mobId = list[j]
				local barWin = MobileHealthBar and MobileHealthBar.GetWindowName(mobId)
				if barWin and DoesWindowNameExist(barWin) and MobileHealthBar.Handled[mobId] == false then
					if not dockVisible or dock.collapsed or shownInDock >= maxLim then
						if WindowGetShowing(barWin) then
							WindowSetShowing(barWin, false)
						end
					else
						shownInDock = shownInDock + 1
						if Artemis.UI and Artemis.UI.SetWindowScale then
							Artemis.UI.SetWindowScale(barWin, dockEffScale, false)
						end
						WindowClearAnchors(barWin)
						if cols == 2 and shownInDock == (perCol + 1) and firstColFirstBar then
							if expandLeft then
								WindowAddAnchor(barWin, "topleft", firstColFirstBar, "topright", -2, 0)
							else
								WindowAddAnchor(barWin, "topright", firstColFirstBar, "topleft", 2, 0)
							end
						else
							WindowAddAnchor(barWin, "bottomleft", prevAnchorWin, "topleft", 0, MobilesOnScreen.BAR_GAP)
						end
						if shownInDock == 1 then
							firstColFirstBar = barWin
						end
						if not WindowGetShowing(barWin) then
							WindowSetShowing(barWin, true)
						end
						prevAnchorWin = barWin
					end
				end
			end
		end
	end
end

function MobilesOnScreen.SetShowing(show)
	SetHUDSetting("ShowMobilesOnScreen", show == true)
	MobilesOnScreen.Hidden = not show
	MobilesOnScreen.RefreshLockAndCollapseVisuals()
	if show then
		MobilesOnScreen.ScanAndDockMobiles(true)
	else
		MobilesOnScreen.HandleAnchors()
	end
end

function MobilesOnScreen.UpdateAnchors()
	MobilesOnScreen.HandleAnchors()

	-- [BUG-052] Synchronize Z-order for docks that received newly created or moved bars
	if MobilesOnScreen._ZDirtyDocks then
		local dirty = MobilesOnScreen._ZDirtyDocks
		MobilesOnScreen._ZDirtyDocks = nil
		for dId, _ in pairs(dirty) do
			MobilesOnScreen.BringDockGroupToFront(dId)
		end
	end
end

----------------------------------------------------------------
-- FastTick & Module Lifecycle
----------------------------------------------------------------
function MobilesOnScreen.HasUnpopulatedOnScreenMobiles(preCandidates)
	local DS = Artemis and Artemis.DataStore
	if not DS or not DS.IsMobileStatusPopulated then
		return false
	end
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local candidates = preCandidates or MobilesOnScreen.CollectCandidateMobiles()
	for i = 1, #candidates do
		local id = tonumber(candidates[i]) or 0
		if id > 0 and id ~= playerId then
			local st = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[id]
			if not DS.IsMobileStatusPopulated(st) then
				return true
			end
		end
	end
	return false
end

function MobilesOnScreen.OnUpdate(timePassed)
	if MobilesOnScreen._FlashDockId and MobilesOnScreen._FlashDockUntil then
		local nowT = (Interface and Interface.TimeSinceLogin) or 0
		if nowT >= MobilesOnScreen._FlashDockUntil then
			local fId = MobilesOnScreen._FlashDockId
			MobilesOnScreen._FlashDockId = nil
			MobilesOnScreen._FlashDockUntil = nil
			MobilesOnScreen.RefreshDockVisuals(fId)
		end
	end
	if not GetHUDSetting("ShowMobilesOnScreen", true) or MobilesOnScreen.Hidden then
		return
	end
	local dt = tonumber(timePassed) or 0.05
	MobilesOnScreen.UpdateAccum = (MobilesOnScreen.UpdateAccum or 0) + dt
	if MobilesOnScreen.UpdateAccum >= 0.50 then
		MobilesOnScreen.UpdateAccum = 0
		local candidates = MobilesOnScreen.CollectCandidateMobiles()
		if MobilesOnScreen.HasUnpopulatedOnScreenMobiles(candidates) then
			if Artemis and Artemis.DataStore and Artemis.DataStore.WarmOnScreenMobiles then
				pcall(Artemis.DataStore.WarmOnScreenMobiles, 2)
			end
		end
		MobilesOnScreen.ScanAndDockMobiles(true, candidates)
	end
end

function MobilesOnScreen.FastTick()
	-- [BUG-092] Share single candidate collection per tick & adapt scan period to 0.50s in crowds (>= 30 mobiles)
	if GetHUDSetting("ShowMobilesOnScreen", true) and not MobilesOnScreen.Hidden then
		local scanThreshold = ((MobilesOnScreen._LastCandidateCount or 0) >= 30) and 10 or 5
		MobilesOnScreen.ScanAccum = (MobilesOnScreen.ScanAccum or 0) + 1
		if MobilesOnScreen.ScanAccum >= scanThreshold then
			MobilesOnScreen.ScanAccum = 0
			local candidates = MobilesOnScreen.CollectCandidateMobiles()
			MobilesOnScreen._LastCandidateCount = #candidates
			local hasPending = MobilesOnScreen.HasUnpopulatedOnScreenMobiles(candidates)
			if hasPending and Artemis and Artemis.DataStore and Artemis.DataStore.WarmOnScreenMobiles then
				pcall(Artemis.DataStore.WarmOnScreenMobiles, 2)
			end
			MobilesOnScreen.ScanAndDockMobiles(hasPending, candidates)
		end
	end
end

function MobilesOnScreen.OnCharacterSettingsUpdated()
	-- BUG-191: Reload saved dock config after C++ CHARACTER_SETTINGS_UPDATED unless user already edited docks in this session
	if MobilesOnScreen._UserModifiedInSession == true then
		return
	end

	local prevIds = {}
	for i = 1, #MobilesOnScreen.Docks do
		local d = MobilesOnScreen.Docks[i]
		if d and d.id then
			prevIds[d.id] = true
		end
	end

	MobilesOnScreen.LoadDocksConfig()

	local activeIds = {}
	for i = 1, #MobilesOnScreen.Docks do
		local d = MobilesOnScreen.Docks[i]
		if d and d.id then
			activeIds[d.id] = true
		end
	end

	-- Destroy any initial default dock windows that do not exist in the character's saved config
	for oldId, _ in pairs(prevIds) do
		if not activeIds[oldId] then
			local oldWin = MobilesOnScreen.GetDockWindowName(oldId)
			if DoesWindowNameExist(oldWin) then
				pcall(DestroyWindow, oldWin)
			end
			if Artemis and Artemis.UI and Artemis.UI.CleanupWindowRecords then
				pcall(Artemis.UI.CleanupWindowRecords, oldWin)
			end
			MobilesOnScreen.DockMobileLists[oldId] = nil
		end
	end

	-- Create or synchronize every saved dock window (name, border color, position, scale, lock/collapse)
	for i = 1, #MobilesOnScreen.Docks do
		local d = MobilesOnScreen.Docks[i]
		if d then
			MobilesOnScreen.CreateDockWindow(d)
			local win = MobilesOnScreen.GetDockWindowName(d.id)
			if DoesWindowNameExist(win) then
				local tx = math.floor(tonumber(d.x) or 208)
				local ty = math.floor(tonumber(d.y) or 150)
				WindowClearAnchors(win)
				WindowAddAnchor(win, "topleft", "Root", "topleft", tx, ty)
				MobilesOnScreen.ApplyDockScale(d.id, d.scalePct, false)
				MobilesOnScreen.RefreshDockTitle(d)
				MobilesOnScreen.RefreshDockVisuals(d.id)
			end
		end
	end

	MobilesOnScreen.RefreshLockAndCollapseVisuals()
	MobilesOnScreen.HandleAnchors()
end

function MobilesOnScreen.Initialize()
	MobilesOnScreen._LoadedFromSaved       = false
	MobilesOnScreen._UserModifiedInSession = false
	MobilesOnScreen.LoadDocksConfig()
	for i = 1, #MobilesOnScreen.Docks do
		MobilesOnScreen.CreateDockWindow(MobilesOnScreen.Docks[i])
	end
	MobilesOnScreen.RefreshLockAndCollapseVisuals()
	MobilesOnScreen.ScanAndDockMobiles(true)

	if Artemis.Scheduler then
		Artemis.Scheduler.Register("MobilesOnScreenFast", "fast", MobilesOnScreen.FastTick)
	end
end

function MobilesOnScreen.Shutdown()
	if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.Hide then
		Artemis.MobileArrow.Hide(nil, "mhb")
	end
	MobilesOnScreen.UnregisterGlobalMouseUp()
	if Artemis.Scheduler then
		Artemis.Scheduler.Unregister("MoSDockResizeDrag")
		Artemis.Scheduler.Unregister("MobilesOnScreenFast")
	end
	-- BUG-191: Never overwrite saved config with uninitialized defaults on early shutdown
	if MobilesOnScreen._LoadedFromSaved == true or MobilesOnScreen._UserModifiedInSession == true then
		MobilesOnScreen.SaveDocksConfig(true)
	end
	MobilesOnScreen.CloseRenameDialog()
	if DoesWindowNameExist(MobilesOnScreen.LISTENER_WIN) then
		DestroyWindow(MobilesOnScreen.LISTENER_WIN)
	end
end
