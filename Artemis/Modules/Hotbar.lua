----------------------------------------------------------------
-- Artemis Clean Hotbar Window Controller (Rebuilt from Scratch)
-- File: Modules/Hotbar.lua
--
-- Features:
-- 1. 44x44px slot pitch (matching Artemis Paperdoll & SA Grid 1:1).
-- 2. Automatic normalization of 50px (Cepa/Default UI) saved sizes to 44px.
-- 3. Clean Horizontal & Vertical layout, Lock/Unlock, Shrink/Expand,
--    Group Dragging (Shift to detach single bar), and SnapUtils integration.
-- 4. Built-in Right-Click Context Menu with Artemis Scale & Slot Presets.
----------------------------------------------------------------

Hotbar = {}

----------------------------------------------------------------
-- Constants & State
----------------------------------------------------------------
Hotbar.NUM_BUTTONS   = 12
Hotbar.BUTTON_SIZE   = 44
Hotbar.HANDLE_OFFSET = 20

Hotbar.TID_BINDING_CONFLICT_TITLE    = 1079169
Hotbar.TID_BINDING_CONFLICT_BODY     = 1079170
Hotbar.TID_BINDING_CONFLICT_QUESTION = 1094839
Hotbar.TID_YES                       = 1049717
Hotbar.TID_NO                        = 1049718
Hotbar.TID_TARGET                    = 1079927
Hotbar.TID_BINDING                   = 1079928
Hotbar.TID_HOTBAR                    = 1079167
Hotbar.TID_SLOT                      = 1079168

Hotbar.RecordingSlot            = 0
Hotbar.RecordingHotbar          = 0
Hotbar.RecordingKey             = false
Hotbar.CurrentChangeColorWindow = ""
Hotbar.Handled                  = {}
Hotbar.InMovement               = {}

----------------------------------------------------------------
-- Core Slot Helpers
----------------------------------------------------------------
function Hotbar.SetHotbarItem(hotbarId, slot)
	local itemIndex = slot
	local element = "Hotbar" .. hotbarId .. "Button" .. slot
	if not DoesWindowNameExist(element) then return end

	HotbarSystem.ResetSlotBaseVisuals(element)

	if HotbarHasItem(hotbarId, itemIndex) then
		HotbarSystem.RegisterAction(element, hotbarId, itemIndex, 0)
	else
		HotbarSystem.ClearActionIcon(element, hotbarId, itemIndex, 0, false)
	end
end

function Hotbar.ClearHotbarItem(hotbarId, slot, bUnregister)
	local itemIndex = slot
	local element = "Hotbar" .. hotbarId .. "Button" .. slot
	if not DoesWindowNameExist(element) then return end

	HotbarSystem.ClearActionIcon(element, hotbarId, itemIndex, 0, bUnregister)
end

Hotbar._SlotInterceptors     = Hotbar._SlotInterceptors or {}
Hotbar._SlotInterceptorOrder = Hotbar._SlotInterceptorOrder or {}
Hotbar._PostUseHooks         = Hotbar._PostUseHooks or {}

function Hotbar.RegisterSlotInterceptor(id, fn)
	if type(id) ~= "string" or id == "" or type(fn) ~= "function" then return end
	if not Hotbar._SlotInterceptors[id] then
		table.insert(Hotbar._SlotInterceptorOrder, id)
	end
	Hotbar._SlotInterceptors[id] = fn
end

function Hotbar.UnregisterSlotInterceptor(id)
	if type(id) == "string" then
		Hotbar._SlotInterceptors[id] = nil
	end
end

function Hotbar.RegisterPostUseHook(id, fn)
	if type(id) == "string" and id ~= "" and type(fn) == "function" then
		Hotbar._PostUseHooks[id] = fn
	end
end

function Hotbar.UnregisterPostUseHook(id)
	if type(id) == "string" then
		Hotbar._PostUseHooks[id] = nil
	end
end

function Hotbar.UseSlot(hotbarId, slot)
	if HotbarHasItem(hotbarId, slot) then
		if HotbarSystem and HotbarSystem.NotifyVirtueSlotUsed then
			pcall(HotbarSystem.NotifyVirtueSlotUsed, hotbarId, slot, 0)
		end
		if Hotbar._SlotInterceptorOrder and not Hotbar._BypassInterceptors then
			for i = 1, #Hotbar._SlotInterceptorOrder do
				local key = Hotbar._SlotInterceptorOrder[i]
				local fn  = key and Hotbar._SlotInterceptors[key]
				if type(fn) == "function" then
					local okInt, handled = pcall(fn, hotbarId, slot)
					if okInt and handled == true then
						return
					end
				end
			end
		end
		-- R-01-71: C++ TYPE_TARGET_BY_OBJECT_ID (0x549420) does nothing when no target cursor is up.
		-- Invoke HandleSingleLeftClkTarget(tgtId) directly so clicking a Target-By-Object-ID slot
		-- both sets WindowData.CurrentTarget.TargetId when idle and answers target cursors when active.
		if UserActionGetType and SystemData and SystemData.UserAction then
			local actType = UserActionGetType(hotbarId, slot, 0)
			if actType == SystemData.UserAction.TYPE_SPELL then
				local spId  = UserActionGetId and tonumber((UserActionGetId(hotbarId, slot, 0))) or 0
				local logTT = UserActionGetTargetType and tonumber(UserActionGetTargetType(hotbarId, slot, 0)) or 0
				local logId = UserActionGetTargetId and tonumber(UserActionGetTargetId(hotbarId, slot, 0)) or 0
				-- [BUG-173 / BUG-176] Hybrid One-Shot Current-Target cursor cast (prevents mid-cast out-of-range misfires & guarantees cursor wait at 11+ tiles)
				local usedCursorFallback = false
				if Artemis and Artemis.AutoTarget then
					if Artemis.AutoTarget.PrepareOneShotCurrentCast then
						local okOs, osActive = pcall(Artemis.AutoTarget.PrepareOneShotCurrentCast, hotbarId, slot, spId, logTT, logId)
						if okOs and osActive == true then
							usedCursorFallback = true
						end
					end
					if not usedCursorFallback and Artemis.AutoTarget.SyncOutOfRangeFallback then
						local okFb, fbActive = pcall(Artemis.AutoTarget.SyncOutOfRangeFallback, hotbarId, slot, spId)
						if okFb and fbActive == true then
							usedCursorFallback = true
						end
					end
				end
				if Artemis and Artemis.AutoTarget and Artemis.AutoTarget.OnSpellCast then
					pcall(Artemis.AutoTarget.OnSpellCast, spId, logTT, logId)
				end
				local effTT = logTT
				if usedCursorFallback and SystemData and SystemData.Hotbar and SystemData.Hotbar.TargetType then
					effTT = SystemData.Hotbar.TargetType.TARGETTYPE_CURSOR or 2
				end
				if Artemis and Artemis.FieldEffect and Artemis.FieldEffect.OnPlayerSpellTargetMeta then
					pcall(Artemis.FieldEffect.OnPlayerSpellTargetMeta, spId, effTT, logId)
				end
			elseif actType == SystemData.UserAction.TYPE_TARGET_BY_OBJECT_ID then
				local tgtId = 0
				if HotbarSystem and HotbarSystem.GetEffectiveTargetId then
					tgtId = tonumber(HotbarSystem.GetEffectiveTargetId(hotbarId, slot, 0)) or 0
				end
				if tgtId <= 0 and UserActionGetTargetId then
					tgtId = tonumber(UserActionGetTargetId(hotbarId, slot, 0)) or 0
				end
				if tgtId > 0 and HandleSingleLeftClkTarget then
					HandleSingleLeftClkTarget(tgtId)
					return
				end
			elseif actType == SystemData.UserAction.TYPE_SPEECH_USER_COMMAND
				and UserActionGetId and UserActionSpeechGetText and UserActionSpeechSetText then
				-- R-01-95: Last-chance self-heal if a custom command slot (>= 5000) has empty text before HotbarExecuteItem
				local cmdId = tonumber((UserActionGetId(hotbarId, slot, 0))) or 0
				local isPicker = (cmdId == 5207
					or (cmdId >= 5500 and cmdId < 5600)
					or (cmdId >= 5600 and cmdId < 5700)
					or (cmdId >= 5800 and cmdId < 5900)
					or cmdId == 5156
					or cmdId == 5736)
				if cmdId >= 5000 and not isPicker then
					local okSp, rawSp = pcall(UserActionSpeechGetText, hotbarId, slot, 0)
					local spTxt = (okSp and rawSp) and ((Artemis and Artemis.S and Artemis.S(rawSp)) or WStringToString(rawSp)) or ""
					if string.gsub(spTxt, "^%s*(.-)%s*$", "%1") == "" and ActionsWindow then
						local aData = (ActionsWindow.GetActionDataForID and ActionsWindow.GetActionDataForID(cmdId))
							or (ActionsWindow.ActionData and ActionsWindow.ActionData[cmdId])
						if aData and aData.callback and aData.callback ~= L"" then
							pcall(UserActionSpeechSetText, hotbarId, slot, 0, aData.callback)
						end
					end
				end
			end
		end
		-- BUG-032: Intercept mouse clicks on built-in Bandage Self (86) / Target (87) when bandages are in First Aid Belt
		if HotbarSystem and HotbarSystem.FindBandageInBackpackOrBelt and UserActionGetType and SystemData and SystemData.UserAction then
			local bType = UserActionGetType(hotbarId, slot, 0)
			if bType == SystemData.UserAction.TYPE_BANDAGE_SELF or bType == SystemData.UserAction.TYPE_BANDAGE_SELECTED_TARGET then
				local bpB, beltB, waistId, waistLoaded = HotbarSystem.FindBandageInBackpackOrBelt()
				if bpB == 0 and (beltB > 0 or (waistId > 0 and not waistLoaded)) then
					if bType == SystemData.UserAction.TYPE_BANDAGE_SELF then
						HotbarSystem.UseBandageSelf()
					else
						HotbarSystem.UseBandageTarget()
					end
					return
				end
			end
		end
		if Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.TryInterceptHotbarDigSlot then
			local okThn, thnHandled = pcall(Artemis.TreasureHuntNavi.TryInterceptHotbarDigSlot, hotbarId, slot)
			if okThn and thnHandled then
				return
			end
		end
		if HotbarSystem and HotbarSystem.PrepareAndExecuteItemSlot then
			local handled = HotbarSystem.PrepareAndExecuteItemSlot(hotbarId, slot)
			if handled then
				return
			end
		elseif UserActionGetType and UserActionGetId and SystemData and SystemData.UserAction then
			local actType = UserActionGetType(hotbarId, slot, 0)
			if actType == SystemData.UserAction.TYPE_USE_ITEM then
				local actId = UserActionGetId(hotbarId, slot, 0)
				if actId and actId ~= 0 and Interface then
					Interface.LastItem = actId
				end
			end
		end
		if UserActionGetType and UserActionGetId and SystemData and SystemData.UserAction then
			local skType = UserActionGetType(hotbarId, slot, 0)
			if skType == SystemData.UserAction.TYPE_SKILL then
				local skId = tonumber((UserActionGetId(hotbarId, slot, 0))) or -1
				local tgtType = (HotbarSystem and HotbarSystem.GetEffectiveTargetType)
					and HotbarSystem.GetEffectiveTargetType(hotbarId, slot, 0)
					or (UserActionGetTargetType and UserActionGetTargetType(hotbarId, slot, 0))
				if skId >= 0 and HotbarSystem and HotbarSystem.OnSkillRequested then
					pcall(HotbarSystem.OnSkillRequested, skId, tgtType)
				end
				if skId == 14 and Artemis and Artemis.FieldEffect and Artemis.FieldEffect.OnSkillUsed then
					pcall(Artemis.FieldEffect.OnSkillUsed, skId, tgtType)
				end
			elseif skType == SystemData.UserAction.TYPE_MACRO_REFERENCE and MacroSystemGetMacroIndexById and UserActionMacroGetNumActions then
				local mId = tonumber((UserActionGetId(hotbarId, slot, 0))) or 0
				local mIdx = (mId > 0) and MacroSystemGetMacroIndexById(mId) or nil
				local staticId = SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID
				if mIdx and staticId then
					local nAct = tonumber(UserActionMacroGetNumActions(staticId, mIdx)) or 0
					local notifiedCd = false
					local notifiedDh = false
					for sub = 1, nAct do
						if UserActionGetType(staticId, mIdx, sub) == SystemData.UserAction.TYPE_SKILL then
							local subSkillId = tonumber((UserActionGetId(staticId, mIdx, sub))) or -1
							local tgtType = UserActionGetTargetType and UserActionGetTargetType(staticId, mIdx, sub)
							if not notifiedCd and subSkillId >= 0 and HotbarSystem and HotbarSystem.OnSkillRequested then
								pcall(HotbarSystem.OnSkillRequested, subSkillId, tgtType)
								notifiedCd = true
							end
							if not notifiedDh and subSkillId == 14 and Artemis and Artemis.FieldEffect and Artemis.FieldEffect.OnSkillUsed then
								pcall(Artemis.FieldEffect.OnSkillUsed, 14, tgtType)
								notifiedDh = true
							end
							if notifiedCd and notifiedDh then break end
						end
					end
				end
			end
		end
		HotbarExecuteItem(hotbarId, slot)
		if Hotbar._PostUseHooks and not Hotbar._BypassInterceptors then
			for _, fn in pairs(Hotbar._PostUseHooks) do
				if type(fn) == "function" then
					pcall(fn, hotbarId, slot)
				end
			end
		end
	end
end

----------------------------------------------------------------
-- Dimension Normalization & Position Persistence Helpers
----------------------------------------------------------------
Hotbar.LastKnownPos   = Hotbar.LastKnownPos or {}
Hotbar.IsInitializing = Hotbar.IsInitializing or {}

function Hotbar.GetScreenBounds()
	local scale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local screenX = (SystemData and SystemData.screenResolution and SystemData.screenResolution.x) or 0
	local screenY = (SystemData and SystemData.screenResolution and SystemData.screenResolution.y) or 0
	local resX = (screenX > 100) and math.floor(screenX / scale) or 1920
	local resY = (screenY > 100) and math.floor(screenY / scale) or 1080
	return resX, resY, scale
end

function Hotbar.GetDefaultHotbarPosition(hotbarId, barW, barH)
	local resX, resY = Hotbar.GetScreenBounds()
	barW = tonumber(barW) or ((Hotbar.NUM_BUTTONS * Hotbar.BUTTON_SIZE) + Hotbar.HANDLE_OFFSET)
	barH = tonumber(barH) or Hotbar.BUTTON_SIZE
	if tonumber(hotbarId) == (HotbarSystem and HotbarSystem.STATIC_HOTBAR_ID or 1) then
		-- Default Hotbar1: Bottom-center of screen (x=396 on 1280x720, right between ChatWindow and Backpack)
		local defX = math.max(396, math.floor((resX - barW) * 0.5))
		local defY = math.max(60, resY - barH - 8)
		return defX, defY
	else
		local step = ((tonumber(hotbarId) or 2) - 2) % 10
		return 80 + (step * 16), 120 + (step * 50)
	end
end

function Hotbar.GetSavedWindowPositionEntry(windowName)
	local wp = SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.WindowPositions
	if wp and wp.Names then
		for i, name in pairs(wp.Names) do
			if name == windowName then
				local px = wp.WindowPosX and tonumber(wp.WindowPosX[i]) or nil
				local py = wp.WindowPosY and tonumber(wp.WindowPosY[i]) or nil
				local pw = wp.WindowWidth and tonumber(wp.WindowWidth[i]) or nil
				local ph = wp.WindowHeight and tonumber(wp.WindowHeight[i]) or nil
				return i, px, py, pw, ph
			end
		end
	end
	return nil, nil, nil, nil, nil
end

Hotbar._MigratedLegacyPosThisBoot = Hotbar._MigratedLegacyPosThisBoot or {}
Hotbar._ShrunkenById = Hotbar._ShrunkenById or {}
Hotbar._DestroyingBar = Hotbar._DestroyingBar or {}

