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
UI._WindowChildren = UI._WindowChildren or {}
UI._ExcludedLightInkCache      = UI._ExcludedLightInkCache or {}
UI._ExcludedLightInkCacheCount = UI._ExcludedLightInkCacheCount or 0
local EXCLUDED_LIGHT_INK_CACHE_MAX = 1024
UI._SuppressSliderCallback = false

function UI.EnsureWindowChildrenBucket(rootWin)
	if not rootWin or rootWin == "" or rootWin == "Root" then
		return nil
	end
	local bucket = UI._WindowChildren[rootWin]
	if not bucket then
		bucket = {
			cards    = {},
			dividers = {},
			labels   = {},
			buttons  = {},
			gauges   = {},
			edits    = {},
			sliders  = {},
		}
		UI._WindowChildren[rootWin] = bucket
	end
	return bucket
end

function UI.RegisterWindowChild(rootWin, kind, elemName)
	if not rootWin or rootWin == "" or rootWin == "Root" or not kind or not elemName then
		return
	end
	local bucket = UI.EnsureWindowChildrenBucket(rootWin)
	if bucket and bucket[kind] then
		bucket[kind][elemName] = true
	end
end

local function AttachChildAutoIndex(tbl, kind)
	if type(tbl) ~= "table" then return end
	if getmetatable(tbl) then return end
	setmetatable(tbl, {
		__newindex = function(t, k, v)
			rawset(t, k, v)
			if type(k) == "string" and type(v) == "table" then
				local rw = v.rootWindow or v.parentWindow
				if rw and rw ~= "" and rw ~= "Root" then
					if not UI.Windows[rw] and UI.ResolveRootWindow then
						rw = UI.ResolveRootWindow(rw) or rw
					end
					UI.RegisterWindowChild(rw, kind, k)
				end
			end
		end,
	})
end

AttachChildAutoIndex(UI.Cards,    "cards")
AttachChildAutoIndex(UI.Dividers, "dividers")
AttachChildAutoIndex(UI.Labels,   "labels")
AttachChildAutoIndex(UI.Buttons,  "buttons")
AttachChildAutoIndex(UI.Gauges,   "gauges")
AttachChildAutoIndex(UI.Edits,    "edits")
AttachChildAutoIndex(UI.Sliders,  "sliders")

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
	-- [BUG-572] Only *BG surfaces carry a $parentBGStripe child node
	if string.sub(winName, -2) == "BG" then
		local stripeWin = winName .. "Stripe"
		if DoesWindowNameExist(stripeWin) then
			if UI.IsExcludedFromLightInk(winName) then
				WindowSetShowing(stripeWin, false)
			elseif Artemis.Theme and Artemis.Theme.ApplyStripe then
				Artemis.Theme.ApplyStripe(winName, 1.0, colorTable.a)
			end
		end
	end
end

function UI.IsExcludedFromLightInk(winOrElemName)
	if type(winOrElemName) ~= "string" or winOrElemName == "" then
		return false
	end
	local cached = UI._ExcludedLightInkCache[winOrElemName]
	if cached ~= nil then
		return cached
	end
	local res = false
	if string.find(winOrElemName, "ArtemisObjHandleKeyword", 1, true) == 1 then
		res = false
	elseif string.find(winOrElemName, "ArtemisRunebookWindow", 1, true) == 1
		or string.find(winOrElemName, "ArtemisRunicAtlasWindow", 1, true) == 1
		or string.find(winOrElemName, "ArtemisJewelryBoxWindow", 1, true) == 1
		or string.find(winOrElemName, "ArtemisControlBar", 1, true) == 1
		or string.find(winOrElemName, "ArtemisSysMonTooltip", 1, true) == 1
		or string.find(winOrElemName, "ArtemisDebugConsoleLogCard", 1, true) == 1
		or string.find(winOrElemName, "ArtemisDebugConsoleLine", 1, true) == 1
		or string.find(winOrElemName, "MobileHealthBar_", 1, true) == 1
		or string.find(winOrElemName, "PetWindow", 1, true) == 1
		or string.find(winOrElemName, "MobilesOnScreenWindow", 1, true) == 1
		or string.find(winOrElemName, "MoSDock_", 1, true) == 1
		or string.find(winOrElemName, "ArtemisObjHandle", 1, true) == 1
		or string.find(winOrElemName, "ObjectHandleWindow", 1, true) == 1
		or string.find(winOrElemName, "OneOnReferee", 1, true) == 1
		or string.find(winOrElemName, "YellowDockspot", 1, true) == 1
		or string.find(winOrElemName, "GreyDockspot", 1, true) == 1
		or string.find(winOrElemName, "BlueDockspot", 1, true) == 1
		or string.find(winOrElemName, "RedDockspot", 1, true) == 1
		or string.find(winOrElemName, "GreenDockspot", 1, true) == 1
		or string.find(winOrElemName, "OrangeDockspot", 1, true) == 1
		or string.find(winOrElemName, "PaperdollWindow", 1, true) == 1
		or string.find(winOrElemName, "ContainerWindow_", 1, true) == 1
		or string.find(winOrElemName, "MapWindow", 1, true) == 1
		or string.find(winOrElemName, "ArtemisPlayerHUD", 1, true) == 1
		or string.find(winOrElemName, "TargetWindow", 1, true) == 1
		or string.find(winOrElemName, "ChatWindow", 1, true) == 1
		or string.find(winOrElemName, "ArtemisPartyDockWindow", 1, true) == 1
		or string.find(winOrElemName, "PartyHealthBar_", 1, true) == 1
		or string.find(winOrElemName, "ArtemisTacticalFocusHUD", 1, true) == 1
		or (string.find(winOrElemName, "CourseMapWindow", 1, true) == 1 and string.find(winOrElemName, "TitleLbl", 1, true) ~= nil) then
		res = true
	end
	if UI._ExcludedLightInkCacheCount >= EXCLUDED_LIGHT_INK_CACHE_MAX then
		UI._ExcludedLightInkCache = {}
		UI._ExcludedLightInkCacheCount = 0
	end
	UI._ExcludedLightInkCache[winOrElemName] = res
	UI._ExcludedLightInkCacheCount = UI._ExcludedLightInkCacheCount + 1
	return res
end

function UI.IsLightTheme()
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	return theme.IsLightTheme == true
end

function UI.ResolveSurfaceColor(elemName, rawCol, fallbackCol, isBorder, roleHint)
	local col = rawCol or fallbackCol
	if not col or UI.IsExcludedFromLightInk(elemName) then
		return col
	end
	if rawCol and Artemis.Theme then
		if isBorder and Artemis.Theme.AdaptBorderColor then
			return Artemis.Theme.AdaptBorderColor(rawCol)
		elseif not isBorder and Artemis.Theme.AdaptSurfaceColor then
			return Artemis.Theme.AdaptSurfaceColor(rawCol, roleHint)
		end
	end
	return col
end

function UI.ResolveEffectiveSurfaceBg(labelName)
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local lMeta = labelName and UI.Labels and UI.Labels[labelName]
	local cur = lMeta and lMeta.parentWindow
	local guard = 0
	while cur and cur ~= "Root" and guard < 6 do
		guard = guard + 1
		if UI.Buttons and UI.Buttons[cur] then
			local bMeta = UI.Buttons[cur]
			if type(bMeta.bg) == "table" and bMeta.bg.r ~= nil and (tonumber(bMeta.bg.a) or 1.0) > 0.15 then
				return bMeta.bg
			end
			cur = bMeta.parentWindow
		elseif UI.Cards and UI.Cards[cur] then
			local cMeta = UI.Cards[cur]
			if type(cMeta.bg) == "table" and cMeta.bg.r ~= nil and (tonumber(cMeta.bg.a) or 1.0) > 0.15 then
				return cMeta.bg
			end
			cur = cMeta.parentWindow
		elseif UI.Windows and UI.Windows[cur] then
			local wMeta = UI.Windows[cur]
			if type(wMeta.bg) == "table" and wMeta.bg.r ~= nil then
				return wMeta.bg
			end
			return theme.WindowBG
		else
			break
		end
	end
	return theme.CardBG or theme.WindowBG
end

function UI.ResolveTextColor(labelName, colorTable)
	local base = colorTable or { r = 241, g = 245, b = 249 }
	if UI.IsExcludedFromLightInk(labelName) then
		return base
	end
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local surfBg = UI.ResolveEffectiveSurfaceBg(labelName)
	if Artemis.Theme and Artemis.Theme.AdaptColor and (theme.IsLightTheme or surfBg ~= nil) then
		return Artemis.Theme.AdaptColor(base, surfBg)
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
			return Artemis.Theme.AdaptColor(meta.textColor, meta.bg)
		end
		if st == "primary" then
			return theme.BtnTextPrimary or { r = 28, g = 10, b = 0 }
		end
		return theme.BtnTextNormal or { r = 38, g = 18, b = 4 }
	end
	return (meta and meta.textColor) or { r = 240, g = 245, b = 255 }
end

UI._LabelColorKey = UI._LabelColorKey or {}

-- [BUG-208] Purge cached label color keys when a window or widget is (re)created after DestroyWindow,
-- because newly instantiated C++ <Label> nodes start with XML default white and would otherwise skip
-- LabelSetTextColor when the cached RGB matches the previous instance.
function UI.InvalidateLabelColorCache(prefix)
	if not prefix or prefix == "" then return end
	local pLen = #prefix
	if UI._LabelColorKey then
		UI._LabelColorKey[prefix] = nil
		for k in pairs(UI._LabelColorKey) do
			if type(k) == "string" and #k >= pLen and string.sub(k, 1, pLen) == prefix then
				UI._LabelColorKey[k] = nil
			end
		end
	end
	local bucket = UI._WindowChildren and UI._WindowChildren[prefix]
	if bucket then
		for lblName in pairs(bucket.labels) do
			local lm = UI.Labels[lblName]
			if lm then
				lm._lastSetStr  = nil
				lm._lastSetWStr = nil
			end
			if UI._LabelColorKey then
				UI._LabelColorKey[lblName] = nil
			end
		end
		for btnName in pairs(bucket.buttons) do
			if UI._LabelColorKey then
				UI._LabelColorKey[btnName .. "Label"] = nil
				UI._LabelColorKey[btnName .. "Arrow"] = nil
			end
		end
		for gName in pairs(bucket.gauges) do
			local gm = UI.Gauges[gName]
			if gm then
				gm._lastFillW      = nil
				gm._lastFillH      = nil
				gm._lastFillColKey = nil
				gm._lastRightStr   = nil
				gm._lastRightWStr  = nil
				gm._lastLeftStr    = nil
				gm._lastLeftWStr   = nil
			end
			if UI._LabelColorKey then
				UI._LabelColorKey[gName .. "LeftText"]  = nil
				UI._LabelColorKey[gName .. "RightText"] = nil
			end
		end
	else
		if UI.Labels then
			for lblName, lm in pairs(UI.Labels) do
				if type(lblName) == "string" and #lblName >= pLen and string.sub(lblName, 1, pLen) == prefix and lm then
					lm._lastSetStr  = nil
					lm._lastSetWStr = nil
				end
			end
		end
		if UI.Gauges then
			for gName, gm in pairs(UI.Gauges) do
				if type(gName) == "string" and #gName >= pLen and string.sub(gName, 1, pLen) == prefix and gm then
					gm._lastFillW      = nil
					gm._lastFillH      = nil
					gm._lastFillColKey = nil
					gm._lastRightStr   = nil
					gm._lastRightWStr  = nil
					gm._lastLeftStr    = nil
					gm._lastLeftWStr   = nil
				end
			end
		end
	end
end

-- [BUG-057] UOSA C++ TextRenderer::SetDefaultColor does not update dynamic glyph vertex pages [ebx+0x60],
-- and Label::SetText early-returns on identical text. When color changes (or forceRebuild == true),
-- nudge RGB by +-1 AND bounce LabelSetText(L"" -> curW) so [ebx+0x60] rebuilds with the new color.
function UI.ForceLabelColor(lblName, r, g, b, forceRebuild)
	if not lblName or not DoesWindowNameExist(lblName) then return end
	local rr = math.max(0, math.min(255, math.floor((tonumber(r) or 240) + 0.5)))
	local gg = math.max(0, math.min(255, math.floor((tonumber(g) or 245) + 0.5)))
	local bb = math.max(0, math.min(255, math.floor((tonumber(b) or 255) + 0.5)))
	local cKey = rr * 65536 + gg * 256 + bb
	local changed = (UI._LabelColorKey[lblName] ~= cKey)
	if not changed and not forceRebuild then
		return
	end
	UI._LabelColorKey[lblName] = cKey
	local nr = (rr > 0) and (rr - 1) or (rr + 1)
	LabelSetTextColor(lblName, nr, gg, bb)
	LabelSetTextColor(lblName, rr, gg, bb)
	if LabelGetText then
		local curW = LabelGetText(lblName)
		if curW and curW ~= L"" then
			LabelSetText(lblName, L"")
			LabelSetText(lblName, curW)
		end
	end
end

-- BUG-008 & BUG-057: Route button label color updates through UI.ForceLabelColor
function UI.ApplyButtonTextColor(btnName, meta, forceNudge, explicitColor, forceRebuild)
	if not btnName then return end
	local lbl = btnName .. "Label"
	if not DoesWindowNameExist(lbl) then return end
	if meta and (meta.strikethrough or meta.isIconButton or meta.isCloseIconBtn) then return end
	local tc = explicitColor or UI.ResolveButtonTextColor(btnName, meta)
	UI.ForceLabelColor(lbl, tc and tc.r or 240, tc and tc.g or 245, tc and tc.b or 255, forceRebuild == true)
end

function UI.RefreshWindowButtonColors(winName, forceNudge)
	if not winName or not UI.Buttons then return end
	local bucket = UI._WindowChildren and UI._WindowChildren[winName]
	if bucket then
		for btnName in pairs(bucket.buttons) do
			local bMeta = UI.Buttons[btnName]
			if bMeta and DoesWindowNameExist(btnName) then
				if bMeta.noStripe and DoesWindowNameExist(btnName .. "BGStripe") then
					WindowSetShowing(btnName .. "BGStripe", false)
				end
				if not bMeta.strikethrough and not bMeta.isIconButton and not bMeta.isCloseIconBtn then
					UI.ApplyButtonTextColor(btnName, bMeta, forceNudge ~= false, nil, forceNudge ~= false)
				end
			end
		end
		return
	end
	for btnName, bMeta in pairs(UI.Buttons) do
		if bMeta and (bMeta.rootWindow == winName or bMeta.parentWindow == winName) and DoesWindowNameExist(btnName) then
			if bMeta.noStripe and DoesWindowNameExist(btnName .. "BGStripe") then
				WindowSetShowing(btnName .. "BGStripe", false)
			end
			if not bMeta.strikethrough and not bMeta.isIconButton and not bMeta.isCloseIconBtn then
				UI.ApplyButtonTextColor(btnName, bMeta, forceNudge ~= false, nil, forceNudge ~= false)
			end
		end
	end
end

