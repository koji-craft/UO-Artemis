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
AL.TrainHistoryWindowName  = "ArtemisPetTrainHistoryWindow"
AL.SpeciesPickerWindowName = "ArtemisPetSpeciesPickerWindow"

AL.LORE_W   = 968
AL.LORE_H   = 552
AL.TRAIN_W  = 1080
AL.TRAIN_H  = 556
AL.HIST_W   = 496
AL.HIST_H   = 404
AL.HIST_ROWS = 12
AL.TrainHistoryPage = 1
AL.PICKER_W = 748
AL.PICKER_H = 402
AL.PICKER_SLOTS     = 28
AL.PICKER_MAX_PILLS = 7

AL.PickerCategory        = "all"
AL.PickerPage            = 1
AL._PickerVisibleKeys    = {}
AL._PickerPageValues     = {}
AL._PickerTooltipCache   = {}

AL.GUMP_ANIMAL_LORE        = 475
AL.GUMP_PET_TRAIN_MENU     = 999137
AL.GUMP_PET_TRAIN_CONFIRM  = 999138
AL.GUMP_PET_TRAIN_PROGRESS = 999139
AL.GUMP_PET_TRAIN_INFO     = 999140
AL.GUMP_PET_TRAIN_PLAN     = 999141
AL.PORTRAIT_TEX            = "target_portrait"

AL.SCALE_CHOICES = { 0.70, 0.80, 0.90, 1.00 }
AL.DEFAULT_SCALE = 1.00

