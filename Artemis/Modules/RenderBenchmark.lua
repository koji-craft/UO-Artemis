----------------------------------------------------------------
-- Artemis Render & Performance Benchmark Module (10-Sec 3-Stage)
-- File: Modules/RenderBenchmark.lua
--
-- Features:
-- 1. Embedded natively as Tab 5 ("⚡ 描画測定") inside EntertainmentHub
--    (冒険手帳・便利ツール) + Action ID 5762 (Hotbar draggable).
-- 2. Standard 10-Second 3-Stage Benchmark (v4: Full-Window Extreme 3D VFX + EQ):
--    - Stage 1 (3.0s): Baseline World & UI (Avg FPS, 1% Low, VSync/Cap check)
--    - Stage 2 (3.5s): GPU / 380-Layer Full-Screen Magic Circle & Aura + 36-Layer 9-Point Giant EQ (416 total)
--    - Stage 3 (3.5s): 256-Stream (16x16) Full-Screen Combat VFX Barrage + 45,000 ops/F CPU Throughput
-- 3. Displays Driver (Vulkan DXVK / DirectX 9), CPU, GPU, Driver Version,
--    Composite Score (0-10000+ & Rank S+..D), Previous Run Diff (DX9 vs Vulkan),
--    and Dynamic VSync / 60fps Cap Explanation.
-- 4. Memory & Performance Hygiene:
--    - 0.00ms idle overhead (scheduler tick registered ONLY while running).
--    - Temporary stage overlay & VFX widgets/meta destroyed immediately on end.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.RenderBench = Artemis.RenderBench or {}

local RB = Artemis.RenderBench
ArtemisBench = RB -- 1-dot global alias for UOSA callbacks

RB.ACTION_ID      = 5762
RB.ICON_ID        = 890066
RB.SAVE_LAST_KEY  = "ArtemisRenderBench_LastResult_v4"
RB.STAGE_WIN_NAME = "ArtemisRenderBenchStage"

RB.STAGE1_DUR    = 3.0
RB.STAGE2_DUR    = 3.5
RB.STAGE3_DUR    = 3.5
RB.TOTAL_DUR     = RB.STAGE1_DUR + RB.STAGE2_DUR + RB.STAGE3_DUR
RB.SPRITE_CNT    = 380
RB.STAGE2_EQ_CNT = 36
RB.HUD_VFX_CNT   = 256
RB.HUD_LBL_CNT   = RB.HUD_VFX_CNT -- backward-compat alias
RB.CPU_OPS_PF    = 45000

-- BUG-211: Existing 1024x1024 (256x256 x 4x4, 16-frame) 3D FieldVFX pools (zero extra VRAM/disk!)
-- Only white-base textures (tintable = true) receive elemental tint; pre-colored textures use neutral white.
RB.STAGE2_VFX_POOL = {
	{ tex = "artemis_cast_eb",           tintable = false, aspect = 1.00 },
	{ tex = "artemis_cast_fs",           tintable = false, aspect = 1.00 },
	{ tex = "artemis_cast_ex",           tintable = false, aspect = 1.00 },
	{ tex = "artemis_eq_charge_circle",  tintable = false, aspect = 1.00 },
	{ tex = "artemis_eq_shockwave",      tintable = false, aspect = 1.00 },
	{ tex = "artemis_evade_cast_dome",   tintable = true,  aspect = 1.00 },
	{ tex = "artemis_bard_mastery_aura", tintable = true,  aspect = 1.00 },
}

RB.STAGE3_VFX_POOL = {
	{ tex = "artemis_zoltraak_core_orb", tintable = false, aspect = 1.00 },
	{ tex = "artemis_zoltraak_beam",     tintable = false, aspect = 1.00 },
	{ tex = "artemis_zoltraak_impact",   tintable = false, aspect = 1.00 },
	{ tex = "artemis_eb_wave_beam",      tintable = false, aspect = 1.00 },
	{ tex = "artemis_eb_wave_impact",    tintable = false, aspect = 1.00 },
	{ tex = "artemis_fs_pillar",         tintable = false, aspect = 1.32 },
	{ tex = "artemis_ex_detonate",       tintable = false, aspect = 1.00 },
	{ tex = "artemis_vfx_lt_bolt",       tintable = false, aspect = 1.35 },
	{ tex = "artemis_vfx_harm_frost",    tintable = false, aspect = 1.00 },
	{ tex = "artemis_vfx_fb_impact",     tintable = false, aspect = 1.00 },
	{ tex = "artemis_vfx_meteor_fall",   tintable = false, aspect = 1.25 },
	{ tex = "artemis_vfx_meteor_impact", tintable = false, aspect = 1.00 },
	{ tex = "artemis_vfx_recall_pillar", tintable = false, aspect = 1.30 },
	{ tex = "artemis_evade_parry_flash", tintable = false, aspect = 1.00 },
	{ tex = "artemis_eq_pillar_cage",    tintable = false, aspect = 1.00 },
}

RB.ELEMENTAL_TINTS = {
	{ r = 255, g = 138, b = 68  }, -- Flame
	{ r = 108, g = 224, b = 255 }, -- Frost
	{ r = 186, g = 152, b = 255 }, -- Lightning
	{ r = 92,  g = 248, b = 182 }, -- Emerald
	{ r = 228, g = 124, b = 255 }, -- Astral Violet
	{ r = 255, g = 224, b = 108 }, -- Radiant Gold
}

RB.Running      = false
RB.Stage        = 0
RB.StageElapsed = 0
RB.TotalElapsed = 0
RB.StageDts     = { {}, {}, {} }
RB.Stage3WorkMs = {}
RB.Stage3Ops    = 0
RB.Stage3Frames = 0
RB.LastResult   = nil
RB.PrevResult   = nil
RB.PageName     = nil

local function W(str)
	if type(str) == "wstring" then return str end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(str or ""))
	end
	return StringToWString(tostring(str or ""))
end

local function TrimStr(s)
	s = tostring(s or "")
	return (string.gsub(s, "^%s*(.-)%s*$", "%1"))
end

local function ShortenText(s, maxLen)
	s = TrimStr(s)
	if #s <= maxLen then return s end
	return string.sub(s, 1, maxLen - 3) .. "..."
end

function RB.PrintChat(msg)
	local wMsg = W(msg)
	if WindowUtils and WindowUtils.ChatPrint and SystemData and SystemData.ChatLogFilters then
		pcall(WindowUtils.ChatPrint, wMsg, SystemData.ChatLogFilters.SYSTEM)
		return true
	end
	if TextLogAddEntry and SystemData and SystemData.ChatLogFilters then
		pcall(TextLogAddEntry, "Chat", SystemData.ChatLogFilters.SYSTEM, wMsg)
		return true
	end
	if Artemis and Artemis.Log then
		pcall(Artemis.Log, tostring(msg))
		return true
	end
	return false
end

