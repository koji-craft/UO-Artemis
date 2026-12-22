----------------------------------------------------------------
-- Artemis C++ Bridge: Item & Action DragWindow
-- File: Bridge/DragBridge.lua
--
-- Handles C++ DragWindowTemplate without the Default UI bug
-- that spammed RegisterWindowData every single frame.
----------------------------------------------------------------

DragWindow = DragWindow or {}
DragWindow.CurrentItem = {}

function DragWindow.Initialize()
	if not SystemData or not SystemData.DragItem then
		return
	end
	if SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
		WindowSetDimensions("DragWindow", SystemData.DragItem.itemWidth or 44, SystemData.DragItem.itemHeight or 44)
		WindowSetShowing("DragWindowAction", false)
		WindowSetShowing("DragWindowIconMulti", false)
		WindowSetShowing("DragWindowQuantity", false)

		local itemId = SystemData.DragItem.itemId
		if itemId and itemId > 0 and Artemis and Artemis.RareDropAlert and Artemis.RareDropAlert.MarkSelfMoved then
			pcall(Artemis.RareDropAlert.MarkSelfMoved, itemId)
		end
		local objInfo = (itemId and itemId > 0 and WindowData and WindowData.ObjectInfo) and WindowData.ObjectInfo[itemId] or nil

		local item = {
			itemId     = itemId,
			iconName   = (objInfo and objInfo.iconName and objInfo.iconName ~= "") and objInfo.iconName or SystemData.DragItem.itemName,
			newWidth   = (objInfo and objInfo.newWidth and objInfo.newWidth > 0) and objInfo.newWidth or SystemData.DragItem.itemWidth,
			newHeight  = (objInfo and objInfo.newHeight and objInfo.newHeight > 0) and objInfo.newHeight or SystemData.DragItem.itemHeight,
			iconScale  = (objInfo and objInfo.iconScale and objInfo.iconScale > 0) and objInfo.iconScale or SystemData.DragItem.itemScale,
			hueId      = (objInfo and objInfo.hueId and objInfo.hueId > 0) and objInfo.hueId or SystemData.DragItem.itemHueId or 0,
			hue        = (objInfo and objInfo.hue) or SystemData.DragItem.itemHue,
			objectType = (objInfo and objInfo.objectType and objInfo.objectType > 0) and objInfo.objectType or SystemData.DragItem.itemType,
			amount     = SystemData.DragItem.DragAmount or (objInfo and objInfo.quantity) or 1,
		}
		DragWindow.CurrentItem = item
		DragWindow.LastDraggedItem = item
		local now = (Interface and Interface.TimeSinceLogin) or 0
		if not DragWindow.PendingSplitInfo and not (DragWindow.LastSplitTimestamp and (now - DragWindow.LastSplitTimestamp) <= 0.5) then
			DragWindow.SplitDragSource = nil
		end
		if EquipmentData and EquipmentData.UpdateItemIcon then
			WindowSetShowing("DragWindowItem", true)
			EquipmentData.UpdateItemIcon("DragWindowItem", item)
			WindowSetDimensions("DragWindow", item.newWidth or 44, item.newHeight or 44)
			local hasAlias = EquipmentData.HasStackVisualAlias and EquipmentData.HasStackVisualAlias(item.objectType)
			if item.amount and item.amount > 1 and not hasAlias and DoesWindowNameExist("DragWindowIconMulti") then
				EquipmentData.UpdateItemIcon("DragWindowIconMulti", item)
				WindowSetShowing("DragWindowIconMulti", true)
			end
		end
	elseif SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ACTION then
		DragWindow.LastDraggedItem = nil
		local x, y = WindowGetDimensions("DragWindowAction")
		WindowSetDimensions("DragWindow", x or 44, y or 44)
		WindowSetShowing("DragWindowAction", true)
		WindowSetShowing("DragWindowItem", false)
		WindowSetShowing("DragWindowIconMulti", false)
		WindowSetShowing("DragWindowQuantity", false)

		local disabled = false
		if SystemData.DragItem.actionType == SystemData.UserAction.TYPE_MACRO_REFERENCE then
			if UserActionIsTargetModeCompat then
				disabled = not UserActionIsTargetModeCompat(SystemData.MacroSystem.STATIC_MACRO_ID, SystemData.DragItem.actionId, 0)
			end
		else
			if UserActionIsActionTypeTargetModeCompat then
				disabled = not UserActionIsActionTypeTargetModeCompat(SystemData.DragItem.actionType)
			end
		end

		if HotbarSystem and HotbarSystem.UpdateActionButton then
			HotbarSystem.UpdateActionButton(
				"DragWindowAction",
				SystemData.DragItem.actionType,
				SystemData.DragItem.actionId,
				SystemData.DragItem.actionIconId,
				disabled
			)
		end
		if HotbarSystem and HotbarSystem.TargetTypeTintColors and DoesWindowNameExist("DragWindowActionOverlay") then
			local tintColor = HotbarSystem.TargetTypeTintColors[SystemData.Hotbar.TargetType.TARGETTYPE_NONE] or { 68, 86, 108 }
			WindowSetTintColor("DragWindowActionOverlay", tintColor[1], tintColor[2], tintColor[3])
		end
		if DoesWindowNameExist("DragWindowActionHotkeyBackground") then
			WindowSetShowing("DragWindowActionHotkeyBackground", false)
		end
	end
	if GenericQuantity and (not DoesWindowNameExist("GenericQuantityWindow")) then
		GenericQuantity.AutoPickOne = false
		if GenericQuantity.RestoreHoldShiftIfNeeded then
			GenericQuantity.RestoreHoldShiftIfNeeded()
		end
	end
	DragWindow.Update()
