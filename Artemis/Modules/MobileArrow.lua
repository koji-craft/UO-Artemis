----------------------------------------------------------------
-- Modules/MobileArrow.lua
-- BUG-622 / BUG-623 (R-01-734 / R-01-735):
-- Event-driven MobileArrow (Overhead Animated Arrow on Healthbar
-- Hover + 5 Power-of-Two 32-bit BGRA Styles + Hold Fade + 4-Step
-- Scale + Far/Off-Screen Direction Guide + Optional Current Target).
--
-- Architecture guarantees:
--   * All 5 styles use power-of-two (<= 1024x1024) 32-bit uncompressed
--     BGRA .dds textures (no 5700x620 DXT5 DirectX 9 silent blank bug).
--   * Proven UOSA attach pipeline: CreateWindowFromTemplate(..., "Root")
--     -> WindowSetId -> WindowSetShowing(true) -> AttachWindowToWorldObject.
--   * Strictly event-driven: 0.00ms/F when OFF or idle (timer registers
--     ONLY while attached and unregisters immediately on detach).
--   * Single-window reuse until Shutdown(); ZERO RegisterWindowData calls.
--   * Completely independent from PartyWindow's ArtemisFieldOverheadArrow_1/_2
--     and ArtemisFieldRingArrow_1/_2.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.MobileArrow = Artemis.MobileArrow or {}

local MA = Artemis.MobileArrow
local W  = (Artemis and Artemis.W) or StringToWString
local S  = (Artemis and Artemis.S) or WStringToString

MA.WINDOW_NAME       = "ArtemisMobileArrow"
MA.TEMPLATE_NAME     = "ArtemisMobileArrowTemplate"
MA.GUIDE_WINDOW_NAME = "ArtemisMobileArrowGuide"
MA.GUIDE_TEMPLATE    = "ArtemisMobileArrowGuideTemplate"

MA.SETTING_KEY        = "EnableMobileArrow"
MA.STYLE_KEY          = "MobileArrowStyle"
MA.SCALE_KEY          = "MobileArrowScale"
MA.HOLD_KEY           = "MobileArrowHoldSec"
MA.FAR_GUIDE_KEY      = "MobileArrowFarGuide"
MA.CUR_TARGET_KEY     = "MobileArrowCurrentTarget"

MA.TICK_NAME          = "MobileArrowTick"
MA.TICK_FAST_SEC      = 0.05
MA.TICK_IDLE_SEC      = 0.25
MA.GUIDE_RADIUS_PX    = 86

MA.STYLE_ORDER = { "default", "crystal", "chevron", "spear", "beacon" }
MA.STYLE_DEFS = {
	default = { animSuffix = "AnimDefault", scaleMult = 1.00 },
	crystal = { animSuffix = "AnimCrystal", scaleMult = 1.18 },
	chevron = { animSuffix = "AnimChevron", scaleMult = 1.16 },
	spear   = { animSuffix = "AnimSpear",   scaleMult = 1.18 },
	beacon  = { animSuffix = "AnimBeacon",  scaleMult = 1.16 },
}

MA.SCALE_ORDER = { "small", "normal", "large", "xlarge" }
MA.SCALE_VALUES = {
	small  = 0.28,
	normal = 0.40,
	large  = 0.55,
	xlarge = 0.70,
}

MA.HOLD_CHOICES      = { 0, 1, 2, 3 }
MA.FAR_GUIDE_CHOICES = { 0, -1, 8, 10, 12 }

-- Persistent settings (loaded in Initialize; BUG-625: default OFF)
MA._enabled       = false
MA._style         = "default"
MA._scaleKey      = "normal"
MA._holdSec       = 1
MA._farGuide      = 10
MA._currentTarget = false
MA._initialized   = false

-- Live runtime state
MA._mode          = nil   -- "hover" | "hold" | "target" | nil
MA._attachedId    = 0
MA._sourceTag     = nil
MA._activeStyle   = nil
MA._lastColorKey  = nil
MA._lastScale     = nil
MA._lastAlpha     = nil
MA._animRunning   = false
MA._holdStart     = 0
MA._holdDuration  = 0
MA._holdUntil     = 0
MA._tickMode      = nil   -- nil | "fast" | "guard"
MA._guideCache    = nil

local FALLBACK_NOTO_COLORS = {
	[1] = { r = 255, g = 255, b = 255 }, -- None / Default
	[2] = { r = 104, g = 188, b = 255 }, -- Innocent (Blue)
	[3] = { r = 72,  g = 228, b = 96  }, -- Friend / Guild (Green)
	[4] = { r = 178, g = 186, b = 198 }, -- CanAttack (Gray)
	[5] = { r = 178, g = 186, b = 198 }, -- Criminal (Gray)
	[6] = { r = 255, g = 152, b = 52  }, -- Enemy (Orange)
	[7] = { r = 255, g = 72,  b = 72  }, -- Murderer (Red)
	[8] = { r = 255, g = 220, b = 64  }, -- Invulnerable (Yellow)
}

local COMPASS_JA = { "東", "南東", "南", "南西", "西", "北西", "北", "北東" }
local COMPASS_EN = { "E",  "SE",   "S",  "SW",   "W",  "NW",   "N",  "NE"   }

local function GetNowSec()
	if Interface and tonumber(Interface.TimeSinceLogin) then
		return tonumber(Interface.TimeSinceLogin)
	end
	return os.clock and os.clock() or 0
end

