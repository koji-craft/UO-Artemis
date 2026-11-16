----------------------------------------------------------------
-- Artemis Secure Player-to-Player Trade Module
-- File: Modules/TradeWindow.lua
--
-- Priority override for Source/TradeWindow.lua.
-- Provides a flat-dark 2-column Secure Trade UI with:
-- 1. Immediate Gold/Platinum sync on OnTextChanged (fixes Default UI's
--    OnKeyDown last-digit omission bug).
-- 2. Quick Gold stepper buttons ([0クリア] [+10k] [+100k] [+1M] [+10M]).
-- 3. Drag-out support (OnLButtonDown) so items placed into My Offer
--    can be picked back up and returned to the player's backpack.
-- 4. Rich 2-line item rows (Bank Check value, Insured/Blessed status,
--    stack quantity badge, and OPL property summary).
-- 5. 1.5-second Anti-Scam Modification Cooldown & Amber highlight
--    when the trading partner alters offered items or currency.
-- 6. Zero idle OnUpdate overhead and pooled row reuse.
----------------------------------------------------------------

TradeWindow = {}
TradeWindow.TradeInfo = {}
TradeWindow.RegisteredItems = {}
TradeWindow.OpenContainers = {}
TradeWindow.NumCreatedSlots = {}

-- My Offer, Their Offer, Accept, Cancel, Waiting, Accepted, Offer, Trade
TradeWindow.StringText = { 1077713, 3000145, 1013076, 1006045, 1077715, 1077716, 1077714, 1077728 }

local PLATINUM_SIZE = 1000000000
local SAFETY_COOLDOWN_SEC = 1.5

local function W(str)
	if type(str) == "wstring" then
		return str
	end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(str or ""))
	end
	if CustomMod and CustomMod.W then
		return CustomMod.W(tostring(str or ""))
	end
	return StringToWString(tostring(str or ""))
end

local function FormatCommas(val)
	local n = math.floor(tonumber(val) or 0)
	if WindowUtils and WindowUtils.AddCommasToNumber then
		local ok, res = pcall(WindowUtils.AddCommasToNumber, n)
		if ok and res then
			return W(res)
		end
	end
	local s = tostring(n)
	while true do
		local k
		s, k = string.gsub(s, "^(-?%d+)(%d%d%d)", "%1,%2")
		if k == 0 then break end
	end
	return W(s)
end

local function SetFlatButtonLabel(btnName, textW, r, g, b)
	if not btnName or not DoesWindowNameExist(btnName) then
		return
	end
	local lbl = btnName .. "Label"
	if DoesWindowNameExist(lbl) then
		local bw, bh = WindowGetDimensions(btnName)
		if bw and bh and bw > 4 and bh > 4 then
			WindowSetDimensions(lbl, bw - 4, bh - 4)
		end
		LabelSetText(lbl, textW or L"")
		if r and g and b then
			LabelSetTextColor(lbl, r, g, b)
		end
	else
		ButtonSetText(btnName, textW or L"")
	end
end

local function StyleFlatButton(btnName, bgR, bgG, bgB, bdrR, bdrG, bdrB, txtR, txtG, txtB, alpha)
	if not btnName or not DoesWindowNameExist(btnName) then
		return
	end
	if DoesWindowNameExist(btnName .. "Border") then
		WindowSetTintColor(btnName .. "Border", bdrR or 70, bdrG or 90, bdrB or 120)
		WindowSetAlpha(btnName .. "Border", alpha or 0.95)
	end
	if DoesWindowNameExist(btnName .. "BG") then
		WindowSetTintColor(btnName .. "BG", bgR or 24, bgG or 34, bgB or 50)
		WindowSetAlpha(btnName .. "BG", alpha or 0.95)
	end
	if DoesWindowNameExist(btnName .. "Label") and txtR and txtG and txtB then
		LabelSetTextColor(btnName .. "Label", txtR, txtG, txtB)
	end
end

local function ResolveRootTradeWindow(winName)
	local cur = winName or (SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name) or ""
	while cur and cur ~= "" and cur ~= "Root" do
		if TradeWindow.TradeInfo[cur] ~= nil or string.find(cur, "^TradeWindow") then
			if TradeWindow.TradeInfo[cur] ~= nil then
				return cur
			end
		end
		if not WindowGetParent then break end
		local ok, parent = pcall(WindowGetParent, cur)
		if not ok or not parent or parent == "" or parent == cur then
			break
		end
		cur = parent
	end
	for wName, _ in pairs(TradeWindow.OpenContainers) do
		if DoesWindowNameExist(wName) then
			return wName
		end
	end
	return winName
end

