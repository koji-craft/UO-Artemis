----------------------------------------------------------------
-- Artemis Modern NPC Vendor Window (Buy / Sell + Instant Agent Cart)
-- File: Modules/Shopkeeper.lua
--
-- Features:
-- 1. Replaces legacy Default UI Shopkeeper cleanly under Modules/
--    while keeping Source/ untouched, with 100% C++ UOSA.exe contract
--    compliance:
--    - Buy Mode (WindowData.ShopData.IsSelling == false):
--      ObjectInfo[merchantId].sellContainerId -> ContainerWindow[sellContainerId]
--      -> per-item ObjectInfo (shopValue, shopQuantity, objectType, hueId)
--      & ItemProperties (PropertiesList[1] via Shopkeeper.stripFirstNumber).
--    - Sell Mode (WindowData.ShopData.IsSelling == true):
--      WindowData.ShopData.Sell.{Ids, Names, Quantities, Prices, Types, Hues}
--      parallel arrays.
--    - Checkout & Cancel:
--      1-based WindowData.ShopData.OfferIds / OfferQuantities +
--      BroadcastEvent(SystemData.Events.SHOP_OFFER_ACCEPT) on accept, and
--      BroadcastEvent(SystemData.Events.SHOP_CANCEL_OFFER) on cancel/close.
-- 2. Full ThemeManager support (Dark & Light Parchment themes).
-- 3. Live keyword search, [0][-10][-1][数量入力][+1][+10][全] steppers,
--    double-click +1, right-click "Add this item directly to Buy/Sell Agent".
-- 4. 0.00s Instant Buy/Sell Agent Cart Application + AutoVendorAgent hook.
-- 5. Zero PlayerStatus unregistration & safe ObjectInfo/Container/OPL cleanup.
----------------------------------------------------------------

Shopkeeper = {}

Shopkeeper.OpenWindows    = {} -- [winName] = state table
Shopkeeper.ActiveMerchant = nil

-- BUG-606: Hoist layout constants to top of module so ApplyWindowChrome & RenderItemRows share lexical scope
local VISIBLE_ROWS     = 8
local ROW_PITCH        = 46
local SCROLL_TRACK_Y   = 96
local SCROLL_TRACK_H   = 320
local ROW_BTN_SUFFIXES = { "BtnZero", "BtnM10", "BtnM1", "BtnQty", "BtnP1", "BtnP10", "BtnMax" }

local function W(str)
	if type(str) == "wstring" then return str end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(str or ""))
	end
	return StringToWString(tostring(str or ""))
end

local function S(val)
	if val == nil then return "" end
	if type(val) == "wstring" then
		if Artemis and Artemis.S then
			local ok, s = pcall(Artemis.S, val)
			if ok and type(s) == "string" then return s end
		end
		if WStringToString then
			local ok, s = pcall(WStringToString, val)
			if ok and type(s) == "string" then return s end
		end
	end
	return tostring(val)
end

-- C++ / Default UI compatibility helper: strips leading stack count from OPL Line 1
-- e.g. L"999 Nightshade" -> L"Nightshade", L"20\tグレーターヒールポーション" -> L"グレーターヒールポーション"
function Shopkeeper.stripFirstNumber(wstr)
	if not wstr then return L"" end
	local s = S(wstr)
	if s == "" then return L"" end
	s = string.gsub(s, "<[^>]+>", "")
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	local stripped = string.match(s, "^%d+[%s\t]+(.+)$")
	if stripped and stripped ~= "" then
		s = stripped
	end
	return W(s)
end

local function StripFirstNumberStr(wstr)
	if not wstr then return "" end
	local s = S(wstr)
	if s == "" then return "" end
	s = string.gsub(s, "<[^>]+>", "")
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	local stripped = string.match(s, "^%d+[%s\t]+(.+)$")
	if stripped and stripped ~= "" then
		s = stripped
	end
	return s
end

local function FormatGold(n)
	n = math.floor(tonumber(n) or 0)
	local s = tostring(n)
	local k
	while true do
		s, k = string.gsub(s, "^(-?%d+)(%d%d%d)", "%1,%2")
		if k == 0 then break end
	end
	return s
end

local function ForceLabelColor(lbl, r, g, b)
	if not lbl or not DoesWindowNameExist(lbl) then return end
	r = tonumber(r) or 255
	g = tonumber(g) or 255
	b = tonumber(b) or 255
	local dummyR = (r == 1) and 2 or 1
	LabelSetTextColor(lbl, dummyR, g, b)
	LabelSetTextColor(lbl, r, g, b)
end

local function StyleFlatBtn(btnName, style, labelText, winW, winH, onClickFn)
	if not DoesWindowNameExist(btnName) then return end
	local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local bg, bdr, txt
	if style == "primary" then
		bg  = T.BtnPrimaryBG     or { r = 34,  g = 62,  b = 98,  a = 0.96 }
		bdr = T.BtnPrimaryBorder or { r = 100, g = 181, b = 246, a = 1.00 }
		txt = T.BtnTextPrimary   or { r = 248, g = 250, b = 255 }
	elseif style == "success" then
		bg  = T.BtnSuccessBG     or { r = 16,  g = 96,  b = 68,  a = 0.95 }
		bdr = T.BtnSuccessBorder or { r = 52,  g = 211, b = 153, a = 0.98 }
		txt = { r = 240, g = 255, b = 248 }
		if T.IsLightTheme then txt = T.TextPrimary or { r = 24, g = 16, b = 8 } end
	elseif style == "warning" then
		bg  = T.BtnWarningBG     or { r = 120, g = 68,  b = 16,  a = 0.95 }
		bdr = T.BtnWarningBorder or { r = 251, g = 191, b = 36,  a = 0.98 }
		txt = { r = 255, g = 248, b = 225 }
		if T.IsLightTheme then txt = T.TextPrimary or { r = 24, g = 16, b = 8 } end
	elseif style == "danger" then
		bg  = T.BtnDangerBG      or { r = 124, g = 28,  b = 38,  a = 0.95 }
		bdr = T.BtnDangerBorder  or { r = 248, g = 113, b = 113, a = 0.98 }
		txt = { r = 255, g = 235, b = 235 }
		if T.IsLightTheme then txt = T.TextPrimary or { r = 24, g = 16, b = 8 } end
	else
		bg  = T.BtnNormalBG      or { r = 24,  g = 36,  b = 56,  a = 0.92 }
		bdr = T.BtnNormalBorder  or { r = 75,  g = 120, b = 180, a = 0.95 }
		txt = T.BtnTextNormal    or { r = 240, g = 245, b = 255 }
	end

	if DoesWindowNameExist(btnName .. "BGStripe") then
		WindowSetShowing(btnName .. "BGStripe", false)
	end
	if DoesWindowNameExist(btnName .. "Strike") then
		WindowSetShowing(btnName .. "Strike", false)
	end
	if DoesWindowNameExist(btnName .. "Border") then
		WindowSetTintColor(btnName .. "Border", bdr.r, bdr.g, bdr.b)
		WindowSetAlpha(btnName .. "Border", bdr.a or 0.96)
	end
	if DoesWindowNameExist(btnName .. "BG") then
		WindowSetTintColor(btnName .. "BG", bg.r, bg.g, bg.b)
		WindowSetAlpha(btnName .. "BG", bg.a or 0.94)
	end
	if DoesWindowNameExist(btnName .. "Label") then
		local lbl = btnName .. "Label"
		local sc = 0.80
		WindowSetScale(lbl, sc)
		if winW and winH then
			WindowClearAnchors(lbl)
			WindowAddAnchor(lbl, "center", btnName, "center", 0, 0)
			WindowSetDimensions(lbl, math.floor(math.max(10, winW - 2) / sc + 0.5), math.floor(math.max(10, winH - 2) / sc + 0.5))
		end
		if labelText ~= nil then
			LabelSetText(lbl, W(labelText))
		end
		ForceLabelColor(lbl, txt.r, txt.g, txt.b)
		WindowSetShowing(lbl, true)
	end
	if DoesWindowNameExist(btnName .. "Icon") then
		WindowSetShowing(btnName .. "Icon", false)
	end
	if string.find(btnName, "CloseBtn", 1, true) and Artemis and Artemis.UI and Artemis.UI.ApplyCloseButtonIcon then
		Artemis.UI.ApplyCloseButtonIcon(btnName, winW or 22, winH or 22, "ui_icon_sysmon_close")
	end
	if Artemis and Artemis.UI and Artemis.UI.Buttons then
		local existing = Artemis.UI.Buttons[btnName]
		Artemis.UI.Buttons[btnName] = {
			normalBG      = bg,
			hoverBG       = T.BtnHoverBG or bg,
			pressedBG     = T.BtnPressedBG or bg,
			normalBorder  = bdr,
			hoverBorder   = T.BtnHoverBorder or bdr,
			pressedBorder = bdr,
			textColor     = txt,
			disabled      = false,
			isHovered     = false,
			onClick       = onClickFn or (existing and existing.onClick),
		}
	end