function UI.ApplyTextColor(labelName, colorTable, forceRebuild)
	if not labelName or not colorTable or not DoesWindowNameExist(labelName) then
		return
	end
	local c = UI.ResolveTextColor(labelName, colorTable)
	UI.ForceLabelColor(labelName, c.r or 240, c.g or 245, c.b or 250, forceRebuild == true)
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

	if meta.hasInlineIcon then
		local iconElem = btnName .. "Icon"
		local iconSz   = tonumber(meta.iconSize) or 18
		local iconGap  = tonumber(meta.iconGap) or 6
		if DoesWindowNameExist(iconElem) then
			WindowSetDimensions(iconElem, iconSz, iconSz)
			WindowSetScale(iconElem, pScale)
		end
		if meta.iconOnly then
			if DoesWindowNameExist(iconElem) then
				WindowClearAnchors(iconElem)
				WindowAddAnchor(iconElem, "center", btnName, "center", 0, 0)
			end
			WindowSetShowing(lbl, false)
			return
		end

		WindowSetShowing(lbl, true)
		WindowSetScale(lbl, sc * pScale)
		if LabelSetTextAlign then
			LabelSetTextAlign(lbl, "left")
		end

		-- Measure exact C++ glyph width inside an unclipped temporary box first so text never truncates
		local dispText = (meta._cleanDisplayText ~= nil) and meta._cleanDisplayText or (meta.rawText or "")
		local wStr = (meta._cleanDisplayText ~= nil and Artemis.W_Raw) and Artemis.W_Raw(dispText) or Artemis.W(dispText)
		local _, _, pixH = UI.ResolveCrispFont(meta.font, btnName)
		pixH = tonumber(pixH) or 18
		local unscaledH = math.max(20, math.floor(bh / sc + 0.5))
		WindowSetDimensions(lbl, 480, unscaledH)
		LabelSetText(lbl, wStr)

		local rawW = LabelGetTextDimensions and tonumber((LabelGetTextDimensions(lbl))) or 0
		local textPxW = 0
		if rawW and rawW > 1 then
			textPxW = math.ceil(rawW * sc)
		elseif wStr and wstring and wstring.len then
			local n = wstring.len(wStr) or 0
			local units = 0
			for i = 1, n do
				local cp = wstring.byte(wStr, i) or 0
				units = units + ((cp >= 0x20 and cp <= 0x7E) and 1.0 or 1.9)
			end
			textPxW = math.ceil(units * 8.8 * sc)
		end

		local padRight = meta.rightArrow and 22 or 4
		local minLeftPad = (meta.align == "left") and (tonumber(meta.iconPadLeft) or 8) or 4
		local maxAvail = math.max(12, bw - minLeftPad - iconSz - iconGap - padRight)
		if meta.autoShrinkFont == true and textPxW > maxAvail then
			local minSc = tonumber(meta.minFontScale) or 0.64
			local fitSc
			if rawW and rawW > 1 then
				fitSc = math.max(minSc, math.floor((maxAvail / rawW) * 100) / 100)
			else
				fitSc = math.max(minSc, math.floor((sc * (maxAvail / math.max(1, textPxW))) * 100) / 100)
			end
			if fitSc < sc then
				sc = fitSc
				WindowSetScale(lbl, sc * pScale)
				if rawW and rawW > 1 then
					textPxW = math.ceil(rawW * sc)
				else
					textPxW = math.min(maxAvail, math.ceil(textPxW * (sc / (tonumber(meta.fontScale) or UI.DEFAULT_BUTTON_SCALE))))
				end
			end
		end

		local iconX
		if meta.align == "left" then
			iconX = tonumber(meta.iconPadLeft) or 8
		else
			-- Center the [Icon + Gap + Text] group symmetrically inside the button (左右中央)
			local innerW = math.max(16, bw - (meta.rightArrow and 18 or 0))
			local groupW = iconSz + iconGap + textPxW
			iconX = math.max(4, math.floor((innerW - groupW) * 0.5 + 0.5))
		end
		local lx = (not meta._autoLeadSym and tonumber(meta.labelX)) or (iconX + iconSz + iconGap)
		-- BUG-381: Align vertical center identically to regular buttons (pixH * sc) so text matches icon/divider midline
		local ly
		if (not meta._autoLeadSym) and meta.labelY ~= nil then
			ly = tonumber(meta.labelY)
		else
			ly = math.max(1, math.floor((bh - (pixH * sc)) * 0.5 + 0.5))
		end

		if DoesWindowNameExist(iconElem) then
			local iconOffY = tonumber(meta.iconOffsetY) or 0
			WindowClearAnchors(iconElem)
			WindowAddAnchor(iconElem, "left", btnName, "left", iconX, iconOffY)
		end

		local availPxW = math.max(12, bw - lx - padRight)
		local boxH = math.max(20, math.ceil((bh - ly + 2) / sc))
		WindowSetDimensions(lbl, math.ceil((availPxW + 2) / sc), boxH)
		WindowClearAnchors(lbl)
		WindowAddAnchor(lbl, "topleft", btnName, "topleft", lx, ly)
		LabelSetText(lbl, wStr)
		return
	end

	if LabelSetTextAlign then
		LabelSetTextAlign(lbl, meta.align or "center")
	end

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
		padRight = meta.rightArrow and 22 or ((meta.align == "left") and 4 or 2)
	else
		lx = lx or 2
		ly = ly or 2
		if meta.rightArrow then padRight = 22 end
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
	-- Compatibility mode: UI.FitTextToWidth(lblName, textOrWString, maxW, maxScale, minScale)
	if type(textUtf8) == "string" and textUtf8 ~= "" and DoesWindowNameExist and DoesWindowNameExist(textUtf8)
		and (UI.Labels[textUtf8] ~= nil or type(fontSpec) == "wstring" or (tonumber(fontScale) or 0) > 10) then
		local lblName  = textUtf8
		local meta     = UI.Labels[lblName]
		local rawStr   = (type(fontSpec) == "wstring" and ((Artemis.S and Artemis.S(fontSpec)) or WStringToString(fontSpec)))
			or tostring(fontSpec or (meta and meta.rawText) or "")
		if rawStr == "" then return "" end
		local budgetPx = math.floor(tonumber(fontScale) or (meta and tonumber(meta.width)) or 200)
		local hiScale  = tonumber(maxWidthPx) or (meta and tonumber(meta.fontScale)) or UI.DEFAULT_LABEL_SCALE
		local loScale  = tonumber(suffix) or math.max(0.54, hiScale * 0.75)
		if loScale > hiScale then loScale = hiScale end
		local fSpec    = (meta and meta.font) or "UO_Chat_UMEGOTHIC_13pt"
		local resolvedFont, lineSp, _, halfPx = UI.ResolveCrispFont(fSpec, nil)
		resolvedFont   = resolvedFont or "UO_DefaultText"

		local fullW    = Artemis.W(rawStr)
		local chosenSc = hiScale
		if MeasureCandidateWidthPx(fullW, resolvedFont, lineSp, halfPx, hiScale) > (budgetPx - 2) then
			local stepSc = hiScale
			while stepSc > loScale do
				stepSc = math.max(loScale, stepSc - 0.02)
				if MeasureCandidateWidthPx(fullW, resolvedFont, lineSp, halfPx, stepSc) <= (budgetPx - 2) then
					chosenSc = stepSc
					break
				end
				chosenSc = stepSc
			end
		end

		local fitted = rawStr
		if MeasureCandidateWidthPx(fullW, resolvedFont, lineSp, halfPx, chosenSc) > (budgetPx - 2) then
			fitted = UI.FitTextToWidth(rawStr, resolvedFont, chosenSc, budgetPx, "..")
		end

		local rootWin = (meta and meta.rootWindow) or UI.ResolveRootWindow(lblName) or "Root"
		local pScale  = UI.GetEffectiveParentScale(rootWin)
		local hPx     = (meta and tonumber(meta.height)) or 22
		WindowSetDimensions(lblName, math.floor(budgetPx / chosenSc + 0.5), math.floor(hPx / chosenSc + 0.5))
		WindowSetScale(lblName, pScale * chosenSc)
		if LabelSetWordWrap then
			pcall(LabelSetWordWrap, lblName, false)
		end
		LabelSetText(lblName, Artemis.W(fitted))
		if meta then
			meta.rawText      = fitted
			meta._lastSetStr  = nil
			meta._lastSetWStr = nil
		end
		return fitted
	end

	local s = tostring(textUtf8 or "")
	if s == "" then return "" end
	local budget = math.floor(tonumber(maxWidthPx) or 200)
	if budget <= 12 then return "" end
	local sc = tonumber(fontScale) or 1.0
	local sfx = suffix or ".."
	local resolvedFont, lineSp, _, halfPx = UI.ResolveCrispFont(fontSpec or "UO_Chat_UMEGOTHIC_13pt", nil)
	resolvedFont = resolvedFont or "UO_DefaultText"

	local langTag = (Artemis.Locale and Artemis.Locale.GetLang and Artemis.Locale.GetLang()) or "ja"
	local cacheKey = langTag .. "|" .. resolvedFont .. "|" .. tostring(math.floor(sc * 100 + 0.5)) .. "|" .. tostring(budget) .. "|" .. sfx .. "|" .. s
	local cached = UI._FitTextCache[cacheKey]
	if cached ~= nil then
		return cached
	end

	local trStr = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish() and Artemis.Locale.Translate)
		and Artemis.Locale.Translate(s, true) or s
	local fullW = (Artemis.W_Raw and Artemis.W_Raw(trStr)) or Artemis.W(s)
	local totalLen = (wstring and wstring.len and wstring.len(fullW)) or 0
	if totalLen <= 0 then
		return trStr
	end

	local result = trStr
	if MeasureCandidateWidthPx(fullW, resolvedFont, lineSp, halfPx, sc) > (budget - 2) then
		local sfxW = (Artemis.W_Raw and Artemis.W_Raw(sfx)) or Artemis.W(sfx)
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

-- BUG-422: Raw anchor helper used internally by UI.Anchor and ApplyLabelLeadSymbol
-- so lead-symbol +shiftX positioning never mutates or drifts meta.baseX / meta.baseY.
local function ApplyAnchorRaw(winName, point, relativeTo, relativePoint, x, y)
	if not winName or not DoesWindowNameExist(winName) then
		return
	end
	local pt = point or "topleft"
	WindowClearAnchors(winName)
	WindowAddAnchor(
		winName,
		pt,
		relativeTo or "Root",
		relativePoint or pt,
		tonumber(x) or 0,
		tonumber(y) or 0
	)
end

function UI.Anchor(winName, point, relativeTo, relativePoint, x, y)
	if not winName or not DoesWindowNameExist(winName) then
		return
	end
	local ax    = tonumber(x) or 0
	local ay    = tonumber(y) or 0
	local pt    = point or "topleft"
	local rel   = relativeTo or "Root"
	local relPt = relativePoint or pt
	local meta  = UI.Labels and UI.Labels[winName]
	if meta then
		meta.point         = pt
		meta.relativeTo    = rel
		meta.relativePoint = relPt
		meta.baseX         = ax
		meta.baseY         = ay
		if meta._autoLeadSym ~= nil then
			ApplyAnchorRaw(winName, pt, rel, relPt, ax + (meta._autoLeadShiftX or 15), ay)
			return
		end
	end
	ApplyAnchorRaw(winName, pt, rel, relPt, ax, ay)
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

	local wasCreated = not DoesWindowNameExist(name)
	if wasCreated then
		UI.InvalidateLabelColorCache(name)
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

	-- [BUG-052] Optional popable control (false keeps docked sibling bars at unified Z-order)
	if opts.popable ~= nil and WindowSetPopable then
		pcall(WindowSetPopable, name, opts.popable == true)
	end

	local w = tonumber(opts.width) or 300
	local h = tonumber(opts.height) or 120
	WindowSetDimensions(name, w, h)

	local movable = (opts.movable ~= false)
	WindowSetMovable(name, movable)

	local isExcluded = UI.IsExcludedFromLightInk(name)
	local theme = isExcluded and {} or ((Artemis.Config and Artemis.Config.Theme) or {})
	local winBg = UI.ResolveSurfaceColor(name, opts.bg, theme.WindowBG or { r = 12, g = 15, b = 20, a = 0.92 }, false)
	local winBdr = UI.ResolveSurfaceColor(name, opts.border, theme.WindowBorder or { r = 72, g = 84, b = 102, a = 0.95 }, true)
	UI.ApplyStyle(name .. "BG", winBg)
	UI.ApplyStyle(name .. "Border", winBdr)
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

	if savedX ~= nil and savedY ~= nil and savedX >= -2000 and savedX < 4000 and savedY >= -1500 and savedY < 3000 then
		if not (Artemis and Artemis.UILock) then
			local scale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
			local screenW = (SystemData and SystemData.screenResolution and SystemData.screenResolution.x and SystemData.screenResolution.x > 100) and (SystemData.screenResolution.x / scale) or 1920
			local screenH = (SystemData and SystemData.screenResolution and SystemData.screenResolution.y and SystemData.screenResolution.y > 100) and (SystemData.screenResolution.y / scale) or 1080
			local effRatio = (initScale and initScale > 0) and (initScale / scale) or 1.0
			local effW = w * effRatio
			local effH = h * effRatio
			if Artemis and Artemis.ClampToScreen == true then
				if savedX < 0 then savedX = 0 end
				if savedY < 0 then savedY = 0 end
				if savedX + effW > screenW then savedX = math.max(0, math.floor(screenW - effW + 0.5)) end
				if savedY + effH > screenH then savedY = math.max(0, math.floor(screenH - effH + 0.5)) end
			else
				local minGrab = 48
				if savedX + effW < minGrab then savedX = math.floor(minGrab - effW + 0.5) end
				if savedX > screenW - minGrab then savedX = math.floor(screenW - minGrab + 0.5) end
				if savedY + effH < minGrab then savedY = math.floor(minGrab - effH + 0.5) end
				if savedY > screenH - minGrab then savedY = math.floor(screenH - minGrab + 0.5) end
			end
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
		bg              = winBg,
		border          = winBdr,
		rawBg           = opts.bg,
		rawBorder       = opts.border,
		hasCustomBg     = (opts.bg ~= nil),
		hasCustomBorder = (opts.border ~= nil),
		isFlatNav       = (opts.flatNav == true),
		rightArrow      = (opts.rightArrow == true),
		noStripe        = (opts.noStripe == true or opts.flatNav == true),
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
		onCtrlWheel     = opts.onCtrlWheel,
		onShutdown      = opts.onShutdown,
		isScaleLocked   = opts.isScaleLocked,
	}
	UI.EnsureWindowChildrenBucket(name)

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

	local bucket = UI._WindowChildren and UI._WindowChildren[winName]
	if bucket then
		for cardName in pairs(bucket.cards) do
			if UI.Cards[cardName] and DoesWindowNameExist(cardName) then
				WindowSetScale(cardName, s)
			end
		end
		for divName in pairs(bucket.dividers) do
			if UI.Dividers[divName] and DoesWindowNameExist(divName) then
				WindowSetScale(divName, s)
			end
		end
		for slName in pairs(bucket.sliders) do
			if UI.Sliders[slName] and DoesWindowNameExist(slName) then
				WindowSetScale(slName, s)
			end
		end
		for inputName in pairs(bucket.edits) do
			local meta = UI.Edits[inputName]
			if meta and meta.boxName and DoesWindowNameExist(meta.boxName) then
				WindowSetScale(meta.boxName, s)
				if meta.fontScale and DoesWindowNameExist(inputName) then
					WindowSetScale(inputName, s * (tonumber(meta.fontScale) or 1.0))
				end
			end
		end
		for lblName in pairs(bucket.labels) do
			local meta = UI.Labels[lblName]
			if meta and DoesWindowNameExist(lblName) then
				local sc = tonumber(meta.fontScale) or UI.DEFAULT_LABEL_SCALE
				WindowSetScale(lblName, sc * s)
			end
		end
		for btnName in pairs(bucket.buttons) do
			local meta = UI.Buttons[btnName]
			if meta and DoesWindowNameExist(btnName) then
				WindowSetScale(btnName, s)
				if not meta.isIconButton and DoesWindowNameExist(btnName .. "Label") then
					UI.PositionButtonLabel(btnName, meta)
					if not meta.strikethrough then
						UI.ApplyButtonTextColor(btnName, meta, false, nil, false)
					end
				end
			end
		end
		for gName in pairs(bucket.gauges) do
			local meta = UI.Gauges[gName]
			if meta and DoesWindowNameExist(gName) then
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
		return
	end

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
		for inputName, meta in pairs(UI.Edits) do
			if meta and meta.boxName and DoesWindowNameExist(meta.boxName) and matchesRoot(meta) then
				WindowSetScale(meta.boxName, s)
				if meta.fontScale and DoesWindowNameExist(inputName) then
					WindowSetScale(inputName, s * (tonumber(meta.fontScale) or 1.0))
				end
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
						UI.ApplyButtonTextColor(btnName, meta, false, nil, false)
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
		if ux >= -2000 and ux < 4000 and uy >= -1500 and uy < 3000 then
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
	UI.RefreshWindowButtonColors(winName, true)
	meta._inOnShown = false
