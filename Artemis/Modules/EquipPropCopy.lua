----------------------------------------------------------------
-- Artemis Module: EquipPropCopy.lua (BUG-315 / Action 5756)
-- Copies character full equipment (19 Onion-compatible slots) OR
-- a single equipment / accessory / item's properties (1 line,
-- " / " separated) to Windows clipboard via UOUILauncher IPC.
--
-- Design goals:
--   * 100% Onion EquipInspector.lua compatible format
--   * Zero idle overhead (0.00ms when no target/copy job active)
--   * Leak-free WindowData registration & silent Paperdoll fetch
--   * Strict UTF-8 (BOM-less) & Artemis.W / Artemis.S safety
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.EquipPropCopy = Artemis.EquipPropCopy or {}

local EPC = Artemis.EquipPropCopy

EPC.ACTION_ID          = 5756
EPC.ICON_ID            = 890084
EPC.TARGET_TIMEOUT_SEC = 15.0
EPC.PD_WAIT_SEC        = 1.20
EPC.OPL_WAIT_SEC       = 1.20
EPC.MOBILE_ID_CUTOFF   = 1073741824 -- 0x40000000: UO protocol (< 0x40000000 = mobile, >= 0x40000000 = item)

-- Exact 19-slot order matching UOSA C++ WindowData.Paperdoll[id][1..19] & Onion EquipInspector.lua
EPC.OrderedSlots = {
	{ index = 4,  name = "右手" },
	{ index = 10, name = "左手" },
	{ index = 12, name = "タリスマン" },
	{ index = 1,  name = "頭" },
	{ index = 2,  name = "首" },
	{ index = 8,  name = "胴" },
	{ index = 3,  name = "腕" },
	{ index = 11, name = "手",   gargName = "キルト" },
	{ index = 6,  name = "脚" },
	{ index = 13, name = "靴",   gargName = "爪" },
	{ index = 5,  name = "指輪" },
	{ index = 9,  name = "腕輪" },
	{ index = 7,  name = "耳" },
	{ index = 17, name = "背中", gargName = "翼" },
	{ index = 18, name = "ローブ" },
	{ index = 16, name = "サッシュ" },
	{ index = 15, name = "腰" },
	{ index = 14, name = "シャツ" },
	{ index = 19, name = "スカート" },
}

local SLOT_BY_INDEX = {}
for i = 1, #EPC.OrderedSlots do
	local def = EPC.OrderedSlots[i]
	SLOT_BY_INDEX[def.index] = def
end

-- Unworn item slot-estimation rules (order matters: specific accessories/garments before general armor)
local UNWORN_SLOT_RULES = {
	{ slot = "指輪",       pats = { "ring", "指輪", "リング" } },
	{ slot = "腕輪",       pats = { "bracelet", "ブレスレット", "腕輪" } },
	{ slot = "耳",         pats = { "earring", "glasses", "spectacles", "goggles", "イヤリング", "耳飾り", "眼鏡", "ゴーグル" } },
	{ slot = "タリスマン", pats = { "talisman", "タリスマン", "お守り" } },
	{ slot = "左手",       pats = { "shield", "buckler", "aegis", "spellbook", "盾", "バックラー", "シールド", "スペルブック", "呪文書", "魔道書" } },
	{ slot = "頭",         pats = { "helm", "helmet", "bascinet", "coif", "cap", "hat", "circlet", "crown", "bandana", "hood", "mask", "kasa", "kabuto", "兜", "ヘルム", "帽子", "キャップ", "クラウン", "サークレット", "マスク", "フード", "頭巾" } },
	{ slot = "首",         pats = { "gorget", "collar", "mempo", "necklace", "beads", "ゴルゲット", "メンポ", "首当て", "ネックレス" } },
	{ slot = "手",         pats = { "gloves", "gauntlets", "手袋", "グローブ", "ガントレット", "小手" } },
	{ slot = "腕",         pats = { "arms", "sleeves", "sode", "アーム", "スリーブ", "袖", "腕当て" } },
	{ slot = "スカート",   pats = { "skirt", "kilt", "スカート", "キルト" } },
	{ slot = "脚",         pats = { "leggings", "legs", "trousers", "pants", "haidate", "suneate", "レギンス", "パンツ", "佩楯", "脛当て", "脚当て" } },
	{ slot = "靴",         pats = { "boots", "shoes", "sandals", "waraji", "tabi", "talon", "ブーツ", "シューズ", "サンダル", "草鞋", "足袋", "靴", "爪" } },
	{ slot = "背中",       pats = { "cloak", "cape", "wing armor", "quiver", "マント", "ケープ", "翼", "矢筒" } },
	{ slot = "ローブ",     pats = { "robe", "shroud", "ローブ", "シュラウド" } },
	{ slot = "サッシュ",   pats = { "sash", "サッシュ" } },
	{ slot = "腰",         pats = { "apron", "obi", "belt", "エプロン", "帯", "ベルト" } },
	{ slot = "シャツ",     pats = { "shirt", "シャツ" } },
	{ slot = "胴",         pats = { "tunic", "breastplate", "chest", "hauberk", "doublet", "vest", "bustier", "corset", "surcoat", "kimono", "jester suit", "チュニック", "胸甲", "胴", "ベスト", "ダブレット", "鎧", "着物", "羽織" } },
}

