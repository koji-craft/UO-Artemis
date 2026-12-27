----------------------------------------------------------------
-- UO_Artemis: EquipPreviewTooltip.lua
-- BUG-593 (R-01-705):
--   1. Per-character persistent item memory cache (LRU 256) so
--      un-carried items in Equip Items / ArcaneEquip slots still
--      display their remembered name & dimmed icon.
--   2. O(1) ownership (● worn / ○ bag / × missing) & protection
--      ([INS] / [BLS] / [!NO] / [CUR]) classifier reusing
--      ContainerWindow.ExtractProtectionFlags with zero OPL leak.
--   3. Plan-C 2-column rich hover panel (ArtemisEquipHoverPanel)
--      for Hotbar Equip Items / ArcaneEquip / Equip-Macro slots
--      with 7-theme sync, JP/EN support, and anti-linger watchdog.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.EquipPreviewTooltip = Artemis.EquipPreviewTooltip or {}
local EPT = Artemis.EquipPreviewTooltip

EPT.WIN            = "ArtemisEquipHoverPanel"
EPT.SAVE_KEY_CACHE = "ArtemisEquipItemCache_V1"
EPT.MAX_ITEMS      = 20
EPT.MAX_CACHE      = 256
EPT.SAVE_DEBOUNCE  = 1.5

EPT.ItemCache       = EPT.ItemCache or {}
EPT.CacheLoaded     = false
EPT.CacheDirty      = false
EPT.CacheDirtyAt    = 0
EPT.Visible         = false
EPT.CurrentAnchor   = nil
EPT.CurrentItems    = {} -- array of { oid, state, prot, name, isKnownMissing }
EPT.CurrentRowMap   = {} -- [oid] = rowIdx
EPT.CurrentHeader   = {} -- { title, arcaneLines, bindingStr }
EPT.AcquiredObjInfo = {} -- [oid] = true (strict 1:1 paired Register/UnregisterWindowData)
EPT.AcquiredProps   = {} -- [oid] = true (strict 1:1 paired Register/UnregisterWindowData)
EPT.EventsHooked    = false
EPT.ThemeHooked     = false
EPT.WatchdogHooked  = false

----------------------------------------------------------------
-- 1. String, Translation & Helper Utilities
----------------------------------------------------------------
local function W(str)
	if type(str) == "wstring" then return str end
	if Artemis and Artemis.W then return Artemis.W(tostring(str or "")) end
	return StringToWString(tostring(str or ""))
end

local function S(ws)
	if type(ws) == "string" then return ws end
	if ws == nil then return "" end
	if Artemis and Artemis.S then return Artemis.S(ws) end
	if WStringToString and type(ws) == "wstring" then return WStringToString(ws) end
	return tostring(ws)
end

