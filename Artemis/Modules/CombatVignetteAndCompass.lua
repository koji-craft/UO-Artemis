----------------------------------------------------------------
-- Artemis Screen-Edge Vignette & Radial Compass Module (PROP-001)
-- File: Modules/CombatVignetteAndCompass.lua
--
-- Phase 1 (BUG-272): GPU Screen-Edge Vignette Alerts
--   - Central ~75% completely clear (handleinput="false", layer="background").
--   - 5 Priority States (zero extra packets, existing DataStore/BuffDebuff only):
--     1. Mortal Strike (Yellow, UO Mortal HP bar aligned, 2.2Hz sharp warning pulse)
--     2. Low HP (Crimson, heartbeat pulse scales with missing HP)
--     3. Poison (Toxic Green, 0.9Hz calm breathing pulse)
--     4. Paralyze / Freeze (Frost Cyan, corner crystal shimmer)
--     5. Hidden / Invisibility (Silver-Blue, calm stealth rim, fast fade-out on reveal)
--   - Ghost / dead auto-extinguish, 0.00ms idle (unregistered when inactive).
--   - 3.0s live preview helper for SettingsMenu.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.CombatVignetteAndCompass = Artemis.CombatVignetteAndCompass or {}

local CVC = Artemis.CombatVignetteAndCompass
ArtemisCVC = CVC -- 1-dot global alias for UOSA event callbacks

CVC.VIGNETTE_HOST    = "ArtemisScreenVignetteHost"
CVC.VIGNETTE_IMG     = "ArtemisScreenVignetteHostImg"
CVC.EVENT_WIN        = "ArtemisCVCEventListener"
CVC.TICK_NAME        = "ArtemisVignetteAnimTick"
CVC.RECHECK_INTERVAL = 0.14
CVC.RecheckAccum     = 0.0

-- Phase 2 (BUG-273): Radial Compass Ring constants & fixed pool
CVC.COMPASS_HOST        = "ArtemisRadialCompassHost"
CVC.COMPASS_RING_IMG    = "ArtemisRadialCompassRingImg"
CVC.COMPASS_TICK_NAME   = "ArtemisCompassAnimTick"
CVC.COMPASS_MAX_SLOTS   = 6
CVC.COMPASS_RAD_CHOICES = { 110, 135, 165 }
CVC.COMPASS_OPA_CHOICES = { 0.15, 0.24, 0.38, 0.55 }
CVC.COMPASS_COLORS      = {
	treasure = { r = 248, g = 214, b = 112 }, -- Gold
	corpse   = { r = 77,  g = 232, b = 255 }, -- Cyan
	party    = { r = 92,  g = 248, b = 182 }, -- Emerald
	pin      = { r = 200, g = 156, b = 255 }, -- Lavender
}

CVC.INTENSITY_CHOICES = { 0.25, 0.40, 0.55, 0.75, 1.00 }
CVC.HP_THRESH_CHOICES = { 0.20, 0.30, 0.35, 0.40, 0.50 }
-- BUG-277: 3-level Vignette Frame Strength (zero extra VRAM: center overscan + alpha multiplier)
CVC.VIGNETTE_FRAME_SPECS = {
	weak   = { edgeScale = 1.22, alphaMul = 0.48 }, -- Subtle rim (center ~88-90% clear)
	medium = { edgeScale = 1.12, alphaMul = 0.72 }, -- Balanced default (~35-40% slimmer edge)
	strong = { edgeScale = 1.00, alphaMul = 1.00 }, -- Original bold frame
}

CVC.STATE_SPECS = {
	mortal = {
		priority = 1,
		tex      = "artemis_vignette_soft",
		r        = 255, g = 216, b = 48,
		minMul   = 0.54, maxMul = 1.00,
		freqHz   = 2.20,
		baseCap  = 0.88,
	},
	lowhp = {
		priority = 2,
		tex      = "artemis_vignette_soft",
		r        = 228, g = 24, b = 36,
		minMul   = 0.48, maxMul = 1.00,
		freqHz   = 1.40,
		baseCap  = 0.92,
	},
	poison = {
		priority = 3,
		tex      = "artemis_vignette_soft",
		r        = 46, g = 224, b = 88,
		minMul   = 0.56, maxMul = 0.95,
		freqHz   = 0.90,
		baseCap  = 0.80,
	},
	paralyze = {
		priority = 4,
		tex      = "artemis_vignette_frost",
		r        = 136, g = 224, b = 255,
		minMul   = 0.62, maxMul = 1.00,
		freqHz   = 3.10,
		baseCap  = 0.86,
	},
	stealth = {
		priority = 5,
		tex      = "artemis_vignette_soft",
		r        = 158, g = 196, b = 236,
		minMul   = 0.78, maxMul = 0.96,
		freqHz   = 0.45,
		baseCap  = 0.52,
	},
}

CVC.Settings = {
	vignetteEnabled       = true,
	vignetteFrameStrength = "medium", -- "weak" | "medium" (default) | "strong" (original)
	vignetteIntensity     = 0.55,
	lowHpThreshold        = 0.35,
	enableMortal      = true,
	enableLowHp       = true,
	enablePoison      = true,
	enableParalyze    = true,
	enableStealth     = true,
	-- Phase 2: Radial Compass Ring (Default ON, subtle 24% opacity, 135px radius)
	compassEnabled    = true,
	compassRadius     = 135,
	compassOpacity    = 0.24,
	compassShowDist   = true,
	compassTreasure   = true,
	compassCorpse     = true,
	compassParty      = true,
	compassPin        = true,
}

CVC.Initialized         = false
CVC.TickActive          = false
CVC.ActiveState         = nil
CVC.DisplayState        = nil
CVC.CurrentTex          = nil
CVC.CurrentAlpha        = 0.0
CVC.PulseClock          = 0.0
CVC.LastHpRatio         = 1.0
CVC.PreviewState        = nil
CVC.PreviewRemain       = 0.0
CVC.EventsBound         = false
-- Phase 2 runtime state
CVC.CompassTickActive   = false
CVC.CompassPoolReady    = false
CVC.CompassAlpha        = 0.0
CVC.CompassScanAccum    = 0.0
CVC.CompassTargets      = {}
CVC.CompassSlotAngles   = {}
CVC.CompassPreviewRem   = 0.0
CVC.CompassPreviewClock = 0.0
CVC.CompassWatchActive  = false

local function W(str)
	if type(str) == "wstring" then return str end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(str or ""))
	end
	return StringToWString(tostring(str or ""))
end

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

function CVC.GetVignetteFrameSpec()
	local k = CVC.Settings and CVC.Settings.vignetteFrameStrength or "medium"
	return CVC.VIGNETTE_FRAME_SPECS[k] or CVC.VIGNETTE_FRAME_SPECS.medium
end

function CVC.SetVignetteFrameStrength(mode)
	local k = (mode == "weak" or mode == "medium" or mode == "strong") and mode or "medium"
	CVC.Settings.vignetteFrameStrength = k
	CVC.SaveSettings()
	CVC.SyncVignetteLayout()
	CVC.EvaluateNow()
end

