----------------------------------------------------------------
-- Dedicated Pet Health Bar Dock Module (Default UI PetWindow Successor)
-- File: Modules/PetWindow.lua
--
-- Faithful to Default UI's dedicated PetWindow architecture while providing
-- Artemis's 3D header controls, synchronized resize, and NameColor 2px bars:
--   * Data Source 1 (Pet List): WindowData.Pets (WindowData.Pets.PetId + Event)
--   * Data Source 2 (Follower Count [x/5]): WindowData.PlayerStatus
--     (Followers / MaxFollowers — always displays e.g. "ペット [1/5]" even when
--      mounted, stabled, or out of sight with 0 bars shown)
--   * Header Controls:
--       - Left: 3D Position Lock Icon (ui_icon_pos_locked / ui_icon_pos_unlocked)
--       - Center: "ペット [Followers/MaxFollowers]"
--       - Right: 3D Target Show/Hide Toggle Icon (ui_icon_mos_show / ui_icon_mos_hide)
--       - Bottom-Right: Drag-Resize Handle (65%..150%), synchronized with all
--         docked pet MobileHealthBar_<id> frames
----------------------------------------------------------------

Artemis = Artemis or {}
PetWindow = {}
Artemis.PetWindow = PetWindow

----------------------------------------------------------------
-- Constants & State
----------------------------------------------------------------
PetWindow.WINDOW_NAME       = "PetWindow"
PetWindow.LISTENER_WIN      = "ArtemisPetWinListener"
PetWindow.SAVE_KEY          = "ArtemisPetWindow_CfgV2"
PetWindow.LEGACY_SAVE_KEY   = "ArtemisPetWindow_CfgV1"
PetWindow.KNOWN_PETS_KEY    = "ArtemisPetWindow_KnownPetsV1"
PetWindow.MAX_KNOWN_PETS    = 12
PetWindow.AUTO_BORDER_ID    = "player"

PetWindow.HEADER_W          = 180
PetWindow.HEADER_H          = 24
PetWindow.BAR_OFFSET        = 0 -- BUG-417: 0px flush docking (matches MobilesOnScreen; avoids unscaled slit gap on shrink)
PetWindow.MIN_SCALE_PCT     = 65
PetWindow.MAX_SCALE_PCT     = 150
PetWindow.MAX_DOCK_PETS     = 8

PetWindow.Locked            = false
PetWindow.Collapsed         = false
PetWindow.ScalePct          = nil
PetWindow.PosX              = 182
PetWindow.PosY              = 132
PetWindow.BorderColor       = "player"

PetWindow.SortedPet            = {}   -- ordered array of pet mobileIds from WindowData.Pets.PetId
PetWindow.DockedPetList        = {}   -- currently docked pet mobileIds under PetWindow
PetWindow.DockedLookup         = {}   -- [mobileId] = true when currently docked in PetWindow
PetWindow.ReversePet           = {}   -- [mobileId] = true for all own pets in WindowData.Pets.PetId
PetWindow.KnownPets            = {}   -- [BUG-088] persisted own pet serials (max 12) for dead-pet relog recovery
PetWindow.KnownPetLookup       = {}   -- [mobileId] = true
PetWindow._LastRawPetsSet      = {}   -- [mobileId] = true from previous WindowData.Pets.PetId snapshot
PetWindow._PetDeadState        = {}   -- [mobileId] = bool (tracks IsDead true->false resurrection)
PetWindow._UserExtractedPets   = {}   -- [mobileId] = true ONLY when user explicitly extracted an already-docked pet bar
PetWindow.ReleasedBlacklist    = {}   -- [mobileId] = { at, minUntil } for released pets (beats stale C++ Pets/IsObjectIdPet)
PetWindow._PendingReleaseTarget = nil -- { id, expireAt } captured when user clicks ContextMenu "Release"
PetWindow._DeferredMosRescanAt  = 0
PetWindow._lastFollowers       = nil
PetWindow._TameBurstUntil      = 0
PetWindow._ReleaseBurstUntil   = 0
PetWindow._inUpdatePet         = false
PetWindow.LastMountedId        = -1
PetWindow.PollAccum            = 0
PetWindow._Moving              = false
PetWindow._ResizeState         = nil
PetWindow._lastTitleStr        = nil
PetWindow._lastTitleHidden     = nil
PetWindow._registeredPlayerId  = 0
PetWindow._lastPlayerNotoIdx   = -1

-- Maps C++ Notoriety + 1 (1..8) to shared DOCK_FRAME_PALETTE color IDs
PetWindow.NOTO_TO_COLOR_ID = {
	[1] = "blue",   -- NONE (fallback before packet arrives)
	[2] = "blue",   -- INNOCENT (青)
	[3] = "green",  -- FRIEND / Guild (緑)
	[4] = "grey",   -- CANATTACK (灰)
	[5] = "grey",   -- CRIMINAL (灰)
	[6] = "orange", -- ENEMY (橙)
	[7] = "red",    -- MURDERER / PK (赤)
	[8] = "yellow", -- INVULNERABLE (黄)
}

-- BUG-146 Plan A: Fixed Modern Dark Palette unified with Party / ControlBar / MobileHealthBar
PetWindow.HEADER_STYLE = {
	BG            = { r = 12,  g = 16,  b = 23,  a = 0.94 }, -- #0C1017
	Border        = { r = 78,  g = 88,  b = 104, a = 0.96 }, -- #4E5868 fixed 1px outer frame
	Text          = { r = 232, g = 240, b = 252 },
	TextHidden    = { r = 148, g = 160, b = 178 },
	BtnBG         = { r = 20,  g = 28,  b = 41,  a = 0.94 }, -- #141C29
	BtnBorder     = { r = 58,  g = 71,  b = 92,  a = 0.92 }, -- #3A475C
	BtnHover      = { r = 37,  g = 51,  b = 73,  a = 0.98 }, -- #253349
	BtnHoverBdr   = { r = 96,  g = 165, b = 250, a = 1.00 }, -- #60A5FA
	LockActiveBG  = { r = 45,  g = 33,  b = 12,  a = 0.95 }, -- #2D210C
	LockActiveBdr = { r = 217, g = 158, b = 38,  a = 0.98 }, -- #D99E26
	ShowActiveBG  = { r = 20,  g = 28,  b = 41,  a = 0.94 }, -- #141C29 understated normal slate
	ShowActiveBdr = { r = 58,  g = 71,  b = 92,  a = 0.92 }, -- #3A475C
	HideActiveBG  = { r = 46,  g = 20,  b = 22,  a = 0.95 }, -- #2E1416
	HideActiveBdr = { r = 220, g = 88,  b = 82,  a = 0.96 }, -- #DC5852
	ResizeBG      = { r = 20,  g = 28,  b = 41,  a = 0.94 }, -- #141C29
	ResizeBdr     = { r = 58,  g = 71,  b = 92,  a = 0.92 }, -- #3A475C
}

-- Modern accent color refinement for standard notoriety IDs on the left 2px vertical accent line
PetWindow.MODERN_ACCENT_MAP = {
	green  = { r = 34,  g = 197, b = 94,  a = 1.00 }, -- #22C55E
	blue   = { r = 0,   g = 130, b = 255, a = 1.00 }, -- #0082FF (BUG-149 Official Aura Blue)
	orange = { r = 245, g = 158, b = 11,  a = 1.00 }, -- #F59E0B
	red    = { r = 239, g = 68,  b = 68,  a = 1.00 }, -- #EF4444
	grey   = { r = 156, g = 163, b = 175, a = 1.00 }, -- #9CA3AF
	yellow = { r = 250, g = 204, b = 21,  a = 1.00 }, -- #FACC15
}

function PetWindow.GetLeftAccentColor()
	local raw = PetWindow.GetFrameColor()
	local id = raw and string.lower(tostring(raw.id or "")) or ""
	if PetWindow.MODERN_ACCENT_MAP[id] then
		return PetWindow.MODERN_ACCENT_MAP[id]
	end
	return raw or PetWindow.MODERN_ACCENT_MAP.green
end

function PetWindow.GetFramePalette()
	local TF = Artemis.TargetFilter
	if TF and type(TF.DOCK_FRAME_PALETTE) == "table" then
		return TF.DOCK_FRAME_PALETTE
	end
	return {
		{ id = "green", name = "ネーム緑 (味方・同盟)", r = 36, g = 224, b = 68, a = 1.00 },
	}
end

function PetWindow.GetPlayerNotorietyIndex()
	local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if pid <= 0 and Artemis.DataStore and Artemis.DataStore.GetPlayerStatus then
		local st = Artemis.DataStore.GetPlayerStatus()
		pid = (st and tonumber(st.playerId)) or 0
	end
	if pid > 0 and PetWindow._registeredPlayerId ~= pid then
		if Artemis.PlayerHUD and Artemis.PlayerHUD.EnsurePlayerRegistered then
			Artemis.PlayerHUD.EnsurePlayerRegistered(pid)
		elseif RegisterWindowData and WindowData then
			if WindowData.MobileName and WindowData.MobileName.Type then
				pcall(RegisterWindowData, WindowData.MobileName.Type, pid)
			end
			if WindowData.MobileStatus and WindowData.MobileStatus.Type then
				pcall(RegisterWindowData, WindowData.MobileStatus.Type, pid)
			end
		end
		PetWindow._registeredPlayerId = pid
	end

	if Artemis.PlayerHUD and Artemis.PlayerHUD.GetPlayerNotorietyIndex then
		return Artemis.PlayerHUD.GetPlayerNotorietyIndex(pid)
	end
	if pid > 0 and WindowData then
		if WindowData.MobileName and WindowData.MobileName[pid] and WindowData.MobileName[pid].Notoriety ~= nil then
			local n = (tonumber(WindowData.MobileName[pid].Notoriety) or 0) + 1
			if n >= 2 and n <= 8 then return n end
		end
		if WindowData.MobileStatus and WindowData.MobileStatus[pid] and WindowData.MobileStatus[pid].Notoriety ~= nil then
			local n = (tonumber(WindowData.MobileStatus[pid].Notoriety) or 0) + 1
			if n >= 2 and n <= 8 then return n end
		end
	end
	return 2
end

function PetWindow.GetPlayerNotoColorEntry()
	local notoIdx = PetWindow.GetPlayerNotorietyIndex()
	local cId = PetWindow.NOTO_TO_COLOR_ID[notoIdx] or "blue"
	local TF = Artemis.TargetFilter
	if TF and TF.GetDockFrameColor then
		return TF.GetDockFrameColor(cId, "blue")
	end
	return { id = "blue", name = "ネーム青 (イノセント)", r = 0, g = 130, b = 255, a = 1.00 }
end

function PetWindow.NormalizeBorderColorId(colorId, fallbackId)
	local s = string.lower(tostring(colorId or ""))
	if s == PetWindow.AUTO_BORDER_ID then
		return PetWindow.AUTO_BORDER_ID
	end
	if s == "" and (fallbackId == nil or fallbackId == PetWindow.AUTO_BORDER_ID) then
		return PetWindow.AUTO_BORDER_ID
	end
	local TF = Artemis.TargetFilter
	if TF and TF.NormalizeDockFrameColorId then
		local fb = (fallbackId and fallbackId ~= PetWindow.AUTO_BORDER_ID) and fallbackId or "blue"
		local norm = TF.NormalizeDockFrameColorId(s, fb)
		if TF.DOCK_FRAME_COLOR_MAP and TF.DOCK_FRAME_COLOR_MAP[s] then
			return norm
		end
		if fallbackId == PetWindow.AUTO_BORDER_ID or fallbackId == nil then
			return PetWindow.AUTO_BORDER_ID
		end
		return norm
	end
	return PetWindow.AUTO_BORDER_ID
end

function PetWindow.GetFrameColor()
	local mode = PetWindow.NormalizeBorderColorId(PetWindow.BorderColor, PetWindow.AUTO_BORDER_ID)
	if mode == PetWindow.AUTO_BORDER_ID then
		return PetWindow.GetPlayerNotoColorEntry()
	end
	local TF = Artemis.TargetFilter
	if TF and TF.GetDockFrameColor then
		return TF.GetDockFrameColor(mode, "blue")
	end
	return PetWindow.HEADER_STYLE.Border
end

function PetWindow.GetFrameColorDisplayLabel()
	local col = PetWindow.GetFrameColor()
	local cName = tostring((col and col.name) or "ネーム青")
	if PetWindow.NormalizeBorderColorId(PetWindow.BorderColor, PetWindow.AUTO_BORDER_ID) == PetWindow.AUTO_BORDER_ID then
		return "プレイヤー連動: " .. cName
	end
	return cName
end

----------------------------------------------------------------
-- Internal Helpers
----------------------------------------------------------------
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
	if n < PetWindow.MIN_SCALE_PCT then n = PetWindow.MIN_SCALE_PCT end
	if n > PetWindow.MAX_SCALE_PCT then n = PetWindow.MAX_SCALE_PCT end
	return n
end

local function SplitStr(str, sep)
	local out = {}
	if type(str) ~= "string" or str == "" then return out end
	local pattern = string.format("([^%s]*)", sep)
	local pos = 1
	local len = string.len(str)
	while pos <= len + 1 do
		local s, e, cap = string.find(str, pattern, pos)
		if not s then break end
		table.insert(out, cap or "")
		pos = e + 2
		if e + 1 > len then break end
	end
	return out
end

----------------------------------------------------------------
-- Scale & Persistence
----------------------------------------------------------------
function PetWindow.GetScalePct()
	local fallback = (MobileHealthBar and MobileHealthBar.GetScalePct and MobileHealthBar.GetScalePct()) or 100
	return ClampScalePct(tonumber(PetWindow.ScalePct) or fallback)
end

function PetWindow.GetEffectiveScale()
	local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	return baseScale * (PetWindow.GetScalePct() / 100.0)
end

function PetWindow.SyncPositionFromScreen()
	local win = PetWindow.WINDOW_NAME
	if DoesWindowNameExist(win) and WindowGetScreenPosition then
		local sx, sy = WindowGetScreenPosition(win)
		local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
		if sx and sy then
			local ux = math.floor((sx / baseScale) + 0.5)
			local uy = math.floor((sy / baseScale) + 0.5)
			if ux >= 0 and uy >= 0 and ux < 3000 and uy < 2000 then
				PetWindow.PosX = ux
				PetWindow.PosY = uy
				if Interface and Interface.SaveNumber then
					Interface.SaveNumber("ArtemisPosV3_" .. win .. "_X", ux)
					Interface.SaveNumber("ArtemisPosV3_" .. win .. "_Y", uy)
				end
			end
		end
	end
end