----------------------------------------------------------------
-- Theme & Visual Styling
----------------------------------------------------------------
function TradeWindow.ApplyTheme(this)
	if not this or not DoesWindowNameExist(this) then
		return
	end

	local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local wbg  = T.WindowBG     or { r = 12, g = 17, b = 27, a = 0.94 }
	local hdr  = T.HeaderBG     or { r = 20, g = 29, b = 46, a = 0.98 }
	local card = T.CardBG       or { r = 17, g = 24, b = 38, a = 0.92 }
	local bdr  = T.WindowBorder or { r = 62, g = 82, b = 112, a = 0.98 }
	local acc  = T.Accent       or { r = 56, g = 189, b = 248 }
	local bgR, bgG, bgB       = wbg.r or 12,  wbg.g or 17,  wbg.b or 27
	local hdrR, hdrG, hdrB    = hdr.r or 20,  hdr.g or 29,  hdr.b or 46
	local cardR, cardG, cardB = card.r or 17, card.g or 24, card.b or 38
	local bdrR, bdrG, bdrB    = bdr.r or 62,  bdr.g or 82,  bdr.b or 112
	local accR, accG, accB    = acc.r or 56,  acc.g or 189, acc.b or 248
	local bgAlpha = tonumber(wbg.a) or 0.94

	if DoesWindowNameExist(this .. "FrameBorder") then
		WindowSetTintColor(this .. "FrameBorder", bdrR, bdrG, bdrB)
		WindowSetAlpha(this .. "FrameBorder", 0.98)
	end
	if DoesWindowNameExist(this .. "FrameBG") then
		WindowSetTintColor(this .. "FrameBG", bgR, bgG, bgB)
		WindowSetAlpha(this .. "FrameBG", bgAlpha)
	end
	if DoesWindowNameExist(this .. "FrameBGStripe") then
		local stripeA = tonumber(T.StripeAlpha) or 0.0
		WindowSetAlpha(this .. "FrameBGStripe", stripeA)
	end
	if DoesWindowNameExist(this .. "HeaderBar") then
		WindowSetTintColor(this .. "HeaderBar", hdrR, hdrG, hdrB)
		WindowSetAlpha(this .. "HeaderBar", 0.98)
	end
	if DoesWindowNameExist(this .. "HeaderAccent") then
		WindowSetTintColor(this .. "HeaderAccent", accR, accG, accB)
		WindowSetAlpha(this .. "HeaderAccent", 0.95)
	end

	-- Close Button
	SetFlatButtonLabel(this .. "CloseBtn", W("×"), 255, 215, 215)
	StyleFlatButton(this .. "CloseBtn", 125, 28, 38, 210, 70, 80, 255, 220, 220, 0.95)

	-- Balance Bar
	if DoesWindowNameExist(this .. "BalanceDescFrame") then
		WindowSetTintColor(this .. "BalanceDescFrame", bdrR, bdrG, bdrB)
		WindowSetAlpha(this .. "BalanceDescFrame", 0.90)
	end
	if DoesWindowNameExist(this .. "BalanceDescBG") then
		WindowSetTintColor(this .. "BalanceDescBG", cardR, cardG, cardB)
		WindowSetAlpha(this .. "BalanceDescBG", 0.92)
	end

	-- Column Section Headers
	if DoesWindowNameExist(this .. "ItemDescLeftBG") then
		WindowSetTintColor(this .. "ItemDescLeftBG", 18, 44, 68)
		WindowSetAlpha(this .. "ItemDescLeftBG", 0.94)
	end
	if DoesWindowNameExist(this .. "ItemDescRightBG") then
		WindowSetTintColor(this .. "ItemDescRightBG", 58, 38, 20)
		WindowSetAlpha(this .. "ItemDescRightBG", 0.94)
	end

	-- Sub-panels (PlayerList, TraderList, Gold Panels, Accept Panels)
	local subPanels = {
		this .. "PlayerList",
		this .. "TraderList",
		this .. "PlayerAcceptGold",
		this .. "PlayerWaitingGold",
		this .. "PlayerAccept",
		this .. "TradeAccept",
	}
	for _, panel in ipairs(subPanels) do
		if DoesWindowNameExist(panel .. "Frame") then
			WindowSetTintColor(panel .. "Frame", bdrR, bdrG, bdrB)
			WindowSetAlpha(panel .. "Frame", 0.92)
		end
		if DoesWindowNameExist(panel .. "BG") then
			WindowSetTintColor(panel .. "BG", cardR, cardG, cardB)
			WindowSetAlpha(panel .. "BG", 0.92)
		end
	end

	-- Input field wells
	local goldPanel = this .. "PlayerAcceptGold"
	for _, kind in ipairs({ "GoldInput", "PlatInput" }) do
		if DoesWindowNameExist(goldPanel .. kind .. "Border") then
			WindowSetTintColor(goldPanel .. kind .. "Border", 56, 135, 190)
			WindowSetAlpha(goldPanel .. kind .. "Border", 0.95)
		end
		if DoesWindowNameExist(goldPanel .. kind .. "BG") then
			WindowSetTintColor(goldPanel .. kind .. "BG", 8, 12, 20)
			WindowSetAlpha(goldPanel .. kind .. "BG", 0.96)
		end
	end

	-- Quick Gold Buttons
	local quickBtns = {
		{ suffix = "BtnGoldClear", label = "0クリア", bg = { 62, 28, 34 }, bdr = { 155, 68, 78 }, txt = { 255, 205, 205 } },
		{ suffix = "BtnGold10k",   label = "+10k",    bg = { 24, 42, 62 }, bdr = { 64, 118, 168 }, txt = { 210, 235, 255 } },
		{ suffix = "BtnGold100k",  label = "+100k",   bg = { 24, 42, 62 }, bdr = { 64, 118, 168 }, txt = { 210, 235, 255 } },
		{ suffix = "BtnGold1m",    label = "+1M",     bg = { 48, 40, 18 }, bdr = { 175, 140, 52 }, txt = { 255, 230, 140 } },
		{ suffix = "BtnGold10m",   label = "+10M",    bg = { 58, 44, 16 }, bdr = { 210, 165, 60 }, txt = { 255, 238, 160 } },
	}
	for _, qb in ipairs(quickBtns) do
		local bName = goldPanel .. qb.suffix
		SetFlatButtonLabel(bName, W(qb.label), qb.txt[1], qb.txt[2], qb.txt[3])
		StyleFlatButton(bName, qb.bg[1], qb.bg[2], qb.bg[3], qb.bdr[1], qb.bdr[2], qb.bdr[3], qb.txt[1], qb.txt[2], qb.txt[3], 0.95)
	end

	TradeWindow.RefreshSafetyBanner(this)
end

function TradeWindow.ApplyAllOpenThemes()
	for wName, _ in pairs(TradeWindow.OpenContainers) do
		if DoesWindowNameExist(wName) then
			TradeWindow.ApplyTheme(wName)
		end
	end
end

----------------------------------------------------------------
-- Anti-Scam Modification Cooldown & Visual Banner
----------------------------------------------------------------
function TradeWindow.TriggerPartnerModifiedAlert(this, reasonText)
	local info = TradeWindow.TradeInfo[this]
	if not info then
		return
	end
	if not info._initialSyncDone then
		return
	end
	info.safetyCooldown = SAFETY_COOLDOWN_SEC
	info.lastAlertReason = reasonText or "相手が提示内容を変更しました"
	TradeWindow.RefreshSafetyBanner(this)
	TradeWindow.UpdateAcceptVisuals(this)
end

function TradeWindow.RefreshSafetyBanner(this)
	local info = TradeWindow.TradeInfo[this]
	if not info or not DoesWindowNameExist(this) then
		return
	end
	local waitGoldWin = this .. "PlayerWaitingGold"
	local bgWin = waitGoldWin .. "SafetyBG"
	local noteLbl = waitGoldWin .. "SafetyNote"
	local traderBorder = this .. "TraderListFrame"
	local waitBorder = waitGoldWin .. "Frame"

	local cd = tonumber(info.safetyCooldown) or 0
	if cd > 0 then
		if DoesWindowNameExist(bgWin) then
			WindowSetTintColor(bgWin, 110, 52, 14)
			WindowSetAlpha(bgWin, 0.95)
		end
		if DoesWindowNameExist(noteLbl) then
			local msg = string.format("⚠ %s (確認ロック %.1fs)", info.lastAlertReason or "相手が提示内容を変更", cd)
			LabelSetText(noteLbl, W(msg))
			LabelSetTextColor(noteLbl, 255, 220, 120)
		end
		if DoesWindowNameExist(traderBorder) then
			WindowSetTintColor(traderBorder, 245, 165, 45)
		end
		if DoesWindowNameExist(waitBorder) then
			WindowSetTintColor(waitBorder, 245, 165, 45)
		end
	else
		if DoesWindowNameExist(bgWin) then
			WindowSetTintColor(bgWin, 14, 22, 34)
			WindowSetAlpha(bgWin, 0.90)
		end
		if DoesWindowNameExist(noteLbl) then
			LabelSetText(noteLbl, W("※ 内容・金額変更時は双方の承認が自動解除されます"))
			LabelSetTextColor(noteLbl, 155, 175, 200)
		end
		local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
		local bdr = T.WindowBorder or { r = 62, g = 82, b = 112 }
		local bdrR = bdr.r or 62
		local bdrG = bdr.g or 82
		local bdrB = bdr.b or 112
		if DoesWindowNameExist(traderBorder) then
			WindowSetTintColor(traderBorder, bdrR, bdrG, bdrB)
		end
		if DoesWindowNameExist(waitBorder) then
			WindowSetTintColor(waitBorder, bdrR, bdrG, bdrB)
		end
	end
end

----------------------------------------------------------------
-- Lifecycle: Initialize / Shutdown / Close
----------------------------------------------------------------
function TradeWindow.OnCloseDialog()
	BroadcastEvent(SystemData.Events.TRADE_SEND_CLOSE_WINDOW)
end

function TradeWindow.OnCloseButtonClicked()
	local this = ResolveRootTradeWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	TradeWindow.OnCloseDialog()
	if this and DoesWindowNameExist(this) then
		DestroyWindow(this)
	end
end

