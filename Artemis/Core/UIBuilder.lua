----------------------------------------------------------------
-- Artemis Declarative Lua UI Builder (XML-less Modern UI Engine)
-- File: Core/UIBuilder.lua
--
-- Eliminates the need for per-feature .xml files.
-- All windows, cards, flat buttons, progress gauges, labels,
-- and edit boxes are constructed and styled 100% from Lua!
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.UI = Artemis.UI or {}

local UI = Artemis.UI
UI.Windows  = UI.Windows  or {}
UI.Cards    = UI.Cards    or {}
UI.Dividers = UI.Dividers or {}
UI.Labels   = UI.Labels   or {}
UI.Buttons  = UI.Buttons  or {}
UI.Gauges   = UI.Gauges   or {}
UI.Edits    = UI.Edits    or {}
UI.Sliders  = UI.Sliders  or {}
UI._SuppressSliderCallback = false

-- Match the compact Backpack font scale (0.78 for text/titles/gauges, 0.85 for button labels)
UI.DEFAULT_LABEL_SCALE  = 0.78
UI.DEFAULT_BUTTON_SCALE = 0.85
UI.DEFAULT_GAUGE_SCALE  = 0.78

----------------------------------------------------------------
-- Helper: Apply Tint + Alpha to a Window / Image
----------------------------------------------------------------
function UI.ApplyStyle(winName, colorTable)
	if not winName or not colorTable or not DoesWindowNameExist(winName) then
		return
	end
	local r = tonumber(colorTable.r) or 255
	local g = tonumber(colorTable.g) or 255
	local b = tonumber(colorTable.b) or 255
	WindowSetTintColor(winName, r, g, b)
	if colorTable.a ~= nil then
		WindowSetAlpha(winName, tonumber(colorTable.a) or 1.0)
	end
	local stripeWin = winName .. "Stripe"
	if DoesWindowNameExist(stripeWin) then
		if UI.IsExcludedFromLightInk(winName) then
			WindowSetShowing(stripeWin, false)
		elseif Artemis.Theme and Artemis.Theme.ApplyStripe then
			Artemis.Theme.ApplyStripe(winName, 1.0, colorTable.a)
		end
	end
end

function UI.IsExcludedFromLightInk(winOrElemName)
	if type(winOrElemName) ~= "string" then
		return false
	end
	if string.find(winOrElemName, "ArtemisRunebookWindow", 1, true) == 1
		or string.find(winOrElemName, "ArtemisRunicAtlasWindow", 1, true) == 1
		or string.find(winOrElemName, "ArtemisSysMonTooltip", 1, true) == 1
		or string.find(winOrElemName, "ArtemisDebugConsoleLogCard", 1, true) == 1
		or string.find(winOrElemName, "ArtemisDebugConsoleLine", 1, true) == 1
		or string.find(winOrElemName, "MobileHealthBar_", 1, true) == 1
		or string.find(winOrElemName, "PetWindow", 1, true) == 1
		or string.find(winOrElemName, "MobilesOnScreenWindow", 1, true) == 1
		or string.find(winOrElemName, "MoSDock_", 1, true) == 1
		or string.find(winOrElemName, "ArtemisObjHandle", 1, true) == 1
		or string.find(winOrElemName, "ObjectHandleWindow", 1, true) == 1
		or string.find(winOrElemName, "ArtemisContainerFilter", 1, true) == 1
		or string.find(winOrElemName, "OneOnReferee", 1, true) == 1
		or string.find(winOrElemName, "YellowDockspot", 1, true) == 1
		or string.find(winOrElemName, "GreyDockspot", 1, true) == 1
		or string.find(winOrElemName, "BlueDockspot", 1, true) == 1
		or string.find(winOrElemName, "RedDockspot", 1, true) == 1
		or string.find(winOrElemName, "GreenDockspot", 1, true) == 1
		or string.find(winOrElemName, "OrangeDockspot", 1, true) == 1 then
		return true
	end
	return false
end

function UI.IsLightTheme()
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	return theme.IsLightTheme == true
end

function UI.ResolveTextColor(labelName, colorTable)
	local base = colorTable or { r = 241, g = 245, b = 249 }
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	if theme.IsLightTheme and not UI.IsExcludedFromLightInk(labelName) and Artemis.Theme and Artemis.Theme.AdaptColor then
		return Artemis.Theme.AdaptColor(base)
	end
	return base
end

function UI.ResolveButtonTextColor(btnName, meta)
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	if meta and (meta.isParchment or UI.IsExcludedFromLightInk(btnName)) then
		return meta.textColor or { r = 240, g = 245, b = 255 }
	end
	if theme.IsLightTheme then
		local st = (meta and meta.style) or "default"
		if st == "danger" or st == "active" then
			return { r = 255, g = 242, b = 242 }
		end
		if meta and meta.hasCustomBg and type(meta.bg) == "table" then
			local bgLum = 0.299 * (tonumber(meta.bg.r) or 0) + 0.587 * (tonumber(meta.bg.g) or 0) + 0.114 * (tonumber(meta.bg.b) or 0)
			if bgLum < 110 then
				return meta.textColor or { r = 240, g = 245, b = 255 }
			end
		end
		if meta and meta.textColor and Artemis.Theme and Artemis.Theme.AdaptColor then
			return Artemis.Theme.AdaptColor(meta.textColor)
		end
		if st == "primary" then
			return theme.BtnTextPrimary or { r = 28, g = 10, b = 0 }
		end
		return theme.BtnTextNormal or { r = 38, g = 18, b = 4 }
	end
	return (meta and meta.textColor) or { r = 240, g = 245, b = 255 }
end

function UI.ApplyTextColor(labelName, colorTable)
	if not labelName or not colorTable or not DoesWindowNameExist(labelName) then
		return
	end
	local c = UI.ResolveTextColor(labelName, colorTable)
	LabelSetTextColor(
		labelName,
		tonumber(c.r) or 240,
		tonumber(c.g) or 245,
		tonumber(c.b) or 250
	)
end

----------------------------------------------------------------
-- Crisp TrueType Font Resolver & Pixel-Exact Ellipsis Helper
----------------------------------------------------------------
UI._FitTextCache      = UI._FitTextCache or {}
UI._FitTextCacheCount = UI._FitTextCacheCount or 0

function UI.ResolveCrispFont(fontSpec, elemName)
	local base = tostring(fontSpec or "")
	if base == "" then
		return nil, 18, 18, 8.0
	end
	local stripped = (string.gsub(base, "_Clean$", ""))
	local lineSp, pixH, halfPx = 14, 15, 7.0
	if string.find(stripped, "10pt", 1, true) then
		lineSp, pixH, halfPx = 11, 12, 5.5
	elseif string.find(stripped, "11pt", 1, true) then
		lineSp, pixH, halfPx = 12, 13, 6.0
	elseif string.find(stripped, "13pt", 1, true) then
		lineSp, pixH, halfPx = 14, 15, 7.0
	elseif string.find(stripped, "15pt", 1, true) then
		lineSp, pixH, halfPx = 16, 17, 8.0
	elseif string.find(stripped, "18pt", 1, true) then
		lineSp, pixH, halfPx = 19, 20, 9.5
	else
		lineSp = (WindowUtils and WindowUtils.FONT_DEFAULT_TEXT_LINESPACING) or 18
		return base, lineSp, 18, 8.5
	end

	if string.find(stripped, "^UO_Chat_UMEGOTHIC_") or string.find(stripped, "^UO_Chat_ArialUni_") then
		local theme = (Artemis.Config and Artemis.Config.Theme) or {}
		local useClean = (theme.IsLightTheme == true) and not UI.IsExcludedFromLightInk(elemName or "")
		if useClean then
			return stripped .. "_Clean", lineSp, pixH, halfPx
		end
		return stripped, lineSp, pixH, halfPx
	end
	return base, lineSp, pixH, halfPx
end

function UI.ApplyWidgetFont(lblName, fontSpec, elemName)
	if not lblName or not fontSpec or fontSpec == "" or not LabelSetFont or not DoesWindowNameExist(lblName) then
		return
	end
	local resolved, lineSp = UI.ResolveCrispFont(fontSpec, elemName or lblName)
	if resolved then
		LabelSetFont(lblName, resolved, lineSp)
	end
end

function UI.PositionButtonLabel(btnName, meta)
	if not btnName or not meta or meta.isIconButton then return end
	local lbl = btnName .. "Label"
	if not DoesWindowNameExist(lbl) then return end

	local bw = tonumber(meta.width)
	local bh = tonumber(meta.height)
	if not bw or bw <= 0 or not bh or bh <= 0 then
		local gw, gh = WindowGetDimensions(btnName)
		bw = (bw and bw > 0) and bw or ((gw and gw > 0) and gw or 96)
		bh = (bh and bh > 0) and bh or ((gh and gh > 0) and gh or 26)
	end
	local sc     = tonumber(meta.fontScale) or UI.DEFAULT_BUTTON_SCALE
	local pScale = UI.GetEffectiveParentScale(meta.rootWindow or meta.parentWindow or btnName)

	local lx = tonumber(meta.labelX)
	local ly = tonumber(meta.labelY)
	local padRight = 2
	if meta.font and meta.font ~= "" then
		local _, _, pixH = UI.ResolveCrispFont(meta.font, btnName)
		if lx == nil then
			lx = (meta.align == "left") and 7 or 2
		end
		if ly == nil then
			ly = math.max(1, math.floor((bh - (pixH * sc)) * 0.5 + 0.5))
		end
		padRight = (meta.align == "left") and 4 or 2
	else
		lx = lx or 2
		ly = ly or 2
	end

	WindowClearAnchors(lbl)
	WindowAddAnchor(lbl, "topleft", btnName, "topleft", lx, ly)
	WindowSetDimensions(
		lbl,
		math.floor(math.max(10, bw - lx - padRight) / sc + 0.5),
		math.floor(math.max(10, bh - ly - 1) / sc + 0.5)
	)
	WindowSetScale(lbl, sc * pScale)
end

local function EstimateHalfWidthUnitsW(ws)
	if not ws or not wstring or not wstring.len or not wstring.byte then
		return 0
	end
	local n = wstring.len(ws) or 0
	local units = 0
	for i = 1, n do
		local cp = wstring.byte(ws, i) or 0
		if cp >= 0x20 and cp <= 0x7E then
			units = units + 1.0
		elseif cp >= 0xFF61 and cp <= 0xFF9F then
			units = units + 1.0
		elseif cp > 0 then
			units = units + 2.0
		end
	end
	return units
end