function PetWindow.SaveConfig(skipScreenSync)
	if not Interface or not Interface.SaveString then
		return
	end
	-- BUG-292: When saving right after programmatic WindowAddAnchor (same frame), skip WindowGetScreenPosition reverse-read
	if skipScreenSync == true then
		local win = PetWindow.WINDOW_NAME or "PetWindow"
		local px = math.floor(tonumber(PetWindow.PosX) or 24)
		local py = math.floor(tonumber(PetWindow.PosY) or 150)
		PetWindow.PosX = px
		PetWindow.PosY = py
		if Interface.SaveNumber then
			Interface.SaveNumber("ArtemisPosV3_" .. win .. "_X", px)
			Interface.SaveNumber("ArtemisPosV3_" .. win .. "_Y", py)
		end
	else
		PetWindow.SyncPositionFromScreen()
	end
	local rec = table.concat({
		PetWindow.Locked and "1" or "0",
		PetWindow.Collapsed and "1" or "0",
		tostring(PetWindow.GetScalePct()),
		tostring(math.floor(tonumber(PetWindow.PosX) or 24)),
		tostring(math.floor(tonumber(PetWindow.PosY) or 150)),
		PetWindow.NormalizeBorderColorId(PetWindow.BorderColor, PetWindow.AUTO_BORDER_ID),
	}, "|")
	Interface.SaveString(PetWindow.SAVE_KEY, rec)
	if Interface.SaveBoolean then
		Interface.SaveBoolean("PetWindowLocked", PetWindow.Locked)
		Interface.SaveBoolean("PetWindowHidden", PetWindow.Collapsed)
	end
end

function PetWindow.LoadConfig()
	local defScale = (MobileHealthBar and MobileHealthBar.GetScalePct and MobileHealthBar.GetScalePct()) or 90
	PetWindow.Locked      = (Interface and Interface.LoadBoolean and Interface.LoadBoolean("PetWindowLocked", false)) or false
	PetWindow.Collapsed   = (Interface and Interface.LoadBoolean and Interface.LoadBoolean("PetWindowHidden", false)) or false
	PetWindow.ScalePct    = defScale
	PetWindow.PosX        = 182
	PetWindow.PosY        = 132
	PetWindow.BorderColor = PetWindow.AUTO_BORDER_ID

	local loadedAny = false
	if Interface and Interface.LoadString then
		-- 1. Load V2 config (supports "player" auto-sync + 16-color manual override)
		local rawW = Interface.LoadString(PetWindow.SAVE_KEY, "")
		local raw = (type(rawW) == "wstring" and WStringToString(rawW)) or tostring(rawW or "")
		if raw ~= "" then
			local f = SplitStr(raw, "|")
			if #f >= 5 then
				PetWindow.Locked      = (f[1] == "1")
				PetWindow.Collapsed   = (f[2] == "1")
				PetWindow.ScalePct    = ClampScalePct(tonumber(f[3]) or defScale)
				PetWindow.PosX        = tonumber(f[4]) or 182
				PetWindow.PosY        = tonumber(f[5]) or 132
				PetWindow.BorderColor = PetWindow.NormalizeBorderColorId(f[6], PetWindow.AUTO_BORDER_ID)
				loadedAny = true
			end
		end

		-- 2. Smooth migration from V1 config (preserves position/scale/lock while upgrading BorderColor to "player" auto-sync)
		if not loadedAny then
			local v1RawW = Interface.LoadString(PetWindow.LEGACY_SAVE_KEY, "")
			local v1Raw = (type(v1RawW) == "wstring" and WStringToString(v1RawW)) or tostring(v1RawW or "")
			if v1Raw ~= "" then
				local f = SplitStr(v1Raw, "|")
				if #f >= 5 then
					PetWindow.Locked      = (f[1] == "1")
					PetWindow.Collapsed   = (f[2] == "1")
					PetWindow.ScalePct    = ClampScalePct(tonumber(f[3]) or defScale)
					PetWindow.PosX        = tonumber(f[4]) or 182
					PetWindow.PosY        = tonumber(f[5]) or 132
					PetWindow.BorderColor = PetWindow.AUTO_BORDER_ID
					loadedAny = true
				end
			end
		end

		-- 3. One-time smooth migration if user had Dock #2 ("自分のペットのみ") in ArtemisMoS_DocksV2
		if not loadedAny then
			local mosRawW = Interface.LoadString("ArtemisMoS_DocksV2", "")
			local mosRaw = (type(mosRawW) == "wstring" and WStringToString(mosRawW)) or tostring(mosRawW or "")
			if mosRaw ~= "" then
				local entries = SplitStr(mosRaw, ";")
				for i = 1, #entries do
					local mf = SplitStr(entries[i], "|")
					if #mf >= 8 and mf[8] == "1" then
						PetWindow.Locked    = (mf[4] == "1")
						PetWindow.Collapsed = (mf[5] == "1")
						if mf[10] then PetWindow.PosX = tonumber(mf[10]) or 24 end
						if mf[11] then PetWindow.PosY = tonumber(mf[11]) or 150 end
						if mf[12] then PetWindow.ScalePct = ClampScalePct(tonumber(mf[12]) or defScale) end
						break
					end
				end
			end
		end
	end

	if Interface and Interface.LoadNumber then
		local vx = Interface.LoadNumber("ArtemisPosV3_" .. PetWindow.WINDOW_NAME .. "_X", nil)
		local vy = Interface.LoadNumber("ArtemisPosV3_" .. PetWindow.WINDOW_NAME .. "_Y", nil)
		if vx ~= nil and vy ~= nil and vx >= 0 and vy >= 0 and vx < 3000 and vy < 2000 then
			PetWindow.PosX = vx
			PetWindow.PosY = vy
		end
	end
end

function PetWindow.ApplyScale(scalePct, persist, skipScreenSync)
	PetWindow.ScalePct = ClampScalePct(scalePct)
	local effScale = PetWindow.GetEffectiveScale()
	local forceUpdate = (persist ~= false) or (skipScreenSync == true)

	local win = PetWindow.WINDOW_NAME
	if DoesWindowNameExist(win) then
		if Artemis.UI and Artemis.UI.SetWindowScale then
			Artemis.UI.SetWindowScale(win, effScale, forceUpdate)
		else
			WindowSetScale(win, effScale)
		end
	end

	for i = 1, #PetWindow.DockedPetList do
		local petId = PetWindow.DockedPetList[i]
		local barWin = MobileHealthBar and MobileHealthBar.GetWindowName(petId)
		if barWin and DoesWindowNameExist(barWin) and MobileHealthBar.Handled[petId] == false then
			if Artemis.UI and Artemis.UI.SetWindowScale then
				Artemis.UI.SetWindowScale(barWin, effScale, forceUpdate)
			else
				WindowSetScale(barWin, effScale)
			end
		end
	end

	PetWindow.UpdateAnchors()
	if persist ~= false then
		PetWindow.SaveConfig(skipScreenSync == true)
	end
end

----------------------------------------------------------------
-- Window Creation & Visual Refresh
----------------------------------------------------------------
function PetWindow.IsShowing()
	-- BUG-078: RestorePetDock toggle & right-click hide were removed; always return true so legacy OFF profiles recover automatically
	return true
end

function PetWindow.SetShowing(show)
	local flag = (show == true)
	SetHUDSetting("ShowPetWindow", flag)
	PetWindow.RefreshVisuals()
	if not flag then
		if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.Hide then
			Artemis.MobileArrow.Hide(nil, "mhb")
		end
		PetWindow.ClearDockedBars()
	else
		PetWindow.UpdatePet()
	end
	if MobilesOnScreen and MobilesOnScreen.ScanAndDockMobiles then
		MobilesOnScreen.ScanAndDockMobiles(true)
	end
end

function PetWindow.ShowWindow()
	PetWindow.SetShowing(true)
end

function PetWindow.HideAll()
	PetWindow.SetShowing(false)
end

function PetWindow.CreateDockWindow()
	local UI = Artemis.UI
	local win = PetWindow.WINDOW_NAME
	local st = PetWindow.HEADER_STYLE
	local effScale = PetWindow.GetEffectiveScale()

	if not DoesWindowNameExist(win) then
		UI.CreateWindow({
			name          = win,
			width         = PetWindow.HEADER_W,
			height        = PetWindow.HEADER_H,
			point         = "topleft",
			x             = tonumber(PetWindow.PosX) or 24,
			y             = tonumber(PetWindow.PosY) or 150,
			visible       = PetWindow.IsShowing(),
			movable       = false,
			popable       = false,
			ignoreLock    = true,
			savePos       = true,
			showAccent    = false,
			bg            = st.BG,
			border        = st.Border,
			onLButtonDown = function(wnd, flags, x, y)
				PetWindow.OnHeaderLButtonDown(wnd, flags, x, y)
			end,
			onLButtonUp   = function(wnd, flags, x, y)
				PetWindow.OnHeaderLButtonUp(wnd, flags, x, y)
			end,
			onRClick      = function(wnd, flags, x, y)
				PetWindow.OpenContextMenu()
			end,
			onMouseOver   = function(wnd)
				PetWindow.OnHeaderMouseOver(wnd)
			end,
			onMouseOverEnd = function(wnd)
				if MobileHealthBar and MobileHealthBar.OnMouseOverEnd then
					MobileHealthBar.OnMouseOverEnd()
				end
			end,
			isScaleLocked = function()
				return PetWindow.Locked == true
			end,
			onCtrlWheel = function(_, delta)
				local steps = { 65, 70, 80, 90, 100, 110, 120, 130, 140, 150 }
				local nextPct = UI.StepChoiceValue(PetWindow.GetScalePct(), steps, delta)
				if nextPct then
					PetWindow.ApplyScale(nextPct, true)
				end
			end,
		})

		-- BUG-146 Plan A: 1px slate outer border (#4E5868) + #0C1017 dark BG + left 2px vertical accent line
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
				WindowSetDimensions(accName, 2, PetWindow.HEADER_H - 2)
			end
		end

		-- 1. Left Position Lock Icon Button (x=5, y=3, w=18, h=18)
		UI.CreateIconButton(win, win .. "LockBtn", {
			icon        = PetWindow.Locked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked",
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
			tooltip     = "ペットドックの位置・サイズをロック / 解除",
			onClick     = function()
				PetWindow.ToggleLock()
			end,
			onRClick    = function()
				PetWindow.OpenContextMenu()
			end,
		})

		-- 2. Centered Title Label: "ペット [Followers/MaxFollowers]" (x=25, y=3, w=113, h=18)
		UI.CreateLabel(win, win .. "Title", {
			text      = "ペット [0/5]",
			x         = 25,
			y         = 3,
			width     = 113,
			height    = 18,
			align     = "center",
			wordWrap  = false,
			color     = st.Text,
			fontScale = 0.72,
		})

		-- 3. Right Target Show / Hide Toggle Icon Button (x=140, y=3, w=18, h=18)
		UI.CreateIconButton(win, win .. "ShowToggleBtn", {
			icon        = PetWindow.Collapsed and "ui_icon_mos_hide" or "ui_icon_mos_show",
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
			tooltip     = "ペットHPバーの表示 / 非表示を切り替え",
			onClick     = function()
				PetWindow.ToggleCollapse()
			end,
			onRClick    = function()
				PetWindow.OpenContextMenu()
			end,
		})

		-- 4. Right Drag-Resize Handle Icon Button (x=161, y=5, w=14, h=14)
		UI.CreateIconButton(win, win .. "ResizeBtn", {
			icon        = "ui_icon_size_unlocked",
			x           = PetWindow.HEADER_W - 19,
			y           = 5,
			width       = 14,
			height      = 14,
			iconSize    = 11,
			noStripe    = true,
			bg          = st.ResizeBG,
			border      = st.ResizeBdr,
			hoverBg     = st.BtnHover,
			hoverBorder = st.BtnHoverBdr,
			tooltip     = "ドラッグしてペットドックとペットHPバーのサイズを変更",
			onMouseDown = function()
				PetWindow.BeginResize()
			end,
			onRClick    = function()
				PetWindow.OpenContextMenu()
			end,
		})

		if SnapUtils and SnapUtils.SnappableWindows then
			SnapUtils.SnappableWindows[win] = true
		end
	end

	if Artemis.UI and Artemis.UI.SetWindowScale then
		Artemis.UI.SetWindowScale(win, effScale, true)
	end
	PetWindow.RefreshVisuals()
end

function PetWindow.UpdateFollowers()
	local win = PetWindow.WINDOW_NAME
	local titleLbl = win .. "Title"
	if not DoesWindowNameExist(titleLbl) then
		return
	end

	local curF = 0
	local maxF = 5
	if WindowData and WindowData.PlayerStatus then
		curF = tonumber(WindowData.PlayerStatus.Followers) or 0
		local mf = tonumber(WindowData.PlayerStatus.MaxFollowers) or 0
		if mf > 0 then maxF = mf end
	end

	local displayStr = string.format("ペット [%d/%d]", curF, maxF)
	if PetWindow._lastTitleStr ~= displayStr then
		PetWindow._lastTitleStr = displayStr
		if WindowUtils and WindowUtils.FitTextToLabel then
			WindowUtils.FitTextToLabel(titleLbl, Artemis.W(displayStr))
		else
			LabelSetText(titleLbl, Artemis.W(displayStr))
		end
	end

	if PetWindow._lastTitleHidden ~= PetWindow.Collapsed then
		PetWindow._lastTitleHidden = PetWindow.Collapsed
		local st = PetWindow.HEADER_STYLE
		local titleCol = PetWindow.Collapsed and st.TextHidden or st.Text
		LabelSetTextColor(titleLbl, titleCol.r, titleCol.g, titleCol.b)
	end

	-- Detect immediate Follower slot transitions (tame / summon / release / stable)
	local hasLoadedStatus = (WindowData and WindowData.PlayerStatus and (tonumber(WindowData.PlayerStatus.MaxFollowers) or 0) > 0)
	if hasLoadedStatus then
		local prevF = PetWindow._lastFollowers
		PetWindow._lastFollowers = curF
		if prevF ~= nil and curF ~= prevF then
			local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
			PetWindow._needSync = true
			if curF > prevF then
				-- Newly tamed / summoned / unstabled pet: burst-probe on-screen mobiles & clear release blacklist on re-tame
				PetWindow._PendingReleaseTarget = nil
				PetWindow._TameBurstUntil = now + 2.5
				if PetWindow.ProbeOnScreenForNewPets then
					pcall(PetWindow.ProbeOnScreenForNewPets, true)
				end
			else
				-- Pet released / stabled / dismissed: immediately evict released pet(s) & hand off to MobilesOnScreen
				PetWindow._ReleaseBurstUntil = now + 2.5
				if PetWindow.MarkReleasedPetsOnFollowerDrop then
					pcall(PetWindow.MarkReleasedPetsOnFollowerDrop, curF)
				end
			end
			if not PetWindow._inUpdatePet and PetWindow.UpdatePet then
				PetWindow.UpdatePet()
			end
		end
	end
end

function PetWindow.RefreshVisuals()
	local win = PetWindow.WINDOW_NAME
	if not DoesWindowNameExist(win) then
		return
	end

	local UI = Artemis.UI
	local st = PetWindow.HEADER_STYLE
	local visible = PetWindow.IsShowing()
	if WindowGetShowing(win) ~= visible then
		WindowSetShowing(win, visible)
	end

	-- BUG-146 Plan A: Fixed #0C1017 dark BG + 1px #4E5868 slate frame + left 2px notoriety/custom accent line
	local accentCol = PetWindow.GetLeftAccentColor()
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

	if UI.UpdateIconButton and DoesWindowNameExist(win .. "LockBtn") then
		UI.UpdateIconButton(win .. "LockBtn", {
			icon    = PetWindow.Locked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked",
			bg      = PetWindow.Locked and st.LockActiveBG or st.BtnBG,
			border  = PetWindow.Locked and st.LockActiveBdr or st.BtnBorder,
			tooltip = PetWindow.Locked
				and "位置ロック中（クリックで位置・サイズ変更を解除）"
				or  "位置ロック解除中（クリックで位置・サイズを固定）",
		})
	end

	if UI.UpdateIconButton and DoesWindowNameExist(win .. "ShowToggleBtn") then
		UI.UpdateIconButton(win .. "ShowToggleBtn", {
			icon    = PetWindow.Collapsed and "ui_icon_mos_hide" or "ui_icon_mos_show",
			bg      = PetWindow.Collapsed and st.HideActiveBG or st.ShowActiveBG,
			border  = PetWindow.Collapsed and st.HideActiveBdr or st.ShowActiveBdr,
			tooltip = PetWindow.Collapsed
				and "ペットHPバーを非表示中（クリックで再表示する）"
				or  "ペットHPバーを表示中（クリックで非表示にする）",
		})
	end

	if DoesWindowNameExist(win .. "ResizeBtn") then
		if UI.UpdateIconButton then
			UI.UpdateIconButton(win .. "ResizeBtn", {
				bg     = st.ResizeBG,
				border = st.ResizeBdr,
			})
		end
		WindowSetShowing(win .. "ResizeBtn", visible and (not PetWindow.Locked))
	end

	PetWindow._lastTitleHidden = nil
	PetWindow.UpdateFollowers()
end

function PetWindow.SetBorderColor(colorId)
	PetWindow.BorderColor = PetWindow.NormalizeBorderColorId(colorId, PetWindow.AUTO_BORDER_ID)
	PetWindow.RefreshVisuals()
	PetWindow.SaveConfig()
end

function PetWindow.ApplyTheme()
	-- PetWindow is 100% immune to UI Gump Themes; re-assert fixed dark interior & 16-color frame
	PetWindow.RefreshVisuals()
end

----------------------------------------------------------------
-- Move Drag, Synchronized Resize Drag & Item Drop
----------------------------------------------------------------
function PetWindow.EnsureInteractionListener()
	local lWin = PetWindow.LISTENER_WIN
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

function PetWindow.RegisterGlobalMouseUp()
	local lWin = PetWindow.EnsureInteractionListener()
	if SystemData and SystemData.Events and SystemData.Events.L_BUTTON_UP_PROCESSED then
		WindowUnregisterEventHandler(lWin, SystemData.Events.L_BUTTON_UP_PROCESSED)
		WindowRegisterEventHandler(lWin, SystemData.Events.L_BUTTON_UP_PROCESSED, "PetWindow.OnInteractionMouseUp")
	end
end

function PetWindow.UnregisterGlobalMouseUp()
	local lWin = PetWindow.LISTENER_WIN
	if DoesWindowNameExist(lWin) and SystemData and SystemData.Events and SystemData.Events.L_BUTTON_UP_PROCESSED then
		WindowUnregisterEventHandler(lWin, SystemData.Events.L_BUTTON_UP_PROCESSED)
	end
end

-- [BUG-052] Raise PetWindow header and all visible docked pet bars together in DEFAULT layer
function PetWindow.BringDockGroupToFront()
	local UI = Artemis and Artemis.UI
	if not UI or not UI.RaiseWindowInDefaultLayer then
		return
	end
	local win = PetWindow.WINDOW_NAME
	if DoesWindowNameExist(win) and WindowGetShowing(win) then
		UI.RaiseWindowInDefaultLayer(win)
	end
	local list = PetWindow.DockedPetList
	if list and MobileHealthBar and MobileHealthBar.GetWindowName then
		for i = 1, #list do
			local petId = list[i]
			if petId and MobileHealthBar.Handled[petId] == false then
				local barWin = MobileHealthBar.GetWindowName(petId)
				if DoesWindowNameExist(barWin) and WindowGetShowing(barWin) then
					UI.RaiseWindowInDefaultLayer(barWin)
				end
			end
		end
	end
end

function PetWindow.OnHeaderLButtonDown(wnd, flags, x, y)
	PetWindow.BringDockGroupToFront()
	if PetWindow.Locked then
		return
	end
	local win = PetWindow.WINDOW_NAME
	if not DoesWindowNameExist(win) then return end

	PetWindow._Moving = true
	WindowSetMoving(win, true)
	if SnapUtils and SnapUtils.StartWindowSnap and SnapUtils.CurWindow ~= win then
		pcall(SnapUtils.StartWindowSnap, win)
	end
	PetWindow.RegisterGlobalMouseUp()
end

function PetWindow.OnHeaderLButtonUp(wnd, flags, x, y)
	-- Support dropping an item (food/potion/bandage) onto PetWindow header when 1+ pet is active
	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
		local firstPet = PetWindow.DockedPetList[1] or PetWindow.SortedPet[1]
		if firstPet and firstPet > 0 and DragSlotDropObjectToObject then
			DragSlotDropObjectToObject(firstPet)
		end
	end

	local win = PetWindow.WINDOW_NAME
	if DoesWindowNameExist(win) then
		WindowSetMoving(win, false)
		if Artemis.UI and Artemis.UI.SaveWindowPos then
			Artemis.UI.SaveWindowPos(win)
		end
	end
	PetWindow.SyncPositionFromScreen()
	PetWindow._Moving = false
	if not PetWindow._ResizeState then
		PetWindow.UnregisterGlobalMouseUp()
	end
	PetWindow.SaveConfig()
end

function PetWindow.BeginResize()
	if PetWindow.Locked then
		return
	end
	local win = PetWindow.WINDOW_NAME
	if not DoesWindowNameExist(win) or not WindowGetScreenPosition then
		return
	end

	WindowSetMoving(win, false)
	local sx, sy = WindowGetScreenPosition(win)
	if not sx or not sy then return end

	local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local ux = math.floor((sx / uiScale) + 0.5)
	local uy = math.floor((sy / uiScale) + 0.5)

	WindowClearAnchors(win)
	WindowAddAnchor(win, "topleft", "Root", "topleft", ux, uy)
	PetWindow.PosX = ux
	PetWindow.PosY = uy

	local startPct = PetWindow.GetScalePct()
	local effScale = PetWindow.GetEffectiveScale()
	local mx = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.x))
		or (sx + PetWindow.HEADER_W * effScale)
	local my = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y))
		or (sy + PetWindow.HEADER_H * effScale)

	PetWindow._ResizeState = {
		winName  = win,
		startMX  = mx,
		startMY  = my,
		startPct = startPct,
		livePct  = startPct,
		uiScale  = uiScale,
	}

	PetWindow.RegisterGlobalMouseUp()
	if Artemis.Scheduler then
		Artemis.Scheduler.Register("PetWindowResizeDrag", "frame", PetWindow.OnResizeDragTick)
	end