function TradeWindow.OnCloseButtonTooltip()
	if Tooltips then
		Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, W("トレードをキャンセルして閉じる\n(投入したアイテムは自分のカバンへ戻ります)"))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function TradeWindow.Initialize()
	local this = SystemData.ActiveWindow.name
	local id = SystemData.DynamicWindowId
	WindowSetId(this, id)

	Interface = Interface or {}
	Interface.DestroyWindowOnClose = Interface.DestroyWindowOnClose or {}
	Interface.OnCloseCallBack = Interface.OnCloseCallBack or {}
	Interface.DestroyWindowOnClose[this] = true
	Interface.OnCloseCallBack[this] = TradeWindow.OnCloseDialog

	local raw = WindowData and WindowData.TradeInfo or {}
	local partnerNameW = L""
	if type(raw.tradeName) == "wstring" then
		partnerNameW = raw.tradeName
	elseif type(raw.tradeName) == "string" then
		partnerNameW = W(raw.tradeName)
		if GenericGump and GenericGump.DecodeUtf8WString then
			partnerNameW = GenericGump.DecodeUtf8WString(partnerNameW)
		end
	end

	TradeWindow.TradeInfo[this] = {
		containerId       = raw.containerId,
		containerId2      = raw.containerId2,
		playerName        = raw.playerName or L"",
		tradeName         = raw.tradeName or "",
		tradeNameW        = partnerNameW,
		containerIdAccept = (raw.containerIdAccept == true),
		containerId2Accept= (raw.containerId2Accept == true),
		myTradeGold       = tonumber(raw.myTradeGold) or 0,
		myTradePlat       = tonumber(raw.myTradePlat) or 0,
		myGoldBalance     = tonumber(raw.myGoldBalance) or 0,
		myPlatBalance     = tonumber(raw.myPlatBalance) or 0,
		theirTradeGold    = tonumber(raw.theirTradeGold) or 0,
		theirTradePlat    = tonumber(raw.theirTradePlat) or 0,
		safetyCooldown    = 0,
		_initialSyncDone  = false,
	}

	TradeWindow.OpenContainers[this] = true
	TradeWindow.NumCreatedSlots[this] = {}
	if TradeWindow.TradeInfo[this].containerId then
		TradeWindow.NumCreatedSlots[this][TradeWindow.TradeInfo[this].containerId] = 0
	end
	if TradeWindow.TradeInfo[this].containerId2 then
		TradeWindow.NumCreatedSlots[this][TradeWindow.TradeInfo[this].containerId2] = 0
	end

	-- Register C++ Trade & Container Events
	WindowRegisterEventHandler(this, SystemData.Events.TRADE_RECEIVE_CLOSE_WINDOW, "TradeWindow.CloseWindow")
	WindowRegisterEventHandler(this, SystemData.Events.TRADE_RECEIVE_ACCEPTMSG_WINDOW, "TradeWindow.AcceptMessage")
	WindowRegisterEventHandler(this, SystemData.Events.TRADE_RECEIVE_MODIFYGOLD_WINDOW, "TradeWindow.ModifyTheirGold")
	WindowRegisterEventHandler(this, SystemData.Events.TRADE_RECEIVE_BALANCE_WINDOW, "TradeWindow.UpdateBalance")

	if TradeWindow.TradeInfo[this].containerId then
		RegisterWindowData(WindowData.ContainerWindow.Type, TradeWindow.TradeInfo[this].containerId)
	end
	if TradeWindow.TradeInfo[this].containerId2 then
		RegisterWindowData(WindowData.ContainerWindow.Type, TradeWindow.TradeInfo[this].containerId2)
	end
	WindowRegisterEventHandler(this, WindowData.ContainerWindow.Event, "TradeWindow.MiniModelUpdate")
	WindowRegisterEventHandler(this, WindowData.ObjectInfo.Event, "TradeWindow.HandleUpdateObjectEvent")

	-- Header & Section Titles
	if DoesWindowNameExist(this .. "Title") then
		LabelSetText(this .. "Title", W("◆ プレイヤー間トレード (Secure Trade) — 取引相手: ") .. partnerNameW)
	end
	if DoesWindowNameExist(this .. "BalanceDescCaption") then
		LabelSetText(this .. "BalanceDescCaption", W("銀行口座残高 (Account Balance):"))
	end
	if DoesWindowNameExist(this .. "PlayerAcceptGoldGoldTag") then
		LabelSetText(this .. "PlayerAcceptGoldGoldTag", W("Gold:"))
	end
	if DoesWindowNameExist(this .. "PlayerAcceptGoldPlatTag") then
		LabelSetText(this .. "PlayerAcceptGoldPlatTag", W("Plat:"))
	end
	if DoesWindowNameExist(this .. "PlayerWaitingGoldGoldTag") then
		LabelSetText(this .. "PlayerWaitingGoldGoldTag", W("相手提示 Gold:"))
	end
	if DoesWindowNameExist(this .. "PlayerWaitingGoldPlatTag") then
		LabelSetText(this .. "PlayerWaitingGoldPlatTag", W("相手提示 Plat:"))
	end

	TradeWindow.UpdateColumnHeaders(this)

	-- Player & Partner Names
	if DoesWindowNameExist(this .. "PlayerAcceptName") then
		LabelSetText(this .. "PlayerAcceptName", W(TradeWindow.TradeInfo[this].playerName))
	end
	if DoesWindowNameExist(this .. "TradeAcceptName") then
		LabelSetText(this .. "TradeAcceptName", partnerNameW)
	end

	local playerButtonName = this .. "PlayerAcceptCheck"
	local tradeButtonName  = this .. "TradeAcceptCheck"
	if DoesWindowNameExist(playerButtonName) then
		ButtonSetStayDownFlag(playerButtonName, true)
	end
	if DoesWindowNameExist(tradeButtonName) then
		ButtonSetStayDownFlag(tradeButtonName, true)
	end

	-- Initialize Currency Fields
	TextEditBoxSetText(this .. "PlayerAcceptGoldAmountGold", L"0")
	LabelSetText(this .. "PlayerAcceptGoldAmountGoldWtihCommas", W("= 0 gp"))
	TextEditBoxSetText(this .. "PlayerAcceptGoldAmountPlat", L"0")
	LabelSetText(this .. "PlayerAcceptGoldAmountPlatWtihCommas", W("= 0 Plat"))

	LabelSetText(this .. "PlayerWaitingGoldAmountGold", W("0 gp"))
	LabelSetText(this .. "PlayerWaitingGoldAmountPlat", W("0 Plat"))

	-- Bind Gold (85843) & Platinum (85842) Icons
	local textureGold, goldx, goldy = GetIconData(85843)
	local texturePlat, platx, platy = GetIconData(85842)
	local goldImgs = {
		this .. "PlayerAcceptGoldImageGold",
		this .. "PlayerWaitingGoldImageGold",
		this .. "BalanceDescImageGold",
	}
	for _, imgWin in ipairs(goldImgs) do
		if DoesWindowNameExist(imgWin) and textureGold then
			DynamicImageSetTextureDimensions(imgWin, 40, 30)
			WindowSetDimensions(imgWin, 34, 24)
			DynamicImageSetTexture(imgWin, textureGold, goldx, goldy)
			DynamicImageSetTextureScale(imgWin, 0.85)
		end
	end
	local platImgs = {
		this .. "PlayerAcceptGoldImagePlat",
		this .. "PlayerWaitingGoldImagePlat",
		this .. "BalanceDescImagePlat",
	}
	for _, imgWin in ipairs(platImgs) do
		if DoesWindowNameExist(imgWin) and texturePlat then
			DynamicImageSetTextureDimensions(imgWin, 40, 30)
			WindowSetDimensions(imgWin, 34, 24)
			DynamicImageSetTexture(imgWin, texturePlat, platx, platy)
			DynamicImageSetTextureScale(imgWin, 0.85)
		end
	end

	TradeWindow.ApplyTheme(this)
	TradeWindow.UpdateBalanceForWindow(this)
	TradeWindow.ModifyTheirGoldForWindow(this, true)
	TradeWindow.AcceptMessageForWindow(this)

	if TradeWindow.TradeInfo[this].containerId then
		TradeWindow.UpdateContents(TradeWindow.TradeInfo[this].containerId, this, true)
	end
	if TradeWindow.TradeInfo[this].containerId2 then
		TradeWindow.UpdateContents(TradeWindow.TradeInfo[this].containerId2, this, true)
	end
	TradeWindow.TradeInfo[this]._initialSyncDone = true
