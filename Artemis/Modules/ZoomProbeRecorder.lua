----------------------------------------------------------------
-- Artemis Zoom / High-Water Mark Measurement Recorder (detachable debug probe)
-- File: Modules/ZoomProbeRecorder.lua
--
-- Purpose (self overhead stack redesign, measurement phase):
--   Records per-frame raw signals so that the zoom-vs-HWM waveform thresholds
--   (notch ratio, ramp duration, ZOOM_RESET behaviour, HWM latch ratio, reset
--   settle time) can be decided from real data instead of guesses.
--
-- Zero cost when idle: nothing is registered until ZoomRec.Start() is called.
-- Per-frame tick writes into preallocated parallel arrays (no table / string
-- allocation). CSV is only formatted on ZoomRec.Dump().
--
-- Commands:
--   /script ZoomRec.Start()          -- start recording (ring buffer, last ~30s)
--   /script ZoomRec.Mark(3)          -- put numeric marker 1..99 on current frame
--   /script ZoomRec.Status()         -- print live values to chat
--   /script ZoomRec.Dump("a")       -- write CSV to logs/artemis_zoomrec_a.csv (tag optional)
--   /script ZoomRec.Stop("a")       -- stop recording (auto Dump with the same tag)
--
-- Channels:
--   hl    : self probe height above viewport center (physical px, includes HWM)
--   px    : self probe X offset from viewport center (physical px)
--   sAux  : aux sensor = median frame-to-frame ratio of pairwise horizontal
--           distances between other mobiles' world-attached overhead windows
--           (immune to camera pan and HWM). 0 = not available this frame.
--   nAux  : number of pairs agreeing with the median within 1%
--   S     : cumulative product of sAux (relative zoom scale since Start)
--   feZ   : FieldEffectManager CurrentZoom (current implementation, for comparison)
--   nameY : current self name label bottom height above center (what user sees)
--   flags : 1=tile move, 2=teleport/facet, 4=mount toggle, 8=casting,
--           16=mouse over world, 32=self probe unprojected
----------------------------------------------------------------

ZoomRec = ZoomRec or {}
local ZR = ZoomRec

ZR.ENABLED       = false     -- Investigation finished; disabled for production.
ZR.CAPACITY      = 5000      -- ~40s at 120fps / ~80s at 60fps
ZR.PROBE_WIN     = "ArtemisZoomRecProbe"
ZR.TASK_NAME     = "ZoomRecTick"
ZR.LOG_FILE      = "logs/artemis_zoomrec.csv"
ZR.LOG_FILE_ALT  = "UserInterface/Artemis/artemis_zoomrec.csv"
ZR.AUX_MAX       = 6
ZR.AUX_MIN_DX    = 60.0
ZR.AUX_REFRESH   = 0.50

ZR.Running   = false
ZR.Allocated = false
ZR.Head      = 0      -- index of last written sample (1..CAPACITY)
ZR.Count     = 0
ZR.Frame     = 0
ZR.AttachedId = 0
ZR.PendingMark = 0
ZR.CumS      = 1.0

-- Aux sensor state (preallocated)
ZR.AuxId     = {}
ZR.AuxWin    = {}
ZR.AuxPrevX  = {}
ZR.AuxCurX   = {}
ZR.AuxRatios = {}
ZR.AuxRefreshAccum = 99
ZR.AuxCount  = 0

-- Previous-state trackers for event flags
ZR.LastPx, ZR.LastPy, ZR.LastPz, ZR.LastPf = nil, nil, nil, nil
ZR.LastMounted = nil

local function Print(msg)
	local text = "[ZoomRec] " .. tostring(msg)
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