function Hotbar.SaveHotbarPosition(windowName, closing, explicitX, explicitY, fromInitMigration)
	if not windowName or type(windowName) ~= "string" then return end
	if Hotbar._DestroyingBar and Hotbar._DestroyingBar[windowName] then return end
	if not fromInitMigration and Hotbar._MigratedLegacyPosThisBoot then
		Hotbar._MigratedLegacyPosThisBoot[windowName] = false
	end
	if WindowUtils and WindowUtils.openWindows then
		if closing == true then
			WindowUtils.openWindows[windowName] = nil
		else
			WindowUtils.openWindows[windowName] = true
		end
	end
	if Artemis and Artemis.UILock and not Artemis._AllowPositionSaveDuringLock then
		return
	end

	local x, y = explicitX, explicitY
	if (x == nil or y == nil) and DoesWindowNameExist(windowName) then
		local barScale = tonumber(WindowGetScale(windowName)) or 1.0
		if barScale <= 0 then barScale = 1.0 end
		local sx, sy = WindowGetScreenPosition(windowName)
		local ox, oy = WindowGetOffsetFromParent(windowName)
		sx = tonumber(sx)
		sy = tonumber(sy)
		ox = tonumber(ox)
		oy = tonumber(oy)
		if sx ~= nil and sy ~= nil and (sx ~= 0 or sy ~= 0) then
			x = math.floor((sx / barScale) + 0.5)
			y = math.floor((sy / barScale) + 0.5)
		elseif ox ~= nil and oy ~= nil and (ox ~= 0 or oy ~= 0) then
			x = math.floor(ox + 0.5)
			y = math.floor(oy + 0.5)
		elseif Hotbar.LastKnownPos[windowName] then
			x = Hotbar.LastKnownPos[windowName].x
			y = Hotbar.LastKnownPos[windowName].y
		else
			x = ox or 0
			y = oy or 0
		end
	end
	if x == nil or y == nil then return end

	x = math.floor(tonumber(x) + 0.5)
	y = math.floor(tonumber(y) + 0.5)
	Hotbar.LastKnownPos[windowName] = { x = x, y = y }

	if Interface and Interface.SaveNumber then
		Interface.SaveNumber(windowName .. "_ArtemisPosX", x)
		Interface.SaveNumber(windowName .. "_ArtemisPosY", y)
	end

	local wp = SystemData and SystemData.Settings and SystemData.Settings.Interface and SystemData.Settings.Interface.WindowPositions
	if wp and wp.Names and wp.WindowPosX and wp.WindowPosY then
		local index = Hotbar.GetSavedWindowPositionEntry(windowName)
		if index == nil then
			index = table.getn(wp.Names) + 1
			wp.Names[index] = windowName
		end
		wp.WindowPosX[index] = x
		wp.WindowPosY[index] = y
		if wp.WindowWidth and wp.WindowHeight then
			wp.WindowWidth[index]  = 0
			wp.WindowHeight[index] = 0
		end
	end
end

function Hotbar.SaveAllHotbarPositions()
	local isPreInit = not (Artemis and Artemis.LayoutTemplates and Artemis.LayoutTemplates._InitialProfileCheckedThisBoot == true)
	if SystemData and SystemData.Hotbar and SystemData.Hotbar.HotbarIds then
		for _, id in pairs(SystemData.Hotbar.HotbarIds) do
			local hid = tonumber(id)
			if hid then
				local barName = "Hotbar" .. tostring(hid)
				if DoesWindowNameExist(barName) then
					Hotbar.SaveHotbarPosition(barName, false, nil, nil, isPreInit)
				end
			end
		end
	end
	for i = 1, 20 do
		local barName = "Hotbar" .. tostring(i)
		if DoesWindowNameExist(barName) then
			Hotbar.SaveHotbarPosition(barName, false, nil, nil, isPreInit)
		end
	end
end

function Hotbar.NormalizeDimensions(hotbarId, rawW, rawH)
	local hotbar = "Hotbar" .. hotbarId
	local locked = (SystemData and SystemData.Hotbar and SystemData.Hotbar[hotbarId] and SystemData.Hotbar[hotbarId].Locked) == true
	local lockWithHandle = Interface and Interface.LoadBoolean and Interface.LoadBoolean(hotbar .. "LockWithHandle", false)
	local hasHandle = (not locked) or lockWithHandle
	local hOff = hasHandle and Hotbar.HANDLE_OFFSET or 0

	rawW = tonumber(rawW) or ((Hotbar.NUM_BUTTONS * Hotbar.BUTTON_SIZE) + hOff)
	rawH = tonumber(rawH) or Hotbar.BUTTON_SIZE

	-- Detect if rawW / rawH was saved under Cepa's 50px button size
	local unit = Hotbar.BUTTON_SIZE
	if rawH == 50 or rawW == 50 then
		unit = 50
	else
		local longSide = math.max(rawW, rawH)
		local rem50 = (longSide - hOff) % 50
		local rem44 = (longSide - hOff) % 44
		if rem50 == 0 and rem44 ~= 0 then
			unit = 50
		end
	end

	if rawW >= rawH then
		local slots = math.max(1, math.min(Hotbar.NUM_BUTTONS, math.floor(((rawW - hOff) / unit) + 0.5)))
		return (slots * Hotbar.BUTTON_SIZE) + hOff, Hotbar.BUTTON_SIZE, slots, false
	else
		local slots = math.max(1, math.min(Hotbar.NUM_BUTTONS, math.floor(((rawH - hOff) / unit) + 0.5)))
		return Hotbar.BUTTON_SIZE, (slots * Hotbar.BUTTON_SIZE) + hOff, slots, true
	end
end

function Hotbar.ResolveSavedDimensions(hotbarId)
	local hotbar = "Hotbar" .. tostring(hotbarId)
	local locked = (SystemData and SystemData.Hotbar and SystemData.Hotbar[hotbarId] and SystemData.Hotbar[hotbarId].Locked) == true
	local lockWithHandle = Interface and Interface.LoadBoolean and Interface.LoadBoolean(hotbar .. "LockWithHandle", false)
	local hasHandle = (not locked) or lockWithHandle
	local hOff = hasHandle and Hotbar.HANDLE_OFFSET or 0
	local defW = (Hotbar.NUM_BUTTONS * Hotbar.BUTTON_SIZE) + hOff
	local defH = Hotbar.BUTTON_SIZE

	local savedW = Interface and Interface.LoadNumber and Interface.LoadNumber(hotbar .. "SizeW", nil)
	local savedH = Interface and Interface.LoadNumber and Interface.LoadNumber(hotbar .. "SizeH", nil)
	if savedW and savedH and tonumber(savedW) and tonumber(savedH) then
		local sw = tonumber(savedW)
		local sh = tonumber(savedH)
		local isBlockbar = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(hotbar .. "_IsBlockbar", false)) == true
		-- Ignore collapsed handle-only dimensions (20x44 / 44x20) so Hotbar1 never shrinks to 1 slot by accident
		if isBlockbar or math.max(sw, sh) >= Hotbar.BUTTON_SIZE then
			if not (sw == Hotbar.HANDLE_OFFSET or sh == Hotbar.HANDLE_OFFSET) then
				return Hotbar.NormalizeDimensions(hotbarId, sw, sh)
			end
		end
	end

	-- Fallback to WindowPositions width/height if saved from Default/Cepa UI
	local _, _, _, wpW, wpH = Hotbar.GetSavedWindowPositionEntry(hotbar)
	if wpW and wpH and wpW >= Hotbar.BUTTON_SIZE and wpH >= Hotbar.BUTTON_SIZE then
		return Hotbar.NormalizeDimensions(hotbarId, wpW, wpH)
	end

	-- Default: Horizontal 12 slots (1x12)
	return defW, defH, Hotbar.NUM_BUTTONS, false
end

function Hotbar.ClampCoordinatesToScreen(x, y, barW, barH, barScale)
	local resX, resY = Hotbar.GetScreenBounds()
	barScale = tonumber(barScale) or 1.0
	if barScale <= 0 then barScale = 1.0 end
	local effW = math.floor((tonumber(barW) or 548) * barScale + 0.5)
	local effH = math.floor((tonumber(barH) or 44) * barScale + 0.5)

	x = tonumber(x) or math.floor(40 / barScale + 0.5)
	y = tonumber(y) or math.floor(math.max(60, resY - effH - 36) / barScale + 0.5)

	local screenX = x * barScale
	local screenY = y * barScale

	if screenX < 0 then
		x = 0
	elseif resX > effW and (screenX + effW > resX) then
		x = math.max(0, (resX - effW) / barScale)
	end

	if screenY < 0 then
		y = 0
	elseif resY > effH and (screenY + effH > resY) then
		y = math.max(0, (resY - effH) / barScale)
	end

	return math.floor(x + 0.5), math.floor(y + 0.5)
end

function Hotbar.ResolveAndApplyPosition(hotbarId, normW, normH, isInit)
	local hotbar = "Hotbar" .. tostring(hotbarId)
	if not DoesWindowNameExist(hotbar) then return end

	local barScale = WindowGetScale(hotbar) or 1.0
	if barScale <= 0 then barScale = 1.0 end
	local x, y = nil, nil
	local migratedThisInit = false

	if isInit then
		local _, wpX, wpY = Hotbar.GetSavedWindowPositionEntry(hotbar)
		local uvX = Interface and Interface.LoadNumber and Interface.LoadNumber(hotbar .. "_ArtemisPosX", nil)
		local uvY = Interface and Interface.LoadNumber and Interface.LoadNumber(hotbar .. "_ArtemisPosY", nil)
		if uvX ~= nil and uvY ~= nil and not (uvX == 0 and uvY == 0 and tonumber(hotbarId) == 1) then
			x, y = uvX, uvY
		elseif wpX ~= nil and wpY ~= nil and not (wpX == 0 and wpY == 0) then
			-- BUG-327: Mark legacy WindowPositions migration so first Artemis login on an existing non-Artemis character is not treated as an existing Artemis layout
			migratedThisInit = true
			Hotbar._MigratedLegacyPosThisBoot = Hotbar._MigratedLegacyPosThisBoot or {}
			Hotbar._MigratedLegacyPosThisBoot[hotbar] = true
			x, y = wpX, wpY
		else
			-- BUG-291 / BUG-327: Mark synthesized Hotbar fallback position so EnsureDefaultHotbar / EnsureInitialCharacterProfile do not treat it as an existing profile
			migratedThisInit = true
			Hotbar._MigratedLegacyPosThisBoot = Hotbar._MigratedLegacyPosThisBoot or {}
			Hotbar._MigratedLegacyPosThisBoot[hotbar] = true
			if tonumber(hotbarId) == 1 then
				Hotbar._SynthesizedDefaultPosHotbar1ThisBoot = true
				if HotbarSystem then
					HotbarSystem._CreatedFreshDefaultHotbar = true
				end
			end
			local defSX, defSY = Hotbar.GetDefaultHotbarPosition(hotbarId, normW, normH)
			x = math.floor(defSX / barScale + 0.5)
			y = math.floor(defSY / barScale + 0.5)
		end
	else
		local sx, sy = WindowGetScreenPosition(hotbar)
		local ox, oy = WindowGetOffsetFromParent(hotbar)
		sx = tonumber(sx)
		sy = tonumber(sy)
		ox = tonumber(ox)
		oy = tonumber(oy)
		if ox ~= nil and oy ~= nil and (ox ~= 0 or oy ~= 0) then
			x, y = ox, oy
		elseif sx ~= nil and sy ~= nil and (sx ~= 0 or sy ~= 0) then
			x, y = math.floor((sx / barScale) + 0.5), math.floor((sy / barScale) + 0.5)
		elseif Hotbar.LastKnownPos[hotbar] then
			x, y = Hotbar.LastKnownPos[hotbar].x, Hotbar.LastKnownPos[hotbar].y
		else
			local uvX = Interface and Interface.LoadNumber and Interface.LoadNumber(hotbar .. "_ArtemisPosX", nil)
			local uvY = Interface and Interface.LoadNumber and Interface.LoadNumber(hotbar .. "_ArtemisPosY", nil)
			local _, wpX, wpY = Hotbar.GetSavedWindowPositionEntry(hotbar)
			if uvX ~= nil and uvY ~= nil and not (uvX == 0 and uvY == 0 and tonumber(hotbarId) == 1) then
				x, y = uvX, uvY
			elseif wpX ~= nil and wpY ~= nil then
				x, y = wpX, wpY
			else
				local defSX, defSY = Hotbar.GetDefaultHotbarPosition(hotbarId, normW, normH)
				x = math.floor(defSX / barScale + 0.5)
				y = math.floor(defSY / barScale + 0.5)
			end
		end
	end

	x, y = Hotbar.ClampCoordinatesToScreen(x, y, normW, normH, barScale)
	WindowClearAnchors(hotbar)
	WindowSetOffsetFromParent(hotbar, x, y)
	Hotbar.SaveHotbarPosition(hotbar, false, x, y, migratedThisInit)
end

----------------------------------------------------------------
-- Lifecycle: Initialize / ReloadHotbar / Shutdown
----------------------------------------------------------------
function Hotbar.Initialize()
	local this = SystemData.ActiveWindow.name
	local hotbarId = SystemData.DynamicWindowId
	if not this or not hotbarId then return end

	if SnapUtils and SnapUtils.SnappableWindows then
		SnapUtils.SnappableWindows[this] = true
	end
	if WindowUtils and WindowUtils.openWindows then
		WindowUtils.openWindows[this] = true
	end

	WindowSetId(this, hotbarId)
	WindowRegisterEventHandler(this, SystemData.Events.INTERFACE_KEY_RECORDED, "Hotbar.KeyRecorded")
	WindowRegisterEventHandler(this, SystemData.Events.INTERFACE_KEY_CANCEL_RECORD, "Hotbar.KeyCancelRecord")

	-- Initialize bindings and base visuals for all 12 slots
	for slot = 1, Hotbar.NUM_BUTTONS do
		local element = this .. "Button" .. slot
		HotbarSystem.ResetSlotBaseVisuals(element)
		local key  = SystemData.Hotbar[hotbarId] and SystemData.Hotbar[hotbarId].BindingDisplayStrings and SystemData.Hotbar[hotbarId].BindingDisplayStrings[slot] or L""
		local key2 = SystemData.Hotbar[hotbarId] and SystemData.Hotbar[hotbarId].Bindings and SystemData.Hotbar[hotbarId].Bindings[slot] or L""
		HotbarSystem.UpdateBinding(element, key, key2)
		Hotbar.ClearHotbarItem(hotbarId, slot, false)
	end

	Hotbar.IsInitializing[this] = true
	Hotbar.ReloadHotbar(hotbarId)
	Hotbar.IsInitializing[this] = nil
end

function Hotbar.ReloadHotbar(hotbarId)
	local hotbar = "Hotbar" .. hotbarId
	if not DoesWindowNameExist(hotbar) then return end

	-- 1. Normalize SizeW / SizeH to 44px Artemis slot pitch (Default: 12 horizontal slots)
	local normW, normH = Hotbar.ResolveSavedDimensions(hotbarId)

	if Interface and Interface.SaveNumber then
		Interface.SaveNumber(hotbar .. "SizeW", normW)
		Interface.SaveNumber(hotbar .. "SizeH", normH)
	end

	local closed = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(hotbar .. "Closed", false)) == true
	Hotbar._ShrunkenById[hotbarId] = closed
	if not closed then
		WindowSetDimensions(hotbar, normW, normH)
	end

	-- 2. Apply scale (default 1.0 in Artemis)
	if Interface and Interface.LoadBoolean and not Interface.LoadBoolean(hotbar .. "_ArtemisScale10Fix", false) then
		Interface.SaveBoolean(hotbar .. "_ArtemisScale10Fix", true)
		Interface.SaveNumber(hotbar .. "SC", 1.0)
		WindowSetScale(hotbar, 1.0)
	elseif WindowUtils and WindowUtils.LoadScale then
		pcall(WindowUtils.LoadScale, hotbar)
	end

	-- 3. Populate all 12 slots (protected by pcall so no single slot can abort the bar)
	for slot = 1, Hotbar.NUM_BUTTONS do
		pcall(Hotbar.SetHotbarItem, hotbarId, slot)
	end

	-- 4. Resolve and apply explicit parent offset (never wipe unprocessed anchors!)
	Hotbar.ResolveAndApplyPosition(hotbarId, normW, normH, Hotbar.IsInitializing[hotbar] == true)

	if closed then
		Hotbar.Shrink(hotbar, true)
	end

	-- 5. Custom Hotbar Label & Handle Color
	local text = (Interface and Interface.LoadWString and Interface.LoadWString(hotbar .. "CustomText", L"")) or L""
	if DoesWindowNameExist(hotbar .. "NameH") then LabelSetText(hotbar .. "NameH", text) end
	if DoesWindowNameExist(hotbar .. "NameV") then LabelSetText(hotbar .. "NameV", text) end
	if DoesWindowNameExist(hotbar .. "NameVrev") then LabelSetText(hotbar .. "NameVrev", text) end
	if DoesWindowNameExist(hotbar .. "NameHrev") then LabelSetText(hotbar .. "NameHrev", text) end

	local width, height = normW, normH
	local revText = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(hotbar .. "ReverseText", false)) == true
	if not revText then
		WindowSetShowing(hotbar .. "NameVrev", false)
		WindowSetShowing(hotbar .. "NameHrev", false)
		WindowSetShowing(hotbar .. "NameV", width >= height)
		WindowSetShowing(hotbar .. "NameH", width < height)
	else
		WindowSetShowing(hotbar .. "NameV", false)
		WindowSetShowing(hotbar .. "NameH", false)
		WindowSetShowing(hotbar .. "NameVrev", width >= height)
		WindowSetShowing(hotbar .. "NameHrev", width < height)
	end

	local defGrip = { r = 122, g = 143, b = 168 } -- #7A8FA8 BUG-143 Plan 2 Balanced Slate
	local color = (Interface and Interface.LoadColor and Interface.LoadColor(hotbar .. "HandleColor", nil)) or defGrip
	if DoesWindowNameExist(hotbar .. "HorizHandleGrip") then
		WindowSetTintColor(hotbar .. "HorizHandleGrip", color.r, color.g, color.b)
	end
	if DoesWindowNameExist(hotbar .. "VertHandleGrip") then
		WindowSetTintColor(hotbar .. "VertHandleGrip", color.r, color.g, color.b)
	end
	LabelSetTextColor(hotbar .. "NameH", color.r, color.g, color.b)
	LabelSetTextColor(hotbar .. "NameV", color.r, color.g, color.b)
	LabelSetTextColor(hotbar .. "NameVrev", color.r, color.g, color.b)
	LabelSetTextColor(hotbar .. "NameHrev", color.r, color.g, color.b)

	-- 6. Handle Button Positions & Lock Status Indicator
	Hotbar.UpdateHandleTextures(hotbarId, width, height)

	-- 7. Finalize slot anchors & visibility
	Hotbar.OnResizeEnd(hotbar)
	Hotbar.HideBar(hotbar)
	if HotbarSystem and HotbarSystem.AreHotbarsHidden and HotbarSystem.AreHotbarsHidden() then
		WindowSetShowing(hotbar, false)
	end
