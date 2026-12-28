----------------------------------------------------------------
-- Artemis Module: JewelryBoxFilter.lua (BUG-320 / R-01-430)
-- Full Custom Illustrated Jewelry Box Window (3 Switchable Skins)
--   x ContainerSearch Filter Integration (0px Drift)
--
-- Architecture:
--   * Official Jewelry Box GenericGump is safely staged off-screen
--     (-5000, -5000, alpha=0, handleinput=false) without hiding it.
--   * All UI elements (768x668 illustrated 32-bit BGRA frame, 6 category
--     tabs, 10x5 = 50 fixed-pool slots, filter/scan/dim/clear, paging,
--     Add Jewelry) live under one unified root window (640x556 base,
--     80%/100%/120%/140% scale) -> guaranteed 0px misalignment.
--   * 3 Switchable Illustrated Skins (1-click in title bar, persisted):
--       1. mahogany : Royal Mahogany & Crimson Velvet (Gold HIT)
--       2. sapphire : Midnight Ebony & Sapphire Velvet (Sapphire HIT)
--       3. emerald  : Guild Walnut & Emerald Velvet (Gold HIT)
--   * True server TileArt + Hue via live <widgetWin>Image reparenting
--     (with guaranteed DetachLiveGumpImages restoration + fallback).
--   * 4-Layer First-Filter Fix:
--       1. Immediate OPL prefetch on page open/change
--       2. Direct OnOplUpdated notification from ContainerFilter (-9001)
--       3. Pending-slot reactive redraw in OnFastTick + full-slot pageSig
--       4. ContainerSearch OPL watchdog continues while Jewelry Box open
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.JewelryBoxFilter = Artemis.JewelryBoxFilter or {}

local JBF = Artemis.JewelryBoxFilter

JBF.VIRTUAL_CID      = -9001
JBF.MAX_SLOTS        = 50
JBF.WIN_NAME         = "ArtemisJewelryBoxWindow"
JBF.OVERLAY_WIN      = JBF.WIN_NAME -- Legacy alias
JBF.WIN_W            = 640
JBF.WIN_H            = 556
JBF.TEX_W            = 768
JBF.TEX_H            = 668
JBF.PROBE_INTERVAL   = 0.10 -- 10Hz lightweight existence probe when closed
JBF.SCAN_STEP_DELAY  = 1.15 -- BUG-350: Safe OSI server action-cooldown spacing (> 1.0s)
JBF.SCAN_RETRY_SEC   = 2.20 -- BUG-350: Auto-retry threshold when server drops a page click
JBF.SCAN_MAX_RETRIES = 2
JBF.PAGE_TIMEOUT_SEC = 4.50
JBF.DEBUG_PROBE_ENABLED = false -- Probe disabled after layout verification (live-debug-assist)

JBF.SCALES     = { 0.80, 1.00, 1.20, 1.40 }
JBF.SKIN_ORDER = { "mahogany", "sapphire", "emerald" }

-- 6 Official Category Tabs (UI display order)
local CATEGORY_DEFS = {
	{ key = "all",      jp = "全種",       en = "All",       tipJp = "全カテゴリの宝石を表示します（フィルター解除）。",         tipEn = "Show all jewelry categories (clear category filter)." },
	{ key = "ring",     jp = "指輪",       en = "Rings",     tipJp = "指輪（Ring）のみを絞り込んで表示します。",                 tipEn = "Filter Jewelry Box to Rings only." },
	{ key = "bracelet", jp = "腕輪",       en = "Bracelets", tipJp = "腕輪（Bracelet）のみを絞り込んで表示します。",             tipEn = "Filter Jewelry Box to Bracelets only." },
	{ key = "earrings", jp = "イヤリング", en = "Earrings",  tipJp = "イヤリング（Earrings）のみを絞り込んで表示します。",       tipEn = "Filter Jewelry Box to Earrings only." },
	{ key = "necklace", jp = "ネックレス", en = "Necklaces", tipJp = "ネックレス（Necklace）のみを絞り込んで表示します。",       tipEn = "Filter Jewelry Box to Necklaces only." },
	{ key = "talisman", jp = "タリスマン", en = "Talismans", tipJp = "タリスマン（Talisman）のみを絞り込んで表示します。",       tipEn = "Filter Jewelry Box to Talismans only." },
}

-- Official gump button grid order fallback (row 1: Ring/Bracelet/Earrings, row 2: Necklace/Talisman/All)
local OFFICIAL_CAT_FALLBACK_ORDER = { "ring", "bracelet", "earrings", "necklace", "talisman", "all" }

-- 3 Illustrated Skin Definitions (640x556 base coordinates, 0px frame interference)
local SKINS = {
	mahogany = {
		key    = "mahogany",
		tex    = "artemis_jbox_skin_a",
		nameJp = "外観: マホガニー",
		nameEn = "Skin: Mahogany",
		hdr    = { x = 49, y = 50,  w = 542, h = 64 },
		grid   = { x = 60, y = 138, w = 520, h = 276, cols = 10, rows = 5, cellW = 50, cellH = 52, gapX = 2, gapY = 4 },
		ftr    = { x = 49, y = 442, w = 542, h = 65 },
		titleColor  = { r = 246, g = 216, b = 148 },
		subColor    = { r = 224, g = 198, b = 156 },
		btnNormal   = { bg = { r = 38, g = 20, b = 12, a = 0.88 }, border = { r = 166, g = 128, b = 68, a = 0.90 }, hoverBg = { r = 62, g = 34, b = 20, a = 0.96 }, hoverBdr = { r = 224, g = 178, b = 98, a = 1.00 }, text = { r = 244, g = 232, b = 208 } },
		btnTabSel   = { bg = { r = 122, g = 84, b = 26, a = 0.95 }, border = { r = 246, g = 204, b = 102, a = 1.00 }, hoverBg = { r = 144, g = 100, b = 34, a = 0.98 }, hoverBdr = { r = 255, g = 224, b = 136, a = 1.00 }, text = { r = 255, g = 248, b = 224 } },
		btnPrimary  = { bg = { r = 132, g = 86, b = 22, a = 0.96 }, border = { r = 244, g = 194, b = 88, a = 1.00 }, hoverBg = { r = 158, g = 104, b = 28, a = 0.98 }, hoverBdr = { r = 255, g = 220, b = 126, a = 1.00 }, text = { r = 255, g = 248, b = 226 } },
		btnActive   = { bg = { r = 18, g = 74, b = 58, a = 0.96 }, border = { r = 52, g = 211, b = 153, a = 1.00 }, hoverBg = { r = 26, g = 96, b = 76, a = 0.98 }, hoverBdr = { r = 110, g = 242, b = 196, a = 1.00 }, text = { r = 232, g = 255, b = 246 } },
		btnScan     = { bg = { r = 74, g = 52, b = 16, a = 0.96 }, border = { r = 244, g = 194, b = 72, a = 1.00 }, hoverBg = { r = 96, g = 68, b = 22, a = 0.98 }, hoverBdr = { r = 255, g = 220, b = 114, a = 1.00 }, text = { r = 255, g = 244, b = 200 } },
		btnDisabled = { bg = { r = 28, g = 18, b = 14, a = 0.56 }, border = { r = 94, g = 76, b = 54, a = 0.50 }, hoverBg = { r = 28, g = 18, b = 14, a = 0.56 }, hoverBdr = { r = 94, g = 76, b = 54, a = 0.50 }, text = { r = 136, g = 118, b = 98 } },
		btnClose    = { bg = { r = 112, g = 28, b = 28, a = 0.94 }, border = { r = 216, g = 112, b = 96, a = 0.96 }, hoverBg = { r = 152, g = 38, b = 38, a = 0.98 }, hoverBdr = { r = 248, g = 146, b = 128, a = 1.00 }, text = { r = 255, g = 236, b = 232 } },
		slotBg      = { r = 42, g = 10, b = 16, a = 0.34 },
		slotBorder  = { r = 168, g = 126, b = 68, a = 0.32 },
		slotHoverBg = { r = 94, g = 28, b = 34, a = 0.52 },
		slotHoverBd = { r = 244, g = 198, b = 96, a = 0.92 },
		hitEdge     = { r = 250, g = 204, b = 21 },
		hitBadgeBg  = { r = 180, g = 132, b = 14 },
		hitBadgeTxt = { r = 255, g = 252, b = 232 },
	},
	sapphire = {
		key    = "sapphire",
		tex    = "artemis_jbox_skin_b",
		nameJp = "外観: サファイア",
		nameEn = "Skin: Sapphire",
		hdr    = { x = 38, y = 38,  w = 564, h = 62 },
		grid   = { x = 60, y = 128, w = 520, h = 300, cols = 10, rows = 5, cellW = 50, cellH = 56, gapX = 2, gapY = 5 },
		ftr    = { x = 38, y = 458, w = 564, h = 63 },
		titleColor  = { r = 208, g = 232, b = 255 },
		subColor    = { r = 156, g = 186, b = 224 },
		btnNormal   = { bg = { r = 16, g = 24, b = 42, a = 0.88 }, border = { r = 112, g = 142, b = 188, a = 0.88 }, hoverBg = { r = 28, g = 42, b = 72, a = 0.96 }, hoverBdr = { r = 146, g = 196, b = 252, a = 1.00 }, text = { r = 228, g = 238, b = 252 } },
		btnTabSel   = { bg = { r = 28, g = 88, b = 168, a = 0.96 }, border = { r = 96, g = 198, b = 255, a = 1.00 }, hoverBg = { r = 38, g = 106, b = 194, a = 0.98 }, hoverBdr = { r = 146, g = 222, b = 255, a = 1.00 }, text = { r = 240, g = 250, b = 255 } },
		btnPrimary  = { bg = { r = 24, g = 82, b = 164, a = 0.96 }, border = { r = 96, g = 192, b = 255, a = 1.00 }, hoverBg = { r = 36, g = 104, b = 198, a = 0.98 }, hoverBdr = { r = 148, g = 220, b = 255, a = 1.00 }, text = { r = 242, g = 250, b = 255 } },
		btnActive   = { bg = { r = 14, g = 84, b = 112, a = 0.96 }, border = { r = 56, g = 212, b = 248, a = 1.00 }, hoverBg = { r = 22, g = 106, b = 138, a = 0.98 }, hoverBdr = { r = 122, g = 232, b = 255, a = 1.00 }, text = { r = 232, g = 252, b = 255 } },
		btnScan     = { bg = { r = 26, g = 62, b = 114, a = 0.96 }, border = { r = 112, g = 204, b = 255, a = 1.00 }, hoverBg = { r = 36, g = 82, b = 144, a = 0.98 }, hoverBdr = { r = 158, g = 226, b = 255, a = 1.00 }, text = { r = 236, g = 248, b = 255 } },
		btnDisabled = { bg = { r = 14, g = 18, b = 30, a = 0.56 }, border = { r = 64, g = 78, b = 104, a = 0.50 }, hoverBg = { r = 14, g = 18, b = 30, a = 0.56 }, hoverBdr = { r = 64, g = 78, b = 104, a = 0.50 }, text = { r = 108, g = 124, b = 148 } },
		btnClose    = { bg = { r = 108, g = 26, b = 36, a = 0.94 }, border = { r = 218, g = 104, b = 118, a = 0.96 }, hoverBg = { r = 146, g = 36, b = 48, a = 0.98 }, hoverBdr = { r = 252, g = 142, b = 154, a = 1.00 }, text = { r = 255, g = 236, b = 240 } },
		slotBg      = { r = 10, g = 18, b = 36, a = 0.36 },
		slotBorder  = { r = 112, g = 146, b = 196, a = 0.32 },
		slotHoverBg = { r = 24, g = 52, b = 96, a = 0.54 },
		slotHoverBd = { r = 96, g = 198, b = 255, a = 0.94 },
		hitEdge     = { r = 56, g = 189, b = 248 },
		hitBadgeBg  = { r = 14, g = 116, b = 168 },
		hitBadgeTxt = { r = 238, g = 252, b = 255 },
	},
	emerald = {
		key    = "emerald",
		tex    = "artemis_jbox_skin_c",
		nameJp = "外観: エメラルド",
		nameEn = "Skin: Emerald",
		hdr    = { x = 38, y = 38,  w = 564, h = 62 },
		grid   = { x = 60, y = 128, w = 520, h = 300, cols = 10, rows = 5, cellW = 50, cellH = 56, gapX = 2, gapY = 5 },
		ftr    = { x = 38, y = 458, w = 564, h = 63 },
		titleColor  = { r = 246, g = 224, b = 152 },
		subColor    = { r = 186, g = 220, b = 188 },
		btnNormal   = { bg = { r = 16, g = 34, b = 24, a = 0.88 }, border = { r = 164, g = 136, b = 68, a = 0.88 }, hoverBg = { r = 26, g = 56, b = 38, a = 0.96 }, hoverBdr = { r = 228, g = 192, b = 96, a = 1.00 }, text = { r = 236, g = 244, b = 226 } },
		btnTabSel   = { bg = { r = 22, g = 106, b = 68, a = 0.96 }, border = { r = 240, g = 204, b = 92, a = 1.00 }, hoverBg = { r = 30, g = 128, b = 82, a = 0.98 }, hoverBdr = { r = 255, g = 226, b = 128, a = 1.00 }, text = { r = 248, g = 255, b = 236 } },
		btnPrimary  = { bg = { r = 22, g = 108, b = 66, a = 0.96 }, border = { r = 112, g = 228, b = 162, a = 1.00 }, hoverBg = { r = 30, g = 134, b = 82, a = 0.98 }, hoverBdr = { r = 156, g = 248, b = 196, a = 1.00 }, text = { r = 242, g = 255, b = 246 } },
		btnActive   = { bg = { r = 24, g = 112, b = 78, a = 0.96 }, border = { r = 246, g = 208, b = 84, a = 1.00 }, hoverBg = { r = 34, g = 136, b = 94, a = 0.98 }, hoverBdr = { r = 255, g = 228, b = 124, a = 1.00 }, text = { r = 246, g = 255, b = 236 } },
		btnScan     = { bg = { r = 64, g = 52, b = 16, a = 0.96 }, border = { r = 242, g = 198, b = 76, a = 1.00 }, hoverBg = { r = 84, g = 68, b = 22, a = 0.98 }, hoverBdr = { r = 255, g = 222, b = 114, a = 1.00 }, text = { r = 255, g = 246, b = 204 } },
		btnDisabled = { bg = { r = 14, g = 24, b = 18, a = 0.56 }, border = { r = 74, g = 88, b = 72, a = 0.50 }, hoverBg = { r = 14, g = 24, b = 18, a = 0.56 }, hoverBdr = { r = 74, g = 88, b = 72, a = 0.50 }, text = { r = 114, g = 132, b = 118 } },
		btnClose    = { bg = { r = 112, g = 28, b = 28, a = 0.94 }, border = { r = 220, g = 116, b = 96, a = 0.96 }, hoverBg = { r = 150, g = 38, b = 38, a = 0.98 }, hoverBdr = { r = 250, g = 148, b = 128, a = 1.00 }, text = { r = 255, g = 238, b = 232 } },
		slotBg      = { r = 8, g = 30, b = 18, a = 0.34 },
		slotBorder  = { r = 176, g = 148, b = 72, a = 0.32 },
		slotHoverBg = { r = 22, g = 68, b = 42, a = 0.52 },
		slotHoverBd = { r = 246, g = 208, b = 88, a = 0.94 },
		hitEdge     = { r = 250, g = 204, b = 21 },
		hitBadgeBg  = { r = 176, g = 130, b = 14 },
		hitBadgeTxt = { r = 255, g = 252, b = 232 },
	},
}

JBF.SkinKey          = "mahogany"
JBF.Scale            = 1.00
JBF.DimUnmatched     = true
JBF.ActiveGump       = nil
JBF.PageCache        = {}  -- [pageNum] = { { objectId, pageNum, slotIdx }, ... }
JBF.PageCacheSig     = ""
JBF.FullScanned      = false

JBF.ScanState        = nil
JBF.JumpState        = nil