local function IsEnglish()
	return (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
end

local function NowSec()
	return (Interface and tonumber(Interface.TimeSinceLogin)) or 0
end

local function SanitizeOneLine(str)
	local s = tostring(str or "")
	if s == "" then return "" end
	s = string.gsub(s, "<[bB][rR]%s*/?>", " ")
	s = string.gsub(s, "<[pP]%s*/?>", " ")
	s = string.gsub(s, "<[^>]+>", "")
	s = string.gsub(s, "[\r\n\t]+", " ")
	s = string.gsub(s, "%s+", " ")
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	return s
end

local function HexEncode(str)
	return (string.gsub(tostring(str or ""), "([^%w _%-%.])", function(c)
		return string.format("%%%02X", string.byte(c))
	end))
end

local function HexDecode(str)
	return (string.gsub(tostring(str or ""), "%%(%x%x)", function(h)
		return string.char(tonumber(h, 16) or 32)
	end))
end

local function FitText(str, scale, maxW)
	local clean = SanitizeOneLine(str)
	if clean == "" then return "" end
	if Artemis and Artemis.UI and Artemis.UI.FitTextToWidth then
		return Artemis.UI.FitTextToWidth(clean, "UO_DefaultText", scale or 0.72, maxW or 180, "..")
	end
	return clean
end

local function SetScaledLabelBounds(lbl, wPx, hPx, relScale)
	local sc = tonumber(relScale) or 0.72
	if sc <= 0 then sc = 0.72 end
	local pScale = (InterfaceCore and tonumber(InterfaceCore.scale) and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	WindowSetScale(lbl, pScale * sc)
	WindowSetDimensions(lbl, math.ceil((tonumber(wPx) or 16) / sc), math.ceil((tonumber(hPx) or 18) / sc))
end

local function SafeGetUserActionType(hotbarId, itemIndex, subIndex)
	if not UserActionGetType then return 0 end
	local ok, val = pcall(UserActionGetType, hotbarId, itemIndex, subIndex)
	return ok and (tonumber(val) or 0) or 0
end

local function SafeGetUserActionId(hotbarId, itemIndex, subIndex)
	if not UserActionGetId then return 0 end
	local ok, val = pcall(UserActionGetId, hotbarId, itemIndex, subIndex)
	return ok and (tonumber(val) or 0) or 0
end

----------------------------------------------------------------
-- 2. Persistent Item Memory Cache (LRU max 256, per-character)
----------------------------------------------------------------
function EPT.EnsureCacheLoaded()
	if EPT.CacheLoaded then return end
	EPT.CacheLoaded = true
	if not (Interface and Interface.LoadString) then return end
	local raw = Interface.LoadString(EPT.SAVE_KEY_CACHE, "")
	if type(raw) == "wstring" then raw = S(raw) end
	if type(raw) ~= "string" or raw == "" then return end

	for entryStr in string.gmatch(raw, "[^;]+") do
		local oidS, otypeS, iconS, hueIdS, hrS, hgS, hbS, atS, nameEnc =
			string.match(entryStr, "^(%d+)=(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(%d+),(.*)$")
		local oid = tonumber(oidS) or 0
		if oid > 0 then
			EPT.ItemCache[oid] = {
				objectType = tonumber(otypeS) or 0,
				iconId     = tonumber(iconS) or 0,
				hueId      = tonumber(hueIdS) or 0,
				hueR       = tonumber(hrS) or 255,
				hueG       = tonumber(hgS) or 255,
				hueB       = tonumber(hbS) or 255,
				updatedAt  = tonumber(atS) or 0,
				name       = SanitizeOneLine(HexDecode(nameEnc or "")),
			}
		end
	end
end

local function TrimCacheIfNeeded()
	local list = {}
	for oid, rec in pairs(EPT.ItemCache) do
		list[#list + 1] = { oid = oid, at = tonumber(rec.updatedAt) or 0 }
	end
	if #list <= EPT.MAX_CACHE then return end
	table.sort(list, function(a, b) return a.at < b.at end)
	local dropN = #list - EPT.MAX_CACHE
	for i = 1, dropN do
		EPT.ItemCache[list[i].oid] = nil
	end
end

function EPT.FlushCache(force)
	if not EPT.CacheDirty then return end
	local now = NowSec()
	if not force and (now - (EPT.CacheDirtyAt or 0)) < EPT.SAVE_DEBOUNCE then
		return
	end
	EPT.CacheDirty = false
	if not (Interface and Interface.SaveString) then return end
	TrimCacheIfNeeded()

	local parts = {}
	for oid, rec in pairs(EPT.ItemCache) do
		if oid > 0 and rec then
			parts[#parts + 1] = string.format(
				"%d=%d,%d,%d,%d,%d,%d,%d,%s",
				oid,
				tonumber(rec.objectType) or 0,
				tonumber(rec.iconId) or 0,
				tonumber(rec.hueId) or 0,
				tonumber(rec.hueR) or 255,
				tonumber(rec.hueG) or 255,
				tonumber(rec.hueB) or 255,
				math.floor(tonumber(rec.updatedAt) or 0),
				HexEncode(rec.name or "")
			)
		end
	end
	pcall(Interface.SaveString, EPT.SAVE_KEY_CACHE, table.concat(parts, ";"))
end

function EPT.RememberItem(oid, itemObj)
	oid = tonumber(oid) or 0
	if oid <= 0 then return nil end
	EPT.EnsureCacheLoaded()

	local item = itemObj or (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]) or nil
	if not item then return EPT.ItemCache[oid] end

	local otype = tonumber(item.objectType) or 0
	local iconId = tonumber(item.iconId) or otype
	local rawName = ""
	if item.name and item.name ~= L"" and item.name ~= "" then
		rawName = SanitizeOneLine(S(item.name))
	end
	-- Strip leading stack count if any only when empty? Keep exact item name for fidelity.
	if rawName == "" and otype <= 0 then
		return EPT.ItemCache[oid]
	end

	local hueId = tonumber(item.hueId) or 0
	local hr, hg, hb = 255, 255, 255
	if item.hue and ((tonumber(item.hue.r) or 0) > 0 or (tonumber(item.hue.g) or 0) > 0 or (tonumber(item.hue.b) or 0) > 0) then
		hr = tonumber(item.hue.r) or 255
		hg = tonumber(item.hue.g) or 255
		hb = tonumber(item.hue.b) or 255
	end

	local prev = EPT.ItemCache[oid]
	local finalName = (rawName ~= "" and rawName) or (prev and prev.name) or ""
	local finalType = (otype > 0 and otype) or (prev and prev.objectType) or 0
	local finalIcon = (iconId > 0 and iconId) or (prev and prev.iconId) or finalType

	local changed = (not prev)
		or prev.name ~= finalName
		or prev.objectType ~= finalType
		or prev.hueId ~= hueId
		or prev.hueR ~= hr or prev.hueG ~= hg or prev.hueB ~= hb

	EPT.ItemCache[oid] = {
		name       = finalName,
		objectType = finalType,
		iconId     = finalIcon,
		hueId      = hueId,
		hueR       = hr,
		hueG       = hg,
		hueB       = hb,
		updatedAt  = math.floor(NowSec()),
	}
	if changed then
		EPT.CacheDirty = true
		EPT.CacheDirtyAt = NowSec()
	end
	return EPT.ItemCache[oid]
end

function EPT.GetRememberedItem(oid)
	oid = tonumber(oid) or 0
	if oid <= 0 then return nil end
	EPT.EnsureCacheLoaded()
	return EPT.ItemCache[oid]
end

function EPT.FormatMissingName(oid)
	oid = tonumber(oid) or 0
	local rec = EPT.GetRememberedItem(oid)
	if rec and rec.name and rec.name ~= "" then
		return rec.name
	end
	if IsEnglish() then
		return string.format("Unknown (0x%08X)", oid)
	end
	return string.format("未記録 (0x%08X)", oid)
end

----------------------------------------------------------------
-- 3. Safe Sprite Renderer (Live or Remembered Cache, Scaled Box)
----------------------------------------------------------------
function EPT.ApplyItemSpriteToBox(spriteWin, oid, maxBox, dimMissing)
	if not spriteWin or not DoesWindowNameExist(spriteWin) then return false end
	oid = tonumber(oid) or 0
	maxBox = tonumber(maxBox) or 16
	if oid <= 0 then
		DynamicImageSetTexture(spriteWin, "", 0, 0)
		return false
	end

	local live = (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]) or nil
	local rec  = nil
	local itemForIcon = nil
	local isDimmed = (dimMissing == true)

	if live and ((tonumber(live.objectType) or 0) > 0 or (live.iconName and live.iconName ~= "")) then
		itemForIcon = live
		EPT.RememberItem(oid, live)
	else
		rec = EPT.GetRememberedItem(oid)
		if rec and (tonumber(rec.objectType) or 0) > 0 then
			itemForIcon = {
				objectType = rec.objectType,
				iconId     = rec.iconId or rec.objectType,
				hueId      = rec.hueId or 0,
				hue        = { r = rec.hueR or 255, g = rec.hueG or 255, b = rec.hueB or 255, a = 255 },
			}
			isDimmed = true
		end
	end

	if not itemForIcon or not (EquipmentData and EquipmentData.UpdateItemIcon) then
		DynamicImageSetTexture(spriteWin, "", 0, 0)
		return false
	end

	local ok, rw, rh, rsc = pcall(EquipmentData.UpdateItemIcon, spriteWin, itemForIcon)
	if not ok then
		DynamicImageSetTexture(spriteWin, "", 0, 0)
		return false
	end
	rw  = tonumber(rw)  or maxBox
	rh  = tonumber(rh)  or maxBox
	rsc = tonumber(rsc) or 1.0
	if rw > maxBox or rh > maxBox then
		local ratio = math.min(maxBox / math.max(1, rw), maxBox / math.max(1, rh))
		local nw = math.max(1, math.floor(rw * ratio + 0.5))
		local nh = math.max(1, math.floor(rh * ratio + 0.5))
		WindowSetDimensions(spriteWin, nw, nh)
		DynamicImageSetTextureDimensions(spriteWin, nw, nh)
		DynamicImageSetTextureScale(spriteWin, rsc * ratio)
	end

	-- GEMINI.md Rule 5 safe tint check + dimmed missing visual
	local tr, tg, tb = 255, 255, 255
	if itemForIcon.hue and ((tonumber(itemForIcon.hue.r) or 0) > 0 or (tonumber(itemForIcon.hue.g) or 0) > 0 or (tonumber(itemForIcon.hue.b) or 0) > 0) then
		tr = tonumber(itemForIcon.hue.r) or 255
		tg = tonumber(itemForIcon.hue.g) or 255
		tb = tonumber(itemForIcon.hue.b) or 255
	end
	if isDimmed then
		WindowSetTintColor(spriteWin, math.floor(tr * 0.65), math.floor(tg * 0.65), math.floor(tb * 0.68))
		WindowSetAlpha(spriteWin, 0.40)
	else
		WindowSetTintColor(spriteWin, tr, tg, tb)
		WindowSetAlpha(spriteWin, 1.0)
	end
	return true
end

----------------------------------------------------------------
-- 4. Ownership & Protection Classification (O(1) + Zero Leak)
----------------------------------------------------------------
function EPT.BuildPaperdollSet()
	local set = {}
	local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if pid <= 0 then return set end
	local pd = WindowData and WindowData.Paperdoll and WindowData.Paperdoll[pid]
	if type(pd) ~= "table" then return set end
	local maxSlots = tonumber(pd.numSlots) or 24
	for s = 1, maxSlots do
		local entry = pd[s]
		local sid = entry and tonumber(entry.slotId) or 0
		if sid > 0 then
			set[sid] = true
		end
	end
	return set
end

function EPT.GetItemOwnership(oid, paperdollSet)
	oid = tonumber(oid) or 0
	if oid <= 0 then return "missing" end
	local pdSet = paperdollSet or EPT.BuildPaperdollSet()
	if pdSet[oid] then
		return "worn"
	end

	if Interface and Interface.BackPackItems and Interface.BackPackItems[oid] then
		return "bag"
	end
	if ContainerWindow then
		if ContainerWindow.KnownBackpackDirectChildren and ContainerWindow.KnownBackpackDirectChildren[oid] then
			return "bag"
		end
		if ContainerWindow.KnownPlayerSubBagItems then
			for _, idList in pairs(ContainerWindow.KnownPlayerSubBagItems) do
				if type(idList) == "table" then
					for k = 1, #idList do
						if tonumber(idList[k]) == oid then
							return "bag"
						end
					end
				end
			end
		end
	end
	if IsInPlayerBackPack then
		local okB, inBp = pcall(IsInPlayerBackPack, oid)
		if okB and inBp == true then
			return "bag"
		end
	end
	if DoesPlayerHaveItem then
		local okH, hasIt = pcall(DoesPlayerHaveItem, oid)
		if okH and hasIt == true then
			return "bag"
		end
	end
	local item = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
	if item then
		local cid = tonumber(item.containerId) or 0
		if cid > 0 and ContainerWindow and ContainerWindow.IsInPlayerBackpackHierarchy
			and ContainerWindow.IsInPlayerBackpackHierarchy(cid) then
			return "bag"
		end
	end
	return "missing"
end

function EPT.IsItemCarried(oid, paperdollSet)
	local st = EPT.GetItemOwnership(oid, paperdollSet)
	return (st == "worn" or st == "bag"), st
end

local function ResolveProtectionFlagsFromCache(oid)
	local now = NowSec()
	local optOverride = nil
	if PaperdollWindow and PaperdollWindow.InsureOptimistic and PaperdollWindow.InsureOptimistic[oid] then
		local opt = PaperdollWindow.InsureOptimistic[oid]
		if now <= (tonumber(opt.expireAt) or 0) then
			optOverride = (opt.isInsured == true)
		end
	end

	local cached = ContainerWindow and ContainerWindow.ProtectCache and ContainerWindow.ProtectCache[oid]
	if cached then
		return {
			isInsured = (optOverride ~= nil) and optOverride or (cached.isInsured == true),
			isBlessed = (cached.isBlessed == true),
			isCursed  = (cached.isCursed == true),
		}
	end

	local liveProps = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[oid])
		or (ItemProperties and ItemProperties.CachedObjectProps and ItemProperties.CachedObjectProps[oid])
		or nil
	if liveProps then
		local parsed = nil
		if ContainerWindow and ContainerWindow.ExtractProtectionFlags then
			parsed = ContainerWindow.ExtractProtectionFlags(liveProps)
		end
		if parsed then
			if ContainerWindow and ContainerWindow.SetProtectCacheEntry then
				ContainerWindow.SetProtectCacheEntry(oid, parsed)
			end
			if optOverride ~= nil then
				return {
					isInsured = optOverride,
					isBlessed = (parsed.isBlessed == true),
					isCursed  = (parsed.isCursed == true),
				}
			end
			return parsed
		end
	end
	return nil