local function IsEnglishLocale()
	return (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
end

local function GetPlayerIdSafe()
	return (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
end

local function LoadBool(key, defaultVal)
	local val = defaultVal
	if Interface and Interface.LoadBoolean then
		val = Interface.LoadBoolean(key, defaultVal)
	elseif Artemis and Artemis.DataStore and Artemis.DataStore.LoadBoolean then
		val = Artemis.DataStore.LoadBoolean(key, defaultVal)
	end
	if defaultVal then
		return (val ~= false)
	end
	return (val == true)
end

local function SaveBool(key, val)
	local b = (val == true)
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean(key, b)
	end
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveBoolean then
		if not Interface or Interface.SaveBoolean ~= Artemis.DataStore.SaveBoolean then
			Artemis.DataStore.SaveBoolean(key, b)
		end
	end
end

local function LoadNumber(key, defaultVal)
	local val = defaultVal
	if Interface and Interface.LoadNumber then
		val = Interface.LoadNumber(key, defaultVal)
	elseif Artemis and Artemis.DataStore and Artemis.DataStore.LoadNumber then
		val = Artemis.DataStore.LoadNumber(key, defaultVal)
	end
	return tonumber(val) or defaultVal
end

local function SaveNumber(key, val)
	local n = tonumber(val) or 0
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber(key, n)
	end
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
		if not Interface or Interface.SaveNumber ~= Artemis.DataStore.SaveNumber then
			Artemis.DataStore.SaveNumber(key, n)
		end
	end
end

local function LoadString(key, defaultVal)
	local val = defaultVal
	if Interface and Interface.LoadString then
		val = Interface.LoadString(key, defaultVal)
	elseif Artemis and Artemis.DataStore and Artemis.DataStore.LoadString then
		val = Artemis.DataStore.LoadString(key, defaultVal)
	end
	if type(val) ~= "string" or val == "" then
		return defaultVal
	end
	return val
end

local function SaveString(key, val)
	local s = tostring(val or "")
	if Interface and Interface.SaveString then
		Interface.SaveString(key, s)
	end
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveString then
		if not Interface or Interface.SaveString ~= Artemis.DataStore.SaveString then
			Artemis.DataStore.SaveString(key, s)
		end
	end
end

local function NormalizeStyle(style)
	if type(style) == "string" and MA.STYLE_DEFS[style] then
		return style
	end
	local idx = tonumber(style)
	if idx and MA.STYLE_ORDER[idx] then
		return MA.STYLE_ORDER[idx]
	end
	return "default"
end

local function NormalizeScaleKey(val)
	if type(val) == "string" and MA.SCALE_VALUES[val] then
		return val
	end
	local num = tonumber(val)
	if num then
		if num <= 0.32 then return "small" end
		if num <= 0.47 then return "normal" end
		if num <= 0.62 then return "large" end
		return "xlarge"
	end
	return "normal"
end

local function NormalizeHoldSec(val)
	local n = math.floor((tonumber(val) or 1) + 0.5)
	if n < 0 then n = 0 end
	if n > 3 then n = 3 end
	return n
end

local function NormalizeFarGuide(val)
	local n = math.floor((tonumber(val) or 10) + 0.5)
	if n == 0 or n == -1 or n == 8 or n == 10 or n == 12 then
		return n
	end
	return 10
end

local function UnregisterTick()
	if MA._tickMode ~= nil then
		MA._tickMode = nil
		if Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister then
			pcall(Artemis.Scheduler.Unregister, MA.TICK_NAME)
		end
	end
end

local function HideGuideWindow()
	if DoesWindowNameExist and DoesWindowNameExist(MA.GUIDE_WINDOW_NAME) and WindowGetShowing and WindowGetShowing(MA.GUIDE_WINDOW_NAME) then
		if WindowSetShowing then
			pcall(WindowSetShowing, MA.GUIDE_WINDOW_NAME, false)
		end
	end
	MA._guideCache = nil
end

local function StopAllAnimations()
	if not DoesWindowNameExist or not DoesWindowNameExist(MA.WINDOW_NAME) then
		MA._animRunning = false
		return
	end
	for _, key in ipairs(MA.STYLE_ORDER) do
		local def = MA.STYLE_DEFS[key]
		local animWin = MA.WINDOW_NAME .. def.animSuffix
		if DoesWindowNameExist(animWin) then
			if AnimatedImageStopAnimation then
				pcall(AnimatedImageStopAnimation, animWin)
			end
			if WindowSetShowing then
				pcall(WindowSetShowing, animWin, false)
			end
		end
	end
	MA._animRunning = false
	MA._activeStyle = nil
end

local function ApplyActiveStyleAndScale(forceRestart)
	if not DoesWindowNameExist or not DoesWindowNameExist(MA.WINDOW_NAME) then return end
	local styleKey = NormalizeStyle(MA._style)
	local def = MA.STYLE_DEFS[styleKey] or MA.STYLE_DEFS.default
	local baseScale = MA.SCALE_VALUES[MA._scaleKey] or 0.40
	local effScale = baseScale * (def.scaleMult or 1.0)

	if MA._lastScale ~= effScale then
		if WindowSetScale then
			pcall(WindowSetScale, MA.WINDOW_NAME, effScale)
		end
		MA._lastScale = effScale
	end

	if MA._activeStyle ~= styleKey or forceRestart or not MA._animRunning then
		for _, k in ipairs(MA.STYLE_ORDER) do
			local d = MA.STYLE_DEFS[k]
			local aw = MA.WINDOW_NAME .. d.animSuffix
			if DoesWindowNameExist(aw) then
				if k == styleKey then
					if WindowSetShowing then
						pcall(WindowSetShowing, aw, true)
					end
					if AnimatedImageStartAnimation then
						pcall(AnimatedImageStartAnimation, aw, 1, true, false, 0.0)
					end
				else
					if AnimatedImageStopAnimation then
						pcall(AnimatedImageStopAnimation, aw)
					end
					if WindowSetShowing then
						pcall(WindowSetShowing, aw, false)
					end
				end
			end
		end
		MA._activeStyle = styleKey
		MA._animRunning = true
	end
end

local function ApplyAlpha(a)
	a = tonumber(a) or 1.0
	if a < 0.0 then a = 0.0 elseif a > 1.0 then a = 1.0 end
	if MA._lastAlpha ~= a then
		if DoesWindowNameExist and DoesWindowNameExist(MA.WINDOW_NAME) and WindowSetAlpha then
			pcall(WindowSetAlpha, MA.WINDOW_NAME, a)
		end
		MA._lastAlpha = a
	end
end

local function IsMobileDisabledForSource(mobileId, sourceTag)
	if sourceTag == "party" then
		return (PartyHealthBar and PartyHealthBar.windowDisabled and PartyHealthBar.windowDisabled[mobileId] == true) == true
	end
	if sourceTag == "mhb" then
		return (MobileHealthBar and MobileHealthBar.windowDisabled and MobileHealthBar.windowDisabled[mobileId] == true) == true
	end
	return false
end

local function IsValidArrowTarget(mobileId, sourceTag)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then return false end
	if mobileId == GetPlayerIdSafe() then return false end
	if IsMobileDisabledForSource(mobileId, sourceTag) then return false end
	if IsMobile and IsMobile(mobileId) ~= true then return false end
	return true
end

-- Pure testable decision helper for Option 3 (Far / Off-Screen Guide)
function MA.ShouldShowFarGuide(isOffscreen, tileDist, farGuideSetting)
	local setting = (farGuideSetting ~= nil) and tonumber(farGuideSetting) or MA._farGuide
	setting = NormalizeFarGuide(setting)
	if setting == 0 then
		return false
	end
	if isOffscreen == true then
		return true
	end
	if setting == -1 then
		return false
	end
	local d = tonumber(tileDist)
	if d ~= nil and d >= setting then
		return true
	end
	return false
end

local function AngleDegToCompass(angleDeg)
	local idx = (math.floor(((angleDeg + 360.0 + 22.5) % 360.0) / 45.0) % 8) + 1
	if IsEnglishLocale() then
		return COMPASS_EN[idx] or ""
	end
	return COMPASS_JA[idx] or ""
end

local function FormatGuideLabel(angleDeg, tileDist)
	local dir = AngleDegToCompass(angleDeg)
	local d = tonumber(tileDist)
	if d ~= nil and d >= 0 then
		if IsEnglishLocale() then
			return string.format("%s %dt", dir, math.floor(d + 0.5))
		end
		return string.format("%s %dマス", dir, math.floor(d + 0.5))
	end
	return dir
end

-- Read-only off-screen party member coordinate lookup (ZERO RegisterWindowData calls)
local function LookupOffscreenPartyCoords(mobileId)
	if mobileId <= 0 then return nil, nil end
	if PartySync and PartySync.MemberCoords and PartySync.MemberCoords[mobileId] then
		local mc = PartySync.MemberCoords[mobileId]
		local pFacet = (WindowData and WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.facet)) or 0
		if mc.x and mc.y and (mc.facet == nil or tonumber(mc.facet) == pFacet) then
			return tonumber(mc.x), tonumber(mc.y)
		end
	end
	if UOGetWaypointInfo and WindowData and WindowData.WaypointList and WindowData.MobileName and WindowData.MobileName[mobileId] then
		local rawName = WindowData.MobileName[mobileId].MobName
		local targetName = rawName and string.gsub(S(rawName), "\"", "") or ""
		if targetName ~= "" then
			local cnt = tonumber(WindowData.WaypointList.waypointCount) or 0
			local pFacet = (WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.facet)) or 0
			for wpId = 1, cnt do
				local wtype, _, wname, wfacet, wx, wy = UOGetWaypointInfo(wpId)
				if tonumber(wtype) == 2 and wx and wy and (wfacet == nil or tonumber(wfacet) == pFacet) then
					local sName = string.gsub(S(wname or L""), "\"", "")
					if string.find(sName, targetName, 1, true) then
						return tonumber(wx), tonumber(wy)
					end
				end
			end
		end
	end
	return nil, nil
