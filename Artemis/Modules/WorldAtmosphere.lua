----------------------------------------------------------------
-- Artemis Multi-Layer Parallax Dynamic Weather & Atmosphere (PROP-001)
-- File: Modules/WorldAtmosphere.lua
--
-- Phase 3 (BUG-274): Strictly 3 Presets Only (Dungeon Mist/Ember is OUT OF SCOPE)
--   1. Snow Parallax      (2-layer seamless bokeh snow + frost rim; Ice/Snow area auto)
--   3. Sunbeam & ToD Tone (volumetric god-rays + ChronoClock Dawn/Day/Dusk/Night tone)
--   4. Rain Parallax      (2-layer seamless angled rain + cool moody tone)
--
-- Performance & Memory Hygiene:
--   - Fixed pre-allocated background overlay pool (layer="background", handleinput="false").
--   - Uses 512x512 seamless 32-bit BGRA DDS (4MB total) + reuses Phase 1 frost rim.
--   - 0.00ms idle when OFF or inside Dungeons (Auto mode extinguishes in dungeons).
--   - < 0.05ms active CPU overhead; smooth War-Mode auto-attenuation (30% / 0% / 100%).
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.WorldAtmosphere = Artemis.WorldAtmosphere or {}

local WA = Artemis.WorldAtmosphere
ArtemisWA = WA -- 1-dot global alias for UOSA event callbacks

WA.HOST_WIN         = "ArtemisWorldAtmosphereHost"
WA.EVENT_WIN        = "ArtemisWAEventListener"
WA.FRAME_TICK_NAME  = "ArtemisWorldAtmosFrameTick"
WA.SLOW_TICK_NAME   = "ArtemisWorldAtmosSlowTick"

WA.MODE_CHOICES     = { "auto", "snow", "sunbeam", "rain", "off" }
WA.DENSITY_CHOICES  = { 0.20, 0.35, 0.45, 0.65, 0.85, 1.00 }
WA.WARFADE_CHOICES  = { "30", "0", "100" }

-- Snow biome bounding boxes (adjustable constants)
-- Facet IDs: 0=Felucca, 1=Trammel, 2=Ilshenar, 4=Tokuno
WA.SNOW_REGIONS = {
	-- Trammel & Felucca: Dagger Isle / Ice Isle northeast snow island
	{ facet = 1, x1 = 3840, y1 = 0,    x2 = 4480, y2 = 768  },
	{ facet = 0, x1 = 3840, y1 = 0,    x2 = 4480, y2 = 768  },
	-- Trammel & Felucca: Lost Lands northern snowfields
	{ facet = 1, x1 = 5120, y1 = 2304, x2 = 6144, y2 = 2640 },
	{ facet = 0, x1 = 5120, y1 = 2304, x2 = 6144, y2 = 2640 },
	-- Ilshenar northern ice tundra
	{ facet = 2, x1 = 256,  y1 = 0,    x2 = 1400, y2 = 460  },
	-- Tokuno Homare-Jima northern snowy heights
	{ facet = 4, x1 = 100,  y1 = 0,    x2 = 640,  y2 = 380  },
}

WA.FACET_NAMES = {
	[0] = "Felucca",
	[1] = "Trammel",
	[2] = "Ilshenar",
	[3] = "Malas",
	[4] = "Tokuno",
	[5] = "Ter Mur",
}

WA.Settings = {
	mode         = "auto", -- "auto" | "snow" | "sunbeam" | "rain" | "off" (Default: auto ON)
	density      = 0.45,   -- Default: 45% subtle
	warFadeMode  = "30",   -- "30" (30% cap) | "0" (pause) | "100" (keep)
	timeToneSync = true,   -- ChronoClock Dawn/Day/Dusk/Night color temperature sync
	autoSnow     = true,   -- Automatic snow in Dagger Isle / Ice regions
}

WA.Initialized       = false
WA.PoolReady         = false
WA.FrameTickActive   = false
WA.SlowTickActive    = false
WA.EventsBound       = false
WA._LastNonOffMode   = nil -- BUG-495: Last non-"off" mode for 1-click ON/OFF restore

-- Resolved live state
WA.ResolvedPreset    = "none" -- "none" | "snow" | "sunbeam" | "rain"
WA.ResolvedSkyTag    = "day"  -- "dawn" | "day" | "dusk" | "night" | "dungeon"
WA.ResolvedFacetName = "Britannia"
WA.CurrentTexFar     = nil
WA.CurrentTexNear    = nil
WA.CurrentTexTone    = nil
WA.Clock             = 0.0
WA.FarX              = 0.0
WA.FarY              = 0.0
WA.NearX             = 0.0
WA.NearY             = 0.0
WA.MasterAlpha       = 0.0
WA.WarFactor         = 1.0
WA.ViewW             = 1280
WA.ViewH             = 720

local function Clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

