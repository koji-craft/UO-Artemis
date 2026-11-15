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

HotbarSystem.TargetTypeTintColors = {
	[0] = { 130, 150, 175 }, -- TARGETTYPE_NONE (Crisp Artemis Steel-Blue)
	[1] = {  30, 160, 255 }, -- TARGETTYPE_SELF (Cyan-Blue)
	[2] = { 255,  55,  55 }, -- TARGETTYPE_CURRENT (Crimson)
	[3] = {  70, 220,  90 }, -- TARGETTYPE_CURSOR (Emerald)
	[4] = { 240, 195,  60 }, -- TARGETTYPE_OBJECT_ID (Gold)
}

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
HotbarSystem.PlayerStatsElements         = {}
HotbarSystem.Spells                      = {}
HotbarSystem.Skills                      = {}
HotbarSystem.Specials                    = {}
HotbarSystem.Virtues                     = {}
HotbarSystem.SpecialActions              = {}
HotbarSystem.TalismanTimers              = {}
HotbarSystem.SlotFilters                 = {}
HotbarSystem.BindingsBackup              = {}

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
HotbarSystem.SkillDelayTimeMax      = 0
HotbarSystem.SkillDelayTime         = 0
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

function HotbarSystem.ResetSlotBaseVisuals(element)
	if not element or not DoesWindowNameExist(element) then return end
	local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local slotBg = T.SlotBG or { r = 14, g = 18, b = 26, a = 0.94 }
	local spotCol = T.SlotSpotlight or { r = 187, g = 203, b = 227, a = 0.95 }
	local spotA = (T.SlotSpotlightAlpha ~= nil) and T.SlotSpotlightAlpha or 0.95
	local hkCol = T.InputBG or { r = 6, g = 10, b = 16 }

	local bgWin = element .. "SlotBg"
	local spotWin = element .. "SquareIconBG"
	local overWin = element .. "Overlay"
	local hkBgWin = element .. "HotkeyBackground"

	if DoesWindowNameExist(bgWin) then
		WindowSetShowing(bgWin, true)
		WindowSetTintColor(bgWin, slotBg.r or 14, slotBg.g or 18, slotBg.b or 26)
		WindowSetAlpha(bgWin, slotBg.a or 0.94)
		if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
			Artemis.Theme.ApplyStripe(bgWin, 0.75, slotBg.a or 0.94)
		end
	end
	if DoesWindowNameExist(spotWin) then
		DynamicImageSetTextureDimensions(spotWin, 42, 42)
		WindowSetDimensions(spotWin, 42, 42)
		DynamicImageSetTexture(spotWin, "slot_grad_bg", 0, 0)
		DynamicImageSetTextureScale(spotWin, 0.65625)
		WindowSetTintColor(spotWin, spotCol.r or 187, spotCol.g or 203, spotCol.b or 227)
		if spotA <= 0.01 then
			WindowSetShowing(spotWin, false)
		else
			WindowSetShowing(spotWin, true)
			WindowSetAlpha(spotWin, spotA)
		end
	end
	if DoesWindowNameExist(overWin) then
		WindowSetShowing(overWin, true)
		WindowSetAlpha(overWin, 0.98)
	end
	if DoesWindowNameExist(hkBgWin) then
		WindowSetTintColor(hkBgWin, hkCol.r or 6, hkCol.g or 10, hkCol.b or 16)
	end
end

function HotbarSystem.ApplyTheme()
	local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	if T.HotbarSlotBorder then
		HotbarSystem.TargetTypeTintColors[0] = {
			T.HotbarSlotBorder[1] or 130,
			T.HotbarSlotBorder[2] or 150,
			T.HotbarSlotBorder[3] or 175,
		}
	end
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
			local gripCol = customCol or T.WindowAccent or { r = 90, g = 145, b = 215 }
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
	WindowRegisterEventHandler("Root", WindowData.PlayerStatus.Event, "HotbarSystem.UpdatePlayerStat")
	WindowRegisterEventHandler("Root", WindowData.ObjectInfo.Event, "HotbarSystem.UpdateItemSlot")
	WindowRegisterEventHandler("Root", SystemData.Events.MACRO_CHANGED, "HotbarSystem.UpdateMacroReferenceSlot")
	WindowRegisterEventHandler("Root", SystemData.Events.HOTBAR_HIGHLIGHT_SPELL_ICON, "HotbarSystem.HighlightSpellIcon")
	WindowRegisterEventHandler("Root", SystemData.Events.HOTBAR_UNHIGHLIGHT_SPELL_ICON, "HotbarSystem.UnhighlightSpellIcon")
	WindowRegisterEventHandler("Root", WindowData.ObjectTypeQuantity.Event, "HotbarSystem.UpdateQuantity")
	WindowRegisterEventHandler("Root", SystemData.Events.UPDATE_ACTION_ITEM, "HotbarSystem.HandleUpdateActionItem")
	WindowRegisterEventHandler("Root", SystemData.Events.L_BUTTON_UP_PROCESSED, "Hotbar.OnResizeEndDrag")

	-- Pre-normalize legacy off-screen hotbar group positions (e.g. from Cepa 0.80 UI scale)
	HotbarSystem.NormalizeOffscreenHotbarGroupPositions()

	-- Spawn every C++ registered hotbar
	if SystemData and SystemData.Hotbar and SystemData.Hotbar.HotbarIds then
		for _, hotbarId in pairs(SystemData.Hotbar.HotbarIds) do
			if tonumber(hotbarId) then
				pcall(HotbarSystem.SpawnNewHotbar, tonumber(hotbarId))
			end
		end
	end

	-- Always guarantee the default Hotbar1 (1x12 horizontal at bottom-left) is registered and visible on login
	HotbarSystem.EnsureDefaultHotbar()
end

function HotbarSystem.IsHotbarRegistered(hotbarId)
	hotbarId = tonumber(hotbarId)
	if not hotbarId or not SystemData or not SystemData.Hotbar then
		return false
	end
	if SystemData.Hotbar[hotbarId] ~= nil then
		return true
	end
	if SystemData.Hotbar.HotbarIds then
		for _, id in pairs(SystemData.Hotbar.HotbarIds) do
			if tonumber(id) == hotbarId then
				return true
			end
		end
	end
	return false
end