end

function EPT.FlagsToProtectionCode(flags)
	if not flags then return "..." end
	if flags.isCursed then return "CUR" end
	if flags.isBlessed then return "BLS" end
	if flags.isInsured then return "INS" end
	return "NO"
end

function EPT.GetItemProtectionCode(oid, allowAcquire)
	oid = tonumber(oid) or 0
	if oid <= 0 then return "" end
	local flags = ResolveProtectionFlagsFromCache(oid)
	if flags then
		return EPT.FlagsToProtectionCode(flags)
	end
	if allowAcquire and RegisterWindowData and WindowData and WindowData.ItemProperties and WindowData.ItemProperties.Type then
		if not EPT.AcquiredProps[oid] then
			EPT.AcquiredProps[oid] = true
			pcall(RegisterWindowData, WindowData.ItemProperties.Type, oid)
			-- Re-check immediately in case C++ populated synchronously
			local immediate = ResolveProtectionFlagsFromCache(oid)
			if immediate then
				return EPT.FlagsToProtectionCode(immediate)
			end
		end
	end
	return "..."
end

local function AcquireTempObjectInfo(oid)
	oid = tonumber(oid) or 0
	if oid <= 0 then return end
	if WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid] then
		return
	end
	if not EPT.AcquiredObjInfo[oid] and RegisterWindowData and WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo.Type then
		EPT.AcquiredObjInfo[oid] = true
		pcall(RegisterWindowData, WindowData.ObjectInfo.Type, oid)
	end
end

function EPT.ReleaseAllAcquired()
	if UnregisterWindowData and WindowData then
		if WindowData.ItemProperties and WindowData.ItemProperties.Type then
			for oid, _ in pairs(EPT.AcquiredProps) do
				pcall(UnregisterWindowData, WindowData.ItemProperties.Type, oid)
			end
		end
		if WindowData.ObjectInfo and WindowData.ObjectInfo.Type then
			for oid, _ in pairs(EPT.AcquiredObjInfo) do
				pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, oid)
			end
		end
	end
	EPT.AcquiredProps   = {}
	EPT.AcquiredObjInfo = {}
end

----------------------------------------------------------------
-- 5. Plan-C Floating Rich Hover Panel (Lazy Singleton + 20 Rows)
----------------------------------------------------------------
local function GetPanelPalette()
	local theme = (Artemis and Artemis.Theme and Artemis.Theme.GetCurrent and Artemis.Theme.GetCurrent()) or nil
	local bg = (theme and (theme.TooltipBG or theme.WindowBG)) or { r = 15, g = 21, b = 32 }
	local hdrBg = (theme and (theme.TooltipBG or theme.HeaderBG)) or { r = 21, g = 30, b = 45 }
	local border = (theme and theme.WindowBorder) or { r = 64, g = 88, b = 122 }
	local accent = (theme and theme.WindowAccent) or { r = 56, g = 189, b = 248 }
	local div = (theme and theme.Divider) or { r = 52, g = 72, b = 102 }
	-- Light themes (beige/crimson) use dark TooltipBG so keep header slightly darker/warmer than bg
	if theme and theme.isLight and theme.TooltipBG then
		hdrBg = {
			r = math.max(8, theme.TooltipBG.r - 6),
			g = math.max(8, theme.TooltipBG.g - 6),
			b = math.max(8, theme.TooltipBG.b - 6),
		}
	end
	return {
		bg      = bg,
		hdrBg   = hdrBg,
		border  = border,
		accent  = accent,
		div     = div,
		rowOdd  = { r = math.min(255, bg.r + 12), g = math.min(255, bg.g + 13), b = math.min(255, bg.b + 16), a = 0.55 },
		rowEven = { r = math.min(255, bg.r + 4),  g = math.min(255, bg.g + 5),  b = math.min(255, bg.b + 7),  a = 0.30 },
		rowWarn = { r = 74, g = 22, b = 26, a = 0.72 },
	}
end