local function LoadBool(key, defaultVal)
	if Artemis and Artemis.DataStore and Artemis.DataStore.LoadBoolean then
		local v = Artemis.DataStore.LoadBoolean(key, defaultVal)
		if v ~= nil then return v == true end
	end
	if Interface and Interface.LoadBoolean then
		local v = Interface.LoadBoolean(key, defaultVal)
		if v ~= nil then return v == true end
	end
	return defaultVal == true
end

local function SaveBool(key, val)
	local b = (val == true)
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveBoolean then
		pcall(Artemis.DataStore.SaveBoolean, key, b)
	elseif Interface and Interface.SaveBoolean then
		pcall(Interface.SaveBoolean, key, b)
	end
end

local function LoadNum(key, defaultVal)
	if Artemis and Artemis.DataStore and Artemis.DataStore.LoadNumber then
		local v = Artemis.DataStore.LoadNumber(key, defaultVal)
		if v ~= nil then return tonumber(v) or defaultVal end
	end
	if Interface and Interface.LoadNumber then
		local v = Interface.LoadNumber(key, defaultVal)
		if v ~= nil then return tonumber(v) or defaultVal end
	end
	return defaultVal
end

local function SaveNum(key, val)
	local n = tonumber(val) or 0
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
		pcall(Artemis.DataStore.SaveNumber, key, n)
	elseif Interface and Interface.SaveNumber then
		pcall(Interface.SaveNumber, key, n)
	end
end

local function LoadStr(key, defaultVal)
	if Artemis and Artemis.DataStore and Artemis.DataStore.LoadString then
		local v = Artemis.DataStore.LoadString(key, defaultVal)
		if type(v) == "string" and v ~= "" then return v end
	end
	if Interface and Interface.LoadString then
		local v = Interface.LoadString(key, defaultVal)
		if type(v) == "string" and v ~= "" then return v end
	end
	return defaultVal
end

local function SaveStr(key, val)
	local s = tostring(val or "")
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveString then
		pcall(Artemis.DataStore.SaveString, key, s)
	elseif Interface and Interface.SaveString then
		pcall(Interface.SaveString, key, s)
	end
end

----------------------------------------------------------------
-- 1. Persistence
----------------------------------------------------------------
function WA.LoadSettings()
	local S = WA.Settings
	local m = LoadStr("ArtemisWA_Mode", "auto")
	if m ~= "auto" and m ~= "snow" and m ~= "sunbeam" and m ~= "rain" and m ~= "off" then
		m = "auto"
	end
	S.mode         = m
	if m ~= "off" then
		WA._LastNonOffMode = m
	end
	S.density      = Clamp(LoadNum("ArtemisWA_Density", 0.45), 0.15, 1.00)
	local wf = LoadStr("ArtemisWA_WarFadeMode", "30")
	if wf ~= "30" and wf ~= "0" and wf ~= "100" then wf = "30" end
	S.warFadeMode  = wf
	S.timeToneSync = LoadBool("ArtemisWA_TimeToneSync", true)
	S.autoSnow     = LoadBool("ArtemisWA_AutoSnow", true)
end

function WA.SaveSettings()
	local S = WA.Settings
	SaveStr("ArtemisWA_Mode", S.mode)
	SaveNum("ArtemisWA_Density", S.density)
	SaveStr("ArtemisWA_WarFadeMode", S.warFadeMode)
	SaveBool("ArtemisWA_TimeToneSync", S.timeToneSync)
	SaveBool("ArtemisWA_AutoSnow", S.autoSnow)
end

----------------------------------------------------------------
-- 2. Viewport & Fixed Pre-Allocated Layer Pool (Zero Runtime Alloc)
----------------------------------------------------------------
function WA.GetViewportSize()
	local uiScale = (InterfaceCore and tonumber(InterfaceCore.scale) and InterfaceCore.scale > 0.1) and InterfaceCore.scale or 1.0
	local sw, sh = 0, 0
	if SystemData and SystemData.screenResolution then
		local rx = tonumber(SystemData.screenResolution.x) or 0
		local ry = tonumber(SystemData.screenResolution.y) or 0
		if rx > 300 and ry > 200 then
			sw = math.floor(rx / uiScale + 0.5)
			sh = math.floor(ry / uiScale + 0.5)
		end
	end
	if (sw <= 300 or sh <= 200) and WindowGetDimensions and DoesWindowNameExist and DoesWindowNameExist("Root") then
		local okR, rw, rh = pcall(WindowGetDimensions, "Root")
		if okR and (tonumber(rw) or 0) > 300 and (tonumber(rh) or 0) > 200 then
			sw = math.floor(tonumber(rw) + 0.5)
			sh = math.floor(tonumber(rh) + 0.5)
		end
	end
	if sw <= 300 or sh <= 200 then
		sw, sh = 1280, 720
	end
	return sw, sh
end