local function GetPid()
	return (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
end

local function IsMounted()
	if WindowData and WindowData.PlayerEquipmentSlot then
		local ridingSlot = (EquipmentData and EquipmentData.EQPOS_RIDING) or 25
		local slotData   = WindowData.PlayerEquipmentSlot[ridingSlot]
		if slotData and (tonumber(slotData.objectId) or 0) > 0 then
			return true
		end
	end
	return false
end

local function GetViewportCenter()
	local FE = Artemis and Artemis.FieldEffect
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

local function AllocateBuffers()
	if ZR.Allocated then return end
	local n = ZR.CAPACITY
	ZR.T, ZR.DT, ZR.HL, ZR.PX = {}, {}, {}, {}
	ZR.SAUX, ZR.NAUX, ZR.CS   = {}, {}, {}
	ZR.FEZ, ZR.FEK, ZR.NAMEY  = {}, {}, {}
	ZR.PLX, ZR.PLY, ZR.PLZ    = {}, {}, {}
	ZR.MK, ZR.FLAGS, ZR.MARK  = {}, {}, {}
	ZR.NOBJ, ZR.SCRH          = {}, {}
	for i = 1, n do
		ZR.T[i], ZR.DT[i], ZR.HL[i], ZR.PX[i] = 0, 0, 0, 0
		ZR.SAUX[i], ZR.NAUX[i], ZR.CS[i]      = 0, 0, 1
		ZR.FEZ[i], ZR.FEK[i], ZR.NAMEY[i]     = 0, 0, 0
		ZR.PLX[i], ZR.PLY[i], ZR.PLZ[i]       = 0, 0, 0
		ZR.MK[i], ZR.FLAGS[i], ZR.MARK[i]     = 0, 0, 0
		ZR.NOBJ[i], ZR.SCRH[i]                = 0, 0
	end
	for i = 1, ZR.AUX_MAX do
		ZR.AuxId[i]    = 0
		ZR.AuxPrevX[i] = nil
		ZR.AuxCurX[i]  = nil
	end
	for i = 1, (ZR.AUX_MAX * (ZR.AUX_MAX - 1)) / 2 do
		ZR.AuxRatios[i] = 0
	end
	ZR.Allocated = true
end

local function EnsureProbe(pid)
	local win = ZR.PROBE_WIN
	if not DoesWindowNameExist(win) then
		pcall(CreateWindowFromTemplate, win, "ArtemisFieldOverlayHostTemplate", "Root")
		if not DoesWindowNameExist(win) then
			return false
		end
		WindowSetDimensions(win, 2, 2)
		WindowSetAlpha(win, 0.0)
		if WindowSetHandleInput then pcall(WindowSetHandleInput, win, false) end
		ZR.AttachedId = 0
	end
	if ZR.AttachedId ~= pid then
		if ZR.AttachedId ~= 0 and DetachWindowFromWorldObject then
			pcall(DetachWindowFromWorldObject, ZR.AttachedId, win)
		end
		WindowSetShowing(win, true)
		pcall(AttachWindowToWorldObject, pid, win)
		ZR.AttachedId = pid
	end
	return true
end

local function ReleaseProbe()
	local win = ZR.PROBE_WIN
	if ZR.AttachedId ~= 0 and DetachWindowFromWorldObject and DoesWindowNameExist(win) then
		pcall(DetachWindowFromWorldObject, ZR.AttachedId, win)
	end
	ZR.AttachedId = 0
	if DoesWindowNameExist(win) then
		WindowSetShowing(win, false)
	end
end

-- Returns window center X in physical px, or nil when not projected
local function WinCenterX(win)
	if not win or not DoesWindowNameExist(win) or not WindowGetShowing(win) then
		return nil
	end
	local x, y = WindowGetScreenPosition(win)
	x = tonumber(x) or 0
	y = tonumber(y) or 0
	if x <= 4 and y <= 4 then
		return nil
	end
	local w = WindowGetDimensions(win)
	local sc = (WindowGetScale and tonumber(WindowGetScale(win))) or 1.0
	return x + (tonumber(w) or 0) * 0.5 * sc
end

local function ClearAuxSlot(i)
	ZR.AuxId[i]    = 0
	ZR.AuxWin[i]   = nil
	ZR.AuxPrevX[i] = nil
	ZR.AuxCurX[i]  = nil
end

local function TryAddAux(id, pid)
	if id == pid then return false end
	for i = 1, ZR.AUX_MAX do
		if ZR.AuxId[i] == id then return false end
	end
	local win = "OverheadTextWindow_" .. tostring(id)
	if not WinCenterX(win) then return false end
	for i = 1, ZR.AUX_MAX do
		if ZR.AuxId[i] == 0 then
			ZR.AuxId[i]    = id
			ZR.AuxWin[i]   = win
			ZR.AuxPrevX[i] = nil
			ZR.AuxCurX[i]  = nil
			return true
		end
	end
	return false
end

-- Runs at 2Hz only (string building allowed here, never in the per-frame path)
local function RefreshAuxCandidates(pid)
	local OT = OverheadText
	local n = 0
	-- Keep still-valid existing ids first (preserves prevX continuity)
	for i = 1, ZR.AUX_MAX do
		local id = ZR.AuxId[i]
		local keep = false
		if id ~= 0 and OT and ((OT.MobileNameSlot and OT.MobileNameSlot[id]) or (OT.MobileBarSlot and OT.MobileBarSlot[id])) then
			if WinCenterX(ZR.AuxWin[i]) then
				keep = true
			end
		end
		if keep then
			n = n + 1
		else
			ClearAuxSlot(i)
		end
	end
	if OT and n < ZR.AUX_MAX then
		if OT.MobileNameSlot then
			for id in pairs(OT.MobileNameSlot) do
				if n >= ZR.AUX_MAX then break end
				if TryAddAux(id, pid) then n = n + 1 end
			end
		end
		if OT.MobileBarSlot and n < ZR.AUX_MAX then
			for id in pairs(OT.MobileBarSlot) do
				if n >= ZR.AUX_MAX then break end
				if TryAddAux(id, pid) then n = n + 1 end
			end
		end
	end
	ZR.AuxCount = n
end

-- Median of pairwise horizontal distance ratios (frame-to-frame). Allocation-free.
local function SampleAux()
	for i = 1, ZR.AUX_MAX do
		ZR.AuxPrevX[i] = ZR.AuxCurX[i]
		local win = ZR.AuxWin[i]
		if ZR.AuxId[i] ~= 0 and win then
			ZR.AuxCurX[i] = WinCenterX(win)
		else
			ZR.AuxCurX[i] = nil
		end
	end
	local k = 0
	local ratios = ZR.AuxRatios
	for i = 1, ZR.AUX_MAX - 1 do
		local pi, ci = ZR.AuxPrevX[i], ZR.AuxCurX[i]
		if pi and ci then
			for j = i + 1, ZR.AUX_MAX do
				local pj, cj = ZR.AuxPrevX[j], ZR.AuxCurX[j]
				if pj and cj then
					local pdx = pi - pj
					if pdx >= ZR.AUX_MIN_DX or pdx <= -ZR.AUX_MIN_DX then
						k = k + 1
						local r = (ci - cj) / pdx
						-- insertion sort (k <= 15)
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

local function NameBottomAboveCenter(pid, cy)
	local OT = OverheadText
	local slot = OT and OT.MobileNameSlot and OT.MobileNameSlot[pid]
	if not slot or not DoesWindowNameExist(slot) or not WindowGetShowing(slot) then
		return 0
	end
	local _, y = WindowGetScreenPosition(slot)
	local _, h = WindowGetDimensions(slot)
	local sc = (WindowGetScale and tonumber(WindowGetScale(slot))) or 1.0
	return cy - ((tonumber(y) or 0) + (tonumber(h) or 0) * sc)
end

function ZR.Tick(dt, totalTime)
	if not ZR.Running then return end
	local pid = GetPid()
	if pid <= 0 then return end
	if not EnsureProbe(pid) then return end

	local cx, cy, scrH = GetViewportCenter()
	local flags = 0

	-- Self probe
	local hl, px = 0, 0
	local pX, pY = WindowGetScreenPosition(ZR.PROBE_WIN)
	pX = tonumber(pX) or 0
	pY = tonumber(pY) or 0
	if pX <= 0.5 and pY <= 0.5 then
		flags = flags + 32
	else
		local pW, pH = WindowGetDimensions(ZR.PROBE_WIN)
		local pS = (WindowGetScale and tonumber(WindowGetScale(ZR.PROBE_WIN))) or 1.0
		hl = cy - (pY + (tonumber(pH) or 2) * pS)
		px = (pX + (tonumber(pW) or 2) * 0.5 * pS) - cx
	end

	-- Player location / events
	local pl = WindowData and WindowData.PlayerLocation
	local plx = (pl and tonumber(pl.x)) or 0
	local ply = (pl and tonumber(pl.y)) or 0
	local plz = (pl and tonumber(pl.z)) or 0
	local plf = (pl and tonumber(pl.facet)) or 0
	if ZR.LastPx ~= nil then
		local dx = plx - ZR.LastPx
		local dy = ply - ZR.LastPy
		if dx < 0 then dx = -dx end
		if dy < 0 then dy = -dy end
		local dist = (dx > dy) and dx or dy
		if plf ~= ZR.LastPf or dist >= 6 then
			flags = flags + 2
		elseif dist >= 1 or plz ~= ZR.LastPz then
			flags = flags + 1
		end
	end
	ZR.LastPx, ZR.LastPy, ZR.LastPz, ZR.LastPf = plx, ply, plz, plf

	local mounted = IsMounted()
	if ZR.LastMounted ~= nil and ZR.LastMounted ~= mounted then
		flags = flags + 4
	end
	ZR.LastMounted = mounted

	if OverheadText and OverheadText.ActiveCasts and OverheadText.ActiveCasts[pid] ~= nil then
		flags = flags + 8
	end
	local FE = Artemis and Artemis.FieldEffect
	if FE and FE.IsMouseOverWorldForZoom then
		local ok, over = pcall(FE.IsMouseOverWorldForZoom)
		if ok and over then
			flags = flags + 16
		end
	end

	-- Aux sensor
	ZR.AuxRefreshAccum = ZR.AuxRefreshAccum + (tonumber(dt) or 0)
	if ZR.AuxRefreshAccum >= ZR.AUX_REFRESH then
		ZR.AuxRefreshAccum = 0
		RefreshAuxCandidates(pid)
	end
	local sAux, nAux = SampleAux()
	if sAux > 0 and nAux >= 3 then
		ZR.CumS = ZR.CumS * sAux
	end

	-- Write sample
	local i = ZR.Head + 1
	if i > ZR.CAPACITY then i = 1 end
	ZR.Head  = i
	ZR.Count = (ZR.Count < ZR.CAPACITY) and (ZR.Count + 1) or ZR.CAPACITY
	ZR.Frame = ZR.Frame + 1

	ZR.T[i]     = tonumber(totalTime) or 0
	ZR.DT[i]    = tonumber(dt) or 0
	ZR.HL[i]    = hl
	ZR.PX[i]    = px
	ZR.SAUX[i]  = sAux
	ZR.NAUX[i]  = nAux
	ZR.CS[i]    = ZR.CumS
	ZR.NOBJ[i]  = ZR.AuxCount
	ZR.FEZ[i]   = (Artemis and Artemis.Camera and tonumber(Artemis.Camera.CurrentZoom)) or 0
	ZR.FEK[i]   = (FE and FE.State and tonumber(FE.State.activeCalibK)) or 0
	ZR.NAMEY[i] = NameBottomAboveCenter(pid, cy)
	ZR.PLX[i], ZR.PLY[i], ZR.PLZ[i] = plx, ply, plz
	ZR.MK[i]    = mounted and ((FE and FE.State and tonumber(FE.State.mountCalibConst)) or 1) or 0
	ZR.FLAGS[i] = flags
	ZR.MARK[i]  = ZR.PendingMark
	ZR.SCRH[i]  = scrH
	ZR.PendingMark = 0
end

function ZR.Start()
	if not ZR.ENABLED then
		Print("disabled (ZoomRec.ENABLED = false)")
		return
	end
	if not (Artemis and Artemis.Scheduler and Artemis.Scheduler.Register) then
		Print("Scheduler not available")
		return
	end
	local pid = GetPid()
	if pid <= 0 then
		Print("player not ready")
		return
	end
	AllocateBuffers()
	ZR.Head, ZR.Count, ZR.Frame = 0, 0, 0
	ZR.CumS = 1.0
	ZR.PendingMark = 0
	ZR.LastPx, ZR.LastPy, ZR.LastPz, ZR.LastPf = nil, nil, nil, nil
	ZR.LastMounted = nil
	ZR.AuxRefreshAccum = 99
	for k = 1, ZR.AUX_MAX do
		ClearAuxSlot(k)
	end
	EnsureProbe(pid)
	ZR.Running = true
	Artemis.Scheduler.Register(ZR.TASK_NAME, "frame", ZR.Tick)
	Print("recording started (ring buffer " .. ZR.CAPACITY .. " frames). Mark: /script ZoomRec.Mark(n)  Save: /script ZoomRec.Stop()")
end

function ZR.Mark(n)
	n = math.floor(tonumber(n) or 1)
	if n < 1 then n = 1 end
	if n > 99 then n = 99 end
	ZR.PendingMark = n
	Print("mark " .. n .. " @frame " .. (ZR.Frame + 1))
end

function ZR.Status()
	if not ZR.Running or ZR.Count == 0 then
		Print("not recording")
		return
	end
	local i = ZR.Head
	local oldest = ZR.Head - ZR.Count + 1
	if oldest < 1 then oldest = oldest + ZR.CAPACITY end
	local span = (ZR.T[i] or 0) - (ZR.T[oldest] or 0)
	Print(string.format("frames=%d buf=%d/%d (%.1fs) hl=%.1f px=%.1f sAux=%.4f nAux=%d objs=%d S=%.4f feZ=%.2f nameY=%.1f flags=%d",
		ZR.Frame, ZR.Count, ZR.CAPACITY, span, ZR.HL[i], ZR.PX[i], ZR.SAUX[i], ZR.NAUX[i], ZR.NOBJ[i], ZR.CS[i], ZR.FEZ[i], ZR.NAMEY[i], ZR.FLAGS[i]))
end

local function WriteCsv(logName, filePath)
	pcall(TextLogDestroy, logName)
	pcall(TextLogCreate, logName, ZR.CAPACITY + 16)
	if TextLogSetShowTimestamp then pcall(TextLogSetShowTimestamp, logName, false) end
	if TextLogSetShowLogName then pcall(TextLogSetShowLogName, logName, false) end
	if TextLogSetShowFilterName then pcall(TextLogSetShowFilterName, logName, false) end
	pcall(TextLogSetEnabled, logName, true)
	pcall(TextLogClear, logName)
	pcall(TextLogSetIncrementalSaving, logName, true, filePath)
	pcall(TextLogAddEntry, logName, 1, StringToWString("t,dt,hl,px,sAux,nAux,objs,S,feZ,feK,nameY,plx,ply,plz,mountK,flags,mark,scrH"))
	local start = ZR.Head - ZR.Count + 1
	for k = 0, ZR.Count - 1 do
		local i = start + k
		if i < 1 then i = i + ZR.CAPACITY end
		local line = string.format("%.4f,%.4f,%.2f,%.2f,%.5f,%d,%d,%.5f,%.3f,%.4f,%.2f,%d,%d,%d,%.4f,%d,%d,%d",
			ZR.T[i], ZR.DT[i], ZR.HL[i], ZR.PX[i], ZR.SAUX[i], ZR.NAUX[i], ZR.NOBJ[i], ZR.CS[i],
			ZR.FEZ[i], ZR.FEK[i], ZR.NAMEY[i], ZR.PLX[i], ZR.PLY[i], ZR.PLZ[i], ZR.MK[i],
			ZR.FLAGS[i], ZR.MARK[i], ZR.SCRH[i])
		pcall(TextLogAddEntry, logName, 1, StringToWString(line))
	end
	pcall(TextLogSetEnabled, logName, false)
	pcall(TextLogDestroy, logName)
end

function ZR.Dump(tag)
	if not ZR.Allocated or ZR.Count == 0 then
		Print("nothing to dump")
		return
	end
	if not (TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry and TextLogDestroy) then
		Print("TextLog API not available")
		return
	end
	local suffix = ""
	if tag ~= nil then
		suffix = "_" .. string.gsub(tostring(tag), "[^%w]", "")
	end
	-- Always append HHMMSS so repeated tags never overwrite earlier recordings
	if GetCurrentDateTime then
		local ok, _, _, _, _, h, m, s = pcall(GetCurrentDateTime)
		if ok and h then
			suffix = suffix .. string.format("_%02d%02d%02d", tonumber(h) or 0, tonumber(m) or 0, tonumber(s) or 0)
		end
	end
	local f1 = string.gsub(ZR.LOG_FILE, "%.csv$", suffix .. ".csv")
	local f2 = string.gsub(ZR.LOG_FILE_ALT, "%.csv$", suffix .. ".csv")
	WriteCsv("ArtemisZoomRecL", f1)
	WriteCsv("ArtemisZoomRecU", f2)
	Print("saved " .. ZR.Count .. " frames -> " .. f1 .. " (and " .. f2 .. ")")
end

function ZR.Stop(tag)
	if not ZR.Running then
		Print("not recording")
		return
	end
	ZR.Running = false
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister then
		Artemis.Scheduler.Unregister(ZR.TASK_NAME)
	end
	ReleaseProbe()
	ZR.Dump(tag)
end