end

function PetWindow.OnResizeDragTick()
	local rs = PetWindow._ResizeState
	if not rs then
		if Artemis.Scheduler then
			Artemis.Scheduler.Unregister("PetWindowResizeDrag")
		end
		return
	end
	if not DoesWindowNameExist(rs.winName) or not WindowGetShowing(rs.winName) then
		PetWindow.OnInteractionMouseUp()
		return
	end

	local mx = SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.x)
	local my = SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y)
	if not mx or not my then return end

	local spanPx = math.max(140, PetWindow.HEADER_W * rs.uiScale)
	local dxPct = ((mx - rs.startMX) / spanPx) * 100.0
	local dyPct = ((my - rs.startMY) / spanPx) * 100.0
	local deltaPct = (math.abs(dxPct) >= math.abs(dyPct)) and dxPct or dyPct
	local nextPct = ClampScalePct(rs.startPct + deltaPct)

	if nextPct ~= rs.livePct then
		rs.livePct = nextPct
		PetWindow.ApplyScale(nextPct, false)
	end
end

function PetWindow.OnInteractionMouseUp()
	PetWindow.UnregisterGlobalMouseUp()
	if Artemis.Scheduler then
		Artemis.Scheduler.Unregister("PetWindowResizeDrag")
	end

	local didMove = false
	if PetWindow._Moving then
		PetWindow._Moving = false
		local win = PetWindow.WINDOW_NAME
		if DoesWindowNameExist(win) then
			WindowSetMoving(win, false)
			if Artemis.UI and Artemis.UI.SaveWindowPos then
				Artemis.UI.SaveWindowPos(win)
			end
		end
		PetWindow.SyncPositionFromScreen()
		didMove = true
	end

	if PetWindow._ResizeState then
		local rs = PetWindow._ResizeState
		PetWindow._ResizeState = nil
		PetWindow.ApplyScale(rs.livePct, true)
		if Artemis.UI and Artemis.UI.SaveWindowPos and DoesWindowNameExist(rs.winName) then
			Artemis.UI.SaveWindowPos(rs.winName)
		end
		didMove = false
	end

	if didMove then
		PetWindow.SaveConfig()
	end
end

function PetWindow.OnHeaderMouseOver(wnd)
	if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.Hide then
		Artemis.MobileArrow.Hide(nil, "mhb")
	end
	local W = (Artemis and Artemis.W) or StringToWString
	local scalePct = PetWindow.GetScalePct()
	local lockStr = PetWindow.Locked and "ロック中" or "移動・リサイズ可"
	local visStr = PetWindow.Collapsed and "非表示中" or "表示中"
	local curF = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.Followers)) or 0
	local maxF = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.MaxFollowers)) or 5
	if maxF <= 0 then maxF = 5 end

	local frameLabel = PetWindow.GetFrameColorDisplayLabel()
	if ItemProperties and ItemProperties.SetActiveItem then
		ItemProperties.SetActiveItem({
			windowName = wnd,
			itemId     = 6199,
			itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
			title      = W(string.format("ペット専用ドック: ペット [%d/%d]", curF, maxF)),
			body       = W("データ取得: WindowData.Pets (配下ペット専用) ＋ フォロワースロット数"
				.. "\n枠の色: " .. frameLabel .. " (テーマ非干渉・ペット枠も連動)"
				.. "\nペットHPバー: " .. visStr .. "（騎乗中・視界外のペットはバーのみ自動非表示）"
				.. "\n表示サイズ: " .. tostring(scalePct) .. "% (" .. lockStr .. ")"
				.. "\n\n[左アイコン] 位置ロック切替  [目アイコン] ペットHPバーの表示/非表示"
				.. "\n[Ctrl+ホイール / 右下ハンドル] ドック＆ペット枠の連動リサイズ"
				.. "\n[バー左ドラッグ] 引き抜き配置（[X]でペットドックへ戻す）"
				.. "\n[右クリック] プレイヤー色連動 / 16色枠変更・引き抜き回収・サイズ選択"),
		})
	end
end

function PetWindow.ToggleLock()
	PetWindow.Locked = not PetWindow.Locked
	local win = PetWindow.WINDOW_NAME
	if PetWindow.Locked and DoesWindowNameExist(win) then
		WindowSetMoving(win, false)
	end
	PetWindow.RefreshVisuals()
	PetWindow.SaveConfig()
end

function PetWindow.LockMe()
	PetWindow.ToggleLock()
end

function PetWindow.ToggleCollapse()
	PetWindow.Collapsed = not PetWindow.Collapsed
	PetWindow.RefreshVisuals()
	PetWindow.UpdateAnchors()
	PetWindow.SaveConfig()
end

function PetWindow.HidePet()
	PetWindow.Collapsed = true
	if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.Hide then
		Artemis.MobileArrow.Hide(nil, "mhb")
	end
	PetWindow.RefreshVisuals()
	PetWindow.UpdateAnchors()
	PetWindow.SaveConfig()
end

function PetWindow.ShowPet()
	PetWindow.Collapsed = false
	PetWindow.RefreshVisuals()
	PetWindow.UpdatePet()
	PetWindow.SaveConfig()
end

----------------------------------------------------------------
-- Right-Click Context Menu
----------------------------------------------------------------
function PetWindow.OpenContextMenu()
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then
		return
	end
	ContextMenu.CleanUp()
	local W = (Artemis and Artemis.W) or StringToWString
	local curPct = PetWindow.GetScalePct()

	ContextMenu.CreateLuaContextMenuItemWithString(
		W(PetWindow.Locked and "★ 位置・サイズロックを解除する" or "    位置・サイズをロックする"),
		0, 6101, 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(PetWindow.Collapsed and "    ペットHPバーを表示する" or "★ ペットHPバーを非表示にする"),
		0, 6102, 0, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("◀ 引き抜き中のペットHPバーをすべてドックへ戻す"),
		0, 6103, 0, false
	)
	if Artemis.AnimalLore then
		local showGauge = Artemis.AnimalLore.GetShowPetBarGauge and Artemis.AnimalLore.GetShowPetBarGauge()
		ContextMenu.CreateLuaContextMenuItemWithString(
			W((showGauge and "★ " or "    ") .. "ペットHPバーに育成進捗ゲージを統合表示"),
			0, 6106, 0, false
		)
		ContextMenu.CreateLuaContextMenuItemWithString(
			W("⚙ ペット / 動物学・育成の設定を開く"),
			0, 6107, 0, false
		)
	end

	-- Frame Color Submenu: Player NameColor Auto-Sync (Default) + 16-Color Palette
	local palette = PetWindow.GetFramePalette()
	local curColorId = PetWindow.NormalizeBorderColorId(PetWindow.BorderColor, PetWindow.AUTO_BORDER_ID)
	local curColorEntry = PetWindow.GetFrameColor()
	local playerNotoEntry = PetWindow.GetPlayerNotoColorEntry()
	local colorSub = {
		{
			str         = W("プレイヤーのネームカラー連動 (自動: " .. tostring(playerNotoEntry.name or "ネーム青") .. ")"),
			flags       = 0,
			returnCode  = 6700,
			param       = 0,
			pressed     = (curColorId == PetWindow.AUTO_BORDER_ID),
			swatchColor = playerNotoEntry,
		},
	}
	for i = 1, #palette do
		local pal = palette[i]
		local isCur = (pal.id == curColorId)
		table.insert(colorSub, {
			str         = W(pal.name),
			flags       = 0,
			returnCode  = 6700 + i,
			param       = 0,
			pressed     = isCur,
			swatchColor = pal,
		})
	end
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("枠の色を変更 (" .. PetWindow.GetFrameColorDisplayLabel() .. ")"),
		0, 0, "null", false, colorSub, nil, curColorEntry
	)

	local scaleSub = {}
	local presets = (CombatHUD and CombatHUD.SCALE_PRESETS) or { 70, 80, 90, 100, 115, 130, 145 }
	for i = 1, #presets do
		local pct = presets[i]
		local prefix = (pct == curPct) and "★ " or "    "
		table.insert(scaleSub, {
			str        = W(prefix .. tostring(pct) .. "%"),
			flags      = 0,
			returnCode = 6200 + pct,
			param      = 0,
		})
	end
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("ドック＆ペット枠 表示サイズ (" .. tostring(curPct) .. "%)"),
		0, 0, "null", false, scaleSub
	)

	ContextMenu.CreateLuaContextMenuItemWithString(
		W("初期位置・標準サイズにリセット"),
		0, 6104, 0, false
	)

	ContextMenu.ActivateLuaContextMenu(PetWindow.OnContextMenuSelection)
