----------------------------------------------------------------
-- Artemis C++ Bridge: Right-Click ContextMenu
-- File: Bridge/ContextMenuBridge.lua
--
-- Lightweight, nil-safe implementation of ContextMenu for NPC,
-- player, and object right-click interactions.
----------------------------------------------------------------

ContextMenu = {}
ContextMenu.GREYEDOUT   = 0x01
ContextMenu.SECONDTIER  = 0x02
ContextMenu.HIGHLIGHTED = 0x04

ContextMenu.DefaultValues = {
	VendorBuy           = 110,
	VendorSell          = 111,
	OpenBankbox         = 120,
	PetGuard            = 130,
	PetFollow           = 131,
	PetKill             = 134,
	PetStay             = 135,
	PetStop             = 137,
	Tame                = 301,
	NPCTalk             = 303,
	CancelProtection    = 308,
	EnablePVPWarning    = 320,
	BodRequest          = 403,
	ViewQuestLog        = 404,
	CancelQuest         = 405,
	QuestConversation   = 406,
	InsuranceMenu       = 416,
	ToggleItemInsurance = 418,
	Bribe               = 419,
	OpenPaperdoll       = 520,
	ReleaseCoOwnership  = 602,
	LeaveHouse          = 604,
	UnpackTransferCrate = 622,
	LoadShuriken        = 701,
	QuestItem           = 801,
	AddPartyMember      = 810,
	RemovePartyMember   = 811,
	SiegeBless          = 820,
	LoyaltyRating       = 915,
	TitlesMenu          = 918,
	VoidPool            = 1010,
	AllowTrades         = 1013,
	RefuseTrades        = 1014,
}

ContextMenu.FONT_SCALE = 0.80
ContextMenu.ITEM_HEIGHT = 24
ContextMenu.WINDOW_WIDTH = 290
ContextMenu.SUBMENU_WIDTH = 240
ContextMenu.NumItemsCreated = 0
ContextMenu.NumSubItemsCreated = 0
ContextMenu.IsLuaDriven = false
ContextMenu.LuaCallback = nil
ContextMenu.LuaMenuItems = {}
ContextMenu.CurrentDisplayItems = {}
ContextMenu.ActiveSubMenuItems = {}
ContextMenu.HideMenuExpireAt = 0
ContextMenu.SilentSuppressCount = 0
ContextMenu.SilentSuppressOwnerId = 0
ContextMenu.PendingSilentProbe = nil
ContextMenu.PendingAppended = nil
ContextMenu.ActiveAppendedCallback = nil
ContextMenu.PendingAutoSelect = nil

Interface = Interface or {}
if not Interface.RenamePet then
	function Interface.RenamePet(mobileId)
		if not mobileId or mobileId == 0 or (IsMobile and not IsMobile(mobileId)) then
			return
		end
		if WindowData and WindowData.MobileName and not WindowData.MobileName[mobileId] then
			pcall(RegisterWindowData, WindowData.MobileName.Type, mobileId)
		end
		local mobNameW = (WindowData and WindowData.MobileName and WindowData.MobileName[mobileId] and WindowData.MobileName[mobileId].MobName) or L""
		if RenameWindow and RenameWindow.Create then
			RenameWindow.Create({
				text         = mobNameW,
				subtitle     = GetStringFromTid(1115558),
				title        = GetStringFromTid(1155270),
				callfunction = Interface.RenameComplete,
				id           = mobileId,
				maxChars     = 16,
			})
		end
	end

	function Interface.RenameComplete()
		if not RenameWindow or not WindowData or not WindowData.Pets then return end
		local mobileId = RenameWindow.id
		WindowData.Pets.RenameId = mobileId
		WindowData.Pets.Name = WStringToString(RenameWindow.TextEntered)
		BroadcastEvent(SystemData.Events.RENAME_MOBILE)
	end
end

function ContextMenu.OnFastTick()
	local now = (Interface and Interface.TimeSinceLogin) or 0
	-- BUG-571: Detect silent probe server reply (0xBF 0x14) directly when UOSA.exe C++ (0x004F0B8A)
	-- updates WindowData.ContextMenu.menuItems and resets hideMenu 1 -> 0 without firing ContextMenu.Show()
	local psp = ContextMenu.PendingSilentProbe
	if psp then
		local cm = WindowData and WindowData.ContextMenu
		if now <= (psp.expireAt or 0) then
			if cm and tonumber(cm.hideMenu) == 0 and tonumber(cm.objectId) == psp.ownerId
				and type(cm.menuItems) == "table" and #cm.menuItems > 0 then
				ContextMenu.PendingSilentProbe = nil
				local supCnt = tonumber(ContextMenu.SilentSuppressCount) or 0
				if supCnt > 0 then
					supCnt = supCnt - 1
					ContextMenu.SilentSuppressCount = supCnt
				end
				if supCnt <= 0 then
					ContextMenu.SilentSuppressOwnerId = 0
					ContextMenu.HideMenuExpireAt = 0
				end
				local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
				if pid > 0 and psp.ownerId == pid and Artemis and Artemis.AFK and Artemis.AFK.OnPlayerContextMenuUpdated then
					pcall(Artemis.AFK.OnPlayerContextMenuUpdated, cm.menuItems)
				end
			end
		else
			-- Timed out without server reply: clear probe without falsely marking READY
			ContextMenu.PendingSilentProbe = nil
		end
	end
	local pas = ContextMenu.PendingAutoSelect
	if pas and now >= (pas.expireAt or 0) then
		local onFail = pas.onFail
		ContextMenu.PendingAutoSelect = nil
		ContextMenu.SilentSuppressCount = 0
		ContextMenu.SilentSuppressOwnerId = 0
		ContextMenu.HideMenuExpireAt = 0
		if WindowData and WindowData.ContextMenu then
			WindowData.ContextMenu.hideMenu = 0
		end
		if type(onFail) == "function" then
			Artemis.SafeCall("ContextMenuAutoSelectTimeout", onFail)
		end
	end
	if (ContextMenu.HideMenuExpireAt or 0) > 0 and now > ContextMenu.HideMenuExpireAt and not ContextMenu.PendingAutoSelect then
		ContextMenu.SilentSuppressCount = 0
		ContextMenu.SilentSuppressOwnerId = 0
		ContextMenu.HideMenuExpireAt = 0
		if WindowData and WindowData.ContextMenu then
			WindowData.ContextMenu.hideMenu = 0
		end
	end
	if not ContextMenu.PendingAppended then return end
	local pa = ContextMenu.PendingAppended
	if pa.shown then
		if now > (pa.expireAt or 0) then
			ContextMenu.PendingAppended = nil
		end
		return
	end
	if pa.fallbackAt and now >= pa.fallbackAt then
		local fb = pa.fallbackFn
		ContextMenu.PendingAppended = nil
		if type(fb) == "function" and (not DoesWindowNameExist("ContextMenu") or not WindowGetShowing("ContextMenu")) then
			Artemis.SafeCall("ContextMenuFallback", fb)
		end
	elseif now > (pa.expireAt or 0) then
		ContextMenu.PendingAppended = nil
	end