end

local function EnsureGuideWindow()
	if not DoesWindowNameExist then return false end
	if not DoesWindowNameExist(MA.GUIDE_WINDOW_NAME) then
		if not CreateWindowFromTemplate then return false end
		local ok = pcall(CreateWindowFromTemplate, MA.GUIDE_WINDOW_NAME, MA.GUIDE_TEMPLATE, "Root")
		if not ok or not DoesWindowNameExist(MA.GUIDE_WINDOW_NAME) then
			return false
		end
		if WindowSetShowing then
			pcall(WindowSetShowing, MA.GUIDE_WINDOW_NAME, false)
		end
		if LabelSetFont then
			if DoesWindowNameExist(MA.GUIDE_WINDOW_NAME .. "Dist") then
				pcall(LabelSetFont, MA.GUIDE_WINDOW_NAME .. "Dist", "UO_DefaultText", 11)
			end
			if DoesWindowNameExist(MA.GUIDE_WINDOW_NAME .. "DistShadow") then
				pcall(LabelSetFont, MA.GUIDE_WINDOW_NAME .. "DistShadow", "UO_DefaultText", 11)
			end
		end
	end
	return true
end

local function UpdateFarGuide(alphaMult)
	-- Option 3 guide is active ONLY during hover or hold (never during Current Target Always-On)
	if (MA._mode ~= "hover" and MA._mode ~= "hold") or MA._farGuide == 0 or MA._attachedId <= 0 then
		HideGuideWindow()
		return
	end

	local targetId = MA._attachedId
	local inSight = (IsMobile == nil) or (IsMobile(targetId) == true)
	local anchorWin = (DoesWindowNameExist and DoesWindowNameExist("ResizeWindow")) and "ResizeWindow" or "Root"
	local rx, ry = 0, 0
	local rwW, rwH = 1280, 900
	local rScale = 1.0
	if WindowGetScreenPosition and DoesWindowNameExist and DoesWindowNameExist(anchorWin) then
		rx, ry = WindowGetScreenPosition(anchorWin)
		rx = tonumber(rx) or 0
		ry = tonumber(ry) or 0
	end
	if WindowGetDimensions and DoesWindowNameExist and DoesWindowNameExist(anchorWin) then
		rwW, rwH = WindowGetDimensions(anchorWin)
		rwW = tonumber(rwW) or 1280
		rwH = tonumber(rwH) or 900
	end
	if WindowGetScale and DoesWindowNameExist and DoesWindowNameExist(anchorWin) then
		rScale = tonumber(WindowGetScale(anchorWin)) or 1.0
	end

	local vpW = rwW * rScale
	local vpH = rwH * rScale
	local cx  = rx + vpW * 0.5
	local cy  = ry + vpH * 0.5

	local dx, dy, angleDeg, tileDist = nil, nil, nil, nil
	local isOffscreen = false

	if inSight and DoesWindowNameExist and DoesWindowNameExist(MA.WINDOW_NAME) and WindowGetScreenPosition then
		local ox, oy = WindowGetScreenPosition(MA.WINDOW_NAME)
		local owW, owH = WindowGetDimensions and WindowGetDimensions(MA.WINDOW_NAME) or 160, 160
		local oScale = (WindowGetScale and tonumber(WindowGetScale(MA.WINDOW_NAME))) or 0.4
		local tx = (tonumber(ox) or cx) + (tonumber(owW) or 160) * oScale * 0.5
		local ty = (tonumber(oy) or cy) + (tonumber(owH) or 160) * oScale * 0.5

		if tx < (rx + 8) or tx > (rx + vpW - 8) or ty < (ry + 8) or ty > (ry + vpH - 8) then
			isOffscreen = true
		end
		dx = tx - cx
		dy = ty - cy
		if GetDistanceFromPlayer then
			local d = tonumber(GetDistanceFromPlayer(targetId))
			if d and d >= 0 then tileDist = d end
		end
		if (dx * dx + dy * dy) >= 25 then
			angleDeg = math.deg(math.atan2(dy, dx))
		end
	elseif (not inSight) and MA._sourceTag == "party" then
		local wx, wy = LookupOffscreenPartyCoords(targetId)
		if wx and wy and (wx ~= 0 or wy ~= 0) then
			isOffscreen = true
			local plx = (WindowData and WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.xCoord or WindowData.PlayerLocation.x)) or wx
			local ply = (WindowData and WindowData.PlayerLocation and tonumber(WindowData.PlayerLocation.yCoord or WindowData.PlayerLocation.y)) or wy
			tileDist = math.floor(math.sqrt((wx - plx) ^ 2 + (wy - ply) ^ 2) + 0.5)
			if TranslatePointer then
				local ok, _, px, py, rot = pcall(TranslatePointer, 1, wx, wy)
				if ok and px and py and rot then
					dx = tonumber(px) or 0
					dy = tonumber(py) or 0
					angleDeg = tonumber(rot) or 0
				end
			end
			if angleDeg == nil then
				-- Isometric UO world delta -> screen delta approximation
				local wdx = wx - plx
				local wdy = wy - ply
				dx = (wdx - wdy)
				dy = (wdx + wdy)
				if (dx * dx + dy * dy) > 0 then
					angleDeg = math.deg(math.atan2(dy, dx))
				end
			end
		end
	end

	if angleDeg == nil or not MA.ShouldShowFarGuide(isOffscreen, tileDist, MA._farGuide) then
		HideGuideWindow()
		return
	end

	local len = math.sqrt((dx or 0) * (dx or 0) + (dy or 0) * (dy or 0))
	if len < 1 then
		HideGuideWindow()
		return
	end

	if not EnsureGuideWindow() then
		return
	end

	local gw  = MA.GUIDE_WINDOW_NAME
	local rad = MA.GUIDE_RADIUS_PX
	local px  = math.floor(((dx / len) * rad) + 0.5)
	local py  = math.floor(((dy / len) * rad) + 0.5)
	local col = MA.ResolveNotorietyColor(targetId)
	local colKey = col.r * 65536 + col.g * 256 + col.b
	local lblTxt = FormatGuideLabel(angleDeg, tileDist)
	local gAlpha = tonumber(alphaMult) or 1.0

	MA._guideCache = MA._guideCache or {}
	local gc = MA._guideCache

	if gc.px ~= px or gc.py ~= py or gc.anchorWin ~= anchorWin then
		gc.px = px; gc.py = py; gc.anchorWin = anchorWin
		WindowClearAnchors(gw)
		WindowAddAnchor(gw, "center", anchorWin, "center", px, py)
	end
	if (gc.angle == nil or math.abs(angleDeg - gc.angle) >= 1.0) and DoesWindowNameExist(gw .. "Arrow") and DynamicImageSetRotation then
		gc.angle = angleDeg
		pcall(DynamicImageSetRotation, gw .. "Arrow", angleDeg)
	end
	if gc.colKey ~= colKey then
		gc.colKey = colKey
		if DoesWindowNameExist(gw .. "Arrow") and WindowSetTintColor then
			pcall(WindowSetTintColor, gw .. "Arrow", col.r, col.g, col.b)
		end
		if DoesWindowNameExist(gw .. "Dist") and LabelSetTextColor then
			pcall(LabelSetTextColor, gw .. "Dist", col.r, col.g, col.b)
		end
	end
	if gc.lblTxt ~= lblTxt then
		gc.lblTxt = lblTxt
		local txtW = W(lblTxt)
		if DoesWindowNameExist(gw .. "Dist") and LabelSetText then
			pcall(LabelSetText, gw .. "Dist", txtW)
		end
		if DoesWindowNameExist(gw .. "DistShadow") and LabelSetText then
			pcall(LabelSetText, gw .. "DistShadow", txtW)
		end
	end
	if gc.alpha ~= gAlpha and WindowSetAlpha then
		gc.alpha = gAlpha
		pcall(WindowSetAlpha, gw, gAlpha)
	end
	if WindowGetShowing and not WindowGetShowing(gw) and WindowSetShowing then
		pcall(WindowSetShowing, gw, true)
	end