end

function PetWindow.OnContextMenuSelection(returnCode, param)
	local code = tonumber(returnCode) or 0
	if code == 6101 then
		PetWindow.ToggleLock()
	elseif code == 6102 then
		PetWindow.ToggleCollapse()
	elseif code == 6103 then
		PetWindow.ReturnAllPetsToDock()
	elseif code == 6104 then
		PetWindow.ResetPositionAndScale()
	elseif code == 6106 then
		if Artemis.AnimalLore and Artemis.AnimalLore.GetShowPetBarGauge and Artemis.AnimalLore.SetShowPetBarGauge then
			Artemis.AnimalLore.SetShowPetBarGauge(not Artemis.AnimalLore.GetShowPetBarGauge())
		end
	elseif code == 6107 then
		if Artemis.SettingsMenu then
			if not DoesWindowNameExist("SettingsWindow") or not WindowGetShowing("SettingsWindow") then
				Artemis.SettingsMenu.Toggle()
			end
			if Artemis.SettingsMenu.SelectCategory then
				Artemis.SettingsMenu.SelectCategory("PetLore")
			end
		end
	elseif code == 6700 then
		PetWindow.SetBorderColor(PetWindow.AUTO_BORDER_ID)
	elseif code > 6700 and code <= 6700 + #PetWindow.GetFramePalette() then
		local pal = PetWindow.GetFramePalette()[code - 6700]
		if pal then
			PetWindow.SetBorderColor(pal.id)
		end
	elseif code > 6200 and code <= 6400 then
		PetWindow.ApplyScale(code - 6200, true)
	end
end

function PetWindow.ResetPositionAndScale()
	local win = PetWindow.WINDOW_NAME
	PetWindow.Locked      = false
	PetWindow.Collapsed   = false
	PetWindow.PosX        = 24
	PetWindow.PosY        = 150
	PetWindow.ScalePct    = 100
	PetWindow.BorderColor = PetWindow.AUTO_BORDER_ID
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("ArtemisPosV3_" .. win .. "_X", 24)
		Interface.SaveNumber("ArtemisPosV3_" .. win .. "_Y", 150)
	end
	if DoesWindowNameExist(win) then
		WindowClearAnchors(win)
		WindowAddAnchor(win, "topleft", "Root", "topleft", 24, 150)
	end
	PetWindow.ApplyScale(100, true)
	PetWindow.RefreshVisuals()
end

----------------------------------------------------------------
-- Pet List Acquisition (WindowData.Pets.PetId) & Bar Docking
----------------------------------------------------------------
-- BUG-033: Lightweight physical presence check. In UO, a mounted pet despawns from the 3D world;
-- if a pet is physically present nearby (IsMobile + dist < 22 + IsHealthBarEnabled or current target),
function PetWindow.SaveKnownPets()
	if not Interface or not Interface.SaveString then return end
	local parts = {}
	local lim = math.min(#PetWindow.KnownPets, PetWindow.MAX_KNOWN_PETS)
	for i = 1, lim do
		parts[#parts + 1] = tostring(PetWindow.KnownPets[i])
	end
	Interface.SaveString(PetWindow.KNOWN_PETS_KEY, table.concat(parts, ","))
end

function PetWindow.LoadKnownPets()
	PetWindow.KnownPets = {}
	PetWindow.KnownPetLookup = {}
	if not Interface or not Interface.LoadString then return end
	local rawW = Interface.LoadString(PetWindow.KNOWN_PETS_KEY, "")
	local raw = (type(rawW) == "wstring" and WStringToString(rawW)) or tostring(rawW or "")
	if raw == "" then return end
	local parts = SplitStr(raw, ",")
	for i = 1, #parts do
		local id = tonumber(parts[i]) or 0
		if id > 0 and not PetWindow.KnownPetLookup[id] and #PetWindow.KnownPets < PetWindow.MAX_KNOWN_PETS then
			PetWindow.KnownPetLookup[id] = true
			table.insert(PetWindow.KnownPets, id)
		end
	end
end

function PetWindow.RecordKnownPet(petId)
	petId = tonumber(petId) or 0
	if petId <= 0 then return end
	if PetWindow.IsInvulnerablePet(petId, true) then return end
	if PetWindow.KnownPetLookup[petId] then return end
	PetWindow.KnownPetLookup[petId] = true
	table.insert(PetWindow.KnownPets, 1, petId)
	while #PetWindow.KnownPets > PetWindow.MAX_KNOWN_PETS do
		local dropped = table.remove(PetWindow.KnownPets)
		if dropped then
			PetWindow.KnownPetLookup[dropped] = nil
		end
	end
	PetWindow.SaveKnownPets()
end

function PetWindow.EvictKnownPet(petId)
	petId = tonumber(petId) or 0
	if petId <= 0 or not PetWindow.KnownPetLookup[petId] then return end
	PetWindow.KnownPetLookup[petId] = nil
	for i = #PetWindow.KnownPets, 1, -1 do
		if PetWindow.KnownPets[i] == petId then
			table.remove(PetWindow.KnownPets, i)
		end
	end
	PetWindow.SaveKnownPets()
end

-- [BUG-088] Helper: returns true if MobileStatus reports the pet as dead (bonded ghost).
local function IsMobileStatusDead(mobileId)
	local ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId]
	if not ms then return false end
	if ms.IsDead == true then return true end
	local maxHp = tonumber(ms.MaxHealth) or 0
	local curHp = tonumber(ms.CurrentHealth) or 0
	return (maxHp > 0 and curHp <= 0)
end

-- [BUG-055 / BUG-088] Detect invulnerable decorative pets (e.g. house A Pet Parrot, Notoriety == 7 / INVULNERABLE == 8).
-- NEVER inspect HealthBarColor.VisualStateId (mortal-struck combat pets also turn yellow via VisualStateId == 2).
-- Dead bonded pet ghosts also receive Notoriety == 7 from OSI servers, so dead pets MUST return false.
function PetWindow.IsInvulnerablePet(mobileId, allowResolve)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return false end
	if IsMobileStatusDead(mobileId) then
		return false
	end
	local invulIdx = (NameColor and NameColor.Notoriety and NameColor.Notoriety.INVULNERABLE) or 8
	if (not WindowData or not WindowData.MobileName or not WindowData.MobileName[mobileId])
		and allowResolve ~= false
		and Artemis and Artemis.DataStore and Artemis.DataStore.EnsureMobileNamePopulated
	then
		pcall(Artemis.DataStore.EnsureMobileNamePopulated, mobileId)
	end
	if WindowData and WindowData.MobileName and WindowData.MobileName[mobileId] then
		local n = tonumber(WindowData.MobileName[mobileId].Notoriety) or 0
		if n > 0 then
			if (n + 1) ~= invulIdx and Artemis and Artemis.DataStore and Artemis.DataStore.KnownMobileMeta
				and Artemis.DataStore.KnownMobileMeta[mobileId]
				and tonumber(Artemis.DataStore.KnownMobileMeta[mobileId].notoriety) == 7
			then
				Artemis.DataStore.KnownMobileMeta[mobileId].notoriety = n
			end
			return (n + 1) == invulIdx
		end
	end
	if WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId] then
		local n = tonumber(WindowData.MobileStatus[mobileId].Notoriety) or 0
		if n > 0 then
			if (n + 1) ~= invulIdx and Artemis and Artemis.DataStore and Artemis.DataStore.KnownMobileMeta
				and Artemis.DataStore.KnownMobileMeta[mobileId]
				and tonumber(Artemis.DataStore.KnownMobileMeta[mobileId].notoriety) == 7
			then
				Artemis.DataStore.KnownMobileMeta[mobileId].notoriety = n
			end
			return (n + 1) == invulIdx
		end
	end
	if Artemis and Artemis.DataStore and Artemis.DataStore.KnownMobileMeta and Artemis.DataStore.KnownMobileMeta[mobileId] then
		local n = tonumber(Artemis.DataStore.KnownMobileMeta[mobileId].notoriety) or 0
		if n > 0 then
			return (n + 1) == invulIdx
		end
	end
	if ObjectHandleWindow and ObjectHandleWindow.HandleMeta and ObjectHandleWindow.HandleMeta[mobileId] then
		local n = tonumber(ObjectHandleWindow.HandleMeta[mobileId].notoIdx) or 0
		if n > 1 then
			return n == invulIdx
		end
	end
	if allowResolve ~= false and Artemis and Artemis.DataStore and Artemis.DataStore.ResolveMobileNameAndNoto then
		local ok, _, rawNoto = pcall(Artemis.DataStore.ResolveMobileNameAndNoto, mobileId)
		if ok then
			local n = tonumber(rawNoto) or 0
			if n > 0 then
				return (n + 1) == invulIdx
			end
		end
	end
	return false
end

-- any stale WindowData.MountedObjId matching it is auto-cleared so dismounted pets never vanish.
local function IsPhysicallyPresentNearby(mobId)
	if not mobId or mobId <= 0 then return false end
	if IsMobile and IsMobile(mobId) ~= true then
		return false
	end
	if GetDistanceFromPlayer then
		local dist = GetDistanceFromPlayer(mobId)
		if not dist or dist < 0 or dist >= 22 then
			return false
		end
	end
	local hbOn = (not IsHealthBarEnabled) or (IsHealthBarEnabled(mobId) == true)
	if hbOn then
		return true
	end
	if IsMobileStatusDead(mobId) then
		return true
	end
	local curTgt = WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId) or 0
	if curTgt == mobId then
		return true
	end
	-- [BUG-634] Right after dismounting, IsMobile==true & dist<22 while IsHealthBarEnabled may lag false.
	-- Mounted pets despawn from 3D world (IsMobile==false), so checking EQPOS_RIDING + own-pet confirmation
	-- safely recognizes freshly dismounted pets and lets GetMountedMobileId clear stale MountedObjId.
	local ridingObjId = 0
	if WindowData and WindowData.PlayerEquipmentSlot and EquipmentData and EquipmentData.EQPOS_RIDING then
		local rSlot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_RIDING]
		ridingObjId = (rSlot and tonumber(rSlot.objectId)) or 0
	end
	if ridingObjId == 0 or ridingObjId ~= mobId then
		if IsObjectIdPet and IsObjectIdPet(mobId) == true then
			return true
		end
		if WindowData and WindowData.Pets and type(WindowData.Pets.PetId) == "table" then
			for _, wp in pairs(WindowData.Pets.PetId) do
				if tonumber(wp) == mobId then
					return true
				end
			end
		end
	end
	return false
end

function PetWindow.GetMountedMobileId()
	local mountedId = (WindowData and tonumber(WindowData.MountedObjId)) or 0
	if mountedId > 0 then
		if IsPhysicallyPresentNearby(mountedId) then
			WindowData.MountedObjId = 0
			return 0
		end
		return mountedId
	end
	return 0
end

-- Returns true ONLY when the pet is actually unmounted, active in client memory,
-- healthbar-enabled (not mounted / not despawned), and within screen range (< 22 tiles).
function PetWindow.IsPetVisibleOnScreen(petId, mountedId)
	petId = tonumber(petId) or 0
	if petId <= 0 then
		return false
	end
	if PetWindow.IsInvulnerablePet(petId, false) then
		return false
	end
	if IsPhysicallyPresentNearby(petId) then
		if WindowData and tonumber(WindowData.MountedObjId) == petId then
			WindowData.MountedObjId = 0
		end
		return true
	end
	if mountedId == nil then
		mountedId = PetWindow.GetMountedMobileId()
	end
	if mountedId > 0 and petId == mountedId then
		return false
	end
	return false
end

