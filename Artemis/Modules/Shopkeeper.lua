----------------------------------------------------------------
-- Artemis Modern NPC Vendor Window (Buy / Sell + Instant Agent Cart)
-- File: Modules/Shopkeeper.lua
--
-- Features:
-- 1. Replaces legacy broken Default UI Shopkeeper cleanly under Modules/
--    while keeping Source/ untouched.
-- 2. Full ThemeManager support (Dark & Light Parchment themes).
-- 3. Live keyword search, [-10][-1][数量入力][+1][+10][Max][0] steppers,
--    double-click +1, right-click "Add this item directly to Buy/Sell Agent".
-- 4. 0.00s Instant Buy/Sell Agent Cart Application + AutoVendorAgent hook.
-- 5. Zero PlayerStatus unregistration & safe ObjectInfo reference cleanup.
----------------------------------------------------------------

Shopkeeper = {}

Shopkeeper.OpenWindows     = {} -- [winName] = { merchantId, isSelling, items = {}, cart = {}, rowCount = 0, autoApplied = false }
Shopkeeper.ActiveMerchant  = nil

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
		return WStringToString(val) or ""
	end
	return tostring(val)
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

local function StyleFlatBtn(btnName, style, labelText, winW, winH)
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

	if DoesWindowNameExist(btnName .. "Border") then
		WindowSetTintColor(btnName .. "Border", bdr.r, bdr.g, bdr.b)
		WindowSetAlpha(btnName .. "Border", bdr.a or 0.96)
	end
	if DoesWindowNameExist(btnName .. "BG") then
		WindowSetTintColor(btnName .. "BG", bg.r, bg.g, bg.b)
		WindowSetAlpha(btnName .. "BG", bg.a or 0.94)
	end
	if DoesWindowNameExist(btnName .. "Label") then
		local sc = 0.80
		WindowSetScale(btnName .. "Label", sc)
		if winW and winH then
			WindowSetDimensions(btnName .. "Label", math.floor(math.max(10, winW - 4) / sc + 0.5), math.floor(math.max(10, winH - 4) / sc + 0.5))
		end
		LabelSetTextColor(btnName .. "Label", txt.r, txt.g, txt.b)
		if labelText ~= nil then
			LabelSetText(btnName .. "Label", W(labelText))
		end
	end
end

local function ResolveDialogAndState()
	local dlg = WindowUtils and WindowUtils.GetActiveDialog and WindowUtils.GetActiveDialog() or nil
	if not dlg or not Shopkeeper.OpenWindows[dlg] then
		for k, _ in pairs(Shopkeeper.OpenWindows) do
			if DoesWindowNameExist(k) then
				dlg = k
				break
			end
		end
	end
	return dlg, dlg and Shopkeeper.OpenWindows[dlg] or nil
end

local function ResolveItemIdxFromActiveRow()
	local wnd = (SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name) or ""
	local parentRow = string.match(wnd, "^(.-Row%d+)")
	if parentRow and DoesWindowNameExist(parentRow) then
		return WindowGetId(parentRow) or 0
	end
	return WindowGetId(wnd) or 0
end

----------------------------------------------------------------
-- 1. Window Lifecycle & C++ ShopData Subscription
----------------------------------------------------------------
function Shopkeeper.Initialize()
	local win = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not win or win == "" or win == "Root" or not string.find(win, "Shopkeeper", 1, true) then
		return
	end
	if not DoesWindowNameExist(win) then
		return
	end
	local id  = SystemData.DynamicWindowId or WindowGetId(win) or 0
	WindowSetId(win, id)

	Shopkeeper.OpenWindows[win] = {
		win          = win,
		merchantId   = id,
		isSelling    = false,
		items        = {},
		cart         = {},
		registered   = {},
		rowPoolCount = 0,
		searchQuery  = "",
		autoApplied  = false,
	}
	Shopkeeper.ActiveMerchant = win

	if WindowUtils and WindowUtils.RestoreWindowPosition then
		pcall(WindowUtils.RestoreWindowPosition, win, false, "ShopkeeperWindow")
	end

	if WindowData and WindowData.ShopData and WindowData.ShopData.Event then
		WindowRegisterEventHandler(win, WindowData.ShopData.Event, "Shopkeeper.UpdateShopData")
	end
	if id ~= 0 and RegisterWindowData and WindowData and WindowData.ShopData and WindowData.ShopData.Type then
		pcall(RegisterWindowData, WindowData.ShopData.Type, id)
	end

	Shopkeeper.ApplyWindowChrome(win)
	Shopkeeper.RefreshMerchantData(win)
