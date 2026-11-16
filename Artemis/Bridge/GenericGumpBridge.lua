----------------------------------------------------------------
-- Artemis C++ Bridge: Server Generic Gumps (Runebooks, Moongates, Menus)
-- File: Bridge/GenericGumpBridge.lua
--
-- Full C++ bridge for GenericGumpTemplate, compatible with GumpsParsing.lua.
-- Includes UTF-8 xmfhtmltok decoding so Japanese rune names
-- in runebooks and runic atlases never garble.
----------------------------------------------------------------

if GenericGump and GenericGump._Loaded then
	return
end
GenericGump = GenericGump or {}
GenericGump._Loaded = true

----------------------------------------------------------------
-- Local Variables
----------------------------------------------------------------
GenericGump.LastGump = GenericGump.LastGump or ""
GenericGump.ActiveInitGump = GenericGump.ActiveInitGump or ""
GenericGump.LastGumpLabels = GenericGump.LastGumpLabels or {}
GenericGump.LastGumpButtons = GenericGump.LastGumpButtons or {}
GenericGump.GumpsList = GenericGump.GumpsList or {}
GenericGump.LabelsByWindow = GenericGump.LabelsByWindow or {}
GenericGump.ButtonsByWindow = GenericGump.ButtonsByWindow or {}
GenericGump.WidgetOrderByWindow = GenericGump.WidgetOrderByWindow or {}
GenericGump.KnownLabelWindows = GenericGump.KnownLabelWindows or {}
GenericGump.KnownButtonWindows = GenericGump.KnownButtonWindows or {}
GenericGump.HasPendingLabels = GenericGump.HasPendingLabels or false
GenericGump.PendingRefreshedGumps = GenericGump.PendingRefreshedGumps or {}

----------------------------------------------------------------
-- GenericGump Functions
----------------------------------------------------------------

function GenericGump.Initialize()
	local windowName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not windowName then return end
	Interface = Interface or {}
	Interface.DestroyWindowOnClose = Interface.DestroyWindowOnClose or {}
	Interface.DestroyWindowOnClose[windowName] = true
	GenericGump.LastGump = windowName
	GenericGump.ActiveInitGump = windowName
	GenericGump.LabelsByWindow[windowName] = GenericGump.LabelsByWindow[windowName] or {}
	GenericGump.ButtonsByWindow[windowName] = GenericGump.ButtonsByWindow[windowName] or {}
	GenericGump.WidgetOrderByWindow[windowName] = GenericGump.WidgetOrderByWindow[windowName] or { _seq = 0 }
	GenericGump.HasPendingLabels = true
end

function GenericGump.OnButtonInit()
	local windowName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not windowName then return end
	GenericGump.KnownButtonWindows[windowName] = true
	table.insert(GenericGump.LastGumpButtons, windowName)

	local topWin = (WindowUtils and WindowUtils.GetTopmostDialog and WindowUtils.GetTopmostDialog(windowName)) or nil
	if not topWin or topWin == "" or topWin == windowName then
		topWin = (GenericGump.ActiveInitGump ~= "" and GenericGump.ActiveInitGump) or GenericGump.LastGump
	end
	if topWin and topWin ~= "" then
		GenericGump.ButtonsByWindow[topWin] = GenericGump.ButtonsByWindow[topWin] or {}
		table.insert(GenericGump.ButtonsByWindow[topWin], windowName)
		local ordMap = GenericGump.WidgetOrderByWindow[topWin]
		if not ordMap then
			ordMap = { _seq = 0 }
			GenericGump.WidgetOrderByWindow[topWin] = ordMap
		end
		ordMap._seq = ordMap._seq + 1
		ordMap[windowName] = ordMap._seq
	end
end

function GenericGump.OnLabelInit()
	local windowName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not windowName then return end
	GenericGump.KnownLabelWindows[windowName] = true

	local tv = { windowName = windowName }
	if GenericGump.FixLabelWindowUtf8(windowName) then
		tv.utf8Fixed = true
	else
		GenericGump.HasPendingLabels = true
	end
	table.insert(GenericGump.LastGumpLabels, tv)

	local topWin = (WindowUtils and WindowUtils.GetTopmostDialog and WindowUtils.GetTopmostDialog(windowName)) or nil
	if not topWin or topWin == "" or topWin == windowName then
		topWin = (GenericGump.ActiveInitGump ~= "" and GenericGump.ActiveInitGump) or GenericGump.LastGump
	end
	if topWin and topWin ~= "" then
		GenericGump.LabelsByWindow[topWin] = GenericGump.LabelsByWindow[topWin] or {}
		table.insert(GenericGump.LabelsByWindow[topWin], tv)
		local ordMap = GenericGump.WidgetOrderByWindow[topWin]
		if not ordMap then
			ordMap = { _seq = 0 }
			GenericGump.WidgetOrderByWindow[topWin] = ordMap
		end
		ordMap._seq = ordMap._seq + 1
		ordMap[windowName] = ordMap._seq
		local baseLblWin = string.gsub(windowName, "ChildLabel$", "")
		if baseLblWin ~= windowName then
			ordMap[baseLblWin] = ordMap._seq
		end
	end
end

