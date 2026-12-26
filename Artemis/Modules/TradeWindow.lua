----------------------------------------------------------------
-- Artemis Secure Player-to-Player Trade Module
-- File: Modules/TradeWindow.lua
--
-- Priority override for Source/TradeWindow.lua.
-- Provides a modern 720x580 7-theme & JA/EN Secure Trade UI with:
-- 1. Crisp 13pt/11pt single-language layout (zero clipping & overlap).
-- 2. Exact string-based decimal integer math (eliminates UOSA 24-bit
--    FPU float rounding errors above 16.77M gp & 999,999,999 clamp bug).
-- 3. Immediate Gold/Platinum sync on OnTextChanged + Quick steppers.
-- 4. Drag-out support (OnLButtonDown) to return items to backpack.
-- 5. Rich 2-line item rows (Bank Check value, Insured/Blessed status,
--    stack quantity badge, and OPL property summary) with 7-theme sync.
-- 6. 1.5-second Anti-Scam Modification Cooldown & Amber highlight
--    when the trading partner alters offered items or currency.
-- 7. Zero idle OnUpdate overhead and pooled row reuse.
----------------------------------------------------------------

TradeWindow = {}
TradeWindow.TradeInfo = {}
TradeWindow.RegisteredItems = {}
TradeWindow.OpenContainers = {}
TradeWindow.NumCreatedSlots = {}
TradeWindow._BtnStyles = {}

-- My Offer, Their Offer, Accept, Cancel, Waiting, Accepted, Offer, Trade
TradeWindow.StringText = { 1077713, 3000145, 1013076, 1006045, 1077715, 1077716, 1077714, 1077728 }

local PLATINUM_STR        = "1000000000"
local MAX_GOLD_STR        = "999999999"
local SAFETY_COOLDOWN_SEC = 1.5

----------------------------------------------------------------
-- Localization, UTF-8 & Text-Fit Helpers
----------------------------------------------------------------
local function IsEnglish()
	return (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
end

local function LText(ja, en)
	return IsEnglish() and en or ja
end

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

local function S(val)
	if val == nil then return "" end
	if type(val) == "wstring" then
		if val == L"" then return "" end
		local w = val
		if GenericGump and GenericGump.DecodeUtf8WString then
			local okD, dec = pcall(GenericGump.DecodeUtf8WString, w)
			if okD and dec and dec ~= L"" then
				w = dec
			end
		end
		if Artemis and Artemis.S then
			return Artemis.S(w)
		end
		return WStringToString(w) or ""
	end
	return tostring(val)
end

local function FitText(str, fontSpec, maxWidthPx)
	local txt = tostring(str or "")
	if txt == "" then return "" end
	if Artemis and Artemis.UI and Artemis.UI.FitTextToWidth then
		return Artemis.UI.FitTextToWidth(txt, fontSpec or "UO_Chat_UMEGOTHIC_13pt", 1.0, maxWidthPx, "..")
	end
	return txt
end

local function ResolveActorNameUtf8(rawName, isSelf)
	local s = S(rawName)
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	if s == "" or string.upper(s) == "MISSING STRING" then
		if isSelf then
			local pid = WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)
			if pid and pid > 0 and WindowData.MobileName and WindowData.MobileName[pid] and WindowData.MobileName[pid].MobName then
				local ms = S(WindowData.MobileName[pid].MobName)
				ms = string.gsub(ms, "^%s+", "")
				ms = string.gsub(ms, "%s+$", "")
				if ms ~= "" and string.upper(ms) ~= "MISSING STRING" then
					return ms
				end
			end
			return LText("自分", "You")
		end
		return LText("取引相手", "Partner")
	end
	return s
end

----------------------------------------------------------------
-- Exact String-Based Decimal Integer Math (BUG-104 / BUG-124)
-- Eliminates UOSA's 24-bit FPU precision loss (> 16,777,216 gp)
----------------------------------------------------------------
local function NormalizeDigits(val)
	if val == nil then return "0" end
	local s
	if type(val) == "number" then
		if val ~= val or val <= 0 then
			return "0"
		end
		s = string.format("%.0f", math.floor(val))
	elseif type(val) == "wstring" then
		s = S(val)
	else
		s = tostring(val)
	end
	s = string.gsub(s, "%D", "")
	s = string.gsub(s, "^0+", "")
	if s == "" then return "0" end
	return s
end

local function FormatDigitsWithCommas(val)
	local s = NormalizeDigits(val)
	while true do
		local k
		s, k = string.gsub(s, "^(%d+)(%d%d%d)", "%1,%2")
		if k == 0 then break end
	end
	return s
end

local function CompareDigits(a, b)
	local sa = NormalizeDigits(a)
	local sb = NormalizeDigits(b)
	local la, lb = string.len(sa), string.len(sb)
	if la ~= lb then
		return (la < lb) and -1 or 1
	end
	if sa == sb then return 0 end
	return (sa < sb) and -1 or 1
end