end

function Hotbar.UpdateHandleTextures(hotbarId, width, height)
	local hotbar = "Hotbar" .. hotbarId
	if not DoesWindowNameExist(hotbar) then return end

	-- BUG-143 Plan 2: Balanced Slate Palette harmonizing with standard UO light silver-blue icons
	local hBorder = { r = 100, g = 116, b = 139, a = 0.92 } -- #64748B
	local hBg     = { r = 33,  g = 43,  b = 59,  a = 0.86 } -- #212B3B
	local nBorder = { r = 86,  g = 104, b = 130 }           -- #566882
	local nBg     = { r = 43,  g = 56,  b = 77  }           -- #2B384D
	local mBar    = { r = 163, g = 184, b = 212 }           -- #A3B8D4
	local xBar    = { r = 192, g = 212, b = 236 }           -- #C0D4EC
	local rBorder = { r = 100, g = 116, b = 139 }           -- #64748B
	local rBg     = { r = 43,  g = 56,  b = 77  }           -- #2B384D
	local rDiag   = { r = 148, g = 163, b = 184 }           -- #94A3B8
	local unlockDot = { r = 88, g = 156, b = 204 }          -- #589CCC subtle cyan-slate

	-- 1. Style Horizontal & Vertical Handle Frames
	for _, hPrefix in ipairs({ hotbar .. "HorizHandle", hotbar .. "VertHandle" }) do
		if DoesWindowNameExist(hPrefix .. "Border") then
			WindowSetTintColor(hPrefix .. "Border", hBorder.r, hBorder.g, hBorder.b)
			WindowSetAlpha(hPrefix .. "Border", hBorder.a)
		end
		if DoesWindowNameExist(hPrefix .. "Bg") then
			WindowSetTintColor(hPrefix .. "Bg", hBg.r, hBg.g, hBg.b)
			WindowSetAlpha(hPrefix .. "Bg", hBg.a)
		end
	end

	-- 2. Style Collapse / Expand Micro-Buttons
	for _, mPrefix in ipairs({ hotbar .. "MinimizeButtonH", hotbar .. "MinimizeButtonV" }) do
		if DoesWindowNameExist(mPrefix .. "Border") then WindowSetTintColor(mPrefix .. "Border", nBorder.r, nBorder.g, nBorder.b) end
		if DoesWindowNameExist(mPrefix .. "Bg")     then WindowSetTintColor(mPrefix .. "Bg", nBg.r, nBg.g, nBg.b) end
		if DoesWindowNameExist(mPrefix .. "Bar")    then WindowSetTintColor(mPrefix .. "Bar", mBar.r, mBar.g, mBar.b) end
	end
	for _, xPrefix in ipairs({ hotbar .. "MaximizeButtonH", hotbar .. "MaximizeButtonV" }) do
		if DoesWindowNameExist(xPrefix .. "Border") then WindowSetTintColor(xPrefix .. "Border", hBorder.r, hBorder.g, hBorder.b) end
		if DoesWindowNameExist(xPrefix .. "Bg")     then WindowSetTintColor(xPrefix .. "Bg", nBg.r, nBg.g, nBg.b) end
		if DoesWindowNameExist(xPrefix .. "Bar")    then WindowSetTintColor(xPrefix .. "Bar", xBar.r, xBar.g, xBar.b) end
	end

	-- 3. Style Subtle Dark Corner Resize Grip (replaces bright sky-blue square)
	if DoesWindowNameExist(hotbar .. "ResizeButtonBorder") then
		WindowSetTintColor(hotbar .. "ResizeButtonBorder", rBorder.r, rBorder.g, rBorder.b)
		WindowSetAlpha(hotbar .. "ResizeButtonBorder", 0.85)
	end
	if DoesWindowNameExist(hotbar .. "ResizeButtonBg") then
		WindowSetTintColor(hotbar .. "ResizeButtonBg", rBg.r, rBg.g, rBg.b)
		WindowSetAlpha(hotbar .. "ResizeButtonBg", 0.90)
	end
	if DoesWindowNameExist(hotbar .. "ResizeButtonDiag1") then
		WindowSetTintColor(hotbar .. "ResizeButtonDiag1", rDiag.r, rDiag.g, rDiag.b)
		WindowSetAlpha(hotbar .. "ResizeButtonDiag1", 0.90)
	end
	if DoesWindowNameExist(hotbar .. "ResizeButtonDiag2") then
		WindowSetTintColor(hotbar .. "ResizeButtonDiag2", rDiag.r, rDiag.g, rDiag.b)
		WindowSetAlpha(hotbar .. "ResizeButtonDiag2", 0.90)
	end

	-- 4. Position & Style Lock Micro-Button (BUG-141: symmetric 16x13 horiz / 13x16 vert for 14px center grip)
	if width >= height then
		if DoesWindowNameExist(hotbar .. "Lock") and DoesWindowNameExist(hotbar .. "HorizHandle") then
			WindowSetDimensions(hotbar .. "Lock", 16, 13)
			WindowClearAnchors(hotbar .. "Lock")
			WindowAddAnchor(hotbar .. "Lock", "bottomleft", hotbar .. "HorizHandle", "bottomleft", 2, -2)
		end
	else
		if DoesWindowNameExist(hotbar .. "Lock") and DoesWindowNameExist(hotbar .. "VertHandle") then
			WindowSetDimensions(hotbar .. "Lock", 13, 16)
			WindowClearAnchors(hotbar .. "Lock")
			WindowAddAnchor(hotbar .. "Lock", "topleft", hotbar .. "VertHandle", "topleft", 2, 2)
		end
	end

	local lockWithHandle = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(hotbar .. "LockWithHandle", false)) == true
	local isLocked = (SystemData and SystemData.Hotbar and SystemData.Hotbar[hotbarId] and SystemData.Hotbar[hotbarId].Locked) == true
	if DoesWindowNameExist(hotbar .. "LockBg") then
		WindowSetTintColor(hotbar .. "LockBg", nBg.r, nBg.g, nBg.b)
	end
	if DoesWindowNameExist(hotbar .. "LockDot") then
		if lockWithHandle or isLocked then
			WindowSetTintColor(hotbar .. "LockDot", 245, 190, 68)
		else
			WindowSetTintColor(hotbar .. "LockDot", unlockDot.r, unlockDot.g, unlockDot.b)
		end
	end
	if DoesWindowNameExist(hotbar .. "LockBorder") then
		if lockWithHandle or isLocked then
			WindowSetTintColor(hotbar .. "LockBorder", 184, 138, 46)
		else
			WindowSetTintColor(hotbar .. "LockBorder", nBorder.r, nBorder.g, nBorder.b)
		end
	end
end

function Hotbar.Shutdown()
	if Interface and Interface.IsShuttingDown then return end
	local this = SystemData.ActiveWindow.name
	local hotbarId = WindowGetId(this)
	if hotbarId and Hotbar._ShrunkenById then
		Hotbar._ShrunkenById[hotbarId] = nil
	end
	if SnapUtils and SnapUtils.SnappableWindows then
		SnapUtils.SnappableWindows[this] = nil
	end
	for slot = 1, Hotbar.NUM_BUTTONS do
		Hotbar.ClearHotbarItem(hotbarId, slot, true)
	end
	if ItemProperties and ItemProperties.GetCurrentWindow and ItemProperties.GetCurrentWindow() == "Hotbar" .. hotbarId then
		ItemProperties.ClearMouseOverItem()
	end
	if not (Hotbar._DestroyingBar and Hotbar._DestroyingBar[this]) then
		Hotbar.SaveHotbarPosition(this, true)
	end
end

function Hotbar.SetLocked(hotbarId, locked)
	local curWindow = "Hotbar" .. hotbarId
	if SystemData and SystemData.Hotbar and SystemData.Hotbar[hotbarId] then
		SystemData.Hotbar[hotbarId].Locked = locked
	end
	Hotbar.OnResizeEnd(curWindow)
end

-- BUG-351: Unified Ctrl+MouseWheel hotbar scaling (0.60..1.50 in 0.05 steps; respects Artemis.UILock & Hotbar.Locked)
function Hotbar.OnMouseWheel(x, y, delta, flags)
	local UI = Artemis and Artemis.UI
	if not UI or not UI.IsCtrlWheel or not UI.IsCtrlWheel(flags) then
		return
	end
	local d = tonumber(delta) or 0
	if d == 0 then return end
	local actWin = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not actWin then return end
	local topWin = (WindowUtils and WindowUtils.GetTopmostDialog and WindowUtils.GetTopmostDialog(actWin)) or actWin
	local hotbarId = tonumber(WindowGetId(topWin)) or tonumber(string.match(tostring(topWin), "^Hotbar(%d+)")) or 0
	if hotbarId <= 0 then return end
	if UI.IsGlobalFrameLocked and UI.IsGlobalFrameLocked() then return end
	if SystemData and SystemData.Hotbar and SystemData.Hotbar[hotbarId] and SystemData.Hotbar[hotbarId].Locked == true then
		return
	end
	local cur = tonumber(WindowGetScale(topWin)) or 1.0
	local step = (d > 0) and 0.05 or -0.05
	local nextScale = math.floor(((cur + step) * 20) + 0.5) / 20
	nextScale = math.max(0.60, math.min(1.50, nextScale))
	if math.abs(nextScale - cur) < 0.005 then return end
	local HM = Artemis and Artemis.HotbarManager
	if HM and HM.SetHotbarScale then
		HM.SetHotbarScale(hotbarId, nextScale)
	else
		WindowSetScale(topWin, nextScale)
		if Interface and Interface.SaveNumber then
			Interface.SaveNumber(topWin .. "SC", nextScale)
		end
	end
end

----------------------------------------------------------------
-- Shrink / Expand / Hide / Show
----------------------------------------------------------------
function Hotbar.ShowBar(windowName)
	WindowStopAlphaAnimation(windowName)
	local alp = (Interface and Interface.LoadNumber and Interface.LoadNumber(windowName .. "ALP", -5)) or -5
	if alp ~= nil and alp ~= -5 then
		WindowSetAlpha(windowName, alp)
		WindowSetFontAlpha(windowName, alp)
	else
		WindowSetAlpha(windowName, 1.0)
		WindowSetFontAlpha(windowName, 1.0)
	end
end

function Hotbar.HideBar(windowName)
	if Interface and Interface.LoadBoolean and Interface.LoadBoolean(windowName .. "Fade", false) then
		local alp = Interface.LoadNumber(windowName .. "ALP", -5)
		if alp == nil or alp == -5 then alp = 1.0 end
		WindowStartAlphaAnimation(windowName, Window.AnimationType.SINGLE_NO_RESET, alp, 0.01, 2, false, 1, 1)
	end
end

function Hotbar.RefreshShrunkenCache(hotbarId, curWindow)
	if not hotbarId and curWindow then
		hotbarId = WindowGetId(curWindow)
	end
	if not hotbarId then return false end
	if not curWindow then
		curWindow = "Hotbar" .. tostring(hotbarId)
	end
	local isShrunk = false
	if DoesWindowNameExist(curWindow) then
		local locked = (SystemData and SystemData.Hotbar and SystemData.Hotbar[hotbarId] and SystemData.Hotbar[hotbarId].Locked) == true
		local lockWithHandle = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(curWindow .. "LockWithHandle", false)) == true
		if not locked or lockWithHandle then
			local width, height = WindowGetDimensions(curWindow)
			if (width == Hotbar.HANDLE_OFFSET and height == Hotbar.BUTTON_SIZE)
				or (width == Hotbar.BUTTON_SIZE and height == Hotbar.HANDLE_OFFSET) then
				isShrunk = true
			end
		end
	end
	Hotbar._ShrunkenById[hotbarId] = isShrunk
	return isShrunk
end

-- BUG-574: O(1) cached IsShrunken lookup (0 C++ calls / 0 string concats per 50ms slot tick)
function Hotbar.IsShrunken(hotbarId, curWindow)
	if hotbarId ~= nil then
		local cached = Hotbar._ShrunkenById[hotbarId]
		if cached ~= nil then
			return cached
		end
	end
	return Hotbar.RefreshShrunkenCache(hotbarId, curWindow)
end

function Hotbar.ShrinkBDown()
	Hotbar.Shrink()
end

function Hotbar.EnlargeBDown()
	Hotbar.Enlarge()
end

function Hotbar.Shrink(hotbar, Bypass)
	if not hotbar then
		hotbar = WindowUtils.GetActiveDialog()
	end
	local hotbarId = WindowGetId(hotbar)
	local width, height = WindowGetDimensions(hotbar)
	if Bypass then
		width  = Interface.LoadNumber(hotbar .. "SizeW", width)
		height = Interface.LoadNumber(hotbar .. "SizeH", height)
	end

	local leftToRight = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(hotbar .. "LeftToRight", false)) == true
	local x, y = WindowGetOffsetFromParent(hotbar)

	if width > height then
		for slot = 1, Hotbar.NUM_BUTTONS do
			WindowSetShowing(hotbar .. "Button" .. slot, false)
		end
		WindowSetDimensions(hotbar, Hotbar.HANDLE_OFFSET, Hotbar.BUTTON_SIZE)
		if leftToRight and not Bypass then
			WindowClearAnchors(hotbar)
			local scale = WindowGetScale(hotbar) or 1.0
			WindowSetOffsetFromParent(hotbar, math.floor(x + (width - Hotbar.HANDLE_OFFSET) * scale), y)
		end
		WindowSetShowing(hotbar .. "MaximizeButtonH", true)
		WindowSetShowing(hotbar .. "MinimizeButtonH", false)
		WindowSetShowing(hotbar .. "MaximizeButtonV", false)
		WindowSetShowing(hotbar .. "MinimizeButtonV", false)
		WindowSetShowing(hotbar .. "ResizeButton", false)
		Interface.SaveBoolean(hotbar .. "Closed", true)
	else
		for slot = 1, Hotbar.NUM_BUTTONS do
			WindowSetShowing(hotbar .. "Button" .. slot, false)
		end
		WindowSetDimensions(hotbar, Hotbar.BUTTON_SIZE, Hotbar.HANDLE_OFFSET)
		if leftToRight and not Bypass then
			WindowClearAnchors(hotbar)
			local scale = WindowGetScale(hotbar) or 1.0
			WindowSetOffsetFromParent(hotbar, x, math.floor(y + (height - Hotbar.HANDLE_OFFSET) * scale))
		end
		WindowSetShowing(hotbar .. "MaximizeButtonV", true)
		WindowSetShowing(hotbar .. "MinimizeButtonV", false)
		WindowSetShowing(hotbar .. "MaximizeButtonH", false)
		WindowSetShowing(hotbar .. "MinimizeButtonH", false)
		WindowSetShowing(hotbar .. "ResizeButton", false)
		Interface.SaveBoolean(hotbar .. "Closed", true)
	end
	if hotbarId then Hotbar._ShrunkenById[hotbarId] = true end
	Hotbar.UpdateHandleTextures(hotbarId, width, height)
