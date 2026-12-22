----------------------------------------------------------------
-- Artemis Lap Timer Module (BUG-484 / R-01-594)
-- File: Modules/LapTimer.lua
--
-- Features:
--   - High-precision HH:MM:SS.mmm stopwatch (relative dt accumulation;
--     0.00ms idle via Scheduler.Unregister when stopped/cleared/hidden)
--   - Dynamic 10-step expanding lap table:
--       0 laps  -> minimal height (clock + 3 buttons only)
--       1..10   -> grows 1 row per lap downward
--       11+     -> capped at 10 visible rows (fixed 10-row pool),
--                  newest on top, plain mouse wheel scrolls history
--   - 256-color (16x16) RGB text color picker (lazy-built reusable pool)
--   - Background opacity (0% transparent / 25% / 50% / 75% / 90%):
--       Pattern 1: 0% hides only BG & border; clock, 3 buttons & laps stay visible
--       Optional Hover-Chrome-Only mode (clean mode) via right-click menu
--   - Ctrl + MouseWheel resizing (50%..200%, 5% step) + position lock
--   - Hotbar actions: 5770 (Toggle), 5771 (Start/Stop), 5772 (Record Lap)
--   - Full 7-theme auto-sync & bilingual JP/EN support
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.LapTimer = Artemis.LapTimer or {}

local LT = Artemis.LapTimer
ArtemisLapTimer = LT -- 1-dot global alias

LT.WindowName       = "ArtemisLapTimerWindow"
LT.ColorWinName     = "ArtemisLapTimerColorPicker"
LT.TICK_NAME        = "LapTimerFrameTick"

LT.ACTION_TOGGLE     = 5770
LT.ACTION_START_STOP = 5771
LT.ACTION_LAP        = 5772

LT.ICON_TOGGLE       = 890091
LT.ICON_START_STOP   = 890092
LT.ICON_LAP          = 890093

LT.BASE_W           = 310
LT.BASE_H_EMPTY     = 116
LT.LAP_HDR_H        = 22
LT.LAP_ROW_H        = 20
LT.LAP_BOTTOM_PAD   = 8
LT.MAX_VISIBLE_LAPS = 10
LT.MAX_LAPS         = 200

LT.MIN_SCALE_PCT    = 50
LT.MAX_SCALE_PCT    = 200
LT.SCALE_STEP       = 5
LT.SCALE_PRESETS    = { 60, 80, 100, 125, 150, 200 }
LT.OPACITY_CHOICES  = { 0, 25, 50, 75, 90 }

-- Persistent DataStore keys (character-scoped)
LT.VISIBLE_KEY      = "ArtemisLapTimer_Visible"
LT.SCALE_KEY        = "ArtemisLapTimer_ScalePct"
LT.OPACITY_KEY      = "ArtemisLapTimer_BgOpacityPct"
LT.HOVER_CHROME_KEY = "ArtemisLapTimer_HoverChromeOnly"
LT.POS_LOCK_KEY     = "ArtemisLapTimer_PosLocked"
LT.COLOR_IDX_KEY    = "ArtemisLapTimer_ColorIdx"

-- Runtime state (zero allocation on tick)
LT.Running          = false
LT.TickActive       = false
LT.ElapsedSec       = 0.0
LT.LastLapTotalSec  = 0.0
LT.NextLapNum       = 1
LT.Laps             = {}
LT.ScrollOffset     = 0
LT.RenderAccum      = 0.0
LT.LastMainStr      = nil
LT.LastMsStr        = nil
LT.IsMouseOver      = false
LT.CustomSprites    = {}
LT.ColorSwatches    = {}
LT.ColorPickerBuilt = false
LT.HoveredColorIdx  = nil

local function W(str)
	if Artemis and Artemis.W then
		return Artemis.W(str)
	end
	return StringToWString and StringToWString(tostring(str or "")) or L""
end