local function MeasureCandidateWidthPx(ws, resolvedFont, lineSp, halfPx, sc)
	local estPx = EstimateHalfWidthUnitsW(ws) * halfPx * sc
	local probe = "CenterScreenTextMeasureLabel"
	if DoesWindowNameExist(probe) and LabelSetFont and LabelGetTextDimensions then
		WindowSetScale(probe, 1.0)
		LabelSetFont(probe, resolvedFont, lineSp)
		LabelSetText(probe, ws)
		local mw = tonumber((LabelGetTextDimensions(probe))) or 0
		LabelSetText(probe, L"")
		if mw > 1 then
			local nativePx = mw * sc
			return (nativePx > estPx) and nativePx or (nativePx * 0.96 + estPx * 0.04)
		end
	end
	return estPx
end

function UI.FitTextToWidth(textUtf8, fontSpec, fontScale, maxWidthPx, suffix)
	local s = tostring(textUtf8 or "")
	if s == "" then return "" end
	local budget = math.floor(tonumber(maxWidthPx) or 200)
	if budget <= 12 then return "" end
	local sc = tonumber(fontScale) or 1.0
	local sfx = suffix or ".."
	local resolvedFont, lineSp, _, halfPx = UI.ResolveCrispFont(fontSpec or "UO_Chat_UMEGOTHIC_13pt", nil)
	resolvedFont = resolvedFont or "UO_DefaultText"

	local cacheKey = resolvedFont .. "|" .. tostring(math.floor(sc * 100 + 0.5)) .. "|" .. tostring(budget) .. "|" .. sfx .. "|" .. s
	local cached = UI._FitTextCache[cacheKey]
	if cached ~= nil then
		return cached
	end

	local fullW = Artemis.W(s)
	local totalLen = (wstring and wstring.len and wstring.len(fullW)) or 0
	if totalLen <= 0 then
		return s
	end

	local result = s
	if MeasureCandidateWidthPx(fullW, resolvedFont, lineSp, halfPx, sc) > (budget - 2) then
		local sfxW = Artemis.W(sfx)
		local lo, hi = 1, totalLen - 1
		local bestLen = 1
		while lo <= hi do
			local mid = math.floor((lo + hi) * 0.5)
			local candW = wstring.sub(fullW, 1, mid) .. sfxW
			if MeasureCandidateWidthPx(candW, resolvedFont, lineSp, halfPx, sc) <= (budget - 2) then
				bestLen = mid
				lo = mid + 1
			else
				hi = mid - 1
			end
		end
		local fitW = wstring.sub(fullW, 1, bestLen) .. sfxW
		if Artemis.S then
			result = Artemis.S(fitW)
		end
	end

	if UI._FitTextCacheCount >= 640 then
		UI._FitTextCache = {}
		UI._FitTextCacheCount = 0
	end
	UI._FitTextCache[cacheKey] = result
	UI._FitTextCacheCount = UI._FitTextCacheCount + 1
	return result
end

function UI.Anchor(winName, point, relativeTo, relativePoint, x, y)
	if not winName or not DoesWindowNameExist(winName) then
		return
	end
	WindowClearAnchors(winName)
	WindowAddAnchor(
		winName,
		point or "topleft",
		relativeTo or "Root",
		relativePoint or (point or "topleft"),
		tonumber(x) or 0,
		tonumber(y) or 0
	)
end

----------------------------------------------------------------
-- 1. Create a Modern Flat Window
-- opts = {
--   name = "MyWindow", width = 400, height = 250,
--   x = 100, y = 100, point = "topleft", relativeTo = "Root",
--   movable = true, visible = true, savePos = true,
--   bg = Theme.WindowBG, border = Theme.WindowBorder, accent = Theme.WindowAccent,
--   onRClick = function() ... end
-- }
----------------------------------------------------------------
function UI.CreateWindow(nameOrOpts, maybeOpts)
	local opts = nameOrOpts
	if type(nameOrOpts) == "string" then
		opts = {}
		if type(maybeOpts) == "table" then
			for k, v in pairs(maybeOpts) do
				opts[k] = v
			end
		end
		opts.name = nameOrOpts
	end
	if type(opts) ~= "table" or not opts.name then
		return nil
	end
	local name = opts.name
	local parent = opts.parent or "Root"

	if not DoesWindowNameExist(name) then
		CreateWindowFromTemplate(name, "ArtemisWindowTemplate", parent)
	end

	if opts.layer and WindowSetLayer and Window and Window.Layers then
		local layerMap = {
			background = Window.Layers.BACKGROUND,
			default    = Window.Layers.DEFAULT,
			secondary  = Window.Layers.SECONDARY,
			popup      = Window.Layers.POPUP,
			overlay    = Window.Layers.OVERLAY,
		}
		local lVal = layerMap[string.lower(tostring(opts.layer))] or opts.layer
		if type(lVal) == "number" then
			pcall(WindowSetLayer, name, lVal)
		end
	end

	local w = tonumber(opts.width) or 300
	local h = tonumber(opts.height) or 120
	WindowSetDimensions(name, w, h)

	local movable = (opts.movable ~= false)
	WindowSetMovable(name, movable)

	local isExcluded = UI.IsExcludedFromLightInk(name)
	local theme = isExcluded and {} or ((Artemis.Config and Artemis.Config.Theme) or {})
	UI.ApplyStyle(name .. "BG", opts.bg or theme.WindowBG or { r = 12, g = 15, b = 20, a = 0.92 })
	UI.ApplyStyle(name .. "Border", opts.border or theme.WindowBorder or { r = 72, g = 84, b = 102, a = 0.95 })
	if isExcluded and DoesWindowNameExist(name .. "BGStripe") then
		WindowSetShowing(name .. "BGStripe", false)
	end

	if opts.showAccent == false then
		WindowSetShowing(name .. "Accent", false)
	else
		WindowSetShowing(name .. "Accent", true)
		UI.ApplyStyle(name .. "Accent", opts.accent or theme.WindowAccent or { r = 56, g = 189, b = 248, a = 1.0 })
	end

	-- Position restoration or default anchor (Clamped to screen bounds so windows can never disappear off-screen!)
	local posKeyX = "ArtemisPosV3_" .. name .. "_X"
	local posKeyY = "ArtemisPosV3_" .. name .. "_Y"
	local savedX = (opts.savePos ~= false) and Interface.LoadNumber(posKeyX, nil) or nil
	local savedY = (opts.savePos ~= false) and Interface.LoadNumber(posKeyY, nil) or nil

	local initScale = tonumber(opts.scale)

	if savedX ~= nil and savedY ~= nil and savedX >= 0 and savedY >= 0 and savedX < 3000 and savedY < 2000 then
		if not (Artemis and Artemis.UILock) then
			local scale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
			local screenW = (SystemData and SystemData.screenResolution and SystemData.screenResolution.x and SystemData.screenResolution.x > 100) and (SystemData.screenResolution.x / scale) or 1920
			local screenH = (SystemData and SystemData.screenResolution and SystemData.screenResolution.y and SystemData.screenResolution.y > 100) and (SystemData.screenResolution.y / scale) or 1080
			local effRatio = (initScale and initScale > 0) and (initScale / scale) or 1.0
			local effW = w * effRatio
			local effH = h * effRatio
			if savedX > screenW - 80 then savedX = math.max(0, math.floor(screenW - effW + 0.5)) end
			if savedY > screenH - 40 then savedY = math.max(0, math.floor(screenH - effH + 0.5)) end
		end
		UI.Anchor(name, "topleft", "Root", "topleft", savedX, savedY)
	else
		UI.Anchor(
			name,
			opts.point or "topleft",
			opts.relativeTo or parent,
			opts.relativePoint or (opts.point or "topleft"),
			opts.x or 0,
			opts.y or 0
		)
	end

	UI.Windows[name] = {
		name            = name,
		width           = w,
		height          = h,
		scale           = initScale,
		appliedScale    = nil,
		movable         = movable,
		ignoreLock      = (opts.ignoreLock == true),
		savePos         = (opts.savePos ~= false),
		showAccent      = (opts.showAccent ~= false),
		hasCustomBg     = (opts.bg ~= nil),
		hasCustomBorder = (opts.border ~= nil),
		hasCustomAccent = (opts.accent ~= nil),
		onShown         = opts.onShown,
		onHidden        = opts.onHidden,
		onDrop          = opts.onDrop,
		onLButtonDown   = opts.onLButtonDown,
		onLButtonUp     = opts.onLButtonUp,
		onLButtonDblClk = opts.onLButtonDblClk,
		onRClick        = opts.onRClick,
		onMouseOver     = opts.onMouseOver,
		onMouseOverEnd  = opts.onMouseOverEnd,
		onMouseWheel    = opts.onMouseWheel,
	}

	if initScale and initScale > 0 then
		UI.SetWindowScale(name, initScale, true)
	end

	WindowSetShowing(name, opts.visible ~= false)
	return name
end

function UI.GetEffectiveParentScale(winOrChildName)
	local fallback = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	if not winOrChildName or winOrChildName == "Root" then
		return fallback
	end
	local directMeta = UI.Windows and UI.Windows[winOrChildName]
	if directMeta then
		if type(directMeta.scale) == "number" and directMeta.scale > 0 then
			return directMeta.scale
		end
		if WindowGetScale and DoesWindowNameExist(winOrChildName) then
			local s = tonumber(WindowGetScale(winOrChildName))
			if s and s > 0 then return s end
		end
		return fallback
	end
	local rootWin, rootMeta = UI.ResolveRootWindow(winOrChildName)
	if rootWin then
		if rootMeta and type(rootMeta.scale) == "number" and rootMeta.scale > 0 then
			return rootMeta.scale
		end
		if WindowGetScale and DoesWindowNameExist(rootWin) then
			local s = tonumber(WindowGetScale(rootWin))
			if s and s > 0 then return s end
		end
	elseif WindowGetScale and DoesWindowNameExist(winOrChildName) then
		local s = tonumber(WindowGetScale(winOrChildName))
		if s and s > 0 then return s end
	end
	return fallback
end