-- UOSA.exe's xmfhtmltok @...@ token parser (0x004D9E80) copies raw UTF-8 bytes
-- via signed char -> wchar_t into U+FF80..U+FFF4 (or zero-extended U+0080..U+00F4)
-- instead of decoding UTF-8. Decode any valid multi-byte UTF-8 sequences back to UTF-16.
function GenericGump.DecodeUtf8WString(wstr)
	if not wstr or type(wstr) ~= "wstring" then
		return wstr, false
	end
	local len = wstring.len(wstr)
	if len < 2 then
		return wstr, false
	end

	local function toUtf8Byte(cp)
		if not cp then
			return nil
		end
		if cp >= 0x80 and cp <= 0xF4 then
			return cp
		elseif cp >= 0xFF80 and cp <= 0xFFF4 then
			return cp - 0xFF00
		end
		return nil
	end

	local hasUtf8 = false
	for idx = 1, len - 1 do
		local b1 = toUtf8Byte(wstring.byte(wstr, idx))
		if b1 and b1 >= 0xC2 and b1 <= 0xF4 then
			local b2 = toUtf8Byte(wstring.byte(wstr, idx + 1))
			if b2 and b2 >= 0x80 and b2 <= 0xBF then
				hasUtf8 = true
				break
			end
		end
	end
	if not hasUtf8 then
		return wstr, false
	end

	local out = L""
	local i = 1
	local changed = false
	while i <= len do
		local raw1 = wstring.byte(wstr, i)
		if not raw1 then
			break
		end
		local b1 = toUtf8Byte(raw1)
		if b1 and b1 >= 0xC2 and b1 <= 0xDF and (i + 1 <= len) then
			local b2 = toUtf8Byte(wstring.byte(wstr, i + 1))
			if b2 and b2 >= 0x80 and b2 <= 0xBF then
				local cp = (b1 - 0xC0) * 64 + (b2 - 0x80)
				out = out .. wstring.char(cp)
				i = i + 2
				changed = true
			else
				out = out .. wstring.sub(wstr, i, i)
				i = i + 1
			end
		elseif b1 and b1 >= 0xE0 and b1 <= 0xEF and (i + 2 <= len) then
			local b2 = toUtf8Byte(wstring.byte(wstr, i + 1))
			local b3 = toUtf8Byte(wstring.byte(wstr, i + 2))
			if b2 and b3 and b2 >= 0x80 and b2 <= 0xBF and b3 >= 0x80 and b3 <= 0xBF
				and not (b1 == 0xE0 and b2 < 0xA0)
				and not (b1 == 0xED and b2 > 0x9F) then
				local cp = (b1 - 0xE0) * 4096 + (b2 - 0x80) * 64 + (b3 - 0x80)
				out = out .. wstring.char(cp)
				i = i + 3
				changed = true
			else
				out = out .. wstring.sub(wstr, i, i)
				i = i + 1
			end
		else
			out = out .. wstring.sub(wstr, i, i)
			i = i + 1
		end
	end

	return out, changed
end

function GenericGump.FixLabelWindowUtf8(labelWin)
	if not labelWin or labelWin == "" or not DoesWindowNameExist(labelWin) then
		return false
	end
	local targetLbl = DoesWindowNameExist(labelWin .. "ChildLabel") and (labelWin .. "ChildLabel") or labelWin
	local txt = LabelGetText(targetLbl)
	if txt and txt ~= L"" then
		local fixedTxt, changed = GenericGump.DecodeUtf8WString(txt)
		if changed then
			LabelSetText(targetLbl, fixedTxt)
		end
		return true
	end
	return false
end

function GenericGump.WStringToAsciiNormalized(wstr)
	if not wstr or type(wstr) ~= "wstring" then
		return ""
	end
	local len = wstring.len(wstr)
	if not len or len <= 0 then
		return ""
	end
	local chars = {}
	for i = 1, len do
		local cp = wstring.byte(wstr, i)
		if cp and cp > 0 then
			if cp >= 0xFF10 and cp <= 0xFF19 then
				cp = cp - 0xFF10 + 0x30
			elseif cp >= 0xFF21 and cp <= 0xFF3A then
				cp = cp - 0xFF21 + 0x41
			elseif cp >= 0xFF41 and cp <= 0xFF5A then
				cp = cp - 0xFF41 + 0x61
			elseif cp == 0xFF0C or cp == 0x3001 or cp == 0x30FB then
				cp = 0x2C
			elseif cp == 0xFF08 then
				cp = 0x28
			elseif cp == 0xFF09 then
				cp = 0x29
			elseif cp == 0x00B0 or cp == 0x00BA or cp == 0x309C or cp == 0x2218 then
				cp = 0x6F
			elseif cp == 0x2032 or cp == 0x2019 or cp == 0x2018 or cp == 0x00B4 or cp == 0xFF07 then
				cp = 0x27
			elseif cp == 0x5317 then -- '北'
				cp = 0x4E -- 'N'
			elseif cp == 0x5357 then -- '南'
				cp = 0x53 -- 'S'
			elseif cp == 0x6771 then -- '東'
				cp = 0x45 -- 'E'
			elseif cp == 0x897F then -- '西'
				cp = 0x57 -- 'W'
			end
			if cp >= 0x20 and cp < 0x7F then
				table.insert(chars, string.char(cp))
			end
		end
	end
	return table.concat(chars)
end