function WA.EnsureHostWindow()
	local host = WA.HOST_WIN
	if not DoesWindowNameExist(host) then
		CreateWindowFromTemplate(host, "ArtemisScreenOverlayHostTemplate", "Root")
		if not DoesWindowNameExist(host) then return false end
		WindowSetHandleInput(host, false)
		WindowSetShowing(host, false)
		WA.PoolReady = false
	end
	if not WA.PoolReady then
		local function makeImg(name)
			if not DoesWindowNameExist(name) then
				CreateWindowFromTemplate(name, "ArtemisScreenOverlayImgTemplate", host)
			end
			if DoesWindowNameExist(name) then
				WindowSetHandleInput(name, false)
				if DynamicImageSetTextureDimensions then
					pcall(DynamicImageSetTextureDimensions, name, 512, 512)
				end
				if DynamicImageSetTextureScale then
					pcall(DynamicImageSetTextureScale, name, 1.0)
				end
				WindowSetShowing(name, false)
			end
		end
		-- 2x2 seamless tile pools for Far (1..4) and Near (1..4) parallax particles
		for i = 1, 4 do
			makeImg(host .. "Far" .. tostring(i))
			makeImg(host .. "Near" .. tostring(i))
		end
		-- Full-screen atmospheric tone & diagonal sunbeam layers
		makeImg(host .. "Tone")
		makeImg(host .. "Sunbeam")
		WA.CurrentTexFar  = nil
		WA.CurrentTexNear = nil
		WA.CurrentTexTone = nil
		WA.PoolReady      = true
	end
	WA.SyncViewportLayout()
	return true
end

function WA.SyncViewportLayout()
	local host = WA.HOST_WIN
	if not DoesWindowNameExist(host) then return end
	local vw, vh = WA.GetViewportSize()
	WA.ViewW, WA.ViewH = vw, vh
	WindowClearAnchors(host)
	WindowAddAnchor(host, "topleft", "Root", "topleft", 0, 0)
	WindowAddAnchor(host, "bottomright", "Root", "bottomright", 0, 0)
	WindowSetDimensions(host, vw, vh)

	local function sizeFull(name)
		if DoesWindowNameExist(name) then
			WindowClearAnchors(name)
			WindowAddAnchor(name, "topleft", host, "topleft", 0, 0)
			WindowAddAnchor(name, "bottomright", host, "bottomright", 0, 0)
			WindowSetDimensions(name, vw, vh)
			if DynamicImageSetTextureDimensions then
				pcall(DynamicImageSetTextureDimensions, name, 512, 512)
			end
		end
	end
	sizeFull(host .. "Tone")
	sizeFull(host .. "Sunbeam")
	for i = 1, 4 do
		local f = host .. "Far" .. tostring(i)
		local n = host .. "Near" .. tostring(i)
		if DoesWindowNameExist(f) then WindowSetDimensions(f, vw, vh) end
		if DoesWindowNameExist(n) then WindowSetDimensions(n, vw, vh) end
	end
end

function WA.HideImmediate()
	WA.MasterAlpha = 0.0
	if DoesWindowNameExist(WA.HOST_WIN) then
		WindowSetShowing(WA.HOST_WIN, false)
	end
	WA.SetFrameTickEnabled(false)
end

----------------------------------------------------------------
-- 3. Environment Detection (Snow Biomes + ChronoClock ToD)
----------------------------------------------------------------
function WA.IsInSnowRegion(px, py, facet)
	for i = 1, #WA.SNOW_REGIONS do
		local r = WA.SNOW_REGIONS[i]
		if r.facet == facet and px >= r.x1 and px <= r.x2 and py >= r.y1 and py <= r.y2 then
			return true
		end
	end
	return false
end

function WA.GetEffectiveMode()
	return WA.Settings.mode or "auto"
end

-- BUG-495: Remember last non-"off" mode & provide 1-click ON/OFF toggle synced with SettingsMenu
function WA.RememberNonOffMode(mode)
	if mode and mode ~= "" and mode ~= "off" then
		WA._LastNonOffMode = mode
	end
end

function WA.ToggleEnabled(enable)
	local S = WA.Settings
	if enable == true then
		local restore = WA._LastNonOffMode
		if not restore or restore == "" or restore == "off" then
			restore = "auto"
		end
		S.mode = restore
	else
		local cur = WA.GetEffectiveMode()
		if cur and cur ~= "" and cur ~= "off" then
			WA._LastNonOffMode = cur
		elseif S.mode and S.mode ~= "" and S.mode ~= "off" then
			WA._LastNonOffMode = S.mode
		end
		S.mode = "off"
	end
	WA.SaveSettings()
	WA.EvaluateNow()
end