local function IsEn()
	return (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
end

local function Clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

local function IsCursorInsideWindow(win)
	if not DoesWindowNameExist(win) or not SystemData or not SystemData.MousePosition then
		return false
	end
	local mx = tonumber(SystemData.MousePosition.x) or -1
	local my = tonumber(SystemData.MousePosition.y) or -1
	local sx, sy = WindowGetScreenPosition(win)
	local rw, rh = WindowGetDimensions(win)
	local sc = tonumber(WindowGetScale(win)) or 1.0
	if not sx or not sy or not rw or not rh then return false end
	return (mx >= sx and mx <= (sx + rw * sc) and my >= sy and my <= (sy + rh * sc))
end

----------------------------------------------------------------
-- 1. 256-Color Palette (0..255): 16 Curated + 216 RGB Cube + 24 Gray
----------------------------------------------------------------
LT.PALETTE_256 = {}
do
	local curated = {
		[0]  = { r = 0,   g = 162, b = 255 }, -- Sky Blue (Default #00A2FF)
		[1]  = { r = 255, g = 255, b = 255 }, -- Pure White
		[2]  = { r = 56,  g = 232, b = 255 }, -- Bright Cyan
		[3]  = { r = 46,  g = 224, b = 136 }, -- Emerald
		[4]  = { r = 164, g = 244, b = 66  }, -- Lime
		[5]  = { r = 255, g = 236, b = 68  }, -- Yellow
		[6]  = { r = 255, g = 198, b = 56  }, -- Gold
		[7]  = { r = 255, g = 138, b = 44  }, -- Orange
		[8]  = { r = 255, g = 76,  b = 76  }, -- Crimson Red
		[9]  = { r = 255, g = 118, b = 168 }, -- Coral Pink
		[10] = { r = 240, g = 88,  b = 255 }, -- Magenta
		[11] = { r = 168, g = 112, b = 255 }, -- Violet
		[12] = { r = 204, g = 176, b = 255 }, -- Lavender
		[13] = { r = 204, g = 214, b = 228 }, -- Silver
		[14] = { r = 136, g = 148, b = 166 }, -- Slate Gray
		[15] = { r = 28,  g = 34,  b = 44  }, -- Obsidian
	}
	for i = 0, 15 do
		LT.PALETTE_256[i] = curated[i]
	end
	local levels = { 0, 51, 102, 153, 204, 255 }
	local idx = 16
	for ri = 1, 6 do
		for gi = 1, 6 do
			for bi = 1, 6 do
				LT.PALETTE_256[idx] = { r = levels[ri], g = levels[gi], b = levels[bi] }
				idx = idx + 1
			end
		end
	end
	for gi = 0, 23 do
		local v = math.min(255, 8 + gi * 10)
		LT.PALETTE_256[232 + gi] = { r = v, g = v, b = v }
	end
end

function LT.GetColorRGB(colorIdx)
	local idx = Clamp(math.floor(tonumber(colorIdx) or 0), 0, 255)
	return LT.PALETTE_256[idx] or LT.PALETTE_256[0]
end

----------------------------------------------------------------
-- 2. Persistence Helpers
----------------------------------------------------------------
function LT.LoadBool(key, def)
	if Artemis and Artemis.DataStore and Artemis.DataStore.LoadBoolean then
		return Artemis.DataStore.LoadBoolean(key, def)
	end
	return def
end

function LT.SaveBool(key, val)
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveBoolean then
		Artemis.DataStore.SaveBoolean(key, val == true)
	end
end

function LT.LoadNum(key, def)
	if Artemis and Artemis.DataStore and Artemis.DataStore.LoadNumber then
		return tonumber(Artemis.DataStore.LoadNumber(key, def)) or def
	end
	return def
end

function LT.SaveNum(key, val)
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
		Artemis.DataStore.SaveNumber(key, tonumber(val) or 0)
	end
end

function LT.GetSavedScalePct()
	local pct = math.floor(LT.LoadNum(LT.SCALE_KEY, 100) + 0.5)
	return Clamp(pct, LT.MIN_SCALE_PCT, LT.MAX_SCALE_PCT)
end

function LT.GetSavedOpacityPct()
	local op = math.floor(LT.LoadNum(LT.OPACITY_KEY, 90) + 0.5)
	return Clamp(op, 0, 100)
end

function LT.GetSavedColorIdx()
	local idx = math.floor(LT.LoadNum(LT.COLOR_IDX_KEY, 0) + 0.5)
	return Clamp(idx, 0, 255)
end

function LT.IsPosLocked()
	return LT.LoadBool(LT.POS_LOCK_KEY, false) == true
end

function LT.IsHoverChromeOnly()
	return LT.LoadBool(LT.HOVER_CHROME_KEY, false) == true
end

----------------------------------------------------------------
-- 3. Formatting & Zero-Idle Timing Engine
----------------------------------------------------------------
local function FormatClockParts(sec)
	local totalMs = math.floor(math.max(0.0, tonumber(sec) or 0.0) * 1000.0 + 0.5)
	local ms      = totalMs % 1000
	local totalS  = math.floor(totalMs / 1000)
	local s       = totalS % 60
	local m       = math.floor(totalS / 60) % 60
	local h       = math.floor(totalS / 3600)
	return string.format("%02d:%02d:%02d", h, m, s), string.format(".%03d", ms)
end

local function FormatFullTime(sec)
	local a, b = FormatClockParts(sec)
	return a .. b
end

function LT.SetTickEnabled(wantActive)
	if not (Artemis and Artemis.Scheduler) then return end
	if wantActive then
		if not LT.TickActive then
			LT.TickActive = true
			Artemis.Scheduler.Register(LT.TICK_NAME, "frame", LT.OnFrameTick)
		end
	else
		if LT.TickActive then
			LT.TickActive = false
			Artemis.Scheduler.Unregister(LT.TICK_NAME)
		end
	end
end

function LT.UpdateClockDisplay(force)
	local win = LT.WindowName
	if not DoesWindowNameExist(win) then return end
	local mainStr, msStr = FormatClockParts(LT.ElapsedSec)
	if force or mainStr ~= LT.LastMainStr then
		LT.LastMainStr = mainStr
		local mainW = W(mainStr)
		if DoesWindowNameExist(win .. "TimeMainShadow") then
			LabelSetText(win .. "TimeMainShadow", mainW)
		end
		if DoesWindowNameExist(win .. "TimeMain") then
			LabelSetText(win .. "TimeMain", mainW)
		end
	end
	if force or msStr ~= LT.LastMsStr then
		LT.LastMsStr = msStr
		local msW = W(msStr)
		if DoesWindowNameExist(win .. "TimeMsShadow") then
			LabelSetText(win .. "TimeMsShadow", msW)
		end
		if DoesWindowNameExist(win .. "TimeMs") then
			LabelSetText(win .. "TimeMs", msW)
		end
	end
end

function LT.OnFrameTick(dt)
	if not LT.Running then
		LT.SetTickEnabled(false)
		return
	end
	local step = tonumber(dt) or 0.0
	if step < 0.0 then step = 0.0 end
	if step > 0.5 then step = 0.5 end
	LT.ElapsedSec = LT.ElapsedSec + step
	LT.RenderAccum = LT.RenderAccum + step
	if LT.RenderAccum >= 0.033 then
		LT.RenderAccum = 0.0
		LT.UpdateClockDisplay(false)
	end
end

----------------------------------------------------------------
-- 4. Visual Styling: 256-Color Digits, Opacity, Scale, 10-Row Lap Pool
----------------------------------------------------------------
function LT.ApplyTimerColor(forceRebuild)
	local win = LT.WindowName
	if not DoesWindowNameExist(win) then return end
	local UI = Artemis.UI
	local col = LT.GetColorRGB(LT.GetSavedColorIdx())
	local lum = col.r * 0.299 + col.g * 0.587 + col.b * 0.114
	local shR, shG, shB, shA
	if lum < 45 then
		shR, shG, shB, shA = 235, 242, 255, 0.72
	else
		shR, shG, shB, shA = 0, 0, 0, 0.78
	end

	for _, sfx in ipairs({ "TimeMainShadow", "TimeMsShadow" }) do
		local n = win .. sfx
		if DoesWindowNameExist(n) then
			if UI and UI.ForceLabelColor then
				UI.ForceLabelColor(n, shR, shG, shB, forceRebuild == true)
			else
				LabelSetTextColor(n, shR, shG, shB)
			end
			WindowSetAlpha(n, shA)
		end
	end
	for _, sfx in ipairs({ "TimeMain", "TimeMs" }) do
		local n = win .. sfx
		if DoesWindowNameExist(n) then
			if UI and UI.ForceLabelColor then
				UI.ForceLabelColor(n, col.r, col.g, col.b, forceRebuild == true)
			else
				LabelSetTextColor(n, col.r, col.g, col.b)
			end
			WindowSetAlpha(n, 1.0)
		end
	end
	if DoesWindowNameExist(win .. "BtnColorSwatch") then
		WindowSetTintColor(win .. "BtnColorSwatch", col.r, col.g, col.b)
		WindowSetAlpha(win .. "BtnColorSwatch", 1.0)
	end
end

function LT.ApplyChromeAndOpacity()
	local win = LT.WindowName
	if not DoesWindowNameExist(win) then return end
	local opPct      = LT.GetSavedOpacityPct()
	local alpha      = Clamp(opPct / 100.0, 0.0, 1.0)
	local hoverOnly  = LT.IsHoverChromeOnly()
	local isLocked   = LT.IsPosLocked()
	local showChrome = (not hoverOnly) or LT.IsMouseOver

	if DoesWindowNameExist(win .. "BG") then
		WindowSetShowing(win .. "BG", alpha > 0.01)
		WindowSetAlpha(win .. "BG", alpha)
	end
	if DoesWindowNameExist(win .. "BGStripe") then
		WindowSetShowing(win .. "BGStripe", false)
	end
	if DoesWindowNameExist(win .. "Border") then
		WindowSetShowing(win .. "Border", alpha > 0.05)
	end
	if DoesWindowNameExist(win .. "Accent") then
		WindowSetShowing(win .. "Accent", alpha > 0.05 and showChrome)
	end

	-- Pattern 1: 0% transparent hides ONLY BG & border; header & 3 buttons stay visible unless Hover-Chrome-Only is ON
	for _, sfx in ipairs({ "HeaderIcon", "Title", "BtnColor", "BtnOpacity", "BtnLock", "BtnClose", "BtnStartStop", "BtnLap", "BtnClear" }) do
		if DoesWindowNameExist(win .. sfx) then
			WindowSetShowing(win .. sfx, showChrome)
		end
	end
	if DoesWindowNameExist(win .. "BtnLockIcon") then
		DynamicImageSetTexture(win .. "BtnLockIcon", isLocked and "ui_icon_pos_locked" or "ui_icon_pos_unlocked", 0, 0)
	end
	WindowSetMovable(win, not isLocked)
	if Artemis.UI and Artemis.UI.Windows and Artemis.UI.Windows[win] then
		Artemis.UI.Windows[win].movable = not isLocked
	end

	-- Keep lap row zebra stripes subtle when BG is visible, completely transparent at 0%
	local visRows = math.min(#LT.Laps, LT.MAX_VISIBLE_LAPS)
	for i = 1, LT.MAX_VISIBLE_LAPS do
		local bgName = win .. "LapRowBg" .. i
		if DoesWindowNameExist(bgName) then
			local showBg = (i <= visRows) and (alpha > 0.05) and ((i % 2) == 1)
			WindowSetShowing(bgName, showBg)
			if showBg then
				WindowSetAlpha(bgName, math.min(0.28, alpha * 0.30))
			end
		end
	end
end

function LT.ApplyScale(scalePct)
	local win = LT.WindowName
	if not DoesWindowNameExist(win) then return end
	local pct = Clamp(math.floor((tonumber(scalePct) or LT.GetSavedScalePct()) + 0.5), LT.MIN_SCALE_PCT, LT.MAX_SCALE_PCT)
	LT.SaveNum(LT.SCALE_KEY, pct)

	local baseScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local effScale  = baseScale * (pct / 100.0)
	if Artemis.UI and Artemis.UI.SetWindowScale then
		Artemis.UI.SetWindowScale(win, effScale, true)
	else
		WindowSetScale(win, effScale)
	end
	for spName, _ in pairs(LT.CustomSprites) do
		if DoesWindowNameExist(spName) then
			WindowSetScale(spName, effScale)
		end
	end
end

function LT.UpdateButtonStates()
	local win = LT.WindowName
	local UI  = Artemis.UI
	if not UI or not DoesWindowNameExist(win) then return end

	if LT.Running then
		UI.SetButtonStyle(win .. "BtnStartStop", "danger", "ストップ")
	else
		UI.SetButtonStyle(win .. "BtnStartStop", "primary", "スタート")
	end
	UI.SetButtonStyle(win .. "BtnLap", LT.Running and "success" or "default", "ラップ")
	if UI.SetButtonDisabled then
		UI.SetButtonDisabled(win .. "BtnLap", not LT.Running)
	end
	UI.SetButtonStyle(win .. "BtnClear", "default", "クリア")
end

function LT.RefreshLapTable()
	local win = LT.WindowName
	local UI  = Artemis.UI
	if not UI or not DoesWindowNameExist(win) then return end

	local theme   = (Artemis.Config and Artemis.Config.Theme) or {}
	local isLight = (theme.IsLightTheme == true)
	local opPct   = LT.GetSavedOpacityPct()
	local transparentMode = (opPct <= 5)

	local total   = #LT.Laps
	local visRows = math.min(total, LT.MAX_VISIBLE_LAPS)
	local maxOff  = math.max(0, total - LT.MAX_VISIBLE_LAPS)
	LT.ScrollOffset = Clamp(LT.ScrollOffset, 0, maxOff)

	local newH = (visRows == 0)
		and LT.BASE_H_EMPTY
		or  (LT.BASE_H_EMPTY + LT.LAP_HDR_H + visRows * LT.LAP_ROW_H + LT.LAP_BOTTOM_PAD)

	WindowSetDimensions(win, LT.BASE_W, newH)
	if UI.Windows and UI.Windows[win] then
		UI.Windows[win].width  = LT.BASE_W
		UI.Windows[win].height = newH
	end

	local showTable = (visRows > 0)
	for _, sfx in ipairs({ "LapDiv", "LapHdrCol1", "LapHdrCol2", "LapHdrCol3" }) do
		if DoesWindowNameExist(win .. sfx) then
			WindowSetShowing(win .. sfx, showTable)
		end
	end

	if showTable then
		local hdrCol = transparentMode
			and { r = 216, g = 232, b = 252 }
			or  (theme.TextSecondary or (isLight and { r = 92, g = 74, b = 48 } or { r = 152, g = 172, b = 200 }))
		local idxCol = transparentMode
			and { r = 136, g = 214, b = 255 }
			or  (theme.WindowAccent or { r = 72, g = 188, b = 255 })
		local valCol = transparentMode
			and { r = 244, g = 248, b = 255 }
			or  (theme.TextPrimary or (isLight and { r = 36, g = 24, b = 12 } or { r = 236, g = 242, b = 252 }))
		local totCol = transparentMode
			and { r = 204, g = 220, b = 242 }
			or  (theme.TextSecondary or (isLight and { r = 72, g = 58, b = 38 } or { r = 186, g = 202, b = 224 }))

		local col1Hdr = "ラップ"
		if total > LT.MAX_VISIBLE_LAPS then
			local firstIdx = LT.ScrollOffset + 1
			local lastIdx  = math.min(total, LT.ScrollOffset + LT.MAX_VISIBLE_LAPS)
			col1Hdr = string.format("ラップ (%d-%d/%d)", firstIdx, lastIdx, total)
		end
		UI.SetText(win .. "LapHdrCol1", col1Hdr, hdrCol)
		UI.SetText(win .. "LapHdrCol2", "ラップ時間", hdrCol)
		UI.SetText(win .. "LapHdrCol3", "合計時間", hdrCol)

		for row = 1, LT.MAX_VISIBLE_LAPS do
			local showRow = (row <= visRows)
			local lapIdx  = total - LT.ScrollOffset - (row - 1)
			local rec     = showRow and LT.Laps[lapIdx] or nil
			for _, sfx in ipairs({ "LapRowIdx", "LapRowSplit", "LapRowTotal" }) do
				local el = win .. sfx .. row
				if DoesWindowNameExist(el) then
					WindowSetShowing(el, showRow)
				end
			end
			if showRow and rec then
				local isNewest = (lapIdx == total)
				local rIdxCol  = isNewest and { r = 255, g = 214, b = 88 } or idxCol
				UI.SetText(win .. "LapRowIdx"   .. row, "#" .. tostring(rec.num), rIdxCol)
				UI.SetText(win .. "LapRowSplit" .. row, FormatFullTime(rec.splitSec), valCol)
				UI.SetText(win .. "LapRowTotal" .. row, FormatFullTime(rec.totalSec), totCol)
			end
		end
	else
		for row = 1, LT.MAX_VISIBLE_LAPS do
			for _, sfx in ipairs({ "LapRowBg", "LapRowIdx", "LapRowSplit", "LapRowTotal" }) do
				local el = win .. sfx .. row
				if DoesWindowNameExist(el) then
					WindowSetShowing(el, false)
				end
			end
		end
	end

	LT.ApplyChromeAndOpacity()
	LT.ApplyScale(LT.GetSavedScalePct())
end

----------------------------------------------------------------
-- 5. Header Icon Button Helper
----------------------------------------------------------------
local function CreateHeaderMiniBtn(parent, btnName, x, y, iconTex, clickFn, rClickFn, tipJp, tipEn)
	local UI = Artemis.UI
	if not UI then return end
	if not DoesWindowNameExist(btnName) then
		CreateWindowFromTemplate(btnName, "ArtemisHeaderIconButtonTemplate", parent)
	end
	WindowSetDimensions(btnName, 20, 18)
	WindowClearAnchors(btnName)
	WindowAddAnchor(btnName, "topleft", parent, "topleft", x, y)
	if DoesWindowNameExist(btnName .. "Icon") then
		if iconTex and iconTex ~= "" then
			DynamicImageSetTextureDimensions(btnName .. "Icon", 64, 64)
			DynamicImageSetTextureScale(btnName .. "Icon", 1.0)
			DynamicImageSetTexture(btnName .. "Icon", iconTex, 0, 0)
			WindowSetDimensions(btnName .. "Icon", 14, 14)
			WindowClearAnchors(btnName .. "Icon")
			WindowAddAnchor(btnName .. "Icon", "center", btnName, "center", 0, 0)
			WindowSetShowing(btnName .. "Icon", true)
		else
			WindowSetShowing(btnName .. "Icon", false)
		end
	end
	if UI.Buttons then
		UI.Buttons[btnName] = {
			name            = btnName,
			parentWindow    = parent,
			rootWindow      = parent,
			isIconButton    = true,
			hasCustomBg     = false,
			hasCustomBorder = false,
			noStripe        = true,
			style           = "default",
			onClick         = clickFn,
			onRClick        = rClickFn or function() LT.OpenContextMenu() end,
			onHover         = function()
				if parent == LT.WindowName then
					LT.IsMouseOver = true
				end
				if Tooltips and Tooltips.CreateTextOnlyTooltip then
					Tooltips.CreateTextOnlyTooltip(btnName, W(IsEn() and tipEn or tipJp))
					Tooltips.Finalize()
					Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
				end
			end,
			onHoverEnd      = function()
				if parent == LT.WindowName and not IsCursorInsideWindow(LT.WindowName) then
					LT.IsMouseOver = false
					if LT.IsHoverChromeOnly() then
						LT.ApplyChromeAndOpacity()
					end
				end
			end,
		}
	end
end

----------------------------------------------------------------
-- 6. Build Main Stopwatch Window (Fixed 10-Row Pool)
----------------------------------------------------------------
function LT.BuildWindow()
	local UI = Artemis.UI
	if not UI then return end
	local win = LT.WindowName
	if DoesWindowNameExist(win) then
		DestroyWindow(win)
	end
	LT.CustomSprites = {}
	LT.LastMainStr   = nil
	LT.LastMsStr     = nil

	local isVis    = LT.LoadBool(LT.VISIBLE_KEY, false)
	local isLocked = LT.IsPosLocked()

	UI.CreateWindow({
		name           = win,
		width          = LT.BASE_W,
		height         = LT.BASE_H_EMPTY,
		point          = "topleft",
		x              = 360,
		y              = 180,
		visible        = isVis,
		movable        = not isLocked,
		savePos        = true,
		noStripe       = true,
		accent         = { r = 0, g = 162, b = 255, a = 1.0 },
		isScaleLocked  = function() return LT.IsPosLocked() end,
		onCtrlWheel    = function(_, delta) LT.OnCtrlWheel(delta) end,
		onMouseWheel   = function(_, _, _, delta) LT.OnPlainWheel(delta) end,
		onRClick       = function() LT.OpenContextMenu() end,
		onMouseOver    = function()
			LT.IsMouseOver = true
			if LT.IsHoverChromeOnly() then
				LT.ApplyChromeAndOpacity()
			end
		end,
		onMouseOverEnd = function()
			if IsCursorInsideWindow(win) then
				return
			end
			LT.IsMouseOver = false
			if LT.IsHoverChromeOnly() then
				LT.ApplyChromeAndOpacity()
			end
		end,
	})

	if SnapUtils and SnapUtils.SnappableWindows then
		SnapUtils.SnappableWindows[win] = true
	end

	-- Header Icon & Title
	if not DoesWindowNameExist(win .. "HeaderIcon") then
		CreateWindowFromTemplate(win .. "HeaderIcon", "ArtemisSmoothSpriteTemplate", win)
	end
	WindowSetDimensions(win .. "HeaderIcon", 15, 15)
	WindowClearAnchors(win .. "HeaderIcon")
	WindowAddAnchor(win .. "HeaderIcon", "topleft", win, "topleft", 7, 5)
	DynamicImageSetTextureDimensions(win .. "HeaderIcon", 64, 64)
	DynamicImageSetTextureScale(win .. "HeaderIcon", 1.0)
	DynamicImageSetTexture(win .. "HeaderIcon", "ui_icon_cb_clock", 0, 0)
	LT.CustomSprites[win .. "HeaderIcon"] = true

	UI.CreateLabel(win, win .. "Title", {
		text      = "LAP TIMER",
		x         = 26,
		y         = 5,
		width     = 176,
		height    = 18,
		fontScale = 0.72,
		wordWrap  = false,
		color     = { r = 136, g = 212, b = 255 },
	})

	-- Header Mini Buttons: Color Swatch, Opacity, Position Lock, Close
	CreateHeaderMiniBtn(win, win .. "BtnColor", 214, 4, nil,
		function() LT.ToggleColorPicker() end,
		function() LT.OpenContextMenu() end,
		"文字カラー選択 (256色パレット) | 右クリック: メニュー",
		"Text Color (256-Color Palette) | Right-Click: Menu")
	if not DoesWindowNameExist(win .. "BtnColorSwatch") then
		CreateWindowFromTemplate(win .. "BtnColorSwatch", "ArtemisSolidRectTemplate", win .. "BtnColor")
		WindowSetHandleInput(win .. "BtnColorSwatch", false)
		WindowSetDimensions(win .. "BtnColorSwatch", 12, 10)
		WindowClearAnchors(win .. "BtnColorSwatch")
		WindowAddAnchor(win .. "BtnColorSwatch", "center", win .. "BtnColor", "center", 0, 0)
	end

	CreateHeaderMiniBtn(win, win .. "BtnOpacity", 238, 4, "ui_icon_sysmon_frame",
		function() LT.CycleOpacity() end,
		function() LT.OpenContextMenu() end,
		"左クリック: 背景透明度切替 (90→75→50→25→0%) | 右クリック: メニュー",
		"Left: Cycle BG Opacity (90-0%) | Right: Menu")

	CreateHeaderMiniBtn(win, win .. "BtnLock", 262, 4, "ui_icon_pos_unlocked",
		function() LT.TogglePosLock() end,
		function() LT.OpenContextMenu() end,
		"位置・リサイズ固定ロック ON / OFF",
		"Lock / Unlock Position & Resize")

	CreateHeaderMiniBtn(win, win .. "BtnClose", 286, 4, "ui_icon_sysmon_close",
		function() LT.SetVisible(false) end,
		function() LT.OpenContextMenu() end,
		"ラップタイマーを閉じる",
		"Close Lap Timer")

	-- Digital Time Display (Shadow created strictly BEFORE Foreground for Z-order)
	UI.CreateLabel(win, win .. "TimeMainShadow", {
		text      = "00:00:00",
		x         = 11,
		y         = 31,
		width     = 206,
		height    = 42,
		align     = "right",
		font      = "UO_Chat_ArialUni_18pt_Clean",
		fontScale = 1.62,
		wordWrap  = false,
		color     = { r = 0, g = 0, b = 0 },
	})
	UI.CreateLabel(win, win .. "TimeMain", {
		text      = "00:00:00",
		x         = 10,
		y         = 30,
		width     = 206,
		height    = 42,
		align     = "right",
		font      = "UO_Chat_ArialUni_18pt_Clean",
		fontScale = 1.62,
		wordWrap  = false,
		color     = { r = 0, g = 162, b = 255 },
	})
	UI.CreateLabel(win, win .. "TimeMsShadow", {
		text      = ".000",
		x         = 218,
		y         = 45,
		width     = 82,
		height    = 28,
		align     = "left",
		font      = "UO_Chat_ArialUni_18pt_Clean",
		fontScale = 0.98,
		wordWrap  = false,
		color     = { r = 0, g = 0, b = 0 },
	})
	UI.CreateLabel(win, win .. "TimeMs", {
		text      = ".000",
		x         = 217,
		y         = 44,
		width     = 82,
		height    = 28,
		align     = "left",
		font      = "UO_Chat_ArialUni_18pt_Clean",
		fontScale = 0.98,
		wordWrap  = false,
		color     = { r = 0, g = 162, b = 255 },
	})

	-- 3 Equal-Width Control Buttons
	local function OnCtrlBtnHoverEnd()
		if not IsCursorInsideWindow(win) then
			LT.IsMouseOver = false
			if LT.IsHoverChromeOnly() then
				LT.ApplyChromeAndOpacity()
			end
		end
	end
	UI.CreateButton(win, win .. "BtnStartStop", {
		text       = "スタート",
		x          = 8,
		y          = 80,
		width      = 94,
		height     = 26,
		style      = "primary",
		noStripe   = true,
		tooltip    = "タイマーの計測を開始 / 一時停止します（ホットバー Action 5771 対応）",
		onClick    = function() LT.ToggleStartStop() end,
		onRClick   = function() LT.OpenContextMenu() end,
		onHoverEnd = OnCtrlBtnHoverEnd,
	})
	UI.CreateButton(win, win .. "BtnLap", {
		text       = "ラップ",
		x          = 108,
		y          = 80,
		width      = 94,
		height     = 26,
		style      = "default",
		noStripe   = true,
		tooltip    = "現在の区間タイムと累計タイムをラップ一覧に記録します（ホットバー Action 5772 対応）",
		onClick    = function() LT.RecordLap() end,
		onRClick   = function() LT.OpenContextMenu() end,
		onHoverEnd = OnCtrlBtnHoverEnd,
	})
	UI.CreateButton(win, win .. "BtnClear", {
		text       = "クリア",
		x          = 208,
		y          = 80,
		width      = 94,
		height     = 26,
		style      = "default",
		noStripe   = true,
		tooltip    = "計測時間とラップ記録をすべてリセットし、ウィンドウを最小高さに戻します",
		onClick    = function() LT.Clear() end,
		onRClick   = function() LT.OpenContextMenu() end,
		onHoverEnd = OnCtrlBtnHoverEnd,
	})

	-- Lap Table Header + Fixed 10-Row Pool (created once, toggled via WindowSetShowing)
	UI.CreateDivider(win, win .. "LapDiv", {
		x     = 8,
		y     = 114,
		width = LT.BASE_W - 16,
	})
	UI.CreateLabel(win, win .. "LapHdrCol1", {
		text      = "ラップ",
		x         = 10,
		y         = 118,
		width     = 86,
		height    = 16,
		fontScale = 0.66,
		wordWrap  = false,
		color     = { r = 152, g = 172, b = 200 },
	})
	UI.CreateLabel(win, win .. "LapHdrCol2", {
		text      = "ラップ時間",
		x         = 98,
		y         = 118,
		width     = 98,
		height    = 16,
		align     = "right",
		fontScale = 0.66,
		wordWrap  = false,
		color     = { r = 152, g = 172, b = 200 },
	})
	UI.CreateLabel(win, win .. "LapHdrCol3", {
		text      = "合計時間",
		x         = 200,
		y         = 118,
		width     = 100,
		height    = 16,
		align     = "right",
		fontScale = 0.66,
		wordWrap  = false,
		color     = { r = 152, g = 172, b = 200 },
	})

	for row = 1, LT.MAX_VISIBLE_LAPS do
		local ry = LT.BASE_H_EMPTY + LT.LAP_HDR_H + (row - 1) * LT.LAP_ROW_H
		local bgName = win .. "LapRowBg" .. row
		if not DoesWindowNameExist(bgName) then
			CreateWindowFromTemplate(bgName, "ArtemisSolidRectTemplate", win)
			WindowSetHandleInput(bgName, false)
			WindowSetDimensions(bgName, LT.BASE_W - 16, LT.LAP_ROW_H - 1)
			WindowClearAnchors(bgName)
			WindowAddAnchor(bgName, "topleft", win, "topleft", 8, ry)
			WindowSetTintColor(bgName, 36, 48, 68)
			WindowSetAlpha(bgName, 0.22)
			WindowSetShowing(bgName, false)
		end
		UI.CreateLabel(win, win .. "LapRowIdx" .. row, {
			text      = "",
			x         = 10,
			y         = ry + 2,
			width     = 56,
			height    = 16,
			fontScale = 0.70,
			wordWrap  = false,
			color     = { r = 72, g = 188, b = 255 },
		})
		UI.CreateLabel(win, win .. "LapRowSplit" .. row, {
			text      = "",
			x         = 68,
			y         = ry + 2,
			width     = 114,
			height    = 16,
			align     = "right",
			fontScale = 0.70,
			wordWrap  = false,
			color     = { r = 236, g = 242, b = 252 },
		})
		UI.CreateLabel(win, win .. "LapRowTotal" .. row, {
			text      = "",
			x         = 186,
			y         = ry + 2,
			width     = 114,
			height    = 16,
			align     = "right",
			fontScale = 0.70,
			wordWrap  = false,
			color     = { r = 186, g = 202, b = 224 },
		})
	end

	LT.UpdateClockDisplay(true)
	LT.UpdateButtonStates()
	LT.ApplyTimerColor(true)
	LT.RefreshLapTable()
end

----------------------------------------------------------------
-- 7. 256-Color Picker Sub-Window (Lazy-Built Fixed 256 Swatch Pool)
----------------------------------------------------------------
function LT.UpdateColorPickerPreview(colorIdx)
	local cwin = LT.ColorWinName
	if not DoesWindowNameExist(cwin) then return end
	local idx = Clamp(math.floor(tonumber(colorIdx) or LT.GetSavedColorIdx()), 0, 255)
	local col = LT.GetColorRGB(idx)
	if DoesWindowNameExist(cwin .. "PreviewSwatch") then
		WindowSetTintColor(cwin .. "PreviewSwatch", col.r, col.g, col.b)
		WindowSetAlpha(cwin .. "PreviewSwatch", 1.0)
	end
	if Artemis.UI and DoesWindowNameExist(cwin .. "PreviewInfo") then
		local txt = string.format("#%02X%02X%02X  RGB(%d, %d, %d)  [#%d]", col.r, col.g, col.b, col.r, col.g, col.b, idx)
		Artemis.UI.SetText(cwin .. "PreviewInfo", txt, { r = 236, g = 242, b = 252 })
	end
end

function LT.RefreshColorPickerSelection()
	local cwin = LT.ColorWinName
	if not DoesWindowNameExist(cwin) then return end
	local selIdx = LT.GetSavedColorIdx()
	for idx = 0, 255 do
		local sw = cwin .. "Sw" .. idx
		if DoesWindowNameExist(sw .. "Border") then
			if idx == selIdx then
				WindowSetTintColor(sw .. "Border", 255, 255, 255)
				WindowSetAlpha(sw .. "Border", 1.0)
			else
				WindowSetTintColor(sw .. "Border", 18, 22, 30)
				WindowSetAlpha(sw .. "Border", 0.90)
			end
		end
	end
	LT.UpdateColorPickerPreview(selIdx)
end

function LT.BuildColorPickerWindow()
	local UI = Artemis.UI
	if not UI then return end
	local cwin = LT.ColorWinName
	if DoesWindowNameExist(cwin) then
		LT.ColorPickerBuilt = true
		return
	end

	local cw, ch = 312, 368
	UI.CreateWindow({
		name      = cwin,
		width     = cw,
		height    = ch,
		point     = "center",
		x         = 0,
		y         = 0,
		visible   = false,
		movable   = true,
		savePos   = true,
		noStripe  = true,
		accent    = { r = 0, g = 162, b = 255, a = 1.0 },
	})

	UI.CreateLabel(cwin, cwin .. "Title", {
		text      = "文字カラー選択 (256色)",
		x         = 12,
		y         = 7,
		width     = 250,
		height    = 18,
		fontScale = 0.78,
		wordWrap  = false,
		color     = { r = 236, g = 244, b = 255 },
	})

	CreateHeaderMiniBtn(cwin, cwin .. "BtnClose", cw - 26, 6, "ui_icon_sysmon_close",
		function()
			if DoesWindowNameExist(cwin) then
				WindowSetShowing(cwin, false)
			end
		end,
		nil,
		"カラーピッカーを閉じる",
		"Close Color Picker")

	-- 16x16 Swatch Pool (256 ultra-light ArtemisSlimButtonTemplate nodes)
	local startX, startY = 12, 32
	local swSize, swGap  = 17, 1
	local selIdx = LT.GetSavedColorIdx()

	for idx = 0, 255 do
		local row = math.floor(idx / 16)
		local col = idx % 16
		local c   = LT.GetColorRGB(idx)
		local sw  = cwin .. "Sw" .. idx
		CreateWindowFromTemplate(sw, "ArtemisSlimButtonTemplate", cwin)
		WindowSetDimensions(sw, swSize, swSize)
		WindowClearAnchors(sw)
		WindowAddAnchor(sw, "topleft", cwin, "topleft", startX + col * (swSize + swGap), startY + row * (swSize + swGap))
		if DoesWindowNameExist(sw .. "Label") then
			WindowSetShowing(sw .. "Label", false)
		end
		if DoesWindowNameExist(sw .. "BG") then
			WindowSetTintColor(sw .. "BG", c.r, c.g, c.b)
			WindowSetAlpha(sw .. "BG", 1.0)
		end
		if DoesWindowNameExist(sw .. "Border") then
			if idx == selIdx then
				WindowSetTintColor(sw .. "Border", 255, 255, 255)
				WindowSetAlpha(sw .. "Border", 1.0)
			else
				WindowSetTintColor(sw .. "Border", 18, 22, 30)
				WindowSetAlpha(sw .. "Border", 0.90)
			end
		end

		local capturedIdx = idx
		local capturedCol = c
		if UI.Buttons then
			UI.Buttons[sw] = {
				name            = sw,
				parentWindow    = cwin,
				rootWindow      = cwin,
				isIconButton    = true,
				hasCustomBg     = true,
				hasCustomBorder = true,
				noStripe        = true,
				bg              = { r = capturedCol.r, g = capturedCol.g, b = capturedCol.b, a = 1.0 },
				border          = { r = 18, g = 22, b = 30, a = 0.90 },
				hoverBg         = { r = capturedCol.r, g = capturedCol.g, b = capturedCol.b, a = 1.0 },
				hoverBorder     = { r = 255, g = 255, b = 255, a = 1.0 },
				onClick         = function()
					LT.SetTimerColorIndex(capturedIdx)
					if DoesWindowNameExist(cwin) then
						WindowSetShowing(cwin, false)
					end
				end,
				onHover         = function()
					LT.HoveredColorIdx = capturedIdx
					LT.UpdateColorPickerPreview(capturedIdx)
				end,
			}
		end
		LT.ColorSwatches[idx] = sw
	end

	-- Bottom Live Preview Bar
	local py = startY + 16 * (swSize + swGap) + 8
	if not DoesWindowNameExist(cwin .. "PreviewBorder") then
		CreateWindowFromTemplate(cwin .. "PreviewBorder", "ArtemisSolidRectTemplate", cwin)
		WindowSetHandleInput(cwin .. "PreviewBorder", false)
		WindowSetDimensions(cwin .. "PreviewBorder", 38, 26)
		WindowClearAnchors(cwin .. "PreviewBorder")
		WindowAddAnchor(cwin .. "PreviewBorder", "topleft", cwin, "topleft", 12, py)
		WindowSetTintColor(cwin .. "PreviewBorder", 210, 224, 245)
		WindowSetAlpha(cwin .. "PreviewBorder", 0.90)
	end
	if not DoesWindowNameExist(cwin .. "PreviewSwatch") then
		CreateWindowFromTemplate(cwin .. "PreviewSwatch", "ArtemisSolidRectTemplate", cwin)
		WindowSetHandleInput(cwin .. "PreviewSwatch", false)
		WindowSetDimensions(cwin .. "PreviewSwatch", 34, 22)
		WindowClearAnchors(cwin .. "PreviewSwatch")
		WindowAddAnchor(cwin .. "PreviewSwatch", "topleft", cwin, "topleft", 14, py + 2)
	end

	UI.CreateLabel(cwin, cwin .. "PreviewInfo", {
		text      = "#00A2FF  RGB(0, 162, 255)  [#0]",
		x         = 58,
		y         = py + 1,
		width     = 242,
		height    = 14,
		fontScale = 0.68,
		wordWrap  = false,
		color     = { r = 236, g = 242, b = 252 },
	})
	UI.CreateLabel(cwin, cwin .. "PreviewHint", {
		text      = "クリックで文字カラーを即時適用",
		x         = 58,
		y         = py + 15,
		width     = 242,
		height    = 14,
		fontScale = 0.64,
		wordWrap  = false,
		color     = { r = 152, g = 172, b = 200 },
	})

	LT.ColorPickerBuilt = true
	LT.RefreshColorPickerSelection()
end

function LT.OpenColorPicker()
	if not DoesWindowNameExist(LT.ColorWinName) then
		LT.BuildColorPickerWindow()
	end
	if DoesWindowNameExist(LT.ColorWinName) then
		LT.RefreshColorPickerSelection()
		WindowSetShowing(LT.ColorWinName, true)
	end
end

function LT.ToggleColorPicker()
	if DoesWindowNameExist(LT.ColorWinName) and WindowGetShowing(LT.ColorWinName) then
		WindowSetShowing(LT.ColorWinName, false)
	else
		LT.OpenColorPicker()
	end
end

function LT.SetTimerColorIndex(colorIdx)
	local idx = Clamp(math.floor(tonumber(colorIdx) or 0), 0, 255)
	LT.SaveNum(LT.COLOR_IDX_KEY, idx)
	LT.ApplyTimerColor(true)
	LT.RefreshColorPickerSelection()
end

----------------------------------------------------------------
-- 8. Wheel Handlers & Context Menu
----------------------------------------------------------------
function LT.OnCtrlWheel(delta)
	if LT.IsPosLocked() then return end
	if Artemis.UI and Artemis.UI.IsGlobalFrameLocked and Artemis.UI.IsGlobalFrameLocked() then
		return
	end
	local d = tonumber(delta) or 0
	if d == 0 then return end
	local step = (d > 0) and LT.SCALE_STEP or -LT.SCALE_STEP
	local nextPct = Clamp(LT.GetSavedScalePct() + step, LT.MIN_SCALE_PCT, LT.MAX_SCALE_PCT)
	LT.ApplyScale(nextPct)
end

function LT.OnPlainWheel(delta)
	local total = #LT.Laps
	if total <= LT.MAX_VISIBLE_LAPS then return end
	local d = tonumber(delta) or 0
	if d == 0 then return end
	local maxOff = total - LT.MAX_VISIBLE_LAPS
	-- Wheel up (delta > 0) scrolls toward newer (offset - 1); wheel down scrolls toward older (offset + 1)
	local nextOff = Clamp(LT.ScrollOffset + ((d > 0) and -1 or 1), 0, maxOff)
	if nextOff ~= LT.ScrollOffset then
		LT.ScrollOffset = nextOff
		LT.RefreshLapTable()
	end
end

function LT.CycleOpacity()
	local cur = LT.GetSavedOpacityPct()
	local order = { 90, 75, 50, 25, 0 }
	local nextOp = 90
	for i = 1, #order do
		if cur == order[i] then
			nextOp = order[(i % #order) + 1]
			break
		end
	end
	LT.SaveNum(LT.OPACITY_KEY, nextOp)
	LT.RefreshLapTable()
end

function LT.TogglePosLock()
	LT.SaveBool(LT.POS_LOCK_KEY, not LT.IsPosLocked())
	LT.ApplyChromeAndOpacity()
end

function LT.ToggleHoverChromeOnly()
	LT.SaveBool(LT.HOVER_CHROME_KEY, not LT.IsHoverChromeOnly())
	LT.ApplyChromeAndOpacity()
end

function LT.CopyLapsToChat()
	if not (WindowUtils and WindowUtils.ChatPrint) then return end
	local filter = (SystemData and SystemData.ChatLogFilters and SystemData.ChatLogFilters.SYSTEM) or 1
	local totalStr = FormatFullTime(LT.ElapsedSec)
	if #LT.Laps == 0 then
		pcall(WindowUtils.ChatPrint, W(string.format("[ラップタイマー] 経過時間: %s（ラップ記録なし）", totalStr)), filter)
		return
	end
	pcall(WindowUtils.ChatPrint, W(string.format("[ラップタイマー] 合計: %s（全 %d ラップ）", totalStr, #LT.Laps)), filter)
	for i = 1, #LT.Laps do
		local rec = LT.Laps[i]
		pcall(WindowUtils.ChatPrint, W(string.format("  Lap #%d  区間 %s  /  累計 %s", rec.num, FormatFullTime(rec.splitSec), FormatFullTime(rec.totalSec))), filter)
	end
end

function LT.OpenContextMenu()
	if not ContextMenu or not ContextMenu.CreateLuaContextMenuItemWithString then return end
	local en        = IsEn()
	local curOp     = LT.GetSavedOpacityPct()
	local curScale  = LT.GetSavedScalePct()
	local hoverOnly = LT.IsHoverChromeOnly()
	local locked    = LT.IsPosLocked()

	if ContextMenu.CleanUp then ContextMenu.CleanUp() end

	ContextMenu.CreateLuaContextMenuItemWithString(
		W(en and "Text Color (256-Color Palette)..." or "文字カラー選択 (256色パレット)..."),
		0, "open_color", nil, false
	)
	for _, op in ipairs(LT.OPACITY_CHOICES) do
		local mark = (op == curOp) and "◆ " or "   "
		local lbl
		if op == 0 then
			lbl = en and "BG Opacity: 0% (Transparent)" or "背景透明度: 0% (完全透明)"
		elseif op == 90 then
			lbl = en and "BG Opacity: 90% (Default)" or "背景透明度: 90% (標準)"
		else
			lbl = en and string.format("BG Opacity: %d%%", op) or string.format("背景透明度: %d%%", op)
		end
		ContextMenu.CreateLuaContextMenuItemWithString(W(mark .. lbl), 0, "op_" .. tostring(op), nil, false)
	end
	ContextMenu.CreateLuaContextMenuItemWithString(
		W((hoverOnly and "[x] " or "[ ] ") .. (en and "Show Header/Buttons on Hover Only (Clean)" or "ホバー時のみヘッダー・ボタン表示 (スッキリ)")),
		0, "toggle_hover_chrome", nil, false
	)
	for _, sc in ipairs(LT.SCALE_PRESETS) do
		local mark = (sc == curScale) and "● " or "   "
		ContextMenu.CreateLuaContextMenuItemWithString(
			W(mark .. (en and string.format("Size Scale: %d%%", sc) or string.format("表示サイズ倍率: %d%%", sc))),
			0, "scale_" .. tostring(sc), nil, false
		)
	end
	ContextMenu.CreateLuaContextMenuItemWithString(
		W((locked and "[x] " or "[ ] ") .. (en and "Lock Position & Resize" or "位置・リサイズをロック")),
		0, "toggle_lock", nil, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(en and "Output Lap Records to Chat" or "ラップ記録をチャットへ出力"),
		0, "copy_chat", nil, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(en and "Close Lap Timer" or "ラップタイマーを閉じる"),
		0, "close", nil, false
	)

	ContextMenu.ActivateLuaContextMenu(function(returnCode)
		local code = tostring(returnCode or "")
		if code == "open_color" then
			LT.OpenColorPicker()
		elseif code == "toggle_hover_chrome" then
			LT.ToggleHoverChromeOnly()
		elseif code == "toggle_lock" then
			LT.TogglePosLock()
		elseif code == "copy_chat" then
			LT.CopyLapsToChat()
		elseif code == "close" then
			LT.SetVisible(false)
		elseif string.sub(code, 1, 3) == "op_" then
			local v = tonumber(string.sub(code, 4))
			if v ~= nil then
				LT.SaveNum(LT.OPACITY_KEY, v)
				LT.RefreshLapTable()
			end
		elseif string.sub(code, 1, 6) == "scale_" then
			local v = tonumber(string.sub(code, 7))
			if v then
				LT.ApplyScale(v)
			end
		end
	end)
end

----------------------------------------------------------------
-- 9. Public Controls (Hotbar Actions 5770 / 5771 / 5772) & Lifecycle
----------------------------------------------------------------
function LT.SetVisible(show)
	local vis = (show == true)
	LT.SaveBool(LT.VISIBLE_KEY, vis)
	if not vis then
		LT.IsMouseOver = false
		if LT.Running then
			LT.Running = false
		end
		LT.SetTickEnabled(false)
		if DoesWindowNameExist(LT.ColorWinName) then
			WindowSetShowing(LT.ColorWinName, false)
		end
	end
	if vis and not DoesWindowNameExist(LT.WindowName) then
		LT.BuildWindow()
	end
	if DoesWindowNameExist(LT.WindowName) then
		WindowSetShowing(LT.WindowName, vis)
		if vis then
			LT.UpdateClockDisplay(true)
			LT.UpdateButtonStates()
			LT.ApplyTimerColor(true)
			LT.RefreshLapTable()
		end
	end
end

function LT.ToggleWindow()
	local cur = DoesWindowNameExist(LT.WindowName) and WindowGetShowing(LT.WindowName)
	LT.SetVisible(not cur)
end
LT.Toggle = LT.ToggleWindow

function LT.ToggleStartStop()
	local vis = DoesWindowNameExist(LT.WindowName) and WindowGetShowing(LT.WindowName)
	if not vis then
		LT.SetVisible(true)
		LT.Running     = true
		LT.RenderAccum = 0.0
		LT.SetTickEnabled(true)
		LT.UpdateButtonStates()
		LT.UpdateClockDisplay(true)
		return
	end
	LT.Running     = not LT.Running
	LT.RenderAccum = 0.0
	LT.SetTickEnabled(LT.Running)
	LT.UpdateButtonStates()
	LT.UpdateClockDisplay(true)
end

function LT.RecordLap()
	if not LT.Running then return end
	local totalSec = LT.ElapsedSec
	local splitSec = math.max(0.0, totalSec - LT.LastLapTotalSec)
	LT.LastLapTotalSec = totalSec

	local lapNum = LT.NextLapNum
	LT.NextLapNum = LT.NextLapNum + 1
	LT.Laps[#LT.Laps + 1] = {
		num      = lapNum,
		splitSec = splitSec,
		totalSec = totalSec,
	}
	if #LT.Laps > LT.MAX_LAPS then
		table.remove(LT.Laps, 1)
	end
	LT.ScrollOffset = 0
	LT.UpdateClockDisplay(true)
	LT.RefreshLapTable()
end

function LT.Clear()
	LT.Running         = false
	LT.SetTickEnabled(false)
	LT.ElapsedSec      = 0.0
	LT.LastLapTotalSec = 0.0
	LT.NextLapNum      = 1
	LT.Laps            = {}
	LT.ScrollOffset    = 0
	LT.RenderAccum     = 0.0
	LT.UpdateClockDisplay(true)
	LT.UpdateButtonStates()
	LT.RefreshLapTable()
end

function LT.ApplyTheme()
	if DoesWindowNameExist(LT.WindowName) then
		LT.UpdateButtonStates()
		LT.ApplyTimerColor(true)
		LT.RefreshLapTable()
	end
	if DoesWindowNameExist(LT.ColorWinName) then
		LT.RefreshColorPickerSelection()
	end
end

function LT.RefreshLanguageUI()
	LT.ApplyTheme()
end

function LT.Initialize()
	if LT.LoadBool(LT.VISIBLE_KEY, false) then
		LT.BuildWindow()
	end
	if Artemis and Artemis.Theme and type(Artemis.Theme.Listeners) == "table" then
		Artemis.Theme.Listeners["LapTimer"] = function()
			LT.ApplyTheme()
		end
	end
end

function LT.Shutdown()
	LT.Running = false
	LT.SetTickEnabled(false)
	if Artemis and Artemis.Theme and type(Artemis.Theme.Listeners) == "table" then
		Artemis.Theme.Listeners["LapTimer"] = nil
	end
end