function GenericGump.IsEodonCoordWString(wstr)
	local s = GenericGump.WStringToAsciiNormalized(wstr)
	if not s or s == "" then
		return false
	end
	s = string.gsub(s, "<[^>]+>", "")
	if string.find(s, "%d+%s*/%s*%d+") then
		return false
	end

	local rx, ry = string.match(s, "%(?%s*(%d+)%s*,%s*(%d+)%s*%)?")
	if not rx or not ry then
		rx, ry = string.match(s, "%(%s*(%d+)%s+(%d+)%s*%)")
	end
	if rx and ry then
		local nx = tonumber(rx)
		local ny = tonumber(ry)
		if nx and ny and nx >= 1 and nx <= 1250 and ny >= 1 and ny < 2400 then
			return true
		end
	end

	local d1, m1, dir1, d2, m2, dir2 = string.match(
		s,
		"(%d+)%s*[o%.]+%s*(%d+)%s*'*%s*([NnSs])[,%s]+(%d+)%s*[o%.]+%s*(%d+)%s*'*%s*([EeWw])"
	)
	if not d1 then
		d1, dir1, d2, dir2 = string.match(
			s,
			"(%d+)%s*o?%s*'*%s*([NnSs])[,%s]+(%d+)%s*o?%s*'*%s*([EeWw])"
		)
		m1 = 30
		m2 = 30
	end
	if d1 and dir1 and d2 and dir2 then
		local degLat = (tonumber(d1) or 0) + ((tonumber(m1) or 0) / 60.0)
		local uLat   = string.upper(dir1)
		local dy     = (degLat * 4096.0) / 360.0
		local wy     = (uLat == "N") and (1624.0 - dy) or (1624.0 + dy)
		if wy < 0 then
			wy = wy + 4096.0
		elseif wy >= 4096.0 then
			wy = wy - 4096.0
		end
		if wy >= 1 and wy < 2400 then
			return true
		end
	end

	return false
end

function GenericGump.FixDaviesLockerEodonLabels()
	if not GenericGump.LabelsByWindow then
		return
	end

	local wstrTerMurJP = wstring.char(0x30C6, 0x30EB, 0x30DE, 0x30FC)
	local wstrEodonJP  = wstring.char(0x30A4, 0x30AA, 0x30C9, 0x30FC, 0x30F3)
	local wstrDaviesJP = wstring.char(0x30C7, 0x30A4, 0x30D3, 0x30FC, 0x30BA)
	local wstrLockerJP = wstring.char(0x30ED, 0x30C3, 0x30AB, 0x30FC)

	local scale = (InterfaceCore and InterfaceCore.scale) or 1.0
	if scale <= 0 then
		scale = 1.0
	end

	for dialogWin, tbl in pairs(GenericGump.LabelsByWindow) do
		if dialogWin and dialogWin ~= "" and DoesWindowNameExist(dialogWin) and type(tbl) == "table" and #tbl > 0 then
			local isLocker = false
			local rowItems = {}

			for _, tv in ipairs(tbl) do
				local wName = (type(tv) == "table" and tv.windowName) or (type(tv) == "string" and tv) or nil
				if wName and DoesWindowNameExist(wName) then
					local lblWin = DoesWindowNameExist(wName .. "ChildLabel") and (wName .. "ChildLabel") or wName
					local txtW = LabelGetText(lblWin)
					if txtW and txtW ~= L"" then
						if not isLocker then
							local asciiLow = string.lower(GenericGump.WStringToAsciiNormalized(txtW))
							if string.find(asciiLow, "davies")
								or wstring.find(txtW, wstrDaviesJP, 1, true)
								or wstring.find(txtW, wstrLockerJP, 1, true)
							then
								isLocker = true
							end
						end

						local posWin = string.gsub(wName, "ChildLabel$", "")
						if not DoesWindowNameExist(posWin) then
							posWin = wName
						end
						local ay = nil
						if WindowGetAnchor then
							local _, _, _, _, yOff = WindowGetAnchor(posWin, 1)
							if yOff and yOff > 0 then
								ay = yOff
							end
						end
						if not ay and WindowGetOffsetFromParent then
							local _, oy = WindowGetOffsetFromParent(posWin)
							if oy and oy > 0 then
								ay = oy
							end
						end
						if not ay and WindowGetScreenPosition then
							local _, sy = WindowGetScreenPosition(posWin)
							if sy and sy > 0 then
								ay = sy / scale
							end
						end

						local isTerMurJP = (wstring.find(txtW, wstrTerMurJP, 1, true) ~= nil)
						local asciiStr   = GenericGump.WStringToAsciiNormalized(txtW)
						local asciiLow   = string.lower(asciiStr)
						local isTerMurEN = (not isTerMurJP) and (string.find(asciiLow, "ter mur", 1, true) ~= nil or string.find(asciiLow, "termur", 1, true) ~= nil)
						local isEodonCoord = (not isTerMurJP and not isTerMurEN) and GenericGump.IsEodonCoordWString(txtW) or false

						table.insert(rowItems, {
							wName        = wName,
							lblWin       = lblWin,
							txtW         = txtW,
							ay           = ay or 0,
							isTerMurJP   = isTerMurJP,
							isTerMurEN   = isTerMurEN,
							isEodonCoord = isEodonCoord,
						})
					end
				end
			end

			if isLocker and #rowItems > 0 then
				for _, facetItem in ipairs(rowItems) do
					if (facetItem.isTerMurJP or facetItem.isTerMurEN) and facetItem.ay > 0 then
						local rowHasEodon = false
						for _, otherItem in ipairs(rowItems) do
							if otherItem.isEodonCoord and otherItem.ay > 0 and math.abs(otherItem.ay - facetItem.ay) <= 14 then
								rowHasEodon = true
								break
							end
						end
						if rowHasEodon then
							local newTxtW = facetItem.txtW
							if facetItem.isTerMurJP then
								newTxtW = wstring.gsub(newTxtW, wstrTerMurJP, wstrEodonJP)
							else
								newTxtW = wstring.gsub(newTxtW, L"Ter Mur", L"Eodon")
								newTxtW = wstring.gsub(newTxtW, L"TerMur", L"Eodon")
							end
							if newTxtW and newTxtW ~= facetItem.txtW then
								local r, g, b = nil, nil, nil
								if LabelGetTextColor then
									r, g, b = LabelGetTextColor(facetItem.lblWin)
								end
								LabelSetText(facetItem.lblWin, newTxtW)
								if r and g and b and LabelSetTextColor then
									LabelSetTextColor(facetItem.lblWin, r, g, b)
								end
							end
						end
					end
				end
			end
		end
	end
