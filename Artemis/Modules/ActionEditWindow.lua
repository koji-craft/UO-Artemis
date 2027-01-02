----------------------------------------------------------------
-- UO_Artemis: ActionEditWindow.lua
-- Lazy Flat-Dark Action Parameter Editor & Legacy Macro Shim
--
-- Replaces Default UI Source/ActionEditWindow.lua/.xml AND eliminates
-- redundant loading/spawning of MacroWindow, MacroEditWindow, and
-- MacroPickerWindow (saving 9 hidden windows + 38 child slots + CSV
-- load at login).
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.ActionEditor = {}
local AE = Artemis.ActionEditor

-- Clean module-level table resets (GEMINI.md Rule 6)
ActionEditWindow  = {}
MacroWindow       = {}
MacroEditWindow   = {}
MacroPickerWindow = {}

local function W(str)
	if Artemis and Artemis.W then
		return Artemis.W(str)
	end
	if type(str) == "wstring" then
		return str
	end
	return StringToWString(tostring(str or ""))
end

local function SanitizeSingleLine(str)
	if ActionsWindow and ActionsWindow.SanitizeSingleLineUtf8 then
		return ActionsWindow.SanitizeSingleLineUtf8(str)
	end
	local s = tostring(str or "")
	if s == "" then return "" end
	s = string.gsub(s, "<[bB][rR]%s*/?>", " ")
	s = string.gsub(s, "<[pP]%s*/?>", " ")
	s = string.gsub(s, "<[^>]+>", "")
	s = string.gsub(s, "\226\128\168", " ")
	s = string.gsub(s, "\226\128\169", " ")
	s = string.gsub(s, "[\r\n\t]+", " ")
	s = string.gsub(s, "%s+", " ")
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	return s
end

local function SetSingleLineLabel(lblName, text, maxW, maxScale, minScale)
	local clean = SanitizeSingleLine(text)
	if DoesWindowNameExist(lblName) and LabelSetWordWrap then
		pcall(LabelSetWordWrap, lblName, false)
	end
	local UI = Artemis and Artemis.UI
	if UI and UI.FitTextToWidth and DoesWindowNameExist(lblName) then
		UI.FitTextToWidth(lblName, clean, maxW or 440, maxScale or 0.74, minScale or 0.56)
	elseif UI and UI.SetText then
		UI.SetText(lblName, clean)
	end
end

local function AcquireObjInfo(objectId)
	local oid = tonumber(objectId) or 0
	if oid <= 0 then return end
	if Artemis and Artemis.DataStore and Artemis.DataStore.Acquire then
		Artemis.DataStore:Acquire("ObjectInfo", oid, "ActionEditWindow")
	elseif RegisterWindowData and WindowData and WindowData.ObjectInfo then
		pcall(RegisterWindowData, WindowData.ObjectInfo.Type, oid)
	end
end

local function ReleaseObjInfo(objectId)
	local oid = tonumber(objectId) or 0
	if oid <= 0 then return end
	if Artemis and Artemis.DataStore and Artemis.DataStore.Release then
		Artemis.DataStore:Release("ObjectInfo", oid, "ActionEditWindow")
	elseif UnregisterWindowData and WindowData and WindowData.ObjectInfo then
		if not (PaperdollWindow and PaperdollWindow.RegisteredSlotObjects and PaperdollWindow.RegisteredSlotObjects[oid])
			and not (HotbarSystem and HotbarSystem.ObjectSlots and HotbarSystem.ObjectSlots[oid])
			and not (Interface and Interface.BackPackItems and Interface.BackPackItems[oid]) then
			pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, oid)
		end
	end
end

----------------------------------------------------------------
-- 1. Lightweight Legacy Compatibility Shims (Zero Window Spawns)
----------------------------------------------------------------
MacroWindow.TID_MACRO                     = 3000394
MacroWindow.TID_MACROS                    = 3000172
MacroWindow.TID_NOMACRO                   = 1078292
MacroWindow.TID_MACROCOLON                = 1094841
MacroWindow.TID_CREATE                    = 1077830
MacroWindow.TID_DESTROY_MACRO             = 1078351
MacroWindow.TID_NO_KEYBINDING             = 1078509
MacroWindow.TID_BINDING_CONFLICT_TITLE    = 1079169
MacroWindow.TID_BINDING_CONFLICT_BODY     = 1079170
MacroWindow.TID_BINDING_CONFLICT_QUESTION = 1094839
MacroWindow.TID_YES                       = 1049717
MacroWindow.TID_NO                        = 1049718

function MacroWindow.GetItemWindowName(index)
	return "MacroScrollWindowScrollChildItem" .. tostring(index or 1)
end

function MacroWindow.IsInternalRunnerMacro(macroIndex)
	local barId = SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID or 1000
	local nameW = UserActionMacroGetName and UserActionMacroGetName(barId, macroIndex)
	if not nameW or nameW == L"" then return false end
	if nameW == L"AttackAll_Auto" or nameW == L"ArcaneEquip_Auto" or nameW == L"WWA_Auto"
		or nameW == L"NinjaRange_Auto" or nameW == L"Fukiya_Auto" or nameW == L"ShurikenBelt_Auto"
		or nameW == L"BandageSelf_Auto" or nameW == L"BandageTarget_Auto"
		or wstring.find(nameW, L"^__Artemis") or wstring.find(nameW, L"^SmartTarget_") then
		return true
	end
	return false
end

function MacroWindow.OnShown()
	if Artemis and Artemis.MacroStudio and Artemis.MacroStudio.ShowWindow then
		Artemis.MacroStudio.ShowWindow()
	end
end

function MacroWindow.DisplayMacroList()
	if Artemis and Artemis.MacroStudio and Artemis.MacroStudio.RefreshUI then
		local wn = Artemis.MacroStudio.WindowName or "ArtemisMacroWindow"
		if DoesWindowNameExist(wn) and WindowGetShowing(wn) then
			Artemis.MacroStudio.RefreshUI()
		end
	end
end

MacroEditWindow.TID_EDIT_MACRO                           = 1111854
MacroEditWindow.TID_REPEAT                               = 1079431
MacroEditWindow.TID_REPEAT_TIMES                         = 1079432
MacroEditWindow.TID_MACRO_ICON_TOOLTIP                   = 1078507
MacroEditWindow.TID_MACRO_DRAG_TOOLTIP                   = 1078508
MacroEditWindow.TID_MACRO_DRAG_EQUIP_TOOLTIP             = 1078617
MacroEditWindow.TID_MACRO_DRAG_TARGET_BY_RESOURCE_TOOLTIP = 1079429

function MacroEditWindow.UpdateMacroActionList(editWindow, hotbarId, itemIndex)
	if Artemis and Artemis.MacroStudio and Artemis.MacroStudio.OnExternalStepUpdated then
		Artemis.MacroStudio.OnExternalStepUpdated(hotbarId, itemIndex)
	end
end

function MacroEditWindow.UpdateMacroEdit(editWindow, hotbarId, itemIndex)
	if Artemis and Artemis.MacroStudio and Artemis.MacroStudio.OpenMacroByIndex then
		Artemis.MacroStudio.OpenMacroByIndex(itemIndex)
	end
end

MacroPickerWindow.numMacrosPerRow = 4
MacroPickerWindow.MacroSelected = nil
function MacroPickerWindow.DrawMacroTable() end
function MacroPickerWindow.SetNumMacrosPerRow(n) MacroPickerWindow.numMacrosPerRow = n end
function MacroPickerWindow.SetAfterMacroSelectionFunction(fn) MacroPickerWindow.MacroSelected = fn end