local function AddDigits(a, b)
	local sa = NormalizeDigits(a)
	local sb = NormalizeDigits(b)
	local ia = string.len(sa)
	local ib = string.len(sb)
	local carry = 0
	local out = {}
	while ia > 0 or ib > 0 or carry > 0 do
		local da = (ia > 0) and (string.byte(sa, ia) - 48) or 0
		local db = (ib > 0) and (string.byte(sb, ib) - 48) or 0
		local sum = da + db + carry
		out[#out + 1] = string.char(48 + (sum % 10))
		carry = math.floor(sum / 10)
		ia = ia - 1
		ib = ib - 1
	end
	local rev = {}
	for i = #out, 1, -1 do
		rev[#rev + 1] = out[i]
	end
	return NormalizeDigits(table.concat(rev, ""))
end

local function SubDigits(a, b)
	local sa = NormalizeDigits(a)
	local sb = NormalizeDigits(b)
	if CompareDigits(sa, sb) <= 0 then
		return "0"
	end
	local ia = string.len(sa)
	local ib = string.len(sb)
	local borrow = 0
	local out = {}
	while ia > 0 do
		local da = (string.byte(sa, ia) - 48) - borrow
		local db = (ib > 0) and (string.byte(sb, ib) - 48) or 0
		if da < db then
			da = da + 10
			borrow = 1
		else
			borrow = 0
		end
		out[#out + 1] = string.char(48 + (da - db))
		ia = ia - 1
		ib = ib - 1
	end
	local rev = {}
	for i = #out, 1, -1 do
		rev[#rev + 1] = out[i]
	end
	return NormalizeDigits(table.concat(rev, ""))
end

local function FormatCommas(val)
	return W(FormatDigitsWithCommas(val))
end

-- Expose math helpers for diagnostics / self-verification
TradeWindow.NormalizeDigits       = NormalizeDigits
TradeWindow.FormatDigitsWithCommas = FormatDigitsWithCommas
TradeWindow.CompareDigits         = CompareDigits
TradeWindow.AddDigits             = AddDigits
TradeWindow.SubDigits             = SubDigits

----------------------------------------------------------------
-- BUG-319: Arbitrary-Precision Account Balance & Trade Audit Log
----------------------------------------------------------------
local function TotalGpDigits(platStr, goldStr)
	local ps = NormalizeDigits(platStr)
	local gs = NormalizeDigits(goldStr)
	if ps == "0" then
		return gs
	end
	return AddDigits(ps .. "000000000", gs)
end

local function SplitTotalGpDigits(totalStr)
	local s = NormalizeDigits(totalStr)
	local len = string.len(s)
	if len <= 9 then
		return "0", s
	end
	local platPart = NormalizeDigits(string.sub(s, 1, len - 9))
	local goldPart = NormalizeDigits(string.sub(s, len - 8, len))
	return platPart, goldPart
end

local function FormatAccountBalance(platStr, goldStr)
	local totalStr = TotalGpDigits(platStr, goldStr)
	local pNorm, gNorm = SplitTotalGpDigits(totalStr)
	if pNorm == "0" then
		return FormatDigitsWithCommas(gNorm) .. " gp"
	end
	if IsEnglish() then
		return FormatDigitsWithCommas(pNorm) .. " Plat + " .. FormatDigitsWithCommas(gNorm) .. " gp (Total " .. FormatDigitsWithCommas(totalStr) .. " gp)"
	end
	return FormatDigitsWithCommas(pNorm) .. " Plat + " .. FormatDigitsWithCommas(gNorm) .. " gp（計 " .. FormatDigitsWithCommas(totalStr) .. " gp）"
end

local function FormatSignedDiff(beforeTotalStr, afterTotalStr)
	local cmp = CompareDigits(afterTotalStr, beforeTotalStr)
	if cmp > 0 then
		return "+" .. FormatDigitsWithCommas(SubDigits(afterTotalStr, beforeTotalStr)) .. " gp"
	elseif cmp < 0 then
		return "-" .. FormatDigitsWithCommas(SubDigits(beforeTotalStr, afterTotalStr)) .. " gp"
	end
	return LText("±0 gp", "0 gp")
end

local function PrintTradeSystemLog(msgUtf8)
	if not msgUtf8 or msgUtf8 == "" then return end
	local sysFilter = (SystemData and SystemData.ChatLogFilters and SystemData.ChatLogFilters.SYSTEM) or 1
	local msgW = W(msgUtf8)
	if WindowUtils and WindowUtils.ChatPrint then
		pcall(WindowUtils.ChatPrint, msgW, sysFilter)
	elseif TextLogAddEntry then
		pcall(TextLogAddEntry, "Chat", sysFilter, msgW)
	end
end

local function GetBackpackGoldNow()
	return tonumber(WindowData and WindowData.PlayerStatus and WindowData.PlayerStatus.Gold) or 0
end

-- BUG-326: Classify official OSI server system messages for trade completion / cancellation
local function ClassifyTradeSystemMessage(msgUtf8)
	if type(msgUtf8) ~= "string" or msgUtf8 == "" then return nil end
	local low = string.lower(msgUtf8)
	if string.find(msgUtf8, "取り引きは完了", 1, true)
		or string.find(msgUtf8, "取引は完了", 1, true)
		or string.find(low, "trade has been completed", 1, true)
		or string.find(low, "trade completed", 1, true)
	then
		return "completed"
	end
	if string.find(msgUtf8, "取り引きは中止", 1, true)
		or string.find(msgUtf8, "取引は中止", 1, true)
		or string.find(msgUtf8, "取り引きを中止", 1, true)
		or string.find(msgUtf8, "取引を中止", 1, true)
		or string.find(msgUtf8, "取り引きはキャンセル", 1, true)
		or string.find(low, "trade has been cancel", 1, true)
		or string.find(low, "canceled the trade", 1, true)
		or string.find(low, "cancelled the trade", 1, true)
		or string.find(low, "trade cancel", 1, true)
	then
		return "cancelled"
	end
	if string.find(msgUtf8, "あなたの銀行残高はプラチナが", 1, true)
		or string.find(low, "your bank balance is", 1, true)
	then
		return "balance"
	end
	return nil
end

-- BUG-326: Scan recent system entries in Chat log since trade opened
local function ScanRecentTradeChatOutcome(startChatCount)
	if not TextLogGetNumEntries or not TextLogGetEntry then return nil end
	local okN, total = pcall(TextLogGetNumEntries, "Chat")
	total = (okN and tonumber(total)) or 0
	if total <= 0 then return nil end

	local sysFilter = (SystemData and SystemData.ChatLogFilters and SystemData.ChatLogFilters.SYSTEM) or 1
	local startIdx = math.max(tonumber(startChatCount) or 0, total - 12)
	if startIdx < 0 then startIdx = 0 end

	local hasBalance = false
	for idx = total - 1, startIdx, -1 do
		local okE, _, filterId, textW = pcall(TextLogGetEntry, "Chat", idx)
		if okE and textW and textW ~= L"" then
			local fId = tonumber(filterId) or 0
			if fId == sysFilter or fId == 0 then
				local kind = ClassifyTradeSystemMessage(S(textW))
				if kind == "completed" then
					return "completed"
				elseif kind == "cancelled" then
					return "cancelled"
				elseif kind == "balance" then
					hasBalance = true
				end
			end
		end
	end
	return hasBalance and "balance" or nil
end

function TradeWindow.OnTextArrived()
	if not SystemData then return end
	local srcId  = tonumber(SystemData.TextSourceID) or 0
	local chanId = tonumber(SystemData.TextChannelID) or 0
	local sysFilter = (SystemData.ChatLogFilters and tonumber(SystemData.ChatLogFilters.SYSTEM)) or 1
	-- Only inspect server system messages (never player SAY spoofing)
	if srcId ~= 0 and chanId ~= sysFilter and chanId ~= 0 then
		return
	end
	local kind = ClassifyTradeSystemMessage(S(SystemData.Text))
	if not kind then return end

	for winName, _ in pairs(TradeWindow.OpenContainers) do
		local info = TradeWindow.TradeInfo[winName]
		if info then
			if kind == "completed" then
				info._serverCompleted = true
			elseif kind == "cancelled" then
				info._serverCancelled = true
			elseif kind == "balance" then
				info._serverBalanceNotice = true
			end
		end
	end
end

local function ScheduleBagGoldFollowup(partnerName, startBagGold)
	if not (Artemis and Artemis.Scheduler and Artemis.Scheduler.Register and Artemis.Scheduler.Unregister) then
		return
	end
	local taskName = "TradeWindowBagGoldCheck"
	local waitLeft = 0.55
	Artemis.Scheduler.Register(taskName, "fast", function(dt)
		waitLeft = waitLeft - (tonumber(dt) or 0.05)
		if waitLeft > 0 then return end
		Artemis.Scheduler.Unregister(taskName)
		if Interface and Interface.IsShuttingDown then return end
		local nowBag = GetBackpackGoldNow()
		if nowBag ~= startBagGold then
			local diffStr = FormatSignedDiff(tostring(startBagGold), tostring(nowBag))
			local msg = IsEnglish()
				and string.format("[Trade Backpack Gold (with %s)] Your Bag: %s gp | Diff: %s", partnerName, FormatDigitsWithCommas(nowBag), diffStr)
				or  string.format("[トレード手持ち金貨(相手: %s)] 自分の手持ち: %s gp | 差額: %s", partnerName, FormatDigitsWithCommas(nowBag), diffStr)
			PrintTradeSystemLog(msg)
		end
	end)
end

local function SnapshotAcceptState(info)
	if not info then return end
	if info.containerIdAccept == true and info.containerId2Accept == true then
		info._bothAccepted      = true
		info._finalMyGoldStr    = NormalizeDigits(info.myTradeGoldStr)
		info._finalMyPlatStr    = NormalizeDigits(info.myTradePlatStr)
		info._finalTheirGoldStr = NormalizeDigits(info.theirTradeGoldStr)
		info._finalTheirPlatStr = NormalizeDigits(info.theirTradePlatStr)
	else
		info._bothAccepted = false
	end
end

local function TryEmitTradeStartLog(this, forceNow)
	if Interface and Interface.IsShuttingDown then return end
	local info = this and TradeWindow.TradeInfo[this]
	if not info or info._startLogPrinted then return end

	local gBalStr = NormalizeDigits(info.myGoldBalanceStr)
	local pBalStr = NormalizeDigits(info.myPlatBalanceStr)
	if (gBalStr ~= "0" or pBalStr ~= "0") or forceNow then
		info._startGoldBalStr  = gBalStr
		info._startPlatBalStr  = pBalStr
		info._startLogPrinted  = true
		info._startLogWaitSec  = 0

		local partnerName = ResolveActorNameUtf8(info.tradeNameW or info.tradeName, false)
		local balText     = FormatAccountBalance(pBalStr, gBalStr)
		local msg = IsEnglish()
			and string.format("[Trade Start (with %s)] Your Bank: %s", partnerName, balText)
			or  string.format("[トレード開始(相手: %s)] 自分の口座残高: %s", partnerName, balText)
		PrintTradeSystemLog(msg)
	end
end

local function PrintResolvedTradeEndLog(snap, isCompleted)
	if not snap or (Interface and Interface.IsShuttingDown) then return end

	local beforeTotal = snap.beforeTotal or "0"
	local afterTotal  = beforeTotal
	if isCompleted then
		if snap.liveChanged then
			afterTotal = snap.liveTotal or beforeTotal
		else
			afterTotal = SubDigits(AddDigits(beforeTotal, snap.theirOfferTotal or "0"), snap.myOfferTotal or "0")
		end
	end

	local afterPlat, afterGold = SplitTotalGpDigits(afterTotal)
	local partnerName = snap.partnerName or "Partner"
	local balText     = FormatAccountBalance(afterPlat, afterGold)
	local diffText    = FormatSignedDiff(beforeTotal, afterTotal)

	local bagSuffix = ""
	local startBag = tonumber(snap.startBag) or 0
	local nowBag   = GetBackpackGoldNow()
	if nowBag ~= startBag then
		local bagDiff = FormatSignedDiff(tostring(startBag), tostring(nowBag))
		bagSuffix = IsEnglish()
			and string.format(" (Your Bag: %s gp / Diff: %s)", FormatDigitsWithCommas(nowBag), bagDiff)
			or  string.format("（自分の手持ち: %s gp / 差額: %s）", FormatDigitsWithCommas(nowBag), bagDiff)
	elseif isCompleted then
		ScheduleBagGoldFollowup(partnerName, startBag)
	end

	local msg
	if isCompleted then
		msg = IsEnglish()
			and string.format("[Trade Complete (with %s)] Your Bank: %s | Diff: %s%s", partnerName, balText, diffText, bagSuffix)
			or  string.format("[トレード終了(相手: %s)] 自分の口座残高: %s | 差額: %s%s", partnerName, balText, diffText, bagSuffix)
	else
		msg = IsEnglish()
			and string.format("[Trade Cancelled (with %s)] Your Bank: %s | Diff: %s%s", partnerName, balText, diffText, bagSuffix)
			or  string.format("[トレード中止(相手: %s)] 自分の口座残高: %s | 差額: %s%s", partnerName, balText, diffText, bagSuffix)
	end
	PrintTradeSystemLog(msg)
end

local function EmitTradeEndLog(this)
	if Interface and Interface.IsShuttingDown then return end
	local info = this and TradeWindow.TradeInfo[this]
	if not info or info._endLogPrinted then return end
	info._endLogPrinted = true

	-- Ensure start baseline exists even if window closed before delayed balance timer expired
	if not info._startLogPrinted then
		info._startGoldBalStr = NormalizeDigits(info.myGoldBalanceStr)
		info._startPlatBalStr = NormalizeDigits(info.myPlatBalanceStr)
	end

	local startGoldStr = NormalizeDigits(info._startGoldBalStr)
	local startPlatStr = NormalizeDigits(info._startPlatBalStr)
	local beforeTotal  = TotalGpDigits(startPlatStr, startGoldStr)

	local raw = WindowData and WindowData.TradeInfo or {}
	local liveGoldStr = NormalizeDigits((raw.myGoldBalance ~= nil) and raw.myGoldBalance or info.myGoldBalanceStr)
	local livePlatStr = NormalizeDigits((raw.myPlatBalance ~= nil) and raw.myPlatBalance or info.myPlatBalanceStr)
	local liveTotal   = TotalGpDigits(livePlatStr, liveGoldStr)
	local liveChanged = (CompareDigits(liveTotal, beforeTotal) ~= 0)

	local myG = info._bothAccepted and info._finalMyGoldStr or NormalizeDigits(info.myTradeGoldStr)
	local myP = info._bothAccepted and info._finalMyPlatStr or NormalizeDigits(info.myTradePlatStr)
	local thG = info._bothAccepted and info._finalTheirGoldStr or NormalizeDigits(info.theirTradeGoldStr)
	local thP = info._bothAccepted and info._finalTheirPlatStr or NormalizeDigits(info.theirTradePlatStr)

	local snap = {
		partnerName     = ResolveActorNameUtf8(info.tradeNameW or info.tradeName, false),
		beforeTotal     = beforeTotal,
		liveTotal       = liveTotal,
		liveChanged     = liveChanged,
		myOfferTotal    = TotalGpDigits(myP, myG),
		theirOfferTotal = TotalGpDigits(thP, thG),
		startBag        = tonumber(info._startBagGold) or 0,
		startChatCount  = tonumber(info._startChatCount) or 0,
	}

	-- BUG-326: Check recent server system messages already in Chat log before deciding completion/cancellation
	local chatOutcome = ScanRecentTradeChatOutcome(snap.startChatCount)
	if chatOutcome == "completed" then
		info._serverCompleted = true
	elseif chatOutcome == "cancelled" then
		info._serverCancelled = true
	elseif chatOutcome == "balance" then
		info._serverBalanceNotice = true
	end

	local bothNow = (info._bothAccepted == true)
		or (info.containerIdAccept == true and ((raw.containerId2Accept == true) or (info.containerId2Accept == true)))

	-- Priority 1: Explicit server completion message -> immediate [Trade Complete] (0.00s delay)
	if info._serverCompleted then
		PrintResolvedTradeEndLog(snap, true)
		return
	end
	-- Priority 2: Explicit user or server cancellation -> immediate [Trade Cancelled]
	if info._userCancelled or info._serverCancelled then
		PrintResolvedTradeEndLog(snap, false)
		return
	end
	-- Priority 3: Both accepted or balance already changed (or bank balance notice arrived while we accepted)
	if bothNow or liveChanged or (info.containerIdAccept == true and info._serverBalanceNotice == true) then
		PrintResolvedTradeEndLog(snap, true)
		return
	end

	-- Priority 4: We accepted first and server closed before sending partner accept or system message yet
	-- Wait up to 0.30s for packet-reordered "Trade completed" / "Bank balance" / "Trade cancelled" system message
	if info.containerIdAccept == true and Artemis and Artemis.Scheduler and Artemis.Scheduler.Register and Artemis.Scheduler.Unregister then
		local taskName = "TradeWindowEndLogResolve_" .. tostring(this)
		local waitLeft = 0.30
		Artemis.Scheduler.Register(taskName, "fast", function(dt)
			waitLeft = waitLeft - (tonumber(dt) or 0.05)
			local outcome = ScanRecentTradeChatOutcome(snap.startChatCount)
			if outcome == "completed" or outcome == "balance" then
				Artemis.Scheduler.Unregister(taskName)
				PrintResolvedTradeEndLog(snap, true)
				return
			elseif outcome == "cancelled" then
				Artemis.Scheduler.Unregister(taskName)
				PrintResolvedTradeEndLog(snap, false)
				return
			end
			if waitLeft <= 0 then
				Artemis.Scheduler.Unregister(taskName)
				PrintResolvedTradeEndLog(snap, snap.liveChanged == true)
			end
		end)
		return
	end

	PrintResolvedTradeEndLog(snap, false)
end

TradeWindow.TotalGpDigits        = TotalGpDigits
TradeWindow.SplitTotalGpDigits   = SplitTotalGpDigits
TradeWindow.FormatAccountBalance = FormatAccountBalance
TradeWindow.FormatSignedDiff     = FormatSignedDiff

----------------------------------------------------------------
-- Crisp Font, Theme-Aware Color & Flat Button Helpers
----------------------------------------------------------------
local function GetTheme()
	return (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
end

local function ApplyLabelFontAndColor(lblName, baseFont, r, g, b)
	if not lblName or not DoesWindowNameExist(lblName) then return end
	local fontSpec = baseFont or "UO_Chat_UMEGOTHIC_13pt"
	local resolvedFont, lineSp = fontSpec, 14
	if Artemis and Artemis.UI and Artemis.UI.ResolveCrispFont then
		local rf, ls = Artemis.UI.ResolveCrispFont(fontSpec, lblName)
		if rf then
			resolvedFont = rf
			lineSp = ls or 14
		end
	end
	if LabelSetFont then
		pcall(LabelSetFont, lblName, resolvedFont, lineSp)
	end
	if r and g and b then
		if Artemis and Artemis.UI and Artemis.UI.ForceLabelColor then
			Artemis.UI.ForceLabelColor(lblName, r, g, b, true)
		else
			LabelSetTextColor(lblName, r, g, b)
		end
	end
end

local function ApplyEditFontAndColor(editName, baseFont, r, g, b)
	if not editName or not DoesWindowNameExist(editName) then return end
	local fontSpec = baseFont or "UO_Chat_UMEGOTHIC_13pt"
	local resolvedFont, lineSp = fontSpec, 14
	if Artemis and Artemis.UI and Artemis.UI.ResolveCrispFont then
		local rf, ls = Artemis.UI.ResolveCrispFont(fontSpec, editName)
		if rf then
			resolvedFont = rf
			lineSp = ls or 14
		end
	end
	if TextEditBoxSetFont then
		pcall(TextEditBoxSetFont, editName, resolvedFont, lineSp)
	end
	if TextEditBoxSetTextColor and r and g and b then
		pcall(TextEditBoxSetTextColor, editName, r, g, b)
	end
end

local function SetFlatButtonLabel(btnName, textW, r, g, b, baseFont)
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
		ApplyLabelFontAndColor(lbl, baseFont or "UO_Chat_UMEGOTHIC_13pt", r, g, b)
	else
		ButtonSetText(btnName, textW or L"")
	end
end

local function ApplyFlatButtonVisual(btnName, st)
	if not btnName or not st or not DoesWindowNameExist(btnName) then
		return
	end
	if DoesWindowNameExist(btnName .. "BGStripe") then
		WindowSetShowing(btnName .. "BGStripe", false)
	end
	if DoesWindowNameExist(btnName .. "Strike") then
		WindowSetShowing(btnName .. "Strike", false)
	end
	local a = st.a or 0.95
	if DoesWindowNameExist(btnName .. "Border") and st.bdr then
		WindowSetTintColor(btnName .. "Border", st.bdr[1], st.bdr[2], st.bdr[3])
		WindowSetAlpha(btnName .. "Border", a)
	end
	if DoesWindowNameExist(btnName .. "BG") and st.bg then
		WindowSetTintColor(btnName .. "BG", st.bg[1], st.bg[2], st.bg[3])
		WindowSetAlpha(btnName .. "BG", a)
	end
	if DoesWindowNameExist(btnName .. "Label") and st.txt then
		ApplyLabelFontAndColor(btnName .. "Label", st.font or "UO_Chat_UMEGOTHIC_13pt", st.txt[1], st.txt[2], st.txt[3])
	end
end

local function RegisterAndStyleButton(btnName, normalStyle, hoverStyle)
	TradeWindow._BtnStyles[btnName] = { normal = normalStyle, hover = hoverStyle }
	ApplyFlatButtonVisual(btnName, normalStyle)
end

local function SetButtonHoverState(btnName, isHovered)
	local rec = btnName and TradeWindow._BtnStyles[btnName]
	if not rec then return end
	local st = isHovered and rec.hover or rec.normal
	if st then
		ApplyFlatButtonVisual(btnName, st)
	end
end

local function ResolveRootTradeWindow(winName)
	local cur = winName or (SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name) or ""
	while cur and cur ~= "" and cur ~= "Root" do
		if TradeWindow.TradeInfo[cur] ~= nil then
			return cur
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
-- Theme & Visual Styling (All 7 Themes incl. 4 Light Themes)
----------------------------------------------------------------
local function GetSemanticPalette()
	local T = GetTheme()
	local isLight = (T.IsLightTheme == true)

	local wbg  = T.WindowBG     or { r = 17,  g = 23,  b = 35,  a = 0.95 }
	local hdr  = T.HeaderBG     or { r = 22,  g = 31,  b = 46,  a = 0.98 }
	local card = T.CardBG       or { r = 24,  g = 33,  b = 48,  a = 0.92 }
	local inp  = T.InputBG      or { r = 9,   g = 13,  b = 20,  a = 0.96 }
	local bdr  = T.WindowBorder or { r = 54,  g = 72,  b = 98,  a = 0.96 }
	local cbdr = T.CardBorder   or bdr
	local acc  = T.WindowAccent or { r = 56,  g = 189, b = 248, a = 1.00 }
	local pri  = T.TextPrimary  or (isLight and { r = 38, g = 18, b = 4 } or { r = 241, g = 245, b = 249 })
	local sec  = T.TextSecondary or (isLight and { r = 92, g = 58, b = 22 } or { r = 156, g = 172, b = 194 })
	local btnN = T.BtnNormalBG  or (isLight and { r = 240, g = 228, b = 204 } or { r = 28, g = 40, b = 58 })
	local btnNB = T.BtnNormalBorder or cbdr
	local btnH = T.BtnHoverBG   or (isLight and { r = 238, g = 202, b = 118 } or { r = 44, g = 68, b = 104 })
	local btnHB = T.BtnHoverBorder or acc
	local slotBG = T.SlotBG or inp
	local slotBdr = T.SlotOccupiedBorder or cbdr

	local goldTxt = isLight and { 138, 80, 6 }   or { 250, 215, 90 }
	local platTxt = isLight and { 24, 88, 138 }  or { 185, 225, 255 }
	local titleTxt = isLight and { pri.r, pri.g, pri.b } or { 248, 218, 124 }

	local myHdrBG    = isLight and { math.max(0, (hdr.r or 210) - 10), math.min(255, (hdr.g or 195) + 4), math.min(255, (hdr.b or 170) + 12) } or { 18, 44, 68 }
	local myHdrTxt   = isLight and { 18, 72, 114 } or { 130, 225, 255 }
	local thHdrBG    = isLight and { math.min(255, (hdr.r or 210) + 8), math.max(0, (hdr.g or 195) - 2), math.max(0, (hdr.b or 170) - 14) } or { 58, 38, 20 }
	local thHdrTxt   = isLight and { 132, 64, 8 } or { 250, 210, 110 }

	return {
		T = T,
		isLight = isLight,
		wbg = wbg,
		hdr = hdr,
		card = card,
		inp = inp,
		bdr = bdr,
		cbdr = cbdr,
		acc = acc,
		pri = pri,
		sec = sec,
		btnN = btnN,
		btnNB = btnNB,
		btnH = btnH,
		btnHB = btnHB,
		slotBG = slotBG,
		slotBdr = slotBdr,
		goldTxt = goldTxt,
		platTxt = platTxt,
		titleTxt = titleTxt,
		myHdrBG = myHdrBG,
		myHdrTxt = myHdrTxt,
		thHdrBG = thHdrBG,
		thHdrTxt = thHdrTxt,
	}
end

function TradeWindow.StyleItemRow(slotName, isMySide, palOpt)
	if not slotName or not DoesWindowNameExist(slotName) then return end
	local P = palOpt or GetSemanticPalette()
	local rowBg = P.T.RowOddBG or P.card
	local rowBdr
	if P.isLight then
		rowBdr = isMySide and { P.cbdr.r or 140, P.cbdr.g or 115, P.cbdr.b or 85 } or { P.acc.r or 158, P.acc.g or 96, P.acc.b or 32 }
	else
		rowBdr = isMySide and { 44, 78, 112 } or { 96, 70, 38 }
	end

	if DoesWindowNameExist(slotName .. "Border") then
		WindowSetTintColor(slotName .. "Border", rowBdr[1], rowBdr[2], rowBdr[3])
		WindowSetAlpha(slotName .. "Border", 0.92)
	end
	if DoesWindowNameExist(slotName .. "BG") then
		WindowSetTintColor(slotName .. "BG", rowBg.r or 20, rowBg.g or 28, rowBg.b or 42)
		WindowSetAlpha(slotName .. "BG", P.isLight and 0.95 or 0.92)
	end
	if DoesWindowNameExist(slotName .. "IconHolderBorder") then
		WindowSetTintColor(slotName .. "IconHolderBorder", P.slotBdr.r or 58, P.slotBdr.g or 78, P.slotBdr.b or 108)
		WindowSetAlpha(slotName .. "IconHolderBorder", 0.95)
	end
	if DoesWindowNameExist(slotName .. "IconHolderBg") then
		WindowSetTintColor(slotName .. "IconHolderBg", P.slotBG.r or 12, P.slotBG.g or 17, P.slotBG.b or 27)
		WindowSetAlpha(slotName .. "IconHolderBg", 0.96)
	end
	ApplyLabelFontAndColor(slotName .. "Name", "UO_Chat_UMEGOTHIC_13pt", P.pri.r, P.pri.g, P.pri.b)
	ApplyLabelFontAndColor(slotName .. "QtyBadge", "UO_Chat_UMEGOTHIC_11pt", 255, 240, 150)
end

function TradeWindow.ApplyTheme(this)
	if not this or not DoesWindowNameExist(this) then
		return
	end

	local P = GetSemanticPalette()
	local T = P.T
	local isLight = P.isLight
	local bgAlpha = tonumber(P.wbg.a) or 0.95

	if DoesWindowNameExist(this .. "FrameBorder") then
		WindowSetTintColor(this .. "FrameBorder", P.bdr.r or 54, P.bdr.g or 72, P.bdr.b or 98)
		WindowSetAlpha(this .. "FrameBorder", 0.98)
	end
	if DoesWindowNameExist(this .. "FrameBG") then
		WindowSetTintColor(this .. "FrameBG", P.wbg.r or 17, P.wbg.g or 23, P.wbg.b or 35)
		WindowSetAlpha(this .. "FrameBG", bgAlpha)
	end
	if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
		Artemis.Theme.ApplyStripe(this .. "FrameBG", 1.0, bgAlpha)
	elseif DoesWindowNameExist(this .. "FrameBGStripe") then
		WindowSetAlpha(this .. "FrameBGStripe", tonumber(T.StripeAlpha) or 0.0)
	end
	if DoesWindowNameExist(this .. "HeaderBar") then
		WindowSetTintColor(this .. "HeaderBar", P.hdr.r or 22, P.hdr.g or 31, P.hdr.b or 46)
		WindowSetAlpha(this .. "HeaderBar", 0.98)
	end
	if DoesWindowNameExist(this .. "HeaderAccent") then
		WindowSetTintColor(this .. "HeaderAccent", P.acc.r or 56, P.acc.g or 189, P.acc.b or 248)
		WindowSetAlpha(this .. "HeaderAccent", 0.96)
	end

	ApplyLabelFontAndColor(this .. "Title", "UO_Chat_UMEGOTHIC_13pt", P.titleTxt[1], P.titleTxt[2], P.titleTxt[3])

	-- Close Button (3D Red X Icon + Hover highlight)
	local closeBtn = this .. "CloseBtn"
	SetFlatButtonLabel(closeBtn, W("×"), 255, 220, 220, "UO_Chat_UMEGOTHIC_13pt")
	RegisterAndStyleButton(
		closeBtn,
		{ bg = { 132, 32, 42 }, bdr = { 210, 74, 84 }, txt = { 255, 225, 225 }, a = 0.95 },
		{ bg = { 176, 42, 54 }, bdr = { 250, 120, 128 }, txt = { 255, 245, 245 }, a = 1.00 }
	)
	if Artemis and Artemis.UI and Artemis.UI.ApplyCloseButtonIcon then
		Artemis.UI.ApplyCloseButtonIcon(closeBtn, 24, 22, "ui_icon_sysmon_close")
	end

	-- Balance Bar
	if DoesWindowNameExist(this .. "BalanceDescFrame") then
		WindowSetTintColor(this .. "BalanceDescFrame", P.cbdr.r or 54, P.cbdr.g or 72, P.cbdr.b or 98)
		WindowSetAlpha(this .. "BalanceDescFrame", 0.92)
	end
	if DoesWindowNameExist(this .. "BalanceDescBG") then
		WindowSetTintColor(this .. "BalanceDescBG", P.card.r or 24, P.card.g or 33, P.card.b or 48)
		WindowSetAlpha(this .. "BalanceDescBG", isLight and 0.96 or 0.92)
	end
	ApplyLabelFontAndColor(this .. "BalanceDescCaption", "UO_Chat_UMEGOTHIC_13pt", P.sec.r, P.sec.g, P.sec.b)
	ApplyLabelFontAndColor(this .. "BalanceDescBalanceGold", "UO_Chat_UMEGOTHIC_13pt", P.goldTxt[1], P.goldTxt[2], P.goldTxt[3])
	ApplyLabelFontAndColor(this .. "BalanceDescBalancePlat", "UO_Chat_UMEGOTHIC_13pt", P.platTxt[1], P.platTxt[2], P.platTxt[3])

	-- Column Section Headers
	if DoesWindowNameExist(this .. "ItemDescLeftBG") then
		WindowSetTintColor(this .. "ItemDescLeftBG", P.myHdrBG[1], P.myHdrBG[2], P.myHdrBG[3])
		WindowSetAlpha(this .. "ItemDescLeftBG", 0.95)
	end
	if DoesWindowNameExist(this .. "ItemDescRightBG") then
		WindowSetTintColor(this .. "ItemDescRightBG", P.thHdrBG[1], P.thHdrBG[2], P.thHdrBG[3])
		WindowSetAlpha(this .. "ItemDescRightBG", 0.95)
	end
	ApplyLabelFontAndColor(this .. "ItemDescMyOffer", "UO_Chat_UMEGOTHIC_13pt", P.myHdrTxt[1], P.myHdrTxt[2], P.myHdrTxt[3])
	ApplyLabelFontAndColor(this .. "ItemDescTradeOffer", "UO_Chat_UMEGOTHIC_13pt", P.thHdrTxt[1], P.thHdrTxt[2], P.thHdrTxt[3])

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
			WindowSetTintColor(panel .. "Frame", P.cbdr.r or 54, P.cbdr.g or 72, P.cbdr.b or 98)
			WindowSetAlpha(panel .. "Frame", 0.92)
		end
		if DoesWindowNameExist(panel .. "BG") then
			WindowSetTintColor(panel .. "BG", P.card.r or 24, P.card.g or 33, P.card.b or 48)
			WindowSetAlpha(panel .. "BG", isLight and 0.96 or 0.92)
		end
	end

	-- Input field wells & currency labels
	local goldPanel = this .. "PlayerAcceptGold"
	local waitPanel = this .. "PlayerWaitingGold"
	for _, kind in ipairs({ "GoldInput", "PlatInput" }) do
		if DoesWindowNameExist(goldPanel .. kind .. "Border") then
			WindowSetTintColor(goldPanel .. kind .. "Border", P.acc.r or 56, P.acc.g or 160, P.acc.b or 220)
			WindowSetAlpha(goldPanel .. kind .. "Border", isLight and 0.85 or 0.95)
		end
		if DoesWindowNameExist(goldPanel .. kind .. "BG") then
			WindowSetTintColor(goldPanel .. kind .. "BG", P.inp.r or 9, P.inp.g or 13, P.inp.b or 20)
			WindowSetAlpha(goldPanel .. kind .. "BG", 0.98)
		end
	end

	ApplyEditFontAndColor(goldPanel .. "AmountGold", "UO_Chat_UMEGOTHIC_13pt", P.pri.r, P.pri.g, P.pri.b)
	ApplyEditFontAndColor(goldPanel .. "AmountPlat", "UO_Chat_UMEGOTHIC_13pt", P.pri.r, P.pri.g, P.pri.b)

	ApplyLabelFontAndColor(goldPanel .. "GoldTag", "UO_Chat_UMEGOTHIC_13pt", P.goldTxt[1], P.goldTxt[2], P.goldTxt[3])
	ApplyLabelFontAndColor(goldPanel .. "PlatTag", "UO_Chat_UMEGOTHIC_13pt", P.platTxt[1], P.platTxt[2], P.platTxt[3])
	ApplyLabelFontAndColor(goldPanel .. "AmountGoldWtihCommas", "UO_Chat_UMEGOTHIC_13pt", P.goldTxt[1], P.goldTxt[2], P.goldTxt[3])
	ApplyLabelFontAndColor(goldPanel .. "AmountPlatWtihCommas", "UO_Chat_UMEGOTHIC_13pt", P.platTxt[1], P.platTxt[2], P.platTxt[3])

	ApplyLabelFontAndColor(waitPanel .. "GoldTag", "UO_Chat_UMEGOTHIC_13pt", P.goldTxt[1], P.goldTxt[2], P.goldTxt[3])
	ApplyLabelFontAndColor(waitPanel .. "PlatTag", "UO_Chat_UMEGOTHIC_13pt", P.platTxt[1], P.platTxt[2], P.platTxt[3])
	ApplyLabelFontAndColor(waitPanel .. "AmountGold", "UO_Chat_UMEGOTHIC_13pt", P.goldTxt[1], P.goldTxt[2], P.goldTxt[3])
	ApplyLabelFontAndColor(waitPanel .. "AmountPlat", "UO_Chat_UMEGOTHIC_13pt", P.platTxt[1], P.platTxt[2], P.platTxt[3])

	ApplyLabelFontAndColor(this .. "PlayerAcceptName", "UO_Chat_UMEGOTHIC_13pt", P.pri.r, P.pri.g, P.pri.b)
	ApplyLabelFontAndColor(this .. "TradeAcceptName", "UO_Chat_UMEGOTHIC_13pt", P.thHdrTxt[1], P.thHdrTxt[2], P.thHdrTxt[3])

	-- Quick Gold Buttons (noStripe + 7-theme adaptive + hover highlight)
	local clrN, clrH, stepN, stepH, bigN, bigH
	if isLight then
		clrN  = { bg = { 232, 188, 188 }, bdr = { 164, 64, 70 }, txt = { 112, 18, 22 }, a = 0.96 }
		clrH  = { bg = { 218, 154, 156 }, bdr = { 188, 44, 52 }, txt = { 82, 8, 12 }, a = 1.00 }
		stepN = { bg = { P.btnN.r, P.btnN.g, P.btnN.b }, bdr = { P.btnNB.r, P.btnNB.g, P.btnNB.b }, txt = { P.pri.r, P.pri.g, P.pri.b }, a = 0.96 }
		stepH = { bg = { P.btnH.r, P.btnH.g, P.btnH.b }, bdr = { P.btnHB.r, P.btnHB.g, P.btnHB.b }, txt = { P.pri.r, P.pri.g, P.pri.b }, a = 1.00 }
		bigN  = { bg = { 236, 212, 152 }, bdr = { 166, 114, 34 }, txt = { 96, 48, 4 }, a = 0.96 }
		bigH  = { bg = { 228, 192, 108 }, bdr = { 176, 98, 14 }, txt = { 66, 30, 0 }, a = 1.00 }
	else
		clrN  = { bg = { 68, 28, 34 }, bdr = { 165, 72, 82 }, txt = { 255, 210, 210 }, a = 0.95 }
		clrH  = { bg = { 104, 38, 48 }, bdr = { 232, 104, 116 }, txt = { 255, 238, 238 }, a = 1.00 }
		stepN = { bg = { P.btnN.r, P.btnN.g, P.btnN.b }, bdr = { P.btnNB.r, P.btnNB.g, P.btnNB.b }, txt = { 218, 236, 255 }, a = 0.95 }
		stepH = { bg = { P.btnH.r, P.btnH.g, P.btnH.b }, bdr = { P.btnHB.r, P.btnHB.g, P.btnHB.b }, txt = { 246, 252, 255 }, a = 1.00 }
		bigN  = { bg = { 54, 42, 18 }, bdr = { 185, 144, 52 }, txt = { 255, 232, 148 }, a = 0.95 }
		bigH  = { bg = { 82, 62, 24 }, bdr = { 242, 194, 78 }, txt = { 255, 246, 192 }, a = 1.00 }
	end

	local quickBtns = {
		{ suffix = "BtnGoldClear", label = LText("クリア", "Clear"), norm = clrN,  hov = clrH },
		{ suffix = "BtnGold10k",   label = "+10k",                   norm = stepN, hov = stepH },
		{ suffix = "BtnGold100k",  label = "+100k",                  norm = stepN, hov = stepH },
		{ suffix = "BtnGold1m",    label = "+1M",                    norm = bigN,  hov = bigH },
		{ suffix = "BtnGold10m",   label = "+10M",                   norm = bigN,  hov = bigH },
	}
	for _, qb in ipairs(quickBtns) do
		local bName = goldPanel .. qb.suffix
		SetFlatButtonLabel(bName, W(qb.label), qb.norm.txt[1], qb.norm.txt[2], qb.norm.txt[3], "UO_Chat_UMEGOTHIC_13pt")
		RegisterAndStyleButton(bName, qb.norm, qb.hov)
	end

	-- Re-style all existing item row cards for the active theme
	local info = TradeWindow.TradeInfo[this]
	local slotsByCont = TradeWindow.NumCreatedSlots[this]
	if info and slotsByCont then
		local mySlots = info.containerId and tonumber(slotsByCont[info.containerId]) or 0
		for i = 1, mySlots do
			TradeWindow.StyleItemRow(this .. "PlayerListScrollWindowScrollChildItem" .. i, true, P)
		end
		local theirSlots = info.containerId2 and tonumber(slotsByCont[info.containerId2]) or 0
		for i = 1, theirSlots do
			TradeWindow.StyleItemRow(this .. "TraderListScrollWindowScrollChildItem" .. i, false, P)
		end
	end

	TradeWindow.RefreshSafetyBanner(this)
	TradeWindow.UpdateAcceptVisuals(this)
end

function TradeWindow.ApplyAllOpenThemes()
	for wName, _ in pairs(TradeWindow.OpenContainers) do
		if DoesWindowNameExist(wName) then
			TradeWindow.ApplyTheme(wName)
			TradeWindow.RefreshOpenItemsText(wName)
		end
	end
end

function TradeWindow.RefreshOpenItemsText(this)
	local info = this and TradeWindow.TradeInfo[this]
	if not info then return end
	local contIds = { info.containerId, info.containerId2 }
	for _, cid in ipairs(contIds) do
		local cData = cid and WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[cid]
		if cData and cData.ContainedItems then
			local n = tonumber(cData.numItems) or 0
			for i = 1, n do
				local it = cData.ContainedItems[i]
				if it and it.objectId then
					TradeWindow.UpdateObject(this, it.objectId)
				end
			end
		end
	end
end

function TradeWindow.RefreshLocalizedTexts(this)
	local info = this and TradeWindow.TradeInfo[this]
	if not info or not DoesWindowNameExist(this) then return end

	local partnerName = ResolveActorNameUtf8(info.tradeNameW or info.tradeName, false)
	local playerName  = ResolveActorNameUtf8(info.playerName, true)

	if DoesWindowNameExist(this .. "Title") then
		local prefix = LText("◆ プレイヤー間トレード — 取引相手: ", "◆ Secure Trade — Partner: ")
		LabelSetText(this .. "Title", W(FitText(prefix .. partnerName, "UO_Chat_UMEGOTHIC_13pt", 656)))
	end
	if DoesWindowNameExist(this .. "BalanceDescCaption") then
		LabelSetText(this .. "BalanceDescCaption", W(LText("銀行口座残高:", "Account Balance:")))
	end
	if DoesWindowNameExist(this .. "PlayerAcceptGoldGoldTag") then
		LabelSetText(this .. "PlayerAcceptGoldGoldTag", W("Gold:"))
	end
	if DoesWindowNameExist(this .. "PlayerAcceptGoldPlatTag") then
		LabelSetText(this .. "PlayerAcceptGoldPlatTag", W("Plat:"))
	end
	if DoesWindowNameExist(this .. "PlayerWaitingGoldGoldTag") then
		LabelSetText(this .. "PlayerWaitingGoldGoldTag", W(LText("相手提示 Gold:", "Partner Gold:")))
	end
	if DoesWindowNameExist(this .. "PlayerWaitingGoldPlatTag") then
		LabelSetText(this .. "PlayerWaitingGoldPlatTag", W(LText("相手提示 Plat:", "Partner Plat:")))
	end
	if DoesWindowNameExist(this .. "PlayerAcceptName") then
		local selfLabel = LText("自分: ", "You: ") .. playerName
		LabelSetText(this .. "PlayerAcceptName", W(FitText(selfLabel, "UO_Chat_UMEGOTHIC_13pt", 150)))
	end
	if DoesWindowNameExist(this .. "TradeAcceptName") then
		local partnerLabel = LText("相手: ", "Partner: ") .. partnerName
		LabelSetText(this .. "TradeAcceptName", W(FitText(partnerLabel, "UO_Chat_UMEGOTHIC_13pt", 150)))
	end

	TradeWindow.UpdateColumnHeaders(this)
	TradeWindow.RefreshSafetyBanner(this)
	TradeWindow.UpdateAcceptVisuals(this)
	TradeWindow.RefreshOpenItemsText(this)
end

function TradeWindow.RefreshAllLanguageUI()
	for wName, _ in pairs(TradeWindow.OpenContainers) do
		if DoesWindowNameExist(wName) then
			TradeWindow.ApplyTheme(wName)
			TradeWindow.RefreshLocalizedTexts(wName)
		end
	end
end

----------------------------------------------------------------
-- Anti-Scam Modification Cooldown & Visual Banner
----------------------------------------------------------------
function TradeWindow.TriggerPartnerModifiedAlert(this, reasonKey)
	local info = TradeWindow.TradeInfo[this]
	if not info or not info._initialSyncDone then
		return
	end
	info.safetyCooldown = SAFETY_COOLDOWN_SEC
	info.lastAlertKind  = reasonKey or "generic"
	TradeWindow.RefreshSafetyBanner(this)
	TradeWindow.UpdateAcceptVisuals(this)
end

function TradeWindow.RefreshSafetyBanner(this)
	local info = TradeWindow.TradeInfo[this]
	if not info or not DoesWindowNameExist(this) then
		return
	end
	local P = GetSemanticPalette()
	local waitGoldWin  = this .. "PlayerWaitingGold"
	local bgWin        = waitGoldWin .. "SafetyBG"
	local noteLbl      = waitGoldWin .. "SafetyNote"
	local traderBorder = this .. "TraderListFrame"
	local waitBorder   = waitGoldWin .. "Frame"

	local cd = tonumber(info.safetyCooldown) or 0
	if cd > 0 then
		if DoesWindowNameExist(bgWin) then
			if P.isLight then
				WindowSetTintColor(bgWin, 248, 214, 152)
			else
				WindowSetTintColor(bgWin, 110, 52, 14)
			end
			WindowSetAlpha(bgWin, 0.96)
		end
		if DoesWindowNameExist(noteLbl) then
			local rawMsg
			if info.lastAlertKind == "gold" then
				rawMsg = string.format(LText("[!] 相手が金額を変更しました (ロック %.1fs)", "[!] Partner modified gold (Lock %.1fs)"), cd)
			elseif info.lastAlertKind == "items" then
				rawMsg = string.format(LText("[!] 相手がアイテムを変更しました (ロック %.1fs)", "[!] Partner modified items (Lock %.1fs)"), cd)
			else
				rawMsg = string.format(LText("[!] 相手が変更しました (ロック %.1fs)", "[!] Partner modified offer (Lock %.1fs)"), cd)
			end
			LabelSetText(noteLbl, W(FitText(rawMsg, "UO_Chat_UMEGOTHIC_11pt", 314)))
			if P.isLight then
				ApplyLabelFontAndColor(noteLbl, "UO_Chat_UMEGOTHIC_11pt", 128, 44, 6)
			else
				ApplyLabelFontAndColor(noteLbl, "UO_Chat_UMEGOTHIC_11pt", 255, 224, 128)
			end
		end
		local warnBdr = P.isLight and { 196, 98, 16 } or { 245, 165, 45 }
		if DoesWindowNameExist(traderBorder) then
			WindowSetTintColor(traderBorder, warnBdr[1], warnBdr[2], warnBdr[3])
		end
		if DoesWindowNameExist(waitBorder) then
			WindowSetTintColor(waitBorder, warnBdr[1], warnBdr[2], warnBdr[3])
		end
	else
		if DoesWindowNameExist(bgWin) then
			local sbg = P.isLight and (P.T.ChromeBG or P.inp) or P.inp
			WindowSetTintColor(bgWin, sbg.r or 14, sbg.g or 22, sbg.b or 34)
			WindowSetAlpha(bgWin, P.isLight and 0.92 or 0.90)
		end
		if DoesWindowNameExist(noteLbl) then
			local baseMsg = LText("※ 内容変更時は双方の承認が自動解除されます", "Changes automatically reset both approvals")
			LabelSetText(noteLbl, W(FitText(baseMsg, "UO_Chat_UMEGOTHIC_11pt", 314)))
			ApplyLabelFontAndColor(noteLbl, "UO_Chat_UMEGOTHIC_11pt", P.sec.r, P.sec.g, P.sec.b)
		end
		if DoesWindowNameExist(traderBorder) then
			WindowSetTintColor(traderBorder, P.cbdr.r or 54, P.cbdr.g or 72, P.cbdr.b or 98)
		end
		if DoesWindowNameExist(waitBorder) then
			WindowSetTintColor(waitBorder, P.cbdr.r or 54, P.cbdr.g or 72, P.cbdr.b or 98)
		end
	end
end

----------------------------------------------------------------
-- Lifecycle: Initialize / Shutdown / Close
----------------------------------------------------------------
-- BUG-341: Release Gold/Plat EditBox focus on Accept/Cancel/QuickGold/Shutdown so UOSA.exe detaches IME
local function BlurTradeGoldInputs(winName)
	if not WindowAssignFocus then return end
	if type(winName) == "string" and winName ~= "" then
		local gBox = winName .. "PlayerAcceptGoldAmountGold"
		local pBox = winName .. "PlayerAcceptGoldAmountPlat"
		if DoesWindowNameExist(gBox) then pcall(WindowAssignFocus, gBox, false) end
		if DoesWindowNameExist(pBox) then pcall(WindowAssignFocus, pBox, false) end
	elseif type(TradeWindow.OpenContainers) == "table" then
		for wName, _ in pairs(TradeWindow.OpenContainers) do
			if type(wName) == "string" and wName ~= "" then
				local gBox = wName .. "PlayerAcceptGoldAmountGold"
				local pBox = wName .. "PlayerAcceptGoldAmountPlat"
				if DoesWindowNameExist(gBox) then pcall(WindowAssignFocus, gBox, false) end
				if DoesWindowNameExist(pBox) then pcall(WindowAssignFocus, pBox, false) end
			end
		end
	end
end

function TradeWindow.OnCloseDialog()
	if Artemis and Artemis.RareDropAlert and Artemis.RareDropAlert.NotifyTradeOrShopActivity then
		pcall(Artemis.RareDropAlert.NotifyTradeOrShopActivity, "trade", 3.5)
	end
	local this = ResolveRootTradeWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	BlurTradeGoldInputs(this)
	if this and TradeWindow.TradeInfo[this] then
		TradeWindow.TradeInfo[this]._userCancelled = true
	else
		for wName, _ in pairs(TradeWindow.OpenContainers) do
			if TradeWindow.TradeInfo[wName] then
				TradeWindow.TradeInfo[wName]._userCancelled = true
			end
		end
	end
	BroadcastEvent(SystemData.Events.TRADE_SEND_CLOSE_WINDOW)
end

function TradeWindow.OnCloseButtonClicked()
	local this = ResolveRootTradeWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	BlurTradeGoldInputs(this)
	if this and TradeWindow.TradeInfo[this] then
		TradeWindow.TradeInfo[this]._userCancelled = true
	end
	TradeWindow.OnCloseDialog()
	if this and DoesWindowNameExist(this) then
		DestroyWindow(this)
	end
end

function TradeWindow.OnCloseButtonTooltip()
	local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	SetButtonHoverState(btnName, true)
	if Tooltips and btnName then
		local tip = LText(
			"トレードをキャンセルして閉じる\n(投入したアイテムは自分のカバンへ戻ります)",
			"Cancel and close trade\n(Offered items return to your backpack)"
		)
		Tooltips.CreateTextOnlyTooltip(btnName, W(tip))
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function TradeWindow.OnCloseButtonMouseOverEnd()
	local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	SetButtonHoverState(btnName, false)
	TradeWindow.ItemMouseOverEnd()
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

	local initMyGoldStr    = NormalizeDigits(raw.myTradeGold)
	local initMyPlatStr    = NormalizeDigits(raw.myTradePlat)
	local initGoldBalStr   = NormalizeDigits(raw.myGoldBalance)
	local initPlatBalStr   = NormalizeDigits(raw.myPlatBalance)
	local initTheirGoldStr = NormalizeDigits(raw.theirTradeGold)
	local initTheirPlatStr = NormalizeDigits(raw.theirTradePlat)

	TradeWindow.TradeInfo[this] = {
		containerId       = raw.containerId,
		containerId2      = raw.containerId2,
		playerName        = raw.playerName or L"",
		tradeName         = raw.tradeName or "",
		tradeNameW        = partnerNameW,
		containerIdAccept = (raw.containerIdAccept == true),
		containerId2Accept= (raw.containerId2Accept == true),
		myTradeGold       = tonumber(initMyGoldStr) or 0,
		myTradePlat       = tonumber(initMyPlatStr) or 0,
		myTradeGoldStr    = initMyGoldStr,
		myTradePlatStr    = initMyPlatStr,
		myGoldBalance     = tonumber(initGoldBalStr) or 0,
		myPlatBalance     = tonumber(initPlatBalStr) or 0,
		myGoldBalanceStr  = initGoldBalStr,
		myPlatBalanceStr  = initPlatBalStr,
		theirTradeGold    = tonumber(initTheirGoldStr) or 0,
		theirTradePlat    = tonumber(initTheirPlatStr) or 0,
		theirTradeGoldStr = initTheirGoldStr,
		theirTradePlatStr = initTheirPlatStr,
		safetyCooldown    = 0,
		lastAlertKind     = nil,
		_committingGold   = false,
		_initialSyncDone  = false,
		_startLogPrinted  = false,
		_startLogWaitSec  = 0.60,
		_startGoldBalStr  = nil,
		_startPlatBalStr  = nil,
		_startBagGold     = GetBackpackGoldNow(),
		_userCancelled    = false,
		_bothAccepted     = false,
		_finalMyGoldStr   = initMyGoldStr,
		_finalMyPlatStr   = initMyPlatStr,
		_finalTheirGoldStr= initTheirGoldStr,
		_finalTheirPlatStr= initTheirPlatStr,
		_endLogPrinted    = false,
		_startChatCount   = (function()
			if not TextLogGetNumEntries then return 0 end
			local okN, cnt = pcall(TextLogGetNumEntries, "Chat")
			return (okN and tonumber(cnt)) or 0
		end)(),
		_serverCompleted  = false,
		_serverCancelled  = false,
		_serverBalanceNotice = false,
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
	if SystemData and SystemData.Events and SystemData.Events.TEXT_ARRIVED then
		WindowRegisterEventHandler(this, SystemData.Events.TEXT_ARRIVED, "TradeWindow.OnTextArrived")
	end

	if TradeWindow.TradeInfo[this].containerId then
		RegisterWindowData(WindowData.ContainerWindow.Type, TradeWindow.TradeInfo[this].containerId)
	end
	if TradeWindow.TradeInfo[this].containerId2 then
		RegisterWindowData(WindowData.ContainerWindow.Type, TradeWindow.TradeInfo[this].containerId2)
	end
	WindowRegisterEventHandler(this, WindowData.ContainerWindow.Event, "TradeWindow.MiniModelUpdate")
	WindowRegisterEventHandler(this, WindowData.ObjectInfo.Event, "TradeWindow.HandleUpdateObjectEvent")

	local playerButtonName = this .. "PlayerAcceptCheck"
	local tradeButtonName  = this .. "TradeAcceptCheck"
	if DoesWindowNameExist(playerButtonName) then
		ButtonSetStayDownFlag(playerButtonName, true)
	end
	if DoesWindowNameExist(tradeButtonName) then
		ButtonSetStayDownFlag(tradeButtonName, true)
	end

	-- Initialize Currency Fields
	TradeWindow.TradeInfo[this]._committingGold = true
	TextEditBoxSetText(this .. "PlayerAcceptGoldAmountGold", W(initMyGoldStr))
	TextEditBoxSetText(this .. "PlayerAcceptGoldAmountPlat", W(initMyPlatStr))
	TradeWindow.TradeInfo[this]._committingGold = false
	LabelSetText(this .. "PlayerAcceptGoldAmountGoldWtihCommas", W(FormatDigitsWithCommas(initMyGoldStr) .. " gp"))
	LabelSetText(this .. "PlayerAcceptGoldAmountPlatWtihCommas", W(FormatDigitsWithCommas(initMyPlatStr) .. " Plat"))

	LabelSetText(this .. "PlayerWaitingGoldAmountGold", W(FormatDigitsWithCommas(initTheirGoldStr) .. " gp"))
	LabelSetText(this .. "PlayerWaitingGoldAmountPlat", W(FormatDigitsWithCommas(initTheirPlatStr) .. " Plat"))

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
			WindowSetDimensions(imgWin, 30, 22)
			DynamicImageSetTexture(imgWin, textureGold, goldx, goldy)
			DynamicImageSetTextureScale(imgWin, 0.75)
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
			WindowSetDimensions(imgWin, 30, 22)
			DynamicImageSetTexture(imgWin, texturePlat, platx, platy)
			DynamicImageSetTextureScale(imgWin, 0.75)
		end
	end

	TradeWindow.ApplyTheme(this)
	TradeWindow.RefreshLocalizedTexts(this)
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
	TryEmitTradeStartLog(this, false)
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
		local txt = string.format(LText("▼ 自分の提示 [%d 件]", "▼ Your Offer [%d items]"), myCount)
		LabelSetText(this .. "ItemDescMyOffer", W(FitText(txt, "UO_Chat_UMEGOTHIC_13pt", 320)))
	end
	if DoesWindowNameExist(this .. "ItemDescTradeOffer") then
		local txt = string.format(LText("▼ 相手の提示 [%d 件]", "▼ Partner's Offer [%d items]"), theirCount)
		LabelSetText(this .. "ItemDescTradeOffer", W(FitText(txt, "UO_Chat_UMEGOTHIC_13pt", 320)))
	end
end

function TradeWindow.UpdateBalanceForWindow(this)
	if not this or not DoesWindowNameExist(this) then return end
	local raw = WindowData and WindowData.TradeInfo or {}
	local info = TradeWindow.TradeInfo[this]
	local gBalStr = NormalizeDigits((raw.myGoldBalance ~= nil) and raw.myGoldBalance or (info and info.myGoldBalanceStr) or "0")
	local pBalStr = NormalizeDigits((raw.myPlatBalance ~= nil) and raw.myPlatBalance or (info and info.myPlatBalanceStr) or "0")
	if info then
		info.myGoldBalanceStr = gBalStr
		info.myPlatBalanceStr = pBalStr
		info.myGoldBalance    = tonumber(gBalStr) or 0
		info.myPlatBalance    = tonumber(pBalStr) or 0
	end
	if DoesWindowNameExist(this .. "BalanceDescBalanceGold") then
		LabelSetText(this .. "BalanceDescBalanceGold", W(FormatDigitsWithCommas(gBalStr) .. " gp"))
	end
	if DoesWindowNameExist(this .. "BalanceDescBalancePlat") then
		LabelSetText(this .. "BalanceDescBalancePlat", W(FormatDigitsWithCommas(pBalStr) .. " Plat"))
	end
	TryEmitTradeStartLog(this, false)
end

function TradeWindow.UpdateBalance()
	local this = ResolveRootTradeWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	TradeWindow.UpdateBalanceForWindow(this)
end

function TradeWindow.ModifyTheirGoldForWindow(this, isInit)
	if not this or not DoesWindowNameExist(this) then return end
	local raw = WindowData and WindowData.TradeInfo or {}
	local info = TradeWindow.TradeInfo[this]
	local theirGStr = NormalizeDigits(raw.theirTradeGold)
	local theirPStr = NormalizeDigits(raw.theirTradePlat)

	if info then
		local changed = (info.theirTradeGoldStr ~= theirGStr) or (info.theirTradePlatStr ~= theirPStr)
		info.theirTradeGoldStr = theirGStr
		info.theirTradePlatStr = theirPStr
		info.theirTradeGold    = tonumber(theirGStr) or 0
		info.theirTradePlat    = tonumber(theirPStr) or 0
		if changed and not isInit then
			TradeWindow.TriggerPartnerModifiedAlert(this, "gold")
		end
	end

	if DoesWindowNameExist(this .. "PlayerWaitingGoldAmountGold") then
		LabelSetText(this .. "PlayerWaitingGoldAmountGold", W(FormatDigitsWithCommas(theirGStr) .. " gp"))
	end
	if DoesWindowNameExist(this .. "PlayerWaitingGoldAmountPlat") then
		LabelSetText(this .. "PlayerWaitingGoldAmountPlat", W(FormatDigitsWithCommas(theirPStr) .. " Plat"))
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

		-- Clean up button style table entries belonging to this window
		for bName, _ in pairs(TradeWindow._BtnStyles) do
			if string.find(bName, this, 1, true) == 1 then
				TradeWindow._BtnStyles[bName] = nil
			end
		end

		TradeWindow.OpenContainers[this] = nil
		TradeWindow.TradeInfo[this] = nil
		TradeWindow.NumCreatedSlots[this] = nil
		if Artemis and Artemis.UI and Artemis.UI.CleanupWindowRecords then
			pcall(Artemis.UI.CleanupWindowRecords, this)
		end
	end
end

function TradeWindow.Shutdown()
	if Interface and Interface.IsShuttingDown then return end
	local this = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	BlurTradeGoldInputs(this)
	EmitTradeEndLog(this)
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
		TradeWindow.RegisteredItems[containerId] = nil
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
	local pal = GetSemanticPalette()
	for i = low, high do
		local slotName = parent .. "Item" .. i
		if not DoesWindowNameExist(slotName) then
			CreateWindowFromTemplate(slotName, "TradeItemTemplate", parent)
		end
		WindowSetId(slotName, i)
		if DoesWindowNameExist(slotName .. "Icon") then
			WindowSetId(slotName .. "Icon", i)
		end

		TradeWindow.StyleItemRow(slotName, isMySide, pal)

		WindowClearAnchors(slotName)
		if i == 1 then
			WindowAddAnchor(slotName, "topleft", parent, "topleft", 0, 2)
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
			TradeWindow.TriggerPartnerModifiedAlert(this, "items")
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
			if Artemis and Artemis.RareDropAlert and Artemis.RareDropAlert.MarkIgnoredSource then
				pcall(Artemis.RareDropAlert.MarkIgnoredSource, item.objectId)
			end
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
	local P = GetSemanticPalette()
	local defR, defG, defB = P.sec.r or 156, P.sec.g or 172, P.sec.b or 194
	if not objectId or objectId == 0 then
		return "", defR, defG, defB
	end

	-- 1. Bank Check (TID 1041361 or objectType 5360)
	local checkTidW = GetStringFromTid and GetStringFromTid(1041361) or L"a bank check"
	if (item and item.objectType == 5360) or (item and item.name and checkTidW and wstring.lower(item.name) == wstring.lower(checkTidW)) then
		if ItemProperties and ItemProperties.GetObjectProperties then
			local prop = ItemProperties.GetObjectProperties(objectId, 4, "Trade window - bank check")
			if prop and prop ~= L"" then
				local valS = S(prop)
				return LText("小切手額面: ", "Check Value: ") .. valS, P.goldTxt[1], P.goldTxt[2], P.goldTxt[3]
			end
		end
	end

	-- 2. Scan OPL lines for Insured / Blessed / Cursed / Charges / Weight / Sub-items
	if ItemProperties and ItemProperties.GetObjectPropertiesArray then
		local props = ItemProperties.GetObjectPropertiesArray(objectId, "Trade window item summary")
		if props and props[1] then
			local tags = {}
			local r, g, b = defR, defG, defB
			for idx = 2, #props do
				local lineW = props[idx]
				if lineW and lineW ~= L"" then
					local lineS = S(lineW)
					local lowerS = string.lower(lineS)
					if string.find(lineS, "保険") or string.find(lowerS, "insured") then
						table.insert(tags, LText("★保険済", "★Insured"))
						r, g, b = P.platTxt[1], P.platTxt[2], P.platTxt[3]
					elseif string.find(lineS, "ブレス") or string.find(lineS, "祝福") or string.find(lowerS, "blessed") then
						table.insert(tags, LText("★ブレス", "★Blessed"))
						if P.isLight then r, g, b = 22, 114, 58 else r, g, b = 130, 240, 180 end
					elseif string.find(lineS, "呪") or string.find(lowerS, "cursed") or string.find(lowerS, "antique") then
						table.insert(tags, "[!] " .. lineS)
						if P.isLight then r, g, b = 168, 32, 36 else r, g, b = 255, 130, 130 end
					elseif #tags < 2 then
						table.insert(tags, lineS)
					end
				end
			end
			if #tags > 0 then
				return table.concat(tags, " / "), r, g, b
			end
		end
	end

	local qty = item and tonumber(item.quantity) or 1
	if qty and qty > 1 then
		return LText("数量: ", "Qty: ") .. FormatDigitsWithCommas(qty), P.pri.r, P.pri.g, P.pri.b
	end
	return LText("ダブルクリックで開封 / ホバーで詳細", "Double-click to open / Hover for details"), defR, defG, defB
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

	local P = GetSemanticPalette()

	-- 1. Item Name (13pt, FitTextToWidth 260px)
	local elementName = defaultName .. "Name"
	if DoesWindowNameExist(elementName) then
		local dispNameS = S(item.name)
		LabelSetText(elementName, W(FitText(dispNameS, "UO_Chat_UMEGOTHIC_13pt", 260)))
		ApplyLabelFontAndColor(elementName, "UO_Chat_UMEGOTHIC_13pt", P.pri.r, P.pri.g, P.pri.b)
		WindowSetShowing(elementName, true)
	end

	-- 2. Sub-text Summary (11pt, FitTextToWidth 260px)
	local elementSub = defaultName .. "SubText"
	if DoesWindowNameExist(elementSub) then
		local subS, sr, sg, sb = ExtractItemSubSummary(updateId, item)
		LabelSetText(elementSub, W(FitText(subS, "UO_Chat_UMEGOTHIC_11pt", 260)))
		ApplyLabelFontAndColor(elementSub, "UO_Chat_UMEGOTHIC_11pt", sr, sg, sb)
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
				LabelSetText(elementQty, W(tostring(math.floor(qty))))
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
	BlurTradeGoldInputs(parentWindow)

	SnapshotAcceptState(info)
	BroadcastEvent(SystemData.Events.TRADE_SEND_ACCEPTMSG_WINDOW)
	TradeWindow.UpdateAcceptVisuals(parentWindow)
end

function TradeWindow.CloseWindow()
	local this = ResolveRootTradeWindow(SystemData.ActiveWindow and SystemData.ActiveWindow.name)
	BlurTradeGoldInputs(this)
	EmitTradeEndLog(this)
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

	local P = GetSemanticPalette()
	local playerButtonName  = this .. "PlayerAcceptCheck"
	local tradeButtonName   = this .. "TradeAcceptCheck"
	local playerButtonLabel = this .. "PlayerAcceptButton"
	local tradeLabel        = this .. "TradeAcceptLabel"
	local tradeStatusPill   = this .. "TradeAcceptStatusPill"
	local tradeGoldAmount   = this .. "PlayerAcceptGoldAmountGold"
	local tradePlatAmount   = this .. "PlayerAcceptGoldAmountPlat"

	local cd = tonumber(info.safetyCooldown) or 0

	-- 1. My Accept State (13pt, 144x32 button -> 136px inner label, zero overflow)
	if info.containerIdAccept then
		if DoesWindowNameExist(playerButtonName) then
			ButtonSetPressedFlag(playerButtonName, true)
		end
		local lblTxt = LText("承認を解除", "Cancel Accept")
		local norm = { bg = { 134, 34, 44 }, bdr = { 218, 76, 86 }, txt = { 255, 232, 232 }, a = 0.96 }
		local hov  = { bg = { 166, 44, 56 }, bdr = { 248, 114, 124 }, txt = { 255, 246, 246 }, a = 1.00 }
		SetFlatButtonLabel(playerButtonLabel, W(lblTxt), norm.txt[1], norm.txt[2], norm.txt[3], "UO_Chat_UMEGOTHIC_13pt")
		RegisterAndStyleButton(playerButtonLabel, norm, hov)
	elseif cd > 0 then
		if DoesWindowNameExist(playerButtonName) then
			ButtonSetPressedFlag(playerButtonName, false)
		end
		local lblTxt = string.format(LText("確認ロック (%.1fs)", "Safety Lock (%.1fs)"), cd)
		local norm, hov
		if P.isLight then
			norm = { bg = { 244, 208, 136 }, bdr = { 178, 96, 18 }, txt = { 112, 46, 6 }, a = 0.96 }
			hov  = norm
		else
			norm = { bg = { 85, 48, 16 }, bdr = { 230, 145, 45 }, txt = { 255, 215, 130 }, a = 0.96 }
			hov  = norm
		end
		SetFlatButtonLabel(playerButtonLabel, W(lblTxt), norm.txt[1], norm.txt[2], norm.txt[3], "UO_Chat_UMEGOTHIC_13pt")
		RegisterAndStyleButton(playerButtonLabel, norm, hov)
	else
		if DoesWindowNameExist(playerButtonName) then
			ButtonSetPressedFlag(playerButtonName, false)
		end
		local lblTxt = LText("★ 承認する", "★ Accept")
		local norm, hov
		if P.isLight then
			norm = { bg = { 184, 226, 192 }, bdr = { 44, 126, 66 }, txt = { 16, 68, 30 }, a = 0.96 }
			hov  = { bg = { 158, 214, 170 }, bdr = { 28, 108, 52 }, txt = { 10, 52, 20 }, a = 1.00 }
		else
			norm = { bg = { 22, 88, 56 }, bdr = { 65, 205, 125 }, txt = { 220, 255, 235 }, a = 0.96 }
			hov  = { bg = { 30, 114, 72 }, bdr = { 98, 235, 156 }, txt = { 240, 255, 246 }, a = 1.00 }
		end
		SetFlatButtonLabel(playerButtonLabel, W(lblTxt), norm.txt[1], norm.txt[2], norm.txt[3], "UO_Chat_UMEGOTHIC_13pt")
		RegisterAndStyleButton(playerButtonLabel, norm, hov)
	end

	-- 2. Partner Accept State ([OK] instead of glyph-unsafe checkmark)
	if info.containerId2Accept then
		if DoesWindowNameExist(tradeButtonName) then
			ButtonSetPressedFlag(tradeButtonName, true)
		end
		if DoesWindowNameExist(tradeStatusPill) then
			if P.isLight then
				WindowSetTintColor(tradeStatusPill, 184, 226, 192)
			else
				WindowSetTintColor(tradeStatusPill, 20, 82, 52)
			end
			WindowSetAlpha(tradeStatusPill, 0.96)
		end
		if DoesWindowNameExist(tradeLabel) then
			LabelSetText(tradeLabel, W(LText("[OK] 承認済", "[OK] Accepted")))
			if P.isLight then
				ApplyLabelFontAndColor(tradeLabel, "UO_Chat_UMEGOTHIC_13pt", 16, 74, 34)
			else
				ApplyLabelFontAndColor(tradeLabel, "UO_Chat_UMEGOTHIC_13pt", 130, 250, 175)
			end
		end
	else
		if DoesWindowNameExist(tradeButtonName) then
			ButtonSetPressedFlag(tradeButtonName, false)
		end
		if DoesWindowNameExist(tradeStatusPill) then
			local wBg = P.isLight and (P.T.ChromeBG or P.btnN) or P.btnN
			WindowSetTintColor(tradeStatusPill, wBg.r or 28, wBg.g or 38, wBg.b or 56)
			WindowSetAlpha(tradeStatusPill, 0.94)
		end
		if DoesWindowNameExist(tradeLabel) then
			LabelSetText(tradeLabel, W(LText("承認待ち", "Waiting")))
			ApplyLabelFontAndColor(tradeLabel, "UO_Chat_UMEGOTHIC_13pt", P.sec.r, P.sec.g, P.sec.b)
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
		SnapshotAcceptState(info)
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
-- Tooltips & Hover Feedback
----------------------------------------------------------------
function TradeWindow.DangerMouseOver()
	local win = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if Tooltips and win then
		local tidW = GetStringFromTid and GetStringFromTid(1155369)
		if tidW and tidW ~= L"" then
			Tooltips.CreateTextOnlyTooltip(win, tidW)
		else
			Tooltips.CreateTextOnlyTooltip(win, W(LText(
				"双方の提示アイテム・金額を確認した上でトレードを承認します",
				"Verify both offers carefully before accepting the trade"
			)))
		end
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function TradeWindow.OnAcceptButtonMouseOver()
	local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	SetButtonHoverState(btnName, true)
	TradeWindow.DangerMouseOver()
end

function TradeWindow.OnAcceptButtonMouseOverEnd()
	local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	SetButtonHoverState(btnName, false)
	TradeWindow.ItemMouseOverEnd()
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
-- Gold & Platinum Input + Quick Stepper Buttons (Exact String Math)
----------------------------------------------------------------
function TradeWindow.CommitGoldPlatOffer(this, forceBroadcast)
	if not this or not DoesWindowNameExist(this) then
		return
	end
	local info = TradeWindow.TradeInfo[this]
	if info and info._committingGold then
		return
	end
	local goldBox = this .. "PlayerAcceptGoldAmountGold"
	local platBox = this .. "PlayerAcceptGoldAmountPlat"
	if not DoesWindowNameExist(goldBox) or not DoesWindowNameExist(platBox) then
		return
	end

	local goldStr = NormalizeDigits(TextEditBoxGetText(goldBox))
	local platStr = NormalizeDigits(TextEditBoxGetText(platBox))

	local raw = WindowData and WindowData.TradeInfo or {}
	local goldBalStr = NormalizeDigits((raw.myGoldBalance ~= nil) and raw.myGoldBalance or (info and info.myGoldBalanceStr) or "0")
	local platBalStr = NormalizeDigits((raw.myPlatBalance ~= nil) and raw.myPlatBalance or (info and info.myPlatBalanceStr) or "0")

	local clamped = false
	if CompareDigits(goldStr, PLATINUM_STR) >= 0 then
		goldStr = MAX_GOLD_STR
		clamped = true
	end
	if CompareDigits(platStr, PLATINUM_STR) >= 0 then
		platStr = MAX_GOLD_STR
		clamped = true
	end
	if CompareDigits(platStr, platBalStr) > 0 then
		platStr = platBalStr
		clamped = true
	end
	if CompareDigits(goldStr, goldBalStr) > 0 and CompareDigits(platStr, platBalStr) >= 0 then
		goldStr = goldBalStr
		clamped = true
	end

	if clamped then
		if info then info._committingGold = true end
		TextEditBoxSetText(goldBox, W(goldStr))
		TextEditBoxSetText(platBox, W(platStr))
		if info then info._committingGold = false end
	end

	local goldLabel = this .. "PlayerAcceptGoldAmountGoldWtihCommas"
	local platLabel = this .. "PlayerAcceptGoldAmountPlatWtihCommas"
	if DoesWindowNameExist(goldLabel) then
		LabelSetText(goldLabel, W(FormatDigitsWithCommas(goldStr) .. " gp"))
	end
	if DoesWindowNameExist(platLabel) then
		LabelSetText(platLabel, W(FormatDigitsWithCommas(platStr) .. " Plat"))
	end

	local prevGoldStr = (info and info.myTradeGoldStr) or NormalizeDigits(raw.myTradeGold)
	local prevPlatStr = (info and info.myTradePlatStr) or NormalizeDigits(raw.myTradePlat)
	if forceBroadcast or goldStr ~= prevGoldStr or platStr ~= prevPlatStr then
		local goldNum = tonumber(goldStr) or 0
		local platNum = tonumber(platStr) or 0
		if info then
			info.myTradeGoldStr = goldStr
			info.myTradePlatStr = platStr
			info.myTradeGold    = goldNum
			info.myTradePlat    = platNum
		end
		if WindowData and WindowData.TradeInfo then
			WindowData.TradeInfo.myTradeGold = goldNum
			WindowData.TradeInfo.myTradePlat = platNum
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
	BlurTradeGoldInputs(this)

	local deltaStr = NormalizeDigits(WindowGetId(btnName))
	local goldBox  = this .. "PlayerAcceptGoldAmountGold"
	local platBox  = this .. "PlayerAcceptGoldAmountPlat"
	if not DoesWindowNameExist(goldBox) or not DoesWindowNameExist(platBox) then
		return
	end

	info._committingGold = true
	if deltaStr == "0" then
		TextEditBoxSetText(goldBox, L"0")
		TextEditBoxSetText(platBox, L"0")
	else
		local curGoldStr = NormalizeDigits(TextEditBoxGetText(goldBox))
		local curPlatStr = NormalizeDigits(TextEditBoxGetText(platBox))
		local newGoldStr = AddDigits(curGoldStr, deltaStr)
		while CompareDigits(newGoldStr, PLATINUM_STR) >= 0 do
			newGoldStr = SubDigits(newGoldStr, PLATINUM_STR)
			curPlatStr = AddDigits(curPlatStr, "1")
		end
		TextEditBoxSetText(goldBox, W(newGoldStr))
		TextEditBoxSetText(platBox, W(curPlatStr))
	end
	info._committingGold = false

	TradeWindow.CommitGoldPlatOffer(this, true)
end

function TradeWindow.OnQuickGoldTooltip()
	local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btnName then return end
	SetButtonHoverState(btnName, true)
	if not Tooltips then return end
	local deltaStr = NormalizeDigits(WindowGetId(btnName))
	local msg
	if deltaStr == "0" then
		msg = LText(
			"提示金額 (Gold / Platinum) を 0 にリセットします",
			"Reset offered Gold & Platinum to 0"
		)
	else
		msg = string.format(
			LText(
				"提示金額に +%s gp を加算します\n(10億 gp を超えた分は自動的に Platinum へ繰り上がります)",
				"Add +%s gp to your offer\n(Amounts over 1,000,000,000 gp carry over to Platinum)"
			),
			FormatDigitsWithCommas(deltaStr)
		)
	end
	Tooltips.CreateTextOnlyTooltip(btnName, W(msg))
	Tooltips.Finalize()
	Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
end

function TradeWindow.OnQuickGoldMouseOverEnd()
	local btnName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	SetButtonHoverState(btnName, false)
	TradeWindow.ItemMouseOverEnd()
end

----------------------------------------------------------------
-- Lightweight Per-Frame Handler (Zero cost when idle!)
----------------------------------------------------------------
function TradeWindow.OnUpdate(timePassed)
	local this = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	local info = this and TradeWindow.TradeInfo[this]
	if not info then
		return
	end

	local dt = tonumber(timePassed) or 0.05
	local hasCooldown = (info.safetyCooldown and info.safetyCooldown > 0)
	local waitingStartLog = (not info._startLogPrinted)
	if not hasCooldown and not waitingStartLog then
		return
	end

	if waitingStartLog then
		info._startLogWaitSec = (tonumber(info._startLogWaitSec) or 0) - dt
		if info._startLogWaitSec <= 0 then
			TryEmitTradeStartLog(this, true)
		end
	end

	if hasCooldown then
		info.safetyCooldown = math.max(0, info.safetyCooldown - dt)
		TradeWindow.RefreshSafetyBanner(this)
		TradeWindow.UpdateAcceptVisuals(this)
	end
end