JBF.WindowBuilt      = false
JBF.Controls         = {}  -- { bg, titleLbl, countLbl, statusLbl, pageLbl, btnSkin, btnScale, btnClose, btnSearch, btnScan, btnDim, btnClear, btnPrev, btnNext, btnAdd, catBtns = {} }
JBF.SlotsUI            = {}  -- [1..50] = { btn, sprite, dim, edges, badgeBg, badgeLbl, boundSlot }
JBF._AttachedImages    = {}  -- [imgWin] = { origParent, origScale, slotIdx, rawWin, widgetWin, objectId }
JBF._RawImageCoords    = {}  -- [rawWinName] = { [imgWin] = { relX, relY, w, h } } (BUG-347)
JBF._SlotImageBindings = {}  -- [rawWinName] = { [widgetWin] = { img, objectId }, ["oid:"..id] = img } (BUG-347)
JBF._SelectedCat       = "all"
JBF._LastSkinApplied = ""
JBF._HasPendingSlots = false
JBF._PendingSlotIds  = nil
JBF._OplDirty        = false
JBF._OplRescanAfter  = 0
JBF._LastProbeAt       = 0
JBF._LastDiagSig       = ""
JBF._ProbeLogReady     = false
JBF._Initialized       = false

----------------------------------------------------------------
-- 1. Core String / Locale / Clock / Persistence Helpers
----------------------------------------------------------------
local function W(s)
	if type(s) == "wstring" then return s end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(s or ""))
	end
	return StringToWString(tostring(s or ""))
end

local function ProbeLog(tag, msg)
	if JBF.DEBUG_PROBE_ENABLED ~= true then return end
	if not (TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry) then return end
	local ln = "ArtemisJBoxProbe"
	if not JBF._ProbeLogReady then
		pcall(TextLogDestroy, ln)
		pcall(TextLogCreate, ln, 4)
		if TextLogSetShowTimestamp then pcall(TextLogSetShowTimestamp, ln, true) end
		if TextLogSetShowLogName then pcall(TextLogSetShowLogName, ln, false) end
		if TextLogSetShowFilterName then pcall(TextLogSetShowFilterName, ln, false) end
		if TextLogSetEnabled then pcall(TextLogSetEnabled, ln, true) end
		if TextLogClear then pcall(TextLogClear, ln) end
		pcall(TextLogSetIncrementalSaving, ln, true, "logs/artemis_jbox_probe.txt")
		JBF._ProbeLogReady = true
	end
	pcall(TextLogAddEntry, ln, 1, W(string.format("[%s] %s", tostring(tag or "JBF"), tostring(msg or ""))))
end

local function S(ws)
	if type(ws) == "string" then return ws end
	if Artemis and Artemis.S then return Artemis.S(ws) end
	if type(ws) == "wstring" and WStringToString then
		local ok, str = pcall(WStringToString, ws)
		return (ok and type(str) == "string") and str or ""
	end
	return tostring(ws or "")
end