end

function Hotbar.Enlarge(hotbar)
	if not hotbar then
		hotbar = WindowUtils.GetActiveDialog()
	end
	local hotbarId = WindowGetId(hotbar)
	local width, height = WindowGetDimensions(hotbar)
	local savedW = Interface.LoadNumber(hotbar .. "SizeW", width)
	local savedH = Interface.LoadNumber(hotbar .. "SizeH", height)
	width, height = Hotbar.NormalizeDimensions(hotbarId, savedW, savedH)

	local leftToRight = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(hotbar .. "LeftToRight", false)) == true
	local x, y = WindowGetOffsetFromParent(hotbar)

	WindowSetDimensions(hotbar, width, height)
	if leftToRight then
		WindowClearAnchors(hotbar)
		local scale = WindowGetScale(hotbar) or 1.0
		if width > height then
			WindowSetOffsetFromParent(hotbar, math.floor(x - (width - Hotbar.HANDLE_OFFSET) * scale), y)
		else
			WindowSetOffsetFromParent(hotbar, x, math.floor(y - (height - Hotbar.HANDLE_OFFSET) * scale))
		end
	end
	Interface.SaveBoolean(hotbar .. "Closed", false)
	if hotbarId then Hotbar._ShrunkenById[hotbarId] = false end
	Hotbar.OnResizeEnd(hotbar)
	Hotbar.UpdateHandleTextures(hotbarId, width, height)
end

----------------------------------------------------------------
-- Layout & Resizing Engine (Live Drag Resize + OnResizeEnd)
----------------------------------------------------------------
Hotbar.ResizingBar = nil

function Hotbar.OnResizeBegin()
	local this = WindowUtils.GetActiveDialog()
	if not this or not DoesWindowNameExist(this) then return end
	local hotbarId = WindowGetId(this)
	local lockWithHandle = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(this .. "LockWithHandle", false)) == true
	if SystemData.Hotbar[hotbarId] and not SystemData.Hotbar[hotbarId].Locked and not lockWithHandle then
		Hotbar.ShowBar(this)
		Hotbar.ResizingBar = this
	end
end

function Hotbar.OnResizeEndDrag()
	if Hotbar.ResizingBar then
		local bar = Hotbar.ResizingBar
		Hotbar.ResizingBar = nil
		Hotbar.OnResizeEnd(bar)
		Hotbar.SaveHotbarPosition(bar, false)
	end
end

function Hotbar.UpdateLiveResize()
	local bar = Hotbar.ResizingBar
	if not bar or not DoesWindowNameExist(bar) then
		Hotbar.ResizingBar = nil
		return
	end
	local hotbarId = WindowGetId(bar)
	if not hotbarId or not SystemData.Hotbar[hotbarId] then
		Hotbar.ResizingBar = nil
		return
	end

	local mx = (SystemData and SystemData.MousePosition and SystemData.MousePosition.x) or 0
	local my = (SystemData and SystemData.MousePosition and SystemData.MousePosition.y) or 0
	local wx, wy = WindowGetScreenPosition(bar)
	local scale = (WindowGetScale(bar) or 1.0)
	local dx = (mx - wx) / scale
	local dy = (my - wy) / scale

	local isHorizontal = (dx >= dy)
	local hOff = Hotbar.HANDLE_OFFSET
	local numSlots
	local newW, newH
	if isHorizontal then
		numSlots = math.max(1, math.min(Hotbar.NUM_BUTTONS, math.floor(((dx - hOff) / Hotbar.BUTTON_SIZE) + 0.5)))
		newW = (numSlots * Hotbar.BUTTON_SIZE) + hOff
		newH = Hotbar.BUTTON_SIZE
	else
		numSlots = math.max(1, math.min(Hotbar.NUM_BUTTONS, math.floor(((dy - hOff) / Hotbar.BUTTON_SIZE) + 0.5)))
		newW = Hotbar.BUTTON_SIZE
		newH = (numSlots * Hotbar.BUTTON_SIZE) + hOff
	end

	local curW, curH = WindowGetDimensions(bar)
	if curW ~= newW or curH ~= newH then
		WindowSetDimensions(bar, newW, newH)
		Hotbar.OnResizeEnd(bar)
		Hotbar.UpdateHandleTextures(hotbarId, newW, newH)
	end
end

function Hotbar.OnResizeEnd(curWindow)
	if not curWindow or not DoesWindowNameExist(curWindow) then return end
	local hotbarId = WindowGetId(curWindow)
	if not hotbarId or not SystemData.Hotbar[hotbarId] then return end

	local closed = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(curWindow .. "Closed", false)) == true
	Hotbar._ShrunkenById[hotbarId] = closed
	if closed then
		return
	end

	local width, height = WindowGetDimensions(curWindow)
	local isLocked = SystemData.Hotbar[hotbarId].Locked == true
	local lockWithHandle = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(curWindow .. "LockWithHandle", false)) == true
	local isBlockbar = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(curWindow .. "_IsBlockbar", false)) == true
	local leftToRight = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(curWindow .. "LeftToRight", false)) == true
	local revText = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(curWindow .. "ReverseText", false)) == true

	local handleOffset = (isLocked and not lockWithHandle) and 0 or Hotbar.HANDLE_OFFSET

	-- Show/Hide Resize Button (hidden when locked or LockWithHandle is active)
	WindowSetShowing(curWindow .. "ResizeButton", not isLocked and not lockWithHandle and not isBlockbar)

	-- Show/Hide Handles & Minimize/Lock buttons
	if isLocked and not lockWithHandle then
		WindowSetShowing(curWindow .. "HorizHandle", false)
		WindowSetShowing(curWindow .. "VertHandle", false)
		WindowSetShowing(curWindow .. "MaximizeButtonV", false)
		WindowSetShowing(curWindow .. "MinimizeButtonV", false)
		WindowSetShowing(curWindow .. "MaximizeButtonH", false)
		WindowSetShowing(curWindow .. "MinimizeButtonH", false)
		WindowSetShowing(curWindow .. "Lock", false)
	elseif width >= height then
		WindowSetShowing(curWindow .. "HorizHandle", not isBlockbar)
		WindowSetShowing(curWindow .. "VertHandle", false)
		WindowSetShowing(curWindow .. "MaximizeButtonH", false)
		WindowSetShowing(curWindow .. "MinimizeButtonH", not isBlockbar)
		WindowSetShowing(curWindow .. "MaximizeButtonV", false)
		WindowSetShowing(curWindow .. "MinimizeButtonV", false)
		WindowSetShowing(curWindow .. "Lock", not isBlockbar)
	else
		WindowSetShowing(curWindow .. "HorizHandle", false)
		WindowSetShowing(curWindow .. "VertHandle", not isBlockbar)
		WindowSetShowing(curWindow .. "MaximizeButtonV", false)
		WindowSetShowing(curWindow .. "MinimizeButtonV", not isBlockbar)
		WindowSetShowing(curWindow .. "MaximizeButtonH", false)
		WindowSetShowing(curWindow .. "MinimizeButtonH", false)
		WindowSetShowing(curWindow .. "Lock", not isBlockbar)
	end

	-- Snap width & height to exact 44px multiples
	local numSlots = 1
	local isHorizontal = (width >= height)
	if isHorizontal then
		numSlots = math.max(1, math.min(Hotbar.NUM_BUTTONS, math.floor(((width - handleOffset) / Hotbar.BUTTON_SIZE) + 0.5)))
		width  = (numSlots * Hotbar.BUTTON_SIZE) + handleOffset
		height = Hotbar.BUTTON_SIZE
	else
		numSlots = math.max(1, math.min(Hotbar.NUM_BUTTONS, math.floor(((height - handleOffset) / Hotbar.BUTTON_SIZE) + 0.5)))
		width  = Hotbar.BUTTON_SIZE
		height = (numSlots * Hotbar.BUTTON_SIZE) + handleOffset
	end

	WindowSetDimensions(curWindow, width, height)
	if Interface and Interface.SaveNumber then
		Interface.SaveNumber(curWindow .. "SizeW", width)
		Interface.SaveNumber(curWindow .. "SizeH", height)
	end

	-- Anchor Handle & Button1
	local firstButton = curWindow .. "Button1"
	WindowClearAnchors(firstButton)

	if isHorizontal then
		if handleOffset > 0 then
			WindowClearAnchors(curWindow .. "HorizHandle")
			if leftToRight then
				WindowAddAnchor(curWindow .. "HorizHandle", "topright", curWindow, "topright", 0, 0)
				WindowAddAnchor(firstButton, "topleft", curWindow, "topleft", 0, 0)
			else
				WindowAddAnchor(curWindow .. "HorizHandle", "topleft", curWindow, "topleft", 0, 0)
				WindowAddAnchor(firstButton, "topright", curWindow .. "HorizHandle", "topleft", 0, 0)
			end
		else
			WindowAddAnchor(firstButton, "topleft", curWindow, "topleft", 0, 0)
		end
	else
		if handleOffset > 0 then
			WindowClearAnchors(curWindow .. "VertHandle")
			if leftToRight then
				WindowAddAnchor(curWindow .. "VertHandle", "bottomleft", curWindow, "bottomleft", 0, 0)
				WindowAddAnchor(firstButton, "topleft", curWindow, "topleft", 0, 0)
			else
				WindowAddAnchor(curWindow .. "VertHandle", "topleft", curWindow, "topleft", 0, 0)
				WindowAddAnchor(firstButton, "bottomleft", curWindow .. "VertHandle", "topleft", 0, 0)
			end
		else
			WindowAddAnchor(firstButton, "topleft", curWindow, "topleft", 0, 0)
		end
	end

	-- Anchor & Show/Hide Buttons 1..12
	for slot = 1, Hotbar.NUM_BUTTONS do
		local button = curWindow .. "Button" .. slot
		if slot <= numSlots then
			if slot > 1 then
				local prevButton = curWindow .. "Button" .. (slot - 1)
				WindowClearAnchors(button)
				if isHorizontal then
					WindowAddAnchor(button, "topright", prevButton, "topleft", 0, 0)
				else
					WindowAddAnchor(button, "bottomleft", prevButton, "topleft", 0, 0)
				end
			end
			WindowSetShowing(button, true)
			HotbarSystem.ResetSlotBaseVisuals(button)
		else
			WindowSetShowing(button, false)
		end
	end

	-- Always anchor ResizeButton to the bottom-right corner of the LAST visible slot!
	local lastVisibleBtn = curWindow .. "Button" .. tostring(numSlots)
	if DoesWindowNameExist(curWindow .. "ResizeButton") and DoesWindowNameExist(lastVisibleBtn) then
		WindowClearAnchors(curWindow .. "ResizeButton")
		WindowAddAnchor(curWindow .. "ResizeButton", "bottomright", lastVisibleBtn, "bottomright", -1, -1)
	end

	-- Update custom text label visibility
	if not revText then
		WindowSetShowing(curWindow .. "NameVrev", false)
		WindowSetShowing(curWindow .. "NameHrev", false)
		WindowSetShowing(curWindow .. "NameV", isHorizontal)
		WindowSetShowing(curWindow .. "NameH", not isHorizontal)
	else
		WindowSetShowing(curWindow .. "NameV", false)
		WindowSetShowing(curWindow .. "NameH", false)
		WindowSetShowing(curWindow .. "NameVrev", isHorizontal)
		WindowSetShowing(curWindow .. "NameHrev", not isHorizontal)
	end
end

----------------------------------------------------------------
-- Handle Dragging, Group Movement & Locking
----------------------------------------------------------------
function Hotbar.HasShiftFlag(flags)
	local f = tonumber(flags) or 0
	local s = (SystemData and SystemData.ButtonFlags and tonumber(SystemData.ButtonFlags.SHIFT)) or 4
	if s <= 0 then return false end
	if f == s then return true end
	return (math.floor(f / s) % 2) == 1
end

function Hotbar.HasCtrlFlag(flags)
	local f = tonumber(flags) or 0
	local c = (SystemData and SystemData.ButtonFlags and tonumber(SystemData.ButtonFlags.CONTROL)) or 8
	if c <= 0 then return false end
	if f == c then return true end
	return (math.floor(f / c) % 2) == 1
end

function Hotbar.SetHotbarScreenPosition(hbar, screenX, screenY)
	if type(hbar) ~= "string" or hbar == "" or not DoesWindowNameExist(hbar) then
		return nil, nil
	end
	local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local barScale = tonumber(WindowGetScale(hbar)) or uiScale
	if barScale <= 0 then barScale = 1.0 end
	local offX = math.floor(((tonumber(screenX) or 0) / barScale) + 0.5)
	local offY = math.floor(((tonumber(screenY) or 0) / barScale) + 0.5)
	WindowClearAnchors(hbar)
	WindowSetOffsetFromParent(hbar, offX, offY)
	return offX, offY
end