end

local function ResolveDialogAndState()
	local activeName = (SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name) or ""
	if activeName ~= "" then
		local bestMatch = nil
		for k, _ in pairs(Shopkeeper.OpenWindows) do
			if string.sub(activeName, 1, #k) == k then
				if not bestMatch or #k > #bestMatch then
					bestMatch = k
				end
			end
		end
		if bestMatch and DoesWindowNameExist(bestMatch) then
			return bestMatch, Shopkeeper.OpenWindows[bestMatch]
		end
	end

	local dlg = WindowUtils and WindowUtils.GetActiveDialog and WindowUtils.GetActiveDialog() or nil
	if not dlg or not Shopkeeper.OpenWindows[dlg] then
		if Shopkeeper.ActiveMerchant and Shopkeeper.OpenWindows[Shopkeeper.ActiveMerchant] and DoesWindowNameExist(Shopkeeper.ActiveMerchant) then
			dlg = Shopkeeper.ActiveMerchant
		else
			for k, _ in pairs(Shopkeeper.OpenWindows) do
				if DoesWindowNameExist(k) then
					dlg = k
					break
				end
			end
		end
	end
	return dlg, dlg and Shopkeeper.OpenWindows[dlg] or nil
end

local function ResolveItemIdxFromActiveRow(st)
	if not st then
		_, st = ResolveDialogAndState()
	end
	local wnd = (SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name) or ""
	local slotNum = tonumber(string.match(wnd, "Row(%d+)"))
	if slotNum and st and st.slotToItemIdx and st.slotToItemIdx[slotNum] then
		return st.slotToItemIdx[slotNum]
	end
	local parentRow = string.match(wnd, "^(.-Row%d+)")
	if parentRow and DoesWindowNameExist(parentRow) then
		local rId = tonumber(WindowGetId(parentRow)) or 0
		if rId > 0 then return rId end
	end
	return tonumber(WindowGetId(wnd)) or 0
end

function Shopkeeper.OnHeaderDragStart()
	local dlg = ResolveDialogAndState()
	if dlg and DoesWindowNameExist(dlg) and WindowSetMoving then
		WindowSetMoving(dlg, true)
	end
end

function Shopkeeper.OnHeaderDragEnd()
	local dlg = ResolveDialogAndState()
	if dlg and DoesWindowNameExist(dlg) and WindowSetMoving then
		WindowSetMoving(dlg, false)
	end
end

local function ResolveShopTable(merchantId)
	if not WindowData or not WindowData.ShopData then
		return nil
	end
	if merchantId and merchantId ~= 0 and type(WindowData.ShopData[merchantId]) == "table" then
		return WindowData.ShopData[merchantId]
	end
	return WindowData.ShopData
end

local function EnsureMerchantObjectInfo(st, merchantId)
	if not st or not merchantId or merchantId == 0 or not WindowData or not WindowData.ObjectInfo then
		return nil
	end
	if not WindowData.ObjectInfo[merchantId] and RegisterWindowData and WindowData.ObjectInfo.Type then
		pcall(RegisterWindowData, WindowData.ObjectInfo.Type, merchantId)
		st.registeredMerchantObj = true
	end
	return WindowData.ObjectInfo[merchantId]
end

local function EnsureItemSubscribed(st, oid)
	if not st or not oid or oid == 0 or not WindowData then return end
	if WindowData.ObjectInfo and not WindowData.ObjectInfo[oid] and not st.registeredObj[oid] then
		if RegisterWindowData and WindowData.ObjectInfo.Type then
			pcall(RegisterWindowData, WindowData.ObjectInfo.Type, oid)
			st.registeredObj[oid] = true
		end
	end
	if WindowData.ItemProperties and not WindowData.ItemProperties[oid] and not st.registeredProps[oid] then
		if RegisterWindowData and WindowData.ItemProperties.Type then
			pcall(RegisterWindowData, WindowData.ItemProperties.Type, oid)
			st.registeredProps[oid] = true
		end
	end
end

local function ResolveBuyItemName(oid, oType, inf)
	-- 1. Primary source per UOSA C++ Shopkeeper contract: ItemProperties[oid].PropertiesList[1]
	if oid and oid ~= 0 and WindowData and WindowData.ItemProperties then
		local propData = WindowData.ItemProperties[oid]
		if propData and propData.PropertiesList and propData.PropertiesList[1] then
			local propW = propData.PropertiesList[1]
			if WindowUtils and WindowUtils.translateMarkup then
				local okM, trW = pcall(WindowUtils.translateMarkup, propW)
				if okM and trW then propW = trW end
			end
			local clean = StripFirstNumberStr(propW)
			if clean ~= "" then
				return clean, true
			end
		end
	end

	-- 2. Fallback: ObjectInfo[oid].name
	if inf and inf.name and inf.name ~= L"" and inf.name ~= "" then
		local clean = StripFirstNumberStr(inf.name)
		if clean ~= "" then
			return clean, false
		end
	end

	-- 3. Fallback: Agent item catalog by objectType
	if oType and oType > 0 and Artemis and Artemis.Agents and Artemis.Agents.ResolveItemName then
		local catName = Artemis.Agents.ResolveItemName(oType)
		if catName and catName ~= "" then
			return catName, false
		end
	end

	if oType and oType > 0 then
		return "Item #" .. tostring(oType), false
	end
	return "", false
end

----------------------------------------------------------------
-- 1. Window Lifecycle & C++ ShopData / Container / OPL Subscription
----------------------------------------------------------------
function Shopkeeper.Initialize()
	local win = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not win or win == "" or win == "Root" or not string.find(win, "Shopkeeper", 1, true) then
		return
	end
	if not DoesWindowNameExist(win) then
		return
	end
	local id = tonumber(SystemData.DynamicWindowId) or tonumber(WindowGetId(win)) or 0
	WindowSetId(win, id)

	local shop = ResolveShopTable(id)
	local isSelling = (shop and shop.IsSelling == true) or false

	local st = {
		win                   = win,
		merchantId            = id,
		isSelling             = isSelling,
		sellContainerId       = 0,
		registeredMerchantObj = false,
		registeredContainerId = 0,
		registeredObj         = {},
		registeredProps       = {},
		itemIndexById         = {},
		items                 = {},
		cart                  = {},
		cartById              = {},
		slotToItemIdx         = {},
		scrollRow             = 1,
		maxScrollRow          = 1,
		totalFiltered         = 0,
		thumbDragging         = false,
		thumbDragStartY       = 0,
		thumbDragStartRow     = 1,
		searchQuery           = "",
		autoApplied           = false,
		offerAccepted         = false,
		isDirty               = true,
	}
	Shopkeeper.OpenWindows[win] = st
	Shopkeeper.ActiveMerchant   = win

	if WindowUtils and WindowUtils.RestoreWindowPosition then
		pcall(WindowUtils.RestoreWindowPosition, win, false, "ShopkeeperWindow")
	end

	-- Subscribe to ContainerWindow, ObjectInfo, ItemProperties, ShopData & PlayerStatus events
	if WindowData then
		if WindowData.ContainerWindow and WindowData.ContainerWindow.Event then
			WindowRegisterEventHandler(win, WindowData.ContainerWindow.Event, "Shopkeeper.MiniModelUpdate")
		end
		if WindowData.ObjectInfo and WindowData.ObjectInfo.Event then
			WindowRegisterEventHandler(win, WindowData.ObjectInfo.Event, "Shopkeeper.UpdateItemEvent")
		end
		if WindowData.ItemProperties and WindowData.ItemProperties.Event then
			WindowRegisterEventHandler(win, WindowData.ItemProperties.Event, "Shopkeeper.UpdateItemPropertiesEvent")
		end
		if WindowData.ShopData and WindowData.ShopData.Event then
			WindowRegisterEventHandler(win, WindowData.ShopData.Event, "Shopkeeper.UpdateShopData")
		end
		if WindowData.PlayerStatus and WindowData.PlayerStatus.Event then
			WindowRegisterEventHandler(win, WindowData.PlayerStatus.Event, "Shopkeeper.OnPlayerStatusUpdated")
		end
	end

	if not isSelling and id ~= 0 then
		EnsureMerchantObjectInfo(st, id)
	end

	Shopkeeper.ApplyWindowChrome(win)
	Shopkeeper.RefreshMerchantData(win)
end

function Shopkeeper.ReleaseWindowSubscriptions(st)
	if not st then return end

	if st.registeredProps and UnregisterWindowData and WindowData and WindowData.ItemProperties and WindowData.ItemProperties.Type then
		for oid, _ in pairs(st.registeredProps) do
			st.registeredProps[oid] = nil
			if WindowData.ItemProperties.CurrentHover ~= oid then
				pcall(UnregisterWindowData, WindowData.ItemProperties.Type, oid)
			end
		end
	end

	if st.registeredObj and UnregisterWindowData and WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo.Type then
		for oid, _ in pairs(st.registeredObj) do
			st.registeredObj[oid] = nil
			local canUnreg = true
			if ContainerWindow and ContainerWindow.CanUnregisterObjectInfo then
				canUnreg = ContainerWindow.CanUnregisterObjectInfo(oid)
			end
			if canUnreg then
				pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, oid)
			end
		end
	end

	if st.registeredContainerId and st.registeredContainerId ~= 0 and UnregisterWindowData and WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow.Type then
		local cid = st.registeredContainerId
		st.registeredContainerId = 0
		if not (ContainerWindow and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[cid]) then
			pcall(UnregisterWindowData, WindowData.ContainerWindow.Type, cid)
		end
	end

	if st.registeredMerchantObj and st.merchantId and st.merchantId ~= 0 and UnregisterWindowData and WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo.Type then
		st.registeredMerchantObj = false
		local canUnreg = true
		if ContainerWindow and ContainerWindow.CanUnregisterObjectInfo then
			canUnreg = ContainerWindow.CanUnregisterObjectInfo(st.merchantId)
		end
		if canUnreg then
			pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, st.merchantId)
		end
	end