end

function Shopkeeper.Shutdown()
	local win = SystemData.ActiveWindow.name
	local st  = Shopkeeper.OpenWindows[win]

	if WindowUtils and WindowUtils.SaveWindowPosition then
		pcall(WindowUtils.SaveWindowPosition, win, false, "ShopkeeperWindow")
	end

	if st then
		if st.merchantId and st.merchantId ~= 0 then
			if WindowData and WindowData.ShopData and WindowData.ShopData[st.merchantId] then
				WindowData.ShopData[st.merchantId].OfferAccepted = false
			end
			if UnregisterWindowData then
				pcall(UnregisterWindowData, WindowData.ShopData.Type, st.merchantId)
			end
		end
		if st.registered and UnregisterWindowData then
			for oid, _ in pairs(st.registered) do
				local canUnreg = true
				if ContainerWindow and ContainerWindow.CanUnregisterObjectInfo then
					canUnreg = ContainerWindow.CanUnregisterObjectInfo(oid)
				end
				if canUnreg then
					pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, oid)
				end
			end
		end
	end

	Shopkeeper.OpenWindows[win] = nil
	if Shopkeeper.ActiveMerchant == win then
		Shopkeeper.ActiveMerchant = nil
	end
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	end
end

function Shopkeeper.CloseWindow()
	local dlg = ResolveDialogAndState()
	if dlg and DoesWindowNameExist(dlg) then
		DestroyWindow(dlg)
	end
end

----------------------------------------------------------------
-- 2. Theme Chrome & Merchant Inventory Rendering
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
		LabelSetTextColor(win .. "Title", acc.r, acc.g, acc.b)
		LabelSetText(win .. "Title", W(isSelling and "NPCベンダー 売却 (Vendor Sell)" or "NPCベンダー 購入 (Vendor Buy)"))
	end

	StyleFlatBtn(win .. "OpenHubBtn", "default", "⚙ 自動売買リスト", 124, 22)
	StyleFlatBtn(win .. "CloseBtn", "danger", "X", 22, 22)
	StyleFlatBtn(win .. "ClearSearchBtn", "default", "解除", 52, 26)
	StyleFlatBtn(win .. "AgentApplyBtn", "warning", isSelling and "★ 自動売却リスト反映" or "★ 自動購入リスト反映", 166, 26)
	StyleFlatBtn(win .. "ClearCartBtn", "default", "カート全クリア", 110, 26)
	StyleFlatBtn(win .. "AcceptBtn", "success", isSelling and "▶ 売却を確定する" or "▶ 購入を確定する", 164, 32)
end

function Shopkeeper.UpdateShopData()
	local id = WindowData.UpdateInstanceId
	for win, st in pairs(Shopkeeper.OpenWindows) do
		if st.merchantId == id then
			Shopkeeper.RefreshMerchantData(win)
		end
	end
end