AL.SKILL_SLOTS      = 10
AL.ABILITY_SLOTS    = 6
AL.TRAIN_CAT_SLOTS  = 8
AL.TRAIN_ITEM_SLOTS = 12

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
AL.CurrentLore           = nil
AL.PinnedLore            = nil
AL._LastLoreSig          = ""
AL._LoreDirtyAfterTrain  = false
AL._StalePreTrainLoreWin = nil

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
AL.TrainSession        = {
	petKey       = "",
	appliedCount = 0,
	history      = {}, -- ring list (max 20) of { seq, prop, beforeVal, afterVal, costPt }
	pending      = nil, -- { prop, beforeVal, afterVal, costPt, ts }
	lastPoints   = nil,
}
AL.TrainModel          = {
	viewMode        = "list", -- "list" | "detail"
	petName         = "",
	pointsRemaining = nil,
	slotsCur        = nil,
	slotsTarget     = nil,
	resProjectedSum = nil,
	categories      = {},
	activeCatIdx    = 1,
	options         = {},
	optPage         = 1,
	cancelBtnWin    = nil,
	infoBtnWin      = nil,
	planBtnWin      = nil,
	prevPageBtnWin  = nil,
	nextPageBtnWin  = nil,
	detail          = {
		propName     = "",
		weightStr    = "",
		descText     = "",
		requirements = {},
		coeffStr     = "",
		pointsRem    = nil,
		intensityStr = "",
		intensityCur = nil,
		intensityMax = nil,
		resultLabel  = "",
		resultValStr = "",
		basePropName = "",
		baseValStr   = "",
		entryPoints  = nil,
		stepBtns     = {},
		backBtnWin   = nil,
		trainBtnWin  = nil,
	},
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
	if DoesWindowNameExist(AL.TrainHistoryWindowName) then
		AL.ApplyWindowScaleTo(AL.TrainHistoryWindowName, AL.HIST_W, AL.HIST_H, true)
		if WindowGetShowing(AL.TrainHistoryWindowName) then
			AL.RefreshTrainHistoryUI()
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

local function CloseRawGumpOnServer(gumpID, rawWin)
	if not rawWin or rawWin == "" then
		local _, foundWin = GetRawGumpEntry(gumpID)
		rawWin = foundWin
	end
	if rawWin and rawWin ~= "" and DoesWindowNameExist(rawWin) then
		local winId = WindowGetId and tonumber(WindowGetId(rawWin)) or 0
		if winId and winId ~= 0 and GenericGumpOnRClicked then
			pcall(GenericGumpOnRClicked, winId)
		end
		if DoesWindowNameExist(rawWin) and DestroyWindow then
			pcall(DestroyWindow, rawWin)
		end
	end
	if gumpID then
		if GumpsParsing and GumpsParsing.ParsedGumps then
			GumpsParsing.ParsedGumps[gumpID] = nil
		end
		if GumpsParsing and GumpsParsing.ToShow then
			GumpsParsing.ToShow[gumpID] = nil
		end
		if GumpData and GumpData.Gumps and GumpData.Gumps[gumpID] then
			local curW = GumpData.Gumps[gumpID].windowName
			if not curW or not DoesWindowNameExist(curW) then
				GumpData.Gumps[gumpID] = nil
			end
		end
	end
	if gumpID == AL.GUMP_ANIMAL_LORE then
		AL._LastLoreSig = nil
	end
end

-- Closes any hidden (Artemis-parked) raw Gump 475 on the server so UO never locks
-- Animal Lore or other skills ("You must wait a few moments to use another skill.").
-- Safe no-op in Original mode (raw 475 visible), on 454x240 confirmation dialogs,
-- and while a target cursor is active (unless forceDuringCursor == true on Shutdown).
function AL.CloseHiddenRawLoreIfParked(forceDuringCursor)
	if not forceDuringCursor and WindowData and WindowData.Cursor and WindowData.Cursor.target == true then
		return false
	end
	local data, rawWin = GetRawGumpEntry(AL.GUMP_ANIMAL_LORE)
	if not rawWin or not DoesWindowNameExist(rawWin) then
		return false
	end
	if WindowGetShowing and WindowGetShowing(rawWin) then
		return false
	end
	if AL.IsLoreConfirmationDialog and AL.IsLoreConfirmationDialog(data) then
		return false
	end
	CloseRawGumpOnServer(AL.GUMP_ANIMAL_LORE, rawWin)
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

		local bodyDesc, colorName, tier, odds, isKnownHue = CAH.LookupAppearanceInfo(model.speciesKey, model.bodyId, model.hueId)
		model.cahBodyDesc   = bodyDesc
		model.cahColorName  = colorName
		model.cahTier       = tier
		model.cahOdds       = odds
		model.cahIsKnownHue = (isKnownHue == true)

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
	if wName and wName ~= "" and LabelGetText then
		-- BUG-594: Never call LabelGetText on parent GenericGumpN / non-label windows
		local lblWin = nil
		if GenericGump and GenericGump.ResolveSafeLabelWindow then
			lblWin = GenericGump.ResolveSafeLabelWindow(wName)
		else
			local cWin = wName .. "ChildLabel"
			if DoesWindowNameExist(cWin) then
				lblWin = cWin
			elseif DoesWindowNameExist(wName) and string.match(wName, "^GenericGump%d+$") == nil then
				lblWin = wName
			end
		end
		if lblWin then
			local okL, liveW = pcall(LabelGetText, lblWin)
			if okL and type(liveW) == "wstring" and liveW ~= L"" then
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
	local numTid = tonumber(labelData.tid)
	if numTid and numTid > 0 and GetStringFromTid then
		local rawTidW = nil
		if GenericGump and GenericGump.SafeReplaceTokens then
			rawTidW = GenericGump.SafeReplaceTokens(numTid, labelData.tidParms)
		else
			local okT, baseW = pcall(GetStringFromTid, numTid)
			if okT and type(baseW) == "wstring" and baseW ~= L"" then
				rawTidW = baseW
			end
		end
		if rawTidW and rawTidW ~= L"" then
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

-- BUG-074: Only these 9 schools can appear as standalone Magical Abilities under Lore & Knowledge
local MAGICAL_ABILITY_SKILL_KEYS = {
	magery       = true,
	necromancy   = true,
	chivalry     = true,
	bushido      = true,
	ninjitsu     = true,
	mysticism    = true,
	spellweaving = true,
	poisoning    = true,
	discordance  = true,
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
		or string.find(textUtf8, "食べ物の好み", 1, true)
		or string.find(textUtf8, "好みの食べ物", 1, true)
		or string.find(textUtf8, "好きな食べ物", 1, true)
		or string.find(textUtf8, "好物", 1, true)
		or string.find(textUtf8, "食性", 1, true) then
		return "food"
	elseif tid == 3001033 or tid == 1049569 or low == "pack instincts"
		or string.find(textUtf8, "グループパワー", 1, true) or string.find(textUtf8, "群れの本能", 1, true) then
		return "pack"
	elseif tid == 1157505
		or string.find(low, "pet advancement", 1, true)
		or string.find(textUtf8, "ペットの進化", 1, true)
		or string.find(textUtf8, "ペット進化", 1, true) then
		return "advancement"
	elseif tid ~= 1157487 and tid ~= 1157483 and tid ~= 1157485 and tid ~= 1157492
		and not string.find(textUtf8, "開始", 1, true)
		and not string.find(low, "begin", 1, true)
		and not string.find(textUtf8, "メニュー", 1, true)
		and not string.find(textUtf8, "オプション", 1, true)
		and not string.find(low, "option", 1, true)
		and not string.find(low, "menu", 1, true)
		and (string.find(low, "pet training", 1, true) or string.find(low, "animal training", 1, true)
			or string.find(textUtf8, "ペット訓練", 1, true) or string.find(textUtf8, "動物訓練", 1, true)) then
		return "training"
	elseif tid == 3001034 or low == "misc" or low == "miscellaneous" or textUtf8 == "その他" then
		return "misc"
	elseif tid == 1157472 or tid == 1157473 or tid == 1157474 or tid == 1157475
		or string.find(low, "magical abilit", 1, true) or string.find(low, "special abilit", 1, true)
		or string.find(low, "special move", 1, true) or string.find(low, "area effect", 1, true)
		or string.find(textUtf8, "マジック能力", 1, true) or string.find(textUtf8, "魔法能力", 1, true)
		or string.find(textUtf8, "特別能力", 1, true) or string.find(textUtf8, "特殊能力", 1, true)
		or string.find(textUtf8, "スペシャルムーブ", 1, true) or string.find(textUtf8, "範囲効果", 1, true)
		or string.find(textUtf8, "範囲攻撃", 1, true) then
		return "abilities"
	end
	return nil
end

local function GetRawButtonTooltip(rawWin, btnWin)
	if not GenericGumpGetToolTipText or not btnWin or btnWin == "" or not DoesWindowNameExist(btnWin) then
		return ""
	end
	local bId = (WindowGetId and tonumber(WindowGetId(btnWin))) or 0
	if bId <= 0 and rawWin and DoesWindowNameExist(rawWin) then
		bId = (WindowGetId and tonumber(WindowGetId(rawWin))) or 0
	end
	local ok, wt = pcall(GenericGumpGetToolTipText, bId, btnWin)
	if ok and type(wt) == "wstring" and wt ~= L"" then
		return CleanGumpWString(wt)
	end
	return ""
end

-- Real-server verified: Gump 475 is ALSO used for 454x240 Yes/No confirmation dialogs
-- (Slot increase warning: tid 1157572 / #1157571, Cancel training confirm: tid 1158019 / #1153093).
-- These MUST NEVER be hidden or parsed as Animal Lore!
function AL.IsLoreConfirmationDialog(data)
	if type(data) ~= "table" or not data.windowName or not DoesWindowNameExist(data.windowName) then
		return false
	end
	local rawWin = data.windowName
	local gw, gh = 0, 0
	if WindowGetDimensions then
		local dw, dh = WindowGetDimensions(rawWin)
		gw = tonumber(dw) or 0
		gh = tonumber(dh) or 0
	end
	local btnCount = 0
	if type(data.Buttons) == "table" then
		for _ in pairs(data.Buttons) do btnCount = btnCount + 1 end
	end
	local function IsConfirmText(txt)
		if type(txt) ~= "string" or txt == "" then return false end
		local low = string.lower(txt)
		return string.find(txt, "消費スロットが一つ増加", 1, true)
			or string.find(txt, "残りのポイントは消滅", 1, true)
			or string.find(txt, "ペットスロットに関する警告", 1, true)
			or string.find(txt, "キャンセルの確認", 1, true)
			or (string.find(low, "control slot", 1, true) and string.find(low, "continue", 1, true))
			or string.find(low, "training process will be canceled", 1, true)
			or string.find(low, "remaining points will be lost", 1, true)
			or string.find(low, "pet slot warning", 1, true)
			or string.find(low, "confirm cancel", 1, true)
	end

	local lblCount = 0
	local hasCenterTid = false
	if type(data.Labels) == "table" then
		for _, ld in pairs(data.Labels) do
			lblCount = lblCount + 1
			if type(ld) == "table" then
				local tid = tonumber(ld.tid) or 0
				if tid == 1157572 or tid == 1158019 or tid == 1157571 or tid == 1153093 or tid == 1157502 or tid == 1157503 then
					return true
				end
				if tid == 1114513 then
					hasCenterTid = true
				end
				if IsConfirmText(ExtractLabelTextUtf8(ld)) then
					return true
				end
			end
		end
	end
	-- Also check GenericGump.LabelsByWindow in case text exists only on child label widgets
	local extraLbls = GenericGump and GenericGump.LabelsByWindow and GenericGump.LabelsByWindow[rawWin]
	if type(extraLbls) == "table" then
		for _, tv in ipairs(extraLbls) do
			local wName = (type(tv) == "table" and tv.windowName) or (type(tv) == "string" and tv) or nil
			local baseW = wName and string.gsub(wName, "ChildLabel$", "") or nil
			if wName and baseW and DoesWindowNameExist(wName) then
				local lblWin = DoesWindowNameExist(baseW .. "ChildLabel") and (baseW .. "ChildLabel") or wName
				local txtW = LabelGetText and LabelGetText(lblWin) or nil
				if IsConfirmText(CleanGumpWString(txtW)) then
					return true
				end
			end
		end
	end
	-- Official confirm dialogs use tid 1114513 + <=2 buttons & <=6 labels (Animal Lore has 16..24 buttons & 80+ labels)
	if hasCenterTid and btnCount <= 2 and lblCount <= 6 then
		return true
	end
	-- Geometry fallback: standard Lore is ~310x349 with 20+ labels; Confirm dialog is ~454x240 with <=2 buttons & <=6 labels
	if gw >= 380 and gh > 100 and gh <= 280 and btnCount <= 2 and lblCount <= 6 then
		return true
	end
	return false
end

-- Strictly identifies ONLY the harmless 454x240 "Pet Slot Warning" dialog (tid 1157572 / #1157571)
-- shown once when opening the Pet Training Menu. Pressing "Yes" only opens Gump 999137 and
-- NEVER increases control slots or spends points (actual commit always occurs in Gump 999138).
-- NEVER matches Cancel Training confirmation (tid 1158019 / #1153093)!
function AL.IsSlotWarningDialog(data)
	if type(data) ~= "table" or not data.windowName or not DoesWindowNameExist(data.windowName) then
		return false
	end
	local rawWin = data.windowName
	local isSlotWarn = false
	local isCancelConfirm = false

	local function InspectText(txt)
		if type(txt) ~= "string" or txt == "" then return end
		local low = string.lower(txt)
		if string.find(txt, "残りのポイントは消滅", 1, true)
			or string.find(txt, "キャンセルの確認", 1, true)
			or string.find(low, "training process will be canceled", 1, true)
			or string.find(low, "remaining points will be lost", 1, true)
			or string.find(low, "confirm cancel", 1, true) then
			isCancelConfirm = true
		elseif string.find(txt, "ペットスロットに関する警告", 1, true)
			or string.find(txt, "消費スロットが一つ増加", 1, true)
			or string.find(low, "pet slot warning", 1, true)
			or (string.find(low, "control slot", 1, true) and string.find(low, "continue", 1, true)) then
			isSlotWarn = true
		end
	end

	if type(data.Labels) == "table" then
		for _, ld in pairs(data.Labels) do
			if type(ld) == "table" then
				local tid = tonumber(ld.tid) or 0
				if tid == 1158019 or tid == 1153093 then
					isCancelConfirm = true
				elseif tid == 1157572 or tid == 1157571 then
					isSlotWarn = true
				end
				InspectText(ExtractLabelTextUtf8(ld))
			end
		end
	end
	local extraLbls = GenericGump and GenericGump.LabelsByWindow and GenericGump.LabelsByWindow[rawWin]
	if type(extraLbls) == "table" then
		for _, tv in ipairs(extraLbls) do
			local wName = (type(tv) == "table" and tv.windowName) or (type(tv) == "string" and tv) or nil
			local baseW = wName and string.gsub(wName, "ChildLabel$", "") or nil
			if wName and baseW and DoesWindowNameExist(wName) then
				local lblWin = DoesWindowNameExist(baseW .. "ChildLabel") and (baseW .. "ChildLabel") or wName
				local txtW = LabelGetText and LabelGetText(lblWin) or nil
				InspectText(CleanGumpWString(txtW))
			end
		end
	end

	if isCancelConfirm then
		return false
	end
	return isSlotWarn
end

function AL.TryAutoSkipSlotWarning(gumpID, data)
	if not AL.IsSlotWarningDialog(data) then
		return false
	end
	if AL.TrainSessionStandard or AL.GetTrainingDisplayMode() ~= "artemis" then
		return false
	end
	local rawWin = data and data.windowName
	if not rawWin or not DoesWindowNameExist(rawWin) then
		return false
	end
	if AL._LastAutoSkippedSlotWarnWin == rawWin then
		HideRawGump(gumpID, rawWin)
		return true
	end
	-- Locate the left "Yes / はい" button (k=1, x ~ 70, strictly left of Cancel at x ~ 235)
	local yesBtnWin = nil
	local bestX = 999999
	local seenBtn = {}
	local function scanBtns(tbl)
		if type(tbl) ~= "table" then return end
		for _, bWin in pairs(tbl) do
			if type(bWin) == "string" and not seenBtn[bWin] and DoesWindowNameExist(bWin) then
				seenBtn[bWin] = true
				local rx = GetGumpRelativeCoords(bWin, rawWin)
				if rx and rx < 180 and rx < bestX then
					bestX = rx
					yesBtnWin = bWin
				end
			end
		end
	end
	scanBtns(data.Buttons)
	if GenericGump and GenericGump.ButtonsByWindow then
		scanBtns(GenericGump.ButtonsByWindow[rawWin])
	end
	if not yesBtnWin and type(data.Buttons) == "table" and type(data.Buttons[1]) == "string" and DoesWindowNameExist(data.Buttons[1]) then
		yesBtnWin = data.Buttons[1]
	end
	if not yesBtnWin then
		return false
	end
	AL._LastAutoSkippedSlotWarnWin = rawWin
	HideRawGump(gumpID, rawWin)
	PressRawButtonByWin(rawWin, yesBtnWin)
	return true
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

	-- Collect ALL labels across ALL pages in exact 1-to-1 server packet order WITHOUT duplicating data.Labels + LabelsByWindow!
	-- Real-server verified: data.Labels[k].windowName points to parent GenericGumpN (coords 0,0, value labels empty),
	-- whereas GenericGump.LabelsByWindow[rawWin][1..N] contains ALL N child widgets in exact 1-to-1 order (k == eIdx)
	-- with real child window names, real (x, y) coordinates, and every dynamic value text!
	local orderedLabels = {}
	local extraTbl = GenericGump and GenericGump.LabelsByWindow and GenericGump.LabelsByWindow[rawWin]

	if type(extraTbl) == "table" and #extraTbl > 0 then
		local seenBase = {}
		local dataLabels = (type(data.Labels) == "table") and data.Labels or nil
		for eIdx, tv in ipairs(extraTbl) do
			local wName = (type(tv) == "table" and tv.windowName) or (type(tv) == "string" and tv) or nil
			local baseWin = (type(wName) == "string" and wName ~= "") and string.gsub(wName, "ChildLabel$", "") or ""
			if wName and baseWin ~= "" and not seenBase[baseWin] and DoesWindowNameExist(wName) then
				seenBase[baseWin] = true
				local lblWin = DoesWindowNameExist(baseWin .. "ChildLabel") and (baseWin .. "ChildLabel")
					or (DoesWindowNameExist(wName .. "ChildLabel") and (wName .. "ChildLabel") or wName)
				local txtW = LabelGetText and LabelGetText(lblWin) or nil
				local txt = CleanGumpWString(txtW)
				local matchedTid = 0
				if dataLabels and type(dataLabels[eIdx]) == "table" then
					local ld = dataLabels[eIdx]
					local ldTid = tonumber(ld.tid) or 0
					if ldTid > 0 then
						local ldTxt = ExtractLabelTextUtf8(ld)
						if txt == "" then
							txt = ldTxt
							matchedTid = ldTid
						elseif ldTxt == "" or ldTxt == txt then
							matchedTid = ldTid
						end
					end
				end
				if txt ~= "" then
					local lx, ly, lw, lh = GetGumpRelativeCoords(baseWin, rawWin)
					table.insert(orderedLabels, {
						seq  = eIdx,
						idx  = eIdx,
						tid  = matchedTid,
						text = txt,
						win  = baseWin,
						x    = math.floor(lx + 0.5),
						y    = math.floor(ly + 0.5),
						w    = math.floor(lw + 0.5),
						h    = math.floor(lh + 0.5),
					})
				end
			end
		end
	elseif type(data.Labels) == "table" then
		-- Fallback only when GenericGump.LabelsByWindow is unavailable
		local maxIdx = 0
		for k, _ in pairs(data.Labels) do
			if type(k) == "number" and k > maxIdx then maxIdx = k end
		end
		for idx = 1, maxIdx do
			local lData = data.Labels[idx]
			if type(lData) == "table" then
				local txt = ExtractLabelTextUtf8(lData)
				if txt ~= "" then
					local wName = lData.windowName
					local lx, ly, lw, lh = 0, 0, 0, 0
					if wName and wName ~= rawWin and DoesWindowNameExist(wName) then
						lx, ly, lw, lh = GetGumpRelativeCoords(wName, rawWin)
					end
					table.insert(orderedLabels, {
						seq  = idx,
						idx  = idx,
						tid  = tonumber(lData.tid) or 0,
						text = txt,
						win  = wName,
						x    = math.floor(lx + 0.5),
						y    = math.floor(ly + 0.5),
						w    = math.floor(lw + 0.5),
						h    = math.floor(lh + 0.5),
					})
				end
			end
		end
	end

	if #orderedLabels == 0 then
		return false
	end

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
		loreAbilities    = {},
		advancementList  = {},
		abilitiesList    = {},
		trainMode         = "none", -- "none" | "untrained" | "training" | "ready"
		trainPct          = nil,
		beginTrainBtnWin  = nil,
		progressBtnWin    = nil,
		optionsBtnWin     = nil,
		cancelTrainBtnWin = nil,
	}

	-- BUG-073: UTF-8 safe helpers (never put multibyte UTF-8 chars inside Lua 5.1 [...] char classes)
	local function SplitInlineKeyValue(txt)
		if type(txt) ~= "string" or txt == "" then return nil, nil end
		local pAscii = string.find(txt, ":", 1, true)
		local pFull  = string.find(txt, "：", 1, true)
		local splitPos, sepLen
		if pAscii and (not pFull or pAscii < pFull) then
			splitPos, sepLen = pAscii, 1
		elseif pFull then
			splitPos, sepLen = pFull, string.len("：")
		else
			return nil, nil
		end
		local k = string.gsub(string.sub(txt, 1, splitPos - 1), "^%s*(.-)%s*$", "%1")
		local v = string.gsub(string.sub(txt, splitPos + sepLen), "^%s*(.-)%s*$", "%1")
		if k == "" or v == "" then return nil, nil end
		return k, v
	end

	local function IsPureNumericOrArrowText(txt)
		if type(txt) ~= "string" or txt == "" then return false end
		local norm = string.gsub(txt, "⇒", "/")
		norm = string.gsub(norm, "→", "/")
		norm = string.gsub(norm, "=>", "/")
		norm = string.gsub(norm, "%->", "/")
		return string.match(norm, "^[%d%s/%.%-~%%]+$") ~= nil
	end

	local function AddAbilityUnique(rawTxt, bucket)
		if type(rawTxt) ~= "string" then return end
		local t = string.gsub(rawTxt, "^%s*(.-)%s*$", "%1")
		if t == "" or t == "---" or string.len(t) < 2 then return end
		local tl = string.lower(t)
		if tl == "none" or t == "なし" or t == "無" then return end
		if IsPureNumericOrArrowText(t) then return end
		if DetectLoreSectionHeader(0, t) ~= nil then return end
		if tl == "misc" or tl == "miscellaneous" or tl == "next" or tl == "prev" or tl == "previous"
			or tl == "lore & knowledge" or tl == "combat ratings" or tl == "preferred foods"
			or t == "その他" or t == "次へ" or t == "前へ"
			or string.find(t, "食べ物の好み", 1, true)
			or string.find(t, "ペットの進化", 1, true)
			or string.find(t, "ペットスロット", 1, true)
			or string.find(t, "忠誠度", 1, true)
			or string.find(t, "要スキル", 1, true)
			or string.find(tl, "control slots", 1, true)
			or string.find(tl, "pet slots", 1, true)
			or string.find(tl, "min tame", 1, true) then
			return
		end
		local targetList = (bucket == "advancement") and model.advancementList or model.loreAbilities
		local dupSub = false
		for _, ex in ipairs(targetList) do
			if ex == t then dupSub = true; break end
		end
		if not dupSub then
			table.insert(targetList, t)
		end
		for _, ex in ipairs(model.abilitiesList) do
			if ex == t then return end
		end
		table.insert(model.abilitiesList, t)
	end

	-- BUG-261: Deduplicate preferred foods and pack instincts across duplicate gump label sources
	local foodSeen = {}
	local packSeen = {}
	local function AddFoodUnique(rawTxt)
		if type(rawTxt) ~= "string" then return end
		local t = string.gsub(rawTxt, "^%s*(.-)%s*$", "%1")
		if t == "" or foodSeen[t] then return end
		foodSeen[t] = true
		if model.foodText == "--" or model.foodText == "" then
			model.foodText = t
		else
			model.foodText = model.foodText .. " / " .. t
		end
	end
	local function AddPackUnique(rawTxt)
		if type(rawTxt) ~= "string" then return end
		local t = string.gsub(rawTxt, "^%s*(.-)%s*$", "%1")
		if t == "" or packSeen[t] then return end
		packSeen[t] = true
		if model.packText == "" then
			model.packText = t
		else
			model.packText = model.packText .. " / " .. t
		end
	end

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
			and not IsPureNumericOrArrowText(txt) then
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

	-- Same-row value consumer (strictly pairs left-column key at x~53 with right-column value at x~180)
	local function ConsumeSameRowValue(curIdx)
		local cur = orderedLabels[curIdx]
		local cand = orderedLabels[curIdx + 1]
		if not cand or cand.consumed or DetectLoreSectionHeader(cand.tid, cand.text) then
			return nil
		end
		if cur.y > 0 and cand.y > 0 then
			if math.abs(cand.y - cur.y) <= 10 and cand.x > cur.x + 20 then
				cand.consumed = true
				return cand
			end
			return nil
		end
		cand.consumed = true
		return cand
	end

	-- Flexible value consumer (same-row first, or immediately-below row within 24px for Loyalty / Pet Slots)
	local function ConsumeNextValue(curIdx)
		local sameRow = ConsumeSameRowValue(curIdx)
		if sameRow then
			return sameRow
		end
		local cur = orderedLabels[curIdx]
		local cand = orderedLabels[curIdx + 1]
		if not cand or cand.consumed or DetectLoreSectionHeader(cand.tid, cand.text) then
			return nil
		end
		if cur.y > 0 and cand.y > 0 then
			if cand.y > cur.y and (cand.y - cur.y) <= 26 and cand.x >= cur.x - 10 then
				cand.consumed = true
				return cand
			end
			return nil
		end
		cand.consumed = true
		return cand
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
					and not IsPureNumericOrArrowText(txt) then
					model.name = txt
					entry.consumed = true
					i = i + 1
				else
					-- Check inline "Key: Value" first (BUG-073: UTF-8 safe literal colon split)
					local inlineKey, inlineVal = SplitInlineKeyValue(txt)
					local valText = inlineVal

					-- Detect training action labels/percentages anywhere near bottom or training section
					-- Real-server verified TIDs: 1157487="ペット訓練を開始", 1157491="ペット訓練進行状況:", 1157492="訓練メニュー"
					-- (Note: 1157482 is Area Effect, NOT Begin Animal Training!)
					if tid == 1157487 or tid == 1157483
						or string.find(low, "begin animal training", 1, true)
						or string.find(txt, "動物訓練を開始", 1, true)
						or string.find(txt, "ペット訓練を開始", 1, true) then
						model.trainMode = "untrained"
						table.insert(trainingAnchorLabels, { kind = "begin", entry = entry })
						i = i + 1
					elseif tid == 1157485 or tid == 1157492
						or string.find(low, "pet training options", 1, true)
						or string.find(low, "training options", 1, true)
						or string.find(txt, "訓練メニュー", 1, true)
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

						local function GetVal(sameRowOnly)
							if valText and valText ~= "" then
								return valText
							end
							local nxt = sameRowOnly and ConsumeSameRowValue(i) or ConsumeNextValue(i)
							if nxt then
								return nxt.text
							end
							return ""
						end

						-- Control Slots (Real-server verified TID: 1115783="ペットスロット", 1049586)
						if tid == 1049586 or tid == 1115783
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
									-- e.g. "2 => 5" means current 2 slots / max 5 slots
									model.slotsCur = c1
									model.slotsMax = c2
								else
									model.slotsCur = c1
								end
							end
						-- Min Required Taming Skill (Real-server verified TID: 1157600="要スキル: ~1_VAL~")
						elseif tid == 1061644 or tid == 1157600
							or string.find(keyLow, "min tame", 1, true)
							or string.find(keyLow, "minimum tam", 1, true)
							or string.find(keyStr, "要スキル", 1, true)
							or string.find(keyStr, "必要スキル", 1, true)
							or string.find(keyStr, "テイム可能", 1, true) then
							local n1 = ParseCleanNumbers(GetVal(false))
							if n1 then
								model.minTameReq = n1
							end
						-- Loyalty (BUG-363: matches both "Loyalty" and English Cliloc "Loyalty Rating")
						elseif tid == 1049594 or string.find(keyLow, "loyalty", 1, true) or string.find(keyStr, "忠誠度", 1, true) then
							local v = GetVal(false)
							if v ~= "" and v ~= "---" then
								model.loyaltyText = v
							end
						elseif tid >= 1049595 and tid <= 1049606 then
							model.loyaltyText = txt
						-- Attributes: Hits / Stamina / Mana / STR / DEX / INT / Regen / Base Damage / Barding
						elseif tid == 1049578 or keyLow == "hits" or keyStr == "ヒットポイント" or keyLow == "hit points" then
							local v = GetVal(true)
							local n1, n2 = ParseCleanNumbers(v)
							if n1 and n2 then
								model.hitsCur, model.hitsMax = n1, n2
							elseif n1 then
								model.hitsCur, model.hitsMax = n1, n1
							end
						elseif tid == 1049579 or keyLow == "stamina" or keyStr == "スタミナ" then
							local v = GetVal(true)
							local n1, n2 = ParseCleanNumbers(v)
							if n1 and n2 then
								model.stamCur, model.stamMax = n1, n2
							elseif n1 then
								model.stamCur, model.stamMax = n1, n1
							end
						elseif tid == 1049580 or keyLow == "mana" or keyStr == "マナ" then
							local v = GetVal(true)
							local n1, n2 = ParseCleanNumbers(v)
							if n1 and n2 then
								model.manaCur, model.manaMax = n1, n2
							elseif n1 then
								model.manaCur, model.manaMax = n1, n1
							end
						elseif tid == 1049581 or tid == 1028335 or keyLow == "strength" or keyLow == "str" or keyStr == "筋力" then
							local n1 = ParseCleanNumbers(GetVal(true))
							if n1 then model.str = n1 end
						elseif tid == 1049582 or tid == 3000113 or keyLow == "dexterity" or keyLow == "dex" or keyStr == "敏捷" or keyStr == "敏捷性" then
							local n1 = ParseCleanNumbers(GetVal(true))
							if n1 then model.dex = n1 end
						elseif tid == 1049583 or tid == 3000112 or keyLow == "intelligence" or keyLow == "int" or keyStr == "知力" or keyStr == "知性" then
							local n1 = ParseCleanNumbers(GetVal(true))
							if n1 then model.int = n1 end
						elseif tid == 1075627 or string.find(keyLow, "hit point regen", 1, true) or string.find(keyStr, "ヒットポイント回復", 1, true) or keyStr == "HP回復" then
							local v = GetVal(true)
							local n1 = ParseCleanNumbers(v)
							if n1 ~= nil then
								model.regenHits = n1
							elseif v == "---" or v == "--" or v == "-" then
								model.regenHits = 0
							end
						elseif tid == 1075628 or tid == 1079411 or string.find(keyLow, "stamina regen", 1, true) or string.find(keyStr, "スタミナ回復", 1, true) then
							local v = GetVal(true)
							local n1 = ParseCleanNumbers(v)
							if n1 ~= nil then
								model.regenStam = n1
							elseif v == "---" or v == "--" or v == "-" then
								model.regenStam = 0
							end
						elseif tid == 1075629 or tid == 1079410 or string.find(keyLow, "mana regen", 1, true) or string.find(keyStr, "マナ回復", 1, true) then
							local v = GetVal(true)
							local n1 = ParseCleanNumbers(v)
							if n1 ~= nil then
								model.regenMana = n1
							elseif v == "---" or v == "--" or v == "-" then
								model.regenMana = 0
							end
						elseif tid == 1062760 or tid == 1049584 or tid == 1076750
							or keyLow == "base damage" or keyLow == "damage"
							or string.find(keyStr, "ベースダメージ", 1, true)
							or string.find(keyStr, "基本ダメージ", 1, true)
							or string.find(keyStr, "基礎ダメージ", 1, true) then
							local v = GetVal(true)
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
							local n1 = ParseCleanNumbers(GetVal(true))
							if n1 then model.bardingDiff = n1 end

						-- 5 Elements: Disambiguated cleanly between Resistances vs Attack Damage!
						-- Note: UO Gump 475 renders 0% resistance/damage as "---", so normalize dash placeholders to 0!
						elseif (section == "resistances" or section == "damage") and (
							tid == 1061646 or keyLow == "physical" or string.find(keyLow, "physical", 1, true) or string.find(keyStr, "物理", 1, true)
						) then
							local v = GetVal(true)
							local n1 = ParseCleanNumbers(v)
							if n1 == nil and (v == "---" or v == "--" or v == "-") then n1 = 0 end
							if n1 ~= nil then
								if section == "damage" then model.dmgPhys = n1 else model.resPhys = n1 end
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
							local v = GetVal(true)
							local n1 = ParseCleanNumbers(v)
							if n1 == nil and (v == "---" or v == "--" or v == "-") then n1 = 0 end
							if n1 ~= nil then
								if section == "damage" then model.dmgFire = n1 else model.resFire = n1 end
							end
						elseif (section == "resistances" or section == "damage") and (
							tid == 1061648 or keyLow == "cold" or string.find(keyStr, "冷気", 1, true)
						) then
							local v = GetVal(true)
							local n1 = ParseCleanNumbers(v)
							if n1 == nil and (v == "---" or v == "--" or v == "-") then n1 = 0 end
							if n1 ~= nil then
								if section == "damage" then model.dmgCold = n1 else model.resCold = n1 end
							end
						elseif (section == "resistances" or section == "damage") and (
							tid == 1061649 or keyLow == "poison" or keyStr == "毒" or keyStr == "毒属性" or keyStr == "毒抵抗"
						) then
							local v = GetVal(true)
							local n1 = ParseCleanNumbers(v)
							if n1 == nil and (v == "---" or v == "--" or v == "-") then n1 = 0 end
							if n1 ~= nil then
								if section == "damage" then model.dmgPois = n1 else model.resPois = n1 end
							end
						elseif (section == "resistances" or section == "damage") and (
							tid == 1061650 or keyLow == "energy" or string.find(keyStr, "エネルギー", 1, true) or keyStr == "エネ"
						) then
							local v = GetVal(true)
							local n1 = ParseCleanNumbers(v)
							if n1 == nil and (v == "---" or v == "--" or v == "-") then n1 = 0 end
							if n1 ~= nil then
								if section == "damage" then model.dmgEner = n1 else model.resEner = n1 end
							end
						elseif section == "resistances" and model.resPhys ~= nil and model.resFire == nil and model.resCold == nil then
							-- Positional safety fallback for Row 2 (Fire Resistance) inside Resistances block
							local v = GetVal(true)
							local n1 = ParseCleanNumbers(v)
							if n1 == nil and (v == "---" or v == "--" or v == "-") then n1 = 0 end
							if n1 ~= nil and n1 >= -50 and n1 <= 120 then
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
							-- Skills under Combat Ratings / Lore & Knowledge:
							-- Real-server verified: Skill rows ALWAYS have a same-row right-column value at x~180 ("90.2/100.0" or "---").
							-- Standalone entries under Page 8 "Lore & Knowledge" with NO right-column value (e.g. "Nerve Strike", "Vicious Bite", "Poisoning [毒]") are learned Abilities!
							local sameRowValObj = (section == "skills") and ConsumeSameRowValue(i) or nil
							if sameRowValObj then
								local skDef = MatchSkillDef(tid, keyStr)
								if skDef then
									local v = sameRowValObj.text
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
								end
							elseif section == "skills" and entry.x < 140 then
								-- Standalone entry on Page 8 "Lore & Knowledge" without a right-column value = Learned Ability/SpM!
								AddAbilityUnique(txt, "lore")
							elseif section == "pack" then
								if txt ~= "---" and low ~= "none" and txt ~= "なし" and txt ~= "無" and not IsPureNumericOrArrowText(txt) then
									AddPackUnique(txt)
								end
							elseif section == "food" then
								if txt ~= "---" and low ~= "none" and txt ~= "なし" and txt ~= "無"
									and not IsPureNumericOrArrowText(txt) then
									if string.find(low, "pack", 1, true) or string.find(txt, "群れ", 1, true) then
										AddPackUnique(txt)
									else
										AddFoodUnique(txt)
									end
								end
							elseif section == "advancement" then
								AddAbilityUnique(txt, "advancement")
							elseif section == "abilities" then
								AddAbilityUnique(txt, "lore")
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

	-- Pair bottom Pet Training server buttons on Gump 475 (real-server verified keys, coords & tooltips)
	-- Authentic Gump 475 (310x349) bottom buttons:
	--   Untrained:   k=2 xy=(53,290)  Begin Animal Training
	--   In Progress: k=2 xy=(215,288) Open Progress Sub-Gump (999139) [tip: "ペット訓練進行状況を確認する。"]
	--   100% Ready:  k=2 xy=(215,288) Open Progress Sub-Gump (999139)
	--                k=3 xy=(53,305)  Open Training Menu (999137) / Slot Warning (475 454x240)
	--                k=4 xy=(250,280) Cancel/Finish training stage (discard remaining pts -> 475 454x240 confirm)
	local rawBtns = {}
	local seenRawBtn = {}
	local function addBtnList(list, isIndexed)
		if type(list) ~= "table" then return end
		for k, bWin in pairs(list) do
			if type(bWin) == "string" and not seenRawBtn[bWin] and DoesWindowNameExist(bWin) then
				seenRawBtn[bWin] = true
				local bx, by, bw, bh = GetGumpRelativeCoords(bWin, rawWin)
				local tip = GetRawButtonTooltip(rawWin, bWin)
				table.insert(rawBtns, {
					key = isIndexed and tonumber(k) or nil,
					win = bWin,
					x = bx, y = by, w = bw, h = bh,
					tip = tip,
					tipLow = string.lower(tip),
				})
			end
		end
	end
	addBtnList(data.Buttons, true)
	if GenericGump and GenericGump.ButtonsByWindow then
		addBtnList(GenericGump.ButtonsByWindow[rawWin], false)
	end

	-- Pass 1: Bind by explicit tooltip and verified coordinate bands (strictly y=255..318 to EXCLUDE y=328 page-turn arrows!)
	for _, b in ipairs(rawBtns) do
		if b.y >= 255 and b.y <= 318 then
			local isCancelTip = string.find(b.tip, "キャンセル", 1, true)
				or string.find(b.tip, "消失", 1, true)
				or string.find(b.tipLow, "cancel", 1, true)
			local isProgTip = string.find(b.tip, "進行状況", 1, true)
				or string.find(b.tipLow, "progress", 1, true)

			if isCancelTip or (not model.cancelTrainBtnWin and model.trainMode == "ready" and (b.key == 4 or b.x >= 238)) then
				model.cancelTrainBtnWin = b.win
			elseif isProgTip or (not model.progressBtnWin and (model.trainMode == "training" or model.trainMode == "ready") and (b.key == 2 or (b.x >= 180 and b.x <= 238))) then
				model.progressBtnWin = b.win
			elseif not model.beginTrainBtnWin and model.trainMode == "untrained" and (b.key == 2 or (b.x >= 20 and b.x <= 120)) then
				model.beginTrainBtnWin = b.win
			elseif not model.optionsBtnWin and model.trainMode == "ready" and (b.key == 3 or (b.x >= 20 and b.x <= 120)) then
				model.optionsBtnWin = b.win
			end
		end
	end

	-- Pass 2: Distance fallback for any unbound button (strictly y=255..318 and excluding cancelTrainBtnWin!)
	for _, tItem in ipairs(trainingAnchorLabels) do
		local lbl = tItem.entry or tItem
		if lbl and lbl.y and lbl.y > 0 then
			local bestBtn, bestDist = nil, 9999
			for _, b in ipairs(rawBtns) do
				if b.win ~= model.cancelTrainBtnWin and b.y >= 255 and b.y <= 318 then
					local dy = math.abs((b.y + b.h * 0.5) - (lbl.y + math.max(8, lbl.h * 0.5)))
					local dx = math.abs(b.x - lbl.x)
					if dy <= 24 and dx <= 220 then
						local score = dy * 3 + dx * 0.25
						if score < bestDist then
							bestDist = score
							bestBtn = b.win
						end
					end
				end
			end
			if bestBtn then
				if tItem.kind == "begin" and not model.beginTrainBtnWin then
					model.beginTrainBtnWin = bestBtn
				elseif tItem.kind == "options" and not model.optionsBtnWin and bestBtn ~= model.progressBtnWin then
					model.optionsBtnWin = bestBtn
				elseif tItem.kind == "progress" and not model.progressBtnWin and bestBtn ~= model.optionsBtnWin then
					model.progressBtnWin = bestBtn
				end
			end
		end
	end

	-- Safety invariant: optionsBtnWin must NEVER point to cancelTrainBtnWin!
	if model.optionsBtnWin and model.optionsBtnWin == model.cancelTrainBtnWin then
		model.optionsBtnWin = nil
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

	-- Sync training percentage to Pet HP Bar (or clear stale bar when untrained/maxed out)
	if model.trainPct ~= nil and (model.mobileId > 0 or model.name ~= "") then
		AL.UpdatePetTrainingProgress(model.mobileId, model.name, model.trainPct, "lore")
	elseif not model.isWild and (model.trainMode == "untrained" or (model.slotsCur and model.slotsMax and tonumber(model.slotsCur) >= tonumber(model.slotsMax))) then
		if AL.ClearPetTrainingState then
			AL.ClearPetTrainingState(model.mobileId, model.name)
		end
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

function AL.ClearPetTrainingState(mobileId, petName)
	mobileId = tonumber(mobileId) or 0
	local normName = StripMobileDisplayName(petName or "")
	local changed = false
	if mobileId > 0 and AL.PetTrainingState[mobileId] then
		AL.PetTrainingState[mobileId] = nil
		changed = true
	end
	if normName ~= "" and AL.PetTrainingByName[normName] then
		AL.PetTrainingByName[normName] = nil
		changed = true
	end
	if changed then
		if mobileId > 0 then
			AL.NotifyPetBarRefresh(mobileId)
		else
			AL.NotifyAllPetBarsRefresh()
		end
	end
end

function AL.IsCurrentSessionPet(petName, mobileId)
	local sess = AL.TrainSession
	if not sess then
		return false
	end
	local mid = tonumber(mobileId) or 0
	local nm = StripMobileDisplayName(petName or "")
	if mid > 0 and sess.petKey == ("id:" .. tostring(mid)) then
		return true
	end
	if nm ~= "" and (sess.petKey == ("nm:" .. nm) or sess.petNameNorm == nm) then
		return true
	end
	return false
end

function AL.ResetTrainSession(keepPetKey)
	local sess = AL.TrainSession
	if not sess then
		return
	end
	if not keepPetKey then
		sess.petKey      = nil
		sess.petNameNorm = nil
	end
	sess.appliedCount = 0
	sess.history      = {}
	sess.pending      = nil
	sess.lastPoints   = nil
	AL.TrainHistoryPage = 1
	if AL.TrainModel then
		AL.TrainModel.pointsRemaining = nil
	end
	if DoesWindowNameExist(AL.TrainWindowName) and WindowGetShowing(AL.TrainWindowName) and AL.RefreshTrainUI then
		AL.RefreshTrainUI()
	end
	if DoesWindowNameExist(AL.TrainHistoryWindowName) and WindowGetShowing(AL.TrainHistoryWindowName) and AL.RefreshTrainHistoryUI then
		AL.RefreshTrainHistoryUI()
	end
end

function AL.EnsureTrainSessionForPet(petName, mobileId)
	local mid = tonumber(mobileId) or 0
	local nm = StripMobileDisplayName(petName or "")
	local key = (mid > 0) and ("id:" .. tostring(mid)) or ("nm:" .. nm)
	if key == "" or key == "nm:" then
		return AL.TrainSession
	end
	if AL.TrainSession.petKey ~= key then
		-- Allow seamless upgrade from name-only key to mobileId key for the same pet without losing session history
		if mid > 0 and AL.TrainSession.petKey == ("nm:" .. nm) and nm ~= "" then
			AL.TrainSession.petKey      = key
			AL.TrainSession.petNameNorm = nm
		elseif mid == 0 and nm ~= "" and AL.TrainSession.petNameNorm == nm then
			-- Keep existing mobileId-backed session for the same pet
		else
			AL.TrainSession.petKey      = key
			AL.TrainSession.petNameNorm = nm
			AL.ResetTrainSession(true)
		end
	elseif nm ~= "" and (not AL.TrainSession.petNameNorm or AL.TrainSession.petNameNorm == "") then
		AL.TrainSession.petNameNorm = nm
	end
	return AL.TrainSession
end

-- Immediately reflects a server-confirmed pet training commit ("ペットの訓練に成功しました")
-- onto AL.CurrentLore (stats, resistances, skill caps, magic schools, special abilities, SPMs, area effects)
-- because UO servers do not auto-resend Gump 475 after Gump 999138 confirmation!
local function ApplyCommitToCurrentLore(p)
	local lore = AL.CurrentLore
	if type(lore) ~= "table" or type(p) ~= "table" then
		return false
	end
	local prop = tostring(p.prop or "")
	if prop == "" then
		return false
	end
	local low = string.lower(prop)
	local rawVal = tostring(p.rawResultVal or p.afterVal or "")
	local changed = false

	local function AppendUniqueStr(list, val)
		if type(list) ~= "table" or type(val) ~= "string" or val == "" then return false end
		local vLow = string.lower(val)
		for _, ex in ipairs(list) do
			if ex == val or string.lower(tostring(ex)) == vLow then
				return false
			end
		end
		table.insert(list, val)
		return true
	end

	local function EnsureSkillInLore(skDef, minCur, newCap)
		if not skDef or not skDef.key then return false end
		lore.skills = lore.skills or {}
		lore.skillMap = lore.skillMap or {}
		local existing = lore.skillMap[skDef.key]
		if existing then
			if newCap and newCap > (tonumber(existing.cap) or 0) then
				existing.cap = newCap
				return true
			end
			if minCur and minCur > (tonumber(existing.cur) or 0) then
				existing.cur = minCur
				return true
			end
			return false
		else
			local rec = {
				key   = skDef.key,
				label = skDef.label,
				cur   = tonumber(minCur) or 0.0,
				cap   = tonumber(newCap) or 100.0,
			}
			lore.skillMap[skDef.key] = rec
			table.insert(lore.skills, rec)
			return true
		end
	end

	if p.isBinaryAbility then
		lore.loreAbilities   = lore.loreAbilities   or {}
		lore.advancementList = lore.advancementList or {}
		lore.abilitiesList   = lore.abilitiesList   or {}
		if AppendUniqueStr(lore.loreAbilities, prop) then changed = true end
		if AppendUniqueStr(lore.advancementList, prop) then changed = true end
		if AppendUniqueStr(lore.abilitiesList, prop) then changed = true end

		-- Ensure any bundled/unlocked skill appears immediately in the Skills list too
		if p.isMageryMastery then
			local mDef = MatchSkillDef(0, "magery")
			local eDef = MatchSkillDef(0, "evaluating intelligence")
			if EnsureSkillInLore(mDef, 0.0, 100.0) then changed = true end
			if EnsureSkillInLore(eDef, 0.0, 100.0) then changed = true end
		else
			local selfSk = MatchSkillDef(0, prop)
			if selfSk and MAGICAL_ABILITY_SKILL_KEYS[selfSk.key] then
				if EnsureSkillInLore(selfSk, 0.0, 100.0) then changed = true end
			end
		end
		if type(p.reqEntries) == "table" then
			for _, ent in ipairs(p.reqEntries) do
				local rLbl = type(ent) == "table" and ent.label or (type(ent) == "string" and ent) or ""
				if rLbl ~= "" then
					local rSk = MatchSkillDef(0, rLbl)
					if rSk then
						if EnsureSkillInLore(rSk, 0.0, 100.0) then changed = true end
					end
				end
			end
		end
	elseif p.isPowerScroll then
		local skDef = MatchSkillDef(0, prop)
		local nCap = ParseCleanNumbers(rawVal)
		if skDef and nCap and nCap > 0 then
			if EnsureSkillInLore(skDef, 0.0, nCap) then changed = true end
		end
	else
		-- Numeric stat / regeneration / damage / 5 resistances
		local n1, n2 = ParseCleanNumbers(rawVal)
		if string.find(prop, "ヒットポイント回復", 1, true) or prop == "HP回復" or string.find(low, "hit point regen", 1, true) then
			if n1 ~= nil then lore.regenHits = n1; changed = true end
		elseif string.find(prop, "スタミナ回復", 1, true) or string.find(low, "stamina regen", 1, true) then
			if n1 ~= nil then lore.regenStam = n1; changed = true end
		elseif string.find(prop, "マナ回復", 1, true) or string.find(low, "mana regen", 1, true) then
			if n1 ~= nil then lore.regenMana = n1; changed = true end
		elseif string.find(prop, "ヒットポイント", 1, true) or low == "hits" or low == "hit points" then
			if n1 ~= nil then
				if lore.hitsCur == nil or lore.hitsCur == lore.hitsMax then lore.hitsCur = n1 end
				lore.hitsMax = n1
				changed = true
			end
		elseif string.find(prop, "スタミナ", 1, true) or low == "stamina" then
			if n1 ~= nil then
				if lore.stamCur == nil or lore.stamCur == lore.stamMax then lore.stamCur = n1 end
				lore.stamMax = n1
				changed = true
			end
		elseif string.find(prop, "マナ", 1, true) or low == "mana" then
			if n1 ~= nil then
				if lore.manaCur == nil or lore.manaCur == lore.manaMax then lore.manaCur = n1 end
				lore.manaMax = n1
				changed = true
			end
		elseif prop == "STR" or prop == "筋力" or low == "strength" then
			if n1 ~= nil then lore.str = n1; changed = true end
		elseif prop == "DEX" or prop == "敏捷" or low == "dexterity" then
			if n1 ~= nil then lore.dex = n1; changed = true end
		elseif prop == "INT" or prop == "知力" or low == "intelligence" then
			if n1 ~= nil then lore.int = n1; changed = true end
		elseif string.find(prop, "ダメージ", 1, true) or string.find(low, "base damage", 1, true) or low == "damage" then
			if rawVal ~= "" then
				lore.baseDamage = rawVal
				if n1 and n2 then
					lore.baseDamageAvg = (n1 + n2) * 0.5
				elseif n1 then
					lore.baseDamageAvg = n1
				end
				changed = true
			end
		elseif string.find(prop, "物理抵抗", 1, true) or string.find(low, "physical resist", 1, true) then
			if n1 ~= nil then lore.resPhys = n1; changed = true end
		elseif string.find(prop, "炎抵抗", 1, true) or string.find(prop, "火炎抵抗", 1, true) or string.find(prop, "熱抵抗", 1, true) or string.find(low, "fire resist", 1, true) then
			if n1 ~= nil then lore.resFire = n1; changed = true end
		elseif string.find(prop, "冷気抵抗", 1, true) or string.find(low, "cold resist", 1, true) then
			if n1 ~= nil then lore.resCold = n1; changed = true end
		elseif string.find(prop, "毒抵抗", 1, true) or string.find(low, "poison resist", 1, true) then
			if n1 ~= nil then lore.resPois = n1; changed = true end
		elseif string.find(prop, "エネルギー抵抗", 1, true) or string.find(low, "energy resist", 1, true) then
			if n1 ~= nil then lore.resEner = n1; changed = true end
		end

		if changed then
			lore.resTotal = (tonumber(lore.resPhys) or 0)
				+ (tonumber(lore.resFire) or 0)
				+ (tonumber(lore.resCold) or 0)
				+ (tonumber(lore.resPois) or 0)
				+ (tonumber(lore.resEner) or 0)
			if AL.TrainModel then
				AL.TrainModel.resProjectedSum = lore.resTotal
			end
		end
	end

	if changed then
		AL._LoreDirtyAfterTrain = true
		if lore.rawWin and lore.rawWin ~= "" then
			AL._StalePreTrainLoreWin = lore.rawWin
		end
	end
	return changed
end

function AL.OnTrainingCommitSucceeded()
	local sess = AL.TrainSession
	local p = sess.pending
	sess.pending = nil

	-- Only count if a training session is active or pending commit existed
	if not p and not AL.TrainGumpId then
		return
	end
	sess.appliedCount = (tonumber(sess.appliedCount) or 0) + 1
	local prop = (p and p.prop and p.prop ~= "") and p.prop or "強化"
	local rec = {
		seq       = sess.appliedCount,
		prop      = prop,
		beforeVal = p and p.beforeVal or "",
		afterVal  = p and p.afterVal or "",
		costPt    = p and p.costPt or nil,
	}
	table.insert(sess.history, rec)
	while #sess.history > 100 do
		table.remove(sess.history, 1)
	end
	if p and p.afterPoints ~= nil then
		sess.lastPoints = p.afterPoints
		AL.TrainModel.pointsRemaining = p.afterPoints
	end
	-- Immediately sync the committed stat/resist/skill/SPM onto AL.CurrentLore & live UIs
	if p then
		ApplyCommitToCurrentLore(p)
		if AL.TrainModel and type(AL.TrainModel.options) == "table" and AL.CurrentLore and AL.LookupOptionCurrentValue then
			local activeCatLabel = (AL.TrainModel.categories and AL.TrainModel.categories[AL.TrainModel.activeCatIdx] and AL.TrainModel.categories[AL.TrainModel.activeCatIdx].label) or nil
			for _, opt in ipairs(AL.TrainModel.options) do
				if opt and opt.title then
					opt.curVal = AL.LookupOptionCurrentValue(opt.title, AL.CurrentLore, activeCatLabel)
				end
			end
		end
	end
	if DoesWindowNameExist(AL.LoreWindowName) and WindowGetShowing(AL.LoreWindowName) then
		AL.RefreshLoreUI()
	end
	if DoesWindowNameExist(AL.TrainWindowName) and WindowGetShowing(AL.TrainWindowName) then
		AL.RefreshTrainUI()
	end
	if DoesWindowNameExist(AL.TrainHistoryWindowName) and WindowGetShowing(AL.TrainHistoryWindowName) then
		AL.TrainHistoryPage = math.max(1, math.ceil(#sess.history / AL.HIST_ROWS))
		AL.RefreshTrainHistoryUI()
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
	local isBurst    = (st.burstUntil ~= nil and now < st.burstUntil)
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
		isBurst    = isBurst,
		rank       = st.lastGainRank or 0,
		rankArrows = rankArrows,
	}
end

-- Scans new "Chat" TextLog lines in O(1) when idle (real-server verified JP/EN patterns)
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

	local startIdx = math.max(AL._LastChatLogCount, total - 16)
	AL._LastChatLogCount = total

	-- BUG-578 (PB-15): Skip UTF-8 decoding when player has 0 pets and no active Animal Lore / training session
	local hasPets = (PetWindow and type(PetWindow.SortedPet) == "table" and #PetWindow.SortedPet > 0)
		or (WindowData and WindowData.Pets and type(WindowData.Pets.PetId) == "table" and #WindowData.Pets.PetId > 0)
	local hasActiveSession = (AL.CurrentLore ~= nil)
		or ((tonumber(AL.LastTrainingPetId) or 0) > 0)
		or (AL.TrainSession and AL.TrainSession.pending ~= nil)
	if not hasPets and not hasActiveSession then
		return
	end

	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	for idx = startIdx, total - 1 do
		local okE, _, _, msgW = pcall(TextLogGetEntry, "Chat", idx)
		if okE and type(msgW) == "wstring" and msgW ~= L"" then
			local txt = CleanGumpWString(msgW)
			if txt ~= "" then
				local low = string.lower(txt)
				local evType, rank = nil, 0

				-- 0a. Server-confirmed Training Commit Success (increments applied enhancement counter!)
				if string.find(txt, "ペットの訓練に成功しました", 1, true)
					or string.find(low, "successfully trained", 1, true)
					or string.find(low, "your pet has been trained", 1, true) then
					AL.OnTrainingCommitSucceeded()
				-- 0b. Training Failure / Already Completed (clear pending without incrementing!)
				elseif string.find(txt, "ペットを訓練できませんでした", 1, true)
					or string.find(txt, "必要なポイントがありません", 1, true)
					or string.find(txt, "すでにその訓練を終えている", 1, true)
					or string.find(low, "could not train", 1, true)
					or string.find(low, "not enough training points", 1, true)
					or string.find(low, "already completed that training", 1, true) then
					AL.TrainSession.pending = nil
				-- 0b2. Training Stage Cancelled / Ended (reset enhancement history & pet HP bar gauge!)
				elseif string.find(txt, "訓練を中止", 1, true)
					or string.find(txt, "訓練は中止", 1, true)
					or string.find(txt, "訓練が中止", 1, true)
					or string.find(txt, "訓練を終了", 1, true)
					or string.find(txt, "訓練は終了", 1, true)
					or string.find(txt, "訓練をキャンセル", 1, true)
					or string.find(txt, "訓練プロセスはキャンセル", 1, true)
					or string.find(txt, "訓練を取り消し", 1, true)
					or string.find(txt, "訓練ポイントは破棄", 1, true)
					or string.find(low, "training has been cancel", 1, true)
					or string.find(low, "training process has been cancel", 1, true)
					or string.find(low, "canceled pet training", 1, true)
					or string.find(low, "cancelled pet training", 1, true)
					or string.find(low, "pet training has ended", 1, true)
					or (string.find(low, "forfeit", 1, true) and string.find(low, "training", 1, true)) then
					AL.ResetTrainSession(true)
					if AL.ClearPetTrainingState then
						AL.ClearPetTrainingState(AL.LastTrainingPetId, AL.CurrentLore and AL.CurrentLore.name or nil)
					end
				-- 0c. Pet Training Burst Time / Power Hour (1 hour bonus)
				elseif string.find(txt, "ペット訓練バーストタイム", 1, true)
					or string.find(txt, "今後一時間、訓練の成果にボーナス", 1, true)
					or string.find(low, "power hour", 1, true)
					or string.find(low, "bonus to pet training", 1, true) then
					evType = "burst"
				-- 1. Check XP Cap / Stall Warning
				elseif string.find(low, "does not appear to train from that", 1, true)
					or string.find(low, "cannot gain any more experience", 1, true)
					or string.find(low, "no longer gain experience", 1, true)
					or string.find(txt, "それからは訓練できないようだ", 1, true)
					or string.find(txt, "からは訓練できない", 1, true)
					or string.find(txt, "これ以上訓練できない", 1, true)
					or string.find(txt, "経験値を得られない", 1, true) then
					evType = "stall"
				-- 2. Check 100% Completion
				elseif string.find(low, "completed its training", 1, true)
					or string.find(txt, "訓練が完了", 1, true) then
					evType = "max"
				-- 3. Check XP Gain Ranks (Real JP: "[PetName]: *ペットの経験値が少しだけ増加しました！*" + EN official)
				elseif string.find(txt, "経験値が大きく増加", 1, true)
					or string.find(txt, "経験値が大幅に増加", 1, true)
					or string.find(txt, "経験値がかなり大きく", 1, true)
					or string.find(low, "greatly increased", 1, true)
					or string.find(low, "significant amount", 1, true)
					or string.find(low, "large amount", 1, true)
					or string.find(low, "great amount", 1, true)
					or string.find(txt, "大いに訓練", 1, true)
					or string.find(txt, "とても訓練", 1, true)
					or string.find(txt, "大きく訓練", 1, true) then
					evType, rank = "gain", 3
				elseif string.find(txt, "経験値がそれなりに増加", 1, true)
					or string.find(txt, "経験値がかなり増加", 1, true)
					or string.find(txt, "経験値が中程度", 1, true)
					or string.find(low, "fairly increased", 1, true)
					or string.find(low, "moderately increased", 1, true)
					or string.find(low, "moderate amount", 1, true)
					or string.find(low, "fair amount", 1, true)
					or string.find(txt, "まあまあ訓練", 1, true)
					or string.find(txt, "そこそこ訓練", 1, true)
					or string.find(txt, "順調に訓練", 1, true) then
					evType, rank = "gain", 2
				elseif string.find(txt, "経験値が少しだけ増加", 1, true)
					or string.find(txt, "経験値がわずかに増加", 1, true)
					or string.find(txt, "経験値が増加", 1, true)
					or string.find(low, "slightly increased", 1, true)
					or string.find(low, "experience has increased", 1, true)
					or string.find(low, "small amount", 1, true)
					or string.find(low, "slight amount", 1, true)
					or string.find(low, "progresses in its training", 1, true)
					or string.find(txt, "わずかに訓練", 1, true)
					or string.find(txt, "少しだけ訓練", 1, true)
					or string.find(txt, "訓練が進んだ", 1, true)
					or string.find(txt, "訓練の成果", 1, true) then
					evType, rank = "gain", 1
				end

				if evType then
					-- Resolve which pet this log applies to (supports "[PetName]: *...*" prefix cleanly)
					local bracketName = string.match(txt, "^%[([^%]]+)%]:")
					local bracketNorm = bracketName and StripMobileDisplayName(bracketName) or ""
					local targetPetId = 0
					if PetWindow and type(PetWindow.SortedPet) == "table" then
						for pIdx = 1, #PetWindow.SortedPet do
							local pid = tonumber(PetWindow.SortedPet[pIdx]) or 0
							if pid > 0 then
								local pName = GetMobileNameStringSafe(pid)
								local pNorm = StripMobileDisplayName(pName)
								if (bracketNorm ~= "" and pNorm == bracketNorm)
									or (pName ~= "" and string.find(low, string.lower(pName), 1, true)) then
									targetPetId = pid
									break
								end
							end
						end
						if targetPetId == 0 then
							if AL.LastTrainingPetId > 0 and PetWindow.IsPet and PetWindow.IsPet(AL.LastTrainingPetId) then
								targetPetId = AL.LastTrainingPetId
							elseif type(PetWindow.DockedPetList) == "table" and #PetWindow.DockedPetList == 1 then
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
						if evType == "burst" then
							st.burstUntil = now + 3600
						elseif evType == "stall" then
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
	AL.CloseHiddenRawLoreIfParked()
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
	{ id = "ener", label = "エネルギー (Energy)", key = "resEner", wildKey = "ener", col = { r = 192, g = 112, b = 252, a = 0.94 } },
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

function AL.CloseLoreWindow(closeRawOnServer)
	AL.CloseSpeciesPicker()
	local win = AL.LoreWindowName
	if DoesWindowNameExist(win) then
		if Artemis.UI and Artemis.UI.SaveWindowPos then
			Artemis.UI.SaveWindowPos(win)
		end
		WindowSetShowing(win, false)
	end
	AL.ReleasePortrait()
	if closeRawOnServer == true then
		AL.CloseHiddenRawLoreIfParked()
	end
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
	if AL.IsLoreConfirmationDialog(data) then
		if GumpsParsing and GumpsParsing.ToShow then
			GumpsParsing.ToShow[AL.GUMP_ANIMAL_LORE] = 1
		end
		if not WindowGetShowing(rawWin) then
			ShowRawGumpInFront(AL.GUMP_ANIMAL_LORE, rawWin)
		end
		return
	end
	if AL.LoreSessionStandard or AL.GetLoreDisplayMode() == "standard" then
		AL.CloseLoreWindow()
		ShowRawGumpInFront(AL.GUMP_ANIMAL_LORE, rawWin)
	else
		HideRawGump(AL.GUMP_ANIMAL_LORE, rawWin)
		-- Never overwrite freshly-committed post-training AL.CurrentLore by re-parsing a stale pre-training raw Gump 475!
		if not (AL._LoreDirtyAfterTrain and AL._StalePreTrainLoreWin and rawWin == AL._StalePreTrainLoreWin and AL.CurrentLore) then
			AL.ParseAnimalLoreGump(data)
		end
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
			AL.CloseLoreWindow(true)
		end,
	})

	-- Top Header Bar (y = 7..31)
	UI.CreateLabel(win, win .. "Title", {
		text      = "動物学ダッシュボード",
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
		x         = 606,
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
		x         = 744,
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
			AL.CloseLoreWindow(true)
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
	CreateWindowFromTemplate(win .. "Portrait3D", "ArtemisPortraitCircleTemplate", win)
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
		width     = 430,
		height    = 22,
		fontScale = 0.88,
		wordWrap  = false,
		color     = theme.TextPrimary or { r = 244, g = 247, b = 250 },
	})

	UI.CreateLabel(win, win .. "SlotsBadge", {
		text      = "スロット: -- / 5",
		x         = 532,
		y         = 45,
		width     = 152,
		height    = 20,
		fontScale = 0.78,
		wordWrap  = false,
		color     = { r = 125, g = 211, b = 252 },
	})

	UI.CreateLabel(win, win .. "PinStatusLbl", {
		text      = "",
		x         = 688,
		y         = 45,
		width     = 260,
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
		width     = 614,
		height    = 20,
		fontScale = 0.76,
		wordWrap  = false,
		color     = { r = 226, g = 232, b = 240 },
	})

	UI.CreateLabel(win, win .. "SpecialHueBadge", {
		text      = "",
		x         = 716,
		y         = 66,
		width     = 232,
		height    = 20,
		align     = "right",
		fontScale = 0.74,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})

	UI.CreateButton(win, win .. "BtnSelectSpecies", {
		text      = "種族を選択 ▼",
		x         = 716,
		y         = 63,
		width     = 232,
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
		width     = 836,
		height    = 18,
		fontScale = 0.73,
		wordWrap  = false,
		color     = { r = 226, g = 232, b = 240 },
	})

	UI.CreateLabel(win, win .. "CAHLine2", {
		text      = "",
		x         = 102,
		y         = 110,
		width     = 626,
		height    = 18,
		fontScale = 0.72,
		wordWrap  = false,
		color     = { r = 148, g = 196, b = 248 },
	})

	UI.CreateLabel(win, win .. "CAHCreditBadge", {
		text      = "[参照: UO-CAH 2026-12時点]",
		x         = 732,
		y         = 109,
		width     = 208,
		height    = 18,
		align     = "right",
		fontScale = 0.68,
		wordWrap  = false,
		color     = { r = 148, g = 163, b = 184 },
	})

	-- ================================================================
	-- 3-Column Pageless Body (y = 140..492, h = 352)
	-- ================================================================
	-- Column 1: Core Stats, Regen & Base Damage (x = 12, w = 288)
	UI.CreateCard(win, win .. "Col1Card", {
		x = 12, y = 140, width = 288, height = 352,
	})
	UI.CreateLabel(win, win .. "Col1Hdr", {
		text      = "■ 基礎ステータス・回復・ダメージ",
		x         = 22,
		y         = 146,
		width     = 268,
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
			x         = 152,
			y         = ry,
			width     = 82,
			height    = 18,
			align     = "right",
			fontScale = 0.76,
			wordWrap  = false,
			color     = { r = 244, g = 247, b = 250 },
		})
		UI.CreateLabel(win, pfx .. "Diff", {
			text      = "",
			x         = 236,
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
			width     = 178,
			height    = 6,
			bg        = { r = 14, g = 18, b = 26, a = 0.92 },
			border    = { r = 46, g = 58, b = 78, a = 0.85 },
			fillColor = sr.barCol,
			fontScale = 0.55,
		})
		UI.CreateLabel(win, pfx .. "Range", {
			text      = "",
			x         = 202,
			y         = ry + 15,
			width     = 90,
			height    = 15,
			align     = "right",
			fontScale = 0.64,
			wordWrap  = false,
			color     = { r = 140, g = 156, b = 178 },
		})
	end

	UI.CreateDivider(win, win .. "Col1Div", {
		x = 20, y = 376, width = 272, height = 1,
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
			width     = 166,
			height    = 18,
			fontScale = 0.71,
			wordWrap  = false,
			color     = theme.TextSecondary or { r = 162, g = 176, b = 196 },
		})
		UI.CreateLabel(win, spfx .. "Val", {
			text      = "--",
			x         = 188,
			y         = sy,
			width     = 104,
			height    = 18,
			align     = "right",
			fontScale = 0.74,
			wordWrap  = false,
			color     = theme.TextPrimary,
		})
	end

	-- Column 2: 5 Resistances + Auto-Sum /365 + Loyalty & Food (x = 306, w = 292)
	UI.CreateCard(win, win .. "Col2Card", {
		x = 306, y = 140, width = 292, height = 352,
	})
	UI.CreateLabel(win, win .. "Col2Hdr", {
		text      = "■ 5属性抵抗 ＆ 訓練上限計算 (/365)",
		x         = 316,
		y         = 146,
		width     = 272,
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
			x         = 316,
			y         = ry,
			width     = 136,
			height    = 18,
			fontScale = 0.74,
			wordWrap  = false,
			color     = rr.col,
		})
		UI.CreateLabel(win, rpfx .. "Val", {
			text      = "--%",
			x         = 452,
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
			x         = 518,
			y         = ry,
			width     = 70,
			height    = 18,
			align     = "right",
			fontScale = 0.73,
			wordWrap  = false,
			color     = { r = 74, g = 222, b = 128 },
		})
		UI.CreateGauge(win, rpfx .. "Bar", {
			x         = 316,
			y         = ry + 20,
			width     = 184,
			height    = 8,
			bg        = { r = 14, g = 18, b = 26, a = 0.94 },
			border    = { r = 48, g = 60, b = 82, a = 0.88 },
			fillColor = rr.col,
			fontScale = 0.55,
		})
		UI.CreateLabel(win, rpfx .. "Range", {
			text      = "",
			x         = 502,
			y         = ry + 16,
			width     = 86,
			height    = 15,
			align     = "right",
			fontScale = 0.64,
			wordWrap  = false,
			color     = { r = 140, g = 156, b = 178 },
		})
	end

	-- 5-Resistance Auto-Sum Highlight Box
	UI.CreateCard(win, win .. "ResSumCard", {
		x      = 314,
		y      = 364,
		width  = 276,
		height = 44,
		bg     = { r = 16, g = 28, b = 42, a = 0.94 },
		border = { r = 56, g = 189, b = 248, a = 0.92 },
	})
	UI.CreateLabel(win, win .. "ResSumMain", {
		text      = "5属性抵抗合計: --- / 365",
		x         = 322,
		y         = 368,
		width     = 260,
		height    = 20,
		fontScale = 0.80,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})
	UI.CreateLabel(win, win .. "ResSumSub", {
		text      = "訓練上限まで残り: --",
		x         = 322,
		y         = 388,
		width     = 260,
		height    = 18,
		fontScale = 0.71,
		wordWrap  = false,
		color     = { r = 186, g = 210, b = 236 },
	})

	-- Loyalty & Favorite Food Box
	UI.CreateCard(win, win .. "LoyaltyCard", {
		x      = 314,
		y      = 414,
		width  = 276,
		height = 70,
		bg     = { r = 14, g = 20, b = 30, a = 0.90 },
		border = { r = 48, g = 64, b = 86, a = 0.88 },
	})
	UI.CreateLabel(win, win .. "LoyaltyLine", {
		text      = "忠誠度: --",
		x         = 322,
		y         = 419,
		width     = 260,
		height    = 19,
		fontScale = 0.74,
		wordWrap  = false,
		color     = { r = 134, g = 239, b = 172 },
	})
	UI.CreateLabel(win, win .. "FoodLine", {
		text      = "好物: --",
		x         = 322,
		y         = 440,
		width     = 260,
		height    = 38,
		fontScale = 0.70,
		wordWrap  = true,
		color     = { r = 203, g = 213, b = 225 },
	})

	-- Column 3: Skills (cur / cap) & 2-Column Split Abilities (x = 604, w = 352)
	UI.CreateCard(win, win .. "Col3Card", {
		x = 604, y = 140, width = 352, height = 352,
	})
	UI.CreateLabel(win, win .. "Col3Hdr", {
		text      = "■ スキル (現在 / 上限) ＆ 習得能力",
		x         = 614,
		y         = 146,
		width     = 332,
		height    = 20,
		fontScale = 0.78,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	for kIdx = 1, AL.SKILL_SLOTS do
		local ky = 168 + (kIdx - 1) * 19
		local kpfx = win .. "Skill" .. kIdx
		UI.CreateLabel(win, kpfx .. "Name", {
			text      = "",
			x         = 614,
			y         = ky,
			width     = 180,
			height    = 18,
			fontScale = 0.71,
			wordWrap  = false,
			color     = theme.TextPrimary,
		})
		UI.CreateLabel(win, kpfx .. "Val", {
			text      = "",
			x         = 796,
			y         = ky,
			width     = 148,
			height    = 18,
			align     = "right",
			fontScale = 0.71,
			wordWrap  = false,
			color     = { r = 226, g = 232, b = 240 },
		})
	end

	UI.CreateDivider(win, win .. "Col3Div", {
		x = 612, y = 361, width = 336, height = 1,
	})
	-- Side-by-side 2-Column Split: Left = Lore & Knowledge | Right = ペットの進化
	UI.CreateLabel(win, win .. "LoreAbilHdr", {
		text      = "Lore & Knowledge",
		x         = 614,
		y         = 366,
		width     = 162,
		height    = 18,
		fontScale = 0.73,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})
	UI.CreateDivider(win, win .. "AbilColDiv", {
		x = 780, y = 367, width = 1, height = 117,
	})
	UI.CreateLabel(win, win .. "AdvAbilHdr", {
		text      = "ペットの進化",
		x         = 788,
		y         = 366,
		width     = 160,
		height    = 18,
		fontScale = 0.73,
		wordWrap  = false,
		color     = { r = 248, g = 113, b = 113 },
	})
	for aIdx = 1, AL.ABILITY_SLOTS do
		local ay = 387 + (aIdx - 1) * 16
		UI.CreateLabel(win, win .. "LoreAbilLine" .. aIdx, {
			text      = "",
			x         = 616,
			y         = ay,
			width     = 160,
			height    = 16,
			fontScale = 0.69,
			wordWrap  = false,
			color     = { r = 196, g = 224, b = 252 },
		})
		UI.CreateLabel(win, win .. "AdvAbilLine" .. aIdx, {
			text      = "",
			x         = 788,
			y         = ay,
			width     = 160,
			height    = 16,
			fontScale = 0.69,
			wordWrap  = false,
			color     = { r = 252, g = 165, b = 165 },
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
		width     = 440,
		height    = 18,
		fontScale = 0.76,
		wordWrap  = false,
		color     = theme.TextPrimary,
	})
	UI.CreateGauge(win, win .. "TrainFooterBar", {
		x         = 24,
		y         = 524,
		width     = 436,
		height    = 12,
		bg        = { r = 14, g = 18, b = 26, a = 0.94 },
		border    = { r = 56, g = 74, b = 98, a = 0.90 },
		fillColor = { r = 38, g = 186, b = 232, a = 0.95 },
		fontScale = 0.65,
	})

	UI.CreateButton(win, win .. "BtnRelore", {
		text      = "動物学を再使用",
		x         = 472,
		y         = 508,
		width     = 126,
		height    = 26,
		fontScale = 0.74,
		style     = "default",
		tooltip   = "動物学（Animal Lore）スキルを発動して対象カーソルを出します。",
		onClick   = function()
			AL.EnsurePlayerSkillsRegistered()
			AL.CloseHiddenRawLoreIfParked()
			if UserActionUseSkill then
				pcall(UserActionUseSkill, AL._LoreServerId or 2)
			end
		end,
	})

	UI.CreateButton(win, win .. "BtnTrainAction", {
		text      = "ペット訓練",
		x         = 604,
		y         = 508,
		width     = 184,
		height    = 26,
		fontScale = 0.76,
		style     = "primary",
		tooltip   = "ペット訓練の開始・進捗ウィンドウ表示・ペット強化メニュー起動を行います。",
		onClick   = function()
			AL.OnLoreTrainFooterAction()
		end,
	})

	UI.CreateButton(win, win .. "BtnTrainCancel", {
		text      = "強化を終了(残pt破棄)",
		x         = 794,
		y         = 508,
		width     = 152,
		height    = 26,
		fontScale = 0.71,
		style     = "danger",
		tooltip   = "このスロット段階の強化を終了し、残っている訓練ポイントをすべて破棄して次の訓練段階へ進みます。\n（※実行前にサーバー純正の確認ダイアログが表示されます）",
		onClick   = function()
			AL.OnLoreCancelTrainAction()
		end,
	})
	WindowSetShowing(win .. "BtnTrainCancel", false)
end

function AL.OnLoreTrainFooterAction()
	local m = AL.CurrentLore
	if not m then
		return
	end
	if m.mobileId and m.mobileId > 0 then
		AL.LastTrainingPetId = m.mobileId
	end
	-- If the underlying server Gump 475 was already closed (e.g. after pressing a server button once),
	-- automatically re-cast Animal Lore on this pet so the footer action never becomes a dead button!
	if not m.rawWin or not DoesWindowNameExist(m.rawWin) then
		if m.mobileId and m.mobileId > 0 then
			AL.RequestAnimalLoreSkill(m.mobileId)
		else
			AL.EnsurePlayerSkillsRegistered()
			if UserActionUseSkill then
				pcall(UserActionUseSkill, AL._LoreServerId or 2)
			end
		end
		return
	end
	if m.trainMode == "untrained" and m.beginTrainBtnWin then
		if AL.IsCurrentSessionPet(m.name, m.mobileId) then
			AL.ResetTrainSession(true)
		end
		PressRawButtonByWin(m.rawWin, m.beginTrainBtnWin)
	elseif m.trainMode == "ready" and m.optionsBtnWin then
		AL.TrainSessionStandard = (AL.GetTrainingDisplayMode() == "standard")
		AL.EnsureTrainSessionForPet(m.name, m.mobileId)
		local rawWin, optBtn = m.rawWin, m.optionsBtnWin
		AL.CloseLoreWindow()
		PressRawButtonByWin(rawWin, optBtn)
	elseif m.trainMode == "training" and m.progressBtnWin then
		if PressRawButtonByWin(m.rawWin, m.progressBtnWin) then
			if Artemis.UI and DoesWindowNameExist(AL.LoreWindowName .. "BtnTrainAction") then
				Artemis.UI.SetButtonStyle(AL.LoreWindowName .. "BtnTrainAction", "success", "進捗同期済み")
			end
		end
	end
end

function AL.OnLoreCancelTrainAction()
	local m = AL.CurrentLore
	if not m then
		return
	end
	if not m.rawWin or not DoesWindowNameExist(m.rawWin) then
		if m.mobileId and m.mobileId > 0 then
			AL.RequestAnimalLoreSkill(m.mobileId)
		end
		return
	end
	if m.cancelTrainBtnWin then
		local rawWin, cBtn = m.rawWin, m.cancelTrainBtnWin
		AL.CloseLoreWindow()
		PressRawButtonByWin(rawWin, cBtn)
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

	if mobId > 0 and UpdatePortrait and CircleImageSetTexture and not IsTargetWindowUsingMonsterPortraitForOther(mobId) then
		local prevId = AL._PortraitActiveId
		pcall(UpdatePortrait, AL.PORTRAIT_TEX, true, mobId)
		AL._PortraitActiveId = mobId
		if not isRetryTick and prevId ~= mobId then
			AL._PortraitRetryTicks = 2
		end
		if model then
			model.usingLive3D = true
		end
		local diam = 56
		WindowSetDimensions(p3dWin, diam, diam)
		if CircleImageSetTextureScale then
			pcall(CircleImageSetTextureScale, p3dWin, diam / 56.0)
		end
		pcall(CircleImageSetTexture, p3dWin, AL.PORTRAIT_TEX, 32, 32)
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
		tileId = tonumber(CAH.SpeciesTileArt[model.speciesKey]) or 0
	end
	if tileId <= 0 and model then
		-- BUG-261: Direct normalized name lookup + species family keyword fallback (eliminates horse #8413 misfallback)
		local rawName = string.lower(tostring(model.name or ""))
		rawName = string.gsub(rawName, "^%s*(.-)%s*$", "%1")
		local strippedName = string.gsub(rawName, "^an?%s+", "")
		strippedName = string.gsub(strippedName, "^the%s+", "")
		if CAH and CAH.SpeciesTileArt and strippedName ~= "" and CAH.SpeciesTileArt[strippedName] then
			tileId = tonumber(CAH.SpeciesTileArt[strippedName]) or 0
		end
		if tileId <= 0 then
			local hay = strippedName .. " " .. string.lower(tostring(model.speciesKey or ""))
			if string.find(hay, "polar bear", 1, true) then tileId = 8417
			elseif string.find(hay, "grizzly", 1, true) then tileId = 8478
			elseif string.find(hay, "black bear", 1, true) then tileId = 8472
			elseif string.find(hay, "bear", 1, true) then tileId = 8399
			elseif string.find(hay, "wolf", 1, true) or string.find(hay, "warg", 1, true) then tileId = 8482
			elseif string.find(hay, "mongbat", 1, true) then tileId = 8441
			elseif string.find(hay, "rat", 1, true) then tileId = 8483
			elseif string.find(hay, "panther", 1, true) or string.find(hay, "cougar", 1, true) or string.find(hay, "tiger", 1, true) or string.find(hay, "lion", 1, true) or string.find(hay, "hellcat", 1, true) then tileId = 8473
			elseif string.find(hay, "cat", 1, true) then tileId = 8475
			elseif string.find(hay, "hound", 1, true) then tileId = 8479
			elseif string.find(hay, "dog", 1, true) then tileId = 8476
			elseif string.find(hay, "spider", 1, true) then tileId = 9668
			elseif string.find(hay, "dragon", 1, true) or string.find(hay, "drake", 1, true) or string.find(hay, "wyrm", 1, true) then tileId = 8406
			elseif string.find(hay, "beetle", 1, true) then tileId = 9743
			elseif string.find(hay, "ostard", 1, true) then tileId = 8503
			elseif string.find(hay, "eagle", 1, true) or string.find(hay, "bird", 1, true) or string.find(hay, "crow", 1, true) or string.find(hay, "raven", 1, true) then tileId = 8477
			elseif string.find(hay, "hind", 1, true) then tileId = 8405
			elseif string.find(hay, "hart", 1, true) or string.find(hay, "deer", 1, true) or string.find(hay, "stag", 1, true) then tileId = 8404
			elseif string.find(hay, "snake", 1, true) or string.find(hay, "serpent", 1, true) then tileId = 8444
			elseif string.find(hay, "llama", 1, true) then tileId = 8438
			elseif string.find(hay, "gorilla", 1, true) then tileId = 8437
			elseif string.find(hay, "pig", 1, true) or string.find(hay, "boar", 1, true) then tileId = 8449
			elseif string.find(hay, "slime", 1, true) then tileId = 8424
			elseif string.find(hay, "cow", 1, true) then tileId = 8451
			elseif string.find(hay, "bull", 1, true) then tileId = 8431
			elseif string.find(hay, "sheep", 1, true) then tileId = 8427
			elseif string.find(hay, "goat", 1, true) or string.find(hay, "ram", 1, true) then tileId = 8456
			elseif string.find(hay, "rabbit", 1, true) then tileId = 8485
			elseif string.find(hay, "chicken", 1, true) then tileId = 8401
			elseif string.find(hay, "alligator", 1, true) then tileId = 8410
			end
		end
	end
	if tileId <= 0 then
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

local function GetRarityTierVisual(tier, isKnownHue, hueId)
	local h = tonumber(hueId) or 0
	if h <= 0 then
		return "Common / 通常色", { r = 203, g = 213, b = 225 }
	end
	if isKnownHue == false then
		return "特殊色・未登録", { r = 192, g = 132, b = 252 }
	end
	if tier == "Ultra Rare" then
		return "★ Ultra Rare", { r = 250, g = 204, b = 21 }
	elseif tier == "Rare" then
		return "◆ Rare", { r = 244, g = 114, b = 182 }
	elseif tier == "Special" then
		return "★ Special", { r = 251, g = 191, b = 36 }
	elseif tier == "Uncommon" then
		return "Uncommon", { r = 56, g = 189, b = 248 }
	end
	return "Common", { r = 226, g = 232, b = 240 }
end

local function FormatPetHueText(hueId, cahColorName)
	local hNum = math.floor(tonumber(hueId) or 0)
	local overrideName = (cahColorName and cahColorName ~= "") and tostring(cahColorName) or nil
	if HuesInfo and HuesInfo.FormatHue then
		return HuesInfo.FormatHue(hNum, overrideName)
	end
	if overrideName then
		return string.format("Hue ID : %d (%s)", hNum, overrideName)
	end
	return string.format("Hue ID : %d", hNum)
end

function AL.UpdateSwatchBadgeUI(win, m)
	local UI = Artemis.UI
	if not UI or not m or not DoesWindowNameExist(win) then return end
	local swLbl = win .. "SwatchLbl"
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
		UI.SetText(swLbl, "#" .. tostring(m.hueId), swTextCol)
		-- Bypass Light Theme dark-ink remapping so text always keeps crisp contrast against the actual Hue swatch!
		if UI.ForceLabelColor then
			UI.ForceLabelColor(swLbl, swTextCol.r, swTextCol.g, swTextCol.b, true)
		elseif LabelSetTextColor and DoesWindowNameExist(swLbl) then
			LabelSetTextColor(swLbl, swTextCol.r, swTextCol.g, swTextCol.b)
		end
	elseif m.usingLive3D then
		UI.ApplyStyle(win .. "SwatchChipBG", { r = 20, g = 58, b = 88, a = 0.96 })
		UI.SetText(swLbl, "3D実物", { r = 125, g = 211, b = 252 })
		if UI.ForceLabelColor then
			UI.ForceLabelColor(swLbl, 125, 211, 252, true)
		end
	else
		UI.ApplyStyle(win .. "SwatchChipBG", { r = 30, g = 38, b = 52, a = 0.95 })
		UI.SetText(swLbl, "アイコン", { r = 216, g = 226, b = 240 })
		if UI.ForceLabelColor then
			UI.ForceLabelColor(swLbl, 216, 226, 240, true)
		end
	end
	if UI.SetCardTooltip then
		local tierTag = GetRarityTierVisual(m.cahTier, m.cahIsKnownHue, m.hueId)
		local tipLines = {}
		if m.isSpecialHue then
			table.insert(tipLines, string.format("【個体カラー判定】%s  [%s]", FormatPetHueText(m.hueId, m.cahColorName), tierTag))
			if m.cahColorName and m.cahColorName ~= "" then
				table.insert(tipLines, "カラー通称: " .. tostring(m.cahColorName))
			end
			if m.cahOdds and m.cahOdds ~= "" then
				table.insert(tipLines, "出現目安: " .. tostring(m.cahOdds))
			end
		else
			table.insert(tipLines, string.format("【個体カラー判定】通常色 (%s / Common)", FormatPetHueText(0, nil)))
		end
		table.insert(tipLines, m.usingLive3D
			and "※実物3Dポートレート表示中（実際の体色・模様を描画）"
			or "※種族アイコン表示中（画面外・他ターゲット選択中）")
		UI.SetCardTooltip(win .. "SwatchChip", table.concat(tipLines, "\n"))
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
	AL.UpdateSwatchBadgeUI(win, m)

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
		if m.isSpecialHue and showCAH then
			local wTierTag, wTierCol = GetRarityTierVisual(m.cahTier, m.cahIsKnownHue, m.hueId)
			local badgeRaw = string.format("%s · %s", wTierTag, FormatPetHueText(m.hueId, m.cahColorName))
			local badgeFit = UI.FitTextToWidth and UI.FitTextToWidth(badgeRaw, nil, 0.74, 232) or badgeRaw
			UI.SetText(
				win .. "SpecialHueBadge",
				badgeFit,
				wTierCol
			)
		else
			UI.SetText(
				win .. "SpecialHueBadge",
				m.speciesKey and "野生・自動種族判定" or "野生生物",
				m.speciesKey and { r = 134, g = 239, b = 172 } or { r = 148, g = 163, b = 184 }
			)
		end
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

	-- UO-CAH Simultaneous Reference Strip (Live Per-Pet Hue Rarity Verdict + Wild Intensity)
	if showCAH and CAH then
		UI.SetText(win .. "CAHCreditBadge", "[" .. CAH.CreditBadgeText .. "]", { r = 148, g = 163, b = 184 })
		local tierTag, tierCol = GetRarityTierVisual(m.cahTier, m.cahIsKnownHue, m.hueId)
		local function FormatLiveColorLine(fallbackGuide)
			if m.isSpecialHue then
				local hueDisp = FormatPetHueText(m.hueId, m.cahColorName)
				local oddsPart = (m.cahOdds and m.cahOdds ~= "") and (" — " .. tostring(m.cahOdds)) or ""
				local rawLine = string.format("実測カラー: %s 【%s】%s", hueDisp, tierTag, oddsPart)
				local fitLine = UI.FitTextToWidth and UI.FitTextToWidth(rawLine, nil, 0.73, 830) or rawLine
				return fitLine, tierCol
			end
			if fallbackGuide and fallbackGuide ~= "" then
				local rawLine = string.format("実測カラー: 通常色 (%s / Common)  |  %s", FormatPetHueText(0, nil), tostring(fallbackGuide))
				local fitLine = UI.FitTextToWidth and UI.FitTextToWidth(rawLine, nil, 0.73, 830) or rawLine
				return fitLine, { r = 232, g = 238, b = 248 }
			end
			return string.format("実測カラー: 通常色 (%s / Common)", FormatPetHueText(0, nil)), { r = 203, g = 213, b = 225 }
		end

		if m.speciesKey and m.cahWildRanges then
			local l1Txt, l1Col = FormatLiveColorLine(m.cahColorGuide)
			UI.SetText(win .. "CAHLine1", l1Txt, l1Col)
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
			local srvMaxSlots = tonumber(m.slotsMax)
			local mSlots = tostring((srvMaxSlots and srvMaxSlots > 0 and srvMaxSlots) or m.cahWildRanges.maxSlots or 5)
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
			if m.isSpecialHue then
				local l1Txt, l1Col = FormatLiveColorLine(nil)
				UI.SetText(win .. "CAHLine1", l1Txt, l1Col)
			else
				UI.SetText(
					win .. "CAHLine1",
					"改名済みペットのため、元の種族名がロア情報に含まれていません",
					{ r = 250, g = 204, b = 21 }
				)
			end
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
			if not m.isWild or compareVal < wMin then
				-- Tamed / post-tame pets can start below wild min (e.g. HP 177 vs wild 200~260) or exceed wild max:
				-- use proportional fill against wMax so healthy stats never display as an empty 0% bar!
				gaugeMax = math.max(1, wMax)
				gaugeCur = math.max(0, math.min(gaugeMax, compareVal))
			elseif wMax > wMin then
				gaugeMax = wMax - wMin
				gaugeCur = math.max(math.ceil(gaugeMax * 0.08), math.min(gaugeMax, compareVal - wMin))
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

	local isEn = (Artemis and Artemis.Locale and Artemis.Locale.IsEnglish and Artemis.Locale.IsEnglish()) == true
	local dmgParts = {}
	if (tonumber(m.dmgPhys) or 0) > 0 then table.insert(dmgParts, (isEn and "Phys " or "物") .. tostring(m.dmgPhys) .. "%") end
	if (tonumber(m.dmgFire) or 0) > 0 then table.insert(dmgParts, (isEn and "Fire " or "炎") .. tostring(m.dmgFire) .. "%") end
	if (tonumber(m.dmgCold) or 0) > 0 then table.insert(dmgParts, (isEn and "Cold " or "冷") .. tostring(m.dmgCold) .. "%") end
	if (tonumber(m.dmgPois) or 0) > 0 then table.insert(dmgParts, (isEn and "Pois " or "毒") .. tostring(m.dmgPois) .. "%") end
	if (tonumber(m.dmgEner) or 0) > 0 then table.insert(dmgParts, (isEn and "Ener " or "エ") .. tostring(m.dmgEner) .. "%") end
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
		(remCap >= 0) and string.format("抵抗合計上限 (365) まで残り: +%d", remCap)
			or string.format("野生高抵抗ボーナス超過中 (365基準 +%d)", -remCap),
		(remCap >= 0) and { r = 186, g = 210, b = 236 } or { r = 74, g = 222, b = 128 }
	)

	local loyLine = m.isWild and "忠誠度: 野生個体" or ("忠誠度: " .. tostring(m.loyaltyText or "--"))
	if m.minTameReq then
		loyLine = loyLine .. string.format(" | 要スキル: %.1f", tonumber(m.minTameReq) or 0)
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

	-- 2-Column Split Abilities matching Original Gump:
	--   Left  = Lore & Knowledge (active abilities)
	--   Right = ペットの進化 / Pet Advancement (trained/evolved abilities, in warm coral red)
	local abBullet = isEn and "- " or "・"
	local loreAbils = m.loreAbilities or {}
	local advAbils  = m.advancementList or {}
	local function PopulateAbilityCol(prefix, list, itemCol)
		for aIdx = 1, AL.ABILITY_SLOTS do
			local lbl = win .. prefix .. aIdx
			if #list == 0 then
				if aIdx == 1 then
					UI.SetText(lbl, "（なし）", { r = 128, g = 140, b = 158 })
				else
					UI.SetText(lbl, "")
				end
			elseif aIdx <= #list then
				local rawTxt
				if aIdx == AL.ABILITY_SLOTS and #list > AL.ABILITY_SLOTS then
					local rest = {}
					for r = aIdx, #list do
						table.insert(rest, tostring(list[r]))
					end
					rawTxt = abBullet .. table.concat(rest, " / ")
				else
					rawTxt = abBullet .. tostring(list[aIdx])
				end
				local fitTxt = UI.FitTextToWidth and UI.FitTextToWidth(rawTxt, nil, 0.69, 156) or rawTxt
				UI.SetText(lbl, fitTxt, itemCol)
			else
				UI.SetText(lbl, "")
			end
		end
	end
	UI.SetText(win .. "LoreAbilHdr", "Lore & Knowledge", { r = 250, g = 204, b = 21 })
	UI.SetText(win .. "AdvAbilHdr", "ペットの進化", { r = 248, g = 113, b = 113 })
	PopulateAbilityCol("LoreAbilLine", loreAbils, { r = 196, g = 224, b = 252 })
	PopulateAbilityCol("AdvAbilLine", advAbils, { r = 252, g = 165, b = 165 })

	-- Bottom Pet Training Footer
	local btnAct    = win .. "BtnTrainAction"
	local btnCancel = win .. "BtnTrainCancel"
	local livePct = m.trainPct
	if m.mobileId and m.mobileId > 0 and AL.PetTrainingState[m.mobileId] and AL.PetTrainingState[m.mobileId].pct ~= nil then
		livePct = AL.PetTrainingState[m.mobileId].pct
	end

	local showCancelBtn = false
	if m.trainMode == "untrained" then
		UI.SetText(win .. "TrainStatusLbl", "ペット訓練: 未開始（クリックで訓練を開始できます）", { r = 186, g = 210, b = 236 })
		UI.UpdateGauge(win .. "TrainFooterBar", 0, 100, "0.0%", { r = 64, g = 82, b = 108, a = 0.85 })
		WindowSetShowing(btnAct, m.beginTrainBtnWin ~= nil)
		UI.SetButtonStyle(btnAct, "primary", "▶ ペット訓練を開始する")
	elseif m.trainMode == "ready" or (livePct and livePct >= 99.95 and m.optionsBtnWin) then
		UI.SetText(win .. "TrainStatusLbl", "ペット訓練進捗: 100.0% 完了！（強化メニュー利用可能）", { r = 250, g = 204, b = 21 })
		UI.UpdateGauge(win .. "TrainFooterBar", 100, 100, "100.0% MAX", { r = 245, g = 190, b = 28, a = 0.96 })
		WindowSetShowing(btnAct, m.optionsBtnWin ~= nil)
		UI.SetButtonStyle(btnAct, "success", "★ 強化メニューを開く")
		showCancelBtn = (m.cancelTrainBtnWin ~= nil)
	elseif m.trainMode == "training" or livePct ~= nil then
		local p = tonumber(livePct) or 0.0
		UI.SetText(win .. "TrainStatusLbl", string.format("ペット訓練進捗: %.2f%% （ペットHPバーへ自動同期中）", p), { r = 56, g = 212, b = 248 })
		UI.UpdateGauge(win .. "TrainFooterBar", math.floor(p * 10 + 0.5), 1000, string.format("%.2f%%", p), { r = 38, g = 186, b = 232, a = 0.95 })
		WindowSetShowing(btnAct, m.progressBtnWin ~= nil)
		UI.SetButtonStyle(btnAct, "primary", "リアルタイム進捗同期")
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
	if DoesWindowNameExist(btnCancel) then
		WindowSetShowing(btnCancel, showCancelBtn)
		if showCancelBtn then
			UI.SetButtonStyle(btnCancel, "danger", "強化を終了(残pt破棄)")
		end
	end

	if DoesWindowNameExist(AL.SpeciesPickerWindowName) and WindowGetShowing(AL.SpeciesPickerWindowName) then
		AL.RefreshSpeciesPickerUI()
	end
end

-- BUG-363: Refresh open Animal Lore / Pet Training / Species Picker UI on locale change
function AL.RefreshLanguageUI()
	if AL.LoreWindowName and DoesWindowNameExist(AL.LoreWindowName) and WindowGetShowing(AL.LoreWindowName) then
		pcall(AL.RefreshLoreUI)
	end
	if AL.TrainWindowName and DoesWindowNameExist(AL.TrainWindowName) and WindowGetShowing(AL.TrainWindowName) then
		pcall(AL.RefreshTrainUI)
	end
	if AL.TrainHistoryWindowName and DoesWindowNameExist(AL.TrainHistoryWindowName) and WindowGetShowing(AL.TrainHistoryWindowName) then
		pcall(AL.RefreshTrainHistoryUI)
	end
	if AL.SpeciesPickerWindowName and DoesWindowNameExist(AL.SpeciesPickerWindowName) and WindowGetShowing(AL.SpeciesPickerWindowName) then
		pcall(AL.RefreshSpeciesPickerUI)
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

-- Collect visible child labels with REAL relative coordinates from GenericGump.LabelsByWindow
-- (Note: data.Labels[k].windowName in UOSA often points to parent GenericGumpN with (0,0) coords,
--  whereas GenericGump.LabelsByWindow[rawWin] holds the real child widget names & exact (x, y)!)
local function CollectRealGumpLabels(rawWin, data, onlyVisible)
	local out = {}
	local seenWin = {}
	local extraTbl = GenericGump and GenericGump.LabelsByWindow and GenericGump.LabelsByWindow[rawWin]
	if type(extraTbl) == "table" then
		for eIdx, tv in ipairs(extraTbl) do
			local wName = (type(tv) == "table" and tv.windowName) or (type(tv) == "string" and tv) or nil
			local baseW = wName and string.gsub(wName, "ChildLabel$", "") or nil
			if wName and baseW and baseW ~= "" and not seenWin[baseW] and DoesWindowNameExist(wName) then
				seenWin[baseW] = true
				local vis = IsVisibleOnActiveGumpPage(baseW, rawWin)
				if not onlyVisible or vis then
					local lblWin = nil
					if GenericGump and GenericGump.ResolveSafeLabelWindow then
						lblWin = GenericGump.ResolveSafeLabelWindow(wName)
					else
						local cWin = baseW .. "ChildLabel"
						if DoesWindowNameExist(cWin) then
							lblWin = cWin
						elseif string.match(wName, "^GenericGump%d+$") == nil then
							lblWin = wName
						end
					end
					local txtW = nil
					if lblWin and LabelGetText then
						local okL, lw = pcall(LabelGetText, lblWin)
						if okL and type(lw) == "wstring" then txtW = lw end
					end
					local txt = CleanGumpWString(txtW)
					if txt ~= "" then
						local lx, ly, lw, lh = GetGumpRelativeCoords(baseW, rawWin)
						table.insert(out, {
							win  = baseW,
							text = txt,
							x    = math.floor(lx + 0.5),
							y    = math.floor(ly + 0.5),
							w    = math.floor(lw + 0.5),
							h    = math.floor(lh + 0.5),
							vis  = vis,
							idx  = eIdx,
						})
					end
				end
			end
		end
	end
	if #out == 0 and type(data) == "table" and type(data.Labels) == "table" then
		for k, lData in pairs(data.Labels) do
			if type(lData) == "table" then
				local txt = ExtractLabelTextUtf8(lData)
				if txt ~= "" then
					local lwName = lData.windowName
					local lx, ly, lw, lh = 0, 0, 0, 0
					if lwName and lwName ~= rawWin and DoesWindowNameExist(lwName) then
						lx, ly, lw, lh = GetGumpRelativeCoords(lwName, rawWin)
					end
					table.insert(out, {
						win  = lwName or "",
						text = txt,
						tid  = tonumber(lData.tid) or 0,
						x    = math.floor(lx + 0.5),
						y    = math.floor(ly + 0.5),
						w    = math.floor(lw + 0.5),
						h    = math.floor(lh + 0.5),
						vis  = true,
						idx  = tonumber(k) or 999,
					})
				end
			end
		end
	end
	table.sort(out, function(a, b)
		if math.abs(a.y - b.y) > 5 then
			return a.y < b.y
		end
		if a.x ~= b.x then
			return a.x < b.x
		end
		return (a.idx or 0) < (b.idx or 0)
	end)
	return out
end

local function CollectGumpTidSet(data)
	local tids = {}
	if type(data) == "table" and type(data.Labels) == "table" then
		for _, ld in pairs(data.Labels) do
			if type(ld) == "table" and tonumber(ld.tid) and tonumber(ld.tid) > 0 then
				tids[tonumber(ld.tid)] = true
			end
		end
	end
	return tids
end

-- Classifies dynamic server gumps into: "confirm" | "progress" | "planner" | "info" | "plan" | nil
function AL.ClassifyDynamicPetGump(gumpID, data)
	if type(data) ~= "table" or not data.windowName or not DoesWindowNameExist(data.windowName) then
		return nil
	end
	-- 1. Exact real-server verified Gump ID routing (100% deterministic on official UO)
	if gumpID == AL.GUMP_PET_TRAIN_CONFIRM then
		return "confirm"
	elseif gumpID == AL.GUMP_PET_TRAIN_PROGRESS then
		return "progress"
	elseif gumpID == AL.GUMP_PET_TRAIN_MENU then
		return "planner"
	elseif gumpID == AL.GUMP_PET_TRAIN_INFO then
		return "info"
	elseif gumpID == AL.GUMP_PET_TRAIN_PLAN then
		return "plan"
	end

	-- 2. Fallback heuristic for non-standard/custom shard gump IDs
	local rawWin = data.windowName
	local gumpW, gumpH = 400, 300
	if WindowGetDimensions then
		local rw, rh = WindowGetDimensions(rawWin)
		if rw and rw > 40 then gumpW = rw end
		if rh and rh > 40 then gumpH = rh end
	end

	local texts = {}
	local realLbls = CollectRealGumpLabels(rawWin, data, false)
	for _, lb in ipairs(realLbls) do
		table.insert(texts, lb.text)
	end
	if #texts == 0 then
		return nil
	end

	local joined = table.concat(texts, " \n ")
	local low = string.lower(joined)

	local isConfirm = (
		string.find(low, "cannot be undone", 1, true)
		or string.find(low, "permanently", 1, true)
		or string.find(low, "are you sure you wish to train", 1, true)
		or string.find(low, "apply these training", 1, true)
		or string.find(joined, "取り消しができません", 1, true)
		or string.find(joined, "取り消すことはできません", 1, true)
		or string.find(joined, "元に戻せません", 1, true)
		or string.find(joined, "ペット訓練最終確認", 1, true)
		or (string.find(joined, "ペット訓練", 1, true) and string.find(joined, "よろしいですか", 1, true))
	)
	if isConfirm then
		return "confirm"
	end

	local hasTrainingProgressTitle = (
		string.find(low, "pet training progress", 1, true)
		or string.find(low, "animal training progress", 1, true)
		or string.find(joined, "ペット訓練進行状況", 1, true)
		or string.find(joined, "訓練の進捗", 1, true)
		or string.find(joined, "ペット訓練進捗", 1, true)
	)
	if hasTrainingProgressTitle or (gumpH <= 210 and #texts <= 5 and string.find(joined, "%d+%.%d%%") and (AL.LastTrainingPetId > 0 or (PetWindow and #PetWindow.SortedPet > 0))) then
		if hasTrainingProgressTitle or string.find(low, "training", 1, true) or string.find(joined, "訓練", 1, true) then
			return "progress", texts
		end
	end

	local plannerHits = 0
	local PLANNER_KEYWORDS = {
		"training points", "pet training", "stats and regeneration", "increase skill caps",
		"magical abilities", "special abilities", "special moves", "area effect",
		"訓練ポイント", "ペット訓練オプション", "訓練内容確認", "ステータスと回復", "スキル上限",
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

-- Passively reads remaining training points from Gump 999141 (Plan Gump) without hiding or interfering with it
function AL.ParsePlanGumpPassive(gumpID, data)
	local rawWin = data and data.windowName
	if not rawWin or not DoesWindowNameExist(rawWin) then
		return
	end
	local lbls = CollectRealGumpLabels(rawWin, data, true)
	for i, lb in ipairs(lbls) do
		local txt = lb.text
		local low = string.lower(txt)
		if string.find(txt, "訓練ポイント", 1, true) or string.find(low, "training point", 1, true) then
			local n1 = ParseCleanNumbers(txt)
			if not n1 then
				for step = 1, 3 do
					local nxt = lbls[i + step]
					if nxt and math.abs(nxt.y - lb.y) <= 12 then
						n1 = ParseCleanNumbers(nxt.text)
						if n1 then break end
					end
				end
			end
			if n1 ~= nil then
				AL.TrainSession.lastPoints = n1
				AL.TrainModel.pointsRemaining = n1
				if DoesWindowNameExist(AL.TrainWindowName) and WindowGetShowing(AL.TrainWindowName) then
					AL.RefreshTrainUI()
				end
				return
			end
		end
	end
end

function AL.ParseProgressSubGump(gumpID, data, preTexts)
	local rawWin = data and data.windowName
	if not rawWin or not DoesWindowNameExist(rawWin) then
		return
	end
	-- Real-server Gump 999139 (263x194): pet name & "0.04%".."100.00%" live in GenericGump.LabelsByWindow[rawWin]!
	local realLbls = CollectRealGumpLabels(rawWin, data, false)
	local texts = {}
	for _, lb in ipairs(realLbls) do
		table.insert(texts, lb.text)
	end
	if #texts == 0 and type(preTexts) == "table" then
		texts = preTexts
	end

	local tidSet = CollectGumpTidSet(data)
	local pctVal = tidSet[1153582] and 100.0 or nil
	local petName = ""
	for _, t in ipairs(texts) do
		local p = tonumber(string.match(t, "(%d+%.?%d*)%s*%%"))
		if p ~= nil and p >= 0 and p <= 100 then
			pctVal = p
		else
			local low = string.lower(t)
			if t == "完了" or low == "complete" or low == "completed" then
				pctVal = 100.0
			elseif not string.find(low, "training", 1, true)
				and not string.find(t, "訓練", 1, true)
				and not string.find(t, "進行状況", 1, true)
				and petName == "" then
				petName = t
			end
		end
	end

	if pctVal ~= nil then
		AL.ProgressSubGumps[gumpID] = rawWin
		AL.UpdatePetTrainingProgress(0, petName, pctVal, "subgump")
		if AL.GetShowPetBarGauge() then
			HideRawGump(gumpID, rawWin)
		else
			if GumpsParsing and GumpsParsing.ToShow then
				GumpsParsing.ToShow[gumpID] = 1
			end
		end
	end
end

local CATEGORY_SHORT_LABELS = {
	{ keys = { "ステータス", "stats" },                         short = "ステータス" },
	{ keys = { "抵抗", "resistance" },                          short = "属性抵抗" },
	{ keys = { "魔法スキル", "magic skill" },                   short = "魔法スキル上限" },
	{ keys = { "戦闘スキル", "combat skill" },                  short = "戦闘スキル上限" },
	{ keys = { "マジック能力", "magical abilit" },              short = "マジック能力" },
	{ keys = { "特別能力", "特殊能力", "special abilit" },      short = "特別能力" },
	{ keys = { "スペシャルムーブ", "special move" },            short = "スペシャルムーブ" },
	{ keys = { "範囲攻撃", "範囲効果", "area effect" },         short = "範囲攻撃能力" },
}

local function FormatTrainCategoryLabel(rawTxt, idxFallback)
	local s = tostring(rawTxt or "")
	local low = string.lower(s)
	for _, c in ipairs(CATEGORY_SHORT_LABELS) do
		for _, kw in ipairs(c.keys) do
			if string.find(s, kw, 1, true) or string.find(low, kw, 1, true) then
				return c.short
			end
		end
	end
	if s ~= "" then
		return s
	end
	return (CATEGORY_SHORT_LABELS[idxFallback] and CATEGORY_SHORT_LABELS[idxFallback].short) or ("カテゴリ " .. tostring(idxFallback or 1))
end

local function IsMageryMasteryTitle(optTitle)
	if type(optTitle) ~= "string" or optTitle == "" then
		return false
	end
	local low = string.lower(optTitle)
	return string.find(optTitle, "魔法マスタリー", 1, true) ~= nil
		or string.find(low, "magery mastery", 1, true) ~= nil
end

local function IsAbilityCategoryLabel(catLabel)
	return catLabel == "マジック能力"
		or catLabel == "特別能力"
		or catLabel == "スペシャルムーブ"
		or catLabel == "範囲攻撃能力"
end

local function IsSkillCapCategoryLabel(catLabel)
	return catLabel == "魔法スキル上限"
		or catLabel == "戦闘スキル上限"
end

local function IsNumericStatOrResistTitle(optTitle)
	if type(optTitle) ~= "string" or optTitle == "" then
		return false
	end
	local t = optTitle
	local low = string.lower(t)
	return t == "STR" or t == "DEX" or t == "INT"
		or t == "筋力" or t == "敏捷" or t == "知力"
		or low == "strength" or low == "dexterity" or low == "intelligence"
		or low == "hits" or low == "hit points" or low == "stamina" or low == "mana"
		or string.find(t, "ヒットポイント", 1, true) ~= nil
		or string.find(t, "スタミナ", 1, true) ~= nil
		or string.find(t, "マナ", 1, true) ~= nil
		or string.find(t, "ダメージ", 1, true) ~= nil
		or string.find(t, "抵抗", 1, true) ~= nil
		or string.find(low, "regen", 1, true) ~= nil
		or string.find(low, "damage", 1, true) ~= nil
		or string.find(low, "resist", 1, true) ~= nil
end

-- Option B (user-approved): Show CURRENT VALUES ONLY in List View (no guessed reference caps!).
-- Server-measured caps are shown strictly in Detail View where the server provides exact "cur/max".
function AL.LookupOptionCurrentValue(optTitle, lore, catLabel)
	if type(optTitle) ~= "string" or optTitle == "" then
		return ""
	end
	local t = optTitle
	local low = string.lower(t)
	local hasLore = (type(lore) == "table")

	-- 0. Magical Abilities / Special Abilities / Special Moves / Area Effects
	--    Never show "上限 100.0" for ability unlocks (they are ON/OFF unlocks, not skill cap raises!).
	if IsAbilityCategoryLabel(catLabel) or IsMageryMasteryTitle(t) then
		if hasLore and type(lore.abilitiesList) == "table" then
			for _, ab in ipairs(lore.abilitiesList) do
				if ab == t or string.lower(ab) == low then
					return "習得済"
				end
			end
		end
		if IsMageryMasteryTitle(t) then
			return "EI/魔法を習得"
		end
		return "能力習得"
	end

	if not hasLore then
		if IsSkillCapCategoryLabel(catLabel) then
			return "上限 100.0"
		end
		return ""
	end

	-- 1. Stats & Regen (check Regen before base HP/Stam/Mana!)
	if string.find(t, "ヒットポイント回復", 1, true) or string.find(low, "hit point regen", 1, true) then
		return tostring(tonumber(lore.regenHits) or 0)
	elseif string.find(t, "スタミナ回復", 1, true) or string.find(low, "stamina regen", 1, true) then
		return tostring(tonumber(lore.regenStam) or 0)
	elseif string.find(t, "マナ回復", 1, true) or string.find(low, "mana regen", 1, true) then
		return tostring(tonumber(lore.regenMana) or 0)
	elseif string.find(t, "ヒットポイント", 1, true) or low == "hits" or low == "hit points" then
		return (lore.hitsMax ~= nil) and tostring(lore.hitsMax) or ""
	elseif string.find(t, "スタミナ", 1, true) or low == "stamina" then
		return (lore.stamMax ~= nil) and tostring(lore.stamMax) or ""
	elseif string.find(t, "マナ", 1, true) or low == "mana" then
		return (lore.manaMax ~= nil) and tostring(lore.manaMax) or ""
	elseif t == "STR" or low == "strength" or t == "筋力" then
		return (lore.str ~= nil) and tostring(lore.str) or ""
	elseif t == "DEX" or low == "dexterity" or t == "敏捷" then
		return (lore.dex ~= nil) and tostring(lore.dex) or ""
	elseif t == "INT" or low == "intelligence" or t == "知力" then
		return (lore.int ~= nil) and tostring(lore.int) or ""
	elseif string.find(t, "ダメージ", 1, true) or string.find(low, "base damage", 1, true) or low == "damage" then
		return (lore.baseDamage and lore.baseDamage ~= "--") and tostring(lore.baseDamage) or ""
	end

	-- 2. Resistances (UO Gump 475 displays 0% as "---", so always show "0%" when absent/0)
	if string.find(t, "物理抵抗", 1, true) or string.find(low, "physical resist", 1, true) then
		return tostring(tonumber(lore.resPhys) or 0) .. "%"
	elseif string.find(t, "炎抵抗", 1, true) or string.find(t, "火炎抵抗", 1, true) or string.find(t, "熱抵抗", 1, true) or string.find(low, "fire resist", 1, true) then
		return tostring(tonumber(lore.resFire) or 0) .. "%"
	elseif string.find(t, "冷気抵抗", 1, true) or string.find(low, "cold resist", 1, true) then
		return tostring(tonumber(lore.resCold) or 0) .. "%"
	elseif string.find(t, "毒抵抗", 1, true) or string.find(low, "poison resist", 1, true) then
		return tostring(tonumber(lore.resPois) or 0) .. "%"
	elseif string.find(t, "エネルギー抵抗", 1, true) or string.find(low, "energy resist", 1, true) then
		return tostring(tonumber(lore.resEner) or 0) .. "%"
	end

	-- 3. Skills (only for Skill Cap categories or untyped fallback)
	local skDef = MatchSkillDef(0, t)
	if skDef and lore.skillMap and lore.skillMap[skDef.key] then
		local sk = lore.skillMap[skDef.key]
		return string.format("%.1f / %.1f", tonumber(sk.cur) or 0, tonumber(sk.cap) or 100)
	elseif IsSkillCapCategoryLabel(catLabel) or (catLabel == nil and string.find(t, "[", 1, true) and string.find(t, "]", 1, true)) then
		return "上限 100.0"
	end

	-- 4. Learned abilities check
	if type(lore.abilitiesList) == "table" then
		for _, ab in ipairs(lore.abilitiesList) do
			if ab == t or string.lower(ab) == low then
				return "習得済"
			end
		end
	end
	return ""
end

local function InferCategoryIndexFromOptions(categories, options, fallbackIdx)
	local numCats = (type(categories) == "table") and #categories or 0
	if numCats == 0 then
		return 1
	end
	local safeFallback = math.max(1, math.min(numCats, tonumber(fallbackIdx) or 1))
	if type(options) ~= "table" or #options == 0 then
		return safeFallback
	end
	local hasStat, hasResist, hasMagicCap, hasCombatCap, hasMagicAbil, hasMastery = false, false, false, false, false, false
	for _, opt in ipairs(options) do
		local title = opt.title or ""
		local low = string.lower(title)
		if string.find(title, "ヒットポイント", 1, true) or title == "STR" or string.find(low, "hit point", 1, true) then
			hasStat = true
		elseif string.find(title, "物理抵抗", 1, true) or string.find(low, "physical resist", 1, true) then
			hasResist = true
		elseif IsMageryMasteryTitle(title) then
			hasMastery = true
			hasMagicAbil = true
		elseif string.find(title, "Resistance", 1, true) or string.find(title, "Meditation", 1, true)
			or string.find(title, "Evaluating", 1, true) or string.find(title, "Focus", 1, true)
			or string.find(title, "Spirit Speak", 1, true) then
			hasMagicCap = true
		elseif string.find(title, "Wrestling", 1, true) or string.find(title, "Anatomy", 1, true)
			or string.find(title, "Tactics", 1, true) or string.find(title, "Healing", 1, true)
			or string.find(title, "Parrying", 1, true) then
			hasCombatCap = true
		elseif string.find(title, "Chivalry", 1, true) or string.find(title, "Discordance", 1, true)
			or string.find(title, "Mysticism", 1, true) or string.find(title, "Spellweaving", 1, true)
			or string.find(title, "Poisoning", 1, true) or string.find(title, "Bushido", 1, true)
			or string.find(title, "Ninjitsu", 1, true) then
			hasMagicAbil = true
		end
	end
	local wantShort = nil
	if hasStat then
		wantShort = "ステータス"
	elseif hasResist then
		wantShort = "属性抵抗"
	elseif hasMastery or (hasMagicAbil and not hasMagicCap and not hasCombatCap) then
		wantShort = "マジック能力"
	elseif hasMagicCap then
		wantShort = "魔法スキル上限"
	elseif hasCombatCap then
		wantShort = "戦闘スキル上限"
	end
	if wantShort then
		for idx = 1, numCats do
			if categories[idx] and categories[idx].label == wantShort then
				return idx
			end
		end
	end
	return safeFallback
end

function AL.ParsePetTrainingGump(gumpID, data)
	if type(data) ~= "table" or not data.windowName or not DoesWindowNameExist(data.windowName) then
		return false
	end
	local rawWin = data.windowName
	AL.TrainGumpId = gumpID
	AL.TrainRawWin = rawWin

	local gumpW, gumpH = 574, 560
	if WindowGetDimensions then
		local rw, rh = WindowGetDimensions(rawWin)
		if rw and rw > 100 then gumpW = rw end
		if rh and rh > 100 then gumpH = rh end
	end

	local tidSet  = CollectGumpTidSet(data)
	local visLbls = CollectRealGumpLabels(rawWin, data, true)

	-- Determine List Mode (574x560, tid 1157485) vs Detail/Adjust Mode (574x470, tid 1157486)
	local isDetail = false
	if tidSet[1157486] then
		isDetail = true
	elseif tidSet[1157485] then
		isDetail = false
	elseif gumpH <= 495 then
		isDetail = true
	end

	local lore = AL.CurrentLore
	local petName = (lore and lore.name ~= "" and lore.name) or AL.TrainModel.petName or "対象ペット"
	local petId   = (lore and tonumber(lore.mobileId)) or AL.LastTrainingPetId or 0
	local sess    = AL.EnsureTrainSessionForPet(petName, petId)

	local tm = AL.TrainModel
	tm.petName         = petName
	tm.slotsCur        = (lore and lore.slotsCur) or tm.slotsCur
	tm.slotsTarget     = (lore and lore.slotsMax) or tm.slotsTarget or 5
	tm.resProjectedSum = (lore and lore.resTotal and lore.resTotal > 0) and lore.resTotal or tm.resProjectedSum
	if sess.lastPoints ~= nil then
		tm.pointsRemaining = sess.lastPoints
	end

	if isDetail then
		tm.viewMode = "detail"
		local d = tm.detail
		d.propName        = ""
		d.weightStr       = ""
		d.descText        = ""
		d.requirements    = {}
		d.reqEntries      = {}
		d.reqPointSum     = 0
		d.isPowerScroll   = false
		d.isMageryMastery = false
		d.isBinaryAbility = false
		d.spentPoints     = nil
		d.coeffStr        = ""
		d.pointsRem       = nil
		d.intensityStr    = ""
		d.intensityCur    = nil
		d.intensityMax    = nil
		d.resultLabel     = ""
		d.resultValStr    = ""
		d.stepBtns        = {}
		d.backBtnWin      = nil
		d.trainBtnWin     = nil

		-- Extract detail fields by exact verified coordinates from real-server Gump 999137 (574x470)
		local reqRows = {}
		for _, lb in ipairs(visLbls) do
			local x, y, txt = lb.x, lb.y, lb.text
			if x >= 100 and x <= 290 and y >= 70 and y <= 92 and d.propName == "" then
				d.propName = txt
			elseif x >= 100 and x <= 290 and y >= 93 and y <= 116 and d.weightStr == "" then
				d.weightStr = txt
			elseif x >= 295 and y >= 45 and y <= 196 then
				if d.descText == "" then
					d.descText = txt
				else
					d.descText = d.descText .. " " .. txt
				end
			elseif x < 295 and y >= 212 and y <= 342 then
				-- Pair same-row requirement labels (e.g. "Magery [魔法]" + "500")
				local placed = false
				for _, rr in ipairs(reqRows) do
					if math.abs(rr.y - y) <= 6 then
						table.insert(rr.parts, { x = x, text = txt })
						placed = true
						break
					end
				end
				if not placed then
					table.insert(reqRows, { y = y, parts = { { x = x, text = txt } } })
				end
			elseif x >= 260 and x <= 300 and y >= 358 and y <= 390 and txt ~= "<" and txt ~= ">" then
				d.coeffStr = txt
			elseif x >= 400 and y >= 210 and y <= 232 then
				local pNum = ParseCleanNumbers(txt)
				if pNum ~= nil then
					d.pointsRem = pNum
				end
			elseif x >= 400 and y >= 233 and y <= 252 then
				d.intensityStr = txt
				local c1, c2 = ParseCleanNumbers(txt)
				d.intensityCur = c1
				d.intensityMax = c2
			elseif x >= 295 and x < 445 and y >= 253 and y <= 278 and d.resultLabel == "" then
				d.resultLabel = txt
			elseif x >= 400 and y >= 253 and y <= 278 then
				d.resultValStr = txt
			end
		end

		table.sort(reqRows, function(a, b) return a.y < b.y end)
		local descLow = string.lower(d.descText or "")
		if string.find(d.descText or "", "パワースクロール", 1, true) or string.find(descLow, "power scroll", 1, true) then
			d.isPowerScroll = true
		end
		for _, rr in ipairs(reqRows) do
			table.sort(rr.parts, function(a, b) return a.x < b.x end)
			if #rr.parts == 2 then
				local lTxt = rr.parts[1].text
				local rTxt = rr.parts[2].text
				local rClean = string.gsub(rTxt, ",", "")
				local rNum = tonumber(rClean)
				local rawLine = lTxt .. ": " .. rTxt
				table.insert(d.requirements, rawLine)
				table.insert(d.reqEntries, { label = lTxt, costNum = rNum, rawText = rawLine })
				if rNum and rNum > 0 then
					d.reqPointSum = d.reqPointSum + rNum
				end
				if string.find(rawLine, "パワースクロール", 1, true) or string.find(string.lower(rawLine), "power scroll", 1, true) then
					d.isPowerScroll = true
				end
			else
				local pTexts = {}
				for _, pt in ipairs(rr.parts) do table.insert(pTexts, pt.text) end
				local rawLine = table.concat(pTexts, " ")
				table.insert(d.requirements, rawLine)
				table.insert(d.reqEntries, { label = rawLine, costNum = nil, rawText = rawLine })
				if string.find(rawLine, "パワースクロール", 1, true) or string.find(string.lower(rawLine), "power scroll", 1, true) then
					d.isPowerScroll = true
				end
			end
		end
		if d.isPowerScroll then
			d.reqPointSum = 0
		end
		d.isMageryMastery = IsMageryMasteryTitle(d.propName)
		-- Detect ALL ON/OFF binary abilities reliably:
		--   1) Magical Abilities (1/1)
		--   2) Special Abilities / Special Moves / Area Effects (100/100, weight 1.0x)
		local activeCatObj = tm.categories and tm.categories[tm.activeCatIdx]
		local activeCatLabel = activeCatObj and activeCatObj.label or nil
		local isAbilityDesc = string.find(d.descText or "", "特別能力", 1, true) ~= nil
			or string.find(d.descText or "", "スペシャルムーブ", 1, true) ~= nil
			or string.find(d.descText or "", "範囲攻撃", 1, true) ~= nil
			or string.find(d.descText or "", "範囲効果", 1, true) ~= nil
			or string.find(d.descText or "", "応用能力", 1, true) ~= nil
			or string.find(descLow, "special abilit", 1, true) ~= nil
			or string.find(descLow, "special move", 1, true) ~= nil
			or string.find(descLow, "area effect", 1, true) ~= nil
		local iMaxNum = tonumber(d.intensityMax)
		local isNumericStat = IsNumericStatOrResistTitle(d.propName)
		d.isBinaryAbility = (not d.isPowerScroll) and (not isNumericStat) and (
			(iMaxNum == 1)
			or IsAbilityCategoryLabel(activeCatLabel)
			or isAbilityDesc
			or (iMaxNum == 100 and d.weightStr == "1.0x")
		)
		-- For 100/100 abilities (Special Moves / Special Abilities / Area Effects), the ability itself costs intensityCur (100 pt)
		-- PLUS any bundled skill cost in reqPointSum (e.g. Feint 100 + Bushido 500 = 600 pt)!
		-- For 1/1 abilities (Magical Abilities), the cost is strictly reqPointSum (e.g. Chivalry 500, Magery Mastery 500+1000=1500).
		d.abilityBaseCost = (d.isBinaryAbility and iMaxNum and iMaxNum >= 10) and (tonumber(d.intensityCur) or 0) or 0
		d.abilityTotalCost = d.isBinaryAbility and (d.abilityBaseCost + (d.reqPointSum or 0)) or 0

		-- Bind Detail Buttons: k=1,3,5,7,9,11 = <<< << < > >> >>>, k=13 = Back, k=14 = Train Pet
		if type(data.Buttons) == "table" then
			local stepKeys = { 1, 3, 5, 7, 9, 11 }
			for sIdx, sk in ipairs(stepKeys) do
				local bw = data.Buttons[sk]
				if type(bw) == "string" and DoesWindowNameExist(bw) then
					d.stepBtns[sIdx] = bw
				end
			end
			if type(data.Buttons[13]) == "string" and DoesWindowNameExist(data.Buttons[13]) then
				d.backBtnWin = data.Buttons[13]
			end
			if type(data.Buttons[14]) == "string" and DoesWindowNameExist(data.Buttons[14]) then
				d.trainBtnWin = data.Buttons[14]
			end
		end

		-- Track initial baseline & accurate point cost
		-- Real-server verified: numeric stats/resists/DPS ALWAYS open at pet's live current value (0 steps added yet),
		-- so using server d.resultValStr directly avoids stale Lore values or min-max vs DPS format mismatches!
		local isNewProp = (d.propName ~= "" and d.basePropName ~= d.propName)
		if isNewProp then
			d.basePropName = d.propName
			if d.isBinaryAbility then
				d.baseValStr = "未習得"
			elseif d.isPowerScroll then
				local skDef = MatchSkillDef(0, d.propName)
				local curCap = (skDef and lore and lore.skillMap and lore.skillMap[skDef.key] and tonumber(lore.skillMap[skDef.key].cap)) or 100.0
				d.baseValStr = string.format("%.1f", curCap)
			else
				d.baseValStr = d.resultValStr
			end
		end

		local isBinarySelected = d.isBinaryAbility and (((tonumber(d.resultValStr) or 0) >= 1) or ((tonumber(d.intensityCur) or 0) >= 1))
		if d.isBinaryAbility and (d.abilityTotalCost or 0) > 0 and d.pointsRem ~= nil then
			-- Server gives exact remaining points after selecting this binary ability AND its exact cost breakdown!
			local abilCost = isBinarySelected and d.abilityTotalCost or 0
			local preBal = d.pointsRem + abilCost
			d.entryPoints = preBal
			d.spentPoints = abilCost
			sess.lastPoints = preBal
		elseif isNewProp then
			if d.pointsRem ~= nil then
				if d.baseValStr == d.resultValStr then
					-- Fail-safe: if remaining points jumped UP sharply on a new prop, a new training stage has started
					if (tonumber(sess.appliedCount) or 0) > 0 and sess.lastPoints ~= nil and d.pointsRem > (sess.lastPoints + 50) then
						AL.ResetTrainSession(true)
					end
					d.entryPoints = d.pointsRem
					sess.lastPoints = d.pointsRem
				elseif sess.lastPoints ~= nil and sess.lastPoints >= d.pointsRem then
					d.entryPoints = sess.lastPoints
				else
					d.entryPoints = d.pointsRem
				end
			else
				d.entryPoints = sess.lastPoints
			end
		end
		if d.pointsRem ~= nil then
			tm.pointsRemaining = d.pointsRem
			if not d.isBinaryAbility and d.entryPoints ~= nil and d.pointsRem > d.entryPoints then
				d.entryPoints = d.pointsRem
				sess.lastPoints = d.pointsRem
			end
			if d.spentPoints == nil and d.entryPoints ~= nil then
				d.spentPoints = math.max(0, d.entryPoints - d.pointsRem)
			end
			if sess.lastPoints == nil then
				sess.lastPoints = d.entryPoints or d.pointsRem
			end
		end
		if d.propName ~= "" then
			tm.selectedOptTitle = d.propName
		end
		return true
	end

	-- LIST MODE (999137 574x560)
	tm.viewMode       = "list"
	tm.categories     = {}
	tm.options        = {}
	tm.cancelBtnWin   = nil
	tm.infoBtnWin     = nil
	tm.planBtnWin     = nil
	tm.prevPageBtnWin = nil
	tm.nextPageBtnWin = nil
	-- Reset detail baseline when back in List View; commit latest known points if unchanged
	if tm.detail.basePropName ~= "" then
		if tm.detail.entryPoints ~= nil and sess.lastPoints == nil then
			sess.lastPoints = tm.detail.entryPoints
		end
		tm.detail.basePropName = ""
	end

	-- Classify List buttons strictly by real (x, y) coordinates (pets with learned abilities have <8 categories,
	-- so right-pane options may start at k=9 or k=10 instead of k=12!):
	--   Footer (y >= 450):    x < 160 = Cancel, 160..340 = Plan, x >= 340 = Info
	--   Left Categories:      x < 180 and y in 65..440
	--   Right Options:        x >= 200 and y in 65..440
	if type(data.Buttons) == "table" then
		local function FindLabelNearY(minX, maxX, targetY)
			local bestTxt, bestDY = nil, 12
			for _, lb in ipairs(visLbls) do
				if lb.x >= minX and lb.x <= maxX then
					local dy = math.abs(lb.y - targetY)
					if dy <= bestDY then
						bestDY = dy
						bestTxt = lb.text
					end
				end
			end
			return bestTxt
		end

		local catBtns = {}
		local optBtns = {}
		for k, bw in pairs(data.Buttons) do
			if type(bw) == "string" and DoesWindowNameExist(bw) then
				local bx, by = GetGumpRelativeCoords(bw, rawWin)
				bx = math.floor(bx + 0.5)
				by = math.floor(by + 0.5)
				if by >= 450 then
					if bx < 160 then
						tm.cancelBtnWin = bw
					elseif bx < 340 then
						tm.planBtnWin = bw
					else
						tm.infoBtnWin = bw
					end
				elseif by >= 65 and by < 445 then
					if bx < 180 then
						table.insert(catBtns, { win = bw, x = bx, y = by, key = tonumber(k) or 999 })
					elseif bx >= 200 then
						table.insert(optBtns, { win = bw, x = bx, y = by, key = tonumber(k) or 999 })
					end
				end
			end
		end

		table.sort(catBtns, function(a, b)
			if a.y ~= b.y then return a.y < b.y end
			return a.key < b.key
		end)
		table.sort(optBtns, function(a, b)
			if a.y ~= b.y then return a.y < b.y end
			return a.key < b.key
		end)

		for cIdx, cb in ipairs(catBtns) do
			local rawTxt = FindLabelNearY(55, 255, cb.y) or ""
			table.insert(tm.categories, {
				catIdx = cIdx,
				label  = FormatTrainCategoryLabel(rawTxt, cIdx),
				rawTxt = rawTxt,
				btnWin = cb.win,
			})
		end

		for _, ob in ipairs(optBtns) do
			local titleTxt = FindLabelNearY(290, 560, ob.y)
			if titleTxt and titleTxt ~= "" then
				table.insert(tm.options, {
					title  = titleTxt,
					curVal = "",
					btnWin = ob.win,
				})
			end
		end
	end

	local prevCatIdx = tm.activeCatIdx
	tm.activeCatIdx = InferCategoryIndexFromOptions(tm.categories, tm.options, tm.activeCatIdx)
	local activeCatLabel = (tm.categories[tm.activeCatIdx] and tm.categories[tm.activeCatIdx].label) or nil
	for _, opt in ipairs(tm.options) do
		opt.curVal = AL.LookupOptionCurrentValue(opt.title, lore, activeCatLabel)
	end
	if sess.lastPoints ~= nil then
		tm.pointsRemaining = sess.lastPoints
	end
	if prevCatIdx ~= tm.activeCatIdx then
		tm.optPage = 1
	else
		local maxP = math.max(1, math.ceil(#tm.options / AL.TRAIN_ITEM_SLOTS))
		tm.optPage = math.max(1, math.min(maxP, tonumber(tm.optPage) or 1))
	end
	if not AL._PendingTrainNav then
		tm.selectedOptTitle = nil
	end
	return true
end

function AL.MarkTrainTransition(durationSec)
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	AL._TrainTransitionUntil = now + (tonumber(durationSec) or 1.5)
	AL._TrainMissingSince = nil
end

function AL.CloseTrainHistoryWindow()
	local hWin = AL.TrainHistoryWindowName
	if DoesWindowNameExist(hWin) then
		if Artemis.UI and Artemis.UI.SaveWindowPos then
			Artemis.UI.SaveWindowPos(hWin)
		end
		WindowSetShowing(hWin, false)
	end
end

function AL.EnsureTrainHistoryWindowCreated()
	local win = AL.TrainHistoryWindowName
	if DoesWindowNameExist(win) then
		return
	end
	local UI = Artemis.UI
	if not UI then return end
	local theme = (Artemis.Config and Artemis.Config.Theme) or {}

	UI.CreateWindow({
		name     = win,
		width    = AL.HIST_W,
		height   = AL.HIST_H,
		point    = "center",
		x        = 180,
		y        = 0,
		visible  = false,
		movable  = true,
		savePos  = true,
		onRClick = function()
			AL.CloseTrainHistoryWindow()
		end,
	})

	UI.CreateLabel(win, win .. "Title", {
		text      = "ペット強化履歴（全件一覧）",
		x         = 14,
		y         = 8,
		width     = 380,
		height    = 22,
		fontScale = 0.84,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})
	UI.CreateButton(win, win .. "BtnClose", {
		text    = "X",
		x       = AL.HIST_W - 38,
		y       = 6,
		width   = 26,
		height  = 22,
		style   = "danger",
		tooltip = "強化履歴ウィンドウを閉じます（右クリックでも閉じられます）",
		onClick = function()
			AL.CloseTrainHistoryWindow()
		end,
	})
	UI.CreateDivider(win, win .. "HdrDiv", {
		x = 12, y = 33, width = AL.HIST_W - 24, height = 1,
	})

	UI.CreateCard(win, win .. "SummaryCard", {
		x = 12, y = 38, width = AL.HIST_W - 24, height = 30,
	})
	UI.CreateLabel(win, win .. "HistSummaryPet", {
		text      = "対象: ---",
		x         = 22,
		y         = 44,
		width     = 206,
		height    = 18,
		fontScale = 0.74,
		wordWrap  = false,
		color     = { r = 244, g = 247, b = 250 },
	})
	UI.CreateLabel(win, win .. "HistSummaryTotals", {
		text      = "累計: 0回 / 消費 -0 pt",
		x         = 230,
		y         = 44,
		width     = 244,
		height    = 18,
		align     = "right",
		fontScale = 0.74,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})

	UI.CreateCard(win, win .. "TableCard", {
		x = 12, y = 74, width = AL.HIST_W - 24, height = 282,
	})
	UI.CreateLabel(win, win .. "ColSeq", {
		text = "#", x = 20, y = 80, width = 36, height = 16, fontScale = 0.70, wordWrap = false,
		color = { r = 148, g = 163, b = 184 },
	})
	UI.CreateLabel(win, win .. "ColProp", {
		text = "強化項目", x = 58, y = 80, width = 178, height = 16, fontScale = 0.70, wordWrap = false,
		color = { r = 148, g = 163, b = 184 },
	})
	UI.CreateLabel(win, win .. "ColChange", {
		text = "変更内容", x = 238, y = 80, width = 152, height = 16, fontScale = 0.70, wordWrap = false,
		color = { r = 148, g = 163, b = 184 },
	})
	UI.CreateLabel(win, win .. "ColCost", {
		text = "消費pt", x = 392, y = 80, width = 82, height = 16, align = "right", fontScale = 0.70, wordWrap = false,
		color = { r = 148, g = 163, b = 184 },
	})
	UI.CreateDivider(win, win .. "TblHdrDiv", {
		x = 18, y = 99, width = AL.HIST_W - 36, height = 1,
	})

	-- Fixed 12-row reusable pool (zero dynamic window churn!)
	for rIdx = 1, AL.HIST_ROWS do
		local ry = 105 + (rIdx - 1) * 20
		local pfx = win .. "HistRow" .. rIdx
		UI.CreateLabel(win, pfx .. "Seq", {
			text = "", x = 20, y = ry, width = 36, height = 18, fontScale = 0.72, wordWrap = false,
			color = { r = 125, g = 211, b = 252 },
		})
		UI.CreateLabel(win, pfx .. "Prop", {
			text = "", x = 58, y = ry, width = 178, height = 18, fontScale = 0.72, wordWrap = false,
			color = { r = 244, g = 247, b = 250 },
		})
		UI.CreateLabel(win, pfx .. "Change", {
			text = "", x = 238, y = ry, width = 152, height = 18, fontScale = 0.72, wordWrap = false,
			color = { r = 134, g = 239, b = 172 },
		})
		UI.CreateLabel(win, pfx .. "Cost", {
			text = "", x = 392, y = ry, width = 82, height = 18, align = "right", fontScale = 0.72, wordWrap = false,
			color = { r = 250, g = 204, b = 21 },
		})
	end

	UI.CreateButton(win, win .. "BtnHistPrev", {
		text      = "◀ 前頁",
		x         = 12,
		y         = 364,
		width     = 82,
		height    = 26,
		fontScale = 0.72,
		style     = "default",
		tooltip   = "前の履歴ページを表示します。",
		onClick   = function()
			if AL.TrainHistoryPage > 1 then
				AL.TrainHistoryPage = AL.TrainHistoryPage - 1
				AL.RefreshTrainHistoryUI()
			end
		end,
	})
	UI.CreateLabel(win, win .. "HistPageLbl", {
		text      = "1 / 1 ページ（全 0 件）",
		x         = 100,
		y         = 369,
		width     = 210,
		height    = 18,
		align     = "center",
		fontScale = 0.72,
		wordWrap  = false,
		color     = { r = 186, g = 210, b = 236 },
	})
	UI.CreateButton(win, win .. "BtnHistNext", {
		text      = "次頁 ▶",
		x         = 316,
		y         = 364,
		width     = 82,
		height    = 26,
		fontScale = 0.72,
		style     = "default",
		tooltip   = "次の履歴ページを表示します。",
		onClick   = function()
			local hist = AL.TrainSession and AL.TrainSession.history or {}
			local maxP = math.max(1, math.ceil(#hist / AL.HIST_ROWS))
			if AL.TrainHistoryPage < maxP then
				AL.TrainHistoryPage = AL.TrainHistoryPage + 1
				AL.RefreshTrainHistoryUI()
			end
		end,
	})
	UI.CreateButton(win, win .. "BtnHistClose", {
		text      = "閉じる",
		x         = 408,
		y         = 364,
		width     = 76,
		height    = 26,
		fontScale = 0.72,
		style     = "default",
		tooltip   = "履歴ウィンドウを閉じます。",
		onClick   = function()
			AL.CloseTrainHistoryWindow()
		end,
	})
end

function AL.RefreshTrainHistoryUI()
	local win = AL.TrainHistoryWindowName
	if not DoesWindowNameExist(win) then
		return
	end
	local UI = Artemis.UI
	if not UI then return end

	local sess = AL.TrainSession or {}
	local hist = sess.history or {}
	local totalItems = #hist
	local totalCost = 0
	for i = 1, totalItems do
		local c = tonumber(hist[i].costPt) or 0
		if c > 0 then
			totalCost = totalCost + c
		end
	end

	local petName = (AL.TrainModel and AL.TrainModel.petName) or (AL.CurrentLore and AL.CurrentLore.name) or "---"
	UI.SetText(win .. "HistSummaryPet", "対象: " .. tostring(petName), { r = 244, g = 247, b = 250 })
	UI.SetText(win .. "HistSummaryTotals", string.format("累計: %d回 / 消費 -%d pt", totalItems, totalCost), { r = 250, g = 204, b = 21 })

	local maxP = math.max(1, math.ceil(totalItems / AL.HIST_ROWS))
	AL.TrainHistoryPage = math.max(1, math.min(maxP, tonumber(AL.TrainHistoryPage) or 1))
	local startIdx = (AL.TrainHistoryPage - 1) * AL.HIST_ROWS + 1

	for rIdx = 1, AL.HIST_ROWS do
		local pfx = win .. "HistRow" .. rIdx
		local rec = hist[startIdx + rIdx - 1]
		if rec then
			UI.SetText(pfx .. "Seq", string.format("#%d", tonumber(rec.seq) or (startIdx + rIdx - 1)), { r = 125, g = 211, b = 252 })
			local propFit = UI.FitTextToWidth and UI.FitTextToWidth(tostring(rec.prop or ""), nil, 0.72, 174) or tostring(rec.prop or "")
			UI.SetText(pfx .. "Prop", propFit, { r = 244, g = 247, b = 250 })
			local chgStr = "--"
			if rec.beforeVal and rec.beforeVal ~= "" and rec.afterVal and rec.afterVal ~= "" and rec.beforeVal ~= rec.afterVal then
				chgStr = string.format("%s ➔ %s", tostring(rec.beforeVal), tostring(rec.afterVal))
			elseif rec.afterVal and rec.afterVal ~= "" then
				chgStr = tostring(rec.afterVal)
			end
			UI.SetText(pfx .. "Change", chgStr, { r = 134, g = 239, b = 172 })
			local cVal = tonumber(rec.costPt) or 0
			UI.SetText(pfx .. "Cost", (cVal > 0) and string.format("-%d pt", cVal) or "--", { r = 250, g = 204, b = 21 })
		elseif rIdx == 1 and totalItems == 0 then
			UI.SetText(pfx .. "Seq", "")
			UI.SetText(pfx .. "Prop", "まだ強化が実行されていません", { r = 148, g = 163, b = 184 })
			UI.SetText(pfx .. "Change", "")
			UI.SetText(pfx .. "Cost", "")
		else
			UI.SetText(pfx .. "Seq", "")
			UI.SetText(pfx .. "Prop", "")
			UI.SetText(pfx .. "Change", "")
			UI.SetText(pfx .. "Cost", "")
		end
	end

	UI.SetText(win .. "HistPageLbl", string.format("%d / %d ページ（全 %d 件）", AL.TrainHistoryPage, maxP, totalItems), { r = 186, g = 210, b = 236 })
	WindowSetShowing(win .. "BtnHistPrev", AL.TrainHistoryPage > 1)
	WindowSetShowing(win .. "BtnHistNext", AL.TrainHistoryPage < maxP)
end

function AL.ToggleTrainHistoryWindow()
	AL.EnsureTrainHistoryWindowCreated()
	local win = AL.TrainHistoryWindowName
	if not DoesWindowNameExist(win) then return end
	if WindowGetShowing(win) then
		AL.CloseTrainHistoryWindow()
	else
		local hist = AL.TrainSession and AL.TrainSession.history or {}
		AL.TrainHistoryPage = math.max(1, math.ceil(#hist / AL.HIST_ROWS))
		WindowSetShowing(win, true)
		AL.ApplyWindowScaleTo(win, AL.HIST_W, AL.HIST_H, true)
		AL.RefreshTrainHistoryUI()
	end
end

-- Executes a queued 1-click navigation (e.g. clicking another Option or Category directly while in Detail Mode)
-- once the server's intermediate List Mode Gump 999137 arrives. Only triggers read-only navigation buttons!
function AL.TryExecutePendingTrainNav()
	local nav = AL._PendingTrainNav
	if not nav then
		return false
	end
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if nav.expire and now > nav.expire then
		AL._PendingTrainNav = nil
		return false
	end
	local tm = AL.TrainModel
	if not tm or tm.viewMode ~= "list" or not AL.TrainRawWin then
		return false
	end
	AL._PendingTrainNav = nil
	if nav.kind == "option" and nav.optTitle then
		for _, opt in ipairs(tm.options or {}) do
			if opt.title == nav.optTitle and opt.btnWin then
				tm.selectedOptTitle = opt.title
				AL.MarkTrainTransition(2.0)
				PressRawButtonByWin(AL.TrainRawWin, opt.btnWin)
				return true
			end
		end
	elseif nav.kind == "category" then
		local targetCat = nil
		for _, cat in ipairs(tm.categories or {}) do
			if nav.catLabel and cat.label == nav.catLabel then
				targetCat = cat
				break
			end
		end
		if not targetCat and nav.catIdx and tm.categories then
			targetCat = tm.categories[nav.catIdx]
		end
		if targetCat and targetCat.btnWin and targetCat.catIdx ~= tm.activeCatIdx then
			tm.activeCatIdx = targetCat.catIdx
			tm.selectedOptTitle = nil
			AL.MarkTrainTransition(2.0)
			PressRawButtonByWin(AL.TrainRawWin, targetCat.btnWin)
			return true
		end
	elseif nav.kind == "info" and tm.infoBtnWin then
		PressRawButtonByWin(AL.TrainRawWin, tm.infoBtnWin)
		return false
	elseif nav.kind == "plan" and tm.planBtnWin then
		PressRawButtonByWin(AL.TrainRawWin, tm.planBtnWin)
		return false
	end
	return false
end

function AL.CloseTrainWindow(sendServerCancel, skipAutoLoreReopen)
	AL._TrainTransitionUntil = 0
	AL._TrainMissingSince = nil
	AL._PendingTrainNav = nil
	-- Keep ArtemisPetTrainHistoryWindow open across 999138 confirm / post-commit refresh / close
	-- so the user never has to reopen it after each enhancement (closed only via its own X / Close / right-click / toggle).
	local win = AL.TrainWindowName
	if DoesWindowNameExist(win) then
		if Artemis.UI and Artemis.UI.SaveWindowPos then
			Artemis.UI.SaveWindowPos(win)
		end
		WindowSetShowing(win, false)
	end
	if sendServerCancel then
		if AL.TrainRawWin and AL.TrainModel.cancelBtnWin and DoesWindowNameExist(AL.TrainRawWin) and DoesWindowNameExist(AL.TrainModel.cancelBtnWin) then
			PressRawButtonByWin(AL.TrainRawWin, AL.TrainModel.cancelBtnWin)
		elseif AL.TrainGumpId and AL.TrainRawWin then
			CloseRawGumpOnServer(AL.TrainGumpId, AL.TrainRawWin)
		end
	end
	-- After committing enhancements, immediately reflect updated Lore on ArtemisAnimalLoreWindow
	-- and release the stale pre-training hidden Gump 475 so subsequent Lore/Training calls get fresh server data!
	if not skipAutoLoreReopen and AL._LoreDirtyAfterTrain and AL.CurrentLore
		and not AL.LoreSessionStandard and AL.GetLoreDisplayMode() == "artemis" then
		if AL._StalePreTrainLoreWin and DoesWindowNameExist(AL._StalePreTrainLoreWin)
			and WindowGetShowing and not WindowGetShowing(AL._StalePreTrainLoreWin) then
			CloseRawGumpOnServer(AL.GUMP_ANIMAL_LORE, AL._StalePreTrainLoreWin)
			AL.CurrentLore.rawWin = nil
			AL._StalePreTrainLoreWin = nil
		end
		AL.EnsureLoreWindowCreated()
		local firstShow = not WindowGetShowing(AL.LoreWindowName)
		WindowSetShowing(AL.LoreWindowName, true)
		AL.ApplyWindowScaleTo(AL.LoreWindowName, AL.LORE_W, AL.LORE_H, firstShow)
		AL.RefreshLoreUI()
	end
end

function AL.SwitchTrainToStandard()
	AL.TrainSessionStandard = true
	AL.CloseTrainWindow(false, true)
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

-- (Removed duplicate legacy ReopenLastLoreWindow / RequestAnimalLoreSkill overrides; canonical implementations live at Section 7)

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
			AL.CloseTrainWindow(true)
		end,
	})

	-- ================================================================
	-- Header Bar (y = 6..32)
	-- ================================================================
	UI.CreateLabel(win, win .. "Title", {
		text      = "ペット強化ダッシュボード",
		x         = 14,
		y         = 8,
		width     = 222,
		height    = 22,
		fontScale = 0.84,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	UI.CreateCard(win, win .. "ModeChip", {
		x      = 240,
		y      = 6,
		width  = 134,
		height = 22,
		bg     = { r = 18, g = 46, b = 68, a = 0.94 },
		border = { r = 56, g = 189, b = 248, a = 0.92 },
	})
	UI.CreateLabel(win, win .. "ModeChipLbl", {
		text      = "項目選択",
		x         = 242,
		y         = 8,
		width     = 130,
		height    = 18,
		align     = "center",
		fontScale = 0.72,
		wordWrap  = false,
		color     = { r = 125, g = 211, b = 252 },
	})

	local scX = 382
	for idx, scVal in ipairs(AL.SCALE_CHOICES) do
		local pct = math.floor(scVal * 100 + 0.5)
		local scCopy = scVal
		UI.CreateButton(win, win .. "BtnScale" .. idx, {
			text      = string.format("%d%%", pct),
			x         = scX,
			y         = 6,
			width     = (pct >= 100) and 42 or 36,
			height    = 22,
			fontScale = 0.72,
			style     = "default",
			tooltip   = string.format("ペット強化ウィンドウの表示サイズを %d%% に切り替えます。", pct),
			onClick   = function()
				AL.SetWindowScale(scCopy)
			end,
		})
		scX = scX + ((pct >= 100) and 45 or 39)
	end

	UI.CreateButton(win, win .. "BtnInfo", {
		text      = "情報",
		x         = 730,
		y         = 6,
		width     = 54,
		height    = 22,
		fontScale = 0.72,
		style     = "default",
		tooltip   = "ペット訓練の公式ヘルプ（純正情報ガンプ 999140）を開きます。",
		onClick   = function()
			local tm = AL.TrainModel
			if tm.viewMode == "detail" and tm.detail and tm.detail.backBtnWin and AL.TrainRawWin then
				local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
				AL._PendingTrainNav = { kind = "info", expire = now + 3.0 }
				AL.MarkTrainTransition(3.0)
				PressRawButtonByWin(AL.TrainRawWin, tm.detail.backBtnWin)
			elseif tm.infoBtnWin and AL.TrainRawWin then
				PressRawButtonByWin(AL.TrainRawWin, tm.infoBtnWin)
			end
		end,
	})

	UI.CreateButton(win, win .. "BtnPlan", {
		text      = "プラン",
		x         = 788,
		y         = 6,
		width     = 68,
		height    = 22,
		fontScale = 0.72,
		style     = "default",
		tooltip   = "純正の訓練プラン画面（残り訓練ポイント・計画表 999141）を開きます。",
		onClick   = function()
			local tm = AL.TrainModel
			if tm.viewMode == "detail" and tm.detail and tm.detail.backBtnWin and AL.TrainRawWin then
				local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
				AL._PendingTrainNav = { kind = "plan", expire = now + 3.0 }
				AL.MarkTrainTransition(3.0)
				PressRawButtonByWin(AL.TrainRawWin, tm.detail.backBtnWin)
			elseif tm.planBtnWin and AL.TrainRawWin then
				PressRawButtonByWin(AL.TrainRawWin, tm.planBtnWin)
			end
		end,
	})

	UI.CreateButton(win, win .. "BtnStdSwitch", {
		text      = "標準ガンプへ切替",
		x         = 862,
		y         = 6,
		width     = 170,
		height    = 22,
		fontScale = 0.75,
		style     = "warning",
		tooltip   = "現在の状態を保ったまま、サーバー純正の標準強化ガンプ（Gump 999137）へ即座に切り替えます。",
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
		tooltip = "強化ダッシュボードを閉じます（右クリックでも閉じられます）",
		onClick = function()
			AL.CloseTrainWindow(true)
		end,
	})

	UI.CreateDivider(win, win .. "HdrDiv", {
		x = 12, y = 33, width = AL.TRAIN_W - 24, height = 1,
	})

	-- ================================================================
	-- Compact Persistent Top Dashboard (y = 38..94, h = 56)
	-- ================================================================
	UI.CreateCard(win, win .. "SumStatsCard", {
		x = 12, y = 38, width = 588, height = 56,
	})
	UI.CreateLabel(win, win .. "SumPetName", {
		text      = "対象ペット: ---",
		x         = 22,
		y         = 44,
		width     = 234,
		height    = 20,
		fontScale = 0.80,
		wordWrap  = false,
		color     = { r = 244, g = 247, b = 250 },
	})
	UI.CreateLabel(win, win .. "SumSlots", {
		text      = "スロット: -- / 5",
		x         = 260,
		y         = 45,
		width     = 124,
		height    = 18,
		fontScale = 0.75,
		wordWrap  = false,
		color     = { r = 125, g = 211, b = 252 },
	})
	UI.CreateLabel(win, win .. "SumPts", {
		text      = "残り: --- pt",
		x         = 388,
		y         = 44,
		width     = 202,
		height    = 20,
		align     = "right",
		fontScale = 0.82,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})
	UI.CreateButton(win, win .. "BtnAppliedHistory", {
		text      = "今回強化: 0回 [履歴]",
		x         = 20,
		y         = 66,
		width     = 172,
		height    = 22,
		fontScale = 0.72,
		style     = "default",
		tooltip   = "クリックで強化履歴の全件一覧ウィンドウを開閉します。",
		onClick   = function()
			AL.ToggleTrainHistoryWindow()
		end,
	})
	UI.CreateLabel(win, win .. "SumHistoryLine", {
		text      = "強化を確定すると自動でカウント・記録されます",
		x         = 200,
		y         = 69,
		width     = 390,
		height    = 18,
		fontScale = 0.70,
		wordWrap  = false,
		color     = { r = 148, g = 163, b = 184 },
	})

	-- Top Right Compact Control Skill Safety Checker (y = 38..94, h = 56)
	UI.CreateCard(win, win .. "SafetyCard", {
		x      = 606,
		y      = 38,
		width  = 462,
		height = 56,
		bg     = { r = 14, g = 26, b = 34, a = 0.94 },
		border = { r = 52, g = 198, b = 142, a = 0.92 },
	})
	UI.CreateLabel(win, win .. "SafetyTitle", {
		text      = "■ 制御スキル安全判定",
		x         = 616,
		y         = 44,
		width     = 230,
		height    = 18,
		fontScale = 0.74,
		wordWrap  = false,
		color     = { r = 134, g = 239, b = 172 },
	})
	UI.CreateLabel(win, win .. "SafetySkills", {
		text      = "Taming --.- / Lore --.-",
		x         = 848,
		y         = 44,
		width     = 210,
		height    = 18,
		align     = "right",
		fontScale = 0.73,
		wordWrap  = false,
		color     = { r = 226, g = 232, b = 240 },
	})
	UI.CreateLabel(win, win .. "SafetyVerdict", {
		text      = "制御判定: ---",
		x         = 616,
		y         = 68,
		width     = 442,
		height    = 18,
		fontScale = 0.73,
		wordWrap  = false,
		color     = { r = 134, g = 239, b = 172 },
	})

	-- ================================================================
	-- UNIFIED 3-PANE STUDIO BODY (y = 100..506, h = 406)
	--   Left   (x=12,  w=186): Categories
	--   Middle (x=204, w=296): Vertical 1-Column Option List (12 slots)
	--   Right  (x=506, w=562): Live Detail Preview, Cap, Cost & Adjust
	-- ================================================================
	UI.CreateCard(win, win .. "CatPane", {
		x = 12, y = 100, width = 186, height = 406,
	})
	UI.CreateLabel(win, win .. "CatHdr", {
		text      = "■ カテゴリ (8種)",
		x         = 22,
		y         = 107,
		width     = 166,
		height    = 20,
		fontScale = 0.75,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})

	for cIdx = 1, AL.TRAIN_CAT_SLOTS do
		local cy = 132 + (cIdx - 1) * 44
		local idxCopy = cIdx
		UI.CreateButton(win, win .. "CatBtn" .. cIdx, {
			text       = "",
			x          = 18,
			y          = cy,
			width      = 174,
			height     = 38,
			fontScale  = 0.74,
			align      = "leftcenter",
			labelX     = 10,
			labelY     = 0,
			flatNav    = true,
			rightArrow = true,
			noStripe   = true,
			style      = "default",
			tooltip    = "この強化カテゴリの項目一覧を表示します。",
			onClick    = function()
				local tm = AL.TrainModel
				local cat = tm.categories[idxCopy]
				if not cat then return end
				tm.activeCatIdx = idxCopy
				tm.selectedOptTitle = nil
				for j = 1, AL.TRAIN_CAT_SLOTS do
					local cItem = tm.categories[j]
					if cItem and DoesWindowNameExist(win .. "CatBtn" .. j) then
						UI.SetButtonStyle(win .. "CatBtn" .. j, (j == idxCopy) and "primary" or "default", cItem.label)
					end
				end
				if tm.viewMode == "detail" and tm.detail and tm.detail.backBtnWin and AL.TrainRawWin then
					local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
					AL._PendingTrainNav = { kind = "category", catLabel = cat.label, catIdx = idxCopy, expire = now + 3.0 }
					AL.MarkTrainTransition(3.0)
					PressRawButtonByWin(AL.TrainRawWin, tm.detail.backBtnWin)
				elseif cat.btnWin and AL.TrainRawWin then
					AL._PendingTrainNav = nil
					AL.MarkTrainTransition(1.5)
					PressRawButtonByWin(AL.TrainRawWin, cat.btnWin)
				else
					AL.RefreshTrainUI()
				end
			end,
		})
	end

	-- Middle Pane: Vertical 1-Column Option List (x=204, y=100, w=296, h=406)
	UI.CreateCard(win, win .. "OptPane", {
		x = 204, y = 100, width = 296, height = 406,
	})
	UI.CreateLabel(win, win .. "OptHdr", {
		text      = "■ 強化項目一覧",
		x         = 214,
		y         = 107,
		width     = 186,
		height    = 20,
		fontScale = 0.75,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})
	UI.CreateButton(win, win .. "BtnOptPrev", {
		text      = "◀",
		x         = 404,
		y         = 105,
		width     = 42,
		height    = 20,
		fontScale = 0.70,
		style     = "default",
		tooltip   = "前の項目ページを表示します。",
		onClick   = function()
			local tm = AL.TrainModel
			if tm.optPage > 1 then
				tm.optPage = tm.optPage - 1
				AL.RefreshTrainUI()
			end
		end,
	})
	UI.CreateButton(win, win .. "BtnOptNext", {
		text      = "▶",
		x         = 450,
		y         = 105,
		width     = 42,
		height    = 20,
		fontScale = 0.70,
		style     = "default",
		tooltip   = "次の項目ページを表示します。",
		onClick   = function()
			local tm = AL.TrainModel
			local maxP = math.max(1, math.ceil(#tm.options / AL.TRAIN_ITEM_SLOTS))
			if tm.optPage < maxP then
				tm.optPage = tm.optPage + 1
				AL.RefreshTrainUI()
			end
		end,
	})
	UI.CreateLabel(win, win .. "OptSubNote", {
		text      = "クリックで右ペインに表示",
		x         = 214,
		y         = 127,
		width     = 276,
		height    = 16,
		fontScale = 0.65,
		wordWrap  = false,
		color     = { r = 148, g = 163, b = 184 },
	})

	-- Fixed 12-Row Vertical 1-Column Option Pool (aligned top-to-bottom with Left Categories)
	for rIdx = 1, AL.TRAIN_ITEM_SLOTS do
		local ox = 212
		local oy = 146 + (rIdx - 1) * 29
		local rpfx = win .. "OptRow" .. rIdx
		local rowCopy = rIdx

		UI.CreateButton(win, rpfx .. "Btn", {
			text           = "",
			x              = ox,
			y              = oy,
			width          = 280,
			height         = 26,
			fontScale      = 0.72,
			align          = "leftcenter",
			labelX         = 8,
			labelY         = 0,
			rightArrow     = false,
			autoShrinkFont = true,
			minFontScale   = 0.62,
			style          = "default",
			tooltip        = "クリックしてこの項目の詳細調整・サーバー実測上限を確認します。",
			onClick        = function()
				local tm = AL.TrainModel
				local item = AL.GetVisibleTrainOption(rowCopy)
				if not item or not AL.TrainRawWin then return end
				if tm.viewMode == "detail" and tm.detail and tm.detail.propName == item.title then
					return
				end
				tm.selectedOptTitle = item.title
				-- Optimistic highlight in middle pane
				for kIdx = 1, AL.TRAIN_ITEM_SLOTS do
					local oItem = AL.GetVisibleTrainOption(kIdx)
					if oItem and DoesWindowNameExist(win .. "OptRow" .. kIdx .. "Btn") then
						local fitT = UI.FitTextToWidth and UI.FitTextToWidth(oItem.title, nil, 0.72, 162) or oItem.title
						UI.SetButtonStyle(win .. "OptRow" .. kIdx .. "Btn", (oItem.title == item.title) and "primary" or "default", fitT)
					end
				end
				if tm.viewMode == "detail" and tm.detail and tm.detail.backBtnWin then
					local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
					AL._PendingTrainNav = { kind = "option", optTitle = item.title, expire = now + 3.0 }
					AL.MarkTrainTransition(3.0)
					PressRawButtonByWin(AL.TrainRawWin, tm.detail.backBtnWin)
				elseif item.btnWin then
					AL._PendingTrainNav = nil
					AL.MarkTrainTransition(1.5)
					PressRawButtonByWin(AL.TrainRawWin, item.btnWin)
				end
			end,
		})
		UI.CreateLabel(win, rpfx .. "Val", {
			text      = "",
			x         = ox + 174,
			y         = oy,
			width     = 98,
			height    = 25,
			align     = "right",
			fontScale = 0.72,
			wordWrap  = false,
			color     = { r = 125, g = 211, b = 252 },
		})
		if LabelSetTextAlign and DoesWindowNameExist(rpfx .. "Val") then
			LabelSetTextAlign(rpfx .. "Val", "rightcenter")
		end
	end

	-- ================================================================
	-- Right Pane: Integrated Detail, Preview, Cap, Cost & Adjust (x=506, y=100, w=562, h=406)
	-- ================================================================
	UI.CreateCard(win, win .. "DetInfoCard", {
		x = 506, y = 100, width = 562, height = 406,
	})
	UI.CreateLabel(win, win .. "DetEmptyHint", {
		text      = "◀ 中央の一覧から強化したい項目をクリックしてください\nここにサーバー実測の上限・必要ポイント・調整ボタンが表示されます",
		x         = 526,
		y         = 260,
		width     = 522,
		height    = 64,
		align     = "center",
		fontScale = 0.78,
		wordWrap  = true,
		color     = { r = 148, g = 163, b = 184 },
	})

	UI.CreateLabel(win, win .. "DetPropName", {
		text      = "---",
		x         = 518,
		y         = 108,
		width     = 392,
		height    = 24,
		fontScale = 0.90,
		wordWrap  = false,
		color     = { r = 244, g = 247, b = 250 },
	})
	UI.CreateLabel(win, win .. "DetWeightBadge", {
		text      = "ウェイト: --",
		x         = 914,
		y         = 111,
		width     = 142,
		height    = 20,
		align     = "right",
		fontScale = 0.76,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})
	UI.CreateDivider(win, win .. "DetInfoDiv", {
		x = 516, y = 134, width = 542, height = 1,
	})
	UI.CreateLabel(win, win .. "DetDescLbl", {
		text      = "",
		x         = 518,
		y         = 139,
		width     = 538,
		height    = 34,
		fontScale = 0.70,
		wordWrap  = true,
		color     = { r = 203, g = 213, b = 225 },
	})

	-- Before -> After Preview Card (y=176..232, h=56)
	UI.CreateCard(win, win .. "DetValCard", {
		x      = 516,
		y      = 176,
		width  = 542,
		height = 56,
		bg     = { r = 14, g = 22, b = 34, a = 0.94 },
		border = { r = 56, g = 189, b = 248, a = 0.88 },
	})
	UI.CreateLabel(win, win .. "DetValLabel", {
		text      = "変更前 ➔ 変更後",
		x         = 526,
		y         = 181,
		width     = 522,
		height    = 17,
		fontScale = 0.71,
		wordWrap  = false,
		color     = { r = 148, g = 196, b = 248 },
	})
	UI.CreateLabel(win, win .. "DetValMain", {
		text      = "---",
		x         = 526,
		y         = 200,
		width     = 522,
		height    = 26,
		fontScale = 0.94,
		wordWrap  = false,
		color     = { r = 134, g = 239, b = 172 },
	})

	-- Server-Measured Intensity Cap Card (y=237..299, h=62)
	UI.CreateCard(win, win .. "DetCapCard", {
		x      = 516,
		y      = 237,
		width  = 542,
		height = 62,
		bg     = { r = 14, g = 20, b = 30, a = 0.92 },
		border = { r = 52, g = 72, b = 100, a = 0.88 },
	})
	UI.CreateLabel(win, win .. "DetCapLabel", {
		text      = "合計強度（サーバー実測上限）",
		x         = 526,
		y         = 242,
		width     = 346,
		height    = 17,
		fontScale = 0.72,
		wordWrap  = false,
		color     = { r = 226, g = 232, b = 240 },
	})
	UI.CreateLabel(win, win .. "DetCapVal", {
		text      = "-- / --",
		x         = 876,
		y         = 242,
		width     = 172,
		height    = 17,
		align     = "right",
		fontScale = 0.76,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})
	UI.CreateGauge(win, win .. "DetCapBar", {
		x         = 526,
		y         = 262,
		width     = 522,
		height    = 15,
		bg        = { r = 10, g = 14, b = 22, a = 0.95 },
		border    = { r = 56, g = 74, b = 98, a = 0.90 },
		fillColor = { r = 56, g = 189, b = 248, a = 0.95 },
		fontScale = 0.67,
	})
	UI.CreateLabel(win, win .. "DetCapNote", {
		text      = "※サーバーから取得した正確な強度上限を表示しています",
		x         = 526,
		y         = 280,
		width     = 522,
		height    = 15,
		fontScale = 0.65,
		wordWrap  = false,
		color     = { r = 148, g = 163, b = 184 },
	})

	-- Side-by-Side Requirements & Points Cards (y=304..396, h=92)
	UI.CreateCard(win, win .. "DetReqCard", {
		x      = 516,
		y      = 304,
		width  = 304,
		height = 92,
		bg     = { r = 14, g = 20, b = 30, a = 0.92 },
		border = { r = 48, g = 64, b = 88, a = 0.88 },
	})
	UI.CreateLabel(win, win .. "DetReqHdr", {
		text      = "■ 必要品・前提条件",
		x         = 524,
		y         = 309,
		width     = 288,
		height    = 16,
		fontScale = 0.70,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})
	for qIdx = 1, 5 do
		UI.CreateLabel(win, win .. "DetReqLine" .. qIdx, {
			text      = "",
			x         = 526,
			y         = 326 + (qIdx - 1) * 14,
			width     = 286,
			height    = 14,
			fontScale = 0.65,
			wordWrap  = false,
			color     = { r = 226, g = 232, b = 240 },
		})
	end

	UI.CreateCard(win, win .. "DetPtCard", {
		x      = 826,
		y      = 304,
		width  = 232,
		height = 92,
		bg     = { r = 22, g = 24, b = 18, a = 0.92 },
		border = { r = 180, g = 142, b = 48, a = 0.90 },
	})
	UI.CreateLabel(win, win .. "DetPtSpent", {
		text      = "今回消費ポイント: 0 pt",
		x         = 834,
		y         = 311,
		width     = 216,
		height    = 18,
		fontScale = 0.72,
		wordWrap  = false,
		color     = { r = 251, g = 191, b = 36 },
	})
	UI.CreateLabel(win, win .. "DetPtRem", {
		text      = "強化後の残りポイント: --- pt",
		x         = 834,
		y         = 332,
		width     = 216,
		height    = 19,
		fontScale = 0.74,
		wordWrap  = false,
		color     = { r = 250, g = 204, b = 21 },
	})
	UI.CreateLabel(win, win .. "DetPtNote", {
		text      = "下のボタンで強化量を調整し、右下の確定ボタンへ進んでください",
		x         = 834,
		y         = 354,
		width     = 216,
		height    = 36,
		fontScale = 0.64,
		wordWrap  = true,
		color     = { r = 162, g = 176, b = 196 },
	})

	-- Stepper Row inside Right Pane (y=401..458)
	UI.CreateLabel(win, win .. "DetStepHdr", {
		text      = "■ 強化量の調整",
		x         = 518,
		y         = 401,
		width     = 148,
		height    = 16,
		fontScale = 0.72,
		wordWrap  = false,
		color     = theme.TextAccent or { r = 56, g = 189, b = 248 },
	})
	UI.CreateLabel(win, win .. "DetTrainWarn", {
		text      = "",
		x         = 668,
		y         = 401,
		width     = 390,
		height    = 16,
		align     = "right",
		fontScale = 0.71,
		wordWrap  = false,
		color     = { r = 248, g = 113, b = 113 },
	})

	local STEP_SPECS = {
		{ idx = 1, label = "<<<", x = 516, style = "default", tip = "強化量を大きく減らします（サーバーの <<< ボタン）" },
		{ idx = 2, label = "<<",  x = 590, style = "default", tip = "強化量を中くらい減らします（サーバーの << ボタン）" },
		{ idx = 3, label = "<",   x = 664, style = "default", tip = "強化量を1段階減らします（サーバーの < ボタン）" },
		{ idx = 4, label = ">",   x = 842, style = "primary", tip = "強化量を1段階増やします（サーバーの > ボタン）" },
		{ idx = 5, label = ">>",  x = 916, style = "primary", tip = "強化量を中くらい増やします（サーバーの >> ボタン）" },
		{ idx = 6, label = ">>>", x = 990, style = "primary", tip = "強化量を大きく増やします（サーバーの >>> ボタン）" },
	}
	for _, sp in ipairs(STEP_SPECS) do
		local sIdx = sp.idx
		UI.CreateButton(win, win .. "DetStep" .. sIdx, {
			text      = sp.label,
			x         = sp.x,
			y         = 421,
			width     = 68,
			height    = 36,
			fontScale = 0.88,
			style     = sp.style,
			tooltip   = sp.tip,
			onClick   = function()
				local bWin = AL.TrainModel.detail and AL.TrainModel.detail.stepBtns and AL.TrainModel.detail.stepBtns[sIdx]
				if bWin and AL.TrainRawWin then
					AL.MarkTrainTransition(1.5)
					PressRawButtonByWin(AL.TrainRawWin, bWin)
				end
			end,
		})
	end

	UI.CreateCard(win, win .. "DetCoeffCard", {
		x      = 738,
		y      = 419,
		width  = 98,
		height = 40,
		bg     = { r = 14, g = 20, b = 30, a = 0.94 },
		border = { r = 64, g = 84, b = 112, a = 0.90 },
		tooltip = "この強化項目に設定されているサーバー補正率（強度計算値）です。",
	})
	UI.CreateLabel(win, win .. "DetCoeffTitle", {
		text      = "補正率",
		x         = 742,
		y         = 421,
		width     = 90,
		height    = 14,
		align     = "center",
		fontScale = 0.66,
		wordWrap  = false,
		color     = { r = 148, g = 163, b = 184 },
	})
	UI.CreateLabel(win, win .. "DetCoeffVal", {
		text      = "---",
		x         = 742,
		y         = 435,
		width     = 90,
		height    = 20,
		align     = "center",
		fontScale = 0.84,
		wordWrap  = false,
		color     = { r = 244, g = 247, b = 250 },
	})

	-- Right Pane Bottom Action Row (y=465..499)
	UI.CreateButton(win, win .. "BtnDetBack", {
		text      = "◀ 選択解除",
		x         = 516,
		y         = 467,
		width     = 118,
		height    = 30,
		fontScale = 0.72,
		style     = "default",
		tooltip   = "右ペインの選択を解除して項目一覧状態に戻します。",
		onClick   = function()
			local tm = AL.TrainModel
			if tm.viewMode == "detail" and tm.detail and tm.detail.backBtnWin and AL.TrainRawWin then
				AL._PendingTrainNav = nil
				tm.selectedOptTitle = nil
				AL.MarkTrainTransition(1.5)
				PressRawButtonByWin(AL.TrainRawWin, tm.detail.backBtnWin)
			end
		end,
	})
	UI.CreateButton(win, win .. "BtnFooterRight", {
		text      = "★ ペットを訓練する（最終確認へ）",
		x         = 642,
		y         = 465,
		width     = 416,
		height    = 34,
		fontScale = 0.82,
		style     = "success",
		tooltip   = "調整した内容でサーバー純正の最終確認ダイアログ（Gump 999138）を開きます。\n最終確認で『はい』を押すまでは消費・確定されません。",
		onClick   = function()
			local tm = AL.TrainModel
			if tm.viewMode == "detail" and tm.detail and tm.detail.trainBtnWin and AL.TrainRawWin then
				local d = tm.detail
				if d.trainBlockReason ~= nil then
					return
				end
				local spent = d.spentPoints
				if spent == nil and d.entryPoints and d.pointsRem then
					spent = math.max(0, d.entryPoints - d.pointsRem)
				end
				local aftVal = d.resultValStr
				if d.isBinaryAbility then
					aftVal = d.isMageryMastery and "習得(魔法+EI)" or "習得"
				end
				local reqCopy = {}
				if type(d.reqEntries) == "table" then
					for _, re in ipairs(d.reqEntries) do
						if type(re) == "table" and re.label and re.label ~= "" then
							table.insert(reqCopy, { label = re.label, costNum = re.costNum })
						end
					end
				end
				AL.TrainSession.pending = {
					prop            = d.propName,
					beforeVal       = d.baseValStr,
					afterVal        = aftVal,
					rawResultVal    = d.resultValStr,
					isBinaryAbility = (d.isBinaryAbility == true),
					isPowerScroll   = (d.isPowerScroll == true),
					isMageryMastery = (d.isMageryMastery == true),
					reqEntries      = reqCopy,
					catLabel        = (tm.categories and tm.categories[tm.activeCatIdx] and tm.categories[tm.activeCatIdx].label) or "",
					costPt          = spent,
					afterPoints     = d.pointsRem,
					ts              = (Interface and tonumber(Interface.TimeSinceLogin)) or 0,
				}
				PressRawButtonByWin(AL.TrainRawWin, d.trainBtnWin)
			end
		end,
	})

	-- ================================================================
	-- Bottom Footer Bar (y = 512..548, h = 36)
	-- ================================================================
	UI.CreateCard(win, win .. "FooterCard", {
		x = 12, y = 512, width = AL.TRAIN_W - 24, height = 36,
	})
	UI.CreateButton(win, win .. "BtnFooterLeft", {
		text      = "取り消し（閉じる）",
		x         = 20,
		y         = 518,
		width     = 164,
		height    = 24,
		fontScale = 0.74,
		style     = "default",
		tooltip   = "強化ダッシュボードを閉じます。",
		onClick   = function()
			AL.CloseTrainWindow(true)
		end,
	})
	UI.CreateLabel(win, win .. "FooterHint", {
		text      = "左のカテゴリ・中央の項目を選ぶと右ペインで即座に調整できます（確定時は必ず999138最終確認が表示されます）",
		x         = 194,
		y         = 521,
		width     = 866,
		height    = 18,
		fontScale = 0.69,
		wordWrap  = false,
		color     = { r = 162, g = 176, b = 196 },
	})
end

function AL.GetVisibleTrainOption(rowSlot)
	local tm = AL.TrainModel
	local idx = ((tm.optPage or 1) - 1) * AL.TRAIN_ITEM_SLOTS + rowSlot
	return tm.options[idx]
end

local function SetWidgetsShowing(win, names, show)
	for _, sfx in ipairs(names) do
		local w = win .. sfx
		if DoesWindowNameExist(w) then
			WindowSetShowing(w, show)
		end
	end
end

local TRAIN_DETAIL_WIDGETS = {
	"DetPropName", "DetWeightBadge", "DetInfoDiv", "DetDescLbl",
	"DetReqCard", "DetReqHdr", "DetReqLine1", "DetReqLine2", "DetReqLine3", "DetReqLine4", "DetReqLine5",
	"DetValCard", "DetValLabel", "DetValMain",
	"DetCapCard", "DetCapLabel", "DetCapVal", "DetCapBar", "DetCapNote",
	"DetPtCard", "DetPtSpent", "DetPtRem", "DetPtNote",
	"DetStepHdr", "DetTrainWarn", "DetStep1", "DetStep2", "DetStep3", "DetStep4", "DetStep5", "DetStep6",
	"DetCoeffCard", "DetCoeffTitle", "DetCoeffVal",
	"BtnDetBack", "BtnFooterRight",
}

function AL.RefreshTrainUI()
	local win = AL.TrainWindowName
	if not DoesWindowNameExist(win) then
		return
	end
	local UI = Artemis.UI
	local tm = AL.TrainModel
	local lore = AL.CurrentLore
	local sess = AL.TrainSession
	if not UI then return end

	local isDetail = (tm.viewMode == "detail")

	-- Header Scale & Mode Chip & Info/Plan availability
	local curSc = AL.GetWindowScale()
	for idx, scVal in ipairs(AL.SCALE_CHOICES) do
		UI.SetButtonStyle(win .. "BtnScale" .. idx, (math.abs(curSc - scVal) < 0.01) and "primary" or "default", string.format("%d%%", math.floor(scVal * 100 + 0.5)))
	end
	if isDetail then
		UI.ApplyStyle(win .. "ModeChipBG", { r = 48, g = 34, b = 14, a = 0.94 })
		UI.ApplyStyle(win .. "ModeChipBorder", { r = 245, g = 158, b = 11, a = 0.94 })
		UI.SetText(win .. "ModeChipLbl", "訓練内容確認・調整", { r = 252, g = 211, b = 77 })
	else
		UI.ApplyStyle(win .. "ModeChipBG", { r = 18, g = 46, b = 68, a = 0.94 })
		UI.ApplyStyle(win .. "ModeChipBorder", { r = 56, g = 189, b = 248, a = 0.92 })
		UI.SetText(win .. "ModeChipLbl", "項目選択", { r = 125, g = 211, b = 252 })
	end
	WindowSetShowing(win .. "BtnInfo", (tm.infoBtnWin ~= nil) or (isDetail and tm.detail and tm.detail.backBtnWin ~= nil))
	WindowSetShowing(win .. "BtnPlan", (tm.planBtnWin ~= nil) or (isDetail and tm.detail and tm.detail.backBtnWin ~= nil))

	-- Compact Persistent Top Dashboard (Left: Pet, Slots, Remaining Points, History Button & Latest Summary)
	UI.SetText(win .. "SumPetName", "対象ペット: " .. tostring(tm.petName or "---"), { r = 244, g = 247, b = 250 })
	local slCurStr = (tm.slotsCur ~= nil) and tostring(tm.slotsCur) or "?"
	local slMaxStr = tostring(tm.slotsTarget or 5)
	UI.SetText(win .. "SumSlots", string.format("スロット: %s / %s", slCurStr, slMaxStr), { r = 125, g = 211, b = 252 })
	local ptVal = (isDetail and tm.detail and tm.detail.pointsRem) or tm.pointsRemaining or sess.lastPoints
	local ptStr = (ptVal ~= nil) and string.format("残り: %d pt", ptVal) or "残り: 詳細で確認"
	local ptCol = (ptVal ~= nil and ptVal < 0) and { r = 248, g = 113, b = 113 } or { r = 250, g = 204, b = 21 }
	UI.SetText(win .. "SumPts", ptStr, ptCol)

	-- Applied Enhancement Counter Button & Full History Popup / Summary Line
	local appCnt = tonumber(sess.appliedCount) or 0
	local histBtn = win .. "BtnAppliedHistory"
	if appCnt > 0 and #sess.history > 0 then
		UI.SetButtonStyle(histBtn, "success", string.format("今回強化: %d回 [全履歴]", appCnt))
		local histBrief = {}
		local histTipLines = { string.format("【今回の強化履歴（計 %d 回）】", appCnt) }
		for i = 1, #sess.history do
			local h = sess.history[i]
			local valChange = (h.beforeVal and h.beforeVal ~= "" and h.afterVal and h.afterVal ~= "" and h.beforeVal ~= h.afterVal)
				and string.format("(%s->%s)", h.beforeVal, h.afterVal) or ""
			local costTag = (h.costPt and h.costPt > 0) and string.format(" [-%dpt]", h.costPt) or ""
			table.insert(histTipLines, string.format("#%d %s %s%s", h.seq, tostring(h.prop), valChange, costTag))
		end
		table.insert(histTipLines, "クリックで全件履歴ウィンドウを開きます。")
		local startBrief = math.max(1, #sess.history - 1)
		for i = startBrief, #sess.history do
			local h = sess.history[i]
			local valChange = (h.beforeVal and h.beforeVal ~= "" and h.afterVal and h.afterVal ~= "" and h.beforeVal ~= h.afterVal)
				and string.format("(%s->%s)", h.beforeVal, h.afterVal) or ""
			table.insert(histBrief, string.format("#%d %s%s", h.seq, tostring(h.prop), valChange))
		end
		local briefRaw = table.concat(histBrief, "  ")
		local briefFit = UI.FitTextToWidth and UI.FitTextToWidth(briefRaw, nil, 0.70, 386) or briefRaw
		UI.SetText(win .. "SumHistoryLine", briefFit, { r = 134, g = 239, b = 172 })
		if UI.Buttons and UI.Buttons[histBtn] then
			UI.Buttons[histBtn].tooltip = table.concat(histTipLines, "\n")
		end
	else
		UI.SetButtonStyle(histBtn, "default", "今回強化: 0回 [履歴]")
		UI.SetText(win .. "SumHistoryLine", "強化を確定すると自動でカウント・記録されます", { r = 148, g = 163, b = 184 })
		if UI.Buttons and UI.Buttons[histBtn] then
			UI.Buttons[histBtn].tooltip = "今回の強化セッションでサーバー確定した強化回数です（最終確認でキャンセルした場合は増えません）。\nクリックで強化履歴の全件一覧ウィンドウを開閉します。"
		end
	end

	-- Top Right Live Player Taming/Lore Safety Checker
	local nextSlotEst = tm.slotsCur and math.min(tm.slotsTarget or 5, tm.slotsCur + 1) or tm.slotsCur
	local isRisk, tamingV, loreV, estReq = AL.EvaluateSlotControlSafety(tm.slotsCur, nextSlotEst)
	UI.SetText(
		win .. "SafetySkills",
		string.format("Taming %.1f / Lore %.1f", tamingV, loreV),
		{ r = 226, g = 232, b = 240 }
	)
	if isRisk then
		UI.ApplyStyle(win .. "SafetyCardBG", { r = 46, g = 16, b = 20, a = 0.95 })
		UI.ApplyStyle(win .. "SafetyCardBorder", { r = 248, g = 82, b = 82, a = 1.0 })
		UI.SetText(win .. "SafetyTitle", "■ 制御スキル注意（次スロット）", { r = 252, g = 165, b = 165 })
		UI.SetText(
			win .. "SafetyVerdict",
			string.format("目安 Taming %.1f 以上推奨 — 制御率低下に注意", estReq),
			{ r = 248, g = 113, b = 113 }
		)
	else
		UI.ApplyStyle(win .. "SafetyCardBG", { r = 14, g = 28, b = 34, a = 0.94 })
		UI.ApplyStyle(win .. "SafetyCardBorder", { r = 52, g = 198, b = 142, a = 0.94 })
		UI.SetText(win .. "SafetyTitle", "■ 制御スキル安全判定", { r = 134, g = 239, b = 172 })
		UI.SetText(win .. "SafetyVerdict", "制御スキル充足：安定して制御可能です", { r = 134, g = 239, b = 172 })
	end

	-- UNIFIED 3-PANE POPULATION: Left (Categories) & Middle (Vertical Options) ALWAYS stay visible!
	UI.SetText(win .. "CatHdr", string.format("■ カテゴリ (%d種)", #tm.categories), { r = 56, g = 189, b = 248 })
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

	local activeCatObj = tm.categories[tm.activeCatIdx]
	local catTitle = activeCatObj and activeCatObj.label or "強化項目一覧"
	UI.SetText(win .. "OptHdr", string.format("■ %s (%d)", catTitle, #tm.options), { r = 56, g = 189, b = 248 })

	local maxP = math.max(1, math.ceil(#tm.options / AL.TRAIN_ITEM_SLOTS))
	WindowSetShowing(win .. "BtnOptPrev", maxP > 1)
	WindowSetShowing(win .. "BtnOptNext", maxP > 1)

	local selOptTitle = isDetail and (tm.selectedOptTitle or (tm.detail and tm.detail.propName)) or nil
	for rIdx = 1, AL.TRAIN_ITEM_SLOTS do
		local rpfx = win .. "OptRow" .. rIdx
		local opt = AL.GetVisibleTrainOption(rIdx)
		if opt then
			WindowSetShowing(rpfx .. "Btn", true)
			WindowSetShowing(rpfx .. "Val", true)
			local fitTitle = UI.FitTextToWidth and UI.FitTextToWidth(opt.title, nil, 0.72, 162) or opt.title
			local isSelOpt = (selOptTitle ~= nil and opt.title == selOptTitle)
			UI.SetButtonStyle(rpfx .. "Btn", isSelOpt and "primary" or "default", fitTitle)
			-- Recompute live current value from latest AL.CurrentLore so post-commit Gump 475 refresh updates cards immediately
			local liveVal = AL.LookupOptionCurrentValue(opt.title, lore, activeCatObj and activeCatObj.label or nil)
			if liveVal ~= "" then
				opt.curVal = liveVal
			end
			local valTxt = (opt.curVal and opt.curVal ~= "") and opt.curVal or ""
			local valCol = { r = 125, g = 211, b = 252 }
			if valTxt == "習得済" then
				valCol = { r = 134, g = 239, b = 172 }
			elseif valTxt == "EI/魔法を習得" then
				valCol = { r = 250, g = 204, b = 21 }
			elseif isSelOpt then
				valCol = { r = 244, g = 247, b = 250 }
			end
			UI.SetText(rpfx .. "Val", valTxt, valCol)
			if UI.Buttons and UI.Buttons[rpfx .. "Btn"] then
				local tip
				if IsMageryMasteryTitle(opt.title) then
					tip = string.format("%s\nマスタリー習得（魔法［Magery］・EI［Evaluating INT］が使用可能になります）。\nクリックして詳細画面で必要ポイントを確認します。", opt.title)
				elseif valTxt == "能力習得" then
					tip = string.format("%s （能力習得）\nクリックして詳細画面で習得内容・必要ポイントを確認します。", opt.title)
				elseif valTxt ~= "" then
					tip = string.format("%s （現在: %s）\nクリックして詳細画面でサーバー実測の上限・必要ポイントを確認します。", opt.title, valTxt)
				else
					tip = string.format("%s\nクリックして詳細画面でサーバー実測の上限・必要ポイントを確認します。", opt.title)
				end
				UI.Buttons[rpfx .. "Btn"].tooltip = tip
			end
		else
			WindowSetShowing(rpfx .. "Btn", false)
			WindowSetShowing(rpfx .. "Val", false)
		end
	end

	-- Right Pane: Toggle Empty Hint vs Live Detail & Adjust Controls
	if DoesWindowNameExist(win .. "DetEmptyHint") then
		WindowSetShowing(win .. "DetEmptyHint", not isDetail)
	end
	SetWidgetsShowing(win, TRAIN_DETAIL_WIDGETS, isDetail)

	UI.SetButtonStyle(win .. "BtnFooterLeft", "default", "取り消し（閉じる）")
	if not isDetail then
		UI.SetText(win .. "FooterHint", "左のカテゴリ・中央の項目を選ぶと右ペインで即座に調整できます（確定時は必ず999138最終確認が表示されます）", { r = 162, g = 176, b = 196 })
	else
		-- DETAIL / ADJUST RIGHT PANE POPULATION
		local d = tm.detail
		UI.SetText(win .. "DetPropName", (d.propName ~= "" and d.propName or "---"), { r = 244, g = 247, b = 250 })
		UI.SetText(win .. "DetWeightBadge", (d.weightStr ~= "" and ("ウェイト: " .. d.weightStr) or ""), { r = 250, g = 204, b = 21 })
		UI.SetText(win .. "DetDescLbl", (d.descText ~= "" and d.descText or "サーバー説明なし"), { r = 203, g = 213, b = 225 })

		-- Left-Bottom Card: Requirements (Power Scroll) vs Ability Breakdown (Granted Skills & Cost)
		local displayReqLines = {}
		if d.isPowerScroll then
			UI.SetText(win .. "DetReqHdr", "■ 必要品（パワースクロール）", { r = 250, g = 204, b = 21 })
			for _, reqLine in ipairs(d.requirements or {}) do
				table.insert(displayReqLines, { text = "・ " .. reqLine, col = { r = 253, g = 224, b = 71 } })
			end
		elseif d.isBinaryAbility and (d.abilityTotalCost or 0) > 0 then
			local hasReqEntries = (type(d.reqEntries) == "table" and #d.reqEntries > 0)
			UI.SetText(
				win .. "DetReqHdr",
				hasReqEntries and "■ 習得内容（使用可能スキル・消費pt内訳）" or "■ 習得内容（消費pt内訳）",
				{ r = 125, g = 211, b = 252 }
			)
			if d.isMageryMastery then
				table.insert(displayReqLines, { text = "・ マスタリー習得：魔法（Magery）・EI（評価）を使用可能", col = { r = 134, g = 239, b = 172 } })
			end
			if (d.abilityBaseCost or 0) > 0 then
				table.insert(displayReqLines, {
					text = string.format("・ %s（能力本体）: %d pt", d.propName ~= "" and d.propName or "能力", d.abilityBaseCost),
					col  = { r = 134, g = 239, b = 172 },
				})
			end
			for _, ent in ipairs(d.reqEntries or {}) do
				if ent.costNum and ent.costNum > 0 then
					local tagFmt = ((d.abilityBaseCost or 0) > 0) and "・ %s（同時習得）: %d pt" or "・ %s（使用可能）: %d pt"
					table.insert(displayReqLines, {
						text = string.format(tagFmt, ent.label, ent.costNum),
						col  = { r = 253, g = 224, b = 71 },
					})
				else
					table.insert(displayReqLines, { text = "・ " .. ent.rawText, col = { r = 226, g = 232, b = 240 } })
				end
			end
			table.insert(displayReqLines, {
				text = string.format("・ 合計消費ポイント: %d pt", d.abilityTotalCost),
				col  = { r = 125, g = 211, b = 252 },
			})
		else
			UI.SetText(win .. "DetReqHdr", "■ 必要品・前提条件", { r = 250, g = 204, b = 21 })
			for _, reqLine in ipairs(d.requirements or {}) do
				table.insert(displayReqLines, { text = "・ " .. reqLine, col = { r = 253, g = 224, b = 71 } })
			end
		end

		for qIdx = 1, 5 do
			local item = displayReqLines[qIdx]
			if item then
				UI.SetText(win .. "DetReqLine" .. qIdx, item.text, item.col)
			elseif qIdx == 1 and #displayReqLines == 0 then
				UI.SetText(win .. "DetReqLine1", "必要品なし（訓練ポイントのみで強化可能）", { r = 148, g = 163, b = 184 })
			else
				UI.SetText(win .. "DetReqLine" .. qIdx, "")
			end
		end

		local lblCaption = (d.resultLabel ~= "" and d.resultLabel or "強化後の値")
		local isBinarySel = d.isBinaryAbility and (((tonumber(d.resultValStr) or 0) >= 1) or ((tonumber(d.intensityCur) or 0) >= 1))
		-- Determine whether this detail state is actually trainable on UO server
		local iCur = tonumber(d.intensityCur)
		local iMax = tonumber(d.intensityMax)
		local spentPt = d.spentPoints
		if spentPt == nil then
			spentPt = (d.entryPoints and d.pointsRem) and math.max(0, d.entryPoints - d.pointsRem) or 0
		end
		local beforeStr = (d.baseValStr ~= "" and d.baseValStr) or d.resultValStr or "--"
		local afterStr  = (d.resultValStr ~= "" and d.resultValStr) or "--"
		local hasNumericDelta = (beforeStr ~= afterStr) or (spentPt > 0)
		local blockReason = nil
		if d.pointsRem ~= nil and d.pointsRem < 0 then
			blockReason = "insufficient_pts"
		elseif d.isBinaryAbility then
			if not isBinarySel then
				blockReason = "unselected_ability"
			end
		elseif not hasNumericDelta and IsNumericStatOrResistTitle(d.propName) then
			if iCur and iMax and iMax > 0 and iCur >= iMax then
				blockReason = "at_cap"
			else
				blockReason = "unchanged"
			end
		end
		d.trainBlockReason = blockReason

		if d.isBinaryAbility then
			UI.SetText(win .. "DetValLabel", lblCaption .. "（習得状態）", { r = 148, g = 196, b = 248 })
			if isBinarySel then
				local selTxt = d.isMageryMastery and "未習得 ➔ 習得（魔法・EI 使用可）" or "未習得 ➔ 習得する"
				UI.SetText(win .. "DetValMain", selTxt, { r = 134, g = 239, b = 172 })
			else
				UI.SetText(win .. "DetValMain", "未習得（未選択）", { r = 244, g = 247, b = 250 })
			end
		else
			UI.SetText(win .. "DetValLabel", lblCaption .. "（変更前 ➔ 変更後）", { r = 148, g = 196, b = 248 })
			local bNum = tonumber(beforeStr)
			local aNum = tonumber(afterStr)
			local valDisplay = afterStr
			local valCol = { r = 244, g = 247, b = 250 }
			if blockReason == "at_cap" then
				valDisplay = string.format("%s（上限到達・変更不可）", afterStr)
				valCol = { r = 251, g = 191, b = 36 }
			elseif bNum and aNum and math.abs(aNum - bNum) > 0.001 then
				local diff = aNum - bNum
				local fmtDiff = (math.floor(diff) == diff) and string.format("%+d", diff) or string.format("%+.1f", diff)
				valDisplay = string.format("%s  ➔  %s  (%s)", beforeStr, afterStr, fmtDiff)
				valCol = { r = 134, g = 239, b = 172 }
			elseif beforeStr ~= afterStr and beforeStr ~= "--" then
				valDisplay = string.format("%s  ➔  %s", beforeStr, afterStr)
				valCol = { r = 134, g = 239, b = 172 }
			end
			UI.SetText(win .. "DetValMain", valDisplay, valCol)
		end

		-- Server-Measured Total Intensity Cap Gauge (or Binary Ability Slot)
		if d.isBinaryAbility then
			UI.SetText(win .. "DetCapLabel", "習得枠（1回限り習得）", { r = 226, g = 232, b = 240 })
			UI.SetText(win .. "DetCapNote", isBinarySel and "※ON/OFF型能力です（習得選択中）" or "※ON/OFF型能力です（未選択）", { r = 148, g = 163, b = 184 })
		else
			UI.SetText(win .. "DetCapLabel", "合計強度（サーバー実測上限）", { r = 226, g = 232, b = 240 })
			UI.SetText(win .. "DetCapNote", "※サーバーから取得した正確な強度上限を表示しています", { r = 148, g = 163, b = 184 })
		end
		UI.SetText(win .. "DetCapVal", (d.intensityStr ~= "" and d.intensityStr or "-- / --"), { r = 250, g = 204, b = 21 })
		if iCur and iMax and iMax > 0 then
			local pct = math.min(100, math.floor((iCur / iMax) * 100 + 0.5))
			local gCol = (iCur >= iMax) and { r = 245, g = 158, b = 11, a = 0.96 } or { r = 56, g = 189, b = 248, a = 0.95 }
			UI.UpdateGauge(win .. "DetCapBar", math.min(iCur, iMax), iMax, string.format("%d%% (%d / %d)", pct, iCur, iMax), gCol)
		else
			UI.UpdateGauge(win .. "DetCapBar", 0, 100, d.intensityStr or "--", { r = 64, g = 82, b = 108, a = 0.85 })
		end

		UI.SetText(win .. "DetPtSpent", string.format("今回消費ポイント: -%d pt", spentPt), spentPt > 0 and { r = 251, g = 191, b = 36 } or { r = 186, g = 210, b = 236 })
		if d.pointsRem ~= nil and d.pointsRem < 0 then
			UI.SetText(win .. "DetPtRem", string.format("強化後の残りポイント: %d pt（ポイント不足）", d.pointsRem), { r = 248, g = 113, b = 113 })
		elseif d.pointsRem ~= nil then
			UI.SetText(win .. "DetPtRem", string.format("強化後の残りポイント: %d pt", d.pointsRem), { r = 250, g = 204, b = 21 })
		else
			UI.SetText(win .. "DetPtRem", "強化後の残りポイント: ---", { r = 250, g = 204, b = 21 })
		end
		UI.SetText(win .. "DetCoeffVal", (d.coeffStr ~= "" and d.coeffStr or "--"), { r = 244, g = 247, b = 250 })

		WindowSetShowing(win .. "BtnDetBack", d.backBtnWin ~= nil)
		WindowSetShowing(win .. "BtnFooterRight", d.trainBtnWin ~= nil)
		if blockReason == "at_cap" then
			UI.SetText(win .. "DetPtNote", "※すでに上限値に達しているため、これ以上強化できません", { r = 248, g = 113, b = 113 })
			UI.SetText(win .. "DetTrainWarn", "⚠ 上限到達済みのため強化できません", { r = 248, g = 113, b = 113 })
			UI.SetText(win .. "FooterHint", "⚠ 上限値に到達済みです（一覧に戻って別項目を選んでください）", { r = 248, g = 113, b = 113 })
			UI.SetButtonStyle(win .. "BtnFooterRight", "default", "上限到達（強化不可）")
		elseif blockReason == "insufficient_pts" then
			UI.SetText(win .. "DetPtNote", "※ポイント不足のため、強化量を下げるか別項目を選んでください", { r = 248, g = 113, b = 113 })
			UI.SetText(win .. "DetTrainWarn", "⚠ 訓練ポイント不足のため確定できません", { r = 248, g = 113, b = 113 })
			UI.SetText(win .. "FooterHint", "⚠ 訓練ポイントが不足しています（強化量を下げてください）", { r = 248, g = 113, b = 113 })
			UI.SetButtonStyle(win .. "BtnFooterRight", "default", "ポイント不足（強化不可）")
		elseif blockReason == "unselected_ability" then
			UI.SetText(win .. "DetPtNote", "下のボタンで強化量を調整し、右下の確定ボタンへ進んでください", { r = 162, g = 176, b = 196 })
			UI.SetText(win .. "DetTrainWarn", "※ > ボタンで習得状態（1/1）にしてから確定してください", { r = 251, g = 191, b = 36 })
			UI.SetText(win .. "FooterHint", "下の > ボタンで強化量を増やすと確定ボタンが有効になります", { r = 251, g = 191, b = 36 })
			UI.SetButtonStyle(win .. "BtnFooterRight", "default", "強化量を調整してください")
		elseif blockReason == "unchanged" then
			UI.SetText(win .. "DetPtNote", "下のボタンで強化量を調整し、右下の確定ボタンへ進んでください", { r = 162, g = 176, b = 196 })
			UI.SetText(win .. "DetTrainWarn", "※下の > ボタンで強化量を増やしてから確定してください", { r = 251, g = 191, b = 36 })
			UI.SetText(win .. "FooterHint", "下の > ボタンで強化量を増やすと確定ボタンが有効になります", { r = 251, g = 191, b = 36 })
			UI.SetButtonStyle(win .. "BtnFooterRight", "default", "強化量を調整してください")
		else
			UI.SetText(win .. "DetPtNote", "下のボタンで強化量を調整し、右下の確定ボタンへ進んでください", { r = 162, g = 176, b = 196 })
			UI.SetText(win .. "DetTrainWarn", "", { r = 248, g = 113, b = 113 })
			UI.SetText(win .. "FooterHint", "※確定時は必ずサーバー純正の最終確認画面（999138）が表示されます", { r = 162, g = 176, b = 196 })
			UI.SetButtonStyle(win .. "BtnFooterRight", "success", "★ ペットを訓練する（最終確認へ）")
		end
	end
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
	if AL.DEBUG_PROBE_ENABLED and AL.ProbeRecordGump then
		pcall(AL.ProbeRecordGump, "LORE_475", gumpID, data)
	end
	AL._LastLoreSig = BuildGumpStateSignature(data, false)

	-- CRITICAL SAFETY: Gump 475 is ALSO used for 454x240 Slot Warning & Cancel Confirmation dialogs!
	-- Never parse as Lore or let ArtemisAnimalLoreWindow cover a confirmation dialog.
	-- Auto-skip ONLY the harmless Slot Warning (tid 1157572) in Artemis mode so Training opens in 1 click;
	-- Cancel Training confirm (tid 1158019) is ALWAYS shown in front for manual confirmation.
	if AL.IsLoreConfirmationDialog(data) then
		if DoesWindowNameExist(AL.LoreWindowName) and WindowGetShowing(AL.LoreWindowName) then
			AL.CloseLoreWindow(false)
		end
		if AL.TryAutoSkipSlotWarning(gumpID, data) then
			return
		end
		if GumpsParsing and GumpsParsing.ToShow then
			GumpsParsing.ToShow[gumpID] = 1
		end
		if data and data.windowName and DoesWindowNameExist(data.windowName) then
			ShowRawGumpInFront(gumpID, data.windowName)
		end
		return
	end

	AL.LoreSessionStandard = (AL.GetLoreDisplayMode() == "standard")
	local parsedOk = AL.ParseAnimalLoreGump(data)
	if not parsedOk then
		-- Gump 475 not yet populated with labels (or unrecognized sub-dialog): NEVER hide it or re-open stale Lore!
		AL._LastLoreSig = nil
		if GumpsParsing and GumpsParsing.ToShow then
			GumpsParsing.ToShow[gumpID] = 1
		end
		return
	end
	AL._LoreDirtyAfterTrain = false
	AL._StalePreTrainLoreWin = nil

	-- If ArtemisPetTrainingWindow is open, server auto-resends refreshed 475 after every commit:
	-- silently absorb updated stats/resists/slots into the Training Dashboard AND keep Lore UI synced if visible!
	local isTrainingOpen = DoesWindowNameExist(AL.TrainWindowName) and WindowGetShowing(AL.TrainWindowName)

	-- Auto-reset enhancement session history once this pet leaves the active enhancement-ready stage
	-- (e.g., after confirming "強化を終了(残pt破棄)", spending all points to finish the stage, or starting next training)
	if not isTrainingOpen and AL.CurrentLore and AL.TrainSession
		and ((tonumber(AL.TrainSession.appliedCount) or 0) > 0 or #(AL.TrainSession.history or {}) > 0)
		and AL.IsCurrentSessionPet(AL.CurrentLore.name, AL.CurrentLore.mobileId) then
		if AL.CurrentLore.trainMode ~= "ready" and not AL.CurrentLore.optionsBtnWin then
			AL.ResetTrainSession(true)
		end
	end

	if isTrainingOpen and not AL.TrainSessionStandard and AL.GetTrainingDisplayMode() == "artemis" then
		if AL.CurrentLore and AL.TrainModel then
			if AL.CurrentLore.slotsCur ~= nil then AL.TrainModel.slotsCur = AL.CurrentLore.slotsCur end
			if AL.CurrentLore.slotsMax ~= nil then AL.TrainModel.slotsTarget = AL.CurrentLore.slotsMax end
			if AL.CurrentLore.resTotal and AL.CurrentLore.resTotal > 0 then AL.TrainModel.resProjectedSum = AL.CurrentLore.resTotal end
		end
		if data and data.windowName then
			HideRawGump(gumpID, data.windowName)
		end
		if DoesWindowNameExist(AL.LoreWindowName) and WindowGetShowing(AL.LoreWindowName) then
			AL.RefreshLoreUI()
		end
		AL.RefreshTrainUI()
		return
	end

	if AL.LoreSessionStandard then
		AL.CloseLoreWindow(false)
		if GumpsParsing and GumpsParsing.ToShow then
			GumpsParsing.ToShow[gumpID] = 1
		end
		if data and data.windowName and DoesWindowNameExist(data.windowName) and not WindowGetShowing(data.windowName) then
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
	if GumpsParsing and GumpsParsing.IsPassthroughGump and GumpsParsing.IsPassthroughGump(gumpID, data) then
		return
	end
	if AL.DEBUG_PROBE_ENABLED and AL.ProbeRecordGump then
		pcall(AL.ProbeRecordGump, "OTHER_ARRIVED", gumpID, data)
	end
	-- Safety auto-skip if Slot Warning dialog arrives under a non-475 gumpID (strictly excludes 999138 & Cancel Confirm)
	if gumpID ~= AL.GUMP_TRAIN_CONFIRM and AL.IsSlotWarningDialog and AL.IsSlotWarningDialog(data) then
		if AL.TryAutoSkipSlotWarning(gumpID, data) then
			return
		end
	end
	local kind, preTexts = AL.ClassifyDynamicPetGump(gumpID, data)
	if kind == "confirm" or kind == "info" then
		-- Safety guarantee: never intercept server Yes/No confirmation (999138) or Info (999140) gumps
		if GumpsParsing and GumpsParsing.ToShow and gumpID then
			GumpsParsing.ToShow[gumpID] = 1
		end
		if data and data.windowName and DoesWindowNameExist(data.windowName) and not WindowGetShowing(data.windowName) then
			ShowRawGumpInFront(gumpID, data.windowName)
		end
		return
	elseif kind == "plan" then
		-- Pure passthrough for Plan Gump (999141) + passively read remaining training points
		if GumpsParsing and GumpsParsing.ToShow and gumpID then
			GumpsParsing.ToShow[gumpID] = 1
		end
		if data and data.windowName and DoesWindowNameExist(data.windowName) and not WindowGetShowing(data.windowName) then
			ShowRawGumpInFront(gumpID, data.windowName)
		end
		AL.ParsePlanGumpPassive(gumpID, data)
		return
	elseif kind == "progress" then
		AL.ParseProgressSubGump(gumpID, data, preTexts)
		return
	elseif kind == "planner" then
		AL._TrainTransitionUntil = 0
		AL._TrainMissingSince = nil
		AL.TrainGumpId = gumpID
		AL.TrainRawWin = data and data.windowName or nil
		AL._LastTrainSig = BuildGumpStateSignature(data, true)
		if AL.TrainSessionStandard or AL.GetTrainingDisplayMode() == "standard" then
			-- Pure passthrough in Original mode: do not parse, hide, or reposition the authentic server gump
			if DoesWindowNameExist(AL.TrainWindowName) and WindowGetShowing(AL.TrainWindowName) then
				AL.CloseTrainWindow(false)
			end
			if GumpsParsing and GumpsParsing.ToShow and gumpID then
				GumpsParsing.ToShow[gumpID] = 1
			end
			if data and data.windowName and DoesWindowNameExist(data.windowName) and not WindowGetShowing(data.windowName) then
				WindowSetShowing(data.windowName, true)
			end
		else
			AL.ParsePetTrainingGump(gumpID, data)
			if data and data.windowName then
				HideRawGump(gumpID, data.windowName)
			end
			if AL.TrainModel.viewMode == "list" and AL.TryExecutePendingTrainNav() then
				return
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
			AL.UpdateSwatchBadgeUI(AL.LoreWindowName, AL.CurrentLore)
		else
			AL.ReleasePortrait()
		end
	elseif AL._PortraitRetryTicks and AL._PortraitRetryTicks > 0 then
		AL._PortraitRetryTicks = AL._PortraitRetryTicks - 1
		if AL._PortraitActiveId ~= 0 and DoesWindowNameExist(AL.LoreWindowName) and WindowGetShowing(AL.LoreWindowName) and AL.CurrentLore then
			AL.BindLorePortraitOrIcon(AL.LoreWindowName, AL.CurrentLore, true)
			AL.UpdateSwatchBadgeUI(AL.LoreWindowName, AL.CurrentLore)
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

	-- Detect in-place Gump 475 refresh (e.g., re-loring another creature or Slot Warning / Cancel Confirm dialog)
	if GumpData and GumpData.Gumps and GumpData.Gumps[AL.GUMP_ANIMAL_LORE] then
		local loreData = GumpData.Gumps[AL.GUMP_ANIMAL_LORE]
		local curLoreSig = BuildGumpStateSignature(loreData, false)
		if curLoreSig and curLoreSig ~= AL._LastLoreSig then
			AL.OnLoreGumpArrived(AL.GUMP_ANIMAL_LORE, loreData)
		elseif not curLoreSig then
			AL._LastLoreSig = nil
		elseif AL.IsLoreConfirmationDialog(loreData) then
			-- Auto-skip harmless Slot Warning (tid 1157572); keep Cancel Confirm (tid 1158019) always visible in front
			if DoesWindowNameExist(AL.LoreWindowName) and WindowGetShowing(AL.LoreWindowName) then
				AL.CloseLoreWindow(false)
			end
			if not AL.TryAutoSkipSlotWarning(AL.GUMP_ANIMAL_LORE, loreData) then
				if GumpsParsing and GumpsParsing.ToShow then
					GumpsParsing.ToShow[AL.GUMP_ANIMAL_LORE] = 1
				end
				if loreData.windowName and DoesWindowNameExist(loreData.windowName) and not WindowGetShowing(loreData.windowName) then
					ShowRawGumpInFront(AL.GUMP_ANIMAL_LORE, loreData.windowName)
				end
			end
		end
	else
		AL._LastLoreSig = nil
	end

	-- Detect client-side page switches or server refreshes on active Pet Training Planner gump
	if AL.TrainGumpId then
		local tData = (GumpData and GumpData.Gumps) and GumpData.Gumps[AL.TrainGumpId] or nil
		local curTrainSig = BuildGumpStateSignature(tData, true)
		if curTrainSig then
			AL._TrainMissingSince = nil
			AL._TrainTransitionUntil = 0
			if curTrainSig ~= AL._LastTrainSig then
				AL._LastTrainSig = curTrainSig
				if not AL.TrainSessionStandard and AL.GetTrainingDisplayMode() == "artemis" then
					if tData and tData.windowName then
						HideRawGump(AL.TrainGumpId, tData.windowName)
					end
					AL.ParsePetTrainingGump(AL.TrainGumpId, tData)
					if AL.TrainModel.viewMode == "list" and AL.TryExecutePendingTrainNav() then
						-- Seamlessly bridging to next selected option/category; skip transient empty-right-pane repaint
					elseif DoesWindowNameExist(AL.TrainWindowName) and WindowGetShowing(AL.TrainWindowName) then
						AL.RefreshTrainUI()
					end
				end
			end
		else
			-- Keep ArtemisPetTrainingWindow seamlessly open during server round-trip transitions
			-- (category switch / option select / step adjust / back) so the window never flickers closed!
			local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
			local inTransition = (AL._TrainTransitionUntil and now < AL._TrainTransitionUntil)
			if not inTransition then
				if not AL._TrainMissingSince then
					AL._TrainMissingSince = now
				elseif (now - AL._TrainMissingSince) >= 0.35 then
					-- Underlying server training gump truly closed (e.g. after cancel, server timeout, or final confirm)
					AL.TrainGumpId = nil
					AL.TrainRawWin = nil
					AL._LastTrainSig = nil
					AL._TrainMissingSince = nil
					AL._TrainTransitionUntil = 0
					AL.TrainSessionStandard = false
					if DoesWindowNameExist(AL.TrainWindowName) and WindowGetShowing(AL.TrainWindowName) then
						AL.CloseTrainWindow(false)
					end
				end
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

	-- Detachable live debug probe (0ms no-op when AL.DEBUG_PROBE_ENABLED == false)
	if AL.DEBUG_PROBE_ENABLED and AL.ProbeTick then
		pcall(AL.ProbeTick)
	end
end

----------------------------------------------------------------
-- 11. Detachable Live Debug Probe (Pet Training / Animal Lore)
--     Single flag switch: set AL.DEBUG_PROBE_ENABLED = false after capture!
--     Output: logs/artemis_pet_train_probe.log
--     Manual dump: /script Artemis.AnimalLore.ProbeSnapshot("note")
----------------------------------------------------------------
AL.DEBUG_PROBE_ENABLED   = false -- Detachable live debug probe (0ms no-op when false)
AL.PROBE_LOG_NAME        = "ArtemisPetTrainProbeLog"
AL.PROBE_FILE_PATH       = "logs/artemis_pet_train_probe.log"
AL._ProbeLogReady        = false
AL._ProbeLastGumpSigs    = {}
AL._ProbeLastTickTime    = 0
AL._ProbeLastChatCount   = nil

local PROBE_SKIP_GUMP_IDS = {
	[999112] = true, [999113] = true, [999115] = true, -- Vendor Search
	[498]    = true, [9311]   = true,                  -- Runic Atlas / Runebook
	[999071] = true, [999060] = true, [999074] = true, -- Insurance / Loyalty / Titles
	[452]    = true, [453]    = true, [403]    = true, -- Veteran Rewards
}

local function ProbeClockTag()
	if Interface and Interface.Clock and Interface.Clock.h ~= nil then
		return string.format(
			"%02d:%02d:%02d",
			tonumber(Interface.Clock.h) or 0,
			tonumber(Interface.Clock.m) or 0,
			tonumber(Interface.Clock.s) or 0
		)
	end
	local t = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	return string.format("T+%.1f", t)
end

local function EnsureProbeLogReady()
	if not AL.DEBUG_PROBE_ENABLED then
		return false
	end
	if AL._ProbeLogReady then
		return true
	end
	if not (TextLogCreate and TextLogAddEntry and TextLogSetIncrementalSaving) then
		return false
	end
	pcall(TextLogDestroy, AL.PROBE_LOG_NAME)
	pcall(TextLogCreate, AL.PROBE_LOG_NAME, 4000)
	if TextLogSetShowTimestamp then pcall(TextLogSetShowTimestamp, AL.PROBE_LOG_NAME, false) end
	if TextLogSetShowLogName then pcall(TextLogSetShowLogName, AL.PROBE_LOG_NAME, false) end
	if TextLogSetShowFilterName then pcall(TextLogSetShowFilterName, AL.PROBE_LOG_NAME, false) end
	pcall(TextLogSetEnabled, AL.PROBE_LOG_NAME, true)
	pcall(TextLogSetIncrementalSaving, AL.PROBE_LOG_NAME, true, AL.PROBE_FILE_PATH)
	AL._ProbeLogReady = true
	local hdr = string.format("[%s] [PROBE_START] loreMode=%s trainMode=%s barGauge=%s",
		ProbeClockTag(),
		tostring(AL.GetLoreDisplayMode()),
		tostring(AL.GetTrainingDisplayMode()),
		tostring(AL.GetShowPetBarGauge())
	)
	pcall(TextLogAddEntry, AL.PROBE_LOG_NAME, 1, Artemis.W(hdr))
	return true
end

local function ProbeWriteLine(tag, msg)
	if not AL.DEBUG_PROBE_ENABLED then
		return
	end
	if not EnsureProbeLogReady() then
		return
	end
	local clean = tostring(msg or "")
	clean = string.gsub(clean, "\r", " ")
	clean = string.gsub(clean, "\n", "\\n")
	local line = string.format("[%s] [%s] %s", ProbeClockTag(), tostring(tag or "INFO"), clean)
	pcall(TextLogAddEntry, AL.PROBE_LOG_NAME, 1, Artemis.W(line))
end

local function ProbeSortKeys(tbl)
	local keys = {}
	if type(tbl) ~= "table" then return keys end
	for k, _ in pairs(tbl) do
		keys[#keys + 1] = k
	end
	table.sort(keys, function(a, b)
		local na, nb = tonumber(a), tonumber(b)
		if na and nb then return na < nb end
		return tostring(a) < tostring(b)
	end)
	return keys
end

local function ProbeSafeTextEntryText(winName)
	if not winName or winName == "" or not DoesWindowNameExist(winName) then
		return ""
	end
	if TextEditBoxGetText then
		local ok, wt = pcall(TextEditBoxGetText, winName)
		if ok and type(wt) == "wstring" then
			return CleanGumpWString(wt)
		end
	end
	return ""
end

local function ProbeSafeTooltipText(gumpIdNum, elemWin)
	if not GenericGumpGetToolTipText or not elemWin or elemWin == "" then
		return ""
	end
	local ok, wt = pcall(GenericGumpGetToolTipText, gumpIdNum or 0, elemWin)
	if ok and type(wt) == "wstring" and wt ~= L"" then
		return CleanGumpWString(wt)
	end
	return ""
end

function AL.ProbeRecordGump(reason, gumpID, data, forceDump)
	if not AL.DEBUG_PROBE_ENABLED then
		return
	end
	if type(data) ~= "table" or not data.windowName or not DoesWindowNameExist(data.windowName) then
		return
	end
	if not forceDump and PROBE_SKIP_GUMP_IDS[gumpID] then
		return
	end

	local rawWin = data.windowName
	local baseSig = BuildGumpStateSignature(data, false) or ""
	local teSigParts = {}
	if type(data.TextEntry) == "table" then
		for _, tk in ipairs(ProbeSortKeys(data.TextEntry)) do
			local teWin = data.TextEntry[tk]
			teSigParts[#teSigParts + 1] = tostring(tk) .. "=" .. tostring(teWin) .. ":" .. ProbeSafeTextEntryText(teWin)
		end
	end
	local btnCount = 0
	if type(data.Buttons) == "table" then
		for _ in pairs(data.Buttons) do btnCount = btnCount + 1 end
	end
	local fullSig = tostring(gumpID) .. "|" .. rawWin .. "|B=" .. tostring(btnCount) .. "|TE=" .. table.concat(teSigParts, ",") .. "|" .. baseSig
	if not forceDump and AL._ProbeLastGumpSigs[gumpID] == fullSig then
		return
	end
	AL._ProbeLastGumpSigs[gumpID] = fullSig

	local gw, gh = 0, 0
	if WindowGetDimensions then
		local dw, dh = WindowGetDimensions(rawWin)
		gw = math.floor((tonumber(dw) or 0) + 0.5)
		gh = math.floor((tonumber(dh) or 0) + 0.5)
	end
	local winId = (WindowGetId and tonumber(WindowGetId(rawWin))) or 0
	local isShowing = (WindowGetShowing and WindowGetShowing(rawWin)) and "1" or "0"
	local kind = (gumpID == AL.GUMP_ANIMAL_LORE) and "lore475" or tostring(AL.ClassifyDynamicPetGump(gumpID, data))

	local topKeys = {}
	for _, k in ipairs(ProbeSortKeys(data)) do
		local v = data[k]
		if type(v) == "table" then
			local c = 0
			for _ in pairs(v) do c = c + 1 end
			topKeys[#topKeys + 1] = tostring(k) .. "(" .. tostring(c) .. ")"
		else
			topKeys[#topKeys + 1] = tostring(k) .. "=" .. tostring(v)
		end
	end

	ProbeWriteLine("GUMP_BEGIN", string.format(
		"reason=%s gumpID=%s winId=%d win=%s size=%dx%d show=%s kind=%s keys=[%s]",
		tostring(reason), tostring(gumpID), winId, rawWin, gw, gh, isShowing, kind, table.concat(topKeys, ", ")
	))

	-- 1. Dump data.Labels
	local seenLabelBase = {}
	if type(data.Labels) == "table" then
		for _, k in ipairs(ProbeSortKeys(data.Labels)) do
			local ld = data.Labels[k]
			if type(ld) == "table" then
				local lw = ld.windowName or ""
				local baseW = string.gsub(lw, "ChildLabel$", "")
				if baseW ~= "" then seenLabelBase[baseW] = true end
				local lx, ly, lwDim, lhDim = 0, 0, 0, 0
				local vis = "0"
				if lw ~= "" and DoesWindowNameExist(lw) then
					lx, ly, lwDim, lhDim = GetGumpRelativeCoords(lw, rawWin)
					vis = IsVisibleOnActiveGumpPage(lw, rawWin) and "1" or "0"
				end
				local parmsStr = ""
				if type(ld.tidParms) == "table" then
					local pList = {}
					for _, pk in ipairs(ProbeSortKeys(ld.tidParms)) do
						local pv = ld.tidParms[pk]
						pList[#pList + 1] = tostring(pk) .. ":" .. ((type(pv) == "wstring") and CleanGumpWString(pv) or tostring(pv))
					end
					parmsStr = table.concat(pList, ";")
				end
				ProbeWriteLine("LABEL", string.format(
					"k=%s tid=%s parms=[%s] vis=%s xy=(%d,%d) wh=(%d,%d) win=%s txt=\"%s\"",
					tostring(k), tostring(ld.tid or 0), parmsStr, vis,
					math.floor(lx + 0.5), math.floor(ly + 0.5), math.floor(lwDim + 0.5), math.floor(lhDim + 0.5),
					lw, ExtractLabelTextUtf8(ld)
				))
			end
		end
	end

	-- 2. Dump extra non-TID labels from GenericGump.LabelsByWindow
	local extraLbls = GenericGump and GenericGump.LabelsByWindow and GenericGump.LabelsByWindow[rawWin]
	if type(extraLbls) == "table" then
		for eIdx, tv in ipairs(extraLbls) do
			local lw = (type(tv) == "table" and tv.windowName) or (type(tv) == "string" and tv) or ""
			local baseW = string.gsub(lw, "ChildLabel$", "")
			if lw ~= "" and baseW ~= "" and not seenLabelBase[baseW] and DoesWindowNameExist(lw) then
				seenLabelBase[baseW] = true
				local lblWin = DoesWindowNameExist(baseW .. "ChildLabel") and (baseW .. "ChildLabel") or lw
				local txtW = LabelGetText and LabelGetText(lblWin) or nil
				local txt = CleanGumpWString(txtW)
				local lx, ly, lwDim, lhDim = GetGumpRelativeCoords(baseW, rawWin)
				local vis = IsVisibleOnActiveGumpPage(baseW, rawWin) and "1" or "0"
				ProbeWriteLine("LABEL_EXTRA", string.format(
					"i=%d vis=%s xy=(%d,%d) wh=(%d,%d) win=%s txt=\"%s\"",
					eIdx, vis,
					math.floor(lx + 0.5), math.floor(ly + 0.5), math.floor(lwDim + 0.5), math.floor(lhDim + 0.5),
					baseW, txt
				))
			end
		end
	end

	-- 3. Dump data.Buttons + extra GenericGump.ButtonsByWindow
	local seenBtns = {}
	if type(data.Buttons) == "table" then
		for _, k in ipairs(ProbeSortKeys(data.Buttons)) do
			local bw = data.Buttons[k]
			if type(bw) == "string" and bw ~= "" then
				seenBtns[bw] = true
				local bx, by, bwDim, bhDim = 0, 0, 0, 0
				local vis = "0"
				local bId = 0
				if DoesWindowNameExist(bw) then
					bx, by, bwDim, bhDim = GetGumpRelativeCoords(bw, rawWin)
					vis = IsVisibleOnActiveGumpPage(bw, rawWin) and "1" or "0"
					bId = (WindowGetId and tonumber(WindowGetId(bw))) or 0
				end
				local tip = ProbeSafeTooltipText((bId > 0) and bId or winId, bw)
				ProbeWriteLine("BUTTON", string.format(
					"k=%s winId=%d vis=%s xy=(%d,%d) wh=(%d,%d) win=%s tip=\"%s\"",
					tostring(k), bId, vis,
					math.floor(bx + 0.5), math.floor(by + 0.5), math.floor(bwDim + 0.5), math.floor(bhDim + 0.5),
					bw, tip
				))
			end
		end
	end

	local extraBtns = GenericGump and GenericGump.ButtonsByWindow and GenericGump.ButtonsByWindow[rawWin]
	if type(extraBtns) == "table" then
		for eIdx, bw in ipairs(extraBtns) do
			if type(bw) == "string" and bw ~= "" and not seenBtns[bw] and DoesWindowNameExist(bw) then
				seenBtns[bw] = true
				local bx, by, bwDim, bhDim = GetGumpRelativeCoords(bw, rawWin)
				local vis = IsVisibleOnActiveGumpPage(bw, rawWin) and "1" or "0"
				local bId = (WindowGetId and tonumber(WindowGetId(bw))) or 0
				local tip = ProbeSafeTooltipText((bId > 0) and bId or winId, bw)
				ProbeWriteLine("BUTTON_EXTRA", string.format(
					"i=%d winId=%d vis=%s xy=(%d,%d) wh=(%d,%d) win=%s tip=\"%s\"",
					eIdx, bId, vis,
					math.floor(bx + 0.5), math.floor(by + 0.5), math.floor(bwDim + 0.5), math.floor(bhDim + 0.5),
					bw, tip
				))
			end
		end
	end

	-- 4. Dump data.TextEntry (crucial for stat/resist numeric input!)
	if type(data.TextEntry) == "table" then
		for _, k in ipairs(ProbeSortKeys(data.TextEntry)) do
			local tew = data.TextEntry[k]
			if type(tew) == "string" and tew ~= "" then
				local tx, ty, twDim, thDim = 0, 0, 0, 0
				local vis = "0"
				local teTxt = ""
				if DoesWindowNameExist(tew) then
					tx, ty, twDim, thDim = GetGumpRelativeCoords(tew, rawWin)
					vis = IsVisibleOnActiveGumpPage(tew, rawWin) and "1" or "0"
					teTxt = ProbeSafeTextEntryText(tew)
				end
				ProbeWriteLine("TEXTENTRY", string.format(
					"k=%s vis=%s xy=(%d,%d) wh=(%d,%d) win=%s txt=\"%s\"",
					tostring(k), vis,
					math.floor(tx + 0.5), math.floor(ty + 0.5), math.floor(twDim + 0.5), math.floor(thDim + 0.5),
					tew, teTxt
				))
			end
		end
	end

	-- 5. Dump any other unexpected table fields (e.g., Radio / CheckBox / Switches / Sliders)
	for _, k in ipairs(ProbeSortKeys(data)) do
		if k ~= "Labels" and k ~= "Buttons" and k ~= "TextEntry" and k ~= "Images" and type(data[k]) == "table" then
			local items = {}
			for _, sk in ipairs(ProbeSortKeys(data[k])) do
				items[#items + 1] = tostring(sk) .. "=" .. tostring(data[k][sk])
				if #items >= 20 then break end
			end
			ProbeWriteLine("FIELD_" .. tostring(k), table.concat(items, " | "))
		end
	end

	ProbeWriteLine("GUMP_END", "gumpID=" .. tostring(gumpID))
end

local function ProbeScanChat()
	if not (TextLogGetNumEntries and TextLogGetEntry) then
		return
	end
	local ok, total = pcall(TextLogGetNumEntries, "Chat")
	if not ok or type(total) ~= "number" then
		return
	end
	if AL._ProbeLastChatCount == nil then
		AL._ProbeLastChatCount = total
		return
	end
	if total <= AL._ProbeLastChatCount then
		if total < AL._ProbeLastChatCount then AL._ProbeLastChatCount = total end
		return
	end
	local startIdx = math.max(AL._ProbeLastChatCount, total - 24)
	AL._ProbeLastChatCount = total
	for idx = startIdx, total - 1 do
		local okE, tsW, filterId, msgW = pcall(TextLogGetEntry, "Chat", idx)
		if okE and type(msgW) == "wstring" and msgW ~= L"" then
			local txt = CleanGumpWString(msgW)
			if txt ~= "" then
				local low = string.lower(txt)
				local hit = string.find(txt, "訓練", 1, true)
					or string.find(txt, "ペット", 1, true)
					or string.find(txt, "経験", 1, true)
					or string.find(txt, "スロット", 1, true)
					or string.find(txt, "進化", 1, true)
					or string.find(txt, "動物", 1, true)
					or string.find(txt, "ポイント", 1, true)
					or string.find(txt, "能力", 1, true)
					or string.find(txt, "忠誠", 1, true)
					or string.find(low, "train", 1, true)
					or string.find(low, "pet", 1, true)
					or string.find(low, "battle experience", 1, true)
					or string.find(low, "slot", 1, true)
					or string.find(low, "advancement", 1, true)
					or string.find(low, "animal", 1, true)
				if hit then
					ProbeWriteLine("CHAT", string.format("filter=%s ts=%s txt=\"%s\"",
						tostring(filterId), CleanGumpWString(tsW), txt
					))
				end
			end
		end
	end
end

function AL.ProbeTick()
	if not AL.DEBUG_PROBE_ENABLED then
		return
	end
	ProbeScanChat()
	local now = (Interface and tonumber(Interface.TimeSinceLogin)) or 0
	if (now - (AL._ProbeLastTickTime or 0)) < 0.35 then
		return
	end
	AL._ProbeLastTickTime = now
	if not (GumpData and GumpData.Gumps) then
		return
	end
	local activeSet = {}
	for gId, gData in pairs(GumpData.Gumps) do
		if gId and type(gData) == "table" and gData.windowName and DoesWindowNameExist(gData.windowName) then
			activeSet[gId] = true
			if not PROBE_SKIP_GUMP_IDS[gId] then
				AL.ProbeRecordGump("TICK_CHANGE", gId, gData, false)
			end
		end
	end
	for gId, _ in pairs(AL._ProbeLastGumpSigs) do
		if not activeSet[gId] then
			AL._ProbeLastGumpSigs[gId] = nil
		end
	end
end

function AL.ProbeSnapshot(note)
	if not AL.DEBUG_PROBE_ENABLED then
		return
	end
	ProbeWriteLine("SNAPSHOT", "note=" .. tostring(note or "manual"))
	local cnt = 0
	if GumpData and GumpData.Gumps then
		for gId, gData in pairs(GumpData.Gumps) do
			if gId and type(gData) == "table" and gData.windowName and DoesWindowNameExist(gData.windowName) then
				AL.ProbeRecordGump("MANUAL_SNAP", gId, gData, true)
				cnt = cnt + 1
			end
		end
	end
	if TextLogGetNumEntries and TextLogGetEntry then
		local ok, total = pcall(TextLogGetNumEntries, "Chat")
		if ok and type(total) == "number" and total > 0 then
			for idx = math.max(0, total - 15), total - 1 do
				local okE, tsW, fId, msgW = pcall(TextLogGetEntry, "Chat", idx)
				if okE and type(msgW) == "wstring" and msgW ~= L"" then
					ProbeWriteLine("SNAP_CHAT", string.format("filter=%s ts=%s txt=\"%s\"",
						tostring(fId), CleanGumpWString(tsW), CleanGumpWString(msgW)
					))
				end
			end
		end
	end
	if Artemis and Artemis.Log then
		Artemis.Log(string.format("[PetProbe] Snapshot saved (%d gumps) -> %s", cnt, AL.PROBE_FILE_PATH))
	end
end

function AL.Initialize()
	AL.GetLoreDisplayMode()
	AL.GetTrainingDisplayMode()
	AL.GetShowPetBarGauge()
	AL.GetShowCAHData()
	AL.LoadSpeciesOverrides()
	AL.EnsurePlayerSkillsRegistered()
	if Artemis.Theme and Artemis.Theme.RegisterListener then
		Artemis.Theme.RegisterListener("AnimalLore", function()
			if DoesWindowNameExist(AL.LoreWindowName) and WindowGetShowing(AL.LoreWindowName) and AL.CurrentLore then
				pcall(AL.UpdateSwatchBadgeUI, AL.LoreWindowName, AL.CurrentLore)
			end
		end)
	end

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
	if AL.DEBUG_PROBE_ENABLED then
		pcall(EnsureProbeLogReady)
	end
end

function AL.Shutdown()
	AL.CloseSpeciesPicker()
	AL.ReleasePortrait()
	-- Close any hidden Artemis-parked server Gump 475 / Training Planner before /reloadui
	-- so C++ window teardown never orphans an active server-side Animal Lore gump!
	AL.CloseHiddenRawLoreIfParked(true)
	if AL.TrainGumpId and AL.TrainRawWin and DoesWindowNameExist(AL.TrainRawWin)
		and WindowGetShowing and not WindowGetShowing(AL.TrainRawWin) then
		CloseRawGumpOnServer(AL.TrainGumpId, AL.TrainRawWin)
	end
	if AL._ProbeLogReady and TextLogDestroy then
		pcall(TextLogDestroy, AL.PROBE_LOG_NAME)
		AL._ProbeLogReady = false
	end
	if Artemis.Scheduler then
		Artemis.Scheduler.Unregister("AnimalLoreFast")
	end
	if DoesWindowNameExist(AL.SpeciesPickerWindowName) then
		DestroyWindow(AL.SpeciesPickerWindowName)
	end
	if DoesWindowNameExist(AL.TrainHistoryWindowName) then
		DestroyWindow(AL.TrainHistoryWindowName)
	end
	if DoesWindowNameExist(AL.LoreWindowName) then
		DestroyWindow(AL.LoreWindowName)
	end
	if DoesWindowNameExist(AL.TrainWindowName) then
		DestroyWindow(AL.TrainWindowName)
	end
end