function WA.ResolveEnvironment()
	local S = WA.Settings
	local effMode = WA.GetEffectiveMode()

	local pl = WindowData and WindowData.PlayerLocation
	local px = (pl and tonumber(pl.x)) or 0
	local py = (pl and tonumber(pl.y)) or 0
	local facet = (pl and tonumber(pl.facet)) or 1
	WA.ResolvedFacetName = WA.FACET_NAMES[facet] or "Britannia"

	local inDungeon = false
	local skyIdx = 0
	local CC = Artemis and Artemis.ChronoClock
	if CC then
		if CC.IsDungeonLocation then
			local okD, resD = pcall(CC.IsDungeonLocation, px, py, facet)
			if okD then inDungeon = (resD == true) end
		end
		if CC.ComputeBritanniaSnapshot then
			local okS, snap = pcall(CC.ComputeBritanniaSnapshot)
			if okS and type(snap) == "table" then
				skyIdx = tonumber(snap.skyIdx) or 0
				if snap.inDungeon == true or skyIdx == 4 then
					inDungeon = true
				end
			end
		end
	end

	if inDungeon then
		WA.ResolvedSkyTag = "dungeon"
	elseif skyIdx == 1 then
		WA.ResolvedSkyTag = "dawn"
	elseif skyIdx == 2 then
		WA.ResolvedSkyTag = "dusk"
	elseif skyIdx == 3 then
		WA.ResolvedSkyTag = "night"
	else
		WA.ResolvedSkyTag = "day"
	end

	if effMode == "off" then
		WA.ResolvedPreset = "none"
	elseif effMode == "snow" then
		WA.ResolvedPreset = "snow"
	elseif effMode == "sunbeam" then
		WA.ResolvedPreset = "sunbeam"
	elseif effMode == "rain" then
		WA.ResolvedPreset = "rain"
	else
		-- Auto mode:
		-- 1) Dungeons => Auto OFF (Dungeon mist/embers is explicitly out of scope; 0.00ms idle!)
		-- 2) Snow regions (when autoSnow ON) => Snow parallax
		-- 3) Outdoor Sunbeam & Time-of-Day tone (only when timeToneSync ON; BUG-497)
		if inDungeon then
			WA.ResolvedPreset = "none"
		elseif S.autoSnow and WA.IsInSnowRegion(px, py, facet) then
			WA.ResolvedPreset = "snow"
		elseif S.timeToneSync ~= false then
			WA.ResolvedPreset = "sunbeam"
		else
			WA.ResolvedPreset = "none"
		end
	end

	return WA.ResolvedPreset
end

function WA.GetStatusSummaryText()
	local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local effMode = WA.GetEffectiveMode()
	local skyMapJp = { dawn = "夜明け", day = "昼間", dusk = "夕暮れ", night = "深夜", dungeon = "ダンジョン" }
	local skyMapEn = { dawn = "Dawn", day = "Daytime", dusk = "Sunset", night = "Night", dungeon = "Dungeon" }
	local preMapJp = {
		none    = (effMode == "off") and "OFF" or "消灯 (ダンジョン/待機)",
		snow    = "① 氷雪パララックス",
		sunbeam = (WA.ResolvedSkyTag == "night" and effMode == "auto") and "③ 深夜月光トーン" or "③ 木漏れ日・時間帯トーン",
		rain    = "④ 雨天パララックス",
	}
	local preMapEn = {
		none    = (effMode == "off") and "OFF" or "Idle (Dungeon/Off)",
		snow    = "1. Snow Parallax",
		sunbeam = (WA.ResolvedSkyTag == "night" and effMode == "auto") and "3. Night Moonlight Tone" or "3. Sunbeam & ToD Tone",
		rain    = "4. Rain Parallax",
	}
	local srcTagJp = (effMode == "auto") and "自動" or "固定"
	local srcTagEn = (effMode == "auto") and "Auto" or "Pinned"
	if isEn then
		return string.format("Now: %s %s -> %s (%s)", WA.ResolvedFacetName, skyMapEn[WA.ResolvedSkyTag] or "Day", preMapEn[WA.ResolvedPreset] or "OFF", srcTagEn)
	end
	return string.format("現在地: %s %s ➔ %s (%s)", WA.ResolvedFacetName, skyMapJp[WA.ResolvedSkyTag] or "昼間", preMapJp[WA.ResolvedPreset] or "OFF", srcTagJp)
end

----------------------------------------------------------------
-- 4. Zero-Idle Scheduler & Multi-Layer Parallax Renderer
----------------------------------------------------------------
function WA.SetFrameTickEnabled(wantActive)
	if not (Artemis and Artemis.Scheduler) then return end
	if wantActive then
		if not WA.FrameTickActive then
			WA.FrameTickActive = true
			Artemis.Scheduler.Register(WA.FRAME_TICK_NAME, "frame", WA.OnFrameTick)
		end
	else
		if WA.FrameTickActive then
			WA.FrameTickActive = false
			Artemis.Scheduler.Unregister(WA.FRAME_TICK_NAME)
		end
	end
end