function EPT.ApplyTheme()
	local win = EPT.WIN
	if not DoesWindowNameExist(win) then return end
	local pal = GetPanelPalette()
	if DoesWindowNameExist(win .. "Border") then
		WindowSetTintColor(win .. "Border", pal.border.r, pal.border.g, pal.border.b)
		WindowSetAlpha(win .. "Border", 0.96)
	end
	if DoesWindowNameExist(win .. "BG") then
		WindowSetTintColor(win .. "BG", pal.bg.r, pal.bg.g, pal.bg.b)
		WindowSetAlpha(win .. "BG", 0.96)
	end
	if DoesWindowNameExist(win .. "BGStripe") then
		WindowSetShowing(win .. "BGStripe", false)
	end
	if DoesWindowNameExist(win .. "Accent") then
		WindowSetTintColor(win .. "Accent", pal.accent.r, pal.accent.g, pal.accent.b)
		WindowSetAlpha(win .. "Accent", 0.95)
	end
	if DoesWindowNameExist(win .. "HdrBG") then
		WindowSetTintColor(win .. "HdrBG", pal.hdrBg.r, pal.hdrBg.g, pal.hdrBg.b)
		WindowSetAlpha(win .. "HdrBG", 0.98)
	end
	if DoesWindowNameExist(win .. "DivTop") then
		WindowSetTintColor(win .. "DivTop", pal.div.r, pal.div.g, pal.div.b)
		WindowSetAlpha(win .. "DivTop", 0.70)
	end
	if DoesWindowNameExist(win .. "DivBot") then
		WindowSetTintColor(win .. "DivBot", pal.div.r, pal.div.g, pal.div.b)
		WindowSetAlpha(win .. "DivBot", 0.70)
	end
	if DoesWindowNameExist(win .. "ArcaneDiv") then
		WindowSetTintColor(win .. "ArcaneDiv", pal.div.r, pal.div.g, pal.div.b)
		WindowSetAlpha(win .. "ArcaneDiv", 0.65)
	end
end

local function MakeSolidChild(parent, name, template)
	CreateWindowFromTemplate(name, template or "ArtemisSolidRectTemplate", parent)
	WindowSetHandleInput(name, false)
	return name
end

local function MakeLabelChild(parent, name, scale, align, r, g, b)
	local tmpl = "ArtemisLabelLeftTemplate"
	if align == "center" then
		tmpl = "ArtemisLabelCenterTemplate"
	elseif align == "right" then
		tmpl = "ArtemisLabelRightTemplate"
	end
	CreateWindowFromTemplate(name, tmpl, parent)
	WindowSetHandleInput(name, false)
	if LabelSetWordWrap then
		LabelSetWordWrap(name, false)
	end
	WindowSetScale(name, scale or 0.72)
	LabelSetTextColor(name, r or 230, g or 236, b or 244)
	return name
end

function EPT.EnsurePanelBuilt()
	local win = EPT.WIN
	if DoesWindowNameExist(win) then return end

	CreateWindowFromTemplate(win, "ArtemisWindowTemplate", "Root")
	WindowSetDimensions(win, 328, 120)
	WindowSetShowing(win, false)
	WindowSetMovable(win, false)
	WindowSetHandleInput(win, false)
	if WindowSetPopable then pcall(WindowSetPopable, win, false) end
	WindowSetLayer(win, Window.Layers.OVERLAY)

	MakeSolidChild(win, win .. "HdrBG", "ArtemisOverlayRectTemplate")
	WindowClearAnchors(win .. "HdrBG")
	WindowAddAnchor(win .. "HdrBG", "topleft", win, "topleft", 1, 3)
	WindowSetDimensions(win .. "HdrBG", 326, 25)

	-- Header labels
	MakeLabelChild(win, win .. "TitleLbl", 0.78, "left", 255, 220, 105)
	MakeLabelChild(win, win .. "SumLbl",   0.70, "right", 190, 212, 236)
	MakeLabelChild(win, win .. "WarnLbl",  0.70, "right", 255, 95, 95)

	MakeSolidChild(win, win .. "DivTop", "ArtemisLineTemplate")
	WindowSetDimensions(win .. "DivTop", 312, 1)

	-- Optional ArcaneEquip charge summary band (up to 2 lines)
	MakeLabelChild(win, win .. "ArcaneLbl1", 0.66, "left", 155, 220, 255)
	MakeLabelChild(win, win .. "ArcaneLbl2", 0.66, "left", 155, 220, 255)
	MakeSolidChild(win, win .. "ArcaneDiv", "ArtemisLineTemplate")
	WindowSetDimensions(win .. "ArcaneDiv", 312, 1)

	-- Empty state hint
	MakeLabelChild(win, win .. "EmptyLbl", 0.72, "center", 160, 172, 188)

	-- 20 pooled item rows
	for i = 1, EPT.MAX_ITEMS do
		local p = win .. "Row" .. i
		MakeSolidChild(win, p .. "BG", "ArtemisOverlayRectTemplate")
		WindowSetShowing(p .. "BG", false)

		MakeLabelChild(win, p .. "State", 0.72, "center", 80, 235, 140)
		WindowSetShowing(p .. "State", false)

		CreateWindowFromTemplate(p .. "Icon", "ArtemisItemSpriteTemplate", win)
		WindowSetHandleInput(p .. "Icon", false)
		WindowSetDimensions(p .. "Icon", 16, 16)
		WindowSetShowing(p .. "Icon", false)

		MakeLabelChild(win, p .. "Name",  0.72, "left", 232, 238, 246)
		WindowSetShowing(p .. "Name", false)

		MakeLabelChild(win, p .. "Badge", 0.68, "right", 255, 210, 80)
		WindowSetShowing(p .. "Badge", false)
	end

	-- Footer divider & legend
	MakeSolidChild(win, win .. "DivBot", "ArtemisLineTemplate")
	WindowSetDimensions(win .. "DivBot", 312, 1)
	MakeLabelChild(win, win .. "FooterLbl", 0.62, "left", 162, 178, 198)
	MakeLabelChild(win, win .. "BindLbl",   0.62, "right", 242, 206, 112)

	-- Register async property & object info listeners on our own window
	if not EPT.EventsHooked then
		EPT.EventsHooked = true
		if WindowData and WindowData.ItemProperties and WindowData.ItemProperties.Event then
			WindowRegisterEventHandler(win, WindowData.ItemProperties.Event, "Artemis.EquipPreviewTooltip.OnItemPropertiesUpdated")
		end
		if WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo.Event then
			WindowRegisterEventHandler(win, WindowData.ObjectInfo.Event, "Artemis.EquipPreviewTooltip.OnObjectInfoUpdated")
		end
	end

	if not EPT.ThemeHooked and Artemis and Artemis.Theme and Artemis.Theme.RegisterListener then
		EPT.ThemeHooked = true
		Artemis.Theme.RegisterListener("EquipPreviewTooltip", function() EPT.ApplyTheme() end)
	end

	if not EPT.WatchdogHooked and Artemis and Artemis.Scheduler and Artemis.Scheduler.Register then
		EPT.WatchdogHooked = true
		Artemis.Scheduler.Register("EquipPreviewWatchdog", "fast", function()
			EPT.OnWatchdogTick()
		end)
	end

	EPT.ApplyTheme()
end

----------------------------------------------------------------
-- 6. Row Rendering & Differential Header/Badge Updates
----------------------------------------------------------------
local BADGE_META = {
	INS   = { text = "[INS]", r = 255, g = 210, b = 80  },
	BLS   = { text = "[BLS]", r = 140, g = 225, b = 255 },
	NO    = { text = "[!NO]", r = 255, g = 95,  b = 95  },
	CUR   = { text = "[CUR]", r = 210, g = 130, b = 255 },
	["..."] = { text = "[...]", r = 160, g = 170, b = 185 },
}

local STATE_META = {
	worn    = { glyph = "●", r = 80,  g = 235, b = 140 },
	bag     = { glyph = "○", r = 110, g = 205, b = 255 },
	missing = { glyph = "×", r = 155, g = 165, b = 180 },
}

