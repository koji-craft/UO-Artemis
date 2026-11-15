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

function Hotbar.UseSlot(hotbarId, slot)
	if HotbarHasItem(hotbarId, slot) then
		if UserActionGetType and UserActionGetId and SystemData and SystemData.UserAction then
			local actType = UserActionGetType(hotbarId, slot, 0)
			if actType == SystemData.UserAction.TYPE_USE_ITEM then
				local actId = UserActionGetId(hotbarId, slot, 0)
				if actId and actId ~= 0 and Interface then
					Interface.LastItem = actId
				end
			end
		end
		HotbarExecuteItem(hotbarId, slot)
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
		-- Default Hotbar1: Bottom-left of screen (horizontal 1x12)
		local defX = 40
		local defY = math.max(60, resY - barH - 36)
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

function Hotbar.SaveHotbarPosition(windowName, closing, explicitX, explicitY)
	if not windowName or type(windowName) ~= "string" then return end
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
		local ox, oy = WindowGetOffsetFromParent(windowName)
		local sx, sy = WindowGetScreenPosition(windowName)
		local _, _, scale = Hotbar.GetScreenBounds()
		ox = tonumber(ox)
		oy = tonumber(oy)
		sx = tonumber(sx)
		sy = tonumber(sy)
		if ox ~= nil and oy ~= nil and (ox ~= 0 or oy ~= 0) then
			x = math.floor(ox + 0.5)
			y = math.floor(oy + 0.5)
		elseif sx ~= nil and sy ~= nil and (sx ~= 0 or sy ~= 0) then
			x = math.floor((sx / scale) + 0.5)
			y = math.floor((sy / scale) + 0.5)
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
	local effW = math.floor((tonumber(barW) or 548) * barScale + 0.5)
	local effH = math.floor((tonumber(barH) or 44) * barScale + 0.5)

	x = tonumber(x) or 40
	y = tonumber(y) or math.max(60, resY - effH - 36)

	if x < 0 then
		x = 0
	elseif resX > effW and (x + effW > resX) then
		x = math.max(0, resX - effW)
	end

	if y < 0 then
		y = 0
	elseif resY > effH and (y + effH > resY) then
		y = math.max(0, resY - effH - 8)
	end

	return math.floor(x + 0.5), math.floor(y + 0.5)
end

function Hotbar.ResolveAndApplyPosition(hotbarId, normW, normH, isInit)
	local hotbar = "Hotbar" .. tostring(hotbarId)
	if not DoesWindowNameExist(hotbar) then return end

	local barScale = WindowGetScale(hotbar) or 1.0
	local x, y = nil, nil

	if isInit then
		local _, wpX, wpY = Hotbar.GetSavedWindowPositionEntry(hotbar)
		local uvX = Interface and Interface.LoadNumber and Interface.LoadNumber(hotbar .. "_ArtemisPosX", nil)
		local uvY = Interface and Interface.LoadNumber and Interface.LoadNumber(hotbar .. "_ArtemisPosY", nil)
		if wpX ~= nil and wpY ~= nil and not (wpX == 0 and wpY == 0 and uvX ~= nil and uvY ~= nil) then
			x, y = wpX, wpY
		elseif uvX ~= nil and uvY ~= nil then
			x, y = uvX, uvY
		else
			x, y = Hotbar.GetDefaultHotbarPosition(hotbarId, normW, normH)
		end
	else
		local ox, oy = WindowGetOffsetFromParent(hotbar)
		ox = tonumber(ox)
		oy = tonumber(oy)
		if ox ~= nil and oy ~= nil and (ox ~= 0 or oy ~= 0) then
			x, y = ox, oy
		elseif Hotbar.LastKnownPos[hotbar] then
			x, y = Hotbar.LastKnownPos[hotbar].x, Hotbar.LastKnownPos[hotbar].y
		else
			local _, wpX, wpY = Hotbar.GetSavedWindowPositionEntry(hotbar)
			if wpX ~= nil and wpY ~= nil then
				x, y = wpX, wpY
			else
				x, y = Hotbar.GetDefaultHotbarPosition(hotbarId, normW, normH)
			end
		end
	end

	x, y = Hotbar.ClampCoordinatesToScreen(x, y, normW, normH, barScale)
	WindowClearAnchors(hotbar)
	WindowSetOffsetFromParent(hotbar, x, y)
	Hotbar.SaveHotbarPosition(hotbar, false, x, y)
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

	-- Default Hotbar1 must never start collapsed/closed on login
	if tonumber(hotbarId) == (HotbarSystem and HotbarSystem.STATIC_HOTBAR_ID or 1) and Hotbar.IsInitializing[hotbar] then
		if Interface and Interface.SaveBoolean then
			Interface.SaveBoolean(hotbar .. "Closed", false)
			Interface.SaveBoolean(hotbar .. "Fade", false)
		end
	end

	local closed = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(hotbar .. "Closed", false)) == true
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

	local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local defGrip = T.WindowAccent or { r = 90, g = 145, b = 215 }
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
end