function Hotbar.FindHotbarGroup(curWindow)
	local group = {}
	if type(curWindow) ~= "string" or curWindow == "" then return group, 0 end
	group[curWindow] = true
	if not DoesWindowNameExist(curWindow) then return group, 1 end

	local candidates = {}
	local rects = {}
	local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0

	local function registerCandidate(winName)
		if type(winName) ~= "string" or winName == "" or candidates[winName] then return end
		if not DoesWindowNameExist(winName) then return end
		if winName ~= curWindow and not WindowGetShowing(winName) then return end
		local sx, sy = WindowGetScreenPosition(winName)
		local rw, rh = WindowGetDimensions(winName)
		local sc = tonumber(WindowGetScale(winName)) or uiScale
		if sc <= 0 then sc = uiScale end
		local pw = (tonumber(rw) or 0) * sc
		local ph = (tonumber(rh) or 0) * sc
		if pw <= 4 or ph <= 4 then return end
		sx = tonumber(sx) or 0
		sy = tonumber(sy) or 0
		candidates[winName] = true
		rects[winName] = {
			x = sx,
			y = sy,
			r = sx + pw,
			b = sy + ph,
			w = pw,
			h = ph,
			scale = sc,
		}
	end

	registerCandidate(curWindow)
	if SystemData and SystemData.Hotbar and SystemData.Hotbar.HotbarIds then
		for _, id in pairs(SystemData.Hotbar.HotbarIds) do
			registerCandidate("Hotbar" .. tostring(id))
		end
	end
	if SnapUtils and SnapUtils.SnappableWindows then
		for wName, _ in pairs(SnapUtils.SnappableWindows) do
			if type(wName) == "string" and string.find(wName, "^Hotbar%d+$") then
				registerCandidate(wName)
			end
		end
	end

	-- BUG-237: BFS edge-touch connectivity (<= 10px physical tolerance, >= 8px orthogonal overlap)
	local EDGE_TOL = 10
	local MIN_OVERLAP = 8
	local queue = { curWindow }
	local head = 1

	while head <= #queue do
		local hbar = queue[head]
		head = head + 1
		local a = rects[hbar]
		if a then
			for other, b in pairs(rects) do
				if not group[other] then
					local vOverlap = math.min(a.b, b.b) - math.max(a.y, b.y)
					local hOverlap = math.min(a.r, b.r) - math.max(a.x, b.x)
					local leftRightTouch = (math.abs(a.r - b.x) <= EDGE_TOL or math.abs(b.r - a.x) <= EDGE_TOL)
						and (vOverlap >= MIN_OVERLAP)
					local topBottomTouch = (math.abs(a.b - b.y) <= EDGE_TOL or math.abs(b.b - a.y) <= EDGE_TOL)
						and (hOverlap >= MIN_OVERLAP)
					if leftRightTouch or topBottomTouch then
						group[other] = true
						queue[#queue + 1] = other
					end
				end
			end
		end
	end

	return group, #queue
end

Hotbar.ActiveMovingGroup = {}
Hotbar.GroupMoveState = nil

-- BUG-237: Rigid leader-follow group move (zero layout drift, zero self-snap, unified screen clamp)
function Hotbar.BeginGroupMove(leaderWindow)
	if Artemis and Artemis.UILock then return false end
	if type(leaderWindow) ~= "string" or leaderWindow == "" or not DoesWindowNameExist(leaderWindow) then
		return false
	end
	if Hotbar.GroupMoveState then
		Hotbar.EndGroupMove(true)
	end

	local grp, count = Hotbar.FindHotbarGroup(leaderWindow)
	local lx0, ly0 = WindowGetScreenPosition(leaderWindow)
	lx0 = tonumber(lx0) or 0
	ly0 = tonumber(ly0) or 0

	local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local members = {}
	local ignored = {}
	for hbar, _ in pairs(grp) do
		if DoesWindowNameExist(hbar) then
			local mx, my = WindowGetScreenPosition(hbar)
			local mw, mh = WindowGetDimensions(hbar)
			local ms = tonumber(WindowGetScale(hbar)) or uiScale
			if ms <= 0 then ms = uiScale end
			mx = tonumber(mx) or 0
			my = tonumber(my) or 0
			members[hbar] = {
				dx = mx - lx0,
				dy = my - ly0,
				pixelW = (tonumber(mw) or 0) * ms,
				pixelH = (tonumber(mh) or 0) * ms,
				scale = ms,
			}
			ignored[hbar] = true
		end
	end

	Hotbar.GroupMoveState = {
		leader = leaderWindow,
		leaderX = lx0,
		leaderY = ly0,
		lastLX = lx0,
		lastLY = ly0,
		members = members,
		count = count,
		finishing = false,
	}
	Hotbar.ActiveMovingGroup = grp
	Hotbar.InMovement[leaderWindow] = true
	Hotbar.CurrentUseHotbar = nil
	Hotbar.CurrentUseSlot = nil

	if SnapUtils then
		SnapUtils.GroupIgnoredWindows = ignored
	end

	-- Move ONLY the leader window; SnapUtils.SnapUpdate syncs all group members rigidly every frame
	WindowSetMoving(leaderWindow, true)
	return true
end

function Hotbar.SyncGroupMoveMembers()
	local st = Hotbar.GroupMoveState
	if not st or st.finishing then return end
	local leader = st.leader
	if not leader or not DoesWindowNameExist(leader) then return end

	local lx, ly = WindowGetScreenPosition(leader)
	lx = tonumber(lx) or 0
	ly = tonumber(ly) or 0
	if lx == st.lastLX and ly == st.lastLY then return end
	st.lastLX = lx
	st.lastLY = ly

	for hbar, m in pairs(st.members) do
		if hbar ~= leader and DoesWindowNameExist(hbar) then
			Hotbar.SetHotbarScreenPosition(hbar, lx + m.dx, ly + m.dy)
		end
	end
end

function Hotbar.EndGroupMove(skipStopMoving)
	local st = Hotbar.GroupMoveState
	if not st or st.finishing then return false end
	st.finishing = true

	local leader = st.leader
	if leader and DoesWindowNameExist(leader) then
		if not skipStopMoving and WindowGetMoving and WindowGetMoving(leader) then
			-- ControlBar's WindowSetMoving wrapper runs SnapUtils.EndWindowSnap(leader) for external snap!
			WindowSetMoving(leader, false)
		end
	end

	local lx, ly = st.lastLX or st.leaderX or 0, st.lastLY or st.leaderY or 0
	if st.snappedLX ~= nil and st.snappedLY ~= nil then
		lx = st.snappedLX
		ly = st.snappedLY
	elseif leader and DoesWindowNameExist(leader) then
		local curX, curY = WindowGetScreenPosition(leader)
		lx = tonumber(curX) or lx
		ly = tonumber(curY) or ly
	end

	-- Compute unified group bounding box so screen clamp shifts the entire block rigidly without breaking alignment
	local shiftX, shiftY = 0, 0
	if Artemis and Artemis.ClampToScreen then
		local sw = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 1920
		local sh = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 1080
		local minX, minY, maxR, maxB = 999999, 999999, -999999, -999999
		for hbar, m in pairs(st.members) do
			if DoesWindowNameExist(hbar) then
				local bx = lx + m.dx
				local by = ly + m.dy
				if bx < minX then minX = bx end
				if by < minY then minY = by end
				if (bx + m.pixelW) > maxR then maxR = bx + m.pixelW end
				if (by + m.pixelH) > maxB then maxB = by + m.pixelH end
			end
		end
		if minX < 999999 then
			if maxR > sw then shiftX = sw - maxR end
			if (minX + shiftX) < 0 then shiftX = -minX end
			if maxB > sh then shiftY = sh - maxB end
			if (minY + shiftY) < 0 then shiftY = -minY end
		end
	end

	local finalLX = lx + shiftX
	local finalLY = ly + shiftY

	for hbar, m in pairs(st.members) do
		if DoesWindowNameExist(hbar) then
			local targetX = finalLX + m.dx
			local targetY = finalLY + m.dy
			local offX, offY = Hotbar.SetHotbarScreenPosition(hbar, targetX, targetY)
			Hotbar.SaveHotbarPosition(hbar, false, offX, offY)
		end
	end

	if leader then
		Hotbar.InMovement[leader] = nil
	end
	Hotbar.GroupMoveState = nil
	Hotbar.ActiveMovingGroup = {}
	if SnapUtils then
		SnapUtils.GroupIgnoredWindows = nil
	end
	return true
end

function Hotbar.OnHandleLButDown(flags)
	Hotbar.OnHandleLButtonDown(flags, SystemData.ActiveWindow.name)
end

function Hotbar.OnHandleLButUp()
	Hotbar.OnHandleLButtonUp(SystemData.ActiveWindow.name)
end

function Hotbar.OnHandleLButtonDown(flags, window)
	local handleWin = (type(window) == "string" and window ~= "") and window
		or (SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	if type(handleWin) ~= "string" or handleWin == "" then return end
	local curWindow = WindowGetParent(handleWin)
	if type(curWindow) ~= "string" or curWindow == "" then return end

	-- BUG-237: Shift+Drag or Ctrl+Drag on handle moves the snapped hotbar group rigidly (even if individually locked; blocked only by global UILock)
	if Hotbar.HasShiftFlag(flags) or Hotbar.HasCtrlFlag(flags) then
		Hotbar.BeginGroupMove(curWindow)
		return
	end

	local hotbarId = WindowGetId(curWindow)
	local hbData = SystemData and SystemData.Hotbar and SystemData.Hotbar[hotbarId]
	local isLocked = (hbData and hbData.Locked == true) or false
	local lockWithHandle = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(curWindow .. "LockWithHandle", false)) == true

	if not isLocked and not lockWithHandle then
		Hotbar.InMovement[curWindow] = true
		Hotbar.ActiveMovingGroup = {}
		Hotbar.ActiveMovingGroup[curWindow] = true
		-- Normal drag: move ONLY this hotbar so snapped bars can always be separated freely!
		WindowSetMoving(curWindow, true)
		if not (Artemis and Artemis._RawWindowSetMoving) and SnapUtils and SnapUtils.StartWindowSnap then
			SnapUtils.StartWindowSnap(curWindow)
		end
	end
end

function Hotbar.OnHandleLButtonUp(window)
	if Hotbar.GroupMoveState then
		Hotbar.EndGroupMove(false)
		return
	end

	local handleWin = (type(window) == "string" and window ~= "") and window
		or (SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	local curWindow = (type(handleWin) == "string" and handleWin ~= "") and WindowGetParent(handleWin) or nil
	if type(curWindow) == "string" and curWindow ~= "" then
		Hotbar.InMovement[curWindow] = nil
	end

	local toStop = Hotbar.ActiveMovingGroup or {}
	if type(curWindow) == "string" and curWindow ~= "" then
		toStop[curWindow] = true
	end
	Hotbar.ActiveMovingGroup = {}

	for hbar, _ in pairs(toStop) do
		if type(hbar) == "string" and hbar ~= "" and DoesWindowNameExist(hbar) then
			WindowSetMoving(hbar, false)
			Hotbar.SaveHotbarPosition(hbar, false)
		end
	end
end

function Hotbar.Lock()
	local curWindow = WindowGetParent(SystemData.ActiveWindow.name)
	local hotbarId = WindowGetId(curWindow)
	local lockWithHandle = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(curWindow .. "LockWithHandle", false)) == true

	-- 1-Click Direct Toggle: Lock / Unlock with handle visible (gold dot = locked, blue dot = unlocked)
	Interface.SaveBoolean(curWindow .. "LockWithHandle", not lockWithHandle)
	Hotbar.ReloadHotbar(hotbarId)
end

function Hotbar.LockRClick()
	local curWindow = WindowGetParent(SystemData.ActiveWindow.name)
	local hotbarId = WindowGetId(curWindow)
	local lockWithHandle = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(curWindow .. "LockWithHandle", false)) == true
	local w = (Artemis and Artemis.W) or towstring

	ContextMenu.CleanUp()
	ContextMenu.CreateLuaContextMenuItemWithString(w("ロック (取っ手を残して移動・枠変更を固定)"), 0, "LockHandle", hotbarId, lockWithHandle == true)
	ContextMenu.CreateLuaContextMenuItemWithString(w("完全ロック (取っ手も隠す)"), 0, "LockNoHandle", hotbarId, false)
	if Interface.LoadBoolean(curWindow .. "LeftToRight", false) then
		ContextMenu.CreateLuaContextMenuItemWithString(w("取っ手を左端/上端に戻す"), 0, "LeftToRight", hotbarId, false)
	else
		ContextMenu.CreateLuaContextMenuItemWithString(w("取っ手を右端/下端に移す"), 0, "LeftToRight", hotbarId, false)
	end
	ContextMenu.ActivateLuaContextMenu(Hotbar.ContextMenuCallbackLock)
end

function Hotbar.ContextMenuCallbackLock(returnCode, hotbarId)
	local curWindow = "Hotbar" .. hotbarId
	if returnCode == "LockHandle" then
		local nextVal = not Interface.LoadBoolean(curWindow .. "LockWithHandle", false)
		Interface.SaveBoolean(curWindow .. "LockWithHandle", nextVal)
		Hotbar.ReloadHotbar(hotbarId)
	elseif returnCode == "LockNoHandle" then
		Interface.SaveBoolean(curWindow .. "LockWithHandle", false)
		Hotbar.SetLocked(hotbarId, not SystemData.Hotbar[hotbarId].Locked)
		Hotbar.ReloadHotbar(hotbarId)
	elseif returnCode == "LeftToRight" then
		Interface.SaveBoolean(curWindow .. "LeftToRight", not Interface.LoadBoolean(curWindow .. "LeftToRight", false))
		Hotbar.ReloadHotbar(hotbarId)
	end
end

function Hotbar.SpecialLock()
	local this = WindowGetParent(SystemData.ActiveWindow.name)
	local hotbarId = WindowGetId(this)
	if Hotbar.IsShrunken(hotbarId, this) then
		Hotbar.Enlarge(this)
	else
		Hotbar.Shrink(this)
	end
end

function Hotbar.ShrinkTooltip()
	local windowname = WindowUtils.GetActiveDialog()
	local w = (Artemis and Artemis.W) or towstring
	if Interface.LoadBoolean(windowname .. "Closed", false) then
		Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, w("クリック: ホットバーを展開する (スロットを表示)"))
	else
		Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, w("クリック: ホットバーを折りたたむ (取っ手のみに最小化)"))
	end
	Tooltips.Finalize()
	Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
end

function Hotbar.LockTooltip()
	local windowname = WindowUtils.GetActiveDialog()
	local w = (Artemis and Artemis.W) or towstring
	local lockWithHandle = Interface.LoadBoolean(windowname .. "LockWithHandle", false)
	if lockWithHandle then
		Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, w("現在: ロック中 (黄) — 左クリックで解除 / 右クリックで詳細ロック設定"))
	else
		Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, w("現在: ロック解除 (青) — 左クリックで固定ロック / 右クリックで取っ手非表示ロック"))
	end
	Tooltips.Finalize()
	Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
end

function Hotbar.ResizeTooltip()
	local btn = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if btn and DoesWindowNameExist(btn .. "Border") then
		WindowSetTintColor(btn .. "Border", 120, 146, 182)
		WindowSetAlpha(btn .. "Border", 0.96)
	end
	if btn and DoesWindowNameExist(btn .. "Diag1") then
		WindowSetTintColor(btn .. "Diag1", 170, 194, 224)
	end
	if btn and DoesWindowNameExist(btn .. "Diag2") then
		WindowSetTintColor(btn .. "Diag2", 170, 194, 224)
	end
	local w = (Artemis and Artemis.W) or towstring
	Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, w("ドラッグ: 枠数 (1〜12枠) と縦横の向きを自由に変更"))
	Tooltips.Finalize()
	Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
end

----------------------------------------------------------------
-- Slot Mouse Handlers (Drag, Drop, Use, Tooltip, ContextMenu)
----------------------------------------------------------------
function Hotbar.ItemLButtonDown(flags)
	local slot = WindowGetId(SystemData.ActiveWindow.name)
	local hotbarId = WindowGetId(WindowUtils.GetActiveDialog())
	local barName = "Hotbar" .. tostring(hotbarId)

	local hasTargetCursor = (WindowData and WindowData.Cursor and WindowData.Cursor.target == true)
	local hasDragItem = (SystemData and SystemData.DragItem and SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE)

	-- BUG-237: Default UI compatible Shift+Left-Drag on any slot (occupied or empty) moves the snapped hotbar group rigidly
	if not hasTargetCursor and not hasDragItem and Hotbar.HasShiftFlag(flags) then
		Hotbar.BeginGroupMove(barName)
		return
	end

	-- Block-bar single-slot group move support
	if Interface.LoadBoolean(barName .. "_IsBlockbar", false)
		and Hotbar.HasCtrlFlag(flags)
		and not Interface.LoadBoolean(barName .. "LockWithHandle", false) then
		Hotbar.BeginGroupMove(barName)
		return
	end

	-- Target cursor active: allow clicking an item slot on the hotbar to target that item
	if WindowData and WindowData.Cursor and WindowData.Cursor.target == true and hotbarId ~= 0 then
		local element = barName .. "Button" .. tostring(slot)
		local actType = UserActionGetType(hotbarId, slot, 0)
		if actType == SystemData.UserAction.TYPE_USE_ITEM then
			local objID = UserActionGetId(hotbarId, slot, 0)
			if objID and objID ~= 0 and DoesPlayerHaveItem and not DoesPlayerHaveItem(objID) and HotbarSystem and HotbarSystem.FindBestMatchingObjectInBackpack then
				local bestOid = HotbarSystem.FindBestMatchingObjectInBackpack(element, 0, 0, 0, 0, nil)
				if bestOid and bestOid > 0 then objID = bestOid end
			end
			if objID and objID ~= 0 and HandleSingleLeftClkTarget then
				HandleSingleLeftClkTarget(objID)
				Hotbar.CurrentUseHotbar = nil
				Hotbar.CurrentUseSlot = nil
				return
			end
		elseif actType == SystemData.UserAction.TYPE_USE_OBJECTTYPE then
			local specID = UserActionGetId(hotbarId, slot, 0)
			if specID and specID ~= 0 and HandleSingleLeftClkTarget then
				local objID = (UserActionGetNextObjectId and UserActionGetNextObjectId(specID)) or 0
				if HotbarSystem and HotbarSystem.FindBestMatchingObjectInBackpack then
					local bestOid = HotbarSystem.FindBestMatchingObjectInBackpack(element, specID, 0, 0, objID, nil)
					if bestOid and bestOid > 0 then objID = bestOid end
				end
				if objID and objID ~= 0 then
					HandleSingleLeftClkTarget(objID)
					Hotbar.CurrentUseHotbar = nil
					Hotbar.CurrentUseSlot = nil
					return
				end
			end
		end
	end

	if SystemData.DragItem.DragType == SystemData.DragItem.TYPE_NONE and HotbarHasItem(hotbarId, slot) then
		if (not SystemData.Hotbar[hotbarId].Locked or flags == SystemData.ButtonFlags.SHIFT)
			and not (Interface.LoadBoolean(barName .. "LockWithHandle", false) and flags ~= SystemData.ButtonFlags.SHIFT) then
			DragSlotSetExistingActionMouseClickData(hotbarId, slot, 0)
		end
		Hotbar.CurrentUseHotbar = hotbarId
		Hotbar.CurrentUseSlot = slot
	end
end