function HotbarSystem.NormalizeOffscreenHotbarGroupPositions()
	local wp = SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.WindowPositions
	if not wp or not wp.Names or not wp.WindowPosY then return end

	local resX, resY = 1920, 1080
	if Hotbar and Hotbar.GetScreenBounds then
		resX, resY = Hotbar.GetScreenBounds()
	end
	if resY <= 200 then return end

	local barH = (Hotbar and Hotbar.BUTTON_SIZE) or 44
	local maxBottom = 0
	local hotbarIndices = {}

	for i, wName in pairs(wp.Names) do
		if type(wName) == "string" and string.find(wName, "^Hotbar%d+$") then
			local py = tonumber(wp.WindowPosY[i])
			if py and py > 0 and py < 3000 then
				table.insert(hotbarIndices, i)
				if (py + barH) > maxBottom then
					maxBottom = py + barH
				end
			end
		end
	end

	-- If a character's bottom hotbars overflow the 100%-scale screen height, shift the bottom cluster up together
	if maxBottom > resY and #hotbarIndices > 0 then
		local targetMaxBottom = resY - 16
		local shiftY = maxBottom - targetMaxBottom
		if shiftY > 0 then
			local clusterThresholdY = math.floor(resY * 0.50)
			for _, idx in ipairs(hotbarIndices) do
				local py = tonumber(wp.WindowPosY[idx]) or 0
				if py >= clusterThresholdY then
					local newY = math.max(60, math.floor(py - shiftY + 0.5))
					wp.WindowPosY[idx] = newY
					local wName = wp.Names[idx]
					if wName and Interface and Interface.SaveNumber then
						Interface.SaveNumber(wName .. "_ArtemisPosY", newY)
					end
				end
			end
		end
	end
end

function HotbarSystem.EnsureDefaultHotbar()
	local defaultId = HotbarSystem.STATIC_HOTBAR_ID or 1
	local barName = "Hotbar" .. tostring(defaultId)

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
	end
	if not DoesWindowNameExist(barName) then
		return
	end

	-- 3. Guarantee Hotbar1 is visible, expanded (not collapsed), and opaque on login
	WindowSetShowing(barName, true)
	if WindowUtils and WindowUtils.openWindows then
		WindowUtils.openWindows[barName] = true
	end

	local needReload = false
	if Interface and Interface.LoadBoolean and Interface.SaveBoolean then
		if Interface.LoadBoolean(barName .. "Closed", false) == true then
			Interface.SaveBoolean(barName .. "Closed", false)
			needReload = true
		end
		if Interface.LoadBoolean(barName .. "Fade", false) == true then
			Interface.SaveBoolean(barName .. "Fade", false)
			needReload = true
		end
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

	-- 5. Verify Hotbar1 is within current screen bounds (or at bottom-left default)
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
end

function HotbarSystem.Shutdown()
	pcall(UnregisterWindowData, WindowData.PlayerStatus.Type, 0)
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
	WindowSetShowing(windowName, true)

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
	for i = 1, 12 do
		local element = barName .. "Button" .. i
		HotbarSystem.UnbindKey(hotbarId, i, SystemData.BindType.BINDTYPE_HOTBAR)
		if Interface and Interface.DeleteSetting then
			Interface.DeleteSetting(element .. "Custom")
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
	HotbarUnregister(hotbarId)
	if DoesWindowNameExist(barName) then
		DestroyWindow(barName)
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
	if not contId or contId == 0 then return nil end
	if ContainerWindow and ContainerWindow.GetSubContainerItemCount then
		local cCnt = ContainerWindow.GetSubContainerItemCount(contId)
		if cCnt ~= nil then
			return cCnt
		end
	end
	if WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[contId] and WindowData.ContainerWindow[contId].numItems ~= nil then
		return tonumber(WindowData.ContainerWindow[contId].numItems)
	end
	return nil
end

HotbarSystem.SlotPreferredObjectId = HotbarSystem.SlotPreferredObjectId or {}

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
	if cached and cached > 0 then
		return cached
	end
	if Artemis and Artemis.DataStore and Artemis.DataStore.LoadNumber then
		local saved = tonumber(Artemis.DataStore.LoadNumber("Artemis_HBSlotObj_" .. tostring(element), 0)) or 0
		if saved > 0 then
			HotbarSystem.SlotPreferredObjectId[element] = saved
			return saved
		end
	end
	return 0
end

function HotbarSystem.FindBestMatchingObjectInBackpack(element, actId, objType, hueId, realId, realObj)
	objType = tonumber(objType) or 0
	hueId   = tonumber(hueId) or 0

	if (objType == 0 or hueId == 0) and actId and actId > 0 and UserActionUseObjectTypeGetObjectTypeHue then
		local oType, oHue = UserActionUseObjectTypeGetObjectTypeHue(actId)
		if objType == 0 and oType and oType > 0 then objType = oType end
		if hueId == 0 and oHue and oHue > 0 then hueId = oHue end
	end

	local candidates = {}
	local seen = {}
	local function addCandidate(oid)
		oid = tonumber(oid) or 0
		if oid > 0 and not seen[oid] then
			seen[oid] = true
			table.insert(candidates, oid)
		end
	end

	local prefId = HotbarSystem.GetSlotPreferredObjectId(element)
	if prefId > 0 and DoesPlayerHaveItem and DoesPlayerHaveItem(prefId) then
		addCandidate(prefId)
	end
	if realId and realId > 0 then
		addCandidate(realId)
	elseif actId and actId > 0 and UserActionGetNextObjectId then
		local nextId = UserActionGetNextObjectId(actId)
		if nextId and nextId > 0 then
			addCandidate(nextId)
		end
	end

	local bpId = HotbarSystem.GetPlayerBackpackId()
	if bpId and bpId > 0 and WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[bpId] then
		local cData = WindowData.ContainerWindow[bpId]
		local contents = cData.ContainedItems
		local numItems = tonumber(cData.numItems) or (contents and #contents) or 0
		if contents and numItems > 0 then
			for i = 1, numItems do
				local entry = contents[i]
				local oid = entry and tonumber(entry.objectId) or 0
				if oid > 0 and not seen[oid] then
					local inf = WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
					if inf then
						local iType = tonumber(inf.objectType) or 0
						local iHue  = tonumber(inf.hueId) or 0
						if objType > 0 and iType == objType and (hueId == 0 or iHue == hueId) then
							addCandidate(oid)
						end
					end
				end
			end
		end
	end

	local bestCharged     = nil
	local bestZeroCharged = nil
	local bestReady       = nil
	local firstMatch      = nil

	for _, oid in ipairs(candidates) do
		local needUnreg = false
		if WindowData and WindowData.ObjectInfo and not WindowData.ObjectInfo[oid] and RegisterWindowData then
			pcall(RegisterWindowData, WindowData.ObjectInfo.Type, oid)
			needUnreg = true
		end
		local cObj = (oid == realId and realObj) or (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]) or nil
		local cType = cObj and tonumber(cObj.objectType) or 0
		if objType == 0 or cType == 0 or cType == objType then
			local info = (ItemProperties and ItemProperties.GetHotbarItemDisplayInfo)
				and ItemProperties.GetHotbarItemDisplayInfo(oid, cObj)
				or nil

			local pack = { oid = oid, obj = cObj, info = info }
			if not firstMatch then
				firstMatch = pack
			end

			if oid == prefId and info and ((info.charges ~= nil and info.charges > 0) or info.isContainer or not info.ready) then
				if needUnreg and UnregisterWindowData then
					pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, oid)
				end
				return pack.oid, pack.obj, pack.info
			end

			if info then
				if (info.charges ~= nil and info.charges > 0) or (info.isContainer and info.containerCount ~= nil) then
					if not bestCharged then
						bestCharged = pack
					end
				elseif info.charges ~= nil then
					if not bestZeroCharged then
						bestZeroCharged = pack
					end
				elseif info.ready and not bestReady then
					bestReady = pack
				end
			end
		end
		if needUnreg and UnregisterWindowData then
			pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, oid)
		end
	end

	local chosen = bestCharged or bestZeroCharged or bestReady or firstMatch
	if chosen then
		return chosen.oid, chosen.obj, chosen.info
	end
	return realId or 0, realObj, nil