function Shopkeeper.RefreshMerchantData(win)
	local st = Shopkeeper.OpenWindows[win]
	if not st or not st.merchantId or st.merchantId == 0 then return end

	local shop = WindowData and WindowData.ShopData and WindowData.ShopData[st.merchantId]
	if not shop then return end

	st.isSelling = (shop.IsSelling == true)
	st.items     = {}

	local rawList = shop.SellItems or shop.Items or {}
	if type(rawList) == "table" then
		for idx = 1, #rawList do
			local src = rawList[idx]
			if src and (tonumber(src.id) or 0) ~= 0 then
				local oid   = tonumber(src.id) or 0
				local oType = tonumber(src.type) or 0
				local oHue  = tonumber(src.hue) or 0
				local nameW = src.name or L""

				if (oType == 0 or nameW == L"") and WindowData.ObjectInfo then
					if not WindowData.ObjectInfo[oid] and RegisterWindowData then
						pcall(RegisterWindowData, WindowData.ObjectInfo.Type, oid)
						st.registered[oid] = true
					end
					local inf = WindowData.ObjectInfo[oid]
					if inf then
						if oType == 0 then oType = tonumber(inf.objectType) or 0 end
						if oHue == 0  then oHue  = tonumber(inf.hueId) or 0 end
						if nameW == L"" and inf.name then nameW = inf.name end
					end
				end

				local nameStr = S(nameW)
				if nameStr == "" and Artemis.Agents and Artemis.Agents.ResolveItemName then
					nameStr = Artemis.Agents.ResolveItemName(oType)
				end

				local totalQ = tonumber(src.totalQuantity or src.quantity) or 0
				local price  = tonumber(src.price or src.value) or 0

				st.items[idx] = {
					index         = idx,
					id            = oid,
					type          = oType,
					hue           = oHue,
					name          = nameStr,
					totalQuantity = math.max(0, totalQ),
					price         = math.max(0, price),
				}
				if st.cart[idx] == nil then
					st.cart[idx] = tonumber(src.buyQuantity) or 0
				else
					st.cart[idx] = math.min(st.cart[idx], math.max(0, totalQ))
				end
			end
		end
	end

	Shopkeeper.ApplyWindowChrome(win)

	-- AutoVendorAgent: automatically fill cart once on open if enabled!
	if not st.autoApplied and #st.items > 0 then
		st.autoApplied = true
		local autoV = Artemis.Settings and Artemis.Settings.Get and Artemis.Settings.Get("ActionGate", "AutoVendorAgent", false) == true
		if autoV then
			Shopkeeper.ApplyAgentToState(st, nil, true)
		end
	end

	Shopkeeper.RenderItemRows(win)
end

function Shopkeeper.RenderItemRows(win)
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

	local scrollWin   = win .. "ScrollWin"
	local scrollChild = scrollWin .. "ScrollChild"
	local qLower      = string.lower(st.searchQuery or "")

	local visIdx = 0
	local prevRow = nil

	for idx = 1, #st.items do
		local it = st.items[idx]
		if it and it.totalQuantity > 0 then
			local match = (qLower == "") or (string.find(string.lower(it.name or ""), qLower, 1, true) ~= nil)
			if match then
				visIdx = visIdx + 1
				local rowName = scrollChild .. "Row" .. tostring(visIdx)
				if visIdx > st.rowPoolCount then
					CreateWindowFromTemplate(rowName, "ShopItemTemplate", scrollChild)
					st.rowPoolCount = visIdx
				end
				WindowSetId(rowName, idx)
				WindowClearAnchors(rowName)
				if not prevRow then
					WindowAddAnchor(rowName, "topleft", scrollChild, "topleft", 0, 0)
				else
					WindowAddAnchor(rowName, "bottomleft", prevRow, "topleft", 0, 2)
				end
				prevRow = rowName
				WindowSetShowing(rowName, true)

				local cartQ = st.cart[idx] or 0
				local bgCol = (cartQ > 0) and selBg or ((visIdx % 2 == 1) and oddBg or evenBg)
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

				WindowSetScale(rowName .. "Name", 0.78)
				LabelSetTextColor(rowName .. "Name", priCol.r, priCol.g, priCol.b)
				LabelSetText(rowName .. "Name", W(it.name or ""))

				WindowSetScale(rowName .. "CostStock", 0.70)
				LabelSetTextColor(rowName .. "CostStock", secCol.r, secCol.g, secCol.b)
				LabelSetText(
					rowName .. "CostStock",
					W(string.format("単価: %s GP  |  在庫: %d 個  [右クリック:自動売買登録]", FormatGold(it.price), it.totalQuantity))
				)

				StyleFlatBtn(rowName .. "BtnZero", "default", "0", 26, 24)
				StyleFlatBtn(rowName .. "BtnM10", "default", "-10", 32, 24)
				StyleFlatBtn(rowName .. "BtnM1", "default", "-1", 26, 24)
				StyleFlatBtn(rowName .. "BtnQty", cartQ > 0 and "primary" or "default", tostring(cartQ), 56, 24)
				StyleFlatBtn(rowName .. "BtnP1", "default", "+1", 26, 24)
				StyleFlatBtn(rowName .. "BtnP10", "default", "+10", 32, 24)
				StyleFlatBtn(rowName .. "BtnMax", "default", "全", 34, 24)
			end
		end
	end

	for k = visIdx + 1, st.rowPoolCount do
		local rName = scrollChild .. "Row" .. tostring(k)
		if DoesWindowNameExist(rName) then
			WindowSetShowing(rName, false)
		end
	end

	WindowSetDimensions(scrollChild, 530, math.max(46, visIdx * 46))
	ScrollWindowUpdateScrollRect(scrollWin)

	Shopkeeper.UpdateTotalSummary(win)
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
	WindowSetScale(win .. "TotalLbl", 0.80)
	LabelSetTextColor(win .. "TotalLbl", col.r, col.g, col.b)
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
end

