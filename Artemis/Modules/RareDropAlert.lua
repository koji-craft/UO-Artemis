----------------------------------------------------------------
-- Artemis Rare Item Discovery Alert Module (BUG-492 / R-01-602)
-- File: Modules/RareDropAlert.lua
--
-- Features:
--   1. 2-Layer Dictionary:
--      - Master Dictionary (Config/RareDropMasterData.lua): opt-out persistence
--        so all entries default ON and future update additions auto-enable.
--      - User Dictionary (DataStore persisted): free keyword add / in-game item
--        target pick / per-entry ON-OFF toggle / delete.
--   2. 3 Valid Discovery Cases + 4-Layer False-Positive Guards:
--      - Case 1: Newly dropped bag in backpack opened (excludes regular carried bags)
--      - Case 2: Direct drop into player backpack
--      - Case 3: World loot container (DH chest / T-map / Dragon Nest / Corpse);
--                looting into backpack never re-alerts or tints in backpack.
--      - Strictly excluded: NPC shop / player vendor / vendor search purchase,
--        TradeWindow, Bank / House Secure withdrawals, self drag/move.
--   3. Dual Visual Feedback:
--      - 10s Flowing 4-Quadrant Rainbow Gradient Vignette (0.00ms idle when stopped;
--        respects CombatVignetteAndCompass danger warnings).
--      - 30s Temporary Container Slot Highlight (Plan A: clears on 30s timeout,
--        item move/drag, or container close; works even when Loot Filter is OFF).
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.RareDropAlert = Artemis.RareDropAlert or {}

local RDA = Artemis.RareDropAlert
ArtemisRDA = RDA -- 1-dot global alias for UOSA event callbacks

RDA.VIGNETTE_HOST     = "ArtemisRareDropVignetteHost"
RDA.VIGNETTE_TICK     = "RareDropVignetteTick"
RDA.TTL_TICK          = "RareDropHighlightTtlTick"
RDA.SWEEP_TICK        = "RareDropPeriodicSweepTick"
RDA.VIGNETTE_DURATION = 10.0
RDA.SLOT_TTL_SEC      = 30.0
RDA.LOGIN_GRACE_SEC   = 6.0
RDA.UI_ROWS           = 8
RDA.SEEN_GEN_LIMIT    = 2048

-- Persistent settings
RDA.Enabled          = true
RDA.VignetteEnabled  = true
RDA.SlotColorEnabled = true
RDA.DisabledMaster   = {} -- [id] = true (opt-out)
RDA.UserEntries      = {} -- { { enabled = true, keyword = "..." }, ... }

-- Runtime guards & state (session-scoped)
RDA.Initialized           = false
RDA.SeenAlertedIds        = {} -- [oid] = true (alert at most once per session)
RDA.WorldLootSeenIds      = {} -- [oid] = true (current generation, <= 2048)
RDA._WorldLootSeenPrev    = {} -- [oid] = true (previous generation)
RDA._WorldLootSeenCount   = 0
RDA.IgnoredSourceIds      = {} -- [oid] = true (current generation, <= 2048)
RDA._IgnoredSourcePrev    = {} -- [oid] = true (previous generation)
RDA._IgnoredSourceCount   = 0
RDA._SweepSecAccum        = 0
RDA.SelfMovedIds          = {} -- [oid] = expireAt
RDA.NewDroppedBags        = {} -- [bagId] = true (unopened newly dropped bags in backpack)
RDA.SuppressBackpackUntil = 0
RDA.PendingEval           = {} -- [oid] = { cid = cid, source = "backpack"|"newbag"|"world", addedAt = now }
RDA.ActiveSlotHighlights  = {} -- [oid] = { containerId = cid, expireAt = now + 30, matchedName = str }

-- Vignette animation state (0.00ms idle)
RDA.VignetteActive   = false
RDA.VignetteElapsed  = 0.0
RDA.TtlTickActive    = false

-- EntertainmentHub sub-page state
RDA.UI = {
	pageName     = nil,
	mode         = "master", -- "master" | "user"
	page         = 1,
	searchQuery  = "",
	statusMsg    = "",
	pickingItem  = false,
	lastAlertStr = "",
}

local function W(str)
	if type(str) == "wstring" then return str end
	if Artemis and Artemis.W then
		return Artemis.W(tostring(str or ""))
	end
	return StringToWString(tostring(str or ""))
end

local function S(val)
	if type(val) == "string" then return val end
	if Artemis and Artemis.S then
		return Artemis.S(val)
	end
	if val and WStringToString then
		return WStringToString(val)
	end
	return ""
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