end

function GenericGump.FixGarbledLabels()
	local stillPending = false
	if GenericGump.LastGumpLabels then
		for _, tv in ipairs(GenericGump.LastGumpLabels) do
			if tv and not tv.utf8Fixed and tv.windowName then
				if not DoesWindowNameExist(tv.windowName) then
					tv.utf8Fixed = true
				elseif GenericGump.FixLabelWindowUtf8(tv.windowName) then
					tv.utf8Fixed = true
				else
					tv.tries = (tv.tries or 0) + 1
					if tv.tries >= 10 then
						tv.utf8Fixed = true
					else
						stillPending = true
					end
				end
			end
		end
	end
	if GumpData and GumpData.Gumps then
		for _, data in pairs(GumpData.Gumps) do
			if type(data) == "table" and type(data.Labels) == "table" then
				for _, labelData in pairs(data.Labels) do
					if type(labelData) == "table" and not labelData.utf8Fixed then
						labelData.utf8Fixed = true
						if type(labelData.tidParms) == "table" then
							for k, v in pairs(labelData.tidParms) do
								if type(v) == "wstring" then
									local fixedV, chg = GenericGump.DecodeUtf8WString(v)
									if chg then
										labelData.tidParms[k] = fixedV
									end
								end
							end
						end
						if type(labelData.text) == "wstring" then
							local fixedT, chg = GenericGump.DecodeUtf8WString(labelData.text)
							if chg then
								labelData.text = fixedT
							end
						end
						if type(labelData.windowName) == "string" and labelData.windowName ~= "" then
							GenericGump.FixLabelWindowUtf8(labelData.windowName)
							GenericGump.FixLabelWindowUtf8(labelData.windowName .. "ChildLabel")
						end
					end
				end
			end
		end
	end
	pcall(GenericGump.FixDaviesLockerEodonLabels)
	GenericGump.HasPendingLabels = stillPending
end

function GenericGump.OnShown()
	GenericGump.FixGarbledLabels()
	if GumpsParsing and GumpsParsing.CheckGumpType then
		pcall(GumpsParsing.CheckGumpType, 0)
	end
end

function GenericGump.Shutdown()	
	local windowName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not windowName then return end
	local gumpID = GenericGump.GumpsList[windowName]	
	if gumpID and GumpsParsing then		
		local gData = GumpData and GumpData.Gumps and GumpData.Gumps[gumpID]
		if gData then
			if gData.windowName == windowName then
				GumpsParsing.ParsedGumps[gumpID] = nil
				GumpsParsing.ToShow[gumpID] = nil
				GumpData.Gumps[gumpID] = nil
			else
				local newWin = gData.windowName
				if not newWin or newWin == "" or newWin == windowName then
					if gData.Labels and gData.Labels[1] and gData.Labels[1].windowName and gData.Labels[1].windowName ~= windowName then
						newWin = gData.Labels[1].windowName
					elseif gData.Images and gData.Images[1] and gData.Images[1].windowName and gData.Images[1].windowName ~= windowName then
						newWin = gData.Images[1].windowName
					elseif GenericGump.LastGump ~= "" and GenericGump.LastGump ~= windowName then
						newWin = GenericGump.LastGump
						GenericGump.LastGump = ""
					end
				end
				if newWin and newWin ~= "" and WindowUtils and WindowUtils.GetTopmostDialog then
					newWin = WindowUtils.GetTopmostDialog(newWin) or newWin
				end
				if newWin and newWin ~= "" and newWin ~= windowName and DoesWindowNameExist(newWin) then
					gData.windowName = newWin
					GenericGump.GumpsList[newWin] = gumpID
					GenericGump.PendingRefreshedGumps = GenericGump.PendingRefreshedGumps or {}
					GenericGump.PendingRefreshedGumps[gumpID] = gData
					GumpsParsing.ParsedGumps[gumpID] = nil
				end
			end
		else
			GumpsParsing.ParsedGumps[gumpID] = nil
			GumpsParsing.ToShow[gumpID] = nil
		end
	end
	GenericGump.GumpsList[windowName] = nil
	if GenericGump.LabelsByWindow then
		GenericGump.LabelsByWindow[windowName] = nil
	end
	if GenericGump.ButtonsByWindow then
		GenericGump.ButtonsByWindow[windowName] = nil
	end
	if GenericGump.WidgetOrderByWindow then
		GenericGump.WidgetOrderByWindow[windowName] = nil
	end