----------------------------------------------------------------
-- 1. Hardware & Driver Environment Collector
----------------------------------------------------------------
function RB.CollectEnvironment()
	local SI = Artemis and Artemis.SystemInfo
	if SI then
		if SI.InspectClientSideVulkan then pcall(SI.InspectClientSideVulkan, true) end
		if SI.ReadTelemetryStore then pcall(SI.ReadTelemetryStore) end
	end

	local dx = (SI and SI.DxvkState) or {}
	local tele = (SI and SI.Telemetry) or {}
	local ownProc = tele.ownProc

	-- Authoritative Vulkan / DXVK Detection (Process DLL + Client d3d9.dll + UOSA_d3d9.log)
	local procVk   = (ownProc ~= nil and ownProc.vkLoaded == true)
	local logVk    = (dx.vulkanBound == true) or (dx.swapchainReady == true)
	local dllVk    = (dx.dllPresent == true)
	local isVulkan = procVk or logVk or dllVk
	local rawVkVer = (dx.dxvkVersion and dx.dxvkVersion ~= "-" and dx.dxvkVersion ~= "" and dx.dxvkVersion ~= "Active")
		and tostring(dx.dxvkVersion):gsub("^[vV]+", "") or ""
	local vkVer    = (rawVkVer ~= "") and (" v" .. rawVkVer) or ""
	local driverApi, vulkanBadge, shortApi
	if isVulkan then
		driverApi   = "Vulkan (DXVK" .. vkVer .. ")"
		vulkanBadge = "● Vulkan 稼働中 (DXVK" .. vkVer .. ")"
		shortApi    = "Vulkan"
	else
		driverApi   = "DirectX 9 (Native)"
		vulkanBadge = "○ Vulkan 未使用 (DirectX 9)"
		shortApi    = "DX9"
	end

	-- VSync, FPS Cap & Resolution
	local resCfg = (SystemData and SystemData.Settings and SystemData.Settings.Resolution) or {}
	local vsyncOn = (resCfg.enableVSync == true)
	local fpsCap  = tonumber(resCfg.framerateMax) or 60
	local presentMode = (dx.presentMode and dx.presentMode ~= "-" and dx.presentMode ~= "") and tostring(dx.presentMode) or nil
	if presentMode == "VK_PRESENT_MODE_FIFO_KHR" then
		vsyncOn = true
	elseif presentMode == "VK_PRESENT_MODE_IMMEDIATE_KHR" or presentMode == "VK_PRESENT_MODE_MAILBOX_KHR" then
		vsyncOn = false
	end

	local resStr = "-"
	if dx.swapSize and dx.swapSize ~= "-" and dx.swapSize ~= "" then
		resStr = tostring(dx.swapSize)
	elseif SystemData and SystemData.screenResolution then
		local rx = math.floor(tonumber(SystemData.screenResolution.x) or 0)
		local ry = math.floor(tonumber(SystemData.screenResolution.y) or 0)
		if rx > 0 and ry > 0 then
			resStr = string.format("%dx%d", rx, ry)
		end
	end

	-- CPU Info
	local cpuName = (tele.cpuName and tele.cpuName ~= "-" and tele.cpuName ~= "") and tostring(tele.cpuName) or nil
	local cpuCores = tonumber(tele.cpuCores) or 0
	local cpuLine
	if cpuName then
		cpuLine = ShortenText(cpuName, 44) .. (cpuCores > 0 and string.format(" (%dT)", cpuCores) or "")
	elseif cpuCores > 0 then
		cpuLine = string.format("検出済 (%d 論理コア / ランチャー更新で型番表示)", cpuCores)
	else
		cpuLine = "未取得 (UOUILauncher起動でCPU型番・コア数を自動取得)"
	end

	-- GPU Info & Driver Version
	local gpuName = (dx.gpuName and dx.gpuName ~= "-" and dx.gpuName ~= "") and tostring(dx.gpuName)
		or ((tele.gpuName and tele.gpuName ~= "-" and tele.gpuName ~= "") and tostring(tele.gpuName) or nil)
	local gpuDrv = (dx.gpuDriver and dx.gpuDriver ~= "-" and dx.gpuDriver ~= "") and tostring(dx.gpuDriver)
		or ((tele.gpuDriver and tele.gpuDriver ~= "-" and tele.gpuDriver ~= "") and tostring(tele.gpuDriver) or "-")
	local vramGiB = tonumber(dx.vramGiB) or 0

	local gpuLine
	if gpuName then
		gpuLine = ShortenText(gpuName, 36)
		if gpuDrv ~= "-" then
			gpuLine = gpuLine .. " | Drv " .. ShortenText(gpuDrv, 14)
		end
		if vramGiB > 0 then
			gpuLine = gpuLine .. string.format(" | %.1fGB", vramGiB)
		end
	else
		gpuLine = "未取得 (DXVK稼働 または UOUILauncher起動で自動取得)"
	end

	local ramLine = ""
	if (tonumber(tele.osRamTotalMB) or 0) > 0 then
		ramLine = string.format(" | RAM %.1f/%.0fGB", (tonumber(tele.osRamUsedMB) or 0) / 1024.0, (tonumber(tele.osRamTotalMB) or 0) / 1024.0)
	end

	return {
		isVulkan    = isVulkan,
		driverApi   = driverApi,
		vulkanBadge = vulkanBadge,
		shortApi    = shortApi,
		vsyncOn     = vsyncOn,
		fpsCap      = fpsCap,
		presentMode = string.format("VSync:%s / 上限:%d", vsyncOn and "ON" or "OFF", fpsCap),
		resStr      = resStr,
		cpuLine     = cpuLine,
		gpuLine     = gpuLine,
		ramLine     = ramLine,
		cpuCores    = cpuCores,
	}
end

