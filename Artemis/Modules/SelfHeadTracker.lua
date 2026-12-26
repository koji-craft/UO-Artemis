----------------------------------------------------------------
-- Artemis Self Head Height Tracker (zoom-linked, High-Water-Mark immune)
-- File: Modules/SelfHeadTracker.lua
--
-- Physics (measured from ZoomProbeRecorder CSVs & screenshots, 2026-12-01):
--   1. UOSA AttachWindowToWorldObject(playerId, probeWin) places probeWin's
--      bottom at:  pBottom = cy - H3d - 10 * ProbeScale
--      where H3d = k_pose * L * (scrH / CameraZoom)  (proven linear in 1/zoom
--      to <0.5% over 2.5x zoom on artemis_zoomrec_b.csv).
--   2. UOSA's 3D bounding-box High-Water Mark latches L up (+30..+140%) during
--      riding / casting / combat and drops back in 1 frame (both directions).
--   3. The character's visual hat top above viewport center cy scales purely as:
--        hatAboveCy = k_hat(mountProfile) * (scrH / CameraZoom)
--      Placing the overhead stack at a fixed offset below raw Hu caused huge
--      zoom drift (gap grew from 8px -> 25px -> 72px when zooming in) because
--      raw Hu moves ~2x faster than the hat while BASE_SCREEN_Y=44 was fixed.
--
-- Model:
--   Track the pure screen zoom scale  S = scrH / CameraZoom  (zoom in [9, 26]):
--     - Zoom frame  -> S = sAnchor * (h3d / h3dAnchor)  (exact telescoping,
--                      zero cumulative rounding drift; clamped to [9, 26])
--     - Latch frame -> S unchanged; re-anchor (h3dAnchor = h3d, sAnchor = S)
--     - Mount / Recall / Death -> S unchanged (camera zoom does not change!);
--       only k_hat switches cleanly to the new mount profile.
--     - /reloadui persistence -> saves Artemis_SelfHead_Zoom (debounced & on
--       shutdown) so /reloadui while latched starts at the exact right height.
--     - Floor self-calibration -> if h3d settles for 0.5s with
--       h3d / S < 0.90 * k_probe_unlatched (impossible unless S was initialized
--       too high from a latched first-ever launch), correct S downward once.
--   Output:
--     barBottomY = cy - (k_hat * S + CLEARANCE_PX) - BaseOffsetY * hostScale
--     -> Visual gap between hat top and HP bar bottom is CONSTANT (CLEARANCE_PX)
--        at EVERY zoom level from max zoom-out (26) to max zoom-in (9).
--
-- Zero allocation per frame (preallocated arrays, cached window names).
----------------------------------------------------------------

Artemis = Artemis or {}
SelfHead = SelfHead or {}
local SH = SelfHead
Artemis.SelfHead   = SH
Artemis.SelfAnchor = SH    -- Unified template alias for self-anchored UI (OverheadText / DamageWindow / FieldEffect)

SH.ENABLED           = true
SH.AUTO_DIAG_ENABLED = false   -- Production default OFF; call /script SelfHead.Status() anytime for diagnostics
SH.PROBE_WIN         = "ArtemisSelfHeadProbe"
SH.TASK_NAME         = "SelfHeadTick"
SH.ZOOM_SAVE_KEY     = "Artemis_SelfHead_ZoomV3"

SH.ZOOM_MIN          = 9.0
SH.ZOOM_MAX          = 26.0
SH.ZOOM_DEF          = 16.0
SH.CLEARANCE_PX      = 12.0    -- Constant visual gap (px) above hat top when BaseOffsetY == 0
SH.KFOOT             = 0.35355339 -- 1 / (2 * sqrt(2)): footY = cy + KFOOT * S (exact isometric 1-tile half)

-- Empirical visual hat-top height constants: hatAboveCy = k_hat * (scrH / zoom)
-- Two-point calibrated directly from Max Zoom-In (zoom=9.0, S=119.1, hat=98.0px -> 0.823)
-- and Max Zoom-Out (zoom=26.0, S=41.2, hat=33.0px -> 0.800) screenshots (2026-12-02 00:18):
SH.KHAT_UNMOUNTED    = 0.480
SH.KHAT_LOW_MOUNT    = 0.650   -- Beetle / Swamp Dragon / Boura
SH.KHAT_MED_MOUNT    = 0.740   -- Hiryu / Reptalon
SH.KHAT_TALL_MOUNT   = 0.820   -- Horse / Unicorn / Nightmare / Ostard / Cu Sidhe

-- Empirical unlatched 3D probe height constants: h3d_unlatched = k_probe * (scrH / zoom)
-- Measured: unmounted z=26 -> h3d=27 -> 0.655; mounted z=18.8 (uni_h=61) -> h3d=44 -> 0.772
SH.KPROBE_UNMOUNTED  = 0.655
SH.KPROBE_LOW_MOUNT  = 0.700
SH.KPROBE_MED_MOUNT  = 0.740
SH.KPROBE_TALL_MOUNT = 0.770

