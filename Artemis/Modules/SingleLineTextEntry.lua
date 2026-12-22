----------------------------------------------------------------
-- Artemis Server-Driven Single-Line Text Entry Dialog
-- File: Modules/SingleLineTextEntry.lua
--
-- Priority override for Source/Generic/SingleLineTextEntry.lua (GumpID 686)
-- used for Runebook/Runic Atlas renaming, Rune marking, Pet/Vendor
-- renaming, House signs, Engraving tools, etc.
--
-- Key Improvements over Default UI:
-- 1. Compact 460x178 flat dark slate UI (Core/Primitives.xml).
-- 2. Fixes Default UI's Shutdown nil-crash (theText:len() on nil)
--    and OnCancel string/wstring type mismatch.
-- 3. Non-destructive ASCII check (does not wipe typed text on error).
-- 4. Live character counter ("0 / 200 文字") & button tooltips.
-- 5. Keeps Runebook / Runic Atlas open while typing and refreshes
--    immediately on submit/cancel.
-- 6. BUG-329: Register-style right-aligned comma price entry +
--    arbitrary-precision JP/EN unit confirmation & safe comma-strip
--    on submit for Player Vendor price prompts.
----------------------------------------------------------------

SingleLineTextEntry = {}
SingleLineTextEntry_GumpData = {}
SingleLineTextEntry.Instances = {}
SingleLineTextEntry.ActiveWindowName = nil
SingleLineTextEntry.DEFAULT_MAX_CHARS = 200
SingleLineTextEntry.DEBUG_VENDOR_SUBMIT = false

local DIALOG_WIDTH = 504
local SUB1_WIDTH   = 472
local SUB2_WIDTH   = 368

local function W(str)
	if Artemis and Artemis.W then
		return Artemis.W(str)
	end
	if CustomMod and CustomMod.W then
		return CustomMod.W(str)
	end
	return StringToWString(tostring(str or ""))
end

local function S(wstr)
	if not wstr then
		return ""
	end
	if type(wstr) == "string" then
		return wstr
	end
	if Artemis and Artemis.S then
		return Artemis.S(wstr)
	end
	if WStringToString then
		return WStringToString(wstr) or ""
	end
	return ""
end