function PetWindow.OnPetReleaseRequested(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	PetWindow._PendingReleaseTarget = {
		id       = mobileId,
		expireAt = now + 25.0,
	}
end

local function CheckPetOplBondedOrTameEarly(pid)
	if ItemProperties and ItemProperties.GetObjectPropertiesTid then
		local ok, tids = pcall(ItemProperties.GetObjectPropertiesTid, pid, "PetWindow_ReleaseCheck")
		if ok and type(tids) == "table" and #tids > 0 then
			for i = 1, #tids do
				local t = tonumber(tids[i]) or 0
				if t == 1049608 or t == 502006 or t == 1049646 or t == 1153089 then
					return true, true
				end
			end
			return true, false
		end
	end
	if WindowData and WindowData.ItemProperties and WindowData.ItemProperties[pid]
		and type(WindowData.ItemProperties[pid].PropertiesTids) == "table"
	then
		local tids = WindowData.ItemProperties[pid].PropertiesTids
		if #tids > 0 then
			for i = 1, #tids do
				local t = tonumber(tids[i]) or 0
				if t == 1049608 or t == 502006 or t == 1049646 or t == 1153089 then
					return true, true
				end
			end
			return true, false
		end
	end
	return false, false
end

function PetWindow.IsReleasedBlacklisted(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 or not PetWindow.ReleasedBlacklist then
		return false
	end
	local entry = PetWindow.ReleasedBlacklist[mobileId]
	if not entry then
		return false
	end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	-- [BUG-633] Self-heal false release blacklists (except within 2.0s of an explicit user release request)
	local recentExplicit = (entry.explicit == true and (now - (entry.at or 0)) < 2.0)
		or (PetWindow._PendingReleaseTarget and PetWindow._PendingReleaseTarget.id == mobileId and (now - (entry.at or 0)) < 2.0)
	if not recentExplicit then
		if IsObjectIdPet and IsObjectIdPet(mobileId) == true then
			PetWindow.ReleasedBlacklist[mobileId] = nil
			return false
		end
		local hasOpl, isBondedOrTame = CheckPetOplBondedOrTameEarly(mobileId)
		if hasOpl and isBondedOrTame then
			PetWindow.ReleasedBlacklist[mobileId] = nil
			return false
		end
	end
	-- Keep released wild mobile blacklisted while it remains live on screen (C++ WindowData.Pets.PetId
	-- keeps stale released IDs until zone/relog!). Expire only after despawn + minUntil, or on re-tame.
	if now >= (entry.minUntil or 0) then
		local stillOnScreen = (IsMobile and IsMobile(mobileId) == true)
		if not stillOnScreen then
			PetWindow.ReleasedBlacklist[mobileId] = nil
			return false
		end
	end
	return true
end

function PetWindow.MarkPetReleased(mobileId, minDurationSec, isExplicit)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	PetWindow.ReleasedBlacklist[mobileId] = {
		at       = now,
		minUntil = now + (tonumber(minDurationSec) or 15.0),
		explicit = (isExplicit == true),
	}
	if PetWindow._MyPetFalseStrikes then
		PetWindow._MyPetFalseStrikes[mobileId] = nil
	end
	PetWindow._UserExtractedPets[mobileId] = nil
	PetWindow.EvictKnownPet(mobileId)
	-- Invalidate stale OPL/notoriety caches so MobilesOnScreen immediately sees the released mobile as wild
	if ItemProperties and ItemProperties.CachedObjectProps then
		ItemProperties.CachedObjectProps[mobileId] = nil
	end
	if Artemis and Artemis.DataStore and Artemis.DataStore.KnownMobileMeta and Artemis.DataStore.KnownMobileMeta[mobileId] then
		Artemis.DataStore.KnownMobileMeta[mobileId].notoriety = nil
	end
end

function PetWindow.ClearPetReleased(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId > 0 and PetWindow.ReleasedBlacklist then
		PetWindow.ReleasedBlacklist[mobileId] = nil
	end
end

local function GetLiveMobileNotoIdx(pid)
	if WindowData and WindowData.MobileName and WindowData.MobileName[pid] then
		local n = tonumber(WindowData.MobileName[pid].Notoriety) or 0
		if n > 0 then return n + 1 end
	end
	if WindowData and WindowData.MobileStatus and WindowData.MobileStatus[pid] then
		local n = tonumber(WindowData.MobileStatus[pid].Notoriety) or 0
		if n > 0 then return n + 1 end
	end
	return 0
end

-- BUG-592: Delegate summon detection to TargetFilter.IsSummonedCreature with minimal local fallback
local function IsSummonMobile(pid)
	pid = tonumber(pid) or 0
	if pid <= 0 then return false end
	if Artemis and Artemis.TargetFilter and Artemis.TargetFilter.IsSummonedCreature then
		return Artemis.TargetFilter.IsSummonedCreature(pid) == true
	end
	local function toStr(ws)
		if type(ws) == "string" then return ws end
		if ws == nil then return "" end
		if Artemis and Artemis.S then return Artemis.S(ws) end
		if WStringToString and type(ws) == "wstring" then return WStringToString(ws) end
		return tostring(ws)
	end
	local mn = WindowData and WindowData.MobileName and WindowData.MobileName[pid]
	local raw = (mn and mn.MobName and mn.MobName ~= L"" and mn.MobName ~= "") and toStr(mn.MobName) or ""
	if raw == "" then
		local ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[pid]
		if ms and ms.MobName and ms.MobName ~= L"" and ms.MobName ~= "" then
			raw = toStr(ms.MobName)
		end
	end
	if raw ~= "" then
		local low = string.gsub(string.lower(raw), "^%s*(.-)%s*$", "%1")
		if string.find(low, "(summoned)", 1, true)
			or string.find(low, "（召喚）", 1, true)
			or string.find(low, "(召喚)", 1, true)
			or string.find(low, "rising colossus", 1, true)
			or string.find(low, "energy vortex", 1, true)
			or string.find(low, "blade spirit", 1, true)
			or string.find(low, "animated weapon", 1, true)
			or string.find(low, "nature's fury", 1, true)
			or string.find(low, "revenant", 1, true)
		then
			return true
		end
	end
	return false
end

function PetWindow.ProbeOnScreenForNewPets(allowClearRelease)
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local function probe(mobId)
		mobId = tonumber(mobId) or 0
		if mobId <= 0 or mobId == playerId then return end
		if IsMobile and IsMobile(mobId) ~= true then return end
		local dist = GetDistanceFromPlayer and GetDistanceFromPlayer(mobId) or -1
		if dist < 0 or dist > 22 then return end
		local ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobId]
		if ms == nil and Artemis and Artemis.DataStore and Artemis.DataStore.GetMobileStatus then
			pcall(Artemis.DataStore.GetMobileStatus, mobId, false)
			ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobId]
		end
		if allowClearRelease and PetWindow.ReleasedBlacklist and PetWindow.ReleasedBlacklist[mobId] then
			local bl = PetWindow.ReleasedBlacklist[mobId]
			if (now - (bl.at or 0)) >= 0.4 then
				local hasOpl, isBondedOrTame = CheckPetOplBondedOrTameEarly(mobId)
				if isBondedOrTame then
					-- Confirmed re-tamed via OPL (tame)/(bonded)
					PetWindow.ReleasedBlacklist[mobId] = nil
				elseif not hasOpl and ms and ms.MyPet == true then
					local pNoto = PetWindow.GetPlayerNotorietyIndex and PetWindow.GetPlayerNotorietyIndex() or 0
					local mNoto = GetLiveMobileNotoIdx(mobId)
					if pNoto <= 0 or mNoto <= 0 or mNoto == pNoto then
						PetWindow.ReleasedBlacklist[mobId] = nil
					end
				end
			end
		end
	end
	if WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.TargetId then
		probe(WindowData.CurrentTarget.TargetId)
	end
	if Artemis and Artemis.TargetFilter and Artemis.TargetFilter.GetAllOnScreenMobiles then
		local okM, mobs = pcall(Artemis.TargetFilter.GetAllOnScreenMobiles)
		if okM and type(mobs) == "table" then
			for _, mId in pairs(mobs) do
				probe(mId)
			end
		end
	end
	if OverheadText and type(OverheadText.ActiveIdList) == "table" then
		for mId, _ in pairs(OverheadText.ActiveIdList) do
			probe(mId)
		end
	end
end

function PetWindow.MarkReleasedPetsOnFollowerDrop(curFollowers)
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local rawSet = {}
	if WindowData and WindowData.Pets and type(WindowData.Pets.PetId) == "table" then
		for _, pid in pairs(WindowData.Pets.PetId) do
			local n = tonumber(pid) or 0
			if n > 0 then rawSet[n] = true end
		end
	end

	-- Layer 1: Exact petId captured when user selected "Release / リリース" in ContextMenu!
	local pr = PetWindow._PendingReleaseTarget
	if pr and pr.id and pr.id > 0 then
		if now <= (pr.expireAt or 0) then
			if PetWindow.ReversePet[pr.id] or PetWindow.DockedLookup[pr.id] then
				PetWindow.MarkPetReleased(pr.id, 15.0)
				PetWindow._PendingReleaseTarget = nil
			end
		else
			PetWindow._PendingReleaseTarget = nil
		end
	end

	local playerNoto = PetWindow.GetPlayerNotorietyIndex and PetWindow.GetPlayerNotorietyIndex() or 0
	for i = 1, #PetWindow.SortedPet do
		local pid = PetWindow.SortedPet[i]
		if pid and pid > 0 and not PetWindow.IsReleasedBlacklisted(pid) then
			local liveNearby = (IsMobile and IsMobile(pid) == true and not IsMobileStatusDead(pid))
			local ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[pid]
			if curFollowers <= 0 then
				-- Zero followers: every tracked pet is gone (released, dispelled, or stabled)
				PetWindow.MarkPetReleased(pid, liveNearby and 15.0 or 4.0)
			elseif IsSummonMobile(pid) then
				-- BUG-592: Non-renameable summons have MyPet==false, red notoriety, and no (tame)/(bonded) OPL.
				-- Only release them when actually removed from WindowData.Pets.PetId (dispelled/expired/dismissed).
				if not rawSet[pid] then
					PetWindow.MarkPetReleased(pid, liveNearby and 15.0 or 4.0)
				end
			elseif liveNearby then
				-- Layer 2: Explicit MyPet==false or removed from WindowData.Pets.PetId
				local isReleased = (ms and ms.MyPet == false) or (not rawSet[pid])
				-- Layer 3: Notoriety turned wild/hostile (4=CANATTACK, 5=CRIMINAL, 6=ENEMY, 7=MURDERER) while player is Innocent/Friend (2/3)
				if not isReleased and (playerNoto == 2 or playerNoto == 3) then
					local mNoto = GetLiveMobileNotoIdx(pid)
					if mNoto >= 4 and mNoto <= 7 then
						isReleased = true
					end
				end
				-- Layer 4: Fresh OPL no longer has (tame) [502006] or (bonded) [1049608] (catches Blue released horses/animals too!)
				if not isReleased then
					local hasOpl, isBondedOrTame = CheckPetOplBondedOrTameEarly(pid)
					if hasOpl and not isBondedOrTame then
						isReleased = true
					end
				end
				if isReleased then
					PetWindow.MarkPetReleased(pid, 15.0)
				end
			end
		end
	end
end

function PetWindow.IsPet(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return false end
	if PetWindow.IsReleasedBlacklisted(mobileId) then
		return false
	end
	if PetWindow.IsInvulnerablePet(mobileId, false) then
		return false
	end
	if PetWindow.ReversePet[mobileId] then
		return true
	end
	if Artemis.TargetFilter and Artemis.TargetFilter.IsOwnPet then
		return Artemis.TargetFilter.IsOwnPet(mobileId) == true
	end
	return false
end

function PetWindow.IsDockedPet(mobileId)
	mobileId = tonumber(mobileId) or 0
	return mobileId > 0 and PetWindow.DockedLookup[mobileId] == true
end

function PetWindow.RemoveFromDock(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return end
	PetWindow.DockedLookup[mobileId] = nil
	for i = #PetWindow.DockedPetList, 1, -1 do
		if PetWindow.DockedPetList[i] == mobileId then
			table.remove(PetWindow.DockedPetList, i)
		end
	end
end

function PetWindow.ClearDockedBars()
	local toClose = {}
	for i = 1, #PetWindow.DockedPetList do
		local petId = PetWindow.DockedPetList[i]
		if MobileHealthBar and MobileHealthBar.Handled[petId] == false then
			table.insert(toClose, petId)
		end
	end
	PetWindow.DockedPetList = {}
	PetWindow.DockedLookup = {}
	for i = 1, #toClose do
		MobileHealthBar.CloseWindowByMobileId(toClose[i], true, true)
	end
end

function PetWindow.RedockPet(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 or not MobileHealthBar then return false end
	-- [BUG-633] Clear any stale false blacklist when C++ confirms this mobile is still our pet
	if IsObjectIdPet and IsObjectIdPet(mobileId) == true then
		PetWindow.ClearPetReleased(mobileId)
	end
	if not PetWindow.IsPet(mobileId) or not PetWindow.IsShowing() then
		return false
	end
	if not PetWindow.IsPetVisibleOnScreen(mobileId) then
		return false
	end

	MobileHealthBar.Handled[mobileId] = false
	PetWindow._UserExtractedPets[mobileId] = nil
	MobileHealthBar.UpdateActionButtonVisual(mobileId)
	local barWin = MobileHealthBar.GetWindowName(mobileId)
	if DoesWindowNameExist(barWin) then
		WindowSetMoving(barWin, false)
		if WindowSetPopable then
			pcall(WindowSetPopable, barWin, false)
		end
	end
	if MobilesOnScreen and MobilesOnScreen.RemoveFromDockLists then
		MobilesOnScreen.RemoveFromDockLists(mobileId, false)
	end
	PetWindow.UpdatePet()
	return true
end

function PetWindow.ReturnAllPetsToDock()
	if not MobileHealthBar then return end
	local changed = false
	for i = 1, #PetWindow.SortedPet do
		local petId = PetWindow.SortedPet[i]
		if petId and MobileHealthBar.hasWindow[petId] and MobileHealthBar.Handled[petId] == true then
			MobileHealthBar.Handled[petId] = false
			PetWindow._UserExtractedPets[petId] = nil
			MobileHealthBar.UpdateActionButtonVisual(petId)
			local barWin = MobileHealthBar.GetWindowName(petId)
			if DoesWindowNameExist(barWin) then
				WindowSetMoving(barWin, false)
				if WindowSetPopable then
					pcall(WindowSetPopable, barWin, false)
				end
			end
			changed = true
		end
	end
	if changed then
		PetWindow.UpdatePet()
	end
end

-- [BUG-088] Helper: checks cached/live OPL for bonded (1049608) or tame (502006) without spamming requests.
-- Returns (hasOpl, isBondedOrTame)
local function CheckPetOplBondedOrTame(pid)
	if ItemProperties and ItemProperties.GetObjectPropertiesTid then
		local ok, tids = pcall(ItemProperties.GetObjectPropertiesTid, pid, "PetWindow_KnownCheck")
		if ok and type(tids) == "table" and #tids > 0 then
			for i = 1, #tids do
				local t = tonumber(tids[i]) or 0
				if t == 1049608 or t == 502006 or t == 1049646 or t == 1153089 then
					return true, true
				end
			end
			return true, false
		end
	end
	if WindowData and WindowData.ItemProperties and WindowData.ItemProperties[pid]
		and type(WindowData.ItemProperties[pid].PropertiesTids) == "table"
	then
		local tids = WindowData.ItemProperties[pid].PropertiesTids
		if #tids > 0 then
			for i = 1, #tids do
				local t = tonumber(tids[i]) or 0
				if t == 1049608 or t == 502006 or t == 1049646 or t == 1153089 then
					return true, true
				end
			end
			return true, false
		end
	end
	return false, false
end

-- BUG-033 / BUG-088: Multi-source own-pet collector (pairs on WindowData.Pets.PetId + on-screen IsObjectIdPet/MyPet merge + persisted KnownPets fallback)
function PetWindow.CollectOwnPetIds()
	local newSorted = {}
	local newReverse = {}
	local rawPetsSet = {}
	local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	local maxFollowers = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.MaxFollowers)) or 0
	local followers = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.Followers)) or 0

	-- When PlayerStatus is loaded and Followers == 0, player owns ZERO active pets
	-- (prevents stale C++ WindowData.Pets.PetId / IsObjectIdPet entries after releasing the last pet!).
	if maxFollowers > 0 and followers <= 0 then
		PetWindow._LastRawPetsSet = {}
		return newSorted, newReverse
	end

	-- Pre-scan WindowData.Pets.PetId first so release corroboration knows exact live membership
	local rawPetsKeys = {}
	if WindowData and WindowData.Pets and type(WindowData.Pets.PetId) == "table" then
		for k, v in pairs(WindowData.Pets.PetId) do
			if type(k) == "number" then
				rawPetsKeys[#rawPetsKeys + 1] = k
			end
			local n = tonumber(v) or 0
			if n > 0 then
				rawPetsSet[n] = true
			end
		end
		table.sort(rawPetsKeys)
	end

	local nowClock = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local inReleaseBurst = (PetWindow._ReleaseBurstUntil ~= nil and nowClock < PetWindow._ReleaseBurstUntil)

	-- [BUG-634] Never mark a pet released on a single uncorroborated ms.MyPet==false blip (dismount / 0x11 packet).
	-- Require IsObjectIdPet~=true plus independent corroboration (explicit release / Followers drop / OPL wild /
	-- or absent from Pets.PetId with sustained FastTick strikes).
	local function isConfirmedReleasedByStatus(pid)
		if IsSummonMobile(pid) then
			return false, false
		end
		if IsObjectIdPet and IsObjectIdPet(pid) == true then
			return false, false
		end
		if IsMobile and IsMobile(pid) == true and not IsMobileStatusDead(pid) then
			local ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[pid]
			if ms and ms.MyPet == false then
				local isExplicitReq = (PetWindow._PendingReleaseTarget ~= nil
					and PetWindow._PendingReleaseTarget.id == pid
					and nowClock <= (PetWindow._PendingReleaseTarget.expireAt or 0))
				local hasOpl, isBondedOrTame = CheckPetOplBondedOrTameEarly(pid)
				local oplConfirmedWild = (hasOpl == true and isBondedOrTame == false)
				if rawPetsSet[pid] == true then
					if isExplicitReq or oplConfirmedWild then
						return true, isExplicitReq
					end
					return false, false
				end
				local strikes = (PetWindow._MyPetFalseStrikes and PetWindow._MyPetFalseStrikes[pid]) or 0
				if isExplicitReq or inReleaseBurst or oplConfirmedWild or strikes >= 4 then
					return true, isExplicitReq
				end
			end
		end
		return false, false
	end

	local function addPet(pid, recordKnown)
		pid = tonumber(pid) or 0
		if pid > 0 and pid ~= playerId and not newReverse[pid] then
			if PetWindow.IsReleasedBlacklisted(pid) then
				return
			end
			local confirmedRel, isExplicitRel = isConfirmedReleasedByStatus(pid)
			if confirmedRel then
				PetWindow.MarkPetReleased(pid, 15.0, isExplicitRel)
				return
			end
			if PetWindow.IsInvulnerablePet(pid, true) then
				return
			end
			newReverse[pid] = true
			table.insert(newSorted, pid)
			if recordKnown and not IsSummonMobile(pid) then
				PetWindow.RecordKnownPet(pid)
			end
		end
	end

	-- Source 1: WindowData.Pets.PetId via numeric-sorted pairs (handles sparse arrays)
	if WindowData and WindowData.Pets and type(WindowData.Pets.PetId) == "table" then
		for i = 1, #rawPetsKeys do
			local pid = tonumber(WindowData.Pets.PetId[rawPetsKeys[i]]) or 0
			if pid > 0 then
				addPet(pid, true)
			end
		end
	end

	-- [BUG-088 / BUG-634] Auto-evict pets that disappeared from WindowData.Pets.PetId ONLY when corroborated as released
	for prevId, _ in pairs(PetWindow._LastRawPetsSet or {}) do
		if not rawPetsSet[prevId] and PetWindow.KnownPetLookup[prevId] then
			local confirmedRel, isExplicitRel = isConfirmedReleasedByStatus(prevId)
			if confirmedRel then
				PetWindow.MarkPetReleased(prevId, 15.0, isExplicitRel)
			end
		end
	end
	PetWindow._LastRawPetsSet = rawPetsSet

	-- Source 2: Fallback merge from on-screen mobiles / current target recognized as own pet
	local function checkAndAddMob(mobId)
		mobId = tonumber(mobId) or 0
		if mobId <= 0 or mobId == playerId or newReverse[mobId] then return end
		if PetWindow.IsReleasedBlacklisted(mobId) then return end
		local isOwn = false
		local isConfirmedMyPet = false
		local ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobId]
		if ms and ms.MyPet == true then
			isOwn = true
			isConfirmedMyPet = true
		elseif IsObjectIdPet and IsObjectIdPet(mobId) == true then
			isOwn = true
		end
		if isOwn then
			addPet(mobId, isConfirmedMyPet)
		end
	end

	if Artemis and Artemis.TargetFilter and Artemis.TargetFilter.GetAllOnScreenMobiles then
		local okM, mobs = pcall(Artemis.TargetFilter.GetAllOnScreenMobiles)
		if okM and type(mobs) == "table" then
			for _, mId in pairs(mobs) do
				checkAndAddMob(mId)
			end
		end
	end
	if OverheadText and type(OverheadText.ActiveIdList) == "table" then
		for mId, _ in pairs(OverheadText.ActiveIdList) do
			checkAndAddMob(mId)
		end
	end
	if WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.TargetId then
		checkAndAddMob(WindowData.CurrentTarget.TargetId)
	end

	-- Source 3 [BUG-088]: Relog recovery for dead / resurrected bonded pets omitted from OSI Packet 0x31
	local followers = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.Followers)) or 0
	if followers > 0 and #PetWindow.KnownPets > 0 then
		local toEvict = {}
		for i = 1, #PetWindow.KnownPets do
			local pid = PetWindow.KnownPets[i]
			if pid and pid > 0 and pid ~= playerId and not newReverse[pid] then
				local nearby = (IsMobile and IsMobile(pid) == true)
				if nearby and GetDistanceFromPlayer then
					local d = GetDistanceFromPlayer(pid)
					if not d or d < 0 or d >= 22 then
						nearby = false
					end
				end
				if nearby then
					local ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[pid]
					if ms == nil and Artemis and Artemis.DataStore and Artemis.DataStore.GetMobileStatus then
						pcall(Artemis.DataStore.GetMobileStatus, pid, false)
						ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[pid]
					end
					if ms == nil or IsMobileStatusDead(pid) or ms.MyPet == true then
						addPet(pid, false)
					else
						local hasOpl, isBondedOrTame = CheckPetOplBondedOrTame(pid)
						if isBondedOrTame then
							addPet(pid, false)
						elseif hasOpl and ms.MyPet == false then
							-- Confirmed live, non-MyPet, non-tame/bonded (released into wild) -> evict
							toEvict[#toEvict + 1] = pid
						elseif not hasOpl and not PetWindow.IsInvulnerablePet(pid, false) then
							-- OPL not yet arrived for nearby known pet -> keep visible until confirmed
							addPet(pid, false)
						end
					end
				end
			end
		end
		for i = 1, #toEvict do
			PetWindow.EvictKnownPet(toEvict[i])
		end
	end

	return newSorted, newReverse
end

function PetWindow.UpdatePet()
	if PetWindow._inUpdatePet then return end
	PetWindow._inUpdatePet = true
	PetWindow._needSync = false
	PetWindow.UpdateFollowers()

	local prevReverse = PetWindow.ReversePet or {}

	-- 1. Rebuild SortedPet & ReversePet from WindowData.Pets.PetId + on-screen own pets
	local newSorted, newReverse = PetWindow.CollectOwnPetIds()

	-- 2. Close docked bars of pets that were stabled / released / dismissed & hand off live wild ones to MobilesOnScreen
	local curFollowers = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.Followers)) or 0
	local toClose = {}
	local toRefreshReleased = {}
	local releasedLiveIds = {}
	for oldPetId, _ in pairs(prevReverse) do
		if not newReverse[oldPetId] then
			PetWindow.RemoveFromDock(oldPetId)
			local isLiveWildOnScreen = (IsMobile and IsMobile(oldPetId) == true and not IsMobileStatusDead(oldPetId))
			-- [BUG-635] NEVER clear _UserExtractedPets during temporary mount/offscreen absence (Followers>0 & not released & not live wild)
			local isTrueLoss = (curFollowers <= 0)
				or PetWindow.IsReleasedBlacklisted(oldPetId)
				or isLiveWildOnScreen
			if isTrueLoss then
				PetWindow._UserExtractedPets[oldPetId] = nil
				if PetWindow._ExtractedPetPos then
					PetWindow._ExtractedPetPos[oldPetId] = nil
				end
			end
			if MobilesOnScreen and MobilesOnScreen.ExplicitlyClosed then
				MobilesOnScreen.ExplicitlyClosed[oldPetId] = nil
			end
			if isLiveWildOnScreen then
				table.insert(releasedLiveIds, oldPetId)
			end
			if MobileHealthBar and MobileHealthBar.hasWindow[oldPetId] then
				if MobileHealthBar.Handled[oldPetId] == false then
					table.insert(toClose, oldPetId)
				elseif isTrueLoss then
					table.insert(toRefreshReleased, oldPetId)
				end
			end
		end
	end
	PetWindow.SortedPet = newSorted
	PetWindow.ReversePet = newReverse
	PetWindow.IsActivePet = newReverse
	if MobilesOnScreen then
		MobilesOnScreen.ReversePet = newReverse
	end

	for i = 1, #toClose do
		MobileHealthBar.CloseWindowByMobileId(toClose[i], true, true)
	end
	for i = 1, #toRefreshReleased do
		local relId = toRefreshReleased[i]
		if MobileHealthBar.RefreshNameColor then MobileHealthBar.RefreshNameColor(relId) end
		if MobileHealthBar.RefreshTargetHighlight then MobileHealthBar.RefreshTargetHighlight(relId) end
	end

	-- Immediately hand off released live monsters to any matching MobilesOnScreen ("移動ターゲット") dock!
	if #releasedLiveIds > 0 then
		if Artemis and Artemis.DataStore and Artemis.DataStore.EnsureMobileNamePopulated then
			for i = 1, #releasedLiveIds do
				pcall(Artemis.DataStore.EnsureMobileNamePopulated, releasedLiveIds[i])
			end
		end
		if MobilesOnScreen and MobilesOnScreen.ScanAndDockMobiles then
			pcall(MobilesOnScreen.ScanAndDockMobiles, true)
		end
		local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		PetWindow._DeferredMosRescanAt = now + 0.30
	end

	-- [BUG-634 / BUG-635] Immediately sync & self-heal all user-extracted pet bars on mount/dismount (0-delay even if PetWindow is hidden)
	local mountedIdPre = PetWindow.GetMountedMobileId()
	if MobileHealthBar then
		for i = 1, #PetWindow.SortedPet do
			local petId = PetWindow.SortedPet[i]
			if petId then
				local bWin = MobileHealthBar.GetWindowName(petId)
				local realExists = DoesWindowNameExist(bWin)
				if MobileHealthBar.Handled[petId] == true and not realExists then
					-- Ghost state (hw/hd=true, ex=false) detected -> purge & restore immediately!
					MobileHealthBar.PurgeOrphanState(petId)
					if PetWindow._UserExtractedPets[petId] and PetWindow.IsPetVisibleOnScreen(petId, mountedIdPre) then
						MobileHealthBar.RestoreExtractedPetBar(petId)
					end
				elseif PetWindow._UserExtractedPets[petId] and not realExists then
					if PetWindow.IsPetVisibleOnScreen(petId, mountedIdPre) then
						MobileHealthBar.RestoreExtractedPetBar(petId)
					end
				elseif realExists and MobileHealthBar.Handled[petId] == true then
					if MobileHealthBar.UpdateHealthBarState then
						pcall(MobileHealthBar.UpdateHealthBarState, petId)
					end
					if MobileHealthBar.UpdateStatus then
						pcall(MobileHealthBar.UpdateStatus, petId)
					end
				end
			end
		end
	end

	if not PetWindow.IsShowing() then
		PetWindow._inUpdatePet = false
		return
	end

	-- 3. Build docked pet bar list (excluding mounted pet, user-extracted pet bars, and out-of-range pets)
	--    Newly tamed monsters that had a standalone bar pulled out while wild are automatically claimed into PetWindow!
	local mountedId = mountedIdPre
	local activeDocked = {}
	local activeLookup = {}
	local claimedFromMos = false

	for i = 1, #PetWindow.SortedPet do
		local petId = PetWindow.SortedPet[i]
		local bWin = MobileHealthBar and MobileHealthBar.GetWindowName(petId)
		local realExists = (bWin ~= nil and DoesWindowNameExist(bWin))
		-- [BUG-635] Never treat a known or user-extracted pet returning from mount as "newly tamed"
		local isNewlyTamed = (not prevReverse[petId])
			and (not PetWindow.KnownPetLookup[petId])
			and (not PetWindow._UserExtractedPets[petId])
		if isNewlyTamed and MobileHealthBar and MobileHealthBar.Handled[petId] == true and realExists then
			-- Monster had a floating bar before being tamed -> auto-dock into PetWindow immediately!
			MobileHealthBar.Handled[petId] = false
			WindowSetMoving(bWin, false)
			if WindowSetPopable then
				pcall(WindowSetPopable, bWin, false)
			end
		end
		if MobileHealthBar and MobileHealthBar.Handled[petId] == true and realExists then
			-- Extracted by user from PetWindow (real window verified): leave floating on screen
		elseif PetWindow._UserExtractedPets[petId] and not PetWindow.IsPetVisibleOnScreen(petId, mountedId) then
			-- User-extracted pet currently mounted/off-screen: do not dock; will restore on dismount
		elseif #activeDocked < PetWindow.MAX_DOCK_PETS and PetWindow.IsPetVisibleOnScreen(petId, mountedId) then
			-- Claim from MobilesOnScreen if it happened to be placed there earlier
			if MobilesOnScreen and MobilesOnScreen.RemoveFromDockLists then
				MobilesOnScreen.RemoveFromDockLists(petId, false)
				claimedFromMos = true
			end
			local destroyedAt = MobileHealthBar and MobileHealthBar._DestroyedAt and MobileHealthBar._DestroyedAt[petId]
			local nowT = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
			if destroyedAt and (nowT - destroyedAt) < 0.05 and realExists then
				-- [BUG-635] Same-frame DestroyWindow pending teardown: defer 1 FastTick to avoid C++ name collision
				PetWindow._needSync = true
			else
				if MobileHealthBar and not MobileHealthBar.HasWindow(petId) then
					MobileHealthBar.PurgeOrphanState(petId)
					MobileHealthBar.Forced = true
					MobileHealthBar.CreateHealthBar(petId, "docked")
					MobileHealthBar.Forced = nil
					PetWindow._ZDirty = true
				end
				if MobileHealthBar and MobileHealthBar.HasWindow(petId) then
					MobileHealthBar.Handled[petId] = false
					MobileHealthBar.UpdateActionButtonVisual(petId)
					if MobileHealthBar.RefreshNameColor then
						MobileHealthBar.RefreshNameColor(petId)
					end
					if MobileHealthBar.RefreshTargetHighlight then
						MobileHealthBar.RefreshTargetHighlight(petId)
					end
					if MobileHealthBar.UpdatePetTrainingBar then
						MobileHealthBar.UpdatePetTrainingBar(petId)
					end
					table.insert(activeDocked, petId)
					activeLookup[petId] = true
				end
			end
		else
			-- Pet is mounted or out of screen range: close docked bar, header still shows [x/5]
			if MobileHealthBar and MobileHealthBar.hasWindow[petId] and MobileHealthBar.Handled[petId] == false then
				MobileHealthBar.CloseWindowByMobileId(petId, true, true)
			end
		end
	end

	PetWindow.DockedPetList = activeDocked
	PetWindow.DockedLookup = activeLookup
	PetWindow.UpdateAnchors()
	if claimedFromMos and MobilesOnScreen and MobilesOnScreen.HandleAnchors then
		pcall(MobilesOnScreen.HandleAnchors, true)
	end
	if PetWindow._ZDirty then
		PetWindow._ZDirty = nil
		PetWindow.BringDockGroupToFront()
	end
	PetWindow._inUpdatePet = false