----------------------------------------------------------------
-- 1. Persistence
----------------------------------------------------------------
function CVC.LoadSettings()
	local S = CVC.Settings
	S.vignetteEnabled   = LoadBool("ArtemisCVC_VignetteEnabled", true)
	local fs = LoadStr("ArtemisCVC_VignetteFrameStrength", "medium")
	if fs ~= "weak" and fs ~= "medium" and fs ~= "strong" then fs = "medium" end
	S.vignetteFrameStrength = fs
	S.vignetteIntensity = Clamp(LoadNum("ArtemisCVC_VignetteIntensity", 0.55), 0.15, 1.00)
	S.lowHpThreshold    = Clamp(LoadNum("ArtemisCVC_LowHpThreshold", 0.35), 0.10, 0.70)
	S.enableMortal      = LoadBool("ArtemisCVC_EnableMortal", true)
	S.enableLowHp       = LoadBool("ArtemisCVC_EnableLowHp", true)
	S.enablePoison      = LoadBool("ArtemisCVC_EnablePoison", true)
	S.enableParalyze    = LoadBool("ArtemisCVC_EnableParalyze", true)
	S.enableStealth     = LoadBool("ArtemisCVC_EnableStealth", true)
	-- Phase 2: Compass
	S.compassEnabled    = LoadBool("ArtemisCVC_CompassEnabled", true)
	S.compassRadius     = Clamp(LoadNum("ArtemisCVC_CompassRadius", 135), 90, 200)
	S.compassOpacity    = Clamp(LoadNum("ArtemisCVC_CompassOpacity", 0.24), 0.10, 0.85)
	S.compassShowDist   = LoadBool("ArtemisCVC_CompassShowDist", true)
	S.compassTreasure   = LoadBool("ArtemisCVC_CompassTreasure", true)
	S.compassCorpse     = LoadBool("ArtemisCVC_CompassCorpse", true)
	S.compassParty      = LoadBool("ArtemisCVC_CompassParty", true)
	S.compassPin        = LoadBool("ArtemisCVC_CompassPin", true)
end

function CVC.SaveSettings()
	local S = CVC.Settings
	SaveBool("ArtemisCVC_VignetteEnabled", S.vignetteEnabled)
	SaveStr("ArtemisCVC_VignetteFrameStrength", S.vignetteFrameStrength or "medium")
	SaveNum("ArtemisCVC_VignetteIntensity", S.vignetteIntensity)
	SaveNum("ArtemisCVC_LowHpThreshold", S.lowHpThreshold)
	SaveBool("ArtemisCVC_EnableMortal", S.enableMortal)
	SaveBool("ArtemisCVC_EnableLowHp", S.enableLowHp)
	SaveBool("ArtemisCVC_EnablePoison", S.enablePoison)
	SaveBool("ArtemisCVC_EnableParalyze", S.enableParalyze)
	SaveBool("ArtemisCVC_EnableStealth", S.enableStealth)
	-- Phase 2: Compass
	SaveBool("ArtemisCVC_CompassEnabled", S.compassEnabled)
	SaveNum("ArtemisCVC_CompassRadius", S.compassRadius)
	SaveNum("ArtemisCVC_CompassOpacity", S.compassOpacity)
	SaveBool("ArtemisCVC_CompassShowDist", S.compassShowDist)
	SaveBool("ArtemisCVC_CompassTreasure", S.compassTreasure)
	SaveBool("ArtemisCVC_CompassCorpse", S.compassCorpse)
	SaveBool("ArtemisCVC_CompassParty", S.compassParty)
	SaveBool("ArtemisCVC_CompassPin", S.compassPin)
end

----------------------------------------------------------------
-- 2. Viewport Sizing & Full-Screen Background Overlay Window
----------------------------------------------------------------
function CVC.GetViewportSize()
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

function CVC.EnsureVignetteWindow()
	local host = CVC.VIGNETTE_HOST
	local img  = CVC.VIGNETTE_IMG
	if not DoesWindowNameExist(host) then
		CreateWindowFromTemplate(host, "ArtemisScreenOverlayHostTemplate", "Root")
		if not DoesWindowNameExist(host) then return false end
		WindowSetHandleInput(host, false)
		WindowSetShowing(host, false)
	end
	if not DoesWindowNameExist(img) then
		CreateWindowFromTemplate(img, "ArtemisScreenOverlayImgTemplate", host)
		if not DoesWindowNameExist(img) then return false end
		WindowSetHandleInput(img, false)
		WindowClearAnchors(img)
		WindowAddAnchor(img, "topleft", host, "topleft", 0, 0)
		WindowAddAnchor(img, "bottomright", host, "bottomright", 0, 0)
	end
	CVC.SyncVignetteLayout()
	return true
end

function CVC.SyncVignetteLayout()
	local host = CVC.VIGNETTE_HOST
	local img  = CVC.VIGNETTE_IMG
	if not DoesWindowNameExist(host) then return end
	local vw, vh = CVC.GetViewportSize()
	WindowClearAnchors(host)
	WindowAddAnchor(host, "topleft", "Root", "topleft", 0, 0)
	WindowAddAnchor(host, "bottomright", "Root", "bottomright", 0, 0)
	WindowSetDimensions(host, vw, vh)
	if DoesWindowNameExist(img) then
		-- BUG-277: Center-anchored overscan clips outer thickness cleanly at viewport edges (0MB extra VRAM)
		local fspec = CVC.GetVignetteFrameSpec()
		local imgW = math.floor(vw * (fspec.edgeScale or 1.12) + 0.5)
		local imgH = math.floor(vh * (fspec.edgeScale or 1.12) + 0.5)
		WindowClearAnchors(img)
		WindowAddAnchor(img, "center", host, "center", 0, 0)
		WindowSetDimensions(img, imgW, imgH)
		if DynamicImageSetTextureDimensions then
			pcall(DynamicImageSetTextureDimensions, img, 512, 512)
		end
		if DynamicImageSetTextureScale then
			pcall(DynamicImageSetTextureScale, img, 1.0)
		end
	end
end

function CVC.HideVignetteImmediate()
	CVC.CurrentAlpha = 0.0
	CVC.DisplayState = nil
	CVC.RecheckAccum = 0.0
	if DoesWindowNameExist(CVC.VIGNETTE_IMG) then
		WindowSetAlpha(CVC.VIGNETTE_IMG, 0.0)
	end
	if DoesWindowNameExist(CVC.VIGNETTE_HOST) then
		WindowSetShowing(CVC.VIGNETTE_HOST, false)
	end
	CVC.SetTickEnabled(false)
end

----------------------------------------------------------------
-- 3. Existing Data-Source Status Detection (Zero Extra Packets)
----------------------------------------------------------------
local function IsPlayerDeadNow(ps)
	if type(IsPlayerDead) == "function" then
		local okDead, dead = pcall(IsPlayerDead)
		if okDead and dead == true then
			return true
		end
	end
	ps = ps or (WindowData and WindowData.PlayerStatus) or nil
	if ps and ps.IsDead == true then
		return true
	end
	local curHp = (ps and tonumber(ps.CurrentHealth)) or 0
	local maxHp = (ps and tonumber(ps.MaxHealth)) or 0
	if maxHp > 0 and curHp <= 0 then
		return true
	end
	return false
end

