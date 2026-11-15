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
MobilesOnScreen.HEADER_H = 26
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

-- Theme-independent neutral obsidian header palette (never altered by UI Gump Themes)
MobilesOnScreen.HEADER_STYLE = {
	BG             = { r = 10,  g = 12,  b = 15,  a = 0.95 },
	Border         = { r = 116, g = 130, b = 148, a = 0.98 },
	Text           = { r = 244, g = 247, b = 250 },
	TextHidden     = { r = 152, g = 162, b = 176 },
	BtnBG          = { r = 22,  g = 25,  b = 30,  a = 0.94 },
	BtnBorder      = { r = 82,  g = 92,  b = 106, a = 0.92 },
	BtnHover       = { r = 46,  g = 54,  b = 66,  a = 0.98 },
	LockActiveBG   = { r = 58,  g = 40,  b = 12,  a = 0.95 },
	LockActiveBdr  = { r = 245, g = 190, b = 50,  a = 0.98 },
	FilterBG       = { r = 20,  g = 26,  b = 34,  a = 0.94 },
	FilterBdr      = { r = 74,  g = 156, b = 208, a = 0.94 },
	ShowActiveBG   = { r = 18,  g = 32,  b = 32,  a = 0.94 },
	ShowActiveBdr  = { r = 52,  g = 198, b = 182, a = 0.95 },
	HideActiveBG   = { r = 46,  g = 20,  b = 22,  a = 0.95 },
	HideActiveBdr  = { r = 236, g = 88,  b = 82,  a = 0.96 },
	ResizeBG       = { r = 20,  g = 23,  b = 28,  a = 0.92 },
	ResizeBdr      = { r = 88,  g = 100, b = 118, a = 0.92 },
}