function Hotbar.UpdateHandleTextures(hotbarId, width, height)
	local hotbar = "Hotbar" .. hotbarId
	if not DoesWindowNameExist(hotbar) then return end
	local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local hBorder = T.HotbarHandleBorder or { r = 58, g = 90, b = 136, a = 0.96 }
	local hBg     = T.HotbarHandleBG     or { r = 16, g = 23, b = 36,  a = 0.94 }
	local nBorder = T.BtnNormalBorder    or { r = 75, g = 120, b = 180 }
	local nBg     = T.BtnNormalBG        or { r = 24, g = 36,  b = 56  }
	local pBorder = T.BtnPrimaryBorder   or { r = 100, g = 181, b = 246 }
	local pBg     = T.BtnPrimaryBG       or { r = 34,  g = 62,  b = 98  }
	local accent  = T.WindowAccent       or { r = 100, g = 181, b = 246 }

	-- 1. Style Horizontal & Vertical Handle Frames
	for _, hPrefix in ipairs({ hotbar .. "HorizHandle", hotbar .. "VertHandle" }) do
		if DoesWindowNameExist(hPrefix .. "Border") then
			WindowSetTintColor(hPrefix .. "Border", hBorder.r, hBorder.g, hBorder.b)
			WindowSetAlpha(hPrefix .. "Border", hBorder.a or 0.96)
		end
		if DoesWindowNameExist(hPrefix .. "Bg") then
			WindowSetTintColor(hPrefix .. "Bg", hBg.r, hBg.g, hBg.b)
			WindowSetAlpha(hPrefix .. "Bg", hBg.a or 0.94)
		end
	end

	-- 2. Style Collapse / Expand Micro-Buttons
	for _, mPrefix in ipairs({ hotbar .. "MinimizeButtonH", hotbar .. "MinimizeButtonV" }) do
		if DoesWindowNameExist(mPrefix .. "Border") then WindowSetTintColor(mPrefix .. "Border", nBorder.r, nBorder.g, nBorder.b) end
		if DoesWindowNameExist(mPrefix .. "Bg")     then WindowSetTintColor(mPrefix .. "Bg", nBg.r, nBg.g, nBg.b) end
		if DoesWindowNameExist(mPrefix .. "Bar")    then WindowSetTintColor(mPrefix .. "Bar", accent.r, accent.g, accent.b) end
	end
	for _, xPrefix in ipairs({ hotbar .. "MaximizeButtonH", hotbar .. "MaximizeButtonV" }) do
		if DoesWindowNameExist(xPrefix .. "Border") then WindowSetTintColor(xPrefix .. "Border", pBorder.r, pBorder.g, pBorder.b) end
		if DoesWindowNameExist(xPrefix .. "Bg")     then WindowSetTintColor(xPrefix .. "Bg", pBg.r, pBg.g, pBg.b) end
		if DoesWindowNameExist(xPrefix .. "Bar")    then WindowSetTintColor(xPrefix .. "Bar", accent.r, accent.g, accent.b) end
	end

	-- 3. Style Resize Grip
	if DoesWindowNameExist(hotbar .. "ResizeButtonBorder") then
		WindowSetTintColor(hotbar .. "ResizeButtonBorder", pBorder.r, pBorder.g, pBorder.b)
	end
	if DoesWindowNameExist(hotbar .. "ResizeButtonBg") then
		WindowSetTintColor(hotbar .. "ResizeButtonBg", pBg.r, pBg.g, pBg.b)
	end

	-- 4. Position & Style Lock Micro-Button
	if width >= height then
		if DoesWindowNameExist(hotbar .. "Lock") and DoesWindowNameExist(hotbar .. "HorizHandle") then
			WindowClearAnchors(hotbar .. "Lock")
			WindowAddAnchor(hotbar .. "Lock", "bottomleft", hotbar .. "HorizHandle", "bottomleft", 2, -2)
		end
	else
		if DoesWindowNameExist(hotbar .. "Lock") and DoesWindowNameExist(hotbar .. "VertHandle") then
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
			WindowSetTintColor(hotbar .. "LockDot", 255, 200, 70)
		else
			WindowSetTintColor(hotbar .. "LockDot", accent.r, accent.g, accent.b)
		end
	end
	if DoesWindowNameExist(hotbar .. "LockBorder") then
		if lockWithHandle or isLocked then
			WindowSetTintColor(hotbar .. "LockBorder", 230, 175, 55)
		else
			WindowSetTintColor(hotbar .. "LockBorder", nBorder.r, nBorder.g, nBorder.b)
		end
	end