end

-- Unified Hotbar Slot Quantity / Charge Label Resolver:
--   Category 1 (Sub-Containers / Quivers)            -> Shows item/ammo count inside (including 0)
--   Category 2 (Items with Charges / Uses Remaining) -> Shows remaining charges/uses (e.g. 17 for Arcane Boots)
--   Category 3 (Distinct Equipment without charges)  -> Shows L"" (never shows count of same-type axes/armor in bag)
--   Category 4 (Stackables & Consumables)            -> Shows stack/total quantity when >= 2 (e.g. 10 for Scrolls)
function HotbarSystem.ResolveSlotQuantityLabel(element, actType, actId, rawQuantity, objType, hueId, realId, realObj)
	if actType == SystemData.UserAction.TYPE_USE_ITEM then
		local targetObj = realObj or (WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[actId]) or nil
		local q = tonumber(rawQuantity) or (targetObj and tonumber(targetObj.quantity)) or 1
		if q > 1 then
			return HotbarSystem.FormatQuantityText(q), false
		end
		local contCnt = HotbarSystem.GetContainerItemCount(actId)
		if contCnt ~= nil then
			return Knumber(contCnt), false
		end
		local info = (ItemProperties and ItemProperties.GetHotbarItemDisplayInfo)
			and ItemProperties.GetHotbarItemDisplayInfo(actId, targetObj)
			or nil
		if info then
			if info.isContainer and info.containerCount ~= nil then
				return Knumber(info.containerCount), false
			elseif info.charges ~= nil then
				return Knumber(info.charges), info.isEquipment
			end
		end
		return L"", (info and info.isEquipment) or false

	elseif actType == SystemData.UserAction.TYPE_USE_OBJECTTYPE then
		local _, bestObj, info = HotbarSystem.FindBestMatchingObjectInBackpack(element, actId, objType, hueId, realId, realObj)
		local stackQty = (bestObj and tonumber(bestObj.quantity)) or 1
		local totalQty = tonumber(rawQuantity) or 0

		-- 1. Stackable pile (e.g. 10 Scrolls, Bandages, Reagents, Arrows)
		if stackQty > 1 then
			return HotbarSystem.FormatQuantityText(totalQty > 0 and totalQty or stackQty), false
		end

		-- 2. Sub-Container or Quiver
		if info and info.isContainer and info.containerCount ~= nil then
			return Knumber(info.containerCount), false
		end

		-- 3. Item with Charges / Uses Remaining (e.g. Arcane Boots '17', Tools, Runebooks, Wands, Talismans)
		if info and info.charges ~= nil then
			return Knumber(info.charges), true
		end

		-- 4. Distinct Equipment without charges (e.g. 5 Battle Axes '大斧', Swords, Armor, Clothing) -> Never show count
		if info and info.isEquipment then
			return L"", true
		end

		-- 5. Known multi-instance Consumables (Potions, Enchanted Apples, Grapes of Wrath, Bolas, Smoke Bombs)
		if ItemProperties and ItemProperties.IsKnownConsumableOrStackable and ItemProperties.IsKnownConsumableOrStackable(bestObj, objType) then
			return HotbarSystem.FormatQuantityText(totalQty), false
		end

		-- 6. Properties loaded and confirmed non-equipment
		if info and info.ready and not info.isEquipment then
			return HotbarSystem.FormatQuantityText(totalQty), false
		end

		-- 7. While ItemProperties is still loading on non-consumables, suppress count so equipment never flashes '5'
		return L"", true
	end

	return L"", false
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

	HotbarSystem.ResetSlotBaseVisuals(element)

	local actType = UserActionGetType(hotbarId, itemIndex, subIndex)
	local actId   = UserActionGetId(hotbarId, itemIndex, subIndex)
	local iconId  = UserActionGetIconId(hotbarId, itemIndex, subIndex)
	local disabled = not UserActionIsTargetModeCompat(hotbarId, itemIndex, subIndex)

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
				local mIcon = tonumber(UserActionGetIconId(SystemData.MacroSystem.STATIC_MACRO_ID, macroIndex, 0)) or 0
				if Artemis and Artemis.MacroStudio and Artemis.MacroStudio.GetEffectiveMacroIconId then
					local effIcon = tonumber(Artemis.MacroStudio.GetEffectiveMacroIconId(macroIndex)) or 0
					if effIcon > 0 then mIcon = effIcon end
				end
				if mIcon > 0 and mIcon ~= iconId then
					iconId = mIcon
					pcall(UserActionSetIconId, hotbarId, itemIndex, subIndex, mIcon)
				end
				disabled = not UserActionIsTargetModeCompat(SystemData.MacroSystem.STATIC_MACRO_ID, macroIndex, 0)
			end
		end
	end

	HotbarSystem.UpdateActionButton(element, actType, actId, iconId, disabled)
	HotbarSystem.UpdateTargetTypeIndicator(element, hotbarId, itemIndex, subIndex)
end