function UI.SetWindowScale(winName, newScale, force)
	if not winName or not DoesWindowNameExist(winName) then
		return
	end
	local s = tonumber(newScale) or 1.0
	if s <= 0.1 then s = 1.0 end

	local curWinS = WindowGetScale and tonumber(WindowGetScale(winName)) or nil
	local wMeta = UI.Windows and UI.Windows[winName]
	if wMeta then
		wMeta.scale = s
		if not force and wMeta.appliedScale and math.abs(wMeta.appliedScale - s) < 0.0005 then
			local curS = curWinS or s
			if math.abs(curS - s) < 0.001 then
				return
			end
		end
		wMeta.appliedScale = s
	end

	-- UOSA C++ Window::SetScale(s) early-returns without propagating to child windows
	-- if the root window's m_scale already equals s (e.g. children added after root scale,
	-- or window opened while hidden). Nudge by 0.005 first whenever force is requested
	-- or curWinS already equals s so C++ is guaranteed to propagate s to all descendants!
	if force or (curWinS and math.abs(curWinS - s) < 0.001) then
		local nudge = (math.abs(s - 1.0) < 0.02) and 0.995 or 1.0
		WindowSetScale(winName, nudge)
	end
	WindowSetScale(winName, s)

	local function matchesRoot(meta)
		if not meta then return false end
		local rWin = meta.rootWindow
		if not rWin and meta.parentWindow then
			rWin = (UI.Windows[meta.parentWindow] and meta.parentWindow) or UI.ResolveRootWindow(meta.parentWindow)
			meta.rootWindow = rWin
		end
		return rWin == winName
	end

	if UI.Cards then
		for cardName, meta in pairs(UI.Cards) do
			if DoesWindowNameExist(cardName) and matchesRoot(meta) then
				WindowSetScale(cardName, s)
			end
		end
	end

	if UI.Dividers then
		for divName, meta in pairs(UI.Dividers) do
			if DoesWindowNameExist(divName) and matchesRoot(meta) then
				WindowSetScale(divName, s)
			end
		end
	end

	if UI.Sliders then
		for slName, meta in pairs(UI.Sliders) do
			if DoesWindowNameExist(slName) and matchesRoot(meta) then
				WindowSetScale(slName, s)
			end
		end
	end

	if UI.Edits then
		for _, meta in pairs(UI.Edits) do
			if meta and meta.boxName and DoesWindowNameExist(meta.boxName) and matchesRoot(meta) then
				WindowSetScale(meta.boxName, s)
			end
		end
	end

	if UI.Labels then
		for lblName, meta in pairs(UI.Labels) do
			if DoesWindowNameExist(lblName) and matchesRoot(meta) then
				local sc = tonumber(meta.fontScale) or UI.DEFAULT_LABEL_SCALE
				WindowSetScale(lblName, sc * s)
			end
		end
	end

	if UI.Buttons then
		for btnName, meta in pairs(UI.Buttons) do
			if DoesWindowNameExist(btnName) and matchesRoot(meta) then
				WindowSetScale(btnName, s)
				if not meta.isIconButton and DoesWindowNameExist(btnName .. "Label") then
					UI.PositionButtonLabel(btnName, meta)
					if not meta.strikethrough then
						local tc = UI.ResolveButtonTextColor(btnName, meta)
						LabelSetTextColor(btnName .. "Label", tonumber(tc.r) or 240, tonumber(tc.g) or 245, tonumber(tc.b) or 255)
					end
				end
			end
		end
	end

	if UI.Gauges then
		for gName, meta in pairs(UI.Gauges) do
			if DoesWindowNameExist(gName) and matchesRoot(meta) then
				WindowSetScale(gName, s)
				local gsc = tonumber(meta.fontScale) or UI.DEFAULT_GAUGE_SCALE
				if DoesWindowNameExist(gName .. "LeftText") then
					WindowSetScale(gName .. "LeftText", gsc * s)
				end
				if DoesWindowNameExist(gName .. "RightText") then
					WindowSetScale(gName .. "RightText", gsc * s)
				end
			end
		end
	end
end

function UI.SaveWindowPos(winName)
	local meta = UI.Windows[winName]
	if not meta or not meta.savePos or not DoesWindowNameExist(winName) then
		return
	end
	if Artemis and Artemis.UILock and not meta.ignoreLock and not Artemis._AllowPositionSaveDuringLock and winName ~= "ArtemisViewportPanel" then
		return
	end
	local sx, sy = WindowGetScreenPosition(winName)
	if sx and sy then
		local scale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
		local ux = math.floor((sx / scale) + 0.5)
		local uy = math.floor((sy / scale) + 0.5)
		if ux >= 0 and uy >= 0 and ux < 3000 and uy < 2000 then
			Interface.SaveNumber("ArtemisPosV3_" .. winName .. "_X", ux)
			Interface.SaveNumber("ArtemisPosV3_" .. winName .. "_Y", uy)
		end
	end
end

function UI.OnWindowShown()
	local winName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not winName then return end
	local meta = UI.Windows and UI.Windows[winName]
	if not meta or meta._inOnShown then return end
	meta._inOnShown = true
	if type(meta.onShown) == "function" then
		Artemis.SafeCall("WindowShown:" .. winName, meta.onShown, winName)
	elseif meta.scale and meta.scale > 0 then
		UI.SetWindowScale(winName, meta.scale, true)
	end
	meta._inOnShown = false
end

function UI.OnWindowHidden()
	local winName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not winName then return end
	local meta = UI.Windows and UI.Windows[winName]
	if not meta or meta._inOnHidden then return end
	meta._inOnHidden = true
	if type(meta.onHidden) == "function" then
		Artemis.SafeCall("WindowHidden:" .. winName, meta.onHidden, winName)
	end
	meta._inOnHidden = false
end

function UI.OnWindowLButtonDown(flags, x, y)
	local winName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not winName then return end
	local meta = UI.Windows[winName]
	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE then
		return
	end
	if meta and type(meta.onLButtonDown) == "function" then
		Artemis.SafeCall("WindowLDown:" .. winName, meta.onLButtonDown, winName, flags, x, y)
	end
	if meta and meta.movable and (meta.ignoreLock or not (Artemis and Artemis.UILock)) then
		WindowSetMoving(winName, true)
		meta.wasDragged = true
		if SnapUtils and SnapUtils.StartWindowSnap and SnapUtils.SnappableWindows and SnapUtils.SnappableWindows[winName] then
			pcall(SnapUtils.StartWindowSnap, winName)
		end
	end
end

function UI.OnWindowLButtonUp(flags, x, y)
	local winName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not winName then return end
	local meta = UI.Windows[winName]
	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE then
		if meta and type(meta.onDrop) == "function" then
			Artemis.SafeCall("WindowDrop:" .. winName, meta.onDrop, winName, winName, flags, x, y)
			return
		end
	end
	if meta and type(meta.onLButtonUp) == "function" then
		Artemis.SafeCall("WindowLUp:" .. winName, meta.onLButtonUp, winName, flags, x, y)
	end
	if meta and meta.movable then
		WindowSetMoving(winName, false)
		if meta.wasDragged then
			meta.wasDragged = false
			UI.SaveWindowPos(winName)
		end
	end
end

function UI.OnWindowLButtonDblClk(flags, x, y)
	local winName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not winName then return end
	local meta = UI.Windows[winName]
	if meta and type(meta.onLButtonDblClk) == "function" then
		Artemis.SafeCall("WindowLDblClk:" .. winName, meta.onLButtonDblClk, winName, flags, x, y)
	end
end

function UI.OnWindowRButtonUp(flags, x, y)
	local winName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not winName then return end
	local meta = UI.Windows[winName]
	if meta and type(meta.onRClick) == "function" then
		Artemis.SafeCall("WindowRClick:" .. winName, meta.onRClick, winName, flags, x, y)
	end
end

function UI.OnWindowMouseOver()
	local winName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not winName then return end
	local meta = UI.Windows[winName]
	if meta and type(meta.onMouseOver) == "function" then
		Artemis.SafeCall("WindowMouseOver:" .. winName, meta.onMouseOver, winName)
	end
end

function UI.OnWindowMouseOverEnd()
	local winName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not winName then return end
	local meta = UI.Windows[winName]
	if meta and type(meta.onMouseOverEnd) == "function" then
		Artemis.SafeCall("WindowMouseOverEnd:" .. winName, meta.onMouseOverEnd, winName)
	end
end

function UI.OnWindowMouseWheel(x, y, delta)
	local actName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not actName then return end
	local winName, meta = actName, UI.Windows[actName]
	if not meta then
		winName, meta = UI.ResolveRootWindow(actName)
	end
	if meta and type(meta.onMouseWheel) == "function" then
		Artemis.SafeCall("WindowMouseWheel:" .. winName, meta.onMouseWheel, winName, x, y, delta)
	end
end

----------------------------------------------------------------
-- 2. Create a Sub-Panel / Card
----------------------------------------------------------------
function UI.ResolveRootWindow(winOrCardName)
	local cur = winOrCardName
	local guard = 0
	while cur and cur ~= "Root" and guard < 12 do
		guard = guard + 1
		if UI.Windows and UI.Windows[cur] then
			return cur, UI.Windows[cur]
		end
		local cMeta = UI.Cards and UI.Cards[cur]
		if cMeta and cMeta.parentWindow and cMeta.parentWindow ~= cur then
			cur = cMeta.parentWindow
		elseif WindowGetParent and DoesWindowNameExist(cur) then
			local p = WindowGetParent(cur)
			if p and p ~= "" and p ~= cur then
				cur = p
			else
				break
			end
		else
			break
		end
	end
	return nil, nil
end

function UI.EnableParentInputChain(parentName)
	local cur = parentName
	local guard = 0
	while cur and cur ~= "Root" and guard < 12 do
		guard = guard + 1
		if DoesWindowNameExist(cur) and WindowSetHandleInput then
			WindowSetHandleInput(cur, true)
		end
		local cMeta = UI.Cards and UI.Cards[cur]
		if cMeta then
			cMeta.hasInteractiveChild = true
			if cMeta.parentWindow and cMeta.parentWindow ~= cur then
				cur = cMeta.parentWindow
			elseif WindowGetParent and DoesWindowNameExist(cur) then
				cur = WindowGetParent(cur)
			else
				break
			end
		elseif WindowGetParent and DoesWindowNameExist(cur) then
			local p = WindowGetParent(cur)
			if p and p ~= "" and p ~= cur and p ~= "Root" then
				cur = p
			else
				break
			end
		else
			break
		end
	end
end