----------------------------------------------------------------
-- 3. Row Interaction, Search & Agent Integration
----------------------------------------------------------------
function Shopkeeper.AdjustCartItem(win, itemIdx, delta, setExact)
	local st = Shopkeeper.OpenWindows[win]
	local it = st and st.items and st.items[itemIdx]
	if not st or not it then return end

	local cur = st.cart[itemIdx] or 0
	local nxt = (setExact ~= nil) and setExact or (cur + delta)
	nxt = math.max(0, math.min(it.totalQuantity, math.floor(tonumber(nxt) or 0)))
	st.cart[itemIdx] = nxt

	local shop = WindowData and WindowData.ShopData and WindowData.ShopData[st.merchantId]
	if shop and shop.SellItems and shop.SellItems[itemIdx] then
		shop.SellItems[itemIdx].buyQuantity = nxt
	elseif shop and shop.Items and shop.Items[itemIdx] then
		shop.Items[itemIdx].buyQuantity = nxt
	end

	Shopkeeper.RenderItemRows(win)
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
	for idx = 1, #st.items do
		st.cart[idx] = 0
	end
	Shopkeeper.RenderItemRows(dlg)
end

function Shopkeeper.ApplyAgentToState(st, profileIdx, silentIfZero)
	if not st or not Artemis.Agents or not Artemis.Agents.ComputeVendorCartQuantities then return 0 end
	local newCart, matchedCount = Artemis.Agents.ComputeVendorCartQuantities(st.isSelling, st.items, profileIdx)
	for idx = 1, #st.items do
		st.cart[idx] = newCart[idx] or 0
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
-- 4. Atomic C++ AcceptOffer Submission
----------------------------------------------------------------
function Shopkeeper.OnAcceptOffer()
	local dlg, st = ResolveDialogAndState()
	if not dlg or not st or not st.merchantId or st.merchantId == 0 then return end

	local shop = WindowData and WindowData.ShopData and WindowData.ShopData[st.merchantId]
	if not shop then
		DestroyWindow(dlg)
		return
	end

	local reqIds  = {}
	local reqQtys = {}
	local count   = 0
	for idx = 1, #st.items do
		local q  = tonumber(st.cart[idx]) or 0
		local it = st.items[idx]
		if it and q > 0 and it.id and it.id ~= 0 then
			count = count + 1
			reqIds[count]  = it.id
			reqQtys[count] = q
		end
	end

	if count > 0 then
		shop.OfferIds        = reqIds
		shop.OfferQuantities = reqQtys
		shop.OfferAccepted   = true
		BroadcastEvent(SystemData.Events.SHOP_OFFER_ACCEPT)
	else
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