-- Preset dock templates for quick creation / rename
MobilesOnScreen.DOCK_PRESETS = {
	{
		name          = "全部",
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
	local n = math.floor((tonumber(pct) or 100) + 0.5)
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

function MobilesOnScreen.GetDefaultDocks()
	local TF = Artemis.TargetFilter
	local allNoto = (TF and TF.DEFAULT_DOCK_ALL_NOTO) or "0111111101110011111011000"
	local defScale = (MobileHealthBar and MobileHealthBar.GetScalePct and MobileHealthBar.GetScalePct()) or 100
	return {
		{
			id            = 1,
			name          = "全部",
			noto          = allNoto,
			locked        = false,
			collapsed     = false,
			sortByDist    = false,
			maxLimit      = 8,
			showFollowers = false,
			enabled       = true,
			x             = 208,
			y             = 150,
			scalePct      = defScale,
			borderColor   = "slate",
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

function MobilesOnScreen.ApplyDockScale(dockId, scalePct, persist)
	local dock = MobilesOnScreen.GetDockById(dockId)
	if not dock then return end
	dock.scalePct = ClampScalePct(scalePct)
	local effScale = MobilesOnScreen.GetDockEffectiveScale(dock)
	local forceUpdate = (persist ~= false)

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

	MobilesOnScreen.HandleAnchors()
	if persist ~= false then
		MobilesOnScreen.SaveDocksConfig()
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

function MobilesOnScreen.SaveDocksConfig()
	if not Interface or not Interface.SaveString then
		return
	end
	local parts = {}
	for i = 1, #MobilesOnScreen.Docks do
		local d = MobilesOnScreen.Docks[i]
		if d then
			MobilesOnScreen.SyncDockPositionFromScreen(d)
			local rec = table.concat({
				tostring(tonumber(d.id) or i),
				SanitizeDockName(d.name),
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
			}, "|")
			table.insert(parts, rec)
		end
	end
	Interface.SaveString(MobilesOnScreen.SAVE_KEY, table.concat(parts, ";"))
end

function MobilesOnScreen.LoadDocksConfig()
	local raw = nil
	local migratingFromV2 = false
	if Interface and Interface.LoadString then
		raw = Interface.LoadString(MobilesOnScreen.SAVE_KEY, "")
		if type(raw) ~= "string" or raw == "" then
			raw = Interface.LoadString("ArtemisMoS_DocksV2", "")
			if type(raw) == "string" and raw ~= "" then
				migratingFromV2 = true
			end
		end
	end
	local defScale = (MobileHealthBar and MobileHealthBar.GetScalePct and MobileHealthBar.GetScalePct()) or 100
	local loaded = {}
	if type(raw) == "string" and raw ~= "" then
		for rec in string.gmatch(raw, "([^;]+)") do
			local f = {}
			for token in string.gmatch(rec .. "|", "([^|]*)|") do
				table.insert(f, token)
			end
			if #f >= 9 then
				local id = tonumber(f[1]) or (#loaded + 1)
				local name = SanitizeDockName(f[2])
				local noto = NormalizeNoto25(f[3])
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
				local borderColor = MobilesOnScreen.NormalizeBorderColorId(f[13], fallbackColor)

				-- Skip legacy merged pet dock when migrating from V2 (now owned by dedicated PetWindow)
				if not (migratingFromV2 and (showFollowers or name == "自分のペットのみ")) then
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
					})
				end
			end
		end
	end
	if #loaded == 0 then
		loaded = MobilesOnScreen.GetDefaultDocks()
	end
	MobilesOnScreen.Docks = loaded
	MobilesOnScreen.RebuildDockspotsAlias()
	if migratingFromV2 then
		MobilesOnScreen.SaveDocksConfig()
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

	-- Seed ArtemisPosV3 coordinates from dock.x / dock.y if not yet stored
	if Interface and Interface.LoadNumber and Interface.SaveNumber then
		local savedX = Interface.LoadNumber("ArtemisPosV3_" .. win .. "_X", nil)
		local savedY = Interface.LoadNumber("ArtemisPosV3_" .. win .. "_Y", nil)
		if savedX == nil or savedY == nil then
			Interface.SaveNumber("ArtemisPosV3_" .. win .. "_X", math.floor(tonumber(dock.x) or 208))
			Interface.SaveNumber("ArtemisPosV3_" .. win .. "_Y", math.floor(tonumber(dock.y) or 150))
		end
	end

	if not DoesWindowNameExist(win) then
		local frameCol = MobilesOnScreen.GetDockFrameColor(dock)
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
			ignoreLock = true,
			savePos    = true,
			showAccent = false,
			bg         = st.BG,
			border     = frameCol,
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
			icon        = dock.locked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked",
			x           = 3,
			y           = 3,
			width       = 20,
			height      = 20,
			iconSize    = 16,
			bg          = st.BtnBG,
			border      = st.BtnBorder,
			hoverBg     = st.BtnHover,
			hoverBorder = { r = 245, g = 190, b = 50, a = 1.0 },
			tooltip     = "ドック位置・サイズをロック / 解除",
			onClick     = function()
				MobilesOnScreen.ToggleDockLock(dock.id)
			end,
			onRClick    = function()
				MobilesOnScreen.OpenDockContextMenu(dock.id)
			end,
		})

		-- 2. Target Filter Settings Icon Button (3D Cyan Funnel/Reticle Icon, x=25, y=3, w=20, h=20)
		UI.CreateIconButton(win, win .. "FilterBtn", {
			icon        = "ui_icon_mos_filter",
			x           = 25,
			y           = 3,
			width       = 20,
			height      = 20,
			iconSize    = 16,
			bg          = st.FilterBG,
			border      = st.FilterBdr,
			hoverBg     = st.BtnHover,
			hoverBorder = { r = 125, g = 211, b = 252, a = 1.0 },
			tooltip     = "このドックのターゲットフィルター設定を開く",
			onClick     = function()
				MobilesOnScreen.OpenDockFilterWindow(dock.id)
			end,
			onRClick    = function()
				MobilesOnScreen.OpenDockContextMenu(dock.id)
			end,
		})

		-- 3. Centered Dock Name Label (x=47, y=4, w=93, h=18)
		UI.CreateLabel(win, win .. "Title", {
			text      = dock.name or "ターゲット",
			x         = 47,
			y         = 4,
			width     = 93,
			height    = 18,
			align     = "center",
			wordWrap  = false,
			color     = st.Text,
			fontScale = 0.72,
		})

		-- 4. Target Show / Hide Toggle Icon Button (3D Eye Icon, x=142, y=3, w=20, h=20)
		UI.CreateIconButton(win, win .. "ShowToggleBtn", {
			icon        = dock.collapsed and "ui_icon_mos_hide" or "ui_icon_mos_show",
			x           = 142,
			y           = 3,
			width       = 20,
			height      = 20,
			iconSize    = 16,
			bg          = st.ShowActiveBG,
			border      = st.ShowActiveBdr,
			hoverBg     = st.BtnHover,
			hoverBorder = { r = 110, g = 231, b = 218, a = 1.0 },
			tooltip     = "ターゲット枠の表示 / 非表示を切り替え",
			onClick     = function()
				MobilesOnScreen.ToggleDockCollapse(dock.id)
			end,
			onRClick    = function()
				MobilesOnScreen.OpenDockContextMenu(dock.id)
			end,
		})

		-- 5. Bottom-Right Drag-Resize Handle Icon Button (x=164, y=10, w=13, h=13)
		UI.CreateIconButton(win, win .. "ResizeBtn", {
			icon        = "ui_icon_size_unlocked",
			x           = MobilesOnScreen.HEADER_W - 16,
			y           = MobilesOnScreen.HEADER_H - 16,
			width       = 13,
			height      = 13,
			iconSize    = 11,
			bg          = st.ResizeBG,
			border      = st.ResizeBdr,
			hoverBg     = st.BtnHover,
			hoverBorder = { r = 148, g = 196, b = 248, a = 1.0 },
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
	WindowSetShowing(win, visible)

	-- Always enforce theme-independent obsidian background & user-selected 2px outer frame color
	local frameCol = MobilesOnScreen.GetDockFrameColor(dock)
	UI.ApplyStyle(win .. "BG", st.BG)
	UI.ApplyStyle(win .. "Border", frameCol)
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

function MobilesOnScreen.OnDockHeaderLButtonDown(dockId, wnd, flags, x, y)
	local dock = MobilesOnScreen.GetDockById(dockId)
	if not dock or dock.locked then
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
	local dock = MobilesOnScreen.GetDockById(dockId)
	if not dock then return end
	local W = (Artemis and Artemis.W) or StringToWString
	local TF = Artemis.TargetFilter
	local filterSummary = (TF and TF.DescribeNoto and TF.DescribeNoto(dock.noto)) or "カスタム"
	local scalePct = MobilesOnScreen.GetDockScalePct(dock)
	local lockStr = dock.locked and "ロック中" or "移動・リサイズ可"
	local visStr = dock.collapsed and "非表示中" or "表示中"
	local frameColEntry = MobilesOnScreen.GetDockFrameColor(dock)
	if ItemProperties and ItemProperties.SetActiveItem then
		ItemProperties.SetActiveItem({
			windowName = wnd,
			itemId     = 6200 + (tonumber(dock.id) or 1),
			itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
			title      = W("移動ターゲットドック: " .. tostring(dock.name)),
			body       = W("適用フィルター: " .. filterSummary
				.. "\n枠の色: " .. tostring(frameColEntry.name or "標準スレート") .. " (テーマ非干渉)"
				.. "\nターゲット枠: " .. visStr .. " / 最大 " .. tostring(dock.maxLimit or 8) .. " 件"
				.. (dock.sortByDist and " (距離順)" or "")
				.. "\n表示サイズ: " .. tostring(scalePct) .. "% (" .. lockStr .. ")"
				.. "\n\n[左アイコン] 位置ロック切替  [フィルターアイコン] 条件編集"
				.. "\n[目アイコン] ターゲット枠の表示/非表示  [右下ハンドル] リサイズ"
				.. "\n[右クリック] 枠の色変更(16色)・名前変更・新規ドック追加・削除"),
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
	MobilesOnScreen.HandleAnchors()
	MobilesOnScreen.SaveDocksConfig()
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
-- Filter Editor & Rename Modal Dialog for Docks
----------------------------------------------------------------
function MobilesOnScreen.OpenDockFilterWindow(dockId)
	local dock = MobilesOnScreen.GetDockById(dockId)
	if not dock then return end
	if not Artemis.TargetFilter or not Artemis.TargetFilter.Open then
		return
	end
	Artemis.TargetFilter.Open({
		title      = "移動ターゲットドック [" .. tostring(dock.name) .. "] フィルター設定",
		subtitle   = "このドックに自動表示する対象を選択してください（数量・距離指定なし）",
		notoString = dock.noto,
		showCount  = false,
		onSave     = function(newNoto)
			dock.noto = NormalizeNoto25(newNoto)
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

	local presetNames = { "全部", "赤・オレンジ", "モンスター・敵対", "味方・青・緑", "プレイヤーのみ" }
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
function MobilesOnScreen.CreateNewDock(customName, customNoto, sourceDockId, showFollowers, customBorderColor)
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

	-- Default new dock is "赤・オレンジ" (Red & Orange) so creating a new dock immediately demonstrates filtering
	local defaultRedOrange = "0000011000000000011011100"
	local resolvedName = SanitizeDockName(customName or "赤・オレンジ")
	local defaultColor = (resolvedName == "赤・オレンジ") and "red" or "slate"
	local clampedX = math.max(16, math.min(1650, baseX))
	local clampedY = math.max(16, math.min(920, baseY))
	local newWin = MobilesOnScreen.GetDockWindowName(newId)
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber("ArtemisPosV3_" .. newWin .. "_X", clampedX)
		Interface.SaveNumber("ArtemisPosV3_" .. newWin .. "_Y", clampedY)
	end

	local newDock = {
		id            = newId,
		name          = resolvedName,
		noto          = NormalizeNoto25(customNoto or defaultRedOrange),
		locked        = false,
		collapsed     = false,
		sortByDist    = false,
		maxLimit      = 8,
		showFollowers = (showFollowers == true),
		enabled       = true,
		x             = clampedX,
		y             = clampedY,
		scalePct      = inheritScale,
		borderColor   = MobilesOnScreen.NormalizeBorderColorId(customBorderColor, defaultColor),
	}

	table.insert(MobilesOnScreen.Docks, newDock)
	MobilesOnScreen.DockMobileLists[newDock.id] = {}
	MobilesOnScreen.RebuildDockspotsAlias()
	MobilesOnScreen.CreateDockWindow(newDock)
	MobilesOnScreen.SaveDocksConfig()
	MobilesOnScreen.ScanAndDockMobiles(true)

	-- Open the filter settings right away so the user can customize it
	MobilesOnScreen.OpenDockFilterWindow(newDock.id)
	return newDock
end

function MobilesOnScreen.DeleteDock(dockId)
	if #MobilesOnScreen.Docks <= 1 then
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

	MobilesOnScreen.RebuildDockspotsAlias()
	MobilesOnScreen.SaveDocksConfig()
	MobilesOnScreen.ScanAndDockMobiles(true)
end

function MobilesOnScreen.ResetToDefaultDocks()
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

	ContextMenu.CreateLuaContextMenuItemWithString(
		W("★ フィルター設定を開く (" .. tostring(dock.name) .. ")"),
		0, 6201, dock.id, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("✎ ドックの名前・枠色を変更..."),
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
		W("枠の色を変更 (" .. tostring(curColorEntry.name or "標準スレート") .. ")"),
		0, 0, "null", false, colorSub, nil, curColorEntry
	)

	-- Add new dock submenu (presets + custom)
	local addSub = {}
	for i = 1, #MobilesOnScreen.DOCK_PRESETS do
		local p = MobilesOnScreen.DOCK_PRESETS[i]
		local pCol = MobilesOnScreen.GetDockFrameColor(p.borderColor or "slate")
		table.insert(addSub, {
			str         = W("＋ 「" .. p.name .. "」ドックを追加"),
			flags       = 0,
			returnCode  = 6250 + i,
			param       = dock.id,
			swatchColor = pCol,
		})
	end
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("＋ 新しい移動ターゲットドックを追加"),
		0, 0, "null", false, addSub
	)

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
		W("ドック＆ターゲット枠のサイズ (" .. tostring(curScalePct) .. "%)"),
		0, 0, "null", false, scaleSub
	)

	ContextMenu.CreateLuaContextMenuItemWithString(
		W((dock.sortByDist and "★ " or "    ") .. "距離順ソート (近い順)"),
		0, 6203, dock.id, false
	)

	local limitSub = {}
	local limits = { 5, 8, 10, 12, 16 }
	local curLimit = tonumber(dock.maxLimit) or 8
	for i = 1, #limits do
		local lim = limits[i]
		local prefix = (lim == curLimit) and "★ " or "    "
		table.insert(limitSub, {
			str        = W(prefix .. tostring(lim) .. " 件"),
			flags      = 0,
			returnCode = 6300 + lim,
			param      = dock.id,
		})
	end
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("最大表示バー数 (" .. tostring(curLimit) .. " 件)"),
		0, 0, "null", false, limitSub
	)

	ContextMenu.CreateLuaContextMenuItemWithString(
		W((dock.locked and "★ " or "    ") .. "このドックの位置・サイズをロック"),
		0, 6205, dock.id, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(((not dock.collapsed) and "★ " or "    ") .. "ターゲット枠を表示する"),
		0, 6206, dock.id, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("このドック内のHPバーをクリア"),
		0, 6207, dock.id, false
	)

	if #MobilesOnScreen.Docks > 1 then
		ContextMenu.CreateLuaContextMenuItemWithString(
			W("このドックを削除 (" .. tostring(dock.name) .. ")"),
			0, 6208, dock.id, false
		)
	end

	ContextMenu.CreateLuaContextMenuItemWithString(
		W("デフォルトの移動ターゲットドック（全部）にリセット"),
		0, 6209, dock.id, false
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
		elseif code > 6250 and code <= 6250 + #MobilesOnScreen.DOCK_PRESETS then
			local p = MobilesOnScreen.DOCK_PRESETS[code - 6250]
			if p then
				MobilesOnScreen.CreateNewDock(p.name, p.noto, dId, false, p.borderColor)
			end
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

local function GetPriorityOrderedDocks()
	local ordered = {}
	for i = 1, #MobilesOnScreen.Docks do
		local d = MobilesOnScreen.Docks[i]
		if d and d.enabled ~= false then
			ordered[#ordered + 1] = {
				dock      = d,
				orderIdx  = i,
				flagCount = CountPositiveNotoFlags(d.noto),
			}
		end
	end
	if #ordered > 1 then
		table.sort(ordered, function(a, b)
			if a.flagCount ~= b.flagCount then
				return a.flagCount < b.flagCount
			end
			return a.orderIdx < b.orderIdx
		end)
	end
	return ordered
end

function MobilesOnScreen.DoesMobileMatchDock(mobileId, dock)
	if not dock or dock.enabled == false then
		return false
	end
	if Artemis.TargetFilter and Artemis.TargetFilter.Evaluate then
		return Artemis.TargetFilter.Evaluate(mobileId, dock.noto, 999, true, true)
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

function MobilesOnScreen.RedockMobile(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return end
	MobilesOnScreen.ExplicitlyClosed[mobileId] = nil
	if MobileHealthBar then
		MobileHealthBar.Handled[mobileId] = false
		MobileHealthBar.UpdateActionButtonVisual(mobileId)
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

function MobilesOnScreen.ScanAndDockMobiles(forceRescan)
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
			else
				local isPet = MobilesOnScreen.IsPet(mobId)
				local claimedByPetDock = isPet and petDockActive
				local dist = GetDistanceFromPlayer and GetDistanceFromPlayer(mobId) or -1
				local mData = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobId]
				local isDead = mData and mData.IsDead == true
				local validMob = (IsMobile == nil) or (IsMobile(mobId) == true)
				local outOfRange = (not isPet) and (dist < 0 or dist > 26 or MobileHealthBar.windowDisabled[mobId] == true)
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
	local candidates = MobilesOnScreen.CollectCandidateMobiles()
	for i = 1, #candidates do
		local mobId = candidates[i]
		local isPet = MobilesOnScreen.IsPet(mobId)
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
			if isPet or (dist >= 0 and dist <= 22) then
				for rIdx = 1, #orderedDocks do
					local dock = orderedDocks[rIdx].dock
					local list = MobilesOnScreen.DockMobileLists[dock.id] or {}
					MobilesOnScreen.DockMobileLists[dock.id] = list
					local maxLim = math.max(1, tonumber(dock.maxLimit) or 8)
					if #list < maxLim and MobilesOnScreen.DoesMobileMatchDock(mobId, dock) then
						MobileHealthBar.CreateHealthBar(mobId, "docked")
						if MobileHealthBar.hasWindow[mobId] and MobileHealthBar.Handled[mobId] == false then
							table.insert(list, mobId)
							currentlyDockedDock[mobId] = dock.id
						end
						break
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

	MobilesOnScreen.HandleAnchors()
end

function MobilesOnScreen.HandleAnchors()
	local globalShow = GetHUDSetting("ShowMobilesOnScreen", true) and not MobilesOnScreen.Hidden

	for i = 1, #MobilesOnScreen.Docks do
		local dock = MobilesOnScreen.Docks[i]
		local dockWin = MobilesOnScreen.GetDockWindowName(dock.id)
		local dockVisible = globalShow and (dock.enabled ~= false)
		local dockEffScale = MobilesOnScreen.GetDockEffectiveScale(dock)
		if DoesWindowNameExist(dockWin) then
			WindowSetShowing(dockWin, dockVisible)
			if Artemis.UI and Artemis.UI.SetWindowScale then
				Artemis.UI.SetWindowScale(dockWin, dockEffScale, false)
			end
		end

		local list = MobilesOnScreen.DockMobileLists[dock.id] or {}
		local maxLim = math.max(1, tonumber(dock.maxLimit) or 8)
		local prevAnchorWin = dockWin
		local shownInDock = 0

		for j = 1, #list do
			local mobId = list[j]
			local barWin = MobileHealthBar and MobileHealthBar.GetWindowName(mobId)
			if barWin and DoesWindowNameExist(barWin) and MobileHealthBar.Handled[mobId] == false then
				if not dockVisible or dock.collapsed or shownInDock >= maxLim then
					WindowSetShowing(barWin, false)
				else
					shownInDock = shownInDock + 1
					if Artemis.UI and Artemis.UI.SetWindowScale then
						Artemis.UI.SetWindowScale(barWin, dockEffScale, false)
					end
					WindowSetShowing(barWin, true)
					WindowClearAnchors(barWin)
					WindowAddAnchor(barWin, "bottomleft", prevAnchorWin, "topleft", 0, 2)
					prevAnchorWin = barWin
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
end

----------------------------------------------------------------
-- FastTick & Module Lifecycle
----------------------------------------------------------------
function MobilesOnScreen.FastTick()
	-- Poll MobilesOnScreen every 5 ticks (~0.25s)
	if GetHUDSetting("ShowMobilesOnScreen", true) and not MobilesOnScreen.Hidden then
		MobilesOnScreen.ScanAccum = (MobilesOnScreen.ScanAccum or 0) + 1
		if MobilesOnScreen.ScanAccum >= 5 then
			MobilesOnScreen.ScanAccum = 0
			MobilesOnScreen.ScanAndDockMobiles(false)
		end
	end
end

function MobilesOnScreen.Initialize()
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
	MobilesOnScreen.UnregisterGlobalMouseUp()
	if Artemis.Scheduler then
		Artemis.Scheduler.Unregister("MoSDockResizeDrag")
		Artemis.Scheduler.Unregister("MobilesOnScreenFast")
	end
	MobilesOnScreen.SaveDocksConfig()
	MobilesOnScreen.CloseRenameDialog()
	if DoesWindowNameExist(MobilesOnScreen.LISTENER_WIN) then
		DestroyWindow(MobilesOnScreen.LISTENER_WIN)
	end
end