function UI.CreateCard(parent, name, opts)
	opts = opts or {}
	local fullName = name
	if not DoesWindowNameExist(fullName) then
		CreateWindowFromTemplate(fullName, "ArtemisCardTemplate", parent)
	end
	local rootWin = (UI.Windows[parent] and parent) or UI.ResolveRootWindow(parent) or parent
	local pScale  = UI.GetEffectiveParentScale(rootWin)
	WindowSetDimensions(fullName, tonumber(opts.width) or 100, tonumber(opts.height) or 30)
	WindowSetScale(fullName, pScale)

	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local bgCol = opts.bg or theme.CardBG or { r = 24, g = 30, b = 42, a = 0.88 }
	local borderCol = opts.border or theme.CardBorder or { r = 40, g = 52, b = 72, a = 0.90 }
	UI.ApplyStyle(fullName .. "BG", bgCol)
	UI.ApplyStyle(fullName .. "Border", borderCol)

	UI.Anchor(
		fullName,
		opts.point or "topleft",
		opts.relativeTo or parent,
		opts.relativePoint or (opts.point or "topleft"),
		opts.x or 0,
		opts.y or 0
	)

	local prevMeta = UI.Cards[fullName]
	local hasChild = (prevMeta and prevMeta.hasInteractiveChild) == true

	UI.Cards[fullName] = {
		name                = fullName,
		parentWindow        = parent,
		rootWindow          = rootWin,
		bg                  = bgCol,
		border              = borderCol,
		hasCustomBg         = (opts.bg ~= nil),
		hasCustomBorder     = (opts.border ~= nil),
		handleInput         = (opts.handleInput == true),
		hasInteractiveChild = hasChild,
		tooltip             = opts.tooltip,
		onDrop              = opts.onDrop,
		onClick             = opts.onClick,
		onDblClick          = opts.onDblClick,
		onRClick            = opts.onRClick,
		onHover             = opts.onHover,
		onHoverEnd          = opts.onHoverEnd,
	}
	local needsInput = hasChild
		or (opts.handleInput == true)
		or (opts.onDrop ~= nil)
		or (opts.onClick ~= nil)
		or (opts.onDblClick ~= nil)
		or (opts.onRClick ~= nil)
		or (opts.onHover ~= nil)
		or (opts.tooltip ~= nil and opts.tooltip ~= "")
	if WindowSetHandleInput then
		WindowSetHandleInput(fullName, needsInput)
	end
	if needsInput then
		UI.EnableParentInputChain(parent)
	end

	return fullName
end

UI.CreatePanel = UI.CreateCard

function UI.SetCardTooltip(cardName, tooltipText)
	if not cardName or not DoesWindowNameExist(cardName) then
		return
	end
	local meta = UI.Cards[cardName]
	if meta then
		meta.tooltip = tooltipText
	end
	if WindowSetHandleInput then
		local needsInput = (meta and (meta.hasInteractiveChild or meta.handleInput or meta.onClick ~= nil or meta.onDblClick ~= nil or meta.onRClick ~= nil or meta.onHover ~= nil))
			or (tooltipText ~= nil and tooltipText ~= "")
		WindowSetHandleInput(cardName, needsInput)
	end
end

function UI.OnCardLButtonDown(flags, x, y)
	local cardName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local meta = cardName and UI.Cards[cardName]
	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE then
		return
	end
	if meta and (type(meta.onClick) == "function" or type(meta.onDblClick) == "function") then
		return
	end
	local winName, winMeta = UI.ResolveRootWindow(cardName)
	if not winName or not winMeta then return end
	if type(winMeta.onLButtonDown) == "function" then
		Artemis.SafeCall("WindowLDown:" .. winName, winMeta.onLButtonDown, winName, flags, x, y)
	end
	if winMeta.movable and (winMeta.ignoreLock or not (Artemis and Artemis.UILock)) then
		WindowSetMoving(winName, true)
		winMeta.wasDragged = true
	end
end

function UI.OnCardLButtonUp(flags, x, y)
	local cardName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local meta = cardName and UI.Cards[cardName]
	local winName, winMeta = UI.ResolveRootWindow(cardName)
	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE then
		if meta and type(meta.onDrop) == "function" then
			Artemis.SafeCall("CardDrop:" .. cardName, meta.onDrop, cardName, flags, x, y)
			return
		end
		if winMeta and type(winMeta.onDrop) == "function" then
			Artemis.SafeCall("WindowDrop:" .. winName, winMeta.onDrop, winName, cardName, flags, x, y)
			return
		end
	end
	if meta and type(meta.onClick) == "function" then
		Artemis.SafeCall("CardClick:" .. cardName, meta.onClick, cardName, flags, x, y)
		return
	end
	if not winName or not winMeta then return end
	if type(winMeta.onLButtonUp) == "function" then
		Artemis.SafeCall("WindowLUp:" .. winName, winMeta.onLButtonUp, winName, flags, x, y)
	end
	if winMeta.movable then
		WindowSetMoving(winName, false)
		if winMeta.wasDragged then
			winMeta.wasDragged = false
			UI.SaveWindowPos(winName)
		end
	end
end

function UI.OnCardLButtonDblClk(flags, x, y)
	local cardName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local meta = cardName and UI.Cards[cardName]
	if meta and type(meta.onDblClick) == "function" then
		Artemis.SafeCall("CardDblClk:" .. cardName, meta.onDblClick, cardName, flags, x, y)
		return
	elseif meta and type(meta.onClick) == "function" then
		Artemis.SafeCall("CardClick:" .. cardName, meta.onClick, cardName, flags, x, y)
		return
	end
	local winName, winMeta = UI.ResolveRootWindow(cardName)
	if not winName or not winMeta then return end
	if type(winMeta.onLButtonDblClk) == "function" then
		Artemis.SafeCall("WindowLDblClk:" .. winName, winMeta.onLButtonDblClk, winName, flags, x, y)
	end
end

function UI.OnCardRButtonUp(flags, x, y)
	local cardName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local meta = cardName and UI.Cards[cardName]
	if meta and type(meta.onRClick) == "function" then
		Artemis.SafeCall("CardRClick:" .. cardName, meta.onRClick, cardName, flags, x, y)
		return
	end
	local winName, winMeta = UI.ResolveRootWindow(cardName)
	if not winName or not winMeta then return end
	if type(winMeta.onRClick) == "function" then
		Artemis.SafeCall("WindowRClick:" .. winName, winMeta.onRClick, winName, flags, x, y)
	end
end

function UI.OnCardMouseOver()
	local cardName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not cardName then return end
	local meta = UI.Cards[cardName]
	if not meta then return end

	if type(meta.onHover) == "function" then
		Artemis.SafeCall("CardHover:" .. cardName, meta.onHover, cardName)
	elseif meta.tooltip and meta.tooltip ~= "" then
		local theme = (Artemis.Config and Artemis.Config.Theme) or {}
		UI.ApplyStyle(cardName .. "BG", theme.BtnHoverBG or { r = 24, g = 34, b = 48, a = 0.96 })
		UI.ApplyStyle(cardName .. "Border", theme.BtnHoverBorder or { r = 68, g = 132, b = 192, a = 0.95 })
	end

	if meta.tooltip and meta.tooltip ~= "" and Tooltips and Tooltips.CreateTextOnlyTooltip then
		Tooltips.CreateTextOnlyTooltip(cardName, Artemis.W(meta.tooltip))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function UI.OnCardMouseOverEnd()
	local cardName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not cardName then return end
	local meta = UI.Cards[cardName]
	if not meta then return end

	if type(meta.onHoverEnd) == "function" then
		Artemis.SafeCall("CardHoverEnd:" .. cardName, meta.onHoverEnd, cardName)
	else
		if meta.bg then UI.ApplyStyle(cardName .. "BG", meta.bg) end
		if meta.border then UI.ApplyStyle(cardName .. "Border", meta.border) end
	end

	if Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
	end
end

----------------------------------------------------------------
-- 3. Create a Text Label
----------------------------------------------------------------
function UI.CreateLabel(parent, name, opts)
	opts = opts or {}
	local align = opts.align or "left"
	local tpl = "ArtemisLabelLeftTemplate"
	if align == "center" then
		tpl = "ArtemisLabelCenterTemplate"
	elseif align == "right" then
		tpl = "ArtemisLabelRightTemplate"
	end

	if not DoesWindowNameExist(name) then
		CreateWindowFromTemplate(name, tpl, parent)
	end

	local w = tonumber(opts.width) or 200
	local h = tonumber(opts.height) or 20
	local sc = tonumber(opts.fontScale) or UI.DEFAULT_LABEL_SCALE
	local rootWin = (UI.Windows[parent] and parent) or UI.ResolveRootWindow(parent) or parent
	local pScale = UI.GetEffectiveParentScale(rootWin)
	WindowSetDimensions(name, math.floor(w / sc + 0.5), math.floor(h / sc + 0.5))
	WindowSetScale(name, sc * pScale)

	if opts.wordWrap ~= nil and LabelSetWordWrap then
		LabelSetWordWrap(name, opts.wordWrap == true)
	end

	if opts.font then
		UI.ApplyWidgetFont(name, opts.font, name)
	end

	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local initCol = opts.color or { r = 241, g = 245, b = 249 }
	UI.Labels[name] = UI.Labels[name] or { name = name }
	UI.Labels[name].parentWindow = parent
	UI.Labels[name].rootWindow   = rootWin
	UI.Labels[name].fontScale    = sc
	UI.Labels[name].font         = opts.font
	UI.Labels[name].baseColor    = initCol
	UI.ApplyTextColor(name, initCol)

	if opts.text ~= nil then
		if type(opts.text) == "string" then
			UI.Labels[name].rawText = opts.text
		end
		LabelSetText(name, Artemis.W(opts.text))
	end

	UI.Anchor(
		name,
		opts.point or "topleft",
		opts.relativeTo or parent,
		opts.relativePoint or (opts.point or "topleft"),
		opts.x or 0,
		opts.y or 0
	)
	if opts.strikethrough or opts.unimplemented then
		UI.SetLabelStrikethrough(name, true, opts.strikeColor)
	end
	return name
end

function UI.CreateDivider(parent, name, opts)
	opts = opts or {}
	if not DoesWindowNameExist(name) then
		local tpl = "ArtemisLineTemplate"
		if opts.layer == "background" then
			tpl = "ArtemisSolidRectTemplate"
		elseif opts.layer == "default" then
			tpl = "ArtemisOverlayRectTemplate"
		end
		CreateWindowFromTemplate(name, tpl, parent)
	end
	local rootWin = (UI.Windows[parent] and parent) or UI.ResolveRootWindow(parent) or parent
	local pScale  = UI.GetEffectiveParentScale(rootWin)
	local w = tonumber(opts.width) or 200
	local h = tonumber(opts.height) or 1
	WindowSetDimensions(name, w, h)
	WindowSetScale(name, pScale)
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local col = opts.color or theme.Divider or { r = 62, g = 82, b = 112, a = 0.85 }
	UI.ApplyStyle(name, col)
	UI.Dividers[name] = {
		name           = name,
		parentWindow   = parent,
		rootWindow     = rootWin,
		color          = col,
		hasCustomColor = (opts.color ~= nil),
	}
	UI.Anchor(
		name,
		opts.point or "topleft",
		opts.relativeTo or parent,
		opts.relativePoint or (opts.point or "topleft"),
		opts.x or 0,
		opts.y or 0
	)
	return name
end

UI.CreateRect = UI.CreateDivider