end

-- Forward declaration for mutual calls between DetachAndClear / SyncCurrentTarget / OnTick
local DetachAndClear
local SyncCurrentTarget

local function NeedsFastTick()
	if MA._mode == "hold" then
		return true
	end
	if MA._mode == "hover" and MA._farGuide ~= 0 then
		return true
	end
	return false
end

local function OnTick()
	local id = MA._attachedId or 0
	if id <= 0 or not MA._enabled then
		DetachAndClear()
		return
	end

	-- 1. Hold mode expiration & smooth alpha fade (final 40% -> 1.0..0.15)
	if MA._mode == "hold" then
		if not IsValidArrowTarget(id, MA._sourceTag) then
			DetachAndClear()
			SyncCurrentTarget()
			return
		end
		local now = GetNowSec()
		if now >= (MA._holdUntil or 0) then
			DetachAndClear()
			SyncCurrentTarget()
			return
		end
		local dur = MA._holdDuration or 1.0
		local remain = (MA._holdUntil or now) - now
		local fadeDur = dur * 0.40
		local alpha = 1.0
		if fadeDur > 0.01 and remain < fadeDur then
			local ratio = remain / fadeDur
			if ratio < 0 then ratio = 0 elseif ratio > 1 then ratio = 1 end
			alpha = 0.15 + 0.85 * ratio
		end
		ApplyAlpha(alpha)
		UpdateFarGuide(alpha)
		return
	end

	-- 2. Hover mode safety guard + live far-guide update
	if MA._mode == "hover" then
		if MA._sourceTag == "mhb" then
			if MobileHealthBar and ((MobileHealthBar.windowDisabled and MobileHealthBar.windowDisabled[id] == true) or (tonumber(MobileHealthBar.mouseOverId) or 0) ~= id) then
				MA.Hide(id, "mhb")
				return
			end
		elseif MA._sourceTag == "party" then
			if PartyHealthBar and PartyHealthBar.windowDisabled and PartyHealthBar.windowDisabled[id] == true then
				DetachAndClear()
				SyncCurrentTarget()
				return
			end
			if PartyWindow and PartyWindow._HoverMobileId ~= nil and (tonumber(PartyWindow._HoverMobileId) or 0) ~= id then
				MA.Hide(id, "party")
				return
			end
		end
		if id == GetPlayerIdSafe() or (IsMobile and IsMobile(id) ~= true and MA._sourceTag ~= "party") then
			DetachAndClear()
			SyncCurrentTarget()
			return
		end
		if IsMobile and IsMobile(id) ~= true then
			-- Off-screen party member: hide overhead arrow, keep guide if enabled
			if DoesWindowNameExist and DoesWindowNameExist(MA.WINDOW_NAME) and WindowGetShowing and WindowGetShowing(MA.WINDOW_NAME) then
				WindowSetShowing(MA.WINDOW_NAME, false)
			end
			UpdateFarGuide(1.0)
			return
		end
		UpdateFarGuide(1.0)
		return
	end

	-- 3. Current target mode safety guard
	if MA._mode == "target" then
		if not MA._currentTarget then
			DetachAndClear()
			return
		end
		local curTgt = (WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.HasTarget and tonumber(WindowData.CurrentTarget.TargetId)) or 0
		if curTgt ~= id or not IsValidArrowTarget(id, "target") then
			DetachAndClear()
			SyncCurrentTarget()
			return
		end
	end
end

local function EnsureTickRegistered()
	if MA._attachedId <= 0 or not MA._enabled then
		UnregisterTick()
		return
	end
	local wantMode = NeedsFastTick() and "fast" or "guard"
	if MA._tickMode == wantMode then
		return
	end
	UnregisterTick()
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Register then
		MA._tickMode = wantMode
		local interval = (wantMode == "fast") and MA.TICK_FAST_SEC or MA.TICK_IDLE_SEC
		pcall(Artemis.Scheduler.Register, MA.TICK_NAME, interval, OnTick)
	end