end

function UI.OnWindowHidden()
	local winName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not winName then return end
	if UI.BlurWindowEditBoxes then
		UI.BlurWindowEditBoxes(winName)
	end
	local meta = UI.Windows and UI.Windows[winName]
	if not meta or meta._inOnHidden then return end
	meta._inOnHidden = true
	if type(meta.onHidden) == "function" then
		Artemis.SafeCall("WindowHidden:" .. winName, meta.onHidden, winName)
	end
	meta._inOnHidden = false
end

-- [BUG-572] Complete cleanup of UIBuilder metadata, closures, color keys & window registries on window destruction
function UI.CleanupWindowRecords(winPrefix)
	if type(winPrefix) ~= "string" or winPrefix == "" or winPrefix == "Root" then
		return
	end
	if UI.BlurWindowEditBoxes then
		UI.BlurWindowEditBoxes(winPrefix)
	end

	local pLen = string.len(winPrefix)
	local removedCards = {}

	local function matchesTarget(elemKey, meta)
		if type(elemKey) == "string" and string.len(elemKey) >= pLen and string.sub(elemKey, 1, pLen) == winPrefix then
			return true
		end
		if type(meta) == "table" then
			if meta.rootWindow == winPrefix or meta.parentWindow == winPrefix or meta.parent == winPrefix then
				return true
			end
			if meta.parentWindow and removedCards[meta.parentWindow] then
				return true
			end
			if meta.boxName and string.len(meta.boxName) >= pLen and string.sub(meta.boxName, 1, pLen) == winPrefix then
				return true
			end
		end
		return false
	end

	local bucket = UI._WindowChildren and UI._WindowChildren[winPrefix]
	if bucket then
		for cardName in pairs(bucket.cards) do
			removedCards[cardName] = true
			UI.Cards[cardName] = nil
		end
		for divName in pairs(bucket.dividers) do
			UI.Dividers[divName] = nil
		end
		for slName in pairs(bucket.sliders) do
			UI.Sliders[slName] = nil
		end
		for inputName in pairs(bucket.edits) do
			UI.Edits[inputName] = nil
		end
		for lblName in pairs(bucket.labels) do
			UI.Labels[lblName] = nil
			if UI._LabelColorKey then
				UI._LabelColorKey[lblName] = nil
			end
		end
		for btnName in pairs(bucket.buttons) do
			UI.Buttons[btnName] = nil
			if UI._LabelColorKey then
				UI._LabelColorKey[btnName .. "Label"] = nil
				UI._LabelColorKey[btnName .. "Arrow"] = nil
			end
			if UI._PendingButtonClick and UI._PendingButtonClick.name == btnName then
				UI._PendingButtonClick = nil
			end
			if UI._LastButtonDblClk and UI._LastButtonDblClk.name == btnName then
				UI._LastButtonDblClk = nil
			end
		end
		for gName in pairs(bucket.gauges) do
			UI.Gauges[gName] = nil
			if UI._LabelColorKey then
				UI._LabelColorKey[gName .. "LeftText"]  = nil
				UI._LabelColorKey[gName .. "RightText"] = nil
			end
		end
		UI._WindowChildren[winPrefix] = nil
	end

	-- Sweep any prefix-matched or sub-card-matched records (including non-ArtemisWindowTemplate or sub-panel calls)
	if UI.Cards then
		for cardName, meta in pairs(UI.Cards) do
			if matchesTarget(cardName, meta) then
				removedCards[cardName] = true
				if meta and meta.rootWindow and UI._WindowChildren[meta.rootWindow] then
					UI._WindowChildren[meta.rootWindow].cards[cardName] = nil
				end
				UI.Cards[cardName] = nil
			end
		end
	end
	if UI.Dividers then
		for divName, meta in pairs(UI.Dividers) do
			if matchesTarget(divName, meta) then
				if meta and meta.rootWindow and UI._WindowChildren[meta.rootWindow] then
					UI._WindowChildren[meta.rootWindow].dividers[divName] = nil
				end
				UI.Dividers[divName] = nil
			end
		end
	end
	if UI.Sliders then
		for slName, meta in pairs(UI.Sliders) do
			if matchesTarget(slName, meta) then
				if meta and meta.rootWindow and UI._WindowChildren[meta.rootWindow] then
					UI._WindowChildren[meta.rootWindow].sliders[slName] = nil
				end
				UI.Sliders[slName] = nil
			end
		end
	end
	if UI.Edits then
		for inputName, meta in pairs(UI.Edits) do
			if matchesTarget(inputName, meta) then
				if meta and meta.rootWindow and UI._WindowChildren[meta.rootWindow] then
					UI._WindowChildren[meta.rootWindow].edits[inputName] = nil
				end
				UI.Edits[inputName] = nil
			end
		end
	end
	if UI.Labels then
		for lblName, meta in pairs(UI.Labels) do
			if matchesTarget(lblName, meta) then
				if meta and meta.rootWindow and UI._WindowChildren[meta.rootWindow] then
					UI._WindowChildren[meta.rootWindow].labels[lblName] = nil
				end
				UI.Labels[lblName] = nil
				if UI._LabelColorKey then
					UI._LabelColorKey[lblName] = nil
				end
			end
		end
	end
	if UI.Buttons then
		for btnName, meta in pairs(UI.Buttons) do
			if matchesTarget(btnName, meta) then
				if meta and meta.rootWindow and UI._WindowChildren[meta.rootWindow] then
					UI._WindowChildren[meta.rootWindow].buttons[btnName] = nil
				end
				UI.Buttons[btnName] = nil
				if UI._LabelColorKey then
					UI._LabelColorKey[btnName .. "Label"] = nil
					UI._LabelColorKey[btnName .. "Arrow"] = nil
				end
				if UI._PendingButtonClick and UI._PendingButtonClick.name == btnName then
					UI._PendingButtonClick = nil
				end
				if UI._LastButtonDblClk and UI._LastButtonDblClk.name == btnName then
					UI._LastButtonDblClk = nil
				end
			end
		end
	end
	if UI.Gauges then
		for gName, meta in pairs(UI.Gauges) do
			if matchesTarget(gName, meta) then
				if meta and meta.rootWindow and UI._WindowChildren[meta.rootWindow] then
					UI._WindowChildren[meta.rootWindow].gauges[gName] = nil
				end
				UI.Gauges[gName] = nil
				if UI._LabelColorKey then
					UI._LabelColorKey[gName .. "LeftText"]  = nil
					UI._LabelColorKey[gName .. "RightText"] = nil
				end
			end
		end
	end
	if UI.Windows then
		UI.Windows[winPrefix] = nil
		for wName in pairs(UI.Windows) do
			if type(wName) == "string" and string.len(wName) >= pLen and string.sub(wName, 1, pLen) == winPrefix then
				UI.Windows[wName] = nil
				if UI._WindowChildren then
					UI._WindowChildren[wName] = nil
				end
			end
		end
	end
	if UI._LabelColorKey then
		UI._LabelColorKey[winPrefix] = nil
		for k in pairs(UI._LabelColorKey) do
			if type(k) == "string" and string.len(k) >= pLen and string.sub(k, 1, pLen) == winPrefix then
				UI._LabelColorKey[k] = nil
			end
		end
	end
	if UI._ExcludedLightInkCache then
		for k in pairs(UI._ExcludedLightInkCache) do
			if type(k) == "string" and string.len(k) >= pLen and string.sub(k, 1, pLen) == winPrefix then
				UI._ExcludedLightInkCache[k] = nil
				UI._ExcludedLightInkCacheCount = math.max(0, (UI._ExcludedLightInkCacheCount or 1) - 1)
			end
		end
	end
	if UI._LastEditBoxClick and UI._LastEditBoxClick.root == winPrefix then
		UI._LastEditBoxClick = nil
	end
	if UI._LastCardDblClk and removedCards[UI._LastCardDblClk.name] then
		UI._LastCardDblClk = nil
	end

	if SnapUtils then
		if SnapUtils.SnappableWindows then
			SnapUtils.SnappableWindows[winPrefix] = nil
		end
		if SnapUtils.CurWindow == winPrefix then
			SnapUtils.CurWindow = nil
		end
	end
	if WindowUtils then
		if WindowUtils.openWindows then
			WindowUtils.openWindows[winPrefix] = nil
		end
		if WindowUtils.trackSize then
			WindowUtils.trackSize[winPrefix] = nil
		end
	end
	if Interface then
		if Interface.DestroyWindowOnClose then
			Interface.DestroyWindowOnClose[winPrefix] = nil
		end
		if Interface.OnCloseCallBack then
			Interface.OnCloseCallBack[winPrefix] = nil
		end
	end
end

function UI.OnWindowShutdown()
	if Interface and Interface.IsShuttingDown then
		return
	end
	local winName = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not winName or winName == "" then
		return
	end
	local meta = UI.Windows and UI.Windows[winName]
	if meta and type(meta.onShutdown) == "function" then
		local fn = meta.onShutdown
		meta.onShutdown = nil
		Artemis.SafeCall("WindowShutdown:" .. winName, fn, winName)
	end
	UI.CleanupWindowRecords(winName)
end

function UI.DestroyWindow(winName)
	if type(winName) ~= "string" or winName == "" then
		return
	end
	local meta = UI.Windows and UI.Windows[winName]
	if meta and type(meta.onShutdown) == "function" then
		local fn = meta.onShutdown
		meta.onShutdown = nil
		Artemis.SafeCall("WindowShutdown:" .. winName, fn, winName)
	end
	UI.CleanupWindowRecords(winName)
	if DestroyWindow and (not DoesWindowNameExist or DoesWindowNameExist(winName)) then
		DestroyWindow(winName)
	end
end

function UI.OnWindowLButtonDown(flags, x, y)
	local winName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not winName then return end
	local nowT = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local curMX = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.x)) or 0
	local curMY = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y)) or 0
	-- BUG-369: Clicking a child EditBox bubbles OnLButtonDown to the parent window in UOSA.
	-- Never blur the clicked EditBox or start dragging the window when the click targets an EditBox.
	local lastEdit = UI._LastEditBoxClick
	if lastEdit and lastEdit.time and math.abs(nowT - lastEdit.time) < 0.08
		and math.abs(curMX - (lastEdit.mouseX or curMX)) <= 3
		and math.abs(curMY - (lastEdit.mouseY or curMY)) <= 3 then
		return
	end
	if UI.IsMouseInsideAnyEditBox then
		local insideEdit, hitInput = UI.IsMouseInsideAnyEditBox(winName)
		if insideEdit then
			if UI.BlurAllEditBoxes then
				UI.BlurAllEditBoxes(true, hitInput)
			end
			if hitInput and DoesWindowNameExist(hitInput) and WindowAssignFocus then
				if (type(WindowHasFocus) ~= "function") or (WindowHasFocus(hitInput) ~= true) then
					pcall(WindowAssignFocus, hitInput, true)
				end
			end
			return
		end
	end
	if UI.BlurAllEditBoxes then
		UI.BlurAllEditBoxes(true)
	end
	local meta = UI.Windows[winName]
	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE then
		return
	end
	if meta and type(meta.onLButtonDown) == "function" then
		Artemis.SafeCall("WindowLDown:" .. winName, meta.onLButtonDown, winName, flags, x, y)
	end
	-- Do not start window drag if this LButtonDown originated on an interactive child button (preserves C++ +0x5C2 for HotbarExecuteItem!)
	local pending = UI._PendingButtonClick
	if pending and pending.time and math.abs(nowT - pending.time) < 0.05 then
		return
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
		UI._PendingButtonClick = nil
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
	-- Fallback if a child button received OnLButtonDown but C++ movable="true" routed OnLButtonUp to the parent window
	local pending = UI._PendingButtonClick
	UI._PendingButtonClick = nil
	if pending and pending.name then
		-- BUG-491: Never double-fire onClick if this button just handled an explicit onDblClick
		local nowT = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		local dbl  = UI._LastButtonDblClk
		if dbl and dbl.name == pending.name and math.abs(nowT - (dbl.time or 0)) <= 0.65 then
			UI._LastButtonDblClk = nil
		else
			local bMeta = UI.Buttons[pending.name]
			local curX  = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.x)) or pending.mouseX
			local curY  = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y)) or pending.mouseY
			if bMeta and type(bMeta.onClick) == "function" and math.abs(curX - pending.mouseX) <= 12 and math.abs(curY - pending.mouseY) <= 12 then
				Artemis.SafeCall("ButtonFallback:" .. pending.name, bMeta.onClick, pending.name)
			end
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
	if ItemProperties and ItemProperties.GetCurrentWindow and ItemProperties.GetCurrentWindow() == winName then
		if Tooltips and Tooltips.ClearTooltip then
			pcall(Tooltips.ClearTooltip)
		elseif ItemProperties.ClearMouseOverItem then
			pcall(ItemProperties.ClearMouseOverItem)
		end
	end
end

-- BUG-351: Unified Ctrl+MouseWheel helpers shared across all Tier 1 & Tier 2 resizable windows
function UI.IsCtrlWheel(flags)
	local ctrlFlag = (SystemData and SystemData.ButtonFlags and SystemData.ButtonFlags.CONTROL) or 8
	local f = tonumber(flags) or 0
	return (math.floor(f / ctrlFlag) % 2) == 1
end

function UI.IsGlobalFrameLocked()
	return (Artemis and Artemis.UILock == true)
end

function UI.IsScaleLocked(winName)
	if UI.IsGlobalFrameLocked() then
		return true
	end
	if winName and UI.Windows and UI.Windows[winName] then
		local meta = UI.Windows[winName]
		if type(meta.isScaleLocked) == "function" then
			local ok, locked = pcall(meta.isScaleLocked, winName)
			if ok and locked == true then
				return true
			end
		end
	end
	return false
end

