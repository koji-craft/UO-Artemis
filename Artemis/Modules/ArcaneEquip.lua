----------------------------------------------------------------
-- Artemis Module: ArcaneEquip.lua (BUG-472 / Action 5763 / Icon 890089)
-- Dedicated 1-slot mass equipment action with automatic Arcane charge
-- selection for the 4 Arcane clothing/armor pieces:
--   1. Arcane Robe           (神秘ローブ)
--   2. Arcane Cloak          (神秘クローク)
--   3. Arcane Leather Gloves (神秘レザーグローブ)
--   4. Arcane Thigh Boots    (神秘ロングブーツ)
--
-- Architecture (Method B - completely isolated from standard TYPE_EQUIP_ITEMS):
--   * Uses a 2-step native C++ Runner Macro ("ArcaneEquip_Auto"):
--       Step 1: script Artemis.ArcaneEquip.PrepareRunner(<macroId>)
--       Step 2: TYPE_EQUIP_ITEMS (standard 18-slot instant mass equip)
--   * Works identically via mouse click AND keyboard hotkey.
--   * Before C++ executes Step 2:
--       - Rule 3: If an equipped Arcane item of the required kind already
--                 has charges >= 1, keep it equipped (no redundant swap).
--       - Rule 2 & 4: Otherwise scan ONLY the main backpack root (tier 1)
--                 for TID 1061837 items of that kind with charges >= 1,
--                 pick the minimum-charge item (tie-break: lowest objectId),
--                 and swap Step 2's serial right before C++ equips all items.
--       - Zero-charge / destroyed items keep their kind in per-character
--         DataStore metadata so newly stocked charged items auto-recover.
--       - Out-of-stock kinds emit overhead + chat warnings without equipping
--         0-charge pieces.
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.ArcaneEquip = Artemis.ArcaneEquip or {}

local AEQ = Artemis.ArcaneEquip

AEQ.ACTION_ID             = 5763
AEQ.ICON_ID               = 890089
AEQ.RUNNER_MACRO_NAME     = L"ArcaneEquip_Auto"
AEQ.RUNNER_MACRO_NAME_STR = "ArcaneEquip_Auto"
AEQ.ARCANE_CHARGE_TID     = 1061837
AEQ.META_KEY_PREFIX       = "Artemis_ArcaneEquip_Meta_"

AEQ.KIND_ORDER = { "robe", "cloak", "gloves", "boots" }

AEQ.KIND_DEFS = {
	robe = {
		id       = "robe",
		label    = "神秘ローブ",
		enLabel  = "Robe",
		jp       = "神秘ローブ",
		en       = "arcane robe",
		objTypes = { [7939] = true, [9859] = true, [9860] = true },
	},
	cloak = {
		id       = "cloak",
		label    = "神秘クローク",
		enLabel  = "Cloak",
		jp       = "神秘クローク",
		en       = "arcane cloak",
		objTypes = { [5397] = true, [9862] = true, [11012] = true },
	},
	gloves = {
		id       = "gloves",
		label    = "神秘レザーグローブ",
		enLabel  = "Gloves",
		jp       = "神秘レザーグローブ",
		en       = "arcane leather gloves",
		objTypes = { [5062] = true, [5070] = true },
	},
	boots = {
		id       = "boots",
		label    = "神秘ロングブーツ",
		enLabel  = "Boots",
		jp       = "神秘ロングブーツ",
		en       = "arcane thigh boots",
		objTypes = { [5905] = true, [5906] = true },
	},
}

AEQ.IsPopulatingMacro = false
AEQ._Initialized      = false

----------------------------------------------------------------
-- 1. Core String / Locale / Notification Helpers
----------------------------------------------------------------
local function W(s)
	if type(s) == "wstring" then
		return s
	end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(s or ""))
	end
	return StringToWString(tostring(s or ""))
end

local function S(ws)
	if type(ws) == "string" then
		return ws
	end
	if ws == nil then
		return ""
	end
	if Artemis and Artemis.S then
		return Artemis.S(ws)
	end
	if WStringToString and type(ws) == "wstring" then
		return WStringToString(ws)
	end
	return tostring(ws)
end

local function StaticMacroBarId()
	return (SystemData and SystemData.MacroSystem and SystemData.MacroSystem.STATIC_MACRO_ID) or 1000
end