local function UpdateHeaderSummary()
	local win = EPT.WIN
	if not DoesWindowNameExist(win) then return end

	local wornCnt, bagCnt, missCnt, noProtCnt, pendingCnt = 0, 0, 0, 0, 0
	for i = 1, #EPT.CurrentItems do
		local it = EPT.CurrentItems[i]
		if it.state == "worn" then
			wornCnt = wornCnt + 1
		elseif it.state == "bag" then
			bagCnt = bagCnt + 1
		else
			missCnt = missCnt + 1
		end
		if it.state ~= "missing" then
			if it.prot == "NO" then
				noProtCnt = noProtCnt + 1
			elseif it.prot == "..." then
				pendingCnt = pendingCnt + 1
			end
		end
	end

	local sumStr = string.format("●%d ○%d ×%d", wornCnt, bagCnt, missCnt)
	LabelSetText(win .. "SumLbl", W(sumStr))

	local carriedCnt = wornCnt + bagCnt
	if noProtCnt > 0 then
		WindowSetShowing(win .. "WarnLbl", true)
		LabelSetText(win .. "WarnLbl", W(string.format("!NO:%d", noProtCnt)))
		LabelSetTextColor(win .. "WarnLbl", 255, 95, 95)
	elseif carriedCnt > 0 and pendingCnt == 0 then
		WindowSetShowing(win .. "WarnLbl", true)
		LabelSetText(win .. "WarnLbl", W(IsEnglish() and "OK" or "保護済"))
		LabelSetTextColor(win .. "WarnLbl", 95, 228, 148)
	else
		WindowSetShowing(win .. "WarnLbl", false)
	end
end

local function RenderSingleRow(idx, rowX, rowY, colW)
	local win = EPT.WIN
	local p = win .. "Row" .. idx
	local it = EPT.CurrentItems[idx]
	if not it then
		WindowSetShowing(p .. "BG", false)
		WindowSetShowing(p .. "State", false)
		WindowSetShowing(p .. "Icon", false)
		WindowSetShowing(p .. "Name", false)
		WindowSetShowing(p .. "Badge", false)
		return
	end

	local pal = GetPanelPalette()
	local isUninsured = (it.state ~= "missing" and it.prot == "NO")
	local bgCol = isUninsured and pal.rowWarn or ((idx % 2 == 1) and pal.rowOdd or pal.rowEven)

	WindowSetShowing(p .. "BG", true)
	WindowSetDimensions(p .. "BG", colW, 20)
	WindowClearAnchors(p .. "BG")
	WindowAddAnchor(p .. "BG", "topleft", win, "topleft", rowX, rowY)
	WindowSetTintColor(p .. "BG", bgCol.r, bgCol.g, bgCol.b)
	WindowSetAlpha(p .. "BG", bgCol.a)

	-- State glyph (● / ○ / ×)
	local sm = STATE_META[it.state] or STATE_META.missing
	WindowSetShowing(p .. "State", true)
	SetScaledLabelBounds(p .. "State", 16, 18, 0.72)
	WindowClearAnchors(p .. "State")
	WindowAddAnchor(p .. "State", "topleft", win, "topleft", rowX + 2, rowY + 2)
	LabelSetText(p .. "State", W(sm.glyph))
	LabelSetTextColor(p .. "State", sm.r, sm.g, sm.b)

	-- 16x16 mini item sprite
	local hasIcon = EPT.ApplyItemSpriteToBox(p .. "Icon", it.oid, 16, it.state == "missing")
	WindowSetShowing(p .. "Icon", hasIcon)
	if hasIcon then
		local iw, ih = WindowGetDimensions(p .. "Icon")
		iw = tonumber(iw) or 16
		ih = tonumber(ih) or 16
		local ox = math.floor((16 - iw) * 0.5)
		local oy = math.floor((18 - ih) * 0.5)
		WindowClearAnchors(p .. "Icon")
		WindowAddAnchor(p .. "Icon", "topleft", win, "topleft", rowX + 19 + ox, rowY + 1 + oy)
	end

	-- Protection badge (right 48px, carried only)
	local badgeW = 48
	local bm = (it.state ~= "missing") and BADGE_META[it.prot] or nil
	if bm then
		WindowSetShowing(p .. "Badge", true)
		SetScaledLabelBounds(p .. "Badge", badgeW, 18, 0.68)
		WindowClearAnchors(p .. "Badge")
		WindowAddAnchor(p .. "Badge", "topleft", win, "topleft", rowX + colW - badgeW - 3, rowY + 2)
		LabelSetText(p .. "Badge", W(bm.text))
		LabelSetTextColor(p .. "Badge", bm.r, bm.g, bm.b)
	else
		WindowSetShowing(p .. "Badge", false)
	end

	-- Item name (truncated cleanly within remaining width)
	local nameX = rowX + 39
	local nameW = math.max(60, colW - 39 - (bm and (badgeW + 6) or 6))
	WindowSetShowing(p .. "Name", true)
	SetScaledLabelBounds(p .. "Name", nameW, 18, 0.72)
	WindowClearAnchors(p .. "Name")
	WindowAddAnchor(p .. "Name", "topleft", win, "topleft", nameX, rowY + 2)
	LabelSetText(p .. "Name", W(FitText(it.name, 0.72, nameW - 2)))
	if it.state == "missing" then
		LabelSetTextColor(p .. "Name", 145, 155, 170)
	elseif isUninsured then
		LabelSetTextColor(p .. "Name", 255, 175, 175)
	elseif it.state == "worn" then
		LabelSetTextColor(p .. "Name", 236, 244, 252)
	else
		LabelSetTextColor(p .. "Name", 214, 228, 244)
	end
end