end

function PetWindow.UpdateAnchors()
	local dockWin = PetWindow.WINDOW_NAME
	if not DoesWindowNameExist(dockWin) or not MobileHealthBar then
		return
	end

	local showBars = PetWindow.IsShowing() and (not PetWindow.Collapsed)
	local effScale = PetWindow.GetEffectiveScale()
	local parentAnchor = dockWin

	for i = 1, #PetWindow.DockedPetList do
		local petId = PetWindow.DockedPetList[i]
		local barWin = MobileHealthBar.GetWindowName(petId)
		if MobileHealthBar.hasWindow[petId] and MobileHealthBar.Handled[petId] == false and DoesWindowNameExist(barWin) then
			if not showBars then
				if WindowGetShowing(barWin) then
					WindowSetShowing(barWin, false)
				end
			else
				MobileHealthBar.ApplyWindowScaleSafe(barWin, effScale, false)
				WindowClearAnchors(barWin)
				WindowAddAnchor(barWin, "bottomleft", parentAnchor, "topleft", 0, PetWindow.BAR_OFFSET)
				if not WindowGetShowing(barWin) then
					WindowSetShowing(barWin, true)
				end
				parentAnchor = barWin
			end
		end
	end
end

----------------------------------------------------------------
-- FastTick & Module Lifecycle
----------------------------------------------------------------
function PetWindow.SyncPlayerNotorietyColors(force)
	local curNoto = PetWindow.GetPlayerNotorietyIndex()
	if not force and PetWindow._lastPlayerNotoIdx == curNoto then
		return
	end
	PetWindow._lastPlayerNotoIdx = curNoto

	local win = PetWindow.WINDOW_NAME
	if DoesWindowNameExist(win .. "Border")
		and PetWindow.NormalizeBorderColorId(PetWindow.BorderColor, PetWindow.AUTO_BORDER_ID) == PetWindow.AUTO_BORDER_ID then
		Artemis.UI.ApplyStyle(win .. "Border", PetWindow.GetFrameColor())
	end

	if MobileHealthBar and MobileHealthBar.hasWindow then
		for i = 1, #PetWindow.SortedPet do
			local petId = PetWindow.SortedPet[i]
			if petId and MobileHealthBar.hasWindow[petId] then
				if MobileHealthBar.RefreshNameColor then
					MobileHealthBar.RefreshNameColor(petId)
				end
				if MobileHealthBar.RefreshTargetHighlight then
					MobileHealthBar.RefreshTargetHighlight(petId)
				end
			end
		end
	end