-- Waveform classifier thresholds (measured: fast zoom <= 2.65/s & |lnr| <= 0.022; latch >= 6.9/s & |lnr| >= 0.069)
SH.ZOOM_RATE_MAX     = 3.5     -- max |ln ratio| per second for real zoom
SH.ZOOM_STEP_MAX     = 0.08    -- hard ceiling on single-frame |ln ratio| without aux sensor
SH.AUX_ZOOM_TOL      = 0.004   -- aux ratio deviation that counts as zoom (latch frames measured 0.0000)
SH.AUX_MIN_AGREE     = 3       -- pairs agreeing with the median within 1%
SH.AUX_MAX           = 6
SH.AUX_MIN_DX        = 60.0
SH.AUX_REFRESH_SEC   = 0.50
SH.SETTLE_SEC        = 0.50
SH.TRANSITION_SEC    = 0.20    -- ignore h3d jumps briefly across mount/teleport/death transitions
SH.UNPROJ_GRACE_SEC  = 0.30
SH.SAVE_DEBOUNCE_SEC = 0.60

-- State
SH.Valid             = false
SH.Zoom              = SH.ZOOM_DEF
SH.S                 = 0       -- scrH / Zoom (pure screen scale, px per world unit)
SH.H3dAnchor         = 0       -- h3d at last non-zoom anchor point
SH.SAnchor           = 0       -- S at last non-zoom anchor point
SH.LastH3d           = nil
SH.LastHl            = nil
SH.StableTime        = 0
SH.TransitionTimer   = 0
SH.ZoomConfirmed     = false
SH.SaveDirty         = false
SH.SaveTimer         = 0
SH.AutoDiagTime      = 0
SH.AutoDiagDone      = false
SH.UnprojTime        = 0
SH.AttachedId        = 0
SH.ProbeScale        = 1.0
SH.CenterX, SH.CenterY, SH.ScrH = 0, 0, 1080
SH.CurrentKHat       = SH.KHAT_UNMOUNTED
SH.CurrentKProbe     = SH.KPROBE_UNMOUNTED
SH.CurrentMountKey   = "unmounted"
SH.LastPx, SH.LastPy, SH.LastPz, SH.LastPf = nil, nil, nil, nil
SH.LastDead          = nil
SH.LastClass         = ""
SH.Stats             = { zoom = 0, latch = 0, trans = 0, rebase = 0 }
SH.WindowAnchorCache = {}      -- [winName] = { x, y, rs, pt } for reusable AnchorWindow() template API

-- Aux sensor (preallocated)
SH.AuxId, SH.AuxWin, SH.AuxPrevX, SH.AuxCurX, SH.AuxRatios = {}, {}, {}, {}, {}
SH.AuxCount          = 0
SH.AuxRefreshAccum   = 99
for i = 1, SH.AUX_MAX do
	SH.AuxId[i] = 0
end
for i = 1, (SH.AUX_MAX * (SH.AUX_MAX - 1)) / 2 do
	SH.AuxRatios[i] = 0
end

local mathabs, mathlog, mathfloor = math.abs, math.log, math.floor

local function Clamp(v, lo, hi)
	if v < lo then return lo end
	if v > hi then return hi end
	return v
end