end

function Hotbar.Shutdown()
	local this = SystemData.ActiveWindow.name
	local hotbarId = WindowGetId(this)
	if SnapUtils and SnapUtils.SnappableWindows then
		SnapUtils.SnappableWindows[this] = nil
	end
	for slot = 1, Hotbar.NUM_BUTTONS do
		Hotbar.ClearHotbarItem(hotbarId, slot, true)
	end
	if ItemProperties and ItemProperties.GetCurrentWindow and ItemProperties.GetCurrentWindow() == "Hotbar" .. hotbarId then
		ItemProperties.ClearMouseOverItem()
	end
	Hotbar.SaveHotbarPosition(this, true)
end

function Hotbar.SetLocked(hotbarId, locked)
	local curWindow = "Hotbar" .. hotbarId
	if SystemData and SystemData.Hotbar and SystemData.Hotbar[hotbarId] then
		SystemData.Hotbar[hotbarId].Locked = locked
	end
	Hotbar.OnResizeEnd(curWindow)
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

function Hotbar.IsShrunken(hotbarId, curWindow)
	if not hotbarId then
		hotbarId = WindowGetId(curWindow)
	end
	if not curWindow then
		curWindow = "Hotbar" .. hotbarId
	end
	local locked = (SystemData and SystemData.Hotbar and SystemData.Hotbar[hotbarId] and SystemData.Hotbar[hotbarId].Locked) == true
	local lockWithHandle = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(curWindow .. "LockWithHandle", false)) == true
	if not locked or lockWithHandle then
		local width, height = WindowGetDimensions(curWindow)
		if (width == Hotbar.HANDLE_OFFSET and height == Hotbar.BUTTON_SIZE)
			or (width == Hotbar.BUTTON_SIZE and height == Hotbar.HANDLE_OFFSET) then
			return true
		end
	end
	return false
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
function Hotbar.FindHotbarGroup(curWindow)
	local group = {}
	group[curWindow] = true
	if not DoesWindowNameExist(curWindow) then return group, 1 end

	local added = true
	while added do
		added = false
		for hbar, _ in pairs(group) do
			if DoesWindowNameExist(hbar) then
				local x0, y0 = WindowGetScreenPosition(hbar)
				local w0, h0 = WindowGetDimensions(hbar)
				local s0 = WindowGetScale(hbar) or 1.0
				local r0 = x0 + (w0 * s0)
				local b0 = y0 + (h0 * s0)

				if SystemData and SystemData.Hotbar and SystemData.Hotbar.HotbarIds then
					for _, id in pairs(SystemData.Hotbar.HotbarIds) do
						local other = "Hotbar" .. tostring(id)
						if not group[other] and DoesWindowNameExist(other) and WindowGetShowing(other) then
							local x1, y1 = WindowGetScreenPosition(other)
							local w1, h1 = WindowGetDimensions(other)
							local s1 = WindowGetScale(other) or 1.0
							local r1 = x1 + (w1 * s1)
							local b1 = y1 + (h1 * s1)

							local horizTouch = (math.abs(r0 - x1) <= 6 or math.abs(r1 - x0) <= 6 or (x0 <= r1 and r0 >= x1))
							local vertTouch  = (math.abs(b0 - y1) <= 6 or math.abs(b1 - y0) <= 6 or (y0 <= b1 and b0 >= y1))
							local edgeTouch  = (math.abs(r0 - x1) <= 6 and vertTouch)
								or (math.abs(r1 - x0) <= 6 and vertTouch)
								or (math.abs(b0 - y1) <= 6 and horizTouch)
								or (math.abs(b1 - y0) <= 6 and horizTouch)

							if edgeTouch then
								group[other] = true
								added = true
							end
						end
					end
				end
			end
		end
	end

	local count = 0
	for _ in pairs(group) do count = count + 1 end
	return group, count