----------------------------------------------------------------
-- 2. Previous Result Persistence (for DX9 vs Vulkan Comparison)
----------------------------------------------------------------
function RB.LoadPrevResult()
	if not Interface or not Interface.LoadString then return nil end
	local raw = Interface.LoadString(RB.SAVE_LAST_KEY, "")
	if type(raw) ~= "string" or raw == "" then return nil end
	local parts = {}
	for tok in string.gmatch(raw, "([^|]+)") do
		parts[#parts + 1] = tok
	end
	if #parts < 4 then return nil end
	return {
		score     = tonumber(parts[1]) or 0,
		rank      = parts[2] or "-",
		driverApi = parts[3] or "-",
		avgFps2   = tonumber(parts[4]) or 0,
		low1Fps2  = tonumber(parts[5]) or 0,
	}
end

function RB.SaveLastResult(res)
	if not res or not Interface or not Interface.SaveString then return end
	local packed = string.format(
		"%d|%s|%s|%.1f|%.1f",
		math.floor(res.score or 0),
		tostring(res.rank or "-"),
		tostring((res.env and res.env.driverApi) or "-"),
		tonumber(res.s2 and res.s2.avgFps) or 0,
		tonumber(res.s2 and res.s2.low1Fps) or 0
	)
	pcall(Interface.SaveString, RB.SAVE_LAST_KEY, packed)
end

----------------------------------------------------------------
-- 3. Temporary Stress Overlay (Pooled per Run, Destroyed on End)
----------------------------------------------------------------
function RB.DestroyStageOverlay()
	if DoesWindowNameExist(RB.STAGE_WIN_NAME) then
		DestroyWindow(RB.STAGE_WIN_NAME)
	end
	RB.Stage2Meta   = nil
	RB.Stage2EqMeta = nil
	RB.Stage3Meta   = nil
	RB.HudBasePos   = nil
end

-- BUG-211: UOSA-safe 4x4 (256x256 in 1024x1024) sprite-sheet frame setter (prevents 2x2 UV tiling)
local function ApplyBenchVfxFrame(sp, texName, frameIdx, wPx, hPx, r, g, b, alpha)
	if not sp or not texName or not DoesWindowNameExist(sp) then return end
	local evenW = math.max(64, math.floor((tonumber(wPx) or 128) * 0.5 + 0.5) * 2)
	local evenH = math.max(64, math.floor((tonumber(hPx) or evenW) * 0.5 + 0.5) * 2)
	local f = math.floor(tonumber(frameIdx) or 0) % 16
	if f < 0 then f = f + 16 end
	local u = (f % 4) * 256
	local v = math.floor(f / 4) * 256

	WindowSetDimensions(sp, evenW, evenH)
	pcall(DynamicImageSetTexture, sp, texName, u, v)
	if DynamicImageSetTextureDimensions then
		DynamicImageSetTextureDimensions(sp, 256, 256)
	end
	if DynamicImageSetTextureScale then
		DynamicImageSetTextureScale(sp, 1.0)
	end
	if DynamicImageSetRotation then
		DynamicImageSetRotation(sp, 0)
	end
	WindowSetTintColor(sp, r or 255, g or 255, b or 255)
	WindowSetAlpha(sp, math.max(0.0, math.min(1.0, tonumber(alpha) or 0.85)))
	WindowSetShowing(sp, true)
	return evenW, evenH
end

-- BUG-271: Reliable full-client viewport dimensions (UI-scaled coordinates)
function RB.GetViewportSize()
	local uiScale = (InterfaceCore and tonumber(InterfaceCore.scale) and InterfaceCore.scale > 0.1) and InterfaceCore.scale or 1.0
	local sw, sh = 0, 0
	-- Priority 1: Authoritative SystemData.screenResolution (matches UIBuilder / ControlBar / SystemMonitor)
	if SystemData and SystemData.screenResolution then
		local rx = tonumber(SystemData.screenResolution.x) or 0
		local ry = tonumber(SystemData.screenResolution.y) or 0
		if rx > 300 and ry > 200 then
			sw = math.floor(rx / uiScale + 0.5)
			sh = math.floor(ry / uiScale + 0.5)
		end
	end
	-- Priority 2: Root window live dimensions (already in UI-scaled coords)
	if (sw <= 300 or sh <= 200) and WindowGetDimensions and DoesWindowNameExist and DoesWindowNameExist("Root") then
		local okR, rw, rh = pcall(WindowGetDimensions, "Root")
		if okR and (tonumber(rw) or 0) > 300 and (tonumber(rh) or 0) > 200 then
			sw = math.floor(tonumber(rw) + 0.5)
			sh = math.floor(tonumber(rh) + 0.5)
		end
	end
	-- Priority 3: GetScreenResolution fallback
	if (sw <= 300 or sh <= 200) and GetScreenResolution then
		local ok, rw, rh = pcall(GetScreenResolution)
		if ok and (tonumber(rw) or 0) > 300 and (tonumber(rh) or 0) > 200 then
			sw = math.floor((tonumber(rw) / uiScale) + 0.5)
			sh = math.floor((tonumber(rh) / uiScale) + 0.5)
		end
	end
	if sw <= 300 or sh <= 200 then
		sw, sh = 1280, 720
	end
	return sw, sh
end

function RB.BuildStageBanner(titleText, titleColor)
	local UI = Artemis and Artemis.UI
	local w = RB.STAGE_WIN_NAME
	if not UI or not DoesWindowNameExist(w) then return end
	local vw = RB.StageW or 1280
	-- Top Floating Telemetry Banner (created LAST so it always renders strictly on top of all VFX!)
	local banW = math.min(680, vw - 40)
	local banX = math.floor((vw - banW) * 0.5)
	UI.CreateCard(w, w .. "Banner", {
		x        = banX,
		y        = 20,
		width    = banW,
		height   = 54,
		noStripe = true,
		bg       = { r = 10, g = 16, b = 26, a = 0.94 },
		border   = { r = 198, g = 166, b = 96, a = 0.92 },
	})
	UI.CreateLabel(w, w .. "Title", {
		text      = titleText,
		x         = banX + 12,
		y         = 26,
		width     = banW - 24,
		height    = 20,
		align     = "center",
		fontScale = 0.80,
		color     = titleColor or { r = 248, g = 214, b = 112 },
	})
	UI.CreateLabel(w, w .. "LiveSub", {
		text      = "全画面測定中... （右クリックでいつでも中止）",
		x         = banX + 12,
		y         = 48,
		width     = banW - 24,
		height    = 18,
		align     = "center",
		fontScale = 0.72,
		color     = { r = 185, g = 216, b = 242 },
	})
end

function RB.CreateFullWindowStageBase(bgAlpha)
	RB.DestroyStageOverlay()
	local UI = Artemis and Artemis.UI
	if not UI then return 1280, 720 end

	local vw, vh = RB.GetViewportSize()
	local w = RB.STAGE_WIN_NAME
	UI.CreateWindow({
		name        = w,
		width       = vw,
		height      = vh,
		point       = "topleft",
		x           = 0,
		y           = 0,
		layer       = "overlay",
		visible     = true,
		movable     = false,
		savePos     = false,
		handleInput = true,
		onRClick    = function()
			RB.CancelBenchmark()
		end,
	})
	WindowClearAnchors(w)
	WindowAddAnchor(w, "topleft", "Root", "topleft", 0, 0)
	WindowAddAnchor(w, "bottomright", "Root", "bottomright", 0, 0)
	if WindowGetDimensions then
		local okD, dw, dh = pcall(WindowGetDimensions, w)
		if okD and (tonumber(dw) or 0) > 300 and (tonumber(dh) or 0) > 200 then
			vw = math.max(vw, math.floor(tonumber(dw) + 0.5))
			vh = math.max(vh, math.floor(tonumber(dh) + 0.5))
		end
	end
	RB.StageW, RB.StageH = vw, vh
	if DoesWindowNameExist(w .. "BG") then
		WindowSetAlpha(w .. "BG", bgAlpha)
	end
	if DoesWindowNameExist(w .. "Border") then
		WindowSetAlpha(w .. "Border", 0.0)
	end
	return vw, vh
end

function RB.BuildStage1Overlay()
	RB.CreateFullWindowStageBase(0.06)
	RB.BuildStageBanner("Stage 1/3: ウインドウ全体 ベースライン通常描画テスト (3.0秒)", { r = 148, g = 232, b = 188 })
end

function RB.BuildStage2Overlay()
	local vw, vh = RB.CreateFullWindowStageBase(0.38)
	local w = RB.STAGE_WIN_NAME
	local pool = RB.STAGE2_VFX_POOL
	local poolLen = #pool
	local tints = RB.ELEMENTAL_TINTS
	local tintLen = #tints

	-- 1) 380-Layer Full-Window Magic Circle & Aura Overdraw (160..380px, edge-to-edge + corners!)
	RB.Stage2Meta = {}
	local gridCols, gridRows = 16, 10
	for i = 1, RB.SPRITE_CNT do
		local sp = w .. "Sp" .. tostring(i)
		CreateWindowFromTemplate(sp, "ArtemisFieldSpriteTemplate", w)
		if DoesWindowNameExist(sp) then
			WindowSetHandleInput(sp, false)
			local entry = pool[((i - 1) % poolLen) + 1]
			local tint = entry.tintable and tints[((i - 1) % tintLen) + 1] or nil
			local baseSz = 160 + ((i * 31) % 221)
			local dir = ((i % 2) == 0) and 1.0 or -1.0
			local isGridLayer = (i > 220) -- 220 wide-orbit layers + 160 full-screen corner/edge coverage layers
			local gIdx = i - 221
			local gCol = (gIdx >= 0) and (gIdx % gridCols) or 0
			local gRow = (gIdx >= 0) and (math.floor(gIdx / gridCols) % gridRows) or 0
			local meta = {
				sp       = sp,
				tex      = entry.tex,
				aspect   = entry.aspect or 1.0,
				tint     = tint,
				isGrid   = isGridLayer,
				gx       = (gCol + 0.5) / gridCols,
				gy       = (gRow + 0.5) / gridRows,
				rScale   = 0.14 + ((i % 19) / 19.0) * 0.90,
				phase    = i * 0.37,
				angSpd   = (1.30 + (i % 7) * 0.24) * dir,
				yFreq    = 1.12 + ((i % 5) * 0.08),
				baseSz   = baseSz,
				fps      = 12 + (i % 13),
				frameOff = (i * 3) % 16,
			}
			RB.Stage2Meta[i] = meta
			local tr, tg, tb = tint and tint.r or 255, tint and tint.g or 255, tint and tint.b or 255
			ApplyBenchVfxFrame(sp, meta.tex, meta.frameOff, baseSz, baseSz * meta.aspect, tr, tg, tb, 0.30)
		end
	end

	-- 2) BUG-271: 36-Layer Full-Screen 9-Epicenter Giant Earthquake (EQ) Hero Overdraw (480..1060px, zero extra VRAM!)
	local eqEpicenters = {
		{ fx = 0.50, fy = 0.50 }, -- 1: Center
		{ fx = 0.08, fy = 0.12 }, -- 2: Top-Left corner
		{ fx = 0.92, fy = 0.12 }, -- 3: Top-Right corner
		{ fx = 0.08, fy = 0.88 }, -- 4: Bottom-Left corner
		{ fx = 0.92, fy = 0.88 }, -- 5: Bottom-Right corner
		{ fx = 0.50, fy = 0.10 }, -- 6: Top-Center
		{ fx = 0.50, fy = 0.90 }, -- 7: Bottom-Center
		{ fx = 0.08, fy = 0.50 }, -- 8: Left-Center
		{ fx = 0.92, fy = 0.50 }, -- 9: Right-Center
	}
	local eqSpecs = {
		-- 4 Giant Summoning Circles (560..920px)
		{ kind = "circle", tex = "artemis_eq_charge_circle", ep = 1, minSz = 620, maxSz = 920, cyc = 1.40, ph = 0.00, baseA = 0.72 },
		{ kind = "circle", tex = "artemis_eq_charge_circle", ep = 1, minSz = 560, maxSz = 840, cyc = 1.75, ph = 0.50, baseA = 0.56 },
		{ kind = "circle", tex = "artemis_eq_charge_circle", ep = 8, minSz = 560, maxSz = 780, cyc = 1.60, ph = 0.25, baseA = 0.50 },
		{ kind = "circle", tex = "artemis_eq_charge_circle", ep = 9, minSz = 560, maxSz = 780, cyc = 1.60, ph = 0.75, baseA = 0.50 },
		-- 5 Converging Earth Charge Streams (500..820px, center + 4 corners)
		{ kind = "stream", tex = "artemis_eq_charge_stream", ep = 1, minSz = 560, maxSz = 820, cyc = 1.10, ph = 0.00, baseA = 0.70 },
		{ kind = "stream", tex = "artemis_eq_charge_stream", ep = 2, minSz = 500, maxSz = 720, cyc = 1.25, ph = 0.20, baseA = 0.54 },
		{ kind = "stream", tex = "artemis_eq_charge_stream", ep = 3, minSz = 500, maxSz = 720, cyc = 1.25, ph = 0.45, baseA = 0.54 },
		{ kind = "stream", tex = "artemis_eq_charge_stream", ep = 4, minSz = 500, maxSz = 720, cyc = 1.25, ph = 0.70, baseA = 0.54 },
		{ kind = "stream", tex = "artemis_eq_charge_stream", ep = 5, minSz = 500, maxSz = 720, cyc = 1.25, ph = 0.90, baseA = 0.54 },
		-- 5 Tectonic Pillar Cages (480..780px, center + 4 sides)
		{ kind = "pillar", tex = "artemis_eq_pillar_cage",   ep = 1, minSz = 540, maxSz = 780, cyc = 1.30, ph = 0.10, baseA = 0.74 },
		{ kind = "pillar", tex = "artemis_eq_pillar_cage",   ep = 6, minSz = 480, maxSz = 680, cyc = 1.40, ph = 0.30, baseA = 0.56 },
		{ kind = "pillar", tex = "artemis_eq_pillar_cage",   ep = 7, minSz = 480, maxSz = 680, cyc = 1.40, ph = 0.55, baseA = 0.56 },
		{ kind = "pillar", tex = "artemis_eq_pillar_cage",   ep = 8, minSz = 480, maxSz = 680, cyc = 1.45, ph = 0.75, baseA = 0.56 },
		{ kind = "pillar", tex = "artemis_eq_pillar_cage",   ep = 9, minSz = 480, maxSz = 680, cyc = 1.45, ph = 0.95, baseA = 0.56 },
		-- 13 Staggered Giant Fissure Shockwaves (520..1060px across ALL 9 epicenters!)
		{ kind = "shock",  tex = "artemis_eq_shockwave",     ep = 1, minSz = 560, maxSz = 1060, cyc = 0.92, ph = 0.00, baseA = 0.88 },
		{ kind = "shock",  tex = "artemis_eq_shockwave",     ep = 1, minSz = 520, maxSz = 1020, cyc = 0.92, ph = 0.50, baseA = 0.84 },
		{ kind = "shock",  tex = "artemis_eq_shockwave",     ep = 2, minSz = 520, maxSz = 920,  cyc = 1.00, ph = 0.10, baseA = 0.78 },
		{ kind = "shock",  tex = "artemis_eq_shockwave",     ep = 3, minSz = 520, maxSz = 920,  cyc = 1.00, ph = 0.25, baseA = 0.78 },
		{ kind = "shock",  tex = "artemis_eq_shockwave",     ep = 4, minSz = 520, maxSz = 920,  cyc = 1.00, ph = 0.40, baseA = 0.78 },
		{ kind = "shock",  tex = "artemis_eq_shockwave",     ep = 5, minSz = 520, maxSz = 920,  cyc = 1.00, ph = 0.55, baseA = 0.78 },
		{ kind = "shock",  tex = "artemis_eq_shockwave",     ep = 6, minSz = 520, maxSz = 900,  cyc = 1.05, ph = 0.70, baseA = 0.76 },
		{ kind = "shock",  tex = "artemis_eq_shockwave",     ep = 7, minSz = 520, maxSz = 900,  cyc = 1.05, ph = 0.85, baseA = 0.76 },
		{ kind = "shock",  tex = "artemis_eq_shockwave",     ep = 8, minSz = 520, maxSz = 900,  cyc = 1.05, ph = 0.18, baseA = 0.76 },
		{ kind = "shock",  tex = "artemis_eq_shockwave",     ep = 9, minSz = 520, maxSz = 900,  cyc = 1.05, ph = 0.62, baseA = 0.76 },
		{ kind = "shock",  tex = "artemis_eq_shockwave",     ep = 1, minSz = 600, maxSz = 1060, cyc = 1.18, ph = 0.28, baseA = 0.70 },
		{ kind = "shock",  tex = "artemis_eq_shockwave",     ep = 2, minSz = 520, maxSz = 880,  cyc = 1.15, ph = 0.65, baseA = 0.68 },
		{ kind = "shock",  tex = "artemis_eq_shockwave",     ep = 5, minSz = 520, maxSz = 880,  cyc = 1.15, ph = 0.12, baseA = 0.68 },
		-- 9 Full-Screen Swirling Dust & Debris Overdraw Clouds (540..980px across ALL 9 epicenters!)
		{ kind = "dust",   tex = "artemis_eq_dust_cloud",    ep = 1, minSz = 620, maxSz = 980,  cyc = 1.45, ph = 0.00, baseA = 0.58 },
		{ kind = "dust",   tex = "artemis_eq_dust_cloud",    ep = 2, minSz = 540, maxSz = 860,  cyc = 1.35, ph = 0.12, baseA = 0.50 },
		{ kind = "dust",   tex = "artemis_eq_dust_cloud",    ep = 3, minSz = 540, maxSz = 860,  cyc = 1.35, ph = 0.24, baseA = 0.50 },
		{ kind = "dust",   tex = "artemis_eq_dust_cloud",    ep = 4, minSz = 540, maxSz = 860,  cyc = 1.35, ph = 0.36, baseA = 0.50 },
		{ kind = "dust",   tex = "artemis_eq_dust_cloud",    ep = 5, minSz = 540, maxSz = 860,  cyc = 1.35, ph = 0.48, baseA = 0.50 },
		{ kind = "dust",   tex = "artemis_eq_dust_cloud",    ep = 6, minSz = 540, maxSz = 860,  cyc = 1.40, ph = 0.60, baseA = 0.48 },
		{ kind = "dust",   tex = "artemis_eq_dust_cloud",    ep = 7, minSz = 540, maxSz = 860,  cyc = 1.40, ph = 0.72, baseA = 0.48 },
		{ kind = "dust",   tex = "artemis_eq_dust_cloud",    ep = 8, minSz = 540, maxSz = 860,  cyc = 1.40, ph = 0.84, baseA = 0.48 },
		{ kind = "dust",   tex = "artemis_eq_dust_cloud",    ep = 9, minSz = 540, maxSz = 860,  cyc = 1.40, ph = 0.94, baseA = 0.48 },
	}
	RB.Stage2EqMeta = {}
	for i = 1, #eqSpecs do
		local spec = eqSpecs[i]
		local sp = w .. "Eq" .. tostring(i)
		CreateWindowFromTemplate(sp, "ArtemisFieldSpriteTemplate", w)
		if DoesWindowNameExist(sp) then
			WindowSetHandleInput(sp, false)
			local ep = eqEpicenters[spec.ep] or eqEpicenters[1]
			local meta = {
				sp    = sp,
				kind  = spec.kind,
				tex   = spec.tex,
				fx    = ep.fx,
				fy    = ep.fy,
				minSz = spec.minSz,
				maxSz = spec.maxSz,
				cyc   = spec.cyc,
				ph    = spec.ph,
				baseA = spec.baseA,
			}
			RB.Stage2EqMeta[i] = meta
			ApplyBenchVfxFrame(sp, spec.tex, 0, spec.minSz, spec.minSz, 255, 255, 255, spec.baseA * 0.5)
		end
	end

	-- Create top telemetry banner LAST so it always renders above all 416 sprites
	RB.BuildStageBanner("Stage 2/3: 3D 魔法陣380層＋全画面EQ大地震36層 (計416層 / 3.5秒)", { r = 248, g = 214, b = 112 })