end

function DragWindow.Shutdown()
	if GenericQuantity and (not DoesWindowNameExist("GenericQuantityWindow")) then
		GenericQuantity.AutoPickOne = false
		if GenericQuantity.RestoreHoldShiftIfNeeded then
			GenericQuantity.RestoreHoldShiftIfNeeded()
		end
	end
	if Interface and Interface.IsShuttingDown then return end
	DragWindow.CurrentItem = {}
	if SystemData and SystemData.DragItem then
		SystemData.DragItem.DragAmount = nil
	end
	if HotbarSystem and HotbarSystem.UnregisterSpellIcon then
		pcall(HotbarSystem.UnregisterSpellIcon, "DragWindowAction")
	end
end

function DragWindow.Update()
	local scale = InterfaceCore and InterfaceCore.scale or 1.0
	local posX = SystemData.MousePosition.x / scale
	local posY = SystemData.MousePosition.y / scale
	WindowClearAnchors("DragWindow")
	if SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
		WindowAddAnchor("DragWindow", "topleft", "Root", "center", posX, posY)
	else
		WindowAddAnchor("DragWindow", "topleft", "Root", "topleft", posX, posY)
	end
end

----------------------------------------------------------------
-- GenericQuantity: Stack Split / Unstack Handler for C++ Engine
----------------------------------------------------------------
GenericQuantity = GenericQuantity or {}
GenericQuantity.maxAmount = 1
GenericQuantity.AutoPickOne = false

function GenericQuantity.RestoreHoldShiftIfNeeded()
	if GenericQuantity._RestoreHoldShift == true then
		GenericQuantity._RestoreHoldShift = nil
		local go = SystemData and SystemData.Settings and SystemData.Settings.GameOptions
		if go then
			go.holdShiftToUnstack = true
			if UserSettingsChanged then
				pcall(UserSettingsChanged)
			end
		end
	end
end

function GenericQuantity.StyleButton(btnName, labelStr, bgR, bgG, bgB, bdrR, bdrG, bdrB, txtR, txtG, txtB)
	if not DoesWindowNameExist(btnName) then return end
	if DoesWindowNameExist(btnName .. "Border") then
		WindowSetTintColor(btnName .. "Border", bdrR or 68, bdrG or 96, bdrB or 132)
		WindowSetAlpha(btnName .. "Border", 1.0)
	end
	if DoesWindowNameExist(btnName .. "BG") then
		WindowSetTintColor(btnName .. "BG", bgR or 24, bgG or 34, bgB or 50)
		WindowSetAlpha(btnName .. "BG", 0.96)
	end
	if DoesWindowNameExist(btnName .. "Label") then
		local w, h = WindowGetDimensions(btnName)
		if w and h and w > 4 and h > 4 then
			WindowSetDimensions(btnName .. "Label", w - 4, h - 4)
		end
		local W = (Artemis and Artemis.W) or StringToWString
		LabelSetText(btnName .. "Label", W(labelStr or ""))
		LabelSetTextColor(btnName .. "Label", txtR or 235, txtG or 242, txtB or 252)
	end
end