end

function PetWindow.FastTick()
	-- O(1) dirty-checked Player NameColor sync (updates header & pet bars within 50ms of any notoriety change)
	PetWindow.SyncPlayerNotorietyColors(false)

	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if (PetWindow._DeferredMosRescanAt or 0) > 0 and now >= PetWindow._DeferredMosRescanAt then
		PetWindow._DeferredMosRescanAt = 0
		if MobilesOnScreen and MobilesOnScreen.ScanAndDockMobiles then
			pcall(MobilesOnScreen.ScanAndDockMobiles, true)
		end
	end
	local inTameBurst = (now < (PetWindow._TameBurstUntil or 0))
	local inReleaseBurst = (now < (PetWindow._ReleaseBurstUntil or 0))

	-- Poll every 3 fast ticks (~0.15s), or every single fast tick (~0.05s) during active tame/release burst
	PetWindow.PollAccum = (PetWindow.PollAccum or 0) + 1
	if not inTameBurst and not inReleaseBurst and PetWindow.PollAccum < 3 then
		return
	end
	PetWindow.PollAccum = 0

	local curMounted = PetWindow.GetMountedMobileId()
	if PetWindow.LastMountedId ~= curMounted then
		PetWindow.LastMountedId = curMounted
		PetWindow.UpdatePet()
		return
	end

	PetWindow.UpdateFollowers()

	-- During a 2.5s tame/release burst, probe nearby mobiles every 50ms so freshly tamed/released pets sync immediately!
	if inTameBurst then
		PetWindow.ProbeOnScreenForNewPets(true)
	end
	if inReleaseBurst then
		local curF = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.Followers)) or 0
		PetWindow.MarkReleasedPetsOnFollowerDrop(curF)
	end

	-- BUG-033: Recover even when #SortedPet == 0 (e.g. missed Pets event / Followers > 0 / MobilesOnScreen handoff)
	if PetWindow.IsShowing() then
		local needRefresh = (PetWindow._needSync == true) or inTameBurst or inReleaseBurst

		-- [BUG-633] Hardened live release check: NEVER blacklist on a single-tick MyPet==false blip
		-- (which occurs during mount/dismount & crowded boss 0x11 packets). Require 4 consecutive ticks (~0.6s)
		-- plus IsObjectIdPet~=true and independent corroboration (removed from Pets.PetId / explicit release /
		-- Followers drop / OPL confirmed not bonded or tame).
		if not needRefresh and #PetWindow.SortedPet > 0 then
			PetWindow._MyPetFalseStrikes = PetWindow._MyPetFalseStrikes or {}
			local windowPetSet = {}
			if WindowData and WindowData.Pets and type(WindowData.Pets.PetId) == "table" then
				for _, wp in pairs(WindowData.Pets.PetId) do
					local n = tonumber(wp) or 0
					if n > 0 then windowPetSet[n] = true end
				end
			end
			for i = 1, #PetWindow.SortedPet do
				local petId = PetWindow.SortedPet[i]
				if petId and IsMobile and IsMobile(petId) == true and not IsMobileStatusDead(petId) then
					local ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[petId]
					local stillCppPet = (IsObjectIdPet and IsObjectIdPet(petId) == true)
					if ms and ms.MyPet == false and not IsSummonMobile(petId) and not stillCppPet then
						local strikes = (PetWindow._MyPetFalseStrikes[petId] or 0) + 1
						PetWindow._MyPetFalseStrikes[petId] = strikes
						if strikes >= 4 then
							local isExplicitReq = (PetWindow._PendingReleaseTarget ~= nil
								and PetWindow._PendingReleaseTarget.id == petId
								and now <= (PetWindow._PendingReleaseTarget.expireAt or 0))
							local notInWindowPets = (windowPetSet[petId] ~= true)
							local hasOpl, isBondedOrTame = CheckPetOplBondedOrTameEarly(petId)
							local oplConfirmedWild = (hasOpl == true and isBondedOrTame == false)
							if notInWindowPets or isExplicitReq or inReleaseBurst or oplConfirmedWild then
								PetWindow._MyPetFalseStrikes[petId] = nil
								PetWindow.MarkPetReleased(petId, 15.0, isExplicitReq)
								needRefresh = true
								break
							end
						end
					else
						PetWindow._MyPetFalseStrikes[petId] = nil
					end
				elseif petId then
					PetWindow._MyPetFalseStrikes[petId] = nil
				end
			end
		end

		-- Lightweight signature check on WindowData.Pets.PetId
		if not needRefresh and WindowData and WindowData.Pets and type(WindowData.Pets.PetId) == "table" then
			local cnt, firstId, lastId = 0, 0, 0
			for _, pid in pairs(WindowData.Pets.PetId) do
				local n = tonumber(pid) or 0
				if n > 0 then
					cnt = cnt + 1
					if firstId == 0 then firstId = n end
					lastId = n
				end
			end
			local sig = tostring(cnt) .. ":" .. tostring(firstId) .. ":" .. tostring(lastId)
			if PetWindow._LastPetsSig ~= sig then
				PetWindow._LastPetsSig = sig
				needRefresh = true
			end
		end

		-- Check existing SortedPet visibility & bar window integrity
		-- [BUG-635] Only treat a pet as extracted if its real C++ window actually exists (catches hw=true, hd=true, ex=false ghosts!)
		if not needRefresh and #PetWindow.SortedPet > 0 then
			for i = 1, #PetWindow.SortedPet do
				local petId = PetWindow.SortedPet[i]
				local barWin = "MobileHealthBar_" .. tostring(petId)
				local hasRealExtracted = (MobileHealthBar ~= nil and MobileHealthBar.Handled[petId] == true and DoesWindowNameExist(barWin))
				if not hasRealExtracted then
					local inWorld = PetWindow.IsPetVisibleOnScreen(petId, curMounted)
					local isDocked = (PetWindow.DockedLookup[petId] == true)
					if inWorld ~= isDocked then
						needRefresh = true
						break
					end
					if isDocked and not PetWindow.Collapsed then
						if not DoesWindowNameExist(barWin) or not WindowGetShowing(barWin) then
							needRefresh = true
							break
						end
					end
				end
			end
		end

		-- [BUG-088 / BUG-643] Track dead -> alive resurrection transitions for SortedPet & KnownPets
		-- Never clear _PetDeadState on empty {MaxHealth=0, CurrentHealth=0} placeholder (require explicit alive HP > 0)
		local function checkResurrectTransition(pid)
			if not pid or pid <= 0 then return end
			local ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[pid]
			if not ms then return end
			local maxH = tonumber(ms.MaxHealth) or 0
			local curH = tonumber(ms.CurrentHealth) or 0
			local deadNow = IsMobileStatusDead(pid)
			local wasDead = PetWindow._PetDeadState[pid]
			if deadNow then
				PetWindow._PetDeadState[pid] = true
				if MobileHealthBar and MobileHealthBar._KnownDeadPet then
					MobileHealthBar._KnownDeadPet[pid] = true
				end
			elseif maxH > 0 and curH > 0 and ms.IsDead ~= true then
				PetWindow._PetDeadState[pid] = false
				if MobileHealthBar and MobileHealthBar._KnownDeadPet then
					MobileHealthBar._KnownDeadPet[pid] = nil
				end
			end
			if wasDead == true and PetWindow._PetDeadState[pid] == false then
				if Artemis and Artemis.DataStore and Artemis.DataStore.KnownMobileMeta
					and Artemis.DataStore.KnownMobileMeta[pid]
					and tonumber(Artemis.DataStore.KnownMobileMeta[pid].notoriety) == 7
				then
					Artemis.DataStore.KnownMobileMeta[pid].notoriety = nil
				end
				if Artemis and Artemis.DataStore and Artemis.DataStore.EnsureMobileNamePopulated then
					pcall(Artemis.DataStore.EnsureMobileNamePopulated, pid)
				end
				PetWindow._needSync = true
				needRefresh = true
			end
		end
		for i = 1, #PetWindow.SortedPet do
			checkResurrectTransition(PetWindow.SortedPet[i])
		end
		for i = 1, #PetWindow.KnownPets do
			checkResurrectTransition(PetWindow.KnownPets[i])
		end

		-- [BUG-088] Periodic fallback scan whenever Followers > 0 and dockedCnt < min(Followers, MAX_DOCK_PETS)
		if not needRefresh then
			local followers = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.Followers)) or 0
			local dockedCnt = #(PetWindow.DockedPetList or {})
			local targetMax = math.min(followers, PetWindow.MAX_DOCK_PETS)
			if followers > 0 and dockedCnt < targetMax then
				local threshold = (dockedCnt == 0) and 4 or 10
				PetWindow._EmptyRecoveryAccum = (PetWindow._EmptyRecoveryAccum or 0) + 1
				if PetWindow._EmptyRecoveryAccum >= threshold then
					PetWindow._EmptyRecoveryAccum = 0
					local candSorted = PetWindow.CollectOwnPetIds()
					for i = 1, #candSorted do
						local pid = candSorted[i]
						local barWin = "MobileHealthBar_" .. tostring(pid)
						local hasRealExtracted = (MobileHealthBar ~= nil and MobileHealthBar.Handled[pid] == true and DoesWindowNameExist(barWin))
						if not PetWindow.DockedLookup[pid]
							and not hasRealExtracted
							and PetWindow.IsPetVisibleOnScreen(pid, curMounted)
						then
							needRefresh = true
							break
						end
					end
				end
			else
				PetWindow._EmptyRecoveryAccum = 0
			end
		end

		if needRefresh then
			PetWindow.UpdatePet()
		end
	end
end

function PetWindow.Initialize()
	if WindowData and WindowData.Pets and WindowData.Pets.Type then
		pcall(RegisterWindowData, WindowData.Pets.Type, 0)
	end
	if WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.Type then
		pcall(RegisterWindowData, WindowData.PlayerStatus.Type, 0)
	end

	PetWindow.LoadConfig()
	PetWindow.LoadKnownPets()
	PetWindow.CreateDockWindow()

	-- BUG-033: Register event handlers on PetWindow's own window (never on "Root", avoiding HotbarSystem collision)
	local evWin = PetWindow.WINDOW_NAME
	if evWin and DoesWindowNameExist(evWin) then
		if WindowData and WindowData.Pets and WindowData.Pets.Event then
			WindowRegisterEventHandler(evWin, WindowData.Pets.Event, "PetWindow.UpdatePet")
		end
		if WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.Event then
			WindowRegisterEventHandler(evWin, WindowData.PlayerStatus.Event, "PetWindow.UpdateFollowers")
		end
	end

	PetWindow.LastMountedId = PetWindow.GetMountedMobileId()
	PetWindow.UpdatePet()
	PetWindow.SyncPlayerNotorietyColors(true)

	if Artemis.Scheduler then
		Artemis.Scheduler.Register("PetWindowFast", "fast", PetWindow.FastTick)
	end
end

function PetWindow.Shutdown()
	if Artemis and Artemis.MobileArrow and Artemis.MobileArrow.Hide then
		Artemis.MobileArrow.Hide(nil, "mhb")
	end
	PetWindow.UnregisterGlobalMouseUp()
	if Artemis.Scheduler then
		Artemis.Scheduler.Unregister("PetWindowResizeDrag")
		Artemis.Scheduler.Unregister("PetWindowFast")
	end
	local evWin = PetWindow.WINDOW_NAME
	if evWin and DoesWindowNameExist(evWin) then
		if WindowData and WindowData.Pets and WindowData.Pets.Event then
			pcall(WindowUnregisterEventHandler, evWin, WindowData.Pets.Event)
		end
		if WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.Event then
			pcall(WindowUnregisterEventHandler, evWin, WindowData.PlayerStatus.Event)
		end
	end
	PetWindow.SaveConfig()
	if DoesWindowNameExist(PetWindow.LISTENER_WIN) then
		DestroyWindow(PetWindow.LISTENER_WIN)
	end
end