end

function Hotbar.OnHandleLButDown(flags)
	Hotbar.OnHandleLButtonDown(flags, SystemData.ActiveWindow.name)
end

function Hotbar.OnHandleLButUp()
	Hotbar.OnHandleLButtonUp(SystemData.ActiveWindow.name)
end

Hotbar.ActiveMovingGroup = {}

function Hotbar.OnHandleLButtonDown(flags, window)
	local curWindow = WindowGetParent(window or SystemData.ActiveWindow.name)
	local hotbarId = WindowGetId(curWindow)
	local lockWithHandle = (Interface and Interface.LoadBoolean and Interface.LoadBoolean(curWindow .. "LockWithHandle", false)) == true

	if not SystemData.Hotbar[hotbarId].Locked and not lockWithHandle then
		Hotbar.InMovement[curWindow] = true
		Hotbar.ActiveMovingGroup = {}

		-- Normal drag: move ONLY this hotbar so snapped bars can always be separated freely!
		-- Shift+Drag or Ctrl+Drag: move the touching group of hotbars together as a block.
		if flags == SystemData.ButtonFlags.SHIFT or flags == SystemData.ButtonFlags.CONTROL then
			local grp = Hotbar.FindHotbarGroup(curWindow)
			for hbar, _ in pairs(grp) do
				Hotbar.ActiveMovingGroup[hbar] = true
				WindowSetMoving(hbar, true)
			end
		else
			Hotbar.ActiveMovingGroup[curWindow] = true
			WindowSetMoving(curWindow, true)
			if SnapUtils and SnapUtils.StartWindowSnap then
				SnapUtils.StartWindowSnap(curWindow)
			end
		end
	end
end

function Hotbar.OnHandleLButtonUp(window)
	local curWindow = WindowGetParent(window or SystemData.ActiveWindow.name)
	Hotbar.InMovement[curWindow] = nil

	local toStop = Hotbar.ActiveMovingGroup or {}
	toStop[curWindow] = true
	Hotbar.ActiveMovingGroup = {}

	for hbar, _ in pairs(toStop) do
		if DoesWindowNameExist(hbar) then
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

	-- Block-bar single-slot group move support
	if Interface.LoadBoolean(barName .. "_IsBlockbar", false)
		and flags == SystemData.ButtonFlags.CONTROL
		and not Interface.LoadBoolean(barName .. "LockWithHandle", false) then
		local grp = Hotbar.FindHotbarGroup(barName)
		for hbar, _ in pairs(grp) do
			WindowSetMoving(hbar, true)
		end
		return
	end

	-- Target cursor active: allow clicking an item slot on the hotbar to target that item
	if WindowData and WindowData.Cursor and WindowData.Cursor.target == true and hotbarId ~= 0 then
		local actType = UserActionGetType(hotbarId, slot, 0)
		if actType == SystemData.UserAction.TYPE_USE_ITEM then
			local objID = UserActionGetId(hotbarId, slot, 0)
			if objID and objID ~= 0 and HandleSingleLeftClkTarget then
				HandleSingleLeftClkTarget(objID)
				Hotbar.CurrentUseHotbar = nil
				Hotbar.CurrentUseSlot = nil
				return
			end
		elseif actType == SystemData.UserAction.TYPE_USE_OBJECTTYPE then
			local specID = UserActionGetId(hotbarId, slot, 0)
			if specID and specID ~= 0 and UserActionGetNextObjectId and HandleSingleLeftClkTarget then
				local objID = UserActionGetNextObjectId(specID)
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
	local actId   = (itemType * 65536) + itemHueId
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
	return true