MacroPickerWindow.MacroIcons = {
	0, 620,
	1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15,
	16, 17, 18, 19, 20, 21, 22, 23, 24, 25, 26, 27, 28,
	29, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40, 41,
	42, 43, 44, 45, 46, 47, 48, 49, 50, 51, 52, 53, 54,
	55, 56, 57, 58, 59, 60, 61, 62, 63, 64,
	101, 102, 103, 104, 105, 106, 107, 108, 109, 110,
	111, 112, 113, 114, 115, 116, 117,
	201, 202, 203, 204, 205, 206, 207, 208, 209, 210,
	401, 402, 403, 404, 405, 406,
	501, 502, 503, 504, 505, 506, 507, 508,
	601, 602, 603, 604, 605, 606, 607, 608, 609, 610,
	611, 612, 613, 614, 615, 616,
	678, 679, 680, 681, 682, 683, 684, 685, 686, 687,
	688, 689, 690, 691, 692, 693,
	1001, 1002, 1003, 1004, 1005, 1006, 1007, 1008, 1009,
	1010, 1011, 1012, 1013, 1014, 1015, 1016, 1017, 1018,
	1019, 1020, 1021, 1022, 1023, 1024, 1025, 1026, 1027,
	1028, 1029, 1030, 1031,
	2001, 2002, 2003, 2004, 2005, 2006, 2007, 2008, 2009,
	2010, 2011, 2012, 2013, 2014, 2015, 2016, 2017, 2018,
	2019, 2020, 2021, 2022, 2023, 2024, 2025, 2026, 2027,
	2028, 2029, 2030, 2031, 2032, 2033, 2034, 2035, 2036,
	2037, 2038, 2039, 2040, 2041, 2042, 2043, 2044, 2045,
	2046, 2047, 2048, 2049, 2050, 2051, 2052, 2053, 2054,
	2055, 2056, 2057, 2058,
	1701, 1702, 1703, 1704, 1705, 1706,
	3001, 3002, 3003, 3004, 3011, 3012, 3013, 3014,
	3015, 3016, 3021, 3022, 3023, 3024, 3025,
	700, 701, 702, 703, 704, 705, 706, 707,
	622, 624, 631, 632, 638, 639, 713, 714, 715,
	855002, 855003, 855005, 855008, 855011, 855014,
	855015, 855016, 855017, 855018, 855019, 855020,
	855022, 855023, 855028, 855030,
	662, 663, 664, 665, 667, 668, 669, 670, 672, 673,
	674, 694, 695, 709, 710, 711, 712, 855025, 855026,
	855027,
	650, 651, 652, 653, 654, 655, 656, 657, 658, 659,
	660, 661, 855012, 855013, 855021, 855029,
	635, 795, 796, 860001, 860002, 860003, 860004,
	860005, 860006, 860007, 860008, 860009, 860010,
	860011, 860012, 860013, 860014, 860016,
	618, 643, 644, 645, 771, 772, 797, 799,
	646, 647, 648, 649, 708, 770, 775, 776, 777, 778,
	779, 780, 781, 782, 783, 784, 785, 786, 787, 788,
	865000, 865001, 865002, 865003, 865004, 865005,
	870000, 870001, 870002, 870003, 870004,
	870050, 870051, 870052, 870053, 870054,
	870100, 870101, 870102, 870103, 870104,
	870150, 870151, 870152, 870153, 870154,
	870200, 870201, 870202, 870203, 870204, 870205, 870206,
	870207, 870208, 870209, 870210, 870211, 870212, 870213,
	870214,
	798, 870300, 870301, 870302, 870303, 870304, 870305, 870306,
	870307, 870308, 870309, 870310, 870311,
	870400, 870401, 870402, 870403, 870404, 870405, 870406, 870407,
	870408,
	625, 637, 792, 875000, 875001, 875002, 875003, 875004, 875005,
	875006, 875007, 875008, 875009, 875010, 875011, 875012, 875013,
	875014, 875015, 875016, 875017, 875018, 875019, 875020, 875021,
	875022, 875023, 875024, 875025, 875026, 875027, 875028, 875029,
	875030, 875031, 875032, 875033, 875034, 875035, 875036,
	619, 623, 641, 718, 724, 729, 730, 731, 732, 789, 790, 791,
	875100, 875101, 875102, 875103, 875104, 875105, 875106, 875107,
	875109, 875110, 875111, 875112, 875113, 875114, 875115,
	875116, 875117, 875118, 875119, 875120, 875121, 875122, 875123,
	875124,
	875200, 875201, 875202, 875203, 875204, 875205, 875206,
	875250, 875251, 875252, 875253, 875254, 875255, 875256, 875257,
	875258, 875259, 875260, 875261, 875262, 875263, 875264, 875265,
	875266, 875267, 875268, 875269,
	875300, 875301, 875302, 875303, 875304, 875305, 875306, 875307,
	875308, 875309, 875310,
	875350, 875351, 875352, 875353, 875354, 875355, 875356,
	875400, 875401, 875402, 875403, 875404, 875405, 875406, 875407,
	875408, 875409, 875410, 875411, 875412, 875413, 875414, 875415,
	875416, 875417,
	875450, 875451, 875452, 875453, 875454, 875455, 875456, 875457,
	875458, 875459, 875460,
	875500, 875501, 875502, 875503, 875504, 875505, 875506, 875507,
	875508, 875509, 875510, 875511, 875512, 875513, 875514,
	617, 629, 640, 677, 793, 794, 875600,
	675, 676, 773, 774,
	633, 719, 200200, 200201, 200202, 200203, 200204, 200205, 200206,
	200207, 200208, 200209, 200210, 200211, 200212, 200213, 200214,
	200215, 200216, 200217, 200218, 200219, 200220, 200221, 200222,
	200223,
	200100, 200101, 200102, 200103, 200104, 200105, 200106,
	200150, 200151, 200152, 200153, 200154, 200155, 200156,
	200157, 200158,
	856000, 856001, 856002, 856003, 856004, 856005, 856006, 856007,
	856008, 856009, 856010, 856011, 856012, 856013, 856014, 856015,
	856016, 856017, 856018,
	856100, 856101, 856102, 856103, 856104, 856105, 856106, 856107,
	856108, 856109, 856110, 856111, 856112, 856113, 856114, 856115,
	856116, 856117, 856118, 856119, 856120, 856121, 856122, 856123,
	856124, 856125, 856126, 856127, 856128, 856129, 856130, 856131,
	856132, 856133, 856134, 856135, 856136, 856137, 856138, 856139,
	856140,
	857400, 857401, 857402, 857403, 857404, 857405, 857406, 857407,
	857408, 857409, 857410, 857411, 857412, 857413, 857414, 857415,
	857416, 857417, 857418, 857419, 857420, 857421, 857422, 857423,
	857424, 857425, 857426, 857427, 857428, 857429,
	890085, 890087, 890088, 890089, 890090, 890091, 890092, 890093, 890095, 890096, 890097, 890098, 890099, 890100, 890105, 890106,
}

----------------------------------------------------------------
-- 2. ActionEditWindow Data Tables & Constants
----------------------------------------------------------------
AE.WIN = "ArtemisActionEditWindow"
AE.MAX_EQUIP_SLOTS = 20
AE.DELAY_PRESETS   = { 0.2, 0.5, 1.0, 1.5, 2.0, 3.0, 5.0 }
AE.ResourceCsvLoaded = false

ActionEditWindow.CurEditItem         = nil
ActionEditWindow.CurEditMacroItem    = nil
ActionEditWindow.CurRequestInfoItem  = nil
ActionEditWindow.CurActionId         = nil
ActionEditWindow.TID_OK              = 3000093
ActionEditWindow.TID_ADDEQUIPPED     = 1114891
ActionEditWindow.RESOURCE_TID        = 1079438
ActionEditWindow.Equip = {
	NumItemsCreated   = 0,
	RegisteredObjects = {},
}
ActionEditWindow.UnEquip = {
	Slots    = {},
	selected = {},
}
ActionEditWindow.ResourceRegisteredObject = 0