local function GetPid()
	return (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
end

-- Uses FieldEffectManager.GetMountProfile() when available (registers slot 25 and distinguishes mount heights)
local function ResolvePoseConstants()
	local FE = Artemis.FieldEffect
	if FE and FE.GetMountProfile then
		local ok, mounted, profileKey, _, calibConst = pcall(FE.GetMountProfile)
		if ok then
			if not mounted then
				return SH.KHAT_UNMOUNTED, SH.KPROBE_UNMOUNTED, "unmounted"
			end
			local k = tonumber(calibConst) or 1.20944
			if k <= 0.90 then
				return SH.KHAT_LOW_MOUNT, SH.KPROBE_LOW_MOUNT, tostring(profileKey or "low_mount")
			elseif k <= 1.05 then
				return SH.KHAT_MED_MOUNT, SH.KPROBE_MED_MOUNT, tostring(profileKey or "med_mount")
			else
				return SH.KHAT_TALL_MOUNT, SH.KPROBE_TALL_MOUNT, tostring(profileKey or "tall_mount")
			end
		end
	end
	if WindowData and WindowData.PlayerEquipmentSlot then
		local ridingSlot = (EquipmentData and EquipmentData.EQPOS_RIDING) or 25
		local slotData   = WindowData.PlayerEquipmentSlot[ridingSlot]
		if slotData and (tonumber(slotData.objectId) or 0) > 0 then
			return SH.KHAT_TALL_MOUNT, SH.KPROBE_TALL_MOUNT, "mounted"
		end
	end
	return SH.KHAT_UNMOUNTED, SH.KPROBE_UNMOUNTED, "unmounted"
end

local function GetViewportCenter()
	local FE = Artemis.FieldEffect
	if FE and FE.GetActiveViewportCenterPhys then
		local ok, cx, cy, _, _, _, _, scrH = pcall(FE.GetActiveViewportCenterPhys)
		if ok and cx and cy then
			return cx, cy, scrH or 1080
		end
	end
	local sw = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 1920
	local sh = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 1080
	return sw * 0.5, sh * 0.5, sh
end

local function EnsureProbe(pid)
	local win = SH.PROBE_WIN
	if not DoesWindowNameExist(win) then
		pcall(CreateWindowFromTemplate, win, "ArtemisFieldOverlayHostTemplate", "Root")
		if not DoesWindowNameExist(win) then
			return false
		end
		WindowSetDimensions(win, 2, 2)
		WindowSetAlpha(win, 0.0)
		if WindowSetHandleInput then pcall(WindowSetHandleInput, win, false) end
		WindowSetShowing(win, true)
		SH.AttachedId = 0
	end
	if SH.AttachedId ~= pid then
		if SH.AttachedId ~= 0 and DetachWindowFromWorldObject then
			pcall(DetachWindowFromWorldObject, SH.AttachedId, win)
		end
		WindowSetShowing(win, true)
		pcall(AttachWindowToWorldObject, pid, win)
		SH.AttachedId = pid
	end
	return true
end

-- Returns window bottom-center (physical px) or nil when not projected
local function WinBottomCenter(win)
	if not win or not DoesWindowNameExist(win) or not WindowGetShowing(win) then
		return nil, nil, nil
	end
	local x, y = WindowGetScreenPosition(win)
	x = tonumber(x) or 0
	y = tonumber(y) or 0
	if x <= 0.5 and y <= 0.5 then
		return nil, nil, nil
	end
	local w, h = WindowGetDimensions(win)
	local sc = (WindowGetScale and tonumber(WindowGetScale(win))) or 1.0
	return x + (tonumber(w) or 0) * 0.5 * sc, y + (tonumber(h) or 0) * sc, sc
end

----------------------------------------------------------------
-- Aux sensor: pairwise horizontal distance ratios of other mobiles
----------------------------------------------------------------
local function ClearAuxSlot(i)
	SH.AuxId[i]    = 0
	SH.AuxWin[i]   = nil
	SH.AuxPrevX[i] = nil
	SH.AuxCurX[i]  = nil
end

local function TryAddAux(id, pid)
	if id == pid then return false end
	for i = 1, SH.AUX_MAX do
		if SH.AuxId[i] == id then return false end
	end
	local win = "OverheadTextWindow_" .. tostring(id)
	if not WinBottomCenter(win) then return false end
	for i = 1, SH.AUX_MAX do
		if SH.AuxId[i] == 0 then
			SH.AuxId[i]    = id
			SH.AuxWin[i]   = win
			SH.AuxPrevX[i] = nil
			SH.AuxCurX[i]  = nil
			return true
		end
	end
	return false
end

-- 2Hz only (string building allowed here, never in the per-frame path)
local function RefreshAuxCandidates(pid)
	local OT = OverheadText
	local n = 0
	for i = 1, SH.AUX_MAX do
		local id = SH.AuxId[i]
		local keep = false
		if id ~= 0 and OT and ((OT.MobileNameSlot and OT.MobileNameSlot[id]) or (OT.MobileBarSlot and OT.MobileBarSlot[id])) then
			if WinBottomCenter(SH.AuxWin[i]) then
				keep = true
			end
		end
		if keep then
			n = n + 1
		else
			ClearAuxSlot(i)
		end
	end
	if OT and n < SH.AUX_MAX then
		if OT.MobileNameSlot then
			for id in pairs(OT.MobileNameSlot) do
				if n >= SH.AUX_MAX then break end
				if TryAddAux(id, pid) then n = n + 1 end
			end
		end
		if OT.MobileBarSlot and n < SH.AUX_MAX then
			for id in pairs(OT.MobileBarSlot) do
				if n >= SH.AUX_MAX then break end
				if TryAddAux(id, pid) then n = n + 1 end
			end
		end
	end
	SH.AuxCount = n
end

-- Returns median ratio and number of agreeing pairs (0, 0 when unavailable)
local function SampleAux()
	for i = 1, SH.AUX_MAX do
		SH.AuxPrevX[i] = SH.AuxCurX[i]
		local win = SH.AuxWin[i]
		if SH.AuxId[i] ~= 0 and win then
			local cx = WinBottomCenter(win)
			SH.AuxCurX[i] = cx
		else
			SH.AuxCurX[i] = nil
		end
	end
	local k = 0
	local ratios = SH.AuxRatios
	for i = 1, SH.AUX_MAX - 1 do
		local pi, ci = SH.AuxPrevX[i], SH.AuxCurX[i]
		if pi and ci then
			for j = i + 1, SH.AUX_MAX do
				local pj, cj = SH.AuxPrevX[j], SH.AuxCurX[j]
				if pj and cj then
					local pdx = pi - pj
					if pdx >= SH.AUX_MIN_DX or pdx <= -SH.AUX_MIN_DX then
						k = k + 1
						local r = (ci - cj) / pdx
						local m = k - 1
						while m >= 1 and ratios[m] > r do
							ratios[m + 1] = ratios[m]
							m = m - 1
						end
						ratios[m + 1] = r
					end
				end
			end
		end
	end
	if k == 0 then
		return 0, 0
	end
	local med
	if k % 2 == 1 then
		med = ratios[(k + 1) / 2]
	else
		med = (ratios[k / 2] + ratios[k / 2 + 1]) * 0.5
	end
	local agree = 0
	for i = 1, k do
		local d = ratios[i] - med
		if d < 0 then d = -d end
		if d <= 0.01 then agree = agree + 1 end
	end
	return med, agree
end

----------------------------------------------------------------
-- Persistence & Transition Tracking
----------------------------------------------------------------
local function LoadSavedZoom()
	if Interface and Interface.LoadNumber then
		local v = tonumber(Interface.LoadNumber(SH.ZOOM_SAVE_KEY, 0))
		if v and v >= SH.ZOOM_MIN and v <= SH.ZOOM_MAX then
			return v
		end
	end
	return nil
end

local function SaveZoomNow()
	if not SH.Valid or not SH.ZoomConfirmed then return end
	if Interface and Interface.SaveNumber then
		local z = Clamp(SH.Zoom, SH.ZOOM_MIN, SH.ZOOM_MAX)
		pcall(Interface.SaveNumber, SH.ZOOM_SAVE_KEY, mathfloor(z * 100 + 0.5) / 100.0)
	end
	SH.SaveDirty = false
	SH.SaveTimer = 0
end

local function MarkTransition()
	SH.TransitionTimer = SH.TRANSITION_SEC
	SH.StableTime      = 0
end

local function Reanchor(h3d, tag)
	SH.H3dAnchor = h3d
	SH.SAnchor   = SH.S
	if tag then
		SH.LastClass = tag
		SH.Stats[tag] = (SH.Stats[tag] or 0) + 1
	end
end

local function DetectTransitions(mountKey)
	local pl = WindowData and WindowData.PlayerLocation
	local px = (pl and tonumber(pl.x)) or 0
	local py = (pl and tonumber(pl.y)) or 0
	local pz = (pl and tonumber(pl.z)) or 0
	local pf = (pl and tonumber(pl.facet)) or 0
	if SH.LastPx ~= nil then
		local dx = mathabs(px - SH.LastPx)
		local dy = mathabs(py - SH.LastPy)
		if pf ~= SH.LastPf or dx >= 6 or dy >= 6 then
			MarkTransition()
		end
	end
	SH.LastPx, SH.LastPy, SH.LastPz, SH.LastPf = px, py, pz, pf

	if SH.Valid and mountKey ~= SH.CurrentMountKey then
		MarkTransition()
	end

	local dead = (IsPlayerDead and IsPlayerDead()) and true or false
	if SH.LastDead ~= nil and SH.LastDead ~= dead then
		MarkTransition()
	end
	SH.LastDead = dead
end

----------------------------------------------------------------
-- Per-frame Tick
----------------------------------------------------------------
function SH.Tick(dt, totalTime)
	if not SH.ENABLED then return end
	dt = tonumber(dt) or 0
	if dt <= 0 then return end
	local pid = GetPid()
	if pid <= 0 or (IsMobile and not IsMobile(pid)) then
		SH.UnprojTime = SH.UnprojTime + dt
		if SH.UnprojTime >= SH.UNPROJ_GRACE_SEC then
			if SH.Valid then
				SH.Valid = false
				if OverheadText and OverheadText.OnSelfHeadInvalidated then
					pcall(OverheadText.OnSelfHeadInvalidated)
				end
			end
			MarkTransition()
		end
		return
	end
	if not EnsureProbe(pid) then return end

	local cx, cy, scrH = GetViewportCenter()
	scrH = (scrH and scrH >= 480) and scrH or 1080
	local pX, pBottom, pS = WinBottomCenter(SH.PROBE_WIN)
	if not pX then
		SH.UnprojTime = SH.UnprojTime + dt
		if SH.UnprojTime >= SH.UNPROJ_GRACE_SEC then
			if SH.Valid then
				SH.Valid = false
				if OverheadText and OverheadText.OnSelfHeadInvalidated then
					pcall(OverheadText.OnSelfHeadInvalidated)
				end
			end
			MarkTransition()
		end
		return
	end
	if SH.UnprojTime >= SH.UNPROJ_GRACE_SEC then
		MarkTransition()
	end
	SH.UnprojTime = 0
	SH.ProbeScale = pS or 1.0

	-- Handle resolution / scrH change cleanly without corrupting Zoom
	if SH.Valid and SH.ScrH > 0 and mathabs(scrH - SH.ScrH) >= 1.0 then
		SH.S = scrH / SH.Zoom
		MarkTransition()
	end
	SH.CenterX, SH.CenterY, SH.ScrH = cx, cy, scrH

	local hl  = cy - pBottom
	local h3d = hl - 10.0 * SH.ProbeScale
	if h3d < 8.0 then
		h3d = 8.0
	end

	local kHat, kProbe, mountKey = ResolvePoseConstants()
	DetectTransitions(mountKey)
	SH.CurrentKHat     = kHat
	SH.CurrentKProbe   = kProbe
	SH.CurrentMountKey = mountKey

	-- Aux sensor
	SH.AuxRefreshAccum = SH.AuxRefreshAccum + dt
	if SH.AuxRefreshAccum >= SH.AUX_REFRESH_SEC then
		SH.AuxRefreshAccum = 0
		RefreshAuxCandidates(pid)
	end

	if not SH.Valid or not SH.LastH3d or SH.S <= 0 then
		local savedZ = LoadSavedZoom()
		if savedZ then
			SH.Zoom          = savedZ
			SH.ZoomConfirmed = true
		else
			SH.Zoom          = Clamp(kProbe * scrH / h3d, SH.ZOOM_MIN, SH.ZOOM_MAX)
			SH.ZoomConfirmed = false
		end
		SH.S = scrH / SH.Zoom
		Reanchor(h3d, "trans")
		SH.Valid           = true
		SH.LastH3d         = h3d
		SH.LastHl          = hl
		SH.StableTime      = 0
		SH.TransitionTimer = 0
	else
		local dh = h3d - SH.LastH3d
		if SH.TransitionTimer > 0 then
			-- Across mount / teleport / death: camera zoom does NOT change, just re-anchor h3d
			SH.TransitionTimer = SH.TransitionTimer - dt
			Reanchor(h3d, nil)
			if SH.TransitionTimer <= 0 then
				SH.TransitionTimer = 0
				SH.Stats.trans = (SH.Stats.trans or 0) + 1
				SH.LastClass = "trans"
			end
			SH.StableTime = 0
		elseif dh ~= 0 then
			-- BUG-573: Only sample auxiliary mobile overhead windows when h3d actually changed
			local sAux, nAgree = SampleAux()
			SH.StableTime = 0
			local isZoom
			if nAgree >= SH.AUX_MIN_AGREE and sAux > 0 then
				isZoom = (mathabs(sAux - 1.0) > SH.AUX_ZOOM_TOL)
			else
				local dtEff = (dt < 0.033) and dt or 0.033
				local r     = (SH.LastH3d > 0) and (h3d / SH.LastH3d) or 1.0
				local lnr   = (r > 0) and mathabs(mathlog(r)) or 1.0
				isZoom = (mathabs(dh) <= 1.0 and lnr <= SH.ZOOM_STEP_MAX)
					or (lnr <= SH.ZOOM_RATE_MAX * dtEff and lnr <= SH.ZOOM_STEP_MAX)
			end
			if isZoom then
				local newS = SH.SAnchor * (h3d / math.max(8.0, SH.H3dAnchor))
				local sMin = scrH / SH.ZOOM_MAX
				local sMax = scrH / SH.ZOOM_MIN
				if newS < sMin then
					newS = sMin
					SH.S = newS
					SH.Zoom = SH.ZOOM_MAX
					SH.ZoomConfirmed = true
					Reanchor(h3d, nil)
				elseif newS > sMax then
					newS = sMax
					SH.S = newS
					SH.Zoom = SH.ZOOM_MIN
					SH.ZoomConfirmed = true
					Reanchor(h3d, nil)
				else
					SH.S    = newS
					SH.Zoom = scrH / newS
				end
				SH.LastClass  = "zoom"
				SH.Stats.zoom = (SH.Stats.zoom or 0) + 1
				SH.SaveDirty  = true
				SH.SaveTimer  = 0
			else
				-- High-Water Mark latch/unlatch step: camera zoom unchanged -> re-anchor h3d!
				Reanchor(h3d, "latch")
			end
		else
			SH.StableTime = SH.StableTime + dt
		end

		-- Physical floor check: unlatched h3d/S cannot be much below kProbe.
		-- If h3d settles below 0.90*kProbe*S, our S was overestimated (e.g. startup while latched)
		-- -> tighten S downward and lock in the true zoom!
		if SH.TransitionTimer <= 0 and SH.StableTime >= SH.SETTLE_SEC then
			local ratioK = h3d / math.max(1.0, SH.S)
			if ratioK < (kProbe * 0.90) then
				local nextZ = Clamp(kProbe * scrH / h3d, SH.ZOOM_MIN, SH.ZOOM_MAX)
				if mathabs(nextZ - SH.Zoom) >= 0.3 then
					SH.Zoom          = nextZ
					SH.S             = scrH / nextZ
					SH.ZoomConfirmed = true
					Reanchor(h3d, "rebase")
					SH.SaveDirty     = true
					SH.SaveTimer     = 0
				end
			end
		end

		if SH.SaveDirty then
			SH.SaveTimer = SH.SaveTimer + dt
			if SH.SaveTimer >= SH.SAVE_DEBOUNCE_SEC then
				SaveZoomNow()
			end
		end

		SH.LastH3d = h3d
		SH.LastHl  = hl
	end

	if OverheadText and OverheadText.PositionSelfStack then
		-- BUG-573: Skip redundant per-frame PositionSelfStack C++ calls when self anchor geometry is unchanged
		SH._PosStackAccum = (SH._PosStackAccum or 0) + dt
		local geomChanged = (SH._LastPosCX ~= SH.CenterX)
			or (SH._LastPosCY ~= SH.CenterY)
			or (SH._LastPosS ~= SH.S)
			or (SH._LastPosKHat ~= SH.CurrentKHat)
			or (SH._LastPosValid ~= SH.Valid)
			or (OverheadText._SelfStackDirty == true)
		if geomChanged or SH._PosStackAccum >= 0.15 then
			SH._PosStackAccum = 0
			SH._LastPosCX     = SH.CenterX
			SH._LastPosCY     = SH.CenterY
			SH._LastPosS      = SH.S
			SH._LastPosKHat   = SH.CurrentKHat
			SH._LastPosValid  = SH.Valid
			OverheadText._SelfStackDirty = false
			OverheadText.PositionSelfStack()
		end
	end

	-- Optional one-shot diagnostic file dump (disabled in production unless AUTO_DIAG_ENABLED == true)
	if SH.AUTO_DIAG_ENABLED and not SH.AutoDiagDone and SH.Valid then
		SH.AutoDiagTime = SH.AutoDiagTime + dt
		if SH.AutoDiagTime >= 1.5 then
			SH.AutoDiagDone = true
			SH.DumpDiagToFile()
		end
	end
end

----------------------------------------------------------------
-- Public Template API (Artemis.SelfAnchor / SelfHead)
-- Reusable across OverheadText, DamageWindow, FieldEffectManager & future self UI:
--   point = "head"  : exact top of hat/head   (cy - k_hat * S)
--   point = "chest" : visual rider/body mid   (cy - (k_hat - k_foot) * 0.5 * S)
--   point = "foot"  : exact feet/hooves tile  (cy + k_foot * S)
----------------------------------------------------------------
local function GetRootScaleSafe()
	local rs = nil
	if WindowGetScale and DoesWindowNameExist and DoesWindowNameExist("Root") then
		rs = tonumber(WindowGetScale("Root"))
	end
	if not rs or rs <= 0 then
		rs = (InterfaceCore and tonumber(InterfaceCore.scale)) or 1.0
	end
	if not rs or rs <= 0 then
		rs = 1.0
	end
	return rs
end

function SH.IsValid()
	return SH.ENABLED and SH.Valid and SH.S > 0
end

function SH.GetCameraZoom()
	return Clamp(SH.Zoom or SH.ZOOM_DEF, SH.ZOOM_MIN, SH.ZOOM_MAX)
end

function SH.GetTileHalfPhys()
	return (SH.S or 0) * SH.KFOOT
end

-- Vertical UI offset (<= 0, upward) to keep torso-centered effects (Evasion dome / WWA)
-- aligned on the mounted rider rather than dropping onto the mount's belly.
function SH.GetMountCenterShiftUI()
	if not SH.IsValid() then
		return 0
	end
	local extraHat = (SH.CurrentKHat or SH.KHAT_UNMOUNTED) - SH.KHAT_UNMOUNTED
	if extraHat <= 0.005 then
		return 0
	end
	local rs = GetRootScaleSafe()
	return -mathfloor(((extraHat * SH.S * 0.45) / rs) + 0.5)
end

function SH.GetAnchorPhys(point, offsetX, offsetY)
	local s    = SH.S or 0
	local kHat = SH.CurrentKHat or SH.KHAT_UNMOUNTED
	local y
	if point == "foot" then
		y = SH.CenterY + (SH.KFOOT * s)
	elseif point == "chest" or point == "center" then
		y = SH.CenterY - ((kHat - SH.KFOOT) * 0.5 * s)
	else
		-- default "head"
		y = SH.CenterY - (kHat * s)
	end
	return (SH.CenterX or 0) + (tonumber(offsetX) or 0), y + (tonumber(offsetY) or 0)
end

function SH.GetAnchorUI(point, offsetX, offsetY)
	local px, py = SH.GetAnchorPhys(point, offsetX, offsetY)
	local rs = GetRootScaleSafe()
	return px / rs, py / rs, rs, (SH.GetTileHalfPhys() / rs)
end

-- Reusable 1-line anchor template for any Root-parented self UI window (diff-cached, zero GC).
function SH.AnchorWindow(win, point, offsetX, offsetY, winAnchorPoint, force)
	if not win or not DoesWindowNameExist(win) or not SH.IsValid() then
		return false
	end
	local px, py = SH.GetAnchorPhys(point or "head", offsetX, offsetY)
	px = mathfloor(px + 0.5)
	py = mathfloor(py + 0.5)
	local rs = GetRootScaleSafe()
	local pt = winAnchorPoint or "bottom"
	local c  = SH.WindowAnchorCache[win]
	if not c then
		c = { x = -99999, y = -99999, rs = -1, pt = "" }
		SH.WindowAnchorCache[win] = c
	end
	if not force and c.x == px and c.y == py and c.rs == rs and c.pt == pt then
		return true
	end
	c.x, c.y, c.rs, c.pt = px, py, rs, pt
	WindowClearAnchors(win)
	WindowAddAnchor(win, "topleft", "Root", pt, px / rs, py / rs)
	return true
end

function SH.ClearWindowAnchorCache(win)
	if win and SH.WindowAnchorCache then
		SH.WindowAnchorCache[win] = nil
	end
end

-- Physical screen position where OverheadText's self host window (bottom-center) must sit so that
-- after OverheadText applies +(baseScreenY - BaseOffsetY) * hostScale, the HP bar bottom sits at
--   cy - (k_hat * S + CLEARANCE_PX) - BaseOffsetY * hostScale
-- -> exact constant visual clearance CLEARANCE_PX above the hat at EVERY zoom level & text scale.
function SH.GetHostBottomCenterPhys(hostScale, baseScreenY)
	local hSc   = (tonumber(hostScale) and tonumber(hostScale) > 0) and tonumber(hostScale) or 1.0
	local baseY = tonumber(baseScreenY) or 44.0
	return SH.GetAnchorPhys("head", 0, -(SH.CLEARANCE_PX + baseY * hSc))
end

-- Legacy compatibility helper for FieldEffectManager
function SH.GetUnlatchedHeightFE()
	return (SH.CurrentKProbe or SH.KPROBE_UNMOUNTED) * (SH.S or 0)
end

-- Manual recalibration: treat current settled pose as unlatched and recompute Zoom immediately
function SH.Recalibrate()
	if SH.LastH3d and SH.LastH3d > 8.0 and SH.ScrH > 0 then
		local nextZ = Clamp((SH.CurrentKProbe or SH.KPROBE_UNMOUNTED) * SH.ScrH / SH.LastH3d, SH.ZOOM_MIN, SH.ZOOM_MAX)
		SH.Zoom          = nextZ
		SH.S             = SH.ScrH / nextZ
		SH.ZoomConfirmed = true
		Reanchor(SH.LastH3d, "rebase")
		SaveZoomNow()
	end
end

local function ChatPrint(text)
	local w = (Artemis and Artemis.W) and Artemis.W(text) or StringToWString(text)
	local filt = (SystemData and SystemData.ChatLogFilters and SystemData.ChatLogFilters.SYSTEM) or 1
	if WindowUtils and WindowUtils.ChatPrint then
		pcall(WindowUtils.ChatPrint, w, filt)
	elseif TextLogAddEntry then
		pcall(TextLogAddEntry, "Chat", filt, w)
	elseif PrintWStringToChatWindow then
		pcall(PrintWStringToChatWindow, w, filt)
	end
end
SH.ChatPrint = ChatPrint

local function FormatWinGeom(label, win)
	if not win or not DoesWindowNameExist(win) then
		return label .. "=MISSING"
	end
	local x, y = WindowGetScreenPosition(win)
	local w, h = WindowGetDimensions(win)
	local sc   = (WindowGetScale and tonumber(WindowGetScale(win))) or -1
	local sh   = WindowGetShowing(win)
	return string.format("%s(%s)=pos(%.1f,%.1f) dim(%.0fx%.0f) bot=%.1f sc=%.3f sh=%s",
		label, tostring(win), tonumber(x) or -1, tonumber(y) or -1,
		tonumber(w) or -1, tonumber(h) or -1, (tonumber(y) or 0) + (tonumber(h) or 0) * ((sc > 0) and sc or 1),
		sc, tostring(sh))
end

local function BuildDiagLines()
	local hatPx = (SH.CurrentKHat or 0) * (SH.S or 0)
	local lRatio = (SH.S > 0 and SH.LastH3d and SH.CurrentKProbe > 0) and (SH.LastH3d / (SH.CurrentKProbe * SH.S)) or 1.0
	local rs = (WindowGetScale and DoesWindowNameExist("Root") and tonumber(WindowGetScale("Root"))) or -1
	local OT = OverheadText
	local pid = GetPid()
	local hostWin = (pid > 0) and ("OverheadTextWindow_" .. tostring(pid)) or nil
	local holder  = (OT and OT.MobileBarSlot and pid > 0) and OT.MobileBarSlot[pid] or nil
	local barsWin = holder and (holder .. "Bars") or nil
	local nameSlot = (OT and OT.MobileNameSlot and pid > 0) and OT.MobileNameSlot[pid] or nil
	local bCache = (OT and OT.BarCache and pid > 0) and OT.BarCache[pid] or nil
	local nCache = (OT and OT.NameAnchorCache and pid > 0) and OT.NameAnchorCache[pid] or nil

	local l1 = string.format("[SelfHead] valid=%s zoom=%.2f S=%.1f h3d=%s hat=%.1f L=%.2f pose=%s conf=%s last=%s aux=%d zoom=%d latch=%d trans=%d rebase=%d rootMode=%s",
		tostring(SH.Valid), SH.Zoom or 0, SH.S or 0, tostring(SH.LastH3d), hatPx, lRatio,
		tostring(SH.CurrentMountKey), tostring(SH.ZoomConfirmed), tostring(SH.LastClass), SH.AuxCount or 0,
		SH.Stats.zoom or 0, SH.Stats.latch or 0, SH.Stats.trans or 0, SH.Stats.rebase or 0,
		tostring(OT and OT.SELF_ROOT_ANCHOR))
	local l2 = string.format("[SelfHeadGeom] cy=%.1f scrH=%.0f rootSc=%.3f ohSc=%.3f baseOff=%s autoDy=%s barY=%s nameY=%s",
		SH.CenterY or 0, SH.ScrH or 0, rs, tonumber(OT and OT.OverhedTextSize) or -1,
		tostring(OT and OT.BaseOffsetY), tostring(OT and OT.SelfAutoDy),
		tostring(bCache and bCache.offsetY), tostring(nCache and nCache.offsetY))
	local l3 = FormatWinGeom("selfHost", OT and OT.SELF_ROOT_HOST) .. " | " .. FormatWinGeom("holder", holder) .. " | " .. FormatWinGeom("native", hostWin)
	local l4 = FormatWinGeom("bars", barsWin) .. " | " .. FormatWinGeom("name", nameSlot)
	return l1, l2, l3, l4
end

local function WriteStatusLines(lines)
	if not (TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry and TextLogDestroy) then
		return
	end
	local logName = "ArtemisSelfHeadStatus"
	pcall(TextLogDestroy, logName)
	pcall(TextLogCreate, logName, 16)
	if TextLogSetShowTimestamp then pcall(TextLogSetShowTimestamp, logName, false) end
	if TextLogSetShowLogName then pcall(TextLogSetShowLogName, logName, false) end
	if TextLogSetShowFilterName then pcall(TextLogSetShowFilterName, logName, false) end
	pcall(TextLogSetEnabled, logName, true)
	pcall(TextLogClear, logName)
	pcall(TextLogSetIncrementalSaving, logName, true, "logs/artemis_selfhead_status.txt")
	for i = 1, #lines do
		pcall(TextLogAddEntry, logName, 1, StringToWString(lines[i]))
	end
	pcall(TextLogSetEnabled, logName, false)
	pcall(TextLogDestroy, logName)
end

function SH.DumpDiagToFile()
	local l1, l2, l3, l4 = BuildDiagLines()
	WriteStatusLines({ l1, l2, l3, l4 })
end

function SH.Status()
	local l1, l2, l3, l4 = BuildDiagLines()
	ChatPrint(l1)
	WriteStatusLines({ l1, l2, l3, l4 })
	return l1
end

function SH.PrepareForShutdown()
	SaveZoomNow()
	SH.ENABLED = false
	if DetachWindowFromWorldObject then
		if SH.AttachedId ~= 0 and DoesWindowNameExist(SH.PROBE_WIN) then
			pcall(DetachWindowFromWorldObject, SH.AttachedId, SH.PROBE_WIN)
		end
	end
	SH.AttachedId = 0
	SH.Valid      = false
end

if Artemis.Scheduler and Artemis.Scheduler.Register then
	Artemis.Scheduler.Register(SH.TASK_NAME, "frame", SH.Tick)
end