function HotbarSystem.UpdateActionButton(element, actType, actId, iconId, disabled)
	if not element or not DoesWindowNameExist(element) then return end

	HotbarSystem.ResetSlotBaseVisuals(element)
	HotbarSystem.SetSlotFilter(element, "out_of_stock", false)

	local elementIcon   = element .. "SquareIcon"
	local elementHotkey = element .. "Hotkey"

	if DoesWindowNameExist(element .. "Alert") then
		WindowSetShowing(element .. "Alert", false)
	end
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
			-- TYPE_USE_OBJECTTYPE
			if HotbarSystem.RegisteredGenericObjectType[element] ~= actId or not WindowData.ObjectTypeQuantity[actId] then
				pcall(RegisterWindowData, WindowData.ObjectTypeQuantity.Type, actId)
				HotbarSystem.RegisteredGenericObjectType[element] = actId
			end
			item = WindowData.ObjectTypeQuantity[actId]
			if item then
				objType = tonumber(item.objectType) or 0
				hueId = tonumber(item.hueId) or 0
				if item.hue and ((tonumber(item.hue.r) or 0) > 0 or (tonumber(item.hue.g) or 0) > 0 or (tonumber(item.hue.b) or 0) > 0) then
					hueTbl = item.hue
				end
				quantity = tonumber(item.quantity) or 0
			end

			-- Also check actual instance in backpack via UserActionGetNextObjectId or preferred slot objectId for accurate hueId
			realId = (UserActionGetNextObjectId and UserActionGetNextObjectId(actId)) or 0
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

			if (objType == 0 or hueId == 0) and UserActionUseObjectTypeGetObjectTypeHue then
				local oType, oHue = UserActionUseObjectTypeGetObjectTypeHue(actId)
				if oType and oType > 0 then
					if objType == 0 then objType = oType end
					if hueId == 0 and oHue and oHue > 0 then hueId = oHue end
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
		if objType == 0 and iconId and iconId > 0 then
			objType = iconId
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

			local qtyLabel, isEquip = HotbarSystem.ResolveSlotQuantityLabel(
				element, actType, actId, quantity, objType, hueId, realId, realObj
			)
			LabelSetText(element .. "Quantity", qtyLabel or L"")
			if slotLoc then
				slotLoc.lastQtyText = qtyLabel or L""
			end

			if not isEquip and quantity > 0 and quantity < 20 and Interface and Interface.LoadBoolean and Interface.LoadBoolean(element .. "EnableAlert", false) then
				local alpha = math.min(1.0, math.max(0.2, 1.5 - (quantity / 20)))
				WindowSetShowing(element .. "Alert", true)
				WindowSetAlpha(element .. "Alert", alpha)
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
			HotbarSystem.ResetSlotBaseVisuals(element)
			HotbarSystem.RenderTileArtOnSlot(elementIcon, tonumber(macroCustomTile.objectType), tonumber(macroCustomTile.hueId) or 0, nil, nil)
			WindowSetTintColor(elementIcon, 255, 255, 255)
			WindowSetAlpha(elementIcon, 1.0)
			WindowSetShowing(elementIcon, true)
		else
			HotbarSystem.SetHotbarIcon(element, iconId)
		end
		HotbarSystem.RegisterSpellIcon(element, actId)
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

	-- Track Spell / Skill / SpecialActions for fast-tick updates
	if actType == SystemData.UserAction.TYPE_SPELL and actId then
		HotbarSystem.Spells[actId] = HotbarSystem.Spells[actId] or {}
		HotbarSystem.Spells[actId][element] = element
	elseif actType == SystemData.UserAction.TYPE_SKILL and actId then
		HotbarSystem.Skills[actId] = HotbarSystem.Skills[actId] or {}
		HotbarSystem.Skills[actId][element] = element
	end

	if ActionsWindow and ActionsWindow.isAction and ActionsWindow.isAction(actType) then
		actId = ActionsWindow.GetIdByType(actType) or actId
	end

	if (actId == 86 and actType == SystemData.UserAction.TYPE_BANDAGE_SELF)
		or (actId == 87 and actType == SystemData.UserAction.TYPE_BANDAGE_SELECTED_TARGET)
		or actId == 5117
		or actId == 5118
		or actId == 5704
		or actId == 5705
		or actId == 5750
		or actId == 5751
		or actId == 5752
		or (actId == 3 and actType == SystemData.UserAction.TYPE_TOGGLE_WAR_MODE)
		or (actId == 83 and actType == SystemData.UserAction.TYPE_TOGGLE_ALWAYS_RUN) then
		HotbarSystem.SpecialActions[actId] = HotbarSystem.SpecialActions[actId] or {}
		HotbarSystem.SpecialActions[actId][element] = element
		if actId == 3 and WindowData and WindowData.PlayerStatus and DoesWindowNameExist(element .. "Alert") then
			WindowSetShowing(element .. "Alert", WindowData.PlayerStatus.InWarMode == true)
		elseif actId == 83 and SystemData and SystemData.Settings and SystemData.Settings.GameOptions and DoesWindowNameExist(element .. "Alert") then
			WindowSetShowing(element .. "Alert", SystemData.Settings.GameOptions.alwaysRun == true)
		elseif actId == 5704 and Artemis and Artemis.AFK and Artemis.AFK.UpdateHotbarSlots then
			pcall(Artemis.AFK.UpdateHotbarSlots)
		elseif actId == 5750 and Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.SyncHotbarHighlights then
			pcall(Artemis.TreasureHuntNavi.SyncHotbarHighlights)
		elseif (actId == 5751 or actId == 5752) and Artemis and Artemis.OneOnReferee and Artemis.OneOnReferee.SyncHotbarHighlights then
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
	HotbarSystem.ResetSlotBaseVisuals(element)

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

	local tintColor = HotbarSystem.TargetTypeTintColors[0]
	if UserActionHasTargetType(hotbarId, itemIndex, subIndex)
		and SystemData.Settings.GameOptions.legacyTargeting == false
		and not notarget then
		local targetType = UserActionGetTargetType(hotbarId, itemIndex, subIndex)
		tintColor = HotbarSystem.TargetTypeTintColors[targetType] or tintColor
	end

	WindowSetTintColor(elementOverlay, tintColor[1], tintColor[2], tintColor[3])
end