end

function TradeWindow.UpdateColumnHeaders(this)
	local info = TradeWindow.TradeInfo[this]
	if not info then return end
	local myCount = 0
	local theirCount = 0
	if info.containerId and WindowData.ContainerWindow[info.containerId] then
		myCount = tonumber(WindowData.ContainerWindow[info.containerId].numItems) or 0
	end
	if info.containerId2 and WindowData.ContainerWindow[info.containerId2] then
		theirCount = tonumber(WindowData.ContainerWindow[info.containerId2].numItems) or 0
	end

	if DoesWindowNameExist(this .. "ItemDescMyOffer") then
		LabelSetText(this .. "ItemDescMyOffer", W(string.format("▼ 自分の提示内容 (My Offer) [%d 個]", myCount)))
	end
	if DoesWindowNameExist(this .. "ItemDescTradeOffer") then
		LabelSetText(this .. "ItemDescTradeOffer", W(string.format("▼ 相手の提示内容 (Their Offer) [%d 個]", theirCount)))
	end
end

function TradeWindow.UpdateBalanceForWindow(this)
	if not this or not DoesWindowNameExist(this) then return end
	local raw = WindowData and WindowData.TradeInfo or {}
	local info = TradeWindow.TradeInfo[this]
	local gBal = tonumber(raw.myGoldBalance) or (info and info.myGoldBalance) or 0
	local pBal = tonumber(raw.myPlatBalance) or (info and info.myPlatBalance) or 0
	if info then
		info.myGoldBalance = gBal
		info.myPlatBalance = pBal
	end
	if DoesWindowNameExist(this .. "BalanceDescBalanceGold") then
		LabelSetText(this .. "BalanceDescBalanceGold", FormatCommas(gBal) .. W(" gp"))
	end
	if DoesWindowNameExist(this .. "BalanceDescBalancePlat") then
		LabelSetText(this .. "BalanceDescBalancePlat", FormatCommas(pBal) .. W(" Plat"))
	end
end

function TradeWindow.UpdateBalance()
	local this = ResolveRootTradeWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	TradeWindow.UpdateBalanceForWindow(this)
end

function TradeWindow.ModifyTheirGoldForWindow(this, isInit)
	if not this or not DoesWindowNameExist(this) then return end
	local raw = WindowData and WindowData.TradeInfo or {}
	local info = TradeWindow.TradeInfo[this]
	local theirG = tonumber(raw.theirTradeGold) or 0
	local theirP = tonumber(raw.theirTradePlat) or 0

	if info then
		local changed = (info.theirTradeGold ~= theirG) or (info.theirTradePlat ~= theirP)
		info.theirTradeGold = theirG
		info.theirTradePlat = theirP
		if changed and not isInit then
			TradeWindow.TriggerPartnerModifiedAlert(this, "相手が提示金額を変更しました")
		end
	end

	if DoesWindowNameExist(this .. "PlayerWaitingGoldAmountGold") then
		LabelSetText(this .. "PlayerWaitingGoldAmountGold", FormatCommas(theirG) .. W(" gp"))
	end
	if DoesWindowNameExist(this .. "PlayerWaitingGoldAmountPlat") then
		LabelSetText(this .. "PlayerWaitingGoldAmountPlat", FormatCommas(theirP) .. W(" Plat"))
	end
end

function TradeWindow.ModifyTheirGold()
	local this = ResolveRootTradeWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	TradeWindow.ModifyTheirGoldForWindow(this, false)
end

function TradeWindow.ReleaseRegisteredInfo(winName)
	local this = winName or (SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	if this and TradeWindow.TradeInfo[this] then
		local contId = TradeWindow.TradeInfo[this].containerId
		if contId then
			TradeWindow.ReleaseRegisteredObjects(this, contId)
			pcall(UnregisterWindowData, WindowData.ContainerWindow.Type, contId)
		end

		contId = TradeWindow.TradeInfo[this].containerId2
		if contId then
			TradeWindow.ReleaseRegisteredObjects(this, contId)
			pcall(UnregisterWindowData, WindowData.ContainerWindow.Type, contId)
		end

		TradeWindow.OpenContainers[this] = nil
		TradeWindow.TradeInfo[this] = nil
		TradeWindow.NumCreatedSlots[this] = nil
	end
end

function TradeWindow.Shutdown()
	local this = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	end
	TradeWindow.ReleaseRegisteredInfo(this)
end

function TradeWindow.ReleaseRegisteredObjects(parentWindow, containerId)
	if containerId and TradeWindow.RegisteredItems[containerId] then
		for id, _ in pairs(TradeWindow.RegisteredItems[containerId]) do
			if not Interface.CanUnregisterObjectInfo or Interface.CanUnregisterObjectInfo(id) then
				pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, id)
			end
		end
		TradeWindow.RegisteredItems[containerId] = {}
	end
end

function TradeWindow.HideAllContents(parent, amount)
	local maxSlots = tonumber(amount) or 0
	for i = 1, maxSlots do
		if DoesWindowNameExist(parent .. i) then
			WindowSetShowing(parent .. i, false)
		end
	end
end

function TradeWindow.CreateSlots(parentWindow, nextWindow, low, high)
	local parent = parentWindow .. nextWindow .. "ScrollWindowScrollChild"
	if not DoesWindowNameExist(parent) then
		return
	end
	local isMySide = (nextWindow == "PlayerList")
	for i = low, high do
		local slotName = parent .. "Item" .. i
		if not DoesWindowNameExist(slotName) then
			CreateWindowFromTemplate(slotName, "TradeItemTemplate", parent)
		end
		WindowSetId(slotName, i)
		if DoesWindowNameExist(slotName .. "Icon") then
			WindowSetId(slotName .. "Icon", i)
		end

		-- Style row card
		if DoesWindowNameExist(slotName .. "Border") then
			if isMySide then
				WindowSetTintColor(slotName .. "Border", 44, 78, 112)
			else
				WindowSetTintColor(slotName .. "Border", 92, 68, 38)
			end
			WindowSetAlpha(slotName .. "Border", 0.90)
		end
		if DoesWindowNameExist(slotName .. "BG") then
			WindowSetTintColor(slotName .. "BG", 14, 20, 32)
			WindowSetAlpha(slotName .. "BG", 0.92)
		end
		if DoesWindowNameExist(slotName .. "IconHolderBorder") then
			WindowSetTintColor(slotName .. "IconHolderBorder", 58, 78, 108)
			WindowSetAlpha(slotName .. "IconHolderBorder", 0.95)
		end
		if DoesWindowNameExist(slotName .. "IconHolderBg") then
			WindowSetTintColor(slotName .. "IconHolderBg", 9, 13, 22)
			WindowSetAlpha(slotName .. "IconHolderBg", 0.95)
		end

		WindowClearAnchors(slotName)
		if i == 1 then
			WindowAddAnchor(slotName, "topleft", parent, "topleft", 2, 2)
		else
			WindowAddAnchor(slotName, "bottomleft", parent .. "Item" .. (i - 1), "topleft", 0, 2)
		end
	end

	ScrollWindowUpdateScrollRect(parentWindow .. nextWindow .. "ScrollWindow")