local function PositionPanelNearAnchor(anchorWin, panelW, panelH)
	local win = EPT.WIN
	if not DoesWindowNameExist(win) then return end

	local uiScale = (InterfaceCore and tonumber(InterfaceCore.scale)) or 1.0
	if uiScale <= 0 then uiScale = 1.0 end
	local screenW = ((SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 1920) / uiScale
	local screenH = ((SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 1080) / uiScale

	local ax, ay, aw, ah = screenW * 0.5, screenH * 0.5, 48, 48
	if anchorWin and DoesWindowNameExist(anchorWin) then
		local sx, sy = WindowGetScreenPosition(anchorWin)
		local dw, dh = WindowGetDimensions(anchorWin)
		local asc = (WindowGetScale and tonumber(WindowGetScale(anchorWin))) or 1.0
		if asc <= 0 then asc = 1.0 end
		ax = (tonumber(sx) or 0) / uiScale
		ay = (tonumber(sy) or 0) / uiScale
		aw = (tonumber(dw) or 48) * asc
		ah = (tonumber(dh) or 48) * asc
	end

	local margin = 8
	local px = ax + (aw - panelW) * 0.5
	local py = ay - panelH - 8 -- prefer above slot
	if py < margin then
		py = ay + ah + 8 -- flip below if clipped at top
	end
	if px + panelW > screenW - margin then
		px = screenW - margin - panelW
	end
	if px < margin then
		px = margin
	end
	if py + panelH > screenH - margin then
		py = screenH - margin - panelH
	end
	if py < margin then
		py = margin
	end

	WindowClearAnchors(win)
	WindowAddAnchor(win, "topleft", "Root", "topleft", math.floor(px + 0.5), math.floor(py + 0.5))
end

----------------------------------------------------------------
-- 7. Public Show / Hide / Async Differential Refresh
----------------------------------------------------------------
function EPT.ShowPanel(opts)
	if type(opts) ~= "table" then return false end
	EPT.EnsureCacheLoaded()
	EPT.EnsurePanelBuilt()

	-- Hide standard UO ItemProperties tooltip so two tooltips never overlap
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		-- Temporarily guard against recursive Hide
		EPT._suppressClearHook = true
		pcall(ItemProperties.ClearMouseOverItem)
		EPT._suppressClearHook = false
	end
	if Tooltips and Tooltips.ClearTooltip then
		pcall(Tooltips.ClearTooltip)
	end

	-- Release previous hover's acquired refs before acquiring new ones
	EPT.ReleaseAllAcquired()

	local oids        = opts.items or {}
	local titleBase   = SanitizeOneLine(opts.title or "装備登録")
	local arcaneLines = opts.arcaneLines or {}
	local bindingStr  = SanitizeOneLine(S(opts.bindingText or ""))
	local anchorWin   = opts.anchorWin

	local pdSet = EPT.BuildPaperdollSet()
	local items = {}
	local rowMap = {}
	local limit = math.min(#oids, EPT.MAX_ITEMS)

	for i = 1, limit do
		local oid = tonumber(oids[i]) or 0
		if oid > 0 then
			AcquireTempObjectInfo(oid)
			local state = EPT.GetItemOwnership(oid, pdSet)
			local live = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
			local nameStr = ""
			if live then
				EPT.RememberItem(oid, live)
				if live.name and live.name ~= L"" and live.name ~= "" then
					nameStr = SanitizeOneLine(S(live.name))
				end
			end
			if nameStr == "" then
				nameStr = EPT.FormatMissingName(oid)
			end
			local prot = ""
			if state ~= "missing" then
				prot = EPT.GetItemProtectionCode(oid, true)
			end
			local idx = #items + 1
			items[idx] = {
				oid   = oid,
				state = state,
				prot  = prot,
				name  = nameStr,
			}
			rowMap[oid] = idx
		end
	end

	EPT.CurrentItems  = items
	EPT.CurrentRowMap = rowMap
	EPT.CurrentAnchor = anchorWin
	EPT.CurrentHeader = {
		title       = titleBase,
		arcaneLines = arcaneLines,
		bindingStr  = bindingStr,
	}

	-- Compute dynamic layout (1 col for 0..6 items, 2 cols for 7..20 items)
	local count      = #items
	local cols       = (count >= 7) and 2 or 1
	local rowsPerCol = (count > 0) and math.ceil(count / cols) or 1
	local padX       = 10
	local colGap     = 10
	local colW       = (cols == 2) and 294 or 344
	local panelW     = padX * 2 + colW * cols + (cols - 1) * colGap

	local y = 28 -- Header height
	local win = EPT.WIN

	-- Header layout
	local titleDisplay = string.format("%s (%d/%d)", titleBase, count, EPT.MAX_ITEMS)
	local warnW = 58
	local sumW  = 108
	local titleW = math.max(110, panelW - padX * 2 - sumW - warnW - 8)
	SetScaledLabelBounds(win .. "TitleLbl", titleW, 20, 0.78)
	WindowClearAnchors(win .. "TitleLbl")
	WindowAddAnchor(win .. "TitleLbl", "topleft", win, "topleft", padX, 5)
	LabelSetText(win .. "TitleLbl", W(FitText(titleDisplay, 0.78, titleW - 2)))

	SetScaledLabelBounds(win .. "SumLbl", sumW, 18, 0.70)
	WindowClearAnchors(win .. "SumLbl")
	WindowAddAnchor(win .. "SumLbl", "topleft", win, "topleft", panelW - padX - warnW - sumW - 4, 6)

	SetScaledLabelBounds(win .. "WarnLbl", warnW, 18, 0.70)
	WindowClearAnchors(win .. "WarnLbl")
	WindowAddAnchor(win .. "WarnLbl", "topleft", win, "topleft", panelW - padX - warnW, 6)

	WindowSetDimensions(win .. "DivTop", panelW - padX * 2, 1)
	WindowClearAnchors(win .. "DivTop")
	WindowAddAnchor(win .. "DivTop", "topleft", win, "topleft", padX, y)
	y = y + 4

	-- Optional ArcaneEquip charge summary band
	if #arcaneLines > 0 then
		local line1 = arcaneLines[1] or ""
		local line2 = arcaneLines[2] or ""
		WindowSetShowing(win .. "ArcaneLbl1", true)
		SetScaledLabelBounds(win .. "ArcaneLbl1", panelW - padX * 2, 16, 0.66)
		WindowClearAnchors(win .. "ArcaneLbl1")
		WindowAddAnchor(win .. "ArcaneLbl1", "topleft", win, "topleft", padX, y)
		LabelSetText(win .. "ArcaneLbl1", W(FitText(line1, 0.66, panelW - padX * 2 - 2)))
		y = y + 17
		if line2 ~= "" then
			WindowSetShowing(win .. "ArcaneLbl2", true)
			SetScaledLabelBounds(win .. "ArcaneLbl2", panelW - padX * 2, 16, 0.66)
			WindowClearAnchors(win .. "ArcaneLbl2")
			WindowAddAnchor(win .. "ArcaneLbl2", "topleft", win, "topleft", padX, y)
			LabelSetText(win .. "ArcaneLbl2", W(FitText(line2, 0.66, panelW - padX * 2 - 2)))
			y = y + 17
		else
			WindowSetShowing(win .. "ArcaneLbl2", false)
		end
		WindowSetShowing(win .. "ArcaneDiv", true)
		WindowSetDimensions(win .. "ArcaneDiv", panelW - padX * 2, 1)
		WindowClearAnchors(win .. "ArcaneDiv")
		WindowAddAnchor(win .. "ArcaneDiv", "topleft", win, "topleft", padX, y + 1)
		y = y + 5
	else
		WindowSetShowing(win .. "ArcaneLbl1", false)
		WindowSetShowing(win .. "ArcaneLbl2", false)
		WindowSetShowing(win .. "ArcaneDiv", false)
	end

	-- Item rows (column-major: left col 1..rowsPerCol, right col rowsPerCol+1..count)
	EPT._layout = { padX = padX, colW = colW, colGap = colGap, rowsPerCol = rowsPerCol, gridTopY = y }
	if count == 0 then
		WindowSetShowing(win .. "EmptyLbl", true)
		SetScaledLabelBounds(win .. "EmptyLbl", panelW - padX * 2, 20, 0.72)
		WindowClearAnchors(win .. "EmptyLbl")
		WindowAddAnchor(win .. "EmptyLbl", "topleft", win, "topleft", padX, y + 2)
		LabelSetText(win .. "EmptyLbl", W(IsEnglish() and "No items registered" or "登録されている装備はありません"))
		for i = 1, EPT.MAX_ITEMS do
			RenderSingleRow(i, 0, 0, colW)
		end
		y = y + 24
	else
		WindowSetShowing(win .. "EmptyLbl", false)
		for i = 1, EPT.MAX_ITEMS do
			if i <= count then
				local cIdx = (i <= rowsPerCol) and 0 or 1
				local rIdx = (i <= rowsPerCol) and (i - 1) or (i - rowsPerCol - 1)
				local rx = padX + cIdx * (colW + colGap)
				local ry = y + rIdx * 22
				RenderSingleRow(i, rx, ry, colW)
			else
				RenderSingleRow(i, 0, 0, colW)
			end
		end
		y = y + rowsPerCol * 22 + 4
	end

	-- Footer divider & legend (③ notation)
	WindowSetDimensions(win .. "DivBot", panelW - padX * 2, 1)
	WindowClearAnchors(win .. "DivBot")
	WindowAddAnchor(win .. "DivBot", "topleft", win, "topleft", padX, y)
	y = y + 4

	local hasBind = (bindingStr ~= "")
	local bindW = hasBind and 92 or 0
	local footW = panelW - padX * 2 - bindW - (hasBind and 6 or 0)
	local legend = IsEnglish()
		and "●Worn ○Bag ×Missing | [INS]Insured [BLS]Blessed [!NO]Uninsured [CUR]Cursed"
		or  "●装備 ○鞄 ×未所持 | [INS]保険 [BLS]ブレス [!NO]無保険 [CUR]呪い"
	SetScaledLabelBounds(win .. "FooterLbl", footW, 16, 0.62)
	WindowClearAnchors(win .. "FooterLbl")
	WindowAddAnchor(win .. "FooterLbl", "topleft", win, "topleft", padX, y)
	LabelSetText(win .. "FooterLbl", W(FitText(legend, 0.62, footW - 2)))

	if hasBind then
		WindowSetShowing(win .. "BindLbl", true)
		SetScaledLabelBounds(win .. "BindLbl", bindW, 16, 0.62)
		WindowClearAnchors(win .. "BindLbl")
		WindowAddAnchor(win .. "BindLbl", "topleft", win, "topleft", panelW - padX - bindW, y)
		LabelSetText(win .. "BindLbl", W(FitText(bindingStr, 0.62, bindW - 2)))
	else
		WindowSetShowing(win .. "BindLbl", false)
	end

	local panelH = y + 20
	WindowSetDimensions(win, panelW, panelH)
	WindowSetDimensions(win .. "HdrBG", panelW - 2, 25)

	UpdateHeaderSummary()
	EPT.ApplyTheme()
	PositionPanelNearAnchor(anchorWin, panelW, panelH)
	WindowSetLayer(win, Window.Layers.OVERLAY)
	WindowSetShowing(win, true)
	EPT.Visible = true
	EPT.FlushCache(false)
	return true
end

function EPT.Hide()
	if EPT._suppressClearHook then return end
	EPT.Visible = false
	EPT.CurrentAnchor = nil
	EPT.CurrentItems = {}
	EPT.CurrentRowMap = {}
	EPT.ReleaseAllAcquired()
	if DoesWindowNameExist(EPT.WIN) then
		WindowSetShowing(EPT.WIN, false)
	end
	EPT.FlushCache(false)
end

function EPT.OnItemPropertiesUpdated()
	if not EPT.Visible then return end
	local oid = tonumber(WindowData and WindowData.UpdateInstanceId) or 0
	if oid <= 0 then return end
	local idx = EPT.CurrentRowMap[oid]
	if not idx then return end
	local it = EPT.CurrentItems[idx]
	if not it or it.state == "missing" then return end

	local newProt = EPT.GetItemProtectionCode(oid, false)
	if newProt ~= it.prot then
		it.prot = newProt
		local lay = EPT._layout
		if lay then
			local cIdx = (idx <= lay.rowsPerCol) and 0 or 1
			local rIdx = (idx <= lay.rowsPerCol) and (idx - 1) or (idx - lay.rowsPerCol - 1)
			RenderSingleRow(idx, lay.padX + cIdx * (lay.colW + lay.colGap), lay.gridTopY + rIdx * 22, lay.colW)
		end
		UpdateHeaderSummary()
	end
end

function EPT.OnObjectInfoUpdated()
	if not EPT.Visible then return end
	local oid = tonumber(WindowData and WindowData.UpdateInstanceId) or 0
	if oid <= 0 then return end
	local idx = EPT.CurrentRowMap[oid]
	if not idx then return end
	local it = EPT.CurrentItems[idx]
	if not it then return end

	local state = EPT.GetItemOwnership(oid)
	local live = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
	if live then
		EPT.RememberItem(oid, live)
		if live.name and live.name ~= L"" and live.name ~= "" then
			it.name = SanitizeOneLine(S(live.name))
		end
		it.state = state
		if state ~= "missing" and it.prot == "" then
			it.prot = EPT.GetItemProtectionCode(oid, true)
		end
		local lay = EPT._layout
		if lay then
			local cIdx = (idx <= lay.rowsPerCol) and 0 or 1
			local rIdx = (idx <= lay.rowsPerCol) and (idx - 1) or (idx - lay.rowsPerCol - 1)
			RenderSingleRow(idx, lay.padX + cIdx * (lay.colW + lay.colGap), lay.gridTopY + rIdx * 22, lay.colW)
		end
		UpdateHeaderSummary()
	end
end

function EPT.OnWatchdogTick()
	if not EPT.Visible then
		if EPT.CacheDirty then
			EPT.FlushCache(false)
		end
		return
	end
	local anchor = EPT.CurrentAnchor
	if not anchor or not DoesWindowNameExist(anchor) or not WindowGetShowing(anchor) then
		EPT.Hide()
		return
	end
	local mo = SystemData and SystemData.MouseOverWindow and SystemData.MouseOverWindow.name or ""
	if mo == "" or string.find(mo, anchor, 1, true) ~= 1 then
		EPT.Hide()
	end
end

----------------------------------------------------------------
-- 8. Hotbar Slot Inspector (Equip Items / ArcaneEquip / Equip-Macro)
----------------------------------------------------------------
local function ReadEquipActionItems(hotbarId, itemIndex, subIndex)
	local out = {}
	if not (UserActionEquipItemsGetNumItems and UserActionEquipItemsGetItem) then
		return out
	end
	local okN, rawN = pcall(UserActionEquipItemsGetNumItems, hotbarId, itemIndex, subIndex)
	local n = okN and (tonumber(rawN) or 0) or 0
	for i = 0, math.min(n, EPT.MAX_ITEMS) - 1 do
		local okI, rawOid = pcall(UserActionEquipItemsGetItem, hotbarId, itemIndex, subIndex, i)
		local oid = okI and (tonumber(rawOid) or 0) or 0
		if oid > 0 and oid ~= -1 then
			out[#out + 1] = oid
		end
	end
	return out
end

function EPT.TryShowForHotbarSlot(windowName, slotWin, hotbarId, itemIndex, bindingText)
	local anchorWin = (slotWin and DoesWindowNameExist(slotWin)) and slotWin or windowName
	local hbId = tonumber(hotbarId) or 0
	local idx  = tonumber(itemIndex) or 0
	if hbId <= 0 or idx <= 0 then return false end

	-- 1. ArcaneEquip runner macro (Step 2 Equip Items + Arcane charge stock summary)
	if Artemis and Artemis.ArcaneEquip and Artemis.ArcaneEquip.GetHoverSummary then
		local aeqSum = Artemis.ArcaneEquip.GetHoverSummary(hbId, idx)
		if aeqSum then
			return EPT.ShowPanel({
				anchorWin   = anchorWin,
				title       = aeqSum.title or "神秘装備対応・一括装備",
				items       = aeqSum.items or {},
				arcaneLines = aeqSum.arcaneLines or {},
				bindingText = bindingText,
			})
		end
	end

	local equipType = (SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_EQUIP_ITEMS) or 14
	local macroType = (SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_MACRO) or 5
	local macroRefType = (SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_MACRO_REFERENCE) or 17

	local actType = SafeGetUserActionType(hbId, idx, 0)
	if actType == macroRefType and MacroSystemGetMacroIndexById then
		local aid = SafeGetUserActionId(hbId, idx, 0)
		local mIdx = tonumber((MacroSystemGetMacroIndexById(aid))) or 0
		if mIdx > 0 then
			actType = macroType
			hbId    = (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
			idx     = mIdx
		end
	end

	-- 2. Standard Equip Items slot
	if actType == equipType then
		local items = ReadEquipActionItems(hbId, idx, 0)
		return EPT.ShowPanel({
			anchorWin   = anchorWin,
			title       = IsEnglish() and "Equip Items" or "装備登録",
			items       = items,
			bindingText = bindingText,
		})
	end

	-- 3. Any user macro containing a TYPE_EQUIP_ITEMS step
	if actType == macroType and UserActionMacroGetNumActions then
		local okC, rawSteps = pcall(UserActionMacroGetNumActions, hbId, idx)
		local stepCnt = okC and (tonumber(rawSteps) or 0) or 0
		local foundSub = 0
		for s = 1, math.min(stepCnt, 16) do
			if SafeGetUserActionType(hbId, idx, s) == equipType then
				foundSub = s
				break
			end
		end
		if foundSub > 0 then
			local items = ReadEquipActionItems(hbId, idx, foundSub)
			local macroName = ""
			if UserActionMacroGetName then
				local okNm, nmW = pcall(UserActionMacroGetName, hbId, idx)
				if okNm and nmW and nmW ~= L"" then
					macroName = SanitizeOneLine(S(nmW))
				end
			end
			if macroName == "" then
				macroName = IsEnglish() and "Equip Macro" or "装備マクロ"
			end
			return EPT.ShowPanel({
				anchorWin   = anchorWin,
				title       = macroName,
				items       = items,
				bindingText = bindingText,
			})
		end
	end

	return false
end

function EPT.Shutdown()
	EPT.Hide()
	EPT.FlushCache(true)
end

----------------------------------------------------------------
-- 9. BUG-593 Regression Self-Test (Cache / Ownership / Protection / Zero-Leak)
----------------------------------------------------------------
function EPT.RunSelfTest()
	local results = { passed = 0, failed = 0, checks = {} }
	local function assertCheck(cond, name)
		if cond then
			results.passed = results.passed + 1
			results.checks[#results.checks + 1] = { name = name, ok = true }
		else
			results.failed = results.failed + 1
			results.checks[#results.checks + 1] = { name = name, ok = false }
		end
	end

	local origCache       = EPT.ItemCache
	local origCacheLoaded = EPT.CacheLoaded
	local origDirty       = EPT.CacheDirty
	local origAcqProps    = EPT.AcquiredProps
	local origAcqObj      = EPT.AcquiredObjInfo
	local origWinData     = WindowData
	local origUnreg       = UnregisterWindowData
	local origReg         = RegisterWindowData

	local okRun, runErr = pcall(function()
		EPT.ItemCache       = {}
		EPT.CacheLoaded     = true
		EPT.CacheDirty      = false
		EPT.AcquiredProps   = {}
		EPT.AcquiredObjInfo = {}

		local regCount, unregCount = 0, 0
		RegisterWindowData   = function() regCount = regCount + 1 end
		UnregisterWindowData = function() unregCount = unregCount + 1 end

		local PID = 100593
		local OID_WORN_INS = 9005931
		local OID_BAG_NO   = 9005932
		local OID_MISSING  = 9005933
		local OID_UNKNOWN  = 9005934

		WindowData = {
			PlayerStatus   = { PlayerId = PID },
			Paperdoll      = { [PID] = { numSlots = 2, [1] = { slotId = OID_WORN_INS } } },
			ObjectInfo     = {
				Type = 1,
				[OID_WORN_INS] = { objectType = 4234, hueId = 1152, name = W("Ring of the Elements"), hue = { r = 255, g = 255, b = 255, a = 255 } },
				[OID_BAG_NO]   = { objectType = 5140, hueId = 0, name = W("Plate Tunic"), containerId = 777593, hue = { r = 0, g = 0, b = 0, a = 0 } },
			},
			ItemProperties = {
				Type = 2,
				[OID_WORN_INS] = { PropertiesTids = { 1042971, 1061682 } }, -- Insured
				[OID_BAG_NO]   = { PropertiesTids = { 1042971 } },          -- Uninsured
			},
		}

		-- 1. RememberItem & Missing Name Fallback
		EPT.RememberItem(OID_WORN_INS)
		EPT.ItemCache[OID_MISSING] = { name = "Cached Cloak", objectType = 5397, iconId = 5397, hueId = 0, hueR = 255, hueG = 255, hueB = 255, updatedAt = 1 }
		assertCheck(EPT.GetRememberedItem(OID_WORN_INS) and EPT.GetRememberedItem(OID_WORN_INS).name == "Ring of the Elements", "CASE1_REMEMBER_ITEM")
		assertCheck(EPT.FormatMissingName(OID_MISSING) == "Cached Cloak", "CASE2_MISSING_USES_CACHED_NAME")
		assertCheck(string.find(EPT.FormatMissingName(OID_UNKNOWN), "00896C0E", 1, true) ~= nil, "CASE3_UNKNOWN_FORMATS_HEX_ID")

		-- 2. Ownership & Protection Classification
		local pdSet = EPT.BuildPaperdollSet()
		assertCheck(EPT.GetItemOwnership(OID_WORN_INS, pdSet) == "worn", "CASE4_WORN_DETECTION")
		assertCheck(EPT.GetItemOwnership(OID_MISSING, pdSet) == "missing", "CASE5_MISSING_DETECTION")
		assertCheck(EPT.GetItemProtectionCode(OID_WORN_INS, false) == "INS", "CASE6_INSURED_CODE")
		assertCheck(EPT.GetItemProtectionCode(OID_BAG_NO, false) == "NO", "CASE7_UNINSURED_CODE")

		-- 3. Strict 1:1 Acquire / Release (Zero Leak)
		EPT.GetItemProtectionCode(OID_MISSING, true)
		AcquireTempObjectInfo(OID_MISSING)
		EPT.ReleaseAllAcquired()
		assertCheck(regCount == unregCount and regCount == 2 and next(EPT.AcquiredProps) == nil and next(EPT.AcquiredObjInfo) == nil, "CASE8_ZERO_LEAK_RELEASE")

		-- 4. Sub-bag detection even when ObjectInfo is nil
		local origIsInBp = IsInPlayerBackPack
		local OID_SUBBAG_UNLOADED = 9005935
		IsInPlayerBackPack = function(id) return id == OID_SUBBAG_UNLOADED end
		local subSt = EPT.GetItemOwnership(OID_SUBBAG_UNLOADED, pdSet)
		IsInPlayerBackPack = origIsInBp
		assertCheck(subSt == "bag", "CASE9_SUBBAG_WITHOUT_OBJECTINFO")
	end)

	EPT.ItemCache        = origCache
	EPT.CacheLoaded      = origCacheLoaded
	EPT.CacheDirty       = origDirty
	EPT.AcquiredProps    = origAcqProps
	EPT.AcquiredObjInfo  = origAcqObj
	WindowData           = origWinData
	UnregisterWindowData = origUnreg
	RegisterWindowData   = origReg

	if not okRun then
		results.failed = results.failed + 1
		results.checks[#results.checks + 1] = { name = "RUNTIME_ERROR: " .. tostring(runErr), ok = false }
	end
	return results
end