function UI.SetLabelStrikethrough(labelName, isStrike, strikeColor)
	if not labelName or not DoesWindowNameExist(labelName) then
		return
	end
	isStrike = (isStrike == true)
	local strikeWin = labelName .. "Strike"
	if isStrike and not DoesWindowNameExist(strikeWin) then
		CreateWindowFromTemplate(strikeWin, "ArtemisLineTemplate", labelName)
	end
	if DoesWindowNameExist(strikeWin) then
		local lw = WindowGetDimensions(labelName)
		WindowSetDimensions(strikeWin, math.max(10, (tonumber(lw) or 100) - 8), 2)
		WindowClearAnchors(strikeWin)
		WindowAddAnchor(strikeWin, "center", labelName, "center", 0, 0)
		WindowSetShowing(strikeWin, isStrike)
		if isStrike then
			UI.ApplyStyle(strikeWin, strikeColor or { r = 235, g = 95, b = 95, a = 0.90 })
			UI.ApplyTextColor(labelName, { r = 120, g = 130, b = 148 })
		end
	end
end

function UI.SetText(labelName, text, colorTable)
	if not labelName or not DoesWindowNameExist(labelName) then
		return
	end
	UI.Labels[labelName] = UI.Labels[labelName] or { name = labelName }
	if type(text) == "string" then
		UI.Labels[labelName].rawText = text
	end
	LabelSetText(labelName, Artemis.W(text or ""))
	if colorTable then
		UI.Labels[labelName].baseColor = colorTable
		UI.ApplyTextColor(labelName, colorTable)
	end
end

UI.SetLabelText = UI.SetText

----------------------------------------------------------------
-- 4. Create a Modern Flat Button
-- style = "default" | "primary" | "success" | "warning" | "danger"
----------------------------------------------------------------
function UI.GetButtonPalette(style)
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	if style == "primary" then
		return theme.BtnPrimaryBG, theme.BtnPrimaryBorder
	elseif style == "success" then
		return theme.BtnSuccessBG, theme.BtnSuccessBorder
	elseif style == "warning" then
		return theme.BtnWarningBG, theme.BtnWarningBorder
	elseif style == "danger" then
		return theme.BtnDangerBG, theme.BtnDangerBorder
	elseif style == "active" then
		return { r = 62, g = 34, b = 16, a = 0.94 }, { r = 235, g = 175, b = 55, a = 0.98 }
	elseif style == "ghost" then
		local nb = theme.BtnNormalBG or { r = 20, g = 28, b = 42 }
		local nbr = theme.BtnNormalBorder or { r = 68, g = 88, b = 116 }
		return { r = nb.r, g = nb.g, b = nb.b, a = 0.82 }, { r = nbr.r, g = nbr.g, b = nbr.b, a = 0.86 }
	end
	return theme.BtnNormalBG, theme.BtnNormalBorder
end

function UI.CreateButton(parent, name, opts)
	opts = opts or {}
	if not DoesWindowNameExist(name) then
		CreateWindowFromTemplate(name, "ArtemisFlatButtonTemplate", parent)
	end

	local w = tonumber(opts.width) or 96
	local h = tonumber(opts.height) or 26
	local sc = tonumber(opts.fontScale) or UI.DEFAULT_BUTTON_SCALE
	local rootWin = (UI.Windows[parent] and parent) or UI.ResolveRootWindow(parent) or parent
	local pScale = UI.GetEffectiveParentScale(rootWin)
	WindowSetDimensions(name, w, h)
	WindowSetScale(name, pScale)

	if opts.font then
		UI.ApplyWidgetFont(name .. "Label", opts.font, name)
	end

	if DoesWindowNameExist(name .. "Strike") then
		WindowClearAnchors(name .. "Strike")
		WindowAddAnchor(name .. "Strike", "center", name, "center", 0, 0)
		WindowSetDimensions(name .. "Strike", math.max(10, w - 20), 2)
	end

	local isExcludedBtn = UI.IsExcludedFromLightInk(name)
	local bg, border = nil, nil
	if not isExcludedBtn then
		bg, border = UI.GetButtonPalette(opts.style)
	end
	bg = opts.bg or bg or { r = 24, g = 28, b = 36, a = 0.92 }
	border = opts.border or border or { r = 78, g = 88, b = 104, a = 0.94 }
	UI.ApplyStyle(name .. "BG", bg)
	UI.ApplyStyle(name .. "Border", border)
	if isExcludedBtn and DoesWindowNameExist(name .. "BGStripe") then
		WindowSetShowing(name .. "BGStripe", false)
	end

	if opts.align and LabelSetTextAlign then
		LabelSetTextAlign(name .. "Label", opts.align)
	end
	if opts.text ~= nil then
		LabelSetText(name .. "Label", Artemis.W(opts.text))
	end
	if opts.textColor then
		UI.ApplyTextColor(name .. "Label", opts.textColor)
	end

	UI.Anchor(
		name,
		opts.point or "topleft",
		opts.relativeTo or parent,
		opts.relativePoint or (opts.point or "topleft"),
		opts.x or 0,
		opts.y or 0
	)

	local isStrike = (opts.strikethrough == true) or (opts.unimplemented == true)

	UI.Buttons[name] = {
		name            = name,
		parentWindow    = parent,
		rootWindow      = rootWin,
		width           = w,
		height          = h,
		fontScale       = sc,
		font            = opts.font,
		align           = opts.align,
		labelX          = opts.labelX,
		labelY          = opts.labelY,
		rawText        = (type(opts.text) == "string") and opts.text or nil,
		style           = opts.style or "default",
		bg              = opts.bg or bg,
		border          = opts.border or border,
		hasCustomBg     = (opts.bg ~= nil),
		hasCustomBorder = (opts.border ~= nil),
		hoverBg         = opts.hoverBg,
		hoverBorder    = opts.hoverBorder,
		textColor      = opts.textColor,
		tooltip        = opts.tooltip,
		strikethrough  = isStrike,
		strikeColor    = opts.strikeColor,
		noStrikeSuffix = (opts.noStrikeSuffix == true),
		allowClick     = (opts.allowClickWhenStrikethrough == true),
		acceptDragClick = (opts.acceptDragClick == true),
		onDrop         = opts.onDrop,
		onMouseDown    = opts.onMouseDown,
		onClick        = opts.onClick,
		onDblClick     = opts.onDblClick,
		onRClick       = opts.onRClick,
		onHover        = opts.onHover,
		onHoverEnd     = opts.onHoverEnd,
	}

	UI.PositionButtonLabel(name, UI.Buttons[name])
	UI.SetButtonStrikethrough(name, isStrike, opts.strikeColor)
	UI.EnableParentInputChain(parent)

	return name
end

function UI.CreateIconButton(parent, name, opts)
	opts = opts or {}
	if not DoesWindowNameExist(name) then
		CreateWindowFromTemplate(name, "ArtemisHeaderIconButtonTemplate", parent)
	end

	local rootWin = (UI.Windows[parent] and parent) or UI.ResolveRootWindow(parent) or parent
	local pScale  = UI.GetEffectiveParentScale(rootWin)
	local w = tonumber(opts.width) or 22
	local h = tonumber(opts.height) or 20
	local iconSz = tonumber(opts.iconSize) or math.max(12, math.min(w - 4, h - 4))
	local srcSz = tonumber(opts.iconSourceSize) or 64
	WindowSetDimensions(name, w, h)
	WindowSetScale(name, pScale)

	if DoesWindowNameExist(name .. "Label") then
		LabelSetText(name .. "Label", L"")
		WindowSetShowing(name .. "Label", false)
	end

	local iconElem = name .. "Icon"
	if DoesWindowNameExist(iconElem) then
		WindowSetDimensions(iconElem, iconSz, iconSz)
		DynamicImageSetTextureDimensions(iconElem, srcSz, srcSz)
		DynamicImageSetTextureScale(iconElem, 1.0)
		if opts.icon and opts.icon ~= "" then
			DynamicImageSetTexture(iconElem, opts.icon, 0, 0)
			WindowSetShowing(iconElem, true)
		else
			WindowSetShowing(iconElem, false)
		end
		local ic = opts.iconColor or { r = 255, g = 255, b = 255, a = 1.0 }
		WindowSetTintColor(iconElem, ic.r or 255, ic.g or 255, ic.b or 255)
		WindowSetAlpha(iconElem, ic.a or 1.0)
	end

	local isExcludedIconBtn = UI.IsExcludedFromLightInk(name)
	local bg, border = nil, nil
	if not isExcludedIconBtn then
		bg, border = UI.GetButtonPalette(opts.style or "default")
	end
	bg = opts.bg or bg or { r = 22, g = 25, b = 32, a = 0.92 }
	border = opts.border or border or { r = 78, g = 88, b = 104, a = 0.92 }
	UI.ApplyStyle(name .. "BG", bg)
	UI.ApplyStyle(name .. "Border", border)
	if isExcludedIconBtn and DoesWindowNameExist(name .. "BGStripe") then
		WindowSetShowing(name .. "BGStripe", false)
	end

	UI.Anchor(
		name,
		opts.point or "topleft",
		opts.relativeTo or parent,
		opts.relativePoint or (opts.point or "topleft"),
		opts.x or 0,
		opts.y or 0
	)

	UI.Buttons[name] = {
		name            = name,
		parentWindow    = parent,
		rootWindow      = rootWin,
		isIconButton    = true,
		icon            = opts.icon,
		iconSize        = iconSz,
		iconSourceSize  = srcSz,
		style           = opts.style or "default",
		bg              = opts.bg or bg,
		border          = opts.border or border,
		hasCustomBg     = (opts.bg ~= nil),
		hasCustomBorder = (opts.border ~= nil),
		hoverBg         = opts.hoverBg,
		hoverBorder    = opts.hoverBorder,
		tooltip        = opts.tooltip,
		onMouseDown    = opts.onMouseDown,
		onClick        = opts.onClick,
		onDblClick     = opts.onDblClick,
		onRClick       = opts.onRClick,
		onHover        = opts.onHover,
		onHoverEnd     = opts.onHoverEnd,
	}

	UI.EnableParentInputChain(parent)
	return name
end