end

function RB.BuildStage3Overlay()
	local vw, vh = RB.CreateFullWindowStageBase(0.42)
	local w = RB.STAGE_WIN_NAME
	local cols, rows = 16, 16
	-- BUG-271: Zero margins so all 256 combat VFX streams span 0..vw x 0..vh edge-to-edge!
	local cellW = vw / cols
	local cellH = vh / rows
	local pool = RB.STAGE3_VFX_POOL
	local poolLen = #pool

	RB.Stage3Meta = {}
	for i = 1, RB.HUD_VFX_CNT do
		local sp = w .. "Fx" .. tostring(i)
		CreateWindowFromTemplate(sp, "ArtemisFieldSpriteTemplate", w)
		if DoesWindowNameExist(sp) then
			WindowSetHandleInput(sp, false)
			local col = (i - 1) % cols
			local row = math.floor((i - 1) / cols)
			local bx = math.floor((col + 0.5) * cellW)
			local by = math.floor((row + 0.5) * cellH)
			local poolOff = (i - 1) % poolLen
			local entry = pool[poolOff + 1]
			local baseSz = 150 + ((i * 31) % 171)
			local meta = {
				sp       = sp,
				bx       = bx,
				by       = by,
				poolOff  = poolOff,
				cycleDur = 0.50 + ((i * 7) % 13) * 0.042,
				phaseOff = ((i * 19) % 100) * 0.01,
				baseSz   = baseSz,
				jitterR  = 22 + (i % 24),
				jFreq    = 2.6 + (i % 5) * 0.45,
			}
			RB.Stage3Meta[i] = meta
			ApplyBenchVfxFrame(sp, entry.tex, 0, baseSz, baseSz * (entry.aspect or 1.0), 255, 255, 255, 0.70)
		end
	end

	-- Create top telemetry banner LAST so it always renders above all 256 sprites
	RB.BuildStageBanner("Stage 3/3: 全画面 戦闘VFX 256系統乱舞＋CPU 45,000回高負荷 (3.5秒)", { r = 118, g = 216, b = 255 })
end

function RB.AnimateStage2(t)
	local w = RB.STAGE_WIN_NAME
	local metas = RB.Stage2Meta
	if not metas or not DoesWindowNameExist(w) then return end
	local vw = RB.StageW or 1280
	local vh = RB.StageH or 720
	local cx = vw * 0.50
	local cy = vh * 0.50
	local radX = vw * 0.58
	local radY = vh * 0.56
	local gridSwirlX = vw * 0.10
	local gridSwirlY = vh * 0.10
	local sin, cos = math.sin, math.cos
	for i = 1, RB.SPRITE_CNT do
		local m = metas[i]
		if m and DoesWindowNameExist(m.sp) then
			local ph = m.phase + t * m.angSpd
			local pulse = 0.84 + 0.30 * (0.5 + 0.5 * sin(ph * 1.65))
			local dynW = m.baseSz * pulse
			local dynH = dynW * m.aspect
			local frameIdx = (m.frameOff + math.floor(t * m.fps)) % 16
			local alpha = 0.20 + 0.38 * (0.5 + 0.5 * sin(ph * 1.45))
			local tr, tg, tb
			if m.tint then
				tr, tg, tb = m.tint.r, m.tint.g, m.tint.b
			else
				local lum = math.floor(236 + 19 * (0.5 + 0.5 * sin(ph * 1.3)))
				tr, tg, tb = lum, lum, lum
			end
			local ew, eh = ApplyBenchVfxFrame(m.sp, m.tex, frameIdx, dynW, dynH, tr, tg, tb, alpha)
			local rx, ry
			if m.isGrid then
				rx = math.floor(vw * m.gx + cos(ph) * gridSwirlX - (ew or dynW) * 0.5)
				ry = math.floor(vh * m.gy + sin(ph * m.yFreq) * gridSwirlY - (eh or dynH) * 0.5)
			else
				rx = math.floor(cx + cos(ph) * radX * m.rScale - (ew or dynW) * 0.5)
				ry = math.floor(cy + sin(ph * m.yFreq + i * 0.09) * radY * m.rScale - (eh or dynH) * 0.5)
			end
			WindowClearAnchors(m.sp)
			WindowAddAnchor(m.sp, "topleft", w, "topleft", rx, ry)
		end
	end

	-- BUG-271: Animate 36-Layer Full-Screen 9-Epicenter Giant Earthquake (EQ) Hero Showcase
	local eqMetas = RB.Stage2EqMeta
	if eqMetas then
		local shakeX = math.floor(sin(t * 42.0) * 7.0)
		local shakeY = math.floor(cos(t * 37.0) * 5.5)
		for i = 1, #eqMetas do
			local m = eqMetas[i]
			if m and DoesWindowNameExist(m.sp) then
				local rawCyc = (t / m.cyc) + m.ph
				local prog = rawCyc - math.floor(rawCyc)
				local frameIdx = math.min(15, math.floor(prog * 16))
				local dynSz, alpha
				if m.kind == "shock" then
					dynSz = m.minSz + (m.maxSz - m.minSz) * (prog ^ 0.72)
					if prog < 0.14 then
						alpha = m.baseA * (0.35 + (prog / 0.14) * 0.65)
					elseif prog > 0.68 then
						alpha = m.baseA * math.max(0.08, 1.0 - ((prog - 0.68) / 0.32) * 0.92)
					else
						alpha = m.baseA
					end
				elseif m.kind == "dust" then
					dynSz = m.minSz + (m.maxSz - m.minSz) * (0.25 + 0.75 * prog)
					alpha = m.baseA * (0.55 + 0.45 * sin(prog * 3.14159))
				else
					local pWave = 0.5 + 0.5 * sin((t * 3.2 + m.ph * 6.283))
					dynSz = m.minSz + (m.maxSz - m.minSz) * pWave
					alpha = m.baseA * (0.68 + 0.32 * pWave)
				end
				local ew, eh = ApplyBenchVfxFrame(m.sp, m.tex, frameIdx, dynSz, dynSz, 255, 255, 255, alpha)
				local rx = math.floor(vw * m.fx + shakeX - (ew or dynSz) * 0.5)
				local ry = math.floor(vh * m.fy + shakeY - (eh or dynSz) * 0.5)
				WindowClearAnchors(m.sp)
				WindowAddAnchor(m.sp, "topleft", w, "topleft", rx, ry)
			end
		end
	end