local function IsEn()
	return (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
end

local function TrimStr(s)
	return (string.gsub(tostring(s or ""), "^%s*(.-)%s*$", "%1"))
end

local function NowSec()
	return (Artemis and Artemis.Scheduler and tonumber(Artemis.Scheduler.TotalTime))
		or (Interface and tonumber(Interface.TimeSinceLogin))
		or 0
end

local function GetSkin()
	return SKINS[JBF.SkinKey] or SKINS.mahogany
end

local function NotifyToast(jp, en, hue)
	local msg = IsEn() and (en or jp) or jp
	if WindowUtils and WindowUtils.SendOverheadText then
		pcall(WindowUtils.SendOverheadText, W(msg), hue or 68, true)
	end
end

local function DecodeGumpWString(ws)
	if ws == nil then return "" end
	local w = ws
	if type(w) == "wstring" then
		if GenericGump and GenericGump.DecodeUtf8WString then
			local ok, dec = pcall(GenericGump.DecodeUtf8WString, w)
			if ok and dec ~= nil then w = dec end
		end
		if WindowUtils and WindowUtils.translateMarkup then
			local ok, tr = pcall(WindowUtils.translateMarkup, w)
			if ok and tr ~= nil then w = tr end
		end
		if Artemis and Artemis.RepairUtf8MojibakeW then
			local ok, rep = pcall(Artemis.RepairUtf8MojibakeW, w)
			if ok and rep ~= nil then w = rep end
		end
		return TrimStr(S(w))
	end
	return TrimStr(tostring(w))
end

local function LoadPersistedSettings()
	local DS = Artemis and Artemis.DataStore
	if DS and DS.LoadBoolean then
		JBF.DimUnmatched = (DS.LoadBoolean("Artemis_JewelryBox_DimUnmatched", true) ~= false)
	elseif Artemis and Artemis.ContainerFilter then
		JBF.DimUnmatched = (Artemis.ContainerFilter.DimUnmatched ~= false)
	end

	if DS and DS.LoadString then
		local sk = DS.LoadString("Artemis_JewelryBox_Skin", "mahogany")
		if SKINS[sk] then
			JBF.SkinKey = sk
		end
	end

	if DS and DS.LoadNumber then
		local sc = tonumber(DS.LoadNumber("Artemis_JewelryBox_Scale", 1.00)) or 1.00
		if sc >= 0.75 and sc <= 1.50 then
			JBF.Scale = sc
		end
	end
end

local function SaveDimSetting()
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveBoolean then
		Artemis.DataStore.SaveBoolean("Artemis_JewelryBox_DimUnmatched", JBF.DimUnmatched == true)
	end
end

local function SaveSkinSetting()
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveString then
		Artemis.DataStore.SaveString("Artemis_JewelryBox_Skin", JBF.SkinKey)
	end
end

local function SaveScaleSetting()
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
		Artemis.DataStore.SaveNumber("Artemis_JewelryBox_Scale", JBF.Scale)
	end
end

local function GetViewportSize()
	local sw = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 1920
	local sh = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 1080
	if sw < 640 then sw = 1280 end
	if sh < 480 then sh = 720 end
	local uiScale = (InterfaceCore and tonumber(InterfaceCore.scale)) or 1.0
	if uiScale <= 0.1 then uiScale = 1.0 end
	return math.floor(sw / uiScale), math.floor(sh / uiScale)
end

local function ClampWindowToScreen(winName, saveAfter)
	if not winName or not DoesWindowNameExist(winName) then return end
	local uiScale = (InterfaceCore and tonumber(InterfaceCore.scale)) or 1.0
	if uiScale <= 0.1 then uiScale = 1.0 end
	local sx, sy = WindowGetScreenPosition(winName)
	local x = math.floor((tonumber(sx) or 120) / uiScale + 0.5)
	local y = math.floor((tonumber(sy) or 80) / uiScale + 0.5)
	local vw, vh = GetViewportSize()
	local effW = math.floor(JBF.WIN_W * (JBF.Scale or 1.0))
	local effH = math.floor(JBF.WIN_H * (JBF.Scale or 1.0))
	local maxX = math.max(8, vw - effW - 8)
	local maxY = math.max(8, vh - effH - 8)
	local cx = math.max(8, math.min(maxX, x))
	local cy = math.max(8, math.min(maxY, y))
	if cx ~= x or cy ~= y then
		WindowClearAnchors(winName)
		WindowAddAnchor(winName, "topleft", "Root", "topleft", cx, cy)
	end
	if saveAfter and Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
		Artemis.DataStore.SaveNumber("Artemis_JewelryBox_PosX", cx)
		Artemis.DataStore.SaveNumber("Artemis_JewelryBox_PosY", cy)
	end
end

local function RestoreWindowPosition(winName)
	if not winName or not DoesWindowNameExist(winName) then return end
	local vw, vh = GetViewportSize()
	local effW = math.floor(JBF.WIN_W * (JBF.Scale or 1.0))
	local effH = math.floor(JBF.WIN_H * (JBF.Scale or 1.0))
	local defX = math.max(16, math.floor((vw - effW) * 0.5))
	local defY = math.max(16, math.floor((vh - effH) * 0.5))
	local x, y = defX, defY
	if Artemis and Artemis.DataStore and Artemis.DataStore.LoadNumber then
		local sx = tonumber(Artemis.DataStore.LoadNumber("Artemis_JewelryBox_PosX", -99999))
		local sy = tonumber(Artemis.DataStore.LoadNumber("Artemis_JewelryBox_PosY", -99999))
		if sx and sx > -90000 and sy and sy > -90000 then
			x, y = sx, sy
		end
	end
	local maxX = math.max(8, vw - effW - 8)
	local maxY = math.max(8, vh - effH - 8)
	x = math.max(8, math.min(maxX, x))
	y = math.max(8, math.min(maxY, y))
	WindowClearAnchors(winName)
	WindowAddAnchor(winName, "topleft", "Root", "topleft", x, y)
end

----------------------------------------------------------------
-- 2. Jewelry Box GenericGump Detection, Staging & Widget Parsing
----------------------------------------------------------------
local function CollectGumpLabels(winName, gData)
	local texts = {}
	local entries = {}
	local seen = {}

	local gx, gy = 0, 0
	local gScale = 1.0
	if winName and DoesWindowNameExist(winName) then
		local sx, sy = WindowGetScreenPosition(winName)
		gx = tonumber(sx) or 0
		gy = tonumber(sy) or 0
		gScale = (WindowGetScale and tonumber(WindowGetScale(winName))) or 1.0
		if gScale <= 0.05 then gScale = 1.0 end
	end

	local function pushLabelWin(lWin)
		-- BUG-594: Strictly reject parent GenericGumpN / non-label windows before LabelGetText
		if type(lWin) ~= "string" or lWin == "" then return end
		local safeWin = nil
		if GenericGump and GenericGump.ResolveSafeLabelWindow then
			safeWin = GenericGump.ResolveSafeLabelWindow(lWin)
		elseif string.match(lWin, "^GenericGump%d+$") == nil and DoesWindowNameExist(lWin) then
			safeWin = lWin
		end
		if not safeWin or seen[safeWin] then return end
		seen[safeWin] = true
		local ok, raw = pcall(LabelGetText, safeWin)
		if ok and type(raw) == "wstring" and raw ~= L"" then
			local txt = DecodeGumpWString(raw)
			if txt ~= "" then
				texts[#texts + 1] = txt
				local lx, ly = WindowGetScreenPosition(safeWin)
				local relX = math.floor(((tonumber(lx) or gx) - gx) / gScale + 0.5)
				local relY = math.floor(((tonumber(ly) or gy) - gy) / gScale + 0.5)
				entries[#entries + 1] = { text = txt, winName = safeWin, relX = relX, relY = relY }
			end
		end
	end

	if GenericGump and GenericGump.LabelsByWindow and type(GenericGump.LabelsByWindow[winName]) == "table" then
		local list = GenericGump.LabelsByWindow[winName]
		for i = 1, #list do
			local entry = list[i]
			local lw = (type(entry) == "table") and entry.windowName or entry
			pushLabelWin(lw)
		end
	end

	if type(gData) == "table" then
		if type(gData.LabelsData) == "table" then
			for _, v in pairs(gData.LabelsData) do
				if type(v) == "table" and v.windowName then
					pushLabelWin(v.windowName)
				end
			end
		end
		if type(gData.Labels) == "table" then
			for _, v in pairs(gData.Labels) do
				if type(v) == "string" then
					pushLabelWin(v)
				elseif type(v) == "table" then
					if v.windowName then
						pushLabelWin(v.windowName)
					elseif v.text then
						local txt = DecodeGumpWString(v.text)
						if txt ~= "" then
							texts[#texts + 1] = txt
							entries[#entries + 1] = { text = txt, winName = nil, relX = 0, relY = 0 }
						end
					end
				end
			end
		end
	end

	return texts, entries
end

local function IsJewelryBoxLabels(texts)
	if not texts or #texts == 0 then return false end
	local hasTitle = false
	local hasFeature = false
	for i = 1, #texts do
		local t = texts[i]
		local low = string.lower(t)
		if string.find(t, "宝石箱", 1, true) or string.find(low, "jewelry box", 1, true) then
			hasTitle = true
		end
		if string.find(t, "宝石を追加", 1, true)
			or string.find(low, "add jewelry", 1, true)
			or string.find(t, "フィルター", 1, true)
			or string.find(low, "filter", 1, true)
			or string.find(t, "ページ", 1, true)
			or string.find(t, "頁", 1, true)
			or string.find(low, "page", 1, true)
		then
			hasFeature = true
		end
		if hasTitle and hasFeature then
			return true
		end
	end
	return false
end

local function ParsePageAndCountInfo(texts)
	local curPage = 1
	local totalPages = 1
	local totalItems = 0
	local maxItems = 0
	local foundExplicitPage = false

	for i = 1, #texts do
		local t = texts[i]
		local low = string.lower(t)

		-- Total items (e.g., "アイテム: 160 / 500", "アイテム: 160 /", "Items: 160 / 500")
		if string.find(t, "アイテム", 1, true) or string.find(low, "item", 1, true) then
			local ia, ib = string.match(t, "(%d+)%s*/%s*(%d+)")
			if ia and ib then
				totalItems = tonumber(ia) or 0
				maxItems   = tonumber(ib) or 0
			else
				local nItm = tonumber(string.match(t, "(%d+)"))
				if nItm and nItm >= 0 then
					totalItems = nItm
				end
			end
		end

		-- Page ratio (e.g., "1 / 4 頁", "Page 1 / 4", "1 / 4")
		local a, b = string.match(t, "(%d+)%s*/%s*(%d+)")
		if a and b then
			local na, nb = tonumber(a) or 0, tonumber(b) or 0
			local isItemLine = string.find(t, "アイテム", 1, true) or string.find(low, "item", 1, true)
			local isPageHint = string.find(t, "頁", 1, true) or string.find(t, "ページ", 1, true) or string.find(low, "page", 1, true)
			if not isItemLine and na >= 1 and nb >= 1 and na <= nb and nb <= 50 then
				if isPageHint or not foundExplicitPage then
					curPage = na
					totalPages = nb
					if isPageHint then foundExplicitPage = true end
				end
			end
		end
	end

	return curPage, totalPages, totalItems, maxItems
end

local function MatchCategoryKeyFromText(txt)
	if not txt or txt == "" then return nil end
	local low = string.lower(txt)
	if string.find(txt, "指輪", 1, true) or string.find(low, "ring", 1, true) then
		return "ring"
	end
	if string.find(txt, "腕輪", 1, true) or string.find(low, "bracelet", 1, true) then
		return "bracelet"
	end
	if string.find(txt, "イヤリング", 1, true) or string.find(low, "earring", 1, true) then
		return "earrings"
	end
	if string.find(txt, "ネックレス", 1, true) or string.find(low, "necklace", 1, true) then
		return "necklace"
	end
	if string.find(txt, "タリスマン", 1, true) or string.find(low, "talisman", 1, true) then
		return "talisman"
	end
	if string.find(txt, "解除", 1, true) or string.find(txt, "全", 1, true) or string.find(txt, "すべて", 1, true)
		or string.find(low, "clear", 1, true) or string.find(low, "all", 1, true) or string.find(low, "none", 1, true)
	then
		return "all"
	end
	return nil
end

local function FindJewelryBoxGump()
	local candidates = {}
	local seenWin = {}

	if GumpData and type(GumpData.Gumps) == "table" then
		for gId, gData in pairs(GumpData.Gumps) do
			local wn = type(gData) == "table" and gData.windowName or nil
			if wn and wn ~= "" and not seenWin[wn] and DoesWindowNameExist(wn) and WindowGetShowing(wn) then
				seenWin[wn] = true
				candidates[#candidates + 1] = { gumpId = tonumber(gId) or 0, winName = wn, gData = gData }
			end
		end
	end

	if GenericGump and type(GenericGump.GumpsList) == "table" then
		for wn, gId in pairs(GenericGump.GumpsList) do
			if type(wn) == "string" and wn ~= "" and not seenWin[wn] and DoesWindowNameExist(wn) and WindowGetShowing(wn) then
				seenWin[wn] = true
				local gData = GumpData and GumpData.Gumps and GumpData.Gumps[gId]
				candidates[#candidates + 1] = { gumpId = tonumber(gId) or 0, winName = wn, gData = gData }
			end
		end
	end

	if GenericGump and type(GenericGump.LabelsByWindow) == "table" then
		for wn, _ in pairs(GenericGump.LabelsByWindow) do
			if type(wn) == "string" and wn ~= "" and not seenWin[wn] and DoesWindowNameExist(wn) and WindowGetShowing(wn) then
				seenWin[wn] = true
				local gId = (GenericGump.GumpsList and tonumber(GenericGump.GumpsList[wn])) or tonumber(WindowGetId(wn)) or 0
				local gData = GumpData and GumpData.Gumps and GumpData.Gumps[gId]
				candidates[#candidates + 1] = { gumpId = gId, winName = wn, gData = gData }
			end
		end
	end

	-- BUG-576 (PB-09): Negative cache for non-JewelryBox gumps keyed by (winName, btnCount, lblCount)
	JBF._NonJewelryCache = JBF._NonJewelryCache or {}
	for k, _ in pairs(JBF._NonJewelryCache) do
		if not DoesWindowNameExist(k) then
			JBF._NonJewelryCache[k] = nil
		end
	end

	for i = 1, #candidates do
		local c = candidates[i]
		local isPass = (GumpsParsing and GumpsParsing.IsPassthroughGump and GumpsParsing.IsPassthroughGump(c.gumpId, c.gData)) == true
		local btnCount = (GenericGump and GenericGump.ButtonsByWindow and GenericGump.ButtonsByWindow[c.winName] and #GenericGump.ButtonsByWindow[c.winName]) or 0
		if btnCount < 6 and type(c.gData) == "table" and type(c.gData.Buttons) == "table" then
			local gb = 0
			for _ in pairs(c.gData.Buttons) do
				gb = gb + 1
				if gb >= 6 then break end
			end
			if gb > btnCount then btnCount = gb end
		end
		-- BUG-594: Skip passthrough gumps and small-button gumps (< 6 buttons, e.g. VvV battle gump) BEFORE reading labels
		if not isPass and btnCount >= 6 then
			local lblCount = (GenericGump and GenericGump.LabelsByWindow and GenericGump.LabelsByWindow[c.winName] and #GenericGump.LabelsByWindow[c.winName]) or 0
			local neg = JBF._NonJewelryCache[c.winName]
			if not (neg and neg.btnCount == btnCount and neg.lblCount == lblCount and neg.gumpId == c.gumpId) then
				local texts, labelEntries = CollectGumpLabels(c.winName, c.gData)
				if IsJewelryBoxLabels(texts) then
					JBF._NonJewelryCache[c.winName] = nil
					return c.gumpId, c.winName, c.gData, texts, labelEntries
				elseif texts and #texts > 0 then
					JBF._NonJewelryCache[c.winName] = { btnCount = btnCount, lblCount = lblCount, gumpId = c.gumpId }
				end
			end
		end
	end
	return nil, nil, nil, nil, nil
end

-- Stage official GenericGump off-screen with alpha=0 (NEVER WindowSetShowing(false) so C++ buttons & FindJewelryBoxGump stay alive)
local function StageRawGumpOffscreen(rawWin)
	if not rawWin or rawWin == "" or not DoesWindowNameExist(rawWin) then
		return
	end
	WindowSetAlpha(rawWin, 0.0)
	if WindowSetFontAlpha then
		pcall(WindowSetFontAlpha, rawWin, 0.0)
	end
	WindowSetHandleInput(rawWin, false)
	WindowClearAnchors(rawWin)
	WindowAddAnchor(rawWin, "topleft", "Root", "topleft", -5000, -5000)
	if WindowForceProcessAnchors then
		pcall(WindowForceProcessAnchors, rawWin)
	end
end

local function ScanCurrentPageWidgets(gumpId, winName, gData, texts, labelEntries)
	local gw, gh = WindowGetDimensions(winName)
	gw = tonumber(gw) or 512
	gh = tonumber(gh) or 520
	if gw < 100 then gw = 512 end
	if gh < 100 then gh = 520 end

	local gx, gy = WindowGetScreenPosition(winName)
	gx = tonumber(gx) or 0
	gy = tonumber(gy) or 0
	local gScale = (WindowGetScale and tonumber(WindowGetScale(winName))) or 1.0
	if gScale <= 0.05 then gScale = 1.0 end

	local winId = tonumber(WindowGetId(winName)) or 0
	if winId == 0 then winId = tonumber(gumpId) or 0 end

	local curPage, totalPages, totalItems, maxItems = ParsePageAndCountInfo(texts)

	-- BUG-347: Cache initial raw image coordinates relative to off-screen rawWin before reparenting
	JBF._RawImageCoords = JBF._RawImageCoords or {}
	local coordCache = JBF._RawImageCoords[winName]
	if not coordCache then
		coordCache = {}
		JBF._RawImageCoords[winName] = coordCache
	end
	JBF._SlotImageBindings = JBF._SlotImageBindings or {}
	local bindCache = JBF._SlotImageBindings[winName]
	if not bindCache then
		bindCache = {}
		JBF._SlotImageBindings[winName] = bindCache
	end

	-- Collect all button & image widget names belonging to this gump
	local widgets = {}
	local rawImages = {}
	local seenW = {}
	local seenRawImg = {}
	local knownBtn = {}
	local knownLbl = {}
	local minItemNum, maxItemNum = nil, nil

	local function trackItemNum(wName)
		if type(wName) ~= "string" then return end
		local numStr = string.match(wName, "^GenericGumpItem(%d+)$")
		if numStr then
			local n = tonumber(numStr)
			if n then
				if not minItemNum or n < minItemNum then minItemNum = n end
				if not maxItemNum or n > maxItemNum then maxItemNum = n end
			end
		end
	end

	local function addWidget(wName, isBtn)
		if type(wName) ~= "string" or wName == "" or seenW[wName] then return end
		if not DoesWindowNameExist(wName) then return end
		seenW[wName] = true
		if isBtn then knownBtn[wName] = true end
		trackItemNum(wName)
		widgets[#widgets + 1] = { name = wName, isBtn = isBtn == true }
	end

	local function addRawImage(imgW, tileArtId)
		if type(imgW) ~= "string" or imgW == "" or imgW == winName or seenRawImg[imgW] then return end
		if not DoesWindowNameExist(imgW) then return end
		seenRawImg[imgW] = true
		trackItemNum(imgW)
		local cached = coordCache[imgW]
		-- Record original off-screen relative coords ONLY before reparenting to JBF.WIN_NAME
		-- BUG-350b: Never poison coordCache with 0x0 dimensions if child anchors aren't laid out on frame 1
		if (not cached or (cached.w or 0) <= 0 or (cached.h or 0) <= 0) and not (JBF._AttachedImages and JBF._AttachedImages[imgW]) then
			local ix, iy = WindowGetScreenPosition(imgW)
			local iw, ih = WindowGetDimensions(imgW)
			iw = tonumber(iw) or 0
			ih = tonumber(ih) or 0
			if iw > 0 and ih > 0 then
				cached = {
					relX   = math.floor(((tonumber(ix) or gx) - gx) / gScale + 0.5),
					relY   = math.floor(((tonumber(iy) or gy) - gy) / gScale + 0.5),
					w      = iw,
					h      = ih,
					tileId = tonumber(tileArtId) or (cached and cached.tileId) or 0,
				}
				coordCache[imgW] = cached
			end
		elseif cached and tileArtId and tonumber(tileArtId) and tonumber(tileArtId) > 0 and (tonumber(cached.tileId) or 0) == 0 then
			cached.tileId = tonumber(tileArtId)
		end
		if cached and cached.w > 0 and cached.h > 0 then
			rawImages[#rawImages + 1] = {
				winName = imgW,
				relX    = cached.relX,
				relY    = cached.relY,
				w       = cached.w,
				h       = cached.h,
				tileId  = cached.tileId or 0,
			}
		end
	end

	if GenericGump and GenericGump.ButtonsByWindow and type(GenericGump.ButtonsByWindow[winName]) == "table" then
		local bList = GenericGump.ButtonsByWindow[winName]
		for i = 1, #bList do
			addWidget(bList[i], true)
		end
	end
	if GenericGump and GenericGump.LabelsByWindow and type(GenericGump.LabelsByWindow[winName]) == "table" then
		local lList = GenericGump.LabelsByWindow[winName]
		for i = 1, #lList do
			local tv = lList[i]
			local lw = (type(tv) == "table" and tv.windowName) or (type(tv) == "string" and tv) or nil
			if lw then
				knownLbl[lw] = true
				trackItemNum(lw)
			end
		end
	end
	if type(gData) == "table" then
		if type(gData.Buttons) == "table" then
			for _, v in pairs(gData.Buttons) do
				if type(v) == "string" then addWidget(v, true)
				elseif type(v) == "table" and v.windowName then addWidget(v.windowName, true) end
			end
		end
		if type(gData.Labels) == "table" then
			for _, v in pairs(gData.Labels) do
				local lw = (type(v) == "string") and v or ((type(v) == "table") and v.windowName or nil)
				if lw then
					knownLbl[lw] = true
					trackItemNum(lw)
				end
			end
		end
	end

	-- BUG-350 Source 1 (Primary): Child DynamicImage windows captured via GenericGump.OnImageInit
	if GenericGump and GenericGump.ImagesByWindow and type(GenericGump.ImagesByWindow[winName]) == "table" then
		local iList = GenericGump.ImagesByWindow[winName]
		local gImgs = (type(gData) == "table" and type(gData.Images) == "table") and gData.Images or nil
		local canMapTileId = (gImgs ~= nil and #iList == #gImgs)
		for i = 1, #iList do
			local tid = nil
			if canMapTileId and type(gImgs[i]) == "table" then
				tid = tonumber(gImgs[i].id)
			end
			addRawImage(iList[i], tid)
		end
	end
	-- BUG-350 Source 2 (Secondary fallback): Direct GenericGumpItem%d sequential range scan
	if minItemNum and maxItemNum then
		local lo = math.max(1, minItemNum - 120)
		local hi = math.min(maxItemNum + 120, lo + 400)
		local knownBtnGlobal = GenericGump and GenericGump.KnownButtonWindows or nil
		local knownLblGlobal = GenericGump and GenericGump.KnownLabelWindows or nil
		for n = lo, hi do
			local cand = "GenericGumpItem" .. tostring(n)
			if not seenRawImg[cand]
				and not knownBtn[cand]
				and not knownLbl[cand]
				and not (knownBtnGlobal and knownBtnGlobal[cand])
				and not (knownLblGlobal and knownLblGlobal[cand])
				and DoesWindowNameExist(cand)
			then
				local belongs = false
				local att = JBF._AttachedImages and JBF._AttachedImages[cand] or nil
				if att and (att.rawWin == winName or att.origParent == winName) then
					belongs = true
				elseif WindowGetParent then
					local okP, curP = pcall(WindowGetParent, cand)
					if okP and curP == winName then
						belongs = true
					end
				end
				if belongs then
					addRawImage(cand)
				end
			end
		end
	end
	-- BUG-350 Source 3 (Legacy/custom-shard fallback): gData.Images entries strictly excluding parent winName
	if type(gData) == "table" and type(gData.Images) == "table" then
		for _, v in pairs(gData.Images) do
			local imgW = (type(v) == "string") and v or ((type(v) == "table") and v.windowName or nil)
			if imgW and imgW ~= winName then
				addRawImage(imgW)
			end
		end
	end

	local slots = {}
	local seenSlotObjId = {}
	local ctrlBtns = {}
	local gridMinY, gridMaxY = 99999, 0

	for i = 1, #widgets do
		local wName = widgets[i].name
		local isBtn = widgets[i].isBtn
		if WindowGetShowing(wName) then
			local wId = tonumber(WindowGetId(wName)) or 0
			if wId == 0 then wId = winId end
			local objId = 0
			if GenericGumpGetItemPropertiesId then
				local ok, oid = pcall(GenericGumpGetItemPropertiesId, wId, wName)
				if ok and tonumber(oid) and tonumber(oid) > 0 then
					objId = tonumber(oid)
				end
			end

			local wx, wy = WindowGetScreenPosition(wName)
			local ww, wh = WindowGetDimensions(wName)
			local relX = math.floor(((tonumber(wx) or gx) - gx) / gScale + 0.5)
			local relY = math.floor(((tonumber(wy) or gy) - gy) / gScale + 0.5)
			ww = tonumber(ww) or 36
			wh = tonumber(wh) or 36

			if objId > 0 and not seenSlotObjId[objId] then
				seenSlotObjId[objId] = true
				slots[#slots + 1] = {
					objectId  = objId,
					widgetWin = wName,
					widgetId  = wId,
					liveImg   = nil,
					relX      = relX,
					relY      = relY,
					w         = ww,
					h         = wh,
				}
				if relY < gridMinY then gridMinY = relY end
				if (relY + wh) > gridMaxY then gridMaxY = relY + wh end
			elseif objId == 0 and isBtn then
				ctrlBtns[#ctrlBtns + 1] = {
					winName  = wName,
					widgetId = wId,
					relX     = relX,
					relY     = relY,
					w        = ww,
					h        = wh,
				}
			end
		end
	end

	-- Sort slots row-major (top-to-bottom, left-to-right; 14px row tolerance)
	table.sort(slots, function(a, b)
		if math.abs(a.relY - b.relY) > 14 then
			return a.relY < b.relY
		end
		return a.relX < b.relX
	end)

	-- BUG-350: Two-pass 1-to-1 live TileArt image binding:
	--   Pass 1: Exact <widgetWin>Image (buttontileart) & cached bindings (survives reparenting)
	--   Pass 2: Nearest unused rawImage by center-to-center Euclidean distance (<= 42px)
	local usedImg = {}
	for i = 1, #slots do
		local sl = slots[i]
		sl.slotIdx = i
		local liveImg = nil
		if DoesWindowNameExist(sl.widgetWin .. "Image") then
			liveImg = sl.widgetWin .. "Image"
		else
			local prevBind = bindCache[sl.widgetWin]
			if type(prevBind) == "table" and prevBind.objectId == sl.objectId and prevBind.img and not usedImg[prevBind.img] and DoesWindowNameExist(prevBind.img) then
				liveImg = prevBind.img
			else
				local oidBind = bindCache["oid:" .. tostring(sl.objectId)]
				if type(oidBind) == "string" and not usedImg[oidBind] and DoesWindowNameExist(oidBind) then
					liveImg = oidBind
				end
			end
		end
		if liveImg then
			sl.liveImg = liveImg
			usedImg[liveImg] = true
			bindCache[sl.widgetWin] = { img = liveImg, objectId = sl.objectId }
			bindCache["oid:" .. tostring(sl.objectId)] = liveImg
		end
	end

	for i = 1, #slots do
		local sl = slots[i]
		if not sl.liveImg then
			local bcx = sl.relX + sl.w * 0.5
			local bcy = sl.relY + sl.h * 0.5
			local bestDistSq = 42 * 42 + 1
			local bestImg = nil
			for r = 1, #rawImages do
				local ri = rawImages[r]
				if not usedImg[ri.winName] and ri.w > 2 and ri.w <= 96 and ri.h > 2 and ri.h <= 96 then
					local icx = ri.relX + ri.w * 0.5
					local icy = ri.relY + ri.h * 0.5
					local dx = icx - bcx
					local dy = icy - bcy
					local dSq = dx * dx + dy * dy
					if dSq < bestDistSq then
						bestDistSq = dSq
						bestImg = ri.winName
					end
				end
			end
			if bestImg then
				sl.liveImg = bestImg
				usedImg[bestImg] = true
				bindCache[sl.widgetWin] = { img = bestImg, objectId = sl.objectId }
				bindCache["oid:" .. tostring(sl.objectId)] = bestImg
			end
		end
	end

	-- BUG-350b: Record official center offset & resolved liveImg count for slot centering and late-init redraw
	local liveImgCount = 0
	for i = 1, #slots do
		local sl = slots[i]
		if sl.liveImg then
			liveImgCount = liveImgCount + 1
			local cRec = coordCache[sl.liveImg]
			if cRec and (cRec.w or 0) > 0 and (cRec.h or 0) > 0 then
				sl.imgOffX = math.floor(((cRec.relX + cRec.w * 0.5) - (sl.relX + sl.w * 0.5)) + 0.5)
				sl.imgOffY = math.floor(((cRec.relY + cRec.h * 0.5) - (sl.relY + sl.h * 0.5)) + 0.5)
				sl.tileId  = tonumber(cRec.tileId) or 0
			end
		end
	end

	-- Fallback grid bounds: NEVER let effGridMaxY collapse above the 5-row tray bottom on partial pages (e.g. 4/4 with 10 items!)
	local effGridMinY = (gridMinY < 90000) and gridMinY or math.floor(gh * 0.28)
	local effGridMaxY = math.max(gridMaxY, math.floor(gh * 0.68))

	-- Detect 6 upper category filter buttons (relY < effGridMinY)
	local upperBtns = {}
	for i = 1, #ctrlBtns do
		local b = ctrlBtns[i]
		if b.relY >= 8 and b.relY < (effGridMinY - 4) then
			upperBtns[#upperBtns + 1] = b
		end
	end
	table.sort(upperBtns, function(a, b)
		if math.abs(a.relY - b.relY) > 14 then
			return a.relY < b.relY
		end
		return a.relX < b.relX
	end)

	local catBtns = {}
	local usedBtn = {}
	-- Pass 1: match nearest label to the right of each upper button
	if type(labelEntries) == "table" and #labelEntries > 0 then
		for i = 1, #upperBtns do
			local b = upperBtns[i]
			local bestKey = nil
			local bestScore = 99999
			for j = 1, #labelEntries do
				local le = labelEntries[j]
				local k = MatchCategoryKeyFromText(le.text)
				if k and not catBtns[k] then
					local dy = math.abs((le.relY) - b.relY)
					local dx = le.relX - b.relX
					if dy <= 18 and dx >= -16 and dx <= 150 then
						local score = dy * 4 + math.abs(dx)
						if score < bestScore then
							bestScore = score
							bestKey = k
						end
					end
				end
			end
			if bestKey then
				catBtns[bestKey] = b
				usedBtn[b] = true
			end
		end
	end
	-- Pass 2: coordinate fallback order for any remaining unmatched upper buttons
	local fbIdx = 1
	for i = 1, #upperBtns do
		local b = upperBtns[i]
		if not usedBtn[b] then
			while fbIdx <= #OFFICIAL_CAT_FALLBACK_ORDER and catBtns[OFFICIAL_CAT_FALLBACK_ORDER[fbIdx]] do
				fbIdx = fbIdx + 1
			end
			if fbIdx <= #OFFICIAL_CAT_FALLBACK_ORDER then
				catBtns[OFFICIAL_CAT_FALLBACK_ORDER[fbIdx]] = b
				usedBtn[b] = true
				fbIdx = fbIdx + 1
			end
		end
	end

	-- Locate official "Add Jewelry" label and "Page X / Y" label coordinates for exact button binding (BUG-350b)
	local addLbl = nil
	local pageLbl = nil
	local foundExplicitPageLbl = false
	if type(labelEntries) == "table" then
		for j = 1, #labelEntries do
			local le = labelEntries[j]
			if le and le.text and le.winName then
				local low = string.lower(le.text)
				if not addLbl and (string.find(le.text, "宝石を追加", 1, true) or string.find(low, "add jewelry", 1, true)) then
					addLbl = le
				end
				local pa, pb = string.match(le.text, "(%d+)%s*/%s*(%d+)")
				if pa and pb then
					local na, nb = tonumber(pa) or 0, tonumber(pb) or 0
					local isItemLine = string.find(le.text, "アイテム", 1, true) or string.find(low, "item", 1, true)
					local isPageHint = string.find(le.text, "頁", 1, true) or string.find(le.text, "ページ", 1, true) or string.find(low, "page", 1, true)
					if not isItemLine and na >= 1 and nb >= 1 and na <= nb and nb <= 50 then
						if isPageHint or not foundExplicitPageLbl then
							pageLbl = le
							if isPageHint then foundExplicitPageLbl = true end
						end
					end
				end
			end
		end
	end

	-- Partition lower buttons (below full 5-row grid) into Page Row and Drawer Add Button
	local lowerBtns = {}
	for i = 1, #ctrlBtns do
		local b = ctrlBtns[i]
		if not usedBtn[b] and b.relY >= (effGridMaxY - 8) and b.relY <= (gh - 4) then
			lowerBtns[#lowerBtns + 1] = b
		end
	end

	-- Official "Add Jewelry" button: prefer proximity to "Add Jewelry" label, fallback to lowest center button
	local addBtn = nil
	if addLbl then
		local bestScore = 99999
		for i = 1, #ctrlBtns do
			local b = ctrlBtns[i]
			if not usedBtn[b] then
				local dy = math.abs(b.relY - addLbl.relY)
				local dx = addLbl.relX - b.relX
				if dy <= 24 and dx >= -24 and dx <= 160 then
					local sc = dy * 4 + math.abs(dx)
					if sc < bestScore then
						bestScore = sc
						addBtn = b
					end
				end
			end
		end
	end
	if not addBtn then
		local maxLowerY = -1
		for i = 1, #lowerBtns do
			local b = lowerBtns[i]
			local cx = b.relX + (b.w * 0.5)
			if cx >= (gw * 0.20) and cx <= (gw * 0.80) then
				if b.relY > maxLowerY then
					maxLowerY = b.relY
					addBtn = b
				end
			end
		end
	end

	-- Official Prev / Next page buttons (BUG-350b: lock onto Page label row first; never capture empty grid slots!)
	local pageBtns = {}
	if pageLbl then
		for i = 1, #ctrlBtns do
			local b = ctrlBtns[i]
			if not usedBtn[b] and b ~= addBtn and b.w <= 72 and b.h <= 72 then
				if math.abs(b.relY - pageLbl.relY) <= 24 then
					pageBtns[#pageBtns + 1] = b
				end
			end
		end
	end
	if #pageBtns == 0 then
		local pageBandBottom = addBtn and (addBtn.relY - 6) or (gh - 60)
		local maxPageRowY = -1
		for i = 1, #lowerBtns do
			local b = lowerBtns[i]
			if b ~= addBtn and b.relY <= pageBandBottom and b.w <= 72 and b.h <= 72 then
				if b.relY > maxPageRowY then
					maxPageRowY = b.relY
				end
			end
		end
		if maxPageRowY >= 0 then
			for i = 1, #lowerBtns do
				local b = lowerBtns[i]
				if b ~= addBtn and b.w <= 72 and b.h <= 72 and math.abs(b.relY - maxPageRowY) <= 16 then
					pageBtns[#pageBtns + 1] = b
				end
			end
		end
	end
	table.sort(pageBtns, function(a, b) return a.relX < b.relX end)

	local prevBtnWin, prevBtnId = nil, winId
	local nextBtnWin, nextBtnId = nil, winId
	if totalPages > 1 and #pageBtns >= 1 then
		-- BUG-350c (verified via live probe): Official OSI JewelryBoxGump places 4 buttons on y=350:
		--   [1] 16x16 (x=356) = First Page (<<)
		--   [2] 30x22 (x=376) = Prev Page  (<)
		--       label (x=416) = "ページ" / "Page"
		--   [3] 30x22 (x=526) = Next Page  (>)
		--   [4] 16x16 (x=560) = Last Page  (>>)
		-- Pick the two primary 30x22 Prev/Next arrow buttons (w >= 24, h >= 18) when present.
		local mainPageBtns = {}
		for i = 1, #pageBtns do
			local b = pageBtns[i]
			if b.w >= 24 and b.h >= 18 then
				mainPageBtns[#mainPageBtns + 1] = b
			end
		end
		local pool = (#mainPageBtns >= 2) and mainPageBtns or pageBtns
		if #pool == 1 then
			local pOnly = pool[1]
			if curPage <= 1 then
				nextBtnWin, nextBtnId = pOnly.winName, pOnly.widgetId
			elseif curPage >= totalPages then
				prevBtnWin, prevBtnId = pOnly.winName, pOnly.widgetId
			else
				local refX = pageLbl and pageLbl.relX or (gw * 0.5)
				if (pOnly.relX + pOnly.w * 0.5) >= refX then
					nextBtnWin, nextBtnId = pOnly.winName, pOnly.widgetId
				else
					prevBtnWin, prevBtnId = pOnly.winName, pOnly.widgetId
				end
			end
		else
			-- pool is sorted by relX ascending:
			--   - 2-button mainPageBtns: [1]=Prev (376), [2]=Next (526)
			--   - 4-button fallback:     [2]=Prev (376), [3]=Next (526)
			local pPrev = (#pool == 4) and pool[2] or pool[1]
			local pNext = (#pool == 4) and pool[3] or pool[#pool]
			if curPage > 1 and pPrev then
				prevBtnWin, prevBtnId = pPrev.winName, pPrev.widgetId
			end
			if curPage < totalPages and pNext then
				nextBtnWin, nextBtnId = pNext.winName, pNext.widgetId
			end
		end
	end

	-- Full-slot signature (detects ANY slot add/remove/swap/category change, not just first/last!)
	local idParts = {}
	for i = 1, #slots do
		idParts[i] = tostring(slots[i].objectId)
	end
	local pageSig = string.format("%d:%d:%d:%s", curPage, totalPages, #slots, table.concat(idParts, ","))
	local filterSig = tostring(totalItems) .. "/" .. tostring(totalPages)

	if JBF.DEBUG_PROBE_ENABLED == true then
		local dSig = string.format("%s|%s|%d|%d", tostring(winName), tostring(pageSig), #ctrlBtns, liveImgCount)
		if dSig ~= JBF._LastDiagSig then
			JBF._LastDiagSig = dSig
			ProbeLog("SCAN", string.format(
				"win=%s gid=%s winId=%s dim=%dx%d scale=%.2f page=%d/%d items=%d/%d slots=%d liveImgs=%d rawImgs=%d ctrlBtns=%d effY=%d..%d",
				tostring(winName), tostring(gumpId), tostring(winId), gw, gh, gScale,
				curPage, totalPages, totalItems, maxItems, #slots, liveImgCount, #rawImages, #ctrlBtns, effGridMinY, effGridMaxY
			))
			if type(labelEntries) == "table" then
				for j = 1, #labelEntries do
					local le = labelEntries[j]
					if le then
						ProbeLog("LBL", string.format("#%d win=%s pos=%d,%d txt=[%s]", j, tostring(le.winName), tonumber(le.relX) or 0, tonumber(le.relY) or 0, tostring(le.text or "")))
					end
				end
			end
			for i = 1, #ctrlBtns do
				local b = ctrlBtns[i]
				ProbeLog("BTN", string.format("#%d win=%s id=%s pos=%d,%d size=%dx%d", i, tostring(b.winName), tostring(b.widgetId), b.relX, b.relY, b.w, b.h))
			end
			local catParts = {}
			for k, b in pairs(catBtns) do
				catParts[#catParts + 1] = string.format("%s=%s(%d,%d)", k, tostring(b.winName), b.relX, b.relY)
			end
			ProbeLog("MAP", string.format(
				"prev=%s(%s) next=%s(%s) add=%s(%s) pageLbl=%s addLbl=%s cats={%s}",
				tostring(prevBtnWin), tostring(prevBtnId),
				tostring(nextBtnWin), tostring(nextBtnId),
				tostring(addBtn and addBtn.winName or nil), tostring(addBtn and addBtn.widgetId or nil),
				tostring(pageLbl and (tostring(pageLbl.relX) .. "," .. tostring(pageLbl.relY) .. ":" .. tostring(pageLbl.text)) or "nil"),
				tostring(addLbl and (tostring(addLbl.relX) .. "," .. tostring(addLbl.relY) .. ":" .. tostring(addLbl.text)) or "nil"),
				table.concat(catParts, ", ")
			))
		end
	end

	return {
		gumpId      = gumpId,
		winName     = winName,
		winId       = winId,
		gw          = gw,
		gh          = gh,
		scale       = gScale,
		curPage     = curPage,
		totalPages  = totalPages,
		totalItems  = totalItems,
		maxItems    = maxItems,
		filterSig    = filterSig,
		pageSig      = pageSig,
		liveImgCount = liveImgCount,
		slots        = slots,
		catBtns     = catBtns,
		addBtnWin   = addBtn and addBtn.winName or nil,
		addBtnId    = addBtn and addBtn.widgetId or winId,
		prevBtnWin  = prevBtnWin,
		prevBtnId   = prevBtnId,
		nextBtnWin  = nextBtnWin,
		nextBtnId   = nextBtnId,
	}
end

----------------------------------------------------------------
-- 3. Live Official TileArt Image Reparenting (Zero-Leak Pool)
----------------------------------------------------------------
function JBF.DetachLiveGumpImages(targetRawWin)
	for imgWin, info in pairs(JBF._AttachedImages) do
		local matchTarget = (targetRawWin == nil)
			or (info and (info.rawWin == targetRawWin or info.origParent == targetRawWin))
		if matchTarget then
			if DoesWindowNameExist(imgWin) then
				pcall(WindowSetShowing, imgWin, false)
				if info and info.origScale and WindowSetScale then
					pcall(WindowSetScale, imgWin, info.origScale)
				end
				if info and info.origParent and info.origParent ~= "" and DoesWindowNameExist(info.origParent) and WindowSetParent then
					pcall(WindowSetParent, imgWin, info.origParent)
				end
			end
			JBF._AttachedImages[imgWin] = nil
		end
	end
	if targetRawWin and targetRawWin ~= "" then
		if JBF._RawImageCoords then JBF._RawImageCoords[targetRawWin] = nil end
		if JBF._SlotImageBindings then JBF._SlotImageBindings[targetRawWin] = nil end
	else
		JBF._RawImageCoords    = {}
		JBF._SlotImageBindings = {}
	end
end

local function SyncSlotItemVisual(slotUI, slotData, rawGumpWin, curScale)
	local sprName = slotUI.sprite
	local btnName = slotUI.btn

	if not slotData then
		if DoesWindowNameExist(sprName) then
			WindowSetShowing(sprName, false)
		end
		return
	end

	local liveImgWin = slotData.liveImg
	if liveImgWin and DoesWindowNameExist(liveImgWin) and WindowSetParent then
		if DoesWindowNameExist(sprName) then
			WindowSetShowing(sprName, false)
		end
		local rec = JBF._AttachedImages[liveImgWin]
		if not rec then
			local origParent = rawGumpWin
			if WindowGetParent then
				local okP, curP = pcall(WindowGetParent, liveImgWin)
				if okP and type(curP) == "string" and curP ~= "" and curP ~= JBF.WIN_NAME then
					origParent = curP
				end
			end
			local origScale = (WindowGetScale and tonumber(WindowGetScale(liveImgWin))) or 1.0
			rec = {
				origParent = origParent,
				origScale  = origScale,
				slotIdx    = slotUI.idx,
				rawWin     = rawGumpWin,
				widgetWin  = slotData.widgetWin,
				objectId   = slotData.objectId,
			}
			JBF._AttachedImages[liveImgWin] = rec
		else
			rec.slotIdx   = slotUI.idx
			rec.rawWin    = rawGumpWin
			rec.widgetWin = slotData.widgetWin
			rec.objectId  = slotData.objectId
		end
		pcall(WindowSetParent, liveImgWin, JBF.WIN_NAME)
		-- BUG-350: Guard against abnormal 0x0 dimensions after reparenting
		local curW, curH = WindowGetDimensions(liveImgWin)
		if (tonumber(curW) or 0) <= 0 or (tonumber(curH) or 0) <= 0 then
			local cMap = JBF._RawImageCoords and JBF._RawImageCoords[rawGumpWin] or nil
			local cRec = cMap and cMap[liveImgWin] or nil
			if cRec and (tonumber(cRec.w) or 0) > 0 and (tonumber(cRec.h) or 0) > 0 then
				pcall(WindowSetDimensions, liveImgWin, cRec.w, cRec.h)
			end
		end
		WindowClearAnchors(liveImgWin)
		-- BUG-350b: Center EC top-aligned TileArt (e.g. Ring 5x6px at y=1 inside 44x44 canvas)
		-- inside the 50x52 velvet slot using LegacyBBox -> official relative offset -> fallback.
		local offX, offY = 0, 0
		local cMap = JBF._RawImageCoords and JBF._RawImageCoords[rawGumpWin] or nil
		local cRec = cMap and cMap[liveImgWin] or nil
		local imgW = (cRec and tonumber(cRec.w)) or tonumber(curW) or 44
		local imgH = (cRec and tonumber(cRec.h)) or tonumber(curH) or 44
		local tileId = tonumber(slotData.tileId) or (cRec and tonumber(cRec.tileId)) or 0
		if tileId <= 0 and WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[slotData.objectId] then
			tileId = tonumber(WindowData.ObjectInfo[slotData.objectId].objectType) or 0
		end
		local centeredByBBox = false
		if tileId > 0 and imgW >= 32 and imgH >= 32 and EquipmentData and EquipmentData.GetLegacyBBox then
			local bb = EquipmentData.GetLegacyBBox(tileId)
			if bb and bb.w > 0 and bb.h > 0 and bb.w <= imgW and bb.h <= imgH then
				offX = math.floor((imgW * 0.5) - (bb.x + bb.w * 0.5) + 0.5)
				offY = math.floor((imgH * 0.5) - (bb.y + bb.h * 0.5) + 0.5)
				centeredByBBox = true
			end
		end
		if not centeredByBBox then
			local oX = tonumber(slotData.imgOffX) or 0
			local oY = tonumber(slotData.imgOffY) or 0
			if math.abs(oX) >= 3 or math.abs(oY) >= 5 then
				offX, offY = oX, oY
			elseif imgH >= 40 then
				offY = 12
			end
		end
		if offX < -22 then offX = -22 elseif offX > 22 then offX = 22 end
		if offY < -22 then offY = -22 elseif offY > 22 then offY = 22 end
		WindowAddAnchor(liveImgWin, "center", btnName, "center", offX, offY)
		if WindowSetLayer and Window and Window.Layers and Window.Layers.OVERLAY then
			pcall(WindowSetLayer, liveImgWin, Window.Layers.OVERLAY)
		end
		if WindowSetHandleInput then
			pcall(WindowSetHandleInput, liveImgWin, false)
		end
		if WindowSetScale then
			pcall(WindowSetScale, liveImgWin, curScale or 1.0)
		end
		WindowSetAlpha(liveImgWin, 1.0)
		WindowSetShowing(liveImgWin, true)
		if WindowForceProcessAnchors then
			pcall(WindowForceProcessAnchors, liveImgWin)
		end
		return
	end

	-- Fallback: ContainerWindow.EnsureObjectInfo + EquipmentData.UpdateItemIcon (Rule 5 Hue zero-guard)
	if DoesWindowNameExist(sprName) then
		if ContainerWindow and ContainerWindow.EnsureObjectInfo then
			pcall(ContainerWindow.EnsureObjectInfo, slotData.objectId)
		end
		local oInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[slotData.objectId]
		if oInfo and EquipmentData and EquipmentData.UpdateItemIcon then
			WindowClearAnchors(sprName)
			WindowAddAnchor(sprName, "center", btnName, "center", 0, 0)
			pcall(EquipmentData.UpdateItemIcon, sprName, oInfo)
			local h = oInfo.hue
			if type(h) == "table" and ((tonumber(h.r) or 0) > 0 or (tonumber(h.g) or 0) > 0 or (tonumber(h.b) or 0) > 0) then
				WindowSetTintColor(sprName, tonumber(h.r) or 255, tonumber(h.g) or 255, tonumber(h.b) or 255)
			else
				WindowSetTintColor(sprName, 255, 255, 255)
			end
			WindowSetAlpha(sprName, 1.0)
			WindowSetShowing(sprName, true)
		else
			WindowSetShowing(sprName, false)
		end
	end
end

----------------------------------------------------------------
-- 4. Button / Widget Style Helpers
----------------------------------------------------------------
local function ApplyPaletteToButton(btnName, pal, labelText, tooltipText, fontScale, enabled)
	if not btnName or not DoesWindowNameExist(btnName) then return end
	local UI = Artemis and Artemis.UI
	local isEnabled = (enabled ~= false)

	if UI and UI.Buttons and UI.Buttons[btnName] then
		local meta = UI.Buttons[btnName]
		meta.style          = "custom"
		meta.bg             = pal.bg
		meta.border         = pal.border
		meta.hoverBg        = pal.hoverBg
		meta.hoverBorder    = pal.hoverBdr
		meta.rawBg          = nil
		meta.rawBorder      = nil
		meta.rawHoverBg     = nil
		meta.rawHoverBorder = nil
		meta.textColor      = pal.text
		meta.disabled       = not isEnabled
		if tooltipText ~= nil then
			meta.tooltip = tooltipText
		end
	end

	if DoesWindowNameExist(btnName .. "Border") then
		WindowSetTintColor(btnName .. "Border", pal.border.r, pal.border.g, pal.border.b)
		WindowSetAlpha(btnName .. "Border", pal.border.a or 1.0)
	end
	if DoesWindowNameExist(btnName .. "BG") then
		WindowSetTintColor(btnName .. "BG", pal.bg.r, pal.bg.g, pal.bg.b)
		WindowSetAlpha(btnName .. "BG", pal.bg.a or 1.0)
	end
	if DoesWindowNameExist(btnName .. "Label") then
		if labelText ~= nil then
			LabelSetText(btnName .. "Label", W(labelText))
		end
		LabelSetTextColor(btnName .. "Label", pal.text.r, pal.text.g, pal.text.b)
		if fontScale then
			local w, h = WindowGetDimensions(btnName)
			local effScale = fontScale * (JBF.Scale or 1.0)
			local rawW = math.max(16, math.floor(((tonumber(w) or 60) - 4) / fontScale))
			local rawH = math.max(14, math.floor(((tonumber(h) or 22) - 2) / fontScale))
			WindowSetDimensions(btnName .. "Label", rawW, rawH)
			WindowSetScale(btnName .. "Label", effScale)
			WindowClearAnchors(btnName .. "Label")
			WindowAddAnchor(btnName .. "Label", "center", btnName, "center", 0, 0)
		end
	end
end

local function CreateCustomButton(parent, name, onClickFn, onHoverFn, onHoverEndFn)
	if not DoesWindowNameExist(name) then
		CreateWindowFromTemplate(name, "ArtemisSlimButtonTemplate", parent)
	end
	WindowSetHandleInput(name, true)
	if DoesWindowNameExist(name .. "Label") then
		LabelSetFont(name .. "Label", "UO_DefaultText", WindowUtils.FONT_DEFAULT_TEXT_LINESPACING or 16)
	end
	if Artemis and Artemis.UI and Artemis.UI.Buttons then
		Artemis.UI.Buttons[name] = {
			rootWindow  = parent,
			style       = "custom",
			onClick     = onClickFn,
			onHover     = onHoverFn,
			onHoverEnd  = onHoverEndFn,
			tooltip     = "",
		}
	end
	return name
end

local function PlaceChild(winName, parent, x, y, w, h)
	if not winName or not DoesWindowNameExist(winName) then return end
	WindowSetDimensions(winName, w, h)
	WindowClearAnchors(winName)
	WindowAddAnchor(winName, "topleft", parent, "topleft", x, y)
end

local function CreateSlotNode(parent, idx)
	local base = JBF.WIN_NAME .. "Slot_" .. tostring(idx)
	local btn = CreateCustomButton(
		parent,
		base,
		function()
			local uiSlot = JBF.SlotsUI[idx]
			local sd = uiSlot and uiSlot.boundSlot
			local g = JBF.ActiveGump
			if not sd or not g or not sd.widgetWin or not DoesWindowNameExist(sd.widgetWin) then
				return
			end
			if ItemProperties and ItemProperties.ClearMouseOverItem then
				pcall(ItemProperties.ClearMouseOverItem)
			end
			JBF.DetachLiveGumpImages()
			if GenericGumpOnClicked then
				if GenericGump and GenericGump.NoteProgrammaticClick then GenericGump.NoteProgrammaticClick() end
				pcall(GenericGumpOnClicked, sd.widgetId or g.winId, sd.widgetWin)
			end
		end,
		function()
			local uiSlot = JBF.SlotsUI[idx]
			local sd = uiSlot and uiSlot.boundSlot
			if sd and sd.objectId and sd.objectId > 0 and ItemProperties and ItemProperties.SetActiveItem then
				pcall(ItemProperties.SetActiveItem, {
					windowName = base,
					itemId     = sd.objectId,
					itemType   = WindowData.ItemProperties.TYPE_ITEM,
					detail     = ItemProperties.DETAIL_LONG,
				})
			end
		end,
		function()
			if ItemProperties and ItemProperties.ClearMouseOverItem then
				pcall(ItemProperties.ClearMouseOverItem)
			end
		end
	)
	if DoesWindowNameExist(btn .. "Label") then
		LabelSetText(btn .. "Label", L"")
	end

	-- Fallback TileArt sprite (shown only if live <widgetWin>Image is unavailable)
	local spr = base .. "Sprite"
	if not DoesWindowNameExist(spr) then
		CreateWindowFromTemplate(spr, "ArtemisItemSpriteTemplate", parent)
	end
	WindowSetHandleInput(spr, false)
	WindowSetShowing(spr, false)

	-- Dim overlay (non-matching items)
	local dim = base .. "Dim"
	if not DoesWindowNameExist(dim) then
		CreateWindowFromTemplate(dim, "ArtemisOverlayRectTemplate", parent)
	end
	WindowSetHandleInput(dim, false)
	if WindowSetLayer and Window and Window.Layers and Window.Layers.OVERLAY then
		WindowSetLayer(dim, Window.Layers.OVERLAY)
	end
	WindowClearAnchors(dim)
	WindowAddAnchor(dim, "topleft", btn, "topleft", 1, 1)
	WindowAddAnchor(dim, "bottomright", btn, "bottomright", -1, -1)
	WindowSetTintColor(dim, 6, 9, 14)
	WindowSetAlpha(dim, 0.42)
	WindowSetShowing(dim, false)

	-- 4-edge HIT highlight border (3px; explicit WindowSetDimensions required because ArtemisOverlayRectTemplate defaults to 0x0!)
	local edges = {}
	local edgeDefs = {
		{ k = "T", w = 50, h = 3,  p1 = "topleft",    p2 = "topright"    },
		{ k = "B", w = 50, h = 3,  p1 = "bottomleft", p2 = "bottomright" },
		{ k = "L", w = 3,  h = 52, p1 = "topleft",    p2 = "bottomleft"  },
		{ k = "R", w = 3,  h = 52, p1 = "topright",   p2 = "bottomright" },
	}
	for e = 1, #edgeDefs do
		local ed = edgeDefs[e]
		local eWin = base .. "Edge" .. ed.k
		if not DoesWindowNameExist(eWin) then
			CreateWindowFromTemplate(eWin, "ArtemisOverlayRectTemplate", parent)
		end
		WindowSetHandleInput(eWin, false)
		if WindowSetLayer and Window and Window.Layers and Window.Layers.OVERLAY then
			WindowSetLayer(eWin, Window.Layers.OVERLAY)
		end
		WindowSetDimensions(eWin, ed.w, ed.h)
		WindowClearAnchors(eWin)
		WindowAddAnchor(eWin, ed.p1, btn, ed.p1, 0, 0)
		WindowAddAnchor(eWin, ed.p2, btn, ed.p2, 0, 0)
		WindowSetAlpha(eWin, 1.0)
		WindowSetShowing(eWin, false)
		edges[e] = eWin
	end

	-- Small top-left HIT badge
	local badgeBg = base .. "BadgeBG"
	if not DoesWindowNameExist(badgeBg) then
		CreateWindowFromTemplate(badgeBg, "ArtemisOverlayRectTemplate", parent)
	end
	WindowSetHandleInput(badgeBg, false)
	if WindowSetLayer and Window and Window.Layers and Window.Layers.OVERLAY then
		WindowSetLayer(badgeBg, Window.Layers.OVERLAY)
	end
	WindowSetDimensions(badgeBg, 24, 12)
	WindowClearAnchors(badgeBg)
	WindowAddAnchor(badgeBg, "topleft", btn, "topleft", 2, 2)
	WindowSetAlpha(badgeBg, 0.94)
	WindowSetShowing(badgeBg, false)

	local badgeLbl = base .. "BadgeLbl"
	if not DoesWindowNameExist(badgeLbl) then
		CreateWindowFromTemplate(badgeLbl, "ArtemisFieldLabelTemplate", parent)
	end
	WindowSetHandleInput(badgeLbl, false)
	if WindowSetLayer and Window and Window.Layers and Window.Layers.OVERLAY then
		WindowSetLayer(badgeLbl, Window.Layers.OVERLAY)
	end
	WindowSetDimensions(badgeLbl, 36, 16)
	WindowClearAnchors(badgeLbl)
	WindowAddAnchor(badgeLbl, "topleft", btn, "topleft", 2, 2)
	LabelSetText(badgeLbl, W("HIT"))
	WindowSetShowing(badgeLbl, false)

	return {
		idx       = idx,
		btn       = btn,
		sprite    = spr,
		dim       = dim,
		edges     = edges,
		badgeBg   = badgeBg,
		badgeLbl  = badgeLbl,
		boundSlot = nil,
	}
end

----------------------------------------------------------------
-- 5. Button Action Handlers
----------------------------------------------------------------
local function OnClickCycleSkin()
	local idx = 1
	for i = 1, #JBF.SKIN_ORDER do
		if JBF.SKIN_ORDER[i] == JBF.SkinKey then
			idx = i
			break
		end
	end
	local nextIdx = (idx % #JBF.SKIN_ORDER) + 1
	JBF.SkinKey = JBF.SKIN_ORDER[nextIdx]
	SaveSkinSetting()
	JBF._LastSkinApplied = ""
	JBF.RefreshCustomWindow()
end

local function SetScale(newScale)
	local sc = tonumber(newScale)
	if not sc then return end
	if math.abs((JBF.Scale or 1.0) - sc) < 0.005 then return end
	JBF.Scale = sc
	SaveScaleSetting()
	if DoesWindowNameExist(JBF.WIN_NAME) then
		WindowSetScale(JBF.WIN_NAME, JBF.Scale)
		ClampWindowToScreen(JBF.WIN_NAME, true)
	end
	JBF._LastSkinApplied = ""
	JBF.RefreshCustomWindow()
end

local function OnClickCycleScale()
	local cur = JBF.Scale or 1.00
	local idx = 2
	for i = 1, #JBF.SCALES do
		if math.abs(JBF.SCALES[i] - cur) < 0.05 then
			idx = i
			break
		end
	end
	local nextIdx = (idx % #JBF.SCALES) + 1
	SetScale(JBF.SCALES[nextIdx])
end

function JBF.CloseJewelryBox()
	local g = JBF.ActiveGump
	JBF.ScanState = nil
	JBF.JumpState = nil
	JBF._HasPendingSlots = false
	JBF._PendingSlotIds  = nil
	JBF._OplDirty = false

	if ItemProperties and ItemProperties.ClearMouseOverItem then
		pcall(ItemProperties.ClearMouseOverItem)
	end
	JBF.DetachLiveGumpImages()

	if g and g.winName and DoesWindowNameExist(g.winName) then
		local gid = (WindowGetId and tonumber(WindowGetId(g.winName))) or g.winId or g.gumpId or 0
		if gid and gid ~= 0 and GenericGumpOnRClicked then
			pcall(GenericGumpOnRClicked, gid)
		end
		if DoesWindowNameExist(g.winName) then
			pcall(DestroyWindow, g.winName)
		end
	end

	JBF.ActiveGump = nil
	if DoesWindowNameExist(JBF.WIN_NAME) then
		WindowSetShowing(JBF.WIN_NAME, false)
	end
	if Artemis and Artemis.ContainerSearch and Artemis.ContainerSearch.OnJewelryBoxClosed then
		pcall(Artemis.ContainerSearch.OnJewelryBoxClosed)
	end
end

local function OnClickCategoryTab(catKey)
	local g = JBF.ActiveGump
	if not g or not g.catBtns then return end
	local b = g.catBtns[catKey]
	if not b or not b.winName or not DoesWindowNameExist(b.winName) then
		NotifyToast("カテゴリ切替ボタンを検出できませんでした。", "Could not locate category filter button.", 33)
		return
	end
	JBF.StopFullPageScan(false)
	JBF.JumpState = nil
	JBF._SelectedCat = catKey
	ProbeLog("CLICK_CAT", string.format("cat=%s win=%s id=%s exists=%s", tostring(catKey), tostring(b.winName), tostring(b.widgetId or g.winId), tostring(DoesWindowNameExist(b.winName))))
	if GenericGumpOnClicked then
		if GenericGump and GenericGump.NoteProgrammaticClick then GenericGump.NoteProgrammaticClick() end
		pcall(GenericGumpOnClicked, b.widgetId or g.winId, b.winName)
	end
	JBF.RefreshCustomWindow()
end

local function OnClickAddJewelry()
	local g = JBF.ActiveGump
	if not g or not g.addBtnWin or not DoesWindowNameExist(g.addBtnWin) then
		NotifyToast("宝石追加ボタンを検出できませんでした。", "Could not locate the Add Jewelry button.", 33)
		return
	end
	if GenericGumpOnClicked then
		if GenericGump and GenericGump.NoteProgrammaticClick then GenericGump.NoteProgrammaticClick() end
		pcall(GenericGumpOnClicked, g.addBtnId or g.winId, g.addBtnWin)
	end
end

local function OnClickDetailSearch()
	if Artemis and Artemis.ContainerSearch and Artemis.ContainerSearch.OpenForJewelryBox then
		Artemis.ContainerSearch.OpenForJewelryBox()
	end
end

local function OnClickFullPageScan()
	if JBF.ScanState and JBF.ScanState.active then
		JBF.StopFullPageScan(true)
	else
		JBF.StartFullPageScan()
	end
end

local function OnClickToggleDim()
	JBF.DimUnmatched = not (JBF.DimUnmatched == true)
	SaveDimSetting()
	JBF.RefreshCustomWindow()
end

local function OnClickClearCriteria()
	if Artemis and Artemis.ContainerSearch and Artemis.ContainerSearch.ClearCriteria then
		Artemis.ContainerSearch.ClearCriteria()
	end
	JBF.RefreshCustomWindow()
end

local function ClickPageButton(g, direction)
	if not g or not GenericGumpOnClicked then return false end
	-- BUG-350b: Do NOT detach live images before the server responds (prevents blanking if OSI drops click);
	-- OnFastTick detaches old images automatically as soon as the new page gump arrives.
	if direction == "next" and g.nextBtnWin and DoesWindowNameExist(g.nextBtnWin) then
		ProbeLog("CLICK_PAGE", string.format("dir=next curPage=%d/%d win=%s id=%s", g.curPage or 0, g.totalPages or 0, tostring(g.nextBtnWin), tostring(g.nextBtnId or g.winId)))
		if GenericGump and GenericGump.NoteProgrammaticClick then GenericGump.NoteProgrammaticClick() end
		pcall(GenericGumpOnClicked, g.nextBtnId or g.winId, g.nextBtnWin)
		return true
	elseif direction == "prev" and g.prevBtnWin and DoesWindowNameExist(g.prevBtnWin) then
		ProbeLog("CLICK_PAGE", string.format("dir=prev curPage=%d/%d win=%s id=%s", g.curPage or 0, g.totalPages or 0, tostring(g.prevBtnWin), tostring(g.prevBtnId or g.winId)))
		if GenericGump and GenericGump.NoteProgrammaticClick then GenericGump.NoteProgrammaticClick() end
		pcall(GenericGumpOnClicked, g.prevBtnId or g.winId, g.prevBtnWin)
		return true
	end
	ProbeLog("CLICK_PAGE_MISS", string.format("dir=%s prev=%s next=%s", tostring(direction), tostring(g.prevBtnWin), tostring(g.nextBtnWin)))
	return false
end

local function OnClickPrevPage()
	local g = JBF.ActiveGump
	if not g or not g.prevBtnWin then return end
	JBF.StopFullPageScan(false)
	JBF.JumpState = nil
	ClickPageButton(g, "prev")
end

local function OnClickNextPage()
	local g = JBF.ActiveGump
	if not g or not g.nextBtnWin then return end
	JBF.StopFullPageScan(false)
	JBF.JumpState = nil
	ClickPageButton(g, "next")
end

----------------------------------------------------------------
-- 6. Custom Window Construction & Skin Layout Application
----------------------------------------------------------------
local function CreateSimpleLabel(parent, name, align)
	if not DoesWindowNameExist(name) then
		CreateWindowFromTemplate(name, "ArtemisFieldLabelTemplate", parent)
	end
	WindowSetHandleInput(name, false)
	if WindowSetLayer and Window and Window.Layers and Window.Layers.OVERLAY then
		WindowSetLayer(name, Window.Layers.OVERLAY)
	end
	LabelSetFont(name, "UO_DefaultText", WindowUtils.FONT_DEFAULT_TEXT_LINESPACING or 16)
	if LabelSetTextAlign and align then
		pcall(LabelSetTextAlign, name, align)
	end
	WindowSetShowing(name, true)
	return name
end

local function PlaceLabel(lblName, parent, x, y, w, h, fontScale)
	if not lblName or not DoesWindowNameExist(lblName) then return end
	local fs = fontScale or 0.78
	local effScale = fs * (JBF.Scale or 1.0)
	local rawW = math.max(16, math.floor(w / fs))
	local rawH = math.max(16, math.floor(h / fs))
	WindowSetDimensions(lblName, rawW, rawH)
	WindowSetScale(lblName, effScale)
	WindowClearAnchors(lblName)
	WindowAddAnchor(lblName, "topleft", parent, "topleft", x, y)
end

local function EnsureCustomWindowBuilt()
	if JBF.WindowBuilt and DoesWindowNameExist(JBF.WIN_NAME) then
		return true
	end
	local UI = Artemis and Artemis.UI
	if not UI or not UI.CreateWindow then
		return false
	end

	local win = JBF.WIN_NAME
	UI.CreateWindow({
		name       = win,
		width      = JBF.WIN_W,
		height     = JBF.WIN_H,
		point      = "topleft",
		x          = 200,
		y          = 120,
		visible    = false,
		movable    = true,
		savePos    = false,
		layer      = "default",
		popable    = true,
		onLButtonUp = function()
			ClampWindowToScreen(win, true)
		end,
		onCtrlWheel = function(_, _, _, delta)
			local nextScale = UI.StepChoiceValue(JBF.Scale or 1.00, JBF.SCALES, delta)
			if nextScale then
				SetScale(nextScale)
			end
		end,
		onRClick = function()
			JBF.CloseJewelryBox()
		end,
	})

	-- Hide rectangular template chrome so ONLY our illustrated DDS frame renders
	local hideParts = { win .. "Border", win .. "BG", win .. "BGStripe", win .. "Accent" }
	for i = 1, #hideParts do
		if DoesWindowNameExist(hideParts[i]) then
			WindowSetAlpha(hideParts[i], 0.0)
			WindowSetShowing(hideParts[i], false)
		end
	end

	-- Illustrated 768x668 BGRA Frame rendered into 640x556
	local bgWin = win .. "FrameBG"
	if not DoesWindowNameExist(bgWin) then
		CreateWindowFromTemplate(bgWin, "ArtemisBookBgTemplate", win)
	end
	WindowClearAnchors(bgWin)
	WindowAddAnchor(bgWin, "topleft", win, "topleft", 0, 0)
	DynamicImageSetTextureDimensions(bgWin, JBF.TEX_W, JBF.TEX_H)
	DynamicImageSetTextureScale(bgWin, 1.0)
	WindowSetDimensions(bgWin, JBF.WIN_W, JBF.WIN_H)
	WindowSetTintColor(bgWin, 255, 255, 255)
	WindowSetShowing(bgWin, true)

	local ctrl = {
		bg        = bgWin,
		titleLbl  = CreateSimpleLabel(win, win .. "TitleLbl",  "left"),
		countLbl  = CreateSimpleLabel(win, win .. "CountLbl",  "left"),
		statusLbl = CreateSimpleLabel(win, win .. "StatusLbl", "right"),
		pageLbl   = CreateSimpleLabel(win, win .. "PageLbl",   "center"),
		btnSkin   = CreateCustomButton(win, win .. "BtnSkin",   OnClickCycleSkin),
		btnScale  = CreateCustomButton(win, win .. "BtnScale",  OnClickCycleScale),
		btnClose  = CreateCustomButton(win, win .. "BtnClose",  JBF.CloseJewelryBox),
		btnSearch = CreateCustomButton(win, win .. "BtnSearch", OnClickDetailSearch),
		btnScan   = CreateCustomButton(win, win .. "BtnScan",   OnClickFullPageScan),
		btnDim    = CreateCustomButton(win, win .. "BtnDim",    OnClickToggleDim),
		btnClear  = CreateCustomButton(win, win .. "BtnClear",  OnClickClearCriteria),
		btnPrev   = CreateCustomButton(win, win .. "BtnPrev",   OnClickPrevPage),
		btnNext   = CreateCustomButton(win, win .. "BtnNext",   OnClickNextPage),
		btnAdd    = CreateCustomButton(win, win .. "BtnAdd",    OnClickAddJewelry),
		catBtns   = {},
	}

	for i = 1, #CATEGORY_DEFS do
		local cd = CATEGORY_DEFS[i]
		local cKey = cd.key
		ctrl.catBtns[cKey] = CreateCustomButton(win, win .. "Cat_" .. cKey, function()
			OnClickCategoryTab(cKey)
		end)
	end

	JBF.Controls = ctrl

	-- Fixed 50-slot velvet tray pool
	for i = 1, JBF.MAX_SLOTS do
		JBF.SlotsUI[i] = CreateSlotNode(win, i)
	end

	WindowSetScale(win, JBF.Scale or 1.00)
	RestoreWindowPosition(win)
	WindowSetShowing(win, false)

	JBF.WindowBuilt = true
	JBF._LastSkinApplied = ""
	return true
end

local function ApplySkinGeometry()
	local win = JBF.WIN_NAME
	local ctrl = JBF.Controls
	if not JBF.WindowBuilt or not ctrl or not DoesWindowNameExist(win) then return end

	local skin = GetSkin()
	local sig = string.format("%s|%.2f", skin.key, JBF.Scale or 1.0)
	if sig == JBF._LastSkinApplied then
		return
	end
	JBF._LastSkinApplied = sig

	-- Apply window scale & background illustration texture
	WindowSetScale(win, JBF.Scale or 1.0)
	DynamicImageSetTexture(ctrl.bg, skin.tex, 0, 0)
	DynamicImageSetTextureDimensions(ctrl.bg, JBF.TEX_W, JBF.TEX_H)
	DynamicImageSetTextureScale(ctrl.bg, 1.0)
	WindowSetDimensions(ctrl.bg, JBF.WIN_W, JBF.WIN_H)
	WindowSetTintColor(ctrl.bg, 255, 255, 255)

	-- 1. Header Band (2 rows inside skin inner frame)
	local h = skin.hdr
	local hRow1Y = h.y + 4
	local hRow2Y = h.y + 32

	PlaceLabel(ctrl.titleLbl, win, h.x + 6,   hRow1Y + 2, 114, 22, 0.84)
	PlaceLabel(ctrl.countLbl, win, h.x + 122, hRow1Y + 4, 116, 20, 0.74)
	LabelSetTextColor(ctrl.titleLbl, skin.titleColor.r, skin.titleColor.g, skin.titleColor.b)
	LabelSetTextColor(ctrl.countLbl, skin.subColor.r, skin.subColor.g, skin.subColor.b)

	local rightEdge = h.x + h.w - 4
	local closeW = 24
	local scaleW = 46
	local skinW  = 128
	PlaceChild(ctrl.btnClose, win, rightEdge - closeW,                            hRow1Y, closeW, 22)
	PlaceChild(ctrl.btnScale, win, rightEdge - closeW - 4 - scaleW,               hRow1Y, scaleW, 22)
	PlaceChild(ctrl.btnSkin,  win, rightEdge - closeW - 4 - scaleW - 4 - skinW,   hRow1Y, skinW,  22)

	-- 6 Category Tabs evenly distributed across header inner width
	local tabGap = 4
	local tabAreaW = h.w - 8
	local tabW = math.floor((tabAreaW - tabGap * (#CATEGORY_DEFS - 1)) / #CATEGORY_DEFS)
	local tabX = h.x + 4
	for i = 1, #CATEGORY_DEFS do
		local cd = CATEGORY_DEFS[i]
		local thisW = (i == #CATEGORY_DEFS) and (h.x + h.w - 4 - tabX) or tabW
		PlaceChild(ctrl.catBtns[cd.key], win, tabX, hRow2Y, thisW, 24)
		tabX = tabX + thisW + tabGap
	end

	-- 2. Center 10x5 (50 Slots) Velvet Tray
	local gr = skin.grid
	local totalGridW = gr.cols * gr.cellW + (gr.cols - 1) * gr.gapX
	local startX = gr.x + math.floor((gr.w - totalGridW) * 0.5)
	local startY = gr.y
	local badgeLblScale = 0.60 * (JBF.Scale or 1.0)
	for i = 1, JBF.MAX_SLOTS do
		local uiSlot = JBF.SlotsUI[i]
		if uiSlot then
			local col = (i - 1) % gr.cols
			local row = math.floor((i - 1) / gr.cols)
			local sx = startX + col * (gr.cellW + gr.gapX)
			local sy = startY + row * (gr.cellH + gr.gapY)
			PlaceChild(uiSlot.btn, win, sx, sy, gr.cellW, gr.cellH)
			if uiSlot.edges and #uiSlot.edges == 4 then
				WindowSetDimensions(uiSlot.edges[1], gr.cellW, 3)
				WindowSetDimensions(uiSlot.edges[2], gr.cellW, 3)
				WindowSetDimensions(uiSlot.edges[3], 3, gr.cellH)
				WindowSetDimensions(uiSlot.edges[4], 3, gr.cellH)
			end
			if DoesWindowNameExist(uiSlot.badgeLbl) then
				WindowSetScale(uiSlot.badgeLbl, badgeLblScale)
			end
		end
	end

	-- 3. Footer Band (2 rows inside skin inner frame)
	local f = skin.ftr
	local fRow1Y = f.y + 4
	local fRow2Y = f.y + 34

	local fx = f.x + 4
	PlaceChild(ctrl.btnSearch, win, fx,            fRow1Y, 108, 24); fx = fx + 112
	PlaceChild(ctrl.btnScan,   win, fx,            fRow1Y, 104, 24); fx = fx + 108
	PlaceChild(ctrl.btnDim,    win, fx,            fRow1Y,  84, 24); fx = fx + 88
	PlaceChild(ctrl.btnClear,  win, fx,            fRow1Y,  82, 24); fx = fx + 86

	local statusW = math.max(96, (f.x + f.w - 4) - fx)
	PlaceLabel(ctrl.statusLbl, win, fx, fRow1Y + 4, statusW, 20, 0.72)
	LabelSetTextColor(ctrl.statusLbl, skin.subColor.r, skin.subColor.g, skin.subColor.b)

	local px = f.x + 4
	PlaceChild(ctrl.btnPrev, win, px,           fRow2Y, 72, 24)
	PlaceLabel(ctrl.pageLbl, win, px + 76,      fRow2Y + 4, 76, 20, 0.76)
	LabelSetTextColor(ctrl.pageLbl, skin.titleColor.r, skin.titleColor.g, skin.titleColor.b)
	PlaceChild(ctrl.btnNext, win, px + 156,     fRow2Y, 72, 24)

	local addW = 132
	PlaceChild(ctrl.btnAdd, win, f.x + f.w - 4 - addW, fRow2Y, addW, 24)

	-- BUG-347: Flush slot button anchors before SyncSlotItemVisual re-anchors live TileArt images
	if WindowForceProcessAnchors then
		pcall(WindowForceProcessAnchors, win)
	end
end

----------------------------------------------------------------
-- 7. Page Cache Management & Full-Page Auto-Scan / Jump Engine
----------------------------------------------------------------
local function RecordCurrentPageIntoCache(g)
	if not g then return end
	if g.filterSig ~= JBF.PageCacheSig then
		JBF.PageCache    = {}
		JBF.PageCacheSig = g.filterSig
		JBF.FullScanned  = false
		if JBF.ScanState and JBF.ScanState.active then
			JBF.ScanState = nil
		end
	end

	local list = {}
	local CF = Artemis and Artemis.ContainerFilter
	for i = 1, #g.slots do
		local s = g.slots[i]
		list[i] = { objectId = s.objectId, pageNum = g.curPage, slotIdx = s.slotIdx }
		-- BUG-320 Layer 1 Fix: Immediately prefetch OPL for every slot on open/page change
		-- regardless of whether search criteria are active yet (already-cached OPL skips cleanly).
		if CF and s.objectId and s.objectId > 0 then
			if not (CF.ParsedCache and CF.ParsedCache[s.objectId] and not CF.ParsedCache[s.objectId].oplTimedOut) then
				if CF.RequestItemOpl then
					CF.RequestItemOpl(s.objectId, JBF.VIRTUAL_CID)
				elseif CF.GetParsedItem then
					CF.GetParsedItem(s.objectId, nil, JBF.VIRTUAL_CID, true)
				end
			end
		end
	end
	JBF.PageCache[g.curPage] = list

	local cnt = 0
	for p = 1, g.totalPages do
		if JBF.PageCache[p] then cnt = cnt + 1 end
	end
	if g.totalPages >= 1 and cnt >= g.totalPages then
		JBF.FullScanned = true
	end
end

function JBF.CountCachedPages()
	local g = JBF.ActiveGump
	local total = (g and g.totalPages) or 1
	local pages = 0
	local items = 0
	for p = 1, total do
		local list = JBF.PageCache[p]
		if list then
			pages = pages + 1
			items = items + #list
		end
	end
	return pages, items
end

function JBF.StartFullPageScan()
	local g = JBF.ActiveGump
	if not g then return end

	JBF.JumpState = nil
	RecordCurrentPageIntoCache(g)

	if g.totalPages <= 1 then
		JBF.FullScanned = true
		JBF.RefreshCustomWindow()
		if Artemis and Artemis.ContainerSearch and Artemis.ContainerSearch.ScopeMode == "jewelry" then
			Artemis.ContainerSearch.ReevaluateHits(true)
		end
		NotifyToast("宝石箱（全1頁）の読み込みが完了しました。", "Jewelry Box (1 page) scan complete.", 68)
		return
	end

	local now = NowSec()
	local initDir = (g.curPage < g.totalPages and g.nextBtnWin ~= nil) and "next" or "prev"
	JBF.ScanState = {
		active       = true,
		visited      = { [g.curPage] = true },
		visitedCount = 1,
		targetTotal  = g.totalPages,
		returnPage   = g.curPage,
		returning    = false,
		scanDir      = initDir,
		lastDir      = initDir,
		retryCount   = 0,
		lastClickAt  = now - JBF.SCAN_STEP_DELAY,
		waitFromSig  = nil,
		waitStartAt  = 0,
	}
	JBF.RefreshCustomWindow()
end

function JBF.StopFullPageScan(notifyUser)
	if JBF.ScanState then
		JBF.ScanState = nil
		JBF.RefreshCustomWindow()
		if notifyUser then
			NotifyToast("全ページスキャンを中断しました。", "Full-page scan canceled.", 33)
		end
	end
end

function JBF.JumpToPageAndPulse(targetPage, objectId)
	local g = JBF.ActiveGump
	local CS = Artemis and Artemis.ContainerSearch
	objectId = tonumber(objectId) or 0
	targetPage = tonumber(targetPage) or 1
	if not g or objectId == 0 then return end

	JBF.StopFullPageScan(false)

	if CS then
		CS.PulseObjectId    = objectId
		CS.PulseContainerId = JBF.VIRTUAL_CID
		CS.PulseExpireAt    = NowSec() + 1.80
		CS.PulsePhase       = true
		CS.PulseAccum       = 0
	end

	if g.curPage == targetPage then
		JBF.JumpState = nil
		JBF.RefreshCustomWindow()
		return
	end

	JBF.JumpState = {
		targetPage  = targetPage,
		targetObjId = objectId,
		lastClickAt = NowSec() - JBF.SCAN_STEP_DELAY,
		waitFromSig = nil,
		waitStartAt = 0,
		lastDir     = nil,
		retryCount  = 0,
		stepsLeft   = math.max(2, g.totalPages + 2),
	}
	JBF.RefreshCustomWindow()
end

local function StepPageScan(g, now)
	local st = JBF.ScanState
	if not st or not st.active then return end

	if st.waitFromSig then
		if g.pageSig ~= st.waitFromSig then
			st.waitFromSig = nil
			st.waitStartAt = 0
			st.retryCount  = 0
			RecordCurrentPageIntoCache(g)
			if not st.visited[g.curPage] then
				st.visited[g.curPage] = true
				st.visitedCount = st.visitedCount + 1
			end
			JBF.RefreshCustomWindow()
		elseif (now - st.waitStartAt) >= (JBF.SCAN_RETRY_SEC or 2.20) and (st.retryCount or 0) < (JBF.SCAN_MAX_RETRIES or 2) then
			-- BUG-350: Auto-retry if OSI dropped the previous click due to action cooldown
			local retryDir = st.lastDir or st.scanDir or "next"
			if ClickPageButton(g, retryDir) then
				st.retryCount  = (st.retryCount or 0) + 1
				st.waitStartAt = now
				st.lastClickAt = now
			else
				JBF.StopFullPageScan(false)
			end
			return
		elseif (now - st.waitStartAt) >= JBF.PAGE_TIMEOUT_SEC then
			JBF.StopFullPageScan(false)
			NotifyToast("ページ応答がタイムアウトしたためスキャンを終了しました。", "Page scan timed out.", 33)
			return
		else
			return
		end
	end

	if (now - st.lastClickAt) < JBF.SCAN_STEP_DELAY then
		return
	end

	if st.visitedCount >= g.totalPages then
		JBF.FullScanned = true
		JBF.ScanState = nil
		JBF.RefreshCustomWindow()
		if Artemis and Artemis.ContainerSearch and Artemis.ContainerSearch.ScopeMode == "jewelry" then
			Artemis.ContainerSearch.ReevaluateHits(true)
		end
		local _, cachedItems = JBF.CountCachedPages()
		NotifyToast(
			string.format("宝石箱 全%d頁 (%d件) のスキャンが完了しました。", g.totalPages, cachedItems),
			string.format("Jewelry Box scan complete (%d pages, %d items).", g.totalPages, cachedItems),
			68
		)
		return
	end

	-- BUG-350: Preserve sweep direction (only invert at boundary pages) to prevent 3<->4 ping-pong
	local dir = st.scanDir or "next"
	if dir == "next" and (g.curPage >= g.totalPages or not g.nextBtnWin) then
		dir = "prev"
		st.scanDir = "prev"
	elseif dir == "prev" and (g.curPage <= 1 or not g.prevBtnWin) then
		dir = "next"
		st.scanDir = "next"
	end
	if ClickPageButton(g, dir) then
		st.lastDir     = dir
		st.retryCount  = 0
		st.waitFromSig = g.pageSig
		st.waitStartAt = now
		st.lastClickAt = now
	else
		JBF.StopFullPageScan(false)
	end
end

local function StepPageJump(g, now)
	local jp = JBF.JumpState
	if not jp then return end

	if g.curPage == jp.targetPage then
		local objId = jp.targetObjId
		JBF.JumpState = nil
		local CS = Artemis and Artemis.ContainerSearch
		if CS then
			CS.PulseObjectId    = objId
			CS.PulseContainerId = JBF.VIRTUAL_CID
			CS.PulseExpireAt    = now + 1.80
			CS.PulsePhase       = true
			CS.PulseAccum       = 0
		end
		JBF.RefreshCustomWindow()
		return
	end

	if jp.waitFromSig then
		if g.pageSig ~= jp.waitFromSig then
			jp.waitFromSig = nil
			jp.waitStartAt = 0
			jp.retryCount  = 0
			RecordCurrentPageIntoCache(g)
		elseif (now - jp.waitStartAt) >= (JBF.SCAN_RETRY_SEC or 2.20) and (jp.retryCount or 0) < (JBF.SCAN_MAX_RETRIES or 2) then
			local retryDir = jp.lastDir or ((jp.targetPage > g.curPage) and "next" or "prev")
			if ClickPageButton(g, retryDir) then
				jp.retryCount  = (jp.retryCount or 0) + 1
				jp.waitStartAt = now
				jp.lastClickAt = now
			else
				JBF.JumpState = nil
			end
			return
		elseif (now - jp.waitStartAt) >= JBF.PAGE_TIMEOUT_SEC then
			JBF.JumpState = nil
			return
		else
			return
		end
	end

	if (now - jp.lastClickAt) < JBF.SCAN_STEP_DELAY then
		return
	end

	if jp.stepsLeft <= 0 then
		JBF.JumpState = nil
		return
	end

	local dir = (jp.targetPage > g.curPage) and "next" or "prev"
	if ClickPageButton(g, dir) then
		jp.stepsLeft   = jp.stepsLeft - 1
		jp.lastDir     = dir
		jp.retryCount  = 0
		jp.waitFromSig = g.pageSig
		jp.waitStartAt = now
		jp.lastClickAt = now
	else
		JBF.JumpState = nil
	end
end

----------------------------------------------------------------
-- 8. Full Custom Window & 50-Slot Highlight / Dim Rendering
----------------------------------------------------------------
function JBF.RefreshCustomWindow()
	local g = JBF.ActiveGump
	if not g or not DoesWindowNameExist(g.winName) or not WindowGetShowing(g.winName) then
		JBF.DetachLiveGumpImages()
		if DoesWindowNameExist(JBF.WIN_NAME) then
			WindowSetShowing(JBF.WIN_NAME, false)
		end
		return
	end

	if not EnsureCustomWindowBuilt() then return end

	StageRawGumpOffscreen(g.winName)
	ApplySkinGeometry()

	local win = JBF.WIN_NAME
	local ctrl = JBF.Controls
	local skin = GetSkin()
	local en = IsEn()
	local CS = Artemis and Artemis.ContainerSearch
	local isJewelryScope = (CS and CS.ScopeMode == "jewelry")
	local hasCriteria = (CS and CS.HasActiveCriteria and CS.HasActiveCriteria()) == true
	local activeFilter = isJewelryScope and hasCriteria

	if not WindowGetShowing(win) then
		WindowSetShowing(win, true)
	end

	-- 1. Header Texts & Controls
	LabelSetText(ctrl.titleLbl, W(en and "◆ Jewelry Box" or "◆ 宝石箱"))
	local countStr
	if (g.maxItems or 0) > 0 then
		countStr = string.format("%d / %d", g.totalItems or 0, g.maxItems)
	elseif (g.totalItems or 0) > 0 then
		countStr = en and string.format("%d items", g.totalItems) or string.format("%d 件", g.totalItems)
	else
		countStr = en and string.format("%d shown", #g.slots) or string.format("%d 件", #g.slots)
	end
	LabelSetText(ctrl.countLbl, W(countStr))

	ApplyPaletteToButton(
		ctrl.btnSkin,
		skin.btnNormal,
		en and skin.nameEn or skin.nameJp,
		en and "Switch Jewelry Box skin (Royal Mahogany / Midnight Sapphire / Guild Emerald)."
			or "宝石箱のイラスト外観を切り替えます（ロイヤルマホガニー／ミッドナイトサファイア／ギルドエメラルド）。",
		0.68,
		true
	)

	local scPct = math.floor((JBF.Scale or 1.0) * 100 + 0.5)
	ApplyPaletteToButton(
		ctrl.btnScale,
		skin.btnNormal,
		string.format("%d%%", scPct),
		en and "Cycle Jewelry Box display scale (80% / 100% / 120% / 140% — Ctrl+Wheel also resizes)."
			or "宝石箱の表示倍率を切り替えます（80% / 100% / 120% / 140%・Ctrl+ホイールでも変更可）。",
		0.70,
		true
	)

	ApplyPaletteToButton(
		ctrl.btnClose,
		skin.btnClose,
		"×",
		en and "Close the Jewelry Box window (right-clicking the frame also closes it)."
			or "宝石箱ウィンドウを閉じます（枠の右クリックでも閉じられます）。",
		0.78,
		true
	)

	-- 6 Category Tabs
	for i = 1, #CATEGORY_DEFS do
		local cd = CATEGORY_DEFS[i]
		local isSel = (JBF._SelectedCat == cd.key)
		local hasBtn = (g.catBtns and g.catBtns[cd.key] ~= nil)
		local pal = isSel and skin.btnTabSel or (hasBtn and skin.btnNormal or skin.btnDisabled)
		ApplyPaletteToButton(
			ctrl.catBtns[cd.key],
			pal,
			en and cd.en or cd.jp,
			en and cd.tipEn or cd.tipJp,
			0.70,
			hasBtn
		)
	end

	-- 2. Footer Buttons & Status
	local hitCnt = (activeFilter and CS and CS.Hits) and #CS.Hits or 0
	local searchLbl = activeFilter
		and (en and string.format("◎ Filter (%d)", hitCnt) or string.format("◎ 詳細検索 (%d)", hitCnt))
		or  (en and "◎ Filter" or "◎ 詳細検索")
	ApplyPaletteToButton(
		ctrl.btnSearch,
		activeFilter and skin.btnActive or skin.btnNormal,
		searchLbl,
		en and "Open/close Container Search in Jewelry Box mode (27 props, all 58 skills + Imbue Grp exclusion, 11 talisman crafts, presets)."
			or "宝石箱モードで詳細検索ウィンドウを開閉します（27プロパ・全58スキル＋錬成同Grp除外・タリスマン生産11種・プリセット6枠）。",
		0.68,
		true
	)

	local cachedPages, cachedItems = JBF.CountCachedPages()
	local scanLbl, scanPal, scanTip
	if JBF.ScanState and JBF.ScanState.active then
		scanLbl = en
			and string.format("Scan %d/%d..", JBF.ScanState.visitedCount, g.totalPages)
			or  string.format("読込中 %d/%d..", JBF.ScanState.visitedCount, g.totalPages)
		scanPal = skin.btnScan
		scanTip = en and "Scanning all pages... Click again to stop." or "全ページを自動巡回スキャン中です（再クリックで中断）。"
	elseif JBF.FullScanned and g.totalPages > 1 then
		scanLbl = en
			and string.format("✓ All %dP Read", g.totalPages)
			or  string.format("✓ 全%d頁読済", g.totalPages)
		scanPal = skin.btnActive
		scanTip = en
			and string.format("All %d pages (%d items) cached. Click to re-scan.", g.totalPages, cachedItems)
			or  string.format("全%d頁 (%d件) をキャッシュ済みです（クリックで再スキャン）。", g.totalPages, cachedItems)
	else
		scanLbl = en and "▶ Scan Pages" or "▶ 全頁スキャン"
		scanPal = skin.btnNormal
		scanTip = en
			and string.format("Automatically scan all %d pages so search covers the entire Jewelry Box.", g.totalPages)
			or  string.format("全%dページを自動巡回キャッシュし、宝石箱全体を横断検索できるようにします。", g.totalPages)
	end
	ApplyPaletteToButton(ctrl.btnScan, scanPal, scanLbl, scanTip, 0.68, true)

	local dimLbl = JBF.DimUnmatched
		and (en and "● Dim: ON"  or "● 減光: ON")
		or  (en and "○ Dim: OFF" or "○ 減光: OFF")
	ApplyPaletteToButton(
		ctrl.btnDim,
		skin.btnNormal,
		dimLbl,
		en and "Toggle darkening of non-matching slots in the Jewelry Box while searching."
			or "検索条件に一致しないスロットを暗く表示（減光）する ON / OFF を切り替えます。",
		0.68,
		true
	)

	ApplyPaletteToButton(
		ctrl.btnClear,
		skin.btnNormal,
		en and "× Clear" or "× 条件クリア",
		en and "Clear all active search criteria and remove highlights/dimming immediately."
			or "設定中の検索条件をすべてクリアし、強調枠と減光を即座に解除します。",
		0.68,
		true
	)

	local statusStr
	if activeFilter then
		local denom = (g.totalItems and g.totalItems > 0) and g.totalItems or cachedItems
		statusStr = en
			and string.format("Hit: %d / %d", hitCnt, denom)
			or  string.format("一致: %d / %d件", hitCnt, denom)
	else
		statusStr = en
			and string.format("Read: %d/%dP", cachedPages, g.totalPages)
			or  string.format("読済: %d/%d頁", cachedPages, g.totalPages)
	end
	LabelSetText(ctrl.statusLbl, W(statusStr))

	-- Paging row & Add Jewelry button
	local hasPrev = (g.prevBtnWin ~= nil and DoesWindowNameExist(g.prevBtnWin))
	local hasNext = (g.nextBtnWin ~= nil and DoesWindowNameExist(g.nextBtnWin))
	ApplyPaletteToButton(
		ctrl.btnPrev,
		hasPrev and skin.btnNormal or skin.btnDisabled,
		en and "◀ Prev" or "◀ 前頁",
		en and "Go to the previous page of the Jewelry Box." or "宝石箱の前のページへ移動します。",
		0.70,
		hasPrev
	)
	LabelSetText(ctrl.pageLbl, W(en
		and string.format("P %d / %d", g.curPage, g.totalPages)
		or  string.format("%d / %d 頁", g.curPage, g.totalPages)))
	ApplyPaletteToButton(
		ctrl.btnNext,
		hasNext and skin.btnNormal or skin.btnDisabled,
		en and "Next ▶" or "次頁 ▶",
		en and "Go to the next page of the Jewelry Box." or "宝石箱の次のページへ移動します。",
		0.70,
		hasNext
	)

	local hasAdd = (g.addBtnWin ~= nil and DoesWindowNameExist(g.addBtnWin))
	ApplyPaletteToButton(
		ctrl.btnAdd,
		hasAdd and skin.btnPrimary or skin.btnDisabled,
		en and "+ Add Jewelry" or "＋ 宝石を追加",
		en and "Add jewelry from your backpack into the Jewelry Box (forwards to official button)."
			or "バックパック内のアクセサリを宝石箱へ追加します（公式ボタンと同一動作）。",
		0.72,
		hasAdd
	)

	-- 3. Center 50 Slots: Bind items, live TileArt images, and HIT / Dim overlays
	local activeImgs = {}
	local nSlots = math.min(JBF.MAX_SLOTS, #g.slots)
	for i = 1, nSlots do
		local img = g.slots[i].liveImg
		if img then activeImgs[img] = true end
	end
	-- Detach any previously attached images that are no longer on this page
	for imgWin, info in pairs(JBF._AttachedImages) do
		if not activeImgs[imgWin] then
			if DoesWindowNameExist(imgWin) then
				pcall(WindowSetShowing, imgWin, false)
				if info and info.origScale and WindowSetScale then
					pcall(WindowSetScale, imgWin, info.origScale)
				end
				if info and info.origParent and info.origParent ~= "" and DoesWindowNameExist(info.origParent) and WindowSetParent then
					pcall(WindowSetParent, imgWin, info.origParent)
				end
			end
			JBF._AttachedImages[imgWin] = nil
		end
	end

	local now = NowSec()
	local pendingIds = nil
	local slotPal = {
		bg       = skin.slotBg,
		border   = skin.slotBorder,
		hoverBg  = skin.slotHoverBg,
		hoverBdr = skin.slotHoverBd,
		text     = skin.titleColor,
	}
	local emptyPal = {
		bg       = { r = skin.slotBg.r, g = skin.slotBg.g, b = skin.slotBg.b, a = 0.22 },
		border   = { r = skin.slotBorder.r, g = skin.slotBorder.g, b = skin.slotBorder.b, a = 0.20 },
		hoverBg  = { r = skin.slotBg.r, g = skin.slotBg.g, b = skin.slotBg.b, a = 0.22 },
		hoverBdr = { r = skin.slotBorder.r, g = skin.slotBorder.g, b = skin.slotBorder.b, a = 0.20 },
		text     = skin.subColor,
	}

	local hitSlotPal = {
		bg       = { r = skin.hitEdge.r, g = skin.hitEdge.g, b = skin.hitEdge.b, a = 0.28 },
		border   = { r = skin.hitEdge.r, g = skin.hitEdge.g, b = skin.hitEdge.b, a = 1.00 },
		hoverBg  = { r = skin.hitEdge.r, g = skin.hitEdge.g, b = skin.hitEdge.b, a = 0.42 },
		hoverBdr = { r = 255, g = 250, b = 180, a = 1.00 },
		text     = skin.titleColor,
	}

	for i = 1, JBF.MAX_SLOTS do
		local uiSlot = JBF.SlotsUI[i]
		local sd = (i <= nSlots) and g.slots[i] or nil
		if uiSlot then
			uiSlot.boundSlot = sd
			ApplyPaletteToButton(uiSlot.btn, sd and slotPal or emptyPal, nil, "", nil, sd ~= nil)
			SyncSlotItemVisual(uiSlot, sd, g.winName, JBF.Scale)

			if activeFilter and sd then
				local eval = CS.EvaluateJewelryObject and CS.EvaluateJewelryObject(sd.objectId) or nil
				if eval and eval.pending then
					if not pendingIds then pendingIds = {} end
					pendingIds[#pendingIds + 1] = sd.objectId
				end
				if eval and eval.matched then
					-- BUG-350d: Illuminate matched slot background + crisp 3px 4-edge frame so HITs stand out clearly even with Dim: OFF
					ApplyPaletteToButton(uiSlot.btn, hitSlotPal, nil, "", nil, true)
					WindowSetShowing(uiSlot.dim, false)
					local isPulsing = (CS.PulseObjectId == sd.objectId and now < (CS.PulseExpireAt or 0) and CS.PulsePhase)
					local er = isPulsing and 255 or skin.hitEdge.r
					local eg = isPulsing and 245 or skin.hitEdge.g
					local eb = isPulsing and 112 or skin.hitEdge.b
					for e = 1, #uiSlot.edges do
						WindowSetTintColor(uiSlot.edges[e], er, eg, eb)
						WindowSetAlpha(uiSlot.edges[e], 1.0)
						WindowSetShowing(uiSlot.edges[e], true)
					end
					WindowSetShowing(uiSlot.badgeBg, false)
					WindowSetShowing(uiSlot.badgeLbl, false)
				elseif eval and eval.dimmed and JBF.DimUnmatched then
					WindowSetShowing(uiSlot.dim, true)
					if sd.liveImg and DoesWindowNameExist(sd.liveImg) then
						WindowSetAlpha(sd.liveImg, 0.50)
					end
					for e = 1, #uiSlot.edges do
						WindowSetShowing(uiSlot.edges[e], false)
					end
					WindowSetShowing(uiSlot.badgeBg, false)
					WindowSetShowing(uiSlot.badgeLbl, false)
				else
					WindowSetShowing(uiSlot.dim, false)
					for e = 1, #uiSlot.edges do
						WindowSetShowing(uiSlot.edges[e], false)
					end
					WindowSetShowing(uiSlot.badgeBg, false)
					WindowSetShowing(uiSlot.badgeLbl, false)
				end
			else
				WindowSetShowing(uiSlot.dim, false)
				for e = 1, #uiSlot.edges do
					WindowSetShowing(uiSlot.edges[e], false)
				end
				WindowSetShowing(uiSlot.badgeBg, false)
				WindowSetShowing(uiSlot.badgeLbl, false)
			end
		end
	end

	JBF._PendingSlotIds  = pendingIds
	JBF._HasPendingSlots = (pendingIds ~= nil)
end

-- Legacy alias kept for ContainerSearch & external callers
function JBF.RefreshOverlay()
	JBF.RefreshCustomWindow()
end

-- BUG-320 Layer 2/3 Fix: Direct notification from ContainerFilter.ProcessOplQueue when virtual CID -9001 OPL arrives
function JBF.OnOplUpdated()
	if not JBF.IsOpen() then return end
	JBF._OplDirty = true
	JBF._OplRescanAfter = NowSec() + 0.05
end

----------------------------------------------------------------
-- 9. Public Integration API (for ContainerSearch & Theme/Locale)
----------------------------------------------------------------
function JBF.IsOpen()
	local g = JBF.ActiveGump
	return (g ~= nil and DoesWindowNameExist(g.winName) and WindowGetShowing(g.winName)) == true
end

function JBF.GetStatusInfo()
	local g = JBF.ActiveGump
	if not g or not JBF.IsOpen() then
		return { isOpen = false, curPage = 1, totalPages = 1, totalItems = 0, cachedPages = 0, cachedItems = 0, isFullScanned = false, isScanning = false }
	end
	local cp, ci = JBF.CountCachedPages()
	return {
		isOpen        = true,
		curPage       = g.curPage,
		totalPages    = g.totalPages,
		totalItems    = g.totalItems,
		cachedPages   = cp,
		cachedItems   = ci,
		isFullScanned = JBF.FullScanned == true,
		isScanning    = (JBF.ScanState ~= nil and JBF.ScanState.active == true),
	}
end

function JBF.GetSearchItems()
	local items = {}
	local g = JBF.ActiveGump
	if not g or not JBF.IsOpen() then
		return items
	end

	local seen = {}
	local hasAnyCached = false
	for p = 1, g.totalPages do
		local list = JBF.PageCache[p]
		if list and #list > 0 then
			hasAnyCached = true
			for i = 1, #list do
				local ent = list[i]
				if ent and ent.objectId and not seen[ent.objectId] then
					seen[ent.objectId] = true
					items[#items + 1] = {
						objectId = ent.objectId,
						pageNum  = p,
						slotIdx  = ent.slotIdx or i,
					}
				end
			end
		end
	end

	if not hasAnyCached then
		for i = 1, #g.slots do
			local s = g.slots[i]
			if s and s.objectId and not seen[s.objectId] then
				seen[s.objectId] = true
				items[#items + 1] = {
					objectId = s.objectId,
					pageNum  = g.curPage,
					slotIdx  = s.slotIdx or i,
				}
			end
		end
	end

	return items
end

function JBF.ApplyTheme()
	if JBF.IsOpen() then
		JBF.RefreshCustomWindow()
	end
end

function JBF.RefreshLanguageUI()
	if JBF.IsOpen() then
		JBF.RefreshCustomWindow()
	end
end

----------------------------------------------------------------
-- 10. Scheduler Tick & Lifecycle (0.00ms Idle When Closed)
----------------------------------------------------------------
function JBF.OnFastTick(dt)
	local now = NowSec()
	local wasOpen = (JBF.ActiveGump ~= nil)

	-- Lightweight 10Hz probe when Jewelry Box is closed
	if not wasOpen and (now - (JBF._LastProbeAt or 0)) < JBF.PROBE_INTERVAL then
		return
	end
	JBF._LastProbeAt = now

	local gumpId, winName, gData, texts, labelEntries = FindJewelryBoxGump()
	if not winName then
		if wasOpen then
			JBF.ActiveGump = nil
			JBF.ScanState  = nil
			JBF.JumpState  = nil
			JBF._HasPendingSlots = false
			JBF._PendingSlotIds  = nil
			JBF._OplDirty        = false
			JBF.DetachLiveGumpImages()
			if DoesWindowNameExist(JBF.WIN_NAME) then
				WindowSetShowing(JBF.WIN_NAME, false)
			end
			if Artemis and Artemis.ContainerSearch and Artemis.ContainerSearch.OnJewelryBoxClosed then
				pcall(Artemis.ContainerSearch.OnJewelryBoxClosed)
			end
		end
		return
	end

	-- Keep official GenericGump staged off-screen before anything can flash
	StageRawGumpOffscreen(winName)

	local prevSig      = JBF.ActiveGump and JBF.ActiveGump.pageSig or ""
	local prevWin      = JBF.ActiveGump and JBF.ActiveGump.winName or ""
	local prevImgCount = JBF.ActiveGump and tonumber(JBF.ActiveGump.liveImgCount) or -1
	if prevWin ~= "" and prevWin ~= winName then
		JBF.DetachLiveGumpImages(prevWin)
	end
	local g = ScanCurrentPageWidgets(gumpId, winName, gData, texts, labelEntries)
	JBF.ActiveGump = g

	if not wasOpen then
		JBF._SelectedCat = "all"
	end

	local changed = (not wasOpen) or (g.winName ~= prevWin) or (g.pageSig ~= prevSig) or ((tonumber(g.liveImgCount) or 0) ~= prevImgCount)
	if changed then
		RecordCurrentPageIntoCache(g)
		if Artemis and Artemis.ContainerSearch and Artemis.ContainerSearch.ScopeMode == "jewelry" then
			if Artemis.ContainerSearch.HasActiveCriteria and Artemis.ContainerSearch.HasActiveCriteria() then
				Artemis.ContainerSearch.ReevaluateHits(false)
			elseif Artemis.ContainerSearch.RefreshWindowUI then
				Artemis.ContainerSearch.RefreshWindowUI()
			end
		end
	end

	-- Advance page scan or jump state machine
	if JBF.ScanState and JBF.ScanState.active then
		StepPageScan(g, now)
	elseif JBF.JumpState then
		StepPageJump(g, now)
	end

	-- BUG-320 Layer 3 Fix: Reactive redraw while staying on Page 1 when OPL arrives or any pending slot resolves
	local oplReady = false
	if JBF._OplDirty and now >= (JBF._OplRescanAfter or 0) then
		JBF._OplDirty = false
		oplReady = true
	elseif JBF._HasPendingSlots and JBF._PendingSlotIds then
		local CF = Artemis and Artemis.ContainerFilter
		if CF and CF.ParsedCache then
			for i = 1, #JBF._PendingSlotIds do
				if CF.ParsedCache[JBF._PendingSlotIds[i]] then
					oplReady = true
					break
				end
			end
		end
	end

	if oplReady then
		local CS = Artemis and Artemis.ContainerSearch
		if CS and CS.ScopeMode == "jewelry" and CS.HasActiveCriteria and CS.HasActiveCriteria() then
			CS.ReevaluateHits(false)
		else
			JBF.RefreshCustomWindow()
		end
		return
	end

	if changed
		or (Artemis and Artemis.ContainerSearch and Artemis.ContainerSearch.PulseObjectId ~= 0)
		or (not DoesWindowNameExist(JBF.WIN_NAME))
		or (not WindowGetShowing(JBF.WIN_NAME))
	then
		JBF.RefreshCustomWindow()
	end
end

function JBF.Initialize()
	if JBF._Initialized then return end
	JBF._Initialized = true
	LoadPersistedSettings()
	if Artemis and Artemis.Theme and Artemis.Theme.RegisterListener then
		Artemis.Theme.RegisterListener("JewelryBoxFilter", JBF.ApplyTheme)
	end
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Register then
		Artemis.Scheduler.Register("JewelryBoxFilter", "fast", JBF.OnFastTick)
	end
end

function JBF.Shutdown()
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister then
		Artemis.Scheduler.Unregister("JewelryBoxFilter")
	end
	JBF.ScanState        = nil
	JBF.JumpState        = nil
	JBF.ActiveGump       = nil
	JBF.PageCache        = {}
	JBF._HasPendingSlots = false
	JBF._PendingSlotIds  = nil
	JBF._OplDirty        = false
	JBF.DetachLiveGumpImages()
	if DoesWindowNameExist(JBF.WIN_NAME) then
		WindowSetShowing(JBF.WIN_NAME, false)
	end
	JBF._Initialized = false
end