function UI.UpdateIconButton(name, opts)
	if not name or not DoesWindowNameExist(name) then
		return
	end
	opts = opts or {}
	local meta = UI.Buttons[name] or { name = name }
	UI.Buttons[name] = meta

	if opts.icon ~= nil then
		meta.icon = opts.icon
		local iconElem = name .. "Icon"
		if DoesWindowNameExist(iconElem) then
			local iconSz = tonumber(opts.iconSize) or meta.iconSize or 16
			local srcSz = tonumber(opts.iconSourceSize) or meta.iconSourceSize or 64
			WindowSetDimensions(iconElem, iconSz, iconSz)
			DynamicImageSetTextureDimensions(iconElem, srcSz, srcSz)
			DynamicImageSetTextureScale(iconElem, 1.0)
			if opts.icon ~= "" then
				DynamicImageSetTexture(iconElem, opts.icon, 0, 0)
				WindowSetShowing(iconElem, true)
			else
				WindowSetShowing(iconElem, false)
			end
		end
	end

	if opts.iconColor and DoesWindowNameExist(name .. "Icon") then
		WindowSetTintColor(name .. "Icon", opts.iconColor.r or 255, opts.iconColor.g or 255, opts.iconColor.b or 255)
		WindowSetAlpha(name .. "Icon", opts.iconColor.a or 1.0)
	end

	if opts.style or opts.bg or opts.border then
		if opts.style then
			meta.style = opts.style
		end
		if opts.bg ~= nil then
			meta.hasCustomBg = true
		elseif opts.style then
			meta.hasCustomBg = false
		end
		if opts.border ~= nil then
			meta.hasCustomBorder = true
		elseif opts.style then
			meta.hasCustomBorder = false
		end
		local isExcluded = UI.IsExcludedFromLightInk(name)
		local bg, border = nil, nil
		if not isExcluded then
			bg, border = UI.GetButtonPalette(meta.style)
		end
		meta.bg = opts.bg or (meta.hasCustomBg and meta.bg) or bg or { r = 22, g = 25, b = 32, a = 0.92 }
		meta.border = opts.border or (meta.hasCustomBorder and meta.border) or border or { r = 78, g = 88, b = 104, a = 0.92 }
		UI.ApplyStyle(name .. "BG", meta.bg)
		UI.ApplyStyle(name .. "Border", meta.border)
		if isExcluded and DoesWindowNameExist(name .. "BGStripe") then
			WindowSetShowing(name .. "BGStripe", false)
		end
	end

	if opts.tooltip ~= nil then
		meta.tooltip = opts.tooltip
	end
end

function UI.SetButtonStrikethrough(name, isStrike, strikeColor)
	local meta = UI.Buttons[name]
	if not DoesWindowNameExist(name) then
		return
	end
	isStrike = (isStrike == true)
	if meta then
		meta.strikethrough = isStrike
		if strikeColor then
			meta.strikeColor = strikeColor
		end
	end

	local strikeWin = name .. "Strike"
	if DoesWindowNameExist(strikeWin) then
		WindowSetShowing(strikeWin, isStrike)
		if isStrike then
			local sCol = (meta and meta.strikeColor) or strikeColor or { r = 235, g = 95, b = 95, a = 0.90 }
			UI.ApplyStyle(strikeWin, sCol)
		end
	end

	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	if isStrike then
		if theme.IsLightTheme and not UI.IsExcludedFromLightInk(name) then
			local empBg  = theme.SlotEmptyBG     or { r = 216, g = 204, b = 180 }
			local empBdr = theme.SlotEmptyBorder or { r = 172, g = 144, b = 104 }
			local secTxt = theme.TextSecondary   or { r = 112, g = 92,  b = 68  }
			UI.ApplyStyle(name .. "BG", { r = empBg.r, g = empBg.g, b = empBg.b, a = 0.78 })
			UI.ApplyStyle(name .. "Border", { r = empBdr.r, g = empBdr.g, b = empBdr.b, a = 0.78 })
			if DoesWindowNameExist(name .. "Label") then
				LabelSetTextColor(name .. "Label", secTxt.r, secTxt.g, secTxt.b)
			end
		else
			UI.ApplyStyle(name .. "BG", { r = 18, g = 22, b = 30, a = 0.78 })
			UI.ApplyStyle(name .. "Border", { r = 42, g = 50, b = 64, a = 0.80 })
			if DoesWindowNameExist(name .. "Label") then
				LabelSetTextColor(name .. "Label", 120, 130, 148)
			end
		end
	elseif meta then
		local bg, border = UI.GetButtonPalette(meta.style)
		UI.ApplyStyle(name .. "BG", meta.bg or bg or { r = 28, g = 38, b = 54, a = 0.92 })
		UI.ApplyStyle(name .. "Border", meta.border or border or { r = 58, g = 78, b = 108, a = 0.95 })
		if DoesWindowNameExist(name .. "Label") then
			local tc = UI.ResolveButtonTextColor(name, meta)
			LabelSetTextColor(name .. "Label", tonumber(tc.r) or 240, tonumber(tc.g) or 245, tonumber(tc.b) or 255)
		end
	end
end

function UI.OnButtonLButtonDown()
	local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btnName then return end
	local meta = UI.Buttons[btnName]
	if meta and meta.strikethrough and not meta.allowClick then
		return
	end
	if meta and type(meta.onMouseDown) == "function" then
		Artemis.SafeCall("ButtonDown:" .. btnName, meta.onMouseDown, btnName)
	end
end

function UI.SetButtonStyle(name, style, labelText)
	local meta = UI.Buttons[name]
	if not meta or not DoesWindowNameExist(name) then
		return
	end
	if style then
		meta.style = style
		meta.hasCustomBg = false
		meta.hasCustomBorder = false
		local bg, border = UI.GetButtonPalette(style)
		meta.bg = bg
		meta.border = border
		if not meta.strikethrough then
			UI.ApplyStyle(name .. "BG", bg)
			UI.ApplyStyle(name .. "Border", border)
			if not meta.isIconButton and DoesWindowNameExist(name .. "Label") then
				local tc = UI.ResolveButtonTextColor(name, meta)
				LabelSetTextColor(name .. "Label", tonumber(tc.r) or 240, tonumber(tc.g) or 245, tonumber(tc.b) or 255)
			end
		end
	end
	if meta.fontScale and DoesWindowNameExist(name .. "Label") then
		UI.PositionButtonLabel(name, meta)
	end
	if labelText ~= nil then
		if type(labelText) == "string" then
			meta.rawText = labelText
		end
		LabelSetText(name .. "Label", Artemis.W(labelText))
		if not meta.strikethrough and not meta.isIconButton and DoesWindowNameExist(name .. "Label") then
			local tc = UI.ResolveButtonTextColor(name, meta)
			LabelSetTextColor(name .. "Label", tonumber(tc.r) or 240, tonumber(tc.g) or 245, tonumber(tc.b) or 255)
		end
	end
end

UI.UpdateButtonStyle = UI.SetButtonStyle

function UI.SetButtonText(name, labelText, textColor)
	local meta = UI.Buttons[name]
	if not name or not DoesWindowNameExist(name) then
		return
	end
	if meta then
		if type(labelText) == "string" then
			meta.rawText = labelText
		end
		if textColor then
			meta.textColor = textColor
		end
	end
	if DoesWindowNameExist(name .. "Label") then
		LabelSetText(name .. "Label", Artemis.W(labelText or ""))
		if meta and not meta.strikethrough and not meta.isIconButton then
			local tc = textColor or UI.ResolveButtonTextColor(name, meta)
			LabelSetTextColor(name .. "Label", tonumber(tc.r) or 240, tonumber(tc.g) or 245, tonumber(tc.b) or 255)
		elseif textColor then
			LabelSetTextColor(name .. "Label", tonumber(textColor.r) or 240, tonumber(textColor.g) or 245, tonumber(textColor.b) or 255)
		end
	end
end

function UI.OnButtonLButtonUp()
	local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btnName then return end
	local meta = UI.Buttons[btnName]
	if meta and meta.strikethrough and not meta.allowClick then
		return
	end
	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE then
		if meta and type(meta.onDrop) == "function" then
			Artemis.SafeCall("ButtonDrop:" .. btnName, meta.onDrop, btnName)
			return
		end
		local winName, winMeta = UI.ResolveRootWindow(btnName)
		if winMeta and type(winMeta.onDrop) == "function" then
			Artemis.SafeCall("WindowDrop:" .. winName, winMeta.onDrop, winName, btnName)
			return
		end
		if not (meta and meta.acceptDragClick) then
			return
		end
	end
	if meta and type(meta.onClick) == "function" then
		Artemis.SafeCall("Button:" .. btnName, meta.onClick, btnName)
	end
end

function UI.OnButtonLButtonDblClk()
	local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btnName then return end
	local meta = UI.Buttons[btnName]
	if meta and meta.strikethrough and not meta.allowClick then
		return
	end
	if meta and type(meta.onDblClick) == "function" then
		Artemis.SafeCall("ButtonDbl:" .. btnName, meta.onDblClick, btnName)
	elseif meta and type(meta.onClick) == "function" then
		Artemis.SafeCall("Button:" .. btnName, meta.onClick, btnName)
	end
end

function UI.OnButtonRButtonUp(flags, x, y)
	local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btnName then return end
	local meta = UI.Buttons[btnName]
	if meta and meta.strikethrough and not meta.allowClick then
		return
	end
	if meta and type(meta.onRClick) == "function" then
		Artemis.SafeCall("ButtonR:" .. btnName, meta.onRClick, btnName, flags, x, y)
		return
	end
	local winName, winMeta = UI.ResolveRootWindow(btnName)
	if winName and winMeta and type(winMeta.onRClick) == "function" then
		Artemis.SafeCall("WindowRClick:" .. winName, winMeta.onRClick, winName, flags, x, y)
	end
end

function UI.OnButtonMouseOver()
	local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btnName then return end
	local meta = UI.Buttons[btnName]
	if not meta then return end

	local isExcluded = UI.IsExcludedFromLightInk(btnName)
	local theme = isExcluded and {} or ((Artemis.Config and Artemis.Config.Theme) or {})
	if not meta.strikethrough then
		UI.ApplyStyle(btnName .. "BG", meta.hoverBg or theme.BtnHoverBG or { r = 46, g = 54, b = 68, a = 0.98 })
		UI.ApplyStyle(btnName .. "Border", meta.hoverBorder or theme.BtnHoverBorder or { r = 180, g = 196, b = 216, a = 1.0 })
		if not meta.isIconButton and DoesWindowNameExist(btnName .. "Label") then
			local tc = UI.ResolveButtonTextColor(btnName, meta)
			LabelSetTextColor(btnName .. "Label", tonumber(tc.r) or 240, tonumber(tc.g) or 245, tonumber(tc.b) or 255)
		end
	end

	local tipText = meta.tooltip
	if meta.strikethrough and not meta.noStrikeSuffix then
		if tipText and tipText ~= "" then
			if not string.find(tipText, "未実装", 1, true) then
				tipText = tipText .. " [現在未実装]"
			end
		else
			tipText = "この機能は現在未実装です"
		end
	end

	if tipText and Tooltips and Tooltips.CreateTextOnlyTooltip then
		Tooltips.CreateTextOnlyTooltip(btnName, Artemis.W(tipText))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end

	if type(meta.onHover) == "function" then
		Artemis.SafeCall("ButtonHover:" .. btnName, meta.onHover, btnName)
	end