local function IsEn()
	return (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
end

local function Trim(str)
	if type(str) ~= "string" then return "" end
	return (string.gsub(str, "^%s*(.-)%s*$", "%1"))
end

local function StripLeadingCount(u8)
	if type(u8) ~= "string" or u8 == "" then return "" end
	local s = Trim(u8)
	local digits, rest = string.match(s, "^([%d,]+)(.+)$")
	if digits and string.find(digits, "%d") and rest then
		local afterSp, c1 = string.gsub(rest, "^%s+", "")
		local c2 = 0
		if c1 == 0 then
			afterSp, c2 = string.gsub(rest, "^\227\128\128", "")
		end
		if (c1 > 0 or c2 > 0) and Trim(afterSp) ~= "" then
			return Trim(afterSp)
		end
	end
	return s
end

----------------------------------------------------------------
-- 1. Persistence (Opt-Out Master + User Entries + Pending Bags)
----------------------------------------------------------------
function RDA.LoadSettings()
	local DS = Artemis and Artemis.DataStore
	if DS and DS.LoadBoolean then
		RDA.Enabled          = DS.LoadBoolean("ArtemisRareDrop_Enabled", true) == true
		RDA.VignetteEnabled  = DS.LoadBoolean("ArtemisRareDrop_VignetteEnabled", true) == true
		RDA.SlotColorEnabled = DS.LoadBoolean("ArtemisRareDrop_SlotColorEnabled", true) == true
	end

	RDA.DisabledMaster = {}
	local disRaw = (DS and DS.LoadString and DS.LoadString("ArtemisRareDrop_DisabledMaster", "")) or ""
	if type(disRaw) == "string" and disRaw ~= "" then
		for id in string.gmatch(disRaw, "[^|]+") do
			local tid = Trim(id)
			if tid ~= "" then
				RDA.DisabledMaster[tid] = true
			end
		end
	end

	RDA.UserEntries = {}
	local usrRaw = (DS and DS.LoadString and DS.LoadString("ArtemisRareDrop_UserEntries", "")) or ""
	if type(usrRaw) == "string" and usrRaw ~= "" then
		for line in string.gmatch(usrRaw, "[^\r\n]+") do
			local flag, kw = string.match(line, "^([01])|(.+)$")
			if flag and kw then
				local kTrim = Trim(kw)
				if kTrim ~= "" then
					RDA.UserEntries[#RDA.UserEntries + 1] = {
						enabled = (flag == "1"),
						keyword = kTrim,
					}
				end
			end
		end
	end

	RDA.NewDroppedBags = {}
	local bagRaw = (DS and DS.LoadString and DS.LoadString("ArtemisRareDrop_PendingBags", "")) or ""
	if type(bagRaw) == "string" and bagRaw ~= "" then
		for tok in string.gmatch(bagRaw, "[^,]+") do
			local bid = tonumber(tok) or 0
			if bid > 0 then
				RDA.NewDroppedBags[bid] = true
			end
		end
	end
end

function RDA.SaveSettings()
	local DS = Artemis and Artemis.DataStore
	if not DS then return end
	if DS.SaveBoolean then
		pcall(DS.SaveBoolean, "ArtemisRareDrop_Enabled", RDA.Enabled == true)
		pcall(DS.SaveBoolean, "ArtemisRareDrop_VignetteEnabled", RDA.VignetteEnabled == true)
		pcall(DS.SaveBoolean, "ArtemisRareDrop_SlotColorEnabled", RDA.SlotColorEnabled == true)
	end
	if DS.SaveString then
		local disList = {}
		for id, flag in pairs(RDA.DisabledMaster) do
			if flag and type(id) == "string" and id ~= "" then
				disList[#disList + 1] = id
			end
		end
		table.sort(disList)
		pcall(DS.SaveString, "ArtemisRareDrop_DisabledMaster", table.concat(disList, "|"))

		local uLines = {}
		for i = 1, #RDA.UserEntries do
			local e = RDA.UserEntries[i]
			if e and type(e.keyword) == "string" and e.keyword ~= "" then
				local safeKw = string.gsub(e.keyword, "[\r\n|]", " ")
				uLines[#uLines + 1] = (e.enabled and "1|" or "0|") .. safeKw
			end
		end
		pcall(DS.SaveString, "ArtemisRareDrop_UserEntries", table.concat(uLines, "\n"))
	end
end

function RDA.SavePendingBags()
	local DS = Artemis and Artemis.DataStore
	if not (DS and DS.SaveString) then return end
	local ids = {}
	-- BUG-575 (ML-07): Prune ALL non-owned IDs without stopping at 16 so stale entries never linger
	for bid, flag in pairs(RDA.NewDroppedBags) do
		if flag and type(bid) == "number" and bid > 0 then
			if (not DoesPlayerHaveItem) or DoesPlayerHaveItem(bid) == true then
				if #ids < 16 then
					ids[#ids + 1] = tostring(bid)
				end
			else
				RDA.NewDroppedBags[bid] = nil
			end
		else
			RDA.NewDroppedBags[bid] = nil
		end
	end
	pcall(DS.SaveString, "ArtemisRareDrop_PendingBags", table.concat(ids, ","))
end

-- BUG-575 (ML-07): 2-generation bounded set helpers (cap 2048 per generation)
local function MarkWorldLootSeen(oid)
	if not oid or oid <= 0 then return end
	if not RDA.WorldLootSeenIds[oid] then
		if (RDA._WorldLootSeenCount or 0) >= (RDA.SEEN_GEN_LIMIT or 2048) then
			RDA._WorldLootSeenPrev  = RDA.WorldLootSeenIds
			RDA.WorldLootSeenIds    = {}
			RDA._WorldLootSeenCount = 0
		end
		RDA.WorldLootSeenIds[oid] = true
		RDA._WorldLootSeenCount   = (RDA._WorldLootSeenCount or 0) + 1
	end
end

local function HasWorldLootSeen(oid)
	if not oid or oid <= 0 then return false end
	return (RDA.WorldLootSeenIds[oid] == true) or (RDA._WorldLootSeenPrev[oid] == true)
end

local function MarkIgnoredSource(oid)
	if not oid or oid <= 0 then return end
	if not RDA.IgnoredSourceIds[oid] then
		if (RDA._IgnoredSourceCount or 0) >= (RDA.SEEN_GEN_LIMIT or 2048) then
			RDA._IgnoredSourcePrev  = RDA.IgnoredSourceIds
			RDA.IgnoredSourceIds    = {}
			RDA._IgnoredSourceCount = 0
		end
		RDA.IgnoredSourceIds[oid] = true
		RDA._IgnoredSourceCount   = (RDA._IgnoredSourceCount or 0) + 1
	end
end

local function HasIgnoredSource(oid)
	if not oid or oid <= 0 then return false end
	return (RDA.IgnoredSourceIds[oid] == true) or (RDA._IgnoredSourcePrev[oid] == true)
end

function RDA.SweepExpiredState()
	local now = NowTime()
	if next(RDA.SelfMovedIds) ~= nil then
		for oid, exp in pairs(RDA.SelfMovedIds) do
			if (not exp) or now > exp then
				RDA.SelfMovedIds[oid] = nil
			end
		end
	end
	if next(RDA.PendingEval) ~= nil then
		for oid, p in pairs(RDA.PendingEval) do
			if (not p) or (now - (p.addedAt or 0)) > 15.0 then
				RDA.PendingEval[oid] = nil
			end
		end
	end
end

function RDA.OnPeriodicSweepTick()
	RDA._SweepSecAccum = (RDA._SweepSecAccum or 0) + 1
	if RDA._SweepSecAccum < 30 then return end
	RDA._SweepSecAccum = 0
	RDA.SweepExpiredState()
end

function RDA.GetMasterEntries()
	return (Artemis and Artemis.RareDropMasterData and Artemis.RareDropMasterData.Entries) or {}
end

function RDA.IsMasterEntryEnabled(id)
	if not id or id == "" then return false end
	return RDA.DisabledMaster[id] ~= true
end

function RDA.ToggleMasterEntry(id)
	if not id or id == "" then return end
	if RDA.DisabledMaster[id] then
		RDA.DisabledMaster[id] = nil
	else
		RDA.DisabledMaster[id] = true
	end
	RDA.SaveSettings()
end

function RDA.AddUserKeyword(rawKeyword)
	local kw = StripLeadingCount(Trim(tostring(rawKeyword or "")))
	kw = string.gsub(kw, "[\r\n|]", " ")
	kw = Trim(kw)
	if kw == "" then
		return false, "empty"
	end
	local low = string.lower(kw)
	for i = 1, #RDA.UserEntries do
		if string.lower(RDA.UserEntries[i].keyword or "") == low then
			RDA.UserEntries[i].enabled = true
			RDA.SaveSettings()
			return false, "duplicate"
		end
	end
	table.insert(RDA.UserEntries, 1, { enabled = true, keyword = kw })
	RDA.SaveSettings()
	return true, kw
end

function RDA.ToggleUserEntry(idx)
	local e = RDA.UserEntries[idx]
	if not e then return end
	e.enabled = not e.enabled
	RDA.SaveSettings()
end

function RDA.RemoveUserEntry(idx)
	if not RDA.UserEntries[idx] then return end
	table.remove(RDA.UserEntries, idx)
	RDA.SaveSettings()
end

----------------------------------------------------------------
-- 2. Strict Matching Engine (Master 16 + User Entries)
----------------------------------------------------------------
local function ContainsAny(textLow, kwList)
	if not kwList or not textLow or textLow == "" then return false end
	for i = 1, #kwList do
		local kw = kwList[i]
		if kw and kw ~= "" and string.find(textLow, kw, 1, true) ~= nil then
			return true
		end
	end
	return false
end

local function ContainsAll(textLow, kwList)
	if not kwList or #kwList == 0 or not textLow or textLow == "" then return false end
	for i = 1, #kwList do
		local kw = kwList[i]
		if not kw or kw == "" or string.find(textLow, kw, 1, true) == nil then
			return false
		end
	end
	return true
end

local function EntryNameMatches(entry, nameLow)
	if not nameLow or nameLow == "" then return false end
	if entry.nameAny and ContainsAny(nameLow, entry.nameAny) then
		return true
	end
	if entry.nameAllGroups then
		for i = 1, #entry.nameAllGroups do
			if ContainsAll(nameLow, entry.nameAllGroups[i]) then
				return true
			end
		end
	end
	return false
end

local function IsPowerScroll120Text(allLow)
	if not allLow or allLow == "" then return false end
	-- Must be a Power Scroll (exclude Transcendence / Alacrity)
	local isPsc = (string.find(allLow, "power scroll", 1, true) ~= nil)
		or (string.find(allLow, "パワースクロール", 1, true) ~= nil)
		or (string.find(allLow, "legendary scroll of", 1, true) ~= nil)
		or (string.find(allLow, "伝説のスクロール", 1, true) ~= nil)
	if not isPsc then return false end

	if string.find(allLow, "transcendence", 1, true) ~= nil
		or string.find(allLow, "alacrity", 1, true) ~= nil
		or string.find(allLow, "超越", 1, true) ~= nil
		or string.find(allLow, "活性", 1, true) ~= nil
	then
		return false
	end

	-- Exclude 105 / 110 / 115 tiers strictly
	if string.find(allLow, "105", 1, true) ~= nil
		or string.find(allLow, "110", 1, true) ~= nil
		or string.find(allLow, "115", 1, true) ~= nil
		or string.find(allLow, "wondrous", 1, true) ~= nil
		or string.find(allLow, "exalted", 1, true) ~= nil
		or string.find(allLow, "mythical", 1, true) ~= nil
		or string.find(allLow, "驚異", 1, true) ~= nil
		or string.find(allLow, "高貴", 1, true) ~= nil
		or string.find(allLow, "神話", 1, true) ~= nil
	then
		return false
	end

	-- Must explicitly carry 120 / +20 / Legendary marker
	return (string.find(allLow, "120", 1, true) ~= nil)
		or (string.find(allLow, "+20", 1, true) ~= nil)
		or (string.find(allLow, "＋20", 1, true) ~= nil)
		or (string.find(allLow, "legendary", 1, true) ~= nil)
		or (string.find(allLow, "伝説", 1, true) ~= nil)
end

local function MightBePowerScroll(nameLow)
	if not nameLow or nameLow == "" then return false end
	return (string.find(nameLow, "scroll", 1, true) ~= nil)
		or (string.find(nameLow, "スクロール", 1, true) ~= nil)
end

local function OplLineMatchesGroup(linesLow, grp)
	if not linesLow or not grp or not grp.any then return false end
	for li = 1, #linesLow do
		local line = linesLow[li]
		if line and line ~= "" then
			local blocked = false
			if grp.exclude then
				for ex = 1, #grp.exclude do
					if string.find(line, grp.exclude[ex], 1, true) ~= nil then
						blocked = true
						break
					end
				end
			end
			if not blocked and ContainsAny(line, grp.any) then
				return true
			end
		end
	end
	return false
end

local function HasVolume3Opl(linesLow)
	if not linesLow then return false end
	for i = 1, #linesLow do
		local ln = Trim(linesLow[i] or "")
		if ln ~= "" then
			-- UTF-8 Roman numeral III (U+2162 = Ⅲ)
			if string.find(ln, "ボリュームⅢ", 1, true) ~= nil
				or string.find(ln, "volume Ⅲ", 1, true) ~= nil
				or string.find(ln, "volumeⅢ", 1, true) ~= nil
			then
				return true
			end
			-- ASCII "iii" with strict boundary (never matches ii/i/iv)
			if string.find(ln, "ボリューム%s*iii$") ~= nil
				or string.find(ln, "ボリューム%s*iii[^iv]") ~= nil
				or string.find(ln, "volume%s+iii$") ~= nil
				or string.find(ln, "volume%s+iii[^iv]") ~= nil
			then
				return true
			end
			-- Numeric "3" with strict boundary
			if string.find(ln, "ボリューム%s*3$") ~= nil
				or string.find(ln, "ボリューム%s*3[^%d]") ~= nil
				or string.find(ln, "volume%s+3$") ~= nil
				or string.find(ln, "volume%s+3[^%d]") ~= nil
			then
				return true
			end
		end
	end
	return false
end

-- Returns: matched (bool), displayName (string|nil), needsOpl (bool)
function RDA.MatchItem(rawName, oplLines)
	local nameStr = StripLeadingCount(S(rawName))
	local linesLow = {}
	if type(oplLines) == "table" then
		for i = 1, #oplLines do
			local ls = S(oplLines[i])
			if ls ~= "" then
				linesLow[#linesLow + 1] = string.lower(ls)
			end
		end
	end
	if nameStr == "" and #linesLow >= 1 then
		nameStr = StripLeadingCount(S(oplLines[1]))
	end
	if nameStr == "" and #linesLow == 0 then
		return false, nil, true
	end

	local nameLow = string.lower(nameStr)
	local hasFullOpl = (#linesLow >= 2)
	local allLow = (#linesLow > 0) and table.concat(linesLow, "\n") or nameLow
	local needsOpl = false

	-- 1. Master Dictionary (16+ entries, opt-out default ON)
	local masters = RDA.GetMasterEntries()
	local isPsc120Cached = nil
	for i = 1, #masters do
		local entry = masters[i]
		if entry and RDA.IsMasterEntryEnabled(entry.id) then
			if entry.requirePowerScroll120 then
				if isPsc120Cached == nil then
					isPsc120Cached = IsPowerScroll120Text(allLow)
				end
				if isPsc120Cached and entry.skillAny and ContainsAny(allLow, entry.skillAny) then
					local disp = (IsEn() and entry.enName) or entry.name
					return true, disp, false
				elseif (not hasFullOpl) and MightBePowerScroll(nameLow) then
					needsOpl = true
				end
			elseif EntryNameMatches(entry, nameLow) or (#linesLow >= 1 and EntryNameMatches(entry, linesLow[1])) then
				local okOpl = true
				if entry.requireVolume3 then
					if not hasFullOpl then
						okOpl = false
						needsOpl = true
					elseif not HasVolume3Opl(linesLow) then
						okOpl = false
					end
				end
				if okOpl and entry.oplAllGroups then
					if not hasFullOpl then
						okOpl = false
						needsOpl = true
					else
						for gi = 1, #entry.oplAllGroups do
							if not OplLineMatchesGroup(linesLow, entry.oplAllGroups[gi]) then
								okOpl = false
								break
							end
						end
					end
				end
				if okOpl then
					local disp = (IsEn() and entry.enName) or entry.name
					return true, disp, false
				end
			end
		end
	end

	-- 2. User Dictionary (case-insensitive substring match against name / OPL line 1)
	for i = 1, #RDA.UserEntries do
		local ue = RDA.UserEntries[i]
		if ue and ue.enabled and type(ue.keyword) == "string" and ue.keyword ~= "" then
			local kwLow = string.lower(ue.keyword)
			if string.find(nameLow, kwLow, 1, true) ~= nil
				or (#linesLow >= 1 and string.find(linesLow[1], kwLow, 1, true) ~= nil)
			then
				return true, (nameStr ~= "" and nameStr or ue.keyword), false
			end
		end
	end

	return false, nil, needsOpl
end

----------------------------------------------------------------
-- 3. 4-Layer False-Positive Guards & Discovery Pipeline
----------------------------------------------------------------
function RDA.NotifyTradeOrShopActivity(sourceTag, durationSec)
	local now = NowTime()
	local dur = tonumber(durationSec) or 3.0
	local untilT = now + dur
	if untilT > (RDA.SuppressBackpackUntil or 0) then
		RDA.SuppressBackpackUntil = untilT
	end
end

-- BUG-601: Mark an owned item (e.g. equipped on Paperdoll) so unequip/resurrect never false-alerts
function RDA.MarkOwnedItem(oid)
	oid = tonumber(oid) or 0
	if oid <= 0 then return end
	RDA.SeenAlertedIds[oid] = true
	RDA.PendingEval[oid] = nil
end

function RDA.SeedEquippedItems(playerId)
	local pid = tonumber(playerId)
		or (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId))
		or 0
	if pid <= 0 then return end
	local pd = WindowData and WindowData.Paperdoll and WindowData.Paperdoll[pid]
	if type(pd) ~= "table" then return end
	local maxSlots = tonumber(pd.numSlots) or 24
	for s = 1, maxSlots do
		local ent = pd[s]
		local sid = ent and tonumber(ent.slotId) or 0
		if sid > 0 then
			RDA.SeenAlertedIds[sid] = true
			RDA.PendingEval[sid] = nil
		end
	end
end

function RDA.NotifyResurrection(durationSec)
	local dur = tonumber(durationSec) or 5.0
	RDA.NotifyTradeOrShopActivity("resurrect", dur)
	RDA.SeedEquippedItems()
end

-- BUG-601: Freshly dropped loot/chest items in UO are NEVER pre-insured.
-- Exclude Insured items unconditionally (TID 1061682 / 1076228 or "insured"/"保険").
-- Note: Blessed items are NOT excluded because event/reward drops can arrive pre-blessed.
-- Returns: isInsured (bool), hasKnownOpl (bool)
function RDA.IsItemInsured(oid, livePropData)
	oid = tonumber(oid) or 0
	if oid <= 0 then return false, false end

	local hasKnownOpl = false
	local protMeta = nil
	if ContainerWindow then
		if ContainerWindow.GetProtectMeta then
			local okM, pm = pcall(ContainerWindow.GetProtectMeta, oid)
			if okM and type(pm) == "table" then protMeta = pm end
		end
		if (not protMeta) and ContainerWindow.ProtectCache and type(ContainerWindow.ProtectCache[oid]) == "table" then
			protMeta = ContainerWindow.ProtectCache[oid]
		end
	end
	if protMeta then
		hasKnownOpl = true
		if protMeta.isInsured == true then
			return true, true
		end
	end

	local propSources = {}
	if type(livePropData) == "table" then
		propSources[#propSources + 1] = livePropData
		hasKnownOpl = true
	end
	local winProp = WindowData and WindowData.ItemProperties and WindowData.ItemProperties[oid]
	if type(winProp) == "table" and winProp ~= livePropData then
		propSources[#propSources + 1] = winProp
	end
	local cacheProp = ItemProperties and ItemProperties.CachedObjectProps and ItemProperties.CachedObjectProps[oid]
	if type(cacheProp) == "table" and cacheProp ~= livePropData and cacheProp ~= winProp then
		propSources[#propSources + 1] = cacheProp
	end

	for i = 1, #propSources do
		local pd = propSources[i]
		if type(pd.PropertiesTids) == "table" and #pd.PropertiesTids > 0 then
			hasKnownOpl = true
			for k = 1, #pd.PropertiesTids do
				local tid = tonumber(pd.PropertiesTids[k]) or 0
				if tid == 1061682 or tid == 1076228 then
					return true, true
				end
			end
		end
		if type(pd.PropertiesList) == "table" and #pd.PropertiesList > 0 then
			if #pd.PropertiesList >= 2 then
				hasKnownOpl = true
			end
			for k = 1, #pd.PropertiesList do
				local ln = S(pd.PropertiesList[k])
				if ln ~= "" then
					local low = string.lower(ln)
					if string.find(low, "insured", 1, true) ~= nil
						or string.find(ln, "保険", 1, true) ~= nil
					then
						return true, true
					end
				end
			end
		end
		if ContainerWindow and ContainerWindow.ExtractProtectionFlags then
			local okF, fl = pcall(ContainerWindow.ExtractProtectionFlags, pd)
			if okF and type(fl) == "table" then
				hasKnownOpl = true
				if fl.isInsured == true then
					return true, true
				end
			end
		end
	end

	return false, hasKnownOpl
end

function RDA.MarkIgnoredSource(oid)
	oid = tonumber(oid) or 0
	if oid > 0 then
		MarkIgnoredSource(oid)
		RDA.NewDroppedBags[oid] = nil
		RDA.PendingEval[oid] = nil
	end
end

function RDA.MarkIgnoredContainerItems(containerId, contents, numItems)
	containerId = tonumber(containerId) or 0
	if containerId > 0 then
		MarkIgnoredSource(containerId)
		RDA.NewDroppedBags[containerId] = nil
	end
	if type(contents) == "table" then
		local n = math.max(tonumber(numItems) or 0, #contents)
		for i = 1, n do
			local ent = contents[i]
			local oid = ent and tonumber(ent.objectId) or 0
			if oid > 0 then
				MarkIgnoredSource(oid)
				RDA.PendingEval[oid] = nil
			end
		end
	end
end

function RDA.MarkSelfMoved(oid)
	oid = tonumber(oid) or 0
	if oid <= 0 then return end
	RDA.SelfMovedIds[oid] = NowTime() + 5.0
	RDA.ClearHighlight(oid)
end

function RDA.IsSelfMoved(oid)
	oid = tonumber(oid) or 0
	if oid <= 0 then return false end
	local exp = RDA.SelfMovedIds[oid]
	if not exp then return false end
	if NowTime() <= exp then
		return true
	end
	RDA.SelfMovedIds[oid] = nil
	return false
end

function RDA.SeedOwnedItems(contents, numItems)
	RDA.SeedEquippedItems()
	if type(contents) ~= "table" then return end
	local n = math.max(tonumber(numItems) or 0, #contents)
	for i = 1, n do
		local ent = contents[i]
		local oid = ent and tonumber(ent.objectId) or 0
		if oid > 0 then
			RDA.SeenAlertedIds[oid] = true
			RDA.PendingEval[oid] = nil
		end
	end
end

function RDA.IsNewDroppedBag(containerId)
	containerId = tonumber(containerId) or 0
	if containerId <= 0 then return false end
	if HasIgnoredSource(containerId) then
		RDA.NewDroppedBags[containerId] = nil
		return false
	end
	return RDA.NewDroppedBags[containerId] == true
end

function RDA.ConsumeNewDroppedBag(containerId)
	containerId = tonumber(containerId) or 0
	if containerId > 0 and RDA.NewDroppedBags[containerId] then
		RDA.NewDroppedBags[containerId] = nil
		RDA.SavePendingBags()
	end
end

local function ReadCachedOplLines(oid)
	if not oid or oid <= 0 then return nil, nil end
	local rawName = nil
	local oInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
	if oInfo and oInfo.name and oInfo.name ~= L"" then
		rawName = oInfo.name
	end
	local lines = nil
	local propData = (WindowData and WindowData.ItemProperties and WindowData.ItemProperties[oid])
		or (ItemProperties and ItemProperties.CachedObjectProps and ItemProperties.CachedObjectProps[oid])
		or nil
	if propData and type(propData.PropertiesList) == "table" and #propData.PropertiesList > 0 then
		lines = propData.PropertiesList
		if (not rawName or rawName == L"") and lines[1] and lines[1] ~= L"" then
			rawName = lines[1]
		end
	end
	return rawName, lines
end

local function IsLikelyContainer(oid)
	if not oid or oid <= 0 then return false end
	if WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[oid] then
		return true
	end
	if type(IsContainer) == "function" then
		local ok, res = pcall(IsContainer, oid)
		if ok and res == true then return true end
	end
	local oInfo = WindowData and WindowData.ObjectInfo and WindowData.ObjectInfo[oid]
	local oType = oInfo and tonumber(oInfo.objectType) or 0
	if oType > 0 and ContainerWindow and ContainerWindow.IsContainerObjectType and ContainerWindow.IsContainerObjectType(oType) then
		return true
	end
	return false
end

local function TriggerDiscovery(containerId, oid, matchedName, sourceTag)
	if not RDA.Enabled then return end
	RDA.SeenAlertedIds[oid] = true
	RDA.PendingEval[oid] = nil

	local dispName = tostring(matchedName or "")
	if dispName == "" then
		dispName = "Rare Item"
	end
	RDA.UI.lastAlertStr = dispName

	-- 1. 30-second temporary special slot highlight (Case 1 bag / Case 2 backpack / Case 3 world chest)
	if RDA.SlotColorEnabled and containerId and containerId > 0 then
		RDA.SetSlotHighlight(containerId, oid, dispName)
	end

	-- 2. 10-second rainbow gradient vignette
	if RDA.VignetteEnabled then
		RDA.TriggerRainbowVignette(dispName)
	end

	-- 3. System chat log notification
	if WindowUtils and WindowUtils.ChatPrint then
		local msg = IsEn()
			and ("[Rare Discovery] " .. dispName)
			or  ("[レア発見] " .. dispName)
		pcall(WindowUtils.ChatPrint, W("★ " .. msg), SystemData and SystemData.ChatLogFilters and SystemData.ChatLogFilters.SYSTEM or 0)
	end
	if RDA.UI.pageName and DoesWindowNameExist(RDA.UI.pageName) and WindowGetShowing(RDA.UI.pageName) then
		RDA.RefreshHubPage()
	end
end

local function IsBankContainerOrHierarchy(containerId)
	if not containerId or containerId <= 0 or not ContainerWindow then
		return false
	end
	if ContainerWindow.IsPlayerBankContainer and ContainerWindow.IsPlayerBankContainer(containerId) == true then
		return true
	end
	if ContainerWindow.IsInPlayerBankHierarchy and ContainerWindow.IsInPlayerBankHierarchy(containerId) == true then
		return true
	end
	if ContainerWindow.PlayerBank and ContainerWindow.PlayerBank ~= 0 and containerId == ContainerWindow.PlayerBank then
		return true
	end
	return false
end

function RDA.EvaluateContainerItem(containerId, oid, sourceTag, livePropData, oplResolved)
	if not RDA.Enabled then return false end
	containerId = tonumber(containerId) or 0
	oid = tonumber(oid) or 0
	if containerId <= 0 or oid <= 0 then return false end

	-- BUG-612: Final safety barrier — never alert on items inside player's Bank Box or nested bank containers
	if IsBankContainerOrHierarchy(containerId) then
		RDA.MarkIgnoredSource(oid)
		return false
	end

	if RDA.SeenAlertedIds[oid] or HasIgnoredSource(oid) then
		RDA.PendingEval[oid] = nil
		return false
	end
	if sourceTag == "backpack" then
		if HasWorldLootSeen(oid) or RDA.IsSelfMoved(oid) or NowTime() < (RDA.SuppressBackpackUntil or 0) then
			RDA.PendingEval[oid] = nil
			return false
		end
	end

	-- BUG-601: Never alert on Insured items (existing player gear returned on resurrect/relog/unequip or stored in bank/secure)
	local isInsured, hasKnownOpl = RDA.IsItemInsured(oid, livePropData)
	if isInsured then
		RDA.SeenAlertedIds[oid] = true
		RDA.PendingEval[oid] = nil
		return false
	end

	local rawName, oplLines = ReadCachedOplLines(oid)
	if livePropData and type(livePropData.PropertiesList) == "table" and #livePropData.PropertiesList > 0 then
		oplLines = livePropData.PropertiesList
		if (not rawName or rawName == L"") and oplLines[1] and oplLines[1] ~= L"" then
			rawName = oplLines[1]
		end
	end
	local matched, matchedName, needsOpl = RDA.MatchItem(rawName, oplLines)
	if matched then
		-- BUG-601 / BUG-612: Verify OPL once before alerting in non-corpse containers (backpack / newbag / non-corpse world)
		-- so insured gear whose name matches (e.g. Fortune Armor / Enchantress' Cameo) cannot fire before OPL loads.
		-- Corpses (isCorpse == true) keep zero-delay immediate triggering.
		local isCorpse = false
		if sourceTag == "world" then
			local cData    = WindowData and WindowData.ContainerWindow and WindowData.ContainerWindow[containerId]
			local openInfo = ContainerWindow and ContainerWindow.OpenContainers and ContainerWindow.OpenContainers[containerId]
			isCorpse = (cData and cData.isCorpse == true) or (openInfo and openInfo.isCorpse == true)
		end
		local needInsuredVerify = (not isCorpse)
			and (sourceTag == "backpack" or sourceTag == "newbag" or sourceTag == "world")
			and (not hasKnownOpl)
			and (livePropData == nil)
			and (oplResolved ~= true)
		if needInsuredVerify then
			local now = NowTime()
			if not RDA.PendingEval[oid] then
				RDA.PendingEval[oid] = { cid = containerId, source = sourceTag, addedAt = now }
				if Artemis and Artemis.ContainerFilter and Artemis.ContainerFilter.RequestItemOpl then
					pcall(Artemis.ContainerFilter.RequestItemOpl, oid, containerId)
				end
			end
			return false
		end
		TriggerDiscovery(containerId, oid, matchedName, sourceTag)
		return true
	end
	if needsOpl then
		local now = NowTime()
		if not RDA.PendingEval[oid] then
			RDA.PendingEval[oid] = { cid = containerId, source = sourceTag, addedAt = now }
			if Artemis and Artemis.ContainerFilter and Artemis.ContainerFilter.RequestItemOpl then
				pcall(Artemis.ContainerFilter.RequestItemOpl, oid, containerId)
			end
		end
	else
		RDA.PendingEval[oid] = nil
	end
	return false
end

-- Case 2 (Direct Backpack Drop) + Case 1 (Track Newly Dropped Bag in Backpack)
function RDA.OnBackpackNewItems(bpId, newIds)
	if not RDA.Enabled or type(newIds) ~= "table" or #newIds == 0 then return end
	bpId = tonumber(bpId) or 0
	if bpId <= 0 then return end

	-- BUG-601: Login grace window (6.0s) — seed delayed backpack sync items without alerting or recording as NewDroppedBags
	local sinceLogin = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if sinceLogin < (RDA.LOGIN_GRACE_SEC or 6.0) then
		for i = 1, #newIds do
			local oid = tonumber(newIds[i]) or 0
			if oid > 0 then
				RDA.SeenAlertedIds[oid] = true
				RDA.PendingEval[oid] = nil
			end
		end
		return
	end

	local now = NowTime()
	if now < (RDA.SuppressBackpackUntil or 0) then
		for i = 1, #newIds do
			local oid = tonumber(newIds[i]) or 0
			if oid > 0 then
				MarkIgnoredSource(oid)
				RDA.SeenAlertedIds[oid] = true
				RDA.PendingEval[oid] = nil
			end
		end
		return
	end

	local savedBagDirty = false
	for i = 1, #newIds do
		local oid = tonumber(newIds[i]) or 0
		if oid > 0 then
			if HasWorldLootSeen(oid) or HasIgnoredSource(oid) or RDA.IsSelfMoved(oid) or RDA.SeenAlertedIds[oid] then
				-- Case 3 looted into backpack, bank/secure/vendor/trade item, or self-dragged item -> NEVER alert or tint!
			else
				-- BUG-575 (ML-07): Only record actual containers in NewDroppedBags (never normal loot items)
				if IsLikelyContainer(oid) then
					RDA.NewDroppedBags[oid] = true
					savedBagDirty = true
				end
				-- Evaluate as direct drop (Case 2)
				RDA.EvaluateContainerItem(bpId, oid, "backpack")
			end
		end
	end
	if savedBagDirty then
		RDA.SavePendingBags()
	end
end

-- Case 1: Newly Dropped Bag Opened
function RDA.OnNewDroppedBagOpened(bagId, contents, numItems)
	if not RDA.Enabled then return end
	bagId = tonumber(bagId) or 0
	if bagId <= 0 or not RDA.IsNewDroppedBag(bagId) then return end
	if type(contents) ~= "table" then return end
	local n = math.max(tonumber(numItems) or 0, #contents)
	if n <= 0 then return end
	RDA.ConsumeNewDroppedBag(bagId)
	for i = 1, n do
		local ent = contents[i]
		local oid = ent and tonumber(ent.objectId) or 0
		if oid > 0 then
			RDA.EvaluateContainerItem(bagId, oid, "newbag")
		end
	end
end

-- Case 3: World Loot Container Opened (DH Chest / T-Map / Dragon Nest / Corpse)
function RDA.OnWorldLootContainerItems(containerId, contents, numItems)
	containerId = tonumber(containerId) or 0
	if containerId <= 0 or type(contents) ~= "table" then return end
	-- BUG-612: If containerId is the player's Bank Box or nested bank bag, ignore all items so withdrawal never alerts
	if IsBankContainerOrHierarchy(containerId) then
		RDA.MarkIgnoredContainerItems(containerId, contents, numItems)
		return
	end
	local n = math.max(tonumber(numItems) or 0, #contents)
	for i = 1, n do
		local ent = contents[i]
		local oid = ent and tonumber(ent.objectId) or 0
		if oid > 0 then
			-- Record unconditionally so moving/looting to backpack never re-alerts or tints in backpack
			MarkWorldLootSeen(oid)
			if RDA.Enabled then
				RDA.EvaluateContainerItem(containerId, oid, "world")
			end
		end
	end
end

-- Callback from ContainerFilter OPL queue / NotifyLiveOplArrived
function RDA.OnItemOplReady(containerId, oid, livePropData, oplResolved)
	oid = tonumber(oid) or 0
	if oid <= 0 then return end
	local pend = RDA.PendingEval[oid]
	if not pend then return end
	local cid = (tonumber(containerId) and tonumber(containerId) > 0) and tonumber(containerId) or pend.cid
	RDA.PendingEval[oid] = nil
	if (NowTime() - (pend.addedAt or 0)) > 15.0 then
		return
	end
	RDA.EvaluateContainerItem(cid, oid, pend.source, livePropData, oplResolved == true)
end

-- BUG-601 Regression Self-Test (Insured guard / Blessed allowed / Case 2 OPL wait / Login grace / Resurrect / Owned seed)
function RDA.RunBug601SelfTest()
	local res = { passed = 0, failed = 0, checks = {} }
	local function chk(cond, name)
		if cond then
			res.passed = res.passed + 1
			res.checks[#res.checks + 1] = { name = name, ok = true }
		else
			res.failed = res.failed + 1
			res.checks[#res.checks + 1] = { name = name, ok = false }
		end
	end

	local origEnabled   = RDA.Enabled
	local origVig       = RDA.VignetteEnabled
	local origSlot      = RDA.SlotColorEnabled
	local origSeen      = RDA.SeenAlertedIds
	local origPend      = RDA.PendingEval
	local origSupp      = RDA.SuppressBackpackUntil
	local origWinData   = WindowData
	local origInterface = Interface

	local okRun, errRun = pcall(function()
		RDA.Enabled               = true
		RDA.VignetteEnabled       = false
		RDA.SlotColorEnabled      = false
		RDA.SeenAlertedIds        = {}
		RDA.PendingEval           = {}
		RDA.SuppressBackpackUntil = 0
		Interface = { TimeSinceLogin = 120.0 }

		local OID_INSURED  = 9006011
		local OID_BLESSED  = 9006012
		local OID_WAIT     = 9006013
		local OID_OWNED    = 9006014
		local OID_LOGIN    = 9006015
		local OID_RESURR   = 9006016

		WindowData = {
			ObjectInfo = {
				[OID_INSURED] = { name = W("Enchantress' Cameo") },
				[OID_BLESSED] = { name = W("Enchantress' Cameo") },
				[OID_WAIT]    = { name = W("Enchantress' Cameo") },
				[OID_OWNED]   = { name = W("Enchantress' Cameo") },
			},
			ItemProperties = {
				[OID_INSURED] = { PropertiesTids = { 1042971, 1061682 }, PropertiesList = { W("Enchantress' Cameo"), W("Insured") } },
				[OID_BLESSED] = { PropertiesTids = { 1042971, 1038021 }, PropertiesList = { W("Enchantress' Cameo"), W("Blessed") } },
			},
		}

		-- 1. Insured item MUST NOT alert and MUST be recorded in SeenAlertedIds
		local firedIns = RDA.EvaluateContainerItem(100, OID_INSURED, "backpack")
		chk(firedIns == false and RDA.SeenAlertedIds[OID_INSURED] == true, "CASE1_INSURED_EXCLUDED")

		-- 2. Blessed-only item MUST still alert
		local firedBls = RDA.EvaluateContainerItem(100, OID_BLESSED, "backpack")
		chk(firedBls == true, "CASE2_BLESSED_STILL_ALERTS")

		-- 3. Case 2 without OPL waits in PendingEval, then blocks when Insured OPL arrives
		local firedWait = RDA.EvaluateContainerItem(100, OID_WAIT, "backpack")
		chk(firedWait == false and RDA.PendingEval[OID_WAIT] ~= nil, "CASE3A_WAIT_FOR_OPL")
		RDA.OnItemOplReady(100, OID_WAIT, { PropertiesTids = { 1061682 }, PropertiesList = { W("Enchantress' Cameo"), W("保険") } })
		chk(RDA.SeenAlertedIds[OID_WAIT] == true and RDA.PendingEval[OID_WAIT] == nil, "CASE3B_BLOCKED_ON_INSURED_OPL")

		-- 4. MarkOwnedItem blocks subsequent backpack return
		RDA.MarkOwnedItem(OID_OWNED)
		local firedOwned = RDA.EvaluateContainerItem(100, OID_OWNED, "backpack")
		chk(firedOwned == false, "CASE4_OWNED_EQUIP_BLOCKED")

		-- 5. Login grace (< 6.0s) seeds SeenAlertedIds without alerting
		Interface = { TimeSinceLogin = 2.0 }
		RDA.OnBackpackNewItems(100, { OID_LOGIN })
		chk(RDA.SeenAlertedIds[OID_LOGIN] == true and RDA.PendingEval[OID_LOGIN] == nil, "CASE5_LOGIN_GRACE_SEEDS")

		-- 6. NotifyResurrection suppresses backpack alerts and marks SeenAlertedIds
		Interface = { TimeSinceLogin = 120.0 }
		RDA.NotifyResurrection(5.0)
		RDA.OnBackpackNewItems(100, { OID_RESURR })
		chk(RDA.SeenAlertedIds[OID_RESURR] == true and RDA.PendingEval[OID_RESURR] == nil, "CASE6_RESURRECT_SUPPRESS_SEEDS")
	end)

	RDA.Enabled               = origEnabled
	RDA.VignetteEnabled       = origVig
	RDA.SlotColorEnabled      = origSlot
	RDA.SeenAlertedIds        = origSeen
	RDA.PendingEval           = origPend
	RDA.SuppressBackpackUntil = origSupp
	WindowData                = origWinData
	Interface                 = origInterface

	if not okRun then
		chk(false, "RUNTIME_ERROR: " .. tostring(errRun))
	end
	return res
end

----------------------------------------------------------------
-- 4. 30-Second Temporary Container Slot Highlight (Plan A)
----------------------------------------------------------------
local function SyncTtlTick()
	if not (Artemis and Artemis.Scheduler) then return end
	local hasAny = (next(RDA.ActiveSlotHighlights) ~= nil)
	if hasAny and not RDA.TtlTickActive then
		RDA.TtlTickActive = true
		Artemis.Scheduler.Register(RDA.TTL_TICK, "1s", RDA.OnTtlSweep)
	elseif (not hasAny) and RDA.TtlTickActive then
		RDA.TtlTickActive = false
		Artemis.Scheduler.Unregister(RDA.TTL_TICK)
	end
end

function RDA.SetSlotHighlight(containerId, oid, matchedName)
	containerId = tonumber(containerId) or 0
	oid = tonumber(oid) or 0
	if containerId <= 0 or oid <= 0 then return end
	RDA.ActiveSlotHighlights[oid] = {
		containerId = containerId,
		expireAt    = NowTime() + RDA.SLOT_TTL_SEC,
		matchedName = tostring(matchedName or ""),
	}
	SyncTtlTick()
	if ContainerWindow and ContainerWindow.RefreshContainerFilterVisuals then
		pcall(ContainerWindow.RefreshContainerFilterVisuals, containerId)
	end
end

function RDA.GetSlotHighlight(containerId, oid)
	if not RDA.Enabled or not RDA.SlotColorEnabled then return nil end
	containerId = tonumber(containerId) or 0
	oid = tonumber(oid) or 0
	if containerId <= 0 or oid <= 0 then return nil end
	local h = RDA.ActiveSlotHighlights[oid]
	if not h then return nil end
	if h.containerId ~= containerId then
		return nil
	end
	if NowTime() >= (h.expireAt or 0) then
		RDA.ActiveSlotHighlights[oid] = nil
		SyncTtlTick()
		return nil
	end
	return {
		r           = 255,
		g           = 108,
		b           = 242,
		badgeW      = W("★RARE"),
		matchedName = h.matchedName,
	}
end

function RDA.ClearHighlight(oid)
	oid = tonumber(oid) or 0
	if oid <= 0 then return end
	local h = RDA.ActiveSlotHighlights[oid]
	if not h then return end
	local cid = h.containerId
	RDA.ActiveSlotHighlights[oid] = nil
	SyncTtlTick()
	if cid and cid > 0 and ContainerWindow and ContainerWindow.RefreshContainerFilterVisuals then
		pcall(ContainerWindow.RefreshContainerFilterVisuals, cid)
	end
end

function RDA.ClearHighlightsForContainer(containerId)
	containerId = tonumber(containerId) or 0
	if containerId <= 0 then return end
	local removed = false
	for oid, h in pairs(RDA.ActiveSlotHighlights) do
		if h and h.containerId == containerId then
			RDA.ActiveSlotHighlights[oid] = nil
			removed = true
		end
	end
	if removed then
		SyncTtlTick()
	end
end

function RDA.OnTtlSweep()
	local now = NowTime()
	local dirtyCids = {}
	for oid, h in pairs(RDA.ActiveSlotHighlights) do
		if (not h) or now >= (h.expireAt or 0) then
			if h and h.containerId then
				dirtyCids[h.containerId] = true
			end
			RDA.ActiveSlotHighlights[oid] = nil
		end
	end
	-- Also prune stale PendingEval (> 15s)
	for oid, p in pairs(RDA.PendingEval) do
		if (not p) or (now - (p.addedAt or 0)) > 15.0 then
			RDA.PendingEval[oid] = nil
		end
	end
	for cid, _ in pairs(dirtyCids) do
		if ContainerWindow and ContainerWindow.RefreshContainerFilterVisuals then
			pcall(ContainerWindow.RefreshContainerFilterVisuals, cid)
		end
	end
	SyncTtlTick()
end

----------------------------------------------------------------
-- 5. 10-Second Flowing Rainbow Gradient Vignette (0.00ms Idle)
----------------------------------------------------------------
local QUAD_SPECS = {
	{ suffix = "Q1", tx = 0,   ty = 0,   phase = 0.00 }, -- Top-Left
	{ suffix = "Q2", tx = 256, ty = 0,   phase = 0.25 }, -- Top-Right
	{ suffix = "Q3", tx = 256, ty = 256, phase = 0.50 }, -- Bottom-Right
	{ suffix = "Q4", tx = 0,   ty = 256, phase = 0.75 }, -- Bottom-Left
}

local function HsvToRgb255(h, s, v)
	h = h - math.floor(h)
	local i = math.floor(h * 6)
	local f = h * 6 - i
	local p = v * (1 - s)
	local q = v * (1 - f * s)
	local t = v * (1 - (1 - f) * s)
	local r, g, b
	local m = i % 6
	if m == 0 then r, g, b = v, t, p
	elseif m == 1 then r, g, b = q, v, p
	elseif m == 2 then r, g, b = p, v, t
	elseif m == 3 then r, g, b = p, q, v
	elseif m == 4 then r, g, b = t, p, v
	else r, g, b = v, p, q end
	return math.floor(r * 255 + 0.5), math.floor(g * 255 + 0.5), math.floor(b * 255 + 0.5)
end

local function GetViewportSize()
	if Artemis and Artemis.CombatVignetteAndCompass and Artemis.CombatVignetteAndCompass.GetViewportSize then
		return Artemis.CombatVignetteAndCompass.GetViewportSize()
	end
	local uiScale = (InterfaceCore and tonumber(InterfaceCore.scale) and InterfaceCore.scale > 0.1) and InterfaceCore.scale or 1.0
	local rx = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 1280
	local ry = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 720
	return math.max(640, math.floor(rx / uiScale + 0.5)), math.max(480, math.floor(ry / uiScale + 0.5))
end

function RDA.EnsureVignetteWindow()
	local host = RDA.VIGNETTE_HOST
	if not DoesWindowNameExist(host) then
		CreateWindowFromTemplate(host, "ArtemisScreenOverlayHostTemplate", "Root")
		if not DoesWindowNameExist(host) then return false end
		WindowSetHandleInput(host, false)
		WindowSetShowing(host, false)
	end

	-- 4 quadrant overlays + 1 soft blending halo (all share artemis_vignette_soft, 0 extra VRAM)
	for i = 1, #QUAD_SPECS do
		local q = QUAD_SPECS[i]
		local img = host .. q.suffix
		if not DoesWindowNameExist(img) then
			CreateWindowFromTemplate(img, "ArtemisScreenOverlayImgTemplate", host)
			if DoesWindowNameExist(img) then
				WindowSetHandleInput(img, false)
				pcall(DynamicImageSetTexture, img, "artemis_vignette_soft", q.tx, q.ty)
				if DynamicImageSetTextureDimensions then
					pcall(DynamicImageSetTextureDimensions, img, 256, 256)
				end
				if DynamicImageSetTextureScale then
					pcall(DynamicImageSetTextureScale, img, 1.0)
				end
			end
		end
	end
	local blendImg = host .. "Blend"
	if not DoesWindowNameExist(blendImg) then
		CreateWindowFromTemplate(blendImg, "ArtemisScreenOverlayImgTemplate", host)
		if DoesWindowNameExist(blendImg) then
			WindowSetHandleInput(blendImg, false)
			pcall(DynamicImageSetTexture, blendImg, "artemis_vignette_soft", 0, 0)
			if DynamicImageSetTextureDimensions then
				pcall(DynamicImageSetTextureDimensions, blendImg, 512, 512)
			end
			if DynamicImageSetTextureScale then
				pcall(DynamicImageSetTextureScale, blendImg, 1.0)
			end
		end
	end
	RDA.SyncVignetteLayout()
	return true
end

function RDA.SyncVignetteLayout()
	local host = RDA.VIGNETTE_HOST
	if not DoesWindowNameExist(host) then return end
	local vw, vh = GetViewportSize()
	WindowClearAnchors(host)
	WindowAddAnchor(host, "topleft", "Root", "topleft", 0, 0)
	WindowAddAnchor(host, "bottomright", "Root", "bottomright", 0, 0)
	WindowSetDimensions(host, vw, vh)

	-- Slight 1.08x overscan keeps center ~80% crystal clear while edges glow softly
	local ow = math.floor(vw * 1.08 + 0.5)
	local oh = math.floor(vh * 1.08 + 0.5)
	local halfW = math.floor(ow * 0.5 + 0.5)
	local halfH = math.floor(oh * 0.5 + 0.5)
	local ox = math.floor((vw - ow) * 0.5)
	local oy = math.floor((vh - oh) * 0.5)

	local coords = {
		{ x = ox,         y = oy },
		{ x = ox + halfW, y = oy },
		{ x = ox + halfW, y = oy + halfH },
		{ x = ox,         y = oy + halfH },
	}
	for i = 1, #QUAD_SPECS do
		local img = host .. QUAD_SPECS[i].suffix
		if DoesWindowNameExist(img) then
			WindowClearAnchors(img)
			WindowAddAnchor(img, "topleft", host, "topleft", coords[i].x, coords[i].y)
			WindowSetDimensions(img, halfW + 1, halfH + 1)
		end
	end
	local blendImg = host .. "Blend"
	if DoesWindowNameExist(blendImg) then
		WindowClearAnchors(blendImg)
		WindowAddAnchor(blendImg, "center", host, "center", 0, 0)
		WindowSetDimensions(blendImg, ow, oh)
	end
end

function RDA.StopVignetteImmediate()
	RDA.VignetteActive  = false
	RDA.VignetteElapsed = 0.0
	if Artemis and Artemis.Scheduler then
		Artemis.Scheduler.Unregister(RDA.VIGNETTE_TICK)
	end
	if DoesWindowNameExist(RDA.VIGNETTE_HOST) then
		WindowSetShowing(RDA.VIGNETTE_HOST, false)
	end
end

function RDA.TriggerRainbowVignette(reasonName)
	if not RDA.EnsureVignetteWindow() then return end
	RDA.SyncVignetteLayout()
	RDA.VignetteElapsed = 0.0
	WindowSetShowing(RDA.VIGNETTE_HOST, true)
	if not RDA.VignetteActive then
		RDA.VignetteActive = true
		if Artemis and Artemis.Scheduler then
			Artemis.Scheduler.Register(RDA.VIGNETTE_TICK, "frame", RDA.OnVignetteTick)
		end
	end
	RDA.OnVignetteTick(0.016)
end

function RDA.OnVignetteTick(dt)
	if not RDA.VignetteActive then
		RDA.StopVignetteImmediate()
		return
	end
	dt = tonumber(dt) or 0.016
	if dt < 0 then dt = 0 end
	if dt > 0.1 then dt = 0.1 end

	RDA.VignetteElapsed = RDA.VignetteElapsed + dt
	local t   = RDA.VignetteElapsed
	local dur = RDA.VIGNETTE_DURATION
	if t >= dur then
		RDA.StopVignetteImmediate()
		return
	end

	-- Envelope: 0.35s fade-in -> 8.65s smooth pulse -> 1.00s fade-out
	local env
	if t < 0.35 then
		env = t / 0.35
	elseif t > (dur - 1.0) then
		env = (dur - t) / 1.0
	else
		env = 1.0
	end
	if env < 0 then env = 0 end
	if env > 1 then env = 1 end

	-- Gentle shimmer pulse
	local pulse = 0.80 + 0.20 * math.sin(t * 2.0 * math.pi * 0.85)
	local baseAlpha = 0.72 * env * pulse

	-- Safety coordination with CombatVignetteAndCompass danger warnings
	local dangerState = (Artemis and Artemis.CombatVignetteAndCompass and Artemis.CombatVignetteAndCompass.ActiveState) or nil
	if dangerState == "mortal" or dangerState == "lowhp" or dangerState == "poison" or dangerState == "paralyze" then
		baseAlpha = baseAlpha * 0.18
	end

	-- Smooth rotating rainbow spectrum (0.42 rev/sec -> ~4.2 full cycles in 10s)
	local baseHue = (t * 0.42) % 1.0
	local host = RDA.VIGNETTE_HOST
	for i = 1, #QUAD_SPECS do
		local q = QUAD_SPECS[i]
		local img = host .. q.suffix
		if DoesWindowNameExist(img) then
			local r, g, b = HsvToRgb255(baseHue + q.phase, 0.86, 1.0)
			WindowSetTintColor(img, r, g, b)
			WindowSetAlpha(img, baseAlpha)
		end
	end
	local blendImg = host .. "Blend"
	if DoesWindowNameExist(blendImg) then
		local br, bg, bb = HsvToRgb255(baseHue + 0.125, 0.78, 1.0)
		WindowSetTintColor(blendImg, br, bg, bb)
		WindowSetAlpha(blendImg, baseAlpha * 0.32)
	end
end

----------------------------------------------------------------
-- 6. Artemis EntertainmentHub Sub-Page ("レア発見辞書")
----------------------------------------------------------------
local function GetCategoryTag(cat)
	if cat == "psc120" then
		return IsEn() and "PS 120 Only" or "PS120限定"
	elseif cat == "mask" then
		return IsEn() and "Mask+2Skills" or "仮面+スキル2"
	elseif cat == "mastery3" then
		return IsEn() and "Vol.III Only" or "Vol.III限定"
	end
	return IsEn() and "Unique Drop" or "固有ドロップ"
end

function RDA.StartPickTargetItem()
	if not RequestTargetInfo then
		RDA.UI.statusMsg = "ターゲットAPIを利用できません。"
		RDA.RefreshHubPage()
		return
	end
	local hubWin = (Artemis.Entertainment and Artemis.Entertainment.WindowName) or "ArtemisEntertainmentHub"
	RDA.UI.pickingItem = true
	if DoesWindowNameExist(hubWin) then
		pcall(WindowUnregisterEventHandler, hubWin, SystemData.Events.TARGET_SEND_ID_CLIENT)
		pcall(WindowRegisterEventHandler, hubWin, SystemData.Events.TARGET_SEND_ID_CLIENT, "ArtemisRDA.OnPickTargetReceived")
	end
	RDA.UI.statusMsg = "辞書に追加したいゲーム内アイテムをクリックしてください…"
	RDA.RefreshHubPage()
	pcall(RequestTargetInfo)
end

function RDA.OnPickTargetReceived()
	RDA.UI.pickingItem = false
	local hubWin = (Artemis.Entertainment and Artemis.Entertainment.WindowName) or "ArtemisEntertainmentHub"
	if DoesWindowNameExist(hubWin) then
		pcall(WindowUnregisterEventHandler, hubWin, SystemData.Events.TARGET_SEND_ID_CLIENT)
	end
	local objId = SystemData and SystemData.RequestInfo and tonumber(SystemData.RequestInfo.ObjectId) or 0
	if objId <= 0 then
		RDA.UI.statusMsg = "アイテム指定がキャンセルされました。"
		RDA.RefreshHubPage()
		return
	end
	local rawName, oplLines = ReadCachedOplLines(objId)
	local picked = StripLeadingCount(S(rawName))
	if picked == "" and oplLines and oplLines[1] then
		picked = StripLeadingCount(S(oplLines[1]))
	end
	if picked == "" then
		RDA.UI.statusMsg = "アイテム名を取得できませんでした。バッグを開いた状態で再度お試しください。"
		RDA.RefreshHubPage()
		return
	end
	local okAdd, res = RDA.AddUserKeyword(picked)
	RDA.UI.mode = "user"
	RDA.UI.page = 1
	if okAdd then
		RDA.UI.statusMsg = string.format("ユーザー辞書へ追加しました: %s", tostring(res))
	elseif res == "duplicate" then
		RDA.UI.statusMsg = string.format("既に登録済みのため ON にしました: %s", picked)
	else
		RDA.UI.statusMsg = "追加できませんでした。"
	end
	RDA.RefreshHubPage()
end

function RDA.BuildHubPage(page)
	local UI = Artemis.UI
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}
	RDA.UI.pageName = page

	-- Row 1 (y=8, h=26): Global switches + 10s Rainbow Vignette Test
	UI.CreateButton(page, page .. "BtnMasterToggle", {
		text      = "[✓] アラート ON",
		x         = 10,
		y         = 8,
		width     = 122,
		height    = 26,
		fontScale = 0.76,
		flatNav   = true,
		noStripe  = true,
		align     = "left",
		labelX    = 8,
		tooltip   = "レアアイテム発見アラート全体のON/OFFを切り替えます。",
		onClick   = function()
			RDA.Enabled = not RDA.Enabled
			if not RDA.Enabled then
				RDA.StopVignetteImmediate()
			end
			RDA.SaveSettings()
			RDA.RefreshHubPage()
		end,
	})

	UI.CreateButton(page, page .. "BtnVignetteToggle", {
		text      = "[✓] 虹ビネット",
		x         = 136,
		y         = 8,
		width     = 114,
		height    = 26,
		fontScale = 0.76,
		flatNav   = true,
		noStripe  = true,
		align     = "left",
		labelX    = 8,
		tooltip   = "発見時に画面外周を10秒間虹色グラデーションで光らせます。",
		onClick   = function()
			RDA.VignetteEnabled = not RDA.VignetteEnabled
			if not RDA.VignetteEnabled then
				RDA.StopVignetteImmediate()
			end
			RDA.SaveSettings()
			RDA.RefreshHubPage()
		end,
	})

	UI.CreateButton(page, page .. "BtnSlotColorToggle", {
		text      = "[✓] 30秒枠強調",
		x         = 254,
		y         = 8,
		width     = 124,
		height    = 26,
		fontScale = 0.76,
		flatNav   = true,
		noStripe  = true,
		align     = "left",
		labelX    = 8,
		tooltip   = "発見アイテムのコンテナ枠を30秒間特殊カラーで強調します（移動または窓クローズで解除）。",
		onClick   = function()
			RDA.SlotColorEnabled = not RDA.SlotColorEnabled
			RDA.SaveSettings()
			if ContainerWindow and ContainerWindow.RefreshAllFilteredContainers then
				pcall(ContainerWindow.RefreshAllFilteredContainers)
			end
			RDA.RefreshHubPage()
		end,
	})

	UI.CreateButton(page, page .. "BtnTestFx", {
		text      = "虹演出テスト(10秒)",
		x         = 464,
		y         = 8,
		width     = 138,
		height    = 26,
		fontScale = 0.74,
		style     = "primary",
		tooltip   = "10秒間の虹色グラデーションビネット演出をテスト再生します。",
		onClick   = function()
			RDA.TriggerRainbowVignette("Preview")
			RDA.UI.statusMsg = "虹色グラデーションビネット（10秒）をテスト再生中です。"
			RDA.RefreshHubPage()
		end,
	})

	-- Row 2 (y=40, h=26): Mode Tabs (Master / User) + Search Filter
	UI.CreateButton(page, page .. "BtnModeMaster", {
		text      = "マスター辞書 (16)",
		x         = 10,
		y         = 40,
		width     = 140,
		height    = 26,
		fontScale = 0.74,
		flatNav   = true,
		noStripe  = true,
		tooltip   = "UI同梱のマスター辞書一覧を表示します（アップデート追加分も自動でONになります）。",
		onClick   = function()
			RDA.UI.mode = "master"
			RDA.UI.page = 1
			RDA.RefreshHubPage()
		end,
	})

	UI.CreateButton(page, page .. "BtnModeUser", {
		text      = "ユーザー辞書 (0)",
		x         = 154,
		y         = 40,
		width     = 134,
		height    = 26,
		fontScale = 0.74,
		flatNav   = true,
		noStripe  = true,
		tooltip   = "ユーザーが自由に追加・削除できるカスタム辞書一覧を表示します。",
		onClick   = function()
			RDA.UI.mode = "user"
			RDA.UI.page = 1
			RDA.RefreshHubPage()
		end,
	})

	UI.CreateEditBox(page, page .. "SearchBox", {
		template  = "ArtemisCrispEditBoxTemplate",
		font      = "UO_Chat_UMEGOTHIC_13pt",
		x         = 296,
		y         = 40,
		width     = 182,
		height    = 26,
		onEnter   = function()
			local rawW = TextEditBoxGetText(page .. "SearchBoxInput")
			RDA.UI.searchQuery = Trim(S(rawW))
			RDA.UI.page = 1
			RDA.RefreshHubPage()
		end,
	})

	UI.CreateButton(page, page .. "BtnSearchGo", {
		text      = "検索",
		x         = 482,
		y         = 40,
		width     = 56,
		height    = 26,
		fontScale = 0.74,
		tooltip   = "入力したキーワードで辞書一覧を絞り込みます。",
		onClick   = function()
			local rawW = TextEditBoxGetText(page .. "SearchBoxInput")
			RDA.UI.searchQuery = Trim(S(rawW))
			RDA.UI.page = 1
			RDA.RefreshHubPage()
		end,
	})

	UI.CreateButton(page, page .. "BtnSearchClear", {
		text      = "解除",
		x         = 542,
		y         = 40,
		width     = 60,
		height    = 26,
		fontScale = 0.74,
		tooltip   = "検索絞り込みを解除して全件表示へ戻します。",
		onClick   = function()
			RDA.UI.searchQuery = ""
			RDA.UI.page = 1
			if DoesWindowNameExist(page .. "SearchBoxInput") then
				TextEditBoxSetText(page .. "SearchBoxInput", L"")
			end
			RDA.RefreshHubPage()
		end,
	})

	-- Row 3 (y=72, h=26): User Dictionary Add Input + Text Add + In-Game Target Pick
	UI.CreateEditBox(page, page .. "AddBox", {
		template  = "ArtemisCrispEditBoxTemplate",
		font      = "UO_Chat_UMEGOTHIC_13pt",
		x         = 10,
		y         = 72,
		width     = 312,
		height    = 26,
		onEnter   = function()
			local rawW = TextEditBoxGetText(page .. "AddBoxInput")
			local txt = Trim(S(rawW))
			local okAdd, res = RDA.AddUserKeyword(txt)
			if okAdd then
				TextEditBoxSetText(page .. "AddBoxInput", L"")
				RDA.UI.mode = "user"
				RDA.UI.page = 1
				RDA.UI.statusMsg = string.format("ユーザー辞書へ追加しました: %s", tostring(res))
			elseif res == "duplicate" then
				RDA.UI.mode = "user"
				RDA.UI.statusMsg = string.format("既に登録済みのため ON にしました: %s", txt)
			else
				RDA.UI.statusMsg = "追加したいアイテム名を入力してください。"
			end
			RDA.RefreshHubPage()
		end,
	})

	UI.CreateButton(page, page .. "BtnAddText", {
		text      = "辞書へ追加",
		x         = 326,
		y         = 72,
		width     = 94,
		height    = 26,
		fontScale = 0.74,
		style     = "primary",
		tooltip   = "左の入力欄のアイテム名をユーザー辞書へ追加します。",
		onClick   = function()
			local rawW = TextEditBoxGetText(page .. "AddBoxInput")
			local txt = Trim(S(rawW))
			local okAdd, res = RDA.AddUserKeyword(txt)
			if okAdd then
				TextEditBoxSetText(page .. "AddBoxInput", L"")
				RDA.UI.mode = "user"
				RDA.UI.page = 1
				RDA.UI.statusMsg = string.format("ユーザー辞書へ追加しました: %s", tostring(res))
			elseif res == "duplicate" then
				RDA.UI.mode = "user"
				RDA.UI.statusMsg = string.format("既に登録済みのため ON にしました: %s", txt)
			else
				RDA.UI.statusMsg = "追加したいアイテム名を入力してください。"
			end
			RDA.RefreshHubPage()
		end,
	})

	UI.CreateButton(page, page .. "BtnPickItem", {
		text      = "ゲーム内アイテム指定",
		x         = 424,
		y         = 72,
		width     = 178,
		height    = 26,
		fontScale = 0.74,
		tooltip   = "ターゲットカーソルでゲーム内のアイテムをクリックして名前をユーザー辞書へ自動登録します。",
		onClick   = function()
			RDA.StartPickTargetItem()
		end,
	})

	-- Row 4 (y=104..332): Fixed 8-Row Pooled Dictionary List (zero CreateWindow on page switch)
	for i = 1, RDA.UI_ROWS do
		local ry = 104 + (i - 1) * 28
		local rowIdx = i
		UI.CreateButton(page, page .. "RowChk_" .. i, {
			text      = "",
			x         = 10,
			y         = ry,
			width     = 458,
			height    = 25,
			fontScale = 0.74,
			flatNav   = true,
			noStripe  = true,
			align     = "left",
			labelX    = 8,
			tooltip   = "クリックでこのアイテムの検知ON/OFFを切り替えます。",
			onClick   = function()
				RDA.OnClickRowToggle(rowIdx)
			end,
		})
		UI.CreateLabel(page, page .. "RowTag_" .. i, {
			text      = "",
			x         = 472,
			y         = ry + 4,
			width     = 130,
			height    = 18,
			fontScale = 0.70,
			align     = "right",
			wordWrap  = false,
			color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
		})
		UI.CreateButton(page, page .. "RowDel_" .. i, {
			text       = "削除",
			x          = 522,
			y          = ry,
			width      = 80,
			height     = 25,
			fontScale  = 0.72,
			style      = "danger",
			flatNav    = true,
			noStripe   = true,
			tooltip    = "このユーザー辞書エントリを削除します。",
			onDblClick = function() end,
			onClick    = function()
				RDA.OnClickRowDelete(rowIdx)
			end,
		})
	end

	UI.CreateLabel(page, page .. "LblEmpty", {
		text      = "該当する辞書エントリがありません。",
		x         = 14,
		y         = 180,
		width     = 584,
		height    = 24,
		fontScale = 0.78,
		align     = "center",
		color     = theme.TextSecondary or { r = 148, g = 163, b = 184 },
	})

	-- Row 5 (y=340): Pagination + Status line
	UI.CreateButton(page, page .. "BtnPrev", {
		text      = "前へ",
		x         = 10,
		y         = 342,
		width     = 64,
		height    = 24,
		fontScale = 0.72,
		tooltip   = "前のページを表示します。",
		onClick   = function()
			if RDA.UI.page > 1 then
				RDA.UI.page = RDA.UI.page - 1
				RDA.RefreshHubPage()
			end
		end,
	})

	UI.CreateLabel(page, page .. "LblPage", {
		text      = "1 / 1",
		x         = 78,
		y         = 345,
		width     = 72,
		height    = 18,
		fontScale = 0.74,
		align     = "center",
		wordWrap  = false,
		color     = theme.TextPrimary or { r = 226, g = 232, b = 240 },
	})

	UI.CreateButton(page, page .. "BtnNext", {
		text      = "次へ",
		x         = 154,
		y         = 342,
		width     = 64,
		height    = 24,
		fontScale = 0.72,
		tooltip   = "次のページを表示します。",
		onClick   = function()
			RDA.UI.page = RDA.UI.page + 1
			RDA.RefreshHubPage()
		end,
	})

	UI.CreateLabel(page, page .. "LblStatus", {
		text      = "",
		x         = 226,
		y         = 345,
		width     = 376,
		height    = 18,
		fontScale = 0.70,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})
end

local function BuildFilteredRowList()
	local qLow = string.lower(Trim(RDA.UI.searchQuery or ""))
	local list = {}
	if RDA.UI.mode == "master" then
		local masters = RDA.GetMasterEntries()
		for i = 1, #masters do
			local e = masters[i]
			if e then
				local label = (IsEn() and e.enName) or e.name
				local matchQ = (qLow == "")
					or (string.find(string.lower(e.name or ""), qLow, 1, true) ~= nil)
					or (string.find(string.lower(e.enName or ""), qLow, 1, true) ~= nil)
					or (string.find(string.lower(e.id or ""), qLow, 1, true) ~= nil)
				if matchQ then
					list[#list + 1] = {
						kind    = "master",
						id      = e.id,
						enabled = RDA.IsMasterEntryEnabled(e.id),
						label   = label,
						tag     = GetCategoryTag(e.category),
					}
				end
			end
		end
	else
		for i = 1, #RDA.UserEntries do
			local e = RDA.UserEntries[i]
			if e then
				local matchQ = (qLow == "")
					or (string.find(string.lower(e.keyword or ""), qLow, 1, true) ~= nil)
				if matchQ then
					list[#list + 1] = {
						kind    = "user",
						userIdx = i,
						enabled = (e.enabled == true),
						label   = e.keyword,
						tag     = "",
					}
				end
			end
		end
	end
	return list
end

function RDA.OnClickRowToggle(rowIdx)
	local list = BuildFilteredRowList()
	local idx = ((RDA.UI.page - 1) * RDA.UI_ROWS) + rowIdx
	local item = list[idx]
	if not item then return end
	if item.kind == "master" then
		RDA.ToggleMasterEntry(item.id)
	elseif item.kind == "user" then
		RDA.ToggleUserEntry(item.userIdx)
	end
	RDA.RefreshHubPage()
end

function RDA.OnClickRowDelete(rowIdx)
	local list = BuildFilteredRowList()
	local idx = ((RDA.UI.page - 1) * RDA.UI_ROWS) + rowIdx
	local item = list[idx]
	if not item or item.kind ~= "user" then return end
	local kw = item.label or ""
	RDA.RemoveUserEntry(item.userIdx)
	RDA.UI.statusMsg = string.format("ユーザー辞書から削除しました: %s", kw)
	RDA.RefreshHubPage()
end

function RDA.RefreshHubPage()
	local page = RDA.UI.pageName
	if not page or not DoesWindowNameExist(page) then return end
	local UI = Artemis.UI
	local en = IsEn()

	local function Chk(b) return b and "[✓] " or "[ ] " end
	UI.SetButtonStyle(page .. "BtnMasterToggle", RDA.Enabled and "primary" or "default",
		Chk(RDA.Enabled) .. (en and (RDA.Enabled and "Alert ON" or "Alert OFF") or (RDA.Enabled and "アラート ON" or "アラート OFF")))
	UI.SetButtonStyle(page .. "BtnVignetteToggle", RDA.VignetteEnabled and "primary" or "default",
		Chk(RDA.VignetteEnabled) .. (en and "Rainbow FX" or "虹ビネット"))
	UI.SetButtonStyle(page .. "BtnSlotColorToggle", RDA.SlotColorEnabled and "primary" or "default",
		Chk(RDA.SlotColorEnabled) .. (en and "30s Slot Glow" or "30秒枠強調"))

	local mCount = #RDA.GetMasterEntries()
	local uCount = #RDA.UserEntries
	UI.SetButtonStyle(page .. "BtnModeMaster", (RDA.UI.mode == "master") and "primary" or "default",
		en and string.format("Master Dict (%d)", mCount) or string.format("マスター辞書 (%d)", mCount))
	UI.SetButtonStyle(page .. "BtnModeUser", (RDA.UI.mode == "user") and "primary" or "default",
		en and string.format("User Dict (%d)", uCount) or string.format("ユーザー辞書 (%d)", uCount))

	local list = BuildFilteredRowList()
	local totalPages = math.max(1, math.ceil(#list / RDA.UI_ROWS))
	if RDA.UI.page < 1 then RDA.UI.page = 1 end
	if RDA.UI.page > totalPages then RDA.UI.page = totalPages end

	WindowSetShowing(page .. "LblEmpty", #list == 0)
	if #list == 0 then
		local emptyMsg = (RDA.UI.mode == "user" and Trim(RDA.UI.searchQuery) == "")
			and "ユーザー辞書はまだ空です。上の入力欄または「ゲーム内アイテム指定」から追加できます。"
			or  "該当する辞書エントリがありません。"
		LabelSetText(page .. "LblEmpty", W(emptyMsg))
	end

	local startIdx = (RDA.UI.page - 1) * RDA.UI_ROWS
	for i = 1, RDA.UI_ROWS do
		local item = list[startIdx + i]
		local chkBtn = page .. "RowChk_" .. i
		local tagLbl = page .. "RowTag_" .. i
		local delBtn = page .. "RowDel_" .. i
		if item then
			WindowSetShowing(chkBtn, true)
			local isUser = (item.kind == "user")
			local chkW = isUser and 506 or 458
			WindowSetDimensions(chkBtn, chkW, 25)
			if DoesWindowNameExist(chkBtn .. "Label") then
				WindowSetDimensions(chkBtn .. "Label", chkW - 14, 21)
			end
			UI.SetButtonStyle(chkBtn, item.enabled and "primary" or "default", Chk(item.enabled) .. tostring(item.label or ""))
			WindowSetShowing(tagLbl, not isUser)
			if not isUser then
				LabelSetText(tagLbl, W(item.tag or ""))
			end
			WindowSetShowing(delBtn, isUser)
		else
			WindowSetShowing(chkBtn, false)
			WindowSetShowing(tagLbl, false)
			WindowSetShowing(delBtn, false)
		end
	end

	LabelSetText(page .. "LblPage", W(string.format("%d / %d", RDA.UI.page, totalPages)))

	local statusStr = RDA.UI.statusMsg
	if statusStr == "" then
		if RDA.UI.lastAlertStr ~= "" then
			statusStr = string.format("直近の発見: %s", RDA.UI.lastAlertStr)
		else
			statusStr = "新規ドロップ袋・鞄直湧き・ワールド宝箱を検知（買い物/取引/銀行は除外）"
		end
	end
	LabelSetText(page .. "LblStatus", W(statusStr))
end

-- BUG-612 Regression Self-Test (Dynamic EQPOS_BANK / Bank sub-bag / Signal Metal Chest / Non-corpse OPL wait / Corpse instant / World chest genuine)
function RDA.RunBug612SelfTest()
	local res = { passed = 0, failed = 0, checks = {} }
	local function chk(cond, name)
		if cond then
			res.passed = res.passed + 1
			res.checks[#res.checks + 1] = { name = name, ok = true }
		else
			res.failed = res.failed + 1
			res.checks[#res.checks + 1] = { name = name, ok = false }
		end
	end

	local origEnabled    = RDA.Enabled
	local origVig        = RDA.VignetteEnabled
	local origSlot       = RDA.SlotColorEnabled
	local origSeen       = RDA.SeenAlertedIds
	local origPend       = RDA.PendingEval
	local origIgn        = RDA.IgnoredSourceIds
	local origIgnPrev    = RDA._IgnoredSourcePrev
	local origIgnCnt     = RDA._IgnoredSourceCount
	local origWL         = RDA.WorldLootSeenIds
	local origWLPrev     = RDA._WorldLootSeenPrev
	local origWLCnt      = RDA._WorldLootSeenCount
	local origWinData    = WindowData
	local origInterface  = Interface
	local origPlayerBank = ContainerWindow and ContainerWindow.PlayerBank
	local origBankUntil  = ContainerWindow and ContainerWindow.BankOpenedWindowUntil
	local origOpenConts  = ContainerWindow and ContainerWindow.OpenContainers
	local origParentMap  = ContainerWindow and ContainerWindow.ParentContainerMap

	local okRun, errRun = pcall(function()
		RDA.Enabled              = true
		RDA.VignetteEnabled      = false
		RDA.SlotColorEnabled     = false
		RDA.SeenAlertedIds       = {}
		RDA.PendingEval          = {}
		RDA.IgnoredSourceIds     = {}
		RDA._IgnoredSourcePrev   = {}
		RDA._IgnoredSourceCount  = 0
		RDA.WorldLootSeenIds     = {}
		RDA._WorldLootSeenPrev   = {}
		RDA._WorldLootSeenCount  = 0
		Interface = { TimeSinceLogin = 200.0 }

		local BANK_ID    = 8806121
		local SUBBAG_ID  = 8806122
		local SIGBANK_ID = 8806123
		local CHEST_ID   = 8806124
		local CORPSE_ID  = 8806125
		local OID_FORT1  = 9906121
		local OID_SUB    = 9906122
		local OID_SIG    = 9906123
		local OID_INS_W  = 9906124
		local OID_CORPSE = 9906125
		local OID_GEN_W  = 9906126

		WindowData = {
			PlayerStatus = { PlayerId = 7706120 },
			PlayerEquipmentSlot = {
				[29] = { objectId = BANK_ID },
			},
			ObjectInfo = {
				[OID_FORT1]  = { name = W("Armor of Fortune") },
				[OID_SUB]    = { name = W("Armor of Fortune") },
				[OID_SIG]    = { name = W("Armor of Fortune") },
				[OID_INS_W]  = { name = W("Armor of Fortune") },
				[OID_CORPSE] = { name = W("Armor of Fortune") },
				[OID_GEN_W]  = { name = W("Armor of Fortune") },
				[SUBBAG_ID]  = { containerId = BANK_ID },
				[SIGBANK_ID] = { containerId = 0 },
				[CHEST_ID]   = { containerId = 0 },
			},
			ContainerWindow = {
				[BANK_ID]    = { gumpNum = 74, isCorpse = false },
				[SUBBAG_ID]  = { gumpNum = 60, isCorpse = false },
				[SIGBANK_ID] = { gumpNum = 74, isCorpse = false },
				[CHEST_ID]   = { gumpNum = 74, isCorpse = false },
				[CORPSE_ID]  = { gumpNum = 9,  isCorpse = true },
			},
			ItemProperties = {},
		}
		if ContainerWindow then
			ContainerWindow.OpenContainers     = {
				[BANK_ID]    = { gumpID = 74, isCorpse = false },
				[SUBBAG_ID]  = { gumpID = 60, isCorpse = false },
				[SIGBANK_ID] = { gumpID = 74, isCorpse = false },
				[CHEST_ID]   = { gumpID = 74, isCorpse = false },
				[CORPSE_ID]  = { gumpID = 9,  isCorpse = true },
			}
			ContainerWindow.ParentContainerMap = { [SUBBAG_ID] = BANK_ID }

			-- Case 1: PlayerBank == 0 but EQPOS_BANK has BANK_ID -> blocked & IgnoredSourceIds seeded
			ContainerWindow.PlayerBank = 0
			RDA.OnWorldLootContainerItems(BANK_ID, { { objectId = OID_FORT1 } }, 1)
			chk(ContainerWindow.PlayerBank == BANK_ID and not RDA.SeenAlertedIds[OID_FORT1] and HasIgnoredSource(OID_FORT1), "CASE1_BUG612_EQPOS_BANK_DYNAMIC_BLOCK")

			-- Case 2: Nested sub-bag inside PlayerBank -> blocked by IsInPlayerBankHierarchy
			RDA.OnWorldLootContainerItems(SUBBAG_ID, { { objectId = OID_SUB } }, 1)
			chk(not RDA.SeenAlertedIds[OID_SUB] and HasIgnoredSource(OID_SUB), "CASE2_BUG612_BANK_SUBBAG_BLOCK")

			-- Case 3: EQPOS_BANK == 0 + NotifyBankOpenedSignal + gumpID==74 Metal Chest -> recognized as bank & blocked
			WindowData.PlayerEquipmentSlot[29] = { objectId = 0 }
			ContainerWindow.PlayerBank = 0
			ContainerWindow.NotifyBankOpenedSignal(2.5)
			RDA.OnWorldLootContainerItems(SIGBANK_ID, { { objectId = OID_SIG } }, 1)
			chk(ContainerWindow.PlayerBank == SIGBANK_ID and not RDA.SeenAlertedIds[OID_SIG] and HasIgnoredSource(OID_SIG), "CASE3_BUG612_BANK_SIGNAL_METAL_CHEST_BLOCK")

			-- Reset bank state for world-chest / corpse tests
			ContainerWindow.PlayerBank = BANK_ID
			ContainerWindow.BankOpenedWindowUntil = 0
			WindowData.PlayerEquipmentSlot[29] = { objectId = BANK_ID }
		end

		-- Case 4: Non-corpse world container with OPL-pending insured Armor of Fortune -> waits in PendingEval, then blocked on Insured OPL
		local c4Pre = RDA.EvaluateContainerItem(CHEST_ID, OID_INS_W, "world")
		local c4Waited = (c4Pre == false) and (RDA.PendingEval[OID_INS_W] ~= nil) and (not RDA.SeenAlertedIds[OID_INS_W])
		RDA.OnItemOplReady(CHEST_ID, OID_INS_W, {
			PropertiesTids = { 1061682 },
			PropertiesList = { W("Armor of Fortune"), W("Insured") },
		}, true)
		chk(c4Waited and RDA.PendingEval[OID_INS_W] == nil and not RDA.ActiveSlotHighlights[OID_INS_W], "CASE4_BUG612_WORLD_INSURED_OPL_WAIT_AND_BLOCK")

		-- Case 5: Corpse with uninsured Armor of Fortune -> fires immediately with zero OPL delay
		local c5Fired = RDA.EvaluateContainerItem(CORPSE_ID, OID_CORPSE, "world")
		chk(c5Fired == true and RDA.SeenAlertedIds[OID_CORPSE] == true, "CASE5_BUG612_CORPSE_ZERO_DELAY_FIRE")

		-- Case 6: Genuine non-corpse world chest with uninsured Armor of Fortune -> waits, then fires once OPL confirms uninsured
		local c6Pre = RDA.EvaluateContainerItem(CHEST_ID, OID_GEN_W, "world")
		local c6Waited = (c6Pre == false) and (RDA.PendingEval[OID_GEN_W] ~= nil)
		RDA.OnItemOplReady(CHEST_ID, OID_GEN_W, {
			PropertiesTids = { 1042971 },
			PropertiesList = { W("Armor of Fortune"), W("Luck 200") },
		}, true)
		chk(c6Waited and RDA.SeenAlertedIds[OID_GEN_W] == true, "CASE6_BUG612_WORLD_CHEST_UNINSURED_FIRES_AFTER_OPL")
	end)

	RDA.Enabled              = origEnabled
	RDA.VignetteEnabled      = origVig
	RDA.SlotColorEnabled     = origSlot
	RDA.SeenAlertedIds       = origSeen
	RDA.PendingEval          = origPend
	RDA.IgnoredSourceIds     = origIgn
	RDA._IgnoredSourcePrev   = origIgnPrev
	RDA._IgnoredSourceCount  = origIgnCnt
	RDA.WorldLootSeenIds     = origWL
	RDA._WorldLootSeenPrev   = origWLPrev
	RDA._WorldLootSeenCount  = origWLCnt
	WindowData               = origWinData
	Interface                = origInterface
	if ContainerWindow then
		ContainerWindow.PlayerBank            = origPlayerBank
		ContainerWindow.BankOpenedWindowUntil = origBankUntil
		ContainerWindow.OpenContainers        = origOpenConts
		ContainerWindow.ParentContainerMap    = origParentMap
	end

	if not okRun then
		res.failed = res.failed + 1
		res.checks[#res.checks + 1] = { name = "RUNTIME_ERROR: " .. tostring(errRun), ok = false }
	end
	return res
end

----------------------------------------------------------------
-- 7. Lifecycle Entry Points
----------------------------------------------------------------
function RDA.Initialize()
	if RDA.Initialized then return end
	RDA.Initialized = true
	RDA.LoadSettings()
	if Artemis and Artemis.Scheduler and Artemis.Scheduler.Register then
		RDA._SweepSecAccum = 0
		Artemis.Scheduler.Register(RDA.SWEEP_TICK, "1s", RDA.OnPeriodicSweepTick)
	end
end

function RDA.Shutdown()
	RDA.StopVignetteImmediate()
	if Artemis and Artemis.Scheduler then
		Artemis.Scheduler.Unregister(RDA.TTL_TICK)
		Artemis.Scheduler.Unregister(RDA.SWEEP_TICK)
	end
	RDA.TtlTickActive = false
	RDA.ActiveSlotHighlights = {}
	RDA.PendingEval = {}
	RDA.SelfMovedIds = {}
	RDA.Initialized = false
end