end

function Hotbar.ItemLButtonUp(flags)
	local hotbarId = WindowGetId(WindowUtils.GetActiveDialog())
	local slot = WindowGetId(SystemData.ActiveWindow.name)
	local barName = "Hotbar" .. tostring(hotbarId)

	if WindowGetMoving(barName) then
		local grp = Hotbar.FindHotbarGroup(barName)
		for hbar, _ in pairs(grp) do
			WindowSetMoving(hbar, false)
			Hotbar.SaveHotbarPosition(hbar, false)
		end
		return
	end

	if SystemData.DragItem.DragType ~= SystemData.DragItem.TYPE_NONE then
		local existingActionId = UserActionGetId(hotbarId, slot, 0)
		if SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM and existingActionId == 5015 then
			DragSlotDropObjectToObject(WindowData.PlayerStatus.PlayerId)
			return
		end

		local draggedObjId = 0
		if SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
			draggedObjId = tonumber(SystemData.DragItem.itemId)
				or (DragWindow and DragWindow.LastDraggedItem and tonumber(DragWindow.LastDraggedItem.itemId))
				or 0
		end

		local dropSuccess = Hotbar.TryDropSplitItemToHotbar(hotbarId, slot)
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
			if HotbarSystem and HotbarSystem.SetSlotPreferredObjectId then
				HotbarSystem.SetSlotPreferredObjectId(slotWindow, draggedObjId)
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
					elseif ActionsWindow.ActionData and ActionsWindow.ActionData[actionId] and ActionsWindow.ActionData[actionId].callback then
						UserActionSpeechSetText(hotbarId, slot, 0, ActionsWindow.ActionData[actionId].callback)
						if Artemis and Artemis.SmartTarget and Artemis.SmartTarget.OnActionDroppedToSlot then
							Artemis.SmartTarget.OnActionDroppedToSlot(hotbarId, slot, 0, actionId)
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

	if UserActionHasTargetType(hotbarId, itemIndex, 0) and SystemData.Settings.GameOptions.legacyTargeting == false and not notarget then
		local targetType = UserActionGetTargetType(hotbarId, itemIndex, 0)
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
		if actionId == 5704 and Artemis and Artemis.AFK and Artemis.AFK.ShowSlotTooltip then
			Artemis.AFK.ShowSlotTooltip(windowName, this, bindingText)
		elseif actionId == 5750 and Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.ShowSlotTooltip then
			Artemis.TreasureHuntNavi.ShowSlotTooltip(windowName, this, bindingText)
		elseif (actionId == 5751 or actionId == 5752) and Artemis and Artemis.OneOnReferee and Artemis.OneOnReferee.ShowSlotTooltip then
			Artemis.OneOnReferee.ShowSlotTooltip(windowName, this, bindingText, actionId)
		elseif Artemis and Artemis.SmartTarget and Artemis.SmartTarget.ShowSlotTooltip
			and Artemis.SmartTarget.ShowSlotTooltip(windowName, this, hotbarId, itemIndex, bindingText) then
			-- Handled by SmartTarget rich tooltip
		elseif ItemProperties and ItemProperties.SetActiveItem then
			local itemData = {
				windowName  = windowName,
				itemId      = actionId,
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
	local windowName = WindowUtils.GetActiveDialog()
	if not Hotbar.InMovement[windowName] then
		Hotbar.HideBar(windowName)
	end
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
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
		if actionId == 5704 and Artemis and Artemis.AFK and Artemis.AFK.AppendSlotContextMenu then
			Artemis.AFK.AppendSlotContextMenu(param)
		elseif actionId == 5705 and Artemis and Artemis.Entertainment and Artemis.Entertainment.AppendSlotContextMenu then
			Artemis.Entertainment.AppendSlotContextMenu(param)
		elseif actionId == 5750 and Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.AppendSlotContextMenu then
			Artemis.TreasureHuntNavi.AppendSlotContextMenu(param)
		elseif (actionId == 5751 or actionId == 5752) and Artemis and Artemis.OneOnReferee and Artemis.OneOnReferee.AppendSlotContextMenu then
			Artemis.OneOnReferee.AppendSlotContextMenu(param, actionId)
		elseif actionId >= 5706 and actionId <= 5710 and Artemis and Artemis.Agents and Artemis.Agents.AppendSlotContextMenu then
			Artemis.Agents.AppendSlotContextMenu(actionId, param)
		elseif Artemis and Artemis.SmartTarget and Artemis.SmartTarget.IsFilterableSlot
			and Artemis.SmartTarget.IsFilterableSlot(hotbarId, slot, 0)
			and Artemis.SmartTarget.AppendSlotContextMenu then
			Artemis.SmartTarget.AppendSlotContextMenu(param)
		elseif actionType == SystemData.UserAction.TYPE_PLAYER_STATS then
			ContextMenu.CreateLuaContextMenuItemWithString(
				W("★ キャラクターメニューを開く (忠誠度・保険・ベンダー検索等)"),
				0, "artemis_hb_open_player_menu", param, false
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

	-- 3. Lock / Unlock Hotbar
	if SystemData.Hotbar[hotbarId].Locked then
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
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ 呪文パレット＆バー管理を開く"), 0, "artemis_hb_open_panel", param, false)
	ContextMenu.CreateLuaContextMenuItemWithString(W("★ 全ホットバーを初期化 (全消去)"), 0, "artemis_hb_reset_all", param, false)

	ContextMenu.ActivateLuaContextMenu(Hotbar.ContextMenuCallback)
end

function Hotbar.ContextMenuCallback(returnCode, param)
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
	if Artemis and Artemis.SmartTarget and Artemis.SmartTarget.HandleContextMenuReturnCode and Artemis.SmartTarget.HandleContextMenuReturnCode(returnCode, param) then
		return
	end
	if type(returnCode) == "string" and param and param.HotbarId then
		local hid = param.HotbarId
		local HM = Artemis and Artemis.HotbarManager
		if returnCode == "artemis_hb_open_player_menu" then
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
				HotbarSystem.ClearActionIcon(slotWin, param.HotbarId, param.ItemIndex, param.SubIndex or 0, true)
				HotbarClearItem(param.HotbarId, param.ItemIndex)
				if Artemis and Artemis.SmartTarget and Artemis.SmartTarget.CleanupOrphanedRunnerMacros then
					pcall(Artemis.SmartTarget.CleanupOrphanedRunnerMacros)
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
					local okayButton = { textTid = Hotbar.TID_YES, callback = function() HotbarSystem.DestroyHotbar(param.HotbarId) end }
					local cancelButton = { textTid = Hotbar.TID_NO }
					DialogManager.MakeTwoButtonDialog(HotbarSystem.TID_DESTROY_CONFIRM, okayButton.textTid, okayButton.callback, cancelButton.textTid)
				else
					HotbarSystem.DestroyHotbar(param.HotbarId)
				end
			elseif returnCode == HotbarSystem.ContextReturnCodes.LOCK_HOTBAR then
				local curWindow = "Hotbar" .. param.HotbarId
				Interface.SaveBoolean(curWindow .. "LockWithHandle", false)
				Hotbar.SetLocked(param.HotbarId, not SystemData.Hotbar[param.HotbarId].Locked)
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
				DialogManager.MakeTwoButtonDialog(body, Hotbar.TID_YES, doReplace, Hotbar.TID_NO)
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
