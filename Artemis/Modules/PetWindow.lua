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
PetWindow.AUTO_BORDER_ID    = "player"

PetWindow.HEADER_W          = 180
PetWindow.HEADER_H          = 26
PetWindow.BAR_OFFSET        = 3
PetWindow.MIN_SCALE_PCT     = 65
PetWindow.MAX_SCALE_PCT     = 150
PetWindow.MAX_DOCK_PETS     = 8

PetWindow.Locked            = false
PetWindow.Collapsed         = false
PetWindow.ScalePct          = nil
PetWindow.PosX              = 24
PetWindow.PosY              = 150
PetWindow.BorderColor       = "player"

PetWindow.SortedPet            = {}   -- ordered array of pet mobileIds from WindowData.Pets.PetId
PetWindow.DockedPetList        = {}   -- currently docked pet mobileIds under PetWindow
PetWindow.DockedLookup         = {}   -- [mobileId] = true when currently docked in PetWindow
PetWindow.ReversePet           = {}   -- [mobileId] = true for all own pets in WindowData.Pets.PetId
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

-- Theme-independent neutral obsidian header palette (never altered by UI Gump Themes)
PetWindow.HEADER_STYLE = {
	BG            = { r = 10,  g = 12,  b = 15,  a = 0.95 },
	Border        = { r = 36,  g = 224, b = 68,  a = 1.00 },
	Text          = { r = 244, g = 247, b = 250 },
	TextHidden    = { r = 152, g = 162, b = 176 },
	BtnBG         = { r = 22,  g = 25,  b = 30,  a = 0.94 },
	BtnBorder     = { r = 82,  g = 92,  b = 106, a = 0.92 },
	BtnHover      = { r = 46,  g = 54,  b = 66,  a = 0.98 },
	LockActiveBG  = { r = 58,  g = 40,  b = 12,  a = 0.95 },
	LockActiveBdr = { r = 245, g = 190, b = 50,  a = 0.98 },
	ShowActiveBG  = { r = 18,  g = 32,  b = 32,  a = 0.94 },
	ShowActiveBdr = { r = 52,  g = 198, b = 182, a = 0.95 },
	HideActiveBG  = { r = 46,  g = 20,  b = 22,  a = 0.95 },
	HideActiveBdr = { r = 236, g = 88,  b = 82,  a = 0.96 },
	ResizeBG      = { r = 20,  g = 23,  b = 28,  a = 0.92 },
	ResizeBdr     = { r = 88,  g = 100, b = 118, a = 0.92 },
}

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
	return { id = "blue", name = "ネーム青 (イノセント)", r = 42, g = 168, b = 255, a = 1.00 }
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
	local n = math.floor((tonumber(pct) or 100) + 0.5)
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

function PetWindow.SaveConfig()
	if not Interface or not Interface.SaveString then
		return
	end
	PetWindow.SyncPositionFromScreen()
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
	local defScale = (MobileHealthBar and MobileHealthBar.GetScalePct and MobileHealthBar.GetScalePct()) or 100
	PetWindow.Locked      = (Interface and Interface.LoadBoolean and Interface.LoadBoolean("PetWindowLocked", false)) or false
	PetWindow.Collapsed   = (Interface and Interface.LoadBoolean and Interface.LoadBoolean("PetWindowHidden", false)) or false
	PetWindow.ScalePct    = defScale
	PetWindow.PosX        = 24
	PetWindow.PosY        = 150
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
				PetWindow.PosX        = tonumber(f[4]) or 24
				PetWindow.PosY        = tonumber(f[5]) or 150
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
					PetWindow.PosX        = tonumber(f[4]) or 24
					PetWindow.PosY        = tonumber(f[5]) or 150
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

function PetWindow.ApplyScale(scalePct, persist)
	PetWindow.ScalePct = ClampScalePct(scalePct)
	local effScale = PetWindow.GetEffectiveScale()
	local forceUpdate = (persist ~= false)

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
		PetWindow.SaveConfig()
	end
end

----------------------------------------------------------------
-- Window Creation & Visual Refresh
----------------------------------------------------------------
function PetWindow.IsShowing()
	return GetHUDSetting("ShowPetWindow", true) ~= false
end