local WEAPON_OPL_HINTS = {
	"one-handed weapon", "two-handed weapon", "weapon damage", "weapon speed",
	"片手武器", "両手武器", "武器ダメージ", "武器速度", "基本ダメージ",
}

EPC.WaitingTarget     = false
EPC.TargetExpireAt    = 0
EPC.ActiveJob         = nil
EPC._Initialized      = false
EPC._PdHookInstalled  = false

----------------------------------------------------------------
-- 1. Core String / Locale / Clock Helpers
----------------------------------------------------------------
local function W(s)
	if Artemis and Artemis.W then
		return Artemis.W(s)
	end
	return StringToWString(tostring(s or ""))
end

local function IsEN()
	return (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
end

local function NowTime()
	if Artemis and Artemis.Scheduler and tonumber(Artemis.Scheduler.TotalTime) then
		return tonumber(Artemis.Scheduler.TotalTime)
	end
	if Interface and tonumber(Interface.TimeSinceLogin) then
		return tonumber(Interface.TimeSinceLogin)
	end
	return 0
end

local function GetPlayerId()
	return (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
end

local function TrimStr(s)
	if type(s) ~= "string" then return "" end
	local res = string.gsub(s, "^%s+", "")
	res = string.gsub(res, "%s+$", "")
	return res
end

local function CleanPropertyText(val)
	if val == nil then return "" end
	local s = ""
	if type(val) == "wstring" then
		local w = val
		if WindowUtils and WindowUtils.translateMarkup then
			local ok, tr = pcall(WindowUtils.translateMarkup, w)
			if ok and tr ~= nil then
				w = tr
			end
		end
		if Artemis and Artemis.RepairUtf8MojibakeW then
			local ok, rep = pcall(Artemis.RepairUtf8MojibakeW, w)
			if ok and rep ~= nil then
				w = rep
			end
		end
		if Artemis and Artemis.S then
			s = Artemis.S(w) or ""
		else
			local ok, raw = pcall(WStringToString, w)
			s = (ok and type(raw) == "string") and raw or ""
		end
	else
		s = tostring(val)
		if string.find(s, "<", 1, true) then
			s = string.gsub(s, "<[^>]+>", "")
		end
	end

	s = string.gsub(s, "\r\n", " / ")
	s = string.gsub(s, "\n", " / ")
	s = string.gsub(s, "\r", " / ")
	s = string.gsub(s, "%s+/%s+", " / ")
	s = string.gsub(s, "  +", " ")
	s = TrimStr(s)
	return s
end

local function HasAnySub(haystack, patterns)
	if not haystack or haystack == "" then return false end
	for i = 1, #patterns do
		if string.find(haystack, patterns[i], 1, true) then
			return true
		end
	end
	return false
end

local function NotifyChatAndToast(msgUtf8, toastHue, extraChatLineUtf8)
	local sysFilter = (SystemData and SystemData.ChatLogFilters and SystemData.ChatLogFilters.SYSTEM) or 1
	if msgUtf8 and msgUtf8 ~= "" then
		local msgW = W(msgUtf8)
		if WindowUtils and WindowUtils.ChatPrint then
			pcall(WindowUtils.ChatPrint, msgW, sysFilter)
		elseif TextLogAddEntry then
			pcall(TextLogAddEntry, "Chat", sysFilter, msgW)
		end
		if WindowUtils and WindowUtils.SendOverheadText then
			pcall(WindowUtils.SendOverheadText, msgW, toastHue or 68, true)
		end
	end
	if extraChatLineUtf8 and extraChatLineUtf8 ~= "" then
		local lineW = W(extraChatLineUtf8)
		if WindowUtils and WindowUtils.ChatPrint then
			pcall(WindowUtils.ChatPrint, lineW, sysFilter)
		elseif TextLogAddEntry then
			pcall(TextLogAddEntry, "Chat", sysFilter, lineW)
		end
	end
end

----------------------------------------------------------------
-- 2. Safe WindowData Lookup & Leak-Free Cleanup Helpers
----------------------------------------------------------------
local function IsMobileUsedElsewhere(mobId)
	if not mobId or mobId <= 0 then return false end
	if mobId == GetPlayerId() then return true end
	if PaperdollWindow and PaperdollWindow.OpenPaperdolls and PaperdollWindow.OpenPaperdolls[mobId] then
		return true
	end
	if DoesWindowNameExist("PaperdollWindow" .. tostring(mobId)) then
		return true
	end
	if MobileHealthBar and MobileHealthBar.hasWindow and MobileHealthBar.hasWindow[mobId] then
		return true
	end
	if TargetWindow and tonumber(TargetWindow.TargetId) == mobId then
		return true
	end
	if Artemis and Artemis.DataStore and Artemis.DataStore.ActiveMobiles and Artemis.DataStore.ActiveMobiles[mobId] then
		return true
	end
	return false
end

local function IsPaperdollUsedElsewhere(mobId, silentOpenedPd)
	if not mobId or mobId <= 0 then return false end
	if mobId == GetPlayerId() then return true end
	if not silentOpenedPd then
		if PaperdollWindow and PaperdollWindow.OpenPaperdolls and PaperdollWindow.OpenPaperdolls[mobId] then
			return true
		end
		if DoesWindowNameExist("PaperdollWindow" .. tostring(mobId)) then
			return true
		end
	end
	return false
end

local function IsItemPropsUsedElsewhere(itemId)
	if not itemId or itemId <= 0 then return false end
	if WindowData and WindowData.ItemProperties and tonumber(WindowData.ItemProperties.CurrentHover) == itemId then
		return true
	end
	if ItemProperties and ItemProperties.IsPinnedObjectProps and ItemProperties.IsPinnedObjectProps(itemId) then
		return true
	end
	if PaperdollWindow and PaperdollWindow.RegisteredSlotObjects then
		for _, slotTbl in pairs(PaperdollWindow.RegisteredSlotObjects) do
			if type(slotTbl) == "table" then
				for _, sid in pairs(slotTbl) do
					if sid == itemId then
						return true
					end
				end
			end
		end
	end
	return false
end

local function CleanupJob(job)
	if not job then return end

	-- Close silently opened Paperdoll window if we created it
	if job.silentPdMobId and job.silentPdMobId > 0 then
		local smId = job.silentPdMobId
		if Interface and Interface.BlockThisPaperdoll then
			Interface.BlockThisPaperdoll[smId] = nil
		end
		if not job.wasPdAlreadyOpen then
			local pdWin = "PaperdollWindow" .. tostring(smId)
			if DoesWindowNameExist(pdWin) then
				pcall(DestroyWindow, pdWin)
			end
			if PaperdollWindow and PaperdollWindow.OpenPaperdolls then
				PaperdollWindow.OpenPaperdolls[smId] = nil
			end
		end
	end

	-- Unregister temporary Paperdoll data
	if job.tempPaperdoll and UnregisterWindowData and WindowData and WindowData.Paperdoll then
		for mobId, _ in pairs(job.tempPaperdoll) do
			if not IsPaperdollUsedElsewhere(mobId, job.silentPdMobId == mobId and not job.wasPdAlreadyOpen) then
				pcall(UnregisterWindowData, WindowData.Paperdoll.Type, mobId)
			end
		end
	end

	-- Unregister temporary MobileStatus / MobileName data
	if job.tempMobStatus and UnregisterWindowData and WindowData and WindowData.MobileStatus then
		for mobId, _ in pairs(job.tempMobStatus) do
			if not IsMobileUsedElsewhere(mobId) then
				pcall(UnregisterWindowData, WindowData.MobileStatus.Type, mobId)
			end
		end
	end
	if job.tempMobName and UnregisterWindowData and WindowData and WindowData.MobileName then
		for mobId, _ in pairs(job.tempMobName) do
			if not IsMobileUsedElsewhere(mobId) then
				pcall(UnregisterWindowData, WindowData.MobileName.Type, mobId)
			end
		end
	end

	-- Unregister temporary ItemProperties data (never touch pre-registered or hovered/pinned items)
	if job.tempItemProps and UnregisterWindowData and WindowData and WindowData.ItemProperties then
		for itemId, _ in pairs(job.tempItemProps) do
			if not IsItemPropsUsedElsewhere(itemId) then
				pcall(UnregisterWindowData, WindowData.ItemProperties.Type, itemId)
			end
		end
	end

	-- Unregister temporary ObjectInfo data
	if job.tempObjInfo and UnregisterWindowData and WindowData and WindowData.ObjectInfo then
		for itemId, _ in pairs(job.tempObjInfo) do
			if not IsItemPropsUsedElsewhere(itemId) then
				pcall(UnregisterWindowData, WindowData.ObjectInfo.Type, itemId)
			end
		end
	end
end

local function CancelTargetWait()
	if EPC.WaitingTarget then
		EPC.WaitingTarget = false
		EPC.TargetExpireAt = 0
		if WindowUnregisterEventHandler and SystemData and SystemData.Events and SystemData.Events.TARGET_SEND_ID_CLIENT then
			pcall(WindowUnregisterEventHandler, "Root", SystemData.Events.TARGET_SEND_ID_CLIENT)
		end
	end
end

local function CancelActiveJob()
	if EPC.ActiveJob then
		local old = EPC.ActiveJob
		EPC.ActiveJob = nil
		CleanupJob(old)
	end
end

----------------------------------------------------------------
-- 3. OPL Extraction & Equipment Slot Formatting
----------------------------------------------------------------
local function ExtractPropsList(itemId)
	if not itemId or itemId <= 0 then return nil end

	-- 1. Prefer live WindowData.ItemProperties[itemId].PropertiesList
	local raw = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[itemId]
	if raw and type(raw.PropertiesList) == "table" and #raw.PropertiesList > 0 then
		return raw.PropertiesList
	end

	-- 2. Cached snapshot inside ItemPropertiesBridge
	if ItemProperties and ItemProperties.CachedObjectProps then
		local cached = ItemProperties.CachedObjectProps[itemId]
		if cached and cached.data and type(cached.data.PropertiesList) == "table" and #cached.data.PropertiesList > 0 then
			return cached.data.PropertiesList
		end
	end

	-- 3. Fallback via ItemProperties.GetObjectProperties (if already populated)
	if ItemProperties and ItemProperties.GetObjectProperties then
		local ok, list = pcall(ItemProperties.GetObjectProperties, itemId, nil, "EquipPropCopy")
		if ok and type(list) == "table" and #list > 0 then
			return list
		end
	end

	return nil
end

local function HasPaperdollData(mobId)
	local pd = WindowData and WindowData.Paperdoll and WindowData.Paperdoll[mobId]
	if type(pd) ~= "table" then return false end
	if tonumber(pd.numSlots) and tonumber(pd.numSlots) > 0 then
		return true
	end
	for i = 1, #EPC.OrderedSlots do
		local entry = pd[EPC.OrderedSlots[i].index]
		if type(entry) == "table" and tonumber(entry.slotId) and tonumber(entry.slotId) > 0 then
			return true
		end
	end
	return false
end

local function IsMobileGargoyle(mobId)
	local gargId = (PaperdollWindow and PaperdollWindow.GARGOYLE) or 3
	local ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobId]
	if ms and tonumber(ms.Race) == gargId then
		return true
	end
	if mobId == GetPlayerId() and WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.Race) == gargId then
		return true
	end
	return false