end

function UI.OnButtonMouseOverEnd()
	local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btnName then return end
	local meta = UI.Buttons[btnName]
	if not meta then return end

	if meta.strikethrough then
		local theme = (Artemis.Config and Artemis.Config.Theme) or {}
		if theme.IsLightTheme and not UI.IsExcludedFromLightInk(btnName) then
			local empBg  = theme.SlotEmptyBG     or { r = 216, g = 204, b = 180 }
			local empBdr = theme.SlotEmptyBorder or { r = 172, g = 144, b = 104 }
			UI.ApplyStyle(btnName .. "BG", { r = empBg.r, g = empBg.g, b = empBg.b, a = 0.78 })
			UI.ApplyStyle(btnName .. "Border", { r = empBdr.r, g = empBdr.g, b = empBdr.b, a = 0.78 })
		else
			UI.ApplyStyle(btnName .. "BG", meta.bg or { r = 18, g = 22, b = 30, a = 0.78 })
			UI.ApplyStyle(btnName .. "Border", meta.border or { r = 42, g = 50, b = 64, a = 0.80 })
		end
	else
		local isExcluded = UI.IsExcludedFromLightInk(btnName)
		local bg, border = nil, nil
		if not isExcluded then
			bg, border = UI.GetButtonPalette(meta.style)
		end
		UI.ApplyStyle(btnName .. "BG", meta.bg or bg or { r = 22, g = 25, b = 32, a = 0.92 })
		UI.ApplyStyle(btnName .. "Border", meta.border or border or { r = 78, g = 88, b = 104, a = 0.92 })
		if not meta.isIconButton and DoesWindowNameExist(btnName .. "Label") then
			local tc = UI.ResolveButtonTextColor(btnName, meta)
			LabelSetTextColor(btnName .. "Label", tonumber(tc.r) or 240, tonumber(tc.g) or 245, tonumber(tc.b) or 255)
		end
	end

	if Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
	end

	if type(meta.onHoverEnd) == "function" then
		Artemis.SafeCall("ButtonHoverEnd:" .. btnName, meta.onHoverEnd, btnName)
	end
end

----------------------------------------------------------------
-- 5. Create a Modern Progress Bar / Gauge
----------------------------------------------------------------
function UI.CreateGauge(parent, name, opts)
	opts = opts or {}
	if not DoesWindowNameExist(name) then
		CreateWindowFromTemplate(name, "ArtemisGaugeBarTemplate", parent)
	end

	local w = tonumber(opts.width) or 220
	local h = tonumber(opts.height) or 18
	local sc = tonumber(opts.fontScale) or UI.DEFAULT_GAUGE_SCALE
	local rootWin = (UI.Windows[parent] and parent) or UI.ResolveRootWindow(parent) or parent
	local pScale = UI.GetEffectiveParentScale(rootWin)
	WindowSetDimensions(name, w, h)
	WindowSetScale(name, pScale)
	WindowSetDimensions(name .. "Fill", w - 2, h - 2)
	WindowSetDimensions(
		name .. "LeftText",
		math.floor(math.floor(w * 0.55) / sc + 0.5),
		math.floor(h / sc + 0.5)
	)
	WindowSetScale(name .. "LeftText", sc * pScale)
	WindowSetDimensions(
		name .. "RightText",
		math.floor(math.floor(w * 0.65) / sc + 0.5),
		math.floor(h / sc + 0.5)
	)
	WindowSetScale(name .. "RightText", sc * pScale)

	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local initFill = opts.fillColor or opts.fill
	UI.ApplyStyle(name .. "BG", opts.bg or theme.GaugeBG or { r = 10, g = 14, b = 20, a = 0.92 })
	UI.ApplyStyle(name .. "Border", opts.border or theme.GaugeBorder or { r = 38, g = 48, b = 66, a = 0.95 })
	UI.ApplyStyle(name .. "Fill", initFill or theme.HPNormal or { r = 34, g = 197, b = 94, a = 0.95 })

	if opts.leftText then
		LabelSetText(name .. "LeftText", Artemis.W(opts.leftText))
	end
	if opts.rightText then
		LabelSetText(name .. "RightText", Artemis.W(opts.rightText))
	end

	UI.Anchor(
		name,
		opts.point or "topleft",
		opts.relativeTo or parent,
		opts.relativePoint or (opts.point or "topleft"),
		opts.x or 0,
		opts.y or 0
	)

	UI.Gauges[name] = {
		name            = name,
		parentWindow    = parent,
		rootWindow      = rootWin,
		fontScale       = sc,
		width           = w,
		height          = h,
		hasCustomBg     = (opts.bg ~= nil),
		hasCustomBorder = (opts.border ~= nil),
		fillColor       = initFill,
		rawLeftText     = (type(opts.leftText) == "string") and opts.leftText or nil,
		rawRightText    = (type(opts.rightText) == "string") and opts.rightText or nil,
	}
	return name
end

function UI.UpdateGauge(name, curVal, maxVal, rightText, fillColor)
	local meta = UI.Gauges[name]
	if not meta or not DoesWindowNameExist(name) then
		return
	end
	local cur = tonumber(curVal) or 0
	local max = tonumber(maxVal) or 1
	if max <= 0 then max = 1 end
	local ratio = cur / max
	if ratio < 0 then ratio = 0 end
	if ratio > 1 then ratio = 1 end

	local maxFillW = math.max(1, meta.width - 2)
	local fillH = math.max(1, meta.height - 2)
	local fillW = math.floor(maxFillW * ratio + 0.5)

	if fillW <= 0 then
		WindowSetShowing(name .. "Fill", false)
	else
		WindowSetShowing(name .. "Fill", true)
		WindowSetDimensions(name .. "Fill", fillW, fillH)
	end

	if fillColor then
		UI.ApplyStyle(name .. "Fill", fillColor)
	end
	if rightText ~= nil then
		if type(rightText) == "string" then
			meta.rawRightText = rightText
		end
		LabelSetText(name .. "RightText", Artemis.W(rightText))
	end
end

function UI.SetGauge(name, ratio, leftText, rightText, fillColor)
	local meta = UI.Gauges[name]
	if not meta or not DoesWindowNameExist(name) then
		return
	end
	if leftText ~= nil and DoesWindowNameExist(name .. "LeftText") then
		if type(leftText) == "string" then
			meta.rawLeftText = leftText
		end
		LabelSetText(name .. "LeftText", Artemis.W(leftText))
	end
	UI.UpdateGauge(name, tonumber(ratio) or 0, 1.0, rightText, fillColor)
end

function UI.RefreshAllLocalizedText()
	if UI.Labels then
		for lblName, meta in pairs(UI.Labels) do
			if meta and type(meta.rawText) == "string" and DoesWindowNameExist(lblName) then
				LabelSetText(lblName, Artemis.W(meta.rawText))
			end
		end
	end
	if UI.Buttons then
		for btnName, meta in pairs(UI.Buttons) do
			if meta and type(meta.rawText) == "string" and DoesWindowNameExist(btnName .. "Label") then
				LabelSetText(btnName .. "Label", Artemis.W(meta.rawText))
			end
		end
	end
	if UI.Gauges then
		for gName, meta in pairs(UI.Gauges) do
			if meta and DoesWindowNameExist(gName) then
				if type(meta.rawLeftText) == "string" and DoesWindowNameExist(gName .. "LeftText") then
					LabelSetText(gName .. "LeftText", Artemis.W(meta.rawLeftText))
				end
				if type(meta.rawRightText) == "string" and DoesWindowNameExist(gName .. "RightText") then
					LabelSetText(gName .. "RightText", Artemis.W(meta.rawRightText))
				end
			end
		end
	end
end

----------------------------------------------------------------
-- 6. Create an EditBox Input Field
----------------------------------------------------------------
function UI.CreateEditBox(parent, name, opts)
	opts = opts or {}
	if not DoesWindowNameExist(name) then
		local tpl = opts.template or "ArtemisEditBoxTemplate"
		CreateWindowFromTemplate(name, tpl, parent)
	end

	local rootWin = (UI.Windows[parent] and parent) or UI.ResolveRootWindow(parent) or parent
	local pScale  = UI.GetEffectiveParentScale(rootWin)
	local w = tonumber(opts.width) or 300
	local h = tonumber(opts.height) or 26
	WindowSetDimensions(name, w, h)
	WindowSetScale(name, pScale)

	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	UI.ApplyStyle(name .. "BG", opts.bg or theme.InputBG or { r = 10, g = 14, b = 22, a = 0.96 })
	UI.ApplyStyle(name .. "Border", opts.border or theme.BtnPrimaryBorder or { r = 56, g = 189, b = 248, a = 0.95 })
	if TextEditBoxSetTextColor and DoesWindowNameExist(name .. "Input") then
		if theme.IsLightTheme and not UI.IsExcludedFromLightInk(name) then
			local tp = theme.TextPrimary or { r = 36, g = 16, b = 2 }
			TextEditBoxSetTextColor(name .. "Input", tp.r, tp.g, tp.b)
		else
			TextEditBoxSetTextColor(name .. "Input", 240, 245, 255)
		end
	end

	if opts.text then
		TextEditBoxSetText(name .. "Input", Artemis.W(opts.text))
	end

	UI.Anchor(
		name,
		opts.point or "topleft",
		opts.relativeTo or parent,
		opts.relativePoint or (opts.point or "topleft"),
		opts.x or 0,
		opts.y or 0
	)

	UI.Edits[name .. "Input"] = {
		boxName         = name,
		parentWindow    = parent,
		rootWindow      = rootWin,
		hasCustomBg     = (opts.bg ~= nil),
		hasCustomBorder = (opts.border ~= nil),
		onEnter         = opts.onEnter,
		onEscape        = opts.onEscape,
	}
	UI.EnableParentInputChain(parent)
	return name
end