-- Step to the next larger (delta > 0) or smaller (delta < 0) value in a preset list.
-- Supports both ascending and descending tables; returns nil if already at endpoint or delta == 0.
function UI.StepChoiceValue(curVal, choices, delta)
	local d = tonumber(delta) or 0
	if d == 0 or type(choices) ~= "table" or #choices == 0 then
		return nil
	end
	local cur = tonumber(curVal)
	if not cur then return nil end

	local bestIdx = 1
	local bestDiff = math.huge
	for i = 1, #choices do
		local v = tonumber(choices[i])
		if v then
			local diff = math.abs(v - cur)
			if diff < bestDiff then
				bestDiff = diff
				bestIdx = i
			end
		end
	end

	local asc = true
	if #choices >= 2 and (tonumber(choices[#choices]) or 0) < (tonumber(choices[1]) or 0) then
		asc = false
	end
	local step = (d > 0) and (asc and 1 or -1) or (asc and -1 or 1)
	local nextIdx = math.max(1, math.min(#choices, bestIdx + step))
	local nextVal = tonumber(choices[nextIdx])
	if not nextVal or math.abs(nextVal - cur) < 1e-6 then
		return nil
	end
	return nextVal
end

function UI.OnWindowMouseWheel(x, y, delta, flags)
	local actName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not actName then return end
	local winName, meta = actName, UI.Windows[actName]
	if not meta then
		winName, meta = UI.ResolveRootWindow(actName)
	end
	if not meta then return end

	if type(meta.onCtrlWheel) == "function" and UI.IsCtrlWheel(flags) then
		if not UI.IsScaleLocked(winName) then
			Artemis.SafeCall("WindowCtrlWheel:" .. winName, meta.onCtrlWheel, winName, delta, flags)
		end
		return
	end

	if type(meta.onMouseWheel) == "function" then
		Artemis.SafeCall("WindowMouseWheel:" .. winName, meta.onMouseWheel, winName, x, y, delta, flags)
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
	local prevMeta = UI.Cards[fullName]
	local hasChild = (prevMeta and prevMeta.hasInteractiveChild) == true
	local needsInput = hasChild
		or (opts.handleInput == true)
		or (opts.onDrop ~= nil)
		or (opts.onClick ~= nil)
		or (opts.onDblClick ~= nil)
		or (opts.onRClick ~= nil)
		or (opts.onHover ~= nil)
		or (opts.tooltip ~= nil and opts.tooltip ~= "")
	-- BUG-239: Enable parent input chain BEFORE CreateWindowFromTemplate so UOSA C++ never inherits handleinput=false on first child
	if needsInput then
		UI.EnableParentInputChain(parent)
	end
	if not DoesWindowNameExist(fullName) then
		CreateWindowFromTemplate(fullName, "ArtemisCardTemplate", parent)
	end
	local rootWin = (UI.Windows[parent] and parent) or UI.ResolveRootWindow(parent) or parent
	local pScale  = UI.GetEffectiveParentScale(rootWin)
	WindowSetDimensions(fullName, tonumber(opts.width) or 100, tonumber(opts.height) or 30)
	WindowSetScale(fullName, pScale)

	-- BUG-267: Respect UI.IsExcludedFromLightInk on CreateCard (matching CreateWindow) so dark-locked windows never receive light CardBG
	local isExcluded = UI.IsExcludedFromLightInk(fullName)
	local theme = isExcluded and {} or ((Artemis.Config and Artemis.Config.Theme) or {})
	local bgCol = UI.ResolveSurfaceColor(fullName, opts.bg, theme.CardBG or { r = 24, g = 30, b = 42, a = 0.88 }, false)
	local borderCol = UI.ResolveSurfaceColor(fullName, opts.border, theme.CardBorder or { r = 40, g = 52, b = 72, a = 0.90 }, true)
	UI.ApplyStyle(fullName .. "BG", bgCol)
	UI.ApplyStyle(fullName .. "Border", borderCol)
	if (opts.noStripe == true or isExcluded) and DoesWindowNameExist(fullName .. "BGStripe") then
		WindowSetShowing(fullName .. "BGStripe", false)
	end

	UI.Anchor(
		fullName,
		opts.point or "topleft",
		opts.relativeTo or parent,
		opts.relativePoint or (opts.point or "topleft"),
		opts.x or 0,
		opts.y or 0
	)

	UI.Cards[fullName] = {
		name                = fullName,
		parentWindow        = parent,
		rootWindow          = rootWin,
		bg                  = bgCol,
		border              = borderCol,
		rawBg               = opts.bg,
		rawBorder           = opts.border,
		hasCustomBg         = (opts.bg ~= nil),
		hasCustomBorder     = (opts.border ~= nil),
		noStripe            = (opts.noStripe == true or isExcluded),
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
	UI.RegisterWindowChild(rootWin, "cards", fullName)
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
	local nowT = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	-- BUG-491: Preserve _LastCardDblClk across same-frame/interleaved DblClk -> Down (<= 0.08s)
	if UI._LastCardDblClk and math.abs(nowT - (UI._LastCardDblClk.time or 0)) > 0.08 then
		UI._LastCardDblClk = nil
	end
	local meta = cardName and UI.Cards[cardName]
	if SystemData and SystemData.DragItem and SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE then
		return
	end
	local curMX = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.x)) or 0
	local curMY = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y)) or 0
	-- BUG-369: Never blur or start dragging when LButtonDown originated on a child EditBox inside this card
	local lastEdit = UI._LastEditBoxClick
	if lastEdit and lastEdit.time and math.abs(nowT - lastEdit.time) < 0.08
		and math.abs(curMX - (lastEdit.mouseX or curMX)) <= 3
		and math.abs(curMY - (lastEdit.mouseY or curMY)) <= 3 then
		return
	end
	local winName, winMeta = UI.ResolveRootWindow(cardName)
	if UI.IsMouseInsideAnyEditBox and UI.IsMouseInsideAnyEditBox(winName) then
		return
	end
	-- BUG-239: Do not start parent window drag if LButtonDown originated on an interactive child button inside this card
	local pending = UI._PendingButtonClick
	if pending and pending.time and math.abs(nowT - pending.time) < 0.05 then
		return
	end
	if meta and (type(meta.onClick) == "function" or type(meta.onDblClick) == "function") then
		return
	end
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
		-- BUG-410: Suppress duplicate onClick on the paired LButtonUp that follows OnCardLButtonDblClk
		local nowT = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		local dbl = UI._LastCardDblClk
		UI._LastCardDblClk = nil
		if dbl and dbl.name == cardName and math.abs(nowT - (dbl.time or 0)) <= 0.65 then
			return
		end
		Artemis.SafeCall("CardClick:" .. cardName, meta.onClick, cardName, flags, x, y)
		return
	end
	UI._LastCardDblClk = nil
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
	-- BUG-004 / BUG-491: Fallback when a child button inside a card received OnLButtonDown but OnLButtonUp routed to the card
	local pending = UI._PendingButtonClick
	UI._PendingButtonClick = nil
	if pending and pending.name then
		local nowT = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		local dbl  = UI._LastButtonDblClk
		if dbl and dbl.name == pending.name and math.abs(nowT - (dbl.time or 0)) <= 0.65 then
			UI._LastButtonDblClk = nil
		else
			local bMeta = UI.Buttons[pending.name]
			local curX  = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.x)) or pending.mouseX
			local curY  = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y)) or pending.mouseY
			if bMeta and type(bMeta.onClick) == "function" and math.abs(curX - pending.mouseX) <= 12 and math.abs(curY - pending.mouseY) <= 12 then
				Artemis.SafeCall("CardButtonFallback:" .. pending.name, bMeta.onClick, pending.name)
			end
		end
	end
end

function UI.OnCardLButtonDblClk(flags, x, y)
	local cardName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local meta = cardName and UI.Cards[cardName]
	local nowT = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if meta and type(meta.onDblClick) == "function" then
		UI._LastCardDblClk = { name = cardName, time = nowT }
		Artemis.SafeCall("CardDblClk:" .. cardName, meta.onDblClick, cardName, flags, x, y)
		return
	elseif meta and type(meta.onClick) == "function" then
		-- BUG-491: Absorb DblClk without firing onClick; paired OnCardLButtonUp executes onClick strictly once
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
	-- BUG-107: Skip hover visual/tooltip churn while root window is being dragged
	local rootWin = meta.rootWindow or UI.ResolveRootWindow(cardName)
	if rootWin and WindowGetMoving and DoesWindowNameExist(rootWin) and WindowGetMoving(rootWin) then
		return
	end

	if type(meta.onHover) == "function" then
		Artemis.SafeCall("CardHover:" .. cardName, meta.onHover, cardName)
		return
	elseif meta.tooltip and meta.tooltip ~= "" then
		local theme = (Artemis.Config and Artemis.Config.Theme) or {}
		UI.ApplyStyle(cardName .. "BG", theme.BtnHoverBG or { r = 24, g = 34, b = 48, a = 0.96 })
		UI.ApplyStyle(cardName .. "Border", theme.BtnHoverBorder or { r = 68, g = 132, b = 192, a = 0.95 })
	end

	if meta.tooltip and meta.tooltip ~= "" then
		if ItemProperties and ItemProperties.SetActiveItem and WindowData and WindowData.ItemProperties then
			ItemProperties.SetActiveItem({
				windowName = cardName,
				itemId     = 998001,
				itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
				detail     = ItemProperties.DETAIL_LONG,
				title      = L"",
				body       = Artemis.W(meta.tooltip),
			})
		elseif Tooltips and Tooltips.CreateTextOnlyTooltip then
			Tooltips.CreateTextOnlyTooltip(cardName, Artemis.W(meta.tooltip))
			Tooltips.Finalize()
			Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
		end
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

	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	elseif Tooltips and Tooltips.ClearTooltip then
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

	local wasCreated = not DoesWindowNameExist(name)
	if wasCreated then
		UI._LabelColorKey[name] = nil
		CreateWindowFromTemplate(name, tpl, parent)
	end

	local w = tonumber(opts.width) or 200
	local h = tonumber(opts.height) or 20
	local sc = tonumber(opts.fontScale) or UI.DEFAULT_LABEL_SCALE
	local rootWin = (UI.Windows[parent] and parent) or UI.ResolveRootWindow(parent) or parent
	local pScale = UI.GetEffectiveParentScale(rootWin)
	WindowSetDimensions(name, math.floor(w / sc + 0.5), math.floor(h / sc + 0.5))
	WindowSetScale(name, sc * pScale)

	local wrapOpt = opts.wordWrap
	if wrapOpt == nil then
		wrapOpt = opts.wordwrap
	end
	if LabelSetWordWrap then
		LabelSetWordWrap(name, wrapOpt == true)
	end

	if opts.font then
		UI.ApplyWidgetFont(name, opts.font, name)
	end

	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local initCol = opts.color or { r = 241, g = 245, b = 249 }
	UI.Labels[name] = UI.Labels[name] or { name = name }
	UI.Labels[name].parentWindow  = parent
	UI.Labels[name].rootWindow    = rootWin
	UI.Labels[name].align         = align
	UI.Labels[name].width         = w
	UI.Labels[name].height        = h
	UI.Labels[name].point         = opts.point or "topleft"
	UI.Labels[name].relativeTo    = opts.relativeTo or parent
	UI.Labels[name].relativePoint = opts.relativePoint or (opts.point or "topleft")
	UI.Labels[name].baseX         = tonumber(opts.x) or 0
	UI.Labels[name].baseY         = tonumber(opts.y) or 0
	UI.Labels[name].fontScale     = sc
	UI.Labels[name].font          = opts.font
	UI.Labels[name].baseColor     = initCol
	UI.Labels[name]._lastSetStr   = nil
	UI.Labels[name]._lastSetWStr  = nil
	UI.RegisterWindowChild(rootWin, "labels", name)
	UI.ApplyTextColor(name, initCol, wasCreated)

	UI.Anchor(
		name,
		UI.Labels[name].point,
		UI.Labels[name].relativeTo,
		UI.Labels[name].relativePoint,
		UI.Labels[name].baseX,
		UI.Labels[name].baseY
	)

	if opts.text ~= nil then
		if type(opts.text) == "string" then
			UI.Labels[name].rawText      = opts.text
			UI.Labels[name]._lastSetStr  = opts.text
			UI.Labels[name]._lastSetLang = (Artemis.Locale and Artemis.Locale.GetLang and Artemis.Locale.GetLang()) or "ja"
		elseif type(opts.text) == "wstring" then
			UI.Labels[name]._lastSetWStr = opts.text
		end
		local symW = UI.ApplyLabelLeadSymbol(name, UI.Labels[name], opts.text)
		LabelSetText(name, symW or Artemis.W(opts.text))
	end
	if opts.strikethrough or opts.unimplemented then
		UI.SetLabelStrikethrough(name, true, opts.strikeColor)
	end
	return name
end

-- BUG-364: Unified Leading Symbol Mini-Icon Helper for Left-Aligned Single-Line Labels
function UI.ApplyLabelLeadSymbol(lblName, meta, rawText)
	if not lblName or not meta or not DoesWindowNameExist(lblName) then
		return nil
	end
	local loc = Artemis and Artemis.Locale
	if not (loc and loc.PrepareWidgetText) then
		return nil
	end
	local iconElem = lblName .. "SymIcon"
	local canUseIcon = (meta.align == "left")
		and (type(rawText) == "string")
		and (rawText ~= "")
		and (not string.find(rawText, "\n", 1, true))
		and (meta.baseX ~= nil)
		and (meta.width ~= nil)
		and (meta.width >= 28)

	local symInfo, cleanBody = nil, nil
	if canUseIcon then
		symInfo, cleanBody = loc.PrepareWidgetText(rawText, false)
	end

	local sc = tonumber(meta.fontScale) or UI.DEFAULT_LABEL_SCALE
	local shiftX = 15
	if symInfo and cleanBody and cleanBody ~= "" then
		if not DoesWindowNameExist(iconElem) then
			CreateWindowFromTemplate(iconElem, "ArtemisSymIconTemplate", lblName)
		end
		if DoesWindowNameExist(iconElem) then
			local theme   = (Artemis.Config and Artemis.Config.Theme) or {}
			local isLight = (theme.IsLightTheme == true) and (not UI.IsExcludedFromLightInk(lblName))
			local tc      = loc.ResolveSymbolTint(symInfo, isLight, theme)
			local _, _, pixH = UI.ResolveCrispFont(meta.font, lblName)
			pixH = tonumber(pixH) or 18
			local sz      = math.max(10, math.floor(12 / sc + 0.5))
			local offX    = -math.floor(shiftX / sc + 0.5)
			local offY    = math.floor((pixH * 0.38 - (6.0 / sc)) + 0.5)
			DynamicImageSetTexture(iconElem, symInfo.tex, 0, 0)
			if DynamicImageSetTextureDimensions then
				DynamicImageSetTextureDimensions(iconElem, 32, 32)
			end
			WindowSetDimensions(iconElem, sz, sz)
			WindowClearAnchors(iconElem)
			WindowAddAnchor(iconElem, "topleft", lblName, "topleft", offX, offY)
			WindowSetTintColor(iconElem, tc.r or 230, tc.g or 240, tc.b or 255)
			WindowSetAlpha(iconElem, 1.0)
			WindowSetShowing(iconElem, true)

			WindowSetDimensions(lblName, math.floor(math.max(16, meta.width - shiftX) / sc + 0.5), math.floor((meta.height or 20) / sc + 0.5))
			ApplyAnchorRaw(lblName, meta.point or "topleft", meta.relativeTo or meta.parentWindow, meta.relativePoint or (meta.point or "topleft"), (meta.baseX or 0) + shiftX, meta.baseY or 0)

			meta._autoLeadSym = symInfo
			meta._autoLeadShiftX = shiftX
			meta._cleanDisplayText = cleanBody
			return Artemis.W_Raw(cleanBody)
		end
	end

	if meta._autoLeadSym then
		meta._autoLeadSym = nil
		meta._autoLeadShiftX = nil
		meta._cleanDisplayText = nil
		if DoesWindowNameExist(iconElem) then
			WindowSetShowing(iconElem, false)
		end
		if meta.width and meta.height then
			WindowSetDimensions(lblName, math.floor(meta.width / sc + 0.5), math.floor(meta.height / sc + 0.5))
		end
		if meta.baseX ~= nil then
			ApplyAnchorRaw(lblName, meta.point or "topleft", meta.relativeTo or meta.parentWindow, meta.relativePoint or (meta.point or "topleft"), meta.baseX, meta.baseY or 0)
		end
	end
	return nil
end