local function IsEn()
	return (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
end

----------------------------------------------------------------
-- BUG-329: Player Vendor Register-Style Price Entry Helpers
-- All numeric formatting uses arbitrary-precision string ops to
-- avoid UOSA Lua's 24-bit float mantissa rounding above 16.77M.
----------------------------------------------------------------

local VENDOR_PRICE_TIDS = {
	[1043303] = true,
	[1043302] = true,
	[1062334] = true,
	[1062335] = true,
	[1062336] = true,
	[503210]  = true,
}

local FULLWIDTH_PRICE_MAP = {
	{ "０", "0" }, { "１", "1" }, { "２", "2" }, { "３", "3" }, { "４", "4" },
	{ "５", "5" }, { "６", "6" }, { "７", "7" }, { "８", "8" }, { "９", "9" },
	{ "，", "," }, { "　", " " },
}

local function IsVendorPricePrompt(entryData, promptW)
	local tid = entryData and tonumber(entryData.MessageTid) or 0
	if tid > 0 and VENDOR_PRICE_TIDS[tid] then
		return true
	end
	local p = S(promptW)
	if p == "" then
		return false
	end
	local hasJpPrice = (string.find(p, "価格", 1, true) ~= nil)
		or (string.find(p, "値段", 1, true) ~= nil)
		or (string.find(p, "金額", 1, true) ~= nil)
	if hasJpPrice then
		if (string.find(p, "入力", 1, true) ~= nil)
			or (string.find(p, "説明", 1, true) ~= nil)
			or (string.find(p, "設定", 1, true) ~= nil)
			or (string.find(p, "ゴールド", 1, true) ~= nil)
			or (string.find(p, "いくら", 1, true) ~= nil)
			or (string.find(p, "アイテム", 1, true) ~= nil)
			or (string.find(p, "商品", 1, true) ~= nil) then
			return true
		end
	end
	local low = string.lower(p)
	if (string.find(low, "type in a price", 1, true) ~= nil)
		or (string.find(low, "enter a price", 1, true) ~= nil)
		or (string.find(low, "price and description", 1, true) ~= nil)
		or (string.find(low, "new price", 1, true) ~= nil) then
		return true
	end
	if string.find(low, "price", 1, true) ~= nil then
		if (string.find(low, "description", 1, true) ~= nil)
			or (string.find(low, "item", 1, true) ~= nil) then
			return true
		end
	end
	return false
end

local function NormalizeFullWidthPriceChars(utf8Str)
	if type(utf8Str) ~= "string" or utf8Str == "" then
		return ""
	end
	local s = utf8Str
	for i = 1, #FULLWIDTH_PRICE_MAP do
		local pair = FULLWIDTH_PRICE_MAP[i]
		if string.find(s, pair[1], 1, true) then
			s = string.gsub(s, pair[1], pair[2])
		end
	end
	return s
end

local function StripLeadingZeros(digitsStr)
	if type(digitsStr) ~= "string" or digitsStr == "" then
		return "0"
	end
	local stripped = string.gsub(digitsStr, "^0+", "")
	if stripped == "" then
		return "0"
	end
	return stripped
end

local function ParseVendorPriceInput(utf8Str)
	local norm = NormalizeFullWidthPriceChars(utf8Str or "")
	if string.match(norm, "^%s*$") then
		return {
			mode = "empty",
			digits = "",
			descTail = "",
		}
	end
	local pureToken = string.match(norm, "^%s*([%d,]+)$")
	if pureToken
		and not string.find(pureToken, "^,")
		and not string.find(pureToken, ",$")
		and not string.find(pureToken, ",,", 1, true) then
		local rawDigits = string.gsub(pureToken, ",", "")
		if rawDigits ~= "" then
			return {
				mode = "digits",
				digits = StripLeadingZeros(rawDigits),
				descTail = "",
			}
		end
	end
	local leadToken, tail = string.match(norm, "^%s*([%d,]+)(%s+.*)$")
	if leadToken then
		local rawDigits = string.gsub(leadToken, ",", "")
		if rawDigits ~= "" then
			return {
				mode = "price_desc",
				digits = StripLeadingZeros(rawDigits),
				descTail = tail or "",
			}
		end
	end
	return {
		mode = "text",
		digits = "",
		descTail = norm,
	}
end

local function FormatDigitsWithCommas(digitsStr)
	local s = StripLeadingZeros(digitsStr)
	local rev = string.reverse(s)
	local withCommas = string.gsub(rev, "(%d%d%d)", "%1,")
	withCommas = string.gsub(withCommas, ",$", "")
	return string.reverse(withCommas)
end

local function FormatShortUnit(digitsStr)
	local s = StripLeadingZeros(digitsStr)
	local len = string.len(s)
	local divDigits = 0
	local suffix = ""
	if len >= 13 then
		divDigits = 12
		suffix = "T"
	elseif len >= 10 then
		divDigits = 9
		suffix = "B"
	elseif len >= 7 then
		divDigits = 6
		suffix = "M"
	elseif len >= 4 then
		divDigits = 3
		suffix = "k"
	else
		return ""
	end
	local intPart = string.sub(s, 1, len - divDigits)
	local fracRaw = string.sub(s, len - divDigits + 1, len - divDigits + 2)
	local frac = string.gsub(fracRaw, "0+$", "")
	if frac ~= "" then
		return intPart .. "." .. frac .. suffix
	end
	return intPart .. suffix
end

local function FormatReadablePriceUnit(digitsStr, isEn)
	local s = StripLeadingZeros(digitsStr)
	local shortU = FormatShortUnit(s)
	local shortTag = (shortU ~= "") and (" (" .. shortU .. ")") or ""
	if isEn then
		return FormatDigitsWithCommas(s) .. " gp" .. shortTag
	end
	local len = string.len(s)
	if len <= 4 then
		return FormatDigitsWithCommas(s) .. " gp" .. shortTag
	end
	local parts = {}
	local nParts = 0
	if len > 12 then
		local cho = StripLeadingZeros(string.sub(s, 1, len - 12))
		if cho ~= "0" then
			nParts = nParts + 1
			parts[nParts] = FormatDigitsWithCommas(cho) .. "兆" -- loc-skip:jp-only
		end
	end
	if len > 8 then
		local okuStart = math.max(1, len - 11)
		local oku = StripLeadingZeros(string.sub(s, okuStart, len - 8))
		if oku ~= "0" then
			nParts = nParts + 1
			parts[nParts] = FormatDigitsWithCommas(oku) .. "億" -- loc-skip:jp-only
		end
	end
	local manStart = math.max(1, len - 7)
	local man = StripLeadingZeros(string.sub(s, manStart, len - 4))
	if man ~= "0" then
		nParts = nParts + 1
		parts[nParts] = FormatDigitsWithCommas(man) .. "万" -- loc-skip:jp-only
	end
	local ones = StripLeadingZeros(string.sub(s, len - 3, len))
	if ones ~= "0" or nParts == 0 then
		nParts = nParts + 1
		parts[nParts] = FormatDigitsWithCommas(ones)
	end
	return table.concat(parts) .. " gp" .. shortTag
end

local function IsPriceWsCodepoint(cp)
	return cp == 0x20 or cp == 0x09 or cp == 0x3000
end

local function IsPriceDigitCodepoint(cp)
	return (cp >= 0x30 and cp <= 0x39) or (cp >= 0xFF10 and cp <= 0xFF19)
end

-- BUG-330: Pass-through untouched for plain ASCII inputs (e.g. "1000 test"),
-- strip only thousands-separator commas strictly between digits (protecting
-- "1000, test"), normalize full-width digits/spaces, and use 3-arg wstring.sub.
local function SanitizeVendorPriceSubmitWString(wstr)
	if type(wstr) ~= "wstring" then
		return wstr, false
	end
	local len = wstring.len(wstr) or 0
	if len == 0 then
		return wstr, false
	end

	local needsRewrite = false
	local i = 1
	while i <= len and IsPriceWsCodepoint(wstring.byte(wstr, i)) do
		needsRewrite = true
		i = i + 1
	end
	if i > len then
		return wstr, false
	end

	local digitChars = {}
	local nDigits = 0
	while i <= len do
		local cp = wstring.byte(wstr, i)
		if cp >= 0x30 and cp <= 0x39 then
			nDigits = nDigits + 1
			digitChars[nDigits] = string.char(cp)
			i = i + 1
		elseif cp >= 0xFF10 and cp <= 0xFF19 then
			needsRewrite = true
			nDigits = nDigits + 1
			digitChars[nDigits] = string.char(cp - 0xFF10 + 0x30)
			i = i + 1
		elseif (cp == 0x2C or cp == 0xFF0C) and nDigits > 0 and (i + 1 <= len) and IsPriceDigitCodepoint(wstring.byte(wstr, i + 1)) then
			needsRewrite = true
			i = i + 1
		else
			break
		end
	end

	if nDigits == 0 then
		return wstr, false
	end
	if nDigits >= 2 and digitChars[1] == "0" then
		needsRewrite = true
	end

	-- Price followed by a trailing comma + whitespace (e.g. "1000, test"): keep the delimiter comma intact
	if i <= len then
		local nextCp = wstring.byte(wstr, i)
		if nextCp == 0x2C and (i + 1 <= len) and IsPriceWsCodepoint(wstring.byte(wstr, i + 1)) then
			if not needsRewrite then
				return wstr, false
			end
			local cleanDigits = StripLeadingZeros(table.concat(digitChars))
			return StringToWString(cleanDigits) .. wstring.sub(wstr, i, len), true
		end
		if not IsPriceWsCodepoint(nextCp) then
			return wstr, false
		end
	end

	-- Pure digits only (end of string)
	if i > len then
		if not needsRewrite then
			return wstr, false
		end
		local cleanDigits = StripLeadingZeros(table.concat(digitChars))
		return StringToWString(cleanDigits), true
	end

	-- Inspect separator between price and description
	local descStart = i
	while descStart <= len and IsPriceWsCodepoint(wstring.byte(wstr, descStart)) do
		local sepCp = wstring.byte(wstr, descStart)
		if sepCp == 0x3000 or sepCp == 0x09 then
			needsRewrite = true
		end
		descStart = descStart + 1
	end

	-- Trailing whitespace only after pure digits -> trim cleanly
	if descStart > len then
		local cleanDigits = StripLeadingZeros(table.concat(digitChars))
		return StringToWString(cleanDigits), true
	end

	-- Plain ASCII "1000 test" / "15000000 Sword" -> return original wstring untouched
	if not needsRewrite then
		return wstr, false
	end

	local cleanDigits = StripLeadingZeros(table.concat(digitChars))
	local prefixW = StringToWString(cleanDigits)
	return prefixW .. L" " .. wstring.sub(wstr, descStart, len), true
end

local function SummarizeWStringCodepoints(wstr)
	if type(wstr) ~= "wstring" then
		return "none"
	end
	local len = wstring.len(wstr) or 0
	if len == 0 then
		return "empty"
	end
	local out = {}
	local n = 0
	local headMax = math.min(len, 6)
	for k = 1, headMax do
		n = n + 1
		out[n] = string.format("U+%04X", wstring.byte(wstr, k) or 0)
	end
	if len > 10 then
		n = n + 1
		out[n] = "..."
		for k = len - 3, len do
			n = n + 1
			out[n] = string.format("U+%04X", wstring.byte(wstr, k) or 0)
		end
	elseif len > headMax then
		for k = headMax + 1, len do
			n = n + 1
			out[n] = string.format("U+%04X", wstring.byte(wstr, k) or 0)
		end
	end
	return table.concat(out, ",")
end

local function WriteVendorPriceSubmitDebug(entryData, promptUtf8, rawW, sentW, rewritten)
	local ok = pcall(function()
		local rawStr = string.gsub(S(rawW), "[\r\n]+", " ")
		local sentStr = string.gsub(S(sentW), "[\r\n]+", " ")
		local pStr = string.gsub(tostring(promptUtf8 or ""), "[\r\n]+", " ")
		if string.len(pStr) > 60 then
			pStr = string.sub(pStr, 1, 60)
		end
		local rec = {
			tid         = entryData and tonumber(entryData.MessageTid) or 0,
			isUnicode   = entryData and tonumber(entryData.IsUnicode) or 0,
			textEntryId = entryData and tonumber(entryData.TextEntryId) or 0,
			prompt      = pStr,
			rawLen      = (type(rawW) == "wstring" and wstring.len(rawW)) or 0,
			raw         = rawStr,
			rawCps      = SummarizeWStringCodepoints(rawW),
			sentLen     = (type(sentW) == "wstring" and wstring.len(sentW)) or 0,
			sent        = sentStr,
			rewritten   = (rewritten == true),
		}
		SingleLineTextEntry.LastVendorSubmitDebug = rec

		-- BUG-332: File logging is opt-in (SingleLineTextEntry.DEBUG_VENDOR_SUBMIT == true) to avoid disk I/O in normal play
		if SingleLineTextEntry.DEBUG_VENDOR_SUBMIT == true
			and TextLogCreate and TextLogSetIncrementalSaving and TextLogAddEntry and TextLogDestroy then
			local ln = "ArtemisVendorPriceDbg"
			local line = string.format(
				"[VendorPriceSubmit] tid=%d isUnicode=%d textEntryId=%d rewritten=%s rawLen=%d raw=[%s] rawCps=[%s] sentLen=%d sent=[%s] prompt=[%s]",
				rec.tid, rec.isUnicode, rec.textEntryId, tostring(rec.rewritten),
				rec.rawLen, rec.raw, rec.rawCps, rec.sentLen, rec.sent, rec.prompt
			)
			pcall(TextLogDestroy, ln)
			pcall(TextLogCreate, ln, 4)
			if TextLogSetShowTimestamp then pcall(TextLogSetShowTimestamp, ln, true) end
			if TextLogSetShowLogName then pcall(TextLogSetShowLogName, ln, false) end
			if TextLogSetShowFilterName then pcall(TextLogSetShowFilterName, ln, false) end
			if TextLogSetEnabled then pcall(TextLogSetEnabled, ln, true) end
			if TextLogClear then pcall(TextLogClear, ln) end
			pcall(TextLogSetIncrementalSaving, ln, true, "logs/artemis_vendor_price_debug.txt")
			pcall(TextLogAddEntry, ln, 1, W(line))
			pcall(TextLogDestroy, ln)
		end
	end)
	return ok
end

local function SetSubtitle2TextFitting(sub2, primaryStr, fallbackStr, col)
	if not sub2 or not DoesWindowNameExist(sub2) then
		return
	end
	LabelSetText(sub2, W(primaryStr or ""))
	if fallbackStr and fallbackStr ~= "" and fallbackStr ~= primaryStr and LabelGetTextDimensions then
		local okD, tw = pcall(LabelGetTextDimensions, sub2)
		if okD and tonumber(tw) and tonumber(tw) > SUB2_WIDTH then
			LabelSetText(sub2, W(fallbackStr))
		end
	end
	if col then
		LabelSetTextColor(sub2, col.r, col.g, col.b)
	end
end

local function EstimateWrappedPromptHeight(promptUtf8)
	if type(promptUtf8) ~= "string" or promptUtf8 == "" then
		return 38
	end
	local totalLines = 0
	local normalized = string.gsub(promptUtf8, "\r\n", "\n")
	normalized = string.gsub(normalized, "\r", "\n")
	local pos = 1
	local slen = string.len(normalized)
	while pos <= slen do
		local nl = string.find(normalized, "\n", pos, true)
		local seg = nl and string.sub(normalized, pos, nl - 1) or string.sub(normalized, pos, slen)
		pos = nl and (nl + 1) or (slen + 1)
		local px = 0
		local i = 1
		local segLen = string.len(seg)
		while i <= segLen do
			local b = string.byte(seg, i)
			if b < 0x80 then
				px = px + 8.0
				i = i + 1
			elseif b >= 0xC0 and b < 0xE0 then
				px = px + 14.5
				i = i + 2
			elseif b >= 0xE0 and b < 0xF0 then
				px = px + 14.5
				i = i + 3
			else
				px = px + 14.5
				i = i + 4
			end
		end
		local segLines = math.max(1, math.ceil(px / (SUB1_WIDTH - 12)))
		totalLines = totalLines + segLines
	end
	return math.max(38, totalLines * 20 + 4)
end

local function ReanchorChildTopLeft(winName, childSuffix, x, y)
	local child = winName .. childSuffix
	if not DoesWindowNameExist(child) then
		return
	end
	WindowClearAnchors(child)
	WindowAddAnchor(child, "topleft", winName, "topleft", x, y)
end

local function ReanchorChildTopRight(winName, childSuffix, x, y)
	local child = winName .. childSuffix
	if not DoesWindowNameExist(child) then
		return
	end
	WindowClearAnchors(child)
	WindowAddAnchor(child, "topright", winName, "topright", x, y)
end

local function LayoutDialogVertical(winName, promptUtf8)
	if not winName or not DoesWindowNameExist(winName) then
		return
	end
	local sub1 = winName .. "Subtitle1"
	local measuredH = 0
	if DoesWindowNameExist(sub1) then
		WindowSetDimensions(sub1, SUB1_WIDTH, 38)
		if LabelGetTextDimensions then
			local okD, _, th = pcall(LabelGetTextDimensions, sub1)
			if okD and tonumber(th) then
				measuredH = math.max(measuredH, tonumber(th) or 0)
			end
		end
		if WindowGetDimensions then
			local okW, _, wh = pcall(WindowGetDimensions, sub1)
			if okW and tonumber(wh) then
				measuredH = math.max(measuredH, tonumber(wh) or 0)
			end
		end
	end
	local estH = EstimateWrappedPromptHeight(promptUtf8)
	local sub1H = math.max(38, math.min(120, math.ceil(math.max(measuredH, estH))))

	if DoesWindowNameExist(sub1) then
		WindowSetDimensions(sub1, SUB1_WIDTH, sub1H)
	end

	local inputY   = 38 + sub1H + 8
	local sub2Y    = inputY + 34 + 6
	local footDivY = sub2Y + 20 + 4
	local btnY     = footDivY + 7
	local totalH   = btnY + 26 + 10

	ReanchorChildTopLeft(winName, "InputBorder",     16, inputY)
	ReanchorChildTopLeft(winName, "InputBG",         17, inputY + 1)
	ReanchorChildTopLeft(winName, "TextEntryBox",    24, inputY + 6)
	ReanchorChildTopLeft(winName, "RegisterDisplay", 24, inputY + 6)
	ReanchorChildTopLeft(winName, "Subtitle2",       16, sub2Y)
	ReanchorChildTopRight(winName, "CharCount",     -16, sub2Y)
	ReanchorChildTopLeft(winName, "FooterDiv",       14, footDivY)
	ReanchorChildTopLeft(winName, "SubmitButton",    16, btnY)
	ReanchorChildTopLeft(winName, "ClearButton",    194, btnY)
	ReanchorChildTopLeft(winName, "CancelButton",   324, btnY)

	WindowSetDimensions(winName, DIALOG_WIDTH, totalH)
end

local function UpdateVendorPriceDisplay(winName, currentWText)
	if not winName or not DoesWindowNameExist(winName) then
		return
	end
	local inst = SingleLineTextEntry.Instances[winName]
	local regLbl = winName .. "RegisterDisplay"
	local editBox = winName .. "TextEntryBox"
	local sub2 = winName .. "Subtitle2"
	local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local isLight = (T.IsLightTheme == true)
	local inpBg = T.InputBG or (isLight and { r = 248, g = 240, b = 222 } or { r = 6, g = 9, b = 15 })
	local txPri = T.TextPrimary or (isLight and { r = 38, g = 18, b = 4 } or { r = 230, g = 238, b = 250 })
	local txSec = T.TextSecondary or (isLight and { r = 92, g = 58, b = 22 } or { r = 148, g = 163, b = 184 })

	if not (inst and inst.isVendorPricePrompt) then
		if DoesWindowNameExist(regLbl) then
			WindowSetShowing(regLbl, false)
		end
		if DoesWindowNameExist(editBox) then
			if WindowSetFontAlpha then
				WindowSetFontAlpha(editBox, 1.0)
			end
			if isLight then
				TextEditBoxSetTextColor(editBox, txPri.r, txPri.g, txPri.b)
			else
				TextEditBoxSetTextColor(editBox, 255, 255, 255)
			end
		end
		return
	end

	local utf8Str = S(currentWText)
	local parsed = ParseVendorPriceInput(utf8Str)
	local isEn = IsEn()
	local regGold = isLight and { r = 138, g = 74, b = 4 } or { r = 254, g = 240, b = 138 }
	local confirmCol = isLight and { r = 24, g = 88, b = 138 } or { r = 125, g = 215, b = 255 }

	if parsed.mode == "empty" or parsed.mode == "digits" then
		-- State A: Register-style right-aligned comma display
		if DoesWindowNameExist(editBox) then
			if WindowSetFontAlpha then
				WindowSetFontAlpha(editBox, 0.0)
			end
			TextEditBoxSetTextColor(editBox, inpBg.r, inpBg.g, inpBg.b)
		end
		if DoesWindowNameExist(regLbl) then
			WindowSetShowing(regLbl, true)
			if parsed.mode == "empty" then
				LabelSetText(regLbl, W("0 gp"))
				LabelSetTextColor(regLbl, txSec.r, txSec.g, txSec.b)
			else
				LabelSetText(regLbl, W(FormatDigitsWithCommas(parsed.digits) .. " gp"))
				LabelSetTextColor(regLbl, regGold.r, regGold.g, regGold.b)
			end
		end
		if DoesWindowNameExist(sub2) then
			if parsed.mode == "empty" then
				local hint = isEn
					and "* Digits: comma view (space + desc OK)"
					or "※ 数字でカンマ表示（スペース＋説明可）"
				local hintShort = isEn
					and "* Digits: comma view"
					or "※ 数字でカンマ表示（説明可）"
				SetSubtitle2TextFitting(sub2, hint, hintShort, txSec)
			else
				local readable = FormatReadablePriceUnit(parsed.digits, isEn)
				local msg = (isEn and "Confirm: " or "確認: ") .. readable
				local msgShort = (isEn and "Confirm: " or "確認: ") .. FormatDigitsWithCommas(parsed.digits) .. " gp"
				SetSubtitle2TextFitting(sub2, msg, msgShort, confirmCol)
			end
		end
	else
		-- State B: Price + description or non-numeric text -> normal left-aligned EditBox
		if DoesWindowNameExist(regLbl) then
			WindowSetShowing(regLbl, false)
		end
		if DoesWindowNameExist(editBox) then
			if WindowSetFontAlpha then
				WindowSetFontAlpha(editBox, 1.0)
			end
			if isLight then
				TextEditBoxSetTextColor(editBox, txPri.r, txPri.g, txPri.b)
			else
				TextEditBoxSetTextColor(editBox, 255, 255, 255)
			end
		end
		if DoesWindowNameExist(sub2) then
			if parsed.mode == "price_desc" then
				local commaPrice = FormatDigitsWithCommas(parsed.digits)
				local shortU = FormatShortUnit(parsed.digits)
				local shortTag = (shortU ~= "") and (" (" .. shortU .. ")") or ""
				local prefix = isEn and "Price: " or "価格: "
				local msg = prefix .. commaPrice .. " gp" .. shortTag
				local msgShort = prefix .. commaPrice .. " gp"
				SetSubtitle2TextFitting(sub2, msg, msgShort, confirmCol)
			else
				LabelSetText(sub2, L"")
			end
		end
	end
end

local function DecodePromptWString(wstr)
	if not wstr or type(wstr) ~= "wstring" then
		return L""
	end
	if GenericGump and GenericGump.DecodeUtf8WString then
		local fixed = GenericGump.DecodeUtf8WString(wstr)
		if fixed then
			return fixed
		end
	end
	return wstr
end

local function SafeToNumber(val, defaultVal)
	if type(val) == "number" then
		return val
	end
	local n = tonumber(val)
	if n ~= nil then
		return n
	end
	if type(val) == "wstring" and WStringToString then
		n = tonumber(WStringToString(val))
		if n ~= nil then
			return n
		end
	end
	return defaultVal
end

local function ExtendRunebookRefreshTimer(extraSec)
	if not Artemis or not Artemis.RunebookManager then
		return
	end
	local now = (Interface and Interface.TimeSinceLogin) or 0
	local targetTime = now + (tonumber(extraSec) or 3.0)
	local rb = Artemis.RunebookManager.RunebookState
	if rb and DoesWindowNameExist(rb.winName) and WindowGetShowing(rb.winName) then
		rb.expectRefreshUntil = math.max(rb.expectRefreshUntil or 0, targetTime)
	end
	local at = Artemis.RunebookManager.AtlasState
	if at and DoesWindowNameExist(at.winName) and WindowGetShowing(at.winName) then
		at.expectRefreshUntil = math.max(at.expectRefreshUntil or 0, targetTime)
	end
end

local function NotifyRunebookTextEntryOpened(senderObjId, gumpObjId)
	ExtendRunebookRefreshTimer(20.0)
	if Artemis and Artemis.RunebookManager and Artemis.RunebookManager.OnTextEntryOpened then
		pcall(Artemis.RunebookManager.OnTextEntryOpened, senderObjId, gumpObjId)
	end
end

local function NotifyRunebookTextEntryClosed(senderObjId, gumpObjId, wasSubmitted)
	ExtendRunebookRefreshTimer(5.0)
	if Artemis and Artemis.RunebookManager and Artemis.RunebookManager.OnTextEntryClosed then
		pcall(Artemis.RunebookManager.OnTextEntryClosed, senderObjId, gumpObjId, wasSubmitted)
	end
end

function SingleLineTextEntry.IsAnyOpen()
	if not SingleLineTextEntry.Instances then
		return false
	end
	for winName, _ in pairs(SingleLineTextEntry.Instances) do
		if winName and DoesWindowNameExist(winName) and WindowGetShowing(winName) then
			return true
		end
	end
	return false
end

local function ResolveDialogWindow()
	local active = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name or nil
	if active and active ~= "" then
		if SingleLineTextEntry.Instances[active] then
			return active
		end
		for winName, _ in pairs(SingleLineTextEntry.Instances) do
			if string.find(active, winName, 1, true) == 1 then
				return winName
			end
		end
		if WindowUtils and WindowUtils.GetActiveDialog then
			local dlg = WindowUtils.GetActiveDialog()
			if dlg and SingleLineTextEntry.Instances[dlg] then
				return dlg
			end
		end
	end
	if SingleLineTextEntry.ActiveWindowName and DoesWindowNameExist(SingleLineTextEntry.ActiveWindowName) then
		return SingleLineTextEntry.ActiveWindowName
	end
	for winName, _ in pairs(SingleLineTextEntry.Instances) do
		if DoesWindowNameExist(winName) then
			return winName
		end
	end
	return nil
end

local function StyleFlatButton(btnName, width, height, labelText, bgR, bgG, bgB, bdR, bdG, bdB, txR, txG, txB)
	if not btnName or not DoesWindowNameExist(btnName) then
		return
	end
	WindowSetDimensions(btnName, width, height)
	if DoesWindowNameExist(btnName .. "Border") then
		WindowSetTintColor(btnName .. "Border", bdR, bdG, bdB)
		WindowSetAlpha(btnName .. "Border", 0.98)
	end
	if DoesWindowNameExist(btnName .. "BG") then
		WindowSetTintColor(btnName .. "BG", bgR, bgG, bgB)
		WindowSetAlpha(btnName .. "BG", 0.95)
		if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
			Artemis.Theme.ApplyStripe(btnName .. "BG", 0.85, 0.95)
		end
	end
	if DoesWindowNameExist(btnName .. "Strike") then
		WindowSetShowing(btnName .. "Strike", false)
	end
	if DoesWindowNameExist(btnName .. "Label") then
		WindowSetDimensions(btnName .. "Label", math.max(10, width - 4), math.max(10, height - 4))
		LabelSetText(btnName .. "Label", W(labelText))
		LabelSetTextColor(btnName .. "Label", txR, txG, txB)
	end
end

local function ApplyWindowTheme(winName)
	if not winName or not DoesWindowNameExist(winName) then
		return
	end
	local T      = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local wBg    = T.WindowBG         or { r = 12, g = 16, b = 24, a = 0.96 }
	local wBdr   = T.WindowBorder     or { r = 64, g = 92, b = 128, a = 0.98 }
	local hBg    = T.HeaderBG         or { r = 18, g = 26, b = 40, a = 0.98 }
	local wAcc   = T.WindowAccent     or { r = 56, g = 189, b = 248 }
	local hDiv   = T.HeaderLine       or { r = 44, g = 62, b = 88 }
	local inpBg  = T.InputBG          or { r = 6,  g = 9,  b = 15 }
	local fDiv   = T.Divider          or { r = 36, g = 48, b = 68 }
	local priBg  = T.BtnPrimaryBG     or { r = 18, g = 68, b = 98 }
	local priBdr = T.BtnPrimaryBorder or { r = 56, g = 189, b = 248 }
	local btnBg  = T.BtnNormalBG      or { r = 26, g = 36, b = 52 }
	local btnBdr = T.BtnNormalBorder  or { r = 68, g = 92, b = 126 }

	if DoesWindowNameExist(winName .. "Border") then
		WindowSetTintColor(winName .. "Border", wBdr.r, wBdr.g, wBdr.b)
		WindowSetAlpha(winName .. "Border", wBdr.a or 0.98)
	end
	if DoesWindowNameExist(winName .. "BG") then
		local bgAlpha = math.max(0.90, wBg.a or 0.96)
		WindowSetTintColor(winName .. "BG", wBg.r, wBg.g, wBg.b)
		WindowSetAlpha(winName .. "BG", bgAlpha)
		if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
			Artemis.Theme.ApplyStripe(winName .. "BG", 1.0, bgAlpha)
		end
	end
	if DoesWindowNameExist(winName .. "HeaderBG") then
		WindowSetTintColor(winName .. "HeaderBG", hBg.r, hBg.g, hBg.b)
		WindowSetAlpha(winName .. "HeaderBG", 0.98)
		if Artemis and Artemis.Theme and Artemis.Theme.ApplyStripe then
			Artemis.Theme.ApplyStripe(winName .. "HeaderBG", 1.0, 0.98)
		end
	end
	if DoesWindowNameExist(winName .. "Accent") then
		WindowSetTintColor(winName .. "Accent", wAcc.r, wAcc.g, wAcc.b)
		WindowSetAlpha(winName .. "Accent", 1.0)
	end
	if DoesWindowNameExist(winName .. "HeaderDiv") then
		WindowSetTintColor(winName .. "HeaderDiv", hDiv.r, hDiv.g, hDiv.b)
		WindowSetAlpha(winName .. "HeaderDiv", 0.95)
	end
	if DoesWindowNameExist(winName .. "InputBorder") then
		WindowSetTintColor(winName .. "InputBorder", priBdr.r, priBdr.g, priBdr.b)
		WindowSetAlpha(winName .. "InputBorder", 0.95)
	end
	if DoesWindowNameExist(winName .. "InputBG") then
		WindowSetTintColor(winName .. "InputBG", inpBg.r, inpBg.g, inpBg.b)
		WindowSetAlpha(winName .. "InputBG", 0.98)
	end
	if DoesWindowNameExist(winName .. "FooterDiv") then
		WindowSetTintColor(winName .. "FooterDiv", fDiv.r, fDiv.g, fDiv.b)
		WindowSetAlpha(winName .. "FooterDiv", 0.90)
	end

	local isLight = (T.IsLightTheme == true)
	local priTxt  = isLight and (T.BtnTextPrimary or { r = 28, g = 10, b = 0 }) or { r = 255, g = 255, b = 255 }
	local clrTxt  = isLight and (T.BtnTextNormal  or { r = 38, g = 18, b = 4 }) or { r = 226, g = 232, b = 240 }
	local txAcc   = T.TextAccent    or (isLight and { r = 136, g = 64, b = 6 }  or { r = 125, g = 215, b = 255 })
	local txPri   = T.TextPrimary   or (isLight and { r = 38,  g = 18, b = 4 }  or { r = 230, g = 238, b = 250 })
	local txSec   = T.TextSecondary or (isLight and { r = 92,  g = 58, b = 22 } or { r = 148, g = 163, b = 184 })

	if DoesWindowNameExist(winName .. "Title") then
		LabelSetTextColor(winName .. "Title", txAcc.r, txAcc.g, txAcc.b)
	end
	if DoesWindowNameExist(winName .. "Subtitle1") then
		LabelSetTextColor(winName .. "Subtitle1", txPri.r, txPri.g, txPri.b)
	end
	if DoesWindowNameExist(winName .. "CharCount") then
		LabelSetTextColor(winName .. "CharCount", txSec.r, txSec.g, txSec.b)
	end
	if DoesWindowNameExist(winName .. "TextEntryBox") then
		if isLight then
			TextEditBoxSetTextColor(winName .. "TextEntryBox", txPri.r, txPri.g, txPri.b)
		else
			TextEditBoxSetTextColor(winName .. "TextEntryBox", 255, 255, 255)
		end
	end

	StyleFlatButton(winName .. "CloseButton",   24, 22, "X",               118, 28, 36,  235, 92, 98,   255, 235, 238)
	if Artemis and Artemis.UI and Artemis.UI.ApplyCloseButtonIcon then
		Artemis.UI.ApplyCloseButtonIcon(winName .. "CloseButton", 24, 22, "ui_icon_sysmon_close")
	end
	StyleFlatButton(winName .. "SubmitButton", 168, 26, "決定 (Enter)",    priBg.r, priBg.g, priBg.b, priBdr.r, priBdr.g, priBdr.b, priTxt.r, priTxt.g, priTxt.b)
	StyleFlatButton(winName .. "ClearButton",  120, 26, "クリア",          btnBg.r, btnBg.g, btnBg.b, btnBdr.r, btnBdr.g, btnBdr.b, clrTxt.r, clrTxt.g, clrTxt.b)
	StyleFlatButton(winName .. "CancelButton", 164, 26, "キャンセル (Esc)", 124, 30, 38,  235, 96, 102,  255, 238, 240)

	local curW = DoesWindowNameExist(winName .. "TextEntryBox") and TextEditBoxGetText(winName .. "TextEntryBox") or L""
	UpdateVendorPriceDisplay(winName, curW)
end

function SingleLineTextEntry.ApplyModernStyle()
	if SingleLineTextEntry.Instances then
		for winName, _ in pairs(SingleLineTextEntry.Instances) do
			ApplyWindowTheme(winName)
		end
	end
	if DoesWindowNameExist("SingleLineTextEntry") then
		ApplyWindowTheme("SingleLineTextEntry")
	end
end

local function UpdateCharCountLabel(winName, currentWText, maxChars)
	if not winName or not DoesWindowNameExist(winName .. "CharCount") then
		return
	end
	local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local isLight = (T.IsLightTheme == true)
	local secCol  = T.TextSecondary or (isLight and { r = 92, g = 58, b = 22 } or { r = 148, g = 163, b = 184 })
	local maxCol  = isLight and { r = 156, g = 64, b = 0 } or { r = 251, g = 191, b = 36 }
	maxChars = tonumber(maxChars) or SingleLineTextEntry.DEFAULT_MAX_CHARS
	local len = (type(currentWText) == "wstring" and wstring.len(currentWText)) or 0
	LabelSetText(winName .. "CharCount", W(string.format("%d / %d", len, maxChars)))
	if len >= maxChars then
		LabelSetTextColor(winName .. "CharCount", maxCol.r, maxCol.g, maxCol.b)
	else
		LabelSetTextColor(winName .. "CharCount", secCol.r, secCol.g, secCol.b)
	end
end

local function ShowButtonTooltip(btnName, titleStr, line1Str, line2Str)
	if not btnName or not DoesWindowNameExist(btnName) then
		return
	end
	if ItemProperties and ItemProperties.SetActiveItem and WindowData and WindowData.ItemProperties and WindowData.ItemProperties.TYPE_WSTRINGDATA then
		local itemData = {
			windowName = btnName,
			itemId     = 9912,
			itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
			binding    = L"",
			detail     = ItemProperties.DETAIL_LONG,
			title      = W(titleStr or ""),
			body       = W(line1Str or ""),
			myTarget   = W(line2Str or ""),
		}
		ItemProperties.SetActiveItem(itemData)
	end
end

local function HideButtonTooltip()
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	elseif Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
	end
end

----------------------------------------------------------------
-- Lifecycle & Event Handlers
----------------------------------------------------------------

function SingleLineTextEntry.Initialize()
	local gumpData = {}
	UO_GenericGump.retrieveWindowData(gumpData)
	local stringData = UO_GenericGump.retreiveWindowDataStrings(gumpData) or {}

	local winName = gumpData.windowName
	if not winName or winName == "" then
		return
	end

	-- Keep global reference updated for legacy callers
	SingleLineTextEntry_GumpData = gumpData

	-- Close any stale previous SingleLineTextEntry instance so dialogs never stack
	for prevWin, _ in pairs(SingleLineTextEntry.Instances) do
		if prevWin ~= winName then
			SingleLineTextEntry.Instances[prevWin] = nil
			if DoesWindowNameExist(prevWin) then
				WindowSetShowing(prevWin, false)
				pcall(GGManager.destroyWindow, prevWin)
			end
		end
	end

	local entryData = {
		SenderObjId = SafeToNumber(stringData[2], 0),
		UserObjId   = SafeToNumber(stringData[3], 0),
		TextEntryId = SafeToNumber(stringData[4], 0),
		MessageTid  = SafeToNumber(stringData[5], 0),
		IsUnicode   = SafeToNumber(stringData[6], 1),
	}

	SingleLineTextEntry.Instances[winName] = {
		windowName          = winName,
		gumpData            = gumpData,
		data                = entryData,
		broadcastSent       = false,
		maxChars            = SingleLineTextEntry.DEFAULT_MAX_CHARS,
		isVendorPricePrompt = false,
	}
	SingleLineTextEntry.ActiveWindowName = winName
	SingleLineTextEntry.broadcastHasBeenSent = false

	Interface = Interface or {}
	Interface.OnCloseCallBack = Interface.OnCloseCallBack or {}
	Interface.OnCloseCallBack[winName] = SingleLineTextEntry.UserClosedGump

	WindowSetShowing(winName, true)
	ApplyWindowTheme(winName)

	-- Header Title ("テキスト入力")
	local titleW = GetStringFromTid(1079164)
	if not titleW or titleW == L"" then
		titleW = W("テキスト入力")
	end
	if DoesWindowNameExist(winName .. "Title") then
		LabelSetText(winName .. "Title", DecodePromptWString(titleW))
	end

	-- Prompt Subtitle
	local promptW = L""
	if gumpData.localizedData and gumpData.localizedData[1] and gumpData.localizedData[1] ~= L"" then
		promptW = DecodePromptWString(gumpData.localizedData[1])
	elseif entryData.MessageTid and entryData.MessageTid > 0 then
		promptW = DecodePromptWString(GetStringFromTid(entryData.MessageTid))
	end
	if promptW == L"" then
		promptW = W("テキストを入力してください:")
	end
	local inst = SingleLineTextEntry.Instances[winName]
	if inst then
		inst.promptUtf8 = S(promptW)
		inst.isVendorPricePrompt = IsVendorPricePrompt(entryData, promptW)
	end
	local T_dlg   = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
	local isLight = (T_dlg.IsLightTheme == true)
	local subCol  = T_dlg.TextPrimary or (isLight and { r = 38, g = 18, b = 4 } or { r = 230, g = 238, b = 250 })
	if DoesWindowNameExist(winName .. "Subtitle1") then
		LabelSetText(winName .. "Subtitle1", promptW)
		LabelSetTextColor(winName .. "Subtitle1", subCol.r, subCol.g, subCol.b)
	end
	LayoutDialogVertical(winName, inst and inst.promptUtf8 or S(promptW))
	if DoesWindowNameExist(winName .. "Subtitle2") then
		LabelSetText(winName .. "Subtitle2", L"")
	end

	if DoesWindowNameExist(winName .. "TextEntryBox") then
		TextEditBoxSetText(winName .. "TextEntryBox", L"")
		if isLight then
			TextEditBoxSetTextColor(winName .. "TextEntryBox", subCol.r, subCol.g, subCol.b)
		else
			TextEditBoxSetTextColor(winName .. "TextEntryBox", 255, 255, 255)
		end
		WindowAssignFocus(winName .. "TextEntryBox", true)
	end

	UpdateVendorPriceDisplay(winName, L"")
	UpdateCharCountLabel(winName, L"", SingleLineTextEntry.DEFAULT_MAX_CHARS)

	GGManager.registerWindow(winName, gumpData)
	NotifyRunebookTextEntryOpened(entryData.SenderObjId, gumpData and gumpData.objectID)
end

function SingleLineTextEntry.CheckForUnicodeChars(text_entered)
	if type(text_entered) ~= "wstring" then
		return true
	end
	local len = wstring.len(text_entered) or 0
	for i = 1, len do
		local cp = wstring.byte(text_entered, i)
		if cp and cp > 0x7F then
			return false
		end
	end
	return true
end

function SingleLineTextEntry.OnTextChanged(text)
	local winName = ResolveDialogWindow()
	if not winName then
		return
	end
	local inst = SingleLineTextEntry.Instances[winName]
	local maxChars = (inst and inst.maxChars) or SingleLineTextEntry.DEFAULT_MAX_CHARS
	local editBox = winName .. "TextEntryBox"

	if type(text) ~= "wstring" and DoesWindowNameExist(editBox) then
		text = TextEditBoxGetText(editBox) or L""
	end
	if type(text) == "wstring" and wstring.len(text) > maxChars then
		text = wstring.sub(text, 1, maxChars)
		if DoesWindowNameExist(editBox) then
			TextEditBoxSetText(editBox, text)
		end
	end

	-- Clear validation error border/message on edit
	if DoesWindowNameExist(winName .. "Subtitle2") then
		LabelSetText(winName .. "Subtitle2", L"")
	end
	if DoesWindowNameExist(winName .. "InputBorder") then
		local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
		local priBdr = T.BtnPrimaryBorder or { r = 56, g = 189, b = 248 }
		WindowSetTintColor(winName .. "InputBorder", priBdr.r, priBdr.g, priBdr.b)
	end

	UpdateVendorPriceDisplay(winName, text)
	UpdateCharCountLabel(winName, text, maxChars)
	ExtendRunebookRefreshTimer(10.0)
end

function SingleLineTextEntry.OnSubmit()
	HideButtonTooltip()
	local winName = ResolveDialogWindow()
	if not winName then
		return
	end
	local inst = SingleLineTextEntry.Instances[winName]
	if not inst or inst.broadcastSent then
		return
	end

	local editBox = winName .. "TextEntryBox"
	local raw_entered = DoesWindowNameExist(editBox) and TextEditBoxGetText(editBox) or L""
	if type(raw_entered) ~= "wstring" then
		raw_entered = L""
	end
	local text_entered = raw_entered
	local entryData = inst.data or {}
	local gumpData  = inst.gumpData or SingleLineTextEntry_GumpData

	-- BUG-329 / BUG-330: Pass-through untouched for plain ASCII inputs; only rewrite
	-- when thousands-commas, full-width digits/spaces, or redundant leading zeros exist.
	if inst.isVendorPricePrompt then
		local rawLen = wstring.len(raw_entered) or 0
		local rewritten = false
		local okSan, sanitized, didRewrite = pcall(SanitizeVendorPriceSubmitWString, raw_entered)
		if okSan and type(sanitized) == "wstring" then
			local sanLen = wstring.len(sanitized) or 0
			if rawLen == 0 or sanLen > 0 then
				text_entered = sanitized
				rewritten = (didRewrite == true)
			end
		end
		WriteVendorPriceSubmitDebug(entryData, inst.promptUtf8, raw_entered, text_entered, rewritten)
	end

	if entryData.IsUnicode == 1 then
		UO_GenericGump.broadcastTextEntryUReply(entryData.TextEntryId, text_entered, gumpData, 1)
		inst.broadcastSent = true
		SingleLineTextEntry.broadcastHasBeenSent = true
		NotifyRunebookTextEntryClosed(entryData.SenderObjId, gumpData and gumpData.objectID, true)
		SingleLineTextEntry.OnCloseWindow(winName)
	else
		local isValidAscii = SingleLineTextEntry.CheckForUnicodeChars(text_entered)
		if isValidAscii then
			UO_GenericGump.broadcastTextEntryReply(entryData.TextEntryId, text_entered, gumpData, 1)
			inst.broadcastSent = true
			SingleLineTextEntry.broadcastHasBeenSent = true
			NotifyRunebookTextEntryClosed(entryData.SenderObjId, gumpData and gumpData.objectID, true)
			SingleLineTextEntry.OnCloseWindow(winName)
		else
			-- Keep user's text intact so they can edit it, and show clear error highlight
			if DoesWindowNameExist(winName .. "InputBorder") then
				WindowSetTintColor(winName .. "InputBorder", 248, 113, 113)
			end
			if DoesWindowNameExist(winName .. "Subtitle2") then
				local errMsg = GetStringFromTid(1079165)
				if not errMsg or errMsg == L"" then
					errMsg = W("使用できない文字が含まれています（半角英数字のみ）")
				end
				LabelSetText(winName .. "Subtitle2", errMsg)
				LabelSetTextColor(winName .. "Subtitle2", 248, 113, 113)
			end
			if DoesWindowNameExist(editBox) then
				WindowAssignFocus(editBox, true)
			end
		end
	end
end

function SingleLineTextEntry.OnClear()
	local winName = ResolveDialogWindow()
	if not winName then
		return
	end
	local editBox = winName .. "TextEntryBox"
	if DoesWindowNameExist(editBox) then
		TextEditBoxSetText(editBox, L"")
		WindowAssignFocus(editBox, true)
	end
	if DoesWindowNameExist(winName .. "Subtitle2") then
		LabelSetText(winName .. "Subtitle2", L"")
	end
	if DoesWindowNameExist(winName .. "InputBorder") then
		local T = (Artemis and Artemis.Config and Artemis.Config.Theme) or {}
		local priBdr = T.BtnPrimaryBorder or { r = 56, g = 189, b = 248 }
		WindowSetTintColor(winName .. "InputBorder", priBdr.r, priBdr.g, priBdr.b)
	end
	local inst = SingleLineTextEntry.Instances[winName]
	UpdateVendorPriceDisplay(winName, L"")
	UpdateCharCountLabel(winName, L"", (inst and inst.maxChars) or SingleLineTextEntry.DEFAULT_MAX_CHARS)
end

function SingleLineTextEntry.OnCancel()
	HideButtonTooltip()
	local winName = ResolveDialogWindow()
	if not winName then
		return
	end
	local inst = SingleLineTextEntry.Instances[winName]
	if inst and not inst.broadcastSent then
		local entryData = inst.data or {}
		local gumpData  = inst.gumpData or SingleLineTextEntry_GumpData
		if entryData.IsUnicode == 1 then
			UO_GenericGump.broadcastTextEntryUReply(entryData.TextEntryId, L"", gumpData, 0)
		else
			UO_GenericGump.broadcastTextEntryReply(entryData.TextEntryId, L"", gumpData, 0)
		end
		inst.broadcastSent = true
		SingleLineTextEntry.broadcastHasBeenSent = true
		NotifyRunebookTextEntryClosed(entryData.SenderObjId, gumpData and gumpData.objectID, false)
	end
	SingleLineTextEntry.OnCloseWindow(winName)
end

function SingleLineTextEntry.UserClosedGump()
	SingleLineTextEntry.OnCancel()
end

function SingleLineTextEntry.Shutdown()
	if Interface and Interface.IsShuttingDown then return end
	HideButtonTooltip()
	local winName = (SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name) or SingleLineTextEntry.ActiveWindowName
	if not winName then
		return
	end
	-- BUG-341: Ensure focus is released even on server-forced gump close / direct DestroyWindow
	if DoesWindowNameExist(winName .. "TextEntryBox") and WindowAssignFocus then
		pcall(WindowAssignFocus, winName .. "TextEntryBox", false)
	end
	local inst = SingleLineTextEntry.Instances[winName]
	if inst then
		if not inst.broadcastSent and inst.data and inst.data.TextEntryId ~= nil then
			local entryData = inst.data
			local gumpData  = inst.gumpData or SingleLineTextEntry_GumpData
			if entryData.IsUnicode == 1 then
				pcall(UO_GenericGump.broadcastTextEntryUReply, entryData.TextEntryId, L"", gumpData, 0)
			else
				pcall(UO_GenericGump.broadcastTextEntryReply, entryData.TextEntryId, L"", gumpData, 0)
			end
			inst.broadcastSent = true
			SingleLineTextEntry.broadcastHasBeenSent = true
			NotifyRunebookTextEntryClosed(entryData.SenderObjId, gumpData and gumpData.objectID, false)
		end
		SingleLineTextEntry.Instances[winName] = nil
	end
	if Interface and Interface.OnCloseCallBack then
		Interface.OnCloseCallBack[winName] = nil
	end
	if SingleLineTextEntry.ActiveWindowName == winName then
		SingleLineTextEntry.ActiveWindowName = nil
	end
end

function SingleLineTextEntry.OnCloseWindow(targetWin)
	local winName = targetWin or ResolveDialogWindow()
	if winName then
		SingleLineTextEntry.Instances[winName] = nil
		if SingleLineTextEntry.ActiveWindowName == winName then
			SingleLineTextEntry.ActiveWindowName = nil
		end
		if Interface and Interface.OnCloseCallBack then
			Interface.OnCloseCallBack[winName] = nil
		end
		if DoesWindowNameExist(winName .. "TextEntryBox") then
			WindowAssignFocus(winName .. "TextEntryBox", false)
		end
		if DoesWindowNameExist(winName) then
			WindowSetShowing(winName, false)
		end
		GGManager.destroyWindow(winName)
	end
end

function SingleLineTextEntry.OnButtonMouseOver()
	local btn = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btn or not DoesWindowNameExist(btn) then
		return
	end
	local id = WindowGetId(btn)
	if id == 1 then
		if DoesWindowNameExist(btn .. "Border") then WindowSetTintColor(btn .. "Border", 125, 218, 255) end
		if DoesWindowNameExist(btn .. "BG") then WindowSetTintColor(btn .. "BG", 28, 96, 138) end
		ShowButtonTooltip(btn, "決定 (Enter)", "入力したテキストを確定してサーバーへ送信します。", "[ショートカット: Enter キー]")
	elseif id == 2 then
		if DoesWindowNameExist(btn .. "Border") then WindowSetTintColor(btn .. "Border", 110, 148, 198) end
		if DoesWindowNameExist(btn .. "BG") then WindowSetTintColor(btn .. "BG", 42, 58, 84) end
		ShowButtonTooltip(btn, "入力欄をクリア", "現在入力されている文字をすべて消去します。", "[左クリックで消去]")
	elseif id == 3 or id == 4 then
		if DoesWindowNameExist(btn .. "Border") then WindowSetTintColor(btn .. "Border", 248, 113, 113) end
		if DoesWindowNameExist(btn .. "BG") then WindowSetTintColor(btn .. "BG", 88, 34, 46) end
		ShowButtonTooltip(btn, "キャンセル (Esc)", "入力を中止してウィンドウを閉じます。", "[ショートカット: Esc キー / 右クリック]")
	end
end

function SingleLineTextEntry.OnButtonMouseOverEnd()
	HideButtonTooltip()
	local btn = SystemData and SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not btn or not DoesWindowNameExist(btn) then
		return
	end
	local id = WindowGetId(btn)
	if id == 1 then
		if DoesWindowNameExist(btn .. "Border") then WindowSetTintColor(btn .. "Border", 56, 189, 248) end
		if DoesWindowNameExist(btn .. "BG") then WindowSetTintColor(btn .. "BG", 18, 68, 98) end
	elseif id == 2 then
		if DoesWindowNameExist(btn .. "Border") then WindowSetTintColor(btn .. "Border", 68, 92, 126) end
		if DoesWindowNameExist(btn .. "BG") then WindowSetTintColor(btn .. "BG", 26, 36, 52) end
	elseif id == 3 then
		if DoesWindowNameExist(btn .. "Border") then WindowSetTintColor(btn .. "Border", 136, 68, 78) end
		if DoesWindowNameExist(btn .. "BG") then WindowSetTintColor(btn .. "BG", 54, 24, 32) end
	elseif id == 4 then
		if DoesWindowNameExist(btn .. "Border") then WindowSetTintColor(btn .. "Border", 118, 56, 68) end
		if DoesWindowNameExist(btn .. "BG") then WindowSetTintColor(btn .. "BG", 46, 22, 30) end
	end
end