end

function Shopkeeper.Shutdown()
	if Interface and Interface.IsShuttingDown then return end
	local win = (SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name) or Shopkeeper.ActiveMerchant
	if not win then return end
	-- BUG-354: Explicitly blur search EditBox before shutdown so CEditBox::OnSetFocus(false) detaches IME
	if WindowAssignFocus and DoesWindowNameExist(win .. "SearchEdit") then
		pcall(WindowAssignFocus, win .. "SearchEdit", false)
	end
	local st = Shopkeeper.OpenWindows[win]

	if WindowUtils and WindowUtils.SaveWindowPosition then
		pcall(WindowUtils.SaveWindowPosition, win, false, "ShopkeeperWindow")
	end

	if st then
		-- If closed without accepting the offer, notify C++ engine to cancel the active vendor session
		if not st.offerAccepted and BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.SHOP_CANCEL_OFFER then
			pcall(BroadcastEvent, SystemData.Events.SHOP_CANCEL_OFFER)
		end
		Shopkeeper.ReleaseWindowSubscriptions(st)
	end

	Shopkeeper.OpenWindows[win] = nil
	if Shopkeeper.ActiveMerchant == win then
		Shopkeeper.ActiveMerchant = nil
	end
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	end
	-- BUG-575 (ML-05): Purge UIBuilder buttons & label color cache for closed NPC vendor window
	if Artemis and Artemis.UI and Artemis.UI.CleanupWindowRecords then
		pcall(Artemis.UI.CleanupWindowRecords, win)
	end
end

function Shopkeeper.CloseWindow()
	local dlg = ResolveDialogAndState()
	if dlg and DoesWindowNameExist(dlg) then
		if WindowAssignFocus and DoesWindowNameExist(dlg .. "SearchEdit") then
			pcall(WindowAssignFocus, dlg .. "SearchEdit", false)
		end
		DestroyWindow(dlg)
	end
end

----------------------------------------------------------------
-- 2. Event Handlers & Dirty Frame Update
----------------------------------------------------------------
function Shopkeeper.MiniModelUpdate()
	local updateId = WindowData and tonumber(WindowData.UpdateInstanceId) or 0
	for _, st in pairs(Shopkeeper.OpenWindows) do
		if updateId == 0 or st.sellContainerId == updateId or st.merchantId == updateId then
			st.isDirty = true
		end
	end
end

function Shopkeeper.UpdateItemEvent()
	local updateId = WindowData and tonumber(WindowData.UpdateInstanceId) or 0
	for _, st in pairs(Shopkeeper.OpenWindows) do
		if updateId == st.merchantId or st.itemIndexById[updateId] or st.sellContainerId == 0 then
			st.isDirty = true
		end
	end
end

function Shopkeeper.UpdateItemPropertiesEvent()
	local updateId = WindowData and tonumber(WindowData.UpdateInstanceId) or 0
	for _, st in pairs(Shopkeeper.OpenWindows) do
		if st.itemIndexById[updateId] then
			st.isDirty = true
		end
	end
end

function Shopkeeper.UpdateShopData()
	for win, st in pairs(Shopkeeper.OpenWindows) do
		st.isDirty = true
		Shopkeeper.RefreshMerchantData(win)
	end
end

function Shopkeeper.OnPlayerStatusUpdated()
	for win, _ in pairs(Shopkeeper.OpenWindows) do
		if DoesWindowNameExist(win) then
			Shopkeeper.UpdateTotalSummary(win)
		end
	end
end

function Shopkeeper.OnUpdate(timePassed)
	for win, st in pairs(Shopkeeper.OpenWindows) do
		if st and DoesWindowNameExist(win) then
			if st.isDirty then
				st.isDirty = false
				Shopkeeper.RefreshMerchantData(win)
			end
			if st.thumbDragging and SystemData and SystemData.MousePosition then
				local curY = tonumber(SystemData.MousePosition.y) or st.thumbDragStartY
				local dy = curY - (st.thumbDragStartY or curY)
				local maxRow = math.max(1, tonumber(st.maxScrollRow) or 1)
				if maxRow > 1 then
					local trackTravel = math.max(1, 320 - (tonumber(st.thumbHeight) or 48))
					local dRows = math.floor((dy / trackTravel) * (maxRow - 1) + 0.5)
					local targetRow = math.max(1, math.min(maxRow, (st.thumbDragStartRow or 1) + dRows))
					if targetRow ~= st.scrollRow then
						st.scrollRow = targetRow
						Shopkeeper.RenderItemRows(win, true)
					end
				end
			end
		end
	end
end