end

----------------------------------------------------------------
-- Item List & Row Rendering
----------------------------------------------------------------
function TradeWindow.UpdateContents(contId, win, force)
	local this = win or ResolveRootTradeWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	if not this or not TradeWindow.TradeInfo[this] then
		return
	end

	local data = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[contId]
	if not data then
		return
	end

	local info = TradeWindow.TradeInfo[this]
	local numItems = tonumber(data.numItems) or 0
	local numCreatedSlots = (TradeWindow.NumCreatedSlots[this] and TradeWindow.NumCreatedSlots[this][contId]) or 0
	local fullName = nil
	local isPartnerSide = false

	if info.containerId == contId then
		fullName = this .. "PlayerList"
		if numItems > numCreatedSlots then
			TradeWindow.CreateSlots(this, "PlayerList", numCreatedSlots + 1, numItems)
			TradeWindow.NumCreatedSlots[this][contId] = numItems
			numCreatedSlots = numItems
		end
	elseif info.containerId2 == contId then
		fullName = this .. "TraderList"
		isPartnerSide = true
		if numItems > numCreatedSlots then
			TradeWindow.CreateSlots(this, "TraderList", numCreatedSlots + 1, numItems)
			TradeWindow.NumCreatedSlots[this][contId] = numItems
			numCreatedSlots = numItems
		end
	end

	if not fullName then
		return
	end

	-- Detect partner item list changes for Anti-Scam Cooldown
	if isPartnerSide then
		local sigParts = { tostring(numItems) }
		for i = 1, numItems do
			local it = data.ContainedItems and data.ContainedItems[i]
			if it and it.objectId then
				table.insert(sigParts, tostring(it.objectId))
			end
		end
		local newSig = table.concat(sigParts, ":")
		if info._lastPartnerItemsSig and info._lastPartnerItemsSig ~= newSig then
			TradeWindow.TriggerPartnerModifiedAlert(this, "相手が提示アイテムを変更しました")
		end
		info._lastPartnerItemsSig = newSig
	end

	local contentName = fullName .. "ScrollWindowScrollChildItem"
	TradeWindow.HideAllContents(contentName, numCreatedSlots)
	TradeWindow.ReleaseRegisteredObjects(this, contId)

	TradeWindow.RegisteredItems[contId] = {}

	for i = 1, numItems do
		local item = data.ContainedItems[i]
		if item and item.objectId then
			TradeWindow.RegisteredItems[contId][item.objectId] = true
			RegisterWindowData(WindowData.ObjectInfo.Type, item.objectId)
			TradeWindow.UpdateObject(this, item.objectId)
			if DoesWindowNameExist(contentName .. i) then
				WindowSetShowing(contentName .. i, true)
			end
		end
	end

	TradeWindow.UpdateColumnHeaders(this)
	if DoesWindowNameExist(fullName .. "ScrollWindow") then
		ScrollWindowUpdateScrollRect(fullName .. "ScrollWindow")
	end
end

local function ExtractItemSubSummary(objectId, item)
	if not objectId or objectId == 0 then
		return L"", 168, 186, 210
	end

	-- 1. Bank Check (TID 1041361 or objectType 5360)
	local checkTidW = GetStringFromTid and GetStringFromTid(1041361) or L"a bank check"
	if (item and item.objectType == 5360) or (item and item.name and checkTidW and wstring.lower(item.name) == wstring.lower(checkTidW)) then
		if ItemProperties and ItemProperties.GetObjectProperties then
			local prop = ItemProperties.GetObjectProperties(objectId, 4, "Trade window - bank check")
			if prop and prop ~= L"" then
				return W("小切手額面: ") .. prop, 255, 220, 90
			end
		end
	end

	-- 2. Scan OPL lines for Insured / Blessed / Cursed / Charges / Weight / Sub-items
	if ItemProperties and ItemProperties.GetObjectPropertiesArray then
		local props = ItemProperties.GetObjectPropertiesArray(objectId, "Trade window item summary")
		if props and props[1] then
			local tags = {}
			local r, g, b = 168, 186, 210
			for idx = 2, #props do
				local lineW = props[idx]
				if lineW and lineW ~= L"" then
					local lineS = (Artemis and Artemis.S and Artemis.S(lineW)) or WStringToString(lineW) or ""
					local lowerS = string.lower(lineS)
					if string.find(lineS, "保険") or string.find(lowerS, "insured") then
						table.insert(tags, "★保険済")
						r, g, b = 110, 215, 255
					elseif string.find(lineS, "ブレス") or string.find(lineS, "祝福") or string.find(lowerS, "blessed") then
						table.insert(tags, "★ブレス")
						r, g, b = 130, 240, 180
					elseif string.find(lineS, "呪") or string.find(lowerS, "cursed") or string.find(lowerS, "antique") then
						table.insert(tags, "⚠" .. lineS)
						r, g, b = 255, 130, 130
					elseif #tags < 2 then
						table.insert(tags, lineS)
					end
				end
			end
			if #tags > 0 then
				return W(table.concat(tags, " / ")), r, g, b
			end
		end
	end

	local qty = item and tonumber(item.quantity) or 1
	if qty and qty > 1 then
		return W("数量: ") .. FormatCommas(qty), 200, 215, 235
	end
	return W("ダブルクリックで使用/開封・ホバーで詳細"), 135, 152, 175
end

function TradeWindow.UpdateObject(window, updateId)
	local this = ResolveRootTradeWindow(window)
	if not this or not TradeWindow.OpenContainers[this] or not TradeWindow.TradeInfo[this] then
		return
	end
	if not updateId or updateId == 0 then
		return
	end

	if not WindowData.ObjectInfo[updateId] then
		RegisterWindowData(WindowData.ObjectInfo.Type, updateId)
	end
	local item = WindowData.ObjectInfo[updateId]
	if not item then
		return
	end

	local containerId = item.containerId
	local info = TradeWindow.TradeInfo[this]
	local windowName = nil
	if info.containerId == containerId then
		windowName = this .. "PlayerList"
	elseif info.containerId2 == containerId then
		windowName = this .. "TraderList"
	end
	if not windowName or not WindowData.ContainerWindow[containerId] then
		return
	end

	local containedItems = WindowData.ContainerWindow[containerId].ContainedItems
	local numItems = tonumber(WindowData.ContainerWindow[containerId].numItems) or 0
	local slotIndex = 0
	for i = 1, numItems do
		if containedItems[i] and containedItems[i].objectId == updateId then
			slotIndex = i
			break
		end
	end
	if slotIndex <= 0 then
		return
	end

	local defaultName = windowName .. "ScrollWindowScrollChildItem" .. slotIndex
	if not DoesWindowNameExist(defaultName) then
		return
	end

	-- 1. Item Name
	local elementName = defaultName .. "Name"
	if DoesWindowNameExist(elementName) then
		local dispName = item.name or L""
		if GenericGump and GenericGump.DecodeUtf8WString and type(dispName) == "wstring" then
			dispName = GenericGump.DecodeUtf8WString(dispName)
		end
		LabelSetText(elementName, dispName)
		WindowSetShowing(elementName, true)
	end

	-- 2. Sub-text Summary (Bank check amount / Insured / Key OPL)
	local elementSub = defaultName .. "SubText"
	if DoesWindowNameExist(elementSub) then
		local subW, sr, sg, sb = ExtractItemSubSummary(updateId, item)
		LabelSetText(elementSub, subW)
		LabelSetTextColor(elementSub, sr, sg, sb)
		WindowSetShowing(elementSub, true)
	end

	-- 3. Stack Quantity Badge
	local elementQty = defaultName .. "QtyBadge"
	if DoesWindowNameExist(elementQty) then
		local qty = tonumber(item.quantity) or 1
		if qty > 1 then
			if qty >= 1000000 then
				LabelSetText(elementQty, W(string.format("%.1fM", qty / 1000000)))
			elseif qty >= 10000 then
				LabelSetText(elementQty, W(string.format("%dk", math.floor(qty / 1000))))
			else
				LabelSetText(elementQty, W(tostring(qty)))
			end
			WindowSetShowing(elementQty, true)
		else
			LabelSetText(elementQty, L"")
			WindowSetShowing(elementQty, false)
		end
	end

	-- 4. Item Icon with Rule 5 Hue Zero-Guard
	local elementIcon = defaultName .. "Icon"
	if DoesWindowNameExist(elementIcon) then
		if item.iconName and item.iconName ~= "" then
			EquipmentData.UpdateItemIcon(elementIcon, item)
			if item.hue and ((tonumber(item.hue.r) or 0) > 0 or (tonumber(item.hue.g) or 0) > 0 or (tonumber(item.hue.b) or 0) > 0) then
				WindowSetTintColor(elementIcon, tonumber(item.hue.r) or 255, tonumber(item.hue.g) or 255, tonumber(item.hue.b) or 255)
			else
				WindowSetTintColor(elementIcon, 255, 255, 255)
			end
			WindowSetAlpha(elementIcon, 1.0)
			WindowSetShowing(elementIcon, true)
		else
			WindowSetShowing(elementIcon, false)
		end
	end