function GenericQuantity.OnBtnMouseOver()
	local btn = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btn then return end
	local id = WindowGetId(btn)
	if DoesWindowNameExist(btn .. "Border") then
		WindowSetTintColor(btn .. "Border", 96, 205, 255)
	end
	if DoesWindowNameExist(btn .. "BG") then
		if id == 10 then
			WindowSetTintColor(btn .. "BG", 26, 98, 138)
		elseif id == 11 then
			WindowSetTintColor(btn .. "BG", 92, 36, 46)
		else
			WindowSetTintColor(btn .. "BG", 42, 62, 90)
		end
	end
end

function GenericQuantity.OnBtnMouseOverEnd()
	local btn = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btn then return end
	local id = WindowGetId(btn)
	if id == 10 then
		if DoesWindowNameExist(btn .. "Border") then WindowSetTintColor(btn .. "Border", 56, 189, 248) end
		if DoesWindowNameExist(btn .. "BG") then WindowSetTintColor(btn .. "BG", 18, 68, 98) end
	elseif id == 11 then
		if DoesWindowNameExist(btn .. "Border") then WindowSetTintColor(btn .. "Border", 130, 72, 82) end
		if DoesWindowNameExist(btn .. "BG") then WindowSetTintColor(btn .. "BG", 54, 24, 32) end
	else
		if DoesWindowNameExist(btn .. "Border") then WindowSetTintColor(btn .. "Border", 68, 96, 132) end
		if DoesWindowNameExist(btn .. "BG") then WindowSetTintColor(btn .. "BG", 24, 34, 50) end
	end
end

function GenericQuantity.CommitQuantity(amount)
	amount = tonumber(amount) or 1
	local maxAmt = tonumber(GenericQuantity.maxAmount) or 1
	local isSplit = (amount > 0 and maxAmt > 1 and amount < maxAmt)
	local src = (ContainerWindow and ContainerWindow.LastDraggedSource) or nil
	if SystemData and SystemData.DragItem then
		SystemData.DragItem.DragAmount = amount
	end
	if src then
		src.maxAmount  = maxAmt
		src.dragAmount = amount
		src.isSplit    = isSplit
	end
	DragWindow.PendingSplitInfo = {
		isSplit     = isSplit,
		dragAmount  = amount,
		maxAmount   = maxAmt,
		containerId = src and src.containerId or nil,
		gridIndex   = src and src.gridIndex or nil,
		slotNum     = src and src.slotNum or nil,
		objectId    = src and src.objectId or nil,
		objectType  = src and src.objectType or nil,
		hueId       = src and src.hueId or nil,
	}
	if isSplit and Interface and Interface.TimeSinceLogin then
		DragWindow.LastSplitTimestamp = Interface.TimeSinceLogin
	end
	if DoesWindowNameExist("GenericQuantityWindowAmountInput") then
		WindowAssignFocus("GenericQuantityWindowAmountInput", false)
	end
	DragSlotQuantityRequestResult(amount)
	if amount > 0 and SystemData and SystemData.DragItem then
		local draggedId = tonumber(SystemData.DragItem.itemId) or (src and src.objectId) or 0
		local loc = (draggedId ~= 0 and ContainerWindow and ContainerWindow.ItemLocationMap) and ContainerWindow.ItemLocationMap[draggedId] or nil
		DragWindow.SplitDragSource = {
			isSplit     = isSplit,
			objectId    = draggedId,
			objectType  = tonumber(SystemData.DragItem.itemType) or (src and src.objectType) or 0,
			hueId       = tonumber(SystemData.DragItem.itemHueId) or (src and src.hueId) or 0,
			dragAmount  = amount,
			maxAmount   = maxAmt,
			containerId = (loc and loc.containerId) or (src and src.containerId) or tonumber(SystemData.DragItem.itemContainerId) or 0,
			gridIndex   = (loc and loc.gridIndex) or (src and src.gridIndex) or 0,
			slotNum     = (loc and loc.slotNum) or (src and src.slotNum) or 0,
		}
		if DragWindow.CurrentItem and (tonumber(DragWindow.CurrentItem.objectType) or 0) > 0 then
			DragWindow.CurrentItem.amount = amount
			if DoesWindowNameExist("DragWindow") and WindowGetShowing("DragWindow")
				and EquipmentData and EquipmentData.UpdateItemIcon and DoesWindowNameExist("DragWindowItem") then
				EquipmentData.UpdateItemIcon("DragWindowItem", DragWindow.CurrentItem)
				WindowSetDimensions("DragWindow", DragWindow.CurrentItem.newWidth or 44, DragWindow.CurrentItem.newHeight or 44)
				if DoesWindowNameExist("DragWindowIconMulti") then
					local hasAlias = EquipmentData.HasStackVisualAlias and EquipmentData.HasStackVisualAlias(DragWindow.CurrentItem.objectType)
					if amount > 1 and not hasAlias then
						EquipmentData.UpdateItemIcon("DragWindowIconMulti", DragWindow.CurrentItem)
						WindowSetShowing("DragWindowIconMulti", true)
					else
						WindowSetShowing("DragWindowIconMulti", false)
					end
				end
			end
		end
	else
		DragWindow.SplitDragSource = nil
	end
	DragWindow.PendingSplitInfo = nil