AE.SLOT_DEFS = {
	{ key = "EQPOS_HEAD",       fallback = 6,  label = "頭 (Head)",      tex = "slot_1" },
	{ key = "EQPOS_NECK",       fallback = 10, label = "首 (Neck)",      tex = "slot_2" },
	{ key = "EQPOS_ARMS",       fallback = 19, label = "腕 (Arms)",      tex = "slot_3" },
	{ key = "EQPOS_RIGHTHAND",  fallback = 1,  label = "右手 (R-Hand)",  tex = "slot_4" },
	{ key = "EQPOS_FINGER1",    fallback = 8,  label = "指輪 (Ring)",    tex = "slot_5" },
	{ key = "EQPOS_LEGS",       fallback = 4,  label = "脚 (Legs)",      tex = "slot_6" },
	{ key = "EQPOS_EARS",       fallback = 18, label = "耳 (Ears)",      tex = "slot_7" },
	{ key = "EQPOS_CHEST",      fallback = 13, label = "胴鎧 (Tunic)",   tex = "slot_8" },
	{ key = "EQPOS_LWRIST",     fallback = 14, label = "手首 (Brace)",   tex = "slot_9" },
	{ key = "EQPOS_LEFTHAND",   fallback = 2,  label = "左手 (L-Hand)",  tex = "slot_10" },
	{ key = "EQPOS_HANDS",      fallback = 7,  label = "小手 (Gloves)",  tex = "slot_11" },
	{ key = "EQPOS_TALISMAN",   fallback = 9,  label = "タリスマン",      tex = "slot_12_edit" },
	{ key = "EQPOS_FEET",       fallback = 3,  label = "足 (Shoes)",     tex = "slot_13" },
	{ key = "EQPOS_TORSO",      fallback = 5,  label = "シャツ (Shirt)", tex = "slot_14" },
	{ key = "EQPOS_WAIST",      fallback = 12, label = "腰 (Apron)",     tex = "slot_15" },
	{ key = "EQPOS_ABOVECHEST", fallback = 17, label = "胸当 (Sash)",    tex = "slot_16" },
	{ key = "EQPOS_CAPE",       fallback = 20, label = "背中 (Cloak)",   tex = "slot_17" },
	{ key = "EQPOS_DRESS",      fallback = 22, label = "ローブ (Robe)",  tex = "slot_18" },
	{ key = "EQPOS_SKIRT",      fallback = 23, label = "スカート",        tex = "slot_19" },
}

local function RebuildSlotTable()
	ActionEditWindow.UnEquip.Slots = {}
	for i, def in ipairs(AE.SLOT_DEFS) do
		local slotId = (EquipmentData and EquipmentData[def.key]) or def.fallback
		ActionEditWindow.UnEquip.Slots[i] = {
			slot    = slotId,
			label   = def.label,
			texture = def.tex,
			x       = 0,
			y       = 0,
		}
	end
end
RebuildSlotTable()

ActionEditWindow.ResourceType = {
	[1] = { resourceType = SystemData and SystemData.UserAction and SystemData.UserAction.ERESOURCE_ORE or 0,          tid = 1079434, label = "鉱石 (Ore)" },
	[2] = { resourceType = SystemData and SystemData.UserAction and SystemData.UserAction.ERESOURCE_SAND or 1,         tid = 1044625, label = "砂 (Sand)" },
	[3] = { resourceType = SystemData and SystemData.UserAction and SystemData.UserAction.ERESOURCE_WOOD or 2,         tid = 1079435, label = "木材 (Wood)" },
	[4] = { resourceType = SystemData and SystemData.UserAction and SystemData.UserAction.ERESOURCE_GRAVE or 3,        tid = 1079436, label = "墓 (Grave)" },
	[5] = { resourceType = SystemData and SystemData.UserAction and SystemData.UserAction.ERESOURCE_RED_MUSHROOM or 4, tid = 1079437, label = "赤キノコ" },
	[6] = { resourceType = SystemData and SystemData.UserAction and SystemData.UserAction.ERESOURCE_WATER or 5,        tid = 1115912, label = "水 (Water)" },
	[7] = { resourceType = SystemData and SystemData.UserAction and SystemData.UserAction.ERESOURCE_LAVA or 6,         tid = 1153112, label = "溶岩 (Lava)" },
}
ActionEditWindow.ResourceCategory = {
	[1] = { 3, 5 },    -- 刃物 (木材 / 赤キノコ)
	[2] = { 1, 2, 4 }, -- 採掘 (鉱石 / 砂 / 墓)
	[3] = { 6, 7 },    -- 釣り (水 / 溶岩)
}

----------------------------------------------------------------
-- 3. Active Session & Notification Helpers
----------------------------------------------------------------
AE.State = nil -- { mode, hotbarId, itemIndex, subIndex, actionType, actionId }