-- BUG-364: Unified Leading Symbol Mini-Icon Helper for Buttons
function UI.ApplyButtonLeadSymbol(btnName, meta, rawText)
	if not btnName or not meta or meta.isIconButton or meta.isCloseIconBtn or meta.hasExplicitInlineIcon or meta.strikethrough then
		return false
	end
	if not DoesWindowNameExist(btnName) then
		return false
	end
	local loc = Artemis and Artemis.Locale
	if not (loc and loc.PrepareWidgetText) then
		return false
	end
	local iconElem = btnName .. "Icon"
	local symInfo, cleanBody = nil, nil
	if type(rawText) == "string" and rawText ~= "" then
		symInfo, cleanBody = loc.PrepareWidgetText(rawText, false)
	end

	if symInfo then
		if not DoesWindowNameExist(iconElem) then
			CreateWindowFromTemplate(iconElem, "ArtemisSymIconTemplate", btnName)
		end
		if DoesWindowNameExist(iconElem) then
			local theme   = (Artemis.Config and Artemis.Config.Theme) or {}
			local isLight = (theme.IsLightTheme == true) and (not UI.IsExcludedFromLightInk(btnName))
			local useLightTint = isLight and (meta.isFlatNav or meta.style == "default" or meta.style == nil)
			local tc = loc.ResolveSymbolTint(symInfo, useLightTint, theme)
			DynamicImageSetTexture(iconElem, symInfo.tex, 0, 0)
			if DynamicImageSetTextureDimensions then
				DynamicImageSetTextureDimensions(iconElem, 32, 32)
			end
			WindowSetTintColor(iconElem, tc.r or 230, tc.g or 240, tc.b or 255)
			WindowSetAlpha(iconElem, 1.0)
			WindowSetShowing(iconElem, true)

			local bh = tonumber(meta.height) or 24
			meta._autoLeadSym      = symInfo
			meta._cleanDisplayText = cleanBody or ""
			meta.hasInlineIcon     = true
			meta.iconSize          = math.min(13, math.max(10, math.floor(bh - 8)))
			meta.iconGap           = 4
			meta.iconOnly          = (cleanBody == "")
			if meta.align == "left" or meta.isFlatNav then
				meta.iconPadLeft = tonumber(meta.baseLabelX) or 8
				meta.labelX      = nil
			end
			UI.PositionButtonLabel(btnName, meta)
			return true
		end
	end

	if meta._autoLeadSym then
		meta._autoLeadSym      = nil
		meta._cleanDisplayText = nil
		meta.hasInlineIcon     = false
		meta.iconOnly          = false
		meta.labelX            = meta.baseLabelX
		if DoesWindowNameExist(iconElem) then
			WindowSetShowing(iconElem, false)
		end
		UI.PositionButtonLabel(btnName, meta)
	end
	return false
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
	local isRectSurface = (w > 8 and h > 8)
	local col = UI.ResolveSurfaceColor(
		name,
		opts.color,
		theme.Divider or { r = 62, g = 82, b = 112, a = 0.85 },
		not isRectSurface,
		isRectSurface and "header" or nil
	)
	UI.ApplyStyle(name, col)
	UI.Dividers[name] = {
		name           = name,
		parentWindow   = parent,
		rootWindow     = rootWin,
		color          = col,
		rawColor       = opts.color,
		isRectSurface  = isRectSurface,
		hasCustomColor = (opts.color ~= nil),
	}
	UI.RegisterWindowChild(rootWin, "dividers", name)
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
	local lMeta = UI.Labels[labelName]
	if not lMeta then
		lMeta = { name = labelName }
		local rw = UI.ResolveRootWindow and UI.ResolveRootWindow(labelName) or nil
		if rw then
			lMeta.rootWindow = rw
		end
		UI.Labels[labelName] = lMeta
		if rw then
			UI.RegisterWindowChild(rw, "labels", labelName)
		end
	end
	local isStr = (type(text) == "string")
	if isStr then
		lMeta.rawText = text
	end
	-- [BUG-057] Apply color BEFORE LabelSetText so [ebx+0x60] glyph vertices build directly with the target color
	local colorChanged = false
	if colorTable then
		lMeta.baseColor = colorTable
		local c  = UI.ResolveTextColor(labelName, colorTable)
		local rr = math.max(0, math.min(255, math.floor((tonumber(c.r) or 240) + 0.5)))
		local gg = math.max(0, math.min(255, math.floor((tonumber(c.g) or 245) + 0.5)))
		local bb = math.max(0, math.min(255, math.floor((tonumber(c.b) or 250) + 0.5)))
		local cKey = rr * 65536 + gg * 256 + bb
		if UI._LabelColorKey[labelName] ~= cKey then
			colorChanged = true
			UI._LabelColorKey[labelName] = cKey
			local nr = (rr > 0) and (rr - 1) or (rr + 1)
			LabelSetTextColor(labelName, nr, gg, bb)
			LabelSetTextColor(labelName, rr, gg, bb)
		end
	end
	-- [BUG-572] Skip redundant C++ LabelSetText when both string/wstring and color key are unchanged
	local curLang = (Artemis.Locale and Artemis.Locale.GetLang and Artemis.Locale.GetLang()) or "ja"
	if not colorChanged then
		if isStr or text == nil then
			local cmpStr = text or ""
			if lMeta._lastSetStr == cmpStr and lMeta._lastSetLang == curLang then
				return
			end
		elseif type(text) == "wstring" then
			if lMeta._lastSetWStr ~= nil and lMeta._lastSetWStr == text then
				return
			end
		end
	end
	local symW = UI.ApplyLabelLeadSymbol(labelName, lMeta, text)
	local newW = symW or Artemis.W(text or "")
	if colorChanged and newW ~= L"" and LabelGetText and LabelGetText(labelName) == newW then
		LabelSetText(labelName, L"")
	end
	LabelSetText(labelName, newW)
	if isStr or text == nil then
		lMeta._lastSetStr  = text or ""
		lMeta._lastSetLang = curLang
		lMeta._lastSetWStr = nil
	elseif type(text) == "wstring" then
		lMeta._lastSetWStr = text
		lMeta._lastSetStr  = nil
	else
		lMeta._lastSetStr  = nil
		lMeta._lastSetWStr = nil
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

local function IsCloseButtonCandidate(btnName, rawText)
	if type(btnName) ~= "string" then return false end
	local hasCloseName = (
		string.find(btnName, "Close", 1, true) ~= nil
		or string.find(btnName, "BtnX", 1, true) ~= nil
		or string.find(btnName, "XBtn", 1, true) ~= nil
		or string.find(btnName, "ClearBtn", 1, true) ~= nil
	)
	if not hasCloseName then return false end
	if rawText == nil then return false end
	local s = tostring(rawText)
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	return (s == "X" or s == "x" or s == "×" or s == "✕" or s == "✖" or s == "[X]" or s == "[×]")
end

function UI.ApplyCloseButtonIcon(btnName, w, h, texName)
	if not btnName or not DoesWindowNameExist(btnName) then return false end
	local iconElem = btnName .. "Icon"
	if not DoesWindowNameExist(iconElem) then return false end
	texName = texName or "ui_icon_sysmon_close"
	local minDim = math.min(tonumber(w) or 22, tonumber(h) or 22)
	local iconSz = math.max(12, math.min(18, minDim - 4))
	WindowSetDimensions(iconElem, iconSz, iconSz)
	WindowClearAnchors(iconElem)
	WindowAddAnchor(iconElem, "center", btnName, "center", 0, 0)
	DynamicImageSetTextureDimensions(iconElem, 64, 64)
	DynamicImageSetTextureScale(iconElem, 1.0)
	DynamicImageSetTexture(iconElem, texName, 0, 0)
	WindowSetTintColor(iconElem, 255, 255, 255)
	WindowSetAlpha(iconElem, 1.0)
	WindowSetShowing(iconElem, true)
	if DoesWindowNameExist(btnName .. "Label") then
		LabelSetText(btnName .. "Label", L"")
		WindowSetShowing(btnName .. "Label", false)
	end
	if UI.Buttons and UI.Buttons[btnName] then
		UI.Buttons[btnName].isCloseIconBtn = true
	end
	return true
end

function UI.ApplyFlatNavVisual(btnName, meta, isHovered, forceRebuild)
	if not btnName or not meta or not meta.isFlatNav or not DoesWindowNameExist(btnName) then
		return
	end
	local theme   = (Artemis.Config and Artemis.Config.Theme) or {}
	local isLight = (theme.IsLightTheme == true) and (not UI.IsExcludedFromLightInk(btnName))
	local accent  = theme.WindowAccent or { r = 56, g = 189, b = 248 }
	local hovBase = theme.BtnHoverBG or (isLight and { r = 228, g = 198, b = 126 } or { r = 44, g = 68, b = 104 })
	local st      = meta.style or "default"

	if DoesWindowNameExist(btnName .. "BGStripe") then
		WindowSetShowing(btnName .. "BGStripe", false)
	end

	-- Frameless: border always invisible
	local zeroBdr = { r = 0, g = 0, b = 0, a = 0.0 }
	meta.border = zeroBdr
	UI.ApplyStyle(btnName .. "Border", zeroBdr)

	local bgCol, barCol, txtCol
	if st == "primary" or st == "active" then
		bgCol  = { r = accent.r, g = accent.g, b = accent.b, a = isHovered and (isLight and 0.32 or 0.28) or (isLight and 0.22 or 0.18) }
		barCol = { r = accent.r, g = accent.g, b = accent.b, a = 1.0 }
		txtCol = isLight and (theme.TextPrimary or { r = 38, g = 18, b = 4 }) or { r = 246, g = 250, b = 255 }
	elseif st == "danger" then
		bgCol  = { r = 198, g = 52, b = 64, a = isHovered and 0.42 or 0.18 }
		barCol = { r = 238, g = 88, b = 102, a = 0.96 }
		txtCol = isLight and { r = 152, g = 24, b = 34 } or { r = 255, g = 188, b = 194 }
	elseif st == "warning" then
		bgCol  = { r = 216, g = 156, b = 48, a = isHovered and 0.36 or 0.16 }
		barCol = { r = 242, g = 188, b = 78, a = 0.96 }
		txtCol = isLight and { r = 136, g = 74, b = 8 } or { r = 255, g = 228, b = 152 }
	else
		bgCol  = { r = hovBase.r or 44, g = hovBase.g or 68, b = hovBase.b or 104, a = isHovered and (isLight and 0.54 or 0.46) or 0.0 }
		barCol = { r = accent.r, g = accent.g, b = accent.b, a = isHovered and 0.92 or 0.0 }
		if meta.textColor then
			txtCol = (isLight and Artemis.Theme and Artemis.Theme.AdaptColor)
				and Artemis.Theme.AdaptColor(meta.textColor, theme.WindowBG)
				or meta.textColor
		else
			if isLight then
				txtCol = theme.TextPrimary or { r = 42, g = 22, b = 8 }
			else
				txtCol = isHovered and { r = 250, g = 252, b = 255 } or (theme.TextPrimary or { r = 226, g = 234, b = 246 })
			end
		end
	end

	meta.bg = bgCol
	UI.ApplyStyle(btnName .. "BG", bgCol)
	if DoesWindowNameExist(btnName .. "BGStripe") then
		WindowSetShowing(btnName .. "BGStripe", false)
	end

	-- Left 3px vertical accent bar
	local barWin = btnName .. "NavBar"
	if not DoesWindowNameExist(barWin) then
		CreateWindowFromTemplate(barWin, "ArtemisSolidRectTemplate", btnName)
		if DoesWindowNameExist(barWin) then
			WindowSetHandleInput(barWin, false)
		end
	end
	if DoesWindowNameExist(barWin) then
		local bh = tonumber(meta.height) or 28
		WindowSetDimensions(barWin, 3, math.max(10, bh - 8))
		WindowClearAnchors(barWin)
		WindowAddAnchor(barWin, "topleft", btnName, "topleft", 0, 4)
		WindowSetTintColor(barWin, barCol.r, barCol.g, barCol.b)
		WindowSetAlpha(barWin, barCol.a)
		WindowSetShowing(barWin, barCol.a > 0.01)
	end

	if not meta.isIconButton and DoesWindowNameExist(btnName .. "Label") then
		UI.ForceLabelColor(btnName .. "Label", txtCol.r or 236, txtCol.g or 240, txtCol.b or 248, forceRebuild == true)
	end

	-- Optional right chevron arrow
	if meta.rightArrow then
		local arrWin = btnName .. "Arrow"
		if not DoesWindowNameExist(arrWin) then
			CreateWindowFromTemplate(arrWin, "ArtemisLabelRightTemplate", btnName)
			if DoesWindowNameExist(arrWin) then
				WindowSetHandleInput(arrWin, false)
				LabelSetTextAlign(arrWin, "rightcenter")
				LabelSetText(arrWin, Artemis.W(">"))
			end
		end
		if DoesWindowNameExist(arrWin) then
			local bh = tonumber(meta.height) or 28
			local arrSc = 0.72
			local pScale = UI.GetEffectiveParentScale(meta.rootWindow or meta.parentWindow or btnName)
			LabelSetTextAlign(arrWin, "rightcenter")
			WindowSetDimensions(arrWin, 22, math.floor(math.max(14, bh - 1) / arrSc + 0.5))
			WindowSetScale(arrWin, arrSc * pScale)
			WindowClearAnchors(arrWin)
			WindowAddAnchor(arrWin, "right", btnName, "right", -8, 0)
			local arrCol = isHovered and accent or (theme.TextSecondary or (isLight and { r = 110, g = 88, b = 60 } or { r = 136, g = 156, b = 184 }))
			UI.ForceLabelColor(arrWin, arrCol.r, arrCol.g, arrCol.b, forceRebuild == true)
			WindowSetShowing(arrWin, true)
		end
	end
end

function UI.CreateButton(parent, name, opts)
	opts = opts or {}
	local isStrike = (opts.strikethrough == true) or (opts.unimplemented == true)
	local isCloseBtn = (opts.isCloseButton == true or IsCloseButtonCandidate(name, opts.text))
	-- BUG-239: Ensure parent chain has handleInput=true BEFORE CreateWindowFromTemplate so first child button is always clickable
	UI.EnableParentInputChain(parent)
	local wasCreated = not DoesWindowNameExist(name)
	if wasCreated then
		UI._LabelColorKey[name .. "Label"] = nil
		UI._LabelColorKey[name .. "Arrow"] = nil
		local useSlim = (not isStrike) and (not isCloseBtn) and (opts.slim == true or opts.noStripe == true)
		CreateWindowFromTemplate(name, useSlim and "ArtemisSlimButtonTemplate" or "ArtemisFlatButtonTemplate", parent)
	end
	if WindowSetHandleInput then
		WindowSetHandleInput(name, true)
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
	local palBg, palBorder = nil, nil
	if not isExcludedBtn then
		palBg, palBorder = UI.GetButtonPalette(opts.style)
	end
	local isCardBlendedBtn = (type(opts.bg) == "table" and type(opts.border) == "table"
		and opts.bg.r == opts.border.r and opts.bg.g == opts.border.g and opts.bg.b == opts.border.b)
	local btnRole = (not isCardBlendedBtn and not string.find(name, "SelectBtn", 1, true)) and "button" or nil
	local bg = UI.ResolveSurfaceColor(name, opts.bg, palBg or { r = 24, g = 28, b = 36, a = 0.92 }, false, btnRole)
	local border = isCardBlendedBtn and bg or UI.ResolveSurfaceColor(name, opts.border, palBorder or { r = 78, g = 88, b = 104, a = 0.94 }, true, btnRole)
	UI.ApplyStyle(name .. "BG", bg)
	UI.ApplyStyle(name .. "Border", border)
	if isExcludedBtn and DoesWindowNameExist(name .. "BGStripe") then
		WindowSetShowing(name .. "BGStripe", false)
	end

	if opts.align and LabelSetTextAlign then
		LabelSetTextAlign(name .. "Label", opts.align)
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
		width           = w,
		height          = h,
		fontScale       = sc,
		font            = opts.font,
		align           = opts.align,
		labelX          = opts.labelX,
		baseLabelX      = opts.labelX,
		labelY          = opts.labelY,
		rawText         = (type(opts.text) == "string") and opts.text or nil,
		style           = opts.style or "default",
		bg              = bg,
		border          = border,
		rawBg           = opts.bg,
		rawBorder       = opts.border,
		rawHoverBg      = opts.hoverBg,
		rawHoverBorder  = opts.hoverBorder,
		hasCustomBg     = (opts.bg ~= nil),
		hasCustomBorder = (opts.border ~= nil),
		noStripe        = (opts.noStripe == true or opts.slim == true),
		isFlatNav       = (opts.flatNav == true),
		rightArrow      = (opts.rightArrow == true),
		seamlessDock    = (opts.seamlessDock == true),
		hoverBg         = opts.hoverBg and UI.ResolveSurfaceColor(name, opts.hoverBg, nil, false) or nil,
		hoverBorder     = opts.hoverBorder and UI.ResolveSurfaceColor(name, opts.hoverBorder, nil, true) or nil,
		textColor       = opts.textColor,
		tooltip         = opts.tooltip,
		strikethrough   = isStrike,
		strikeColor     = opts.strikeColor,
		noStrikeSuffix  = (opts.noStrikeSuffix == true),
		allowClick      = (opts.allowClickWhenStrikethrough == true),
		acceptDragClick = (opts.acceptDragClick == true),
		onDrop          = opts.onDrop,
		onMouseDown     = opts.onMouseDown,
		onClick         = opts.onClick,
		onDblClick      = opts.onDblClick,
		onRClick        = opts.onRClick,
		onHover         = opts.onHover,
		onHoverEnd      = opts.onHoverEnd,
	}
	UI.RegisterWindowChild(rootWin, "buttons", name)

	local meta = UI.Buttons[name]
	UI.PositionButtonLabel(name, meta)
	local appliedLeadSym = false
	if isStrike then
		if opts.text ~= nil and DoesWindowNameExist(name .. "Label") then
			LabelSetText(name .. "Label", Artemis.W(opts.text))
		end
		UI.SetButtonStrikethrough(name, true, opts.strikeColor)
	else
		if DoesWindowNameExist(name .. "Strike") then
			WindowSetShowing(name .. "Strike", false)
		end
		if meta.isFlatNav then
			UI.ApplyFlatNavVisual(name, meta, false, wasCreated)
		else
			if meta.noStripe and DoesWindowNameExist(name .. "BGStripe") then
				WindowSetShowing(name .. "BGStripe", false)
			end
			UI.ApplyButtonTextColor(name, meta, true, nil, wasCreated)
		end
		if not isCloseBtn and opts.text ~= nil then
			appliedLeadSym = UI.ApplyButtonLeadSymbol(name, meta, opts.text)
			if not appliedLeadSym and DoesWindowNameExist(name .. "Label") then
				LabelSetText(name .. "Label", Artemis.W(opts.text))
			end
		end
	end
	if isCloseBtn then
		UI.ApplyCloseButtonIcon(name, w, h, "ui_icon_sysmon_close")
	elseif not appliedLeadSym then
		if DoesWindowNameExist(name .. "Icon") then
			WindowSetShowing(name .. "Icon", false)
		end
		if DoesWindowNameExist(name .. "Label") then
			WindowSetShowing(name .. "Label", true)
		end
	end
	UI.EnableParentInputChain(parent)

	return name