end

function GenericGump.OnClicked()
	local windowName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not windowName then return end
	if Artemis and Artemis.VeteranReward and Artemis.VeteranReward.InterceptButtonClick then
		local ok, handled = pcall(Artemis.VeteranReward.InterceptButtonClick, windowName)
		if ok and handled then
			return
		end
	end
	local gumpId = WindowGetId(windowName)
	if (not gumpId or gumpId == 0) and WindowUtils and WindowUtils.GetTopmostDialog then
		local topWin = WindowUtils.GetTopmostDialog(windowName)
		if topWin and topWin ~= "" then
			gumpId = WindowGetId(topWin)
		end
	end
	if Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.OnGenericGumpButtonClicked then
		pcall(Artemis.TreasureHuntNavi.OnGenericGumpButtonClicked, gumpId, windowName)
	end
	if GenericGumpOnClicked then
		GenericGumpOnClicked(gumpId, windowName)
	end
end

function GenericGump.OnDoubleClicked()
	local windowName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not windowName then return end
	local gumpId = WindowGetId(windowName)
	if GenericGumpOnDoubleClicked then
		GenericGumpOnDoubleClicked(gumpId, windowName)
	end
end

function GenericGump.OnRClicked()
	local windowName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not windowName then return end
	if Artemis and Artemis.VeteranReward and Artemis.VeteranReward.InterceptRClick then
		local ok, handled = pcall(Artemis.VeteranReward.InterceptRClick, windowName)
		if ok and handled then
			return
		end
	end
	local gumpId = WindowGetId(windowName)
	if GenericGumpOnRClicked then
		GenericGumpOnRClicked(gumpId)
	end
end

function GenericGump.OnMouseOver()
	local windowName = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not windowName then return end
	local gumpId = WindowGetId(windowName)
	local dialog = WindowUtils and WindowUtils.GetActiveDialog and WindowUtils.GetActiveDialog() or windowName

	local tooltipText = GenericGumpGetToolTipText and GenericGumpGetToolTipText(gumpId, windowName) or L""
	if tooltipText ~= nil and tooltipText ~= L"" then
		tooltipText = GenericGump.DecodeUtf8WString(tooltipText)
		if Tooltips and Tooltips.CreateTextOnlyTooltip then
			Tooltips.CreateTextOnlyTooltip(windowName, tooltipText)
			Tooltips.Finalize()
			Tooltips.AnchorTooltip( Tooltips.ANCHOR_WINDOW_TOP )
		end
	end

	local objectId = GenericGumpGetItemPropertiesId and GenericGumpGetItemPropertiesId(gumpId, windowName) or 0
	if objectId ~= nil and objectId ~= 0 and ItemProperties and ItemProperties.SetActiveItem then
		local itemData = {
			windowName = dialog,
			itemId = objectId,
			itemType = WindowData.ItemProperties.TYPE_ITEM,
			detail = ItemProperties.DETAIL_LONG,
		}
		ItemProperties.SetActiveItem(itemData)
	end
end

function GenericGump.OnMouseOverEnd()
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		ItemProperties.ClearMouseOverItem()
	elseif Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
	end
end

function GenericGump.OnHyperLinkClicked(link)
	if link and OpenWebBrowser then
		OpenWebBrowser(WStringToString(link))
	end
end

----------------------------------------------------------------
-- GumpsParsing Bridge Overrides (Source/GumpsParsing.lua preserved untouched)
----------------------------------------------------------------

function GumpsParsing.CheckGumpType(timePassed)
	if GenericGump and GenericGump.PendingRefreshedGumps and GumpData and GumpData.Gumps then
		for gId, savedData in pairs(GenericGump.PendingRefreshedGumps) do
			if savedData and savedData.windowName and DoesWindowNameExist(savedData.windowName) then
				if not GumpData.Gumps[gId] then
					GumpData.Gumps[gId] = savedData
				end
			end
			GenericGump.PendingRefreshedGumps[gId] = nil
		end
	end
	if GenericGump and GenericGump.FixGarbledLabels then
		pcall(GenericGump.FixGarbledLabels)
	end
	if not GumpData then
		return
	end

	local ok, err = pcall(GumpsParsing.MainParsingCheck, timePassed)
	if not ok and Interface and Interface.ErrorTracker then
		Interface.ErrorTracker(ok, err)
	end

	ok, err = pcall(GumpsParsing.ShowHide, timePassed)
	if not ok and Interface and Interface.ErrorTracker then
		Interface.ErrorTracker(ok, err)
	end

	if PaperdollWindow and PaperdollWindow.IsSilentInsuranceActive and PaperdollWindow.IsSilentInsuranceActive() then
		pcall(PaperdollWindow.ProcessInsuranceQueue)
	end
	if Artemis and Artemis.VeteranReward and Artemis.VeteranReward.OnGumpTick then
		pcall(Artemis.VeteranReward.OnGumpTick)
	end
end