----------------------------------------------------------------
-- BUG-592: Regression Self-Test (Own Summon vs Other Summon vs Released Tame Pet vs Dispel/Expire)
----------------------------------------------------------------
function PetWindow.RunBug592SelfTest()
	local results = { passed = 0, failed = 0, checks = {} }
	local function assertCheck(cond, name)
		if cond then
			results.passed = results.passed + 1
			table.insert(results.checks, { name = name, ok = true })
		else
			results.failed = results.failed + 1
			table.insert(results.checks, { name = name, ok = false })
		end
	end

	local origWindowData       = WindowData
	local origIsMobile         = IsMobile
	local origIsObjectIdPet    = IsObjectIdPet
	local origSortedPet        = PetWindow.SortedPet
	local origReversePet       = PetWindow.ReversePet
	local origIsActivePet      = PetWindow.IsActivePet
	local origKnownPets        = PetWindow.KnownPets
	local origKnownPetLookup   = PetWindow.KnownPetLookup
	local origReleasedBL       = PetWindow.ReleasedBlacklist
	local origLastRawPetsSet   = PetWindow._LastRawPetsSet
	local origPendingRel       = PetWindow._PendingReleaseTarget
	local origSaveKnownPets    = PetWindow.SaveKnownPets
	local origTfClassCache     = Artemis and Artemis.TargetFilter and Artemis.TargetFilter.MobileClassCache

	local okRun, runErr = pcall(function()
		local MY_ID         = 100592
		local OWN_SUMMON_ID = 9005921
		local OTH_SUMMON_ID = 9005922
		local REL_TAME_ID   = 9005923

		local WFn = (Artemis and Artemis.W) or function(s) return s end
		WindowData = {
			PlayerStatus = {
				PlayerId = MY_ID,
				Followers = 5,
				MaxFollowers = 5,
			},
			Pets = {
				PetId = { [1] = OWN_SUMMON_ID },
			},
			MobileName = {
				[OWN_SUMMON_ID] = { MobName = WFn("A Rising Colossus"), Notoriety = 6 },
				[OTH_SUMMON_ID] = { MobName = WFn("A Rising Colossus"), Notoriety = 6 },
				[REL_TAME_ID]   = { MobName = WFn("a cu sidhe"),        Notoriety = 3 },
			},
			MobileStatus = {
				[OWN_SUMMON_ID] = { CurrentHealth = 100, MaxHealth = 100, MyPet = false, IsDead = false, Notoriety = 6 },
				[OTH_SUMMON_ID] = { CurrentHealth = 100, MaxHealth = 100, MyPet = false, IsDead = false, Notoriety = 6 },
				[REL_TAME_ID]   = { CurrentHealth = 100, MaxHealth = 100, MyPet = false, IsDead = false, Notoriety = 3 },
			},
		}
		IsMobile = function(id)
			return id == OWN_SUMMON_ID or id == OTH_SUMMON_ID or id == REL_TAME_ID
		end
		IsObjectIdPet = function(id)
			return id == OWN_SUMMON_ID
		end
		PetWindow.SortedPet             = {}
		PetWindow.ReversePet            = {}
		PetWindow.IsActivePet           = {}
		PetWindow.KnownPets             = {}
		PetWindow.KnownPetLookup        = {}
		PetWindow.ReleasedBlacklist     = {}
		PetWindow._LastRawPetsSet       = {}
		PetWindow._PendingReleaseTarget = nil
		PetWindow.SaveKnownPets         = function() end
		if Artemis and Artemis.TargetFilter then
			Artemis.TargetFilter.MobileClassCache = {}
		end

		local TFRef = Artemis and Artemis.TargetFilter

		-- Case 1: Own summon (in Pets.PetId, IsObjectIdPet=true, MyPet=false, Red) -> collected as own pet, not blacklisted, not in KnownPets
		local sorted1, rev1 = PetWindow.CollectOwnPetIds()
		local tfOwn1 = TFRef and TFRef.IsOwnPet and TFRef.IsOwnPet(OWN_SUMMON_ID) or false
		assertCheck(
			rev1[OWN_SUMMON_ID] == true
			and #sorted1 == 1
			and tfOwn1 == true
			and not PetWindow.IsReleasedBlacklisted(OWN_SUMMON_ID)
			and not PetWindow.KnownPetLookup[OWN_SUMMON_ID],
			"CASE1_OWN_SUMMON_OWN_PET_AND_NO_KNOWN_POLLUTION"
		)

		-- Case 2: Other player's summon (not in Pets.PetId, IsObjectIdPet=false, MyPet=false) -> NOT own pet
		local tfOwn2 = TFRef and TFRef.IsOwnPet and TFRef.IsOwnPet(OTH_SUMMON_ID) or false
		assertCheck(tfOwn2 == false and rev1[OTH_SUMMON_ID] ~= true, "CASE2_OTHER_PLAYER_SUMMON_NOT_OWN_PET")

		-- Case 3: Released regular tame pet (non-summon, MyPet=false) -> blacklisted & excluded (BUG-088 regression guard)
		WindowData.Pets.PetId[2] = REL_TAME_ID
		local _, rev3 = PetWindow.CollectOwnPetIds()
		local tfOwn3 = TFRef and TFRef.IsOwnPet and TFRef.IsOwnPet(REL_TAME_ID) or false
		assertCheck(
			rev3[REL_TAME_ID] ~= true
			and PetWindow.IsReleasedBlacklisted(REL_TAME_ID) == true
			and tfOwn3 == false
			and rev3[OWN_SUMMON_ID] == true,
			"CASE3_RELEASED_TAME_PET_BLACKLISTED_SUMMON_KEPT"
		)

		-- Case 4a: Another pet released (Followers drops 5->3) while summon stays in Pets.PetId -> summon NOT released
		WindowData.Pets.PetId = { [1] = OWN_SUMMON_ID }
		WindowData.PlayerStatus.Followers = 3
		PetWindow.SortedPet = { OWN_SUMMON_ID }
		PetWindow.ReversePet = { [OWN_SUMMON_ID] = true }
		PetWindow.MarkReleasedPetsOnFollowerDrop(3)
		assertCheck(not PetWindow.IsReleasedBlacklisted(OWN_SUMMON_ID), "CASE4A_SUMMON_KEPT_WHILE_IN_PETS_ON_OTHER_DROP")

		-- Case 4b: Summon expires / dispelled (removed from Pets.PetId, Followers drops) -> summon released cleanly
		WindowData.Pets.PetId = {}
		WindowData.PlayerStatus.Followers = 2
		PetWindow.MarkReleasedPetsOnFollowerDrop(2)
		local _, rev4b = PetWindow.CollectOwnPetIds()
		assertCheck(
			PetWindow.IsReleasedBlacklisted(OWN_SUMMON_ID) == true and rev4b[OWN_SUMMON_ID] ~= true,
			"CASE4B_DISPELLED_SUMMON_EVICTED"
		)
	end)

	WindowData                      = origWindowData
	IsMobile                        = origIsMobile
	IsObjectIdPet                   = origIsObjectIdPet
	PetWindow.SortedPet             = origSortedPet
	PetWindow.ReversePet            = origReversePet
	PetWindow.IsActivePet           = origIsActivePet
	PetWindow.KnownPets             = origKnownPets
	PetWindow.KnownPetLookup        = origKnownPetLookup
	PetWindow.ReleasedBlacklist     = origReleasedBL
	PetWindow._LastRawPetsSet       = origLastRawPetsSet
	PetWindow._PendingReleaseTarget = origPendingRel
	PetWindow.SaveKnownPets         = origSaveKnownPets
	if Artemis and Artemis.TargetFilter then
		Artemis.TargetFilter.MobileClassCache = origTfClassCache
	end

	if not okRun then
		results.failed = results.failed + 1
		table.insert(results.checks, { name = "RUNTIME_ERROR: " .. tostring(runErr), ok = false })
	end
	return results
end

-- [BUG-635] Regression Self-Test:
--   1. UI.SetButtonText CloseBtn "X" -> "▶" clears isCloseIconBtn, hides Icon, shows Label
--   2. 5 consecutive mount -> dismount cycles preserve _UserExtractedPets & avoid isNewlyTamed reclaim
--   3. Ghost desync (hasWindow=true, Handled=true, DoesWindowNameExist=false) self-heals immediately
function PetWindow.RunMountGhostSelfTest()
	local failures = {}
	local function check(cond, msg)
		if not cond then
			failures[#failures + 1] = msg
		end
	end

	-- Case 1: UI.SetButtonText "X" -> "▶" on CloseBtn
	local UI = Artemis and Artemis.UI
	if UI and UI.SetButtonText and UI.Buttons then
		local mockBtn = "MockBug635CloseBtn"
		local origDoes = DoesWindowNameExist
		local origSetShow = WindowSetShowing
		local origSetText = LabelSetText
		local origApplyClose = UI.ApplyCloseButtonIcon
		local origApplyLead  = UI.ApplyButtonLeadSymbol
		local origMeta = UI.Buttons[mockBtn]
		local shownMap = {}
		local lastLabelW = nil

		local ok1, err1 = pcall(function()
			UI.Buttons[mockBtn] = { width = 20, height = 18, isCloseIconBtn = false, rawText = "▶" }
			DoesWindowNameExist = function(w)
				if w == mockBtn or w == (mockBtn .. "Icon") or w == (mockBtn .. "Label") then return true end
				return origDoes and origDoes(w) or false
			end
			WindowSetShowing = function(w, s)
				shownMap[w] = (s == true)
			end
			LabelSetText = function(w, txt)
				if w == (mockBtn .. "Label") then lastLabelW = txt end
			end
			UI.ApplyCloseButtonIcon = function(bName)
				UI.Buttons[bName].isCloseIconBtn = true
				shownMap[bName .. "Icon"]  = true
				shownMap[bName .. "Label"] = false
				return true
			end
			UI.ApplyButtonLeadSymbol = function() return false end

			UI.SetButtonText(mockBtn, "X")
			check(UI.Buttons[mockBtn].isCloseIconBtn == true and shownMap[mockBtn .. "Icon"] == true and shownMap[mockBtn .. "Label"] == false,
				"BUG635 Case1a: SetButtonText('X') applies close icon")
			UI.SetButtonText(mockBtn, "▶")
			check(UI.Buttons[mockBtn].isCloseIconBtn == false and shownMap[mockBtn .. "Icon"] == false and shownMap[mockBtn .. "Label"] == true,
				"BUG635 Case1b: SetButtonText('▶') clears isCloseIconBtn, hides Icon & shows Label")
			check(lastLabelW ~= nil and lastLabelW ~= L"", "BUG635 Case1c: Label text restored to ▶")
		end)
		DoesWindowNameExist      = origDoes
		WindowSetShowing         = origSetShow
		LabelSetText             = origSetText
		UI.ApplyCloseButtonIcon  = origApplyClose
		UI.ApplyButtonLeadSymbol = origApplyLead
		UI.Buttons[mockBtn]      = origMeta
		if not ok1 then failures[#failures + 1] = "Case1 runtime error: " .. tostring(err1) end
	end

	-- Case 2 & Case 3: Mount/dismount 5x + ghost (hw=true, hd=true, ex=false) self-heal
	local PET_ID = 99963501
	local origWinData    = WindowData
	local origIsMobile   = IsMobile
	local origIsObjPet   = IsObjectIdPet
	local origIsHbEn     = IsHealthBarEnabled
	local origGetDist    = GetDistanceFromPlayer
	local origDoes       = DoesWindowNameExist
	local origGetShow    = WindowGetShowing
	local origSetShow    = WindowSetShowing
	local origSorted     = PetWindow.SortedPet
	local origRev        = PetWindow.ReversePet
	local origActive     = PetWindow.IsActivePet
	local origKnown      = PetWindow.KnownPets
	local origKnownLkp   = PetWindow.KnownPetLookup
	local origExtracted  = PetWindow._UserExtractedPets
	local origExtPos     = PetWindow._ExtractedPetPos
	local origBL         = PetWindow.ReleasedBlacklist
	local origRestoreFn  = MobileHealthBar and MobileHealthBar.RestoreExtractedPetBar
	local origUpdState   = MobileHealthBar and MobileHealthBar.UpdateHealthBarState
	local origUpdStat    = MobileHealthBar and MobileHealthBar.UpdateStatus

	local ok23, err23 = pcall(function()
		local barWin = MobileHealthBar.GetWindowName(PET_ID)
		local winExists = true
		local winShown  = true
		local mounted   = false
		local restoreCount = 0

		WindowData = {
			PlayerStatus = { PlayerId = 1, Followers = 1, MaxFollowers = 5 },
			Pets         = { PetId = { [1] = PET_ID } },
			MobileStatus = { [PET_ID] = { MyPet = true, IsDead = false, CurrentHealth = 500, MaxHealth = 500 } },
			MountedObjId = 0,
		}
		IsMobile           = function(id) return (id == PET_ID) and (not mounted) end
		IsObjectIdPet      = function(id) return (id == PET_ID) end
		IsHealthBarEnabled = function(id) return (id == PET_ID) and (not mounted) end
		GetDistanceFromPlayer = function(id) return (id == PET_ID) and (mounted and 99 or 2) or 99 end
		DoesWindowNameExist = function(w)
			if w == barWin then return winExists end
			return origDoes and origDoes(w) or false
		end
		WindowGetShowing = function(w)
			if w == barWin then return winShown end
			return origGetShow and origGetShow(w) or false
		end
		WindowSetShowing = function(w, s)
			if w == barWin then winShown = (s == true) end
		end
		MobileHealthBar.RestoreExtractedPetBar = function(id)
			if id == PET_ID then
				restoreCount = restoreCount + 1
				winExists = true
				winShown  = true
				MobileHealthBar.hasWindow[PET_ID] = true
				MobileHealthBar.Handled[PET_ID]   = true
				return true
			end
			return false
		end
		MobileHealthBar.UpdateHealthBarState = function(id)
			if id == PET_ID then
				if mounted then winShown = false else winShown = true end
			end
		end
		MobileHealthBar.UpdateStatus = function() end

		PetWindow.SortedPet          = { PET_ID }
		PetWindow.ReversePet         = { [PET_ID] = true }
		PetWindow.IsActivePet        = { [PET_ID] = true }
		PetWindow.KnownPets          = { PET_ID }
		PetWindow.KnownPetLookup     = { [PET_ID] = true }
		PetWindow._UserExtractedPets = { [PET_ID] = true }
		PetWindow._ExtractedPetPos   = { [PET_ID] = { x = 400, y = 300 } }
		PetWindow.ReleasedBlacklist  = {}
		MobileHealthBar.hasWindow[PET_ID] = true
		MobileHealthBar.Handled[PET_ID]   = true

		-- Case 2: 5 consecutive mount -> dismount cycles (with temporary Pets.PetId dropout while mounted)
		for cycle = 1, 5 do
			mounted = true
			WindowData.MountedObjId = PET_ID
			WindowData.Pets.PetId   = {}
			PetWindow.UpdatePet()
			check(PetWindow._UserExtractedPets[PET_ID] == true, "BUG635 Case2_Mount" .. cycle .. ": _UserExtractedPets preserved")
			mounted = false
			WindowData.MountedObjId = 0
			WindowData.Pets.PetId   = { [1] = PET_ID }
			PetWindow.UpdatePet()
			check(MobileHealthBar.Handled[PET_ID] == true and winShown == true,
				"BUG635 Case2_Dismount" .. cycle .. ": stays extracted (not reclaimed) & re-shown")
		end

		-- Case 3: Artificial ghost state (hw=true, hd=true, ex=false) -> PetWindow.UpdatePet self-heals immediately
		winExists = false
		winShown  = false
		MobileHealthBar.hasWindow[PET_ID] = true
		MobileHealthBar.Handled[PET_ID]   = true
		check(MobileHealthBar.HasWindow(PET_ID) == false, "BUG635 Case3a: HasWindow checks DoesWindowNameExist")
		PetWindow.UpdatePet()
		check(restoreCount >= 1 and winExists == true and winShown == true and MobileHealthBar.Handled[PET_ID] == true,
			"BUG635 Case3b: Ghost state purged & extracted pet bar restored")
	end)

	WindowData                  = origWinData
	IsMobile                    = origIsMobile
	IsObjectIdPet               = origIsObjPet
	IsHealthBarEnabled          = origIsHbEn
	GetDistanceFromPlayer       = origGetDist
	DoesWindowNameExist         = origDoes
	WindowGetShowing            = origGetShow
	WindowSetShowing            = origSetShow
	PetWindow.SortedPet         = origSorted
	PetWindow.ReversePet        = origRev
	PetWindow.IsActivePet       = origActive
	PetWindow.KnownPets         = origKnown
	PetWindow.KnownPetLookup    = origKnownLkp
	PetWindow._UserExtractedPets = origExtracted
	PetWindow._ExtractedPetPos  = origExtPos
	PetWindow.ReleasedBlacklist = origBL
	if MobileHealthBar then
		MobileHealthBar.RestoreExtractedPetBar = origRestoreFn
		MobileHealthBar.UpdateHealthBarState   = origUpdState
		MobileHealthBar.UpdateStatus           = origUpdStat
		MobileHealthBar.hasWindow[PET_ID]      = nil
		MobileHealthBar.Handled[PET_ID]        = nil
	end
	if not ok23 then failures[#failures + 1] = "Case2/3 runtime error: " .. tostring(err23) end

	return (#failures == 0), failures
end