end

-- [BUG-052] Raise a window to the top of Window.Layers.DEFAULT without toggling visibility (zero flicker / no drag cancel)
function UI.RaiseWindowInDefaultLayer(winName)
	if not winName or not DoesWindowNameExist(winName) then
		return
	end
	if WindowSetLayer and Window and Window.Layers then
		pcall(WindowSetLayer, winName, Window.Layers.SECONDARY)
		pcall(WindowSetLayer, winName, Window.Layers.DEFAULT)
	end
end

function UI.GetSeamlessDockPalette(style)
	if style == "success" then
		return { r = 16, g = 54, b = 40, a = 0.65 }, { r = 82, g = 204, b = 144, a = 0.85 }, { r = 222, g = 255, b = 236 }
	elseif style == "warning" then
		return { r = 112, g = 58, b = 12, a = 0.78 }, { r = 255, g = 186, b = 56, a = 0.94 }, { r = 255, g = 240, b = 180 }
	elseif style == "danger" then
		return { r = 82, g = 20, b = 32, a = 0.72 }, { r = 238, g = 92, b = 108, a = 0.88 }, { r = 255, g = 228, b = 232 }
	elseif style == "active" then
		return { r = 26, g = 42, b = 64, a = 0.64 }, { r = 96, g = 165, b = 250, a = 0.85 }, { r = 224, g = 242, b = 254 }
	elseif style == "urgent" then
		return { r = 118, g = 18, b = 46, a = 0.84 }, { r = 255, g = 92, b = 136, a = 0.96 }, { r = 255, g = 236, b = 244 }
	end
	return { r = 12, g = 16, b = 23, a = 0.0 }, { r = 78, g = 88, b = 104, a = 0.0 }, { r = 220, g = 229, b = 242 }
end

function UI.GetDarkFantasyPillPalette(style)
	if style == "primary" then
		return { r = 20, g = 30, b = 50, a = 0.94 }, { r = 198, g = 164, b = 94, a = 0.95 }, { r = 248, g = 236, b = 202 }
	elseif style == "success" then
		return { r = 14, g = 42, b = 32, a = 0.94 }, { r = 92, g = 214, b = 152, a = 0.96 }, { r = 222, g = 255, b = 236 }
	elseif style == "warning" then
		return { r = 58, g = 36, b = 12, a = 0.96 }, { r = 248, g = 198, b = 68, a = 0.98 }, { r = 255, g = 238, b = 168 }
	elseif style == "danger" then
		return { r = 52, g = 18, b = 26, a = 0.95 }, { r = 228, g = 92, b = 106, a = 0.96 }, { r = 255, g = 228, b = 232 }
	elseif style == "active" then
		return { r = 48, g = 34, b = 14, a = 0.96 }, { r = 248, g = 214, b = 114, a = 1.00 }, { r = 255, g = 244, b = 196 }
	elseif style == "urgent" then
		return { r = 72, g = 16, b = 36, a = 0.97 }, { r = 255, g = 96, b = 136, a = 1.00 }, { r = 255, g = 236, b = 244 }
	end
	return { r = 15, g = 21, b = 33, a = 0.92 }, { r = 136, g = 114, b = 72, a = 0.88 }, { r = 236, g = 232, b = 222 }
end

function UI.CreateIconTextButton(parent, name, opts)
	opts = opts or {}
	-- BUG-239: Ensure parent chain has handleInput=true BEFORE CreateWindowFromTemplate
	UI.EnableParentInputChain(parent)
	local wasCreated = not DoesWindowNameExist(name)
	if wasCreated then
		UI._LabelColorKey[name .. "Label"] = nil
		CreateWindowFromTemplate(name, "ArtemisIconTextPillButtonTemplate", parent)
	end
	if WindowSetHandleInput then
		WindowSetHandleInput(name, true)
	end

	local rootWin = (UI.Windows[parent] and parent) or UI.ResolveRootWindow(parent) or parent
	local pScale  = UI.GetEffectiveParentScale(rootWin)
	local w       = tonumber(opts.width) or 96
	local h       = tonumber(opts.height) or 28
	local sc      = tonumber(opts.fontScale) or 0.84
	local iconSz     = tonumber(opts.iconSize) or 18
	local srcSz      = tonumber(opts.iconSourceSize) or 64
	local isSeamless = (opts.seamlessDock == true)
	local isPill     = (not isSeamless) and (opts.darkFantasyPill ~= false)
	local fontSp  = opts.font

	WindowSetDimensions(name, w, h)
	WindowSetScale(name, pScale)

	if DoesWindowNameExist(name .. "BGStripe") then
		WindowSetShowing(name .. "BGStripe", false)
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

	local lblElem = name .. "Label"
	if DoesWindowNameExist(lblElem) and fontSp and fontSp ~= "" then
		UI.ApplyWidgetFont(lblElem, fontSp, name)
	end

	local styleName = opts.style or "default"
	local bg, border, txtCol
	if isSeamless then
		bg, border, txtCol = UI.GetSeamlessDockPalette(styleName)
	elseif isPill then
		bg, border, txtCol = UI.GetDarkFantasyPillPalette(styleName)
	else
		bg, border = UI.GetButtonPalette(styleName)
		txtCol = opts.textColor or { r = 240, g = 245, b = 255 }
	end
	bg = opts.bg or bg
	border = opts.border or border
	txtCol = opts.textColor or txtCol

	UI.ApplyStyle(name .. "BG", bg)
	UI.ApplyStyle(name .. "Border", border)

	UI.Anchor(
		name,
		opts.point or "topleft",
		opts.relativeTo or parent,
		opts.relativePoint or (opts.point or "topleft"),
		opts.x or 0,
		opts.y or 0
	)

	UI.Buttons[name] = {
		name              = name,
		parentWindow      = parent,
		rootWindow        = rootWin,
		width             = w,
		height            = h,
		fontScale         = sc,
		font              = fontSp,
		autoShrinkFont    = (opts.autoShrinkFont == true),
		minFontScale      = tonumber(opts.minFontScale) or 0.64,
		align                 = opts.align or "center",
		hasInlineIcon         = true,
		hasExplicitInlineIcon = true,
		iconOnly              = (opts.iconOnly == true),
		isSeamlessDock    = isSeamless,
		isDarkFantasyPill = isPill,
		icon              = opts.icon,
		iconSize          = iconSz,
		iconSourceSize    = srcSz,
		iconPadLeft       = tonumber(opts.iconPadLeft) or 8,
		iconGap           = tonumber(opts.iconGap) or 6,
		iconOffsetY       = opts.iconOffsetY,
		labelX            = opts.labelX,
		labelY            = opts.labelY,
		rawText           = (type(opts.text) == "string") and opts.text or tostring(opts.text or ""),
		style             = styleName,
		bg                = bg,
		border            = border,
		hasCustomBg       = (opts.bg ~= nil),
		hasCustomBorder   = (opts.border ~= nil),
		hoverBg           = opts.hoverBg or (isSeamless and { r = 42, g = 58, b = 88, a = 0.65 } or (isPill and { r = 34, g = 46, b = 72, a = 0.98 } or nil)),
		hoverBorder       = opts.hoverBorder or (isSeamless and { r = 218, g = 186, b = 110, a = 0.78 } or (isPill and { r = 246, g = 214, b = 132, a = 1.00 } or nil)),
		textColor         = txtCol,
		tooltip           = opts.tooltip,
		acceptDragClick   = (opts.acceptDragClick == true),
		onDrop            = opts.onDrop,
		onMouseDown       = opts.onMouseDown,
		onClick           = opts.onClick,
		onDblClick        = opts.onDblClick,
		onRClick          = opts.onRClick,
		onHover           = opts.onHover,
		onHoverEnd        = opts.onHoverEnd,
	}
	UI.RegisterWindowChild(rootWin, "buttons", name)

	UI.PositionButtonLabel(name, UI.Buttons[name])
	if DoesWindowNameExist(lblElem) and txtCol then
		LabelSetTextColor(lblElem, tonumber(txtCol.r) or 240, tonumber(txtCol.g) or 236, tonumber(txtCol.b) or 224)
	end
	UI.EnableParentInputChain(parent)
	return name
end

function UI.CreateIconButton(parent, name, opts)
	opts = opts or {}
	-- BUG-239: Ensure parent chain has handleInput=true BEFORE CreateWindowFromTemplate
	UI.EnableParentInputChain(parent)
	if not DoesWindowNameExist(name) then
		UI._LabelColorKey[name .. "Label"] = nil
		CreateWindowFromTemplate(name, "ArtemisHeaderIconButtonTemplate", parent)
	end
	if WindowSetHandleInput then
		WindowSetHandleInput(name, true)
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
	UI.RegisterWindowChild(rootWin, "buttons", name)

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
				UI.ForceLabelColor(name .. "Label", secTxt.r, secTxt.g, secTxt.b, false)
			end
		else
			UI.ApplyStyle(name .. "BG", { r = 18, g = 22, b = 30, a = 0.78 })
			UI.ApplyStyle(name .. "Border", { r = 42, g = 50, b = 64, a = 0.80 })
			if DoesWindowNameExist(name .. "Label") then
				UI.ForceLabelColor(name .. "Label", 120, 130, 148, false)
			end
		end
	elseif meta then
		if meta.isFlatNav then
			UI.ApplyFlatNavVisual(name, meta, false)
		else
			local bg, border = UI.GetButtonPalette(meta.style)
			UI.ApplyStyle(name .. "BG", meta.bg or bg or { r = 28, g = 38, b = 54, a = 0.92 })
			UI.ApplyStyle(name .. "Border", meta.border or border or { r = 58, g = 78, b = 108, a = 0.95 })
			if meta.noStripe and DoesWindowNameExist(name .. "BGStripe") then
				WindowSetShowing(name .. "BGStripe", false)
			end
			UI.ApplyButtonTextColor(name, meta, true)
		end
	end
end

function UI.OnButtonLButtonDown()
	local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btnName then return end
	local nowT = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	UI._LastEditBoxClick = nil
	-- BUG-491: Preserve _LastButtonDblClk across same-frame/interleaved DblClk -> Down (<= 0.08s)
	if UI._LastButtonDblClk and math.abs(nowT - (UI._LastButtonDblClk.time or 0)) > 0.08 then
		UI._LastButtonDblClk = nil
	end
	if UI.BlurAllEditBoxes then
		UI.BlurAllEditBoxes(true)
	end
	local meta = UI.Buttons[btnName]
	if meta and meta.strikethrough and not meta.allowClick then
		return
	end
	if meta and (type(meta.onMouseDown) == "function" or type(meta.onClick) == "function") then
		local rootWin = UI.ResolveRootWindow and UI.ResolveRootWindow(btnName)
		if rootWin and DoesWindowNameExist(rootWin) then
			WindowSetMoving(rootWin, false)
		end
	end
	if meta and type(meta.onMouseDown) == "function" then
		Artemis.SafeCall("ButtonDown:" .. btnName, meta.onMouseDown, btnName)
	end
	-- Record pressed button so if the parent window (movable="true" in XML) steals OnLButtonUp,
	-- UI.OnWindowLButtonUp can still fire the button's onClick when the mouse did not drag.
	if meta and type(meta.onClick) == "function" then
		UI._PendingButtonClick = {
			name   = btnName,
			time   = nowT,
			mouseX = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.x)) or 0,
			mouseY = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y)) or 0,
		}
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
		local bg, border, pillTxt
		if meta.isSeamlessDock then
			bg, border, pillTxt = UI.GetSeamlessDockPalette(style)
			meta.textColor = pillTxt
		elseif meta.isDarkFantasyPill then
			bg, border, pillTxt = UI.GetDarkFantasyPillPalette(style)
			meta.textColor = pillTxt
		else
			bg, border = UI.GetButtonPalette(style)
		end
		meta.bg = bg
		meta.border = border
		if not meta.strikethrough then
			if meta.isFlatNav then
				UI.ApplyFlatNavVisual(name, meta, false)
			else
				UI.ApplyStyle(name .. "BG", bg)
				UI.ApplyStyle(name .. "Border", border)
				if meta.noStripe and DoesWindowNameExist(name .. "BGStripe") then
					WindowSetShowing(name .. "BGStripe", false)
				end
			end
		end
	end
	if labelText ~= nil then
		if type(labelText) == "string" then
			meta.rawText = labelText
		end
	end
	UI.ApplyButtonTextColor(name, meta, true, nil, false)
	if meta.isCloseIconBtn or IsCloseButtonCandidate(name, labelText or meta.rawText) then
		UI.ApplyCloseButtonIcon(name, meta.width, meta.height, "ui_icon_sysmon_close")
		return
	end
	if labelText ~= nil then
		local appliedSym = UI.ApplyButtonLeadSymbol(name, meta, labelText)
		if not appliedSym then
			if (meta.fontScale or meta.hasInlineIcon) and DoesWindowNameExist(name .. "Label") then
				UI.PositionButtonLabel(name, meta)
			end
			if not meta.hasInlineIcon and DoesWindowNameExist(name .. "Label") then
				LabelSetText(name .. "Label", Artemis.W(labelText))
			end
		end
	elseif (meta.fontScale or meta.hasInlineIcon) and DoesWindowNameExist(name .. "Label") then
		UI.PositionButtonLabel(name, meta)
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
	-- [BUG-635] Only apply close icon when labelText is a close symbol (or empty refresh of existing close icon).
	-- When switching a CloseBtn back to a non-close label (e.g. "▶" on redocked healthbar), clear isCloseIconBtn
	-- and restore Label visibility so the red [X] icon never stays stuck!
	if IsCloseButtonCandidate(name, labelText)
		or (meta and meta.isCloseIconBtn and (labelText == nil or labelText == ""))
	then
		UI.ApplyCloseButtonIcon(name, meta and meta.width or 22, meta and meta.height or 22, "ui_icon_sysmon_close")
		return
	end
	if meta and meta.isCloseIconBtn then
		meta.isCloseIconBtn = false
		if DoesWindowNameExist(name .. "Icon") then
			WindowSetShowing(name .. "Icon", false)
		end
		if DoesWindowNameExist(name .. "Label") then
			WindowSetShowing(name .. "Label", true)
		end
	end
	if DoesWindowNameExist(name .. "Label") then
		if meta and not meta.strikethrough and not meta.isIconButton then
			UI.ApplyButtonTextColor(name, meta, true, textColor, false)
		elseif textColor then
			UI.ForceLabelColor(name .. "Label", textColor.r or 240, textColor.g or 245, textColor.b or 255, false)
		end
		local appliedSym = meta and UI.ApplyButtonLeadSymbol(name, meta, labelText or "") or false
		if not appliedSym then
			if meta and meta.hasInlineIcon then
				UI.PositionButtonLabel(name, meta)
			else
				LabelSetText(name .. "Label", Artemis.W(labelText or ""))
			end
		end
	end