end

local function ResolveMobileName(mobId)
	local mn = WindowData and WindowData.MobileName and WindowData.MobileName[mobId]
	if mn and mn.MobName and mn.MobName ~= L"" then
		local s = CleanPropertyText(mn.MobName)
		if s ~= "" then return s end
	end
	local ms = WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobId]
	if ms and ms.MobileName and ms.MobileName ~= L"" then
		local s = CleanPropertyText(ms.MobileName)
		if s ~= "" then return s end
	end
	if PaperdollWindow and PaperdollWindow.SavedTitles and PaperdollWindow.SavedTitles[mobId] then
		local s = CleanPropertyText(PaperdollWindow.SavedTitles[mobId])
		if s ~= "" then return s end
	end
	if GetMobileName then
		local ok, nW = pcall(GetMobileName, mobId)
		if ok and nW and nW ~= L"" then
			local s = CleanPropertyText(nW)
			if s ~= "" then return s end
		end
	end
	if mobId == GetPlayerId() and SystemData and SystemData.UserName then
		local s = CleanPropertyText(SystemData.UserName)
		if s ~= "" then return s end
	end
	return "Unknown"
end

local function FindEquippedSlotName(itemId)
	if not itemId or itemId <= 0 then return nil end
	local pds = WindowData and WindowData.Paperdoll
	if type(pds) ~= "table" then return nil end

	-- Priority 1: Check containerId if it is a mobile ID
	local oi = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[itemId]
	local ownerId = oi and tonumber(oi.containerId) or 0
	if ownerId > 0 and ownerId < EPC.MOBILE_ID_CUTOFF and type(pds[ownerId]) == "table" then
		local pd = pds[ownerId]
		local isGarg = IsMobileGargoyle(ownerId)
		for i = 1, #EPC.OrderedSlots do
			local def = EPC.OrderedSlots[i]
			local slot = pd[def.index]
			if type(slot) == "table" and tonumber(slot.slotId) == itemId then
				return (isGarg and def.gargName) or def.name
			end
		end
	end

	-- Priority 2: Check player's paperdoll and any other loaded paperdolls
	local checked = {}
	local playerId = GetPlayerId()
	if playerId > 0 and type(pds[playerId]) == "table" then
		checked[playerId] = true
		local pd = pds[playerId]
		local isGarg = IsMobileGargoyle(playerId)
		for i = 1, #EPC.OrderedSlots do
			local def = EPC.OrderedSlots[i]
			local slot = pd[def.index]
			if type(slot) == "table" and tonumber(slot.slotId) == itemId then
				return (isGarg and def.gargName) or def.name
			end
		end
	end

	for mobId, pd in pairs(pds) do
		if type(mobId) == "number" and not checked[mobId] and type(pd) == "table" then
			local isGarg = IsMobileGargoyle(mobId)
			for i = 1, #EPC.OrderedSlots do
				local def = EPC.OrderedSlots[i]
				local slot = pd[def.index]
				if type(slot) == "table" and tonumber(slot.slotId) == itemId then
					return (isGarg and def.gargName) or def.name
				end
			end
		end
	end

	return nil