function Hotbar.TryDropSplitItemToHotbar(hotbarId, slot)
	if not SystemData or not SystemData.DragItem or SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_ITEM then
		return false
	end

	local splitSrc = (DragWindow and DragWindow.SplitDragSource) or nil
	local lastSrc  = (ContainerWindow and ContainerWindow.LastDraggedSource) or nil
	local draggedId = tonumber(SystemData.DragItem.itemId)
		or (splitSrc and tonumber(splitSrc.objectId))
		or (lastSrc and tonumber(lastSrc.objectId)) or 0
	local loc = (draggedId ~= 0 and ContainerWindow and ContainerWindow.ItemLocationMap) and ContainerWindow.ItemLocationMap[draggedId] or nil

	local srcCid = (splitSrc and tonumber(splitSrc.containerId) and tonumber(splitSrc.containerId) ~= 0 and tonumber(splitSrc.containerId))
		or (loc and tonumber(loc.containerId))
		or (lastSrc and tonumber(lastSrc.containerId))
		or tonumber(SystemData.DragItem.itemContainerId) or 0
	local srcGridIdx = (splitSrc and tonumber(splitSrc.gridIndex) and tonumber(splitSrc.gridIndex) ~= 0 and tonumber(splitSrc.gridIndex))
		or (loc and tonumber(loc.gridIndex))
		or (lastSrc and tonumber(lastSrc.gridIndex)) or 0
	local srcSlotNum = (splitSrc and tonumber(splitSrc.slotNum) and tonumber(splitSrc.slotNum) ~= 0 and tonumber(splitSrc.slotNum))
		or (loc and tonumber(loc.slotNum))
		or (lastSrc and tonumber(lastSrc.slotNum)) or 0

	if srcCid ~= 0 and ContainerWindow and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[srcCid] and SystemData.ActiveContainer then
		SystemData.ActiveContainer.SlotsWide = ContainerWindow.OpenContainers[srcCid].slotsWide or 5
		SystemData.ActiveContainer.SlotsHigh = ContainerWindow.OpenContainers[srcCid].slotsHigh or 5
	end

	local isSplit = (splitSrc and splitSrc.isSplit == true) or (lastSrc and lastSrc.isSplit == true)
	if not isSplit then
		return false
	end

	local itemType = tonumber(SystemData.DragItem.itemType)
		or (splitSrc and tonumber(splitSrc.objectType))
		or (lastSrc and tonumber(lastSrc.objectType)) or 0
	local itemHueId = tonumber(SystemData.DragItem.itemHueId)
		or (splitSrc and tonumber(splitSrc.hueId))
		or (lastSrc and tonumber(lastSrc.hueId)) or 0

	if srcCid == 0 or itemType <= 0 or not WindowData or not WindowData.ContainerWindow or not WindowData.ContainerWindow[srcCid] then
		return false
	end

	local cData    = WindowData.ContainerWindow[srcCid]
	local contents = cData and cData.ContainedItems
	local numItems = (cData and tonumber(cData.numItems)) or (contents and #contents) or 0
	if not contents or numItems <= 0 then
		return false
	end

	local function CheckItemMatchesTypeAndHue(oid)
		if not oid or oid == 0 then return false, nil end
		local wasRegistered = (WindowData.ObjectInfo and WindowData.ObjectInfo[oid] ~= nil)
		if ContainerWindow and ContainerWindow.EnsureObjectInfo then
			ContainerWindow.EnsureObjectInfo(oid, false)
		elseif not wasRegistered and RegisterWindowData and WindowData.ObjectInfo then
			pcall(RegisterWindowData, WindowData.ObjectInfo.Type, oid)
		end
		local info = WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
		local ok = false
		local qty = nil
		if info then
			local oType = tonumber(info.objectType) or 0
			local oHue  = tonumber(info.hueId) or 0
			if oType == itemType and oHue == itemHueId then
				ok  = true
				qty = tonumber(info.quantity) or 1
			end
		end
		if not wasRegistered and UnregisterWindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid] then
			if not (ContainerWindow and ContainerWindow.RegisteredItems and ContainerWindow.RegisteredItems[srcCid] and ContainerWindow.RegisteredItems[srcCid][oid]) then
				pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, oid)
			end
		end
		return ok, qty
	end

	local remainingStackObjId = nil
	local targetGridIdx       = srcGridIdx

	-- Pass 1A: Prefer a distinct objectId at the exact source grid slot / slotNum
	if srcGridIdx > 0 then
		if ContainerWindow and ContainerWindow.GetSlotNumFromGridIndex then
			local mappedSlot = ContainerWindow.GetSlotNumFromGridIndex(srcCid, srcGridIdx)
			if mappedSlot and contents[mappedSlot] then
				local entry = contents[mappedSlot]
				if entry and entry.objectId and entry.objectId ~= 0 and entry.objectId ~= draggedId then
					local ok = CheckItemMatchesTypeAndHue(entry.objectId)
					if ok then
						remainingStackObjId = entry.objectId
						targetGridIdx       = tonumber(entry.gridIndex) or srcGridIdx
					end
				end
			end
		end
		if not remainingStackObjId then
			for i = 1, numItems do
				local entry = contents[i]
				if entry and entry.objectId and entry.objectId ~= 0 and entry.objectId ~= draggedId and tonumber(entry.gridIndex) == srcGridIdx then
					local ok = CheckItemMatchesTypeAndHue(entry.objectId)
					if ok then
						remainingStackObjId = entry.objectId
						targetGridIdx       = tonumber(entry.gridIndex) or srcGridIdx
						break
					end
				end
			end
		end
	end
	if not remainingStackObjId and srcSlotNum > 0 and contents[srcSlotNum] then
		local entry = contents[srcSlotNum]
		if entry and entry.objectId and entry.objectId ~= 0 and entry.objectId ~= draggedId then
			local ok = CheckItemMatchesTypeAndHue(entry.objectId)
			if ok then
				remainingStackObjId = entry.objectId
				targetGridIdx       = tonumber(entry.gridIndex) or srcGridIdx
			end
		end
	end

	-- Pass 1B: On OSI shards, when splitting a stack X, the server may keep serial X for the remaining stack in the container.
	if not remainingStackObjId and srcGridIdx > 0 then
		for i = 1, numItems do
			local entry = contents[i]
			if entry and entry.objectId and entry.objectId ~= 0 and tonumber(entry.gridIndex) == srcGridIdx then
				local ok = CheckItemMatchesTypeAndHue(entry.objectId)
				if ok then
					remainingStackObjId = entry.objectId
					targetGridIdx       = tonumber(entry.gridIndex) or srcGridIdx
					break
				end
			end
		end
	end
	if not remainingStackObjId and srcSlotNum > 0 and contents[srcSlotNum] then
		local entry = contents[srcSlotNum]
		if entry and entry.objectId and entry.objectId ~= 0 then
			local ok = CheckItemMatchesTypeAndHue(entry.objectId)
			if ok then
				remainingStackObjId = entry.objectId
				targetGridIdx       = tonumber(entry.gridIndex) or srcGridIdx
			end
		end
	end

	-- Pass 2: Only if nothing was found at srcGridIdx/srcSlotNum AND isSplit is true, look for exact remainder quantity
	if not remainingStackObjId and isSplit then
		local expectedRem = (splitSrc and splitSrc.maxAmount and splitSrc.dragAmount) and (splitSrc.maxAmount - splitSrc.dragAmount) or nil
		if expectedRem and expectedRem > 0 then
			for i = 1, numItems do
				local entry = contents[i]
				if entry and entry.objectId and entry.objectId ~= 0 then
					local ok, qty = CheckItemMatchesTypeAndHue(entry.objectId)
					if ok and qty == expectedRem then
						remainingStackObjId = entry.objectId
						targetGridIdx       = tonumber(entry.gridIndex) or srcGridIdx
						break
					end
				end
			end
		end
	end

	if not remainingStackObjId or remainingStackObjId == 0 then
		return false
	end

	-- Register the stackable item action on the Hotbar slot and merge the split item back into remainingStackObjId!
	local actType = SystemData.UserAction.TYPE_USE_OBJECTTYPE
	local actId   = (itemType * 65536) + (itemHueId % 65536)
	if actId >= 2147483648 then
		actId = actId - 4294967296
	end
	HotbarCreateNewAction(actType, actId, itemType, hotbarId, slot)

	if DragWindow then
		if DragWindow.LastDraggedItem and splitSrc and splitSrc.maxAmount then
			DragWindow.LastDraggedItem.amount = splitSrc.maxAmount
		end
		if Interface and Interface.TimeSinceLogin then
			DragWindow.LastSplitTimestamp = Interface.TimeSinceLogin
		end
		DragWindow.SplitDragSource  = nil
		DragWindow.PendingSplitInfo = nil
	end
	if ContainerWindow then
		ContainerWindow.LastDraggedSource = nil
		local now = (Interface and Interface.TimeSinceLogin) or 0
		ContainerWindow.PendingSplitRefresh = {
			containerId = srcCid,
			objectId    = remainingStackObjId,
			checksLeft  = 4,
			nextCheckAt = now + 0.10,
		}
	end

	local dropGrid = (ContainerWindow and ContainerWindow.ViewModes and ContainerWindow.ViewModes[srcCid] == "Grid") and (targetGridIdx or 0) or 0
	DragSlotDropObjectToObjectAtIndex(remainingStackObjId, dropGrid)
	return true, remainingStackObjId
end

function Hotbar.ItemLButtonUp(flags)
	local hotbarId = WindowGetId(WindowUtils.GetActiveDialog())
	local slot = WindowGetId(SystemData.ActiveWindow.name)
	local barName = "Hotbar" .. tostring(hotbarId)

	-- BUG-237: Finalize active Shift+Drag group move cleanly and never misfire slot action/drop
	if Hotbar.GroupMoveState then
		Hotbar.EndGroupMove(false)
		Hotbar.CurrentUseHotbar = nil
		Hotbar.CurrentUseSlot = nil
		return
	end
	if WindowGetMoving(barName) then
		WindowSetMoving(barName, false)
		Hotbar.SaveHotbarPosition(barName, false)
		Hotbar.CurrentUseHotbar = nil
		Hotbar.CurrentUseSlot = nil
		return
	end

	if SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE then
		local existingActionId = UserActionGetId(hotbarId, slot, 0)
		if SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM and existingActionId == 5015 then
			DragSlotDropObjectToObject(WindowData.PlayerStatus.PlayerId)
			return
		end

		local draggedObjId   = 0
		local draggedObjType = 0
		local draggedHueId   = 0
		if SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
			draggedObjId = tonumber(SystemData.DragItem.itemId)
				or (DragWindow and DragWindow.LastDraggedItem and tonumber(DragWindow.LastDraggedItem.itemId))
				or 0
			draggedObjType = tonumber(SystemData.DragItem.itemType)
				or (DragWindow and DragWindow.LastDraggedItem and tonumber(DragWindow.LastDraggedItem.objectType))
				or 0
			draggedHueId = tonumber(SystemData.DragItem.itemHueId)
				or (DragWindow and DragWindow.LastDraggedItem and tonumber(DragWindow.LastDraggedItem.hueId))
				or 0
		end

		local dropSuccess, splitRemainId = Hotbar.TryDropSplitItemToHotbar(hotbarId, slot)
		if splitRemainId and splitRemainId > 0 then
			draggedObjId = splitRemainId
		end
		if not dropSuccess then
			dropSuccess = DragSlotDropAction(hotbarId, slot, 0)
		end
		if DragWindow then
			DragWindow.SplitDragSource  = nil
			DragWindow.PendingSplitInfo = nil
		end
		if ContainerWindow then
			ContainerWindow.LastDraggedSource = nil
		end
		if dropSuccess then
			Hotbar.ClearHotbarItem(hotbarId, slot, true)
			local slotWindow = "Hotbar" .. hotbarId .. "Button" .. slot
			if HotbarSystem and HotbarSystem.ClearSlotItemMeta then
				HotbarSystem.ClearSlotItemMeta(slotWindow)
			end
			if HotbarSystem and HotbarSystem.SetSlotPreferredObjectId then
				HotbarSystem.SetSlotPreferredObjectId(slotWindow, draggedObjId)
			end
			if HotbarSystem and HotbarSystem.SetSlotItemMeta and (draggedObjType > 0 or draggedHueId > 0) then
				HotbarSystem.SetSlotItemMeta(slotWindow, draggedObjType, draggedHueId, nil, nil)
			end
			if DoesWindowNameExist(slotWindow .. "BandageTime") then
				LabelSetText(slotWindow .. "BandageTime", L"")
			end

			local actionType = UserActionGetType(hotbarId, slot, 0)
			local actionId = UserActionGetId(hotbarId, slot, 0)

			Hotbar.SetHotbarItem(hotbarId, slot)

			local notarget = false
			if actionType == SystemData.UserAction.TYPE_SPELL and SpellsInfo and SpellsInfo.SpellsData then
				for _, value in pairs(SpellsInfo.SpellsData) do
					if value.id == actionId then
						notarget = value.notarget
						break
					end
				end
			end
			if notarget then
				UserActionSetTargetType(hotbarId, slot, 0, SystemData.Hotbar.TargetType.TARGETTYPE_CURSOR)
				HotbarSystem.UpdateTargetTypeIndicator(slotWindow, hotbarId, slot, 0)
			end

			if ActionsWindow and ActionsWindow.isAction and ActionsWindow.isAction(actionType) then
				if ActionsWindow.CustomEdit and ActionsWindow.CustomEdit(actionId, actionType) then
					if actionId == 5207 and Actions and Actions.TargetType then
						Actions.ActionEditRequest = { ActionId = actionId, HotbarId = hotbarId, ItemIndex = slot, SubIndex = 0 }
						Actions.TargetType()
					elseif actionId >= 5500 and actionId < 5600 and Actions and Actions.TargetPetball then
						Actions.ActionEditRequest = { ActionId = actionId, HotbarId = hotbarId, ItemIndex = slot, SubIndex = 0 }
						Actions.TargetPetball()
					elseif ((actionId >= 5600 and actionId < 5700) or (actionId >= 5800 and actionId < 5900) or actionId == 5156 or actionId == 5736) and Actions and Actions.TargetMount then
						Actions.ActionEditRequest = { ActionId = actionId, HotbarId = hotbarId, ItemIndex = slot, SubIndex = 0 }
						Actions.TargetMount()
					else
						local dropActionData = (ActionsWindow.GetActionDataForID and ActionsWindow.GetActionDataForID(actionId))
							or (ActionsWindow.ActionData and ActionsWindow.ActionData[actionId])
						if dropActionData and dropActionData.callback then
							UserActionSpeechSetText(hotbarId, slot, 0, dropActionData.callback)
							local cIcon = tonumber(dropActionData.iconId) or 0
							if cIcon > 0 and UserActionSetIconId then
								pcall(UserActionSetIconId, hotbarId, slot, 0, cIcon)
								Hotbar.SetHotbarItem(hotbarId, slot)
							end
							if Artemis and Artemis.SmartTarget and Artemis.SmartTarget.OnActionDroppedToSlot then
								Artemis.SmartTarget.OnActionDroppedToSlot(hotbarId, slot, 0, actionId)
							end
							if Artemis and Artemis.ArcaneEquip and Artemis.ArcaneEquip.OnActionDroppedToSlot then
								Artemis.ArcaneEquip.OnActionDroppedToSlot(hotbarId, slot, 0, actionId)
							end
							if actionId == 5769 and HotbarSystem and HotbarSystem.EnsureWwaRunnerOnSlot then
								HotbarSystem.EnsureWwaRunnerOnSlot(hotbarId, slot)
							elseif (actionId == 5766 or actionId == 5767 or actionId == 5768) and HotbarSystem and HotbarSystem.EnsureNinjaRunnerOnSlot then
								HotbarSystem.EnsureNinjaRunnerOnSlot(hotbarId, slot, actionId)
							end
						end
					end
				elseif ActionEditWindow and ActionEditWindow.OpenEditWindow then
					ActionEditWindow.OpenEditWindow(actionType, slotWindow, hotbarId, slot, 0)
				end
			elseif ActionEditWindow and ActionEditWindow.OpenEditWindow then
				ActionEditWindow.OpenEditWindow(actionType, slotWindow, hotbarId, slot, 0)
			end
		end
	elseif slot then
		Hotbar.UseSlot(hotbarId, slot)
	end
end