function HotbarSystem.ClearActionIcon(element, hotbarId, itemIndex, subIndex, bUnregister)
	if not element or not DoesWindowNameExist(element) then return end
	local elementIcon = element .. "SquareIcon"

	HotbarSystem.ResetSlotBaseVisuals(element)
	HotbarSystem.ClearAllSlotFilters(element)

	local id = UserActionGetId(hotbarId, itemIndex, subIndex or 0)
	if id then
		if HotbarSystem.Spells[id] then HotbarSystem.Spells[id][element] = nil end
		if HotbarSystem.Skills[id] then HotbarSystem.Skills[id][element] = nil end
		if HotbarSystem.Specials[id] then HotbarSystem.Specials[id][element] = nil end
		if HotbarSystem.Virtues[id] then HotbarSystem.Virtues[id][element] = nil end
		if HotbarSystem.SpecialActions[id] then HotbarSystem.SpecialActions[id][element] = nil end
	end

	if DoesWindowNameExist(element .. "Cooldown") then
		DestroyWindow(element .. "Cooldown")
	end
	if DoesWindowNameExist(element .. "BandageTime") then
		LabelSetText(element .. "BandageTime", L"")
	end
	if DoesWindowNameExist(element .. "Hotkey") then
		WindowSetShowing(element .. "Hotkey", true)
	end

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
	if DoesWindowNameExist(element .. "Alert") then
		WindowSetShowing(element .. "Alert", false)
	end
	ButtonSetDisabledFlag(element, false)

	local tintColor = HotbarSystem.TargetTypeTintColors[0]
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
			if HotbarSystem.ObjectSlots[itemId] == nil then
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
	if not id or not HotbarSystem.ObjectSlots[id] then return end

	local now = (Interface and Interface.TimeSinceLogin) or 0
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

					local qtyLabel = HotbarSystem.ResolveSlotQuantityLabel(
						element, SystemData.UserAction.TYPE_USE_ITEM, id, q, objType, curHue, id, item
					)
					LabelSetText(element .. "Quantity", qtyLabel or L"")
					if itemLoc then
						itemLoc.lastHasItem = true
						if curHue > 0 then itemLoc.lastHueId = curHue end
						itemLoc.lastVisualType = (EquipmentData and EquipmentData.ResolveVisualTileArtId and EquipmentData.ResolveVisualTileArtId(objType, q)) or objType
						itemLoc.lastQtyText = qtyLabel or L""
					end
				end
			end
		end
	else
		for element, itemLoc in pairs(HotbarSystem.ObjectSlots[id]) do
			if DoesWindowNameExist(element) then
				if not (itemLoc and itemLoc.dropGraceUntil and now < itemLoc.dropGraceUntil) then
					WindowSetShowing(element .. "Disabled", false)
					WindowSetShowing(element .. "Alert", false)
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

function HotbarSystem.UpdateQuantity()
	local id = WindowData.UpdateInstanceId
	if not id or not HotbarSystem.ObjectSlots[id] then return end

	if not WindowData.ObjectTypeQuantity[id] and RegisterWindowData then
		pcall(RegisterWindowData, WindowData.ObjectTypeQuantity.Type, id)
	end
	local item = WindowData.ObjectTypeQuantity[id]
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
					effQty = 1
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

				local qtyLabel, isEquip = HotbarSystem.ResolveSlotQuantityLabel(
					element, SystemData.UserAction.TYPE_USE_OBJECTTYPE, id, effQty, drawType, drawHue, effRealId, realObj
				)

				if not isEquip and effQty < 20 and Interface and Interface.LoadBoolean and Interface.LoadBoolean(element .. "EnableAlert", false) then
					local alpha = math.min(1.0, math.max(0.2, 1.5 - (effQty / 20)))
					WindowSetShowing(element .. "Alert", true)
					WindowSetAlpha(element .. "Alert", alpha)
				else
					WindowSetShowing(element .. "Alert", false)
				end

				LabelSetText(element .. "Quantity", qtyLabel or L"")
				if itemLoc then
					itemLoc.lastHasItem = true
					if drawHue > 0 then itemLoc.lastHueId = drawHue end
					itemLoc.lastVisualType = (EquipmentData and EquipmentData.ResolveVisualTileArtId and EquipmentData.ResolveVisualTileArtId(drawType, effQty)) or drawType
					itemLoc.lastQtyText = qtyLabel or L""
				end
			else
				WindowSetShowing(element .. "Disabled", false)
				WindowSetShowing(element .. "Alert", false)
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
	[32] = "キャスト回復 (FCR)",
	[33] = "ファストキャスト (FC)",
	[34] = "マナコスト軽減 (LMC)",
	[44] = "奉納点 (Tithing Points)",
}

function HotbarSystem.SetCustomStatIcon(element, statId, fallbackIconId, isWarning)
	if not element or not DoesWindowNameExist(element) then return end
	local customTex = statId and HotbarSystem.StatCustomTextures[tonumber(statId)]
	if customTex and customTex ~= "" then
		HotbarSystem.ResetSlotBaseVisuals(element)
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