end

function UI.OnButtonLButtonUp()
	local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	UI._PendingButtonClick = nil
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
		-- BUG-410: Suppress duplicate onClick on the paired LButtonUp that immediately follows OnButtonLButtonDblClk
		local nowT = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		local dbl = UI._LastButtonDblClk
		UI._LastButtonDblClk = nil
		if dbl and dbl.name == btnName and math.abs(nowT - (dbl.time or 0)) <= 0.65 then
			return
		end
		Artemis.SafeCall("Button:" .. btnName, meta.onClick, btnName)
	else
		UI._LastButtonDblClk = nil
	end
end

function UI.OnButtonLButtonDblClk()
	local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	UI._PendingButtonClick = nil
	if not btnName then return end
	local meta = UI.Buttons[btnName]
	if meta and meta.strikethrough and not meta.allowClick then
		return
	end
	if meta and (type(meta.onDblClick) == "function" or type(meta.onClick) == "function") then
		local rootWin = UI.ResolveRootWindow and UI.ResolveRootWindow(btnName)
		if rootWin and DoesWindowNameExist(rootWin) then
			WindowSetMoving(rootWin, false)
		end
	end
	-- BUG-491: Only execute explicit meta.onDblClick here; standard buttons (onDblClick == nil) absorb
	-- the DblClk event so the paired OnButtonLButtonUp fires meta.onClick strictly once (zero 2x jumps).
	if meta and type(meta.onDblClick) == "function" then
		local nowT = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		UI._LastButtonDblClk = { name = btnName, time = nowT }
		Artemis.SafeCall("ButtonDbl:" .. btnName, meta.onDblClick, btnName)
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
	-- BUG-107: Skip hover visual/tooltip churn while root window is being dragged
	local rootWin = meta.rootWindow or UI.ResolveRootWindow(btnName)
	if rootWin and WindowGetMoving and DoesWindowNameExist(rootWin) and WindowGetMoving(rootWin) then
		return
	end

	local isExcluded = UI.IsExcludedFromLightInk(btnName)
	local theme = isExcluded and {} or ((Artemis.Config and Artemis.Config.Theme) or {})
	if not meta.strikethrough then
		if meta.isFlatNav then
			UI.ApplyFlatNavVisual(btnName, meta, true)
		else
			local hovBg = (meta.rawHoverBg and UI.ResolveSurfaceColor(btnName, meta.rawHoverBg, theme.BtnHoverBG, false))
				or meta.hoverBg
				or theme.BtnHoverBG
				or { r = 46, g = 54, b = 68, a = 0.98 }
			local hovBdr = (meta.rawHoverBorder and UI.ResolveSurfaceColor(btnName, meta.rawHoverBorder, theme.BtnHoverBorder, true))
				or meta.hoverBorder
				or theme.BtnHoverBorder
				or { r = 180, g = 196, b = 216, a = 1.0 }
			UI.ApplyStyle(btnName .. "BG", hovBg)
			UI.ApplyStyle(btnName .. "Border", hovBdr)
			if meta.noStripe and DoesWindowNameExist(btnName .. "BGStripe") then
				WindowSetShowing(btnName .. "BGStripe", false)
			end
			if not meta.isIconButton and DoesWindowNameExist(btnName .. "Label") then
				UI.ApplyButtonTextColor(btnName, meta, false, nil, false)
			end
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

	if type(meta.onHover) == "function" then
		Artemis.SafeCall("ButtonHover:" .. btnName, meta.onHover, btnName)
	elseif tipText and tipText ~= "" then
		if ItemProperties and ItemProperties.SetActiveItem and WindowData and WindowData.ItemProperties then
			ItemProperties.SetActiveItem({
				windowName = btnName,
				itemId     = 998002,
				itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
				detail     = ItemProperties.DETAIL_LONG,
				title      = L"",
				body       = Artemis.W(tipText),
			})
		elseif Tooltips and Tooltips.CreateTextOnlyTooltip then
			Tooltips.CreateTextOnlyTooltip(btnName, Artemis.W(tipText))
			Tooltips.Finalize()
			Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
		end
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
	elseif meta.isFlatNav then
		UI.ApplyFlatNavVisual(btnName, meta, false)
	else
		local isExcluded = UI.IsExcludedFromLightInk(btnName)
		local bg, border = nil, nil
		if not isExcluded then
			bg, border = UI.GetButtonPalette(meta.style)
		end
		UI.ApplyStyle(btnName .. "BG", meta.bg or bg or { r = 22, g = 25, b = 32, a = 0.92 })
		UI.ApplyStyle(btnName .. "Border", meta.border or border or { r = 78, g = 88, b = 104, a = 0.92 })
		if meta.noStripe and DoesWindowNameExist(btnName .. "BGStripe") then
			WindowSetShowing(btnName .. "BGStripe", false)
		end
		if not meta.isIconButton and DoesWindowNameExist(btnName .. "Label") then
			UI.ApplyButtonTextColor(btnName, meta, false, nil, false)
		end
	end

	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	elseif Tooltips and Tooltips.ClearTooltip then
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
	local wasCreated = not DoesWindowNameExist(name)
	if wasCreated then
		UI._LabelColorKey[name .. "LeftText"] = nil
		UI._LabelColorKey[name .. "RightText"] = nil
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
		lastRatio       = 1.0,
		hasCustomBg     = (opts.bg ~= nil),
		hasCustomBorder = (opts.border ~= nil),
		fillColor       = initFill,
		rawLeftText     = (type(opts.leftText) == "string") and opts.leftText or nil,
		rawRightText    = (type(opts.rightText) == "string") and opts.rightText or nil,
	}
	UI.RegisterWindowChild(rootWin, "gauges", name)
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
	meta.lastRatio = ratio

	local maxFillW = math.max(1, meta.width - 2)
	local fillH = math.max(1, meta.height - 2)
	local fillW = math.floor(maxFillW * ratio + 0.5)

	if meta._lastFillW ~= fillW or meta._lastFillH ~= fillH then
		meta._lastFillW = fillW
		meta._lastFillH = fillH
		if fillW <= 0 then
			WindowSetShowing(name .. "Fill", false)
		else
			WindowSetShowing(name .. "Fill", true)
			WindowSetDimensions(name .. "Fill", fillW, fillH)
		end
	end

	if fillColor then
		local fr = math.floor((tonumber(fillColor.r) or 255) + 0.5)
		local fg = math.floor((tonumber(fillColor.g) or 255) + 0.5)
		local fb = math.floor((tonumber(fillColor.b) or 255) + 0.5)
		local fa = (fillColor.a ~= nil) and math.floor((tonumber(fillColor.a) or 1.0) * 1000 + 0.5) or -1
		local fKey = ((fr * 256 + fg) * 256 + fb) * 2048 + (fa + 1)
		if meta._lastFillColKey ~= fKey then
			meta._lastFillColKey = fKey
			meta.fillColor = fillColor
			UI.ApplyStyle(name .. "Fill", fillColor)
		end
	end
	if rightText ~= nil then
		if type(rightText) == "string" then
			meta.rawRightText = rightText
			local curLang = (Artemis.Locale and Artemis.Locale.GetLang and Artemis.Locale.GetLang()) or "ja"
			if meta._lastRightStr ~= rightText or meta._lastRightLang ~= curLang then
				meta._lastRightStr  = rightText
				meta._lastRightLang = curLang
				meta._lastRightWStr = nil
				LabelSetText(name .. "RightText", Artemis.W(rightText))
			end
		else
			local wRight = Artemis.W(rightText)
			if meta._lastRightWStr ~= wRight then
				meta._lastRightWStr = wRight
				meta._lastRightStr  = nil
				LabelSetText(name .. "RightText", wRight)
			end
		end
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
			local curLang = (Artemis.Locale and Artemis.Locale.GetLang and Artemis.Locale.GetLang()) or "ja"
			if meta._lastLeftStr ~= leftText or meta._lastLeftLang ~= curLang then
				meta._lastLeftStr  = leftText
				meta._lastLeftLang = curLang
				meta._lastLeftWStr = nil
				LabelSetText(name .. "LeftText", Artemis.W(leftText))
			end
		else
			local wLeft = Artemis.W(leftText)
			if meta._lastLeftWStr ~= wLeft then
				meta._lastLeftWStr = wLeft
				meta._lastLeftStr  = nil
				LabelSetText(name .. "LeftText", wLeft)
			end
		end
	end
	UI.UpdateGauge(name, tonumber(ratio) or 0, 1.0, rightText, fillColor)
end

function UI.ResizeGauge(name, newW, newH)
	local meta = UI.Gauges[name]
	if not DoesWindowNameExist(name) then
		return
	end
	local w = math.max(12, tonumber(newW) or (meta and meta.width) or 220)
	local h = math.max(6, tonumber(newH) or (meta and meta.height) or 18)
	WindowSetDimensions(name, w, h)
	if not meta then
		return
	end
	meta.width  = w
	meta.height = h
	local sc = tonumber(meta.fontScale) or UI.DEFAULT_GAUGE_SCALE
	if DoesWindowNameExist(name .. "LeftText") then
		WindowSetDimensions(
			name .. "LeftText",
			math.floor(math.floor(w * 0.55) / sc + 0.5),
			math.floor(h / sc + 0.5)
		)
	end
	if DoesWindowNameExist(name .. "RightText") then
		WindowSetDimensions(
			name .. "RightText",
			math.floor(math.floor(w * 0.65) / sc + 0.5),
			math.floor(h / sc + 0.5)
		)
	end
	local ratio = tonumber(meta.lastRatio)
	if ratio == nil then ratio = 1.0 end
	if ratio < 0 then ratio = 0 end
	if ratio > 1 then ratio = 1 end
	local maxFillW = math.max(1, w - 2)
	local fillH = math.max(1, h - 2)
	local fillW = math.floor(maxFillW * ratio + 0.5)
	meta._lastFillW = fillW
	meta._lastFillH = fillH
	if DoesWindowNameExist(name .. "Fill") then
		if fillW <= 0 then
			WindowSetShowing(name .. "Fill", false)
		else
			WindowSetShowing(name .. "Fill", true)
			WindowSetDimensions(name .. "Fill", fillW, fillH)
		end
	end
end

function UI.RefreshAllLocalizedText()
	local curLang = (Artemis.Locale and Artemis.Locale.GetLang and Artemis.Locale.GetLang()) or "ja"
	if UI.Labels then
		for lblName, meta in pairs(UI.Labels) do
			if meta then
				meta._lastSetStr  = nil
				meta._lastSetWStr = nil
				if type(meta.rawText) == "string" and DoesWindowNameExist(lblName) then
					local txt = meta.rawText
					local symW = UI.ApplyLabelLeadSymbol(lblName, meta, txt)
					if symW then
						LabelSetText(lblName, symW)
						meta._lastSetStr  = meta.rawText
						meta._lastSetLang = curLang
					else
						if meta.fitWidth and tonumber(meta.fitWidth) and tonumber(meta.fitWidth) > 20 then
							txt = UI.FitTextToWidth(txt, meta.font or "UO_DefaultText", meta.fontScale or UI.DEFAULT_LABEL_SCALE, meta.fitWidth, "..")
						end
						LabelSetText(lblName, Artemis.W(txt))
						if not meta.fitWidth then
							meta._lastSetStr  = meta.rawText
							meta._lastSetLang = curLang
						end
					end
				end
			end
		end
	end
	if UI.Buttons then
		for btnName, meta in pairs(UI.Buttons) do
			if meta and type(meta.rawText) == "string" and DoesWindowNameExist(btnName .. "Label") then
				if not UI.ApplyButtonLeadSymbol(btnName, meta, meta.rawText) then
					local txt = meta.rawText
					if meta.width and tonumber(meta.width) and tonumber(meta.width) >= 36 then
						txt = UI.FitTextToWidth(txt, meta.font or "UO_DefaultText", meta.fontScale or UI.DEFAULT_BUTTON_SCALE, tonumber(meta.width) - 4, "..")
					end
					LabelSetText(btnName .. "Label", Artemis.W(txt))
				end
			end
		end
	end
	if UI.Gauges then
		for gName, meta in pairs(UI.Gauges) do
			if meta and DoesWindowNameExist(gName) then
				meta._lastLeftStr   = nil
				meta._lastLeftWStr  = nil
				meta._lastRightStr  = nil
				meta._lastRightWStr = nil
				if type(meta.rawLeftText) == "string" and DoesWindowNameExist(gName .. "LeftText") then
					LabelSetText(gName .. "LeftText", Artemis.W(meta.rawLeftText))
					meta._lastLeftStr  = meta.rawLeftText
					meta._lastLeftLang = curLang
				end
				if type(meta.rawRightText) == "string" and DoesWindowNameExist(gName .. "RightText") then
					LabelSetText(gName .. "RightText", Artemis.W(meta.rawRightText))
					meta._lastRightStr  = meta.rawRightText
					meta._lastRightLang = curLang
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
	-- BUG-239: Ensure parent chain has handleInput=true BEFORE CreateWindowFromTemplate
	UI.EnableParentInputChain(parent)
	if not DoesWindowNameExist(name) then
		local tpl = opts.template or "ArtemisEditBoxTemplate"
		CreateWindowFromTemplate(name, tpl, parent)
	end
	if WindowSetHandleInput then
		WindowSetHandleInput(name, true)
		if DoesWindowNameExist(name .. "Input") then
			WindowSetHandleInput(name .. "Input", true)
		end
	end

	local rootWin = (UI.Windows[parent] and parent) or UI.ResolveRootWindow(parent) or parent
	local pScale  = UI.GetEffectiveParentScale(rootWin)
	local w = tonumber(opts.width) or 300
	local h = tonumber(opts.height) or 26
	WindowSetDimensions(name, w, h)
	WindowSetScale(name, pScale)

	local effectiveFont = opts.font or "UO_Chat_UMEGOTHIC_13pt"
	if DoesWindowNameExist(name .. "Input") then
		if TextEditBoxSetFont then
			local resolvedFont = (UI.ResolveCrispFont and UI.ResolveCrispFont(effectiveFont, name)) or effectiveFont
			pcall(TextEditBoxSetFont, name .. "Input", resolvedFont)
		end
		if opts.fontScale then
			WindowSetScale(name .. "Input", pScale * (tonumber(opts.fontScale) or 1.0))
		end
	end

	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	local editBg = UI.ResolveSurfaceColor(name, opts.bg, theme.InputBG or { r = 10, g = 14, b = 22, a = 0.96 }, false)
	local editBdr = UI.ResolveSurfaceColor(name, opts.border, theme.BtnPrimaryBorder or { r = 56, g = 189, b = 248, a = 0.95 }, true)
	UI.ApplyStyle(name .. "BG", editBg)
	UI.ApplyStyle(name .. "Border", editBdr)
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
		font            = effectiveFont,
		fontScale       = opts.fontScale,
		rawBg           = opts.bg,
		rawBorder       = opts.border,
		hasCustomBg     = (opts.bg ~= nil),
		hasCustomBorder = (opts.border ~= nil),
		onEnter         = opts.onEnter,
		onEscape        = opts.onEscape,
	}
	UI.RegisterWindowChild(rootWin, "edits", name .. "Input")
	UI.EnableParentInputChain(parent)
	return name