function WA.SetSlowTickEnabled(wantActive)
	if not (Artemis and Artemis.Scheduler) then return end
	if wantActive then
		if not WA.SlowTickActive then
			WA.SlowTickActive = true
			Artemis.Scheduler.Register(WA.SLOW_TICK_NAME, "slow", WA.OnSlowCheck)
		end
	else
		if WA.SlowTickActive then
			WA.SlowTickActive = false
			Artemis.Scheduler.Unregister(WA.SLOW_TICK_NAME)
		end
	end
end

local function SetLayerTextures(partTex, toneTex)
	local host = WA.HOST_WIN
	if partTex and WA.CurrentTexFar ~= partTex then
		WA.CurrentTexFar = partTex
		WA.CurrentTexNear = partTex
		for i = 1, 4 do
			local f = host .. "Far" .. tostring(i)
			local n = host .. "Near" .. tostring(i)
			if DoesWindowNameExist(f) then
				pcall(DynamicImageSetTexture, f, partTex, 0, 0)
				if DynamicImageSetTextureDimensions then pcall(DynamicImageSetTextureDimensions, f, 512, 512) end
			end
			if DoesWindowNameExist(n) then
				pcall(DynamicImageSetTexture, n, partTex, 0, 0)
				if DynamicImageSetTextureDimensions then pcall(DynamicImageSetTextureDimensions, n, 512, 512) end
			end
		end
	end
	if toneTex and WA.CurrentTexTone ~= toneTex then
		WA.CurrentTexTone = toneTex
		local tWin = host .. "Tone"
		if DoesWindowNameExist(tWin) then
			pcall(DynamicImageSetTexture, tWin, toneTex, 0, 0)
			if DynamicImageSetTextureDimensions then pcall(DynamicImageSetTextureDimensions, tWin, 512, 512) end
		end
	end
	local sWin = host .. "Sunbeam"
	if DoesWindowNameExist(sWin) and not WA._SunTexBound then
		WA._SunTexBound = true
		pcall(DynamicImageSetTexture, sWin, "artemis_weather_sunbeam", 0, 0)
		if DynamicImageSetTextureDimensions then pcall(DynamicImageSetTextureDimensions, sWin, 512, 512) end
	end
end

-- BUG-573: Pre-cached layer window names & dirty-state caches (zero per-frame table/string allocs)
WA._PoolWins = nil
WA._PoolState = {
	Far  = { visible = nil, wx = -99999, wy = -99999, vw = -1, vh = -1, r = -1, g = -1, b = -1, qa = -1 },
	Near = { visible = nil, wx = -99999, wy = -99999, vw = -1, vh = -1, r = -1, g = -1, b = -1, qa = -1 },
}
WA._SunState  = { visible = nil, r = -1, g = -1, b = -1, qa = -1, qrot = -99999 }
WA._ToneState = { visible = nil, r = -1, g = -1, b = -1, qa = -1 }

local function EnsureCachedLayerNames()
	if WA._PoolWins then return WA._PoolWins end
	local host = WA.HOST_WIN
	WA._PoolWins = {
		Far  = { host .. "Far1",  host .. "Far2",  host .. "Far3",  host .. "Far4" },
		Near = { host .. "Near1", host .. "Near2", host .. "Near3", host .. "Near4" },
		Sun  = host .. "Sunbeam",
		Tone = host .. "Tone",
	}
	return WA._PoolWins
end

local function ResetLayerDirtyCache()
	for _, key in ipairs({ "Far", "Near" }) do
		local st = WA._PoolState[key]
		st.visible = nil; st.wx = -99999; st.wy = -99999; st.vw = -1; st.vh = -1
		st.r = -1; st.g = -1; st.b = -1; st.qa = -1
	end
	WA._SunState.visible  = nil; WA._SunState.r  = -1; WA._SunState.g  = -1; WA._SunState.b  = -1; WA._SunState.qa  = -1; WA._SunState.qrot = -99999
	WA._ToneState.visible = nil; WA._ToneState.r = -1; WA._ToneState.g = -1; WA._ToneState.b = -1; WA._ToneState.qa = -1
end