end

function ContextMenu.Initialize()
	WindowSetAlpha("ContextMenuWindowBackground", 0.92)
	if not DoesWindowNameExist("ContextMenuSubMenu") then
		pcall(CreateWindow, "ContextMenuSubMenu", false)
	end
	if DoesWindowNameExist("ContextMenuSubMenuWindowBackground") then
		WindowSetAlpha("ContextMenuSubMenuWindowBackground", 0.94)
	end
	if Artemis and Artemis.Scheduler then
		Artemis.Scheduler.Register("ContextMenuFastTick", "fast", ContextMenu.OnFastTick)
	end
end

-- BUG-097: Counted silent server-menu suppression (prevents popup leaks under multi-request or high-RTT)
function ContextMenu.SuppressNextServerMenu(ownerId, ttlSec)
	local now = (Interface and Interface.TimeSinceLogin) or 0
	local ttl = tonumber(ttlSec) or 2.5
	ContextMenu.IsLuaDriven = false
	ContextMenu.PendingAppended = nil
	ContextMenu.SilentSuppressCount = (tonumber(ContextMenu.SilentSuppressCount) or 0) + 1
	ContextMenu.SilentSuppressOwnerId = tonumber(ownerId) or 0
	ContextMenu.HideMenuExpireAt = math.max(tonumber(ContextMenu.HideMenuExpireAt) or 0, now + ttl)
	if WindowData and WindowData.ContextMenu then
		WindowData.ContextMenu.hideMenu = 1
		if (tonumber(ownerId) or 0) > 0 then
			WindowData.ContextMenu.objectId = tonumber(ownerId)
		end
	end
end

function ContextMenu.RequestSilentProbe(ownerId, ttlSec)
	local id = tonumber(ownerId) or 0
	if id <= 0 or not RequestContextMenu then
		return false
	end
	local now = (Interface and Interface.TimeSinceLogin) or 0
	local ttl = tonumber(ttlSec) or 2.5
	local cm  = WindowData and WindowData.ContextMenu
	local prevItemsRef = cm and cm.menuItems or nil
	ContextMenu.SuppressNextServerMenu(id, ttl)
	ContextMenu.PendingSilentProbe = {
		ownerId      = id,
		prevItemsRef = prevItemsRef,
		sentAt       = now,
		expireAt     = now + ttl,
	}
	pcall(RequestContextMenu, id)
	return true
end

function ContextMenu.RequestContextAction(ownerId, actionId)
	if not ownerId or ownerId == 0 or not actionId then
		return
	end
	ContextMenu.SuppressNextServerMenu(ownerId, 2.5)
	-- IMPORTANT: UOSA.exe C++ RequestContextMenu (0x0052B060) strictly requires
	-- 1 argument (cmp edi, 1). Passing a 2nd argument (false) aborts in C++!
	RequestContextMenu(ownerId)
	if WindowData and WindowData.ContextMenu then
		WindowData.ContextMenu.objectId = ownerId
		WindowData.ContextMenu.returnCode = actionId
	end
	if tonumber(actionId) == 120 and ContainerWindow and ContainerWindow.NotifyBankOpenedSignal then
		ContainerWindow.NotifyBankOpenedSignal(2.5)
	end
	BroadcastEvent(SystemData.Events.CONTEXT_MENU_SELECTED)
end

-- BUG-027 / BUG-097 / BUG-407: Server-response-verified silent context menu auto-selection.
-- Requests 0xBF 0x13 and waits for 0xBF 0x14 (ContextMenu.Show) to submit the
-- item's real server returnCode; calls onFailCallback if missing/greyed/timed out.
-- Optional 6th arg extraOpts: { excludeKeywords = {...}, onMatched = function(code, dbgList) end }
function ContextMenu.RequestContextActionByTid(ownerId, targetTids, textKeywords, fallbackCode, onFailCallback, extraOpts)
	local id = tonumber(ownerId) or 0
	if id <= 0 or not RequestContextMenu then
		if type(onFailCallback) == "function" then
			Artemis.SafeCall("ContextMenuAutoSelectFail", onFailCallback)
		end
		return false
	end
	local now = (Interface and Interface.TimeSinceLogin) or 0
	local opts = (type(extraOpts) == "table") and extraOpts or nil
	ContextMenu.IsLuaDriven = false
	ContextMenu.PendingAppended = nil
	-- BUG-227: Clear any leftover silent suppression counts so server 0xBF 0x14 is captured cleanly by PendingAutoSelect
	ContextMenu.SilentSuppressCount = 0
	ContextMenu.SilentSuppressOwnerId = 0
	ContextMenu.PendingSilentProbe = nil
	ContextMenu.HideMenuExpireAt = math.max(tonumber(ContextMenu.HideMenuExpireAt) or 0, now + 2.5)
	ContextMenu.PendingAutoSelect = {
		ownerId         = id,
		tids            = targetTids,
		keywords        = textKeywords,
		excludeKeywords = opts and opts.excludeKeywords or nil,
		onMatched       = opts and opts.onMatched or nil,
		fallbackCode    = fallbackCode,
		onFail          = onFailCallback,
		expireAt        = now + 2.0,
	}
	if WindowData and WindowData.ContextMenu then
		WindowData.ContextMenu.hideMenu = 1
		WindowData.ContextMenu.objectId = id
	end
	-- BUG-510: Hide any already-visible ContextMenu before RequestContextMenu so UOSA always fires OnShown
	if DoesWindowNameExist("ContextMenuSubMenu") and WindowGetShowing("ContextMenuSubMenu") then
		WindowSetShowing("ContextMenuSubMenu", false)
	end
	if DoesWindowNameExist("ContextMenu") and WindowGetShowing("ContextMenu") then
		ContextMenu._SuppressHideClear = true
		WindowSetShowing("ContextMenu", false)
		ContextMenu._SuppressHideClear = false
	end
	RequestContextMenu(id)
	return true