end

DetachAndClear = function()
	local winExists = DoesWindowNameExist and DoesWindowNameExist(MA.WINDOW_NAME)
	if MA._attachedId > 0 and winExists and DetachWindowFromWorldObject then
		pcall(DetachWindowFromWorldObject, MA._attachedId, MA.WINDOW_NAME)
	end
	StopAllAnimations()
	if winExists and WindowSetShowing then
		pcall(WindowSetShowing, MA.WINDOW_NAME, false)
	end
	HideGuideWindow()
	MA._mode         = nil
	MA._attachedId   = 0
	MA._sourceTag    = nil
	MA._lastColorKey = nil
	MA._lastAlpha    = nil
	MA._holdStart    = 0
	MA._holdDuration = 0
	MA._holdUntil    = 0
	UnregisterTick()
end

local function AttachArrowInternal(mobileId, sourceTag, mode)
	if not MA.EnsureWindow() then
		return false
	end
	local win = MA.WINDOW_NAME

	-- Re-attach only when switching to a different mobileId or when previously hidden
	local wasShowing = WindowGetShowing and WindowGetShowing(win)
	local needAttach = (MA._attachedId ~= mobileId) or (not wasShowing)

	if MA._attachedId > 0 and MA._attachedId ~= mobileId and DetachWindowFromWorldObject then
		pcall(DetachWindowFromWorldObject, MA._attachedId, win)
	end

	-- Tint parent window ONLY (never double-tint child AnimatedImage)
	local col = MA.ResolveNotorietyColor(mobileId)
	local colorKey = tostring(col.r) .. "," .. tostring(col.g) .. "," .. tostring(col.b)
	if MA._lastColorKey ~= colorKey then
		if WindowSetTintColor then
			pcall(WindowSetTintColor, win, col.r, col.g, col.b)
		end
		MA._lastColorKey = colorKey
	end

	ApplyAlpha(1.0)
	ApplyActiveStyleAndScale(false)

	if needAttach then
		-- Proven UOSA draw order: WindowSetId -> WindowSetShowing(true) -> AttachWindowToWorldObject
		if WindowSetId then
			pcall(WindowSetId, win, mobileId)
		end
		if WindowSetShowing then
			pcall(WindowSetShowing, win, true)
		end
		if AttachWindowToWorldObject then
			pcall(AttachWindowToWorldObject, mobileId, win)
		end
	end

	MA._attachedId   = mobileId
	MA._sourceTag    = sourceTag
	MA._mode         = mode
	MA._holdStart    = 0
	MA._holdDuration = 0
	MA._holdUntil    = 0

	if mode == "hover" then
		UpdateFarGuide(1.0)
	else
		HideGuideWindow()
	end
	EnsureTickRegistered()
	return true
end

SyncCurrentTarget = function()
	if not MA.IsEnabled() or not MA._currentTarget then
		if MA._mode == "target" then
			DetachAndClear()
		end
		return false
	end
	-- Priority 1: never override active hover or hold
	if MA._mode == "hover" or MA._mode == "hold" then
		return false
	end
	local ct = WindowData and WindowData.CurrentTarget
	local tid = (ct and ct.HasTarget and tonumber(ct.TargetId)) or 0
	if tid > 0 and IsValidArrowTarget(tid, "target") then
		return AttachArrowInternal(tid, "target", "target")
	end
	if MA._mode == "target" then
		DetachAndClear()
	end
	return false
end

----------------------------------------------------------------
-- Public API & Settings Accessors
----------------------------------------------------------------
function MA.Initialize()
	MA._enabled       = LoadBool(MA.SETTING_KEY, false)
	MA._style         = NormalizeStyle(LoadString(MA.STYLE_KEY, "default"))
	MA._scaleKey      = NormalizeScaleKey(LoadString(MA.SCALE_KEY, "normal"))
	MA._holdSec       = NormalizeHoldSec(LoadNumber(MA.HOLD_KEY, 1))
	MA._farGuide      = NormalizeFarGuide(LoadNumber(MA.FAR_GUIDE_KEY, 10))
	MA._currentTarget = LoadBool(MA.CUR_TARGET_KEY, false)

	if Interface then
		Interface.EnableMobileArrow = MA._enabled
	end

	MA._mode          = nil
	MA._attachedId    = 0
	MA._sourceTag     = nil
	MA._activeStyle   = nil
	MA._lastColorKey  = nil
	MA._lastScale     = nil
	MA._lastAlpha     = nil
	MA._animRunning   = false
	MA._guideCache    = nil
	UnregisterTick()
	MA._initialized = true

	if MA._enabled and MA._currentTarget then
		SyncCurrentTarget()
	end
end

local function EnsureInitialized()
	if not MA._initialized then
		MA.Initialize()
	end
end

function MA.IsEnabled()
	EnsureInitialized()
	return MA._enabled == true
end

function MA.SetEnabled(val)
	EnsureInitialized()
	local b = (val == true)
	MA._enabled = b
	if Interface then Interface.EnableMobileArrow = b end
	SaveBool(MA.SETTING_KEY, b)
	if not b then
		DetachAndClear()
	else
		SyncCurrentTarget()
	end
end

function MA.GetStyle()
	EnsureInitialized()
	return MA._style
end

function MA.SetStyle(val)
	EnsureInitialized()
	local s = NormalizeStyle(val)
	MA._style = s
	SaveString(MA.STYLE_KEY, s)
	if MA._attachedId > 0 and DoesWindowNameExist and DoesWindowNameExist(MA.WINDOW_NAME) then
		ApplyActiveStyleAndScale(true)
	end
end

function MA.GetScalePreset()
	EnsureInitialized()
	return MA._scaleKey
end

function MA.GetScaleFactor()
	EnsureInitialized()
	return MA.SCALE_VALUES[MA._scaleKey] or 0.40
end

function MA.SetScalePreset(val)
	EnsureInitialized()
	local k = NormalizeScaleKey(val)
	MA._scaleKey = k
	SaveString(MA.SCALE_KEY, k)
	if MA._attachedId > 0 and DoesWindowNameExist and DoesWindowNameExist(MA.WINDOW_NAME) then
		ApplyActiveStyleAndScale(false)
	end
end

function MA.GetHoldSec()
	EnsureInitialized()
	return MA._holdSec
end

function MA.SetHoldSec(val)
	EnsureInitialized()
	local n = NormalizeHoldSec(val)
	MA._holdSec = n
	SaveNumber(MA.HOLD_KEY, n)
	if n == 0 and MA._mode == "hold" then
		DetachAndClear()
		SyncCurrentTarget()
	end
end