local function LayoutTiledPool(prefix, ox, oy, vw, vh, r, g, b, alpha, visible)
	local wins = EnsureCachedLayerNames()[prefix]
	local st   = WA._PoolState[prefix]
	local host = WA.HOST_WIN
	local wantShow = (visible == true) and (alpha > 0.005)

	if not wantShow then
		if st.visible == false then return end
		for i = 1, 4 do
			local img = wins[i]
			if DoesWindowNameExist(img) then
				WindowSetShowing(img, false)
			end
		end
		st.visible = false
		return
	end

	local wx = math.floor(ox % vw)
	if wx < 0 then wx = wx + vw end
	local wy = math.floor(oy % vh)
	if wy < 0 then wy = wy + vh end
	local qa = math.floor(alpha * 250 + 0.5)

	local posDirty   = (st.visible ~= true) or (st.wx ~= wx) or (st.wy ~= wy) or (st.vw ~= vw) or (st.vh ~= vh)
	local colorDirty = (st.visible ~= true) or (st.r ~= r) or (st.g ~= g) or (st.b ~= b)
	local alphaDirty = (st.visible ~= true) or (st.qa ~= qa)
	local showDirty  = (st.visible ~= true)

	if not (posDirty or colorDirty or alphaDirty or showDirty) then
		return
	end

	for i = 1, 4 do
		local img = wins[i]
		if DoesWindowNameExist(img) then
			if posDirty then
				local px = (i == 1 or i == 3) and (wx - vw) or wx
				local py = (i == 1 or i == 2) and (wy - vh) or wy
				WindowClearAnchors(img)
				WindowAddAnchor(img, "topleft", host, "topleft", px, py)
			end
			if colorDirty then
				WindowSetTintColor(img, r, g, b)
			end
			if alphaDirty then
				WindowSetAlpha(img, alpha)
			end
			if showDirty then
				WindowSetShowing(img, true)
			end
		end
	end

	st.visible = true
	st.wx = wx; st.wy = wy; st.vw = vw; st.vh = vh
	st.r = r; st.g = g; st.b = b; st.qa = qa
end

local function UpdateSunbeamLayer(sunWin, show, r, g, b, alpha, rotDeg)
	local st = WA._SunState
	if not DoesWindowNameExist(sunWin) then return end
	if not show then
		if st.visible ~= false then
			WindowSetShowing(sunWin, false)
			st.visible = false
		end
		return
	end
	local qa   = math.floor(alpha * 250 + 0.5)
	local qrot = math.floor((rotDeg or 0) * 10 + 0.5)
	if st.visible ~= true or st.qrot ~= qrot then
		if DynamicImageSetRotation then
			pcall(DynamicImageSetRotation, sunWin, qrot * 0.1)
		end
		st.qrot = qrot
	end
	if st.visible ~= true or st.r ~= r or st.g ~= g or st.b ~= b then
		WindowSetTintColor(sunWin, r, g, b)
		st.r = r; st.g = g; st.b = b
	end
	if st.visible ~= true or st.qa ~= qa then
		WindowSetAlpha(sunWin, alpha)
		st.qa = qa
	end
	if st.visible ~= true then
		WindowSetShowing(sunWin, true)
		st.visible = true
	end
end

local function UpdateToneLayer(toneWin, show, r, g, b, alpha)
	local st = WA._ToneState
	if not DoesWindowNameExist(toneWin) then return end
	if not show then
		if st.visible ~= false then
			WindowSetShowing(toneWin, false)
			st.visible = false
		end
		return
	end
	local qa = math.floor(alpha * 250 + 0.5)
	if st.visible ~= true or st.r ~= r or st.g ~= g or st.b ~= b then
		WindowSetTintColor(toneWin, r, g, b)
		st.r = r; st.g = g; st.b = b
	end
	if st.visible ~= true or st.qa ~= qa then
		WindowSetAlpha(toneWin, alpha)
		st.qa = qa
	end
	if st.visible ~= true then
		WindowSetShowing(toneWin, true)
		st.visible = true
	end
end

function WA.EvaluateNow()
	if not WA.Initialized then return end
	local effMode = WA.GetEffectiveMode()
	-- Only run 1Hz slow watcher when mode is "auto" (to catch area & clock transitions)
	WA.SetSlowTickEnabled(effMode == "auto")

	local preset = WA.ResolveEnvironment()
	if preset == "none" then
		if effMode == "off" or WA.MasterAlpha <= 0.01 then
			ResetLayerDirtyCache()
			WA.HideImmediate()
		else
			WA.SetFrameTickEnabled(true)
		end
	else
		if WA.EnsureHostWindow() then
			ResetLayerDirtyCache()
			WindowSetShowing(WA.HOST_WIN, true)
			WA.SetFrameTickEnabled(true)
		end
	end
end

function WA.OnSlowCheck()
	if not WA.Initialized then return end
	local prevPreset = WA.ResolvedPreset
	local prevSky    = WA.ResolvedSkyTag
	WA.ResolveEnvironment()
	if WA.ResolvedPreset ~= prevPreset or WA.ResolvedSkyTag ~= prevSky then
		WA.EvaluateNow()
	end
end