function GumpsParsing.MainParsingCheck(timePassed)
	if not GumpData or not GumpData.Gumps then
		return
	end

	for gumpID, data in pairs(GumpData.Gumps) do
		if not gumpID then
			continue
		end

		local childWin = (type(data) == "table") and (
			(data.Labels and data.Labels[1] and data.Labels[1].windowName)
			or (data.Images and data.Images[1] and data.Images[1].windowName)
		) or nil
		if childWin and childWin ~= "" and DoesWindowNameExist(childWin) and WindowUtils and WindowUtils.GetTopmostDialog then
			childWin = WindowUtils.GetTopmostDialog(childWin) or childWin
		end

		local forceInsuranceReparse = (
			PaperdollWindow
			and PaperdollWindow.IsSilentInsuranceActive
			and PaperdollWindow.IsSilentInsuranceActive()
			and (
				gumpID == 999071
				or (PaperdollWindow.IsInsuranceConfirmGump and PaperdollWindow.IsInsuranceConfirmGump(gumpID, data))
			)
		)

		if GumpsParsing.ParsedGumps[gumpID] and not forceInsuranceReparse then
			local curWin = GumpData.Gumps[gumpID] and GumpData.Gumps[gumpID].windowName
			if curWin and curWin ~= "" and DoesWindowNameExist(curWin) and (not childWin or childWin == curWin) then
				continue
			end
			GumpsParsing.ParsedGumps[gumpID] = nil
		end

		if not GumpData.Gumps[gumpID].windowName or not DoesWindowNameExist(GumpData.Gumps[gumpID].windowName) or (childWin and childWin ~= GumpData.Gumps[gumpID].windowName and DoesWindowNameExist(childWin)) then
			if childWin and childWin ~= "" and DoesWindowNameExist(childWin) then
				GumpData.Gumps[gumpID].windowName = childWin
				if GenericGump.LastGump == childWin then
					GenericGump.LastGump = ""
				end
			else
				GumpData.Gumps[gumpID].windowName = GenericGump.LastGump or ""
				GenericGump.LastGump = ""
			end
		end

		if GumpData.Gumps[gumpID].windowName and GumpData.Gumps[gumpID].windowName ~= "" then
			GenericGump.GumpsList[GumpData.Gumps[gumpID].windowName] = gumpID
		end

		if GumpsParsing.GumpMaps[gumpID] then
			GumpsParsing.ParsedGumps[gumpID] = GumpsParsing.GumpMaps[gumpID].name
			GumpsParsing.ToShow[gumpID] = GumpsParsing.GumpMaps[gumpID].show
			if GumpsParsing.GumpMaps[gumpID].name == "SOS" then
				if MapCommon then
					GumpsParsing.SOSGump(data)
					GumpsParsing.DestroyGump(gumpID)
				else
					GumpsParsing.ToShow[gumpID] = 1
				end
			elseif GumpsParsing.GumpMaps[gumpID].name == "CraftingMenu" then
				local label1Tid = GumpData.Gumps[gumpID].Labels and GumpData.Gumps[gumpID].Labels[1] and GumpData.Gumps[gumpID].Labels[1].tid
				if label1Tid == 1044001 then
					GumpsParsing.ParsedGumps[gumpID] = "AlchemyMenu"
				elseif label1Tid == 1044002 then
					GumpsParsing.ParsedGumps[gumpID] = "BlacksmithMenu"
				elseif label1Tid == 1044003 then
					GumpsParsing.ParsedGumps[gumpID] = "CookingMenu"
				elseif label1Tid == 1044004 then
					GumpsParsing.ParsedGumps[gumpID] = "CarpentryMenu"
				elseif label1Tid == 1044005 then
					GumpsParsing.ParsedGumps[gumpID] = "TailoringMenu"
				elseif label1Tid == 1044006 then
					GumpsParsing.ParsedGumps[gumpID] = "BowcraftMenu"
				elseif label1Tid == 1044007 then
					GumpsParsing.ParsedGumps[gumpID] = "TinkeringMenu"
				elseif label1Tid == 1044008 then
					GumpsParsing.ParsedGumps[gumpID] = "CartographyMenu"
				elseif label1Tid == 1044009 then
					GumpsParsing.ParsedGumps[gumpID] = "InscriptionMenu"
				elseif label1Tid == 1044500 then
					GumpsParsing.ParsedGumps[gumpID] = "MasonryMenu"
				elseif label1Tid == 1044622 then
					GumpsParsing.ParsedGumps[gumpID] = "GlassblowingMenu"
				end
			elseif GumpsParsing.GumpMaps[gumpID].name == "VendorSearch" then
				if VendorSearch and VendorSearch.WindowName then
					if not DoesWindowNameExist(VendorSearch.WindowName) then
						CreateWindow(VendorSearch.WindowName, true)
					else
						VendorSearch.UpdateButtonsMap()
						VendorSearch.SetLoading(false)
					end
					GumpsParsing.ToShow[gumpID] = 0
				else
					GumpsParsing.ToShow[gumpID] = 1
				end
			elseif GumpsParsing.GumpMaps[gumpID].name == "HTML_Book" then
				local label1Tid = GumpData.Gumps[gumpID].Labels and GumpData.Gumps[gumpID].Labels[1] and GumpData.Gumps[gumpID].Labels[1].tid
				if CrystalPortal and label1Tid == 1150074 then
					GumpsParsing.ParsedGumps[gumpID] = "CorruptedCrystalPortal"
					CrystalPortal.Toggle()
					GumpsParsing.DestroyGump(gumpID)
				elseif CrystalPortal and label1Tid == 1113945 then
					GumpsParsing.ParsedGumps[gumpID] = "CrystalPortal"
					CrystalPortal.Toggle()
					GumpsParsing.DestroyGump(gumpID)
				else
					GumpsParsing.ToShow[gumpID] = 1
				end
			elseif gumpID == 452 or gumpID == 453 or gumpID == 403 or GumpsParsing.GumpMaps[gumpID].name == "SixMonthsReward" then
				if Artemis and Artemis.VeteranReward and Artemis.VeteranReward.OnGumpArrived then
					pcall(Artemis.VeteranReward.OnGumpArrived, gumpID, GumpData.Gumps[gumpID])
				elseif GumpsParsing.GumpMaps[gumpID].name == "SixMonthsReward" then
					GumpsParsing.SixMonthsRewardGump()
				end
			elseif gumpID == 475 or GumpsParsing.GumpMaps[gumpID].name == "AnimalLore" then
				if Artemis and Artemis.AnimalLore and Artemis.AnimalLore.OnLoreGumpArrived then
					pcall(Artemis.AnimalLore.OnLoreGumpArrived, gumpID, GumpData.Gumps[gumpID])
				else
					GumpsParsing.ToShow[gumpID] = 1
				end
			elseif GumpsParsing.GumpMaps[gumpID].name == "LoyaltyRating" then
				if PaperdollWindow and PaperdollWindow.OnLoyaltyGumpArrived then
					local ok, hideIt = pcall(PaperdollWindow.OnLoyaltyGumpArrived, gumpID, data)
					if ok and hideIt then
						GumpsParsing.ToShow[gumpID] = 0
					end
				end
			elseif GumpsParsing.GumpMaps[gumpID].name == "InsuranceMenu" then
				if PaperdollWindow and PaperdollWindow.OnInsuranceGumpArrived then
					local ok, hideIt = pcall(PaperdollWindow.OnInsuranceGumpArrived, gumpID, data, false)
					if ok and hideIt then
						GumpsParsing.ToShow[gumpID] = 0
					end
				end
			elseif GumpsParsing.GumpMaps[gumpID].name == "TransferCrateWarning" then
				Interface.UnpackTransferCrate = true
			elseif GumpsParsing.GumpMaps[gumpID].name == "SummonFamiliarMenu" and Interface.ForceFamiliar and Interface.ForceFamiliar ~= 0 then
				local button = Interface.ForceFamiliar
				if SpellsInfo and SpellsInfo.SumonFamiliarSkillRequirements and SpellsInfo.SumonFamiliarSkillRequirements(button) == 1 then
					button = 0
				end
				if button ~= 0 then
					GumpsParsing.PressButton(gumpID, Interface.ForceFamiliar)
					GumpsParsing.ToShow[gumpID] = 1
				end
			elseif GumpsParsing.GumpMaps[gumpID].name == "EnchantSpell" and Interface.ForceEnchant and Interface.ForceEnchant ~= 0 then
				GumpsParsing.PressButton(gumpID, Interface.ForceEnchant)
				GumpsParsing.ToShow[gumpID] = 0
			elseif GumpsParsing.GumpMaps[gumpID].name == "RunicAtlas" then
				GumpsParsing.ToShow[gumpID] = 1
				local rawAtlasWin = GumpData.Gumps[gumpID] and GumpData.Gumps[gumpID].windowName
				if rawAtlasWin and rawAtlasWin ~= "" and DoesWindowNameExist(rawAtlasWin) then
					WindowSetAlpha(rawAtlasWin, 0.0)
					WindowSetFontAlpha(rawAtlasWin, 0.0)
					if not WindowGetShowing(rawAtlasWin) then
						WindowSetShowing(rawAtlasWin, true)
					end
				end
				if Artemis and Artemis.RunebookManager and Artemis.RunebookManager.OnRunicAtlasUpdated then
					pcall(Artemis.RunebookManager.OnRunicAtlasUpdated, gumpID, GumpData.Gumps[gumpID])
				end
			elseif GumpsParsing.GumpMaps[gumpID].name == "IconsGump" then
				if GumpData.Gumps[gumpID].Labels and GumpData.Gumps[gumpID].Labels[2] and GumpData.Gumps[gumpID].Labels[2].tid == 1063394 and Interface.ForceAnimal and Interface.ForceAnimal ~= 0 then
					GumpsParsing.ParsedGumps[gumpID] = "AnimalFormMenu"
					local button = SpellsInfo and SpellsInfo.GetButtonID and SpellsInfo.GetButtonID(Interface.ForceAnimal) or 0
					if button ~= 0 then
						GumpsParsing.PressButton(gumpID, button)
						GumpsParsing.ToShow[gumpID] = 0
					else
						GumpsParsing.ToShow[gumpID] = 1
					end
				elseif GumpData.Gumps[gumpID].Labels and GumpData.Gumps[gumpID].Labels[2] and GumpData.Gumps[gumpID].Labels[2].tid == 1080151 and Interface.ForceSpellTrigger and Interface.ForceSpellTrigger ~= 0 then
					GumpsParsing.ParsedGumps[gumpID] = "SpellTriggerMenu"
					local button = SpellsInfo and SpellsInfo.GetButtonIDST and SpellsInfo.GetButtonIDST(Interface.ForceSpellTrigger) or 0
					if button ~= 0 then
						GumpsParsing.PressButton(gumpID, Interface.ForceSpellTrigger)
						GumpsParsing.ToShow[gumpID] = 0
					else
						GumpsParsing.ToShow[gumpID] = 1
					end
				elseif GumpData.Gumps[gumpID].Labels and GumpData.Gumps[gumpID].Labels[2] and GumpData.Gumps[gumpID].Labels[2].tid == 1015234 and Interface.ForcePolymorph and Interface.ForcePolymorph ~= 0 then
					GumpsParsing.ParsedGumps[gumpID] = "PolymorphMenu"
					local num = Interface.ForcePolymorph + 1
					if num >= 12 then
						num = num + 2
					end
					GumpsParsing.PressButton(gumpID, num)
					GumpsParsing.ToShow[gumpID] = 0
				end
			end
		elseif PaperdollWindow and PaperdollWindow.IsInsuranceConfirmGump and PaperdollWindow.IsInsuranceConfirmGump(gumpID, data) then
			GumpsParsing.ParsedGumps[gumpID] = "InsuranceConfirmMenu"
			GumpsParsing.ToShow[gumpID] = 1
			if PaperdollWindow.OnInsuranceGumpArrived then
				local ok, hideIt = pcall(PaperdollWindow.OnInsuranceGumpArrived, gumpID, data, true)
				if ok and hideIt then
					GumpsParsing.ToShow[gumpID] = 0
				end
			end
		else
			GumpsParsing.ToShow[gumpID] = 1
			if Artemis and Artemis.VeteranReward and Artemis.VeteranReward.OnOtherGumpArrived then
				pcall(Artemis.VeteranReward.OnOtherGumpArrived, gumpID, GumpData.Gumps[gumpID])
			end
			if Artemis and Artemis.AnimalLore and Artemis.AnimalLore.OnOtherGumpArrived then
				pcall(Artemis.AnimalLore.OnOtherGumpArrived, gumpID, GumpData.Gumps[gumpID])
			end
			if Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.OnOtherGumpArrived then
				pcall(Artemis.TreasureHuntNavi.OnOtherGumpArrived, gumpID, GumpData.Gumps[gumpID])
			end
		end
	end