local function NotifySlotModified(hotbarId, itemIndex, subIndex)
	local hbId = tonumber(hotbarId) or 0
	local idx  = tonumber(itemIndex) or 0
	local sIdx = tonumber(subIndex) or 0
	if hbId <= 0 or idx <= 0 then return end
	local staticMacroId = (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	if sIdx > 0 or hbId == staticMacroId then
		MacroEditWindow.UpdateMacroActionList("ActionEditMacro", hbId, idx)
	else
		if Hotbar and Hotbar.SetHotbarItem then
			pcall(Hotbar.SetHotbarItem, hbId, idx)
		end
	end
end

function ActionEditWindow.UnregisterEquipItems()
	for i, oid in pairs(ActionEditWindow.Equip.RegisteredObjects) do
		ReleaseObjInfo(oid)
		ActionEditWindow.Equip.RegisteredObjects[i] = nil
	end
	if DoesWindowNameExist(AE.WIN) then
		for i = 1, AE.MAX_EQUIP_SLOTS do
			local spr = AE.WIN .. "EqSpr" .. i
			if DoesWindowNameExist(spr) then
				DynamicImageSetTexture(spr, "", 0, 0)
			end
		end
	end
end

local function ReleaseResourcePreview()
	local oid = tonumber(ActionEditWindow.ResourceRegisteredObject) or 0
	if oid > 0 then
		ReleaseObjInfo(oid)
		ActionEditWindow.ResourceRegisteredObject = 0
	end
	if DoesWindowNameExist(AE.WIN .. "ResSpr") then
		DynamicImageSetTexture(AE.WIN .. "ResSpr", "", 0, 0)
	end
end

function AE.Close()
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		pcall(ItemProperties.ClearMouseOverItem)
	end
	if Tooltips and Tooltips.ClearTooltip then
		pcall(Tooltips.ClearTooltip)
	end
	ActionEditWindow.UnregisterEquipItems()
	ReleaseResourcePreview()
	ActionEditWindow.CurEditItem      = nil
	ActionEditWindow.CurEditMacroItem = nil
	AE.State = nil
	if DoesWindowNameExist(AE.WIN) then
		local innerBox = AE.WIN .. "EditInput"
		if DoesWindowNameExist(innerBox) then
			WindowAssignFocus(innerBox, false)
		end
		WindowSetShowing(AE.WIN, false)
	end
end

local function ApplyItemSprite(spriteWin, objectId)
	if not DoesWindowNameExist(spriteWin) then return end
	local oid = tonumber(objectId) or 0
	local item = (oid > 0 and WindowData and WindowData.ObjectInfo) and WindowData.ObjectInfo[oid] or nil
	if not item then
		DynamicImageSetTexture(spriteWin, "", 0, 0)
		return
	end
	if EquipmentData and EquipmentData.UpdateItemIcon then
		pcall(EquipmentData.UpdateItemIcon, spriteWin, item)
	end
	-- GEMINI.md Rule 5 safe tint check
	if item.hue and ((tonumber(item.hue.r) or 0) > 0 or (tonumber(item.hue.g) or 0) > 0 or (tonumber(item.hue.b) or 0) > 0) then
		WindowSetTintColor(spriteWin, tonumber(item.hue.r) or 255, tonumber(item.hue.g) or 255, tonumber(item.hue.b) or 255)
		local a = tonumber(item.hue.a) or 0
		WindowSetAlpha(spriteWin, (a > 0) and (a / 255) or 1.0)
	else
		WindowSetTintColor(spriteWin, 255, 255, 255)
		WindowSetAlpha(spriteWin, 1.0)
	end
end

local function UpdateEquipSlotVisual(slotIdx, oid, pdSet)
	local win  = AE.WIN
	local card = win .. "EqCard" .. slotIdx
	local spr  = win .. "EqSpr" .. slotIdx
	local miss = win .. "EqMiss" .. slotIdx
	local ept  = Artemis and Artemis.EquipPreviewTooltip
	oid = tonumber(oid) or 0

	if oid <= 0 or oid == -1 then
		if DoesWindowNameExist(spr) then DynamicImageSetTexture(spr, "", 0, 0) end
		if DoesWindowNameExist(miss) then WindowSetShowing(miss, false) end
		Artemis.UI.ApplyStyle(card .. "Border", { r = 42, g = 56, b = 76, a = 0.85 })
		return
	end

	local live = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
	local carried = false
	if ept and ept.IsItemCarried then
		carried = ept.IsItemCarried(oid, pdSet)
	else
		carried = (live ~= nil)
	end

	if carried and live then
		if ept and ept.RememberItem then ept.RememberItem(oid, live) end
		if ept and ept.ApplyItemSpriteToBox then
			ept.ApplyItemSpriteToBox(spr, oid, 36, false)
		else
			ApplyItemSprite(spr, oid)
		end
		if DoesWindowNameExist(miss) then WindowSetShowing(miss, false) end
		local prot = (ept and ept.GetItemProtectionCode) and ept.GetItemProtectionCode(oid, false) or ""
		if prot == "NO" then
			Artemis.UI.ApplyStyle(card .. "Border", { r = 225, g = 108, b = 96, a = 0.95 })
		else
			Artemis.UI.ApplyStyle(card .. "Border", { r = 80, g = 165, b = 240, a = 0.95 })
		end
	else
		local drewCached = false
		if ept and ept.ApplyItemSpriteToBox then
			drewCached = ept.ApplyItemSpriteToBox(spr, oid, 36, true)
		else
			if DoesWindowNameExist(spr) then DynamicImageSetTexture(spr, "", 0, 0) end
		end
		if DoesWindowNameExist(miss) then
			WindowSetShowing(miss, not drewCached)
		end
		Artemis.UI.ApplyStyle(card .. "Border", { r = 152, g = 74, b = 74, a = 0.88 })
	end
end

function ActionEditWindow.OnObjectInfoUpdated()
	if not AE.State or not DoesWindowNameExist(AE.WIN) or not WindowGetShowing(AE.WIN) then
		return
	end
	local updateId = tonumber(WindowData and WindowData.UpdateInstanceId) or 0
	if updateId <= 0 then return end
	if AE.State.mode == "equip" then
		for i = 1, AE.MAX_EQUIP_SLOTS do
			if ActionEditWindow.Equip.RegisteredObjects[i] == updateId then
				UpdateEquipSlotVisual(i, updateId)
			end
		end
	elseif AE.State.mode == "resource" and ActionEditWindow.ResourceRegisteredObject == updateId then
		AE.RefreshResourceMode()
	end
end

----------------------------------------------------------------
-- 4. Lazy UI Construction (Zero Cost Until First Open)
----------------------------------------------------------------
function AE.EnsureWindowBuilt()
	if DoesWindowNameExist(AE.WIN) then return end
	RebuildSlotTable()
	local UI  = Artemis.UI
	local win = AE.WIN

	UI.CreateWindow({
		name    = win,
		width   = 468,
		height  = 290,
		point   = "center",
		x       = 0,
		y       = -40,
		visible = false,
		movable = true,
		savePos = true,
		layer   = "popup",
		onDrop  = function() AE.HandleItemDrop() end,
		onRClick = function() AE.Close() end,
	})

	WindowRegisterEventHandler(win, WindowData.ObjectInfo.Event, "ActionEditWindow.OnObjectInfoUpdated")

	UI.CreateLabel(win, win .. "Title", {
		text      = "アクション詳細設定",
		x         = 12,
		y         = 7,
		width     = 400,
		fontScale = 0.88,
		color     = { r = 255, g = 215, b = 90 },
	})

	UI.CreateIconButton(win, win .. "BtnClose", {
		icon     = "ui_icon_sysmon_close",
		x        = 436,
		y        = 5,
		width    = 24,
		height   = 20,
		iconSize = 15,
		style    = "danger",
		tooltip  = "閉じる (右クリックでも閉じます)",
		onClick  = function() AE.Close() end,
	})

	UI.CreateDivider(win, win .. "HdrDiv", { x = 8, y = 30, width = 452 })

	UI.CreateLabel(win, win .. "Subtitle", {
		text      = "",
		x         = 12,
		y         = 36,
		width     = 444,
		height    = 22,
		fontScale = 0.74,
		wordWrap  = false,
		color     = { r = 195, g = 215, b = 240 },
	})

	-- [A] Shared EditBox (Speech & Delay modes)
	UI.CreateEditBox(win, win .. "Edit", {
		x        = 12,
		y        = 78,
		width    = 444,
		height   = 30,
		maxChars = 240,
		onEnter  = function() AE.OnConfirm() end,
		onEscape = function() AE.Close() end,
	})

	-- [B] Delay Presets & Stepper Buttons
	for i, sec in ipairs(AE.DELAY_PRESETS) do
		local secVal = sec
		UI.CreateButton(win, win .. "DelayPre" .. i, {
			text      = string.format("%.1fs", secVal),
			x         = 12 + (i - 1) * 63,
			y         = 118,
			width     = 59,
			height    = 24,
			fontScale = 0.78,
			style     = "default",
			onClick   = function()
				UI.SetEditBoxText(win .. "Edit", string.format("%.1f", secVal))
			end,
		})
	end
	UI.CreateButton(win, win .. "DelayMinus", {
		text      = "-0.1 秒",
		x         = 12,
		y         = 148,
		width     = 90,
		height    = 24,
		fontScale = 0.78,
		onClick   = function() AE.StepDelayInput(-0.1) end,
	})
	UI.CreateButton(win, win .. "DelayPlus", {
		text      = "+0.1 秒",
		x         = 108,
		y         = 148,
		width     = 90,
		height    = 24,
		fontScale = 0.78,
		onClick   = function() AE.StepDelayInput(0.1) end,
	})

	-- [C] Equip Item Drop Zone & 12 Pooled Item Cards
	UI.CreateCard(win, win .. "DropCard", {
		x       = 12,
		y       = 62,
		width   = 444,
		height  = 34,
		bg      = { r = 18, g = 34, b = 52, a = 0.94 },
		border  = { r = 80, g = 155, b = 230, a = 0.95 },
		tooltip = "バックパックやペーパードールからアイテムをドラッグしてこの枠へドロップします",
		onDrop  = function() AE.HandleItemDrop() end,
		onClick = function() AE.HandleItemDrop() end,
	})
	UI.CreateLabel(win, win .. "DropHint", {
		text      = "▼ ここにアイテムをドラッグ＆ドロップして登録 ▼",
		x         = 16,
		y         = 70,
		width     = 436,
		align     = "center",
		fontScale = 0.80,
		color     = { r = 135, g = 210, b = 255 },
	})

	for i = 1, AE.MAX_EQUIP_SLOTS do
		local col  = (i - 1) % 10
		local row  = math.floor((i - 1) / 10)
		local cx   = 12 + col * 44
		local cy   = 104 + row * 56
		local idx  = i
		local card = win .. "EqCard" .. i
		UI.CreateCard(win, card, {
			x          = cx,
			y          = cy,
			width      = 42,
			height     = 50,
			onDrop     = function() AE.HandleItemDrop() end,
			onClick    = function() AE.HandleItemDrop() end,
			onRClick   = function() AE.RemoveEquipAtSlot(idx) end,
			onHover    = function() AE.OnEquipSlotHover(idx) end,
			onHoverEnd = function() AE.OnEquipSlotHoverEnd(idx) end,
		})
		local spr = win .. "EqSpr" .. i
		CreateWindowFromTemplate(spr, "ArtemisItemSpriteTemplate", card)
		WindowSetDimensions(spr, 36, 36)
		WindowClearAnchors(spr)
		WindowAddAnchor(spr, "center", card, "center", 0, 0)

		local missLbl = win .. "EqMiss" .. i
		CreateWindowFromTemplate(missLbl, "ArtemisLabelCenterTemplate", card)
		WindowSetDimensions(missLbl, 36, 22)
		WindowClearAnchors(missLbl)
		WindowAddAnchor(missLbl, "center", card, "center", 0, 1)
		WindowSetScale(missLbl, 0.92)
		LabelSetText(missLbl, W("?"))
		LabelSetTextColor(missLbl, 185, 118, 118)
		WindowSetShowing(missLbl, false)
	end

	UI.CreateButton(win, win .. "BtnAddEq", {
		text      = "現在装備を一括追加",
		x         = 12,
		y         = 222,
		width     = 152,
		height    = 26,
		fontScale = 0.78,
		style     = "primary",
		onClick   = function() AE.AddCurrentlyEquipped() end,
	})
	UI.CreateButton(win, win .. "BtnClrEq", {
		text      = "全クリア",
		x         = 170,
		y         = 222,
		width     = 88,
		height    = 26,
		fontScale = 0.78,
		style     = "danger",
		onClick   = function() AE.ClearAllEquipped() end,
	})

	-- [D] 19 Equipment Slot Grid (Unequip & Arm/Disarm modes: 4 cols x 5 rows)
	for i = 1, #ActionEditWindow.UnEquip.Slots do
		local col = (i - 1) % 4
		local row = math.floor((i - 1) / 4)
		local bx  = 12 + col * 112
		local by  = 64 + row * 31
		local slotIdx = i
		UI.CreateButton(win, win .. "SlotBtn" .. i, {
			text      = ActionEditWindow.UnEquip.Slots[i].label,
			x         = bx,
			y         = by,
			width     = 108,
			height    = 27,
			fontScale = 0.74,
			style     = "default",
			onClick   = function() AE.OnPaperdollSlotClicked(slotIdx) end,
		})
	end
	UI.CreateButton(win, win .. "BtnClrSlots", {
		text      = "選択をすべて解除",
		x         = 12,
		y         = 224,
		width     = 144,
		height    = 26,
		fontScale = 0.78,
		style     = "default",
		onClick   = function() AE.ClearUnequipSelections() end,
	})

	-- [E] Resource Tool Card & Category Option Buttons
	UI.CreateCard(win, win .. "ResToolCard", {
		x       = 12,
		y        = 104,
		width   = 68,
		height  = 56,
		onDrop  = function() AE.HandleItemDrop() end,
		onClick = function() AE.HandleItemDrop() end,
	})
	CreateWindowFromTemplate(win .. "ResSpr", "ArtemisItemSpriteTemplate", win .. "ResToolCard")
	WindowSetDimensions(win .. "ResSpr", 44, 44)
	WindowClearAnchors(win .. "ResSpr")
	WindowAddAnchor(win .. "ResSpr", "center", win .. "ResToolCard", "center", 0, 0)

	UI.CreateLabel(win, win .. "ResToolLbl", {
		text      = "採集ツール未登録",
		x         = 90,
		y         = 112,
		width     = 352,
		height    = 20,
		fontScale = 0.72,
		wordWrap  = false,
		color     = { r = 220, g = 230, b = 245 },
	})
	for i = 1, 3 do
		local optIdx = i
		UI.CreateButton(win, win .. "ResOpt" .. i, {
			text      = "",
			x         = 90 + (i - 1) * 120,
			y         = 136,
			width     = 114,
			height    = 26,
			fontScale = 0.78,
			style     = "default",
			onClick   = function() AE.SelectResourceOption(optIdx) end,
		})
	end

	-- [F] Footer OK / Cancel Buttons
	UI.CreateButton(win, win .. "BtnCancel", {
		text      = "キャンセル",
		x         = 264,
		y         = 222,
		width     = 92,
		height    = 26,
		fontScale = 0.80,
		style     = "default",
		onClick   = function() AE.Close() end,
	})
	UI.CreateButton(win, win .. "BtnOK", {
		text      = "保存 (OK)",
		x         = 362,
		y         = 222,
		width     = 94,
		height    = 26,
		fontScale = 0.80,
		style     = "primary",
		onClick   = function() AE.OnConfirm() end,
	})
end

local function HideAllModeWidgets()
	local win = AE.WIN
	local function hide(n)
		if DoesWindowNameExist(n) then WindowSetShowing(n, false) end
	end
	hide(win .. "Edit")
	for i = 1, #AE.DELAY_PRESETS do hide(win .. "DelayPre" .. i) end
	hide(win .. "DelayMinus")
	hide(win .. "DelayPlus")
	hide(win .. "DropCard")
	hide(win .. "DropHint")
	for i = 1, AE.MAX_EQUIP_SLOTS do hide(win .. "EqCard" .. i) end
	hide(win .. "BtnAddEq")
	hide(win .. "BtnClrEq")
	for i = 1, #ActionEditWindow.UnEquip.Slots do hide(win .. "SlotBtn" .. i) end
	hide(win .. "BtnClrSlots")
	hide(win .. "ResToolCard")
	hide(win .. "ResToolLbl")
	for i = 1, 3 do hide(win .. "ResOpt" .. i) end
	hide(win .. "BtnCancel")
end

local function SetPopupHeight(h, footerY)
	local win = AE.WIN
	WindowSetDimensions(win, 468, h)
	Artemis.UI.Anchor(win .. "BtnCancel", "topleft", win, "topleft", 264, footerY)
	Artemis.UI.Anchor(win .. "BtnOK", "topleft", win, "topleft", 362, footerY)
end

----------------------------------------------------------------
-- 5. Mode Renderers & Interactive Handlers
----------------------------------------------------------------
local function ParseDelayFromEditBox()
	local raw = Artemis.UI.GetEditBoxText(AE.WIN .. "Edit")
	if type(raw) == "wstring" then
		raw = (Artemis and Artemis.S and Artemis.S(raw)) or WStringToString(raw)
	end
	return tonumber(tostring(raw or ""))
end

function AE.StepDelayInput(delta)
	local cur = ParseDelayFromEditBox() or 1.0
	local nxt = math.max(0.1, math.min(60.0, math.floor((cur + delta) * 10 + 0.5) / 10))
	Artemis.UI.SetEditBoxText(AE.WIN .. "Edit", string.format("%.1f", nxt))
end

function AE.OnEquipSlotHover(slotIdx)
	if not AE.State or AE.State.mode ~= "equip" then return end
	local card = AE.WIN .. "EqCard" .. tostring(slotIdx)
	if not DoesWindowNameExist(card) then return end

	local oid = tonumber(ActionEditWindow.Equip.RegisteredObjects[slotIdx]) or 0
	if oid <= 0 or oid == -1 then
		if Tooltips and Tooltips.CreateTextOnlyTooltip then
			Tooltips.CreateTextOnlyTooltip(card, W("アイテムをドロップして登録"))
			Tooltips.Finalize()
			Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
		end
		return
	end

	local ept = Artemis and Artemis.EquipPreviewTooltip
	local live = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
	local carried = (ept and ept.IsItemCarried) and ept.IsItemCarried(oid) or (live ~= nil)

	if carried and live and ItemProperties and ItemProperties.SetActiveItem then
		if ept and ept.RememberItem then ept.RememberItem(oid, live) end
		ItemProperties.SetActiveItem({
			windowName = card,
			itemId     = oid,
			itemType   = WindowData.ItemProperties.TYPE_ITEM,
			detail     = ItemProperties.DETAIL_LONG,
		})
		return
	end

	-- Un-carried (missing) item tooltip: show remembered name or hex ID + right-click remove guide
	if Tooltips and Tooltips.CreateTextOnlyTooltip then
		local missName = (ept and ept.FormatMissingName) and ept.FormatMissingName(oid) or string.format("未記録 (0x%08X)", oid)
		Tooltips.CreateTextOnlyTooltip(card, nil)
		Tooltips.SetTooltipText(1, 1, W("× 未所持"))
		Tooltips.SetTooltipColor(1, 1, 255, 140, 110)
		Tooltips.SetTooltipText(2, 1, W(missName))
		Tooltips.SetTooltipColor(2, 1, 225, 232, 240)
		Tooltips.SetTooltipText(3, 1, W("銀行・家・未開封サブバッグ内、または消失済み"))
		Tooltips.SetTooltipColor(3, 1, 165, 178, 195)
		Tooltips.SetTooltipText(4, 1, W("[右クリック] リストから除外"))
		Tooltips.SetTooltipColor(4, 1, 120, 215, 255)
		Tooltips.Finalize()
		Tooltips.AnchorTooltip(Tooltips.ANCHOR_WINDOW_TOP)
	end
end

function AE.OnEquipSlotHoverEnd(slotIdx)
	if ItemProperties and ItemProperties.ClearMouseOverItem then
		pcall(ItemProperties.ClearMouseOverItem)
	end
	if Tooltips and Tooltips.ClearTooltip then
		pcall(Tooltips.ClearTooltip)
	end
end

function AE.RefreshEquipMode()
	if not AE.State then return end
	local st  = AE.State
	local win = AE.WIN
	ActionEditWindow.UnregisterEquipItems()

	local ept = Artemis and Artemis.EquipPreviewTooltip
	local pdSet = (ept and ept.BuildPaperdollSet) and ept.BuildPaperdollSet() or nil
	local count = tonumber(UserActionEquipItemsGetNumItems and UserActionEquipItemsGetNumItems(st.hotbarId, st.itemIndex, st.subIndex)) or 0
	for i = 1, AE.MAX_EQUIP_SLOTS do
		local card = win .. "EqCard" .. i
		WindowSetShowing(card, true)
		local oid = (i <= count and UserActionEquipItemsGetItem) and UserActionEquipItemsGetItem(st.hotbarId, st.itemIndex, st.subIndex, i - 1) or nil
		if oid and oid ~= -1 and oid ~= 0 then
			ActionEditWindow.Equip.RegisteredObjects[i] = oid
			AcquireObjInfo(oid)
			UpdateEquipSlotVisual(i, oid, pdSet)
		else
			UpdateEquipSlotVisual(i, 0, pdSet)
		end
	end
	if ept and ept.FlushCache then
		ept.FlushCache(false)
	end
	SetSingleLineLabel(
		win .. "Subtitle",
		string.format("装備するアイテムを登録します（現在 %d / %d 点・枠の右クリックで個別解除）", math.min(count, AE.MAX_EQUIP_SLOTS), AE.MAX_EQUIP_SLOTS),
		440,
		0.74,
		0.56
	)
end

local function NotifyArcaneEquipStep2Edited(hotbarId, itemIndex, subIndex, editAction, removedOid)
	local staticMacroId = (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
	if (tonumber(hotbarId) or 0) == staticMacroId and (tonumber(subIndex) or 0) == 2
		and Artemis and Artemis.ArcaneEquip and Artemis.ArcaneEquip.OnStep2Edited then
		pcall(Artemis.ArcaneEquip.OnStep2Edited, itemIndex, editAction, removedOid)
	end
end

function AE.RemoveEquipAtSlot(slotIdx)
	if not AE.State or AE.State.mode ~= "equip" then return end
	local oid = ActionEditWindow.Equip.RegisteredObjects[slotIdx]
	if not oid or oid == 0 then return end
	UserActionEquipItemsRemoveItem(AE.State.hotbarId, AE.State.itemIndex, AE.State.subIndex, oid)
	NotifyArcaneEquipStep2Edited(AE.State.hotbarId, AE.State.itemIndex, AE.State.subIndex, "remove", oid)
	NotifySlotModified(AE.State.hotbarId, AE.State.itemIndex, AE.State.subIndex)
	AE.RefreshEquipMode()
end

function AE.AddCurrentlyEquipped()
	if not AE.State or AE.State.mode ~= "equip" then return end
	if UserActionEquipItemsAddEquippedItems then
		UserActionEquipItemsAddEquippedItems(AE.State.hotbarId, AE.State.itemIndex, AE.State.subIndex)
		NotifyArcaneEquipStep2Edited(AE.State.hotbarId, AE.State.itemIndex, AE.State.subIndex, "add_equipped", nil)
		NotifySlotModified(AE.State.hotbarId, AE.State.itemIndex, AE.State.subIndex)
		AE.RefreshEquipMode()
	end
end

function AE.ClearAllEquipped()
	if not AE.State or AE.State.mode ~= "equip" then return end
	local hbId = AE.State.hotbarId
	local idx  = AE.State.itemIndex
	local sIdx = AE.State.subIndex
	if UserActionEquipItemsGetNumItems and UserActionEquipItemsGetItem and UserActionEquipItemsRemoveItem then
		for _ = 1, 4 do
			local count = tonumber(UserActionEquipItemsGetNumItems(hbId, idx, sIdx)) or 0
			if count <= 0 then break end
			for i = count - 1, 0, -1 do
				local oid = tonumber(UserActionEquipItemsGetItem(hbId, idx, sIdx, i)) or 0
				if oid ~= 0 and oid ~= -1 then
					UserActionEquipItemsRemoveItem(hbId, idx, sIdx, oid)
				end
			end
		end
	end
	for _, oid in pairs(ActionEditWindow.Equip.RegisteredObjects) do
		if oid and oid ~= 0 then
			UserActionEquipItemsRemoveItem(hbId, idx, sIdx, oid)
		end
	end
	NotifyArcaneEquipStep2Edited(hbId, idx, sIdx, "clear", nil)
	NotifySlotModified(hbId, idx, sIdx)
	AE.RefreshEquipMode()
end

function AE.RefreshSlotGridMode()
	if not AE.State then return end
	local st  = AE.State
	local win = AE.WIN
	RebuildSlotTable()

	if st.mode == "unequip" then
		ActionEditWindow.UnEquip.selected = {}
		for i, sDef in ipairs(ActionEditWindow.UnEquip.Slots) do
			local active = (UserActionFindSlot and UserActionFindSlot(st.hotbarId, st.itemIndex, st.subIndex, sDef.slot)) == true
			ActionEditWindow.UnEquip.selected[i] = active
			Artemis.UI.SetButtonStyle(win .. "SlotBtn" .. i, active and "primary" or "default", sDef.label)
		end
	elseif st.mode == "arm" then
		local curSlot = tonumber(UserActionArmDisarmGetSlotNumber and UserActionArmDisarmGetSlotNumber(st.hotbarId, st.itemIndex, st.subIndex)) or 0
		for i, sDef in ipairs(ActionEditWindow.UnEquip.Slots) do
			local active = (curSlot ~= 0 and sDef.slot == curSlot)
			Artemis.UI.SetButtonStyle(win .. "SlotBtn" .. i, active and "primary" or "default", sDef.label)
		end
	end
end

function AE.OnPaperdollSlotClicked(slotIdx)
	if not AE.State then return end
	local st   = AE.State
	local sDef = ActionEditWindow.UnEquip.Slots[slotIdx]
	if not sDef then return end

	if st.mode == "unequip" then
		local nextState = not (ActionEditWindow.UnEquip.selected[slotIdx] == true)
		ActionEditWindow.UnEquip.selected[slotIdx] = nextState
		if nextState then
			UserActionAddSlot(st.hotbarId, st.itemIndex, st.subIndex, sDef.slot)
		else
			UserActionRemoveSlot(st.hotbarId, st.itemIndex, st.subIndex, sDef.slot)
		end
		NotifySlotModified(st.hotbarId, st.itemIndex, st.subIndex)
		AE.RefreshSlotGridMode()
	elseif st.mode == "arm" then
		UserActionArmDisarmSelectSlot(st.hotbarId, st.itemIndex, st.subIndex, sDef.slot)
		NotifySlotModified(st.hotbarId, st.itemIndex, st.subIndex)
		AE.RefreshSlotGridMode()
	end
end

function AE.ClearUnequipSelections()
	if not AE.State or AE.State.mode ~= "unequip" then return end
	for i, sDef in ipairs(ActionEditWindow.UnEquip.Slots) do
		if ActionEditWindow.UnEquip.selected[i] then
			UserActionRemoveSlot(AE.State.hotbarId, AE.State.itemIndex, AE.State.subIndex, sDef.slot)
			ActionEditWindow.UnEquip.selected[i] = false
		end
	end
	NotifySlotModified(AE.State.hotbarId, AE.State.itemIndex, AE.State.subIndex)
	AE.RefreshSlotGridMode()
end

function AE.EnsureResourceCsv()
	if AE.ResourceCsvLoaded then return end
	if not (WindowData and WindowData.ResourceTypeDataCSV) and UOBuildTableFromCSV then
		pcall(UOBuildTableFromCSV, "Data/GameData/resourcetype.csv", "ResourceTypeDataCSV")
	end
	AE.ResourceCsvLoaded = true
end

function AE.RefreshResourceMode()
	if not AE.State or AE.State.mode ~= "resource" then return end
	local st  = AE.State
	local win = AE.WIN
	ReleaseResourcePreview()

	local oid = tonumber(UserActionTargetByResourceGetUseObjectInstanceId and UserActionTargetByResourceGetUseObjectInstanceId(st.hotbarId, st.itemIndex, st.subIndex)) or 0
	local cat = tonumber(UserActionTargetByResourceGetResourceCategory and UserActionTargetByResourceGetResourceCategory(st.hotbarId, st.itemIndex, st.subIndex)) or 0
	local curType = tonumber(UserActionTargetByResourceGetResourceType and UserActionTargetByResourceGetResourceType(st.hotbarId, st.itemIndex, st.subIndex)) or -1

	if oid > 0 and oid ~= -1 then
		ActionEditWindow.ResourceRegisteredObject = oid
		AcquireObjInfo(oid)
		ApplyItemSprite(win .. "ResSpr", oid)
		local item = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
		local itemName = (item and item.name and ((Artemis and Artemis.S and Artemis.S(item.name)) or WStringToString(item.name))) or ("Tool ID: " .. tostring(oid))
		SetSingleLineLabel(win .. "ResToolLbl", "登録ツール: " .. SanitizeSingleLine(itemName), 352, 0.72, 0.56)
	else
		SetSingleLineLabel(win .. "ResToolLbl", "採集ツール未登録（上の枠へ斧・つるはし・釣り竿等をドロップ）", 352, 0.72, 0.56)
	end

	local catList = ActionEditWindow.ResourceCategory[cat]
	for i = 1, 3 do
		local btn = win .. "ResOpt" .. i
		local rIdx = catList and catList[i] or nil
		local rDef = rIdx and ActionEditWindow.ResourceType[rIdx] or nil
		if rDef then
			WindowSetShowing(btn, true)
			local isSel = (curType == rDef.resourceType)
			Artemis.UI.SetButtonStyle(btn, isSel and "primary" or "default", rDef.label)
		else
			WindowSetShowing(btn, false)
		end
	end
end

function AE.SelectResourceOption(optIdx)
	if not AE.State or AE.State.mode ~= "resource" then return end
	local st  = AE.State
	local cat = tonumber(UserActionTargetByResourceGetResourceCategory(st.hotbarId, st.itemIndex, st.subIndex)) or 0
	local catList = ActionEditWindow.ResourceCategory[cat]
	local rIdx = catList and catList[optIdx]
	local rDef = rIdx and ActionEditWindow.ResourceType[rIdx]
	if not rDef then return end
	UserActionTargetByResourceSetResourceType(st.hotbarId, st.itemIndex, st.subIndex, rDef.resourceType)
	NotifySlotModified(st.hotbarId, st.itemIndex, st.subIndex)
	AE.RefreshResourceMode()
end

function AE.HandleItemDrop()
	if not AE.State then return end
	if not (SystemData and SystemData.DragItem and SystemData.DragItem.DragType == SystemData.DragItem.TYPE_ITEM) then
		return
	end
	local itemId   = tonumber(SystemData.DragItem.itemId) or 0
	local itemType = tonumber(SystemData.DragItem.itemType) or 0
	if itemId <= 0 then return end
	local st = AE.State

	if st.mode == "equip" then
		if DragSlotDropObjectToSource() then
			if UserActionEquipItemsAddItem(st.hotbarId, st.itemIndex, st.subIndex, itemId, itemType) then
				NotifyArcaneEquipStep2Edited(st.hotbarId, st.itemIndex, st.subIndex, "add", nil)
				NotifySlotModified(st.hotbarId, st.itemIndex, st.subIndex)
				AE.RefreshEquipMode()
			end
		end
	elseif st.mode == "resource" then
		AE.EnsureResourceCsv()
		local csv = WindowData and WindowData.ResourceTypeDataCSV
		if type(csv) == "table" then
			for i = 1, table.getn(csv) do
				if csv[i] and csv[i].ObjectType == itemType then
					if DragSlotDropObjectToSource() then
						local category    = csv[i].Category
						local resTypeIdx  = ActionEditWindow.ResourceCategory[category] and ActionEditWindow.ResourceCategory[category][1] or 1
						local defaultRes  = ActionEditWindow.ResourceType[resTypeIdx].resourceType
						UserActionTargetByResourceSetUseObjectInstanceId(st.hotbarId, st.itemIndex, st.subIndex, itemId)
						UserActionTargetByResourceSetResourceType(st.hotbarId, st.itemIndex, st.subIndex, defaultRes)
						UserActionTargetByResourceSetResourceCategory(st.hotbarId, st.itemIndex, st.subIndex, category)
						NotifySlotModified(st.hotbarId, st.itemIndex, st.subIndex)
						AE.RefreshResourceMode()
					end
					return
				end
			end
		end
		if WindowUtils and WindowUtils.ChatPrint then
			WindowUtils.ChatPrint(W("このアイテムは採集ツール（刃物・つるはし・釣り竿）として登録できません。"), SystemData.ChatLogFilters.SYSTEM)
		end
	end
end

function AE.OnConfirm()
	if not AE.State then
		AE.Close()
		return
	end
	local st = AE.State
	if st.mode == "text" then
		local wText = Artemis.UI.GetEditBoxText(AE.WIN .. "Edit")
		if type(wText) ~= "wstring" then
			wText = W(tostring(wText or ""))
		end
		-- BUG-475: Preserve string literals in Lua `script ` commands by converting " -> ' before XML sanitize
		local rawUtf8 = (Artemis and Artemis.S and Artemis.S(wText)) or (WStringToString and WStringToString(wText)) or ""
		if string.find(string.lower(rawUtf8), "^%s*/?script%s+") and string.find(rawUtf8, '"', 1, true) then
			wText = W(string.gsub(rawUtf8, '"', "'"))
		end
		if Interface and Interface.SanitizeWStringForXml then
			wText = Interface.SanitizeWStringForXml(wText, 240)
		end
		UserActionSpeechSetText(st.hotbarId, st.itemIndex, st.subIndex, wText)
		NotifySlotModified(st.hotbarId, st.itemIndex, st.subIndex)
	elseif st.mode == "delay" then
		local val = ParseDelayFromEditBox() or 0
		if val > 0 then
			val = math.max(0.1, math.min(60.0, val))
			UserActionDelaySetDelay(st.hotbarId, st.itemIndex, st.subIndex, val)
			NotifySlotModified(st.hotbarId, st.itemIndex, st.subIndex)
		end
	end
	AE.Close()
end

----------------------------------------------------------------
-- 6. Public Entry Points (ActionEditWindow.* Compatible)
----------------------------------------------------------------
function ActionEditWindow.CustomDelay(param, text)
	local delayValue = tonumber(text) or 0
	if param and delayValue > 0 then
		UserActionDelaySetDelay(param.HotbarId, param.ItemIndex, param.SubIndex, delayValue)
		NotifySlotModified(param.HotbarId, param.ItemIndex, param.SubIndex)
	end
end

function ActionEditWindow.RequestTargetInfoReceived()
	WindowUnregisterEventHandler("Root", SystemData.Events.TARGET_SEND_ID_CLIENT)
	local objectId = SystemData and SystemData.RequestInfo and tonumber(SystemData.RequestInfo.ObjectId) or 0
	local req = ActionEditWindow.CurRequestInfoItem
	ActionEditWindow.CurRequestInfoItem = nil
	if req and objectId > 0 then
		UserActionSetTargetId(req.hotbarId, req.itemIndex, req.subIndex, objectId)
		UserActionSetTargetType(req.hotbarId, req.itemIndex, req.subIndex, SystemData.Hotbar.TargetType.TARGETTYPE_OBJECT_ID)
		NotifySlotModified(req.hotbarId, req.itemIndex, req.subIndex)
	end
end

function ActionEditWindow.OpenEditWindow(actionType, anchorWindow, hotbarId, itemIndex, subIndex, actionId)
	subIndex = tonumber(subIndex) or 0
	hotbarId = tonumber(hotbarId) or 0
	itemIndex = tonumber(itemIndex) or 0
	ActionEditWindow.CurActionId = actionId

	-- 1. Macro action -> open directly in MacroStudio
	if actionType == SystemData.UserAction.TYPE_MACRO then
		if Artemis and Artemis.MacroStudio and Artemis.MacroStudio.OpenMacroByIndex then
			Artemis.MacroStudio.OpenMacroByIndex(itemIndex)
		end
		return
	end

	-- 2. Resolve action metadata
	local resolvedId = tonumber(UserActionGetId and UserActionGetId(hotbarId, itemIndex, subIndex)) or tonumber(actionId) or 0
	local actionData = ActionsWindow and ActionsWindow.GetActionDataForType and ActionsWindow.GetActionDataForType(actionType) or nil
	if resolvedId > 5000 and ActionsWindow and ActionsWindow.GetActionDataForID then
		actionData = ActionsWindow.GetActionDataForID(resolvedId) or actionData
	end
	if not actionData or not actionData.editWindow then
		return
	end

	-- 3. Target-by-Object-ID uses immediate client cursor targeting
	if actionType == SystemData.UserAction.TYPE_TARGET_BY_OBJECT_ID then
		ActionEditWindow.CurRequestInfoItem = {
			hotbarId  = hotbarId,
			itemIndex = itemIndex,
			subIndex  = subIndex,
		}
		if WindowUtils and WindowUtils.SendOverheadText then
			WindowUtils.SendOverheadText(W("ターゲットに設定する対象をクリックしてください"), 1152, true)
		end
		RequestTargetInfo()
		WindowRegisterEventHandler("Root", SystemData.Events.TARGET_SEND_ID_CLIENT, "ActionEditWindow.RequestTargetInfoReceived")
		return
	end

	-- 4. Build & show Artemis Flat-Dark Action Editor popup
	AE.EnsureWindowBuilt()
	HideAllModeWidgets()
	local win = AE.WIN
	local UI  = Artemis.UI

	AE.State = {
		mode       = nil,
		hotbarId   = hotbarId,
		itemIndex  = itemIndex,
		subIndex   = subIndex,
		actionType = actionType,
		actionId   = resolvedId,
	}

	if UserActionIsSpeechType and UserActionIsSpeechType(hotbarId, itemIndex, subIndex) == true then
		AE.State.mode = "text"
		UI.SetText(win .. "Title", "発言・コマンド設定")
		local hint = "実行する発言内容またはコマンドテキストを入力してください。"
		if actionData.paramInfoTid and GetStringFromTid then
			local tidW = GetStringFromTid(actionData.paramInfoTid)
			if tidW and tidW ~= L"" then hint = (Artemis and Artemis.S and Artemis.S(tidW)) or WStringToString(tidW) end
		end
		SetSingleLineLabel(win .. "Subtitle", hint, 440, 0.74, 0.56)
		local curW = (UserActionSpeechGetText and UserActionSpeechGetText(hotbarId, itemIndex, subIndex)) or L""
		WindowSetShowing(win .. "Edit", true)
		WindowSetShowing(win .. "BtnCancel", true)
		UI.SetButtonStyle(win .. "BtnOK", "primary", "保存 (OK)")
		SetPopupHeight(162, 122)
		WindowSetShowing(win, true)
		if DoesWindowNameExist(win .. "EditInput") then
			TextEditBoxSetText(win .. "EditInput", curW)
			WindowAssignFocus(win .. "EditInput", true)
		end

	elseif actionType == SystemData.UserAction.TYPE_DELAY then
		AE.State.mode = "delay"
		UI.SetText(win .. "Title", "マクロ待機時間 (Delay) 設定")
		SetSingleLineLabel(win .. "Subtitle", "待機する秒数（0.1〜60.0 秒）を入力するか、プリセットを選択してください。", 440, 0.74, 0.56)
		local curDelay = tonumber(UserActionDelayGetDelay and UserActionDelayGetDelay(hotbarId, itemIndex, subIndex)) or 1.0
		if curDelay <= 0 then curDelay = 1.0 end
		WindowSetShowing(win .. "Edit", true)
		UI.SetEditBoxText(win .. "Edit", string.format("%.1f", curDelay))
		for i = 1, #AE.DELAY_PRESETS do
			WindowSetShowing(win .. "DelayPre" .. i, true)
		end
		WindowSetShowing(win .. "DelayMinus", true)
		WindowSetShowing(win .. "DelayPlus", true)
		WindowSetShowing(win .. "BtnCancel", true)
		UI.SetButtonStyle(win .. "BtnOK", "primary", "保存 (OK)")
		SetPopupHeight(224, 184)
		WindowSetShowing(win, true)

	elseif actionType == SystemData.UserAction.TYPE_EQUIP_ITEMS then
		AE.State.mode = "equip"
		local staticMacroId = (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
		local isArcaneStep2 = (hotbarId == staticMacroId and subIndex == 2
			and Artemis and Artemis.ArcaneEquip and Artemis.ArcaneEquip.IsRunnerMacroIndex
			and Artemis.ArcaneEquip.IsRunnerMacroIndex(itemIndex)) == true
		UI.SetText(win .. "Title", isArcaneStep2 and "神秘装備対応・一括装備登録" or "装備登録 (Equip Items)")
		WindowSetShowing(win .. "DropCard", true)
		WindowSetShowing(win .. "DropHint", true)
		WindowSetShowing(win .. "BtnAddEq", true)
		WindowSetShowing(win .. "BtnClrEq", true)
		UI.SetButtonStyle(win .. "BtnOK", "primary", "完了 (OK)")
		SetPopupHeight(262, 222)
		WindowSetShowing(win, true)
		AE.RefreshEquipMode()

	elseif actionType == SystemData.UserAction.TYPE_UNEQUIP_ITEMS then
		AE.State.mode = "unequip"
		UI.SetText(win .. "Title", "装備解除スロット選択 (Unequip)")
		SetSingleLineLabel(win .. "Subtitle", "外したい装備部位をクリックして選択してください（複数選択可）。", 440, 0.74, 0.56)
		for i = 1, #ActionEditWindow.UnEquip.Slots do
			WindowSetShowing(win .. "SlotBtn" .. i, true)
		end
		WindowSetShowing(win .. "BtnClrSlots", true)
		UI.SetButtonStyle(win .. "BtnOK", "primary", "完了 (OK)")
		SetPopupHeight(264, 224)
		WindowSetShowing(win, true)
		AE.RefreshSlotGridMode()

	elseif actionType == SystemData.UserAction.TYPE_ARM_DISARM then
		AE.State.mode = "arm"
		UI.SetText(win .. "Title", "装備脱着スロット選択 (Arm / Disarm)")
		SetSingleLineLabel(win .. "Subtitle", "脱着する装備部位を1つクリックして選択してください。", 440, 0.74, 0.56)
		for i = 1, #ActionEditWindow.UnEquip.Slots do
			WindowSetShowing(win .. "SlotBtn" .. i, true)
		end
		UI.SetButtonStyle(win .. "BtnOK", "primary", "完了 (OK)")
		SetPopupHeight(264, 224)
		WindowSetShowing(win, true)
		AE.RefreshSlotGridMode()

	elseif actionType == SystemData.UserAction.TYPE_TARGET_BY_RESOURCE then
		AE.State.mode = "resource"
		AE.EnsureResourceCsv()
		UI.SetText(win .. "Title", "採集リソース指定 (Target By Resource)")
		SetSingleLineLabel(win .. "Subtitle", "使用する採集ツールをドロップし、採取対象の資源種別を選択してください。", 440, 0.74, 0.56)
		WindowSetShowing(win .. "DropCard", true)
		WindowSetShowing(win .. "DropHint", true)
		WindowSetShowing(win .. "ResToolCard", true)
		WindowSetShowing(win .. "ResToolLbl", true)
		UI.SetButtonStyle(win .. "BtnOK", "primary", "完了 (OK)")
		SetPopupHeight(218, 178)
		WindowSetShowing(win, true)
		AE.RefreshResourceMode()
	else
		AE.State = nil
		return
	end

	-- Bring popup above other windows cleanly
	WindowSetLayer(win, Window.Layers.POPUP)
end