-- BUG-493: Strict active buff check aligned with DataStore.IsSelfBuffActive
-- (prevents ghost IsBeingRemoved=true tables or flat WindowData.BuffDebuff fields from locking vignettes on).
local function HasAnyBuffId(ids)
	if not ids or not BuffDebuff or not BuffDebuff.BuffWindowId or not BuffDebuff.BuffData then
		return false
	end
	local bw = BuffDebuff.BuffWindowId
	local bd = BuffDebuff.BuffData
	for i = 1, #ids do
		local id = ids[i]
		if bw[id] == true then
			local entry = bd[id]
			if entry and entry.IsBeingRemoved ~= true then
				return true
			end
		end
	end
	return false
end

function CVC.DetectActiveState()
	-- Active 3s settings preview overrides normal state (even if user is full HP in town)
	if CVC.PreviewState and CVC.PreviewRemain > 0 and CVC.STATE_SPECS[CVC.PreviewState] then
		return CVC.PreviewState, 0.20
	end

	local S = CVC.Settings
	if not S.vignetteEnabled then
		return nil, 1.0
	end

	local ps = (WindowData and WindowData.PlayerStatus) or nil
	local pid = (ps and tonumber(ps.PlayerId)) or 0
	local curHp = (ps and tonumber(ps.CurrentHealth)) or 0
	local maxHp = (ps and tonumber(ps.MaxHealth)) or 0

	-- Auto-extinguish while dead / ghost or uninitialized
	if IsPlayerDeadNow(ps) or maxHp <= 0 then
		return nil, 0.0
	end

	local hpRatio = (maxHp > 0) and Clamp(curHp / maxHp, 0.0, 1.0) or 1.0
	CVC.LastHpRatio = hpRatio

	local vState = 0
	if Artemis and Artemis.DataStore and Artemis.DataStore.GetPlayerVisualState then
		vState = Artemis.DataStore.GetPlayerVisualState()
	else
		vState = (ps and tonumber(ps.VisualStateId)) or 0
		if vState == 0 and pid > 0 and WindowData and WindowData.HealthBarColor and WindowData.HealthBarColor[pid] then
			vState = tonumber(WindowData.HealthBarColor[pid].VisualStateId) or 0
		end
	end

	-- Priority 1: Mortal Strike (Yellow, highest urgency - healing blocked)
	if S.enableMortal and ((vState == 2) or HasAnyBuffId({ 1027 })) then
		return "mortal", hpRatio
	end

	-- Priority 2: Low HP Crisis (Crimson heartbeat pulse)
	if S.enableLowHp and maxHp > 0 and curHp > 0 and hpRatio <= (tonumber(S.lowHpThreshold) or 0.35) then
		return "lowhp", hpRatio
	end

	-- Priority 3: Poison (Toxic Green)
	if S.enablePoison and ((vState == 1) or HasAnyBuffId({ 1038 })) then
		return "poison", hpRatio
	end

	-- Priority 4: Paralyze / Freeze (Frost Cyan corner crystals)
	if S.enableParalyze and HasAnyBuffId({ 1037, 1107, 1108 }) then
		return "paralyze", hpRatio
	end

	-- Priority 5: Hidden / Invisibility (Calm Silver-Blue stealth rim)
	if S.enableStealth and HasAnyBuffId({ 1012, 1036, 1149 }) then
		return "stealth", hpRatio
	end

	return nil, hpRatio
end

----------------------------------------------------------------
-- 4. Zero-Idle Animation Tick & Appearance Application
----------------------------------------------------------------
function CVC.SetTickEnabled(wantActive)
	if not (Artemis and Artemis.Scheduler) then return end
	if wantActive then
		if not CVC.TickActive then
			CVC.TickActive = true
			Artemis.Scheduler.Register(CVC.TICK_NAME, "frame", CVC.OnTick)
		end
	else
		if CVC.TickActive then
			CVC.TickActive = false
			Artemis.Scheduler.Unregister(CVC.TICK_NAME)
		end
	end
end

function CVC.ApplyStateTextureAndTint(stateKey)
	local spec = CVC.STATE_SPECS[stateKey]
	if not spec then return end
	if not CVC.EnsureVignetteWindow() then return end
	local img = CVC.VIGNETTE_IMG
	if CVC.CurrentTex ~= spec.tex then
		CVC.CurrentTex = spec.tex
		pcall(DynamicImageSetTexture, img, spec.tex, 0, 0)
		if DynamicImageSetTextureDimensions then
			pcall(DynamicImageSetTextureDimensions, img, 512, 512)
		end
	end
	WindowSetTintColor(img, spec.r, spec.g, spec.b)
end

function CVC.EvaluateNow()
	local newState, hpRatio = CVC.DetectActiveState()
	CVC.ActiveState = newState
	if newState then
		if CVC.DisplayState ~= newState then
			CVC.DisplayState = newState
			CVC.PulseClock = 0.0
			CVC.ApplyStateTextureAndTint(newState)
		end
		if DoesWindowNameExist(CVC.VIGNETTE_HOST) then
			WindowSetShowing(CVC.VIGNETTE_HOST, true)
		end
		CVC.SetTickEnabled(true)
	else
		-- If already completely faded out (or dead/master OFF), stop immediately at 0.00ms
		if IsPlayerDeadNow() or (not CVC.Settings.vignetteEnabled) or CVC.CurrentAlpha <= 0.01 then
			CVC.HideVignetteImmediate()
		else
			-- Let OnTick smoothly fade out in ~0.15s, then unregister automatically
			CVC.SetTickEnabled(true)
		end
	end
	return newState, hpRatio
end