end

function GumpsParsing.ShowHide(timePassed)
	if not GumpData or not GumpData.Gumps then
		return
	end

	for gumpID, _ in pairs(GumpData.Gumps) do
		if GumpData.Gumps[gumpID].windowName and DoesWindowNameExist(GumpData.Gumps[gumpID].windowName) then
			if GumpsParsing.ToShow[gumpID] ~= nil then
				local showGump = GumpsParsing.ToShow[gumpID] == 1
				if showGump ~= WindowGetShowing(GumpData.Gumps[gumpID].windowName) then
					WindowSetShowing(GumpData.Gumps[gumpID].windowName, showGump)
				end
			end
		end
	end
end

function GumpsParsing.SOSGump(data)
	if not MapCommon or not data or not data.Labels then
		return
	end
	for _, labelData in pairs(data.Labels) do
		for i = 1, #GumpsParsing.SOSTids do
			if labelData.tid == GumpsParsing.SOSTids[i] then
				local sosText = ReplaceTokens(GetStringFromTid(labelData.tid), labelData.tidParms)
				local latVal, latDir, longVal, longDir = GumpsParsing.GetSOSCoords(labelData.tidParms[1])
				local x, y = MapCommon.ConvertToXYMinutes(latVal, longVal, latDir, longDir, 1, 1)
				local sosID = Interface.LastItem

				local TrammelButton = { textTid = 1012000, callback = function() GumpsParsing.CreateSOSWaypoint(sosID, 1, x, y) end }
				local FeluccaButton = { textTid = 1012001, callback = function() GumpsParsing.CreateSOSWaypoint(sosID, 0, x, y) end }
				local cancelButton  = { textTid = 3000091 }
				local body = sosText .. L"\n\n" .. GetStringFromTid(1079482) .. L"?"

				if DoesWindowNameExist("SoSDialog") then
					DestroyWindow("SoSDialog")
				end

				local DestroyConfirmWindow = {
					windowName = "SoS",
					titleTid   = 1041081,
					body       = body,
					buttons    = { TrammelButton, FeluccaButton, cancelButton }
				}
				UO_StandardDialog.CreateDialog(DestroyConfirmWindow)
				local w, _ = WindowGetDimensions("SoSDialog")
				WindowSetDimensions("SoSDialog", w, 350)
			end
		end
	end
end

function GumpsParsing.CreateSOSWaypoint(sosID, map, x, y)
	if Artemis and Artemis.TreasureHuntNavi and Artemis.TreasureHuntNavi.OnSOSCoordsParsed then
		pcall(Artemis.TreasureHuntNavi.OnSOSCoordsParsed, sosID, x, y, map)
	end
	if not MapCommon then return end
	local waypointID = UOCreateUserWaypoint(MapCommon.WaypointCustomType, x, y, map, L"Sunken Ship" .. L"_ICON_100010_SCALE_" .. 0.69)
	Interface.SOSWaypoints = Interface.SOSWaypoints or {}
	Interface.SOSWaypoints[sosID] = waypointID
	MapCommon.UpdateWaypoints(MapCommon.ActiveView)
end