end

function RB.RunStage3Work(t)
	local w = RB.STAGE_WIN_NAME
	local t0 = (os and os.clock) and os.clock() or nil
	local acc = 0
	local sin, cos = math.sin, math.cos
	-- Heavy CPU/Lua workload simulating 50-player raid OPL parsing, target sorting & combat updates
	for k = 1, RB.CPU_OPS_PF do
		acc = acc + sin(k * 0.017 + t) * cos(k * 0.013 - t * 0.5)
	end
	local metas = RB.Stage3Meta
	if metas and DoesWindowNameExist(w) then
		local pool = RB.STAGE3_VFX_POOL
		local poolLen = #pool
		for i = 1, RB.HUD_VFX_CNT do
			local m = metas[i]
			if m and DoesWindowNameExist(m.sp) then
				local rawCyc = (t / m.cycleDur) + m.phaseOff
				local cycIdx = math.floor(rawCyc)
				local prog = rawCyc - cycIdx
				local entry = pool[((m.poolOff + cycIdx * 3) % poolLen) + 1]
				local frameIdx = math.min(15, math.floor(prog * 16))
				local scaleEnv = 0.78 + prog * 0.42
				local alpha
				if prog < 0.16 then
					alpha = 0.25 + (prog / 0.16) * 0.65
				elseif prog > 0.72 then
					alpha = 0.90 * (1.0 - ((prog - 0.72) / 0.28) * 0.82)
				else
					alpha = 0.90
				end
				local dynW = m.baseSz * scaleEnv
				local dynH = dynW * (entry.aspect or 1.0)
				local ew, eh = ApplyBenchVfxFrame(m.sp, entry.tex, frameIdx, dynW, dynH, 255, 255, 255, alpha)
				local jx = math.floor(cos(t * m.jFreq + i * 1.1) * m.jitterR)
				local jy = math.floor(sin(t * m.jFreq * 0.85 + i * 0.9) * (m.jitterR * 0.75))
				local rx = math.floor(m.bx + jx - (ew or dynW) * 0.5)
				local ry = math.floor(m.by + jy - (eh or dynH) * 0.5)
				WindowClearAnchors(m.sp)
				WindowAddAnchor(m.sp, "topleft", w, "topleft", rx, ry)
			end
		end
	end
	local workMs = 0
	if t0 and os and os.clock then
		workMs = math.max(0.01, (os.clock() - t0) * 1000.0)
		RB.Stage3WorkMs[#RB.Stage3WorkMs + 1] = workMs
	end
	RB.Stage3Ops = RB.Stage3Ops + RB.CPU_OPS_PF + RB.HUD_VFX_CNT
	RB.Stage3Frames = RB.Stage3Frames + 1
	return acc
end

----------------------------------------------------------------
-- 4. Metrics Calculation & Composite Score Engine
----------------------------------------------------------------
local function ComputeStageStats(dts)
	local n = #dts
	if n <= 0 then
		return { frames = 0, avgFps = 0, low1Fps = 0, avgMs = 0, maxMs = 0, spikes = 0 }
	end
	local sorted = {}
	local sumDt = 0
	local spikes = 0
	local maxDt = 0
	for i = 1, n do
		local d = dts[i]
		sorted[i] = d
		sumDt = sumDt + d
		if d > maxDt then maxDt = d end
		if d > 0.0334 then spikes = spikes + 1 end -- > 33.4ms (< 30fps hitch)
	end
	table.sort(sorted)
	local avgDt = sumDt / n
	local avgFps = (avgDt > 0.0001) and (1.0 / avgDt) or 0
	-- 1% Low = average of slowest 1% frames (at least 1 frame)
	local slowCount = math.max(1, math.ceil(n * 0.01))
	local slowSum = 0
	for i = n - slowCount + 1, n do
		slowSum = slowSum + sorted[i]
	end
	local low1Dt = slowSum / slowCount
	local low1Fps = (low1Dt > 0.0001) and (1.0 / low1Dt) or 0
	return {
		frames  = n,
		avgFps  = avgFps,
		low1Fps = low1Fps,
		avgMs   = avgDt * 1000.0,
		maxMs   = maxDt * 1000.0,
		spikes  = spikes,
	}
end

function RB.FinalizeBenchmark()
	RB.Running = false
	RB.Stage = 0
	if Artemis.Scheduler and Artemis.Scheduler.Unregister then
		Artemis.Scheduler.Unregister("ArtemisRenderBenchmarkTick")
	end
	RB.DestroyStageOverlay()
	pcall(collectgarbage, "step", 200)

	local s1 = ComputeStageStats(RB.StageDts[1])
	local s2 = ComputeStageStats(RB.StageDts[2])
	local s3 = ComputeStageStats(RB.StageDts[3])

	-- Pure intra-frame CPU/Lua work time (independent of 60fps VSync cap!)
	local avgWorkMs = 0
	if #RB.Stage3WorkMs > 0 then
		local sumW = 0
		for i = 1, #RB.Stage3WorkMs do sumW = sumW + RB.Stage3WorkMs[i] end
		avgWorkMs = sumW / #RB.Stage3WorkMs
	else
		avgWorkMs = math.max(0.5, s3.avgMs * 0.35)
	end

	local env = RB.CollectEnvironment()

	-- Detect 60fps ceiling / VSync or framerateMax cap
	local capped60 = (s1.avgFps >= 52.0 and s1.avgFps <= 63.5) and (env.vsyncOn or (tonumber(env.fpsCap) or 60) <= 60 or s1.maxMs < 28.0)

	-- BUG-271 v4 Calibrated Extreme-Load Composite Score (0 .. 10000 pt):
	-- 1) Combined Stage 2 (416-layer Full-Screen GPU+EQ) & Stage 3 (256-VFX+CPU) FPS & 1% Low (up to 6000 pt)
	local effAvgFps  = s2.avgFps * 0.55 + s3.avgFps * 0.45
	local effLow1Fps = s2.low1Fps * 0.55 + s3.low1Fps * 0.45
	local fpsPart = math.min(3200, effAvgFps * 30.0) + math.min(2800, effLow1Fps * 34.0)
	-- 2) Frame Stability / Hitch Resistance (up to 1500 pt)
	local totalSpikes = s1.spikes + s2.spikes + s3.spikes
	local stabPart = math.max(0, 1500 - totalSpikes * 60)
	-- 3) Heavy Intra-frame CPU/VFX Throughput (45,000 ops + 256 VFX; independent of 60fps cap! up to 2500 pt)
	local cpuPart = math.min(2500, math.floor(3300.0 / (1.0 + avgWorkMs * 0.048)))

	local score = math.floor(fpsPart + stabPart + cpuPart + 0.5)
	local rank
	if score >= 8800 then
		rank = "S+"
	elseif score >= 7600 then
		rank = "S"
	elseif score >= 6200 then
		rank = "A"
	elseif score >= 4800 then
		rank = "B"
	elseif score >= 3400 then
		rank = "C"
	else
		rank = "D"
	end

	RB.PrevResult = RB.LoadPrevResult()
	RB.LastResult = {
		score      = score,
		rank       = rank,
		capped60   = capped60,
		avgWorkMs  = avgWorkMs,
		env        = env,
		s1         = s1,
		s2         = s2,
		s3         = s3,
	}
	RB.SaveLastResult(RB.LastResult)
	RB.RestoreHubAfterBench()
	RB.RefreshBenchPage()

	RB.PrintChat(string.format("[描画測定] 完了! スコア: %d pt (Rank %s) | %s", score, rank, env.driverApi))