function CVC.OnTick(timePassed)
	local dt = tonumber(timePassed) or 0.016
	if dt <= 0 or dt > 0.25 then dt = 0.016 end

	if CVC.PreviewRemain > 0 then
		CVC.PreviewRemain = CVC.PreviewRemain - dt
		if CVC.PreviewRemain <= 0 then
			CVC.PreviewRemain = 0
			CVC.PreviewState  = nil
			CVC.EvaluateNow()
			if not CVC.TickActive then
				return
			end
		end
	end

	-- BUG-481: Safety re-evaluation while tick is active (0.00ms when idle because tick is unregistered)
	CVC.RecheckAccum = (tonumber(CVC.RecheckAccum) or 0.0) + dt
	if CVC.RecheckAccum >= (CVC.RECHECK_INTERVAL or 0.14) then
		CVC.RecheckAccum = 0.0
		local liveState = CVC.DetectActiveState()
		if liveState ~= CVC.ActiveState then
			CVC.EvaluateNow()
			if not CVC.TickActive then
				return
			end
		end
	end

	local stateKey = CVC.ActiveState
	if stateKey and CVC.STATE_SPECS[stateKey] then
		local spec = CVC.STATE_SPECS[stateKey]
		if CVC.DisplayState ~= stateKey then
			CVC.DisplayState = stateKey
			CVC.ApplyStateTextureAndTint(stateKey)
		end
		if not DoesWindowNameExist(CVC.VIGNETTE_HOST) then
			if not CVC.EnsureVignetteWindow() then
				CVC.SetTickEnabled(false)
				return
			end
			CVC.ApplyStateTextureAndTint(stateKey)
		end

		local freq = spec.freqHz
		local urgencyBoost = 1.0
		if stateKey == "lowhp" then
			local thresh = math.max(0.10, tonumber(CVC.Settings.lowHpThreshold) or 0.35)
			local deficit = Clamp(1.0 - (CVC.LastHpRatio / thresh), 0.0, 1.0)
			-- Lower HP => faster heartbeat (1.3Hz -> 2.8Hz) & stronger edge
			freq = 1.30 + deficit * 1.50
			urgencyBoost = 0.78 + deficit * 0.26
		end

		CVC.PulseClock = CVC.PulseClock + dt
		local wave = 0.5 + 0.5 * math.sin(CVC.PulseClock * freq * 6.2831853)
		if stateKey == "lowhp" then
			-- Double-beat cardiac feel
			local beat2 = math.max(0, math.sin(CVC.PulseClock * freq * 6.2831853 * 2.0 - 0.8))
			wave = Clamp(wave * 0.72 + beat2 * 0.28, 0.0, 1.0)
		end

		local intensity = Clamp(tonumber(CVC.Settings.vignetteIntensity) or 0.55, 0.15, 1.00)
		local fspec = CVC.GetVignetteFrameSpec()
		local targetAlpha = Clamp(spec.baseCap * intensity * (fspec.alphaMul or 0.72) * urgencyBoost * (spec.minMul + (spec.maxMul - spec.minMul) * wave), 0.02, 0.92)
		-- Fast smooth attack (0.12s)
		local step = math.min(1.0, dt * 10.0)
		CVC.CurrentAlpha = CVC.CurrentAlpha + (targetAlpha - CVC.CurrentAlpha) * step
		WindowSetShowing(CVC.VIGNETTE_HOST, true)
		WindowSetAlpha(CVC.VIGNETTE_IMG, CVC.CurrentAlpha)
	else
		-- Fast fade-out (~0.15s) then unregister tick for 0.00ms idle
		CVC.CurrentAlpha = CVC.CurrentAlpha - dt * 6.8
		if CVC.CurrentAlpha <= 0.01 then
			CVC.HideVignetteImmediate()
		elseif DoesWindowNameExist(CVC.VIGNETTE_IMG) then
			WindowSetAlpha(CVC.VIGNETTE_IMG, CVC.CurrentAlpha)
		end
	end
end

----------------------------------------------------------------
-- 5. Live 3-Second Preview (Callable from SettingsMenu)
----------------------------------------------------------------
function CVC.PreviewVignette(stateKey, durationSec)
	if not stateKey or not CVC.STATE_SPECS[stateKey] then
		CVC.PreviewState  = nil
		CVC.PreviewRemain = 0
		CVC.EvaluateNow()
		return
	end
	CVC.PreviewState  = stateKey
	CVC.PreviewRemain = tonumber(durationSec) or 3.0
	CVC.DisplayState  = nil -- force texture/tint reapply immediately
	CVC.EvaluateNow()
end

----------------------------------------------------------------
-- 6. Phase 2 (BUG-273): Radial Compass Ring (45-deg Isometric)
----------------------------------------------------------------
local function SafeWStringToString(ws)
	if type(ws) == "string" then return ws end
	if type(ws) == "wstring" then
		if WStringToString then
			local ok, s = pcall(WStringToString, ws)
			if ok and type(s) == "string" then return s end
		end
		return tostring(ws)
	end
	return ""
end

local function GetSelfNameLower()
	local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if pid > 0 and WindowData and WindowData.MobileName and WindowData.MobileName[pid] and WindowData.MobileName[pid].MobName then
		local s = string.lower(string.gsub(SafeWStringToString(WindowData.MobileName[pid].MobName), "^%s*(.-)%s*$", "%1"))
		s = string.gsub(s, "^lord%s+", "")
		s = string.gsub(s, "^lady%s+", "")
		return s
	end
	return ""
end

-- UO 45-deg isometric north (-Y) maps to screen top-right (+X, -Y)
-- UOSA DynamicImageSetRotation rotates clockwise from 12 o'clock (0 deg = straight up)
function CVC.WorldDeltaToScreenAngle(dx, dy)
	local screenDx = dx - dy
	local screenDy = dx + dy
	local rad = math.atan2(screenDy, screenDx)
	local deg = (math.deg(rad) + 90.0) % 360.0
	if deg < 0 then deg = deg + 360.0 end
	return deg, rad
end

function CVC.EnsureCompassWindow()
	local host = CVC.COMPASS_HOST
	if not DoesWindowNameExist(host) then
		CreateWindowFromTemplate(host, "ArtemisScreenOverlayHostTemplate", "Root")
		if not DoesWindowNameExist(host) then return false end
		WindowSetHandleInput(host, false)
		WindowSetShowing(host, false)
		CVC.CompassPoolReady = false
	end
	if not CVC.CompassPoolReady then
		-- Base ring image
		local ring = CVC.COMPASS_RING_IMG
		if not DoesWindowNameExist(ring) then
			CreateWindowFromTemplate(ring, "ArtemisScreenOverlayImgTemplate", host)
		end
		if DoesWindowNameExist(ring) then
			WindowSetHandleInput(ring, false)
			pcall(DynamicImageSetTexture, ring, "artemis_compass_ring", 0, 0)
			if DynamicImageSetTextureDimensions then
				pcall(DynamicImageSetTextureDimensions, ring, 512, 512)
			end
			if DynamicImageSetTextureScale then
				pcall(DynamicImageSetTextureScale, ring, 1.0)
			end
			WindowSetTintColor(ring, 214, 234, 255)
			WindowClearAnchors(ring)
			WindowAddAnchor(ring, "center", host, "center", 0, 0)
		end

		-- Pre-create fixed pool of 6 rotating arc pointers + 6 distance labels
		for i = 1, CVC.COMPASS_MAX_SLOTS do
			local arc = host .. "Arc" .. tostring(i)
			if not DoesWindowNameExist(arc) then
				CreateWindowFromTemplate(arc, "ArtemisScreenOverlayImgTemplate", host)
			end
			if DoesWindowNameExist(arc) then
				WindowSetHandleInput(arc, false)
				pcall(DynamicImageSetTexture, arc, "artemis_compass_arc", 0, 0)
				if DynamicImageSetTextureDimensions then
					pcall(DynamicImageSetTextureDimensions, arc, 512, 512)
				end
				if DynamicImageSetTextureScale then
					pcall(DynamicImageSetTextureScale, arc, 1.0)
				end
				WindowClearAnchors(arc)
				WindowAddAnchor(arc, "center", host, "center", 0, 0)
				WindowSetShowing(arc, false)
			end

			local lbl = host .. "Dist" .. tostring(i)
			if not DoesWindowNameExist(lbl) then
				CreateWindowFromTemplate(lbl, "ArtemisCompassDistLabelTemplate", host)
			end
			if DoesWindowNameExist(lbl) then
				WindowSetHandleInput(lbl, false)
				WindowSetShowing(lbl, false)
			end
		end
		CVC.CompassPoolReady = true
	end
	return true
end

function CVC.HideCompassImmediate()
	CVC.CompassAlpha = 0.0
	CVC._CompassHostCache = nil
	CVC._CompassSlotCache = nil
	if DoesWindowNameExist(CVC.COMPASS_HOST) then
		WindowSetShowing(CVC.COMPASS_HOST, false)
	end
	CVC.SetCompassTickEnabled(false)
end