function Hotbar.ItemMouseOver()
	local this = SystemData.ActiveWindow.name
	local slot = WindowGetId(this)
	local hotbarId = WindowGetId(WindowUtils.GetActiveDialog())
	local windowName = "Hotbar" .. hotbarId
	Hotbar.ShowBar(windowName)

	local actionType = SystemData.UserAction.TYPE_NONE
	local itemIndex = slot
	local bindingText = L""
	if SystemData.Hotbar[hotbarId] and SystemData.Hotbar[hotbarId].Bindings and SystemData.Hotbar[hotbarId].Bindings[slot] ~= L"" then
		bindingText = GetStringFromTid(Hotbar.TID_BINDING) .. L" " .. SystemData.Hotbar[hotbarId].Bindings[slot]
	end

	local targetText = L""
	local idC = UserActionGetId(hotbarId, itemIndex, 0)
	local notarget = false
	if UserActionGetType(hotbarId, itemIndex, 0) == SystemData.UserAction.TYPE_SPELL and SpellsInfo and SpellsInfo.SpellsData then
		for _, value in pairs(SpellsInfo.SpellsData) do
			if value.id == idC then
				notarget = value.notarget
				break
			end
		end
	elseif UserActionGetType(hotbarId, itemIndex, 0) == SystemData.UserAction.TYPE_SKILL
		and (idC == 46 or idC == 32 or idC == 56 or idC == 38 or idC == 21 or idC == 47) then
		notarget = true
	end

	local hasTgtSupport = (HotbarSystem and HotbarSystem.HasTargetTypeSupport)
		and HotbarSystem.HasTargetTypeSupport(hotbarId, itemIndex, 0)
		or UserActionHasTargetType(hotbarId, itemIndex, 0)
	if hasTgtSupport and SystemData.Settings.GameOptions.legacyTargeting == false and not notarget then
		local targetType = (HotbarSystem and HotbarSystem.GetEffectiveTargetType)
			and HotbarSystem.GetEffectiveTargetType(hotbarId, itemIndex, 0)
			or UserActionGetTargetType(hotbarId, itemIndex, 0)
		targetText = GetStringFromTid(Hotbar.TID_TARGET)
		if targetType == SystemData.Hotbar.TargetType.TARGETTYPE_SELF then
			targetText = targetText .. L" " .. GetStringFromTid(HotbarSystem.TID_SELF)
		elseif targetType == SystemData.Hotbar.TargetType.TARGETTYPE_CURRENT then
			targetText = targetText .. L" " .. GetStringFromTid(HotbarSystem.TID_CURRENT)
		elseif targetType == SystemData.Hotbar.TargetType.TARGETTYPE_CURSOR then
			targetText = targetText .. L" " .. GetStringFromTid(HotbarSystem.TID_CURSOR)
		elseif targetType == SystemData.Hotbar.TargetType.TARGETTYPE_OBJECT_ID then
			targetText = targetText .. L" " .. GetStringFromTid(HotbarSystem.TID_OBJECT_ID)
		else
			targetText = L""
		end
	end

	if HotbarHasItem(hotbarId, itemIndex) then
		actionType = UserActionGetType(hotbarId, itemIndex, 0)
		local actionId = UserActionGetId(hotbarId, itemIndex, 0)
		if actionType == SystemData.UserAction.TYPE_MACRO_REFERENCE then
			local macroIndex = MacroSystemGetMacroIndexById(actionId)
			actionType = SystemData.UserAction.TYPE_MACRO
			hotbarId   = SystemData.MacroSystem.STATIC_MACRO_ID
			itemIndex  = macroIndex
		end
		-- BUG-287: Guard legacy Smart Vendor Search slots (old Action ID 5752) against OneOnReferee (5752) tooltip hijack
		local isLegacyVendorSearch5752 = (actionId == 5752
			and Artemis and Artemis.VendorSearch and Artemis.VendorSearch.IsVendorSearchSlot
			and Artemis.VendorSearch.IsVendorSearchSlot(hotbarId, itemIndex, 0))
		if actionId == 5704 and Artemis and Artemis.AFK and Artemis.AFK.ShowSlotTooltip then
			Artemis.AFK.ShowSlotTooltip(windowName, this, bindingText)
		elseif Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.ShowSlotTooltip
			and (actionId == 5750 or (Artemis.TreasureHuntNavi.IsTreasureHuntSlot and Artemis.TreasureHuntNavi.IsTreasureHuntSlot(hotbarId, itemIndex, 0))) then
			Artemis.TreasureHuntNavi.ShowSlotTooltip(windowName, this, bindingText)
		elseif (actionId == 5751 or (actionId == 5752 and not isLegacyVendorSearch5752)) and Artemis and Artemis.OneOnReferee and Artemis.OneOnReferee.ShowSlotTooltip then
			Artemis.OneOnReferee.ShowSlotTooltip(windowName, this, bindingText, actionId)
		elseif HotbarSystem and HotbarSystem.ShowWwaRunnerTooltip
			and HotbarSystem.ShowWwaRunnerTooltip(windowName, this, hotbarId, itemIndex, bindingText) then
			-- Handled by WWA_Auto runner tooltip
		elseif HotbarSystem and HotbarSystem.ShowNinjaRunnerTooltip
			and HotbarSystem.ShowNinjaRunnerTooltip(windowName, this, hotbarId, itemIndex, bindingText) then
			-- Handled by NinjaRange_Auto / Fukiya_Auto / ShurikenBelt_Auto runner tooltip
		elseif Artemis and Artemis.ArcaneEquip and Artemis.ArcaneEquip.ShowSlotTooltip
			and Artemis.ArcaneEquip.ShowSlotTooltip(windowName, this, hotbarId, itemIndex, bindingText) then
			-- Handled by ArcaneEquip rich tooltip (Plan-C hover panel)
		elseif Artemis and Artemis.EquipPreviewTooltip and Artemis.EquipPreviewTooltip.TryShowForHotbarSlot
			and Artemis.EquipPreviewTooltip.TryShowForHotbarSlot(windowName, this, hotbarId, itemIndex, bindingText) then
			-- Handled by BUG-593 Plan-C rich equip preview hover panel (Equip Items & Equip-bearing Macros)
		elseif Artemis and Artemis.SmartTarget and Artemis.SmartTarget.ShowSlotTooltip
			and Artemis.SmartTarget.ShowSlotTooltip(windowName, this, hotbarId, itemIndex, bindingText) then
			-- Handled by SmartTarget rich tooltip
		elseif ItemProperties and ItemProperties.SetActiveItem then
			-- BUG-013: ItemPropertiesBridge subtracts 1 for TYPE_SKILL to avoid colliding with CurrentHover == 0 sentinel (Alchemy = 0)
			local propItemId = isLegacyVendorSearch5752 and (Artemis.VendorSearch.ACTION_ID or 5755) or actionId
			if actionType == SystemData.UserAction.TYPE_SKILL then
				propItemId = (tonumber(actionId) or 0) + 1
			end
			local itemData = {
				windowName  = windowName,
				itemId      = propItemId,
				itemType    = WindowData.ItemProperties.TYPE_ACTION,
				actionType  = actionType,
				detail      = ItemProperties.DETAIL_SHORT,
				itemLoc     = { hotbarId = hotbarId, itemIndex = itemIndex },
				binding     = bindingText,
				myTarget    = targetText,
			}
			ItemProperties.SetActiveItem(itemData)
		end
	elseif bindingText ~= L"" then
		Tooltips.CreateTextOnlyTooltip(this, bindingText)
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function Hotbar.ItemMouseOverEnd()
	local activeName = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if activeName and string.find(activeName, "ResizeButton", 1, true) then
		if DoesWindowNameExist(activeName .. "Border") then
			WindowSetTintColor(activeName .. "Border", 78, 88, 104)
			WindowSetAlpha(activeName .. "Border", 0.85)
		end
		if DoesWindowNameExist(activeName .. "Diag1") then
			WindowSetTintColor(activeName .. "Diag1", 100, 116, 139)
		end
		if DoesWindowNameExist(activeName .. "Diag2") then
			WindowSetTintColor(activeName .. "Diag2", 100, 116, 139)
		end
	end
	local windowName = WindowUtils.GetActiveDialog()
	if not Hotbar.InMovement[windowName] then
		Hotbar.HideBar(windowName)
	end
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	end
	if Artemis and Artemis.EquipPreviewTooltip and Artemis.EquipPreviewTooltip.Hide then
		Artemis.EquipPreviewTooltip.Hide()
	end
end

function Hotbar.ItemRButtonUp()
	local hotbarId = WindowGetId(WindowUtils.GetActiveDialog())
	local slot = WindowGetId(SystemData.ActiveWindow.name)
	local slotWindow = "Hotbar" .. hotbarId .. "Button" .. slot
	local param = { HotbarId = hotbarId, ItemIndex = slot, SubIndex = 0, SlotWindow = slotWindow }
	local W = (Artemis and Artemis.W) or StringToWString

	ContextMenu.CleanUp()

	-- 0. Artemis Hide-Safe AFK (Action 5704) & Player Stats (TYPE_PLAYER_STATS) dedicated options
	if HotbarHasItem(hotbarId, slot) then
		local actionType = UserActionGetType(hotbarId, slot, 0)
		local actionId = UserActionGetId(hotbarId, slot, 0)
		-- BUG-287: Guard legacy Smart Vendor Search slots (old Action ID 5752) against OneOnReferee (5752) context menu hijack
		local isLegacyVendorSearch5752 = (actionId == 5752
			and Artemis and Artemis.VendorSearch and Artemis.VendorSearch.IsVendorSearchSlot
			and Artemis.VendorSearch.IsVendorSearchSlot(hotbarId, slot, 0))
		if Artemis and Artemis.AutoTarget and Artemis.AutoTarget.IsAutoTargetSlot and Artemis.AutoTarget.IsAutoTargetSlot(hotbarId, slot, 0) and Artemis.AutoTarget.AppendSlotContextMenu then
			Artemis.AutoTarget.AppendSlotContextMenu(param)
		elseif actionId == 5704 and Artemis and Artemis.AFK and Artemis.AFK.AppendSlotContextMenu then
			Artemis.AFK.AppendSlotContextMenu(param)
		elseif actionId == 5705 and Artemis and Artemis.Entertainment and Artemis.Entertainment.AppendSlotContextMenu then
			Artemis.Entertainment.AppendSlotContextMenu(param)
		elseif Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.AppendSlotContextMenu
			and (actionId == 5750 or (Artemis.TreasureHuntNavi.IsTreasureHuntSlot and Artemis.TreasureHuntNavi.IsTreasureHuntSlot(hotbarId, slot, 0))) then
			Artemis.TreasureHuntNavi.AppendSlotContextMenu(param)
		elseif (actionId == 5751 or (actionId == 5752 and not isLegacyVendorSearch5752)) and Artemis and Artemis.OneOnReferee and Artemis.OneOnReferee.AppendSlotContextMenu then
			Artemis.OneOnReferee.AppendSlotContextMenu(param, actionId)
		elseif actionId >= 5706 and actionId <= 5710 and Artemis and Artemis.Agents and Artemis.Agents.AppendSlotContextMenu then
			-- BUG-399: 旧他UI（Onion）の 5706 = EquipInspector.StartTarget() 等がスロットに書き込まれている場合は
			-- Agents 右クリックメニューで乗っ取らないよう speech テキストを検証する（未初期化の空テキストは許可）
			local allowAgentMenu = true
			if UserActionSpeechGetText then
				local okSp, spW = pcall(UserActionSpeechGetText, hotbarId, slot, 0)
				if okSp and spW and spW ~= L"" then
					local spLow = string.lower(tostring(spW))
					if not string.find(spLow, "artemis.agents.", 1, true) then
						allowAgentMenu = false
					end
				end
			end
			if allowAgentMenu then
				Artemis.Agents.AppendSlotContextMenu(actionId, param)
			end
		elseif Artemis and Artemis.ArcaneEquip and Artemis.ArcaneEquip.IsArcaneEquipSlot
			and Artemis.ArcaneEquip.IsArcaneEquipSlot(hotbarId, slot, 0)
			and Artemis.ArcaneEquip.AppendSlotContextMenu then
			Artemis.ArcaneEquip.AppendSlotContextMenu(param)
		elseif Artemis and Artemis.SmartTarget and Artemis.SmartTarget.IsFilterableSlot
			and Artemis.SmartTarget.IsFilterableSlot(hotbarId, slot, 0)
			and Artemis.SmartTarget.AppendSlotContextMenu then
			Artemis.SmartTarget.AppendSlotContextMenu(param)
		elseif actionType == SystemData.UserAction.TYPE_BANDAGE_SELF or actionType == SystemData.UserAction.TYPE_BANDAGE_SELECTED_TARGET then
			local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
			local convLabel = isEn
				and "★ Convert to First Aid Belt Edition (Hotkey Ready)"
				or "★ 応急処置ベルト対応版に変換（キーボード対応）"
			local convCode = (actionType == SystemData.UserAction.TYPE_BANDAGE_SELF)
				and "artemis_hb_convert_belt_bandage_self"
				or "artemis_hb_convert_belt_bandage_target"
			ContextMenu.CreateLuaContextMenuItemWithString(W(convLabel), 0, convCode, param, false)
		elseif actionType == SystemData.UserAction.TYPE_PLAYER_STATS then
			ContextMenu.CreateLuaContextMenuItemWithString(
				W("★ キャラクターメニューを開く (忠誠度・保険・ベンダー検索等)"),
				0, "artemis_hb_open_player_menu", param, false
			)
		end
		if Artemis and Artemis.FieldEffect and Artemis.FieldEffect.AppendSlotContextMenu then
			Artemis.FieldEffect.AppendSlotContextMenu(actionType, actionId, param)
		end
		-- BUG-617: Per-slot Current Target <-> Cursor toggle for Poison Fukiya (5767) & Poison Shuriken Belt (5768)
		local ninjaAid = HotbarSystem and HotbarSystem.GetNinjaRunnerActionId and HotbarSystem.GetNinjaRunnerActionId(hotbarId, slot, 0) or nil
		if ninjaAid == 5767 or ninjaAid == 5768 then
			local curNinjaMode = (HotbarSystem.GetNinjaRunnerTargetMode and HotbarSystem.GetNinjaRunnerTargetMode(hotbarId, slot, 0)) or "current"
			ContextMenu.CreateLuaContextMenuItemWithString(
				W("ターゲット設定: 現在のターゲット"),
				0, "artemis_ninja_tgt_current", param, (curNinjaMode == "current")
			)
			ContextMenu.CreateLuaContextMenuItemWithString(
				W("ターゲット設定: カーソル"),
				0, "artemis_ninja_tgt_cursor", param, (curNinjaMode == "cursor")
			)
		end
	end

	-- 1. Slot-specific UserAction options first (Clear Item / Target Type / Macro Repeat / Edit)
	if HotbarHasItem(hotbarId, slot) then
		HotbarSystem.CreateUserActionContextMenuOptions(hotbarId, slot, 0, slotWindow)
	end

	-- 2. Assign / Unbind Hotkey
	ContextMenu.CreateLuaContextMenuItem(HotbarSystem.TID_ASSIGN_HOTKEY, 0, HotbarSystem.ContextReturnCodes.ASSIGN_KEY, param)
	local curBind = SystemData.Hotbar[hotbarId] and SystemData.Hotbar[hotbarId].Bindings and SystemData.Hotbar[hotbarId].Bindings[slot]
	if curBind and curBind ~= L"" then
		ContextMenu.CreateLuaContextMenuItemWithString(W("キー割り当てを解除"), 0, "artemis_hb_unbind_key", param, false)
	end

	-- 3. Lock / Unlock Hotbar (BUG-190: nil-safe for orphaned windows)
	local hbData = SystemData and SystemData.Hotbar and SystemData.Hotbar[hotbarId]
	if hbData and hbData.Locked then
		ContextMenu.CreateLuaContextMenuItem(HotbarSystem.TID_UNLOCK_HOTBAR, 0, HotbarSystem.ContextReturnCodes.LOCK_HOTBAR, param)
	else
		ContextMenu.CreateLuaContextMenuItem(HotbarSystem.TID_LOCK_HOTBAR, 0, HotbarSystem.ContextReturnCodes.LOCK_HOTBAR, param)
	end

	-- 4. New / Destroy Hotbar (Hotbar1 is the permanent default bar and cannot be destroyed)
	ContextMenu.CreateLuaContextMenuItem(HotbarSystem.TID_NEW_HOTBAR, 0, HotbarSystem.ContextReturnCodes.NEW_HOTBAR, param)
	if hotbarId ~= HotbarSystem.STATIC_HOTBAR_ID then
		ContextMenu.CreateLuaContextMenuItem(HotbarSystem.TID_DESTROY_HOTBAR, 0, HotbarSystem.ContextReturnCodes.DESTROY_HOTBAR, param)
	end

	-- 5. Artemis Scale & Layout Submenus
	local curSc = math.floor(((WindowGetScale("Hotbar" .. hotbarId) or 1.0) * 100) + 0.5)
	local scaleSub = {
		{ str = W("70%"),  flags = 0, returnCode = "artemis_hb_scale_70",  param = param, pressed = (curSc == 70)  },
		{ str = W("75%"),  flags = 0, returnCode = "artemis_hb_scale_75",  param = param, pressed = (curSc == 75)  },
		{ str = W("80%"),  flags = 0, returnCode = "artemis_hb_scale_80",  param = param, pressed = (curSc == 80)  },
		{ str = W("85%"),  flags = 0, returnCode = "artemis_hb_scale_85",  param = param, pressed = (curSc == 85)  },
		{ str = W("90%"),  flags = 0, returnCode = "artemis_hb_scale_90",  param = param, pressed = (curSc == 90)  },
		{ str = W("95%"),  flags = 0, returnCode = "artemis_hb_scale_95",  param = param, pressed = (curSc == 95)  },
		{ str = W("100% (標準 44px)"), flags = 0, returnCode = "artemis_hb_scale_100", param = param, pressed = (curSc == 100) },
		{ str = W("110%"), flags = 0, returnCode = "artemis_hb_scale_110", param = param, pressed = (curSc == 110) },
		{ str = W("125%"), flags = 0, returnCode = "artemis_hb_scale_125", param = param, pressed = (curSc == 125) },
		{ str = W("この倍率を全ホットバーに適用"), flags = 0, returnCode = "artemis_hb_scale_all", param = param, pressed = false },
	}
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ ホットバー倍率 (" .. tostring(curSc) .. "%)"), 0, 0, param, false, scaleSub)

	local layoutSub = {
		{ str = W("横 12スロット"), flags = 0, returnCode = "artemis_hb_h_12", param = param, pressed = false },
		{ str = W("横 10スロット"), flags = 0, returnCode = "artemis_hb_h_10", param = param, pressed = false },
		{ str = W("横 8スロット"),  flags = 0, returnCode = "artemis_hb_h_8",  param = param, pressed = false },
		{ str = W("横 6スロット"),  flags = 0, returnCode = "artemis_hb_h_6",  param = param, pressed = false },
		{ str = W("横 4スロット"),  flags = 0, returnCode = "artemis_hb_h_4",  param = param, pressed = false },
		{ str = W("縦 12スロット"), flags = 0, returnCode = "artemis_hb_v_12", param = param, pressed = false },
		{ str = W("縦 10スロット"), flags = 0, returnCode = "artemis_hb_v_10", param = param, pressed = false },
		{ str = W("縦 8スロット"),  flags = 0, returnCode = "artemis_hb_v_8",  param = param, pressed = false },
		{ str = W("縦 6スロット"),  flags = 0, returnCode = "artemis_hb_v_6",  param = param, pressed = false },
		{ str = W("縦 4スロット"),  flags = 0, returnCode = "artemis_hb_v_4",  param = param, pressed = false },
	}
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ スロット数・向き変更"), 0, 0, param, false, layoutSub)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ クイックパレットを開く"), 0, "artemis_hb_open_panel", param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ 全ホットバーを非表示にする (キー動作・RG維持)"), 0, "artemis_hb_hide_all", param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ 全ホットバーを初期化 (全消去)"), 0, "artemis_hb_reset_all", param, false)

	ContextMenu.ActivateLuaContextMenu(Hotbar.ContextMenuCallback)