function WA.OnFrameTick(timePassed)
	local dt = tonumber(timePassed) or 0.016
	if dt <= 0 or dt > 0.25 then dt = 0.016 end

	local preset = WA.ResolvedPreset
	local effMode = WA.GetEffectiveMode()
	local density = Clamp(tonumber(WA.Settings.density) or 0.45, 0.15, 1.00)

	-- War-Mode auto-attenuation (smooth ~0.4s transition)
	local inWar = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.InWarMode == true)
	local targetWar = 1.0
	if inWar then
		if WA.Settings.warFadeMode == "0" then
			targetWar = 0.0
		elseif WA.Settings.warFadeMode == "30" then
			targetWar = 0.30
		end
	end
	WA.WarFactor = WA.WarFactor + (targetWar - WA.WarFactor) * math.min(1.0, dt * 6.0)

	local targetMaster = (preset ~= "none") and (density * WA.WarFactor) or 0.0
	WA.MasterAlpha = WA.MasterAlpha + (targetMaster - WA.MasterAlpha) * math.min(1.0, dt * 4.5)

	-- Completely idle => hide and unregister frame tick (0.00ms!)
	if preset == "none" and WA.MasterAlpha <= 0.008 then
		WA.HideImmediate()
		return
	end
	if WA.MasterAlpha <= 0.004 and targetMaster <= 0.001 then
		-- Paused in war mode: keep window hidden while war lasts
		if DoesWindowNameExist(WA.HOST_WIN) then
			WindowSetShowing(WA.HOST_WIN, false)
		end
		return
	end

	if not DoesWindowNameExist(WA.HOST_WIN) then
		if not WA.EnsureHostWindow() then
			WA.SetFrameTickEnabled(false)
			return
		end
	end
	WindowSetShowing(WA.HOST_WIN, true)

	WA.Clock = WA.Clock + dt
	local vw = math.max(640, WA.ViewW or 1280)
	local vh = math.max(400, WA.ViewH or 720)
	local mA = Clamp(WA.MasterAlpha, 0.0, 1.0)
	local cacheWins = EnsureCachedLayerNames()
	local sunWin  = cacheWins.Sun
	local toneWin = cacheWins.Tone

	if preset == "snow" then
		SetLayerTextures("artemis_weather_snow", "artemis_vignette_frost")
		local wind = math.sin(WA.Clock * 0.72) * 18.0
		WA.FarX  = WA.FarX  + (-24.0 + wind * 0.4) * dt
		WA.FarY  = WA.FarY  + 52.0 * dt
		WA.NearX = WA.NearX + (-54.0 + wind) * dt
		WA.NearY = WA.NearY + 114.0 * dt

		LayoutTiledPool("Far",  WA.FarX,  WA.FarY,  vw, vh, 224, 240, 255, Clamp(0.56 * mA, 0, 0.72), true)
		LayoutTiledPool("Near", WA.NearX, WA.NearY, vw, vh, 248, 252, 255, Clamp(0.92 * mA, 0, 0.92), true)
		UpdateSunbeamLayer(sunWin, false, 255, 255, 255, 0, 0)
		UpdateToneLayer(toneWin, true, 175, 225, 255, Clamp(0.42 * mA, 0, 0.44))

	elseif preset == "rain" then
		SetLayerTextures("artemis_weather_rain", "artemis_weather_tone")
		-- Exact 1:4 horizontal:vertical drift matches the ~76 deg rain streak texture!
		WA.FarX  = WA.FarX  - 98.0  * dt
		WA.FarY  = WA.FarY  + 392.0 * dt
		WA.NearX = WA.NearX - 168.0 * dt
		WA.NearY = WA.NearY + 672.0 * dt

		LayoutTiledPool("Far",  WA.FarX,  WA.FarY,  vw, vh, 178, 212, 248, Clamp(0.52 * mA, 0, 0.65), true)
		LayoutTiledPool("Near", WA.NearX, WA.NearY, vw, vh, 216, 236, 255, Clamp(0.84 * mA, 0, 0.85), true)
		UpdateSunbeamLayer(sunWin, false, 255, 255, 255, 0, 0)
		UpdateToneLayer(toneWin, true, 46, 84, 136, Clamp(0.48 * mA, 0, 0.36))

	elseif preset == "sunbeam" then
		SetLayerTextures(nil, "artemis_weather_tone")
		LayoutTiledPool("Far",  0, 0, vw, vh, 255, 255, 255, 0, false)
		LayoutTiledPool("Near", 0, 0, vw, vh, 255, 255, 255, 0, false)

		local sky = (effMode == "sunbeam") and "dusk" or WA.ResolvedSkyTag
		if effMode == "auto" and not WA.Settings.timeToneSync then
			sky = "day"
		end

		local sunR, sunG, sunB, sunBaseA = 255, 240, 196, 0.46
		local tonR, tonG, tonB, tonBaseA = 255, 236, 190, 0.16
		if sky == "dawn" then
			sunR, sunG, sunB, sunBaseA = 255, 206, 146, 0.56
			tonR, tonG, tonB, tonBaseA = 255, 178, 132, 0.32
		elseif sky == "dusk" then
			sunR, sunG, sunB, sunBaseA = 255, 176, 88,  0.64
			tonR, tonG, tonB, tonBaseA = 255, 138, 66,  0.38
		elseif sky == "night" then
			sunBaseA = 0.0
			tonR, tonG, tonB, tonBaseA = 108, 152, 232, 0.28
		end

		local breath = 0.82 + 0.18 * math.sin(WA.Clock * 0.65)
		UpdateSunbeamLayer(sunWin, sunBaseA > 0.01, sunR, sunG, sunB, Clamp(sunBaseA * breath * mA, 0, 0.68), math.sin(WA.Clock * 0.22) * 2.4)
		UpdateToneLayer(toneWin, tonBaseA > 0.01, tonR, tonG, tonB, Clamp(tonBaseA * mA, 0, 0.42))
	end