local function GetPlayerId()
	return (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
end

local function SafeActType(hbId, idx, sub)
	if not UserActionGetType then return 0 end
	local ok, val = pcall(UserActionGetType, hbId, idx, sub or 0)
	return (ok and tonumber(val)) or 0
end

local function SafeActId(hbId, idx, sub)
	if not UserActionGetId then return 0 end
	local ok, val = pcall(UserActionGetId, hbId, idx, sub or 0)
	return (ok and tonumber(val)) or 0
end

local function ReadSlotSpeechUtf8(hbId, idx, sub)
	if not UserActionSpeechGetText then return "" end
	local ok, raw = pcall(UserActionSpeechGetText, hbId, idx, sub or 0)
	if not ok or not raw or raw == L"" then return "" end
	return S(raw)
end

local function EmitWarning(msgUtf8)
	local wMsg = W(msgUtf8)
	if WindowUtils and WindowUtils.SendOverheadText then
		pcall(WindowUtils.SendOverheadText, wMsg, 33, true)
	end
	local sysFilter = (SystemData and SystemData.ChatLogFilters and SystemData.ChatLogFilters.SYSTEM) or 0
	if WindowUtils and WindowUtils.ChatPrint then
		pcall(WindowUtils.ChatPrint, wMsg, sysFilter)
	elseif TextLogAddEntry then
		pcall(TextLogAddEntry, "Chat", sysFilter, wMsg)
	end
end

local function EmitInfo(msgUtf8)
	local wMsg = W(msgUtf8)
	local sysFilter = (SystemData and SystemData.ChatLogFilters and SystemData.ChatLogFilters.SYSTEM) or 0
	if WindowUtils and WindowUtils.ChatPrint then
		pcall(WindowUtils.ChatPrint, wMsg, sysFilter)
	elseif TextLogAddEntry then
		pcall(TextLogAddEntry, "Chat", sysFilter, wMsg)
	end
end

local function CollectActiveHotbarIds()
	local ids = {}
	local seen = {}
	if SystemData and SystemData.Hotbar and type(SystemData.Hotbar.HotbarIds) == "table" then
		for _, id in pairs(SystemData.Hotbar.HotbarIds) do
			local n = tonumber(id) or 0
			if n > 0 and not seen[n] then
				seen[n] = true
				ids[#ids + 1] = n
			end
		end
	end
	local maxHb = (HotbarSystem and tonumber(HotbarSystem.MAX_HOTBAR_ID)) or 50
	for id = 1, maxHb do
		if not seen[id] and DoesWindowNameExist and DoesWindowNameExist("Hotbar" .. tostring(id)) then
			seen[id] = true
			ids[#ids + 1] = id
		end
	end
	return ids
end

local function ResolveMainBackpackId()
	local bpId = (ContainerWindow and tonumber(ContainerWindow.PlayerBackpack)) or 0
	if bpId > 0 then
		return bpId
	end
	if WindowData and WindowData.PlayerEquipmentSlot and EquipmentData then
		local slotKey = EquipmentData.EQPOS_BACKPACK
		if not WindowData.PlayerEquipmentSlot[slotKey] and RegisterWindowData then
			pcall(RegisterWindowData, WindowData.PlayerEquipmentSlot.Type, slotKey)
		end
		local bpSlot = WindowData.PlayerEquipmentSlot[slotKey]
		bpId = (bpSlot and tonumber(bpSlot.objectId)) or 0
	end
	if bpId <= 0 then
		local pid = GetPlayerId()
		if pid > 0 and WindowData and WindowData.Paperdoll and WindowData.Paperdoll[pid] then
			bpId = tonumber(WindowData.Paperdoll[pid].backpackId) or 0
		end
	end
	return bpId
end

----------------------------------------------------------------
-- 2. Arcane Kind Classification & OPL TID 1061837 Inspection
----------------------------------------------------------------
function AEQ.ClassifyKindByName(nameUtf8)
	if type(nameUtf8) ~= "string" or nameUtf8 == "" then
		return nil
	end
	local low = string.lower(nameUtf8)
	for i = 1, #AEQ.KIND_ORDER do
		local k = AEQ.KIND_ORDER[i]
		local def = AEQ.KIND_DEFS[k]
		if string.find(nameUtf8, def.jp, 1, true) ~= nil or string.find(low, def.en, 1, true) ~= nil then
			return k
		end
	end
	return nil
end

function AEQ.ClassifyKindByObjType(objType, extraTypeToKind)
	objType = tonumber(objType) or 0
	if objType <= 0 then return nil end
	if type(extraTypeToKind) == "table" and extraTypeToKind[objType] then
		return extraTypeToKind[objType]
	end
	for i = 1, #AEQ.KIND_ORDER do
		local k = AEQ.KIND_ORDER[i]
		local def = AEQ.KIND_DEFS[k]
		if def.objTypes and def.objTypes[objType] then
			return k
		end
	end
	return nil
end

local function IsKnownArcaneCandidateObjType(objType, extraTypeToKind)
	return AEQ.ClassifyKindByObjType(objType, extraTypeToKind) ~= nil
end

local function ReadObjectInfoBrief(objectId, allowTempRegister)
	objectId = tonumber(objectId) or 0
	if objectId <= 0 or not WindowData or not WindowData.ObjectInfo then
		return 0, "", nil
	end
	local existing = WindowData.ObjectInfo[objectId]
	local obj = existing
	local didReg = false
	if not obj and allowTempRegister and RegisterWindowData then
		pcall(RegisterWindowData, WindowData.ObjectInfo.Type, objectId)
		obj = WindowData.ObjectInfo[objectId]
		didReg = true
	end
	local objType = (obj and tonumber(obj.objectType)) or 0
	local nameUtf8 = ""
	if obj and obj.name and obj.name ~= L"" then
		local cleanW = (WindowUtils and WindowUtils.translateMarkup and WindowUtils.translateMarkup(obj.name)) or obj.name
		nameUtf8 = S(cleanW)
	end
	if didReg and UnregisterWindowData then
		local isPinned = (ItemProperties and ItemProperties.IsPinnedObjectProps and ItemProperties.IsPinnedObjectProps(objectId)) == true
		if not isPinned then
			pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, objectId)
		end
	end
	return objType, nameUtf8, obj
end

-- Inspects an item for Arcane status (requires OPL TID 1061837 + one of the 4 Arcane kinds).
--   allowSyncOpl:    if true, may temporarily RegisterWindowData(ItemProperties) ONLY for candidate items.
--   preferLiveOpl:   if true, prefers live WindowData.ItemProperties over stale ChargeCache values.
--   extraTypeToKind: optional { [objType] = kind } map from saved metadata.
function AEQ.InspectArcaneItem(objectId, allowSyncOpl, preferLiveOpl, extraTypeToKind)
	objectId = tonumber(objectId) or 0
	if objectId <= 0 then
		return { isArcane = false, kind = nil, charges = 0, objType = 0 }
	end

	-- 1. Fast O(1) pre-filter using ContainerWindow.ChargeCache
	local cc = (ContainerWindow and ContainerWindow.ChargeCache) and ContainerWindow.ChargeCache[objectId] or nil
	local ccIsArcane = (cc ~= nil and tonumber(cc.chargeTid) == AEQ.ARCANE_CHARGE_TID)
	if cc ~= nil then
		local ccTid = tonumber(cc.chargeTid)
		if ccTid ~= nil and ccTid ~= AEQ.ARCANE_CHARGE_TID then
			return { isArcane = false, kind = nil, charges = 0, objType = 0 }
		end
		if ccTid == nil and cc.charges == false then
			return { isArcane = false, kind = nil, charges = 0, objType = 0 }
		end
	end

	local objType, objNameUtf8, objRef = ReadObjectInfoBrief(objectId, allowSyncOpl == true)
	local nameKind = AEQ.ClassifyKindByName(objNameUtf8)

	-- 1B. If tooltip mode (not preferLiveOpl) and ChargeCache already confirms TID 1061837 + kind is known
	if (not preferLiveOpl) and ccIsArcane then
		local k = nameKind or AEQ.ClassifyKindByObjType(objType, extraTypeToKind)
		if k then
			return {
				isArcane = true,
				kind     = k,
				charges  = tonumber(cc.charges) or 0,
				objType  = objType,
			}
		end
	end

	-- 2. Inspect existing WindowData.ItemProperties / CachedObjectProps (O(1))
	local props = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[objectId]) or nil
	local cachedProps = (not props) and ItemProperties and ItemProperties.CachedObjectProps and ItemProperties.CachedObjectProps[objectId]
	if not props and cachedProps then
		props = cachedProps.data or cachedProps
	end

	-- 3. Candidate-gated temporary OPL read when allowSyncOpl is true and live props are missing
	local tempRegOpl = false
	if allowSyncOpl and (not props or not props.PropertiesTids or #props.PropertiesTids == 0) then
		local isCandidate = ccIsArcane
			or (nameKind ~= nil)
			or IsKnownArcaneCandidateObjType(objType, extraTypeToKind)
			or (objType == 0 and objNameUtf8 == "")
		if isCandidate and WindowData and WindowData.ItemProperties and RegisterWindowData then
			local wasReg = (WindowData.ItemProperties[objectId] ~= nil)
			if not wasReg then
				pcall(RegisterWindowData, WindowData.ItemProperties.Type, objectId)
				tempRegOpl = true
			end
			props = WindowData.ItemProperties[objectId] or props
		end
	end

	local chargeTid = nil
	local charges   = nil
	local oplNameUtf8 = ""

	if props and ItemProperties and ItemProperties.ParseHotbarDisplayInfoFromProps then
		local parsed = ItemProperties.ParseHotbarDisplayInfoFromProps(objectId, props, objRef)
		if parsed and parsed.ready then
			chargeTid = tonumber(parsed.chargeTid)
			charges   = tonumber(parsed.charges)
			if parsed.itemName and parsed.itemName ~= L"" then
				oplNameUtf8 = S(parsed.itemName)
			end
			if ContainerWindow and ContainerWindow.SetChargeCacheEntry then
				ContainerWindow.SetChargeCacheEntry(objectId, {
					charges             = (parsed.charges ~= nil) and parsed.charges or false,
					chargeTid           = parsed.chargeTid,
					transcendencePoints = (parsed.transcendencePoints ~= nil) and parsed.transcendencePoints or false,
					at                  = (Interface and tonumber(Interface.TimeSinceLogin)) or 0,
				})
			end
		end
	end

	-- Also check raw PropertiesTids directly if ParseHotbarDisplayInfoFromProps saw 0-charge or custom formatting
	if chargeTid ~= AEQ.ARCANE_CHARGE_TID and props and type(props.PropertiesTids) == "table" then
		for i = 1, #props.PropertiesTids do
			if tonumber(props.PropertiesTids[i]) == AEQ.ARCANE_CHARGE_TID then
				chargeTid = AEQ.ARCANE_CHARGE_TID
				if charges == nil then
					charges = 0
				end
				break
			end
		end
	end
	if oplNameUtf8 == "" and props and type(props.PropertiesList) == "table" and props.PropertiesList[1] then
		local cleanW = (WindowUtils and WindowUtils.translateMarkup and WindowUtils.translateMarkup(props.PropertiesList[1])) or props.PropertiesList[1]
		oplNameUtf8 = S(cleanW)
	end

	if tempRegOpl and UnregisterWindowData then
		local isHovered = (WindowData and WindowData.ItemProperties and tonumber(WindowData.ItemProperties.CurrentHover) == objectId)
		local isPinned = (ItemProperties and ItemProperties.IsPinnedObjectProps and ItemProperties.IsPinnedObjectProps(objectId))
			or (ItemProperties and ItemProperties.PendingRegisteredProps and ItemProperties.PendingRegisteredProps[objectId] ~= nil)
		if not isHovered and not isPinned then
			pcall(UnregisterWindowData, WindowData.ItemProperties.Type, objectId)
		end
	end

	-- Fallback to ChargeCache if live OPL hasn't arrived yet
	if chargeTid == nil and ccIsArcane then
		chargeTid = AEQ.ARCANE_CHARGE_TID
		charges   = tonumber(cc.charges) or 0
	end

	if chargeTid ~= AEQ.ARCANE_CHARGE_TID then
		return { isArcane = false, kind = nil, charges = 0, objType = objType }
	end

	local finalKind = AEQ.ClassifyKindByName(oplNameUtf8)
		or nameKind
		or AEQ.ClassifyKindByObjType(objType, extraTypeToKind)
	if not finalKind then
		return { isArcane = false, kind = nil, charges = 0, objType = objType }
	end

	return {
		isArcane = true,
		kind     = finalKind,
		charges  = math.max(0, tonumber(charges) or 0),
		objType  = objType,
	}
end

----------------------------------------------------------------
-- 3. Per-Character Metadata Persistence (DataStore)
-- Format: "kind:oid:objType;kind2:oid2:objType2"
----------------------------------------------------------------
function AEQ.LoadMeta(macroId)
	local meta = {}
	macroId = tonumber(macroId) or 0
	if macroId <= 0 or not Artemis or not Artemis.DataStore or not Artemis.DataStore.LoadString then
		return meta
	end
	local raw = Artemis.DataStore.LoadString(AEQ.META_KEY_PREFIX .. tostring(macroId), "")
	if type(raw) == "wstring" then
		raw = S(raw)
	end
	if type(raw) ~= "string" or raw == "" then
		return meta
	end
	for entry in string.gmatch(raw, "[^;]+") do
		local k, oidStr, typeStr = string.match(entry, "^([%a_]+):(%d+):(%d+)$")
		if k and AEQ.KIND_DEFS[k] then
			meta[k] = {
				oid     = tonumber(oidStr) or 0,
				objType = tonumber(typeStr) or 0,
			}
		end
	end
	return meta
end

function AEQ.SaveMeta(macroId, meta)
	macroId = tonumber(macroId) or 0
	if macroId <= 0 or not Artemis or not Artemis.DataStore or not Artemis.DataStore.SaveString then
		return
	end
	local parts = {}
	if type(meta) == "table" then
		for i = 1, #AEQ.KIND_ORDER do
			local k = AEQ.KIND_ORDER[i]
			local info = meta[k]
			if type(info) == "table" then
				parts[#parts + 1] = string.format("%s:%d:%d", k, tonumber(info.oid) or 0, tonumber(info.objType) or 0)
			end
		end
	end
	Artemis.DataStore.SaveString(AEQ.META_KEY_PREFIX .. tostring(macroId), table.concat(parts, ";"))
end

function AEQ.ClearMeta(macroId)
	AEQ.SaveMeta(macroId, {})
end

local function BuildExtraTypeToKindMap(meta)
	local map = {}
	if type(meta) == "table" then
		for k, info in pairs(meta) do
			local ot = (type(info) == "table") and (tonumber(info.objType) or 0) or 0
			if ot > 0 and AEQ.KIND_DEFS[k] then
				map[ot] = k
			end
		end
	end
	return map
end

----------------------------------------------------------------
-- 4. Runner Macro Inspection, Creation, Sync & Cleanup
----------------------------------------------------------------
function AEQ.IsRunnerMacroIndex(macroIndex)
	macroIndex = tonumber(macroIndex) or 0
	if macroIndex <= 0 then return false end
	local barId = StaticMacroBarId()
	local nameW = UserActionMacroGetName and UserActionMacroGetName(barId, macroIndex)
	if nameW and nameW == AEQ.RUNNER_MACRO_NAME then
		return true
	end
	local step1 = ReadSlotSpeechUtf8(barId, macroIndex, 1)
	if step1 ~= "" and string.find(step1, "Artemis.ArcaneEquip.PrepareRunner", 1, true) ~= nil then
		return true
	end
	return false
end

function AEQ.ResolveRunnerMacroIndex(macroId)
	macroId = tonumber(macroId) or 0
	if macroId <= 0 or not MacroSystemGetMacroIndexById then return 0 end
	local mIdx = tonumber(MacroSystemGetMacroIndexById(macroId)) or 0
	if mIdx > 0 and AEQ.IsRunnerMacroIndex(mIdx) then
		return mIdx
	end
	return 0
end

function AEQ.InspectSlot(hotbarId, itemIndex, subIndex)
	hotbarId  = tonumber(hotbarId) or 0
	itemIndex = tonumber(itemIndex) or 0
	subIndex  = tonumber(subIndex) or 0
	if hotbarId <= 0 or itemIndex <= 0 then return nil end

	local staticMacroId = StaticMacroBarId()

	-- Case A: Direct runner macro inspection (e.g. Hotbar.ItemMouseOver converted TYPE_MACRO_REFERENCE -> STATIC_MACRO_ID)
	if hotbarId == staticMacroId and subIndex == 0 and AEQ.IsRunnerMacroIndex(itemIndex) then
		local mId = SafeActId(staticMacroId, itemIndex, 0)
		return {
			actionId   = AEQ.ACTION_ID,
			macroIndex = itemIndex,
			macroId    = mId,
			isRunner   = true,
		}
	end

	local actType = SafeActType(hotbarId, itemIndex, subIndex)
	local actId   = SafeActId(hotbarId, itemIndex, subIndex)

	-- Case B: Hotbar slot referencing ArcaneEquip_Auto runner macro
	if SystemData and SystemData.UserAction and actType == SystemData.UserAction.TYPE_MACRO_REFERENCE then
		local mIdx = AEQ.ResolveRunnerMacroIndex(actId)
		if mIdx > 0 then
			return {
				actionId   = AEQ.ACTION_ID,
				macroIndex = mIdx,
				macroId    = actId,
				isRunner   = true,
			}
		end
		return nil
	end

	-- Case C: Raw Action 5763 command slot before migration
	if actId == AEQ.ACTION_ID then
		return {
			actionId   = AEQ.ACTION_ID,
			macroIndex = 0,
			macroId    = 0,
			isRunner   = false,
		}
	end
	local sp = ReadSlotSpeechUtf8(hotbarId, itemIndex, subIndex)
	if sp ~= "" and string.find(sp, "Artemis.ArcaneEquip", 1, true) ~= nil then
		return {
			actionId   = AEQ.ACTION_ID,
			macroIndex = 0,
			macroId    = 0,
			isRunner   = false,
		}
	end
	return nil
end

function AEQ.IsRunnerSlot(hotbarId, itemIndex, subIndex)
	local info = AEQ.InspectSlot(hotbarId, itemIndex, subIndex)
	return (info ~= nil and info.isRunner == true)
end

function AEQ.IsArcaneEquipSlot(hotbarId, itemIndex, subIndex)
	return AEQ.InspectSlot(hotbarId, itemIndex, subIndex) ~= nil
end

function AEQ.ReadStep2EquipItems(macroIndex)
	local items = {}
	macroIndex = tonumber(macroIndex) or 0
	if macroIndex <= 0 or not UserActionEquipItemsGetNumItems or not UserActionEquipItemsGetItem then
		return items
	end
	local barId = StaticMacroBarId()
	local cnt = tonumber(UserActionEquipItemsGetNumItems(barId, macroIndex, 2)) or 0
	for i = 0, cnt - 1 do
		local oid = tonumber(UserActionEquipItemsGetItem(barId, macroIndex, 2, i)) or 0
		if oid > 0 and oid ~= -1 then
			items[#items + 1] = oid
		end
	end
	return items
end

function AEQ.PopulateRunnerMacro(macroIndex, preserveStep2)
	macroIndex = tonumber(macroIndex) or 0
	if macroIndex <= 0 or not SystemData or not SystemData.UserAction or not UserActionMacroAddNewAction then
		return 0
	end
	AEQ.IsPopulatingMacro = true
	local barId = StaticMacroBarId()
	local macroId = SafeActId(barId, macroIndex, 0)
	local numActions = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, macroIndex))) or 0

	local hasValidStep2 = preserveStep2
		and numActions >= 2
		and SafeActType(barId, macroIndex, 2) == SystemData.UserAction.TYPE_EQUIP_ITEMS

	if not hasValidStep2 then
		if UserActionMacroRemoveAction and numActions >= 1 then
			for i = numActions, 1, -1 do
				pcall(UserActionMacroRemoveAction, barId, macroIndex, i)
			end
		end
		-- Step 1: Lua preparation script (runs cleanly on both click & hotkey)
		pcall(UserActionMacroAddNewAction, barId, macroIndex, SystemData.UserAction.TYPE_SPEECH_USER_COMMAND, AEQ.ACTION_ID, 0)
		-- Step 2: Standard C++ native Equip Items (instant mass equip)
		pcall(UserActionMacroAddNewAction, barId, macroIndex, SystemData.UserAction.TYPE_EQUIP_ITEMS, 1, 0)
	else
		-- Remove any stray steps beyond Step 2
		if UserActionMacroRemoveAction and numActions > 2 then
			for i = numActions, 3, -1 do
				pcall(UserActionMacroRemoveAction, barId, macroIndex, i)
			end
		end
	end

	local step1Cmd = string.format("script Artemis.ArcaneEquip.PrepareRunner(%d)", macroId)
	if UserActionSpeechSetText then
		pcall(UserActionSpeechSetText, barId, macroIndex, 1, StringToWString(step1Cmd))
	end
	if UserActionMacroSetName then
		pcall(UserActionMacroSetName, barId, macroIndex, AEQ.RUNNER_MACRO_NAME)
	end
	if UserActionMacroSetRepeatEnabled then
		pcall(UserActionMacroSetRepeatEnabled, barId, macroIndex, false)
	end
	if UserActionSetIconId then
		pcall(UserActionSetIconId, barId, macroIndex, 0, AEQ.ICON_ID)
	end

	AEQ.IsPopulatingMacro = false
	return macroId
end

function AEQ.CleanupOrphanedRunnerMacros()
	if AEQ.IsPopulatingMacro or not MacroSystemGetNumMacros or not MacroSystemDeleteMacroItem or not SystemData or not SystemData.UserAction then
		return
	end
	local referencedMacroIds = {}
	if HotbarHasItem then
		for _, hbId in ipairs(CollectActiveHotbarIds()) do
			for slot = 1, 12 do
				if HotbarHasItem(hbId, slot) then
					if SafeActType(hbId, slot, 0) == SystemData.UserAction.TYPE_MACRO_REFERENCE then
						local mId = SafeActId(hbId, slot, 0)
						if mId > 0 then
							referencedMacroIds[mId] = true
						end
					end
				end
			end
		end
	end

	local barId = StaticMacroBarId()
	local numMacros = tonumber(MacroSystemGetNumMacros()) or 0
	local deletedAny = false
	for mIdx = numMacros, 1, -1 do
		local mName = UserActionMacroGetName and UserActionMacroGetName(barId, mIdx) or L""
		if mName == AEQ.RUNNER_MACRO_NAME then
			local mId = SafeActId(barId, mIdx, 0)
			if mId <= 0 or not referencedMacroIds[mId] then
				if mId > 0 then
					AEQ.ClearMeta(mId)
				end
				pcall(MacroSystemDeleteMacroItem, mIdx)
				deletedAny = true
			end
		end
	end

	if deletedAny and MacroWindow and MacroWindow.DisplayMacroList and DoesWindowNameExist and DoesWindowNameExist("MacroWindow") and WindowGetShowing("MacroWindow") then
		pcall(MacroWindow.DisplayMacroList)
	end
end

function AEQ.EnsureSlotRunnerMacro(hotbarId, itemIndex)
	hotbarId  = tonumber(hotbarId) or 0
	itemIndex = tonumber(itemIndex) or 0
	if hotbarId <= 0 or itemIndex <= 0 or not SystemData or not SystemData.UserAction then
		return false, 0, 0
	end
	if not MacroSystemAddMacroItem or not HotbarCreateNewAction then
		return false, 0, 0
	end

	local barId = StaticMacroBarId()
	local curType = SafeActType(hotbarId, itemIndex, 0)
	local curActId = SafeActId(hotbarId, itemIndex, 0)
	local reuseMacroIdx = 0

	-- Reuse existing ArcaneEquip_Auto macro on this slot ONLY if no other slot shares the same macroId
	if curType == SystemData.UserAction.TYPE_MACRO_REFERENCE and curActId > 0 and MacroSystemGetMacroIndexById then
		local candIdx = tonumber(MacroSystemGetMacroIndexById(curActId)) or 0
		if candIdx > 0 and AEQ.IsRunnerMacroIndex(candIdx) then
			local sharedElsewhere = false
			if HotbarHasItem then
				for _, hbId in ipairs(CollectActiveHotbarIds()) do
					for s = 1, 12 do
						if not (hbId == hotbarId and s == itemIndex) and HotbarHasItem(hbId, s) then
							if SafeActType(hbId, s, 0) == SystemData.UserAction.TYPE_MACRO_REFERENCE
								and SafeActId(hbId, s, 0) == curActId then
								sharedElsewhere = true
								break
							end
						end
					end
					if sharedElsewhere then break end
				end
			end
			if not sharedElsewhere then
				reuseMacroIdx = candIdx
			end
		end
	end

	local macroIdx = reuseMacroIdx
	if macroIdx <= 0 then
		macroIdx = tonumber(MacroSystemAddMacroItem()) or 0
		if macroIdx <= 0 then
			return false, 0, 0
		end
		if UserActionMacroSetName then
			pcall(UserActionMacroSetName, barId, macroIdx, AEQ.RUNNER_MACRO_NAME)
		end
	end

	local macroId = AEQ.PopulateRunnerMacro(macroIdx, reuseMacroIdx > 0)
	if not macroId or macroId <= 0 then
		return false, 0, 0
	end

	if reuseMacroIdx <= 0 then
		pcall(
			HotbarCreateNewAction,
			SystemData.UserAction.TYPE_MACRO_REFERENCE,
			macroId,
			AEQ.ICON_ID,
			hotbarId,
			itemIndex
		)
	end

	local element = "Hotbar" .. tostring(hotbarId) .. "Button" .. tostring(itemIndex)
	if DoesWindowNameExist and DoesWindowNameExist(element) then
		if Hotbar and Hotbar.SetHotbarItem then
			pcall(Hotbar.SetHotbarItem, hotbarId, itemIndex)
		elseif HotbarSystem and HotbarSystem.RegisterAction then
			pcall(HotbarSystem.RegisterAction, element, hotbarId, itemIndex, 0)
		end
		if HotbarSystem and HotbarSystem.SetHotbarIcon then
			pcall(HotbarSystem.SetHotbarIcon, element, AEQ.ICON_ID)
		end
	end

	if MacroWindow and MacroWindow.DisplayMacroList and DoesWindowNameExist and DoesWindowNameExist("MacroWindow") and WindowGetShowing("MacroWindow") then
		pcall(MacroWindow.DisplayMacroList)
	end

	AEQ.CleanupOrphanedRunnerMacros()
	return true, macroIdx, macroId
end

function AEQ.OnActionDroppedToSlot(hotbarId, itemIndex, subIndex, actionId)
	if (tonumber(actionId) or 0) ~= AEQ.ACTION_ID or (tonumber(subIndex) or 0) ~= 0 then
		return false
	end
	local ok, mIdx = AEQ.EnsureSlotRunnerMacro(hotbarId, itemIndex)
	if ok and mIdx > 0 then
		AEQ.OpenEquipEditorForSlot(hotbarId, itemIndex)
		return true
	end
	return false
end

function AEQ.OpenEquipEditorForSlot(hotbarId, itemIndex)
	hotbarId  = tonumber(hotbarId) or 0
	itemIndex = tonumber(itemIndex) or 0
	if hotbarId <= 0 or itemIndex <= 0 then return false end

	local info = AEQ.InspectSlot(hotbarId, itemIndex, 0)
	local mIdx = info and info.macroIndex or 0
	if mIdx <= 0 then
		local ok, createdIdx = AEQ.EnsureSlotRunnerMacro(hotbarId, itemIndex)
		if not ok or createdIdx <= 0 then return false end
		mIdx = createdIdx
	end

	local slotWin = "Hotbar" .. tostring(hotbarId) .. "Button" .. tostring(itemIndex)
	if ActionEditWindow and ActionEditWindow.OpenEditWindow and SystemData and SystemData.UserAction then
		ActionEditWindow.OpenEditWindow(
			SystemData.UserAction.TYPE_EQUIP_ITEMS,
			slotWin,
			StaticMacroBarId(),
			mIdx,
			2,
			1
		)
		return true
	end
	return false
end

-- Synchronizes Arcane metadata whenever Step 2 is edited via ActionEditWindow.
--   editAction: "clear" | "remove" | "add" | "add_equipped" | nil
function AEQ.OnStep2Edited(macroIdx, editAction, removedOid)
	macroIdx = tonumber(macroIdx) or 0
	if macroIdx <= 0 or not AEQ.IsRunnerMacroIndex(macroIdx) then
		return
	end
	local barId = StaticMacroBarId()
	local macroId = SafeActId(barId, macroIdx, 0)
	if macroId <= 0 then return end

	if editAction == "clear" then
		AEQ.ClearMeta(macroId)
		return
	end

	local prevMeta = AEQ.LoadMeta(macroId)
	local extraTypeMap = BuildExtraTypeToKindMap(prevMeta)
	local stepItems = AEQ.ReadStep2EquipItems(macroIdx)

	local foundInStep = {}
	for i = 1, #stepItems do
		local oid = stepItems[i]
		local insp = AEQ.InspectArcaneItem(oid, true, true, extraTypeMap)
		if insp.isArcane and insp.kind then
			foundInStep[insp.kind] = { oid = oid, objType = insp.objType }
		end
	end

	local newMeta = {}
	if editAction == "remove" then
		-- Preserve previously tracked kinds EXCEPT the explicitly removed one (unless another item of same kind remains in Step 2)
		local remOid = tonumber(removedOid) or 0
		local removedKind = nil
		if remOid > 0 then
			local remInsp = AEQ.InspectArcaneItem(remOid, true, false, extraTypeMap)
			if remInsp.isArcane and remInsp.kind then
				removedKind = remInsp.kind
			else
				for k, v in pairs(prevMeta) do
					if tonumber(v.oid) == remOid then
						removedKind = k
						break
					end
				end
			end
		end
		for k, v in pairs(prevMeta) do
			if k ~= removedKind then
				newMeta[k] = v
			end
		end
		for k, v in pairs(foundInStep) do
			newMeta[k] = v
		end
	else
		-- "add" / "add_equipped" / generic: merge existing tracked kinds (keeps out-of-stock tracked kinds alive) + update from Step 2
		for k, v in pairs(prevMeta) do
			newMeta[k] = v
		end
		for k, v in pairs(foundInStep) do
			newMeta[k] = v
		end
	end

	AEQ.SaveMeta(macroId, newMeta)
end

-- Fallback entry if a raw unmigrated Action 5763 slot is executed directly
function AEQ.OnRawActionExecuted()
	EmitWarning("【神秘装備】このスロットをホットバーへ再配置するか、右クリックから装備登録を開いて初期化してください。")
end

----------------------------------------------------------------
-- 5. Paperdoll & Backpack Tier-1 Scan + Runtime Preparation
----------------------------------------------------------------
local function GetEquippedItemsByPaperdoll(playerId)
	local worn = {}
	if playerId <= 0 or not WindowData or not WindowData.Paperdoll then
		return worn
	end
	local pd = WindowData.Paperdoll[playerId]
	local tempReg = false
	if (not pd or not pd.numSlots or pd.numSlots <= 0) and RegisterWindowData then
		pcall(RegisterWindowData, WindowData.Paperdoll.Type, playerId)
		pd = WindowData.Paperdoll[playerId]
		tempReg = true
	end
	if pd then
		local maxSlots = tonumber(pd.numSlots) or 19
		for s = 1, maxSlots do
			local slotInfo = pd[s]
			local oid = slotInfo and tonumber(slotInfo.slotId) or 0
			if oid > 0 then
				worn[#worn + 1] = oid
			end
		end
	end
	if tempReg and UnregisterWindowData then
		local pdWin = "PaperdollWindow" .. tostring(playerId)
		if not (DoesWindowNameExist and DoesWindowNameExist(pdWin)) then
			pcall(UnregisterWindowData, WindowData.Paperdoll.Type, playerId)
		end
	end
	return worn
end

-- Scans ONLY main backpack tier 1 (ContainedItems) for Arcane items matching filterKinds (or all 4 kinds if nil).
local function ScanBackpackTier1Arcane(filterKinds, allowSyncOpl, preferLiveOpl, extraTypeMap)
	local bpId = ResolveMainBackpackId()
	local bestByKind = {}
	local statsByKind = {}
	if bpId <= 0 or not WindowData or not WindowData.ContainerWindow then
		return bestByKind, statsByKind
	end
	local cont = WindowData.ContainerWindow[bpId]
	if not cont or type(cont.ContainedItems) ~= "table" then
		return bestByKind, statsByKind
	end

	local items = cont.ContainedItems
	for i = 1, #items do
		local entry = items[i]
		local oid = entry and tonumber(entry.objectId) or 0
		if oid > 0 then
			local insp = AEQ.InspectArcaneItem(oid, allowSyncOpl, preferLiveOpl, extraTypeMap)
			if insp.isArcane and insp.kind and (not filterKinds or filterKinds[insp.kind]) then
				local k = insp.kind
				local st = statsByKind[k]
				if not st then
					st = { chargedCount = 0, zeroCount = 0, minCharge = nil, totalCharge = 0 }
					statsByKind[k] = st
				end
				if insp.charges >= 1 then
					st.chargedCount = st.chargedCount + 1
					st.totalCharge  = st.totalCharge + insp.charges
					if st.minCharge == nil or insp.charges < st.minCharge then
						st.minCharge = insp.charges
					end
					local curBest = bestByKind[k]
					if (not curBest)
						or (insp.charges < curBest.charges)
						or (insp.charges == curBest.charges and oid < curBest.oid)
					then
						bestByKind[k] = {
							oid     = oid,
							objType = insp.objType,
							charges = insp.charges,
						}
					end
				else
					st.zeroCount = st.zeroCount + 1
				end
			end
		end
	end

	return bestByKind, statsByKind
end

-- Executed by Runner Macro Step 1 immediately before C++ native Step 2 (TYPE_EQUIP_ITEMS)
function AEQ.PrepareRunner(macroId)
	macroId = tonumber(macroId) or 0
	if macroId <= 0 then return end
	local mIdx = AEQ.ResolveRunnerMacroIndex(macroId)
	if mIdx <= 0 then return end

	-- [BUG-601] Suppress false RareDropAlert when swapped-off gear returns to backpack
	if Artemis and Artemis.RareDropAlert then
		if Artemis.RareDropAlert.SeedEquippedItems then
			pcall(Artemis.RareDropAlert.SeedEquippedItems)
		end
		if Artemis.RareDropAlert.NotifyTradeOrShopActivity then
			pcall(Artemis.RareDropAlert.NotifyTradeOrShopActivity, "equip_swap", 3.0)
		end
	end

	local barId = StaticMacroBarId()
	local meta = AEQ.LoadMeta(macroId)
	local extraTypeMap = BuildExtraTypeToKindMap(meta)
	local step2Items = AEQ.ReadStep2EquipItems(mIdx)

	local requiredKinds = {}
	local step2ByKind = {}
	local step2Set = {}

	for i = 1, #step2Items do
		local oid = step2Items[i]
		step2Set[oid] = true
		local insp = AEQ.InspectArcaneItem(oid, true, true, extraTypeMap)
		if insp.isArcane and insp.kind then
			requiredKinds[insp.kind] = true
			step2ByKind[insp.kind] = step2ByKind[insp.kind] or {}
			table.insert(step2ByKind[insp.kind], oid)
			meta[insp.kind] = {
				oid     = oid,
				objType = (insp.objType and insp.objType > 0) and insp.objType or ((meta[insp.kind] and meta[insp.kind].objType) or 0),
			}
		else
			-- Also catch destroyed/missing serials previously recorded as an Arcane kind
			for k, mInfo in pairs(meta) do
				if tonumber(mInfo.oid) == oid then
					requiredKinds[k] = true
					step2ByKind[k] = step2ByKind[k] or {}
					table.insert(step2ByKind[k], oid)
				end
			end
		end
	end

	-- Keep all previously registered Arcane kinds even if original item was destroyed and disappeared from Step 2
	for k, _ in pairs(meta) do
		if AEQ.KIND_DEFS[k] then
			requiredKinds[k] = true
		end
	end

	local hasAnyRequired = false
	for _, _ in pairs(requiredKinds) do
		hasAnyRequired = true
		break
	end
	if not hasAnyRequired then
		return
	end

	extraTypeMap = BuildExtraTypeToKindMap(meta)

	-- Rule 3: Check currently equipped items first (keep equipped Arcane piece if charges >= 1)
	local wornValidByKind = {}
	local playerId = GetPlayerId()
	if playerId > 0 then
		local wornOids = GetEquippedItemsByPaperdoll(playerId)
		for i = 1, #wornOids do
			local oid = wornOids[i]
			local insp = AEQ.InspectArcaneItem(oid, true, true, extraTypeMap)
			if insp.isArcane and insp.kind and requiredKinds[insp.kind] and insp.charges >= 1 then
				wornValidByKind[insp.kind] = {
					oid     = oid,
					objType = insp.objType,
					charges = insp.charges,
				}
			end
		end
	end

	-- Rule 2 & 4: Scan ONLY main backpack tier 1 for kinds not already satisfied by worn gear
	local needScanKinds = {}
	local needScanAny = false
	for k, _ in pairs(requiredKinds) do
		if not wornValidByKind[k] then
			needScanKinds[k] = true
			needScanAny = true
		end
	end

	local bestByKind = {}
	if needScanAny then
		bestByKind = ScanBackpackTier1Arcane(needScanKinds, true, true, extraTypeMap)
	end

	-- Apply serial swaps into Step 2 before C++ executes TYPE_EQUIP_ITEMS
	local missingLabels = {}
	for i = 1, #AEQ.KIND_ORDER do
		local k = AEQ.KIND_ORDER[i]
		if requiredKinds[k] then
			local chosen = wornValidByKind[k] or bestByKind[k]
			local oldList = step2ByKind[k] or {}

			if chosen then
				for j = 1, #oldList do
					local oldOid = oldList[j]
					if oldOid ~= chosen.oid and UserActionEquipItemsRemoveItem then
						pcall(UserActionEquipItemsRemoveItem, barId, mIdx, 2, oldOid)
						step2Set[oldOid] = nil
					end
				end
				if not step2Set[chosen.oid] and UserActionEquipItemsAddItem then
					local useType = (chosen.objType and chosen.objType > 0)
						and chosen.objType
						or ((meta[k] and tonumber(meta[k].objType)) or 0)
					pcall(UserActionEquipItemsAddItem, barId, mIdx, 2, chosen.oid, useType)
					step2Set[chosen.oid] = true
				end
				meta[k] = {
					oid     = chosen.oid,
					objType = (chosen.objType and chosen.objType > 0) and chosen.objType or ((meta[k] and meta[k].objType) or 0),
				}
			else
				-- Out of stock: remove 0-charge / dead serials from Step 2 so C++ never equips a 0-charge piece,
				-- while preserving meta[k] so newly stocked charged items auto-recover next run.
				for j = 1, #oldList do
					local oldOid = oldList[j]
					if UserActionEquipItemsRemoveItem then
						pcall(UserActionEquipItemsRemoveItem, barId, mIdx, 2, oldOid)
						step2Set[oldOid] = nil
					end
				end
				missingLabels[#missingLabels + 1] = AEQ.KIND_DEFS[k].label
			end
		end
	end

	AEQ.SaveMeta(macroId, meta)

	if #missingLabels > 0 then
		for i = 1, #missingLabels do
			EmitWarning(string.format("【神秘装備】「%s」の残チャージあり在庫がバックパック(第1階層)にありません。", missingLabels[i]))
		end
	end
end

----------------------------------------------------------------
-- 6. Hotbar Context Menu & Rich Tooltip
----------------------------------------------------------------
function AEQ.AppendSlotContextMenu(param)
	if not param or not param.HotbarId or not param.ItemIndex then return false end
	if not AEQ.IsArcaneEquipSlot(param.HotbarId, param.ItemIndex, 0) then
		return false
	end
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("★ 装備登録を編集 (神秘装備は自動チャージ選択)"),
		0,
		"artemis_aeq_edit_equip",
		param,
		false
	)
	ContextMenu.CreateLuaContextMenuItemWithString(
		W("★ 神秘自動枠の記録をリセット"),
		0,
		"artemis_aeq_reset_meta",
		param,
		false
	)
	return true
end

function AEQ.HandleContextMenuReturnCode(returnCode, param)
	if returnCode == "artemis_aeq_edit_equip" and param and param.HotbarId and param.ItemIndex then
		AEQ.OpenEquipEditorForSlot(param.HotbarId, param.ItemIndex)
		return true
	elseif returnCode == "artemis_aeq_reset_meta" and param and param.HotbarId and param.ItemIndex then
		local info = AEQ.InspectSlot(param.HotbarId, param.ItemIndex, 0)
		if info and info.macroId and info.macroId > 0 then
			AEQ.ClearMeta(info.macroId)
			if info.macroIndex and info.macroIndex > 0 then
				-- Re-sync only currently present Step 2 items (drops orphaned/out-of-stock tracked kinds)
				local stepItems = AEQ.ReadStep2EquipItems(info.macroIndex)
				local freshMeta = {}
				for i = 1, #stepItems do
					local oid = stepItems[i]
					local insp = AEQ.InspectArcaneItem(oid, true, false, nil)
					if insp.isArcane and insp.kind then
						freshMeta[insp.kind] = { oid = oid, objType = insp.objType }
					end
				end
				AEQ.SaveMeta(info.macroId, freshMeta)
			end
			EmitInfo("【神秘装備】神秘自動選択の保持記録をリセットしました。")
		end
		return true
	end
	return false
end

function AEQ.GetHoverSummary(hotbarId, itemIndex)
	local info = AEQ.InspectSlot(hotbarId, itemIndex, 0)
	if not info then return nil end

	local stepItems = (info.macroIndex and info.macroIndex > 0) and AEQ.ReadStep2EquipItems(info.macroIndex) or {}
	local meta = (info.macroId and info.macroId > 0) and AEQ.LoadMeta(info.macroId) or {}
	local extraTypeMap = BuildExtraTypeToKindMap(meta)

	local trackedKinds = {}
	local trackedCount = 0
	for i = 1, #AEQ.KIND_ORDER do
		local k = AEQ.KIND_ORDER[i]
		if meta[k] then
			trackedKinds[k] = true
			trackedCount = trackedCount + 1
		end
	end
	for i = 1, #stepItems do
		local insp = AEQ.InspectArcaneItem(stepItems[i], false, false, extraTypeMap)
		if insp.isArcane and insp.kind and not trackedKinds[insp.kind] then
			trackedKinds[insp.kind] = true
			trackedCount = trackedCount + 1
		end
	end

	local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local arcaneLines = {}
	if trackedCount > 0 then
		-- O(1) cache-only scan for hover panel (zero OPL packet burst on mouseover)
		local _, bpStats = ScanBackpackTier1Arcane(trackedKinds, false, false, extraTypeMap)
		local wornCharges = {}
		local pid = GetPlayerId()
		if pid > 0 and WindowData and WindowData.Paperdoll and WindowData.Paperdoll[pid] then
			local pd = WindowData.Paperdoll[pid]
			local maxSlots = tonumber(pd.numSlots) or 19
			for s = 1, maxSlots do
				local slotInfo = pd[s]
				local oid = slotInfo and tonumber(slotInfo.slotId) or 0
				if oid > 0 then
					local insp = AEQ.InspectArcaneItem(oid, false, false, extraTypeMap)
					if insp.isArcane and insp.kind and trackedKinds[insp.kind] then
						wornCharges[insp.kind] = insp.charges
					end
				end
			end
		end

		local segs = {}
		for i = 1, #AEQ.KIND_ORDER do
			local k = AEQ.KIND_ORDER[i]
			if trackedKinds[k] then
				local lbl = isEn and (AEQ.KIND_DEFS[k].enLabel or AEQ.KIND_DEFS[k].label) or AEQ.KIND_DEFS[k].label
				local st = bpStats[k]
				local wornCh = wornCharges[k]
				local hasWorn = (wornCh ~= nil and wornCh >= 1)
				if st and st.chargedCount > 0 then
					if hasWorn then
						segs[#segs + 1] = isEn
							and string.format("%s:%d(min %dch)/Worn %dch", lbl, st.chargedCount, st.minCharge or 0, wornCh)
							or  string.format("%s:残%d(最少%dch)/装着%dch", lbl, st.chargedCount, st.minCharge or 0, wornCh)
					else
						segs[#segs + 1] = isEn
							and string.format("%s:%d(min %dch)", lbl, st.chargedCount, st.minCharge or 0)
							or  string.format("%s:残%d(最少%dch)", lbl, st.chargedCount, st.minCharge or 0)
					end
				else
					if hasWorn then
						segs[#segs + 1] = isEn
							and string.format("%s:0/Worn %dch", lbl, wornCh)
							or  string.format("%s:在庫0/装着%dch", lbl, wornCh)
					else
						segs[#segs + 1] = isEn
							and string.format("%s:No Stock", lbl)
							or  string.format("%s:在庫なし", lbl)
					end
				end
			end
		end

		if #segs <= 2 then
			arcaneLines[1] = (isEn and "Arcane: " or "神秘在庫: ") .. table.concat(segs, " | ")
		else
			arcaneLines[1] = (isEn and "Arcane: " or "神秘在庫: ") .. table.concat({ segs[1], segs[2] }, " | ")
			local rest = {}
			for j = 3, #segs do rest[#rest + 1] = segs[j] end
			arcaneLines[2] = "  " .. table.concat(rest, " | ")
		end
	end

	return {
		title        = isEn and "Arcane Auto-Equip" or "神秘装備対応・一括装備",
		items        = stepItems,
		arcaneLines  = arcaneLines,
		trackedCount = trackedCount,
	}
end

function AEQ.ShowSlotTooltip(windowName, slotWin, hotbarId, itemIndex, bindingText)
	local info = AEQ.InspectSlot(hotbarId, itemIndex, 0)
	if not info then return false end

	-- BUG-593: Delegate to Plan-C 2-column rich equip hover panel when available
	if Artemis and Artemis.EquipPreviewTooltip and Artemis.EquipPreviewTooltip.ShowPanel then
		local sum = AEQ.GetHoverSummary(hotbarId, itemIndex)
		if sum then
			return Artemis.EquipPreviewTooltip.ShowPanel({
				anchorWin   = (slotWin and DoesWindowNameExist(slotWin)) and slotWin or windowName,
				title       = sum.title,
				items       = sum.items,
				arcaneLines = sum.arcaneLines,
				bindingText = bindingText,
			})
		end
	end

	local stepItems = (info.macroIndex and info.macroIndex > 0) and AEQ.ReadStep2EquipItems(info.macroIndex) or {}
	local meta = (info.macroId and info.macroId > 0) and AEQ.LoadMeta(info.macroId) or {}
	local extraTypeMap = BuildExtraTypeToKindMap(meta)

	local trackedKinds = {}
	local trackedCount = 0
	for i = 1, #AEQ.KIND_ORDER do
		local k = AEQ.KIND_ORDER[i]
		if meta[k] then
			trackedKinds[k] = true
			trackedCount = trackedCount + 1
		end
	end
	for i = 1, #stepItems do
		local insp = AEQ.InspectArcaneItem(stepItems[i], false, false, extraTypeMap)
		if insp.isArcane and insp.kind and not trackedKinds[insp.kind] then
			trackedKinds[insp.kind] = true
			trackedCount = trackedCount + 1
		end
	end

	local bodyLines = {
		"アクセサリやマナ回復装備と神秘装備 4 種をまとめて一括装備します。",
		string.format("登録装備数: %d 点（神秘自動枠: %d 種）", #stepItems, trackedCount),
	}

	if trackedCount > 0 then
		-- O(1) cache-only scan for tooltip (zero OPL packet burst on mouseover)
		local _, bpStats = ScanBackpackTier1Arcane(trackedKinds, false, false, extraTypeMap)
		local wornCharges = {}
		local pid = GetPlayerId()
		if pid > 0 and WindowData and WindowData.Paperdoll and WindowData.Paperdoll[pid] then
			local pd = WindowData.Paperdoll[pid]
			local maxSlots = tonumber(pd.numSlots) or 19
			for s = 1, maxSlots do
				local slotInfo = pd[s]
				local oid = slotInfo and tonumber(slotInfo.slotId) or 0
				if oid > 0 then
					local insp = AEQ.InspectArcaneItem(oid, false, false, extraTypeMap)
					if insp.isArcane and insp.kind and trackedKinds[insp.kind] then
						wornCharges[insp.kind] = insp.charges
					end
				end
			end
		end

		bodyLines[#bodyLines + 1] = ""
		for i = 1, #AEQ.KIND_ORDER do
			local k = AEQ.KIND_ORDER[i]
			if trackedKinds[k] then
				local lbl = AEQ.KIND_DEFS[k].label
				local st = bpStats[k]
				local wornCh = wornCharges[k]
				local hasWorn = (wornCh ~= nil and wornCh >= 1)
				if st and st.chargedCount > 0 then
					if hasWorn then
						bodyLines[#bodyLines + 1] = string.format(
							"・%s: 残あり %d個 (最少 %dch / 合計 %dch) / 装着中 %dch維持",
							lbl,
							st.chargedCount,
							st.minCharge or 0,
							st.totalCharge or 0,
							wornCh
						)
					else
						bodyLines[#bodyLines + 1] = string.format(
							"・%s: 残あり %d個 (最少 %dch / 合計 %dch)",
							lbl,
							st.chargedCount,
							st.minCharge or 0,
							st.totalCharge or 0
						)
					end
				else
					if hasWorn then
						bodyLines[#bodyLines + 1] = string.format("・%s: 残あり在庫なし / 装着中 %dch維持", lbl, wornCh)
					else
						bodyLines[#bodyLines + 1] = string.format("・%s: 残あり在庫なし", lbl)
					end
				end
			end
		end
	else
		bodyLines[#bodyLines + 1] = "※ 神秘装備（ローブ・クローク・レザーグローブ・ロングブーツ）を登録すると、残チャージ最少の個体を自動選択します。"
	end

	bodyLines[#bodyLines + 1] = ""
	bodyLines[#bodyLines + 1] = "[右クリック] 装備登録を編集"

	if ItemProperties and ItemProperties.SetActiveItem then
		ItemProperties.SetActiveItem({
			windowName = windowName or slotWin or "ActionsWindow",
			itemId     = AEQ.ACTION_ID,
			detail     = ItemProperties.DETAIL_LONG,
			itemType   = WindowData.ItemProperties.TYPE_WSTRINGDATA,
			binding    = bindingText or L"",
			title      = W("神秘装備対応・一括装備 (自動チャージ選択)"),
			body       = W(table.concat(bodyLines, "\n")),
		})
		return true
	end
	return false
end

----------------------------------------------------------------
-- 7. ActionsWindow Registration & Lifecycle
----------------------------------------------------------------
function AEQ.RegisterActionData()
	if not ActionsWindow or not ActionsWindow.ActionData then return end
	local speechCmdType = (SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_USER_COMMAND) or 56

	ActionsWindow.ActionData[AEQ.ACTION_ID] = {
		type           = speechCmdType,
		inActionWindow = true,
		iconId         = AEQ.ICON_ID,
		nameTid        = nil,
		detailTid      = nil,
		nameString     = W("神秘装備対応・一括装備"),
		detailString   = W("アクセサリ・マナ回復装備と神秘装備4種（ローブ・クローク・レザーグローブ・ロングブーツ）を一括装備します。神秘装備は装着中の残チャージ品を維持しつつ、バックパック第1階層から残チャージ最少(>=1)の個体を自動選択します。"),
		callback       = L"script Artemis.ArcaneEquip.OnRawActionExecuted()",
		searchKeywords = "arcane equip robe cloak leather gloves thigh boots charge auto vampiric embrace dress 神秘 装備 一括装備 ローブ クローク レザーグローブ ロングブーツ チャージ 自動 バンパイア 5763",
	}

	if ActionsWindow.Groups then
		-- Register in Group 4 (Equipment, right after Action 1 Equip Items) and Group 16 (Tools/Menu)
		local grp4 = ActionsWindow.Groups[4]
		if grp4 and type(grp4.index) == "table" then
			local found = false
			for i = 1, #grp4.index do
				if grp4.index[i] == AEQ.ACTION_ID then found = true; break end
			end
			if not found then
				local pos = (#grp4.index >= 1 and grp4.index[1] == 1) and 2 or 1
				table.insert(grp4.index, pos, AEQ.ACTION_ID)
			end
		end
		local grp16 = ActionsWindow.Groups[16]
		if grp16 and type(grp16.index) == "table" then
			local found = false
			for i = 1, #grp16.index do
				if grp16.index[i] == AEQ.ACTION_ID then found = true; break end
			end
			if not found then
				table.insert(grp16.index, 1, AEQ.ACTION_ID)
			end
		end
	end

	if ActionsWindow.DataInitialized and ActionsWindow.RebuildLookupCache then
		pcall(ActionsWindow.RebuildLookupCache)
	end
end

function AEQ.ScanAndMigrateSlots()
	if AEQ.IsPopulatingMacro or not SystemData or not SystemData.UserAction then
		return
	end
	if HotbarHasItem then
		for _, hbId in ipairs(CollectActiveHotbarIds()) do
			for slot = 1, 12 do
				if HotbarHasItem(hbId, slot) then
					local actType = SafeActType(hbId, slot, 0)
					local actId   = SafeActId(hbId, slot, 0)
					if actType ~= SystemData.UserAction.TYPE_MACRO_REFERENCE then
						local sp = ReadSlotSpeechUtf8(hbId, slot, 0)
						if actId == AEQ.ACTION_ID or (sp ~= "" and string.find(sp, "Artemis.ArcaneEquip.OnRawActionExecuted", 1, true)) then
							AEQ.EnsureSlotRunnerMacro(hbId, slot)
						end
					else
						local mIdx = AEQ.ResolveRunnerMacroIndex(actId)
						if mIdx > 0 then
							local barId = StaticMacroBarId()
							local numSteps = (UserActionMacroGetNumActions and tonumber(UserActionMacroGetNumActions(barId, mIdx))) or 0
							local step1 = ReadSlotSpeechUtf8(barId, mIdx, 1)
							if numSteps < 2 or not string.find(step1, "Artemis.ArcaneEquip.PrepareRunner", 1, true) then
								AEQ.PopulateRunnerMacro(mIdx, true)
							end
						end
					end
				end
			end
		end
	end
	AEQ.CleanupOrphanedRunnerMacros()
end

function AEQ.Initialize()
	if AEQ._Initialized then return end
	AEQ._Initialized = true
	AEQ.RegisterActionData()
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.After then
		Artemis.Scheduler.After(1.5, function()
			pcall(AEQ.ScanAndMigrateSlots)
		end)
	end
end

function AEQ.Shutdown()
	AEQ._Initialized = false
end