end

----------------------------------------------------------------
-- Drag & Drop / Click Interactions on Items
----------------------------------------------------------------
local function ResolveRowContext(activeWin)
	if not activeWin or activeWin == "" then
		return nil, nil, nil, nil
	end
	local rowWin = activeWin
	if not string.find(rowWin, "ScrollWindowScrollChildItem%d+$") then
		rowWin = WindowGetParent(activeWin)
	end
	local slotIndex = WindowGetId(rowWin)
	local scrollChild = WindowGetParent(rowWin)
	local scrollWin = scrollChild and WindowGetParent(scrollChild)
	local listWin = scrollWin and WindowGetParent(scrollWin)
	local rootWin = listWin and WindowGetParent(listWin)
	return rootWin, listWin, rowWin, slotIndex
end

function TradeWindow.DropObjectInContainer(currWindow, playerWindow, parentWindow)
	if currWindow == playerWindow and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM then
		local info = TradeWindow.TradeInfo[parentWindow]
		if info and info.containerId then
			DragSlotDropObjectToContainer(info.containerId, 0)
		end
	end
end

function TradeWindow.IsPlayerContainer(currWindow, parentWindow)
	return (currWindow == (parentWindow .. "PlayerList"))
end

function TradeWindow.IsTraderContainer(currWindow, parentWindow)
	return (currWindow == (parentWindow .. "TraderList"))
end

function TradeWindow.OnContainerRelease()
	local this = SystemData.ActiveWindow.name
	local parentWindow = WindowGetParent(this)
	local playerWindow = parentWindow .. "PlayerList"
	TradeWindow.DropObjectInContainer(this, playerWindow, parentWindow)
end

function TradeWindow.OnItemDragStart()
	local rootWin, listWin, _, slotIndex = ResolveRowContext(SystemData.ActiveWindow.name)
	if not rootWin or not listWin or not slotIndex or not TradeWindow.TradeInfo[rootWin] then
		return
	end
	-- Allow dragging items out of My Offer (PlayerList) back to backpack
	if TradeWindow.IsPlayerContainer(listWin, rootWin) then
		local contId = TradeWindow.TradeInfo[rootWin].containerId
		local contData = contId and WindowData.ContainerWindow[contId]
		local item = contData and contData.ContainedItems and contData.ContainedItems[slotIndex]
		if item and item.objectId and item.objectId ~= 0 then
			DragSlotSetObjectMouseClickData(item.objectId, SystemData.DragSource.SOURCETYPE_CONTAINER)
		end
	end
end

function TradeWindow.OnItemRelease()
	local rootWin, listWin = ResolveRowContext(SystemData.ActiveWindow.name)
	if not rootWin or not listWin then
		return
	end
	local playerWindow = rootWin .. "PlayerList"
	TradeWindow.DropObjectInContainer(listWin, playerWindow, rootWin)
end

function TradeWindow.OnItemDblClicked()
	local rootWin, listWin, _, slotIndex = ResolveRowContext(SystemData.ActiveWindow.name)
	if not rootWin or not listWin or not slotIndex or not TradeWindow.TradeInfo[rootWin] then
		return
	end
	local objectId = nil
	if TradeWindow.IsPlayerContainer(listWin, rootWin) then
		local containerId = TradeWindow.TradeInfo[rootWin].containerId
		local item = containerId and WindowData.ContainerWindow[containerId] and WindowData.ContainerWindow[containerId].ContainedItems[slotIndex]
		objectId = item and item.objectId
	elseif TradeWindow.IsTraderContainer(listWin, rootWin) then
		local containerId2 = TradeWindow.TradeInfo[rootWin].containerId2
		local item = containerId2 and WindowData.ContainerWindow[containerId2] and WindowData.ContainerWindow[containerId2].ContainedItems[slotIndex]
		objectId = item and item.objectId
	end

	if objectId and objectId ~= 0 then
		UserActionUseItem(objectId, false)
	end
end

function TradeWindow.OnItemRightClicked()
	local rootWin, listWin, _, slotIndex = ResolveRowContext(SystemData.ActiveWindow.name)
	if not rootWin or not listWin or not slotIndex or not TradeWindow.TradeInfo[rootWin] then
		return
	end
	local objectId = nil
	if TradeWindow.IsPlayerContainer(listWin, rootWin) then
		local containerId = TradeWindow.TradeInfo[rootWin].containerId
		local item = containerId and WindowData.ContainerWindow[containerId] and WindowData.ContainerWindow[containerId].ContainedItems[slotIndex]
		objectId = item and item.objectId
	elseif TradeWindow.IsTraderContainer(listWin, rootWin) then
		local containerId2 = TradeWindow.TradeInfo[rootWin].containerId2
		local item = containerId2 and WindowData.ContainerWindow[containerId2] and WindowData.ContainerWindow[containerId2].ContainedItems[slotIndex]
		objectId = item and item.objectId
	end
	if objectId and objectId ~= 0 and RequestContextMenu then
		RequestContextMenu(objectId)
	end
end

function TradeWindow.ItemMouseOver()
	local rootWin, listWin, rowWin, slotIndex = ResolveRowContext(SystemData.ActiveWindow.name)
	if not rootWin or not listWin or not rowWin or not slotIndex or not TradeWindow.TradeInfo[rootWin] then
		return
	end
	local objectId = nil
	if TradeWindow.IsPlayerContainer(listWin, rootWin) then
		local containerId = TradeWindow.TradeInfo[rootWin].containerId
		local item = containerId and WindowData.ContainerWindow[containerId] and WindowData.ContainerWindow[containerId].ContainedItems[slotIndex]
		objectId = item and item.objectId
	elseif TradeWindow.IsTraderContainer(listWin, rootWin) then
		local containerId2 = TradeWindow.TradeInfo[rootWin].containerId2
		local item = containerId2 and WindowData.ContainerWindow[containerId2] and WindowData.ContainerWindow[containerId2].ContainedItems[slotIndex]
		objectId = item and item.objectId
	end

	if objectId and objectId ~= 0 and ItemProperties and ItemProperties.SetActiveItem then
		local itemData = {
			windowName = rowWin,
			itemId     = objectId,
			itemType   = WindowData.ItemProperties.TYPE_ITEM,
			detail     = ItemProperties.DETAIL_LONG,
		}
		ItemProperties.SetActiveItem(itemData)
	end