function HotbarSystem.UpdatePlayerStatLabel(element, id)
	if not element or not DoesWindowNameExist(element) then return end
	local numId = tonumber(id)
	if not numId then return end
	if (not WindowData or not WindowData.PlayerStatsDataCSV) and UOBuildTableFromCSV then
		pcall(UOBuildTableFromCSV, "Data/GameData/playerstats.csv", "PlayerStatsDataCSV")
	end
	local csvEntry = WindowData and WindowData.PlayerStatsDataCSV and WindowData.PlayerStatsDataCSV[numId]
	if not csvEntry or not WindowData.PlayerStatus then return end

	local ps = WindowData.PlayerStatus
	local statsName = WStringToString(csvEntry.name)

	-- Reset previous stat text before setting single-line bold readout over dark contrast band
	HotbarSystem.HidePlayerStatBadge(element)

	local isWarn = false
	if statsName == "StatCap" then
		local sum = (tonumber(ps.Strength) or 0) + (tonumber(ps.Dexterity) or 0) + (tonumber(ps.Intelligence) or 0)
		HotbarSystem.SetCustomStatIcon(element, numId, csvEntry.iconId, false)
		HotbarSystem.SetPlayerStatReadout(element, StringToWString(tostring(sum)), 248, 252, 255, 62, 92, 132)
		return
	end

	if csvEntry.hasDivider == true then
		local curValue = tonumber(ps[statsName]) or 0
		local maxValue = tonumber(ps["Max" .. statsName]) or 0
		if statsName == "Health" or statsName == "Stamina" or statsName == "Mana" then
			curValue = tonumber(ps["Current" .. statsName]) or 0
			if curValue <= HotbarSystem.WARNINGLEVEL or (maxValue > 0 and statsName == "Health" and curValue <= math.floor(maxValue * 0.25)) then
				isWarn = true
			end
		elseif statsName == "Weight" then
			if maxValue > 0 and curValue >= (maxValue - HotbarSystem.WARNINGLEVEL) then
				isWarn = true
			end
		end
		HotbarSystem.SetCustomStatIcon(element, numId, isWarn and csvEntry.warningIconId or csvEntry.iconId, isWarn)
		if isWarn then
			HotbarSystem.SetPlayerStatReadout(element, StringToWString(tostring(curValue)), 255, 96, 96, 215, 58, 58)
		else
			HotbarSystem.SetPlayerStatReadout(element, StringToWString(tostring(curValue)), 248, 252, 255, 62, 92, 132)
		end
	else
		HotbarSystem.SetCustomStatIcon(element, numId, csvEntry.iconId, false)
		local rawVal = tonumber(ps[statsName]) or 0
		local isPct = (numId == 21 or numId == 22 or numId == 23 or numId == 24 or numId == 28 or numId == 29 or numId == 30 or numId == 31 or numId == 34)
		if statsName == "Damage" then
			local minD = tonumber(ps.MinDamage or ps.Damage) or 0
			local maxD = tonumber(ps.MaxDamage) or 0
			HotbarSystem.SetPlayerStatReadout(element, StringToWString(tostring(minD) .. "-" .. tostring(maxD)), 255, 224, 115, 148, 118, 52)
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
	for element, id in pairs(HotbarSystem.PlayerStatsElements) do
		HotbarSystem.UpdatePlayerStatLabel(element, id)
	end
end

function HotbarSystem.UpdateQuantityForOneSlot(element)
	if element and DoesWindowNameExist(element .. "Quantity") then
		LabelSetText(element .. "Quantity", L"")
	end
end

function HotbarSystem.UpdateCooldownSlot(element, cooldownTimer, maxDuration, cooldownLabel)
	if not element or not DoesWindowNameExist(element) then return end
	local coolFilter = element .. "FilterCooldown"
	local timeLabel  = element .. "BandageTime"

	if not cooldownTimer or cooldownTimer <= 0 then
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
	else
		if DoesWindowNameExist(timeLabel) then
			if cooldownLabel ~= nil then
				LabelSetText(timeLabel, cooldownLabel)
			else
				LabelSetText(timeLabel, math.ceil(cooldownTimer) .. L"s")
			end
			LabelSetTextColor(timeLabel, HotbarSystem.CountdownTimer.r, HotbarSystem.CountdownTimer.g, HotbarSystem.CountdownTimer.b)
		end
		if DoesWindowNameExist(coolFilter) then
			local denom = (maxDuration and maxDuration > 0) and maxDuration or math.max(cooldownTimer, 10)
			local ratio = math.max(0.1, math.min(1.0, cooldownTimer / denom))
			local h = math.max(4, math.floor(40 * ratio + 0.5))
			WindowSetDimensions(coolFilter, 40, h)
			WindowSetShowing(coolFilter, true)
		end
	end
end