----------------------------------------------------------------
-- 3. Theme Chrome & Merchant Inventory Building (Buy & Sell)
----------------------------------------------------------------
function Shopkeeper.ApplyWindowChrome(win)
	if not win or not DoesWindowNameExist(win) then return end
	local st = Shopkeeper.OpenWindows[win]
	local T  = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}

	local wBg  = T.WindowBG     or { r = 14, g = 20, b = 32, a = 0.92 }
	local wBdr = T.WindowBorder or { r = 64, g = 115, b = 175, a = 0.95 }
	local hBg  = T.HeaderBG     or { r = 20, g = 30, b = 48, a = 0.96 }
	local inBg = T.InputBG      or { r = 10, g = 15, b = 24, a = 0.96 }
	local acc  = T.TextAccent   or { r = 100, g = 181, b = 246 }
	local pri  = T.TextPrimary  or { r = 241, g = 245, b = 249 }

	if DoesWindowNameExist(win .. "FrameBorder") then
		WindowSetTintColor(win .. "FrameBorder", wBdr.r, wBdr.g, wBdr.b)
		WindowSetAlpha(win .. "FrameBorder", wBdr.a or 0.95)
	end
	if DoesWindowNameExist(win .. "FrameBG") then
		WindowSetTintColor(win .. "FrameBG", wBg.r, wBg.g, wBg.b)
		WindowSetAlpha(win .. "FrameBG", wBg.a or 0.92)
		if Artemis.Theme and Artemis.Theme.ApplyStripe then
			Artemis.Theme.ApplyStripe(win .. "FrameBG", 1.0, wBg.a or 0.92)
		end
	end
	if DoesWindowNameExist(win .. "HeaderBar") then
		WindowSetTintColor(win .. "HeaderBar", hBg.r, hBg.g, hBg.b)
		WindowSetAlpha(win .. "HeaderBar", hBg.a or 0.96)
	end
	if DoesWindowNameExist(win .. "FooterBar") then
		WindowSetTintColor(win .. "FooterBar", hBg.r, hBg.g, hBg.b)
		WindowSetAlpha(win .. "FooterBar", hBg.a or 0.96)
	end
	if DoesWindowNameExist(win .. "SearchBoxBG") then
		WindowSetTintColor(win .. "SearchBoxBG", inBg.r, inBg.g, inBg.b)
		WindowSetAlpha(win .. "SearchBoxBG", inBg.a or 0.96)
	end
	if DoesWindowNameExist(win .. "SearchEdit") then
		WindowSetScale(win .. "SearchEdit", 0.82)
		TextEditBoxSetTextColor(win .. "SearchEdit", pri.r, pri.g, pri.b)
	end

	local isSelling = (st and st.isSelling == true)
	if DoesWindowNameExist(win .. "Title") then
		WindowSetScale(win .. "Title", 0.86)
		LabelSetText(win .. "Title", W(isSelling and "NPCベンダー 売却 (Vendor Sell)" or "NPCベンダー 購入 (Vendor Buy)"))
		ForceLabelColor(win .. "Title", acc.r, acc.g, acc.b)
	end

	StyleFlatBtn(win .. "OpenHubBtn", "default", "⚙ 自動売買リスト", 124, 22, Shopkeeper.OnOpenAgentHub)
	StyleFlatBtn(win .. "CloseBtn", "danger", "X", 22, 22, Shopkeeper.CloseWindow)
	StyleFlatBtn(win .. "ClearSearchBtn", "default", "解除", 52, 26, Shopkeeper.OnClearSearch)
	StyleFlatBtn(win .. "AgentApplyBtn", "warning", isSelling and "★ 自動売却リスト反映" or "★ 自動購入リスト反映", 166, 26, Shopkeeper.OnRunVendorAgent)
	StyleFlatBtn(win .. "ClearCartBtn", "default", "カート全クリア", 110, 26, Shopkeeper.OnClearAllCart)
	StyleFlatBtn(win .. "AcceptBtn", "success", isSelling and "▶ 売却を確定する" or "▶ 購入を確定する", 164, 32, Shopkeeper.OnAcceptOffer)
	StyleFlatBtn(win .. "ScrollUpBtn", "default", "▲", 18, 22, Shopkeeper.OnScrollUp)
	StyleFlatBtn(win .. "ScrollDownBtn", "default", "▼", 18, 22, Shopkeeper.OnScrollDown)
	if DoesWindowNameExist(win .. "ScrollTrack") then
		WindowSetTintColor(win .. "ScrollTrack", inBg.r, inBg.g, inBg.b)
		WindowSetAlpha(win .. "ScrollTrack", 0.92)
	end

	-- BUG-575 (ML-05): Style all 8 row stepper buttons once on chrome setup using static XML handlers (zero per-scroll closures)
	for slot = 1, VISIBLE_ROWS do
		local rowName = win .. "Row" .. tostring(slot)
		if DoesWindowNameExist(rowName) then
			StyleFlatBtn(rowName .. "BtnZero", "default", "0", 26, 24, Shopkeeper.OnRowZero)
			StyleFlatBtn(rowName .. "BtnM10", "default", "-10", 32, 24, Shopkeeper.OnRowMinus10)
			StyleFlatBtn(rowName .. "BtnM1", "default", "-1", 26, 24, Shopkeeper.OnRowMinus1)
			StyleFlatBtn(rowName .. "BtnQty", "default", "0", 56, 24, Shopkeeper.OnRowInputQty)
			StyleFlatBtn(rowName .. "BtnP1", "default", "+1", 26, 24, Shopkeeper.OnRowPlus1)
			StyleFlatBtn(rowName .. "BtnP10", "default", "+10", 32, 24, Shopkeeper.OnRowPlus10)
			StyleFlatBtn(rowName .. "BtnMax", "default", "全", 34, 24, Shopkeeper.OnRowMax)
		end
	end
end