function CVC.SetCompassTickEnabled(wantActive)
	if not (Artemis and Artemis.Scheduler) then return end
	if wantActive then
		if not CVC.CompassTickActive then
			CVC.CompassTickActive = true
			Artemis.Scheduler.Register(CVC.COMPASS_TICK_NAME, "frame", CVC.OnCompassTick)
		end
	else
		if CVC.CompassTickActive then
			CVC.CompassTickActive = false
			Artemis.Scheduler.Unregister(CVC.COMPASS_TICK_NAME)
		end
	end
end

function CVC.SetCompassWatcherEnabled(wantWatch)
	if not (Artemis and Artemis.Scheduler) then return end
	if wantWatch then
		if not CVC.CompassWatchActive then
			CVC.CompassWatchActive = true
			Artemis.Scheduler.Register("ArtemisCompassSlowWatch", "slow", CVC.OnCompassSlowWatch)
		end
	else
		if CVC.CompassWatchActive then
			CVC.CompassWatchActive = false
			Artemis.Scheduler.Unregister("ArtemisCompassSlowWatch")
		end
	end
end

function CVC.CollectCompassTargets()
	local out = {}
	-- Live 4s preview mode generates 4 dummy bearings rotating smoothly
	if CVC.CompassPreviewRem > 0 then
		local baseDeg = (CVC.CompassPreviewClock * 42.0) % 360.0
		local specs = {
			{ kind = "treasure", deg = (45.0  + baseDeg) % 360.0, dist = 42, fade = 1.0 },
			{ kind = "corpse",   deg = (308.0 + baseDeg) % 360.0, dist = 18, fade = 1.0 },
			{ kind = "party",    deg = (135.0 + baseDeg) % 360.0, dist = 26, fade = 1.0 },
			{ kind = "pin",      deg = (225.0 + baseDeg) % 360.0, dist = 64, fade = 1.0 },
		}
		for i = 1, #specs do
			local sp = specs[i]
			local rad = math.rad(sp.deg - 90.0)
			out[#out + 1] = {
				kind = sp.kind,
				deg  = sp.deg,
				rad  = rad,
				dist = sp.dist,
				fade = sp.fade,
			}
		end
		return out
	end

	local S = CVC.Settings
	if not S.compassEnabled then return out end
	local pl = WindowData and WindowData.PlayerLocation
	if not pl then return out end
	local px = tonumber(pl.x) or 0
	local py = tonumber(pl.y) or 0
	local pFacet = tonumber(pl.facet) or 0
	if px == 0 and py == 0 then return out end

	-- Unified bearing resolver: uses A* sea route + world wrap when player is at sea, exact planar vector inland
	local srp = Artemis and Artemis.SeaRoutePlanner or nil
	local function ResolveTargetVec(tx, ty)
		if srp and srp.ResolveNavVector then
			return srp.ResolveNavVector(px, py, tx, ty, pFacet)
		end
		local dx = tx - px
		local dy = ty - py
		return dx, dy, math.sqrt(dx * dx + dy * dy), false, false
	end

	-- 1. Treasure Hunt active target (Gold - ONLY when TreasureHuntNavi is actively enabled & unpaused and map is not completed; BUG-289)
	local treasureX, treasureY = nil, nil
	local thn = Artemis and Artemis.TreasureHuntNavi
	if S.compassTreasure and thn and thn.Settings and thn.Settings.Enabled == true and (not thn.RunwayPaused) and thn.GetSelectedEntry then
		local ok, sel = pcall(thn.GetSelectedEntry)
		if ok and type(sel) == "table" and tonumber(sel.x) and tonumber(sel.y) and (tonumber(sel.x) ~= 0 or tonumber(sel.y) ~= 0) and (sel.facet == nil or tonumber(sel.facet) == pFacet) then
			if (not sel.completed) and (not sel.isDug) then
				local tx = tonumber(sel.x)
				local ty = tonumber(sel.y)
				treasureX, treasureY = tx, ty
				local dx, dy, dist, wrapped = ResolveTargetVec(tx, ty)
				if dist > 3.0 then
					local deg, rad = CVC.WorldDeltaToScreenAngle(dx, dy)
					local fade = Clamp((dist - 3.0) / 3.0, 0.25, 1.0)
					out[#out + 1] = { kind = "treasure", deg = deg, rad = rad, dist = math.floor(dist + 0.5), fade = fade, wrapped = wrapped }
				end
			end
		end
	end

	-- 2. Player Corpse (Cyan): MapWindow.DeathLocation or Waypoint wtype == 1
	local corpseFound = false
	local corpseX, corpseY = nil, nil
	if MapWindow and type(MapWindow.DeathLocation) == "table" then
		local dl = MapWindow.DeathLocation
		local dlx = tonumber(dl.x)
		local dly = tonumber(dl.y)
		if dlx and dly and (dlx ~= 0 or dly ~= 0) and (dl.facet == nil or tonumber(dl.facet) == pFacet) then
			corpseX, corpseY = dlx, dly
			if S.compassCorpse then
				local dx, dy, dist, wrapped = ResolveTargetVec(dlx, dly)
				if dist > 3.0 then
					local deg, rad = CVC.WorldDeltaToScreenAngle(dx, dy)
					local fade = Clamp((dist - 3.0) / 3.0, 0.25, 1.0)
					out[#out + 1] = { kind = "corpse", deg = deg, rad = rad, dist = math.floor(dist + 0.5), fade = fade, wrapped = wrapped }
					corpseFound = true
				end
			end
		end
	end

	-- 3. MapWindow.NavTarget (Lavender - explicit nav destination ONLY; idle custom pins wtype=15 ignored per BUG-276;
	--    suppress auto death-location nav and pins overlapping corpse/treasure targets per BUG-297)
	if S.compassPin and MapWindow and type(MapWindow.NavTarget) == "table" then
		local nt = MapWindow.NavTarget
		local ntx = tonumber(nt.x)
		local nty = tonumber(nt.y)
		if ntx and nty and (ntx ~= 0 or nty ~= 0) and (nt.facet == nil or tonumber(nt.facet) == pFacet) then
			local ntName = ""
			if type(nt.name) == "string" then
				ntName = nt.name
			elseif nt.name ~= nil and Artemis and Artemis.S then
				local okS, sVal = pcall(Artemis.S, nt.name)
				if okS and type(sVal) == "string" then ntName = sVal end
			end
			local ntLow = string.lower(string.gsub(ntName, "^%s*(.-)%s*$", "%1"))
			local isAutoDeathNav = (string.find(ntName, "死亡地点", 1, true) ~= nil)
				or (ntLow == "death")
				or (ntLow == "death location")
				or (ntLow == "corpse")
				or (ntLow == "corpse location")
			local overlapsCorpse = (corpseX ~= nil and math.abs(ntx - corpseX) <= 4 and math.abs(nty - corpseY) <= 4)
			local overlapsTreasure = (treasureX ~= nil and math.abs(ntx - treasureX) <= 4 and math.abs(nty - treasureY) <= 4)
			if (not isAutoDeathNav) and (not overlapsCorpse) and (not overlapsTreasure) then
				local dx, dy, dist, wrapped = ResolveTargetVec(ntx, nty)
				if dist > 3.0 then
					local deg, rad = CVC.WorldDeltaToScreenAngle(dx, dy)
					local fade = Clamp((dist - 3.0) / 3.0, 0.25, 1.0)
					out[#out + 1] = { kind = "pin", deg = deg, rad = rad, dist = math.floor(dist + 0.5), fade = fade, wrapped = wrapped }
				end
			end
		end
	end

	-- 4. Single pass over engine waypoints for Corpse fallback (wtype=1, ghost/dead ONLY per BUG-289) and Party off-screen (wtype=2)
	local isPlayerDeadNow = false
	if IsPlayerDead then
		local okD, resD = pcall(IsPlayerDead)
		isPlayerDeadNow = (okD and resD == true)
	end
	if not isPlayerDeadNow then
		local ps = WindowData and WindowData.PlayerStatus
		local maxHp = (ps and tonumber(ps.MaxHealth)) or 0
		local curHp = (ps and tonumber(ps.CurrentHealth)) or 0
		if (ps and ps.IsDead == true) or (maxHp > 0 and curHp <= 0) then
			isPlayerDeadNow = true
		end
	end
	local allowEngineCorpseFallback = (S.compassCorpse and (not corpseFound) and isPlayerDeadNow)
	if (S.compassParty or allowEngineCorpseFallback) and UOGetWaypointInfo and WindowData and WindowData.WaypointList then
		local cnt = tonumber(WindowData.WaypointList.waypointCount) or 0
		local selfLow = GetSelfNameLower()
		local partyList = {}
		for wpId = 1, cnt do
			local wtype, _, wname, wfacet, wx, wy = UOGetWaypointInfo(wpId)
			local wt = tonumber(wtype)
			local nwx, nwy = tonumber(wx), tonumber(wy)
			if nwx and nwy and (nwx ~= 0 or nwy ~= 0) and (wfacet == nil or tonumber(wfacet) == pFacet) then
				local dx = nwx - px
				local dy = nwy - py
				local dist = math.sqrt(dx * dx + dy * dy)
				if wt == 1 and allowEngineCorpseFallback and (not corpseFound) and dist > 3.0 then
					local deg, rad = CVC.WorldDeltaToScreenAngle(dx, dy)
					local fade = Clamp((dist - 3.0) / 3.0, 0.25, 1.0)
					out[#out + 1] = { kind = "corpse", deg = deg, rad = rad, dist = math.floor(dist + 0.5), fade = fade }
					corpseFound = true
				elseif wt == 2 and S.compassParty and dist > 12.0 then
					local skipSelf = false
					if selfLow ~= "" and wname then
						local wn = string.lower(string.gsub(SafeWStringToString(wname), "\"", ""))
						wn = string.gsub(wn, "^%s*(.-)%s*$", "%1")
						wn = string.gsub(wn, "^lord%s+", "")
						wn = string.gsub(wn, "^lady%s+", "")
						if wn == selfLow then skipSelf = true end
					end
					if not skipSelf then
						partyList[#partyList + 1] = { dx = dx, dy = dy, dist = dist }
					end
				end
			end
		end

		if #partyList > 1 then
			table.sort(partyList, function(a, b) return a.dist < b.dist end)
		end
		local maxPt = math.min(3, #partyList)
		for i = 1, maxPt do
			local pt = partyList[i]
			local deg, rad = CVC.WorldDeltaToScreenAngle(pt.dx, pt.dy)
			local fade = Clamp((pt.dist - 12.0) / 4.0, 0.28, 1.0)
			out[#out + 1] = { kind = "party", deg = deg, rad = rad, dist = math.floor(pt.dist + 0.5), fade = fade }
		end
	end

	return out
end

function CVC.GetCompassCenterAndDiameter()
	local baseR = Clamp(tonumber(CVC.Settings.compassRadius) or 135, 90, 200)
	local zoomScale = 1.0
	local cx, cy = nil, nil
	-- BUG-576 (PB-10): Fix reference to Artemis.SelfHead (with SelfHeadTracker fallback)
	local SH = Artemis and (Artemis.SelfHead or Artemis.SelfHeadTracker)
	if SH and SH.IsValid and SH.IsValid() then
		if SH.GetAnchorUI then
			local okA, ax, ay = pcall(SH.GetAnchorUI, "center", 0, 0)
			if okA and tonumber(ax) and tonumber(ay) then
				cx, cy = tonumber(ax), tonumber(ay)
			end
		end
		if SH.GetCameraZoom then
			local okZ, z = pcall(SH.GetCameraZoom)
			if okZ and tonumber(z) and tonumber(z) > 2.0 then
				zoomScale = Clamp(16.0 / tonumber(z), 0.75, 1.25)
			end
		end
	end
	if not cx or not cy then
		local vw, vh = CVC.GetViewportSize()
		cx = math.floor(vw * 0.5 + 0.5)
		cy = math.floor(vh * 0.5 + 0.5)
	end
	-- Ring texture has ring at normalized r = 0.78, so full quad size = (radius / 0.78) * 2
	local radiusPx = math.floor(baseR * zoomScale + 0.5)
	local quadSize = math.floor((radiusPx / 0.78) * 2.0 + 0.5)
	return cx, cy, radiusPx, quadSize
end

function CVC.EvaluateCompassNow()
	if not CVC.Initialized then return end
	local wantWatch = (CVC.Settings.compassEnabled == true)
	CVC.SetCompassWatcherEnabled(wantWatch)

	CVC.CompassTargets = CVC.CollectCompassTargets()
	if #CVC.CompassTargets > 0 then
		if CVC.EnsureCompassWindow() then
			WindowSetShowing(CVC.COMPASS_HOST, true)
			CVC.SetCompassTickEnabled(true)
		end
	else
		if (not CVC.Settings.compassEnabled) or CVC.CompassAlpha <= 0.01 then
			CVC.HideCompassImmediate()
		else
			CVC.SetCompassTickEnabled(true)
		end
	end
end

function CVC.OnCompassSlowWatch()
	if not CVC.Initialized then return end
	if CVC.CompassTickActive then return end
	if not CVC.Settings.compassEnabled and CVC.CompassPreviewRem <= 0 then
		CVC.SetCompassWatcherEnabled(false)
		return
	end
	CVC.EvaluateCompassNow()
end

function CVC.OnCompassTick(timePassed)
	local dt = tonumber(timePassed) or 0.016
	if dt <= 0 or dt > 0.25 then dt = 0.016 end

	if CVC.CompassPreviewRem > 0 then
		CVC.CompassPreviewRem   = CVC.CompassPreviewRem - dt
		CVC.CompassPreviewClock = CVC.CompassPreviewClock + dt
		if CVC.CompassPreviewRem <= 0 then
			CVC.CompassPreviewRem = 0
			CVC.CompassTargets = CVC.CollectCompassTargets()
		else
			CVC.CompassTargets = CVC.CollectCompassTargets()
		end
	else
		CVC.CompassScanAccum = CVC.CompassScanAccum + dt
		if CVC.CompassScanAccum >= 0.25 then
			CVC.CompassScanAccum = 0.0
			CVC.CompassTargets = CVC.CollectCompassTargets()
		end
	end

	local targets = CVC.CompassTargets or {}
	local count = math.min(#targets, CVC.COMPASS_MAX_SLOTS)

	if count == 0 then
		CVC.CompassAlpha = CVC.CompassAlpha - dt * 4.5
		if CVC.CompassAlpha <= 0.01 then
			CVC.HideCompassImmediate()
		elseif DoesWindowNameExist(CVC.COMPASS_HOST) then
			WindowSetAlpha(CVC.COMPASS_RING_IMG, CVC.CompassAlpha)
			for i = 1, CVC.COMPASS_MAX_SLOTS do
				local arc = CVC.COMPASS_HOST .. "Arc" .. tostring(i)
				local lbl = CVC.COMPASS_HOST .. "Dist" .. tostring(i)
				if DoesWindowNameExist(arc) then WindowSetShowing(arc, false) end
				if DoesWindowNameExist(lbl) then WindowSetShowing(lbl, false) end
			end
		end
		return
	end

	if not CVC.EnsureCompassWindow() then
		CVC.SetCompassTickEnabled(false)
		return
	end

	local ringBaseAlpha = Clamp(tonumber(CVC.Settings.compassOpacity) or 0.24, 0.10, 0.85)
	CVC.CompassAlpha = CVC.CompassAlpha + (ringBaseAlpha - CVC.CompassAlpha) * math.min(1.0, dt * 8.0)

	local host = CVC.COMPASS_HOST
	local cx, cy, radiusPx, quadSize = CVC.GetCompassCenterAndDiameter()
	-- BUG-505: Extra margin so 4-5 digit left/right distance labels never clip against host edges
	local hostSize = quadSize + 140
	local halfHost = math.floor(hostSize * 0.5 + 0.5)
	local hostX    = math.floor(cx - halfHost + 0.5)
	local hostY    = math.floor(cy - halfHost + 0.5)

	CVC._CompassHostCache = CVC._CompassHostCache or {}
	local hc = CVC._CompassHostCache
	if hc.size ~= hostSize then
		hc.size = hostSize
		WindowSetDimensions(host, hostSize, hostSize)
	end
	if hc.x ~= hostX or hc.y ~= hostY then
		hc.x = hostX
		hc.y = hostY
		WindowClearAnchors(host)
		WindowAddAnchor(host, "topleft", "Root", "topleft", hostX, hostY)
	end
	if not hc.shown then
		hc.shown = true
		WindowSetShowing(host, true)
	end

	local ring = CVC.COMPASS_RING_IMG
	if hc.quadSize ~= quadSize then
		hc.quadSize = quadSize
		WindowSetDimensions(ring, quadSize, quadSize)
	end
	local ringAlphaQ = math.floor(CVC.CompassAlpha * 250 + 0.5)
	if hc.ringAlphaQ ~= ringAlphaQ then
		hc.ringAlphaQ = ringAlphaQ
		WindowSetAlpha(ring, CVC.CompassAlpha)
	end
	if not hc.ringShown then
		hc.ringShown = true
		WindowSetShowing(ring, true)
	end

	local showDist = (CVC.Settings.compassShowDist ~= false)
	CVC._CompassUsedAngles = CVC._CompassUsedAngles or {}
	local usedAngles = CVC._CompassUsedAngles
	for k = #usedAngles, 1, -1 do
		usedAngles[k] = nil
	end
	local arcAlphaCap = Clamp(ringBaseAlpha * 2.4 + 0.25, 0.42, 0.96)
	CVC._CompassSlotCache = CVC._CompassSlotCache or {}

	for i = 1, CVC.COMPASS_MAX_SLOTS do
		local arc = host .. "Arc" .. tostring(i)
		local lbl = host .. "Dist" .. tostring(i)
		local tgt = targets[i]
		local sc  = CVC._CompassSlotCache[i]
		if not sc then
			sc = {}
			CVC._CompassSlotCache[i] = sc
		end
		if tgt then
			local col = CVC.COMPASS_COLORS[tgt.kind] or CVC.COMPASS_COLORS.treasure
			-- Smooth shortest-path angular interpolation
			local prevDeg = CVC.CompassSlotAngles[i]
			local curDeg = tgt.deg
			if prevDeg ~= nil and CVC.CompassPreviewRem <= 0 then
				local diff = ((curDeg - prevDeg + 540.0) % 360.0) - 180.0
				curDeg = (prevDeg + diff * math.min(1.0, dt * 14.0)) % 360.0
			end
			CVC.CompassSlotAngles[i] = curDeg

			if sc.quadSize ~= quadSize then
				sc.quadSize = quadSize
				WindowSetDimensions(arc, quadSize, quadSize)
			end
			local degQ = math.floor(curDeg * 10 + 0.5)
			if sc.degQ ~= degQ then
				sc.degQ = degQ
				if DynamicImageSetRotation then
					pcall(DynamicImageSetRotation, arc, curDeg)
				end
			end
			if sc.kind ~= tgt.kind then
				sc.kind = tgt.kind
				WindowSetTintColor(arc, col.r, col.g, col.b)
			end
			local arcAlpha = Clamp(arcAlphaCap * (tgt.fade or 1.0), 0.12, 0.96)
			local arcAlphaQ = math.floor(arcAlpha * 250 + 0.5)
			if sc.arcAlphaQ ~= arcAlphaQ then
				sc.arcAlphaQ = arcAlphaQ
				WindowSetAlpha(arc, arcAlpha)
			end
			if not sc.arcShown then
				sc.arcShown = true
				WindowSetShowing(arc, true)
			end

			if showDist and DoesWindowNameExist(lbl) then
				-- Avoid overlapping labels when 2 targets share a very close bearing
				local dispDeg = curDeg
				for u = 1, #usedAngles do
					local dAng = math.abs(((dispDeg - usedAngles[u] + 540.0) % 360.0) - 180.0)
					if dAng < 14.0 then
						dispDeg = (dispDeg + 15.0) % 360.0
					end
				end
				usedAngles[#usedAngles + 1] = dispDeg

				-- BUG-505: Bearing & digit-count aware elliptical clearance so left/right labels never overlap arc/arrow
				local distVal    = tgt.dist or 0
				local wrappedFlg = (tgt.wrapped == true)
				if sc.distVal ~= distVal or sc.wrapped ~= wrappedFlg then
					sc.distVal = distVal
					sc.wrapped = wrappedFlg
					local distNumStr = tostring(distVal)
					sc.distStr = wrappedFlg and (distNumStr .. "m⇔") or (distNumStr .. "m")
					sc.visChars = #distNumStr + (wrappedFlg and 3 or 1)
					LabelSetText(lbl, W(sc.distStr))
				end
				local dispRad    = math.rad(dispDeg - 90.0)
				local ux         = math.cos(dispRad)
				local uy         = math.sin(dispRad)
				local estHalfW   = math.min(36, math.max(14, (sc.visChars or 2) * 4.8 + 2))
				local estHalfH   = 9
				local effR     = (radiusPx + 18) + math.abs(ux) * estHalfW + math.abs(uy) * estHalfH
				local lx       = math.floor(ux * effR + 0.5)
				local ly       = math.floor(uy * effR + 0.5)
				if sc.lx ~= lx or sc.ly ~= ly then
					sc.lx = lx
					sc.ly = ly
					WindowClearAnchors(lbl)
					WindowAddAnchor(lbl, "center", host, "center", lx, ly)
				end
				if sc.lblKind ~= tgt.kind then
					sc.lblKind = tgt.kind
					LabelSetTextColor(lbl, col.r, col.g, col.b)
				end
				local lblAlpha = Clamp(arcAlphaCap * (tgt.fade or 1.0), 0.25, 0.95)
				local lblAlphaQ = math.floor(lblAlpha * 250 + 0.5)
				if sc.lblAlphaQ ~= lblAlphaQ then
					sc.lblAlphaQ = lblAlphaQ
					WindowSetAlpha(lbl, lblAlpha)
				end
				if not sc.lblShown then
					sc.lblShown = true
					WindowSetShowing(lbl, true)
				end
			elseif DoesWindowNameExist(lbl) then
				if sc.lblShown ~= false then
					sc.lblShown = false
					WindowSetShowing(lbl, false)
				end
			end
		else
			CVC.CompassSlotAngles[i] = nil
			if sc.arcShown ~= false then
				sc.arcShown = false
				if DoesWindowNameExist(arc) then WindowSetShowing(arc, false) end
			end
			if sc.lblShown ~= false then
				sc.lblShown = false
				if DoesWindowNameExist(lbl) then WindowSetShowing(lbl, false) end
			end
		end
	end
end

function CVC.PreviewCompass(durationSec)
	CVC.CompassPreviewRem   = tonumber(durationSec) or 4.0
	CVC.CompassPreviewClock = 0.0
	CVC.CompassScanAccum    = 0.0
	CVC.EvaluateCompassNow()
end

----------------------------------------------------------------
-- 7. Event Callbacks & Lifecycle
----------------------------------------------------------------
function CVC.OnStatusOrBuffEvent()
	if not CVC.Initialized then return end
	CVC.EvaluateNow()
end

function CVC.OnCompassEvent()
	if not CVC.Initialized then return end
	if CVC.Settings.compassEnabled or CVC.CompassPreviewRem > 0 then
		CVC.EvaluateCompassNow()
	end
end

function CVC.OnResolutionChanged()
	if not CVC.Initialized then return end
	CVC.SyncVignetteLayout()
end

function CVC.EnsureEventWindow()
	local win = CVC.EVENT_WIN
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

function CVC.BindEvents()
	if CVC.EventsBound then return end
	-- BUG-481: Use dedicated hidden listener window + real WindowData.*.Event constants
	if WindowRegisterEventHandler and WindowData and CVC.EnsureEventWindow() then
		local win = CVC.EVENT_WIN
		local function bindWinEv(evId, cbName)
			if evId then
				pcall(WindowRegisterEventHandler, win, evId, cbName)
			end
		end
		bindWinEv(WindowData.PlayerStatus and WindowData.PlayerStatus.Event, "ArtemisCVC.OnStatusOrBuffEvent")
		bindWinEv(WindowData.BuffDebuff and WindowData.BuffDebuff.Event, "ArtemisCVC.OnStatusOrBuffEvent")
		bindWinEv(WindowData.HealthBarColor and WindowData.HealthBarColor.Event, "ArtemisCVC.OnStatusOrBuffEvent")
		bindWinEv(WindowData.PlayerLocation and WindowData.PlayerLocation.Event, "ArtemisCVC.OnCompassEvent")
		bindWinEv(WindowData.WaypointList and WindowData.WaypointList.Event, "ArtemisCVC.OnCompassEvent")
		bindWinEv(WindowData.PartyMember and WindowData.PartyMember.Event, "ArtemisCVC.OnCompassEvent")
	end
	if RegisterEventHandler and SystemData and SystemData.Events and SystemData.Events.RESOLUTION_CHANGE then
		pcall(RegisterEventHandler, SystemData.Events.RESOLUTION_CHANGE, "ArtemisCVC.OnResolutionChanged")
	end
	-- BUG-493: Subscribe directly to BuffDebuff listener so client timer expiry (Tick1s)
	-- and HandleBuffRemoved reflect into the vignette immediately at 0ms.
	if BuffDebuff and BuffDebuff.RegisterListener then
		BuffDebuff.RegisterListener("CombatVignette_BuffSync", function()
			if CVC.Initialized then
				CVC.EvaluateNow()
			end
		end)
	end
	CVC.EventsBound = true
end

function CVC.UnbindEvents()
	if not CVC.EventsBound then return end
	if BuffDebuff and BuffDebuff.UnregisterListener then
		BuffDebuff.UnregisterListener("CombatVignette_BuffSync")
	end
	local win = CVC.EVENT_WIN
	if WindowUnregisterEventHandler and WindowData and DoesWindowNameExist and DoesWindowNameExist(win) then
		local function unbindWinEv(evId)
			if evId then
				pcall(WindowUnregisterEventHandler, win, evId)
			end
		end
		unbindWinEv(WindowData.PlayerStatus and WindowData.PlayerStatus.Event)
		unbindWinEv(WindowData.BuffDebuff and WindowData.BuffDebuff.Event)
		unbindWinEv(WindowData.HealthBarColor and WindowData.HealthBarColor.Event)
		unbindWinEv(WindowData.PlayerLocation and WindowData.PlayerLocation.Event)
		unbindWinEv(WindowData.WaypointList and WindowData.WaypointList.Event)
		unbindWinEv(WindowData.PartyMember and WindowData.PartyMember.Event)
	end
	if UnregisterEventHandler and SystemData and SystemData.Events and SystemData.Events.RESOLUTION_CHANGE then
		pcall(UnregisterEventHandler, SystemData.Events.RESOLUTION_CHANGE, "ArtemisCVC.OnResolutionChanged")
	end
	CVC.EventsBound = false
end

function CVC.Initialize()
	if CVC.Initialized then return end
	if RegisterWindowData and WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.Type
		and not (Artemis and Artemis.DataStore and Artemis.DataStore.PlayerStatusRegistered)
	then
		pcall(RegisterWindowData, WindowData.PlayerStatus.Type, 0)
	end
	CVC.LoadSettings()
	CVC.BindEvents()
	CVC.Initialized = true
	CVC.EvaluateNow()
	CVC.EvaluateCompassNow()
end

function CVC.Shutdown()
	CVC.Initialized         = false
	CVC.PreviewState        = nil
	CVC.PreviewRemain       = 0
	CVC.CompassPreviewRem   = 0
	CVC.RecheckAccum        = 0.0
	CVC.UnbindEvents()
	CVC.SetTickEnabled(false)
	CVC.SetCompassTickEnabled(false)
	CVC.SetCompassWatcherEnabled(false)
	if DoesWindowNameExist and DoesWindowNameExist(CVC.EVENT_WIN) then
		DestroyWindow(CVC.EVENT_WIN)
	end
	if DoesWindowNameExist and DoesWindowNameExist(CVC.VIGNETTE_HOST) then
		DestroyWindow(CVC.VIGNETTE_HOST)
	end
	if DoesWindowNameExist and DoesWindowNameExist(CVC.COMPASS_HOST) then
		DestroyWindow(CVC.COMPASS_HOST)
	end
	CVC.CurrentTex       = nil
	CVC.DisplayState     = nil
	CVC.CurrentAlpha     = 0.0
	CVC.CompassPoolReady = false
	CVC.CompassAlpha     = 0.0
	CVC.CompassTargets   = {}
end