function HotbarSystem.HandleUpdateActionItem()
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

	if Hotbar and Hotbar.ResizingBar and Hotbar.UpdateLiveResize then
		pcall(Hotbar.UpdateLiveResize)
	end

	-- 1. Special Actions (WarMode, AlwaysRun, Bandages)
	for id, tbl in pairs(HotbarSystem.SpecialActions) do
		if type(tbl) == "table" then
			for element, curElement in pairs(tbl) do
				local fnd = element and string.find(element, "Button")
				if fnd then
					local hotbarId = tonumber(string.sub(element, 7, fnd - 1))
					if not Hotbar.IsShrunken(hotbarId) and DoesWindowNameExist(element) then
						if id == 3 and WindowData and WindowData.PlayerStatus then
							WindowSetShowing(curElement .. "Alert", WindowData.PlayerStatus.InWarMode == true)
						elseif id == 83 and SystemData and SystemData.Settings and SystemData.Settings.GameOptions then
							WindowSetShowing(curElement .. "Alert", SystemData.Settings.GameOptions.alwaysRun == true)
						elseif id == 86 or id == 87 then
							HotbarSystem.UpdateCooldownSlot(curElement, HotbarSystem.BandageDelayTime, 7)
						end
						ButtonSetDisabledFlag(curElement, false)
					end
				end
			end
		end
	end

	-- 2. Object Slots (Backpack counter, Potions, Apples, Grapes, Talismans)
	for id, tbl in pairs(HotbarSystem.ObjectSlots) do
		if type(tbl) == "table" then
			for curElement, itemLoc in pairs(tbl) do
				local fnd = curElement and string.find(curElement, "Button")
				if fnd then
					local hotbarId = tonumber(string.sub(curElement, 7, fnd - 1))
					if not Hotbar.IsShrunken(hotbarId) and DoesWindowNameExist(curElement) then
						local item = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[id]

						if id == 5011 or (itemLoc and itemLoc.iconId == 860011) then
							local bpId = HotbarSystem.GetPlayerBackpackId()
							local cnt = HotbarSystem.GetContainerItemCount(bpId)
							if DoesWindowNameExist(curElement .. "Quantity") then
								LabelSetText(curElement .. "Quantity", cnt ~= nil and Knumber(cnt) or L"")
							end
						elseif itemLoc and itemLoc.type == SystemData.UserAction.TYPE_USE_ITEM then
							local now = (Interface and Interface.TimeSinceLogin) or 0
							local hasItem = (DoesPlayerHaveItem and DoesPlayerHaveItem(id)) == true
							if not hasItem and itemLoc.dropGraceUntil and now < itemLoc.dropGraceUntil then
								hasItem = true
							end
							local curHue = (item and tonumber(item.hueId) and tonumber(item.hueId) > 0 and tonumber(item.hueId)) or itemLoc.lastHueId or 0
							local oType  = (item and tonumber(item.objectType) and tonumber(item.objectType) > 0 and tonumber(item.objectType)) or itemLoc.iconId or 0
							local curQty = (hasItem and item and tonumber(item.quantity)) or (hasItem and 1) or nil
							local vType  = (EquipmentData and EquipmentData.ResolveVisualTileArtId and EquipmentData.ResolveVisualTileArtId(oType, curQty)) or oType
							local stuckOutOfStock = hasItem and HotbarSystem.SlotFilters[curElement] and HotbarSystem.SlotFilters[curElement]["out_of_stock"] ~= nil
							if itemLoc.lastHasItem ~= hasItem or (hasItem and curHue > 0 and itemLoc.lastHueId ~= curHue) or itemLoc.lastVisualType ~= vType or stuckOutOfStock then
								itemLoc.lastHasItem = hasItem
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
							if DoesWindowNameExist(curElement .. "Quantity") then
								local qtyText = hasItem and HotbarSystem.ResolveSlotQuantityLabel(
									curElement, SystemData.UserAction.TYPE_USE_ITEM, id, item and item.quantity, oType, curHue, id, item
								) or L""
								if itemLoc.lastQtyText ~= qtyText then
									itemLoc.lastQtyText = qtyText
									LabelSetText(curElement .. "Quantity", qtyText or L"")
								end
							end
						elseif itemLoc and itemLoc.type == SystemData.UserAction.TYPE_USE_OBJECTTYPE then
							local now = (Interface and Interface.TimeSinceLogin) or 0
							if WindowData and WindowData.ObjectTypeQuantity and not WindowData.ObjectTypeQuantity[id] and RegisterWindowData then
								pcall(RegisterWindowData, WindowData.ObjectTypeQuantity.Type, id)
								HotbarSystem.RegisteredGenericObjectType[curElement] = id
							end
							local qItem = WindowData and WindowData.ObjectTypeQuantity and WindowData.ObjectTypeQuantity[id]
							local q = (qItem and tonumber(qItem.quantity)) or 0
							local actObjType, actHue = 0, 0
							if UserActionUseObjectTypeGetObjectTypeHue then
								actObjType, actHue = UserActionUseObjectTypeGetObjectTypeHue(id)
								actObjType = tonumber(actObjType) or 0
								actHue     = tonumber(actHue) or 0
							end
							local realId = (UserActionGetNextObjectId and UserActionGetNextObjectId(id)) or 0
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
							local hasItem = (q >= 1)
							if not hasItem and itemLoc.dropGraceUntil and now < itemLoc.dropGraceUntil then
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
							local curQty = hasItem and q or nil
							local vType  = (EquipmentData and EquipmentData.ResolveVisualTileArtId and EquipmentData.ResolveVisualTileArtId(oType, curQty)) or oType
							local stuckOutOfStock = hasItem and HotbarSystem.SlotFilters[curElement] and HotbarSystem.SlotFilters[curElement]["out_of_stock"] ~= nil
							if itemLoc.lastHasItem ~= hasItem or (hasItem and curHue > 0 and itemLoc.lastHueId ~= curHue) or itemLoc.lastVisualType ~= vType or stuckOutOfStock then
								itemLoc.lastHasItem = hasItem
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
							if DoesWindowNameExist(curElement .. "Quantity") then
								local qtyText = hasItem and HotbarSystem.ResolveSlotQuantityLabel(
									curElement, SystemData.UserAction.TYPE_USE_OBJECTTYPE, id, q, oType, curHue, realId, realObj
								) or L""
								if itemLoc.lastQtyText ~= qtyText then
									itemLoc.lastQtyText = qtyText
									LabelSetText(curElement .. "Quantity", qtyText or L"")
								end
							end
						end

						local objectType, hue = 0, 0
						if UserActionUseObjectTypeGetObjectTypeHue then
							objectType, hue = UserActionUseObjectTypeGetObjectTypeHue(id)
						end
						if item then
							objectType = tonumber(item.objectType) or objectType or 0
							hue = tonumber(item.hueId) or hue or 0
						end

						if objectType == 3617 or objectType == 3817 then
							HotbarSystem.UpdateCooldownSlot(curElement, HotbarSystem.BandageDelayTime, 7)
						elseif objectType == 3852 then
							HotbarSystem.UpdateCooldownSlot(curElement, HotbarSystem.HealPotDelayTime, 10)
						elseif objectType == 12248 and hue == 1160 then
							HotbarSystem.UpdateCooldownSlot(curElement, HotbarSystem.AppleDelayTime, 30)
						elseif objectType == 12247 and hue == 1154 then
							HotbarSystem.UpdateCooldownSlot(curElement, HotbarSystem.GrapeDelayTime, 120)
						end
					end
				end
			end
		end
	end

	-- 3. Skill Slots
	for id, tbl in pairs(HotbarSystem.Skills) do
		if type(tbl) == "table" then
			for element, _ in pairs(tbl) do
				local fnd = element and string.find(element, "Button")
				if fnd then
					local hotbarId = tonumber(string.sub(element, 7, fnd - 1))
					if not Hotbar.IsShrunken(hotbarId) and DoesWindowNameExist(element) then
						HotbarSystem.UpdateCooldownSlot(element, HotbarSystem.SkillDelayTime, HotbarSystem.SkillDelayTimeMax)
					end
				end
			end
		end
	end

	-- 4. Spell Slots (Cooldowns + Range / Mana / Casting Filters)
	for id, tbl in pairs(HotbarSystem.Spells) do
		if type(tbl) == "table" then
			for element, _ in pairs(tbl) do
				local fnd = element and string.find(element, "Button")
				if fnd then
					local hotbarId  = tonumber(string.sub(element, 7, fnd - 1))
					local itemIndex = tonumber(string.sub(element, fnd + 6))
					if not Hotbar.IsShrunken(hotbarId) and DoesWindowNameExist(element) then
						if id == 403 then
							HotbarSystem.UpdateCooldownSlot(element, HotbarSystem.EvasionCooldown, 16)
						elseif id == 604 then
							HotbarSystem.UpdateCooldownSlot(element, HotbarSystem.AttunementCooldown, 120)
						elseif id == 613 then
							HotbarSystem.UpdateCooldownSlot(element, HotbarSystem.EtherealVoyageCooldown, 300)
						elseif id == 36 then
							HotbarSystem.UpdateCooldownSlot(element, HotbarSystem.ReflectionCooldown, 30)
						end

						-- Multi-Filter checks: Range & Casting
						local outOfRange = false
						if SpellsInfo and SpellsInfo.SpellsData and WindowData and WindowData.CurrentTarget and WindowData.CurrentTarget.TargetId and WindowData.CurrentTarget.TargetId ~= 0 then
							local distance = -1
							for _, value in pairs(SpellsInfo.SpellsData) do
								if value.id == id then
									distance = value.distance
									break
								end
							end
							if distance and distance >= 0 then
								local targetType = UserActionGetTargetType(hotbarId, itemIndex, 0)
								if targetType == SystemData.Hotbar.TargetType.TARGETTYPE_CURRENT then
									local d = GetDistanceFromPlayer(WindowData.CurrentTarget.TargetId)
									outOfRange = (d and d > distance and not DoesPlayerHaveItem(WindowData.CurrentTarget.TargetId)) or false
								end
							end
						end
						HotbarSystem.SetSlotFilter(element, "out_of_range", outOfRange)
						HotbarSystem.SetSlotFilter(element, "casting", (Interface and Interface.CurrentSpell and Interface.CurrentSpell.casting) == true)
						ButtonSetDisabledFlag(element, false)
					end
				end
			end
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
	end

	if actionType == SystemData.UserAction.TYPE_USE_ITEM or actionType == SystemData.UserAction.TYPE_USE_OBJECTTYPE then
		if Interface and Interface.LoadBoolean and Interface.LoadBoolean("Hotbar" .. hotbarId .. "Button" .. itemIndex .. "EnableAlert", false) then
			ContextMenu.CreateLuaContextMenuItemWithString(GetStringFromTid(1155010), 0, "toggleAlert", param, false)
		else
			ContextMenu.CreateLuaContextMenuItemWithString(GetStringFromTid(1155009), 0, "toggleAlert", param, false)
		end
	end

	if not (Interface and Interface.LoadBoolean and Interface.LoadBoolean("Hotbar" .. hotbarId .. "_IsBlockbar", false)) then
		ContextMenu.CreateLuaContextMenuItem(HotbarSystem.TID_CLEAR_ITEM, 0, HotbarSystem.ContextReturnCodes.CLEAR_ITEM, param)
	end

	if UserActionHasTargetType(hotbarId, itemIndex, subIndex)
		and SystemData.Settings.GameOptions.legacyTargeting == false
		and not notarget then
		local targetType = UserActionGetTargetType(hotbarId, itemIndex, subIndex)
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
	local editParam = { HotbarId = hotbarId, ItemIndex = itemIndex, SubIndex = subIndex, SlotWindow = slotWindow, ActionType = actionType }
	if actionType == SystemData.UserAction.TYPE_MACRO_REFERENCE then
		local macroId = UserActionGetId(hotbarId, itemIndex, 0)
		local macroIndex = MacroSystemGetMacroIndexById(macroId)
		editParam.ActionType = SystemData.UserAction.TYPE_MACRO
		editParam.HotbarId   = SystemData.MacroSystem.STATIC_MACRO_ID
		editParam.ItemIndex  = macroIndex
		if not isSmartRunner then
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

	if not isSmartRunner and ActionsWindow and ActionsWindow.isAction and ActionsWindow.isAction(actionType) then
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
		UserActionSetTargetType(param.HotbarId, param.ItemIndex, param.SubIndex, SystemData.Hotbar.TargetType.TARGETTYPE_SELF)
		HotbarSystem.UpdateTargetTypeIndicator(param.SlotWindow, param.HotbarId, param.ItemIndex, param.SubIndex)
	elseif returnCode == HotbarSystem.ContextReturnCodes.TARGET_CURRENT then
		UserActionSetTargetType(param.HotbarId, param.ItemIndex, param.SubIndex, SystemData.Hotbar.TargetType.TARGETTYPE_CURRENT)
		HotbarSystem.UpdateTargetTypeIndicator(param.SlotWindow, param.HotbarId, param.ItemIndex, param.SubIndex)
	elseif returnCode == HotbarSystem.ContextReturnCodes.TARGET_CURSOR then
		UserActionSetTargetType(param.HotbarId, param.ItemIndex, param.SubIndex, SystemData.Hotbar.TargetType.TARGETTYPE_CURSOR)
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
			WindowSetShowing("Hotbar" .. param.HotbarId .. "Button" .. param.ItemIndex .. "Alert", false)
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
		HotbarSystem.RegisteredSpellIcons[iconWindow] = spellId
	end