end

function UI.ApplyThemeToAll()
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	for winName, meta in pairs(UI.Windows) do
		if meta and not UI.IsExcludedFromLightInk(winName) and DoesWindowNameExist(winName) then
			meta.bg = UI.ResolveSurfaceColor(winName, meta.rawBg, theme.WindowBG or { r = 16, g = 20, b = 28, a = 0.90 }, false)
			UI.ApplyStyle(winName .. "BG", meta.bg)
			meta.border = UI.ResolveSurfaceColor(winName, meta.rawBorder, theme.WindowBorder or { r = 52, g = 68, b = 92, a = 0.95 }, true)
			UI.ApplyStyle(winName .. "Border", meta.border)
			if meta.showAccent ~= false and not meta.hasCustomAccent then
				UI.ApplyStyle(winName .. "Accent", theme.WindowAccent or { r = 56, g = 189, b = 248, a = 1.0 })
			end
		end
	end

	for cardName, meta in pairs(UI.Cards) do
		if meta and not meta.isParchment and not UI.IsExcludedFromLightInk(cardName) and DoesWindowNameExist(cardName) then
			meta.bg = UI.ResolveSurfaceColor(cardName, meta.rawBg, theme.CardBG or { r = 24, g = 30, b = 42, a = 0.88 }, false)
			UI.ApplyStyle(cardName .. "BG", meta.bg)
			meta.border = UI.ResolveSurfaceColor(cardName, meta.rawBorder, theme.CardBorder or { r = 40, g = 52, b = 72, a = 0.90 }, true)
			UI.ApplyStyle(cardName .. "Border", meta.border)
			if meta.noStripe and DoesWindowNameExist(cardName .. "BGStripe") then
				WindowSetShowing(cardName .. "BGStripe", false)
			end
		end
	end

	for divName, meta in pairs(UI.Dividers) do
		if meta and not meta.isParchment and not UI.IsExcludedFromLightInk(divName) and DoesWindowNameExist(divName) then
			meta.color = UI.ResolveSurfaceColor(
				divName,
				meta.rawColor,
				theme.Divider or { r = 62, g = 82, b = 112, a = 0.85 },
				not meta.isRectSurface,
				meta.isRectSurface and "header" or nil
			)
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
			elseif meta.isFlatNav then
				UI.ApplyFlatNavVisual(btnName, meta, false)
			else
				local palBg, palBorder = UI.GetButtonPalette(meta.style)
				local isCardBlendedBtn = (type(meta.rawBg) == "table" and type(meta.rawBorder) == "table"
					and meta.rawBg.r == meta.rawBorder.r and meta.rawBg.g == meta.rawBorder.g and meta.rawBg.b == meta.rawBorder.b)
				local btnRole = (not isCardBlendedBtn and not string.find(btnName, "SelectBtn", 1, true)) and "button" or nil
				local useBg = (meta.isIconButton and meta.hasCustomBg)
					and meta.bg
					or UI.ResolveSurfaceColor(btnName, meta.rawBg, palBg, false, btnRole)
				local useBdr = (meta.isIconButton and meta.hasCustomBorder)
					and meta.border
					or (isCardBlendedBtn and useBg or UI.ResolveSurfaceColor(btnName, meta.rawBorder, palBorder, true, btnRole))
				if useBg then
					meta.bg = useBg
					UI.ApplyStyle(btnName .. "BG", useBg)
				end
				if useBdr then
					meta.border = useBdr
					UI.ApplyStyle(btnName .. "Border", useBdr)
				end
				if meta.rawHoverBg then
					meta.hoverBg = UI.ResolveSurfaceColor(btnName, meta.rawHoverBg, theme.BtnHoverBG, false, btnRole)
				end
				if meta.rawHoverBorder then
					meta.hoverBorder = UI.ResolveSurfaceColor(btnName, meta.rawHoverBorder, theme.BtnHoverBorder, true, btnRole)
				end
				if meta.noStripe and DoesWindowNameExist(btnName .. "BGStripe") then
					WindowSetShowing(btnName .. "BGStripe", false)
				end
				if not meta.isIconButton and DoesWindowNameExist(btnName .. "Label") then
					UI.ApplyButtonTextColor(btnName, meta, true, nil, true)
				end
			end
			if meta._autoLeadSym and DoesWindowNameExist(btnName .. "Icon") and Artemis and Artemis.Locale and Artemis.Locale.ResolveSymbolTint then
				local isLight = (theme.IsLightTheme == true) and (not UI.IsExcludedFromLightInk(btnName))
				local useLightTint = isLight and (meta.isFlatNav or meta.style == "default" or meta.style == nil)
				local tc = Artemis.Locale.ResolveSymbolTint(meta._autoLeadSym, useLightTint, theme)
				WindowSetTintColor(btnName .. "Icon", tc.r or 230, tc.g or 240, tc.b or 255)
			end
		end
	end

	for lblName, meta in pairs(UI.Labels) do
		if meta then
			meta._lastSetStr  = nil
			meta._lastSetWStr = nil
			if DoesWindowNameExist(lblName) and not UI.IsExcludedFromLightInk(lblName) then
				if meta.font then
					UI.ApplyWidgetFont(lblName, meta.font, lblName)
				end
				UI.ApplyTextColor(lblName, meta.baseColor or { r = 241, g = 245, b = 249 }, true)
				if meta._autoLeadSym and DoesWindowNameExist(lblName .. "SymIcon") and Artemis and Artemis.Locale and Artemis.Locale.ResolveSymbolTint then
					local isLight = (theme.IsLightTheme == true)
					local tc = Artemis.Locale.ResolveSymbolTint(meta._autoLeadSym, isLight, theme)
					WindowSetTintColor(lblName .. "SymIcon", tc.r or 230, tc.g or 240, tc.b or 255)
				end
			end
		end
	end

	for gName, meta in pairs(UI.Gauges) do
		if meta then
			meta._lastFillColKey = nil
			if not UI.IsExcludedFromLightInk(gName) and DoesWindowNameExist(gName) then
				if not meta.hasCustomBg then
					UI.ApplyStyle(gName .. "BG", theme.GaugeBG or { r = 10, g = 14, b = 20, a = 0.92 })
				end
				if not meta.hasCustomBorder then
					UI.ApplyStyle(gName .. "Border", theme.GaugeBorder or { r = 38, g = 48, b = 66, a = 0.95 })
				end
			end
		end
	end

	for inputName, meta in pairs(UI.Edits) do
		if meta and meta.boxName and DoesWindowNameExist(meta.boxName) then
			local editBg = UI.ResolveSurfaceColor(meta.boxName, meta.rawBg, theme.InputBG or { r = 10, g = 14, b = 22, a = 0.96 }, false)
			local editBdr = UI.ResolveSurfaceColor(meta.boxName, meta.rawBorder, theme.BtnPrimaryBorder or { r = 56, g = 189, b = 248, a = 0.95 }, true)
			UI.ApplyStyle(meta.boxName .. "BG", editBg)
			UI.ApplyStyle(meta.boxName .. "Border", editBdr)
			local baseFont = meta.font or "UO_Chat_UMEGOTHIC_13pt"
			meta.font = baseFont
			if TextEditBoxSetFont and DoesWindowNameExist(inputName) then
				local resolvedFont = (UI.ResolveCrispFont and UI.ResolveCrispFont(baseFont, meta.boxName)) or baseFont
				pcall(TextEditBoxSetFont, inputName, resolvedFont)
			end
			if TextEditBoxSetTextColor and DoesWindowNameExist(inputName) and not UI.IsExcludedFromLightInk(meta.boxName) then
				if theme.IsLightTheme then
					local tp = theme.TextPrimary or { r = 36, g = 16, b = 2 }
					TextEditBoxSetTextColor(inputName, tp.r, tp.g, tp.b)
				else
					TextEditBoxSetTextColor(inputName, 240, 245, 255)
				end
				-- BUG-202: Bounce existing input text so UOSA rebuilds glyph vertices with the new font/color immediately
				if TextEditBoxGetText and TextEditBoxSetText then
					local okT, curW = pcall(TextEditBoxGetText, inputName)
					if okT and curW and curW ~= L"" then
						pcall(TextEditBoxSetText, inputName, L"")
						pcall(TextEditBoxSetText, inputName, curW)
					end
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

-- R-01-94: Explicitly release CEditBox focus so UOSA.exe detaches IME (ImmAssociateContext NULL)
function UI.BlurEditBox(nameOrInput)
	if type(nameOrInput) ~= "string" or nameOrInput == "" then return end
	if DoesWindowNameExist(nameOrInput) then
		pcall(WindowAssignFocus, nameOrInput, false)
	end
	local inp = nameOrInput .. "Input"
	if DoesWindowNameExist(inp) then
		pcall(WindowAssignFocus, inp, false)
	end
end

function UI.BlurWindowEditBoxes(winName)
	if type(winName) ~= "string" or winName == "" or type(UI.Edits) ~= "table" or not WindowAssignFocus then return end
	local bucket = UI._WindowChildren and UI._WindowChildren[winName]
	if bucket then
		for inputName in pairs(bucket.edits) do
			if UI.Edits[inputName] and DoesWindowNameExist(inputName) then
				pcall(WindowAssignFocus, inputName, false)
			end
		end
		return
	end
	local winLen = string.len(winName)
	for inputName, meta in pairs(UI.Edits) do
		if type(inputName) == "string" and DoesWindowNameExist(inputName) then
			if (meta and (meta.parentWindow == winName or meta.rootWindow == winName or meta.parent == winName))
				or string.sub(inputName, 1, winLen) == winName then
				pcall(WindowAssignFocus, inputName, false)
			end
		end
	end
end

-- BUG-341 / BUG-369: Release focus on any active UIBuilder EditBox when clicking buttons or window backgrounds
-- so UOSA.exe detaches Windows IME immediately instead of leaving IME active without pressing Enter.
-- Optional `exceptInput` preserves focus on the EditBox currently being clicked.
function UI.BlurAllEditBoxes(onlyIfFocused, exceptInput)
	if type(UI.Edits) ~= "table" or not WindowAssignFocus then return end
	local hasFocusFn = (type(WindowHasFocus) == "function")
	for inputName, _ in pairs(UI.Edits) do
		if type(inputName) == "string" and inputName ~= exceptInput and DoesWindowNameExist(inputName) then
			if (not onlyIfFocused) or (not hasFocusFn) or (WindowHasFocus(inputName) == true) then
				pcall(WindowAssignFocus, inputName, false)
			end
		end
	end
end

-- BUG-369: Check if the current mouse screen coordinates fall inside any visible UIBuilder EditBox
-- belonging to `onlyRootWin` (or any visible root window if nil). Guards against parent OnLButtonDown
-- firing before or after child EditBox click events.
function UI.IsMouseInsideAnyEditBox(onlyRootWin)
	if type(UI.Edits) ~= "table" then return false, nil end
	if not (SystemData and SystemData.MousePosition and WindowGetScreenPosition and WindowGetDimensions and WindowGetShowing) then
		return false, nil
	end
	local mx = tonumber(SystemData.MousePosition.x)
	local my = tonumber(SystemData.MousePosition.y)
	if not mx or not my then return false, nil end

	local editKeys = (onlyRootWin and UI._WindowChildren and UI._WindowChildren[onlyRootWin] and UI._WindowChildren[onlyRootWin].edits) or UI.Edits
	for inputName, _ in pairs(editKeys) do
		local meta = UI.Edits[inputName]
		if meta and type(inputName) == "string" and DoesWindowNameExist(inputName) then
			local boxName = (meta and meta.boxName) or inputName
			if DoesWindowNameExist(boxName) then
				local rootWin = (meta and meta.rootWindow) or (UI.ResolveRootWindow and UI.ResolveRootWindow(boxName))
				if (not onlyRootWin) or (rootWin == onlyRootWin) then
					local visible = (WindowGetShowing(boxName) == true) and (WindowGetShowing(inputName) == true)
					if visible and rootWin and DoesWindowNameExist(rootWin) and WindowGetShowing(rootWin) ~= true then
						visible = false
					end
					if visible and meta and meta.parentWindow and DoesWindowNameExist(meta.parentWindow) and WindowGetShowing(meta.parentWindow) ~= true then
						visible = false
					end
					if visible then
						local sx, sy = WindowGetScreenPosition(boxName)
						local bw, bh = WindowGetDimensions(boxName)
						local sc = (WindowGetScale and tonumber(WindowGetScale(boxName))) or 1.0
						if sx and sy and bw and bh and bw > 0 and bh > 0 and sc > 0 then
							if mx >= (sx - 2) and mx <= (sx + bw * sc + 2) and my >= (sy - 2) and my <= (sy + bh * sc + 2) then
								return true, inputName
							end
						end
					end
				end
			end
		end
	end
	return false, nil
end

-- BUG-369: Preserve EditBox keyboard/IME focus on click (including outer 6px padding clicks),
-- detach IME from any *other* EditBox, and block parent window/card bubbling from blurring or dragging.
function UI.OnEditBoxLButtonDown()
	local active = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not active or active == "" then return end
	local inputName = active
	if not (UI.Edits and UI.Edits[inputName]) then
		if string.sub(active, -5) ~= "Input" and DoesWindowNameExist(active .. "Input") then
			inputName = active .. "Input"
		end
	end
	local meta = UI.Edits and UI.Edits[inputName]
	local rootWin = (meta and meta.rootWindow) or (UI.ResolveRootWindow and UI.ResolveRootWindow(inputName))
	local nowT = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local curMX = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.x)) or 0
	local curMY = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y)) or 0
	UI._PendingButtonClick = nil
	UI._LastEditBoxClick = {
		input  = inputName,
		root   = rootWin,
		time   = nowT,
		mouseX = curMX,
		mouseY = curMY,
	}
	if UI.BlurAllEditBoxes then
		UI.BlurAllEditBoxes(true, inputName)
	end
	if DoesWindowNameExist(inputName) and WindowAssignFocus then
		if (type(WindowHasFocus) ~= "function") or (WindowHasFocus(inputName) ~= true) then
			pcall(WindowAssignFocus, inputName, true)
		end
	end
	if rootWin and DoesWindowNameExist(rootWin) then
		WindowSetMoving(rootWin, false)
	end
end

function UI.OnEditBoxEnter()
	local inputName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not inputName then return end
	local meta = UI.Edits[inputName]
	if not (meta and meta.keepFocusOnEnter) then
		WindowAssignFocus(inputName, false)
	end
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
	-- BUG-239: Ensure parent chain has handleInput=true BEFORE CreateWindowFromTemplate
	UI.EnableParentInputChain(parent)
	if not DoesWindowNameExist(name) then
		CreateWindowFromTemplate(name, "ArtemisSliderBarTemplate", parent)
	end
	if WindowSetHandleInput then
		WindowSetHandleInput(name, true)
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
	UI.RegisterWindowChild(rootWin, "sliders", name)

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