function PetWindow.SetShowing(show)
	local flag = (show == true)
	SetHUDSetting("ShowPetWindow", flag)
	PetWindow.RefreshVisuals()
	if not flag then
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
		local frameCol = PetWindow.GetFrameColor()
		UI.CreateWindow({
			name          = win,
			width         = PetWindow.HEADER_W,
			height        = PetWindow.HEADER_H,
			point         = "topleft",
			x             = tonumber(PetWindow.PosX) or 24,
			y             = tonumber(PetWindow.PosY) or 150,
			visible       = PetWindow.IsShowing(),
			movable       = false,
			ignoreLock    = true,
			savePos       = true,
			showAccent    = false,
			bg            = st.BG,
			border        = frameCol,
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
		})

		-- Inset inner background by 2px so $parentBorder forms a crisp 2px full-perimeter frame
		if DoesWindowNameExist(win .. "BG") then
			WindowClearAnchors(win .. "BG")
			WindowAddAnchor(win .. "BG", "topleft", win, "topleft", 2, 2)
			WindowAddAnchor(win .. "BG", "bottomright", win, "bottomright", -2, -2)
		end
		if DoesWindowNameExist(win .. "BGStripe") then
			WindowSetShowing(win .. "BGStripe", false)
		end
		if DoesWindowNameExist(win .. "Accent") then
			WindowSetShowing(win .. "Accent", false)
		end

		-- 1. Left Position Lock Icon Button (3D Pushpin Icon, x=3, y=3, w=20, h=20)
		UI.CreateIconButton(win, win .. "LockBtn", {
			icon        = PetWindow.Locked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked",
			x           = 3,
			y           = 3,
			width       = 20,
			height      = 20,
			iconSize    = 16,
			bg          = st.BtnBG,
			border      = st.BtnBorder,
			hoverBg     = st.BtnHover,
			hoverBorder = { r = 245, g = 190, b = 50, a = 1.0 },
			tooltip     = "ペットドックの位置・サイズをロック / 解除",
			onClick     = function()
				PetWindow.ToggleLock()
			end,
			onRClick    = function()
				PetWindow.OpenContextMenu()
			end,
		})

		-- 2. Centered Title Label: "ペット [Followers/MaxFollowers]" (x=25, y=4, w=115, h=18)
		UI.CreateLabel(win, win .. "Title", {
			text      = "ペット [0/5]",
			x         = 25,
			y         = 4,
			width     = 115,
			height    = 18,
			align     = "center",
			wordWrap  = false,
			color     = st.Text,
			fontScale = 0.74,
		})

		-- 3. Right Target Show / Hide Toggle Icon Button (3D Eye Icon, x=142, y=3, w=20, h=20)
		UI.CreateIconButton(win, win .. "ShowToggleBtn", {
			icon        = PetWindow.Collapsed and "ui_icon_mos_hide" or "ui_icon_mos_show",
			x           = 142,
			y           = 3,
			width       = 20,
			height      = 20,
			iconSize    = 16,
			bg          = st.ShowActiveBG,
			border      = st.ShowActiveBdr,
			hoverBg     = st.BtnHover,
			hoverBorder = { r = 110, g = 231, b = 218, a = 1.0 },
			tooltip     = "ペットHPバーの表示 / 非表示を切り替え",
			onClick     = function()
				PetWindow.ToggleCollapse()
			end,
			onRClick    = function()
				PetWindow.OpenContextMenu()
			end,
		})

		-- 4. Bottom-Right Drag-Resize Handle Icon Button (x=164, y=10, w=13, h=13)
		UI.CreateIconButton(win, win .. "ResizeBtn", {
			icon        = "ui_icon_size_unlocked",
			x           = PetWindow.HEADER_W - 16,
			y           = PetWindow.HEADER_H - 16,
			width       = 13,
			height      = 13,
			iconSize    = 11,
			bg          = st.ResizeBG,
			border      = st.ResizeBdr,
			hoverBg     = st.BtnHover,
			hoverBorder = { r = 148, g = 196, b = 248, a = 1.0 },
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
end

function PetWindow.RefreshVisuals()
	local win = PetWindow.WINDOW_NAME
	if not DoesWindowNameExist(win) then
		return
	end

	local UI = Artemis.UI
	local st = PetWindow.HEADER_STYLE
	local visible = PetWindow.IsShowing()
	WindowSetShowing(win, visible)

	-- Always enforce theme-independent obsidian background & user-selected 2px outer frame color
	local frameCol = PetWindow.GetFrameColor()
	UI.ApplyStyle(win .. "BG", st.BG)
	UI.ApplyStyle(win .. "Border", frameCol)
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

function PetWindow.OnHeaderLButtonDown(wnd, flags, x, y)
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
				.. "\n[右下ハンドル] ドック＆ペット枠の連動リサイズ"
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
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("ペットドック自体を非表示にする（設定から再表示可）"),
		0, 6105, 0, false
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
	elseif code == 6105 then
		PetWindow.SetShowing(false)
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
function PetWindow.GetMountedMobileId()
	local mountedId = (WindowData and tonumber(WindowData.MountedObjId)) or 0
	if mountedId > 0 then
		return mountedId
	end
	if IsRiding and type(IsRiding) == "function" then
		local ok, res = pcall(IsRiding)
		if ok and res and WindowData and tonumber(WindowData.MountId) and tonumber(WindowData.MountId) > 0 then
			return tonumber(WindowData.MountId)
		end
	end
	return 0
end

function PetWindow.IsPet(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return false end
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
	if not PetWindow.IsPet(mobileId) or not PetWindow.IsShowing() then
		return false
	end
	if PetWindow.GetMountedMobileId() == mobileId then
		return false
	end

	MobileHealthBar.Handled[mobileId] = false
	MobileHealthBar.UpdateActionButtonVisual(mobileId)
	local barWin = MobileHealthBar.GetWindowName(mobileId)
	if DoesWindowNameExist(barWin) then
		WindowSetMoving(barWin, false)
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
			MobileHealthBar.UpdateActionButtonVisual(petId)
			local barWin = MobileHealthBar.GetWindowName(petId)
			if DoesWindowNameExist(barWin) then
				WindowSetMoving(barWin, false)
			end
			changed = true
		end
	end
	if changed then
		PetWindow.UpdatePet()
	end
end

function PetWindow.UpdatePet()
	PetWindow.UpdateFollowers()

	-- 1. Rebuild SortedPet & ReversePet from WindowData.Pets.PetId
	local newSorted = {}
	local newReverse = {}
	if WindowData and WindowData.Pets and type(WindowData.Pets.PetId) == "table" then
		for i = 1, #WindowData.Pets.PetId do
			local petId = tonumber(WindowData.Pets.PetId[i]) or 0
			if petId > 0 and not newReverse[petId] then
				newReverse[petId] = true
				table.insert(newSorted, petId)
			end
		end
	end

	-- 2. Close docked bars of pets that were stabled / released / dismissed
	local toClose = {}
	local toRefreshReleased = {}
	for oldPetId, _ in pairs(PetWindow.ReversePet) do
		if not newReverse[oldPetId] then
			PetWindow.RemoveFromDock(oldPetId)
			if MobileHealthBar and MobileHealthBar.hasWindow[oldPetId] then
				if MobileHealthBar.Handled[oldPetId] == false then
					table.insert(toClose, oldPetId)
				else
					table.insert(toRefreshReleased, oldPetId)
				end
			end
		end
	end
	PetWindow.SortedPet = newSorted
	PetWindow.ReversePet = newReverse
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

	if not PetWindow.IsShowing() then
		return
	end

	-- 3. Build docked pet bar list (excluding mounted pet, extracted bars, and out-of-range pets)
	local mountedId = PetWindow.GetMountedMobileId()
	local activeDocked = {}
	local activeLookup = {}

	for i = 1, #PetWindow.SortedPet do
		local petId = PetWindow.SortedPet[i]
		if petId == mountedId then
			if MobileHealthBar and MobileHealthBar.hasWindow[petId] and MobileHealthBar.Handled[petId] == false then
				MobileHealthBar.CloseWindowByMobileId(petId, true, true)
			end
		elseif MobileHealthBar and MobileHealthBar.Handled[petId] == true then
			-- Extracted by user: leave floating on screen
		elseif #activeDocked < PetWindow.MAX_DOCK_PETS then
			-- Ensure MobileName is registered when pet is in range (Default UI PetWindow.lua pattern)
			local hasNameData = WindowData and WindowData.MobileName and WindowData.MobileName[petId] ~= nil
			if not hasNameData and WindowData and WindowData.MobileName and WindowData.MobileName.Type then
				pcall(RegisterWindowData, WindowData.MobileName.Type, petId)
				hasNameData = (WindowData.MobileName[petId] ~= nil)
			end
			local inWorld = hasNameData or (IsMobile and IsMobile(petId) == true)
			if inWorld then
				-- Claim from MobilesOnScreen if it happened to be placed there earlier
				if MobilesOnScreen and MobilesOnScreen.RemoveFromDockLists then
					MobilesOnScreen.RemoveFromDockLists(petId, false)
				end
				if MobileHealthBar and not MobileHealthBar.hasWindow[petId] then
					MobileHealthBar.Forced = true
					MobileHealthBar.CreateHealthBar(petId, "docked")
					MobileHealthBar.Forced = nil
				end
				if MobileHealthBar and MobileHealthBar.hasWindow[petId] then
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
			else
				-- Pet is out of client view range (e.g. parked far away): close docked bar, header still shows [x/5]
				if MobileHealthBar and MobileHealthBar.hasWindow[petId] and MobileHealthBar.Handled[petId] == false then
					MobileHealthBar.CloseWindowByMobileId(petId, true, true)
				end
			end
		end
	end

	PetWindow.DockedPetList = activeDocked
	PetWindow.DockedLookup = activeLookup
	PetWindow.UpdateAnchors()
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
				WindowSetShowing(barWin, false)
			else
				MobileHealthBar.ApplyWindowScaleSafe(barWin, effScale, false)
				WindowClearAnchors(barWin)
				WindowAddAnchor(barWin, "bottomleft", parentAnchor, "topleft", 0, PetWindow.BAR_OFFSET)
				WindowSetShowing(barWin, true)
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

	-- Poll every 10 fast ticks (~0.5s) to catch mount/dismount & pets entering/leaving client view range
	PetWindow.PollAccum = (PetWindow.PollAccum or 0) + 1
	if PetWindow.PollAccum < 10 then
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

	-- Check if any own pet entered or left client range since last event
	if PetWindow.IsShowing() and #PetWindow.SortedPet > 0 then
		local needRefresh = false
		for i = 1, #PetWindow.SortedPet do
			local petId = PetWindow.SortedPet[i]
			if petId ~= curMounted and (not MobileHealthBar or MobileHealthBar.Handled[petId] ~= true) then
				local inWorld = (IsMobile and IsMobile(petId) == true)
					or (WindowData and WindowData.MobileName and WindowData.MobileName[petId] ~= nil)
				local isDocked = (PetWindow.DockedLookup[petId] == true)
				if inWorld ~= isDocked then
					needRefresh = true
					break
				end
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
	if WindowData and WindowData.Pets and WindowData.Pets.Event then
		WindowRegisterEventHandler("Root", WindowData.Pets.Event, "PetWindow.UpdatePet")
	end
	if WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.Event then
		WindowRegisterEventHandler("Root", WindowData.PlayerStatus.Event, "PetWindow.UpdateFollowers")
	end

	PetWindow.LoadConfig()
	PetWindow.CreateDockWindow()
	PetWindow.LastMountedId = PetWindow.GetMountedMobileId()
	PetWindow.UpdatePet()
	PetWindow.SyncPlayerNotorietyColors(true)

	if Artemis.Scheduler then
		Artemis.Scheduler.Register("PetWindowFast", "fast", PetWindow.FastTick)
	end
end

function PetWindow.Shutdown()
	PetWindow.UnregisterGlobalMouseUp()
	if Artemis.Scheduler then
		Artemis.Scheduler.Unregister("PetWindowResizeDrag")
		Artemis.Scheduler.Unregister("PetWindowFast")
	end
	PetWindow.SaveConfig()
	if DoesWindowNameExist(PetWindow.LISTENER_WIN) then
		DestroyWindow(PetWindow.LISTENER_WIN)
	end
end