function UI.ApplyThemeToAll()
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	for winName, meta in pairs(UI.Windows) do
		if meta and not UI.IsExcludedFromLightInk(winName) and DoesWindowNameExist(winName) then
			if not meta.hasCustomBg then
				UI.ApplyStyle(winName .. "BG", theme.WindowBG or { r = 16, g = 20, b = 28, a = 0.90 })
			end
			if not meta.hasCustomBorder then
				UI.ApplyStyle(winName .. "Border", theme.WindowBorder or { r = 52, g = 68, b = 92, a = 0.95 })
			end
			if meta.showAccent ~= false and not meta.hasCustomAccent then
				UI.ApplyStyle(winName .. "Accent", theme.WindowAccent or { r = 56, g = 189, b = 248, a = 1.0 })
			end
		end
	end

	for cardName, meta in pairs(UI.Cards) do
		if meta and not meta.isParchment and not UI.IsExcludedFromLightInk(cardName) and DoesWindowNameExist(cardName) then
			if not meta.hasCustomBg then
				meta.bg = theme.CardBG or { r = 24, g = 30, b = 42, a = 0.88 }
				UI.ApplyStyle(cardName .. "BG", meta.bg)
			end
			if not meta.hasCustomBorder then
				meta.border = theme.CardBorder or { r = 40, g = 52, b = 72, a = 0.90 }
				UI.ApplyStyle(cardName .. "Border", meta.border)
			end
		end
	end

	for divName, meta in pairs(UI.Dividers) do
		if meta and not meta.isParchment and not meta.hasCustomColor and not UI.IsExcludedFromLightInk(divName) and DoesWindowNameExist(divName) then
			meta.color = theme.Divider or { r = 62, g = 82, b = 112, a = 0.85 }
			UI.ApplyStyle(divName, meta.color)
		end
	end

	for btnName, meta in pairs(UI.Buttons) do
		if meta and not meta.isParchment and not UI.IsExcludedFromLightInk(btnName) and DoesWindowNameExist(btnName) then
			if meta.font and not meta.isIconButton and DoesWindowNameExist(btnName .. "Label") then
				UI.ApplyWidgetFont(btnName .. "Label", meta.font, btnName)
			end
			if meta.strikethrough then
				UI.SetButtonStrikethrough(btnName, true, meta.strikeColor)
			else
				local bg, border = UI.GetButtonPalette(meta.style)
				if not meta.hasCustomBg and bg then
					meta.bg = bg
					UI.ApplyStyle(btnName .. "BG", bg)
				end
				if not meta.hasCustomBorder and border then
					meta.border = border
					UI.ApplyStyle(btnName .. "Border", border)
				end
				if not meta.isIconButton and DoesWindowNameExist(btnName .. "Label") then
					local tc = UI.ResolveButtonTextColor(btnName, meta)
					LabelSetTextColor(btnName .. "Label", tonumber(tc.r) or 240, tonumber(tc.g) or 245, tonumber(tc.b) or 255)
				end
			end
		end
	end

	for lblName, meta in pairs(UI.Labels) do
		if meta and DoesWindowNameExist(lblName) and not UI.IsExcludedFromLightInk(lblName) then
			if meta.font then
				UI.ApplyWidgetFont(lblName, meta.font, lblName)
			end
			UI.ApplyTextColor(lblName, meta.baseColor or { r = 241, g = 245, b = 249 })
		end
	end

	for gName, meta in pairs(UI.Gauges) do
		if meta and not UI.IsExcludedFromLightInk(gName) and DoesWindowNameExist(gName) then
			if not meta.hasCustomBg then
				UI.ApplyStyle(gName .. "BG", theme.GaugeBG or { r = 10, g = 14, b = 20, a = 0.92 })
			end
			if not meta.hasCustomBorder then
				UI.ApplyStyle(gName .. "Border", theme.GaugeBorder or { r = 38, g = 48, b = 66, a = 0.95 })
			end
		end
	end

	for inputName, meta in pairs(UI.Edits) do
		if meta and meta.boxName and DoesWindowNameExist(meta.boxName) then
			if not meta.hasCustomBg then
				UI.ApplyStyle(meta.boxName .. "BG", theme.InputBG or { r = 10, g = 14, b = 22, a = 0.96 })
			end
			if not meta.hasCustomBorder then
				UI.ApplyStyle(meta.boxName .. "Border", theme.BtnPrimaryBorder or { r = 56, g = 189, b = 248, a = 0.95 })
			end
			if TextEditBoxSetTextColor and DoesWindowNameExist(inputName) and not UI.IsExcludedFromLightInk(meta.boxName) then
				if theme.IsLightTheme then
					local tp = theme.TextPrimary or { r = 36, g = 16, b = 2 }
					TextEditBoxSetTextColor(inputName, tp.r, tp.g, tp.b)
				else
					TextEditBoxSetTextColor(inputName, 240, 245, 255)
				end
			end
		end
	end

	if Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI
		and (DoesWindowNameExist("SettingsWindow") or DoesWindowNameExist("ArtemisSettingsWindow")) then
		pcall(Artemis.SettingsMenu.RefreshUI)
	end
end

function UI.GetEditBoxText(name)
	local inputName = name .. "Input"
	if not DoesWindowNameExist(inputName) then
		return L""
	end
	return TextEditBoxGetText(inputName) or L""
end

function UI.SetEditBoxText(name, text)
	local inputName = name .. "Input"
	if not DoesWindowNameExist(inputName) then
		return
	end
	TextEditBoxSetText(inputName, Artemis.W(text or ""))
end

function UI.OnEditBoxEnter()
	local inputName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not inputName then return end
	local meta = UI.Edits[inputName]
	if meta and type(meta.onEnter) == "function" then
		local text = TextEditBoxGetText(inputName) or L""
		Artemis.SafeCall("EditEnter:" .. inputName, meta.onEnter, text, meta.boxName)
	end
end

function UI.OnEditBoxEscape()
	local inputName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not inputName then return end
	WindowAssignFocus(inputName, false)
	local meta = UI.Edits[inputName]
	if meta and type(meta.onEscape) == "function" then
		Artemis.SafeCall("EditEscape:" .. inputName, meta.onEscape, meta.boxName)
	end
end

----------------------------------------------------------------
-- 7. Create a Horizontal Slider Bar
----------------------------------------------------------------
local function QuantizeSliderValue(rawVal, minVal, maxVal, step)
	minVal = tonumber(minVal) or 0
	maxVal = tonumber(maxVal) or 100
	if maxVal <= minVal then maxVal = minVal + 1 end
	step = tonumber(step) or 1
	if step <= 0 then step = 1 end

	local clamped = math.max(minVal, math.min(maxVal, tonumber(rawVal) or minVal))
	local steps   = math.floor(((clamped - minVal) / step) + 0.5)
	local snapped = math.max(minVal, math.min(maxVal, minVal + (steps * step)))
	return tonumber(string.format("%.4f", snapped)) or snapped
end

function UI.CreateSlider(parent, name, opts)
	opts = opts or {}
	if not DoesWindowNameExist(name) then
		CreateWindowFromTemplate(name, "ArtemisSliderBarTemplate", parent)
	end

	local rootWin = (UI.Windows[parent] and parent) or UI.ResolveRootWindow(parent) or parent
	local pScale  = UI.GetEffectiveParentScale(rootWin)
	local w = tonumber(opts.width) or 156
	local h = tonumber(opts.height) or 18
	WindowSetDimensions(name, w, h)
	WindowSetScale(name, pScale)

	UI.Anchor(
		name,
		opts.point or "topleft",
		opts.relativeTo or parent,
		opts.relativePoint or (opts.point or "topleft"),
		opts.x or 0,
		opts.y or 0
	)

	local minVal = tonumber(opts.min) or 0
	local maxVal = tonumber(opts.max) or 100
	if maxVal <= minVal then maxVal = minVal + 1 end
	local step   = tonumber(opts.step) or 1
	local initVal = QuantizeSliderValue(opts.value ~= nil and opts.value or minVal, minVal, maxVal, step)

	UI.Sliders[name] = {
		name         = name,
		parentWindow = parent,
		rootWindow   = rootWin,
		min          = minVal,
		max     = maxVal,
		step    = step,
		lastVal = initVal,
		tooltip = opts.tooltip,
		onSlide = opts.onSlide,
	}

	UI.SetSliderValue(name, initVal)
	UI.EnableParentInputChain(parent)
	return name
end

function UI.SetSliderValue(name, val)
	if not name or not DoesWindowNameExist(name) then return end
	local meta = UI.Sliders[name]
	if not meta then return end

	local cleanVal = QuantizeSliderValue(val, meta.min, meta.max, meta.step)
	meta.lastVal   = cleanVal
	local ratio    = math.max(0.0, math.min(1.0, (cleanVal - meta.min) / (meta.max - meta.min)))

	if SliderBarSetCurrentPosition then
		UI._SuppressSliderCallback = true
		pcall(SliderBarSetCurrentPosition, name, ratio)
		UI._SuppressSliderCallback = false
	end
end

function UI.GetSliderValue(name)
	local meta = name and UI.Sliders[name]
	if not meta then return 0 end
	if DoesWindowNameExist(name) and SliderBarGetCurrentPosition then
		local ratio = tonumber(SliderBarGetCurrentPosition(name)) or 0
		local raw   = meta.min + (meta.max - meta.min) * math.max(0.0, math.min(1.0, ratio))
		return QuantizeSliderValue(raw, meta.min, meta.max, meta.step)
	end
	return meta.lastVal or meta.min
end

function UI.OnSliderSlide(curPos)
	if UI._SuppressSliderCallback then return end
	local rawName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not rawName then return end

	local meta = UI.Sliders[rawName]
	if not meta and WindowGetParent then
		local parentName = WindowGetParent(rawName)
		if parentName then
			meta = UI.Sliders[parentName]
		end
	end
	if not meta then return end

	local ratio = nil
	if SliderBarGetCurrentPosition and DoesWindowNameExist(meta.name) then
		ratio = tonumber(SliderBarGetCurrentPosition(meta.name))
	end
	if ratio == nil then
		ratio = tonumber(curPos) or 0
	end
	ratio = math.max(0.0, math.min(1.0, ratio))

	local rawVal   = meta.min + (meta.max - meta.min) * ratio
	local cleanVal = QuantizeSliderValue(rawVal, meta.min, meta.max, meta.step)
	if cleanVal == meta.lastVal then
		return
	end
	meta.lastVal = cleanVal

	if type(meta.onSlide) == "function" then
		Artemis.SafeCall("SliderSlide:" .. meta.name, meta.onSlide, cleanVal, meta.name)
	end
end

function UI.OnSliderMouseOver()
	local rawName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not rawName then return end
	local meta = UI.Sliders[rawName]
	if not meta and WindowGetParent then
		local parentName = WindowGetParent(rawName)
		if parentName then
			meta = UI.Sliders[parentName]
		end
	end
	if meta and meta.tooltip and meta.tooltip ~= "" and Tooltips and Tooltips.CreateTextOnlyTooltip then
		Tooltips.CreateTextOnlyTooltip(meta.name, Artemis.W(meta.tooltip))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function UI.OnSliderMouseOverEnd()
	if Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
	end
end