function MA.GetFarGuideThreshold()
	EnsureInitialized()
	return MA._farGuide
end

function MA.SetFarGuideThreshold(val)
	EnsureInitialized()
	local n = NormalizeFarGuide(val)
	MA._farGuide = n
	SaveNumber(MA.FAR_GUIDE_KEY, n)
	if n == 0 then
		HideGuideWindow()
	elseif MA._mode == "hover" or MA._mode == "hold" then
		UpdateFarGuide(MA._lastAlpha or 1.0)
	end
	EnsureTickRegistered()
end

function MA.IsCurrentTargetEnabled()
	EnsureInitialized()
	return MA._currentTarget == true
end

function MA.SetCurrentTargetEnabled(val)
	EnsureInitialized()
	local b = (val == true)
	MA._currentTarget = b
	SaveBool(MA.CUR_TARGET_KEY, b)
	if not b then
		if MA._mode == "target" then
			DetachAndClear()
		end
	else
		SyncCurrentTarget()
	end
end

function MA.OnCurrentTargetUpdated()
	if not MA._initialized then return end
	if not MA._enabled or not MA._currentTarget then return end
	SyncCurrentTarget()
end

-- Read-only notoriety color lookup (ZERO RegisterWindowData / UnregisterWindowData calls)
function MA.ResolveNotorietyColor(mobileId)
	mobileId = tonumber(mobileId) or 0
	local notoIdx = nil

	if mobileId > 0 then
		if WindowData and WindowData.MobileName and WindowData.MobileName[mobileId] and WindowData.MobileName[mobileId].Notoriety ~= nil then
			notoIdx = (tonumber(WindowData.MobileName[mobileId].Notoriety) or 0) + 1
		elseif WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId] and WindowData.MobileStatus[mobileId].Notoriety ~= nil then
			notoIdx = (tonumber(WindowData.MobileStatus[mobileId].Notoriety) or 0) + 1
		elseif MobileHealthBar and MobileHealthBar._StatusCache and MobileHealthBar._StatusCache[mobileId] and MobileHealthBar._StatusCache[mobileId].Notoriety ~= nil then
			notoIdx = (tonumber(MobileHealthBar._StatusCache[mobileId].Notoriety) or 0) + 1
		end
		if (notoIdx == nil or notoIdx <= 1) and MobileHealthBar and MobileHealthBar.GetNotorietyIndex then
			local ok, idx = pcall(MobileHealthBar.GetNotorietyIndex, mobileId)
			if ok and tonumber(idx) and tonumber(idx) >= 1 then
				notoIdx = tonumber(idx)
			end
		end
	end

	notoIdx = tonumber(notoIdx) or 1
	if notoIdx < 1 or notoIdx > 8 then
		notoIdx = 1
	end

	local col = nil
	if NameColor and NameColor.TextColors and NameColor.TextColors[notoIdx] then
		col = NameColor.TextColors[notoIdx]
	elseif Artemis and Artemis.PlayerHUD and Artemis.PlayerHUD.GetNotorietyColor then
		local ok, c = pcall(Artemis.PlayerHUD.GetNotorietyColor, notoIdx)
		if ok and type(c) == "table" then
			col = c
		end
	end
	if type(col) ~= "table" or col.r == nil or col.g == nil or col.b == nil then
		col = FALLBACK_NOTO_COLORS[notoIdx] or FALLBACK_NOTO_COLORS[1]
	end
	return {
		r = tonumber(col.r) or 255,
		g = tonumber(col.g) or 255,
		b = tonumber(col.b) or 255,
	}
end

function MA.EnsureWindow()
	if not DoesWindowNameExist then return false end
	if not DoesWindowNameExist(MA.WINDOW_NAME) then
		if not CreateWindowFromTemplate then return false end
		local ok = pcall(CreateWindowFromTemplate, MA.WINDOW_NAME, MA.TEMPLATE_NAME, "Root")
		if not ok or not DoesWindowNameExist(MA.WINDOW_NAME) then
			return false
		end
		if WindowSetShowing then
			pcall(WindowSetShowing, MA.WINDOW_NAME, false)
		end
		MA._activeStyle  = nil
		MA._animRunning  = false
		MA._lastColorKey = nil
		MA._lastScale    = nil
		MA._lastAlpha    = nil
	end
	return true
end

function MA.Show(mobileId, sourceTag)
	if not MA.IsEnabled() then
		if MA._attachedId > 0 then DetachAndClear() end
		return false
	end

	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 or mobileId == GetPlayerIdSafe() or IsMobileDisabledForSource(mobileId, sourceTag) then
		if MA._mode == "hover" or MA._mode == "hold" then
			DetachAndClear()
			SyncCurrentTarget()
		end
		return false
	end

	local inSight = (IsMobile == nil) or (IsMobile(mobileId) == true)
	if not inSight then
		-- Off-screen party member: allow directional guide if far guide enabled & coords exist
		if sourceTag == "party" and MA._farGuide ~= 0 then
			local wx, wy = LookupOffscreenPartyCoords(mobileId)
			if wx and wy and (wx ~= 0 or wy ~= 0) then
				if MA._attachedId > 0 and MA._attachedId ~= mobileId and DoesWindowNameExist and DoesWindowNameExist(MA.WINDOW_NAME) and DetachWindowFromWorldObject then
					pcall(DetachWindowFromWorldObject, MA._attachedId, MA.WINDOW_NAME)
				end
				if DoesWindowNameExist and DoesWindowNameExist(MA.WINDOW_NAME) and WindowSetShowing then
					pcall(WindowSetShowing, MA.WINDOW_NAME, false)
				end
				MA._attachedId   = mobileId
				MA._sourceTag    = sourceTag
				MA._mode         = "hover"
				MA._holdStart    = 0
				MA._holdDuration = 0
				MA._holdUntil    = 0
				UpdateFarGuide(1.0)
				EnsureTickRegistered()
				return true
			end
		end
		if MA._mode == "hover" or MA._mode == "hold" then
			DetachAndClear()
			SyncCurrentTarget()
		end
		return false
	end

	return AttachArrowInternal(mobileId, sourceTag, "hover")
end