end

function GenericQuantity.Initialize()
	local win = "GenericQuantityWindow"
	local qData = SystemData and SystemData.DragItem and SystemData.DragItem.GenericQuantity
	GenericQuantity.maxAmount = (qData and tonumber(qData) and tonumber(qData) > 0) and tonumber(qData) or 1

	-- Support Ctrl+Drag / 1-item quick pickup without showing popup
	if GenericQuantity.AutoPickOne then
		GenericQuantity.AutoPickOne = false
		GenericQuantity.CommitQuantity(1)
		GenericQuantity.RestoreHoldShiftIfNeeded()
		return
	end
	GenericQuantity.RestoreHoldShiftIfNeeded()

	-- Position near mouse cursor
	local scale = InterfaceCore and InterfaceCore.scale or 1.0
	local mx = (SystemData and SystemData.MousePosition and SystemData.MousePosition.x or 400) / scale
	local my = (SystemData and SystemData.MousePosition and SystemData.MousePosition.y or 300) / scale
	WindowClearAnchors(win)
	WindowAddAnchor(win, "topleft", "Root", "topleft", math.max(20, mx - 134), math.max(20, my - 80))

	-- Style Window Panel & Input Well
	if DoesWindowNameExist(win .. "Border") then
		WindowSetTintColor(win .. "Border", 72, 138, 198)
		WindowSetAlpha(win .. "Border", 1.0)
	end
	if DoesWindowNameExist(win .. "BG") then
		WindowSetTintColor(win .. "BG", 14, 19, 28)
		WindowSetAlpha(win .. "BG", 0.96)
	end
	if DoesWindowNameExist(win .. "Accent") then
		WindowSetTintColor(win .. "Accent", 56, 189, 248)
		WindowSetAlpha(win .. "Accent", 1.0)
	end
	if DoesWindowNameExist(win .. "InputBorder") then
		WindowSetTintColor(win .. "InputBorder", 82, 122, 168)
		WindowSetAlpha(win .. "InputBorder", 1.0)
	end
	if DoesWindowNameExist(win .. "InputBG") then
		WindowSetTintColor(win .. "InputBG", 8, 12, 18)
		WindowSetAlpha(win .. "InputBG", 0.98)
	end
	if DoesWindowNameExist(win .. "SliderBG") then
		WindowSetTintColor(win .. "SliderBG", 20, 28, 42)
		WindowSetAlpha(win .. "SliderBG", 0.90)
	end

	local W = (Artemis and Artemis.W) or StringToWString
	local maxStr = tostring(GenericQuantity.maxAmount)
	if DoesWindowNameExist(win .. "Title") then
		LabelSetText(win .. "Title", W("取り出す個数を選択"))
	end
	if DoesWindowNameExist(win .. "MaxLabel") then
		LabelSetText(win .. "MaxLabel", W("/ " .. maxStr .. " 個"))
	end

	-- Style Quick Preset Buttons & Action Buttons via Artemis.W (UTF-8 -> UTF-16)
	GenericQuantity.StyleButton(win .. "BtnOne",        "1個",            24, 34, 50,  68, 96, 132,   235, 242, 252)
	GenericQuantity.StyleButton(win .. "BtnTen",        "10個",           24, 34, 50,  68, 96, 132,   235, 242, 252)
	GenericQuantity.StyleButton(win .. "BtnHalf",       "半分",           24, 34, 50,  68, 96, 132,   235, 242, 252)
	GenericQuantity.StyleButton(win .. "BtnMax",        "全部",           24, 34, 50,  68, 96, 132,   245, 208, 105)
	GenericQuantity.StyleButton(win .. "Button",        "決定 (Enter)",   18, 68, 98,  56, 189, 248,  255, 255, 255)
	GenericQuantity.StyleButton(win .. "CancelButton",  "キャンセル",     54, 24, 32,  130, 72, 82,   240, 210, 215)

	if DoesWindowNameExist(win .. "SliderBar") then
		SliderBarSetCurrentPosition(win .. "SliderBar", 1.0)
	end
	if DoesWindowNameExist(win .. "AmountInput") then
		TextEditBoxSetText(win .. "AmountInput", W(maxStr))
		TextEditBoxSetTextColor(win .. "AmountInput", 255, 255, 255)
		WindowAssignFocus(win .. "AmountInput", true)
		TextEditBoxSelectAll(win .. "AmountInput")
	end