end

function TradeWindow.ItemMouseOverEnd()
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	end
	if Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
	end
end

----------------------------------------------------------------
-- Accept / Cancel & Anti-Scam Safety Lock
----------------------------------------------------------------
function TradeWindow.OnAccept()
	local parentWindow = ResolveRootTradeWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	if not parentWindow then
		return
	end
	local info = TradeWindow.TradeInfo[parentWindow]
	if not info then
		info = {}
		TradeWindow.TradeInfo[parentWindow] = info
	end

	-- Sync current live state from C++ WindowData.TradeInfo
	if WindowData and WindowData.TradeInfo and WindowData.TradeInfo.containerIdAccept ~= nil then
		info.containerIdAccept = (WindowData.TradeInfo.containerIdAccept == true)
	end

	-- If currently NOT accepted, block accidental click during 1.5s partner modification safety cooldown
	if not info.containerIdAccept and (tonumber(info.safetyCooldown) or 0) > 0 then
		local playerButtonName = parentWindow .. "PlayerAcceptCheck"
		if DoesWindowNameExist(playerButtonName) then
			ButtonSetPressedFlag(playerButtonName, false)
		end
		return
	end

	if info.containerIdAccept then
		WindowData.TradeInfo.containerIdAccept = false
		info.containerIdAccept = false
	else
		-- Flush any typed Gold/Platinum before sending Accept
		TradeWindow.CommitGoldPlatOffer(parentWindow, false)
		WindowData.TradeInfo.containerIdAccept = true
		info.containerIdAccept = true
	end

	BroadcastEvent(SystemData.Events.TRADE_SEND_ACCEPTMSG_WINDOW)
	TradeWindow.UpdateAcceptVisuals(parentWindow)
end

function TradeWindow.CloseWindow()
	local this = ResolveRootTradeWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	if this and DoesWindowNameExist(this) then
		DestroyWindow(this)
	end
end

function TradeWindow.UpdateAcceptVisuals(this)
	if not this or not DoesWindowNameExist(this) then
		return
	end
	local info = TradeWindow.TradeInfo[this]
	if not info then
		return
	end

	local playerButtonName  = this .. "PlayerAcceptCheck"
	local tradeButtonName   = this .. "TradeAcceptCheck"
	local playerButtonLabel = this .. "PlayerAcceptButton"
	local tradeLabel        = this .. "TradeAcceptLabel"
	local tradeStatusPill   = this .. "TradeAcceptStatusPill"
	local tradeGoldAmount   = this .. "PlayerAcceptGoldAmountGold"
	local tradePlatAmount   = this .. "PlayerAcceptGoldAmountPlat"

	local cd = tonumber(info.safetyCooldown) or 0

	-- 1. My Accept State
	if info.containerIdAccept then
		if DoesWindowNameExist(playerButtonName) then
			ButtonSetPressedFlag(playerButtonName, true)
		end
		SetFlatButtonLabel(playerButtonLabel, W("承認解除 (Cancel)"), 255, 225, 225)
		StyleFlatButton(playerButtonLabel, 128, 32, 42, 220, 75, 85, 255, 225, 225, 0.96)
	elseif cd > 0 then
		if DoesWindowNameExist(playerButtonName) then
			ButtonSetPressedFlag(playerButtonName, false)
		end
		SetFlatButtonLabel(playerButtonLabel, W(string.format("変更確認中 (%.1fs)", cd)), 255, 210, 120)
		StyleFlatButton(playerButtonLabel, 85, 48, 16, 230, 145, 45, 255, 215, 130, 0.96)
	else
		if DoesWindowNameExist(playerButtonName) then
			ButtonSetPressedFlag(playerButtonName, false)
		end
		SetFlatButtonLabel(playerButtonLabel, W("★ 承認する (Accept)"), 220, 255, 235)
		StyleFlatButton(playerButtonLabel, 22, 88, 56, 65, 205, 125, 220, 255, 235, 0.96)
	end

	-- 2. Partner Accept State
	if info.containerId2Accept then
		if DoesWindowNameExist(tradeButtonName) then
			ButtonSetPressedFlag(tradeButtonName, true)
		end
		if DoesWindowNameExist(tradeStatusPill) then
			WindowSetTintColor(tradeStatusPill, 20, 82, 52)
			WindowSetAlpha(tradeStatusPill, 0.95)
		end
		if DoesWindowNameExist(tradeLabel) then
			LabelSetText(tradeLabel, W("✓ 承認済 (Accepted)"))
			LabelSetTextColor(tradeLabel, 130, 250, 175)
		end
	else
		if DoesWindowNameExist(tradeButtonName) then
			ButtonSetPressedFlag(tradeButtonName, false)
		end
		if DoesWindowNameExist(tradeStatusPill) then
			WindowSetTintColor(tradeStatusPill, 28, 38, 56)
			WindowSetAlpha(tradeStatusPill, 0.92)
		end
		if DoesWindowNameExist(tradeLabel) then
			LabelSetText(tradeLabel, W("待機中 (Waiting)"))
			LabelSetTextColor(tradeLabel, 185, 200, 222)
		end
	end

	-- 3. Lock Gold/Platinum EditBoxes while either side has accepted
	local canEditGold = not (info.containerIdAccept or info.containerId2Accept)
	if DoesWindowNameExist(tradeGoldAmount) then
		WindowSetHandleInput(tradeGoldAmount, canEditGold)
	end
	if DoesWindowNameExist(tradePlatAmount) then
		WindowSetHandleInput(tradePlatAmount, canEditGold)
	end
end

function TradeWindow.AcceptMessageForWindow(this)
	if not this or not DoesWindowNameExist(this) then
		return
	end
	local raw = WindowData and WindowData.TradeInfo or {}
	local info = TradeWindow.TradeInfo[this]
	if info then
		if raw.containerIdAccept ~= nil then
			info.containerIdAccept = (raw.containerIdAccept == true)
		end
		if raw.containerId2Accept ~= nil then
			info.containerId2Accept = (raw.containerId2Accept == true)
		end
	end
	TradeWindow.UpdateAcceptVisuals(this)
end

function TradeWindow.AcceptMessage()
	local this = ResolveRootTradeWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	TradeWindow.AcceptMessageForWindow(this)
end

----------------------------------------------------------------
-- C++ Event Callbacks for Container / Object Updates
----------------------------------------------------------------
function TradeWindow.MiniModelUpdate()
	local contId = WindowData.UpdateInstanceId
	local this = ResolveRootTradeWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	if not this or not TradeWindow.TradeInfo[this] then
		return
	end
	if TradeWindow.TradeInfo[this].containerId == contId or TradeWindow.TradeInfo[this].containerId2 == contId then
		TradeWindow.UpdateContents(contId, this)
	end
end

function TradeWindow.HandleUpdateObjectEvent()
	local this = ResolveRootTradeWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	TradeWindow.UpdateObject(this, WindowData.UpdateInstanceId)
end

