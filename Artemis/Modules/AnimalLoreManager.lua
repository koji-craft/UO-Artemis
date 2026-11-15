----------------------------------------------------------------
-- Artemis Animal Lore Dashboard, HP-Bar Training Sync & Pet Training Planner
-- File: Modules/AnimalLoreManager.lua
--
-- 100% Lua via Artemis.UI (Zero extra XML files, Source/* untouched!).
-- Features:
--   1. Dedicated Settings (Lore Mode, Training Mode, HP-Bar Gauge, UO-CAH Data)
--   2. Gump 475 1-Screen Pageless Dashboard:
--        - Exact BodyId, HueId (#XXXX + Special Color Badge), RGB Swatch (Rule 5 safe),
--          and 3D Portrait via DataStore.GetObjectInfo (TTL auto-GC, zero leaks)
--        - 1-Click Pin Baseline Comparison (+ / - diffs across stats, resists, skills)
--        - Simultaneous UO-CAH Reference Strip (Coat/Color Name, Odds, Intensity %, Date)
--        - 0ms zero-packet switch to/from authentic standard Gump 475
--   3. Pet HP Bar Integrated Training Gauge Sync (0.0%..100.0%, XP gain rank flash,
--      XP cap/stall amber-orange warning, 100% MAX gold highlight)
--   4. Pet Training Planner (Approach 1 Full Custom UI + 1-Click Standard Fallback
--      + Live Player Taming/Lore Skill Safety Checker + Server Confirm Dialog Safety)
----------------------------------------------------------------

Artemis = Artemis or {}
Artemis.AnimalLore = Artemis.AnimalLore or {}

local AL = Artemis.AnimalLore
AnimalLoreManager = AL

----------------------------------------------------------------
-- 1. Constants & Runtime State
----------------------------------------------------------------
AL.LoreWindowName          = "ArtemisAnimalLoreWindow"
AL.TrainWindowName         = "ArtemisPetTrainingWindow"
AL.SpeciesPickerWindowName = "ArtemisPetSpeciesPickerWindow"

AL.LORE_W   = 880
AL.LORE_H   = 552
AL.TRAIN_W  = 860
AL.TRAIN_H  = 548
AL.PICKER_W = 748
AL.PICKER_H = 402
AL.PICKER_SLOTS     = 28
AL.PICKER_MAX_PILLS = 7

AL.PickerCategory        = "all"
AL.PickerPage            = 1
AL._PickerVisibleKeys    = {}
AL._PickerPageValues     = {}
AL._PickerTooltipCache   = {}

AL.GUMP_ANIMAL_LORE = 475
AL.PORTRAIT_TEX     = "target_portrait"

AL.SCALE_CHOICES = { 0.70, 0.80, 0.90, 1.00 }
AL.DEFAULT_SCALE = 1.00

AL.SKILL_SLOTS      = 10
AL.ABILITY_SLOTS    = 6
AL.TRAIN_CAT_SLOTS  = 8
AL.TRAIN_ITEM_SLOTS = 9

-- Cached Settings
AL._LoreModeCached    = nil -- "artemis" | "standard"
AL._TrainModeCached   = nil -- "artemis" | "standard"
AL._ShowBarCached     = nil -- boolean
AL._ShowCAHCached     = nil -- boolean
AL._LoreScaleCached   = nil -- 0.70..1.00

-- Active Session View Overrides (for 1-click [標準ガンプへ切替] button)
AL.LoreSessionStandard  = false
AL.TrainSessionStandard = false

-- Recent Target Mobile Tracker (ring list of { id, t })
AL._RecentTargets          = {}
AL._LastObservedTgt        = 0
AL._LastObservedCtx        = 0
AL._LastObservedAct        = 0
AL._LastObservedReq        = 0
AL._ObjInfoRetryTicks      = 0
AL._PortraitRetryTicks     = 0
AL._PortraitActiveId       = 0
AL._HookedLeftClkTarget    = false
AL._IconScratch            = {}
AL._PendingSkillTargetId     = 0
AL._PendingSkillTargetExpire = 0

-- Persistent Per-Pet Species Overrides (for renamed tamed/bonded pets ONLY)
AL.SpeciesOverridesLoaded  = false
AL.SpeciesOverridesById    = {} -- [mobileId] = speciesKey
AL.SpeciesOverridesByName  = {} -- [normName] = speciesKey
AL._SpeciesOverridesOrder  = {} -- ring list of { tag = "id:123"|"nm:xxx", val = speciesKey }

-- Parsed Models & Pin Snapshot
AL.CurrentLore         = nil
AL.PinnedLore          = nil
AL._LastLoreSig        = ""

-- Per-Pet Training Progress State (synced to MobileHealthBar)
AL.PetTrainingState    = {} -- [mobileId] = { name, pct, isMax, isStalled, lastGainTime, lastGainRank, lastUpdate }
AL.PetTrainingByName   = {} -- [normName] = state table reference
AL.LastTrainingPetId   = 0
AL.ProgressSubGumps    = {} -- [gumpID] = rawWin
AL._LastChatLogCount   = nil

-- Pet Training Planner State
AL.TrainGumpId         = nil
AL.TrainRawWin         = nil
AL._LastTrainSig       = ""
AL.TrainModel          = {
	petName         = "",
	pointsRemaining = nil,
	slotsCur        = nil,
	slotsTarget     = nil,
	resProjectedSum = nil,
	categories      = {},
	activeCatIdx    = 1,
	options         = {},
	optPage         = 1,
	resetBtnWin     = nil,
	applyBtnWin     = nil,
	cancelBtnWin    = nil,
	prevPageBtnWin  = nil,
	nextPageBtnWin  = nil,
}

-- Cached Player Skill ServerIds
AL._SkillIdsResolved = false
AL._TamingServerId   = 35
AL._LoreServerId     = 2

----------------------------------------------------------------
-- 2. Persistent Settings API (Used by SettingsMenu & UI)
----------------------------------------------------------------
local function NormalizeScale(raw)
	local v = tonumber(raw)
	if not v or v <= 0 then
		return AL.DEFAULT_SCALE
	end
	if v > 2.0 then
		v = v / 100.0
	end
	local best = AL.DEFAULT_SCALE
	local bestDiff = 999
	for _, sc in ipairs(AL.SCALE_CHOICES) do
		local d = math.abs(v - sc)
		if d < bestDiff then
			bestDiff = d
			best = sc
		end
	end
	return best
end

function AL.GetLoreDisplayMode()
	if AL._LoreModeCached == "artemis" or AL._LoreModeCached == "standard" then
		return AL._LoreModeCached
	end
	local val = nil
	if Artemis.DataStore and Artemis.DataStore.LoadString then
		val = Artemis.DataStore.LoadString("PetLore_DisplayMode", nil)
	end
	if (not val or val == "") and Interface and Interface.LoadString then
		local rw = Interface.LoadString("Artemis_PetLoreDisplayMode", "")
		val = (type(rw) == "wstring" and WStringToString(rw)) or tostring(rw or "")
	end
	if val ~= "standard" then
		val = "artemis"
	end
	AL._LoreModeCached = val
	return val
end

function AL.SetLoreDisplayMode(mode)
	local clean = (mode == "standard") and "standard" or "artemis"
	AL._LoreModeCached = clean
	AL.LoreSessionStandard = (clean == "standard")
	if Interface and Interface.SaveString then
		pcall(Interface.SaveString, "Artemis_PetLoreDisplayMode", clean)
	end
	if Artemis.DataStore and Artemis.DataStore.SaveString then
		pcall(Artemis.DataStore.SaveString, "PetLore_DisplayMode", clean)
	end
	AL.SyncLoreWindowVisibility(false)
end

function AL.GetTrainingDisplayMode()
	if AL._TrainModeCached == "artemis" or AL._TrainModeCached == "standard" then
		return AL._TrainModeCached
	end
	local val = nil
	if Artemis.DataStore and Artemis.DataStore.LoadString then
		val = Artemis.DataStore.LoadString("PetTrain_DisplayMode", nil)
	end
	if (not val or val == "") and Interface and Interface.LoadString then
		local rw = Interface.LoadString("Artemis_PetTrainDisplayMode", "")
		val = (type(rw) == "wstring" and WStringToString(rw)) or tostring(rw or "")
	end
	if val ~= "standard" then
		val = "artemis"
	end
	AL._TrainModeCached = val
	return val
end

function AL.SetTrainingDisplayMode(mode)
	local clean = (mode == "standard") and "standard" or "artemis"
	AL._TrainModeCached = clean
	AL.TrainSessionStandard = (clean == "standard")
	if Interface and Interface.SaveString then
		pcall(Interface.SaveString, "Artemis_PetTrainDisplayMode", clean)
	end
	if Artemis.DataStore and Artemis.DataStore.SaveString then
		pcall(Artemis.DataStore.SaveString, "PetTrain_DisplayMode", clean)
	end
	AL.SyncTrainWindowVisibility(false)
end

function AL.GetShowPetBarGauge()
	if type(AL._ShowBarCached) == "boolean" then
		return AL._ShowBarCached
	end
	local val = nil
	if Artemis.DataStore and Artemis.DataStore.LoadBoolean then
		val = Artemis.DataStore.LoadBoolean("PetLore_ShowBarGauge", nil)
	end
	if val == nil and Interface and Interface.LoadBoolean then
		val = Interface.LoadBoolean("Artemis_PetLoreShowBarGauge", nil)
	end
	if val == nil then
		val = true
	end
	AL._ShowBarCached = (val == true)
	return AL._ShowBarCached
end

function AL.SetShowPetBarGauge(flag)
	local b = (flag == true)
	AL._ShowBarCached = b
	if Interface and Interface.SaveBoolean then
		pcall(Interface.SaveBoolean, "Artemis_PetLoreShowBarGauge", b)
	end
	if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
		pcall(Artemis.DataStore.SaveBoolean, "PetLore_ShowBarGauge", b)
	end
	-- Update any parked real-time progress sub-gumps
	for gId, rWin in pairs(AL.ProgressSubGumps) do
		if rWin and DoesWindowNameExist(rWin) then
			if GumpsParsing and GumpsParsing.ToShow then
				GumpsParsing.ToShow[gId] = b and 0 or 1
			end
			WindowSetShowing(rWin, not b)
		else
			AL.ProgressSubGumps[gId] = nil
		end
	end
	AL.NotifyAllPetBarsRefresh()
end

function AL.GetShowCAHData()
	if type(AL._ShowCAHCached) == "boolean" then
		return AL._ShowCAHCached
	end
	local val = nil
	if Artemis.DataStore and Artemis.DataStore.LoadBoolean then
		val = Artemis.DataStore.LoadBoolean("PetLore_ShowCAHData", nil)
	end
	if val == nil and Interface and Interface.LoadBoolean then
		val = Interface.LoadBoolean("Artemis_PetLoreShowCAHData", nil)
	end
	if val == nil then
		val = true
	end
	AL._ShowCAHCached = (val == true)
	return AL._ShowCAHCached
end

function AL.SetShowCAHData(flag)
	local b = (flag == true)
	AL._ShowCAHCached = b
	if Interface and Interface.SaveBoolean then
		pcall(Interface.SaveBoolean, "Artemis_PetLoreShowCAHData", b)
	end
	if Artemis.DataStore and Artemis.DataStore.SaveBoolean then
		pcall(Artemis.DataStore.SaveBoolean, "PetLore_ShowCAHData", b)
	end
	if DoesWindowNameExist(AL.LoreWindowName) and WindowGetShowing(AL.LoreWindowName) then
		AL.RefreshLoreUI()
	end
end

function AL.GetWindowScale()
	if type(AL._LoreScaleCached) == "number" and AL._LoreScaleCached > 0 then
		return AL._LoreScaleCached
	end
	local loaded = nil
	if Artemis.DataStore and Artemis.DataStore.LoadNumber then
		loaded = Artemis.DataStore.LoadNumber("PetLore_WindowScale", nil)
	end
	if loaded == nil and Interface and Interface.LoadNumber then
		loaded = Interface.LoadNumber("Artemis_PetLoreScalePct", nil)
	end
	AL._LoreScaleCached = NormalizeScale(loaded)
	return AL._LoreScaleCached
end

function AL.GetEffectiveWindowScale(winW, winH, userScale)
	local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
	local desired = (tonumber(userScale) or AL.GetWindowScale()) * uiScale
	if (not Artemis or Artemis.ClampToScreen ~= false) and SystemData and SystemData.screenResolution then
		local sw = tonumber(SystemData.screenResolution.x) or 0
		local sh = tonumber(SystemData.screenResolution.y) or 0
		if sw > 240 and sh > 200 then
			local fitW = (sw - 12) / (winW or AL.LORE_W)
			local fitH = (sh - 12) / (winH or AL.LORE_H)
			desired = math.max(0.50, math.min(desired, fitW, fitH))
		end
	end
	return desired
end

function AL.ApplyWindowScaleTo(winName, winW, winH, reposition)
	if not winName or not DoesWindowNameExist(winName) then
		return
	end
	local UI = Artemis.UI
	local effScale = AL.GetEffectiveWindowScale(winW, winH, AL.GetWindowScale())
	if UI and UI.SetWindowScale then
		UI.SetWindowScale(winName, effScale, true)
	else
		WindowSetScale(winName, effScale)
	end
	if DoesWindowNameExist(winName .. "Portrait3D") then
		WindowSetScale(winName .. "Portrait3D", effScale)
	end
	if DoesWindowNameExist(winName .. "PortraitSprite") then
		WindowSetScale(winName .. "PortraitSprite", effScale)
	end
	if reposition and UI and UI.Anchor then
		local uiScale = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
		local sw = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or math.floor(1920 * uiScale)
		local sh = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or math.floor(1080 * uiScale)
		local savedX = Interface and Interface.LoadNumber and Interface.LoadNumber("ArtemisPosV3_" .. winName .. "_X", nil) or nil
		local savedY = Interface and Interface.LoadNumber and Interface.LoadNumber("ArtemisPosV3_" .. winName .. "_Y", nil) or nil
		local curSX, curSY = nil, nil
		if WindowGetShowing(winName) and WindowGetScreenPosition then
			curSX, curSY = WindowGetScreenPosition(winName)
		end
		local pixelW = winW * effScale
		local pixelH = winH * effScale
		local targetSX, targetSY
		if curSX ~= nil and curSY ~= nil then
			targetSX = tonumber(curSX) or 0
			targetSY = tonumber(curSY) or 0
		elseif savedX ~= nil and savedY ~= nil and savedX >= 0 and savedY >= 0 and savedX < 3000 and savedY < 2000 then
			targetSX = savedX * uiScale
			targetSY = savedY * uiScale
		else
			targetSX = math.floor((sw - pixelW) * 0.5 + 0.5)
			targetSY = math.floor((sh - pixelH) * 0.5 + 0.5)
		end
		if not (Artemis and Artemis.UILock) then
			targetSX = math.max(0, math.min(targetSX, math.max(0, sw - pixelW)))
			targetSY = math.max(0, math.min(targetSY, math.max(0, sh - pixelH)))
		end
		UI.Anchor(winName, "topleft", "Root", "topleft", math.floor((targetSX / uiScale) + 0.5), math.floor((targetSY / uiScale) + 0.5))
	end
end

function AL.SetWindowScale(val)
	local clean = NormalizeScale(val)
	AL._LoreScaleCached = clean
	if Interface and Interface.SaveNumber then
		pcall(Interface.SaveNumber, "Artemis_PetLoreScalePct", math.floor(clean * 100 + 0.5))
	end
	if Artemis.DataStore and Artemis.DataStore.SaveNumber then
		pcall(Artemis.DataStore.SaveNumber, "PetLore_WindowScale", clean)
	end
	if Tooltips and Tooltips.ClearTooltip then
		Tooltips.ClearTooltip()
	end
	if DoesWindowNameExist(AL.LoreWindowName) then
		AL.ApplyWindowScaleTo(AL.LoreWindowName, AL.LORE_W, AL.LORE_H, true)
		if WindowGetShowing(AL.LoreWindowName) then
			AL.RefreshLoreUI()
		end
	end
	if DoesWindowNameExist(AL.TrainWindowName) then
		AL.ApplyWindowScaleTo(AL.TrainWindowName, AL.TRAIN_W, AL.TRAIN_H, true)
		if WindowGetShowing(AL.TrainWindowName) then
			AL.RefreshTrainUI()
		end
	end
	if DoesWindowNameExist(AL.SpeciesPickerWindowName) then
		AL.ApplyWindowScaleTo(AL.SpeciesPickerWindowName, AL.PICKER_W, AL.PICKER_H, false)
		if WindowGetShowing(AL.SpeciesPickerWindowName) and Artemis.UI and Artemis.UI.Anchor and DoesWindowNameExist(AL.LoreWindowName) then
			Artemis.UI.Anchor(AL.SpeciesPickerWindowName, "center", AL.LoreWindowName, "center", 0, 12)
		end
	end
end

----------------------------------------------------------------
-- 2b. Per-Pet Species Override Storage (Tamed / Renamed Pets Only)
----------------------------------------------------------------
function AL.LoadSpeciesOverrides()
	if AL.SpeciesOverridesLoaded then
		return
	end
	AL.SpeciesOverridesLoaded = true
	AL.SpeciesOverridesById   = {}
	AL.SpeciesOverridesByName = {}
	AL._SpeciesOverridesOrder = {}

	local raw = nil
	if Artemis.DataStore and Artemis.DataStore.LoadString then
		raw = Artemis.DataStore.LoadString("PetLore_SpeciesMap", nil)
	end
	if (not raw or raw == "") and Interface and Interface.LoadString then
		local rw = Interface.LoadString("Artemis_PetLoreSpeciesMap", "")
		raw = (type(rw) == "wstring" and ((Artemis.S and Artemis.S(rw)) or WStringToString(rw))) or tostring(rw or "")
	end
	if type(raw) ~= "string" or raw == "" then
		return
	end

	local CAH = Artemis.PetLoreCAH
	if CAH and CAH.EnsureCatalogMerged then
		CAH.EnsureCatalogMerged()
	end
	for chunk in string.gmatch(raw, "([^;]+)") do
		local kind, kStr, spKey = string.match(chunk, "^(i[dn]):([^=]+)=([^;]+)$")
		if kind and kStr and spKey and (not CAH or not CAH.WildRanges or CAH.WildRanges[spKey] ~= nil) then
			if kind == "id" then
				local mid = tonumber(kStr) or 0
				if mid > 0 then
					AL.SpeciesOverridesById[mid] = spKey
					table.insert(AL._SpeciesOverridesOrder, { tag = "id:" .. tostring(mid), val = spKey })
				end
			elseif kind == "in" then
				if kStr ~= "" then
					AL.SpeciesOverridesByName[kStr] = spKey
					table.insert(AL._SpeciesOverridesOrder, { tag = "in:" .. kStr, val = spKey })
				end
			end
		end
	end
end

function AL.SaveSpeciesOverrides()
	local parts = {}
	local maxEntries = 64
	local startIdx = math.max(1, #AL._SpeciesOverridesOrder - maxEntries + 1)
	for i = startIdx, #AL._SpeciesOverridesOrder do
		local rec = AL._SpeciesOverridesOrder[i]
		if rec and rec.tag and rec.val and rec.val ~= "" then
			table.insert(parts, rec.tag .. "=" .. rec.val)
		end
	end
	local serialized = table.concat(parts, ";")
	if Artemis.DataStore and Artemis.DataStore.SaveString then
		pcall(Artemis.DataStore.SaveString, "PetLore_SpeciesMap", serialized)
	end
	if Interface and Interface.SaveString then
		pcall(Interface.SaveString, "Artemis_PetLoreSpeciesMap", serialized)
	end
end

local function SanitizeOverrideNameKey(petName)
	if type(petName) ~= "string" or petName == "" then
		return ""
	end
	local s = string.lower(petName)
	s = string.gsub(s, "%b()", " ")
	s = string.gsub(s, "%b[]", " ")
	s = string.gsub(s, "[;=|]", " ")
	s = string.gsub(s, "%s+", " ")
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	return s
end

local function UpsertSpeciesOverrideOrder(tag, spKey)
	for i = #AL._SpeciesOverridesOrder, 1, -1 do
		if AL._SpeciesOverridesOrder[i].tag == tag then
			table.remove(AL._SpeciesOverridesOrder, i)
		end
	end
	if spKey and spKey ~= "" then
		table.insert(AL._SpeciesOverridesOrder, { tag = tag, val = spKey })
	end
end

function AL.GetPetSpeciesOverride(mobileId, petName)
	AL.LoadSpeciesOverrides()
	local mid = tonumber(mobileId) or 0
	if mid > 0 and AL.SpeciesOverridesById[mid] then
		return AL.SpeciesOverridesById[mid]
	end
	local nKey = SanitizeOverrideNameKey(petName)
	if nKey ~= "" and AL.SpeciesOverridesByName[nKey] then
		return AL.SpeciesOverridesByName[nKey]
	end
	return nil
end

function AL.SetPetSpeciesOverride(mobileId, petName, speciesKey)
	AL.LoadSpeciesOverrides()
	local mid = tonumber(mobileId) or 0
	local nKey = SanitizeOverrideNameKey(petName)
	local cleanSp = (type(speciesKey) == "string" and speciesKey ~= "") and speciesKey or nil

	if mid > 0 then
		AL.SpeciesOverridesById[mid] = cleanSp
		UpsertSpeciesOverrideOrder("id:" .. tostring(mid), cleanSp)
	end
	if nKey ~= "" and nKey ~= "名称不明" then
		AL.SpeciesOverridesByName[nKey] = cleanSp
		UpsertSpeciesOverrideOrder("in:" .. nKey, cleanSp)
	end
	AL.SaveSpeciesOverrides()
end

----------------------------------------------------------------
-- 3. Raw Gump Helpers & Target Mobile / ObjectInfo Resolution
----------------------------------------------------------------
local function GetRawGumpEntry(gumpID)
	if not gumpID or not GumpData or not GumpData.Gumps then
		return nil, nil
	end
	local data = GumpData.Gumps[gumpID]
	if type(data) ~= "table" then
		return nil, nil
	end
	local rawWin = data.windowName
	if rawWin and rawWin ~= "" and DoesWindowNameExist(rawWin) then
		return data, rawWin
	end
	return data, nil
end

local function HideRawGump(gumpID, rawWin)
	if GumpsParsing and GumpsParsing.ToShow and gumpID then
		GumpsParsing.ToShow[gumpID] = 0
	end
	if rawWin and rawWin ~= "" and DoesWindowNameExist(rawWin) then
		WindowSetShowing(rawWin, false)
	end
end

local function ShowRawGumpInFront(gumpID, rawWin)
	if not rawWin or rawWin == "" or not DoesWindowNameExist(rawWin) then
		return false
	end
	if GumpsParsing and GumpsParsing.ToShow and gumpID then
		GumpsParsing.ToShow[gumpID] = 1
	end
	pcall(WindowSetAlpha, rawWin, 1.0)
	if WindowSetFontAlpha then
		pcall(WindowSetFontAlpha, rawWin, 1.0)
	end
	if WindowGetScreenPosition then
		local sx, sy = WindowGetScreenPosition(rawWin)
		local sw = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.x)) or 1920
		local sh = (SystemData and SystemData.screenResolution and tonumber(SystemData.screenResolution.y)) or 1080
		if not sx or not sy or sx < -50 or sy < -50 or sx > (sw - 40) or sy > (sh - 40) then
			WindowClearAnchors(rawWin)
			WindowAddAnchor(rawWin, "center", "Root", "center", 0, 0)
		end
	end
	WindowSetShowing(rawWin, true)
	return true
end

local function PressRawButtonByWin(rawWin, btnWin)
	if not rawWin or not btnWin or not DoesWindowNameExist(rawWin) or not DoesWindowNameExist(btnWin) then
		return false
	end
	local cId = WindowGetId(btnWin)
	if not cId or cId == 0 then
		cId = WindowGetId(rawWin)
	end
	if cId and cId ~= 0 and GenericGumpOnClicked then
		GenericGumpOnClicked(cId, btnWin)
		return true
	end
	return false
end

local function CleanGumpWString(wstr)
	if not wstr or type(wstr) ~= "wstring" then
		return ""
	end
	if GenericGump and GenericGump.DecodeUtf8WString then
		local decoded = GenericGump.DecodeUtf8WString(wstr)
		if decoded then
			wstr = decoded
		end
	end
	local s = (Artemis.S and Artemis.S(wstr)) or WStringToString(wstr) or ""
	if s == "" then
		return ""
	end
	s = string.gsub(s, "<[Bb][Rr]%s*/?>", " ")
	s = string.gsub(s, "<[^>]+>", "")
	s = string.gsub(s, "%s+", " ")
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	return s
end

local function StripMobileDisplayName(str)
	if type(str) ~= "string" or str == "" then
		return ""
	end
	local s = string.lower(str)
	s = string.gsub(s, "%b()", " ")
	s = string.gsub(s, "%b[]", " ")
	s = string.gsub(s, "^%s*a%s+", "")
	s = string.gsub(s, "^%s*an%s+", "")
	s = string.gsub(s, "^%s*the%s+", "")
	s = string.gsub(s, "%s+", " ")
	s = string.gsub(s, "^%s+", "")
	s = string.gsub(s, "%s+$", "")
	return s
end

function AL.RecordCandidateMobile(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then
		return
	end
	local playerId = (Artemis.DataStore and Artemis.DataStore.GetPlayerId and Artemis.DataStore.GetPlayerId())
		or (WindowData and WindowData.PlayerStatus and tonumber(WindowData.PlayerStatus.PlayerId)) or 0
	if mobileId == playerId then
		return
	end
	if IsMobile and not IsMobile(mobileId) then
		return
	end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	for i = #AL._RecentTargets, 1, -1 do
		if AL._RecentTargets[i].id == mobileId then
			table.remove(AL._RecentTargets, i)
		end
	end
	table.insert(AL._RecentTargets, 1, { id = mobileId, t = now })
	while #AL._RecentTargets > 8 do
		table.remove(AL._RecentTargets)
	end
end

function AL.CaptureLiveCandidates()
	local ctxId = (WindowData and WindowData.ContextMenu and tonumber(WindowData.ContextMenu.objectId)) or 0
	if ctxId > 0 and ctxId ~= AL._LastObservedCtx then
		AL._LastObservedCtx = ctxId
		AL.RecordCandidateMobile(ctxId)
	end
	local reqId = (SystemData and SystemData.RequestInfo and tonumber(SystemData.RequestInfo.ObjectId)) or 0
	if reqId > 0 and reqId ~= AL._LastObservedReq then
		AL._LastObservedReq = reqId
		AL.RecordCandidateMobile(reqId)
	end
	local curTgt = (WindowData and WindowData.CurrentTarget and tonumber(WindowData.CurrentTarget.TargetId))
		or (TargetWindow and tonumber(TargetWindow.TargetId)) or 0
	if curTgt > 0 and curTgt ~= AL._LastObservedTgt then
		AL._LastObservedTgt = curTgt
		AL.RecordCandidateMobile(curTgt)
	end
	local actId = (SystemData and SystemData.ActiveMobile and tonumber(SystemData.ActiveMobile.Id)) or 0
	if actId > 0 and actId ~= AL._LastObservedAct then
		AL._LastObservedAct = actId
		AL.RecordCandidateMobile(actId)
	end
end

local function GetMobileNameStringSafe(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then
		return ""
	end
	local wName = nil
	if WindowData and WindowData.MobileName and WindowData.MobileName[mobileId] and WindowData.MobileName[mobileId].MobName then
		wName = WindowData.MobileName[mobileId].MobName
	elseif Artemis.DataStore and Artemis.DataStore.GetMobileName then
		local entry = Artemis.DataStore.GetMobileName(mobileId, false)
		if entry and entry.MobName then
			wName = entry.MobName
		end
	end
	if (not wName or wName == L"") and WindowData and WindowData.MobileStatus and WindowData.MobileStatus[mobileId] and WindowData.MobileStatus[mobileId].MobName then
		wName = WindowData.MobileStatus[mobileId].MobName
	end
	if wName and wName ~= L"" then
		return CleanGumpWString(wName)
	end
	if ItemProperties and ItemProperties.GetObjectProperties then
		local prop = ItemProperties.GetObjectProperties(mobileId, 1, "AnimalLore.ResolveName")
		if prop and prop ~= "" then
			return (type(prop) == "wstring") and CleanGumpWString(prop) or tostring(prop)
		end
	end
	return ""
end

function AL.ResolveLoreTargetMobileId(lorePetName)
	AL.CaptureLiveCandidates()
	local wantNorm = StripMobileDisplayName(lorePetName)
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0

	-- 1. Match against recent targets / context-menu / HandleSingleLeftClkTarget mobileIds
	for i = 1, #AL._RecentTargets do
		local rec = AL._RecentTargets[i]
		if rec and rec.id > 0 then
			local mName = GetMobileNameStringSafe(rec.id)
			local mNorm = StripMobileDisplayName(mName)
			if wantNorm ~= "" and mNorm ~= "" then
				if mNorm == wantNorm or string.find(mNorm, wantNorm, 1, true) or string.find(wantNorm, mNorm, 1, true) then
					return rec.id
				end
			elseif wantNorm == "" and i == 1 and (now - (rec.t or 0)) <= 6.0 then
				return rec.id
			elseif i == 1 and (now - (rec.t or 0)) <= 2.5 and mNorm == "" then
				return rec.id
			end
		end
	end

	-- 2. Match against own pets in PetWindow
	if wantNorm ~= "" and PetWindow and type(PetWindow.SortedPet) == "table" then
		for i = 1, #PetWindow.SortedPet do
			local pid = tonumber(PetWindow.SortedPet[i]) or 0
			if pid > 0 then
				local pNorm = StripMobileDisplayName(GetMobileNameStringSafe(pid))
				if pNorm ~= "" and (pNorm == wantNorm or string.find(pNorm, wantNorm, 1, true) or string.find(wantNorm, pNorm, 1, true)) then
					return pid
				end
			end
		end
	end

	-- 3. Match against visible MobileHealthBars or MobilesOnScreen
	if wantNorm ~= "" and MobileHealthBar and type(MobileHealthBar.hasWindow) == "table" then
		for mid, active in pairs(MobileHealthBar.hasWindow) do
			if active then
				local mNorm = StripMobileDisplayName(GetMobileNameStringSafe(mid))
				if mNorm ~= "" and (mNorm == wantNorm or string.find(mNorm, wantNorm, 1, true) or string.find(wantNorm, mNorm, 1, true)) then
					return tonumber(mid) or 0
				end
			end
		end
	end

	if wantNorm ~= "" and MobilesOnScreen and type(MobilesOnScreen.MobilesSort) == "table" then
		for i = 1, #MobilesOnScreen.MobilesSort do
			local mid = tonumber(MobilesOnScreen.MobilesSort[i]) or 0
			if mid > 0 then
				local mNorm = StripMobileDisplayName(GetMobileNameStringSafe(mid))
				if mNorm ~= "" and (mNorm == wantNorm or string.find(mNorm, wantNorm, 1, true) or string.find(wantNorm, mNorm, 1, true)) then
					return mid
				end
			end
		end
	end

	if wantNorm ~= "" and WindowData and type(WindowData.MobileName) == "table" then
		for mid, nTbl in pairs(WindowData.MobileName) do
			local numId = tonumber(mid)
			if numId and numId > 0 and type(nTbl) == "table" and nTbl.MobName then
				local mNorm = StripMobileDisplayName(CleanGumpWString(nTbl.MobName))
				if mNorm ~= "" and (mNorm == wantNorm or string.find(mNorm, wantNorm, 1, true)) then
					return numId
				end
			end
		end
	end

	-- 4. Fallback to freshest target if within 6 seconds
	if AL._RecentTargets[1] and (now - (AL._RecentTargets[1].t or 0)) <= 6.0 then
		return AL._RecentTargets[1].id
	end
	return 0
end

-- Queries DataStore.GetObjectInfo (TTL auto-GC managed) and resolves UO-CAH species (auto on wild, override+auto on tamed)
function AL.PopulateAppearanceFromMobile(model)
	if type(model) ~= "table" then
		return false
	end
	local mobileId = tonumber(model.mobileId) or 0
	model.bodyId       = tonumber(model.bodyId) or 0
	model.hueId        = tonumber(model.hueId) or 0
	model.isSpecialHue = (model.hueId > 0)
	model.swatchRGB    = model.swatchRGB or { r = 30, g = 46, b = 68 }

	local gotLiveInfo = false
	if mobileId > 0 and Artemis.DataStore and Artemis.DataStore.GetObjectInfo then
		local objInfo = Artemis.DataStore.GetObjectInfo(mobileId, false)
		if objInfo then
			local bId = tonumber(objInfo.objectType) or 0
			local hId = tonumber(objInfo.hueId) or 0
			if bId > 0 then
				model.bodyId = bId
				gotLiveInfo = true
			end
			model.hueId = hId
			model.isSpecialHue = (hId > 0)

			-- GEMINI.md Rule 5: Strict Zero-Guard for tinted swatches (never allow uninitialized {0,0,0,0} black!)
			if hId <= 0 then
				model.swatchRGB = { r = 30, g = 46, b = 68 }
			else
				local sr, sg, sb = 0, 0, 0
				if type(objInfo.hue) == "table" then
					local hr = tonumber(objInfo.hue.r) or 0
					local hg = tonumber(objInfo.hue.g) or 0
					local hb = tonumber(objInfo.hue.b) or 0
					if hr > 0 or hg > 0 or hb > 0 then
						sr, sg, sb = hr, hg, hb
					end
				end
				if sr <= 0 and sg <= 0 and sb <= 0 and HueRGBAValue then
					local ok, hr, hg, hb = pcall(HueRGBAValue, hId)
					if ok and ((tonumber(hr) or 0) > 0 or (tonumber(hg) or 0) > 0 or (tonumber(hb) or 0) > 0) then
						sr = tonumber(hr) or 0
						sg = tonumber(hg) or 0
						sb = tonumber(hb) or 0
					end
				end
				if sr > 0 or sg > 0 or sb > 0 then
					model.swatchRGB = { r = sr, g = sg, b = sb }
				else
					model.swatchRGB = { r = 255, g = 255, b = 255 }
				end
			end
		end
	end

	local CAH = Artemis.PetLoreCAH
	if CAH then
		local resolvedKey = nil
		model.isManualSpecies = false
		if not model.isWild then
			local manualKey = AL.GetPetSpeciesOverride(mobileId, model.name)
			if manualKey and CAH.WildRanges and CAH.WildRanges[manualKey] then
				resolvedKey = manualKey
				model.isManualSpecies = true
			end
		end
		if not resolvedKey then
			resolvedKey = CAH.ResolveSpeciesKey(model.name, model.bodyId, model.slotsCur, model.hitsMax)
		end
		model.speciesKey         = resolvedKey
		model.speciesDisplayName = resolvedKey and CAH.GetSpeciesDisplayName and CAH.GetSpeciesDisplayName(resolvedKey) or nil
		model.speciesShortName   = resolvedKey and CAH.GetSpeciesShortName and CAH.GetSpeciesShortName(resolvedKey) or nil
		model.cahColorGuide      = resolvedKey and CAH.GetSpeciesColorGuide and CAH.GetSpeciesColorGuide(resolvedKey) or nil

		local bodyDesc, colorName, tier, odds = CAH.LookupAppearanceInfo(model.speciesKey, model.bodyId, model.hueId)
		model.cahBodyDesc  = bodyDesc
		model.cahColorName = colorName
		model.cahTier      = tier
		model.cahOdds      = odds

		local intensityPct, effWild, isBeyondWild, isHalvedTame = CAH.EvaluateWildIntensity(model.speciesKey, model)
		model.cahIntensity    = intensityPct
		model.cahWildRanges   = effWild
		model.cahIsBeyondWild = isBeyondWild
		model.cahIsHalvedTame = (isHalvedTame == true)
	end

	return gotLiveInfo
end

----------------------------------------------------------------
-- 4. Gump Geometry & Label/Button Extraction Utilities
----------------------------------------------------------------
local function IsVisibleOnActiveGumpPage(elemWin, rawWin)
	if not elemWin or elemWin == "" or not DoesWindowNameExist(elemWin) then
		return false
	end
	local cur = elemWin
	local guard = 0
	while cur and cur ~= "" and cur ~= rawWin and cur ~= "Root" and guard < 12 do
		guard = guard + 1
		if WindowGetShowing and not WindowGetShowing(cur) then
			return false
		end
		if not WindowGetParent then
			break
		end
		local parent = WindowGetParent(cur)
		if not parent or parent == "" or parent == cur then
			break
		end
		cur = parent
	end
	return true
end

local function GetGumpRelativeCoords(elemWin, rawWin)
	if not elemWin or not DoesWindowNameExist(elemWin) then
		return 0, 0, 0, 0
	end
	local baseWin = string.gsub(elemWin, "ChildLabel$", "")
	if not DoesWindowNameExist(baseWin) then
		baseWin = elemWin
	end
	local ew, eh = 0, 0
	if WindowGetDimensions then
		local dw, dh = WindowGetDimensions(baseWin)
		ew = tonumber(dw) or 0
		eh = tonumber(dh) or 0
	end

	local sumX, sumY = 0, 0
	local gotAnchor = false
	local cur = baseWin
	local guard = 0
	while cur and cur ~= "" and cur ~= rawWin and cur ~= "Root" and guard < 10 do
		guard = guard + 1
		local stepX, stepY = nil, nil
		if WindowGetAnchor then
			-- UOSA WindowGetAnchor returns 5 values: point, relativePoint, relativeTo, xoffs, yoffs
			local ok, _, _, relTo, xo, yo = pcall(WindowGetAnchor, cur, 1)
			if ok and xo ~= nil and yo ~= nil then
				stepX = tonumber(xo) or 0
				stepY = tonumber(yo) or 0
				gotAnchor = true
				if relTo and relTo ~= "" and relTo ~= cur then
					cur = relTo
				elseif WindowGetParent then
					cur = WindowGetParent(cur)
				else
					cur = nil
				end
			else
				cur = WindowGetParent and WindowGetParent(cur) or nil
			end
		elseif WindowGetOffsetFromParent then
			local ox, oy = WindowGetOffsetFromParent(cur)
			stepX = tonumber(ox) or 0
			stepY = tonumber(oy) or 0
			gotAnchor = true
			cur = WindowGetParent and WindowGetParent(cur) or nil
		else
			break
		end
		if stepX then sumX = sumX + stepX end
		if stepY then sumY = sumY + stepY end
	end

	if not gotAnchor and WindowGetScreenPosition and rawWin and DoesWindowNameExist(rawWin) then
		local sx, sy = WindowGetScreenPosition(baseWin)
		local rx, ry = WindowGetScreenPosition(rawWin)
		local sc = (InterfaceCore and InterfaceCore.scale and InterfaceCore.scale > 0) and InterfaceCore.scale or 1.0
		if sx and sy and rx and ry then
			sumX = (sx - rx) / sc
			sumY = (sy - ry) / sc
		end
	end
	return sumX, sumY, ew, eh
end

local function ExtractLabelTextUtf8(labelData)
	if type(labelData) ~= "table" then
		return ""
	end
	local wName = labelData.windowName
	if wName and wName ~= "" and DoesWindowNameExist(wName) then
		local lblWin = DoesWindowNameExist(wName .. "ChildLabel") and (wName .. "ChildLabel") or wName
		if LabelGetText then
			local liveW = LabelGetText(lblWin)
			if liveW and liveW ~= L"" then
				local s = CleanGumpWString(liveW)
				if s ~= "" then
					return s
				end
			end
		end
	end
	if type(labelData.text) == "wstring" and labelData.text ~= L"" then
		local s = CleanGumpWString(labelData.text)
		if s ~= "" then
			return s
		end
	end
	if labelData.tid and tonumber(labelData.tid) and tonumber(labelData.tid) > 0 and GetStringFromTid then
		local rawTidW = GetStringFromTid(tonumber(labelData.tid))
		if rawTidW and rawTidW ~= L"" then
			if type(labelData.tidParms) == "table" and ReplaceTokens then
				local ok, replaced = pcall(ReplaceTokens, rawTidW, labelData.tidParms)
				if ok and replaced then
					rawTidW = replaced
				end
			end
			local s = CleanGumpWString(rawTidW)
			if s ~= "" then
				return s
			end
		end
	end
	return ""
end

local function ParseCleanNumbers(str)
	if type(str) ~= "string" or str == "" then
		return nil, nil
	end
	local clean = string.gsub(str, ",", "")
	clean = string.gsub(clean, "⇒", "/")
	clean = string.gsub(clean, "→", "/")
	local a, b = string.match(clean, "([%+%-]?%d+%.?%d*)%s*[/~%-=]+>%s*([%+%-]?%d+%.?%d*)")
	if not a then
		a, b = string.match(clean, "([%+%-]?%d+%.?%d*)%s*[/~%-]%s*([%+%-]?%d+%.?%d*)")
	end
	if a and b then
		return tonumber(a), tonumber(b)
	end
	local single = string.match(clean, "([%+%-]?%d+%.?%d*)")
	if single then
		return tonumber(single), nil
	end
	return nil, nil
end

----------------------------------------------------------------
-- 5. Gump 475 Multi-Page Unified Parser (All Pages at Once!)
----------------------------------------------------------------
local SKILL_DISPLAY_DEFS = {
	{ key = "wrestling",   label = "格闘 (Wrestling)",       tids = { 1044103, 1002169 }, patterns = { "wrestling", "格闘" } },
	{ key = "tactics",     label = "戦術 (Tactics)",         tids = { 1044087 },          patterns = { "tactics", "戦術" } },
	{ key = "magicresist", label = "耐性 (Magic Resist)",    tids = { 1044086 },          patterns = { "resisting spells", "magic resist", "耐性", "魔法抵抗" } },
	{ key = "anatomy",     label = "解剖学 (Anatomy)",       tids = { 1044061, 1002004 }, patterns = { "anatomy", "解剖" } },
	{ key = "healing",     label = "治癒 (Healing)",         tids = { 1044077, 1002082 }, patterns = { "healing", "治癒", "治療" } },
	{ key = "poisoning",   label = "毒 (Poisoning)",         tids = { 1044090, 1002122 }, patterns = { "poisoning", "毒入れ", "ポイズニング" } },
	{ key = "detecthidden",label = "探知 (Detect Hidden)",   tids = { 1044074, 1002065 }, patterns = { "detecting hidden", "detect hidden", "探知" } },
	{ key = "hiding",      label = "隠密 (Hiding)",          tids = { 1044081, 1002088 }, patterns = { "hiding", "隠密", "ハイディング" } },
	{ key = "parrying",    label = "受け流し (Parrying)",    tids = { 1044065, 1002118 }, patterns = { "parrying", "parry", "受け流し", "盾" } },
	{ key = "magery",      label = "魔法 (Magery)",          tids = { 1044085, 1002106 }, patterns = { "magery", "魔法" } },
	{ key = "evalint",     label = "知性評価 (Eval Int)",    tids = { 1044076 },          patterns = { "evaluating intelligence", "eval int", "知性評価", "評価" } },
	{ key = "meditation",  label = "瞑想 (Meditation)",      tids = { 1044106 },          patterns = { "meditation", "瞑想" } },
	{ key = "mysticism",   label = "神秘呪文 (Mysticism)",   tids = { 1044115, 1079711 }, patterns = { "mysticism", "神秘" } },
	{ key = "focus",       label = "集中 (Focus)",           tids = { 1044110 },          patterns = { "focus", "集中" } },
	{ key = "spellweaving",label = "織成呪文 (Spellweaving)",tids = { 1044114 },          patterns = { "spellweaving", "織成" } },
	{ key = "necromancy",  label = "霊媒 (Necromancy)",      tids = { 1044109 },          patterns = { "necromancy", "ネクロ", "霊媒" } },
	{ key = "spiritspeak", label = "霊話 (Spirit Speak)",    tids = { 1044092, 1002140 }, patterns = { "spirit speak", "霊話" } },
	{ key = "chivalry",    label = "騎士道 (Chivalry)",      tids = { 1044111 },          patterns = { "chivalry", "騎士" } },
	{ key = "bushido",     label = "武士道 (Bushido)",       tids = { 1044112 },          patterns = { "bushido", "武士" } },
	{ key = "ninjitsu",    label = "忍術 (Ninjitsu)",        tids = { 1044113 },          patterns = { "ninjitsu", "忍術" } },
	{ key = "discordance", label = "不調和 (Discordance)",   tids = { 1044075 },          patterns = { "discordance", "不調和" } },
}

local function MatchSkillDef(tid, textUtf8)
	local low = string.lower(textUtf8 or "")
	-- Exact poison skill check (avoid matching "Poison" resistance/damage!)
	for _, def in ipairs(SKILL_DISPLAY_DEFS) do
		if tid and tid > 0 then
			for _, stid in ipairs(def.tids) do
				if tid == stid then
					return def
				end
			end
		end
	end
	for _, def in ipairs(SKILL_DISPLAY_DEFS) do
		for _, pat in ipairs(def.patterns) do
			if low == pat or string.find(low, pat, 1, true) then
				if def.key == "magery" and (string.find(low, "resist", 1, true) or string.find(low, "抵抗", 1, true) or string.find(low, "能力", 1, true)) then
					-- skip false match
				else
					return def
				end
			end
		end
	end
	if low == "毒" then
		return SKILL_DISPLAY_DEFS[6] -- Poisoning when inside skills section
	end
	return nil
end

local function DetectLoreSectionHeader(tid, textUtf8)
	local low = string.lower(textUtf8 or "")
	if tid == 1049593 or low == "attributes" or textUtf8 == "属性" or textUtf8 == "ステータス" then
		return "attributes"
	elseif tid == 1061645 or tid == 1049590 or low == "resistances" or textUtf8 == "抵抗" or textUtf8 == "属性抵抗" then
		return "resistances"
	elseif tid == 1017319 or tid == 1049589 or low == "damage" or textUtf8 == "ダメージ" or textUtf8 == "攻撃属性" then
		return "damage"
	elseif tid == 3001030 or tid == 3001032 or tid == 1049591 or tid == 1049592
		or low == "combat ratings" or low == "lore & knowledge" or textUtf8 == "戦闘評価" or textUtf8 == "知識と伝承" then
		return "skills"
	elseif tid == 3001031 or tid == 1049563 or low == "preferred foods"
		or string.find(textUtf8, "好みの食べ物", 1, true) or string.find(textUtf8, "好物", 1, true) then
		return "food"
	elseif tid == 3001033 or tid == 1049569 or low == "pack instincts"
		or string.find(textUtf8, "グループパワー", 1, true) or string.find(textUtf8, "群れの本能", 1, true) then
		return "pack"
	elseif string.find(low, "pet training", 1, true) or string.find(low, "animal training", 1, true)
		or string.find(textUtf8, "ペット訓練", 1, true) or string.find(textUtf8, "動物訓練", 1, true)
		or tid == 1157481 then
		return "training"
	elseif string.find(low, "magical abilit", 1, true) or string.find(low, "special abilit", 1, true)
		or string.find(low, "special move", 1, true) or string.find(low, "area effect", 1, true)
		or string.find(textUtf8, "マジック能力", 1, true) or string.find(textUtf8, "魔法能力", 1, true)
		or string.find(textUtf8, "特別能力", 1, true) or string.find(textUtf8, "特殊能力", 1, true)
		or string.find(textUtf8, "スペシャルムーブ", 1, true) or string.find(textUtf8, "範囲効果", 1, true)
		or string.find(textUtf8, "範囲攻撃", 1, true) then
		return "abilities"
	end
	return nil
end

function AL.ParseAnimalLoreGump(data)
	if type(data) ~= "table" then
		data = GumpData and GumpData.Gumps and GumpData.Gumps[AL.GUMP_ANIMAL_LORE]
	end
	if type(data) ~= "table" or not data.windowName or not DoesWindowNameExist(data.windowName) then
		return false
	end

	local rawWin = data.windowName
	local gumpW, gumpH = 520, 460
	if WindowGetDimensions then
		local rw, rh = WindowGetDimensions(rawWin)
		if rw and rw > 80 then gumpW = rw end
		if rh and rh > 80 then gumpH = rh end
	end

	-- Collect ALL labels across ALL pages and restore exact server packet creation order via WidgetOrderByWindow!
	local orderedLabels = {}
	local seenWins = {}
	local ordMap = (GenericGump and GenericGump.WidgetOrderByWindow and GenericGump.WidgetOrderByWindow[rawWin]) or nil

	local function NormalizeBaseLabelWin(wName)
		if type(wName) ~= "string" or wName == "" then
			return ""
		end
		return string.gsub(wName, "ChildLabel$", "")
	end

	local function ResolvePacketSeq(wName, fallbackSeq)
		if ordMap and wName and wName ~= "" then
			local baseWin = NormalizeBaseLabelWin(wName)
			local s = ordMap[wName] or ordMap[baseWin] or ordMap[baseWin .. "ChildLabel"]
			if type(s) == "number" and s > 0 then
				return s
			end
		end
		return fallbackSeq
	end

	if type(data.Labels) == "table" then
		local maxIdx = 0
		for k, _ in pairs(data.Labels) do
			if type(k) == "number" and k > maxIdx then maxIdx = k end
		end
		for idx = 1, maxIdx do
			local lData = data.Labels[idx]
			if type(lData) == "table" then
				local txt = ExtractLabelTextUtf8(lData)
				local wName = lData.windowName
				local baseWin = NormalizeBaseLabelWin(wName)
				if baseWin ~= "" then
					seenWins[baseWin] = true
				end
				if txt ~= "" then
					local lx, ly, lw, lh = 0, 0, 0, 0
					if wName and DoesWindowNameExist(wName) then
						lx, ly, lw, lh = GetGumpRelativeCoords(wName, rawWin)
					end
					table.insert(orderedLabels, {
						seq  = ResolvePacketSeq(wName, idx * 10),
						idx  = idx,
						tid  = tonumber(lData.tid) or 0,
						text = txt,
						win  = wName,
						x    = lx,
						y    = ly,
						w    = lw,
						h    = lh,
					})
				end
			end
		end
	end

	-- Include non-TID plain-text / htmlgump labels (Pet Name, Slot numbers, Base Damage numbers, Barding numbers)
	local extraTbl = GenericGump and GenericGump.LabelsByWindow and GenericGump.LabelsByWindow[rawWin]
	if type(extraTbl) == "table" then
		for eIdx, tv in ipairs(extraTbl) do
			local wName = (type(tv) == "table" and tv.windowName) or (type(tv) == "string" and tv) or nil
			local baseWin = NormalizeBaseLabelWin(wName)
			if wName and baseWin ~= "" and not seenWins[baseWin] and DoesWindowNameExist(wName) then
				seenWins[baseWin] = true
				local lblWin = DoesWindowNameExist(baseWin .. "ChildLabel") and (baseWin .. "ChildLabel")
					or (DoesWindowNameExist(wName .. "ChildLabel") and (wName .. "ChildLabel") or wName)
				local txtW = LabelGetText and LabelGetText(lblWin) or nil
				local txt = CleanGumpWString(txtW)
				if txt ~= "" then
					local lx, ly, lw, lh = GetGumpRelativeCoords(baseWin, rawWin)
					table.insert(orderedLabels, {
						seq  = ResolvePacketSeq(wName, 50000 + eIdx),
						idx  = 9000 + eIdx,
						tid  = 0,
						text = txt,
						win  = baseWin,
						x    = lx,
						y    = ly,
						w    = lw,
						h    = lh,
					})
				end
			end
		end
	end

	if #orderedLabels == 0 then
		return false
	end

	table.sort(orderedLabels, function(a, b)
		if a.seq ~= b.seq then
			return a.seq < b.seq
		end
		if a.y ~= b.y then
			return a.y < b.y
		end
		return a.x < b.x
	end)

	local model = {
		rawWin           = rawWin,
		name             = "",
		mobileId         = 0,
		isWild           = true,
		minTameReq       = nil,
		hitsCur          = nil, hitsMax = nil,
		stamCur          = nil, stamMax = nil,
		manaCur          = nil, manaMax = nil,
		str              = nil, dex = nil, int = nil,
		regenHits        = nil, regenStam = nil, regenMana = nil,
		baseDamage       = "--", baseDamageAvg = nil,
		dmgPhys          = nil, dmgFire = nil, dmgCold = nil, dmgPois = nil, dmgEner = nil,
		bardingDiff      = nil,
		resPhys          = nil, resFire = nil, resCold = nil, resPois = nil, resEner = nil,
		resTotal         = 0,
		slotsCur         = nil, slotsMax = 5,
		loyaltyText      = "--",
		foodText         = "--",
		packText         = "",
		skills           = {},
		skillMap         = {},
		abilitiesList    = {},
		trainMode        = "none", -- "none" | "untrained" | "training" | "ready"
		trainPct         = nil,
		beginTrainBtnWin = nil,
		progressBtnWin   = nil,
		optionsBtnWin    = nil,
	}

	-- Pre-scan top title band (y <= 52) for the creature/pet name so packet-order variations never lose it
	local bestNameEntry = nil
	for idx = 1, #orderedLabels do
		local e = orderedLabels[idx]
		local txt = e.text
		if e.y >= 2 and e.y <= 52
			and not DetectLoreSectionHeader(e.tid, txt)
			and not string.find(txt, ":", 1, true)
			and not string.find(txt, "：", 1, true)
			and not string.find(txt, "%%")
			and not string.match(txt, "^[%d%s/%.%-~⇒→]+$") then
			if not bestNameEntry or e.y < bestNameEntry.y then
				bestNameEntry = e
			end
		end
	end
	if bestNameEntry then
		model.name = bestNameEntry.text
		bestNameEntry.consumed = true
	end

	local section = "header"
	local i = 1
	local count = #orderedLabels

	local function ConsumeNextValue(curIdx)
		local cur = orderedLabels[curIdx]
		-- Check immediate packet neighbor first, then nearby same-row right-hand cell
		for step = 1, 4 do
			local cand = orderedLabels[curIdx + step]
			if not cand then break end
			if not cand.consumed and not DetectLoreSectionHeader(cand.tid, cand.text) then
				if step == 1 and ((cur.y > 0 and cand.y > 0 and math.abs(cand.y - cur.y) <= 14 and cand.x >= cur.x - 6) or cur.y <= 0 or cand.y <= 0) then
					cand.consumed = true
					return cand
				elseif step > 1 and cur.y > 0 and cand.y > 0 and math.abs(cand.y - cur.y) <= 10 and cand.x > cur.x + 12 then
					cand.consumed = true
					return cand
				end
			end
		end
		return nil
	end

	local trainingAnchorLabels = {}

	while i <= count do
		local entry = orderedLabels[i]
		if entry.consumed then
			i = i + 1
		else
			local tid = entry.tid
			local txt = entry.text
			local low = string.lower(txt)

			local newSec = DetectLoreSectionHeader(tid, txt)
			if newSec then
				section = newSec
				if newSec == "training" then
					table.insert(trainingAnchorLabels, entry)
				end
				i = i + 1
			else
				-- Fallback Creature Name if y-coordinate was unavailable (0)
				if model.name == "" and i <= 3 and section == "header"
					and not string.find(txt, ":", 1, true)
					and not string.find(txt, "：", 1, true)
					and not string.match(txt, "^[%d%s/%.%-~⇒→]+$") then
					model.name = txt
					entry.consumed = true
					i = i + 1
				else
					-- Check inline "Key: Value" first
					local inlineKey, inlineVal = string.match(txt, "^([^:：]+)[:：]%s*(.+)$")
					local valText = inlineVal

					-- Detect training action labels/percentages anywhere near bottom or training section
					if tid == 1157482 or tid == 1157483
						or string.find(low, "begin animal training", 1, true)
						or string.find(txt, "動物訓練を開始", 1, true)
						or string.find(txt, "ペット訓練を開始", 1, true) then
						model.trainMode = "untrained"
						table.insert(trainingAnchorLabels, { kind = "begin", entry = entry })
						i = i + 1
					elseif tid == 1157485 or tid == 1157492
						or string.find(low, "pet training options", 1, true)
						or string.find(low, "training options", 1, true)
						or string.find(txt, "訓練オプション", 1, true)
						or string.find(txt, "ペット訓練メニュー", 1, true)
						or string.find(txt, "強化メニュー", 1, true) then
						model.trainMode = "ready"
						model.trainPct  = 100.0
						table.insert(trainingAnchorLabels, { kind = "options", entry = entry })
						i = i + 1
					elseif (section == "training" or (entry.y >= (gumpH - 95) and section ~= "resistances" and section ~= "damage"))
						and string.find(txt, "%%")
						and not string.find(low, "physical", 1, true)
						and not string.find(txt, "物理", 1, true)
						and not string.find(txt, "火炎", 1, true)
						and not string.find(txt, "炎", 1, true)
						and not string.find(txt, "熱", 1, true)
						and not string.find(txt, "冷気", 1, true)
						and not string.find(txt, "エネルギー", 1, true) then
						local pVal = tonumber(string.match(txt, "(%d+%.?%d*)%s*%%"))
						if pVal ~= nil and pVal >= 0 and pVal <= 100 then
							model.trainPct = pVal
							if pVal >= 99.95 then
								model.trainMode = "ready"
							elseif model.trainMode ~= "ready" then
								model.trainMode = "training"
							end
							table.insert(trainingAnchorLabels, { kind = "progress", entry = entry })
						end
						i = i + 1
					else
						local keyStr = inlineKey or txt
						local keyLow = string.lower(keyStr)

						local function GetVal()
							if valText and valText ~= "" then
								return valText
							end
							local nxt = ConsumeNextValue(i)
							if nxt then
								return nxt.text
							end
							return ""
						end

						-- Control Slots (Japanese: ペットスロット / コントロールスロット / スロット)
						if tid == 1049586 or tid == 1157479
							or string.find(keyLow, "control slots", 1, true)
							or string.find(keyLow, "pet slots", 1, true)
							or string.find(keyStr, "ペットスロット", 1, true)
							or string.find(keyStr, "コントロールスロット", 1, true)
							or keyStr == "スロット" then
							section = "slots"
							local v = valText
							if not v or v == "" then
								-- Peek before consuming so a "Pet Slots" section header never swallows "要スキル: 108.0"
								local peek = orderedLabels[i + 1]
								if peek and not peek.consumed and not DetectLoreSectionHeader(peek.tid, peek.text)
									and not string.find(peek.text, "スキル", 1, true)
									and not string.find(string.lower(peek.text), "tame", 1, true) then
									local nxt = ConsumeNextValue(i)
									v = nxt and nxt.text or ""
								end
							end
							local c1, c2 = ParseCleanNumbers(v or "")
							if c1 and c1 >= 1 and c1 <= 10 then
								if c2 and c2 >= c1 and c2 <= 10 then
									-- e.g. "3 => 5" means trained from 3 slots up to current/max 5, or current => max
									model.slotsCur = c1
									model.slotsMax = c2
								else
									model.slotsCur = c1
								end
							end
						-- Min Required Taming Skill (Japanese: 要スキル / 必要スキル / 最小テイム)
						elseif tid == 1061644 or tid == 1115783
							or string.find(keyLow, "min tame", 1, true)
							or string.find(keyLow, "minimum tam", 1, true)
							or string.find(keyStr, "要スキル", 1, true)
							or string.find(keyStr, "必要スキル", 1, true)
							or string.find(keyStr, "テイム可能", 1, true) then
							local n1 = ParseCleanNumbers(GetVal())
							if n1 then
								model.minTameReq = n1
							end
						-- Loyalty
						elseif tid == 1049594 or keyLow == "loyalty" or string.find(keyStr, "忠誠度", 1, true) then
							local v = GetVal()
							if v ~= "" and v ~= "---" then
								model.loyaltyText = v
							end
						elseif tid >= 1049595 and tid <= 1049606 then
							model.loyaltyText = txt
						-- Attributes: Hits / Stamina / Mana / STR / DEX / INT / Regen / Base Damage / Barding
						elseif tid == 1049578 or keyLow == "hits" or keyStr == "ヒットポイント" or keyLow == "hit points" then
							local v = GetVal()
							local n1, n2 = ParseCleanNumbers(v)
							if n1 and n2 then
								model.hitsCur, model.hitsMax = n1, n2
							elseif n1 then
								model.hitsCur, model.hitsMax = n1, n1
							end
						elseif tid == 1049579 or keyLow == "stamina" or keyStr == "スタミナ" then
							local v = GetVal()
							local n1, n2 = ParseCleanNumbers(v)
							if n1 and n2 then
								model.stamCur, model.stamMax = n1, n2
							elseif n1 then
								model.stamCur, model.stamMax = n1, n1
							end
						elseif tid == 1049580 or keyLow == "mana" or keyStr == "マナ" then
							local v = GetVal()
							local n1, n2 = ParseCleanNumbers(v)
							if n1 and n2 then
								model.manaCur, model.manaMax = n1, n2
							elseif n1 then
								model.manaCur, model.manaMax = n1, n1
							end
						elseif tid == 1049581 or keyLow == "strength" or keyLow == "str" or keyStr == "筋力" then
							local n1 = ParseCleanNumbers(GetVal())
							if n1 then model.str = n1 end
						elseif tid == 1049582 or keyLow == "dexterity" or keyLow == "dex" or keyStr == "敏捷" or keyStr == "敏捷性" then
							local n1 = ParseCleanNumbers(GetVal())
							if n1 then model.dex = n1 end
						elseif tid == 1049583 or keyLow == "intelligence" or keyLow == "int" or keyStr == "知力" or keyStr == "知性" then
							local n1 = ParseCleanNumbers(GetVal())
							if n1 then model.int = n1 end
						elseif tid == 1075627 or string.find(keyLow, "hit point regen", 1, true) or string.find(keyStr, "ヒットポイント回復", 1, true) or keyStr == "HP回復" then
							local n1 = ParseCleanNumbers(GetVal())
							if n1 then model.regenHits = n1 end
						elseif tid == 1075628 or string.find(keyLow, "stamina regen", 1, true) or string.find(keyStr, "スタミナ回復", 1, true) then
							local n1 = ParseCleanNumbers(GetVal())
							if n1 then model.regenStam = n1 end
						elseif tid == 1075629 or string.find(keyLow, "mana regen", 1, true) or string.find(keyStr, "マナ回復", 1, true) then
							local n1 = ParseCleanNumbers(GetVal())
							if n1 then model.regenMana = n1 end
						elseif tid == 1062760 or tid == 1049584
							or keyLow == "base damage" or keyLow == "damage"
							or string.find(keyStr, "ベースダメージ", 1, true)
							or string.find(keyStr, "基本ダメージ", 1, true)
							or string.find(keyStr, "基礎ダメージ", 1, true) then
							local v = GetVal()
							if v ~= "" then
								model.baseDamage = v
								local d1, d2 = ParseCleanNumbers(v)
								if d1 and d2 then
									model.baseDamageAvg = (d1 + d2) * 0.5
								elseif d1 then
									model.baseDamageAvg = d1
								end
							end
						elseif tid == 1070793
							or string.find(keyLow, "barding", 1, true)
							or string.find(keyStr, "バード", 1, true)
							or string.find(keyStr, "音楽難易度", 1, true)
							or string.find(keyStr, "扇動難易度", 1, true)
							or string.find(keyStr, "沈静化", 1, true) then
							local n1 = ParseCleanNumbers(GetVal())
							if n1 then model.bardingDiff = n1 end

						-- 5 Elements: Disambiguated cleanly between Resistances vs Attack Damage!
						elseif (section == "resistances" or section == "damage") and (
							tid == 1061646 or keyLow == "physical" or string.find(keyStr, "物理", 1, true)
						) then
							local n1 = ParseCleanNumbers(GetVal())
							if n1 then
								if section == "damage" and model.resPhys ~= nil then
									model.dmgPhys = n1
								elseif section == "resistances" or model.resPhys == nil then
									if section == "damage" then model.dmgPhys = n1 else model.resPhys = n1 end
								end
							end
						elseif (section == "resistances" or section == "damage") and (
							tid == 1061647 or tid == 1049562 or tid == 1060447
							or keyLow == "fire" or keyLow == "heat"
							or string.find(keyStr, "熱", 1, true)
							or string.find(keyStr, "火炎", 1, true)
							or string.find(keyStr, "炎", 1, true)
							or string.find(keyStr, "火", 1, true)
							or string.find(keyStr, "ファイア", 1, true)
						) then
							local n1 = ParseCleanNumbers(GetVal())
							if n1 then
								if section == "damage" then model.dmgFire = n1 else model.resFire = n1 end
							end
						elseif (section == "resistances" or section == "damage") and (
							tid == 1061648 or keyLow == "cold" or string.find(keyStr, "冷気", 1, true)
						) then
							local n1 = ParseCleanNumbers(GetVal())
							if n1 then
								if section == "damage" then model.dmgCold = n1 else model.resCold = n1 end
							end
						elseif (section == "resistances" or section == "damage") and (
							tid == 1061649 or (keyLow == "poison" and section ~= "skills") or (keyStr == "毒" and section ~= "skills") or keyStr == "毒属性" or keyStr == "毒抵抗"
						) then
							local n1 = ParseCleanNumbers(GetVal())
							if n1 then
								if section == "damage" then model.dmgPois = n1 else model.resPois = n1 end
							end
						elseif (section == "resistances" or section == "damage") and (
							tid == 1061650 or keyLow == "energy" or string.find(keyStr, "エネルギー", 1, true) or keyStr == "エネ"
						) then
							local n1 = ParseCleanNumbers(GetVal())
							if n1 then
								if section == "damage" then model.dmgEner = n1 else model.resEner = n1 end
							end
						elseif section == "resistances" and model.resPhys ~= nil and model.resFire == nil and model.resCold == nil then
							-- Positional safety fallback for Row 2 (Fire Resistance) inside Resistances block
							local n1 = ParseCleanNumbers(GetVal())
							if n1 and n1 >= -50 and n1 <= 120 then
								model.resFire = n1
							end
						elseif section == "slots" and model.slotsCur == nil then
							local c1, c2 = ParseCleanNumbers(txt)
							if c1 and c1 >= 1 and c1 <= 10 and not string.find(txt, "%.") then
								model.slotsCur = c1
								if c2 and c2 >= c1 and c2 <= 10 then
									model.slotsMax = c2
								end
							end
						else
							-- Skills check
							local skDef = (section == "skills" or section == "header" or section == "attributes") and MatchSkillDef(tid, keyStr) or nil
							if skDef then
								local v = GetVal()
								if v ~= "" and v ~= "---" then
									local sCur, sCap = ParseCleanNumbers(v)
									if sCur and (sCur > 0 or (sCap and sCap > 0)) then
										if not sCap then sCap = 100.0 end
										if not model.skillMap[skDef.key] then
											local rec = { key = skDef.key, label = skDef.label, cur = sCur, cap = sCap }
											model.skillMap[skDef.key] = rec
											table.insert(model.skills, rec)
										end
									end
								end
							elseif section == "pack" then
								if txt ~= "---" and low ~= "none" and txt ~= "なし" and txt ~= "無" and not string.match(txt, "^[%d%s/%.%-~⇒→]+$") then
									if model.packText == "" then
										model.packText = txt
									else
										model.packText = model.packText .. " / " .. txt
									end
								end
							elseif section == "food" then
								if txt ~= "---" and low ~= "none" and txt ~= "なし" and txt ~= "無"
									and not string.match(txt, "^[%d%s/%.%-~⇒→]+$") then
									if string.find(low, "pack", 1, true) or string.find(txt, "群れ", 1, true) then
										model.packText = txt
									elseif model.foodText == "--" then
										model.foodText = txt
									else
										model.foodText = model.foodText .. " / " .. txt
									end
								end
							elseif section == "abilities" then
								if txt ~= "---" and low ~= "none" and txt ~= "なし" and txt ~= "無" and string.len(txt) >= 2 then
									local dup = false
									for _, ex in ipairs(model.abilitiesList) do
										if ex == txt then dup = true break end
									end
									if not dup then
										table.insert(model.abilitiesList, txt)
									end
								end
							end
						end

						i = i + 1
					end
				end
			end
		end
	end

	-- Compute 5-Resistance Auto-Sum (/ 365)
	model.resTotal = (tonumber(model.resPhys) or 0)
		+ (tonumber(model.resFire) or 0)
		+ (tonumber(model.resCold) or 0)
		+ (tonumber(model.resPois) or 0)
		+ (tonumber(model.resEner) or 0)

	-- Pair bottom Pet Training server buttons on Gump 475
	local rawBtns = {}
	local function addBtnList(list)
		if type(list) ~= "table" then return end
		for _, bWin in pairs(list) do
			if type(bWin) == "string" and DoesWindowNameExist(bWin) then
				local bx, by, bw, bh = GetGumpRelativeCoords(bWin, rawWin)
				table.insert(rawBtns, { win = bWin, x = bx, y = by, w = bw, h = bh })
			end
		end
	end
	addBtnList(data.Buttons)
	if GenericGump and GenericGump.ButtonsByWindow then
		addBtnList(GenericGump.ButtonsByWindow[rawWin])
	end

	-- Match buttons near training labels (bottom region of Gump 475, excluding top/corner page turn arrows)
	for _, tItem in ipairs(trainingAnchorLabels) do
		local lbl = tItem.entry or tItem
		if lbl and lbl.y and lbl.y > 0 then
			local bestBtn, bestDist = nil, 9999
			for _, b in ipairs(rawBtns) do
				local dy = math.abs((b.y + b.h * 0.5) - (lbl.y + math.max(8, lbl.h * 0.5)))
				local dx = math.abs(b.x - lbl.x)
				if dy <= 22 and dx <= 240 then
					local score = dy * 3 + dx * 0.25
					if score < bestDist then
						bestDist = score
						bestBtn = b.win
					end
				end
			end
			if bestBtn then
				if tItem.kind == "begin" then
					model.beginTrainBtnWin = bestBtn
				elseif tItem.kind == "options" then
					model.optionsBtnWin = bestBtn
				elseif tItem.kind == "progress" then
					model.progressBtnWin = bestBtn
				elseif not model.progressBtnWin and model.trainMode == "training" then
					model.progressBtnWin = bestBtn
				end
			end
		end
	end

	-- Resolve target mobileId & fill name from MobileName if Gump header name was blank
	model.mobileId = AL.ResolveLoreTargetMobileId(model.name)
	if (not model.name or model.name == "") and model.mobileId > 0 then
		local liveMobName = GetMobileNameStringSafe(model.mobileId)
		if liveMobName ~= "" then
			model.name = liveMobName
		end
	end

	-- Determine Wild vs Tamed/Bonded strictly:
	-- Wild creatures have NO tamed loyalty ("--", "---", "野生", "Wild") AND no training state AND are not in PetWindow/IsPet!
	local isOwnPet = false
	if model.mobileId > 0 then
		if PetWindow and PetWindow.IsPet and PetWindow.IsPet(model.mobileId) then
			isOwnPet = true
		elseif MobilesOnScreen and MobilesOnScreen.IsPet and MobilesOnScreen.IsPet(model.mobileId) then
			isOwnPet = true
		elseif PetWindow and type(PetWindow.SortedPet) == "table" then
			for pIdx = 1, #PetWindow.SortedPet do
				if tonumber(PetWindow.SortedPet[pIdx]) == model.mobileId then
					isOwnPet = true
					break
				end
			end
		end
	end
	local loy = tostring(model.loyaltyText or "")
	local loyLow = string.lower(loy)
	local hasTamedLoyalty = (loy ~= "" and loy ~= "--" and loy ~= "---"
		and not string.find(loy, "野生", 1, true)
		and not string.find(loy, "なし", 1, true)
		and loy ~= "無"
		and not string.find(loyLow, "wild", 1, true)
		and not string.find(loyLow, "none", 1, true))
	model.isWild = not (isOwnPet or hasTamedLoyalty or model.trainMode ~= "none" or model.trainPct ~= nil)

	local gotObj = AL.PopulateAppearanceFromMobile(model)
	if model.mobileId > 0 and not gotObj then
		AL._ObjInfoRetryTicks = 4
	end

	-- Sync training percentage to Pet HP Bar if this is an owned pet or has training state
	if model.trainPct ~= nil and (model.mobileId > 0 or model.name ~= "") then
		AL.UpdatePetTrainingProgress(model.mobileId, model.name, model.trainPct, "lore")
	end

	AL.CurrentLore = model
	return true
end

----------------------------------------------------------------
-- 6. Pet HP Bar Training Progress & Combat Journal Monitor
----------------------------------------------------------------
function AL.NotifyPetBarRefresh(mobileId)
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then
		return
	end
	if MobileHealthBar and MobileHealthBar.UpdatePetTrainingBar and MobileHealthBar.hasWindow and MobileHealthBar.hasWindow[mobileId] then
		pcall(MobileHealthBar.UpdatePetTrainingBar, mobileId)
	end
end

function AL.NotifyAllPetBarsRefresh()
	if MobileHealthBar and MobileHealthBar.UpdatePetTrainingBar and MobileHealthBar.hasWindow then
		for mobId, active in pairs(MobileHealthBar.hasWindow) do
			if active then
				pcall(MobileHealthBar.UpdatePetTrainingBar, mobId)
			end
		end
	end
	if PetWindow and PetWindow.UpdateAnchors then
		pcall(PetWindow.UpdateAnchors)
	end
end

function AL.UpdatePetTrainingProgress(mobileId, petName, pct, sourceTag)
	mobileId = tonumber(mobileId) or 0
	local normName = StripMobileDisplayName(petName or "")
	if mobileId <= 0 and normName ~= "" and PetWindow and type(PetWindow.SortedPet) == "table" then
		for i = 1, #PetWindow.SortedPet do
			local pid = tonumber(PetWindow.SortedPet[i]) or 0
			if pid > 0 and StripMobileDisplayName(GetMobileNameStringSafe(pid)) == normName then
				mobileId = pid
				break
			end
		end
	end
	if mobileId <= 0 and AL.LastTrainingPetId > 0 and sourceTag == "subgump" then
		mobileId = AL.LastTrainingPetId
	end

	local st = (mobileId > 0 and AL.PetTrainingState[mobileId])
		or (normName ~= "" and AL.PetTrainingByName[normName])
		or {}

	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local prevPct = st.pct
	if pct ~= nil then
		pct = math.max(0.0, math.min(100.0, tonumber(pct) or 0.0))
		st.pct = pct
		st.isMax = (pct >= 99.95)
		if prevPct ~= nil and pct > prevPct + 0.01 then
			st.isStalled = false
			st.lastGainTime = now
			if not st.lastGainRank or st.lastGainRank < 1 then
				st.lastGainRank = 1
			end
		end
	end
	if petName and petName ~= "" then
		st.name = petName
	elseif mobileId > 0 and (not st.name or st.name == "") then
		st.name = GetMobileNameStringSafe(mobileId)
	end
	st.lastUpdate = now

	if mobileId > 0 then
		AL.PetTrainingState[mobileId] = st
		AL.LastTrainingPetId = mobileId
	end
	if normName ~= "" then
		AL.PetTrainingByName[normName] = st
	end

	if mobileId > 0 then
		AL.NotifyPetBarRefresh(mobileId)
	else
		AL.NotifyAllPetBarsRefresh()
	end
end

function AL.GetPetTrainingDisplayInfo(mobileId)
	if not AL.GetShowPetBarGauge() then
		return nil
	end
	mobileId = tonumber(mobileId) or 0
	if mobileId <= 0 then
		return nil
	end
	local st = AL.PetTrainingState[mobileId]
	if not st then
		local mNorm = StripMobileDisplayName(GetMobileNameStringSafe(mobileId))
		if mNorm ~= "" and AL.PetTrainingByName[mNorm] then
			st = AL.PetTrainingByName[mNorm]
			AL.PetTrainingState[mobileId] = st
		end
	end
	if not st then
		return nil
	end

	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	local isFlashing = (st.lastGainTime ~= nil and (now - st.lastGainTime) <= 2.4)
	local rankArrows = ""
	if st.lastGainRank == 3 then
		rankArrows = "▲▲▲"
	elseif st.lastGainRank == 2 then
		rankArrows = "▲▲"
	elseif st.lastGainRank == 1 then
		rankArrows = "▲"
	end

	return {
		pct        = st.pct,
		isMax      = (st.isMax == true) or ((tonumber(st.pct) or 0) >= 99.95),
		isStalled  = (st.isStalled == true),
		isFlashing = isFlashing,
		rank       = st.lastGainRank or 0,
		rankArrows = rankArrows,
	}
end

-- Scans new "Chat" TextLog lines in O(1) when idle
function AL.ScanTrainingJournal()
	if not TextLogGetNumEntries or not TextLogGetEntry then
		return
	end
	local ok, total = pcall(TextLogGetNumEntries, "Chat")
	if not ok or type(total) ~= "number" then
		return
	end
	if AL._LastChatLogCount == nil then
		AL._LastChatLogCount = total
		return
	end
	if total == AL._LastChatLogCount then
		return
	end
	if total < AL._LastChatLogCount then
		AL._LastChatLogCount = total
		return
	end

	local startIdx = math.max(AL._LastChatLogCount, total - 12)
	AL._LastChatLogCount = total

	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	for idx = startIdx, total - 1 do
		local okE, _, _, msgW = pcall(TextLogGetEntry, "Chat", idx)
		if okE and type(msgW) == "wstring" and msgW ~= L"" then
			local txt = CleanGumpWString(msgW)
			if txt ~= "" then
				local low = string.lower(txt)
				local evType, rank = nil, 0

				-- 1. Check XP Cap / Stall Warning
				if string.find(low, "does not appear to train from that", 1, true)
					or string.find(low, "cannot gain any more experience", 1, true)
					or string.find(txt, "それからは訓練できないようだ", 1, true)
					or string.find(txt, "からは訓練できない", 1, true)
					or string.find(txt, "これ以上訓練できない", 1, true) then
					evType = "stall"
				-- 2. Check 100% Completion
				elseif string.find(low, "completed its training", 1, true)
					or string.find(txt, "訓練が完了", 1, true) then
					evType = "max"
				-- 3. Check XP Gain Ranks (Small / Moderate / Large)
				elseif string.find(low, "significant amount", 1, true)
					or string.find(low, "large amount", 1, true)
					or string.find(low, "great amount", 1, true)
					or string.find(txt, "大いに訓練", 1, true)
					or string.find(txt, "とても訓練", 1, true)
					or string.find(txt, "大きく訓練", 1, true) then
					evType, rank = "gain", 3
				elseif string.find(low, "moderate amount", 1, true)
					or string.find(low, "fair amount", 1, true)
					or string.find(txt, "まあまあ訓練", 1, true)
					or string.find(txt, "そこそこ訓練", 1, true)
					or string.find(txt, "順調に訓練", 1, true) then
					evType, rank = "gain", 2
				elseif string.find(low, "small amount", 1, true)
					or string.find(low, "slight amount", 1, true)
					or string.find(low, "progresses in its training", 1, true)
					or string.find(txt, "わずかに訓練", 1, true)
					or string.find(txt, "少しだけ訓練", 1, true)
					or string.find(txt, "訓練が進んだ", 1, true)
					or string.find(txt, "訓練の成果", 1, true) then
					evType, rank = "gain", 1
				end

				if evType then
					-- Resolve which pet this log applies to
					local targetPetId = 0
					if PetWindow and type(PetWindow.SortedPet) == "table" then
						for pIdx = 1, #PetWindow.SortedPet do
							local pid = tonumber(PetWindow.SortedPet[pIdx]) or 0
							if pid > 0 then
								local pName = GetMobileNameStringSafe(pid)
								if pName ~= "" and string.find(low, string.lower(pName), 1, true) then
									targetPetId = pid
									break
								end
							end
						end
						if targetPetId == 0 then
							if AL.LastTrainingPetId > 0 and PetWindow.IsPet and PetWindow.IsPet(AL.LastTrainingPetId) then
								targetPetId = AL.LastTrainingPetId
							elseif #PetWindow.DockedPetList == 1 then
								targetPetId = PetWindow.DockedPetList[1]
							elseif #PetWindow.SortedPet == 1 then
								targetPetId = PetWindow.SortedPet[1]
							end
						end
					end

					if targetPetId > 0 then
						local st = AL.PetTrainingState[targetPetId]
						if not st then
							st = { name = GetMobileNameStringSafe(targetPetId), pct = nil }
							AL.PetTrainingState[targetPetId] = st
						end
						if evType == "stall" then
							st.isStalled = true
						elseif evType == "max" then
							st.pct = 100.0
							st.isMax = true
							st.isStalled = false
							st.lastGainTime = now
							st.lastGainRank = 3
						elseif evType == "gain" then
							st.isStalled = false
							st.lastGainTime = now
							st.lastGainRank = rank
						end
						st.lastUpdate = now
						AL.NotifyPetBarRefresh(targetPetId)
					end
				end
			end
		end
	end
end

----------------------------------------------------------------
-- 7. Pin Baseline Snapshot & Formatting Helpers
----------------------------------------------------------------
function AL.TogglePinCurrentLore()
	if AL.PinnedLore then
		AL.PinnedLore = nil
	elseif AL.CurrentLore then
		local src = AL.CurrentLore
		local snapSkills = {}
		for k, v in pairs(src.skillMap or {}) do
			snapSkills[k] = { cur = v.cur, cap = v.cap }
		end
		AL.PinnedLore = {
			name          = src.name,
			hueId         = src.hueId,
			bodyId        = src.bodyId,
			hitsMax       = src.hitsMax,
			stamMax       = src.stamMax,
			manaMax       = src.manaMax,
			str           = src.str,
			dex           = src.dex,
			int           = src.int,
			regenHits     = src.regenHits,
			regenStam     = src.regenStam,
			regenMana     = src.regenMana,
			baseDamageAvg = src.baseDamageAvg,
			resPhys       = src.resPhys,
			resFire       = src.resFire,
			resCold       = src.resCold,
			resPois       = src.resPois,
			resEner       = src.resEner,
			resTotal      = src.resTotal,
			skillMap      = snapSkills,
		}
	end
	if DoesWindowNameExist(AL.LoreWindowName) and WindowGetShowing(AL.LoreWindowName) then
		AL.RefreshLoreUI()
	end
	if Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI and DoesWindowNameExist("SettingsWindow") and WindowGetShowing("SettingsWindow") then
		pcall(Artemis.SettingsMenu.RefreshUI)
	end
end

function AL.ClearPinnedLore()
	AL.PinnedLore = nil
	if DoesWindowNameExist(AL.LoreWindowName) and WindowGetShowing(AL.LoreWindowName) then
		AL.RefreshLoreUI()
	end
	if Artemis.SettingsMenu and Artemis.SettingsMenu.RefreshUI and DoesWindowNameExist("SettingsWindow") and WindowGetShowing("SettingsWindow") then
		pcall(Artemis.SettingsMenu.RefreshUI)
	end
end

function AL.RequestAnimalLoreSkill(mobileId)
	AL.EnsurePlayerSkillsRegistered()
	local mid = tonumber(mobileId) or 0
	if mid > 0 then
		AL.RecordCandidateMobile(mid)
		local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		AL._PendingSkillTargetId = mid
		AL._PendingSkillTargetExpire = now + 2.5
	else
		AL._PendingSkillTargetId = 0
		AL._PendingSkillTargetExpire = 0
	end
	if UserActionUseSkill then
		pcall(UserActionUseSkill, AL._LoreServerId or 2)
	end
end

function AL.ReopenLastLoreWindow()
	local data, rawWin = GetRawGumpEntry(AL.GUMP_ANIMAL_LORE)
	if rawWin then
		AL.LoreSessionStandard = (AL.GetLoreDisplayMode() == "standard")
		AL.SyncLoreWindowVisibility(false)
		return
	end
	if AL.CurrentLore then
		AL.EnsureLoreWindowCreated()
		local firstShow = not WindowGetShowing(AL.LoreWindowName)
		WindowSetShowing(AL.LoreWindowName, true)
		AL.ApplyWindowScaleTo(AL.LoreWindowName, AL.LORE_W, AL.LORE_H, firstShow)
		AL.RefreshLoreUI()
	end
end

local function FormatDiffBadge(curVal, pinVal, decimals)
	if curVal == nil or pinVal == nil then
		return "", nil
	end
	local diff = (tonumber(curVal) or 0) - (tonumber(pinVal) or 0)
	if math.abs(diff) < 0.05 then
		return "(±0)", { r = 136, g = 148, b = 166 }
	end
	local fmt = decimals and "%+.1f" or "%+d"
	if diff > 0 then
		return "(" .. string.format(fmt, diff) .. ")", { r = 74, g = 222, b = 128 }
	else
		return "(" .. string.format(fmt, diff) .. ")", { r = 248, g = 113, b = 113 }
	end
end

local function ResolveRarityColor(tier)
	if tier == "Ultra Rare" or tier == "Special" then
		return { r = 250, g = 204, b = 21 }
	elseif tier == "Rare" then
		return { r = 56, g = 189, b = 248 }
	elseif tier == "Uncommon" then
		return { r = 74, g = 222, b = 128 }
	end
	return { r = 186, g = 198, b = 214 }
end

----------------------------------------------------------------
-- 8. ArtemisAnimalLoreWindow (1-Screen Dashboard UI)
----------------------------------------------------------------
local CORE_STAT_ROWS = {
	{ id = "hits", label = "HP (ヒットポイント)", curKey = "hitsCur", maxKey = "hitsMax", pinKey = "hitsMax", wildKey = "hits", barCol = { r = 220, g = 52,  b = 52,  a = 0.90 } },
	{ id = "stam", label = "スタミナ (Stamina)",  curKey = "stamCur", maxKey = "stamMax", pinKey = "stamMax", wildKey = "stam", barCol = { r = 234, g = 179, b = 28,  a = 0.90 } },
	{ id = "mana", label = "マナ (Mana)",         curKey = "manaCur", maxKey = "manaMax", pinKey = "manaMax", wildKey = "mana", barCol = { r = 56,  g = 142, b = 248, a = 0.90 } },
	{ id = "str",  label = "STR (筋力)",          curKey = "str",     maxKey = nil,       pinKey = "str",     wildKey = "str",  barCol = { r = 196, g = 98,  b = 64,  a = 0.88 } },
	{ id = "dex",  label = "DEX (敏捷)",          curKey = "dex",     maxKey = nil,       pinKey = "dex",     wildKey = "dex",  barCol = { r = 68,  g = 192, b = 118, a = 0.88 } },
	{ id = "int",  label = "INT (知力)",          curKey = "int",     maxKey = nil,       pinKey = "int",     wildKey = "int",  barCol = { r = 96,  g = 165, b = 250, a = 0.88 } },
}

local RESIST_ROWS = {
	{ id = "phys", label = "物理 (Physical)",   key = "resPhys", wildKey = "phys", col = { r = 172, g = 182, b = 198, a = 0.94 } },
	{ id = "fire", label = "炎 (Fire)",         key = "resFire", wildKey = "fire", col = { r = 244, g = 92,  b = 52,  a = 0.94 } },
	{ id = "cold", label = "冷気 (Cold)",       key = "resCold", wildKey = "cold", col = { r = 56,  g = 189, b = 248, a = 0.94 } },
	{ id = "pois", label = "毒 (Poison)",       key = "resPois", wildKey = "pois", col = { r = 52,  g = 211, b = 102, a = 0.94 } },
	{ id = "ener", label = "エネルギー (Ener)", key = "resEner", wildKey = "ener", col = { r = 192, g = 112, b = 252, a = 0.94 } },
}

local function IsTargetWindowUsingMonsterPortraitForOther(mobId)
	if not TargetWindow or not TargetWindow.HasTarget then
		return false
	end
	local tWin = TargetWindow.WindowName or "TargetWindow"
	if DoesWindowNameExist and WindowGetShowing and (not DoesWindowNameExist(tWin) or not WindowGetShowing(tWin)) then
		return false
	end
	local tId = tonumber(TargetWindow.TargetId) or 0
	if tId <= 0 or tId == mobId then
		return false
	end
	if TargetWindow.LastUsingPaperdollTex == true then
		return false
	end
	if TargetWindow.TargetType == TargetWindow.OBJECT_TYPE then
		return false
	end
	return true
end

function AL.ReleasePortrait()
	AL._PortraitRetryTicks = 0
	if AL._PortraitActiveId ~= 0 then
		AL._PortraitActiveId = 0
		if TargetWindow and TargetWindow.HasTarget and (tonumber(TargetWindow.TargetId) or 0) > 0 and TargetWindow.UpdatePortraitOrIcon then
			local tWin = TargetWindow.WindowName or "TargetWindow"
			if not DoesWindowNameExist or not WindowGetShowing or (DoesWindowNameExist(tWin) and WindowGetShowing(tWin)) then
				pcall(TargetWindow.UpdatePortraitOrIcon, TargetWindow.TargetId, TargetWindow.TargetType)
				return
			end
		end
		if UpdatePortrait then
			pcall(UpdatePortrait, AL.PORTRAIT_TEX, false, 0)
		end
	end
end

function AL.CloseSpeciesPicker()
	local pWin = AL.SpeciesPickerWindowName
	if pWin and DoesWindowNameExist(pWin) then
		WindowSetShowing(pWin, false)
	end
end

function AL.CloseLoreWindow()
	AL.CloseSpeciesPicker()
	local win = AL.LoreWindowName
	if DoesWindowNameExist(win) then
		if Artemis.UI and Artemis.UI.SaveWindowPos then
			Artemis.UI.SaveWindowPos(win)
		end
		WindowSetShowing(win, false)
	end
	AL.ReleasePortrait()
end

function AL.SwitchLoreToStandard()
	AL.LoreSessionStandard = true
	AL.CloseLoreWindow()
	local _, rawWin = GetRawGumpEntry(AL.GUMP_ANIMAL_LORE)
	if rawWin then
		ShowRawGumpInFront(AL.GUMP_ANIMAL_LORE, rawWin)
	end
end

function AL.SwitchLoreToArtemis()
	AL.LoreSessionStandard = false
	local data, rawWin = GetRawGumpEntry(AL.GUMP_ANIMAL_LORE)
	if rawWin then
		HideRawGump(AL.GUMP_ANIMAL_LORE, rawWin)
		AL.ParseAnimalLoreGump(data)
	end
	if AL.CurrentLore then
		AL.EnsureLoreWindowCreated()
		WindowSetShowing(AL.LoreWindowName, true)
		AL.ApplyWindowScaleTo(AL.LoreWindowName, AL.LORE_W, AL.LORE_H, true)
		AL.RefreshLoreUI()
	end
end

function AL.SyncLoreWindowVisibility(reposition)
	local data, rawWin = GetRawGumpEntry(AL.GUMP_ANIMAL_LORE)
	if not rawWin then
		return
	end
	if AL.LoreSessionStandard or AL.GetLoreDisplayMode() == "standard" then
		AL.CloseLoreWindow()
		ShowRawGumpInFront(AL.GUMP_ANIMAL_LORE, rawWin)
	else
		HideRawGump(AL.GUMP_ANIMAL_LORE, rawWin)
		AL.ParseAnimalLoreGump(data)
		AL.EnsureLoreWindowCreated()
		WindowSetShowing(AL.LoreWindowName, true)
		AL.ApplyWindowScaleTo(AL.LoreWindowName, AL.LORE_W, AL.LORE_H, reposition == true)
		AL.RefreshLoreUI()
	end
end

function AL.EnsureLoreWindowCreated()
	local win = AL.LoreWindowName
	if DoesWindowNameExist(win) then
		return
	end
	local UI = Artemis.UI
	if not UI then
		return
	end
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	UI.CreateWindow({
		name     = win,
		width    = AL.LORE_W,
		height   = AL.LORE_H,
		point    = "center",
		x        = 0,
		y        = 0,
		visible  = false,
		movable  = true,
		savePos  = true,
		onHidden = function()
			AL.CloseSpeciesPicker()
			AL.ReleasePortrait()
		end,
		onRClick = function()
			AL.CloseLoreWindow()
		end,
	})

	-- Top Header Bar (y = 7..31)
	UI.CreateLabel(win, win .. "Title", {
		text      = "動物学・個体厳選ダッシュボード",
		x         = 14,
		y         = 9,
		width     = 264,
		height    = 22,
		fontScale = 0.84,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	local scX = 336
	for idx, scVal in ipairs(AL.SCALE_CHOICES) do
		local pct = math.floor(scVal * 100 + 0.5)
		local scCopy = scVal
		UI.CreateButton(win, win .. "BtnScale" .. idx, {
			text      = string.format("%d%%", pct),
			x         = scX,
			y         = 6,
			width     = (pct >= 100) and 44 or 38,
			height    = 22,
			fontScale = 0.74,
			style     = "default",
			tooltip   = string.format("動物学・強化プランナーの表示サイズを %d%% に切り替えます", pct),
			onClick   = function()
				AL.SetWindowScale(scCopy)
			end,
		})
		scX = scX + ((pct >= 100) and 47 or 41)
	end

	UI.CreateButton(win, win .. "BtnPin", {
		text      = "◆ ピン留め",
		x         = 518,
		y         = 6,
		width     = 132,
		height    = 22,
		fontScale = 0.75,
		style     = "default",
		tooltip   = "現在表示している個体を比較基準としてピン留めします。\n次の個体をロアした際、全ステータス・抵抗の増減（+ / -）を並列表示します。",
		onClick   = function()
			AL.TogglePinCurrentLore()
		end,
	})

	UI.CreateButton(win, win .. "BtnStdSwitch", {
		text      = "標準ガンプへ切替",
		x         = 656,
		y         = 6,
		width     = 176,
		height    = 22,
		fontScale = 0.75,
		style     = "warning",
		tooltip   = "サーバー通信ゼロ（0ms）でオリジナルの動物学ガンプ（Gump 475）へ即座に切り替えます。",
		onClick   = function()
			AL.SwitchLoreToStandard()
		end,
	})

	UI.CreateButton(win, win .. "BtnClose", {
		text    = "X",
		x       = AL.LORE_W - 40,
		y       = 6,
		width   = 26,
		height  = 22,
		style   = "danger",
		tooltip = "ウィンドウを閉じます（右クリックでも閉じられます）",
		onClick = function()
			AL.CloseLoreWindow()
		end,
	})

	UI.CreateDivider(win, win .. "HdrDiv", {
		x = 12, y = 33, width = AL.LORE_W - 24, height = 1,
	})

	-- Identity & Appearance Selection Header Card (y = 38..134, h = 96)
	UI.CreateCard(win, win .. "IdentCard", {
		x = 12, y = 38, width = AL.LORE_W - 24, height = 96,
	})

	-- Portrait Frame (64x64) + RGB Color Swatch Chip (64x18)
	UI.CreateCard(win, win .. "PortraitBox", {
		x      = 20,
		y      = 44,
		width  = 64,
		height = 64,
		bg     = { r = 8, g = 11, b = 16, a = 0.96 },
		border = { r = 82, g = 100, b = 126, a = 0.95 },
	})
	CreateWindowFromTemplate(win .. "Portrait3D", "ArtemisItemSpriteTemplate", win)
	WindowSetDimensions(win .. "Portrait3D", 56, 56)
	WindowClearAnchors(win .. "Portrait3D")
	WindowAddAnchor(win .. "Portrait3D", "center", win .. "PortraitBox", "center", 0, 0)
	WindowSetShowing(win .. "Portrait3D", false)

	CreateWindowFromTemplate(win .. "PortraitSprite", "ArtemisItemSpriteTemplate", win)
	WindowSetDimensions(win .. "PortraitSprite", 52, 52)
	WindowClearAnchors(win .. "PortraitSprite")
	WindowAddAnchor(win .. "PortraitSprite", "center", win .. "PortraitBox", "center", 0, 0)
	WindowSetShowing(win .. "PortraitSprite", false)

	UI.CreateCard(win, win .. "SwatchChip", {
		x      = 20,
		y      = 111,
		width  = 64,
		height = 18,
		bg     = { r = 152, g = 162, b = 178, a = 1.0 },
		border = { r = 226, g = 232, b = 240, a = 0.95 },
	})
	UI.CreateLabel(win, win .. "SwatchLbl", {
		text      = "RGB",
		x         = 20,
		y         = 112,
		width     = 64,
		height    = 16,
		align     = "center",
		fontScale = 0.65,
		wordWrap  = false,
		color     = { r = 14, g = 18, b = 24 },
	})

	-- Official Confirmed Raw Appearance Data (Top Half of Header)
	UI.CreateLabel(win, win .. "PetName", {
		text      = "---",
		x         = 96,
		y         = 44,
		width     = 410,
		height    = 22,
		fontScale = 0.88,
		wordWrap  = false,
		color     = theme.TextPrimary or { r = 244, g = 247, b = 250 },
	})

	UI.CreateLabel(win, win .. "SlotsBadge", {
		text      = "スロット: -- / 5",
		x         = 512,
		y         = 45,
		width     = 148,
		height    = 20,
		fontScale = 0.78,
		wordWrap  = false,
		color     = { r = 125, g = 211, b = 252 },
	})

	UI.CreateLabel(win, win .. "PinStatusLbl", {
		text      = "",
		x         = 664,
		y         = 45,
		width     = 196,
		height    = 20,
		align     = "right",
		fontScale = 0.72,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})

	UI.CreateLabel(win, win .. "OfficialVisualLbl", {
		text      = "区分: ---",
		x         = 96,
		y         = 66,
		width     = 536,
		height    = 20,
		fontScale = 0.76,
		wordWrap  = false,
		color     = { r = 226, g = 232, b = 240 },
	})

	UI.CreateLabel(win, win .. "SpecialHueBadge", {
		text      = "",
		x         = 636,
		y         = 66,
		width     = 224,
		height    = 20,
		align     = "right",
		fontScale = 0.74,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})

	UI.CreateButton(win, win .. "BtnSelectSpecies", {
		text      = "種族を選択 ▼",
		x         = 636,
		y         = 63,
		width     = 224,
		height    = 23,
		fontScale = 0.73,
		style     = "primary",
		tooltip   = "親愛化・改名済みペットの元の種族を選択します。\n一度選択するとこのペットごとに自動記憶され、UO-CAHの初期上限・スポーン強度(%)を表示します。\n（※野生生物には表示されません）",
		onClick   = function()
			AL.ToggleSpeciesPicker()
		end,
	})
	WindowSetShowing(win .. "BtnSelectSpecies", false)

	-- UO-CAH Reference Sub-Banner (Bottom Half of Header: y = 90..129)
	UI.CreateCard(win, win .. "CAHStripCard", {
		x      = 94,
		y      = 90,
		width  = AL.LORE_W - 114,
		height = 39,
		bg     = { r = 14, g = 22, b = 34, a = 0.92 },
		border = { r = 52, g = 76, b = 108, a = 0.88 },
	})

	UI.CreateLabel(win, win .. "CAHLine1", {
		text      = "",
		x         = 102,
		y         = 93,
		width     = 748,
		height    = 18,
		fontScale = 0.73,
		wordWrap  = false,
		color     = { r = 226, g = 232, b = 240 },
	})

	UI.CreateLabel(win, win .. "CAHLine2", {
		text      = "",
		x         = 102,
		y         = 110,
		width     = 548,
		height    = 18,
		fontScale = 0.72,
		wordWrap  = false,
		color     = { r = 148, g = 196, b = 248 },
	})

	UI.CreateLabel(win, win .. "CAHCreditBadge", {
		text      = "[参照: UO-CAH 2026-11時点]",
		x         = 654,
		y         = 109,
		width     = 198,
		height    = 18,
		align     = "right",
		fontScale = 0.68,
		wordWrap  = false,
		color     = { r = 148, g = 163, b = 184 },
	})

	-- ================================================================
	-- 3-Column Pageless Body (y = 140..492, h = 352)
	-- ================================================================
	-- Column 1: Core Stats, Regen & Base Damage (x = 12, w = 282)
	UI.CreateCard(win, win .. "Col1Card", {
		x = 12, y = 140, width = 282, height = 352,
	})
	UI.CreateLabel(win, win .. "Col1Hdr", {
		text      = "■ 基礎ステータス・回復・ダメージ",
		x         = 22,
		y         = 146,
		width     = 262,
		height    = 20,
		fontScale = 0.78,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	for idx, sr in ipairs(CORE_STAT_ROWS) do
		local ry = 170 + (idx - 1) * 34
		local pfx = win .. "Stat" .. idx
		UI.CreateLabel(win, pfx .. "Name", {
			text      = sr.label,
			x         = 22,
			y         = ry,
			width     = 128,
			height    = 18,
			fontScale = 0.73,
			wordWrap  = false,
			color     = theme.TextPrimary,
		})
		UI.CreateLabel(win, pfx .. "Val", {
			text      = "--",
			x         = 148,
			y         = ry,
			width     = 80,
			height    = 18,
			align     = "right",
			fontScale = 0.76,
			wordWrap  = false,
			color     = { r = 244, g = 247, b = 250 },
		})
		UI.CreateLabel(win, pfx .. "Diff", {
			text      = "",
			x         = 230,
			y         = ry,
			width     = 56,
			height    = 18,
			align     = "right",
			fontScale = 0.72,
			wordWrap  = false,
			color     = { r = 74, g = 222, b = 128 },
		})
		UI.CreateGauge(win, pfx .. "Bar", {
			x         = 22,
			y         = ry + 19,
			width     = 176,
			height    = 6,
			bg        = { r = 14, g = 18, b = 26, a = 0.92 },
			border    = { r = 46, g = 58, b = 78, a = 0.85 },
			fillColor = sr.barCol,
			fontScale = 0.55,
		})
		UI.CreateLabel(win, pfx .. "Range", {
			text      = "",
			x         = 200,
			y         = ry + 15,
			width     = 86,
			height    = 15,
			align     = "right",
			fontScale = 0.64,
			wordWrap  = false,
			color     = { r = 140, g = 156, b = 178 },
		})
	end

	UI.CreateDivider(win, win .. "Col1Div", {
		x = 20, y = 376, width = 266, height = 1,
	})

	local SUB_STAT_LABELS = {
		"HP / スタミナ / マナ回復",
		"基礎ダメージ (Base Dmg)",
		"攻撃属性配分",
		"音楽難易度 (Barding)",
	}
	for sIdx = 1, 4 do
		local sy = 382 + (sIdx - 1) * 26
		local spfx = win .. "SubStat" .. sIdx
		UI.CreateLabel(win, spfx .. "Name", {
			text      = SUB_STAT_LABELS[sIdx],
			x         = 22,
			y         = sy,
			width     = 148,
			height    = 18,
			fontScale = 0.71,
			wordWrap  = false,
			color     = theme.TextSecondary or { r = 162, g = 176, b = 196 },
		})
		UI.CreateLabel(win, spfx .. "Val", {
			text      = "--",
			x         = 168,
			y         = sy,
			width     = 118,
			height    = 18,
			align     = "right",
			fontScale = 0.74,
			wordWrap  = false,
			color     = theme.TextPrimary,
		})
	end

	-- Column 2: 5 Resistances + Auto-Sum /365 + Loyalty & Food (x = 300, w = 278)
	UI.CreateCard(win, win .. "Col2Card", {
		x = 300, y = 140, width = 278, height = 352,
	})
	UI.CreateLabel(win, win .. "Col2Hdr", {
		text      = "■ 5属性抵抗 ＆ 訓練上限計算 (/365)",
		x         = 310,
		y         = 146,
		width     = 258,
		height    = 20,
		fontScale = 0.78,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	for rIdx, rr in ipairs(RESIST_ROWS) do
		local ry = 172 + (rIdx - 1) * 38
		local rpfx = win .. "Res" .. rIdx
		UI.CreateLabel(win, rpfx .. "Name", {
			text      = rr.label,
			x         = 310,
			y         = ry,
			width     = 132,
			height    = 18,
			fontScale = 0.74,
			wordWrap  = false,
			color     = rr.col,
		})
		UI.CreateLabel(win, rpfx .. "Val", {
			text      = "--%",
			x         = 442,
			y         = ry,
			width     = 64,
			height    = 18,
			align     = "right",
			fontScale = 0.78,
			wordWrap  = false,
			color     = { r = 244, g = 247, b = 250 },
		})
		UI.CreateLabel(win, rpfx .. "Diff", {
			text      = "",
			x         = 508,
			y         = ry,
			width     = 60,
			height    = 18,
			align     = "right",
			fontScale = 0.73,
			wordWrap  = false,
			color     = { r = 74, g = 222, b = 128 },
		})
		UI.CreateGauge(win, rpfx .. "Bar", {
			x         = 310,
			y         = ry + 20,
			width     = 176,
			height    = 8,
			bg        = { r = 14, g = 18, b = 26, a = 0.94 },
			border    = { r = 48, g = 60, b = 82, a = 0.88 },
			fillColor = rr.col,
			fontScale = 0.55,
		})
		UI.CreateLabel(win, rpfx .. "Range", {
			text      = "",
			x         = 488,
			y         = ry + 16,
			width     = 80,
			height    = 15,
			align     = "right",
			fontScale = 0.64,
			wordWrap  = false,
			color     = { r = 140, g = 156, b = 178 },
		})
	end

	-- 5-Resistance Auto-Sum Highlight Box
	UI.CreateCard(win, win .. "ResSumCard", {
		x      = 308,
		y      = 364,
		width  = 262,
		height = 44,
		bg     = { r = 16, g = 28, b = 42, a = 0.94 },
		border = { r = 56, g = 189, b = 248, a = 0.92 },
	})
	UI.CreateLabel(win, win .. "ResSumMain", {
		text      = "5属性抵抗合計: --- / 365",
		x         = 316,
		y         = 368,
		width     = 246,
		height    = 20,
		fontScale = 0.80,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})
	UI.CreateLabel(win, win .. "ResSumSub", {
		text      = "訓練上限まで残り: --",
		x         = 316,
		y         = 388,
		width     = 246,
		height    = 18,
		fontScale = 0.71,
		wordWrap  = false,
		color     = { r = 186, g = 210, b = 236 },
	})

	-- Loyalty & Favorite Food Box
	UI.CreateCard(win, win .. "LoyaltyCard", {
		x      = 308,
		y      = 414,
		width  = 262,
		height = 70,
		bg     = { r = 14, g = 20, b = 30, a = 0.90 },
		border = { r = 48, g = 64, b = 86, a = 0.88 },
	})
	UI.CreateLabel(win, win .. "LoyaltyLine", {
		text      = "忠誠度: --",
		x         = 316,
		y         = 419,
		width     = 246,
		height    = 19,
		fontScale = 0.74,
		wordWrap  = false,
		color     = { r = 134, g = 239, b = 172 },
	})
	UI.CreateLabel(win, win .. "FoodLine", {
		text      = "好物: --",
		x         = 316,
		y         = 440,
		width     = 246,
		height    = 38,
		fontScale = 0.70,
		wordWrap  = true,
		color     = { r = 203, g = 213, b = 225 },
	})

	-- Column 3: Skills (cur / cap) & Learned Abilities (x = 584, w = 284)
	UI.CreateCard(win, win .. "Col3Card", {
		x = 584, y = 140, width = 284, height = 352,
	})
	UI.CreateLabel(win, win .. "Col3Hdr", {
		text      = "■ スキル (現在 / 上限) ＆ 習得能力",
		x         = 594,
		y         = 146,
		width     = 264,
		height    = 20,
		fontScale = 0.78,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	for kIdx = 1, AL.SKILL_SLOTS do
		local ky = 169 + (kIdx - 1) * 20
		local kpfx = win .. "Skill" .. kIdx
		UI.CreateLabel(win, kpfx .. "Name", {
			text      = "",
			x         = 594,
			y         = ky,
			width     = 144,
			height    = 18,
			fontScale = 0.71,
			wordWrap  = false,
			color     = theme.TextPrimary,
		})
		UI.CreateLabel(win, kpfx .. "Val", {
			text      = "",
			x         = 738,
			y         = ky,
			width     = 120,
			height    = 18,
			align     = "right",
			fontScale = 0.72,
			wordWrap  = false,
			color     = { r = 226, g = 232, b = 240 },
		})
	end

	UI.CreateDivider(win, win .. "Col3Div", {
		x = 592, y = 372, width = 268, height = 1,
	})
	UI.CreateLabel(win, win .. "AbilHdr", {
		text      = "■ 習得済み魔法・特別能力・SpM・範囲効果",
		x         = 594,
		y         = 376,
		width     = 264,
		height    = 18,
		fontScale = 0.73,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})
	for aIdx = 1, AL.ABILITY_SLOTS do
		UI.CreateLabel(win, win .. "AbilLine" .. aIdx, {
			text      = "",
			x         = 596,
			y         = 395 + (aIdx - 1) * 15,
			width     = 262,
			height    = 16,
			fontScale = 0.69,
			wordWrap  = false,
			color     = { r = 203, g = 213, b = 225 },
		})
	end

	-- ================================================================
	-- Bottom Pet Training Action Footer (y = 498..544, h = 46)
	-- ================================================================
	UI.CreateCard(win, win .. "FooterCard", {
		x = 12, y = 498, width = AL.LORE_W - 24, height = 46,
	})
	UI.CreateLabel(win, win .. "TrainStatusLbl", {
		text      = "ペット訓練ステータス: ---",
		x         = 24,
		y         = 503,
		width     = 380,
		height    = 18,
		fontScale = 0.76,
		wordWrap  = false,
		color     = theme.TextPrimary,
	})
	UI.CreateGauge(win, win .. "TrainFooterBar", {
		x         = 24,
		y         = 524,
		width     = 376,
		height    = 12,
		bg        = { r = 14, g = 18, b = 26, a = 0.94 },
		border    = { r = 56, g = 74, b = 98, a = 0.90 },
		fillColor = { r = 38, g = 186, b = 232, a = 0.95 },
		fontScale = 0.65,
	})

	UI.CreateButton(win, win .. "BtnRelore", {
		text      = "動物学を再使用",
		x         = 416,
		y         = 508,
		width     = 146,
		height    = 26,
		fontScale = 0.75,
		style     = "default",
		tooltip   = "動物学（Animal Lore）スキルを発動して対象カーソルを出します。",
		onClick   = function()
			if UserActionUseSkill then
				pcall(UserActionUseSkill, AL._LoreServerId or 2)
			end
		end,
	})

	UI.CreateButton(win, win .. "BtnTrainAction", {
		text      = "ペット訓練",
		x         = 570,
		y         = 508,
		width     = 286,
		height    = 26,
		fontScale = 0.78,
		style     = "primary",
		onClick   = function()
			AL.OnLoreTrainFooterAction()
		end,
	})
end

function AL.OnLoreTrainFooterAction()
	local m = AL.CurrentLore
	if not m or not m.rawWin or not DoesWindowNameExist(m.rawWin) then
		return
	end
	if m.mobileId and m.mobileId > 0 then
		AL.LastTrainingPetId = m.mobileId
	end
	if m.trainMode == "untrained" and m.beginTrainBtnWin then
		PressRawButtonByWin(m.rawWin, m.beginTrainBtnWin)
	elseif m.trainMode == "ready" and m.optionsBtnWin then
		AL.TrainSessionStandard = (AL.GetTrainingDisplayMode() == "standard")
		PressRawButtonByWin(m.rawWin, m.optionsBtnWin)
	elseif m.trainMode == "training" and m.progressBtnWin then
		PressRawButtonByWin(m.rawWin, m.progressBtnWin)
	end
end

----------------------------------------------------------------
-- 8b. Tamed / Renamed Pet Species Picker Popup (Hidden on Wild!)
--     Full Tamable Catalog (~122 species) + Category Filter + Pagination
--     Uses a fixed 28-button pool (SpBtn1..28) for zero dynamic window churn.
----------------------------------------------------------------
function AL.StepSpeciesPickerPage(deltaPages)
	local pWin = AL.SpeciesPickerWindowName
	if not DoesWindowNameExist(pWin) or not WindowGetShowing(pWin) then
		return
	end
	local CAH = Artemis.PetLoreCAH
	if not CAH then
		return
	end
	local list = (CAH.GetSelectableSpeciesList and CAH.GetSelectableSpeciesList(AL.PickerCategory)) or CAH.SelectableSpecies or {}
	local perPage = AL.PICKER_SLOTS or 28
	local totalPages = math.max(1, math.ceil(#list / perPage))
	local nextPage = (tonumber(AL.PickerPage) or 1) + (tonumber(deltaPages) or 0)
	if nextPage < 1 then
		nextPage = 1
	elseif nextPage > totalPages then
		nextPage = totalPages
	end
	if nextPage ~= AL.PickerPage then
		AL.PickerPage = nextPage
		AL.RefreshSpeciesPickerUI()
	end
end

function AL.SetSpeciesPickerCategory(catKey)
	catKey = (type(catKey) == "string" and catKey ~= "") and catKey or "all"
	AL.PickerCategory = catKey
	AL.PickerPage = 1
	AL.RefreshSpeciesPickerUI()
end

function AL.EnsureSpeciesPickerCreated()
	local pWin = AL.SpeciesPickerWindowName
	if DoesWindowNameExist(pWin) then
		return
	end
	local UI = Artemis.UI
	local CAH = Artemis.PetLoreCAH
	if not UI or not CAH then
		return
	end
	if CAH.EnsureCatalogMerged then
		CAH.EnsureCatalogMerged()
	end
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	UI.CreateWindow({
		name    = pWin,
		width   = AL.PICKER_W,
		height  = AL.PICKER_H,
		point   = "center",
		x       = 0,
		y       = 0,
		visible = false,
		movable = true,
		savePos = false,
		onRClick = function()
			AL.CloseSpeciesPicker()
		end,
		onMouseWheel = function(_, _, _, delta)
			local d = tonumber(delta) or 0
			if d < 0 then
				AL.StepSpeciesPickerPage(1)
			elseif d > 0 then
				AL.StepSpeciesPickerPage(-1)
			end
		end,
	})
	if WindowSetLayer and Window and Window.Layers and Window.Layers.POPUP then
		pcall(WindowSetLayer, pWin, Window.Layers.POPUP)
	end

	UI.CreateLabel(pWin, pWin .. "Title", {
		text      = "テイム済み・改名後ペットの元種族を選択（UO-CAH ＆ 標準DB 全テイム可能種）",
		x         = 14,
		y         = 9,
		width     = 512,
		height    = 20,
		fontScale = 0.78,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	UI.CreateButton(pWin, pWin .. "BtnAuto", {
		text      = "自動判定に戻す",
		x         = 534,
		y         = 6,
		width     = 166,
		height    = 22,
		fontScale = 0.73,
		style     = "warning",
		tooltip   = "このペットの手動種族指定を解除し、名前からの自動判定に戻します。",
		onClick   = function()
			AL.SelectSpeciesForCurrentLore(nil)
		end,
	})

	UI.CreateButton(pWin, pWin .. "BtnClose", {
		text    = "X",
		x       = AL.PICKER_W - 40,
		y       = 6,
		width   = 26,
		height  = 22,
		style   = "danger",
		tooltip = "種族選択パレットを閉じます（右クリックでも閉じられます）",
		onClick = function()
			AL.CloseSpeciesPicker()
		end,
	})

	UI.CreateDivider(pWin, pWin .. "HdrDiv", {
		x = 12, y = 32, width = AL.PICKER_W - 24, height = 1,
	})

	-- Category Filter Tabs (Row 2: 5 tabs across 720px)
	local cats = CAH.SpeciesCategories or {
		{ key = "all",    label = "すべて" },
		{ key = "dragon", label = "主力・竜系" },
		{ key = "mount",  label = "騎乗・幻獣" },
		{ key = "insect", label = "虫・恐竜・特殊" },
		{ key = "animal", label = "動物・鳥・一般" },
	}
	for cIdx = 1, #cats do
		local catDef = cats[cIdx]
		local cKeyCopy = catDef.key
		UI.CreateButton(pWin, pWin .. "CatBtn" .. cIdx, {
			text      = catDef.label,
			x         = 14 + (cIdx - 1) * 145,
			y         = 37,
			width     = 140,
			height    = 22,
			fontScale = 0.70,
			style     = (cKeyCopy == "all") and "primary" or "default",
			tooltip   = "種族カテゴリ「" .. tostring(catDef.label) .. "」で絞り込みます。",
			onClick   = function()
				AL.SetSpeciesPickerCategory(cKeyCopy)
			end,
		})
	end

	-- Reusable 28-Slot Species Button Pool (4 cols x 7 rows)
	local cols = 4
	local colPitch = 181
	local rowPitch = 38
	local totalSlots = AL.PICKER_SLOTS or 28
	for slotIdx = 1, totalSlots do
		local sCopy = slotIdx
		local colIdx = (slotIdx - 1) % cols
		local rowIdx = math.floor((slotIdx - 1) / cols)
		local bx = 14 + colIdx * colPitch
		local by = 65 + rowIdx * rowPitch
		UI.CreateButton(pWin, pWin .. "SpBtn" .. slotIdx, {
			text      = "--",
			x         = bx,
			y         = by,
			width     = 177,
			height    = 33,
			fontScale = 0.72,
			style     = "default",
			tooltip   = "",
			onClick   = function()
				local chosenKey = AL._PickerVisibleKeys[sCopy]
				if chosenKey and chosenKey ~= "" then
					AL.SelectSpeciesForCurrentLore(chosenKey)
				end
			end,
		})
	end

	-- Pagination Footer (Row 4)
	UI.CreateDivider(pWin, pWin .. "FtrDiv", {
		x = 12, y = 335, width = AL.PICKER_W - 24, height = 1,
	})

	UI.CreateCard(pWin, pWin .. "FtrCard", {
		x      = 14,
		y      = 341,
		width  = AL.PICKER_W - 28,
		height = 48,
	})

	UI.CreateLabel(pWin, pWin .. "PageInfo", {
		text      = "表示: 1〜28 / 全--種 （ページ 1 / 1）",
		x         = 24,
		y         = 347,
		width     = 342,
		height    = 18,
		fontScale = 0.73,
		wordWrap  = false,
		color     = { r = 224, g = 238, b = 255 },
	})

	UI.CreateLabel(pWin, pWin .. "SubNote", {
		text      = "※マウスホイールでもページ送り可・一度選ぶとペットごとに自動記憶",
		x         = 24,
		y         = 367,
		width     = 342,
		height    = 16,
		fontScale = 0.65,
		wordWrap  = false,
		color     = { r = 164, g = 192, b = 222 },
	})

	UI.CreateButton(pWin, pWin .. "BtnPrevPage", {
		text      = "◀ 前へ",
		x         = 374,
		y         = 352,
		width     = 76,
		height    = 26,
		fontScale = 0.72,
		style     = "default",
		tooltip   = "前のページを表示します（マウスホイール上回転でも移動できます）",
		onClick   = function()
			AL.StepSpeciesPickerPage(-1)
		end,
	})

	local maxPills = AL.PICKER_MAX_PILLS or 7
	for pIdx = 1, maxPills do
		local pCopy = pIdx
		UI.CreateButton(pWin, pWin .. "PagePill" .. pIdx, {
			text      = tostring(pIdx),
			x         = 456 + (pIdx - 1) * 27,
			y         = 352,
			width     = 24,
			height    = 26,
			fontScale = 0.71,
			style     = "default",
			tooltip   = "指定ページへ直接切り替えます",
			onClick   = function()
				local targetPage = tonumber(AL._PickerPageValues[pCopy])
				if targetPage and targetPage ~= AL.PickerPage then
					AL.PickerPage = targetPage
					AL.RefreshSpeciesPickerUI()
				end
			end,
		})
	end

	UI.CreateButton(pWin, pWin .. "BtnNextPage", {
		text      = "次へ ▶",
		x         = 650,
		y         = 352,
		width     = 76,
		height    = 26,
		fontScale = 0.72,
		style     = "default",
		tooltip   = "次のページを表示します（マウスホイール下回転でも移動できます）",
		onClick   = function()
			AL.StepSpeciesPickerPage(1)
		end,
	})
end

function AL.RefreshSpeciesPickerUI()
	local pWin = AL.SpeciesPickerWindowName
	if not DoesWindowNameExist(pWin) then
		return
	end
	local UI = Artemis.UI
	local CAH = Artemis.PetLoreCAH
	local m = AL.CurrentLore
	if not UI or not CAH then
		return
	end
	if CAH.EnsureCatalogMerged then
		CAH.EnsureCatalogMerged()
	end

	local curKey = m and m.speciesKey or nil
	local activeCat = AL.PickerCategory or "all"

	-- 1. Refresh Category Filter Tab Buttons + Live Counts
	local cats = CAH.SpeciesCategories or {
		{ key = "all",    label = "すべて" },
		{ key = "dragon", label = "主力・竜系" },
		{ key = "mount",  label = "騎乗・幻獣" },
		{ key = "insect", label = "虫・恐竜・特殊" },
		{ key = "animal", label = "動物・鳥・一般" },
	}
	for cIdx = 1, #cats do
		local catDef = cats[cIdx]
		local cList = (CAH.GetSelectableSpeciesList and CAH.GetSelectableSpeciesList(catDef.key)) or {}
		local cBtn = pWin .. "CatBtn" .. cIdx
		if DoesWindowNameExist(cBtn) then
			local isAct = (catDef.key == activeCat)
			local cLabel = string.format("%s (%d)", tostring(catDef.label), #cList)
			UI.SetButtonStyle(cBtn, isAct and "primary" or "default", cLabel)
		end
	end

	-- 2. Resolve Paginated Slice for Current Category
	local list = (CAH.GetSelectableSpeciesList and CAH.GetSelectableSpeciesList(activeCat)) or CAH.SelectableSpecies or {}
	local totalItems = #list
	local perPage = AL.PICKER_SLOTS or 28
	local totalPages = math.max(1, math.ceil(totalItems / perPage))
	local page = tonumber(AL.PickerPage) or 1
	if page < 1 then page = 1 end
	if page > totalPages then page = totalPages end
	AL.PickerPage = page

	local startIdx = (page - 1) * perPage + 1
	local endIdx = math.min(totalItems, startIdx + perPage - 1)

	-- 3. Populate Fixed 28-Slot Button Pool (Zero Window Creation/Destruction)
	for slotIdx = 1, perPage do
		local listIdx = startIdx + slotIdx - 1
		local bName = pWin .. "SpBtn" .. slotIdx
		if DoesWindowNameExist(bName) then
			local entry = list[listIdx]
			if entry ~= nil then
				local spKey = (type(entry) == "table") and entry.key or tostring(entry)
				AL._PickerVisibleKeys[slotIdx] = spKey
				local shortLbl = ((type(entry) == "table") and (entry.short or entry.label))
					or (CAH.GetSpeciesShortName and CAH.GetSpeciesShortName(spKey))
					or (CAH.GetSpeciesDisplayName and CAH.GetSpeciesDisplayName(spKey))
					or spKey
				local isSel = (curKey ~= nil and curKey == spKey)
				local rawBtnTxt = (isSel and "★ " or "") .. tostring(shortLbl)
				local fitBtnTxt = UI.FitTextToWidth and UI.FitTextToWidth(rawBtnTxt, nil, 0.72, 169) or rawBtnTxt
				WindowSetShowing(bName, true)
				UI.SetButtonStyle(bName, isSel and "success" or "default", fitBtnTxt)
				if UI.Buttons and UI.Buttons[bName] then
					local tip = AL._PickerTooltipCache[spKey]
					if not tip then
						tip = (CAH.BuildSpeciesTooltip and CAH.BuildSpeciesTooltip(spKey)) or tostring(shortLbl)
						AL._PickerTooltipCache[spKey] = tip
					end
					UI.Buttons[bName].tooltip = tip
				end
			else
				AL._PickerVisibleKeys[slotIdx] = nil
				WindowSetShowing(bName, false)
			end
		end
	end

	-- 4. Update Footer Page Info + Prev / Pills / Next Controls
	local infoName = pWin .. "PageInfo"
	if DoesWindowNameExist(infoName) then
		local rangeTxt = (totalItems > 0)
			and string.format("表示: %d〜%d / 全%d種  （ページ %d / %d）", startIdx, endIdx, totalItems, page, totalPages)
			or "該当する種族がありません"
		UI.SetText(infoName, rangeTxt)
	end

	local prevBtn = pWin .. "BtnPrevPage"
	if DoesWindowNameExist(prevBtn) then
		UI.SetButtonStyle(prevBtn, (page > 1) and "primary" or "ghost", "◀ 前へ")
	end
	local nextBtn = pWin .. "BtnNextPage"
	if DoesWindowNameExist(nextBtn) then
		UI.SetButtonStyle(nextBtn, (page < totalPages) and "primary" or "ghost", "次へ ▶")
	end

	local maxPills = AL.PICKER_MAX_PILLS or 7
	local numPills = math.min(totalPages, maxPills)
	local pillStart = 1
	if totalPages > maxPills then
		pillStart = math.max(1, math.min(page - math.floor(maxPills / 2), totalPages - maxPills + 1))
	end
	local pillW = 24
	local pillGap = 4
	local totalPillSpan = numPills * pillW + math.max(0, numPills - 1) * pillGap
	local trackLeft = 454
	local trackWidth = 192
	local basePillX = trackLeft + math.floor((trackWidth - totalPillSpan) / 2)

	for pIdx = 1, maxPills do
		local pillBtn = pWin .. "PagePill" .. pIdx
		if DoesWindowNameExist(pillBtn) then
			if pIdx <= numPills then
				local pVal = pillStart + pIdx - 1
				AL._PickerPageValues[pIdx] = pVal
				local px = basePillX + (pIdx - 1) * (pillW + pillGap)
				UI.Anchor(pillBtn, "topleft", pWin, "topleft", px, 352)
				WindowSetShowing(pillBtn, true)
				UI.SetButtonStyle(pillBtn, (pVal == page) and "active" or "default", tostring(pVal))
			else
				AL._PickerPageValues[pIdx] = nil
				WindowSetShowing(pillBtn, false)
			end
		end
	end
end

function AL.ToggleSpeciesPicker()
	local m = AL.CurrentLore
	-- Strict guard: NEVER open species picker for wild creatures!
	if not m or m.isWild then
		AL.CloseSpeciesPicker()
		return
	end
	local pWin = AL.SpeciesPickerWindowName
	if DoesWindowNameExist(pWin) and WindowGetShowing(pWin) then
		AL.CloseSpeciesPicker()
		return
	end
	AL.EnsureSpeciesPickerCreated()
	if not DoesWindowNameExist(pWin) then
		return
	end

	-- Auto-jump to the page containing the pet's current speciesKey so ★ is immediately visible
	local CAH = Artemis.PetLoreCAH
	if CAH and m.speciesKey and m.speciesKey ~= "" then
		local list = (CAH.GetSelectableSpeciesList and CAH.GetSelectableSpeciesList(AL.PickerCategory or "all")) or {}
		local foundIdx = nil
		for i = 1, #list do
			if list[i] == m.speciesKey then
				foundIdx = i
				break
			end
		end
		if not foundIdx and AL.PickerCategory ~= "all" then
			AL.PickerCategory = "all"
			list = (CAH.GetSelectableSpeciesList and CAH.GetSelectableSpeciesList("all")) or {}
			for i = 1, #list do
				if list[i] == m.speciesKey then
					foundIdx = i
					break
				end
			end
		end
		if foundIdx then
			AL.PickerPage = math.floor((foundIdx - 1) / (AL.PICKER_SLOTS or 28)) + 1
		end
	end

	WindowSetShowing(pWin, true)
	AL.ApplyWindowScaleTo(pWin, AL.PICKER_W, AL.PICKER_H, false)
	if Artemis.UI and Artemis.UI.Anchor and DoesWindowNameExist(AL.LoreWindowName) then
		Artemis.UI.Anchor(pWin, "center", AL.LoreWindowName, "center", 0, 6)
	end
	AL.RefreshSpeciesPickerUI()
end

function AL.SelectSpeciesForCurrentLore(speciesKey)
	local m = AL.CurrentLore
	if not m or m.isWild then
		AL.CloseSpeciesPicker()
		return
	end
	AL.SetPetSpeciesOverride(m.mobileId, m.name, speciesKey)
	AL.PopulateAppearanceFromMobile(m)
	AL.CloseSpeciesPicker()
	if DoesWindowNameExist(AL.LoreWindowName) and WindowGetShowing(AL.LoreWindowName) then
		AL.RefreshLoreUI()
	end
end

function AL.BindLorePortraitOrIcon(win, model, isRetryTick)
	local p3dWin = win .. "Portrait3D"
	local sprWin = win .. "PortraitSprite"
	if not DoesWindowNameExist(p3dWin) or not DoesWindowNameExist(sprWin) then
		return
	end
	local effScale = AL.GetEffectiveWindowScale(AL.LORE_W, AL.LORE_H, AL.GetWindowScale())
	local mobId = tonumber(model and model.mobileId) or 0

	if mobId > 0 and UpdatePortrait and not IsTargetWindowUsingMonsterPortraitForOther(mobId) then
		local prevId = AL._PortraitActiveId
		pcall(UpdatePortrait, AL.PORTRAIT_TEX, true, mobId)
		AL._PortraitActiveId = mobId
		if not isRetryTick and prevId ~= mobId then
			AL._PortraitRetryTicks = 2
		end
		if model then
			model.usingLive3D = true
		end
		local sc = 56.0 / 58.0
		WindowSetDimensions(p3dWin, 56, 56)
		DynamicImageSetTextureDimensions(p3dWin, 56, 56)
		DynamicImageSetTextureScale(p3dWin, sc)
		DynamicImageSetTexture(p3dWin, AL.PORTRAIT_TEX, 3, 3)
		DynamicImageSetTextureScale(p3dWin, sc)
		WindowSetTintColor(p3dWin, 255, 255, 255)
		WindowSetAlpha(p3dWin, 1.0)
		WindowSetScale(p3dWin, effScale)
		WindowSetShowing(sprWin, false)
		WindowSetShowing(p3dWin, true)
		return
	end

	AL.ReleasePortrait()
	WindowSetShowing(p3dWin, false)
	if model then
		model.usingLive3D = false
	end

	local CAH = Artemis.PetLoreCAH
	local bId = tonumber(model and model.bodyId) or 0
	local tileId = 0
	if bId > 0 and CreaturesDB and type(CreaturesDB[bId]) == "table" and tonumber(CreaturesDB[bId].tileart) and tonumber(CreaturesDB[bId].tileart) > 0 then
		tileId = tonumber(CreaturesDB[bId].tileart)
	elseif CAH and model and model.speciesKey and CAH.SpeciesTileArt[model.speciesKey] then
		tileId = tonumber(CAH.SpeciesTileArt[model.speciesKey]) or 8413
	else
		tileId = 8413
	end

	if EquipmentData and EquipmentData.UpdateItemIcon then
		local scratch = AL._IconScratch
		scratch.objectType = tileId
		scratch.hueId      = tonumber(model and model.hueId) or 0
		scratch.quantity   = 1
		scratch.iconName   = nil
		scratch.iconScale  = nil
		scratch.newWidth   = 52
		scratch.newHeight  = 52
		local sw = model and model.swatchRGB
		if model and model.isSpecialHue and sw and ((tonumber(sw.r) or 0) > 0 or (tonumber(sw.g) or 0) > 0 or (tonumber(sw.b) or 0) > 0) then
			scratch.hue = { r = sw.r, g = sw.g, b = sw.b }
		else
			scratch.hue = nil
		end
		pcall(EquipmentData.UpdateItemIcon, sprWin, scratch)
		WindowSetScale(sprWin, effScale)
		WindowSetShowing(sprWin, true)
	end
end

function AL.RefreshLoreUI()
	local win = AL.LoreWindowName
	if not DoesWindowNameExist(win) then
		return
	end
	local UI = Artemis.UI
	local m = AL.CurrentLore
	if not UI or not m then
		return
	end
	local pin = AL.PinnedLore
	local showCAH = AL.GetShowCAHData()
	local CAH = Artemis.PetLoreCAH

	-- Strict Wild Creature Guard: NEVER leave species picker open or show species button on wild creatures!
	if m.isWild or not showCAH then
		AL.CloseSpeciesPicker()
	end

	-- Scale buttons active state
	local curSc = AL.GetWindowScale()
	for idx, scVal in ipairs(AL.SCALE_CHOICES) do
		UI.SetButtonStyle(win .. "BtnScale" .. idx, (math.abs(curSc - scVal) < 0.01) and "primary" or "default", string.format("%d%%", math.floor(scVal * 100 + 0.5)))
	end

	-- Pin button & Pin baseline banner
	if pin then
		UI.SetButtonStyle(win .. "BtnPin", "success", "★ ピン解除")
		UI.SetText(win .. "PinStatusLbl", "比較基準: " .. tostring(pin.name or "---"), { r = 134, g = 239, b = 172 })
	else
		UI.SetButtonStyle(win .. "BtnPin", "default", "◆ ピン留め")
		UI.SetText(win .. "PinStatusLbl", "基準ピン留め: なし", { r = 136, g = 148, b = 166 })
	end

	-- Portrait & Live 3D / Swatch Status Chip (Rule 5 Zero-Guard; zero misleading fake "Hue #0")
	AL.BindLorePortraitOrIcon(win, m, false)
	if m.isSpecialHue then
		local sw = m.swatchRGB or { r = 255, g = 255, b = 255 }
		local sr = tonumber(sw.r) or 255
		local sg = tonumber(sw.g) or 255
		local sb = tonumber(sw.b) or 255
		if sr <= 0 and sg <= 0 and sb <= 0 then
			sr, sg, sb = 255, 255, 255
		end
		UI.ApplyStyle(win .. "SwatchChipBG", { r = sr, g = sg, b = sb, a = 1.0 })
		local lum = sr * 0.299 + sg * 0.587 + sb * 0.114
		local swTextCol = (lum > 140) and { r = 12, g = 16, b = 22 } or { r = 248, g = 250, b = 252 }
		UI.SetText(win .. "SwatchLbl", "#" .. tostring(m.hueId), swTextCol)
	elseif m.usingLive3D then
		UI.ApplyStyle(win .. "SwatchChipBG", { r = 20, g = 58, b = 88, a = 0.96 })
		UI.SetText(win .. "SwatchLbl", "3D実物", { r = 125, g = 211, b = 252 })
	else
		UI.ApplyStyle(win .. "SwatchChipBG", { r = 30, g = 38, b = 52, a = 0.95 })
		UI.SetText(win .. "SwatchLbl", "アイコン", { r = 186, g = 198, b = 214 })
	end
	if UI.SetCardTooltip then
		UI.SetCardTooltip(
			win .. "SwatchChip",
			m.usingLive3D
				and "【実物3Dポートレート表示中】\nクライアント上の対象個体（実際の体色・模様・体型）をそのまま3D描画しています。"
				or "【種族アイコン表示中】\n対象個体が画面外または未特定のため、種族別の代替アイコンを表示しています。"
		)
	end

	-- Official Identity Fields
	UI.SetText(win .. "PetName", (m.name ~= "" and m.name or "名称不明"), { r = 244, g = 247, b = 250 })
	local slCurStr = m.slotsCur and tostring(m.slotsCur) or "?"
	local slMaxStr = tostring(m.slotsMax or 5)
	UI.SetText(win .. "SlotsBadge", string.format("スロット: %s / %s", slCurStr, slMaxStr), { r = 125, g = 211, b = 252 })

	local spFull = m.speciesDisplayName
	local tameReqVal = m.minTameReq or (m.cahWildRanges and m.cahWildRanges.minTaming) or nil
	local tameReqPiece = tameReqVal and string.format("  |  要テイム: %.1f", tonumber(tameReqVal) or 0) or ""

	if m.isWild then
		-- Wild creature: NEVER show species selection button!
		WindowSetShowing(win .. "BtnSelectSpecies", false)
		WindowSetShowing(win .. "SpecialHueBadge", true)
		local wildSpText = spFull or (m.name ~= "" and m.name or "未登録種族")
		UI.SetText(
			win .. "OfficialVisualLbl",
			string.format("区分: 野生個体  |  種族: %s%s", wildSpText, tameReqPiece),
			{ r = 226, g = 232, b = 240 }
		)
		UI.SetText(
			win .. "SpecialHueBadge",
			m.speciesKey and "野生・自動種族判定" or "野生生物",
			m.speciesKey and { r = 134, g = 239, b = 172 } or { r = 148, g = 163, b = 184 }
		)
	else
		-- Tamed / Bonded pet: Show [種族を選択 ▼] / [種族: XXX ▼] button when UO-CAH display is ON
		local showBtn = (showCAH == true)
		WindowSetShowing(win .. "BtnSelectSpecies", showBtn)
		WindowSetShowing(win .. "SpecialHueBadge", not showBtn)

		local petSpText = spFull or "未選択（右のボタンから元種族を選択可能）"
		UI.SetText(
			win .. "OfficialVisualLbl",
			string.format("区分: テイム済ペット  |  元種族: %s", petSpText),
			spFull and { r = 226, g = 232, b = 240 } or { r = 250, g = 204, b = 21 }
		)
		if showBtn then
			if m.speciesKey and m.speciesShortName then
				local rawSpBtn = "種族: " .. tostring(m.speciesShortName) .. " ▼"
				local fitSpBtn = UI.FitTextToWidth and UI.FitTextToWidth(rawSpBtn, nil, 0.73, 216) or rawSpBtn
				UI.SetButtonStyle(win .. "BtnSelectSpecies", "default", fitSpBtn)
			else
				UI.SetButtonStyle(win .. "BtnSelectSpecies", "primary", "種族を選択 ▼")
			end
		else
			UI.SetText(win .. "SpecialHueBadge", "テイム済ペット", { r = 125, g = 211, b = 252 })
		end
	end

	-- UO-CAH Simultaneous Reference Strip
	if showCAH and CAH then
		UI.SetText(win .. "CAHCreditBadge", "[" .. CAH.CreditBadgeText .. "]", { r = 148, g = 163, b = 184 })
		if m.speciesKey and m.cahWildRanges then
			local guideTxt = m.cahColorGuide or "通常色（実物カラーは左上の3Dポートレートで確認）"
			UI.SetText(
				win .. "CAHLine1",
				"カラー・外見傾向: " .. tostring(guideTxt),
				{ r = 232, g = 238, b = 248 }
			)
			local intStr = "算出中"
			local intCol = { r = 148, g = 196, b = 248 }
			if m.cahIntensity ~= nil then
				if m.cahIsBeyondWild then
					intStr = string.format("%.1f%% (ペット強化済)", m.cahIntensity)
					intCol = { r = 250, g = 204, b = 21 }
				elseif m.cahIntensity >= 80.0 then
					intStr = string.format("%.1f%% (高個体値!)", m.cahIntensity)
					intCol = { r = 74, g = 222, b = 128 }
				else
					intStr = string.format("%.1f%%", m.cahIntensity)
				end
			end
			local bSlots = tostring(m.cahWildRanges.baseSlots or "?")
			local mSlots = tostring(m.cahWildRanges.maxSlots or 5)
			local basisTag = m.cahIsHalvedTame and "半減補正済" or "野生基準"
			UI.SetText(
				win .. "CAHLine2",
				string.format("CAH強度: %s (%s)  |  標準スロット: %s → 最大 %s", intStr, basisTag, bSlots, mSlots),
				intCol
			)
			if UI.SetCardTooltip then
				local spTip = (CAH.BuildSpeciesTooltip and CAH.BuildSpeciesTooltip(m.speciesKey)) or CAH.CreditFullDesc
				UI.SetCardTooltip(win .. "CAHStripCard", spTip)
			end
		elseif not m.isWild then
			UI.SetText(
				win .. "CAHLine1",
				"改名済みペットのため、元の種族名がロア情報に含まれていません",
				{ r = 250, g = 204, b = 21 }
			)
			UI.SetText(
				win .. "CAHLine2",
				"右上の [種族を選択 ▼] から元種族を選ぶと初期上限・CAH強度を自動記憶します",
				{ r = 186, g = 210, b = 236 }
			)
			if UI.SetCardTooltip then
				UI.SetCardTooltip(win .. "CAHStripCard", CAH.CreditFullDesc)
			end
		else
			UI.SetText(
				win .. "CAHLine1",
				"UO-CAH 厳選データベース対象外の野生生物（または一般モンスター）",
				{ r = 186, g = 198, b = 214 }
			)
			UI.SetText(
				win .. "CAHLine2",
				"スポーン強度 CAH Intensity: データ外（ステータス・抵抗・スキルのピン留め比較はそのまま利用可能）",
				{ r = 148, g = 163, b = 184 }
			)
			if UI.SetCardTooltip then
				UI.SetCardTooltip(win .. "CAHStripCard", CAH.CreditFullDesc)
			end
		end
	else
		UI.SetText(win .. "CAHLine1", "UO-CAH 参考データ併記: OFF", { r = 136, g = 148, b = 166 })
		UI.SetText(win .. "CAHLine2", "『ユーザー設定 ➔ ペット / 動物学・育成』からいつでも ON に切り替えられます", { r = 112, g = 124, b = 142 })
		UI.SetText(win .. "CAHCreditBadge", "", { r = 148, g = 163, b = 184 })
		if UI.SetCardTooltip then
			UI.SetCardTooltip(win .. "CAHStripCard", nil)
		end
	end

	-- Column 1: Core Stats + Pin Deltas + Wild / Post-Tame Min/Max Bars
	local wildTbl = showCAH and m.cahWildRanges or nil
	local rangePrefix = (m.cahIsHalvedTame and not m.isWild) and "初期" or "野生"
	for idx, sr in ipairs(CORE_STAT_ROWS) do
		local pfx = win .. "Stat" .. idx
		local curV = m[sr.curKey]
		local maxV = sr.maxKey and m[sr.maxKey] or nil
		local valStr = "--"
		local compareVal = maxV or curV
		if curV ~= nil and maxV ~= nil then
			valStr = string.format("%d / %d", curV, maxV)
		elseif curV ~= nil then
			valStr = tostring(curV)
		end
		UI.SetText(pfx .. "Val", valStr, { r = 244, g = 247, b = 250 })

		if pin then
			local dStr, dCol = FormatDiffBadge(compareVal, pin[sr.pinKey], false)
			UI.SetText(pfx .. "Diff", dStr, dCol)
		else
			UI.SetText(pfx .. "Diff", "")
		end

		local wPair = wildTbl and wildTbl[sr.wildKey] or nil
		if wPair and wPair[2] and wPair[2] > 0 and compareVal ~= nil then
			local wMin, wMax = wPair[1], wPair[2]
			local gaugeCur, gaugeMax
			if wMax > wMin then
				gaugeCur = math.max(0, math.min(wMax - wMin, compareVal - wMin))
				gaugeMax = wMax - wMin
			else
				gaugeCur, gaugeMax = 1, 1
			end
			UI.UpdateGauge(pfx .. "Bar", gaugeCur, gaugeMax, nil, sr.barCol)
			local rTag = (sr.wildKey == "int" or sr.wildKey == "stam") and "野生" or rangePrefix
			UI.SetText(pfx .. "Range", string.format("%s %d~%d", rTag, wMin, wMax), { r = 140, g = 156, b = 178 })
		else
			local gCur = tonumber(curV) or 0
			local gMax = math.max(1, tonumber(maxV or curV) or 100)
			UI.UpdateGauge(pfx .. "Bar", gCur, gMax, nil, sr.barCol)
			UI.SetText(pfx .. "Range", "")
		end
	end

	-- Sub-stats: Regen, Base Damage, Attack Element %, Barding
	local regStr = string.format("%d / %d / %d", tonumber(m.regenHits) or 0, tonumber(m.regenStam) or 0, tonumber(m.regenMana) or 0)
	UI.SetText(win .. "SubStat1Val", regStr, { r = 226, g = 232, b = 240 })

	local dmgLabel = tostring(m.baseDamage or "--")
	if pin and m.baseDamageAvg and pin.baseDamageAvg then
		local ddStr = FormatDiffBadge(m.baseDamageAvg, pin.baseDamageAvg, true)
		if ddStr ~= "" then
			dmgLabel = dmgLabel .. " " .. ddStr
		end
	end
	UI.SetText(win .. "SubStat2Val", dmgLabel, { r = 244, g = 247, b = 250 })

	local dmgParts = {}
	if (tonumber(m.dmgPhys) or 0) > 0 then table.insert(dmgParts, "物" .. tostring(m.dmgPhys) .. "%") end
	if (tonumber(m.dmgFire) or 0) > 0 then table.insert(dmgParts, "炎" .. tostring(m.dmgFire) .. "%") end
	if (tonumber(m.dmgCold) or 0) > 0 then table.insert(dmgParts, "冷" .. tostring(m.dmgCold) .. "%") end
	if (tonumber(m.dmgPois) or 0) > 0 then table.insert(dmgParts, "毒" .. tostring(m.dmgPois) .. "%") end
	if (tonumber(m.dmgEner) or 0) > 0 then table.insert(dmgParts, "エ" .. tostring(m.dmgEner) .. "%") end
	UI.SetText(win .. "SubStat3Val", (#dmgParts > 0) and table.concat(dmgParts, " ") or "--", { r = 186, g = 210, b = 236 })
	UI.SetText(win .. "SubStat4Val", m.bardingDiff and string.format("%.1f", m.bardingDiff) or "--", { r = 226, g = 232, b = 240 })

	-- Column 2: 5 Resistances + Auto-Sum /365
	for rIdx, rr in ipairs(RESIST_ROWS) do
		local rpfx = win .. "Res" .. rIdx
		local rv = tonumber(m[rr.key])
		UI.SetText(rpfx .. "Val", rv and string.format("%d%%", rv) or "--%", { r = 244, g = 247, b = 250 })
		UI.UpdateGauge(rpfx .. "Bar", math.max(0, math.min(90, rv or 0)), 90, nil, rr.col)

		if pin then
			local dStr, dCol = FormatDiffBadge(rv, pin[rr.key], false)
			UI.SetText(rpfx .. "Diff", dStr, dCol)
		else
			UI.SetText(rpfx .. "Diff", "")
		end

		local wPair = wildTbl and wildTbl[rr.wildKey] or nil
		if wPair and wPair[2] and wPair[2] > 0 then
			UI.SetText(rpfx .. "Range", string.format("野生 %d~%d", wPair[1], wPair[2]), { r = 140, g = 156, b = 178 })
		else
			UI.SetText(rpfx .. "Range", "")
		end
	end

	local sumTotal = tonumber(m.resTotal) or 0
	local sumDiffStr = ""
	if pin and pin.resTotal then
		local ds = FormatDiffBadge(sumTotal, pin.resTotal, false)
		if ds ~= "" then sumDiffStr = "  " .. ds end
	end
	UI.SetText(win .. "ResSumMain", string.format("5属性抵抗合計: %d / 365%s", sumTotal, sumDiffStr), { r = 250, g = 204, b = 21 })
	local remCap = 365 - sumTotal
	UI.SetText(
		win .. "ResSumSub",
		(remCap >= 0) and string.format("ペット強化の抵抗合計上限 (365) まで残り: +%d", remCap)
			or string.format("野生高抵抗ボーナス超過中 (365基準 +%d)", -remCap),
		(remCap >= 0) and { r = 186, g = 210, b = 236 } or { r = 74, g = 222, b = 128 }
	)

	local loyLine = m.isWild and "忠誠度: 野生個体" or ("忠誠度: " .. tostring(m.loyaltyText or "--"))
	if m.minTameReq then
		loyLine = loyLine .. string.format("   |   要スキル: %.1f", tonumber(m.minTameReq) or 0)
	end
	UI.SetText(win .. "LoyaltyLine", loyLine, m.isWild and { r = 186, g = 210, b = 236 } or { r = 134, g = 239, b = 172 })

	local foodFull = "好物: " .. tostring(m.foodText or "--")
	if m.packText and m.packText ~= "" then
		foodFull = foodFull .. "  (群れ: " .. m.packText .. ")"
	end
	UI.SetText(win .. "FoodLine", foodFull, { r = 203, g = 213, b = 225 })

	-- Column 3: Skills & Learned Abilities
	for kIdx = 1, AL.SKILL_SLOTS do
		local kpfx = win .. "Skill" .. kIdx
		local sk = m.skills[kIdx]
		if sk then
			UI.SetText(kpfx .. "Name", sk.label, { r = 226, g = 232, b = 240 })
			local isOverCap = (tonumber(sk.cap) or 100) > 100.05
			local skStr = string.format("%.1f / %.1f%s", sk.cur or 0, sk.cap or 100, isOverCap and "★" or "")
			if pin and pin.skillMap and pin.skillMap[sk.key] then
				local dStr = FormatDiffBadge(sk.cur, pin.skillMap[sk.key].cur, true)
				if dStr ~= "" and dStr ~= "(±0)" then
					skStr = string.format("%.1f/%.0f %s", sk.cur or 0, sk.cap or 100, dStr)
				end
			end
			UI.SetText(
				kpfx .. "Val",
				skStr,
				isOverCap and { r = 250, g = 204, b = 21 } or { r = 226, g = 232, b = 240 }
			)
		else
			UI.SetText(kpfx .. "Name", (kIdx == 1 and #m.skills == 0) and "習得戦闘・魔法スキルなし" or "", { r = 128, g = 140, b = 158 })
			UI.SetText(kpfx .. "Val", "")
		end
	end

	for aIdx = 1, AL.ABILITY_SLOTS do
		local abTxt = m.abilitiesList[aIdx]
		if abTxt then
			UI.SetText(win .. "AbilLine" .. aIdx, "・" .. abTxt, { r = 196, g = 224, b = 252 })
		elseif aIdx == 1 and #m.abilitiesList == 0 then
			UI.SetText(win .. "AbilLine1", "（特殊能力・SpM・範囲攻撃 なし）", { r = 128, g = 140, b = 158 })
		else
			UI.SetText(win .. "AbilLine" .. aIdx, "")
		end
	end

	-- Bottom Pet Training Footer
	local btnAct = win .. "BtnTrainAction"
	local livePct = m.trainPct
	if m.mobileId and m.mobileId > 0 and AL.PetTrainingState[m.mobileId] and AL.PetTrainingState[m.mobileId].pct ~= nil then
		livePct = AL.PetTrainingState[m.mobileId].pct
	end

	if m.trainMode == "untrained" then
		UI.SetText(win .. "TrainStatusLbl", "ペット訓練: 未開始（クリックで訓練を開始できます）", { r = 186, g = 210, b = 236 })
		UI.UpdateGauge(win .. "TrainFooterBar", 0, 100, "0.0%", { r = 64, g = 82, b = 108, a = 0.85 })
		WindowSetShowing(btnAct, m.beginTrainBtnWin ~= nil)
		UI.SetButtonStyle(btnAct, "primary", "▶ ペット訓練を開始する")
	elseif m.trainMode == "ready" or (livePct and livePct >= 99.95 and m.optionsBtnWin) then
		UI.SetText(win .. "TrainStatusLbl", "ペット訓練進捗: 100.0% 完了！（スロット拡張・能力強化が可能）", { r = 250, g = 204, b = 21 })
		UI.UpdateGauge(win .. "TrainFooterBar", 100, 100, "100.0% MAX", { r = 245, g = 190, b = 28, a = 0.96 })
		WindowSetShowing(btnAct, m.optionsBtnWin ~= nil)
		UI.SetButtonStyle(btnAct, "success", "★ ペット強化メニューを開く")
	elseif m.trainMode == "training" or livePct ~= nil then
		local p = tonumber(livePct) or 0.0
		UI.SetText(win .. "TrainStatusLbl", string.format("ペット訓練進捗: %.1f%% （ペットHPバーへ自動同期中）", p), { r = 56, g = 212, b = 248 })
		UI.UpdateGauge(win .. "TrainFooterBar", math.floor(p * 10 + 0.5), 1000, string.format("%.1f%%", p), { r = 38, g = 186, b = 232, a = 0.95 })
		WindowSetShowing(btnAct, m.progressBtnWin ~= nil)
		UI.SetButtonStyle(btnAct, "primary", "リアルタイム進捗更新を有効化")
	elseif not m.isWild and m.slotsCur and m.slotsMax and tonumber(m.slotsCur) >= tonumber(m.slotsMax) then
		UI.SetText(win .. "TrainStatusLbl", string.format("ペット強化完了済み（最大スロット %s / %s 到達）", tostring(m.slotsCur), tostring(m.slotsMax)), { r = 134, g = 239, b = 172 })
		UI.UpdateGauge(win .. "TrainFooterBar", 100, 100, "COMPLETE", { r = 34, g = 156, b = 96, a = 0.92 })
		WindowSetShowing(btnAct, false)
	elseif not m.isWild then
		UI.SetText(win .. "TrainStatusLbl", "テイム済ペット（このスロット段階での訓練項目なし）", { r = 186, g = 210, b = 236 })
		UI.UpdateGauge(win .. "TrainFooterBar", 0, 100, "--", { r = 42, g = 52, b = 68, a = 0.70 })
		WindowSetShowing(btnAct, false)
	else
		UI.SetText(win .. "TrainStatusLbl", "野生個体（テイム後にペット訓練が可能になります）", { r = 148, g = 163, b = 184 })
		UI.UpdateGauge(win .. "TrainFooterBar", 0, 100, "--", { r = 42, g = 52, b = 68, a = 0.70 })
		WindowSetShowing(btnAct, false)
	end

	if DoesWindowNameExist(AL.SpeciesPickerWindowName) and WindowGetShowing(AL.SpeciesPickerWindowName) then
		AL.RefreshSpeciesPickerUI()
	end
end

----------------------------------------------------------------
-- 9. Player Taming / Lore Skill Reader & Pet Training Planner
----------------------------------------------------------------
function AL.EnsurePlayerSkillsRegistered()
	if AL._SkillIdsResolved then
		return
	end
	AL._SkillIdsResolved = true
	if not WindowData or not WindowData.SkillsCSV or not WindowData.SkillsCSV[1] then
		if UOBuildTableFromCSV then
			pcall(UOBuildTableFromCSV, "data/gamedata/skilldata.csv", "SkillsCSV")
		end
	end
	if WindowData and type(WindowData.SkillsCSV) == "table" then
		for i = 1, 60 do
			local row = WindowData.SkillsCSV[i]
			if type(row) == "table" and row.ServerId ~= nil then
				local nt = tonumber(row.NameTid) or 0
				local sn = string.lower(tostring(row.SkillName or ""))
				if nt == 1044095 or nt == 1002010 or string.find(sn, "taming", 1, true) then
					AL._TamingServerId = tonumber(row.ServerId) or 35
				elseif nt == 1044062 or nt == 1002007 or string.find(sn, "animal lore", 1, true) or sn == "animallore" then
					AL._LoreServerId = tonumber(row.ServerId) or 2
				end
			end
		end
	end
	if WindowData and WindowData.SkillDynamicData and WindowData.SkillDynamicData.Type then
		pcall(RegisterWindowData, WindowData.SkillDynamicData.Type, AL._TamingServerId)
		pcall(RegisterWindowData, WindowData.SkillDynamicData.Type, AL._LoreServerId)
	end
end

function AL.GetPlayerTamingAndLore()
	AL.EnsurePlayerSkillsRegistered()
	local tamingVal, loreVal = 0.0, 0.0
	if WindowData and WindowData.SkillDynamicData then
		local td = WindowData.SkillDynamicData[AL._TamingServerId]
		if td then
			tamingVal = (tonumber(td.TempSkillValue) or tonumber(td.RealSkillValue) or 0) / 10.0
		end
		local ld = WindowData.SkillDynamicData[AL._LoreServerId]
		if ld then
			loreVal = (tonumber(ld.TempSkillValue) or tonumber(ld.RealSkillValue) or 0) / 10.0
		end
	end
	return tamingVal, loreVal
end

-- Estimate safe control skill threshold for target control slots (UO Publish 97+ Pet Training)
function AL.EvaluateSlotControlSafety(slotsCur, slotsTarget)
	local tamingVal, loreVal = AL.GetPlayerTamingAndLore()
	local sCur = tonumber(slotsCur) or (AL.CurrentLore and tonumber(AL.CurrentLore.slotsCur)) or 1
	local sTgt = tonumber(slotsTarget) or sCur

	local baseReq = 29.1
	if AL.CurrentLore and AL.CurrentLore.minTameReq then
		baseReq = tonumber(AL.CurrentLore.minTameReq) or baseReq
	elseif AL.CurrentLore and AL.CurrentLore.cahWildRanges and AL.CurrentLore.cahWildRanges.minTaming then
		baseReq = tonumber(AL.CurrentLore.cahWildRanges.minTaming) or baseReq
	else
		if sCur >= 4 then baseReq = 101.1
		elseif sCur == 3 then baseReq = 95.1
		elseif sCur == 2 then baseReq = 80.7 end
	end

	local slotDelta = math.max(0, sTgt - sCur)
	local estReqTaming = baseReq
	if slotDelta > 0 then
		if sTgt >= 5 then
			estReqTaming = math.max(baseReq + slotDelta * 6.0, 110.0)
		elseif sTgt == 4 then
			estReqTaming = math.max(baseReq + slotDelta * 6.0, 104.0)
		elseif sTgt == 3 then
			estReqTaming = math.max(baseReq + slotDelta * 6.0, 96.0)
		else
			estReqTaming = math.max(baseReq + 12.0, 72.0)
		end
	end

	-- UO command obedience uses weighted Taming + Lore; warn if player skill is tight or insufficient
	local effectiveCtrl = (tamingVal * 0.8) + (loreVal * 0.2)
	local isRisk = (slotDelta > 0) and (tamingVal < estReqTaming or effectiveCtrl < (estReqTaming - 1.5))
	return isRisk, tamingVal, loreVal, estReqTaming
end

-- Classifies dynamic server gumps into: "confirm" | "progress" | "planner" | nil
function AL.ClassifyDynamicPetGump(gumpID, data)
	if type(data) ~= "table" or not data.windowName or not DoesWindowNameExist(data.windowName) then
		return nil
	end
	local rawWin = data.windowName
	local gumpW, gumpH = 400, 300
	if WindowGetDimensions then
		local rw, rh = WindowGetDimensions(rawWin)
		if rw and rw > 40 then gumpW = rw end
		if rh and rh > 40 then gumpH = rh end
	end

	local texts = {}
	if type(data.Labels) == "table" then
		for _, lData in pairs(data.Labels) do
			local t = ExtractLabelTextUtf8(lData)
			if t ~= "" then
				table.insert(texts, t)
			end
		end
	end
	if #texts == 0 then
		return nil
	end

	local joined = table.concat(texts, " \n ")
	local low = string.lower(joined)

	-- 1. Never intercept Final Yes/No Confirmation Gumps! Always surface them in front!
	local isConfirm = (
		string.find(low, "cannot be undone", 1, true)
		or string.find(low, "permanently", 1, true)
		or string.find(low, "are you sure you wish to train", 1, true)
		or string.find(low, "apply these training", 1, true)
		or string.find(joined, "取り消すことはできません", 1, true)
		or string.find(joined, "元に戻せません", 1, true)
		or (string.find(joined, "ペット訓練", 1, true) and string.find(joined, "よろしいですか", 1, true))
	)
	if isConfirm then
		return "confirm"
	end

	-- 2. Detect Real-Time Pet Training Progress Sub-Gump
	local hasTrainingProgressTitle = (
		string.find(low, "pet training progress", 1, true)
		or string.find(low, "animal training progress", 1, true)
		or string.find(joined, "訓練の進捗", 1, true)
		or string.find(joined, "ペット訓練進捗", 1, true)
	)
	if hasTrainingProgressTitle or (gumpH <= 175 and #texts <= 5 and string.find(joined, "%d+%.%d%%") and (AL.LastTrainingPetId > 0 or (PetWindow and #PetWindow.SortedPet > 0))) then
		-- Verify it's not an unrelated gump
		if hasTrainingProgressTitle or string.find(low, "training", 1, true) or string.find(joined, "訓練", 1, true) then
			return "progress", texts
		end
	end

	-- 3. Detect Pet Training Planning / Options Menu Gump
	local plannerHits = 0
	local PLANNER_KEYWORDS = {
		"training points", "pet training", "stats and regeneration", "increase skill caps",
		"magical abilities", "special abilities", "special moves", "area effect",
		"訓練ポイント", "ペット訓練", "ステータスと回復", "スキル上限",
		"マジック能力", "特別能力", "スペシャルムーブ", "範囲攻撃", "範囲効果",
	}
	for _, kw in ipairs(PLANNER_KEYWORDS) do
		if string.find(low, kw, 1, true) or string.find(joined, kw, 1, true) then
			plannerHits = plannerHits + 1
		end
	end
	if plannerHits >= 2 then
		return "planner"
	end

	return nil
end

function AL.ParseProgressSubGump(gumpID, data, preTexts)
	local rawWin = data and data.windowName
	if not rawWin or not DoesWindowNameExist(rawWin) then
		return
	end
	local texts = preTexts or {}
	if #texts == 0 and type(data.Labels) == "table" then
		for _, lData in pairs(data.Labels) do
			local t = ExtractLabelTextUtf8(lData)
			if t ~= "" then table.insert(texts, t) end
		end
	end

	local pctVal = nil
	local petName = ""
	for _, t in ipairs(texts) do
		local p = tonumber(string.match(t, "(%d+%.?%d*)%s*%%"))
		if p ~= nil and p >= 0 and p <= 100 then
			pctVal = p
		else
			local low = string.lower(t)
			if not string.find(low, "training", 1, true) and not string.find(t, "訓練", 1, true) and petName == "" then
				petName = t
			end
		end
	end

	if pctVal ~= nil then
		AL.ProgressSubGumps[gumpID] = rawWin
		AL.UpdatePetTrainingProgress(0, petName, pctVal, "subgump")
		if AL.GetShowPetBarGauge() then
			HideRawGump(gumpID, rawWin)
		end
	end
end

local STANDARD_TRAIN_CATS = {
	{ keys = { "stats", "regeneration", "ステータス", "回復" },         short = "ステータス＆回復" },
	{ keys = { "resistance", "抵抗" },                                  short = "属性抵抗 (/365)" },
	{ keys = { "skill cap", "スキル上限", "パワスク", "スキル" },       short = "スキル上限 (PSC)" },
	{ keys = { "magical", "マジック", "魔法" },                         short = "マジック能力" },
	{ keys = { "special abilit", "特別能力", "特殊能力" },              short = "特別能力" },
	{ keys = { "special move", "スペシャルムーブ", "武器能力" },        short = "スペシャルムーブ" },
	{ keys = { "area effect", "範囲攻撃", "範囲効果" },                 short = "範囲攻撃能力" },
}

local function MatchTrainCategoryTitle(txt)
	local low = string.lower(txt or "")
	for idx, c in ipairs(STANDARD_TRAIN_CATS) do
		for _, kw in ipairs(c.keys) do
			if string.find(low, kw, 1, true) or string.find(txt, kw, 1, true) then
				return c.short, idx
			end
		end
	end
	return nil, nil
end

function AL.ParsePetTrainingGump(gumpID, data)
	if type(data) ~= "table" or not data.windowName or not DoesWindowNameExist(data.windowName) then
		return false
	end
	local rawWin = data.windowName
	AL.TrainGumpId = gumpID
	AL.TrainRawWin = rawWin

	local gumpW, gumpH = 620, 480
	if WindowGetDimensions then
		local rw, rh = WindowGetDimensions(rawWin)
		if rw and rw > 100 then gumpW = rw end
		if rh and rh > 100 then gumpH = rh end
	end

	local visLabels = {}
	if type(data.Labels) == "table" then
		for _, lData in pairs(data.Labels) do
			local lwName = type(lData) == "table" and lData.windowName or nil
			if lwName and IsVisibleOnActiveGumpPage(lwName, rawWin) then
				local txt = ExtractLabelTextUtf8(lData)
				if txt ~= "" then
					local lx, ly, lw, lh = GetGumpRelativeCoords(lwName, rawWin)
					table.insert(visLabels, { win = lwName, text = txt, x = lx, y = ly, w = lw, h = lh })
				end
			end
		end
	end

	table.sort(visLabels, function(a, b)
		if math.abs(a.y - b.y) > 6 then
			return a.y < b.y
		end
		return a.x < b.x
	end)

	local visBtns = {}
	local seenBtn = {}
	local function addVisBtns(list)
		if type(list) ~= "table" then return end
		for _, bWin in pairs(list) do
			if type(bWin) == "string" and not seenBtn[bWin] and IsVisibleOnActiveGumpPage(bWin, rawWin) then
				seenBtn[bWin] = true
				local bx, by, bw, bh = GetGumpRelativeCoords(bWin, rawWin)
				table.insert(visBtns, { win = bWin, x = bx, y = by, w = bw, h = bh, used = false })
			end
		end
	end
	addVisBtns(data.Buttons)
	if GenericGump and GenericGump.ButtonsByWindow then
		addVisBtns(GenericGump.ButtonsByWindow[rawWin])
	end

	table.sort(visBtns, function(a, b)
		if math.abs(a.y - b.y) > 6 then
			return a.y < b.y
		end
		return a.x < b.x
	end)

	local tm = AL.TrainModel
	tm.petName         = (AL.CurrentLore and AL.CurrentLore.name ~= "" and AL.CurrentLore.name) or tm.petName or "対象ペット"
	tm.pointsRemaining = nil
	tm.slotsCur        = (AL.CurrentLore and AL.CurrentLore.slotsCur) or tm.slotsCur
	tm.slotsTarget     = tm.slotsCur
	tm.categories      = {}
	tm.options         = {}
	tm.resetBtnWin     = nil
	tm.applyBtnWin     = nil
	tm.cancelBtnWin    = nil
	tm.prevPageBtnWin  = nil
	tm.nextPageBtnWin  = nil

	local resSumFromPlanner = 0
	local resCountInPlanner = 0

	-- 1. Extract Summary Metrics & Pair Bottom Control Buttons / Left Categories
	for lIdx, lbl in ipairs(visLabels) do
		local txt = lbl.text
		local low = string.lower(txt)

		-- Remaining training points
		if string.find(low, "training point", 1, true) or string.find(low, "remaining", 1, true)
			or string.find(txt, "訓練ポイント", 1, true) or string.find(txt, "残りポイント", 1, true) then
			local n1 = ParseCleanNumbers(txt)
			if not n1 and visLabels[lIdx + 1] and math.abs(visLabels[lIdx + 1].y - lbl.y) <= 10 then
				n1 = ParseCleanNumbers(visLabels[lIdx + 1].text)
			end
			if n1 then
				tm.pointsRemaining = n1
			end
		-- Control Slots (e.g. "3 => 4" or "3 / 5")
		elseif string.find(low, "control slot", 1, true) or string.find(txt, "コントロールスロット", 1, true) or string.find(txt, "スロット", 1, true) then
			local s1, s2 = ParseCleanNumbers(txt)
			if not s1 and visLabels[lIdx + 1] and math.abs(visLabels[lIdx + 1].y - lbl.y) <= 10 then
				s1, s2 = ParseCleanNumbers(visLabels[lIdx + 1].text)
			end
			if s1 then
				tm.slotsCur = s1
				tm.slotsTarget = s2 or s1
			end
		end
	end

	local function PairNearestBtn(lbl, maxDX, maxDY)
		local bestB, bestScore = nil, 99999
		for _, b in ipairs(visBtns) do
			if not b.used then
				local dy = math.abs((b.y + b.h * 0.5) - (lbl.y + math.max(8, lbl.h * 0.5)))
				local dx = math.abs(b.x - lbl.x)
				if dy <= (maxDY or 16) and dx <= (maxDX or 180) then
					local sc = dy * 4 + dx * 0.3
					if sc < bestScore then
						bestScore = sc
						bestB = b
					end
				end
			end
		end
		return bestB
	end

	-- 2. Identify Bottom Action Buttons (Apply / Train, Clear / Reset, Cancel, Next / Prev)
	for _, lbl in ipairs(visLabels) do
		local low = string.lower(lbl.text)
		local trimmed = string.gsub(low, "^%s*(.-)%s*$", "%1")
		if trimmed == "train pet" or trimmed == "apply" or trimmed == "confirm" or trimmed == "ok"
			or string.find(lbl.text, "訓練を適用", 1, true) or string.find(lbl.text, "ペットを訓練", 1, true) or trimmed == "適用" or trimmed == "確定" then
			local b = PairNearestBtn(lbl, 120, 18)
			if b then b.used = true tm.applyBtnWin = b.win end
		elseif trimmed == "clear" or trimmed == "reset"
			or string.find(lbl.text, "クリア", 1, true) or string.find(lbl.text, "リセット", 1, true) or string.find(lbl.text, "初期化", 1, true) then
			local b = PairNearestBtn(lbl, 120, 18)
			if b then b.used = true tm.resetBtnWin = b.win end
		elseif trimmed == "cancel" or trimmed == "close"
			or trimmed == "キャンセル" or trimmed == "閉じる" then
			local b = PairNearestBtn(lbl, 120, 18)
			if b then b.used = true tm.cancelBtnWin = b.win end
		elseif trimmed == "next" or trimmed == "next page" or string.find(lbl.text, "次へ", 1, true) then
			local b = PairNearestBtn(lbl, 100, 18)
			if b then b.used = true tm.nextPageBtnWin = b.win end
		elseif trimmed == "back" or trimmed == "prev" or trimmed == "previous" or string.find(lbl.text, "前へ", 1, true) or trimmed == "戻る" then
			local b = PairNearestBtn(lbl, 100, 18)
			if b then b.used = true tm.prevPageBtnWin = b.win end
		end
	end

	-- 3. Pair Left-Pane Category Buttons (x < gumpW * 0.40)
	local catSplitX = gumpW * 0.38
	for _, lbl in ipairs(visLabels) do
		if lbl.x < catSplitX and lbl.y > 42 and lbl.y < (gumpH - 36) then
			local catShort, stdIdx = MatchTrainCategoryTitle(lbl.text)
			if catShort then
				local b = PairNearestBtn(lbl, 150, 15)
				if b then
					b.used = true
				end
				table.insert(tm.categories, {
					label  = catShort,
					rawTxt = lbl.text,
					btnWin = b and b.win or nil,
					stdIdx = stdIdx or (#tm.categories + 1),
					y      = lbl.y,
				})
			end
		end
	end

	-- 4. Group Right-Pane Labels & Unused Action Buttons by Row Y
	local rowClusters = {}
	for _, lbl in ipairs(visLabels) do
		local isCatLbl = (lbl.x < catSplitX and MatchTrainCategoryTitle(lbl.text) ~= nil)
		local isHdrOrFooter = (lbl.y < 48 or lbl.y > (gumpH - 42))
		if not isCatLbl and not isHdrOrFooter then
			local placed = false
			for _, cl in ipairs(rowClusters) do
				if math.abs(cl.y - lbl.y) <= 13 then
					table.insert(cl.labels, lbl)
					placed = true
					break
				end
			end
			if not placed then
				table.insert(rowClusters, { y = lbl.y, labels = { lbl }, btns = {} })
			end
		end
	end

	for _, b in ipairs(visBtns) do
		if not b.used and b.y > 46 and b.y < (gumpH - 36) then
			local bestCl, bestDY = nil, 20
			for _, cl in ipairs(rowClusters) do
				local dy = math.abs((b.y + b.h * 0.5) - (cl.y + 8))
				if dy <= bestDY then
					bestDY = dy
					bestCl = cl
				end
			end
			if bestCl then
				b.used = true
				table.insert(bestCl.btns, b)
			end
		end
	end

	for _, cl in ipairs(rowClusters) do
		table.sort(cl.labels, function(a, b) return a.x < b.x end)
		table.sort(cl.btns, function(a, b) return a.x < b.x end)

		local titlePart = cl.labels[1] and cl.labels[1].text or ""
		local detailParts = {}
		for k = 2, #cl.labels do
			table.insert(detailParts, cl.labels[k].text)
		end
		local detailStr = table.concat(detailParts, "  |  ")

		-- Check if this row shows a resistance value for live /365 projection
		local tLow = string.lower(titlePart)
		if (string.find(tLow, "physical", 1, true) or string.find(tLow, "fire", 1, true) or string.find(tLow, "heat", 1, true) or string.find(tLow, "cold", 1, true) or string.find(tLow, "poison", 1, true) or string.find(tLow, "energy", 1, true)
			or string.find(titlePart, "物理", 1, true) or string.find(titlePart, "炎", 1, true) or string.find(titlePart, "熱", 1, true) or string.find(titlePart, "火", 1, true) or string.find(titlePart, "冷気", 1, true) or string.find(titlePart, "毒", 1, true) or string.find(titlePart, "エネルギー", 1, true))
			and (string.find(tLow .. titlePart, "resist", 1, true) or string.find(titlePart, "抵抗", 1, true)) then
			local r1, r2 = ParseCleanNumbers(detailStr ~= "" and detailStr or titlePart)
			local proj = r2 or r1
			if proj and proj >= 0 and proj <= 100 then
				resSumFromPlanner = resSumFromPlanner + proj
				resCountInPlanner = resCountInPlanner + 1
			end
		end

		if titlePart ~= "" and (#cl.btns > 0 or detailStr ~= "") then
			table.insert(tm.options, {
				title   = titlePart,
				detail  = detailStr,
				btn1Win = cl.btns[1] and cl.btns[1].win or nil,
				btn2Win = cl.btns[2] and cl.btns[2].win or nil,
				btn3Win = cl.btns[3] and cl.btns[3].win or nil,
			})
		end
	end

	if resCountInPlanner >= 4 then
		tm.resProjectedSum = resSumFromPlanner
	elseif AL.CurrentLore and AL.CurrentLore.resTotal and AL.CurrentLore.resTotal > 0 then
		tm.resProjectedSum = AL.CurrentLore.resTotal
	end

	tm.optPage = 1
	return true
end

function AL.CloseTrainWindow(sendServerCancel)
	local win = AL.TrainWindowName
	if DoesWindowNameExist(win) then
		if Artemis.UI and Artemis.UI.SaveWindowPos then
			Artemis.UI.SaveWindowPos(win)
		end
		WindowSetShowing(win, false)
	end
	if sendServerCancel and AL.TrainRawWin and AL.TrainModel.cancelBtnWin then
		PressRawButtonByWin(AL.TrainRawWin, AL.TrainModel.cancelBtnWin)
	end
end

function AL.SwitchTrainToStandard()
	AL.TrainSessionStandard = true
	AL.CloseTrainWindow(false)
	if AL.TrainGumpId and AL.TrainRawWin and DoesWindowNameExist(AL.TrainRawWin) then
		ShowRawGumpInFront(AL.TrainGumpId, AL.TrainRawWin)
	end
end

function AL.SwitchTrainToArtemis()
	AL.TrainSessionStandard = false
	if AL.TrainGumpId and GumpData and GumpData.Gumps and GumpData.Gumps[AL.TrainGumpId] then
		local data = GumpData.Gumps[AL.TrainGumpId]
		if data and data.windowName and DoesWindowNameExist(data.windowName) then
			HideRawGump(AL.TrainGumpId, data.windowName)
			AL.ParsePetTrainingGump(AL.TrainGumpId, data)
			AL.EnsureTrainWindowCreated()
			WindowSetShowing(AL.TrainWindowName, true)
			AL.ApplyWindowScaleTo(AL.TrainWindowName, AL.TRAIN_W, AL.TRAIN_H, true)
			AL.RefreshTrainUI()
		end
	end
end

function AL.ReopenLastLoreWindow()
	local data, rawWin = GetRawGumpEntry(AL.GUMP_ANIMAL_LORE)
	if rawWin then
		if AL.GetLoreDisplayMode() == "standard" then
			AL.CloseLoreWindow()
			ShowRawGumpInFront(AL.GUMP_ANIMAL_LORE, rawWin)
		else
			AL.LoreSessionStandard = false
			HideRawGump(AL.GUMP_ANIMAL_LORE, rawWin)
			AL.ParseAnimalLoreGump(data)
			AL.EnsureLoreWindowCreated()
			WindowSetShowing(AL.LoreWindowName, true)
			AL.ApplyWindowScaleTo(AL.LoreWindowName, AL.LORE_W, AL.LORE_H, true)
			AL.RefreshLoreUI()
		end
		return true
	elseif AL.CurrentLore then
		AL.EnsureLoreWindowCreated()
		WindowSetShowing(AL.LoreWindowName, true)
		AL.ApplyWindowScaleTo(AL.LoreWindowName, AL.LORE_W, AL.LORE_H, true)
		AL.RefreshLoreUI()
		return true
	end
	return false
end

function AL.RequestAnimalLoreSkill(mobileId)
	AL.EnsurePlayerSkillsRegistered()
	if mobileId and tonumber(mobileId) and tonumber(mobileId) > 0 then
		AL.RecordCandidateMobile(tonumber(mobileId))
	end
	if UserActionUseSkill then
		UserActionUseSkill(AL._LoreServerId or 2)
	end
end

function AL.SyncTrainWindowVisibility(reposition)
	if not AL.TrainGumpId or not AL.TrainRawWin or not DoesWindowNameExist(AL.TrainRawWin) then
		return
	end
	if AL.TrainSessionStandard or AL.GetTrainingDisplayMode() == "standard" then
		AL.CloseTrainWindow(false)
		ShowRawGumpInFront(AL.TrainGumpId, AL.TrainRawWin)
	else
		HideRawGump(AL.TrainGumpId, AL.TrainRawWin)
		if GumpData and GumpData.Gumps and GumpData.Gumps[AL.TrainGumpId] then
			AL.ParsePetTrainingGump(AL.TrainGumpId, GumpData.Gumps[AL.TrainGumpId])
		end
		AL.EnsureTrainWindowCreated()
		WindowSetShowing(AL.TrainWindowName, true)
		AL.ApplyWindowScaleTo(AL.TrainWindowName, AL.TRAIN_W, AL.TRAIN_H, reposition == true)
		AL.RefreshTrainUI()
	end
end

function AL.EnsureTrainWindowCreated()
	local win = AL.TrainWindowName
	if DoesWindowNameExist(win) then
		return
	end
	local UI = Artemis.UI
	if not UI then return end
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	UI.CreateWindow({
		name     = win,
		width    = AL.TRAIN_W,
		height   = AL.TRAIN_H,
		point    = "center",
		x        = 0,
		y        = 0,
		visible  = false,
		movable  = true,
		savePos  = true,
		onRClick = function()
			AL.CloseTrainWindow(false)
		end,
	})

	-- Header Bar
	UI.CreateLabel(win, win .. "Title", {
		text      = "ペット強化プランナー（スロット拡張・訓練ポイント配分）",
		x         = 14,
		y         = 9,
		width     = 390,
		height    = 22,
		fontScale = 0.84,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	local scX = 426
	for idx, scVal in ipairs(AL.SCALE_CHOICES) do
		local pct = math.floor(scVal * 100 + 0.5)
		local scCopy = scVal
		UI.CreateButton(win, win .. "BtnScale" .. idx, {
			text      = string.format("%d%%", pct),
			x         = scX,
			y         = 6,
			width     = (pct >= 100) and 44 or 38,
			height    = 22,
			fontScale = 0.74,
			style     = "default",
			onClick   = function()
				AL.SetWindowScale(scCopy)
			end,
		})
		scX = scX + ((pct >= 100) and 47 or 41)
	end

	UI.CreateButton(win, win .. "BtnStdSwitch", {
		text      = "標準ガンプへ切替",
		x         = 616,
		y         = 6,
		width     = 194,
		height    = 22,
		fontScale = 0.75,
		style     = "warning",
		tooltip   = "割り振り途中の状態を保ったまま、サーバー純正のオリジナル強化ガンプへ即座に切り替えます。",
		onClick   = function()
			AL.SwitchTrainToStandard()
		end,
	})

	UI.CreateButton(win, win .. "BtnClose", {
		text    = "X",
		x       = AL.TRAIN_W - 40,
		y       = 6,
		width   = 26,
		height  = 22,
		style   = "danger",
		tooltip = "プランナー画面を閉じます",
		onClick = function()
			AL.CloseTrainWindow(false)
		end,
	})

	UI.CreateDivider(win, win .. "HdrDiv", {
		x = 12, y = 33, width = AL.TRAIN_W - 24, height = 1,
	})

	-- Top Summary & Safety Checker Cards (y = 38..122)
	UI.CreateCard(win, win .. "SumStatsCard", {
		x = 12, y = 38, width = 414, height = 82,
	})
	UI.CreateLabel(win, win .. "SumLine1", {
		text      = "対象ペット: ---",
		x         = 22,
		y         = 44,
		width     = 394,
		height    = 20,
		fontScale = 0.80,
		wordWrap  = false,
		color     = { r = 244, g = 247, b = 250 },
	})
	UI.CreateLabel(win, win .. "SumLine2", {
		text      = "残り訓練ポイント: --- pt   |   スロット: -- ➔ --",
		x         = 22,
		y         = 68,
		width     = 394,
		height    = 20,
		fontScale = 0.78,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})
	UI.CreateLabel(win, win .. "SumLine3", {
		text      = "5属性抵抗合計: --- / 365",
		x         = 22,
		y         = 92,
		width     = 394,
		height    = 20,
		fontScale = 0.75,
		wordWrap  = false,
		color     = { r = 125, g = 211, b = 252 },
	})

	UI.CreateCard(win, win .. "SafetyCard", {
		x      = 432,
		y      = 38,
		width  = 416,
		height = 82,
		bg     = { r = 14, g = 26, b = 34, a = 0.94 },
		border = { r = 52, g = 198, b = 142, a = 0.92 },
	})
	UI.CreateLabel(win, win .. "SafetyTitle", {
		text      = "■ 自キャラ Taming / Lore 制御スキル安全判定",
		x         = 442,
		y         = 44,
		width     = 396,
		height    = 20,
		fontScale = 0.78,
		wordWrap  = false,
		color     = { r = 134, g = 239, b = 172 },
	})
	UI.CreateLabel(win, win .. "SafetySkills", {
		text      = "現在のスキル: Animal Taming --.- / Animal Lore --.-",
		x         = 442,
		y         = 67,
		width     = 396,
		height    = 20,
		fontScale = 0.75,
		wordWrap  = false,
		color     = { r = 226, g = 232, b = 240 },
	})
	UI.CreateLabel(win, win .. "SafetyVerdict", {
		text      = "強化後の制御判定: ---",
		x         = 442,
		y         = 90,
		width     = 396,
		height    = 22,
		fontScale = 0.74,
		wordWrap  = false,
		color     = { r = 134, g = 239, b = 172 },
	})

	-- Left Pane: 7 Categories (x = 12, y = 126, w = 212, h = 366)
	UI.CreateCard(win, win .. "CatPane", {
		x = 12, y = 126, width = 212, height = 366,
	})
	UI.CreateLabel(win, win .. "CatHdr", {
		text      = "■ 強化カテゴリ一覧",
		x         = 22,
		y         = 133,
		width     = 192,
		height    = 20,
		fontScale = 0.77,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	for cIdx = 1, AL.TRAIN_CAT_SLOTS do
		local cy = 158 + (cIdx - 1) * 38
		local idxCopy = cIdx
		UI.CreateButton(win, win .. "CatBtn" .. cIdx, {
			text      = "",
			x         = 20,
			y         = cy,
			width     = 196,
			height    = 32,
			fontScale = 0.76,
			style     = "default",
			onClick   = function()
				local cat = AL.TrainModel.categories[idxCopy]
				if cat then
					AL.TrainModel.activeCatIdx = idxCopy
					if cat.btnWin and AL.TrainRawWin then
						PressRawButtonByWin(AL.TrainRawWin, cat.btnWin)
					else
						AL.RefreshTrainUI()
					end
				end
			end,
		})
	end

	-- Right Pane: Option Rows (x = 230, y = 126, w = 618, h = 366)
	UI.CreateCard(win, win .. "OptPane", {
		x = 230, y = 126, width = 618, height = 366,
	})
	UI.CreateLabel(win, win .. "OptHdr", {
		text      = "■ 強化項目・ポイント配分（サーバー有効状態を自動反映）",
		x         = 242,
		y         = 133,
		width     = 430,
		height    = 20,
		fontScale = 0.77,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	UI.CreateButton(win, win .. "BtnOptPrev", {
		text = "◀ 前頁", x = 684, y = 130, width = 74, height = 22, fontScale = 0.72, style = "default",
		onClick = function()
			local tm = AL.TrainModel
			if tm.optPage > 1 then
				tm.optPage = tm.optPage - 1
				AL.RefreshTrainUI()
			elseif tm.prevPageBtnWin and AL.TrainRawWin then
				PressRawButtonByWin(AL.TrainRawWin, tm.prevPageBtnWin)
			end
		end,
	})
	UI.CreateButton(win, win .. "BtnOptNext", {
		text = "次頁 ▶", x = 764, y = 130, width = 74, height = 22, fontScale = 0.72, style = "default",
		onClick = function()
			local tm = AL.TrainModel
			local maxP = math.max(1, math.ceil(#tm.options / AL.TRAIN_ITEM_SLOTS))
			if tm.optPage < maxP then
				tm.optPage = tm.optPage + 1
				AL.RefreshTrainUI()
			elseif tm.nextPageBtnWin and AL.TrainRawWin then
				PressRawButtonByWin(AL.TrainRawWin, tm.nextPageBtnWin)
			end
		end,
	})

	for rIdx = 1, AL.TRAIN_ITEM_SLOTS do
		local ry = 158 + (rIdx - 1) * 36
		local rpfx = win .. "OptRow" .. rIdx
		local rowCopy = rIdx
		UI.CreateCard(win, rpfx .. "Card", {
			x      = 240,
			y      = ry,
			width  = 598,
			height = 33,
			bg     = { r = 18, g = 24, b = 34, a = 0.90 },
			border = { r = 44, g = 58, b = 80, a = 0.85 },
		})
		UI.CreateLabel(win, rpfx .. "Title", {
			text      = "",
			x         = 250,
			y         = ry + 7,
			width     = 226,
			height    = 20,
			fontScale = 0.75,
			wordWrap  = false,
			color     = theme.TextPrimary,
		})
		UI.CreateLabel(win, rpfx .. "Detail", {
			text      = "",
			x         = 480,
			y         = ry + 7,
			width     = 198,
			height    = 20,
			align     = "right",
			fontScale = 0.74,
			wordWrap  = false,
			color     = { r = 186, g = 210, b = 236 },
		})
		UI.CreateButton(win, rpfx .. "Btn1", {
			text      = "選択",
			x         = 686,
			y         = ry + 4,
			width     = 70,
			height    = 25,
			fontScale = 0.73,
			style     = "primary",
			onClick   = function()
				local item = AL.GetVisibleTrainOption(rowCopy)
				if item and item.btn1Win and AL.TrainRawWin then
					PressRawButtonByWin(AL.TrainRawWin, item.btn1Win)
				end
			end,
		})
		UI.CreateButton(win, rpfx .. "Btn2", {
			text      = "+",
			x         = 760,
			y         = ry + 4,
			width     = 70,
			height    = 25,
			fontScale = 0.73,
			style     = "success",
			onClick   = function()
				local item = AL.GetVisibleTrainOption(rowCopy)
				local targetBtn = item and (item.btn2Win or item.btn1Win) or nil
				if targetBtn and AL.TrainRawWin then
					PressRawButtonByWin(AL.TrainRawWin, targetBtn)
				end
			end,
		})
	end

	-- Bottom Confirmation Footer (y = 498..540)
	UI.CreateCard(win, win .. "FooterCard", {
		x = 12, y = 498, width = AL.TRAIN_W - 24, height = 42,
	})
	UI.CreateLabel(win, win .. "FooterHint", {
		text      = "※最終適用時は必ずサーバー純正の Yes / No 確認ダイアログが表示され、誤振りを防止します。",
		x         = 22,
		y         = 510,
		width     = 440,
		height    = 18,
		fontScale = 0.70,
		wordWrap  = false,
		color     = { r = 162, g = 176, b = 196 },
	})
	UI.CreateButton(win, win .. "BtnResetPlan", {
		text      = "プランをリセット",
		x         = 472,
		y         = 506,
		width     = 146,
		height    = 26,
		fontScale = 0.75,
		style     = "default",
		onClick   = function()
			if AL.TrainModel.resetBtnWin and AL.TrainRawWin then
				PressRawButtonByWin(AL.TrainRawWin, AL.TrainModel.resetBtnWin)
			end
		end,
	})
	UI.CreateButton(win, win .. "BtnApplyPlan", {
		text      = "★ 強化内容を確定する（確認画面へ）",
		x         = 626,
		y         = 506,
		width     = 214,
		height    = 26,
		fontScale = 0.76,
		style     = "success",
		onClick   = function()
			if AL.TrainModel.applyBtnWin and AL.TrainRawWin then
				PressRawButtonByWin(AL.TrainRawWin, AL.TrainModel.applyBtnWin)
			else
				AL.SwitchTrainToStandard()
			end
		end,
	})
end

function AL.GetVisibleTrainOption(rowSlot)
	local tm = AL.TrainModel
	local idx = ((tm.optPage or 1) - 1) * AL.TRAIN_ITEM_SLOTS + rowSlot
	return tm.options[idx]
end

function AL.RefreshTrainUI()
	local win = AL.TrainWindowName
	if not DoesWindowNameExist(win) then
		return
	end
	local UI = Artemis.UI
	local tm = AL.TrainModel
	if not UI then return end

	local curSc = AL.GetWindowScale()
	for idx, scVal in ipairs(AL.SCALE_CHOICES) do
		UI.SetButtonStyle(win .. "BtnScale" .. idx, (math.abs(curSc - scVal) < 0.01) and "primary" or "default", string.format("%d%%", math.floor(scVal * 100 + 0.5)))
	end

	-- Top Left Summary
	UI.SetText(win .. "SumLine1", "対象ペット: " .. tostring(tm.petName or "---"), { r = 244, g = 247, b = 250 })
	local ptStr = (tm.pointsRemaining ~= nil) and string.format("%d pt", tm.pointsRemaining) or "サーバー画面参照"
	local slStr = (tm.slotsCur ~= nil) and string.format("%d ➔ %d", tm.slotsCur, tm.slotsTarget or tm.slotsCur) or "--"
	UI.SetText(win .. "SumLine2", string.format("残り訓練ポイント: %s   |   スロット変化: %s", ptStr, slStr), { r = 250, g = 204, b = 21 })

	local rSum = tonumber(tm.resProjectedSum)
	if rSum and rSum > 0 then
		UI.SetText(win .. "SumLine3", string.format("5属性抵抗合計: %d / 365 （上限残り: %d）", rSum, math.max(0, 365 - rSum)), { r = 125, g = 211, b = 252 })
	else
		UI.SetText(win .. "SumLine3", "5属性抵抗合計: ロア閲覧時または抵抗カテゴリ選択時に自動計算 (/ 365)", { r = 148, g = 163, b = 184 })
	end

	-- Top Right Live Player Taming/Lore Safety Checker
	local isRisk, tamingV, loreV, estReq = AL.EvaluateSlotControlSafety(tm.slotsCur, tm.slotsTarget)
	UI.SetText(
		win .. "SafetySkills",
		string.format("自キャラスキル: Animal Taming %.1f  /  Animal Lore %.1f", tamingV, loreV),
		{ r = 226, g = 232, b = 240 }
	)
	if isRisk then
		UI.ApplyStyle(win .. "SafetyCardBG", { r = 46, g = 16, b = 20, a = 0.95 })
		UI.ApplyStyle(win .. "SafetyCardBorder", { r = 248, g = 82, b = 82, a = 1.0 })
		UI.SetText(win .. "SafetyTitle", "■ 警告：スロット増加後の制御スキル不足リスク", { r = 252, g = 165, b = 165 })
		UI.SetText(
			win .. "SafetyVerdict",
			string.format("目安 Taming %.1f 以上推奨 — 命令失敗・制御不能の恐れあり！", estReq),
			{ r = 248, g = 113, b = 113 }
		)
	else
		UI.ApplyStyle(win .. "SafetyCardBG", { r = 14, g = 28, b = 34, a = 0.94 })
		UI.ApplyStyle(win .. "SafetyCardBorder", { r = 52, g = 198, b = 142, a = 0.94 })
		UI.SetText(win .. "SafetyTitle", "■ 自キャラ Taming / Lore 制御スキル安全判定", { r = 134, g = 239, b = 172 })
		UI.SetText(win .. "SafetyVerdict", "制御スキル充足：強化後も安定制御圏内です", { r = 134, g = 239, b = 172 })
	end

	-- Left Pane Categories
	for cIdx = 1, AL.TRAIN_CAT_SLOTS do
		local cBtn = win .. "CatBtn" .. cIdx
		local cat = tm.categories[cIdx]
		if cat then
			WindowSetShowing(cBtn, true)
			UI.SetButtonStyle(cBtn, (tm.activeCatIdx == cIdx) and "primary" or "default", cat.label)
		else
			WindowSetShowing(cBtn, false)
		end
	end

	-- Right Pane Option Rows
	local maxP = math.max(1, math.ceil(#tm.options / AL.TRAIN_ITEM_SLOTS))
	WindowSetShowing(win .. "BtnOptPrev", (tm.optPage > 1) or (tm.prevPageBtnWin ~= nil))
	WindowSetShowing(win .. "BtnOptNext", (tm.optPage < maxP) or (tm.nextPageBtnWin ~= nil))

	for rIdx = 1, AL.TRAIN_ITEM_SLOTS do
		local rpfx = win .. "OptRow" .. rIdx
		local opt = AL.GetVisibleTrainOption(rIdx)
		if opt then
			WindowSetShowing(rpfx .. "Card", true)
			WindowSetShowing(rpfx .. "Title", true)
			WindowSetShowing(rpfx .. "Detail", true)
			local hasAction = (opt.btn1Win ~= nil or opt.btn2Win ~= nil)
			UI.SetText(rpfx .. "Title", opt.title, hasAction and { r = 244, g = 247, b = 250 } or { r = 136, g = 148, b = 166 })
			UI.SetText(rpfx .. "Detail", opt.detail, hasAction and { r = 186, g = 210, b = 236 } or { r = 120, g = 132, b = 150 })

			if opt.btn1Win and opt.btn2Win then
				WindowSetShowing(rpfx .. "Btn1", true)
				WindowSetShowing(rpfx .. "Btn2", true)
				UI.SetButtonStyle(rpfx .. "Btn1", "default", "詳細/-")
				UI.SetButtonStyle(rpfx .. "Btn2", "primary", "選択/+")
			elseif opt.btn1Win then
				WindowSetShowing(rpfx .. "Btn1", false)
				WindowSetShowing(rpfx .. "Btn2", true)
				UI.SetButtonStyle(rpfx .. "Btn2", "primary", "選択/強化")
			else
				WindowSetShowing(rpfx .. "Btn1", false)
				WindowSetShowing(rpfx .. "Btn2", false)
			end
		else
			WindowSetShowing(rpfx .. "Card", false)
			WindowSetShowing(rpfx .. "Title", false)
			WindowSetShowing(rpfx .. "Detail", false)
			WindowSetShowing(rpfx .. "Btn1", false)
			WindowSetShowing(rpfx .. "Btn2", false)
		end
	end

	WindowSetShowing(win .. "BtnResetPlan", tm.resetBtnWin ~= nil)
	UI.SetButtonStyle(win .. "BtnApplyPlan", tm.applyBtnWin and "success" or "warning", tm.applyBtnWin and "★ 強化内容を確定する（確認画面へ）" or "標準ガンプで確定操作を開く")
end

----------------------------------------------------------------
-- 10. GenericGumpBridge Hooks & FastTick Lifecycle
----------------------------------------------------------------
local function BuildGumpStateSignature(data, onlyVisible)
	if type(data) ~= "table" or not data.windowName or not DoesWindowNameExist(data.windowName) then
		return nil
	end
	local rawWin = data.windowName
	local parts = { tostring(data), rawWin }
	local seenBase = {}
	if type(data.Labels) == "table" then
		local keys = {}
		for k, lData in pairs(data.Labels) do
			if type(lData) == "table" then
				table.insert(keys, k)
			end
		end
		table.sort(keys, function(a, b)
			local na, nb = tonumber(a), tonumber(b)
			if na and nb then
				return na < nb
			end
			return tostring(a) < tostring(b)
		end)
		local count = 0
		for i = 1, #keys do
			local k = keys[i]
			local lData = data.Labels[k]
			local lwName = lData.windowName
			if lwName and lwName ~= "" then
				seenBase[string.gsub(lwName, "ChildLabel$", "")] = true
			end
			if not onlyVisible or (lwName and IsVisibleOnActiveGumpPage(lwName, rawWin)) then
				count = count + 1
				table.insert(parts, tostring(k) .. ":" .. tostring(lData.tid or "") .. ":" .. ExtractLabelTextUtf8(lData))
			end
		end
		table.insert(parts, "#L=" .. tostring(count))
	end
	-- Also include non-TID plain-text labels (Pet Name, Slots, Base Damage, Barding) so re-loring another creature always triggers!
	local extraTbl = GenericGump and GenericGump.LabelsByWindow and GenericGump.LabelsByWindow[rawWin]
	if type(extraTbl) == "table" then
		local eCount = 0
		for eIdx, tv in ipairs(extraTbl) do
			local wName = (type(tv) == "table" and tv.windowName) or (type(tv) == "string" and tv) or nil
			local bWin = wName and string.gsub(wName, "ChildLabel$", "") or nil
			if wName and bWin and not seenBase[bWin] and DoesWindowNameExist(wName) then
				if not onlyVisible or IsVisibleOnActiveGumpPage(wName, rawWin) then
					local lblWin = DoesWindowNameExist(bWin .. "ChildLabel") and (bWin .. "ChildLabel") or wName
					local txtW = LabelGetText and LabelGetText(lblWin) or nil
					local txt = CleanGumpWString(txtW)
					if txt ~= "" then
						eCount = eCount + 1
						table.insert(parts, "E" .. tostring(eIdx) .. ":" .. txt)
					end
				end
			end
		end
		if eCount > 0 then
			table.insert(parts, "#E=" .. tostring(eCount))
		end
	end
	return table.concat(parts, "|")
end

function AL.OnLoreGumpArrived(gumpID, data)
	if gumpID ~= AL.GUMP_ANIMAL_LORE then
		return
	end
	AL._LastLoreSig = BuildGumpStateSignature(data, false)
	AL.LoreSessionStandard = (AL.GetLoreDisplayMode() == "standard")
	AL.ParseAnimalLoreGump(data)
	if AL.LoreSessionStandard then
		AL.CloseLoreWindow()
		if data and data.windowName then
			ShowRawGumpInFront(gumpID, data.windowName)
		end
	else
		if data and data.windowName then
			HideRawGump(gumpID, data.windowName)
		end
		AL.EnsureLoreWindowCreated()
		local firstShow = not WindowGetShowing(AL.LoreWindowName)
		WindowSetShowing(AL.LoreWindowName, true)
		AL.ApplyWindowScaleTo(AL.LoreWindowName, AL.LORE_W, AL.LORE_H, firstShow)
		AL.RefreshLoreUI()
	end
end

function AL.OnOtherGumpArrived(gumpID, data)
	local kind, preTexts = AL.ClassifyDynamicPetGump(gumpID, data)
	if kind == "confirm" then
		-- Safety guarantee: always bring server Yes/No confirmation gump to front!
		if data and data.windowName then
			ShowRawGumpInFront(gumpID, data.windowName)
		end
		return
	elseif kind == "progress" then
		AL.ParseProgressSubGump(gumpID, data, preTexts)
		return
	elseif kind == "planner" then
		AL._LastTrainSig = BuildGumpStateSignature(data, true)
		AL.ParsePetTrainingGump(gumpID, data)
		if AL.TrainSessionStandard or AL.GetTrainingDisplayMode() == "standard" then
			AL.CloseTrainWindow(false)
			if data and data.windowName then
				ShowRawGumpInFront(gumpID, data.windowName)
			end
		else
			if data and data.windowName then
				HideRawGump(gumpID, data.windowName)
			end
			AL.EnsureTrainWindowCreated()
			local firstShow = not WindowGetShowing(AL.TrainWindowName)
			WindowSetShowing(AL.TrainWindowName, true)
			AL.ApplyWindowScaleTo(AL.TrainWindowName, AL.TRAIN_W, AL.TRAIN_H, firstShow)
			AL.RefreshTrainUI()
		end
	end
end

function AL.OnGumpTick()
	AL.CaptureLiveCandidates()
	AL.ScanTrainingJournal()

	-- Auto-target pending mobile when Animal Lore was requested from Pet HP Bar context menu
	if AL._PendingSkillTargetId and AL._PendingSkillTargetId > 0 then
		local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
		if now > (AL._PendingSkillTargetExpire or 0) then
			AL._PendingSkillTargetId = 0
			AL._PendingSkillTargetExpire = 0
		elseif WindowData and WindowData.Cursor and WindowData.Cursor.target == true and HandleSingleLeftClkTarget then
			local targetMid = AL._PendingSkillTargetId
			AL._PendingSkillTargetId = 0
			AL._PendingSkillTargetExpire = 0
			pcall(HandleSingleLeftClkTarget, targetMid)
		end
	end

	-- Guard shared "target_portrait" texture if TargetWindow switched to a different monster while Lore window is open
	if AL._PortraitActiveId ~= 0 and IsTargetWindowUsingMonsterPortraitForOther(AL._PortraitActiveId) then
		if DoesWindowNameExist(AL.LoreWindowName) and WindowGetShowing(AL.LoreWindowName) and AL.CurrentLore then
			AL.BindLorePortraitOrIcon(AL.LoreWindowName, AL.CurrentLore, true)
		else
			AL.ReleasePortrait()
		end
	elseif AL._PortraitRetryTicks and AL._PortraitRetryTicks > 0 then
		AL._PortraitRetryTicks = AL._PortraitRetryTicks - 1
		if AL._PortraitActiveId ~= 0 and DoesWindowNameExist(AL.LoreWindowName) and WindowGetShowing(AL.LoreWindowName) and AL.CurrentLore then
			AL.BindLorePortraitOrIcon(AL.LoreWindowName, AL.CurrentLore, true)
		end
	end

	-- Retry ObjectInfo / 3D Portrait population if wild mobile ObjectInfo arrived 1 tick after Gump 475
	if AL._ObjInfoRetryTicks and AL._ObjInfoRetryTicks > 0 then
		AL._ObjInfoRetryTicks = AL._ObjInfoRetryTicks - 1
		if AL.CurrentLore and AL.CurrentLore.mobileId and AL.CurrentLore.mobileId > 0 then
			if AL.PopulateAppearanceFromMobile(AL.CurrentLore) then
				AL._ObjInfoRetryTicks = 0
				if DoesWindowNameExist(AL.LoreWindowName) and WindowGetShowing(AL.LoreWindowName) then
					AL.RefreshLoreUI()
				end
			end
		end
	end

	-- Detect in-place Gump 475 refresh (e.g., re-loring another creature while Gump 475 remained parked)
	if GumpData and GumpData.Gumps and GumpData.Gumps[AL.GUMP_ANIMAL_LORE] then
		local loreData = GumpData.Gumps[AL.GUMP_ANIMAL_LORE]
		local curLoreSig = BuildGumpStateSignature(loreData, false)
		if curLoreSig and curLoreSig ~= AL._LastLoreSig then
			AL.OnLoreGumpArrived(AL.GUMP_ANIMAL_LORE, loreData)
		elseif not curLoreSig then
			AL._LastLoreSig = nil
		end
	else
		AL._LastLoreSig = nil
	end

	-- Detect client-side page switches or server refreshes on active Pet Training Planner gump
	if AL.TrainGumpId then
		local tData = (GumpData and GumpData.Gumps) and GumpData.Gumps[AL.TrainGumpId] or nil
		local curTrainSig = BuildGumpStateSignature(tData, true)
		if curTrainSig then
			if curTrainSig ~= AL._LastTrainSig then
				AL._LastTrainSig = curTrainSig
				if not AL.TrainSessionStandard and AL.GetTrainingDisplayMode() == "artemis" then
					AL.ParsePetTrainingGump(AL.TrainGumpId, tData)
					if DoesWindowNameExist(AL.TrainWindowName) and WindowGetShowing(AL.TrainWindowName) then
						AL.RefreshTrainUI()
					end
				end
			end
		else
			-- Underlying server training gump closed (e.g. after confirmation or server timeout)
			AL.TrainGumpId = nil
			AL.TrainRawWin = nil
			AL._LastTrainSig = nil
			AL.TrainSessionStandard = false
			if DoesWindowNameExist(AL.TrainWindowName) and WindowGetShowing(AL.TrainWindowName) then
				AL.CloseTrainWindow(false)
			end
		end
	end

	-- Re-check active Progress Sub-Gumps if labels updated in-place
	for gId, rWin in pairs(AL.ProgressSubGumps) do
		if rWin and DoesWindowNameExist(rWin) and GumpData and GumpData.Gumps and GumpData.Gumps[gId] then
			AL.ParseProgressSubGump(gId, GumpData.Gumps[gId], nil)
		elseif not rWin or not DoesWindowNameExist(rWin) then
			AL.ProgressSubGumps[gId] = nil
		end
	end
end

function AL.Initialize()
	AL.GetLoreDisplayMode()
	AL.GetTrainingDisplayMode()
	AL.GetShowPetBarGauge()
	AL.GetShowCAHData()
	AL.LoadSpeciesOverrides()
	AL.EnsurePlayerSkillsRegistered()

	-- Safely hook HandleSingleLeftClkTarget once so targeting any pet HP bar / mobile / handle with Animal Lore captures exact mobileId!
	if not AL._HookedLeftClkTarget and type(HandleSingleLeftClkTarget) == "function" then
		AL._HookedLeftClkTarget = true
		local origHandleSingleLeftClkTarget = HandleSingleLeftClkTarget
		HandleSingleLeftClkTarget = function(targetId, ...)
			if targetId and tonumber(targetId) and tonumber(targetId) > 0 then
				pcall(AL.RecordCandidateMobile, tonumber(targetId))
			end
			return origHandleSingleLeftClkTarget(targetId, ...)
		end
	end

	if Artemis.Scheduler then
		Artemis.Scheduler.Register("AnimalLoreFast", "fast", AL.OnGumpTick)
	end
end

function AL.Shutdown()
	AL.CloseSpeciesPicker()
	AL.ReleasePortrait()
	if Artemis.Scheduler then
		Artemis.Scheduler.Unregister("AnimalLoreFast")
	end
	if DoesWindowNameExist(AL.SpeciesPickerWindowName) then
		DestroyWindow(AL.SpeciesPickerWindowName)
	end
	if DoesWindowNameExist(AL.LoreWindowName) then
		DestroyWindow(AL.LoreWindowName)
	end
	if DoesWindowNameExist(AL.TrainWindowName) then
		DestroyWindow(AL.TrainWindowName)
	end
end
