----------------------------------------------------------------
-- Artemis Clean HotbarSystem (Rebuilt from Scratch for UO_Artemis)
-- File: Modules/HotbarSystem.lua
--
-- Design Principles:
-- 1. Zero legacy dependencies on MiniTexturePack / MapWindow / CharacterSheet.
-- 2. 100% C++ Hotbar (SystemData.Hotbar / UserAction*) & Macro/Action compatibility.
-- 3. Built-in Multi-Filter Architecture per slot:
--    - Base Spotlight ($parentSquareIconBG = ArtemisSlotSpotlight, always visible)
--    - Main Icon ($parentSquareIcon, 44x44 for Spells/Skills/Macros, 45x45 TileArt for Items)
--    - Color Tint Filter ($parentFilterTint: Out-of-Range / Out-of-Mana / Out-of-Stock / Casting)
--    - Cooldown Curtain Filter ($parentFilterCooldown + $parentBandageTime text)
--    - Target-Type Colored Frame ($parentOverlay) & Active Alert Frame ($parentAlert)
-- 4. Never sets C++ ButtonSetDisabledFlag(element, true) so C++ (0x004fc380)
--    never blocks keyboard hotkeys.
----------------------------------------------------------------

HotbarSystem = {}

----------------------------------------------------------------
-- Constants & State Tables
----------------------------------------------------------------
HotbarSystem.STATIC_HOTBAR_ID = 1
HotbarSystem.MAX_HOTBAR_ID = 5000

HotbarSystem.TID_CLEAR_ITEM             = 1077858
HotbarSystem.TID_ASSIGN_HOTKEY          = 1078019
HotbarSystem.TID_NEW_HOTBAR             = 1078020
HotbarSystem.TID_DESTROY_HOTBAR         = 1078026
HotbarSystem.TID_DESTROY_CONFIRM        = 1078027
HotbarSystem.TID_CURSOR                 = 1078071
HotbarSystem.TID_SELF                   = 1078072
HotbarSystem.TID_CURRENT                = 1078073
HotbarSystem.TID_OBJECT_ID              = 1094772
HotbarSystem.TID_TARGET                 = 1078074
HotbarSystem.TID_EDIT_ITEM              = 1078196
HotbarSystem.TID_ENABLE_REPEAT          = 1079431
HotbarSystem.TID_DISABLE_REPEAT         = 1079433
HotbarSystem.TID_LOCK_HOTBAR            = 1115431
HotbarSystem.TID_UNLOCK_HOTBAR          = 1115432
HotbarSystem.TID_ASSIGN_HOTKEY_DESC     = 1078096
HotbarSystem.TID_REQUEST_TARGET_ID_DESC = 1094788

HotbarSystem.ContextReturnCodes = {
	CLEAR_ITEM      = 1,
	ASSIGN_KEY      = 2,
	NEW_HOTBAR      = 3,
	DESTROY_HOTBAR  = 4,
	TARGET_SELF     = 5,
	TARGET_CURRENT  = 6,
	TARGET_CURSOR   = 7,
	TARGET_OBJECT_ID= 8,
	EDIT_ITEM       = 9,
	ENABLE_REPEAT   = 10,
	DISABLE_REPEAT  = 11,
	LOCK_HOTBAR     = 12,
}

-- [BUG-089] Use canonical SystemData.Hotbar.TargetType constants (NONE=0, CURRENT=1, CURSOR=2, SELF=3, OBJECT_ID=4)
local _TT = (SystemData and SystemData.Hotbar and SystemData.Hotbar.TargetType) or {}
local TT_NONE      = _TT.TARGETTYPE_NONE      or 0
local TT_CURRENT   = _TT.TARGETTYPE_CURRENT   or 1
local TT_CURSOR    = _TT.TARGETTYPE_CURSOR    or 2
local TT_SELF      = _TT.TARGETTYPE_SELF      or 3
local TT_OBJECT_ID = _TT.TARGETTYPE_OBJECT_ID or 4

HotbarSystem.TargetTypeTintColors = {
	[TT_NONE]      = {  86, 103, 130 }, -- TARGETTYPE_NONE (BUG-143 Plan 2 Balanced Slate #566782)
	[TT_CURRENT]   = { 255,  55,  55 }, -- TARGETTYPE_CURRENT (Crimson Red)
	[TT_CURSOR]    = {  70, 220,  90 }, -- TARGETTYPE_CURSOR (Emerald Green)
	[TT_SELF]      = {  30, 160, 255 }, -- TARGETTYPE_SELF (Cyan Blue)
	[TT_OBJECT_ID] = { 240, 195,  60 }, -- TARGETTYPE_OBJECT_ID (Gold)
}

HotbarSystem.DARK_SLOT_STYLE = {
	border   = { 86, 103, 130 },                        -- #566782 balanced slate border
	emptyBg  = { r = 38,  g = 49,  b = 67,  a = 0.80 }, -- #263143 balanced slate empty socket
	occBg    = { r = 45,  g = 58,  b = 79,  a = 0.86 }, -- #2D3A4F balanced slate occupied socket
	emptySp  = { r = 176, g = 198, b = 226, a = 0.28 }, -- quiet soft circular hint
	occSp    = { r = 208, g = 226, b = 248, a = 0.54 }, -- bright soft spotlight behind transparent items
	hkBg     = { r = 20,  g = 28,  b = 40 },            -- #141C28
}
HotbarSystem._SlotOccupiedState = HotbarSystem._SlotOccupiedState or {}

-- Color definitions for Hotkey Badges
HotbarSystem.DarkItemLabel    = { r = 245, g = 229, b = 0   }
HotbarSystem.LightItemLabel   = { r = 255, g = 255, b = 255 }
HotbarSystem.Plain            = { r = 245, g = 229, b = 0   }
HotbarSystem.Control          = { r = 255, g = 80,  b = 80  }
HotbarSystem.Alt              = { r = 80,  g = 255, b = 100 }
HotbarSystem.Shift            = { r = 80,  g = 165, b = 255 }
HotbarSystem.ControlAlt       = { r = 255, g = 230, b = 60  }
HotbarSystem.AltShift         = { r = 60,  g = 245, b = 245 }
HotbarSystem.ControlShift     = { r = 255, g = 100, b = 255 }
HotbarSystem.ControlAltShift  = { r = 195, g = 135, b = 245 }
HotbarSystem.CountdownTimer   = { r = 255, g = 215, b = 50  }

HotbarSystem.WARNINGLEVEL = 10
HotbarSystem.OffsetX = 945
HotbarSystem.OffsetY = 910
HotbarSystem.OffsetIncrement = -60

-- Runtime Tracking Tables
HotbarSystem.RegisteredSpellIcons        = {}
HotbarSystem.RegisteredGenericObjectType = {}
HotbarSystem.RegisteredObjects           = {}
HotbarSystem.ReferencedTextures          = {}
HotbarSystem.ObjectSlots                 = {}
HotbarSystem.ObjectSlotsSize             = {}
HotbarSystem.MacroReferenceSlots         = {}
HotbarSystem.MacroSkillSlots             = {}
HotbarSystem.MacroSpellSlots             = {}
HotbarSystem.HighlightedSpells           = {}
HotbarSystem.PlayerStatsElements         = {}
HotbarSystem.Spells                      = {}
HotbarSystem.Skills                      = {}
HotbarSystem.Specials                    = {}
HotbarSystem.Virtues                     = {}
HotbarSystem.SpecialActions              = {}
HotbarSystem.TalismanTimers              = {}
HotbarSystem.SlotFilters                 = {}
HotbarSystem.BindingsBackup              = {}
HotbarSystem._CooldownVisualState        = {}
HotbarSystem._SlotCoordCache             = HotbarSystem._SlotCoordCache or {}
HotbarSystem._SpecialState               = HotbarSystem._SpecialState or {}
HotbarSystem._SpellSlotState             = HotbarSystem._SpellSlotState or {}
HotbarSystem._LastStatVal                = HotbarSystem._LastStatVal or {}

local function GetSlotCoords(element)
	if not element then return nil, nil end
	local cached = HotbarSystem._SlotCoordCache[element]
	if cached then
		return cached[1], cached[2]
	end
	local fnd = string.find(element, "Button", 1, true)
	if not fnd then return nil, nil end
	local hbId = tonumber(string.sub(element, 7, fnd - 1))
	local idx  = tonumber(string.sub(element, fnd + 6))
	if hbId then
		HotbarSystem._SlotCoordCache[element] = { hbId, idx }
	end
	return hbId, idx
end

-- Cooldown Timers
HotbarSystem.ReflectionCooldown     = 0
HotbarSystem.EtherealVoyageCooldown = 0
HotbarSystem.AttunementCooldown     = 0
HotbarSystem.EvasionCooldown        = 0
HotbarSystem.StunTime               = 0
HotbarSystem.GrapeDelayTime         = 0
HotbarSystem.AppleDelayTime         = 0
HotbarSystem.HealPotDelayTime       = 0
HotbarSystem.BandageDelayTime       = 0
HotbarSystem.CustomCooldownExpires  = HotbarSystem.CustomCooldownExpires or {}
HotbarSystem.CustomCooldownMax      = HotbarSystem.CustomCooldownMax or {}

local BUILTIN_CD_FIELDS = {
	Apple          = { field = "AppleDelayTime",         defMax = 30  },
	HealPotion     = { field = "HealPotDelayTime",       defMax = 10  },
	Bandage        = { field = "BandageDelayTime",       defMax = 7   },
	Evasion        = { field = "EvasionCooldown",        defMax = 20  },
	Reflection     = { field = "ReflectionCooldown",     defMax = 30  },
	Attunement     = { field = "AttunementCooldown",     defMax = 120 },
	EtherealVoyage = { field = "EtherealVoyageCooldown", defMax = 300 },
	Grape          = { field = "GrapeDelayTime",         defMax = 120 },
}

function HotbarSystem.StartCooldown(key, seconds, maxSec)
	if type(key) ~= "string" or key == "" then return end
	local dur = tonumber(seconds) or 0
	if dur <= 0 then
		local b = BUILTIN_CD_FIELDS[key]
		if b then HotbarSystem[b.field] = 0 end
		HotbarSystem.CustomCooldownExpires[key] = nil
		return
	end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local b = BUILTIN_CD_FIELDS[key]
	if b then
		HotbarSystem[b.field] = dur
	end
	HotbarSystem.CustomCooldownExpires[key] = now + dur
	HotbarSystem.CustomCooldownMax[key]     = tonumber(maxSec) or (b and b.defMax) or dur
end

function HotbarSystem.GetCooldown(key)
	if type(key) ~= "string" or key == "" then return 0, 0 end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local b = BUILTIN_CD_FIELDS[key]
	local fieldRem = (b and tonumber(HotbarSystem[b.field])) or 0
	local expAt = HotbarSystem.CustomCooldownExpires and tonumber(HotbarSystem.CustomCooldownExpires[key]) or 0
	local expRem = (expAt > now) and (expAt - now) or 0
	local rem = math.max(0, fieldRem, expRem)
	local maxDur = (HotbarSystem.CustomCooldownMax and tonumber(HotbarSystem.CustomCooldownMax[key])) or (b and b.defMax) or rem
	return rem, maxDur
end
HotbarSystem.SkillDelayTimeMax      = 0
HotbarSystem.SkillDelayTime         = 0
HotbarSystem.SkillDelayExpireAt     = 0
HotbarSystem.SkillDelaySkillId      = -1
HotbarSystem.SkillDelayGlobal       = false

-- BUG-014: Official UO Active Skill Cooldown Table (0-based ServerId)
-- Group A (global = true): triggers shared NextSkillTime across all cooldown-eligible skill slots
-- Group B (global = false): 1s info/eval skills (displayed only on the triggered skill's own icon)
-- Group C (56 Imbuing): intentionally omitted (gump-only, no NextSkillTime)
HotbarSystem.SKILL_CD_EVENT_WIN = "ArtemisSkillCooldownListener"
HotbarSystem.SKILL_COOLDOWN_INFO = {
	-- Group A: 10s
	[21] = { cd = 10.0, targets = 0, global = true }, -- Hiding (instant)
	[47] = { cd = 10.0, targets = 0, global = true }, -- Stealth (instant)
	[46] = { cd = 10.0, targets = 0, global = true }, -- Meditation (instant)
	[38] = { cd = 10.0, targets = 0, global = true }, -- Tracking (instant)
	[33] = { cd = 10.0, targets = 1, global = true }, -- Stealing
	[48] = { cd = 10.0, targets = 1, global = true }, -- Remove Trap
	-- Group A: 8s (Bard skills support mastery reduction 8s/7s/6s)
	[9]  = { cd = 8.0,  targets = 1, global = true, bard = "peacemaking" }, -- Peacemaking
	[22] = { cd = 8.0,  targets = 2, global = true, bard = "provocation" }, -- Provocation (2-stage)
	[15] = { cd = 8.0,  targets = 1, global = true, bard = "discordance" }, -- Discordance
	[35] = { cd = 8.0,  targets = 1, global = true }, -- Animal Taming
	[6]  = { cd = 8.0,  targets = 1, global = true }, -- Begging
	-- Group A: 6s
	[14] = { cd = 6.0,  targets = 1, global = true, itemCd = 10.0 }, -- Detecting Hidden (6s ground / 10s box/item)
	[30] = { cd = 6.0,  targets = 2, global = true }, -- Poisoning (2-stage)
	-- Group A: 4s
	[32] = { cd = 4.0,  targets = 0, global = true }, -- Spirit Speak (instant)
	-- Group B: 1s info/eval skills (self-only display)
	[1]  = { cd = 1.0,  targets = 1, global = false }, -- Anatomy
	[2]  = { cd = 1.0,  targets = 1, global = false }, -- Animal Lore
	[3]  = { cd = 1.0,  targets = 1, global = false }, -- Item ID
	[4]  = { cd = 1.0,  targets = 1, global = false }, -- Arms Lore
	[16] = { cd = 1.0,  targets = 1, global = false }, -- Eval Int
	[19] = { cd = 1.0,  targets = 1, global = false }, -- Forensic Eval
	[23] = { cd = 1.0,  targets = 2, global = false }, -- Inscription (2-stage)
	[36] = { cd = 1.0,  targets = 1, global = false }, -- Taste ID
}
HotbarSystem.SkillCD = {
	lastReqSkillId = -1,
	lastReqAt      = -99,
	pending        = nil,
	lastCommit     = nil,
}
HotbarSystem.OldQTA                 = 0
HotbarSystem.QTA                    = 0

HotbarSystem.HighlightSpellIconInput = {
	highlightSpellID = 0,
	highlightSpellEnabled = 0,
}

----------------------------------------------------------------
-- Multi-Filter API for Hotbar Slots
-- Allows clean, conflict-free layering of visual states:
--   "out_of_stock"   : Dim icon + dark overlay
--   "out_of_range"   : Red tint overlay
--   "out_of_mana"    : Blue tint overlay
--   "casting"        : Amber tint overlay
--   "custom"         : Custom RGB/Alpha tint overlay
----------------------------------------------------------------
HotbarSystem.FILTER_DEFINITIONS = {
	out_of_range = { priority = 40, r = 255, g = 45,  b = 45,  alpha = 0.38 },
	out_of_mana  = { priority = 30, r = 40,  g = 115, b = 255, alpha = 0.40 },
	out_of_stock = { priority = 20, r = 0,   g = 0,   b = 0,   alpha = 0.42, dimIcon = true },
	casting      = { priority = 10, r = 255, g = 200, b = 50,  alpha = 0.22 },
}

function HotbarSystem.ResetSlotBaseVisuals(element, isOccupied)
	if not element or not DoesWindowNameExist(element) then return end
	local S = HotbarSystem.DARK_SLOT_STYLE

	local occupied = isOccupied
	if occupied == nil then
		local hStr, sStr = string.match(element, "^Hotbar(%d+)Button(%d+)$")
		if hStr and sStr and HotbarHasItem then
			occupied = (HotbarHasItem(tonumber(hStr), tonumber(sStr)) == true)
		else
			occupied = (HotbarSystem._SlotOccupiedState[element] == true)
		end
	else
		occupied = (occupied == true)
	end
	HotbarSystem._SlotOccupiedState[element] = occupied

	local slotBg = occupied and S.occBg or S.emptyBg
	local spot   = occupied and S.occSp or S.emptySp
	local hkCol  = S.hkBg

	local bgWin     = element .. "SlotBg"
	local stripeWin = element .. "SlotBgStripe"
	local spotWin   = element .. "SquareIconBG"
	local overWin   = element .. "Overlay"
	local hkBgWin   = element .. "HotkeyBackground"

	if DoesWindowNameExist(bgWin) then
		WindowSetShowing(bgWin, true)
		WindowSetTintColor(bgWin, slotBg.r, slotBg.g, slotBg.b)
		WindowSetAlpha(bgWin, slotBg.a)
	end
	if DoesWindowNameExist(stripeWin) then
		WindowSetShowing(stripeWin, false)
	end
	if DoesWindowNameExist(spotWin) then
		WindowSetDimensions(spotWin, 42, 42)
		DynamicImageSetTextureDimensions(spotWin, 64, 64)
		DynamicImageSetTextureScale(spotWin, 1.0)
		DynamicImageSetTexture(spotWin, "artemis_hotbar_spot_aa", 0, 0)
		WindowSetTintColor(spotWin, spot.r, spot.g, spot.b)
		WindowSetShowing(spotWin, true)
		WindowSetAlpha(spotWin, spot.a)
	end
	if DoesWindowNameExist(overWin) then
		WindowSetShowing(overWin, true)
		WindowSetAlpha(overWin, 0.98)
	end
	if DoesWindowNameExist(hkBgWin) then
		WindowSetTintColor(hkBgWin, hkCol.r, hkCol.g, hkCol.b)
	end
end

function HotbarSystem.ApplyTheme()
	local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local S = HotbarSystem.DARK_SLOT_STYLE
	-- BUG-134: Keep Hotbar slot border fixed modern dark slate across all 7 themes
	HotbarSystem.TargetTypeTintColors[TT_NONE] = { S.border[1], S.border[2], S.border[3] }
	if DoesWindowNameExist("AssignHotkeyInfoFrame") and T.WindowBorder then
		WindowSetTintColor("AssignHotkeyInfoFrame", T.WindowBorder.r, T.WindowBorder.g, T.WindowBorder.b)
	end
	if DoesWindowNameExist("AssignHotkeyInfoBackground") and T.WindowBG then
		WindowSetTintColor("AssignHotkeyInfoBackground", T.WindowBG.r, T.WindowBG.g, T.WindowBG.b)
		WindowSetAlpha("AssignHotkeyInfoBackground", T.WindowBG.a or 0.95)
	end

	local seen = {}
	if SystemData and SystemData.Hotbar and SystemData.Hotbar.HotbarIds then
		for _, hid in pairs(SystemData.Hotbar.HotbarIds) do
			local numId = tonumber(hid)
			if numId then seen[numId] = true end
		end
	end
	for hid = 1, 30 do
		if DoesWindowNameExist("Hotbar" .. hid) then
			seen[hid] = true
		end
	end

	local numBtns = (Hotbar and Hotbar.NUM_BUTTONS) or 12
	for hid, _ in pairs(seen) do
		local bar = "Hotbar" .. hid
		if DoesWindowNameExist(bar) then
			local w, h = WindowGetDimensions(bar)
			if Hotbar and Hotbar.UpdateHandleTextures then
				Hotbar.UpdateHandleTextures(hid, w or 548, h or 44)
			end
			local customCol = Interface and Interface.LoadColor and Interface.LoadColor(bar .. "HandleColor", nil)
			local gripCol = customCol or { r = 78, g = 96, b = 122 }
			if DoesWindowNameExist(bar .. "HorizHandleGrip") then WindowSetTintColor(bar .. "HorizHandleGrip", gripCol.r, gripCol.g, gripCol.b) end
			if DoesWindowNameExist(bar .. "VertHandleGrip")  then WindowSetTintColor(bar .. "VertHandleGrip",  gripCol.r, gripCol.g, gripCol.b) end
			if DoesWindowNameExist(bar .. "NameH")           then LabelSetTextColor(bar .. "NameH",            gripCol.r, gripCol.g, gripCol.b) end
			if DoesWindowNameExist(bar .. "NameV")           then LabelSetTextColor(bar .. "NameV",            gripCol.r, gripCol.g, gripCol.b) end
			if DoesWindowNameExist(bar .. "NameVrev")        then LabelSetTextColor(bar .. "NameVrev",         gripCol.r, gripCol.g, gripCol.b) end
			if DoesWindowNameExist(bar .. "NameHrev")        then LabelSetTextColor(bar .. "NameHrev",         gripCol.r, gripCol.g, gripCol.b) end
			for slot = 1, numBtns do
				local elem = bar .. "Button" .. slot
				if DoesWindowNameExist(elem) then
					HotbarSystem.ResetSlotBaseVisuals(elem)
					HotbarSystem.UpdateTargetTypeIndicator(elem, hid, slot, 0)
				end
			end
		end
	end
end

function HotbarSystem.SetSlotFilter(element, filterName, enabled, customColor)
	if not element then return end
	if not HotbarSystem.SlotFilters[element] then
		HotbarSystem.SlotFilters[element] = {}
	end
	if enabled then
		HotbarSystem.SlotFilters[element][filterName] = customColor or HotbarSystem.FILTER_DEFINITIONS[filterName] or { priority = 50, r = 255, g = 255, b = 255, alpha = 0.3 }
	else
		HotbarSystem.SlotFilters[element][filterName] = nil
	end
	HotbarSystem.ApplySlotFilters(element)
end

function HotbarSystem.ClearAllSlotFilters(element)
	if not element then return end
	HotbarSystem.SlotFilters[element] = nil
	local filterWin = element .. "FilterTint"
	if DoesWindowNameExist(filterWin) then
		WindowSetShowing(filterWin, false)
	end
	local coolWin = element .. "FilterCooldown"
	if DoesWindowNameExist(coolWin) then
		WindowSetShowing(coolWin, false)
	end
end

-- BUG-343: Unified alert overlay helper ($parentAlert defaults to alpha="0.0" in XML,
-- so tint & alpha MUST always be set explicitly when turning the alert layer ON).
function HotbarSystem.SetSlotAlert(element, showing, r, g, b, alpha)
	if not element then return end
	local alertWin = element .. "Alert"
	if not DoesWindowNameExist(alertWin) then return end
	if showing then
		WindowSetTintColor(alertWin, r or 255, g or 55, b or 55)
		WindowSetAlpha(alertWin, alpha or 0.36)
		WindowSetShowing(alertWin, true)
	else
		WindowSetAlpha(alertWin, 0.0)
		WindowSetShowing(alertWin, false)
	end
end

local function ApplySpellHighlightVisual(iconWindow, active)
	if not iconWindow or not DoesWindowNameExist(iconWindow) then return end
	if string.sub(iconWindow, 1, 6) == "Hotbar" then
		if active then
			HotbarSystem.SetSlotAlert(iconWindow, true, 255, 48, 48, 0.34)
			if DoesWindowNameExist(iconWindow .. "SquareIcon") then
				WindowSetTintColor(iconWindow .. "SquareIcon", 255, 95, 95)
			end
		else
			HotbarSystem.SetSlotAlert(iconWindow, false)
			if DoesWindowNameExist(iconWindow .. "SquareIcon") then
				WindowSetTintColor(iconWindow .. "SquareIcon", 255, 255, 255)
			end
		end
	else
		if DoesWindowNameExist(iconWindow .. "Alert") then
			WindowSetShowing(iconWindow .. "Alert", active == true)
		end
	end
end

function HotbarSystem.ApplySlotFilters(element)
	if not element or not DoesWindowNameExist(element) then return end
	local filterWin = element .. "FilterTint"
	if not DoesWindowNameExist(filterWin) then return end

	local filters = HotbarSystem.SlotFilters[element]
	if not filters or next(filters) == nil then
		WindowSetShowing(filterWin, false)
		return
	end

	local topFilter = nil
	local maxPriority = -1
	for _, f in pairs(filters) do
		local p = f.priority or 1
		if p > maxPriority then
			maxPriority = p
			topFilter = f
		end
	end

	if topFilter and (topFilter.alpha or 0) > 0 then
		WindowSetTintColor(filterWin, topFilter.r or 255, topFilter.g or 255, topFilter.b or 255)
		WindowSetAlpha(filterWin, topFilter.alpha or 0.35)
		WindowSetShowing(filterWin, true)
	else
		WindowSetShowing(filterWin, false)
	end
end

----------------------------------------------------------------
-- Lifecycle: Initialize / Shutdown / Spawn / Destroy
----------------------------------------------------------------
function HotbarSystem.IsInternalTempHotbar(hotbarId)
	local hid = tonumber(hotbarId) or 0
	if hid >= 4900 then
		return true
	end
	-- Detect ghost Hotbar 96 (TYPE_MACRO_REFERENCE = 96) created by earlier reversed HotbarCreateNewAction args
	if hid == 96 then
		local hasAnySlot = false
		if HotbarHasItem then
			for s = 1, 12 do
				local ok, has = pcall(HotbarHasItem, 96, s)
				if ok and has == true then
					hasAnySlot = true
					break
				end
			end
		end
		if not hasAnySlot then
			return true
		end
	end
	return false
end

function HotbarSystem.PurgeInternalTempHotbars()
	local toPurge = { [4999] = true }
	if HotbarSystem.IsInternalTempHotbar(96) and (HotbarSystem.IsHotbarRegistered(96) or (DoesWindowNameExist and DoesWindowNameExist("Hotbar96"))) then
		toPurge[96] = true
	end
	if SystemData and SystemData.Hotbar and type(SystemData.Hotbar.HotbarIds) == "table" then
		for _, rawId in pairs(SystemData.Hotbar.HotbarIds) do
			local hid = tonumber(rawId)
			if hid and HotbarSystem.IsInternalTempHotbar(hid) then
				toPurge[hid] = true
			end
		end
	end

	local stolenKeys = {}
	for hid, _ in pairs(toPurge) do
		local barName = "Hotbar" .. tostring(hid)
		if SystemData and SystemData.Hotbar and SystemData.Hotbar[hid] and SystemData.Hotbar[hid].Bindings then
			for s = 1, 12 do
				local k = SystemData.Hotbar[hid].Bindings[s]
				if k and k ~= L"" then
					stolenKeys[k] = true
					SystemData.Hotbar[hid].Bindings[s] = L""
					if SystemData.Hotbar[hid].BindingDisplayStrings then
						SystemData.Hotbar[hid].BindingDisplayStrings[s] = L""
					end
					if HotbarUpdateBinding then
						pcall(HotbarUpdateBinding, hid, s, L"")
					end
				end
			end
		end
		if HotbarClearItem then
			for s = 0, 12 do pcall(HotbarClearItem, hid, s) end
		end
		if DoesWindowNameExist and DoesWindowNameExist(barName) and DestroyWindow then
			pcall(DestroyWindow, barName)
		end
		if HotbarSystem.IsHotbarRegistered(hid) and HotbarUnregister then
			pcall(HotbarUnregister, hid)
		end
		if Interface and Interface.DeleteSetting then
			local keys = {
				"_IsBlockbar", "SC", "ALP", "CustomText", "NameVrev", "NameHrev",
				"NameH", "NameV", "SizeW", "SizeH", "HandleColor", "LeftToRight",
				"LockWithHandle", "Closed", "Fade", "ReverseText", "_Artemis44", "_ArtemisScale10Fix",
				"_ArtemisPosX", "_ArtemisPosY"
			}
			for _, suffix in ipairs(keys) do
				pcall(Interface.DeleteSetting, barName .. suffix)
			end
		end
		if WindowUtils and WindowUtils.ClearWindowPosition then
			pcall(WindowUtils.ClearWindowPosition, barName)
		end
	end

	-- Re-assert any legitimate user hotbar bindings (e.g. Hotbar 3 Slot 4 key "4") that Hotbar 96 shadowed
	if next(stolenKeys) ~= nil and SystemData and SystemData.Hotbar and type(SystemData.Hotbar.HotbarIds) == "table" and HotbarUpdateBinding then
		for _, rawId in pairs(SystemData.Hotbar.HotbarIds) do
			local hid = tonumber(rawId)
			if hid and not toPurge[hid] and not HotbarSystem.IsInternalTempHotbar(hid) and SystemData.Hotbar[hid] and SystemData.Hotbar[hid].Bindings then
				for s = 1, 12 do
					local k = SystemData.Hotbar[hid].Bindings[s]
					if k and k ~= L"" and stolenKeys[k] then
						pcall(HotbarUpdateBinding, hid, s, k)
						local disp = (SystemData.Hotbar[hid].BindingDisplayStrings and SystemData.Hotbar[hid].BindingDisplayStrings[s]) or k
						local elem = "Hotbar" .. tostring(hid) .. "Button" .. tostring(s)
						if DoesWindowNameExist and DoesWindowNameExist(elem) then
							HotbarSystem.UpdateBinding(elem, disp, k)
						end
					end
				end
			end
		end
	end
end

function HotbarSystem.AreHotbarsHidden()
	if Interface and Interface.LoadBoolean then
		local v = Interface.LoadBoolean("Artemis_HideAllHotbars", nil)
		if v ~= nil then
			return v == true
		end
	end
	if Artemis and Artemis.DataStore and Artemis.DataStore.LoadBoolean then
		return Artemis.DataStore.LoadBoolean("Artemis_HideAllHotbars", false) == true
	end
	return false
end

function HotbarSystem.ApplyAllHotbarsVisibility()
	local hide = HotbarSystem.AreHotbarsHidden()
	local seen = {}
	if SystemData and SystemData.Hotbar and type(SystemData.Hotbar.HotbarIds) == "table" then
		for _, rawId in pairs(SystemData.Hotbar.HotbarIds) do
			local hid = tonumber(rawId)
			if hid and hid > 0 and not HotbarSystem.IsInternalTempHotbar(hid) then
				seen[hid] = true
			end
		end
	end
	for hid = 1, 50 do seen[hid] = true end
	for hid = 1000, 1050 do seen[hid] = true end
	for hid, _ in pairs(seen) do
		local barName = "Hotbar" .. tostring(hid)
		if DoesWindowNameExist and DoesWindowNameExist(barName) then
			WindowSetShowing(barName, not hide)
			if WindowUtils and WindowUtils.openWindows then
				WindowUtils.openWindows[barName] = (not hide) or nil
			end
		end
	end
end

function HotbarSystem.SetAllHotbarsHidden(hidden)
	local flag = (hidden == true)
	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean("Artemis_HideAllHotbars", flag)
	end
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveBoolean then
		Artemis.DataStore.SaveBoolean("Artemis_HideAllHotbars", flag)
	end
	HotbarSystem.ApplyAllHotbarsVisibility()
	if Artemis and Artemis.HotbarManager and Artemis.HotbarManager.RefreshPanelUI then
		pcall(Artemis.HotbarManager.RefreshPanelUI)
	end
end

function HotbarSystem.Initialize()
	if not DoesWindowNameExist("AssignHotkeyInfo") then
		pcall(CreateWindow, "AssignHotkeyInfo", false)
	end
	if DoesWindowNameExist("AssignHotkeyInfoFrame") then
		WindowSetTintColor("AssignHotkeyInfoFrame", 74, 130, 200)
	end
	if DoesWindowNameExist("AssignHotkeyInfoBackground") then
		WindowSetTintColor("AssignHotkeyInfoBackground", 14, 19, 29)
		WindowSetAlpha("AssignHotkeyInfoBackground", 0.95)
	end
	if DoesWindowNameExist("AssignHotkeyInfoText") then
		LabelSetText("AssignHotkeyInfoText", GetStringFromTid(HotbarSystem.TID_ASSIGN_HOTKEY_DESC))
		local x, y = LabelGetTextDimensions("AssignHotkeyInfoText")
		WindowSetDimensions("AssignHotkeyInfo", (x or 200) + 16, (y or 32) + 16)
	end

	if not DoesWindowNameExist("RequestTargetIdInfo") then
		pcall(CreateWindow, "RequestTargetIdInfo", false)
	end
	if DoesWindowNameExist("RequestTargetIdInfoFrame") then
		WindowSetTintColor("RequestTargetIdInfoFrame", 74, 130, 200)
	end
	if DoesWindowNameExist("RequestTargetIdInfoBackground") then
		WindowSetTintColor("RequestTargetIdInfoBackground", 14, 19, 29)
		WindowSetAlpha("RequestTargetIdInfoBackground", 0.95)
	end
	if DoesWindowNameExist("RequestTargetIdInfoText") then
		LabelSetText("RequestTargetIdInfoText", GetStringFromTid(HotbarSystem.TID_REQUEST_TARGET_ID_DESC))
		local x, y = LabelGetTextDimensions("RequestTargetIdInfoText")
		WindowSetDimensions("RequestTargetIdInfo", (x or 200) + 16, (y or 32) + 16)
	end

	-- Register global event handlers BEFORE or right around spawning hotbars
	pcall(RegisterWindowData, WindowData.PlayerStatus.Type, 0)
	if DoesWindowNameExist("AssignHotkeyInfo") then
		WindowRegisterEventHandler("AssignHotkeyInfo", WindowData.PlayerStatus.Event, "HotbarSystem.UpdatePlayerStat")
	end
	if DoesWindowNameExist("RequestTargetIdInfo") then
		WindowRegisterEventHandler("RequestTargetIdInfo", WindowData.PlayerStatus.Event, "HotbarSystem.UpdatePlayerStat")
	end
	WindowRegisterEventHandler("Root", WindowData.PlayerStatus.Event, "HotbarSystem.UpdatePlayerStat")
	WindowRegisterEventHandler("Root", WindowData.ObjectInfo.Event, "HotbarSystem.UpdateItemSlot")
	WindowRegisterEventHandler("Root", SystemData.Events.MACRO_CHANGED, "HotbarSystem.UpdateMacroReferenceSlot")
	WindowRegisterEventHandler("Root", SystemData.Events.HOTBAR_HIGHLIGHT_SPELL_ICON, "HotbarSystem.HighlightSpellIcon")
	WindowRegisterEventHandler("Root", SystemData.Events.HOTBAR_UNHIGHLIGHT_SPELL_ICON, "HotbarSystem.UnhighlightSpellIcon")
	WindowRegisterEventHandler("Root", WindowData.ObjectTypeQuantity.Event, "HotbarSystem.UpdateQuantity")
	WindowRegisterEventHandler("Root", SystemData.Events.UPDATE_ACTION_ITEM, "HotbarSystem.HandleUpdateActionItem")
	WindowRegisterEventHandler("Root", SystemData.Events.L_BUTTON_UP_PROCESSED, "Hotbar.OnResizeEndDrag")

	-- Purge any stale internal temporary hotbars (e.g. 4999) before spawning user hotbars
	HotbarSystem.PurgeInternalTempHotbars()

	-- Pre-normalize legacy off-screen hotbar group positions (e.g. from Cepa 0.80 UI scale)
	HotbarSystem.NormalizeOffscreenHotbarGroupPositions()

	-- BUG-476 / BUG-479 / BUG-489: Hook EquipmentData weapon ability state callbacks & migrate standalone 5769 (WWA) / 5766-5768 (Ninja) slots to native runners
	if HotbarSystem.EnsureWeaponAbilityHooks then
		HotbarSystem.EnsureWeaponAbilityHooks()
	end
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.After then
		Artemis.Scheduler.After(1.5, function()
			if HotbarSystem.ScanAndMigrateWwaSlots then
				pcall(HotbarSystem.ScanAndMigrateWwaSlots)
			end
			if HotbarSystem.ScanAndMigrateNinjaSlots then
				pcall(HotbarSystem.ScanAndMigrateNinjaSlots)
			end
			if HotbarSystem.ScanAndMigrateBandageSlots then
				pcall(HotbarSystem.ScanAndMigrateBandageSlots)
			end
		end)
	end

	-- BUG-291: Snapshot whether Hotbar1 already had a saved position BEFORE SpawnNewHotbar(1) synthesizes a default one
	local hb1Id   = HotbarSystem.STATIC_HOTBAR_ID or 1
	local hb1Name = "Hotbar" .. tostring(hb1Id)
	local hadSavedHb1X = Interface and Interface.LoadNumber and Interface.LoadNumber(hb1Name .. "_ArtemisPosX", nil)
	local _, hadWpHb1X = nil, nil
	if Hotbar and Hotbar.GetSavedWindowPositionEntry then
		_, hadWpHb1X = Hotbar.GetSavedWindowPositionEntry(hb1Name)
	end
	if (hadSavedHb1X == nil or tonumber(hadSavedHb1X) == 0) and (hadWpHb1X == nil or tonumber(hadWpHb1X) == 0) then
		HotbarSystem._CreatedFreshDefaultHotbar = true
	end

	-- Spawn every C++ registered user hotbar (BUG-190: require SystemData.Hotbar[hid] ~= nil & purge orphaned zombie windows)
	if SystemData and SystemData.Hotbar and SystemData.Hotbar.HotbarIds then
		for _, hotbarId in pairs(SystemData.Hotbar.HotbarIds) do
			local hid = tonumber(hotbarId)
			if hid and not HotbarSystem.IsInternalTempHotbar(hid) then
				if SystemData.Hotbar[hid] ~= nil then
					pcall(HotbarSystem.SpawnNewHotbar, hid)
				else
					local ghostWin = "Hotbar" .. tostring(hid)
					if DoesWindowNameExist(ghostWin) then
						pcall(DestroyWindow, ghostWin)
					end
				end
			end
		end
	end

	-- Always guarantee the default Hotbar1 is registered in C++ (respecting user hide/minimize settings)
	HotbarSystem.EnsureDefaultHotbar()
	HotbarSystem.ApplyAllHotbarsVisibility()

	-- BUG-014: Dedicated hidden listener window for skill cooldown confirmation/rollback (avoids Root L_BUTTON_UP_PROCESSED conflict)
	if HotbarSystem.InitializeSkillCooldownListener then
		pcall(HotbarSystem.InitializeSkillCooldownListener)
	end
end

function HotbarSystem.IsHotbarRegistered(hotbarId)
	hotbarId = tonumber(hotbarId)
	if not hotbarId or not SystemData or not SystemData.Hotbar then
		return false
	end
	-- BUG-190: Require live SystemData.Hotbar[hotbarId] table so stale ghost IDs in HotbarIds never masquerade as registered
	return SystemData.Hotbar[hotbarId] ~= nil
end

function HotbarSystem.NormalizeOffscreenHotbarGroupPositions()
	local wp = SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.WindowPositions
	if not wp or not wp.Names or not wp.WindowPosY then return end

	local resX, resY = 1920, 1080
	if Hotbar and Hotbar.GetScreenBounds then
		resX, resY = Hotbar.GetScreenBounds()
	end
	if resY <= 200 then return end

	local baseBarH = (Hotbar and Hotbar.BUTTON_SIZE) or 44
	local maxBottom = 0
	local hotbarEntries = {}

	for i, wName in pairs(wp.Names) do
		if type(wName) == "string" and string.find(wName, "^Hotbar%d+$") then
			local barScale = 1.0
			if Interface and Interface.LoadNumber then
				local sc = tonumber(Interface.LoadNumber(wName .. "SC", nil))
				if sc and sc > 0 then barScale = sc end
			end
			local uvY = Interface and Interface.LoadNumber and tonumber(Interface.LoadNumber(wName .. "_ArtemisPosY", nil)) or nil
			local py = uvY or tonumber(wp.WindowPosY[i])
			if py and py > 0 and py < 3000 then
				local savedH = (Interface and Interface.LoadNumber and tonumber(Interface.LoadNumber(wName .. "SizeH", nil))) or baseBarH
				if not savedH or savedH < baseBarH then savedH = baseBarH end
				local screenTop = py * barScale
				local screenBottom = screenTop + (savedH * barScale)
				table.insert(hotbarEntries, { idx = i, wName = wName, py = py, barScale = barScale, screenTop = screenTop })
				if screenBottom > maxBottom then
					maxBottom = screenBottom
				end
			end
		end
	end

	-- Only shift if a character's bottom hotbars genuinely overflow the actual screen height in screen pixels!
	if maxBottom > (resY + 2) and #hotbarEntries > 0 then
		local targetMaxBottom = resY
		local shiftScreenY = maxBottom - targetMaxBottom
		if shiftScreenY > 0 then
			local clusterThresholdY = math.floor(resY * 0.50)
			for _, ent in ipairs(hotbarEntries) do
				if ent.screenTop >= clusterThresholdY then
					local newScreenTop = math.max(60, ent.screenTop - shiftScreenY)
					local newOffsetY = math.floor((newScreenTop / ent.barScale) + 0.5)
					wp.WindowPosY[ent.idx] = newOffsetY
					if ent.wName and Interface and Interface.SaveNumber then
						Interface.SaveNumber(ent.wName .. "_ArtemisPosY", newOffsetY)
					end
				end
			end
		end
	end
end

-- BUG-288 / BUG-331 / BUG-337: 2-Bar Starter Actions (14 actions across Bar 1 slots 1-7 & Bar 2 slots 6-12, plus Bar 1 slot 8 mount macro)
HotbarSystem.DEFAULT_STARTER_ACTIONS = {
	-- Bar 1 (F1..F7 populated + F8 mount macro, F9..F12 free user slots)
	{ bar = 1, slot = 1,  actTypeKey = "TYPE_OPEN_DOOR",           fallbackType = 24, actId = 0,    iconId = 641    }, -- ドアを開ける
	{ bar = 1, slot = 2,  actTypeKey = "TYPE_TOGGLE_WAR_MODE",     fallbackType = 10, actId = 0,    iconId = 635    }, -- 戦闘モード切替
	{ bar = 1, slot = 3,  actTypeKey = "TYPE_TOGGLE_ALWAYS_RUN",   fallbackType = 99, actId = 0,    iconId = 890075 }, -- 走る・歩く切替
	{ bar = 1, slot = 4,  actTypeKey = "TYPE_SPEECH_USER_COMMAND", fallbackType = 61, actId = 5704, iconId = 890005, speech = "script Artemis.AFK.Toggle()" }, -- AFK モード
	{ bar = 1, slot = 5,  actTypeKey = "TYPE_SPEECH_USER_COMMAND", fallbackType = 61, actId = 5209, iconId = 890002, speech = 'script Actions.AttackAll("0001111000110000000011100", 20)' }, -- 複数ターゲット一括攻撃 (Filter)
	{ bar = 1, slot = 6,  actTypeKey = "TYPE_SPEECH_USER_COMMAND", fallbackType = 61, actId = 5211, iconId = 890045, speech = 'script Actions.AllKillNearTarget("0001111000110000000011100")' }, -- All Kill＋近い敵タゲ (Filter)
	{ bar = 1, slot = 7,  actTypeKey = "TYPE_SPEECH_USER_COMMAND", fallbackType = 61, actId = 5202, iconId = 865008, speech = 'script Actions.NearTarget("0001111000110000000011100")' }, -- 近い対象をターゲット (Filter)
	-- Bar 2 (slots 1-5 free user slots, slots 6-12 utility tools)
	{ bar = 2, slot = 6,  actTypeKey = "TYPE_SPEECH_USER_COMMAND", fallbackType = 61, actId = 5003, iconId = 860003, speech = "script Actions.ToggleQuestWindow()" }, -- クエストログ開閉
	{ bar = 2, slot = 7,  actTypeKey = "TYPE_SPEECH_USER_COMMAND", fallbackType = 61, actId = 5001, iconId = 860001, speech = "script Actions.ToggleMapWindow()" }, -- マップ開閉
	{ bar = 2, slot = 8,  actTypeKey = "TYPE_SPEECH_USER_COMMAND", fallbackType = 61, actId = 5745, iconId = 875119, speech = "script Actions.GetTypeID()" }, -- 対象の Type ID を調べる
	{ bar = 2, slot = 9,  actTypeKey = "TYPE_SPEECH_USER_COMMAND", fallbackType = 61, actId = 5746, iconId = 875120, speech = "script Actions.GetHueID()" }, -- 対象の Hue を調べる
	{ bar = 2, slot = 10, actTypeKey = "TYPE_SPEECH_USER_COMMAND", fallbackType = 61, actId = 5004, iconId = 860004, speech = "script Actions.ToggleVirtuesWindow()" }, -- 徳ウィンドウ開閉
	{ bar = 2, slot = 11, actTypeKey = "TYPE_SPEECH_USER_COMMAND", fallbackType = 61, actId = 5755, iconId = 890081, speech = "script Artemis.VendorSearch.Toggle()" }, -- スマート・ベンダー検索
	{ bar = 2, slot = 12, actTypeKey = "TYPE_SPEECH_USER_COMMAND", fallbackType = 61, actId = 5750, iconId = 890070, speech = "script TreasureHuntNavi.ToggleWindow()" }, -- トレハンナビ開閉
}

function HotbarSystem.PopulateInitialHotbarActions(hotbarId, forceOverwrite, hotbar2Id, assignDefaultKeys)
	local bar1Id = tonumber(hotbarId) or (HotbarSystem.STATIC_HOTBAR_ID or 1)
	local bar2Id = tonumber(hotbar2Id)
	if assignDefaultKeys == nil then
		assignDefaultKeys = true
	end
	if not HotbarCreateNewAction then return false end

	local UA = (SystemData and SystemData.UserAction) or {}
	local maxSlots = (Hotbar and tonumber(Hotbar.NUM_BUTTONS)) or 12
	local placedAny = false

	-- Scan existing actType:actId pairs per target bar so TYPE_SPEECH_USER_COMMAND actions do not collide
	local existingKeys = {}
	local function scanBarExisting(targetBarId)
		if not targetBarId or existingKeys[targetBarId] then return end
		existingKeys[targetBarId] = {}
		if not forceOverwrite and HotbarHasItem and UserActionGetType then
			for s = 1, maxSlots do
				local okH, hasIt = pcall(HotbarHasItem, targetBarId, s)
				if okH and hasIt == true then
					local okT, tVal = pcall(UserActionGetType, targetBarId, s, 0)
					local tNum = (okT and tonumber(tVal)) or 0
					if tNum > 0 then
						local aNum = 0
						if UserActionGetId then
							local okId, rawId = pcall(UserActionGetId, targetBarId, s, 0)
							if okId then
								aNum = tonumber(rawId) or 0
							end
						end
						existingKeys[targetBarId][tostring(tNum) .. ":" .. tostring(aNum)] = true
					end
				end
			end
		end
	end
	scanBarExisting(bar1Id)
	if bar2Id and bar2Id ~= bar1Id then
		scanBarExisting(bar2Id)
	end

	for _, def in ipairs(HotbarSystem.DEFAULT_STARTER_ACTIONS) do
		local barNum = tonumber(def.bar) or 1
		local targetBarId = (barNum == 2) and bar2Id or bar1Id
		local targetSlot = tonumber(def.slot)
		if targetBarId and targetSlot and targetSlot >= 1 and targetSlot <= maxSlots and DoesWindowNameExist("Hotbar" .. tostring(targetBarId)) then
			local actType = tonumber(UA[def.actTypeKey]) or def.fallbackType
			local actId   = tonumber(def.actId) or 0
			local iconId  = tonumber(def.iconId) or 0
			local dupKey  = tostring(actType) .. ":" .. tostring(actId)
			local alreadyExists = (existingKeys[targetBarId] and existingKeys[targetBarId][dupKey] == true)
			local isOccupied = false
			if not forceOverwrite and HotbarHasItem then
				local okH, hasIt = pcall(HotbarHasItem, targetBarId, targetSlot)
				isOccupied = (okH and hasIt == true)
			end
			if forceOverwrite or (not alreadyExists and not isOccupied) then
				pcall(HotbarCreateNewAction, actType, actId, iconId, targetBarId, targetSlot)
				if def.speech and def.speech ~= "" and UserActionSpeechSetText then
					local spW = (Artemis and Artemis.W and Artemis.W(def.speech)) or StringToWString(def.speech)
					pcall(UserActionSpeechSetText, targetBarId, targetSlot, 0, spW)
				end
				if UserActionSetIconId and iconId > 0 then
					pcall(UserActionSetIconId, targetBarId, targetSlot, 0, iconId)
				end
				if Hotbar and Hotbar.SetHotbarItem then
					pcall(Hotbar.SetHotbarItem, targetBarId, targetSlot)
				end
				if existingKeys[targetBarId] then
					existingKeys[targetBarId][dupKey] = true
				end
				placedAny = true
			end
		end
	end

	-- BUG-331: Create starter Mount Toggle IF macro ("騎乗 / 下馬") on character & place on Hotbar 1 Slot 8 (F8)
	local MS = Artemis and Artemis.MacroStudio
	local mountSlot = 8
	if MS and MS.EnsureStarterMountMacroOnCharacter
		and bar1Id and mountSlot <= maxSlots
		and DoesWindowNameExist("Hotbar" .. tostring(bar1Id)) then
		local okM, macroId, macroIconId = pcall(MS.EnsureStarterMountMacroOnCharacter)
		macroId = (okM and tonumber(macroId)) or 0
		macroIconId = (okM and tonumber(macroIconId)) or (MS.MOUNT_TOGGLE_MACRO_ICON_ID or 3003)
		local macroRefType = tonumber(UA.TYPE_MACRO_REFERENCE) or 96
		if macroId > 0 and macroRefType > 0 then
			local dupKey = tostring(macroRefType) .. ":" .. tostring(macroId)
			local alreadyExists = (existingKeys[bar1Id] and existingKeys[bar1Id][dupKey] == true)
			local isOccupied = false
			if not forceOverwrite and HotbarHasItem then
				local okH, hasIt = pcall(HotbarHasItem, bar1Id, mountSlot)
				isOccupied = (okH and hasIt == true)
			end
			if forceOverwrite or (not alreadyExists and not isOccupied) then
				pcall(HotbarCreateNewAction, macroRefType, macroId, macroIconId, bar1Id, mountSlot)
				if UserActionSetIconId and macroIconId > 0 then
					pcall(UserActionSetIconId, bar1Id, mountSlot, 0, macroIconId)
				end
				if Hotbar and Hotbar.SetHotbarItem then
					pcall(Hotbar.SetHotbarItem, bar1Id, mountSlot)
				end
				if existingKeys[bar1Id] then
					existingKeys[bar1Id][dupKey] = true
				end
				placedAny = true
			end
		end
	end

	-- Assign default F1..F12 bindings on Bar 1 slots when currently unbound
	if assignDefaultKeys and SystemData and SystemData.Hotbar and SystemData.Hotbar[bar1Id] then
		local hbData = SystemData.Hotbar[bar1Id]
		local bindTypeHotbar = SystemData.BindType and SystemData.BindType.BINDTYPE_HOTBAR
		local boundAnyKey = false
		for s = 1, math.min(12, maxSlots) do
			local curKeyW = (type(hbData.Bindings) == "table" and hbData.Bindings[s]) or L""
			local curKeyStr = (curKeyW ~= nil and WStringToString) and WStringToString(curKeyW) or ""
			if forceOverwrite or curKeyStr == "" then
				local fKeyW = StringToWString("F" .. tostring(s))
				if HotbarSystem.BindKey and bindTypeHotbar ~= nil then
					pcall(HotbarSystem.BindKey, bar1Id, s, bindTypeHotbar, fKeyW, fKeyW)
				else
					if type(hbData.Bindings) == "table" then
						hbData.Bindings[s] = fKeyW
					end
					if type(hbData.BindingDisplayStrings) == "table" then
						hbData.BindingDisplayStrings[s] = fKeyW
					end
					if HotbarUpdateBinding then
						pcall(HotbarUpdateBinding, bar1Id, s, fKeyW)
					end
					if HotbarSystem.UpdateBinding then
						pcall(HotbarSystem.UpdateBinding, "Hotbar" .. tostring(bar1Id) .. "Button" .. tostring(s), fKeyW, fKeyW)
					end
				end
				boundAnyKey = true
			end
		end
		if boundAnyKey and BroadcastEvent and SystemData.Events and SystemData.Events.KEYBINDINGS_UPDATED then
			pcall(BroadcastEvent, SystemData.Events.KEYBINDINGS_UPDATED)
		end
	end

	if placedAny and HotbarSystem.UpdateSpecialActions then
		pcall(HotbarSystem.UpdateSpecialActions)
	end
	return placedAny
end

function HotbarSystem.EnsureInitialHotbarActions(hadExistingHotbarPos)
	local defaultId = HotbarSystem.STATIC_HOTBAR_ID or 1
	if Interface and Interface.LoadBoolean and Interface.LoadBoolean("Artemis_InitDefaultHotbarIcons_V1", false) == true then
		return false
	end

	-- BUG-288 / BUG-327: Always defer starter icon decision to LayoutTemplates.EnsureInitialCharacterProfile()
	-- until initial profile check has run this boot (prevents pre-polluting Artemis_InitDefaultHotbarIcons_V1
	-- on existing non-Artemis characters migrating from Default/Pinco/Onion/Cepa UI).
	if Artemis and Artemis.LayoutTemplates and Artemis.LayoutTemplates.EnsureInitialCharacterProfile
		and not Artemis.LayoutTemplates._InitialProfileCheckedThisBoot
		and not (Artemis.DataStore and Artemis.DataStore.LoadBoolean and Artemis.DataStore.LoadBoolean("Artemis_InitLoginProfile_V1", false) == true) then
		return false
	end

	-- Protect existing character profiles: if the character already has multiple hotbars or user macros, never overwrite Hotbar1!
	-- [BUG-403] Exclude internal auto-generated runner macros (e.g. StandbyGate_Auto) so Pro new chars still get starter bars.
	local barCount = (SystemData and SystemData.Hotbar and SystemData.Hotbar.HotbarIds and #SystemData.Hotbar.HotbarIds) or 0
	local numMacros = 0
	if Artemis and Artemis.LayoutTemplates and Artemis.LayoutTemplates.CountUserMacros then
		numMacros = Artemis.LayoutTemplates.CountUserMacros()
	elseif MacroSystemGetNumMacros then
		numMacros = tonumber(MacroSystemGetNumMacros()) or 0
	end
	if hadExistingHotbarPos or barCount > 1 or numMacros > 0 then
		if Interface and Interface.SaveBoolean then
			Interface.SaveBoolean("Artemis_InitDefaultHotbarIcons_V1", true)
		end
		return false
	end

	local maxSlots = (Hotbar and tonumber(Hotbar.NUM_BUTTONS)) or 12
	local occupiedCount = 0
	if HotbarHasItem then
		for s = 1, maxSlots do
			local okH, hasIt = pcall(HotbarHasItem, defaultId, s)
			if okH and hasIt == true then
				occupiedCount = occupiedCount + 1
			end
		end
	end

	if Interface and Interface.SaveBoolean then
		Interface.SaveBoolean("Artemis_InitDefaultHotbarIcons_V1", true)
	end

	-- Only populate when Hotbar1 is completely empty on a brand-new character profile
	if occupiedCount == 0 then
		return HotbarSystem.PopulateInitialHotbarActions(defaultId, false)
	end
	return false
end

function HotbarSystem.EnsureDefaultHotbar()
	local defaultId = HotbarSystem.STATIC_HOTBAR_ID or 1
	local barName = "Hotbar" .. tostring(defaultId)
	local hadExistingHotbarPos = false
	local ignoreFreshHb1 = (HotbarSystem._CreatedFreshDefaultHotbar == true)
		or (Hotbar and Hotbar._SynthesizedDefaultPosHotbar1ThisBoot == true)
		or (Hotbar and Hotbar._MigratedLegacyPosThisBoot and Hotbar._MigratedLegacyPosThisBoot[barName] == true)
	local ignoreFreshPd  = (PaperdollWindow and PaperdollWindow._CreatedDefaultPosThisBoot == true)
	if Interface and Interface.LoadNumber then
		local prevX = Interface.LoadNumber(barName .. "_ArtemisPosX", nil)
		local prevPhx = Interface.LoadNumber("ArtemisPosV3_ArtemisPlayerHUD_X", nil)
		local prevPdx = Interface.LoadNumber("Artemis_PaperdollPosX", nil)
		local prevBgw = Interface.LoadNumber("Artemis_BackpackGridWidth", nil)
		if ((not ignoreFreshHb1) and prevX ~= nil and tonumber(prevX) > 0)
			or prevPhx ~= nil
			or ((not ignoreFreshPd) and prevPdx ~= nil)
			or prevBgw ~= nil then
			hadExistingHotbarPos = true
		end
	end
	if not hadExistingHotbarPos and Artemis and Artemis.LayoutTemplates and Artemis.LayoutTemplates.IsExistingCharacterProfile and Artemis.LayoutTemplates.IsExistingCharacterProfile() then
		hadExistingHotbarPos = true
	end
	HotbarSystem._CreatedFreshDefaultHotbar = (not hadExistingHotbarPos)

	-- 1. Ensure Hotbar1 is registered in C++ SystemData.Hotbar
	local wasRegistered = HotbarSystem.IsHotbarRegistered(defaultId)
	if not wasRegistered then
		pcall(HotbarRegisterNew, defaultId)
		if SystemData and SystemData.Hotbar and SystemData.Hotbar[defaultId] then
			SystemData.Hotbar[defaultId].Locked = false
		end
	end

	-- 2. Ensure Hotbar1 window exists (Default: 12 horizontal slots)
	if not DoesWindowNameExist(barName) then
		pcall(HotbarSystem.SpawnNewHotbar, defaultId, (not wasRegistered) and Hotbar.NUM_BUTTONS or nil)
	elseif Hotbar and Hotbar.SaveHotbarPosition then
		WindowRegisterEventHandler(barName, WindowData.PlayerStatus.Event, "HotbarSystem.UpdatePlayerStat")
	end
	if DoesWindowNameExist(barName) then
		WindowRegisterEventHandler(barName, WindowData.PlayerStatus.Event, "HotbarSystem.UpdatePlayerStat")
	end
	if not DoesWindowNameExist(barName) then
		return
	end

	-- 3. Respect user's saved visibility, collapsed (Closed), and auto-fade settings on login
	local hideAll = HotbarSystem.AreHotbarsHidden()
	WindowSetShowing(barName, not hideAll)
	if WindowUtils and WindowUtils.openWindows then
		WindowUtils.openWindows[barName] = (not hideAll) or nil
	end

	local needReload = false
	if not wasRegistered and not hadExistingHotbarPos and Interface and Interface.SaveBoolean then
		Interface.SaveBoolean(barName .. "Closed", false)
		Interface.SaveBoolean(barName .. "Fade", false)
	end

	-- 4. Guarantee valid dimensions (1x12 horizontal = 548x44px when unconfigured or newly created)
	local locked = (SystemData and SystemData.Hotbar and SystemData.Hotbar[defaultId] and SystemData.Hotbar[defaultId].Locked) == true
	local lockWithHandle = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(barName .. "LockWithHandle", false)) == true
	local hOff = (locked and not lockWithHandle) and 0 or Hotbar.HANDLE_OFFSET
	local defaultW = (Hotbar.NUM_BUTTONS * Hotbar.BUTTON_SIZE) + hOff
	local defaultH = Hotbar.BUTTON_SIZE

	local savedW = Interface and Interface.LoadNumber and Interface.LoadNumber(barName .. "SizeW", nil)
	local savedH = Interface and Interface.LoadNumber and Interface.LoadNumber(barName .. "SizeH", nil)
	if not wasRegistered or not savedW or not savedH or tonumber(savedW) < Hotbar.BUTTON_SIZE or tonumber(savedH) < Hotbar.BUTTON_SIZE then
		if Interface and Interface.SaveNumber then
			Interface.SaveNumber(barName .. "SizeW", defaultW)
			Interface.SaveNumber(barName .. "SizeH", defaultH)
		end
		WindowSetDimensions(barName, defaultW, defaultH)
		needReload = true
	end

	if needReload and Hotbar and Hotbar.ReloadHotbar then
		pcall(Hotbar.ReloadHotbar, defaultId)
	end
	if Hotbar and Hotbar.ShowBar then
		pcall(Hotbar.ShowBar, barName)
	end

	-- 5. Populate starter actions on initial character login if Hotbar1 is empty
	HotbarSystem.EnsureInitialHotbarActions(hadExistingHotbarPos)

	-- 6. Verify Hotbar1 is within current screen bounds (or at bottom-left default)
	if Hotbar and Hotbar.ResolveAndApplyPosition then
		local curW, curH = WindowGetDimensions(barName)
		Hotbar.ResolveAndApplyPosition(defaultId, curW or defaultW, curH or defaultH, false)
	end
end

function HotbarSystem.ResetAllHotbarsToClean()
	-- Collect all current hotbar IDs first (avoid mutating table while iterating)
	local ids = {}
	if SystemData and SystemData.Hotbar and SystemData.Hotbar.HotbarIds then
		for _, id in pairs(SystemData.Hotbar.HotbarIds) do
			local numId = tonumber(id)
			if numId then
				table.insert(ids, numId)
			end
		end
	end
	for i = 2, 30 do
		if DoesWindowNameExist("Hotbar" .. i) then
			local found = false
			for _, v in ipairs(ids) do
				if v == i then found = true; break end
			end
			if not found then
				table.insert(ids, i)
			end
		end
	end

	-- 1. Destroy all dynamic hotbars (Hotbar2 .. HotbarN)
	for _, hid in ipairs(ids) do
		if hid ~= HotbarSystem.STATIC_HOTBAR_ID then
			pcall(HotbarSystem.DestroyHotbar, hid)
		end
	end

	-- 2. Ensure Hotbar1 exists and wipe all 12 slots & bindings cleanly
	local h1 = HotbarSystem.STATIC_HOTBAR_ID
	local bar1 = "Hotbar" .. tostring(h1)
	if not HotbarSystem.IsHotbarRegistered(h1) then
		pcall(HotbarRegisterNew, h1)
	end
	if not DoesWindowNameExist(bar1) then
		pcall(HotbarSystem.SpawnNewHotbar, h1, 12)
	end

	for slot = 1, 12 do
		local element = bar1 .. "Button" .. slot
		pcall(HotbarSystem.ClearActionIcon, element, h1, slot, 0, true)
		pcall(HotbarClearItem, h1, slot)
		pcall(HotbarSystem.UnbindKey, h1, slot, SystemData.BindType.BINDTYPE_HOTBAR)
		if Interface and Interface.DeleteSetting then
			Interface.DeleteSetting(element .. "Custom")
			Interface.DeleteSetting(element .. "EnableAlert")
		end
	end

	-- 3. Reset Hotbar1 to a clean 12-slot horizontal bar at bottom-left
	if SystemData and SystemData.Hotbar and SystemData.Hotbar[h1] then
		SystemData.Hotbar[h1].Locked = false
	end
	local cleanW = (12 * Hotbar.BUTTON_SIZE) + Hotbar.HANDLE_OFFSET
	local cleanH = Hotbar.BUTTON_SIZE
	if Interface and Interface.SaveBoolean and Interface.SaveNumber then
		Interface.SaveBoolean(bar1 .. "Closed", false)
		Interface.SaveBoolean(bar1 .. "Fade", false)
		Interface.SaveBoolean(bar1 .. "LockWithHandle", false)
		Interface.SaveBoolean(bar1 .. "LeftToRight", false)
		Interface.SaveNumber(bar1 .. "SC", 1.0)
		Interface.SaveNumber(bar1 .. "SizeW", cleanW)
		Interface.SaveNumber(bar1 .. "SizeH", cleanH)
		WindowSetScale(bar1, 1.0)
		WindowSetDimensions(bar1, cleanW, cleanH)
	end
	local defX, defY = 40, 860
	if Hotbar and Hotbar.GetDefaultHotbarPosition then
		defX, defY = Hotbar.GetDefaultHotbarPosition(h1, cleanW, cleanH)
	end
	WindowClearAnchors(bar1)
	WindowSetOffsetFromParent(bar1, defX, defY)
	if Hotbar and Hotbar.SaveHotbarPosition then
		Hotbar.SaveHotbarPosition(bar1, false, defX, defY)
	end
	if Hotbar and Hotbar.ReloadHotbar then
		pcall(Hotbar.ReloadHotbar, h1)
	end
	HotbarSystem.PopulateInitialHotbarActions(h1, true)
end

function HotbarSystem.Shutdown()
	pcall(UnregisterWindowData, WindowData.PlayerStatus.Type, 0)
	if HotbarSystem.ShutdownSkillCooldownListener then
		pcall(HotbarSystem.ShutdownSkillCooldownListener)
	end
end

function HotbarSystem.GetNextHotbarId()
	local newHotbarId = 2
	while newHotbarId ~= HotbarSystem.MAX_HOTBAR_ID do
		local found = false
		if SystemData and SystemData.Hotbar and SystemData.Hotbar.HotbarIds then
			for _, hotbarId in pairs(SystemData.Hotbar.HotbarIds) do
				if hotbarId == newHotbarId then
					found = true
					break
				end
			end
		end
		if not found then
			break
		end
		newHotbarId = newHotbarId + 1
	end
	return newHotbarId
end

function HotbarSystem.SpawnNewHotbar(hotbarId, slots)
	if hotbarId ~= nil and HotbarSystem.IsInternalTempHotbar(hotbarId) then
		HotbarSystem.PurgeInternalTempHotbars()
		return nil
	end
	local setPosition = false
	if hotbarId == nil then
		hotbarId = HotbarSystem.GetNextHotbarId()
		HotbarRegisterNew(hotbarId)
		setPosition = true
		if SystemData and SystemData.Hotbar and SystemData.Hotbar[hotbarId] then
			SystemData.Hotbar[hotbarId].Locked = false
		end
	elseif not HotbarSystem.IsHotbarRegistered(hotbarId) then
		HotbarRegisterNew(hotbarId)
		setPosition = true
		if SystemData and SystemData.Hotbar and SystemData.Hotbar[hotbarId] then
			SystemData.Hotbar[hotbarId].Locked = false
		end
	end

	local windowName = "Hotbar" .. tostring(hotbarId)
	SystemData.DynamicWindowId = hotbarId
	if not DoesWindowNameExist(windowName) then
		CreateWindowFromTemplate(windowName, "Hotbar", "Root")
	end
	if not DoesWindowNameExist(windowName) then
		return nil
	end
	WindowSetShowing(windowName, not HotbarSystem.AreHotbarsHidden())

	if setPosition then
		if Interface and Interface.LoadBoolean and Interface.LoadBoolean(windowName .. "_IsBlockbar", false) then
			WindowSetDimensions(windowName, Hotbar.BUTTON_SIZE, Hotbar.BUTTON_SIZE)
			Hotbar.OnResizeEnd(windowName)
			Hotbar.SetLocked(hotbarId, true)
		else
			local posX, posY = 40, 860
			if Hotbar and Hotbar.GetDefaultHotbarPosition then
				local w, h = WindowGetDimensions(windowName)
				posX, posY = Hotbar.GetDefaultHotbarPosition(hotbarId, w, h)
			elseif hotbarId ~= HotbarSystem.STATIC_HOTBAR_ID then
				local step = (hotbarId - 2) % 10
				posX = 80 + (step * 16)
				posY = 120 + (step * 50)
			end
			WindowClearAnchors(windowName)
			WindowSetOffsetFromParent(windowName, posX, posY)
			if Hotbar and Hotbar.SaveHotbarPosition then
				Hotbar.SaveHotbarPosition(windowName, false, posX, posY)
			end
		end
	end

	if slots and tonumber(slots) then
		local numSlots = math.max(1, math.min(Hotbar.NUM_BUTTONS, tonumber(slots)))
		local locked = (SystemData and SystemData.Hotbar and SystemData.Hotbar[hotbarId] and SystemData.Hotbar[hotbarId].Locked) == true
		local hOff = locked and 0 or Hotbar.HANDLE_OFFSET
		local w = (numSlots * Hotbar.BUTTON_SIZE) + hOff
		local h = Hotbar.BUTTON_SIZE
		WindowSetDimensions(windowName, w, h)
		if Interface and Interface.SaveNumber then
			Interface.SaveNumber(windowName .. "SizeW", w)
			Interface.SaveNumber(windowName .. "SizeH", h)
		end
		Hotbar.OnResizeEnd(windowName)
	end

	return hotbarId
end

function HotbarSystem.DestroyHotbar(hotbarId)
	hotbarId = tonumber(hotbarId)
	if not hotbarId then return end

	-- Protect default Hotbar1 from being destroyed; only clear its slots if requested
	if hotbarId == HotbarSystem.STATIC_HOTBAR_ID then
		local bar1 = "Hotbar" .. tostring(hotbarId)
		for slot = 1, 12 do
			local element = bar1 .. "Button" .. slot
			pcall(HotbarSystem.ClearActionIcon, element, hotbarId, slot, 0, true)
			pcall(HotbarClearItem, hotbarId, slot)
		end
		HotbarSystem.EnsureDefaultHotbar()
		return
	end

	local barName = "Hotbar" .. tostring(hotbarId)
	-- BUG-574 (ML-14 / ML-05): Prevent Hotbar.Shutdown() from resurrecting _ArtemisPosX/Y & LastKnownPos during DestroyWindow
	if Hotbar then
		Hotbar._DestroyingBar = Hotbar._DestroyingBar or {}
		Hotbar._DestroyingBar[barName] = true
		if Hotbar._ShrunkenById then
			Hotbar._ShrunkenById[hotbarId] = nil
		end
	end
	for i = 1, 12 do
		local element = barName .. "Button" .. i
		pcall(HotbarSystem.ClearActionIcon, element, hotbarId, i, 0, true)
		if HotbarSystem.ClearSlotItemMeta then
			pcall(HotbarSystem.ClearSlotItemMeta, element)
		end
		if HotbarSystem._SlotOccupiedState then HotbarSystem._SlotOccupiedState[element] = nil end
		if HotbarSystem.SlotFilters then HotbarSystem.SlotFilters[element] = nil end
		if HotbarSystem._CooldownVisualState then HotbarSystem._CooldownVisualState[element] = nil end
		if HotbarSystem._LastStatVal then HotbarSystem._LastStatVal[element] = nil end
		if HotbarSystem._SpecialState then HotbarSystem._SpecialState[element] = nil end
		if HotbarSystem._SpellSlotState then HotbarSystem._SpellSlotState[element] = nil end
		if HotbarSystem._SlotCoordCache then HotbarSystem._SlotCoordCache[element] = nil end
		if HotbarSystem.DirtyObjectSlots then HotbarSystem.DirtyObjectSlots[element] = nil end
		if Artemis and Artemis.AutoTarget and Artemis.AutoTarget.InvalidateRangeSyncCache then
			Artemis.AutoTarget.InvalidateRangeSyncCache(hotbarId, i)
		end
		HotbarSystem.UnbindKey(hotbarId, i, SystemData.BindType.BINDTYPE_HOTBAR)
		if Interface and Interface.DeleteSetting then
			Interface.DeleteSetting(element .. "Custom")
		end
	end
	if Artemis and Artemis.UI then
		if Artemis.UI.CleanupWindowRecords then
			pcall(Artemis.UI.CleanupWindowRecords, barName)
		elseif Artemis.UI.InvalidateLabelColorCache then
			pcall(Artemis.UI.InvalidateLabelColorCache, barName)
		end
	end
	if Interface and Interface.DeleteSetting then
		local keys = {
			"_IsBlockbar", "SC", "ALP", "CustomText", "NameVrev", "NameHrev",
			"NameH", "NameV", "SizeW", "SizeH", "HandleColor", "LeftToRight",
			"LockWithHandle", "Closed", "Fade", "ReverseText", "_Artemis44", "_ArtemisScale10Fix",
			"_ArtemisPosX", "_ArtemisPosY"
		}
		for _, suffix in ipairs(keys) do
			Interface.DeleteSetting(barName .. suffix)
		end
	end
	if Hotbar and Hotbar.Handled then
		Hotbar.Handled[hotbarId] = nil
	end
	if Hotbar and Hotbar.LastKnownPos then
		Hotbar.LastKnownPos[barName] = nil
	end
	if DoesWindowNameExist(barName) then
		DestroyWindow(barName)
	end
	if Hotbar and Hotbar._DestroyingBar then
		Hotbar._DestroyingBar[barName] = nil
	end
	pcall(HotbarUnregister, hotbarId)
	-- BUG-190: Purge Lua-side SystemData.Hotbar[hotbarId] and HotbarIds array so deleted bars can never respawn as ghosts
	if SystemData and SystemData.Hotbar then
		SystemData.Hotbar[hotbarId] = nil
		if type(SystemData.Hotbar.HotbarIds) == "table" then
			for i = #SystemData.Hotbar.HotbarIds, 1, -1 do
				if tonumber(SystemData.Hotbar.HotbarIds[i]) == hotbarId then
					table.remove(SystemData.Hotbar.HotbarIds, i)
				end
			end
			for k, v in pairs(SystemData.Hotbar.HotbarIds) do
				if tonumber(v) == hotbarId then
					SystemData.Hotbar.HotbarIds[k] = nil
				end
			end
		end
	end
	if WindowUtils and WindowUtils.ClearWindowPosition then
		WindowUtils.ClearWindowPosition(barName)
	end
end

function HotbarSystem.DestroyHotbarGroup(windowName)
	if not Hotbar or not Hotbar.FindHotbarGroup then return end
	local grp = Hotbar.FindHotbarGroup(windowName)
	if grp then
		for hbar, _ in pairs(grp) do
			HotbarSystem.DestroyHotbar(WindowGetId(hbar))
		end
	end
end

----------------------------------------------------------------
-- Helper Functions for Item / Container / Icon Resolution
----------------------------------------------------------------
function HotbarSystem.GetContainerItemCount(contId)
	if not contId or contId == 0 then return nil, nil end
	if ContainerWindow and ContainerWindow.GetSubContainerItemCount then
		local cCnt, cText = ContainerWindow.GetSubContainerItemCount(contId)
		if cCnt ~= nil then
			return cCnt, cText
		end
	end
	if WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[contId] and WindowData.ContainerWindow[contId].numItems ~= nil then
		return tonumber(WindowData.ContainerWindow[contId].numItems), nil
	end
	return nil, nil
end

HotbarSystem.SlotPreferredObjectId  = HotbarSystem.SlotPreferredObjectId or {}
HotbarSystem.SlotItemMeta           = HotbarSystem.SlotItemMeta or {}
HotbarSystem.PendingChargeRefreshes = HotbarSystem.PendingChargeRefreshes or {}

function HotbarSystem.SetSlotPreferredObjectId(element, objectId)
	if not element or element == "" then return end
	local oid = tonumber(objectId) or 0
	HotbarSystem.SlotPreferredObjectId[element] = (oid > 0) and oid or nil
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
		Artemis.DataStore.SaveNumber("Artemis_HBSlotObj_" .. tostring(element), oid)
	end
end

function HotbarSystem.GetSlotPreferredObjectId(element)
	if not element or element == "" then return 0 end
	local cached = HotbarSystem.SlotPreferredObjectId[element]
	if cached ~= nil then
		return cached
	end
	local saved = 0
	if Artemis and Artemis.DataStore and Artemis.DataStore.LoadNumber then
		saved = tonumber(Artemis.DataStore.LoadNumber("Artemis_HBSlotObj_" .. tostring(element), 0)) or 0
	end
	HotbarSystem.SlotPreferredObjectId[element] = saved
	return saved
end

HotbarSystem.DirtyObjectSlots  = HotbarSystem.DirtyObjectSlots  or {}
HotbarSystem._ChargedSlotTypes = HotbarSystem._ChargedSlotTypes or {}

local function NormalizeBaseNameW(nameW)
	if not nameW or nameW == L"" then return nil end
	local clean = (WindowUtils and WindowUtils.translateMarkup and WindowUtils.translateMarkup(nameW)) or nameW
	if not clean or clean == L"" then return nil end
	if wstring and wstring.lower then
		clean = wstring.lower(clean)
	end
	return clean
end

local function ApplySlotQuantityVisual(element, qtyLabel, isCharge, numericVal)
	local lbl = element and (element .. "Quantity")
	if not lbl or not DoesWindowNameExist(lbl) then return end
	local r, g, b = 255, 255, 255
	if isCharge then
		if numericVal ~= nil and numericVal <= 0 then
			r, g, b = 215, 165, 115
		else
			r, g, b = 115, 232, 255
		end
	end
	LabelSetTextColor(lbl, r, g, b)
	LabelSetText(lbl, qtyLabel or L"")
	if Artemis and Artemis.UI and Artemis.UI.ForceLabelColor then
		Artemis.UI.ForceLabelColor(lbl, r, g, b, false)
	end
end

local function IsNinjaBeltType(oType)
	oType = tonumber(oType) or 0
	return oType == 10128 or oType == 10203
end

local function IsFukiyaType(oType)
	oType = tonumber(oType) or 0
	return oType == 10154 or oType == 10229
end

local function IsCursedCurioType(oType)
	oType = tonumber(oType) or 0
	return oType == 45682
end

function HotbarSystem.OnItemOplArrived(oid, liveData)
	oid = tonumber(oid) or 0
	if oid <= 0 then return end
	if HotbarSystem.ObjectSlots and HotbarSystem.ObjectSlots[oid] then
		for element, _ in pairs(HotbarSystem.ObjectSlots[oid]) do
			HotbarSystem.DirtyObjectSlots[element] = true
		end
	end
	-- BUG-398: Reverse-lookup PinnedHotbarProps so throwing from equipped waist Ninja Belt while Paperdoll is closed refreshes in 0ms
	if ItemProperties and ItemProperties.PinnedHotbarProps then
		for element, pinnedId in pairs(ItemProperties.PinnedHotbarProps) do
			if pinnedId == oid then
				HotbarSystem.DirtyObjectSlots[element] = true
			end
		end
	end
	local objInf = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
	local oType  = objInf and tonumber(objInf.objectType) or 0
	if oType <= 0 and ContainerWindow and ContainerWindow.KnownSubBagItemMeta and ContainerWindow.KnownSubBagItemMeta[oid] then
		oType = tonumber(ContainerWindow.KnownSubBagItemMeta[oid].objectType) or 0
	end
	if oType > 0 and HotbarSystem._ChargedSlotTypes and HotbarSystem._ChargedSlotTypes[oType] then
		for element, _ in pairs(HotbarSystem._ChargedSlotTypes[oType]) do
			HotbarSystem.DirtyObjectSlots[element] = true
		end
	end
end

function HotbarSystem.SetSlotItemMeta(element, objType, hueId, itemNameW, isConsumableCharged, chargeTid)
	if not element or element == "" then return end
	local oType = tonumber(objType) or 0
	local oHue  = (hueId ~= nil) and tonumber(hueId) or -1
	local meta  = HotbarSystem.SlotItemMeta[element]
	if not meta then
		meta = { hueId = -1 }
		HotbarSystem.SlotItemMeta[element] = meta
	end
	local prevType = tonumber(meta.objType) or 0
	if oType > 0 and meta.objType ~= oType then
		if prevType > 0 and HotbarSystem._ChargedSlotTypes[prevType] then
			HotbarSystem._ChargedSlotTypes[prevType][element] = nil
		end
		if IsNinjaBeltType(prevType) and not IsNinjaBeltType(oType) then
			if HotbarSystem._ChargedSlotTypes[10128] then HotbarSystem._ChargedSlotTypes[10128][element] = nil end
			if HotbarSystem._ChargedSlotTypes[10203] then HotbarSystem._ChargedSlotTypes[10203][element] = nil end
		end
		if IsFukiyaType(prevType) and not IsFukiyaType(oType) then
			if HotbarSystem._ChargedSlotTypes[10154] then HotbarSystem._ChargedSlotTypes[10154][element] = nil end
			if HotbarSystem._ChargedSlotTypes[10229] then HotbarSystem._ChargedSlotTypes[10229][element] = nil end
		end
		meta.objType = oType
		if Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
			Artemis.DataStore.SaveNumber("Artemis_HBSlotType_" .. tostring(element), oType)
		end
	end
	-- BUG-387: Tri-state hueId (-1=unknown, 0=confirmed undyed, >0=dyed); persist exact value including 0
	if oHue >= 0 and meta.hueId ~= oHue then
		meta.hueId = oHue
		if Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
			Artemis.DataStore.SaveNumber("Artemis_HBSlotHueV2_" .. tostring(element), oHue)
			if oHue > 0 then
				Artemis.DataStore.SaveNumber("Artemis_HBSlotHue_" .. tostring(element), oHue)
			end
		end
	end
	if itemNameW and itemNameW ~= L"" then
		meta.itemName = itemNameW
	end
	if chargeTid ~= nil and tonumber(chargeTid) and tonumber(chargeTid) > 0 then
		meta.chargeTid = tonumber(chargeTid)
	end
	if isConsumableCharged ~= nil then
		meta.isConsumableCharged = (isConsumableCharged == true)
		local regType = (oType > 0 and oType) or tonumber(meta.objType) or 0
		if regType > 0 then
			if meta.isConsumableCharged then
				if IsNinjaBeltType(regType) then
					HotbarSystem._ChargedSlotTypes[10128] = HotbarSystem._ChargedSlotTypes[10128] or {}
					HotbarSystem._ChargedSlotTypes[10128][element] = true
					HotbarSystem._ChargedSlotTypes[10203] = HotbarSystem._ChargedSlotTypes[10203] or {}
					HotbarSystem._ChargedSlotTypes[10203][element] = true
				elseif IsFukiyaType(regType) then
					HotbarSystem._ChargedSlotTypes[10154] = HotbarSystem._ChargedSlotTypes[10154] or {}
					HotbarSystem._ChargedSlotTypes[10154][element] = true
					HotbarSystem._ChargedSlotTypes[10229] = HotbarSystem._ChargedSlotTypes[10229] or {}
					HotbarSystem._ChargedSlotTypes[10229][element] = true
				else
					HotbarSystem._ChargedSlotTypes[regType] = HotbarSystem._ChargedSlotTypes[regType] or {}
					HotbarSystem._ChargedSlotTypes[regType][element] = true
				end
			else
				if HotbarSystem._ChargedSlotTypes[regType] then
					HotbarSystem._ChargedSlotTypes[regType][element] = nil
				end
				if IsNinjaBeltType(regType) then
					if HotbarSystem._ChargedSlotTypes[10128] then HotbarSystem._ChargedSlotTypes[10128][element] = nil end
					if HotbarSystem._ChargedSlotTypes[10203] then HotbarSystem._ChargedSlotTypes[10203][element] = nil end
				elseif IsFukiyaType(regType) then
					if HotbarSystem._ChargedSlotTypes[10154] then HotbarSystem._ChargedSlotTypes[10154][element] = nil end
					if HotbarSystem._ChargedSlotTypes[10229] then HotbarSystem._ChargedSlotTypes[10229][element] = nil end
				end
			end
		end
	end
end

function HotbarSystem.GetSlotItemMeta(element)
	if not element or element == "" then return 0, -1, nil end
	local meta = HotbarSystem.SlotItemMeta[element]
	if not meta then
		meta = { hueId = -1 }
		HotbarSystem.SlotItemMeta[element] = meta
	end
	if not meta._loaded then
		meta._loaded = true
		if (not meta.objType or meta.objType <= 0) and Artemis and Artemis.DataStore and Artemis.DataStore.LoadNumber then
			local st = tonumber(Artemis.DataStore.LoadNumber("Artemis_HBSlotType_" .. tostring(element), 0)) or 0
			if st > 0 then meta.objType = st end
		end
		if (meta.hueId == nil or meta.hueId < 0) and Artemis and Artemis.DataStore and Artemis.DataStore.LoadNumber then
			local sh2 = tonumber(Artemis.DataStore.LoadNumber("Artemis_HBSlotHueV2_" .. tostring(element), -1))
			if sh2 ~= nil and sh2 >= 0 then
				meta.hueId = sh2
			else
				local sh = tonumber(Artemis.DataStore.LoadNumber("Artemis_HBSlotHue_" .. tostring(element), 0)) or 0
				if sh > 0 then
					meta.hueId = sh
				else
					meta.hueId = -1
				end
			end
		end
	end
	local outHue = (meta.hueId ~= nil) and tonumber(meta.hueId) or -1
	return tonumber(meta.objType) or 0, outHue, meta
end

function HotbarSystem.ClearSlotItemMeta(element)
	if not element or element == "" then return end
	local oldMeta = HotbarSystem.SlotItemMeta[element]
	if oldMeta and oldMeta.objType then
		if HotbarSystem._ChargedSlotTypes[oldMeta.objType] then
			HotbarSystem._ChargedSlotTypes[oldMeta.objType][element] = nil
		end
		if IsNinjaBeltType(oldMeta.objType) then
			if HotbarSystem._ChargedSlotTypes[10128] then HotbarSystem._ChargedSlotTypes[10128][element] = nil end
			if HotbarSystem._ChargedSlotTypes[10203] then HotbarSystem._ChargedSlotTypes[10203][element] = nil end
		elseif IsFukiyaType(oldMeta.objType) then
			if HotbarSystem._ChargedSlotTypes[10154] then HotbarSystem._ChargedSlotTypes[10154][element] = nil end
			if HotbarSystem._ChargedSlotTypes[10229] then HotbarSystem._ChargedSlotTypes[10229][element] = nil end
		end
	end
	HotbarSystem.SlotItemMeta[element] = nil
	HotbarSystem.SlotPreferredObjectId[element] = nil
	HotbarSystem.DirtyObjectSlots[element] = nil
	if ItemProperties and ItemProperties.UnpinHotbarObjectProps then
		ItemProperties.UnpinHotbarObjectProps(element)
	end
	if Artemis and Artemis.DataStore and Artemis.DataStore.SaveNumber then
		Artemis.DataStore.SaveNumber("Artemis_HBSlotObj_" .. tostring(element), 0)
		Artemis.DataStore.SaveNumber("Artemis_HBSlotType_" .. tostring(element), 0)
		Artemis.DataStore.SaveNumber("Artemis_HBSlotHue_" .. tostring(element), 0)
		Artemis.DataStore.SaveNumber("Artemis_HBSlotHueV2_" .. tostring(element), -1)
	end
end

function HotbarSystem.ScheduleSlotChargeRefresh(element, objectId)
	local oid = tonumber(objectId) or 0
	if oid <= 0 then return end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if ItemProperties and ItemProperties.InvalidateObjectPropsCache then
		ItemProperties.InvalidateObjectPropsCache(oid, "reopen")
	end
	HotbarSystem.PendingChargeRefreshes[oid] = {
		element  = element,
		step     = 1,
		nextAt   = now + 0.16,
		expireAt = now + 1.40,
	}
	if element then
		HotbarSystem.DirtyObjectSlots[element] = true
	else
		HotbarSystem.OnItemOplArrived(oid)
	end
end

function HotbarSystem.IsNonEquipmentChargedItem(info, objType)
	if not info or info.charges == nil then
		return false
	end
	local oType = tonumber(objType) or 0
	-- BUG-398 / BUG-408: Leather Ninja Belt (10128/10203) & Fukiya (10154/10229) are always charged throwables even when insured
	if info.isNinjaBelt or IsNinjaBeltType(oType) or info.isFukiya or IsFukiyaType(oType) then
		return not info.isContainer
	end
	-- Exclude containers, true equipment, Runebooks (8901), Runic Atlases (39958), and Pet Summoning Crystals (chargeTid 1054131)
	if info.isContainer or info.isEquipment or oType == 8901 or oType == 39958 then
		return false
	end
	if tonumber(info.chargeTid) == 1054131 then
		return false
	end
	return true
end

function HotbarSystem.FindBestMatchingObjectInBackpack(element, actId, objType, hueId, realId, realObj)
	objType = tonumber(objType) or 0

	local metaType, metaHue, slotMeta = HotbarSystem.GetSlotItemMeta(element)
	if objType == 0 and metaType > 0 then objType = metaType end

	-- BUG-387 / BUG-415: Strict tri-state exactHue (-1=unknown, 0=confirmed undyed, >0=dyed) — NEVER treat 0 as wildcard
	-- For TYPE_USE_OBJECTTYPE (actId ~= 0) when realObj is nil, prefer live C++ actId hue over stale saved metaHue
	local exactHue = -1
	local isObjTypeAction = (actId ~= nil and tonumber(actId) ~= nil and tonumber(actId) ~= 0)
	if realObj and realObj.hueId ~= nil then
		exactHue = tonumber(realObj.hueId) or 0
	elseif isObjTypeAction then
		if UserActionUseObjectTypeGetObjectTypeHue then
			local oType, oHue = UserActionUseObjectTypeGetObjectTypeHue(actId)
			oType = tonumber(oType) or 0
			if objType == 0 and oType > 0 then objType = oType end
			if oType > 0 and oHue ~= nil then
				exactHue = tonumber(oHue) or 0
			end
		end
		if exactHue < 0 and hueId ~= nil and tonumber(hueId) and tonumber(hueId) > 0 then
			exactHue = tonumber(hueId)
		elseif exactHue < 0 and metaHue ~= nil and metaHue >= 0 then
			exactHue = metaHue
		end
	elseif metaHue ~= nil and metaHue >= 0 then
		exactHue = metaHue
	elseif hueId ~= nil and tonumber(hueId) and tonumber(hueId) > 0 then
		exactHue = tonumber(hueId)
	end

	if (objType == 0 or exactHue < 0) and actId and actId ~= 0 and UserActionUseObjectTypeGetObjectTypeHue then
		local oType, oHue = UserActionUseObjectTypeGetObjectTypeHue(actId)
		oType = tonumber(oType) or 0
		if objType == 0 and oType > 0 then objType = oType end
		if exactHue < 0 and oType > 0 and oHue ~= nil then
			exactHue = tonumber(oHue) or 0
		end
	end

	-- BUG-398 / BUG-408 / BUG-415: Ninja Belt (10128/10203), Fukiya (10154/10229), and Cursed Curio (45682) merge across dye/variant hues
	local isNinjaBeltSlot   = IsNinjaBeltType(objType)
	local isFukiyaSlot      = IsFukiyaType(objType)
	local isThrowTubeSlot   = isNinjaBeltSlot or isFukiyaSlot
	local isCursedCurioSlot = IsCursedCurioType(objType)
	local isHueWildcardSlot = isThrowTubeSlot or isCursedCurioSlot
	local function TypeMatches(iType)
		if objType <= 0 or iType <= 0 then return true end
		if isNinjaBeltSlot then
			return IsNinjaBeltType(iType)
		elseif isFukiyaSlot then
			return IsFukiyaType(iType)
		end
		return iType == objType
	end
	local function HueMatches(iHue, allowHueWildcard)
		if isHueWildcardSlot or allowHueWildcard or exactHue < 0 or iHue == nil then
			return true
		end
		return iHue == exactHue
	end

	local bpId    = HotbarSystem.GetPlayerBackpackId()
	local waistId = HotbarSystem.GetEquippedWaistContainerId and HotbarSystem.GetEquippedWaistContainerId() or 0

	-- BUG-398: O(1) direct child set for Backpack tier-2 sub-bags (excludes tier 3+ from charged summation)
	local depth2Set = {}
	if bpId and bpId > 0 then
		local bpData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[bpId]
		if bpData and bpData.ContainedItems then
			local bpNum = tonumber(bpData.numItems) or #bpData.ContainedItems or 0
			for i = 1, bpNum do
				local ent = bpData.ContainedItems[i]
				local cid = ent and tonumber(ent.objectId) or 0
				if cid > 0 then depth2Set[cid] = true end
			end
		end
		if ContainerWindow and ContainerWindow.KnownBackpackDirectChildren then
			for cid, flag in pairs(ContainerWindow.KnownBackpackDirectChildren) do
				if flag and type(cid) == "number" and cid > 0 then
					depth2Set[cid] = true
				end
			end
		end
	end

	local candidates = {}
	local seen = {}
	local candTier = {}
	local function addCandidate(oid, tier)
		oid = tonumber(oid) or 0
		if oid <= 0 then return end
		if tier ~= nil then
			local prevT = candTier[oid]
			if prevT == nil or tier < prevT then
				candTier[oid] = tier
			end
		end
		if not seen[oid] and (not DoesPlayerHaveItem or DoesPlayerHaveItem(oid)) then
			seen[oid] = true
			table.insert(candidates, oid)
		end
	end

	local prefId = HotbarSystem.GetSlotPreferredObjectId(element)
	if prefId > 0 then
		addCandidate(prefId, (prefId == waistId) and 0 or nil)
	end
	if realId and realId > 0 then
		addCandidate(realId, (realId == waistId) and 0 or nil)
	elseif actId and actId ~= 0 and UserActionGetNextObjectId then
		local nextId = UserActionGetNextObjectId(actId)
		if nextId and nextId > 0 then
			addCandidate(nextId, (nextId == waistId) and 0 or nil)
		end
	end

	-- If anchor candidate exists in ObjectInfo and exactHue is still unknown, lock exactHue from it now
	if exactHue < 0 and #candidates > 0 and WindowData and WindowData.ObjectInfo then
		local aInf = WindowData.ObjectInfo[candidates[1]]
		if aInf and aInf.hueId ~= nil then
			exactHue = tonumber(aInf.hueId) or 0
		end
	end

	-- BUG-398: Tier 0 = equipped waist item itself (e.g. Leather Ninja Belt worn on EQPOS_WAIST)
	local function scanEquippedWaistItem(allowHueWildcard)
		if waistId <= 0 or waistId == bpId then return end
		local regTmp = false
		local wInf = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[waistId]
		if not wInf and WindowData and WindowData.ObjectInfo and RegisterWindowData then
			pcall(RegisterWindowData, WindowData.ObjectInfo.Type, waistId)
			wInf = WindowData.ObjectInfo[waistId]
			regTmp = true
		end
		if wInf then
			local iType = tonumber(wInf.objectType) or 0
			local iHue  = (wInf.hueId ~= nil) and tonumber(wInf.hueId) or nil
			if objType > 0 and TypeMatches(iType) and HueMatches(iHue, allowHueWildcard) then
				addCandidate(waistId, 0)
			end
		end
		if regTmp and UnregisterWindowData then
			local canUnreg = (not ContainerWindow or not ContainerWindow.CanUnregisterObjectInfo or ContainerWindow.CanUnregisterObjectInfo(waistId))
			if canUnreg then
				pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, waistId)
			end
		end
	end

	local function scanContainer(cid, tier, allowHueWildcard)
		local cData = cid and cid > 0 and WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[cid]
		local metaTbl = (ContainerWindow and ContainerWindow.KnownSubBagItemMeta) or {}
		if not cData then
			-- BUG-489: Unopened container fallback (e.g. main backpack before first open) via KnownPlayerSubBagItems + KnownSubBagItemMeta
			local knownList = cid and cid > 0 and ContainerWindow and ContainerWindow.KnownPlayerSubBagItems and ContainerWindow.KnownPlayerSubBagItems[cid]
			if type(knownList) == "table" then
				for i = 1, #knownList do
					local oid = tonumber(knownList[i]) or 0
					if oid > 0 then
						local inf = (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]) or metaTbl[oid]
						if inf then
							local iType = tonumber(inf.objectType) or 0
							local iHue  = (inf.hueId ~= nil) and tonumber(inf.hueId) or nil
							if objType > 0 and TypeMatches(iType) and HueMatches(iHue, allowHueWildcard) then
								addCandidate(oid, tier)
							end
						elseif seen[oid] then
							addCandidate(oid, tier)
						end
					end
				end
			end
			return
		end
		local contents = cData.ContainedItems
		local numItems = tonumber(cData.numItems) or (contents and #contents) or 0
		if contents and numItems > 0 then
			for i = 1, numItems do
				local entry = contents[i]
				local oid = entry and tonumber(entry.objectId) or 0
				if oid > 0 then
					local inf = (WindowData.ObjectInfo and WindowData.ObjectInfo[oid]) or metaTbl[oid]
					local regTmp = false
					if not inf and isThrowTubeSlot and WindowData and WindowData.ObjectInfo and RegisterWindowData then
						pcall(RegisterWindowData, WindowData.ObjectInfo.Type, oid)
						inf = WindowData.ObjectInfo[oid]
						regTmp = true
					end
					if inf then
						local iType = tonumber(inf.objectType) or 0
						local iHue  = (inf.hueId ~= nil) and tonumber(inf.hueId) or nil
						if objType > 0 and TypeMatches(iType) and HueMatches(iHue, allowHueWildcard) then
							addCandidate(oid, tier)
						end
					elseif seen[oid] then
						-- Anchor candidate already in list: still record its accurate container tier
						addCandidate(oid, tier)
					end
					if regTmp and UnregisterWindowData then
						local canUnreg = (not ContainerWindow or not ContainerWindow.CanUnregisterObjectInfo or ContainerWindow.CanUnregisterObjectInfo(oid))
						if canUnreg then
							pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, oid)
						end
					end
				end
			end
		end
	end

	local function scanSubBagsByTier(wantTier2Only, allowHueWildcard)
		-- Open player sub-bags in WindowData.ContainerWindow
		if WindowData and WindowData.ContainerWindow then
			for cid, _ in pairs(WindowData.ContainerWindow) do
				if type(cid) == "number" and cid > 0 and cid ~= bpId and cid ~= waistId then
					local isT2 = (depth2Set[cid] == true)
					if (wantTier2Only and isT2) or ((not wantTier2Only) and (not isT2)) then
						if DoesPlayerHaveItem and DoesPlayerHaveItem(cid) then
							scanContainer(cid, isT2 and 2 or 3, allowHueWildcard)
						end
					end
				end
			end
		end
		-- Closed player sub-bags in ContainerWindow.KnownPlayerSubBagItems
		if not (ContainerWindow and ContainerWindow.KnownPlayerSubBagItems) then return end
		local metaTbl = ContainerWindow.KnownSubBagItemMeta or {}
		for cid, itemList in pairs(ContainerWindow.KnownPlayerSubBagItems) do
			if type(cid) == "number" and cid > 0 and cid ~= bpId and cid ~= waistId then
				local isT2 = (depth2Set[cid] == true)
				if (wantTier2Only and isT2) or ((not wantTier2Only) and (not isT2)) then
					if DoesPlayerHaveItem and not DoesPlayerHaveItem(cid) then
						ContainerWindow.KnownPlayerSubBagItems[cid] = nil
					elseif not (WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[cid]) and type(itemList) == "table" then
						for i = 1, #itemList do
							local oid = tonumber(itemList[i]) or 0
							if oid > 0 then
								local inf = (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]) or metaTbl[oid]
								if inf then
									local iType = tonumber(inf.objectType) or 0
									local iHue  = (inf.hueId ~= nil) and tonumber(inf.hueId) or nil
									if objType > 0 and TypeMatches(iType) and HueMatches(iHue, allowHueWildcard) then
										addCandidate(oid, isT2 and 2 or 3)
									end
								elseif seen[oid] then
									addCandidate(oid, isT2 and 2 or 3)
								end
							end
						end
					end
				end
			end
		end
	end

	-- Phase 1: Strictly Tier 0 (waist item), Tier 1 (main backpack & waist container), Tier 2 (direct sub-bags)
	scanEquippedWaistItem(false)
	if bpId and bpId > 0 then
		scanContainer(bpId, 1, false)
	end
	if waistId > 0 and waistId ~= bpId and WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[waistId] then
		scanContainer(waistId, 1, false)
	end
	scanSubBagsByTier(true, false)

	-- BUG-415: Fallback for high-bit UseObjectType IDs (objectType >= 32768; UOSA returns unsigned double >= 2^31 at runtime)
	local isHighBitObjType = (objType >= 32768) or (actId ~= nil and (actId < 0 or actId >= 2147483648))
	if #candidates == 0 and objType > 0 and exactHue > 0 and isHighBitObjType and not isHueWildcardSlot then
		scanEquippedWaistItem(true)
		if bpId and bpId > 0 then
			scanContainer(bpId, 1, true)
		end
		if waistId > 0 and waistId ~= bpId and WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[waistId] then
			scanContainer(waistId, 1, true)
		end
		scanSubBagsByTier(true, true)
		if #candidates > 0 then
			exactHue = -1
		end
	end

	-- Phase 2: Tier 3+ fallback ONLY for non-charged / non-throw-tube items when Phase 1 found nothing (preserves LoginSubBagScanDepth=3)
	if #candidates == 0 and not isThrowTubeSlot and not (slotMeta and slotMeta.isConsumableCharged) then
		scanSubBagsByTier(false, exactHue < 0)
	end

	-- BUG-415: Only anchor on live candidates present in seen[] so consumed prefId never stalls anchor selection
	local liveRealId        = (realId and realId > 0 and seen[realId]) and realId or 0
	local livePrefId        = (prefId and prefId > 0 and seen[prefId]) and prefId or 0
	local anchorId          = (liveRealId > 0 and liveRealId) or (livePrefId > 0 and livePrefId) or (candidates[1] or 0)
	local expectedName      = slotMeta and slotMeta.itemName or nil
	local expectedNameNorm  = NormalizeBaseNameW(expectedName)
	local expectedChargeTid = slotMeta and tonumber(slotMeta.chargeTid) or nil
	local bestCharged       = nil
	local bestZeroCharged   = nil
	local bestReady         = nil
	local firstMatch        = nil
	local totalCharges      = 0
	local totalQuantity     = 0
	local chargedCount      = 0
	local instanceCount     = 0

	for _, oid in ipairs(candidates) do
		local needUnreg = false
		if WindowData and WindowData.ObjectInfo and not WindowData.ObjectInfo[oid] and RegisterWindowData then
			pcall(RegisterWindowData, WindowData.ObjectInfo.Type, oid)
			needUnreg = true
		end
		local cObj  = (oid == realId and realObj) or (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]) or nil
		local cType = cObj and tonumber(cObj.objectType) or 0
		local cHue  = (cObj and cObj.hueId ~= nil) and tonumber(cObj.hueId) or nil
		if cHue ~= nil and exactHue < 0 and oid == anchorId and not isHueWildcardSlot then
			exactHue = cHue
		end
		local typeOk = TypeMatches(cType)
		local hueOk  = HueMatches(cHue, false)
		if typeOk and hueOk then
			local info = (ItemProperties and ItemProperties.GetHotbarItemDisplayInfo)
				and ItemProperties.GetHotbarItemDisplayInfo(oid, cObj)
				or nil

			-- BUG-387 / BUG-398 / BUG-408: Strict 4-point identity check (Ninja Belts & Fukiya match across graphic orientations & hues)
			local isAnchor      = (oid == anchorId)
			local candNameNorm  = info and NormalizeBaseNameW(info.itemName) or nil
			local identityOk    = true
			local bothNinjaBelt = isNinjaBeltSlot and info and info.isNinjaBelt
			local bothFukiya    = isFukiyaSlot and info and info.isFukiya
			local bothThrowTube = bothNinjaBelt or bothFukiya

			if isAnchor then
				if not expectedNameNorm and candNameNorm then
					expectedName     = info.itemName
					expectedNameNorm = candNameNorm
				end
				if not expectedChargeTid and info and info.chargeTid then
					expectedChargeTid = tonumber(info.chargeTid)
				end
			else
				-- Do not merge unverified sibling whose OPL is not loaded yet when anchor identity is charged/named
				if expectedNameNorm and not bothThrowTube then
					if not info or not info.ready or not candNameNorm then
						identityOk = false
					elseif candNameNorm ~= expectedNameNorm then
						identityOk = false
					end
				elseif bothThrowTube and (not info or not info.ready) then
					identityOk = false
				end
				if identityOk and expectedChargeTid and info and info.chargeTid and tonumber(info.chargeTid) ~= expectedChargeTid then
					identityOk = false
				end
			end

			if identityOk then
				instanceCount = instanceCount + 1
				totalQuantity = totalQuantity + math.max(1, (cObj and tonumber(cObj.quantity)) or 1)
				if not expectedNameNorm and candNameNorm then
					expectedName     = info.itemName
					expectedNameNorm = candNameNorm
				end
				if not expectedChargeTid and info and info.chargeTid then
					expectedChargeTid = tonumber(info.chargeTid)
				end

				local pack = { oid = oid, obj = cObj, info = info }
				if not firstMatch then
					firstMatch = pack
				end

				if info then
					if info.charges ~= nil then
						local cVal = math.max(0, tonumber(info.charges) or 0)
						local isConsumableCharged = HotbarSystem.IsNonEquipmentChargedItem(info, (cType > 0 and cType) or objType)
						local tier = candTier[oid]
						if tier == nil and oid == waistId then tier = 0 end
						-- BUG-398: Strict tier <= 2 gate for charged summation (tier 0 waist, tier 1 bp, tier 2 direct sub-bag)
						if isConsumableCharged and (tier ~= nil and tier <= 2) then
							chargedCount = chargedCount + 1
							totalCharges = totalCharges + cVal
						end
						if cVal > 0 then
							if not bestCharged then
								bestCharged = pack
							elseif isNinjaBeltSlot or info.isNinjaBelt then
								-- BUG-398 / BUG-408: Equipped waist Ninja Belt ALWAYS takes priority over bag belts; when unequipped, consume fewest remaining charges first
								if oid == waistId then
									bestCharged = pack
								elseif bestCharged.oid ~= waistId then
									local prevVal = tonumber(bestCharged.info and bestCharged.info.charges) or 999999
									if cVal < prevVal then
										bestCharged = pack
									elseif cVal == prevVal and (oid == realId or (oid == prefId and bestCharged.oid ~= realId)) then
										bestCharged = pack
									end
								end
							elseif isConsumableCharged then
								-- Priority Rule: Consume the instance with the FEWEST remaining charges (> 0) first!
								local prevVal = tonumber(bestCharged.info and bestCharged.info.charges) or 999999
								if cVal < prevVal then
									bestCharged = pack
								elseif cVal == prevVal and (oid == realId or oid == prefId) and bestCharged.oid ~= realId then
									bestCharged = pack
								end
							else
								-- Persistent equipment / runebooks / crystals: prefer the slot's explicitly bound / preferred objectId
								if oid == realId or (oid == prefId and bestCharged.oid ~= realId) then
									bestCharged = pack
								end
							end
						else
							if not bestZeroCharged or oid == waistId or ((bestZeroCharged.oid ~= waistId) and (oid == realId or oid == prefId)) then
								bestZeroCharged = pack
							end
						end
					elseif info.isContainer and info.containerCount ~= nil then
						if not bestCharged or oid == realId or oid == prefId then
							bestCharged = pack
						end
					elseif info.ready and not bestReady then
						bestReady = pack
					end
				end
			end
		end
		if needUnreg and UnregisterWindowData then
			local canUnreg = (not ContainerWindow or not ContainerWindow.CanUnregisterObjectInfo or ContainerWindow.CanUnregisterObjectInfo(oid))
			if canUnreg then
				pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, oid)
			end
		end
	end

	local chosen = bestCharged or bestZeroCharged or bestReady or firstMatch
	if chosen then
		if chosen.info then
			chosen.info.instanceCount = math.max(1, instanceCount)
			chosen.info.chargedCount  = chargedCount
			chosen.info.bestObjectId  = chosen.oid
			chosen.info.totalQuantity = math.max(1, totalQuantity)
			if chargedCount > 0 then
				chosen.info.totalCharges = totalCharges
			end
			local resolvedType = (chosen.obj and tonumber(chosen.obj.objectType)) or objType
			local resolvedHue  = (chosen.obj and chosen.obj.hueId ~= nil and tonumber(chosen.obj.hueId)) or exactHue
			local isConsCharged = HotbarSystem.IsNonEquipmentChargedItem(chosen.info, resolvedType)
			HotbarSystem.SetSlotItemMeta(element, resolvedType, resolvedHue, chosen.info.itemName, isConsCharged, chosen.info.chargeTid)
			if element and ItemProperties and ItemProperties.PinHotbarObjectProps then
				if chosen.info.charges ~= nil then
					ItemProperties.PinHotbarObjectProps(element, chosen.oid)
				else
					ItemProperties.UnpinHotbarObjectProps(element)
				end
			end
		end
		return chosen.oid, chosen.obj, chosen.info, math.max(1, totalQuantity)
	end
	if element and ItemProperties and ItemProperties.UnpinHotbarObjectProps then
		ItemProperties.UnpinHotbarObjectProps(element)
	end
	return realId or 0, realObj, nil, 0
end

function HotbarSystem.RebindUseItemSlot(element, hotbarId, itemIndex, subIndex, newObjId, objType, hueId)
	newObjId = tonumber(newObjId) or 0
	hotbarId = tonumber(hotbarId) or 0
	itemIndex = tonumber(itemIndex) or 0
	subIndex = tonumber(subIndex) or 0
	if not element or newObjId <= 0 or hotbarId <= 0 or itemIndex <= 0 then
		return false
	end

	local curActType = UserActionGetType and UserActionGetType(hotbarId, itemIndex, subIndex) or 0
	local curActId   = UserActionGetId and UserActionGetId(hotbarId, itemIndex, subIndex) or 0
	if curActType == SystemData.UserAction.TYPE_USE_ITEM and curActId == newObjId then
		return false
	end

	local savedTargetType = nil
	local savedTargetId   = nil
	if UserActionHasTargetType and UserActionHasTargetType(hotbarId, itemIndex, subIndex) then
		savedTargetType = UserActionGetTargetType and UserActionGetTargetType(hotbarId, itemIndex, subIndex) or nil
		if savedTargetType == SystemData.Hotbar.TargetType.TARGETTYPE_OBJECT_ID and UserActionGetTargetId then
			savedTargetId = UserActionGetTargetId(hotbarId, itemIndex, subIndex)
		end
	end

	local iconId = (tonumber(objType) and tonumber(objType) > 0 and tonumber(objType))
		or (UserActionGetIconId and UserActionGetIconId(hotbarId, itemIndex, subIndex))
		or 0

	-- Clean up old tracking table entry before rebinding
	local prevLoc = (curActId and HotbarSystem.ObjectSlots[curActId]) and HotbarSystem.ObjectSlots[curActId][element] or nil
	if HotbarSystem.RegisteredObjects[element] ~= nil then
		local oldId = HotbarSystem.RegisteredObjects[element]
		if HotbarSystem.ObjectSlots[oldId] ~= nil then
			HotbarSystem.ObjectSlots[oldId][element] = nil
			if HotbarSystem.ObjectSlotsSize[oldId] == 1 or next(HotbarSystem.ObjectSlots[oldId]) == nil then
				HotbarSystem.ObjectSlots[oldId] = nil
			end
			if HotbarSystem.ObjectSlotsSize[oldId] then
				HotbarSystem.ObjectSlotsSize[oldId] = math.max(0, HotbarSystem.ObjectSlotsSize[oldId] - 1)
			end
		end
		if HotbarSystem.ObjectSlots[oldId] == nil
			and not (PaperdollWindow and PaperdollWindow.RegisteredSlotObjects and PaperdollWindow.RegisteredSlotObjects[oldId])
			and not (Interface and Interface.BackPackItems and Interface.BackPackItems[oldId]) then
			pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, oldId)
		end
		HotbarSystem.RegisteredObjects[element] = nil
	end

	HotbarSystem._SuppressUpdateActionEvent = true
	pcall(HotbarCreateNewAction, SystemData.UserAction.TYPE_USE_ITEM, newObjId, iconId, hotbarId, itemIndex)
	if savedTargetId and savedTargetId ~= 0 and UserActionSetTargetId then
		pcall(UserActionSetTargetId, hotbarId, itemIndex, subIndex, savedTargetId)
	end
	if savedTargetType ~= nil and UserActionSetTargetType then
		pcall(UserActionSetTargetType, hotbarId, itemIndex, subIndex, savedTargetType)
	end
	HotbarSystem._SuppressUpdateActionEvent = false

	pcall(RegisterWindowData, WindowData.ObjectInfo.Type, newObjId)
	HotbarSystem.RegisteredObjects[element] = newObjId
	if HotbarSystem.ObjectSlots[newObjId] == nil then
		HotbarSystem.ObjectSlots[newObjId] = {}
		HotbarSystem.ObjectSlotsSize[newObjId] = 0
	end
	if not HotbarSystem.ObjectSlots[newObjId][element] then
		HotbarSystem.ObjectSlotsSize[newObjId] = (HotbarSystem.ObjectSlotsSize[newObjId] or 0) + 1
	end
	HotbarSystem.ObjectSlots[newObjId][element] = {
		type           = SystemData.UserAction.TYPE_USE_ITEM,
		iconId         = iconId,
		hotbarId       = hotbarId,
		itemIndex      = itemIndex,
		subIndex       = subIndex,
		lastHueId      = (tonumber(hueId) and tonumber(hueId) > 0 and tonumber(hueId)) or (prevLoc and prevLoc.lastHueId) or 0,
		lastObjType    = iconId,
		lastHasItem    = true,
		lastVisualType = prevLoc and prevLoc.lastVisualType or iconId,
		lastQtyText    = prevLoc and prevLoc.lastQtyText or L"",
	}
	HotbarSystem.SetSlotPreferredObjectId(element, newObjId)
	HotbarSystem.UpdateTargetTypeIndicator(element, hotbarId, itemIndex, subIndex)
	return true
end

-- BUG-415: Rebind TYPE_USE_OBJECTTYPE slot to live (newObjType, newHueId) so C++ keyboard hotkeys
-- (which match exact objectType+hue) keep working when hue changes (e.g. Cursed Curio 2560 <-> 2621).
function HotbarSystem.RebindUseObjectTypeSlot(element, hotbarId, itemIndex, subIndex, newObjType, newHueId, bestOid)
	newObjType = tonumber(newObjType) or 0
	newHueId   = tonumber(newHueId) or 0
	bestOid    = tonumber(bestOid) or 0
	hotbarId   = tonumber(hotbarId) or 0
	itemIndex  = tonumber(itemIndex) or 0
	subIndex   = tonumber(subIndex) or 0
	if not element or newObjType <= 0 or hotbarId <= 0 or itemIndex <= 0 then
		return false, nil
	end

	local curActType = UserActionGetType and tonumber((UserActionGetType(hotbarId, itemIndex, subIndex))) or 0
	local curActId   = UserActionGetId and tonumber((UserActionGetId(hotbarId, itemIndex, subIndex))) or 0
	local packedId   = (newObjType * 65536) + (newHueId % 65536)
	local signedId   = (packedId >= 2147483648) and (packedId - 4294967296) or packedId
	if curActType == SystemData.UserAction.TYPE_USE_OBJECTTYPE and (curActId == packedId or curActId == signedId) then
		return false, curActId
	end

	local savedTargetType = nil
	local savedTargetId   = nil
	if UserActionHasTargetType and UserActionHasTargetType(hotbarId, itemIndex, subIndex) then
		savedTargetType = UserActionGetTargetType and UserActionGetTargetType(hotbarId, itemIndex, subIndex) or nil
		if savedTargetType == SystemData.Hotbar.TargetType.TARGETTYPE_OBJECT_ID and UserActionGetTargetId then
			savedTargetId = UserActionGetTargetId(hotbarId, itemIndex, subIndex)
		end
	end

	local prevLoc = (curActId and HotbarSystem.ObjectSlots[curActId]) and HotbarSystem.ObjectSlots[curActId][element] or nil
	local oldRegId = HotbarSystem.RegisteredGenericObjectType[element]
	local cleanupIds = {}
	if curActId and curActId ~= 0 then cleanupIds[curActId] = true end
	if oldRegId and oldRegId ~= 0 then cleanupIds[oldRegId] = true end
	for oldId in pairs(cleanupIds) do
		if HotbarSystem.ObjectSlots[oldId] ~= nil then
			HotbarSystem.ObjectSlots[oldId][element] = nil
			if HotbarSystem.ObjectSlotsSize[oldId] == 1 or next(HotbarSystem.ObjectSlots[oldId]) == nil then
				HotbarSystem.ObjectSlots[oldId] = nil
			end
			if HotbarSystem.ObjectSlotsSize[oldId] then
				HotbarSystem.ObjectSlotsSize[oldId] = math.max(0, HotbarSystem.ObjectSlotsSize[oldId] - 1)
			end
		end
		if HotbarSystem.ObjectSlots[oldId] == nil and oldId > 0 and oldId < 2147483648 and UnregisterWindowData then
			pcall(UnregisterWindowData, WindowData.ObjectTypeQuantity.Type, oldId)
		end
	end
	HotbarSystem.RegisteredGenericObjectType[element] = nil

	HotbarSystem._SuppressUpdateActionEvent = true
	pcall(HotbarCreateNewAction, SystemData.UserAction.TYPE_USE_OBJECTTYPE, signedId, newObjType, hotbarId, itemIndex)
	if savedTargetId and savedTargetId ~= 0 and UserActionSetTargetId then
		pcall(UserActionSetTargetId, hotbarId, itemIndex, subIndex, savedTargetId)
	end
	if savedTargetType ~= nil and UserActionSetTargetType then
		pcall(UserActionSetTargetType, hotbarId, itemIndex, subIndex, savedTargetType)
	end
	HotbarSystem._SuppressUpdateActionEvent = false

	local newActId = (UserActionGetId and tonumber((UserActionGetId(hotbarId, itemIndex, subIndex)))) or packedId
	if newActId == 0 then newActId = packedId end
	if newActId > 0 and newActId < 2147483648 and RegisterWindowData then
		pcall(RegisterWindowData, WindowData.ObjectTypeQuantity.Type, newActId)
	end
	HotbarSystem.RegisteredGenericObjectType[element] = newActId
	if HotbarSystem.ObjectSlots[newActId] == nil then
		HotbarSystem.ObjectSlots[newActId] = {}
		HotbarSystem.ObjectSlotsSize[newActId] = 0
	end
	if not HotbarSystem.ObjectSlots[newActId][element] then
		HotbarSystem.ObjectSlotsSize[newActId] = (HotbarSystem.ObjectSlotsSize[newActId] or 0) + 1
	end
	HotbarSystem.ObjectSlots[newActId][element] = {
		type           = SystemData.UserAction.TYPE_USE_OBJECTTYPE,
		iconId         = newObjType,
		hotbarId       = hotbarId,
		itemIndex      = itemIndex,
		subIndex       = subIndex,
		lastHueId      = newHueId,
		lastObjType    = newObjType,
		lastHasItem    = true,
		lastVisualType = prevLoc and prevLoc.lastVisualType or newObjType,
		lastQtyText    = prevLoc and prevLoc.lastQtyText or L"",
	}
	if bestOid > 0 then
		HotbarSystem.SetSlotPreferredObjectId(element, bestOid)
	end
	HotbarSystem.SetSlotItemMeta(element, newObjType, newHueId, nil, nil)
	HotbarSystem.UpdateTargetTypeIndicator(element, hotbarId, itemIndex, subIndex)
	return true, newActId
end

-- Unified Hotbar Slot Quantity / Charge Label Resolver:
--   Category 1 (Sub-Containers / Quivers)                -> Shows item/ammo count inside (including 0)
--   Category 2A (Multi-Instance Charged Consumables)     -> Shows TOTAL remaining charges in backpack (e.g. '6' for 3x Cursed Curio)
--   Category 2B (Single Charged Equipment / Runebooks)   -> Shows item's remaining charges (e.g. '17' for Arcane Boots)
--   Category 3 (Distinct Equipment without charges)      -> Shows L"" (never shows count of same-type axes/armor in bag)
--   Category 4 (Stackables & Non-Charged Consumables)    -> Shows stack/total quantity when >= 2 (e.g. '10' for Scrolls)
-- Returns: qtyLabelW, isEquip, effectiveNumericVal, isCharge
function HotbarSystem.ResolveSlotQuantityLabel(element, actType, actId, rawQuantity, objType, hueId, realId, realObj)
	if actType == SystemData.UserAction.TYPE_USE_ITEM then
		local targetObj = realObj or (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[actId]) or nil
		local q = tonumber(rawQuantity) or (targetObj and tonumber(targetObj.quantity)) or 1
		if q > 1 then
			return HotbarSystem.FormatQuantityText(q), false, q, false
		end
		local contCnt, contText = HotbarSystem.GetContainerItemCount(actId)
		if contCnt ~= nil then
			return (contText and towstring(contText) or Knumber(contCnt)), false, contCnt, false
		end
		local _, _, info = HotbarSystem.FindBestMatchingObjectInBackpack(element, 0, objType, hueId, actId, targetObj)
		if not info and ItemProperties and ItemProperties.GetHotbarItemDisplayInfo then
			info = ItemProperties.GetHotbarItemDisplayInfo(actId, targetObj)
		end
		if info then
			if info.isContainer and info.containerCount ~= nil then
				return (info.containerCountText and towstring(info.containerCountText) or Knumber(info.containerCount)), false, info.containerCount, false
			elseif info.transcendencePoints ~= nil then
				-- BUG-396: Distinct Scroll of Transcendence (per-skill) — show individual points without cross-skill sum or low-stock alert
				return towstring(string.format("%.1f", info.transcendencePoints)), true, nil, false
			elseif info.charges ~= nil then
				if HotbarSystem.IsNonEquipmentChargedItem(info, objType) and info.totalCharges ~= nil then
					return Knumber(info.totalCharges), false, info.totalCharges, true
				end
				return Knumber(info.charges), info.isEquipment, info.charges, true
			end
		end
		return L"", (info and info.isEquipment) or false, nil, false

	elseif actType == SystemData.UserAction.TYPE_USE_OBJECTTYPE then
		local totalQty = tonumber(rawQuantity) or 0
		local directStack = (realObj and tonumber(realObj.quantity)) or 0
		-- BUG-018: Fast-path stackable items (q > 1) BEFORE expensive backpack container scan
		if directStack > 1 then
			local eff = totalQty > 0 and totalQty or directStack
			return HotbarSystem.FormatQuantityText(eff), false, eff, false
		end
		local _, bestObj, info = HotbarSystem.FindBestMatchingObjectInBackpack(element, actId, objType, hueId, realId, realObj)
		local stackQty = (bestObj and tonumber(bestObj.quantity)) or 1

		-- 1. Stackable pile (e.g. 10 Scrolls, Bandages, Reagents, Arrows)
		if stackQty > 1 then
			local eff = totalQty > 0 and totalQty or stackQty
			return HotbarSystem.FormatQuantityText(eff), false, eff, false
		end

		-- 2. Sub-Container, Quiver, or First Aid Belt (BUG-562: supports "~320" unloaded estimate)
		if info and info.isContainer and info.containerCount ~= nil then
			return (info.containerCountText and towstring(info.containerCountText) or Knumber(info.containerCount)), false, info.containerCount, false
		end

		-- 3. Item with Charges / Uses Remaining
		if info and info.charges ~= nil then
			if HotbarSystem.IsNonEquipmentChargedItem(info, objType) and info.totalCharges ~= nil then
				return Knumber(info.totalCharges), false, info.totalCharges, true
			end
			return Knumber(info.charges), true, info.charges, true
		end

		-- 4. Distinct Equipment without charges or Scroll of Transcendence (per-skill) -> Never show count
		if info and (info.isEquipment or info.transcendencePoints ~= nil) then
			return L"", true, nil, false
		end

		-- 5. Known multi-instance Consumables (Potions, Enchanted Apples, Grapes of Wrath, Bolas, Smoke Bombs)
		if ItemProperties and ItemProperties.IsKnownConsumableOrStackable and ItemProperties.IsKnownConsumableOrStackable(bestObj, objType) then
			return HotbarSystem.FormatQuantityText(totalQty), false, totalQty, false
		end

		-- 6. Properties loaded and confirmed non-equipment
		if info and info.ready and not info.isEquipment then
			return HotbarSystem.FormatQuantityText(totalQty), false, totalQty, false
		end

		-- 7. While ItemProperties is still loading on non-consumables, suppress count so equipment never flashes '5'
		return L"", true, nil, false
	end

	return L"", false, nil, false
end

function HotbarSystem.GetTooltipInfoForSlot(itemLoc, actType, actId)
	local element = nil
	if itemLoc and itemLoc.hotbarId and itemLoc.itemIndex then
		element = "Hotbar" .. tostring(itemLoc.hotbarId) .. "Button" .. tostring(itemLoc.itemIndex)
	end
	if actType == SystemData.UserAction.TYPE_USE_ITEM then
		local item = (actId and WindowData and WindowData.ObjectInfo) and WindowData.ObjectInfo[actId] or nil
		local objType = (item and tonumber(item.objectType)) or (itemLoc and tonumber(itemLoc.iconId)) or 0
		local hueId   = (item and tonumber(item.hueId)) or 0
		local _, _, info = HotbarSystem.FindBestMatchingObjectInBackpack(element, 0, objType, hueId, actId, item)
		return info
	end
	return HotbarSystem.GetTooltipInfoForObjectType(itemLoc, actId)
end

function HotbarSystem.GetTooltipInfoForObjectType(itemLoc, actId)
	local element = nil
	if itemLoc and itemLoc.hotbarId and itemLoc.itemIndex then
		element = "Hotbar" .. tostring(itemLoc.hotbarId) .. "Button" .. tostring(itemLoc.itemIndex)
	end
	local qItem = (actId and WindowData and WindowData.ObjectTypeQuantity) and WindowData.ObjectTypeQuantity[actId] or nil
	local objType = (qItem and tonumber(qItem.objectType)) or (itemLoc and tonumber(itemLoc.iconId)) or 0
	local hueId   = (qItem and tonumber(qItem.hueId)) or 0
	local realId  = (actId and UserActionGetNextObjectId) and UserActionGetNextObjectId(actId) or 0
	local _, _, info = HotbarSystem.FindBestMatchingObjectInBackpack(element, actId, objType, hueId, realId, nil)
	return info
end

function HotbarSystem.PrepareAndExecuteItemSlot(hotbarId, slot)
	if not UserActionGetType or not UserActionGetId or not SystemData or not SystemData.UserAction then
		return false
	end
	local element = "Hotbar" .. tostring(hotbarId) .. "Button" .. tostring(slot)
	local actType = UserActionGetType(hotbarId, slot, 0)
	local actId   = UserActionGetId(hotbarId, slot, 0)
	if not actId or actId == 0 then
		return false
	end

	if actType == SystemData.UserAction.TYPE_USE_ITEM then
		local item = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[actId]
		local objType = (item and tonumber(item.objectType)) or (UserActionGetIconId and UserActionGetIconId(hotbarId, slot, 0)) or 0
		local hueId   = (item and tonumber(item.hueId)) or 0
		local bestOid, bestObj, bestInfo = HotbarSystem.FindBestMatchingObjectInBackpack(element, 0, objType, hueId, actId, item)
		local hasCur  = (DoesPlayerHaveItem and DoesPlayerHaveItem(actId)) == true
		local waistId = HotbarSystem.GetEquippedWaistContainerId and HotbarSystem.GetEquippedWaistContainerId() or 0
		local isBelt  = IsNinjaBeltType(objType) or (bestInfo and bestInfo.isNinjaBelt)
		if bestOid and bestOid > 0 and bestOid ~= actId then
			local shouldSwitch = false
			if isBelt then
				-- BUG-398 / BUG-408: Never rebind away from equipped waist Ninja Belt; when unequipped in backpack, auto-failover on 0ch / fewest charges
				local curInfo = ItemProperties and ItemProperties.GetHotbarItemDisplayInfo and ItemProperties.GetHotbarItemDisplayInfo(actId, item)
				local curChg  = curInfo and tonumber(curInfo.charges) or 999999
				local bestChg = bestInfo and tonumber(bestInfo.charges) or 0
				if not hasCur then
					shouldSwitch = true
				elseif actId ~= waistId then
					if bestOid == waistId and bestChg > 0 then
						shouldSwitch = true
					elseif bestChg > 0 and (curChg <= 0 or bestChg < curChg) then
						shouldSwitch = true
					end
				end
			elseif not hasCur then
				shouldSwitch = true
			elseif HotbarSystem.IsNonEquipmentChargedItem(bestInfo, objType) then
				local curInfo = ItemProperties and ItemProperties.GetHotbarItemDisplayInfo and ItemProperties.GetHotbarItemDisplayInfo(actId, item)
				local curChg  = curInfo and tonumber(curInfo.charges) or 999999
				local bestChg = bestInfo and tonumber(bestInfo.charges) or 0
				if bestChg > 0 and (curChg <= 0 or bestChg < curChg) then
					shouldSwitch = true
				end
			end
			if shouldSwitch then
				local newHue = (bestObj and tonumber(bestObj.hueId)) or hueId
				HotbarSystem.RebindUseItemSlot(element, hotbarId, slot, 0, bestOid, objType, newHue)
				actId = bestOid
			end
		end
		if Interface then
			Interface.LastItem = actId
		end
		HotbarSystem.ScheduleSlotChargeRefresh(element, actId)
		return false

	elseif actType == SystemData.UserAction.TYPE_USE_OBJECTTYPE then
		local qItem = WindowData and WindowData.ObjectTypeQuantity and WindowData.ObjectTypeQuantity[actId]
		local objType = (qItem and tonumber(qItem.objectType)) or (UserActionGetIconId and UserActionGetIconId(hotbarId, slot, 0)) or 0
		local hueId   = (qItem and tonumber(qItem.hueId)) or 0
		local nextId  = (UserActionGetNextObjectId and UserActionGetNextObjectId(actId)) or 0
		local bestOid, _, bestInfo = HotbarSystem.FindBestMatchingObjectInBackpack(element, actId, objType, hueId, nextId, nil)
		local useId = (bestOid and bestOid > 0) and bestOid or nextId
		if useId and useId > 0 then
			if bestOid and bestOid > 0 and HotbarSystem.SetSlotPreferredObjectId then
				HotbarSystem.SetSlotPreferredObjectId(element, bestOid)
			end
			if Interface then
				Interface.LastItem = useId
			end
			HotbarSystem.ScheduleSlotChargeRefresh(element, useId)
			-- If C++ UserActionGetNextObjectId returned 0 (e.g. negative 32-bit UseObjectType ID >= 32768),
			-- or if a lower-charge consumable instance differs from C++'s default nextId, execute bestOid directly!
			if bestOid and bestOid > 0 and UserActionUseItem then
				local waistId = HotbarSystem.GetEquippedWaistContainerId and HotbarSystem.GetEquippedWaistContainerId() or 0
				if nextId <= 0 or (waistId > 0 and bestOid == waistId) then
					UserActionUseItem(bestOid, false)
					return true
				elseif bestOid ~= nextId and HotbarSystem.IsNonEquipmentChargedItem(bestInfo, objType) then
					local hasTarget = UserActionHasTargetType and UserActionHasTargetType(hotbarId, slot, 0)
					local targetType = hasTarget and UserActionGetTargetType and UserActionGetTargetType(hotbarId, slot, 0) or 0
					if not hasTarget or targetType == 0 or targetType == SystemData.Hotbar.TargetType.TARGETTYPE_CURSOR then
						UserActionUseItem(bestOid, false)
						return true
					end
				end
			end
		end
		return false
	end

	return false
end

function HotbarSystem.GetPlayerBackpackId()
	if not EquipmentData then return nil end
	if not WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK] then
		pcall(RegisterWindowData, WindowData.PlayerEquipmentSlot.Type, EquipmentData.EQPOS_BACKPACK)
	end
	local bpSlot = WindowData.PlayerEquipmentSlot[EquipmentData.EQPOS_BACKPACK]
	if bpSlot and bpSlot.objectId and bpSlot.objectId ~= 0 then
		return bpSlot.objectId
	end
	return nil
end

function HotbarSystem.FormatQuantityText(val)
	local n = tonumber(val)
	if not n or n <= 1 then return L"" end
	if n >= 1000 then
		return StringToWString(tostring(math.floor(n / 1000)) .. "K")
	end
	return StringToWString(tostring(math.floor(n)))
end

function HotbarSystem.RenderTileArtOnSlot(elementIcon, objType, hueId, hueTbl, quantity)
	if not elementIcon or not DoesWindowNameExist(elementIcon) then return false end
	if not objType or objType <= 0 then return false end

	if EquipmentData and EquipmentData.UpdateItemIcon then
		local itemProxy = {
			objectType = objType,
			hueId = hueId or 0,
			hue = hueTbl or { r = 255, g = 255, b = 255, a = 255 },
			quantity = quantity,
		}
		EquipmentData.UpdateItemIcon(elementIcon, itemProxy)
		WindowSetShowing(elementIcon, true)
		return true
	end

	local name, x, y, scale, newWidth, newHeight = RequestTileArt(objType, 45, 45)
	if name and name ~= "" then
		DynamicImageSetCustomShader(elementIcon, "UOSpriteUIShader", { hueId or 0, objType })
		DynamicImageSetTextureDimensions(elementIcon, newWidth, newHeight)
		WindowSetDimensions(elementIcon, newWidth, newHeight)
		DynamicImageSetTexture(elementIcon, name, x, y)
		DynamicImageSetTextureScale(elementIcon, scale)
		WindowSetTintColor(elementIcon, 255, 255, 255)
		WindowSetAlpha(elementIcon, 1.0)
		WindowSetShowing(elementIcon, true)
		return true
	end
	return false
end

----------------------------------------------------------------
-- Action Registration & Slot Rendering
----------------------------------------------------------------
function HotbarSystem.RegisterAction(element, hotbarId, itemIndex, subIndex)
	if not element or not DoesWindowNameExist(element) then return end
	subIndex = subIndex or 0

	HotbarSystem.ResetSlotBaseVisuals(element, true)
	if HotbarSystem._LastStatVal then HotbarSystem._LastStatVal[element] = nil end
	if HotbarSystem._SpecialState then HotbarSystem._SpecialState[element] = nil end
	if HotbarSystem._SpellSlotState then HotbarSystem._SpellSlotState[element] = nil end
	if Artemis and Artemis.AutoTarget and Artemis.AutoTarget.InvalidateRangeSyncCache and hotbarId and itemIndex then
		Artemis.AutoTarget.InvalidateRangeSyncCache(hotbarId, itemIndex)
	end

	local actType = UserActionGetType(hotbarId, itemIndex, subIndex)
	local actId   = UserActionGetId(hotbarId, itemIndex, subIndex)
	local iconId  = UserActionGetIconId(hotbarId, itemIndex, subIndex)
	local disabled = not UserActionIsTargetModeCompat(hotbarId, itemIndex, subIndex)

	-- Ensure custom catalog / SmartTarget actions (>= 4000 or matched speech callback) keep their true icon across reloads
	if ActionsWindow and ActionsWindow.isAction and ActionsWindow.isAction(actType) then
		local numId   = tonumber(actId) or 0
		local numIcon = tonumber(iconId) or 0
		if numId == 83 or actType == SystemData.UserAction.TYPE_TOGGLE_ALWAYS_RUN then
			if numIcon <= 0 or numIcon == 789 then
				iconId = 890075
				if UserActionSetIconId then
					pcall(UserActionSetIconId, hotbarId, itemIndex, subIndex, 890075)
				end
			end
		elseif numId >= 4000 or ((actType == SystemData.UserAction.TYPE_SPEECH_USER_COMMAND) and (numIcon <= 0 or numIcon == 790 or numIcon == 5006)) then
			local spStr = nil
			if actType == SystemData.UserAction.TYPE_SPEECH_USER_COMMAND and UserActionSpeechGetText then
				local okSp, rawSp = pcall(UserActionSpeechGetText, hotbarId, itemIndex, subIndex)
				if okSp and rawSp then
					spStr = (Artemis and Artemis.S and Artemis.S(rawSp)) or WStringToString(rawSp)
				end
			end
			local resolvedData = nil
			if Artemis and Artemis.SmartTarget and Artemis.SmartTarget.InspectSlot then
				local stInfo = Artemis.SmartTarget.InspectSlot(hotbarId, itemIndex, subIndex)
				if stInfo and stInfo.actionId and ActionsWindow.ActionData then
					resolvedData = ActionsWindow.ActionData[stInfo.actionId]
				end
			end
			if not resolvedData and spStr and string.find(string.lower(spStr), "autotarget.toggle", 1, true) and ActionsWindow.ActionData then
				resolvedData = ActionsWindow.ActionData[5702]
			end
			-- BUG-287: Auto-heal legacy Smart Vendor Search slots (old ID 5752 / icon 5006) to Action 5755 (icon 890081)
			if not resolvedData and spStr and string.find(string.lower(spStr), "vendorsearch.toggle", 1, true) and ActionsWindow.ActionData then
				resolvedData = ActionsWindow.ActionData[5755]
			end
			if not resolvedData and ActionsWindow.ResolveActionData then
				resolvedData = ActionsWindow.ResolveActionData(actType, numId, spStr)
			end
			if not resolvedData and numId >= 5000 and ActionsWindow.GetActionDataForID then
				resolvedData = ActionsWindow.GetActionDataForID(numId)
			end
			-- R-01-95: Auto-heal empty speech text on custom command slots (e.g., Action 5704 AFK Toggle)
			local isTargetPicker = (numId == 5207
				or (numId >= 5500 and numId < 5600)
				or (numId >= 5600 and numId < 5700)
				or (numId >= 5800 and numId < 5900)
				or numId == 5156
				or numId == 5736)
			if actType == SystemData.UserAction.TYPE_SPEECH_USER_COMMAND
				and numId >= 5000
				and not isTargetPicker
				and (spStr == nil or string.gsub(spStr, "^%s*(.-)%s*$", "%1") == "")
				and resolvedData and resolvedData.callback and resolvedData.callback ~= L""
				and UserActionSpeechSetText then
				pcall(UserActionSpeechSetText, hotbarId, itemIndex, subIndex, resolvedData.callback)
			end
			local catIcon = resolvedData and tonumber(resolvedData.iconId) or 0
			if catIcon > 0 and catIcon ~= numIcon then
				iconId = catIcon
				if UserActionSetIconId then
					pcall(UserActionSetIconId, hotbarId, itemIndex, subIndex, catIcon)
				end
			end
		elseif actType == SystemData.UserAction.TYPE_SPEECH_USER_COMMAND
			and (numIcon == 890045 or numIcon == 860005)
			and UserActionSpeechGetText
		then
			-- BUG-406: Pinpoint legacy icon migration for old < 4000 saved slots (5757 NinjaBeltCrafter / 5780 Party Dock)
			local okSp, rawSp = pcall(UserActionSpeechGetText, hotbarId, itemIndex, subIndex)
			if okSp and rawSp and rawSp ~= L"" then
				local spLow = string.lower((Artemis and Artemis.S and Artemis.S(rawSp)) or WStringToString(rawSp) or "")
				local migratedIcon = 0
				if numIcon == 890045 and string.find(spLow, "ninjabeltcrafter.togglewindow", 1, true) then
					migratedIcon = 890085
				elseif numIcon == 860005 and string.find(spLow, "actions.togglepartywindow", 1, true) then
					migratedIcon = 890086
				end
				if migratedIcon > 0 then
					iconId = migratedIcon
					if UserActionSetIconId then
						pcall(UserActionSetIconId, hotbarId, itemIndex, subIndex, migratedIcon)
					end
				end
			end
		end
	end

	HotbarSystem.PlayerStatsElements[element] = (actType == SystemData.UserAction.TYPE_PLAYER_STATS) and actId or nil

	if actType == SystemData.UserAction.TYPE_USE_ITEM
		or actType == SystemData.UserAction.TYPE_USE_OBJECTTYPE
		or actId == 5011 then
		if actId and actId ~= 0 then
			if HotbarSystem.ObjectSlots[actId] == nil then
				HotbarSystem.ObjectSlots[actId] = {}
				HotbarSystem.ObjectSlotsSize[actId] = 0
			end
			if not HotbarSystem.ObjectSlots[actId][element] then
				HotbarSystem.ObjectSlotsSize[actId] = (HotbarSystem.ObjectSlotsSize[actId] or 0) + 1
			end
			HotbarSystem.ObjectSlots[actId][element] = {
				type = actType,
				iconId = iconId,
				hotbarId = hotbarId,
				itemIndex = itemIndex,
				subIndex = subIndex,
			}
		end
	elseif actType == SystemData.UserAction.TYPE_MACRO_REFERENCE then
		if actId and actId ~= 0 then
			if HotbarSystem.MacroReferenceSlots[actId] == nil then
				HotbarSystem.MacroReferenceSlots[actId] = {}
			end
			HotbarSystem.MacroReferenceSlots[actId][element] = {
				hotbarId = hotbarId,
				itemIndex = itemIndex,
				subIndex = subIndex,
			}
			local macroIndex = MacroSystemGetMacroIndexById(actId)
			if macroIndex and macroIndex > 0 then
				local mIcon = tonumber((UserActionGetIconId(SystemData.MacroSystem.STATIC_MACRO_ID, macroIndex, 0))) or 0
				if Artemis and Artemis.MacroStudio and Artemis.MacroStudio.GetEffectiveMacroIconId then
					local effIcon = tonumber(Artemis.MacroStudio.GetEffectiveMacroIconId(macroIndex)) or 0
					if effIcon > 0 then mIcon = effIcon end
				end
				if mIcon > 0 and mIcon ~= iconId then
					iconId = mIcon
					pcall(UserActionSetIconId, hotbarId, itemIndex, subIndex, mIcon)
				end
				disabled = not UserActionIsTargetModeCompat(SystemData.MacroSystem.STATIC_MACRO_ID, macroIndex, 0)
				-- BUG-014 / BUG-343: Pre-cache cooldown-eligible skill ID & Bushido/Ninjitsu SpecialMove spell ID inside macro slot
				local cachedSkillId = nil
				local cachedSpecialSpellId = nil
				if UserActionMacroGetNumActions and UserActionGetType and UserActionGetId then
					local nAct = tonumber(UserActionMacroGetNumActions(SystemData.MacroSystem.STATIC_MACRO_ID, macroIndex)) or 0
					for sub = 1, nAct do
						local subType = UserActionGetType(SystemData.MacroSystem.STATIC_MACRO_ID, macroIndex, sub)
						if subType == SystemData.UserAction.TYPE_SKILL then
							if not cachedSkillId and HotbarSystem.SKILL_COOLDOWN_INFO then
								local sId = tonumber((UserActionGetId(SystemData.MacroSystem.STATIC_MACRO_ID, macroIndex, sub)))
								if sId and HotbarSystem.SKILL_COOLDOWN_INFO[sId] then
									cachedSkillId = sId
								end
							end
						elseif subType == SystemData.UserAction.TYPE_SPELL then
							if not cachedSpecialSpellId then
								local spId = tonumber((UserActionGetId(SystemData.MacroSystem.STATIC_MACRO_ID, macroIndex, sub)))
								if spId and ((spId >= 401 and spId <= 406) or (spId >= 501 and spId <= 508)) then
									cachedSpecialSpellId = spId
								end
							end
						end
						if cachedSkillId and cachedSpecialSpellId then
							break
						end
					end
				end
				HotbarSystem.MacroSkillSlots[element] = cachedSkillId
				HotbarSystem.MacroSpellSlots[element] = cachedSpecialSpellId
			else
				HotbarSystem.MacroSkillSlots[element] = nil
				HotbarSystem.MacroSpellSlots[element] = nil
			end
		else
			HotbarSystem.MacroSkillSlots[element] = nil
			HotbarSystem.MacroSpellSlots[element] = nil
		end
	else
		HotbarSystem.MacroSkillSlots[element] = nil
		HotbarSystem.MacroSpellSlots[element] = nil
	end

	HotbarSystem.UpdateActionButton(element, actType, actId, iconId, disabled)
	HotbarSystem.UpdateTargetTypeIndicator(element, hotbarId, itemIndex, subIndex)
end

function HotbarSystem.UpdateActionButton(element, actType, actId, iconId, disabled)
	if not element or not DoesWindowNameExist(element) then return end

	HotbarSystem.ResetSlotBaseVisuals(element, true)
	if HotbarSystem._LastStatVal then HotbarSystem._LastStatVal[element] = nil end
	if HotbarSystem._SpecialState then HotbarSystem._SpecialState[element] = nil end
	if HotbarSystem._SpellSlotState then HotbarSystem._SpellSlotState[element] = nil end
	HotbarSystem.SetSlotFilter(element, "out_of_stock", false)

	local elementIcon   = element .. "SquareIcon"
	local elementHotkey = element .. "Hotkey"

	HotbarSystem.SetSlotAlert(element, false)
	if DoesWindowNameExist(element .. "Quantity") then
		LabelSetText(element .. "Quantity", L"")
	end
	if actType ~= SystemData.UserAction.TYPE_PLAYER_STATS then
		HotbarSystem.HidePlayerStatBadge(element)
	end

	-- 1. Item / ObjectType Slot
	if actType == SystemData.UserAction.TYPE_USE_ITEM or actType == SystemData.UserAction.TYPE_USE_OBJECTTYPE then
		local item = nil
		local playerHasItem = false
		local objType = 0
		local hueId = 0
		local hueTbl = nil
		local quantity = 0
		local realId = 0
		local realObj = nil

		local usedDropFallback = false
		if actType == SystemData.UserAction.TYPE_USE_ITEM then
			if HotbarSystem.RegisteredObjects[element] ~= actId or not WindowData.ObjectInfo[actId] then
				pcall(RegisterWindowData, WindowData.ObjectInfo.Type, actId)
				HotbarSystem.RegisteredObjects[element] = actId
			end
			item = WindowData.ObjectInfo[actId]
			realId = actId
			realObj = item
			playerHasItem = DoesPlayerHaveItem(actId)
			if item then
				objType = tonumber(item.objectType) or 0
				hueId = tonumber(item.hueId) or 0
				hueTbl = item.hue
				quantity = tonumber(item.quantity) or 1
			end
			-- If the item was just dropped from the cursor, DoesPlayerHaveItem(actId) may briefly be false for ~50-500ms
			if not playerHasItem and DragWindow and DragWindow.LastDraggedItem and DragWindow.LastDraggedItem.itemId == actId then
				playerHasItem = true
				usedDropFallback = true
				if objType == 0 then objType = tonumber(DragWindow.LastDraggedItem.objectType) or 0 end
				if hueId == 0 then hueId = tonumber(DragWindow.LastDraggedItem.hueId) or 0 end
				if not hueTbl then hueTbl = DragWindow.LastDraggedItem.hue end
				if quantity <= 0 then quantity = tonumber(DragWindow.LastDraggedItem.amount) or 1 end
			end
		else
			-- TYPE_USE_OBJECTTYPE (BUG-415: skip RegisterWindowData for id >= 2^31 to avoid cvttsd2si overflow leak)
			if actId > 0 and actId < 2147483648 then
				if HotbarSystem.RegisteredGenericObjectType[element] ~= actId or not WindowData.ObjectTypeQuantity[actId] then
					pcall(RegisterWindowData, WindowData.ObjectTypeQuantity.Type, actId)
					HotbarSystem.RegisteredGenericObjectType[element] = actId
				end
				item = WindowData.ObjectTypeQuantity[actId]
			else
				HotbarSystem.RegisteredGenericObjectType[element] = actId
				item = nil
			end
			if item then
				objType = tonumber(item.objectType) or 0
				hueId = tonumber(item.hueId) or 0
				if item.hue and ((tonumber(item.hue.r) or 0) > 0 or (tonumber(item.hue.g) or 0) > 0 or (tonumber(item.hue.b) or 0) > 0) then
					hueTbl = item.hue
				end
				quantity = tonumber(item.quantity) or 0
			end

			-- Also check actual instance in backpack via UserActionGetNextObjectId or preferred slot objectId for accurate hueId
			local cppNextId = (UserActionGetNextObjectId and UserActionGetNextObjectId(actId)) or 0
			realId = cppNextId
			if (not realId or realId <= 0) and HotbarSystem.GetSlotPreferredObjectId then
				local prefId = HotbarSystem.GetSlotPreferredObjectId(element)
				if prefId and prefId > 0 and DoesPlayerHaveItem and DoesPlayerHaveItem(prefId) then
					realId = prefId
				end
			end
			if realId and realId > 0 and WindowData and WindowData.ObjectInfo then
				local needUnreg = false
				if not WindowData.ObjectInfo[realId] and RegisterWindowData then
					pcall(RegisterWindowData, WindowData.ObjectInfo.Type, realId)
					needUnreg = true
				end
				realObj = WindowData.ObjectInfo[realId]
				if realObj then
					if objType == 0 and realObj.objectType and realObj.objectType > 0 then
						objType = tonumber(realObj.objectType) or objType
					end
					if realObj.hueId and realObj.hueId > 0 then
						hueId = tonumber(realObj.hueId) or hueId
					end
					if realObj.hue and ((tonumber(realObj.hue.r) or 0) > 0 or (tonumber(realObj.hue.g) or 0) > 0 or (tonumber(realObj.hue.b) or 0) > 0) then
						hueTbl = realObj.hue
					end
				end
				if needUnreg and UnregisterWindowData then
					pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, realId)
				end
			end

			local actObjTypePre, actHuePre = 0, 0
			if UserActionUseObjectTypeGetObjectTypeHue then
				local oType, oHue = UserActionUseObjectTypeGetObjectTypeHue(actId)
				actObjTypePre = tonumber(oType) or 0
				actHuePre     = tonumber(oHue) or 0
				if (objType == 0 or hueId == 0) and actObjTypePre > 0 then
					if objType == 0 then objType = actObjTypePre end
					if hueId == 0 and actHuePre > 0 then hueId = actHuePre end
					if item then
						item.objectType = objType
						if not item.hueId or item.hueId == 0 then
							item.hueId = hueId
						end
					end
				end
			end

			if quantity <= 0 and realId and realId > 0 and DoesPlayerHaveItem and DoesPlayerHaveItem(realId) then
				quantity = (realObj and tonumber(realObj.quantity)) or 1
			end
			-- Fallback scan across backpack & owned sub-bags when C++ ObjectTypeQuantity / UserActionGetNextObjectId returns 0
			-- (e.g. high-bit UseObjectType IDs where objectType >= 32768 or cross-hue Cursed Curio 45682)
			if (quantity <= 0 or not realId or realId <= 0) and HotbarSystem.FindBestMatchingObjectInBackpack then
				local bestOid, bestObj, _, totalQty = HotbarSystem.FindBestMatchingObjectInBackpack(element, actId, (objType > 0 and objType) or iconId, hueId, realId, realObj)
				if bestOid and bestOid > 0 then
					realId = bestOid
					if bestObj then
						realObj = bestObj
						if objType == 0 and tonumber(bestObj.objectType) and tonumber(bestObj.objectType) > 0 then
							objType = tonumber(bestObj.objectType)
						end
						if tonumber(bestObj.hueId) and tonumber(bestObj.hueId) > 0 then
							hueId = tonumber(bestObj.hueId)
						end
						if bestObj.hue and ((tonumber(bestObj.hue.r) or 0) > 0 or (tonumber(bestObj.hue.g) or 0) > 0 or (tonumber(bestObj.hue.b) or 0) > 0) then
							hueTbl = bestObj.hue
						end
					end
					if HotbarSystem.SetSlotPreferredObjectId then
						HotbarSystem.SetSlotPreferredObjectId(element, bestOid)
					end
					if quantity <= 0 then
						quantity = math.max(1, tonumber(totalQty) or (bestObj and tonumber(bestObj.quantity)) or 1)
					end
				end
			end

			-- BUG-415: Auto-rebind C++ TYPE_USE_OBJECTTYPE when C++ exact-hue lookup missed but a live matching item exists
			if (not cppNextId or cppNextId <= 0) and realId and realId > 0 and realObj then
				local bType = tonumber(realObj.objectType) or objType or 0
				local bHue  = (realObj.hueId ~= nil) and tonumber(realObj.hueId) or 0
				if bType > 0 and (bType ~= actObjTypePre or bHue ~= actHuePre)
					and (IsCursedCurioType(bType) or IsNinjaBeltType(bType) or IsFukiyaType(bType) or bType >= 32768)
				then
					local slotLocPre = (actId and HotbarSystem.ObjectSlots[actId]) and HotbarSystem.ObjectSlots[actId][element] or nil
					if slotLocPre and HotbarSystem.RebindUseObjectTypeSlot then
						local didRebind, newActId = HotbarSystem.RebindUseObjectTypeSlot(element, slotLocPre.hotbarId, slotLocPre.itemIndex, slotLocPre.subIndex or 0, bType, bHue, realId)
						if didRebind and newActId then
							actId = newActId
							objType = bType
							hueId = bHue
						end
					end
				end
			end

			-- If the item was just dropped from the cursor (quantity == 0 at 0ms while returning to backpack),
			-- use DragWindow.LastDraggedItem so it renders immediately in full color!
			if quantity <= 0 and DragWindow and DragWindow.LastDraggedItem then
				local lastDrag = DragWindow.LastDraggedItem
				if lastDrag.objectType and (objType == 0 or lastDrag.objectType == objType or lastDrag.objectType == iconId) then
					if objType == 0 then objType = tonumber(lastDrag.objectType) or 0 end
					if lastDrag.hueId and lastDrag.hueId > 0 then
						hueId = tonumber(lastDrag.hueId) or hueId
						if item then item.hueId = hueId end
					end
					if lastDrag.hue and ((tonumber(lastDrag.hue.r) or 0) > 0 or (tonumber(lastDrag.hue.g) or 0) > 0 or (tonumber(lastDrag.hue.b) or 0) > 0) then
						hueTbl = lastDrag.hue
					end
					quantity = tonumber(lastDrag.amount) or 1
					usedDropFallback = true
				end
			end

			playerHasItem = (quantity >= 1)
		end

		-- Fallback to iconId if objectType is not yet populated
		local metaType, metaHue = HotbarSystem.GetSlotItemMeta(element)
		if objType == 0 and metaType > 0 then
			objType = metaType
		end
		if objType == 0 and iconId and iconId > 0 then
			objType = iconId
		end
		if hueId == 0 and metaHue > 0 then
			hueId = metaHue
		end
		if objType > 0 or hueId > 0 then
			HotbarSystem.SetSlotItemMeta(element, objType, hueId, nil, nil)
		end

		-- If TYPE_USE_ITEM lost its specific objectId, check if a matching consumable/charged item exists in backpack
		if actType == SystemData.UserAction.TYPE_USE_ITEM and not playerHasItem and objType > 0 and objType ~= 8901 then
			local slotLocPre = (actId and HotbarSystem.ObjectSlots[actId]) and HotbarSystem.ObjectSlots[actId][element] or nil
			local bestOid, bestObj, bestInfo = HotbarSystem.FindBestMatchingObjectInBackpack(element, 0, objType, hueId, 0, nil)
			if bestOid and bestOid > 0 and bestOid ~= actId and bestInfo and not bestInfo.isContainer and not bestInfo.isEquipment then
				if slotLocPre and HotbarSystem.RebindUseItemSlot(element, slotLocPre.hotbarId, slotLocPre.itemIndex, slotLocPre.subIndex or 0, bestOid, objType, hueId) then
					actId = bestOid
					realId = bestOid
					realObj = bestObj
					item = bestObj
					playerHasItem = true
					if bestObj then
						hueId = tonumber(bestObj.hueId) or hueId
						hueTbl = bestObj.hue or hueTbl
						quantity = tonumber(bestObj.quantity) or 1
					end
				end
			end
		end

		-- Always draw the item icon if objType or iconId is known!
		local drawQty = (playerHasItem and quantity and quantity > 0) and quantity or nil
		if objType and objType > 0 then
			HotbarSystem.RenderTileArtOnSlot(elementIcon, objType, hueId, hueTbl, drawQty)
			HotbarSystem.ReferencedTextures[element] = objType
		end

		local slotLoc = (actId and HotbarSystem.ObjectSlots[actId]) and HotbarSystem.ObjectSlots[actId][element] or nil
		if slotLoc then
			local vType = (EquipmentData and EquipmentData.ResolveVisualTileArtId and EquipmentData.ResolveVisualTileArtId(objType, drawQty)) or objType
			slotLoc.lastHasItem = playerHasItem
			if objType and objType > 0 then
				slotLoc.lastObjType = objType
			end
			if hueId and hueId > 0 then
				slotLoc.lastHueId = hueId
			end
			slotLoc.lastVisualType = vType
			if usedDropFallback then
				local now = (Interface and Interface.TimeSinceLogin) or 0
				slotLoc.dropGraceUntil = now + 1.2
			end
		end

		if playerHasItem then
			WindowSetTintColor(elementIcon, 255, 255, 255)
			WindowSetAlpha(elementIcon, 1.0)
			HotbarSystem.SetSlotFilter(element, "out_of_stock", false)

			local qtyLabel, isEquip, effNum, isCharge = HotbarSystem.ResolveSlotQuantityLabel(
				element, actType, actId, quantity, objType, hueId, realId, realObj
			)
			ApplySlotQuantityVisual(element, qtyLabel, isCharge, effNum)
			if slotLoc then
				slotLoc.lastQtyText = qtyLabel or L""
				slotLoc.lastIsCharge = (isCharge == true)
			end

			local alertVal = (effNum ~= nil) and effNum or quantity
			if not isEquip and alertVal > 0 and alertVal < 20 and Interface and Interface.LoadBoolean and Interface.LoadBoolean(element .. "EnableAlert", false) then
				local alpha = math.min(0.48, math.max(0.18, (1.0 - (alertVal / 20)) * 0.48))
				HotbarSystem.SetSlotAlert(element, true, 255, 55, 55, alpha)
			end
		else
			-- Out of stock: dim the icon cleanly via filter while keeping hotkey active
			if DoesWindowNameExist(elementIcon) then
				WindowSetTintColor(elementIcon, 115, 115, 115)
			end
			HotbarSystem.SetSlotFilter(element, "out_of_stock", true)
			if slotLoc then
				slotLoc.lastQtyText = L""
			end
		end

	-- 2. Weapon Ability Slot
	elseif actType == SystemData.UserAction.TYPE_WEAPON_ABILITY then
		if EquipmentData and EquipmentData.RegisterWeaponAbilitySlot then
			EquipmentData.RegisterWeaponAbilitySlot(element, actId)
		end
		if actId then
			HotbarSystem.Specials[actId] = HotbarSystem.Specials[actId] or {}
			HotbarSystem.Specials[actId][element] = element
		end

	-- 2b. Player Stat Slot (Custom 3D Artemis Stat Icons + Live Value Overlay)
	elseif actType == SystemData.UserAction.TYPE_PLAYER_STATS then
		HotbarSystem.SetCustomStatIcon(element, actId, iconId, false)

	-- 3. Spell / Skill / Action / Macro Slot
	else
		local macroCustomTile = nil
		if (actType == SystemData.UserAction.TYPE_MACRO_REFERENCE or actType == SystemData.UserAction.TYPE_MACRO)
			and Artemis and Artemis.MacroStudio and Artemis.MacroStudio.GetCustomTileArt then
			macroCustomTile = Artemis.MacroStudio.GetCustomTileArt(actId)
		end
		if macroCustomTile and (tonumber(macroCustomTile.objectType) or 0) > 0 and DoesWindowNameExist(elementIcon) then
			HotbarSystem.ResetSlotBaseVisuals(element, true)
			HotbarSystem.RenderTileArtOnSlot(elementIcon, tonumber(macroCustomTile.objectType), tonumber(macroCustomTile.hueId) or 0, nil, nil)
			WindowSetTintColor(elementIcon, 255, 255, 255)
			WindowSetAlpha(elementIcon, 1.0)
			WindowSetShowing(elementIcon, true)
		else
			HotbarSystem.SetHotbarIcon(element, iconId)
		end
		if actType == SystemData.UserAction.TYPE_SPELL then
			HotbarSystem.RegisterSpellIcon(element, actId)
		else
			local macroSpId = HotbarSystem.MacroSpellSlots[element]
			if macroSpId and HotbarSystem.HighlightedSpells[macroSpId] then
				ApplySpellHighlightVisual(element, true)
			end
		end
		if actId == 5011 or iconId == 860011 then
			local bpId = HotbarSystem.GetPlayerBackpackId()
			local cnt = HotbarSystem.GetContainerItemCount(bpId)
			if cnt ~= nil then
				LabelSetText(element .. "Quantity", Knumber(cnt))
			else
				LabelSetText(element .. "Quantity", L"")
			end
		end
	end

	-- Track Spell / Skill / Virtue / SpecialActions for fast-tick updates
	if actType == SystemData.UserAction.TYPE_SPELL and actId then
		HotbarSystem.Spells[actId] = HotbarSystem.Spells[actId] or {}
		HotbarSystem.Spells[actId][element] = element
	elseif actType == SystemData.UserAction.TYPE_SKILL and actId then
		HotbarSystem.Skills[actId] = HotbarSystem.Skills[actId] or {}
		HotbarSystem.Skills[actId][element] = element
	elseif actType == SystemData.UserAction.TYPE_INVOKE_VIRTUE and actId then
		HotbarSystem.Virtues[actId] = HotbarSystem.Virtues[actId] or {}
		HotbarSystem.Virtues[actId][element] = element
	end

	-- R-01-95: Never overwrite custom action IDs (>= 4000, e.g., 5704 AFK / 5705 / 5750..5752 / 5117 / 5118) with generic type ID 57
	if ActionsWindow and ActionsWindow.isAction and ActionsWindow.isAction(actType) and (tonumber(actId) or 0) < 4000 then
		actId = ActionsWindow.GetIdByType(actType) or actId
	end

	-- BUG-287: Guard legacy Smart Vendor Search slots (old Action ID 5752) against OneOnReferee (5752) misidentification
	local isLegacyVendorSearch5752 = (actId == 5752
		and Artemis and Artemis.VendorSearch and Artemis.VendorSearch.IsVendorSearchSlot
		and Artemis.VendorSearch.IsVendorSearchSlot(hotbarId, itemIndex, subIndex))

	-- BUG-334: Built-in zero-id actions (War Mode / Always Run / Bandage) normalize to their canonical SpecialActions IDs
	local isBandageSelf = (actType == SystemData.UserAction.TYPE_BANDAGE_SELF)
	local isBandageTgt  = (actType == SystemData.UserAction.TYPE_BANDAGE_SELECTED_TARGET)
	local isToggleWar   = (actType == SystemData.UserAction.TYPE_TOGGLE_WAR_MODE)
	local isToggleRun   = (actType == SystemData.UserAction.TYPE_TOGGLE_ALWAYS_RUN)

	local isLegacyRenderBench5760 = false
	if actId == 5760 and UserActionSpeechGetText then
		local okRb, spRb = pcall(UserActionSpeechGetText, hotbarId, itemIndex, subIndex)
		if okRb and spRb and spRb ~= L"" and string.find(tostring(spRb), "RenderBench", 1, true) then
			isLegacyRenderBench5760 = true
		end
	end

	-- BUG-642: Detect 2-step Bandage runner macros (5760 / 5761) so SpecialActions tracks 7s bandage cooldown
	local bandRunnerAid = HotbarSystem.GetBandageRunnerActionId and HotbarSystem.GetBandageRunnerActionId(hotbarId, itemIndex, subIndex) or nil

	if isBandageSelf
		or isBandageTgt
		or (actId == 5760 and not isLegacyRenderBench5760)
		or actId == 5761
		or bandRunnerAid == 5760
		or bandRunnerAid == 5761
		or actId == 5117
		or actId == 5118
		or actId == 5702
		or actId == 5704
		or actId == 5705
		or (Artemis and Artemis.AutoTarget and Artemis.AutoTarget.IsAutoTargetSlot and Artemis.AutoTarget.IsAutoTargetSlot(hotbarId, itemIndex, subIndex))
		or actId == 5750
		or (Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.IsTreasureHuntSlot and Artemis.TreasureHuntNavi.IsTreasureHuntSlot(hotbarId, itemIndex, subIndex))
		or actId == 5751
		or (actId == 5752 and not isLegacyVendorSearch5752)
		or isToggleWar
		or isToggleRun then
		local regSpecialId = actId
		if isToggleWar then
			regSpecialId = 3
		elseif isToggleRun then
			regSpecialId = 83
		elseif isBandageSelf then
			regSpecialId = 86
		elseif isBandageTgt then
			regSpecialId = 87
		elseif bandRunnerAid == 5760 or bandRunnerAid == 5761 then
			regSpecialId = bandRunnerAid
		elseif regSpecialId ~= 5702 and Artemis and Artemis.AutoTarget and Artemis.AutoTarget.IsAutoTargetSlot and Artemis.AutoTarget.IsAutoTargetSlot(hotbarId, itemIndex, subIndex) then
			regSpecialId = 5702
		elseif regSpecialId ~= 5750 and Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.IsTreasureHuntSlot and Artemis.TreasureHuntNavi.IsTreasureHuntSlot(hotbarId, itemIndex, subIndex) then
			regSpecialId = 5750
		end
		HotbarSystem.SpecialActions[regSpecialId] = HotbarSystem.SpecialActions[regSpecialId] or {}
		HotbarSystem.SpecialActions[regSpecialId][element] = element
		if regSpecialId == 3 and WindowData and WindowData.PlayerStatus then
			HotbarSystem.SetSlotAlert(element, WindowData.PlayerStatus.InWarMode == true, 255, 55, 55, 0.38)
		elseif regSpecialId == 83 and SystemData and SystemData.Settings and SystemData.Settings.GameOptions then
			HotbarSystem.SetSlotAlert(element, SystemData.Settings.GameOptions.alwaysRun == true, 56, 189, 248, 0.30)
		elseif regSpecialId == 5702 and Artemis and Artemis.AutoTarget and Artemis.AutoTarget.UpdateHotbarSlots then
			pcall(Artemis.AutoTarget.UpdateHotbarSlots)
		elseif regSpecialId == 5704 and Artemis and Artemis.AFK and Artemis.AFK.UpdateHotbarSlots then
			pcall(Artemis.AFK.UpdateHotbarSlots)
		elseif regSpecialId == 5750 and Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.SyncHotbarHighlights then
			pcall(Artemis.TreasureHuntNavi.SyncHotbarHighlights)
		elseif (actId == 5751 or (actId == 5752 and not isLegacyVendorSearch5752)) and Artemis and Artemis.OneOnReferee and Artemis.OneOnReferee.SyncHotbarHighlights then
			pcall(Artemis.OneOnReferee.SyncHotbarHighlights)
		end
	end

	-- Never block C++ keyboard hotkeys
	if DoesWindowNameExist(element .. "Disabled") then
		WindowSetShowing(element .. "Disabled", false)
	end
	ButtonSetDisabledFlag(element, false)

	if actType == SystemData.UserAction.TYPE_PLAYER_STATS then
		HotbarSystem.UpdatePlayerStatLabel(element, actId)
	end
end

function HotbarSystem.SetHotbarIcon(element, iconId)
	if not element or not DoesWindowNameExist(element) then return end
	HotbarSystem.ResetSlotBaseVisuals(element, (iconId ~= nil and iconId > 0))

	local elementIcon = element .. "SquareIcon"
	if iconId ~= nil and iconId > 0 and DoesWindowNameExist(elementIcon) then
		local texture, x, y = GetIconData(iconId)
		if texture and texture ~= "" then
			DynamicImageSetCustomShader(elementIcon, "UOSpriteUIShader", { 0, 0 })
			DynamicImageSetTextureDimensions(elementIcon, 42, 42)
			WindowSetDimensions(elementIcon, 42, 42)
			DynamicImageSetTexture(elementIcon, texture, x, y)
			DynamicImageSetTextureScale(elementIcon, 0.65625)
			WindowSetTintColor(elementIcon, 255, 255, 255)
			WindowSetAlpha(elementIcon, 1.0)
			WindowSetShowing(elementIcon, true)
		end
	end

	if DoesWindowNameExist(element .. "StatsTop") then
		LabelSetTextColor(element .. "StatsTop", 255, 255, 255)
		LabelSetTextColor(element .. "StatsBottom", 255, 255, 255)
		LabelSetTextColor(element .. "Stats", 255, 255, 255)
	end
end

function HotbarSystem.VirtueSlotKey(hotbarId, itemIndex, subIndex)
	return string.format("HotbarVirtueTgt_%d_%d_%d", tonumber(hotbarId) or 0, tonumber(itemIndex) or 0, tonumber(subIndex) or 0)
end

function HotbarSystem.HasTargetTypeSupport(hotbarId, itemIndex, subIndex)
	subIndex = subIndex or 0
	if UserActionHasTargetType and UserActionHasTargetType(hotbarId, itemIndex, subIndex) then
		return true
	end
	local actType = UserActionGetType and UserActionGetType(hotbarId, itemIndex, subIndex)
	if SystemData and SystemData.UserAction and actType == SystemData.UserAction.TYPE_INVOKE_VIRTUE then
		return true
	end
	return false
end

function HotbarSystem.GetEffectiveTargetType(hotbarId, itemIndex, subIndex)
	subIndex = subIndex or 0
	if UserActionHasTargetType and UserActionHasTargetType(hotbarId, itemIndex, subIndex) then
		return tonumber(UserActionGetTargetType(hotbarId, itemIndex, subIndex)) or 0
	end
	local actType = UserActionGetType and UserActionGetType(hotbarId, itemIndex, subIndex)
	if SystemData and SystemData.UserAction and actType == SystemData.UserAction.TYPE_INVOKE_VIRTUE then
		local k = HotbarSystem.VirtueSlotKey(hotbarId, itemIndex, subIndex)
		local defT = (SystemData.Hotbar and SystemData.Hotbar.TargetType and SystemData.Hotbar.TargetType.TARGETTYPE_CURSOR) or 2
		local saved = Interface and Interface.LoadNumber and Interface.LoadNumber(k .. "_Type", nil)
		if saved ~= nil and tonumber(saved) and tonumber(saved) >= 0 then
			return tonumber(saved)
		end
		return defT
	end
	return 0
end

function HotbarSystem.SetEffectiveTargetType(hotbarId, itemIndex, subIndex, targetType)
	subIndex = subIndex or 0
	targetType = tonumber(targetType) or 0
	if UserActionHasTargetType and UserActionHasTargetType(hotbarId, itemIndex, subIndex) and UserActionSetTargetType then
		UserActionSetTargetType(hotbarId, itemIndex, subIndex, targetType)
	end
	local actType = UserActionGetType and UserActionGetType(hotbarId, itemIndex, subIndex)
	if SystemData and SystemData.UserAction and actType == SystemData.UserAction.TYPE_INVOKE_VIRTUE then
		local k = HotbarSystem.VirtueSlotKey(hotbarId, itemIndex, subIndex)
		if Interface and Interface.SaveNumber then
			Interface.SaveNumber(k .. "_Type", targetType)
		end
	end
end

function HotbarSystem.GetEffectiveTargetId(hotbarId, itemIndex, subIndex)
	subIndex = subIndex or 0
	if UserActionHasTargetType and UserActionHasTargetType(hotbarId, itemIndex, subIndex) and UserActionGetTargetId then
		return tonumber(UserActionGetTargetId(hotbarId, itemIndex, subIndex)) or 0
	end
	local actType = UserActionGetType and UserActionGetType(hotbarId, itemIndex, subIndex)
	if SystemData and SystemData.UserAction and actType == SystemData.UserAction.TYPE_INVOKE_VIRTUE then
		local k = HotbarSystem.VirtueSlotKey(hotbarId, itemIndex, subIndex)
		return (Interface and Interface.LoadNumber and tonumber(Interface.LoadNumber(k .. "_Id", 0))) or 0
	end
	return 0
end

function HotbarSystem.SetEffectiveTargetId(hotbarId, itemIndex, subIndex, objectId)
	subIndex = subIndex or 0
	objectId = tonumber(objectId) or 0
	if UserActionHasTargetType and UserActionHasTargetType(hotbarId, itemIndex, subIndex) and UserActionSetTargetId then
		UserActionSetTargetId(hotbarId, itemIndex, subIndex, objectId)
	end
	local actType = UserActionGetType and UserActionGetType(hotbarId, itemIndex, subIndex)
	if SystemData and SystemData.UserAction and actType == SystemData.UserAction.TYPE_INVOKE_VIRTUE then
		local k = HotbarSystem.VirtueSlotKey(hotbarId, itemIndex, subIndex)
		if Interface and Interface.SaveNumber then
			Interface.SaveNumber(k .. "_Id", objectId)
		end
	end
end

function HotbarSystem.ArmVirtueAutoTarget(targetType, targetId, virtueId)
	local TT = SystemData and SystemData.Hotbar and SystemData.Hotbar.TargetType
	if not TT then return end
	targetType = tonumber(targetType) or TT.TARGETTYPE_CURSOR
	if targetType == TT.TARGETTYPE_CURSOR then
		HotbarSystem._PendingVirtueTarget = nil
		return
	end
	local nowClock = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	HotbarSystem._PendingVirtueTarget = {
		targetType = targetType,
		targetId   = tonumber(targetId) or 0,
		virtueId   = tonumber(virtueId) or 0,
		armedAt    = nowClock,
		expireAt   = nowClock + 1.8,
		applied    = false,
	}
end

function HotbarSystem.NotifyVirtueSlotUsed(hotbarId, itemIndex, subIndex)
	subIndex = subIndex or 0
	local actType = UserActionGetType and UserActionGetType(hotbarId, itemIndex, subIndex)
	if not (SystemData and SystemData.UserAction and actType == SystemData.UserAction.TYPE_INVOKE_VIRTUE) then
		return
	end
	local actId   = UserActionGetId and tonumber((UserActionGetId(hotbarId, itemIndex, subIndex))) or 0
	local tgtType = HotbarSystem.GetEffectiveTargetType(hotbarId, itemIndex, subIndex)
	local tgtId   = HotbarSystem.GetEffectiveTargetId(hotbarId, itemIndex, subIndex)
	HotbarSystem.ArmVirtueAutoTarget(tgtType, tgtId, actId)
end

function HotbarSystem.OnVirtueUseRequest()
	local nowClock = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local cur = HotbarSystem._PendingVirtueTarget
	if cur and not cur.applied and nowClock <= (cur.expireAt or 0) and (nowClock - (cur.armedAt or 0)) <= 0.35 then
		return
	end
	local virtueId = (GameData and GameData.UseRequests and tonumber(GameData.UseRequests.UseVirtue)) or 0
	local TT = SystemData and SystemData.Hotbar and SystemData.Hotbar.TargetType
	if not TT then return end

	-- 1. Check registered hotbar slots for this virtueId
	local function CheckVirtueSlotMap(vMap)
		if type(vMap) ~= "table" then return false end
		for element, _ in pairs(vMap) do
			local fnd = element and string.find(element, "Button")
			if fnd then
				local hId = tonumber(string.sub(element, 7, fnd - 1))
				local iIdx = tonumber(string.sub(element, fnd + 6))
				if hId and iIdx then
					local tType = HotbarSystem.GetEffectiveTargetType(hId, iIdx, 0)
					if tType ~= TT.TARGETTYPE_CURSOR then
						local tId = HotbarSystem.GetEffectiveTargetId(hId, iIdx, 0)
						HotbarSystem.ArmVirtueAutoTarget(tType, tId, virtueId)
						return true
					end
				end
			end
		end
		return false
	end

	if virtueId > 0 and HotbarSystem.Virtues and HotbarSystem.Virtues[virtueId] then
		if CheckVirtueSlotMap(HotbarSystem.Virtues[virtueId]) then return end
	else
		for _, vMap in pairs(HotbarSystem.Virtues or {}) do
			if CheckVirtueSlotMap(vMap) then return end
		end
	end

	-- 2. Check macros containing TYPE_INVOKE_VIRTUE
	if Artemis and Artemis.MacroStudio and Artemis.MacroStudio.DocsById then
		for _, doc in pairs(Artemis.MacroStudio.DocsById) do
			if doc and doc.nodes then
				for i = 1, #doc.nodes do
					local n = doc.nodes[i]
					if n and n.kind == "action" and n.actType == SystemData.UserAction.TYPE_INVOKE_VIRTUE then
						if virtueId <= 0 or tonumber(n.actId) == virtueId then
							local tType = tonumber(n.targetType) or TT.TARGETTYPE_CURSOR
							if tType ~= TT.TARGETTYPE_CURSOR then
								HotbarSystem.ArmVirtueAutoTarget(tType, tonumber(n.targetId) or 0, virtueId)
								return
							end
						end
					end
				end
			end
		end
	end
end

function HotbarSystem.ProcessPendingVirtueTarget(nowClock)
	local req = HotbarSystem._PendingVirtueTarget
	if not req then return end
	nowClock = nowClock or ((Interface and tonumber(Interface.TimeSinceLogin)) or 0)
	if req.applied or nowClock > (req.expireAt or 0) then
		HotbarSystem._PendingVirtueTarget = nil
		return
	end
	if not (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) then
		return
	end
	local TT = SystemData and SystemData.Hotbar and SystemData.Hotbar.TargetType
	if not TT or not HandleSingleLeftClkTarget then
		HotbarSystem._PendingVirtueTarget = nil
		return
	end
	local targetObjId = 0
	if req.targetType == TT.TARGETTYPE_SELF then
		targetObjId = (WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	elseif req.targetType == TT.TARGETTYPE_CURRENT then
		targetObjId = (WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId)) or 0
	elseif req.targetType == TT.TARGETTYPE_OBJECT_ID then
		targetObjId = tonumber(req.targetId) or 0
	end
	req.applied = true
	HotbarSystem._PendingVirtueTarget = nil
	if targetObjId > 0 then
		pcall(HandleSingleLeftClkTarget, targetObjId)
	end
end

function HotbarSystem.UpdateTargetTypeIndicator(element, hotbarId, itemIndex, subIndex)
	if not element or not DoesWindowNameExist(element) then return end
	local elementOverlay = element .. "Overlay"
	if not DoesWindowNameExist(elementOverlay) then return end

	subIndex = subIndex or 0
	local actType = UserActionGetType(hotbarId, itemIndex, subIndex)
	local idC     = UserActionGetId(hotbarId, itemIndex, subIndex)
	local notarget = false

	if actType == SystemData.UserAction.TYPE_SPELL and SpellsInfo and SpellsInfo.SpellsData then
		for _, value in pairs(SpellsInfo.SpellsData) do
			if value.id == idC then
				notarget = value.notarget
				break
			end
		end
	elseif actType == SystemData.UserAction.TYPE_SKILL and (idC == 46 or idC == 32 or idC == 56 or idC == 38 or idC == 21 or idC == 47) then
		notarget = true
	end

	local tintColor = HotbarSystem.TargetTypeTintColors[TT_NONE]
	-- BUG-617 / BUG-642: Show target-type indicator on 5767/5768 Ninja runner & 5760/5761 Bandage runner slots
	local ninjaAid = HotbarSystem.GetNinjaRunnerActionId and HotbarSystem.GetNinjaRunnerActionId(hotbarId, itemIndex, subIndex) or nil
	local bandAid = (not ninjaAid and HotbarSystem.GetBandageRunnerActionId) and HotbarSystem.GetBandageRunnerActionId(hotbarId, itemIndex, subIndex) or nil
	if ninjaAid == 5767 or ninjaAid == 5768 then
		local nMode = (HotbarSystem.GetNinjaRunnerTargetMode and HotbarSystem.GetNinjaRunnerTargetMode(hotbarId, itemIndex, subIndex)) or "current"
		local nTT = (nMode == "cursor") and TT_CURSOR or TT_CURRENT
		tintColor = HotbarSystem.TargetTypeTintColors[nTT] or tintColor
	elseif bandAid == 5760 then
		tintColor = HotbarSystem.TargetTypeTintColors[TT_SELF] or tintColor
	elseif bandAid == 5761 then
		local bMode = (HotbarSystem.GetBandageRunnerConfig and HotbarSystem.GetBandageRunnerConfig(hotbarId, itemIndex, subIndex)) or "current"
		local bTT = TT_CURRENT
		if bMode == "cursor" then
			bTT = TT_CURSOR
		elseif bMode == "stored" then
			bTT = TT_OBJECT_ID
		elseif bMode == "self" then
			bTT = TT_SELF
		end
		tintColor = HotbarSystem.TargetTypeTintColors[bTT] or tintColor
	elseif HotbarSystem.HasTargetTypeSupport(hotbarId, itemIndex, subIndex)
		and SystemData.Settings.GameOptions.legacyTargeting == false
		and not notarget then
		local targetType = HotbarSystem.GetEffectiveTargetType(hotbarId, itemIndex, subIndex)
		tintColor = HotbarSystem.TargetTypeTintColors[targetType] or tintColor
	end

	WindowSetTintColor(elementOverlay, tintColor[1], tintColor[2], tintColor[3])
end

function HotbarSystem.ClearActionIcon(element, hotbarId, itemIndex, subIndex, bUnregister)
	if Interface and Interface.IsShuttingDown then return end
	if not element or not DoesWindowNameExist(element) then return end
	local elementIcon = element .. "SquareIcon"

	HotbarSystem.ResetSlotBaseVisuals(element, false)
	HotbarSystem.ClearAllSlotFilters(element)

	local id = UserActionGetId(hotbarId, itemIndex, subIndex or 0)
	if id then
		if HotbarSystem.Spells[id] then HotbarSystem.Spells[id][element] = nil end
		if HotbarSystem.Skills[id] then HotbarSystem.Skills[id][element] = nil end
		if HotbarSystem.Specials[id] then HotbarSystem.Specials[id][element] = nil end
		if HotbarSystem.Virtues[id] then HotbarSystem.Virtues[id][element] = nil end
		if HotbarSystem.SpecialActions[id] then HotbarSystem.SpecialActions[id][element] = nil end
	end
	-- BUG-334: Also purge normalized SpecialActions entries (3/83/86/87/5702/5750) when clearing actId == 0 or custom slots
	if type(HotbarSystem.SpecialActions) == "table" then
		for _, tbl in pairs(HotbarSystem.SpecialActions) do
			if type(tbl) == "table" then
				tbl[element] = nil
			end
		end
	end

	if DoesWindowNameExist(element .. "Cooldown") then
		DestroyWindow(element .. "Cooldown")
	end
	if DoesWindowNameExist(element .. "FilterCooldown") then
		WindowSetShowing(element .. "FilterCooldown", false)
	end
	if DoesWindowNameExist(element .. "BandageTime") then
		LabelSetText(element .. "BandageTime", L"")
	end
	if DoesWindowNameExist(element .. "Hotkey") then
		WindowSetShowing(element .. "Hotkey", true)
	end
	HotbarSystem._CooldownVisualState[element] = nil
	if HotbarSystem._LastStatVal then HotbarSystem._LastStatVal[element] = nil end
	if HotbarSystem._SpecialState then HotbarSystem._SpecialState[element] = nil end
	if HotbarSystem._SpellSlotState then HotbarSystem._SpellSlotState[element] = nil end
	if Artemis and Artemis.AutoTarget and Artemis.AutoTarget.InvalidateRangeSyncCache and hotbarId and itemIndex then
		Artemis.AutoTarget.InvalidateRangeSyncCache(hotbarId, itemIndex)
	end
	HotbarSystem.MacroSkillSlots[element] = nil
	HotbarSystem.MacroSpellSlots[element] = nil

	if DoesWindowNameExist(elementIcon) then
		DynamicImageSetTextureDimensions(elementIcon, 42, 42)
		WindowSetDimensions(elementIcon, 42, 42)
		DynamicImageSetTexture(elementIcon, "", 0, 0)
		DynamicImageSetTextureScale(elementIcon, 0.65625)
		WindowSetTintColor(elementIcon, 255, 255, 255)
		WindowSetAlpha(elementIcon, 1.0)
	end

	if DoesWindowNameExist(element .. "Quantity") then
		LabelSetText(element .. "Quantity", L"")
	end
	if DoesWindowNameExist(element .. "Disabled") then
		WindowSetShowing(element .. "Disabled", false)
	end
	HotbarSystem.SetSlotAlert(element, false)
	ButtonSetDisabledFlag(element, false)

	local tintColor = HotbarSystem.TargetTypeTintColors[TT_NONE]
	if DoesWindowNameExist(element .. "Overlay") then
		WindowSetTintColor(element .. "Overlay", tintColor[1], tintColor[2], tintColor[3])
	end

	HotbarSystem.HidePlayerStatBadge(element)

	HotbarSystem.PlayerStatsElements[element] = nil
	if HotbarSystem.ObjectSlots[5011] then
		HotbarSystem.ObjectSlots[5011][element] = nil
	end

	if bUnregister then
		for itemId, elements in pairs(HotbarSystem.MacroReferenceSlots) do
			elements[element] = nil
			if next(elements) == nil then
				HotbarSystem.MacroReferenceSlots[itemId] = nil
			end
		end

		if EquipmentData and EquipmentData.UnregisterWeaponAbilitySlot then
			EquipmentData.UnregisterWeaponAbilitySlot(element)
		end
		HotbarSystem.UnregisterSpellIcon(element)

		if HotbarSystem.RegisteredObjects[element] ~= nil then
			local itemId = HotbarSystem.RegisteredObjects[element]
			if HotbarSystem.ObjectSlots[itemId] ~= nil then
				HotbarSystem.ObjectSlots[itemId][element] = nil
				if HotbarSystem.ObjectSlotsSize[itemId] == 1 or next(HotbarSystem.ObjectSlots[itemId]) == nil then
					HotbarSystem.ObjectSlots[itemId] = nil
				end
				if HotbarSystem.ObjectSlotsSize[itemId] then
					HotbarSystem.ObjectSlotsSize[itemId] = math.max(0, HotbarSystem.ObjectSlotsSize[itemId] - 1)
				end
			end
			if HotbarSystem.ObjectSlots[itemId] == nil
				and not (PaperdollWindow and PaperdollWindow.RegisteredSlotObjects and PaperdollWindow.RegisteredSlotObjects[itemId])
				and not (Interface and Interface.BackPackItems and Interface.BackPackItems[itemId]) then
				pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, itemId)
			end
			HotbarSystem.RegisteredObjects[element] = nil
		end

		if HotbarSystem.RegisteredGenericObjectType[element] ~= nil then
			local itemId = HotbarSystem.RegisteredGenericObjectType[element]
			HotbarSystem.UpdateQuantityForOneSlot(element)
			if HotbarSystem.ObjectSlots[itemId] ~= nil then
				HotbarSystem.ObjectSlots[itemId][element] = nil
				if HotbarSystem.ObjectSlotsSize[itemId] == 1 or next(HotbarSystem.ObjectSlots[itemId]) == nil then
					HotbarSystem.ObjectSlots[itemId] = nil
				end
				if HotbarSystem.ObjectSlotsSize[itemId] then
					HotbarSystem.ObjectSlotsSize[itemId] = math.max(0, HotbarSystem.ObjectSlotsSize[itemId] - 1)
				end
			end
			if HotbarSystem.ObjectSlots[itemId] == nil and itemId > 0 and itemId < 2147483648 then
				pcall(UnregisterWindowData, WindowData.ObjectTypeQuantity.Type, itemId)
			end
			HotbarSystem.RegisteredGenericObjectType[element] = nil
		end

		if HotbarSystem.ReferencedTextures[element] ~= nil then
			-- Do NOT call ReleaseTileArt here because EquipmentData.TileArtCache caches textures across windows
			HotbarSystem.ReferencedTextures[element] = nil
		end
	end
end

----------------------------------------------------------------
-- Event Updates: ObjectInfo, ObjectTypeQuantity, PlayerStats, Cooldowns
----------------------------------------------------------------
function HotbarSystem.UpdateItemSlot()
	local id = WindowData.UpdateInstanceId
	if not id then return end
	if ItemProperties and ItemProperties.InvalidateObjectPropsCache then
		ItemProperties.InvalidateObjectPropsCache(id)
	end
	-- BUG-387: Notify sibling charged-tool hotbar slots even when a non-bound sibling instance changes
	local evtObj = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[id]
	local evtType = evtObj and tonumber(evtObj.objectType) or 0
	if evtType > 0 and HotbarSystem._ChargedSlotTypes and HotbarSystem._ChargedSlotTypes[evtType] then
		for elem, _ in pairs(HotbarSystem._ChargedSlotTypes[evtType]) do
			HotbarSystem.DirtyObjectSlots[elem] = true
		end
	end
	if not HotbarSystem.ObjectSlots[id] then return end

	local now = (Interface and Interface.TimeSinceLogin) or 0
	local pendingRebinds = nil
	if DoesPlayerHaveItem(id) then
		local item = WindowData.ObjectInfo[id]
		for element, itemLoc in pairs(HotbarSystem.ObjectSlots[id]) do
			if DoesWindowNameExist(element) then
				WindowSetShowing(element .. "Disabled", false)
				ButtonSetDisabledFlag(element, false)
				HotbarSystem.SetSlotFilter(element, "out_of_stock", false)

				if item then
					local elementIcon = element .. "SquareIcon"
					local objType = tonumber(item.objectType) or (itemLoc and itemLoc.iconId) or 0
					local curHue = (tonumber(item.hueId) and tonumber(item.hueId) > 0 and tonumber(item.hueId)) or (itemLoc and itemLoc.lastHueId) or 0
					local q = tonumber(item.quantity) or 1
					if objType > 0 then
						HotbarSystem.RenderTileArtOnSlot(elementIcon, objType, curHue, item.hue, q)
						WindowSetTintColor(elementIcon, 255, 255, 255)
						WindowSetAlpha(elementIcon, 1.0)
					end

					local qtyLabel, isEquip, effNum, isCharge = HotbarSystem.ResolveSlotQuantityLabel(
						element, SystemData.UserAction.TYPE_USE_ITEM, id, q, objType, curHue, id, item
					)
					ApplySlotQuantityVisual(element, qtyLabel, isCharge, effNum)
					local alertVal = (effNum ~= nil) and effNum or q
					if not isEquip and alertVal > 0 and alertVal < 20 and Interface and Interface.LoadBoolean and Interface.LoadBoolean(element .. "EnableAlert", false) then
						local alpha = math.min(0.48, math.max(0.18, (1.0 - (alertVal / 20)) * 0.48))
						HotbarSystem.SetSlotAlert(element, true, 255, 55, 55, alpha)
					else
						HotbarSystem.SetSlotAlert(element, false)
					end
					if itemLoc then
						itemLoc.lastHasItem = true
						if objType > 0 then itemLoc.lastObjType = objType end
						if curHue >= 0 then itemLoc.lastHueId = curHue end
						itemLoc.lastVisualType = (EquipmentData and EquipmentData.ResolveVisualTileArtId and EquipmentData.ResolveVisualTileArtId(objType, q)) or objType
						itemLoc.lastQtyText = qtyLabel or L""
						itemLoc.lastIsCharge = (isCharge == true)
					end
				end
			end
		end
	else
		for element, itemLoc in pairs(HotbarSystem.ObjectSlots[id]) do
			if DoesWindowNameExist(element) then
				if not (itemLoc and itemLoc.dropGraceUntil and now < itemLoc.dropGraceUntil) then
					local metaType, metaHue = HotbarSystem.GetSlotItemMeta(element)
					local oType = (itemLoc and tonumber(itemLoc.lastObjType)) or metaType or (itemLoc and tonumber(itemLoc.iconId)) or 0
					local oHue  = (itemLoc and tonumber(itemLoc.lastHueId)) or metaHue or 0
					local bestOid, bestObj, bestInfo = 0, nil, nil
					if oType > 0 and oType ~= 8901 then
						bestOid, bestObj, bestInfo = HotbarSystem.FindBestMatchingObjectInBackpack(element, 0, oType, oHue, 0, nil)
					end
					if bestOid and bestOid > 0 and bestOid ~= id and bestInfo and not bestInfo.isContainer and not bestInfo.isEquipment and bestInfo.transcendencePoints == nil and itemLoc and itemLoc.hotbarId and itemLoc.itemIndex then
						pendingRebinds = pendingRebinds or {}
						table.insert(pendingRebinds, {
							element   = element,
							hotbarId  = itemLoc.hotbarId,
							itemIndex = itemLoc.itemIndex,
							subIndex  = itemLoc.subIndex or 0,
							newObjId  = bestOid,
							objType   = oType,
							hueId     = (bestObj and tonumber(bestObj.hueId)) or oHue,
						})
					else
						WindowSetShowing(element .. "Disabled", false)
						HotbarSystem.SetSlotAlert(element, false)
						ButtonSetDisabledFlag(element, false)
						if DoesWindowNameExist(element .. "SquareIcon") then
							WindowSetTintColor(element .. "SquareIcon", 115, 115, 115)
						end
						HotbarSystem.SetSlotFilter(element, "out_of_stock", true)
						LabelSetText(element .. "Quantity", L"")
						if itemLoc then
							itemLoc.lastHasItem = false
							itemLoc.lastQtyText = L""
						end
					end
				end
			end
		end
	end
	if pendingRebinds then
		for _, rb in ipairs(pendingRebinds) do
			if HotbarSystem.RebindUseItemSlot(rb.element, rb.hotbarId, rb.itemIndex, rb.subIndex, rb.newObjId, rb.objType, rb.hueId) then
				local newObj = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[rb.newObjId] or nil
				local elemIcon = rb.element .. "SquareIcon"
				if DoesWindowNameExist(elemIcon) and rb.objType > 0 then
					HotbarSystem.RenderTileArtOnSlot(elemIcon, rb.objType, rb.hueId, newObj and newObj.hue, (newObj and tonumber(newObj.quantity)) or 1)
					WindowSetTintColor(elemIcon, 255, 255, 255)
					WindowSetAlpha(elemIcon, 1.0)
				end
				HotbarSystem.SetSlotFilter(rb.element, "out_of_stock", false)
				local qtyLabel, _, effNum, isCharge = HotbarSystem.ResolveSlotQuantityLabel(
					rb.element, SystemData.UserAction.TYPE_USE_ITEM, rb.newObjId, (newObj and newObj.quantity) or 1, rb.objType, rb.hueId, rb.newObjId, newObj
				)
				ApplySlotQuantityVisual(rb.element, qtyLabel, isCharge, effNum)
			end
		end
	end
end

function HotbarSystem.UpdateQuantity()
	local id = WindowData.UpdateInstanceId
	if not id or not HotbarSystem.ObjectSlots[id] then return end

	if id > 0 and id < 2147483648 and not WindowData.ObjectTypeQuantity[id] and RegisterWindowData then
		pcall(RegisterWindowData, WindowData.ObjectTypeQuantity.Type, id)
	end
	local item = (id > 0 and id < 2147483648) and WindowData.ObjectTypeQuantity[id] or nil
	local quantity = (item and tonumber(item.quantity)) or 0
	local objectType = (item and tonumber(item.objectType)) or 0
	local hue = (item and tonumber(item.hueId)) or 0
	local hueTbl = nil
	if item and item.hue and ((tonumber(item.hue.r) or 0) > 0 or (tonumber(item.hue.g) or 0) > 0 or (tonumber(item.hue.b) or 0) > 0) then
		hueTbl = item.hue
	end

	-- Resolve real instance in backpack for accurate hueId
	local realId = (UserActionGetNextObjectId and UserActionGetNextObjectId(id)) or 0
	local realObj = nil
	if realId and realId > 0 and WindowData and WindowData.ObjectInfo then
		local needUnreg = false
		if not WindowData.ObjectInfo[realId] and RegisterWindowData then
			pcall(RegisterWindowData, WindowData.ObjectInfo.Type, realId)
			needUnreg = true
		end
		realObj = WindowData.ObjectInfo[realId]
		if realObj then
			if objectType == 0 and realObj.objectType and realObj.objectType > 0 then
				objectType = tonumber(realObj.objectType) or objectType
			end
			if realObj.hueId and realObj.hueId > 0 then
				hue = tonumber(realObj.hueId) or hue
			end
			if realObj.hue and ((tonumber(realObj.hue.r) or 0) > 0 or (tonumber(realObj.hue.g) or 0) > 0 or (tonumber(realObj.hue.b) or 0) > 0) then
				hueTbl = realObj.hue
			end
		end
		if needUnreg and UnregisterWindowData then
			pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, realId)
		end
	end

	if (objectType == 0 or hue == 0) and UserActionUseObjectTypeGetObjectTypeHue then
		local oType, oHue = UserActionUseObjectTypeGetObjectTypeHue(id)
		if objectType == 0 and oType and oType > 0 then
			objectType = oType
		end
		if hue == 0 and oHue and oHue > 0 then
			hue = oHue
		end
	end

	if item then
		if objectType > 0 then item.objectType = objectType end
		if hue > 0 then item.hueId = hue end
	end

	local now = (Interface and Interface.TimeSinceLogin) or 0
	for element, itemLoc in pairs(HotbarSystem.ObjectSlots[id]) do
		if DoesWindowNameExist(element) then
			local elementIcon = element .. "SquareIcon"
			local oldQuantity = tonumber(LabelGetText(element .. "Quantity")) or 0
			if oldQuantity > 0 then HotbarSystem.OldQTA = oldQuantity end
			if quantity > 0 then HotbarSystem.QTA = quantity end

			if Interface and Interface.LastItem == realId and HotbarSystem.OldQTA ~= HotbarSystem.QTA and HotbarSystem.OldQTA ~= 0 then
				if objectType == 3852 then
					HotbarSystem.HealPotDelayTime = 10
				elseif objectType == 12247 and hue == 1154 then
					HotbarSystem.GrapeDelayTime = 120
				end
			end

			local effQty = quantity
			local effRealId = realId
			if effQty <= 0 then
				local prefId = HotbarSystem.GetSlotPreferredObjectId and HotbarSystem.GetSlotPreferredObjectId(element) or 0
				if prefId > 0 and DoesPlayerHaveItem and DoesPlayerHaveItem(prefId) then
					effRealId = prefId
					local pObj = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[prefId]
					effQty = (pObj and tonumber(pObj.quantity)) or 1
					if pObj then realObj = pObj end
				elseif HotbarSystem.FindBestMatchingObjectInBackpack then
					local scanType = (objectType and objectType > 0) and objectType or (itemLoc and itemLoc.iconId) or 0
					local scanHue  = (hue and hue > 0) and hue or (itemLoc and itemLoc.lastHueId) or 0
					local bestOid, bestObj, _, totalQty = HotbarSystem.FindBestMatchingObjectInBackpack(element, id, scanType, scanHue, effRealId, realObj)
					if bestOid and bestOid > 0 then
						effRealId = bestOid
						if bestObj then
							realObj = bestObj
							if tonumber(bestObj.hueId) and tonumber(bestObj.hueId) > 0 then
								hue = tonumber(bestObj.hueId)
							end
							if bestObj.hue and ((tonumber(bestObj.hue.r) or 0) > 0 or (tonumber(bestObj.hue.g) or 0) > 0 or (tonumber(bestObj.hue.b) or 0) > 0) then
								hueTbl = bestObj.hue
							end
						end
						if HotbarSystem.SetSlotPreferredObjectId then
							HotbarSystem.SetSlotPreferredObjectId(element, bestOid)
						end
						effQty = math.max(1, tonumber(totalQty) or (bestObj and tonumber(bestObj.quantity)) or 1)
					elseif itemLoc and itemLoc.dropGraceUntil and now < itemLoc.dropGraceUntil then
						effQty = 1
					end
				elseif itemLoc and itemLoc.dropGraceUntil and now < itemLoc.dropGraceUntil then
					effQty = 1
				end
			end

			local drawType = (objectType and objectType > 0) and objectType or (itemLoc and itemLoc.iconId) or 0
			local drawHue  = (hue and hue > 0) and hue or (itemLoc and itemLoc.lastHueId) or 0
			if drawType > 0 then
				HotbarSystem.RenderTileArtOnSlot(elementIcon, drawType, drawHue, hueTbl, (effQty and effQty > 0) and effQty or nil)
			end

			if effQty > 0 then
				WindowSetShowing(element .. "Disabled", false)
				ButtonSetDisabledFlag(element, false)
				WindowSetTintColor(elementIcon, 255, 255, 255)
				WindowSetAlpha(elementIcon, 1.0)
				HotbarSystem.SetSlotFilter(element, "out_of_stock", false)

				local qtyLabel, isEquip, effNum, isCharge = HotbarSystem.ResolveSlotQuantityLabel(
					element, SystemData.UserAction.TYPE_USE_OBJECTTYPE, id, effQty, drawType, drawHue, effRealId, realObj
				)

				local alertVal = (effNum ~= nil) and effNum or effQty
				if not isEquip and alertVal > 0 and alertVal < 20 and Interface and Interface.LoadBoolean and Interface.LoadBoolean(element .. "EnableAlert", false) then
					local alpha = math.min(0.48, math.max(0.18, (1.0 - (alertVal / 20)) * 0.48))
					HotbarSystem.SetSlotAlert(element, true, 255, 55, 55, alpha)
				else
					HotbarSystem.SetSlotAlert(element, false)
				end

				ApplySlotQuantityVisual(element, qtyLabel, isCharge, effNum)
				if itemLoc then
					itemLoc.lastHasItem = true
					if drawHue > 0 then itemLoc.lastHueId = drawHue end
					itemLoc.lastVisualType = (EquipmentData and EquipmentData.ResolveVisualTileArtId and EquipmentData.ResolveVisualTileArtId(drawType, effQty)) or drawType
					itemLoc.lastQtyText = qtyLabel or L""
					itemLoc.lastIsCharge = (isCharge == true)
				end
			else
				WindowSetShowing(element .. "Disabled", false)
				HotbarSystem.SetSlotAlert(element, false)
				ButtonSetDisabledFlag(element, false)
				WindowSetTintColor(elementIcon, 115, 115, 115)
				HotbarSystem.SetSlotFilter(element, "out_of_stock", true)
				LabelSetText(element .. "Quantity", L"")
				if itemLoc then
					itemLoc.lastHasItem = false
					itemLoc.lastQtyText = L""
				end
			end
		end
	end
end

HotbarSystem.StatCustomTextures = {
	[1]  = "ui_stat_hp",
	[2]  = "ui_stat_stam",
	[3]  = "ui_stat_mana",
	[5]  = "ui_stat_str",
	[6]  = "ui_stat_dex",
	[7]  = "ui_stat_int",
	[8]  = "ui_stat_statcap",
	[10] = "ui_stat_luck",
	[11] = "ui_stat_weight",
	[12] = "ui_stat_gold",
	[13] = "ui_stat_followers",
	[15] = "ui_stat_phys_res",
	[16] = "ui_stat_fire_res",
	[17] = "ui_stat_cold_res",
	[18] = "ui_stat_poison_res",
	[19] = "ui_stat_energy_res",
	[20] = "ui_stat_damage",
	[21] = "ui_stat_hci",
	[22] = "ui_stat_ssi",
	[23] = "ui_stat_di",
	[24] = "ui_stat_lrc",
	[25] = "ui_stat_hp_regen",
	[26] = "ui_stat_stam_regen",
	[27] = "ui_stat_mana_regen",
	[28] = "ui_stat_rpd",
	[29] = "ui_stat_ep",
	[30] = "ui_stat_dci",
	[31] = "ui_stat_sdi",
	[32] = "ui_stat_fcr",
	[33] = "ui_stat_fc",
	[34] = "ui_stat_lmc",
	[44] = "ui_stat_tithing",
}

HotbarSystem.StatDefaultCaps = {
	Strength              = 150,
	Dexterity             = 150,
	Intelligence          = 150,
	StatCap               = 260,
	DamageChanceIncrease  = 100,
	HitChanceIncrease     = 45,
	SwingSpeedIncrease    = 60,
	LowerReagentCost      = 100,
	HitPointRegen         = 18,
	ManaRegen             = 30,
	ReflectPhysicalDamage = 105,
	EnhancePotions        = 50,
	DefenseChanceIncrease = 45,
	FasterCastRecovery    = 6,
	FasterCasting         = 4,
	LowerManaCost         = 40,
}

HotbarSystem.StatLabelJP = {
	[1]  = "HP (ヒットポイント)",
	[2]  = "スタミナ (Stamina)",
	[3]  = "マナ (Mana)",
	[5]  = "STR (筋力)",
	[6]  = "DEX (敏捷)",
	[7]  = "INT (知力)",
	[8]  = "ステータス合計 (Stat Cap)",
	[10] = "幸運 (Luck)",
	[11] = "重量 (Weight)",
	[12] = "所持金 (Gold)",
	[13] = "ペット枠 (Followers)",
	[15] = "物理抵抗 (Physical Resist)",
	[16] = "炎抵抗 (Fire Resist)",
	[17] = "冷気抵抗 (Cold Resist)",
	[18] = "毒抵抗 (Poison Resist)",
	[19] = "エネ抵抗 (Energy Resist)",
	[20] = "武器ダメージ (Weapon Damage)",
	[21] = "命中率増加 (HCI)",
	[22] = "速度増加 (SSI)",
	[23] = "ダメージ増加 (DI)",
	[24] = "秘薬コスト軽減 (LRC)",
	[25] = "HP回復 (HP Regen)",
	[26] = "スタミナ回復 (Stamina Regen)",
	[27] = "マナ回復 (Mana Regen)",
	[28] = "物理反射 (RPD)",
	[29] = "POT強化 (Enhance Potions)",
	[30] = "回避率増加 (DCI)",
	[31] = "魔法ダメージ増加 (SDI)",
	[32] = "キャストリカバリ(FCR)",
	[33] = "ファストキャスト (FC)",
	[34] = "マナコスト軽減 (LMC)",
	[44] = "奉納点 (Tithing Points)",
}

function HotbarSystem.SetCustomStatIcon(element, statId, fallbackIconId, isWarning)
	if not element or not DoesWindowNameExist(element) then return end
	local customTex = statId and HotbarSystem.StatCustomTextures[tonumber(statId)]
	if customTex and customTex ~= "" then
		HotbarSystem.ResetSlotBaseVisuals(element, true)
		local elementIcon = element .. "SquareIcon"
		if DoesWindowNameExist(elementIcon) then
			DynamicImageSetCustomShader(elementIcon, "UOSpriteUIShader", { 0, 0 })
			DynamicImageSetTextureDimensions(elementIcon, 40, 40)
			WindowSetDimensions(elementIcon, 40, 40)
			DynamicImageSetTexture(elementIcon, customTex, 0, 0)
			DynamicImageSetTextureScale(elementIcon, 0.625)
			WindowSetTintColor(elementIcon, 255, 255, 255)
			WindowSetAlpha(elementIcon, 0.94)
			WindowSetShowing(elementIcon, true)
		end
		if DoesWindowNameExist(element .. "Alert") then
			if isWarning then
				WindowSetTintColor(element .. "Alert", 255, 55, 55)
				WindowSetAlpha(element .. "Alert", 0.34)
				WindowSetShowing(element .. "Alert", true)
			else
				WindowSetShowing(element .. "Alert", false)
			end
		end
		return
	end
	HotbarSystem.SetHotbarIcon(element, fallbackIconId)
end

function HotbarSystem.ResolveStatCap(statsName)
	local ps = WindowData and WindowData.PlayerStatus
	if ps and ps["Max" .. statsName] ~= nil then
		local m = tonumber(ps["Max" .. statsName])
		if m and m > 0 then
			return m
		end
	end
	local baseCap = (CharacterSheet and CharacterSheet.Caps and tonumber(CharacterSheet.Caps[statsName]))
		or (PaperdollWindow and PaperdollWindow.PropCaps and tonumber(PaperdollWindow.PropCaps[statsName]))
		or HotbarSystem.StatDefaultCaps[statsName]
	if not baseCap then
		return nil
	end
	local bonus = (CharacterSheet and CharacterSheet.CapsBonus and tonumber(CharacterSheet.CapsBonus[statsName])) or 0
	return baseCap + bonus
end

function HotbarSystem.GetFormattedStatText(id)
	local numId = tonumber(id)
	if not numId then return nil, nil end
	local ps = WindowData and WindowData.PlayerStatus
	if not ps then return HotbarSystem.StatLabelJP[numId], "--" end

	local csvEntry = WindowData.PlayerStatsDataCSV and WindowData.PlayerStatsDataCSV[numId]
	local statsName = (csvEntry and csvEntry.name and WStringToString(csvEntry.name)) or nil
	local jpTitle = HotbarSystem.StatLabelJP[numId] or statsName or ("Stat #" .. tostring(numId))

	if numId == 1 or statsName == "Health" then
		return jpTitle, tostring(tonumber(ps.CurrentHealth) or 0)
	elseif numId == 2 or statsName == "Stamina" then
		return jpTitle, tostring(tonumber(ps.CurrentStamina) or 0)
	elseif numId == 3 or statsName == "Mana" then
		return jpTitle, tostring(tonumber(ps.CurrentMana) or 0)
	elseif numId == 8 or statsName == "StatCap" then
		local sum = (tonumber(ps.Strength) or 0) + (tonumber(ps.Dexterity) or 0) + (tonumber(ps.Intelligence) or 0)
		return jpTitle, tostring(sum)
	elseif numId == 11 or statsName == "Weight" then
		return jpTitle, tostring(tonumber(ps.Weight) or 0)
	elseif numId == 13 or statsName == "Followers" then
		return jpTitle, tostring(tonumber(ps.Followers) or 0)
	elseif numId == 20 or statsName == "Damage" then
		return jpTitle, string.format("%d - %d", tonumber(ps.MinDamage or ps.Damage) or 0, tonumber(ps.MaxDamage) or 0)
	elseif statsName then
		local cur = tonumber(ps[statsName]) or 0
		local isPct = (numId == 21 or numId == 22 or numId == 23 or numId == 24 or numId == 28 or numId == 29 or numId == 30 or numId == 31 or numId == 34)
		local suf = isPct and "%" or ""
		return jpTitle, tostring(cur) .. suf
	end
	return jpTitle, "--"
end

HotbarSystem.STAT_OUTLINE_SUFFIXES = { "StatsOutL", "StatsOutR", "StatsOutU", "StatsOutD", "StatsShadow" }

function HotbarSystem.HidePlayerStatBadge(element)
	if not element then return end
	if DoesWindowNameExist(element .. "Stats") then LabelSetText(element .. "Stats", L"") end
	for i = 1, #HotbarSystem.STAT_OUTLINE_SUFFIXES do
		local ow = element .. HotbarSystem.STAT_OUTLINE_SUFFIXES[i]
		if DoesWindowNameExist(ow) then LabelSetText(ow, L"") end
	end
	if DoesWindowNameExist(element .. "StatsTop") then LabelSetText(element .. "StatsTop", L"") end
	if DoesWindowNameExist(element .. "StatsBottom") then LabelSetText(element .. "StatsBottom", L"") end
end

function HotbarSystem.FormatCompactStatNumber(val)
	local n = tonumber(val) or 0
	if n >= 10000000 then
		return StringToWString(tostring(math.floor(n / 1000000)) .. "M")
	elseif n >= 1000000 then
		local m10 = math.floor(n / 100000)
		if (m10 % 10) == 0 then
			return StringToWString(tostring(math.floor(m10 / 10)) .. "M")
		end
		return StringToWString(string.format("%.1fM", m10 / 10))
	elseif n >= 1000 then
		return StringToWString(tostring(math.floor(n / 1000)) .. "K")
	end
	return StringToWString(tostring(math.floor(n)))
end

function HotbarSystem.SetPlayerStatReadout(element, wText, r, g, b)
	if not element or not DoesWindowNameExist(element) then return end
	wText = wText or L""
	for i = 1, #HotbarSystem.STAT_OUTLINE_SUFFIXES do
		local ow = element .. HotbarSystem.STAT_OUTLINE_SUFFIXES[i]
		if DoesWindowNameExist(ow) then
			LabelSetTextColor(ow, 0, 0, 0)
			LabelSetText(ow, wText)
		end
	end
	if DoesWindowNameExist(element .. "Stats") then
		LabelSetTextColor(element .. "Stats", r or 255, g or 255, b or 255)
		LabelSetText(element .. "Stats", wText)
	end
end

function HotbarSystem.UpdatePlayerStatLabel(element, id, force)
	if not element or not DoesWindowNameExist(element) then return end
	local numId = tonumber(id)
	if not numId then return end
	if (not WindowData or not WindowData.PlayerStatsDataCSV) and UOBuildTableFromCSV then
		pcall(UOBuildTableFromCSV, "Data/GameData/playerstats.csv", "PlayerStatsDataCSV")
	end
	local csvEntry = WindowData and WindowData.PlayerStatsDataCSV and WindowData.PlayerStatsDataCSV[numId]
	if not csvEntry or not WindowData.PlayerStatus then return end

	local ps = WindowData.PlayerStatus
	local statsName = csvEntry._cachedNameStr
	if not statsName then
		statsName = WStringToString(csvEntry.name)
		csvEntry._cachedNameStr = statsName
	end

	-- BUG-574: Per-slot numeric dirty check (0 string allocs / 0 C++ LabelSetText when unchanged)
	local cache = HotbarSystem._LastStatVal[element]
	local v1, v2, isWarn = 0, 0, false
	if statsName == "StatCap" then
		v1 = (tonumber(ps.Strength) or 0) + (tonumber(ps.Dexterity) or 0) + (tonumber(ps.Intelligence) or 0)
	elseif csvEntry.hasDivider == true then
		v2 = tonumber(ps["Max" .. statsName]) or 0
		if statsName == "Health" or statsName == "Stamina" or statsName == "Mana" then
			v1 = tonumber(ps["Current" .. statsName]) or 0
			if v1 <= HotbarSystem.WARNINGLEVEL or (v2 > 0 and statsName == "Health" and v1 <= math.floor(v2 * 0.25)) then
				isWarn = true
			end
		else
			v1 = tonumber(ps[statsName]) or 0
			if statsName == "Weight" and v2 > 0 and v1 >= (v2 - HotbarSystem.WARNINGLEVEL) then
				isWarn = true
			end
		end
	elseif statsName == "Damage" then
		v1 = tonumber(ps.MinDamage or ps.Damage) or 0
		v2 = tonumber(ps.MaxDamage) or 0
	else
		v1 = tonumber(ps[statsName]) or 0
	end

	if not force and cache and cache.id == numId and cache.v1 == v1 and cache.v2 == v2 and cache.isWarn == isWarn then
		return
	end
	if not cache then
		cache = {}
		HotbarSystem._LastStatVal[element] = cache
	end
	cache.id = numId; cache.v1 = v1; cache.v2 = v2; cache.isWarn = isWarn

	-- Reset previous stat text before setting single-line bold readout over dark contrast band
	HotbarSystem.HidePlayerStatBadge(element)

	if statsName == "StatCap" then
		HotbarSystem.SetCustomStatIcon(element, numId, csvEntry.iconId, false)
		HotbarSystem.SetPlayerStatReadout(element, StringToWString(tostring(v1)), 248, 252, 255, 62, 92, 132)
		return
	end

	if csvEntry.hasDivider == true then
		HotbarSystem.SetCustomStatIcon(element, numId, isWarn and csvEntry.warningIconId or csvEntry.iconId, isWarn)
		if isWarn then
			HotbarSystem.SetPlayerStatReadout(element, StringToWString(tostring(v1)), 255, 96, 96, 215, 58, 58)
		else
			HotbarSystem.SetPlayerStatReadout(element, StringToWString(tostring(v1)), 248, 252, 255, 62, 92, 132)
		end
	else
		HotbarSystem.SetCustomStatIcon(element, numId, csvEntry.iconId, false)
		local rawVal = v1
		local isPct = (numId == 21 or numId == 22 or numId == 23 or numId == 24 or numId == 28 or numId == 29 or numId == 30 or numId == 31 or numId == 34)
		if statsName == "Damage" then
			HotbarSystem.SetPlayerStatReadout(element, StringToWString(tostring(v1) .. "-" .. tostring(v2)), 255, 224, 115, 148, 118, 52)
		elseif statsName == "TithingPoints" or statsName == "Gold" then
			HotbarSystem.SetPlayerStatReadout(element, HotbarSystem.FormatCompactStatNumber(rawVal), 255, 228, 110, 148, 118, 52)
		elseif statsName == "Luck" then
			HotbarSystem.SetPlayerStatReadout(element, StringToWString(tostring(rawVal)), 255, 228, 110, 148, 118, 52)
		else
			local suf = isPct and "%" or ""
			local cap = HotbarSystem.ResolveStatCap(statsName)
			if cap and cap > 0 and rawVal >= cap and numId ~= 5 and numId ~= 6 and numId ~= 7 then
				HotbarSystem.SetPlayerStatReadout(element, StringToWString(tostring(rawVal) .. suf), 115, 255, 165, 58, 175, 108)
			else
				HotbarSystem.SetPlayerStatReadout(element, StringToWString(tostring(rawVal) .. suf), 248, 252, 255, 62, 92, 132)
			end
		end
	end
end

function HotbarSystem.UpdatePlayerStat()
	HotbarSystem._LastPlayerStatsSig = nil
	for element, id in pairs(HotbarSystem.PlayerStatsElements) do
		HotbarSystem.UpdatePlayerStatLabel(element, id, true)
	end
end

function HotbarSystem.UpdateQuantityForOneSlot(element)
	if element and DoesWindowNameExist(element .. "Quantity") then
		LabelSetText(element .. "Quantity", L"")
	end
end

-- BUG-235: Force re-evaluate item stock & quantity labels across all registered hotbar item slots
--   Called once after login silent sub-container scan finishes so belt/sub-bag items sync immediately.
function HotbarSystem.RefreshAllQuantitySlots()
	if not (HotbarSystem.ObjectSlots and WindowData) then return end
	local ids = {}
	for objId, slotMap in pairs(HotbarSystem.ObjectSlots) do
		if objId and slotMap and next(slotMap) ~= nil then
			ids[#ids + 1] = objId
		end
	end
	if #ids == 0 then return end

	local prevInstanceId = WindowData.UpdateInstanceId
	local genMap = HotbarSystem.RegisteredGenericObjectType or {}
	local useObjTypeConst = SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_USE_OBJECTTYPE
	for i = 1, #ids do
		local id = ids[i]
		local slotMap = HotbarSystem.ObjectSlots[id]
		local hasGeneric = false
		local hasDirect  = false
		if type(slotMap) == "table" then
			for el, itemLoc in pairs(slotMap) do
				HotbarSystem.DirtyObjectSlots[el] = true
				if genMap[el] or (itemLoc and itemLoc.type == useObjTypeConst) then
					hasGeneric = true
				else
					hasDirect = true
				end
			end
		end
		WindowData.UpdateInstanceId = id
		if hasGeneric then
			pcall(HotbarSystem.UpdateQuantity)
		end
		if hasDirect or not hasGeneric then
			pcall(HotbarSystem.UpdateItemSlot)
		end
	end
	WindowData.UpdateInstanceId = prevInstanceId
end

function HotbarSystem.UpdateCooldownSlot(element, cooldownTimer, maxDuration, cooldownLabel)
	if not element or not DoesWindowNameExist(element) then return end
	local st = HotbarSystem._CooldownVisualState[element]

	if not cooldownTimer or cooldownTimer <= 0 then
		-- Zero C++ API calls when already idle
		if st and not st.active then return end
		local coolFilter = element .. "FilterCooldown"
		local timeLabel  = element .. "BandageTime"
		if DoesWindowNameExist(timeLabel) then
			LabelSetText(timeLabel, L"")
		end
		if DoesWindowNameExist(coolFilter) then
			WindowSetShowing(coolFilter, false)
		end
		if DoesWindowNameExist(element .. "Cooldown") then
			DestroyWindow(element .. "Cooldown")
		end
		if DoesWindowNameExist(element .. "Hotkey") then
			WindowSetShowing(element .. "Hotkey", true)
		end
		if not st then
			st = {}
			HotbarSystem._CooldownVisualState[element] = st
		end
		st.active       = false
		st.lastText     = nil
		st.lastH        = nil
		st.lastColorKey = nil
		return
	end

	if not st then
		st = {}
		HotbarSystem._CooldownVisualState[element] = st
	end

	local coolFilter = element .. "FilterCooldown"
	local timeLabel  = element .. "BandageTime"
	local wasActive  = (st.active == true)

	local txtKey, wText, colorKey, cr, cg, cb
	if cooldownLabel ~= nil then
		wText    = cooldownLabel
		txtKey   = tostring(cooldownLabel)
		colorKey = 1
		cr, cg, cb = 255, 220, 60
	elseif cooldownTimer >= 3.0 then
		local sec = math.ceil(cooldownTimer)
		txtKey   = tostring(sec) .. "s"
		wText    = StringToWString(txtKey)
		colorKey = 1
		cr, cg, cb = 255, 220, 60
	else
		local dec = math.max(0.1, cooldownTimer)
		txtKey   = string.format("%.1f", dec)
		wText    = StringToWString(txtKey)
		colorKey = 2
		cr, cg, cb = 110, 240, 255
	end

	if DoesWindowNameExist(timeLabel) then
		if not wasActive or st.lastColorKey ~= colorKey then
			LabelSetTextColor(timeLabel, cr, cg, cb)
			st.lastColorKey = colorKey
		end
		if not wasActive or st.lastText ~= txtKey then
			LabelSetText(timeLabel, wText)
			st.lastText = txtKey
		end
	end

	if DoesWindowNameExist(coolFilter) then
		local denom = (maxDuration and maxDuration > 0) and maxDuration or math.max(cooldownTimer, 10)
		local ratio = math.max(0.0, math.min(1.0, cooldownTimer / denom))
		local h = math.max(2, math.floor(42 * ratio + 0.5))
		if not wasActive then
			WindowSetTintColor(coolFilter, 0, 0, 0)
			WindowSetAlpha(coolFilter, 0.62)
			WindowSetShowing(coolFilter, true)
		end
		if not wasActive or st.lastH ~= h then
			WindowSetDimensions(coolFilter, 42, h)
			st.lastH = h
		end
	end

	st.active = true
end

----------------------------------------------------------------
-- BUG-014: Active Skill Cooldown State Machine (Global NextSkillTime)
----------------------------------------------------------------
function HotbarSystem.GetActiveBardMasteryType()
	-- Optional mastery reduction detection for Peacemaking / Discordance / Provocation
	-- BUG-192: Prefer live BuffDebuff.BuffWindowId x ServerIdToIconId matching (immune to ServerId variations)
	local bd  = BuffDebuff and BuffDebuff.BuffWindowId
	local map = BuffDebuff and BuffDebuff.ServerIdToIconId
	if type(bd) == "table" and type(map) == "table" then
		for buffId, active in pairs(bd) do
			if active == true then
				local iconId = tonumber(map[buffId]) or 0
				if iconId == 2381 or iconId == 2382 then return "peacemaking" end
				if iconId == 2379 or iconId == 2380 then return "provocation" end
				if iconId == 30111 or iconId == 30101 then return "discordance" end
			end
		end
	end
	local buffs = WindowData and WindowData.BuffDebuff
	if type(buffs) ~= "table" then return nil end
	-- Legacy fallback OSI Bard Mastery buff IDs
	if buffs[1066] or buffs[1065] then return "peacemaking" end
	if buffs[1063] or buffs[1064] then return "provocation" end
	if buffs[1067] or buffs[1068] then return "discordance" end
	return nil
end

function HotbarSystem.GetEffectiveSkillCooldown(skillId, isItemTarget)
	local info = HotbarSystem.SKILL_COOLDOWN_INFO and HotbarSystem.SKILL_COOLDOWN_INFO[skillId]
	if not info then return nil, false end
	local dur = info.cd
	if skillId == 14 and isItemTarget and info.itemCd then
		dur = info.itemCd
	elseif info.bard then
		local activeBard = HotbarSystem.GetActiveBardMasteryType()
		if activeBard == info.bard then
			dur = 6.0
		elseif activeBard ~= nil then
			dur = 7.0
		end
	end
	return dur, (info.global == true)
end

function HotbarSystem.StartSkillCooldown(skillId, isItemTarget)
	local dur, isGlobal = HotbarSystem.GetEffectiveSkillCooldown(skillId, isItemTarget)
	if not dur or dur <= 0 then return end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	-- Never reset an already-running global cooldown when spamming a skill during cooldown
	if isGlobal and HotbarSystem.SkillDelayGlobal and (HotbarSystem.SkillDelayExpireAt or 0) > (now + 0.15) then
		return
	end
	HotbarSystem.SkillCD.lastCommit = {
		prevExpireAt = HotbarSystem.SkillDelayExpireAt or 0,
		prevMax      = HotbarSystem.SkillDelayTimeMax or 0,
		prevSkillId  = HotbarSystem.SkillDelaySkillId or -1,
		prevGlobal   = HotbarSystem.SkillDelayGlobal == true,
		committedAt  = now,
		skillId      = skillId,
	}
	HotbarSystem.SkillDelayExpireAt = now + dur
	HotbarSystem.SkillDelayTimeMax  = dur
	HotbarSystem.SkillDelayTime     = dur
	HotbarSystem.SkillDelaySkillId  = skillId
	HotbarSystem.SkillDelayGlobal   = isGlobal
end

function HotbarSystem.RollbackLastSkillCooldown(now)
	local lc = HotbarSystem.SkillCD and HotbarSystem.SkillCD.lastCommit
	if not lc then return false end
	if (now - (lc.committedAt or 0)) > 0.85 then
		HotbarSystem.SkillCD.lastCommit = nil
		return false
	end
	HotbarSystem.SkillDelayExpireAt = lc.prevExpireAt or 0
	HotbarSystem.SkillDelayTimeMax  = lc.prevMax or 0
	HotbarSystem.SkillDelaySkillId  = lc.prevSkillId or -1
	HotbarSystem.SkillDelayGlobal   = lc.prevGlobal == true
	HotbarSystem.SkillDelayTime     = math.max(0, (HotbarSystem.SkillDelayExpireAt or 0) - now)
	HotbarSystem.SkillCD.lastCommit = nil
	return true
end

function HotbarSystem.IsSkillTargetCursorActive()
	return (WindowData and WindowData.Cursor and WindowData.Cursor.target == true) == true
end

function HotbarSystem.IsDHItemMouseOver()
	local overWin = (SystemData and SystemData.MouseOverWindow and SystemData.MouseOverWindow.name) or ""
	if overWin == "" or overWin == "Root" or overWin == "ResizeWindow" then return false end
	if string.find(overWin, "^ContainerWindow") or string.find(overWin, "^ArtemisContainer")
		or string.find(overWin, "^Paperdoll") or string.find(overWin, "^ObjectHandleWindow_") then
		return true
	end
	return false
end

function HotbarSystem.AdvancePendingSkillTarget(isItemTarget)
	local p = HotbarSystem.SkillCD and HotbarSystem.SkillCD.pending
	if not p then return end
	p.confirmedTargets = (p.confirmedTargets or 0) + 1
	p.confirmCand      = nil
	p.sawCursor        = false
	if isItemTarget then p.isItemTarget = true end
	if p.confirmedTargets >= (p.requiredTargets or 1) then
		local skId = p.skillId
		local itemFlg = (p.isItemTarget == true)
		HotbarSystem.SkillCD.pending = nil
		HotbarSystem.StartSkillCooldown(skId, itemFlg)
	end
end

function HotbarSystem.OnSkillRequested(skillId, targetType, isPostEvent)
	skillId = tonumber(skillId)
	if not skillId then return end
	-- Close any hidden Artemis Animal Lore gump (475) parked on the server BEFORE skill execution
	-- so UO never blocks subsequent skills. Never fire GenericGumpOnRClicked from post-action
	-- Interface.SkillUseRequest or while a target cursor is already active (can disrupt targeting).
	if not isPostEvent
		and not (WindowData and WindowData.Cursor and WindowData.Cursor.target == true)
		and Artemis and Artemis.AnimalLore and Artemis.AnimalLore.CloseHiddenRawLoreIfParked then
		pcall(Artemis.AnimalLore.CloseHiddenRawLoreIfParked)
	end
	local info = HotbarSystem.SKILL_COOLDOWN_INFO and HotbarSystem.SKILL_COOLDOWN_INFO[skillId]
	if not info then return end

	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local scd = HotbarSystem.SkillCD
	-- 0.05s deduplication across Hotbar.UseSlot / Interface.SkillUseRequest / UserActionUseSkill
	if scd.lastReqSkillId == skillId and (now - (scd.lastReqAt or -99)) < 0.05 then
		return
	end
	scd.lastReqSkillId = skillId
	scd.lastReqAt      = now

	-- Never overwrite or open pending if already on an active global skill cooldown
	if info.global and HotbarSystem.SkillDelayGlobal and (HotbarSystem.SkillDelayExpireAt or 0) > (now + 0.15) then
		return
	end

	local reqTargets = info.targets or 0
	if reqTargets <= 0 then
		scd.pending = nil
		HotbarSystem.StartSkillCooldown(skillId, false)
		return
	end

	local tt = tonumber(targetType)
	-- BUG-298: When triggered via C++ hotkey (Interface.SkillUseRequest), targetType arrives as nil.
	-- Infer auto-target type from registered hotbar slots when all registered slots for this skill are auto-target only.
	if tt == nil and UserActionGetTargetType and HotbarSystem.Skills and type(HotbarSystem.Skills[skillId]) == "table" then
		local inferredTT = nil
		local hasNonAuto = false
		for element, _ in pairs(HotbarSystem.Skills[skillId]) do
			if type(element) == "string" and DoesWindowNameExist(element) then
				local hbStr, slStr = string.match(element, "^Hotbar(%d+)Button(%d+)$")
				if hbStr and slStr then
					local stt = tonumber((UserActionGetTargetType(tonumber(hbStr), tonumber(slStr), 0))) or TT_NONE
					if stt == TT_CURRENT or stt == TT_SELF or stt == TT_OBJECT_ID then
						if inferredTT == nil then
							inferredTT = stt
						elseif inferredTT ~= stt and stt == TT_CURRENT then
							inferredTT = TT_CURRENT
						end
					else
						hasNonAuto = true
						break
					end
				end
			end
		end
		if (not hasNonAuto) and inferredTT ~= nil then
			if inferredTT ~= TT_CURRENT or (WindowData and WindowData.CurrentTarget and (tonumber(WindowData.CurrentTarget.TargetId) or 0) > 0) then
				tt = inferredTT
			end
		end
	end
	local isAutoTarget = (tt == TT_CURRENT or tt == TT_SELF or tt == TT_OBJECT_ID)
	if reqTargets == 1 and isAutoTarget then
		scd.pending = nil
		HotbarSystem.StartSkillCooldown(skillId, (tt == TT_OBJECT_ID))
		return
	end

	scd.pending = {
		skillId          = skillId,
		requiredTargets  = reqTargets,
		confirmedTargets = (reqTargets >= 2 and isAutoTarget) and 1 or 0,
		sawCursor        = HotbarSystem.IsSkillTargetCursorActive(),
		openedAt         = now,
		expireAt         = now + 8.0,
		confirmCand      = nil,
		isItemTarget     = (tt == TT_OBJECT_ID),
	}
end

function HotbarSystem.ProcessSkillCooldownState(now)
	local scd = HotbarSystem.SkillCD
	if not scd then return end
	local p = scd.pending
	if not p then return end

	if now > (p.expireAt or 0) then
		scd.pending = nil
		return
	end

	local hasCursor = HotbarSystem.IsSkillTargetCursorActive()
	if hasCursor then
		if p.confirmCand then
			-- Stage 1 target succeeded and Stage 2 target cursor just opened (e.g. Provocation / Poisoning)
			p.confirmedTargets = (p.confirmedTargets or 0) + 1
			p.confirmCand      = nil
		end
		p.sawCursor = true
	else
		if p.sawCursor and not p.confirmCand then
			-- Cursor transitioned true -> false: wait up to 0.65s for L_BUTTON_UP / SingleLeftClkTarget / TEXT_ARRIVED
			p.confirmCand = { closedAt = now, expireAt = now + 0.65 }
		elseif p.confirmCand and now >= (p.confirmCand.expireAt or 0) then
			-- No click or server skill confirmation arrived -> ESC / Right-click cancel: discard silently
			scd.pending = nil
		end
	end
end

function HotbarSystem.OnSkillCooldownLButtonUp()
	local p = HotbarSystem.SkillCD and HotbarSystem.SkillCD.pending
	if not p then return end
	if p.sawCursor or p.confirmCand then
		local isItem = (p.skillId == 14) and HotbarSystem.IsDHItemMouseOver() or false
		HotbarSystem.AdvancePendingSkillTarget(isItem)
	end
end

function HotbarSystem.OnSkillCooldownSingleLeftClkTarget(objId)
	local p = HotbarSystem.SkillCD and HotbarSystem.SkillCD.pending
	if not p then return end
	objId = tonumber(objId) or 0
	if objId == 0 then
		-- Explicit cancel
		HotbarSystem.SkillCD.pending = nil
		return
	end
	if p.sawCursor or p.confirmCand then
		local isItem = false
		if p.skillId == 14 and IsMobile and not IsMobile(objId) then
			isItem = true
		end
		HotbarSystem.AdvancePendingSkillTarget(isItem)
	end
end

-- [BUG-648] Instant bandage-guard release on bandage completion / interrupt / failure / resurrection cooldown messages
local BANDAGE_END_CLILOC_SET = {
	[500955] = true, [500956] = true, [500957] = true, [500958] = true, [500959] = true,
	[500960] = true, [500961] = true, [500962] = true, [500963] = true, [500964] = true,
	[500965] = true, [500966] = true, [500967] = true, [500968] = true, [500969] = true,
	[1010058] = true,
	[1049654] = true, [1049655] = true, [1049656] = true,
	[501041] = true, [501042] = true, [501043] = true,
}

function HotbarSystem.CheckBandageEndSystemMessage(tid, rawW)
	local matched = (tid and BANDAGE_END_CLILOC_SET[tid] == true)
	if (not matched) and rawW and rawW ~= L"" then
		local txt = (Artemis and Artemis.S and Artemis.S(rawW)) or (WStringToString and WStringToString(rawW)) or ""
		if txt ~= "" then
			local low = string.lower(txt)
			if string.find(txt, "包帯を巻き終わった", 1, true) -- loc-skip:opl-match
				or string.find(txt, "包帯を巻くのをやめた", 1, true) -- loc-skip:opl-match
				or string.find(txt, "治療に失敗", 1, true) -- loc-skip:opl-match
				or string.find(txt, "蘇生に失敗", 1, true) -- loc-skip:opl-match
				or string.find(txt, "死者を蘇生することができなかった", 1, true) -- loc-skip:opl-match
				or string.find(txt, "数分待ってから蘇生してください", 1, true) -- loc-skip:opl-match
				or string.find(txt, "その生物はダメージを受けていません", 1, true) -- loc-skip:opl-match
				or string.find(txt, "その状態の対象は回復できません", 1, true) -- loc-skip:opl-match
				or string.find(low, "finish applying the bandages", 1, true)
				or string.find(low, "did not stay close enough", 1, true)
				or string.find(low, "been cured of all poisons", 1, true)
				or string.find(low, "unable to resurrect", 1, true)
				or string.find(low, "must wait a few moments before", 1, true)
			then
				matched = true
			end
		end
	end
	if matched and HotbarSystem.ClearActiveBandageBuffState then
		HotbarSystem.ClearActiveBandageBuffState(true)
		return true
	end
	return false
end

function HotbarSystem.OnSkillCooldownTextArrived()
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local tid = tonumber(SystemData and SystemData.TextID) or 0
	local rawW = SystemData and SystemData.Text

	-- [BUG-648] Immediately clear bandage guard & any lingering HasTimer==false bandage icon on completion/fail/resurrect-wait
	HotbarSystem.CheckBandageEndSystemMessage(tid, rawW)

	-- Failure / Cooldown / LOS / Out-of-Range Clilocs (language-independent)
	-- BUG-298: Include 502376 (You must be closer to disarm...) for Remove Trap out-of-range rollback
	if tid == 500118 or tid == 500237 or tid == 500446 or tid == 500263 or tid == 502376 then
		if HotbarSystem.SkillCD then
			HotbarSystem.SkillCD.pending = nil
		end
		HotbarSystem.RollbackLastSkillCooldown(now)
		return
	end

	-- BUG-298: Remove Trap (skillId=48) server result confirmation (works for hotkey+Current, Cursor, and Macro; no sawCursor required)
	local txt = nil
	local isRemoveTrapResult = (tid == 502377 or tid == 502372 or tid == 502370 or tid == 502369 or tid == 1005385)
	if (not isRemoveTrapResult) and rawW and rawW ~= L"" then
		txt = (Artemis and Artemis.S and Artemis.S(rawW)) or WStringToString(rawW) or ""
		if txt ~= "" then
			local low = string.lower(txt)
			if string.find(txt, "解除に失敗したが、幸いトラップは発動しなかった", 1, true)
				or string.find(txt, "トラップを解除", 1, true)
				or string.find(txt, "罠を解除", 1, true)
				or string.find(txt, "トラップは無効", 1, true)
				or string.find(low, "render the trap harmless", 1, true)
				or string.find(low, "fail to disarm the trap", 1, true)
				or string.find(low, "trap is disabled", 1, true)
			then
				isRemoveTrapResult = true
			end
		end
	end
	if isRemoveTrapResult then
		if HotbarSystem.SkillCD then
			HotbarSystem.SkillCD.pending = nil
		end
		HotbarSystem.StartSkillCooldown(48, false)
		return
	end

	-- Confirmation for keyboard Target-Self / hotkey+Current (BUG-298: no longer requires sawCursor)
	local p = HotbarSystem.SkillCD and HotbarSystem.SkillCD.pending
	if p then
		if tid == 500817 or tid == 500814 or tid == 500612 or tid == 500615 or tid == 500616
			or tid == 1049532 or tid == 1049539 or tid == 1049540 then
			HotbarSystem.AdvancePendingSkillTarget(false)
		end
	end
end

-- BUG-032: First Aid Belt (EQPOS_WAIST = 12) bandage lookup & auto-target execution
function HotbarSystem.GetEquippedWaistContainerId()
	local slotIdx = (EquipmentData and EquipmentData.EQPOS_WAIST) or 12
	if not WindowData or not WindowData.PlayerEquipmentSlot then return 0 end
	if not WindowData.PlayerEquipmentSlot[slotIdx] and RegisterWindowData then
		pcall(RegisterWindowData, WindowData.PlayerEquipmentSlot.Type, slotIdx)
	end
	local eq = WindowData.PlayerEquipmentSlot[slotIdx]
	return (eq and tonumber(eq.objectId)) or 0
end

-- BUG-642: Bandage object types (3617 = 0x0E21 Clean Bandage, 3817 = 0x0EE9 alternate) & First Aid Belt detector
local BANDAGE_TYPE_SET = { [3617] = true, [3817] = true }

local function IsFirstAidBeltObject(objId)
	objId = tonumber(objId) or 0
	if objId <= 0 then return false end
	local inf   = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[objId]
	local props = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[objId]
	if ItemProperties and ItemProperties.IsFirstAidBeltItem then
		local okF, isBelt = pcall(ItemProperties.IsFirstAidBeltItem, inf, props)
		if okF and isBelt == true then
			return true
		end
	end
	if inf and inf.name and inf.name ~= L"" then
		local s = (Artemis and Artemis.S and Artemis.S(inf.name)) or tostring(inf.name)
		local low = string.lower(s)
		if string.find(low, "first aid belt", 1, true) or string.find(s, "応急処置ベルト", 1, true) then -- loc-skip:opl-match
			return true
		end
	end
	return false
end

local function GetSubBagItemList(cid)
	if not cid or cid <= 0 or not ContainerWindow then return nil end
	local list = ContainerWindow.KnownPlayerSubBagItems and ContainerWindow.KnownPlayerSubBagItems[cid]
	if type(list) == "table" then return list end
	list = ContainerWindow.KnownSubBagItems and ContainerWindow.KnownSubBagItems[cid]
	if type(list) == "table" then return list end
	return nil
end

function HotbarSystem.FindBandageInBackpackOrBelt()
	local bpId    = HotbarSystem.GetPlayerBackpackId() or 0
	local waistId = HotbarSystem.GetEquippedWaistContainerId() or 0
	local bpBandageId   = 0
	local beltBandageId = 0
	local waistLoaded   = false
	local hasUnloadedBelt = false
	local unloadedBeltId  = 0
	local metaTbl = (ContainerWindow and ContainerWindow.KnownSubBagItemMeta) or nil

	local function resolveObjType(oid, rawIt)
		local inf = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
		local ot = inf and tonumber(inf.objectType) or 0
		if ot <= 0 and metaTbl and metaTbl[oid] then
			ot = tonumber(metaTbl[oid].objectType) or 0
		end
		if ot <= 0 and type(rawIt) == "table" then
			ot = tonumber(rawIt.objectType) or 0
		end
		return ot
	end

	local function isContainerLoaded(cid)
		if not cid or cid <= 0 then return false end
		if WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[cid] then
			return true
		end
		return GetSubBagItemList(cid) ~= nil
	end

	local function findInContainer(cid, requireOwnershipCheck)
		if not cid or cid <= 0 then return 0 end
		local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[cid]
		if cData and type(cData.ContainedItems) == "table" then
			local n = tonumber(cData.numItems) or #cData.ContainedItems
			for i = 1, n do
				local it = cData.ContainedItems[i]
				local oid = it and tonumber(it.objectId) or 0
				if oid > 0 and BANDAGE_TYPE_SET[resolveObjType(oid, it)] then
					return oid
				end
			end
		end
		local cachedList = GetSubBagItemList(cid)
		if cachedList then
			for i = 1, #cachedList do
				local oid = tonumber(cachedList[i]) or 0
				if oid > 0 and BANDAGE_TYPE_SET[resolveObjType(oid, nil)] then
					if (not requireOwnershipCheck) or (not DoesPlayerHaveItem) or DoesPlayerHaveItem(oid) then
						return oid
					end
				end
			end
		end
		return 0
	end

	-- 1. Main backpack directly
	if bpId > 0 then
		bpBandageId = findInContainer(bpId, false)

		-- 2. All sub-containers & unequipped First Aid Belts in backpack hierarchy (live + KnownPlayerSubBagItems cache)
		if bpBandageId == 0 and WindowData and WindowData.ContainerWindow then
			for cid, _ in pairs(WindowData.ContainerWindow) do
				if type(cid) == "number" and cid > 0 and cid ~= bpId and cid ~= waistId then
					local inBp = (ContainerWindow and ContainerWindow.IsInPlayerBackpackHierarchy
						and ContainerWindow.IsInPlayerBackpackHierarchy(cid)) == true
					if inBp then
						bpBandageId = findInContainer(cid, false)
						if bpBandageId > 0 then break end
					end
				end
			end
		end
		if bpBandageId == 0 and ContainerWindow then
			local seenSub = {}
			local function scanSubMap(subMap)
				if type(subMap) ~= "table" then return end
				for cid, _ in pairs(subMap) do
					if type(cid) == "number" and cid > 0 and cid ~= bpId and cid ~= waistId and not seenSub[cid] then
						seenSub[cid] = true
						local owned = (not DoesPlayerHaveItem) or DoesPlayerHaveItem(cid)
						if owned then
							local found = findInContainer(cid, true)
							if found > 0 then
								bpBandageId = found
								return
							end
						end
					end
				end
			end
			scanSubMap(ContainerWindow.KnownPlayerSubBagItems)
			if bpBandageId == 0 then
				scanSubMap(ContainerWindow.KnownSubBagItems)
			end
		end

		-- Check if an unequipped First Aid Belt sits inside backpack with unloaded contents
		if bpBandageId == 0 then
			local bpData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[bpId]
			if bpData and type(bpData.ContainedItems) == "table" then
				local n = tonumber(bpData.numItems) or #bpData.ContainedItems
				for i = 1, n do
					local oid = bpData.ContainedItems[i] and tonumber(bpData.ContainedItems[i].objectId) or 0
					if oid > 0 and not isContainerLoaded(oid) and IsFirstAidBeltObject(oid) then
						hasUnloadedBelt = true
						unloadedBeltId  = oid
						break
					end
				end
			end
		end
	end

	-- 3. Equipped Waist container (First Aid Belt only — never misclassify normal waist gear like Crimson Cincture!)
	if waistId > 0 then
		if isContainerLoaded(waistId) then
			waistLoaded = true
			beltBandageId = findInContainer(waistId, false)
		elseif IsFirstAidBeltObject(waistId) then
			hasUnloadedBelt = true
			if unloadedBeltId == 0 then unloadedBeltId = waistId end
		end
	end

	return bpBandageId, beltBandageId, waistId, waistLoaded, hasUnloadedBelt, unloadedBeltId
end

-- [BUG-642] Total bandage count across backpack, sub-bags (incl. unequipped First Aid Belt) & equipped waist First Aid Belt
function HotbarSystem.CountBandagesInBackpackOrBelt()
	local bpId    = HotbarSystem.GetPlayerBackpackId() or 0
	local waistId = HotbarSystem.GetEquippedWaistContainerId() or 0
	local metaTbl = (ContainerWindow and ContainerWindow.KnownSubBagItemMeta) or nil
	local seenOid = {}
	local total   = 0

	local function addFromContainer(cid, requireOwnership)
		if not cid or cid <= 0 then return end
		local cData = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[cid]
		if cData and type(cData.ContainedItems) == "table" then
			local n = tonumber(cData.numItems) or #cData.ContainedItems
			for i = 1, n do
				local it = cData.ContainedItems[i]
				local oid = it and tonumber(it.objectId) or 0
				if oid > 0 and not seenOid[oid] then
					local inf = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
					local ot = (inf and tonumber(inf.objectType)) or (metaTbl and metaTbl[oid] and tonumber(metaTbl[oid].objectType)) or tonumber(it.objectType) or 0
					if BANDAGE_TYPE_SET[ot] then
						seenOid[oid] = true
						local qty = (inf and tonumber(inf.quantity)) or (metaTbl and metaTbl[oid] and tonumber(metaTbl[oid].quantity)) or 1
						total = total + math.max(1, qty)
					end
				end
			end
		end
		local cachedList = GetSubBagItemList(cid)
		if cachedList then
			for i = 1, #cachedList do
				local oid = tonumber(cachedList[i]) or 0
				if oid > 0 and not seenOid[oid] then
					if (not requireOwnership) or (not DoesPlayerHaveItem) or DoesPlayerHaveItem(oid) then
						local inf = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
						local ot = (inf and tonumber(inf.objectType)) or (metaTbl and metaTbl[oid] and tonumber(metaTbl[oid].objectType)) or 0
						if BANDAGE_TYPE_SET[ot] then
							seenOid[oid] = true
							local qty = (inf and tonumber(inf.quantity)) or (metaTbl and metaTbl[oid] and tonumber(metaTbl[oid].quantity)) or 1
							total = total + math.max(1, qty)
						end
					end
				end
			end
		end
	end

	if bpId > 0 then
		addFromContainer(bpId, false)
		if WindowData and WindowData.ContainerWindow then
			for cid, _ in pairs(WindowData.ContainerWindow) do
				if type(cid) == "number" and cid > 0 and cid ~= bpId and cid ~= waistId then
					local inBp = (ContainerWindow and ContainerWindow.IsInPlayerBackpackHierarchy
						and ContainerWindow.IsInPlayerBackpackHierarchy(cid)) == true
					if inBp then addFromContainer(cid, false) end
				end
			end
		end
		if ContainerWindow then
			for _, subMap in ipairs({ ContainerWindow.KnownPlayerSubBagItems, ContainerWindow.KnownSubBagItems }) do
				if type(subMap) == "table" then
					for cid, _ in pairs(subMap) do
						if type(cid) == "number" and cid > 0 and cid ~= bpId and cid ~= waistId then
							if (not DoesPlayerHaveItem) or DoesPlayerHaveItem(cid) then
								addFromContainer(cid, true)
							end
						end
					end
				end
			end
		end
	end
	if waistId > 0 then
		addFromContainer(waistId, false)
	end
	return total
end

function HotbarSystem.TryConsumePendingBandageTarget()
	local p = HotbarSystem.PendingBandageAutoTarget
	if not p then return false end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if now >= (p.expireAt or 0) then
		HotbarSystem.PendingBandageAutoTarget = nil
		return false
	end
	if WindowData and WindowData.Cursor and WindowData.Cursor.target == true then
		local tgtId = p.targetId
		HotbarSystem.PendingBandageAutoTarget = nil
		if tgtId and tgtId > 0 and HandleSingleLeftClkTarget then
			pcall(HandleSingleLeftClkTarget, tgtId)
		end
		return true
	end
	return false
end

-- [BUG-647] Bandage Re-Apply Guard (Healing Buff 1069 / Veterinary Buff 1101)
-- Default ON for both Healing and Veterinary; configurable independently in Settings -> Skills -> Healing & Veterinary.
local BANDAGE_GUARD_KEYS = {
	healing    = "BandageGuardHealing",
	veterinary = "BandageGuardVeterinary",
}

function HotbarSystem.IsBandageGuardEnabled(kind)
	local key = BANDAGE_GUARD_KEYS[kind]
	if not key then return false end
	HotbarSystem._BandageGuardCache = HotbarSystem._BandageGuardCache or {}
	if HotbarSystem._BandageGuardCache[key] ~= nil then
		return HotbarSystem._BandageGuardCache[key] == true
	end
	local val = true
	if Artemis and Artemis.Settings and Artemis.Settings[key] ~= nil then
		val = (Artemis.Settings[key] == true)
	elseif Artemis and Artemis.DataStore and Artemis.DataStore.LoadBoolean then
		val = (Artemis.DataStore.LoadBoolean(key, true) == true)
	end
	HotbarSystem._BandageGuardCache[key] = val
	if Artemis then
		Artemis.Settings = Artemis.Settings or {}
		Artemis.Settings[key] = val
	end
	return val
end

function HotbarSystem.SetBandageGuardEnabled(kind, enabled)
	local key = BANDAGE_GUARD_KEYS[kind]
	if not key then return false end
	local b = (enabled == true)
	HotbarSystem._BandageGuardCache = HotbarSystem._BandageGuardCache or {}
	HotbarSystem._BandageGuardCache[key] = b
	if Artemis then
		Artemis.Settings = Artemis.Settings or {}
		Artemis.Settings[key] = b
		if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
			Artemis.DataStore.SaveBoolean(key, b)
		end
	end
	return b
end

-- [BUG-648] Live bandage-in-progress buff session tracker (prevents zombie HasTimer==false permanent locks)
HotbarSystem._BandageBuffState = HotbarSystem._BandageBuffState or {}

function HotbarSystem.OnBandageBuffAdded(buffId, hasTimer, tSec)
	buffId = tonumber(buffId) or 0
	if buffId ~= 1069 and buffId ~= 1101 then return end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local sec = tonumber(tSec) or 0
	local expireAt = (hasTimer == true and sec > 0) and (now + sec + 0.5) or (now + 12.0)
	HotbarSystem._BandageBuffState = HotbarSystem._BandageBuffState or {}
	HotbarSystem._BandageBuffState[buffId] = {
		startedAt = now,
		expireAt  = expireAt,
		hasTimer  = (hasTimer == true),
	}
end

function HotbarSystem.OnBandageBuffRemoved(buffId)
	buffId = tonumber(buffId) or 0
	if HotbarSystem._BandageBuffState then
		HotbarSystem._BandageBuffState[buffId] = nil
	end
end

function HotbarSystem.ClearActiveBandageBuffState(purgeNoTimerBuffIcon)
	if HotbarSystem._BandageBuffState then
		HotbarSystem._BandageBuffState[1069] = nil
		HotbarSystem._BandageBuffState[1101] = nil
	end
	HotbarSystem.BandageDelayTime = 0
	if purgeNoTimerBuffIcon == true and BuffDebuff and BuffDebuff.BuffData and BuffDebuff.HandleBuffRemoved then
		for _, bid in ipairs({ 1069, 1101 }) do
			local bd = BuffDebuff.BuffData[bid]
			if bd and bd.HasTimer ~= true then
				pcall(BuffDebuff.HandleBuffRemoved, bid)
			end
		end
	end
end

local function IsBandageBuffActiveNow(buffId)
	local bd = BuffDebuff and BuffDebuff.BuffData and BuffDebuff.BuffData[buffId]
	if not bd then
		if HotbarSystem._BandageBuffState then
			HotbarSystem._BandageBuffState[buffId] = nil
		end
		return false, 0
	end
	if bd.HasTimer == true then
		local rem = tonumber(BuffDebuff.Timers and BuffDebuff.Timers[buffId]) or 0
		if rem <= 0 then
			if HotbarSystem._BandageBuffState then
				HotbarSystem._BandageBuffState[buffId] = nil
			end
			return false, 0 -- Safety guard against permanent lock if expired buff lingers
		end
		return true, rem
	end
	-- [BUG-648] HasTimer ~= true (e.g. Veterinary [1101] without timer or legacy restored zombie):
	-- Require live-received session record AND enforce 12s max cap; otherwise purge zombie immediately!
	local st = HotbarSystem._BandageBuffState and HotbarSystem._BandageBuffState[buffId]
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if (not st) or (now >= (tonumber(st.expireAt) or 0)) then
		if HotbarSystem._BandageBuffState then
			HotbarSystem._BandageBuffState[buffId] = nil
		end
		if BuffDebuff and BuffDebuff.HandleBuffRemoved then
			pcall(BuffDebuff.HandleBuffRemoved, buffId)
		end
		return false, 0
	end
	return true, math.max(0.1, st.expireAt - now)
end

function HotbarSystem.GetActiveBandageBlockInfo()
	if HotbarSystem.IsBandageGuardEnabled("healing") then
		local active, rem = IsBandageBuffActiveNow(1069)
		if active then
			return true, "healing", rem
		end
	end
	if HotbarSystem.IsBandageGuardEnabled("veterinary") then
		local active, rem = IsBandageBuffActiveNow(1101)
		if active then
			return true, "veterinary", rem
		end
	end
	return false, nil, 0
end

local function NotifyBandageGuardBlocked(kind, rem)
	if not (WindowUtils and WindowUtils.ChatPrint) then return end
	local nowT = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local lastAt = tonumber(HotbarSystem._LastBandageGuardMsgAt) or -999
	if (nowT - lastAt) < 1.5 then return end
	HotbarSystem._LastBandageGuardMsgAt = nowT

	local W = (Artemis and Artemis.W) or towstring
	local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local msg
	if kind == "veterinary" then
		if rem and rem > 0 then
			msg = isEn
				and string.format("[Bandage] Veterinary bandage already in progress (%.1fs left).", rem)
				or  string.format("[包帯] 獣医学の包帯を巻き中です（残り %.1f秒）", rem)
		else
			msg = isEn
				and "[Bandage] Veterinary bandage already in progress."
				or  "[包帯] 獣医学の包帯を巻き中です。"
		end
	else
		if rem and rem > 0 then
			msg = isEn
				and string.format("[Bandage] Healing bandage already in progress (%.1fs left).", rem)
				or  string.format("[包帯] 治療の包帯を巻き中です（残り %.1f秒）", rem)
		else
			msg = isEn
				and "[Bandage] Healing bandage already in progress."
				or  "[包帯] 治療の包帯を巻き中です。"
		end
	end
	WindowUtils.ChatPrint(W(msg), SystemData.ChatLogFilters.SYSTEM)
end

function HotbarSystem.UseBandageWithTarget(mode, storedTargetId)
	-- [BUG-647] Bandage Re-Apply Guard (Healing Buff 1069 / Veterinary Buff 1101)
	local blocked, blockKind, blockRem = HotbarSystem.GetActiveBandageBlockInfo()
	if blocked then
		NotifyBandageGuardBlocked(blockKind, blockRem)
		return false
	end

	local W = (Artemis and Artemis.W) or towstring
	local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local bpB, beltB, waistId, waistLoaded, hasUnloadedBelt, unloadedBeltId = HotbarSystem.FindBandageInBackpackOrBelt()

	-- Priority 1: Backpack has bandages -> use native fast path for self / current target
	if bpB > 0 and (mode == "self" or mode == "target" or mode == "current") then
		if mode == "self" and UserActionBandageSelf then
			pcall(UserActionBandageSelf)
			return true
		elseif (mode == "target" or mode == "current") and UserActionBandageSelectedTarget then
			pcall(UserActionBandageSelectedTarget)
			return true
		end
	end

	local useId = (bpB > 0) and bpB or beltB
	if useId > 0 then
		local tgtId = 0
		if mode == "self" then
			tgtId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
		elseif mode == "stored" then
			tgtId = tonumber(storedTargetId) or 0
		elseif mode == "target" or mode == "current" then
			tgtId = (WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId)) or 0
		end
		local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		if tgtId > 0 then
			HotbarSystem.PendingBandageAutoTarget = {
				targetId = tgtId,
				expireAt = now + 2.0,
			}
		else
			HotbarSystem.PendingBandageAutoTarget = nil
		end
		if UserActionUseItem then
			pcall(UserActionUseItem, useId, false)
		end
		HotbarSystem.TryConsumePendingBandageTarget()
		return true
	end

	if hasUnloadedBelt then
		-- [BUG-644] One-shot silent auto-load fallback so next press works immediately even if LoginSubBagScan is OFF
		if unloadedBeltId and unloadedBeltId > 0 and ContainerWindow and ContainerWindow.RequestSilentSingleSubBagOpen then
			pcall(ContainerWindow.RequestSilentSingleSubBagOpen, unloadedBeltId)
		end
		if WindowUtils and WindowUtils.ChatPrint then
			local msg = isEn
				and "[Bandage] First Aid Belt contents are not loaded yet. Open the belt once to enable belt bandage macros."
				or "[包帯] 応急処置ベルトの中身が未読込です。ベルトを一度開くとマクロで自動使用できます。"
			WindowUtils.ChatPrint(W(msg), SystemData.ChatLogFilters.SYSTEM)
		end
		return false
	end

	if WindowUtils and WindowUtils.ChatPrint then
		local msg = isEn and "[Bandage] No bandages found in backpack or First Aid Belt." or "[包帯] バックパック・応急処置ベルト内に包帯が見つかりません。"
		WindowUtils.ChatPrint(W(msg), SystemData.ChatLogFilters.SYSTEM)
	end
	return false
end

function HotbarSystem.UseBandageSelf()
	return HotbarSystem.UseBandageWithTarget("self")
end

function HotbarSystem.UseBandageTarget()
	return HotbarSystem.UseBandageWithTarget("target")
end

-- BUG-409: Distance-aware Fukiya / Ninja Belt (Shuriken) auto-targeting & smart fallback
local function FindChargedNinjaWeapon(kind)
	if HotbarSystem._TestNinjaHooks and type(HotbarSystem._TestNinjaHooks.findWeapon) == "function" then
		return HotbarSystem._TestNinjaHooks.findWeapon(kind)
	end
	local objType = (kind == "fukiya") and 10154 or 10128
	local bestOid, bestObj, bestInfo = HotbarSystem.FindBestMatchingObjectInBackpack(nil, 0, objType, -1, 0, nil)
	if not bestOid or bestOid <= 0 then
		return 0, nil, nil
	end
	-- Guard against bestZeroCharged (all copies 0ch)
	if bestInfo and bestInfo.charges ~= nil and (tonumber(bestInfo.charges) or 0) <= 0 then
		return 0, nil, nil
	end
	return bestOid, bestObj, bestInfo
end

local function GetNinjaCurrentTargetInfo()
	if HotbarSystem._TestNinjaHooks and type(HotbarSystem._TestNinjaHooks.getTarget) == "function" then
		return HotbarSystem._TestNinjaHooks.getTarget()
	end
	local ct = WindowData and WindowData.CurrentTarget
	if not ct then return 0, false, nil end
	local tid = tonumber(ct.TargetId) or 0
	if tid <= 0 or ct.HasTarget == false then
		return 0, false, nil
	end
	local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if pid > 0 and tid == pid then
		return tid, true, 0
	end
	local dist = GetDistanceFromPlayer and tonumber(GetDistanceFromPlayer(tid)) or nil
	if dist ~= nil and dist >= 0 and dist <= 60 then
		return tid, true, dist
	end
	if DoesPlayerHaveItem and DoesPlayerHaveItem(tid) then
		return tid, true, 0
	end
	return tid, false, nil
end

local function NinjaChatWarn(jaMsg, enMsg)
	if not (WindowUtils and WindowUtils.ChatPrint) then return end
	local W = (Artemis and Artemis.W) or towstring
	local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	WindowUtils.ChatPrint(W(isEn and enMsg or jaMsg), SystemData.ChatLogFilters.SYSTEM)
end

function HotbarSystem.TryConsumePendingNinjaTarget()
	local p = HotbarSystem.PendingNinjaAutoTarget
	if not p then return false end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if now >= (p.expireAt or 0) then
		HotbarSystem.PendingNinjaAutoTarget = nil
		return false
	end
	if now < (p.minAt or 0) then
		return false
	end
	if WindowData and WindowData.Cursor and WindowData.Cursor.target == true then
		local tgtId = p.targetId
		HotbarSystem.PendingNinjaAutoTarget = nil
		if tgtId and tgtId > 0 and HandleSingleLeftClkTarget then
			pcall(HandleSingleLeftClkTarget, tgtId)
		end
		return true
	end
	return false
end

local function FireNinjaWeapon(useId, tgtId)
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local minAt = now
	-- Guard: cancel any stale pre-existing target cursor so we never consume an unrelated cursor
	if WindowData and WindowData.Cursor and WindowData.Cursor.target == true and HandleSingleLeftClkTarget then
		pcall(HandleSingleLeftClkTarget, 0)
		minAt = now + 0.04
	end
	if tgtId and tgtId > 0 then
		HotbarSystem.PendingNinjaAutoTarget = {
			targetId = tgtId,
			minAt    = minAt,
			expireAt = now + 2.0,
		}
	else
		HotbarSystem.PendingNinjaAutoTarget = nil
	end
	if UserActionUseItem then
		pcall(UserActionUseItem, useId, false)
	end
	HotbarSystem.ScheduleSlotChargeRefresh(nil, useId)
	HotbarSystem.TryConsumePendingNinjaTarget()
	return true
end

-- [BUG-489 / BUG-617] Runner Macro definitions for Actions 5766 / 5767 / 5768.
-- Note: Action 5768 uses "ShurikenBelt_Auto" (NOT "NinjaBelt_Auto", which is owned by NinjaBeltCrafter).
HotbarSystem.NINJA_RUNNER_DEFS = {
	[5766] = {
		actionId   = 5766,
		runnerName = L"NinjaRange_Auto",
		iconId     = 890087,
		mode       = "distance",
		maxDist    = 4,
		speech     = "script HotbarSystem.UseNinjaByDistance(4)",
		titleJa    = "吹き矢 / 手裏剣 距離自動切替 (現在タゲ)",
		bodyJa     = "現在ターゲットとの距離が4マス以下なら毒吹き矢、5マス以上または未ターゲット時は毒手裏剣ベルトを自動選択して発射します（重複射程・残弾ゼロ時は自動フォールバック。カーソル表示は毒吹き矢5767／毒手裏剣ベルト5768の右クリックから切替可能）。",
	},
	[5767] = {
		actionId      = 5767,
		runnerName    = L"Fukiya_Auto",
		iconId        = 890088,
		mode          = "fukiya",
		speech        = "script HotbarSystem.UseFukiyaTarget(true)",
		titleJa       = "毒吹き矢を使用 (現在タゲ)",
		bodyJa        = "バックパック1〜2階層の残チャージ最少の吹き矢を自動選択し、現在のターゲットへ発射します（残弾0・3〜5マス時は手裏剣へフォールバック）。右クリックで「カーソル表示」へ切替可能。",
		titleJaCursor = "毒吹き矢を使用 (カーソル)",
		bodyJaCursor  = "バックパック1〜2階層の残チャージ最少の吹き矢を自動選択し、ターゲットカーソルを表示します（有効射程: 0〜5マス／手裏剣への自動切替なし）。右クリックで「現在のターゲット」へ切替可能。",
	},
	[5768] = {
		actionId      = 5768,
		runnerName    = L"ShurikenBelt_Auto",
		iconId        = 890085,
		mode          = "belt",
		speech        = "script HotbarSystem.UseNinjaBeltTarget(true)",
		titleJa       = "毒手裏剣ベルトを使用 (現在タゲ)",
		bodyJa        = "腰装備優先・バッグ1〜2階層の残弾あり忍者ベルトを自動選択し、現在のターゲットへ手裏剣を投擲します（未ターゲット時は手動カーソル起動）。右クリックで「カーソル表示」へ切替可能。",
		titleJaCursor = "毒手裏剣ベルトを使用 (カーソル)",
		bodyJaCursor  = "腰装備優先・バッグ1〜2階層の残弾あり忍者ベルトを自動選択し、ターゲットカーソルを表示します（有効射程: 3〜10マス／吹き矢への自動切替なし）。右クリックで「現在のターゲット」へ切替可能。",
	},
}

local function ResolveNinjaFukiya(allowFallback, dryRun, targetMode)
	local fkId = FindChargedNinjaWeapon("fukiya")
	-- BUG-617: Explicit Cursor mode skips current-target / range / shuriken-fallback checks and opens TARGETTYPE_CURSOR directly
	if targetMode == "cursor" then
		if fkId > 0 then
			return fkId, 0
		end
		if dryRun ~= true then
			NinjaChatWarn(
				"[吹き矢] 残弾のある吹き矢がありません。",
				"[Fukiya] No loaded Fukiya found."
			)
		end
		return 0, 0
	end

	local fb = (allowFallback ~= false)
	local tgtId, exists, dist = GetNinjaCurrentTargetInfo()

	if tgtId > 0 and exists then
		if dist ~= nil and dist > 10 then
			if dryRun ~= true then
				NinjaChatWarn(
					string.format("[忍具] 対象が射程外です（距離: %dマス / 最大10マス）", dist),
					string.format("[Ninja] Target out of range (dist: %d / max 10 tiles)", dist)
				)
			end
			return 0, 0
		end
		if fkId > 0 and (dist == nil or dist <= 5) then
			return fkId, tgtId
		end
		if fb and (dist == nil or (dist >= 3 and dist <= 10)) then
			local beltId = FindChargedNinjaWeapon("belt")
			if beltId > 0 then
				return beltId, tgtId
			end
		end
		if dryRun ~= true then
			if fkId <= 0 then
				NinjaChatWarn(
					"[吹き矢] 残弾のある吹き矢がありません。",
					"[Fukiya] No loaded Fukiya found."
				)
			else
				NinjaChatWarn(
					string.format("[吹き矢] 射程外です（距離: %dマス / 吹き矢最大5マス）", tonumber(dist) or 0),
					string.format("[Fukiya] Out of Fukiya range (dist: %d / max 5 tiles)", tonumber(dist) or 0)
				)
			end
		end
		return 0, 0
	end

	-- No current target -> open manual target cursor with loaded Fukiya
	if fkId > 0 then
		return fkId, 0
	end
	if dryRun ~= true then
		NinjaChatWarn(
			"[吹き矢] 残弾のある吹き矢がありません。",
			"[Fukiya] No loaded Fukiya found."
		)
	end
	return 0, 0
end

local function ResolveNinjaBelt(allowFallback, dryRun, targetMode)
	local beltId = FindChargedNinjaWeapon("belt")
	-- BUG-617: Explicit Cursor mode skips current-target / range / fukiya-fallback checks and opens TARGETTYPE_CURSOR directly
	if targetMode == "cursor" then
		if beltId > 0 then
			return beltId, 0
		end
		if dryRun ~= true then
			NinjaChatWarn(
				"[手裏剣] 残弾のある忍者ベルトがありません。",
				"[Shuriken] No loaded Ninja Belt found."
			)
		end
		return 0, 0
	end

	local fb = (allowFallback ~= false)
	local tgtId, exists, dist = GetNinjaCurrentTargetInfo()

	if tgtId > 0 and exists then
		if dist ~= nil and dist > 10 then
			if dryRun ~= true then
				NinjaChatWarn(
					string.format("[忍具] 対象が射程外です（距離: %dマス / 最大10マス）", dist),
					string.format("[Ninja] Target out of range (dist: %d / max 10 tiles)", dist)
				)
			end
			return 0, 0
		end
		if beltId > 0 and (dist == nil or dist >= 3 or not fb) then
			return beltId, tgtId
		end
		if fb and (dist == nil or dist <= 5) then
			local fkId = FindChargedNinjaWeapon("fukiya")
			if fkId > 0 then
				return fkId, tgtId
			end
		end
		if beltId > 0 then
			return beltId, tgtId
		end
		if dryRun ~= true then
			NinjaChatWarn(
				"[手裏剣] 残弾のある忍者ベルトがありません。",
				"[Shuriken] No loaded Ninja Belt found."
			)
		end
		return 0, 0
	end

	-- No current target (confirmed spec): open manual target cursor with loaded Shuriken (Ninja Belt)
	if beltId > 0 then
		return beltId, 0
	end
	if dryRun ~= true then
		NinjaChatWarn(
			"[手裏剣] 残弾のある忍者ベルトがありません。",
			"[Shuriken] No loaded Ninja Belt found."
		)
	end
	return 0, 0
end

-- [BUG-489 / BUG-617] Pure resolver for native TYPE_USE_ITEM emission (never calls Lua UserActionUseItem).
-- Returns: useId (0 if unavailable / out of range), tgtId (0 if manual cursor)
function HotbarSystem.ResolveNinjaNativeUse(actionId, fukiyaMaxDist, dryRun, targetMode)
	actionId = tonumber(actionId) or 5766
	local mode = (targetMode == "cursor" and (actionId == 5767 or actionId == 5768)) and "cursor" or "current"
	if actionId == 5767 then
		return ResolveNinjaFukiya(mode ~= "cursor", dryRun, mode)
	elseif actionId == 5768 then
		return ResolveNinjaBelt(mode ~= "cursor", dryRun, mode)
	end
	local maxD = tonumber(fukiyaMaxDist) or 4
	local tgtId, exists, dist = GetNinjaCurrentTargetInfo()
	if tgtId > 0 and exists and dist ~= nil and dist <= maxD then
		return ResolveNinjaFukiya(true, dryRun, "current")
	end
	return ResolveNinjaBelt(true, dryRun, "current")
end

-- [BUG-489] Emits C++ native TYPE_USE_ITEM(useId) into a macro slot (bypasses Lua [+0x5c2] input guard).
function HotbarSystem.EmitNinjaNativeMacroStep(barId, mIdx, fallbackSubIdx, useId, tgtId, iconId, isPrecompile)
	useId = tonumber(useId) or 0
	tgtId = tonumber(tgtId) or 0
	if useId <= 0 or not UserActionMacroAddNewAction or not SystemData or not SystemData.UserAction then
		return false
	end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local minAt = now
	if isPrecompile ~= true then
		-- Guard: cancel any stale pre-existing target cursor so we never consume an unrelated cursor
		if WindowData and WindowData.Cursor and WindowData.Cursor.target == true and HandleSingleLeftClkTarget then
			pcall(HandleSingleLeftClkTarget, 0)
			minAt = now + 0.04
		end
	end

	pcall(UserActionMacroAddNewAction, barId, mIdx, SystemData.UserAction.TYPE_USE_ITEM, useId, 0)
	local actualSlot = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or fallbackSubIdx or 2
	if not actualSlot or actualSlot <= 0 then actualSlot = fallbackSubIdx or 2 end
	if iconId and iconId > 0 and UserActionSetIconId then
		pcall(UserActionSetIconId, barId, mIdx, actualSlot, iconId)
	end

	local TT = SystemData.Hotbar and SystemData.Hotbar.TargetType
	local legacyTgt = (SystemData.Settings and SystemData.Settings.GameOptions and SystemData.Settings.GameOptions.legacyTargeting == true)
	local okHT, hasTT = false, false
	if UserActionHasTargetType then
		okHT, hasTT = pcall(UserActionHasTargetType, barId, mIdx, actualSlot)
	end

	if tgtId > 0 then
		if okHT and hasTT == true and not legacyTgt and TT and UserActionSetTargetType then
			-- Exclusive: C++ TARGETTYPE_CURRENT consumes 0x6C immediately; keep PendingNinjaAutoTarget nil to avoid double-click
			if isPrecompile ~= true then
				HotbarSystem.PendingNinjaAutoTarget = nil
			end
			pcall(UserActionSetTargetType, barId, mIdx, actualSlot, TT.TARGETTYPE_CURRENT)
		elseif isPrecompile ~= true then
			HotbarSystem.PendingNinjaAutoTarget = {
				targetId = tgtId,
				minAt    = minAt,
				expireAt = now + 2.0,
			}
		end
	else
		if isPrecompile ~= true then
			HotbarSystem.PendingNinjaAutoTarget = nil
		end
		if okHT and hasTT == true and TT and UserActionSetTargetType then
			pcall(UserActionSetTargetType, barId, mIdx, actualSlot, TT.TARGETTYPE_CURSOR)
		end
	end

	if isPrecompile ~= true then
		HotbarSystem.ScheduleSlotChargeRefresh(nil, useId)
	end
	return true
end

function HotbarSystem.UseFukiyaTarget(allowFallback, targetMode)
	local mode = (targetMode == "cursor") and "cursor" or "current"
	local useId, tgtId = ResolveNinjaFukiya(allowFallback, false, mode)
	if useId > 0 then
		return FireNinjaWeapon(useId, tgtId)
	end
	return false
end

function HotbarSystem.UseNinjaBeltTarget(allowFallback, targetMode)
	local mode = (targetMode == "cursor") and "cursor" or "current"
	local useId, tgtId = ResolveNinjaBelt(allowFallback, false, mode)
	if useId > 0 then
		return FireNinjaWeapon(useId, tgtId)
	end
	return false
end

function HotbarSystem.UseNinjaByDistance(fukiyaMaxDist)
	local useId, tgtId = HotbarSystem.ResolveNinjaNativeUse(5766, fukiyaMaxDist, false)
	if useId > 0 then
		return FireNinjaWeapon(useId, tgtId)
	end
	return false
end

----------------------------------------------------------------
-- [BUG-476 / BUG-479] Client-side Auto-Arm Weapon Ability (Action 5769: WWA)
-- Because UOSA.exe's UserActionUseWeaponAbility (0x00540900) enforces a strict
-- C++ input guard ([+0x5c2] != 0, mouse-direct-click only), Action 5769 emits
-- native C++ TYPE_WEAPON_ABILITY(1/2) steps dynamically via:
--   1. MacroStudio's synchronous ArtemisMacro.Run(macroId) runtime
--   2. Standalone 2-step Runner Macro "WWA_Auto" on direct hotbar placement
-- Keeps WWA armed when already active (non-toggle) and guards rapid taps with
-- a 0.25s round-trip debounce cleared immediately upon ABILITY_RESET.
----------------------------------------------------------------
HotbarSystem.WWA_ACTION_ID         = 5769
HotbarSystem.WWA_ICON_ID           = 890090
HotbarSystem.WWA_RUNNER_NAME       = L"WWA_Auto"
HotbarSystem.ActiveWeaponAbilityId = HotbarSystem.ActiveWeaponAbilityId or 0
HotbarSystem.LastAutoWwaSentAt     = HotbarSystem.LastAutoWwaSentAt or 0
HotbarSystem.LastAutoWwaSlot       = HotbarSystem.LastAutoWwaSlot or 0
HotbarSystem.IsPopulatingWwaMacro  = false

function HotbarSystem.EnsureWeaponAbilityHooks()
	if HotbarSystem._HookedWeaponAbilityTracker or not EquipmentData then
		return
	end
	HotbarSystem._HookedWeaponAbilityTracker = true

	if type(EquipmentData.ActivateAbility) == "function" then
		local origActivate = EquipmentData.ActivateAbility
		EquipmentData.ActivateAbility = function(...)
			local gd = GameData and GameData.Abilities
			local abType = gd and gd.ActiveAbilityType
			if SystemData and SystemData.UserAction and abType == SystemData.UserAction.TYPE_WEAPON_ABILITY then
				local abId = tonumber(gd.ActiveAbility) or 0
				HotbarSystem.ActiveWeaponAbilityId = abId
				if abId == 13 then
					HotbarSystem.LastAutoWwaSentAt = 0
				end
			else
				HotbarSystem.ActiveWeaponAbilityId = 0
				HotbarSystem.LastAutoWwaSentAt     = 0
				HotbarSystem.LastAutoWwaSlot       = 0
			end
			return origActivate(...)
		end
	end

	if type(EquipmentData.ResetAbility) == "function" then
		local origReset = EquipmentData.ResetAbility
		EquipmentData.ResetAbility = function(...)
			HotbarSystem.ActiveWeaponAbilityId = 0
			HotbarSystem.LastAutoWwaSentAt     = 0
			HotbarSystem.LastAutoWwaSlot       = 0
			return origReset(...)
		end
	end

	if type(EquipmentData.UpdateWeaponAbilities) == "function" then
		local origUpdate = EquipmentData.UpdateWeaponAbilities
		EquipmentData.UpdateWeaponAbilities = function(initialize, keepActiveTracker, ...)
			local instId = WindowData and WindowData.UpdateInstanceId
			if not keepActiveTracker and (initialize == true
				or (EquipmentData.EQPOS_RIGHTHAND and instId == EquipmentData.EQPOS_RIGHTHAND)
				or (EquipmentData.EQPOS_LEFTHAND and instId == EquipmentData.EQPOS_LEFTHAND))
			then
				HotbarSystem.ActiveWeaponAbilityId = 0
				HotbarSystem.LastAutoWwaSentAt     = 0
				HotbarSystem.LastAutoWwaSlot       = 0
			end
			return origUpdate(initialize, keepActiveTracker, ...)
		end
	end

	-- [BUG-631] Rebind "Root" events after wrapping so UOSA C++ invokes the wrapped Lua functions
	if type(EquipmentData.RebindRootWeaponAbilityEvents) == "function" then
		pcall(EquipmentData.RebindRootWeaponAbilityEvents)
	end
end

local function ResolveWeaponAbilityIdForSlot(slot)
	local id = 0
	if type(GetWeaponAbilityId) == "function" then
		local ok, v = pcall(GetWeaponAbilityId, slot)
		if ok then id = tonumber(v) or 0 end
	end
	if id <= 0 and EquipmentData then
		if type(EquipmentData.GetWeaponAbilityId) == "function" then
			local ok, v = pcall(EquipmentData.GetWeaponAbilityId, slot)
			if ok then id = tonumber(v) or 0 end
		end
		if id <= 0 and type(EquipmentData.CurrentWeaponAbilities) == "table" then
			id = tonumber(EquipmentData.CurrentWeaponAbilities[slot]) or 0
		end
	end
	return id
end

-- [BUG-479] Resolves native TYPE_WEAPON_ABILITY slot (1 = Primary, 2 = Secondary, 0 = skip/no-op).
-- When dryRun == true (compile-time pre-emit), does NOT consume LastAutoWwaSentAt debounce timestamp.
function HotbarSystem.ResolveAutoWeaponAbilitySlot(targetAbilityId, dryRun)
	targetAbilityId = tonumber(targetAbilityId) or 0
	if targetAbilityId <= 0 then
		return 0
	end

	HotbarSystem.EnsureWeaponAbilityHooks()

	-- 1. Do nothing while dead (ghost)
	if type(IsPlayerDead) == "function" then
		local okDead, dead = pcall(IsPlayerDead)
		if okDead and dead == true then
			return 0
		end
	end

	-- 2. Auto-detect Primary (1) / Secondary (2) slot carrying targetAbilityId
	local primaryId   = ResolveWeaponAbilityIdForSlot(1)
	local secondaryId = ResolveWeaponAbilityIdForSlot(2)
	local targetSlot  = 0
	if primaryId == targetAbilityId then
		targetSlot = 1
	elseif secondaryId == targetAbilityId then
		targetSlot = 2
	else
		return 0
	end

	-- 3. Non-toggle guard: already armed -> skip so WWA stays ON
	if (tonumber(HotbarSystem.ActiveWeaponAbilityId) or 0) == targetAbilityId then
		return 0
	end

	-- 4. Round-trip debounce (0.25s) while waiting for ABILITY_DISPLAY_ACTIVE
	local now = (Interface and tonumber(Interface.TimeSinceLogin))
		or (Artemis and Artemis.Scheduler and tonumber(Artemis.Scheduler.TotalTime))
		or 0
	local elapsed = now - (tonumber(HotbarSystem.LastAutoWwaSentAt) or 0)
	if (tonumber(HotbarSystem.LastAutoWwaSlot) or 0) == targetSlot and elapsed >= 0 and elapsed < 0.25 then
		return 0
	end

	if not dryRun then
		HotbarSystem.LastAutoWwaSentAt = now
		HotbarSystem.LastAutoWwaSlot   = targetSlot
	end
	return targetSlot
end

function HotbarSystem.ResolveAutoWwaNativeSlot(dryRun)
	return HotbarSystem.ResolveAutoWeaponAbilitySlot(13, dryRun)
end

-- Direct mouse-click compatibility entry (fallback when invoked directly under C++ click guard)
function HotbarSystem.ArmWeaponAbilityById(targetAbilityId)
	local targetSlot = HotbarSystem.ResolveAutoWeaponAbilitySlot(targetAbilityId, false)
	if targetSlot == 0 then
		return ((tonumber(HotbarSystem.ActiveWeaponAbilityId) or 0) == (tonumber(targetAbilityId) or 0))
	end
	if type(UserActionUseWeaponAbility) == "function" then
		pcall(UserActionUseWeaponAbility, targetSlot)
		return true
	end
	return false
end

function HotbarSystem.ArmWhirlwindAttack()
	return HotbarSystem.ArmWeaponAbilityById(13)
end

-- [BUG-479] Standalone 2-step native Runner Macro ("WWA_Auto") for direct hotbar placement of Action 5769
local function CollectActiveHotbarIdsForWwa()
	local ids = {}
	local seen = {}
	if SystemData and SystemData.Hotbar and type(SystemData.Hotbar.HotbarIds) == "table" then
		for _, id in pairs(SystemData.Hotbar.HotbarIds) do
			local n = tonumber(id) or 0
			if n > 0 and not seen[n] then
				seen[n] = true
				ids[#ids + 1] = n
			end
		end
	end
	local maxHb = (HotbarSystem and tonumber(HotbarSystem.MAX_HOTBAR_ID)) or 50
	for id = 1, maxHb do
		if not seen[id] and DoesWindowNameExist and DoesWindowNameExist("Hotbar" .. tostring(id)) then
			seen[id] = true
			ids[#ids + 1] = id
		end
	end
	return ids
end

local function ReadWwaSpeechStr(hbId, idx, sub)
	if not UserActionSpeechGetText then return "" end
	local ok, raw = pcall(UserActionSpeechGetText, hbId, idx, sub or 0)
	if not ok or not raw or raw == L"" then return "" end
	return (Artemis and Artemis.S and Artemis.S(raw)) or (WStringToString and WStringToString(raw)) or tostring(raw)
end

function HotbarSystem.IsWwaRunnerMacroIndex(macroIndex)
	macroIndex = tonumber(macroIndex) or 0
	if macroIndex <= 0 then return false end
	local barId = (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	local nameW = UserActionMacroGetName and UserActionMacroGetName(barId, macroIndex)
	if nameW and nameW == HotbarSystem.WWA_RUNNER_NAME then
		return true
	end
	local step1 = ReadWwaSpeechStr(barId, macroIndex, 1)
	if step1 ~= "" and string.find(step1, "HotbarSystem.PrepareWwaRunner", 1, true) ~= nil then
		return true
	end
	return false
end

function HotbarSystem.IsWwaRunnerSlot(hotbarId, itemIndex, subIndex)
	hotbarId  = tonumber(hotbarId) or 0
	itemIndex = tonumber(itemIndex) or 0
	subIndex  = tonumber(subIndex) or 0
	if hotbarId <= 0 or itemIndex <= 0 then return false end
	local staticMacroId = (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	if hotbarId == staticMacroId and subIndex == 0 then
		return HotbarSystem.IsWwaRunnerMacroIndex(itemIndex)
	end
	if not SystemData or not SystemData.UserAction or not UserActionGetType or not UserActionGetId then
		return false
	end
	local okT, aType = pcall(UserActionGetType, hotbarId, itemIndex, subIndex)
	if okT and aType == SystemData.UserAction.TYPE_MACRO_REFERENCE then
		local okI, mId = pcall(UserActionGetId, hotbarId, itemIndex, subIndex)
		mId = okI and tonumber(mId) or 0
		if mId > 0 and MacroSystemGetMacroIndexById then
			local mIdx = tonumber(MacroSystemGetMacroIndexById(mId)) or 0
			return HotbarSystem.IsWwaRunnerMacroIndex(mIdx)
		end
	end
	return false
end

function HotbarSystem.PrepareWwaRunner(macroId)
	macroId = tonumber(macroId) or 0
	if macroId <= 0 or not MacroSystemGetMacroIndexById or not SystemData or not SystemData.UserAction then
		return
	end
	local mIdx = tonumber(MacroSystemGetMacroIndexById(macroId)) or 0
	if mIdx <= 0 or not HotbarSystem.IsWwaRunnerMacroIndex(mIdx) then
		return
	end
	local barId = (SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	HotbarSystem.IsPopulatingWwaMacro = true

	local numActs = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or 0
	if UserActionMacroRemoveAction and numActs >= 2 then
		for s = numActs, 2, -1 do
			pcall(UserActionMacroRemoveAction, barId, mIdx, s)
		end
	end

	local slot = HotbarSystem.ResolveAutoWwaNativeSlot(false)
	if (slot == 1 or slot == 2) and UserActionMacroAddNewAction then
		pcall(UserActionMacroAddNewAction, barId, mIdx, SystemData.UserAction.TYPE_WEAPON_ABILITY, slot, 0)
		if UserActionSetIconId then
			pcall(UserActionSetIconId, barId, mIdx, 2, HotbarSystem.WWA_ICON_ID)
		end
	elseif UserActionMacroAddNewAction then
		pcall(UserActionMacroAddNewAction, barId, mIdx, SystemData.UserAction.TYPE_DELAY, 0, 0)
		if UserActionDelaySetDelay then
			pcall(UserActionDelaySetDelay, barId, mIdx, 2, 0.0)
		end
	end

	HotbarSystem.IsPopulatingWwaMacro = false
end

function HotbarSystem.PopulateWwaRunnerMacro(macroIndex)
	macroIndex = tonumber(macroIndex) or 0
	if macroIndex <= 0 or not SystemData or not SystemData.UserAction or not UserActionMacroAddNewAction then
		return 0
	end
	local barId = (SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	local okId, rawId = pcall(UserActionGetId, barId, macroIndex, 0)
	local macroId = okId and tonumber(rawId) or 0
	if macroId <= 0 then return 0 end

	HotbarSystem.IsPopulatingWwaMacro = true
	local numActs = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, macroIndex))) or 0
	if UserActionMacroRemoveAction and numActs >= 1 then
		for s = numActs, 1, -1 do
			pcall(UserActionMacroRemoveAction, barId, macroIndex, s)
		end
	end

	-- Step 1: Resolve WWA slot synchronously and rewrite Step 2 before C++ executes it
	pcall(UserActionMacroAddNewAction, barId, macroIndex, SystemData.UserAction.TYPE_SPEECH_USER_COMMAND, HotbarSystem.WWA_ACTION_ID, 0)
	if UserActionSpeechSetText then
		pcall(UserActionSpeechSetText, barId, macroIndex, 1, StringToWString(string.format("script HotbarSystem.PrepareWwaRunner(%d)", macroId)))
	end
	-- Step 2: Safe placeholder so C++ always sees numActions >= 2
	pcall(UserActionMacroAddNewAction, barId, macroIndex, SystemData.UserAction.TYPE_DELAY, 0, 0)
	if UserActionDelaySetDelay then
		pcall(UserActionDelaySetDelay, barId, macroIndex, 2, 0.0)
	end

	if UserActionMacroSetName then
		pcall(UserActionMacroSetName, barId, macroIndex, HotbarSystem.WWA_RUNNER_NAME)
	end
	if UserActionMacroSetRepeatEnabled then
		pcall(UserActionMacroSetRepeatEnabled, barId, macroIndex, false)
	end
	if UserActionSetIconId then
		pcall(UserActionSetIconId, barId, macroIndex, 0, HotbarSystem.WWA_ICON_ID)
	end

	HotbarSystem.IsPopulatingWwaMacro = false
	return macroId
end

function HotbarSystem.CleanupOrphanedWwaRunnerMacros()
	if HotbarSystem.IsPopulatingWwaMacro or not MacroSystemGetNumMacros or not MacroSystemDeleteMacroItem or not SystemData or not SystemData.UserAction then
		return
	end
	local referenced = {}
	if HotbarHasItem and UserActionGetType and UserActionGetId then
		for _, hbId in ipairs(CollectActiveHotbarIdsForWwa()) do
			for slot = 1, 12 do
				if HotbarHasItem(hbId, slot) then
					local okT, aType = pcall(UserActionGetType, hbId, slot, 0)
					if okT and aType == SystemData.UserAction.TYPE_MACRO_REFERENCE then
						local okI, mId = pcall(UserActionGetId, hbId, slot, 0)
						mId = okI and tonumber(mId) or 0
						if mId > 0 then referenced[mId] = true end
					end
				end
			end
		end
	end

	local barId = (SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	local numMacros = tonumber(MacroSystemGetNumMacros()) or 0
	local deletedAny = false
	for mIdx = numMacros, 1, -1 do
		local mName = UserActionMacroGetName and UserActionMacroGetName(barId, mIdx) or L""
		if mName == HotbarSystem.WWA_RUNNER_NAME then
			local okI, mId = pcall(UserActionGetId, barId, mIdx, 0)
			mId = okI and tonumber(mId) or 0
			if mId <= 0 or not referenced[mId] then
				pcall(MacroSystemDeleteMacroItem, mIdx)
				deletedAny = true
			end
		end
	end
	if deletedAny and MacroWindow and MacroWindow.DisplayMacroList and DoesWindowNameExist and DoesWindowNameExist("MacroWindow") and WindowGetShowing("MacroWindow") then
		pcall(MacroWindow.DisplayMacroList)
	end
end

function HotbarSystem.EnsureWwaRunnerOnSlot(hotbarId, itemIndex)
	hotbarId  = tonumber(hotbarId) or 0
	itemIndex = tonumber(itemIndex) or 0
	if hotbarId <= 0 or itemIndex <= 0 or not SystemData or not SystemData.UserAction or not MacroSystemAddMacroItem or not HotbarCreateNewAction then
		return false
	end

	local barId = (SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	local reuseIdx = 0
	if UserActionGetType and UserActionGetId then
		local okT, curType = pcall(UserActionGetType, hotbarId, itemIndex, 0)
		local okI, curId   = pcall(UserActionGetId, hotbarId, itemIndex, 0)
		curId = okI and tonumber(curId) or 0
		if okT and curType == SystemData.UserAction.TYPE_MACRO_REFERENCE and curId > 0 and MacroSystemGetMacroIndexById then
			local candIdx = tonumber(MacroSystemGetMacroIndexById(curId)) or 0
			if candIdx > 0 and HotbarSystem.IsWwaRunnerMacroIndex(candIdx) then
				local shared = false
				if HotbarHasItem then
					for _, hbId in ipairs(CollectActiveHotbarIdsForWwa()) do
						for s = 1, 12 do
							if not (hbId == hotbarId and s == itemIndex) and HotbarHasItem(hbId, s) then
								local ok2, t2 = pcall(UserActionGetType, hbId, s, 0)
								local ok3, i2 = pcall(UserActionGetId, hbId, s, 0)
								if ok2 and t2 == SystemData.UserAction.TYPE_MACRO_REFERENCE and ok3 and (tonumber(i2) or 0) == curId then
									shared = true
									break
								end
							end
						end
						if shared then break end
					end
				end
				if not shared then
					reuseIdx = candIdx
				end
			end
		end
	end

	local mIdx = reuseIdx
	if mIdx <= 0 then
		mIdx = tonumber(MacroSystemAddMacroItem()) or 0
		if mIdx <= 0 then return false end
		if UserActionMacroSetName then
			pcall(UserActionMacroSetName, barId, mIdx, HotbarSystem.WWA_RUNNER_NAME)
		end
	end

	local macroId = HotbarSystem.PopulateWwaRunnerMacro(mIdx)
	if not macroId or macroId <= 0 then return false end

	if reuseIdx <= 0 then
		pcall(HotbarCreateNewAction, SystemData.UserAction.TYPE_MACRO_REFERENCE, macroId, HotbarSystem.WWA_ICON_ID, hotbarId, itemIndex)
	end

	local element = "Hotbar" .. tostring(hotbarId) .. "Button" .. tostring(itemIndex)
	if DoesWindowNameExist and DoesWindowNameExist(element) then
		if Hotbar and Hotbar.SetHotbarItem then
			pcall(Hotbar.SetHotbarItem, hotbarId, itemIndex)
		elseif HotbarSystem.RegisterAction then
			pcall(HotbarSystem.RegisterAction, element, hotbarId, itemIndex, 0)
		end
		if HotbarSystem.SetHotbarIcon then
			pcall(HotbarSystem.SetHotbarIcon, element, HotbarSystem.WWA_ICON_ID)
		end
	end

	HotbarSystem.CleanupOrphanedWwaRunnerMacros()
	return true
end

function HotbarSystem.ScanAndMigrateWwaSlots()
	if HotbarSystem.IsPopulatingWwaMacro or not SystemData or not SystemData.UserAction then
		return
	end
	if HotbarHasItem and UserActionGetType and UserActionGetId then
		for _, hbId in ipairs(CollectActiveHotbarIdsForWwa()) do
			for slot = 1, 12 do
				if HotbarHasItem(hbId, slot) then
					local okT, aType = pcall(UserActionGetType, hbId, slot, 0)
					local okI, aId   = pcall(UserActionGetId, hbId, slot, 0)
					aId = okI and tonumber(aId) or 0
					if okT and aType ~= SystemData.UserAction.TYPE_MACRO_REFERENCE then
						local sp = ReadWwaSpeechStr(hbId, slot, 0)
						if aId == HotbarSystem.WWA_ACTION_ID or (sp ~= "" and string.find(sp, "HotbarSystem.ArmWhirlwindAttack", 1, true) ~= nil) then
							HotbarSystem.EnsureWwaRunnerOnSlot(hbId, slot)
						end
					end
				end
			end
		end
	end
	HotbarSystem.CleanupOrphanedWwaRunnerMacros()
end

function HotbarSystem.ShowWwaRunnerTooltip(windowName, slotWin, hotbarId, itemIndex, bindingText)
	if not HotbarSystem.IsWwaRunnerSlot(hotbarId, itemIndex, 0) then
		return false
	end
	local aData = ActionsWindow and ActionsWindow.ActionData and ActionsWindow.ActionData[HotbarSystem.WWA_ACTION_ID]
	local W = (Artemis and Artemis.W) or StringToWString
	local titleW = (aData and aData.nameString) or W("WWAを自動セット (解除防止)")
	local bodyW  = (aData and aData.detailString) or W("現在装備している武器のPrimary/SecondaryからWhirlwind Attack (WWA)を自動判別してセットします。既にWWAが点灯中なら解除せず維持し、WWA非対応武器では何もしません。")
	if ItemProperties and ItemProperties.SetActiveItem then
		ItemProperties.SetActiveItem({
			windowName = windowName or slotWin or "ActionsWindow",
			itemId     = HotbarSystem.WWA_ACTION_ID,
			detail     = ItemProperties.DETAIL_LONG,
			itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
			binding    = bindingText or L"",
			title      = titleW,
			body       = bodyW,
		})
		return true
	end
	return false
end

----------------------------------------------------------------
-- [BUG-489] Standalone 2-step native Runner Macros for Actions 5766 / 5767 / 5768
-- ("NinjaRange_Auto" / "Fukiya_Auto" / "ShurikenBelt_Auto")
-- Bypasses UOSA.exe UserActionUseItem (0x00541a30) C++ input guard [+0x5c2] != 0
-- so hotkeys (e.g. Left Control+A) and macros fire Fukiya / Ninja Belt reliably.
----------------------------------------------------------------
-- [BUG-617] Parse / format Step 1 speech command for Ninja runner macros (supports optional 3rd arg "cursor")
function HotbarSystem.ParseNinjaRunnerStep1(step1)
	if type(step1) ~= "string" or step1 == "" then
		return nil, "current"
	end
	local mAid, rest = string.match(step1, "HotbarSystem%.PrepareNinjaRunner%(%s*%d+%s*,%s*(%d+)(.-)%)")
	local aid = mAid and tonumber(mAid) or nil
	if not aid or not HotbarSystem.NINJA_RUNNER_DEFS[aid] then
		return nil, "current"
	end
	local mode = "current"
	if (aid == 5767 or aid == 5768) and rest and string.find(rest, "cursor", 1, true) ~= nil then
		mode = "cursor"
	end
	return aid, mode
end

function HotbarSystem.FormatNinjaRunnerStep1(macroId, actionId, targetMode)
	macroId  = tonumber(macroId) or 0
	actionId = tonumber(actionId) or 5766
	if (actionId == 5767 or actionId == 5768) and targetMode == "cursor" then
		return string.format('script HotbarSystem.PrepareNinjaRunner(%d,%d,"cursor")', macroId, actionId)
	end
	return string.format("script HotbarSystem.PrepareNinjaRunner(%d,%d)", macroId, actionId)
end

function HotbarSystem.GetNinjaRunnerActionIdByMacroIndex(macroIndex)
	macroIndex = tonumber(macroIndex) or 0
	if macroIndex <= 0 then return nil end
	local barId = (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	local step1 = ReadWwaSpeechStr(barId, macroIndex, 1)
	if step1 ~= "" then
		local aid = HotbarSystem.ParseNinjaRunnerStep1(step1)
		if aid then
			return aid
		end
	end
	local nameW = UserActionMacroGetName and UserActionMacroGetName(barId, macroIndex)
	if nameW and nameW ~= L"" then
		for aid, def in pairs(HotbarSystem.NINJA_RUNNER_DEFS) do
			if nameW == def.runnerName then
				return aid
			end
		end
	end
	return nil
end

function HotbarSystem.GetNinjaRunnerTargetModeByMacroIndex(macroIndex)
	macroIndex = tonumber(macroIndex) or 0
	if macroIndex <= 0 then return "current" end
	local barId = (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	local step1 = ReadWwaSpeechStr(barId, macroIndex, 1)
	local aid, mode = HotbarSystem.ParseNinjaRunnerStep1(step1)
	if aid == 5767 or aid == 5768 then
		return mode
	end
	return "current"
end

function HotbarSystem.GetNinjaRunnerTargetMode(hotbarId, itemIndex, subIndex)
	hotbarId  = tonumber(hotbarId) or 0
	itemIndex = tonumber(itemIndex) or 0
	subIndex  = tonumber(subIndex) or 0
	if hotbarId <= 0 or itemIndex <= 0 then return "current" end
	local staticMacroId = (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	if hotbarId == staticMacroId and subIndex == 0 then
		return HotbarSystem.GetNinjaRunnerTargetModeByMacroIndex(itemIndex)
	end
	if not SystemData or not SystemData.UserAction or not UserActionGetType or not UserActionGetId then
		return "current"
	end
	local okT, aType = pcall(UserActionGetType, hotbarId, itemIndex, subIndex)
	if okT and aType == SystemData.UserAction.TYPE_MACRO_REFERENCE then
		local okI, mId = pcall(UserActionGetId, hotbarId, itemIndex, subIndex)
		mId = okI and tonumber(mId) or 0
		if mId > 0 and MacroSystemGetMacroIndexById then
			local mIdx = tonumber(MacroSystemGetMacroIndexById(mId)) or 0
			return HotbarSystem.GetNinjaRunnerTargetModeByMacroIndex(mIdx)
		end
	end
	return "current"
end

function HotbarSystem.IsNinjaRunnerMacroIndex(macroIndex)
	return HotbarSystem.GetNinjaRunnerActionIdByMacroIndex(macroIndex) ~= nil
end

function HotbarSystem.GetNinjaRunnerActionId(hotbarId, itemIndex, subIndex)
	hotbarId  = tonumber(hotbarId) or 0
	itemIndex = tonumber(itemIndex) or 0
	subIndex  = tonumber(subIndex) or 0
	if hotbarId <= 0 or itemIndex <= 0 then return nil end
	local staticMacroId = (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	if hotbarId == staticMacroId and subIndex == 0 then
		return HotbarSystem.GetNinjaRunnerActionIdByMacroIndex(itemIndex)
	end
	if not SystemData or not SystemData.UserAction or not UserActionGetType or not UserActionGetId then
		return nil
	end
	local okT, aType = pcall(UserActionGetType, hotbarId, itemIndex, subIndex)
	if okT and aType == SystemData.UserAction.TYPE_MACRO_REFERENCE then
		local okI, mId = pcall(UserActionGetId, hotbarId, itemIndex, subIndex)
		mId = okI and tonumber(mId) or 0
		if mId > 0 and MacroSystemGetMacroIndexById then
			local mIdx = tonumber(MacroSystemGetMacroIndexById(mId)) or 0
			return HotbarSystem.GetNinjaRunnerActionIdByMacroIndex(mIdx)
		end
	end
	return nil
end

function HotbarSystem.IsNinjaRunnerSlot(hotbarId, itemIndex, subIndex)
	return HotbarSystem.GetNinjaRunnerActionId(hotbarId, itemIndex, subIndex) ~= nil
end

function HotbarSystem.PrepareNinjaRunner(macroId, actionId, targetMode)
	macroId  = tonumber(macroId) or 0
	actionId = tonumber(actionId) or 5766
	local def = HotbarSystem.NINJA_RUNNER_DEFS[actionId]
	if macroId <= 0 or not def or not MacroSystemGetMacroIndexById or not SystemData or not SystemData.UserAction then
		return
	end
	local mIdx = tonumber(MacroSystemGetMacroIndexById(macroId)) or 0
	if mIdx <= 0 or not HotbarSystem.IsNinjaRunnerMacroIndex(mIdx) then
		return
	end
	local barId = (SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	HotbarSystem.IsPopulatingNinjaMacro = true

	local numActs = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or 0
	if UserActionMacroRemoveAction and numActs >= 2 then
		for s = numActs, 2, -1 do
			pcall(UserActionMacroRemoveAction, barId, mIdx, s)
		end
	end

	local mode = (targetMode == "cursor" and (actionId == 5767 or actionId == 5768)) and "cursor" or "current"
	local useId, tgtId = HotbarSystem.ResolveNinjaNativeUse(actionId, def.maxDist or 4, false, mode)
	if useId and useId > 0 then
		HotbarSystem.EmitNinjaNativeMacroStep(barId, mIdx, 2, useId, tgtId, def.iconId, false)
	elseif UserActionMacroAddNewAction then
		HotbarSystem.PendingNinjaAutoTarget = nil
		pcall(UserActionMacroAddNewAction, barId, mIdx, SystemData.UserAction.TYPE_DELAY, 0, 0)
		if UserActionDelaySetDelay then
			pcall(UserActionDelaySetDelay, barId, mIdx, 2, 0.0)
		end
	end

	HotbarSystem.IsPopulatingNinjaMacro = false
end

function HotbarSystem.PopulateNinjaRunnerMacro(macroIndex, actionId, targetMode)
	macroIndex = tonumber(macroIndex) or 0
	actionId   = tonumber(actionId) or 5766
	local def  = HotbarSystem.NINJA_RUNNER_DEFS[actionId]
	if macroIndex <= 0 or not def or not SystemData or not SystemData.UserAction or not UserActionMacroAddNewAction then
		return 0
	end
	local barId = (SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	local okId, rawId = pcall(UserActionGetId, barId, macroIndex, 0)
	local macroId = okId and tonumber(rawId) or 0
	if macroId <= 0 then return 0 end

	HotbarSystem.IsPopulatingNinjaMacro = true
	local numActs = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, macroIndex))) or 0
	if UserActionMacroRemoveAction and numActs >= 1 then
		for s = numActs, 1, -1 do
			pcall(UserActionMacroRemoveAction, barId, macroIndex, s)
		end
	end

	-- Step 1: Resolve loaded Fukiya/Ninja Belt synchronously and rewrite Step 2 before C++ executes it
	pcall(UserActionMacroAddNewAction, barId, macroIndex, SystemData.UserAction.TYPE_SPEECH_USER_COMMAND, actionId, 0)
	if UserActionSpeechSetText then
		pcall(UserActionSpeechSetText, barId, macroIndex, 1, StringToWString(HotbarSystem.FormatNinjaRunnerStep1(macroId, actionId, targetMode)))
	end
	-- Step 2: Safe placeholder so C++ always sees numActions >= 2
	pcall(UserActionMacroAddNewAction, barId, macroIndex, SystemData.UserAction.TYPE_DELAY, 0, 0)
	if UserActionDelaySetDelay then
		pcall(UserActionDelaySetDelay, barId, macroIndex, 2, 0.0)
	end

	if UserActionMacroSetName then
		pcall(UserActionMacroSetName, barId, macroIndex, def.runnerName)
	end
	if UserActionMacroSetRepeatEnabled then
		pcall(UserActionMacroSetRepeatEnabled, barId, macroIndex, false)
	end
	if UserActionSetIconId then
		pcall(UserActionSetIconId, barId, macroIndex, 0, def.iconId)
	end

	HotbarSystem.IsPopulatingNinjaMacro = false
	return macroId
end

function HotbarSystem.CleanupOrphanedNinjaRunnerMacros()
	if HotbarSystem.IsPopulatingNinjaMacro or not MacroSystemGetNumMacros or not MacroSystemDeleteMacroItem or not SystemData or not SystemData.UserAction then
		return
	end
	local referenced = {}
	if HotbarHasItem and UserActionGetType and UserActionGetId then
		for _, hbId in ipairs(CollectActiveHotbarIdsForWwa()) do
			for slot = 1, 12 do
				if HotbarHasItem(hbId, slot) then
					local okT, aType = pcall(UserActionGetType, hbId, slot, 0)
					if okT and aType == SystemData.UserAction.TYPE_MACRO_REFERENCE then
						local okI, mId = pcall(UserActionGetId, hbId, slot, 0)
						mId = okI and tonumber(mId) or 0
						if mId > 0 then referenced[mId] = true end
					end
				end
			end
		end
	end

	local barId = (SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	local numMacros = tonumber(MacroSystemGetNumMacros()) or 0
	local deletedAny = false
	for mIdx = numMacros, 1, -1 do
		if HotbarSystem.IsNinjaRunnerMacroIndex(mIdx) then
			local okI, mId = pcall(UserActionGetId, barId, mIdx, 0)
			mId = okI and tonumber(mId) or 0
			if mId <= 0 or not referenced[mId] then
				pcall(MacroSystemDeleteMacroItem, mIdx)
				deletedAny = true
			end
		end
	end
	if deletedAny and MacroWindow and MacroWindow.DisplayMacroList and DoesWindowNameExist and DoesWindowNameExist("MacroWindow") and WindowGetShowing("MacroWindow") then
		pcall(MacroWindow.DisplayMacroList)
	end
end

function HotbarSystem.EnsureNinjaRunnerOnSlot(hotbarId, itemIndex, actionId, targetModeOverride)
	hotbarId  = tonumber(hotbarId) or 0
	itemIndex = tonumber(itemIndex) or 0
	actionId  = tonumber(actionId) or 5766
	local def = HotbarSystem.NINJA_RUNNER_DEFS[actionId]
	if hotbarId <= 0 or itemIndex <= 0 or not def or not SystemData or not SystemData.UserAction or not MacroSystemAddMacroItem or not HotbarCreateNewAction then
		return false
	end

	-- Preserve existing hotkey binding (e.g. Left Control+A) across slot migration
	local savedKeyW   = nil
	local savedShortW = nil
	if SystemData.Hotbar and SystemData.Hotbar[hotbarId] then
		local hb = SystemData.Hotbar[hotbarId]
		if hb.Bindings and hb.Bindings[itemIndex] and hb.Bindings[itemIndex] ~= L"" then
			savedKeyW = hb.Bindings[itemIndex]
		end
		if hb.BindingDisplayStrings and hb.BindingDisplayStrings[itemIndex] and hb.BindingDisplayStrings[itemIndex] ~= L"" then
			savedShortW = hb.BindingDisplayStrings[itemIndex]
		end
	end

	local barId = (SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	local reuseIdx = 0
	local preservedMode = "current"
	if UserActionGetType and UserActionGetId then
		local okT, curType = pcall(UserActionGetType, hotbarId, itemIndex, 0)
		local okI, curId   = pcall(UserActionGetId, hotbarId, itemIndex, 0)
		curId = okI and tonumber(curId) or 0
		if okT and curType == SystemData.UserAction.TYPE_MACRO_REFERENCE and curId > 0 and MacroSystemGetMacroIndexById then
			local candIdx = tonumber(MacroSystemGetMacroIndexById(curId)) or 0
			if candIdx > 0 and HotbarSystem.GetNinjaRunnerActionIdByMacroIndex(candIdx) == actionId then
				preservedMode = HotbarSystem.GetNinjaRunnerTargetModeByMacroIndex(candIdx)
				local shared = false
				if HotbarHasItem then
					for _, hbId in ipairs(CollectActiveHotbarIdsForWwa()) do
						for s = 1, 12 do
							if not (hbId == hotbarId and s == itemIndex) and HotbarHasItem(hbId, s) then
								local ok2, t2 = pcall(UserActionGetType, hbId, s, 0)
								local ok3, i2 = pcall(UserActionGetId, hbId, s, 0)
								if ok2 and t2 == SystemData.UserAction.TYPE_MACRO_REFERENCE and ok3 and (tonumber(i2) or 0) == curId then
									shared = true
									break
								end
							end
						end
						if shared then break end
					end
				end
				if not shared then
					reuseIdx = candIdx
				end
			end
		end
	end

	local effectiveMode = (targetModeOverride == "cursor" or targetModeOverride == "current")
		and targetModeOverride
		or preservedMode
	if actionId ~= 5767 and actionId ~= 5768 then
		effectiveMode = "current"
	end

	local mIdx = reuseIdx
	if mIdx <= 0 then
		mIdx = tonumber(MacroSystemAddMacroItem()) or 0
		if mIdx <= 0 then return false end
		if UserActionMacroSetName then
			pcall(UserActionMacroSetName, barId, mIdx, def.runnerName)
		end
	end

	local macroId = HotbarSystem.PopulateNinjaRunnerMacro(mIdx, actionId, effectiveMode)
	if not macroId or macroId <= 0 then return false end

	if reuseIdx <= 0 then
		pcall(HotbarCreateNewAction, SystemData.UserAction.TYPE_MACRO_REFERENCE, macroId, def.iconId, hotbarId, itemIndex)
	end

	-- Restore hotkey binding if HotbarCreateNewAction cleared it
	if savedKeyW and savedKeyW ~= L"" and SystemData.Hotbar and SystemData.Hotbar[hotbarId] then
		local hb = SystemData.Hotbar[hotbarId]
		local curKeyW = (hb.Bindings and hb.Bindings[itemIndex]) or L""
		if curKeyW ~= savedKeyW and HotbarSystem.BindKey and SystemData.BindType then
			pcall(HotbarSystem.BindKey, hotbarId, itemIndex, SystemData.BindType.BINDTYPE_HOTBAR, savedKeyW, savedShortW or savedKeyW)
		end
	end

	local element = "Hotbar" .. tostring(hotbarId) .. "Button" .. tostring(itemIndex)
	if DoesWindowNameExist and DoesWindowNameExist(element) then
		if Hotbar and Hotbar.SetHotbarItem then
			pcall(Hotbar.SetHotbarItem, hotbarId, itemIndex)
		elseif HotbarSystem.RegisterAction then
			pcall(HotbarSystem.RegisterAction, element, hotbarId, itemIndex, 0)
		end
		if HotbarSystem.SetHotbarIcon then
			pcall(HotbarSystem.SetHotbarIcon, element, def.iconId)
		end
		if HotbarSystem.UpdateTargetTypeIndicator then
			pcall(HotbarSystem.UpdateTargetTypeIndicator, element, hotbarId, itemIndex, 0)
		end
	end

	HotbarSystem.CleanupOrphanedNinjaRunnerMacros()
	return true
end

-- [BUG-617] Per-slot "current" <-> "cursor" target mode setter for Actions 5767 & 5768.
-- Automatically isolates shared runner macros into a dedicated copy so multiple identical slots remain independent.
function HotbarSystem.SetNinjaRunnerTargetMode(hotbarId, itemIndex, mode)
	hotbarId  = tonumber(hotbarId) or 0
	itemIndex = tonumber(itemIndex) or 0
	if hotbarId <= 0 or itemIndex <= 0 then return false end
	local aid = HotbarSystem.GetNinjaRunnerActionId(hotbarId, itemIndex, 0)
	if aid ~= 5767 and aid ~= 5768 then
		return false
	end
	local normMode = (mode == "cursor") and "cursor" or "current"

	local barId = (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	local isShared = false
	local curMacroId = 0
	local curMacroIdx = 0
	if UserActionGetType and UserActionGetId and MacroSystemGetMacroIndexById and SystemData and SystemData.UserAction then
		local okT, aType = pcall(UserActionGetType, hotbarId, itemIndex, 0)
		local okI, mId   = pcall(UserActionGetId, hotbarId, itemIndex, 0)
		curMacroId = (okT and aType == SystemData.UserAction.TYPE_MACRO_REFERENCE and okI) and (tonumber(mId) or 0) or 0
		if curMacroId > 0 then
			curMacroIdx = tonumber(MacroSystemGetMacroIndexById(curMacroId)) or 0
			if HotbarHasItem then
				for _, hbId in ipairs(CollectActiveHotbarIdsForWwa()) do
					for s = 1, 12 do
						if not (hbId == hotbarId and s == itemIndex) and HotbarHasItem(hbId, s) then
							local ok2, t2 = pcall(UserActionGetType, hbId, s, 0)
							local ok3, i2 = pcall(UserActionGetId, hbId, s, 0)
							if ok2 and t2 == SystemData.UserAction.TYPE_MACRO_REFERENCE and ok3 and (tonumber(i2) or 0) == curMacroId then
								isShared = true
								break
							end
						end
					end
					if isShared then break end
				end
			end
		end
	end

	if isShared or curMacroIdx <= 0 or curMacroId <= 0 then
		if not HotbarSystem.EnsureNinjaRunnerOnSlot(hotbarId, itemIndex, aid, normMode) then
			return false
		end
	elseif UserActionSpeechSetText then
		HotbarSystem.IsPopulatingNinjaMacro = true
		pcall(UserActionSpeechSetText, barId, curMacroIdx, 1, StringToWString(HotbarSystem.FormatNinjaRunnerStep1(curMacroId, aid, normMode)))
		HotbarSystem.IsPopulatingNinjaMacro = false
	end

	local element = "Hotbar" .. tostring(hotbarId) .. "Button" .. tostring(itemIndex)
	if HotbarSystem.UpdateTargetTypeIndicator and DoesWindowNameExist and DoesWindowNameExist(element) then
		pcall(HotbarSystem.UpdateTargetTypeIndicator, element, hotbarId, itemIndex, 0)
	end
	return true
end

function HotbarSystem.ScanAndMigrateNinjaSlots()
	if HotbarSystem.IsPopulatingNinjaMacro or not SystemData or not SystemData.UserAction then
		return
	end
	if HotbarHasItem and UserActionGetType and UserActionGetId then
		for _, hbId in ipairs(CollectActiveHotbarIdsForWwa()) do
			for slot = 1, 12 do
				if HotbarHasItem(hbId, slot) then
					local okT, aType = pcall(UserActionGetType, hbId, slot, 0)
					local okI, aId   = pcall(UserActionGetId, hbId, slot, 0)
					aId = okI and tonumber(aId) or 0
					if okT and aType ~= SystemData.UserAction.TYPE_MACRO_REFERENCE then
						local migrateAid = nil
						if HotbarSystem.NINJA_RUNNER_DEFS[aId] then
							migrateAid = aId
						else
							local sp = ReadWwaSpeechStr(hbId, slot, 0)
							if sp ~= "" then
								if string.find(sp, "HotbarSystem.UseNinjaByDistance", 1, true) ~= nil then
									migrateAid = 5766
								elseif string.find(sp, "HotbarSystem.UseFukiyaTarget", 1, true) ~= nil then
									migrateAid = 5767
								elseif string.find(sp, "HotbarSystem.UseNinjaBeltTarget", 1, true) ~= nil then
									migrateAid = 5768
								end
							end
						end
						if migrateAid then
							HotbarSystem.EnsureNinjaRunnerOnSlot(hbId, slot, migrateAid)
						end
					end
				end
			end
		end
	end
	HotbarSystem.CleanupOrphanedNinjaRunnerMacros()
end

function HotbarSystem.ShowNinjaRunnerTooltip(windowName, slotWin, hotbarId, itemIndex, bindingText)
	local aid = HotbarSystem.GetNinjaRunnerActionId(hotbarId, itemIndex, 0)
	local def = aid and HotbarSystem.NINJA_RUNNER_DEFS[aid]
	if not def then
		return false
	end
	local W = (Artemis and Artemis.W) or StringToWString
	local mode = (HotbarSystem.GetNinjaRunnerTargetMode and HotbarSystem.GetNinjaRunnerTargetMode(hotbarId, itemIndex, 0)) or "current"
	local titleW, bodyW
	if (aid == 5767 or aid == 5768) and mode == "cursor" and def.titleJaCursor and def.bodyJaCursor then
		titleW = W(def.titleJaCursor)
		bodyW  = W(def.bodyJaCursor)
	else
		titleW = W(def.titleJa)
		bodyW  = W(def.bodyJa)
	end
	if ItemProperties and ItemProperties.SetActiveItem then
		ItemProperties.SetActiveItem({
			windowName = windowName or slotWin or "ActionsWindow",
			itemId     = aid,
			detail     = ItemProperties.DETAIL_LONG,
			itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
			binding    = bindingText or L"",
			title      = titleW,
			body       = bodyW,
		})
		return true
	end
	return false
end

----------------------------------------------------------------
-- [BUG-642] Standalone 2-step native Runner Macros for Actions 5760 / 5761
-- ("BandageSelf_Auto" / "BandageTarget_Auto")
-- Bypasses UOSA.exe UserActionUseItem (0x00541a30) C++ input guard [+0x5c2] != 0
-- so keyboard hotkeys (e.g. Left Control+R) reliably use bandages from backpack
-- OR First Aid Belt (waist or backpack) with native Self / Current / Cursor / Stored Target!
----------------------------------------------------------------
HotbarSystem.BANDAGE_RUNNER_DEFS = {
	[5760] = {
		actionId    = 5760,
		iconId      = 890105,
		runnerName  = L"BandageSelf_Auto",
		defaultMode = "self",
		titleJa     = "自分に包帯を巻く (ベルト対応)",
		bodyJa      = "バックパックまたは応急処置ベルト（腰装備・バッグ内）の包帯を自分自身に使用します（キーボード対応）。",
	},
	[5761] = {
		actionId    = 5761,
		iconId      = 890106,
		runnerName  = L"BandageTarget_Auto",
		defaultMode = "current",
		titleJa     = "選択ターゲットに包帯 (ベルト対応)",
		bodyJa      = "バックパックまたは応急処置ベルト（腰装備・バッグ内）の包帯を対象へ使用します（キーボード対応・右クリックで現在タゲ/カーソル/ターゲット登録/自分を切替可）。",
	},
}

local function NormalizeBandageMode(actionId, mode, storedTargetId)
	if tonumber(actionId) == 5760 then
		return "self", 0
	end
	local sid = tonumber(storedTargetId) or 0
	if mode == "cursor" then
		return "cursor", 0
	elseif mode == "self" then
		return "self", 0
	elseif mode == "stored" and sid > 0 then
		return "stored", sid
	end
	return "current", 0
end

function HotbarSystem.ParseBandageRunnerStep1(step1)
	if type(step1) ~= "string" or step1 == "" then
		return nil, "current", 0
	end
	local mAid, rest = string.match(step1, "HotbarSystem%.PrepareBandageRunner%(%s*%d+%s*,%s*(%d+)(.-)%)")
	local aid = mAid and tonumber(mAid) or nil
	if not aid or not HotbarSystem.BANDAGE_RUNNER_DEFS[aid] then
		return nil, "current", 0
	end
	local rawMode = rest and string.match(rest, '["\'](%a+)["\']') or nil
	local rawSid  = rest and string.match(rest, ",%s*(%d+)%s*$") or nil
	local mode, sid = NormalizeBandageMode(aid, rawMode, rawSid)
	return aid, mode, sid
end

function HotbarSystem.FormatBandageRunnerStep1(macroId, actionId, mode, storedTargetId)
	macroId  = tonumber(macroId) or 0
	actionId = tonumber(actionId) or 5761
	local normMode, normSid = NormalizeBandageMode(actionId, mode, storedTargetId)
	return string.format('script HotbarSystem.PrepareBandageRunner(%d,%d,"%s",%d)', macroId, actionId, normMode, normSid)
end

function HotbarSystem.GetBandageRunnerActionIdByMacroIndex(macroIndex)
	macroIndex = tonumber(macroIndex) or 0
	if macroIndex <= 0 then return nil end
	local barId = (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	local step1 = ReadWwaSpeechStr(barId, macroIndex, 1)
	if step1 ~= "" then
		local aid = HotbarSystem.ParseBandageRunnerStep1(step1)
		if aid then return aid end
	end
	local nameW = UserActionMacroGetName and UserActionMacroGetName(barId, macroIndex)
	if nameW and nameW ~= L"" then
		for aid, def in pairs(HotbarSystem.BANDAGE_RUNNER_DEFS) do
			if nameW == def.runnerName then
				return aid
			end
		end
	end
	return nil
end

function HotbarSystem.GetBandageRunnerConfigByMacroIndex(macroIndex)
	macroIndex = tonumber(macroIndex) or 0
	if macroIndex <= 0 then return "current", 0 end
	local barId = (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	local step1 = ReadWwaSpeechStr(barId, macroIndex, 1)
	local aid, mode, sid = HotbarSystem.ParseBandageRunnerStep1(step1)
	if aid then
		return mode, sid
	end
	local nameW = UserActionMacroGetName and UserActionMacroGetName(barId, macroIndex)
	if nameW == L"BandageSelf_Auto" then
		return "self", 0
	end
	return "current", 0
end

function HotbarSystem.IsBandageRunnerMacroIndex(macroIndex)
	return HotbarSystem.GetBandageRunnerActionIdByMacroIndex(macroIndex) ~= nil
end

function HotbarSystem.GetBandageRunnerActionId(hotbarId, itemIndex, subIndex)
	hotbarId  = tonumber(hotbarId) or 0
	itemIndex = tonumber(itemIndex) or 0
	subIndex  = tonumber(subIndex) or 0
	if hotbarId <= 0 or itemIndex <= 0 then return nil end
	local staticMacroId = (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	if hotbarId == staticMacroId and subIndex == 0 then
		return HotbarSystem.GetBandageRunnerActionIdByMacroIndex(itemIndex)
	end
	if not SystemData or not SystemData.UserAction or not UserActionGetType or not UserActionGetId then
		return nil
	end
	local okT, aType = pcall(UserActionGetType, hotbarId, itemIndex, subIndex)
	if okT and aType == SystemData.UserAction.TYPE_MACRO_REFERENCE then
		local okI, mId = pcall(UserActionGetId, hotbarId, itemIndex, subIndex)
		mId = okI and tonumber(mId) or 0
		if mId > 0 and MacroSystemGetMacroIndexById then
			local mIdx = tonumber(MacroSystemGetMacroIndexById(mId)) or 0
			return HotbarSystem.GetBandageRunnerActionIdByMacroIndex(mIdx)
		end
	end
	return nil
end

function HotbarSystem.GetBandageRunnerConfig(hotbarId, itemIndex, subIndex)
	hotbarId  = tonumber(hotbarId) or 0
	itemIndex = tonumber(itemIndex) or 0
	subIndex  = tonumber(subIndex) or 0
	if hotbarId <= 0 or itemIndex <= 0 then return "current", 0 end
	local staticMacroId = (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	if hotbarId == staticMacroId and subIndex == 0 then
		return HotbarSystem.GetBandageRunnerConfigByMacroIndex(itemIndex)
	end
	if not SystemData or not SystemData.UserAction or not UserActionGetType or not UserActionGetId then
		return "current", 0
	end
	local okT, aType = pcall(UserActionGetType, hotbarId, itemIndex, subIndex)
	if okT and aType == SystemData.UserAction.TYPE_MACRO_REFERENCE then
		local okI, mId = pcall(UserActionGetId, hotbarId, itemIndex, subIndex)
		mId = okI and tonumber(mId) or 0
		if mId > 0 and MacroSystemGetMacroIndexById then
			local mIdx = tonumber(MacroSystemGetMacroIndexById(mId)) or 0
			return HotbarSystem.GetBandageRunnerConfigByMacroIndex(mIdx)
		end
	end
	return "current", 0
end

function HotbarSystem.IsBandageRunnerSlot(hotbarId, itemIndex, subIndex)
	return HotbarSystem.GetBandageRunnerActionId(hotbarId, itemIndex, subIndex) ~= nil
end

function HotbarSystem.PrepareBandageRunner(macroId, actionId, mode, storedTargetId)
	macroId  = tonumber(macroId) or 0
	actionId = tonumber(actionId) or 5761
	local def = HotbarSystem.BANDAGE_RUNNER_DEFS[actionId]
	if macroId <= 0 or not def or not MacroSystemGetMacroIndexById or not SystemData or not SystemData.UserAction then
		return false
	end
	local mIdx = tonumber(MacroSystemGetMacroIndexById(macroId)) or 0
	if mIdx <= 0 or not HotbarSystem.IsBandageRunnerMacroIndex(mIdx) then
		return false
	end
	local barId = (SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	local normMode, normSid = NormalizeBandageMode(actionId, mode, storedTargetId)

	HotbarSystem.IsPopulatingBandageMacro = true
	local numActs = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or 0
	if UserActionMacroRemoveAction and numActs >= 2 then
		for s = numActs, 2, -1 do
			pcall(UserActionMacroRemoveAction, barId, mIdx, s)
		end
	end

	local bpB, beltB, _, _, hasUnloadedBelt, unloadedBeltId = HotbarSystem.FindBandageInBackpackOrBelt()
	local useId = (bpB > 0) and bpB or beltB
	if useId > 0 and UserActionMacroAddNewAction then
		-- [BUG-647 / BUG-648] Bandage Re-Apply Guard (evaluated only when actually using a bandage;
		-- never blocks silent unloaded First Aid Belt auto-load below!)
		local blocked, blockKind, blockRem = HotbarSystem.GetActiveBandageBlockInfo()
		if blocked then
			HotbarSystem.PendingBandageAutoTarget = nil
			pcall(UserActionMacroAddNewAction, barId, mIdx, SystemData.UserAction.TYPE_DELAY, 0, 0)
			if UserActionDelaySetDelay then
				pcall(UserActionDelaySetDelay, barId, mIdx, 2, 0.0)
			end
			HotbarSystem.IsPopulatingBandageMacro = false
			NotifyBandageGuardBlocked(blockKind, blockRem)
			return false
		end

		local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		-- Cancel any stale pre-existing target cursor so bandage never consumes an unrelated cursor
		if WindowData and WindowData.Cursor and WindowData.Cursor.target == true and HandleSingleLeftClkTarget then
			pcall(HandleSingleLeftClkTarget, 0)
		end

		pcall(UserActionMacroAddNewAction, barId, mIdx, SystemData.UserAction.TYPE_USE_ITEM, useId, 0)
		local actualSlot = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or 2
		if not actualSlot or actualSlot <= 0 then actualSlot = 2 end
		if def.iconId and def.iconId > 0 and UserActionSetIconId then
			pcall(UserActionSetIconId, barId, mIdx, actualSlot, def.iconId)
		end

		local TT = SystemData.Hotbar and SystemData.Hotbar.TargetType
		local legacyTgt = (SystemData.Settings and SystemData.Settings.GameOptions and SystemData.Settings.GameOptions.legacyTargeting == true)
		local okHT, hasTT = false, false
		if UserActionHasTargetType then
			okHT, hasTT = pcall(UserActionHasTargetType, barId, mIdx, actualSlot)
		end

		if okHT and hasTT == true and not legacyTgt and TT and UserActionSetTargetType then
			HotbarSystem.PendingBandageAutoTarget = nil
			if normMode == "self" then
				pcall(UserActionSetTargetType, barId, mIdx, actualSlot, TT.TARGETTYPE_SELF)
			elseif normMode == "cursor" then
				pcall(UserActionSetTargetType, barId, mIdx, actualSlot, TT.TARGETTYPE_CURSOR)
			elseif normMode == "stored" and normSid > 0 then
				if UserActionSetTargetId then
					pcall(UserActionSetTargetId, barId, mIdx, actualSlot, normSid)
				end
				pcall(UserActionSetTargetType, barId, mIdx, actualSlot, TT.TARGETTYPE_OBJECT_ID)
			else
				pcall(UserActionSetTargetType, barId, mIdx, actualSlot, TT.TARGETTYPE_CURRENT)
			end
		else
			-- Legacy targeting fallback
			local fbTgt = 0
			if normMode == "self" then
				fbTgt = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
			elseif normMode == "stored" and normSid > 0 then
				fbTgt = normSid
			elseif normMode == "current" then
				fbTgt = (WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId)) or 0
			end
			if fbTgt > 0 then
				HotbarSystem.PendingBandageAutoTarget = { targetId = fbTgt, expireAt = now + 2.0 }
			else
				HotbarSystem.PendingBandageAutoTarget = nil
			end
		end
		HotbarSystem.IsPopulatingBandageMacro = false
		return true
	end

	-- [BUG-646 Layer 2] If an unloaded First Aid Belt was detected, emit C++ native TYPE_USE_ITEM(unloadedBeltId)
	-- into Step 2 (bypassing UOSA.exe [+0x5c2] hotkey input guard!) while ContainerManager silently captures & closes it!
	HotbarSystem.PendingBandageAutoTarget = nil
	local emittedNativeBeltLoad = false
	if hasUnloadedBelt and unloadedBeltId and unloadedBeltId > 0 and UserActionMacroAddNewAction then
		local nowT = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		HotbarSystem._LastBeltNativeOpenAt = HotbarSystem._LastBeltNativeOpenAt or {}
		local lastAt = HotbarSystem._LastBeltNativeOpenAt[unloadedBeltId]
		if not lastAt or (nowT - lastAt) >= 2.0 then
			HotbarSystem._LastBeltNativeOpenAt[unloadedBeltId] = nowT
			if ContainerWindow and ContainerWindow.ArmSilentSingleSubBagCapture then
				pcall(ContainerWindow.ArmSilentSingleSubBagCapture, unloadedBeltId)
			end
			pcall(UserActionMacroAddNewAction, barId, mIdx, SystemData.UserAction.TYPE_USE_ITEM, unloadedBeltId, 0)
			local actualSlot = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or 2
			if not actualSlot or actualSlot <= 0 then actualSlot = 2 end
			if def.iconId and def.iconId > 0 and UserActionSetIconId then
				pcall(UserActionSetIconId, barId, mIdx, actualSlot, def.iconId)
			end
			emittedNativeBeltLoad = true
		end
	end

	if not emittedNativeBeltLoad and UserActionMacroAddNewAction then
		pcall(UserActionMacroAddNewAction, barId, mIdx, SystemData.UserAction.TYPE_DELAY, 0, 0)
		if UserActionDelaySetDelay then
			pcall(UserActionDelaySetDelay, barId, mIdx, 2, 0.0)
		end
	end
	HotbarSystem.IsPopulatingBandageMacro = false

	if WindowUtils and WindowUtils.ChatPrint then
		local W = (Artemis and Artemis.W) or towstring
		local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
		local msg
		if hasUnloadedBelt then
			msg = isEn
				and "[Bandage] Loading First Aid Belt contents... Press again in 1s to use."
				or "[包帯] 応急処置ベルトを読み込み中です。1秒後にもう一度押すと使用できます。"
		else
			msg = isEn
				and "[Bandage] No bandages found in backpack or First Aid Belt."
				or "[包帯] バックパック・応急処置ベルト内に包帯が見つかりません。"
		end
		WindowUtils.ChatPrint(W(msg), SystemData.ChatLogFilters.SYSTEM)
	end
	return false
end

function HotbarSystem.PopulateBandageRunnerMacro(macroIndex, actionId, mode, storedTargetId)
	macroIndex = tonumber(macroIndex) or 0
	actionId   = tonumber(actionId) or 5761
	local def  = HotbarSystem.BANDAGE_RUNNER_DEFS[actionId]
	if macroIndex <= 0 or not def or not SystemData or not SystemData.UserAction or not UserActionMacroAddNewAction then
		return 0
	end
	local barId = (SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	local okId, rawId = pcall(UserActionGetId, barId, macroIndex, 0)
	local macroId = okId and tonumber(rawId) or 0
	if macroId <= 0 then return 0 end

	HotbarSystem.IsPopulatingBandageMacro = true
	local numActs = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, macroIndex))) or 0
	if UserActionMacroRemoveAction and numActs >= 1 then
		for s = numActs, 1, -1 do
			pcall(UserActionMacroRemoveAction, barId, macroIndex, s)
		end
	end

	-- Step 1: Resolve backpack/belt bandage synchronously & rewrite Step 2 before C++ executes it
	pcall(UserActionMacroAddNewAction, barId, macroIndex, SystemData.UserAction.TYPE_SPEECH_USER_COMMAND, actionId, 0)
	if UserActionSpeechSetText then
		pcall(UserActionSpeechSetText, barId, macroIndex, 1, StringToWString(HotbarSystem.FormatBandageRunnerStep1(macroId, actionId, mode, storedTargetId)))
	end
	-- Step 2: Safe placeholder so C++ always sees numActions >= 2
	pcall(UserActionMacroAddNewAction, barId, macroIndex, SystemData.UserAction.TYPE_DELAY, 0, 0)
	if UserActionDelaySetDelay then
		pcall(UserActionDelaySetDelay, barId, macroIndex, 2, 0.0)
	end

	if UserActionMacroSetName then
		pcall(UserActionMacroSetName, barId, macroIndex, def.runnerName)
	end
	if UserActionMacroSetRepeatEnabled then
		pcall(UserActionMacroSetRepeatEnabled, barId, macroIndex, false)
	end
	if UserActionSetIconId then
		pcall(UserActionSetIconId, barId, macroIndex, 0, def.iconId)
	end

	HotbarSystem.IsPopulatingBandageMacro = false
	return macroId
end

function HotbarSystem.CleanupOrphanedBandageRunnerMacros()
	if HotbarSystem.IsPopulatingBandageMacro or not MacroSystemGetNumMacros or not MacroSystemDeleteMacroItem or not SystemData or not SystemData.UserAction then
		return
	end
	local referenced = {}
	if HotbarHasItem and UserActionGetType and UserActionGetId then
		for _, hbId in ipairs(CollectActiveHotbarIdsForWwa()) do
			for slot = 1, 12 do
				if HotbarHasItem(hbId, slot) then
					local okT, aType = pcall(UserActionGetType, hbId, slot, 0)
					if okT and aType == SystemData.UserAction.TYPE_MACRO_REFERENCE then
						local okI, mId = pcall(UserActionGetId, hbId, slot, 0)
						mId = okI and tonumber(mId) or 0
						if mId > 0 then referenced[mId] = true end
					end
				end
			end
		end
	end

	local barId = (SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	local numMacros = tonumber(MacroSystemGetNumMacros()) or 0
	local deletedAny = false
	for mIdx = numMacros, 1, -1 do
		if HotbarSystem.IsBandageRunnerMacroIndex(mIdx) then
			local okI, mId = pcall(UserActionGetId, barId, mIdx, 0)
			mId = okI and tonumber(mId) or 0
			if mId <= 0 or not referenced[mId] then
				pcall(MacroSystemDeleteMacroItem, mIdx)
				deletedAny = true
			end
		end
	end
	if deletedAny and MacroWindow and MacroWindow.DisplayMacroList and DoesWindowNameExist and DoesWindowNameExist("MacroWindow") and WindowGetShowing("MacroWindow") then
		pcall(MacroWindow.DisplayMacroList)
	end
end

function HotbarSystem.EnsureBandageRunnerOnSlot(hotbarId, itemIndex, actionId, modeOverride, storedTargetIdOverride)
	hotbarId  = tonumber(hotbarId) or 0
	itemIndex = tonumber(itemIndex) or 0
	actionId  = tonumber(actionId) or 5761
	local def = HotbarSystem.BANDAGE_RUNNER_DEFS[actionId]
	if hotbarId <= 0 or itemIndex <= 0 or not def or not SystemData or not SystemData.UserAction or not MacroSystemAddMacroItem or not HotbarCreateNewAction then
		return false
	end

	-- Preserve existing hotkey binding (e.g. Left Control+R) across slot migration
	local savedKeyW   = nil
	local savedShortW = nil
	if SystemData.Hotbar and SystemData.Hotbar[hotbarId] then
		local hb = SystemData.Hotbar[hotbarId]
		if hb.Bindings and hb.Bindings[itemIndex] and hb.Bindings[itemIndex] ~= L"" then
			savedKeyW = hb.Bindings[itemIndex]
		end
		if hb.BindingDisplayStrings and hb.BindingDisplayStrings[itemIndex] and hb.BindingDisplayStrings[itemIndex] ~= L"" then
			savedShortW = hb.BindingDisplayStrings[itemIndex]
		end
	end

	local barId = (SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	local reuseIdx = 0
	local preservedMode = def.defaultMode
	local preservedSid  = 0
	if UserActionGetType and UserActionGetId then
		local okT, curType = pcall(UserActionGetType, hotbarId, itemIndex, 0)
		local okI, curId   = pcall(UserActionGetId, hotbarId, itemIndex, 0)
		curId = okI and tonumber(curId) or 0
		if okT and curType == SystemData.UserAction.TYPE_MACRO_REFERENCE and curId > 0 and MacroSystemGetMacroIndexById then
			local candIdx = tonumber(MacroSystemGetMacroIndexById(curId)) or 0
			if candIdx > 0 and HotbarSystem.GetBandageRunnerActionIdByMacroIndex(candIdx) == actionId then
				preservedMode, preservedSid = HotbarSystem.GetBandageRunnerConfigByMacroIndex(candIdx)
				local shared = false
				if HotbarHasItem then
					for _, hbId in ipairs(CollectActiveHotbarIdsForWwa()) do
						for s = 1, 12 do
							if not (hbId == hotbarId and s == itemIndex) and HotbarHasItem(hbId, s) then
								local ok2, t2 = pcall(UserActionGetType, hbId, s, 0)
								local ok3, i2 = pcall(UserActionGetId, hbId, s, 0)
								if ok2 and t2 == SystemData.UserAction.TYPE_MACRO_REFERENCE and ok3 and (tonumber(i2) or 0) == curId then
									shared = true
									break
								end
							end
						end
						if shared then break end
					end
				end
				if not shared then
					reuseIdx = candIdx
				end
			end
		end
	end

	local effMode, effSid = NormalizeBandageMode(
		actionId,
		modeOverride or preservedMode,
		(storedTargetIdOverride ~= nil) and storedTargetIdOverride or preservedSid
	)

	local mIdx = reuseIdx
	if mIdx <= 0 then
		mIdx = tonumber(MacroSystemAddMacroItem()) or 0
		if mIdx <= 0 then return false end
		if UserActionMacroSetName then
			pcall(UserActionMacroSetName, barId, mIdx, def.runnerName)
		end
	end

	local macroId = HotbarSystem.PopulateBandageRunnerMacro(mIdx, actionId, effMode, effSid)
	if not macroId or macroId <= 0 then return false end

	if reuseIdx <= 0 then
		pcall(HotbarCreateNewAction, SystemData.UserAction.TYPE_MACRO_REFERENCE, macroId, def.iconId, hotbarId, itemIndex)
	end

	-- Restore hotkey binding if HotbarCreateNewAction cleared it
	if savedKeyW and savedKeyW ~= L"" and SystemData.Hotbar and SystemData.Hotbar[hotbarId] then
		local hb = SystemData.Hotbar[hotbarId]
		local curKeyW = (hb.Bindings and hb.Bindings[itemIndex]) or L""
		if curKeyW ~= savedKeyW and HotbarSystem.BindKey and SystemData.BindType then
			pcall(HotbarSystem.BindKey, hotbarId, itemIndex, SystemData.BindType.BINDTYPE_HOTBAR, savedKeyW, savedShortW or savedKeyW)
		end
	end

	local element = "Hotbar" .. tostring(hotbarId) .. "Button" .. tostring(itemIndex)
	if DoesWindowNameExist and DoesWindowNameExist(element) then
		if Hotbar and Hotbar.SetHotbarItem then
			pcall(Hotbar.SetHotbarItem, hotbarId, itemIndex)
		elseif HotbarSystem.RegisterAction then
			pcall(HotbarSystem.RegisterAction, element, hotbarId, itemIndex, 0)
		end
		if HotbarSystem.SetHotbarIcon then
			pcall(HotbarSystem.SetHotbarIcon, element, def.iconId)
		end
		if HotbarSystem.UpdateTargetTypeIndicator then
			pcall(HotbarSystem.UpdateTargetTypeIndicator, element, hotbarId, itemIndex, 0)
		end
	end

	HotbarSystem.CleanupOrphanedBandageRunnerMacros()
	return true
end

function HotbarSystem.SetBandageRunnerTargetMode(hotbarId, itemIndex, mode, storedTargetId)
	hotbarId  = tonumber(hotbarId) or 0
	itemIndex = tonumber(itemIndex) or 0
	if hotbarId <= 0 or itemIndex <= 0 then return false end
	local aid = HotbarSystem.GetBandageRunnerActionId(hotbarId, itemIndex, 0)
	if aid ~= 5761 then
		return false
	end
	local normMode, normSid = NormalizeBandageMode(aid, mode, storedTargetId)
	local barId = (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	local isShared = false
	local curMacroId = 0
	local curMacroIdx = 0
	if UserActionGetType and UserActionGetId and MacroSystemGetMacroIndexById and SystemData and SystemData.UserAction then
		local okT, aType = pcall(UserActionGetType, hotbarId, itemIndex, 0)
		local okI, mId   = pcall(UserActionGetId, hotbarId, itemIndex, 0)
		curMacroId = (okT and aType == SystemData.UserAction.TYPE_MACRO_REFERENCE and okI) and (tonumber(mId) or 0) or 0
		if curMacroId > 0 then
			curMacroIdx = tonumber(MacroSystemGetMacroIndexById(curMacroId)) or 0
			if HotbarHasItem then
				for _, hbId in ipairs(CollectActiveHotbarIdsForWwa()) do
					for s = 1, 12 do
						if not (hbId == hotbarId and s == itemIndex) and HotbarHasItem(hbId, s) then
							local ok2, t2 = pcall(UserActionGetType, hbId, s, 0)
							local ok3, i2 = pcall(UserActionGetId, hbId, s, 0)
							if ok2 and t2 == SystemData.UserAction.TYPE_MACRO_REFERENCE and ok3 and (tonumber(i2) or 0) == curMacroId then
								isShared = true
								break
							end
						end
					end
					if isShared then break end
				end
			end
		end
	end

	if isShared or curMacroIdx <= 0 or curMacroId <= 0 then
		if not HotbarSystem.EnsureBandageRunnerOnSlot(hotbarId, itemIndex, aid, normMode, normSid) then
			return false
		end
	elseif UserActionSpeechSetText then
		HotbarSystem.IsPopulatingBandageMacro = true
		pcall(UserActionSpeechSetText, barId, curMacroIdx, 1, StringToWString(HotbarSystem.FormatBandageRunnerStep1(curMacroId, aid, normMode, normSid)))
		HotbarSystem.IsPopulatingBandageMacro = false
	end

	local element = "Hotbar" .. tostring(hotbarId) .. "Button" .. tostring(itemIndex)
	if HotbarSystem.UpdateTargetTypeIndicator and DoesWindowNameExist and DoesWindowNameExist(element) then
		pcall(HotbarSystem.UpdateTargetTypeIndicator, element, hotbarId, itemIndex, 0)
	end
	return true
end

function HotbarSystem.ResolveBandageStoredTargetName(targetId)
	targetId = tonumber(targetId) or 0
	if targetId <= 0 then return "" end
	local nameW = nil
	if WindowData and WindowData.MobileName and WindowData.MobileName[targetId] and WindowData.MobileName[targetId].MobName then
		nameW = WindowData.MobileName[targetId].MobName
	elseif WindowData and WindowData.MobileStatus and WindowData.MobileStatus[targetId] and WindowData.MobileStatus[targetId].MobName then
		nameW = WindowData.MobileStatus[targetId].MobName
	elseif Artemis and Artemis.DataStore and Artemis.DataStore.KnownMobileMeta and Artemis.DataStore.KnownMobileMeta[targetId] then
		nameW = Artemis.DataStore.KnownMobileMeta[targetId].mobName
	elseif WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[targetId] and WindowData.ObjectInfo[targetId].name then
		nameW = WindowData.ObjectInfo[targetId].name
	end
	if nameW and nameW ~= L"" then
		local s = (Artemis and Artemis.S and Artemis.S(nameW)) or tostring(nameW)
		s = string.gsub(s, "^%s*(.-)%s*$", "%1")
		if s ~= "" then return s end
	end
	return string.format("ID:0x%X", targetId)
end

function HotbarSystem.RequestBandageStoredTarget(windowName, hotbarId, itemIndex)
	HotbarSystem.CurRequestInfoItem = {
		windowName      = windowName,
		hotbarId        = hotbarId,
		itemIndex       = itemIndex,
		subIndex        = 0,
		isBandageRunner = true,
	}
	if RequestTargetInfo then
		pcall(RequestTargetInfo)
	end
	if DoesWindowNameExist and DoesWindowNameExist("RequestTargetIdInfo") then
		WindowClearAnchors("RequestTargetIdInfo")
		if windowName and DoesWindowNameExist(windowName) then
			WindowAddAnchor("RequestTargetIdInfo", "topright", windowName, "bottomleft", 0, -6)
		end
		WindowSetShowing("RequestTargetIdInfo", true)
		WindowRegisterEventHandler("RequestTargetIdInfo", SystemData.Events.TARGET_SEND_ID_CLIENT, "HotbarSystem.RequestTargetInfoReceived")
	end
end

function HotbarSystem.ScanAndMigrateBandageSlots()
	if HotbarSystem.IsPopulatingBandageMacro or not SystemData or not SystemData.UserAction then
		return
	end
	local barId = (SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	if HotbarHasItem and UserActionGetType and UserActionGetId then
		for _, hbId in ipairs(CollectActiveHotbarIdsForWwa()) do
			for slot = 1, 12 do
				if HotbarHasItem(hbId, slot) then
					local okT, aType = pcall(UserActionGetType, hbId, slot, 0)
					local okI, aId   = pcall(UserActionGetId, hbId, slot, 0)
					aId = okI and tonumber(aId) or 0
					if okT and aType == SystemData.UserAction.TYPE_MACRO_REFERENCE then
						-- [BUG-645 / BUG-646] Auto-upgrade legacy/collided icons (0 / 793 / 794 / 890101 / 890102) on existing 5760/5761 runners
						-- to dedicated icons (890105 / 890106) without touching hotkey bindings or target settings.
						local bandAid = HotbarSystem.GetBandageRunnerActionId(hbId, slot, 0)
						local def = bandAid and HotbarSystem.BANDAGE_RUNNER_DEFS[bandAid]
						if def and def.iconId and aId > 0 and MacroSystemGetMacroIndexById then
							local mIdx = tonumber(MacroSystemGetMacroIndexById(aId)) or 0
							if mIdx > 0 then
								local okMI, mIcon = pcall(UserActionGetIconId, barId, mIdx, 0)
								local okSI, sIcon = pcall(UserActionGetIconId, hbId, slot, 0)
								local mIconN = (okMI and tonumber(mIcon)) or 0
								local sIconN = (okSI and tonumber(sIcon)) or 0
								local isLegacyMacroIcon = (mIconN == 0 or mIconN == 793 or mIconN == 794 or mIconN == 890101 or mIconN == 890102)
								local isLegacySlotIcon  = (sIconN == 0 or sIconN == 793 or sIconN == 794 or sIconN == 890101 or sIconN == 890102)
								if isLegacyMacroIcon or isLegacySlotIcon then
									HotbarSystem.IsPopulatingBandageMacro = true
									if isLegacyMacroIcon and UserActionSetIconId then
										pcall(UserActionSetIconId, barId, mIdx, 0, def.iconId)
									end
									if isLegacySlotIcon and UserActionSetIconId then
										pcall(UserActionSetIconId, hbId, slot, 0, def.iconId)
									end
									HotbarSystem.IsPopulatingBandageMacro = false
									local element = "Hotbar" .. tostring(hbId) .. "Button" .. tostring(slot)
									if HotbarSystem.SetHotbarIcon and DoesWindowNameExist and DoesWindowNameExist(element) then
										pcall(HotbarSystem.SetHotbarIcon, element, def.iconId)
									end
								end
							end
						end
					elseif okT and aType ~= SystemData.UserAction.TYPE_MACRO_REFERENCE then
						local migrateAid = nil
						local sp = ReadWwaSpeechStr(hbId, slot, 0)
						local isLegacyRenderBench = (aId == 5760 and sp ~= "" and string.find(sp, "RenderBench", 1, true) ~= nil)
						if not isLegacyRenderBench then
							if aId == 5760 or aId == 5761 then
								migrateAid = aId
							elseif sp ~= "" then
								if string.find(sp, "HotbarSystem.UseBandageSelf", 1, true) ~= nil then
									migrateAid = 5760
								elseif string.find(sp, "HotbarSystem.UseBandageTarget", 1, true) ~= nil then
									migrateAid = 5761
								end
							end
						end
						if migrateAid then
							HotbarSystem.EnsureBandageRunnerOnSlot(hbId, slot, migrateAid)
						end
					end
				end
			end
		end
	end
	HotbarSystem.CleanupOrphanedBandageRunnerMacros()
end
HotbarSystem.EnsureBandageRunnersOnAllHotbars = HotbarSystem.ScanAndMigrateBandageSlots

function HotbarSystem.ShowBandageRunnerTooltip(windowName, slotWin, hotbarId, itemIndex, bindingText)
	local aid = HotbarSystem.GetBandageRunnerActionId(hotbarId, itemIndex, 0)
	local def = aid and HotbarSystem.BANDAGE_RUNNER_DEFS[aid]
	if not def then
		return false
	end
	local W = (Artemis and Artemis.W) or StringToWString
	local WRaw = (Artemis and Artemis.W_Raw) or W
	local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local mode, sid = HotbarSystem.GetBandageRunnerConfig(hotbarId, itemIndex, 0)
	local modeLabel
	if aid == 5760 or mode == "self" then
		modeLabel = isEn and "Target: Self" or "対象: 自分"
	elseif mode == "cursor" then
		modeLabel = isEn and "Target: Cursor" or "対象: カーソル"
	elseif mode == "stored" and sid > 0 then
		local tName = HotbarSystem.ResolveBandageStoredTargetName(sid)
		modeLabel = string.format(isEn and "Target: Stored (%s)" or "対象: ターゲット登録 (%s)", tName)
	else
		modeLabel = isEn and "Target: Current Target" or "対象: 現在のターゲット"
	end
	local qty = HotbarSystem.CountBandagesInBackpackOrBelt()
	local qtyLine = string.format(isEn and "Bandages (BP + Belt): %d" or "残包帯 (バッグ＋ベルト合計): %d 枚", qty)
	local bodyW = W(def.bodyJa) .. L"\n" .. WRaw(modeLabel .. "\n" .. qtyLine)
	if ItemProperties and ItemProperties.SetActiveItem then
		ItemProperties.SetActiveItem({
			windowName = windowName or slotWin or "ActionsWindow",
			itemId     = aid,
			detail     = ItemProperties.DETAIL_LONG,
			itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
			binding    = bindingText or L"",
			title      = W(def.titleJa),
			body       = bodyW,
		})
		return true
	end
	return false
end

-- [BUG-642] Bandage 2-Step Native Runner & First Aid Belt Regression Self-Test (4 Cases)
function HotbarSystem.RunBandageRunnerSelfTest()
	local failures = {}
	local function check(cond, msg)
		if not cond then failures[#failures + 1] = msg end
	end

	local MOCK_BP     = 99964201
	local MOCK_BELT   = 99964202
	local MOCK_WAIST  = 99964203
	local MOCK_BAND1  = 99964211
	local MOCK_BAND2  = 99964212
	local MOCK_BAND3  = 99964213
	local MOCK_MACRO  = 99964250
	local MOCK_MIDX   = 999

	local origGetBp      = HotbarSystem.GetPlayerBackpackId
	local origGetWaist   = HotbarSystem.GetEquippedWaistContainerId
	local origHave       = DoesPlayerHaveItem
	local origIsBelt     = ItemProperties and ItemProperties.IsFirstAidBeltItem
	local origGetMIdx    = MacroSystemGetMacroIndexById
	local origIsBandM    = HotbarSystem.IsBandageRunnerMacroIndex
	local origNumAct     = UserActionMacroGetNumActions
	local origRemAct     = UserActionMacroRemoveAction
	local origAddAct     = UserActionMacroAddNewAction
	local origHasTT      = UserActionHasTargetType
	local origSetTT      = UserActionSetTargetType
	local origSetTid     = UserActionSetTargetId
	local origSetIcon    = UserActionSetIconId
	local origDelDelay   = UserActionDelaySetDelay
	local origLegacy     = SystemData and SystemData.Settings and SystemData.Settings.GameOptions and SystemData.Settings.GameOptions.legacyTargeting
	local origKnownPlSub   = ContainerWindow and ContainerWindow.KnownPlayerSubBagItems
	local origKnownSub     = ContainerWindow and ContainerWindow.KnownSubBagItems
	local origKnownMeta    = ContainerWindow and ContainerWindow.KnownSubBagItemMeta
	local origInBpHier     = ContainerWindow and ContainerWindow.IsInPlayerBackpackHierarchy
	local origSubBagSeq    = ContainerWindow and ContainerWindow.PlayerSubBagChangeSeq
	local origChatPrint    = WindowUtils and WindowUtils.ChatPrint
	local origBuff1069     = BuffDebuff and BuffDebuff.BuffData and BuffDebuff.BuffData[1069]
	local origBuff1101     = BuffDebuff and BuffDebuff.BuffData and BuffDebuff.BuffData[1101]
	local origTimer1069    = BuffDebuff and BuffDebuff.Timers and BuffDebuff.Timers[1069]
	local origTimer1101    = BuffDebuff and BuffDebuff.Timers and BuffDebuff.Timers[1101]
	local origGuardHeal    = HotbarSystem.IsBandageGuardEnabled("healing")
	local origGuardVet     = HotbarSystem.IsBandageGuardEnabled("veterinary")
	local origGuardMsgAt   = HotbarSystem._LastBandageGuardMsgAt
	local origState1069    = HotbarSystem._BandageBuffState and HotbarSystem._BandageBuffState[1069]
	local origState1101    = HotbarSystem._BandageBuffState and HotbarSystem._BandageBuffState[1101]

	local emittedType, emittedId, emittedTT, emittedTid = nil, nil, nil, nil

	local ok, err = pcall(function()
		WindowData = WindowData or {}
		WindowData.ContainerWindow = WindowData.ContainerWindow or {}
		WindowData.ObjectInfo      = WindowData.ObjectInfo      or {}
		-- Isolate live player sub-bag caches, hierarchy checks & active bandage buffs so live state never interferes
		if HotbarSystem._BandageBuffState then
			HotbarSystem._BandageBuffState[1069] = nil
			HotbarSystem._BandageBuffState[1101] = nil
		end
		if BuffDebuff then
			BuffDebuff.BuffData = BuffDebuff.BuffData or {}
			BuffDebuff.Timers   = BuffDebuff.Timers   or {}
			BuffDebuff.BuffData[1069] = nil
			BuffDebuff.BuffData[1101] = nil
			BuffDebuff.Timers[1069]   = nil
			BuffDebuff.Timers[1101]   = nil
		end
		if ContainerWindow then
			ContainerWindow.KnownPlayerSubBagItems      = {}
			ContainerWindow.KnownSubBagItems            = {}
			ContainerWindow.KnownSubBagItemMeta         = {}
			ContainerWindow.IsInPlayerBackpackHierarchy = function(cid) return cid == MOCK_BELT end
		end
		if WindowUtils then
			WindowUtils.ChatPrint = function() end
		end

		HotbarSystem.GetPlayerBackpackId = function() return MOCK_BP end
		HotbarSystem.GetEquippedWaistContainerId = function() return MOCK_WAIST end
		DoesPlayerHaveItem = function(id)
			return (id == MOCK_BELT or id == MOCK_BAND1 or id == MOCK_BAND2 or id == MOCK_BAND3)
		end
		if ItemProperties then
			ItemProperties.IsFirstAidBeltItem = function(inf)
				if inf and inf._mockFirstAidBelt == true then return true end
				return false
			end
		end

		-- Case 1a: Backpack direct bandage (3817)
		WindowData.ContainerWindow[MOCK_BP] = { numItems = 1, ContainedItems = { { objectId = MOCK_BAND1 } } }
		WindowData.ObjectInfo[MOCK_BAND1]   = { objectType = 3817, quantity = 50 }
		WindowData.ObjectInfo[MOCK_WAIST]   = { objectType = 5435, name = L"Crimson Cincture" } -- normal non-container waist
		local bp1, belt1, _, _, unl1 = HotbarSystem.FindBandageInBackpackOrBelt()
		check(bp1 == MOCK_BAND1 and belt1 == 0 and unl1 == false, "BUG642 Case1a: BP 3817 found & Crimson not misclassified")

		-- Case 1b: Unequipped backpack First Aid Belt via KnownPlayerSubBagItems (without ObjectInfo!)
		WindowData.ContainerWindow[MOCK_BP] = { numItems = 1, ContainedItems = { { objectId = MOCK_BELT } } }
		WindowData.ObjectInfo[MOCK_BAND2]   = nil
		if ContainerWindow then
			ContainerWindow.KnownPlayerSubBagItems[MOCK_BELT] = { MOCK_BAND2 }
			ContainerWindow.KnownSubBagItemMeta[MOCK_BAND2]   = { objectType = 3617, hueId = 0, quantity = 315 }
		end
		local bp2, belt2, _, _, unl2 = HotbarSystem.FindBandageInBackpackOrBelt()
		check(bp2 == MOCK_BAND2 and unl2 == false, "BUG642 Case1b: cached sub-bag First Aid Belt bandage found")

		-- Case 1c: Equipped waist First Aid Belt
		if ContainerWindow then ContainerWindow.KnownPlayerSubBagItems[MOCK_BELT] = nil end
		WindowData.ContainerWindow[MOCK_BP]    = { numItems = 0, ContainedItems = {} }
		WindowData.ContainerWindow[MOCK_WAIST] = { numItems = 1, ContainedItems = { { objectId = MOCK_BAND3 } } }
		WindowData.ObjectInfo[MOCK_BAND3]      = { objectType = 3617, quantity = 100 }
		local bp3, belt3, _, wLoad3, unl3 = HotbarSystem.FindBandageInBackpackOrBelt()
		check(bp3 == 0 and belt3 == MOCK_BAND3 and wLoad3 == true and unl3 == false, "BUG642 Case1c: equipped waist belt found")

		-- Case 1d: Unloaded Crimson Cincture waist -> hasUnloadedBelt MUST be false; unloaded First Aid Belt -> true
		WindowData.ContainerWindow[MOCK_WAIST] = nil
		WindowData.ObjectInfo[MOCK_WAIST] = { objectType = 5435, name = L"Crimson Cincture" }
		local _, _, _, _, unl4a = HotbarSystem.FindBandageInBackpackOrBelt()
		check(unl4a == false, "BUG642 Case1d1: normal waist gear never triggers unloaded belt warning")
		WindowData.ObjectInfo[MOCK_WAIST] = { objectType = 41403, name = L"First Aid Belt", _mockFirstAidBelt = true }
		local _, _, _, _, unl4b = HotbarSystem.FindBandageInBackpackOrBelt()
		check(unl4b == true, "BUG642 Case1d2: real unloaded First Aid Belt sets hasUnloadedBelt==true")

		-- Case 2: PrepareBandageRunner Step 2 native TYPE_USE_ITEM + TargetType / TargetId across all 4 modes
		WindowData.ContainerWindow[MOCK_WAIST] = { numItems = 1, ContainedItems = { { objectId = MOCK_BAND3 } } }
		MacroSystemGetMacroIndexById = function(mid) return (mid == MOCK_MACRO) and MOCK_MIDX or 0 end
		HotbarSystem.IsBandageRunnerMacroIndex = function(idx) return idx == MOCK_MIDX end
		UserActionMacroGetNumActions = function() return 2 end
		UserActionMacroRemoveAction  = function() end
		UserActionMacroAddNewAction  = function(_, _, t, id) emittedType, emittedId = t, id end
		UserActionHasTargetType      = function() return true end
		UserActionSetTargetType      = function(_, _, _, tt) emittedTT = tt end
		UserActionSetTargetId        = function(_, _, _, tid) emittedTid = tid end
		UserActionSetIconId          = function() end
		UserActionDelaySetDelay      = function() end
		if SystemData and SystemData.Settings and SystemData.Settings.GameOptions then
			SystemData.Settings.GameOptions.legacyTargeting = false
		end

		local TT = SystemData.Hotbar.TargetType
		emittedType, emittedId, emittedTT, emittedTid = nil, nil, nil, nil
		HotbarSystem.PrepareBandageRunner(MOCK_MACRO, 5760, "self", 0)
		check(emittedType == SystemData.UserAction.TYPE_USE_ITEM and emittedId == MOCK_BAND3 and emittedTT == TT.TARGETTYPE_SELF,
			"BUG642 Case2a: 5760 emits native USE_ITEM + TARGETTYPE_SELF")

		emittedType, emittedId, emittedTT, emittedTid = nil, nil, nil, nil
		HotbarSystem.PrepareBandageRunner(MOCK_MACRO, 5761, "current", 0)
		check(emittedType == SystemData.UserAction.TYPE_USE_ITEM and emittedId == MOCK_BAND3 and emittedTT == TT.TARGETTYPE_CURRENT,
			"BUG642 Case2b: 5761 current emits TARGETTYPE_CURRENT")

		emittedType, emittedId, emittedTT, emittedTid = nil, nil, nil, nil
		HotbarSystem.PrepareBandageRunner(MOCK_MACRO, 5761, "cursor", 0)
		check(emittedType == SystemData.UserAction.TYPE_USE_ITEM and emittedId == MOCK_BAND3 and emittedTT == TT.TARGETTYPE_CURSOR,
			"BUG642 Case2c: 5761 cursor emits TARGETTYPE_CURSOR")

		emittedType, emittedId, emittedTT, emittedTid = nil, nil, nil, nil
		HotbarSystem.PrepareBandageRunner(MOCK_MACRO, 5761, "stored", 123456)
		check(emittedType == SystemData.UserAction.TYPE_USE_ITEM and emittedId == MOCK_BAND3
			and emittedTT == TT.TARGETTYPE_OBJECT_ID and emittedTid == 123456,
			"BUG642 Case2d: 5761 stored emits TARGETTYPE_OBJECT_ID + TargetId=123456")

		-- Case 3: Format & Parse Step 1 roundtrip
		local s1 = HotbarSystem.FormatBandageRunnerStep1(MOCK_MACRO, 5761, "stored", 123456)
		local pAid, pMode, pSid = HotbarSystem.ParseBandageRunnerStep1(s1)
		check(pAid == 5761 and pMode == "stored" and pSid == 123456, "BUG642 Case3: Step1 format/parse roundtrip")

		-- [BUG-644] Case 4: InspectContainerOPLForAutoScan First Aid Belt & Quiver + SnapshotPlayerSubBagItems handoff
		if ContainerWindow and ContainerWindow._InspectContainerOPLForAutoScan then
			local WRaw = (Artemis and Artemis.W_Raw) or (Artemis and Artemis.W) or towstring
			local beltProps = {
				PropertiesTids = { 1072210, 1072789 },
				PropertiesList = {
					WRaw("応急処置ベルト"), -- loc-skip:opl-match
					WRaw("重量軽減 50%"), -- loc-skip:opl-match
					WRaw("重量: 16 ストーン"), -- loc-skip:opl-match
				},
			}
			local bCont, bHaz = ContainerWindow._InspectContainerOPLForAutoScan(beltProps, 0)
			check(bCont == true and bHaz == false, "BUG644 Case4a: First Aid Belt without Contents TID recognized as container")

			local quiverProps = {
				PropertiesTids = { 1075265 },
				PropertiesList = { WRaw("Elven Quiver"), WRaw("Ammo: 100/500") },
			}
			local qCont, qHaz = ContainerWindow._InspectContainerOPLForAutoScan(quiverProps, 0)
			check(qCont == true and qHaz == false, "BUG644 Case4b: Quiver with 1075265 recognized as container")

			if ContainerWindow.SnapshotPlayerSubBagItems then
				WindowData.ContainerWindow[MOCK_BELT] = { numItems = 1, ContainedItems = { { objectId = MOCK_BAND2 } } }
				WindowData.ObjectInfo[MOCK_BAND2] = { objectType = 3617, hueId = 0, quantity = 315 }
				ContainerWindow.SnapshotPlayerSubBagItems(MOCK_BELT, false)
				WindowData.ContainerWindow[MOCK_BELT] = nil
				WindowData.ContainerWindow[MOCK_WAIST] = nil
				WindowData.ContainerWindow[MOCK_BP] = { numItems = 1, ContainedItems = { { objectId = MOCK_BELT } } }
				WindowData.ObjectInfo[MOCK_BAND2] = nil
				local snapBp = HotbarSystem.FindBandageInBackpackOrBelt()
				check(snapBp == MOCK_BAND2, "BUG644 Case4c: SnapshotPlayerSubBagItems -> FindBandageInBackpackOrBelt finds bandage after close")
			end

			-- [BUG-646] Case 5a: pData == nil with ObjectInfo-only First Aid Belt & Quiver -> true
			WindowData.ObjectInfo[MOCK_BELT] = { objectType = 41403, name = WRaw("First Aid Belt"), _mockFirstAidBelt = true }
			local oiCont, oiHaz = ContainerWindow._InspectContainerOPLForAutoScan(nil, MOCK_BELT)
			check(oiCont == true and oiHaz == false, "BUG646 Case5a: ObjectInfo-only First Aid Belt (pData=nil) recognized as container")
		end

		-- [BUG-646] Case 5b: Unloaded First Aid Belt emits native Step 2 TYPE_USE_ITEM(unloadedBeltId) & arms silent capture
		WindowData.ContainerWindow[MOCK_BP]    = { numItems = 0, ContainedItems = {} }
		WindowData.ContainerWindow[MOCK_WAIST] = nil
		if ContainerWindow and ContainerWindow.KnownPlayerSubBagItems then
			ContainerWindow.KnownPlayerSubBagItems[MOCK_BELT]  = nil
			ContainerWindow.KnownPlayerSubBagItems[MOCK_WAIST] = nil
		end
		WindowData.ObjectInfo[MOCK_WAIST] = { objectType = 41403, name = L"First Aid Belt", _mockFirstAidBelt = true }
		if HotbarSystem._LastBeltNativeOpenAt then
			HotbarSystem._LastBeltNativeOpenAt[MOCK_WAIST] = nil
		end
		local armedBeltId = 0
		local origArm = ContainerWindow and ContainerWindow.ArmSilentSingleSubBagCapture
		if ContainerWindow then
			ContainerWindow.ArmSilentSingleSubBagCapture = function(cid)
				armedBeltId = cid
				return true
			end
		end
		emittedType, emittedId = nil, nil
		HotbarSystem.PrepareBandageRunner(MOCK_MACRO, 5761, "current", 0)
		if ContainerWindow then ContainerWindow.ArmSilentSingleSubBagCapture = origArm end
		check(emittedType == SystemData.UserAction.TYPE_USE_ITEM and emittedId == MOCK_WAIST and armedBeltId == MOCK_WAIST,
			"BUG646 Case5b: unloaded belt emits native Step 2 TYPE_USE_ITEM(beltId) & arms silent capture")

		-- [BUG-646] Case 5c: BANDAGE_RUNNER_DEFS uses non-colliding icons 890105 / 890106
		check(HotbarSystem.BANDAGE_RUNNER_DEFS[5760].iconId == 890105 and HotbarSystem.BANDAGE_RUNNER_DEFS[5761].iconId == 890106,
			"BUG646 Case5c: 5760/5761 use 890105/890106 (no Pro CombatAssist 890101-890104 collision)")

		-- [BUG-647] Case 6: Bandage Re-Apply Guard (Healing Buff 1069 / Veterinary Buff 1101 / expired timer safety)
		if BuffDebuff and BuffDebuff.BuffData and BuffDebuff.Timers then
			WindowData.ContainerWindow[MOCK_BP]    = { numItems = 0, ContainedItems = {} }
			WindowData.ContainerWindow[MOCK_WAIST] = { numItems = 1, ContainedItems = { { objectId = MOCK_BAND3 } } }
			WindowData.ObjectInfo[MOCK_BAND3]      = { objectType = 3617, quantity = 100 }

			-- Case 6a: Healing Buff 1069 active -> Healing guard ON blocks (TYPE_DELAY), Healing guard OFF allows (even with Vet ON)
			BuffDebuff.BuffData[1069] = { HasTimer = true }
			BuffDebuff.Timers[1069]   = 4.5
			BuffDebuff.BuffData[1101] = nil
			BuffDebuff.Timers[1101]   = nil
			HotbarSystem.SetBandageGuardEnabled("healing", true)
			HotbarSystem.SetBandageGuardEnabled("veterinary", true)
			emittedType, emittedId = nil, nil
			local r6a1 = HotbarSystem.PrepareBandageRunner(MOCK_MACRO, 5760, "self", 0)
			check(r6a1 == false and emittedType == SystemData.UserAction.TYPE_DELAY,
				"BUG647 Case6a1: Healing buff 1069 + guard ON blocks with TYPE_DELAY")

			HotbarSystem.SetBandageGuardEnabled("healing", false)
			emittedType, emittedId = nil, nil
			local r6a2 = HotbarSystem.PrepareBandageRunner(MOCK_MACRO, 5760, "self", 0)
			check(r6a2 == true and emittedType == SystemData.UserAction.TYPE_USE_ITEM and emittedId == MOCK_BAND3,
				"BUG647 Case6a2: Healing buff 1069 + Healing guard OFF allows TYPE_USE_ITEM")

			-- Case 6b: Veterinary Buff 1101 active -> Vet guard ON blocks, Vet guard OFF allows (even with Healing ON)
			BuffDebuff.BuffData[1069] = nil
			BuffDebuff.Timers[1069]   = nil
			BuffDebuff.BuffData[1101] = { HasTimer = true }
			BuffDebuff.Timers[1101]   = 2.0
			HotbarSystem.SetBandageGuardEnabled("healing", true)
			HotbarSystem.SetBandageGuardEnabled("veterinary", true)
			emittedType, emittedId = nil, nil
			local r6b1 = HotbarSystem.PrepareBandageRunner(MOCK_MACRO, 5761, "current", 0)
			check(r6b1 == false and emittedType == SystemData.UserAction.TYPE_DELAY,
				"BUG647 Case6b1: Veterinary buff 1101 + guard ON blocks with TYPE_DELAY")

			HotbarSystem.SetBandageGuardEnabled("veterinary", false)
			emittedType, emittedId = nil, nil
			local r6b2 = HotbarSystem.PrepareBandageRunner(MOCK_MACRO, 5761, "current", 0)
			check(r6b2 == true and emittedType == SystemData.UserAction.TYPE_USE_ITEM and emittedId == MOCK_BAND3,
				"BUG647 Case6b2: Veterinary buff 1101 + Vet guard OFF allows TYPE_USE_ITEM")

			-- Case 6c: Expired timer (HasTimer==true, Timers[1069]==0) -> never permanently locks
			BuffDebuff.BuffData[1069] = { HasTimer = true }
			BuffDebuff.Timers[1069]   = 0
			BuffDebuff.BuffData[1101] = nil
			BuffDebuff.Timers[1101]   = nil
			HotbarSystem.SetBandageGuardEnabled("healing", true)
			emittedType, emittedId = nil, nil
			local r6c = HotbarSystem.PrepareBandageRunner(MOCK_MACRO, 5760, "self", 0)
			check(r6c == true and emittedType == SystemData.UserAction.TYPE_USE_ITEM and emittedId == MOCK_BAND3,
				"BUG647 Case6c: expired timer (rem==0) never locks bandage guard")

			-- [BUG-648] Case 7a: Restored zombie Buff 1101 (HasTimer=false, no live _BandageBuffState) -> NEVER blocks & purges zombie
			local WRaw = (Artemis and Artemis.W_Raw) or (Artemis and Artemis.W) or towstring
			BuffDebuff.BuffData[1069] = nil
			BuffDebuff.Timers[1069]   = nil
			BuffDebuff.BuffData[1101] = { HasTimer = false }
			BuffDebuff.Timers[1101]   = nil
			HotbarSystem._BandageBuffState[1101] = nil
			HotbarSystem.SetBandageGuardEnabled("veterinary", true)
			emittedType, emittedId = nil, nil
			local r7a = HotbarSystem.PrepareBandageRunner(MOCK_MACRO, 5761, "current", 0)
			check(r7a == true and emittedType == SystemData.UserAction.TYPE_USE_ITEM and emittedId == MOCK_BAND3
				and BuffDebuff.BuffData[1101] == nil,
				"BUG648 Case7a: zombie HasTimer=false Buff 1101 never blocks and auto-purges")

			-- [BUG-648] Case 7b: Live HasTimer=false Buff 1101 blocks while within 12s cap, auto-expires after 12s
			BuffDebuff.BuffData[1101] = { HasTimer = false }
			BuffDebuff.Timers[1101]   = nil
			HotbarSystem.OnBandageBuffAdded(1101, false, 0)
			local blk7b1, kind7b1, rem7b1 = HotbarSystem.GetActiveBandageBlockInfo()
			check(blk7b1 == true and kind7b1 == "veterinary" and rem7b1 > 0,
				"BUG648 Case7b1: live HasTimer=false Buff 1101 blocks with positive countdown")
			HotbarSystem._BandageBuffState[1101].expireAt = ((Interface and tonumber(Interface.TimeSinceLogin)) or 0) - 0.5
			local blk7b2 = HotbarSystem.GetActiveBandageBlockInfo()
			check(blk7b2 == false and BuffDebuff.BuffData[1101] == nil,
				"BUG648 Case7b2: live HasTimer=false Buff 1101 auto-unblocks & purges after 12s cap")

			-- [BUG-648] Case 7c: Chat completion / resurrect-wait messages immediately clear live HasTimer=false Buff 1101
			BuffDebuff.BuffData[1101] = { HasTimer = false }
			HotbarSystem.OnBandageBuffAdded(1101, false, 0)
			local clearedRes = HotbarSystem.CheckBandageEndSystemMessage(0, WRaw("数分待ってから蘇生してください")) -- loc-skip:opl-match
			check(clearedRes == true and HotbarSystem._BandageBuffState[1101] == nil and BuffDebuff.BuffData[1101] == nil,
				"BUG648 Case7c1: resurrect-wait chat immediately clears HasTimer=false Buff 1101")

			BuffDebuff.BuffData[1069] = { HasTimer = false }
			HotbarSystem.OnBandageBuffAdded(1069, false, 0)
			local clearedDone = HotbarSystem.CheckBandageEndSystemMessage(0, WRaw("包帯を巻き終わった")) -- loc-skip:opl-match
			check(clearedDone == true and HotbarSystem._BandageBuffState[1069] == nil and BuffDebuff.BuffData[1069] == nil,
				"BUG648 Case7c2: bandage finish chat immediately clears HasTimer=false Buff 1069")

			-- [BUG-648] Case 7d: Unloaded First Aid Belt silent auto-load proceeds even while bandage buff is active
			WindowData.ContainerWindow[MOCK_BP]    = { numItems = 0, ContainedItems = {} }
			WindowData.ContainerWindow[MOCK_WAIST] = nil
			WindowData.ObjectInfo[MOCK_WAIST]      = { objectType = 41403, name = L"First Aid Belt", _mockFirstAidBelt = true }
			if HotbarSystem._LastBeltNativeOpenAt then HotbarSystem._LastBeltNativeOpenAt[MOCK_WAIST] = nil end
			BuffDebuff.BuffData[1069] = { HasTimer = true }
			BuffDebuff.Timers[1069]   = 5.0
			HotbarSystem.SetBandageGuardEnabled("healing", true)
			local armed7d = 0
			local origArm7d = ContainerWindow and ContainerWindow.ArmSilentSingleSubBagCapture
			if ContainerWindow then
				ContainerWindow.ArmSilentSingleSubBagCapture = function(cid) armed7d = cid; return true end
			end
			emittedType, emittedId = nil, nil
			HotbarSystem.PrepareBandageRunner(MOCK_MACRO, 5761, "current", 0)
			if ContainerWindow then ContainerWindow.ArmSilentSingleSubBagCapture = origArm7d end
			check(emittedType == SystemData.UserAction.TYPE_USE_ITEM and emittedId == MOCK_WAIST and armed7d == MOCK_WAIST,
				"BUG648 Case7d: unloaded belt silent auto-load is not blocked by active bandage buff")

			-- [BUG-648] Case 7e: BuffDebuff.SaveStateToSettings & RestoreStateFromSettings NEVER persist/restore 1069/1101
			if BuffDebuff.SaveStateToSettings and BuffDebuff.RestoreStateFromSettings and Artemis and Artemis.DataStore then
				local savedNums = {}
				local savedBools = {}
				local origDS = Artemis.DataStore
				local origOrder = BuffDebuff.TableOrder
				local origWinId = BuffDebuff.BuffWindowId
				local origWriteFile = BuffDebuff.WriteFallbackFile
				local origReadFile  = BuffDebuff.ReadFallbackFile
				local origCwByPlayer = (ChatWindow and type(ChatWindow.Settings) == "table") and ChatWindow.Settings.ArtemisBuffsByPlayer or nil
				local origPid = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.PlayerId) or 0
				local mockPid = (tonumber(origPid) and tonumber(origPid) > 0) and tonumber(origPid) or 999648
				local mockDS = {
					SaveNumber  = function(k, v) savedNums[k] = v end,
					LoadNumber  = function(k, d) return (savedNums[k] ~= nil) and savedNums[k] or d end,
					SaveBoolean = function(k, v) savedBools[k] = (v == true) end,
					LoadBoolean = function(k, d) if savedBools[k] ~= nil then return savedBools[k] end; return d == true end,
					SaveWString = function() end,
					LoadWString = function(_, d) return d or L"" end,
				}
				local ok7e = pcall(function()
					Artemis.DataStore = mockDS
					if ChatWindow and type(ChatWindow.Settings) == "table" then
						ChatWindow.Settings.ArtemisBuffsByPlayer = {}
					end
					BuffDebuff.WriteFallbackFile = function() end
					BuffDebuff.ReadFallbackFile  = function() return nil end
					BuffDebuff.TableOrder        = { 1069, 1101 }
					BuffDebuff.BuffWindowId      = { [1069] = true, [1101] = true }
					BuffDebuff.BuffData[1069]    = { HasTimer = true, good = true }
					BuffDebuff.Timers[1069]      = 5
					BuffDebuff.BuffData[1101]    = { HasTimer = false, good = true }
					BuffDebuff.Timers[1101]      = nil
					BuffDebuff.SaveStateToSettings()
					check((tonumber(savedNums["Artemis_Buff_Count"]) or -1) == 0,
						"BUG648 Case7e1: SaveStateToSettings never saves transient buffs 1069/1101")

					-- Now simulate legacy saved zombie 1101 & 1069 -> RestoreStateFromSettings MUST skip & purge them
					savedBools["Artemis_Buff_AllowRestore"] = true
					savedNums["Artemis_Buff_PlayerId"] = mockPid
					savedNums["Artemis_Buff_Count"]    = 2
					savedNums["Artemis_Buff_Id_1"]     = 1069
					savedNums["Artemis_Buff_HasT_1"]   = 0
					savedNums["Artemis_Buff_Id_2"]     = 1101
					savedNums["Artemis_Buff_HasT_2"]   = 0
					BuffDebuff.BuffData[1069]          = nil
					BuffDebuff.BuffData[1101]          = nil
					BuffDebuff.BuffWindowId            = {}
					BuffDebuff.TableOrder              = {}
					BuffDebuff.RestoreStateFromSettings()
					check(BuffDebuff.BuffData[1069] == nil and BuffDebuff.BuffData[1101] == nil
						and (tonumber(savedNums["Artemis_Buff_Count"]) or -1) == 0,
						"BUG648 Case7e2: RestoreStateFromSettings skips & purges legacy zombie 1069/1101")
				end)
				Artemis.DataStore            = origDS
				if ChatWindow and type(ChatWindow.Settings) == "table" then
					ChatWindow.Settings.ArtemisBuffsByPlayer = origCwByPlayer
				end
				BuffDebuff.TableOrder        = origOrder
				BuffDebuff.BuffWindowId      = origWinId
				BuffDebuff.WriteFallbackFile = origWriteFile
				BuffDebuff.ReadFallbackFile  = origReadFile
				check(ok7e == true, "BUG648 Case7e: Save/Restore transient buff check ran cleanly")
			end
		end
	end)

	-- Restore originals & purge mock entries
	HotbarSystem.SetBandageGuardEnabled("healing", origGuardHeal)
	HotbarSystem.SetBandageGuardEnabled("veterinary", origGuardVet)
	HotbarSystem._LastBandageGuardMsgAt      = origGuardMsgAt
	if HotbarSystem._BandageBuffState then
		HotbarSystem._BandageBuffState[1069] = origState1069
		HotbarSystem._BandageBuffState[1101] = origState1101
	end
	if BuffDebuff then
		if BuffDebuff.BuffData then
			BuffDebuff.BuffData[1069] = origBuff1069
			BuffDebuff.BuffData[1101] = origBuff1101
		end
		if BuffDebuff.Timers then
			BuffDebuff.Timers[1069] = origTimer1069
			BuffDebuff.Timers[1101] = origTimer1101
		end
	end
	HotbarSystem.GetPlayerBackpackId         = origGetBp
	HotbarSystem.GetEquippedWaistContainerId = origGetWaist
	DoesPlayerHaveItem                       = origHave
	if ItemProperties then ItemProperties.IsFirstAidBeltItem = origIsBelt end
	MacroSystemGetMacroIndexById             = origGetMIdx
	HotbarSystem.IsBandageRunnerMacroIndex   = origIsBandM
	UserActionMacroGetNumActions             = origNumAct
	UserActionMacroRemoveAction              = origRemAct
	UserActionMacroAddNewAction              = origAddAct
	UserActionHasTargetType                  = origHasTT
	UserActionSetTargetType                  = origSetTT
	UserActionSetTargetId                    = origSetTid
	UserActionSetIconId                      = origSetIcon
	UserActionDelaySetDelay                  = origDelDelay
	if SystemData and SystemData.Settings and SystemData.Settings.GameOptions then
		SystemData.Settings.GameOptions.legacyTargeting = origLegacy
	end
	if ContainerWindow then
		ContainerWindow.KnownPlayerSubBagItems      = origKnownPlSub
		ContainerWindow.KnownSubBagItems            = origKnownSub
		ContainerWindow.KnownSubBagItemMeta         = origKnownMeta
		ContainerWindow.IsInPlayerBackpackHierarchy = origInBpHier
		ContainerWindow.PlayerSubBagChangeSeq       = origSubBagSeq
	end
	if WindowUtils then
		WindowUtils.ChatPrint = origChatPrint
	end
	for _, cid in ipairs({ MOCK_BP, MOCK_BELT, MOCK_WAIST }) do
		if WindowData and WindowData.ContainerWindow then WindowData.ContainerWindow[cid] = nil end
	end
	for _, oid in ipairs({ MOCK_BAND1, MOCK_BAND2, MOCK_BAND3, MOCK_WAIST, MOCK_BELT }) do
		if WindowData and WindowData.ObjectInfo then WindowData.ObjectInfo[oid] = nil end
	end

	if not ok then failures[#failures + 1] = "BUG642 runtime error: " .. tostring(err) end
	return (#failures == 0), failures
end

function HotbarSystem.InitializeSkillCooldownListener()
	local win = HotbarSystem.SKILL_CD_EVENT_WIN
	if not DoesWindowNameExist(win) then
		pcall(CreateWindowFromTemplate, win, "ArtemisSolidRectTemplate", "Root")
	end
	if DoesWindowNameExist(win) then
		WindowSetDimensions(win, 1, 1)
		WindowSetShowing(win, false)
		if WindowSetHandleInput then WindowSetHandleInput(win, false) end
		if SystemData and SystemData.Events then
			if SystemData.Events.L_BUTTON_UP_PROCESSED then
				WindowRegisterEventHandler(win, SystemData.Events.L_BUTTON_UP_PROCESSED, "HotbarSystem.OnSkillCooldownLButtonUp")
			end
			if SystemData.Events.TEXT_ARRIVED then
				WindowRegisterEventHandler(win, SystemData.Events.TEXT_ARRIVED, "HotbarSystem.OnSkillCooldownTextArrived")
			end
		end
	end

	if not HotbarSystem._HookedSingleLeftClkTarget and type(HandleSingleLeftClkTarget) == "function" then
		HotbarSystem._HookedSingleLeftClkTarget = true
		local origClk = HandleSingleLeftClkTarget
		HandleSingleLeftClkTarget = function(objId)
			pcall(HotbarSystem.OnSkillCooldownSingleLeftClkTarget, objId)
			return origClk(objId)
		end
	end

	if not HotbarSystem._HookedUserActionUseSkill and type(UserActionUseSkill) == "function" then
		HotbarSystem._HookedUserActionUseSkill = true
		local origUseSkill = UserActionUseSkill
		UserActionUseSkill = function(skillId, ...)
			-- BUG-028: Do not fire fake cooldowns when explicitly suppressed (e.g. AFK/non-user context);
			-- real C++-accepted skill uses still trigger Interface.SkillUseRequest().
			if not HotbarSystem._SuppressSkillCd then
				pcall(HotbarSystem.OnSkillRequested, skillId, nil)
			end
			return origUseSkill(skillId, ...)
		end
	end
end

function HotbarSystem.ShutdownSkillCooldownListener()
	local win = HotbarSystem.SKILL_CD_EVENT_WIN
	if win and DoesWindowNameExist(win) then
		if SystemData and SystemData.Events then
			if SystemData.Events.L_BUTTON_UP_PROCESSED then
				pcall(WindowUnregisterEventHandler, win, SystemData.Events.L_BUTTON_UP_PROCESSED)
			end
			if SystemData.Events.TEXT_ARRIVED then
				pcall(WindowUnregisterEventHandler, win, SystemData.Events.TEXT_ARRIVED)
			end
		end
		pcall(DestroyWindow, win)
	end
end

function HotbarSystem.HandleUpdateActionItem()
	if HotbarSystem._SuppressUpdateActionEvent then return end
	if not SystemData or not SystemData.UpdateActionItem then return end
	if SystemData.UpdateActionItem.hotbarId == SystemData.MacroSystem.STATIC_MACRO_ID then
		if MacroEditWindow and MacroEditWindow.UpdateMacroActionList then
			MacroEditWindow.UpdateMacroActionList("ActionEditMacro", SystemData.UpdateActionItem.hotbarId, SystemData.UpdateActionItem.itemIndex)
		end
	else
		Hotbar.ClearHotbarItem(SystemData.UpdateActionItem.hotbarId, SystemData.UpdateActionItem.itemIndex, true)
		Hotbar.SetHotbarItem(SystemData.UpdateActionItem.hotbarId, SystemData.UpdateActionItem.itemIndex)
	end
end

function HotbarSystem.Update(timePassed)
	timePassed = timePassed or 0.05
	if HotbarSystem.PendingBandageAutoTarget then
		HotbarSystem.TryConsumePendingBandageTarget()
	end
	if HotbarSystem.PendingNinjaAutoTarget then
		HotbarSystem.TryConsumePendingNinjaTarget()
	end

	if Hotbar and Hotbar.ResizingBar and Hotbar.UpdateLiveResize then
		pcall(Hotbar.UpdateLiveResize)
	end

	local nowClock = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	HotbarSystem.ProcessPendingVirtueTarget(nowClock)

	-- 0A. Process scheduled post-use OPL charge refreshes (+0.16s, +0.45s, +0.90s)
	if HotbarSystem.PendingChargeRefreshes and next(HotbarSystem.PendingChargeRefreshes) ~= nil then
		for oid, req in pairs(HotbarSystem.PendingChargeRefreshes) do
			if not req or nowClock >= (req.expireAt or 0) or (DoesPlayerHaveItem and not DoesPlayerHaveItem(oid)) then
				if ItemProperties and ItemProperties.InvalidateObjectPropsCache then
					ItemProperties.InvalidateObjectPropsCache(oid)
				end
				HotbarSystem.PendingChargeRefreshes[oid] = nil
			elseif nowClock >= (req.nextAt or 0) then
				if ItemProperties and ItemProperties.InvalidateObjectPropsCache then
					ItemProperties.InvalidateObjectPropsCache(oid, "reopen")
				end
				if req.element then
					HotbarSystem.DirtyObjectSlots[req.element] = true
				else
					HotbarSystem.OnItemOplArrived(oid)
				end
				req.step   = (req.step or 1) + 1
				req.nextAt = nowClock + ((req.step == 2) and 0.30 or 0.45)
			end
		end
	end

	-- 0B. Detect backpack item count, equipped waist item, or tier-2 sub-bag changes (0ms O(1) integer checks)
	local bpIdGlobal = HotbarSystem.GetPlayerBackpackId()
	local bpCntGlobal = (bpIdGlobal and bpIdGlobal > 0) and HotbarSystem.GetContainerItemCount(bpIdGlobal) or nil
	local waistIdGlobal = HotbarSystem.GetEquippedWaistContainerId and HotbarSystem.GetEquippedWaistContainerId() or 0
	local subBagSeqGlobal = (ContainerWindow and tonumber(ContainerWindow.PlayerSubBagChangeSeq)) or 0
	local bpChangedThisTick = false
	if (bpCntGlobal ~= nil and HotbarSystem._LastBpItemCount ~= bpCntGlobal)
		or (HotbarSystem._LastWaistObjId ~= waistIdGlobal)
		or (HotbarSystem._LastSubBagChangeSeq ~= subBagSeqGlobal)
	then
		if bpCntGlobal ~= nil then HotbarSystem._LastBpItemCount = bpCntGlobal end
		HotbarSystem._LastWaistObjId      = waistIdGlobal
		HotbarSystem._LastSubBagChangeSeq = subBagSeqGlobal
		bpChangedThisTick = true
		if HotbarSystem._ChargedSlotTypes then
			for _, elMap in pairs(HotbarSystem._ChargedSlotTypes) do
				if type(elMap) == "table" then
					for el, _ in pairs(elMap) do
						HotbarSystem.DirtyObjectSlots[el] = true
					end
				end
			end
		end
		if ItemProperties and ItemProperties.PinnedHotbarProps and ItemProperties.InvalidateObjectPropsCache then
			for _, pinnedId in pairs(ItemProperties.PinnedHotbarProps) do
				if pinnedId and pinnedId > 0 then
					ItemProperties.InvalidateObjectPropsCache(pinnedId)
				end
			end
		end
	end

	-- 1. Special Actions (WarMode, AlwaysRun, Bandages) — BUG-574: Pre-parsed coords + dirty skip
	local inWarNow = (WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.InWarMode == true)
	local alwaysRunNow = (SystemData and SystemData.Settings and SystemData.Settings.GameOptions and SystemData.Settings.GameOptions.alwaysRun == true)
	local bandDelay = tonumber(HotbarSystem.BandageDelayTime) or 0
	for id, tbl in pairs(HotbarSystem.SpecialActions) do
		if type(tbl) == "table" then
			for element, curElement in pairs(tbl) do
				local hotbarId = GetSlotCoords(element)
				if hotbarId and not Hotbar.IsShrunken(hotbarId) and DoesWindowNameExist(element) then
					local st = HotbarSystem._SpecialState[curElement]
					if not st then
						st = {}
						HotbarSystem._SpecialState[curElement] = st
					end
					if id == 3 then
						if st.war ~= inWarNow then
							st.war = inWarNow
							HotbarSystem.SetSlotAlert(curElement, inWarNow, 255, 55, 55, 0.38)
						end
					elseif id == 83 then
						if st.run ~= alwaysRunNow then
							st.run = alwaysRunNow
							HotbarSystem.SetSlotAlert(curElement, alwaysRunNow, 56, 189, 248, 0.30)
						end
					elseif id == 86 or id == 87 or id == 5760 or id == 5761 then
						if bandDelay > 0 or st.hadCd then
							st.hadCd = (bandDelay > 0)
							HotbarSystem.UpdateCooldownSlot(curElement, bandDelay, 7)
						end
					end
					if not st.disabledCleared then
						st.disabledCleared = true
						ButtonSetDisabledFlag(curElement, false)
					end
				end
			end
		end
	end

	-- 2. Object Slots (Backpack counter, Potions, Apples, Grapes, Talismans, Charged Consumables)
	local pendingRebinds = nil
	local pendingObjTypeRebinds = nil
	local bandCd = tonumber(HotbarSystem.BandageDelayTime) or 0
	local healPotCd = tonumber(HotbarSystem.HealPotDelayTime) or 0
	local appleCd = tonumber(HotbarSystem.AppleDelayTime) or 0
	local grapeCd = tonumber(HotbarSystem.GrapeDelayTime) or 0
	for id, tbl in pairs(HotbarSystem.ObjectSlots) do
		if type(tbl) == "table" then
			for curElement, itemLoc in pairs(tbl) do
				local hotbarId = (itemLoc and itemLoc.hotbarId) or GetSlotCoords(curElement)
				if hotbarId and not Hotbar.IsShrunken(hotbarId) and DoesWindowNameExist(curElement) then
					local item = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[id]
					local resolvedObjType, resolvedHue = 0, 0

					if id == 5011 or (itemLoc and itemLoc.iconId == 860011) then
						if bpChangedThisTick or not itemLoc._initBpCnt then
							itemLoc._initBpCnt = true
							if DoesWindowNameExist(curElement .. "Quantity") then
								LabelSetText(curElement .. "Quantity", bpCntGlobal ~= nil and Knumber(bpCntGlobal) or L"")
							end
						end
					elseif itemLoc and itemLoc.type == SystemData.UserAction.TYPE_USE_ITEM then
						local now = nowClock
						local hasItem = (DoesPlayerHaveItem and DoesPlayerHaveItem(id)) == true
						local inGrace = false
						if not hasItem and itemLoc.dropGraceUntil and now < itemLoc.dropGraceUntil then
							hasItem = true
							inGrace = true
							itemLoc._hadDropGrace = true
						end
						local graceEnded = (not inGrace and itemLoc._hadDropGrace == true)
						if graceEnded then itemLoc._hadDropGrace = nil end

						local metaType, metaHue, slotMeta = HotbarSystem.GetSlotItemMeta(curElement)
						local curHue = (item and tonumber(item.hueId) and tonumber(item.hueId) > 0 and tonumber(item.hueId)) or itemLoc.lastHueId or metaHue or 0
						local oType  = (item and tonumber(item.objectType) and tonumber(item.objectType) > 0 and tonumber(item.objectType)) or itemLoc.lastObjType or metaType or itemLoc.iconId or 0
						resolvedObjType, resolvedHue = oType, curHue

						-- BUG-574: Event-driven missing-item failover (only on first miss, bpChangedThisTick, dirty slot, or drop-grace end; 0 idle full-scans!)
						if oType > 0 and oType ~= 8901 and itemLoc.hotbarId and itemLoc.itemIndex then
							if not hasItem then
								local needFailover = (not itemLoc._missingChecked) or bpChangedThisTick or (HotbarSystem.DirtyObjectSlots[curElement] == true) or graceEnded
								if needFailover then
									itemLoc._missingChecked = true
									local bestOid, bestObj, bestInfo = HotbarSystem.FindBestMatchingObjectInBackpack(curElement, 0, oType, curHue, 0, nil)
									if bestOid and bestOid > 0 and bestOid ~= id and bestInfo and not bestInfo.isContainer and not bestInfo.isEquipment and bestInfo.transcendencePoints == nil then
										pendingRebinds = pendingRebinds or {}
										table.insert(pendingRebinds, {
											element   = curElement,
											hotbarId  = itemLoc.hotbarId,
											itemIndex = itemLoc.itemIndex,
											subIndex  = itemLoc.subIndex or 0,
											newObjId  = bestOid,
											objType   = oType,
											hueId     = (bestObj and tonumber(bestObj.hueId)) or curHue,
										})
									end
								end
							else
								itemLoc._missingChecked = false
								if slotMeta and slotMeta.isConsumableCharged and (bpChangedThisTick or HotbarSystem.DirtyObjectSlots[curElement]) then
									local bestOid, bestObj, bestInfo = HotbarSystem.FindBestMatchingObjectInBackpack(curElement, 0, oType, curHue, id, item)
									if bestOid and bestOid > 0 and bestOid ~= id and HotbarSystem.IsNonEquipmentChargedItem(bestInfo, oType) then
										local isBelt = IsNinjaBeltType(oType) or (bestInfo and bestInfo.isNinjaBelt)
										local shouldRebind = false
										if isBelt then
											-- BUG-398 / BUG-408: Never rebind away from equipped waist Ninja Belt; when unequipped in backpack, auto-failover on 0ch / fewest charges
											local curInfo = ItemProperties and ItemProperties.GetHotbarItemDisplayInfo and ItemProperties.GetHotbarItemDisplayInfo(id, item)
											local curChg  = curInfo and tonumber(curInfo.charges) or 999999
											local bestChg = bestInfo and tonumber(bestInfo.charges) or 0
											if id ~= waistIdGlobal then
												if bestOid == waistIdGlobal and bestChg > 0 then
													shouldRebind = true
												elseif bestChg > 0 and (curChg <= 0 or bestChg < curChg) then
													shouldRebind = true
												end
											end
										else
											local curInfo = ItemProperties and ItemProperties.GetHotbarItemDisplayInfo and ItemProperties.GetHotbarItemDisplayInfo(id, item)
											local curChg  = curInfo and tonumber(curInfo.charges) or 999999
											local bestChg = bestInfo and tonumber(bestInfo.charges) or 0
											if bestChg > 0 and (curChg <= 0 or bestChg < curChg) then
												shouldRebind = true
											end
										end
										if shouldRebind then
											pendingRebinds = pendingRebinds or {}
											table.insert(pendingRebinds, {
												element   = curElement,
												hotbarId  = itemLoc.hotbarId,
												itemIndex = itemLoc.itemIndex,
												subIndex  = itemLoc.subIndex or 0,
												newObjId  = bestOid,
												objType   = oType,
												hueId     = (bestObj and tonumber(bestObj.hueId)) or curHue,
											})
										end
									end
								end
							end
						end

						local curQty = (hasItem and item and tonumber(item.quantity)) or (hasItem and 1) or nil
						local vType  = (EquipmentData and EquipmentData.ResolveVisualTileArtId and EquipmentData.ResolveVisualTileArtId(oType, curQty)) or oType
						local stuckOutOfStock = hasItem and HotbarSystem.SlotFilters[curElement] and HotbarSystem.SlotFilters[curElement]["out_of_stock"] ~= nil
						local stateChanged = (itemLoc.lastHasItem ~= hasItem or (hasItem and curHue > 0 and itemLoc.lastHueId ~= curHue) or itemLoc.lastVisualType ~= vType or stuckOutOfStock or itemLoc.lastRawQty ~= curQty)
						if stateChanged then
							itemLoc.lastHasItem = hasItem
							itemLoc.lastRawQty  = curQty
							if oType > 0 then itemLoc.lastObjType = oType end
							if curHue > 0 then itemLoc.lastHueId = curHue end
							itemLoc.lastVisualType = vType
							local elemIcon = curElement .. "SquareIcon"
							if hasItem then
								HotbarSystem.SetSlotFilter(curElement, "out_of_stock", false)
								if oType > 0 and DoesWindowNameExist(elemIcon) then
									HotbarSystem.RenderTileArtOnSlot(elemIcon, oType, curHue, item and item.hue, curQty)
									WindowSetTintColor(elemIcon, 255, 255, 255)
									WindowSetAlpha(elemIcon, 1.0)
								end
							else
								if oType > 0 and DoesWindowNameExist(elemIcon) then
									HotbarSystem.RenderTileArtOnSlot(elemIcon, oType, curHue, item and item.hue, nil)
								end
								if DoesWindowNameExist(elemIcon) then
									WindowSetTintColor(elemIcon, 115, 115, 115)
								end
								HotbarSystem.SetSlotFilter(curElement, "out_of_stock", true)
							end
						end
						-- BUG-387: Event-driven dirty update (zero 0.50s idle polling!)
						local isDirtySlot = (HotbarSystem.DirtyObjectSlots[curElement] == true)
						if DoesWindowNameExist(curElement .. "Quantity") and (stateChanged or bpChangedThisTick or isDirtySlot or not itemLoc._initQtyDone) then
							itemLoc._initQtyDone = true
							HotbarSystem.DirtyObjectSlots[curElement] = nil
							local qtyText, isEquip, effNum, isCharge = L"", false, nil, false
							if hasItem then
								qtyText, isEquip, effNum, isCharge = HotbarSystem.ResolveSlotQuantityLabel(
									curElement, SystemData.UserAction.TYPE_USE_ITEM, id, item and item.quantity, oType, curHue, id, item
								)
							end
							if itemLoc.lastQtyText ~= qtyText or itemLoc.lastIsCharge ~= (isCharge == true) then
								itemLoc.lastQtyText = qtyText
								itemLoc.lastIsCharge = (isCharge == true)
								ApplySlotQuantityVisual(curElement, qtyText, isCharge, effNum)
							end
							if hasItem then
								local alertVal = (effNum ~= nil) and effNum or (curQty or 0)
								if not isEquip and alertVal > 0 and alertVal < 20 and Interface and Interface.LoadBoolean and Interface.LoadBoolean(curElement .. "EnableAlert", false) then
									local alpha = math.min(0.48, math.max(0.18, (1.0 - (alertVal / 20)) * 0.48))
									HotbarSystem.SetSlotAlert(curElement, true, 255, 55, 55, alpha)
								else
									HotbarSystem.SetSlotAlert(curElement, false)
								end
							end
						end
					elseif itemLoc and itemLoc.type == SystemData.UserAction.TYPE_USE_OBJECTTYPE then
						local now = nowClock
						if id > 0 and id < 2147483648 and WindowData and WindowData.ObjectTypeQuantity and not WindowData.ObjectTypeQuantity[id] and RegisterWindowData then
							pcall(RegisterWindowData, WindowData.ObjectTypeQuantity.Type, id)
							HotbarSystem.RegisteredGenericObjectType[curElement] = id
						end
						local qItem = (id > 0 and id < 2147483648 and WindowData and WindowData.ObjectTypeQuantity) and WindowData.ObjectTypeQuantity[id] or nil
						local q = (qItem and tonumber(qItem.quantity)) or 0
						-- Cache static actObjType/actHue per slot (reused in cooldown block below — eliminates duplicate C++ query!)
						local actObjType = itemLoc._cachedActObjType
						local actHue     = itemLoc._cachedActHue
						if actObjType == nil then
							actObjType, actHue = 0, 0
							if UserActionUseObjectTypeGetObjectTypeHue then
								local rawT, rawH = UserActionUseObjectTypeGetObjectTypeHue(id)
								actObjType = tonumber(rawT) or 0
								actHue     = tonumber(rawH) or 0
							end
							itemLoc._cachedActObjType = actObjType
							itemLoc._cachedActHue     = actHue
						end
						local cppNextId = (UserActionGetNextObjectId and UserActionGetNextObjectId(id)) or 0
						local realId = cppNextId
						if (not realId or realId <= 0) and HotbarSystem.GetSlotPreferredObjectId then
							local prefId = HotbarSystem.GetSlotPreferredObjectId(curElement)
							if prefId and prefId > 0 and DoesPlayerHaveItem and DoesPlayerHaveItem(prefId) then
								realId = prefId
							end
						end
						local realObj = (realId and realId > 0 and WindowData and WindowData.ObjectInfo) and WindowData.ObjectInfo[realId] or nil
						if q <= 0 and realId and realId > 0 and DoesPlayerHaveItem and DoesPlayerHaveItem(realId) then
							q = (realObj and tonumber(realObj.quantity)) or 1
						end
						local inGrace = (q <= 0 and itemLoc.dropGraceUntil ~= nil and now < itemLoc.dropGraceUntil)
						if inGrace then itemLoc._hadDropGrace = true end
						local graceEnded = (not inGrace and itemLoc._hadDropGrace == true)
						if graceEnded then itemLoc._hadDropGrace = nil end

						-- BUG-574: Event-driven missing-item scan (0 idle 0.50s full-backpack scans!)
						if q <= 0 and HotbarSystem.FindBestMatchingObjectInBackpack
							and (not itemLoc._missingChecked or bpChangedThisTick or (HotbarSystem.DirtyObjectSlots[curElement] == true) or graceEnded)
						then
							itemLoc._missingChecked = true
							local scanType = (qItem and tonumber(qItem.objectType) and tonumber(qItem.objectType) > 0 and tonumber(qItem.objectType))
								or (actObjType > 0 and actObjType)
								or itemLoc.lastObjType
								or itemLoc.iconId
								or 0
							local scanHue = (qItem and tonumber(qItem.hueId) and tonumber(qItem.hueId) > 0 and tonumber(qItem.hueId))
								or (actHue > 0 and actHue)
								or itemLoc.lastHueId
								or 0
							local bestOid, bestObj, _, totalQty = HotbarSystem.FindBestMatchingObjectInBackpack(curElement, id, scanType, scanHue, realId, realObj)
							if bestOid and bestOid > 0 then
								realId  = bestOid
								realObj = bestObj or (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[bestOid]) or realObj
								q       = math.max(1, tonumber(totalQty) or (realObj and tonumber(realObj.quantity)) or 1)
								if HotbarSystem.SetSlotPreferredObjectId then
									HotbarSystem.SetSlotPreferredObjectId(curElement, bestOid)
								end
							end
						elseif q > 0 then
							itemLoc._missingChecked = false
						end
						-- BUG-415: Queue C++ TYPE_USE_OBJECTTYPE rebind outside ObjectSlots iteration when C++ exact-hue lookup failed
						if (not cppNextId or cppNextId <= 0) and realId and realId > 0 and realObj then
							local bType = tonumber(realObj.objectType) or 0
							local bHue  = (realObj.hueId ~= nil) and tonumber(realObj.hueId) or 0
							if bType > 0 and (bType ~= actObjType or bHue ~= actHue)
								and (IsCursedCurioType(bType) or IsNinjaBeltType(bType) or IsFukiyaType(bType) or bType >= 32768)
							then
								pendingObjTypeRebinds = pendingObjTypeRebinds or {}
								table.insert(pendingObjTypeRebinds, {
									element   = curElement,
									hotbarId  = itemLoc.hotbarId,
									itemIndex = itemLoc.itemIndex,
									subIndex  = itemLoc.subIndex or 0,
									objType   = bType,
									hueId     = bHue,
									bestOid   = realId,
								})
							end
						end
						local hasItem = (q >= 1)
						if not hasItem and inGrace then
							hasItem = true
							q = 1
						end
						local curHue = (realObj and tonumber(realObj.hueId) and tonumber(realObj.hueId) > 0 and tonumber(realObj.hueId))
							or (qItem and tonumber(qItem.hueId) and tonumber(qItem.hueId) > 0 and tonumber(qItem.hueId))
							or (actHue > 0 and actHue)
							or itemLoc.lastHueId
							or 0
						local oType = (realObj and tonumber(realObj.objectType) and tonumber(realObj.objectType) > 0 and tonumber(realObj.objectType))
							or (qItem and tonumber(qItem.objectType) and tonumber(qItem.objectType) > 0 and tonumber(qItem.objectType))
							or (actObjType > 0 and actObjType)
							or itemLoc.iconId
							or 0
						resolvedObjType, resolvedHue = oType, curHue

						local curQty = hasItem and q or nil
						local vType  = (EquipmentData and EquipmentData.ResolveVisualTileArtId and EquipmentData.ResolveVisualTileArtId(oType, curQty)) or oType
						local stuckOutOfStock = hasItem and HotbarSystem.SlotFilters[curElement] and HotbarSystem.SlotFilters[curElement]["out_of_stock"] ~= nil
						local stateChanged = (itemLoc.lastHasItem ~= hasItem or (hasItem and curHue > 0 and itemLoc.lastHueId ~= curHue) or itemLoc.lastVisualType ~= vType or stuckOutOfStock or itemLoc.lastRawQty ~= curQty)
						if stateChanged then
							itemLoc.lastHasItem = hasItem
							itemLoc.lastRawQty  = curQty
							if oType > 0 then itemLoc.lastObjType = oType end
							if curHue > 0 then itemLoc.lastHueId = curHue end
							itemLoc.lastVisualType = vType
							local elemIcon = curElement .. "SquareIcon"
							if hasItem then
								HotbarSystem.SetSlotFilter(curElement, "out_of_stock", false)
								if oType > 0 and DoesWindowNameExist(elemIcon) then
									HotbarSystem.RenderTileArtOnSlot(elemIcon, oType, curHue, realObj and realObj.hue, curQty)
									WindowSetTintColor(elemIcon, 255, 255, 255)
									WindowSetAlpha(elemIcon, 1.0)
								end
							elseif oType > 0 and DoesWindowNameExist(elemIcon) then
								HotbarSystem.RenderTileArtOnSlot(elemIcon, oType, curHue, realObj and realObj.hue, nil)
								WindowSetTintColor(elemIcon, 115, 115, 115)
								HotbarSystem.SetSlotFilter(curElement, "out_of_stock", true)
							end
						end
						-- BUG-387: Event-driven dirty update (zero 0.50s idle polling!)
						local isDirtySlot = (HotbarSystem.DirtyObjectSlots[curElement] == true)
						if DoesWindowNameExist(curElement .. "Quantity") and (stateChanged or bpChangedThisTick or isDirtySlot or not itemLoc._initQtyDone) then
							itemLoc._initQtyDone = true
							HotbarSystem.DirtyObjectSlots[curElement] = nil
							local qtyText, isEquip, effNum, isCharge = L"", false, nil, false
							if hasItem then
								qtyText, isEquip, effNum, isCharge = HotbarSystem.ResolveSlotQuantityLabel(
									curElement, SystemData.UserAction.TYPE_USE_OBJECTTYPE, id, q, oType, curHue, realId, realObj
								)
							end
							if itemLoc.lastQtyText ~= qtyText or itemLoc.lastIsCharge ~= (isCharge == true) then
								itemLoc.lastQtyText = qtyText
								itemLoc.lastIsCharge = (isCharge == true)
								ApplySlotQuantityVisual(curElement, qtyText, isCharge, effNum)
							end
							if hasItem then
								local alertVal = (effNum ~= nil) and effNum or q
								if not isEquip and alertVal > 0 and alertVal < 20 and Interface and Interface.LoadBoolean and Interface.LoadBoolean(curElement .. "EnableAlert", false) then
									local alpha = math.min(0.48, math.max(0.18, (1.0 - (alertVal / 20)) * 0.48))
									HotbarSystem.SetSlotAlert(curElement, true, 255, 55, 55, alpha)
								else
									HotbarSystem.SetSlotAlert(curElement, false)
								end
							end
						end
					end

					-- BUG-574: Reuse resolvedObjType/resolvedHue (eliminates duplicate UserActionUseObjectTypeGetObjectTypeHue C++ call)
					local objectType, hue = resolvedObjType, resolvedHue
					if objectType == 0 and item then
						objectType = tonumber(item.objectType) or 0
						hue = tonumber(item.hueId) or hue
					end

					local hadCdVis = (HotbarSystem._CooldownVisualState[curElement] ~= nil)
					if objectType == 3617 or objectType == 3817 then
						if bandCd > 0 or hadCdVis then
							HotbarSystem.UpdateCooldownSlot(curElement, bandCd, 7)
						end
					elseif objectType == 3852 then
						if healPotCd > 0 or hadCdVis then
							HotbarSystem.UpdateCooldownSlot(curElement, healPotCd, 10)
						end
					elseif objectType == 12248 and hue == 1160 then
						if appleCd > 0 or hadCdVis then
							HotbarSystem.UpdateCooldownSlot(curElement, appleCd, 30)
						end
					elseif objectType == 12247 and hue == 1154 then
						if grapeCd > 0 or hadCdVis then
							HotbarSystem.UpdateCooldownSlot(curElement, grapeCd, 120)
						end
					elseif objectType == 3849 and (hue == 13 or hue == 1160 or hue == 1161 or hue == 1260) then
						local snRem, snMax = HotbarSystem.GetCooldown("Supernova")
						if snRem > 0 or hadCdVis then
							HotbarSystem.UpdateCooldownSlot(curElement, snRem, snMax > 0 and snMax or 120)
						end
					elseif objectType == 3846 and (hue == 1161 or hue == 1160 or hue == 1260) then
						local cfRem, cfMax = HotbarSystem.GetCooldown("Conflagration")
						if cfRem > 0 or hadCdVis then
							HotbarSystem.UpdateCooldownSlot(curElement, cfRem, cfMax > 0 and cfMax or 30)
						end
					end
				end
			end
		end
	end

	if pendingRebinds then
		for _, rb in ipairs(pendingRebinds) do
			if HotbarSystem.RebindUseItemSlot(rb.element, rb.hotbarId, rb.itemIndex, rb.subIndex, rb.newObjId, rb.objType, rb.hueId) then
				local newObj = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[rb.newObjId] or nil
				local elemIcon = rb.element .. "SquareIcon"
				if DoesWindowNameExist(elemIcon) and rb.objType > 0 then
					HotbarSystem.RenderTileArtOnSlot(elemIcon, rb.objType, rb.hueId, newObj and newObj.hue, (newObj and tonumber(newObj.quantity)) or 1)
					WindowSetTintColor(elemIcon, 255, 255, 255)
					WindowSetAlpha(elemIcon, 1.0)
				end
				HotbarSystem.SetSlotFilter(rb.element, "out_of_stock", false)
				local qtyLabel, _, effNum, isCharge = HotbarSystem.ResolveSlotQuantityLabel(
					rb.element, SystemData.UserAction.TYPE_USE_ITEM, rb.newObjId, (newObj and newObj.quantity) or 1, rb.objType, rb.hueId, rb.newObjId, newObj
				)
				ApplySlotQuantityVisual(rb.element, qtyLabel, isCharge, effNum)
			end
		end
	end

	if pendingObjTypeRebinds then
		for _, rb in ipairs(pendingObjTypeRebinds) do
			local didRebind, newActId = HotbarSystem.RebindUseObjectTypeSlot(rb.element, rb.hotbarId, rb.itemIndex, rb.subIndex, rb.objType, rb.hueId, rb.bestOid)
			if didRebind and newActId then
				local newObj = (rb.bestOid and rb.bestOid > 0 and WindowData and WindowData.ObjectInfo) and WindowData.ObjectInfo[rb.bestOid] or nil
				local elemIcon = rb.element .. "SquareIcon"
				if DoesWindowNameExist(elemIcon) and rb.objType > 0 then
					HotbarSystem.RenderTileArtOnSlot(elemIcon, rb.objType, rb.hueId, newObj and newObj.hue, (newObj and tonumber(newObj.quantity)) or 1)
					WindowSetTintColor(elemIcon, 255, 255, 255)
					WindowSetAlpha(elemIcon, 1.0)
				end
				HotbarSystem.SetSlotFilter(rb.element, "out_of_stock", false)
				local qtyLabel, _, effNum, isCharge = HotbarSystem.ResolveSlotQuantityLabel(
					rb.element, SystemData.UserAction.TYPE_USE_OBJECTTYPE, newActId, (newObj and tonumber(newObj.quantity)) or 1, rb.objType, rb.hueId, rb.bestOid, newObj
				)
				ApplySlotQuantityVisual(rb.element, qtyLabel, isCharge, effNum)
			end
		end
	end

	-- 3. Skill Slots & Macro Slots containing Cooldown Skills (BUG-014: absolute-clock NextSkillTime)
	HotbarSystem.ProcessSkillCooldownState(nowClock)
	local skillRem = math.max(0, (HotbarSystem.SkillDelayExpireAt or 0) - nowClock)
	HotbarSystem.SkillDelayTime = skillRem
	local skillMax = HotbarSystem.SkillDelayTimeMax or 0
	local isGlobalSkillCd = (HotbarSystem.SkillDelayGlobal == true)
	local activeSkillId   = HotbarSystem.SkillDelaySkillId or -1

	for id, tbl in pairs(HotbarSystem.Skills) do
		if type(tbl) == "table" then
			local eligible = (HotbarSystem.SKILL_COOLDOWN_INFO and HotbarSystem.SKILL_COOLDOWN_INFO[id] ~= nil)
			local slotRem = (eligible and skillRem > 0 and (isGlobalSkillCd or activeSkillId == id)) and skillRem or 0
			for element, _ in pairs(tbl) do
				if slotRem > 0 or HotbarSystem._CooldownVisualState[element] ~= nil then
					local hotbarId = GetSlotCoords(element)
					if hotbarId and not Hotbar.IsShrunken(hotbarId) and DoesWindowNameExist(element) then
						HotbarSystem.UpdateCooldownSlot(element, slotRem, skillMax)
					end
				end
			end
		end
	end

	if HotbarSystem.MacroSkillSlots then
		for element, mSkillId in pairs(HotbarSystem.MacroSkillSlots) do
			if mSkillId then
				local slotRem = (skillRem > 0 and (isGlobalSkillCd or activeSkillId == mSkillId)) and skillRem or 0
				if slotRem > 0 or HotbarSystem._CooldownVisualState[element] ~= nil then
					local hotbarId = GetSlotCoords(element)
					if hotbarId and not Hotbar.IsShrunken(hotbarId) and DoesWindowNameExist(element) then
						HotbarSystem.UpdateCooldownSlot(element, slotRem, skillMax)
					end
				end
			end
		end
	end

	-- 4. Spell Slots (Cooldowns + Range / Mana / Casting Filters) — BUG-574: Pre-parsed coords + per-tick AutoTarget cache + dirty filters
	local atMod = Artemis and Artemis.AutoTarget
	if atMod and atMod.BeginRangeSyncTick then
		atMod.BeginRangeSyncTick()
	end
	local isCastingNow = (Interface and Interface.CurrentSpell and Interface.CurrentSpell.casting) == true
	local evaCd  = tonumber(HotbarSystem.EvasionCooldown) or 0
	local attCd  = tonumber(HotbarSystem.AttunementCooldown) or 0
	local ethCd  = tonumber(HotbarSystem.EtherealVoyageCooldown) or 0
	local reflCd = tonumber(HotbarSystem.ReflectionCooldown) or 0

	for id, tbl in pairs(HotbarSystem.Spells) do
		if type(tbl) == "table" then
			for element, _ in pairs(tbl) do
				local hotbarId, itemIndex = GetSlotCoords(element)
				if hotbarId and not Hotbar.IsShrunken(hotbarId) and DoesWindowNameExist(element) then
					local hadCdVis = (HotbarSystem._CooldownVisualState[element] ~= nil)
					if id == 403 then
						if evaCd > 0 or hadCdVis then HotbarSystem.UpdateCooldownSlot(element, evaCd, 16) end
					elseif id == 604 then
						if attCd > 0 or hadCdVis then HotbarSystem.UpdateCooldownSlot(element, attCd, 120) end
					elseif id == 613 then
						if ethCd > 0 or hadCdVis then HotbarSystem.UpdateCooldownSlot(element, ethCd, 300) end
					elseif id == 36 then
						if reflCd > 0 or hadCdVis then HotbarSystem.UpdateCooldownSlot(element, reflCd, 30) end
					end

					-- [BUG-173] Never lock or red-overlay TARGETTYPE_CURRENT spells when out of range.
					if atMod and atMod.SyncOutOfRangeFallback then
						atMod.SyncOutOfRangeFallback(hotbarId, itemIndex, id)
					end

					local st = HotbarSystem._SpellSlotState[element]
					if not st then
						st = {}
						HotbarSystem._SpellSlotState[element] = st
					end
					if not st.initDone or (HotbarSystem.SlotFilters[element] and HotbarSystem.SlotFilters[element]["out_of_range"] ~= nil) then
						HotbarSystem.SetSlotFilter(element, "out_of_range", false)
					end
					if not st.initDone or st.casting ~= isCastingNow then
						st.casting = isCastingNow
						HotbarSystem.SetSlotFilter(element, "casting", isCastingNow)
					end
					if not st.initDone then
						st.initDone = true
						ButtonSetDisabledFlag(element, false)
					end
				end
			end
		end
	end
	if atMod and atMod.EndRangeSyncTick then
		atMod.EndRangeSyncTick()
	end

	-- 5. Player Stat Slots (BUG-574: Zero-allocation per-slot numeric dirty check instead of 22-arg string.format)
	if HotbarSystem.PlayerStatsElements and next(HotbarSystem.PlayerStatsElements) ~= nil and WindowData and WindowData.PlayerStatus then
		for element, statId in pairs(HotbarSystem.PlayerStatsElements) do
			HotbarSystem.UpdatePlayerStatLabel(element, statId, false)
		end
	end
end

function HotbarSystem.UpdateMacroReferenceSlot(macroIndex)
	local id = macroIndex or (WindowData and WindowData.UpdateInstanceId)
	if not id then return end
	if not HotbarSystem.MacroReferenceSlots[id] and SystemData and SystemData.MacroSystem and MacroSystemGetNumMacros then
		local num = tonumber(MacroSystemGetNumMacros()) or 0
		if id >= 1 and id <= num then
			local resolvedId = UserActionGetId(SystemData.MacroSystem.STATIC_MACRO_ID, id, 0)
			if resolvedId and HotbarSystem.MacroReferenceSlots[resolvedId] then
				id = resolvedId
			end
		end
	end
	if not HotbarSystem.MacroReferenceSlots[id] then return end

	local resolvedIndex = MacroSystemGetMacroIndexById(id)
	for element, itemLoc in pairs(HotbarSystem.MacroReferenceSlots[id]) do
		if resolvedIndex == 0 then
			HotbarSystem.ClearActionIcon(element, itemLoc.hotbarId, itemLoc.itemIndex, itemLoc.subIndex, true)
			HotbarClearItem(itemLoc.hotbarId, itemLoc.itemIndex)
		else
			HotbarSystem.RegisterAction(element, itemLoc.hotbarId, itemLoc.itemIndex, itemLoc.subIndex)
		end
	end
end

----------------------------------------------------------------
-- Context Menu & Keybinding Management
----------------------------------------------------------------
function HotbarSystem.CreateUserActionContextMenuOptions(hotbarId, itemIndex, subIndex, slotWindow)
	local actionType = UserActionGetType(hotbarId, itemIndex, subIndex)
	local actionId   = UserActionGetId(hotbarId, itemIndex, subIndex)
	local param = { HotbarId = hotbarId, ItemIndex = itemIndex, SubIndex = subIndex, SlotWindow = slotWindow, ActionType = actionType }

	local cursorOnly = false
	local noSelf     = false
	local notarget   = false

	if actionType == SystemData.UserAction.TYPE_SPELL and SpellsInfo and SpellsInfo.SpellsData then
		for _, value in pairs(SpellsInfo.SpellsData) do
			if value.id == actionId then
				notarget   = value.notarget
				noSelf     = value.noSelf
				cursorOnly = value.cursorOnly
				break
			end
		end
	elseif actionType == SystemData.UserAction.TYPE_SKILL then
		if actionId ~= 9 then noSelf = true end
		if actionId == 46 or actionId == 32 or actionId == 56 or actionId == 38 or actionId == 21 or actionId == 47 then
			notarget = true
		end
		if actionId == 14 and Artemis and Artemis.FieldEffect and Artemis.FieldEffect.ClearDetectHiddenMarks and Artemis.W then
			local dhCnt = (Artemis.FieldEffect.GetDetectHiddenMarkCount and Artemis.FieldEffect.GetDetectHiddenMarkCount()) or 0
			local isEn = (Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
			local lbl = isEn
				and string.format("★ Clear DH Grid Marks (%d)", dhCnt)
				or string.format("★ 探知(DH) 格子をすべて消去 (%d)", dhCnt)
			ContextMenu.CreateLuaContextMenuItemWithString(Artemis.W(lbl), 0, "artemis_clear_dh_marks", param, false)
		end
	end

	if actionType == SystemData.UserAction.TYPE_USE_ITEM or actionType == SystemData.UserAction.TYPE_USE_OBJECTTYPE then
		if Interface and Interface.LoadBoolean and Interface.LoadBoolean("Hotbar" .. hotbarId .. "Button" .. itemIndex .. "EnableAlert", false) then
			ContextMenu.CreateLuaContextMenuItemWithString(Artemis.W("残量アラートを無効化"), 0, "toggleAlert", param, false)
		else
			ContextMenu.CreateLuaContextMenuItemWithString(Artemis.W("残量アラートを有効化 (20個未満で警告)"), 0, "toggleAlert", param, false)
		end
	end

	if not (Interface and Interface.LoadBoolean and Interface.LoadBoolean("Hotbar" .. hotbarId .. "_IsBlockbar", false)) then
		local isMacroSystem = (SystemData and SystemData.MacroSystem and hotbarId == SystemData.MacroSystem.STATIC_MACRO_ID)
		if (not isMacroSystem) and Artemis and Artemis.W then
			ContextMenu.CreateLuaContextMenuItemWithString(
				Artemis.W("アイコンを取り除く"),
				0,
				HotbarSystem.ContextReturnCodes.CLEAR_ITEM,
				param,
				false
			)
		else
			ContextMenu.CreateLuaContextMenuItem(HotbarSystem.TID_CLEAR_ITEM, 0, HotbarSystem.ContextReturnCodes.CLEAR_ITEM, param)
		end
	end

	if HotbarSystem.HasTargetTypeSupport(hotbarId, itemIndex, subIndex)
		and SystemData.Settings.GameOptions.legacyTargeting == false
		and not notarget then
		local targetType = HotbarSystem.GetEffectiveTargetType(hotbarId, itemIndex, subIndex)
		local pressed = { false, false, false, false }
		pressed[targetType + 1] = true
		local subMenu = {
			{ tid = HotbarSystem.TID_SELF,      flags = 0, returnCode = HotbarSystem.ContextReturnCodes.TARGET_SELF,      param = param, pressed = pressed[1 + SystemData.Hotbar.TargetType.TARGETTYPE_SELF] },
			{ tid = HotbarSystem.TID_CURSOR,    flags = 0, returnCode = HotbarSystem.ContextReturnCodes.TARGET_CURSOR,    param = param, pressed = pressed[1 + SystemData.Hotbar.TargetType.TARGETTYPE_CURSOR] },
			{ tid = HotbarSystem.TID_OBJECT_ID, flags = 0, returnCode = HotbarSystem.ContextReturnCodes.TARGET_OBJECT_ID, param = param, pressed = pressed[1 + SystemData.Hotbar.TargetType.TARGETTYPE_OBJECT_ID] },
			{ tid = HotbarSystem.TID_CURRENT,   flags = 0, returnCode = HotbarSystem.ContextReturnCodes.TARGET_CURRENT,   param = param, pressed = pressed[1 + SystemData.Hotbar.TargetType.TARGETTYPE_CURRENT] },
		}
		if cursorOnly then
			subMenu = {
				{ tid = HotbarSystem.TID_CURSOR, flags = 0, returnCode = HotbarSystem.ContextReturnCodes.TARGET_CURSOR, param = param, pressed = pressed[1 + SystemData.Hotbar.TargetType.TARGETTYPE_CURSOR] },
			}
		elseif noSelf then
			subMenu = {
				{ tid = HotbarSystem.TID_CURSOR,    flags = 0, returnCode = HotbarSystem.ContextReturnCodes.TARGET_CURSOR,    param = param, pressed = pressed[1 + SystemData.Hotbar.TargetType.TARGETTYPE_CURSOR] },
				{ tid = HotbarSystem.TID_OBJECT_ID, flags = 0, returnCode = HotbarSystem.ContextReturnCodes.TARGET_OBJECT_ID, param = param, pressed = pressed[1 + SystemData.Hotbar.TargetType.TARGETTYPE_OBJECT_ID] },
				{ tid = HotbarSystem.TID_CURRENT,   flags = 0, returnCode = HotbarSystem.ContextReturnCodes.TARGET_CURRENT,   param = param, pressed = pressed[1 + SystemData.Hotbar.TargetType.TARGETTYPE_CURRENT] },
			}
		end
		ContextMenu.CreateLuaContextMenuItem(HotbarSystem.TID_TARGET, 0, 0, param, false, subMenu)
	end

	local isSmartRunner = (Artemis and Artemis.SmartTarget and Artemis.SmartTarget.IsRunnerSlot and Artemis.SmartTarget.IsRunnerSlot(hotbarId, itemIndex, subIndex)) or false
	local isArcaneRunner = (Artemis and Artemis.ArcaneEquip and Artemis.ArcaneEquip.IsRunnerSlot and Artemis.ArcaneEquip.IsRunnerSlot(hotbarId, itemIndex, subIndex)) or false
	local isWwaRunner = (HotbarSystem.IsWwaRunnerSlot and HotbarSystem.IsWwaRunnerSlot(hotbarId, itemIndex, subIndex)) or false
	local isNinjaRunner = (HotbarSystem.IsNinjaRunnerSlot and HotbarSystem.IsNinjaRunnerSlot(hotbarId, itemIndex, subIndex)) or false
	local isBandageRunner = (HotbarSystem.IsBandageRunnerSlot and HotbarSystem.IsBandageRunnerSlot(hotbarId, itemIndex, subIndex)) or false
	local isManagedRunner = isSmartRunner or isArcaneRunner or isWwaRunner or isNinjaRunner or isBandageRunner
	local editParam = { HotbarId = hotbarId, ItemIndex = itemIndex, SubIndex = subIndex, SlotWindow = slotWindow, ActionType = actionType }
	if actionType == SystemData.UserAction.TYPE_MACRO_REFERENCE then
		local macroId = UserActionGetId(hotbarId, itemIndex, 0)
		local macroIndex = MacroSystemGetMacroIndexById(macroId)
		editParam.ActionType = SystemData.UserAction.TYPE_MACRO
		editParam.HotbarId   = SystemData.MacroSystem.STATIC_MACRO_ID
		editParam.ItemIndex  = macroIndex
		if not isManagedRunner then
			if Artemis and Artemis.MacroStudio and Artemis.W then
				ContextMenu.CreateLuaContextMenuItemWithString(
					Artemis.W("★ マクロスタジオで編集 (フロー・条件分岐)"),
					0,
					"artemis_open_macro_studio",
					editParam,
					false
				)
			end
			if not UserActionMacroGetRepeatEnabled(editParam.HotbarId, editParam.ItemIndex) then
				ContextMenu.CreateLuaContextMenuItem(HotbarSystem.TID_ENABLE_REPEAT, 0, HotbarSystem.ContextReturnCodes.ENABLE_REPEAT, editParam)
			else
				ContextMenu.CreateLuaContextMenuItem(HotbarSystem.TID_DISABLE_REPEAT, 0, HotbarSystem.ContextReturnCodes.DISABLE_REPEAT, editParam)
			end
		end
	end

	if not isManagedRunner and ActionsWindow and ActionsWindow.isAction and ActionsWindow.isAction(actionType) then
		local actionData = (ActionsWindow.ResolveActionData and ActionsWindow.ResolveActionData(actionType, actionId))
			or ((actionId and actionId >= 4000 and ActionsWindow.GetActionDataForID) and ActionsWindow.GetActionDataForID(actionId))
			or ActionsWindow.GetActionDataForType(editParam.ActionType)
		local isRetargetableCustom = (
			actionId == 5207
			or (actionId >= 5500 and actionId < 5700)
			or (actionId >= 5800 and actionId < 5900)
			or actionId == 5156
			or actionId == 5736
		)
		if actionData ~= nil and (isRetargetableCustom or (actionId < 5000 and actionData.editWindow ~= nil and not actionData.callback)) then
			ContextMenu.CreateLuaContextMenuItem(HotbarSystem.TID_EDIT_ITEM, 0, HotbarSystem.ContextReturnCodes.EDIT_ITEM, editParam)
		end
	end
end

function HotbarSystem.ContextMenuCallback(returnCode, param)
	local bHandled = true
	if returnCode == HotbarSystem.ContextReturnCodes.TARGET_SELF then
		HotbarSystem.SetEffectiveTargetType(param.HotbarId, param.ItemIndex, param.SubIndex, SystemData.Hotbar.TargetType.TARGETTYPE_SELF)
		HotbarSystem.UpdateTargetTypeIndicator(param.SlotWindow, param.HotbarId, param.ItemIndex, param.SubIndex)
	elseif returnCode == HotbarSystem.ContextReturnCodes.TARGET_CURRENT then
		HotbarSystem.SetEffectiveTargetType(param.HotbarId, param.ItemIndex, param.SubIndex, SystemData.Hotbar.TargetType.TARGETTYPE_CURRENT)
		HotbarSystem.UpdateTargetTypeIndicator(param.SlotWindow, param.HotbarId, param.ItemIndex, param.SubIndex)
	elseif returnCode == HotbarSystem.ContextReturnCodes.TARGET_CURSOR then
		HotbarSystem.SetEffectiveTargetType(param.HotbarId, param.ItemIndex, param.SubIndex, SystemData.Hotbar.TargetType.TARGETTYPE_CURSOR)
		HotbarSystem.UpdateTargetTypeIndicator(param.SlotWindow, param.HotbarId, param.ItemIndex, param.SubIndex)
	elseif returnCode == HotbarSystem.ContextReturnCodes.TARGET_OBJECT_ID then
		HotbarSystem.RequestTargetInfo(param.SlotWindow, param.HotbarId, param.ItemIndex, param.SubIndex)
	elseif returnCode == HotbarSystem.ContextReturnCodes.EDIT_ITEM then
		local actionId = UserActionGetId(param.HotbarId, param.ItemIndex, param.SubIndex)
		if Actions and actionId == 5207 then
			Actions.ActionEditRequest = { ActionId = actionId, HotbarId = param.HotbarId, ItemIndex = param.ItemIndex, SubIndex = param.SubIndex }
			Actions.TargetType()
		elseif Actions and actionId >= 5500 and actionId < 5600 then
			Actions.ActionEditRequest = { ActionId = actionId, HotbarId = param.HotbarId, ItemIndex = param.ItemIndex, SubIndex = param.SubIndex }
			Actions.TargetPetball()
		elseif Actions and ((actionId >= 5600 and actionId < 5700) or (actionId >= 5800 and actionId < 5900) or actionId == 5156 or actionId == 5736) then
			Actions.ActionEditRequest = { ActionId = actionId, HotbarId = param.HotbarId, ItemIndex = param.ItemIndex, SubIndex = param.SubIndex }
			Actions.TargetMount()
		elseif ActionEditWindow and ActionEditWindow.OpenEditWindow then
			ActionEditWindow.OpenEditWindow(param.ActionType, param.SlotWindow, param.HotbarId, param.ItemIndex, param.SubIndex)
		end
	elseif returnCode == "artemis_clear_dh_marks" then
		if Artemis and Artemis.FieldEffect and Artemis.FieldEffect.ClearDetectHiddenMarks then
			Artemis.FieldEffect.ClearDetectHiddenMarks(false)
		end
	elseif returnCode == "artemis_open_macro_studio" then
		if Artemis and Artemis.MacroStudio and Artemis.MacroStudio.OpenMacroByIndex then
			Artemis.MacroStudio.OpenMacroByIndex(param and param.ItemIndex)
		end
	elseif returnCode == HotbarSystem.ContextReturnCodes.ENABLE_REPEAT then
		UserActionMacroSetRepeatEnabled(param.HotbarId, param.ItemIndex, true)
		if Artemis and Artemis.MacroStudio and Artemis.MacroStudio.RefreshUI then
			Artemis.MacroStudio.RefreshUI()
		end
	elseif returnCode == HotbarSystem.ContextReturnCodes.DISABLE_REPEAT then
		UserActionMacroSetRepeatEnabled(param.HotbarId, param.ItemIndex, false)
		if Artemis and Artemis.MacroStudio and Artemis.MacroStudio.RefreshUI then
			Artemis.MacroStudio.RefreshUI()
		end
	elseif returnCode == "toggleAlert" then
		local key = "Hotbar" .. param.HotbarId .. "Button" .. param.ItemIndex .. "EnableAlert"
		local nextVal = not Interface.LoadBoolean(key, false)
		Interface.SaveBoolean(key, nextVal)
		if not nextVal then
			HotbarSystem.SetSlotAlert("Hotbar" .. param.HotbarId .. "Button" .. param.ItemIndex, false)
		else
			WindowData.UpdateInstanceId = UserActionGetId(param.HotbarId, param.ItemIndex, param.SubIndex)
			HotbarSystem.UpdateQuantity()
		end
	else
		bHandled = false
	end
	return bHandled
end

function HotbarSystem.RegisterSpellIcon(iconWindow, spellId)
	if iconWindow then
		local numId = tonumber(spellId) or spellId
		HotbarSystem.RegisteredSpellIcons[iconWindow] = numId
		if numId and HotbarSystem.HighlightedSpells[numId] then
			ApplySpellHighlightVisual(iconWindow, true)
		end
	end
end

function HotbarSystem.UnregisterSpellIcon(iconWindow)
	if iconWindow then
		HotbarSystem.RegisteredSpellIcons[iconWindow] = nil
	end
end

function HotbarSystem.HighlightSpellIcon()
	if not SystemData or not SystemData.HotbarSystem or not SystemData.HotbarSystem.HighlightSpellIconInput then return end
	local spellId = tonumber(SystemData.HotbarSystem.HighlightSpellIconInput.highlightSpellID)
	local highlightEnabled = tonumber(SystemData.HotbarSystem.HighlightSpellIconInput.highlightSpellEnabled) or 0
	if not spellId or highlightEnabled == 0 then return end
	HotbarSystem.HighlightedSpells[spellId] = true
	for iconWindow, id in pairs(HotbarSystem.RegisteredSpellIcons) do
		if iconWindow ~= nil and tonumber(id) == spellId then
			ApplySpellHighlightVisual(iconWindow, true)
		end
	end
	for iconWindow, id in pairs(HotbarSystem.MacroSpellSlots) do
		if iconWindow ~= nil and tonumber(id) == spellId then
			ApplySpellHighlightVisual(iconWindow, true)
		end
	end
end

function HotbarSystem.UnhighlightSpellIcon()
	if not SystemData or not SystemData.HotbarSystem or not SystemData.HotbarSystem.UnhighlightSpellIconInput then return end
	local spellId = tonumber(SystemData.HotbarSystem.UnhighlightSpellIconInput.highlightSpellID)
	local highlightEnabled = tonumber(SystemData.HotbarSystem.UnhighlightSpellIconInput.highlightSpellEnabled) or 0
	if not spellId or highlightEnabled ~= 0 then return end
	HotbarSystem.HighlightedSpells[spellId] = nil
	for iconWindow, id in pairs(HotbarSystem.RegisteredSpellIcons) do
		if iconWindow ~= nil and tonumber(id) == spellId then
			ApplySpellHighlightVisual(iconWindow, false)
		end
	end
	for iconWindow, id in pairs(HotbarSystem.MacroSpellSlots) do
		if iconWindow ~= nil and tonumber(id) == spellId then
			ApplySpellHighlightVisual(iconWindow, false)
		end
	end
end

function HotbarSystem.RequestTargetInfo(windowName, hotbarId, itemIndex, subIndex)
	HotbarSystem.CurRequestInfoItem = {
		windowName = windowName,
		hotbarId   = hotbarId,
		itemIndex  = itemIndex,
		subIndex   = subIndex,
	}
	RequestTargetInfo()
	if DoesWindowNameExist("RequestTargetIdInfo") then
		WindowClearAnchors("RequestTargetIdInfo")
		WindowAddAnchor("RequestTargetIdInfo", "topright", windowName, "bottomleft", 0, -6)
		WindowSetShowing("RequestTargetIdInfo", true)
		WindowRegisterEventHandler("RequestTargetIdInfo", SystemData.Events.TARGET_SEND_ID_CLIENT, "HotbarSystem.RequestTargetInfoReceived")
	end
end

function HotbarSystem.RequestTargetInfoReceived()
	local objectId = SystemData and SystemData.RequestInfo and SystemData.RequestInfo.ObjectId
	local req = HotbarSystem.CurRequestInfoItem
	if objectId and objectId ~= 0 and req ~= nil then
		if req.isBandageRunner and HotbarSystem.SetBandageRunnerTargetMode then
			HotbarSystem.SetBandageRunnerTargetMode(req.hotbarId, req.itemIndex, "stored", objectId)
			if WindowUtils and WindowUtils.ChatPrint then
				local WRaw = (Artemis and Artemis.W_Raw) or (Artemis and Artemis.W) or StringToWString
				local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
				local tName = HotbarSystem.ResolveBandageStoredTargetName and HotbarSystem.ResolveBandageStoredTargetName(objectId) or tostring(objectId)
				local msg = string.format(isEn and "[Bandage] Stored target registered: %s" or "[包帯] ターゲットを登録しました: %s", tName)
				WindowUtils.ChatPrint(WRaw(msg), SystemData.ChatLogFilters.SYSTEM)
			end
		else
			HotbarSystem.SetEffectiveTargetId(req.hotbarId, req.itemIndex, req.subIndex, objectId)
			HotbarSystem.SetEffectiveTargetType(req.hotbarId, req.itemIndex, req.subIndex, SystemData.Hotbar.TargetType.TARGETTYPE_OBJECT_ID)
			HotbarSystem.UpdateTargetTypeIndicator(req.windowName, req.hotbarId, req.itemIndex, req.subIndex)
		end
	end
	HotbarSystem.CurRequestInfoItem = nil
	if DoesWindowNameExist("RequestTargetIdInfo") then
		WindowSetShowing("RequestTargetIdInfo", false)
		WindowUnregisterEventHandler("RequestTargetIdInfo", SystemData.Events.TARGET_SEND_ID_CLIENT)
	end
end

function HotbarSystem.ReplaceKey(oldHotbarId, oldItemIndex, oldType, hotbarId, itemIndex, bindType, key, shortKey)
	HotbarSystem.UnbindKey(oldHotbarId, oldItemIndex, oldType)
	HotbarSystem.BindKey(hotbarId, itemIndex, bindType, key, shortKey)
	BroadcastEvent(SystemData.Events.KEYBINDINGS_UPDATED)
end

function HotbarSystem.BindKey(hotbarId, itemIndex, bindType, key, shortKey)
	if bindType == SystemData.BindType.BINDTYPE_SETTINGS then
		if SettingsWindow and SettingsWindow.Keybindings and SettingsWindow.Keybindings[itemIndex] then
			SettingsWindow.Keybindings[itemIndex].newValue = key
			SettingsWindow.UpdateKeyBindings()
		end
	elseif bindType == SystemData.BindType.BINDTYPE_HOTBAR then
		SystemData.Hotbar[hotbarId].Bindings[itemIndex] = key
		SystemData.Hotbar[hotbarId].BindingDisplayStrings[itemIndex] = shortKey
		HotbarUpdateBinding(hotbarId, itemIndex, key)
		local element = "Hotbar" .. hotbarId .. "Button" .. itemIndex
		HotbarSystem.UpdateBinding(element, shortKey, key)
	elseif bindType == SystemData.BindType.BINDTYPE_MACRO then
		UserActionMacroUpdateBinding(hotbarId, itemIndex, key)
		local macroLabel = (MacroWindow and MacroWindow.GetItemWindowName and MacroWindow.GetItemWindowName(itemIndex) .. "Binding") or ("MacroScrollWindowScrollChildItem" .. itemIndex .. "Binding")
		if DoesWindowNameExist(macroLabel) then
			if key ~= L"" then
				LabelSetText(macroLabel, key)
			else
				LabelSetText(macroLabel, GetStringFromTid(MacroWindow.TID_NO_KEYBINDING))
			end
		end
		if Artemis and Artemis.MacroStudio and Artemis.MacroStudio.RefreshUI then
			Artemis.MacroStudio.RefreshUI()
		end
	end
end

function HotbarSystem.UpdateBinding(element, key, key2)
	if not element or not DoesWindowNameExist(element .. "Hotkey") then return end

	if key ~= nil then
		local patt = WStringToString(key)
		patt = string.gsub(patt, "OEM_102", "<")
		patt = string.gsub(patt, "Delete", "Del")
		patt = string.gsub(patt, "Num Pad:", "NP")
		patt = string.gsub(patt, "Space", "Spc")
		patt = string.gsub(patt, "BackSpc", "Back")
		patt = string.gsub(patt, "Insert", "Ins")
		patt = string.gsub(patt, "Page Up", "PGUp")
		patt = string.gsub(patt, "Page Dn", "PGDn")
		if string.len(patt) > 4 then
			patt = string.sub(patt, 1, 4)
		end
		key = StringToWString(patt)
	else
		key = L""
	end

	local c = HotbarSystem.Plain
	local patt = key2 or L""
	local hasCtrl  = wstring.find(patt, L"Control") ~= nil
	local hasAlt   = wstring.find(patt, L"Alt") ~= nil
	local hasShift = wstring.find(patt, L"Shift") ~= nil

	if hasCtrl and hasAlt and hasShift then
		c = HotbarSystem.ControlAltShift
	elseif hasCtrl and hasShift then
		c = HotbarSystem.ControlShift
	elseif hasCtrl and hasAlt then
		c = HotbarSystem.ControlAlt
	elseif hasAlt and hasShift then
		c = HotbarSystem.AltShift
	elseif hasCtrl then
		c = HotbarSystem.Control
	elseif hasAlt then
		c = HotbarSystem.Alt
	elseif hasShift then
		c = HotbarSystem.Shift
	end

	LabelSetTextColor(element .. "Hotkey", c.r, c.g, c.b)
	LabelSetText(element .. "Hotkey", key)

	if DoesWindowNameExist(element .. "HotkeyBackground") then
		WindowSetShowing(element .. "HotkeyBackground", key ~= L"")
	end

	local fnd = string.find(element, "Button")
	if fnd then
		local hotbarId  = tonumber(string.sub(element, 7, fnd - 1))
		local itemIndex = tonumber(string.sub(element, fnd + 6))
		if hotbarId and itemIndex then
			HotbarSystem.BindingsBackup[hotbarId] = HotbarSystem.BindingsBackup[hotbarId] or {}
			HotbarSystem.BindingsBackup[hotbarId][itemIndex] = key2
		end
	end
end

function HotbarSystem.UnbindKey(hotbarId, itemIndex, bindType)
	if bindType == SystemData.BindType.BINDTYPE_SETTINGS then
		if SettingsWindow and SettingsWindow.Keybindings and SettingsWindow.Keybindings[itemIndex] then
			SettingsWindow.Keybindings[itemIndex].newValue = L""
			SettingsWindow.UpdateKeyBindings()
		end
	elseif bindType == SystemData.BindType.BINDTYPE_HOTBAR then
		if SystemData and SystemData.Hotbar and SystemData.Hotbar[hotbarId] then
			SystemData.Hotbar[hotbarId].Bindings[itemIndex] = L""
			SystemData.Hotbar[hotbarId].BindingDisplayStrings[itemIndex] = L""
		end
		HotbarUpdateBinding(hotbarId, itemIndex, L"")
		local element = "Hotbar" .. hotbarId .. "Button" .. itemIndex
		HotbarSystem.UpdateBinding(element, L"", L"")
	elseif bindType == SystemData.BindType.BINDTYPE_MACRO then
		UserActionMacroUpdateBinding(hotbarId, itemIndex, L"")
		local macroLabel = (MacroWindow and MacroWindow.GetItemWindowName and MacroWindow.GetItemWindowName(itemIndex) .. "Binding") or ("MacroScrollWindowScrollChildItem" .. itemIndex .. "Binding")
		if DoesWindowNameExist(macroLabel) and MacroWindow then
			LabelSetText(macroLabel, GetStringFromTid(MacroWindow.TID_NO_KEYBINDING))
		end
		if Artemis and Artemis.MacroStudio and Artemis.MacroStudio.RefreshUI then
			Artemis.MacroStudio.RefreshUI()
		end
	end
end

function HotbarSystem.GetKeyName(hotbarId, itemIndex, bindType)
	if bindType == SystemData.BindType.BINDTYPE_SETTINGS and SettingsWindow and SettingsWindow.Keybindings and SettingsWindow.Keybindings[itemIndex] then
		return GetStringFromTid(SettingsWindow.Keybindings[itemIndex].tid)
	elseif bindType == SystemData.BindType.BINDTYPE_HOTBAR then
		return GetStringFromTid(Hotbar.TID_HOTBAR) .. L" " .. hotbarId .. L"  " .. GetStringFromTid(Hotbar.TID_SLOT) .. L" " .. itemIndex
	elseif bindType == SystemData.BindType.BINDTYPE_MACRO and MacroWindow then
		return GetStringFromTid(MacroWindow.TID_MACROCOLON) .. L"  " .. UserActionMacroGetName(SystemData.MacroSystem.STATIC_MACRO_ID, itemIndex)
	end
	return L""
end

function HotbarSystem.SetActionOnHotbar(actionType, actionId, actionIcon, hotbarNum, buttonNum)
	HotbarCreateNewAction(actionType, actionId, actionIcon, hotbarNum, buttonNum)
	local element = "Hotbar" .. hotbarNum .. "Button" .. buttonNum
	HotbarSystem.RegisterAction(element, hotbarNum, buttonNum, 0)
	if ActionsWindow and ActionsWindow.isAction and ActionsWindow.isAction(actionType) then
		if actionId >= 5000 and ActionsWindow.ActionData and ActionsWindow.ActionData[actionId] then
			local speechText = ActionsWindow.ActionData[actionId].callback
			if speechText then
				UserActionSpeechSetText(hotbarNum, buttonNum, 0, speechText)
			end
		end
	end
end

-- [BUG-617] Regression Self-Test (4 Cases: 5767/5768 cursor vs current resolution + Step 1 roundtrip parsing)
function HotbarSystem.RunBug617SelfTest()
	local failures = {}
	local function check(cond, msg)
		if not cond then
			failures[#failures + 1] = msg
		end
	end

	local prevHooks = HotbarSystem._TestNinjaHooks
	local mockFukiyaId = 100001
	local mockBeltId   = 100002
	local mockTgtId    = 200001
	local mockDist     = 8

	HotbarSystem._TestNinjaHooks = {
		findWeapon = function(kind)
			if kind == "fukiya" then return mockFukiyaId end
			return mockBeltId
		end,
		getTarget = function()
			return mockTgtId, true, mockDist
		end,
	}

	-- Case 1: 5767 "cursor" returns loaded Fukiya + tgtId=0 even when current target is far (dist=8 > 5)
	mockDist = 8
	local u1, t1 = HotbarSystem.ResolveNinjaNativeUse(5767, 4, true, "cursor")
	check(u1 == mockFukiyaId and t1 == 0, "Case 1: 5767 cursor returns fukiya and tgtId=0 regardless of far target")

	-- Case 2: 5768 "cursor" returns loaded Belt + tgtId=0 even when current target is close (dist=1 < 3)
	mockDist = 1
	local u2, t2 = HotbarSystem.ResolveNinjaNativeUse(5768, 4, true, "cursor")
	check(u2 == mockBeltId and t2 == 0, "Case 2: 5768 cursor returns belt and tgtId=0 regardless of close target")

	-- Case 3: 5767/5768 "current" preserves existing auto-target + fallback behavior
	mockDist = 4
	local u3a, t3a = HotbarSystem.ResolveNinjaNativeUse(5767, 4, true, "current")
	check(u3a == mockFukiyaId and t3a == mockTgtId, "Case 3a: 5767 current at dist=4 fires fukiya at target")
	mockDist = 7
	local u3b, t3b = HotbarSystem.ResolveNinjaNativeUse(5767, 4, true, "current")
	check(u3b == mockBeltId and t3b == mockTgtId, "Case 3b: 5767 current at dist=7 falls back to belt at target")
	mockDist = 6
	local u3c, t3c = HotbarSystem.ResolveNinjaNativeUse(5768, 4, true, "current")
	check(u3c == mockBeltId and t3c == mockTgtId, "Case 3c: 5768 current at dist=6 fires belt at target")
	mockDist = 2
	local u3d, t3d = HotbarSystem.ResolveNinjaNativeUse(5768, 4, true, "current")
	check(u3d == mockFukiyaId and t3d == mockTgtId, "Case 3d: 5768 current at dist=2 falls back to fukiya at target")

	-- Case 4: Step 1 format <-> ParseNinjaRunnerStep1 roundtrip (5767/5768 cursor & current; 5766 always current)
	local s4a = HotbarSystem.FormatNinjaRunnerStep1(42, 5767, "cursor")
	local a4a, m4a = HotbarSystem.ParseNinjaRunnerStep1(s4a)
	check(a4a == 5767 and m4a == "cursor", "Case 4a: 5767 cursor Step 1 roundtrip")

	local s4b = HotbarSystem.FormatNinjaRunnerStep1(43, 5768, "cursor")
	local a4b, m4b = HotbarSystem.ParseNinjaRunnerStep1(s4b)
	check(a4b == 5768 and m4b == "cursor", "Case 4b: 5768 cursor Step 1 roundtrip")

	local s4c = HotbarSystem.FormatNinjaRunnerStep1(44, 5767, "current")
	local a4c, m4c = HotbarSystem.ParseNinjaRunnerStep1(s4c)
	check(a4c == 5767 and m4c == "current", "Case 4c: 5767 current Step 1 roundtrip")

	local s4d = HotbarSystem.FormatNinjaRunnerStep1(45, 5766, "cursor")
	local a4d, m4d = HotbarSystem.ParseNinjaRunnerStep1(s4d)
	check(a4d == 5766 and m4d == "current", "Case 4d: 5766 ignores cursor and stays current")

	HotbarSystem._TestNinjaHooks = prevHooks
	return (#failures == 0), failures
end