end

function HotbarSystem.UnregisterSpellIcon(iconWindow)
	if iconWindow then
		HotbarSystem.RegisteredSpellIcons[iconWindow] = nil
	end
end

function HotbarSystem.HighlightSpellIcon()
	if not SystemData or not SystemData.HotbarSystem or not SystemData.HotbarSystem.HighlightSpellIconInput then return end
	local spellId = SystemData.HotbarSystem.HighlightSpellIconInput.highlightSpellID
	local highlightEnabled = SystemData.HotbarSystem.HighlightSpellIconInput.highlightSpellEnabled
	for iconWindow, id in pairs(HotbarSystem.RegisteredSpellIcons) do
		if iconWindow ~= nil and id == spellId and highlightEnabled ~= 0 then
			if DoesWindowNameExist(iconWindow .. "Alert") then
				WindowSetShowing(iconWindow .. "Alert", true)
			end
		end
	end
end

function HotbarSystem.UnhighlightSpellIcon()
	if not SystemData or not SystemData.HotbarSystem or not SystemData.HotbarSystem.UnhighlightSpellIconInput then return end
	local spellId = SystemData.HotbarSystem.UnhighlightSpellIconInput.highlightSpellID
	local highlightEnabled = SystemData.HotbarSystem.UnhighlightSpellIconInput.highlightSpellEnabled
	for iconWindow, id in pairs(HotbarSystem.RegisteredSpellIcons) do
		if iconWindow ~= nil and id == spellId and highlightEnabled == 0 then
			if DoesWindowNameExist(iconWindow .. "Alert") then
				WindowSetShowing(iconWindow .. "Alert", false)
			end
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
	if objectId and objectId ~= 0 and HotbarSystem.CurRequestInfoItem ~= nil then
		UserActionSetTargetId(HotbarSystem.CurRequestInfoItem.hotbarId, HotbarSystem.CurRequestInfoItem.itemIndex, HotbarSystem.CurRequestInfoItem.subIndex, objectId)
		UserActionSetTargetType(HotbarSystem.CurRequestInfoItem.hotbarId, HotbarSystem.CurRequestInfoItem.itemIndex, HotbarSystem.CurRequestInfoItem.subIndex, SystemData.Hotbar.TargetType.TARGETTYPE_OBJECT_ID)
		HotbarSystem.UpdateTargetTypeIndicator(HotbarSystem.CurRequestInfoItem.windowName, HotbarSystem.CurRequestInfoItem.hotbarId, HotbarSystem.CurRequestInfoItem.itemIndex, HotbarSystem.CurRequestInfoItem.subIndex)
	end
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