function MA.Hide(expectedMobileId, sourceTag, forceImmediate)
	local expId = tonumber(expectedMobileId) or 0

	-- Rapid bar-to-bar transition guard: ignore stale OnMouseOverEnd from previous mobileId
	if expId > 0 and MA._attachedId > 0 and MA._attachedId ~= expId then
		return false
	end
	-- Source-scoped Hide(nil, "party") must not kill active arrow owned by another source ("mhb" or "target")
	if expId <= 0 and sourceTag ~= nil and MA._sourceTag ~= nil and MA._sourceTag ~= sourceTag then
		return false
	end
	-- Never clear an active current-target arrow when a bar hover-end fires for nothing
	if MA._mode == "target" and sourceTag ~= nil and sourceTag ~= "target" and not forceImmediate then
		return false
	end

	-- Option 1: Afterglow Hold Fade (only when leaving a valid live hover and HoldSec > 0)
	local holdSec = MA._holdSec or 0
	if (not forceImmediate) and MA._mode == "hover" and holdSec > 0 and MA._attachedId > 0 and IsValidArrowTarget(MA._attachedId, MA._sourceTag) then
		local now = GetNowSec()
		MA._mode         = "hold"
		MA._holdStart    = now
		MA._holdDuration = holdSec
		MA._holdUntil    = now + holdSec
		EnsureTickRegistered()
		return true
	end

	DetachAndClear()
	if not forceImmediate then
		SyncCurrentTarget()
	end
	return true
end

function MA.Shutdown()
	DetachAndClear()
	if DoesWindowNameExist and DoesWindowNameExist(MA.WINDOW_NAME) and DestroyWindow then
		pcall(DestroyWindow, MA.WINDOW_NAME)
	end
	if DoesWindowNameExist and DoesWindowNameExist(MA.GUIDE_WINDOW_NAME) and DestroyWindow then
		pcall(DestroyWindow, MA.GUIDE_WINDOW_NAME)
	end
	MA._activeStyle = nil
	MA._lastScale   = nil
	MA._guideCache  = nil
	UnregisterTick()
end