end

local function GuessUnwornSlotName(itemName, propLines)
	local nameLow = string.lower(itemName or "")
	local fullLow = nameLow
	if type(propLines) == "table" and #propLines > 0 then
		fullLow = string.lower((itemName or "") .. "\n" .. table.concat(propLines, "\n"))
	end

	-- 1. Try existing appraisal engine category hint if available
	local catKey = nil
	local ent = Artemis and (Artemis.Entertainment or Artemis.EntertainmentHub)
	if ent and ent.AppraiseEquipment and type(propLines) == "table" then
		local allLines = { itemName or "" }
		for i = 1, #propLines do
			allLines[#allLines + 1] = propLines[i]
		end
		local ok, res = pcall(ent.AppraiseEquipment, allLines)
		if ok and type(res) == "table" then
			catKey = res.catKey
		end
	end

	if catKey == "shield" then return "左手" end
	if catKey == "weapon" then return "右手" end

	-- 2. Keyword match against item name first (most reliable)
	for i = 1, #UNWORN_SLOT_RULES do
		local rule = UNWORN_SLOT_RULES[i]
		if HasAnySub(nameLow, rule.pats) then
			return rule.slot
		end
	end

	-- 3. Fallback by appraisal category or weapon OPL markers
	if catKey == "jewelry" then
		if HasAnySub(fullLow, UNWORN_SLOT_RULES[2].pats) then return "腕輪" end
		return "指輪"
	end
	if HasAnySub(fullLow, WEAPON_OPL_HINTS) then
		return "右手"
	end

	return nil
end

local function FormatItemLine(itemId, explicitSlotName, allowSlotGuess)
	local rawProps = ExtractPropsList(itemId)
	local cleanLines = {}
	if type(rawProps) == "table" then
		for i = 1, #rawProps do
			local cleaned = CleanPropertyText(rawProps[i])
			if cleaned ~= "" then
				cleanLines[#cleanLines + 1] = cleaned
			end
		end
	end

	local itemName = cleanLines[1] or ""
	if itemName == "" then
		local oi = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[itemId]
		if oi and oi.name and oi.name ~= L"" then
			itemName = CleanPropertyText(oi.name)
		end
	end
	if itemName == "" then
		return nil, ""
	end

	local propDetails = {}
	for i = 2, #cleanLines do
		propDetails[#propDetails + 1] = cleanLines[i]
	end

	local slotName = explicitSlotName
	if not slotName and allowSlotGuess then
		slotName = FindEquippedSlotName(itemId) or GuessUnwornSlotName(itemName, propDetails)
	end

	local body = itemName
	if #propDetails > 0 then
		body = itemName .. ": " .. table.concat(propDetails, " / ")
	end
	if slotName and slotName ~= "" then
		return "[" .. slotName .. "] " .. body, itemName
	end
	return body, itemName
end

local function AppendCleanVerticalLines(outLines, val)
	if val == nil then return end
	local s = ""
	if type(val) == "wstring" then
		local w = val
		if WindowUtils and WindowUtils.translateMarkup then
			local ok, tr = pcall(WindowUtils.translateMarkup, w)
			if ok and tr ~= nil then
				w = tr
			end
		end
		if Artemis and Artemis.RepairUtf8MojibakeW then
			local ok, rep = pcall(Artemis.RepairUtf8MojibakeW, w)
			if ok and rep ~= nil then
				w = rep
			end
		end
		if Artemis and Artemis.S then
			s = Artemis.S(w) or ""
		else
			local ok, raw = pcall(WStringToString, w)
			s = (ok and type(raw) == "string") and raw or ""
		end
	else
		s = tostring(val)
		if string.find(s, "<", 1, true) then
			s = string.gsub(s, "<[^>]+>", "")
		end
	end

	s = string.gsub(s, "\r\n", "\n")
	s = string.gsub(s, "\r", "\n")

	local pos = 1
	local slen = string.len(s)
	while true do
		local nl = string.find(s, "\n", pos, true)
		local seg = nl and string.sub(s, pos, nl - 1) or string.sub(s, pos, slen)
		seg = TrimStr(seg)
		if seg ~= "" then
			outLines[#outLines + 1] = seg
		end
		if not nl then break end
		pos = nl + 1
	end
end

local function HasValidObjectType(itemId)
	local oi = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[itemId]
	return (oi ~= nil and tonumber(oi.objectType) ~= nil and tonumber(oi.objectType) > 0)
end

-- BUG-317: Single-item output format (OPL vertical lines + blank line + Item Type / Item Hue)
local function FormatSingleItemBlock(itemId)
	local rawProps = ExtractPropsList(itemId)
	local outLines = {}
	if type(rawProps) == "table" then
		for i = 1, #rawProps do
			AppendCleanVerticalLines(outLines, rawProps[i])
		end
	end

	local oi = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[itemId]
	if #outLines == 0 and oi and oi.name and oi.name ~= L"" then
		AppendCleanVerticalLines(outLines, oi.name)
	end
	if #outLines == 0 then
		return nil, "", 0, 0, 0
	end

	local itemName      = outLines[1] or ""
	local propLineCount = #outLines
	local objType       = tonumber(oi and oi.objectType) or 0
	local hueId         = tonumber(oi and oi.hueId) or 0

	local hueDisp = (HuesInfo and HuesInfo.FormatHue) and HuesInfo.FormatHue(hueId) or string.format("Hue ID : %d", hueId)
	outLines[#outLines + 1] = ""
	outLines[#outLines + 1] = "Item Type: " .. tostring(objType)
	outLines[#outLines + 1] = hueDisp

	return outLines, itemName, propLineCount, objType, hueId
end

----------------------------------------------------------------
-- 4. Silent Paperdoll Pop-Suppression Hook
----------------------------------------------------------------
local function EnsurePaperdollSilentHook()
	if EPC._PdHookInstalled then return end
	if not PaperdollWindow or type(PaperdollWindow.Initialize) ~= "function" then
		return
	end
	EPC._PdHookInstalled = true
	local origInit = PaperdollWindow.Initialize
	PaperdollWindow.Initialize = function(...)
		local id = SystemData and SystemData.Paperdoll and tonumber(SystemData.Paperdoll.Id) or 0
		local blocked = (id > 0 and Interface and Interface.BlockThisPaperdoll and Interface.BlockThisPaperdoll[id] == true)
		if blocked then
			local winName = "PaperdollWindow" .. tostring(id)
			if WindowData and WindowData.Paperdoll and RegisterWindowData then
				pcall(RegisterWindowData, WindowData.Paperdoll.Type, id)
			end
			if DoesWindowNameExist(winName) then
				pcall(WindowSetShowing, winName, false)
				pcall(WindowClearAnchors, winName)
				pcall(WindowAddAnchor, winName, "topleft", "Root", "topleft", -2000, -2000)
			end
			return
		end
		return origInit(...)
	end
end

----------------------------------------------------------------
-- 5. Copy Job Execution & Finalizers
----------------------------------------------------------------
local function BeginMobileOplPhase(job, now)
	local mobId = job.targetId
	local pd = WindowData and WindowData.Paperdoll and WindowData.Paperdoll[mobId]
	local slotItems = {}
	local pendingOpl = {}

	if type(pd) == "table" then
		for i = 1, #EPC.OrderedSlots do
			local def = EPC.OrderedSlots[i]
			local entry = pd[def.index]
			local sid = (type(entry) == "table") and tonumber(entry.slotId) or 0
			if sid and sid > 0 then
				slotItems[def.index] = sid
				local existing = ExtractPropsList(sid)
				if not existing then
					pendingOpl[#pendingOpl + 1] = sid
					local alreadyReg = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[sid] ~= nil)
					if not alreadyReg and RegisterWindowData and WindowData and WindowData.ItemProperties then
						job.tempItemProps[sid] = true
						pcall(RegisterWindowData, WindowData.ItemProperties.Type, sid)
					end
				end
			end
		end
	end

	job.slotItems     = slotItems
	job.pendingOpl    = pendingOpl
	job.phase         = "opl"
	job.oplStartAt    = now
end

local function FinalizeMobileJob(job)
	local mobId = job.targetId
	local charName = ResolveMobileName(mobId)
	local isGarg = IsMobileGargoyle(mobId)

	local outLines = { "【" .. charName .. "】" }
	local slotCount = 0
	for i = 1, #EPC.OrderedSlots do
		local def = EPC.OrderedSlots[i]
		local itemId = job.slotItems and job.slotItems[def.index]
		if itemId and itemId > 0 then
			local slotLabel = (isGarg and def.gargName) or def.name
			local line = FormatItemLine(itemId, slotLabel, false)
			if line and line ~= "" then
				outLines[#outLines + 1] = line
				slotCount = slotCount + 1
			end
		end
	end

	CleanupJob(job)
	EPC.ActiveJob = nil

	if slotCount <= 0 then
		local emptyMsg = IsEN()
			and ("[Equip Copy] No readable equipment found on " .. charName .. ".")
			or  ("[装備コピー] " .. charName .. " の装備データを取得できませんでした。")
		NotifyChatAndToast(emptyMsg, 33, nil)
		return
	end

	if Artemis and Artemis.RequestClipboardCopy then
		pcall(Artemis.RequestClipboardCopy, outLines)
	end

	local doneMsg = IsEN()
		and string.format("[Equip Copy] Copied %s's equipment (%d slots) to clipboard.", charName, slotCount)
		or  string.format("[装備コピー] %s の装備一覧 (%d部位) をクリップボードにコピーしました。", charName, slotCount)
	NotifyChatAndToast(doneMsg, 68, nil)
end

local function FinalizeItemJob(job)
	local itemId = job.targetId
	local outLines, itemName, propLineCount, objType, hueId = FormatSingleItemBlock(itemId)

	CleanupJob(job)
	EPC.ActiveJob = nil

	if not outLines or #outLines == 0 then
		local failMsg = IsEN()
			and "[Equip Copy] Could not read properties for the selected item."
			or  "[装備コピー] 選択したアイテムのプロパティを取得できませんでした。"
		NotifyChatAndToast(failMsg, 33, nil)
		return
	end

	if Artemis and Artemis.RequestClipboardCopy then
		pcall(Artemis.RequestClipboardCopy, outLines)
	end

	local hueDisp = (HuesInfo and HuesInfo.FormatHue) and HuesInfo.FormatHue(hueId) or string.format("Hue ID : %d", hueId)
	local doneMsg = IsEN()
		and string.format("[Equip Copy] Copied '%s' (%d lines / Type:%d / %s) to clipboard.", itemName, propLineCount, objType, hueDisp)
		or  string.format("[装備コピー] 『%s』のプロパティ (%d行 / Type:%d / %s) をクリップボードにコピーしました。", itemName, propLineCount, objType, hueDisp)
	NotifyChatAndToast(doneMsg, 68, nil)
end

local function StartMobileCopyJob(mobId)
	CancelActiveJob()
	EnsurePaperdollSilentHook()

	local now = NowTime()
	local job = {
		kind             = "mobile",
		targetId         = mobId,
		phase            = "paperdoll",
		pdStartAt        = now,
		oplStartAt       = 0,
		slotItems        = {},
		pendingOpl       = {},
		tempPaperdoll    = {},
		tempMobStatus    = {},
		tempMobName      = {},
		tempItemProps    = {},
		tempObjInfo      = {},
		silentPdMobId    = 0,
		wasPdAlreadyOpen = DoesWindowNameExist("PaperdollWindow" .. tostring(mobId)),
	}
	EPC.ActiveJob = job

	-- Ensure mobile name & race metadata are available
	if WindowData and WindowData.MobileStatus and not WindowData.MobileStatus[mobId] and RegisterWindowData then
		job.tempMobStatus[mobId] = true
		pcall(RegisterWindowData, WindowData.MobileStatus.Type, mobId)
	end
	if WindowData and WindowData.MobileName and not WindowData.MobileName[mobId] and RegisterWindowData then
		job.tempMobName[mobId] = true
		pcall(RegisterWindowData, WindowData.MobileName.Type, mobId)
	end

	-- Ensure Paperdoll data is registered
	local hadPdEntry = (WindowData and WindowData.Paperdoll and WindowData.Paperdoll[mobId] ~= nil)
	if not hadPdEntry and RegisterWindowData and WindowData and WindowData.Paperdoll then
		job.tempPaperdoll[mobId] = true
		pcall(RegisterWindowData, WindowData.Paperdoll.Type, mobId)
	end

	if HasPaperdollData(mobId) then
		BeginMobileOplPhase(job, now)
		if #job.pendingOpl == 0 then
			FinalizeMobileJob(job)
		end
		return
	end

	-- Request Paperdoll silently from server (suppress popup if not already open)
	Interface = Interface or {}
	Interface.BlockThisPaperdoll = Interface.BlockThisPaperdoll or {}
	if not job.wasPdAlreadyOpen then
		Interface.BlockThisPaperdoll[mobId] = true
		job.silentPdMobId = mobId
	end
	if ContextMenu and ContextMenu.RequestContextAction then
		local openCode = (ContextMenu.DefaultValues and ContextMenu.DefaultValues.OpenPaperdoll) or 520
		pcall(ContextMenu.RequestContextAction, mobId, openCode)
	end
end

local function StartItemCopyJob(itemId)
	CancelActiveJob()

	local now = NowTime()
	local job = {
		kind          = "item",
		targetId      = itemId,
		phase         = "opl",
		oplStartAt    = now,
		tempPaperdoll = {},
		tempMobStatus = {},
		tempMobName   = {},
		tempItemProps = {},
		tempObjInfo   = {},
	}
	EPC.ActiveJob = job

	-- Register ObjectInfo if absent so objectType / hueId are populated reliably
	if WindowData and WindowData.ObjectInfo and not WindowData.ObjectInfo[itemId] and RegisterWindowData then
		job.tempObjInfo[itemId] = true
		pcall(RegisterWindowData, WindowData.ObjectInfo.Type, itemId)
	end

	local existing = ExtractPropsList(itemId)
	if existing and HasValidObjectType(itemId) then
		FinalizeItemJob(job)
		return
	end

	if not existing then
		local alreadyReg = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[itemId] ~= nil)
		if not alreadyReg and RegisterWindowData and WindowData and WindowData.ItemProperties then
			job.tempItemProps[itemId] = true
			pcall(RegisterWindowData, WindowData.ItemProperties.Type, itemId)
		end
	end
end

local function IsTargetMobile(targetId)
	if not targetId or targetId <= 0 then return false end
	if targetId == GetPlayerId() then return true end
	if IsMobile then
		local ok, res = pcall(IsMobile, targetId)
		if ok and res == true then return true end
	end
	if WindowData then
		if WindowData.MobileStatus and WindowData.MobileStatus[targetId] then return true end
		if WindowData.Paperdoll and WindowData.Paperdoll[targetId] then return true end
		if WindowData.MobileName and WindowData.MobileName[targetId] then return true end
	end
	-- UO protocol guarantee: serial < 0x40000000 is mobile; >= 0x40000000 is item
	if targetId < EPC.MOBILE_ID_CUTOFF then
		return true
	end
	return false
end

----------------------------------------------------------------
-- 6. Public Entry Points & Scheduler Polling (Idle 0.00ms)
----------------------------------------------------------------
function EPC.OnTargetSelected()
	CancelTargetWait()

	local targetId = (SystemData and SystemData.RequestInfo and tonumber(SystemData.RequestInfo.ObjectId)) or 0
	if targetId <= 0 then
		return
	end

	if IsTargetMobile(targetId) then
		StartMobileCopyJob(targetId)
	else
		StartItemCopyJob(targetId)
	end
end

function EPC.StartTarget()
	if not RequestTargetInfo then return end

	CancelTargetWait()
	CancelActiveJob()

	EPC.WaitingTarget  = true
	EPC.TargetExpireAt = NowTime() + EPC.TARGET_TIMEOUT_SEC

	if WindowUnregisterEventHandler and SystemData and SystemData.Events and SystemData.Events.TARGET_SEND_ID_CLIENT then
		pcall(WindowUnregisterEventHandler, "Root", SystemData.Events.TARGET_SEND_ID_CLIENT)
	end
	if WindowRegisterEventHandler and SystemData and SystemData.Events and SystemData.Events.TARGET_SEND_ID_CLIENT then
		pcall(WindowRegisterEventHandler, "Root", SystemData.Events.TARGET_SEND_ID_CLIENT, "Artemis.EquipPropCopy.OnTargetSelected")
	end
	pcall(RequestTargetInfo)

	local promptMsg = IsEN()
		and "[Equip Copy] Target a character (full gear) or an item/accessory (vertical props + Type/Hue) to copy."
		or  "[装備コピー] キャラクター（全身装備）または装備・アクセサリ（単体）をクリックしてください。"
	NotifyChatAndToast(promptMsg, 1152, nil)
end

function EPC.OnFastTick()
	-- O(1) immediate return when idle (0.00ms overhead)
	if not EPC.WaitingTarget and not EPC.ActiveJob then
		return
	end

	local now = NowTime()

	if EPC.WaitingTarget and now >= (EPC.TargetExpireAt or 0) then
		CancelTargetWait()
	end

	local job = EPC.ActiveJob
	if not job then return end

	if job.kind == "mobile" then
		if job.phase == "paperdoll" then
			if job.silentPdMobId and job.silentPdMobId > 0 and not job.wasPdAlreadyOpen then
				local pdWin = "PaperdollWindow" .. tostring(job.silentPdMobId)
				if DoesWindowNameExist(pdWin) then
					pcall(WindowSetShowing, pdWin, false)
				end
			end
			if HasPaperdollData(job.targetId) or (now - job.pdStartAt) >= EPC.PD_WAIT_SEC then
				BeginMobileOplPhase(job, now)
				if #job.pendingOpl == 0 then
					FinalizeMobileJob(job)
				end
			end
			return
		elseif job.phase == "opl" then
			local allReady = true
			for i = 1, #job.pendingOpl do
				if not ExtractPropsList(job.pendingOpl[i]) then
					allReady = false
					break
				end
			end
			if allReady or (now - job.oplStartAt) >= EPC.OPL_WAIT_SEC then
				FinalizeMobileJob(job)
			end
			return
		end
	elseif job.kind == "item" then
		local hasOpl = (ExtractPropsList(job.targetId) ~= nil)
		local hasType = HasValidObjectType(job.targetId)
		if (hasOpl and hasType) or (now - job.oplStartAt) >= EPC.OPL_WAIT_SEC then
			FinalizeItemJob(job)
		end
	end
end

----------------------------------------------------------------
-- 7. ActionsWindow Registration & Lifecycle
----------------------------------------------------------------
function EPC.RegisterActionData()
	if not ActionsWindow or not ActionsWindow.ActionData then return end
	local speechCmdType = (SystemData and SystemData.UserAction and SystemData.UserAction.TYPE_SPEECH_USER_COMMAND) or 56
	local actionId = EPC.ACTION_ID or 5756
	local iconId   = EPC.ICON_ID or 890084

	ActionsWindow.ActionData[actionId] = {
		type           = speechCmdType,
		inActionWindow = true,
		iconId         = iconId,
		nameTid        = nil,
		detailTid      = nil,
		nameString     = W("装備・アイテムのプロパティをコピー"),
		detailString   = W("キャラクターをクリックすると全身装備一覧（1部位1行）、装備・アクセサリ等をクリックすると全プロパティ縦並び＋Item Type/Hue 形式でクリップボードへコピーします。"),
		callback       = L"script Artemis.EquipPropCopy.StartTarget()",
		searchKeywords = "copy equip equipment item accessory ring bracelet property properties opl clipboard onion 装備 アイテム アクセサリ 指輪 腕輪 プロパティ コピー クリップボード 5756",
	}

	if ActionsWindow.Groups then
		local targetGroups = { 16, 15 }
		for g = 1, #targetGroups do
			local grp = ActionsWindow.Groups[targetGroups[g]]
			if grp and type(grp.index) == "table" then
				local idxList = grp.index
				local found = false
				for i = 1, #idxList do
					if idxList[i] == actionId then
						found = true
						break
					end
				end
				if not found then
					table.insert(idxList, 1, actionId)
				end
			end
		end
	end

	if ActionsWindow.DataInitialized and ActionsWindow.RebuildLookupCache then
		pcall(ActionsWindow.RebuildLookupCache)
	end
end

function EPC.Initialize()
	if EPC._Initialized then return end
	EPC._Initialized = true
	EPC.RegisterActionData()
	EnsurePaperdollSilentHook()
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Register then
		Artemis.Scheduler.Register("EquipPropCopy", "fast", EPC.OnFastTick)
	end
end

function EPC.Shutdown()
	CancelTargetWait()
	CancelActiveJob()
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Unregister then
		Artemis.Scheduler.Unregister("EquipPropCopy")
	end
	EPC._Initialized = false
end