function Shopkeeper.RefreshMerchantData(win)
	local st = Shopkeeper.OpenWindows[win]
	if not st then return end

	local shop = ResolveShopTable(st.merchantId)
	if shop and shop.IsSelling ~= nil then
		st.isSelling = (shop.IsSelling == true)
	end

	st.items         = {}
	st.itemIndexById = {}
	st.cart          = {}
	local allItemsReady = false

	if st.isSelling then
		------------------------------------------------------------
		-- SELL MODE: WindowData.ShopData.Sell parallel arrays
		-- (.Ids, .Names, .Quantities, .Prices, .Types, .Hues)
		------------------------------------------------------------
		local sellTbl = shop and shop.Sell
		if type(sellTbl) == "table" and (sellTbl.Names or sellTbl.Ids or sellTbl.Quantities) then
			local numSell = (sellTbl.Names and #sellTbl.Names)
				or (sellTbl.Ids and #sellTbl.Ids)
				or (sellTbl.Quantities and #sellTbl.Quantities)
				or 0
			local outIdx = 0
			for i = 1, numSell do
				local oid    = tonumber(sellTbl.Ids and sellTbl.Ids[i]) or 0
				local totalQ = tonumber(sellTbl.Quantities and sellTbl.Quantities[i]) or 0
				local price  = tonumber(sellTbl.Prices and sellTbl.Prices[i]) or 0
				local oType  = tonumber(sellTbl.Types and sellTbl.Types[i]) or 0
				local oHue   = tonumber(sellTbl.Hues and sellTbl.Hues[i]) or 0
				local nameW  = (sellTbl.Names and sellTbl.Names[i]) or L""

				if oid ~= 0 and totalQ > 0 and price >= 0 then
					if oType == 0 or nameW == L"" then
						EnsureItemSubscribed(st, oid)
						local inf = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
						if inf then
							if oType == 0 then oType = tonumber(inf.objectType) or 0 end
							if oHue == 0  then oHue  = tonumber(inf.hueId) or 0 end
							if nameW == L"" and inf.name then nameW = inf.name end
						end
					end

					local nameStr = StripFirstNumberStr(nameW)
					if nameStr == "" then
						nameStr = ResolveBuyItemName(oid, oType, WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid])
					end

					outIdx = outIdx + 1
					st.items[outIdx] = {
						index         = outIdx,
						id            = oid,
						type          = oType,
						hue           = oHue,
						name          = nameStr,
						totalQuantity = math.max(0, totalQ),
						price         = math.max(0, price),
					}
					st.itemIndexById[oid] = outIdx
					local savedQ = tonumber(st.cartById[oid]) or 0
					st.cart[outIdx] = math.max(0, math.min(savedQ, totalQ))
				end
			end
			allItemsReady = (#st.items > 0)
		end
	else
		------------------------------------------------------------
		-- BUY MODE: ObjectInfo[merchantId].sellContainerId
		-- -> ContainerWindow[sellContainerId].ContainedItems[i].objectId
		-- -> ObjectInfo[oid] (shopValue, shopQuantity, objectType, hueId)
		-- -> ItemProperties[oid].PropertiesList[1] (stripFirstNumber)
		------------------------------------------------------------
		local merchInfo = EnsureMerchantObjectInfo(st, st.merchantId)
		local sellContainerId = (merchInfo and tonumber(merchInfo.sellContainerId)) or 0

		if sellContainerId > 0 and WindowData and WindowData.ContainerWindow then
			if st.sellContainerId ~= sellContainerId then
				if st.registeredContainerId and st.registeredContainerId ~= 0 and UnregisterWindowData and WindowData.ContainerWindow.Type then
					pcall(UnregisterWindowData, WindowData.ContainerWindow.Type, st.registeredContainerId)
				end
				st.sellContainerId = sellContainerId
				if RegisterWindowData and WindowData.ContainerWindow.Type then
					pcall(RegisterWindowData, WindowData.ContainerWindow.Type, sellContainerId)
					st.registeredContainerId = sellContainerId
				end
			end

			local contData = WindowData.ContainerWindow[sellContainerId]
			if contData and contData.ContainedItems then
				local numItems = tonumber(contData.numItems) or #contData.ContainedItems
				local outIdx   = 0
				local pendingCount = 0

				for i = 1, numItems do
					local cItem = contData.ContainedItems[i]
					local oid   = (cItem and tonumber(cItem.objectId)) or 0
					if oid > 0 then
						EnsureItemSubscribed(st, oid)
						local inf = WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
						if inf then
							local price  = tonumber(inf.shopValue or inf.value or inf.price) or 0
							local totalQ = tonumber(inf.shopQuantity or inf.quantity) or 0
							local oType  = tonumber(inf.objectType) or 0
							local oHue   = tonumber(inf.hueId) or 0
							local nameStr, hasOpl = ResolveBuyItemName(oid, oType, inf)
							if not hasOpl then
								pendingCount = pendingCount + 1
							end
							if totalQ > 0 and price > 0 then
								outIdx = outIdx + 1
								st.items[outIdx] = {
									index         = outIdx,
									id            = oid,
									type          = oType,
									hue           = oHue,
									name          = nameStr,
									totalQuantity = totalQ,
									price         = price,
								}
								st.itemIndexById[oid] = outIdx
								local savedQ = tonumber(st.cartById[oid]) or 0
								st.cart[outIdx] = math.max(0, math.min(savedQ, totalQ))
							end
						else
							pendingCount = pendingCount + 1
						end
					end
				end
				allItemsReady = (#st.items > 0 and pendingCount == 0)
			end
		end
	end

	-- Legacy / Mock table fallback if SellItems or Items array was directly supplied on shop
	if #st.items == 0 and shop then
		local rawList = shop.SellItems or shop.Items
		if type(rawList) == "table" and #rawList > 0 then
			local outIdx = 0
			for idx = 1, #rawList do
				local src = rawList[idx]
				local oid = src and tonumber(src.id) or 0
				if oid ~= 0 then
					EnsureItemSubscribed(st, oid)
					local inf   = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
					local oType = tonumber(src.type) or (inf and tonumber(inf.objectType)) or 0
					local oHue  = tonumber(src.hue)  or (inf and tonumber(inf.hueId)) or 0
					local totalQ = tonumber(src.totalQuantity or src.quantity) or (inf and tonumber(inf.shopQuantity or inf.quantity)) or 0
					local price  = tonumber(src.price or src.value) or (inf and tonumber(inf.shopValue or inf.value)) or 0
					local nameStr = StripFirstNumberStr(src.name)
					if nameStr == "" then
						nameStr = ResolveBuyItemName(oid, oType, inf)
					end
					if totalQ > 0 then
						outIdx = outIdx + 1
						st.items[outIdx] = {
							index         = outIdx,
							id            = oid,
							type          = oType,
							hue           = oHue,
							name          = nameStr,
							totalQuantity = totalQ,
							price         = math.max(0, price),
						}
						st.itemIndexById[oid] = outIdx
						local initQ = st.cartById[oid]
						if initQ == nil then initQ = tonumber(src.buyQuantity) or 0 end
						st.cart[outIdx]    = math.max(0, math.min(initQ, totalQ))
						st.cartById[oid]   = st.cart[outIdx]
					end
				end
			end
			allItemsReady = (#st.items > 0)
		end
	end

	Shopkeeper.ApplyWindowChrome(win)

	-- AutoVendorAgent: automatically fill cart once inventory is populated if enabled!
	if not st.autoApplied and #st.items > 0 then
		if allItemsReady or st.isSelling then
			st.autoApplied = true
			local autoV = Artemis.Settings and Artemis.Settings.Get and Artemis.Settings.Get("ActionGate", "AutoVendorAgent", false) == true
			if autoV then
				Shopkeeper.ApplyAgentToState(st, nil, true)
				return
			end
		end
	end

	Shopkeeper.RenderItemRows(win)
end

function Shopkeeper.UpdateScrollbarVisuals(win, st)
	if not st or not DoesWindowNameExist(win) then return end
	local totalFiltered = tonumber(st.totalFiltered) or 0
	local maxRow        = math.max(1, totalFiltered - VISIBLE_ROWS + 1)
	st.maxScrollRow     = maxRow
	st.scrollRow        = math.max(1, math.min(maxRow, tonumber(st.scrollRow) or 1))

	local upBtn    = win .. "ScrollUpBtn"
	local downBtn  = win .. "ScrollDownBtn"
	local trackWin = win .. "ScrollTrack"
	local thumbBtn = win .. "ScrollThumb"

	StyleFlatBtn(upBtn, st.scrollRow > 1 and "primary" or "default", "▲", 18, 22, Shopkeeper.OnScrollUp)
	StyleFlatBtn(downBtn, st.scrollRow < maxRow and "primary" or "default", "▼", 18, 22, Shopkeeper.OnScrollDown)

	if DoesWindowNameExist(thumbBtn) then
		if maxRow <= 1 then
			st.thumbHeight = SCROLL_TRACK_H
			WindowSetDimensions(thumbBtn, 18, SCROLL_TRACK_H)
			WindowClearAnchors(thumbBtn)
			WindowAddAnchor(thumbBtn, "topleft", win, "topleft", 542, SCROLL_TRACK_Y)
			StyleFlatBtn(thumbBtn, "default", "", 18, SCROLL_TRACK_H)
			WindowSetAlpha(thumbBtn .. "BG", 0.45)
		else
			local ratio  = math.min(1.0, VISIBLE_ROWS / math.max(VISIBLE_ROWS + 1, totalFiltered))
			local thumbH = math.max(32, math.min(SCROLL_TRACK_H - 16, math.floor(SCROLL_TRACK_H * ratio + 0.5)))
			st.thumbHeight = thumbH
			local travel = math.max(1, SCROLL_TRACK_H - thumbH)
			local frac   = (st.scrollRow - 1) / math.max(1, maxRow - 1)
			local thumbY = SCROLL_TRACK_Y + math.floor(travel * frac + 0.5)
			WindowSetDimensions(thumbBtn, 18, thumbH)
			WindowClearAnchors(thumbBtn)
			WindowAddAnchor(thumbBtn, "topleft", win, "topleft", 542, thumbY)
			StyleFlatBtn(thumbBtn, "primary", "=", 18, thumbH)
		end
	end
	if DoesWindowNameExist(trackWin) then
		WindowSetShowing(trackWin, true)
	end
end

function Shopkeeper.ScrollByRows(win, deltaRows)
	local st = Shopkeeper.OpenWindows[win]
	if not st then return end
	local maxRow = math.max(1, (tonumber(st.totalFiltered) or 0) - VISIBLE_ROWS + 1)
	local nextRow = math.max(1, math.min(maxRow, (tonumber(st.scrollRow) or 1) + (tonumber(deltaRows) or 0)))
	if nextRow ~= st.scrollRow then
		st.scrollRow = nextRow
		Shopkeeper.RenderItemRows(win, true)
	else
		Shopkeeper.UpdateScrollbarVisuals(win, st)
	end
end

function Shopkeeper.OnScrollUp()
	local dlg = ResolveDialogAndState()
	if dlg then Shopkeeper.ScrollByRows(dlg, -1) end
end

function Shopkeeper.OnScrollDown()
	local dlg = ResolveDialogAndState()
	if dlg then Shopkeeper.ScrollByRows(dlg, 1) end
end

function Shopkeeper.OnMouseWheel(x, y, delta)
	local dlg = ResolveDialogAndState()
	if not dlg then return end
	local d = tonumber(delta) or 0
	if d > 0 then
		Shopkeeper.ScrollByRows(dlg, -1)
	elseif d < 0 then
		Shopkeeper.ScrollByRows(dlg, 1)
	end
end

function Shopkeeper.OnScrollTrackClick()
	local dlg, st = ResolveDialogAndState()
	if not dlg or not st then return end
	local maxRow = math.max(1, (tonumber(st.totalFiltered) or 0) - VISIBLE_ROWS + 1)
	if maxRow <= 1 then return end
	Shopkeeper.ScrollByRows(dlg, (st.scrollRow <= math.ceil(maxRow / 2)) and VISIBLE_ROWS or -VISIBLE_ROWS)
end

function Shopkeeper.OnScrollThumbDown()
	local _, st = ResolveDialogAndState()
	if not st then return end
	st.thumbDragging     = true
	st.thumbDragStartY   = (SystemData and SystemData.MousePosition and tonumber(SystemData.MousePosition.y)) or 0
	st.thumbDragStartRow = tonumber(st.scrollRow) or 1
end

function Shopkeeper.OnScrollThumbUp()
	for _, st in pairs(Shopkeeper.OpenWindows) do
		st.thumbDragging = false
	end
end

function Shopkeeper.RenderItemRows(win, scrollOnly)
	local st = Shopkeeper.OpenWindows[win]
	if not st or not DoesWindowNameExist(win) then return end

	local T       = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local oddBg   = T.RowOddBG      or { r = 18, g = 26, b = 40, a = 0.84 }
	local evenBg  = T.RowEvenBG     or { r = 14, g = 21, b = 33, a = 0.80 }
	local rowBdr  = T.CardBorder    or { r = 45, g = 68, b = 98, a = 0.88 }
	local selBg   = T.BtnPrimaryBG  or { r = 30, g = 58, b = 92, a = 0.92 }
	local selBdr  = T.WindowAccent  or { r = 88, g = 176, b = 248 }
	local slotBg  = T.SlotBG        or { r = 10, g = 14, b = 22 }
	local priCol  = T.TextPrimary   or { r = 241, g = 245, b = 249 }
	local secCol  = T.TextSecondary or { r = 156, g = 172, b = 194 }

	local qLower = string.lower(st.searchQuery or "")

	local filtered = {}
	for idx = 1, #st.items do
		local it = st.items[idx]
		if it and it.totalQuantity > 0 then
			local match = (qLower == "") or (string.find(string.lower(it.name or ""), qLower, 1, true) ~= nil)
			if match then
				filtered[#filtered + 1] = idx
			end
		end
	end

	local totalFiltered = #filtered
	st.totalFiltered    = totalFiltered
	local maxFirst      = math.max(1, totalFiltered - VISIBLE_ROWS + 1)
	st.maxScrollRow     = maxFirst
	local firstPos      = math.max(1, math.min(maxFirst, tonumber(st.scrollRow) or 1))
	st.scrollRow        = firstPos
	st.slotToItemIdx    = st.slotToItemIdx or {}

	for slot = 1, VISIBLE_ROWS do
		local rowName = win .. "Row" .. tostring(slot)
		local listPos = firstPos + slot - 1
		local idx     = filtered[listPos]
		local it      = idx and st.items[idx] or nil
		st.slotToItemIdx[slot] = idx

		if DoesWindowNameExist(rowName) then
			if it then
				WindowSetId(rowName, idx)
				for b = 1, #ROW_BTN_SUFFIXES do
					local bName = rowName .. ROW_BTN_SUFFIXES[b]
					if DoesWindowNameExist(bName) then
						WindowSetId(bName, idx)
					end
				end

				WindowSetShowing(rowName, true)

				local cartQ = st.cart[idx] or 0
				local bgCol = (cartQ > 0) and selBg or ((listPos % 2 == 1) and oddBg or evenBg)
				local bdCol = (cartQ > 0) and selBdr or rowBdr

				WindowSetTintColor(rowName .. "Border", bdCol.r, bdCol.g, bdCol.b)
				WindowSetAlpha(rowName .. "Border", 0.92)
				WindowSetTintColor(rowName .. "BG", bgCol.r, bgCol.g, bgCol.b)
				WindowSetAlpha(rowName .. "BG", bgCol.a or 0.88)
				WindowSetTintColor(rowName .. "IconHolderBg", slotBg.r, slotBg.g, slotBg.b)
				WindowSetAlpha(rowName .. "IconHolderBg", 0.95)

				if EquipmentData and EquipmentData.UpdateItemIcon and it.type > 0 then
					pcall(EquipmentData.UpdateItemIcon, rowName .. "IconHolderSquareIcon", {
						objectType = it.type,
						hueId      = it.hue or 0,
						quantity   = it.totalQuantity,
					})
				end

				local nameSc = 0.78
				WindowSetScale(rowName .. "Name", nameSc)
				WindowSetDimensions(rowName .. "Name", math.floor(224 / nameSc + 0.5), math.floor(20 / nameSc + 0.5))
				LabelSetText(rowName .. "Name", W(it.name or ""))
				ForceLabelColor(rowName .. "Name", priCol.r, priCol.g, priCol.b)

				local costSc = 0.68
				WindowSetScale(rowName .. "CostStock", costSc)
				WindowSetDimensions(rowName .. "CostStock", math.floor(224 / costSc + 0.5), math.floor(18 / costSc + 0.5))
				LabelSetText(
					rowName .. "CostStock",
					W(string.format("単価: %s GP  |  在庫: %d 個", FormatGold(it.price), it.totalQuantity))
				)
				ForceLabelColor(rowName .. "CostStock", secCol.r, secCol.g, secCol.b)

				-- BUG-575 (ML-05): Static stepper buttons are styled once in ApplyWindowChrome; only update BtnQty state/text here
				local qtyBtn = rowName .. "BtnQty"
				local qtyStyle = (cartQ > 0) and "primary" or "default"
				st._qtyBtnStyle = st._qtyBtnStyle or {}
				if st._qtyBtnStyle[slot] ~= qtyStyle then
					st._qtyBtnStyle[slot] = qtyStyle
					StyleFlatBtn(qtyBtn, qtyStyle, tostring(cartQ), 56, 24, Shopkeeper.OnRowInputQty)
				elseif DoesWindowNameExist(qtyBtn .. "Label") then
					LabelSetText(qtyBtn .. "Label", W(tostring(cartQ)))
				end
			else
				WindowSetShowing(rowName, false)
			end
		end
	end

	Shopkeeper.UpdateScrollbarVisuals(win, st)

	if not scrollOnly then
		Shopkeeper.UpdateTotalSummary(win)
	end
end

function Shopkeeper.UpdateTotalSummary(win)
	local st = Shopkeeper.OpenWindows[win]
	if not st or not DoesWindowNameExist(win .. "TotalLbl") then return end

	local totalGold  = 0
	local totalItems = 0
	for idx, q in pairs(st.cart) do
		local it = st.items[idx]
		if it and q > 0 then
			totalItems = totalItems + q
			totalGold  = totalGold + (q * (it.price or 0))
		end
	end

	local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local col = (totalItems > 0)
		and ((Artemis.Theme and Artemis.Theme.AdaptColor and Artemis.Theme.AdaptColor({ r = 251, g = 191, b = 36 })) or { r = 251, g = 191, b = 36 })
		or (T.TextSecondary or { r = 156, g = 172, b = 194 })

	local myGold = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.Gold)) or 0
	local totSc = 0.78
	WindowSetScale(win .. "TotalLbl", totSc)
	WindowSetDimensions(win .. "TotalLbl", math.floor(380 / totSc + 0.5), math.floor(24 / totSc + 0.5))
	LabelSetText(
		win .. "TotalLbl",
		W(string.format(
			"%s合計: %s GP (%d 個選択)  /  所持金: %s GP",
			st.isSelling and "売却" or "購入",
			FormatGold(totalGold),
			totalItems,
			FormatGold(myGold)
		))
	)
	ForceLabelColor(win .. "TotalLbl", col.r, col.g, col.b)
end

----------------------------------------------------------------
-- 4. Row Interaction, Search & Agent Integration
----------------------------------------------------------------
function Shopkeeper.AdjustCartItem(win, itemIdx, delta, setExact)
	local st = Shopkeeper.OpenWindows[win]
	local it = st and st.items and st.items[itemIdx]
	if not st or not it then return end

	local cur = st.cart[itemIdx] or 0
	local nxt = (setExact ~= nil) and setExact or (cur + delta)
	nxt = math.max(0, math.min(it.totalQuantity, math.floor(tonumber(nxt) or 0)))
	st.cart[itemIdx] = nxt
	if it.id and it.id ~= 0 then
		st.cartById[it.id] = nxt
	end

	local shop = ResolveShopTable(st.merchantId)
	if shop and shop.SellItems and shop.SellItems[itemIdx] then
		shop.SellItems[itemIdx].buyQuantity = nxt
	elseif shop and shop.Items and shop.Items[itemIdx] then
		shop.Items[itemIdx].buyQuantity = nxt
	end

	Shopkeeper.RenderItemRows(win)
end

-- BUG-416: Absorb OnLButtonDblClk on stepper/scroll buttons so the paired OnLButtonUp fires exactly once
-- and prevent bubbling to parent ShopItemTemplate.OnItemDoubleClick or inherited ArtemisFlatButtonTemplate
function Shopkeeper.OnButtonDblClkAbsorb()
end

function Shopkeeper.OnRowZero()
	local dlg = ResolveDialogAndState()
	local idx = ResolveItemIdxFromActiveRow()
	if dlg and idx > 0 then Shopkeeper.AdjustCartItem(dlg, idx, 0, 0) end
end

function Shopkeeper.OnRowMinus10()
	local dlg = ResolveDialogAndState()
	local idx = ResolveItemIdxFromActiveRow()
	if dlg and idx > 0 then Shopkeeper.AdjustCartItem(dlg, idx, -10) end
end

function Shopkeeper.OnRowMinus1()
	local dlg = ResolveDialogAndState()
	local idx = ResolveItemIdxFromActiveRow()
	if dlg and idx > 0 then Shopkeeper.AdjustCartItem(dlg, idx, -1) end
end

function Shopkeeper.OnRowPlus1()
	local dlg = ResolveDialogAndState()
	local idx = ResolveItemIdxFromActiveRow()
	if dlg and idx > 0 then Shopkeeper.AdjustCartItem(dlg, idx, 1) end
end

function Shopkeeper.OnRowPlus10()
	local dlg = ResolveDialogAndState()
	local idx = ResolveItemIdxFromActiveRow()
	if dlg and idx > 0 then Shopkeeper.AdjustCartItem(dlg, idx, 10) end
end

function Shopkeeper.OnRowMax()
	local dlg, st = ResolveDialogAndState()
	local idx = ResolveItemIdxFromActiveRow()
	local it  = st and st.items and st.items[idx]
	if dlg and it then Shopkeeper.AdjustCartItem(dlg, idx, 0, it.totalQuantity) end
end

function Shopkeeper.OnItemDoubleClick()
	Shopkeeper.OnRowPlus1()
end

function Shopkeeper.OnRowInputQty()
	local dlg, st = ResolveDialogAndState()
	local idx = ResolveItemIdxFromActiveRow()
	local it  = st and st.items and st.items[idx]
	if not dlg or not it or not RenameWindow or not RenameWindow.Create then return end

	RenameWindow.Create({
		title    = W((st.isSelling and "売却数の指定: " or "購入数の指定: ") .. (it.name or "")),
		subtitle = W(string.format("個数を入力してください (0 〜 %d):", it.totalQuantity)),
		text     = W(tostring(st.cart[idx] or 0)),
		maxChars = 6,
		id       = idx,
		callfunction = function(_, textW)
			local n = tonumber(S(textW))
			if n ~= nil then
				Shopkeeper.AdjustCartItem(dlg, idx, 0, n)
			end
		end,
	})
end

function Shopkeeper.OnItemRightClick()
	local _, st = ResolveDialogAndState()
	local idx = ResolveItemIdxFromActiveRow()
	local it  = st and st.items and st.items[idx]
	if not st or not it or not ContextMenu then return end

	local cat = st.isSelling and "sel" or "buy"
	ContextMenu.CleanUp()
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(string.format("★ 『%s』を%sリストに登録 (色不問)", it.name or "", st.isSelling and "自動売却" or "自動購入")),
		0, "shop_reg_anyhue", { cat = cat, it = it }, false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W(string.format("★ 『%s』をこの色 (#%d) 限定で登録", it.name or "", it.hue or 0)),
		0, "shop_reg_hue", { cat = cat, it = it }, false
	)
	ContextMenu.ActivateLuaContextMenu(function(code, p)
		if not p or not Artemis.Agents then return end
		local defQ = (p.cat == "buy") and math.max(20, p.it.totalQuantity or 20) or 0
		if code == "shop_reg_anyhue" then
			Artemis.Agents.AddOrUpdateItemRule(p.cat, p.it.type, -1, defQ, p.it.name)
		elseif code == "shop_reg_hue" then
			Artemis.Agents.AddOrUpdateItemRule(p.cat, p.it.type, p.it.hue or 0, defQ, p.it.name)
		end
	end)
end

function Shopkeeper.ItemMouseOver()
	local dlg, st = ResolveDialogAndState()
	local idx = ResolveItemIdxFromActiveRow()
	local it  = st and st.items and st.items[idx]
	if not dlg or not it or not it.id or it.id == 0 or not ItemProperties then return end
	ItemProperties.SetActiveItem({
		windowName = dlg,
		itemId     = it.id,
		itemType   = WindowData.ItemProperties.TYPE_ITEM,
		detail     = ItemProperties.DETAIL_LONG,
	})
end

function Shopkeeper.ClearMouseOverItem()
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	end
end

function Shopkeeper.OnSearchChanged()
	local dlg, st = ResolveDialogAndState()
	if not dlg or not st then return end
	local wTxt = TextEditBoxGetText(dlg .. "SearchEdit")
	st.searchQuery = S(wTxt)
	Shopkeeper.RenderItemRows(dlg)
end

function Shopkeeper.OnClearSearch()
	local dlg, st = ResolveDialogAndState()
	if not dlg or not st then return end
	st.searchQuery = ""
	if DoesWindowNameExist(dlg .. "SearchEdit") then
		TextEditBoxSetText(dlg .. "SearchEdit", L"")
	end
	Shopkeeper.RenderItemRows(dlg)
end

function Shopkeeper.OnClearAllCart()
	local dlg, st = ResolveDialogAndState()
	if not dlg or not st then return end
	st.cartById = {}
	for idx = 1, #st.items do
		st.cart[idx] = 0
	end
	Shopkeeper.RenderItemRows(dlg)
end

function Shopkeeper.ApplyAgentToState(st, profileIdx, silentIfZero)
	if not st or not Artemis.Agents or not Artemis.Agents.ComputeVendorCartQuantities then return 0 end
	local newCart, matchedCount = Artemis.Agents.ComputeVendorCartQuantities(st.isSelling, st.items, profileIdx)
	st.cartById = {}
	for idx = 1, #st.items do
		local q  = newCart[idx] or 0
		local it = st.items[idx]
		st.cart[idx] = q
		if it and it.id and it.id ~= 0 then
			st.cartById[it.id] = q
		end
	end
	Shopkeeper.RenderItemRows(st.win)
	if matchedCount > 0 then
		if PrintWStringToChatWindow and SystemData and SystemData.ChatLogFilters then
			pcall(
				PrintWStringToChatWindow,
				W(string.format("[Agent] %sカートへ %d 個を自動入力しました（右下の確定ボタンで決済します）。", st.isSelling and "売却" or "購入", matchedCount)),
				SystemData.ChatLogFilters.SYSTEM
			)
		end
	elseif not silentIfZero and PrintWStringToChatWindow and SystemData and SystemData.ChatLogFilters then
		pcall(
			PrintWStringToChatWindow,
			W("[Agent] 一致する売買登録アイテムがこのベンダーにはありませんでした。"),
			SystemData.ChatLogFilters.SYSTEM
		)
	end
	return matchedCount
end

function Shopkeeper.OnRunVendorAgent()
	local _, st = ResolveDialogAndState()
	if st then
		Shopkeeper.ApplyAgentToState(st, nil, false)
	end
end

function Shopkeeper.RunActiveAgentFromHub(isSellMode)
	for _, st in pairs(Shopkeeper.OpenWindows) do
		if (st.isSelling == true) == (isSellMode == true) then
			Shopkeeper.ApplyAgentToState(st, nil, false)
			return
		end
	end
end

function Shopkeeper.OnRightClickVendorAgent()
	local _, st = ResolveDialogAndState()
	if not st or not ContextMenu or not Artemis.Agents then return end
	local cat = st.isSelling and "sel" or "buy"
	ContextMenu.CleanUp()
	for p = 1, Artemis.Agents.MAX_PROFILES do
		local pr = Artemis.Agents.Profiles[cat] and Artemis.Agents.Profiles[cat][p]
		ContextMenu.CreateLuaContextMenuItemWithString(
			W(string.format("プロファイル %d を反映: %s (%d件)", p, pr and pr.name or "", pr and #(pr.rules or {}) or 0)),
			0, "shop_ag_p_" .. tostring(p), { st = st, cat = cat, p = p }, (Artemis.Agents.ActiveProfile[cat] == p)
		)
	end
	ContextMenu.CreateLuaContextMenuItemWithString(W("⚙ 自動売買リスト管理を開く"), 0, "shop_ag_open", { isSell = st.isSelling }, false)
	ContextMenu.ActivateLuaContextMenu(function(code, param)
		if not param then return end
		if code == "shop_ag_open" then
			Artemis.Agents.OpenTab("vendor", param.isSell and "sell" or "buy")
		elseif type(code) == "string" and string.find(code, "^shop_ag_p_") then
			Artemis.Agents.SetActiveProfile(param.cat, param.p)
			Shopkeeper.ApplyAgentToState(param.st, param.p, false)
		end
	end)
end

function Shopkeeper.OnOpenAgentHub()
	local _, st = ResolveDialogAndState()
	if Artemis.Agents and Artemis.Agents.OpenTab then
		Artemis.Agents.OpenTab("vendor", (st and st.isSelling) and "sell" or "buy")
	end
end

function Shopkeeper.OnVendorAgentTooltip()
	local dlg, st = ResolveDialogAndState()
	if not dlg or not ItemProperties then return end
	ItemProperties.SetActiveItem({
		windowName = SystemData.ActiveWindow.name,
		itemId     = 5706,
		itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
		title      = W(st and st.isSelling and "自動売却エージェント (Sell Agent)" or "自動購入エージェント (Buy Agent)"),
		body       = W("左クリック: 登録済みの売買リストを0.00秒でカートへ一括入力します。\n右クリック: プロファイル 1〜5 の切替・編集画面を開きます。\n※商品行を右クリックすると、その場で自動売買リストへ追加できます！"),
	})
end

function Shopkeeper.OnOpenAgentHubTooltip()
	if not ItemProperties then return end
	ItemProperties.SetActiveItem({
		windowName = SystemData.ActiveWindow.name,
		itemId     = 5706,
		itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
		title      = W("自動売買リストの編集"),
		body       = W("エージェント管理画面の『③ 自動売買 (店)』タブを開き、購入・売却リストを編集します。"),
	})
end

----------------------------------------------------------------
-- 5. Atomic C++ AcceptOffer Submission (SHOP_OFFER_ACCEPT)
----------------------------------------------------------------
function Shopkeeper.OnAcceptOffer()
	local dlg, st = ResolveDialogAndState()
	if not dlg or not st then return end

	WindowData = WindowData or {}
	WindowData.ShopData = WindowData.ShopData or {}
	if type(WindowData.ShopData.OfferIds) ~= "table" then
		WindowData.ShopData.OfferIds = {}
	else
		for k in pairs(WindowData.ShopData.OfferIds) do
			WindowData.ShopData.OfferIds[k] = nil
		end
	end
	if type(WindowData.ShopData.OfferQuantities) ~= "table" then
		WindowData.ShopData.OfferQuantities = {}
	else
		for k in pairs(WindowData.ShopData.OfferQuantities) do
			WindowData.ShopData.OfferQuantities[k] = nil
		end
	end

	local sellIndex = 1
	for idx = 1, #st.items do
		local q  = tonumber(st.cart[idx]) or 0
		local it = st.items[idx]
		if it and q > 0 and it.id and it.id ~= 0 then
			WindowData.ShopData.OfferIds[sellIndex]        = it.id
			WindowData.ShopData.OfferQuantities[sellIndex] = q
			sellIndex = sellIndex + 1
		end
	end
	WindowData.ShopData.OfferAccepted = (sellIndex > 1)

	-- Also mirror to per-merchant table if any caller/mock inspected WindowData.ShopData[merchantId]
	if st.merchantId and type(WindowData.ShopData[st.merchantId]) == "table" then
		WindowData.ShopData[st.merchantId].OfferIds        = WindowData.ShopData.OfferIds
		WindowData.ShopData[st.merchantId].OfferQuantities = WindowData.ShopData.OfferQuantities
		WindowData.ShopData[st.merchantId].OfferAccepted   = (sellIndex > 1)
	end

	if sellIndex > 1 then
		st.offerAccepted = true
		if Artemis and Artemis.RareDropAlert and Artemis.RareDropAlert.NotifyTradeOrShopActivity then
			pcall(Artemis.RareDropAlert.NotifyTradeOrShopActivity, "shop", 3.5)
		end
		if BroadcastEvent and SystemData and SystemData.Events and SystemData.Events.SHOP_OFFER_ACCEPT then
			BroadcastEvent(SystemData.Events.SHOP_OFFER_ACCEPT)
		end
	end

	if DoesWindowNameExist(dlg) then
		if WindowAssignFocus and DoesWindowNameExist(dlg .. "SearchEdit") then
			pcall(WindowAssignFocus, dlg .. "SearchEdit", false)
		end
		DestroyWindow(dlg)
	end
end

function Shopkeeper.ApplyTheme()
	for win, _ in pairs(Shopkeeper.OpenWindows) do
		if DoesWindowNameExist(win) then
			Shopkeeper.ApplyWindowChrome(win)
			Shopkeeper.RenderItemRows(win)
		end
	end
end