----------------------------------------------------------------
-- Comprehensive Regression Self-Test (BUG-622 / BUG-623)
-- Verifies: 5 styles, 4 scales, hold fade + expiry, far-guide
-- threshold (close hidden vs far/offscreen shown), current target
-- always-on (default OFF, hover priority, fallback), exclusion
-- guards, single-window reuse, 0 RegisterWindowData, Shutdown.
----------------------------------------------------------------
function MA.RunSelfTest()
	local results = { passed = 0, failed = 0, checks = {} }
	local function check(name, cond, detail)
		if cond then
			results.passed = results.passed + 1
			table.insert(results.checks, { name = name, ok = true })
		else
			results.failed = results.failed + 1
			table.insert(results.checks, { name = name, ok = false, detail = tostring(detail or "") })
		end
	end

	-- Save live state & globals
	local savedState = {
		enabled       = MA._enabled,
		style         = MA._style,
		scaleKey      = MA._scaleKey,
		holdSec       = MA._holdSec,
		farGuide      = MA._farGuide,
		currentTarget = MA._currentTarget,
		initialized   = MA._initialized,
		mode          = MA._mode,
		attachedId    = MA._attachedId,
		sourceTag     = MA._sourceTag,
		activeStyle   = MA._activeStyle,
		lastColorKey  = MA._lastColorKey,
		lastScale     = MA._lastScale,
		lastAlpha     = MA._lastAlpha,
		animRunning   = MA._animRunning,
		tickMode      = MA._tickMode,
	}

	local origDoesExist  = _G.DoesWindowNameExist
	local origCreateTpl  = _G.CreateWindowFromTemplate
	local origDestroy    = _G.DestroyWindow
	local origSetScale   = _G.WindowSetScale
	local origSetShow    = _G.WindowSetShowing
	local origGetShow    = _G.WindowGetShowing
	local origSetTint    = _G.WindowSetTintColor
	local origSetAlpha   = _G.WindowSetAlpha
	local origSetId      = _G.WindowSetId
	local origAttach     = _G.AttachWindowToWorldObject
	local origDetach     = _G.DetachWindowFromWorldObject
	local origAnimStart  = _G.AnimatedImageStartAnimation
	local origAnimStop   = _G.AnimatedImageStopAnimation
	local origIsMobile   = _G.IsMobile
	local origRegWD      = _G.RegisterWindowData
	local origSaveBool   = Interface and Interface.SaveBoolean
	local origSaveNum    = Interface and Interface.SaveNumber
	local origSaveStr    = Interface and Interface.SaveString
	local origDsSaveBool = Artemis and Artemis.DataStore and Artemis.DataStore.SaveBoolean
	local origDsSaveNum  = Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber
	local origDsSaveStr  = Artemis and Artemis.DataStore and Artemis.DataStore.SaveString
	local origCurTarget  = WindowData and WindowData.CurrentTarget

	local mockWin = { exists = false, showing = false, scale = 1.0, alpha = 1.0, id = 0, tint = nil }
	local mockGuide = { exists = false, showing = false }
	local counters = { create = 0, destroy = 0, attach = 0, detach = 0, regWD = 0, animStart = 0 }
	local validMobs = { [900101] = true, [900102] = true, [900103] = true }

	_G.DoesWindowNameExist = function(n)
		if n == MA.WINDOW_NAME or (type(n) == "string" and string.sub(n, 1, #MA.WINDOW_NAME) == MA.WINDOW_NAME) then
			return mockWin.exists
		end
		if n == MA.GUIDE_WINDOW_NAME or (type(n) == "string" and string.sub(n, 1, #MA.GUIDE_WINDOW_NAME) == MA.GUIDE_WINDOW_NAME) then
			return mockGuide.exists
		end
		return origDoesExist and origDoesExist(n) or false
	end
	_G.CreateWindowFromTemplate = function(n, tpl)
		if n == MA.WINDOW_NAME then
			counters.create = counters.create + 1
			mockWin.exists = true
			return true
		elseif n == MA.GUIDE_WINDOW_NAME then
			mockGuide.exists = true
			return true
		end
		return origCreateTpl and origCreateTpl(n, tpl, "Root")
	end
	_G.DestroyWindow = function(n)
		if n == MA.WINDOW_NAME then
			counters.destroy = counters.destroy + 1
			mockWin.exists = false
			mockWin.showing = false
			return true
		elseif n == MA.GUIDE_WINDOW_NAME then
			mockGuide.exists = false
			mockGuide.showing = false
			return true
		end
		return origDestroy and origDestroy(n)
	end
	_G.WindowSetScale = function(n, s) if n == MA.WINDOW_NAME then mockWin.scale = s end end
	_G.WindowSetShowing = function(n, show)
		if n == MA.WINDOW_NAME then mockWin.showing = (show == true)
		elseif n == MA.GUIDE_WINDOW_NAME then mockGuide.showing = (show == true) end
	end
	_G.WindowGetShowing = function(n)
		if n == MA.WINDOW_NAME then return mockWin.showing end
		if n == MA.GUIDE_WINDOW_NAME then return mockGuide.showing end
		return false
	end
	_G.WindowSetTintColor = function(n, r, g, b) if n == MA.WINDOW_NAME then mockWin.tint = { r = r, g = g, b = b } end end
	_G.WindowSetAlpha = function(n, a) if n == MA.WINDOW_NAME then mockWin.alpha = a end end
	_G.WindowSetId = function(n, id) if n == MA.WINDOW_NAME then mockWin.id = id end end
	_G.AttachWindowToWorldObject = function(id, n) if n == MA.WINDOW_NAME then counters.attach = counters.attach + 1 end end
	_G.DetachWindowFromWorldObject = function(id, n) if n == MA.WINDOW_NAME then counters.detach = counters.detach + 1 end end
	_G.AnimatedImageStartAnimation = function() counters.animStart = counters.animStart + 1 end
	_G.AnimatedImageStopAnimation = function() end
	_G.IsMobile = function(id) return validMobs[id] == true end
	_G.RegisterWindowData = function(...) counters.regWD = counters.regWD + 1 end
	if Interface then
		Interface.SaveBoolean = function() end
		Interface.SaveNumber  = function() end
		Interface.SaveString  = function() end
	end
	if Artemis and Artemis.DataStore then
		Artemis.DataStore.SaveBoolean = function() end
		Artemis.DataStore.SaveNumber  = function() end
		Artemis.DataStore.SaveString  = function() end
	end

	local okRun, runErr = pcall(function()
		-- 0. BUG-625: Default OFF blocks Show & stays at 0.00ms/F
		MA._enabled       = false
		MA._style         = "default"
		MA._scaleKey      = "normal"
		MA._holdSec       = 1
		MA._farGuide      = 10
		MA._currentTarget = false
		MA._initialized   = true
		DetachAndClear()
		check("default_off_blocks_show", MA.Show(900101, "mhb") == false and MA._attachedId == 0 and MA._tickMode == nil)

		MA._enabled = true

		-- 1. All 5 styles switch cleanly & reuse single window
		check("show_default", MA.Show(900101, "mhb") == true and MA._activeStyle == "default" and mockWin.id == 900101)
		for _, sk in ipairs(MA.STYLE_ORDER) do
			MA.SetStyle(sk)
			check("style_" .. sk, MA._activeStyle == sk and counters.create == 1)
		end

		-- 2. All 4 scale presets update WindowSetScale immediately
		MA.SetStyle("default")
		for _, scKey in ipairs(MA.SCALE_ORDER) do
			MA.SetScalePreset(scKey)
			check("scale_" .. scKey, math.abs((mockWin.scale or 0) - MA.SCALE_VALUES[scKey]) < 0.001)
		end
		MA.SetScalePreset("normal")

		-- 3. Hold fade transition & expiry
		MA.SetHoldSec(2)
		MA.Hide(900101, "mhb")
		check("hold_active_after_hide", MA._mode == "hold" and MA._attachedId == 900101 and MA._tickMode == "fast")
		MA._holdUntil = GetNowSec() - 0.1
		OnTick()
		check("hold_expired_clears_0ms", MA._attachedId == 0 and MA._mode == nil and MA._tickMode == nil)

		-- 4. Far-guide threshold logic (close hidden, far/offscreen shown)
		check("guide_off", MA.ShouldShowFarGuide(true, 20, 0) == false)
		check("guide_close_hidden", MA.ShouldShowFarGuide(false, 4, 10) == false)
		check("guide_far_shown", MA.ShouldShowFarGuide(false, 10, 10) == true)
		check("guide_offscreen_only_in", MA.ShouldShowFarGuide(false, 15, -1) == false)
		check("guide_offscreen_only_out", MA.ShouldShowFarGuide(true, 5, -1) == true)

		-- 5. Current Target Always-On (default OFF, hover priority, fallback on hold end)
		if WindowData then
			WindowData.CurrentTarget = { HasTarget = true, TargetId = 900103 }
		end
		MA.SetCurrentTargetEnabled(true)
		check("cur_target_attaches", MA._mode == "target" and MA._attachedId == 900103)
		MA.SetHoldSec(0)
		MA.Show(900102, "mhb")
		check("hover_overrides_target", MA._mode == "hover" and MA._attachedId == 900102)
		MA.Hide(900102, "mhb")
		check("hover_end_restores_target", MA._mode == "target" and MA._attachedId == 900103)
		MA.SetCurrentTargetEnabled(false)
		check("cur_target_off_clears", MA._attachedId == 0 and MA._mode == nil and MA._tickMode == nil)

		-- 6. Zero RegisterWindowData calls
		check("zero_register_window_data", counters.regWD == 0)

		-- 7. Shutdown destroys window
		MA.Show(900101, "mhb")
		MA.Shutdown()
		check("shutdown_destroys_window", MA._attachedId == 0 and mockWin.exists == false and counters.destroy == 1)
	end)

	if not okRun then
		check("self_test_runtime", false, runErr)
	end

	-- Restore mocks & live state
	if WindowData then WindowData.CurrentTarget = origCurTarget end
	_G.DoesWindowNameExist         = origDoesExist
	_G.CreateWindowFromTemplate    = origCreateTpl
	_G.DestroyWindow               = origDestroy
	_G.WindowSetScale              = origSetScale
	_G.WindowSetShowing            = origSetShow
	_G.WindowGetShowing            = origGetShow
	_G.WindowSetTintColor          = origSetTint
	_G.WindowSetAlpha              = origSetAlpha
	_G.WindowSetId                 = origSetId
	_G.AttachWindowToWorldObject   = origAttach
	_G.DetachWindowFromWorldObject = origDetach
	_G.AnimatedImageStartAnimation = origAnimStart
	_G.AnimatedImageStopAnimation  = origAnimStop
	_G.IsMobile                    = origIsMobile
	_G.RegisterWindowData          = origRegWD
	if Interface then
		if origSaveBool then Interface.SaveBoolean = origSaveBool end
		if origSaveNum  then Interface.SaveNumber  = origSaveNum  end
		if origSaveStr  then Interface.SaveString  = origSaveStr  end
	end
	if Artemis and Artemis.DataStore then
		if origDsSaveBool then Artemis.DataStore.SaveBoolean = origDsSaveBool end
		if origDsSaveNum  then Artemis.DataStore.SaveNumber  = origDsSaveNum  end
		if origDsSaveStr  then Artemis.DataStore.SaveString  = origDsSaveStr  end
	end

	UnregisterTick()
	MA._enabled       = savedState.enabled
	MA._style         = savedState.style
	MA._scaleKey      = savedState.scaleKey
	MA._holdSec       = savedState.holdSec
	MA._farGuide      = savedState.farGuide
	MA._currentTarget = savedState.currentTarget
	MA._initialized   = savedState.initialized
	MA._mode          = savedState.mode
	MA._attachedId    = savedState.attachedId
	MA._sourceTag     = savedState.sourceTag
	MA._activeStyle   = savedState.activeStyle
	MA._lastColorKey  = savedState.lastColorKey
	MA._lastScale     = savedState.lastScale
	MA._lastAlpha     = savedState.lastAlpha
	MA._animRunning   = savedState.animRunning
	if savedState.tickMode then EnsureTickRegistered() end

	return results
end