end

function RB.OnTick(timePassed)
	if not RB.Running then return end
	local dt = tonumber(timePassed) or 0
	if dt <= 0 or dt > 0.5 then dt = 0.016 end

	RB.StageElapsed = RB.StageElapsed + dt
	RB.TotalElapsed = RB.TotalElapsed + dt

	if RB.Stage == 1 then
		-- Skip very first warmup frame
		if RB.StageElapsed > 0.08 then
			RB.StageDts[1][#RB.StageDts[1] + 1] = dt
		end
		if RB.StageElapsed >= RB.STAGE1_DUR then
			RB.Stage = 2
			RB.StageElapsed = 0
			RB.BuildStage2Overlay()
		end
	elseif RB.Stage == 2 then
		RB.AnimateStage2(RB.StageElapsed)
		if RB.StageElapsed > 0.08 then
			RB.StageDts[2][#RB.StageDts[2] + 1] = dt
		end
		if RB.StageElapsed >= RB.STAGE2_DUR then
			RB.Stage = 3
			RB.StageElapsed = 0
			RB.BuildStage3Overlay()
		end
	elseif RB.Stage == 3 then
		RB.RunStage3Work(RB.StageElapsed)
		if RB.StageElapsed > 0.08 then
			RB.StageDts[3][#RB.StageDts[3] + 1] = dt
		end
		if RB.StageElapsed >= RB.STAGE3_DUR then
			RB.FinalizeBenchmark()
			return
		end
	end

	RB.UpdateLiveProgressUI()
end

function RB.RestoreHubAfterBench()
	if RB._HidHubForBench and Artemis and Artemis.Entertainment and Artemis.Entertainment.OpenTab then
		RB._HidHubForBench = false
		Artemis.Entertainment.OpenTab("bench")
	end
end

function RB.StartBenchmark()
	if RB.Running then
		RB.CancelBenchmark()
		return
	end
	RB.Running      = true
	RB.Stage        = 1
	RB.StageElapsed = 0
	RB.TotalElapsed = 0
	RB.StageDts     = { {}, {}, {} }
	RB.Stage3WorkMs = {}
	RB.Stage3Ops    = 0
	RB.Stage3Frames = 0
	RB.DestroyStageOverlay()

	-- Temporarily hide Tools Hub so the entire client window is tested unobstructed
	local hubWin = (Artemis and Artemis.Entertainment and Artemis.Entertainment.WindowName) or "ArtemisEntertainmentHub"
	if DoesWindowNameExist(hubWin) and WindowGetShowing(hubWin) then
		RB._HidHubForBench = true
		WindowSetShowing(hubWin, false)
	else
		RB._HidHubForBench = false
	end

	RB.BuildStage1Overlay()

	if Artemis.Scheduler and Artemis.Scheduler.Register then
		Artemis.Scheduler.Register("ArtemisRenderBenchmarkTick", "frame", RB.OnTick)
	end
end

function RB.CancelBenchmark()
	RB.Running = false
	RB.Stage = 0
	if Artemis.Scheduler and Artemis.Scheduler.Unregister then
		Artemis.Scheduler.Unregister("ArtemisRenderBenchmarkTick")
	end
	RB.DestroyStageOverlay()
	RB.RestoreHubAfterBench()
	RB.RefreshBenchPage()
end

function RB.OutputResultToChat()
	local r = RB.LastResult
	local page = RB.PageName
	local UI = Artemis and Artemis.UI
	if not r then
		RB.PrintChat("[描画測定] まだ測定結果がありません。先に [▶ 10秒テスト開始] を押してください。")
		if UI and page and DoesWindowNameExist(page .. "StatusLbl") then
			UI.SetText(page .. "StatusLbl", "未測定のため出力なし")
		end
		return
	end
	local lines = {
		"=== [UO_Artemis 描画ベンチマーク結果] ===",
		string.format("総合スコア: %d pt [Rank %s] | 描画: %s (%s / %s)", r.score, r.rank, r.env.driverApi, r.env.presentMode, r.env.resStr),
		string.format("CPU: %s", r.env.cpuLine),
		string.format("GPU: %s", r.env.gpuLine),
		string.format("Stage1(通常): 平均 %.1ffps (1%%Low %.1f) | Stage2(魔法陣380+EQ36): 平均 %.1ffps (1%%Low %.1f / スパイク %d)", r.s1.avgFps, r.s1.low1Fps, r.s2.avgFps, r.s2.low1Fps, r.s2.spikes),
		string.format("Stage3(戦闘VFX256+CPU45k): 平均 %.1ffps (1%%Low %.1f) | 1F実処理時間 %.2fms", r.s3.avgFps, r.s3.low1Fps, r.avgWorkMs),
	}
	for i = 1, #lines do
		RB.PrintChat(lines[i])
	end
	if UI and page and DoesWindowNameExist(page .. "StatusLbl") then
		UI.SetText(page .. "StatusLbl", "チャットへ結果を出力しました")
	end
end

function RB.ClearSavedHistory()
	RB.PrevResult = nil
	RB.LastResult = nil
	if Interface and Interface.SaveString then
		pcall(Interface.SaveString, RB.SAVE_LAST_KEY, "")
	end
	RB.RefreshBenchPage()
	local page = RB.PageName
	local UI = Artemis and Artemis.UI
	if UI and page and DoesWindowNameExist(page .. "StatusLbl") then
		UI.SetText(page .. "StatusLbl", "測定履歴をクリアしました")
	end
	if UI and page and DoesWindowNameExist(page .. "Stage1Lbl") then
		UI.SetText(page .. "Stage1Lbl", "Stage 1 (通常描画 3.0s)        : 未測定")
		UI.SetText(page .. "Stage2Lbl", "Stage 2 (魔法陣380+EQ36 3.5s) : 未測定")
		UI.SetText(page .. "Stage3Lbl", "Stage 3 (戦闘VFX256+CPU 3.5s) : 未測定")
	end
	RB.PrintChat("[描画測定] 測定結果および前回比較用の履歴をクリアしました。")
end

function RB.ApplyEngineSettings()
	if Login and type(Login.org_UserSettingsChanged) == "function" then
		pcall(Login.org_UserSettingsChanged)
	elseif type(UserSettingsChanged) == "function" then
		pcall(UserSettingsChanged)
	end
end

function RB.ToggleVSync()
	if not (SystemData and SystemData.Settings and SystemData.Settings.Resolution) then return end
	local nextVal = not (SystemData.Settings.Resolution.enableVSync == true)
	SystemData.Settings.Resolution.enableVSync = nextVal
	RB.ApplyEngineSettings()
	if RB.LastResult and RB.LastResult.env then
		RB.LastResult.env = RB.CollectEnvironment()
	end
	RB.RefreshBenchPage()
	RB.PrintChat(string.format("[描画測定] VSync（垂直同期）を %s へ即時切替しました（再起動不要）", nextVal and "ON" or "OFF"))
end

function RB.CycleFpsCap()
	if not (SystemData and SystemData.Settings and SystemData.Settings.Resolution) then return end
	local cur = tonumber(SystemData.Settings.Resolution.framerateMax) or 60
	local nextCap = (cur < 100) and 120 or ((cur < 180) and 200 or 60)
	SystemData.Settings.Resolution.framerateMax = nextCap
	RB.ApplyEngineSettings()
	if RB.LastResult and RB.LastResult.env then
		RB.LastResult.env = RB.CollectEnvironment()
	end
	RB.RefreshBenchPage()
	RB.PrintChat(string.format("[描画測定] FPS上限を %d fps へ即時変更しました（再起動不要）", nextCap))
end

----------------------------------------------------------------
-- 5. Tools Hub Tab UI ("⚡ 描画測定", 612 x 378)
----------------------------------------------------------------
function RB.BuildBenchPage(page)
	local UI = Artemis and Artemis.UI
	if not UI or not page then return end
	RB.PageName = page

	-- Row 1: Action Buttons + Instant VSync / FPS Cap Toggles (Zero Restart Required)
	UI.CreateButton(page, page .. "BtnRun", {
		text      = "▶ 10秒テスト開始",
		x         = 10,
		y         = 8,
		width     = 166,
		height    = 28,
		fontScale = 0.78,
		style     = "primary",
		tooltip   = "【10秒・ウインドウ全面 3D VFX 極限ベンチマーク v4 内容】\n・Stage 1 (3.0秒): 通常フィールド描画のベースライン計測\n・Stage 2 (3.5秒): ウインドウ全域に3D魔法陣・オーラ380層＋全画面9拠点大型EQ(大地震)36層（計416層）を連続炸裂させる極限 GPU オーバードローテスト\n・Stage 3 (3.5秒): ウインドウ全面16×16の3D戦闘エフェクト256系統連続炸裂＋毎フレーム45,000回演算の CPU/VFX 極限負荷テスト\n※テスト中はツール窓を自動退避します（右クリックで途中中止可）",
		onClick   = function()
			RB.StartBenchmark()
		end,
	})
	UI.CreateButton(page, page .. "BtnChat", {
		text      = "チャット出力",
		x         = 182,
		y         = 8,
		width     = 100,
		height    = 28,
		fontScale = 0.74,
		style     = "default",
		tooltip   = "最新の測定結果と環境情報をシステムチャットへ出力します",
		onClick   = function()
			RB.OutputResultToChat()
		end,
	})
	UI.CreateButton(page, page .. "BtnClear", {
		text      = "履歴クリア",
		x         = 288,
		y         = 8,
		width     = 82,
		height    = 28,
		fontScale = 0.72,
		style     = "default",
		tooltip   = "前回比較用の保存スコアを消去します",
		onClick   = function()
			RB.ClearSavedHistory()
		end,
	})
	UI.CreateButton(page, page .. "BtnVSync", {
		text      = "VSync: OFF",
		x         = 378,
		y         = 8,
		width     = 108,
		height    = 28,
		fontScale = 0.74,
		style     = "default",
		tooltip   = "VSync（垂直同期）を ON / OFF 切替します（※PC内の全UOアカウント・全キャラ共通の UserSettings.xml に保存／他Windowsアプリには非影響）",
		onClick   = function()
			RB.ToggleVSync()
		end,
	})
	UI.CreateButton(page, page .. "BtnFpsCap", {
		text      = "上限: 60fps",
		x         = 492,
		y         = 8,
		width     = 110,
		height    = 28,
		fontScale = 0.74,
		style     = "default",
		tooltip   = "最大FPS上限を 60 -> 120 -> 200 fps で即時切替します（※PC内の全UOアカウント・全キャラ共通の UserSettings.xml に保存／他Windowsアプリには非影響）",
		onClick   = function()
			RB.CycleFpsCap()
		end,
	})

	-- Slim Progress Bar (y = 40)
	UI.CreateCard(page, page .. "ProgBG", {
		x = 10, y = 40, width = 592, height = 5,
		bg = { r = 18, g = 24, b = 36, a = 0.95 },
		border = { r = 56, g = 74, b = 104, a = 0.85 },
	})
	CreateWindowFromTemplate(page .. "ProgFill", "ArtemisSolidRectTemplate", page)
	if DoesWindowNameExist(page .. "ProgFill") then
		WindowSetDimensions(page .. "ProgFill", 1, 3)
		UI.Anchor(page .. "ProgFill", "topleft", page, "topleft", 11, 41)
		WindowSetTintColor(page .. "ProgFill", 56, 189, 248)
		WindowSetShowing(page .. "ProgFill", false)
	end

	-- Card 1: Hardware & Driver Environment (y = 50, h = 76)
	UI.CreateCard(page, page .. "EnvCard", {
		x = 10, y = 50, width = 592, height = 76,
		bg = { r = 14, g = 20, b = 32, a = 0.90 },
		border = { r = 64, g = 86, b = 118, a = 0.80 },
	})
	UI.CreateLabel(page, page .. "EnvTitle", {
		text      = "■ 現在の描画ドライバ・ハードウェア環境",
		x         = 18, y = 54, width = 330, height = 16,
		fontScale = 0.72,
		color     = { r = 148, g = 196, b = 242 },
	})
	UI.CreateLabel(page, page .. "StatusLbl", {
		text      = "待機中（10秒で測定完了）",
		x         = 350, y = 54, width = 244, height = 16,
		align     = "right",
		fontScale = 0.70,
		color     = { r = 172, g = 212, b = 242 },
	})
	UI.CreateLabel(page, page .. "EnvDrv", {
		text      = "描画ドライバ : -",
		x         = 18, y = 72, width = 576, height = 16,
		fontScale = 0.72,
		color     = { r = 242, g = 236, b = 212 },
	})
	UI.CreateLabel(page, page .. "EnvCpu", {
		text      = "CPU          : -",
		x         = 18, y = 90, width = 576, height = 16,
		fontScale = 0.72,
		color     = { r = 216, g = 230, b = 245 },
	})
	UI.CreateLabel(page, page .. "EnvGpu", {
		text      = "GPU          : -",
		x         = 18, y = 108, width = 576, height = 16,
		fontScale = 0.72,
		color     = { r = 216, g = 230, b = 245 },
	})

	-- Card 2: Score & 3-Stage Breakdown (y = 132, h = 132)
	UI.CreateCard(page, page .. "ScoreCard", {
		x = 10, y = 132, width = 592, height = 132,
		bg = { r = 14, g = 20, b = 32, a = 0.90 },
		border = { r = 74, g = 98, b = 132, a = 0.85 },
	})
	UI.CreateLabel(page, page .. "ScoreMain", {
		text      = "総合スコア : --- pt  [未測定]",
		x         = 18, y = 139, width = 340, height = 24,
		fontScale = 0.92,
		color     = { r = 248, g = 214, b = 104 },
	})
	UI.CreateLabel(page, page .. "ScoreDiff", {
		text      = "前回比較 : -",
		x         = 360, y = 143, width = 234, height = 20,
		align     = "right",
		fontScale = 0.72,
		color     = { r = 140, g = 235, b = 175 },
	})
	UI.CreateDivider(page, page .. "ScoreDiv", {
		x = 18, y = 168, width = 576, height = 1,
		color = { r = 64, g = 84, b = 114, a = 0.75 },
	})
	UI.CreateLabel(page, page .. "Stage1Lbl", {
		text      = "Stage 1 (通常描画 3.0s)        : 未測定",
		x         = 18, y = 176, width = 576, height = 20,
		fontScale = 0.70,
		color     = { r = 224, g = 234, b = 246 },
	})
	UI.CreateLabel(page, page .. "Stage2Lbl", {
		text      = "Stage 2 (魔法陣380+EQ36 3.5s) : 未測定",
		x         = 18, y = 202, width = 576, height = 20,
		fontScale = 0.70,
		color     = { r = 224, g = 234, b = 246 },
	})
	UI.CreateLabel(page, page .. "Stage3Lbl", {
		text      = "Stage 3 (戦闘VFX256+CPU 3.5s) : 未測定",
		x         = 18, y = 228, width = 576, height = 20,
		fontScale = 0.70,
		color     = { r = 224, g = 234, b = 246 },
	})

	-- Card 3: VSync / 60fps Cap Explanation Box (y = 270, h = 98)
	UI.CreateCard(page, page .. "GuideCard", {
		x = 10, y = 270, width = 592, height = 98,
		bg = { r = 18, g = 25, b = 38, a = 0.88 },
		border = { r = 82, g = 104, b = 136, a = 0.75 },
	})
	UI.CreateLabel(page, page .. "GuideTitle", {
		text      = "■ 性能診断コメント（測定結果の分析・改善アドバイス）",
		x         = 18, y = 275, width = 576, height = 18,
		fontScale = 0.72,
		color     = { r = 138, g = 206, b = 250 },
	})
	UI.CreateLabel(page, page .. "GuideBody", {
		text      = "[▶ 10秒テスト開始] を押すと、画面全体で3段階の高負荷テストを実行し、ここに具体的な性能診断を表示します。\n・VSync ON や FPS上限60 のままでも「落ち込み耐性(1% Low)」と「1F実処理時間(ms)」から余力を評価します。\n・PC本来の最大FPSを測りたい場合は、上の [VSync:OFF]・[上限:200fps] にしてから測定してください。",
		x         = 18, y = 295, width = 576, height = 68,
		fontScale = 0.68,
		wordWrap  = true,
		color     = { r = 204, g = 216, b = 232 },
	})

	RB.RefreshBenchPage()
end

function RB.UpdateLiveProgressUI()
	local UI = Artemis and Artemis.UI
	if not UI then return end
	local pct = math.max(0.0, math.min(1.0, RB.TotalElapsed / RB.TOTAL_DUR))
	local rem = math.max(0.0, RB.TOTAL_DUR - RB.TotalElapsed)
	local dts = RB.StageDts[RB.Stage]
	local curFps = 0
	if dts and #dts > 0 and dts[#dts] > 0.0001 then
		curFps = 1.0 / dts[#dts]
	end
	local w = RB.STAGE_WIN_NAME
	if DoesWindowNameExist(w .. "LiveSub") then
		UI.SetText(w .. "LiveSub", string.format("進捗 %d%% | 残り %.1f秒 | 瞬間 %.0f fps （右クリックで中止）", math.floor(pct * 100), rem, curFps))
	end
	local page = RB.PageName
	if page and DoesWindowNameExist(page) then
		local stageNames = {
			[1] = "Stage 1/3 ベースライン測定中...",
			[2] = "Stage 2/3 魔法陣380+EQ36 描画中...",
			[3] = "Stage 3/3 戦闘VFX256+CPU測定中...",
		}
		UI.SetText(page .. "StatusLbl", string.format("%s (%d%%)", stageNames[RB.Stage] or "測定中...", math.floor(pct * 100)))
		if DoesWindowNameExist(page .. "ProgFill") then
			WindowSetShowing(page .. "ProgFill", pct > 0.01)
			WindowSetDimensions(page .. "ProgFill", math.max(2, math.floor(590 * pct)), 3)
		end
	end
end

function RB.RefreshBenchPage()
	local page = RB.PageName
	if not page or not DoesWindowNameExist(page) then return end
	local UI = Artemis and Artemis.UI
	if not UI then return end

	local env = (RB.LastResult and RB.LastResult.env) or RB.CollectEnvironment()

	-- Run button & progress state
	if RB.Running then
		UI.SetButtonStyle(page .. "BtnRun", "danger", "■ テスト中止")
		RB.UpdateLiveProgressUI()
	else
		UI.SetButtonStyle(page .. "BtnRun", "primary", "▶ 10秒テスト開始")
		UI.SetText(page .. "StatusLbl", RB.LastResult and "測定完了（再測定可）" or "待機中（10秒で測定完了）")
		if DoesWindowNameExist(page .. "ProgFill") then
			WindowSetShowing(page .. "ProgFill", RB.LastResult ~= nil)
			WindowSetDimensions(page .. "ProgFill", 590, 3)
		end
	end

	-- Sync Instant VSync & FPS Cap toggle buttons
	if DoesWindowNameExist(page .. "BtnVSync") then
		UI.SetButtonStyle(page .. "BtnVSync", env.vsyncOn and "success" or "default", env.vsyncOn and "VSync: ON" or "VSync: OFF")
	end
	if DoesWindowNameExist(page .. "BtnFpsCap") then
		local cap = tonumber(env.fpsCap) or 60
		UI.SetButtonStyle(page .. "BtnFpsCap", (cap > 60) and "primary" or "default", string.format("上限: %dfps", cap))
	end

	-- Hardware / Driver Card (Explicit Vulkan Status Indicator)
	UI.SetText(page .. "EnvDrv", string.format("Vulkan判定   : %s  |  %s  |  %s", env.vulkanBadge or env.driverApi, env.presentMode, env.resStr))
	if DoesWindowNameExist(page .. "EnvDrv") then
		if env.isVulkan then
			LabelSetTextColor(page .. "EnvDrv", 118, 250, 178)
		else
			LabelSetTextColor(page .. "EnvDrv", 246, 214, 136)
		end
	end
	UI.SetText(page .. "EnvCpu", "CPU          : " .. env.cpuLine .. env.ramLine)
	UI.SetText(page .. "EnvGpu", "GPU          : " .. env.gpuLine)

	-- Score & Stages Card
	local r = RB.LastResult
	if r then
		UI.SetText(page .. "ScoreMain", string.format("総合スコア : %d pt  [Rank %s]", r.score, r.rank))
		local prev = RB.PrevResult
		if prev and prev.score and prev.score > 0 then
			local diffPct = ((r.score - prev.score) / prev.score) * 100.0
			local sign = (diffPct >= 0) and "+" or ""
			local prevShort = string.find(tostring(prev.driverApi or ""), "Vulkan", 1, true) and "Vulkan" or "DX9"
			UI.SetText(page .. "ScoreDiff", string.format("前回(%s)比: %s%.1f%% (%dpt)", prevShort, sign, diffPct, prev.score))
		else
			UI.SetText(page .. "ScoreDiff", "前回比較 : 初回保存済（次回比較可）")
		end

		UI.SetText(page .. "Stage1Lbl", string.format(
			"Stage 1 (通常描画 3.0s)        : 平均 %5.1f fps | 1%% Low %5.1f fps | 平均 %4.1f ms",
			r.s1.avgFps, r.s1.low1Fps, r.s1.avgMs
		))
		UI.SetText(page .. "Stage2Lbl", string.format(
			"Stage 2 (魔法陣380+EQ36 3.5s) : 平均 %5.1f fps | 1%% Low %5.1f fps | カクつき %d回",
			r.s2.avgFps, r.s2.low1Fps, r.s2.spikes
		))
		UI.SetText(page .. "Stage3Lbl", string.format(
			"Stage 3 (戦闘VFX256+CPU 3.5s) : 平均 %5.1f fps | 1%% Low %5.1f fps | 1F処理 %5.2f ms",
			r.s3.avgFps, r.s3.low1Fps, r.avgWorkMs
		))

		-- Personalized Performance Diagnosis & Actionable Advice
		local line1, line2, line3
		if r.score >= 7600 then
			line1 = string.format("【診断: 非常に快適 (Rank %s)】大規模ボス戦・大量3Dエフェクト時でも高いフレーム維持力があります。", r.rank)
		elseif r.score >= 6200 then
			line1 = string.format("【診断: 快適 (Rank %s)】通常〜中規模戦は非常に滑らかですが、超密集戦ではややFPSが低下します。", r.rank)
		elseif r.score >= 4800 then
			line1 = string.format("【診断: 実用レベル (Rank %s)】通常プレイは問題ありませんが、高負荷3Dオーバードロー時に落ち込みが出ます。", r.rank)
		else
			line1 = string.format("【診断: 負荷高め (Rank %s)】3D魔法陣・戦闘エフェクト大量同時描画時に処理落ちしやすい状態です。", r.rank)
		end

		local s1Base = math.max(1.0, r.s1.avgFps)
		local dropPct = math.max(0, math.floor((1.0 - (r.s2.avgFps / s1Base)) * 100 + 0.5))
		if r.s2.low1Fps < 30.0 then
			line2 = string.format("・瞬間低下(1%% Low %.1ffps / 3D描画負荷で-%d%%)：混戦時に一瞬カクつきやすい状態です（CPU実処理 %.2fms）。", r.s2.low1Fps, dropPct, r.avgWorkMs)
		elseif dropPct >= 30 then
			line2 = string.format("・3D魔法陣描画(Stage2)でFPSが %d%% 低下：大量透過テクスチャのGPU/ドローコール負荷が主因です（1F実処理 %.2fms）。", dropPct, r.avgWorkMs)
		elseif r.avgWorkMs >= 22.0 then
			line2 = string.format("・戦闘VFX＋CPU負荷(Stage3: %.2fms)が重め：大規模戦のVFX同時更新・頭上表示時のCPU負荷がボトルネック気味です。", r.avgWorkMs)
		else
			line2 = string.format("・高負荷時でも %.1ffps (1%% Low %.1ffps / 1F実処理 %.2fms) を維持しており、安定性は良好です。", r.s2.avgFps, r.s2.low1Fps, r.avgWorkMs)
		end

		if not env.isVulkan then
			line3 = "・提案: 現在 DirectX 9 稼働中。ランチャーで Vulkan (DXVK) を有効化して再測定すると改善幅を比較できます。"
		elseif r.capped60 then
			line3 = "・補足: 60fps上限を検出。PCの限界性能を見るには上部で [VSync:OFF]・[上限:200fps] にして再測定してください。"
		else
			line3 = "・補足: Vulkan稼働＆上限解除で実力を計測済。普段のプレイ時はチラつき防止に VSync:ON や 60〜120fps 固定も快適です。"
		end

		UI.SetText(page .. "GuideBody", line1 .. "\n" .. line2 .. "\n" .. line3)
	else
		local prev = RB.LoadPrevResult()
		UI.SetText(page .. "ScoreMain", "総合スコア : --- pt  [未測定]")
		if prev and prev.score > 0 then
			UI.SetText(page .. "ScoreDiff", string.format("前回保存 : %d pt [%s] (%s)", prev.score, prev.rank, ShortenText(prev.driverApi, 14)))
		else
			UI.SetText(page .. "ScoreDiff", "前回比較 : 記録なし")
		end
	end
end

----------------------------------------------------------------
-- 6. Open Entry Point & Draggable Action (ID 5762)
----------------------------------------------------------------
function RB.OpenInToolsHub()
	if Artemis and Artemis.Entertainment and Artemis.Entertainment.OpenTab then
		Artemis.Entertainment.OpenTab("bench")
		RB.RefreshBenchPage()
	elseif Artemis and Artemis.Entertainment and Artemis.Entertainment.ToggleHub then
		Artemis.Entertainment.ToggleHub()
		if Artemis.Entertainment.SelectTab then
			Artemis.Entertainment.SelectTab("bench")
		end
		RB.RefreshBenchPage()
	end
end

function RB.RegisterActionData()
	if not ActionsWindow then return end
	ActionsWindow.ActionData = ActionsWindow.ActionData or {}
	-- BUG-512: Hide redundant standalone RenderBenchmark (5762) from action catalog (accessible inside 5705 ARTEMIS Tools)
	ActionsWindow.ActionData[RB.ACTION_ID] = {
		type           = SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_USER_COMMAND or 64,
		inActionWindow = false,
		iconId         = RB.ICON_ID,
		nameString     = W("描画ベンチマーク測定 (10秒テスト)"),
		detailString   = W("【描画・パフォーマンス極限負荷測定 v4 (10秒・全画面3ステージ)】\n・Stage 1 (3.0秒): 通常描画ベースライン (平均FPS / 1% Low)\n・Stage 2 (3.5秒): 3D 魔法陣380層＋全画面9拠点大型EQ36層（計416層）オーバードロー負荷\n・Stage 3 (3.5秒): 全画面16×16 戦闘エフェクト256系統乱舞＋毎F45,000回CPU負荷\n\n[左クリック]: 便利ツール「⚡ 描画測定」タブを開く\n[ドラッグ]: ホットバーの空き枠へ登録"),
		callback       = L"script Artemis.RenderBench.OpenInToolsHub()",
	}
end

function RB.Initialize()
	RB.RegisterActionData()
end

if Artemis and Artemis.RegisterModule then
	Artemis.RegisterModule("RenderBenchmark", RB)
end