end

function Hotbar.ContextMenuCallback(returnCode, param)
	if Artemis and Artemis.FieldEffect and Artemis.FieldEffect.HandleContextMenuReturnCode and Artemis.FieldEffect.HandleContextMenuReturnCode(returnCode, param) then
		return
	end
	if Artemis and Artemis.AutoTarget and Artemis.AutoTarget.HandleContextMenuReturnCode and Artemis.AutoTarget.HandleContextMenuReturnCode(returnCode, param) then
		return
	end
	if Artemis and Artemis.AFK and Artemis.AFK.HandleContextMenuReturnCode and Artemis.AFK.HandleContextMenuReturnCode(returnCode, param) then
		return
	end
	if Artemis and Artemis.Entertainment and Artemis.Entertainment.HandleContextMenuReturnCode and Artemis.Entertainment.HandleContextMenuReturnCode(returnCode, param) then
		return
	end
	if Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.HandleContextMenuReturnCode and Artemis.TreasureHuntNavi.HandleContextMenuReturnCode(returnCode, param) then
		return
	end
	if Artemis and Artemis.OneOnReferee and Artemis.OneOnReferee.HandleContextMenuReturnCode and Artemis.OneOnReferee.HandleContextMenuReturnCode(returnCode, param) then
		return
	end
	if Artemis and Artemis.Agents and Artemis.Agents.HandleContextMenuReturnCode and Artemis.Agents.HandleContextMenuReturnCode(returnCode, param) then
		return
	end
	if Artemis and Artemis.ArcaneEquip and Artemis.ArcaneEquip.HandleContextMenuReturnCode and Artemis.ArcaneEquip.HandleContextMenuReturnCode(returnCode, param) then
		return
	end
	if Artemis and Artemis.SmartTarget and Artemis.SmartTarget.HandleContextMenuReturnCode and Artemis.SmartTarget.HandleContextMenuReturnCode(returnCode, param) then
		return
	end
	if type(returnCode) == "string" and param and param.HotbarId then
		local hid = param.HotbarId
		local HM = Artemis and Artemis.HotbarManager
		if returnCode == "artemis_ninja_tgt_current" or returnCode == "artemis_ninja_tgt_cursor" then
			local targetMode = (returnCode == "artemis_ninja_tgt_cursor") and "cursor" or "current"
			if HotbarSystem and HotbarSystem.SetNinjaRunnerTargetMode then
				HotbarSystem.SetNinjaRunnerTargetMode(hid, param.ItemIndex, targetMode)
			end
			return
		elseif returnCode == "artemis_hb_convert_belt_bandage_self" or returnCode == "artemis_hb_convert_belt_bandage_target" then
			local slotIdx = param.ItemIndex
			local targetActId = (returnCode == "artemis_hb_convert_belt_bandage_self") and 5760 or 5761
			local targetIconId = (targetActId == 5760) and 793 or 794
			local speechTxt = (targetActId == 5760)
				and L"script HotbarSystem.UseBandageSelf()"
				or L"script HotbarSystem.UseBandageTarget()"
			if slotIdx and UserActionSetAction and SystemData and SystemData.UserAction then
				pcall(UserActionSetAction, hid, slotIdx, 0, SystemData.UserAction.TYPE_SPEECH_USER_COMMAND, targetActId, targetIconId, 0)
				if UserActionSetIconId then
					pcall(UserActionSetIconId, hid, slotIdx, 0, targetIconId)
				end
				if UserActionSpeechSetText then
					pcall(UserActionSpeechSetText, hid, slotIdx, 0, speechTxt)
				end
				if Hotbar.ClearHotbarItem and Hotbar.SetHotbarItem then
					Hotbar.ClearHotbarItem(hid, slotIdx, true)
					Hotbar.SetHotbarItem(hid, slotIdx)
				end
				if WindowUtils and WindowUtils.ChatPrint then
					local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
					local msg = isEn
						and "[Artemis] Converted slot to First Aid Belt-compatible bandage action (hotkey preserved)."
						or "[Artemis] 応急処置ベルト対応版の包帯アクションへ変換しました（キー割り当て維持）。"
					WindowUtils.ChatPrint(W(msg), SystemData.ChatLogFilters.SYSTEM)
				end
			end
			return
		elseif returnCode == "artemis_hb_open_player_menu" then
			local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
			if pid > 0 then
				if ContextMenu and ContextMenu.RequestServerContextMenu then
					ContextMenu.RequestServerContextMenu(pid)
				elseif RequestContextMenu then
					RequestContextMenu(pid)
				end
			end
			return
		elseif returnCode == "artemis_hb_unbind_key" then
			if HotbarSystem and HotbarSystem.UnbindKey and param.ItemIndex then
				HotbarSystem.UnbindKey(hid, param.ItemIndex, SystemData.BindType.BINDTYPE_HOTBAR)
			end
			return
		elseif string.find(returnCode, "^artemis_hb_scale_") and returnCode ~= "artemis_hb_scale_all" then
			local pct = tonumber(string.sub(returnCode, 18))
			if pct and HM and HM.SetHotbarScale then
				HM.SetHotbarScale(hid, pct / 100.0)
			end
			return
		elseif returnCode == "artemis_hb_scale_all" then
			local curSc = WindowGetScale("Hotbar" .. hid) or 1.0
			if HM and HM.SetAllHotbarsScale then
				HM.SetAllHotbarsScale(curSc)
			end
			return
		elseif string.find(returnCode, "^artemis_hb_h_") then
			local slots = tonumber(string.sub(returnCode, 14))
			if slots and HM and HM.ApplyHotbarLayout then
				HM.ApplyHotbarLayout(hid, slots, false)
			end
			return
		elseif string.find(returnCode, "^artemis_hb_v_") then
			local slots = tonumber(string.sub(returnCode, 14))
			if slots and HM and HM.ApplyHotbarLayout then
				HM.ApplyHotbarLayout(hid, slots, true)
			end
			return
		elseif returnCode == "artemis_hb_open_panel" then
			if HM and HM.TogglePanel then
				HM.TogglePanel()
			end
			return
		elseif returnCode == "artemis_hb_hide_all" then
			if HotbarSystem and HotbarSystem.SetAllHotbarsHidden then
				HotbarSystem.SetAllHotbarsHidden(true)
			end
			return
		elseif returnCode == "artemis_hb_reset_all" then
			if HotbarSystem and HotbarSystem.ResetAllHotbarsToClean then
				HotbarSystem.ResetAllHotbarsToClean()
			end
			return
		end
	end

	if param ~= nil then
		local bHandled = HotbarSystem.ContextMenuCallback(returnCode, param)
		if bHandled == false then
			if returnCode == HotbarSystem.ContextReturnCodes.CLEAR_ITEM then
				local slotWin = param.SlotWindow or ("Hotbar" .. param.HotbarId .. "Button" .. param.ItemIndex)
				if HotbarSystem and HotbarSystem.ClearSlotItemMeta then
					HotbarSystem.ClearSlotItemMeta(slotWin)
				end
				HotbarSystem.ClearActionIcon(slotWin, param.HotbarId, param.ItemIndex, param.SubIndex or 0, true)
				HotbarClearItem(param.HotbarId, param.ItemIndex)
				if Artemis and Artemis.SmartTarget and Artemis.SmartTarget.CleanupOrphanedRunnerMacros then
					pcall(Artemis.SmartTarget.CleanupOrphanedRunnerMacros)
				end
				if Artemis and Artemis.ArcaneEquip and Artemis.ArcaneEquip.CleanupOrphanedRunnerMacros then
					pcall(Artemis.ArcaneEquip.CleanupOrphanedRunnerMacros)
				end
				if HotbarSystem and HotbarSystem.CleanupOrphanedWwaRunnerMacros then
					pcall(HotbarSystem.CleanupOrphanedWwaRunnerMacros)
				end
				if HotbarSystem and HotbarSystem.CleanupOrphanedNinjaRunnerMacros then
					pcall(HotbarSystem.CleanupOrphanedNinjaRunnerMacros)
				end
			elseif returnCode == HotbarSystem.ContextReturnCodes.ASSIGN_KEY then
				WindowClearAnchors("AssignHotkeyInfo")
				WindowAddAnchor("AssignHotkeyInfo", "topright", "Hotbar" .. param.HotbarId .. "Button" .. param.ItemIndex, "bottomleft", 0, -6)
				WindowSetShowing("AssignHotkeyInfo", true)
				Hotbar.RecordingSlot   = param.ItemIndex
				Hotbar.RecordingHotbar = param.HotbarId
				Hotbar.RecordingKey    = true
				BroadcastEvent(SystemData.Events.INTERFACE_RECORD_KEY)
			elseif returnCode == HotbarSystem.ContextReturnCodes.NEW_HOTBAR then
				HotbarSystem.SpawnNewHotbar()
			elseif returnCode == HotbarSystem.ContextReturnCodes.DESTROY_HOTBAR then
				if DialogManager and DialogManager.MakeTwoButtonDialog then
					local confirmText = (GetStringFromTid and GetStringFromTid(HotbarSystem.TID_DESTROY_CONFIRM)) or W("このホットバーを削除しますか？")
					local yesText     = (GetStringFromTid and GetStringFromTid(Hotbar.TID_YES)) or W("はい")
					local noText      = (GetStringFromTid and GetStringFromTid(Hotbar.TID_NO)) or W("いいえ")
					local okDlg = pcall(DialogManager.MakeTwoButtonDialog, confirmText, yesText, function() HotbarSystem.DestroyHotbar(param.HotbarId) end, noText)
					if not okDlg then
						HotbarSystem.DestroyHotbar(param.HotbarId)
					end
				else
					HotbarSystem.DestroyHotbar(param.HotbarId)
				end
			elseif returnCode == HotbarSystem.ContextReturnCodes.LOCK_HOTBAR then
				local curWindow = "Hotbar" .. param.HotbarId
				Interface.SaveBoolean(curWindow .. "LockWithHandle", false)
				local hbEntry = SystemData and SystemData.Hotbar and SystemData.Hotbar[param.HotbarId]
				if hbEntry then
					Hotbar.SetLocked(param.HotbarId, not hbEntry.Locked)
				end
			end
		end
	end
end

function Hotbar.CreateNew(null, text)
	if not text or text == L"" then return end
	local s = WStringToString(text)
	local xPos = string.find(s, "x") or string.find(s, "X")
	if xPos then
		local cols = math.max(1, math.min(12, tonumber(string.sub(s, 1, xPos - 1)) or 6))
		local rows = math.max(1, math.min(6,  tonumber(string.sub(s, xPos + 1)) or 2))
		local baseX, baseY = 400, 500
		for r = 1, rows do
			local newId = HotbarSystem.SpawnNewHotbar(nil, cols)
			if newId then
				local barName = "Hotbar" .. newId
				Hotbar.SetLocked(newId, false)
				local w = (cols * Hotbar.BUTTON_SIZE) + Hotbar.HANDLE_OFFSET
				local h = Hotbar.BUTTON_SIZE
				WindowSetDimensions(barName, w, h)
				Interface.SaveNumber(barName .. "SizeW", w)
				Interface.SaveNumber(barName .. "SizeH", h)
				Hotbar.OnResizeEnd(barName)
				local posX = baseX
				local posY = baseY + (r - 1) * Hotbar.BUTTON_SIZE
				WindowClearAnchors(barName)
				WindowSetOffsetFromParent(barName, posX, posY)
				Hotbar.SaveHotbarPosition(barName, false, posX, posY)
			end
		end
	else
		local slots = math.max(1, math.min(12, tonumber(s) or 12))
		HotbarSystem.SpawnNewHotbar(nil, slots)
	end
end

----------------------------------------------------------------
-- Hotkey Recording Callbacks
----------------------------------------------------------------
function Hotbar.KeyRecorded()
	if Hotbar.RecordingKey == true then
		Hotbar.RecordingKey = false
		WindowSetShowing("AssignHotkeyInfo", false)

		if SystemData.BindingConflictType ~= SystemData.BindType.BINDTYPE_NONE then
			local doReplace = function()
				HotbarSystem.ReplaceKey(
					SystemData.BindingConflictHotbarId, SystemData.BindingConflictItemIndex, SystemData.BindingConflictType,
					Hotbar.RecordingHotbar, Hotbar.RecordingSlot, SystemData.BindType.BINDTYPE_HOTBAR,
					SystemData.RecordedKey, SystemData.RecordedKeySmallDisplay
				)
			end
			if DialogManager and DialogManager.MakeTwoButtonDialog then
				local body = GetStringFromTid(Hotbar.TID_BINDING_CONFLICT_BODY) .. L"\n\n"
					.. HotbarSystem.GetKeyName(SystemData.BindingConflictHotbarId, SystemData.BindingConflictItemIndex, SystemData.BindingConflictType)
					.. L"\n\n" .. GetStringFromTid(Hotbar.TID_BINDING_CONFLICT_QUESTION)
				local yesText = (GetStringFromTid and GetStringFromTid(Hotbar.TID_YES)) or W("はい")
				local noText  = (GetStringFromTid and GetStringFromTid(Hotbar.TID_NO)) or W("いいえ")
				local okDlg = pcall(DialogManager.MakeTwoButtonDialog, body, yesText, doReplace, noText)
				if not okDlg then
					doReplace()
				end
			else
				doReplace()
			end
		else
			SystemData.Hotbar[Hotbar.RecordingHotbar].Bindings[Hotbar.RecordingSlot] = SystemData.RecordedKey
			SystemData.Hotbar[Hotbar.RecordingHotbar].BindingDisplayStrings[Hotbar.RecordingSlot] = SystemData.RecordedKeySmallDisplay
			HotbarUpdateBinding(Hotbar.RecordingHotbar, Hotbar.RecordingSlot, SystemData.RecordedKey)
			local element = "Hotbar" .. Hotbar.RecordingHotbar .. "Button" .. Hotbar.RecordingSlot
			HotbarSystem.UpdateBinding(element, SystemData.RecordedKeySmallDisplay, SystemData.RecordedKey)
		end
	end
end

function Hotbar.KeyCancelRecord()
	if Hotbar.RecordingKey == true then
		Hotbar.RecordingKey = false
		WindowSetShowing("AssignHotkeyInfo", false)
	end
end