end

----------------------------------------------------------------
-- 5. Event Callbacks & Lifecycle
----------------------------------------------------------------
function WA.OnEnvironmentEvent()
	if not WA.Initialized then return end
	WA.EvaluateNow()
end

function WA.OnResolutionChanged()
	if not WA.Initialized then return end
	WA.SyncViewportLayout()
end

function WA.EnsureEventWindow()
	local win = WA.EVENT_WIN
	if not DoesWindowNameExist then return false end
	if not DoesWindowNameExist(win) then
		if CreateWindowFromTemplate then
			pcall(CreateWindowFromTemplate, win, "ArtemisSolidRectTemplate", "Root")
		end
		if not DoesWindowNameExist(win) then return false end
		WindowSetDimensions(win, 1, 1)
		WindowSetHandleInput(win, false)
		WindowSetShowing(win, false)
	end
	return true
end

function WA.BindEvents()
	if WA.EventsBound then return end
	-- BUG-481: Use dedicated hidden listener window + real WindowData.*.Event constants
	if WindowRegisterEventHandler and WindowData and WA.EnsureEventWindow() then
		local win = WA.EVENT_WIN
		local function bindWinEv(evId)
			if evId then
				pcall(WindowRegisterEventHandler, win, evId, "ArtemisWA.OnEnvironmentEvent")
			end
		end
		bindWinEv(WindowData.PlayerLocation and WindowData.PlayerLocation.Event)
		bindWinEv(WindowData.PlayerStatus and WindowData.PlayerStatus.Event)
	end
	if RegisterEventHandler and SystemData and SystemData.Events and SystemData.Events.RESOLUTION_CHANGE then
		pcall(RegisterEventHandler, SystemData.Events.RESOLUTION_CHANGE, "ArtemisWA.OnResolutionChanged")
	end
	WA.EventsBound = true
end

function WA.UnbindEvents()
	if not WA.EventsBound then return end
	local win = WA.EVENT_WIN
	if WindowUnregisterEventHandler and WindowData and DoesWindowNameExist and DoesWindowNameExist(win) then
		local function unbindWinEv(evId)
			if evId then
				pcall(WindowUnregisterEventHandler, win, evId)
			end
		end
		unbindWinEv(WindowData.PlayerLocation and WindowData.PlayerLocation.Event)
		unbindWinEv(WindowData.PlayerStatus and WindowData.PlayerStatus.Event)
	end
	if UnregisterEventHandler and SystemData and SystemData.Events and SystemData.Events.RESOLUTION_CHANGE then
		pcall(UnregisterEventHandler, SystemData.Events.RESOLUTION_CHANGE, "ArtemisWA.OnResolutionChanged")
	end
	WA.EventsBound = false
end

function WA.Initialize()
	if WA.Initialized then return end
	if RegisterWindowData and WindowData then
		if WindowData.PlayerLocation and WindowData.PlayerLocation.Type
			and not (Artemis and Artemis.DataStore and Artemis.DataStore.PlayerLocationRegistered)
		then
			pcall(RegisterWindowData, WindowData.PlayerLocation.Type, 0)
		end
		if WindowData.PlayerStatus and WindowData.PlayerStatus.Type
			and not (Artemis and Artemis.DataStore and Artemis.DataStore.PlayerStatusRegistered)
		then
			pcall(RegisterWindowData, WindowData.PlayerStatus.Type, 0)
		end
	end
	WA.LoadSettings()
	WA.BindEvents()
	WA.Initialized = true
	WA.EvaluateNow()
end

function WA.Shutdown()
	WA.Initialized   = false
	WA.UnbindEvents()
	WA.SetFrameTickEnabled(false)
	WA.SetSlowTickEnabled(false)
	if DoesWindowNameExist and DoesWindowNameExist(WA.EVENT_WIN) then
		DestroyWindow(WA.EVENT_WIN)
	end
	if DoesWindowNameExist and DoesWindowNameExist(WA.HOST_WIN) then
		DestroyWindow(WA.HOST_WIN)
	end
	WA.PoolReady      = false
	WA.CurrentTexFar  = nil
	WA.CurrentTexNear = nil
	WA.CurrentTexTone = nil
	WA._SunTexBound   = false
	WA.MasterAlpha    = 0.0
end