end

function GenericQuantity.Shutdown()
	GenericQuantity.AutoPickOne = false
	GenericQuantity.RestoreHoldShiftIfNeeded()
	if Interface and Interface.IsShuttingDown then return end
	-- BUG-341: Ensure AmountInput focus is released on server-forced/direct shutdown so IME detaches
	if DoesWindowNameExist("GenericQuantityWindowAmountInput") and WindowAssignFocus then
		pcall(WindowAssignFocus, "GenericQuantityWindowAmountInput", false)
	end
end

function GenericQuantity.OnTextChanged()
	local win = "GenericQuantityWindow"
	local amountInputText = TextEditBoxGetText(win .. "AmountInput")
	local outputNum = tonumber(WStringToString(amountInputText))
	if outputNum ~= nil then
		if outputNum > GenericQuantity.maxAmount then
			outputNum = GenericQuantity.maxAmount
			TextEditBoxSetText(win .. "AmountInput", StringToWString(tostring(outputNum)))
		elseif outputNum < 1 then
			outputNum = 1
		end
		local slidePos = (GenericQuantity.maxAmount > 0) and (outputNum / GenericQuantity.maxAmount) or 1.0
		SliderBarSetCurrentPosition(win .. "SliderBar", slidePos)
	else
		SliderBarSetCurrentPosition(win .. "SliderBar", 0)
	end
end

function GenericQuantity.UpdateQuantity()
	local win = "GenericQuantityWindow"
	local pos = SliderBarGetCurrentPosition(win .. "SliderBar") or 1.0
	local amount = math.max(1, math.floor(GenericQuantity.maxAmount * pos + 0.5))
	TextEditBoxSetText(win .. "AmountInput", StringToWString(tostring(amount)))
end

function GenericQuantity.OnQuickAmount()
	local btnId = SystemData and SystemData.ActiveWindow and WindowGetId(SystemData.ActiveWindow.name) or 3
	local amount = GenericQuantity.maxAmount
	if btnId == 1 then
		amount = 1
	elseif btnId == 4 then
		amount = math.min(GenericQuantity.maxAmount, 10)
	elseif btnId == 2 then
		amount = math.max(1, math.floor(GenericQuantity.maxAmount / 2))
	end
	GenericQuantity.CommitQuantity(amount)
end

function GenericQuantity.OnOkay()
	local win = "GenericQuantityWindow"
	local amountInputText = DoesWindowNameExist(win .. "AmountInput") and TextEditBoxGetText(win .. "AmountInput") or L""
	local outputNum = tonumber(WStringToString(amountInputText)) or GenericQuantity.maxAmount
	if outputNum < 1 then outputNum = 1 end
	if outputNum > GenericQuantity.maxAmount then outputNum = GenericQuantity.maxAmount end
	GenericQuantity.CommitQuantity(outputNum)
end

function GenericQuantity.OnCancel()
	if DoesWindowNameExist("GenericQuantityWindowAmountInput") then
		WindowAssignFocus("GenericQuantityWindowAmountInput", false)
	end
	if SystemData and SystemData.DragItem then
		SystemData.DragItem.DragAmount = 0
	end
	if DragWindow then
		DragWindow.PendingSplitInfo = nil
		DragWindow.SplitDragSource  = nil
	end
	if ContainerWindow then
		ContainerWindow.LastDraggedSource = nil
	end
	DragSlotQuantityRequestResult(0)
end

function GenericQuantity.OnKeyEnter()
	GenericQuantity.OnOkay()
end

function GenericQuantity.OnKeyEscape()
	GenericQuantity.OnCancel()
end