end

-- Requests the UO Server's dynamic context menu (0xBF 0x13 -> 0xBF 0x14) for objectId,
-- and optionally appends an Artemis submenu/item at the bottom when the server menu opens.
function ContextMenu.RequestServerContextMenu(objectId, extraItem, extraCallback, fallbackFn)
	local id = tonumber(objectId) or 0
	if id <= 0 or not RequestContextMenu then
		if type(fallbackFn) == "function" then
			fallbackFn()
		end
		return
	end
	local now = (Interface and Interface.TimeSinceLogin) or 0
	if DoesWindowNameExist("ContextMenuSubMenu") then
		WindowSetShowing("ContextMenuSubMenu", false)
	end
	if DoesWindowNameExist("ContextMenu") and WindowGetShowing("ContextMenu") then
		WindowSetShowing("ContextMenu", false)
	end
	ContextMenu.IsLuaDriven = false
	ContextMenu.LuaMenuItems = {}
	ContextMenu.LuaCallback = nil
	ContextMenu.ActiveSubMenuItems = {}
	ContextMenu.SilentSuppressCount = 0
	ContextMenu.SilentSuppressOwnerId = 0
	ContextMenu.PendingSilentProbe = nil
	ContextMenu.HideMenuExpireAt = 0
	if WindowData and WindowData.ContextMenu then
		WindowData.ContextMenu.hideMenu = 0
		WindowData.ContextMenu.objectId = id
	end
	local isMob = (id == ((WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0))
		or (IsMobile and IsMobile(id))
	if extraItem or fallbackFn then
		ContextMenu.PendingAppended = {
			objectId      = id,
			expireAt      = now + 2.00,
			-- Never race against the server for Mobiles (players/NPCs/pets always return 0xBF 0x14 from the server).
			-- Only use fallback timer for non-mobile static/corpse objects that may not have a server context menu.
			fallbackAt    = (fallbackFn and not isMob) and (now + 0.45) or nil,
			extraItem     = extraItem,
			extraCallback = extraCallback,
			fallbackFn    = fallbackFn,
			shown         = false,
		}
	else
		ContextMenu.PendingAppended = nil
	end
	RequestContextMenu(id)
end

function ContextMenu.GetMenuItemData()
	if ContextMenu.IsLuaDriven == true then
		return ContextMenu.LuaMenuItems
	elseif WindowData and WindowData.ContextMenu ~= nil then
		return WindowData.ContextMenu.menuItems
	end
	return nil
end

function ContextMenu.Update(timePassed)
	ContextMenu.OnFastTick()
end

function ContextMenu.ExecuteMenuItem(returnCode, param)
	if returnCode ~= nil then
		if ContextMenu.IsLuaDriven == true then
			local cb = ContextMenu.LuaCallback
			ContextMenu.IsLuaDriven = false
			if type(cb) == "function" then
				Artemis.SafeCall("ContextMenuExecuteLua", cb, returnCode, param)
			end
		else
			local objId = WindowData and WindowData.ContextMenu and WindowData.ContextMenu.objectId
			if returnCode == 915 and PaperdollWindow then
				PaperdollWindow.SilentLoyaltyFetch = false
			end
			if returnCode == 919 and Interface and Interface.RenamePet then
				Interface.RenamePet(objId)
			elseif WindowData and WindowData.ContextMenu then
				if tonumber(returnCode) == 120 and ContainerWindow and ContainerWindow.NotifyBankOpenedSignal then
					ContainerWindow.NotifyBankOpenedSignal(2.5)
				end
				WindowData.ContextMenu.returnCode = returnCode
				BroadcastEvent(SystemData.Events.CONTEXT_MENU_SELECTED)
			end
		end
	end
	if DoesWindowNameExist("ContextMenuSubMenu") then
		WindowSetShowing("ContextMenuSubMenu", false)
	end
	WindowSetShowing("ContextMenu", false)
end

function ContextMenu.GetSubMenuTable(item)
	if not item then return nil end
	local sub = item.subMenu or item.subMenuOptions
	if type(sub) == "table" and #sub > 0 then
		return sub
	end
	return nil
end

function ContextMenu.ApplyEntrySwatch(btnName, item)
	local bdr = btnName .. "SwatchBorder"
	local sw  = btnName .. "Swatch"
	local col = item and item.swatchColor
	if type(col) == "table" and DoesWindowNameExist(sw) then
		if DoesWindowNameExist(bdr) then
			WindowSetTintColor(bdr, 226, 232, 240)
			WindowSetAlpha(bdr, 0.90)
			WindowSetShowing(bdr, true)
		end
		WindowSetTintColor(sw, tonumber(col.r) or 180, tonumber(col.g) or 190, tonumber(col.b) or 205)
		WindowSetAlpha(sw, 1.0)
		WindowSetShowing(sw, true)
	else
		if DoesWindowNameExist(bdr) then
			WindowSetShowing(bdr, false)
		end
		if DoesWindowNameExist(sw) then
			WindowSetShowing(sw, false)
		end
	end
end

function ContextMenu.ApplyEntryLeadIcon(btnName, item, symInfo)
	local iconWin = btnName .. "LeadIcon"
	if not DoesWindowNameExist(iconWin) then return end
	local loc = Artemis and Artemis.Locale
	local useSym = symInfo
	if not useSym and item and item.pressed == true and loc and loc._LeadSymByPrefix then
		useSym = loc._LeadSymByPrefix["✓"]
	end
	if useSym and useSym.tex then
		DynamicImageSetTexture(iconWin, useSym.tex, 0, 0)
		if DynamicImageSetTextureDimensions then
			DynamicImageSetTextureDimensions(iconWin, 32, 32)
		end
		local theme = (Artemis.Config and Artemis.Config.Theme) or {}
		local tc = (loc and loc.ResolveSymbolTint) and loc.ResolveSymbolTint(useSym, false, theme) or { r = 230, g = 240, b = 255 }
		WindowSetTintColor(iconWin, tc.r or 230, tc.g or 240, tc.b or 255)
		WindowSetAlpha(iconWin, 1.0)
		WindowSetShowing(iconWin, true)
	else
		WindowSetShowing(iconWin, false)
	end
end

function ContextMenu.ResolveEntryText(item)
	local text = L""
	local symInfo = nil
	local indentStr = ""
	local loc = Artemis and Artemis.Locale
	if item then
		local rawStr = item.text or item.str
		if rawStr then
			if type(rawStr) == "wstring" then
				local rec = loc and loc.LookupWStringLeadSymbol and loc.LookupWStringLeadSymbol(rawStr)
				if rec and rec.sym then
					symInfo   = rec.sym
					indentStr = rec.indent or ""
					text      = Artemis.W_Raw(rec.body or "")
				else
					local utf8s = Artemis.S and Artemis.S(rawStr) or ""
					if utf8s ~= "" and loc and loc.ExtractLeadingSymbol then
						local s2, body2, ind2 = loc.ExtractLeadingSymbol(utf8s, true)
						if s2 then
							symInfo   = s2
							indentStr = ind2 or ""
							if loc.GetLang and loc.GetLang() == "en" and loc.SanitizeEnglishText then
								body2 = loc.SanitizeEnglishText(body2)
							end
							text = Artemis.W_Raw(body2)
						else
							text = rawStr
						end
					else
						text = rawStr
					end
				end
			else
				if loc and loc.PrepareWidgetText then
					local s2, body2, ind2 = loc.PrepareWidgetText(tostring(rawStr), true)
					symInfo   = s2
					indentStr = ind2 or ""
					text      = Artemis.W_Raw(body2)
				else
					text = Artemis.W(rawStr)
				end
			end
		elseif item.tid then
			text = GetStringFromTid(item.tid) or L""
		end
	end
	if not text or type(text) ~= "wstring" then
		text = L""
	end
	local swatchPad = (item and type(item.swatchColor) == "table") and "   " or ""
	local hasLeadIcon = (symInfo ~= nil) or (item and item.pressed == true)
	if hasLeadIcon then
		text = Artemis.W_Raw("    " .. indentStr .. swatchPad) .. text
	else
		text = Artemis.W_Raw("  " .. indentStr .. swatchPad) .. text
	end
	if ContextMenu.GetSubMenuTable(item) then
		text = text .. Artemis.W_Raw("  >")
	end
	return text, symInfo
end

function ContextMenu.EstimateTextWidth(wstr, sc)
	sc = tonumber(sc) or 0.80
	if not wstr or type(wstr) ~= "wstring" then
		return 160
	end
	local len = wstring.len(wstr)
	local px = 0
	for i = 1, len do
		local code = wstring.byte(wstr, i) or 0
		if code > 127 then
			px = px + 18.0 * sc
		else
			px = px + 9.5 * sc
		end
	end
	return math.floor(px + 28)
end

function ContextMenu.Show()
	local now = (Interface and Interface.TimeSinceLogin) or 0
	if not ContextMenu.IsLuaDriven and ContextMenu.PendingAutoSelect then
		local pas = ContextMenu.PendingAutoSelect
		local cm = WindowData and WindowData.ContextMenu
		local cmObjId = cm and tonumber(cm.objectId) or 0
		if cmObjId == 0 or cmObjId == pas.ownerId then
			ContextMenu.PendingAutoSelect = nil
			ContextMenu.SilentSuppressCount = 0
			ContextMenu.SilentSuppressOwnerId = 0
			ContextMenu.HideMenuExpireAt = 0
			if cm then cm.hideMenu = 0 end

			-- BUG-227: Scan cm.menuItems BEFORE hiding ContextMenu so synchronous OnHidden -> ContextMenu.Hide() never wipes items!
			local items = (cm and cm.menuItems) or {}
			local matchedCode = nil
			local dbgItems = {}
			for i = 1, #items do
				local it = items[i]
				if it then
					local flags = tonumber(it.flags) or 0
					local isGrey = (math.floor(flags % 2) == 1)
					local tid = tonumber(it.tid) or 0
					local labelW = nil
					if tid > 0 and GetStringFromTid then
						labelW = GetStringFromTid(tid)
					end
					if (not labelW or labelW == L"") and it.text then
						labelW = it.text
					end
					local labelS = ""
					if labelW and labelW ~= L"" then
						labelS = (Artemis and Artemis.S and Artemis.S(labelW)) or WStringToString(labelW) or ""
					end
					dbgItems[#dbgItems + 1] = string.format("%s:%d:%s%s", tostring(it.returnCode), tid, labelS, isGrey and "(grey)" or "")
					if not isGrey and matchedCode == nil then
						local matched = false
						if pas.tids and tid > 0 and pas.tids[tid] then
							matched = true
						end
						if not matched and pas.keywords and #pas.keywords > 0 and labelS ~= "" then
							local low = string.lower(labelS)
							local excluded = false
							if pas.excludeKeywords and #pas.excludeKeywords > 0 then
								for ek = 1, #pas.excludeKeywords do
									local ex = pas.excludeKeywords[ek]
									if ex and ex ~= "" and (string.find(labelS, ex, 1, true) or string.find(low, string.lower(ex), 1, true)) then
										excluded = true
										break
									end
								end
							end
							if not excluded then
								for k = 1, #pas.keywords do
									local kw = pas.keywords[k]
									if kw and kw ~= "" and (string.find(labelS, kw, 1, true) or string.find(low, string.lower(kw), 1, true)) then
										matched = true
										break
									end
								end
							end
						end
						if not matched and pas.fallbackCode ~= nil and it.returnCode ~= nil and tonumber(it.returnCode) == tonumber(pas.fallbackCode) then
							matched = true
						end
						if matched and it.returnCode ~= nil then
							matchedCode = it.returnCode
						end
					end
				end
			end

			ContextMenu._SuppressHideClear = true
			if DoesWindowNameExist("ContextMenuSubMenu") then
				WindowSetShowing("ContextMenuSubMenu", false)
			end
			WindowSetShowing("ContextMenu", false)
			ContextMenu._SuppressHideClear = false

			if matchedCode ~= nil and cm then
				if type(pas.onMatched) == "function" then
					Artemis.SafeCall("ContextMenuAutoSelectMatched", pas.onMatched, matchedCode, dbgItems)
				end
				cm.objectId = pas.ownerId
				cm.returnCode = matchedCode
				BroadcastEvent(SystemData.Events.CONTEXT_MENU_SELECTED)
			elseif type(pas.onFail) == "function" then
				Artemis.SafeCall("ContextMenuAutoSelectFallback", pas.onFail, dbgItems)
			end
			return
		end
	end
	-- [BUG-485 / BUG-571] Notify AFKManager on any server-originated self context menu (0xBF 0x14) before silent suppression returns
	if not ContextMenu.IsLuaDriven then
		local cmSelf = WindowData and WindowData.ContextMenu
		local pid = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
		if pid > 0 and cmSelf and tonumber(cmSelf.objectId) == pid and type(cmSelf.menuItems) == "table" then
			ContextMenu.PendingSilentProbe = nil
			if Artemis and Artemis.AFK and Artemis.AFK.OnPlayerContextMenuUpdated then
				pcall(Artemis.AFK.OnPlayerContextMenuUpdated, cmSelf.menuItems)
			end
		end
	end
	local supCnt = tonumber(ContextMenu.SilentSuppressCount) or 0
	local hideFlag = (WindowData and WindowData.ContextMenu and WindowData.ContextMenu.hideMenu == 1)
	if not ContextMenu.IsLuaDriven and (supCnt > 0 or hideFlag) then
		if ContextMenu.HideMenuExpireAt and now <= ContextMenu.HideMenuExpireAt then
			if supCnt > 0 then
				supCnt = supCnt - 1
				ContextMenu.SilentSuppressCount = supCnt
			end
			if supCnt <= 0 then
				ContextMenu.SilentSuppressOwnerId = 0
				ContextMenu.HideMenuExpireAt = 0
				if WindowData and WindowData.ContextMenu then
					WindowData.ContextMenu.hideMenu = 0
				end
			end
			if DoesWindowNameExist("ContextMenuSubMenu") then
				WindowSetShowing("ContextMenuSubMenu", false)
			end
			WindowSetShowing("ContextMenu", false)
			return
		end
		ContextMenu.SilentSuppressCount = 0
		ContextMenu.SilentSuppressOwnerId = 0
		ContextMenu.HideMenuExpireAt = 0
		if WindowData and WindowData.ContextMenu then
			WindowData.ContextMenu.hideMenu = 0
		end
	end
	if DoesWindowNameExist("ContextMenuSubMenu") then
		WindowSetShowing("ContextMenuSubMenu", false)
	end
	ContextMenu.ActiveSubMenuItems = {}

	local displayItems = {}
	if ContextMenu.IsLuaDriven then
		local src = ContextMenu.LuaMenuItems or {}
		for i = 1, #src do
			displayItems[i] = src[i]
		end
	else
		local src = (WindowData and WindowData.ContextMenu and WindowData.ContextMenu.menuItems) or {}
		for i = 1, #src do
			displayItems[i] = src[i]
		end
		local pa = ContextMenu.PendingAppended
		if pa and now <= (pa.expireAt or 0) then
			pa.shown = true
			if pa.extraItem and #displayItems > 0 then
				ContextMenu.ActiveAppendedCallback = pa.extraCallback
				local extraCopy = {}
				for k, v in pairs(pa.extraItem) do
					extraCopy[k] = v
				end
				extraCopy.isAppendedLua = true
				table.insert(displayItems, extraCopy)
			end
			ContextMenu.PendingAppended = nil
		else
			ContextMenu.ActiveAppendedCallback = nil
		end

		-- Also append "✎ モンスター名を日本語登録..." when opening a server context menu on a non-player mobile
		local objId = (WindowData and WindowData.ContextMenu and tonumber(WindowData.ContextMenu.objectId)) or 0
		local playerId = (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
		if objId > 0 and objId ~= playerId and #displayItems > 0 then
			local isMob = (IsMobile == nil) or (IsMobile(objId) == true)
			local isPC = (Artemis and Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.IsPlayerCharacter
				and Artemis.MonsterNameReplacer.IsPlayerCharacter(objId, nil, false)) or false
			if isMob and not isPC then
				table.insert(displayItems, {
					text        = Artemis.W("✎ モンスター名を日本語登録..."),
					flags       = 0,
					returnCode  = 4915,
					param       = objId,
					isDirectMNR = true,
				})
			end
		end
	end
	ContextMenu.CurrentDisplayItems = displayItems

	local len = #displayItems
	if len == 0 then
		WindowSetShowing("ContextMenu", false)
		return
	end

	local sc = ContextMenu.FONT_SCALE or 0.80
	local rowH = ContextMenu.ITEM_HEIGHT
	local dynWidth = ContextMenu.WINDOW_WIDTH
	local resolvedTexts = {}
	local resolvedSyms  = {}

	for i = 1, len do
		local text, symInfo = ContextMenu.ResolveEntryText(displayItems[i])
		resolvedTexts[i] = text
		resolvedSyms[i]  = symInfo
		local needW = ContextMenu.EstimateTextWidth(text, sc)
		if needW > dynWidth then
			dynWidth = needW
		end
	end
	ContextMenu.CurrentMainWidth = dynWidth
	local rowW = dynWidth - 6

	for i = 1, len do
		local item = displayItems[i]
		local btnName = "ContextMenuItem" .. i
		if i > ContextMenu.NumItemsCreated then
			CreateWindowFromTemplate(btnName, "ContextMenuEntryDef", "ContextMenu")
			ContextMenu.NumItemsCreated = i
		end
		WindowClearAnchors(btnName)
		WindowAddAnchor(btnName, "topleft", "ContextMenu", "topleft", 3, 5 + (i - 1) * rowH)
		WindowSetDimensions(btnName, math.floor(rowW / sc + 0.5), math.floor(rowH / sc + 0.5))
		WindowSetScale(btnName, sc)

		ButtonSetText(btnName, resolvedTexts[i])
		ContextMenu.ApplyEntryLeadIcon(btnName, item, resolvedSyms[i])
		ContextMenu.ApplyEntrySwatch(btnName, item)

		local flags = (item and tonumber(item.flags)) or 0
		local disabled = (math.floor(flags % 2) == 1)
		ButtonSetDisabledFlag(btnName, disabled)
		ButtonSetPressedFlag(btnName, (item and item.pressed == true) or false)
		WindowSetId(btnName, i)
		WindowSetShowing(btnName, true)
	end

	for i = len + 1, ContextMenu.NumItemsCreated do
		WindowSetShowing("ContextMenuItem" .. i, false)
	end

	local totalH = (len * ContextMenu.ITEM_HEIGHT) + 10
	WindowSetDimensions("ContextMenu", dynWidth, totalH)

	local scale = InterfaceCore and InterfaceCore.scale or 1.0
	local cmWidth, cmHeight = WindowGetDimensions("ContextMenu")
	local posX = math.floor((SystemData.MousePosition.x / scale) + 0.5)
	local posY = math.floor((SystemData.MousePosition.y / scale) + 0.5)
	local screenW = math.floor((SystemData.screenResolution.x / scale) + 0.5)
	local screenH = math.floor((SystemData.screenResolution.y / scale) + 0.5)

	if posX + cmWidth > screenW then posX = math.max(0, posX - cmWidth) end
	if posY + cmHeight > screenH then posY = math.max(0, posY - cmHeight) end

	WindowClearAnchors("ContextMenu")
	WindowAddAnchor("ContextMenu", "topleft", "Root", "topleft", posX, posY)
end

function ContextMenu.ShowSubMenuForIndex(parentIdx)
	if not DoesWindowNameExist("ContextMenuSubMenu") then
		pcall(CreateWindow, "ContextMenuSubMenu", false)
	end
	if not DoesWindowNameExist("ContextMenuSubMenu") then return end

	local list = ContextMenu.CurrentDisplayItems or ContextMenu.LuaMenuItems
	local parentItem = list and list[parentIdx]
	local subItems = ContextMenu.GetSubMenuTable(parentItem)
	if not subItems then
		WindowSetShowing("ContextMenuSubMenu", false)
		ContextMenu.ActiveSubMenuItems = {}
		return
	end

	ContextMenu.ActiveSubMenuItems = subItems
	local len = #subItems
	local sc = ContextMenu.FONT_SCALE or 0.80
	local rowH = ContextMenu.ITEM_HEIGHT
	local dynSubW = 190
	local resolvedSubTexts = {}
	local resolvedSubSyms  = {}

	for i = 1, len do
		local text, symInfo = ContextMenu.ResolveEntryText(subItems[i])
		resolvedSubTexts[i] = text
		resolvedSubSyms[i]  = symInfo
		local needW = ContextMenu.EstimateTextWidth(text, sc)
		if needW > dynSubW then
			dynSubW = needW
		end
	end
	local rowW = dynSubW - 6

	for i = 1, len do
		local sItem = subItems[i]
		local btnName = "ContextMenuSubMenuItem" .. i
		if i > ContextMenu.NumSubItemsCreated then
			CreateWindowFromTemplate(btnName, "ContextMenuEntryDef", "ContextMenuSubMenu")
			ContextMenu.NumSubItemsCreated = i
		end
		WindowClearAnchors(btnName)
		WindowAddAnchor(btnName, "topleft", "ContextMenuSubMenu", "topleft", 3, 5 + (i - 1) * rowH)
		WindowSetDimensions(btnName, math.floor(rowW / sc + 0.5), math.floor(rowH / sc + 0.5))
		WindowSetScale(btnName, sc)

		ButtonSetText(btnName, resolvedSubTexts[i])
		ContextMenu.ApplyEntryLeadIcon(btnName, sItem, resolvedSubSyms[i])
		ContextMenu.ApplyEntrySwatch(btnName, sItem)

		local flags = (sItem and tonumber(sItem.flags)) or 0
		local disabled = (math.floor(flags % 2) == 1)
		ButtonSetDisabledFlag(btnName, disabled)
		ButtonSetPressedFlag(btnName, (sItem and sItem.pressed == true) or false)
		WindowSetId(btnName, 1000 + i)
		WindowSetShowing(btnName, true)
	end

	for i = len + 1, ContextMenu.NumSubItemsCreated do
		WindowSetShowing("ContextMenuSubMenuItem" .. i, false)
	end

	local totalH = (len * ContextMenu.ITEM_HEIGHT) + 10
	WindowSetDimensions("ContextMenuSubMenu", dynSubW, totalH)

	local scale = InterfaceCore and InterfaceCore.scale or 1.0
	local screenW = math.floor((SystemData.screenResolution.x / scale) + 0.5)
	local screenH = math.floor((SystemData.screenResolution.y / scale) + 0.5)
	local px, py = WindowGetScreenPosition("ContextMenu")
	px = math.floor((px / scale) + 0.5)
	py = math.floor((py / scale) + 0.5) + ((parentIdx - 1) * ContextMenu.ITEM_HEIGHT)

	local mainW = ContextMenu.CurrentMainWidth or ContextMenu.WINDOW_WIDTH
	local subX = px + mainW - 2
	if subX + dynSubW > screenW then
		subX = math.max(0, px - dynSubW + 2)
	end
	local subY = py
	if subY + totalH > screenH then
		subY = math.max(0, screenH - totalH)
	end

	WindowClearAnchors("ContextMenuSubMenu")
	WindowAddAnchor("ContextMenuSubMenu", "topleft", "Root", "topleft", subX, subY)
	WindowSetShowing("ContextMenuSubMenu", true)
end

function ContextMenu.Hide()
	if DoesWindowNameExist("ContextMenuSubMenu") then
		WindowSetShowing("ContextMenuSubMenu", false)
	end
	if ContextMenu._SuppressHideClear then
		return
	end
	ContextMenu.ActiveSubMenuItems = {}
	ContextMenu.CurrentDisplayItems = {}
	ContextMenu.IsLuaDriven = false
	ContextMenu.LuaMenuItems = {}
	ContextMenu.ActiveAppendedCallback = nil
	-- BUG-227: Do NOT wipe C++-managed WindowData.ContextMenu.menuItems on hide (matches Default UI)
end

function ContextMenu.CleanUp()
	if DoesWindowNameExist("ContextMenuSubMenu") then
		WindowSetShowing("ContextMenuSubMenu", false)
	end
	ContextMenu.PendingDeferredLuaMenu = nil
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister then
		Artemis.Scheduler.Unregister("ContextMenuDeferredOpen")
	end
	ContextMenu.ActiveSubMenuItems = {}
	ContextMenu.CurrentDisplayItems = {}
	ContextMenu.PendingAppended = nil
	ContextMenu.ActiveAppendedCallback = nil
	ContextMenu.IsLuaDriven = false
	ContextMenu.LuaMenuItems = {}
	ContextMenu.LuaCallback = nil
end

function ContextMenu.CreateLuaContextMenuItem(tid, flags, returnCode, param, pressed, subMenu, subMenuDelay)
	ContextMenu.LuaMenuItems = ContextMenu.LuaMenuItems or {}
	table.insert(ContextMenu.LuaMenuItems, {
		tid          = tid,
		flags        = flags or 0,
		returnCode   = returnCode,
		param        = param,
		pressed      = (pressed == true),
		subMenu      = subMenu,
		subMenuDelay = subMenuDelay,
	})
end

function ContextMenu.CreateLuaContextMenuItemWithString(str, flags, returnCode, param, pressed, subMenu, subMenuDelay, swatchColor)
	ContextMenu.LuaMenuItems = ContextMenu.LuaMenuItems or {}
	table.insert(ContextMenu.LuaMenuItems, {
		text         = str,
		flags        = flags or 0,
		returnCode   = returnCode,
		param        = param,
		pressed      = (pressed == true),
		subMenu      = subMenu,
		subMenuDelay = subMenuDelay,
		swatchColor  = swatchColor,
	})
end

function ContextMenu._OpenSnapshotNow(itemsSnapshot, callback)
	ContextMenu.PendingAppended = nil
	ContextMenu.ActiveAppendedCallback = nil
	ContextMenu.IsLuaDriven = true
	ContextMenu.LuaMenuItems = itemsSnapshot or {}
	ContextMenu.LuaCallback = callback
	if WindowData and WindowData.ContextMenu then
		WindowData.ContextMenu.hideMenu = 0
	end
	if not DoesWindowNameExist("ContextMenu") then
		pcall(CreateWindow, "ContextMenu", false)
	end
	if DoesWindowNameExist("ContextMenu") then
		ContextMenu._SuppressHideClear = true
		WindowSetShowing("ContextMenu", false)
		ContextMenu._SuppressHideClear = false
		WindowSetShowing("ContextMenu", true)
	end
end

function ContextMenu.OnDeferredOpenTick()
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister then
		Artemis.Scheduler.Unregister("ContextMenuDeferredOpen")
	end
	local pending = ContextMenu.PendingDeferredLuaMenu
	ContextMenu.PendingDeferredLuaMenu = nil
	if not pending then
		return
	end
	ContextMenu._OpenSnapshotNow(pending.items, pending.callback)
end

function ContextMenu.ActivateLuaContextMenu(callback)
	local snapshot = {}
	if type(ContextMenu.LuaMenuItems) == "table" then
		for i = 1, #ContextMenu.LuaMenuItems do
			snapshot[i] = ContextMenu.LuaMenuItems[i]
		end
	end
	-- Defer opening by 1 frame when Scheduler is active so UOSA C++ post-WM_LBUTTONUP
	-- outside-click dismissal does not immediately close menus opened from left-click buttons.
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Register then
		if DoesWindowNameExist("ContextMenu") and WindowGetShowing("ContextMenu") then
			ContextMenu._SuppressHideClear = true
			WindowSetShowing("ContextMenu", false)
			ContextMenu._SuppressHideClear = false
		end
		ContextMenu.PendingDeferredLuaMenu = {
			items    = snapshot,
			callback = callback,
		}
		Artemis.Scheduler.Register("ContextMenuDeferredOpen", "frame", ContextMenu.OnDeferredOpenTick)
		return
	end
	ContextMenu._OpenSnapshotNow(snapshot, callback)
end

function ContextMenu.MenuItemLButtonUp()
	local this = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not this then return end
	local idx = WindowGetId(this)
	if not idx then return end

	if idx > 1000 then
		local subIdx = idx - 1000
		local sItem = ContextMenu.ActiveSubMenuItems and ContextMenu.ActiveSubMenuItems[subIdx]
		if sItem and math.floor(((tonumber(sItem.flags) or 0) % 2)) == 1 then
			return
		end
		local cb = ContextMenu.IsLuaDriven and ContextMenu.LuaCallback or ContextMenu.ActiveAppendedCallback
		if DoesWindowNameExist("ContextMenuSubMenu") then
			WindowSetShowing("ContextMenuSubMenu", false)
		end
		WindowSetShowing("ContextMenu", false)
		if sItem and type(cb) == "function" then
			Artemis.SafeCall("ContextMenuSubCallback", cb, sItem.returnCode, sItem.param)
		end
		return
	end

	local list = ContextMenu.CurrentDisplayItems or (ContextMenu.IsLuaDriven and ContextMenu.LuaMenuItems) or (WindowData and WindowData.ContextMenu and WindowData.ContextMenu.menuItems) or {}
	local item = list[idx]
	if not item then
		WindowSetShowing("ContextMenu", false)
		return
	end

	-- Ignore clicks on greyed-out / disabled entries
	if math.floor(((tonumber(item.flags) or 0) % 2)) == 1 then
		return
	end

	if ContextMenu.GetSubMenuTable(item) then
		ContextMenu.ShowSubMenuForIndex(idx)
		return
	end

	if item.isDirectMNR or item.returnCode == 4915 then
		local mId = tonumber(item.param) or (WindowData and WindowData.ContextMenu and tonumber(WindowData.ContextMenu.objectId)) or 0
		if DoesWindowNameExist("ContextMenuSubMenu") then
			WindowSetShowing("ContextMenuSubMenu", false)
		end
		WindowSetShowing("ContextMenu", false)
		if mId > 0 and Artemis and Artemis.MonsterNameReplacer and Artemis.MonsterNameReplacer.OpenRegisterDialogForObject then
			Artemis.SafeCall("ContextMenuOpenMNR", Artemis.MonsterNameReplacer.OpenRegisterDialogForObject, mId)
		end
		return
	end

	if ContextMenu.IsLuaDriven or item.isAppendedLua then
		local cb = ContextMenu.IsLuaDriven and ContextMenu.LuaCallback or ContextMenu.ActiveAppendedCallback
		if DoesWindowNameExist("ContextMenuSubMenu") then
			WindowSetShowing("ContextMenuSubMenu", false)
		end
		WindowSetShowing("ContextMenu", false)
		if type(cb) == "function" then
			Artemis.SafeCall("ContextMenuCallback", cb, item.returnCode, item.param)
		end
	else
		local retCode = item.returnCode
		local objId = WindowData and WindowData.ContextMenu and WindowData.ContextMenu.objectId
		if retCode == 915 and PaperdollWindow then
			PaperdollWindow.SilentLoyaltyFetch = false
		end
		if retCode == 919 and Interface and Interface.RenamePet then
			Interface.RenamePet(objId)
		elseif WindowData and WindowData.ContextMenu and retCode then
			-- Notify PetWindow when user selects "Release / リリース" (tid 3006118 / code 138) on a pet
			if objId and tonumber(objId) and tonumber(objId) > 0 and PetWindow and PetWindow.OnPetReleaseRequested then
				local itemTid = tonumber(item.tid) or 0
				local itemTxt = ""
				if type(item.str) == "wstring" and item.str ~= L"" then
					itemTxt = (Artemis and Artemis.S and Artemis.S(item.str)) or WStringToString(item.str) or ""
				elseif itemTid > 0 and GetStringFromTid then
					local tw = GetStringFromTid(itemTid)
					if tw and tw ~= L"" then
						itemTxt = (Artemis and Artemis.S and Artemis.S(tw)) or WStringToString(tw) or ""
					end
				end
				local lowTxt = string.lower(itemTxt)
				if itemTid == 3006118 or retCode == 138
					or string.find(itemTxt, "解放", 1, true)
					or string.find(itemTxt, "リリース", 1, true)
					or string.find(itemTxt, "野生に返", 1, true)
					or string.find(lowTxt, "release", 1, true) then
					pcall(PetWindow.OnPetReleaseRequested, tonumber(objId))
				end
			end
			if tonumber(retCode) == 120 and ContainerWindow and ContainerWindow.NotifyBankOpenedSignal then
				ContainerWindow.NotifyBankOpenedSignal(2.5)
			end
			WindowData.ContextMenu.returnCode = retCode
			BroadcastEvent(SystemData.Events.CONTEXT_MENU_SELECTED)
			if retCode == 1016 and Artemis and Artemis.VendorSearch then
				if Artemis.VendorSearch.OnVendorSearchContextTrigger then
					pcall(Artemis.VendorSearch.OnVendorSearchContextTrigger)
				elseif Artemis.VendorSearch.OpenSearchStudio then
					pcall(Artemis.VendorSearch.OpenSearchStudio)
				end
			end
		end
		if DoesWindowNameExist("ContextMenuSubMenu") then
			WindowSetShowing("ContextMenuSubMenu", false)
		end
		WindowSetShowing("ContextMenu", false)
	end
end

function ContextMenu.MenuItemLButtonDown()
end

function ContextMenu.MenuItemMouseOver()
	local this = SystemData.ActiveWindow and SystemData.ActiveWindow.name
	if not this then return end
	local idx = WindowGetId(this)
	if idx and idx >= 1 and idx <= 1000 then
		local list = ContextMenu.CurrentDisplayItems or (ContextMenu.IsLuaDriven and ContextMenu.LuaMenuItems) or {}
		local item = list[idx]
		if ContextMenu.GetSubMenuTable(item) then
			ContextMenu.ShowSubMenuForIndex(idx)
		elseif DoesWindowNameExist("ContextMenuSubMenu") then
			WindowSetShowing("ContextMenuSubMenu", false)
		end
	end
end

function ContextMenu.MenuItemMouseLeave()
end