----------------------------------------------------------------
-- Tooltips
----------------------------------------------------------------
function TradeWindow.DangerMouseOver()
	if Tooltips then
		Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, GetStringFromTid(1155369))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function TradeWindow.MyTradeTotalGoldMouseOver()
	if Tooltips then
		Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, GetStringFromTid(1156205))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function TradeWindow.MyTradeTotalPlatMouseOver()
	if Tooltips then
		Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, GetStringFromTid(1156206))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function TradeWindow.TheirTradeTotalGoldMouseOver()
	if Tooltips then
		Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, GetStringFromTid(1156207))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function TradeWindow.TheirTradeTotalPlatMouseOver()
	if Tooltips then
		Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, GetStringFromTid(1156208))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function TradeWindow.BalanceGoldMouseOver()
	if Tooltips then
		Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, GetStringFromTid(1156203))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function TradeWindow.BalancePlatMouseOver()
	if Tooltips then
		Tooltips.CreateTextOnlyTooltip(SystemData.ActiveWindow.name, GetStringFromTid(1156204))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

----------------------------------------------------------------
-- Gold & Platinum Input + Quick Stepper Buttons
-- Fixes Default UI's OnKeyDown bug where the last typed digit
-- was never sent to the server!
----------------------------------------------------------------
function TradeWindow.CommitGoldPlatOffer(this, forceBroadcast)
	if not this or not DoesWindowNameExist(this) then
		return
	end
	local goldBox = this .. "PlayerAcceptGoldAmountGold"
	local platBox = this .. "PlayerAcceptGoldAmountPlat"
	if not DoesWindowNameExist(goldBox) or not DoesWindowNameExist(platBox) then
		return
	end

	local gold = math.floor(tonumber(TextEditBoxGetText(goldBox)) or 0)
	local plat = math.floor(tonumber(TextEditBoxGetText(platBox)) or 0)
	if gold < 0 then gold = 0 end
	if plat < 0 then plat = 0 end

	local info = TradeWindow.TradeInfo[this]
	local raw = WindowData and WindowData.TradeInfo or {}
	local goldBalance = tonumber(raw.myGoldBalance) or (info and info.myGoldBalance) or 0
	local platBalance = tonumber(raw.myPlatBalance) or (info and info.myPlatBalance) or 0

	local clamped = false
	if gold >= PLATINUM_SIZE then
		gold = PLATINUM_SIZE - 1
		clamped = true
	end
	if plat >= PLATINUM_SIZE then
		plat = PLATINUM_SIZE - 1
		clamped = true
	end
	if plat > platBalance then
		plat = platBalance
		clamped = true
	end
	if gold > goldBalance and plat >= platBalance then
		gold = goldBalance
		clamped = true
	end

	if clamped then
		TextEditBoxSetText(goldBox, W(tostring(gold)))
		TextEditBoxSetText(platBox, W(tostring(plat)))
	end

	local goldLabel = this .. "PlayerAcceptGoldAmountGoldWtihCommas"
	local platLabel = this .. "PlayerAcceptGoldAmountPlatWtihCommas"
	if DoesWindowNameExist(goldLabel) then
		LabelSetText(goldLabel, W("= ") .. FormatCommas(gold) .. W(" gp"))
	end
	if DoesWindowNameExist(platLabel) then
		LabelSetText(platLabel, W("= ") .. FormatCommas(plat) .. W(" Plat"))
	end

	local prevGold = (info and info.myTradeGold) or tonumber(raw.myTradeGold) or 0
	local prevPlat = (info and info.myTradePlat) or tonumber(raw.myTradePlat) or 0
	if forceBroadcast or gold ~= prevGold or plat ~= prevPlat then
		if info then
			info.myTradeGold = gold
			info.myTradePlat = plat
		end
		if WindowData and WindowData.TradeInfo then
			WindowData.TradeInfo.myTradeGold = gold
			WindowData.TradeInfo.myTradePlat = plat
		end
		BroadcastEvent(SystemData.Events.TRADE_SEND_MODIFYGOLD_WINDOW)
	end
end

function TradeWindow.OnKeyDown()
	local this = ResolveRootTradeWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	TradeWindow.CommitGoldPlatOffer(this, false)
end

function TradeWindow.OnTextChanged()
	local this = ResolveRootTradeWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	TradeWindow.CommitGoldPlatOffer(this, false)
end

function TradeWindow.OnKeyEnter()
	local active = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local this = ResolveRootTradeWindow(active)
	TradeWindow.CommitGoldPlatOffer(this, true)
	if active and DoesWindowNameExist(active) then
		WindowAssignFocus(active, false)
	end
end

function TradeWindow.OnKeyTab()
	local active = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local this = ResolveRootTradeWindow(active)
	if not this then return end

	local playerAcceptGoldAmountPlat = this .. "PlayerAcceptGoldAmountPlat"
	local playerAcceptGoldAmountGold = this .. "PlayerAcceptGoldAmountGold"
	if WindowHasFocus(playerAcceptGoldAmountGold) then
		WindowAssignFocus(playerAcceptGoldAmountGold, false)
		WindowAssignFocus(playerAcceptGoldAmountPlat, true)
	else
		WindowAssignFocus(playerAcceptGoldAmountPlat, false)
		WindowAssignFocus(playerAcceptGoldAmountGold, true)
	end
end

function TradeWindow.OnLButtonDown()
	local active = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not active then return end
	local textBox = string.gsub(active, "WtihCommas", "")
	if DoesWindowNameExist(textBox) then
		WindowAssignFocus(textBox, true)
	end
end

function TradeWindow.OnQuickGoldButton()
	local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btnName then return end
	local this = ResolveRootTradeWindow(btnName)
	if not this or not TradeWindow.TradeInfo[this] then return end

	local info = TradeWindow.TradeInfo[this]
	if info.containerIdAccept or info.containerId2Accept then
		return
	end

	local delta = tonumber(WindowGetId(btnName)) or 0
	local goldBox = this .. "PlayerAcceptGoldAmountGold"
	local platBox = this .. "PlayerAcceptGoldAmountPlat"
	if not DoesWindowNameExist(goldBox) or not DoesWindowNameExist(platBox) then
		return
	end

	if delta == 0 then
		TextEditBoxSetText(goldBox, L"0")
		TextEditBoxSetText(platBox, L"0")
	else
		local curGold = math.floor(tonumber(TextEditBoxGetText(goldBox)) or 0)
		local curPlat = math.floor(tonumber(TextEditBoxGetText(platBox)) or 0)
		local newGold = curGold + delta
		while newGold >= PLATINUM_SIZE do
			newGold = newGold - PLATINUM_SIZE
			curPlat = curPlat + 1
		end
		TextEditBoxSetText(goldBox, W(tostring(newGold)))
		TextEditBoxSetText(platBox, W(tostring(curPlat)))
	end

	TradeWindow.CommitGoldPlatOffer(this, true)
end

function TradeWindow.OnQuickGoldTooltip()
	local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btnName or not Tooltips then return end
	local delta = tonumber(WindowGetId(btnName)) or 0
	local msg
	if delta == 0 then
		msg = "提示金額 (Gold / Platinum) を 0 にリセットします"
	else
		msg = string.format("提示金額に +%s gp を加算します\n(10億gpを超えた分は自動的に Platinum へ繰り上がります)", tostring(FormatCommas(delta)))
	end
	Tooltips.CreateTextOnlyTooltip(btnName, W(msg))
	Tooltips.Finalize()
	Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
end

----------------------------------------------------------------
-- Lightweight Per-Frame Handler (Zero cost when idle!)
----------------------------------------------------------------
function TradeWindow.OnUpdate(timePassed)
	local this = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local info = this and TradeWindow.TradeInfo[this]
	if not info or not info.safetyCooldown or info.safetyCooldown <= 0 then
		return
	end

	local dt = tonumber(timePassed) or 0.05
	info.safetyCooldown = math.max(0, info.safetyCooldown - dt)
	TradeWindow.RefreshSafetyBanner(this)
	TradeWindow.UpdateAcceptVisuals(this)
end
